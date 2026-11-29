#!/usr/bin/env python3
"""mk_selftest_script.py - guion MIDI para la autoprueba del nucleo 1 en la placa (selftest.cpp, guion externo en la DDR 0x03600000).

  mk_selftest_script.py tema.mid salida.bin [--max-seconds 60]      un SMF (se descartan los SysEx y los meta-eventos)
  mk_selftest_script.py --peor32 salida.bin [--seconds 20]          peor caso sintetico: 32+ voces con instrumentos de varias regiones, bend continuo y bateria

Formato: word0 'XSCR', word1 numero de eventos, y por evento dos palabras little-endian: frame (32 kHz desde el play) y n<<24 | b2<<16 | b1<<8 | b0."""
import struct
import sys


def smf(path, max_s):
    d = open(path, 'rb').read()
    ntr, div = struct.unpack('>HH', d[10:14])
    p = 8 + struct.unpack('>I', d[4:8])[0]
    tempos, raws = [], []
    for _ in range(ntr):
        ln = struct.unpack('>I', d[p + 4:p + 8])[0]
        q, e, tick, run = p + 8, p + 8 + ln, 0, 0
        while q < e:
            dt = 0
            while True:
                c = d[q]; q += 1; dt = dt << 7 | (c & 0x7F)
                if not c & 0x80:
                    break
            tick += dt
            s = d[q]
            if s == 0xFF:
                ty = d[q + 1]; q += 2
                l = 0
                while True:
                    c = d[q]; q += 1; l = l << 7 | (c & 0x7F)
                    if not c & 0x80:
                        break
                if ty == 0x51 and l == 3:
                    tempos.append((tick, d[q] << 16 | d[q + 1] << 8 | d[q + 2]))
                q += l
            elif s in (0xF0, 0xF7):
                q += 1
                l = 0
                while True:
                    c = d[q]; q += 1; l = l << 7 | (c & 0x7F)
                    if not c & 0x80:
                        break
                q += l; run = 0
            else:
                if s & 0x80:
                    run = s; q += 1
                n = 1 if (run & 0xF0) in (0xC0, 0xD0) else 2
                raws.append((tick, bytes([run]) + d[q:q + n])); q += n
        p = e
    raws.sort(key=lambda r: r[0]); tempos.sort()
    out = []
    for tick, b in raws:
        us, last, uspq = 0, 0, 500000
        for tk, u in tempos:
            if tk > tick:
                break
            us += (tk - last) * uspq // div; last = tk; uspq = u
        us += (tick - last) * uspq // div
        if us > max_s * 1000000:
            break
        out.append((us * 32 // 1000, b))
    return out


def peor32(seconds):
    ev = []
    progs = [0, 48, 49, 24, 25, 56, 81, 33, 26, 52, 4, 16]       # piano, cuerdas, guitarras, metales, pad, bajo...
    for ch, p in enumerate(progs):
        if ch == 9:
            continue
        ev.append((0, bytes([0xC0 | ch, p])))
    ev.append((0, bytes([0xC9, 0])))
    frame = 0
    n_acordes = seconds * 2
    for k in range(n_acordes):
        frame = k * 16000
        for ch in range(12):
            if ch == 9:
                continue
            for j in range(3):                                   # 11 canales x 3 notas = 33 notas (y el doble de voces donde el instrumento tiene dos capas)
                n = 40 + ch * 3 + j * 4 + (k % 4)
                ev.append((frame + ch * 40 + j * 8, bytes([0x90 | ch, n & 127, 100])))
                ev.append((frame + 15000, bytes([0x80 | ch, n & 127, 0])))
        for b in range(8):                                       # bateria
            ev.append((frame + b * 2000, bytes([0x99, [36, 38, 42, 46, 49, 45, 51, 39][b], 100])))
        for t in range(0, 15000, 320):                           # bend continuo (10 ms): voces con tono dinamico
            for ch in (0, 1, 3):
                v = 8192 + (t // 320 % 16 - 8) * 400
                ev.append((frame + t, bytes([0xE0 | ch, v & 127, v >> 7])))
    ev.sort(key=lambda e: e[0])
    return ev


def main():
    a = sys.argv[1:]
    if a[0] == '--peor32':
        secs = int(a[a.index('--seconds') + 1]) if '--seconds' in a else 20
        ev, out = peor32(secs), a[1]
    else:
        ms = int(a[a.index('--max-seconds') + 1]) if '--max-seconds' in a else 60
        ev, out = smf(a[0], ms), a[1]
    with open(out, 'wb') as f:
        f.write(struct.pack('<II', 0x52435358, len(ev)))
        for fr, b in ev:
            w = len(b) << 24 | (b[2] << 16 if len(b) > 2 else 0) | b[1] << 8 | b[0]
            f.write(struct.pack('<II', fr, w))
    print('%s: %d eventos, %.1f s' % (out, len(ev), ev[-1][0] / 32000.0))


if __name__ == '__main__':
    main()
