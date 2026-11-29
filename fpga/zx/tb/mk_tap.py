"""Hace una cinta .TAP de prueba para el banco del perfil ZX: un programa BASIC con arranque automatico.

    mk_tap.py salida.tap ["TEXTO"]

El programa es `10 PRINT "TEXTO"` (por defecto MSXIMUS Z OK) con LINE 10: tras LOAD "" imprime el texto arriba.
"""
import sys


def bloque(flag, datos):
    b = bytes([flag]) + datos
    x = 0
    for v in b:
        x ^= v
    b += bytes([x])
    return len(b).to_bytes(2, 'little') + b


texto = sys.argv[2] if len(sys.argv) > 2 else 'MSXIMUS Z OK'
cuerpo = bytes([0xF5, 0x22]) + texto.encode('ascii') + bytes([0x22, 0x0D])          # PRINT "texto" + fin de linea
prog = (10).to_bytes(2, 'big') + len(cuerpo).to_bytes(2, 'little') + cuerpo
cab = bytes([0]) + b'prueba    ' + len(prog).to_bytes(2, 'little') + (10).to_bytes(2, 'little') + len(prog).to_bytes(2, 'little')
open(sys.argv[1], 'wb').write(bloque(0x00, cab) + bloque(0xFF, prog))
print('%s: %d bytes de programa' % (sys.argv[1], len(prog)))
