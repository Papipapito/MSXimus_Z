; V99MODOS.COM - recorre todos los modos del V9990 (GFX9000 / MSXimus Z) y ensena en cada uno una pantalla de prueba:
;   el nombre del modo, la resolucion y los colores escritos en la propia imagen (con el comando CMMC del V9990), una
;   rejilla con todos los colores que el modo puede ensenar (paleta, BD8, 16 bpp, o bandas de YJK / YUV) y un marco
;   de un punto pegado a los cuatro bordes: si se ve entero, la resolucion sale entera.
;   P1 y P2 (patrones) se ensenan con barras y un damero (en P1, el damero es el plano B visto a traves del A).
;   La misma descripcion sale en la pantalla de MSX-DOS.
; Teclas: cualquiera = siguiente modo, cursor izquierda = el anterior, ESC = salir.
; MSXimus Z1.5.1 (28/11/2026). MSX-DOS o Nextor.
; Ensamblar: tools/msx/v99modos/build.sh (pasmo; ROM=1 da V99MODOS.ROM, que pasa los modos solo, para openMSX).

BDOS    equ 0005h
RDSLT   equ 000Ch
CALSLT  equ 001Ch
CHGET   equ 009Fh
EXPTBL  equ 0FCC1h

P_VRAM  equ 60h
P_PAL   equ 61h
P_CMD   equ 62h
P_RDAT  equ 63h
P_RSEL  equ 64h
P_STAT  equ 65h
P_SYS   equ 67h

    IF ROM
        org 4000h
        db "AB"
        dw inicio
        dw 0, 0, 0, 0, 0, 0
VARS    equ 0C000h
    ELSE
        org 0100h
VARS    equ fin
    ENDIF

; variables (en RAM)
DXv     equ VARS            ; DX, DY, NX, NY seguidos (los saca un OTIR)
DYv     equ VARS+2
NXv     equ VARS+4
NYv     equ VARS+6
FCv     equ VARS+8          ; FC y BC seguidos
BCv     equ VARS+10
fontp   equ VARS+12         ; donde esta la fuente de 8x8 (la de la BIOS)
nmodo   equ VARS+14         ; modo en curso
blanco  equ VARS+16         ; color "blanco" del modo (ya replicado)
cnt1    equ VARS+18
cnt2    equ VARS+20
gx      equ VARS+22
gy      equ VARS+24
kcol    equ VARS+26         ; numero de celda
yjkb    equ VARS+28         ; banda de YJK y lineas que le quedan
slotv   equ VARS+30         ; slot de la BIOS
fuente  equ VARS+32         ; 2048 bytes: la fuente copiada de la BIOS (solo en el .COM)

inicio:
    IF ROM
        di
        ld sp,0F380h
        ld hl,(0004h)               ; CGTABL: la BIOS esta en la pagina 0
        ld (fontp),hl
    ELSE
        ld de,m_titulo
        call puts
        call leefuente
    ENDIF
        call hayv9990
        jp nz,sin9990
        ld hl,PRIMERO               ; --equ PRIMERO=n: empieza en la pantalla n (con SOLO=1 la ROM solo pinta esa,
        ld (nmodo),hl               ; para las trazas de tb_v9990_chain)

bucle:
        call pintamodo
    IF ROM
      IF SOLO
        jr $
      ENDIF
        call espera
        ld a,(nmodo)
        inc a
        cp NMODOS
        jr nz,b_sig
        jr $
b_sig:  ld (nmodo),a
        jr bucle
    ELSE
        call tecla
        cp 27
        jr z,salir
        cp 29                       ; cursor izquierda
        jr nz,b_adel
        ld a,(nmodo)
        or a
        jr z,bucle
        dec a
        ld (nmodo),a
        jr bucle
b_adel: ld a,(nmodo)
        inc a
        cp NMODOS
        jr z,salir
        ld (nmodo),a
        jr bucle

salir:  call apaga
        ld de,m_fin
        call puts
        ret

sin9990:
        ld de,m_no9990
        call puts
        ret
    ENDIF

    IF ROM
sin9990:
        jr $
; ~2 s a 3,58 MHz
espera: ld c,4
esp1:   ld hl,0
esp2:   dec hl
        ld a,h
        or l
        jr nz,esp2
        dec c
        jr nz,esp1
        ret
    ENDIF

; ------------------------------------------------------------------ el modo nmodo
pintamodo:
        ld a,(nmodo)
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl                   ; x8
        ld d,h
        ld e,l
        add hl,hl                   ; x16
        add hl,de                   ; x24
        ld de,modos
        add hl,de
        push hl
        pop ix
    IF ROM
    ELSE
        call dosinfo
    ENDIF
        ; pantalla apagada mientras se pinta, interrupciones del V9990 fuera, scroll a 0
        xor a
        ld c,8
        call setr
        xor a
        ld c,9
        call setr
        ld a,(ix+0)
        out (P_SYS),a               ; MCS
        ld a,(ix+1)
        ld c,6
        call setr
        ld a,(ix+2)
        ld c,7
        call setr
        xor a
        ld c,13
        call setr                   ; PLTAIH = 0 para cargar la paleta
        ld b,12                     ; R#15..R#26 = 0: fondo, scroll A y B, SGBA...
        ld c,15
pm_z:   push bc
        xor a
        call setr
        pop bc
        inc c
        djnz pm_z
        call paleta
        ld a,(ix+3)
        ld c,13
        call setr                   ; PLTM / YAE del modo
        call colblanco
        ld a,(ix+8)
        cp 5
        jp nc,patrones
        cp 3
        jr nc,pm_yjk
        ; fondo negro en toda la imagen
        ld hl,0
        ld (DXv),hl
        ld (DYv),hl
        ld (FCv),hl
        ld l,(ix+4)
        ld h,(ix+5)
        ld (NXv),hl
        ld l,(ix+6)
        ld h,(ix+7)
        ld (NYv),hl
        call lmmv
        call rejilla
        jr pm_txt
pm_yjk: call yjk
pm_txt: ; franja del texto: negro, y las dos lineas
        ld hl,0
        ld (DXv),hl
        ld (DYv),hl
        ld (FCv),hl
        ld l,(ix+4)
        ld h,(ix+5)
        ld (NXv),hl
        ld l,(ix+17)
        ld h,(ix+18)
        ld (NYv),hl
        call lmmv
        ld a,(ix+19)
        ld b,a                      ; y = 2 * escala
        add a,a
        ld l,a
        ld h,0
        ld (DYv),hl
        ld a,b
        add a,a
        add a,a                     ; x = 4 * escala
        ld l,a
        ld (DXv),hl
        ld l,(ix+20)
        ld h,(ix+21)
        call texto
        ld a,(ix+19)
        ld b,a
        add a,a
        add a,a
        add a,b
        add a,a
        add a,a                     ; y = 12 * escala (2 + 10)
        ld l,a
        ld h,0
        ld (DYv),hl
        ld a,(ix+19)
        add a,a
        add a,a
        ld l,a
        ld h,0
        ld (DXv),hl
        ld l,(ix+22)
        ld h,(ix+23)
        call texto
        call marco
        call waitce
        ld a,0C2h                   ; DISP, sin cursores (SPD), 512 KB
        ld c,8
        jp setr

; ------------------------------------------------------------------ rejilla de colores
rejilla:
        ld hl,0
        ld (kcol),hl
        ld l,(ix+17)
        ld h,(ix+18)
        ld (gy),hl
        ld l,(ix+13)
        ld h,(ix+14)
        ld (NXv),hl
        ld l,(ix+15)
        ld h,(ix+16)
        ld (NYv),hl
        ld a,(ix+12)
        ld (cnt2),a                 ; filas
rj_f:   ld hl,0
        ld (gx),hl
        ld a,(ix+11)
        ld (cnt1),a                 ; columnas
rj_c:   ld hl,(gx)
        ld (DXv),hl
        ld hl,(gy)
        ld (DYv),hl
        call colcelda
        ld (FCv),hl
        call lmmv
        ld hl,(kcol)
        inc hl
        ld (kcol),hl
        ld hl,(gx)
        ld e,(ix+13)
        ld d,(ix+14)
        add hl,de
        ld (gx),hl
        ld a,(cnt1)
        dec a
        ld (cnt1),a
        jr nz,rj_c
        ld hl,(gy)
        ld e,(ix+15)
        ld d,(ix+16)
        add hl,de
        ld (gy),hl
        ld a,(cnt2)
        dec a
        ld (cnt2),a
        jr nz,rj_f
        ret

; color de la celda kcol, ya replicado para el FC
colcelda:
        ld a,(ix+8)
        or a
        jr z,cc_pal
        dec a
        jr z,cc_bd8
        ; 16 bpp: R = columna, G = 2 x fila, B = 31 - columna ; palabra = YS G5 R5 B5
        ld a,(cnt1)                 ; cnt1 = columnas que quedan
        ld b,a
        ld a,32
        sub b                       ; R = columna (0..31)
        ld c,a                      ; c = R
        ld a,(cnt2)
        ld b,a
        ld a,16
        sub b                       ; fila 0..15
        add a,a                     ; G = 2 x fila
        ld h,a                      ; h = G
        ld a,31
        sub c
        ld e,a                      ; e = B
        ; HL = G<<10 | R<<5 | B
        ld a,h
        add a,a
        add a,a
        ld h,a                      ; G<<2 en el byte alto (= G<<10)
        ld a,c
        rrca
        rrca
        rrca                        ; R<<5: bits 0-2 de R arriba del byte bajo, bits 3-4 al alto
        ld b,a
        and 0E0h
        or e
        ld l,a
        ld a,b
        and 03h
        or h
        ld h,a
        ret
cc_bd8: ld hl,(kcol)
        ld h,l
        ret
cc_pal: ld hl,(kcol)
        jp replica

; "blanco" del modo: la ultima entrada de la paleta, FFh en BD8, F8h (Y = 31) en YJK / YUV, 7FFFh en 16 bpp
colblanco:
        ld a,(ix+8)
        or a
        jr nz,cb1
        ld a,(ix+10)
        dec a
        ld l,a
        ld h,0
        call replica
        jr cb_f
cb1:    ld hl,0FFFFh
        dec a
        jr z,cb_f
        ld hl,07FFFh
        dec a
        jr z,cb_f
        ld hl,0F8F8h
cb_f:   ld (blanco),hl
        ret

; HL = color (indice en L) -> replicado segun los bpp del modo (FC/BC del V9990)
replica:
        ld a,(ix+9)
        cp 3
        ret z                       ; 16 bpp: tal cual
        cp 2
        ld a,l
        jr z,rp_f                   ; 8 bpp: el byte dos veces
        ld a,(ix+9)
        or a
        ld a,l
        jr nz,rp_4
        and 3                       ; 2 bpp: c c c c
        ld b,a
        add a,a
        add a,a
        or b
        ld b,a
        add a,a
        add a,a
        add a,a
        add a,a
        or b
        jr rp_f
rp_4:   and 15                      ; 4 bpp: c c
        ld b,a
        add a,a
        add a,a
        add a,a
        add a,a
        or b
rp_f:   ld l,a
        ld h,a
        ret

; ------------------------------------------------------------------ marco de un punto en los cuatro bordes
marco:
        ld hl,(blanco)
        ld (FCv),hl
        ld hl,0
        ld (DXv),hl
        ld (DYv),hl
        ld l,(ix+4)
        ld h,(ix+5)
        ld (NXv),hl
        ld hl,1
        ld (NYv),hl
        call lmmv                   ; arriba
        ld l,(ix+6)
        ld h,(ix+7)
        dec hl
        ld (DYv),hl
        call lmmv                   ; abajo
        ld hl,0
        ld (DYv),hl
        ld hl,1
        ld (NXv),hl
        ld l,(ix+6)
        ld h,(ix+7)
        ld (NYv),hl
        call lmmv                   ; izquierda
        ld l,(ix+4)
        ld h,(ix+5)
        dec hl
        ld (DXv),hl
        jp lmmv                     ; derecha

; ------------------------------------------------------------------ YJK / YUV: Y crece hacia la derecha, 8 bandas de J/K (U/V)
yjk:
        xor a
        ld c,0
        call setr
        xor a
        ld c,1
        call setr
        xor a
        ld c,2
        call setr                   ; direccion de escritura 0
        ld hl,0
        ld (yjkb),hl                ; banda 0
        ld a,27
        ld (yjkb+1),a               ; lineas por banda
        ld l,(ix+6)
        ld h,(ix+7)
        ld (cnt1),hl                ; lineas
yj_l:   ld a,(yjkb)
        add a,a
        ld e,a
        ld d,0
        ld hl,jktab
        add hl,de
        ld d,(hl)                   ; J
        inc hl
        ld e,(hl)                   ; K
        ld b,64                     ; 64 grupos de 4 puntos (256)
        ld c,0                      ; Y * 8
yj_g:   ld a,e
        and 7
        or c
        out (P_VRAM),a
        ld a,e
        rrca
        rrca
        rrca
        and 7
        or c
        out (P_VRAM),a
        ld a,d
        and 7
        or c
        out (P_VRAM),a
        ld a,d
        rrca
        rrca
        rrca
        and 7
        or c
        out (P_VRAM),a
        ld a,b
        and 1
        jr z,yj_n                   ; Y + 1 tras cada 2 grupos: 0..31
        ld a,c
        add a,8                     ; Y + 1 cada 8 puntos
        ld c,a
yj_n:   djnz yj_g
        ld a,(yjkb+1)
        dec a
        jr nz,yj_s
        ld a,(yjkb)
        inc a
        and 7
        ld (yjkb),a
        ld a,27
yj_s:   ld (yjkb+1),a
        ld hl,(cnt1)
        dec hl
        ld (cnt1),hl
        ld a,h
        or l
        jr nz,yj_l
        ret
; (J, K) de 6 bits con signo por banda
jktab:  db 0,0, 15,0, 49,0, 0,15, 0,49, 15,15, 49,49, 10,54

; ------------------------------------------------------------------ P1 / P2
patrones:
        ; patrones: 0 = transparente, 1..15 = color liso, 16 = damero 4x4 en el color 15
        ld a,(ix+8)
        cp 5
        ld hl,0
        ld de,128                   ; P1: 128 bytes por linea de patrones
        jr z,pt_p
        ld de,256                   ; P2: 256
pt_p:   ld b,8
pt_r:   push bc
        push hl
        push de
        call dirvram                ; HL = direccion (A18..16 = 0)
        ld a,8
        sub b                       ; fila 0..7
        ld c,a
        ld b,16
        xor a
pt_n:   push af
        ld e,a
        add a,a
        add a,a
        add a,a
        add a,a
        or e
        out (P_VRAM),a
        out (P_VRAM),a
        out (P_VRAM),a
        out (P_VRAM),a
        pop af
        inc a
        djnz pt_n
        ld a,c                      ; damero
        cp 4
        ld a,0FFh
        ld e,0
        jr c,pt_d
        ld a,0
        ld e,0FFh
pt_d:   out (P_VRAM),a
        out (P_VRAM),a
        ld a,e
        out (P_VRAM),a
        out (P_VRAM),a
        pop de
        pop hl
        add hl,de
        pop bc
        djnz pt_r
        ld a,(ix+8)
        cp 5
        jr nz,pt_p2
        ; P1: el plano B (patrones en 40000h) solo tiene el damero, de numero 1
        ld b,8
        ld hl,4
pt_b:   push bc
        push hl
        ld a,4
        call dirvram4               ; 40000h + HL
        ld a,8
        sub b
        cp 4
        ld a,0FFh
        ld e,0
        jr c,pt_b2
        ld a,0
        ld e,0FFh
pt_b2:  out (P_VRAM),a
        out (P_VRAM),a
        ld a,e
        out (P_VRAM),a
        out (P_VRAM),a
        pop hl
        ld de,128
        add hl,de
        pop bc
        djnz pt_b
        ; nombres A (7C000h): filas pares de baldosas = barras (2 baldosas por color), impares = 0 (transparente)
        ld hl,0C000h
        ld a,7
        call dirvram4
        ld c,64
pt_na:  ld b,64
        ld a,c
        and 1
        ld e,a                      ; e = 1 en las filas "impares" (c cuenta hacia abajo)
pt_na2: ld a,e
        or a
        ld a,0
        jr nz,pt_na3
        ld a,b
        dec a
        rrca
        and 0Fh
        inc a                       ; 1..16 -> 1..15 y el 16 (damero) tambien vale
        cp 16
        jr c,pt_na3
        ld a,15
pt_na3: out (P_VRAM),a
        xor a
        out (P_VRAM),a
        djnz pt_na2
        dec c
        jr nz,pt_na
        ; nombres B (7E000h): todo el damero (patron 1 del plano B)
        ld hl,0E000h
        ld a,7
        call dirvram4
        ld bc,64*64
pt_nb:  ld a,1
        out (P_VRAM),a
        xor a
        out (P_VRAM),a
        dec bc
        ld a,b
        or c
        jr nz,pt_nb
        jr pt_on
pt_p2:  ; P2: nombres en 7C000h, 64 filas de 128: filas pares = barras, impares = damero (16)
        ld hl,0C000h
        ld a,7
        call dirvram4
        ld c,64
pt_n2:  ld b,128
        ld a,c
        and 1
        ld e,a
pt_n3:  ld a,e
        or a
        ld a,16
        jr nz,pt_n4
        ld a,b
        dec a
        rrca
        rrca
        and 0Fh
pt_n4:  out (P_VRAM),a
        xor a
        out (P_VRAM),a
        djnz pt_n3
        dec c
        jr nz,pt_n2
pt_on:  ld a,0C2h
        ld c,8
        jp setr

; direccion de escritura de la VRAM: HL (A15..0), A18..16 = 0 / A
dirvram:
        xor a
dirvram4:
        push af
        ld a,l
        ld c,0
        call setr
        ld a,h
        ld c,1
        call setr
        pop af
        ld c,2
        call setr
        ret

; ------------------------------------------------------------------ paleta (64 entradas; P1 usa todas con la de 16)
;   4 colores: negro, rojo, azul, blanco ; 16: la tabla de tonos (0 negro, 15 blanco) ;
;   64: 16 tonos x 4 brillos (k / 4 = tono, k and 3 = brillo), con 0 negro y 63 blanco
paleta:
        xor a
        ld c,14
        call setr                   ; puntero de paleta a 0
        ld a,(ix+10)
        or a
        jr nz,pa1
        ld a,16                     ; sin paleta propia (BD8, 16 bpp, YJK) o P1/P2: la de 16
pa1:    ld (cnt1),a
        ld c,0                      ; entrada 0..63
pa_e:   ld a,(cnt1)
        ld e,a
        ld a,c
pa_m:   cp e
        jr c,pa_k
        sub e
        jr pa_m
pa_k:   ld d,a                      ; d = k (entrada modulo colores)
        ld a,e
        cp 4
        jr z,pa_4
        cp 64
        jr z,pa_64
        ld a,d                      ; 16: tonos[k]
        ld b,4                      ; brillo 4/4
        jr pa_t
pa_4:   ld hl,pal4
        ld a,d
        add a,a
        add a,d
        ld e,a
        ld d,0
        add hl,de
        ld b,4
        jr pa_o
pa_64:  ld a,d
        or a
        jr z,pa_neg
        cp 63
        jr z,pa_bla
        and 3
        inc a
        ld b,a                      ; brillo 1..4
        ld a,d
        rrca
        rrca
        and 0Fh                     ; tono
pa_t:   ld e,a
        add a,a
        add a,e
        ld e,a
        ld d,0
        ld hl,tonos
        add hl,de
pa_o:   push bc
        ld a,(hl)
        call brillo
        out (P_PAL),a
        inc hl
        ld a,(hl)
        call brillo
        out (P_PAL),a
        inc hl
        ld a,(hl)
        call brillo
        out (P_PAL),a
        pop bc
        jr pa_sig
pa_neg: xor a
        out (P_PAL),a
        out (P_PAL),a
        out (P_PAL),a
        jr pa_sig
pa_bla: ld a,31
        out (P_PAL),a
        out (P_PAL),a
        out (P_PAL),a
pa_sig: inc c
        ld a,c
        cp 64
        jr nz,pa_e
        ret
; A = A * B / 4 (B = brillo 1..4)
brillo: push bc
        ld c,a
        xor a
br_l:   add a,c
        djnz br_l
        srl a
        srl a
        pop bc
        ret
; 16 tonos (R, G, B de 5 bits)
tonos:  db 0,0,0, 31,0,0, 31,16,0, 31,31,0, 16,31,0, 0,31,0, 0,31,16, 0,31,31
        db 0,16,31, 0,0,31, 16,0,31, 31,0,31, 31,0,16, 16,16,16, 24,24,24, 31,31,31
pal4:   db 0,0,0, 31,0,0, 0,8,31, 31,31,31

; ------------------------------------------------------------------ texto con CMMC (vale en 2, 4, 8 y 16 bpp)
; HL = cadena terminada en "$"; DXv / DYv = esquina; escala (ix+19)
texto:
        ld a,(hl)
        cp "$"
        ret z
        push hl
        call letra
        ld a,(ix+19)
        add a,a
        add a,a
        add a,a                     ; 8 x escala
        ld e,a
        ld d,0
        ld hl,(DXv)
        add hl,de
        ld (DXv),hl
        pop hl
        inc hl
        jr texto

letra:  ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        ld de,(fontp)
        add hl,de                   ; HL = la letra en la fuente
        push hl
        ld hl,(blanco)
        ld (FCv),hl
        ld hl,0
        ld (BCv),hl
        ld a,(ix+19)
        ld l,8
        dec a
        jr z,le1
        ld l,16
le1:    ld (NXv),hl
        ld (NYv),hl
        call waitce
        ld a,36
        out (P_RSEL),a
        ld hl,DXv
        ld bc,8*256+P_RDAT
        otir                        ; R#36..R#43
        xor a
        out (P_RDAT),a              ; ARG
        ld a,0Ch
        out (P_RDAT),a              ; LOP = S
        ld a,0FFh
        out (P_RDAT),a
        out (P_RDAT),a              ; WM
        ld hl,FCv
        ld b,4
        otir                        ; FC, BC
        ld a,52
        out (P_RSEL),a
        ld a,50h                    ; CMMC
        out (P_RDAT),a
        pop hl
        ld b,8
le_f:   ld a,(hl)
        inc hl
        push bc
        ld c,a
        ld a,(ix+19)
        dec a
        jr nz,le2
        ld a,c
        call manda
        jr le_s
le2:    ld a,c                      ; escala 2: cada punto doble, cada fila dos veces
        rrca
        rrca
        rrca
        rrca
        and 0Fh
        call dobla
        ld b,a
        ld a,c
        and 0Fh
        call dobla
        ld c,a
        ld a,b
        call manda
        ld a,c
        call manda
        ld a,b
        call manda
        ld a,c
        call manda
le_s:   pop bc
        djnz le_f
        ret
; nibble -> byte con cada bit doble
dobla:  push hl
        ld e,a
        ld d,0
        ld hl,tdobla
        add hl,de
        ld a,(hl)
        pop hl
        ret
tdobla: db 00h,03h,0Ch,0Fh,30h,33h,3Ch,3Fh,0C0h,0C3h,0CCh,0CFh,0F0h,0F3h,0FCh,0FFh
manda:  push af
ma_w:   in a,(P_STAT)
        rla                         ; TR (bit 7)
        jr nc,ma_w
        pop af
        out (P_CMD),a
        ret

; ------------------------------------------------------------------ LMMV: rectangulo DXv/DYv/NXv/NYv del color FCv
lmmv:   call waitce
        ld a,36
        out (P_RSEL),a
        ld hl,DXv
        ld bc,8*256+P_RDAT
        otir
        xor a
        out (P_RDAT),a              ; ARG
        ld a,0Ch
        out (P_RDAT),a              ; LOP = S
        ld a,0FFh
        out (P_RDAT),a
        out (P_RDAT),a              ; WM
        ld a,(FCv)
        out (P_RDAT),a
        ld a,(FCv+1)
        out (P_RDAT),a
        ld a,52
        out (P_RSEL),a
        ld a,20h                    ; LMMV
        out (P_RDAT),a
        ret

waitce: in a,(P_STAT)
        and 1
        jr nz,waitce
        ret

; R#C = A
setr:   push af
        ld a,c
        out (P_RSEL),a
        pop af
        out (P_RDAT),a
        ret

; Z si hay V9990: R#15 (fondo) se escribe y se lee
hayv9990:
        ld a,15
        out (P_RSEL),a
        ld a,2Ah
        out (P_RDAT),a
        ld a,15
        out (P_RSEL),a
        in a,(P_RDAT)
        and 3Fh
        cp 2Ah
        ret

    IF ROM
    ELSE
; apaga el V9990 al salir (desde Z1.5.3 la HDMI vuelve sola al V9968: DISP a 0 + este texto en 98h + V9990 quieto)
apaga:  call waitce
        xor a
        ld c,8
        call setr
        xor a
        ld c,7
        call setr
        xor a
        ld c,6
        call setr
        xor a
        out (P_SYS),a
        ret

; tecla por MSX-DOS (07h, sin eco). Con CHGET de la BIOS las pulsaciones se perdian: las salidas por BDOS (09h, 02h) miran
; el teclado por si hay ^C / ^S y se quedan la tecla en el bufer del DOS (visto en openMSX con Nextor 2.1)
tecla:  ld c,07h
        call BDOS
        ret

; la fuente de la BIOS (2 KB desde CGTABL) a la RAM, por RDSLT
leefuente:
        ld a,(EXPTBL)
        ld (slotv),a
        ld hl,0004h
        call RDSLT                  ; (RDSLT cambia AF, BC y DE)
        ld (fontp),a
        ld a,(slotv)
        ld hl,0005h
        call RDSLT
        ld h,a
        ld a,(fontp)
        ld l,a                      ; HL = CGTABL
        ld de,fuente
        ld (fontp),de
        ld bc,2048
lf_l:   push bc
        push de
        ld a,(slotv)
        call RDSLT
        pop de
        ld (de),a
        inc de
        inc hl
        pop bc
        dec bc
        ld a,b
        or c
        jr nz,lf_l
        ei
        ret

; la descripcion del modo en la pantalla de MSX-DOS
dosinfo:
        push ix
        ld a,(nmodo)
        inc a
        call dec2
        ld de,m_barra
        call puts
        ld a,NMODOS
        call dec2
        ld de,m_esp
        call puts
        pop ix
        push ix
        ld e,(ix+20)
        ld d,(ix+21)
        call puts
        ld de,m_sep
        call puts                   ; salto de linea
        pop ix
        push ix
        ld e,(ix+22)
        ld d,(ix+23)
        call puts
        ld de,m_crlf
        call puts
        pop ix
        ret
; A (0..99) en decimal, dos cifras
dec2:   ld b,"0"-1
d2_l:   inc b
        sub 10
        jr nc,d2_l
        add a,"0"+10
        push af
        ld e,b
        ld c,2
        call BDOS
        pop af
        ld e,a
        ld c,2
        jp BDOS
puts:   ld c,9
        jp BDOS

m_titulo: db "V99MODOS 1.0 (MSXimus Z)",13,10
        db "Los modos del V9990 uno a",13,10
        db "uno: nombre, resolucion y",13,10
        db "colores en la imagen, una",13,10
        db "rejilla con los colores y",13,10
        db "un marco de 1 punto en los",13,10
        db "4 bordes.",13,10
        db "Tecla: siguiente",13,10
        db "Cursor izquierda: anterior",13,10
        db "ESC: salir",13,10,13,10,"$"
m_fin:  db 13,10,"Fin. La HDMI vuelve sola al",13,10
        db "V9968 (desde Z1.5.3; antes:",13,10
        db "pulsa Pausa).",13,10,"$"
m_no9990: db "No hay V9990 (60h-6Fh)",13,10,"$"
m_barra: db "/$"
m_esp:  db " $"
m_sep:  db 13,10,"$"
m_crlf: db 13,10,"$"
    ENDIF

        include "v99modos_tabla.inc"
fin:
