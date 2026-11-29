/* midi_loop.h — el bucle de tiempo real del nucleo 1 (ordenes del nucleo 0, FIFO MIDI del PL, render a 32 kHz, anillo de PCM, carga).
 * Independiente de la plataforma: main1.cpp (placa) y tests/midi_host (PC) le dan los ganchos c1_*. */
#ifndef MIDI_LOOP_H
#define MIDI_LOOP_H
#include <stdint.h>
#include "midi_if.h"

/* ganchos de la plataforma */
extern "C" uint32_t c1_ticks(void);                      /* contador libre de 32 bits */
extern "C" void c1_espera(void);                         /* un rato sin trabajo (WFI con el temporizador, o nada) */
extern "C" const uint8_t *c1_rom_ptr(uint32_t addr);     /* direccion de la tabla de ROM -> puntero (identidad en la placa) */
extern "C" void c1_heap_reset(void);
extern "C" void c1_dcache_flush(void);                   /* limpia e invalida la L1 de datos (las ROM las reescribe el nucleo 0 por debajo: nada rancio) */

void bucle_init(c1_com_t *com, uint32_t ticks_por_s);
void bucle_paso(void);                                   /* una vuelta; no bloquea */

#endif
