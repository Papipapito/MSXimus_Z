/* midi_hw.h — el nucleo 1 frente al PL: FIFO de bytes MIDI (PL -> ARM) y anillo de PCM (ARM -> PL), segun el contrato de
 * docs/tecnica/18-midi.md apartado 2 (MIDI_BASE = 0x1FFC0000, memoria strongly-ordered para los dos nucleos: el MB 0x1FF no esta
 * entre las zonas con cache de mmu.c del companion ni de la MMU del nucleo 1). Las funciones trabajan sobre una base que el banco
 * del PC cambia (midi_hw_base) para hacer de PL. */
#ifndef MIDI_HW_H
#define MIDI_HW_H
#include <stdint.h>

#define MIDI_BASE      0x1FFC0000u
#define MIDI_H0        0x0000u        /* cabecera 0 (PL): [15:0] pcm_rd, [23:16] nivel FIFO, [31:24] underruns, [47:40] version, [63:48] 'MI' */
#define MIDI_H1        0x0008u        /* cabecera 1 (PL): [15:0] wr de bytes, [31:16] perdidos, [63:32] hora a 32 kHz */
#define MIDI_CTL       0x0020u        /* control (ARM), 64 bits */
#define MIDI_BYTES     0x1000u        /* anillo de bytes: 1024 entradas de 8 B */
#define MIDI_PCM       0x10000u       /* anillo PCM: 16384 tramas de 4 B {R, L} */
#define MIDI_NBYTES    1024u
#define MIDI_NPCM      16384u
#define MIDI_FIRMA     0x4D49u
#define MIDI_H2        0x0010u        /* cabecera 2 (PL, MIDI 2): [15:0] o4_rd, [31:16] parejas aplicadas, [39:32] rechazadas, [48] o4_ready, [63:56] 0x32 */
#define MIDI_O4_CTL    0x0028u        /* control del anillo OPL4 (ARM): [15:0] o4_wr (multiplo de 4), [63:48] firma */
#define MIDI_O4_RING   0x20000u       /* anillo OPL4: 16384 entradas de 16 bits {reg[15:8], dato[7:0]} */
#define MIDI_O4_N      16384u

/* bits del control, mitad alta (MIDI_BASE+0x24) y baja (+0x20) */
#define CTL_LO_PLAY    (1u << 31)
#define CTL_HI_LEVEL(k) ((uint32_t)(k) & 15u)          /* [35:32] */
#define CTL_HI_GAIN(g)  (((uint32_t)(g) & 3u) << 4)    /* [37:36] */
#define CTL_HI_TX_EN   (1u << 6)                       /* [38] */
#define CTL_HI_MM_EN   (1u << 8)                       /* [40] */
#define CTL_HI_MSX_EN  (1u << 9)                       /* [41] */
#define CTL_HI_OP_CAP  (1u << 10)                      /* [42] captura del OPLL al anillo de bytes (entradas src 3; 18-midi.md 14.1) */
#define CTL_HI_OP_MUTE (1u << 11)                      /* [43] el OPLL no suena en el mezclador */
#define CTL_HI_O4_EN   (1u << 12)                      /* [44] camino ARM -> OPL4 activo */
#define CTL_HI_O4_ALL  (1u << 13)                      /* [45] 1 = los 24 canales de onda; 0 = solo el 8..23 */

/* MBOX+0xCC bit 16: este PL lleva el MIDI */
#define MIDI_MBOX_ESTADO 0x1FF000CCu
#define MIDI_PL_PRESENTE_BIT (1u << 16)
#define MIDI_PL_MIDI2_BIT    (1u << 23)   /* este PL lleva MIDI 2: captura del OPLL, silencio del OPLL y camino ARM -> OPL4 */

typedef struct { uint32_t t; uint8_t reg, val; } opll_ev_t;     /* una escritura del OPLL capturada (src 3): t = contador de 32 kHz del PL */

void     midi_hw_base(volatile void *base);                    /* solo el banco del PC */
void     midi_hw_init(void);                                   /* rd de bytes = el wr que haya ahora; wr de PCM = 0 y play = 0 */
uint32_t midi_fifo_leer(uint8_t *dst, uint32_t max);           /* bytes MIDI disponibles (hasta max); resincroniza si el anillo se ha quedado atras (descarta las entradas src 3) */
/* Lector del anillo con las dos clases de entradas: src 1/2 (bytes MIDI) a dst y src 3 (OPLL) a ev, en orden de llegada hasta llenar uno de los dos. */
uint32_t ring_leer(uint8_t *dst, uint32_t maxb, opll_ev_t *ev, uint32_t maxe, uint32_t *ne);
uint32_t pl_hora(void);                                        /* cabecera 1 [63:32]: el contador de 32 kHz del PL ahora */
void     o4_init(void);                                        /* sincroniza el anillo OPL4 con el o4_rd del PL (nada pendiente) */
int      o4_escribir(uint8_t reg, uint8_t dat);                /* una pareja al anillo OPL4 (sin publicar); 0 = no hay sitio */
void     o4_publica(void);                                     /* rellena a multiplo de 4 con {00,00} y publica o4_wr */
uint32_t o4_libre(void);                                       /* entradas libres del anillo OPL4 */
uint32_t o4_estado_lo(void);                                   /* cabecera 2 [31:0]: o4_rd y aplicadas */
uint32_t o4_estado_hi(void);                                   /* cabecera 2 [63:32]: rechazadas, ready, marca */
uint32_t pcm_pendiente(void);                                  /* tramas publicadas que el PL aun no ha traido */
void     pcm_escribir(const int16_t *lr, uint32_t tramas);     /* L,R intercalados; tramas multiplo de 32; publica pcm_wr */
void     pcm_play(int play);                                   /* bit play del control */
void     ctl_hi_set(uint32_t hi);                              /* mitad alta del control (level, gain, tx_en, mm_en, msx_en) */
uint32_t pcm_underruns(void);                                  /* cabecera 0 [31:24] */
uint32_t midi_perdidos(void);                                  /* cabecera 1 [31:16] */
int      midi_firma_ok(void);                                  /* cabecera 0 [63:48] == 'MI' */
void     pcm_reinicia(void);                                   /* el PL se ha recargado: wr = 0, rd de bytes = wr actual, play = 0 */

#endif
