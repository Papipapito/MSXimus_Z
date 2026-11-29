/* link.ld - imagen del nucleo 1 (MIDI interno): codigo, constantes, datos, .bss y pila dentro de 4 MB desde C1_BASE (midi_if.h).
 * El resto de la zona (heap de new, heap de sbrk, ROM, comunicacion) lo reparte midi_if.h. core1.bin = objcopy -O binary (sin .bss ni pila). */
ENTRY(_start)
MEMORY {
    ram (rwx) : ORIGIN = 0x02000000, LENGTH = 0x00400000
}
SECTIONS
{
    .vectors : { KEEP(*(.vectors)) } > ram
    .text    : { *(.text*) *(.rodata*) *(.glue_7) *(.glue_7t) KEEP(*(.init)) KEEP(*(.fini)) } > ram
    .ARM.extab : { *(.ARM.extab* .gnu.linkonce.armextab.*) } > ram
    .ARM.exidx : { __exidx_start = .; *(.ARM.exidx* .gnu.linkonce.armexidx.*) __exidx_end = .; } > ram
    .preinit_array : { PROVIDE_HIDDEN(__preinit_array_start = .); KEEP(*(.preinit_array*)) PROVIDE_HIDDEN(__preinit_array_end = .); } > ram
    .init_array : { PROVIDE_HIDDEN(__init_array_start = .); KEEP(*(SORT_BY_INIT_PRIORITY(.init_array.*))) KEEP(*(.init_array)) PROVIDE_HIDDEN(__init_array_end = .); } > ram
    .fini_array : { PROVIDE_HIDDEN(__fini_array_start = .); KEEP(*(SORT_BY_INIT_PRIORITY(.fini_array.*))) KEEP(*(.fini_array)) PROVIDE_HIDDEN(__fini_array_end = .); } > ram
    .data    : ALIGN(4096) { *(.data*) } > ram
    .bss (NOLOAD) : { __bss_start = .; *(.bss*) *(COMMON) . = ALIGN(4); __bss_end = .; } > ram
    .stack (NOLOAD) : { . = ALIGN(16); . = . + 0x20000; __stack_top = .; } > ram
    /DISCARD/ : { *(.eh_frame*) }
}
