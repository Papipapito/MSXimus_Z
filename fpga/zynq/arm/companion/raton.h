/* raton.h — ratones USB con rueda: descriptor, informes y velocidad del puntero (raton.c) */
#ifndef RATON_H
#define RATON_H
#include <stdint.h>

#define RATON_MAX      4
#define RATON_BOTONES  5
#define RAT_VEL_N      12                         /* niveles de velocidad: x0,25 .. x4 */
#define RAT_VEL_DEF    5                          /* x1 */

typedef struct { uint8_t botones; int32_t dx, dy, rueda; } raton_ev_t;

/* 1 = el descriptor trae X, Y, rueda y botones: conviene pasar el interfaz a protocolo de informe */
int     raton_mount(uint8_t dev, uint8_t idx, const uint8_t *desc, uint16_t len);
void    raton_umount(uint8_t dev, uint8_t idx);
#define RATON_INTENTOS 20                         /* SET_PROTOCOL con el canal de control ocupado: reintentos cada 50 ms */
int     raton_pendiente(uint8_t *dev, uint8_t *idx);   /* 1 = hay uno por pasar a protocolo de informe */
int     raton_pedido(uint8_t dev, uint8_t idx, int ok); /* ok = orden enviada; 1 = se rinde (sigue en boot) */
void    raton_reset(void);
/* 1 = informe de raton valido en e (protocolo_informe: lo que dice tuh_hid_get_protocol) */
int     raton_informe(uint8_t dev, uint8_t idx, int protocolo_informe, const uint8_t *rep, uint16_t len, raton_ev_t *e);
int     raton_vel_octavos(int nivel);
int32_t raton_escala(int32_t d, int nivel, int32_t *resto);

#endif
