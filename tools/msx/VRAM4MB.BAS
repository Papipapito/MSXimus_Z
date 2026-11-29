10 ' VRAM4MB.BAS - prueba de los 16 bancos (4 MB) de VRAM del V9968
20 ' MSXimus Z1.4.18 / HRA! v0.99.11: R#28 banco de la CPU, R#29 fondo
30 ' (bits 0-3) y sprites (4-7), R#30 origen (0-3) y destino (4-7) de
40 ' los comandos. Solo con R#21=0 (modo propio) y el puerto #4 abierto.
50 CLEAR 200,&HCFFF:DEFINT A-Z:DIM C(15):A!=74565!:' &H12345, en el 2o bloque de 64 KB
60 FOR I=0 TO 13:READ D$:POKE &HD000+I,VAL("&H"+D$):NEXT
70 DATA F3,3A,20,D0,D3,99,3A,21,D0,F6,80,D3,99,FB
80 POKE &HD00E,&HC9:DEFUSR=&HD000
90 FOR B=0 TO 15:C(B)=(B*37+20) AND 255:NEXT
100 COLOR 15,4,4:SCREEN 0:WIDTH 80:KEY OFF
110 PRINT "Prueba de la VRAM de 4 MB del V9968 (bancos de 256 KB)":PRINT
120 OUT &H9C,0:R=21:V=0:GOSUB 900:' abre R#20/R#21 y sale del modo V9958
130 ' --- 1) CPU: un byte distinto en el mismo sitio de cada banco ---
140 FOR B=0 TO 15:R=28:V=B:GOSUB 900:VPOKE A!,B*16+(15-B):NEXT
150 E1=0:FOR B=0 TO 15:R=28:V=B:GOSUB 900:X=VPEEK(A!):W=B*16+(15-B)
160 IF X<>W THEN E1=E1+1:PRINT "  banco";B;": leido";X;", esperado";W
170 NEXT:R=28:V=0:GOSUB 900
180 IF E1=0 THEN PRINT "1) CPU (R#28): los 16 bancos guardan su byte ... OK" ELSE PRINT "1) CPU (R#28): FALLO en";E1;"bancos"
190 PRINT:PRINT "2) Fondo (R#29) y comandos (R#30): pinta los 16 bancos en SCREEN 8"
200 PRINT "   y los ensena uno a uno: tiene que cambiar el color y el numero."
210 PRINT "   Pulsa una tecla.";:A$=INPUT$(1)
220 SCREEN 8:COLOR 255,0,0:OPEN "GRP:" AS #1
230 FOR B=0 TO 15
240 R=28:V=B:GOSUB 900:R=30:V=B*17:GOSUB 900
250 LINE (0,0)-(255,211),C(B),BF:LINE (60,80)-(196,132),0,BF
260 PSET (78,98),0:PRINT #1,"BANCO";B
270 NEXT
280 FOR B=0 TO 15:R=29:V=B:GOSUB 900:FOR T=1 TO 900:NEXT:NEXT
290 ' --- 3) copia entre bancos: el cuarto de abajo a la derecha del banco 1 con el color del 2 ---
300 R=30:V=1*16+2:GOSUB 900:COPY (0,0)-(127,105) TO (128,106)
310 R=29:V=1:GOSUB 900:FOR T=1 TO 2500:NEXT
320 R=28:V=1:GOSUB 900:X=VPEEK(&H96C8):Y=VPEEK(&HA0A)
330 R=28:V=0:GOSUB 900:R=29:V=0:GOSUB 900:R=30:V=0:GOSUB 900
340 CLOSE #1:SCREEN 0:WIDTH 80:COLOR 15,4,4
350 PRINT "Prueba de la VRAM de 4 MB del V9968":PRINT
360 IF E1=0 THEN PRINT "1) CPU (R#28): OK" ELSE PRINT "1) CPU (R#28): FALLO en";E1;"bancos"
370 PRINT "2) Fondo y comandos: lo has visto tu (16 colores y numeros distintos)"
380 IF X=C(2) AND Y=C(1) THEN PRINT "3) Copia del banco 2 al 1 (R#30): OK" ELSE PRINT "3) Copia del banco 2 al 1 (R#30): FALLO (";X;Y;"; esperado";C(2);C(1);")"
390 R=21:V=1:GOSUB 900:OUT &H9C,&H80:' vuelve al modo V9958 y cierra R#20/R#21
400 END
900 ' escribe V en el registro R del VDP (con las interrupciones cortadas)
910 POKE &HD020,V:POKE &HD021,R:Q=USR(0):RETURN
