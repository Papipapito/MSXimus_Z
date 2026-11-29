/* midi_core.h — el sintetizador: eleccion de ROM, Munt y parser MIDI. Sin nada de hardware (compila para el nucleo 1 y para el PC). */
#ifndef MIDI_CORE_H
#define MIDI_CORE_H
#include <stdint.h>
#include "midi_if.h"

struct rom_fichero { const uint8_t *datos; uint32_t tam; };

namespace midi {

/* Identifica cada fichero por tamano y SHA-1 (como Munt), elige la mejor pareja control + PCM compatible (orden de preferencia en
 * midi_core.cpp; admite las ROM partidas en _a/_b y _l/_h) y abre el sintetizador (16 bits, 32 kHz, analogico COARSE).
 * Devuelve C1_ST_ACTIVO, C1_ST_SIN_ROM (ninguna pareja valida) o C1_ST_ERROR (Synth::open ha fallado). */
/* familia: 0 = cualquiera (preferencia de ORDEN), 1 = solo MT-32, 2 = solo CM-32L, 3 = solo analizar (devuelve C1_ST_ESPERA, no abre). disp (si no es 0): bit 0 =
 * hay pareja MT-32 valida, bit 1 = hay pareja CM-32L valida (lo que haya en las ROM, se abra o no). */
int      abrir(const rom_fichero *f, uint32_t n, char *descr, uint32_t cap_descr, char *maquina, uint32_t cap_maq, int familia = 0, uint32_t *disp = 0);
void     cerrar(void);
bool     abierto(void);
void     alimenta(const uint8_t *b, uint32_t n);          /* bytes MIDI crudos: running status, SysEx fragmentado, tiempo real */
void     reset_midi(void);                                /* SysEx de reinicio de Roland (7F 00 00 00 01): todas las notas fuera y parametros por defecto */
void     modo_banco(bool si);                             /* solo el banco: los mensajes se aplican en el acto (playMsgNow), como el banco de Munt de la placa */
void     render(int16_t *lr, uint32_t tramas);            /* L,R intercalados */
uint32_t parciales(void);                                 /* parciales activas (0..32) */

}
#endif
