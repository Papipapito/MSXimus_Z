/* midi_pac.h — conversor MIDI-PAC: escrituras del OPLL (YM2413, MSX-MUSIC) -> mensajes MIDI. Port a C++ de opll2midi.py (prototipo en
 * companion/tests/midi_host/pac_ref/): mismos eventos que el Python (lo comprueba tests/midi_host/run_pac_host.sh con los VGM de MSXgl).
 * Sin nada de hardware ni de heap (compila para el nucleo 1 y para el PC).
 *
 *   destino GM    : 9 canales melodicos OPLL -> canales MIDI 1-9, ritmo -> canal 10; programas General MIDI (tambien para el motor OPL4).
 *   destino MT-32 : 8 partes melodicas (canales 2-9) repartidas dinamicamente + ritmo al 10; programas = patches de la memoria del MT-32 (tambien CM-32L).
 * El tiempo entra en ticks de `tick_hz` (el contador de 32 kHz del PL) y los eventos salen en milisegundos (1 ms = 1 tick MIDI del prototipo). */
#ifndef MIDI_PAC_H
#define MIDI_PAC_H
#include <stdint.h>

namespace pac {

enum { DEST_GM = 0, DEST_MT32 = 1 };

/* ch = canal MIDI 0-15 del mensaje; -1 = SysEx (F0 ... F7 completo). `tick_ms` puede ser FUTURO (la nota de apagado de un golpe de ritmo, +80 ms):
 * quien recibe decide cuando entregarla. */
typedef void (*emit_t)(void *ctx, uint32_t tick_ms, int ch, const uint8_t *d, uint32_t n);

/* clk_hz = reloj del OPLL (3 579 545); ofs_ms = hueco que se suma a todos los tiempos de las notas (el prototipo usa 200; en la placa 0) */
void init(int destino, uint32_t clk_hz, uint32_t tick_hz, uint32_t ofs_ms, emit_t fn, void *ctx);
void setup(void);                                         /* SysEx y CC de arranque del destino (GM System On, o reset y reparto de partes del MT-32) */
void write(uint32_t t, uint8_t reg, uint8_t val);         /* una escritura del OPLL en el tick t (monotono) */
void poll(uint32_t ahora);                                /* sin escrituras: cierra el grupo en curso si lleva mas de 2 ms quieto */
void finish(uint32_t t_ms);                               /* flush y todas las notas fuera (solo el banco; en la placa: al cambiar de entrada) */
uint32_t notas(void);                                     /* notas emitidas desde init */
uint32_t ms_de(uint32_t t);                               /* tick -> ms de salida (con ofs_ms) */

}
#endif
