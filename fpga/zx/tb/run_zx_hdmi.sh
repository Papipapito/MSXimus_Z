#!/bin/bash
# tb/run_zx_hdmi.sh — el camino de la imagen del perfil ZX: zx_video -> msx2hdmi_v9968 (frame buffer en una DDR de mentira) -> v9991_compose
# -> pixel de salida (tb_zx_hdmi.sv). Verilator --timing en WSL Ubuntu-24.04 (se relanza solo dentro de WSL; se lanza desde Git Bash).
# Termina en TB_OK o TB_FAIL. Los argumentos van al banco como plusargs:
#   run_zx_hdmi.sh [+LAT=22] [+BLAT=8] [+M128=1] [+WIDE=1] [+TURBO=6] [+NSTRICT=4] [+NTURBO=6] [+NREC=8] [+TRACE=1] [+TMAX_MS=1500]
#   KEEP=1  deja el ejecutable en /tmp/zx_hdmi_obj para repetir casos sin recompilar (RUNONLY=1 lo reutiliza).
#   RANDINIT=<semilla>  los registros arrancan con valores aleatorios (Verilator es de 2 estados: asi se ve si algo depende del valor inicial, como las X de Icarus).
#                       Icarus (X reales) funciona con este banco pero va a ~10 s de pared por ms simulado: la tirada entera (~460 ms) son >1 h.
cd "$(dirname "$0")/.."
if ! grep -qi microsoft /proc/version 2>/dev/null; then
    WSLENV=KEEP:RUNONLY MSYS_NO_PATHCONV=1 exec wsl -d Ubuntu-24.04 -- bash "$(pwd | sed -e s,^/c/,/mnt/c/, -e s,^/d/,/mnt/d/,)/tb/run_zx_hdmi.sh" "$@"
fi
V=../video720
SRC="zx_video.v $V/msx2hdmi_v9968.sv $V/v9990_fb.v $V/v9991_compose.sv $V/v9991_wm.sv tb/tb_zx_hdmi.sv"
OBJ=/tmp/zx_hdmi_obj
VX=""; RX=""
if [ -n "$RANDINIT" ]; then OBJ=/tmp/zx_hdmi_obj_rand; VX="--x-initial unique --x-assign unique"; RX="+verilator+rand+reset+2 +verilator+seed+$RANDINIT"; fi
LOG=/tmp/zx_hdmi_$$.log
if [ -z "$RUNONLY" ]; then
    rm -rf $OBJ
    verilator --binary --timing -j 12 $VX -DSIM_NO_HDMI -Wno-fatal -Wno-lint -Wno-style --top-module tb_zx_hdmi --Mdir $OBJ -o vtb $SRC 2>&1 | grep -E '^%Error|error:|Error'
    [ -x $OBJ/vtb ] || { echo "FALLA: no se ha generado $OBJ/vtb"; exit 1; }
fi
ls -l --time-style=full-iso $OBJ/vtb
START=$(date +%s)
$OBJ/vtb $RX "$@" | tee $LOG
echo "tiempo de pared de la simulacion: $(( $(date +%s) - START )) s"
grep -q TB_OK $LOG; R=$?
rm -f $LOG
[ -z "$KEEP" ] && [ -z "$RUNONLY" ] && rm -rf $OBJ
exit $R
