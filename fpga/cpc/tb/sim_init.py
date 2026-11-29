"""Copia ficheros Verilog/SystemVerilog del core para la simulacion con los biestables inicializados a 0.

    sim_init.py salida_dir fichero1 fichero2 ...

xsim arranca los `reg` sin valor inicial a X; una FPGA los arranca a 0 (Vivado y Quartus). El core de Amstrad_MiSTer se escribio
para Quartus y deja sin reset muchos biestables (la secuencia S del Gate Array, los registros del CRTC, los contadores del
AY...), asi que en xsim se quedan en X para siempre. Este script no toca el RTL del repositorio: deja en `salida_dir` copias
en las que cada `reg` declarado sin valor lleva `= '0` (y los arrays `= '{default:0}`), que es lo que ve la placa.
"""
import os
import re
import sys

out = sys.argv[1]
os.makedirs(out, exist_ok=True)

DECL = re.compile(r'^(\s*)reg\b(\s*\[[^\]]+\])?\s*([^;=]+?)\s*;(.*)$')
LOGICARR = re.compile(r'^(\s*)logic\b(\s*\[[^\]]+\])?\s*([A-Za-z_]\w*\s*\[[^\]]+\])\s*;(.*)$')      # logic [15:0] mem[1024]; (arrays sin valor inicial: la FPGA los arranca a 0)
PORT = re.compile(r'^(\s*output\s+reg\s*(?:\[[^\]]+\])?\s*)([A-Za-z_]\w*)(\s*,?)(.*)$')
n_tot = 0
for f in sys.argv[2:]:
    src = open(f, 'rb').read().decode('latin-1').replace('\r\n', '\n').split('\n')
    res = []
    skip = 0                                     # dentro de un `ifdef VERILATOR (no se compila)
    asig = set(re.findall(r'\bassign\s+(\w+)', '\n'.join(src)))   # output reg que se conducen con assign: no se inicializan
    for l in src:
        t = l.strip()
        if t.startswith('`ifdef VERILATOR'):
            skip += 1
        elif t.startswith('`endif') and skip:
            skip -= 1
        elif skip == 0:
            m = DECL.match(l)
            if m:
                ind, rng, nombres, resto = m.groups()
                lst = []
                for nm in [x.strip() for x in nombres.split(',')]:
                    lst.append(nm + (" = '{default:0}" if '[' in nm else " = '0"))
                # los reg declarados dentro de un always (los que van sangrados) llevan static: con un valor inicial y sin el, xsim los toma
                # por automaticos (se reinician en cada ciclo)
                l = '%s%sreg%s %s;%s' % (ind, 'static ' if ind else '', rng or '', ', '.join(lst), resto)
                n_tot += 1
            else:
                m = LOGICARR.match(l)
                if m:
                    ind, rng, nm, resto = m.groups()
                    l = '%slogic%s %s = \'{default:0};%s' % (ind, rng or '', nm, resto)
                    n_tot += 1
                m = PORT.match(l)
                if m and m.group(2) not in asig:
                    pre, nm, sep, resto = m.groups()
                    l = "%s%s = '0%s%s" % (pre, nm, sep, resto)
                    n_tot += 1
        res.append(l)
    open(os.path.join(out, os.path.basename(f)), 'wb').write('\n'.join(res).encode('latin-1'))
print('sim_init: %d declaraciones inicializadas en %d ficheros' % (n_tot, len(sys.argv) - 2))
