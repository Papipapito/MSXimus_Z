"""Hace un disco .DSK de prueba para el banco del perfil CPC: formato DATA estandar (40 pistas, 1 cara, 9 sectores de 512 bytes, ids C1..C9
en el orden fisico con intercalado de un CPC de verdad), con un directorio AMSDOS y programas BASIC de una linea.

    mk_dsk.py salida.dsk [--bas NOMBRE.EXT "TEXTO"]... [--caras 2] [--pistas 40] [--lineal]

Cada --bas anade un fichero `NOMBRE.EXT` con la cabecera AMSDOS de 128 bytes y el programa `10 PRINT "TEXTO"`. Sin ninguno: A.BAS con
"MSXIMUS DSK OK". El formato es el CPCEMU estandar ("MV - CPCEMU Disk-File"): cabecera de 256 bytes y, por pista, 256 de informacion de
pista y los sectores. Directorio de 64 entradas en los 4 primeros sectores (2 bloques de 1 KB), bloques de 1 KB (2 sectores).
"""
import argparse
import struct


def programa(texto):
    cuerpo = bytes([0xBF, 0x22]) + texto.encode('ascii') + bytes([0x22, 0x00])        # PRINT "texto" y fin de linea
    linea = (len(cuerpo) + 4).to_bytes(2, 'little') + (10).to_bytes(2, 'little') + cuerpo
    return linea + bytes([0, 0])


def cabecera_amsdos(nombre, ext, tipo, datos, carga, entrada):
    h = bytearray(128)
    h[0] = 0
    h[1:9] = nombre.ljust(8).encode('ascii')
    h[9:12] = ext.ljust(3).encode('ascii')
    h[18] = tipo
    h[19:21] = struct.pack('<H', len(datos) & 0xFFFF)
    h[21:23] = struct.pack('<H', carga)
    h[23] = 0xFF                                                      # primer bloque
    h[24:26] = struct.pack('<H', len(datos) & 0xFFFF)
    h[26:28] = struct.pack('<H', entrada)
    h[64:67] = len(datos).to_bytes(3, 'little')
    h[67:69] = struct.pack('<H', sum(h[0:67]) & 0xFFFF)
    return bytes(h)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('salida')
    ap.add_argument('--bas', nargs=2, action='append', metavar=('NOMBRE.EXT', 'TEXTO'))
    ap.add_argument('--caras', type=int, default=1)
    ap.add_argument('--pistas', type=int, default=40)
    ap.add_argument('--lineal', action='store_true', help='sectores en orden C1..C9 (sin intercalado)')
    a = ap.parse_args()
    ficheros = a.bas or [['A.BAS', 'MSXIMUS DSK OK']]
    SPT, SZ = 9, 512
    ntrk = a.pistas * a.caras
    log = bytearray(b'\xE5' * (ntrk * SPT * SZ))                      # los sectores en orden logico (pista, id)
    dirent = []
    bloque = 2                                                        # los bloques 0 y 1 son el directorio
    for nom, texto in ficheros:
        n, _, e = nom.upper().partition('.')
        prog = programa(texto)
        fich = cabecera_amsdos(n, e, 0, prog, 0x170, 0) + prog
        nb = (len(fich) + 1023) // 1024
        bl = list(range(bloque, bloque + nb))
        bloque += nb
        for i, b in enumerate(bl):
            trozo = fich[i * 1024:(i + 1) * 1024]
            log[b * 1024:b * 1024 + len(trozo)] = trozo
            log[b * 1024 + len(trozo):(b + 1) * 1024] = b'\x00' * (1024 - len(trozo)) if len(trozo) < 1024 else b''
        rc = (len(fich) + 127) // 128
        ent = bytearray(32)
        ent[0] = 0
        ent[1:9] = n.ljust(8).encode('ascii')
        ent[9:12] = e.ljust(3).encode('ascii')
        ent[15] = rc
        ent[16:16 + len(bl)] = bytes(bl)
        dirent.append(bytes(ent))
    d = b''.join(dirent).ljust(2048, b'\xE5')
    log[0:2048] = d
    orden = [0, 5, 1, 6, 2, 7, 3, 8, 4] if not a.lineal else list(range(SPT))    # orden fisico (indices de sector): C1 C6 C2 C7 C3 C8 C4 C9 C5
    out = bytearray()
    cab = bytearray(256)
    cab[0:34] = b'MV - CPCEMU Disk-File\r\nDisk-Info\r\n'
    cab[0x22:0x30] = b'MSXimusZ     \x00\x00'[:14]
    cab[0x30] = a.pistas
    cab[0x31] = a.caras
    cab[0x32:0x34] = struct.pack('<H', 256 + SPT * SZ)
    out += cab
    for t in range(a.pistas):
        for c in range(a.caras):
            ti = bytearray(256)
            ti[0:12] = b'Track-Info\r\n'
            ti[0x10] = t
            ti[0x11] = c
            ti[0x14] = 2
            ti[0x15] = SPT
            ti[0x16] = 0x4E
            ti[0x17] = 0xE5
            for i, idx in enumerate(orden):
                ti[0x18 + 8 * i:0x18 + 8 * i + 8] = bytes([t, c, 0xC1 + idx, 2, 0, 0]) + struct.pack('<H', SZ)
            out += ti
            ltrk = t * a.caras + c
            for idx in orden:
                o = (ltrk * SPT + idx) * SZ
                out += log[o:o + SZ]
    open(a.salida, 'wb').write(out)
    print('%s: %d bytes, %d pistas x %d caras, %d fichero(s)' % (a.salida, len(out), a.pistas, a.caras, len(ficheros)))


main()
