/* midi_gm.cpp — motor General MIDI del nucleo 1 (TinySoundFont, ver midi_gm.h). Sin STL ni excepciones; compila para el Cortex-A9 bare-metal y para el PC.
 * TinySoundFont (core1/tsf/tsf.h, MIT) con tres cambios propios (ORIGEN.txt): TSF_PCM16 (las muestras se leen en sitio del .sf2, sin copiarlas a float:
 * 32 MB de .sf2 serian 64 MB de float), TSF_STEAL_OLDEST (sin voz libre se roba la mas antigua) y el asignador propio de abajo. */
#include <string.h>
#include <new>
#include "midi_gm.h"

extern "C" void c1_heap_reset(void);     /* main1.cpp (heap de empuje: se reinicia con el motor cerrado) */

/* ---- asignador de TinySoundFont: operator new con una cabecera de 16 bytes (tamano) para que realloc copie; free no hace nada (c1_heap_reset) ---- */
static uint32_t g_pedido;
static void *gm_malloc(size_t n)
{
    uint32_t *p = (uint32_t *)::operator new(n + 16u, std::nothrow);
    if (!p) return 0;
    p[0] = (uint32_t)n;
    g_pedido += (uint32_t)n + 16u;
    return (uint8_t *)p + 16;
}
static void *gm_realloc(void *q, size_t n)
{
    void *r = gm_malloc(n);
    if (r && q) { uint32_t o = ((uint32_t *)((uint8_t *)q - 16))[0]; memcpy(r, q, o < n ? o : n); }
    return r;
}
static void gm_free(void *) {}

#define TSF_NO_STDIO
#define TSF_PCM16
#define TSF_STEAL_OLDEST
#define TSF_MALLOC(n)     gm_malloc(n)
#define TSF_REALLOC(p, n) gm_realloc((p), (n))
#define TSF_FREE(p)       gm_free(p)
#define TSF_IMPLEMENTATION
#include "tsf/tsf.h"

namespace {

enum { NCANALES = 16 };

tsf *g_tsf = 0;
bool g_abierto = false;
float g_gain_db = -3.0f;                 /* ganancia global: las voces de un SoundFont GM suman mas que las de Munt; -3 dB deja margen a 6-8 notas simultaneas */

/* ---- analizador MIDI: running status, SysEx (solo el GM System On F0 7E 7F 09 01 F7), tiempo real ignorado ---- */
uint8_t p_estado;                        /* running status (0 = ninguno) */
uint8_t p_d[2];
uint8_t p_n;
bool p_sysex;
uint8_t p_sx[8];
uint8_t p_sxn;

void dispatch(uint8_t st, uint8_t d1, uint8_t d2)
{
    uint8_t ch = st & 15u;
    switch (st & 0xF0u) {
    case 0x80: tsf_channel_note_off(g_tsf, ch, d1); break;
    case 0x90:
        if (d2) tsf_channel_note_on(g_tsf, ch, d1, d2 / 127.0f);
        else tsf_channel_note_off(g_tsf, ch, d1);
        break;
    case 0xB0: tsf_channel_midi_control(g_tsf, ch, d1, d2); break;
    case 0xC0: tsf_channel_set_presetnumber(g_tsf, ch, d1, ch == 9); break;
    case 0xE0: tsf_channel_set_pitchwheel(g_tsf, ch, (int)d1 | ((int)d2 << 7)); break;
    default: break;                      /* An (poliphonic aftertouch) y Dn (channel aftertouch): TinySoundFont no los usa */
    }
}

void inicia_canales(void)
{
    for (int ch = NCANALES - 1; ch >= 0; ch--) {         /* de mayor a menor: la primera llamada crea los 16 canales de una vez (sin realloc) */
        tsf_channel_set_bank(g_tsf, ch, 0);
        tsf_channel_set_presetnumber(g_tsf, ch, 0, ch == 9);
        tsf_channel_midi_control(g_tsf, ch, 121, 0);
        tsf_channel_set_pitchwheel(g_tsf, ch, 8192);
    }
}

/* chunk INFO/INAM e INFO/ifil del .sf2: nombre y version. 0 = no es un .sf2 que sepamos abrir (cabecera mala o SF3) */
int mira_cabecera(const uint8_t *f, uint32_t tam, char *descr, uint32_t cap)
{
    uint32_t p, fin, major = 0;
    if (tam < 12 || memcmp(f, "RIFF", 4) || memcmp(f + 8, "sfbk", 4)) return 0;
    if (descr && cap) descr[0] = 0;
    for (p = 12; p + 8 <= tam; ) {
        uint32_t sz = f[p + 4] | (f[p + 5] << 8) | (f[p + 6] << 16) | ((uint32_t)f[p + 7] << 24);
        if (!memcmp(f + p, "LIST", 4) && p + 12 <= tam && !memcmp(f + p + 8, "INFO", 4)) {
            fin = p + 8 + sz; if (fin > tam) fin = tam;
            for (uint32_t q = p + 12; q + 8 <= fin; ) {
                uint32_t s2 = f[q + 4] | (f[q + 5] << 8) | (f[q + 6] << 16) | ((uint32_t)f[q + 7] << 24);
                if (!memcmp(f + q, "ifil", 4) && s2 >= 4 && q + 12 <= tam) major = f[q + 8] | (f[q + 9] << 8);
                if (!memcmp(f + q, "INAM", 4) && descr && cap) {
                    uint32_t i = 0;
                    while (i < s2 && i + 1 < cap && q + 8 + i < tam && f[q + 8 + i]) { descr[i] = (char)f[q + 8 + i]; i++; }
                    descr[i] = 0;
                }
                q += 8 + s2 + (s2 & 1u);
            }
            break;
        }
        p += 8 + sz + (sz & 1u);
    }
    return major == 0 || major == 2;                      /* sin ifil: se intenta igualmente; 3 = SF3 (Ogg Vorbis) no se admite */
}

}

namespace gm {

bool valido(const uint8_t *sf2, uint32_t tam) { return mira_cabecera(sf2, tam, 0, 0) != 0; }

int abrir(const uint8_t *sf2, uint32_t tam, uint32_t voces, char *descr, uint32_t cap_descr)
{
    cerrar();
    c1_heap_reset();
    g_pedido = 0;
    if (!mira_cabecera(sf2, tam, descr, cap_descr)) return C1_ST_SIN_ROM;
    g_tsf = tsf_load_memory(sf2, (int)tam);
    if (!g_tsf) return C1_ST_SIN_ROM;
    if (tsf_get_presetcount(g_tsf) < 1) { tsf_close(g_tsf); g_tsf = 0; return C1_ST_SIN_ROM; }
    tsf_set_output(g_tsf, TSF_STEREO_INTERLEAVED, 32000, g_gain_db);
    if (!tsf_set_max_voices(g_tsf, (int)voces)) { g_tsf = 0; return C1_ST_ERROR; }
    inicia_canales();
    p_estado = 0; p_n = 0; p_sysex = false; p_sxn = 0;
    g_abierto = true;
    return C1_ST_ACTIVO;
}

void cerrar(void)
{
    if (g_tsf) { tsf_close(g_tsf); g_tsf = 0; }
    g_abierto = false;
}

bool abierto(void) { return g_abierto; }

void alimenta(const uint8_t *b, uint32_t n)
{
    if (!g_abierto) return;
    for (uint32_t i = 0; i < n; i++) {
        uint8_t c = b[i];
        if (c >= 0xF8) continue;                          /* tiempo real: no interrumpe nada */
        if (c == 0xF0) { p_sysex = true; p_sxn = 0; p_estado = 0; p_n = 0; continue; }
        if (c == 0xF7) {
            if (p_sysex && p_sxn == 5 && p_sx[0] == 0x7E && p_sx[2] == 0x09 && p_sx[3] == 0x01) reset_midi();   /* GM System On */
            p_sysex = false; continue;
        }
        if (c & 0x80u) {
            p_sysex = false;
            if (c >= 0xF1) { p_estado = 0; p_n = 0; continue; }          /* mensajes de sistema comunes: sin efecto */
            p_estado = c; p_n = 0; continue;
        }
        if (p_sysex) { if (p_sxn < sizeof p_sx) p_sx[p_sxn] = c; if (p_sxn < 255) p_sxn++; continue; }
        if (!p_estado) continue;
        p_d[p_n++] = c;
        uint8_t need = ((p_estado & 0xF0u) == 0xC0u || (p_estado & 0xF0u) == 0xD0u) ? 1 : 2;
        if (p_n >= need) { dispatch(p_estado, p_d[0], need == 2 ? p_d[1] : 0); p_n = 0; }
    }
}

void reset_midi(void)
{
    if (!g_abierto) return;
    for (int ch = 0; ch < NCANALES; ch++) tsf_channel_midi_control(g_tsf, ch, 120, 0);
    tsf_note_off_all(g_tsf);
    inicia_canales();
}

void render(int16_t *lr, uint32_t tramas)
{
    if (g_tsf) tsf_render_short(g_tsf, lr, (int)tramas, 0); else memset(lr, 0, tramas * 4u);
}

uint32_t parciales(void) { return g_tsf ? (uint32_t)tsf_active_voice_count(g_tsf) : 0u; }
uint32_t heap_usado(void) { return g_pedido; }

}
