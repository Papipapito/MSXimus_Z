/* midi_hw.cpp — contrato PL <-> ARM del MIDI interno (docs/tecnica/18-midi.md, apartado 2). Compila igual para el nucleo 1 y para el
 * banco del PC (midi_hw_base apunta a un bufer que hace de PL). */
#include "midi_hw.h"

#if defined(__arm__)
#define DSB() __asm__ volatile("dsb" ::: "memory")
#else
#define DSB() __sync_synchronize()
#endif

static volatile uint8_t *g_base = (volatile uint8_t *)(uintptr_t)MIDI_BASE;
static uint32_t g_rd;          /* bytes MIDI leidos (16 bits utiles) */
static uint32_t g_wr;          /* tramas PCM publicadas (16 bits utiles) */
static uint32_t g_play;
static uint32_t g_hi;

static inline volatile uint32_t *w32(uint32_t off) { return (volatile uint32_t *)(g_base + off); }

void midi_hw_base(volatile void *base) { g_base = (volatile uint8_t *)base; }

static void ctl_escribe(void)
{
    *w32(MIDI_CTL + 4) = g_hi;                               /* primero la mitad alta y despues la baja, que lleva pcm_wr */
    DSB();
    *w32(MIDI_CTL) = (g_wr & 0xFFFFu) | (g_play ? CTL_LO_PLAY : 0u);
    DSB();
}

void midi_hw_init(void)
{
    g_rd = *w32(MIDI_H1) & 0xFFFFu;                          /* los bytes anteriores al sintetizador se tiran */
    g_wr = 0; g_play = 0;
    ctl_escribe();
}

void pcm_reinicia(void) { midi_hw_init(); }

uint32_t midi_fifo_leer(uint8_t *dst, uint32_t max)
{
    uint32_t n = 0, wr = *w32(MIDI_H1) & 0xFFFFu;
    if (((wr - g_rd) & 0xFFFFu) > MIDI_NBYTES) { g_rd = wr; return 0; }      /* atras mas de 1024 bytes: resincroniza */
    while (g_rd != wr && n < max) {
        volatile uint32_t *e = w32(MIDI_BYTES + 8u * (g_rd & (MIDI_NBYTES - 1u)));
        uint32_t lo = e[0], hi = e[1];
        (void)hi;                                            /* la hora (32 kHz) no se usa: el mensaje suena al renderizar el bloque siguiente */
        if (((lo >> 16) & 0xFFFFu) != (g_rd & 0xFFFFu)) break;   /* aun no visible: la proxima vuelta */
        if (((lo >> 8) & 3u) != 3u) dst[n++] = (uint8_t)lo;       /* las entradas src 3 (OPLL) no son bytes MIDI: se tiran (ring_leer las recoge) */
        g_rd = (g_rd + 1u) & 0xFFFFu;
    }
    return n;
}

static uint32_t g_o4wr;         /* entradas escritas en el anillo OPL4 (16 bits utiles) */

uint32_t ring_leer(uint8_t *dst, uint32_t maxb, opll_ev_t *ev, uint32_t maxe, uint32_t *ne)
{
    uint32_t nb = 0, k = 0, wr = *w32(MIDI_H1) & 0xFFFFu;
    if (((wr - g_rd) & 0xFFFFu) > MIDI_NBYTES) { g_rd = wr; *ne = 0; return 0; }      /* atras mas de 1024 entradas: resincroniza */
    while (g_rd != wr) {
        volatile uint32_t *e = w32(MIDI_BYTES + 8u * (g_rd & (MIDI_NBYTES - 1u)));
        uint32_t lo = e[0], hi = e[1];
        uint32_t src = (lo >> 8) & 3u;
        if (((lo >> 16) & 0xFFFFu) != (g_rd & 0xFFFFu)) break;   /* aun no visible */
        if (src == 3u) {
            if (k >= maxe) break;
            ev[k].t = hi; ev[k].reg = (uint8_t)((lo >> 10) & 63u); ev[k].val = (uint8_t)lo; k++;
        } else {
            if (nb >= maxb) break;
            dst[nb++] = (uint8_t)lo;
        }
        g_rd = (g_rd + 1u) & 0xFFFFu;
    }
    *ne = k;
    return nb;
}

uint32_t pl_hora(void) { return *w32(MIDI_H1 + 4); }

uint32_t o4_estado_lo(void) { return *w32(MIDI_H2); }
uint32_t o4_estado_hi(void) { return *w32(MIDI_H2 + 4); }
uint32_t o4_libre(void) { return MIDI_O4_N - ((g_o4wr - (o4_estado_lo() & 0xFFFFu)) & 0xFFFFu); }

static void o4_ctl(void)
{
    *w32(MIDI_O4_CTL + 4) = (uint32_t)MIDI_FIRMA << 16;
    DSB();
    *w32(MIDI_O4_CTL) = g_o4wr & 0xFFFFu;
    DSB();
}

void o4_init(void)
{
    g_o4wr = o4_estado_lo() & 0xFFFFu;
    g_o4wr = (g_o4wr + 3u) & ~3u & 0xFFFFu;
    o4_ctl();
}

int o4_escribir(uint8_t reg, uint8_t dat)
{
    if (o4_libre() < 8u) return 0;                           /* siempre queda sitio para rellenar a multiplo de 4 */
    *(volatile uint16_t *)(g_base + MIDI_O4_RING + 2u * (g_o4wr & (MIDI_O4_N - 1u))) = (uint16_t)(((uint32_t)reg << 8) | dat);
    g_o4wr = (g_o4wr + 1u) & 0xFFFFu;
    return 1;
}

void o4_publica(void)
{
    while (g_o4wr & 3u) {
        *(volatile uint16_t *)(g_base + MIDI_O4_RING + 2u * (g_o4wr & (MIDI_O4_N - 1u))) = 0;
        g_o4wr = (g_o4wr + 1u) & 0xFFFFu;
    }
    DSB();
    o4_ctl();
}

uint32_t pcm_pendiente(void)
{
    uint32_t rd = *w32(MIDI_H0) & 0xFFFFu;
    return (g_wr - rd) & 0xFFFFu;
}

void pcm_escribir(const int16_t *lr, uint32_t tramas)
{
    const uint32_t *s = (const uint32_t *)lr;                /* {R, L}: un u32 por trama, L en los 16 bits bajos */
    for (uint32_t i = 0; i < tramas; i++)
        *w32(MIDI_PCM + 4u * ((g_wr + i) & (MIDI_NPCM - 1u))) = s[i];
    DSB();
    g_wr = (g_wr + tramas) & 0xFFFFu;
    ctl_escribe();
}

void pcm_play(int play) { g_play = play ? 1u : 0u; ctl_escribe(); }
void ctl_hi_set(uint32_t hi) { g_hi = (hi & 0xFFFFu) | ((uint32_t)MIDI_FIRMA << 16); ctl_escribe(); }   /* 18-midi.md 2.4: firma obligatoria en [63:48] */
uint32_t pcm_underruns(void) { return (*w32(MIDI_H0) >> 24) & 0xFFu; }
uint32_t midi_perdidos(void) { return (*w32(MIDI_H1) >> 16) & 0xFFFFu; }
int midi_firma_ok(void) { return ((*w32(MIDI_H0 + 4) >> 16) & 0xFFFFu) == MIDI_FIRMA; }
