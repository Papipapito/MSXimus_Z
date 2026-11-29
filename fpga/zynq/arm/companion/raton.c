/* raton.c — ratones USB con rueda (22/11/2026). El ratón va por protocolo boot (usb_host.c: tuh_hid_set_default_protocol), que en
 * muchos ratones NO trae la rueda (3 bytes: botones, X, Y). Si el descriptor de informe declara la rueda (Generic Desktop 0x38) en el
 * informe de ENTRADA junto a X e Y, usb_host.c pasa ese interfaz a protocolo de informe y los informes se leen con lo que localiza
 * aqui el parser (el mismo de hid_pad.c, items cortos HID 1.11). Si no, se sigue en boot y la rueda es el 4o byte cuando lo hay.
 * La rueda cambia la velocidad del puntero: el movimiento se multiplica por RAT_VEL[n]/8 con el resto guardado (sin perder pasos
 * a velocidades bajas). El nivel lo guarda qspi_cfg.c ([30], [31] del bloque de ajustes). */
#include "raton.h"

typedef struct { uint16_t off; uint8_t size; uint8_t used; int32_t lmin; } campo_t;
typedef struct {
    uint8_t dev, idx, used, rid;           /* rid: Report ID del informe con X (0 = sin ID) */
    campo_t x, y, rueda;
    uint16_t btn_off[RATON_BOTONES];
    uint8_t  nbtn;
    uint8_t  pend, intentos;               /* pend: falta pasarlo a protocolo de informe (usb_host_poll) */
} raton_t;

static raton_t ratones[RATON_MAX];

static int32_t sext_bits(uint32_t v, unsigned bits)
{
    if (bits == 0u || bits >= 32u) return (int32_t)v;
    if (v & (1u << (bits - 1u))) v |= ~0u << bits;
    return (int32_t)v;
}

static int32_t s_item(uint32_t v, unsigned bytes)
{
    if (bytes == 1u) return (int8_t)v;
    if (bytes == 2u) return (int16_t)v;
    return (int32_t)v;
}

static uint32_t bits_get(const uint8_t *rep, uint16_t nbits_total, uint16_t off, uint8_t size)
{
    uint32_t v = 0;
    for (uint8_t i = 0; i < size && i < 32u; i++) {
        uint16_t b = (uint16_t)(off + i);
        if (b >= nbits_total) break;
        if (rep[b >> 3] & (1u << (b & 7u))) v |= 1u << i;
    }
    return v;
}

static void pon(campo_t *f, uint16_t pos, uint32_t rsize, int32_t lmin)
{
    f->used = 1; f->off = pos; f->size = (uint8_t)(rsize > 32u ? 32u : rsize); f->lmin = lmin;
}

static void parse(raton_t *r, const uint8_t *d, uint16_t len)
{
    uint32_t upage = 0, rsize = 0, rcount = 0, rid = 0;
    int32_t  lmin = 0;
    uint32_t usages[32]; unsigned nus = 0;
    uint32_t umin = 0, umax = 0; int have_range = 0;
    uint16_t bitpos = 0;
    uint16_t i = 0;

    while (i < len) {
        uint8_t b0 = d[i++];
        if (b0 == 0xFE) { if (i + 1 < len) { uint16_t n = d[i]; i = (uint16_t)(i + 2 + n); } else break; continue; }   /* item largo */
        uint8_t bsize = b0 & 3u; if (bsize == 3u) bsize = 4u;
        uint8_t btype = (b0 >> 2) & 3u, btag = b0 >> 4;
        uint32_t data = 0;
        for (uint8_t k = 0; k < bsize && i < len; k++) data |= (uint32_t)d[i++] << (8u * k);

        if (btype == 1u) {                        /* GLOBAL */
            switch (btag) {
            case 0: upage = data; break;
            case 1: lmin = s_item(data, bsize); break;
            case 7: rsize = data; break;
            case 8: if (data != rid) { rid = data; bitpos = 0; } break;
            case 9: rcount = data; break;
            default: break;
            }
        } else if (btype == 2u) {                 /* LOCAL */
            switch (btag) {
            case 0: if (nus < 32u) usages[nus++] = data; break;        /* 4 bytes = pagina:uso (se mira solo el uso de 16 bits de abajo y la pagina de arriba) */
            case 1: umin = data & 0xFFFFu; have_range = 1; break;
            case 2: umax = data & 0xFFFFu;
                    if (have_range) for (uint32_t u = umin; u <= umax && nus < 32u; u++) usages[nus++] = u;
                    have_range = 0; break;
            default: break;
            }
        } else if (btype == 0u) {                 /* MAIN */
            if (btag == 8u) {                     /* Input */
                int is_const = data & 1u, relativo = (data & 4u) != 0;
                for (uint32_t k = 0; k < rcount; k++) {
                    uint32_t u = nus ? usages[k < nus ? k : nus - 1u] : 0u;
                    uint32_t pag = (u >> 16) ? (u >> 16) : upage;
                    u &= 0xFFFFu;
                    /* el primer X decide el informe (rid); Y, rueda y botones solo cuentan en ese mismo informe */
                    int mismo = !r->x.used || r->rid == (uint8_t)rid;
                    if (!is_const && rsize && mismo) {
                        if (pag == 0x01u && relativo) {
                            if (u == 0x30u && !r->x.used) { pon(&r->x, bitpos, rsize, lmin); r->rid = (uint8_t)rid; }
                            else if (u == 0x31u && !r->y.used) pon(&r->y, bitpos, rsize, lmin);
                            else if (u == 0x38u && !r->rueda.used) pon(&r->rueda, bitpos, rsize, lmin);
                        } else if (pag == 0x09u && u >= 1u && u <= RATON_BOTONES && rsize == 1u) {
                            if (u > r->nbtn) r->nbtn = (uint8_t)u;
                            r->btn_off[u - 1u] = bitpos;
                        }
                    }
                    bitpos = (uint16_t)(bitpos + rsize);
                }
            }
            nus = 0; have_range = 0;              /* los locales se consumen en cada main item */
        }
    }
}

int raton_mount(uint8_t dev, uint8_t idx, const uint8_t *desc, uint16_t len)
{
    int slot = -1;
    raton_umount(dev, idx);
    for (int k = 0; k < RATON_MAX; k++) if (!ratones[k].used) { slot = k; break; }
    if (slot < 0) return 0;
    raton_t *r = &ratones[slot];
    for (unsigned k = 0; k < sizeof(*r); k++) ((uint8_t *)r)[k] = 0;
    if (desc && len) parse(r, desc, len);
    r->dev = dev; r->idx = idx; r->used = 1;
    /* protocolo de informe solo si el descriptor da todo lo que hace falta: X, Y, rueda y el boton 1 (si falta algo, boot) */
    r->pend = r->x.used && r->y.used && r->rueda.used && r->nbtn >= 1u && r->x.size <= 16u && r->y.size <= 16u;
    return r->pend;
}

int raton_pendiente(uint8_t *dev, uint8_t *idx)
{
    for (int k = 0; k < RATON_MAX; k++) if (ratones[k].used && ratones[k].pend) { *dev = ratones[k].dev; *idx = ratones[k].idx; return 1; }
    return 0;
}

int raton_pedido(uint8_t dev, uint8_t idx, int ok)
{
    for (int k = 0; k < RATON_MAX; k++) {
        raton_t *r = &ratones[k];
        if (!r->used || r->dev != dev || r->idx != idx) continue;
        if (ok) { r->pend = 0; return 0; }
        if (++r->intentos >= RATON_INTENTOS) { r->pend = 0; return 1; }   /* se rinde: sigue en boot */
        return 0;
    }
    return 0;
}

void raton_umount(uint8_t dev, uint8_t idx)
{
    for (int k = 0; k < RATON_MAX; k++) if (ratones[k].used && ratones[k].dev == dev && ratones[k].idx == idx) ratones[k].used = 0;
}

void raton_reset(void) { for (int k = 0; k < RATON_MAX; k++) ratones[k].used = 0; }

static int32_t campo(const campo_t *f, const uint8_t *rep, uint16_t nbits)
{
    if (!f->used) return 0;
    uint32_t v = bits_get(rep, nbits, f->off, f->size);
    return f->lmin < 0 ? sext_bits(v, f->size) : (int32_t)v;
}

int raton_informe(uint8_t dev, uint8_t idx, int protocolo_informe, const uint8_t *rep, uint16_t len, raton_ev_t *e)
{
    e->botones = 0; e->dx = e->dy = e->rueda = 0;
    if (!protocolo_informe) {                     /* boot: botones, X, Y y, si el raton lo manda, la rueda en el 4o byte */
        if (len < 3u) return 0;
        e->botones = rep[0] & 0x1Fu; e->dx = (int8_t)rep[1]; e->dy = (int8_t)rep[2];
        if (len >= 4u) e->rueda = (int8_t)rep[3];
        return 1;
    }
    raton_t *r = 0;
    for (int k = 0; k < RATON_MAX; k++) if (ratones[k].used && ratones[k].dev == dev && ratones[k].idx == idx) r = &ratones[k];
    if (!r || len == 0u) return 0;
    if (r->rid) { if (rep[0] != r->rid) return 0; rep++; len--; }   /* otro informe del mismo interfaz (teclas multimedia...): se ignora */
    uint16_t nbits = (uint16_t)(len * 8u);
    e->dx = campo(&r->x, rep, nbits);
    e->dy = campo(&r->y, rep, nbits);
    e->rueda = campo(&r->rueda, rep, nbits);
    for (uint8_t b = 0; b < r->nbtn; b++) if (bits_get(rep, nbits, r->btn_off[b], 1)) e->botones |= (uint8_t)(1u << b);
    return 1;
}

/* velocidad: octavos. x0,25 .. x4; RAT_VEL_DEF = x1 */
static const uint8_t vel8[RAT_VEL_N] = { 2, 3, 4, 5, 6, 8, 10, 12, 16, 20, 24, 32 };
int raton_vel_octavos(int nivel)
{
    if (nivel < 0) nivel = 0;
    if (nivel >= RAT_VEL_N) nivel = RAT_VEL_N - 1;
    return vel8[nivel];
}

int32_t raton_escala(int32_t d, int nivel, int32_t *resto)
{
    if ((d > 0 && *resto < 0) || (d < 0 && *resto > 0)) *resto = 0;   /* cambio de sentido: el resto viejo no frena el primer paso */
    int32_t t = d * raton_vel_octavos(nivel) + *resto;
    int32_t q = t / 8;                            /* hacia cero: el resto conserva el signo de t */
    *resto = t - q * 8;
    return q;
}
