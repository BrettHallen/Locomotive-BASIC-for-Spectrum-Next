#!/usr/bin/env python3
# Created with Claude Opus 5.5
# Guided by Brett Hallen, Dec 2026
"""Check that Layer 2 shows what CPC screen memory holds.

usage: l2check.py dump.ram build/locobasic.sym

dump.ram is written by nexemu (-s F:file.ram): RAM pages 0-223, the 256
NEXTREGs, then the 256 Layer 2 palette entries (9-bit, 2 bytes each). The CPC screen is converted
with the driver's own mode tables, placed with its offset and Y scroll, and
compared with Layer 2 rows L2_TOP..L2_TOP+199. Prints the differing CPC
character cells and exits 1 if there are any.
"""
import sys

PAGE = 8192
NX_PG_RAM, NX_PG_DRV, L2_TOP = 32, 52, 28

ram = open(sys.argv[1], 'rb').read()
nr = ram[224 * PAGE:224 * PAGE + 256]
syms = {}
for line in open(sys.argv[2]):
    p = line.split(':')
    if len(p) == 2 and 'EQU' in p[1]:
        syms[p[0].strip()] = int(p[1].split()[-1], 16)


def drv(name, n=1):
    a = syms[name] - 0x2000 + NX_PG_DRV * PAGE
    return ram[a] if n == 1 else ram[a] | ram[a + 1] << 8


base, offset, scroll, tabs_hi = drv('drv_base'), drv('drv_offset', 2), drv('drv_scroll'), drv('drv_tabs_hi')
blk_pg = [NX_PG_RAM + 2 * b for b in range(8)]
# CPC 16K block shown: firmware block table nx_blk_pg holds the pages for &0000-&FFFF
blk = base >> 6
src = blk_pg[3] if blk == 3 else blk_pg[1]   # screen in bank 1 (&4000) or 3 (&C000)
l2 = nr[0x12] * 2
bad = {}
for y in range(200):
    for c in range(80):
        a = (y % 8) * 0x800 + ((offset + (y // 8) * 80 + c) & 0x7ff)
        v = ram[src * PAGE + a]
        row = (L2_TOP + y + scroll) & 255
        for k in range(4):
            want = ram[NX_PG_DRV * PAGE + ((tabs_hi + k) << 8) - 0x2000 + v]
            bc = c * 4 + k
            got = ram[(l2 + bc // 32) * PAGE + (bc % 32) * 256 + row]
            if want != got:
                bad.setdefault((y // 8, c), 0)
                bad[(y // 8, c)] += 1
print(f"mode {drv('drv_mode')} base {base:02x} offset {offset:03x} scroll {scroll}: "
      f"{len(bad)} byte columns of character cells differ")
for (r, c), n in sorted(bad.items())[:40]:
    print(f"  row {r} byte {c}: {n}")
sys.exit(1 if bad else 0)
