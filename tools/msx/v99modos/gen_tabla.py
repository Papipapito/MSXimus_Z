"""Genera v99modos_tabla.inc: la lista de pantallas de V99MODOS (un registro de 24 bytes por modo y sus dos lineas de texto).

Registro (desplazamientos, los usa v99modos.asm por IX):
  0 MCS (P#7)   1 R#6   2 R#7   3 R#13 (PLTM / YAE)
  4 ancho (w)   6 alto (w)
  8 tipo: 0 paleta, 1 BD8, 2 RGB 16 bpp, 3 YJK, 4 YUV, 5 P1, 6 P2
  9 bpp: 0 = 2, 1 = 4, 2 = 8, 3 = 16 (replica de FC/BC)
 10 colores de paleta (4 / 16 / 64; 0 si no hay paleta)
 11 columnas de la rejilla   12 filas
 13 ancho de celda (w)  15 alto de celda (w)  17 y de la rejilla (w)
 19 escala del texto (1 o 2)
 20 texto 1 (w)  22 texto 2 (w)
Uso: python gen_tabla.py  (deja v99modos_tabla.inc al lado)."""
import os

# R#6 = DSPM<<6 | DCKM<<4 | XIMM<<2 | CLRM ; XIMM: 0 = 256, 1 = 512, 2 = 1024 puntos de imagen
BPP = {2: 0, 4: 1, 8: 2, 16: 3}
# (nombre, MCS, DCKM, XIMM, R#7, ancho, alto, nota de reloj / barrido)
BASE = {
    'B1': (0, 0, 0, 0x00, 256, 212, '60Hz'),
    'B2': (1, 1, 1, 0x00, 384, 240, '60Hz'),
    'B3': (0, 1, 1, 0x00, 512, 212, '60Hz'),
    'B4': (1, 2, 2, 0x00, 768, 240, '60Hz'),
    'B5': (0, 1, 2, 0x01, 640, 400, '57Hz'),   # DCKM = 1 como en openMSX (el MSXimus no lo mira con HSCN)
    'B6': (0, 1, 2, 0x41, 640, 480, '60Hz'),
    'B7': (0, 2, 2, 0x00, 1024, 212, '60Hz'),
}
# (modo, bpp, tipo, extra) ; tipo: 'pal', 'bd8', 'rgb', 'yjk', 'yuv'
# Solo lo que tiene el chip (manual de Yamaha, 8.2, tablas de VRAM): B4 y B7 a 2 y 4 bpp, B5 y B6 a 2 y 4; 8 y 16 bpp en B1-B3.
# (Hasta el 29/11/2026 salian tambien B4 a 8/BD8/16 bpp y B7 a 8 bpp, que el V9990 no tiene: B4 a 16 bpp ni cabe en las ranuras.)
LISTA = [('B1', 2, 'pal'), ('B1', 4, 'pal'), ('B1', 8, 'pal'), ('B1', 8, 'bd8'), ('B1', 8, 'yjk'), ('B1', 8, 'yuv'), ('B1', 16, 'rgb'),
         ('B2', 2, 'pal'), ('B2', 4, 'pal'), ('B2', 8, 'pal'), ('B2', 8, 'bd8'), ('B2', 16, 'rgb'),
         ('B3', 2, 'pal'), ('B3', 4, 'pal'), ('B3', 8, 'pal'), ('B3', 8, 'bd8'), ('B3', 16, 'rgb'),
         ('B4', 2, 'pal'), ('B4', 4, 'pal'),
         ('B5', 2, 'pal'), ('B5', 4, 'pal'),
         ('B6', 2, 'pal'), ('B6', 4, 'pal'),
         ('B7', 2, 'pal'), ('B7', 4, 'pal'),
         ('B3IL', 4, 'pal'), ('B1PAL', 8, 'bd8')]
TIPO = {'pal': 0, 'bd8': 1, 'rgb': 2, 'yjk': 3, 'yuv': 4}
COLORES = {'pal': lambda b: '%d colores de paleta' % min(1 << b, 64), 'bd8': lambda b: '256 colores (BD8)',
           'rgb': lambda b: '32768 colores (BD16)', 'yjk': lambda b: '19268 colores (YJK)', 'yuv': lambda b: '19268 colores (YUV)'}

recs, textos = [], []


def rec(mcs, r6, r7, r13, w, h, tipo, bpp, npal, cols, rows, cw, ch, gy0, esc, t1, t2):
    n = len(recs)
    assert len(t1) <= 22 and len(t2) <= 28 and t1.isascii() and t2.isascii(), (t1, t2)
    recs.append('    db %d, %d, %d, %d\n    dw %d, %d\n    db %d, %d, %d, %d, %d\n    dw %d, %d, %d\n    db %d\n    dw txa%d, txb%d'
                % (mcs, r6, r7, r13, w, h, tipo, bpp, npal, cols, rows, cw, ch, gy0, esc, n, n))
    textos.append('txa%d: db "%s$"\ntxb%d: db "%s$"' % (n, t1, n, t2))


for modo, bpp, tipo in LISTA:
    il = modo == 'B3IL'
    pal = modo == 'B1PAL'
    base = 'B3' if il else 'B1' if pal else modo
    mcs, dckm, ximm, r7, w, h, hz = BASE[base]
    if il:
        r7 |= 0x06          # IL + EO: 424 lineas tejidas
        h = 424
    if pal:
        r7 |= 0x08          # PAL: 50 Hz
        hz = '50Hz'
    if bpp == 16 and w > 256:
        ximm = max(ximm, 1 if w <= 512 else 2)
    r6 = 0x80 | dckm << 4 | ximm << 2 | BPP[bpp]
    r13 = {'pal': 0x00, 'bd8': 0x40, 'yjk': 0x80, 'yuv': 0xC0, 'rgb': 0x00}[tipo]
    esc = 1 if w <= 512 else 2
    gy0 = 22 * esc
    npal = min(1 << bpp, 64) if tipo == 'pal' else 0
    if tipo == 'pal':
        cols = min(npal, 16)
        rows = npal // cols
    elif tipo == 'bd8':
        cols, rows = 16, 16
    elif tipo == 'rgb':
        cols, rows = 32, 16
    else:
        cols, rows = 0, 0
    cw = w // cols if cols else 0
    ch = (h - gy0) // rows if rows else 0
    nombre = 'B3 IL' if il else 'B1 PAL' if pal else modo
    t1 = '%s %dx%d %dbpp' % (nombre, w, h, bpp)
    t2 = '%s %s' % (COLORES[tipo](bpp), hz) if not il else '16 colores, entrelazado'
    if len(t2) > 28:
        t2 = COLORES[tipo](bpp)
    rec(mcs, r6, r7, r13, w, h, TIPO[tipo], BPP[bpp], npal, cols, rows, cw, ch, gy0, esc, t1, t2)

# P1 y P2 (patrones): sin texto en pantalla (va a la de MSX-DOS)
rec(0, 0x00, 0x00, 0x00, 256, 212, 5, 1, 16, 0, 0, 0, 0, 0, 1, 'P1 256x212 2 planos', 'patrones, 16 colores, 60Hz')
rec(0, 0x50, 0x00, 0x00, 512, 212, 6, 1, 16, 0, 0, 0, 0, 0, 1, 'P2 512x212 1 plano', 'patrones, 16 colores, 60Hz')

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'v99modos_tabla.inc')
with open(out, 'w', newline='\n') as f:
    f.write('; generado por gen_tabla.py: no editar a mano\nNMODOS equ %d\nmodos:\n' % len(recs))
    f.write('\n'.join(recs) + '\n')
    f.write('\n'.join(textos) + '\n')
print('%d modos -> %s' % (len(recs), out))
