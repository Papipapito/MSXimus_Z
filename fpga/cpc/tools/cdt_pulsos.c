/* cdt_pulsos.c — convierte un .CDT (o .TZX) en la lista de pulsos que el companion pondria en el anillo de la cinta, con el codigo REAL de tape.c
 * (TAPE_HOST redirige registros y anillo a arrays): una entrada por linea, 8 digitos hex {nivel[31], duracion[30:0] en ciclos de 54 MHz}. Es lo que
 * lee el banco del CPC (tb_cpc_media.sv) para reproducir la cinta contra la maquina.
 *   cdt_pulsos cinta.cdt pulsos.hex
 * Compilacion: ver tb/run_cpc_media.sh (gcc en WSL). Con -v el log del companion. */
#define TAPE_HOST 1
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
typedef uint8_t u8; typedef uint16_t u16; typedef uint32_t u32; typedef uint64_t u64; typedef int32_t s32;
u32 host_ctl, host_tel, host_tel2, host_ring[16384]; u8 host_buf[1024 * 1024], host_vram[4096], host_ram3[16384];
u32 host_ms;
static int verbose;
void log_str(const char *s) { if (verbose) fputs(s, stderr); }
void log_hex(u32 v) { if (verbose) fprintf(stderr, "%08X", v); }
void log_dec(u32 v) { if (verbose) fprintf(stderr, "%u", v); }
void kbd_synth_set(const u32 b[4]) { (void)b; }
int tape_fat_locate(u32 part, u32 dir, u32 file, u32 *size, char *ext3) { (void)part; (void)dir; (void)file; (void)size; (void)ext3; return 0; }
int tape_file_read(u32 first, u32 size, u32 pos, u8 *dst, u32 n) { (void)first; (void)size; (void)pos; (void)dst; (void)n; return 0; }
#include "../../zynq/arm/companion/tape.c"

int main(int argc, char **argv)
{
    FILE *f, *o;
    size_t n;
    u16 seen;
    u64 total = 0, cuenta = 0;
    int it, r;
    if (argc > 3 && !strcmp(argv[3], "-v")) verbose = 1;
    if (argc < 3) { fprintf(stderr, "uso: cdt_pulsos cinta.cdt pulsos.hex [-v]\n"); return 2; }
    f = fopen(argv[1], "rb");
    if (!f) { perror(argv[1]); return 1; }
    n = fread(host_buf, 1, sizeof host_buf, f);
    fclose(f);
    r = tape_zx_carga((u32)n, 0);
    if (r != 2) { fprintf(stderr, "no es un TZX/CDT valido (%d)\n", r); return 1; }
    o = fopen(argv[2], "w");
    if (!o) { perror(argv[2]); return 1; }
    tape_zx_play();
    seen = 0;
    for (it = 0; it < 4000000 && tape_zx_estado() == ZXC_SONANDO; it++) {
        host_ms++; host_tel = ((u32)wr << 16);               /* el PL "consume" todo al instante */
        tape_poll();
        for (u16 w = seen; w != wr; w++) { u32 e = host_ring[w & RING_MASK]; fprintf(o, "%08x\n", e); total += e & 0x7FFFFFFFU; cuenta++; }
        seen = wr;
    }
    fclose(o);
    fprintf(stderr, "%llu entradas, %.3f s de cinta, estado final %d\n", (unsigned long long)cuenta, (double)total / 54.0e6, tape_zx_estado());
    return 0;
}
