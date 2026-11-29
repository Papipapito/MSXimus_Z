#!/bin/bash
# run_fdc.sh ? banco del disco del perfil CPC sin CPU (tb_fdc.sv): u765 + cpc_fdd_axi + una DDR de mentira, con xsim de Vivado 2019.2. Desde Git Bash.
#   run_fdc.sh [--fast]     --fast: el u765 en modo "Fast" (sin esperas de giro); sin el, tiempos de disquetera de verdad (mucho mas lento)
# Hace dos discos de prueba con tools/mk_dsk.py. Termina en TB_OK o TB_FAIL. El trabajo queda en /tmp/cpc_fdc (o $WORK).
set -e
S="$(cd "$(dirname "$0")" && pwd)"
R="$(cd "$S/../../.." && pwd)"
VIV="${VIVADO:-/d/Xilinx/Vivado/2019.2/bin}"
W="${WORK:-/tmp/cpc_fdc}"
PY="${PYTHON:-python}"
PLUS=""
while [ $# -gt 0 ]; do
    a="$1"; shift
    case "$a" in
        --fast) PLUS="$PLUS -testplusarg FAST" ;;
        *) echo "opcion desconocida: $a"; exit 2 ;;
    esac
done
rm -rf "$W" && mkdir -p "$W" && cd "$W"
"$PY" "$S/../tools/mk_dsk.py" prueba.dsk --bas A.BAS "MSXIMUS DSK OK" --bas B.BAS "UNIDAD B OK" > /dev/null
"$PY" "$S/../tools/mk_dsk.py" prueba2.dsk --bas B.BAS "UNIDAD B OK" > /dev/null
"$PY" "$S/sim_init.py" "$W/core" "$S/../mister/u765/u765.sv"
WF="$(cygpath -w "$W/core/u765.sv")"
for f in "$R/fpga/cpc/cpc_fdd_axi.v" "$S/axi_ddr_model.sv" "$S/tb_fdc.sv"; do WF="$WF $(cygpath -w "$f")"; done
cmd.exe //c "$(cygpath -w "$VIV/xvlog.bat")" --relax -sv $WF > xvlog.log 2>&1 || { grep -E "ERROR" xvlog.log | head -30; exit 1; }
cmd.exe //c "$(cygpath -w "$VIV/xelab.bat")" -debug off -timescale 1ns/1ps -s tb_fdc_sim work.tb_fdc > xelab.log 2>&1 || { grep -E "ERROR" xelab.log | head -30; exit 1; }
cmd.exe //c "$(cygpath -w "$VIV/xsim.bat") tb_fdc_sim -runall $PLUS -log xsim.log" > /dev/null 2>&1 || true
grep -E "^\[|MAL|ERROR|TB_OK|TB_FAIL" xsim.log | head -80
grep -q "TB_OK" xsim.log
