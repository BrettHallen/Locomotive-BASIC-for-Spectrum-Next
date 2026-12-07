#!/usr/bin/env python3
"""Make the SD card folder tests/basic/disc.bas runs on (nexemu -H folder).

usage: sdfixtures.py folder     (emptied first)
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


d = sys.argv[1]
shutil.rmtree(d, ignore_errors=True)
os.makedirs(os.path.join(d, 'SUB'))
data = bytes([1, 2, 3, 4])
with open(os.path.join(d, 'FIX.BIN'), 'wb') as f:       # padded to records, as on a disc
    f.write(amsdos_header('FIX', 'BIN', 2, 0x9100, len(data)) + data + bytes(124))
line = b'7000 z=85:RETURN\r\n'
with open(os.path.join(d, 'DSKFILE.BAS'), 'wb') as f:
    f.write(line + b'\x1a' * (128 - len(line)))
