"""Convierte un binario (una ROM del Spectrum, un .TAP...) en hex para $readmemh: un byte por linea.

    rom2hex.py entrada.bin salida.hex [--len]

Con --len imprime el numero de bytes (lo usa el banco para la cinta). Las ROM del Spectrum (48.rom, 128-0.rom y
128-1.rom, 16 KB cada una) van en fpga/zx/rom/, que no esta en el repositorio: son de Amstrad.
"""
import sys

d = open(sys.argv[1], 'rb').read()
open(sys.argv[2], 'w').write(''.join('%02x\n' % b for b in d))
if '--len' in sys.argv[3:]:
    print(len(d))
