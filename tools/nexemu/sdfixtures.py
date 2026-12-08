#!/usr/bin/env python3
# Created with Claude Opus 5.5
# Guided by Brett Hallen, Dec 2026
"""Make the SD card folders the disc tests run on (nexemu -H folder).

usage: sdfixtures.py folder          (emptied first)
  tests/basic/disc.bas: the files go in folder/LOCOBAS, the DOS's default
  folder, and folder/ROOT.TXT shows whether it went there
usage: sdfixtures.py --home folder
  tests/basic/home.bas: no /LOCOBAS; the .NEX's folder is /APPS/LOCO
  (nexemu -c /APPS/LOCO/), with HOME.TXT in it
"""
import os
import shutil
import sys


def amsdos_header(name, ext, ftype, load, length, entry=0):
    h = bytearray(128)
    h[1:9] = name.ljust(8).encode()
    h[9:12] = ext.ljust(3).encode()
    h[18] = ftype
    h[19:21] = length.to_bytes(2, 'little')
    h[21:23] = load.to_bytes(2, 'little')
    h[23] = 0xff
    h[24:26] = length.to_bytes(2, 'little')
    h[26:28] = entry.to_bytes(2, 'little')
    h[64:67] = length.to_bytes(3, 'little')
    h[67:69] = (sum(h[:67]) & 0xffff).to_bytes(2, 'little')
    return bytes(h)


if sys.argv[1] == '--home':
    d = sys.argv[2]
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(os.path.join(d, 'APPS', 'LOCO'))
    with open(os.path.join(d, 'APPS', 'LOCO', 'HOME.TXT'), 'wb') as f:
        f.write(b'home\r\n\x1a')
    sys.exit(0)

root = sys.argv[1]
shutil.rmtree(root, ignore_errors=True)
d = os.path.join(root, 'LOCOBAS')
os.makedirs(os.path.join(d, 'SUB'))
with open(os.path.join(root, 'ROOT.TXT'), 'wb') as f:
    f.write(b'root\r\n\x1a')
data = bytes([1, 2, 3, 4])
with open(os.path.join(d, 'FIX.BIN'), 'wb') as f:       # padded to records, as on a disc
    f.write(amsdos_header('FIX', 'BIN', 2, 0x9100, len(data)) + data + bytes(124))
line = b'7000 z=85:RETURN\r\n'
with open(os.path.join(d, 'DSKFILE.BAS'), 'wb') as f:
    f.write(line + b'\x1a' * (128 - len(line)))
