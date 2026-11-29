/* midi.h — MIDI interno (16/11/2026, rama feature/midi): el companion (nucleo 0) busca las ROM del Roland MT-32 / CM-32L en la TF2, carpeta /MT32/,
 * las deja en la DDR y arranca el nucleo 1, donde corre Munt (fpga/zynq/arm/core1/, midi_if.h). El PL le pasa los bytes MIDI y recoge su audio
 * (docs/tecnica/18-midi.md). Sin ROM no pasa nada: el control del PL queda a 0 y el MSX no ve ninguna interfaz MIDI. */
#ifndef MIDI_H
#define MIDI_H
#ifndef MIDI_HOST
#include "xil_types.h"
#endif

enum {
    MIDI_NO = 0,                  /* este PL no lleva MIDI (o es el ZX), o aun no se ha mirado: no se dibuja nada */
    MIDI_SIN_TARJETA,             /* sin TF2 (o sin FAT): no se dibuja nada, la linea de la tarjeta ya lo dice */
    MIDI_SIN_ROM,                 /* hay tarjeta pero no hay carpeta /MT32/ con una pareja control + PCM que Munt acepte */
    MIDI_CARGANDO,                /* el nucleo 1 arranca / abre el sintetizador */
    MIDI_ACTIVO,                  /* suena */
    MIDI_ERROR,                   /* el nucleo 1 no arranca, se ha colgado, o Munt no ha podido abrir las ROM */
    MIDI_APAGADO                  /* la entrada elegida en el panel F12 es "Apagado": el MSX no ve ninguna interfaz MIDI y no hay nucleo 1 (MIDI 2) */
};

typedef struct {
    u8  estado;                   /* MIDI_* */
    char corto[20];               /* "MT-32 v1.07", "CM-32L v1.02" (vacio si no hay) */
    u32 carga_x10;                /* carga media del nucleo 1 en 0,1 % (545 = 54,5 %) */
    u32 pico_x10;                 /* el peor bloque del ultimo segundo, igual */
    u32 parciales;                /* parciales activas (de 32) */
    u32 under, over, perdidos;    /* subdesbordes del anillo de PCM, bloques fuera de plazo, bytes MIDI que perdio el PL */
    u32 bytes;                    /* bytes MIDI consumidos */
    u8  vol;                      /* 0..8 */
    /* MIDI 2 (17/11/2026) */
    u8  entrada;                  /* C1_IN_* elegida (midi_if.h) */
    u8  sonido;                   /* C1_SND_* elegido (255 = el primero disponible); con el motor activo, el que suena de verdad */
    u8  disp;                     /* sonidos que se pueden elegir: bit 0 MT-32, 1 CM-32L, 2 General MIDI, 3 OPL4 */
    u8  pac_ok;                   /* el PL lleva MIDI 2 (captura del OPLL, OPL4 por el ARM): se ofrece MIDI-PAC */
    u8  sf2, roms;                /* hay un .sf2 en /MIDI/ ; hay ficheros de ROM en /MT32/ */
    u32 opll, pac_notas;          /* escrituras del OPLL consumidas y notas emitidas por el conversor MIDI-PAC */
    u32 o4_aplic, o4_rech;        /* parejas OPL4 aplicadas por el PL y rechazadas por su filtro */
    u32 p99_x10;                  /* percentil 99 del tiempo de render por bloque, en 0,1 % del plazo */
    /* con estado = MIDI_ERROR, por que (18/11/2026, para diagnosticar en la placa sin JTAG) */
    u8  err;                      /* 1 no arranca, 2 no da senales, 3 el motor no abre (sin memoria / Synth::open), 4 excepcion */
    u8  exc_n;                    /* excepcion: 1 undef, 3 prefetch abort, 4 data abort... */
    u32 exc_lr, exc_far;          /* lr y DFAR (o IFAR si es prefetch) */
} midi_info_t;

void midi_init(void);             /* main(): ANTES de soltar el MSX. Busca las ROM, escribe el control del PL, lanza el nucleo 1 */
void midi_poll(void);             /* bucle principal: vigila el nucleo 1 y manda las ordenes pendientes */
int  midi_estado(void);           /* MIDI_* */
void midi_info(midi_info_t *i);
void midi_tecla(void);            /* panel F12, tecla M: con el sintetizador activo, reset MIDI; si no, vuelve a buscar las ROM */
void midi_volumen(int vol);       /* 0..8 (8 = x1): la fila MIDI del mezclador */
void midi_vol_cambia(int delta);  /* panel F12: sube / baja un paso, lo manda al nucleo 1 y lo deja guardado en la QSPI (qspi_cfg.c, 2 s despues) */
void midi_pl_resembra(void);      /* pl_resembra() (main.c): se ha cargado otro PL por PCAP; sus anillos empiezan en 0 */
int  midi_pl_presente(void);      /* MBOX+0xCC bit 16: el PL lleva el MIDI */
int  midi_pl_midi2(void);         /* MBOX+0xCC bit 23: el PL lleva MIDI 2 (captura del OPLL, silencio del OPLL, camino ARM -> OPL4) */
/* panel F12, pagina MIDI (midi_pag.c): lo elegido se guarda en la QSPI (qspi_cfg.c) y el nucleo 1 reabre el motor */
int  midi_entrada(void);          /* C1_IN_* */
int  midi_sonido(void);           /* C1_SND_*; C1_SND_AUTO (255) = el primero disponible */
u32  midi_disp(void);             /* sonidos que se ofrecen: bit 0 MT-32, 1 CM-32L, 2 General MIDI, 3 OPL4 (lo que no hay no se ofrece) */
void midi_pon_entrada(int e);     /* C1_IN_OFF / C1_IN_MIDI / C1_IN_PAC (MIDI-PAC solo con un PL con MIDI 2) */
void midi_pon_sonido(int s);      /* C1_SND_*; lo que no esta disponible se rechaza */
void midi_busca(void);            /* otra busqueda de las ROM de /MT32/ y del .sf2 de /MIDI/ */
#endif
