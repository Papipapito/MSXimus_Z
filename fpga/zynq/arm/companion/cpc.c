/* cpc.c — perfil AMSTRAD CPC 6128 del companion (16/11/2026). La FPGA del perfil convierte la placa en un Amstrad CPC 6128; aqui esta TODA la parte del
 * ARM (calcada de zx.c): detectar el perfil, una pagina del panel F12 con un navegador de la tarjeta SD (.DSK y .CDT), las unidades de disco A: y B:
 * con las imagenes en la DDR, la cinta y las secuencias de teclado que arrancan lo que se monta.
 *
 *  - Marca del perfil: MBOX+0xCC bit 5 (cpc_activo(), en vivo: vale tambien tras cargar un perfil por PCAP o por JTAG). Con cualquier otro perfil nada de
 *    esto se ejecuta.
 *  - Controles de la FPGA: MBOX+0x2C bit 20 = imagen a 16:9 (por defecto puesto: en 4:3 las columnas del modo 2 salen desiguales); el resto de bits no se
 *    usa. cada cpc_poll() comprueba que siguen como toca sin tocar los bits que no son nuestros.
 *  - Cinta (.CDT = TZX): tape.c (tape_zx_*) la convierte en pulsos de reloj real y los pone en el mismo anillo que el MSX; el motor es el del CPC (PPI C4:
 *    la cinta solo avanza mientras la maquina lo enciende), asi que no hace falta la heuristica del motor automatico del ZX. Al cargar una se reinicia la
 *    maquina y se teclea |TAPE (la ROM del AMSDOS esta puesta y por defecto lee del disco), RUN" y, cuando sale «Press PLAY then any key», una tecla.
 *  - Discos (.DSK / .EDSK): la imagen entera va a la DDR (A: 0x1F800000, B: 0x1F900000, 1 MB cada una) y la FPGA (cpc_fdd_axi.v) la lee y la escribe;
 *    el ARM le dice que hay un disco (o ninguno) por un bloque de control en la DDR (CPC_CB) y ve en el bloque de estado cuantos bloques de 512 bytes ha
 *    escrito el CPC y entre que lbas. Las escrituras vuelven a la tarjeta (fatx_escribe, in situ: el fichero no cambia de tamano) 1,5 s despues de la
 *    ultima, al expulsar y no antes: «no apagues con la luz encendida» (la pagina avisa mientras hay algo sin guardar).
 *  - Con el panel abierto la maquina esta congelada (y la cinta parada). En el CPC no hay Z80 que navegue: la particion y las carpetas las lee wavegame.c
 *    (fatx_monta / fatx_lista_x) con las mismas primitivas FAT del MSX.
 * TECLADO: con el panel abierto, y despues hasta soltar todas las teclas, el teclado USB no llega al CPC (Esc = ESC rompe una carga); las teclas sinteticas
 * si. Lo aplica usb_host.c (mbox_kbd_flush) preguntando a cpc_teclado_tapado(). */
#include "xil_types.h"
#include "log.h"
#include "osd.h"
#include "cpc.h"

#ifdef CPC_HOST                                         /* banco del PC (tests/cpc_host): el buzon, la DDR y usleep en memoria */
#include "cpc_host.h"
#else
#include "sleep.h"
#define REG(a)       (*(volatile u32 *)(a))
#define MBOX         0x1FF00000U
#define CPC_RUN      REG(MBOX + 0x1CU)                  /* bit 0: MSX_RUN (el reset de la maquina) */
#define CPC_CTRL     REG(MBOX + 0x2CU)                  /* [15:0] video (no tocar) [20] 16:9 */
#define CPC_TEL2     REG(MBOX + 0xCCU)                  /* bit 5 = el PL es el perfil CPC; bit 2 = motor del casete */
#define CPC_CB       ((volatile u32 *)0x1FA00000U)      /* bloque de control (0..7) y de estado (16..23) de cpc_fdd_axi.v */
#define CPC_DSK(d)   ((u8 *)((d) ? 0x1F900000U : 0x1F800000U))   /* imagen de A: / B: */
#define CPC_BUF      ((u8 *)0x1FE00000U)                /* TAPE_BUF de tape.c */
#define DSB()        __asm__ volatile ("dsb" ::: "memory")
#endif
#define DSK_MAX      0xFFC00U                           /* 1 MB - 1 KB */
#define CDT_MAX      (1024U * 1024U)
#define CB_CLAVE     0xFDC0C7A1U
#define ST_MAGIA     0x31434446U                        /* 'FDC1' */

#define LISTA_Y      4                                  /* la lista del navegador: filas 4..14 */
#define LISTA_N      11
#define ANCHO_NOM    26                                 /* columnas 3..28 */
#define CPC_PROF     12                                 /* carpetas anidadas */
#define CPC_MASCARA  0x00100000U                        /* los bits de MBOX+0x2C que son nuestros: 20 (16:9) */
#define T_PULSA      80U                                /* ms pulsada y suelta de las teclas de las secuencias (el firmware explora a 50 Hz) */
#define T_SUELTA     100U
#define T_ARRANQUE   1800U                              /* ms desde el reset hasta que el firmware (con el AMSDOS) esta listo para teclear */
#define T_VOLCADO    1500U                              /* ms sin escrituras antes de devolver una imagen a la tarjeta */
#define CPC_NOM      ZX_NOM

extern u32  tusb_time_millis_api(void);                 /* bsp/support.c: ms reales */
extern void kbd_synth_set(const u32 b[4]);              /* usb_host.c */
extern int  tape_file_read(u32 first, u32 size, u32 pos, u8 *dst, u32 n);   /* wavegame.c */
extern int  sd_read(u32 sec, u32 cnt, u8 *buf);         /* main.c */
extern int  osd_visible(void);                          /* osd.c: el panel esta abierto */
extern void osd_cierra(void);                           /* osd.c: cierra el panel */
extern void osd_repinta(void);                          /* osd.c: dibuja y manda la pagina ya */
extern int  usb_teclas_pulsadas(void);                  /* usb_host.c: algun teclado USB tiene una tecla pulsada */
extern void usb_kbd_reflush(void);                      /* usb_host.c: vuelve a volcar el teclado al buzon */

/* ---------------------------------------------------------------- estado */
static u8   activo_ant;                                 /* cpc_activo() en la ultima vuelta */
static u8   img169 = 1;                                 /* imagen a 16:9 (por defecto) */
static u8   tapa;                                       /* el teclado USB no llega a la maquina */
static u8   tec_modo = 1;                               /* que se teclea al montar un disco: 0 nada, 1 CAT, 2 RUN"DISC, 3 |CPM */
static u8   wp_nuevo;                                   /* los discos que se monten van protegidos contra escritura */

static fatx_ent ents[ZX_MAX_ENT];                       /* la carpeta actual, en el orden del disco */
static u16  ord[ZX_MAX_ENT];                            /* el orden en que se ensena: carpetas primero, alfabetico */
static int  n_ord, total_dir, sel, top;
static int  card;                                       /* fatx_monta: 1 bien, 0 sin tarjeta, -1 sin FAT, -2 FAT12 */
static u32  dir_cur;                                    /* primer cluster de la carpeta actual (0 = raiz) */
static u32  pila[CPC_PROF]; static u8 pila_ruta[CPC_PROF]; static int prof;
static char ruta[96]; static u8 ruta_n;                 /* "/JUEGOS/CPC" */
static u32  mq_t0;                                      /* desde cuando esta elegida la entrada (desplazamiento de los nombres largos) */
static const char *aviso_txt; static u8 aviso_ok;       /* aviso de la fila 26 */
static char cinta_nom[CPC_NOM];                         /* el .CDT cargado */
static u32  sig_ult;

typedef struct {
    u8   montado, wp, sucio, volcando, base_ok, err;
    u32  first, size;                                   /* el fichero de la tarjeta */
    u32  size_pl;                                       /* lo que se le dice al PL (0 = sin disco) */
    u16  gen, ack;                                      /* generacion de montaje y acuse del rango sucio (bloque de control) */
    u32  wr_visto, t_cambio, fl_lba, fl_fin, w0;        /* escrituras vistas en el estado, ultimo cambio, tramo que se esta devolviendo */
    u32  firma;                                         /* la tarjeta de la que salio (suma del sector 0) */
    char nom[CPC_NOM];
} cpc_un;
static cpc_un un[2];

/* las secuencias de teclas: {modificador, usage HID}. 104/105 = Ctrl/Mayus izquierdos; 0xFF = espera de `tecla` x 100 ms (sin pulsar nada) */
enum { CL_NADA = 0, CL_ARRANQUE, CL_TECLAS };
static u8   ls_fase, ls_n, ls_i, ls_sub;
static const u8 (*ls_seq)[2];
static u32  ls_t0;
static const u8 SEQ_CAT[][2]   = { { 0, 6 }, { 0, 4 }, { 0, 23 }, { 0, 40 } };                                                              /* C A T Intro */
static const u8 SEQ_DISC[][2]  = { { 0, 21 }, { 0, 24 }, { 0, 17 }, { 105, 31 }, { 0, 7 }, { 0, 12 }, { 0, 22 }, { 0, 6 }, { 0, 40 } };   /* R U N " D I S C Intro */
static const u8 SEQ_CPM[][2]   = { { 105, 47 }, { 0, 6 }, { 0, 19 }, { 0, 16 }, { 0, 40 } };                                               /* | C P M Intro (| = Mayus + @) */
static const u8 SEQ_TAPE[][2]  = { { 105, 47 }, { 0, 23 }, { 0, 4 }, { 0, 19 }, { 0, 8 }, { 0, 40 },                                        /* |TAPE Intro */
                                   { 0, 21 }, { 0, 24 }, { 0, 17 }, { 105, 31 }, { 0, 40 },                                                 /* RUN" Intro */
                                   { 0xFF, 9 }, { 0, 44 } };                                                                                /* y, 0,9 s despues, «Press PLAY then any key»: Espacio */

static u32 ahora(void) { return tusb_time_millis_api(); }

/* ---------------------------------------------------------------- el perfil y sus controles */
int cpc_activo(void) { return (int)((CPC_TEL2 >> 5) & 1U); }

static void ctl_actualiza(void)
{
    u32 hi = (u32)img169 << 20;
    u32 cur = CPC_CTRL;
    if ((cur & CPC_MASCARA) != hi) { CPC_CTRL = (cur & ~CPC_MASCARA) | hi; DSB(); }   /* solo nuestro bit: la mitad baja es de video y el resto de otros */
}

static void teclas_pon(u8 mod, u8 key)
{
    u32 b[4] = { 0, 0, 0, 0 };
    if (mod) b[mod >> 5] |= 1U << (mod & 31U);
    if (key) b[key >> 5] |= 1U << (key & 31U);
    kbd_synth_set(b);
}

/* reinicia la maquina: MSX_RUN a 0 el tiempo de que el buzon (ronda de ~1 ms) lo vea y otra vez a 1 */
static void reinicia(void)
{
    ctl_actualiza();
    usleep(3000);
    CPC_RUN &= ~1U; DSB();
    usleep(20000);
    CPC_RUN |= 1U; DSB();
    log_str("cpc: maquina reiniciada\n");
}

/* el teclado USB no llega al CPC con el panel abierto ni, despues, hasta que se sueltan todas las teclas (usb_host.c lo pregunta en cada volcado) */
int cpc_teclado_tapado(void) { return activo_ant && (tapa || osd_visible()); }

/* ---------------------------------------------------------------- los discos: bloque de control y de estado */
static u32 st_gen(int d) { u32 g = CPC_CB[17]; return d ? g >> 16 : g & 0xFFFFU; }
static u32 st_wr(int d)  { return CPC_CB[18 + d]; }
static int st_ok(void)   { return CPC_CB[16] == ST_MAGIA; }

static void cb_publica(void)                            /* la clave va la ultima: el PL no toma un bloque a medio escribir */
{
    CPC_CB[0] = 0U; DSB();
    CPC_CB[2] = (u32)(uintptr_t)CPC_DSK(0); CPC_CB[3] = un[0].size_pl;
    CPC_CB[4] = (u32)(uintptr_t)CPC_DSK(1); CPC_CB[5] = un[1].size_pl;
    CPC_CB[6] = (u32)un[0].wp | ((u32)un[1].wp << 1);
    CPC_CB[7] = ((u32)un[1].ack << 16) | un[0].ack;
    CPC_CB[1] = ((u32)un[1].gen << 16) | un[0].gen;
    DSB();
    CPC_CB[0] = CB_CLAVE; DSB();
}

static int espera_gen(int d)                            /* espera a que el PL haya visto la generacion de la unidad; 1 = visto */
{
    int i;
    for (i = 0; i < 100; i++) {                         /* el PL lee el bloque cada ~1 ms */
        if (st_ok() && st_gen(d) == un[d].gen) return 1;
        usleep(1000);
    }
    return 0;
}

static u32 firma_tarjeta(void)                          /* suma del sector 0: distingue una tarjeta de otra (cpc.c no escribe en una que no sea de la que leyo) */
{
    static u8 b[512] __attribute__((aligned(32)));
    u32 s = 0, i;
    if (!sd_read(0, 1, b)) return 0U;
    for (i = 0; i < 512U; i++) s = s * 31U + b[i];
    return s | 1U;
}

/* devuelve a la tarjeta hasta 16 bloques del tramo [fl_lba, fl_fin]; 1 = sigue, 0 = acabado, -1 = error */
static int volcado_paso(int d)
{
    cpc_un *u = &un[d];
    u32 n, hi = u->fl_fin;
    if (u->fl_lba > hi) return 0;
    n = hi - u->fl_lba + 1U; if (n > 16U) n = 16U;
    if (!fatx_escribe(u->first, u->size, u->fl_lba * 512U, CPC_DSK(d) + u->fl_lba * 512U, n * 512U)) return -1;
    u->fl_lba += n;
    return u->fl_lba > hi ? 0 : 1;
}

static void volcado_inicio(int d)                       /* el rango que el PL dice que se ha escrito */
{
    cpc_un *u = &un[d];
    u32 lo = CPC_CB[20 + 2 * d], hi = CPC_CB[21 + 2 * d], ult = u->size ? (u->size - 1U) / 512U : 0U;
    if (!st_ok() || lo == 0xFFFFFFFFU || lo > hi || lo > ult) { u->sucio = 0; u->volcando = 0; return; }
    if (hi > ult) hi = ult;
    if (card != 1 || firma_tarjeta() != u->firma || fatx_monta() != 1) {        /* la tarjeta se ha cambiado (o ya no esta): lo escrito NO se devuelve a otra */
        u->sucio = 0; u->volcando = 0; u->err = 1;
        aviso_txt = T("Tarjeta cambiada: no se guardó", "Card changed: not saved"); aviso_ok = 0;
        log_str("cpc: tarjeta cambiada, no se devuelve el disco\n");
        return;
    }
    u->fl_lba = lo; u->fl_fin = hi; u->w0 = st_wr(d); u->volcando = 1;
}

static void volcado_fin(int d, int r)
{
    cpc_un *u = &un[d];
    u->volcando = 0;
    if (r < 0) {
        u->sucio = 0; u->err = 1;
        aviso_txt = T("Error al guardar el disco", "Error saving the disc"); aviso_ok = 0;
        log_str("cpc: error al devolver el disco a la tarjeta\n");
    } else if (st_wr(d) == u->w0) {                      /* sin escrituras nuevas mientras se devolvia: el rango vuelve a cero */
        u->ack++; cb_publica();
        u->sucio = 0; u->err = 0;
        log_str("cpc: disco guardado en la tarjeta\n");
    } else u->t_cambio = ahora();                        /* el CPC escribio mientras tanto: otra vuelta con el rango nuevo (que incluye el viejo) */
}

static void volcado_ahora(int d)                        /* bloquea hasta devolver lo pendiente (expulsar, cambiar de disco) */
{
    cpc_un *u = &un[d];
    int r = 1, i;
    if (!u->montado) return;
    for (i = 0; i < 4; i++) {                            /* la escritura de un tramo puede cruzarse con otra del CPC: algunas vueltas */
        if (!u->volcando) {
            u32 w = st_wr(d);
            if (w != u->wr_visto) { u->wr_visto = w; u->sucio = 1; }
            if (!u->sucio) return;
            volcado_inicio(d);
            if (!u->volcando) return;
        }
        while ((r = volcado_paso(d)) > 0) { }
        volcado_fin(d, r);
        if (!u->sucio) return;
    }
}

int cpc_discos_sucios(void) { return (un[0].montado && (un[0].sucio || un[0].volcando)) || (un[1].montado && (un[1].sucio || un[1].volcando)); }

static void dsk_expulsa(int d)
{
    cpc_un *u = &un[d];
    if (!u->montado) return;
    volcado_ahora(d);
    u->montado = 0; u->sucio = u->volcando = 0; u->size_pl = 0; u->nom[0] = 0; u->gen++;
    cb_publica();
    (void)espera_gen(d);
    log_str("cpc: disco expulsado\n");
}

static void aviso(const char *t, int ok) { aviso_txt = t; aviso_ok = (u8)ok; }

static int dsk_monta(int d, const fatx_ent *e)           /* 1 = montado */
{
    cpc_un *u = &un[d];
    u8 *dst = CPC_DSK(d), cab[16];
    u32 pos, n, k;
    if (e->size > DSK_MAX) { aviso(T("Imagen de más de 1 MB", "Image over 1 MB"), 0); return 0; }
    if (e->size < 512U) { aviso(T("Imagen vacía", "Empty image"), 0); return 0; }
    dsk_expulsa(d);                                      /* devuelve lo pendiente de la imagen anterior y el PL deja de leer de la DDR ANTES de pisarla */
    aviso(T("Leyendo la tarjeta…", "Reading the card…"), 1);
    osd_repinta();                                       /* el aviso antes de la lectura (que no deja repintar) */
    for (pos = 0; pos < e->size; pos += n) {
        n = e->size - pos < 4096U ? e->size - pos : 4096U;
        if (!tape_file_read(e->clus, e->size, pos, dst + pos, n)) { aviso(T("Error al leer la tarjeta", "Card read error"), 0); return 0; }
    }
    for (k = e->size; k & 511U; k++) dst[k] = 0;         /* el bloque de 512 bytes en que acaba */
    for (k = 0; k < 16U; k++) cab[k] = dst[k];
    if (!((cab[0] == 'M' && cab[1] == 'V' && cab[2] == ' ' && cab[3] == '-' && cab[4] == ' ' && cab[5] == 'C' && cab[6] == 'P' && cab[7] == 'C') ||
          (cab[0] == 'E' && cab[1] == 'X' && cab[2] == 'T' && cab[3] == 'E' && cab[4] == 'N' && cab[5] == 'D' && cab[6] == 'E' && cab[7] == 'D'))) {
        aviso(T("No es un DSK válido", "Not a valid DSK"), 0); return 0;
    }
    u->first = e->clus; u->size = e->size; u->size_pl = e->size; u->wp = wp_nuevo; u->montado = 1; u->sucio = u->volcando = u->err = 0; u->base_ok = 0;
    for (k = 0; k + 1 < CPC_NOM && e->nom[k]; k++) u->nom[k] = e->nom[k];
    u->nom[k] = 0;
    u->firma = firma_tarjeta();
    u->gen++;
    cb_publica();
    if (!espera_gen(d)) log_str("cpc: el PL no ha visto el disco\n");
    u->wr_visto = st_wr(d); u->base_ok = 1;
    log_str("cpc: "); log_str(d ? "B: " : "A: "); log_str(u->nom); log_str(u->wp ? " (protegido)\n" : "\n");
    return 1;
}

/* ---------------------------------------------------------------- init y bucle */
static void ctl_inicial(void)
{
    int d;
    for (d = 0; d < 2; d++) { un[d].montado = un[d].wp = un[d].sucio = un[d].volcando = un[d].base_ok = un[d].err = 0; un[d].size_pl = 0; un[d].gen = 0; un[d].ack = 0; un[d].nom[0] = 0; }
    cb_publica();
}

void cpc_init(void)                                     /* main: antes de soltar MSX_RUN */
{
    activo_ant = 0; img169 = 1; tapa = 0; tec_modo = 1; wp_nuevo = 0;
    n_ord = 0; total_dir = 0; sel = top = 0; card = 0; dir_cur = 0; prof = 0; ruta[0] = 0; ruta_n = 0;
    aviso_txt = 0; cinta_nom[0] = 0; ls_fase = CL_NADA; sig_ult = 0;
    ctl_inicial();
    if (cpc_activo()) { activo_ant = 1; ctl_actualiza(); tape_zx_continua(0); tape_zx_para(); }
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
    n = fatx_lista_x(dir_cur, ents, ZX_MAX_ENT, &total_dir, 1);
    for (i = 0; i < n; i++) {                           /* insercion: 300 entradas como mucho */
        for (j = i; j > 0 && cmp_ent(ord[j - 1], i) > 0; j--) ord[j] = ord[j - 1];
        ord[j] = (u16)i;
    }
    n_ord = n;
    ajusta_vista();
}

void cpc_abre(void)                                     /* se abre la pagina: monta la tarjeta (puede haber cambiado) y vuelve a listar donde se estaba */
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
    if (prof >= CPC_PROF) { aviso(T("Carpetas muy anidadas", "Folders nested too deep"), 0); return; }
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

/* ---------------------------------------------------------------- secuencias de teclas */
static int es_ext(const fatx_ent *e, char a, char b, char c)
{
    int n = 0;
    while (e->nom[n]) n++;
    return n >= 4 && e->nom[n - 4] == '.' && (e->nom[n - 3] | 32) == (a | 32) && (e->nom[n - 2] | 32) == (b | 32) && (e->nom[n - 1] | 32) == (c | 32);
}

static void secuencia(const u8 (*s)[2], int n)           /* reinicia la maquina y, pasado el arranque, teclea s */
{
    teclas_pon(0, 0);
    reinicia();
    ls_seq = s; ls_n = (u8)n; ls_fase = CL_ARRANQUE; ls_t0 = ahora(); ls_i = 0; ls_sub = 0;
}

static void arranca_disco(void)
{
    switch (tec_modo) {
    case 1: secuencia(SEQ_CAT, 4); break;
    case 2: secuencia(SEQ_DISC, 9); break;
    case 3: secuencia(SEQ_CPM, 5); break;
    default: break;
    }
}

static void carga_cinta(const fatx_ent *e)
{
    u32 pos, n;
    int k;
    if (e->size > CDT_MAX) { aviso(T("Fichero de más de 1 MB", "File over 1 MB"), 0); return; }
    if (e->size < 11U) { aviso(T("Fichero vacío", "Empty file"), 0); return; }
    aviso(T("Leyendo la tarjeta…", "Reading the card…"), 1);
    osd_repinta();
    tape_zx_para();                                     /* la cinta anterior se para ANTES de pisar TAPE_BUF */
    teclas_pon(0, 0);
    ls_fase = CL_NADA;
    for (pos = 0; pos < e->size; pos += n) {
        n = e->size - pos < 4096U ? e->size - pos : 4096U;
        if (!tape_file_read(e->clus, e->size, pos, CPC_BUF + pos, n)) { aviso(T("Error al leer la tarjeta", "Card read error"), 0); cinta_nom[0] = 0; return; }
    }
    if (tape_zx_carga(e->size, 0) != 2) { aviso(T("No es un CDT válido", "Not a valid CDT"), 0); cinta_nom[0] = 0; return; }   /* 2 = TZX (un .CDT lo es) */
    tape_zx_continua(0);                                /* el motor es el del CPC (PPI C4) */
    for (k = 0; k + 1 < CPC_NOM && e->nom[k]; k++) cinta_nom[k] = e->nom[k];
    cinta_nom[k] = 0;
    log_str("cpc: "); log_str(cinta_nom); log_str("\n");
    osd_cierra();                                       /* la maquina arranca y la secuencia teclea sola */
    secuencia(SEQ_TAPE, 13);
    tape_zx_play();                                     /* la cinta esta puesta desde ya: no se mueve hasta que el CPC enciende el motor */
    aviso_txt = 0;
}

static void intro(void)
{
    const fatx_ent *e;
    if (!n_ord) return;
    e = &ents[ord[sel]];
    if (e->dir) entra(e);
    else if (es_ext(e, 'c', 'd', 't')) carga_cinta(e);
    else if (dsk_monta(0, e)) { osd_cierra(); arranca_disco(); aviso_txt = 0; }
}

static void monta_b(void)
{
    const fatx_ent *e;
    if (!n_ord) return;
    e = &ents[ord[sel]];
    if (e->dir) { aviso(T("Elige un fichero .DSK", "Choose a .DSK file"), 0); return; }
    if (es_ext(e, 'c', 'd', 't')) { aviso(T("Un .CDT solo va en la cinta", "A .CDT only goes in the tape"), 0); return; }
    if (dsk_monta(1, e)) aviso(T("Montado en B:", "Mounted in B:"), 1);
}

/* rebobina: la cinta cargada vuelve a empezar (sin reiniciar la maquina) */
static void rebobina(void)
{
    if (!cinta_nom[0]) { aviso(T("No hay cinta cargada", "No tape loaded"), 0); return; }
    tape_zx_para();
    (void)tape_zx_play();
    ls_fase = CL_NADA; teclas_pon(0, 0);
    aviso(T("Cinta rebobinada", "Tape rewound"), 1);
}
void cpc_f11(void) { if (cinta_nom[0]) { tape_zx_para(); (void)tape_zx_play(); } }

/* la secuencia: espera a que arranque y teclea (la cinta ya esta puesta) */
static void carga_poll(u32 t)
{
    if (ls_fase == CL_NADA) return;
    if (osd_visible()) { ls_t0 = t; return; }           /* con el panel abierto la maquina esta congelada: el tiempo no cuenta */
    switch (ls_fase) {
    case CL_ARRANQUE:
        if (t - ls_t0 >= T_ARRANQUE) { ls_fase = CL_TECLAS; ls_i = 0; ls_sub = 0; }
        break;
    case CL_TECLAS:
        if (ls_sub == 0) {
            const u8 *s = ls_seq[ls_i];
            if (s[0] == 0xFF) { ls_sub = 3; ls_t0 = t; }            /* espera, sin pulsar */
            else { teclas_pon(s[0], s[1]); ls_sub = 1; ls_t0 = t; }
        } else if (ls_sub == 1 && (u32)(t - ls_t0) >= T_PULSA) { teclas_pon(0, 0); ls_sub = 2; ls_t0 = t; }
        else if (ls_sub == 2 && (u32)(t - ls_t0) >= T_SUELTA) {
            ls_i++; ls_sub = 0;
            if (ls_i >= ls_n) ls_fase = CL_NADA;
        } else if (ls_sub == 3 && (u32)(t - ls_t0) >= (u32)ls_seq[ls_i][1] * 100U) {
            ls_i++; ls_sub = 0;
            if (ls_i >= ls_n) ls_fase = CL_NADA;
        }
        break;
    default: ls_fase = CL_NADA; break;
    }
}

static void discos_poll(u32 t)
{
    int d;
    for (d = 0; d < 2; d++) {
        cpc_un *u = &un[d];
        u32 w;
        if (!u->montado || !st_ok()) continue;
        if (!u->base_ok) {                               /* tras un PL nuevo (perfil recargado) la cuenta de escrituras empieza otra vez */
            if (st_gen(d) == u->gen) { u->wr_visto = st_wr(d); u->base_ok = 1; }
            continue;
        }
        w = st_wr(d);
        if (w != u->wr_visto) { u->wr_visto = w; u->sucio = 1; u->t_cambio = t; }
        if (u->volcando) { int r = volcado_paso(d); if (r <= 0) volcado_fin(d, r); }
        else if (u->sucio && (u32)(t - u->t_cambio) >= T_VOLCADO) volcado_inicio(d);
    }
}

/* ---------------------------------------------------------------- el bucle */
void cpc_poll(void)
{
    if (!cpc_activo()) {
        if (activo_ant) {                               /* se fue el perfil: nada a medias */
            activo_ant = 0; tapa = 0; ls_fase = CL_NADA; teclas_pon(0, 0); tape_zx_para();
            un[0].volcando = un[1].volcando = 0;
        }
        return;
    }
    if (!activo_ant) {
        activo_ant = 1; ls_fase = CL_NADA;
        tape_zx_continua(0); tape_zx_para();
        un[0].base_ok = un[1].base_ok = 0;
        cb_publica();                                   /* el PL nuevo no sabe que discos hay */
        log_str("cpc: perfil Amstrad CPC 6128\n");
    }
    tape_zx_lectura(0);                                 /* (el CPC no publica «leyendo»: el motor del PPI manda, y con el anillo vacio la cinta acaba) */
    ctl_actualiza();
    if (osd_visible()) { if (!tapa) { tapa = 1; usb_kbd_reflush(); } }          /* abierto el panel: se quita lo que hubiera pulsado del buzon */
    else if (tapa && !usb_teclas_pulsadas()) { tapa = 0; usb_kbd_reflush(); }   /* cerrado y todo suelto: el teclado vuelve a la maquina */
    carga_poll(ahora());
    discos_poll(ahora());
}

/* ---------------------------------------------------------------- teclas */
int cpc_tecla(u8 u)
{
    aviso_txt = 0;
    switch (u) {
    case 0x52: mueve(-1); break;                        /* arriba / abajo */
    case 0x51: mueve(1); break;
    case 0x4B: mueve(-(LISTA_N - 1)); break;            /* RePag / AvPag */
    case 0x4E: mueve(LISTA_N - 1); break;
    case 0x4A: sel = 0; ajusta_vista(); break;          /* Inicio / Fin */
    case 0x4D: sel = n_ord ? n_ord - 1 : 0; ajusta_vista(); break;
    case 0x28: case 0x58: intro(); break;               /* Intro: entra en la carpeta, carga la cinta o monta el disco en A: */
    case 0x2A: sube(); break;                           /* Retroceso: sube de carpeta */
    case 0x05: monta_b(); break;                        /* B: monta el disco en B: (sin reiniciar) */
    case 0x08: dsk_expulsa(0); aviso(T("A: expulsado", "A: ejected"), 1); break;    /* E / X: expulsa A: / B: (devolviendo antes a la tarjeta lo escrito) */
    case 0x1B: dsk_expulsa(1); aviso(T("B: expulsado", "B: ejected"), 1); break;
    case 0x17: tec_modo = (u8)((tec_modo + 1U) & 3U);   /* T: lo que se teclea al montar en A: CAT, RUN"DISC, |CPM, nada */
               aviso(tec_modo ? (tec_modo == 1 ? T("Al montar en A: se teclea CAT", "Mounting in A: types CAT") : tec_modo == 2 ? T("Al montar en A: RUN\"DISC", "Mounting in A: RUN\"DISC") : T("Al montar en A: |CPM", "Mounting in A: |CPM")) : T("Al montar en A: no se teclea nada", "Mounting in A: types nothing"), 1);
               break;
    case 0x1A: wp_nuevo = (u8)!wp_nuevo; break;         /* W: los discos que se monten van protegidos (para los que ya estan, expulsar y montar) */
    case 0x04: img169 = (u8)!img169; ctl_actualiza(); break;           /* A: imagen 4:3 / 16:9 (bit 20) */
    case 0x13: case 0x44: rebobina(); break;            /* P (y F11): rebobina la cinta */
    case 0x15:                                          /* R: reinicia la maquina (los discos y la cinta se quedan) */
        teclas_pon(0, 0); ls_fase = CL_NADA;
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

static u32 cpc_sig(void)                                /* lo que se ve: si cambia, hay que repintar */
{
    u32 num, den, s;
    tape_zx_progreso(&num, &den);
    s = (u32)tape_zx_estado() | ((u32)tape_zx_pendiente() << 2) | (((CPC_TEL2 >> 2) & 1U) << 3) | ((u32)img169 << 4) | ((u32)tec_modo << 5) | ((u32)wp_nuevo << 7)
        | ((u32)un[0].montado << 8) | ((u32)un[1].montado << 9) | ((u32)(un[0].sucio | un[0].volcando) << 10) | ((u32)(un[1].sucio | un[1].volcando) << 11)
        | ((u32)un[0].wp << 12) | ((u32)un[1].wp << 13) | ((u32)un[0].err << 14) | ((u32)un[1].err << 15)
        | ((den ? num / (den / 100U + 1U) : 0U) << 16);
    s ^= (u32)(sel + 1) * 0x9E3779B1U; s ^= (u32)top << 20; s ^= ((u32)n_ord << 3) ^ ((u32)(card + 3) * 977U) ^ (dir_cur * 7U) ^ (u32)total_dir;
    s ^= (u32)off_sel() * 0x85EBCA6BU; s ^= (u32)(uintptr_t)aviso_txt; s ^= (u32)ls_fase << 28;
    return s;
}
int cpc_cambio(void) { return cpc_sig() != sig_ult; }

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

static void dibuja_unidad(osd_pag p, int y, int d)       /* "A: nombre.dsk            180K P" */
{
    const cpc_un *u = &un[d];
    char b[16], *q;
    int x;
    osd_txt(p, 1, y, OSD_A(C_NOCHE, C_AMARILLO), d ? "B:" : "A:");
    if (!u->montado) { osd_txt(p, 4, y, OSD_A(C_NOCHE, C_GRIS_OSC), T("(vacía)", "(empty)")); return; }
    osd_txt_n(p, 4, y, OSD_A(C_NOCHE, C_BLANCO), u->nom, 15);
    q = osd_num(b, (u->size + 1023U) / 1024U); *q++ = 'K'; *q = 0;
    x = osd_txt_der(p, OSD_ANCHO - 1, y, OSD_A(C_NOCHE, C_GRIS), b);
    (void)x;
    if (u->wp) osd_txt(p, OSD_ANCHO - 1 - 7, y, OSD_A(C_NOCHE, C_AMARILLO), "P");
    else if (u->err) osd_car(p, OSD_ANCHO - 1 - 7, y, OSD_A(C_NOCHE, C_NARANJA), G_AVISO);
    else if (u->sucio || u->volcando) osd_car(p, OSD_ANCHO - 1 - 7, y, OSD_A(C_NOCHE, C_NARANJA), G_CIRCULO);      /* escrituras sin guardar en la tarjeta */
}

void cpc_pagina(osd_pag p)
{
    char b[24], *q;
    u32 num, den, pct;
    int est = tape_zx_estado(), x;
    static const char *const tm_es[4] = { "nada", "CAT", "RUN\"DISC", "|CPM" };           /* lo que se teclea al montar un disco en A: */
    static const char *const tm_en[4] = { "none", "CAT", "RUN\"DISC", "|CPM" };
    osd_limpia(p, OSD_A(C_NOCHE, C_BLANCO));
    osd_cabecera(p, G_CHIP, "Amstrad CPC", "6128");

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
        if (!n_ord) osd_txt(p, 3, LISTA_Y, OSD_A(C_NOCHE, C_GRIS_OSC), T("(sin carpetas ni .DSK/.CDT)", "(no folders or .DSK/.CDT)"));
        else if (total_dir > n_ord) { osd_car(p, 1, 15, OSD_A(C_NOCHE, C_NARANJA), G_AVISO); osd_txt(p, 3, 15, OSD_A(C_NOCHE, C_NARANJA), T("Hay más de 300 entradas", "Over 300 entries")); }
        else { q = osd_num(b, (u32)sel + 1U); *q++ = '/'; osd_num(q, (u32)n_ord); osd_txt_der(p, OSD_ANCHO - 1, 15, OSD_A(C_NOCHE, C_GRIS), b); }
    }

    /* los discos y la cinta */
    seccion(p, 16, T("Discos y cinta", "Discs and tape"));
    dibuja_unidad(p, 17, 0);
    dibuja_unidad(p, 18, 1);
    osd_txt(p, 1, 19, OSD_A(C_NOCHE, C_AMARILLO), T("Cinta", "Tape"));
    osd_txt_n(p, 7, 19, OSD_A(C_NOCHE, cinta_nom[0] ? C_BLANCO : C_GRIS_OSC), cinta_nom[0] ? cinta_nom : T("(ninguna)", "(none)"), OSD_ANCHO - 8);
    {
        int motor = (int)((CPC_TEL2 >> 2) & 1U);          /* MBOX+0xCC bit 2: el CPC tiene el motor del casete en marcha (la FPGA mueve la cinta) */
        u8 col = est == ZXC_SONANDO ? (motor ? C_VERDE : C_CIAN) : est == ZXC_PAUSA ? C_AMARILLO : est == ZXC_FIN ? C_AZUL : C_GRIS;
        const char *t = est == ZXC_SONANDO ? (motor ? T("cargando", "loading") : T("esperando", "waiting")) : est == ZXC_PAUSA ? T("en pausa", "paused") : est == ZXC_FIN ? T("fin", "end") : T("parada", "stopped");
        x = osd_pastilla(p, 1, 20, C_NOCHE, col, C_NEGRO, t);
        tape_zx_progreso(&num, &den);
        pct = den ? (u32)((u64)num * 100U / den) : 0U;
        osd_barra(p, x + 1, 20, 14, C_NOCHE, C_VERDE, C_GRIS_OSC, num, den);
        q = osd_num(b, pct); *q++ = '%'; *q = 0;
        osd_txt_der(p, OSD_ANCHO - 1, 20, OSD_A(C_NOCHE, C_GRIS), b);
    }

    /* los botones (cada uno: pastilla de la tecla + texto; en pantalla caben 29 columnas desde la 1) */
    x = osd_boton(p, 1, 21, C_NOCHE, C_AMARILLO, "Intro", T("Cargar", "Load"));
    osd_boton(p, x, 21, C_NOCHE, C_AMARILLO, "Ret", T("Subir", "Up"));
    x = osd_boton(p, 1, 22, C_NOCHE, C_AMARILLO, "B", T("Montar B", "Mount B"));
    osd_boton(p, x, 22, C_NOCHE, C_AMARILLO, "E", T("Sacar A", "Eject A"));
    x = osd_boton(p, 1, 23, C_NOCHE, C_AMARILLO, "X", T("Sacar B", "Eject B"));
    osd_boton(p, x, 23, C_NOCHE, wp_nuevo ? C_AMARILLO : C_GRIS_CL, "W", wp_nuevo ? T("Protege", "Protect") : T("Escribe", "Write"));
    x = osd_boton(p, 1, 24, C_NOCHE, C_AMARILLO, "T", osd_ingles ? tm_en[tec_modo & 3] : tm_es[tec_modo & 3]);
    osd_boton(p, x, 24, C_NOCHE, C_AMARILLO, "P", T("Rebob.", "Rewind"));
    x = osd_boton(p, 1, 25, C_NOCHE, C_AMARILLO, "A", img169 ? "16:9" : "4:3");
    osd_boton(p, x, 25, C_NOCHE, C_AMARILLO, "R", "Reset");
    x = osd_boton(p, 1, 26, C_NOCHE, C_AMARILLO, "I", "Info");
    osd_boton(p, x, 26, C_NOCHE, C_GRIS_CL, "F12", T("Salir", "Exit"));
    /* aviso, o lo que se esta guardando, o la nota */
    if (aviso_txt) { osd_car(p, 1, 27, OSD_A(C_NOCHE, aviso_ok ? C_VERDE : C_NARANJA), aviso_ok ? G_OK : G_AVISO); osd_txt(p, 3, 27, OSD_A(C_NOCHE, aviso_ok ? C_BLANCO : C_NARANJA), aviso_txt); }
    else if (cpc_discos_sucios()) { osd_car(p, 1, 27, OSD_A(C_NOCHE, C_NARANJA), G_CIRCULO); osd_txt(p, 3, 27, OSD_A(C_NOCHE, C_NARANJA), T("Guardando en la tarjeta…", "Saving to the card…")); }
    else osd_txt(p, 1, 27, OSD_A(C_NOCHE, C_GRIS), T("La máquina está en pausa.", "The machine is paused."));
    sig_ult = cpc_sig();
}
