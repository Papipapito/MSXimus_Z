/* tape.c — CINTA VIRTUAL del MSXimus Z (Z1.1, 18/09/2026).
 *
 * El menu lanza un .tsx o .cas de la SD de TF2 mandando por el puerto 93h 'T','S' + LBA de la particion (4) +
 * cluster de la carpeta (4) + cluster del fichero (4) (wavegame.c recoge el mensaje y llama a tape_start).
 * Aqui se carga el fichero entero en la DDR (TAPE_BUF), se convierte bloque a bloque en PULSOS {nivel, ciclos
 * de 54 MHz} y se van escribiendo en el anillo TP_RING (MBOX+0xA0000, 16384 entradas de 32 bits) por delante
 * del lector del PL (dbg_mailbox_axi: control +0x28 {play, monitor, sin_motor, wr}, telemetria +0xC8 rd).
 * El PL solo hace avanzar la cinta con el motor del casete en marcha (PPI PC4 = 0): como una cinta de verdad,
 * la BIOS la para y la arranca entre bloques y la reproduccion siempre empieza por el principio del bloque.
 *
 * Formatos: TSX (bloques 10, 11, 12, 13, 14, 15, 20, 21, 22, 30, 32, 35, 4B y 5A, semantica de openMSX
 * TsxParser.cc: T-states a 3,5 MHz) y CAS (sincronismo 1F A6 DE BA CC 13 7D 74; cabeceras EA/D0/D3 con piloto
 * largo, datos con piloto corto; 1200 baudios: cero = 2 pulsos de 1463 T, uno = 4 pulsos de 731 T, start 0 +
 * 8 bits LSB + 2 stop 1; validado en placa en el MSXnano).
 *
 * BASIC LIMPIO: al recibir la cinta se pide al PL "sin Nextor" (bit 28 del control): el slot 3-2 desaparece y el
 * MSX arranca con toda la RAM, como uno sin disco (Nextor 2.1 no se salta con SHIFT ni config2 bit 0 vale en
 * caliente: probado 18/09). "Manos" (auto-teclado por el bitmap HID del buzon): al aparecer "Ok" en la pantalla
 * (SCRMOD/NAMBAS de las variables del sistema + tabla de nombres, todo en la DDR) se teclea la orden de carga que
 * pide la primera cabecera: RUN"CAS:" (ASCII), BLOAD"CAS:",R (binario) o CLOAD + RUN (BASIC tokenizado); sin
 * cabecera reconocible, RUN"CAS:". Tiempos con el temporizador global (por JTAG el bucle gira 100x mas rapido).
 * tools/tape.tcl lo maneja desde xsdb.
 *
 * ZX SPECTRUM (perfil ZX, 14/11/2026): el mismo anillo y el mismo generador para los TAP y TZX del Spectrum (seccion "Spectrum: TAP y TZX",
 * tape_zx_*): zx.c elige el fichero (lo lee a TAPE_BUF), reinicia la maquina, teclea la orden de carga y arranca la cinta; aqui se genera,
 * con las pausas de la especificacion TZX y los estados parada / sonando / en pausa / fin. La FPGA lleva el motor (la cinta solo avanza mientras el
 * Spectrum la lee) y el turbo de carga (la maquina y el reproductor suben a xN mientras se lee): aqui las duraciones van SIEMPRE a velocidad real.
 * Con zx = 0 (todo lo demas) nada de eso se ejecuta: el MSX va exactamente como antes.
 *
 * CINTA RAPIDA (18/11/2026, seccion "cinta rapida"; PL: tape_trap.v; docs/tecnica/10-cinta.md apartado 8): el PL atrapa TAPION, TAPIN y TAPIOF
 * de la BIOS. En cada TAPION el ARM mira en que bloque esta la cinta y, si la BIOS sabria leerlo (KCS de 1 bit de arranque a 0, LSB, parada a 1,
 * 2 y 4 pulsos por bit), contesta "rapido" y llena el anillo de BYTES (no pulsos) que el trap de TAPIN entrega al instante; si no, contesta
 * "normal" y la BIOS lee los pulsos de siempre. En TAPIOF (y si un cargador propio lee el CASRD tras una TAPION rapida) la cinta vuelve a
 * pulsos en el byte exacto en que se quedo la carga, asi que lo que venga despues por la via lenta empieza donde toca.
 */
#ifdef TAPE_HOST                                  /* banco en el PC (host_tape_test.c): registros y anillo en arrays */
#include <stdint.h>
typedef uint8_t u8; typedef uint16_t u16; typedef uint32_t u32; typedef uint64_t u64; typedef int32_t s32;
extern u32 host_ctl, host_tel, host_tel2, host_ring[16384]; extern u8 host_buf[1024 * 1024], host_vram[4096];
#define TP_CTL      host_ctl
#define TP_TEL      host_tel
#define TP_TEL2     host_tel2
#define TP_RING     host_ring
#define TAPE_BUF    host_buf
#define VRAM        host_vram
#define TAPE_DSB()  ((void)0)
extern void host_pl_wait(void);                   /* el banco hace correr su PL de mentira mientras el ARM espera */
#define TAPE_WAIT() host_pl_wait()
#else
#include "xil_types.h"
#define REG(a)      (*(volatile u32 *)(a))
#define MBOX        0x1FF00000U
#define TP_CTL      REG(MBOX + 0x28U)
#define TP_TEL      REG(MBOX + 0xC8U)             /* {rd[31:16], 2'b0, flevel[13:8], unr[7:0]} */
#define TP_TEL2     REG(MBOX + 0xCCU)             /* {fetches[31:24], 20'd0, sin_motor, motor, nivel, play} */
#define TP_RING     ((volatile u32 *)(MBOX + 0xA0000U))
#define TAPE_BUF    ((u8 *)0x1FE00000U)           /* el fichero entero (max 1 MB) */
#define VRAM        ((volatile u8 *)0x10280000U)  /* pantalla de texto del V9968 (tabla de nombres en 0) */
#define TAPE_DSB()  __asm__ volatile ("dsb" ::: "memory")
#define TAPE_WAIT() ((void)0)
#endif
#define RING_MASK   16383U
#define LOOKAHEAD   8192U                         /* entradas por delante del PL (media vuelta del anillo) */
#define ZX_LOOKAHEAD 15000U                       /* Spectrum: a x6 la FPGA consume 6 veces mas deprisa; el anillo es de 16384 entradas */
#define ZX_TOPE     8192U                         /* Spectrum: entradas como mucho por vuelta */
#define ZX_NOMORE   0x08000000U                   /* MBOX+0x28 bit 27: no hay mas pulsos por ahora (fin, pausa, parada) */
#define TAPE_MAX    (1024U * 1024U)
#include "zx.h"
#include "inflate.h"

extern void log_str(const char *s);
extern void log_hex(u32 v);
extern void log_dec(u32 v);
extern int  tape_fat_locate(u32 part, u32 dir, u32 file, u32 *size, char *ext3);   /* wavegame.c */
extern int  tape_file_read(u32 first, u32 size, u32 pos, u8 *dst, u32 n);          /* wavegame.c */
extern void kbd_synth_set(const u32 b[4]);                                          /* usb_host.c */
void tape_stop(void);                                                               /* (mas abajo; lo usa tape_zx_carga) */
#ifdef TAPE_HOST
extern u32 host_ms;
#define TAPE_MS() host_ms
#else
extern u32 tusb_time_millis_api(void);                                              /* bsp/support.c: ms reales del temporizador global */
#define TAPE_MS() tusb_time_millis_api()                                          /* (TAPE_MS() del bucle NO vale: bajo JTAG el WFI es un NOP y gira 100x mas rapido) */
#endif

/* ---------------------------------------------------------------- estado */
static u8  *tp;                 /* fichero en la DDR */
static u32  tp_len;
static int  is_cas;
static int  playing, eof_gen;
static u16  wr;                 /* entradas escritas al anillo (mod 65536) */
static u32  pad_n;              /* entradas de relleno {1,1} al final (hasta la rafaga de 32) */
static u32  n_pulses, n_blocks;
static u32  ctl_flags;          /* monitor / sin_motor (bits 30/29) */
static int  cur_level = 1;      /* nivel del proximo pulso al alternar */
static int  last_lvl = 1;       /* nivel de la ultima entrada puesta en el anillo (las pausas del Spectrum lo necesitan) */
static int  zx_sil;             /* Spectrum: lo ultimo puesto en el anillo fue una pausa (zx_silence) */
static u32  zx_last_pause;      /* Spectrum: la pausa (ms) con que acabo el ultimo bloque (0 = bloques encadenados) */
static int  zx_continua;        /* Spectrum: cinta "continua" (sin_motor); si no, "automatica" (motor de la FPGA) */
static int  zx_visto, zx_vivo;  /* Spectrum: la ROM ha leido la cinta desde que arranco / la lee ahora (MBOX+0x60 bits 7:6) */
static int  zx;                 /* 1 = la cinta cargada es del Spectrum (TAP/TZX): tape_poll la lleva zx_tape_poll(), el MSX no la toca */

/* generador: un bloque en curso */
static struct {
    int   active;               /* hay bloque a medias */
    int   phase;                /* 0 piloto, 1 sync1, 2 sync2, 3 datos, 4 pausa, 5 fin */
    u32   off, end;             /* datos del bloque en tp[] */
    u32   pilot_t, pilot_n;     /* piloto: duracion y numero de pulsos */
    u32   sync1, sync2;
    u32   zero_t, one_t;        /* duraciones (T) */
    u32   nzero, none;          /* pulsos por bit */
    u32   nstart, nstop;        /* KCS: bits de arranque/parada */
    u32   startv, stopv, msb;
    u32   lastbits;             /* bits utiles del ultimo byte (bloques Spectrum) */
    u32   pause_ms;
    u32   i, bitn, sub;         /* byte, bit dentro del byte (incluye start/stop), pulso dentro del bit */
    u32   pilot_i, cnt;
    int   direct;               /* bloque 15: nivel explicito por muestra */
    u32   bit_t;
} g;
static u32 blk_off;             /* proximo bloque a abrir en tp[] */

/* ---------------------------------------------------------------- teclado automatico */
static int  keys_phase;         /* 0 nada, 1 SHIFT pulsado, 2 esperando Ok, 3 tecleando, 4 esperando 2o Ok, 5 tecleando RUN, 6 fin */
static u32  keys_t0;
static const char *keys_str;
static u32  keys_i, keys_sub;
static u32  ok_count;
static int  load_kind;          /* 0 ascii RUN"CAS:", 1 binario BLOAD"CAS:",R, 2 basic CLOAD+RUN (por la cabecera) */
static char load_cmd[48];       /* Z1.2: la orden que se teclea al ver Ok (acaba en RETURN) */
static char load_cmd2[24];      /* Z1.2: segunda orden tras el 2o Ok ("CLOAD + RUN" de la ficha, o RUN tras CLOAD/LOAD"CAS:") */
static int  load_run_after;     /* 1 = hay segunda orden (load_cmd2) */
static int  load_from_tsx;      /* 1 = la orden viene del bloque 35 TSX.LOAD del propio TSX (la ficha de tsx.eslamejor) */

static u32 t2cyc(u32 t) { return (u32)(((u64)t * 108U + 3U) / 7U); }   /* T-states (3,5 MHz) -> ciclos de 54 MHz */
static u32 ms2cyc(u32 ms) { return ms * 54000U; }

/* ---------------------------------------------------------------- anillo */
static u32  rq_flags(void);      /* cinta rapida: bits 26..19 del control (mas abajo) */
static int  dry;                /* 1 = el generador recorre la cinta sin escribir el anillo (indice de bloques, recolocar) */
static u32  wabs;               /* entradas escritas al anillo, cuenta de 32 bits (wr son sus 16 bits bajos) */
static int  rq_hold;            /* cinta rapida: los pulsos nuevos de TAPIOF se publican con el ack (ver rq_to_pulses) */
static u16  rq_hold_wr;
static void publish(int play) { TP_CTL = ((u32)play << 31) | ctl_flags | rq_flags() | (rq_hold ? rq_hold_wr : wr); TAPE_DSB(); }
static void ring_put(int level, u32 cyc)
{
    if (dry) return;
    while (cyc > 0x7FFFFFFFU) { TP_RING[wr & RING_MASK] = ((u32)level << 31) | 0x7FFFFFFFU; wr++; wabs++; cyc -= 0x7FFFFFFFU; }
    if (cyc == 0U) cyc = 1U;
    TP_RING[wr & RING_MASK] = ((u32)level << 31) | cyc;
    wr++; wabs++; n_pulses++; last_lvl = level & 1; zx_sil = 0;
}
static void pulse(u32 t)     { ring_put(cur_level, t2cyc(t)); cur_level ^= 1; }   /* un semiperiodo y cambio de nivel */
static void silence(u32 ms)  { if (ms) { ring_put(0, ms2cyc(ms)); cur_level = 1; } }

/* ---------------------------------------------------------------- lectura del fichero */
static u16 rd16(const u8 *p) { return (u16)(p[0] | (p[1] << 8)); }
static u32 rd24(const u8 *p) { return (u32)p[0] | ((u32)p[1] << 8) | ((u32)p[2] << 16); }
static u32 rd32(const u8 *p) { return (u32)p[0] | ((u32)p[1] << 8) | ((u32)p[2] << 16) | ((u32)p[3] << 24); }
static const u8 CAS_SYNC[8] = {0x1F, 0xA6, 0xDE, 0xBA, 0xCC, 0x13, 0x7D, 0x74};
static int cas_sync_at(u32 o) { if (o + 8U > tp_len) return 0; for (int i = 0; i < 8; i++) if (tp[o + i] != CAS_SYNC[i]) return 0; return 1; }
static int is_hdr16(const u8 *d, u8 v) { for (int i = 0; i < 10; i++) if (d[i] != v) return 0; return 1; }

/* ---------------------------------------------------------------- abrir el siguiente bloque */
static void g_kcs_defaults(void)
{
    g.pilot_t = 731U; g.zero_t = 1463U; g.one_t = 731U; g.nzero = 2U; g.none = 4U;
    g.nstart = 1U; g.startv = 0U; g.nstop = 2U; g.stopv = 1U; g.msb = 0U; g.lastbits = 8U; g.direct = 0;
    g.sync1 = g.sync2 = 0U; g.pause_ms = 0U;
}
static void g_begin_data(void) { g.i = 0; g.bitn = 0; g.sub = 0; g.phase = (g.pilot_n ? 0 : (g.sync1 ? 1 : 3)); g.pilot_i = 0; g.active = 1; }

/* devuelve 1 si ha abierto un bloque con pulsos; 0 = fin de cinta */
static int open_next_block(void)
{
    while (blk_off < tp_len) {
        if (is_cas) {
            if (!cas_sync_at(blk_off)) { blk_off++; continue; }
            u32 o = blk_off + 8U, e = o;
            while (e < tp_len && !cas_sync_at(e)) e++;
            g_kcs_defaults();
            g.off = o; g.end = e; blk_off = e;
            g.pilot_n = ((e - o) == 16U && (is_hdr16(tp + o, 0xEA) || is_hdr16(tp + o, 0xD0) || is_hdr16(tp + o, 0xD3))) ? 8000U : 3000U;
            g.pause_ms = 1000U;
            n_blocks++; g_begin_data();
            return 1;
        }
        u8 id = tp[blk_off];
        u32 o = blk_off + 1U;
        switch (id) {
        case 0x10: {                                         /* standard speed (Spectrum) */
            g_kcs_defaults(); g.pause_ms = rd16(tp + o); u32 ln = rd16(tp + o + 2);
            g.pilot_t = 2168U; g.sync1 = 667U; g.sync2 = 735U; g.zero_t = 855U; g.one_t = 1710U; g.nzero = g.none = 2U;
            g.nstart = g.nstop = 0U; g.msb = 1U; g.pilot_n = (ln && tp[o + 4] < 128U) ? 8063U : 3223U;
            g.off = o + 4U; g.end = g.off + ln; blk_off = g.end; cur_level = 0;
            if (!ln) continue; n_blocks++; g_begin_data(); return 1; }
        case 0x11: {                                         /* turbo speed */
            g_kcs_defaults();
            g.pilot_t = rd16(tp + o); g.sync1 = rd16(tp + o + 2); g.sync2 = rd16(tp + o + 4); g.zero_t = rd16(tp + o + 6); g.one_t = rd16(tp + o + 8);
            g.pilot_n = rd16(tp + o + 10); g.lastbits = tp[o + 12] > 8U ? 8U : tp[o + 12]; g.pause_ms = rd16(tp + o + 13); u32 ln = rd24(tp + o + 15);
            g.nzero = g.none = 2U; g.nstart = g.nstop = 0U; g.msb = 1U;
            g.off = o + 18U; g.end = g.off + ln; blk_off = g.end; cur_level = 0;
            if (!ln) continue; n_blocks++; g_begin_data(); return 1; }
        case 0x12: {                                         /* pure tone */
            g_kcs_defaults(); g.pilot_t = rd16(tp + o); g.pilot_n = rd16(tp + o + 2) & ~1U; blk_off = o + 4U;
            g.off = g.end = blk_off; if (!g.pilot_n) continue; n_blocks++; g.phase = 0; g.pilot_i = 0; g.active = 1; g.i = 0; return 1; }
        case 0x13: {                                         /* pulse sequence: se emite entera aqui mismo */
            u32 n = tp[o]; for (u32 k = 0; k < n; k++) pulse(rd16(tp + o + 1U + 2U * k)); blk_off = o + 1U + 2U * n; continue; }
        case 0x14: {                                         /* pure data */
            g_kcs_defaults(); g.zero_t = rd16(tp + o); g.one_t = rd16(tp + o + 2); g.lastbits = tp[o + 4] > 8U ? 8U : tp[o + 4]; g.pause_ms = rd16(tp + o + 5); u32 ln = rd24(tp + o + 7);
            g.nzero = g.none = 2U; g.nstart = g.nstop = 0U; g.msb = 1U; g.pilot_n = 0U;
            g.off = o + 10U; g.end = g.off + ln; blk_off = g.end; if (!ln) continue; n_blocks++; g_begin_data(); return 1; }
        case 0x15: {                                         /* direct recording: nivel explicito por bit */
            g_kcs_defaults(); g.bit_t = rd16(tp + o); g.pause_ms = rd16(tp + o + 2); g.lastbits = tp[o + 4] > 8U ? 8U : tp[o + 4]; u32 ln = rd24(tp + o + 5);
            g.direct = 1; g.pilot_n = 0U; g.nstart = g.nstop = 0U; g.msb = 1U;
            g.off = o + 8U; g.end = g.off + ln; blk_off = g.end; if (!ln) continue; n_blocks++; g_begin_data(); return 1; }
        case 0x20: { u32 ms = rd16(tp + o); silence(ms ? ms : 2000U); blk_off = o + 2U; continue; }
        case 0x21: blk_off = o + 1U + tp[o]; continue;
        case 0x22: blk_off = o; continue;
        case 0x24: blk_off = o + 2U; continue;
        case 0x25: blk_off = o; continue;
        case 0x2A: blk_off = o + 4U; continue;
        case 0x2B: blk_off = o + 5U; continue;
        case 0x30: blk_off = o + 1U + tp[o]; continue;
        case 0x31: blk_off = o + 2U + tp[o + 1]; continue;
        case 0x32: blk_off = o + 2U + rd16(tp + o); continue;
        case 0x33: blk_off = o + 1U + 3U * tp[o]; continue;
        case 0x35: blk_off = o + 16U + 4U + rd32(tp + o + 16); continue;
        case 0x4B: {                                         /* MSX KCS */
            u32 ln = rd32(tp + o);
            g_kcs_defaults();
            g.pause_ms = rd16(tp + o + 4); g.pilot_t = rd16(tp + o + 6); g.pilot_n = rd16(tp + o + 8);
            g.zero_t = rd16(tp + o + 10); g.one_t = rd16(tp + o + 12);
            { u8 bc = tp[o + 14], yc = tp[o + 15];
              g.nzero = (bc >> 4) ? (bc >> 4) : 16U; g.none = (bc & 15U) ? (bc & 15U) : 16U;
              g.nstart = (yc >> 6) & 3U; g.startv = (yc >> 5) & 1U; g.nstop = (yc >> 3) & 3U; g.stopv = (yc >> 2) & 1U; g.msb = yc & 1U; }
            g.off = o + 16U; g.end = o + 4U + ln; blk_off = g.end;
            if (g.end <= g.off && !g.pilot_n) continue;
            n_blocks++; g_begin_data(); return 1; }
        case 0x5A: blk_off = o + 9U; continue;
        default:
            log_str("tp: bloque desconocido "); log_hex(id); log_str(" en "); log_hex(blk_off); log_str(": fin\n");
            blk_off = tp_len; return 0;
        }
    }
    return 0;
}

/* ---------------------------------------------------------------- Spectrum: estado del generador */
/* Pausa del Spectrum como pide la especificacion TZX: tras el ultimo pulso, 1 ms al nivel contrario y el resto a nivel bajo. Despues de
 * una pausa la linea esta baja, asi que el primer pulso del bloque siguiente sube (nivel 1). */
static void zx_silence(u32 ms)
{
    if (!ms) return;
    if (last_lvl == 0) { ring_put(1, ms2cyc(1U)); if (ms > 1U) ring_put(0, ms2cyc(ms - 1U)); }   /* el ultimo pulso fue bajo: 1 ms alto y luego bajo */
    else ring_put(0, ms2cyc(ms));                                                              /* ya fue alto: el nivel contrario es el bajo */
    cur_level = 1; zx_sil = 1; zx_last_pause = ms;
}

static struct {                 /* bloque 0x19 (datos generalizados) */
    u32 pdef, prle, ptot, npp, asp;           /* piloto/sync: tabla de simbolos, entradas PRLE (3 bytes), cuantas, pulsos por simbolo, simbolos */
    u32 ddef, dat, dtot, npd, asd, nb;        /* datos: tabla, flujo de bits, simbolos, pulsos por simbolo, simbolos, bits por simbolo */
    u32 i, rep, sym, k;                       /* entrada actual, repeticiones que quedan, simbolo en curso, pulso dentro del simbolo */
    int in_sym;
} gd;
static struct { const u8 *src; u32 n, pos, rate; } cs;   /* bloque 0x18 (CSW): pulsos por longitud en muestras (RLE) */
#define ZR_CAP      0x80000U                      /* CSW Z-RLE: lo que cabe descomprimido */
#ifdef TAPE_HOST
static u8 zr_buf[ZR_CAP]; static mz_work zr_work;
#else
static u8 zr_buf[ZR_CAP] __attribute__((section(".mp3zx"), aligned(32)));    /* zona con cache del MP3 (mmu.c, lscript.ld): en el Spectrum no suena MP3 */
static mz_work zr_work __attribute__((section(".mp3zx"), aligned(32)));      /* inflate necesita las tablas con cache */
#endif

/* grabacion directa (0x15) del Spectrum: las muestras seguidas del mismo nivel van en UNA entrada del anillo (a x6 una por muestra no da abasto) */
static int dr_nivel(u32 i, u32 b) { return (tp[g.off + i] >> (7U - b)) & 1U; }
static void zx_direct_run(void)
{
    u32 i = g.i, b = g.bitn, n = 0;
    int lv = dr_nivel(i, b);
    for (;;) {
        u32 nb = (g.off + i + 1U == g.end) ? g.lastbits : 8U;
        if (b >= nb) { i++; b = 0; if (g.off + i >= g.end) break; continue; }
        if (dr_nivel(i, b) != lv || n >= 60000U) break;
        n++; b++;
    }
    ring_put(lv, t2cyc(g.bit_t * n)); g.i = i; g.bitn = b;
}

/* un pulso de un simbolo del 0x19: la bandera del simbolo (bits 1:0 del primer byte) manda el nivel del primero; 0 = el contrario del ultimo,
 * 1 = el mismo, 2 = bajo, 3 = alto. Un pulso de 0 T termina el simbolo antes de tiempo. 0 = simbolo acabado. */
static int gd_pulse(u32 def, u32 np, u32 sym)
{
    const u8 *e = tp + def + sym * (1U + 2U * np);
    u32 t;
    if (gd.k == 0U) {
        switch (e[0] & 3U) { case 1: cur_level = last_lvl; break; case 2: cur_level = 0; break; case 3: cur_level = 1; break; default: break; }
    }
    if (gd.k >= np) return 0;
    t = rd16(e + 1U + 2U * gd.k);
    if (!t) return 0;
    pulse(t); gd.k++;
    return 1;
}

/* un pulso mas del bloque en curso; 0 = bloque acabado */
static int gen_step(void)
{
    if (!g.active) return 0;
    switch (g.phase) {
    case 10:                                                 /* 0x19: piloto y sincronismo (PRLE) */
        if (!gd.in_sym) {
            if (gd.rep == 0U) {
                const u8 *e;
                if (gd.i >= gd.ptot) { g.phase = 11; gd.i = 0; gd.rep = 0; return 1; }
                e = tp + gd.prle + 3U * gd.i++;
                gd.sym = e[0]; gd.rep = rd16(e + 1);
                if (gd.sym >= gd.asp) gd.sym = gd.asp - 1U;
                if (gd.rep == 0U) return 1;
            }
            gd.in_sym = 1; gd.k = 0;
        }
        if (!gd_pulse(gd.pdef, gd.npp, gd.sym)) { gd.in_sym = 0; gd.rep--; }
        return 1;
    case 11:                                                 /* 0x19: datos, nb bits por simbolo, MSB primero */
        if (!gd.in_sym) {
            u32 bp, v = 0, b;
            if (gd.i >= gd.dtot) { g.phase = 4; return 1; }
            bp = gd.i * gd.nb;
            for (b = 0; b < gd.nb; b++) v = (v << 1) | ((tp[gd.dat + ((bp + b) >> 3)] >> (7U - ((bp + b) & 7U))) & 1U);
            gd.sym = v < gd.asd ? v : gd.asd - 1U; gd.i++; gd.in_sym = 1; gd.k = 0;
        }
        if (!gd_pulse(gd.ddef, gd.npd, gd.sym)) gd.in_sym = 0;
        return 1;
    case 12: {                                               /* 0x18: CSW, cada byte = muestras del pulso (0 = u32 a continuacion) */
        u32 cnt; u64 c;
        if (cs.pos >= cs.n) { g.phase = 4; return 1; }
        cnt = cs.src[cs.pos++];
        if (!cnt) { if (cs.pos + 4U > cs.n) { g.phase = 4; return 1; } cnt = rd32(cs.src + cs.pos); cs.pos += 4U; }
        c = ((u64)cnt * 54000000U) / (u64)cs.rate;
        ring_put(cur_level, c > 0xFFFFFFFFU ? 0xFFFFFFFFU : (u32)c); cur_level ^= 1;
        return 1; }
    case 0:                                                  /* piloto */
        if (g.pilot_i < g.pilot_n) { pulse(g.pilot_t); g.pilot_i++; return 1; }
        g.phase = g.sync1 ? 1 : 3; return 1;
    case 1: pulse(g.sync1); g.phase = 2; return 1;
    case 2: pulse(g.sync2); g.phase = 3; return 1;
    case 3: {                                                /* datos */
        if (g.off + g.i >= g.end) { g.phase = 4; return 1; }
        u32 nbits_data = (g.off + g.i + 1U == g.end) ? g.lastbits : 8U;
        u32 total = g.nstart + nbits_data + g.nstop;
        if (g.bitn >= total) { g.i++; g.bitn = 0; g.sub = 0; return 1; }
        u32 bit;
        if (g.bitn < g.nstart) bit = g.startv;
        else if (g.bitn < g.nstart + nbits_data) { u32 k = g.bitn - g.nstart; u8 d = tp[g.off + g.i]; bit = g.msb ? ((d >> (7U - k)) & 1U) : ((d >> k) & 1U); }
        else bit = g.stopv;
        if (g.direct) { if (zx) { zx_direct_run(); return 1; } ring_put((int)bit, t2cyc(g.bit_t)); n_pulses++; g.bitn++; return 1; }
        { u32 np = bit ? g.none : g.nzero, t = bit ? g.one_t : g.zero_t;
          pulse(t); g.sub++;
          if (g.sub >= np) { g.sub = 0; g.bitn++; } }
        return 1; }
    case 4:
        if (zx) {                                            /* Spectrum: la pausa de la especificacion (sin el pulso de 2000 T del MSX) */
            if (g.pause_ms) zx_silence(g.pause_ms); else { cur_level = last_lvl ^ 1; zx_last_pause = 0U; }
            g.phase = 5; g.active = 0; return 0;
        }
        if (g.pause_ms) { if (g.sync1 || g.msb) pulse(2000U); silence(g.pause_ms); }
        g.phase = 5; g.active = 0; return 0;
    default: g.active = 0; return 0;
    }
}

/* ---------------------------------------------------------------- Spectrum: TAP y TZX */
/* El Spectrum lleva su propia cinta (zx.c la elige y la arranca; el panel F12 la pausa): el mismo generador de pulsos y el mismo anillo, pero
 * los bloques se abren por zx_open_next() (TAP y TZX 1.20 casi completo), las pausas son las de la especificacion y, con el turbo de carga,
 * el motor y el turbo los lleva la FPGA (bits de MBOX+0x2C que pone zx.c; aqui las duraciones van siempre a velocidad real).
 * Los bloques que se SALTAN: 0x21/0x22 (grupos), 0x28 (seleccion: se toca todo en orden), 0x30-0x35 (informacion), 0x34 y 0x40 (emulador,
 * instantanea) y los desconocidos (TZX 1.20: los 4 bytes siguientes son la longitud). El 0x4B y el CAS son del MSX: aqui son "desconocidos". */
#define ZX_MAXBLK   8192U                         /* bloques que se indexan para 0x23 / 0x26 / 0x27 */
static int  zx_tap;                               /* 1 = TAP, 0 = TZX */
static int  zx_st = ZXC_PARADA;
static int  zx_48k;                               /* 0x2A solo para la cinta en un 48K */
static int  zx_wantstop;                          /* pausa pedida (P / F11): se deja de generar en el siguiente limite de bloque */
static int  zx_fin;                               /* la generacion ha llegado al final del fichero (y no es una pausa) */
static u32  zx_bt[ZX_MAXBLK], zx_nbt;             /* TZX: donde empieza cada bloque */
static int  zx_bt_lleno;                          /* hay mas bloques que entradas en zx_bt */
static u32  blk_idx;                              /* indice del proximo bloque a abrir */
static u32  lp_idx, lp_off, lp_cnt;               /* bucle 0x24 / 0x25 */
static int  call_on;                              /* secuencia 0x26 / 0x27 */
static u32  call_idx, call_n, call_i, call_lst;

/* longitud del cuerpo de un bloque TZX (lo que sigue al id); ~0 = la cabecera del bloque esta cortada. `avail` = bytes que quedan tras el id */
static u32 zx_blk_len(u8 id, const u8 *o, u32 avail)
{
    u64 l;
#define ZX_NEED(n) do { if (avail < (n)) return ~0U; } while (0)
    switch (id) {
    case 0x10: ZX_NEED(4U);  l = 4U + (u64)rd16(o + 2); break;
    case 0x11: ZX_NEED(18U); l = 18U + (u64)rd24(o + 15); break;
    case 0x12: l = 4U; break;
    case 0x13: ZX_NEED(1U);  l = 1U + 2U * (u64)o[0]; break;
    case 0x14: ZX_NEED(10U); l = 10U + (u64)rd24(o + 7); break;
    case 0x15: ZX_NEED(8U);  l = 8U + (u64)rd24(o + 5); break;
    case 0x18: case 0x19: ZX_NEED(4U); l = 4U + (u64)rd32(o); break;
    case 0x20: l = 2U; break;
    case 0x21: ZX_NEED(1U);  l = 1U + (u64)o[0]; break;
    case 0x22: l = 0U; break;
    case 0x23: l = 2U; break;
    case 0x24: l = 2U; break;
    case 0x25: l = 0U; break;
    case 0x26: ZX_NEED(2U);  l = 2U + 2U * (u64)rd16(o); break;
    case 0x27: l = 0U; break;
    case 0x28: ZX_NEED(2U);  l = 2U + (u64)rd16(o); break;
    case 0x2A: l = 4U; break;
    case 0x2B: l = 5U; break;
    case 0x30: ZX_NEED(1U);  l = 1U + (u64)o[0]; break;
    case 0x31: ZX_NEED(2U);  l = 2U + (u64)o[1]; break;
    case 0x32: ZX_NEED(2U);  l = 2U + (u64)rd16(o); break;
    case 0x33: ZX_NEED(1U);  l = 1U + 3U * (u64)o[0]; break;
    case 0x34: l = 8U; break;
    case 0x35: ZX_NEED(20U); l = 20U + (u64)rd32(o + 16); break;
    case 0x40: ZX_NEED(4U);  l = 4U + (u64)rd24(o + 1); break;
    case 0x5A: l = 9U; break;
    default:   ZX_NEED(4U);  l = 4U + (u64)rd32(o); break;       /* TZX 1.20: id desconocido, los 4 bytes siguientes son la longitud */
    }
#undef ZX_NEED
    return l > 0xFFFFFFF0U ? 0xFFFFFFF0U : (u32)l;
}

/* salto a un bloque por su indice (0x23, 0x26, 0x27); 0 = fuera de la cinta (el llamador lo ignora) */
static int zx_jump(s32 t)
{
    if (zx_tap || t < 0 || (u32)t > zx_nbt) return 0;
    if ((u32)t == zx_nbt) { if (zx_bt_lleno) return 0; blk_off = tp_len; blk_idx = (u32)t; return 1; }
    blk_off = zx_bt[t]; blk_idx = (u32)t;
    return 1;
}

static void zx_std_timings(void)                  /* velocidad normal del Spectrum: piloto, sincronismo, bits (T-states) */
{
    g.pilot_t = 2168U; g.sync1 = 667U; g.sync2 = 735U; g.zero_t = 855U; g.one_t = 1710U; g.nzero = g.none = 2U;
    g.nstart = g.nstop = 0U; g.msb = 1U; g.lastbits = 8U;
}

/* abre el siguiente bloque: 1 = hay pulsos que generar (g.active) o se ha emitido algo suelto; 0 = fin de la cinta; 2 = parar la cinta (0x20 con
 * pausa 0, 0x2A en un 48K: queda en pausa hasta que el usuario la reanude) */
static int zx_open_next(void)
{
    u32 guard = 0;
    while (blk_off < tp_len) {
        u32 pos = blk_off, idx = blk_idx;
        u8 id; const u8 *o; u32 avail, ln, dl, have;
        if (++guard > 500000U) { log_str("tp: la cinta da vueltas sin pulsos: fin\n"); blk_off = tp_len; return 0; }
        if (zx_tap) {                                        /* TAP: {longitud u16, datos}, todos a velocidad normal con 1 s de pausa */
            if (pos + 2U > tp_len) break;
            dl = rd16(tp + pos);
            if (dl > tp_len - pos - 2U) dl = tp_len - pos - 2U;        /* TAP cortado: lo que haya */
            blk_off = pos + 2U + dl; blk_idx = idx + 1U;
            if (!dl) continue;
            g_kcs_defaults(); zx_std_timings(); g.pause_ms = 1000U;
            g.pilot_n = tp[pos + 2U] < 128U ? 8063U : 3223U;
            g.off = pos + 2U; g.end = g.off + dl;
            n_blocks++; g_begin_data(); return 1;
        }
        id = tp[pos]; o = tp + pos + 1U; avail = tp_len - pos - 1U;
        ln = zx_blk_len(id, o, avail);
        if (ln == ~0U) { log_str("tp: bloque "); log_hex(id); log_str(" cortado: fin\n"); blk_off = tp_len; return 0; }
        if (ln > avail && !(id == 0x10 || id == 0x11 || id == 0x14 || id == 0x15)) { log_str("tp: bloque "); log_hex(id); log_str(" cortado: fin\n"); blk_off = tp_len; return 0; }
        blk_off = ln > avail ? tp_len : pos + 1U + ln; blk_idx = idx + 1U;
        switch (id) {
        case 0x10:                                           /* velocidad normal, con su pausa */
            dl = rd16(o + 2); have = avail - 4U; if (dl > have) dl = have;
            g_kcs_defaults(); zx_std_timings(); g.pause_ms = rd16(o);
            g.off = pos + 5U; g.end = g.off + dl;
            if (!dl) { zx_silence(g.pause_ms); g.active = 0; return 1; }
            g.pilot_n = o[4] < 128U ? 8063U : 3223U;
            n_blocks++; g_begin_data(); return 1;
        case 0x11:                                           /* velocidad turbo */
            dl = rd24(o + 15); have = avail - 18U; if (dl > have) dl = have;
            g_kcs_defaults(); zx_std_timings();
            g.pilot_t = rd16(o); g.sync1 = rd16(o + 2); g.sync2 = rd16(o + 4); g.zero_t = rd16(o + 6); g.one_t = rd16(o + 8);
            g.pilot_n = rd16(o + 10); g.lastbits = (o[12] && o[12] <= 8U) ? o[12] : 8U; g.pause_ms = rd16(o + 13);
            g.off = pos + 19U; g.end = g.off + dl;
            if (!dl) { zx_silence(g.pause_ms); g.active = 0; return 1; }
            n_blocks++; g_begin_data(); return 1;
        case 0x12:                                           /* tono puro */
            g_kcs_defaults(); zx_std_timings(); g.pilot_t = rd16(o); g.pilot_n = rd16(o + 2); g.sync1 = g.sync2 = 0U; g.pause_ms = 0U;
            g.off = g.end = pos + 5U;
            if (!g.pilot_n) continue;
            n_blocks++; g_begin_data(); return 1;
        case 0x13: {                                         /* secuencia de pulsos */
            u32 n = o[0], k;
            for (k = 0; k < n; k++) pulse(rd16(o + 1U + 2U * k));
            zx_last_pause = 0U; g.active = 0; return 1; }
        case 0x14:                                           /* datos puros */
            dl = rd24(o + 7); have = avail - 10U; if (dl > have) dl = have;
            g_kcs_defaults(); zx_std_timings(); g.zero_t = rd16(o); g.one_t = rd16(o + 2); g.lastbits = (o[4] && o[4] <= 8U) ? o[4] : 8U; g.pause_ms = rd16(o + 5);
            g.pilot_n = 0U; g.sync1 = g.sync2 = 0U;
            g.off = pos + 11U; g.end = g.off + dl;
            if (!dl) { zx_silence(g.pause_ms); g.active = 0; return 1; }
            n_blocks++; g_begin_data(); return 1;
        case 0x15:                                           /* grabacion directa: un nivel por muestra */
            dl = rd24(o + 5); have = avail - 8U; if (dl > have) dl = have;
            g_kcs_defaults(); g.bit_t = rd16(o); g.pause_ms = rd16(o + 2); g.lastbits = (o[4] && o[4] <= 8U) ? o[4] : 8U;
            g.direct = 1; g.pilot_n = 0U; g.nstart = g.nstop = 0U; g.msb = 1U;
            g.off = pos + 9U; g.end = g.off + dl;
            if (!dl) { zx_silence(g.pause_ms); g.active = 0; return 1; }
            n_blocks++; g_begin_data(); return 1;
        case 0x18: {                                         /* CSW: RLE (1) o Z-RLE (2, zlib) */
            u32 len = rd32(o), rate, comp, cl;
            g_kcs_defaults();
            if (len < 10U) continue;
            g.pause_ms = rd16(o + 4); rate = rd24(o + 6); comp = o[9]; cl = len - 10U;
            if (!rate || !cl || (comp != 1U && comp != 2U)) { log_str("tp: CSW no valido\n"); zx_silence(g.pause_ms); g.active = 0; return 1; }
            cs.rate = rate; cs.pos = 0;
            if (comp == 1U) { cs.src = o + 14U; cs.n = cl; }
            else {
                u32 n = 0; int r = mx_zlib(o + 14U, cl, zr_buf, ZR_CAP, &n, &zr_work);
                if (r != MZ_OK) { log_str("tp: CSW Z-RLE no se descomprime ("); log_dec((u32)-r); log_str(")\n"); zx_silence(g.pause_ms); g.active = 0; return 1; }
                cs.src = zr_buf; cs.n = n;
            }
            g.phase = 12; g.active = 1; n_blocks++; return 1; }
        case 0x19: {                                         /* datos generalizados: tablas de simbolos de piloto y de datos */
            u32 len = rd32(o), totp, totd, npp, asp, npd, asd, nb = 0, p = 18U, sz, base = (u32)(o - tp);
            u64 fin = 4U + (u64)len;
            g_kcs_defaults();
            if (len < 14U) continue;
            g.pause_ms = rd16(o + 4); totp = rd32(o + 6); npp = o[10]; asp = o[11] ? o[11] : 256U;
            totd = rd32(o + 12); npd = o[16]; asd = o[17] ? o[17] : 256U;
            while ((1U << nb) < asd) nb++;
            gd.ptot = gd.dtot = 0U; gd.i = 0U; gd.rep = 0U; gd.in_sym = 0;
            if (totp) {
                sz = asp * (1U + 2U * npp);
                if ((u64)p + sz + 3U * (u64)totp > fin) { log_str("tp: 0x19 con el piloto fuera del bloque\n"); zx_silence(g.pause_ms); g.active = 0; return 1; }
                gd.pdef = base + p; gd.prle = gd.pdef + sz; gd.ptot = totp; gd.npp = npp; gd.asp = asp;
                p += sz + 3U * totp;
            }
            if (totd) {
                u64 ds = ((u64)nb * totd + 7U) / 8U;
                sz = asd * (1U + 2U * npd);
                if ((u64)p + sz + ds > fin) { log_str("tp: 0x19 con los datos fuera del bloque\n"); zx_silence(g.pause_ms); g.active = 0; return 1; }
                gd.ddef = base + p; gd.dat = gd.ddef + sz; gd.dtot = totd; gd.npd = npd; gd.asd = asd; gd.nb = nb;
            }
            if (!gd.ptot && !gd.dtot) { zx_silence(g.pause_ms); g.active = 0; return 1; }
            g.phase = gd.ptot ? 10 : 11; g.active = 1; n_blocks++; return 1; }
        case 0x20: {                                         /* pausa; con 0 ms, parar la cinta */
            u32 ms = rd16(o);
            if (!ms) { if (zx_continua) return 2; continue; }       /* parar la cinta: solo en "continua"; con el motor automatico se ignora */
            zx_silence(ms); g.active = 0; return 1; }
        case 0x23: { s32 t = (s32)idx + (s32)(s16)rd16(o); (void)zx_jump(t); continue; }   /* salto relativo (en bloques; 0 = este, 1 = el siguiente) */
        case 0x24: lp_idx = idx + 1U; lp_off = blk_off; lp_cnt = rd16(o); if (!lp_cnt) lp_cnt = 1U; continue;
        case 0x25: if (lp_cnt > 1U) { lp_cnt--; blk_off = lp_off; blk_idx = lp_idx; } else lp_cnt = 0U; continue;
        case 0x26: {                                         /* llamada a una secuencia de bloques: cada uno corre hasta su 0x27 */
            u32 n = rd16(o);
            if (!n) continue;
            call_on = 1; call_idx = idx; call_n = n; call_i = 0U; call_lst = (u32)(o - tp) + 2U;
            if (!zx_jump((s32)idx + (s32)(s16)rd16(tp + call_lst))) call_on = 0;
            continue; }
        case 0x27:
            if (call_on) {
                call_i++;
                if (call_i < call_n && !zx_jump((s32)call_idx + (s32)(s16)rd16(tp + call_lst + 2U * call_i))) call_i = call_n;
                if (call_i >= call_n) { call_on = 0; (void)zx_jump((s32)call_idx + 1); }
            }
            continue;
        case 0x2A: if (zx_48k && zx_continua) return 2; continue;   /* parar la cinta si es un 48K (solo en "continua") */
        case 0x2B: last_lvl = o[4] ? 1 : 0; cur_level = last_lvl ^ 1; continue;   /* nivel de la linea (el primer pulso siguiente es el contrario) */
        default: continue;                                   /* 0x21 0x22 0x28 0x30-0x35 0x40 0x5A y los desconocidos: se saltan */
        }
    }
    return 0;
}

/* El control del Spectrum se publica SIEMPRE con esta funcion: play, sin_motor (cinta "continua") y el bit 27 = "no hay mas pulsos por ahora" (fin de
 * cinta ya generado, pausa, parada: la FPGA no congela al Spectrum con la FIFO vacia) en la MISMA escritura que wr. Con play = 0 el bit 27 va a 1. */
static void zx_publish(int play)
{
    ctl_flags = (zx_continua ? 0x20000000U : 0U) | ((eof_gen || !play) ? ZX_NOMORE : 0U);
    publish(play);
}

/* genera pulsos hasta ZX_LOOKAHEAD entradas por delante del PL (a x6 la FPGA gasta 6 veces mas deprisa) y publica */
static void zx_genera(void)
{
    u16 rd = (u16)(TP_TEL >> 16);
    u32 written = 0, it = 0;
    while ((u16)(wr - rd) < ZX_LOOKAHEAD && written < ZX_TOPE && it++ < 100000U) {   /* it: un bloque degenerado (millones de simbolos vacios) no cuelga el bucle */
        u16 w0 = wr;
        if (!gen_step()) {
            int r;
            if (zx_wantstop && zx_last_pause > 0U) { eof_gen = 1; zx_fin = 0; zx_wantstop = 0; break; }   /* P / F11: solo tras un bloque con pausa (no entre bloques encadenados) */
            r = zx_open_next();
            if (r == 0) { eof_gen = 1; zx_fin = 1; break; }
            if (r == 2) { eof_gen = 1; zx_fin = 0; zx_wantstop = 0; log_str("tp: la cinta pide pararse\n"); break; }
        }
        written += (u16)(wr - w0);
    }
    if (eof_gen) {                                           /* se acaba (o se para) con el flanco final y un silencio aunque el ultimo bloque no tuviera pausa */
        if (!zx_sil) zx_silence(2U);
        pad_n = 0; while (wr & 31U) { ring_put(last_lvl, 1U); pad_n++; }   /* relleno hasta la rafaga de 32 AL NIVEL QUE TIENE LA LINEA (a 1 meteria un flanco falso tras una pausa baja) */
        log_str("tp: generado hasta el "); log_dec(zx_fin ? 100U : blk_off * 100U / (tp_len ? tp_len : 1U)); log_str(" %\n");
    }
    zx_publish(1);
}

/* un tick de la cinta del Spectrum (el bucle principal, via tape_poll) */
static void zx_tape_poll(void)
{
    u32 t;
    int vacia;
    if (zx_st != ZXC_SONANDO) return;
    if (!eof_gen) { zx_genera(); return; }
    t = TP_TEL;                                              /* generado todo lo que tocaba: queda esperar a que el Spectrum lo lea */
    vacia = (u16)(t >> 16) == wr && ((t >> 8) & 63U) == 0U;  /* tp_flevel (+0xC8 [13:8]) cuenta palabras de 64 bits (2 entradas): vacia de verdad = 0 */
    if (vacia || (zx_visto && !zx_vivo)) {                   /* o la ROM leyo la cinta y hace mas de 3 s que no la lee: lo que quede en la FIFO es silencio que nadie va a pedir */
        if (zx_fin) { zx_st = ZXC_FIN; playing = 0; zx_publish(0); log_str("tp: fin\n"); }
        else { zx_st = ZXC_PAUSA; zx_publish(1); log_str("tp: en pausa\n"); }
    }
}

/* prepara la cinta: el fichero ya esta en TAPE_BUF. 2 = TZX, 1 = TAP, 0 = no vale */
int tape_zx_carga(u32 size, int es48k)
{
    tape_stop();
    zx = 0; zx_st = ZXC_PARADA; eof_gen = 1; zx_publish(0);
    if (size < 3U || size > TAPE_MAX) return 0;
    tp = TAPE_BUF; tp_len = size; is_cas = 0; zx_48k = es48k;
    zx_nbt = 0; zx_bt_lleno = 0;
    if (size >= 10U && tp[0] == 'Z' && tp[1] == 'X' && tp[2] == 'T' && tp[3] == 'a' && tp[4] == 'p' && tp[5] == 'e' && tp[6] == '!' && tp[7] == 0x1AU) {
        u32 off = 10U;
        zx_tap = 0;
        while (off < tp_len) {                               /* indice de bloques: los saltos y las llamadas van por indice */
            u32 avail = tp_len - off - 1U, ln;
            if (zx_nbt == ZX_MAXBLK) { zx_bt_lleno = 1; break; }
            zx_bt[zx_nbt++] = off;
            ln = zx_blk_len(tp[off], tp + off + 1U, avail);
            if (ln == ~0U || ln > avail) break;
            off += 1U + ln;
        }
    } else {
        u32 l0 = rd16(tp);                                   /* TAP: el primer bloque tiene que caber (un fichero cualquiera con la extension no vale) */
        if (l0 == 0U || 2U + l0 > tp_len) return 0;
        zx_tap = 1;
    }
    zx = 1; n_blocks = 0; n_pulses = 0;
    log_str(zx_tap ? "tp: TAP " : "tp: TZX "); log_dec(size); log_str(" bytes\n");
    return zx_tap ? 1 : 2;
}

/* arranca desde el principio (parada / fin) o reanuda (en pausa). Con el motor automatico de la FPGA la cinta no se mueve hasta que el Spectrum
 * la lee, asi que se arranca ya, con los primeros pulsos escritos; el turbo lo aplica la FPGA (zx.c deja los bits de MBOX+0x2C puestos) */
int tape_zx_play(void)
{
    if (!zx) return 0;
    if (zx_st == ZXC_SONANDO) return 1;
    if (zx_st != ZXC_PAUSA) {                                /* parada o fin: desde el principio */
        blk_off = zx_tap ? 0U : 10U; blk_idx = 0U; lp_cnt = 0U; call_on = 0; g.active = 0;
        wr = (u16)(TP_TEL >> 16);                            /* el anillo arranca donde lo dejo el PL */
        cur_level = 0; last_lvl = 1; n_pulses = 0; n_blocks = 0; zx_last_pause = 0U; zx_sil = 0;
        zx_visto = 0; zx_vivo = 0;
    }
    eof_gen = 0; zx_wantstop = 0; zx_fin = 0;
    playing = 1; zx_st = ZXC_SONANDO;
    zx_genera();                                             /* los primeros pulsos ya estan en el anillo cuando se publica play = 1 */
    log_str("tp: suena\n");
    return 1;
}

/* P / F11: pide la pausa (en el siguiente bloque con pausa); si ya estaba pedida o la cinta se esta vaciando para pararse, la cancela */
void tape_zx_pausa(void)
{
    if (!zx || zx_st != ZXC_SONANDO || zx_fin) return;
    if (zx_wantstop) { zx_wantstop = 0; return; }
    if (eof_gen) { eof_gen = 0; zx_publish(1); return; }
    zx_wantstop = 1;
}

void tape_zx_para(void)
{
    tape_stop();
    zx_st = ZXC_PARADA; zx_wantstop = 0; eof_gen = 1;
    zx_publish(0);                                           /* bit 27 a 1: la FPGA no congela al Spectrum esperando pulsos */
}

/* cinta "continua" (sin_motor: anda siempre y las ordenes de parar del TZX vuelven a valer) o "automatica" (motor de la FPGA) */
void tape_zx_continua(int c)
{
    zx_continua = c ? 1 : 0;
    if (zx) zx_publish(playing);
}
/* zx.c, cada vuelta: MBOX+0x60 bits 7 y 6 (el Spectrum lee la cinta / la ha leido en los ultimos 3 s) */
void tape_zx_lectura(int vivo) { zx_vivo = vivo ? 1 : 0; if (vivo) zx_visto = 1; }

int  tape_zx_estado(void) { return zx ? zx_st : ZXC_PARADA; }
int  tape_zx_pendiente(void) { return zx && zx_st == ZXC_SONANDO && !zx_fin && (zx_wantstop || eof_gen); }
void tape_zx_progreso(u32 *num, u32 *den)
{
    *den = zx ? tp_len : 0U;
    *num = !zx || zx_st == ZXC_PARADA ? 0U : zx_st == ZXC_FIN ? tp_len : (blk_off < tp_len ? blk_off : tp_len);
}

/* ---------------------------------------------------------------- pantalla y teclas */
/* la pantalla de texto: SCRMOD (FCAFh), NAMBAS (F922h) y LINL40 (F3AEh) de las variables del sistema (RAM de la
 * pagina 3 en la DDR 0x10800000) -> tabla de nombres en VRAM + NAMBAS, 40/80 columnas en SCREEN 0 y 32 en SCREEN 1
 * (el BASIC de este MSX2+ arranca en SCREEN 1: "Ok" en la tabla de nombres de 1800h) */
#ifdef TAPE_HOST
extern u8 host_ram3[16384];
#define RAM3(a) host_ram3[(a) - 0xC000U]
#else
#define RAM3(a) (*(volatile u8 *)(0x10800000U + ((a) - 0xC000U)))
#endif
static u32 count_ok(void)
{
    u32 n = 0, scrmod = RAM3(0xFCAFU), nambas = (u32)RAM3(0xF922U) | ((u32)RAM3(0xF923U) << 8), cols = RAM3(0xF3AEU);
    if (scrmod > 1U) return 0;
    if (scrmod == 1U) cols = 32U;
    if (cols < 32U || cols > 80U || nambas > 0x3F000U) return 0;
    for (u32 r = 0; r < 24U; r++) {                         /* fila = espacios, "Ok", espacios (SCREEN 1 sangra 2 columnas) */
        const volatile u8 *row = VRAM + nambas + r * cols;
        u32 c = 0;
        while (c < 4U && row[c] == ' ') c++;
        if (row[c] == 'O' && row[c + 1] == 'k' && row[c + 2] == ' ' && row[c + 3] == ' ' && row[c + 4] == ' ') n++;
    }
    return n;
}
static void kbd_bits(u32 b[4], u32 code) { b[code >> 5] |= 1U << (code & 31U); }
static int char2hid(char c, u32 *code, u32 *shift)
{
    *shift = 0;
    if (c >= 'a' && c <= 'z') { *code = 4U + (u32)(c - 'a'); return 1; }
    if (c >= 'A' && c <= 'Z') { *code = 4U + (u32)(c - 'A'); *shift = 1; return 1; }
    if (c == '0') { *code = 39U; return 1; }
    if (c >= '1' && c <= '9') { *code = 30U + (u32)(c - '1'); return 1; }
    switch (c) {
    case ' ': *code = 44U; return 1;   case '\r': *code = 40U; return 1;
    case '"': *code = 52U; *shift = 1; return 1;   case ':': *code = 51U; *shift = 1; return 1;
    case ',': *code = 54U; return 1;   case '.': *code = 55U; return 1;
    /* Z1.2: el resto de lo que puede traer un TSX.LOAD (teclado MSX: shift+8 = *, shift+9 = (, shift+0 = ), shift+= = +) */
    case ';': *code = 51U; return 1;   case '\'': *code = 52U; return 1;
    case '-': *code = 45U; return 1;   case '=': *code = 46U; return 1;   case '/': *code = 56U; return 1;
    case '(': *code = 38U; *shift = 1; return 1;   case ')': *code = 39U; *shift = 1; return 1;
    case '*': *code = 37U; *shift = 1; return 1;   case '+': *code = 46U; *shift = 1; return 1;
    case '&': *code = 36U; *shift = 1; return 1;   case '$': *code = 33U; *shift = 1; return 1;
    case '_': *code = 45U; *shift = 1; return 1;   case '!': *code = 30U; *shift = 1; return 1;
    default: return 0;
    }
}
static void keys_type_start(const char *s) { keys_str = s; keys_i = 0; keys_sub = 0; keys_t0 = TAPE_MS(); }
/* devuelve 1 mientras teclea */
static int keys_type_step(void)
{
    u32 b[4] = {0, 0, 0, 0};
    char c = keys_str[keys_i];
    if (!c) { kbd_synth_set(b); return 0; }
    if (keys_sub == 0) {                                     /* pulsar */
        u32 code, sh; if (char2hid(c, &code, &sh)) { kbd_bits(b, code); if (sh) kbd_bits(b, 105U); }
        kbd_synth_set(b); keys_sub = 1; keys_t0 = TAPE_MS();
    } else if (keys_sub == 1 && (u32)(TAPE_MS() - keys_t0) >= 90U) {   /* soltar */
        kbd_synth_set(b); keys_sub = 2; keys_t0 = TAPE_MS();
    } else if (keys_sub == 2 && (u32)(TAPE_MS() - keys_t0) >= 60U) { keys_i++; keys_sub = 0; }
    return 1;
}

/* ---------------------------------------------------------------- TSX.LOAD (bloque 35) */
/* makeTSX deja al principio del TSX bloques 35 ("custom info": clave de 10 bytes + {u32 len, valor}) con la ficha
 * de la cinta: TSX.RIPPER, TOSEC.NAME y TSX.LOAD = la orden de carga (RUN"CAS:" / BLOAD"CAS:",R / CLOAD...). Es la
 * misma que muestra tsx.eslamejor, asi que las manos la teclean tal cual en vez de adivinarla por la cabecera. */
static u32 tsx_blk_len(u8 id, const u8 *o)   /* longitud del cuerpo (tras el id), como el generador; ~0 = desconocido */
{
    switch (id) {
    case 0x10: return 4U + rd16(o + 2);         case 0x11: return 18U + rd24(o + 15);
    case 0x12: return 4U;                       case 0x13: return 1U + 2U * o[0];
    case 0x14: return 10U + rd24(o + 7);        case 0x15: return 8U + rd24(o + 5);
    case 0x20: return 2U;                       case 0x21: return 1U + o[0];
    case 0x22: return 0U;                       case 0x24: return 2U;
    case 0x25: return 0U;                       case 0x2A: return 4U;
    case 0x2B: return 5U;                       case 0x30: return 1U + o[0];
    case 0x31: return 2U + o[1];                case 0x32: return 2U + rd16(o);
    case 0x33: return 1U + 3U * o[0];           case 0x35: return 20U + rd32(o + 16);
    case 0x4B: return 4U + rd32(o);             case 0x5A: return 9U;
    default:   return 0xFFFFFFFFU;
    }
}
static int tsx_find_load(char *dst, u32 cap)
{
    u32 off = 10U;
    while (off + 21U < tp_len) {
        u8 id = tp[off]; const u8 *o = tp + off + 1U;
        u32 ln = tsx_blk_len(id, o);
        if (ln == 0xFFFFFFFFU || off + 1U + ln > tp_len) return 0;
        if (id == 0x35 && o[0] == 'T' && o[1] == 'S' && o[2] == 'X' && o[3] == '.' && o[4] == 'L' && o[5] == 'O' && o[6] == 'A' && o[7] == 'D') {
            u32 vl = rd32(o + 16), n = 0; const u8 *v = o + 20;
            while (n < vl && n + 1U < cap && v[n] >= ' ' && v[n] < 127U) { dst[n] = (char)v[n]; n++; }
            while (n && dst[n - 1] == ' ') n--;
            dst[n] = 0;
            return n > 0;
        }
        off += 1U + ln;
    }
    return 0;
}
static void log_cmd(const char *s) { char b[2] = {0, 0}; while (*s && *s != '\r') { b[0] = *s++; log_str(b); } }

/* ---------------------------------------------------------------- cinta rapida (18/11/2026) */
/* Indice de bloques: el mismo recorrido que el generador (open_next_block en seco), asi que el bloque k del indice es el k-esimo que abre la
 * reproduccion. `resume` = donde empieza a buscarlo el generador (incluye las pausas e informacion de delante), [off, end) = sus bytes.
 * std = la BIOS lo leeria: lo puede servir el trap de TAPIN como bytes. */
#define TQ_EN       0x04000000U                   /* MBOX+0x28 bit 26: cinta rapida (el PL atrapa TAPION; TAPIN y TAPIOF solo en modo bytes) */
#define TQ_BYTES    0x02000000U                   /* bit 25: el anillo lleva bytes {tipo[31:30], dato[7:0]}, no pulsos */
#define TQ_DATO     0x00000000U                   /* tipos de entrada en modo bytes */
#define TQ_ERROR    0x40000000U
#define TQ_RELLENO  0xC0000000U
#define TQ_MAXB     1024U
#define FP_NADA     0xFFFFFFFFU                   /* fpos: relleno */
#define FP_ERROR    0xFFFFFFFEU                   /* fpos: la entrada de error */
#define PMAP_N      32U
static struct { u32 resume, off, end; u8 std; } tq_b[TQ_MAXB];
static u32  tq_nb;                                /* bloques en el indice */
static int  rq_on = 1;                            /* opcion: cinta rapida (por defecto si) */
static int  rq_loaded;                            /* hay una cinta del MSX puesta: el PL puede atrapar */
static int  rq_mode;                              /* 0 = pulsos (la BIOS o un cargador propio leen el CASRD), 1 = bytes */
static u32  rq_res, rq_ack, rq_seq;               /* respuesta publicada (0 rapido, 1 error, 2 normal), peticion contestada, ultima vista */
static u32  rq_ion_bi = 0xFFFFFFFFU;              /* bloque de la ultima TAPION rapida (su piloto ya se ha "leido") */
static u32  next_bi, g_bi;                        /* indice del proximo bloque que abrira el generador / del abierto */
static u32  fb, fk; static int f_eof;             /* modo bytes: proximo byte a escribir (bloque, desplazamiento) y si ya se ha escrito el final */
static u32  fpos[RING_MASK + 1U];                 /* modo bytes: que byte de la cinta lleva cada entrada del anillo ((bloque << 20) | desplazamiento) */
static struct { u32 bi, wdata; } pmap[PMAP_N];   /* modo pulsos: entrada del anillo (cuenta absoluta, wabs) donde empiezan los datos de cada bloque abierto */
static u32  pmap_n;
static u32  rq_n_ion, rq_n_rap, rq_n_bytes;       /* contadores para el log */

static u32 rq_flags(void)
{
    if (!rq_loaded || !rq_on || zx) return 0U;
    return TQ_EN | (rq_mode ? TQ_BYTES : 0U) | ((rq_res & 3U) << 22) | ((rq_ack & 7U) << 19);
}

/* abre el siguiente bloque llevando la cuenta del indice; en pulsos apunta donde empiezan sus datos en el anillo */
static int open_blk(void)
{
    if (!open_next_block()) return 0;
    g_bi = next_bi++;
    if (!dry) {
        u32 i = pmap_n % PMAP_N;
        pmap[i].bi = g_bi; pmap[i].wdata = wabs + g.pilot_n + (g.sync1 ? 2U : 0U); pmap_n++;   /* 32 bits: un piloto de 47000 pulsos no cabe en el wr de 16 */
    }
    return 1;
}

static int blk_std(void)
{
    u32 z = g.zero_t, o = g.one_t, p = g.pilot_t;
    if (g.end <= g.off || g.direct || g.sync1 || g.msb) return 0;
    if (g.nstart != 1U || g.startv != 0U || g.nstop < 1U || g.stopv != 1U || g.nzero != 2U || g.none != 4U || g.lastbits != 8U) return 0;
    if (g.pilot_n < 1200U) return 0;                                   /* TAPION cuenta 1111 pulsos de piloto */
    if (z < 400U || z > 2000U) return 0;                               /* ~1100 a ~4400 baudios (T a 3,5 MHz) */
    if (2U * o * 8U < z * 7U || 2U * o * 8U > z * 9U) return 0;        /* uno = medio cero (+-12 %) */
    if (p * 8U < o * 7U || p * 8U > o * 9U) return 0;                  /* piloto = unos */
    return 1;
}

/* el indice, al cargar la cinta */
static void rq_scan(void)
{
    u32 save = blk_off;
    dry = 1; tq_nb = 0; next_bi = 0;
    while (tq_nb < TQ_MAXB) {
        u32 r = blk_off;
        if (!open_blk()) break;
        tq_b[tq_nb].resume = r; tq_b[tq_nb].off = g.off; tq_b[tq_nb].end = g.end; tq_b[tq_nb].std = (u8)blk_std();
        tq_nb++;
    }
    dry = 0; blk_off = save; next_bi = 0; g.active = 0; n_blocks = 0;
    { u32 n = 0; for (u32 i = 0; i < tq_nb; i++) n += tq_b[i].std; log_str("tp: "); log_dec(tq_nb); log_str(" bloques, "); log_dec(n); log_str(" para la carga rapida\n"); }
}

/* el PL deja de leer el anillo (play = 0: su FIFO se vacia y rd sigue a wr) */
static void rq_flush(void)
{
    u32 t0 = TAPE_MS();
    publish(0);
    for (;;) {
        u32 t = TP_TEL, t2 = TP_TEL2;
        if (!(t2 & 1U) && (u16)(t >> 16) == wr && ((t >> 8) & 63U) == 0U && !((t2 >> 8) & 3U)) break;
        if ((u32)(TAPE_MS() - t0) > 30U) { log_str("tp: el PL no se vacia\n"); break; }
        TAPE_WAIT();
    }
}

/* siguiente entrada sin consumir del anillo: rd - lo que hay en la FIFO (palabras de 2) - la mitad alta pendiente - la cabeza */
static u16 rq_cons(void)
{
    u32 t = TP_TEL, t2 = TP_TEL2;
    return (u16)((t >> 16) - 2U * ((t >> 8) & 63U) - ((t2 >> 8) & 1U) - ((t2 >> 9) & 1U));
}

/* modo bytes: el proximo byte que leeria TAPIN (bloque, desplazamiento) */
static void fast_pos(u32 *bi, u32 *k)
{
    u16 c = rq_cons();
    while (c != wr) {
        u32 f = fpos[c & RING_MASK];
        if (f == FP_ERROR) break;
        if (f != FP_NADA) { *bi = f >> 20; *k = f & 0xFFFFFU; return; }
        c++;
    }
    *bi = fb; *k = fk;
    while (*bi < tq_nb && *k >= tq_b[*bi].end - tq_b[*bi].off) { (*bi)++; *k = 0; }
}

static void fput(u32 pos, u32 e) { TP_RING[wr & RING_MASK] = e; fpos[wr & RING_MASK] = pos; wr++; wabs++; }

/* modo bytes: el anillo hasta LOOKAHEAD entradas por delante, cruzando de un bloque al siguiente como la BIOS (que se salta el piloto) */
static void rq_fill(void)
{
    u16 rd = (u16)(TP_TEL >> 16);
    if (f_eof || (u16)(wr - rd) >= LOOKAHEAD / 2U) return;             /* se rellena por mitades: casi nunca hay relleno en medio */
    while ((u16)(wr - rd) < LOOKAHEAD - 32U) {
        if (fb >= tq_nb || !tq_b[fb].std) { fput(FP_ERROR, TQ_ERROR); f_eof = 1; break; }   /* fin de la cinta o un bloque que la BIOS no leeria */
        if (fk >= tq_b[fb].end - tq_b[fb].off) { fb++; fk = 0; continue; }
        fput((fb << 20) | fk, TQ_DATO | tp[tq_b[fb].off + fk]); fk++; rq_n_bytes++;
    }
    while (wr & 31U) fput(FP_NADA, TQ_RELLENO);
    publish(1);
}

/* pulsos: mantener LOOKAHEAD entradas por delante del PL; al final rellenar hasta la rafaga */
static void gen_pulses(void)
{
    u16 rd = (u16)(TP_TEL >> 16);
    u32 written = 0;
    while ((u16)(wr - rd) < LOOKAHEAD && written < 2048U) {
        u16 w0 = wr;
        if (!gen_step()) { if (!open_blk()) { eof_gen = 1; break; } }
        written += (u16)(wr - w0);
    }
    if (eof_gen) { pad_n = 0; while (wr & 31U) { ring_put(1, 1U); pad_n++; } log_str("tp: cinta convertida: "); log_dec(n_blocks); log_str(" bloques, "); log_dec(n_pulses); log_str(" pulsos\n"); }
    publish(1);
}

/* a bytes desde el principio del bloque t (su piloto ya "leido": la TAPION rapida) */
static void rq_to_bytes(u32 t)
{
    rq_flush();
    rq_mode = 1; fb = t; fk = 0; f_eof = 0; pmap_n = 0; g.active = 0; eof_gen = 1; playing = 1;
    rq_fill();
}

/* a pulsos en el byte k del bloque bi (k = 0: el bloque entero, con su pausa delante; corto = solo un trozo de piloto: un cargador propio tras
 * una TAPION rapida ya espera los datos). oculto = los pulsos se escriben pero el wr no se publica hasta el ack (rq_poll): en TAPIOF el motor sigue
 * en marcha (lo encendio la TAPION rapida) hasta que corre la TAPIOF de la BIOS, y el PL se comeria pulsos mientras el Z80 espera en el JR $ */
static void rq_to_pulses(u32 bi, u32 k, int corto, int oculto)
{
    rq_flush();
    if (oculto) { rq_hold = 1; rq_hold_wr = wr; }
    rq_mode = 0; pmap_n = 0; g.active = 0; cur_level = 1;
    if (bi >= tq_nb) { blk_off = tp_len; next_bi = tq_nb; }
    else {
        blk_off = tq_b[bi].resume; next_bi = bi;
        if (k > 0U || corto) {
            dry = 1; (void)open_blk(); dry = 0;
            if (k > 0U) { g.i = k; g.bitn = 0; g.sub = 0; g.phase = 3; g.active = 1; }
            else { if (g.pilot_n > 400U) g.pilot_n = 400U; g.pilot_i = 0; g.phase = g.pilot_n ? 0 : (g.sync1 ? 1 : 3); g.active = 1; }
            pmap[0].bi = bi; pmap[0].wdata = wabs + (k > 0U ? 0U : g.pilot_n + (g.sync1 ? 2U : 0U)); pmap_n = 1;
        }
    }
    eof_gen = 0; playing = 1;
    gen_pulses();
}

/* modo pulsos: el bloque cuyo piloto la BIOS encontraria ahora (el primero cuyos datos aun no han pasado por el PL) */
static u32 slow_target(void)
{
    u32 c = wabs - (u16)(wr - rq_cons());                              /* el consumo en cuenta absoluta (lo pendiente cabe de sobra en 16 bits) */
    u32 n = pmap_n < PMAP_N ? pmap_n : PMAP_N, i0 = pmap_n - n;
    for (u32 i = 0; i < n; i++) { u32 j = (i0 + i) % PMAP_N; if ((s32)(pmap[j].wdata - c) > 0) return pmap[j].bi; }
    return next_bi;
}

extern int cfg_50hz(void) __attribute__((weak));          /* qspi_cfg.c (22/11): cintas a 50 Hz (los bancos del PC no la tienen) */
#ifndef TAPE_HOST_CARAS
__attribute__((weak))
#endif
int  tape_caras_sig(void);                                /* multicarga (mas abajo y cinta_caras.c) */
void tape_rebobina(void);
static void rq_tapion(void)
{
    u32 t;
    rq_n_ion++;
    if (rq_mode) { u32 bi, k; fast_pos(&bi, &k); t = (k == 0U && bi != rq_ion_bi) ? bi : bi + 1U; }
    else t = slow_target();
    if (t >= tq_nb && tq_nb) {                               /* mas alla del final (multicarga): la cara siguiente o, si no hay otra, esta desde el principio */
        log_str("tp: fin de la cara\n");
        if (!tape_caras_sig()) tape_rebobina();
        if (!rq_loaded) { rq_res = 1; rq_ion_bi = 0xFFFFFFFFU; return; }   /* la cara siguiente no se pudo leer: error (la cinta esta parada) */
        t = 0;
    }
    if (t < tq_nb && tq_b[t].std) {
        rq_to_bytes(t); rq_res = 0; rq_ion_bi = t; rq_n_rap++;
        log_str("tp: TAPION rapida, bloque "); log_dec(t); log_str("\n");
    } else {
        if (rq_mode) rq_to_pulses(t, 0, 0, 0);                            /* de bytes a pulsos: el bloque t entero (en pulsos la cinta ya esta ahi) */
        rq_res = 2; rq_ion_bi = 0xFFFFFFFFU;
        log_str("tp: TAPION normal, bloque "); log_dec(t); log_str(t < tq_nb ? "\n" : " (fin de la cinta)\n");
    }
}

static void rq_tapiof(void)
{
    u32 bi, k;
    if (!rq_mode) return;
    fast_pos(&bi, &k);
    rq_to_pulses(bi, k, 0, 1);
    log_str("tp: TAPIOF, la cinta sigue en el bloque "); log_dec(bi); log_str(" byte "); log_dec(k); log_str(" ("); log_dec(rq_n_bytes); log_str(" bytes puestos en el anillo)\n");
}

/* cada vuelta: peticiones del trap (MBOX+0xCC [15:11] {seq, tipo}) y un cargador propio leyendo el CASRD en modo bytes ([10]) */
static void rq_poll(void)
{
    u32 t2, seq;
    if (!rq_loaded || !rq_on) return;
    t2 = TP_TEL2; seq = (t2 >> 13) & 7U;
    if (rq_mode && ((t2 >> 10) & 1U)) {
        u32 bi, k; fast_pos(&bi, &k);
        rq_to_pulses(bi, k, k == 0U, 0);
        log_str("tp: un cargador propio lee la cinta: a pulsos en el bloque "); log_dec(bi); log_str(" byte "); log_dec(k); log_str("\n");
        t2 = TP_TEL2;
    }
    if (seq == rq_seq) return;
    rq_seq = seq;
    if (((t2 >> 11) & 3U) == 1U) rq_tapion(); else rq_tapiof();
    rq_ack = seq; rq_hold = 0;                               /* el wr de los pulsos nuevos y el ack, en la misma escritura */
    publish(playing);
}

/* opcion del usuario: cinta rapida si / no (por defecto si) */
void tape_rapida(int on)
{
    if (rq_mode && !on) { u32 bi, k; fast_pos(&bi, &k); rq_to_pulses(bi, k, 0, 0); }
    rq_on = on ? 1 : 0;
    publish(playing);
}

/* ---------------------------------------------------------------- API */
/* Z1.2: al arrancar el companion (QSPI o JTAG) la palabra de control del buzon (+0x28) es lo que hubiera en la DDR:
 * basura en frio o la sesion anterior tras un reset (play=1, sin_nextor=1 = Nextor escondido, sin_motor...). Se deja
 * parada y en sincronia con el rd del PL (que sigue vivo si el PL no se ha reprogramado). */
void tape_init(void)
{
    zx = 0; zx_st = ZXC_PARADA; zx_wantstop = 0;
    playing = 0; eof_gen = 1; g.active = 0; keys_phase = 0; ctl_flags = 0;
    rq_loaded = 0; rq_mode = 0; rq_res = 0; rq_seq = rq_ack = (TP_TEL2 >> 13) & 7U;
    wr = (u16)(TP_TEL >> 16);
    publish(0);
}
void tape_stop(void)
{
    u32 b[4] = {0, 0, 0, 0};
    if (playing) log_str("tp: parada\n");
    playing = 0; g.active = 0; eof_gen = 1; keys_phase = 0; kbd_synth_set(b);
    rq_loaded = 0; rq_mode = 0; rq_hold = 0;                 /* cinta rapida: el PL deja de atrapar */
    zx_st = ZXC_PARADA;                                      /* (la cinta del Spectrum ya cargada se conserva) */
    if (zx) ctl_flags |= ZX_NOMORE;                          /* Spectrum: bit 27 a 1, la FPGA no congela la maquina esperando pulsos */
    publish(0);
}

/* ---------------------------------------------------------------- multicarga (22/11/2026) */
/* Las caras de un mismo juego en ficheros aparte (1A 1B 2A 2B, A1 A2 B1 B2, "Side A"...): cinta_caras.c las busca al lanzar la cinta
 * (tape_caras_busca), las ensena en el panel F12 y pone la que se elija (tape_cambia). Y cuando el juego pide un bloque mas alla del final
 * (TAPION atrapada), la cinta pasa sola a la cara siguiente (tape_caras_sig) o, si no hay otra, vuelve al principio (tape_rebobina): los
 * cargadores de la BIOS leen la cabecera y se saltan lo que no buscan, y en rapida eso no tarda nada. Las dos de abajo son debiles: los
 * bancos del PC que no enlazan cinta_caras.c (y el de la cinta rapida define las suyas, TAPE_HOST_CARAS). */
#ifndef TAPE_HOST_CARAS
__attribute__((weak)) void tape_caras_busca(u32 part, u32 dir, u32 file) { (void)part; (void)dir; (void)file; }
__attribute__((weak)) int  tape_caras_sig(void) { return 0; }
#else
void tape_caras_busca(u32 part, u32 dir, u32 file);
int  tape_caras_sig(void);
#endif
static u32 tp_ini;                                           /* donde empieza el primer bloque (10 en un TSX, 0 en un CAS): rebobinar */

/* el fichero entero a TAPE_BUF; 1 = es un TSX o un CAS (tp, tp_len, is_cas y blk_off al principio) */
static int tape_lee(u32 first, u32 size)
{
    if (size > TAPE_MAX || size < 16U) { log_str("tp: tamano invalido "); log_dec(size); log_str("\n"); return 0; }
    for (u32 pos = 0; pos < size; ) {
        u32 n = size - pos; if (n > 4096U) n = 4096U;
        if (!tape_file_read(first, size, pos, TAPE_BUF + pos, n)) { log_str("tp: error de lectura\n"); return 0; }
        pos += n;
    }
    tp = TAPE_BUF; tp_len = size;
    is_cas = cas_sync_at(0);
    if (!is_cas) {
        if (!(tp[0] == 'Z' && tp[1] == 'X' && tp[2] == 'T' && tp[3] == 'a' && tp[4] == 'p' && tp[5] == 'e' && tp[6] == '!')) { log_str("tp: ni TSX ni CAS\n"); return 0; }
        blk_off = 10U;
    } else blk_off = 0U;
    tp_ini = blk_off;
    return 1;
}

/* la cinta (ya en TAPE_BUF, blk_off al principio) en marcha desde el principio, en pulsos: la cinta rapida la recoge en la proxima TAPION */
static void tape_pon(void)
{
    cur_level = 1; n_pulses = 0; n_blocks = 0; eof_gen = 0; g.active = 0;
    rq_scan();                                               /* cinta rapida: indice de bloques */
    next_bi = 0; pmap_n = 0; rq_mode = 0; rq_res = 0; rq_ion_bi = 0xFFFFFFFFU; rq_n_ion = rq_n_rap = rq_n_bytes = 0;
    rq_loaded = 1; playing = 1;
}

/* otra cara con el juego en marcha (panel F12 o el final de la cara): sin teclear nada, al principio de la cinta. Las peticiones del trap que
 * esten a medias (rq_seq / rq_ack) no se tocan: rq_poll las contesta despues como siempre. 1 = puesta; 0 = no se pudo leer (cinta parada) */
int tape_cambia(u32 first, u32 size)
{
    if (zx || !rq_loaded) return 0;
    rq_flush(); rq_hold = 0;                                 /* el PL deja de leer el anillo y lo que tenia en la FIFO se va */
    if (!tape_lee(first, size)) { playing = 0; rq_loaded = 0; rq_mode = 0; eof_gen = 1; g.active = 0; publish(0); return 0; }
    tape_pon();
    publish(1);
    log_str("tp: otra cara, "); log_str(is_cas ? "CAS " : "TSX "); log_dec(size); log_str(" bytes\n");
    return 1;
}

/* la misma cinta desde el principio */
void tape_rebobina(void)
{
    if (zx || !rq_loaded) return;
    rq_flush(); rq_hold = 0;
    blk_off = tp_ini;
    tape_pon();
    publish(1);
    log_str("tp: rebobinada\n");
}

int tape_msx_puesta(void) { return !zx && rq_loaded; }      /* hay una cinta del MSX puesta (cinta_caras.c) */
int tape_msx_rapida(void) { return rq_on; }
/* el bloque por el que va la lectura y cuantos hay (panel F12) */
void tape_msx_pos(u32 *bloque, u32 *total)
{
    u32 bi = 0, k = 0;
    if (rq_mode) fast_pos(&bi, &k); else bi = slow_target();
    *bloque = bi; *total = tq_nb;
}

void tape_start(u32 part, u32 dir, u32 file)
{
    u32 size = 0; char ext[3];
    u32 b[4] = {0, 0, 0, 0};
    tape_stop();
    zx = 0;                                                  /* cinta del MSX */
    if (!tape_fat_locate(part, dir, file, &size, ext)) { log_str("tp: fichero no encontrado\n"); return; }
    if (!tape_lee(file, size)) return;
    /* orden de carga: la primera cabecera de 16 bytes */
    load_kind = 0;
    { u32 o = blk_off, found = 0;
      for (u32 k = 0; k + 26U < tp_len && !found && k < 4096U; k++) {
          const u8 *d = tp + o + k;
          if (is_hdr16(d, 0xEA)) { load_kind = 0; found = 1; }
          else if (is_hdr16(d, 0xD0)) { load_kind = 1; found = 1; }
          else if (is_hdr16(d, 0xD3)) { load_kind = 2; found = 1; }
      } }
    /* Z1.2: la orden a teclear: la del propio TSX (bloque 35 TSX.LOAD) si la trae; si no, la de la cabecera */
    load_from_tsx = 0; load_run_after = 0;
    if (!is_cas && tsx_find_load(load_cmd, sizeof load_cmd - 2U)) load_from_tsx = 1;
    else { const char *s = load_kind == 0 ? "RUN\"CAS:\"" : load_kind == 1 ? "BLOAD\"CAS:\",R" : "CLOAD"; u32 n = 0;
           while (s[n]) { load_cmd[n] = s[n]; n++; } load_cmd[n] = 0; }
    { u32 n = 0, has_run = 0, ends_r = 0, plus = 0;
      /* la ficha escribe "CLOAD + RUN": la segunda orden va tras el 2o Ok */
      while (load_cmd[n]) { if (load_cmd[n] == '+' && !plus) plus = n; n++; }
      if (plus) { u32 a = plus, b = plus + 1U, m = 0;
                  while (a && load_cmd[a - 1] == ' ') a--;
                  while (load_cmd[b] == ' ') b++;
                  while (load_cmd[b] && m + 2U < sizeof load_cmd2) load_cmd2[m++] = load_cmd[b++];
                  while (m && load_cmd2[m - 1] == ' ') m--;
                  load_cmd2[m] = '\r'; load_cmd2[m + 1] = 0; load_cmd[a] = 0; n = a; load_run_after = (m > 0); }
      for (u32 k = 0; k + 2U < n; k++) if ((load_cmd[k] | 32) == 'r' && (load_cmd[k + 1] | 32) == 'u' && (load_cmd[k + 2] | 32) == 'n') has_run = 1;
      if (n >= 2U && load_cmd[n - 2] == ',' && (load_cmd[n - 1] | 32) == 'r') ends_r = 1;
      if (!plus && !has_run && !ends_r) { load_cmd2[0] = 'R'; load_cmd2[1] = 'U'; load_cmd2[2] = 'N'; load_cmd2[3] = '\r'; load_cmd2[4] = 0; load_run_after = 1; }   /* CLOAD / LOAD"CAS:" -> RUN al acabar */
      load_cmd[n] = '\r'; load_cmd[n + 1] = 0;
      /* 22/11 (Z1.4.24): cintas a 50 Hz (panel F12, tecla H): R#9 bit 1 por el BASIC delante de la orden. VDP(10) es el R#9 en el BASIC del
       * MSX2 y deja RG9SAV puesto, asi que el SCREEN 2 del juego (CHGMOD) sigue en 50 Hz */
      if (cfg_50hz && cfg_50hz()) {
          static const char pre[] = "VDP(10)=VDP(10) OR 2:";
          u32 lp = sizeof pre - 1U, k;
          if (n + 1U + lp < sizeof load_cmd) {
              for (k = n + 2U; k-- > 0U; ) load_cmd[k + lp] = load_cmd[k];
              for (k = 0; k < lp; k++) load_cmd[k] = pre[k];
          } else log_str("tp: la orden no cabe con el VDP(10) de los 50 Hz: va sin el\n");
      } }
    /* el anillo arranca donde lo dejo el PL: rd sigue a wr con play=0 */
    wr = (u16)(TP_TEL >> 16);
    ctl_flags = 0x40000000U | 0x10000000U;                    /* monitor de audio + SIN NEXTOR (bit 28: el slot 3-2 desaparece hasta
                                                              * el proximo arranque del companion: BASIC limpio con toda la RAM) */
    tape_pon();                                              /* cinta rapida: indice de bloques; empieza en pulsos desde el principio */
    rq_seq = rq_ack = (TP_TEL2 >> 13) & 7U;
    publish(1);
    /* manos: la orden de carga al ver "Ok". (Nextor NO se salta con SHIFT, probado 18/09: el BASIC limpio lo
     * consigue el menu apagando la SD (config2 bit 0) antes de arrancar, asi que aqui no se pulsa nada mas.) */
    (void)b;
    keys_phase = 2; keys_t0 = TAPE_MS(); ok_count = 0;
    log_str("tp: "); log_str(is_cas ? "CAS " : "TSX "); log_dec(size); log_str(" bytes, orden ");
    log_cmd(load_cmd); log_str(load_from_tsx ? " (TSX.LOAD)" : " (cabecera)"); if (load_run_after) { log_str(" + "); log_cmd(load_cmd2); } log_str("\n");
    tape_caras_busca(part, dir, file);                       /* multicarga: las otras caras del mismo juego en la carpeta (cinta_caras.c) */
}

/* rama beta (30/10/2026): "sin Nextor" para el arranque siguiente, pedido por el menu ('N','X'; 'N','N' lo quita al
 * volver a arrancar el menu). Las ROM con driver de disco (DSK2ROM) no caben con Nextor: "No enough memory" en openMSX,
 * reinicio en el MSXimus. El mismo bit 28 que la cinta. */
void tape_nextor(int con)
{
    if (con) ctl_flags &= ~0x10000000U; else ctl_flags |= 0x10000000U;
    publish(playing);
    log_str(con ? "tp: con Nextor\n" : "tp: sin Nextor (ROM con disco)\n");
}

void tape_poll(void)
{
    if (zx) { zx_tape_poll(); return; }                      /* Spectrum (zx.c) */
    rq_poll();                                               /* cinta rapida: TAPION / TAPIOF atrapadas (tambien con la cinta acabada) */
    if (!playing) return;
    /* --- anillo: mantener LOOKAHEAD entradas por delante del PL; al final rellenar hasta la rafaga --- */
    if (rq_mode) rq_fill();                                  /* cinta rapida: bytes */
    else if (!eof_gen) gen_pulses();
    else {
        /* fin: el PL lo ha traido todo (rd == wr) y en su FIFO solo queda el relleno (que no consume con el motor parado) */
        u32 t = TP_TEL;
        if ((u16)(t >> 16) == wr && ((t >> 8) & 63U) <= pad_n && keys_phase == 0) { playing = 0; publish(0); log_str("tp: fin\n"); }
    }
    /* --- manos --- */
    switch (keys_phase) {
    case 1:                                                  /* SHIFT hasta que el BASIC diga Ok (Nextor ya se ha decidido) o 8 s */
        if (count_ok() > 0 || (u32)(TAPE_MS() - keys_t0) >= 8000U) { u32 b[4] = {0, 0, 0, 0}; kbd_synth_set(b); keys_phase = 2; keys_t0 = TAPE_MS(); }
        break;
    case 2: if (count_ok() > 0) { keys_type_start(load_cmd); keys_phase = 3; ok_count = count_ok(); }
            else if ((u32)(TAPE_MS() - keys_t0) > 15000U) { log_str("tp: sin Ok en 15 s, sin manos\n"); keys_phase = 0; } break;
    case 3: if (!keys_type_step()) keys_phase = load_run_after ? 4 : 0; break;
    case 4: if (count_ok() > ok_count) { keys_type_start(load_cmd2); keys_phase = 5; } break;   /* CLOAD acabado -> RUN (o la 2a orden de la ficha) */
    case 5: if (!keys_type_step()) keys_phase = 0; break;
    default: break;
    }
}
