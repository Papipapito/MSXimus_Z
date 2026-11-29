# 16. El perfil ZX: un ZX Spectrum 48K / 128K

*(Desde la **Z1.4.11** (15/11/2026, serie 2026111501) el **ZX** es un perfil instalable como los demás: va en la tarjeta de TF1 como `.mxp`, se baja con F12 → P → S y se carga desde la página de perfiles. Cómo se usa está en el [capítulo 13 del manual](../manual/13-perfil-zx.md). Estado de las pruebas: la **imagen de prueba** (un `BOOT.bin` cuyo PL ya es el Spectrum, arrancado desde la SD; apartado 9.1) **se probó en placa el 15/11/2026 y funciona**. El camino **como perfil** (el `.mxp` cargado por PCAP desde el PL estándar) **aún no se ha probado en placa**, y tampoco el MSX de siempre con el companion de esta versión. El companion de la Z1.4.11 es el de la imagen probada en placa el 15/11 más tres retoques posteriores (la confirmación de la actualización con el ZX al encender, la tecla V y el nombre del perfil), **no probados en placa**.)*

El perfil **ZX** (`build.tcl … bit zx`) quita el MSX entero del PL y pone en su lugar un ZX Spectrum. De la plataforma se queda con todo lo que no es MSX: el PS y su DDR, el companion del ARM (teclado y mandos USB, las tarjetas, el panel F12, la red), el buzón, el puente HDMI con su frame buffer y la cinta virtual. Los ficheros `.TAP` y `.TZX` se eligen en el panel F12 y se cargan como una cinta de verdad.

## 1. Qué hay dentro

| Pieza | Fichero | Notas |
|---|---|---|
| La máquina | `fpga/zx/zx_spectrum.v` | Z80 (`G80a`, el de la casa), ULA, 128 KB de RAM y 48 KB de ROM en BRAM, puerto 7FFDh, AY (`YM2149`), teclado y Kempston |
| RAM de cuadro y barrido | `fpga/zx/zx_video.v` | 320 × 240 × 4 bits; fabrica un barrido con la forma del del V9968 para `msx2hdmi_v9968` |
| Top del perfil | `fpga/zynq/top_zynq_zx.v` | Módulo `top_zynq`, mismos pines. Relojes, buzón (HP2), `iosys` (panel F12), puente HDMI + compositor en modo 0 (como el TR sin V9990), frame buffer directo al GP1 |
| Restricciones | `fpga/zynq/top_zynq_zx.xdc` | Los pines de `top_zynq.xdc` y los grupos de reloj que existen aquí |
| ARM | `arm/companion/zx.c`, `tape.c`, `wavegame.c`, `osd.c` | Página del panel, navegador FAT de la TF2 y cinta TAP/TZX ([12](12-companion.md) 5.10, [10](10-cinta.md) 7) |

Ocupación (Vivado 2019.2, con una ROM de relleno): 5.416 LUT (10,2 %), 3.560 registros, 77 RAMB36 (55 %), 8 DSP. Timing: WNS +2,067 ns, WHS +0,083 ns. La build entera tarda unos 7 minutos.

## 2. Relojes y turbo

Toda la máquina va en `clk_54m`. Un acumulador de fase da el punto de píxel exacto de cada modelo: 54 MHz × 35000 / 270000 = **7,000000 MHz** (48K) y 54 MHz × 35469 / 270000 = **7,093800 MHz** (128K), con un ciclo de 54 MHz de vaivén (no importa: la imagen no sale directa, pasa por una RAM de cuadro). La CPU va a medio punto (3,5 / 3,5469 MHz): `clk_enable` del `G80a` en los puntos pares de la línea y `clk_falling` en los impares. El AY va a un cuarto del punto.

Con velocidad N (2..7) el acumulador avanza N veces más deprisa y **la máquina entera** va N veces más rápida: CPU, vídeo, interrupción y AY. Es el turbo de carga: el reproductor de pulsos del buzón avanza N ciclos de cinta por ciclo de reloj con la misma señal (`speed` → `tape_speed`), así que cualquier cargador (el de la ROM o uno propio) ve la cinta exactamente como a velocidad normal. Con el panel F12 abierto (`freeze`) el acumulador se para.

### 2.1. La cinta lleva motor automático

`zx_spectrum` sabe si alguien está leyendo la cinta: un cargador muestrea el puerto FEh sin parar (la ROM, cada 59 estados T) y un juego lee el teclado unas pocas veces por cuadro. Un nivel sube 256 por cada lectura de FEh y baja 1 por estado T:

- **Leyendo** (`hot`): el nivel llega a 16384 (unas 83 lecturas seguidas, 1,4 ms). Se apaga por debajo de 8192 (unos 16 ms sin lecturas).
- **Armada** (`armed`): los 3 segundos de máquina siguientes a la última vez que estuvo leyendo. En ese rato la cinta vuelve a andar a la **primera** lectura. Hace falta por la ROM: tras el primer flanco espera 1 s sin leer y al volver exige dos flancos en unos 1,7 ms; con el arranque lento no llegarían y empezaría de nuevo sin fin.
- No cuentan las lecturas con la parte alta de la dirección a 00h (todas las filas a la vez): son de los bucles de «pulsa una tecla». La ROM y casi todos los cargadores leen con 7Fh.

`tape_run` (leyendo, o armada con lecturas) es el «motor» del reproductor del buzón: **la cinta solo avanza mientras el Spectrum la lee**. Se para sola al acabar cada carga y sigue cuando el juego pide más, sin tocar nada. El turbo de carga (bits 19:17 de MBOX+0x2C) solo se aplica con una cinta puesta y leyendo o armada: el juego nunca corre acelerado más de esos 3 segundos de máquina (medio segundo de pared a ×6).

Si el ARM se retrasa escribiendo pulsos (la FIFO del reproductor se vacía con la cinta en marcha y el ARM no ha dicho «no hay más», bit 27 de MBOX+0x28), `tape_starve` congela la máquina hasta que llegan: una carga a ×6 no se rompe por un tropiezo del ARM.

Un bucle que lea FEh sin parar con otra fila (un «pulsa ESPACIO» hecho así) arranca la cinta por error; para eso están la pausa (P o F11) y el modo «cinta continua» del panel, que quita el motor automático.

## 3. La ULA

Numeración: `hc = 0` es el primer punto capturado de la línea (32 puntos de borde antes de la pantalla), la pantalla va en `hc` 32..287 y la línea dura 448 puntos (48K) o 456 (128K). `vc` 0..191 son las líneas de pantalla; el cuadro dura 312 líneas (48K) o 311 (128K). La interrupción empieza en `vc = 248, hc = 32` y dura 32 T (48K) o 36 T (128K): 14.336 / 14.364 estados T antes del primer punto de pantalla, como en la máquina de verdad.

Cada bloque de 8 puntos se prepara en el anterior: dirección del byte de imagen en el punto 2, se guarda en el 4 (y se pone la del atributo), el atributo se guarda en el 6 y al cambiar de bloque se cargan el registro de desplazamiento y el atributo. Entre poner una dirección y usar el dato hay dos puntos (al menos dos ciclos de 54 MHz, también con el turbo a tope).

**No hay contención**: la CPU no se frena al acceder a 4000h-7FFFh o a la ULA durante el dibujo. Los juegos funcionan; los efectos que cuentan estados T contra el haz (multicolor, bordes a medida) salen desplazados. El bus flotante es aproximado (en la zona de pantalla devuelve el último byte que leyó la ULA; fuera, FFh).

## 4. Puertos

| Puerto | Decodificación | Qué hace |
|---|---|---|
| FEh | A0 = 0 | Escritura: borde [2:0], MIC [3], altavoz [4]. Lectura: teclado [4:0] (filas por A8..A15), cinta en el bit 6 (si no suena la cinta, el eco del altavoz, como una placa *issue 3*), bits 5 y 7 a 1 |
| 7FFDh | A15 = 0, A1 = 0 (solo 128K) | Página en C000h [2:0], pantalla 5/7 [3], ROM [4], bloqueo [5] |
| FFFDh / BFFDh | A15 = 1, A1 = 0 | AY: registro y lectura (A14 = 1) / dato (A14 = 0). También en el 48K |
| 1Fh | A0 = 1, A7..A5 = 000 | Kempston `000FUDLR` de los dos mandos USB (cualquiera de los botones B, A, Y o X dispara) |

Memoria: 0000h ROM (48K: `48.rom`; 128K: ROM 0 o ROM 1), 4000h página 5, 8000h página 2, C000h la página elegida (0 en el 48K). El vector de la interrupción en IM 2 es FFh.

## 5. Teclado

El bitmap HID del buzón (los teclados USB y las teclas que pone el ARM) se traduce a las ocho medias filas en `zx_spectrum.v`:

| Tecla del PC | En el Spectrum |
|---|---|
| Letras, números, Intro, Espacio | Las mismas |
| Mayúsculas (cualquiera) | CAPS SHIFT |
| Ctrl o Alt (cualquiera) | SYMBOL SHIFT |
| Retroceso | CAPS + 0 (borrar) |
| Flechas | CAPS + 5 / 6 / 7 / 8 |
| Esc | CAPS + ESPACIO (BREAK) |
| Bloq Mayús | CAPS + 2 |
| Tab | CAPS + SYMBOL (modo extendido) |
| `,` `.` `;` `'` `/` `-` `=` | SYMBOL + N, M, O, 7, V, J, L |

## 6. Vídeo

`zx_spectrum` no genera barrido: escribe cada punto visible, con su coordenada, en la RAM de cuadro de `zx_video` (ventana de 320 × 240: la pantalla de 256 × 192 con 32 puntos de borde a los lados y 24 líneas arriba y abajo; 4 bits `{brillo, G, R, B}`). Al acabar la zona visible da un pulso.

`zx_video`, en `clk_86` y con el mismo `ce86` del V9968, saca con cada pulso un cuadro con la forma que sabe capturar `msx2hdmi_v9968`: HS y VS activos a 1, 640 columnas por línea (cada punto, dos columnas) y 480 líneas (cada línea, dos veces), a 1.368 puntos por línea. Un cuadro de salida dura unos 15,4 ms, menos que uno del Spectrum, y su lectura va por delante de la escritura del siguiente: no hay rotura de imagen. Con el turbo llegan varios pulsos durante un cuadro de salida y se quedan en uno pendiente.

El puente va como en el perfil TR sin V9990 (`EXT_COMPOSE`, `WINDOW`, compositor en modo 0, HDMI libre a 60,000 Hz, frame buffer de tres huecos en la DDR por el GP1) con `fs43 = 1` y `hires512 = 1`: **960 × 720, cada punto del Spectrum 3 × 3 píxeles exactos**, sin Scale3x. El bit 20 de MBOX+0x2C lo estira a 16:9 (1280 × 720). A 50 Hz de origen el frame buffer repite un cuadro de cada seis.

## 7. El buzón en este perfil

| Dónde | Qué |
|---|---|
| MBOX+0x1C bit 0 | `MSX_RUN`: a 0 la máquina está en reset (también con el botón K2 pulsado, que va al mismo reset). El modelo se toma mientras dura el reset |
| MBOX+0x2C [31:16] | bit 16 = 128K, bits 19:17 = turbo de carga (0/1 = no, 2..7 = ×N mientras se lee la cinta), bit 20 = imagen a 16:9. La mitad baja sigue siendo la de vídeo de siempre |
| MBOX+0x28 y anillo MBOX+0xA0000 | La cinta, igual que en el MSX, con las duraciones siempre a velocidad real. El «motor» es `tape_run` y nunca con el panel abierto; `sin_motor` (bit 29) lo salta. Bit 27 (solo ZX) = el ARM no tiene más pulsos por ahora |
| MBOX+0x60 | `{PC de la última M1 [31:16], último 7FFDh [15:8], leyendo [7], armada [6], turbo en curso [5], último OUT a FEh [4:0]}` |
| MBOX+0x64 | `{entradas en LD-BYTES (0556h) con la ROM del BASIC 48 paginada [31:24], lecturas de FEh en el último cuadro [23:8], cuadros [7:0]}`. Los cuadros (parados en reset y con el panel F12 abierto) son la señal de vida con la que `confirmar_poll` confirma una ranura B recién grabada cuando corre este perfil: 20 s seguidos avanzando ([capítulo 11](11-actualizacion.md), apartado 7) |
| MBOX+0xCC bit 4 | 1 = este PL es el perfil ZX (`zx_activo()` del companion) |

HP0, HP1, HP3 y GP0 no tienen maestro; `IRQ_F2P` va a 0 (no hay proxy de SD); la UART1 del PS va directa a los pines del ESP. Los cuatro LED del PL dicen: cinta en marcha (W13), nivel de la cinta (V12), máquina 128K (U12) y un latido de 1 Hz (T12).

## 8. Las ROM

Las tres ROM (`48.rom`, `128-0.rom` y `128-1.rom`, 16 KB cada una) son de Amstrad. **Amstrad ha dado permiso para redistribuir las ROM del ZX Spectrum, de las que conserva el copyright.** **No están en el repositorio**: van en `fpga/zx/rom/` (ignorada por git) y se pasan a hex con `fpga/zx/tools/rom2hex.py`:

```
python fpga/zx/tools/rom2hex.py fpga/zx/rom/48.rom    fpga/zx/rom/zx48.hex
python fpga/zx/tools/rom2hex.py fpga/zx/rom/128-0.rom fpga/zx/rom/zx128_0.hex
python fpga/zx/tools/rom2hex.py fpga/zx/rom/128-1.rom fpga/zx/rom/zx128_1.hex
```

`build.tcl` comprueba que existen y el hook de síntesis las copia al run (`zx_rom/`), que es de donde las lee el `$readmemh` de `zx_spectrum.v`. Quedan dentro del bitstream y, con él, dentro del `.mxp` del perfil que se publica (apartado 9): por eso la nota de Amstrad va también en el manual y en los README.

## 9. Construcción

```
cd fpga/zynq
vivado -mode batch -source build.tcl -tclargs bit zx        # msximus_zynq_zx.bit, *_zx.rpt
arm/companion/build.sh                                       # el companion (el mismo para todos los perfiles)
```

**Como perfil (desde la Z1.4.11).** `archivo/release/build_z1411.py` monta la versión entera: los cuatro `BOOT.bin` de la Z1.4.9 con el companion nuevo y su `ota_info` (el PL estándar, el FSBL, el pack y la tabla de ondas no cambian), los cuatro perfiles de siempre resellados con la serie nueva y el perfil **ZX**, que sale de `msximus_zynq_zx.bit` empaquetado como `PERFIL_ZX_Z1.4.11.mxp` con las funciones de `tools/mxpf.py` (id `ZX`, la serie de la versión, sin bloques de datos, zlib; el formato, en el [capítulo 12](12-companion.md), apartado 5.9). El guion exige que el PL del ZX sea, por su SHA-256, el de la imagen de prueba que se probó en placa. El companion no es byte a byte el de esa imagen: es el de la imagen probada en placa el 15/11 más tres retoques posteriores (la confirmación de la actualización con el ZX al encender, la tecla V y el nombre del perfil), no probados en placa. Lo deja todo en `files/z1411/` y en `fpga/zynq/ota/servidor/zynq/`, con el manifiesto firmado. El companion lo instala en un hueco de la TF1 y lo carga por PCAP igual que los otros; `zx_activo()` (MBOX+0xCC bit 4) se lee en vivo, así que la página y la cinta del Spectrum aparecen en cuanto el PL cargado es este. Se publica como cualquier perfil: una línea `perfil=` en el manifiesto firmado ([capítulo 11](11-actualizacion.md), apartado 9).

### 9.1. La imagen de prueba

```
cd fpga/zynq/arm/boot
MSXIMUS_BIOS_PRIV=… BIT=../../msximus_zynq_zx.bit OTA_VERSION=ZX-prueba OTA_CANAL=beta ./make_boot.sh
```

Es un `BOOT.bin` completo cuyo PL es el Spectrum; sirve para probar el perfil sin tarjeta de perfiles ni PCAP, y es lo que se probó en placa el 15/11/2026 (con el companion de antes de los tres retoques del apartado 9). Se prueba **arrancando desde la SD** (SW1 en SD, `BOOT.bin` en la raíz de la TF1): no se graba nada en la QSPI y al volver SW1 a QSPI la placa es la de siempre. Con el PL ZX ya en el `BOOT.bin` el companion se salta el «perfil al arrancar». **No hay que usar la página de actualización (U) con SW1 en SD**: instalaría esta imagen en la ranura A.

## 10. Bancos

| Script | Qué comprueba |
|---|---|
| `fpga/zx/tb/run_zx.sh` (xsim; el `G80a` es VHDL) | Con una ROM de prueba: RAM, pantalla y atributos, lectura del teclado, interrupciones, la RAM de cuadro, que el barrido de `zx_video` se captura con la lógica de `msx2hdmi_v9968` (307.200 puntos por cuadro, 153.600 capturados) y que el motor de la cinta arranca cuando el programa se pone a leer FEh. `TB_OK` |
| `run_zx.sh --real [--128] [--tap f.tap]` | Las ROM de verdad: arranque y, con `--tap`, `LOAD ""` tecleado (o Intro sobre «Tape Loader» en el 128K) y la cinta entera con un modelo del reproductor del buzón (motor y velocidad); vuelca la pantalla a `frame.png`. Con cinta, `TB_OK` pide una entrada en LD-BYTES por bloque y que la máquina no deje de leer con la cinta a medias. Como el motor para la cinta cuando el programa ya está cargado, la pausa final no se consume nunca: el banco lo da por «cinta parada» a los 0,5 s sin motor (el ARM hace lo propio a los 3 s, `zx_visto && !zx_vivo`). Mientras corre va escribiendo `progreso.txt`. El 15/11/2026 cargó y ejecutó un TAP de prueba en el 48K y en el 128K (unos 19 min cada pasada con `--pilot 900`) |
| `fpga/zx/tb/run_zx_hdmi.sh` (Verilator en WSL) | El camino de la imagen, cableado como en `top_zynq_zx.v`: un generador con la temporización de la ULA → `zx_video` → `msx2hdmi_v9968` (frame buffer en una DDR de mentira) → `v9991_compose`, hasta el píxel que entra al HDMI. Compara cuadros píxel a píxel a velocidad normal (960 × 720, cada punto 3 × 3; con `+WIDE=1`, 1280 × 720), con el turbo y a la vuelta del turbo. `TB_OK` |
| `arm/companion/tests/run_host_zx_tape.sh` | TAP y TZX a pulsos y de vuelta a bytes con un decodificador de referencia; turbo; bucles, saltos, 0x19, CSW |
| `arm/companion/tests/zx_host/run_host_zx.sh` | El navegador FAT, la página del panel y la secuencia de carga |

## 11. Pendiente

- Probar en placa el perfil **cargado como perfil** (el `.mxp` de la TF1 por PCAP, desde el PL estándar): la imagen de prueba sí se ha probado (15/11/2026), ese camino no.
- Probar en placa los tres retoques del companion posteriores a esa imagen: que una ranura B recién grabada se confirma con el ZX como perfil al encender (20 s de cuadros), que la tecla V de la página de información no hace nada con este perfil y el nombre «Spectrum» en las páginas de perfiles.
- La máquina (48K / 128K), el turbo, el tipo de cinta y el 16:9 no se guardan: `zx_init` los pone de fábrica (48K, turbo, cinta automática, 4:3) en cada arranque y en cada carga del PL (`pl_resembra`). Guardarlos entre encendidos queda pendiente.
- La contención de la ULA y un bus flotante exacto.
- Carga instantánea de los bloques de velocidad normal (trampa en LD-BYTES).
- Salida HDMI a 50 Hz para este perfil (hoy el frame buffer repite un cuadro de cada seis).
- Instantáneas (`.SNA`, `.Z80`), disco del +3, ULAplus.
