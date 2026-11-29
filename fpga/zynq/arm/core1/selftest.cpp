/* selftest.cpp — autoprueba del nucleo 1 EN LA PLACA sin PL con MIDI (solo para build_core1.sh selftest: core1_selftest.elf, no va en el companion).
 * El nucleo 1 hace tambien de PL simulado, en tiempo real: un bufer de 192 KB (en la zona strongly-ordered, como el MIDI_BASE real) con el formato del
 * contrato (docs/tecnica/18-midi.md apartado 2); mete en la FIFO de bytes las notas del guion de 60 s del banco de Munt (las mismas de bench.cpp)
 * a su hora, y consume el anillo de PCM a 32 kHz exactos del reloj de la CPU (PMCCNTR), contando los subdesbordes (anillo vacio con play = 1).
 * El resultado (y los contadores normales de c1_com_t: carga, pico, bloques fuera de plazo, parciales) se leen por JTAG.
 * Bloque de la autoprueba, en C1_COM + 0x800 (xsdb escribe T[0] y T[1] antes de lanzar el nucleo 1):
 *   T[0] segundos de prueba (por defecto 30)   T[1] magia 'SELF' si se pide   T[2] estado: 0 sin empezar, 1 en marcha, 2 acabada
 *   T[3] subdesbordes (episodios)   T[4] tramas consumidas   T[5] bytes MIDI metidos   T[6] pendiente minimo   T[7] pendiente maximo
 *   T[8] ticks de CPU transcurridos desde el play   T[9] frecuencia de CPU (Hz) */
#include <stdint.h>
#include "midi_if.h"
#include "midi_hw.h"
#include "midi_loop.h"

extern "C" void selftest_init(void);
extern "C" void selftest_tick(void);

#define SIM_BASE   (C1_COM + 0x20000u)
#define T          ((volatile uint32_t *)(C1_COM + 0x800u))
#define XS_BASE    0x03600000u                                 /* guion externo (tools/mk_selftest_script.py): word0 magia, word1 eventos, luego {frame a 32 kHz, n<<24 | b2<<16 | b1<<8 | b0} */
#define XS_MAGIC   0x52435358u                                 /* 'XSCR' */

namespace {

struct Ev { uint32_t frame; uint32_t seq; uint8_t n; uint8_t b[3]; };
Ev ev[40000];
uint32_t nev, eseq;

void add(uint32_t frame, uint8_t st, uint8_t d1, uint8_t d2)
{
    if (nev >= 40000) return;
    Ev &e = ev[nev++];
    e.frame = frame; e.seq = eseq++; e.b[0] = st; e.b[1] = d1; e.b[2] = d2;
    e.n = ((st & 0xE0) == 0xC0) ? 2 : 3;
}
void nota(uint32_t t, uint8_t ch, uint8_t n, uint8_t vel, uint32_t dur) { if (n > 127) n = 127; add(t, (uint8_t)(0x90 | ch), n, vel); if (dur) add(t + dur, (uint8_t)(0x80 | ch), n, 0); }
struct Rng { uint32_t s; uint32_t next() { s = s * 1664525u + 1013904223u; return s >> 8; } uint32_t r(uint32_t n) { return next() % n; } };

uint32_t genera(void)       /* el guion normal del banco (bench.cpp build_normal), 60 s */
{
    static const uint8_t scale[7] = {0, 2, 4, 5, 7, 9, 11}, tones[6] = {0, 4, 7, 11, 14, 16};
    Rng rng = {12345u};
    const uint32_t BEAT = 16000, EIGHTH = 8000, BAR = 64000, NBARS = 30;
    nev = 0; eseq = 0;
    for (uint32_t p = 0; p < 8; p++) add(0, (uint8_t)(0xC0 | (p + 1)), (uint8_t)rng.r(128), 0);
    for (uint32_t bar = 0; bar < NBARS; bar++) {
        uint32_t t = bar * BAR;
        if (bar > 0 && bar % 4 == 0) add(t, (uint8_t)(0xC0 | (((bar / 4) % 8) + 1)), (uint8_t)rng.r(128), 0);
        uint32_t root = 48 + scale[rng.r(7)];
        for (uint32_t part = 0; part < 2; part++) {
            uint32_t n = 4 + rng.r(3);
            for (uint32_t i = 0; i < n; i++) nota(t + i * 300, (uint8_t)(part + 1), (uint8_t)(root + tones[i] + part * 12), (uint8_t)(70 + rng.r(40)), BAR - 600);
        }
        for (uint32_t k = 0; k < 4; k++) nota(t + k * BEAT, 3, (uint8_t)(root - 12 + (rng.r(3) == 0 ? 7 : 0)), 100, BEAT - 1500);
        for (uint32_t part = 3; part < 6; part++)
            for (uint32_t k = 0; k < 8; k++)
                nota(t + k * EIGHTH + (part - 3) * 1000, (uint8_t)(part + 1), (uint8_t)(root + 12 + tones[(k + part) % 5] + (part - 3) * 12), (uint8_t)(80 + rng.r(30)), EIGHTH - 800);
        for (uint32_t part = 6; part < 8; part++)
            for (uint32_t b = 0; b < 4; b++)
                if (rng.r(10) < 8) nota(t + b * BEAT + (part - 6) * 2000, (uint8_t)(part + 1), (uint8_t)(root + 24 + scale[rng.r(7)]), (uint8_t)(90 + rng.r(30)), BEAT * (1 + rng.r(2)) - 800);
        for (uint32_t k = 0; k < 8; k++) {
            uint32_t tt = t + k * EIGHTH;
            nota(tt, 9, 42, 70, 0);
            if (k == 0 || k == 4) nota(tt, 9, 36, 110, 0);
            if (k == 2 || k == 6) nota(tt, 9, 38, 100, 0);
            if (rng.r(8) == 0) nota(tt + 2000, 9, (uint8_t)(41 + rng.r(8)), 90, 0);
        }
    }
    for (uint32_t i = 1; i < nev; i++) { Ev e = ev[i]; uint32_t j = i; while (j > 0 && ev[j - 1].frame > e.frame) { ev[j] = ev[j - 1]; j--; } ev[j] = e; }
    return NBARS * BAR;
}

volatile uint8_t *sim;
volatile uint32_t *s32(uint32_t off) { return (volatile uint32_t *)(sim + off); }
uint32_t sim_n;                           /* bytes MIDI escritos */
uint32_t evi;
bool arrancada;
uint32_t t0, cpu_hz;
uint64_t consumido_x;                     /* tramas reproducidas, con la fraccion en unidades de 1/cpu_hz */
uint32_t sim_rd;                          /* tramas leidas por el "PL" (16 bits utiles) */
uint32_t ultimo_t;                        /* ultimo instante tratado (ticks desde t0) */
uint32_t proxima_ms;
bool vacio;
uint32_t under_ep, frames_ok, pend_min = 0xFFFFFFFFu, pend_max;

}

extern "C" void selftest_init(void)
{
    sim = (volatile uint8_t *)SIM_BASE;
    for (uint32_t i = 0; i < 0x30000u / 4u; i++) s32(i * 4u)[0] = 0;
    s32(MIDI_H0 + 4)[0] = ((uint32_t)MIDI_FIRMA << 16) | (1u << 8);
    midi_hw_base(sim);
    if (T[1] != 0x53454C46u) T[0] = 30;                   /* 'SELF' en T[1] = hay parametros del JTAG; si no, 30 s */
    T[2] = 0; T[3] = T[4] = T[5] = T[6] = T[7] = T[8] = 0;
    genera();
}

extern "C" void selftest_tick(void)
{
    const uint32_t secs = T[0] ? T[0] : 30u;
    if (!arrancada) {
        if (!(s32(MIDI_CTL)[0] & CTL_LO_PLAY)) return;     /* esperando a que el nucleo 1 abra el sintetizador y ponga play */
        arrancada = true; t0 = c1_ticks(); cpu_hz = ((c1_com_t *)C1_COM)->cpu_hz; ultimo_t = 0; proxima_ms = 0;
        T[2] = 1; T[9] = cpu_hz;
    }
    const uint32_t t = c1_ticks() - t0;                    /* 32 bits: dan 6,4 s a 667 MHz; se recorre a trozos (cada tick es mucho mas frecuente) */
    static uint64_t t_abs; static uint32_t t_prev;
    t_abs += (uint32_t)(t - t_prev); t_prev = t;
    if (T[2] == 2) return;
    /* metido de eventos */
    const uint64_t frames_t = (t_abs * 32000ull) / cpu_hz;
    bool nuevos = false;
    while (evi < nev && ev[evi].frame <= frames_t && sim_n - 0 < 0xFFFFFFFFu) {
        for (uint8_t k = 0; k < ev[evi].n; k++) {
            volatile uint32_t *e = s32(MIDI_BYTES + 8u * (sim_n & (MIDI_NBYTES - 1u)));
            e[0] = (uint32_t)ev[evi].b[k] | (2u << 8) | ((sim_n & 0xFFFFu) << 16);
            e[1] = (uint32_t)frames_t;
            sim_n = (sim_n + 1u) & 0xFFFFu;
            T[5] = T[5] + 1u;
        }
        evi++; nuevos = true;
    }
    if (nuevos) *s32(MIDI_H1) = (*s32(MIDI_H1) & 0xFFFF0000u) | sim_n;
    /* consumo del anillo de PCM: a 32 kHz exactos */
    uint32_t wr = s32(MIDI_CTL)[0] & 0xFFFFu;
    uint64_t due = (t_abs * 32000ull) / cpu_hz;          /* tramas que el reloj dice que se han reproducido en total, desde el play */
    uint64_t hechas = (uint64_t)frames_ok + 0;           /* tramas ya reproducidas de verdad */
    (void)hechas;
    static uint64_t due_visto;
    uint64_t paso = due - due_visto; due_visto = due;
    uint32_t avail = (wr - sim_rd) & 0xFFFFu;
    if (paso >= avail) {                                   /* se queda sin datos: silencio, sin recuperar el tiempo perdido */
        frames_ok += avail; sim_rd = wr;
        if (paso > avail && !vacio) { under_ep++; vacio = true; }
    } else {
        frames_ok += (uint32_t)paso; sim_rd = (sim_rd + (uint32_t)paso) & 0xFFFFu;
        if (paso) vacio = false;
    }
    if (t_abs >= proxima_ms) {                             /* la cabecera 0 la actualiza el PL cada ms */
        proxima_ms = (uint32_t)(t_abs + cpu_hz / 1000u);
        uint32_t h = s32(MIDI_H0)[0];
        uint32_t u = under_ep > 255 ? 255u : under_ep;
        s32(MIDI_H0)[0] = (h & 0x00FF0000u) | (u << 24) | (sim_rd & 0xFFFFu);
        uint32_t pend = (wr - sim_rd) & 0xFFFFu;
        if (frames_ok > 2048u) { if (pend < pend_min) pend_min = pend; if (pend > pend_max) pend_max = pend; }
    }
    T[3] = under_ep; T[4] = frames_ok; T[6] = pend_min; T[7] = pend_max; T[8] = (uint32_t)t_abs;
    if (t_abs >= (uint64_t)secs * cpu_hz) T[2] = 2;
}
