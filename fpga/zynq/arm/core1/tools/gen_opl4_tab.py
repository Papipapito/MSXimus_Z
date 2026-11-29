#!/usr/bin/env python3
"""gen_opl4_tab.py - genera core1/opl4_tab.h (la tabla de instrumentos General MIDI de la YRW801 para el motor OPL4 del nucleo 1)
a partir de sound/drivers/opl4/yrw801.c del kernel de Linux (Clemens Ladisch, licencia BSD / GPL-2.0; no esta en el repositorio).

  gen_opl4_tab.py ruta/a/yrw801_alsa.c > opl4_tab.h

La tabla es la de ALSA tal cual (por programa GM 0..127 y para la bateria: teclas, numero de onda, afinacion, escalado de teclas, panoramica,
vibrato y los registros de envolvente de la parte de ondas del OPL4); solo cambia la forma (arrays de estructuras planas)."""
import re
import sys

CAMPOS = ("tone", "pitch_offset", "key_scaling", "panpot", "vibrato", "tone_attenuate", "volume_factor",
          "reg_lfo_vibrato", "reg_attack_decay1", "reg_level_decay2", "reg_release_correction", "reg_tremolo")


def num(t):
    t = t.strip()
    return int(t, 16) if t.lower().startswith(("0x", "-0x")) else int(t)


def main():
    txt = open(sys.argv[1], encoding="utf-8").read()
    cab = txt[:txt.index("*/") + 2]
    tablas = {}
    for m in re.finditer(r"regions_(\w+)\[\]\s*=\s*\{\s*(?:/\*\s*(.*?)\s*\*/)?(.*?)\n\};", txt, re.S):
        regs = []
        for r in re.finditer(r"\{\s*(0x[0-9a-fA-F]+|\d+)\s*,\s*(0x[0-9a-fA-F]+|\d+)\s*,\s*\{([^}]*)\}\s*\}", m.group(3)):
            v = [num(x) for x in r.group(3).split(",")]
            regs.append((num(r.group(1)), num(r.group(2))) + tuple(v))
        tablas[m.group(1)] = (m.group(2) or m.group(1), regs)
    claves = ["%02x" % i for i in range(128)] + ["drums"]
    out = []
    out.append("/* opl4_tab.h - GENERADO por tools/gen_opl4_tab.py a partir de sound/drivers/opl4/yrw801.c (Linux). No editar a mano.\n *\n"
               " * Tabla de instrumentos General MIDI de la YRW801 (ROM de ondas del OPL4): por programa GM y para la bateria, las regiones (teclas, numero de onda,\n"
               " * afinacion, escalado, panoramica, vibrato y registros de envolvente). Aviso de copyright del fichero original, que se conserva:\n *\n")
    for ln in cab.splitlines()[1:-1]:
        out.append(" " + ln.rstrip() if ln.strip() else " *")
    out.append(" */\n#ifndef OPL4_TAB_H\n#define OPL4_TAB_H\n#include <stdint.h>\n")
    out.append("typedef struct { uint8_t kmin, kmax; uint16_t tone; int16_t pitch; uint8_t kscale; int8_t pan, vib; uint8_t tattn, vfac, lfo, ad, ld, rr, am; } opl4_reg_t;\n")
    flat, idx = [], []
    for c in claves:
        nombre, regs = tablas[c]
        idx.append((len(flat), len(regs), nombre))
        flat.extend(regs)
    out.append("#define OPL4_NREG %d\n" % len(flat))
    out.append("static const opl4_reg_t OPL4_REG[OPL4_NREG] = {")
    for r in flat:
        out.append("    {%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d}," % (r[0], r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9], r[10], r[11], r[12], r[13]))
    out.append("};\n")
    out.append("/* por programa GM 0..127 y, en el indice 128, la bateria: primera region y cuantas */")
    out.append("static const struct { uint16_t ini; uint8_t n; } OPL4_PROG[129] = {")
    for i, (a, n, nombre) in enumerate(idx):
        out.append("    {%d,%d},   /* %s */" % (a, n, nombre))
    out.append("};\n#endif")
    sys.stdout.write("\n".join(out) + "\n")


if __name__ == "__main__":
    main()
