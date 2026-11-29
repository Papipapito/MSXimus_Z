/* config.h a mano para compilar mt32emu 2.8.4 como biblioteca estatica solo C++ (sin CMake): lo que CMake generaria a partir de
 * config.h.in con una compilacion estatica de la API C++ completa (MT32EMU_EXPORTS_TYPE 0, sin etiquetado de versiones).
 * Este fichero NO es de Munt: es de MSXimus (ver ../ORIGEN.txt). */
#ifndef MT32EMU_CONFIG_H
#define MT32EMU_CONFIG_H

#define MT32EMU_VERSION      "2.8.4"
#define MT32EMU_VERSION_MAJOR 2
#define MT32EMU_VERSION_MINOR 8
#define MT32EMU_VERSION_PATCH 4
#define MT32EMU_EXPORTS_TYPE 0
#undef MT32EMU_SHARED
#define MT32EMU_WITH_VERSION_TAGGING 0
#undef MT32EMU_RUNTIME_VERSION_CHECK

#endif
