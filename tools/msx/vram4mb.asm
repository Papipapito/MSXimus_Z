; VRAM4MB.COM - prueba de la VRAM de 4 MB del V9968 (16 bancos de 256 KB)
; MSXimus Z1.4.18 / HRA! v0.99.11. MSX-DOS o Nextor. Ensamblar: pasmo vram4mb.asm VRAM4MB.COM
;   R#28 = banco de la CPU (A21..A18), R#29 = fondo [3:0] y sprites [7:4], R#30 = origen [3:0] y destino [7:4] de los comandos.
;   Solo se pueden escribir con R#21 = 0 (modo propio, no V9958) y R#20/R#21 abiertos (bit 7 del puerto #4 = 0).
; Pruebas:
;   1) CPU: un byte distinto en la direccion 12345h de cada banco, y se releen los 16.
;   2) Fondo y comandos: cada banco se pinta en SCREEN 8 con su color y una barra de (banco+1) cuadros, y se ensenan uno
;      a uno con R#29 (lo mira el usuario).
;   3) HMMM del banco 2 al banco 1 (R#30 = 12h) y la CPU comprueba dos pixeles del banco 1.

BDOS    equ 0005h
CALSLT  equ 001Ch
EXPTBL  equ 0FCC1h
CHGMOD  equ 005Fh

        org 0100h

inicio:
        ld de,m_titulo
        call puts
        ; colores de los 16 bancos: C(b) = (b*37 + 20) and 255
        ld hl,colores
        ld a,20
        ld b,16
ini_c:  ld (hl),a
        inc hl
        add a,37
        djnz ini_c

        di
        xor a
        out (9Ch),a             ; abre R#20/R#21
        ld a,0
        ld c,21
        call wreg               ; R#21 = 0: modo propio (bancos)
        ei

; ---------------------------------------------------------------- 1) CPU
        ld b,0
p1_w:   push bc
        ld a,b
        call valor              ; A = b*16 + (15-b)
        ld e,a
        ld a,b
        ld c,28
        di
        call wreg
        call dir_escr           ; VRAM 12345h para escribir
        ld a,e
        out (98h),a
        ei
        pop bc
        inc b
        ld a,b
        cp 16
        jr nz,p1_w

        xor a
        ld (errores),a
        ld b,0
p1_r:   push bc
        ld a,b
        ld c,28
        di
        call wreg
        call dir_leer
        in a,(98h)
        ei
        ld (leido),a
        pop bc
        push bc
        ld a,b
        call valor
        ld (esperado),a
        ld hl,leido
        cp (hl)
        jr z,p1_ok
        ld hl,errores
        inc (hl)
        ld a,b
        ld (banco),a
        call msg_fallo
p1_ok:  pop bc
        inc b
        ld a,b
        cp 16
        jr nz,p1_r
        xor a
        ld c,28
        di
        call wreg
        ei
        ld a,(errores)
        or a
        ld de,m_p1ok
        jr z,p1_fin
        ld de,m_p1mal
p1_fin: call puts

; ---------------------------------------------------------------- 2) pantalla
        ld de,m_p2
        call puts
        call tecla
        ld a,8
        call modo               ; SCREEN 8
        di
        ld a,0
        ld c,21
        call wreg               ; por si la BIOS lo toco
        ei
        ld b,0
p2_p:   push bc
        ld a,b                  ; R#30 = b*17 (origen y destino = b)
        add a,a
        add a,a
        add a,a
        add a,a
        add a,b
        ld c,30
        di
        call wreg
        ei
        ld a,b
        ld hl,colores
        add a,l
        ld l,a
        ld a,0
        adc a,h
        ld h,a
        ld a,(hl)               ; color del banco
        ld hl,0                 ; x
        ld de,0                 ; y
        ld ix,256               ; ancho
        ld iy,212               ; alto
        call hmmv
        pop bc
        push bc                 ; barra blanca de (b+1) cuadros de 12x16 en y = 180
        inc b
        ld hl,8
p2_q:   push bc
        push hl
        ld de,180
        ld ix,12
        ld iy,16
        ld a,0FFh
        call hmmv
        pop hl
        ld de,15
        add hl,de
        pop bc
        djnz p2_q
        pop bc
        inc b
        ld a,b
        cp 16
        jr nz,p2_p

        ld b,0
p2_v:   push bc
        ld a,b
        ld c,29
        di
        call wreg               ; R#29: el fondo sale del banco b
        ei
        ld b,40
p2_h:   halt
        djnz p2_h
        pop bc
        inc b
        ld a,b
        cp 16
        jr nz,p2_v

; ---------------------------------------------------------------- 3) copia del banco 2 al 1
        ld a,12h
        ld c,30
        di
        call wreg
        ei
        call hmmm               ; (0,0)-(127,105) -> (128,106)
        ld a,1
        ld c,29
        di
        call wreg
        ei
        ld b,120
p3_h:   halt
        djnz p3_h
        ld a,1
        ld c,28
        di
        call wreg
        ld a,2                  ; (200,150) = 096C8h: R#14 = 2, resto 16C8h
        ld c,14
        call wreg
        ld a,0C8h
        out (99h),a
        ld a,16h
        out (99h),a
        call pausa
        in a,(98h)
        ld (leido),a
        xor a                   ; (10,10) = 00A0Ah
        ld c,14
        call wreg
        ld a,0Ah
        out (99h),a
        ld a,0Ah
        out (99h),a
        call pausa
        in a,(98h)
        ld (leido2),a
        ei

; ---------------------------------------------------------------- vuelta
        di
        xor a
        ld c,28
        call wreg
        xor a
        ld c,29
        call wreg
        xor a
        ld c,30
        call wreg
        ei
        xor a
        call modo               ; SCREEN 0 (el ancho de siempre)
        di
        ld a,1
        ld c,21
        call wreg               ; vuelve al modo V9958
        ld a,80h
        out (9Ch),a             ; cierra R#20/R#21
        ei

        ld de,m_res
        call puts
        ld a,(errores)
        or a
        ld de,m_r1ok
        jr z,r1
        ld de,m_r1mal
r1:     call puts
        ld de,m_r2
        call puts
        ld a,(colores+2)
        ld hl,leido
        cp (hl)
        jr nz,r3mal
        ld a,(colores+1)
        ld hl,leido2
        cp (hl)
        jr nz,r3mal
        ld de,m_r3ok
        call puts
        ret
r3mal:  ld de,m_r3mal
        call puts
        ld a,(leido)
        call hex
        ld de,m_y
        call puts
        ld a,(leido2)
        call hex
        ld de,m_esp
        call puts
        ld a,(colores+2)
        call hex
        ld de,m_y
        call puts
        ld a,(colores+1)
        call hex
        ld de,m_fin
        call puts
        ret

; ---------------------------------------------------------------- rutinas
; A = valor, C = registro (con las interrupciones cortadas)
wreg:   out (99h),a
        ld a,c
        or 80h
        out (99h),a
        ret

; VRAM 12345h: R#14 = 4, A13..A0 = 2345h
dir_escr:
        ld a,4
        ld c,14
        call wreg
        ld a,45h
        out (99h),a
        ld a,23h or 40h
        out (99h),a
        ret
dir_leer:
        ld a,4
        ld c,14
        call wreg
        ld a,45h
        out (99h),a
        ld a,23h
        out (99h),a
        call pausa
        ret

; ~30 us a 3,58 MHz: deja que la lectura adelantada del VDP traiga el byte (la VRAM del Z esta en la DDR)
pausa:  push bc
        ld b,8
pau1:   ex (sp),hl
        ex (sp),hl
        djnz pau1
        pop bc
        ret

; A = b -> b*16 + (15-b)
valor:  ld c,a
        add a,a
        add a,a
        add a,a
        add a,a
        ld b,a
        ld a,15
        sub c
        add a,b
        ret

; espera a que acabe el comando (S#2 bit 0)
espera: di
        ld a,2
        ld c,15
        call wreg
        in a,(99h)
        ld b,a
        xor a
        ld c,15
        call wreg
        ei
        bit 0,b
        jr nz,espera
        ret

; HMMV: A = color, HL = x, DE = y, IX = ancho, IY = alto (destino = banco de R#30)
hmmv:   push af
        call espera
        di
        ld a,36
        ld c,17
        call wreg               ; R#17 = 36 con autoincremento
        ld a,l
        out (9Bh),a
        ld a,h
        out (9Bh),a
        ld a,e
        out (9Bh),a
        ld a,d
        out (9Bh),a
        push ix
        pop hl
        ld a,l
        out (9Bh),a
        ld a,h
        out (9Bh),a
        push iy
        pop hl
        ld a,l
        out (9Bh),a
        ld a,h
        out (9Bh),a
        pop af
        out (9Bh),a             ; R#44 color
        xor a
        out (9Bh),a             ; R#45
        ld a,0C0h
        out (9Bh),a             ; R#46 HMMV
        ei
        jp espera

; HMMM (0,0)-(127,105) -> (128,106)
hmmm:   call espera
        di
        ld a,32
        ld c,17
        call wreg
        ld hl,t_hmmm
        ld b,15
        ld c,9Bh
        otir
        ei
        jp espera
t_hmmm: db 0,0, 0,0, 128,0, 106,0, 128,0, 106,0, 0, 0, 0D0h

; SCREEN A por la BIOS
modo:   ld iy,(EXPTBL-1)
        ld ix,CHGMOD
        call CALSLT
        ei
        ret

tecla:  ld c,08h
        jp BDOS

puts:   ld c,09h
        jp BDOS

hex:    push af
        rrca
        rrca
        rrca
        rrca
        call nib
        pop af
nib:    and 0Fh
        add a,'0'
        cp '9'+1
        jr c,nib2
        add a,7
nib2:   ld e,a
        ld c,02h
        jp BDOS

msg_fallo:
        ld de,m_banco
        call puts
        ld a,(banco)
        call hex
        ld de,m_leido
        call puts
        ld a,(leido)
        call hex
        ld de,m_esp
        call puts
        ld a,(esperado)
        call hex
        ld de,m_crlf
        jp puts

m_titulo: db "Prueba de la VRAM de 4 MB del V9968 (16 bancos de 256 KB)",13,10,13,10,"$"
m_p1ok:   db "1) CPU (R#28): los 16 bancos guardan su byte ... OK",13,10,"$"
m_p1mal:  db "1) CPU (R#28): FALLO",13,10,"$"
m_p2:     db 13,10,"2) Se pintan los 16 bancos en SCREEN 8 y se ensenan uno a uno",13,10
          db "   (R#29): cada uno con su color y una barra de 1 a 16 cuadros.",13,10
          db "   Pulsa una tecla.",13,10,"$"
m_res:    db "Prueba de la VRAM de 4 MB del V9968",13,10,13,10,"$"
m_r1ok:   db "1) CPU (R#28): OK",13,10,"$"
m_r1mal:  db "1) CPU (R#28): FALLO",13,10,"$"
m_r2:     db "2) Fondo y comandos: lo has visto tu (16 colores, barras de 1 a 16)",13,10,"$"
m_r3ok:   db "3) Copia del banco 2 al 1 (R#30): OK",13,10,"$"
m_r3mal:  db "3) Copia del banco 2 al 1 (R#30): FALLO, leido $"
m_banco:  db "   banco $"
m_leido:  db "h: leido $"
m_esp:    db "h, esperado $"
m_y:      db "h y $"
m_fin:    db "h",13,10,"$"
m_crlf:   db "h",13,10,"$"

errores:  db 0
banco:    db 0
leido:    db 0
leido2:   db 0
esperado: db 0
colores:  ds 16
