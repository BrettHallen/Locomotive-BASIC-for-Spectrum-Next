#!/usr/bin/env python3
# Created with Claude Opus 5.5
# Guided by Brett Hallen, Dec 2026
"""Tests for tools/cpcfiles.py (run: python3 tests/tools/test_cpcfiles.py).

The disc images are made here (make_header, write_dsk), laid out as AMSDOS
formats them: directory in blocks 0-1, 1K blocks, 16K per directory entry.
"""
import io
import os
import struct
import sys
import tempfile
import unittest
from contextlib import redirect_stdout, redirect_stderr

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools'))
import cpcfiles as cf  # noqa: E402
from cpcfiles import rd  # noqa: E402


def wr(path, data):
    with open(path, 'wb') as f:
        f.write(data)


def make_header(name83, ftype, load, length, entry, user=0):
    """An AMSDOS header. name83: 11 bytes, space padded."""
    h = bytearray(128)
    h[0] = user
    h[1:12] = name83
    h[18] = ftype
    struct.pack_into('<HHBHH', h, 19, length & 0xffff, load, 0xff, length & 0xffff, entry)
    h[64:67] = (length & 0xffffff).to_bytes(3, 'little')
    struct.pack_into('<H', h, 67, cf.header_sum(h))
    return bytes(h)



def write_dsk(path, files, fmt='DATA', extended=False, tracks=40):
    """files: [(name, ext, content)]; content as it goes on the disc."""
    first, reserved = (0xc1, 0) if fmt == 'DATA' else (0x41, 2)
    spt = 9
    nblocks = ((tracks - reserved) * spt * 512) // 1024
    secs = [bytearray(b'\xe5' * 512) for _ in range((tracks - reserved) * spt)]
    dirents = []
    nextblk = 2                           # blocks 0, 1: the directory
    for name, ext, content in files:
        recs = (len(content) + 127) // 128
        content = content + (b'\x1a' * (recs * 128 - len(content)) if not cf.has_header(content)
                             else bytes(recs * 128 - len(content)))
        extent = 0
        pos = 0
        while True:
            chunk = content[pos:pos + 16384]
            al = []
            for i in range(0, len(chunk), 1024):
                if nextblk >= nblocks:
                    raise ValueError('disc full')
                blk = chunk[i:i + 1024].ljust(1024, b'\x1a' if not cf.has_header(content) else b'\0')
                secs[2 * nextblk][:] = blk[:512]
                secs[2 * nextblk + 1][:] = blk[512:]
                al.append(nextblk)
                nextblk += 1
            e = bytearray(32)
            e[1:9] = name.ljust(8).encode()
            e[9:12] = ext.ljust(3).encode()
            e[12], e[14] = extent & 31, extent >> 5
            e[15] = (len(chunk) + 127) // 128
            e[16:16 + len(al)] = bytes(al)
            dirents.append(bytes(e))
            extent += 1
            pos += 16384
            if pos >= len(content):
                break
    if len(dirents) > 64:
        raise ValueError('directory full')
    d = b''.join(dirents).ljust(2048, b'\xe5')
    for i in range(4):
        secs[i][:] = d[512 * i:512 * i + 512]

    order = [0, 5, 1, 6, 2, 7, 3, 8, 4]   # sector interleave, as AMSDOS formats
    tsize = 0x100 + spt * 512
    hdr = bytearray(0x100)
    if extended:
        hdr[:34] = b'EXTENDED CPC DSK File\r\nDisk-Info\r\n'
    else:
        hdr[:34] = b'MV - CPCEMU Disk-File\r\nDisk-Info\r\n'
        struct.pack_into('<H', hdr, 0x32, tsize)
    hdr[0x22:0x30] = b'cpcfiles.py'.ljust(14)
    hdr[0x30], hdr[0x31] = tracks, 1
    if extended:
        for i in range(tracks):
            hdr[0x34 + i] = tsize // 256
    out = bytearray(hdr)
    for t in range(tracks):
        ti = bytearray(0x100)
        ti[:12] = b'Track-Info\r\n'
        ti[0x10], ti[0x11] = t, 0
        ti[0x14], ti[0x15], ti[0x16], ti[0x17] = 2, spt, 0x4e, 0xe5
        data = bytearray()
        for i, k in enumerate(order):
            struct.pack_into('<6BH', ti, 0x18 + 8 * i, t, 0, first + k, 2, 0, 0, 512 if extended else 0)
            if t < reserved:
                data += b'\xe5' * 512
            else:
                data += secs[(t - reserved) * spt + k]
        out += ti + data
    with open(path, 'wb') as f:
        f.write(out)


def amsdos(name, ext, ftype, load, body, entry=0):
    n83 = name.ljust(8).encode() + ext.ljust(3).encode()
    return make_header(n83, ftype, load, len(body), entry) + body


BASIC = amsdos('PROG', 'BAS', 0, 0x170, bytes(range(200)))
BIGBAS = amsdos('BIG', 'BAS', 0, 0x170, bytes((i * 7) & 0xff for i in range(40000)))
BINARY = amsdos('CODE', 'BIN', 2, 0x4000, b'\xc9' * 300, 0x4000)
ASCII = b'10 PRINT "HELLO"\r\n20 GOTO 10\r\n\x1a'
DATA = b'12,34\r\nhello\r\n\x1a'
NUMS = b' 57 \r\n 46 \r\n\x1a'           # data with no type, as HauntedHouse.dsk's HOUSE
RAW = bytes(range(256)) * 2                  # a headerless binary
FILES = [('PROG', 'BAS', BASIC), ('BIG', 'BAS', BIGBAS), ('CODE', 'BIN', BINARY),
         ('HELLO', '', ASCII), ('SCORES', 'DAT', DATA), ('HOUSE', '', NUMS),
         ('RAW', 'BIN', RAW)]


def run(*argv):
    out, err = io.StringIO(), io.StringIO()
    with redirect_stdout(out), redirect_stderr(err):
        rc = cf.main(list(argv))
    return rc, out.getvalue(), err.getvalue()


class Basics(unittest.TestCase):
    def test_header(self):
        self.assertTrue(cf.has_header(BASIC))
        self.assertFalse(cf.has_header(ASCII))
        self.assertFalse(cf.has_header(bytes(128)))

    def test_content(self):
        self.assertEqual(cf.file_content(BASIC + bytes(56)), BASIC)
        self.assertEqual(cf.file_content(ASCII + b'\x1a' * 50), ASCII)

    def test_is_basic(self):
        self.assertTrue(cf.is_basic(BASIC))
        self.assertTrue(cf.is_basic(ASCII))
        self.assertFalse(cf.is_basic(BINARY))
        self.assertFalse(cf.is_basic(DATA))
        self.assertFalse(cf.is_basic(b'\x1a' * 128))
        self.assertFalse(cf.is_basic(b' 57 \r\n 46 \r\n\x1a'))     # numbers, one a line
        # ASCII padded with zeros, not &1A
        z = b'10 MEMORY &3FFF:LOAD"X":CALL &4000\r\n'
        self.assertEqual(cf.file_content(z + bytes(90)), z)
        self.assertTrue(cf.is_basic(z + bytes(90)))

    def test_kind(self):
        self.assertEqual(cf.kind(BASIC), 'basic')
        self.assertEqual(cf.kind(ASCII), 'basic')
        self.assertEqual(cf.kind(DATA), 'text')
        self.assertEqual(cf.kind(NUMS), 'text')
        self.assertIsNone(cf.kind(BINARY))
        self.assertIsNone(cf.kind(RAW))
        self.assertIsNone(cf.kind(b'\x1a' * 128))


class Dsk(unittest.TestCase):
    def roundtrip(self, fmt, extended):
        with tempfile.TemporaryDirectory() as d:
            img = os.path.join(d, 'T.DSK')
            write_dsk(img, FILES, fmt, extended)
            self.assertEqual(cf.Disc(rd(img)).format, fmt)
            rc, out, _ = run('list', img)
            self.assertEqual(rc, 0)
            self.assertIn('7 file(s): 3 BASIC program(s) (*), 2 text file(s) (+)', out)
            self.assertIn('* ', out.split('PROG.BAS')[0].splitlines()[-1])
            self.assertIn('+ ', out.split('SCORES.DAT')[0].splitlines()[-1])
            o = os.path.join(d, 'out')
            rc, out, _ = run('extract', img, '-o', o)
            self.assertEqual(rc, 0)
            self.assertEqual(sorted(os.listdir(o)),
                             ['BIG.BAS', 'HELLO.BAS', 'HOUSE', 'PROG.BAS', 'SCORES.DAT'])
            self.assertEqual(rd(os.path.join(o, 'PROG.BAS')), BASIC)
            self.assertEqual(rd(os.path.join(o, 'BIG.BAS')), BIGBAS)
            self.assertEqual(rd(os.path.join(o, 'HELLO.BAS')), ASCII)
            self.assertIn('CODE.BIN: skipped', out)
            self.assertIn('RAW.BIN: skipped', out)
            self.assertEqual(rd(os.path.join(o, 'SCORES.DAT')), DATA)
            self.assertEqual(rd(os.path.join(o, 'HOUSE')), NUMS)
            # by name, with or without the type
            o2 = os.path.join(d, 'out2')
            rc, out, _ = run('extract', img, 'prog', 'hello', '-o', o2)
            self.assertEqual(rc, 0)
            self.assertEqual(sorted(os.listdir(o2)), ['HELLO.BAS', 'PROG.BAS'])
            rc, out, err = run('extract', img, 'nothere', '-o', o2)
            self.assertEqual(rc, 1)
            self.assertIn('NOTHERE', err)

    def test_data(self):
        self.roundtrip('DATA', False)

    def test_system(self):
        self.roundtrip('SYSTEM', False)

    def test_extended(self):
        self.roundtrip('DATA', True)

    def test_deleted_and_users(self):
        with tempfile.TemporaryDirectory() as d:
            img = os.path.join(d, 'U.DSK')
            write_dsk(img, [('A', 'BAS', BASIC), ('B', 'BAS', BASIC)])
            data = bytearray(rd(img))
            p = 0x200                # track 0's data: the first sector stored is &C1
            data[p] = 0xe5           # A: deleted
            data[p + 32] = 3         # B: user 3
            wr(img, data)
            files = cf.Disc(bytes(data)).files()
            self.assertEqual([(u, n) for u, n, e, r in files], [(3, 'B')])
            rc, out, _ = run('extract', img, '--user', '0', '-o', os.path.join(d, 'o'))
            self.assertEqual(os.listdir(os.path.join(d, 'o')), [])
            rc, out, _ = run('extract', img, '--user', '3', '-o', os.path.join(d, 'o'))
            self.assertEqual(os.listdir(os.path.join(d, 'o')), ['B.BAS'])

    def test_not_dsk(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, 'X.DSK')
            wr(p, b'hello' * 100)
            rc, out, err = run('list', p)
            self.assertEqual(rc, 1)
            self.assertIn('not a .DSK', err)


if __name__ == '__main__':
    unittest.main()
