#!/usr/bin/env python3
# Created with Claude Opus 5.5
# Guided by Brett Hallen, Dec 2026
"""findtext.py dump.ram TEXT: exit 0 if TEXT is in CPC RAM (pages 32-47) of a
nexemu memory dump, else print the closest REM line found and exit 1."""
import sys
ram = open(sys.argv[1], 'rb').read()
cpc = ram[32 * 8192:48 * 8192]
want = sys.argv[2].encode()
if want in cpc:
    print("found:", sys.argv[2])
    sys.exit(0)
i = cpc.find(want[:6])
print("NOT found:", sys.argv[2])
if i >= 0:
    print("nearest :", cpc[i:i + len(want) + 8].split(b'\0')[0].decode('latin-1'))
sys.exit(1)
