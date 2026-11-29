/* midi_pag.c — la pagina MIDI del panel F12 (17/11/2026, MIDI 2): ENTRADA (Apagado / Interfaz MIDI / MIDI-PAC), SONIDO (MT-32 / CM-32L / General MIDI / OPL4) y VOLUMEN.
 * Se abre con M desde la pagina de informacion; flechas arriba / abajo eligen la fila, izquierda / derecha cambian el valor (lo guarda la QSPI, qspi_cfg.c), R hace el reset
 * MIDI, F busca otra vez las ROM de /MT32/ y el .sf2 de /MIDI/, ESC vuelve. Lo que no se puede (sin ROM, sin .sf2, sin YRW801, PL sin MIDI 2) no se ofrece: las flechas lo saltan.
 * Dibuja sobre una pagina en memoria (osd_dib.c); el companion (osd.c) la manda al iosys. */
#ifndef MIDI_HOST
#include "xil_types.h"
#endif
#include "osd.h"
#include "midi.h"
#include "midi_if.h"

static int fila;                                                /* 0 entrada, 1 sonido, 2 volumen */
extern int cfg_midi_vol(void);

void midi_pag_abre(void) { fila = 0; }

static const char *nom_entrada(int e)
{
    return e == C1_IN_OFF ? T("Apagado", "Off") : e == C1_IN_PAC ? "MIDI-PAC" : T("Interfaz MIDI", "MIDI interface");
}
static const char *nom_sonido(int s)
{
    return s == C1_SND_MT32 ? "MT-32" : s == C1_SND_CM32L ? "CM-32L" : s == C1_SND_GM ? "General MIDI" : s == C1_SND_OPL4 ? "OPL4" : T("el primero que haya", "first available");
}

/* el sonido que "esta elegido": con "el primero disponible" es el que suena (o el primero de los disponibles) */
static int sonido_actual(const midi_info_t *mi)
{
    int s = mi->sonido;
    if (s <= C1_SND_OPL4) return s;
    for (int k = 0; k < 4; k++) if (mi->disp & (1U << k)) return k;
    return C1_SND_MT32;
}

static void cambia_sonido(int dir)
{
    midi_info_t mi;
    int s, k;
    midi_info(&mi);
    s = sonido_actual(&mi);
    for (k = 0; k < 4; k++) {
        s = (s + (dir > 0 ? 1 : 3)) & 3;
        if (mi.disp & (1U << s)) { midi_pon_sonido(s); return; }
    }
}

static void cambia_entrada(int dir)
{
    int e = midi_entrada(), n = 3, k;
    midi_info_t mi;
    midi_info(&mi);
    for (k = 0; k < n; k++) {
        e = (e + (dir > 0 ? 1 : 2)) % 3;
        if (e == C1_IN_PAC && !mi.pac_ok) continue;
        midi_pon_entrada(e);
        return;
    }
}

static int celda(osd_pag p, int y, int sel, const char *valor, u8 tinta, int con_flechas)     /* "◄ valor ►" resaltado si la fila esta elegida; devuelve la columna siguiente */
{
    u8 fondo = sel ? C_MARINO : C_NOCHE;
    int x = 2;
    osd_rellena(p, 1, y, OSD_ANCHO - 2, 1, OSD_A(fondo, C_BLANCO), ' ');
    if (con_flechas) osd_car(p, 2, y, OSD_A(fondo, sel ? C_AMARILLO : C_GRIS_OSC), G_TRI_IZQ);
    x = osd_txt(p, 4, y, OSD_A(fondo, tinta), valor);
    if (con_flechas) osd_car(p, x + 1, y, OSD_A(fondo, sel ? C_AMARILLO : C_GRIS_OSC), G_TRI_DER);
    return x;
}

void midi_pagina(osd_pag p)
{
    midi_info_t mi;
    char b[24], *q;
    int x, est;
    const int ent = midi_entrada();
    midi_info(&mi);
    est = mi.estado;
    osd_limpia(p, OSD_A(C_NOCHE, C_BLANCO));
    osd_cabecera(p, G_CHIP, "MIDI", est == MIDI_ACTIVO ? T("activo", "active") : est == MIDI_APAGADO ? T("apagado", "off") : est == MIDI_CARGANDO ? T("cargando…", "loading…") : "");

    osd_txt(p, 2, 3, OSD_A(C_NOCHE, C_GRIS), T("Entrada", "Input"));
    celda(p, 4, fila == 0, nom_entrada(ent), ent == C1_IN_OFF ? C_GRIS_CL : C_VERDE, 1);
    if (ent == C1_IN_PAC) osd_txt(p, 2, 5, OSD_A(C_NOCHE, C_GRIS), T("el MSX-MUSIC (OPLL) pasa a MIDI", "MSX-MUSIC (OPLL) is turned into MIDI"));
    else if (ent == C1_IN_MIDI) osd_txt(p, 2, 5, OSD_A(C_NOCHE, C_GRIS), T("MC6850 y MSX-MIDI del MSX", "MSX's MC6850 and MSX-MIDI"));

    osd_txt(p, 2, 7, OSD_A(C_NOCHE, C_GRIS), T("Sonido", "Sound"));
    {
        int s = sonido_actual(&mi);
        const char *v = nom_sonido(mi.sonido <= C1_SND_OPL4 ? mi.sonido : s);
        if (mi.disp == 0U) { celda(p, 8, fila == 1, T("nada disponible", "none available"), C_ROJO, 0); }
        else celda(p, 8, fila == 1, v, C_VERDE, 1);
        if (est == MIDI_ACTIVO && mi.corto[0]) osd_txt(p, 2, 9, OSD_A(C_NOCHE, C_GRIS), mi.corto);
    }

    osd_txt(p, 2, 11, OSD_A(C_NOCHE, C_GRIS), T("Volumen", "Volume"));
    {
        u8 fondo = fila == 2 ? C_MARINO : C_NOCHE;
        int v = cfg_midi_vol();
        osd_rellena(p, 1, 12, OSD_ANCHO - 2, 1, OSD_A(fondo, C_BLANCO), ' ');
        osd_car(p, 2, 12, OSD_A(fondo, fila == 2 ? C_AMARILLO : C_GRIS_OSC), G_TRI_IZQ);
        osd_barra(p, 4, 12, 12, fondo, C_VERDE, C_GRIS_OSC, (u32)v, 8U);
        q = osd_num(b, (u32)v); q[0] = '/'; q[1] = '8'; q[2] = 0;
        x = osd_txt(p, 17, 12, OSD_A(fondo, C_BLANCO), b);
        osd_car(p, x + 1, 12, OSD_A(fondo, fila == 2 ? C_AMARILLO : C_GRIS_OSC), G_TRI_DER);
        if (mi.sonido == C1_SND_OPL4 && est == MIDI_ACTIVO) osd_txt(p, 2, 13, OSD_A(C_NOCHE, C_GRIS), T("el OPL4 sale por su fila del mezclador", "OPL4 uses its mixer row"));
    }

    if (est == MIDI_ACTIVO) {                                           /* medida: carga media y del 1 % peor, voces; con MIDI-PAC las escrituras del OPLL */
        x = osd_txt(p, 2, 15, OSD_A(C_NOCHE, C_GRIS), T("carga ", "load "));
        if (mi.sonido == C1_SND_OPL4) {
            osd_num(b, mi.o4_aplic); x = osd_txt(p, x, 15, OSD_A(C_NOCHE, C_BLANCO), b);
            x = osd_txt(p, x, 15, OSD_A(C_NOCHE, C_GRIS), T(" parejas OPL4", " OPL4 writes"));
            if (mi.o4_rech) { osd_num(b, mi.o4_rech); x = osd_txt(p, x + 1, 15, OSD_A(C_NOCHE, C_AMARILLO), b); osd_txt(p, x, 15, OSD_A(C_NOCHE, C_AMARILLO), T(" rech.", " rej.")); }
        } else {
            u32 c = mi.carga_x10 / 10U, c99 = mi.p99_x10 / 10U;
            osd_num(b, c); x = osd_txt(p, x, 15, OSD_A(C_NOCHE, c < 70U ? C_BLANCO : c < 90U ? C_AMARILLO : C_ROJO), b);
            x = osd_txt(p, x, 15, OSD_A(C_NOCHE, C_GRIS), " % · p99 ");
            osd_num(b, c99); x = osd_txt(p, x, 15, OSD_A(C_NOCHE, c99 < 90U ? C_BLANCO : C_ROJO), b);
            x = osd_txt(p, x, 15, OSD_A(C_NOCHE, C_GRIS), T(" % · voces ", " % · voices "));
            osd_num(b, mi.parciales); osd_txt(p, x, 15, OSD_A(C_NOCHE, C_BLANCO), b);
            if (mi.over) { x = osd_txt(p, 2, 16, OSD_A(C_NOCHE, C_ROJO), T("fuera de plazo: ", "late blocks: ")); osd_num(b, mi.over); osd_txt(p, x, 16, OSD_A(C_NOCHE, C_ROJO), b); }
        }
        if (ent == C1_IN_PAC) {
            x = osd_txt(p, 2, 17, OSD_A(C_NOCHE, C_GRIS), "OPLL ");
            osd_num(b, mi.opll); x = osd_txt(p, x, 17, OSD_A(C_NOCHE, C_BLANCO), b);
            x = osd_txt(p, x, 17, OSD_A(C_NOCHE, C_GRIS), T(" escrituras · notas ", " writes · notes "));
            osd_num(b, mi.pac_notas); osd_txt(p, x, 17, OSD_A(C_NOCHE, C_BLANCO), b);
        } else if (ent == C1_IN_MIDI) {
            x = osd_txt(p, 2, 17, OSD_A(C_NOCHE, C_GRIS), T("bytes MIDI ", "MIDI bytes "));
            osd_num(b, mi.bytes); osd_txt(p, x, 17, OSD_A(C_NOCHE, C_BLANCO), b);
        }
    } else if (est == MIDI_ERROR) {
        static const char *const por_es[] = { "", "no arranca", "no da señales", "el motor no abre", "excepción " };
        static const char *const por_en[] = { "", "does not start", "no heartbeat", "engine failed", "exception " };
        x = osd_txt(p, 2, 15, OSD_A(C_NOCHE, C_ROJO), T("error del núcleo 1", "core 1 error"));
        if (mi.err >= 1 && mi.err <= 4) {
            x = osd_txt(p, x, 15, OSD_A(C_NOCHE, C_ROJO), ": ");
            x = osd_txt(p, x, 15, OSD_A(C_NOCHE, C_ROJO), T(por_es[mi.err], por_en[mi.err]));
            if (mi.err == 4) {
                static const char hx[] = "0123456789ABCDEF";
                char h[24]; int k = 0;
                h[k++] = (char)('0' + (mi.exc_n % 10U));
                h[k++] = ' '; for (int s = 28; s >= 0; s -= 4) h[k++] = hx[(mi.exc_lr >> s) & 15U];
                h[k++] = ' '; for (int s = 28; s >= 0; s -= 4) h[k++] = hx[(mi.exc_far >> s) & 15U];
                h[k] = 0;
                osd_txt(p, 2, 16, OSD_A(C_NOCHE, C_ROJO), h);
            }
        }
    }
    else if (est == MIDI_SIN_ROM) osd_txt(p, 2, 15, OSD_A(C_NOCHE, C_AMARILLO), T("no hay nada que tocar", "nothing to play"));

    /* donde van los ficheros del usuario */
    osd_txt(p, 2, 19, OSD_A(C_NOCHE, C_GRIS_OSC), T("ROM Roland: /MT32/", "Roland ROMs: /MT32/"));
    osd_car(p, 24, 19, OSD_A(C_NOCHE, mi.roms ? C_VERDE : C_GRIS_OSC), mi.roms ? G_OK : G_NO);
    osd_txt(p, 2, 20, OSD_A(C_NOCHE, C_GRIS_OSC), "SoundFont: /MIDI/*.sf2");
    osd_car(p, 24, 20, OSD_A(C_NOCHE, mi.sf2 ? C_VERDE : C_GRIS_OSC), mi.sf2 ? G_OK : G_NO);
    if (!mi.pac_ok) osd_txt(p, 2, 21, OSD_A(C_NOCHE, C_GRIS_OSC), T("MIDI-PAC y OPL4: PL con MIDI 2", "MIDI-PAC and OPL4: MIDI 2 PL"));

    x = osd_boton(p, 1, 23, C_NOCHE, C_AMARILLO, "▲▼", T("Fila", "Row"));
    osd_boton(p, x, 23, C_NOCHE, C_AMARILLO, "←→", T("Cambiar", "Change"));
    x = osd_boton(p, 1, 24, C_NOCHE, C_AMARILLO, "R", T("Reset MIDI", "MIDI reset"));
    osd_boton(p, x, 24, C_NOCHE, C_AMARILLO, "F", T("Buscar ROM/sf2", "Find ROM/sf2"));
    osd_boton(p, 1, 25, C_NOCHE, C_GRIS_CL, "ESC", T("Volver", "Back"));
}

void midi_pag_tecla(u8 u)
{
    const int dir = (u == 0x4Fu || u == 0x57u || u == 0x28u) ? 1 : (u == 0x50u || u == 0x56u) ? -1 : 0;
    if (u == 0x52u) { if (fila > 0) fila--; }                       /* flecha arriba */
    else if (u == 0x51u) { if (fila < 2) fila++; }                  /* flecha abajo */
    else if (dir) {
        if (fila == 0) cambia_entrada(dir);
        else if (fila == 1) cambia_sonido(dir);
        else midi_vol_cambia(dir);
    }
    else if (u == 0x15u) midi_tecla();                              /* R: reset MIDI (con el motor activo; si no, otra busqueda) */
    else if (u == 0x09u) midi_busca();                              /* F */
}
