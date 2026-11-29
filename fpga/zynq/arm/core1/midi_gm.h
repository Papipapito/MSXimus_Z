/* midi_gm.h — motor General MIDI del nucleo 1: TinySoundFont (core1/tsf/) con un SoundFont .sf2 que deja el nucleo 0 en la DDR (midi_if.h, C1_SF2).
 * Misma forma que midi_core.h (Munt): abrir / cerrar / alimenta / render. Sin nada de hardware (compila para el nucleo 1 y para el PC). */
#ifndef MIDI_GM_H
#define MIDI_GM_H
#include <stdint.h>
#include "midi_if.h"

namespace gm {

/* Comprueba la cabecera del .sf2 (RIFF 'sfbk', version 2.x: el SF3 comprimido no se admite) y lo abre con `voces` voces como maximo.
 * Las muestras NO se copian: el sintetizador las lee en sitio (16 bits). Devuelve C1_ST_ACTIVO, C1_ST_SIN_ROM (no es un .sf2 valido) o C1_ST_ERROR
 * (sin memoria). `descr` = nombre del banco (chunk INAM). */
bool     valido(const uint8_t *sf2, uint32_t tam);          /* cabecera de un .sf2 que sabemos abrir (version 2.x), sin abrirlo */
int      abrir(const uint8_t *sf2, uint32_t tam, uint32_t voces, char *descr, uint32_t cap_descr);
void     cerrar(void);
bool     abierto(void);
void     alimenta(const uint8_t *b, uint32_t n);          /* bytes MIDI crudos: running status, SysEx (solo se mira el GM System On), tiempo real ignorado */
void     reset_midi(void);                                /* todas las notas fuera, controladores y programas a su valor inicial */
void     render(int16_t *lr, uint32_t tramas);            /* L,R intercalados */
uint32_t parciales(void);                                 /* voces activas */
uint32_t heap_usado(void);                                /* bytes que ha pedido el motor a operator new desde abrir() (banco y medida) */

}
#endif
