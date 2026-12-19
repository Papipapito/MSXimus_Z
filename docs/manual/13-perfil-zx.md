# 13. El perfil ZX Spectrum

Desde la **Z1.4.11** el MSXimus Z tiene un perfil que no es un MSX: el perfil **ZX Spectrum** convierte la placa en un ZX Spectrum **48K** o **128K**. Se instala y se carga como cualquier otro perfil ([capítulo 04](04-menu.md), apartado 10), pero mientras está cargado no hay MSX: ni menú de arranque, ni Ajustes, ni Nextor. La máquina se maneja desde el panel **F12**, que con este perfil abre una página propia con un navegador de la tarjeta y la cinta, y los programas se cargan de ficheros `.TAP` y `.TZX` de la microSD de TF2, como una cinta de verdad.

Este capítulo cuenta cómo se usa; cómo está hecho, en el [capítulo 16 de la referencia técnica](../tecnica/16-perfil-zx.md). Las teclas y los textos están sacados del código del *companion* (`zx.c`, `osd.c`, `perfiles.c`, `tape.c`) y del core (`fpga/zx/`).

> **Estado (15/11/2026).** El Spectrum se ha probado en placa con una imagen de prueba que arranca desde la SD, y funciona. Cargado **como perfil** desde la tarjeta de TF1, que es como se usa con la Z1.4.11, **todavía no se ha probado en placa**. El programa del ARM de la Z1.4.11 es el de esa imagen más tres retoques posteriores (la confirmación de una actualización con el Spectrum como perfil al encender, la tecla **V** y el nombre del perfil en las páginas de perfiles), que tampoco se han probado en placa.

## 1. Qué lleva

| | |
|---|---|
| **Máquinas** | ZX Spectrum 48K y 128K. Se elige con la tecla **M** del panel (apartado 4) |
| **Imagen** | Por el HDMI de siempre, 720p a 60 Hz: en 4:3, 960 × 720 con cada punto del Spectrum en 3 × 3 píxeles y barras negras a los lados, o estirada a 16:9 (tecla **A**) |
| **Sonido** | Por el HDMI: el altavoz, la cinta mientras carga y el chip AY, que suena también en 48K |
| **Cinta** | Ficheros `.TAP` y `.TZX` de la tarjeta de TF2, de hasta 1 MB, con motor automático y turbo de carga ×6 (apartado 5) |
| **Teclado** | El teclado USB (apartado 7). **Hace falta**: el panel solo se abre con su tecla **F12** |
| **Mando** | Kempston, con los mandos USB (apartado 8) |
| **Lo que no hay** | Apartado 9 |

## 2. Instalarlo

Hace falta la **Z1.4.11** o posterior, red (cable o WiFi), la tarjeta de TF1 preparada para perfiles, con un hueco libre ([capítulo 03](03-tarjeta-sd.md), sección 2: tiene seis), y un **teclado USB**: el panel F12, desde el que se instala, se carga y se maneja el Spectrum, solo se abre con la tecla **F12** del teclado.

1. **Actualiza el sistema**: **F12 → U**, **I** y, cuando acabe, **R** ([capítulo 12](12-actualizar.md)). La cabecera del panel F12 tiene que decir `Z1.4.11` o una posterior (la vigente es la `Z1.5.10`).
2. **Abre la vista del servidor** de la página de perfiles: **F12 → P → S**. Busca sola y enseña la lista de perfiles de la versión, cada uno con su estado. Recién actualizado, los que ya tenías salen con *serie* en naranja (son de la versión anterior del sistema y ya no se cargan) y el del Spectrum, que en la lista se llama *Spectrum*, con *nuevo* en cian.
3. **Bájalos**: **A** baja todos los que faltan o están viejos, el ZX entre ellos, que es lo que hace falta tras cada actualización. Para bajar solo el ZX, **↑ ↓** hasta *Spectrum* e **Intro**.
4. Cuando termina, **S** o **ESC** vuelven a la vista de la tarjeta, donde el perfil ya sale en la lista.

Las teclas de la vista del servidor:

| Tecla | Qué hace |
|---|---|
| **↑ ↓** | Elegir un perfil (debajo salen su tamaño y su serie) |
| **Intro** | Baja el elegido y lo instala en la tarjeta de TF1 |
| **A** | Baja todos los que falten o estén viejos |
| **U** (o **R**) | Busca otra vez |
| **B** | Cambia de canal, *Oficial* o *Beta*, y busca en él |
| **T** | Prepara la tarjeta de TF1 si está vacía, a medias o con los directorios rotos |
| **S** o **ESC** | Vuelve a la vista de la tarjeta |

Si la página dice *Instala antes la versión nueva del sistema*, falta el paso 1. El resto de avisos (sin tarjeta, sin partición de perfiles) y el detalle de la vista están en el [capítulo 12](12-actualizar.md), apartado 9.

Si en vez de bajar sale *No queda hueco: borra un perfil*, la tarjeta no tiene ningún hueco libre (instalar un perfil, y también sustituir uno viejo, necesita uno): **S** vuelve a la vista de la tarjeta, **↑ ↓** hasta un perfil que no uses, **D** e **Intro** lo borran, y se repite desde el paso 2. (Con la Z1.4.12 o posterior, si los seis huecos los ocupan perfiles de una versión anterior del sistema, no hace falta borrar: bajar el nuevo libera el hueco del que sobra.)

En las páginas de perfiles (las dos listas, *Corre ahora*, *Al encender* y *Elegido*) este perfil se llama **Spectrum**. Su identificador es `ZX`.

## 3. Entrar en el Spectrum y volver al MSX

**Entrar.** **F12 → P**, **↑ ↓** hasta *Spectrum* e **Intro**. La página dice *Cargando… la pantalla se apaga unos segundos*, el panel se cierra solo y aparece el Spectrum, siempre en 48K (para el 128K, tecla **M**: apartado 4).

**Volver al MSX.** El MSX de siempre es el perfil **Normal**:

1. **F12** abre la página del Spectrum.
2. **I** pasa a la página de información de siempre.
3. **P** abre la página de perfiles.
4. **↑** hasta *Normal*, la primera fila, e **Intro**. La página avisa *La placa se reinicia y vuelve el Normal.*; otro **Intro** lo confirma (cualquier otra tecla lo cancela).

En el paso 4 también se puede elegir otro perfil (Música, Dual, Turbo R...) y cargarlo con un solo **Intro**.

El perfil cargado no se guarda: **al apagar y encender arranca el Normal**. La excepción es el perfil *al encender* (tecla **A** de la página de perfiles, [capítulo 04](04-menu.md), apartado 10), que vale también para este; ese arranque directo al Spectrum no se ha probado en placa. Si un perfil al encender dejara la placa sin imagen, se quita la microSD de TF1 y se enciende: arranca el Normal.

**Salida de emergencia.** El panel solo se abre con la tecla **F12** de un teclado USB: los mandos no lo abren y el botón **K2** solo reinicia el Spectrum. Si el Spectrum está puesto como perfil al encender y no hay teclado a mano, no se puede cargar una cinta ni volver al MSX desde el panel. Hay dos salidas:

- **Sin teclado**: apagar, quitar la microSD de TF1 y encender. Sin esa tarjeta arranca el Normal.
- **Con teclado**: Perfiles → *Normal*, los cuatro pasos de arriba. Vale para esa vez; para que la placa deje de arrancar en el Spectrum, en la página de perfiles **A** sobre *Normal* quita el perfil al encender (*Al encender: Normal*).

## 4. La página ZX Spectrum del panel F12

Con este perfil cargado, **F12** abre directamente la página **ZX Spectrum**. Mientras el panel está abierto la máquina está congelada y la cinta, parada; la última línea lo recuerda: *La máquina está en pausa.*

De arriba abajo:

- **Cabecera**: *ZX Spectrum* y la máquina elegida, `48K` o `128K`.
- **La carpeta** en la que se está (`/` es la raíz de la tarjeta de TF2), o el aviso si no se puede leer la tarjeta.
- **La lista**: once filas, primero las carpetas y después los ficheros `.TAP` y `.TZX`, por orden alfabético. Se ven los nombres largos; el que no cabe se corta y, si es el elegido, se desplaza solo. A la derecha, debajo de la lista, `elegido/total`.
- **Cinta**: el fichero cargado, su estado, si el turbo de carga está puesto (*turbo sí* / *turbo no*) y una barra de progreso con su porcentaje (aproximado).
- **Los botones** con las teclas, y debajo una línea para los avisos.

| Tecla | Qué hace |
|---|---|
| **↑ ↓** | Mover la selección |
| **RePág / AvPág** | Diez entradas arriba o abajo |
| **Inicio / Fin** | La primera o la última entrada |
| **Intro** | Entra en la carpeta o **carga el fichero** (apartado 5) |
| **Retroceso** | Sube a la carpeta anterior |
| **M** | Máquina: 48K o 128K. El cambio vale al reiniciar: la página avisa *R: reinicia como 128K* (o *como 48K*). Cargar una cinta ya reinicia con la máquina elegida |
| **T** | Turbo de carga, sí o no |
| **C** | Cinta *automática* o *continua* (apartado 5) |
| **A** | Imagen 4:3 o 16:9 |
| **P** | Pausa o sigue la cinta (apartado 6) |
| **R** | Reinicia el Spectrum con la máquina elegida y para la cinta. La cinta cargada se conserva: **P** la toca desde el principio |
| **I** | Pasa a la página de información de siempre, con **U** (actualizar) y **P** (perfiles). Desde ella, **Z** vuelve a esta |
| **ESC** o **F12** | Cierran el panel y la máquina sigue |

Con el panel cerrado todas las teclas son del Spectrum, menos dos: **F12**, que abre el panel, y **F11**, que hace lo mismo que **P** (pausa o sigue la cinta) sin abrirlo. El botón **K2** de la placa reinicia el Spectrum sin tocar la cinta.

En la página de información, la sección *MSX* pasa a llamarse *ZX Spectrum* y dice el perfil y la máquina; en la OLED de la placa, la línea del chip de vídeo dice `ZX SPECTRUM`. La tecla **P** cambia de una página a otra: en la de información abre los perfiles; en la del Spectrum es la pausa de la cinta. La tecla **V** de la página de información, que en el MSX cambia el V9968 a pantalla completa entre 16:9 y 4:3, **no hace nada con el Spectrum**: su imagen se cambia con **A** en la página del Spectrum.

La máquina, el turbo, el tipo de cinta y el formato de la imagen **no se guardan**: cada vez que se carga el perfil (y cada vez que se enciende, si es el perfil al encender) empieza en **48K**, con turbo, cinta automática e imagen 4:3. Quien quiera el 128K tiene que pulsar **M** cada vez: antes de cargar una cinta, o **M** y **R** para reiniciar ya en 128K.

## 5. Cargar una cinta

### Qué ficheros y dónde

- **`.TAP` y `.TZX`**, de hasta **1 MB** cada uno.
- En la tarjeta de **TF2**, la misma del MSX, en la carpeta que se quiera (hasta doce niveles). El navegador lee la **primera partición FAT16 o FAT32** de la tarjeta, o una tarjeta sin tabla de particiones; no hay tecla para cambiar de partición y FAT12 no vale.
- El navegador enseña como mucho **300 entradas por carpeta** (cuentan las carpetas y los `.TAP` y `.TZX`). Si hay más, avisa *Hay más de 300 entradas* (donde iba `elegido/total`) y **solo se ven las 300 primeras**, las primeras según están guardadas en la tarjeta, que no es el orden alfabético; las demás no se pueden elegir. Repártelas en subcarpetas.
- No salen los ficheros ocultos ni de sistema, ni los `._nombre` que deja macOS. En los nombres largos, las letras que no son ASCII (acentos, eñes) salen como `?`.

### Paso a paso

1. **F12**. Si quieres el 128K, **M** hasta que la cabecera diga `128K`.
2. Elige el fichero y pulsa **Intro**. La página dice *Leyendo la tarjeta…*, el panel se cierra y el Spectrum se reinicia con la máquina elegida.
3. La orden de carga **se teclea sola**: en 48K, a los 2,5 segundos, `LOAD ""` e Intro; en 128K, a los 3,5 segundos, Intro sobre *Tape Loader*, la opción que el menú del 128K trae elegida. No hay que tocar nada.
4. La cinta carga. Se oye por los altavoces.

### La cinta se mueve sola

Con la cinta **automática** (lo normal) la cinta solo avanza mientras el Spectrum la está leyendo: se para sola al acabar cada carga y sigue cuando el programa pide más, así que los juegos que cargan por fases no necesitan que se toque nada. El estado de la sección *Cinta* dice qué pasa:

| Estado | Qué significa |
|---|---|
| *parada* | No hay cinta en marcha |
| *esperando* | La cinta está puesta, pero el Spectrum no la está leyendo |
| *cargando* | El Spectrum la está leyendo y la cinta avanza. Con el turbo en marcha, al lado sale `x6` |
| *en pausa* | Parada a medias: **P** o **F11** la siguen |
| *fin* | Se ha servido entera |

**El turbo de carga** (tecla **T**, puesto de fábrica) hace que, solo mientras el Spectrum lee la cinta, la máquina entera y la cinta vayan seis veces más deprisa: el programa ve la cinta igual que a velocidad normal y la carga tarda mucho menos; al terminar, todo vuelve a la velocidad normal. Si una cinta no carga con el turbo, prueba sin él.

**La cinta continua** (tecla **C**) es para los cargadores que la máquina no reconozca como lectura de cinta: la cinta anda sin esperar al Spectrum, como un casete de verdad con el PLAY pulsado. Solo en este modo valen las órdenes de «parar la cinta» que llevan algunos `.TZX`: la cinta queda en pausa hasta **P** o **F11**.

Al revés, algún programa que espera una tecla leyendo el teclado sin parar puede poner en marcha la cinta automática sin querer; para eso están la pausa y la cinta continua.

## 6. Pausa, y volver a tocar la cinta

**P** en la página del Spectrum, o **F11** con el panel cerrado:

- Con la cinta **en marcha**, piden la pausa. No corta un bloque a medias: la cinta se para al acabar un bloque que lleve pausa detrás, y mientras tanto la página dice *pausando…*. Otra pulsación la cancela.
- Con la cinta **en pausa**, la siguen.
- Con la cinta **parada o en el fin**, la tocan otra vez **desde el principio**, sin reiniciar el Spectrum. Si no hay ninguna cargada, *No hay cinta cargada*.

Para cargar a mano (otra orden, un programa que pide la cinta más tarde): **R** reinicia el Spectrum y para la cinta, se cierra el panel, se escribe la orden y **F11** pone la cinta en marcha.

## 7. El teclado

Con el panel abierto, y después hasta que se sueltan todas las teclas, el teclado no llega al Spectrum: así la tecla que cierra el panel no se cuela en el programa.

| Tecla del teclado USB | En el Spectrum |
|---|---|
| Letras, números, Intro, Espacio | Las mismas |
| Mayúsculas (cualquiera de las dos) | CAPS SHIFT |
| Ctrl o Alt (cualquiera) | SYMBOL SHIFT |
| Retroceso | CAPS SHIFT + 0 (borrar) |
| Flechas ← ↓ ↑ → | CAPS SHIFT + 5 / 6 / 7 / 8 |
| Esc | CAPS SHIFT + ESPACIO (BREAK) |
| Bloq Mayús | CAPS SHIFT + 2 |
| Tab | CAPS SHIFT + SYMBOL SHIFT (modo extendido) |
| `,` `.` `;` `'` `/` `-` `=` | SYMBOL SHIFT + N, M, O, 7, V, J, L: el mismo signo en el Spectrum |

Las siete teclas de la última fila van por la posición que tienen en un teclado con distribución de EE. UU.; en uno español solo la coma y el punto coinciden con lo que pone la tecla.

En 48K el BASIC escribe una palabra entera con cada tecla, como en la máquina de verdad: `LOAD ""` es **J**, **Ctrl + P**, **Ctrl + P** e **Intro**.

## 8. El mando Kempston

Los mandos USB hacen de joystick **Kempston** (puerto 1Fh): las cuatro direcciones y el disparo, que es cualquiera de los botones B, A, Y o X. Valen los dos mandos, los dos como el mismo joystick. En los juegos hay que elegir *Kempston* en su menú de controles.

## 9. Límites conocidos

- **Sin contención de la ULA.** El procesador no se frena cuando accede a la memoria de pantalla durante el dibujo, como hace el Spectrum de verdad. Los efectos que cuentan ciclos contra el barrido (multicolor, bordes a medida) salen desplazados.
- **Solo cinta.** No carga instantáneas `.SNA` ni `.Z80`, no hay disco del +3 y no se graba en cinta (`SAVE`).
- **HDMI a 60 Hz.** El Spectrum hace 50 cuadros por segundo y la salida HDMI, 60: se repite un cuadro de cada seis, y en los movimientos suaves se nota un pequeño tirón.
- **No hay menú ni Ajustes.** Lo que se elige en la página (máquina, turbo, cinta, imagen) no se guarda: cada vez que se carga el perfil arranca en 48K, con turbo, cinta automática e imagen 4:3.
- **Sin teclado USB no hay panel.** F12 solo existe en el teclado: con solo un mando no se puede cargar una cinta ni cambiar de perfil (apartado 3, *Salida de emergencia*).
- **300 entradas por carpeta** en el navegador: de una carpeta con más solo se ven las 300 primeras (apartado 5).
- Las páginas de información, de actualización y de perfiles son las de siempre y algún texto sigue hablando del MSX.

## 10. Mensajes de la página

| Mensaje | Qué pasa |
|---|---|
| *Sin tarjeta SD* | No hay tarjeta en TF2 |
| *Tarjeta sin FAT16/FAT32* | La tarjeta no tiene una partición que el navegador sepa leer |
| *FAT12: no se puede leer* | La partición es demasiado pequeña (FAT12) |
| *(sin carpetas ni .TAP/.TZX)* | En esa carpeta no hay nada que enseñar |
| *Hay más de 300 entradas* | La carpeta no cabe entera y solo se ven las 300 primeras: repártela en subcarpetas |
| *Carpetas muy anidadas* | Más de doce niveles de carpetas |
| *Fichero de más de 1 MB* / *Fichero vacío* | El fichero no se puede cargar como cinta |
| *Error al leer la tarjeta* | La lectura ha fallado: prueba otra vez, o la tarjeta en el PC |
| *No es un TAP/TZX válido* | El fichero tiene la extensión, pero no el formato |
| *No hay cinta cargada* | **P** o **F11** sin haber cargado ninguna |
| *R: reinicia como 128K* / *como 48K* | Has cambiado de máquina con **M**: el cambio entra al reiniciar |

Más problemas de la placa, en el [capítulo 10](10-problemas.md).

## 11. Las ROM del Spectrum

El perfil lleva dentro las ROM originales del ZX Spectrum 48K y 128K. **Amstrad ha dado permiso para redistribuir las ROM del ZX Spectrum, de las que conserva el copyright.**
