# 14. El perfil Amstrad CPC 6128

El perfil **Amstrad CPC** convierte la placa en un Amstrad CPC **6128** (128 KB de RAM, BASIC 1.1 y AMSDOS). Se instala y se carga como cualquier otro perfil ([capítulo 04](04-menu.md), apartado 10; el del [capítulo 13](13-perfil-zx.md) sirve de guía), pero mientras está cargado no hay MSX. La máquina se maneja desde el panel **F12**, que con este perfil abre una página propia con un navegador de la tarjeta, las dos unidades de disco **A:** y **B:** y la cinta. Los programas salen de ficheros `.DSK` y `.CDT` de la microSD de TF2.

Este capítulo cuenta cómo se usa; cómo está hecho, en el [capítulo 17 de la referencia técnica](../tecnica/17-perfil-cpc.md). Las teclas y los textos están sacados del código del *companion* (`cpc.c`, `osd.c`, `osd_info.c`, `perfiles.c`) y del core (`fpga/cpc/`).

> **Estado (25/11/2026).** Este perfil **no se ha probado en placa**: lo comprobado es la simulación (la máquina arranca, teclea, carga una cinta `.CDT` y un disco `.DSK` y escribe en él), los bancos del programa del ARM en el PC y la síntesis. Todo lo que sigue es lo que hace el código, no lo que se ha visto en una pantalla. Llegó con la beta **Z1.4.12** y va en la oficial desde la **Z1.5.0**.

## 1. Qué lleva

| | |
|---|---|
| **Máquina** | Amstrad CPC 6128 (50 Hz, CRTC tipo 1). No hay 464 ni 664, ni la ampliación de 512 KB |
| **Imagen** | Por el HDMI, 720p a 60 Hz. Por defecto **16:9** (cada punto del modo 2 en exactamente 2 píxeles); en 4:3 el texto del modo 2 sale irregular (tecla **A**). Sin borde lateral |
| **Sonido** | Por el HDMI: el chip AY, en estéreo ABC |
| **Disco** | Dos unidades, A: y B:, con imágenes `.DSK` y `.EDSK` de hasta 1 MB (apartado 5) |
| **Cinta** | Ficheros `.CDT` de hasta 1 MB, con el motor del CPC (apartado 6) |
| **Teclado** | El teclado USB (apartado 7). **Hace falta**: el panel solo se abre con su tecla **F12** |
| **Mando** | Los dos joysticks del CPC, con los mandos USB (apartado 8) |
| **Lo que no hay** | Apartado 9 |

## 2. Instalarlo y volver al MSX

Es igual que con el Spectrum ([capítulo 13](13-perfil-zx.md), apartados 2 y 3): hace falta la **Z1.4.12** o posterior, la tarjeta de TF1 preparada para perfiles y un teclado USB. En las listas de perfiles se llama **Amstrad** (su identificador es `CPC`). **F12 → P → S** baja los perfiles de la versión; después **F12 → P**, *Amstrad* e **Intro** lo cargan. Para volver al MSX, desde la página del CPC: **I** (información), **P** (perfiles), *Normal* e **Intro** (y otro **Intro** para confirmar). **Al apagar arranca el Normal**, salvo con el perfil *al encender*. La salida de emergencia sin teclado es la del Spectrum: apagar, quitar la microSD de TF1 y encender.

## 3. La página del panel F12

Con el perfil cargado, **F12** abre directamente la página **Amstrad CPC**. Con el panel abierto la máquina está congelada y la cinta, parada (*La máquina está en pausa.*). De arriba abajo:

- **Cabecera** (*Amstrad CPC 6128*) y la **carpeta** actual de la tarjeta de TF2 (`/` es la raíz).
- **La lista**: once filas, primero las carpetas y después los `.DSK` y `.CDT`, por orden alfabético; `elegido/total` a la derecha.
- **Discos y cinta**: lo que hay en **A:** y **B:** (nombre y tamaño en K; `P` si está protegido; un punto naranja si hay escrituras que aún no han vuelto a la tarjeta) y la cinta (fichero, estado y barra de progreso).
- **Los botones** y, debajo, una línea para los avisos (o *Guardando en la tarjeta…*).

| Tecla | Qué hace |
|---|---|
| **↑ ↓**, **RePág / AvPág**, **Inicio / Fin** | Mover la selección |
| **Intro** | Entra en la carpeta; con un `.DSK` lo **monta en A:**; con un `.CDT` **carga la cinta** |
| **Retroceso** | Sube a la carpeta anterior |
| **B** | Monta el `.DSK` elegido en **B:** (no reinicia ni teclea nada) |
| **E** / **X** | Sacan el disco de A: / de B: (antes devuelven a la tarjeta lo escrito) |
| **T** | Qué se teclea al montar un disco en A:: `CAT` (de fábrica), `RUN"DISC`, `\|CPM` o nada |
| **W** | Los discos que se monten a partir de ahora van **protegidos** contra escritura (`Protege`) o no (`Escribe`) |
| **A** | Imagen 16:9 o 4:3 |
| **P** | Rebobina la cinta |
| **R** | Reinicia el CPC. Los discos y la cinta se quedan |
| **I** | Página de información de siempre (con **U**, actualizar, y **P**, perfiles). Desde ella, **Z** vuelve a esta |
| **ESC** o **F12** | Cierran el panel |

Con el panel cerrado todas las teclas son del CPC, salvo **F12** (abre el panel) y **F11** (rebobina la cinta). El botón **K2** de la placa reinicia el CPC.

Lo que se elige en la página (modo de **T**, **W**, imagen) **no se guarda**: al cargar el perfil empieza con `CAT`, discos escribibles e imagen 16:9.

## 4. Qué ficheros y dónde

`.DSK` (formato CPCEMU estándar y `.EDSK`) y `.CDT`, en la tarjeta de **TF2**, en la carpeta que se quiera (hasta doce niveles). El navegador lee la primera partición FAT16 o FAT32 (FAT12 no) y enseña hasta 300 entradas por carpeta; no salen ocultos, de sistema ni los `._nombre` de macOS. Las imágenes de más de **1 MB** (menos 1 KB) y las vacías no se montan (*Imagen de más de 1 MB*, *Imagen vacía*), ni las que no empiezan por la firma de un `.DSK` (*No es un DSK válido*).

## 5. Discos

1. **F12**, elige el `.DSK` e **Intro**. La página dice *Leyendo la tarjeta…*: la imagen entera se copia a la memoria. El panel se cierra, el CPC se reinicia y, pasados 1,8 segundos, **se teclea solo** lo que diga **T**: `CAT`, `RUN"DISC` (muchos juegos arrancan con ese nombre), `|CPM` o nada (con *nada* no se reinicia: el disco se monta en caliente).
2. Para usar la segunda unidad, **B** sobre otro `.DSK`. Desde el BASIC: `|B` cambia de unidad o `RUN"B:NOMBRE`.
3. Las unidades se sacan con **E** (A:) y **X** (B:).

**Escrituras.** El CPC escribe en la imagen de la memoria. Las escrituras vuelven al fichero de la tarjeta **1,5 segundos después de la última**, al sacar el disco y no antes, y solo los bloques tocados (*in situ*: el fichero no cambia de tamaño). Mientras hay algo sin guardar, la unidad lleva un punto naranja y la página dice *Guardando en la tarjeta…*. **No apagues ni quites la tarjeta en ese tiempo.** Si se cambia la tarjeta de TF2, lo escrito **no se vuelca a la nueva** (*Tarjeta cambiada: no se guardó*). Con **W** puesto en *Protege* antes de montar, el disco no se puede escribir.

## 6. Cinta

**Intro** sobre un `.CDT` lee el fichero, reinicia el CPC y teclea `|TAPE` (con el AMSDOS puesto el CPC lee del disco por defecto), `RUN"` y, 0,9 segundos después de que salga *Press PLAY then any key*, una tecla. La cinta ya está «puesta»: **se mueve solo cuando el CPC enciende el motor del casete**, como una cinta de verdad con el PLAY pulsado. Al pulsar la tecla el CPC espera unos 2,3 segundos a que arranque el motor y empieza a leer: las cintas de verdad traen para eso un piloto largo.

El estado de la sección *Cinta* dice qué pasa: *parada*, *esperando* (puesta, sin motor), *cargando* (el motor está en marcha) y *fin*. **P** (o **F11** con el panel cerrado) la **rebobina**: vuelve a empezar sin reiniciar el CPC; hace falta si has cargado una vez y quieres volver a cargar (`RUN"`). Los `.TAP` y los `.TZX` no se listan; un `.CDT` que no tiene el formato dice *No es un CDT válido*.

## 7. El teclado

Con el panel abierto, y después hasta soltar todas las teclas, el teclado no llega al CPC. La traducción es **por la posición física** de una tecla de teclado americano:

| Tecla del PC | En el CPC |
|---|---|
| Letras, números, Espacio, Tab, Esc | Las mismas |
| Intro / Intro del teclado numérico | RETURN / ENTER |
| Retroceso / Supr | DEL / CLR |
| Insert, Alt | COPY |
| Mayúsculas / Bloq Mayús | SHIFT / CAPS LOCK |
| Ctrl | CTRL |
| Flechas | Cursores |
| F1..F9, F10 (o el teclado numérico 1..9, 0) | f1..f9, f0 |
| `-` `=` | `-` `^` |
| `[` `]` `\` y `` ` `` | `@` `[` `]` y `\` |
| `;` `'` | `;` `:` |
| `,` `.` `/` | `,` `.` `/` |

El `|` del CPC es **Mayús + `@`**, o sea Mayús + la tecla `[` del PC. **F12** es del panel y F11 rebobina la cinta. En un teclado español hay que aprender dónde caen los símbolos.

## 8. Los mandos

Los mandos USB hacen de joystick 1 y joystick 2 del CPC: las cuatro direcciones y dos disparos (A/X y B/Y). Los dos mandos comparten filas con el teclado, como en la máquina. Qué botón es cada disparo no se ha comprobado.

## 9. Límites conocidos

- **Sin probar en placa.** Ver el estado de arriba.
- Solo el **6128**: ni 464 ni 664, ni memoria de expansión, ni Multiface, ni ratón. No hay instantáneas `.SNA`.
- **HDMI a 60 Hz.** El CPC hace 50 cuadros por segundo: se repite un cuadro de cada seis.
- **Sin borde lateral**: la imagen es la zona de 40 caracteres (640 columnas); arriba y abajo sí hay borde.
- **4:3 irregular** en el modo 2 (apartado 1).
- Una cinta tiene que traer un piloto de más de 2,3 s para el arranque del motor (las de verdad lo traen).
- **Cintas a la velocidad normal (1000 baudios): sin comprobar.** En la simulación una cinta a 2000 baudios, con la ROM sin retocar, carga; una a 1000 baudios con la ROM sin retocar no cargó y no se ha encontrado por qué (apartado 11 de la referencia técnica). Con el perfil en la placa hay que probar con una `.CDT` de verdad.
- Un disco copiado a la memoria ocupa hasta 1 MB: no hay formatos mayores. **Formatear** o **grabar** un disco nuevo funciona sobre la imagen que ya existe, sin cambiar su tamaño.
- **Sin teclado USB no hay panel**: con solo un mando no se puede montar nada.
- Las páginas de actualización y de perfiles son las de siempre y algún texto sigue hablando del MSX.

## 10. Mensajes de la página

| Mensaje | Qué pasa |
|---|---|
| *Sin tarjeta SD* / *Tarjeta sin FAT16/FAT32* / *FAT12: no se puede leer* | La tarjeta de TF2 no se puede leer |
| *(sin carpetas ni .DSK/.CDT)* | No hay nada que enseñar |
| *Hay más de 300 entradas* | La carpeta no cabe entera |
| *Imagen de más de 1 MB* / *Imagen vacía* / *No es un DSK válido* | El `.DSK` no se puede montar |
| *Fichero de más de 1 MB* / *Fichero vacío* / *No es un CDT válido* | El `.CDT` no se puede cargar |
| *Error al leer la tarjeta* | La lectura ha fallado: prueba otra vez |
| *Elige un fichero .DSK* / *Un .CDT solo va en la cinta* | **B** sobre una carpeta o sobre una cinta |
| *Montado en B:* / *A: expulsado* / *B: expulsado* | Hecho |
| *Guardando en la tarjeta…* | Hay escrituras en una imagen que aún no han vuelto al fichero |
| *Tarjeta cambiada: no se guardó* / *Error al guardar el disco* | Lo escrito no ha podido volver al fichero |
| *No hay cinta cargada* | **P** sin haber cargado ninguna |

Más problemas de la placa, en el [capítulo 10](10-problemas.md).

## 11. Las ROM del CPC

El perfil lleva dentro la ROM del CPC 6128: el firmware, el BASIC 1.1 (de Locomotive Software) y el AMSDOS. **En 1999 Cliff Lawson, de Amstrad, dio permiso para redistribuir las ROM del CPC** como las del Spectrum, sin cambiar los avisos de copyright y reconociendo el permiso de Amstrad, y **advirtió de que Locomotive Software tiene parte del copyright** (conviene su permiso también). Amstrad conserva sus derechos. Es una nota de lo que dice esa carta tal como la citan otras fuentes; el texto original no está en este repositorio.
