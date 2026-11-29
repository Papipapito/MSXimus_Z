#!/bin/bash
# tools/msx/v99modos/build.sh — V99MODOS.COM (MSX-DOS / Nextor) y V99MODOS.ROM (prueba en openMSX: pasa los modos solo,
# uno cada ~2 s). pasmo de WSL Ubuntu-24.04. Uso (desde Git Bash o WSL): build.sh
#   PRIMERO=25 SOLO=1 build.sh: la ROM solo pinta la pantalla 25 y se para (para trazarla con mk_trace.py y
#   reproducirla en fpga/zynq/tb/run_v9990_chain.sh)
cd "$(dirname "$0")"
if ! grep -qi microsoft /proc/version 2>/dev/null; then
    WSLENV=PRIMERO:SOLO MSYS_NO_PATHCONV=1 exec wsl -d Ubuntu-24.04 -- bash "$(pwd | sed -e s,^/c/,/mnt/c/, -e s,^/d/,/mnt/d/,)/build.sh" "$@"
fi
set -e
python3 gen_tabla.py
pasmo --equ ROM=0 --equ PRIMERO=0 --equ SOLO=0 v99modos.asm V99MODOS.COM
pasmo --equ ROM=1 --equ PRIMERO=${PRIMERO:-0} --equ SOLO=${SOLO:-0} v99modos.asm V99MODOS.ROM V99MODOS_ROM.sym
python3 - <<'EOF'
d = open('V99MODOS.ROM', 'rb').read()
assert len(d) <= 16384, len(d)
open('V99MODOS.ROM', 'wb').write(d + b'\xff' * (16384 - len(d)))
EOF
ls -l V99MODOS.COM V99MODOS.ROM
