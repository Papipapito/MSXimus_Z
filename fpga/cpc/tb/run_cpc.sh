#!/bin/bash
# run_cpc.sh — banco del perfil CPC (tb_cpc.sv) con xsim de Vivado 2019.2: el Z80 es el T80pa del core (VHDL) mezclado con
# SystemVerilog, no vale Icarus. Se lanza desde Git Bash (no desde WSL).
#
#   run_cpc.sh [opciones]    las ROM de verdad (fpga/cpc/rom/boot.rom, ver tools/rom2hex.py): arranque hasta Ready, el barrido hacia el
#                            puente HDMI y el teclado (MODE 2, ?"HOLA", SOUND 1,200,20). Vuelca la RAM de cuadro a frame1.txt y
#                            frame2.txt y, si hay Python con PIL, a frame1.png y frame2.png. Termina en TB_OK o TB_FAIL.
#     --msmax <n>   tope de ms de maquina para llegar a Ready (por defecto 4000)
#     --xoff <n>    columna (ce16 tras la subida de HSYNC) en que empieza la ventana de 640 (por defecto 270: la imagen de 40 caracteres empieza en 271 en los modos 0 y 1 y en 270 en el 2)
#     --yoff <n>    linea (tras la subida de VSYNC) en que empieza la ventana de 240 (por defecto 50)
#     --dbg <n>     una linea de estado interno (CRTC, Gate Array) cada n ms de maquina
#     --amsdos      con la ROM del AMSDOS (sin controlador de disco: solo para ver que el arranque aguanta)
#     --boot        solo la prueba de arranque (termina tras ella)
#     --slow        deja clk86 encendido desde el principio
# El trabajo queda en /tmp/cpc_xsim (o $WORK).
set -e
S="$(cd "$(dirname "$0")" && pwd)"
R="$(cd "$S/../../.." && pwd)"
VIV="${VIVADO:-/d/Xilinx/Vivado/2019.2/bin}"
W="${WORK:-/tmp/cpc_xsim}"
PY="${PYTHON:-python}"
PLUS=""
XOFF=270
YOFF=50
AMS=0
while [ $# -gt 0 ]; do
    a="$1"; shift
    case "$a" in
        --msmax) PLUS="$PLUS -testplusarg \"TMAX=$1\""; shift ;;
        --xoff)  XOFF="$1"; shift ;;
        --yoff)  YOFF="$1"; shift ;;
        --dbg)   PLUS="$PLUS -testplusarg \"DBG=$1\""; shift ;;
        --slow)  PLUS="$PLUS -testplusarg SLOW" ;;
        --amsdos) AMS=1 ;;
        --boot)  PLUS="$PLUS -testplusarg BOOTONLY" ;;
        *) echo "opcion desconocida: $a"; exit 2 ;;
    esac
done
rm -rf "$W" && mkdir -p "$W" && cd "$W"
if [ ! -f "$S/../rom/boot.rom" ]; then echo "FALLA: falta fpga/cpc/rom/boot.rom (el de Amstrad_MiSTer/releases)"; exit 1; fi
"$PY" "$S/../tools/rom2hex.py" "$S/../rom/boot.rom" "$W" > /dev/null
printf '`define XOFF %s\n`define YOFF %s\n`define WITH_AMSDOS %s\n' "$XOFF" "$YOFF" "$AMS" > win.vh      # la ventana de captura: la lee tb_cpc.sv (el .bat de xvlog parte los argumentos por el signo =)
M="$S/../mister"
cmd.exe //c "$(cygpath -w "$VIV/xvhdl.bat")" "$(cygpath -w $M/T80/T80_Pack.vhd)" "$(cygpath -w $M/T80/T80_Reg.vhd)" "$(cygpath -w $M/T80/T80_ALU.vhd)" \
    "$(cygpath -w $M/T80/T80_MCode.vhd)" "$(cygpath -w $M/T80/T80.vhd)" "$(cygpath -w $M/T80/T80pa.vhd)" > xvhdl.log 2>&1 || { tail -20 xvhdl.log; exit 1; }
# xsim arranca los `reg` sin reset a X y el core de Quartus deja muchos asi: copias con los biestables a 0 (como en la FPGA), ver tb/sim_init.py
"$PY" "$S/sim_init.py" "$W/core" "$M/GA40010/rslatch.v" "$M/GA40010/casgen_sync.v" "$M/GA40010/syncgen_sync.v" "$M/GA40010/video.sv" "$M/GA40010/ga40010.sv" \
         "$M/UM6845R.v" "$M/i8255.v" "$M/YM2149.sv" "$M/Amstrad_MMU.v" "$M/Amstrad_motherboard.v"
WF=""
for f in rslatch.v casgen_sync.v syncgen_sync.v video.sv ga40010.sv UM6845R.v i8255.v YM2149.sv Amstrad_MMU.v Amstrad_motherboard.v; do WF="$WF $(cygpath -w "$W/core/$f")"; done
for f in "$R/fpga/cpc/cpc_machine.v" "$R/fpga/cpc/cpc_video.v" "$S/tb_cpc.sv"; do WF="$WF $(cygpath -w "$f")"; done
cmd.exe //c "$(cygpath -w "$VIV/xvlog.bat")" --relax -sv $WF > xvlog.log 2>&1 || { grep -E "ERROR" xvlog.log | head -30; exit 1; }
cmd.exe //c "$(cygpath -w "$VIV/xelab.bat")" -debug off -timescale 1ns/1ps -s tb_cpc_sim work.tb_cpc > xelab.log 2>&1 || { grep -E "ERROR" xelab.log | head -30; exit 1; }
cmd.exe //c "$(cygpath -w "$VIV/xsim.bat") tb_cpc_sim -runall $PLUS -log xsim.log" > /dev/null 2>&1 || true
grep -E "^\[|MAL|ERROR|TB_OK|TB_FAIL|^   \|" xsim.log | head -120
for n in 1 2; do
    if [ -f frame$n.txt ]; then "$PY" "$S/../tools/frame2png.py" frame$n.txt frame$n.png || true; fi
done
grep -q "TB_OK" xsim.log
