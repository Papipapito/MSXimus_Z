/* start.S - arranque del NUCLEO 1 del Cortex-A9 (MIDI interno, Munt). Lo lanza el companion (core 0): escribe la direccion de entrada
 * (C1_BASE, la primera instruccion de la imagen es el vector de reset) en 0xFFFFFFF0 y hace SEV; el core 1 esperaba en la ROM de arranque.
 * Tambien se puede cargar por JTAG (xsdb: dow core1.elf; con). MMU y caches los enciende main() con su propia tabla (main1.cpp);
 * aqui: caches fuera, VBAR, NEON, pila, .bss, constructores y main. */
    .syntax unified
    .arm
    .fpu neon
    .section .vectors, "ax"
    .align 5
    .global _vector_table
_vector_table:
    b   _start
    b   ex_undef
    b   ex_svc
    b   ex_pabt
    b   ex_dabt
    b   .
    b   ex_irq
    b   ex_fiq
ex_undef: mov r0, #1
          b exc_common
ex_svc:   mov r0, #2
          b exc_common
ex_pabt:  mov r0, #3
          b exc_common
ex_dabt:  mov r0, #4
          b exc_common
ex_irq:   mov r0, #6
          b exc_common
ex_fiq:   mov r0, #7
          b exc_common

/* excepcion: deja numero, lr y los registros de fallo en c1_com.exc (0x03F00050, midi_if.h), pone state = C1_ST_EXC y se para */
exc_common:
    ldr     r1, =0x03F00050
    str     r0, [r1, #0]
    str     lr, [r1, #4]
    mrc     p15, 0, r2, c5, c0, 0       /* DFSR */
    str     r2, [r1, #8]
    mrc     p15, 0, r2, c6, c0, 0       /* DFAR */
    str     r2, [r1, #12]
    mrc     p15, 0, r2, c5, c0, 1       /* IFSR */
    str     r2, [r1, #16]
    mrc     p15, 0, r2, c6, c0, 2       /* IFAR */
    str     r2, [r1, #20]
    ldr     r1, =0x03F00004             /* c1_com.state = C1_ST_EXC */
    mov     r2, #7
    str     r2, [r1]
    dsb
1:  b       1b

    .text
    .global _start
_start:
    cpsid   aif
    mrc     p15, 0, r0, c1, c0, 0       /* SCTLR: MMU, D-cache, I-cache, predictor fuera; vectores en VBAR */
    bic     r0, r0, #0x1
    bic     r0, r0, #0x4
    bic     r0, r0, #0x1000
    bic     r0, r0, #0x800
    bic     r0, r0, #0x2000
    mcr     p15, 0, r0, c1, c0, 0
    mov     r0, #0
    mcr     p15, 0, r0, c7, c5, 0       /* ICIALLU */
    mcr     p15, 0, r0, c7, c5, 6       /* BPIALL */
    mcr     p15, 0, r0, c8, c7, 0       /* TLBIALL */
    dsb
    isb
    ldr     r0, =_vector_table
    mcr     p15, 0, r0, c12, c0, 0      /* VBAR */
    mrc     p15, 0, r0, c1, c0, 2       /* CPACR: cp10/cp11 completos (VFP + NEON) */
    orr     r0, r0, #(0xF << 20)
    mcr     p15, 0, r0, c1, c0, 2
    isb
    mov     r0, #0x40000000
    vmsr    fpexc, r0
    cps     #0x13
    ldr     sp, =__stack_top
    ldr     r0, =__bss_start
    ldr     r1, =__bss_end
    mov     r2, #0
1:  cmp     r0, r1
    strlo   r2, [r0], #4
    blo     1b
    bl      __libc_init_array           /* constructores estaticos (QuietRH...) */
    bl      main
2:  b       2b

/* ---- utilidades de cache (L1 D del A9: 32 KB, 4 vias, lineas de 32 B = 256 conjuntos) ---- */
    .global dcache_inval_all
dcache_inval_all:
    mov     r0, #0
3:  mov     r1, #0
4:  lsl     r2, r1, #30
    orr     r2, r2, r0, lsl #5
    mcr     p15, 0, r2, c7, c6, 2       /* DCISW */
    add     r1, r1, #1
    cmp     r1, #4
    blo     4b
    add     r0, r0, #1
    cmp     r0, #256
    blo     3b
    dsb
    bx      lr

    .global dcache_clean_inval_all
dcache_clean_inval_all:
    mov     r0, #0
5:  mov     r1, #0
6:  lsl     r2, r1, #30
    orr     r2, r2, r0, lsl #5
    mcr     p15, 0, r2, c7, c14, 2      /* DCCISW */
    add     r1, r1, #1
    cmp     r1, #4
    blo     6b
    add     r0, r0, #1
    cmp     r0, #256
    blo     5b
    dsb
    bx      lr

    .global mmu_enable                  /* r0 = tabla de primer nivel (16 KB alineada) */
mmu_enable:
    mov     r1, #0
    mcr     p15, 0, r1, c2, c0, 2       /* TTBCR = 0 */
    mcr     p15, 0, r0, c2, c0, 0       /* TTBR0 (recorridos sin cache) */
    mvn     r1, #0
    mcr     p15, 0, r1, c3, c0, 0       /* DACR: manager */
    mov     r1, #0
    mcr     p15, 0, r1, c8, c7, 0       /* TLBIALL */
    mcr     p15, 0, r1, c7, c5, 0       /* ICIALLU */
    mcr     p15, 0, r1, c7, c5, 6       /* BPIALL */
    dsb
    isb
    mrc     p15, 0, r1, c1, c0, 0
    orr     r1, r1, #0x1                /* M */
    orr     r1, r1, #0x4                /* C */
    orr     r1, r1, #0x1000             /* I */
    orr     r1, r1, #0x800              /* Z */
    mcr     p15, 0, r1, c1, c0, 0
    dsb
    isb
    bx      lr

    .global pmu_start                   /* contador de ciclos del propio core: PMCCNTR, 1 cuenta por ciclo */
pmu_start:
    mov     r0, #5                      /* PMCR: E (habilita) + C (pone a cero el contador de ciclos); D = 0 */
    mcr     p15, 0, r0, c9, c12, 0
    mov     r0, #0x80000000
    mcr     p15, 0, r0, c9, c12, 1      /* PMCNTENSET: contador de ciclos */
    isb
    bx      lr

    .global read_ccnt
read_ccnt:
    mrc     p15, 0, r0, c9, c13, 0
    bx      lr

    .global pmu_cfg                     /* void pmu_cfg(n, evento): contador n (0..5) cuenta el evento y se habilita */
pmu_cfg:
    mcr     p15, 0, r0, c9, c12, 5      /* PMSELR = n */
    isb
    mcr     p15, 0, r1, c9, c13, 1      /* PMXEVTYPER = evento */
    mov     r2, #1
    lsl     r2, r2, r0
    mcr     p15, 0, r2, c9, c12, 1      /* PMCNTENSET: habilita el contador n */
    isb
    bx      lr

    .global pmu_read                    /* uint32_t pmu_read(n) */
pmu_read:
    mcr     p15, 0, r0, c9, c12, 5      /* PMSELR = n */
    isb
    mrc     p15, 0, r0, c9, c13, 2      /* PMXEVCNTR */
    bx      lr
