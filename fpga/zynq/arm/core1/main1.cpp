/* main1.cpp — NUCLEO 1 del Cortex-A9: MIDI interno (Munt, emulador del Roland MT-32 / CM-32L). Arrancado por el companion (midi.c).
 * MMU propia (0x02000000-0x03EFFFFF y el .sf2 de 0x08000000-0x0AFFFFFF normal write-back; todo lo demas, incluido el bloque de comunicacion 0x03F00000 y el MIDI_BASE
 * 0x1FFC0000 del PL, strongly-ordered), L1 activas, NEON activo, temporizador = PMCCNTR del propio core (1 cuenta por ciclo de CPU).
 * No enciende la L2 (PL310) ni toca nada fuera de su zona salvo LEER SLCR (frecuencia de la CPU) y su GIC/temporizador privados. */
#include <stdint.h>
#include <stddef.h>
#include <new>
#include "midi_if.h"
#include "midi_loop.h"
#ifdef C1_SELFTEST
extern "C" void selftest_init(void);
extern "C" void selftest_tick(void);
#endif

extern "C" {
void dcache_inval_all(void);
void dcache_clean_inval_all(void);
void mmu_enable(uint32_t *l1);
void pmu_start(void);
uint32_t read_ccnt(void);
void _init(void) {}
void _fini(void) {}
}

static uint32_t l1[4096] __attribute__((aligned(16384)));

static void mmu_init(void)
{
    for (uint32_t i = 0; i < 4096u; i++) l1[i] = (i << 20) | 0x00000C02u;                          /* strongly-ordered */
    for (uint32_t i = C1_MB_NORMAL_LO; i <= C1_MB_NORMAL_HI; i++) l1[i] = (i << 20) | 0x00001C0Eu; /* normal WBWA (zona privada del core 1) */
    /* 18/11/2026: el .sf2 TAMBIEN normal (lo decian midi_if.h y la cabecera, pero faltaba): strongly-ordered, TinySoundFont lo lee con accesos
     * desalineados (fallo de alineacion -> excepcion -> "core 1 error" en la placa) y ademas muy despacio. Solo lo lee; c1_dcache_flush en cada CARGAR. */
    for (uint32_t i = C1_MB_SF2_LO; i <= C1_MB_SF2_HI; i++) l1[i] = (i << 20) | 0x00001C0Eu;
    __asm__ volatile("dsb" ::: "memory");
    dcache_inval_all();
    mmu_enable(l1);
}

/* ---- heap de operator new: empuje, se reinicia con el sintetizador cerrado (c1_heap_reset) ---- */
static uint32_t heap_ptr = C1_HEAP;
static c1_com_t *const COM = (c1_com_t *)C1_COM;

static void *halloc(size_t n)
{
    n = (n + 15u) & ~(size_t)15u;
    if (heap_ptr + n > C1_HEAP + C1_HEAP_SZ) { COM->state = C1_ST_ERROR; for (;;) {} }
    void *p = (void *)heap_ptr; heap_ptr += (uint32_t)n;
    { uint32_t *z = (uint32_t *)p; for (size_t i = 0; i < n / 4; i++) z[i] = 0; }   /* a cero, como en el banco (reproducible) */
    return p;
}
void *operator new(size_t n) { return halloc(n); }
void *operator new[](size_t n) { return halloc(n); }
void *operator new(size_t n, const std::nothrow_t &) noexcept { return halloc(n); }
void operator delete(void *) noexcept {}
void operator delete[](void *) noexcept {}
void operator delete(void *, size_t) noexcept {}
void operator delete[](void *, size_t) noexcept {}
extern "C" void __cxa_pure_virtual() { for (;;) {} }
void *__dso_handle;
extern "C" int __cxa_atexit(void (*)(void *), void *, void *) { return 0; }
extern "C" void c1_heap_reset(void) { heap_ptr = C1_HEAP; }

/* ---- _sbrk para newlib (snprintf de Munt, etc.) ---- */
extern "C" void *_sbrk(int incr)
{
    static uint32_t brk = C1_SBRK;
    uint32_t old = brk;
    if (brk + (uint32_t)incr > C1_SBRK + C1_SBRK_SZ) return (void *)-1;
    brk += (uint32_t)incr;
    return (void *)old;
}

/* ---- ganchos de la plataforma ---- */
#define REG(a)      (*(volatile uint32_t *)(a))
#define ICDDCR      REG(0xF8F01000u)
#define ICDISER0    REG(0xF8F01100u)       /* SGI/PPI: bancados por CPU */
#define ICCICR      REG(0xF8F00100u)
#define ICCPMR      REG(0xF8F00104u)
#define PTIM_LOAD   REG(0xF8F00600u)
#define PTIM_CTRL   REG(0xF8F00608u)
#define PTIM_ISR    REG(0xF8F0060Cu)


extern "C" uint32_t c1_ticks(void) { return read_ccnt(); }
extern "C" void c1_dcache_flush(void) { dcache_clean_inval_all(); }
extern "C" const uint8_t *c1_rom_ptr(uint32_t addr) { return (const uint8_t *)addr; }

#ifndef C1_WFI
#define C1_WFI 0                           /* 0 = espera activa (medido en placa por JTAG: 59-64 % de carga, 0 desbordes). 1 = WFI con el temporizador privado: SIN PROBAR en la placa (con JTAG WFI es un NOP) */
#endif
#if C1_WFI
static int usa_wfi;
#endif
/* Espera sin trabajo: WFI con el temporizador privado de ESTE core a 1 ms (los registros del temporizador y del GIC de PPI estan bancados:
 * no se pisa el core 0). Solo si el distribuidor del GIC ya esta encendido (lo hace wake_setup() del companion): si no, no habria quien
 * despertara. Las IRQ siguen enmascaradas en la CPU: WFI despierta con una pendiente. Con JTAG en halting-debug WFI es un NOP: no pasa nada. */
static void espera_init(uint32_t cpu_hz)
{
#if !C1_WFI
    (void)cpu_hz;
    return;
#else
    if (!(ICDDCR & 1u)) return;
    ICCPMR = 0xFFu;
    ICCICR = 0x01u;
    ICDISER0 = 1u << 29;                   /* PPI 29: temporizador privado */
    PTIM_CTRL = 0u;
    PTIM_ISR = 1u;
    PTIM_LOAD = (cpu_hz / 2u) / 1000u;     /* 1 ms (el temporizador corre a CPU/2) */
    PTIM_CTRL = 0x07u;
    usa_wfi = 1;
#endif
}
static uint32_t cpu_hz_g;
extern "C" void c1_espera(void)
{
#if C1_WFI
    if (!usa_wfi) {                        /* el companion enciende el GIC (wake_setup) DESPUES de lanzar el nucleo 1: se vuelve a mirar de vez en cuando */
        static uint32_t n;
        if ((++n & 1023u) == 0) espera_init(cpu_hz_g);
        return;
    }
    __asm__ volatile("wfi" ::: "memory");
    PTIM_ISR = 1u;
#endif
}

int main(void)
{
    c1_com_t *c = COM;
    c->state = C1_ST_ARRANCA;
    mmu_init();
    pmu_start();
    {   /* frecuencia de CPU de SLCR (solo lectura): PS_CLK 33,333 MHz x FDIV / DIVISOR, como en el banco */
        uint32_t pll = REG(0xF8000100u), clk = REG(0xF8000120u);
        uint32_t fdiv = (pll >> 12) & 0x7Fu, div = (clk >> 8) & 0x3Fu;
        c->cpu_hz = div ? (uint32_t)(((uint64_t)100000000ull * fdiv / 3u) / div) : 666666666u;
    }
    cpu_hz_g = c->cpu_hz;
    espera_init(c->cpu_hz);
    bucle_init(c, c->cpu_hz);
#ifdef C1_SELFTEST                                       /* build_core1.sh selftest: ademas hace de PL simulado (selftest.cpp), solo para probar en la placa por JTAG */
    selftest_init();
    for (;;) { selftest_tick(); bucle_paso(); }
#else
    for (;;) bucle_paso();
#endif
}
