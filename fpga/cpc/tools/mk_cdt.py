"""Hace una cinta .CDT de prueba para el banco del perfil CPC: un programa BASIC grabado como lo graba el firmware del CPC.

    mk_cdt.py salida.cdt [--texto "MSXIMUS CPC OK"] [--nombre PRUEBA] [--baudios 1000|2000] [--piloto N]

El programa es `10 PRINT "TEXTO"`. Formato de la cinta del CPC (firmware, CAS WRITE), cada bloque en una sola pieza TZX 0x11:
  piloto (bits 1: dos pulsos largos cada uno) + bit de sincronismo (un 0) + byte de sincronismo (&2C cabecera, &16 datos) + datos.
  Cabecera: 64 bytes de datos rellenados con ceros hasta 256 + CRC; datos: segmentos de 256 bytes (el ultimo relleno a 0) cada uno con su CRC.
  (La ROM lee SIEMPRE 256 bytes por segmento, tambien en la cabecera: con solo 64 se queda sin cinta a mitad del segmento y da «Read error a».)
  CRC-16 CCITT (x^16+x^12+x^5+1, inicio &FFFF), guardado complementado y con el byte alto primero.
  Un bit 0 son dos pulsos de 333 us (1000 baudios: un 1, dos de 667 us); a 2000 baudios, la mitad.
Los tiempos del TZX son T-states de 3,5 MHz (tambien en un .CDT: las emulaciones los pasan a los 4 MHz del CPC).
"""
import argparse


def crc16(datos):
    c = 0xFFFF
    for b in datos:
        c ^= b << 8
        for _ in range(8):
            c = ((c << 1) ^ 0x1021) & 0xFFFF if c & 0x8000 else (c << 1) & 0xFFFF
    return c ^ 0xFFFF                                   # se guarda complementado


def con_crc(segmento, previo=b''):
    c = crc16(previo + bytes(segmento))
    return bytes(segmento) + bytes([c >> 8, c & 0xFF])


def bloque_0x11(datos, cero, uno, piloto_n, pausa_ms):
    sync = cero                                          # el bit de sincronismo es un 0
    b = bytes([0x11])
    for v in (uno, sync, sync, cero, uno, piloto_n):    # piloto (pulso de un 1), sync1, sync2, cero, uno, numero de pulsos de piloto
        b += v.to_bytes(2, 'little')
    b += bytes([8]) + pausa_ms.to_bytes(2, 'little') + len(datos).to_bytes(3, 'little') + datos
    return b


def programa(texto):
    cuerpo = bytes([0xBF, 0x22]) + texto.encode('ascii') + bytes([0x22, 0x00])     # PRINT "texto" y fin de linea
    linea = (len(cuerpo) + 4).to_bytes(2, 'little') + (10).to_bytes(2, 'little') + cuerpo
    return linea + bytes([0, 0])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('salida')
    ap.add_argument('--texto', default='MSXIMUS CPC OK')
    ap.add_argument('--nombre', default='PRUEBA')
    ap.add_argument('--baudios', type=int, default=1000)
    ap.add_argument('--crc-sync', action='store_true', help='(prueba) el CRC cubre tambien el byte de sincronismo')
    ap.add_argument('--piloto', type=int, default=2048, help='pulsos de piloto de cada bloque (los del firmware: 4096)')
    a = ap.parse_args()
    cero = 1167 if a.baudios == 1000 else 583            # T-states de 3,5 MHz de medio bit 0 (333 / 167 us)
    uno = cero * 2
    prog = programa(a.texto)
    nom = a.nombre.encode('ascii')[:16].ljust(16, b'\0')
    cab = bytearray(64)
    cab[0:16] = nom
    cab[16] = 1                                          # numero de bloque
    cab[17] = 0xFF                                       # ultimo bloque
    cab[18] = 0                                          # tipo: BASIC
    cab[19:21] = len(prog).to_bytes(2, 'little')         # longitud de los datos de este bloque
    cab[21:23] = (0x170).to_bytes(2, 'little')           # direccion de carga: donde empieza el BASIC
    cab[23] = 0xFF                                       # primer bloque
    cab[24:26] = len(prog).to_bytes(2, 'little')         # longitud logica
    cab[26:28] = (0).to_bytes(2, 'little')               # entrada
    datos = bytearray()
    seg = prog.ljust(((len(prog) + 255) // 256) * 256, b'\0')
    for i in range(0, len(seg), 256):
        datos += con_crc(seg[i:i + 256])
    unos = bytes([0xFF] * 4)                             # cola: 32 bits a 1
    t = b'ZXTape!\x1a' + bytes([1, 13])
    t += bloque_0x11(bytes([0x2C]) + con_crc(bytes(cab).ljust(256, b'\0'), b'\x2c' if a.crc_sync else b'') + unos, cero, uno, a.piloto, 20)
    t += bloque_0x11(bytes([0x16]) + bytes(datos) + unos, cero, uno, a.piloto, 1000)
    open(a.salida, 'wb').write(t)
    print('%s: %d bytes, programa de %d bytes, %d baudios' % (a.salida, len(t), len(prog), a.baudios))


main()
