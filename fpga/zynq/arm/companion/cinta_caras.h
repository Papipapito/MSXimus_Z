/* cinta_caras.h — multicarga de las cintas del MSX (cinta_caras.c, 22/11/2026): las caras del mismo juego en ficheros aparte y la pagina
 * de la cinta del panel F12 (osd.c). */
#ifndef CINTA_CARAS_H
#define CINTA_CARAS_H
#include "xil_types.h"
#include "osd.h"

void tape_caras_busca(u32 part, u32 dir, u32 file);      /* tape_start: las caras del mismo juego en la carpeta */
int  tape_caras_sig(void);                               /* tape.c, al acabar la cara: pone la siguiente; 0 = no hay otra */

int  cinta_caras_hay(void);                              /* hay una cinta del MSX puesta: la tecla C de la pagina de informacion */
int  cinta_caras_varias(void);                           /* y tiene varias caras: F12 abre directamente la pagina de la cinta */
void cinta_caras_abre(void);
int  cinta_caras_tecla(u8 u);                            /* ZX_NADA, ZX_IR_INFO o ZX_CERRAR (zx.h) */
int  cinta_caras_cambio(void);
void cinta_caras_pagina(osd_pag p);
#endif
