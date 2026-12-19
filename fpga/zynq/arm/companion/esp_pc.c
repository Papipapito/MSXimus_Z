/* esp_pc.c - "Mi PC" en el File-Hunter con cable (19/12/2026). Las busquedas "pc." del menu llegan por la conexion virtual de
 * esp_tsx.c ("tsx.msximus"); aqui se piden al programa Net Transfer del PC (pcweb_core.h) y se contestan con el formato del
 * File-Hunter. Con WiFi lo mismo lo hace la ESP32-S3 (PcWeb.ino de ESP32-for-FPGA).
 *
 * Nada bloquea: una sola peticion a la vez, por estados, con la API raw de lwIP. El fichero se baja ENTERO a la DDR (PC_BUF) antes
 * de empezar a contestar, para dar su CRC32 en la linea meta: asi el menu comprueba lo que ha quedado en la tarjeta. */
#include "xil_types.h"
#include "lwip/sys.h"
#include "lwip/tcp.h"
#include "lwip/udp.h"
#include "log.h"
#include "net.h"
#include "esp.h"
#include "pcweb_core.h"

extern void net_ip(u8 ip[4]);                  /* net.c: la IP, 0.0.0.0 sin enlace */

#ifndef PC_BUF
#define PC_BUF        ((u8 *)0x04000000U)       /* 16 MB de la DDR que no usa nadie mas (03-mapas-memoria.md); con cache (mmu.c) */
#endif
#define PC_DISC_MS    3500U                     /* el PC se anuncia cada segundo */
#define PC_CONN_MS    3000U                     /* el menu espera ~10 s por lista: 3,5 + 3 caben */
#define PC_IDLE_MS    8000U
#define PC_FRESH_MS   5000U

enum { PJ_IDLE = 0, PJ_DISC, PJ_CONN, PJ_HDR, PJ_BODY, PJ_READY };

static pcw_list_t list;
static u8  list_ok, list_none;                  /* list_none: la ultima busqueda no encontro el PC */
static u32 list_ms;
static char list_q[64];

static struct udp_pcb *ann_pcb;                 /* anuncios: se escucha siempre */
static ip_addr_t ann_ip;
static u16 ann_port;
static u32 ann_ms;
static u8  ann_seen;

static struct {
    u8  st, slot, want_file, is_file, closed, done, fin_set;
    int type, item;
    char q[64];
    pcw_query_t pq;
    struct tcp_pcb *pcb;
    ip_addr_t ip;
    u16 port;
    u32 t0, t_last, got, size, crc, rsplen, pos, filelen, fin_ms;
    pcw_http_t h;
    const pcw_ent_t *e;
    char rsp[PCW_RSPMAX];
} j;

static int elapsed(u32 since, u32 ms) { return (s32)(sys_now() - since) > (s32)ms; }
static int same(const char *a, const char *b) { while (*a && *a == *b) { a++; b++; } return *a == *b; }

static void ann_cb(void *arg, struct udp_pcb *pcb, struct pbuf *p, const ip_addr_t *a, u16_t port)
{
    u8 b[8];
    u16 hp;
    (void)arg; (void)pcb; (void)port;
    if (p == NULL) return;
    if (pbuf_copy_partial(p, b, sizeof b, 0) >= 6U && pcw_announce(b, p->tot_len, &hp)) {
        if (!ann_seen || !ip_addr_cmp(&ann_ip, a) || ann_port != hp) { log_str("esp: Net Transfer en el PC "); log_dec(ip4_addr4(ip_2_ip4(a))); log_str("\n"); }
        ann_ip = *a; ann_port = hp; ann_ms = sys_now(); ann_seen = 1;
    }
    pbuf_free(p);
}

static void drop(void)                          /* suelta el socket (nunca desde sus llamadas de vuelta) */
{
    if (j.pcb) { tcp_arg(j.pcb, NULL); tcp_recv(j.pcb, NULL); tcp_err(j.pcb, NULL); tcp_sent(j.pcb, NULL); tcp_abort(j.pcb); j.pcb = NULL; }
}

static void reply(void)                         /* la respuesta al menu ya esta: lista, aviso o error */
{
    j.st = PJ_READY; j.pos = 0; j.filelen = 0;
}
static void fail(const char *why)
{
    log_str("esp: mi PC: "); log_str(why); log_str("\n");
    drop();
    if (j.want_file) j.rsplen = pcw_head(j.rsp, 503, 0);
    else {
        list_ok = 0; list_none = 1; list_ms = sys_now();
        j.rsplen = pcw_rspmsg(PCW_NOPC, j.rsp);
    }
    reply();
}

static void request(int file);

static void finished(void)                      /* cuerpo completo */
{
    drop();
    if (!j.is_file) {
        u32 i;
        pcw_end(&list);
        list_ok = 1; list_none = 0; list_ms = sys_now();
        for (i = 0; i < sizeof list_q; i++) list_q[i] = j.q[i];
        log_str("esp: mi PC: lista \""); log_str(j.pq.filter); log_str("\": "); log_dec(list.n); log_str(" ficheros\n");
        if (j.want_file) { request(1); return; }
        j.rsplen = pcw_rsplist(&list, j.type, j.rsp);
        reply();
        return;
    }
    list.e[j.e - list.e].size = j.got;          /* el fichero puede haber cambiado desde la lista */
    j.rsplen = pcw_rspmeta(&list, j.e, ~j.crc, j.rsp);
    log_str("esp: mi PC: "); log_str(list.pool + j.e->off); log_str(" "); log_dec(j.got); log_str(" B en "); log_dec(sys_now() - j.t0); log_str(" ms\n");
    reply();
    j.filelen = j.got;
}

static err_t recv_cb(void *arg, struct tcp_pcb *pcb, struct pbuf *p, err_t err)
{
    struct pbuf *q;
    (void)arg; (void)err;
    if (p == NULL) { j.closed = 1; return ERR_OK; }
    j.t_last = sys_now();
    for (q = p; q != NULL; q = q->next) {
        const u8 *d = (const u8 *)q->payload;
        u32 n = q->len;
        while (n && j.st == PJ_HDR) {
            int c = pcw_httpbyte(&j.h, (char)*d++);
            n--;
            if (c < 0 || (c > 0 && c != 200) || (c > 0 && j.is_file && (!j.h.haslen || j.h.len == 0U || j.h.len > PCW_MAXFILE))) { j.done = 2; j.st = PJ_BODY; }
            else if (c == 200) { j.st = PJ_BODY; j.size = j.h.haslen ? j.h.len : 0xFFFFFFFFU; if (j.size == 0U) j.done = 1; }
        }
        if (n == 0U || j.st != PJ_BODY || j.done) continue;
        if (n > j.size - j.got) n = j.size - j.got;
        if (j.is_file) { u32 i; u8 *o = PC_BUF + j.got; for (i = 0; i < n; i++) o[i] = d[i]; j.crc = pcw_crc(j.crc, d, n); }
        else pcw_feed(&list, d, n);
        j.got += n;
        if (j.got >= j.size) j.done = 1;
    }
    tcp_recved(pcb, p->tot_len);
    pbuf_free(p);
    return ERR_OK;
}
static void err_cb(void *arg, err_t err) { (void)arg; (void)err; j.pcb = NULL; j.closed = 1; }     /* lwIP ya libero el pcb */

static err_t conn_cb(void *arg, struct tcp_pcb *pcb, err_t err)
{
    static char req[3 * PCW_LINE + 80];
    u32 n;
    (void)arg; (void)err;
    n = j.is_file ? pcw_getfile(&list, j.e, req) : pcw_getlist(req);
    if (tcp_write(pcb, req, (u16_t)n, TCP_WRITE_FLAG_COPY) != ERR_OK) { j.done = 2; return ERR_OK; }
    tcp_output(pcb);
    j.st = PJ_HDR; j.t_last = sys_now();
    return ERR_OK;
}

static void request(int file)                   /* abre el TCP al PC y pide la lista o el fichero */
{
    j.is_file = (u8)file; j.got = 0; j.size = 0; j.crc = 0xFFFFFFFFU; j.closed = 0; j.done = 0;
    pcw_httpinit(&j.h);
    if (file) {
        j.e = pcw_item(&list, j.type, j.item);
        if (j.e == NULL) { fail("ese fichero ya no esta"); return; }
    } else pcw_begin(&list, j.pq.filter);
    j.pcb = tcp_new();
    if (j.pcb == NULL) { fail("sin pcb"); return; }
    tcp_recv(j.pcb, recv_cb); tcp_err(j.pcb, err_cb);
    j.st = PJ_CONN; j.t_last = sys_now();
    if (tcp_connect(j.pcb, &j.ip, j.port, conn_cb) != ERR_OK) fail("tcp_connect");
}

static void go(void)                            /* ya se sabe donde esta el PC */
{
    request(j.want_file && list_ok && same(list_q, j.q));
}

int pc_is_query(const char *req)                /* esp_tsx.c: esta peticion es de "mi PC"? */
{
    char q[64];
    pcw_query_t pq;
    pcw_reqquery(req, q, sizeof q);
    pcw_query(q, &pq);
    return pq.pc;
}

void pc_start(u8 slot, const char *req)
{
    drop();                                      /* una a la vez: la de antes, si la habia, la abandono el menu */
    j.slot = slot; j.fin_set = 0; j.rsplen = 0; j.pos = 0; j.filelen = 0; j.t0 = sys_now();
    pcw_reqquery(req, j.q, sizeof j.q);
    pcw_query(j.q, &j.pq);
    j.type = pcw_reqtype(req); j.item = pcw_reqitem(req); j.want_file = j.item >= 0;
    if (j.type < 0) { j.rsplen = pcw_head(j.rsp, 404, 0); reply(); return; }
    if (!j.want_file && j.type != PCW_ROM && !elapsed(list_ms, 60000U) && (list_none || (list_ok && same(list_q, j.q)))) {
        if (list_none) { pcw_begin(&list, ""); list_ok = 0; }           /* dsk, cas y tsx van detras de rom: misma lista, sin volver a pedirla */
        j.rsplen = pcw_rsplist(&list, j.type, j.rsp);
        reply();
        return;
    }
    if (!esp_net_ok()) { fail("sin red"); return; }
    if (j.pq.iplast) {
        u8 ip[4];
        net_ip(ip);
        IP_ADDR4(&j.ip, ip[0], ip[1], ip[2], j.pq.iplast); j.port = PCW_PORT_HTTP;
        go();
        return;
    }
    if (ann_seen && !elapsed(ann_ms, PC_FRESH_MS)) { j.ip = ann_ip; j.port = ann_port; go(); return; }
    j.st = PJ_DISC; j.t_last = sys_now();
}

void pc_poll(void)
{
    if (ann_pcb == NULL && esp_net_ok()) {
        ann_pcb = udp_new();
        if (ann_pcb && udp_bind(ann_pcb, IP_ADDR_ANY, PCW_PORT_UDP) == ERR_OK) udp_recv(ann_pcb, ann_cb, NULL);
        else if (ann_pcb) { udp_remove(ann_pcb); ann_pcb = NULL; }
    }
    switch (j.st) {
        case PJ_DISC:
            if (ann_seen && (!elapsed(ann_ms, PC_FRESH_MS) || elapsed(j.t_last, PC_DISC_MS))) { j.ip = ann_ip; j.port = ann_port; go(); }
            else if (elapsed(j.t_last, PC_DISC_MS)) fail("no se anuncia ningun PC");
            break;
        case PJ_CONN:
            if (j.closed || j.done == 2) fail("el PC no acepta la conexion");
            else if (elapsed(j.t_last, PC_CONN_MS)) fail("el PC no contesta");
            break;
        case PJ_HDR: case PJ_BODY:
            if (j.done == 1) finished();
            else if (j.done == 2) fail("respuesta rara del PC");
            else if (j.closed) { if (j.st == PJ_BODY && !j.is_file && j.size == 0xFFFFFFFFU) finished(); else fail("el PC corto la conexion"); }
            else if (elapsed(j.t_last, PC_IDLE_MS)) fail("el PC dejo de mandar");
            break;
        default: break;
    }
}

/* ---- la conexion virtual vista desde esp_tsx.c ---- */
u32 pc_avail(u8 slot) { return (j.slot == slot && j.st == PJ_READY) ? j.rsplen + j.filelen - j.pos : 0U; }

u32 pc_read(u8 slot, u8 *dst, u32 n)
{
    u32 got = 0;
    if (j.slot != slot || j.st != PJ_READY) return 0;
    while (got < n && j.pos < j.rsplen) dst[got++] = (u8)j.rsp[j.pos++];
    while (got < n && j.pos - j.rsplen < j.filelen) { dst[got++] = PC_BUF[j.pos - j.rsplen]; j.pos++; }
    if (!j.fin_set && j.pos >= j.rsplen + j.filelen) { j.fin_set = 1; j.fin_ms = sys_now(); }
    return got;
}
int pc_connected(u8 slot) { return j.slot == slot && j.st != PJ_IDLE && (j.st != PJ_READY || j.pos < j.rsplen + j.filelen); }
int pc_finished(u8 slot) { return j.slot == slot && j.st == PJ_READY && j.fin_set && elapsed(j.fin_ms, 3000U); }
void pc_close(u8 slot) { if (j.slot == slot) { drop(); j.st = PJ_IDLE; } }
