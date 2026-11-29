"""ROM de prueba del banco del perfil ZX (tb_zx.sv): 16 KB en hex, un byte por linea.

Pone el borde, llena la pantalla de AAh con el atributo 47h, deja marcas en C000h (pagina 0), lee el teclado y, con las
interrupciones (IM 1, RST 38h), cuenta cuadros en C002h y cambia el borde. Tras 4 interrupciones se queda leyendo el
puerto FEh sin parar, como un cargador: el motor de la cinta tiene que arrancar.
"""
import sys

prog = bytes([
    0xF3,                    # 0000 DI
    0x31, 0x00, 0x80,        # 0001 LD SP,8000h
    0x3E, 0x02,              # 0004 LD A,02h
    0xD3, 0xFE,              # 0006 OUT (FEh),A        borde rojo
    0x21, 0x00, 0x40,        # 0008 LD HL,4000h
    0x36, 0xAA,              # 000B LD (HL),AAh
    0x23,                    # 000D INC HL
    0x7C,                    # 000E LD A,H
    0xFE, 0x58,              # 000F CP 58h
    0x20, 0xF8,              # 0011 JR NZ,000Bh
    0x36, 0x47,              # 0013 LD (HL),47h        brillo, papel negro, tinta blanca
    0x23,                    # 0015 INC HL
    0x7C,                    # 0016 LD A,H
    0xFE, 0x5B,              # 0017 CP 5Bh
    0x20, 0xF8,              # 0019 JR NZ,0013h
    0x3E, 0x01,              # 001B LD A,01h
    0x32, 0x00, 0xC0,        # 001D LD (C000h),A
    0xDB, 0xFE,              # 0020 IN A,(FEh)         A = 01h en las lineas altas: filas 1..7, sin teclas -> BFh
    0x32, 0x01, 0xC0,        # 0022 LD (C001h),A
    0xED, 0x56,              # 0025 IM 1
    0xFB,                    # 0027 EI
    0x3A, 0x02, 0xC0,        # 0028 LD A,(C002h)       espera 4 interrupciones...
    0xFE, 0x04,              # 002B CP 04h
    0x38, 0xF9,              # 002D JR C,0028h
    0x3E, 0x7F,              # 002F LD A,7Fh           ...y se pone a leer la cinta como un cargador (30 T por lectura)
    0xDB, 0xFE,              # 0031 IN A,(FEh)
    0x18, 0xFA,              # 0033 JR 002Fh
])
isr = bytes([
    0xF5,                    # 0038 PUSH AF
    0x3A, 0x02, 0xC0,        # 0039 LD A,(C002h)
    0x3C,                    # 003C INC A
    0x32, 0x02, 0xC0,        # 003D LD (C002h),A
    0xE6, 0x07,              # 0040 AND 07h
    0xD3, 0xFE,              # 0042 OUT (FEh),A
    0xF1,                    # 0044 POP AF
    0xFB,                    # 0045 EI
    0xC9,                    # 0046 RET
])
rom = bytearray(16384)
rom[0:len(prog)] = prog
rom[0x38:0x38 + len(isr)] = isr
open(sys.argv[1], 'w').write(''.join('%02x\n' % b for b in rom))
