# 09. Changelog

Qué trae cada versión del MSXimus Z, de la más nueva a la más antigua. Las versiones grandes salen en la
[release de GitHub](https://github.com/Papipapito/MSXimus_Z/releases); todas, por la actualización por red (F12 → U).

## Z1.5.10 — 19/12/2026 · oficial y beta · el menú con una SD dañada

Serie 2026121903 (guiones `archivo/release/build_z1510.py` y `build_z1510_oficial.py`). **Oficial desde el 19/12; en GitHub, la release `z1.5.10`.** Reúne las betas Z1.5.8 (VDPREG) y Z1.5.9 («Mi PC»), de aquí abajo; el perfil EZ80 sigue solo en el canal beta. Frente a la Z1.5.9 solo cambian el menú y `ota_info`: el FSBL, el PL, el companion, la tabla de ondas y el firmware de la S3 son los de la Z1.5.9 byte a byte; los nueve perfiles, resellados.

- **Menú**: con el sector de arranque de la partición dañado (0 sectores por clúster) daba vueltas sin fin con el logo puesto; ahora sigue y dice que no puede leer la tarjeta. Visto el 19/12 en una placa por JTAG: el LBA 1 de la TF2 contenía una orden USB `USBC` de escritura. Está en todas las versiones hasta la Z1.5.9. Banco: `fpga/zynq/tb/emu_sdmala.py`.

## Z1.5.9 — 19/12/2026 · beta · «Mi PC» en el File-Hunter

Serie 2026121902, canal beta (guion `archivo/release/build_z159.py`). **Publicada en el canal beta el 19/12; probada en la placa, con «Mi PC» por WiFi.** Sobre la Z1.5.8: el FSBL, el PL y la tabla de ondas son los suyos byte a byte; los nueve perfiles, resellados.

- **«Mi PC»**: en el File-Hunter (tecla **F**), las búsquedas que empiezan por `pc.` salen de la carpeta que comparte el programa [Net Transfer](https://github.com/antxiko/msx-net-transfer) de antxiko en el PC ([manual, capítulo 07](../manual/07-wifi-file-hunter.md)). Con WiFi la contesta la S3 (firmware **2026.12.19**, `PcWeb.cpp`); con cable, el companion (`esp_pc.c`). Implementación propia del protocolo, sin código suyo.
- **Menú**: `pc.` manda las cuatro consultas a la conexión virtual `tsx.msximus`; `fh_linea` junta siete trozos iguales y deja 18 bytes más libres.
- **Bancos**: `tests/pcweb_host` (companion contra el servidor de verdad), `tools/prueba_pcweb` de ESP32-for-FPGA (la S3) y `fpga/zynq/tb/emu_pcweb.py` (el menú real en un Z80): todo bien.

## Z1.5.8 — 19/12/2026 · beta · VDPREG en el V9968

Serie 2026121901, canal beta (guion `archivo/release/build_z158.py`). **Publicada en el canal beta el 19/12; sin probar en placa.** Lleva también el perfil EZ80 de la beta Z1.5.7, resellado con su PL sin tocar (`anade_ez80.py`; sin los arreglos de VDPREG). Sobre la Z1.5.7: el FSBL, el companion, el pack, la tabla de ondas y el firmware de la S3 son los suyos byte a byte (lo comprueba el guion).

- **V9968, los dos arreglos que pide VDPREG.COM de HRA!** (los de la Z1.5.5, que no se publicó):
  - al acabar un LMCM, TR (S#2) se queda a 0; antes se volvía a poner a 1 con CE = 0 y quien lee «si TR, S#7» se llevaba un byte de más;
  - LFMC empieza con la cola de la CPU vacía; antes la primera fila de la letra salía con el color de tinta como patrón.
- `FPGA_PATCH` 7. PL nuevo en el Normal, Música, TR, TRV, TRGEO3D y TRVGEO3D, todos del mismo árbol. Los cinco perfiles ganan además el **JOYMEGA** (tecla J). Dual, ZX y CPC, resellados con su PL sin tocar.
- `TR_GEO3D=1` en el entorno (los perfiles TRGEO3D y TRVGEO3D) pasa a esta rama.
- Simulación: el banco `test_vdpchk` de HRA! con el V9968 del Z, VDPREG entero: 68 de 610 fallaban con el PL de la Z1.5.7 y ahora 0.
- De HRA! no se porta la v0.99.15 (espera en R#44: aquí lo resuelve la cola de la CPU) ni la v0.99.16 (refresco de la SDRAM de su cartucho).
- **Vivado** (WNS): Normal +0,428, Música +0,596, TR +0,986, TRV +0,127, TRGEO3D +0,430 y TRVGEO3D (AltSpreadLogic_high) +0,980 ns; los seis cumplen.

## Z1.5.7 (18 de diciembre de 2026): oficial y beta, serie 2026121801

- **El firmware de la ESP32-S3 desde la placa**: F12 → U, tecla **E** ([capítulo 11](11-actualizacion.md), §9b). Línea `s3=` en el manifiesto. Cada S3 se graba una vez por USB-C con `tools\compilar_s3.ps1` de ESP32-for-FPGA, que le pone la tabla de particiones con dos huecos.
- Reúne las betas Z1.5.4 (V9968 de HRA! v0.99.14), Z1.5.4a (V9990B6 de Ángel en Música y TRV) y Z1.5.6 (JOYMEGA y V9990B6 en el perfil Normal; no llegó a publicarse). **No** lleva la Z1.5.5 (VDPREG), que sigue sin publicar. Frente a la Z1.5.6 solo cambian el companion y `ota_info`.
- La oficial es la beta con la marca de canal cambiada (`build_z157_oficial.py`). Banco `ota_host` bien, con los casos 39 a 46 nuevos. Probada en placa el 18/12 (beta). En GitHub, la release `z1.5.7`.

## Z1.5.6 — 15/12/2026 · beta preparada, sin publicar · JOYMEGA en el perfil Normal

Serie 2026121501, canal beta (guion `archivo/release/build_z156.py`). **Sin publicar y sin probar en placa.** Sobre la Z1.5.4 publicada (serie 2026112905): el FSBL, el pack y la tabla de ondas son los suyos byte a byte (lo comprueba el guion). Cambian el PL del estándar (`FPGA_PATCH` 6) y el companion. Los ocho perfiles van resellados, con su PL sin tocar. No lleva los arreglos de VDPREG de la Z1.5.5, preparada y sin publicar.

- **JOYMEGA** (`fpga/src/msx_joymega.v`, emulación de ducasp): los mandos USB se leen como mandos de Mega Drive de 3 o 6 botones enchufados con un JOYMEGA. Tecla **J** del panel F12: MSX / JOYMEGA 3 / JOYMEGA 6; se guarda en la QSPI. Solo en el perfil Normal: en los demás la tecla cambia el ajuste pero no hace efecto hasta que se compile su PL.
- **V9990 del estándar** con los arreglos V9990B6 de Ángel (01 a 16) y el STOP sin espera, los de Música y TRV de la Z1.5.4a.
- **Vivado**: WNS +0,612 / WHS +0,036 ns, 47.591 LUT (89,5 %). Banco `tools/joymega_sim`: pasa.

## Z1.5.4 — 29/11/2026 · beta (solo la red) · V9968 de HRA! v0.99.12 a v0.99.14

Serie 2026112905, canal beta (guion `archivo/release/build_z154.py`). Publicada el 29/11/2026 en el canal beta de msx.barcelona (manifiesto de la web = local); **sin probar en placa**. Sobre la Z1.5.3 publicada (serie 2026112904): el FSBL, el companion (Hito 0), el pack y la tabla de ondas son los de la Z1.5.3 byte a byte (lo comprueba el guion). Cambia el PL del estándar, el de Música, el de TR y el de TRV (`FPGA_PATCH` 4); Dual, ZX y CPC llevan su PL de la Z1.5.3, resellado.

- **Interrupción de línea (HRA! v0.99.12, `vdp_cpu_interface.v`).** Con IE1=1, una interrupción de línea (FH) pendiente ya no la borra el VSYNC antes de que la lea la CPU: se perdía la pedida en las últimas líneas visibles (190 con 192 líneas, 210 con 212). Con IE1=0 se sigue borrando, y escribir R#0/R#19 también la borra (ZANAC EX, Space Manbow). Si una interrupción llega en el mismo ciclo que la lectura de S#0/S#1 o que el ACK del puerto #4, gana la interrupción, y S#0/S#1 devuelven F/FH en ese momento.
- **Registros al acabar un comando, como el V9958 (HRA! v0.99.13 y v0.99.14, `vdp_command.v`).**
  - NY acaba con las líneas que faltan: 0 al acabar, o las que quedaban si un borde corta el comando.
  - STOP deja las del comando cortado.
  - LMCM avanza SY y NY también en el último byte.
  - POINT deja el color también en CLR (R#44).
  - LRMM deja SY.
  - LFMM y LFMC dejan NY0, DY0 y DX en el carácter siguiente, para pintar un texto letra a letra.

  Las reglas propias del MSXimus siguen igual: la caché interna, TR = 1 en reposo y los retoques de geo3d (`fpga/v9968/ORIGEN.txt`, 29/11).
- **Bancos.**
  - De HRA!: `test_vdp_line_interrupt` pasa. Su `test_vdp_command`, adaptado a la caché interna, da bien los estados finales nuevos; con el RTL viejo, mal.
  - De la Z: `lmcm`, `cmdcache`, `cmdghost` 15/15, `geo_abort` 420/420, `geo3d_hmmv`, `svp_hra`, `port1_latch`, `vram4mb` y `manbow` pasan.
  - `cmdghost` y `geo3d_hmmv` se han ajustado al V9958: el POINT deja su color en CLR y el HMMV acaba con NY = 0.
- **Vivado (todo cumple).** WNS / WHS en ns: estándar +0,803 / +0,035, Música +0,651 / +0,036, TRV +0,610 / +0,036, TR +0,441 / +0,027.
- **Programas de HRA! para la placa** (en `files/z154`, no van por la red): VDPCHK.COM (874 pruebas), VDPREG.COM (606, registros al acabar) y VDPINT.COM (interrupciones de línea).

## Z1.5.3 — 29/11/2026 · oficial y beta (la red y GitHub) · la HDMI vuelve sola al V9968; V9990 B2 a 16 bpp

**Versión oficial**: publicada el 29/11/2026 en los **dos canales** de msx.barcelona y en la release de GitHub. Sustituye a la oficial **Z1.4.11** (15/11) y a la Z1.4.9 como release de GitHub: la Z1.5.0 se preparó para eso pero solo llegó a salir en el canal beta, así que esta reúne todo lo de las betas Z1.4.12 a Z1.5.3 (lo que trae frente a la Z1.4.11, en la Z1.5.0 de abajo, más las Z1.5.1 a Z1.5.3). La oficial es la beta Z1.5.3 con solo el `ota_info` cambiado (canal oficial, misma serie; guion `archivo/release/build_z153_oficial.py`, que lo comprueba partición a partición); los perfiles son los mismos ficheros. Notas, manifiestos y SHA-256 en `archivo/release/z1.5.3/`. **Tras actualizar hay que volver a bajar los perfiles** (F12 → P → S, **A**). El aviso de la Z1.5.0 para las placas con la Z1.4.11 en la ranura B vale igual para esta.

**En placa** (29/11, beta): los modos de V99MODOS (la ROM, pasando sola por todos) salen bien, B2 a 16 bpp incluido; la actualización por red de la Z1.5.2 a la Z1.5.3 funciona. Una vez, al acabar de grabar, el teclado dejó de responder antes de pulsar R (ni F12); al repetirlo con JTAG no volvió a pasar: queda anotado para mirarlo con el registro del ARM si se repite.

Serie 2026112904, canal beta (guion `archivo/release/build_z153.py`). Sobre la Z1.5.2 beta (serie 2026112903): el FSBL, el companion (Hito 0), el pack y la tabla de ondas son los de la Z1.5.2 byte a byte. Cambia el PL del estándar, el de Música y el de TRV (`FPGA_PATCH` 3); TR, Dual, ZX y CPC llevan el PL de la Z1.5.2, resellado.

- **La HDMI vuelve sola al V9968 al salir de un programa V9990** (`top_zynq.v`, junto a `vdp_sel`). Antes se quedaba en el V9990 apagado (pantalla blanca o negra) hasta pulsar Pausa. Vuelve cuando se juntan tres cosas: DISP del V9990 a 0, una escritura de la CPU en el puerto de datos del V9968 (98h y espejos) desde que se apagó, y el V9990 sin escrituras (60h-6Fh) durante 2^24 ciclos de 54 MHz (0,31 s). Solo si el automático está armado (Pausa y el buzón siguen mandando). La versión antigua, con vuelta tras 2 s de apagado, daba dos saltos por cada cambio de fase de GNG; un juego que apaga la pantalla para cargar no escribe en 98h, y V99MODOS entre modo y modo sigue escribiendo en el V9990.
- **V99MODOS.COM**: el mensaje de salida ya no pide Pausa.
- **V9990: B2 a 16 bpp** (`t9990_timing.sv`, tabla de 384 puntos a 16 bpp). La dirección del bitmap sale del contador de puntos en el momento de cada petición, y con el maestro de 14 MHz la ranura de VRAM dura 4/3 de punto. Las 8 peticiones iban por parejas en ranuras seguidas (0-1, 3-4, 6-7, 9-10) y las dos de cada pareja caían en el mismo par de puntos: la segunda palabra de cada 4 puntos salía repetida de la primera, con el texto fino roto y el marco corrido (vídeo de la ROM de V99MODOS en placa con la Z1.5.2). Ahora van en 0, 2, 3, 5, 6, 8, 9 y 11. `tb_v9990_chain` con la traza de openMSX de B2 a 16 bpp: antes el mismo defecto que en placa; ahora los 92 160 puntos iguales a la VRAM. El resto de modos usa otras tablas y no cambia.
- Banco: el bloque de conmutación de `top_zynq.v`, sacado tal cual, con 10 casos (ida, apagado sin 98h, apagado con escrituras en 99h, 98h con el V9990 activo, vuelta a los 0,45 s, Pausa, reset). Vivado: estándar WNS +0,585 / WHS +0,036, Música +0,863 / +0,036, TRV +0,596 / +0,036 ns; todo cumple. Lo probado en placa, arriba.

## Z1.5.2 — 29/11/2026 · beta (solo la red) · V9990: color 0 a 2 y 4 bpp

Serie 2026112903, canal beta (guion `archivo/release/build_z152.py`). Sobre la Z1.5.1 beta (serie 2026112902): el FSBL, el companion (Hito 0), el pack y la tabla de ondas son los de la Z1.5.1 byte a byte. Cambia el PL del estándar, el de Música y el de TRV (`FPGA_PATCH` 2); TR, Dual, ZX y CPC llevan el PL de la Z1.5.1, resellado.

- **V9990: el color 0 a 2 y 4 bpp** (`t9990_color_decode.sv`). En los modos de paleta a 2 y 4 bpp, y en P1 y P2, la salida de color directo se quedaba con el último color de un modo BD16, BD8 o YJK anterior. El selector la sacaba en los puntos de color 0 y en los que marca el PRI retrasado: en placa, con V99MODOS, el fondo de B3 a B7 salía naranja, rojo o blanco según el modo de antes, P1 y P2 con los cuadros negros en blanco, y el texto fino de B2 y B4 a trozos. Ahora, sin color directo, esa salida va transparente y manda la paleta. Visto con las fotos de la placa de la Z1.5.1 y reproducido en `tb_v9990_chain` con la traza de openMSX de B2 a 16 bpp seguida de B3 a 2 bpp: con el arreglo, la imagen sale igual píxel a píxel que B3 sola.
- **V99MODOS.COM: 29 pantallas**. Fuera B4 a 8 bpp, BD8 y 16 bpp, y B7 a 8 bpp: el V9990 no los tiene (manual de Yamaha, 8.2: B4 a B6 solo a 2 y 4 bpp; B7, igual). B4 a 16 bpp salía con el texto duplicado y costuras porque ni cabe en las ranuras de la VRAM.
- Bancos: `tb_v9990_b6` (2 y 4 bpp), `tb_t9990_ys` y `tb_t9990_palette` siguen bien; las 29 pantallas, en openMSX. Vivado: estándar WNS +1,018 / WHS +0,015, Música +1,016 / +0,036, TRV +0,481 / +0,058 ns; todo cumple. **Sin probar en placa.**
- Pendiente (hecho en la Z1.5.3): al salir de V99MODOS con ESC la HDMI se queda en el V9990 apagado (pantalla blanca): el cambio automático va al V9990 cuando se enciende su pantalla y solo vuelve con Pausa o con un reset.

## Z1.5.1 — 29/11/2026 · beta (solo la red) · V9990 en B6; programa de prueba de modos

Serie 2026112902, canal beta, publicada el 29/11/2026 en msx.barcelona (guion `archivo/release/build_z151.py`). Primera de la línea Z1.5 (`FPGA_VERSION` A5, `FPGA_PATCH` 1). **Sobre la Z1.5.0 beta** (serie 2026112501): el FSBL, el companion (el del Hito 0 de perfiles), el pack y la tabla de ondas son los de la Z1.5.0 byte a byte (lo comprueba el guion). Cambia el PL del estándar, el de Música y el de TRV (los que llevan V9990); TR, Dual, ZX y CPC llevan el PL de la Z1.5.0, resellado.

Ese mismo día salió antes una Z1.5.1 con la serie 2026112901 montada por error sobre la Z1.4.26, sin el companion del Hito 0 (la beta tenía la Z1.4.27): estuvo poco rato en la web y la de la serie 2026112902 la sustituye. Una placa que la cogiera ve la 2026112902 como nueva y actualiza.

- **V9990: modo B6 (640 × 480) por la HDMI**. Era el único modo bitmap que el puente no capturaba. B6 va con el maestro de 21 MHz, como B5 y B7, y no con el de 25,175 MHz del chip: el punto va así en fase con las ranuras de la VRAM. El cuadro se ajusta a 60 Hz con la línea y el número de líneas: 728 puntos × 492 líneas = 59,96 Hz (en el chip, 800 × 525). Se ve a ×2 en horizontal y ×1,5 en vertical, a pantalla completa (1280 × 720). El paso automático de la HDMI al V9990 ya funciona con todos los modos. Detalle en [13-v9990-geo3d.md](13-v9990-geo3d.md).
- **V9990: la cuenta del bitmap a 0 en las líneas de VR** (`t9990_timing.sv`). La cuenta pasaba entera a la primera línea de imagen y se pedía una palabra del bitmap antes de tiempo. Con el borrado izquierdo corto de B6, la línea 0 salía corrida 8 puntos a 4 bpp. En los demás modos la imagen no cambia (comparado con `run_t9990_timing.sh` contra la Z1.4.26): solo hay unas 6 lecturas de VRAM menos por cuadro.
- **V99MODOS.COM** (`tools/msx/v99modos/`): recorre los 33 modos del V9990 (P1, P2 y B1 a B7, a 2, 4, 8 y 16 bpp, BD8, YJK, YUV, entrelazado y PAL). En cada uno pinta su nombre, su resolución y sus colores con el comando CMMC del propio V9990, una rejilla con todos los colores del modo y un marco de un punto en los cuatro bordes. La misma descripción sale en la pantalla de MSX-DOS. Tecla: siguiente; cursor izquierda: anterior; ESC: salir. No va en el BOOT.bin: se copia a la tarjeta.
- Bancos: `tb_v9990_b6` (`run_v9990_b6.sh`), la cadena entera con un patrón de 640 × 480 a 2 y 4 bpp, y B5 de referencia. Las 33 pantallas de V99MODOS, probadas en openMSX con el GFX9000. La de B6, también por la cadena RTL del V9990 (traza de openMSX). Vivado: estándar WNS +0,503 / WHS +0,034, Música +1,037 / +0,025, TRV +0,280 / +0,036 ns; todo cumple. **Sin probar en placa.**

## Z1.5.0 — 25/11/2026 · beta (solo la red) · Reúne las betas Z1.4.12 a Z1.4.27

Serie 2026112501. **Preparada para los dos canales y GitHub, pero solo se publicó en el canal beta**: la oficial y la release de GitHub llegaron con la Z1.5.3. Preparada el 25/11/2026 (guion `archivo/release/build_z150.py`; notas, manifiestos y pasos en `archivo/release/z1.5.0/`). Es **la beta Z1.4.27 byte a byte** con solo el `ota_info` cambiado (versión, serie, fecha y canal; lo comprueba el guion): el FSBL, el PL estándar (`FPGA_PATCH` 13), el companion (el del Hito 0 de perfiles), el pack de BIOS y la tabla de ondas son los de la Z1.4.27. Los seis perfiles (MUSICA, DUAL, TR, TRV, ZX y CPC) son los de la Z1.4.27 con la cabecera resellada (serie y versión). Sustituyó a la beta Z1.4.27; la oficial **Z1.4.11** y la release Z1.4.9 de GitHub siguieron hasta la Z1.5.3. La cabecera del panel F12 y la OLED dicen «Z1.5.0» y Ajustes «Z1.5» (con el tercer número a 0 el menú no pinta el «.0»: `ota_menu_version` y la rutina del menú, `OR A; RET Z`); `INP(&H29)` da 13 en el estándar, Música, TR y TRV.

Lo que trae frente a la Z1.4.11 (el detalle, en cada beta de abajo):

- **MIDI interno** (Z1.4.12 y Z1.4.13, [capítulo 18](18-midi.md)): el MSX ve el MC6850 del Music Module y la MSX-MIDI (8251/8253), y los mensajes los toca un sintetizador en el núcleo 1 del ARM: **MT-32 / CM-32L** (Munt, con las ROM de Roland de `/MT32/`), **General MIDI** (un SoundFont `.sf2` de `/MIDI/`) u **OPL4** (la parte de ondas del OPL4 con la YRW801). **MIDI-PAC**: el FM (OPLL) convertido a MIDI. Página **MIDI** en el panel F12 (tecla M): entrada, sonido y volumen, guardados en la QSPI.
- **Perfil Amstrad CPC 6128** (id `CPC`, Z1.4.12, [capítulo 17](17-perfil-cpc.md)): discos `.DSK` en A: y B: y cintas `.CDT` desde su página del panel F12. **Sin probar en placa.**
- **V9968 al día con HRA! v0.99.10** (Z1.4.17: scroll R#26/R#27 como el V9958, arreglos de los comandos, sprites y SCREEN 10-12) y **VRAM de 4 MB** en 16 bancos (Z1.4.18, HRA! v0.99.11; R#28-R#30; `VRAM4MB.COM` en el kit de la SD).
- **Juegos arreglados**: *Rescate Atlántida* sin rayas en los muñecos (Z1.4.25, escritura tras una puesta de dirección de lectura en el V9968) y *North & South* carga y arranca desde la cinta (Z1.4.26, espejo de la BIOS en la página 0 de los subslots 0-1 a 0-3).
- **Cintas** ([capítulo 10](10-cinta.md)): **carga rápida** por la BIOS (Z1.4.18: el PL atrapa TAPION/TAPIN/TAPIOF); en el menú RETURN = rápida y **SHIFT + RETURN = velocidad normal** (Z1.4.23); **multicarga**: las caras de un juego se agrupan y, en rápida, entra la siguiente sola; F12 abre la lista de caras (Z1.4.24); tecla **H** de la página de información para lanzar las cintas a 50 Hz (Z1.4.24; con el PL de esta versión todavía no hace efecto, ver la Z1.4.24).
- **File-Hunter**: **D** = solo bajar, sin lanzar (Z1.4.24).
- **Ratón USB con rueda**: la rueda cambia la velocidad del puntero en 12 pasos y se guarda (Z1.4.25).
- **Perfiles** (Z1.4.12 y Hito 0 de la Z1.4.27, [manual, capítulo 12, §9 y §9.1](../manual/12-actualizar.md)): con la tarjeta de TF1 llena de perfiles de una versión anterior, bajar uno libera uno de ellos; la actualización lee hasta 24 perfiles del servidor y la lista del panel F12 va en 7 filas con desplazamiento; con la tarjeta 6/6 se puede actualizar o volver a bajar un perfil que ya está (salvo el que corre); la tecla **A** solo baja los nuevos que caben; **D** no borra durante una descarga; avisos *Se liberó X para hacer sitio* y *X ya no está en la tarjeta*.
- **Actualización**: una ranura B recién grabada solo la confirma ella misma al arrancar (Z1.4.12).
- **Menú**: es el clásico de texto, como en la Z1.4.11 (el menú gráfico de las betas Z1.4.16 a Z1.4.22 se quitó en la Z1.4.23 y se retomará más adelante).
- **Perfil Dual**: lleva el PL de la Z1.4.17 (no ruta con las fuentes de hoy): sin MIDI, sin VRAM de 4 MB, sin cinta rápida y sin los arreglos del V9968 y de la página 0 de las Z1.4.25 y Z1.4.26. ZX y CPC llevan el PL de la Z1.4.12.

**Tras actualizar hay que volver a bajar los perfiles** (F12 → P → S, **A**): un perfil solo se carga con el sistema de su misma serie.

**En placa**: el MIDI (MT-32, General MIDI y OPL4, desde la SD con la Z1.4.13, 18/11), la Rescate Atlántida (Z1.4.25) y North & South con la cinta rápida (Z1.4.26, por JTAG: la cara 1A en rápida carga y arranca) están probados; la tecla H (50 Hz) se probó en la Z1.4.24 y no hace efecto con este PL. La Z1.4.27 (el Hito 0) y por tanto esta imagen, **sin probar en placa** a 25/11 (Albert la prueba esa misma noche). Sin probar en placa también el perfil CPC, la VRAM de 4 MB, la multicarga y la cinta a velocidad normal con SHIFT.

**Placas con la Z1.4.11 o anterior que corren desde la ranura B**: su companion confirma la imagen recién grabada sin esperar a que arranque (el fallo que arregló la Z1.4.12). Si la Z1.5.0 no arrancase, la placa no vuelve sola a la A: se recupera arrancando desde la SD (SW1 en OFF-OFF) y grabando la A. Para tener la vuelta atrás completa, antes de actualizar se vuelve a la A (F12 → U, **F**, **F**, **R**) y se actualiza desde ella ([manual, capítulo 12, §7](../manual/12-actualizar.md)).

## Z1.4.27 — 24/11/2026 · beta (solo la red) · Perfiles, Hito 0: hasta 24 en el servidor y reemplazo con la tarjeta llena

Serie 2026112401, canal beta, publicada el 24/11/2026 en msx.barcelona (guion `archivo/release/build_z1427.py`). Es la Z1.4.26 con el companion nuevo: el FSBL, el PL estándar (`FPGA_PATCH` 13), el pack y la tabla de ondas son los de la Z1.4.26 byte a byte (lo comprueba el guion) y los seis perfiles van resellados (solo la cabecera). El formato MXPF v1 de la tarjeta no cambia (`MXPF_MAX_PERF` sigue en 6): las placas viejas leen las seis primeras líneas `perfil=` del manifiesto.

- **La actualización lee hasta 24 perfiles del servidor** (`ota.c`, `MAX_PERF` 24; la cola pasa a 32 bits, con 8 bits el 9.º se perdía; avisa si descarta el 25.º).
- **Reemplazo con la tarjeta llena** (`mxpf.c`, `victima()`): primero se libera uno de otra serie; el del mismo id de la serie actual, solo con la tarjeta 6/6 de la serie actual (reinstalar o actualizar sin borrar otro); nunca el que corre.
- **Tecla A** (`cola_todos()`): actualiza los instalados que caben y solo encola nuevos mientras quede hueco; la tarjeta llena ya no corta la cola.
- **Panel F12**: la lista del servidor va en 7 filas con desplazamiento; **D** bloqueada con una descarga en curso; avisos «Se liberó X» y «X ya no está en la tarjeta» (también desde la TF2); `MSX2PP` sale como *MSX2++*.
- **Publicación** (`ota_publicar.py`, `ota_subir.py`): tope de 8 perfiles, orden obligatorio MUSICA DUAL TR TRV ZX CPC (como prefijo) y error si el manifiesto pasa de 7680 B.
- Bancos: `perfil_ota` casos 20-29, `mxpf` con barridos de apagón del reemplazo, `tf2` (`t_llena_tf2`) y `test_publicar`; arreglados de paso los bancos que ya estaban rotos en la Z1.4.26 (dual, midi0, tf2, yrw801, zx). **Sin probar en placa.**

## Z1.4.26 — 23/11/2026 · beta (solo la red) · North & South carga

Serie 2026112301, canal beta, publicada el 23/11/2026 en msx.barcelona (guion `archivo/release/build_z1426.py`). Sobre la Z1.4.25; cambia solo el PL (estándar, Música, TR y TRV, `FPGA_PATCH` 13). El companion, el pack y la tabla de ondas son los de la Z1.4.25.

- **Espejo de la BIOS en la página 0 de los subslots 0-1, 0-2 y 0-3** (`top_zynq.v`, `bios_req`). Antes esa página estaba vacía y leía FFh. El cargador de cinta de *North & South* (Infogrames/ERBE) busca RAM probando todos los subslots con ENASLT y el bit 7 siempre a 1. Con eso deja la página 0 del slot 0 en el subslot 0-3, restaura solo el A8h y hace EI. La primera interrupción leía FFh en 0038h y el Z80 se quedaba en un bucle de RST 38h: pantalla azul tras «Found», con la pila llenando las páginas 2 y 3 de 0039h. En un MSX2 con el slot 0 sin expandir la página 0 sigue siendo la BIOS. Con el espejo, aquí también, y la interrupción va al manejador de la BIOS. Diagnosticado con una foto de la placa colgada por JTAG (RAM del mapper y VRAM) y reproducido en openMSX con una máquina de slot 0 expandido y subslots vacíos: se cuelga igual, y con el espejo carga y arranca. Probado en placa por JTAG el 23/11 (cinta 1A en rápida, desde FHUNT): carga y arranca.
- El Dual sigue con el PL de la Z1.4.17.
## Z1.4.25 — 22/11/2026 · beta (solo la red) · Rescate Atlántida sin rayas; rueda del ratón

Serie 2026112203, canal beta, publicada el 22/11/2026 en msx.barcelona (guion `archivo/release/build_z1425.py`). Sobre la Z1.4.24; cambian el PL (estándar, Música, TR y TRV, `FPGA_PATCH` 12) y el companion. El pack es el de la Z1.4.24.

- **V9968: escritura tras una puesta de dirección de lectura** (`fpga/v9968/vdp_cpu_interface.v`, `ff_inc_rd`). En el V9938 y el TMS9918 poner una dirección de lectura hace una lectura anticipada que deja el puntero en A+1, y la escritura siguiente va al puntero actual. El V9968 pre-incrementaba también en ese caso y la primera escritura caía en A+2. Rescate Atlántida pone la dirección de lectura y escribe 208 bytes: los muñecos salían con tiras corridas un byte. Banco nuevo `tools/v9968_sim/tb_rescate.sv` (+RDWR); probado en placa por JTAG.
- **V9968: filtro de datos de lectura huérfanos** (`w_rdata_ok`): un `vram_rdata_en` sin lectura pendiente ya no mueve la dirección; el contador sale en la telemetría +0x68 [31:16]. En la placa vale 0: es solo una defensa.
- **Ratón USB con rueda** (`raton.c`, `usb_host.c`): la rueda cambia la velocidad del puntero en 12 pasos, de x0,25 a x4 (hacia delante, más rápido). Si el descriptor declara rueda, el ratón pasa a protocolo de informe 400 ms después de la última enumeración; si no, sigue en boot y la rueda se lee del 4.º byte cuando la hay. El nivel se guarda en el bloque de ajustes de la QSPI ([30], [31]) 2 s después del último cambio y se ve en F12, en la sección USB. Banco `tests/raton_host`.
- El Dual sigue con el PL de la Z1.4.17 (no ruta con las fuentes de hoy): sin el arreglo del V9968.

## Z1.4.24 — 22/11/2026 · beta (solo la red) · Cintas de varias caras; D = solo bajar

Serie 2026112202, canal beta, publicada el 22/11/2026 en msx.barcelona (guion `archivo/release/build_z1424.py`). Sobre la Z1.4.23; cambian el companion y el menú clásico del pack (su ventana 0x6C000-0x73FFF).

- **Multicarga** (`cinta_caras.c`, ver `10-cinta.md` §9): las caras de un juego (1A/1B/2A/2B, A1…B2, «(Side A)», «(Tape 1A …)» de TOSEC) se agrupan por el nombre. En rápida, al acabarse una cara entra la siguiente, y de la última se vuelve a la primera. F12 abre la lista de caras: Intro pone la elegida, 1-9 por número, R rebobina, I va a información, y C en información abre la cinta. Con los cargadores turbo y a velocidad normal, el cambio de cara se hace en F12. `ZX_NOM` sube de 80 a 160.
- **File-Hunter: D = solo bajar** (`menu_main.asm`, `FH_NOLAUNCH`): baja el fichero a FHUNT y deja la carpeta con él marcado, sin lanzarlo. Vale para TSX, CAS, ROM y DSK.
- **Cintas a 50 Hz** (`qspi_cfg.c` `cfg_50hz`, byte [14] bit 1 del bloque de ajustes; `tape.c`): en la página de información del F12, la tecla H alterna 50 / 60 Hz y se guarda. Con 50 Hz, al lanzar una cinta se teclea `VDP(10)=VDP(10) OR 2:` delante de la orden de carga (R#9 bit 1 y RG9SAV), y los juegos europeos van a su velocidad. Solo afecta a las cintas. **Ojo (probado en placa el 22/11):** con el PL actual no hace efecto, porque el V9968 ignora el bit NT de R#9 (`vdp_cpu_interface.v`, «NTSC-only» desde MSXimus _125). Hace falta un PL que haga caso del PAL.
- La BIOS del MSXnano ya no cabe (`memory overflow`); el Z no la usa.

## Z1.4.23 — 22/11/2026 · beta (solo la red) · Vuelve el menú de texto; cinta en dos velocidades

Serie 2026112201, canal beta, publicada el 22/11/2026 en msx.barcelona (guion `archivo/release/build_z1423.py`). Sobre la Z1.4.22; cambian el companion y el menú clásico del pack (su ventana 0x6C000-0x73FFF).

- **Fuera el menú gráfico** (se retomará más adelante): el menú clásico vuelve a ser el de texto de siempre, sin `nui_key`, `nui_chk`, `nui_initxt` ni la tecla I, y la ayuda vuelve a decir solo "H: esta ayuda". El companion ya no sirve los sectores virtuales FFFD0000h (`#ifdef MENU2_GRAFICO`, sin definir) y es 13 KB más pequeño. El código del menú gráfico se queda en `bios/menu2` para cuando se vuelva a él.
- **Cinta en dos velocidades** (CAS y TSX): RETURN = carga rápida (la de la Z1.4.18: el PL atrapa TAPION/TAPIN/TAPIOF y los bloques estándar llegan como bytes al instante); **SHIFT + RETURN = velocidad normal** (los pulsos de siempre, para cargadores que la rápida no lleve bien). El menú manda 'T','L' en vez de 'T','S' y el companion llama a `tape_rapida(0)` antes de arrancar la cinta. La ayuda (H) lo dice en la fila 16.
- Comprobado en el PC con el `tape.c` real: por la vía rápida y por pulsos, 007, 1x2, 747 y AMC (TSX y CAS) y A.R.C.O.S. (TSX) salen byte a byte iguales; las pruebas sintéticas de la cinta rápida (con la opción apagada) y el banco del trap del PL (`tb_tape_trap.v`), bien. No probado en placa.

## Z1.4.22 — 21/11/2026 · beta (solo la red) · Sin modo texto

Serie 2026112103, canal beta, publicada el 21/11/2026 en msx.barcelona (guion `archivo/release/build_z1422.py`). Sobre la Z1.4.21; cambian el companion y el menú clásico del pack (su ventana 0x6C000-0x73FFF; el resto del pack, byte a byte).

- **Ya no se ve la pantalla de texto antes de las pantallas del clásico** (Ajustes, lanzar una ROM o un disco, ayuda…). Con el menú nuevo activo, `init_screen` y `cls_browser` ya no hacen INITXT: `nui_initxt` (página 1) solo borra las tablas de nombres y de parpadeo, y el VDP se queda en SCREEN 7. El menú nuevo sale a esas pantallas sin cambiar de modo (`Leave` → `MirVideo`): el navegador sigue a la vista (también mientras se carga una ROM) y el calco pinta la pantalla del clásico cuando este espera la tecla, con la pantalla apagada solo mientras repinta (unos 0,27 s; antes `VDP_SetMode` la encendía y se veía pintarse fila a fila). Probado en openMSX: el VDP no sale de SCREEN 7 en ningún cuadro.
- **La T (pruebas)** pasa al menú clásico en texto (espera con CHGET, sin calco); I vuelve al nuevo.
- Sitio: en castellano la página 1 queda a 1 byte; se acortó la cadena del disquete USB.

## Z1.4.21 — 21/11/2026 · beta (solo la red) · Solo el menú gráfico y tecla de orden

Serie 2026112102, canal beta, publicada el 21/11/2026 en msx.barcelona (guion `archivo/release/build_z1421.py`). Sobre la Z1.4.20; solo cambia el companion (la imagen del menú nuevo).

- **Sin menú clásico:** el navegador ya no ofrece la **C**. El clásico solo queda de reserva (companion sin menú nuevo, perfiles TR y TRV).
- **Tecla O: orden de la lista** en ciclo, nombre A-Z (el de siempre), Z-A, tamaño (el más grande primero) y tipo, con las carpetas primero; el pie enseña el orden (donde estaba "C Clásico"). Reordena el índice `SORT_IDX` del clásico, así que entrar y lanzar no cambian; la selección se queda en la misma entrada. Vuelve a A-Z en cada arranque del menú; los resultados de File-Hunter no se reordenan. Probado en openMSX con la imagen real (los cuatro órdenes y la selección).
- La imagen pasa de 12 KB: el código puede llegar a B3FFh y las variables van de B400h a BFAEh.

## Z1.4.20 — 21/11/2026 · beta (solo la red) · Arreglo al entrar en una carpeta

Serie 2026112101, canal beta, publicada el 21/11/2026 en msx.barcelona (guion `archivo/release/build_z1420.py`). Sobre la Z1.4.19; solo cambia el companion (el bloque de arranque del menú nuevo).

- **Al entrar en una carpeta desde el menú nuevo salía la pantalla de texto del navegador clásico (calcada en gráficos) y no aparecía el navegador hasta pulsar una tecla.** El menú nuevo corría en la pila del menú clásico, que es la del INIT del BIOS; con Nextor esa pila queda más baja, y la imagen (unos 120 B medidos en openMSX, más las interrupciones) llegaba a EFF0h-EFFFh, donde guarda sus variables: pisaba EFF3h (la marca de "calcar la pantalla de texto") y la siguiente llamada hacía el calco. La Z1.4.19 usa más pila que la anterior y lo destapó. Ahora `bios/menu2/boot.s.in` guarda SP y pone su propia pila desde EFF0h hacia abajo, dentro del mismo bloque de 512 B (369 B libres; `empaquetar.py` exige al menos 320), y la devuelve al salir. `emu_menu2.py` comprueba que la imagen se llama con esa pila (68 comprobaciones).

## Z1.4.19 — 20/11/2026 · beta (solo la red) · Menú nuevo más rápido

Serie 2026112001, canal beta, publicada el 20/11/2026 en msx.barcelona (guion `archivo/release/build_z1419.py`). Sobre la Z1.4.18. Solo cambia el companion: el PL, el pack y los seis perfiles son los de la Z1.4.18, y los perfiles van resellados.

- **Menú nuevo acelerado** (la técnica de la maqueta D):
  - Las letras se copian VRAM a VRAM con HMMM desde una caché de glifos en la página 0, por encima de 4000h. El menú clásico no usa esa zona.
  - La caché se dibuja una vez en cada arranque del menú.
  - Fondos con HMMV y la lista se desplaza moviendo el bloque.
  - El calco de las pantallas de texto usa la misma caché.
- **Velocidad en openMSX** (cuadros, antes → ahora): mover 4,5 → 2,3; desplazar 25 → 8,9; página 24 → 11; Ajustes 64 → 27; Ayuda 85 → 45.
- **Lo que hay que saber:**
  - La primera pantalla de cada arranque tarda unos 1,5 s más (en openMSX).
  - Las letras fuera de 32..127 salen como «?».
- **Sin probar en placa.**
## Z1.4.18 — 19/11/2026 · beta (solo la red) · VRAM de 4 MB del V9968 y cinta rápida

Serie 2026111804, canal beta, **publicada el 19/11/2026** en msx.barcelona (guion `archivo/release/build_z1418.py`). Sobre la Z1.4.17. FPGA_PATCH 11.

- **VRAM de 4 MB** (HRA! v0.99.11): 16 bancos de 256 KB.
  - **Registros:** R#28 elige el banco de la CPU (A21..A18). R#29 el del fondo (bits 0-3) y el de los sprites (bits 4-7). R#30 el de origen (bits 0-3) y el de destino (bits 4-7) de los comandos; el LFMM lee la letra del banco de origen.
  - **Cuándo se escriben:** solo con R#20/R#21 abiertos (bit 7 del puerto #4 = 0) y R#21 = 0. Al volver a R#21 = 1 (modo V9958) todo vuelve al banco 0.
  - **Dónde vive:**
    - El banco 0 sigue en 0x10280000, así que el companion, la cinta y el modo texto no cambian.
    - Los bancos 1-15 están en 0x0D040000-0x0D3FFFFF ([capítulo 03](03-mapas-memoria.md)) y el companion los pone a cero al arrancar.
    - Lo hacen `v9968_axi_backend.v` y `v9968_vram_shim.v` con `VRAM_4MB = 1`. El shim ensancha a 20 bits sus colas y las etiquetas de sus tres cachés. Con el parámetro a 0 es el de siempre, y el 60K y la 138K no lo usan.
  - **Perfil Dual:** lleva el PL de la Z1.4.17, porque con los bancos no cabe (faltaban 50 slices) y sin ellos tampoco se puede rutar. Allí no hay ni 4 MB ni cinta rápida.
  - **Prelectura:** al cambiar R#28 se invalida el byte de prelectura de la CPU, como con R#14.
  - **Programa de prueba:** `VRAM4MB.COM`, en `tools/msx` y en el kit de la SD. Prueba la CPU en los 16 bancos, enseña el fondo de cada banco y copia del banco 2 al 1.
- **Cinta rápida:** las cargas de cinta que pasan por la BIOS dejan de ir a 1200 baudios ([capítulo 10](10-cinta.md), apartado 8).
  - **PL:** `tape_trap.v` atrapa TAPION, TAPIN y TAPIOF.
  - **ARM:** `tape.c` sirve los bytes de los bloques estándar. Vuelve a los pulsos en el byte exacto en TAPIOF o cuando un cargador propio lee el CASRD.
  - **Arreglado de paso:** con un piloto de más de 32768 pulsos, TAPION elegía el bloque equivocado.
- **Menú nuevo:** la cabecera ya no enseña la velocidad.
- **Probado:**
  - Bancos de simulación: `tb_vram4mb` PASS con la caché de sprites y sin ella; `tb_lmcm`, `tb_cmdghost` y los demás, idénticos con el parámetro a 0; banco del trap de la cinta y del `tape.c`.
  - La cinta rápida, en openMSX.
  - **Sin probar en placa.**

## Z1.4.17 — 18/11/2026 · beta (solo la red) · V9968 de HRA! v0.99.10 y retoques del menú nuevo

Serie 2026111803, canal beta, **publicada el 18/11/2026** en msx.barcelona (guion `archivo/release/build_z1417.py`). Sobre la Z1.4.16:

- **V9968 al día con HRA! v0.99.10** (v0.99.2 a v0.99.10; la v0.99.11, los bancos de 4 MB de VRAM, no). FPGA_PATCH 10. Lo principal:
  - **Scroll horizontal (R#26/R#27) como en el V9958:** sin latch, con el valor del registro en vivo. El fondo lee la VRAM siempre en el mismo instante y el R#27 retrasa la salida.
  - **Arreglos de los comandos** (los siete de VDPCHK, SRCH, LOP, LFMM, LINE y LMCM). Además, el NX/NY que la CPU escribe para el comando siguiente ya no lo pisa el final del anterior: antes, una HMMV con NY = 1 podía pintar 1024 líneas.
  - **Sprites:** S16, SP3 y SCREEN 8 con EPAL = 0.
  - **SCREEN 10-12:** el borde va por la paleta y los sprites salen bien sobre el YJK.
  - El cuelgue de VDPVIEW.
  - Lo propio del MSXimus se queda: la caché de comandos, la cola de R#44, TR en reposo y el deshacer de geo3d. Detalle en `fpga/v9968/ORIGEN.txt`.
- **Menú nuevo:**
  - La cabecera dice la velocidad del MSX: 3.58 MHz sin turbo. Antes ponía siempre 5.37, porque el menú corre en turbo.
  - La T (pruebas) ya no sale en la barra lateral, pero sigue funcionando.
- Bancos de simulación en verde (detalle en `ORIGEN.txt`). **Sin probar en placa.**

## Z1.4.16 — 18/11/2026 · beta (solo la red) · Menú nuevo por defecto, con todas sus pantallas, + MIDI 2

Serie 2026111802, canal beta, **publicada el 18/11/2026** en msx.barcelona (guion `archivo/release/build_z1416.py`). Es la Z1.4.14 (abajo; Albert la probó desde la SD: el MIDI suena bien y al mismo volumen) con el **calco**:

- Las pantallas de texto del menú clásico (**Ajustes** y su mezclador, **Ayuda**, la de **lanzar**, **File-Hunter**, el **disquete USB** y los avisos que esperan una tecla) salen ahora en gráficos, con la paleta y la letra del menú nuevo. Siguen siendo las del menú clásico: cuando va a esperar una tecla (`prompt_getkey`, `browse_getkey`, que ahora usan también la espera de los Ajustes, la del mezclador y dos avisos del File-Hunter), `nui_chk` llama al bloque de arranque del menú nuevo (EE04h), que lee la pantalla de texto de la VRAM y la pinta en la página 1 de SCREEN 7. Solo se repintan las filas que cambian. El VDP se queda en SCREEN 7 mientras el menú clásico procesa la tecla, así que no se ve parpadear el modo texto.
- El menú nuevo ya salía por defecto; la C sigue llevando al clásico y la I lo trae de vuelta.
- **WiFi (W) y Pruebas (T) siguen en texto:** el WiFi es el programa de la ROM del ESP, y las pruebas tocan el VDP.
- Arreglo: el menú nuevo pone R#13 a 0. El clásico lo deja en 10h para el parpadeo del texto, y en SCREEN 7 eso alterna las páginas 0 y 1.
- Qué cambia frente a la Z1.4.13: lo mismo que en la Z1.4.14 (pack en la ventana del menú, companion y `ota_info`). Los seis perfiles llevan el PL de la Z1.4.13, resellado con la serie nueva.
- Probado: el calco en openMSX (Philips NMS 8220, con la imagen y una pantalla de Ajustes de prueba): primera pintada desde el modo texto, cambios escritos ya en SCREEN 7 y vuelta tras INITXT. El banco Z80 `emu_menu2.py` da 62 de 62. **Sin probar en placa.**

## Z1.4.14 — 18/11/2026 · beta (solo la red) · Menú nuevo con gráficos + MIDI 2

Serie 2026111801, canal beta, **preparada, no publicada** (la sustituye la Z1.4.16; guion `archivo/release/build_z1414.py`; kit de prueba desde la SD en `campanas_tmp\z1414_prueba`). Es la Z1.4.13 con el menú nuevo de la Z1.4.10 beta (`feature/menu2`, fusionada en `zynq` el 18/11):

- **Menú nuevo** (SCREEN 7, `bios/menu2`): tecla I = menú nuevo, tecla C = menú clásico; en TR y TRV sale el clásico. El companion lo sirve por los sectores virtuales FFFD0000h.
- **Qué cambia en la imagen:** el pack (solo la ventana del menú, 0x6C000-0x73FFF), el companion y `ota_info`. El fsbl, el PL estándar y la YRW801 son los de la Z1.4.13 byte a byte. Los seis perfiles llevan el PL de la Z1.4.13 sin tocar, resellado con la serie nueva.
- El guion comprueba que la BIOS de este árbol sin el enganche del menú nuevo da exactamente el menú de la Z1.4.13.
- Sin probar en placa: el menú nuevo junto con el MIDI.

## Z1.4.13 — 18/11/2026 · beta (solo la red) · MIDI 2: MIDI-PAC, General MIDI y OPL4

Serie 2026111702, canal beta, **publicada el 18/11/2026** en msx.barcelona. Albert la probó antes desde la SD: el MT-32, el General MIDI y el OPL4 suenan, y al mismo volumen. Sale de la Z1.4.12 beta (MIDI interno con Munt, perfil Amstrad CPC; sin entrada propia en este changelog) y añade el MIDI 2 ([capítulo 18](18-midi.md), apartados 14 a 17):

- **Página MIDI del panel F12** (tecla **M**): Entrada (Apagado / Interfaz MIDI / MIDI-PAC), Sonido (MT-32 / CM-32L / General MIDI / OPL4) y volumen, guardados en la QSPI.
- **MIDI-PAC**: el PL captura las escrituras del OPLL (FM, MSX-MUSIC), el ARM las convierte a MIDI (puerto fiel de `opll2midi.py`) y silencia el FM original.
- **General MIDI** con un SoundFont de `/MIDI/` (TinySoundFont en el núcleo 1) y **OPL4**: el MIDI se traduce a registros de la parte de ondas del OPL4 (tabla de la YRW801 de ALSA) por un camino nuevo ARM → OPL4 con un árbitro en `opl4_pcm`.
- **PL**: `FPGA_PATCH` 8 → **9** en el estándar, Música, TR y TRV (reconstruidos, tiempos cumplidos). **Dual, ZX y CPC** llevan el PL de la Z1.4.12 sin tocar (su RTL preprocesado no cambia: `INP(&H29)` del Dual dirá 8).
- **Companion**: `core1.bin` en una sección propia; ajustes nuevos en la QSPI (bytes 27 a 29).
- Notas del OSD: «MIDI: MT-32, GM u OPL4», «MIDI-PAC: FM a MIDI», «F12 M: pagina MIDI».
- **Arreglos del 18/11, tras la primera prueba en placa** ([capítulo 18](18-midi.md), apartado 17.8): el núcleo 1 no mapeaba como memoria normal la zona del SoundFont y caía con «core 1 error» al abrir el General MIDI; la página MIDI dice ahora por qué falla el núcleo 1; Munt sale ×1,5 (sonaba ~6 dB por debajo del GM) y el OPL4 calcula el nivel como ALSA (atenuaba ~15 dB de más).
- **Sin probar en placa**: todo lo anterior. Bancos en el PC en verde (conversor MIDI-PAC igual al Python en 12 de 12 casos, motor GM, OPL4, bucle del núcleo 1, árbitro del PL en simulación). Kit de prueba desde la SD en `campanas_tmp\z1413_prueba`.

## Z1.4.11 — 15/11/2026 · oficial (solo la red) · Perfil ZX Spectrum 48K / 128K

Serie 2026111501, canal oficial. Es **la Z1.4.9 con un perfil más**: el PL estándar (`FPGA_PATCH` = 7), el FSBL, el pack de BIOS (con su menú) y la tabla de ondas son los de la Z1.4.9; cambia el programa del ARM, que es uno para todos los perfiles y lleva la parte del Spectrum. Los perfiles Música, Dual, Turbo R y Turbo R V9990 son los mismos, resellados con la serie nueva: tras actualizar hay que volver a bajarlos (F12 → P → S, **A**). La release de GitHub sigue siendo la Z1.4.9. (La Z1.4.10 es una beta aparte, con otro menú, en otra rama: no entra aquí.)

- **Perfil nuevo: ZX Spectrum** (id `ZX`; F12 → P → S para bajarlo, Intro en la página de perfiles para cargarlo). Quita el MSX del PL y pone un ZX Spectrum **48K / 128K**: Z80, ULA, 128 KB de RAM, puerto 7FFDh, AY, teclado y mando Kempston desde el USB, y la imagen por la HDMI de siempre a 960 × 720 (cada punto 3 × 3 píxeles) o estirada a 16:9.
  - **Cinta**: ficheros `.TAP` y `.TZX` de la tarjeta de TF2 (hasta 1 MB), con **motor automático** (la cinta solo avanza mientras el Spectrum la lee) y **turbo de carga ×6**.
  - **Panel F12**: con este perfil abre una página propia, con un navegador de la tarjeta (carpetas, nombres largos) y la cinta. Al elegir un fichero reinicia la máquina y teclea la orden de carga. Teclas: M (48K / 128K), T (turbo), C (cinta automática o continua), A (4:3 / 16:9), P (pausa), R (reset), I (la página de información; Z vuelve), y F11 con el panel cerrado (pausa).
  - **Límites**: sin contención de la ULA (los efectos que cuentan ciclos contra el barrido salen desplazados), sin instantáneas `.SNA` / `.Z80`, y la HDMI va a 60 Hz (se repite un cuadro de cada seis). El panel solo se abre con un teclado USB; la máquina, el turbo y el tipo de cinta no se guardan (cada vez que se carga el perfil arranca en 48K), y el navegador enseña las 300 primeras entradas de cada carpeta.
  - **Las ROM** del 48K y del 128K van dentro del perfil. Amstrad ha dado permiso para redistribuir las ROM del ZX Spectrum, de las que conserva el copyright.
- **Companion**: todo lo del Spectrum va detrás de `zx_activo()` (MBOX+0xCC bit 4, que solo pone a 1 el PL del perfil ZX); con cualquier otro perfil el programa hace lo de siempre. En las páginas de perfiles el nuevo se llama «Spectrum» (el id es `ZX`).
- **Actualizar con el perfil ZX**: una versión recién instalada que arranca con el Spectrum (como perfil al encender) se confirma a los 20 s de Spectrum en marcha (cuentan sus cuadros, parados con el panel F12 abierto): su PL no tiene tarjeta del MSX ni Z80 de MSX que mirar. La tecla **V** de la página de información no hace nada con este perfil (el ajuste 16:9 / 4:3 es del V9968 del MSX).
- Ajustes, la cabecera del panel F12 y la OLED dicen «Z1.4.11»; `INP(&H29)` sigue dando 7 (el PL estándar no cambia).
- **Bancos** (lo que comprueba cada uno, en el [capítulo 16](16-perfil-zx.md), apartado 10): `fpga/zx/tb/run_zx.sh` (la máquina con el `G80a` real, con una ROM de prueba o con las de verdad y una cinta entera), `fpga/zx/tb/run_zx_hdmi.sh` (el camino de la imagen hasta el píxel de la HDMI), `tests/run_host_zx_tape.sh` (TAP y TZX a pulsos, contra un decodificador de referencia) y `tests/zx_host/run_host_zx.sh` (el navegador, la página y la secuencia de carga).
- **En placa (15/11)**: el Spectrum se probó con una **imagen de prueba** (un `BOOT.bin` cuyo PL ya es el Spectrum, arrancado desde la SD) y funciona. **Sin probar en placa**: el Spectrum cargado **como perfil** (el `.mxp` de la TF1 por PCAP, desde el PL estándar), que es como llega con esta versión, y el MSX de siempre con este programa del ARM. El programa del ARM de la Z1.4.11 es el de la imagen probada en placa el 15/11 más tres retoques posteriores (la confirmación de la actualización con el ZX al encender, la tecla V y el nombre), **no probados en placa**.

Detalle en el [manual](../manual/13-perfil-zx.md) y en el [capítulo 16](16-perfil-zx.md).

## Z1.4.9 — 13/11/2026 · oficial (GitHub y la red) · El R800 ya no se duerme tras un HALT, y Ajustes, GM2 y V/B en el menú

**Oficial el 13/11** (serie 2026111301): los mismos binarios de la beta del 12/11 salvo el `ota_info` (serie, fecha y `canal=oficial`); en GitHub con los cuatro `BOOT.bin` y **MSXimusZboot** (Windows y macOS), sin `.elf` ni `.bit`. Reúne las betas Z1.4.5 a Z1.4.8 (abajo). La beta fue la serie 2026111109.

El PL del estándar, Música y Dual es el de la Z1.4.7 (`FPGA_PATCH` = 7). Los perfiles **TR y TRV se recompilan** con los dos primeros arreglos. Todo sale de lo que se vio en placa con la Z1.4.4 y la Z1.4.8.

- **TR/TRV: el R800 tras un HALT largo** (`fpga/r800/r800_timing.v`):
  - **Síntoma:** en *Ghosts'n Goblins* V9990 el scroll del mapa que sale al morir iba a saltos en el perfil TRV y no en el normal.
  - **Por qué solo en TR:** el juego pasa él solo al R800 cuando ve un turbo R (`CHGCPU(81h)` desde su INIT), así que mantener pulsado el 1 no cambiaba nada. Espera cada cuadro con `EI/HALT`.
  - **El fallo:** en el HALT el regulador del R800 dejaba de contar el tiempo «de R800», y a los 4,6 ms su resta de 16 bits daba la vuelta. El R800 parecía adelantado y la interrupción que lo despierta entraba hasta 4,4 ms tarde, distinto en cada cuadro: el scroll se escribía con la pantalla a medio pintar.
  - **Arreglo:** pasados 8.192 ciclos de espera, el retraso se acota como al arrancar el R800. Por debajo de ese umbral la temporización no cambia: los bancos de antes del R800 dan la misma salida.
  - **Banco nuevo:** `fpga/r800/sim/run_trv_isr.sh`, el R800 contra el V9990 entero con el patrón del juego. La latencia pasa de 1,0-4,4 ms a 111-148 ns.
  - El mismo arreglo vale para cualquier programa en R800 que espere con HALT más de 4,6 ms, y para el R800 tras el OSD abierto o una DMA larga de la SD.
- **TR/TRV: el panel F12 dice qué CPU manda.** En la sección MSX pone «CPU R800 ROM», «CPU R800 DRAM» o, como siempre, «Z80 3,58 MHz». Lo saca de dos bits nuevos del buzón (`+0x68` bits 15:14). Antes no había forma de saberlo sin la telemetría de depuración.
- **Ajustes enseña la versión del sistema** (la de `ota_info`) y no la del PL: la Z1.4.4 decía «Z1.4.1» y la Z1.4.8, «Z1.4.7». El companion cambia en el pack, antes de soltar el MSX, las dos lecturas de los puertos 2Fh y 29h de Ajustes por `LD A,n` (`ota_menu_version` en `ota.c`). Cambia las dos o ninguna.
- **Lanzar ROM: «GM2: On/Off» y la tecla G solo si Ajustes tiene Slot 1 = Game Master 2.** Antes bastaba un mapper Konami o Konami-SCC: salía con el GM2 apagado en Ajustes.
- **Lanzar ROM: «V/B = V9991» y las teclas V y B solo si el core tiene V9990.** En el perfil TR se anunciaban, y V o B colgaban.
- **Bancos:**
  - `run_trv_isr.sh` (nuevo);
  - `ota_host`: casos 0 (versión de Ajustes) y 0b (la fila de la CPU del F12);
  - `emu_menu_dual.py` con V9990 y GM2 (1194 comprobaciones);
  - `perfil_ota_host`, `mxpf_host`, `tf2_host` y `dual_host` sin fallos.
- **Probada en placa (12/11):** *Ghosts'n Goblins* V9990 en TRV ya no da saltos; con el GM2 apagado en Ajustes, Lanzar ROM ya no lo ofrece; lo demás, bien. Fue la beta de la serie 2026111109; un día después pasó a oficial sin más cambios.

## Z1.4.8 — 11/11/2026 · beta (canal beta de la red) · Los perfiles del servidor ya no se quedan «buscando»

Serie 2026111108. El PL es el de la Z1.4.7 (los mismos `.bit`, `FPGA_PATCH` = 7: Ajustes sigue enseñando «Z1.4.7»; la página de la actualización dice Z1.4.8); los cuatro perfiles se reempaquetan con la serie nueva (F12 → P → S tras actualizar). Cambia solo el programa del ARM, por lo que se vio en placa con la Z1.4.7: en Perfiles → servidor, B no hacía nada y U se quedaba «buscando».

- **U/R y B mandan aunque haya una búsqueda en marcha** (`ota_busca` en `ota.c`): la cortan sin dejar nada abierto (la conexión HTTP, la difusión UDP y la WiFi de la S3, que se suelta y se vuelve a tomar) y buscan otra vez; B, en el otro canal. Antes `ota_tecla` las ignoraba hasta que la búsqueda acabara, y por la WiFi de la S3 son segundos.
- **La búsqueda nunca gira más de 2 minutos**: cada paso ya tenía su plazo (el peor caso por la S3 ronda 95 s), y esto es la red de seguridad por si algo se queda colgado.
- **Arrancada desde la SD, la vista del servidor también busca.** Ahí `ota_tecla` solo atiende la A (grabar la ranura A con el `BOOT.bin` de la TF1), y la vista se quedaba en «Pulsa U para buscar» sin hacer nada. La página de la actualización sigue igual (en SD, U, I y B no hacen nada allí).
- **El perfil 1 se llama «Normal»** («Standard» en inglés): en la lista de Perfiles salía como «BOOT.bin», y en los avisos como «perfil 1». El id interno y la etiqueta `[P:1]` de las ROM no cambian.
- Banco `perfil_ota_host`: tres casos nuevos (B y U a mitad de la búsqueda con cable y con la S3, y la vista del servidor arrancando desde SD), que fallan con el programa de la Z1.4.7. Siguen bien `ota_host`, `mxpf_host` y `tf2_host`.
- Salió como beta sin probar en placa; va dentro de la Z1.4.9.

## Z1.4.7 — 11/11/2026 · beta (canal beta de la red) · El V9990 con los arreglos de openMSX de noviembre

Serie 2026111107; Ajustes enseña «Z1.4.7» (`FPGA_PATCH` = 7) y los cuatro perfiles se recompilan con ella (F12 → P → S tras actualizar).

- **V9990: el motor de comandos, al día con openMSX** (sus arreglos del 5 al 9/11, medidos en un V9990 de verdad; el detalle de cada uno, en el commit `6980173`):
  - **LINE**: el término de error empieza en `max(MJ,2)/2 − 1`, se dibujan MJ+1 puntos y MJ = 0 dibuja uno. Antes toda línea inclinada daba su paso menor tarde y le faltaba un punto (y MJ = 0 dibujaba 4096).
  - **NX de 12 bits**: R#41 bit 3 cuenta y NX = 0 son 4096 píxeles (antes 2048).
  - **BD y BX**: escribir el color (R#48/R#49) borra BD; un SRCH que no encuentra deja en BX el ancho de la imagen (hacia la derecha) o 7FFh (hacia la izquierda), y BD/BX arrancan a 0 con el reset.
  - **P1, LMMV**: rellena las dos capas con R#48; R#49 ya no se cuela en la mitad de los puntos.
  - **SY y DY se escriben de vuelta al acabar cada orden**, como hace el chip (y openMSX desde siempre en los rectángulos): DY avanza NY en LMMC, LMMV, LMMM, CMMC, CMMM…, SY en LMMM, LMCM y LMMV, POINT sube SY en 1, y PSET/ADVN mueven DY según AYE/AYM. Si la CPU escribe ese registro en el mismo ciclo, gana la CPU. No se porta lo que solo hace el chip y no las versiones publicadas de openMSX (NY = FFFh al acabar, SX/DX = 0, BX = SX). El escritorio del ARM y el del menú escriben todos los registros en cada orden: no les afecta.
  - Banco nuevo: `tb_t9990_timing.sv +OMSX=1` (LINE en 445 casos contra un modelo de `executeLINE`, SRCH, BD/FC, NX = 0 y 2049, P1 y la escritura de vuelta en 10 órdenes). Con la Z1.4.6 da 478 fallos.
- **Shim del V9968**: el mux de lectura del victim buffer pasa de prioridad (una cadena de 16) a AND-OR (3 niveles), y el 2:1 de la caché de sprites lo elige `spc_hit1`. Es la misma función (A/B con `tb_manbow`: la misma imagen y las mismas lecturas tardías). Es el mismo fichero que lleva ahora el 138K, al que le hacía falta para el timing.
- **USB**: dos arreglos de host de TinyUSB (`tinyusb-upstream-host.patch`, sin subir el pin): al quitar un teclado o un ratón ya no se descuenta otro que no se llegó a montar, y una memoria que anuncie muchas unidades lógicas ya no se sale de la tabla.
- **Sin probar en placa.** Para probar: demos y juegos del V9990 (Gfx9000) que dibujen con LINE o con órdenes encadenadas, el escritorio del V9990 y quitar y poner teclados y memorias USB.
## Z1.4.6 — 10/11/2026 · beta (canal beta de la red) · Space Manbow sin rayitas y lo que quedaba del V9968 de HRA!

Serie 2026111006; Ajustes enseña «Z1.4.6» (`FPGA_PATCH` = 6) y los cuatro perfiles se recompilan con ella (F12 → P → S tras actualizar). **Probada en placa el 10/11**: *Space Manbow* ya no saca rayitas junto a los sprites.

- **Las rayitas de *Space Manbow*** (ruido de una línea alrededor de la nave y de los enemigos, visto en placa el 10/11 y presente desde al menos la Z1.2.6): el motor de sprites del V9968 lee el dato 14-15 ciclos después de pedirlo, sin esperar, y la VRAM de la Zynq está en la DDR detrás de una caché (el *shim*). En el SCREEN 4 de Konami las tablas de sprites (C800h, F000-FFFFh) caían en las mismas entradas de la caché que las del fondo (0000-3FFFh), el fondo las desalojaba en cada línea y la lectura del sprite iba a la DDR y llegaba tarde: el sprite se pintaba una línea con la X, el color o el patrón de otro. Arreglo: una **caché solo de sprites** de 8 KB en el shim (`v9968_vram_shim.v`, bloque _M1, parámetro `SPC`), que el fondo no puede desalojar y que se sirve en el mismo ciclo que la caché grande. Encontrado con un banco nuevo, `tb_manbow.sv`, que mete en el VDP la VRAM y las interrupciones reales del juego sacadas de openMSX (`manbow_cuadro.tcl`): con VRAM perfecta el cuadro sale idéntico al de openMSX; por el shim, 188 píxeles en rayas; con la caché de sprites, 0 lecturas de sprite equivocadas desde el segundo cuadro. Solo en la Zynq (el Tang usa el mismo shim con `SPC = 0`).

- **Sprites y R#23** (HRA! `c71bc9d`, la otra mitad): la línea de los sprites (con el scroll vertical de R#23) se fija al empezarla. Si el programa cambia R#23 a mitad del barrido de planos, ya no se mezclan dos líneas: la portada de *Dragon Quest II* llegaba a ver 10 sprites en una línea y marcaba un 9.º sprite falso. La Y de la colisión (S#5/S#6) sale de la misma línea.
- **LMCM** (HRA! `419d1ff`, `6094db2`): el comando que pasa la VRAM a la CPU por S#7 leía las coordenadas de destino (DX, DY) en vez de las de origen (SX, SY); ahora lee el origen, como el V9938, y espera a que avancen los contadores entre píxel y píxel. Escribir R#44 carga el color que se lee en S#7 y, con LMCM en marcha, no baja TR.
- Bancos nuevos: `tb_svp_hra.sv` (el banco de HRA! de la selección de sprites, adaptado; su prueba de R#23 falla con la Z1.4.5 y pasa ahora) y `tb_lmcm.sv` (LMCM leído por S#7 con el VDP completo: con la Z1.4.5 fallan los 7 casos, ahora pasan los 14 en modo normal y rápido). Con R#23 fijo la pantalla sale idéntica byte a byte.

## Z1.4.5 — 10/11/2026 · beta (canal beta de la red) · El V9968 de HRA! v0.96-v0.98

Tres arreglos del V9968 de HRA! (sus versiones v0.96 a v0.98, del 6 al 8/11), portados a mano sobre nuestros ficheros:

- **S#0: el 5S se lee a 0 mientras F = 1** (HRA! `c71bc9d`). La rutina de la interrupción de VSYNC ya no ve el 5.º sprite que se marcó durante la imagen. *Dragon Quest II* lo usaba para esconder el logo de su portada. openMSX hace lo mismo («Dragon Quest 2 needs this»). Leído fuera de la interrupción (con F = 0), el 5S se ve como antes.
- **Sprites con CC = 1 y plano 15** (HRA! `1df063f`). La mezcla de los planos empezaba una fase antes de tiempo: un sprite con CC = 1 sin otro con CC = 0 delante se veía (basura en la demo de *AshGuine III*) y, con 16 sprites por línea, el último salía un píxel a la derecha. La colisión cuenta también el plano 13.
- **Comandos del VDP en la franja B** (HRA! `a849a2c`). El motor de comandos podía dar por aceptado un acceso a la VRAM que se llevaba un sprite (*Dragon Slayer* se colgaba en el calabozo). En nuestro RTL ese caso no se da en ningún modo medido; queda cerrado igualmente.
- **Ajustes enseña «Z1.4.5»** (el PL cambia: `FPGA_PATCH` = 5). Los cuatro perfiles (Música, Dual, TR, TRV) se recompilan con el mismo V9968; con la serie nueva (2026111005) hay que volver a bajarlos (F12 → P → S).
- Bancos nuevos en `tools/v9968_sim`: `tb_sprite_cc.sv` (CC = 1, prioridad, 16 sprites por línea: con el RTL anterior falla el CC = 1 y el plano 15), `tb_slotb.sv` (la franja B en 19 modos y configuraciones, y HMMV/LMMM con la pantalla encendida) y fases nuevas en `tb_spcol.sv` (el 5S con F = 0 y F = 1). Detalle en `fpga/v9968/ORIGEN.txt`.
- **Sin probar en placa.** Para probar: la portada de *Dragon Quest II*, la demo de *AshGuine III*, *ZANAC A.I.* (MSX1: OCM-PLD no aplica el 5S AND NOT F en sprites modo 1 por este juego; HRA! y nosotros sí) y *ZANAC EX* / *Space Manbow*.

## Z1.4.4 — 10/11/2026 · GitHub y red · La ranura A desde la SD (sin Vivado)

**Una placa nueva ya no necesita Vivado.** Con SW1 en SD y el `BOOT.bin` de la versión en una microSD FAT32 o FAT16 en TF1, **F12 → U** enseña *BOOT.bin de la SD* y la tecla **A** lo lee y **A, A** lo graba en la ranura A (la de fábrica) de la QSPI. Después, SW1 en QSPI y todo lo demás (preparar la tarjeta de perfiles con F12 → P, bajar los perfiles, actualizar por la red a la ranura B) es el uso de siempre.

- **`bootsd.c`**: lector de solo lectura de la FAT32 o FAT16 de TF1, lo mismo que lee el BootROM para arrancar (con o sin MBR, cualquier tamaño de cluster, fichero fragmentado, nombres largos); entre 4 KB y 8 MB. Reconoce la FAT32 como Windows, por su estructura y no por el número de clusters: la primera prueba en placa rechazaba la tarjeta de los perfiles reformateada en Windows, y la segunda una tarjeta en FAT16 con la que la placa arrancaba. Si no encuentra ninguna, debajo del error dice lo que vio (`MBR 0E 00 00 00 P1:FAT12`, `Sin MBR: exFAT`...).
- **Se comprueba antes de grabar**: cabecera de arranque, `ota_info` y que sea de esta placa. La relectura se compara byte a byte con lo leído. Se borra también el registro de la B, para que el FSBL no salte a una B vieja.
- **Sin riesgo de bloquear la placa**: si se va la luz a mitad, la QSPI no arranca pero la SD sí, y se repite.
- En SD la página no busca por la red (la actualización por red graba la B y desde SD no arranca).
- **Documentación**: lo que hace falta y la puesta en funcionamiento paso a paso, en el README y al principio del capítulo 02 del manual, con una foto de la ranura TF1.
- Serie 2026111004: los perfiles se vuelven a publicar con ella (el mismo contenido que los de la Z1.4.3); un perfil solo se carga con el sistema de su serie, así que tras actualizar hay que volver a bajarlos (F12 → P → S).
- Comprobado en los bancos de PC (`tests/bootsd_host`, casos 25 a 28 de `tests/ota_host`) y **en placa** el 10/11: lee el `BOOT.bin` de una tarjeta FAT16, graba la ranura A y la placa arranca de ella con SW1 en QSPI. Falta probar un apagón a mitad de la grabación. El PL no cambia.

Detalle en el [manual](../manual/02-instalacion.md) (*Puesta en funcionamiento*, y 4.1) y en el [capítulo 11](11-actualizacion.md), sección 11.

## Z1.4.3 — 09/11/2026 · GitHub y red

Reúne la Z1.4.1 y la Z1.4.2 (que no llegaron a publicarse por separado) con la TF1 solo para perfiles: es la primera versión oficial después de la Z1.4.0.

**La microSD de TF1 deja de ser la unidad B: de Nextor y pasa a ser solo la tarjeta de los perfiles.** El MSX ya no la ve de ninguna manera.

- **Quien tenga datos en B: (la TF1 como segunda unidad, desde la Z1.2.13) deja de verlos con esta versión.** Hay que copiarlos antes a TF2 o a un PC. Al preparar la tarjeta la placa avisa de que tiene datos de MSX-DOS (*la antigua B:*) y la borra entera.
- **La placa prepara la tarjeta sola** (F12 → P): una vacía se prepara sin borrar nada; una con otros datos (FAT32 de fábrica, exFAT, la FAT16 de la antigua B:...) pide dos confirmaciones (**B**, y luego Intro; otra tecla o 10 s sin tocar cancelan) y se borra **entera**. La deja con una partición FAT32 de 128 MiB (`MSXIMUS-Z`, con un `LEEME.TXT`; ahí puede ir el `BOOT.bin`) y otra de 512 MiB para los perfiles que Windows no muestra ni ofrece formatear. Hace falta una tarjeta de 1 GB o más.
- **Salvaguardas**: con la placa arrancada desde SD no se prepara ni se borra, aunque se confirme (*«Pon SW1 en QSPI para prepararla»*); se comprueba que la tarjeta guarda lo que se le escribe antes de tocar nada; el MBR se escribe el último, así que si se va la luz la tarjeta queda como estaba o a medias (**T** la termina).
- **Las tarjetas de las betas siguen funcionando tal cual** (la partición de perfiles compartida con una FAT). **B → Convertir** las deja como una nueva y pierde los perfiles instalados, que se vuelven a bajar.
- **Aviso de tarjeta nueva** en la página de información del F12 y en la OLED, sin bloquear nada.
- **Tras preparar con cable**, la placa busca en el servidor y baja los perfiles sola; por WiFi hay que pulsar S y A (el MSX se queda sin ESP mientras baja).
- Los drivers de Nextor no se han tocado: el companion contesta que no hay dispositivo 2. El PL no cambia.
- **El firmware del ESP32-S3 ya no vive en este repositorio**: sale de `esp32/` y se mantiene en [Papipapito/ESP32-for-FPGA](https://github.com/Papipapito/ESP32-for-FPGA) (rama `c6`). Solo queda aquí `tsxcat.h`, que el companion usa (ahora en `fpga/zynq/arm/companion/`). El sistema no cambia.
- Imágenes con el PL de la Z1.4.1/Z1.4.2 (no se recompila): Ajustes sigue enseñando «Z1.4.1»; la versión del sistema, «Z1.4.3», se ve en la cabecera del panel F12 y en la OLED. Serie de la OTA 2026110801.

Detalle en el [manual](../manual/03-tarjeta-sd.md) y en el [capítulo 12](12-companion.md), apartado 5.9.

## Z1.4.2 — 06/11/2026 · sin publicar por separado (va en la Z1.4.3) · Multidisco

- **Juegos de varios discos en un `.dsk`**: un fichero de N × 720 KB se monta como N discos de Nextor. Se cambia con el número del disco mantenido y la tecla que pida el juego. Detalle en el [manual](../manual/06-msxdos-nextor.md).
- **Tipo «Multidisco»**: en la ficha del menú, un `.dsk` de varios discos sale como «Multidisco»; uno de 720 KB, como «Disco».
- **Espacio perdido en particiones FAT16**: cada montaje de un `.dsk` creaba de nuevo `NEXTOR.EMU` y perdía un cluster. Ahora se reutiliza. Lo ya perdido se recupera con `chkdsk /f` en el PC.

## Z1.4.1 — 05/11/2026 · sin publicar por separado (va en la Z1.4.3)

Perfil nuevo **Turbo R V9990** y dos arreglos. Los perfiles se bajan desde el panel: F12 → P → S.

- **Perfil Turbo R V9990** (`TRV`): el Turbo R con V9990, OPL4, MSX-Music, tecla Pausa y ventana como en el sistema estándar, y **ROM NEO-16 de hasta 16 MB**. Sin Y8950. Con él corre Monkey Island 2 de Maggoo.
- **Perfil Turbo R**: las ROM de 4 MB o más lanzadas desde el menú salían a MSX-DOS sin arrancar. Arreglado.
- **Nextor 3.0 final** en lugar de la beta 2, con el mismo driver. Las unidades se asignan en orden de dispositivo: A: es la tarjeta de TF2 aunque la de TF1 tenga una partición activa.
- **Nextor 3, modo DOS 1**: deja 640h bytes más por unidad. Illusion City en `.DSK` arranca desde el menú en los perfiles Turbo R y Turbo R V9990.

Detalle técnico en el [capítulo 15](15-perfil-tr.md).

## Z1.4.0 — 04/11/2026 · GitHub y red

Reúne las betas Z1.3.2b1 a b10 (más abajo) y estrena el perfil **Turbo R**. **Los perfiles Música, Dual y Turbo R se bajan desde el panel: F12 → P → S**, después de actualizar a esta versión. Los de una versión anterior hay que volver a bajarlos (**A** los baja todos).

Perfil **Turbo R** (F12 → P):

- **R800 y Z80 con cambio en caliente**, BIOS y BASIC 4.0 del turbo R, modo ROM y modo DRAM, MSX-MUSIC, kanji. La memoria va al ritmo de un turbo R real (Z80BENCH 1.5.1, Mem 8bit: 1261 kB/s; real 1255). La frecuencia equivalente de CPU es 19,7 MHz (openMSX 20,59).
- **PCM del turbo R** (A4h/A5h), en el canal 4 del mezclador. `CALL PCMPLAY` y `PCMPLAY.COM`.
- **OPL4 completo** (FM y wave, con la YRW801), **2 MB de mapper**, ROM del ESP en el slot 3-3 (FileHunter, W y UNAPI) y **Nextor 3**, que va dentro del perfil y necesita una SD de Nextor 3.
- **El menú lanza ROM en el R800** con `[R800]` en el nombre largo del fichero; por defecto, en Z80.
- **Sin** Y8950, V9990, geo3d ni las aplicaciones del FS-A1ST.
- **SofaRun carga ROM** como ESE SCC. Tras apagar la placa, borra la carpeta `SETTINGS` antes de lanzarlo: la vuelve a crear sola.
- **Mezclador:** el canal 4 pasa a llamarse `AUDIO/PCM` en todos los perfiles.
- **Perfiles:** un `.mxp` puede llevar datos además del bitstream.

Detalle técnico en el [capítulo 15](15-perfil-tr.md).

## Z1.3.2b10 — 02/11/2026 · beta

Cambios en el PL (V9968: sprites en YJK) y, solo para el perfil Dual, en el companion, el menú y el driver de Nextor de A (MSX-DOS en B).

- **SCREEN 10, 11 y 12: los sprites se ven y caen donde deben.** Hasta ahora un sprite sobre un píxel YJK quedaba tapado por el
  color YJK (en SCREEN 12 no se veía nunca) y, sobre los puntos con A = 1 de SCREEN 10/11, salía 4 píxeles antes que el fondo. Ahora
  se dibuja sobre cualquier píxel (YJK, A = 0 o A = 1) con su color de la paleta de 16 colores y en el píxel del fondo que le toca,
  como en el V9958 real y en openMSX. Los sprites con mezcla (modo 3, TP) se mezclan con el color YJK del fondo. SCREEN 8 (sprites con
  su tabla fija de 256 colores), SCREEN 5-7 y SCREEN 10-12 sin sprites salen igual que antes, ciclo a ciclo en simulación.
- Sigue igual: la imagen de SCREEN 10, 11 y 12 entera (fondo, borde y ahora los sprites) sale 4 píxeles a la derecha que en SCREEN 8
  (el decodificador YJK retrasa el fondo 4 celdas; en el V9958 real no hay desplazamiento).
- **Perfil Dual: MSX-DOS en la máquina B.** B corre **Nextor 2.1.4** propio y ve la **misma tarjeta de TF2 que A** (entera, su primera
  partición FAT es `A:`). Sin PL nuevo (el bitstream es el de la b8): el cartucho de B es su megaram Konami SCC en modo RAM; el driver
  de Nextor-B habla con el companion por un buzón de 512 + 64 bytes en la DDR, con DI mínimo en las escrituras, una expulsión de la caché
  de B por conflicto de índice (lectura de `6xxxh` antes de `7xxxh`) para ver lo que escribe el ARM, una etiqueta de secuencia (SEQ/ACK) y la
  cancelación de la orden si el ARM no contesta en ~3 s. El companion lleva el Nextor de B comprimido (59 KB) y lo compone al lanzar.
  Capítulo técnico 14, apartado 14.
- **Una sola máquina escribe en la SD: la *dueña*.** La otra solo lee y su escritura da *Disk write protected*. La **D sola** del menú
  lanza el juego en A, arranca MSX-DOS en B y deja la SD en **B**; **Shift + D** manda el juego a B y devuelve la SD a **A**. En el panel
  F12 → Máquina B: tecla **D** = cambiar la dueña (solo con MSX-DOS en B), tecla **M** = MSX-DOS en B. La barra de B dice *MSX - B  MSX-DOS*
  y la tarjeta de abajo, *SD: escribe B / A*. **La que gana la escritura se reinicia** (B: Nextor-B se recompone; A: aviso en el panel
  «Reinicia A si usa MSX-DOS» si B escribió), salvo la D sola con B ya corriendo MSX-DOS y ya dueña. **La SD vuelve sola a A** cuando B deja de
  correr MSX-DOS (P, reinicio al BASIC, C, Shift + D, un cartucho cambiado por JTAG). **No hay «cambiado»** (`DEV_STATUS = 2` hace que Nextor
  desmapee todas las unidades de una tarjeta con varias particiones): los dos LUN son fijos, y la que lee sin ser dueña puede ver datos viejos hasta
  que se reinicie.
- **A sigue guardando la SRAM de la partida con la SD en B.** El menú (`launch_rom`) pinta el escritorio y manda `"V","A"` **después** de
  `srm_launch` y `gm2_launch`, así que A crea o carga el `.SRM` mientras aún escribe; el companion saca de los descriptores del menú
  (`SRM1`, `GM2S`) y de la cadena de clusters de la FAT los rangos de sectores donde A conserva la escritura (el `.SRM` partido en clusters
  da varios). Libres en el menú (castellano / inglés): página 1 18 → 10 B / 227 → 219 B, código en `#A000` 83 → 70 B / 85 → 72 B.
- **Driver de Nextor 2.1.4 de A** (`bios/nextor214/driver.mac`): con el perfil Dual (detectado por el bit 7 del puerto `#45`) una escritura
  rechazada se devuelve como `.WPROT` (pregunta el motivo al companion con el sector mágico `7FFFFFFDh`). `DEV_STATUS` de la TF2 deja de leer
  `(IX+0..3)` sin cargar IX. Sin Dual el driver hace exactamente lo mismo que antes (`tb/test_driver_a.py`, comparado con la ROM anterior,
  incluido el tráfico por los puertos). Los packs de la Zynq hay que regenerarlos con la ROM y el menú nuevos. Nextor 3: pendiente de Nextor 3.0.
- Otros arreglos de la revisión: la tarjeta de TF2 cambiada con Nextor-B puesto (B contesta «sin tarjeta» hasta recomponerlo con M),
  `sd_ceder` atiende también el buzón de B, la escritura de A en la imagen IMG2 pasa por la comprobación de la dueña, los textos de Nextor-B en inglés.
- Herramientas: `make b` en `bios/nextor214` (`Nextor-2.1.4.MSXimusB.ROM`), `tools/gen_nextor_b_h.py` (la ROM comprimida del companion),
  `tb/run_msx_b.sh --scc [--slowb n | --serialb n]` (el RTL real de B), `tb/run_emu_nextor_b.sh` (Nextor-B en el emulador Z80 con un ARM falso:
  Disk BASIC, **MSX-DOS 2 hasta el `A:\>`**, una tarjeta de dos particiones, timeout, respuesta tardía, `mode_a` bloqueado y los negativos),
  `tb/test_driver_a.py` (36), `tb/emu_menu_dual.py` (660) y `tests/dual_host` (569). El `A:\>` de MSX-DOS 2 solo se ha visto en el emulador de juguete:
  falta verlo en placa.
- Pendiente (fase 2): «D con un `.DSK`» (el mecanismo de rangos de A está; falta la tecla en la pantalla del `.DSK` y sacar el rango del disco), la TF1
  para B, Nextor 3.0, la escritura directa del ARM en la RAM de B.
- Beta construida para los tres perfiles (estándar, Música y Dual). El MSX-DOS de B no necesita PL nuevo. Nada de esto está probado en placa.

## Z1.3.2b9 — 01/11/2026 · beta

Cambios en el PL (V9968 y gestor de ventanas); el companion no cambia.

- **geo3d: las caras planas se rellenan más deprisa en SCREEN 8.** Una fila rellena de una cara sin textura (LINE horizontal con
  LOP = IMP, desde X < 256) se ejecuta como HMMV de una fila: el mismo resultado en la VRAM y en los registros del VDP (también si el Z80
  aborta la fila con otro comando o reescribe NX/NY a mitad de ella), con menos de la mitad de ciclos por fila (100 píxeles: de 992 a 414 ciclos en simulación). Sin ajuste de software. Solo SCREEN 8: SCREEN 5-7,
  SCREEN 10-12, las líneas de alambre, las texturas y las LINE del Z80 siguen como antes. HRA! mide en su cartucho 17,1 → 9,2 ms por
  cuadro (idea de **muhanpong**, issue #9 de HRA!).
- **SCREEN 10 y 11: los puntos con A = 1** (los 4 bits altos del byte son el número de paleta) salían con un color de 256 y una
  celda adelantados; ahora salen con su color de paleta y en su sitio. SCREEN 8 y 12 no cambian. (HRA!, v0.93.)
- **Gestor de ventanas del V9990 (PL):** un clic en el cuadradito cian de la barra de título ya no arrastra la ventana (la zona
  es el cuadradito y 2 px a cada lado, la misma en que el companion detecta el clic del silencio en el perfil Dual; en el estándar
  el cuadradito es de adorno). Perfil Dual: con A en silencio, el cuadradito de su barra sale hueco y gris, como el de B.
- Esta beta está construida para el perfil estándar. El **Música** y el **Dual** llevan el cambio de paleta y el del gestor de
  ventanas (el cuadradito gris de A es solo del Dual) cuando se reconstruyen; ninguno de los dos lleva geo3d. Nada de esto está
  probado en placa.

## Z1.3.2b8 — 01/11/2026 · beta (perfil Dual)

- **Perfil Dual: la tecla D lanza la ROM en A.** Con el perfil Dual cargado, D en «Lanzar ROM» lanza la ROM en la máquina A
  (como RETURN y V: mismo mapper, SRAM y Game Master 2) con el escritorio de dos columnas, y deja a B corriendo **sin
  cartucho** (MSX BASIC) como segunda máquina; si B ya corría, se queda como estaba. La tarjeta dice *JUGANDO* con la ROM de A
  y la barra de B, *MSX - B  BASIC*. Lo de antes (la ROM a B) pasa a **Shift + D**; el pie del menú no lo anuncia (no cabe).
  Sin el perfil Dual nada cambia. A a ×0,75 con B al lado no cabe en 1280 px: las ventanas se quedan como estaban.
- **Perfil Dual: sonido por máquina.** El cuadradito cian de la barra de cada ventana (clic) o las teclas A y B del panel F12 →
  Máquina B silencian o activan el sonido de A (PSG, SCC, FM, MSX-AUDIO, música del menú y monitor de la cinta) o de B (su PSG).
  En la barra de B el cuadradito se queda gris y hueco; la tarjeta *JUGANDO* lleva la línea *Sonido  A: si  B: no*; el panel
  la repite. Los silencios se quitan solos al parar B y al reiniciar A, y cada escritorio nuevo empieza con todo sonando.
  Cambio en el PL del Dual (`dual_mute.v`, bits 22-25 de la segunda palabra de control, bits 47-48 de la telemetría `+0xD0`; la
  cuenta de muestras de la telemetría pasa a 15 bits); el estándar y la Música no cambian.
- **Los perfiles salen con su nombre**: *Música* (en inglés *Music*) y *Dual*, en la página de perfiles del F12 y en sus avisos.
  El id interno no cambia (perfiles instalados, actualización por red, etiquetas `[P:MUSICA]`); la etiqueta `[P:MUSIC]` también vale.

## Z1.3.2b7 — 01/11/2026 · beta

- El USB host (teclados, ratones y mandos) ya no se queda mudo tras horas encendida. Tres arreglos en el driver USB del ARM
  ([capítulo 12](12-companion.md), apartado 5.2):
  - El EHCI de TinyUSB daba una transferencia por terminada antes de que el controlador la hiciera (con 0 bytes) y dejaba
    un mismo qTD en dos endpoints; el endpoint de estado del hub dejaba de avisar de los cambios de puerto. Ahora una
    transferencia termina cuando el controlador retira su qTD y el overlay del QH ya está inactivo.
  - El aviso de transferencia terminada (USBINT) se borraba después de repasar las colas: una transferencia que acababa
    durante el repaso se quedaba sin procesar hasta el siguiente aviso, y sin más tráfico (enumeración tras un reinicio,
    hub ocioso) para siempre. Ahora se borra antes, y el bucle del companion repasa las colas cada 8 ms aunque no haya aviso.
  - Vigilante del EHCI: cada ~0,5 s mira que el motor periódico avance; si lleva 1,5 s parado (con dispositivos de
    velocidad completa o baja detrás del hub) reinicia el USB solo —suelta las teclas, resetea USB0 y el PHY y vuelve a
    enumerar el hub—, como mucho una vez cada 5 s. Los dispositivos tardan unos segundos en volver. F12 enseña «USB
    reiniciado: n» si ha ocurrido (cuenta desde que enciende la placa).
- `tools/usbreset.tcl` fuerza ese reinicio por JTAG, y `usbdiag.tcl`, `usbqh.tcl`, `usbsplit.tcl`, `usblinks.tcl` y
  `usbwatch.tcl` miran el estado del EHCI sin tocarlo.

## Z1.3.4 — 31/10/2026 · solo red

- **geo3d también en 8Dh/8Fh**, los espejos de su cartucho externo, igual que el V9968 contesta en 88h-8Ch. Las demos
  *geo3d motion stage* de renatus (`MOT2N`, `MOT8N`) buscan primero un V9968 externo: lo encontraban en el espejo 88h,
  pedían el geo3d en 8Dh/8Fh y, sin él, se paraban con el borde amarillo («falta geo3d»).
- **Los registros 0-13 del PSG interno se leen por A2h** (antes solo el 14 y el 15; el resto daba FFh), como en un AY real.
  VGMPlay comprueba así que hay PSG interno: sin él, en los VGM con dos AY (1942) solo sonaba uno, por el PSG externo.
- Ajustes enseña Z1.3.4 (`FPGA_VERSION` A3h, `FPGA_PATCH` 4). PL: 99,86 % de slices, BRAM 131/140, WNS +0,994 ns. La serie de la OTA es la 2026103104 (por encima de las
  betas Z1.3.2bN, que llevan además los perfiles del PL y serán la Z1.4).

## Z1.3.1 — 30/10/2026 · solo red

Un arreglo de la Z1.3: se publica solo por la actualización por red, sin etiqueta ni release en GitHub (la release sigue siendo la Z1.3.0).

- Escritorio vivo en el V9990 con el juego en la ventana (teclas V y B del menú al lanzar una ROM o un `.dsk`): barra
  superior con la hora, tarjeta «NOW PLAYING» con el nombre del juego y tarjeta «SYSTEM» con la IP (cable o WiFi de la
  ESP32-S3), la temperatura, el tiempo encendido, el turbo de la CPU y el USB. Lo pinta el ARM por un canal de la DDR
  hacia los puertos del V9990 (el Z80 tiene prioridad; [capítulo 13](13-v9990-geo3d.md)).
- Hora de red: SNTP por cable o NTP por la WiFi de la ESP32-S3, con el horario de verano europeo. Sin red, el reloj en
  hardware del gestor de ventanas (sale del RTC del MSX; R#55 bit 0 lo quita).
- Las ROM con un disco dentro (DSK2ROM, como *Sonyc* de Analogy) arrancan: el menú reinicia la BIOS con la ROM puesta y
  sin Nextor, que no cabe con ella.
- La ventana lleva 8 puntos de margen a cada lado: los juegos que mueven la imagen con el ajuste horizontal R#18
  (*Sonyc*) ya no salen cortados.
- Pantalla completa del V9968 en 4:3 con Scale3x: F12, la tecla V alterna 16:9 y 4:3 y se guarda en la flash. Cada
  punto ocupa 3 × 3 píxeles, con barras negras a los lados. Los modos de 512 puntos (SCREEN 6, 7 y texto de 80
  columnas) salen sin filtro, a 1,5 píxeles por punto. Solo a pantalla completa ([capítulo 05](05-v9968.md)).
- La máquina ya no se identifica como turbo R. Del S1990 solo queda el temporizador del sistema (E6h/E7h), que usan
  las demos de geo3d de kanon-ai; E4h y E5h contestan FFh y no hay firma ni CHGCPU. El turbo de 5,37 MHz (F11) sigue
  igual.
- En Ajustes, RETURN cambia la opción igual que ESPACIO (lo que ya decía la leyenda).
- La pantalla de pruebas (T) enseña bien la versión del core (antes salía «:.3»).
- La ventana V cabe en pantalla (WX 180): las tarjetas del escritorio en modo V son más estrechas, de 19 caracteres, y WiFi/LAN va en la cabecera de SYSTEM.
- Ajustes enseña Z1.3.1 (`FPGA_VERSION` A3h, `FPGA_PATCH` 1). El PL está al 99,80 % de slices (BRAM 130,5/140, WNS +0,288 ns).

## Z1.3.0 — 30/10/2026 · GitHub y red

- Una sola salida HDMI para el V9968 y el V9990, compuestos píxel a píxel (compositor V9991) y a 60,000 Hz en todos los
  modos: se acaba el parpadeo de los monitores que rechazaban los 59,92 Hz.
- La ventana del V9968 dentro del escritorio del V9990: teclas V y B al lanzar una ROM, con el gestor de ventanas por
  hardware (marco, puntero y arrastre con el ratón USB). B5 (640 × 400) y B7 (1024 × 212/424) en el V9990.
- Canal beta en la actualización por red: la tecla B de F12 → U alterna *Oficial* y *Beta*.
- La OLED y el panel F12 dicen «V9991» con la ventana o el Video9000 (antes decían «V9968»).
- Los registros de la ventana (R#55-R#62) se aplican enteros: un WX o un WY escrito en dos OUT ya no se ve a medias
  durante un cuadro.
- Ajustes enseña el tercer número de la versión en decimal.

## Z1.2.13 — 28/10/2026 · GitHub y red

- File-Hunter acepta ROMs de hasta 8 MB.
- La microSD de TF1 es el dispositivo 2 de Nextor (FAT12/FAT16 de hasta 4 GB, se detecta al encender o reiniciar el MSX).
- Drivers de Nextor 3.5.4 en Nextor 2.1.4 y en Nextor 3.
- V9990: los modos entrelazados son estables, sin líneas sueltas arriba ni píxeles de la línea siguiente en color directo.
- Problema conocido: el panel F12 no se ve mientras el HDMI muestra el V9990 (Pausa vuelve al V9968).

## Z1.2.12 — 27/10/2026 · red

- V9990 en PAL a 50 Hz; CMMC y CMMM (*Chase H.Q.*), 16 bpp, YJK/YUV y P#2 como el chip.
- OPL4: el wave se interpola entre muestras y los temporizadores del FM son exactos.
- Reloj con el RTC nuevo de OCM (fecha válida tras un arranque en frío).
- geo3d v2.0: hasta 1.023 vértices y caras.
- El menú detecta el mapper de *Xybots* sin etiqueta.

## Z1.2.11 — 21/10/2026 · red

- V9990: el scroll se reinicia con R#17/R#21 a mitad de pantalla (*Xybots*), y la componente G de la paleta se lee bien.
- El menú deja el slot 3 como tras un arranque en frío al lanzar una ROM (*Sol Negro*).

## Z1.2.10 — 16/10/2026 · red

- OPL4 wave: la envolvente para en −60 dB como el chip, LFO exacto, el registro F8h ajusta cada lado del FM.
- Z80: `LD A,I` y `LD A,R` ponen todos los flags como la CPU real.

## Z1.2.9 — 15/10/2026 · red

- OPL4: sin el ruido fuerte en los fundidos de MoonBlaster Wave; las lecturas de registros no perturban las notas.

## Z1.2.8 — 15/10/2026 · red

- OPL4 wave con DAMP y pseudo-reverb como el chip; OPLL (IKAOPLL) al día con su upstream.

## Z1.2.7 — 14/10/2026 · red

- Motor wave del OPL4 como el YMF278B: margen para 24 voces, fundidos de TL, tasas de la envolvente y pan a −3 dB por paso.

## Z1.2.6 — 13/10/2026 · red

- OPL4: la activación NEW2 también por el puerto C5h (los discos del MoonBlaster Wave BASIC driver vuelven a sonar).

## Z1.2.5 — 13/10/2026 · red

- OPL4 como el chip real: F8h arranca en 1Bh, vibrato y trémolo del FM como el YMF262; el panel F12 comprueba la ROM de ondas.

## Z1.2.4 — 05/10/2026 · red

- Los registros de slot del wave del OPL4 se releen bien a la primera.

## Z1.2.3b6 — 03/10/2026

- Nextor 3.0 beta 2 en las variantes de Nextor 3, con sus herramientas.

## Z1.2.3b5 — 02/10/2026

- El menú lee el mapper de la firma de tipo de ROM de MSXgl.

## Z1.2.3b4 — 02/10/2026

- Actualización por red sin cable, por la WiFi de la ESP32-S3; actualizaciones desde msx.barcelona con TLS.

## Z1.2.3 — 01/10/2026

- Menús, Ajustes y panel en castellano o en inglés: cuatro variantes.

## Z1.2.2 — 01/10/2026

- Actualización por red: ranuras A/B en la QSPI, FSBL propio y manifiesto firmado. Panel F12 en color.

## Z1.2.1 — 30/09/2026

- Tres arreglos del V9968 de HRA! (puerto 99h, DIY, paso de píxel).

## Z1.2 — 18/09 a 29/09/2026

- V9990 en los puertos 60h-6Fh con su propia imagen (Pausa conmuta).
- geo3d de Alex Moncks en 9Dh/9Fh.
- Megaram de 8 MB con ASCII16-X; IKAOPLL; estéreo canal a canal en todos los chips.
- Ethernet con TLS; cinta web (TSX/CAS desde File-Hunter); disquetera USB de 3,5"; música WAV y MP3 en el menú.
- Navegador ordenado; las rayas de arranque del V9968 desaparecen.

## Z1.1 — 18/09/2026

- Cinta virtual: TSX y CAS desde la SD.

## Z1.0 — 17/09/2026

- Primera versión de la línea Zynq: el MSX2+ con V9968 en la ZYNQ MINI, la SD por el companion, USB, OLED,
  ajustes en la QSPI, WaveGame y el mezclador por fuente.

## Pendiente

- Con el V9968 por frame buffer sobra el búfer de línea del escalador de su `video_out` (dato de HRA!), que libera
  memoria. Un ajuste «baja latencia» (el V9968 enganchado, sin el cuadro de más del frame buffer), aparcado.
- **Siguiente**: la microSD de TF1 desde el menú (navegar y lanzar también desde TF1). La página 2 del menú ya tiene
  155 bytes libres para ello (la ayuda pasó a la página 1).
- **Después de la Z1.3.1**
  - Perfiles de bitstream como cartuchos (en estudio).
  - USB2SLOT (placa de MSXRetroThings): volcar cartuchos reales desde el menú y slot en vivo. La PCB está en camino.
- **V9990**: faltan B0 y B6, LINE en dos casos, PSET/ADVN, kanji CMMK y el EOR del cursor; *LIFEARTH* por la cadena de
  la BIOS; la fuente kanji en la DDR.
- **Ethernet**: se queda como está. Si falta espacio en el FPGA, es lo primero que sale (la red va por la ESP32-S3).
- **Disquetera USB**: sin probar con una unidad sana.
- **Hilos abiertos**: HRA! #7 (FIFO del LMMC); avisar a buppu3 del reinicio del scroll con R#17/R#21 y a DiHalt
  de la espera de *Shao-lin's Road*; rampa069/v9990 #2 (LICENSE).
- Guiones de 8 px en *Xevious* (compartido con el núcleo original): aparcado.
