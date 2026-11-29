/* midi_opl4.cpp — motor OPL4 (ver midi_opl4.h). Mapa de registros de la parte de ondas del YMF278B (por canal c = 0..23):
 *   08h+c  numero de onda, 8 bits bajos          20h+c  [7:1] F-number bajo (7 bits), [0] bit 8 del numero de onda
 *   38h+c  [7:4] octava (con signo), [3] pseudo-reverb, [2:0] F-number alto
 *   50h+c  [7:1] TL (nivel total, pasos de 0,375 dB), [0] LD (1 = el nivel se aplica de golpe, 0 = se interpola)
 *   68h+c  [7] key on, [6] damp, [5] reset del LFO, [4] CH, [3:0] panoramica (1-7 = hacia la derecha, 9-15 = hacia la izquierda)
 *   80h+c  LFO / vibrato   98h+c  AR / D1R   B0h+c  DL / D2R   C8h+c  correccion de ritmo / RR   E0h+c  AM
 * La altura y los registros de envolvente de cada region salen de opl4_tab.h (ALSA); la altura sigue snd_opl4_update_pitch de ALSA:
 *   pitch = ((nota - 60) << 7) * key_scaling / 100 + (60 << 7) + pitch_offset (+ bend)  [1/128 de semitono];  octava = pitch / 0x600 - 8;
 *   fnum = 1024 * (2 ^ ((pitch % 0x600) / 0x600) - 1).  En la bateria la nota es siempre 60. */
#include <math.h>
#include <string.h>
#include "midi_opl4.h"
#include "opl4_tab.h"

namespace {

enum { NVOCES = 24, NCAN = 16 };

struct Voz {
    bool on;                             /* ocupada */
    bool tecla;                          /* tecla pulsada (key on enviado y sin note off) */
    bool sost;                           /* note off recibido con el pedal pulsado: espera al pedal */
    uint8_t canal, nota, vel;
    uint32_t edad;
    const opl4_reg_t *r;
};
struct Can {
    uint8_t prog, vol, expr, pan;        /* CC7, CC11, CC10 (0-127) */
    bool pedal;
    int bend;                            /* 0..16383, 8192 = centro */
    uint8_t rango;                       /* rango del bend en semitonos (RPN 0), 2 por defecto */
    uint16_t rpn;
    uint8_t d_msb;
};

opl4::salida_t g_sal;
Voz voz_[NVOCES];
Can can_[NCAN];
uint8_t base_, nv_;                      /* primer canal OPL4 y cuantos */
uint32_t g_edad, g_escr;
uint8_t att_[128];                       /* atenuacion (pasos de 0,375 dB) de la curva de volumen GM: -40 log10(v/127) dB */

/* analizador MIDI */
uint8_t p_estado, p_n, p_d[2];
bool p_sysex;

void w(uint8_t reg, uint8_t dat) { if (g_sal && g_sal(reg, dat)) g_escr++; }

int pan_de(const Voz &v)
{
    int p = v.r->pan + ((int)can_[v.canal].pan - 64) * 7 / 64;
    return p < -7 ? -7 : p > 7 ? 7 : p;
}
uint8_t pan_reg(int p) { return (uint8_t)(p >= 0 ? p : 16 + p); }

int tl_de(const Voz &v)
{
    const Can &c = can_[v.canal];
    /* 18/11/2026: la formula de ALSA (snd_opl4_update_volume): volume_factor ESCALA lo que queda por encima de la atenuacion y luego +8 pasos
     * (volume_boost). Antes se sumaba (255 - vfac) como atenuacion fija: con vfac = 200 eran ~20 dB de mas y en la placa el OPL4 casi no se oia */
    int a = v.r->tattn + att_[c.vol] + att_[c.expr] + att_[v.vel];
    if (a > 0x7F) a = 0x7F;
    a = 0x7F - (0x7F - a) * v.r->vfac / 0xFE - 8;
    return a < 0 ? 0 : a > 0x7E ? 0x7E : a;
}

void pitch_de(const Voz &v, int &oct, int &fnum)
{
    const Can &c = can_[v.canal];
    int nota = v.canal == 9 ? 60 : v.nota;
    int pitch = ((nota - 60) << 7) * v.r->kscale / 100 + (60 << 7) + v.r->pitch;
    pitch += (c.bend - 8192) * c.rango * 128 / 8192;
    if (pitch < 0) pitch = 0;
    oct = pitch / 0x600 - 8;
    fnum = (int)(1024.0f * (exp2f((float)(pitch % 0x600) / 0x600) - 1.0f));
    if (fnum > 1023) fnum = 1023;
    if (oct > 7) { oct = 7; fnum = 1023; }
    if (oct < -8) { oct = -8; fnum = 0; }
}

void escribe_pitch(const Voz &v, uint8_t ch, bool con_onda)
{
    int oct, fnum;
    pitch_de(v, oct, fnum);
    if (con_onda) w((uint8_t)(0x08 + ch), (uint8_t)(v.r->tone & 0xFF));
    w((uint8_t)(0x20 + ch), (uint8_t)(((fnum & 0x7F) << 1) | ((v.r->tone >> 8) & 1)));
    w((uint8_t)(0x38 + ch), (uint8_t)(((oct & 15) << 4) | ((fnum >> 7) & 7)));
}

void suelta(Voz &v)                                    /* key off */
{
    uint8_t ch = (uint8_t)(base_ + (&v - voz_));
    w((uint8_t)(0x68 + ch), pan_reg(pan_de(v)));
    v.tecla = false; v.sost = false;
}

Voz *elige(void)                                        /* libre; si no, la que lleva mas tiempo soltada; si no, la mas antigua */
{
    Voz *mejor = 0;
    for (uint8_t i = 0; i < nv_; i++) if (!voz_[i].on) return &voz_[i];
    for (uint8_t i = 0; i < nv_; i++) if (!voz_[i].tecla && !voz_[i].sost && (!mejor || voz_[i].edad < mejor->edad)) mejor = &voz_[i];
    if (mejor) return mejor;
    for (uint8_t i = 0; i < nv_; i++) if (!mejor || voz_[i].edad < mejor->edad) mejor = &voz_[i];
    return mejor;
}

void nota_on(uint8_t canal, uint8_t nota, uint8_t vel)
{
    const Can &c = can_[canal];
    const uint8_t prog = canal == 9 ? 128 : c.prog;
    const uint32_t ini = OPL4_PROG[prog].ini, n = OPL4_PROG[prog].n;
    for (uint32_t k = 0; k < n; k++) {
        const opl4_reg_t *r = &OPL4_REG[ini + k];
        if (nota < r->kmin || nota > r->kmax) continue;
        Voz *v = elige();
        if (!v) return;
        uint8_t ch = (uint8_t)(base_ + (v - voz_));
        if (v->on && v->tecla) suelta(*v);                          /* robada con la tecla pulsada: key off antes de cambiar la onda */
        v->on = true; v->tecla = true; v->sost = false; v->canal = canal; v->nota = nota; v->vel = vel; v->edad = ++g_edad; v->r = r;
        escribe_pitch(*v, ch, true);                                /* onda, F-number y octava primero (la carga de la cabecera tarda ~24 us) */
        w((uint8_t)(0x50 + ch), (uint8_t)((tl_de(*v) << 1) | 1));
        w((uint8_t)(0x68 + ch), pan_reg(pan_de(*v)));                  /* panoramica (tecla fuera): ademas deja pasar ~28 us desde la onda antes de los registros que la carga de la cabecera de la onda pisa */
        w((uint8_t)(0x98 + ch), r->ad);
        w((uint8_t)(0xB0 + ch), r->ld);
        w((uint8_t)(0xC8 + ch), r->rr);
        w((uint8_t)(0xE0 + ch), r->am);
        w((uint8_t)(0x80 + ch), r->lfo);
        w((uint8_t)(0x68 + ch), (uint8_t)(0x80 | pan_reg(pan_de(*v))));   /* panoramica y key on, lo ultimo */
    }
}

void nota_off(uint8_t canal, uint8_t nota)
{
    for (uint8_t i = 0; i < nv_; i++) {
        Voz &v = voz_[i];
        if (!v.on || !v.tecla || v.canal != canal || v.nota != nota) continue;
        if (can_[canal].pedal) v.sost = true, v.tecla = false;
        else suelta(v);
    }
}

void todas_fuera(int canal)                                 /* canal < 0: todos */
{
    for (uint8_t i = 0; i < nv_; i++) if (voz_[i].on && (canal < 0 || voz_[i].canal == canal) && (voz_[i].tecla || voz_[i].sost)) suelta(voz_[i]);
}

void actualiza_nivel(uint8_t canal)
{
    for (uint8_t i = 0; i < nv_; i++) if (voz_[i].on && voz_[i].canal == canal && (voz_[i].tecla || voz_[i].sost))
        w((uint8_t)(0x50 + base_ + i), (uint8_t)(tl_de(voz_[i]) << 1));      /* LD = 0: el PL interpola */
}
void actualiza_pitch(uint8_t canal)
{
    for (uint8_t i = 0; i < nv_; i++) if (voz_[i].on && voz_[i].canal == canal && (voz_[i].tecla || voz_[i].sost)) escribe_pitch(voz_[i], (uint8_t)(base_ + i), false);
}
void actualiza_pan(uint8_t canal)
{
    for (uint8_t i = 0; i < nv_; i++) if (voz_[i].on && voz_[i].canal == canal && (voz_[i].tecla || voz_[i].sost))
        w((uint8_t)(0x68 + base_ + i), (uint8_t)((voz_[i].tecla ? 0x80 : 0) | pan_reg(pan_de(voz_[i]))));
}

void inicia_canal(uint8_t i)
{
    can_[i].prog = 0; can_[i].vol = 100; can_[i].expr = 127; can_[i].pan = 64; can_[i].pedal = false;
    can_[i].bend = 8192; can_[i].rango = 2; can_[i].rpn = 0x3FFF; can_[i].d_msb = 0;
}

void control(uint8_t canal, uint8_t cc, uint8_t v)
{
    Can &c = can_[canal];
    switch (cc) {
    case 7:  c.vol = v; actualiza_nivel(canal); break;
    case 11: c.expr = v; actualiza_nivel(canal); break;
    case 10: c.pan = v; actualiza_pan(canal); break;
    case 64:
        c.pedal = v >= 64;
        if (!c.pedal) for (uint8_t i = 0; i < nv_; i++) if (voz_[i].on && voz_[i].canal == canal && voz_[i].sost) suelta(voz_[i]);
        break;
    case 101: c.rpn = (uint16_t)((c.rpn == 0x3FFF ? 0 : c.rpn) & 0x7F) | (uint16_t)(v << 7); break;
    case 100: c.rpn = (uint16_t)(((c.rpn == 0x3FFF ? 0 : c.rpn) & 0x3F80) | v); break;
    case 6:   if (c.rpn == 0) { c.rango = v; actualiza_pitch(canal); } break;       /* RPN 0: rango del pitch bend, en semitonos */
    case 120: case 123: todas_fuera(canal); break;
    case 121:
        c.vol = 100; c.expr = 127; c.pan = 64; c.pedal = false; c.bend = 8192; c.rango = 2; c.rpn = 0x3FFF;
        break;
    default: break;
    }
}

void despacha(uint8_t st, uint8_t d1, uint8_t d2)
{
    uint8_t ch = st & 15u;
    switch (st & 0xF0u) {
    case 0x80: nota_off(ch, d1); break;
    case 0x90: if (d2) nota_on(ch, d1, d2); else nota_off(ch, d1); break;
    case 0xB0: control(ch, d1, d2); break;
    case 0xC0: can_[ch].prog = d1 & 127u; break;
    case 0xE0: can_[ch].bend = (int)d1 | ((int)d2 << 7); actualiza_pitch(ch); break;
    default: break;
    }
}

}

namespace opl4 {

void salida(salida_t f) { g_sal = f; }

void abrir(bool todos24)
{
    base_ = todos24 ? 0 : 8; nv_ = (uint8_t)(NVOCES - base_);
    for (int v = 0; v < 128; v++) att_[v] = (uint8_t)(v == 0 ? 126 : lrintf(-106.667f * log10f(v / 127.0f)));
    memset(voz_, 0, sizeof voz_);
    for (uint8_t i = 0; i < NCAN; i++) inicia_canal(i);
    g_edad = 0; g_escr = 0; p_estado = 0; p_n = 0; p_sysex = false;
    for (uint8_t i = 0; i < nv_; i++) w((uint8_t)(0x68 + base_ + i), 0);       /* teclas fuera: las voces del ARM empiezan en silencio */
}

void cerrar(void)
{
    todas_fuera(-1);
    for (uint8_t i = 0; i < nv_; i++) voz_[i].on = false;
}

void alimenta_byte(uint8_t c)
{
    if (c >= 0xF8) return;
    if (c == 0xF0) { p_sysex = true; p_estado = 0; p_n = 0; return; }
    if (c == 0xF7) { p_sysex = false; return; }
    if (c & 0x80u) { p_sysex = false; if (c >= 0xF1) { p_estado = 0; p_n = 0; return; } p_estado = c; p_n = 0; return; }
    if (p_sysex || !p_estado) return;
    p_d[p_n++] = c;
    uint8_t need = ((p_estado & 0xF0u) == 0xC0u || (p_estado & 0xF0u) == 0xD0u) ? 1 : 2;
    if (p_n >= need) { despacha(p_estado, p_d[0], need == 2 ? p_d[1] : 0); p_n = 0; }
}

void reset_midi(void)
{
    todas_fuera(-1);
    for (uint8_t i = 0; i < NCAN; i++) inicia_canal(i);
}

uint32_t voces(void)
{
    uint32_t n = 0;
    for (uint8_t i = 0; i < nv_; i++) if (voz_[i].on && (voz_[i].tecla || voz_[i].sost)) n++;
    return n;
}

uint32_t escritas(void) { return g_escr; }

}
