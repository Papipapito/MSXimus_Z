#!/bin/bash
# run_cpc_media.sh — banco de la cinta (.CDT) y el disco (.DSK) del perfil CPC (tb_cpc_media.sv) con xsim de Vivado 2019.2 (el Z80 es el T80pa del
# core, VHDL: no vale Icarus). Se lanza desde Git Bash (no desde WSL); gcc va en WSL (Ubuntu-24.04).
#
#   run_cpc_media.sh --cdt f.cdt [opciones]     cinta: convierte el CDT en pulsos con el tape.c REAL del companion (tools/cdt_pulsos.c), arranca la
#                                               maquina con las ROM de verdad, teclea RUN" y reproduce la cinta hasta que el programa se ejecuta
#   run_cpc_media.sh --dsk a.dsk [--dsk2 b.dsk]  disco: la ROM del AMSDOS, el u765 y cpc_fdd_axi con una DDR de mentira; monta a.dsk en A: (y b.dsk en B:) como lo haria el ARM, y teclea
#                                               CAT, RUN"A, SAVE"N, CAT y RUN"B:B (ver tb_cpc_media.sv; los discos de tools/mk_dsk.py con A.BAS, B.BAS en el primero y B.BAS en el segundo)
#     --text <t>    el texto que tiene que escribir el programa (por defecto MSXIMUS CPC OK)
#     --tload <n>   tope de ms de maquina para la carga (por defecto 12000)
#     --msmax <n>   tope de ms de maquina para llegar a Ready (por defecto 4000)
#     --fastmotor   SOLO PARA ACELERAR LA SIMULACION: en una copia de la ROM del OS (os6128.hex, no la del repositorio) la espera de arranque del motor del casete
#                   (LD BC,00C8h en 2BD7h: 200 x 11,7 ms = 2,3 s tras encender el motor) pasa a 8 x 11,7 ms. Con la ROM de verdad la cinta tiene que traer un piloto
#                   de mas de 2,3 s (los .CDT de verdad lo traen: 4096 pulsos a 1000 baudios = 2,7 s) y esa tirada es la que dura una hora
# El trabajo queda en /tmp/cpc_media (o $WORK). Una tirada entera son unos 40 minutos de pared (0,7 s por ms de maquina).
set -e
S="$(cd "$(dirname "$0")" && pwd)"
R="$(cd "$S/../../.." && pwd)"
VIV="${VIVADO:-/d/Xilinx/Vivado/2019.2/bin}"
W="${WORK:-/tmp/cpc_media}"
PY="${PYTHON:-python}"
PLUS=""
CDT=""
AMS=0
FASTM=0
FDC=0
DSK=""
DSK2=""
while [ $# -gt 0 ]; do
    a="$1"; shift
    case "$a" in
        --cdt)   CDT="$1"; shift; PLUS="$PLUS -testplusarg CDT" ;;
        --fastmotor) FASTM=1 ;;
        --dsk)   DSK="$1"; shift; AMS=1; FDC=1; PLUS="$PLUS -testplusarg DSK" ;;
        --dsk2)  DSK2="$1"; shift ;;
        --bonly) PLUS="$PLUS -testplusarg BONLY" ;;
        --text)  PLUS="$PLUS -testplusarg \"TEXT=$1\""; shift ;;
        --tload) PLUS="$PLUS -testplusarg \"TLOAD=$1\""; shift ;;
        --msmax) PLUS="$PLUS -testplusarg \"TMAX=$1\""; shift ;;
        *) echo "opcion desconocida: $a"; exit 2 ;;
    esac
done
rm -rf "$W" && mkdir -p "$W" && cd "$W"
if [ ! -f "$S/../rom/boot.rom" ]; then echo "FALLA: falta fpga/cpc/rom/boot.rom (el de Amstrad_MiSTer/releases)"; exit 1; fi
"$PY" "$S/../tools/rom2hex.py" "$S/../rom/boot.rom" "$W" > /dev/null
if [ $FASTM = 1 ]; then "$PY" - "$W/os6128.hex" <<'PYEOF'
import sys
p = sys.argv[1]
l = open(p).read().split("\n")
assert l[0x2BD8].strip().lower() == "c8", l[0x2BD8]
l[0x2BD8] = "08"
open(p, "w").write("\n".join(l))
PYEOF
echo "(ROM del OS de la simulacion con la espera del motor acortada)"; fi
printf '`define XOFF 270\n`define YOFF 50\n`define WITH_AMSDOS %s\n`define WITH_FDC %s\n' "$AMS" "$FDC" > win.vh
[ $FDC = 1 ] && echo '`define WITH_FDC_ON 1' >> win.vh
[ -n "$DSK" ] && cp "$DSK" disco.dsk
[ -n "$DSK2" ] && cp "$DSK2" disco2.dsk
wsl_path() { echo "$1" | sed 's|^/\([a-zA-Z]\)/|/mnt/\1/|'; }
if [ -n "$CDT" ]; then
    C="$(wsl_path "$R")/fpga/zynq/arm/companion"
    wsl.exe -d Ubuntu-24.04 -- bash -c "gcc -O1 -Wall -Wno-unused-function -Wno-misleading-indentation -I$C/tests/ota_host/stub -I$C -o /tmp/cdt_pulsos $(wsl_path "$R")/fpga/cpc/tools/cdt_pulsos.c $C/inflate.c && /tmp/cdt_pulsos $(wsl_path "$(cd "$(dirname "$CDT")" && pwd)/$(basename "$CDT")") $(wsl_path "$W")/pulsos.hex"
fi
M="$S/../mister"
cmd.exe //c "$(cygpath -w "$VIV/xvhdl.bat")" "$(cygpath -w $M/T80/T80_Pack.vhd)" "$(cygpath -w $M/T80/T80_Reg.vhd)" "$(cygpath -w $M/T80/T80_ALU.vhd)" \
    "$(cygpath -w $M/T80/T80_MCode.vhd)" "$(cygpath -w $M/T80/T80.vhd)" "$(cygpath -w $M/T80/T80pa.vhd)" > xvhdl.log 2>&1 || { tail -20 xvhdl.log; exit 1; }
"$PY" "$S/sim_init.py" "$W/core" "$M/GA40010/rslatch.v" "$M/GA40010/casgen_sync.v" "$M/GA40010/syncgen_sync.v" "$M/GA40010/video.sv" "$M/GA40010/ga40010.sv" \
         "$M/UM6845R.v" "$M/i8255.v" "$M/YM2149.sv" "$M/Amstrad_MMU.v" "$M/Amstrad_motherboard.v"
WF=""
for f in rslatch.v casgen_sync.v syncgen_sync.v video.sv ga40010.sv UM6845R.v i8255.v YM2149.sv Amstrad_MMU.v Amstrad_motherboard.v; do WF="$WF $(cygpath -w "$W/core/$f")"; done
if [ $FDC = 1 ]; then "$PY" "$S/sim_init.py" "$W/core" "$M/u765/u765.sv" >/dev/null; WF="$WF $(cygpath -w "$W/core/u765.sv")"; for f in "$R/fpga/cpc/cpc_fdd_axi.v" "$S/axi_ddr_model.sv"; do WF="$WF $(cygpath -w "$f")"; done; fi
for f in "$R/fpga/cpc/cpc_machine.v" "$S/tb_cpc_media.sv"; do WF="$WF $(cygpath -w "$f")"; done
cmd.exe //c "$(cygpath -w "$VIV/xvlog.bat")" --relax -sv $WF > xvlog.log 2>&1 || { grep -E "ERROR" xvlog.log | head -30; exit 1; }
cmd.exe //c "$(cygpath -w "$VIV/xelab.bat")" -debug off -timescale 1ns/1ps -s tb_media_sim work.tb_cpc_media > xelab.log 2>&1 || { grep -E "ERROR" xelab.log | head -30; exit 1; }
cmd.exe //c "$(cygpath -w "$VIV/xsim.bat") tb_media_sim -runall $PLUS -log xsim.log" > /dev/null 2>&1 || true
grep -E "^\[|MAL|ERROR|TB_OK|TB_FAIL|^   \|" xsim.log | head -150
grep -q "TB_OK" xsim.log
