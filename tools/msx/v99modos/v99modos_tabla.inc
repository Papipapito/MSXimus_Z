; generado por gen_tabla.py: no editar a mano
NMODOS equ 29
modos:
    db 0, 128, 0, 0
    dw 256, 212
    db 0, 0, 4, 4, 1
    dw 64, 190, 22
    db 1
    dw txa0, txb0
    db 0, 129, 0, 0
    dw 256, 212
    db 0, 1, 16, 16, 1
    dw 16, 190, 22
    db 1
    dw txa1, txb1
    db 0, 130, 0, 0
    dw 256, 212
    db 0, 2, 64, 16, 4
    dw 16, 47, 22
    db 1
    dw txa2, txb2
    db 0, 130, 0, 64
    dw 256, 212
    db 1, 2, 0, 16, 16
    dw 16, 11, 22
    db 1
    dw txa3, txb3
    db 0, 130, 0, 128
    dw 256, 212
    db 3, 2, 0, 0, 0
    dw 0, 0, 22
    db 1
    dw txa4, txb4
    db 0, 130, 0, 192
    dw 256, 212
    db 4, 2, 0, 0, 0
    dw 0, 0, 22
    db 1
    dw txa5, txb5
    db 0, 131, 0, 0
    dw 256, 212
    db 2, 3, 0, 32, 16
    dw 8, 11, 22
    db 1
    dw txa6, txb6
    db 1, 148, 0, 0
    dw 384, 240
    db 0, 0, 4, 4, 1
    dw 96, 218, 22
    db 1
    dw txa7, txb7
    db 1, 149, 0, 0
    dw 384, 240
    db 0, 1, 16, 16, 1
    dw 24, 218, 22
    db 1
    dw txa8, txb8
    db 1, 150, 0, 0
    dw 384, 240
    db 0, 2, 64, 16, 4
    dw 24, 54, 22
    db 1
    dw txa9, txb9
    db 1, 150, 0, 64
    dw 384, 240
    db 1, 2, 0, 16, 16
    dw 24, 13, 22
    db 1
    dw txa10, txb10
    db 1, 151, 0, 0
    dw 384, 240
    db 2, 3, 0, 32, 16
    dw 12, 13, 22
    db 1
    dw txa11, txb11
    db 0, 148, 0, 0
    dw 512, 212
    db 0, 0, 4, 4, 1
    dw 128, 190, 22
    db 1
    dw txa12, txb12
    db 0, 149, 0, 0
    dw 512, 212
    db 0, 1, 16, 16, 1
    dw 32, 190, 22
    db 1
    dw txa13, txb13
    db 0, 150, 0, 0
    dw 512, 212
    db 0, 2, 64, 16, 4
    dw 32, 47, 22
    db 1
    dw txa14, txb14
    db 0, 150, 0, 64
    dw 512, 212
    db 1, 2, 0, 16, 16
    dw 32, 11, 22
    db 1
    dw txa15, txb15
    db 0, 151, 0, 0
    dw 512, 212
    db 2, 3, 0, 32, 16
    dw 16, 11, 22
    db 1
    dw txa16, txb16
    db 1, 168, 0, 0
    dw 768, 240
    db 0, 0, 4, 4, 1
    dw 192, 196, 44
    db 2
    dw txa17, txb17
    db 1, 169, 0, 0
    dw 768, 240
    db 0, 1, 16, 16, 1
    dw 48, 196, 44
    db 2
    dw txa18, txb18
    db 0, 152, 1, 0
    dw 640, 400
    db 0, 0, 4, 4, 1
    dw 160, 356, 44
    db 2
    dw txa19, txb19
    db 0, 153, 1, 0
    dw 640, 400
    db 0, 1, 16, 16, 1
    dw 40, 356, 44
    db 2
    dw txa20, txb20
    db 0, 152, 65, 0
    dw 640, 480
    db 0, 0, 4, 4, 1
    dw 160, 436, 44
    db 2
    dw txa21, txb21
    db 0, 153, 65, 0
    dw 640, 480
    db 0, 1, 16, 16, 1
    dw 40, 436, 44
    db 2
    dw txa22, txb22
    db 0, 168, 0, 0
    dw 1024, 212
    db 0, 0, 4, 4, 1
    dw 256, 168, 44
    db 2
    dw txa23, txb23
    db 0, 169, 0, 0
    dw 1024, 212
    db 0, 1, 16, 16, 1
    dw 64, 168, 44
    db 2
    dw txa24, txb24
    db 0, 149, 6, 0
    dw 512, 424
    db 0, 1, 16, 16, 1
    dw 32, 402, 22
    db 1
    dw txa25, txb25
    db 0, 130, 8, 64
    dw 256, 212
    db 1, 2, 0, 16, 16
    dw 16, 11, 22
    db 1
    dw txa26, txb26
    db 0, 0, 0, 0
    dw 256, 212
    db 5, 1, 16, 0, 0
    dw 0, 0, 0
    db 1
    dw txa27, txb27
    db 0, 80, 0, 0
    dw 512, 212
    db 6, 1, 16, 0, 0
    dw 0, 0, 0
    db 1
    dw txa28, txb28
txa0: db "B1 256x212 2bpp$"
txb0: db "4 colores de paleta 60Hz$"
txa1: db "B1 256x212 4bpp$"
txb1: db "16 colores de paleta 60Hz$"
txa2: db "B1 256x212 8bpp$"
txb2: db "64 colores de paleta 60Hz$"
txa3: db "B1 256x212 8bpp$"
txb3: db "256 colores (BD8) 60Hz$"
txa4: db "B1 256x212 8bpp$"
txb4: db "19268 colores (YJK) 60Hz$"
txa5: db "B1 256x212 8bpp$"
txb5: db "19268 colores (YUV) 60Hz$"
txa6: db "B1 256x212 16bpp$"
txb6: db "32768 colores (BD16) 60Hz$"
txa7: db "B2 384x240 2bpp$"
txb7: db "4 colores de paleta 60Hz$"
txa8: db "B2 384x240 4bpp$"
txb8: db "16 colores de paleta 60Hz$"
txa9: db "B2 384x240 8bpp$"
txb9: db "64 colores de paleta 60Hz$"
txa10: db "B2 384x240 8bpp$"
txb10: db "256 colores (BD8) 60Hz$"
txa11: db "B2 384x240 16bpp$"
txb11: db "32768 colores (BD16) 60Hz$"
txa12: db "B3 512x212 2bpp$"
txb12: db "4 colores de paleta 60Hz$"
txa13: db "B3 512x212 4bpp$"
txb13: db "16 colores de paleta 60Hz$"
txa14: db "B3 512x212 8bpp$"
txb14: db "64 colores de paleta 60Hz$"
txa15: db "B3 512x212 8bpp$"
txb15: db "256 colores (BD8) 60Hz$"
txa16: db "B3 512x212 16bpp$"
txb16: db "32768 colores (BD16) 60Hz$"
txa17: db "B4 768x240 2bpp$"
txb17: db "4 colores de paleta 60Hz$"
txa18: db "B4 768x240 4bpp$"
txb18: db "16 colores de paleta 60Hz$"
txa19: db "B5 640x400 2bpp$"
txb19: db "4 colores de paleta 57Hz$"
txa20: db "B5 640x400 4bpp$"
txb20: db "16 colores de paleta 57Hz$"
txa21: db "B6 640x480 2bpp$"
txb21: db "4 colores de paleta 60Hz$"
txa22: db "B6 640x480 4bpp$"
txb22: db "16 colores de paleta 60Hz$"
txa23: db "B7 1024x212 2bpp$"
txb23: db "4 colores de paleta 60Hz$"
txa24: db "B7 1024x212 4bpp$"
txb24: db "16 colores de paleta 60Hz$"
txa25: db "B3 IL 512x424 4bpp$"
txb25: db "16 colores, entrelazado$"
txa26: db "B1 PAL 256x212 8bpp$"
txb26: db "256 colores (BD8) 50Hz$"
txa27: db "P1 256x212 2 planos$"
txb27: db "patrones, 16 colores, 60Hz$"
txa28: db "P2 512x212 1 plano$"
txb28: db "patrones, 16 colores, 60Hz$"
