/* midi_if.h — MIDI interno (emulador del Roland MT-32 en el NUCLEO 1 del Cortex-A9): mapa de memoria del nucleo 1 y bloque de
 * comunicacion nucleo 0 (companion) <-> nucleo 1. C y C++ (lo incluyen los .cpp de core1 y companion/midi.c).
 *
 * Nada de coherencia por hardware: cada lado ve el bloque de comunicacion como memoria strongly-ordered (el companion ya lo ve asi:
 * toda su memoria lo es; el nucleo 1 lo mapea asi en su MMU), asi que no hay cache ni SCU de por medio. Protocolo de ordenes:
 * el nucleo 0 escribe `arg` y `cmd`, hace dsb y por ultimo sube `cmd_seq`; el nucleo 1 contesta con `res` y, al final, `ack_seq`
 * = `cmd_seq`. Una orden por vez (el nucleo 0 espera el acuse o el plazo antes de mandar otra).
 *
 * DDR (de 0x02000000 a 0x03FFFFFF, 32 MB; el resto del mapa esta en docs/tecnica/03-mapas-memoria.md; PLAN.md J.2 reserva 0x04000000
 * y 0x06000000 para la caché del CD, por eso no se usa esa zona):
 *   0x02000000  imagen del nucleo 1: codigo, datos, .bss y pila (4 MB; core1.bin la deja el companion aqui)
 *   0x02400000  heap de operator new (8 MB)               0x02C00000  heap de _sbrk de newlib (1 MB)
 *   0x02D00000  ROM preparadas por el nucleo 0 (8 MB)      0x03F00000  bloque de comunicacion (1 MB, strongly-ordered)    */
#ifndef MIDI_IF_H
#define MIDI_IF_H

#define C1_BASE        0x02000000u     /* donde se carga core1.bin y direccion de entrada */
#define C1_IMG_MAX     0x00400000u
#define C1_HEAP        0x02400000u
#define C1_HEAP_SZ     0x00800000u
#define C1_SBRK        0x02C00000u
#define C1_SBRK_SZ     0x00100000u
#define C1_ROMS        0x02D00000u
#define C1_ROMS_SZ     0x00800000u
#define C1_COM         0x03F00000u

/* SoundFont (.sf2) del motor General MIDI (MIDI 2, 17/11/2026): hasta 48 MB en 0x08000000-0x0AFFFFFF, FUERA de la zona de arriba (32 MB no caben:
 * GeneralUser GS 2.0.3 son 30,7 MB mas el heap). Comprobado contra docs/tecnica/03-mapas-memoria.md: 0x04000000/0x06000000 (cache del CD, PLAN.md J.2) y
 * 0x0C000000 (RAM del perfil TR/Dual, 16 MB) quedan a los lados; 0x0E000000 en adelante es del PL. Nadie mas la usa. El nucleo 0 la escribe por
 * memoria strongly-ordered (como las ROM) y el nucleo 1 la mapea normal (solo lectura, cache L1), limpiando e invalidando la L1 al cargar (c1_dcache_flush). */
#define C1_SF2         0x08000000u
#define C1_SF2_SZ      0x03000000u
#define C1_GM_HEAP_SZ  C1_HEAP_SZ              /* el heap del motor GM es el mismo (8 MB), con Munt cerrado */
#define C1_GM_VOCES    32u                     /* tope de voces de TinySoundFont (c1_com.voces_max = 0 -> este) */

/* Zona con cache (normal, write-back) del nucleo 1: secciones de 1 MB 0x020..0x03E y la del .sf2 0x080..0x0AF. Todo lo demas, strongly-ordered. */
#define C1_MB_NORMAL_LO 0x020u
#define C1_MB_NORMAL_HI 0x03Eu
#define C1_MB_SF2_LO    0x080u
#define C1_MB_SF2_HI    0x0AFu

/* Plazo de reloj: tamano del bloque que renderiza el nucleo 1 (muestras a 32 kHz) y fondo del anillo de PCM que intenta mantener */
#define C1_BLK         256u            /* 8 ms. Con 64 hay desbordes (medido en placa); 128 y 256 caben */
#define C1_HIWATER     (3u * C1_BLK)   /* no renderiza un bloque nuevo si hay mas de esto (menos el bloque) en el anillo: 16-24 ms de latencia */

enum {                                 /* c1_com.state (lo escribe el nucleo 1) */
    C1_ST_APAGADO = 0,                 /* el nucleo 1 aun no ha arrancado (o no se ha lanzado) */
    C1_ST_ARRANCA = 1,                 /* arrancando (MMU, PMU) */
    C1_ST_ESPERA  = 2,                 /* vivo, sin sintetizador abierto: espera una orden */
    C1_ST_CARGA   = 3,                 /* eligiendo ROM y abriendo el sintetizador (unas decimas de segundo) */
    C1_ST_ACTIVO  = 4,                 /* sintetizador abierto: lee MIDI y renderiza */
    C1_ST_SIN_ROM = 5,                 /* hay ficheros pero ninguna pareja control + PCM que Munt reconozca y sea compatible */
    C1_ST_ERROR   = 6,                 /* Synth::open ha fallado, o sin memoria */
    C1_ST_EXC     = 7                  /* excepcion del procesador (c1_com.exc[]) */
};

enum {                                 /* c1_com.cmd */
    C1_CMD_NADA     = 0,
    C1_CMD_CARGAR   = 1,               /* (re)abrir con las ROM de la tabla (c1_com.nroms, rom[]) */
    C1_CMD_RESET    = 2,               /* reset del MIDI: todas las notas fuera y reinicio del MT-32 (SysEx 7F 00 00 00) */
    C1_CMD_VOLUMEN  = 3,               /* arg = 0..C1_VOL_MAX: el campo `level` del control del PL (la fila MIDI del mezclador, k/8) */
    C1_CMD_PARAR    = 4,               /* cerrar el sintetizador, play = 0 y quedarse en espera */
    C1_CMD_PL       = 5                /* el PL se ha recargado (perfil por PCAP): sus anillos empiezan en 0. Resincroniza y reescribe el control con ctl_hi */
};

enum {                                 /* c1_com.sonido: que motor suena (el panel F12, "Sonido") */
    C1_SND_MT32   = 0,                 /* Munt con una ROM de MT-32 */
    C1_SND_CM32L  = 1,                 /* Munt con una ROM de CM-32L */
    C1_SND_GM     = 2,                 /* TinySoundFont con el .sf2 de C1_SF2 */
    C1_SND_OPL4   = 3,                 /* la parte de ondas del OPL4 del PL (YRW801), por el anillo ARM -> OPL4; sin PCM del ARM */
    C1_SND_AUTO   = 255                /* en CARGAR: el primero disponible (MT-32, CM-32L, General MIDI, OPL4); com->sonido pasa a ser el elegido */
};
enum {                                 /* c1_com.entrada: de donde vienen los mensajes MIDI (el panel F12, "Entrada") */
    C1_IN_OFF     = 0,                 /* nada (el companion manda PARAR en vez de CARGAR) */
    C1_IN_MIDI    = 1,                 /* las interfaces MIDI del MSX (MC6850 y MSX-MIDI): entradas src 1 y 2 del anillo de bytes */
    C1_IN_PAC     = 2                  /* MIDI-PAC: las escrituras del OPLL (src 3) convertidas a MIDI (midi_pac.cpp) */
};

#define C1_VOL_MAX     8u             /* `level` del PL: 0 = mudo ... 8 = x1 (por defecto). Munt sigue con su ganancia 1,0 */
#define C1_VOL_DEF     8u
#define C1_GAIN_DEF    0u              /* `gain` del PL (x1, x2, x4, x8 = 0..3): la voz a x1 */

#define C1_NROM_MAX    24u
#define C1_DESCR_MAX   48u

typedef struct {
    unsigned int addr;                 /* direccion en la DDR (dentro de C1_ROMS) */
    unsigned int size;                 /* bytes del fichero */
} c1_rom_t;

/* Bloque de comunicacion en C1_COM. Los campos con (0) los pone a cero el nucleo 0 ANTES de lanzar el nucleo 1. */
typedef struct {
    volatile unsigned int magic;       /* 0x00 'C1M1' lo escribe el nucleo 1 al arrancar */
    volatile unsigned int state;       /* 0x04 C1_ST_* */
    volatile unsigned int proto;       /* 0x08 version del protocolo (1) */
    volatile unsigned int hb;          /* 0x0C latido: el nucleo 1 lo incrementa en cada vuelta de su bucle (el nucleo 0 ve si sigue vivo) */
    volatile unsigned int cmd_seq;     /* 0x10 (0) el nucleo 0 lo sube cuando la orden esta lista */
    volatile unsigned int cmd;         /* 0x14 (0) C1_CMD_* */
    volatile unsigned int arg;         /* 0x18 (0) */
    volatile unsigned int ack_seq;     /* 0x1C el nucleo 1 lo iguala a cmd_seq al acabar la orden */
    volatile unsigned int res;         /* 0x20 resultado de la ultima orden: 0 bien, otro valor = el estado de error */
    volatile unsigned int cpu_hz;      /* 0x24 frecuencia de la CPU (de SLCR) */
    volatile unsigned int load_x10;    /* 0x28 carga media en 1 s: tiempo de render / tiempo de audio, en 0,1 % (545 = 54,5 %) */
    volatile unsigned int peak_x10;    /* 0x2C el peor bloque de ese segundo, igual */
    volatile unsigned int blocks;      /* 0x30 bloques renderizados desde la ultima carga */
    volatile unsigned int under;       /* 0x34 subdesbordes del anillo de PCM (episodios en que el PL lo dejo vacio) */
    volatile unsigned int over;        /* 0x38 bloques que han tardado mas de lo que dura su audio */
    volatile unsigned int midi_bytes;  /* 0x3C bytes MIDI consumidos de la FIFO del PL */
    volatile unsigned int parciales;   /* 0x40 parciales activas ahora (0..32) */
    volatile unsigned int vol;         /* 0x44 volumen en curso (0..C1_VOL_MAX) */
    volatile unsigned int nroms;       /* 0x48 (0) ficheros en rom[] */
    volatile unsigned int ctl_hi;      /* 0x4C (0) mitad alta del control del PL (MIDI_BASE+0x24): tx_en, mm_en, msx_en, gain y level; la fija el nucleo 0 */
    volatile unsigned int exc[8];      /* 0x50 excepcion: n, lr, DFSR, DFAR, IFSR, IFAR */
    c1_rom_t rom[C1_NROM_MAX];         /* 0x70 (0) las ROM que dejo el nucleo 0: tabla {direccion, tamano} */
    char descr[C1_DESCR_MAX];          /* lo escribe el nucleo 1 al abrir: "MT-32 Control v1.07" (descripcion que da Munt de la ROM de control) */
    char maquina[16];                  /* y el identificador de la maquina elegida: "mt32_1_07" */
    /* --- protocolo 2 (MIDI 2): lo que sigue va detras de lo de arriba, que no se mueve --- */
    volatile unsigned int sonido;      /* (0) C1_SND_*: el motor que abre CARGAR */
    volatile unsigned int entrada;     /* (0) C1_IN_* */
    c1_rom_t sf2;                      /* (0) el .sf2 en C1_SF2 (size 0 = no hay) */
    volatile unsigned int voces_max;   /* (0) tope de voces del motor GM (0 = C1_GM_VOCES) */
    volatile unsigned int opll_escr;   /* escrituras del OPLL consumidas por el conversor MIDI-PAC (src 3) */
    volatile unsigned int pac_notas;   /* notas y golpes de ritmo que ha emitido el conversor */
    volatile unsigned int o4_aplic;    /* parejas OPL4 aplicadas por el PL (cabecera 2 [31:16]) y */
    volatile unsigned int o4_rech;     /* rechazadas por su filtro ([39:32]) */
    volatile unsigned int p99_x10;     /* percentil 99 del tiempo de render por bloque en la ventana, en 0,1 % del plazo (solo la medicion en la placa) */
    volatile unsigned int heap_usado;  /* bytes que pidio el motor abierto al heap de operator new */
    volatile unsigned int disp;        /* lo que el nucleo 1 ha encontrado: bit 0 = ROM de MT-32 valida, 1 = ROM de CM-32L, 2 = .sf2 valido (lo escribe en cada CARGAR) */
    volatile unsigned int o4_ok;       /* (0) el nucleo 0 pone 1 si el PL lleva MIDI 2 y el perfil tiene OPL4 con YRW801: el motor OPL4 se puede abrir */
} c1_com_t;

#define C1_MAGIC       0x314D3143u     /* 'C','1','M','1' */
#define C1_PROTO       2u

#endif
