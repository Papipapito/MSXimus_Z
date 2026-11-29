/* midi.c — MIDI interno del MSXimus Z, lado del NUCLEO 0 (el companion). 16/11/2026, rama feature/midi; MIDI 2 el 17/11/2026 (feature/midi2). docs/tecnica/12-companion.md y 18-midi.md.
 *
 * Que hace
 *   1. En el arranque (midi_init, ANTES de soltar el MSX) mira si este PL lleva MIDI (MBOX+0xCC bit 16) y lee los ajustes de la QSPI: ENTRADA (Apagado / Interfaz MIDI /
 *      MIDI-PAC) y SONIDO (MT-32 / CM-32L / General MIDI / OPL4, o el primero que haya). Busca en la TF2 las ROM de Roland en /MT32/ (todos los ficheros cuyo tamano pueda ser el
 *      de una ROM: 32 KB a 1 MB) y las copia a la DDR (C1_ROMS) SIN identificarlas (lo hace el nucleo 1 con Munt: tamano y SHA-1); y busca un SoundFont en /MIDI/ (GM.SF2, o
 *      el primer .sf2) que copia a la DDR (C1_SF2, 48 MB como mucho) solo si hace falta: si el sonido guardado es General MIDI, o si no hay ROM ni sonido elegido.
 *   2. Si hay algo que tocar (ROM, .sf2 u OPL4 con la YRW801): pone a cero el bloque de comunicacion (C1_COM), deja las tablas y la orden CARGAR, escribe el control del PL
 *      (MIDI_BASE+0x20: las interfaces visibles o la captura del OPLL, sin play; el contrato pide que sea antes de MSX_RUN) y lanza el nucleo 1.
 *   3. Lanzar el nucleo 1: se copia core1.bin (incrustado en core1_img.S) a C1_BASE y se escribe esa direccion en 0xFFFFFFF0 + SEV; el nucleo 1 esperaba en la ROM de arranque del
 *      Zynq (WFE sobre esa palabra). Todo por memoria strongly-ordered: sin depender de la coherencia de la SCU.
 *   4. Despues vigila (latido, estado, cargas) y manda ordenes (reset MIDI, volumen, PL nuevo, y CARGAR cuando el panel F12 cambia la entrada o el sonido: midi_pon_*). Sin nada que
 *      tocar: el control del PL queda a 0 y el MSX no ve ninguna interfaz MIDI.
 * Las ROM de Roland y el SoundFont tienen copyright: no estan en el repositorio, las pone el usuario. */
#ifdef MIDI_HOST
#include "midi_host.h"
#else
#include "xil_types.h"
#include "sleep.h"
#include "log.h"
#define DSB()       __asm__ volatile ("dsb" ::: "memory")
#define DIR(a)      ((void *)(a))
extern u64  gt_now(void);
extern void sd_ceder(void);
extern const u8 core1_bin[], core1_bin_end[];                   /* core1_img.S */
static void lanza_hw(u32 entrada)
{
    *(volatile u32 *)0xFFFFFFF0U = entrada;                     /* la ROM de arranque del Zynq: el nucleo 1 espera aqui con WFE */
    DSB();
    __asm__ volatile ("sev");
}
#endif
#include "midi.h"
#include "zx.h"
#include "midi_if.h"

#define MBOX_ESTADO   0x1FF000CCU                               /* bit 16: el PL lleva el MIDI; bit 23: MIDI 2 (18-midi.md 2.0 y 14.1) */
#define MIDI_BASE     0x1FFC0000U
#define MIDI_CTL_LO   (MIDI_BASE + 0x20U)
#define MIDI_CTL_HI   (MIDI_BASE + 0x24U)
#define CTL_TX_EN     (1U << 6)                                 /* mitad alta del control: bits 38, 40 y 41 del contrato, y 42-45 del MIDI 2 */
#define CTL_MM_EN     (1U << 8)
#define CTL_MSX_EN    (1U << 9)
#define CTL_OP_CAP    (1U << 10)
#define CTL_OP_MUTE   (1U << 11)
#define YRW801_BASE   0x0F000000U                               /* la YRW801 en la DDR (03-mapas-memoria.md); la cabecera "CopyrightYAMAHA" esta en +0x1200 */

#define W32(a)        (*(volatile u32 *)DIR(a))
#define COM           ((volatile c1_com_t *)DIR(C1_COM))
#define NENT          64                                        /* entradas de una carpeta que se miran */

extern int tape_file_read(u32 first, u32 size, u32 pos, u8 *dst, u32 n);   /* wavegame.c: lee un fichero por su cadena de clusters */
extern int  cfg_midi_vol(void);                                 /* qspi_cfg.c: el volumen guardado (0..8, 8 = x1) */
extern void cfg_midi_vol_fija(int v);                           /* qspi_cfg.c: lo cambia y lo graba unos segundos despues */
extern int  cfg_midi_entrada(void);                             /* qspi_cfg.c: la entrada guardada (C1_IN_*) */
extern int  cfg_midi_sonido(void);                              /* qspi_cfg.c: el sonido guardado (C1_SND_*, 255 = el primero disponible) */
extern void cfg_midi_ajustes_fija(int entrada, int sonido);     /* qspi_cfg.c: los cambia y los graba unos segundos despues */
extern int  dual_activo(void);                                  /* el perfil Dual no tiene OPL4 */

static fatx_ent ents[NENT];
static u8  bounce[4096] __attribute__((aligned(32)));
static int estado_c0 = MIDI_NO;                                 /* lo que se sabe mientras el nucleo 1 no esta lanzado */
static int lanzado;                                             /* el nucleo 1 esta en marcha */
static u64 t_lanza;                                             /* gt_now() al lanzar */
static u32 hb_visto, ack_pend;
static u64 t_hb;
static int colgado;
static int vol_aplicado;                                         /* el volumen guardado ya se ha mandado al nucleo 1 (el, al arrancar, pone 8: C1_VOL_DEF) */
static int ent_sel = C1_IN_MIDI;                                /* entrada elegida (C1_IN_*) */
static int snd_sel = C1_SND_AUTO;                               /* sonido elegido (C1_SND_*; C1_SND_AUTO = el primero disponible) */
static int orden_pend = -1; static u32 orden_arg;               /* una orden esperando a que el nucleo 1 acabe la anterior */
static int n_roms_vistas;                                       /* ficheros de ROM que dejo la ultima busqueda */
static int sf2_en_tarjeta;                                      /* hay un .sf2 en /MIDI/ */
static u32 sf2_clus, sf2_size;                                  /* su cadena de clusters y su tamano */
static char sf2_nom[13];
static int sf2_cargado;                                         /* esta ya en la DDR (C1_SF2) */

int midi_pl_presente(void) { return (W32(MBOX_ESTADO) & (1U << 16)) != 0U; }
int midi_pl_midi2(void) { return (W32(MBOX_ESTADO) & (1U << 23)) != 0U; }

/* ---- el OPL4 del PL con YRW801: el perfil lo lleva (no el Dual), el PL tiene MIDI 2 y la ROM de ondas esta en la DDR ---- */
static int yrw801_presente(void)
{
    static const char marca[] = "CopyrightYAMAHA";
    const volatile u8 *p = (const volatile u8 *)DIR(YRW801_BASE + 0x1200U);
    for (int i = 0; i < 15; i++) if (p[i] != (u8)marca[i]) return 0;
    return 1;
}
static int opl4_disponible(void) { return midi_pl_midi2() && !dual_activo() && yrw801_presente(); }

static int tam_de_rom(u32 s) { return s == 32768U || s == 65536U || s == 131072U || s == 262144U || s == 524288U || s == 1048576U; }

static int igual_ci(const char *a, const char *b)
{
    for (;; a++, b++) {
        char x = *a, y = *b;
        if (x >= 'a' && x <= 'z') x = (char)(x - 32);
        if (y >= 'a' && y <= 'z') y = (char)(y - 32);
        if (x != y) return 0;
        if (!x) return 1;
    }
}

static int termina_en_sf2(const char *n)                        /* el nombre acaba en .sf2 (sin mirar mayusculas) */
{
    int l = 0;
    while (n[l]) l++;
    return l > 4 && igual_ci(n + l - 4, ".SF2");
}

static void copia_ddr(u32 dst, const u8 *src, u32 n)           /* a la DDR (strongly-ordered): a palabras; el resto de un tamano no multiplo de 4 se rellena con ceros */
{
    volatile u32 *d = (volatile u32 *)DIR(dst);
    const u32 *s = (const u32 *)(const void *)src;
    for (u32 i = 0; i < n / 4U; i++) d[i] = s[i];
    if (n & 3U) {
        u32 w = 0U;
        const u8 *r = src + (n & ~3U);
        for (u32 k = 0; k < (n & 3U); k++) w |= (u32)r[k] << (8U * k);
        d[n / 4U] = w;
    }
}

/* Busca /MT32/ y deja sus ficheros candidatos en C1_ROMS + la tabla en el bloque de comunicacion. Devuelve cuantos (0 = ninguno),
 * o -1 si no hay tarjeta / FAT. */
static int busca_roms(void)
{
    int total, n, i, nroms = 0, carpeta = 0;
    u32 clus = 0, usado = 0;
    volatile c1_com_t *c = COM;
    n = fatx_monta();
    if (n != 1) return -1;
    n = fatx_lista_f(0U, ents, NENT, &total, 1);
    for (i = 0; i < n; i++) if (ents[i].dir && igual_ci(ents[i].nom, "MT32")) { clus = ents[i].clus; carpeta = 1; break; }
    if (!carpeta) { log_str("midi: sin carpeta /MT32/\n"); c->nroms = 0; return 0; }
    n = fatx_lista_f(clus, ents, NENT, &total, 1);
    for (i = 0; i < n && nroms < (int)C1_NROM_MAX; i++) {
        u32 sz = ents[i].size, pos;
        if (ents[i].dir || !tam_de_rom(sz) || usado + sz > C1_ROMS_SZ) continue;
        for (pos = 0; pos < sz; pos += sizeof bounce) {
            u32 k = sz - pos < sizeof bounce ? sz - pos : (u32)sizeof bounce;
            if (!tape_file_read(ents[i].clus, sz, pos, bounce, k)) break;
            copia_ddr(C1_ROMS + usado + pos, bounce, k);
            sd_ceder();                                         /* el MSX no espera los 2 s del proxy mientras se leen 1,5 MB */
        }
        if (pos < sz) { log_str("midi: error leyendo "); log_str(ents[i].nom); log_str("\n"); continue; }
        c->rom[nroms].addr = C1_ROMS + usado;
        c->rom[nroms].size = sz;
        nroms++;
        usado += (sz + 15U) & ~15U;
        log_str("midi: "); log_str(ents[i].nom); log_str(" "); log_dec(sz); log_str(" B\n");
    }
    c->nroms = (u32)nroms;
    return nroms;
}

/* Busca /MIDI/GM.SF2, o el primer .sf2 de /MIDI/ (hasta C1_SF2_SZ): solo anota donde esta (clusters, tamano, nombre); carga_sf2 lo copia. */
static void busca_sf2(void)
{
    int total, n, i, carpeta = 0, k = -1;
    u32 clus = 0;
    sf2_en_tarjeta = 0;
    n = fatx_monta();
    if (n != 1) return;
    n = fatx_lista_f(0U, ents, NENT, &total, 1);
    for (i = 0; i < n; i++) if (ents[i].dir && igual_ci(ents[i].nom, "MIDI")) { clus = ents[i].clus; carpeta = 1; break; }
    if (!carpeta) { log_str("midi: sin carpeta /MIDI/\n"); return; }
    n = fatx_lista_f(clus, ents, NENT, &total, 1);
    for (i = 0; i < n; i++) {
        if (ents[i].dir || ents[i].size < 4096U || ents[i].size > C1_SF2_SZ || !termina_en_sf2(ents[i].nom)) continue;
        if (igual_ci(ents[i].nom, "GM.SF2")) { k = i; break; }
        if (k < 0) k = i;
    }
    if (k < 0) { log_str("midi: sin .sf2 en /MIDI/\n"); return; }
    if (ents[k].clus != sf2_clus || ents[k].size != sf2_size) sf2_cargado = 0;     /* otro fichero que el de la DDR */
    sf2_clus = ents[k].clus; sf2_size = ents[k].size;
    for (i = 0; i < 12 && ents[k].nom[i]; i++) sf2_nom[i] = ents[k].nom[i];
    sf2_nom[i] = 0;
    sf2_en_tarjeta = 1;
    log_str("midi: SoundFont "); log_str(sf2_nom); log_str(" "); log_dec(sf2_size); log_str(" B\n");
}

static int carga_sf2(void)                                      /* lo copia a la DDR (el nucleo 1 NO debe estar tocandolo: parado o sin lanzar) */
{
    volatile c1_com_t *c = COM;
    u32 pos;
    if (!sf2_en_tarjeta) return 0;
    if (sf2_cargado) { c->sf2.addr = C1_SF2; c->sf2.size = sf2_size; return 1; }
    for (pos = 0; pos < sf2_size; pos += sizeof bounce) {
        u32 k = sf2_size - pos < sizeof bounce ? sf2_size - pos : (u32)sizeof bounce;
        if (!tape_file_read(sf2_clus, sf2_size, pos, bounce, k)) { log_str("midi: error leyendo el .sf2\n"); c->sf2.size = 0; return 0; }
        copia_ddr(C1_SF2 + pos, bounce, k);
        sd_ceder();
    }
    c->sf2.addr = C1_SF2; c->sf2.size = sf2_size;
    sf2_cargado = 1;
    log_str("midi: .sf2 en la DDR\n");
    return 1;
}

/* el control del PL (mitad alta) segun la entrada elegida (18-midi.md 14: la tabla de combinaciones). El o4_en lo pone el nucleo 1 (solo con el motor OPL4 abierto) */
static u32 flags_entrada(void)
{
    switch (ent_sel) {
    case C1_IN_MIDI: return CTL_TX_EN | CTL_MM_EN | CTL_MSX_EN;
    case C1_IN_PAC:  return CTL_OP_CAP | CTL_OP_MUTE;           /* el MSX no usa las interfaces MIDI: usa el OPLL, que se captura y se silencia */
    default: return 0U;
    }
}

static void pl_control(u32 hi)                                  /* el control del PL: la mitad alta primero, luego la baja (pcm_wr = 0, play = 0) */
{
    W32(MIDI_CTL_HI) = hi; DSB();
    W32(MIDI_CTL_LO) = 0U; DSB();
}

static u32 hi_actual(void) { return (0x4D49U << 16) | flags_entrada() | (u32)(COM->vol & 15U) | (C1_GAIN_DEF << 4); }   /* 18-midi.md 2.4: firma 'MI' en [63:48]; sin ella el PL toma el control como 0 */

static void orden(u32 cmd, u32 arg)                             /* al bloque; el nucleo 1 la hace y acusa */
{
    volatile c1_com_t *c = COM;
    c->arg = arg; c->cmd = cmd; DSB();
    c->cmd_seq = c->cmd_seq + 1U; DSB();
    ack_pend = 1;
}

static void aplica_ajustes_a_com(void)                          /* lo que el nucleo 1 lee en cada CARGAR */
{
    volatile c1_com_t *c = COM;
    c->ctl_hi = hi_actual();
    c->sonido = (u32)snd_sel; c->entrada = (u32)ent_sel; c->o4_ok = (u32)opl4_disponible();
}

static void lanza_nucleo1(void)
{
    volatile c1_com_t *c = COM;
    u32 n = (u32)(core1_bin_end - core1_bin);
    c->vol = (u32)cfg_midi_vol();
    aplica_ajustes_a_com();
    copia_ddr(C1_BASE, core1_bin, n & ~3U);
    orden(C1_CMD_CARGAR, 0);
    DSB();
    lanza_hw(C1_BASE);
    lanzado = 1; colgado = 0; vol_aplicado = 0; t_lanza = gt_now(); t_hb = t_lanza; hb_visto = 0;
    log_str("midi: nucleo 1 lanzado, imagen "); log_dec(n); log_str(" B\n");
}

static void zero_com(void)
{
    volatile u32 *p = (volatile u32 *)DIR(C1_COM);
    for (u32 i = 0; i < sizeof(c1_com_t) / 4U; i++) p[i] = 0U;
    DSB();
}

/* el .sf2 hace falta ya: sonido elegido = General MIDI, o ninguno elegido y sin ROM de Roland (el nucleo 1 caeria en GM) */
static int quiere_sf2(void) { return sf2_en_tarjeta && (snd_sel == C1_SND_GM || (snd_sel == C1_SND_AUTO && n_roms_vistas <= 0)); }

/* busca, prepara y (si hay algo que tocar) lanza. Con el nucleo 1 ya en marcha solo manda CARGAR con las tablas nuevas */
static void arranca(void)
{
    int r;
    if (lanzado) {                                              /* ya vivo: las tablas se reescriben con el nucleo 1 sin sintetizador o con el abierto */
        volatile c1_com_t *c = COM;
        if (c->cmd_seq != c->ack_seq) return;                   /* esta ocupado con otra orden */
        if (ent_sel == C1_IN_OFF) { aplica_ajustes_a_com(); orden(C1_CMD_PARAR, 0); return; }
        r = busca_roms(); n_roms_vistas = r;                    /* las ROM se copian con el motor abierto (Munt tiene su copia; el GM y el OPL4 no las miran) */
        busca_sf2();
        if (r <= 0 && !sf2_en_tarjeta && !opl4_disponible()) return;   /* tarjeta sin nada que tocar: el motor abierto sigue como esta */
        if (quiere_sf2() && !sf2_cargado) {                     /* el .sf2 se lee en sitio mientras suena el motor GM: hay que pararlo antes de reescribirlo */
            orden(C1_CMD_PARAR, 0);
            for (int i = 0; i < 2000 && c->cmd_seq != c->ack_seq; i++) usleep(500);
            ack_pend = 0;
            carga_sf2();
        } else if (quiere_sf2()) carga_sf2();
        aplica_ajustes_a_com();
        orden(C1_CMD_CARGAR, 0);                                /* otra ROM o la misma, u otro motor: el nucleo 1 reabre el sintetizador */
        return;
    }
    if (ent_sel == C1_IN_OFF) {                                 /* apagado: el MSX no ve ninguna interfaz MIDI y no hay nucleo 1 */
        zero_com(); COM->vol = (u32)cfg_midi_vol();
        pl_control(hi_actual());
        estado_c0 = MIDI_APAGADO;
        return;
    }
    zero_com();
    r = busca_roms();
    if (r < 0) { estado_c0 = MIDI_SIN_TARJETA; n_roms_vistas = 0; if (!opl4_disponible()) return; r = 0; }
    n_roms_vistas = r;
    busca_sf2();
    if (quiere_sf2()) carga_sf2();
    if (r == 0 && !sf2_en_tarjeta && !opl4_disponible()) { estado_c0 = MIDI_SIN_ROM; return; }
    COM->vol = (u32)cfg_midi_vol();                             /* el volumen guardado (por defecto x1) */
    pl_control(hi_actual());                                    /* el contrato: el control antes de soltar MSX_RUN (la ruta de arranque) */
    lanza_nucleo1();
}

void midi_init(void)
{
    int esperas = 0;
    estado_c0 = MIDI_NO; lanzado = 0; sf2_cargado = 0;
    if (perfil_no_msx()) return;                                 /* ZX o CPC: no hay MSX que vea el MIDI */
    while (!midi_pl_presente() && esperas++ < 8) usleep(500);   /* la telemetria del buzon llega cada ~1 ms: da tiempo a verla */
    if (!midi_pl_presente()) { log_str("midi: este PL no lleva MIDI\n"); return; }
    ent_sel = cfg_midi_entrada(); snd_sel = cfg_midi_sonido();
    if (!midi_pl_midi2() && ent_sel == C1_IN_PAC) ent_sel = C1_IN_MIDI;       /* un PL de la Z1.4.12 no captura el OPLL */
    if (!midi_pl_midi2() && snd_sel == C1_SND_OPL4) snd_sel = C1_SND_AUTO;
    arranca();
}

int midi_estado(void)
{
    volatile c1_com_t *c = COM;
    if (!lanzado) return estado_c0;
    if (colgado) return MIDI_ERROR;
    if (ent_sel == C1_IN_OFF && !ack_pend) return MIDI_APAGADO;
    switch (c->state) {
    case C1_ST_ACTIVO: return MIDI_ACTIVO;
    case C1_ST_SIN_ROM: return MIDI_SIN_ROM;
    case C1_ST_ERROR: case C1_ST_EXC: return MIDI_ERROR;
    case C1_ST_ESPERA: return c->magic == C1_MAGIC && c->nroms && !ack_pend ? MIDI_NO : MIDI_CARGANDO;   /* parado (el PL no lleva MIDI) */
    default: return MIDI_CARGANDO;
    }
}

static void manda(u32 cmd, u32 arg);
void midi_poll(void)
{
    volatile c1_com_t *c;
    u64 now;
    if (!lanzado) return;
    c = COM;
    now = gt_now();
    if (ack_pend && c->ack_seq == c->cmd_seq) ack_pend = 0;     /* la orden ha acabado */
    if (!ack_pend && orden_pend >= 0) { u32 o = (u32)orden_pend; orden_pend = -1; orden(o, orden_arg); }
    if (!vol_aplicado && c->magic == C1_MAGIC) {                 /* el nucleo 1 ya esta en marcha: el volumen guardado (qspi_cfg.c), si no es el suyo de fabrica */
        vol_aplicado = 1;
        if ((int)c->vol != cfg_midi_vol()) manda(C1_CMD_VOLUMEN, (u32)cfg_midi_vol());
    }
    if (now - t_hb > (u64)COUNTS_PER_SECOND) {                  /* latido: cada segundo debe haber avanzado */
        u32 hb = c->hb;
        if (c->magic != C1_MAGIC && now - t_lanza > (u64)COUNTS_PER_SECOND * 2U) {
            if (!colgado) log_str("midi: el nucleo 1 no arranca\n");
            colgado = 1;
        } else if (c->magic == C1_MAGIC && hb == hb_visto) {
            if (!colgado) log_str("midi: el nucleo 1 no da senales\n");
            colgado = 1;
        } else colgado = 0;
        hb_visto = hb; t_hb = now;
    }
}

static const char *sin_prefijo(const char *s, const char *p)    /* s sin el prefijo p, o 0 */
{
    while (*p) if (*s++ != *p++) return 0;
    return s;
}

static void nombre_corto(volatile c1_com_t *c, char *out, u32 cap)      /* "MT-32 v1.07", "CM-32L v1.02", "GM GeneralUser GS", "OPL4 YRW801" */
{
    u32 k = 0, j;
    char d[C1_DESCR_MAX];
    const char *v;
    if (c->sonido == C1_SND_OPL4) { const char *s = "OPL4 YRW801"; while (s[k] && k + 1 < cap) { out[k] = s[k]; k++; } out[k] = 0; return; }
    for (j = 0; j < C1_DESCR_MAX - 1U && c->descr[j]; j++) d[j] = c->descr[j];
    d[j] = 0;
    if (c->sonido == C1_SND_GM) {
        out[k++] = 'G'; out[k++] = 'M'; out[k++] = ' ';
        for (j = 0; d[j] && k + 1 < cap; j++) out[k++] = d[j];
        out[k] = 0;
        return;
    }
    /* "MT-32 Control v1.07" -> "MT-32 v1.07"; "CM-32L/LAPC-I Control v1.02" -> "CM-32L v1.02" */
    for (j = 0; d[j] && d[j] != ' ' && d[j] != '/' && k < 12U && k + 1 < cap; j++) out[k++] = d[j];
    v = 0;
    for (j = 0; d[j]; j++) if ((v = sin_prefijo(d + j, " Control ")) != 0) break;
    if (v && *v) { out[k++] = ' '; while (*v && k + 1 < cap) out[k++] = *v++; }
    out[k] = 0;
}

static u32 disp_actual(void)                                    /* los sonidos que se pueden elegir: bit 0 MT-32, 1 CM-32L, 2 General MIDI, 3 OPL4 */
{
    volatile c1_com_t *c = COM;
    u32 d = 0U;
    if (lanzado) d = c->disp & 3U;
    if (sf2_en_tarjeta) d |= 4U;
    if (opl4_disponible()) d |= 8U;
    return d;
}

void midi_info(midi_info_t *i)
{
    volatile c1_com_t *c = COM;
    i->estado = (u8)midi_estado();
    i->corto[0] = 0; i->carga_x10 = i->pico_x10 = i->parciales = i->under = i->over = i->perdidos = i->bytes = 0; i->vol = 0;
    i->entrada = (u8)ent_sel; i->sonido = (u8)snd_sel; i->disp = (u8)disp_actual(); i->pac_ok = (u8)midi_pl_midi2();
    i->sf2 = (u8)sf2_en_tarjeta; i->opll = i->pac_notas = i->o4_aplic = i->o4_rech = 0; i->p99_x10 = 0;
    i->roms = (u8)(n_roms_vistas > 0);
    i->err = i->exc_n = 0; i->exc_lr = i->exc_far = 0;
    if (lanzado && i->estado == MIDI_ERROR) {
        if (c->state == C1_ST_EXC) {
            i->err = 4; i->exc_n = (u8)c->exc[0]; i->exc_lr = c->exc[1];
            i->exc_far = c->exc[0] == 3U ? c->exc[5] : c->exc[3];
        } else if (c->state == C1_ST_ERROR) i->err = 3;
        else if (c->magic != C1_MAGIC) i->err = 1;
        else i->err = 2;
    }
    if (!lanzado || i->estado != MIDI_ACTIVO) return;
    i->sonido = (u8)c->sonido;                                  /* el que suena de verdad (con "el primero disponible" es el que eligio el nucleo 1) */
    nombre_corto(c, i->corto, sizeof i->corto);
    i->carga_x10 = c->load_x10; i->pico_x10 = c->peak_x10; i->parciales = c->parciales; i->p99_x10 = c->p99_x10;
    i->under = c->under; i->over = c->over; i->bytes = c->midi_bytes; i->vol = (u8)c->vol;
    i->opll = c->opll_escr; i->pac_notas = c->pac_notas; i->o4_aplic = c->o4_aplic; i->o4_rech = c->o4_rech;
    i->perdidos = (W32(MIDI_BASE + 0x08U) >> 16) & 0xFFFFU;     /* cabecera 1 [31:16]: bytes que perdio la FIFO interna del PL */
}

static void manda(u32 cmd, u32 arg)
{
    volatile c1_com_t *c = COM;
    if (!lanzado) return;
    if (c->cmd_seq == c->ack_seq && !ack_pend) orden(cmd, arg);
    else { orden_pend = (int)cmd; orden_arg = arg; }
}

void midi_volumen(int vol)
{
    if (vol < 0) vol = 0;
    if (vol > (int)C1_VOL_MAX) vol = (int)C1_VOL_MAX;
    manda(C1_CMD_VOLUMEN, (u32)vol);
}

void midi_vol_cambia(int delta)                                 /* panel F12, flechas / + -: un paso de volumen; lo guarda cfg_midi_vol_fija */
{
    int v = cfg_midi_vol() + delta;
    if (perfil_no_msx()) return;
    if (v < 0) v = 0;
    if (v > (int)C1_VOL_MAX) v = (int)C1_VOL_MAX;
    cfg_midi_vol_fija(v);
    midi_volumen(v);                                            /* sin sintetizador lanzado no hace nada: el valor guardado se aplica al lanzarlo */
}

/* panel F12 (pagina MIDI): cambia la entrada o el sonido y guarda el ajuste; el nucleo 1 se para y vuelve a abrir el motor (CARGAR) */
static void ajustes_cambiados(void)
{
    cfg_midi_ajustes_fija(ent_sel, snd_sel);
    if (!lanzado) { if (ent_sel != C1_IN_OFF || estado_c0 == MIDI_APAGADO) arranca(); return; }
    arranca();
}

void midi_pon_entrada(int e)
{
    if (perfil_no_msx() || !midi_pl_presente()) return;
    if (e < C1_IN_OFF || e > C1_IN_PAC) return;
    if (e == C1_IN_PAC && !midi_pl_midi2()) return;
    if (e == ent_sel) return;
    ent_sel = e;
    ajustes_cambiados();
}

void midi_pon_sonido(int s)
{
    if (perfil_no_msx() || !midi_pl_presente()) return;
    if (s != C1_SND_AUTO && (s < 0 || s > 3 || !(disp_actual() & (1U << s)))) return;       /* lo que no esta no se ofrece */
    if (s == snd_sel) return;
    snd_sel = s;
    ajustes_cambiados();
}

int midi_entrada(void) { return ent_sel; }
int midi_sonido(void) { return snd_sel; }
u32 midi_disp(void) { return disp_actual(); }

void midi_tecla(void)
{
    int e;
    if (perfil_no_msx()) return;                                 /* ZX o CPC: nada que resetear ni buscar */
    e = midi_estado();
    if (e == MIDI_ACTIVO) manda(C1_CMD_RESET, 0);
    else if (e != MIDI_CARGANDO && (e != MIDI_NO || midi_pl_presente())) arranca();     /* sin ROM / sin tarjeta / error: otra busqueda (por si han metido la tarjeta, las ROM o el .sf2) */
}

void midi_busca(void)                                            /* panel F12: otra busqueda de las ROM y del .sf2 (la tarjeta pudo cambiar) */
{
    if (perfil_no_msx() || !midi_pl_presente()) return;
    if (midi_estado() == MIDI_CARGANDO) return;
    sf2_cargado = 0;
    arranca();
}

void midi_pl_resembra(void)
{
    volatile c1_com_t *c;
    if (!lanzado) return;
    c = COM;
    for (int n = 0; !midi_pl_presente() && n < 8; n++) usleep(500);      /* el PL recien cargado tarda ~1 ms en dar su telemetria */
    if (!midi_pl_presente()) { manda(C1_CMD_PARAR, 0); return; }          /* el PL nuevo no lleva MIDI (ZX): el sintetizador se queda parado */
    if (!midi_pl_midi2() && ent_sel == C1_IN_PAC) ent_sel = C1_IN_MIDI;   /* un PL sin MIDI 2 no captura el OPLL */
    c->ctl_hi = hi_actual();
    c->o4_ok = (u32)opl4_disponible();
    manda(C1_CMD_PL, 0);                                                  /* el nucleo 1 reescribe el control y vuelve a empezar con sus anillos */
}
