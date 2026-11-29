"""Pasa el volcado de la RAM de cuadro del banco (frame.txt: 240 lineas de 320 digitos hex {brillo,G,R,B}) a un PNG x2.

    frame2png.py frame.txt frame.png
"""
import sys
from PIL import Image

lineas = [l.strip() for l in open(sys.argv[1]) if l.strip()]
img = Image.new('RGB', (320, len(lineas)))
px = img.load()
for y, l in enumerate(lineas):
    for x, ch in enumerate(l[:320]):
        v = int(ch, 16) if ch in '0123456789abcdefABCDEF' else 0
        n = 255 if v & 8 else 215
        px[x, y] = (n if v & 2 else 0, n if v & 4 else 0, n if v & 1 else 0)
img.resize((640, len(lineas) * 2), Image.NEAREST).save(sys.argv[2])
print('frame.png: 320 x %d' % len(lineas))
