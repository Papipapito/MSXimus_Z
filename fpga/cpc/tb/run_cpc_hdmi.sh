#!/bin/bash
# tb/run_cpc_hdmi.sh — el camino de la imagen del perfil CPC: cpc_video -> msx2hdmi_v9968 (frame buffer en una DDR de mentira) -> v9991_compose
# -> pixel de salida (tb_cpc_hdmi.sv). Verilator --timing en WSL Ubuntu-24.04 (se relanza solo dentro de WSL; se lanza desde Git Bash).
# Termina en TB_OK o TB_FAIL. Los argumentos van al banco como plusargs:
#   run_cpc_hdmi.sh [+LAT=22] [+BLAT=8] [+WIDE=1] [+NFR=6] [+TMAX_MS=800]
#   KEEP=1  deja el ejecutable en /tmp/cpc_hdmi_obj para repetir casos sin recompilar (RUNONLY=1 lo reutiliza).
cd "$(dirname "$0")/.."
if ! grep -qi microsoft /proc/version 2>/dev/null; then
    WSLENV=KEEP:RUNONLY MSYS_NO_PATHCONV=1 exec wsl -d Ubuntu-24.04 -- bash "$(pwd | sed -e s,^/c/,/mnt/c/, -e s,^/d/,/mnt/d/,)/tb/run_cpc_hdmi.sh" "$@"
fi
V=../video720
SRC="cpc_video.v $V/msx2hdmi_v9968.sv $V/v9990_fb.v $V/v9991_compose.sv $V/v9991_wm.sv tb/tb_cpc_hdmi.sv"
OBJ=/tmp/cpc_hdmi_obj
LOG=/tmp/cpc_hdmi_$$.log
if [ -z "$RUNONLY" ]; then
    rm -rf $OBJ
    verilator --binary --timing -j 12 -DSIM_NO_HDMI -Wno-fatal -Wno-lint -Wno-style --top-module tb_cpc_hdmi --Mdir $OBJ -o vtb $SRC 2>&1 | grep -E '^%Error|error:|Error'
    [ -x $OBJ/vtb ] || { echo "FALLA: no se ha generado $OBJ/vtb"; exit 1; }
fi
ls -l --time-style=full-iso $OBJ/vtb
START=$(date +%s)
$OBJ/vtb "$@" | tee $LOG
echo "tiempo de pared de la simulacion: $(( $(date +%s) - START )) s"
grep -q TB_OK $LOG; R=$?
rm -f $LOG
[ -z "$KEEP" ] && [ -z "$RUNONLY" ] && rm -rf $OBJ
exit $R