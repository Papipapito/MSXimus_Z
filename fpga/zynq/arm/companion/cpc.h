/* cpc.h — perfil AMSTRAD CPC 6128 del companion (cpc.c: marca del perfil, controles, navegador de la tarjeta, discos .DSK en la DDR con su vuelta a la
 * tarjeta, cinta .CDT por tape.c y secuencias de teclado, y la pagina del panel F12). Todo va detras de cpc_activo(): con cualquier otro perfil no pasa
 * nada. Comparte con zx.c los tipos del navegador (fatx_ent) y la cinta (tape_zx_*). */
#ifndef CPC_H
#define CPC_H
#include "xil_types.h"
#include "osd.h"
#include "zx.h"

/* lo que cpc_tecla le dice a osd.c (los mismos valores que zx_tecla: ZX_NADA, ZX_IR_INFO, ZX_CERRAR) */

int  cpc_activo(void);                                   /* MBOX+0xCC bit 5: el PL es el perfil CPC (en vivo) */
void cpc_init(void);                                     /* main: antes de soltar MSX_RUN */
void cpc_poll(void);                                     /* bucle principal: controles de la FPGA, secuencias de teclado, discos (vuelta a la tarjeta) */
void cpc_abre(void);                                     /* osd.c: se abre la pagina (monta la tarjeta y lista la carpeta) */
void cpc_pagina(osd_celda (*p)[OSD_COLS]);
int  cpc_tecla(u8 usage);                                /* ZX_NADA / ZX_IR_INFO / ZX_CERRAR */
int  cpc_cambio(void);                                   /* 1 = lo que se ve ha cambiado desde el ultimo dibujo */
void cpc_f11(void);                                      /* osd.c: F11 con el panel cerrado: rebobina la cinta */
int  cpc_teclado_tapado(void);                           /* cpc.c -> usb_host.c: 1 = el teclado USB no llega a la maquina (panel abierto y hasta soltar las teclas) */
int  cpc_discos_sucios(void);                            /* 1 = hay escrituras en una imagen que aun no han vuelto a la tarjeta */

#ifndef TAPE_HOST
/* wavegame.c: el navegador de la tarjeta (modo 1 = .DSK y .CDT) y la vuelta de las escrituras de un disco */
int  fatx_lista_x(u32 dir_clus, fatx_ent *out, int max, int *total, int modo);
int  fatx_escribe(u32 first, u32 size, u32 pos, const u8 *src, u32 n);
#endif
#endif
