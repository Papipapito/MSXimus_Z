# 18. MIDI interno: las interfaces MIDI del MSX hacia el sintetizador del ARM

*(Rama `feature/midi`, sale de la Z1.4.11 (16/11/2026). **El PL está hecho: `fpga/zynq/midi_if.v` + los anillos de `dbg_mailbox_axi.v`; bancos con `TB_OK` (apartado 8) y síntesis e implementación de los perfiles Estándar y TR, y síntesis de Música y Dual (apartado 9). Nada se ha probado en placa ni con el sintetizador del ARM (apartado 10).** El apartado 2 es el contrato que usa el companion.)*

Objetivo: que el MSX vea interfaces MIDI de verdad, que los bytes MIDI que envía lleguen al ARM (donde corre el sintetizador del Roland MT-32, Munt, en el núcleo 1) y que el audio que fabrica el ARM vuelva al mezclador del PL. Sin hardware externo: no hay pines de MIDI. El MSX **solo envía**; la entrada MIDI no existe (el estado de recepción de los chips está siempre «sin dato»).

## 1. Decisiones

| Decisión | Elegido | Por qué |
|---|---|---|
| Interfaces en los perfiles MSX normales (Estándar, Música; **Dual-A: solo el MC6850**, ver 9) | **MC6850 del Music Module NMS-1205** (puertos 00h-01h escritura, 04h-05h lectura) **y MSX-MIDI 8251 + 8253** (E8h-EFh), las dos a la vez | El MC6850 no necesita ROM y los programas que lo usan lo detectan por los puertos (FAC Demo 5, Tetris 2 SE, Synthesix; ver 3.1). El MSX-MIDI es el estándar del Datapack y el mismo RTL que hace falta en el TR |
| Interfaz en el TR y TRV | **MSX-MIDI interna del FS-A1GT**: 8251 en E8h/E9h, 8253 en ECh-EFh, EAh libera la interrupción, IRQ al Z80/R800 | Es lo que lleva la máquina real |
| El «otro» interface (µ·PACK / FAC / YM2148) | **No** se implementa. Motivos en 3.3 | Cada uno necesita algo que aquí cuesta mucho más de lo que da |
| Camino de los bytes al ARM | **Anillo de 1024 entradas de 8 bytes en la DDR** (`MIDI_BASE+0x1000`), escrito por el maestro del buzón (HP2), con índice de escritura en una cabecera | Independiente de `ENABLE_TR` y del anillo `z2a` (que en el TR está desconectado); ritmo máximo 3125 B/s |
| Audio de vuelta | **Opción A: canal PCM propio a 32 kHz estéreo** con su anillo de 16 384 tramas en la DDR | No compite con WaveGame ni con el MP3, el ARM no remuestrea (32 kHz es la frecuencia nativa del MT-32), coste: una FIFO de 64 × 64 bits |
| Volumen «MIDI» del mezclador | Nivel k/8 (0..8) en la palabra de control del ARM, aplicado en el PL igual que las demás fuentes (`mixk`), con ganancia x1..x8 aparte | El puerto #44 solo direcciona 7 canales (campo de 3 bits) y el buzón `+0x24` no tiene hueco; **la fila MIDI no sale en el menú del MSX**: la pone el companion (igual que la nota que ya existe para los canales 8 y 9 del perfil Música) |
| Qué ve el MSX por defecto | **Nada.** Con la palabra de control a 0 (companion viejo, sintetizador sin arrancar) los puertos no responden y el PL se comporta como siempre | Cero riesgo para los perfiles existentes: el MIDI solo existe cuando el ARM lo enciende |
| ZX y CPC | Fuera | No tienen MIDI. `PERFIL_ZX` no compila nada de esto |

## 2. Contrato para el ARM

Todo en la DDR, región nueva **`MIDI_BASE = 0x1FFC0000`** (192 KB reservados; nadie más la usa: el último vecino es V9_BASE = 0x1FFB0000 + 64 KB). El ARM debe mapearla sin caché o invalidar/limpiar las líneas, igual que ya hace con el buzón.

| Dirección | Tamaño | Quién escribe | Contenido |
|---|---|---|---|
| `MIDI_BASE+0x0000` | 8 B | PL (cada ronda de 1 ms) | **Cabecera 0**: estado del audio y del PL (2.2) |
| `MIDI_BASE+0x0008` | 8 B | PL (tras cada byte y cada ronda) | **Cabecera 1**: índice de escritura de los bytes y hora (2.1) |
| `MIDI_BASE+0x0020` | 8 B | ARM | **Control** (2.4) |
| `MIDI_BASE+0x1000` | 8 KB | PL | **Anillo de bytes MIDI**: 1024 entradas de 8 B (2.1) |
| `MIDI_BASE+0x10000` | 64 KB | ARM | **Anillo PCM de vuelta**: 16 384 tramas de 4 B (2.3) |

Todos los campos van en little-endian; los accesos del PL son de 64 bits (una entrada/palabra por transacción AXI), así que el ARM puede leer cada palabra de 8 B con una sola carga `LDRD`.

### 2.0. «MIDI presente en este PL» y estado

El PL pone **`MBOX+0xCC` bits [23:16]** (esa palabra ya existe: estado de la cinta; en el ZX el bit 4 es la marca del ZX y no hay MIDI):

| Bit de `MBOX+0xCC` | Significado |
|---|---|
| 16 | **1 = este PL lleva el MIDI** (todos los perfiles MSX con esta versión; 0 en las anteriores y en el ZX). Si es 0 el companion no debe arrancar el sintetizador |
| 17 | eco de `ctl.mm_en` (el MC6850 está visible para el MSX) |
| 18 | eco de `ctl.msx_en` (el MSX-MIDI está visible) |
| 19 | el programa del MSX ha sacado al MC6850 del reset maestro (lo ha inicializado: la interfaz **activa** es esta) |
| 20 | el programa del MSX ha dejado el 8251 con el transmisor habilitado (idem para el MSX-MIDI) |
| 21 | eco de `ctl.tx_en` |
| 22 | eco de `ctl.play` |
| 23 | 0 (reservado) |

Cada entrada del anillo de bytes lleva además la interfaz que lo envió (campo `src`), que es la marca definitiva de «qué interfaz está activa».

### 2.1. Anillo de bytes MIDI (PL → ARM)

Entrada (64 bits) en `MIDI_BASE + 0x1000 + 8*(n mod 1024)`, donde `n` es el número de orden del byte (contador de 16 bits que empieza en 0 con el reset del PL):

| Bits | Campo |
|---|---|
| [7:0] | el byte MIDI tal cual lo escribió el MSX (estado, datos, SysEx, tiempo real: **sin filtrar**; el ARM debe ignorar F8h/FEh si no los quiere) |
| [9:8] | `src`: 1 = MC6850 (Music Module), 2 = MSX-MIDI (8251) |
| [15:10] | 0 |
| [31:16] | `n mod 65536` (para comprobar que la entrada es la esperada y no una vuelta anterior del anillo) |
| [63:32] | marca de tiempo: contador libre de **32 kHz** (el reloj de muestras del MT-32, 1 cuenta = 1 muestra), 32 bits, desde el reset del PL. El instante es el del **final del carácter** (el MC6850/8251 entregan el byte cuando acaba de «salir» a 31 250 baudios: 320 µs por byte) |

**Cabecera 1** (`MIDI_BASE+0x08`): `[15:0]` = `wr` (bytes escritos, mod 65536), `[31:16]` = bytes perdidos por FIFO interna llena (satura en 65535), `[63:32]` = hora actual (mismo contador de 32 kHz que las marcas; sirve para sincronizar el reloj del ARM con el del PL y para saber que el PL está vivo).

El PL **escribe la entrada y espera su respuesta AXI antes de escribir la cabecera**, así que si el ARM lee `wr` y luego las entradas, las ve completas.

Lectura recomendada en el ARM:

```c
// rd: contador de 16 bits propio, empieza en el wr que se lea al arrancar el sintetizador
wr = (u16)h1;                          // cabecera 1, [15:0]
while (rd != wr) {
    e = ring[rd & 1023];               // 64 bits
    if ((u16)(e >> 16) != rd) break;   // aun no visible (o el anillo dio la vuelta): reintentar / resincronizar
    byte = e & 0xFF; src = (e >> 8) & 3; ts = e >> 32;
    rd++;
}
if ((u16)(wr - rd) > 1024) rd = wr;    // se ha quedado atras mas de 1024 bytes (0,33 s): resincronizar
```

El anillo **solo se alimenta con `ctl.tx_en = 1`**; con 0 los bytes se descartan (las interfaces siguen respondiendo al MSX con su temporización normal). El PL no tiene control de flujo: si el ARM tarda más de 0,33 s en leer (1024 bytes a 3125 B/s) pierde datos, sin más consecuencias.

### 2.2. Cabecera 0 (PL → ARM, cada ronda de 1 ms)

| Bits | Campo |
|---|---|
| [15:0] | `pcm_rd`: **tramas** ya traídas del anillo PCM por el PL (mod 65536). El ARM lo usa para saber cuánto sitio libre hay |
| [23:16] | nivel de la FIFO interna del PL en palabras de 64 bits (0..64; una palabra = 2 tramas) |
| [31:24] | `underruns`: tics de 32 kHz con `play = 1` y la FIFO vacía (satura en 255; se pone a 0 cuando `play` pasa a 0) |
| [39:32] | copia de los bits de estado de `MBOX+0xCC [23:16]` |
| [47:40] | versión del formato (1) |
| [63:48] | firma 0x4D49 («MI») |

### 2.3. Anillo PCM de vuelta (ARM → PL)

Tramas estéreo de 16 bits con signo, **32 bits por trama: `{R[31:16], L[15:0]}`**, a **32 000 Hz** exactos (derivados del reloj de 54 MHz), 16 384 tramas (64 KB) en `MIDI_BASE+0x10000`; la trama `i` está en `+0x10000 + 4*(i mod 16384)`. El ARM escribe **por delante** y publica en `ctl.pcm_wr` el número de tramas escritas (mod 65536). El PL trae las tramas en ráfagas de 16 beats = **32 tramas**, así que:

* El ARM debe escribir **siempre en múltiplos de 32 tramas** (los bloques de 128 o 256 de Munt lo cumplen). Si queda un resto menor de 32 sin publicar, esas tramas no suenan hasta que haya más.
* Espacio libre = `16384 − ((pcm_wr − pcm_rd) mod 65536)`; **no hay protección**: si el ARM escribe sobre tramas aún no leídas, sonarán mal.
* **Arranque.** 1) Escribir uno o dos bloques de pre-carga (silencio o audio). 2) Escribir `ctl` con `pcm_wr` actualizado y `play = 1`. El PL empieza a sacar a 32 kHz en cuanto tiene 32 tramas.
* **Marcha.** El ARM debe pilotar su producción por el **nivel de relleno del anillo** (`pcm_wr − pcm_rd`), no por su propio reloj: los 32 kHz del PL y los del ARM no son el mismo oscilador. Objetivo razonable: 512 tramas (16 ms) pendientes; un bloque de 256 tramas dura 8 ms.
* **Si el ARM se retrasa**: la FIFO se vacía, el PL saca **silencio** (0) y cuenta `underruns`; **no pierde la cuenta**: el anillo no avanza más allá de `pcm_wr`, y cuando el ARM publica más tramas, el sonido continúa (con un hueco de silencio; no se «acelera» para recuperar).
* **Parada.** `play = 0`: la FIFO se vacía y `pcm_rd` sigue a `pcm_wr`, así que la siguiente canción empieza limpia. Para reanudar, poner `play = 1` otra vez.
* El PL **no interpola**: mantiene cada muestra hasta la siguiente de 32 kHz (como el WaveGame a 44,1 kHz). Las imágenes por encima de 16 kHz no se filtran.

### 2.4. Control (ARM → PL, `MIDI_BASE+0x20`, 64 bits)

El PL lo lee **una vez por ronda de 1 ms**. Escribir primero la mitad alta y después la baja (`pcm_wr`), o con un solo `STRD`; el único campo que importa que se vea completo es `pcm_wr`.

| Bits | Campo | Notas |
|---|---|---|
| [15:0] | `pcm_wr` | tramas escritas en el anillo PCM, mod 65536 |
| [30:16] | 0 | reservado |
| [31] | `play` | 1 = el PL consume el anillo |
| [35:32] | `level` | fila «MIDI» del mezclador, k/8: 0 = mudo … 8 = x1 (>8 se trata como 8). Va **después** de la ganancia maestra, como el WaveGame |
| [37:36] | `gain` | ganancia fija de la voz: x1, x2, x4, x8 (corrimiento a la izquierda; las muestras de 16 bits salen a 19) |
| [38] | `tx_en` | 1 = los bytes del MSX van al anillo; 0 = se descartan |
| [39] | 0 | reservado |
| [40] | `mm_en` | 1 = el MC6850 (puertos 00h-01h/04h-05h) responde al MSX |
| [41] | `msx_en` | 1 = el MSX-MIDI (E8h-EFh) responde al MSX; **en el TR además marca el bit 0 de la dirección 002Eh de la MAIN ROM** (apartado 4) |
| [47:42] | 0 | reservado |
| [63:48] | firma | **0x4D49 («MI») obligatoria**: si no está, el PL toma todo el control como 0. Protege de una DDR sin inicializar o con restos de una sesión anterior (la región no la pone a cero el BOOT.bin; **el companion debe ponerla a cero al arrancar**, o escribir el control con la firma antes de nada) |

Valor de reset: **todo 0** (el MSX no ve ninguna interfaz MIDI). **Debe escribirse antes de soltar `MSX_RUN`** (MBOX+0x1C bit 0), igual que `cfg_in`: en el TR la BIOS copia la ROM a la DRAM al arrancar y el bit 0 de 002Eh tiene que estar ya decidido.

Referencia de arranque del companion: 1) leer `MBOX+0xCC` bit 16; si es 0, no hay MIDI. 2) Arrancar Munt. 3) Escribir `ctl = tx_en | mm_en | msx_en | level | gain` (sin `play`). 4) Soltar el MSX. 5) Cuando Munt tenga el primer bloque, escribir el bloque, `pcm_wr` y `play = 1`.

## 3. El hardware que ve el MSX

### 3.1. Music Module NMS-1205: MC6850 (`fpga/zynq/midi_if.v`)

Basado en `MusicModuleMIDI.cc` y `MC6850.cc` de openMSX (que a su vez cita las rutinas de detección de FAC Demo 5, Tetris 2 SE y Synthesix):

| Puerto | Escritura | Lectura |
|---|---|---|
| 00h | registro de control | |
| 01h | dato a transmitir | |
| 04h | | registro de estado |
| 05h | | dato recibido (siempre 0: no hay entrada) |

* Control: `xxxxxx11` = reset maestro (estado = 00h); `CDS = 01` divide el reloj de 500 kHz entre 16 (31 250 baudios); `WS` elige el formato (el MIDI usa 8N1: control = `15h`).
* Estado: bit 1 = TDRE (registro de transmisión vacío), bit 7 = IRQ (solo la de transmisión, si el control la pide). El resto (RDRF, DCD, CTS, FE, OVRN, PE) valen 0.
* Después del reset el estado es 00h, tras `OUT 0,3 : OUT 0,15h` es 02h, y al escribir un dato TDRE baja hasta el siguiente pulso del reloj de transmisión (32 µs) y vuelve a subir; el segundo byte queda en el registro hasta que acaba el primero: **un byte cada 320 µs** (10 bits a 31 250 baudios).
* **Sin interrupción al bus**: el NMS-1205 no la conecta.

### 3.2. MSX-MIDI: 8251 + 8253 (E8h-EFh)

Basado en `MSXMidi.cc`, `I8251.cc`, `I8254.cc` de openMSX y en el MSX Datapack vol. 3 (cap. 4):

| Puerto | Función |
|---|---|
| E8h | 8251: dato (escritura: transmitir; lectura: dato recibido = 0) |
| E9h | 8251: estado (lectura) / modo y comando (escritura) |
| EAh | escribir cualquier valor: libera la interrupción del contador 2 (lectura: FFh) |
| EBh | sin función |
| ECh / EDh / EEh | 8253: contadores 0, 1 y 2 |
| EFh | 8253: palabra de control |

* **8251**: secuencia de modo → comando como el chip (tras el reset espera el byte de modo; después, comandos; un comando con el bit 6 vuelve a esperar modo). Estado: bit 0 TxRDY, bit 2 TxEMPTY, bit 7 DSR (= interrupción del temporizador pendiente); los demás 0 (no hay recepción). Se transmite a la velocidad que da el contador 0: con modo x16 y 8N1 un carácter son 160 pulsos del reloj del contador 0 (500 kHz → 320 µs). **Sin contador 0 programado (modos 2 o 3) el 8251 no acaba de transmitir nunca**, como en el chip.
* **8253**: los tres contadores cuentan a **4 MHz exactos** (acumulador de fase a 54 MHz) **sea cual sea la CPU** (Z80 a 3,58/5,37 MHz, R800 a 7,16 MHz). Contador 0: reloj del 8251. Contador 1: su reloj es la salida del contador 2. Contador 2: interrupción periódica. Binario de 16 bits, acceso LSB, MSB o LSB+MSB, enganche de lectura (`latch`); modos 0, 2, 3 y 4. **Modos 1 y 5 (necesitan GATE) y BCD no están.**
* **Interrupción**: el flanco de subida de la salida 2 la levanta **si el comando del 8251 tiene DTR = 1** (bit 1); `OUT (EAh),x` la libera; sale al `/INT` del Z80/R800 en nivel (como el OPL4 o el YM2151). La del recibido (RxRDY con RTS) no existe: no hay recepción.

### 3.3. Por qué no el «otro» interface

* **MSX-MIDI externo (E0h-E2h, µ·PACK)**: lo detecta el software buscando la cadena «MIDI» en 401Ch de una ROM de ranura; esa ROM exigiría un hueco de ranura (la página 1 del 3-2 es de Nextor) y decodificación de ranuras nueva. Los puertos E8h-EFh que sí ponemos son los mismos chips con otra dirección base; lo que se pierde es la detección por ROM.
* **FAC MIDI (8251 en 00h-07h)**: choca con el `wifi_lite` (06h/07h), y es una interfaz con muy poco software (FAC Soundtracker).
* **YM2148 del SFG**: ya está el YM2151 emulado, pero el YM2148 añade su UART MIDI en 3FF2h-3FF7h de la ROM del SFG, una zona que hoy lee FFh; el software de SFG que habla MIDI por ahí es rarísimo. Se queda como idea posible (los registros de la UART del YM2148 caben en `midi_if.v`).
* **Qué tiene más software** *(supuesto, sin cuantificar: no hay fuente fiable)*: el MSX-MIDI (el estándar del turbo R, y MSX2/2+ con cartucho) y el MC6850 del Music Module (FAC Demo, Synthesix, Tetris 2 SE). Por eso estos dos.

## 4. El TR: ¿la BIOS dice que hay MIDI?

La detección del MSX-MIDI interno mira el **bit 0 de la dirección 002Eh de la MAIN ROM** (1 = interfaz interna). Con las ROM de openMSX (comprobado el 16/11/2026, `C:\Program Files\openMSX\share\systemroms\machines\panasonic`):

| Firmware | 0x5002D (versión) | **0x5002E** |
|---|---|---|
| `fs-a1gt_firmware.rom` | 03h | **01h** |
| `fs-a1st_firmware.rom` (y `_other_version`) | 03h | **00h** |

El perfil TR carga la BIOS del **FS-A1ST** (mapa de `tr_rommap.v`), que **no** marca MIDI. Solución: `tr_rommap.v` sustituye ese byte por **01h** en las lecturas de la ROM del slot 0-0 (`a[14:0] == 002Eh`), **solo si `ctl.msx_en = 1`**. Es un parche de un byte, hecho en el PL al leer, no en el fichero; con la BIOS del GT el valor ya es 01h y no cambia nada. El parche se aplica en la lectura, tanto en modo ROM como en modo DRAM (da igual lo que la BIOS haya copiado), y sigue a `msx_en`: si se apaga, vuelve a leerse el byte de la ROM. (Banco: `tb/tb_midi_rommap.v`.)

**Limitación comprobada:** la MSX-MUSIC del ST (`0x7C000`) no lleva las extensiones de BASIC de MIDI (la del GT es distinta en 11 604 de sus 16 384 bytes). Con el parche, el software que detecta por 002Eh y habla con los puertos (la inmensa mayoría de los programas) funciona; los comandos de BASIC de MIDI (`CALL MIDIxxx`) no existen salvo que el usuario cargue el firmware del GT.

Los perfiles MSX2+ (Estándar, Música, Dual) **no** tocan 002Eh (la ROM del pack es de otra máquina): allí el software solo encuentra las interfaces probando los puertos (MC6850) o buscando la ROM (ver 3.3).

## 5. Mapa de puertos y conflictos (comprobado con `grep` sobre `top_zynq.v` y los módulos del TR)

| Puerto | Uso previo en este PL | MIDI |
|---|---|---|
| 00h-01h, 04h-05h | nada | MC6850 |
| E8h-EFh | nada (E4h-E7h es la S1990 del TR: no se pisa) | MSX-MIDI |
| 06h-07h | `wifi_lite` | no tocado |

## 6. Ficheros

* **Nuevos**: `fpga/zynq/midi_if.v` (MC6850, 8251, 8253 e interrupción; contiene también `i8253_ctr`); `docs/tecnica/18-midi.md`.
* **Tocados**: `fpga/zynq/dbg_mailbox_axi.v` (anillos y control, todo bajo `` `ifdef MIDI_PL ``), `fpga/zynq/top_zynq.v` (decodificación de lectura, instancia, `/INT` del Z80 y del R800, fila MIDI del mezclador, puertos del buzón), `fpga/r800/tr_rommap.v` (byte 002Eh), `fpga/zynq/build.tcl` (`MIDI_PL=1` en todos los perfiles menos el ZX; `NO_MIDI=1` en el entorno = build sin MIDI, para biseccionar), `docs/tecnica/01-arquitectura.md`, `02-puertos-es.md`, `03-mapas-memoria.md`.
* **Bancos** (Icarus en WSL, en `fpga/zynq/tb/`): `tb_midi_if.v` / `run_midi_if.sh`, `tb_midi_mbox.v` / `run_midi_mbox.sh`, `tb_midi_rommap.v` / `run_midi_rommap.sh`.
* Sin `MIDI_PL` el buzón y el top son exactamente los de antes (los bancos antiguos del buzón se compilan sin definirlo y siguen pasando).

## 7. El mezclador: la fila «MIDI»

El PCM de 32 kHz sale del buzón (`mi_smp_l/r`, 19 bits, ganancia x1..x8 de `ctl.gain`) a `clk_27m` por dos registros, como el WaveGame; en mono (`config_enable_stereo` = 0) se mezcla la media de los dos lados. Se atenúa con `mixk(…, nivel)` (k/8, el mismo atenuador de las demás fuentes) y se suma **después de la ganancia maestra**, junto al OPL4, el WaveGame y el monitor de la cinta. El margen del sumador de 23 bits se ha comprobado: 2 097 144 + 262 143 + 262 144 + 262 144 + 1 536 < 2^22. En el perfil Dual el nivel se anula cuando A está en silencio (el MIDI es de A). Cuesta 2 DSP (los dos `mixk`).

## 8. Bancos: qué pasa y qué dicen

Todos con `TB_OK` (16/11/2026, Icarus 12 en WSL Ubuntu-24.04). Los comandos son los `run_*.sh` de `fpga/zynq/tb/` (desde PowerShell: `wsl -d Ubuntu-24.04 -- bash <ruta>/tb/run_midi_if.sh`).

| Banco | Qué comprueba | Salida clave |
|---|---|---|
| `tb_midi_if.v` | MC6850 y MSX-MIDI con las secuencias del driver (strobe de E/S de 36 ciclos = R800 y de 60 = Z80) | `INP(4)`: 0 tras el reset, 0 tras `OUT 0,3`, 2 tras `OUT 0,15h` (FAC Demo 5 / Tetris 2 SE / Synthesix). TDRE sube 28 µs después de escribir. Dos bytes seguidos: **320 µs** entre ellos, en los dos chips. 8251: estado 05h tras el reset, secuencia 00 00 00 40 + 4Eh + 37h, contador 0 modo 3 cuenta 8. Orden `90 3C 40 / 80 3C 00 / C0 05` correcto y `src` correcto. **Interrupción del contador 2 (modo 2, cuenta 20000): periodo 5000 µs ×3**, DSR (E9h bit 7) = 1 mientras está pendiente, `OUT (EAh)` la libera y DSR = 0; sin DTR no hay interrupción. Lectura de contador por latch (LSB, MSB). Interfaces apagadas: no contestan, no sacan bytes, sin interrupción |
| `tb_midi_mbox.v` | `midi_if` + `dbg_mailbox_axi` con un esclavo AXI de mentira | control sin firma 4D49 = 0; `+0xCC` bit 16 = 1 y ecos; **11 bytes en el anillo de la DDR, en orden, con `src`, índice y `ts`** (90h→3Ch = 10 tics de 32 kHz = 320 µs); `tx_en` = 0 descarta; **PCM: 1280 muestras en 40 ms (32 000 Hz), rampa estéreo sin un salto (1274 cambios medidos), silencio y `underruns` al agotarse, continúa donde estaba al publicar más, `play = 0` vacía la FIFO y `pcm_rd` sigue a `pcm_wr`** |
| `tb_midi_rommap.v` | parche de 002Eh | solo con `midi_gt`, solo slot 0-0 página 0, en modo ROM (`C5002E`) y DRAM (`1F002E`); 002Dh, 002Fh, 402Eh y otros slots intactos |
| regresión | `tb_mbox_wg`, `tb_mbox_tape`, `tb_mbox_tr` (con y sin `PERFIL_TR`), `tb_mbox_dual`, `run_v9990_arm_port.sh` (4 casos), `check_ids.py` | todos igual que antes (sin definir `MIDI_PL`) |

No he encontrado un programa MSX real que use el MC6850 o el MSX-MIDI y corra en un banco Z80 existente: las secuencias son sintéticas pero siguen al pie de la letra el protocolo de los drivers documentados (reset del 8251 `00 00 00 40`, modo `4Eh`, comando `37h`, contador 0 modo 3 con cuenta 8; detección del Music Module con `OUT 0,3 / OUT 0,15h / INP(4)`).

## 9. Síntesis (Vivado 2019.2, xc7z020, `build.tcl … bit`)

«Sin MIDI» = el mismo árbol compilado con `NO_MIDI=1` (misma máquina, mismo Vivado, mismas directivas); «Con MIDI» = por defecto. Implementación completa (`bit`), todas las restricciones de tiempo cumplidas en las cuatro:

| Perfil | | LUT | Registros | BRAM (tiles) | DSP | WNS / WHS (ns) |
|---|---|---|---|---|---|
| **Estándar** | sin MIDI | 45.238 (85,03 %) | 36.825 | 133,5 | 29 | +0,631 / +0,018 |
| | **con MIDI** | **46.441 (87,30 %)** | **37.455** | **133,5** | **31** | **+0,448 / +0,036** |
| | diferencia | +1.203 (+2,3 puntos) | +630 | 0 | +2 | −0,18 |
| **TR** | sin MIDI | 28.909 (54,34 %) | 24.706 | 65 | 14 | +0,045 / +0,024 |
| | **con MIDI** | **30.030 (56,45 %)** | **25.343** | **65** | **16** | **+1,021 / +0,036** |
| | diferencia | +1.121 (+2,1 puntos) | +637 | 0 | +2 | (+0,98: la colocación de cada tirada cambia más que el MIDI) |

Síntesis (antes de colocar): estándar 46.237 → 47.531 LUT; TR 29.704 → 30.831 LUT. Por módulo (síntesis, estándar): `midi_if` 524 LUT y 327 registros; el buzón pasa de 1.391 a 1.821 LUT (+116 de ellas son LUTRAM de las FIFO) y de 999 a 1.273 registros. **BRAM: 0** (las FIFO caben en LUTRAM). Los 2 DSP son los dos atenuadores `mixk` de la fila MIDI.

El estándar sigue con la BRAM al 95,4 % (133,5 de 140) y los LUT al 87 %: **no hay holgura para mucho más** en ese perfil, y esta fila no ha tocado la BRAM.

Los otros perfiles con MIDI, solo síntesis (compilan; sin comparación): **Música** 45.124 LUT / 35.623 registros / 126 BRAM / 26 DSP. **Dual** 50.331 LUT en síntesis (la síntesis infla respecto a la implementación: el Dual de la Z1.4.11 salió a 44.985 LUT implementado, WNS +0,563 ns, perfil al 99,95 % de slices) / 39.260 registros / 137,5 BRAM / 33 DSP. **Dual con el MIDI completo NO cabe**: la primera implementación falló en la colocación (Place 30-487: las instancias sin colocar pedían 8.942 slices y quedaban 8.854 libres de los 13.300 del chip). Por eso el Dual compila por defecto la variante **MIDI_LITE** (midi_if #(.LITE(1)): solo el MC6850; sin 8251, 8253 ni interrupción; ctl.msx_en no hace nada). MIDI_FULL=1 en el entorno fuerza el completo (solo para medir). **Con MIDI_LITE el colocador sí termina (placement hecho), pero el enrutado no había convergido cuando se cerró este informe** (decenas de miles de nodos con solapes tras 4 iteraciones; el perfil está al 99,95 % de slices): **el Dual con MIDI_LITE no está comprobado**, ni su WNS. Si no cierra, la salida es NO_MIDI=1 en el Dual. No se ha sintetizado el TRV (comparte la lista de fuentes con el TR y el mismo `top_zynq.v`; el parche de `tr_rommap` también es el suyo).

## 10. Lo que no está o no se ha comprobado

* **Nada de esto se ha probado en placa**, ni con el sintetizador del ARM: el contrato del anillo de bytes y del PCM de vuelta se ha probado contra un esclavo AXI de mentira, no con la DDR real, la caché del ARM ni Munt.
* **Recepción**: no hay. El MSX solo envía; el RxRDY siempre es 0 (el software que exija leer del MIDI no avanzará).
* **8253**: sin modos 1 y 5 (necesitan GATE), sin BCD, sin la orden de lectura (`read-back`) del 8254; el contador 0 sin programar deja al 8251 sin reloj. El contador 1 cuenta flancos de la salida del contador 2 (comprobado por construcción, **no medido en el banco**).
* **8251**: sin sincronismo ni errores; un 8251 en modo 1x/64x usa el mismo cómputo de carácter que openMSX. **TxRDY** sigue el modelo de openMSX (el primer byte pasa directo al registro de desplazamiento y TxRDY sigue en 1; el segundo lo baja hasta que acaba el primero), no el del chip real, que lo baja un instante en cada escritura.
* **MC6850**: sin recepción, sin interrupción (el NMS-1205 no la conecta), sin DCD ni CTS.
* **Detección en los perfiles MSX2+**: solo por puertos. Un programa que busque la ROM de un MSX-MIDI externo o lea 002Eh en el pack MSX2+ no ve nada. La MSX-MUSIC del ST del perfil TR no trae las extensiones de BASIC de MIDI (apartado 4).
* **Aliasing del PCM**: sin interpolación (mantiene la muestra de 32 kHz); es el mismo tratamiento que el WaveGame a 44,1 kHz. Si se oyen imágenes por encima de 16 kHz, el sitio para un filtro es `mi_l_sel`/`mi_r_sel` en `top_zynq.v`.
* **Volumen**: la fila «MIDI» no está en el menú del MSX ni en el puerto #44; la ofrece el companion en el panel F12 y la guarda en la QSPI (apartado 12).
* **Sincronía del reloj de audio**: el PL consume exactamente 32 000 muestras por segundo de su reloj de 54 MHz; el ARM debe pilotar su producción por el nivel del anillo (apartado 2.3).
* **El MIDI a 3125 B/s** llena una entrada de 8 B por byte (24 KB/s de DDR): irrelevante para el ancho de banda; la FIFO interna de 16 entradas aguanta 5 ms de retraso de la ronda del buzón (1 ms) con margen.
* **Dual**: el MIDI completo no cabe; la variante MIDI_LITE (solo MC6850) no se ha comprobado hasta el final (apartado 9). El MIDI es de la máquina A.

## 11. Decision del 16/11/2026: el Dual va SIN MIDI

El MIDI completo no cabe en el Dual (99,95 % de slices) y la variante MIDI_LITE (solo MC6850) no llego a enrutar. El usuario decide descartar el MIDI en ese perfil: **uild.tcl construye el Dual sin MIDI_PL por defecto** (sin midi_if, sin anillos del buzon; MBOX+0xCC bit 16 = 0, asi que el companion no arranca el sintetizador). DUAL_MIDI=1 en el entorno lo reactiva (con MIDI_LITE; MIDI_FULL=1 para el completo): solo para medir. Lo dicho de MIDI_LITE en los apartados 1, 9 y 10 queda como historia.

## 12. El companion (núcleo 0): volumen guardado y perfiles que no son un MSX (16/11/2026)

* **Volumen.** Con el panel F12 abierto en la página de información, la línea **Vol MIDI** (fila 26, solo si el PL lleva MIDI y hay tarjeta) sube con la flecha derecha (o `+` del teclado numérico) y baja con la izquierda (o `-`), de 0 a 8 (8 = x1, el de fábrica). `midi_vol_cambia` lo manda al instante al núcleo 1 (`C1_CMD_VOLUMEN`, el campo `level` del control del PL) y `cfg_midi_vol_fija` (`qspi_cfg.c`) lo deja en el sector de ajustes de la QSPI **2 s después del último cambio** (desde `cfg_poll`, y solo con la QSPI libre: no se borra el sector a cada pulsación; cualquier otro escritor del sector, el menú, la tecla V o el perfil al arrancar, lleva el valor pendiente).
* **Formato.** Byte `[25]` = volumen (0..8) y `[26]` = `[25]` xor `0x4D`, dentro de los 32 bytes de siempre; un bloque anterior lleva `0xFF` ahí, no pasa la suma y queda el de fábrica (8). No cambia nada de lo que ya había (los companions anteriores leen hasta el byte 24 y se saltan estos). Banco: `tests/cfg_host` (58 comprobaciones).
* **Al arrancar.** El núcleo 1 pone siempre `vol = 8` al empezar (`bucle_init`, `core1/midi_loop.cpp`): `midi_poll` manda el volumen guardado en cuanto el núcleo 1 da su firma, si no es 8. Antes de soltar el MSX el control del PL ya lleva el guardado (`hi_actual`). Banco: `tests/midi_host` (`prueba_volumen_guardado`).
* **ZX y CPC.** `midi_init`, `midi_tecla` y `midi_vol_cambia` no hacen nada si `perfil_no_msx()` (`MBOX+0xCC` bit 4 o 5: perfil ZX o CPC); el nuevo PL de uno de esos perfiles, cargado por PCAP, para el sintetizador (`midi_pl_resembra`).

## 12. Builds finales de la Z1.4.12 (16/11/2026, FPGA_PATCH 8, desde 6263b11)

Implementacion completa y bitstream (Vivado 2019.2), informes finales de tiempos: «All user specified timing constraints are met» en los cinco. TR y TRV con `BUILD_TAG=r8` (el arreglo del R800 ya esta en el RTL).

| Perfil | MIDI | LUT | Registros | BRAM | DSP | Slices | WNS / WHS (ns) |
|---|---|---|---|---|---|---|---|
| Estandar | completo | 46.435 (87,28 %) | 37.455 | 133,5 | 31 | 13.299 (99,99 %) | +0,816 / +0,022 |
| Musica | completo | 44.091 (82,88 %) | 35.632 | 126 | 26 | 13.139 (98,79 %) | +0,823 / +0,036 |
| Dual | **ninguno** | 48.393 (90,96 %) | 38.617 | 137,5 | 29 | 13.300 (100 %) | +0,417 / +0,056 |
| TR | completo | 30.032 (56,45 %) | 25.344 | 65 | 16 | 10.710 (80,53 %) | +0,109 / +0,036 |
| TRV | completo (MC6850 + 8251/8253) | 41.831 (78,63 %) | 32.903 | 114 | 25 | 13.215 (99,36 %) | +0,690 / +0,032 |

El MIDI completo cabe y cierra tiempos en el TRV a la primera tirada. El Dual va sin MIDI (apartado 11).

## 13. Fusion con el perfil CPC y paquete beta Z1.4.12 (17/11/2026)

* **Fusion** (`feature/perfil-cpc` en `feature/midi`, `git merge --no-ff`): conflictos en `build.sh`, `main.c`, `osd.c`, `oled.c`, `osd_info.c/.h`, `ota.c`, `wavegame.c` y `dbg_mailbox_axi.v`. Se queda `perfil_no_msx()` donde la otra rama ponia `zx || cpc`; `osd_info_t` lleva `otra` y `cpc`; `fatx_lista_x(modo)` unico (0 TAP/TZX, 1 DSK/CDT, 2 todo: las ROM de `/MT32/`); `+0xCC` = ZX bit 4, CPC bit 5, MIDI [23:16] sin solaparse. `build.tcl`: ni el ZX ni el CPC llevan `midi_if.v` ni `MIDI_PL`.
* **Choque de memoria**: el bloque de control de los discos del CPC estaba en 0x1FFC0000 = `MIDI_BASE`. Ahora esta en **0x1FA00000** (tras la imagen de B; nadie mas usa 0x1F800000-0x1F9FFFFF ni 0x1FA00000; sin cache en `mmu.c`: todo lo que no es codigo, MP3, TLS ni descarga es strongly-ordered, asi que el PL y el ARM se ven sin limpiezas). Cambiados `cpc_fdd_axi.v`, `top_zynq_cpc.v`, `cpc.c`, los bancos de `fpga/cpc/tb` y los capitulos 01, 03 y 17.
* **Que bitstreams se reconstruyeron**: solo el del CPC (`msximus_zynq_cpc.bit`, 8.678 LUT, 6.320 registros, 92 RAMB36, WNS +2,003 / WHS +0,062 ns, 1.945.502 B, SHA-256 `0e5a33805bd6e40fa21334c9f012de5ab36b3c0097437da029f6209769835742`). Los otros cinco **no** cambian: desde 6263b11 el RTL comun solo cambio en `dbg_mailbox_axi.v` (la rama `elsif PERFIL_CPC` del `+0xCC`, que no se compila sin esa definicion) y en `build.tcl` (solo ramas del ZX y el CPC). Con el preprocesador (`iverilog -E`) el `dbg_mailbox_axi.v` y el `top_zynq.v` de esos perfiles salen iguales a los de antes de la fusion. El ZX (`msximus_zynq_zx.bit` de la Z1.4.11) tampoco: su `top_zynq_zx.v` no cambia y su `dbg_mailbox_axi.v` preprocesado solo se distingue por un parametro (`MIDI_BASE`) que sin `MIDI_PL` no se usa.
* **SHA-256 de los bitstreams del paquete**: estandar `2c98779e…5f5e` (2.667.142 B), Musica `f68d2c15…c5a7`, Dual `32b0ade1…7d3b`, TR `ac05cb68…a224`, TRV `0b4ed0f4…9bca`, CPC el de arriba, ZX `43e91e45…5dbd`.
* **Por que el Dual sin MIDI ocupa 48.393 LUT y no 44.985**: no es un error del MIDI. Los 44.985 LUT son los del Dual de la Z1.3.2b8 (1/11/2026); el Dual que llevaba la Z1.4.11 es el PL de la Z1.4.7 (V9968 de HRA!, cache de sprites del shim, V9990 de openMSX, mux AND-OR), mucho despues. Comprobado: sintesis del Dual **sin MIDI** desde el arbol de la Z1.4.11 (`dc45f37`) frente a la de ahora: **49.426 / 49.427 LUT, 38.617 / 38.617 registros, 137,5 / 137,5 BRAM, 29 / 29 DSP**, es decir, lo mismo. Y el RTL preprocesado con `PERFIL_DUAL` solo anade, frente a `dc45f37`, constantes (`mi_* = 0`, `midi_sel = 0`, `midi_int_n = 1`), el termino a cero del mezclador y `FPGA_PATCH`: la sintesis lo poda. Eso si, el Dual esta al 100 % de slices (13.300) con WNS +0,417 ns: cualquier cambio del RTL del Dual puede obligar a otra tirada.
* **Paquete beta**: `archivo/release/build_z1412.py` (canal beta, serie 2026111701, 4 BOOT + 6 perfiles MUSICA, DUAL, TR, TRV, ZX, CPC); en cada BOOT solo cambian el PL estandar, el companion (codigo 937.912 -> 1.116.096 B, datos 2.392 -> 2.408 B) y `ota_info`; fsbl, buzon, pack y YRW801 son los de la Z1.4.11 byte a byte. Seis perfiles = seis huecos de la TF1: la tarjeta queda llena y instalar libera uno de otra serie.

## 14. MIDI 2 (feature/midi2, Z1.4.13, 17/11/2026): captura del OPLL (MIDI-PAC) y camino ARM -> OPL4

*(CONTRATO. Es lo que el PL va a hacer y lo que el ARM debe asumir; si algo cambia al implementarlo, este apartado se corrige y se avisa. Todo lo de los apartados 2-13 sigue igual: los bits y campos nuevos estan en lo que antes era "reservado" y valen 0 en un companion de la Z1.4.12, asi que un PL nuevo con un companion viejo se comporta como el viejo.)*

El panel F12 ofrece **Entrada** = Apagado / Interfaz MIDI / MIDI-PAC y **Sonido** = MT-32 / CM-32L / General MIDI (SoundFont, en el ARM) / OPL4. Reparto de trabajo: la eleccion y la conversion son del ARM; el PL solo pone tres cosas nuevas:

1. las escrituras del **OPLL** (YM2413, MSX-MUSIC, puertos 7Ch/7Dh) llegan al ARM por el anillo de bytes de siempre (**captura**, para el MIDI-PAC);
2. un bit que **silencia el OPLL** en el mezclador;
3. un **camino ARM -> OPL4**: el ARM escribe registros de la parte de ondas (wave) del OPL4 y el PL los aplica sin romper el acceso del MSX a la MoonSound.

Combinaciones tipicas del control (apartado 2.4 y 14.4):

| Entrada | Sonido | tx_en | mm_en/msx_en | op_cap | op_mute | o4_en | play |
|---|---|---|---|---|---|---|---|
| Apagado | (cualquiera) | 0 | 0 | 0 | 0 | 0 | 0 |
| Interfaz MIDI | MT-32 / CM-32L / GM | 1 | 1 | 0 | 0 | 0 | 1 (PCM del ARM) |
| Interfaz MIDI | OPL4 | 1 | 1 | 0 | 0 | 1 | 0 |
| MIDI-PAC | MT-32 / CM-32L / GM | 0 | 0 o 1 | 1 | **1** | 0 | 1 |
| MIDI-PAC | OPL4 | 0 | 0 o 1 | 1 | **1** | 1 | 0 |

(Con MIDI-PAC el OPLL se silencia: si no, sonaria el FM original y la conversion a la vez. Con la entrada Apagado y el sonido OPL4 el ARM no escribe nada: `o4_en` puede quedarse a 0.)

### 14.1. Bits nuevos

**Control del ARM (`MIDI_BASE+0x20`, apartado 2.4)**: bits de los "reservados [47:42]":

| Bit | Campo | Significado |
|---|---|---|
| 42 | `op_cap` | 1 = el PL manda al anillo de bytes cada escritura de registro del OPLL (14.2). Al pasar de 0 a 1 vuelca antes los **64 registros** que el OPLL tiene en ese momento (14.2), para que el ARM no tenga que adivinar el estado |
| 43 | `op_mute` | 1 = el OPLL no suena en el mezclador (sigue funcionando por dentro y, con `op_cap`, capturandose). Independiente del volumen de la fila OPLL del menu |
| 44 | `o4_en` | 1 = camino ARM -> OPL4 activo (14.3): el PL consume el anillo OPL4 y aplica las parejas |
| 45 | `o4_all` | 0 = el ARM solo puede escribir los canales de onda **8..23** (los 16 ultimos; los 0..7 son del MSX). 1 = los 24 canales |
| 47:46 | | 0 (reservado) |

`op_cap`, `op_mute` y `o4_en` son independientes entre si y de `tx_en`/`play`. Siguen valiendo la firma `0x4D49` y que el control se lea una vez por ronda de 1 ms.

**`MBOX+0xCC` bit 23** (antes "0 reservado"): **1 = este PL lleva MIDI 2** (captura del OPLL, silencio del OPLL y camino ARM -> OPL4 compilados). Si es 0 (PL de la Z1.4.12) el ARM no debe activar `op_cap`/`op_mute`/`o4_en`: no harian nada. **Cabecera 0** (`MIDI_BASE+0x00`): la version del formato ([47:40]) pasa de 1 a **2**.

### 14.2. Captura del OPLL: entradas `src = 3` en el anillo de bytes

Mismo anillo (`MIDI_BASE+0x1000`, 1024 entradas de 8 B, cabecera 1 con `wr`), mismo procedimiento de lectura (apartado 2.1). Las entradas con `src = 3` son **escrituras de registro del OPLL ya emparejadas** (el PL lleva el latch de direccion del chip: una entrada por cada OUT a 7Dh):

| Bits | Campo |
|---|---|
| [7:0] | **dato** escrito en el registro |
| [9:8] | `src = 3` |
| [15:10] | **numero de registro** (6 bits: 00h-3Fh) |
| [31:16] | `n mod 65536` (igual que antes) |
| [63:32] | marca de tiempo, contador de 32 kHz (igual que antes) |

* El instante es el del **final del OUT a 7Dh** (no hay "caracter" que esperar, como en el MIDI).
* Registros del YM2413 que importan: 00h-07h instrumento de usuario; 0Eh ritmo (bits 5 = modo ritmo, 4..0 = BD SD TOM TCY HH); 0Fh test (se captura igual); 10h-18h F-number bajo; 20h-28h bit 5 = SUS, bit 4 = KEY ON, bits 3:1 = octava, bit 0 = F-number alto; 30h-38h bits 7:4 = instrumento (0 = usuario, 1..15 = preset), bits 3:0 = volumen (0 = el mas alto). Los 3 canales 6..8 en modo ritmo usan 36h-38h como volumenes de BD/SD-HH/TOM-TCY.
* **Direcciones >= 40h**: el PL las descarta (el chip no tiene registros ahi); no llegan al anillo.
* **Sin filtrar**: llegan todas las escrituras (tambien las repetidas) y en orden. Con `op_cap = 0` no se mete nada (igual que `tx_en = 0` con el MIDI).
* **Volcado inicial**: al pasar `op_cap` de 0 a 1 el PL mete 64 entradas `src = 3` (registros 00h..3Fh, en ese orden, con el valor que el OPLL tiene en ese instante: lo que el programa del MSX ha escrito desde el reset del PL; 00h si nunca lo escribio) **antes** de las escrituras nuevas. No se distinguen de las demas; el ARM las trata igual. Para pedir otro volcado (p.ej. tras perder el sitio en el anillo): `op_cap` a 0 y, una ronda despues (1 ms), a 1.
* **Ritmo maximo**: un reproductor de MSX-MUSIC escribe unas 30-60 parejas por cuadro a 50/60 Hz (~3.600 B/s en el peor caso), **mas** los bytes del MIDI si tambien estan activos. La FIFO interna pasa de 16 a 32 entradas; si se llena se pierde la entrada y se cuenta en los "bytes perdidos" de la cabecera 1 (los mismos).
* **El MSX no nota nada**: la captura solo mira el bus; el OPLL recibe exactamente lo mismo que antes (en el TR, con la puerta de separacion de escrituras intacta). Aunque no haya FM-PAC con SRAM mapeada en este PL (no existe: el OPLL solo se escribe por puertos), si algun dia la hubiera, sus escrituras por memoria tambien deberian pasar por este mismo emparejador.

### 14.3. Camino ARM -> OPL4 (parte wave del OPL4, MoonSound)

Funciona en **todos los perfiles con OPL4** (Estandar, Musica, TR y TRV; el Dual no tiene OPL4). El ARM escribe **parejas `(registro, dato)` de la parte de ondas** (los registros que el MSX escribe con OUT 7Eh,reg / OUT 7Fh,dato) en un anillo de la DDR; el PL las aplica al motor de ondas del OPL4 (el YMF278B de srg320, con la memoria de ondas YRW801 de la DDR) **entre los accesos del Z80**. La FM del OPL4 (OPL3, C4h-C7h) **no** se toca. El audio del motor de ondas ya entra al mezclador por su fila de siempre ("OPL4 wave", fila 6 del menu): el ARM no devuelve PCM por este camino (`play = 0`).

**Anillo OPL4 (ARM -> PL)**: `MIDI_BASE+0x20000`, **16384 entradas de 16 bits (32 KB)**: entrada `i` en `+0x20000 + 2*(i mod 16384)`, `[7:0]` = dato, `[15:8]` = registro. Cuatro entradas por palabra de 64 bits (la `4k` en los bits [15:0]). **Control del anillo**: `MIDI_BASE+0x28` (64 bits, el PL lo lee junto al control principal, una vez por ronda): `[15:0]` = `o4_wr` (entradas publicadas, mod 65536, **siempre multiplo de 4**: rellenar con `{reg=00h, dato=00h}`, que el PL consume sin contar; una entrada con registro 00h y dato distinto de 0 si cuenta como rechazada), `[63:48]` = firma 0x4D49 (sin ella `o4_wr` se toma como 0). Solo se lee con `o4_en = 1`.

**Estado (PL -> ARM)**: **Cabecera 2** en `MIDI_BASE+0x10` (cada ronda de 1 ms):

| Bits | Campo |
|---|---|
| [15:0] | `o4_rd`: entradas consumidas del anillo (mod 65536). Sitio libre = `16384 - ((o4_wr - o4_rd) mod 65536)`; sin proteccion |
| [31:16] | parejas aplicadas al OPL4 (mod 65536) |
| [39:32] | parejas rechazadas por el filtro (satura en 255) |
| [42:40] | entradas del ARM ya traidas y aun sin aplicar (0..4) |
| [43] | 1 = aplicando una secuencia en este instante |
| [44] | 1 = se perdio alguna escritura del MSX por desbordar la cola de arbitraje (pegajoso hasta que `o4_en` vuelva a 0) |
| [45] | eco de `op_cap` |
| [46] | eco de `op_mute` |
| [47] | eco de `o4_en` |
| [48] | `o4_ready`: el PL ya dejo el motor en modo NEW2 (puede aplicar parejas) |
| [63:56] | 0x32 (marca de "cabecera 2 del MIDI 2") |

**Filtro del PL (proteccion)**: solo se aplican registros **08h..F7h** (00h-07h = test, modo y puerto de lectura/escritura de la memoria de ondas, y F8h/F9h = mezcla FM/PCM son **del MSX**) cuyo canal `((reg - 08h) mod 24)` sea **>= 8** (canales 8..23) salvo `o4_all = 1`. Los demas se descartan y se cuentan. Mapa de registros de slot del OPL4 (para el ARM): `reg = base + canal` con base = 08h (numero de onda, bits bajos), 20h (F-number bajo y bit 8 del numero de onda), 38h (octava, pseudo-reverb, F-number alto), 50h (TL / interpolacion de nivel), 68h (key on, damp, LFO reset, panoramica), 80h (LFO / vibrato), 98h (AR / D1R), B0h (DL / D2R), C8h (rate correction / RR), E0h (AM). Los numeros de onda del 0 al 383 indexan la cabecera de la YRW801 (12 bytes por entrada desde el principio de la ROM; la tabla de instrumentos GM de Yamaha esta en el libro de la ROM). **El ARM debe escribir el numero de onda, el F-number y la panoramica antes del key on y respetar el LD** (la carga de la cabecera tarda hasta ~24 us despues de escribir el numero de onda).

**Arbitraje con el Z80/R800 (lo que hace el PL, para que el ARM lo sepa)**:

* El motor de ondas tiene **un unico latch de direccion** (el que escribe OUT 7Eh): si el ARM escribiera la suya entre el OUT 7Eh y el OUT 7Fh del MSX, el dato del MSX caeria en el registro del ARM. Por eso cada secuencia del ARM es **atomica**: escribir direccion, escribir dato y **restaurar el ultimo latch que puso el Z80** (el PL lo recuerda: el de la ultima escritura del Z80 que ya ha enviado al motor, no la que aun este en la cola). Mientras dura (3 secuencias de 2,4 us = unos 7 us), los accesos del MSX a C4h-C7h y 7Eh/7Fh (**escrituras y lecturas de 7Fh**) se **encolan en orden** y se sueltan al terminar; las lecturas de 7Fh se paran con /WAIT como siempre (el hueco entra en el margen de 19 us de timeout del WAIT). La cola es de 8 accesos; si el MSX la desborda (solo un R800 a toda velocidad machacando el OPL4) se pierde el acceso y se levanta el bit 44 de la cabecera 2.
* Con `o4_en = 0` el PL es **exactamente el de antes**: no hay cola ni retardo.
* Para que el motor acepte los registros wave el PL le pone **NEW2 = 1** al activar `o4_en` (el motor lo exige) y **mientras dura `o4_en` filtra las escrituras del MSX al registro FM 105h que lo apagarian**; al desactivar `o4_en` el PL deja NEW2 como el MSX lo tenia (el PL lleva su propia copia de lo que el MSX escribio; si el Z80 tenia NEW2 apagado queda apagado). La FM del OPL4 (opl4fm) no se entera: sigue su propio NEW2. Efecto lateral: el bit LD (bit 1 del status de C4h/C6h) puede quedar a 1 hasta que el MSX lea el status.
* **Reserva de canales**: con `o4_all = 0` el ARM usa los canales **8..23**; **un programa de MSX que use esos canales (MoonBlaster Wave, MBWave, Bombaman... con mas de 8 voces) chocara** con el ARM: sus escrituras y las del ARM se pisan, sin proteccion. Con `o4_en = 0` el MSX tiene los 24. Ni el PL ni el ARM saben que canales usa el MSX.
* **Ritmo**: una secuencia (direccion, dato, restauracion) cada ~7 us = **~140.000 parejas/s** como maximo (3 toggles de 2,4 us por pareja); el ARM no debe rellenar el anillo mas deprisa de lo que `o4_rd` avanza.
* **Estimacion del caso peor del MIDI -> OPL4**: una nota GM con una voz de onda son ~9 registros (onda, F-number, TL, AR/D1R, DL/D2R, RC/RR, AM, panoramica, key on); un acorde de 10 notas son 90 parejas = 0,8 ms.

### 14.4. Lo que el ARM no debe suponer

* `op_mute = 1` no apaga el OPLL: solo lo quita del mezclador (la fila OPLL del menu del MSX deja de oirse, suba lo que suba).
* La captura no incluye las lecturas ni el estado del OPLL en ninguna forma que no sean las escrituras (el YM2413 no se lee).
* En el TR el OPLL tiene una puerta de separacion entre escrituras seguidas del R800; la captura va **tras** ella (el orden y los valores son los del chip).
## 15. MIDI 2: la parte del ARM (núcleo 1 y companion, 17/11/2026)

*(Rama `feature/midi2`, Z1.4.13 beta. El contrato con el PL es el apartado 14; este apartado es lo que hace el procesador con él. Hecho y probado **en el PC** (bancos del apartado 15.8). **No medido en la placa** (apartado 15.9) y **nada probado con el PL nuevo ni a oído** (15.10).)*

### 15.1. Qué se elige y qué pasa

El panel F12 abre con la tecla **M** una página MIDI (`midi_pag.c`) con tres filas: **Entrada**, **Sonido** y **Volumen**. Lo elegido se guarda en la QSPI (15.7).

| Entrada | Qué hace el companion con el control del PL (apartado 14, tabla) | De dónde salen los mensajes MIDI |
|---|---|---|
| Apagado | todo a 0; el núcleo 1 se para (`PARAR`) y el MSX no ve ninguna interfaz MIDI | — |
| Interfaz MIDI (por defecto) | `tx_en`, `mm_en`, `msx_en` | los bytes que el programa del MSX manda al MC6850 / MSX-MIDI (entradas `src` 1 y 2 del anillo) |
| MIDI-PAC | `op_cap` y `op_mute` (captura y silencia el OPLL); sin `tx_en` ni interfaces visibles: los juegos usan el OPLL | las escrituras del OPLL (entradas `src` 3), convertidas a MIDI por `core1/midi_pac.cpp` (15.6) |

| Sonido | Motor | Salida |
|---|---|---|
| MT-32 / CM-32L | Munt (`midi_core.cpp`), con las ROM de `/MT32/` | PCM de 16 bits a 32 kHz por el anillo PCM del contrato (apartado 2.3) |
| General MIDI | TinySoundFont (`midi_gm.cpp`, `core1/tsf/`) con un `.sf2` de `/MIDI/` | igual |
| OPL4 | `midi_opl4.cpp`: MIDI -> parejas de registro de la parte de ondas del OPL4 | anillo ARM -> OPL4 del PL (apartado 14.3); no hay PCM del ARM (`play = 0`) y suena por la fila «OPL4 wave» del mezclador |

Solo hay **un motor abierto a la vez**: cambiar de motor es parar, liberar y cargar el otro (`CARGAR` en el núcleo 1; el heap de empuje se reinicia). Lo que no se puede no se ofrece: sin ROM de Roland no hay MT-32 ni CM-32L (el núcleo 1 dice cuáles hay en `disp`), sin `.sf2` en `/MIDI/` no hay General MIDI, sin PL con MIDI 2 (`MBOX+0xCC` bit 23), sin YRW801 en la DDR o en el perfil Dual no hay OPL4 ni MIDI-PAC. **Sonido por defecto** (nada guardado o guardado «el primero disponible», valor 255): MT-32 si hay ROM de MT-32, si no CM-32L, si no General MIDI, si no OPL4. Si el sonido guardado ya no está (se quitó la tarjeta), el núcleo 1 cae por esa misma cadena.

### 15.2. Los motores

**Munt** no cambia salvo `midi::abrir(..., familia, &disp)`: `familia` 1 = solo MT-32, 2 = solo CM-32L, 0 = cualquiera, 3 = solo analizar; `disp` (bit 0 pareja MT-32 válida, bit 1 CM-32L) se calcula en cada `CARGAR` y lo lee el panel.

**General MIDI** (`midi_gm.cpp`). TinySoundFont (`core1/tsf/tsf.h`, MIT; `ORIGEN.txt` y `UPSTREAM.md`) con tres cambios marcados en el fichero: `TSF_PCM16` (las muestras **no** se convierten a `float`, que para 32 MB de `.sf2` serían 64 MB: el motor apunta al chunk `smpl` del `.sf2` ya entero en la DDR y lee 16 bits al renderizar, aplicando 1/32767 a la ganancia de la voz), `TSF_STEAL_OLDEST` (sin voz libre ni en *release* se roba la más antigua, en vez de perder la nota nueva) y un asignador propio sobre `operator new` del núcleo 1. 32 voces (`c1_com.voces_max`, 0 = `C1_GM_VOCES`), sin reverb ni coro, salida estéreo de 16 bits a 32 kHz en bloques de 256 tramas al mismo anillo que Munt, ganancia global -3 dB. Analizador MIDI propio (running status, SysEx: solo el *GM System On*, tiempo real ignorado); programa del canal 10 como batería. Rechaza lo que no sea un `.sf2` de versión 2.x (el SF3 con Ogg Vorbis no). Con GeneralUser GS 2.0.3 (30,8 MB): el motor pide **2,37 MB** de heap (de los 8 MB, `C1_GM_HEAP_SZ`) para presets y regiones.

**OPL4** (`midi_opl4.cpp`). No lee la YRW801: usa la tabla de instrumentos de la YRW801 del driver de ALSA (Clemens Ladisch; `opl4_tab.h`, **generada** por `core1/tools/gen_opl4_tab.py` a partir de `sound/drivers/opl4/yrw801.c`, que no está en el repositorio; el aviso de copyright se conserva en la cabecera del fichero): por programa GM (0-127) y para la batería, 610 regiones con teclas, número de onda (0-383, que indexan la cabecera de la YRW801 en la DDR), afinación, escalado de teclas, panoramica, vibrato y los registros de envolvente (AR/D1R, DL/D2R, RC/RR, AM, LFO). Por nota recorre las regiones que la contienen (una voz por región: los instrumentos de dos capas gastan dos) y escribe, por canal de onda `c`: `08h+c` número de onda bajo, `20h+c` F-number bajo y bit 8 del número de onda, `38h+c` octava y F-number alto, `50h+c` TL con LD = 1, `68h+c` con la panoramica y la tecla fuera (deja pasar unos 28 us desde la onda: la carga de la cabecera de la onda pisa los registros de envolvente y LFO), `98h`, `B0h`, `C8h`, `E0h`, `80h` (envolvente y LFO de la tabla) y, **lo último**, `68h+c` con key on y panoramica (el contrato exige número de onda, F-number y panoramica antes del key on). Altura (de `snd_opl4_update_pitch` de ALSA): `pitch = ((nota - 60) << 7) * key_scaling / 100 + (60 << 7) + pitch_offset + bend` en 1/128 de semitono; octava = `pitch / 0x600 - 8`; `fnum = 1024 * (2^((pitch % 0x600) / 0x600) - 1)`; en la batería la nota es siempre 60. Nivel: `TL = tone_attenuate + (255 - volume_factor) + a(CC7) + a(CC11) + a(velocidad)`, con `a(v) = -40 log10(v/127) / 0,375 dB`, tope 7Eh; **el cálculo del nivel es mío a partir del uso de ALSA y no se ha comparado con el oído**. Canales: 8..23 (16 voces) salvo `o4_all` (24). Voces: libre, si no la que más tiempo lleva soltada, si no la más antigua. Controladores: volumen, expresión, panoramica, pedal de sustain, pitch bend con RPN 0, *all sound / notes off*, *reset all controllers*. Las parejas pasan por `o4_escribir` (`midi_hw.cpp`): anillo de 16 bits en `MIDI_BASE+0x20000`, relleno a múltiplo de 4 con `{00,00}`, `o4_wr` en `+0x28` con la firma; los mensajes entran en un búfer del bucle y solo se entregan mientras quedan 96 entradas libres (`o4_rd` de la cabecera 2). **Al abrirlo**: el núcleo 1 sube `o4_en`, espera 3 ms (el PL lee el control una vez por ms), sincroniza `o4_wr` con el `o4_rd` del PL y manda los *key off* de sus canales; **al cerrarlo** manda los *key off* y espera 3 ms antes de bajar `o4_en`. El peor caso de los `.mid` de la prueba del MIDI-PAC es de 159 parejas en 10 ms (1,4 ms de anillo a 9 us por pareja, con margen: el PL aplica una cada ~7 us, apartado 14.3).

### 15.3. Memoria del núcleo 1 (comprobada contra 03-mapas-memoria.md, `mmu.c`, `lscript.ld` y el PL)

| Dirección | Tamaño | Contenido |
|---|---|---|
| 0x02000000-0x03FFFFFF | 32 MB | como en el capítulo 12, apartado 5.11 (imagen, heap de 8 MB, `_sbrk`, ROM de Roland, bloque de comunicación en 0x03F00000) |
| **0x08000000-0x0AFFFFFF** | **48 MB** | **el `.sf2`** (`C1_SF2`, `C1_SF2_SZ`): el núcleo 0 lo copia por memoria strongly-ordered; el núcleo 1 lo mapea normal (secciones de 1 MB `0x080`-`0x0AF`, solo lectura, caché L1) y limpia e invalida la L1 en cada `CARGAR` (`c1_dcache_flush`) |
| 0x03600000 | — | solo la autoprueba en la placa (`selftest.cpp`): el guion MIDI externo (`XS_BASE`); está dentro de la zona de ROM de Roland, que la autoprueba no usa para GM |

Por qué ahí: los 32 MB de `0x02000000` no bastan (el GeneralUser GS son 30,8 MB más el heap). `0x04000000` y `0x06000000` son de la caché del CD (PLAN.md J.2); `0x0C000000-0x0CFFFFFF` es la RAM del perfil TR/Dual (`memory_axi.v`, bit 24) y el cartucho de B; `0x0E000000` en adelante es del PL (megaram alta, firmware del TR en `0x0E400000`, YRW801 en `0x0F000000`...); el companion vive en `0x00100000-0x01FFFFFF`. `0x08000000-0x0BFFFFFF` (64 MB) no lo usa nadie en `fpga/`, `docs/` ni `tools/` (búsqueda de las direcciones `0x08..0x0B`). El companion **no copia el `.sf2` al arrancar** salvo que haga falta (sonido guardado = General MIDI, o ninguno elegido y sin ROM de Roland): si no, se copia al elegir General MIDI en el panel (unos segundos, cediendo al proxy de SD entre trozos). Cualquier `.sf2` de hasta 48 MB vale.

### 15.4. Protocolo 2 del bloque de comunicación (`midi_if.h`, `C1_PROTO = 2`)

Lo anterior no se mueve; detrás de `maquina[16]`: `sonido` (`C1_SND_MT32/CM32L/GM/OPL4`, 255 = el primero disponible; al abrir, el elegido de verdad), `entrada` (`C1_IN_OFF/MIDI/PAC`), `sf2 {addr, size}`, `voces_max`, `opll_escr` y `pac_notas` (estadística del conversor), `o4_aplic` y `o4_rech` (de la cabecera 2), `p99_x10` (percentil 99 del tiempo de render por bloque en la ventana de 128 bloques, en 0,1 % del plazo), `heap_usado`, `disp` (bit 0 ROM de MT-32, 1 CM-32L, 2 `.sf2` válido) y `o4_ok` (lo pone el núcleo 0: PL con MIDI 2, perfil con OPL4 y YRW801). El control alto que escribe el núcleo 1 es el de `ctl_hi` (puesto por el núcleo 0 según la entrada) con el nivel y **`o4_en` solo si el motor abierto es el OPL4**. `PARAR` ahora reescribe el control (con «Apagado» quita las interfaces). Con la entrada MIDI-PAC los bytes de las interfaces del MSX no se consumen.

### 15.5. El anillo de bytes con las dos clases de entradas

`ring_leer` (`midi_hw.cpp`) recorre el anillo de 1024 entradas una sola vez y reparte: `src` 1 y 2 a un búfer de bytes MIDI, `src` 3 (OPLL: dato `[7:0]`, registro `[15:10]`, hora de 32 kHz en `[63:32]`) a una lista de escrituras. `midi_fifo_leer` sigue existiendo (tira las de `src` 3). `pl_hora()` lee la hora del PL de la cabecera 1.

### 15.6. El conversor MIDI-PAC (`core1/midi_pac.cpp`)

Port **fiel** a C++ del prototipo `opll2midi.py` (en `tests/midi_host/pac_ref/`, con dos opciones de volcado y una guarda para la nota 128): los presets de la ROM del YM2413 (15 voces), la tabla de programas GM y de patches del MT-32 por preset, las 16 familias para las voces de usuario con su árbol de decisión (`classify`), el desplazamiento de octava por el máximo común divisor de los multiplicadores, el ritmo al canal 10 (BD 36, SD 38, TOM 45, CYM 49, HH 42, con apagado a los 80 ms), el reparto dinámico de 8 partes del MT-32 (canales 2-9, una parte libre por nota, LRU), el pitch bend de ±2 semitonos a partir del F-number y el bloque, el CC#11 desde la atenuación (3 dB por paso, curva GM) y la liberación (CC#72) en GM. **Destinos**: GM (9 canales fijos 1-9; también para el motor OPL4) y MT-32 (para MT-32 y CM-32L). El tiempo entra en ticks de 32 kHz del PL; las escrituras a menos de 2 ms se tratan como un solo cuadro del driver del MSX (un grupo se cierra a los 2 ms sin escrituras o a los 10 ms de duración: `pac::poll`), los eventos salen con tiempo en ms (el apagado de un golpe de ritmo con tiempo futuro, que el bucle del núcleo 1 retiene hasta que la hora del PL lo alcanza). **Arranque**: `pac::setup` manda el *GM System On* y la configuración de los canales (GM), o el reset del MT-32, la reserva de parciales (3 por parte y 8 para el ritmo), los canales de las partes y el rango del bend en la memoria de patches (MT-32). El volcado de 64 registros que hace el PL al subir `op_cap` entra como escrituras normales. Sin heap; matemáticas en `double` (unos microsegundos por nota).

### 15.7. Companion: ajustes, panel y ficheros

* **QSPI** (`qspi_cfg.c`): byte 27 = entrada (0, 1, 2), 28 = sonido (0-3 o 255), 29 = 27 xor 28 xor `0x6D`; una suma mala o fuera de rango da los valores de fábrica (Interfaz MIDI y el primero disponible). Se graban como el volumen (2 s después del último cambio, y todo el que graba el sector los lleva).
* **`midi.c`**: lee los ajustes, busca `/MT32/` y `/MIDI/` (`GM.SF2` o el primer `.sf2`, de 4 KB a 48 MB), carga el `.sf2` cuando hace falta (parando antes el núcleo 1, que lo lee en sitio), compone el control del PL, y con `midi_pon_entrada` / `midi_pon_sonido` / `midi_busca` (panel) manda `CARGAR`. Un PL sin MIDI 2 no puede tener MIDI-PAC ni OPL4 (se vuelve a Interfaz MIDI y «el primero disponible» sin cambiar lo guardado). Una tarjeta sin nada que tocar no para el motor abierto. Estado nuevo `MIDI_APAGADO`.
* **`midi_pag.c`** (página `PAG_MIDI` de `osd.c`): flechas arriba / abajo eligen la fila, izquierda / derecha cambian (saltando lo no disponible), **R** reset MIDI, **F** buscar otra vez las ROM y el `.sf2`, ESC vuelve. Muestra carga media, percentil 99, voces y bloques fuera de plazo (o las parejas OPL4 aplicadas y rechazadas; con MIDI-PAC, las escrituras del OPLL y las notas). La página de información conserva la línea «MIDI» (ahora con «apagado», «nada que tocar») y el volumen con las flechas, y la tecla M abre la página.
* **`core1_img.S` / `lscript.ld`**: `core1.bin` (ahora 228 KB) va a su propia sección `.core1img` detrás de `.data` en vez de `.rodata`; así `.rodata` acaba en `0x001EC000` y cabe entero en el megabyte con caché de `mmu.c` (antes pasaba de `0x00200000`).

### 15.8. Bancos (todos en WSL; los de `tests/` en verde)

`run_pac_host.sh` (el conversor frente al Python con los 6 VGM `mm_*.vgm` de MSXgl y los dos destinos: **12 de 12 iguales**, evento a evento), `run_gm_host.sh` (GeneralUser GS 2.0.3, el `deva_GM.mid` de 60 s: 13.918 mensajes, 32 voces como máximo, pico 28.741 / 32.767 sin muestras saturadas, silencio al final; heap 2,37 MB), `run_opl4_host.sh` (unitarias y los 5 `.mid` de la prueba: solo registros 08h-F7h y canales 8..23, número de onda antes de cada key on, ritmo de escritura), `run_midi2_host.sh` (el bucle: General MIDI, respaldo por la cadena, OPL4 con el anillo y la cabecera 2 simulados, MIDI-PAC con entradas `src` 3), `run_midi_host.sh` (el de Munt: sigue en 69 comprobaciones y el CRC `23541241`), `run_midi0_host.sh` (99 comprobaciones: `midi.c` con tarjetas con `/MIDI/`, Apagado, MIDI-PAC, OPL4, Dual) y `run_host_cfg.sh` (72). `ota_host/run_ota_host.sh` pide argumentos (un `BOOT_A.bin` y una carpeta de servidor): no se ha lanzado.

### 15.9. Medición en la placa del motor General MIDI

**Pendiente.** La placa no estaba en el JTAG cuando se intentó (el `hw_server` del puerto 3121 contesta, pero `targets` sale vacío: ni el PS ni el PL; reintentado después de unos minutos con el mismo resultado), y la regla era parar ahí. Está preparado: `core1/tools/run_core1_gm.tcl` (escribe el `.sf2` en `0x08000000` y el guion en `0x03600000`, lanza `core1_selftest.elf`, que hace de PL simulado, y lee carga media, pico, percentil 99, bloques fuera de plazo y subdesbordes), `core1/tools/mk_selftest_script.py` (guion desde un `.mid` o el peor caso `--peor32`: 11 canales con 3 notas, batería y pitch bend cada 10 ms) y `build_core1.sh selftest`. Para Munt la medición previa es 54-62 % de carga media y pico de 81-91 %.

### 15.10. Lo que no está o no se ha comprobado

* **Nada del MIDI 2 en la placa**: ni la medición del motor General MIDI (15.9), ni el arranque con el PL nuevo, ni el nivel y el sonido de ninguno de los tres motores a oído, ni el efecto de la caché L1 al leer el `.sf2` en sitio a 32 voces.
* **OPL4**: el nivel (`TL`) y la panoramica no están comparados con la referencia; no se ha comprobado que el PL acepte el orden de escritura (y que los 24 us de la carga de la cabecera de la onda queden cubiertos: entre la escritura de la onda y la primera de envolvente van 4 parejas, unos 28 us a 7 us por pareja, **con poco margen**). Los canales 8..23 chocan con programas de MSX que usen más de 8 voces de MoonSound.
* **MIDI-PAC**: el conversor es el del prototipo (decisiones de timbres mías); la hora del PL tiene 1 ms de resolución, así que el cierre de un grupo por silencio se retrasa hasta 1 ms; el ritmo de un cuadro de música muy cargado (hasta 60 parejas por cuadro) llega entero pero nunca se ha visto en vivo.
* Si se cambia el `.sf2` o las ROM sin pulsar **F** (buscar otra vez), no se enteran.
* `C1_WFI` sigue sin probar, igual que antes.
## 16. Implementacion del PL y builds de la Z1.4.13 (17/11/2026, FPGA_PATCH 9)

**Hecho tal como dice el apartado 14**, con estas precisiones de la implementacion:

* `fpga/zynq/opll_cap.v` (nuevo): emparejador y sombra del OPLL; la escritura se da por hecha al final del strobe del OPLL (el mismo `opll_req_n`, ya con la puerta del TR), con el a0 y el dato del ultimo ciclo activo. La sombra se pone a cero 64 ciclos tras el reset del bus y siempre esta al dia (aunque `op_cap` este a 0). El evento en vivo es de una sola plaza y el volcado de 64 va por la misma salida tras los eventos en vivo pendientes.
* `dbg_mailbox_axi.v`: FIFO de 32 entradas de 48 bits (`src[1:0]`, `reg[5:0]`, byte, marca); el byte del MIDI tiene prioridad sobre el evento del OPLL cuando coinciden en el mismo ciclo (el evento espera: `mi_op_take`). El control se lee ahora en 2 beats (+0x20 y +0x28). Cabecera 2 en +0x10 (se escribe tras la cabecera 1 en cada ronda). `o4_en = 0`: nada en cabeza, `o4_rd` sigue a `o4_wr` y los contadores a 0.
* `fpga/src/opl4_pcm.v` (bajo `MIDI_PL`; sin esa definicion el modulo es el de siempre, comprobado con `tb_slotrd` con y sin ella): arbitro del camino ARM -> OPL4 con **GAP de 128 ciclos de 54 MHz (2,37 us) entre toggles**, cola de 8 accesos del Z80 (escrituras y lecturas de 7Fh), secuencia atomica {A=4 reg, A=5 dato, restauracion del A=4 del Z80}, NEW2 forzado (A=2:05, A=3:03, restauracion del latch FM) al subir `o4_en` y restaurado al bajarlo, y tragado de la escritura al registro FM 105h que apagaria NEW2 mientras `o4_en`. Las restauraciones usan la copia de lo **ya enviado** al motor (no de lo que aun esta en la cola): un primer arbitro que restauraba el ultimo A=4 *visto* escribia el dato en cola en el registro equivocado; lo cazo `tb_opl4_arm` (fase C) y esta corregido.
* `top_zynq.v`: instancia de `opll_cap` junto al OPLL, `op_mute` a `clk_27m` (2 flops) y a cero en `opll_s/opll_sl/opll_sr`, cables del buzon y de `opl4_pcm`; sin `ENABLE_OPL4_WAVE` el camino se traga las entradas (`ao_pop = ao_v`). `build.tcl` anade `opll_cap.v` a la lista junto a `midi_if.v`.
* **Perfiles**: Estandar, Musica, TR y TRV llevan todo (el TR y el TRV tienen OPL4 de ondas; el Dual no lleva MIDI ni OPL4 y no cambia; ZX y CPC tampoco).

### 16.1. Bancos (todos con resultado favorable, 17/11/2026, Icarus en WSL Ubuntu-24.04)

| Banco | Resultado |
|---|---|
| `tb/tb_midi_mbox.v` (ampliado; `-DMIDI_PL`, con `opll_cap.v` y `midi_if.v`) | `TB_OK`: lo de antes (control, 11 bytes, marcas de 10 tics, PCM 1280 muestras/40 ms sin saltos) mas: `op_cap = 0` no captura; volcado de 64 entradas `src = 3` con los valores de la sombra al activar; 3 escrituras en vivo en orden (la de direccion 41h descartada); rafaga de 30 escrituras del OPLL con strobes de 36 ciclos mezcladas con 3 bytes MIDI sin perder ninguno; segundo volcado al repetir `op_cap`; ecos de la cabecera 2; anillo OPL4: 12 entradas entregadas en orden, contadores (10 aplicadas, 1 rechazada), nuevas entradas, sin firma en +0x28 no se consume, `o4_en = 0` hace seguir a `o4_rd` |
| `tools/opl4wave_sim/tb_opl4_arm.v` (`run_opl4_arm.sh`; opl4_pcm con `-DMIDI_PL` y el motor real) | `*** TODOS LOS TESTS PASAN ***` en las semillas 1, 2, 3, 7 y 11: A (el camino del Z80 sigue igual), B (NEW2 forzado, 144 aplicadas y 9 rechazadas de las esperadas), C (900 escrituras del ARM a los canales 8..23 mientras el Z80 escribe y relee 260 registros de los 0..7 con fase aleatoria; sin perdidas ni cruces y sin desbordar la cola), D (`o4_all`, tragado del apagado de NEW2, restauracion al bajar `o4_en`) |
| `tools/opl4wave_sim/tb_slotrd.v` con y sin `-DMIDI_PL` (semillas 1 y 2) | todos los tests pasan; `/WAIT` de 343 a 769 ns, 0 por timeout, **igual en las dos variantes** |
| regresion | `tb_mbox_wg`, `tb_mbox_tape`, `tb_mbox_tr` (con y sin `PERFIL_TR`), `tb_mbox_dual`, `tb_midi_if`, `tb_midi_rommap`: `TB_OK`; `check_ids.py`: OK |

No hay banco del `top_zynq.v` completo: la conexion del `opll_cap` al strobe real del OPLL, el silencio en el mezclador y el cableado del buzon al arbitro de `opl4_pcm` se han comprobado por sintesis (compila, enrutado y tiempos), **no por simulacion**.

### 16.2. Cifras (Vivado 2019.2, xc7z020, implementacion completa; «All user specified timing constraints are met» en los cuatro)

| Perfil | LUT | Registros | BRAM | DSP | Slices | WNS / WHS (ns) | .bit (B) | SHA-256 |
|---|---|---|---|---|---|---|---|---|
| Estandar | 46.595 (87,58 %) | 37.790 | 133,5 | 31 | 13.300 (100 %) | +0,590 / +0,035 | 2.654.354 | `d0e096a12aa2b04611373bc755af354d06b26b887df2d59155c8866982f60f14` |
| Musica | 44.567 (83,77 %) | 35.944 | 126 | 21 | 13.268 (99,76 %) | +0,555 / +0,036 | 2.678.542 | `615707f9d1ca0cbd9461b73039bf6eb16e5ee80fbd0ed1384ff618b15e2b819d` |
| TR (r8) | 30.395 (57,13 %) | 25.666 | 65 | 17 | 10.695 (80,41 %) | +0,751 / +0,036 | 2.609.538 | `bf3af91175a614400cd3a92b61d115e353c32248e16be796adb49e9df5bfe844` |
| TRV (r8) | 42.404 (79,71 %) | 33.237 | 114 | 19 | 13.147 (98,85 %) | +0,106 / +0,036 | 2.641.618 | `9f2c2ccaef277505f1c5c3799f444229500c283ca40a024a6b43370f20e937dd` |

*(Corregido el 17/11/2026: los SHA-256 de TR y TRV estaban mal transcritos en la primera version de esta tabla, un caracter de mas o de menos; los de ahora son los de los ficheros, comprobados con `Get-FileHash` y fijados en `build_z1413.py`.)* Frente a la Z1.4.12 (apartado 12): Estandar +160 LUT, +335 registros, mismos BRAM y DSP; TR +363 LUT, +322 registros, +1 DSP; TRV +573 LUT (+0,64 %), +334 registros, -11 DSP; Musica +476 LUT, +312 registros, **-5 DSP** (la sintesis ha pasado multiplicadores a LUT: no es funcional). El estandar sigue en el 100 % de slices y cierra con +0,590 ns; **el TRV es el mas justo (+0,106 ns)**. Los bitstreams anteriores se conservan como `*_z1412.bit` (mismo SHA-256 que el apartado 13). Dual, ZX y CPC no se han reconstruido.

### 16.3. Lo que no se ha comprobado

* **Nada en placa.** Ni la captura con un programa de MSX-MUSIC real, ni el silencio del OPLL, ni el camino ARM -> OPL4 con una MoonSound a escala (el banco usa el motor YMF278B simulado con una DDR de mentira de ondas vacias: no se ha oido nada).
* El camino ARM -> OPL4 no se ha probado con la YRW801 ni con las tablas de numeros de onda: el PL solo mueve registros.
* El valor del hueco entre toggles (128 ciclos) esta puesto con margen sobre el tiempo de la FSM del motor (~0,6 us), no medido en placa.
* El retardo de una lectura de 7Fh del MSX por culpa de una secuencia del ARM (hasta ~7 us mas) y el margen del /WAIT (19 us) estan estimados y probados en simulacion con el Z80 a 3,58 MHz de los bancos; el R800 del TR (strobes de 36 ciclos) no se ha probado contra este camino.
* `op_cap` no cubre un FM-PAC mapeado en memoria: este PL no lo tiene.

## 17. Paquete beta Z1.4.13 (17/11/2026, serie 2026111702; rehecho y publicado el 18/11/2026)

> **Al día 18/11/2026:** los apartados 17.3 a 17.7 describen el paquete de la noche del 17. El que se publicó es el rehecho el 18 con los arreglos del apartado 17.8: mismo PL, pack y perfiles, otro companion y fecha 2026-11-18. Las cifras buenas están en 17.8.

Script: `archivo/release/build_z1413.py` (calcado de `build_z1412.py`). Canal beta, versión Z1.4.13, serie **2026111702** (mayor que la 2026111701 de la Z1.4.12; la fecha es la del día en que se ejecuta, 2026-11-17, `datetime.date.today()`), 4 `BOOT.bin` y 6 perfiles. Origen del pack, la tabla de ondas, el FSBL y los bloques de datos de TR y TRV: los ficheros de la **Z1.4.12 publicada**, comprobados contra el manifiesto beta de https://msx.barcelona/wp-content/ota/zynq/beta/manifiesto.txt (tamaño y SHA-256 fijados en el script; el script se niega con otros). Notas del OSD: `MIDI: MT-32, GM u OPL4`, `MIDI-PAC: FM a MIDI`, `F12 M: pagina MIDI`.

### 17.1. Comprobación de los bitstreams

* SHA-256 de `msximus_zynq.bit`, `_musica`, `_tr_r8` y `_trv_r8` contra el apartado 16.2: coinciden (los de TR y TRV, una vez corregida la transcripción). Ningún fuente de `fpga/` (salvo bancos, `tools/`, `arm/` y `ota/`) es posterior a su `.bit`: el último cambio de RTL es el commit `ed9d04d` (22:55) y los `.bit` son de las 23:10 a las 23:38; solo los `ps7_init_*.tcl`, que genera el propio Vivado, son más nuevos. Árbol de trabajo limpio.

### 17.2. Dual, ZX y CPC: no se reconstruyen

* **¿Se ve `FPGA_PATCH` en esos perfiles?** Solo por el puerto 29h (`INP(&H29)`, `verpat_data` de `top_zynq.v`; el ZX y el CPC tienen su propio `top_zynq_*.v` sin ese puerto). Ni Ajustes, ni el panel, ni la OLED, ni la actualización por red lo leen: el companion cambia en el pack, en la DDR, las dos lecturas de Ajustes por la versión de `ota_info` (`ota_menu_version`, `ota.c`). El Dual de esta beta dirá 8 en el 29h (el de la Z1.4.12); no se ve en ningún sitio.
* **¿Cambió su RTL?** Con `iverilog -E` (`-DZYNQ=1 -DPERFIL_DUAL=1`, y los equivalentes `PERFIL_ZX` y `PERFIL_CPC`), entre `a661d4a` (Z1.4.12) y `HEAD`: `dbg_mailbox_axi.v` y `opl4_pcm.v` preprocesados salen **iguales, línea a línea sin contar las vacías**, para los tres perfiles; `top_zynq_zx.v` y `top_zynq_cpc.v` no cambian. En el `top_zynq.v` del Dual solo se añaden constantes a cero (`mi_op_* = 0`, `ao_* = 0`, sin `opll_cap` instanciado), el término `mi_opm_27[1]` del silencio del OPLL (un registro sin más asignación que su valor inicial 0: la síntesis lo poda) y `FPGA_PATCH` 8 → 9. Mismo resultado que el apartado 13 para la Z1.4.12.
* **Decisión**: se reutiliza el `.bit` de la Z1.4.12 del Dual (`32b0ade1…7d3b`, 48.393 LUT, 100 % de slices, WNS +0,417 ns), del ZX (`43e91e45…5dbd`) y del CPC (`0e5a3380…5742`). Se resella solo la cabecera del `.mxp` (serie y versión); el script comprueba que el `.bit` de `fpga/zynq` sigue siendo el contenido de su `.mxp` de la Z1.4.12 y que el resto del fichero es idéntico byte a byte. Quien quiera `FPGA_PATCH` = 9 en el Dual tendrá que gastar otra tirada de Vivado al 100 % de slices (no se ha intentado).

### 17.3. Particiones de cada BOOT frente a la Z1.4.12

| Partición | Carga | Z1.4.13 (B) | Z1.4.12 (B) | |
|---|---|---|---|---|
| fsbl | 00000000 | 98.316 | 98.316 | igual |
| PL estándar | 00000000 | 2.654.240 | 2.667.040 | **distinta** (FPGA_PATCH 9) |
| companion (código) | 00100000 | 966.752 | 1.116.096 | **distinta** |
| companion (datos) | 001ED000 | 230.208 | 2.408 | **distinta** (lleva `core1.bin`, 227.768 B, en su propia sección) |
| buzón a cero | 1FF00000 | 65.536 | 65.536 | igual |
| pack | 10F00000 | 524.288 | 524.288 | igual |
| yrw801 | 0F000000 | 2.097.152 | 2.097.152 | igual |
| ota_info | 00E10000 | 256 | 256 | **distinta** (`Z1.4.13`, `2026111702`, `beta`) |

Cada imagen mide 6.642.752 B (la Z1.4.12, 6.577.088 B; caben 8.323.072 B en la ranura B). Companion: `companion.elf` 1.342.212 B, particiones `31211886…59bc` (código) y `48f4b24a…4501` (datos); `core1.bin` en la partición de datos desde `288b380`.

### 17.4. Perfiles

| Perfil | PL | Fichero (B) | Contenido |
|---|---|---|---|
| MUSICA | nuevo | 1.289.216 | bin 2.678.432 B, sin bloques |
| DUAL | **Z1.4.12** | 1.437.696 | idéntico salvo la cabecera |
| TR | nuevo | 1.088.512 | bin 2.855.304 B con 7 bloques de datos (los de la Z1.4.12, byte a byte) |
| TRV | nuevo | 1.383.424 | bin 2.887.368 B con 7 bloques (idem) |
| ZX | **Z1.4.11/12** | 262.656 | idéntico salvo la cabecera |
| CPC | **Z1.4.12** | 379.392 | idéntico salvo la cabecera |

Seis perfiles, seis huecos de la TF1: queda llena; instalar uno libera antes uno de otra serie.

### 17.5. Bancos del companion (17/11/2026, WSL Ubuntu-24.04)

Compilación con `build.sh` sin errores (`companion.elf`, 1.194.512 B de texto). Todos los `run*.sh` de `arm/companion/tests` salen con código 0 y su recuento sin fallos: bootsd 139, cfg 72, cpc 90 (+ `TB_OK`), dual 569, `run_gm_host.sh` (`GM_OK`), `run_midi0_host.sh` 99, `run_midi2_host.sh` 30, `run_midi_host.sh` 69, `run_opl4_host.sh` (`OPL4_OK`), `run_pac_host.sh` (`PAC_OK`: 12 comparaciones iguales), mxpf 1045 + 3 + 21, inflate 57 bien y 105 rotos rechazados, `run_ota_sint.sh` (0 fallos), perfil (0 fallos), perfil_ota 227, `run.sh` (mandos, todo bien), zx_tape 138, tf2 98, tr (PASS), zx 130 y usb_vigila (343 sin fallos y su control negativo, que falla a propósito, 24). **No pasan o no se han podido lanzar** (no por esta rama; esos ficheros no cambian respecto a la Z1.4.12): `run_ota_host.sh` pide argumentos (un `BOOT_A.bin` y una carpeta de servidor con las imágenes «Z1.2.1-ota»), `run_host_yrw801.sh` no compila (`host_yrw801_test.c` usa `TR_BIOS_LECTURA`, que ya no existe en `tr_bios.h`) y `run_host_tape.sh` sin cintas no hace nada.

### 17.6. Verificación y kit

* Verificación independiente (no usa `build_z1413.py` ni `mxpf.py` ni `ota_publicar.py`): firma ECDSA P-256 del manifiesto con `fpga/zynq/ota/ota_publica.pem` (y con un byte cambiado deja de verificar), tamaños y SHA-256 de los 10 ficheros, que la carpeta del servidor tiene solo esos y el manifiesto, las 8 particiones de cada BOOT frente a la Z1.4.12 (solo cambian PL, companion y `ota_info`; el PL es el `.bit` con las palabras giradas, el companion los dos segmentos cargables de `companion.elf`), y la cabecera, el SHA-256 y la descompresión de cada `.mxp`, con su contenido igual al `.bit` (bootgen añade al final del `.bin` unas palabras NOP `20000000`: de 4 a 28 B). `ota_subir.py zynq/beta --prueba`: «manifiesto y 10 ficheros bien en local (32,4 MB)». No se ha subido nada.
* Kit de prueba desde la SD: `D:\proyectosAI\msx\campanas_tmp\z1413_prueba` (con su `LEEME.txt`). Lleva los 4 `BOOT`, los 6 perfiles, `MIDITEST.BAS`, `MIDIPAC.BAS` (OUT directos al OPLL, 7Ch/7Dh; sin ejecutar en ningún MSX), `MT32\` y `MIDI\` con su LEEME y sin ROM ni SoundFont.

### 17.7. Lo que no se ha comprobado

* **Nada en placa** (ver 16.3 y 15.10): ni el MIDI 2 con el PL nuevo, ni el arranque de esta imagen, ni los perfiles con el PL nuevo cargados por PCAP.
* `MIDIPAC.BAS` no se ha ejecutado en ningún MSX ni emulador.
* El kit y el manifiesto nombran la serie 2026111702, que aún no está en el servidor: los perfiles solo se pueden instalar desde la TF2.

### 17.8. Primera prueba en placa y arreglos (18/11/2026)

Albert arrancó el kit desde la SD con las ROM del MT-32 y GeneralUser GS en `/MIDI/GM.SF2`.

1. **«core 1 error» al arrancar con Sonido = General MIDI, y sin sonido.** `mmu_init` (`core1/main1.cpp`) solo ponía como memoria normal los MB `C1_MB_NORMAL_LO..HI`; la zona del `.sf2` (`C1_MB_SF2_LO..HI`, 0x08000000-0x0AFFFFFF) estaba en `midi_if.h` y en la cabecera de `main1.cpp` pero no en el código, así que quedaba strongly-ordered. TinySoundFont la lee con accesos desalineados, que en esa memoria dan siempre fallo de alineación: excepción y `C1_ST_EXC`. Arreglo: esos MB también normales (WBWA; solo se leen y `c1_dcache_flush` va en cada CARGAR). Con eso suenan MT-32, GM y OPL4.
2. **Diagnóstico sin JTAG.** `midi_info_t` lleva `err`, `exc_n`, `exc_lr` y `exc_far`, y la página MIDI pone el motivo detrás de «error del núcleo 1»: no arranca (sin `C1_MAGIC`), no da señales (latido parado), el motor no abre (`C1_ST_ERROR`) o excepción, con su número, `lr` y DFAR (IFAR si es un prefetch abort) en hexadecimal en la línea siguiente.
3. **Niveles muy distintos con el volumen a 8.** El GM se oía bien, el MT-32 algo bajo y el OPL4 casi nada.
   * **MT-32**: banco `lvl_host` (Munt y TinySoundFont con el código del núcleo 1, las 5 piezas `*_MT32.mid` / `*_GM.mid` de la prueba del MIDI-PAC): Munt salía de 4,5 a 7,2 dB de RMS por debajo del GM. `midi_core.cpp` le da ahora `C1_MUNT_GAIN` = 1,5 (con 2,0 quedaba ~2 dB por encima y con picos de −1 dBFS); con 1,5 la diferencia va de −2,0 a +1,2 dB (media −0,4) y los picos de Munt quedan por debajo de −3,5 dBFS. La de la reverb se pone igual con `ganancia()`: `Synth::open` la fija con `opened = false` y por eso Analog le aplica siempre el factor 0,68 de CM-32L; después de abrir, con una ROM de MT-32, ya no, así que se multiplica a mano para que k = 1 sea exactamente lo de `open`. En `modo_banco(true)` la ganancia vuelve a 1 y `run_midi_host.sh` sigue dando la referencia (69 de 69).
   * **OPL4**: `tl_de` (`midi_opl4.cpp`) sumaba `255 − volume_factor` como atenuación fija (con `vfac` = 200, 55 pasos de 0,375 dB: ~20 dB). Ahora sigue `snd_opl4_update_volume` de ALSA: `att = 0x7F − (0x7F − att) · vfac / 0xFE − 8` (el 8 es su `volume_boost`). Con CC7 = 100, CC11 = 127 y velocidad 100, de 77 pasos a 37: ~15 dB más. No se puede medir en el PC (el OPL4 suena en el PL); en la placa los tres quedan al mismo nivel de oído.
4. **Paquete rehecho y publicado.** Mismo PL, pack, tabla de ondas, FSBL y perfiles (solo cambia la fecha de su cabecera), companion nuevo: particiones `02804569…280a` (código, 967.352 B) y `ed5da535…9039` (datos, 234.304 B, con `core1.bin` de 231.864 B). Cada BOOT mide 6.647.424 B. Bancos: `run_midi0_host.sh` 99, `run_midi2_host.sh` 30, `run_midi_host.sh` 69, `run_opl4_host.sh` OPL4_OK. `ota_subir.py zynq/beta`: 10 de 10, manifiesto de la web igual al local (SHA-256 `8096c583…15af`, fecha 2026-11-18). Sin purgar: la web conserva las versiones anteriores.
