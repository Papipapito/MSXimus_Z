/* midi_opl4.h — motor OPL4 del nucleo 1: traduce mensajes MIDI General MIDI a escrituras de la PARTE DE ONDAS del OPL4 (MoonSound) con la YRW801.
 * No genera audio en el ARM: el PL aplica las parejas (registro, dato) por el anillo ARM -> OPL4 (docs/tecnica/18-midi.md, apartado 14.3) y su motor de ondas
 * (con la YRW801 de la DDR) suena por la fila "OPL4 wave" del mezclador. La tabla de instrumentos (opl4_tab.h) es la del driver de ALSA para la YRW801.
 * Sin hardware aqui: la salida es una funcion que pone la plataforma (en la placa, o4_escribir de midi_hw; en el banco, un registro de las escrituras). */
#ifndef MIDI_OPL4_H
#define MIDI_OPL4_H
#include <stdint.h>

namespace opl4 {

typedef int (*salida_t)(uint8_t reg, uint8_t dat);        /* una pareja al anillo; 0 = no ha cabido (la escritura se pierde) */

void     salida(salida_t f);
void     abrir(bool todos24);                             /* todos24: los 24 canales de onda; si no, solo el 8..23 (los 0..7 son del MSX, 18-midi.md 14.3) */
void     cerrar(void);                                    /* todas las voces fuera */
void     alimenta_byte(uint8_t b);                        /* un byte MIDI crudo (running status; SysEx y tiempo real se ignoran) */
void     reset_midi(void);                                /* todas las voces fuera y controladores a su valor inicial */
uint32_t voces(void);                                     /* voces con la tecla pulsada o sostenidas */
uint32_t escritas(void);                                  /* parejas entregadas a la salida desde abrir() */

}
#endif
