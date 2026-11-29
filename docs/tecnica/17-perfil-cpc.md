# 17. El perfil CPC: un Amstrad CPC 6128

*(**Rama de trabajo** (`feature/perfil-cpc`, sale de la Z1.4.11). Un perfil «Amstrad CPC 6128» que llegará con la **Z1.4.12**: la máquina arranca hasta el «Ready» del BASIC **en simulación**, con teclado, vídeo y sonido, y con **cinta `.CDT`**, **discos `.DSK`** (A: y B:, con la ROM del AMSDOS) y **companion** (`cpc.c`: página del panel F12). Se ha sintetizado y cierra tiempos. **No se ha probado en placa** (ni el `BOOT.bin` ni el `.mxp` se han cargado nunca en la Zynq). Manual de usuario: [capítulo 14](../manual/14-perfil-cpc.md).)*

El perfil **CPC** (`build.tcl … bit cpc`) quita el MSX entero del PL, como el [ZX](16-perfil-zx.md), y pone en su lugar un Amstrad CPC 6128: el núcleo de [Amstrad_MiSTer](https://github.com/MiSTer-devel/Amstrad_MiSTer) (GPL v2+: Gate Array, CRTC, PPI, MMU, AY y el Z80 `T80pa`) con una memoria, un teclado, un vídeo y un buzón a medida de esta plataforma. De la plataforma se queda con todo lo que no es MSX: el PS y su DDR, el companion del ARM, el buzón, el puente HDMI con su frame buffer. Se hace con el mismo molde que el perfil ZX (`top_zynq_cpc.v` es `top_zynq_zx.v` con el Spectrum cambiado por el CPC).

## 1. Qué hay dentro

| Pieza | Fichero | Notas |
|---|---|---|
| El núcleo del core | `fpga/cpc/mister/` (`ORIGEN.txt`) | `Amstrad_motherboard.v`, `GA40010/`, `UM6845R.v`, `i8255.v`, `Amstrad_MMU.v`, `YM2149.sv`, `T80/`. Copia del core (commit `6c2c39b`) con los cambios mínimos anotados en `ORIGEN.txt` |
| La máquina | `fpga/cpc/cpc_machine.v` | Reloj de 16 MHz, ROM y RAM en BRAM, matriz de teclado, mandos, audio, telemetría |
| RAM de cuadro y barrido | `fpga/cpc/cpc_video.v` | Captura del Gate Array anclada al sincronismo, 640 × 240 × 5 bits; fabrica un barrido con la forma del del V9968 para `msx2hdmi_v9968` |
| Top del perfil | `fpga/zynq/top_zynq_cpc.v` | Módulo `top_zynq`, mismos pines. Relojes, buzón (HP2), `iosys` (panel F12), puente HDMI + compositor en modo 0, frame buffer directo al GP1 |
| Restricciones | `fpga/zynq/top_zynq_cpc.xdc` | Las del ZX (mismos pines y los mismos grupos de reloj) |
| Marca del perfil | `fpga/zynq/dbg_mailbox_axi.v` (`PERFIL_CPC`) | MBOX+0xCC bit 5 |
| Controlador de disco | `fpga/cpc/mister/u765/u765.sv` | El NEC µPD765 con unidades EDSK del core (GPL v2+, Gyorgy Szombathelyi); un solo cambio (`ORIGEN.txt`) |
| Discos en la DDR | `fpga/cpc/cpc_fdd_axi.v` | Maestro AXI3 en HP0 (`clk_54m`) que sirve al u765 las imágenes `.DSK` de la DDR y recibe sus escrituras (apartado 13) |
| Companion (ARM) | `fpga/zynq/arm/companion/cpc.c`, `cpc.h` | Perfil, navegador, discos, cinta y teclas automáticas (apartado 14) |

Ocupación (Vivado 2019.2, `bit cpc`, con las ROM de verdad, con el AMSDOS y el disco): **8.678 LUT** (16,31 %; 823 de ellas son memoria distribuida: el puente HDMI y las matrices del u765), **6.320 registros**, **92 RAMB36** (65,7 %: 44 de `cpc_machine` —32 de RAM y 12 de ROM con el AMSDOS—, 25 de la RAM de cuadro, 18 del puente, 1 del OSD y el resto del u765) y 3 RAMB18, **9 DSP**. Timing: **WNS +2,003 ns**, **WHS +0,062 ns**, todas las restricciones cumplidas, en 10 minutos de construcción. Antes del disco (hito 1) eran 5.891 LUT y 84 RAMB36: el u765 y `cpc_fdd_axi` suman unas 2.800 LUT (las matrices de estado por sector del u765 salen en registros: «3D RAM … implemented in registers»). El ZX ocupa 5.416 LUT y 77 RAMB36 (capítulo 16).

## 2. Relojes

Toda la máquina va en `clk_54m`, con habilitadores. Un acumulador de fase da el `ce16`: 54 MHz × 8 / 27 = **16,000000 MHz** exactos (un pulso cada 3 o 4 ciclos). Es el `cen_16` que espera el Gate Array: de ahí saca el resto, como en el CPC de verdad (la secuencia `S` de 8 biestables da 16 estados por microsegundo):

- CPU a 4 MHz: `phi_en_p` / `phi_en_n` (uno cada 2 `ce16`, alternos). El Gate Array frena la CPU con `READY` en los accesos a memoria y a E/S para sincronizarla con el acceso del vídeo (la contención del CPC, ya incluida en el core).
- CRTC y AY a 1 MHz: `cclk_en_p` / `cclk_en_n`.

El core original corre a 64 MHz (4 ciclos por `ce16`); lo que no lleva habilitador (los detectores de flanco de `syncgen_sync`, `casgen_sync` y los latches `rslatch`) mira `clk` directamente y funciona igual con 3,375 ciclos de media (comprobado en simulación: 312 líneas de 1.024 `ce16` por cuadro, 50 Hz). Con el panel F12 abierto (`freeze`) el acumulador se para. No hay turbo.

## 3. Qué es del core y qué es nuestro

Del core, tal cual: el Gate Array (secuenciador, generador de sincronismos e interrupción, registros de tintas, decodificador RGB), el CRTC UM6845R (tipo 1, el valor por defecto del core), el PPI 8255, el AY (`YM2149.sv`), la MMU del 6128, el u765 (el controlador de disco: un cambio mínimo, apartado 13) y el `T80pa` (Z80 con la espera de memoria y E/S y la carga de registros para los `.SNA`).

Cambiado en el core (`ORIGEN.txt`): `Amstrad_motherboard.v` sin `hid.sv` (teclado PS/2) ni `crt_filter.v` (el filtro de sincronismo del escalador del MiSTer), con la matriz de teclado como puerto, y tres arreglos para que Vivado y xsim lo lean (`.do` → `.\do `, `busrq_n(1'b1)`, declaraciones al principio); `rslatch.v` con los parámetros delante. Ningún cambio de lógica.

Nuestro: todo lo de alrededor (`cpc_machine.v`, `cpc_video.v`). **No** se usa el `YM2149` ni el Z80 (`G80A`) de la casa que usa el Spectrum: el `T80pa` del core trae la espera y la carga de registros que hará falta para los `.SNA`, y los nombres de entidad (`T80`, `YM2149`) chocan con los de la casa, así que `build.tcl` cambia la lista del VHDL en este perfil (los del core en lugar de los suyos).

## 4. Memoria y puertos

- **RAM**: 128 KB (64 KB base + 64 KB del 6128) en 65.536 palabras de 16 bits con escritura por byte (32 RAMB36). El segundo puerto lee de una vez las dos mitades de cada palabra de vídeo, que es lo que pide el Gate Array (`vram_addr` de 15 bits, 16 bits de datos). La **expansión de 512 KB no existe**: lo que la MMU direcciona fuera de los 128 KB lee FFh y no se escribe (así un programa que la busque no encuentra nada y no estropea la memoria de la máquina).
- **ROM**: OS (16 KB, ROM baja, 0000h-3FFFh) y BASIC 1.1 (ROM alta 0). El AMSDOS (ROM alta 7) entra con `WITH_AMSDOS = 1`, que es lo que pone `top_zynq_cpc.v` junto con `WITH_FDC = 1`; **por defecto de `cpc_machine` no está** (sin controlador el AMSDOS se quedaría esperando a uno que no contesta). Una ROM alta que no existe (cualquier número que no sea 0 o 7) lee el BASIC, como hace el core. Con el AMSDOS la ROM pasa de 8 a 12 RAMB36. Con el AMSDOS puesto y sin controlador el arranque llega igual al «Ready» (simulación, apartado 11).
- **Puertos** (los del CPC, decodificados por el core): `7Fxx` Gate Array (tintas, modo, ROM y paginación), `BCxx`/`BDxx` CRTC, `F4xx`-`F7xx` PPI (A: AY, B: sincronismo vertical, cinta y jumpers, C: AY, teclado y motor del casete), `DFxx` ROM alta. El FDC (con `WITH_FDC = 1`): `FA7E` motor de las unidades (bit 0, cualquier dirección con A10 = A8 = A7 = 0), `FB7E` estado y `FB7F` datos (A10 = 0, A8 = 1, A7 = 0; A0 elige estado o datos), como en `Amstrad.sv`. Todo lo demás sin dueño lee FFh.
- PPI B: jumpers `1111` (fabricante Amstrad, 50 Hz).

## 5. Teclado

La matriz de 10 filas × 8 del CPC sale del bitmap HID del buzón (el mismo que traduce `zx_spectrum.v`). La fila la elige el PPI C[3:0] y se lee por el puerto A del AY (registro 14). La traducción es **por posición física de una tecla de teclado americano** y los símbolos salen como en el CPC (en un teclado español habrá que aprender dónde están):

| Tecla del PC | En el CPC |
|---|---|
| Letras, números, Espacio, Tab, Esc | Las mismas (Tab = TAB, Esc = ESC) |
| Intro / Intro del teclado numérico | RETURN / ENTER |
| Retroceso / Supr | DEL / CLR |
| Insert, Alt (cualquiera) | COPY |
| Mayúsculas (cualquiera) | SHIFT; Bloq Mayús = CAPS LOCK |
| Ctrl (cualquiera) | CTRL |
| Flechas | Cursores |
| F1..F9, F10 | f1..f9, f0 (el teclado numérico 1..9, 0 también). **F12 es del panel del companion**; F11 no hace nada |
| `-` `=` | `-` `^` |
| `[` `]` `\` y `` ` `` | `@` `[` `]` y `\` |
| `;` `'` | `;` `:` |
| `,` `.` `/` | `,` `.` `/` (la `/` del teclado numérico también) |

La matriz entera (fila = valor de PPI C[3:0]; bit 7 a la izquierda, bit 0 a la derecha; la tecla del PC va entre paréntesis cuando no se llama igual):

| Fila | Bit 7 | 6 | 5 | 4 | 3 | 2 | 1 | 0 |
|---|---|---|---|---|---|---|---|---|
| 0 | f. (`.` num.) | ENTER (Intro num.) | f3 (F3, num. 3) | f6 (F6, num. 6) | f9 (F9, num. 9) | cursor abajo | cursor der. | cursor arriba |
| 1 | f0 (F10, num. 0) | f2 (F2, num. 2) | f1 (F1, num. 1) | f5 (F5, num. 5) | f8 (F8, num. 8) | f7 (F7, num. 7) | COPY (Insert, Alt) | cursor izq. |
| 2 | CTRL | `\` (`\` ISO, `` ` ``) | SHIFT | f4 (F4, num. 4) | `]` (`\`) | RETURN (Intro) | `[` (`]`) | CLR (Supr) |
| 3 | `.` | `/` (`/`, num. `/`) | `:` (`'`) | `;` (`;`) | P | `@` (`[`) | `-` (`-`, num. `-`) | `^` (`=`) |
| 4 | `,` | M | K | L | I | O | 9 | 0 |
| 5 | ESPACIO | N | J | H | Y | U | 7 | 8 |
| 6 | V | B | F | G | T | R | 5 | 6 |
| 7 | X | C | D | S | W | E | 3 | 4 |
| 8 | Z | CAPS LOCK (Bloq Mayús) | A | TAB | Q | ESC | 2 | 1 |
| 9 | DEL (Retroceso) | mando 1: (sin uso) | mando 1: disparo 1 | mando 1: disparo 2 | mando 1: derecha | mando 1: izquierda | mando 1: abajo | mando 1: arriba |

(El mando 2 repite los bits 0..5 en la fila 6, sumados a V B F G T R 5 6.)

Joysticks: el del buzón (formato SNES) en la fila 9 (mando 1) y la fila 6 (mando 2): arriba, abajo, izquierda y derecha en los bits 0..3, disparo 2 (A, X) en el 4 y disparo 1 (B, Y) en el 5. *(Qué bit es cada disparo, según lo que recuerdo de CPCWiki: sin comprobar con el hardware.)* Los dos mandos y el teclado comparten filas (se suman), como en la máquina.

## 6. Vídeo

`cpc_machine` no genera barrido: saca el sincronismo (`HSYNC` y `VSYNC` del Gate Array), el `ce16` y el color (los tres canales del Gate Array, cada uno con tres niveles: 0, 50 % o 100 %, o sea los 27 colores de la paleta). `cpc_video` captura un punto por cada `ce16` (un punto del CPC en el modo 2, dos `ce16` por punto en el 1, cuatro en el 0: el Gate Array ya los repite) y lo coloca **por el sincronismo, no por el CRTC**: la columna se cuenta desde la subida de `HSYNC` y la línea desde la de `VSYNC` (que cuenta `HSYNC`), como un monitor. Así los trucos de CRTC (R2, R7, cambios de anchura, rasters) salen donde saldrían en un monitor. Sin `VSYNC` durante 400 líneas, `cpc_video` sigue con un cuadro propio.

- **Ventana**: 640 columnas × 240 líneas, a partir de `XOFF` = 270 `ce16` tras la subida de `HSYNC` y `YOFF` = 50 líneas tras la de `VSYNC` (medidos en simulación con el firmware del 6128 y la pantalla de siempre: R1 = 40, R6 = 25). Las 640 columnas son la zona de imagen de 40 caracteres, **sin borde lateral**; las 240 líneas llevan 20 de borde arriba y 20 abajo. La imagen empieza en el `ce16` 271 en el modo 1 y en el 270 en el modo 2 (un punto antes; el modo 0 no se ha medido), así que 270 deja entera la del modo 2 y en el modo 1 recorta la última columna (media columna de punto del borde de un carácter). Es el hueco que tiene la RAM de cuadro del puente (640 columnas); un borde lateral exigiría un puente más ancho.
- **RAM de cuadro**: 640 × 240 × **5 bits** (25 RAMB36): el índice de color r·9 + g·3 + b (niveles 0, 1, 2), no el RGB. La paleta a RGB (la de `color_mix.sv` del core, medida por grimware.org, valores de 8 bits recortados a 6) se aplica al leer. El puente acepta 6 bits por canal desde el ZX, así que no hizo falta tocarlo.
- **Barrido de salida**: el de `zx_video.v` (HS y VS activos a 1, 640 columnas por línea y 480 líneas —cada una dos veces—, 1.368 puntos por línea, ~15,4 ms por cuadro) con una columna distinta por punto (el ZX repetía cada punto dos veces). El escritor va 4,6 ms por detrás del lector y a la misma cadencia (64 µs por línea): nunca lo adelanta, no hay rotura.
- **HDMI**: como el ZX: puente `msx2hdmi_v9968` con `fs43` y `hires512` (960 × 720; con el bit 20 de MBOX+0x2C, 1280 × 720). **Ojo, 4:3**: 640 columnas en 960 píxeles son 1,5 píxeles por columna, o sea columnas de 1 y de 2 píxeles que se alternan; en el ZX no se nota (cada punto son dos columnas iguales) pero en el modo 2 del CPC (una columna por punto) el texto saldrá irregular. En 16:9 son exactamente 2 píxeles por columna (comprobado en simulación, apartado 11). Habrá que ver en placa cuál se prefiere. A 50 Hz de origen el frame buffer repite un cuadro de cada seis.

## 7. Sonido

El AY del core, en estéreo ABC como el original: izquierda = A + B/2, derecha = C + B/2 (8 bits sin signo por canal). `cpc_machine` lo escala ×128 y le quita la continua con un paso alto de ~8 Hz, a ~52,7 kHz, igual que el Spectrum, y lo manda a la misma entrada de audio del puente. Sin cinta (la salida del casete, `tape_out`, no suena todavía).

## 8. El buzón en este perfil

| Dónde | Qué |
|---|---|
| MBOX+0x1C bit 0 | `MSX_RUN`: a 0 la máquina está en reset (también con K2). Al soltarlo la máquina sale del reset ~0,6 ms después |
| MBOX+0x2C bit 20 | Imagen a 16:9. El resto de bits (los del modelo y el turbo del ZX) no se usan |
| MBOX+0x28 y anillo MBOX+0xA0000 | La cinta, como en el MSX (el motor es el PPI C4): el reproductor del buzón solo avanza con `tape_play` y el motor en marcha. `tape_in` solo llega al PPI si hay cinta puesta (apartado 12) |
| 0x1FA00000 | Bloque de control (ARM → PL, 0x00..0x1F) y de estado (PL → ARM, 0x40..0x5F) de los discos (apartado 13). Hasta la fusión con el MIDI (17/11/2026) estaba en 0x1FFC0000, que es `MIDI_BASE` (capítulo 18): el companion es uno solo y los dos se habrían pisado |
| 0x1F800000 / 0x1F900000 | Imagen del disco de A: / de B: (1 MB cada una) |
| 0x1FE00000 | `TAPE_BUF`: el `.CDT` entero (hasta 1 MB), como en el ZX |
| MBOX+0x60 | `{PC de la última M1 [31:16], modo de vídeo [11:10], motor del casete [4]}` (el resto a 0) |
| MBOX+0x64 | `{escrituras al AY (registro y dato, mod 256) [31:24], cuadros [7:0]}`. Los cuadros (`VSYNC` del Gate Array: parados en reset y con el panel F12 abierto) son la señal de vida con la que `confirmar_poll` confirma una ranura B recién grabada: 20 s seguidos avanzando ([capítulo 11](11-actualizacion.md), apartado 7) |
| MBOX+0xCC bit 5 | 1 = este PL es el perfil CPC. Comprobado en `dbg_mailbox_axi.v`: en los demás perfiles el bit 5 es 0 constante (el 4 es el del ZX) |

**HP0 es de los discos** (`cpc_fdd_axi`, a `clk_54m`: `HP0_ACLK` pasa de `fclk0` a `clk_54m`); HP1, HP3 y GP0 no tienen maestro; la UART1 del PS va directa a los pines del ESP. Los cuatro LED del PL: cinta puesta (W13), nivel de la cinta (V12), motor del casete (U12) y un latido de 1 Hz (T12).

## 9. Las ROM

La ROM del CPC 6128 (OS, BASIC 1.1 y AMSDOS) es de Amstrad (con el BASIC de Locomotive Software). **Permiso de redistribución**: en 1999 Cliff Lawson, de Amstrad, dio permiso para redistribuir el material del CPC como el del Spectrum, sin cambiar los avisos de copyright y reconociendo en el programa o la documentación el permiso de Amstrad (que conserva sus derechos), y **advirtió de que Locomotive Software tiene parte del copyright del CPC** y que conviene pedirle también permiso. Esto es lo que dicen las copias del permiso que circulan (por ejemplo `amstrad.eu`, `COPYRIGHT.TXT`, y la documentación de DeZog); **el texto original no está en este repositorio** y las fuentes no coinciden en cuál de las dos empresas tiene el copyright de qué pieza (firmware o BASIC). **Queda por resolver el permiso de Locomotive antes de publicar el perfil**. **No están en el repositorio**: van en `fpga/cpc/rom/` (ignorada por git). Salen del `boot.rom` de `Amstrad_MiSTer/releases` (163.840 bytes = 10 bloques de 16 KB: OS 6128, BASIC 1.1, AMSDOS, MF2, OS 664, BASIC 664, AMSDOS, MF2, OS 464, BASIC 464, que es el orden que dicen su README y `Amstrad.sv`):

```
cp Amstrad_MiSTer/releases/boot.rom fpga/cpc/rom/boot.rom
python fpga/cpc/tools/rom2hex.py fpga/cpc/rom/boot.rom fpga/cpc/rom      # deja os6128.hex, basic11.hex, amsdos.hex (y los .rom y los de la 664 y la 464)
```

`build.tcl` comprueba que existen `os6128.hex`, `basic11.hex` y `amsdos.hex` y el hook de síntesis los copia al run (`cpc_rom/`), que es de donde los lee el `$readmemh` de `cpc_machine.v`.

## 10. Construcción

```
cd fpga/zynq
vivado -mode batch -source build.tcl -tclargs bit cpc      # msximus_zynq_cpc.bit, *_cpc.rpt (unos 7 minutos)
```

No se ha construido ningún `BOOT.bin` ni se ha tocado `arm/boot`. Notas para quien lo repita: (1) `build.tcl` reescribe `fpga/zynq/tools/synth_pre.tcl` (está versionado, con las rutas de la última máquina que construyó); (2) el modo `elab` no llega al final por el IP del PS7 (no se sintetiza en `-rtl`), pero sí elabora todo el RTL del CPC; (3) el RTL del core lleva avisos de «identifier used before its declaration» en `UM6845R.v` y `YM2149.sv` que Vivado acepta.

## 11. Bancos

| Script | Qué comprueba |
|---|---|
| `fpga/cpc/tb/run_cpc.sh` (xsim; el `T80pa` es VHDL y el resto SystemVerilog) | Con las ROM de verdad. **Arranque**: desde el reset hasta «Ready» (la memoria de vídeo se decodifica con la fuente de la ROM del OS y se exigen «Amstrad 128K Microcomputer», «BASIC 1.1» y «Ready»; los mismos textos, pintados con la fuente, tienen que estar en la RAM de cuadro). **Barrido**: `cpc_video` se captura con la lógica de `msx2hdmi_v9968` (307.200 puntos con imagen y 153.600 capturados por cuadro) y lo capturado coincide con la RAM de cuadro y la paleta. **Teclado**: teclea por la matriz `MODE 2`, `?"HOLA"` y `SOUND 1,200,20` (el CPC escribe en minúsculas: en pantalla salen `?"hola"` y `hola`); el modo de vídeo cambia (en el Gate Array y en la RAM de cuadro: «hola» y «Ready» en 80 columnas), el AY recibe el periodo 200 en el canal A y el audio se mueve. Vuelca `frame1.png` y `frame2.png`. Termina en `TB_OK` o `TB_FAIL`. xsim arranca a X los biestables sin reset (que en el core de Quartus son muchos): `tb/sim_init.py` genera copias con `= '0` para la simulación, que es lo que ve la placa |
| `fpga/cpc/tb/run_cpc_hdmi.sh` (Verilator en WSL) | El camino de la imagen, cableado como en `top_zynq_cpc.v`: un generador con la temporización del Gate Array (16 MHz, 1.024 `ce16` por línea, 312 líneas) → `cpc_video` → `msx2hdmi_v9968` (frame buffer en una DDR de mentira) → `v9991_compose`, hasta el píxel que entra al HDMI. Compara la DDR en cada publicación y la salida (960 × 720, o con `+WIDE=1` 1280 × 720) píxel a píxel contra un patrón de los 27 colores. `TB_OK` en 4:3 y en 16:9 |
| `fpga/cpc/tb/run_fdc.sh` (xsim) | **Disco sin CPU** (`tb_fdc.sv`): el u765 + `cpc_fdd_axi` + una DDR de mentira (`axi_ddr_model.sv`, esclavo AXI3 de 64 bits con rafagas). El banco hace de ARM (monta imágenes por el bloque de control) y de Z80 (órdenes del µPD765 por sus puertos): RECALIBRATE, SEEK y SENSE INTERRUPT, READ DATA de seis sectores en varias pistas (los 512 bytes coinciden con el `.DSK`), WRITE DATA (la DDR cambia solo ese sector, el estado cuenta los bloques de 512 bytes tocados y su rango, el acuse lo pone a cero), montaje de B: y expulsión de A:. Con tiempos de disquetera de verdad (la espera del giro) y `--fast` (búsquedas inmediatas) |
| `fpga/cpc/tb/run_cpc_media.sh --cdt` (xsim) | **Cinta** (`tb_cpc_media.sv`): el `.CDT` se convierte en pulsos con el `tape.c` REAL del companion (`tools/cdt_pulsos.c`) y se reproduce contra la entrada de cinta de la máquina con el reproductor de `dbg_mailbox_axi` (solo avanza con el motor, PPI C4, en marcha). Con las ROM de verdad: `RUN"`, «Press PLAY then any key», una tecla, carga y ejecución del programa. Las cintas las hace `tools/mk_cdt.py` con el formato del firmware (apartado 12). **Resultado**: con `--fastmotor` (espera del motor acortada en una copia de la ROM) y la ROM de verdad sin retocar, a 2000 baudios con piloto de 8192 pulsos: «Loading PRUEBA block 1», el programa escribe «MSXIMUS CPC OK» y el motor se apaga solo al acabar (`TB_OK`). A 1000 baudios, con la espera acortada, la cabecera y la sincronización del bloque de datos también se leen (CRC en el residuo correcto). **Una tirada a 1000 baudios con la ROM sin retocar y piloto de 4096 pulsos NO cargó**: la lectura de la cabecera se cortó a unos 30 bytes y el firmware no volvió a encontrar una cabecera; la causa no se ha encontrado (no es el formato, que se lee entero con otras velocidades y esperas), así que **la carga de una cinta a la velocidad normal del CPC, con la ROM sin retocar, no está comprobada** |
| `fpga/cpc/tb/run_cpc_media.sh --dsk` (xsim) | **Disco con CPU**: AMSDOS, u765, `cpc_fdd_axi` y la DDR de mentira; `CAT`, `RUN"A`, `SAVE"N` (la escritura llega a la DDR y `N.BAS` está en el directorio), otro `CAT` (que lista A, N y B) y `RUN"B:B` desde la unidad B: (discos de `tools/mk_dsk.py`). **Resultado**: `TB_OK` (con el u765 en modo «Fast» solo para las búsquedas de pista; la espera del giro del disco es la de verdad). El SAVE escribió 4 bloques de 512 bytes (lba 1 a 8) en la DDR |
| `companion/tests/cpc_host/run_host_cpc.sh` (WSL, gcc) | **Companion** (`test_cpc.c`): `cpc.c`, `wavegame.c` y `tape.c` tal cual contra una tarjeta FAT16 hecha por `gen_cpc_fat.py` (`.DSK` en clusteres no contiguos, `.CDT` de verdad, ficheros que no se ven, imágenes que no valen): perfil y controles, listado, montaje en A: y B: (imagen en la DDR, bloque de control, reinicio y teclas), rechazos, **vuelta de las escrituras** (solo los bloques tocados, sobre la cadena de clusteres, al expulsar, y nunca a otra tarjeta), carga de la cinta con su secuencia de teclas y la página en los dos idiomas |

`run_cpc.sh --amsdos` pone la ROM del AMSDOS (sin controlador de disco: los puertos del FDC leen FFh): el arranque llega igual al «Ready», a los 820 ms de máquina. `run_cpc.sh --boot` hace solo la prueba de arranque. El tiempo de pared es de unos 0,7 s por ms de máquina (el «Ready» sale a los 820 ms de máquina; la tirada entera, con el teclado, pasa de los 40 minutos).

## 12. La cinta CDT

Un `.CDT` es un TZX: el `tape.c` del companion (el mismo de la cinta del Spectrum, `tape_zx_*`) ya lo convierte en el anillo de pulsos del buzón, y **no hizo falta cambiar nada**. Los tiempos del TZX son T-states de 3,5 MHz también en un `.CDT` (las emulaciones los pasan a los 4 MHz del CPC); `tape.c` los convierte a ciclos de 54 MHz de reloj real (`t2cyc`), así que el anillo ya va en tiempo real, sea cual sea la máquina. Los bloques que usan las cintas del CPC (0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x20, 0x2x...) son los que `tape.c` ya genera; los 0x30..0x35 de información se saltan.

Lo que cambia con el CPC es **quién mueve la cinta**: el motor es el real (PPI C4 → `tape_motor`) y el reproductor de `dbg_mailbox_axi` solo avanza con `tape_play` y el motor en marcha (`tp_run`), sin la heurística del motor automático del ZX. La entrada va a PPI B7. El companion usa la cinta «automática» (`tape_zx_continua(0)`) y no pasa `tape_zx_lectura` (el CPC no publica «leyendo»: el fin lo da el anillo vacío).

**El firmware espera 2,3 s al arrancar el motor.** En `2BD7h` de la ROM del 6128 (`LD BC,00C8h` y `CALL Z,2BE2h`, un bucle de ≈11,7 ms por vuelta) el firmware espera 200 vueltas, unos 2,3 s, cada vez que enciende el motor, para que se ponga a velocidad. Una cinta de verdad no se nota (su piloto dura más: 4096 pulsos a 1000 baudios, 2,7 s), pero **un `.CDT` con el piloto de la primera cabecera más corto que eso se lee mal**: la cinta ya habrá pasado de largo. Con el perfil es igual que en una máquina real. En el banco, `run_cpc_media.sh --fastmotor` acorta esa espera en una **copia** de la ROM, solo para que la simulación dure menos; la tirada con la ROM sin retocar necesita una cinta con el piloto largo (a 2000 baudios con 8192 pulsos carga; a 1000 baudios con 4096, no: apartado 11).

Formato de la cinta del firmware (lo que hace `tools/mk_cdt.py` y lo que lee la ROM): por bloque, piloto de bits «1» (cada bit son dos pulsos), un bit «0» de sincronismo, el byte de sincronismo (&2C la cabecera, &16 los datos) y los datos; la cabecera son 64 bytes de datos y los datos van en segmentos; **todo segmento ocupa siempre 256 bytes en la cinta** (la cabecera, 64 de datos y 192 de relleno; el último segmento de datos, relleno con ceros), cada uno con su CRC-16 CCITT, y la ROM los lee enteros (una cabecera de solo 64 bytes se queda sin cinta a mitad del segmento y da *Read error a*; se descubrió así en la simulación) (inicio &FFFF, guardado complementado y con el byte alto primero). A 1000 baudios un bit «0» son dos pulsos de 333 µs (1167 T-states) y un «1», dos de 667 µs.

## 13. El disco

El **u765** del core habla con «la SD» por bloques de 512 bytes (`sd_lba`, `sd_rd`, `sd_wr`, `sd_ack`, `sd_buff_*`: el protocolo del `hps_io` del MiSTer; la lba es relativa a la imagen). `cpc_machine.v` lo instancia con `WITH_FDC = 1`: puertos `FA7E` (motor), `FB7E` (estado) y `FB7F` (datos), con un habilitador de 8 MHz exactos (`ce16 / 2`) para los `CYCLES = 4000` por milisegundo que espera. `FDC_FAST = 1` (solo simulación) hace las búsquedas inmediatas. Cambios en el u765: uno solo, la variable `logical_size` de `SECTOR_SIZE` se declara y se asigna por separado (con el valor en la declaración, una función estática lo calcula una vez en xsim). Un detalle de simulación: el u765 deja sin valor inicial matrices que en la FPGA arrancan a 0 (`image_track_offsets`, las del `u765_dpram`), y xsim las lee como X; `tb/sim_init.py` las pone a 0 en la copia de simulación.

La imagen **entera** vive en la DDR (A: `0x1F800000`, B: `0x1F900000`, 1 MB cada una; el tope de una imagen es 1 MB − 1 KB). El companion la lee de la tarjeta (`tape_file_read`) y la deja ahí; la FPGA la lee y la escribe sin el ARM por medio.

### `cpc_fdd_axi.v`

Un maestro AXI3 de 64 bits en HP0 a `clk_54m` (`HP0_ACLK` pasa de `fclk0` a `clk_54m`), una sola transacción a la vez. Cada petición del u765 (el `sd_rd` o el `sd_wr` con su `sd_lba`; se sube `sd_ack` en el acto y se baja al acabar) se atiende con cuatro ráfagas de 16 beats de 8 bytes: en lectura cada beat sale a `sd_buff_wr` / `sd_buff_addr` / `sd_buff_dout` en 8 ciclos; en escritura se juntan 8 bytes de `sd_buff_din` (la RAM del u765 tarda 2 ciclos en contestar) y se espera la respuesta `B` de cada ráfaga antes de bajar `sd_ack`. Un bloque de 512 bytes tarda unos 12 µs. Una lba fuera de la imagen se lee como ceros y no se escribe.

El ARM le habla por **dos bloques de 32 bytes en la DDR** (`CB = 0x1FA00000`, justo tras la imagen de B; sin caché en el companion: `mmu.c` deja strongly-ordered todo lo que no es código, MP3, TLS ni descarga), que el módulo sondea cada ~1 ms:

| Bloque | Palabras |
|---|---|
| **Control** (ARM → PL), en `CB` | `+0x00` clave `0xFDC0C7A1` (el ARM la escribe la última); `+0x04` `{generación B [31:16], generación A [15:0]}`: cada cambio es un montaje nuevo, o la expulsión con tamaño 0; `+0x08` base de A y `+0x0C` su tamaño; `+0x10` / `+0x14` los de B; `+0x18` banderas (bit 0 A protegido, bit 1 B); `+0x1C` `{acuse B, acuse A}`: cada cambio pone a cero el rango sucio |
| **Estado** (PL → ARM), en `CB + 0x40` | `+0x00` `'FDC1'`; `+0x04` `{generación B vista, generación A vista}`; `+0x08` / `+0x0C` bloques de 512 bytes escritos en A / B (cuenta de 32 bits); `+0x10` / `+0x14` lba mínima y máxima tocadas en A (mínima `0xFFFFFFFF` = ninguna); `+0x18` / `+0x1C` las de B |

Se monta (o se saca) de a un disco por ronda porque `img_size` del u765 es una sola entrada.

### La vuelta a la tarjeta

El CPC escribe en la imagen de la DDR; **el ARM la devuelve al fichero de la tarjeta** (`cpc.c`): ve que la cuenta de escrituras cambia, espera 1,5 s sin escrituras nuevas y devuelve el tramo `[mínima, máxima]` en bloques de 16 (`fatx_escribe`, de `wavegame.c`: recorre la cadena de clusteres del fichero y escribe *in situ*; el fichero no cambia de tamaño). Al acabar, si la cuenta no ha cambiado, acusa (el PL pone a cero el rango). Antes de escribir comprueba que la tarjeta es **la misma** de la que salió la imagen (suma del sector 0) y vuelve a montar la FAT; si no, no escribe (*Tarjeta cambiada: no se guardó*). Al **expulsar** un disco, o al montar otro en la misma unidad, lo pendiente se devuelve en el acto y el PL deja de leer de la DDR **antes** de pisarla. Un sector del CPC suele caer a caballo de dos bloques de 512 bytes (los sectores del DSK no están alineados): el rango abarca ambos. **Lo que no se hace**: devolver el disco si se apaga antes de 1,5 s; la ventana de pérdida es esa.

## 14. El companion (`cpc.c`)

Calcado de `zx.c`: marca del perfil (`cpc_activo()`: MBOX+0xCC bit 5, en vivo), controles de la FPGA (MBOX+0x2C bit 20, 16:9 por defecto), navegador de la tarjeta (`fatx_lista_x(…, 1)`: `.DSK` y `.CDT`), unidades A: y B:, cinta y secuencias de teclas (`CAT`, `RUN"DISC`, `|CPM`, y `|TAPE` + `RUN"` + espera + tecla para la cinta). El reinicio y la secuencia de teclas son los del ZX con otros tiempos (80 ms pulsada, 100 ms suelta, 1,8 s de arranque). Las teclas del panel están en el [capítulo 14 del manual](../manual/14-perfil-cpc.md).

**Ficheros compartidos que toca** (para fusionarlo con otras ramas): `main.c` (`cpc_init`, `cpc_poll`, `zx = zx_activo() || cpc_activo()`, el perfil al encender se salta con el CPC), `osd.c` (página `PAG_CPC`, F11 con el panel cerrado, tecla `Z`, la `V`), `osd_info.c` / `osd_info.h` (`cpc`), `oled.c` (`AMSTRAD CPC`), `ota.c` (la señal de vida de `confirmar_poll` también con el CPC: los cuadros de MBOX+0x64), `usb_host.c` (`cpc_teclado_tapado`), `perfiles.c` (`perfil_nombre("CPC")` = *Amstrad*), `wavegame.c` (`fatx_lista_x` con la extensión como parámetro y `fatx_escribe`; `fatx_lista` sigue igual), `build.sh` (`cpc.c`). Todos son cambios de pocas líneas junto a los del ZX.

**Fusión con el MIDI (17/11/2026, rama eature/midi, Z1.4.12).** El companion es uno solo, así que lo que antes eran ramas distintas se ha unido: zx = zx_activo() || cpc_activo() de main.c, ota.c y oled.c es ahora perfil_no_msx() (MBOX+0xCC bits 4 y 5, zx.c), osd_info_t lleva cpc y otra (el CPC pone los dos), y atx_lista_x tiene tres modos: 0 = .TAP/.TZX (ZX), 1 = .DSK/.CDT (CPC) y 2 = cualquier fichero (las ROM de /MT32/; atx_lista_f y atx_lista son envolturas). En dbg_mailbox_axi.v el +0xCC queda: PERFIL_ZX bit 4, PERFIL_CPC bit 5, MIDI_PL bits [23:16] (bit 16 = «lleva MIDI»); ni el ZX ni el CPC llevan MIDI_PL (uild.tcl). **El bloque de control de los discos pasó de 0x1FFC0000 (que es MIDI_BASE) a 0x1FA00000**, tras la imagen de B (cpc_fdd_axi.v, 	op_zynq_cpc.v, cpc.c); el PL del CPC se resintetizó desde el árbol fusionado: mismas cifras (8.678 LUT, 6.320 registros, 92 RAMB36, WNS +2,003 ns, msximus_zynq_cpc.bit de 1.945.502 B, SHA-256  e5a3380…5742).

## 15. Pendiente

- **Probar todo en placa.** Hasta entonces lo comprobado es la simulación (apartado 11), los bancos del companion en el PC y la síntesis. **No se ha comprobado**: el sonido a oídos, el timing de la HDMI en la placa, el teclado y los mandos reales, la correspondencia de los disparos, el reinicio por el buzón, el AMSDOS contra discos de verdad, la cinta con cintas reales (ni polaridad ni leyendo desde la TF2) ni la vuelta de las escrituras a una tarjeta de verdad.
- **Permiso de Locomotive** para las ROM (apartado 9).
- Instantáneas `.SNA` (el `T80pa` ya admite la carga de registros; el core tiene las entradas `sna_*` y aquí están a 0).
- Modelos 464 y 664 (las ROM están en el `boot.rom`; 64 KB de RAM con `ram64k`).
- Borde lateral (hoy la ventana de captura recorta a las 640 columnas de imagen) y el 4:3 sin columnas desiguales.
- Disco: unidades con más de una cara y `.EDSK` de más de 1 MB (el hueco de la DDR es de 1 MB); **formatear** discos nuevos con `FORMAT` del AMSDOS (el u765 no lo hace de verdad: «TODO: real FORMAT»); devolver el disco antes del apagado (hoy 1,5 s).
- Cinta: `P` rebobina pero no hay un «contador de cinta»; no se graba en cinta (`SAVE"` a cinta: la salida del casete, `tape_out`, no suena ni se captura).
