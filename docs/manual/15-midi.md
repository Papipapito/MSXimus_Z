# 15. MIDI interno

Desde la **Z1.4.12** el MSXimus Z lleva un **MIDI interno**: el MSX ve las interfaces MIDI de siempre y los mensajes que manda un juego o un programa los toca un sintetizador que corre dentro del procesador de la placa, sin cables ni módulos externos. La **Z1.4.13** (beta; en la oficial desde la **Z1.5.0**) añade que **elijas qué entra y qué suena** desde el panel F12.

Este capítulo cuenta cómo se usa; cómo está hecho, en el [capítulo 18 de la referencia técnica](../tecnica/18-midi.md) (apartado 15 para lo de la Z1.4.13).

> **Estado (29/11/2026).** El MIDI va en la versión oficial desde la **Z1.5.3** (en el canal beta, desde la Z1.4.12). En la placa (con la Z1.4.13 desde la SD, 18/11), el MT-32, el General MIDI y el OPL4 suenan, y al mismo volumen. El resto del programa del procesador se ha probado en el PC (bancos con las ROM de Roland, un SoundFont y los VGM de ejemplo de MSXgl); del MIDI-PAC no hay prueba en placa anotada. Si lo pruebas, cuéntalo.

## 1. Qué se elige

Pulsa **F12** y, en la página de información, **M**: se abre la página **MIDI**. Con las flechas arriba y abajo eliges la fila y con izquierda y derecha cambias el valor. Lo que elijas se **guarda** en la placa (tarda un par de segundos) y vale al encender.

**Entrada** (de dónde vienen los mensajes MIDI):

| Entrada | Qué hace |
|---|---|
| **Apagado** | El MSX no ve ninguna interfaz MIDI y el sintetizador no corre. |
| **Interfaz MIDI** (por defecto) | Lo que el programa del MSX manda a la interfaz MIDI (la del Music Module y la MSX-MIDI) llega al sintetizador. Es lo que usan los juegos y reproductores con salida MIDI. |
| **MIDI-PAC** | Convierte la música **MSX-MUSIC (el chip FM, OPLL)** a MIDI y la toca el sintetizador; el FM original se silencia. Como el cartucho MIDI-PAC, pero hecho por el procesador. Los programas que usan MIDI ya no ven la interfaz: usan el FM. |

**Sonido** (qué sintetizador toca):

| Sonido | Qué necesita | Notas |
|---|---|---|
| **MT-32** | Las ROM de un Roland MT-32 en `/MT32/` | Munt, un emulador del MT-32. Hasta 8 partes más la batería y reverb propia. |
| **CM-32L** | Las ROM de un Roland CM-32L en `/MT32/` | Igual, con los timbres del CM-32L (el de muchos juegos japoneses). |
| **General MIDI** | Un SoundFont `.sf2` en `/MIDI/` | 32 voces, sin reverb. Suena como el SoundFont que pongas. |
| **OPL4** | La YRW801 (la ROM de ondas del MoonSound) | La parte de ondas del OPL4 toca el MIDI con sus propias muestras. Solo en los perfiles con OPL4 (no en el Dual). |

Solo se ofrece lo que se puede: sin ROM de Roland no aparece MT-32 ni CM-32L, sin `.sf2` no aparece General MIDI. Si no has elegido nada, suena **el primero que haya**, por este orden: MT-32, CM-32L, General MIDI, OPL4. **MIDI-PAC y OPL4 necesitan la Z1.4.13** (el programa de la FPGA lleva «MIDI 2»); con la Z1.4.12 no se ofrecen.

La tercera fila es el **volumen** del MIDI (0 a 8); las flechas izquierda y derecha de la página de información lo cambian también sin entrar en la página MIDI.

Otras teclas de la página: **R** reinicia el MIDI (todas las notas fuera); **F** vuelve a buscar las ROM y el SoundFont en la tarjeta (úsala si los has cambiado); ESC vuelve. La página enseña lo que hace el sintetizador: carga del procesador (media y del 1 % peor), voces, y con MIDI-PAC las escrituras del FM y las notas que salen.

## 2. Dónde van los ficheros (tarjeta TF2)

Ninguno de estos ficheros viene con la placa ni con el repositorio (tienen copyright): los pones tú en la tarjeta TF2.

* **ROM de Roland**: en la carpeta **`/MT32/`** de la raíz. Cualquier nombre; sirven las ROM completas y las partidas (`_a`/`_b`, `_l`/`_h`). El programa las identifica solo.
* **SoundFont**: en la carpeta **`/MIDI/`** de la raíz. Se usa **`GM.SF2`** si existe y, si no, el primer fichero `.sf2` que haya; vale cualquiera de **hasta 48 MB** (en la versión 2: el `.sf3` comprimido no vale). Se ha probado con **GeneralUser GS 2.0.3** (31 MB). El SoundFont se copia a la memoria de la placa solo cuando hace falta (al elegir General MIDI, o al arrancar si es lo único que hay): la primera vez tarda unos segundos.
* **YRW801**: la de siempre del MoonSound (capítulo 08), no hay nada nuevo que copiar.

## 3. Juegos y programas conocidos

Estos son los que se han tenido en cuenta; son datos del autor, **sin comprobar en la placa con el MIDI nuevo**:

* **Illusion City**, **Gram Cats 2** y **Meteorite Kiss** usan MIDI. Con ROM de MT-32 o CM-32L es lo más cercano a lo que estaban pensados.
* **Xak III**: la introducción tiene soporte MIDI («con M», anota el autor; qué hace esa tecla no se ha comprobado).
* La interfaz **MSX-MIDI** la detectan los juegos en el perfil **Turbo R**; en los perfiles MSX2+ normales los programas que buscan el MC6850 del Music Module (FAC Demo, Tetris 2 SE, Synthesix) funcionan con él.

## 4. Casos conocidos y límites

* **OPL4**: el programa de la placa usa los canales de onda **8 a 23** del OPL4; los programas de MSX que usen **más de 8 voces** de MoonSound (MoonBlaster Wave, MBWave...) se pisan con el MIDI. Con la entrada Apagado, o con otro sonido, el MSX tiene los 24 canales.
* **MIDI-PAC** no es una copia del firmware del cartucho: la elección de timbres y de las «familias» para las voces de usuario del FM es una aproximación. Un timbre FM de usuario no tiene equivalente exacto en un sintetizador de muestras.
* El MIDI **solo sale**: el MSX no puede leer MIDI de ningún sitio.
* Con **MT-32/CM-32L** el procesador va muy cargado (del orden del 55-65 % del núcleo que lo corre); la página MIDI lo enseña.
* Si la tarjeta no está o no tiene nada que tocar (ni ROM, ni SoundFont, ni OPL4), el panel dice «nada que tocar» y el MSX no ve ninguna interfaz MIDI.
