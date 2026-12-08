#!/usr/bin/env python3
# Created with Claude Opus 5.5
# Guided by Brett Hallen, Dec 2026
"""Annotate nexemu -I trace lines with the nearest symbol from build/locobasic.sym."""
import sys, re, bisect
syms = {}
for line in open(sys.argv[1] if len(sys.argv) > 1 else 'build/locobasic.sym'):
    m = re.match(r'(\S+): EQU 0x([0-9A-F]+)', line)
    if m and not m.group(1).startswith(('K_', 'NR_', 'PORT_', 'NX_', 'DRV_')):
        a = int(m.group(2), 16)
        if a < 0x10000: syms.setdefault(a, m.group(1))
addrs = sorted(syms)
for line in sys.stdin:
    m = re.match(r'([0-9a-f]{4})\[(\d+)\]', line)
    if m:
        pc = int(m.group(1), 16)
        i = bisect.bisect_right(addrs, pc) - 1
        name = '%s+%x' % (syms[addrs[i]], pc - addrs[i]) if i >= 0 else '?'
        line = line.rstrip('\n') + '   ' + name + '\n'
    sys.stdout.write(line)
