"""Pasa el volcado de la RAM de cuadro del banco (frameN.txt: 240 lineas de 640 puntos, 2 digitos hex por punto = indice de color
del Gate Array r*9 + g*3 + b con niveles 0/1/2) a un PNG de 640 x 480 (cada linea dos veces) con la paleta del CPC.

    frame2png.py frame.txt frame.png
"""
import sys
from PIL import Image

# paleta GA de color_mix.sv (Amstrad_MiSTer), indexada por r*9 + g*3 + b
PAL = {
    (0, 0, 0): 0x000201, (0, 0, 1): 0x00026B, (0, 0, 2): 0x0C02F4,
    (1, 0, 0): 0x6C0201, (1, 0, 1): 0x690268, (1, 0, 2): 0x6C02F2,
    (2, 0, 0): 0xF30506, (2, 0, 1): 0xF00268, (2, 0, 2): 0xF302F4,
    (0, 1, 0): 0x027801, (0, 1, 1): 0x007868, (0, 1, 2): 0x0C7BF4,
    (1, 1, 0): 0x6E7B01, (1, 1, 1): 0x6E7D6B, (1, 1, 2): 0x6E7BF6,
    (2, 1, 0): 0xF37D0D, (2, 1, 1): 0xF37D6B, (2, 1, 2): 0xFA80F9,
    (0, 2, 0): 0x02F001, (0, 2, 1): 0x00F36B, (0, 2, 2): 0x0FF3F2,
    (1, 2, 0): 0x71F504, (1, 2, 1): 0x71F36B, (1, 2, 2): 0x71F3F4,
    (2, 2, 0): 0xF3F30D, (2, 2, 1): 0xF3F36D, (2, 2, 2): 0xFFF3F9,
}
TAB = [PAL[(i // 9, (i // 3) % 3, i % 3)] for i in range(27)]

lineas = [l.strip() for l in open(sys.argv[1]) if l.strip()]
img = Image.new('RGB', (640, len(lineas)))
px = img.load()
for y, l in enumerate(lineas):
    for x in range(min(640, len(l) // 2)):
        v = int(l[2 * x:2 * x + 2], 16)
        c = TAB[v] if v < 27 else 0
        px[x, y] = ((c >> 16) & 255, (c >> 8) & 255, c & 255)
img.resize((640, len(lineas) * 2), Image.NEAREST).save(sys.argv[2])
print('%s: 640 x %d' % (sys.argv[2], len(lineas)))
