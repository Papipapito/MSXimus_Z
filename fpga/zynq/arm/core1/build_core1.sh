#!/bin/bash
# build_core1.sh — compila la imagen del NUCLEO 1 (MIDI interno: Munt + bucle de tiempo real) para el Cortex-A9 bare-metal con la
# toolchain ARM GNU 14.2. Salida: build/core1.elf (para JTAG) y core1.bin (lo incrusta el companion: companion/core1_img.S).
# Uso: build_core1.sh [selftest]   (selftest: core1_selftest.elf, el nucleo 1 hace tambien de PL simulado para probarlo en la placa por JTAG; no genera core1.bin)
# Flags de Munt = los del banco medido en placa (54-62 % de carga a 667 MHz): -O3, renderer de 16 bits, FASTER_MATH, sin excepciones.
set -e
cd "$(dirname "$0")"
TC="/c/Program Files (x86)/Arm GNU Toolchain arm-none-eabi/14.2 rel1/bin"
export PATH="$TC:$PATH"
M=mt32emu/src
CPU="-mcpu=cortex-a9 -mfpu=neon -mfloat-abi=hard -marm"
DEFS="-DMT32EMU_FASTER_MATH=1 -DMT32EMU_WITH_EXP2F -DMT32EMU_WITH_SNPRINTF"   # (-DC1_WFI=1 en main1.cpp: espera con WFI, sin probar en placa)
CXX="$CPU -O3 -fno-exceptions -fno-rtti -fno-threadsafe-statics -ffunction-sections -fdata-sections -std=gnu++14 -ffp-contract=off $DEFS -I$M -I."
mkdir -p build
objs=""
for f in Analog BReverbModel Display File LA32FloatWaveGenerator LA32Ramp LA32WaveGenerator MidiStreamParser Part Partial PartialManager Poly ROMInfo Synth Tables TVA TVF TVP sha1/sha1; do
    o=build/$(basename $f).o
    [ -f "$o" ] && [ "$o" -nt "$M/$f.cpp" ] && [ "$o" -nt "$M/config.h" ] || arm-none-eabi-g++ $CXX -c "$M/$f.cpp" -o "$o"
    objs="$objs $o"
done
for f in midi_core midi_gm midi_pac midi_opl4 midi_loop midi_hw; do
    arm-none-eabi-g++ $CXX -Wall -c $f.cpp -o build/$f.o
    objs="$objs build/$f.o"
done
if [ "$1" = selftest ]; then
    arm-none-eabi-g++ $CXX -Wall -DC1_SELFTEST -c main1.cpp -o build/main1_st.o
    arm-none-eabi-g++ $CXX -Wall -c selftest.cpp -o build/selftest.o
    objs="$objs build/main1_st.o build/selftest.o"
else
    arm-none-eabi-g++ $CXX -Wall -c main1.cpp -o build/main1.o
    objs="$objs build/main1.o"
fi
arm-none-eabi-gcc $CPU -O2 -c start.S -o build/start.o
objs="$objs build/start.o"
if [ "$1" = selftest ]; then
    arm-none-eabi-g++ $CPU -nostartfiles --specs=nosys.specs -T link.ld -Wl,--gc-sections -Wl,-Map=build/core1_selftest.map -Wl,--no-warn-rwx-segments -o build/core1_selftest.elf $objs -lm
    arm-none-eabi-size build/core1_selftest.elf
    echo "BUILD_OK: $(pwd)/build/core1_selftest.elf"
    exit 0
fi
arm-none-eabi-g++ $CPU -nostartfiles --specs=nosys.specs -T link.ld -Wl,--gc-sections -Wl,-Map=build/core1.map -Wl,--no-warn-rwx-segments -o build/core1.elf $objs -lm
arm-none-eabi-objcopy -O binary build/core1.elf core1.bin
arm-none-eabi-size build/core1.elf
ls -l core1.bin
echo "BUILD_OK: $(pwd)/core1.bin"
