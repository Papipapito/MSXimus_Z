/* zx.c — perfil ZX SPECTRUM del companion (14/11/2026). La FPGA del perfil convierte la placa en un ZX Spectrum 48K/128K; aqui esta TODA la
 * parte del ARM: detectar el perfil, una pagina del panel F12 con un navegador de la tarjeta SD (.TAP / .TZX) y la secuencia de carga de la cinta.
 *
 *  - Marca del perfil: MBOX+0xCC bit 4 (zx_activo(), en vivo: vale tambien tras cargar un perfil por PCAP o por JTAG). Con cualquier otro perfil
 *    nada de esto se ejecuta.
 *  - Controles de la FPGA: la mitad ALTA de MBOX+0x2C (la baja es de video: qspi_cfg.c y pl_resembra la escriben y se conserva): bit 16 = maquina
 *    (0 = 48K, 1 = 128K, la FPGA lo toma al salir del reset), bits 19:17 = turbo de carga PERMITIDO (N = 6; lo aplica la FPGA: la maquina y el
 *    reproductor suben a xN solo mientras el Spectrum lee la cinta), bit 20 = imagen a 16:9. Los bits se dejan puestos mientras la opcion este activada,
 *    haya cinta o no; cada zx_poll() comprueba que siguen como toca (alguien puede pisarlos) sin tocar los bits que no son nuestros.
 *  - Cinta: tape.c (tape_zx_*): el mismo anillo de pulsos que el MSX, con las pausas del TZX. La FPGA lleva el motor (la cinta solo avanza mientras
 *    el Spectrum la lee: MBOX+0xCC bit 2) y MBOX+0x60 dice si lee (bit 7), si ha leido en los ultimos 3 s (bit 6) y si va a turbo (bit 5).
 *  - Con el panel abierto la maquina esta congelada (y la cinta parada). En el Spectrum no hay Z80 que navegue: la particion (MBR o superfloppy) y las
 *    carpetas las lee wavegame.c (fatx_monta / fatx_lista) con las mismas primitivas FAT del MSX.
 *
 * SECUENCIA AL ELEGIR UN FICHERO (Intro): se lee entero a TAPE_BUF (max 1 MB), se cierra el panel, se reinicia la maquina con el modelo elegido, se
 * espera a que arranque (48K 2,5 s, 128K 3,5 s: el ARM no puede leer la RAM del Spectrum), se teclea la orden de carga (48K: J, SYMBOL SHIFT+P dos
 * veces = LOAD "" e Intro; 128K: solo Intro, la opcion "Tape Loader" del menu ya esta elegida) con 100 ms pulsada y 200 ms suelta (la ROM solo da una
 * tecla por soltada tras 5 interrupciones sin verla: con menos pausa la segunda SYMBOL+P cuenta como repeticion). La cinta arranca en cuanto se carga
 * el fichero (play = 1 con los primeros pulsos ya escritos): no se mueve hasta que el Spectrum la lee.
 * TECLADO: con el panel abierto, y despues hasta soltar todas las teclas, el teclado USB no llega al Spectrum (Esc = CAPS+ESPACIO = BREAK abortaria
 * la carga); las teclas sinteticas si. Lo aplica usb_host.c (mbox_kbd_flush) preguntando a zx_teclado_tapado(). */
#include "xil_types.h"
#include "log.h"
#include "osd.h"
#include "zx.h"

#ifdef ZX_HOST                                          /* banco del PC (tests/zx_host): el buzon y TAPE_BUF en memoria, usleep falso */
#include "zx_host.h"
#else
#include "sleep.h"
#define REG(a)       (*(volatile u32 *)(a))
#define MBOX         0x1FF00000U
#define ZX_RUN       REG(MBOX + 0x1CU)                  /* bit 0: MSX_RUN (el reset de la maquina) */
#define ZX_CTRL      REG(MBOX + 0x2CU)                  /* [15:0] video (no tocar) [16] maquina [19:17] turbo [20] 16:9 */
#define ZX_T60       REG(MBOX + 0x60U)                  /* [7] el Spectrum lee la cinta [6] la ha leido en los ultimos 3 s [5] turbo en curso [4:0] ultimo OUT a FEh */
#define ZX_TEL2      REG(MBOX + 0xCCU)                  /* bit 4 = el PL es el perfil ZX; bit 5 = el perfil CPC (rama feature/perfil-cpc) */
#define ZX_BUF       ((u8 *)0x1FE00000U)                /* TAPE_BUF de tape.c */
#define DSB()        __asm__ volatile ("dsb" ::: "memory")
#endif
#define ZX_BUF_MAX   (1024U * 1024U)

#define LISTA_Y      4                                  /* la lista del navegador: filas 4..14 */
#define LISTA_N      11
#define ANCHO_NOM    26                                 /* columnas 3..28 */
#define ZX_PROF      12                                 /* carpetas anidadas */
#define ZX_TURBO_DEFECTO 1                              /* el turbo de carga empieza puesto */
#define ZX_MASCARA   0x001F0000U                        /* los bits de MBOX+0x2C que son nuestros: 16 (maquina), 19:17 (turbo), 20 (16:9) */
#define T_PULSA      100U                               /* ms pulsada y suelta de las teclas de la carga */
#define T_SUELTA     200U

extern u32  tusb_time_millis_api(void);                 /* bsp/support.c: ms reales */
extern void kbd_synth_set(const u32 b[4]);              /* usb_host.c */
extern int  tape_file_read(u32 first, u32 size, u32 pos, u8 *dst, u32 n);   /* wavegame.c */
extern int  osd_visible(void);                          /* osd.c: el panel esta abierto */
extern void osd_cierra(void);                           /* osd.c: cierra el panel */
extern void osd_repinta(void);                          /* osd.c: dibuja y manda la pagina ya */
extern int  usb_teclas_pulsadas(void);                  /* usb_host.c: algun teclado USB tiene una tecla pulsada */
extern void usb_kbd_reflush(void);                      /* usb_host.c: vuelve a volcar el teclado al buzon */

/* ---------------------------------------------------------------- estado */
static u8   activo_ant;                                 /* zx_activo() en la ultima vuelta */
static u8   maq128, maq_corre;                          /* maquina elegida / la del ultimo arranque */
static u8   turbo_on;                                   /* turbo de carga permitido */
static u8   continua, img169;                           /* cinta continua (sin_motor) / imagen a 16:9 */
static u8   tapa;                                       /* el teclado USB no llega a la maquina */

static fatx_ent ents[ZX_MAX_ENT];                       /* la carpeta actual, en el orden del disco */
static u16  ord[ZX_MAX_ENT];                            /* el orden en que se ensena: carpetas primero, alfabetico */
static int  n_ord, total_dir, sel, top;
static int  card;                                       /* fatx_monta: 1 bien, 0 sin tarjeta, -1 sin FAT, -2 FAT12 */
static u32  dir_cur;                                    /* primer cluster de la carpeta actual (0 = raiz) */
static u32  pila[ZX_PROF]; static u8 pila_ruta[ZX_PROF]; static int prof;
static char ruta[96]; static u8 ruta_n;                 /* "/JUEGOS/48K" */
static u32  mq_t0;                                      /* desde cuando esta elegida la entrada (desplazamiento de los nombres largos) */
static const char *aviso_txt; static u8 aviso_ok;               /* aviso de la fila 26 */
static char cinta_nom[ZX_NOM];                          /* el fichero cargado */
static u32  sig_ult;

/* la secuencia de carga */
enum { ZL_NADA = 0, ZL_ARRANQUE, ZL_TECLAS };
static u8   ls_fase, ls_128, ls_i, ls_sub;
static u32  ls_t0;
static const u8 SEQ48[4][2]  = { { 0, 13 }, { 104, 19 }, { 104, 19 }, { 0, 40 } };   /* {modificador, tecla} (usages del bitmap HID: 104 = Ctrl izq. = SYMBOL SHIFT): J, SYM+P, SYM+P, Intro = LOAD "" */
static const u8 SEQ128[1][2] = { { 0, 40 } };                                         /* Intro: "Tape Loader" ya esta elegido en el menu */

static u32 ahora(void) { return tusb_time_millis_api(); }

/* ---------------------------------------------------------------- el perfil y sus controles */
int zx_activo(void) { return (int)((ZX_TEL2 >> 4) & 1U); }
int perfil_no_msx(void) { return (int)(((ZX_TEL2 >> 4) & 3U) != 0U); }   /* ZX (bit 4) o CPC (bit 5): no hay Z80 del MSX, ni su menu, ni 93h, ni ESP, ni V9990, ni MIDI */
int zx_128(void) { return maq128; }

static void ctl_actualiza(void)
{
    u32 hi = ((u32)maq128 | ((turbo_on ? ZX_N_TURBO : 0U) << 1) | ((u32)img169 << 4)) << 16;   /* maquina, turbo de carga permitido (N), 16:9 */
    u32 cur = ZX_CTRL;
    if ((cur & ZX_MASCARA) != hi) { ZX_CTRL = (cur & ~ZX_MASCARA) | hi; DSB(); }   /* solo nuestros bits: la mitad baja es de video y el resto de otros */
}

static void teclas_pon(u8 mod, u8 key)
{
    u32 b[4] = { 0, 0, 0, 0 };
    if (mod) b[mod >> 5] |= 1U << (mod & 31U);
    if (key) b[key >> 5] |= 1U << (key & 31U);
    kbd_synth_set(b);
}

/* reinicia la maquina con el modelo elegido: la FPGA lo toma al SALIR del reset, asi que se pone antes y se deja que el buzon (ronda de ~1 ms) lo vea */
static void reinicia(void)
{
    ctl_actualiza();
    usleep(3000);
    ZX_RUN &= ~1U; DSB();
    usleep(20000);
    ZX_RUN |= 1U; DSB();
    maq_corre = maq128;
    log_str("zx: maquina reiniciada, "); log_str(maq128 ? "128K\n" : "48K\n");
}

/* el teclado USB no llega al Spectrum con el panel abierto ni, despues, hasta que se sueltan todas las teclas (usb_host.c lo pregunta en cada volcado) */
int zx_teclado_tapado(void) { return activo_ant && (tapa || osd_visible()); }

void zx_init(void)                                      /* main: antes de soltar MSX_RUN (la FPGA toma maquina y turbo al salir del reset) */
{
    activo_ant = 0; maq128 = 0; maq_corre = 0; turbo_on = ZX_TURBO_DEFECTO; continua = 0; img169 = 0; tapa = 0;
    n_ord = 0; total_dir = 0; sel = top = 0; card = 0; dir_cur = 0; prof = 0; ruta[0] = 0; ruta_n = 0;
    aviso_txt = 0; cinta_nom[0] = 0; ls_fase = ZL_NADA; sig_ult = 0;
    if (zx_activo()) { activo_ant = 1; ctl_actualiza(); tape_zx_continua(0); tape_zx_para(); }   /* el bit 27 a 1: sin cinta no hay que esperar pulsos */
}

/* ---------------------------------------------------------------- el navegador */
static char minus(char c) { return (c >= 'A' && c <= 'Z') ? (char)(c + 32) : c; }
static int cmp_ent(int a, int b)                        /* carpetas primero, luego por nombre sin distinguir mayusculas */
{
    const fatx_ent *x = &ents[a], *y = &ents[b];
    const char *p = x->nom, *q = y->nom;
    if (x->dir != y->dir) return (int)y->dir - (int)x->dir;
    while (*p && minus(*p) == minus(*q)) { p++; q++; }
    return (int)(u8)minus(*p) - (int)(u8)minus(*q);
}

static void ajusta_vista(void)
{
    if (sel >= n_ord) sel = n_ord ? n_ord - 1 : 0;
    if (sel < top) top = sel;
    if (sel >= top + LISTA_N) top = sel - LISTA_N + 1;
    if (top < 0) top = 0;
    mq_t0 = ahora();
}

static void lista(void)
{
    int i, j, n;
    n = fatx_lista(dir_cur, ents, ZX_MAX_ENT, &total_dir);
    for (i = 0; i < n; i++) {                           /* insercion: 300 entradas como mucho */
        for (j = i; j > 0 && cmp_ent(ord[j - 1], i) > 0; j--) ord[j] = ord[j - 1];
        ord[j] = (u16)i;
    }
    n_ord = n;
    ajusta_vista();
}

static void aviso(const char *t, int ok) { aviso_txt = t; aviso_ok = (u8)ok; }

void zx_abre(void)                                      /* se abre la pagina: monta la tarjeta (puede haber cambiado) y vuelve a listar donde se estaba */
{
    card = fatx_monta();
    if (card == 1) {
        lista();
        if (!n_ord && prof) { prof = 0; dir_cur = 0; ruta_n = 0; ruta[0] = 0; sel = top = 0; lista(); }   /* la tarjeta ya no es la de antes: a la raiz */
    } else { n_ord = 0; total_dir = 0; prof = 0; dir_cur = 0; ruta_n = 0; ruta[0] = 0; }
    aviso_txt = 0;
}

static void mueve(int d)
{
    if (!n_ord) return;
    sel += d;
    if (sel < 0) sel = 0;
    if (sel >= n_ord) sel = n_ord - 1;
    ajusta_vista();
}

static void entra(const fatx_ent *e)
{
    u32 k, m;
    if (prof >= ZX_PROF) { aviso(T("Carpetas muy anidadas", "Folders nested too deep"), 0); return; }
    pila[prof] = dir_cur; pila_ruta[prof] = ruta_n; prof++;
    dir_cur = e->clus;
    m = ruta_n;
    if (m + 1U < sizeof ruta) ruta[m++] = '/';
    for (k = 0; e->nom[k] && m + 1U < sizeof ruta; k++) ruta[m++] = e->nom[k];
    ruta[m] = 0; ruta_n = (u8)m;
    sel = top = 0;
    lista();
}

static void sube(void)
{
    u32 de;
    int i;
    if (!prof) return;
    de = dir_cur;
    prof--; dir_cur = pila[prof]; ruta_n = pila_ruta[prof]; ruta[ruta_n] = 0;
    sel = top = 0;
    lista();
    for (i = 0; i < n_ord; i++) if (ents[ord[i]].dir && ents[ord[i]].clus == de) { sel = i; break; }      /* el cursor vuelve a la carpeta de la que se sale */
    ajusta_vista();
}

/* ---------------------------------------------------------------- cargar un fichero */
static void carga_fichero(const fatx_ent *e)
{
    u32 pos, n;
    int r, k;
    if (e->size > ZX_BUF_MAX) { aviso(T("Fichero de más de 1 MB", "File over 1 MB"), 0); return; }
    if (e->size < 3U) { aviso(T("Fichero vacío", "Empty file"), 0); return; }
    aviso(T("Leyendo la tarjeta…", "Reading the card…"), 1);
    osd_repinta();                                      /* el aviso antes de la lectura (que no deja repintar) */
    tape_zx_para();                                     /* la cinta anterior se para ANTES de pisar TAPE_BUF */
    teclas_pon(0, 0);
    ls_fase = ZL_NADA;
    for (pos = 0; pos < e->size; pos += n) {
        n = e->size - pos < 4096U ? e->size - pos : 4096U;
        if (!tape_file_read(e->clus, e->size, pos, ZX_BUF + pos, n)) { aviso(T("Error al leer la tarjeta", "Card read error"), 0); cinta_nom[0] = 0; return; }
    }
    r = tape_zx_carga(e->size, !maq128);
    if (!r) { aviso(T("No es un TAP/TZX válido", "Not a valid TAP/TZX"), 0); cinta_nom[0] = 0; return; }
    for (k = 0; k + 1 < ZX_NOM && e->nom[k]; k++) cinta_nom[k] = e->nom[k];
    cinta_nom[k] = 0;
    log_str("zx: "); log_str(cinta_nom); log_str(maq128 ? " en 128K\n" : " en 48K\n");
    osd_cierra();                                       /* la maquina arranca y la secuencia teclea sola */
    reinicia();
    tape_zx_play();                                     /* la cinta arranca ya (primeros pulsos escritos): no se mueve hasta que el Spectrum la lee */
    ls_128 = maq128; ls_fase = ZL_ARRANQUE; ls_t0 = ahora();
    aviso_txt = 0;
}

static void intro(void)
{
    const fatx_ent *e;
    if (!n_ord) return;
    e = &ents[ord[sel]];
    if (e->dir) entra(e); else carga_fichero(e);
}

/* P / F11: pausa o sigue (desde parada o fin, la cinta empieza por el principio, sin reiniciar la maquina) */
static void alterna(void)
{
    switch (tape_zx_estado()) {
    case ZXC_SONANDO: tape_zx_pausa(); break;
    case ZXC_PAUSA:   tape_zx_play(); break;
    default:
        if (cinta_nom[0]) { tape_zx_play(); ls_fase = ZL_NADA; teclas_pon(0, 0); }
        else aviso(T("No hay cinta cargada", "No tape loaded"), 0);
        break;
    }
}

void zx_f11(void) { alterna(); }

/* la secuencia de carga: espera a que arranque y teclea la orden (la cinta ya suena) */
static void carga_poll(u32 t)
{
    int n;
    if (ls_fase == ZL_NADA) return;
    if (osd_visible()) { ls_t0 = t; return; }           /* con el panel abierto la maquina esta congelada: el tiempo no cuenta */
    switch (ls_fase) {
    case ZL_ARRANQUE:
        if (t - ls_t0 >= (ls_128 ? 3500U : 2500U)) { ls_fase = ZL_TECLAS; ls_i = 0; ls_sub = 0; }
        break;
    case ZL_TECLAS:
        n = ls_128 ? 1 : 4;
        if (ls_sub == 0) {
            const u8 *s = ls_128 ? SEQ128[ls_i] : SEQ48[ls_i];
            teclas_pon(s[0], s[1]); ls_sub = 1; ls_t0 = t;
        } else if (ls_sub == 1 && (u32)(t - ls_t0) >= T_PULSA) { teclas_pon(0, 0); ls_sub = 2; ls_t0 = t; }
        else if (ls_sub == 2 && (u32)(t - ls_t0) >= T_SUELTA) {
            ls_i++; ls_sub = 0;
            if (ls_i >= n) ls_fase = ZL_NADA;                /* escrito: la cinta ya esta sonando desde que se cargo */
        }
        break;
    default: ls_fase = ZL_NADA; break;
    }
}

/* ---------------------------------------------------------------- el bucle */
void zx_poll(void)
{
    u32 t60;
    if (!zx_activo()) {
        if (activo_ant) {                               /* se fue el perfil: nada a medias */
            activo_ant = 0; tapa = 0; ls_fase = ZL_NADA; teclas_pon(0, 0); tape_zx_para();
        }
        return;
    }
    if (!activo_ant) {
        activo_ant = 1; maq_corre = maq128; ls_fase = ZL_NADA;
        tape_zx_continua(continua); tape_zx_para();     /* bit 27 a 1: sin cinta no hay que esperar pulsos */
        log_str("zx: perfil ZX Spectrum\n");
    }
    t60 = ZX_T60;
    tape_zx_lectura((int)((t60 >> 6) & 3U));            /* bits 7 y 6: lee la cinta ahora / la ha leido en los ultimos 3 s */
    ctl_actualiza();
    if (osd_visible()) { if (!tapa) { tapa = 1; usb_kbd_reflush(); } }          /* abierto el panel: se quita lo que hubiera pulsado del buzon */
    else if (tapa && !usb_teclas_pulsadas()) { tapa = 0; usb_kbd_reflush(); }   /* cerrado y todo suelto: el teclado vuelve a la maquina */
    carga_poll(ahora());
}

/* ---------------------------------------------------------------- teclas */
int zx_tecla(u8 u)
{
    aviso_txt = 0;
    switch (u) {
    case 0x52: mueve(-1); break;                        /* arriba / abajo */
    case 0x51: mueve(1); break;
    case 0x4B: mueve(-(LISTA_N - 1)); break;            /* RePag / AvPag */
    case 0x4E: mueve(LISTA_N - 1); break;
    case 0x4A: sel = 0; ajusta_vista(); break;          /* Inicio / Fin */
    case 0x4D: sel = n_ord ? n_ord - 1 : 0; ajusta_vista(); break;
    case 0x28: case 0x58: intro(); break;               /* Intro: entra en la carpeta o carga el fichero */
    case 0x2A: sube(); break;                           /* Retroceso: sube de carpeta */
    case 0x10: maq128 = (u8)!maq128; ctl_actualiza(); break;   /* M: 48K / 128K (la FPGA lo toma al salir del reset; la fila 26 avisa de que hace falta R) */
    case 0x17: turbo_on = (u8)!turbo_on; ctl_actualiza();   /* T: turbo de carga (la FPGA lo aplica mientras el Spectrum lee la cinta) */
               aviso(turbo_on ? T("Turbo de carga: sí", "Load turbo: on") : T("Turbo de carga: no", "Load turbo: off"), 1);
               break;
    case 0x06: continua = (u8)!continua; tape_zx_continua(continua);   /* C: cinta automatica (motor de la FPGA) / continua (sin_motor; las paradas del TZX valen) */
               break;
    case 0x04: img169 = (u8)!img169; ctl_actualiza(); break;           /* A: imagen 4:3 / 16:9 (bit 20) */
    case 0x13: case 0x44: alterna(); break;             /* P (y F11): pausa o sigue */
    case 0x15:                                          /* R: reinicia la maquina y para la cinta (la cinta cargada se conserva: P la toca desde el principio) */
        tape_zx_para(); teclas_pon(0, 0); ls_fase = ZL_NADA;
        reinicia();
        aviso(T("Máquina reiniciada", "Machine restarted"), 1);
        break;
    case 0x0C: return ZX_IR_INFO;                       /* I: la pagina de informacion de siempre */
    case 0x29: return ZX_CERRAR;                        /* Esc */
    default: break;
    }
    return ZX_NADA;
}

/* ---------------------------------------------------------------- la pagina */
static int mq_off(int len)                              /* desplazamiento del nombre elegido: 1,2 s quieto, un caracter cada 250 ms, 1,2 s quieto al final */
{
    int max = len - ANCHO_NOM;
    u32 t, per;
    if (max <= 0) return 0;
    per = 1200U + (u32)max * 250U + 1200U;
    t = (ahora() - mq_t0) % per;
    if (t < 1200U) return 0;
    t = (t - 1200U) / 250U;
    return t < (u32)max ? (int)t : max;
}
static int len_vis(const fatx_ent *e) { int n = 0; while (e->nom[n]) n++; return n + (e->dir ? 1 : 0); }
static int off_sel(void) { return n_ord ? mq_off(len_vis(&ents[ord[sel]])) : 0; }

static u32 zx_sig(void)                                 /* lo que se ve: si cambia, hay que repintar */
{
    u32 num, den, s;
    tape_zx_progreso(&num, &den);
    s = (u32)tape_zx_estado() | ((u32)tape_zx_pendiente() << 2) | (((ZX_T60 >> 5) & 1U) << 3) | (((ZX_TEL2 >> 2) & 1U) << 22) | ((u32)continua << 23) | ((u32)img169 << 24) | ((u32)turbo_on << 4) | ((u32)maq128 << 5) | ((u32)maq_corre << 6)
        | ((den ? num / (den / 100U + 1U) : 0U) << 14);
    s ^= (u32)(sel + 1) * 0x9E3779B1U; s ^= (u32)top << 20; s ^= ((u32)n_ord << 3) ^ ((u32)(card + 3) * 977U) ^ (dir_cur * 7U) ^ (u32)total_dir;
    s ^= (u32)off_sel() * 0x85EBCA6BU; s ^= (u32)(uintptr_t)aviso_txt; s ^= (u32)ls_fase << 28;
    return s;
}
int zx_cambio(void) { return zx_sig() != sig_ult; }

static void seccion(osd_pag p, int y, const char *t)
{
    int x = osd_txt(p, 1, y, OSD_A(C_NOCHE, C_CIAN), t);
    osd_rellena(p, x + 1, y, OSD_ANCHO - 1 - (x + 1), 1, OSD_A(C_NOCHE, C_GRIS_OSC), G_H);
}

static void dibuja_lista(osd_pag p)
{
    int k;
    for (k = 0; k < LISTA_N; k++) {
        int i = top + k, y = LISTA_Y + k, es_sel, len, off, j;
        const fatx_ent *e;
        char vis[ZX_NOM + 2];
        u8 fondo, tinta;
        if (i >= n_ord) break;
        e = &ents[ord[i]];
        es_sel = (i == sel);
        fondo = es_sel ? C_AZUL : C_NOCHE;
        tinta = e->dir ? C_CIAN : (es_sel ? C_BLANCO : C_GRIS_CL);
        osd_rellena(p, 1, y, OSD_ANCHO - 2, 1, OSD_A(fondo, tinta), ' ');
        if (es_sel) osd_car(p, 1, y, OSD_A(fondo, C_AMARILLO), G_TRI_DER);
        for (j = 0; e->nom[j]; j++) vis[j] = e->nom[j];
        if (e->dir) vis[j++] = '/';
        vis[j] = 0; len = j;
        if (es_sel) { off = mq_off(len); osd_txt_n(p, 3, y, OSD_A(fondo, tinta), vis + off, ANCHO_NOM); }
        else if (len > ANCHO_NOM) { osd_txt_n(p, 3, y, OSD_A(fondo, tinta), vis, ANCHO_NOM - 1); osd_car(p, 3 + ANCHO_NOM - 1, y, OSD_A(fondo, C_GRIS), G_PUNTOS); }
        else osd_txt(p, 3, y, OSD_A(fondo, tinta), vis);
    }
}

void zx_pagina(osd_pag p)
{
    char b[24], *q;
    u32 num, den, pct;
    int est = tape_zx_estado(), x;
    osd_limpia(p, OSD_A(C_NOCHE, C_BLANCO));
    osd_cabecera(p, G_CHIP, "ZX Spectrum", maq128 ? "128K" : "48K");

    /* la carpeta */
    osd_car(p, 1, 3, OSD_A(C_NOCHE, card == 1 ? C_CIAN : C_NARANJA), G_SD);
    if (card == 1) {
        int l = osd_txt_len(ruta[0] ? ruta : "/");
        if (l > ANCHO_NOM - 1) { osd_txt(p, 3, 3, OSD_A(C_NOCHE, C_GRIS), "…"); osd_txt(p, 4, 3, OSD_A(C_NOCHE, C_BLANCO), ruta + (l - (ANCHO_NOM - 2))); }
        else osd_txt(p, 3, 3, OSD_A(C_NOCHE, C_BLANCO), ruta[0] ? ruta : "/");
    } else osd_txt(p, 3, 3, OSD_A(C_NOCHE, C_NARANJA), card == 0 ? T("Sin tarjeta SD", "No SD card")
                                                        : card == -2 ? T("FAT12: no se puede leer", "FAT12: can't read it")
                                                                     : T("Tarjeta sin FAT16/FAT32", "No FAT16/FAT32 on card"));

    /* la lista */
    dibuja_lista(p);
    if (card == 1) {
        if (!n_ord) osd_txt(p, 3, LISTA_Y, OSD_A(C_NOCHE, C_GRIS_OSC), T("(sin carpetas ni .TAP/.TZX)", "(no folders or .TAP/.TZX)"));
        else if (total_dir > n_ord) { osd_car(p, 1, 15, OSD_A(C_NOCHE, C_NARANJA), G_AVISO); osd_txt(p, 3, 15, OSD_A(C_NOCHE, C_NARANJA), T("Hay más de 300 entradas", "Over 300 entries")); }
        else { q = osd_num(b, (u32)sel + 1U); *q++ = '/'; osd_num(q, (u32)n_ord); osd_txt_der(p, OSD_ANCHO - 1, 15, OSD_A(C_NOCHE, C_GRIS), b); }
    }

    /* la cinta */
    seccion(p, 16, T("Cinta", "Tape"));
    osd_txt_n(p, 1, 17, OSD_A(C_NOCHE, cinta_nom[0] ? C_BLANCO : C_GRIS_OSC), cinta_nom[0] ? cinta_nom : T("(ninguna)", "(none)"), OSD_ANCHO - 2);
    {
        int motor = (int)((ZX_TEL2 >> 2) & 1U);          /* MBOX+0xCC bit 2: el Spectrum esta leyendo la cinta (la FPGA la mueve) */
        u8 col = est == ZXC_SONANDO ? (motor ? C_VERDE : C_CIAN) : est == ZXC_PAUSA ? C_AMARILLO : est == ZXC_FIN ? C_AZUL : C_GRIS;
        const char *t = est == ZXC_SONANDO ? (motor ? T("cargando", "loading") : T("esperando", "waiting")) : est == ZXC_PAUSA ? T("en pausa", "paused") : est == ZXC_FIN ? T("fin", "end") : T("parada", "stopped");
        x = osd_pastilla(p, 1, 18, C_NOCHE, col, C_NEGRO, t);
        if ((ZX_T60 >> 5) & 1U) { q = b; *q++ = 'x'; osd_num(q, ZX_N_TURBO); osd_txt(p, x + 1, 18, OSD_A(C_NOCHE, C_AMARILLO), b); }   /* MBOX+0x60 bit 5: turbo en curso */
        else if (tape_zx_pendiente()) osd_txt(p, x + 1, 18, OSD_A(C_NOCHE, C_NARANJA), T("pausando…", "pausing…"));
        osd_txt_der(p, OSD_ANCHO - 1, 18, OSD_A(C_NOCHE, turbo_on ? C_AMARILLO : C_GRIS), turbo_on ? T("turbo sí", "turbo on") : T("turbo no", "turbo off"));
    }
    tape_zx_progreso(&num, &den);
    pct = den ? (u32)((u64)num * 100U / den) : 0U;
    osd_barra(p, 1, 19, 22, C_NOCHE, C_VERDE, C_GRIS_OSC, num, den);
    q = osd_num(b, pct); *q++ = '%'; *q = 0;
    osd_txt_der(p, OSD_ANCHO - 1, 19, OSD_A(C_NOCHE, C_GRIS), b);

    /* los botones */
    x = osd_boton(p, 1, 20, C_NOCHE, C_AMARILLO, "Intro", T("Cargar", "Load"));
    osd_boton(p, x, 20, C_NOCHE, C_AMARILLO, "Ret", T("Subir", "Up"));
    x = osd_boton(p, 1, 21, C_NOCHE, C_AMARILLO, "M", T("Máquina", "Machine"));
    osd_boton(p, x, 21, C_NOCHE, C_AMARILLO, "T", "Turbo");
    (void)osd_boton(p, 1, 22, C_NOCHE, C_AMARILLO, "C", continua ? T("Cinta continua", "Tape: continuous") : T("Cinta automática", "Tape: automatic"));
    (void)osd_boton(p, 1, 23, C_NOCHE, C_AMARILLO, "A", img169 ? T("Imagen 16:9", "Image 16:9") : T("Imagen 4:3", "Image 4:3"));
    x = osd_boton(p, 1, 24, C_NOCHE, C_AMARILLO, "P", T("Pausa", "Pause"));
    osd_boton(p, x, 24, C_NOCHE, C_AMARILLO, "R", "Reset");
    x = osd_boton(p, 1, 25, C_NOCHE, C_AMARILLO, "I", "Info");
    osd_boton(p, x, 25, C_NOCHE, C_GRIS_CL, "F12", T("Salir", "Exit"));

    /* aviso y nota */
    if (aviso_txt) { osd_car(p, 1, 26, OSD_A(C_NOCHE, aviso_ok ? C_VERDE : C_NARANJA), aviso_ok ? G_OK : G_AVISO); osd_txt(p, 3, 26, OSD_A(C_NOCHE, aviso_ok ? C_BLANCO : C_NARANJA), aviso_txt); }
    else if (maq128 != maq_corre) { osd_car(p, 1, 26, OSD_A(C_NOCHE, C_AMARILLO), G_AVISO); osd_txt(p, 3, 26, OSD_A(C_NOCHE, C_AMARILLO), maq128 ? T("R: reinicia como 128K", "R: restart as 128K") : T("R: reinicia como 48K", "R: restart as 48K")); }
    osd_txt(p, 1, 27, OSD_A(C_NOCHE, C_GRIS), T("La máquina está en pausa.", "The machine is paused."));
    sig_ult = zx_sig();
}
