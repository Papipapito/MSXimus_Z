#!/bin/bash
# run_zx.sh — banco del perfil ZX (tb_zx.sv) con xsim de Vivado 2019.2: el Z80 es el G80a de verdad (VHDL), no vale Icarus.
# Se lanza desde Git Bash (no desde WSL).
#
#   run_zx.sh                      ROM de prueba: RAM, pantalla, interrupcion, teclado y el barrido hacia el puente HDMI
#   run_zx.sh --real [opciones]    las ROM de verdad (fpga/zx/rom/48.rom, 128-0.rom, 128-1.rom); vuelca la pantalla a
#                                  $WORK/frame.txt y, si hay Python con PIL, a frame.png
#     --ms <n>      milisegundos de MAQUINA a simular tras el arranque (o tras la cinta)
#     --turbo <k>   1..7 (por defecto 7): la velocidad que se fuerza en el arranque y el tecleo, para que la simulacion dure menos
#     --tload <k>   el turbo de carga que se le da a la maquina (por defecto 6); lo aplica ella sola mientras lee la cinta
#     --128         la maquina es un 128K
#     --tap <f.tap> teclea LOAD "" (o Intro en el 128K) y reproduce la cinta
#     --boot <n>    ms de maquina que se esperan antes de teclear (por defecto 2500)
#     --pilot <n>   pulsos de piloto de cada bloque (por defecto los de verdad: 8063 / 3223)
# Termina en TB_OK o TB_FAIL. El trabajo queda en /tmp/zx_xsim (o $WORK). Con --tap, $WORK/progreso.txt se va
# escribiendo mientras corre (una linea por paso y un «latido» cada 50 ms de simulacion): sirve para ver si avanza.
set -e
S="$(cd "$(dirname "$0")" && pwd)"
R="$(cd "$S/../../.." && pwd)"
VIV="${VIVADO:-/d/Xilinx/Vivado/2019.2/bin}"
W="${WORK:-/tmp/zx_xsim}"
PY="${PYTHON:-python}"
PLUS=""
REAL=0
TAP=""
while [ $# -gt 0 ]; do
    a="$1"; shift
    case "$a" in
        --real)  REAL=1; PLUS="$PLUS -testplusarg REAL" ;;
        --ms)    PLUS="$PLUS -testplusarg \"MS=$1\""; shift ;;
        --turbo) PLUS="$PLUS -testplusarg \"TURBO=$1\""; shift ;;
        --boot)  PLUS="$PLUS -testplusarg \"BOOT=$1\""; shift ;;
        --tload) PLUS="$PLUS -testplusarg \"TLOAD=$1\""; shift ;;
        --pilot) PLUS="$PLUS -testplusarg \"PILOT=$1\""; shift ;;
        --128)   PLUS="$PLUS -testplusarg M128" ;;
        --tap)   TAP="$1"; shift ;;
        *) echo "opcion desconocida: $a"; exit 2 ;;
    esac
done
rm -rf "$W" && mkdir -p "$W" && cd "$W"
if [ $REAL = 1 ]; then
    for p in 48:zx48 128-0:zx128_0 128-1:zx128_1; do
        "$PY" "$S/../tools/rom2hex.py" "$S/../rom/${p%%:*}.rom" "${p##*:}.hex"
    done
else
    "$PY" "$S/tb_rom.py" zx48.hex && cp zx48.hex zx128_0.hex && cp zx48.hex zx128_1.hex
fi
if [ -n "$TAP" ]; then
    n=$("$PY" "$S/../tools/rom2hex.py" "$TAP" tape.hex --len)
    PLUS="$PLUS -testplusarg \"TAPLEN=$n\""
fi
G="$R/fpga/G80A"
cmd.exe //c "$(cygpath -w "$VIV/xvhdl.bat")" "$(cygpath -w $G/t80_pack.vhd)" "$(cygpath -w $G/t80_reg.vhd)" "$(cygpath -w $G/t80_alu.vhd)" \
    "$(cygpath -w $G/t80_mcode.vhd)" "$(cygpath -w $G/t80.vhd)" "$(cygpath -w $G/g80a.vhd)" \
    "$(cygpath -w $R/fpga/PSG_YM2149/YM2149.vhdl)" > xvhdl.log 2>&1 || { tail -20 xvhdl.log; exit 1; }
WF=""
for f in "$R/fpga/zx/zx_spectrum.v" "$R/fpga/zx/zx_video.v" "$S/tb_zx.sv"; do WF="$WF $(cygpath -w "$f")"; done
cmd.exe //c "$(cygpath -w "$VIV/xvlog.bat")" -sv $WF > xvlog.log 2>&1 || { grep -E "ERROR" xvlog.log | head -20; exit 1; }
cmd.exe //c "$(cygpath -w "$VIV/xelab.bat")" -debug off -timescale 1ns/1ps -s tb_zx_sim work.tb_zx > xelab.log 2>&1 || { grep -E "ERROR" xelab.log | head -20; exit 1; }
cmd.exe //c "$(cygpath -w "$VIV/xsim.bat") tb_zx_sim -runall $PLUS -log xsim.log" > /dev/null 2>&1 || true
{ [ -f progreso.txt ] && grep -v latido progreso.txt; } || true      # con --tap: por donde ha ido la carga (los latidos no)
grep -E "^\[|MAL|ERROR|TB_OK|TB_FAIL" xsim.log | head -60
if [ $REAL = 1 ] && [ -f frame.txt ]; then
    "$PY" "$S/../tools/frame2png.py" frame.txt frame.png || true
fi
grep -q "TB_OK" xsim.log
