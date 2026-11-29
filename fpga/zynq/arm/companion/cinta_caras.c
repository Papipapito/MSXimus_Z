/* cinta_caras.c — MULTICARGA de las cintas del MSX (22/11/2026).
 *
 * Muchos juegos de cinta vienen en varios ficheros, uno por cara: "Norte y Sur 1A.tsx", "1B", "2A", "2B"; o "A1 A2 B1 B2"; o los de TOSEC
 * "(Side A)" / "(Part 1 of 2)". Con un disco basta con cambiarlo; con la cinta, el juego ya corre y el menu no esta. Aqui:
 *
 *  1. Al lanzar una cinta (tape_start -> tape_caras_busca) se lista la carpeta (.TSX y .CAS) y se juntan los ficheros del MISMO JUEGO: los que
 *     tienen el mismo nombre quitando lo que marca la cara (clave()). Ordenados por nombre: 1A 1B 2A 2B, A1 A2 B1 B2, Side A / Side B.
 *  2. Cuando el juego pide un bloque mas alla del final de la cara (TAPION atrapada, tape.c), la cinta pasa sola a la cara siguiente (la
 *     ultima vuelve a la primera): es "darle la vuelta a la cinta". Si el juego busca un fichero por su nombre (los cargadores de la BIOS),
 *     se salta lo que no es y en rapida eso no tarda nada, asi que encuentra la cara que quiere aunque no sea la siguiente.
 *  3. Para lo demas (cargadores propios que no miran el nombre, o la velocidad normal), el panel F12 abre la pagina de la cinta: las caras,
 *     la que esta puesta y el bloque por el que va; Intro pone la elegida (desde el principio) y cierra el panel; R rebobina; 1-9 ponen la cara
 *     por su numero.
 *
 * Solo con el perfil MSX (con el ZX y el CPC la cinta es suya). */
#include <stdint.h>
#include "xil_types.h"
#include "log.h"
#include "osd.h"
#include "zx.h"                                          /* fatx_ent, ZX_NOM, ZX_MAX_ENT, ZX_IR_INFO / ZX_CERRAR */
#include "cinta_caras.h"

extern int  fatx_lista_x(u32 dir_clus, fatx_ent *out, int max, int *total, int modo);   /* wavegame.c (modo 3: .TSX/.CAS) */
extern int  tape_fat_locate(u32 part, u32 dir_clus, u32 file, u32 *size, char *ext3);  /* wavegame.c: tambien monta la particion */
extern int  tape_cambia(u32 first, u32 size);                                           /* tape.c */
extern void tape_rebobina(void);
extern int  tape_msx_puesta(void);
extern int  tape_msx_rapida(void);
extern void tape_msx_pos(u32 *bloque, u32 *total);
extern u32  tusb_time_millis_api(void);
extern void osd_cierra(void);

#define CARAS_MAX   12
#define LISTA_Y     4
#define LISTA_N     12
#define ANCHO_NOM   (OSD_ANCHO - 6)

static fatx_ent lista[ZX_MAX_ENT];                       /* la carpeta (solo al lanzar una cinta) */
static struct { char nom[ZX_NOM]; u32 clus, size; } caras[CARAS_MAX];
static int  n_caras, cara_act, sel, top;
static u32  c_part, c_dir;
static const char *aviso_txt;
static u8   aviso_ok;
static u32  sig_ult, mq_t0;

/* ---------------------------------------------------------------- la clave: el nombre sin lo que marca la cara */
static char minus(char c) { return (c >= 'A' && c <= 'Z') ? (char)(c + 32) : c; }
static int  alnum(char c) { return (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9'); }
static int  digito(char c) { return c >= '0' && c <= '9'; }
static int  letra_cara(char c) { return c >= 'a' && c <= 'd'; }
static int  igual(const char *a, const char *b) { while (*a && *a == *b) { a++; b++; } return *a == *b; }

/* palabras que anuncian la cara: se quitan, y con ellas lo corto que las sigue ("side b", "part 1 of 2", "cara 2", "cinta 1") */
static int palabra_cara(const char *t)
{
    static const char *const p[] = { "side", "cara", "lado", "part", "parte", "tape", "cinta", "cassette", "casete", "of", "de", "load", "carga", 0 };
    for (int i = 0; p[i]; i++) if (igual(t, p[i])) return 1;
    return 0;
}
/* las que abren un parentesis de cara (no "of" ni "de": "(de)" es el aleman en TOSEC) */
static int palabra_fuerte(const char *t)
{
    static const char *const p[] = { "side", "cara", "lado", "part", "parte", "tape", "cinta", "cassette", "casete", "load", "carga", 0 };
    for (int i = 0; p[i]; i++) if (igual(t, p[i])) return 1;
    return 0;
}
/* lo que por si solo marca la cara: "1a", "a1", "b", "2b"... (una letra de la a a la d, sola o pegada a una cifra) */
static int marca_cara(const char *t, int n)
{
    if (n == 1) return letra_cara(t[0]);
    if (n == 2) return (digito(t[0]) && letra_cara(t[1])) || (letra_cara(t[0]) && digito(t[1]));
    return 0;
}

/* nombre -> clave (en minusculas, sin la extension, las palabras separadas por un espacio). Lo que va entre corchetes se deja tal cual: en
 * TOSEC son las marcas de la copia ([a] = otra version, [!] = buena), no la cara, y dos copias distintas no son dos caras. La extension
 * cuenta (el .CAS y el .TSX del mismo juego no son dos caras). */
static void clave(const char *nom, char *out, u32 cap)
{
    char b[ZX_NOM], tok[ZX_NOM];
    int n = 0, i, fin, corch = 0, saltar = 0, o = 0;
    const char *ext = 0;
    for (i = 0; nom[i] && i < ZX_NOM - 1; i++) { b[i] = minus(nom[i]); if (nom[i] == '.') ext = nom + i; }
    b[i] = 0;
    fin = ext ? (int)(ext - nom) : i;
    while (n < fin) {
        int t = 0, en_corch;
        if (b[n] == '(' && !corch) {                                            /* "(Tape 1A Programa Principal...)": el grupo entero, */
            int m = n + 1;                                                      /* que en TOSEC lleva el titulo de cada cara detras */
            while (m < fin && !alnum(b[m])) m++;
            while (m < fin && alnum(b[m]) && t < ZX_NOM - 1) tok[t++] = b[m++];
            tok[t] = 0;
            if (palabra_fuerte(tok)) { while (n < fin && b[n] != ')') n++; continue; }   /* (sin cerrar = cortado: hasta el final) */
            t = 0;
        }
        if (b[n] == '[') corch++;
        if (b[n] == ']' && corch) corch--;
        if (!alnum(b[n])) { n++; continue; }
        en_corch = corch > 0;
        while (n < fin && alnum(b[n]) && t < ZX_NOM - 1) tok[t++] = b[n++];
        tok[t] = 0;
        if (!en_corch) {
            if (palabra_cara(tok)) { saltar = 2; continue; }                    /* "side" y hasta dos cortas detras ("1 of 2" lo come "of") */
            if (saltar && t <= 2) { saltar--; continue; }
            saltar = 0;
            if (marca_cara(tok, t)) continue;
            if (n >= fin && t > 2 && ((digito(tok[t - 2]) && letra_cara(tok[t - 1])) || (letra_cara(tok[t - 2]) && digito(tok[t - 1])))
                && !digito(tok[t - 3]))
                t -= 2;                                                         /* "nortesur1a": la marca pegada al final */
        }
        if (o && (u32)o + 1U < cap) out[o++] = ' ';
        for (i = 0; i < t && (u32)o + 1U < cap; i++) out[o++] = tok[i];
    }
    if (ext) for (i = 0; ext[i] && (u32)o + 1U < cap; i++) out[o++] = minus(ext[i]);
    out[o] = 0;
}

static int cmp_nom(const char *a, const char *b)
{
    while (*a && minus(*a) == minus(*b)) { a++; b++; }
    return (int)(u8)minus(*a) - (int)(u8)minus(*b);
}

/* ---------------------------------------------------------------- tape.c */
void tape_caras_busca(u32 part, u32 dir, u32 file)
{
    char k0[ZX_NOM + 8], k[ZX_NOM + 8];
    int total = 0, n, i, j, yo = -1;
    n_caras = 0; cara_act = 0; sel = 0; top = 0; aviso_txt = 0;
    c_part = part; c_dir = dir;
    n = fatx_lista_x(dir, lista, ZX_MAX_ENT, &total, 3);
    for (i = 0; i < n; i++) if (!lista[i].dir && lista[i].clus == file) { yo = i; break; }
    if (yo < 0) { log_str("tp: caras: no encuentro el fichero en la carpeta\n"); return; }
    clave(lista[yo].nom, k0, sizeof k0);
    for (i = 0; i < n && n_caras < CARAS_MAX; i++) {
        if (lista[i].dir) continue;
        if (i != yo) { clave(lista[i].nom, k, sizeof k); if (!igual(k, k0)) continue; }
        for (j = 0; j < ZX_NOM && lista[i].nom[j]; j++) caras[n_caras].nom[j] = lista[i].nom[j];
        caras[n_caras].nom[j] = 0;
        caras[n_caras].clus = lista[i].clus; caras[n_caras].size = lista[i].size;
        n_caras++;
    }
    for (i = 1; i < n_caras; i++)                                               /* por nombre (insercion: son pocas) */
        for (j = i; j > 0 && cmp_nom(caras[j - 1].nom, caras[j].nom) > 0; j--) {
            __typeof__(caras[0]) t = caras[j]; caras[j] = caras[j - 1]; caras[j - 1] = t;
        }
    for (i = 0; i < n_caras; i++) if (caras[i].clus == file) cara_act = i;
    sel = cara_act;
    log_str("tp: caras: "); log_dec((u32)n_caras); log_str(" (clave \""); log_str(k0); log_str("\")\n");
    if (n_caras > 1) for (i = 0; i < n_caras; i++) { log_str(i == cara_act ? "  > " : "    "); log_str(caras[i].nom); log_str("\n"); }
}

static int pon_cara(int i)
{
    u32 size = 0; char ext[3];
    if (i < 0 || i >= n_caras) return 0;
    if (!tape_fat_locate(c_part, c_dir, caras[i].clus, &size, ext)) { log_str("tp: caras: no encuentro "); log_str(caras[i].nom); log_str("\n"); return 0; }   /* (vuelve a montar la particion: otro pudo montar otra) */
    if (!tape_cambia(caras[i].clus, size)) return 0;
    cara_act = i; sel = i;
    log_str("tp: cara puesta: "); log_str(caras[i].nom); log_str("\n");
    return 1;
}

/* el final de la cara (TAPION mas alla del ultimo bloque): la siguiente, y de la ultima a la primera. 0 = no hay otra (tape.c rebobina) */
int tape_caras_sig(void)
{
    if (n_caras < 2 || !tape_msx_puesta()) return 0;
    return pon_cara((cara_act + 1) % n_caras);
}

/* ---------------------------------------------------------------- osd.c */
int cinta_caras_hay(void) { return tape_msx_puesta(); }                 /* la pagina tiene sentido (hay una cinta del MSX puesta) */
int cinta_caras_varias(void) { return tape_msx_puesta() && n_caras > 1; }   /* F12 abre directamente la pagina de la cinta */

static void ajusta_vista(void)
{
    if (sel < 0) sel = 0;
    if (sel >= n_caras) sel = n_caras ? n_caras - 1 : 0;
    if (sel < top) top = sel;
    if (sel >= top + LISTA_N) top = sel - LISTA_N + 1;
    mq_t0 = tusb_time_millis_api();
}

void cinta_caras_abre(void) { sel = cara_act; aviso_txt = 0; ajusta_vista(); }

int cinta_caras_tecla(u8 u)
{
    aviso_txt = 0;
    switch (u) {
    case 0x52: sel--; ajusta_vista(); break;                    /* arriba / abajo */
    case 0x51: sel++; ajusta_vista(); break;
    case 0x28: case 0x58:                                       /* Intro: pone la cara elegida (desde el principio) y vuelve al juego */
        if (!n_caras) break;
        if (pon_cara(sel)) return ZX_CERRAR;
        aviso_txt = T("No se pudo leer la cara", "Couldn't read that side"); aviso_ok = 0;
        break;
    case 0x15: case 0x13:                                       /* R (y P, como en el ZX y el CPC): rebobina la cara puesta */
        tape_rebobina(); aviso_txt = T("Cinta rebobinada", "Tape rewound"); aviso_ok = 1;
        break;
    case 0x0C: return ZX_IR_INFO;                               /* I: la pagina de informacion */
    case 0x29: return ZX_CERRAR;                                /* Esc */
    default:
        if (u >= 0x1E && u <= 0x26) {                           /* 1-9: la cara por su numero en la lista, y al juego */
            int i = (int)(u - 0x1E);
            if (i < n_caras && pon_cara(i)) return ZX_CERRAR;
        }
        break;
    }
    return ZX_NADA;
}

static int mq_off(int len)                                       /* el nombre elegido se desplaza si no cabe */
{
    int max = len - ANCHO_NOM;
    u32 t, per;
    if (max <= 0) return 0;
    per = 1200U + (u32)max * 250U + 1200U;
    t = (tusb_time_millis_api() - mq_t0) % per;
    if (t < 1200U) return 0;
    t = (t - 1200U) / 250U;
    return t < (u32)max ? (int)t : max;
}
static int len_nom(const char *s) { int n = 0; while (s[n]) n++; return n; }

static u32 firma(void)
{
    u32 b, t, s;
    tape_msx_pos(&b, &t);
    s = b * 2654435761U ^ (t << 20) ^ ((u32)sel << 8) ^ (u32)cara_act ^ ((u32)top << 4) ^ ((u32)n_caras << 12) ^ ((u32)tape_msx_rapida() << 30);
    s ^= (u32)(uintptr_t)aviso_txt;
    if (n_caras) s ^= (u32)mq_off(len_nom(caras[sel].nom)) * 0x85EBCA6BU;
    return s;
}
int cinta_caras_cambio(void) { return firma() != sig_ult; }

void cinta_caras_pagina(osd_pag p)
{
    char b[24], *q;
    u32 bl, tot;
    int k, x;
    osd_limpia(p, OSD_A(C_NOCHE, C_BLANCO));
    osd_cabecera(p, G_CHIP, T("Cinta", "Tape"), n_caras > 1 ? T("varias caras", "multi-side") : "MSX");
    x = osd_txt(p, 1, 2, OSD_A(C_NOCHE, C_CIAN), T("Caras", "Sides"));
    osd_rellena(p, x + 1, 2, OSD_ANCHO - 1 - (x + 1), 1, OSD_A(C_NOCHE, C_GRIS_OSC), G_H);
    if (!n_caras) osd_txt(p, 3, LISTA_Y, OSD_A(C_NOCHE, C_GRIS_OSC), T("(no encuentro la cinta en su carpeta)", "(tape not found in its folder)"));
    for (k = 0; k < LISTA_N; k++) {
        int i = top + k, y = LISTA_Y + k, es_sel, len;
        u8 fondo, tinta;
        if (i >= n_caras) break;
        es_sel = (i == sel);
        fondo = es_sel ? C_AZUL : C_NOCHE;
        tinta = i == cara_act ? C_VERDE : (es_sel ? C_BLANCO : C_GRIS_CL);
        osd_rellena(p, 1, y, OSD_ANCHO - 2, 1, OSD_A(fondo, tinta), ' ');
        if (es_sel) osd_car(p, 1, y, OSD_A(fondo, C_AMARILLO), G_TRI_DER);
        if (i < 9) osd_car(p, 2, y, OSD_A(fondo, C_GRIS), (u8)('1' + i));
        if (i == cara_act) osd_car(p, 3, y, OSD_A(fondo, C_VERDE), G_CIRCULO);
        len = len_nom(caras[i].nom);
        if (es_sel) osd_txt_n(p, 5, y, OSD_A(fondo, tinta), caras[i].nom + mq_off(len), ANCHO_NOM);
        else if (len > ANCHO_NOM) { osd_txt_n(p, 5, y, OSD_A(fondo, tinta), caras[i].nom, ANCHO_NOM - 1); osd_car(p, 5 + ANCHO_NOM - 1, y, OSD_A(fondo, C_GRIS), G_PUNTOS); }
        else osd_txt(p, 5, y, OSD_A(fondo, tinta), caras[i].nom);
    }

    /* la cara puesta */
    x = osd_txt(p, 1, 17, OSD_A(C_NOCHE, C_CIAN), T("Puesta", "Loaded"));
    osd_rellena(p, x + 1, 17, OSD_ANCHO - 1 - (x + 1), 1, OSD_A(C_NOCHE, C_GRIS_OSC), G_H);
    if (n_caras) osd_txt_n(p, 1, 18, OSD_A(C_NOCHE, C_BLANCO), caras[cara_act].nom, OSD_ANCHO - 2);
    tape_msx_pos(&bl, &tot);
    x = osd_pastilla(p, 1, 19, C_NOCHE, tape_msx_rapida() ? C_VERDE : C_CIAN, C_NEGRO, tape_msx_rapida() ? T("rápida", "fast") : T("normal", "normal"));
    osd_barra(p, x + 1, 19, 12, C_NOCHE, C_VERDE, C_GRIS_OSC, bl < tot ? bl : tot, tot ? tot : 1U);
    q = osd_num(b, (bl < tot ? bl : tot)); *q++ = '/'; osd_num(q, tot);
    osd_txt_der(p, OSD_ANCHO - 1, 19, OSD_A(C_NOCHE, C_GRIS), b);

    x = osd_boton(p, 1, 21, C_NOCHE, C_AMARILLO, "Intro", T("Poner", "Load"));
    osd_boton(p, x, 21, C_NOCHE, C_AMARILLO, "1-9", T("Cara", "Side"));
    x = osd_boton(p, 1, 22, C_NOCHE, C_AMARILLO, "R", T("Rebobinar", "Rewind"));
    osd_boton(p, x, 22, C_NOCHE, C_AMARILLO, "I", "Info");
    osd_boton(p, 1, 23, C_NOCHE, C_GRIS_CL, "F12", T("Volver al juego", "Back to game"));
    if (aviso_txt) { osd_car(p, 1, 25, OSD_A(C_NOCHE, aviso_ok ? C_VERDE : C_NARANJA), aviso_ok ? G_OK : G_AVISO); osd_txt(p, 3, 25, OSD_A(C_NOCHE, aviso_ok ? C_BLANCO : C_NARANJA), aviso_txt); }
    if (n_caras > 1) {
        osd_txt(p, 1, 26, OSD_A(C_NOCHE, C_GRIS), T("Al acabar una cara, la cinta", "When a side ends, the tape"));
        osd_txt(p, 1, 27, OSD_A(C_NOCHE, C_GRIS), T("pasa sola a la siguiente.", "moves on to the next one."));
    } else osd_txt(p, 1, 27, OSD_A(C_NOCHE, C_GRIS), T("El MSX está en pausa.", "The MSX is paused."));
    sig_ult = firma();
}
