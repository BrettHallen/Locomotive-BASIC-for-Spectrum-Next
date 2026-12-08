#!/usr/bin/env python3
# Created with Claude Opus 5.5
# Guided by Brett Hallen, Dec 2026
"""Take the BASIC programs (and text files) out of CPC .DSK disc images.

A PC/Mac tool: Locomotive BASIC on the Next loads CPC files from the SD
card as AMSDOS writes them (docs/sd-card.md), so the BASIC programs on a
disc image, and the text files they read, only need copying out of it.

usage:
  cpcfiles.py list IMAGE.DSK              list the files: * = a BASIC
                                          program, + = a text file
  cpcfiles.py extract IMAGE.DSK [-o DIR] [--user N] [NAME ...]
                                          write those (all, or the NAMEs
                                          given) to DIR (default .)

Images: standard ("MV - CPC") and extended ("EXTENDED CPC DSK") .DSK files
in DATA format (sectors &C1-&C9) or SYSTEM format (&41-&49, two reserved
tracks); side 0. Copy-protected discs are not read.

Extracted: tokenised BASIC programs (AMSDOS header, type BASIC), written
with the header and up to the length in it, and ASCII files with no header
(BASIC listings saved with ,A, and the text data files programs read with
OPENIN), written up to and including the first &1A. An ASCII BASIC listing
with no type gets .BAS; other names are kept. Binaries and screens are
listed but not extracted: this project runs BASIC programs, not CPC
software in general.
"""
import argparse
import os
import re
import struct
import sys


def rd(path):
    with open(path, 'rb') as f:
        return f.read()


# ---------------------------------------------------------------- AMSDOS ---


def header_sum(h):
    return sum(h[:67]) & 0xffff


def has_header(data):
    """True if data starts with a valid AMSDOS header."""
    if len(data) < 128:
        return False
    h = data[:128]
    return struct.unpack_from('<H', h, 67)[0] == header_sum(h) and any(h[:67])


def file_content(raw):
    """A file as read from a disc (whole records) -> its real content."""
    if has_header(raw):
        length = int.from_bytes(raw[64:67], 'little')
        return raw[:128 + length]
    end = raw.find(b'\x1a')
    if end >= 0:
        return raw[:end + 1]
    return raw.rstrip(b'\0')            # some tools pad with zeros instead


def type_name(raw):
    if not has_header(raw):
        return 'ASCII'
    return {0: 'BASIC', 1: 'BASIC (protected)', 2: 'binary', 3: 'binary (protected)'}.get(
        raw[18] & 0x0f, 'type &%02X' % raw[18])

# ------------------------------------------------------------- DSK images ---


class Disc:
    """A .DSK image: sectors by (track, side, sector ID)."""

    def __init__(self, data):
        self.sectors = {}
        extended = data.startswith(b'EXTENDED CPC DSK File')
        if not extended and not data.startswith(b'MV - CPC'):
            raise ValueError('not a .DSK image')
        ntracks, nsides = data[0x30], data[0x31]
        if extended:
            sizes = [data[0x34 + i] * 256 for i in range(ntracks * nsides)]
        else:
            sizes = [struct.unpack_from('<H', data, 0x32)[0]] * (ntracks * nsides)
        self.tracks = ntracks
        pos = 0x100
        for size in sizes:
            if size == 0:
                continue
            t = data[pos:pos + size]
            if not t.startswith(b'Track-Info'):
                raise ValueError('bad track at offset %d' % pos)
            track, side, nsec = t[0x10], t[0x11], t[0x15]
            dpos = pos + 0x100
            for i in range(nsec):
                c, h, r, n, st1, st2, dlen = struct.unpack_from('<6BH', t, 0x18 + 8 * i)
                if extended:
                    length = dlen or 128 << min(n, 6)
                else:
                    length = 128 << min(t[0x14], 6)
                self.sectors[(track, side, r)] = data[dpos:dpos + length]
                dpos += length
            pos += size
        ids = {r for (t, s, r) in self.sectors if t == 0 and s == 0}
        first = min(ids) if ids else 0
        if first & 0xc0 == 0xc0:
            self.format, self.first, self.reserved, self.spt = 'DATA', 0xc1, 0, 9
        elif first & 0xc0 == 0x40:
            self.format, self.first, self.reserved, self.spt = 'SYSTEM', 0x41, 2, 9
        elif first in (0, 1):
            self.format, self.first, self.reserved, self.spt = 'IBM', 0x01, 1, 8
        else:
            raise ValueError('not an AMSDOS disc (first sector ID &%02X)' % first)
        self.dir_entries = 64
        self.blocks = ((self.tracks - self.reserved) * self.spt * 512) // 1024

    def sector(self, n):
        """Logical sector n (512 bytes) after the reserved tracks."""
        track = self.reserved + n // self.spt
        s = self.sectors.get((track, 0, self.first + n % self.spt))
        if s is None:
            raise ValueError('sector missing: track %d sector &%02X' % (track, self.first + n % self.spt))
        return s[:512].ljust(512, b'\xe5')

    def block(self, b):
        return self.sector(2 * b) + self.sector(2 * b + 1)

    def directory(self):
        d = self.block(0) + self.block(1)
        return [d[i:i + 32] for i in range(0, 32 * self.dir_entries, 32)]

    def files(self):
        """[(user, name, ext, raw bytes)] in directory order."""
        found = {}
        order = []
        for e in self.directory():
            user = e[0]
            if user > 15:
                continue                  # &E5: unused or deleted
            name = bytes(c & 0x7f for c in e[1:9]).decode('ascii', 'replace').rstrip()
            ext = bytes(c & 0x7f for c in e[9:12]).decode('ascii', 'replace').rstrip()
            extent = e[12] + 32 * e[14]
            key = (user, name, ext)
            if key not in found:
                found[key] = []
                order.append(key)
            found[key].append((extent, e[15], e[16:32]))
        out = []
        for key in order:
            data = bytearray()
            for extent, rc, al in sorted(found[key]):
                part = bytearray()
                for b in al:
                    if b:
                        part += self.block(b)
                data += part[:rc * 128]
            out.append(key + (bytes(data),))
        return out

# ------------------------------------------------------------------- CLI ---


def is_basic(raw):
    """A BASIC program: tokenised (header type 0 or 1), or ASCII text whose
    first lines are each a line number, a space and a statement."""
    if has_header(raw):
        return raw[18] & 0x0e == 0
    text = raw.split(b'\x1a')[0].split(b'\0')[0]
    if any(c not in (9, 10, 13) and not 32 <= c < 127 for c in text):
        return False
    lines = [l for l in text.replace(b'\r', b'\n').split(b'\n') if l.strip()][:5]
    return bool(lines) and all(re.match(rb' *[0-9]{1,5} +[A-Za-z\'"|?]', l) for l in lines)


def is_text(raw):
    """ASCII: no header, and nothing but text up to the end (&1A or zeros)."""
    if has_header(raw):
        return False
    text = raw.split(b'\x1a')[0].split(b'\0')[0]
    return bool(text.strip()) and all(c in (9, 10, 12, 13) or 32 <= c < 127 for c in text)


def kind(raw):
    """'basic', 'text' (both extracted) or None (skipped)."""
    return 'basic' if is_basic(raw) else 'text' if is_text(raw) else None


def describe(raw):
    k = kind(raw)
    return 'ASCII BASIC' if k == 'basic' and not has_header(raw) else \
        'ASCII text' if k == 'text' else type_name(raw)


def image_files(path):
    """[(user, NAME, EXT, content, kind)] from a .DSK."""
    out = []
    for u, n, e, raw in Disc(rd(path)).files():
        body = file_content(raw)
        out.append((u, n, e, body, kind(body)))
    return out


def full(name, ext):
    return name + ('.' + ext if ext else '')


def cmd_list(a):
    d = Disc(rd(a.image))
    print('%s: %s format, %d tracks' % (a.image, d.format, d.tracks))
    files = image_files(a.image)
    for user, name, ext, body, k in files:
        print('%s %2d  %-12s %6d bytes  %s' % ({'basic': '*', 'text': '+'}.get(k, ' '), user,
                                              full(name, ext), len(body), describe(body)))
    print('%d file(s): %d BASIC program(s) (*), %d text file(s) (+)' % (
        len(files), sum(f[4] == 'basic' for f in files), sum(f[4] == 'text' for f in files)))


def cmd_extract(a):
    os.makedirs(a.out, exist_ok=True)
    want = {w.upper() for w in a.names}
    done, found = set(), set()
    for user, name, ext, body, k in image_files(a.image):
        fn = full(name, ext)
        if a.user is not None and user != a.user:
            continue
        if want and fn not in want and name not in want:
            continue
        found.update((fn, name))
        if not k:
            print('%s: skipped (%s)' % (fn, type_name(body)))
            continue
        out = fn if ext or k != 'basic' else name + '.BAS'
        if out in done:
            print('%s: skipped, a file of that name (user %d) is already written' % (fn, user),
                  file=sys.stderr)
            continue
        done.add(out)
        with open(os.path.join(a.out, out), 'wb') as f:
            f.write(body)
        print('%s  %d bytes  %s' % (out, len(body), describe(body)))
    missing = want - found
    if missing:
        print('not found: %s' % ' '.join(sorted(missing)), file=sys.stderr)
        return 1
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    sub = ap.add_subparsers(dest='cmd', required=True)
    p = sub.add_parser('list', help='list the files in a .DSK image')
    p.add_argument('image')
    p = sub.add_parser('extract', help='write the BASIC programs and text files in a .DSK image')
    p.add_argument('image')
    p.add_argument('names', nargs='*')
    p.add_argument('-o', '--out', default='.')
    p.add_argument('--user', type=int)
    a = ap.parse_args(argv)
    try:
        return {'list': cmd_list, 'extract': cmd_extract}[a.cmd](a) or 0
    except (ValueError, OSError) as e:
        print('%s: %s' % (a.cmd, e), file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
