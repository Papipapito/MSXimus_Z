"""Parte el boot.rom del core Amstrad_MiSTer (10 bloques de 16 KB) y lo pasa a hex para $readmemh: un byte por linea.

    rom2hex.py boot.rom directorio_salida          deja en el directorio los .rom y los .hex de cada bloque
    rom2hex.py entrada.bin salida.hex [--len]      un binario suelto a hex (con --len imprime su tamano)

Orden de boot.rom (Amstrad_MiSTer, README y Amstrad.sv, lineas 340-354): OS 6128, BASIC 1.1, AMSDOS, MF2, OS 664,
BASIC 664, AMSDOS, MF2, OS 464, BASIC 464. Este perfil usa solo los tres primeros (CPC 6128). Las ROM del CPC son de
Amstrad: no van al repositorio (fpga/cpc/rom/ esta en .gitignore).
"""
import os
import sys

BLOQUES = [('os6128', 0), ('basic11', 1), ('amsdos', 2), ('mf2', 3),
           ('os664', 4), ('basic664', 5), ('amsdos664', 6), ('mf2_664', 7),
           ('os464', 8), ('basic464', 9)]


def hexa(d):
    return ''.join('%02x\n' % b for b in d)


def main():
    a = sys.argv[1:]
    if len(a) < 2:
        print(__doc__)
        return 2
    d = open(a[0], 'rb').read()
    if os.path.isdir(a[1]) or not a[1].lower().endswith('.hex'):
        if len(d) != 163840:
            print('boot.rom debe tener 163840 bytes (10 bloques de 16 KB): tiene %d' % len(d))
            return 1
        os.makedirs(a[1], exist_ok=True)
        for nombre, n in BLOQUES:
            b = d[n * 16384:(n + 1) * 16384]
            open(os.path.join(a[1], nombre + '.rom'), 'wb').write(b)
            open(os.path.join(a[1], nombre + '.hex'), 'w').write(hexa(b))
        print('%d bloques de 16 KB en %s' % (len(BLOQUES), a[1]))
        return 0
    open(a[1], 'w').write(hexa(d))
    if '--len' in a[2:]:
        print(len(d))
    return 0


sys.exit(main())
