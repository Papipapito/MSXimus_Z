/* midi_loop.cpp — bucle de tiempo real del nucleo 1 (ver midi_loop.h).
 * MIDI 2 (17/11/2026): tres motores (Munt MT-32/CM-32L, TinySoundFont General MIDI, OPL4 por el anillo ARM -> OPL4) y dos entradas (los bytes MIDI de las
 * interfaces del MSX, o el conversor MIDI-PAC que lee las escrituras del OPLL). Un solo motor abierto a la vez. */
#include "midi_loop.h"
#include "midi_core.h"
#include "midi_gm.h"
#include "midi_opl4.h"
#include "midi_pac.h"
#include "midi_hw.h"

namespace {

c1_com_t *com;
uint32_t visto;                          /* ultima orden atendida (cmd_seq) */
uint32_t tps, presupuesto;               /* ticks por segundo y ticks que dura un bloque de audio */
int16_t blk[2 * C1_BLK] __attribute__((aligned(32)));
uint8_t buf_midi[256];
opll_ev_t buf_opll[64];

int motor = -1;                          /* C1_SND_* abierto; -1 = ninguno */
bool con_audio;                          /* el motor abierto da PCM (Munt y GM; el OPL4 no) */
int entrada_pac;                         /* la entrada es el conversor MIDI-PAC */

/* ventana de medida: C1_VENT bloques (~1 s) */
enum { C1_VENT = 128 };
uint64_t v_dt;                           /* ticks de render + parser en la ventana */
uint32_t v_n, v_max;
uint32_t v_dts[C1_VENT];                 /* tiempo de cada bloque (para el percentil 99) */

/* bytes pendientes hacia el motor OPL4 (solo se entregan mientras el anillo OPL4 tiene sitio) */
enum { OB = 2048 };
uint8_t ob[OB];
uint32_t ob_r, ob_w;

/* eventos MIDI-PAC con instante futuro (el apagado de los golpes de ritmo, +80 ms) */
struct Dif { uint32_t ms; uint8_t n; uint8_t d[3]; };
enum { NDIF = 64 };
Dif dif[NDIF];
uint32_t ndif;

void publica(void)
{
    uint32_t i, j;
    com->load_x10 = (uint32_t)((v_dt * 1000u) / ((uint64_t)presupuesto * v_n));
    com->peak_x10 = (uint32_t)(((uint64_t)v_max * 1000u) / presupuesto);
    for (i = 1; i < v_n; i++) { uint32_t x = v_dts[i]; for (j = i; j > 0 && v_dts[j - 1] > x; j--) v_dts[j] = v_dts[j - 1]; v_dts[j] = x; }
    com->p99_x10 = (uint32_t)(((uint64_t)v_dts[(v_n * 99u) / 100u >= v_n ? v_n - 1u : (v_n * 99u) / 100u] * 1000u) / presupuesto);
    v_dt = 0; v_n = 0; v_max = 0;
}

/* el control alto: lo que puso el nucleo 0 (interfaces, captura, silencio del OPLL) con el nivel actual y el o4_en solo si el motor abierto es el OPL4 */
uint32_t nivel_hi(void) { return (com->ctl_hi & ~(15u | CTL_HI_O4_EN)) | CTL_HI_LEVEL(com->vol) | (motor == C1_SND_OPL4 ? CTL_HI_O4_EN : 0u); }

void espera_us(uint32_t us)              /* espera activa con el contador del nucleo (el PL lee el control una vez por ms) */
{
    uint32_t t0 = c1_ticks(), n = (uint32_t)(((uint64_t)tps * us) / 1000000u);
    while ((uint32_t)(c1_ticks() - t0) < n) {}
}

/* ---- el motor abierto ---- */
void motor_alimenta(const uint8_t *b, uint32_t n)
{
    switch (motor) {
    case C1_SND_MT32: case C1_SND_CM32L: midi::alimenta(b, n); break;
    case C1_SND_GM: gm::alimenta(b, n); break;
    case C1_SND_OPL4: for (uint32_t i = 0; i < n; i++) { if (((ob_w + 1u) & (OB - 1u)) != ob_r) { ob[ob_w] = b[i]; ob_w = (ob_w + 1u) & (OB - 1u); } } break;
    default: break;
    }
}

void motor_reset(void)
{
    switch (motor) {
    case C1_SND_MT32: case C1_SND_CM32L: midi::reset_midi(); break;
    case C1_SND_GM: gm::reset_midi(); break;
    case C1_SND_OPL4: opl4::reset_midi(); o4_publica(); break;
    default: break;
    }
}

void motor_cierra(void)
{
    switch (motor) {
    case C1_SND_MT32: case C1_SND_CM32L: midi::cerrar(); break;
    case C1_SND_GM: gm::cerrar(); break;
    case C1_SND_OPL4: opl4::cerrar(); o4_publica(); break;
    default: break;
    }
    motor = -1; ob_r = ob_w = 0; ndif = 0;
}

void motor_cierra_y_espera(void)         /* con el OPL4, el PL tiene que aplicar los key off antes de que se le quite el o4_en */
{
    const bool o4 = motor == C1_SND_OPL4;
    motor_cierra();
    if (o4) espera_us(3000u);
}

void renderiza_y_envia(void)
{
    if (motor == C1_SND_GM) gm::render(blk, C1_BLK); else midi::render(blk, C1_BLK);
    pcm_escribir(blk, C1_BLK);
}

void prepara_salida(void)                /* arranque de la salida de audio: pre-carga de dos bloques, control y play */
{
    ctl_hi_set(nivel_hi());
    renderiza_y_envia();
    renderiza_y_envia();
    pcm_play(1);
}

/* ---- MIDI-PAC: el conversor entrega los mensajes al motor; los de instante futuro esperan en dif[] ---- */
void pac_emite(void *, uint32_t tick_ms, int, const uint8_t *d, uint32_t n)
{
    if (tick_ms <= pac::ms_de(pl_hora()) || ndif >= NDIF || n > 3) { motor_alimenta(d, n); return; }
    uint32_t i = ndif++;
    while (i > 0 && dif[i - 1].ms > tick_ms) { dif[i] = dif[i - 1]; i--; }       /* ordenados por instante (estable) */
    dif[i].ms = tick_ms; dif[i].n = (uint8_t)n;
    for (uint32_t k = 0; k < n; k++) dif[i].d[k] = d[k];
}

void pac_entrega_diferidos(void)
{
    uint32_t ahora = pac::ms_de(pl_hora()), k = 0;
    while (k < ndif && dif[k].ms <= ahora) { motor_alimenta(dif[k].d, dif[k].n); k++; }
    if (k) { for (uint32_t i = k; i < ndif; i++) dif[i - k] = dif[i]; ndif -= k; }
}

void pac_inicia(void)
{
    const bool mt = motor == C1_SND_MT32 || motor == C1_SND_CM32L;
    ndif = 0;
    pac::init(mt ? pac::DEST_MT32 : pac::DEST_GM, 3579545u, 32000u, 0u, pac_emite, 0);
    pac::setup();
}

/* ---- carga: elige y abre el motor ---- */
int abre_munt(const rom_fichero *f, uint32_t n, int familia)
{
    int r = midi::abrir(f, n, com->descr, C1_DESCR_MAX, com->maquina, sizeof com->maquina, familia, (uint32_t *)&com->disp);
    if (r == C1_ST_ACTIVO) { motor = com->maquina[0] == 'c' ? C1_SND_CM32L : C1_SND_MT32; con_audio = true; }
    return r;
}

int abre_gm(void)
{
    const uint8_t *sf = c1_rom_ptr(com->sf2.addr);
    uint32_t v = com->voces_max ? com->voces_max : C1_GM_VOCES;
    com->descr[0] = 0; com->maquina[0] = 0;
    if (!com->sf2.size) return C1_ST_SIN_ROM;
    int r = gm::abrir(sf, com->sf2.size, v, com->descr, C1_DESCR_MAX);
    if (r == C1_ST_ACTIVO) { motor = C1_SND_GM; con_audio = true; com->heap_usado = gm::heap_usado(); }
    return r;
}

int abre_opl4(void)
{
    if (!com->o4_ok) return C1_ST_SIN_ROM;
    com->descr[0] = 0; com->maquina[0] = 0;
    motor = C1_SND_OPL4;
    ctl_hi_set(nivel_hi());                              /* o4_en = 1: desde aqui el PL consume el anillo */
    espera_us(3000u);                                    /* el PL lee el control una vez por ms: o4_rd ya es el suyo cuando se sincroniza */
    o4_init();
    opl4::salida(o4_escribir);
    opl4::abrir((com->ctl_hi & CTL_HI_O4_ALL) != 0);
    o4_publica();
    motor = C1_SND_OPL4; con_audio = false;
    return C1_ST_ACTIVO;
}

void carga(void)
{
    rom_fichero f[C1_NROM_MAX];
    uint32_t n = com->nroms > C1_NROM_MAX ? C1_NROM_MAX : com->nroms;
    int want = (int)com->sonido, r = C1_ST_SIN_ROM;
    com->state = C1_ST_CARGA;
    c1_dcache_flush();
    ctl_hi_set(nivel_hi());                              /* el control (interfaces visibles, nivel, captura, o4_en) sin tocar pcm_wr */
    pcm_play(0);
    midi_hw_init();
    motor_cierra_y_espera();
    ctl_hi_set(nivel_hi());                              /* sin o4_en si ya no hay OPL4 */
    for (uint32_t i = 0; i < n; i++) { f[i].datos = c1_rom_ptr(com->rom[i].addr); f[i].tam = com->rom[i].size; }
    com->descr[0] = 0; com->maquina[0] = 0; com->disp = 0;
    if (want == C1_SND_MT32 || want == C1_SND_CM32L) r = abre_munt(f, n, want + 1);
    else {
        midi::abrir(f, n, com->descr, C1_DESCR_MAX, com->maquina, sizeof com->maquina, 3, (uint32_t *)&com->disp);     /* solo analiza: que ROM hay (el panel lo muestra) */
        com->descr[0] = 0;
        if (want == C1_SND_GM) r = abre_gm();
        else if (want == C1_SND_OPL4) r = abre_opl4();
    }
    if (r != C1_ST_ACTIVO) {
        /* el pedido no esta (sin ROM, sin .sf2...): el primero que haya, en el orden MT-32, CM-32L, General MIDI, OPL4 */
        r = C1_ST_SIN_ROM;
        if (com->disp & 1u) r = abre_munt(f, n, 1);
        if (r != C1_ST_ACTIVO && (com->disp & 2u)) r = abre_munt(f, n, 2);
        if (r != C1_ST_ACTIVO && com->sf2.size && gm::valido(c1_rom_ptr(com->sf2.addr), com->sf2.size)) r = abre_gm();
        if (r != C1_ST_ACTIVO) r = abre_opl4();
    }
    if (com->sf2.size && gm::valido(c1_rom_ptr(com->sf2.addr), com->sf2.size)) com->disp |= 4u;
    com->blocks = 0; com->over = 0; com->midi_bytes = 0; com->opll_escr = 0; com->pac_notas = 0;
    v_dt = 0; v_n = 0; v_max = 0;
    if (r == C1_ST_ACTIVO) {
        com->sonido = (uint32_t)motor;
        entrada_pac = com->entrada == C1_IN_PAC;
        if (entrada_pac) pac_inicia();
        if (con_audio) prepara_salida();
    }
    com->res = (uint32_t)r;
    com->state = (uint32_t)r;
}

void atiende(void)
{
    uint32_t seq = com->cmd_seq, cmd = com->cmd, arg = com->arg;
    com->res = 0;
    switch (cmd) {
    case C1_CMD_CARGAR: carga(); break;
    case C1_CMD_RESET: motor_reset(); if (entrada_pac && motor >= 0) pac_inicia(); break;
    case C1_CMD_VOLUMEN:
        com->vol = arg > C1_VOL_MAX ? C1_VOL_MAX : arg;
        if (com->state == C1_ST_ACTIVO) ctl_hi_set(nivel_hi());
        break;
    case C1_CMD_PARAR:
        motor_cierra_y_espera();
        pcm_play(0);
        ctl_hi_set(nivel_hi());                          /* el control con los flags actuales (Apagado: todo a 0 y el MSX no ve ninguna interfaz) */
        com->state = C1_ST_ESPERA; com->parciales = 0;
        break;
    case C1_CMD_PL:
        midi_hw_init();                                  /* el PL nuevo empieza sus anillos en 0 */
        if (com->state == C1_ST_ACTIVO) {
            if (motor == C1_SND_OPL4) { o4_init(); ctl_hi_set(nivel_hi()); }
            else prepara_salida();
            if (entrada_pac) pac_inicia();
        }
        else if (com->state == C1_ST_ESPERA && com->nroms) carga();   /* estaba parado (PARAR): el PL nuevo si lleva MIDI, se vuelve a abrir */
        else ctl_hi_set(nivel_hi());
        break;
    default: break;
    }
    visto = seq;
    com->ack_seq = seq;
}

void entrada_midi(void)
{
    uint32_t ne = 0, n = ring_leer(buf_midi, sizeof buf_midi, buf_opll, 64, &ne);
    if (n && !entrada_pac) { com->midi_bytes += n; motor_alimenta(buf_midi, n); }    /* con MIDI-PAC los bytes de las interfaces del MSX no se tocan */
    if (entrada_pac) {
        for (uint32_t i = 0; i < ne; i++) pac::write(buf_opll[i].t, buf_opll[i].reg, buf_opll[i].val);
        com->opll_escr += ne;
        pac::poll(pl_hora());
        pac_entrega_diferidos();
        com->pac_notas = pac::notas();
    }
}

void entrega_opl4(void)                                  /* hacia el anillo OPL4 mientras quede sitio para un mensaje entero */
{
    while (ob_r != ob_w && o4_libre() >= 96u) { opl4::alimenta_byte(ob[ob_r]); ob_r = (ob_r + 1u) & (OB - 1u); }
    o4_publica();
    com->parciales = opl4::voces();
    com->o4_aplic = (o4_estado_lo() >> 16) & 0xFFFFu;
    com->o4_rech = o4_estado_hi() & 0xFFu;
}

}

void bucle_init(c1_com_t *c, uint32_t ticks_por_s)
{
    com = c;
    tps = ticks_por_s;
    presupuesto = (uint32_t)(((uint64_t)C1_BLK * tps) / 32000u);
    visto = com->ack_seq;                                /* si el nucleo 0 ya dejo una orden (CARGAR) antes de lanzarnos, se atiende */
    com->vol = C1_VOL_DEF;
    com->proto = C1_PROTO;
    com->magic = C1_MAGIC;
    com->state = C1_ST_ESPERA;
}

void bucle_paso(void)
{
    com->hb++;
    if (com->cmd_seq != visto) atiende();
    if (com->state != C1_ST_ACTIVO) { c1_espera(); return; }
    entrada_midi();
    if (!con_audio) { entrega_opl4(); c1_espera(); return; }
    com->under = pcm_underruns();
    if (pcm_pendiente() + C1_BLK <= C1_HIWATER) {
        uint32_t t0 = c1_ticks();
        renderiza_y_envia();
        uint32_t dt = c1_ticks() - t0;
        v_dt += dt; v_dts[v_n] = dt; v_n++;
        if (dt > v_max) v_max = dt;
        if (dt > presupuesto) com->over++;
        com->blocks++;
        if (v_n >= C1_VENT) { com->parciales = motor == C1_SND_GM ? gm::parciales() : midi::parciales(); publica(); }
    } else {
        c1_espera();
    }
}
