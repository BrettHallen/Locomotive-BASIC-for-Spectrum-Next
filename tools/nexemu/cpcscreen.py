#!/usr/bin/env python3
# Created with Claude Opus 5.5
# Guided by Brett Hallen, Dec 2026
"""Render CPC screen memory from a nexemu dump as a PNG, the way a CPC would
show it (for comparing with the Layer 2 screenshot).

usage: cpcscreen.py dump.ram build/locobasic.sym out.png
"""
import sys
from PIL import Image

PAGE = 8192
NX_PG_RAM, NX_PG_DRV = 32, 52
ram = open(sys.argv[1], 'rb').read()
syms = {}
for line in open(sys.argv[2]):
    p = line.split(':')
    if len(p) == 2 and 'EQU' in p[1]:
        syms[p[0].strip()] = int(p[1].split()[-1], 16)


def drv(name, n=1):
    a = syms[name] - 0x2000 + NX_PG_DRV * PAGE
    return ram[a] if n == 1 else ram[a] | ram[a + 1] << 8


base, offset, mode = drv('drv_base'), drv('drv_offset', 2), drv('drv_mode')
src = (NX_PG_RAM + 2 * (3 if base == 0xc0 else 1)) * PAGE
pal = 224 * PAGE + 256
img = Image.new('RGB', (640, 200))
px = img.load()


def rgb(pen):
    c = ram[pal + 2 * pen] | ram[pal + 2 * pen + 1] << 8
    return tuple(((c >> s) & 7) * 255 // 7 for s in (6, 3, 0))


for y in range(200):
    for c in range(80):
        v = ram[src + (y % 8) * 0x800 + ((offset + (y // 8) * 80 + c) & 0x7ff)]
        if mode == 0:
            pens = [(v >> 7 & 1) | (v >> 3 & 1) << 1 | (v >> 5 & 1) << 2 | (v >> 1 & 1) << 3,
                    (v >> 6 & 1) | (v >> 2 & 1) << 1 | (v >> 4 & 1) << 2 | (v & 1) << 3]
        elif mode == 1:
            pens = [(v >> (7 - k) & 1) | (v >> (3 - k) & 1) << 1 for k in range(4)]
        else:
            pens = [v >> (7 - k) & 1 for k in range(8)]
        w = 8 // len(pens)
        for k, p in enumerate(pens):
            for i in range(w):
                px[c * 8 + k * w + i, y] = rgb(p)
img.resize((640, 400), Image.NEAREST).save(sys.argv[3])
