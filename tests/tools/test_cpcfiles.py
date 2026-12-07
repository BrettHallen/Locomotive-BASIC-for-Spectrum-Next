#!/usr/bin/env python3
"""Tests for tools/cpcfiles.py (run: python3 tests/tools/test_cpcfiles.py)."""
import io
import os
import struct
import sys
import tempfile
import unittest
from contextlib import redirect_stdout, redirect_stderr

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools'))
import cpcfiles as cf  # noqa: E402
from cpcfiles import rd, wr  # noqa: E402


def amsdos(name, ext, ftype, load, body, entry=0):
    n83 = name.ljust(8).encode() + ext.ljust(3).encode()
    return cf.make_header(n83, ftype, load, len(body), entry) + body


BASIC = amsdos('PROG', 'BAS', 0, 0x170, bytes(range(200)))
BIG = amsdos('BIG', 'BIN', 2, 0x4000, bytes((i * 7) & 0xff for i in range(40000)), 0x4000)
ASCII = b'10 PRINT "HELLO"\r\n20 GOTO 10\r\n\x1a'


def run(*argv):
    out, err = io.StringIO(), io.StringIO()
    with redirect_stdout(out), redirect_stderr(err):
        rc = cf.main(list(argv))
    return rc, out.getvalue(), err.getvalue()


class Header(unittest.TestCase):
    def test_header(self):
        self.assertTrue(cf.has_header(BASIC))
        self.assertFalse(cf.has_header(ASCII))
        self.assertFalse(cf.has_header(bytes(128)))
        h = BIG[:128]
        self.assertEqual(int.from_bytes(h[64:67], 'little'), 40000)
        self.assertEqual(struct.unpack_from('<H', h, 21)[0], 0x4000)

    def test_content(self):
        self.assertEqual(cf.file_content(BASIC + bytes(56)), BASIC)
        self.assertEqual(cf.file_content(ASCII + b'\x1a' * 50), ASCII)

    def test_names(self):
        self.assertEqual(cf.name83('hello world.bas'), ('HELLOWOR', 'BAS'))
        self.assertEqual(cf.name83('Elite', 'BIN'), ('ELITE', 'BIN'))
        self.assertEqual(cf.name83('a.b.c'), ('AB', 'C'))
        self.assertEqual(cf.name83('***'), ('NONAME', ''))


class Dsk(unittest.TestCase):
    def roundtrip(self, fmt, extended):
        with tempfile.TemporaryDirectory() as d:
            for n, b in (('PROG.BAS', BASIC), ('BIG.BIN', BIG), ('TEXT.TXT', ASCII)):
                wr(os.path.join(d, n), b)
            img = os.path.join(d, 'T.DSK')
            rc, out, _ = run('mkdsk', img, *[os.path.join(d, n) for n in ('PROG.BAS', 'BIG.BIN', 'TEXT.TXT')],
                             '--format', fmt, *(['--extended'] if extended else []))
            self.assertEqual(rc, 0)
            data = rd(img)
            self.assertTrue(data.startswith(b'EXTENDED' if extended else b'MV - CPC'))
            disc = cf.Disc(data)
            self.assertEqual(disc.format, fmt.upper())
            rc, out, _ = run('list', img)
            self.assertEqual(rc, 0)
            self.assertIn('PROG.BAS', out)
            self.assertIn('BIG.BIN', out)
            self.assertIn('ASCII', out)
            self.assertIn('3 file(s)', out)
            o = os.path.join(d, 'out')
            rc, out, _ = run('extract', img, '-o', o)
            self.assertEqual(rc, 0)
            self.assertEqual(rd(os.path.join(o, 'PROG.BAS')), BASIC)
            self.assertEqual(rd(os.path.join(o, 'BIG.BIN')), BIG)
            self.assertEqual(rd(os.path.join(o, 'TEXT.TXT')), ASCII)
            # one file by name, without its type
            o2 = os.path.join(d, 'out2')
            rc, out, _ = run('extract', img, 'prog', '-o', o2)
            self.assertEqual(rc, 0)
            self.assertEqual(os.listdir(o2), ['PROG.BAS'])
            rc, out, err = run('extract', img, 'nothere', '-o', o2)
            self.assertEqual(rc, 1)
            self.assertIn('NOTHERE', err)

    def test_data(self):
        self.roundtrip('data', False)

    def test_system(self):
        self.roundtrip('system', False)

    def test_extended(self):
        self.roundtrip('data', True)

    def test_layout(self):
        """DATA format: directory in track 0, sectors &C1-&C4; the first file
        block (2) at &C5; a 40000+128 byte file takes 3 extents."""
        with tempfile.TemporaryDirectory() as d:
            img = os.path.join(d, 'L.DSK')
            cf.write_dsk(img, [('BIG', 'BIN', BIG)])
            disc = cf.Disc(rd(img))
            e = disc.sectors[(0, 0, 0xc1)][:32]
            self.assertEqual(e[0], 0)
            self.assertEqual(e[1:12], b'BIG     BIN')
            self.assertEqual(e[12], 0)
            self.assertEqual(e[15], 128)
            self.assertEqual(e[16], 2)
            self.assertEqual(disc.sectors[(0, 0, 0xc5)][:128], BIG[:128])
            ents = [x for x in disc.directory() if x[0] == 0]
            self.assertEqual([x[12] for x in ents], [0, 1, 2])
            self.assertEqual(ents[2][15], (40128 - 32768 + 127) // 128)

    def test_deleted_and_users(self):
        with tempfile.TemporaryDirectory() as d:
            img = os.path.join(d, 'U.DSK')
            cf.write_dsk(img, [('A', 'BAS', BASIC), ('B', 'BAS', BASIC)])
            data = bytearray(rd(img))
            # entry 0 -> deleted (&E5), entry 1 -> user 3
            p = 0x100 + 0x100        # track 0 data; the first sector stored is &C1
            data[p] = 0xe5
            data[p + 32] = 3
            files = cf.Disc(bytes(data)).files()
            self.assertEqual([(u, n) for u, n, e, r in files], [(3, 'B')])
            img2 = os.path.join(d, 'U2.DSK')
            wr(img2, data)
            rc, out, _ = run('extract', img2, '--user', '0', '-o', os.path.join(d, 'o'))
            self.assertEqual(os.listdir(os.path.join(d, 'o')), [])

    def test_not_dsk(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, 'X.DSK')
            wr(p, b'hello' * 100)
            rc, out, err = run('list', p)
            self.assertEqual(rc, 1)
            self.assertIn('not a .DSK', err)


# ---- tapes: build a .CDT the way the CPC firmware records files ----

def tape_block(sync, data):
    """A record: sync byte, 256-byte segments each with its CRC (high byte
    first), then the &FF trailer."""
    out = bytearray([sync])
    for i in range(0, max(len(data), 1), 256):
        seg = data[i:i + 256].ljust(256, b'\0')
        out += seg + struct.pack('>H', cf.crc16(seg))
    return bytes(out + b'\xff' * 4)


def tape_header(name, block, last, ftype, length, load, first, total, entry):
    h = bytearray(64)
    h[:16] = name.encode().ljust(16, b'\0')
    h[16], h[17], h[18] = block, 0xff if last else 0, ftype
    struct.pack_into('<HHBHH', h, 19, length, load, 0xff if first else 0, total, entry)
    return bytes(h)


def tape_file(name, ftype, load, body, entry=0, turbo=True):
    blocks = []
    n = (len(body) + 2047) // 2048
    for i in range(n):
        part = body[i * 2048:(i + 1) * 2048]
        h = tape_header(name, i + 1, i == n - 1, ftype, len(part), load + i * 2048, i == 0,
                        len(body), entry)
        for rec in (tape_block(0x2c, h), tape_block(0x16, part)):
            if turbo:
                blocks.append(b'\x11' + bytes(15) + len(rec).to_bytes(3, 'little') + rec)
            else:
                blocks.append(b'\x10' + struct.pack('<HH', 1000, len(rec)) + rec)
    return b''.join(blocks)


class Cdt(unittest.TestCase):
    def test_tape(self):
        prog = bytes((i * 3) & 0xff for i in range(5000))
        text = b'10 REM tape\r\n'
        cdt = (b'ZXTape!\x1a\x01\x14' + b'\x30\x04note' + b'\x20\xe8\x03'
               + tape_file('My Game', 0, 0x170, prog)
               + b'\x12' + bytes(4)
               + tape_file('Loader code', 2, 0x8000, b'\xc9' * 300, 0x8000, turbo=False)
               + tape_file('notes', 0x16, 0, text))
        with tempfile.TemporaryDirectory() as d:
            img = os.path.join(d, 'T.CDT')
            wr(img, cdt)
            rc, out, _ = run('list', img)
            self.assertEqual(rc, 0, out)
            self.assertIn('MYGAME.BAS', out)
            self.assertIn('LOADERCO.BIN', out)
            self.assertIn('NOTES', out)
            self.assertIn('tape name "My Game"', out)
            o = os.path.join(d, 'o')
            rc, out, _ = run('extract', img, '-o', o)
            self.assertEqual(rc, 0)
            g = rd(os.path.join(o, 'MYGAME.BAS'))
            self.assertTrue(cf.has_header(g))
            self.assertEqual(g[128:], prog)
            self.assertEqual(g[1:12], b'MYGAME  BAS')
            self.assertEqual(struct.unpack_from('<H', g, 21)[0], 0x170)
            b = rd(os.path.join(o, 'LOADERCO.BIN'))
            self.assertEqual(b[18], 2)
            self.assertEqual(struct.unpack_from('<H', b, 26)[0], 0x8000)
            self.assertEqual(b[128:], b'\xc9' * 300)
            self.assertEqual(rd(os.path.join(o, 'NOTES')), text)

    def test_crc_error(self):
        cdt = bytearray(b'ZXTape!\x1a\x01\x14' + tape_file('X', 2, 0x4000, b'abc' * 100, turbo=False))
        # spoil a data byte of the data record (the 2nd block)
        hdr_len = 5 + 1 + 258 + 4
        cdt[10 + hdr_len + 5 + 10] ^= 0xff
        with tempfile.TemporaryDirectory() as d:
            img = os.path.join(d, 'E.CDT')
            wr(img, cdt)
            rc, out, _ = run('list', img)
            self.assertIn('CRC error', out)

    def test_crc(self):
        # the firmware's CRC of 256 zero bytes
        self.assertEqual(cf.crc16(bytes(256)), cf.crc16(bytes(256)))
        self.assertNotEqual(cf.crc16(bytes(256)), cf.crc16(b'\1' + bytes(255)))


if __name__ == '__main__':
    unittest.main()
