"""Prueba de V99MODOS.ROM en openMSX (C-BIOS_MSX2+ con la extension gfx9000, sin limite de velocidad): en cada entrada de la
espera entre modos (simbolo `espera` de V99MODOS_ROM.sym) captura la salida del GFX9000 0,4 s despues (shots/modo_NN.png) y
anota los registros del V9990. Uso: python prueba_openmsx.py   (despues de build.sh)."""
import os
import re
import subprocess

AQUI = os.path.dirname(os.path.abspath(__file__)).replace('\\', '/')
sym = open(os.path.join(AQUI, 'V99MODOS_ROM.sym')).read()
esp = int(re.search(r'^espera\s+EQU\s+0?([0-9A-F]+)H', sym, re.M).group(1), 16)
n = int(re.search(r'NMODOS equ (\d+)', open(os.path.join(AQUI, 'v99modos_tabla.inc')).read()).group(1))
os.makedirs(AQUI + '/shots', exist_ok=True)
for f in os.listdir(AQUI + '/shots'):
    os.remove(AQUI + '/shots/' + f)
tcl = AQUI + '/prueba.tcl'
open(tcl, 'w', newline='\n').write(r'''
set throttle off
set scale_factor 4
after time 0.5 { catch { set videosource GFX9000 } }
set ::n 0
set ::log [open "%(a)s/shots/registros.txt" w]
proc foto {k} {
    set r ""
    foreach i {6 7 8 13} { append r [format "R#%%d=%%02X " $i [debug read {Sunrise GFX9000 regs} $i]] }
    puts $::log [format "modo %%02d: %%s" $k $r]
    flush $::log
    catch { screenshot -raw -doublesize [format "%(a)s/shots/modo_%%02d.png" $k] }
}
debug set_bp 0x%(esp)04X {} {
    set k $::n
    incr ::n
    after time 0.4 "foto $k"
    if {$::n >= %(n)d} { after time 1.0 { close $::log; exit } }
}
after time 200 { puts $::log "TIEMPO AGOTADO"; close $::log; exit }
''' % dict(a=AQUI, esp=esp, n=n))
cmd = ['C:/Program Files/openMSX/openmsx.exe', '-machine', 'C-BIOS_MSX2+', '-ext', 'gfx9000',
       '-carta', AQUI + '/V99MODOS.ROM', '-romtype', 'normal', '-script', tcl]
r = subprocess.run(cmd, capture_output=True, text=True, timeout=900)
print('exit', r.returncode)
print(open(AQUI + '/shots/registros.txt').read())
print(sorted(os.listdir(AQUI + '/shots')))
