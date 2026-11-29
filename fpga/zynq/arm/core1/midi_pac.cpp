/* midi_pac.cpp — conversor MIDI-PAC (ver midi_pac.h). Port fiel de opll2midi.py: la heuristica, las tablas y el orden de los eventos son los del
 * prototipo (el banco compara los eventos con los del Python). Matematicas en double (libm): el A9 las hace en unos microsegundos por nota. */
#include <math.h>
#include <string.h>
#include "midi_pac.h"

namespace {

/* ---------------------------------------------------------------- tablas (opll2midi.py) */
/* registros 0..7 de los 15 presets de la ROM del YM2413 (volcado de OPLL_getDefaultPatch de emu2413; presets_rom.txt) */
const uint8_t PRESET_REGS[16][8] = {
    {0, 0, 0, 0, 0, 0, 0, 0},
    {0x71, 0x61, 0x1E, 0x07, 0xD0, 0x78, 0x00, 0x17},   /* 1 Violin */
    {0x13, 0x41, 0x1A, 0x05, 0xD8, 0xF7, 0x23, 0x13},   /* 2 Guitar */
    {0x13, 0x01, 0x99, 0x00, 0xF2, 0xC4, 0x21, 0x23},   /* 3 Piano */
    {0x11, 0x61, 0x0E, 0x07, 0x8D, 0x64, 0x70, 0x27},   /* 4 Flute */
    {0x32, 0x21, 0x1E, 0x06, 0xE1, 0x76, 0x01, 0x28},   /* 5 Clarinet */
    {0x31, 0x22, 0x16, 0x05, 0xE0, 0x71, 0x00, 0x18},   /* 6 Oboe */
    {0x21, 0x61, 0x1D, 0x07, 0x82, 0x81, 0x11, 0x07},   /* 7 Trumpet */
    {0x33, 0x21, 0x2D, 0x03, 0xB0, 0x70, 0x00, 0x07},   /* 8 Organ */
    {0x61, 0x61, 0x1B, 0x06, 0x64, 0x65, 0x10, 0x17},   /* 9 Horn */
    {0x41, 0x61, 0x0B, 0x00, 0x85, 0xF0, 0x81, 0x07},   /* 10 Synth */
    {0x33, 0x01, 0x83, 0x01, 0xEA, 0xEF, 0x10, 0x04},   /* 11 Harpsichord */
    {0x17, 0xC1, 0x24, 0x07, 0xF8, 0xF8, 0x22, 0x12},   /* 12 Vibraphone */
    {0x61, 0x50, 0x0C, 0x05, 0xD2, 0xF5, 0x40, 0x42},   /* 13 SynthBass */
    {0x01, 0x01, 0x55, 0x03, 0xE9, 0x90, 0x03, 0x02},   /* 14 AcBass */
    {0x41, 0x41, 0x89, 0x03, 0xF1, 0xE4, 0xC0, 0x13},   /* 15 ElGuitar */
};
/* programa GM (0-127) de cada preset */
const uint8_t PRESET_GM[16]   = {0, 40, 24, 0, 73, 71, 68, 56, 16, 60, 80, 6, 11, 38, 32, 27};
/* programa del MT-32 (indice 0-127 de la memoria de patches) */
const uint8_t PRESET_MT32[16] = {0, 52, 59, 0, 72, 82, 84, 88, 9, 92, 24, 16, 97, 28, 64, 61};

/* 16 familias del MIDI-PAC para las voces de usuario */
enum { F_DEFAULT, F_PIANO, F_CHROMAT, F_ORGANS, F_GUITAR, F_BASSES, F_STRINGS, F_ENSEMBL, F_BRASSES, F_REEDS, F_PIPE, F_SYNTH, F_ETNICS, F_SNARES,
       F_BASEDR, F_SPECIAL };
const uint8_t FAM_GM[16]   = {4, 0, 11, 16, 25, 33, 48, 50, 61, 65, 73, 80, 107, 118, 116, 89};
const uint8_t FAM_MT32[16] = {3, 0, 97, 8, 59, 66, 48, 49, 95, 78, 72, 47, 105, 113, 117, 37};

/* ritmo OPLL (bits de 0x0E): BD, SD, TOM, CYM, HH -> nota de bateria */
const uint8_t DRUM_NOTE[5] = {42, 49, 45, 38, 36};      /* indice = bit 0..4 (HH, CYM, TOM, SD, BD) */
/* multiplicadores del operador (ML 0..15), por 2 */
const int MULT2[16] = {1, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 20, 24, 24, 30, 30};

/* ---------------------------------------------------------------- estado */
struct Chan { int ch, prog, cc11, bend, cc72, note; };
struct Sound { bool on; int part, note, sh, bend, att; double dev; bool sus; };
struct FamEnt { uint8_t regs[8]; int fam, sh; };

int g_dest;
uint32_t g_clk, g_hz, g_ofs, g_gap, g_grp, g_notas;
double g_fbase;
pac::emit_t g_fn; void *g_ctx;

uint8_t reg_[0x40];
uint8_t user_[8];
bool keyon_[9];
Sound sound_[9];
uint8_t retr_[9];                        /* 0 = False, 1 = True, 2 = 'saw_off' */
uint16_t dirty_;                         /* bit c = canal c sucio */
bool rhy_;
uint8_t rbits_;
Chan chans_[9];
int nchans_;
Chan drum_;
int last_part_[9];                       /* -1 = None */
int part_owner_[8];                      /* -1 = None */
uint8_t part_lru_[8];
FamEnt famc_[32];
int nfam_;
bool gopen_;                             /* hay grupo abierto */
uint32_t g_last, g_start;

void ev(uint32_t tick, int ch, const uint8_t *d, uint32_t n) { if (g_fn) g_fn(g_ctx, tick, ch, d, n); }

void cm(Chan &c, uint32_t t, uint8_t a, uint8_t b, uint8_t d, uint32_t n)
{
    uint8_t m[3] = {a, b, d};
    ev(t, c.ch, m, n);
}
bool c_program(Chan &c, uint32_t t, int p) { if (p != c.prog) { cm(c, t, (uint8_t)(0xC0 | c.ch), (uint8_t)p, 0, 2); c.prog = p; return true; } return false; }
void c_expr(Chan &c, uint32_t t, int v) { if (v != c.cc11) { cm(c, t, (uint8_t)(0xB0 | c.ch), 11, (uint8_t)v, 3); c.cc11 = v; } }
void c_release(Chan &c, uint32_t t, int v) { if (v != c.cc72) { cm(c, t, (uint8_t)(0xB0 | c.ch), 72, (uint8_t)v, 3); c.cc72 = v; } }
void c_pbend(Chan &c, uint32_t t, int v) { if (v != c.bend) { cm(c, t, (uint8_t)(0xE0 | c.ch), (uint8_t)(v & 127), (uint8_t)(v >> 7), 3); c.bend = v; } }
void c_on(Chan &c, uint32_t t, int n, int vel) { cm(c, t, (uint8_t)(0x90 | c.ch), (uint8_t)n, (uint8_t)vel, 3); c.note = n; }
void c_off(Chan &c, uint32_t t, int n) { cm(c, t, (uint8_t)(0x80 | c.ch), (uint8_t)n, 64, 3); c.note = -1; }

void chan_init(Chan &c, int ch) { c.ch = ch; c.prog = c.cc11 = c.bend = c.cc72 = -1; c.note = -1; }

int cc11_of(int att) { int v = (int)rint(127 * pow(10.0, -3.0 * att / 40.0)); return v < 1 ? 1 : v; }

void roland(uint32_t t, const uint8_t *addr, const uint8_t *dat, uint32_t nd)
{
    uint8_t m[32];
    uint32_t n = 0, s = 0;
    m[n++] = 0xF0; m[n++] = 0x41; m[n++] = 0x10; m[n++] = 0x16; m[n++] = 0x12;
    for (int i = 0; i < 3; i++) { m[n++] = addr[i]; s += addr[i]; }
    for (uint32_t i = 0; i < nd; i++) { m[n++] = dat[i]; s += dat[i]; }
    m[n++] = (uint8_t)((128 - (s & 127)) & 127);
    m[n++] = 0xF7;
    ev(t, -1, m, n);
}

int gcd_(int a, int b) { while (b) { int t = a % b; a = b; b = t; } return a; }

/* ---------------------------------------------------------------- heuristica de voces de usuario */
struct Op { int AM, PM, EG, KR, ML, KL, TL, FB, AR, DR, SL, RR; };
void decode(const uint8_t *r, Op &m, Op &c)
{
    m.AM = r[0] >> 7 & 1; m.PM = r[0] >> 6 & 1; m.EG = r[0] >> 5 & 1; m.KR = r[0] >> 4 & 1; m.ML = r[0] & 15; m.KL = r[2] >> 6; m.TL = r[2] & 63;
    m.FB = r[3] & 7; m.AR = r[4] >> 4; m.DR = r[4] & 15; m.SL = r[6] >> 4; m.RR = r[6] & 15;
    c.AM = r[1] >> 7 & 1; c.PM = r[1] >> 6 & 1; c.EG = r[1] >> 5 & 1; c.KR = r[1] >> 4 & 1; c.ML = r[1] & 15; c.KL = r[3] >> 6; c.TL = 0;
    c.FB = 0; c.AR = r[5] >> 4; c.DR = r[5] & 15; c.SL = r[7] >> 4; c.RR = r[7] & 15;
}

int classify(const uint8_t *r)
{
    Op m, c;
    bool any = false;
    for (int i = 0; i < 8; i++) if (r[i]) any = true;
    if (!any) return F_DEFAULT;
    decode(r, m, c);
    if (!c.EG && c.DR >= 12) {
        if (m.FB >= 5 || m.ML >= 8) return F_SNARES;
        if (m.ML <= 1 && c.ML <= 1) return F_BASEDR;
        return F_PIANO;
    }
    if (c.AR <= 5) return F_SPECIAL;
    if (!c.EG) {
        if (c.ML == 0) return F_BASSES;
        if (m.ML >= 5) return F_CHROMAT;
        if (m.FB >= 3) return F_GUITAR;
        return F_PIANO;
    }
    if (m.TL >= 40) return F_ORGANS;
    if (!m.EG) return F_PIPE;
    if (m.ML == 2 || c.ML == 2) return F_REEDS;
    if (m.PM && c.PM && c.DR >= 6) return F_STRINGS;
    if (m.FB >= 5) return F_BRASSES;
    return F_SYNTH;
}

/* semitonos entre el F-number y el tono percibido de la voz (multiplos de 12) */
int octave_shift(const uint8_t *r)
{
    Op m, c;
    decode(r, m, c);
    int a = MULT2[c.ML], b = MULT2[m.ML];
    int g = m.TL >= 60 ? a : gcd_(a, b);
    double ratio = g / 2.0;
    double sh = 12 * log2(ratio);
    return (int)rint(sh / 12.0) * 12;
}

/* ---------------------------------------------------------------- notas */
void voice_for(int instv, int &prog, int &sh)
{
    if (instv) {
        prog = (g_dest == pac::DEST_GM ? PRESET_GM : PRESET_MT32)[instv];
        sh = octave_shift(PRESET_REGS[instv]);
        return;
    }
    int k;
    for (k = 0; k < nfam_; k++) if (!memcmp(famc_[k].regs, user_, 8)) break;
    if (k == nfam_) {
        if (nfam_ < 32) nfam_++; else k = 31;              /* cache llena: se reusa la ultima */
        memcpy(famc_[k].regs, user_, 8);
        famc_[k].fam = classify(user_);
        famc_[k].sh = octave_shift(user_);
    }
    prog = (g_dest == pac::DEST_GM ? FAM_GM : FAM_MT32)[famc_[k].fam];
    sh = famc_[k].sh;
}

/* devuelve false si no hay F-number */
bool note_of(int c, int sh, double &n)
{
    int fn = reg_[0x10 + c] | ((reg_[0x20 + c] & 1) << 8);
    int blk = (reg_[0x20 + c] >> 1) & 7;
    if (fn == 0) return false;
    double f = (double)(fn * (1 << blk)) * g_fbase;
    n = 69 + 12 * log2(f / 440.0) + sh;
    return true;
}

int alloc_part(int c)
{
    if (g_dest == pac::DEST_GM) return c;
    int lp = last_part_[c];
    if (lp >= 0 && part_owner_[lp] < 0) return lp;
    for (int i = 0; i < nchans_; i++) if (part_owner_[part_lru_[i]] < 0) return part_lru_[i];
    return -1;
}

int clamp_bend(int v) { return v < 0 ? 0 : v > 16383 ? 16383 : v; }

void start(int c, uint32_t t)
{
    int instv = reg_[0x30 + c] >> 4, att = reg_[0x30 + c] & 15;
    int prog, sh;
    double n;
    voice_for(instv, prog, sh);
    if (!note_of(c, sh, n) || n < -0.5 || n > 127.5) return;
    int p = alloc_part(c);
    if (p < 0) return;
    Chan &ch = chans_[p];
    int note = (int)rint(n);
    if (note < 0 || note > 127) return;
    double dev = n - note;
    int bend = clamp_bend(8192 + (int)rint(dev / 2.0 * 8192));
    c_program(ch, t, prog);
    if (g_dest == pac::DEST_GM) c_release(ch, t, (reg_[0x20 + c] & 0x20) ? 96 : 64);
    c_expr(ch, t, cc11_of(att));
    c_pbend(ch, t, bend);
    c_on(ch, t, note, 127 - 4 * att);
    part_owner_[p] = c;
    for (int i = 0; i < nchans_; i++) if (part_lru_[i] == p) {          /* LRU: la parte recien usada pasa al final */
        for (int j = i; j + 1 < nchans_; j++) part_lru_[j] = part_lru_[j + 1];
        part_lru_[nchans_ - 1] = (uint8_t)p;
        break;
    }
    last_part_[c] = p;
    Sound &s = sound_[c];
    s.on = true; s.part = p; s.note = note; s.sh = sh; s.dev = dev; s.bend = bend; s.att = att; s.sus = (reg_[0x20 + c] & 0x20) != 0;
    g_notas++;
}

void stop(int c, uint32_t t)
{
    Sound &s = sound_[c];
    if (!s.on) return;
    Chan &ch = chans_[s.part];
    if (g_dest == pac::DEST_GM) c_release(ch, t, (reg_[0x20 + c] & 0x20) ? 96 : 64);
    c_off(ch, t, s.note);
    part_owner_[s.part] = -1;
    s.on = false;
}

void update_held(int c, uint32_t t)
{
    Sound &s = sound_[c];
    Chan &ch = chans_[s.part];
    int att = reg_[0x30 + c] & 15;
    if (att != s.att) { c_expr(ch, t, cc11_of(att)); s.att = att; }
    double n;
    if (!note_of(c, s.sh, n)) { stop(c, t); return; }
    double dev = n - s.note;
    if (fabs(dev) > 1.9) {                                 /* salto de mas de ~2 semitonos: nota nueva (re-ancla) */
        int old = s.note, nn = (int)rint(n);
        if (nn < 0 || nn > 127) { stop(c, t); return; }
        int bend = clamp_bend(8192 + (int)rint((n - nn) / 2.0 * 8192));
        c_pbend(ch, t, bend);
        c_on(ch, t, nn, 127 - 4 * att);
        cm(ch, t, (uint8_t)(0x80 | ch.ch), (uint8_t)old, 64, 3);
        ch.note = nn;
        s.note = nn; s.dev = n - nn; s.bend = bend;
    } else if (fabs(dev - s.dev) >= 0.03) {                /* 3 centesimas: por debajo no se envia */
        int bend = clamp_bend(8192 + (int)rint(dev / 2.0 * 8192));
        c_pbend(ch, t, bend);
        s.dev = dev; s.bend = bend;
    }
    s.sus = (reg_[0x20 + c] & 0x20) != 0;
}

void eval_channel(int c, uint32_t t)
{
    bool key = (reg_[0x20 + c] & 0x10) != 0;
    if (rhy_ && c >= 6) key = false;
    bool s = sound_[c].on;
    if (key && (!keyon_[c] || retr_[c])) {
        if (s) stop(c, t);
        start(c, t);
    } else if (key && s) update_held(c, t);
    else if (!key && s) stop(c, t);
    keyon_[c] = key;
    retr_[c] = 0;
}

int rhythm_vol(int bit)
{
    switch (bit) {
    case 4: return reg_[0x36] & 15;
    case 0: return reg_[0x37] >> 4;
    case 3: return reg_[0x37] & 15;
    case 2: return reg_[0x38] >> 4;
    default: return reg_[0x38] & 15;
    }
}

void flush(uint32_t t)                                      /* t en ms */
{
    for (int c = 0; c < 9; c++) if (dirty_ & (1u << c)) {
        if (retr_[c] == 2 && (reg_[0x20 + c] & 0x10)) retr_[c] = 1; else retr_[c] = 0;
        eval_channel(c, t);
    }
    dirty_ = 0;
}

void write_ms(uint32_t t, uint8_t reg, uint8_t val)
{
    if (reg < 8) { user_[reg] = val; reg_[reg] = val; return; }
    if (reg == 0x0E) {
        bool old_on = rhy_;
        reg_[reg] = val;
        rhy_ = (val & 0x20) != 0;
        if (rhy_ && !old_on) for (int c = 6; c < 9; c++) eval_channel(c, t);
        if (rhy_) {
            for (int bit = 0; bit < 5; bit++) {
                int now = (val >> bit) & 1, was = (rbits_ >> bit) & 1;
                if (now && !was) {
                    int att = rhythm_vol(bit);
                    int vel = (int)rint(127 * pow(10.0, -3.0 * att / 40.0));
                    if (vel < 4) vel = 4;
                    c_on(drum_, t, DRUM_NOTE[bit], vel);
                    c_off(drum_, t + 80, DRUM_NOTE[bit]);
                    g_notas++;
                }
            }
            rbits_ = val & 31;
        } else rbits_ = 0;
        return;
    }
    if (reg >= 0x40) return;
    uint8_t old = reg_[reg];
    reg_[reg] = val;
    if (reg >= 0x10 && reg <= 0x38) {
        if ((reg & 0xF0) == 0 || (reg & 15) >= 9) return;
        int c = reg & 15;
        if ((reg & 0xF0) == 0x20 && (old & 0x10) && !(val & 0x10)) retr_[c] = 2;
        if ((reg & 0xF0) == 0x20 && (val & 0x10) && retr_[c] != 2) retr_[c] = 0;
        dirty_ |= (uint16_t)(1u << c);
    }
}

}

namespace pac {

void init(int destino, uint32_t clk_hz, uint32_t tick_hz, uint32_t ofs_ms, emit_t fn, void *ctx)
{
    g_dest = destino; g_clk = clk_hz; g_hz = tick_hz; g_ofs = ofs_ms; g_fn = fn; g_ctx = ctx;
    g_gap = (uint32_t)(((uint64_t)88 * tick_hz + 22050) / 44100);
    g_grp = (uint32_t)(((uint64_t)440 * tick_hz + 22050) / 44100);
    g_fbase = clk_hz / 72.0 / 524288.0;
    g_notas = 0;
    memset(reg_, 0, sizeof reg_); memset(user_, 0, sizeof user_); memset(keyon_, 0, sizeof keyon_); memset(sound_, 0, sizeof sound_);
    memset(retr_, 0, sizeof retr_);
    dirty_ = 0; rhy_ = false; rbits_ = 0; nfam_ = 0; gopen_ = false; g_last = g_start = 0;
    nchans_ = destino == DEST_GM ? 9 : 8;
    for (int i = 0; i < nchans_; i++) { chan_init(chans_[i], destino == DEST_GM ? i : i + 1); part_owner_[i] = -1; part_lru_[i] = (uint8_t)i; }
    chan_init(drum_, 9);
    for (int i = 0; i < 9; i++) last_part_[i] = -1;
}

uint32_t ms_de(uint32_t t) { return g_ofs + (uint32_t)(((uint64_t)t * 1000u + g_hz / 2u) / g_hz); }

void setup(void)
{
    if (g_dest == DEST_GM) {
        static const uint8_t gmon[] = {0xF0, 0x7E, 0x7F, 0x09, 0x01, 0xF7};
        ev(0, -1, gmon, sizeof gmon);
        for (int ch = 0; ch < 10; ch++) {
            const uint8_t c = (uint8_t)(0xB0 | ch);
            const uint8_t m[8][3] = {{c, 101, 0}, {c, 100, 0}, {c, 6, 2}, {c, 38, 0}, {c, 101, 127}, {c, 100, 127}, {c, 7, 100}, {c, 10, 64}};
            for (int i = 0; i < 8; i++) ev(50, ch, m[i], 3);
        }
    } else {
        static const uint8_t a_reset[3] = {0x7F, 0, 0}, d_reset[1] = {0};
        static const uint8_t a_res[3] = {0x10, 0, 0x04}, d_res[9] = {3, 3, 3, 3, 3, 3, 3, 3, 8};     /* reserva de parciales: 3 por parte, 8 el ritmo (suma 32) */
        static const uint8_t a_ch[3] = {0x10, 0, 0x0D}, d_ch[9] = {1, 2, 3, 4, 5, 6, 7, 8, 9};        /* canales MIDI de las partes: 2-9 y ritmo 10 */
        roland(0, a_reset, d_reset, 1);
        roland(40, a_res, d_res, 9);
        roland(41, a_ch, d_ch, 9);
        /* rango del pitch bend = +-2 semitonos en la MEMORIA DE PATCHES (la orden de programa copia el patch a la parte): los programas que usa el conversor, en orden */
        bool usado[128] = {};
        for (int i = 1; i < 16; i++) usado[PRESET_MT32[i]] = true;
        for (int i = 0; i < 16; i++) usado[FAM_MT32[i]] = true;
        for (int p = 0; p < 128; p++) if (usado[p]) {
            int off = p * 8 + 4;
            const uint8_t a[3] = {0x05, (uint8_t)(off >> 7), (uint8_t)(off & 0x7F)}, d[1] = {2};
            roland(42, a, d, 1);
        }
        for (int ch = 1; ch < 10; ch++) { const uint8_t m[3] = {(uint8_t)(0xB0 | ch), 7, 100}; ev(50, ch, m, 3); }
    }
}

void write(uint32_t t, uint8_t reg, uint8_t val)
{
    if (gopen_ && (t - g_last > g_gap || t - g_start > g_grp)) { flush(ms_de(g_last)); gopen_ = false; }
    if (!gopen_) { g_start = t; gopen_ = true; }
    write_ms(ms_de(t), reg, val);
    g_last = t;
}

void poll(uint32_t ahora)
{
    if (gopen_ && ahora - g_last > g_gap) { flush(ms_de(g_last)); gopen_ = false; }
}

void finish(uint32_t t_ms)
{
    if (gopen_) { flush(ms_de(g_last)); gopen_ = false; }
    flush(t_ms);
    for (int c = 0; c < 9; c++) if (sound_[c].on) stop(c, t_ms);
}

uint32_t notas(void) { return g_notas; }

}
