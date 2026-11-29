/* zx.h — perfil ZX Spectrum del companion (zx.c: marca del perfil, controles, navegador de la TF2, secuencia de carga y pagina del
 * panel F12; tape.c: la cinta TAP/TZX del Spectrum). Todo va detras de zx_activo(): con cualquier otro perfil no pasa nada. */
#ifndef ZX_H
#define ZX_H
#ifndef TAPE_HOST                                       /* el banco de tape.c (tests/host_zx_tape_test.c) define los tipos el mismo */
#include "xil_types.h"
#include "osd.h"
#endif

/* estado de la cinta del Spectrum (tape_zx_estado) */
enum { ZXC_PARADA = 0, ZXC_SONANDO, ZXC_PAUSA, ZXC_FIN };

#define ZX_N_TURBO    6U                                /* turbo de carga permitido: bits 19:17 de MBOX+0x2C (lo aplica la FPGA) */

/* lo que zx_tecla le dice a osd.c */
enum { ZX_NADA = 0, ZX_IR_INFO, ZX_CERRAR };

/* una entrada del navegador (wavegame.c: fatx_lista) */
#define ZX_NOM        160                               /* caracteres del nombre (con el 0). 22/11: 80 -> 160, los TOSEC de las cintas
                                                         * de varias caras pasan de 110 y cortados no se agrupaban (cinta_caras.c) */
#define ZX_MAX_ENT    300                               /* entradas por carpeta */
typedef struct { char nom[ZX_NOM]; u32 clus, size; u8 dir; } fatx_ent;

#ifndef TAPE_HOST
/* zx.c */
int  zx_activo(void);                                    /* MBOX+0xCC bit 4: el PL es el perfil ZX (en vivo) */
int  perfil_no_msx(void);                                /* MBOX+0xCC bit 4 o 5 (ZX o CPC): el PL no es un MSX; el companion se salta lo del MSX (config del menu, 93h, ESP, MIDI...) */
int  zx_128(void);                                       /* la maquina elegida: 1 = 128K, 0 = 48K */
void zx_init(void);
void zx_poll(void);                                      /* bucle principal */
void zx_abre(void);                                      /* osd.c: se abre la pagina (monta la tarjeta y lista la carpeta) */
void zx_pagina(osd_celda (*p)[OSD_COLS]);
int  zx_tecla(u8 usage);                                 /* ZX_* */
int  zx_cambio(void);                                    /* 1 = lo que se ve ha cambiado desde el ultimo dibujo */
void zx_f11(void);                                       /* osd.c: F11 con el panel cerrado: pausa / sigue la cinta */
int  zx_teclado_tapado(void);                             /* zx.c -> usb_host.c: 1 = el teclado USB no llega al Spectrum (panel abierto y hasta soltar las teclas) */

/* wavegame.c: el navegador de la tarjeta (sin ayuda del Z80) */
int  fatx_monta(void);                                   /* MBR o superfloppy -> monta la primera FAT16/32; 1 = bien, 0 = sin tarjeta, -1 = sin FAT valida, -2 = FAT12 */
int  fatx_lista_f(u32 dir_clus, fatx_ent *out, int max, int *total, int todo);   /* igual; con todo = 1 lista cualquier fichero (midi.c) */
int  fatx_lista(u32 dir_clus, fatx_ent *out, int max, int *total);   /* carpetas y .TAP/.TZX de una carpeta (0 = raiz); devuelve las guardadas, total las que hay */
#endif

/* tape.c: la cinta del Spectrum */
int  tape_zx_carga(u32 size, int es48k);                 /* el fichero ya esta en TAPE_BUF: 2 = TZX, 1 = TAP, 0 = no vale */
int  tape_zx_play(void);                                 /* arranca desde el principio (parada / fin) o reanuda (en pausa); la FPGA lleva el motor y el turbo */
void tape_zx_pausa(void);                                /* pide la pausa (tras un bloque con pausa); otra vez la cancela; con el anillo vacio queda EN PAUSA */
void tape_zx_para(void);                                 /* parada (bit 27 a 1: el Spectrum no se congela) */
int  tape_zx_estado(void);                               /* ZXC_* */
int  tape_zx_pendiente(void);                            /* 1 = sonando, pero ya se ha pedido la pausa */
void tape_zx_continua(int c);                            /* 1 = cinta continua (sin_motor, las paradas del TZX valen); 0 = automatica */
void tape_zx_lectura(int vivo);                         /* MBOX+0x60 bits 7:6: el Spectrum lee la cinta */
void tape_zx_progreso(u32 *num, u32 *den);
#endif
