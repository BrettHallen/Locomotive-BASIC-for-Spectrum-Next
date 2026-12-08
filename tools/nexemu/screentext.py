#!/usr/bin/env python3
# Created with Claude Opus 5.5
# Guided by Brett Hallen, Dec 2026
"""Read the text on the CPC screen of a nexemu memory dump, by matching each
character cell against the firmware font (pen 0 = paper, any other = ink).

usage: screentext.py dump.ram build/locobasic.sym     prints the screen lines
"""
import sys

PAGE = 8192
NX_PG_RAM, NX_PG_FW, NX_PG_DRV = 32, 48, 52


def screen_lines(ram, syms):
    def drv(name, n=1):
        a = syms[name] - 0x2000 + NX_PG_DRV * PAGE
        return ram[a] if n == 1 else ram[a] | ram[a + 1] << 8

    base, offset, mode = drv('drv_base'), drv('drv_offset', 2), drv('drv_mode')
    src = (NX_PG_RAM + 2 * (3 if base == 0xc0 else 1)) * PAGE
    font = ram[NX_PG_FW * PAGE + 0x3800:NX_PG_FW * PAGE + 0x4000]
    glyphs = {bytes(font[i * 8:i * 8 + 8]): chr(i) for i in range(32, 127)}
    glyphs[bytes(font[164 * 8:164 * 8 + 8])] = "\u00a9"   # CPC 164: the copyright sign
    bpc = {0: 4, 1: 2, 2: 1}[mode]           # bytes per character
    cols = 80 // bpc
    out = []
    for row in range(25):
        line = ''
        for col in range(cols):
            cell = []
            for y in range(8):
                bits = 0
                for k in range(bpc):
                    v = ram[src + y * 0x800 + ((offset + row * 80 + col * bpc + k) & 0x7ff)]
                    if mode == 0:
                        pens = [(v >> 7 & 1) | (v >> 3 & 1) << 1 | (v >> 5 & 1) << 2 | (v >> 1 & 1) << 3,
                                (v >> 6 & 1) | (v >> 2 & 1) << 1 | (v >> 4 & 1) << 2 | (v & 1) << 3]
                    elif mode == 1:
                        pens = [(v >> (7 - j) & 1) | (v >> (3 - j) & 1) << 1 for j in range(4)]
                    else:
                        pens = [v >> (7 - j) & 1 for j in range(8)]
                    for p in pens:
                        bits = bits << 1 | (1 if p else 0)
                cell.append(bits)
            line += glyphs.get(bytes(cell), ' ' if not any(cell) else '?')
        out.append(line.rstrip())
    return out


def load_syms(path):
    syms = {}
    for line in open(path):
        p = line.split(':')
        if len(p) == 2 and 'EQU' in p[1]:
            syms[p[0].strip()] = int(p[1].split()[-1], 16)
    return syms


if __name__ == '__main__':
    ram = open(sys.argv[1], 'rb').read()
    for l in screen_lines(ram, load_syms(sys.argv[2])):
        print(l)
