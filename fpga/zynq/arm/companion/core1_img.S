/* core1_img.S ? la imagen del nucleo 1 (MIDI interno: Munt + bucle de tiempo real, fpga/zynq/arm/core1/) incrustada en el companion.
 * Se genera con core1/build_core1.sh (core1.bin: objcopy -O binary de la imagen enlazada en C1_BASE = 0x02000000, midi_if.h);
 * midi.c la copia a esa direccion y lanza el nucleo 1. La ruta es relativa a companion/ (build.sh compila desde aqui). */
    .section .core1img,"a"                          /* 17/11/2026: seccion propia, detras de .data (lscript.ld): asi core1.bin (228 KB) ya no empuja el resto de .rodata mas alla de 0x200000 (el megabyte con cache de mmu.c) */
    .balign 32
    .global core1_bin
core1_bin:
    .incbin "../core1/core1.bin"
    .global core1_bin_end
core1_bin_end:
    .balign 4
