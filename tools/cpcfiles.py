#!/usr/bin/env python3
"""CPC disc and tape images <-> files for the Next's SD card.

Locomotive BASIC on the Next reads CPC files straight from the SD card, as
AMSDOS writes them: BASIC and binary files with a 128-byte AMSDOS header,
ASCII files without one (see docs/sd-card.md). This tool takes them out of
disc and tape images, and makes a disc image from files.

usage:
  cpcfiles.py list IMAGE                     list the files in a .DSK or .CDT
  cpcfiles.py extract IMAGE [-o DIR] [--user N] [NAME ...]
                                             write the files (all, or the
                                             NAMEs given) to DIR (default .)
  cpcfiles.py mkdsk OUT.DSK FILE ... [--format data|system] [--extended]
                                             make a disc image of the files

Images:
  .DSK  standard ("MV - CPC") and extended ("EXTENDED CPC DSK") images, in
        DATA format (sectors &C1-&C9, no reserved tracks), SYSTEM format
        (&41-&49, two reserved tracks) or IBM format (&01-&08, one); one or
        two sides (side 0 is read). Deleted files and copy-protected,
        non-AMSDOS discs are not read.
  .CDT  (also .TZX) tapes saved by the CPC firmware: standard (ID &10),
        turbo (ID &11) and pure data (ID &14) blocks holding CPC tape
        records. Files saved by custom loaders are skipped.

What is written:
  - files with a valid AMSDOS header (BASIC, binary): the header and the
    data, up to the length in the header;
  - ASCII files: the text, up to and including the first &1A (the CP/M
    end-of-file mark in the last record);
  - files from tape get an AMSDOS header made from their tape header
    (ASCII ones: none); 16-character tape names become 8.3 names.
"""
import argparse
import os
import struct
import sys


def rd(path):
    with open(path, 'rb') as f:
        return f.read()


def wr(path, data):
    with open(path, 'wb') as f:
        f.write(data)

# ---------------------------------------------------------------- AMSDOS ---


def header_sum(h):
    return sum(h[:67]) & 0xffff


def has_header(data):
    """True if data starts with a valid AMSDOS header."""
    if len(data) < 128:
        return False
    h = data[:128]
    return struct.unpack_from('<H', h, 67)[0] == header_sum(h) and any(h[:67])


def make_header(name83, ftype, load, length, entry, user=0):
    """An AMSDOS header. name83: 11 bytes, space padded."""
    h = bytearray(128)
    h[0] = user
    h[1:12] = name83
    h[18] = ftype
    struct.pack_into('<HHBHH', h, 19, length & 0xffff, load, 0xff, length & 0xffff, entry)
    h[64:67] = (length & 0xffffff).to_bytes(3, 'little')
    struct.pack_into('<H', h, 67, header_sum(h))
    return bytes(h)


def file_content(raw):
    """A file as read from a disc (whole records) -> its real content."""
    if has_header(raw):
        length = int.from_bytes(raw[64:67], 'little')
        return raw[:128 + length]
    end = raw.find(b'\x1a')
    return raw if end < 0 else raw[:end + 1]


BAD_CHARS = set(b'<>.,;:=?*[]|"/\\ ')


def name83(name, default_ext=''):
    """Any name -> (NAME, EXT): upper case, at most 8 and 3 characters."""
    name = name.upper()
    if '.' in name:
        base, ext = name.rsplit('.', 1)
    else:
        base, ext = name, default_ext
    clean = lambda s, n: bytes(c for c in s.encode('ascii', 'replace')
                               if 32 < c < 127 and c not in BAD_CHARS)[:n].decode()
    return clean(base, 8) or 'NONAME', clean(ext, 3)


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
        content = content + (b'\x1a' * (recs * 128 - len(content)) if not has_header(content)
                             else bytes(recs * 128 - len(content)))
        extent = 0
        pos = 0
        while True:
            chunk = content[pos:pos + 16384]
            al = []
            for i in range(0, len(chunk), 1024):
                if nextblk >= nblocks:
                    raise ValueError('disc full')
                blk = chunk[i:i + 1024].ljust(1024, b'\x1a' if not has_header(content) else b'\0')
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

# ------------------------------------------------------------ CDT images ---


def crc16(data):
    """The CPC tape CRC: CCITT, start &FFFF, inverted."""
    crc = 0xffff
    for b in data:
        crc ^= b << 8
        for _ in range(8):
            crc = (crc << 1) ^ 0x1021 if crc & 0x8000 else crc << 1
            crc &= 0xffff
    return crc ^ 0xffff


def tzx_blocks(data):
    """The data blocks of a TZX/CDT file: [bytes] (the bytes as recorded)."""
    if not data.startswith(b'ZXTape!\x1a'):
        raise ValueError('not a .CDT/.TZX image')
    pos = 10
    out = []
    lens = {0x12: 4, 0x13: None, 0x15: None, 0x18: None, 0x19: None, 0x20: 2, 0x21: None,
            0x22: 0, 0x23: 2, 0x24: 2, 0x25: 0, 0x26: None, 0x27: 0, 0x28: None,
            0x2a: 4, 0x2b: 5, 0x30: None, 0x31: None, 0x32: None, 0x33: None, 0x35: None,
            0x5a: 9}
    while pos < len(data):
        bid = data[pos]
        pos += 1
        if bid == 0x10:
            n = struct.unpack_from('<H', data, pos + 2)[0]
            out.append(data[pos + 4:pos + 4 + n])
            pos += 4 + n
        elif bid == 0x11:
            n = int.from_bytes(data[pos + 15:pos + 18], 'little')
            out.append(data[pos + 18:pos + 18 + n])
            pos += 18 + n
        elif bid == 0x14:
            n = int.from_bytes(data[pos + 7:pos + 10], 'little')
            out.append(data[pos + 10:pos + 10 + n])
            pos += 10 + n
        elif bid == 0x13:
            pos += 1 + 2 * data[pos]
        elif bid == 0x21 or bid == 0x30:
            pos += 1 + data[pos]
        elif bid == 0x26:
            pos += 2 + 2 * struct.unpack_from('<H', data, pos)[0]
        elif bid == 0x28 or bid == 0x32:
            pos += 2 + struct.unpack_from('<H', data, pos)[0]
        elif bid == 0x31:
            pos += 2 + data[pos + 1]
        elif bid == 0x33:
            pos += 1 + 3 * data[pos]
        elif bid in (0x15, 0x18, 0x19, 0x35):
            off = 16 if bid == 0x35 else 0
            n = int.from_bytes(data[pos + off:pos + off + 4], 'little')
            skip = {0x15: 8, 0x18: 4, 0x19: 4, 0x35: 20}[bid]
            if bid == 0x15:
                n = int.from_bytes(data[pos + 5:pos + 8], 'little')
            pos += skip + n
        elif bid in lens:
            pos += lens[bid]
        else:
            raise ValueError('TZX block &%02X not known (offset %d)' % (bid, pos - 1))
    return out


def tape_records(block):
    """A CPC tape record (sync byte, 256-byte segments with CRCs, trailer)
    -> (sync, data, crc_ok)."""
    if not block:
        return None
    sync, body = block[0], block[1:]
    data = bytearray()
    ok = True
    while len(body) >= 258:
        seg, crc = body[:256], struct.unpack('>H', body[256:258])[0]
        if crc16(seg) != crc:
            ok = False
        data += seg
        body = body[258:]
    return sync, bytes(data), ok


def tape_files(data):
    """[(name16, header of the first block, content, warnings)]."""
    files = []
    cur = None
    hdr = None
    for block in tzx_blocks(data):
        rec = tape_records(block)
        if rec is None:
            continue
        sync, body, ok = rec
        if sync == 0x2c and len(body) >= 64:
            hdr = body[:64]
            if not ok:
                hdr = None
                continue
            if hdr[23] or cur is None:     # first block of a file
                cur = [hdr[:16].rstrip(b'\0').decode('ascii', 'replace'), hdr, bytearray(), []]
                files.append(cur)
        elif sync == 0x16 and hdr is not None and cur is not None:
            n = struct.unpack_from('<H', hdr, 19)[0]
            if not ok:
                cur[3].append('CRC error in block %d' % hdr[16])
            cur[2] += body[:n]
            hdr = None
    return [(n, h, bytes(c), w) for n, h, c, w in files]


def tape_to_file(name16, hdr, content):
    """A tape file -> (NAME, EXT, bytes for the SD card)."""
    ftype = hdr[18]
    kind = (ftype >> 1) & 7
    ext = {0: 'BAS', 1: 'BIN'}.get(kind, '')
    base, ext = name83(name16, ext)
    if kind == 3:                         # ASCII
        return base, ext, content
    load, length, entry = struct.unpack_from('<H', hdr, 21)[0], len(content), \
        struct.unpack_from('<H', hdr, 26)[0]
    n83 = base.ljust(8).encode() + ext.ljust(3).encode()
    return base, ext, make_header(n83, ftype, load, length, entry) + content

# ------------------------------------------------------------------- CLI ---


def image_files(path):
    """[(user, NAME, EXT, content, note)] from a .DSK or .CDT."""
    data = rd(path)
    if data.startswith(b'ZXTape!'):
        out = []
        for name16, hdr, content, warn in tape_files(data):
            base, ext, body = tape_to_file(name16, hdr, content)
            out.append((0, base, ext, body, '; '.join(['tape name "%s"' % name16] + warn)))
        return out
    disc = Disc(data)
    return [(u, n, e, file_content(raw), '') for u, n, e, raw in disc.files()]


def full(name, ext):
    return name + ('.' + ext if ext else '')


def cmd_list(a):
    data = rd(a.image)
    if not data.startswith(b'ZXTape!'):
        d = Disc(data)
        print('%s: %s format, %d tracks' % (a.image, d.format, d.tracks))
    total = 0
    for user, name, ext, body, note in image_files(a.image):
        k = '%dK' % ((len(body) + 1023) // 1024)
        print('%2d  %-12s %6d bytes %5s  %s%s' % (user, full(name, ext), len(body), k,
                                               type_name(body), '  (' + note + ')' if note else ''))
        total += 1
    print('%d file(s)' % total)


def cmd_extract(a):
    os.makedirs(a.out, exist_ok=True)
    want = {w.upper() for w in a.names}
    done = set()
    for user, name, ext, body, note in image_files(a.image):
        fn = full(name, ext)
        if a.user is not None and user != a.user:
            continue
        if want and fn not in want and name not in want:
            continue
        if fn in done:
            print('%s: skipped, a file of that name (user %d) is already written' % (fn, user),
                  file=sys.stderr)
            continue
        done.add(fn)
        with open(os.path.join(a.out, fn), 'wb') as f:
            f.write(body)
        print('%s  %d bytes  %s' % (fn, len(body), type_name(body)))
    missing = want - done - {n.split('.')[0] for n in done}
    if missing:
        print('not found: %s' % ' '.join(sorted(missing)), file=sys.stderr)
        return 1
    return 0


def cmd_mkdsk(a):
    files = []
    for p in a.files:
        name, ext = name83(os.path.basename(p))
        files.append((name, ext, rd(p)))
    write_dsk(a.out, files, a.format.upper(), a.extended)
    print('%s: %d file(s), %s format%s' % (a.out, len(files), a.format.upper(),
                                          ', extended' if a.extended else ''))
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    sub = ap.add_subparsers(dest='cmd', required=True)
    p = sub.add_parser('list', help='list the files in an image')
    p.add_argument('image')
    p = sub.add_parser('extract', help='write files from an image')
    p.add_argument('image')
    p.add_argument('names', nargs='*')
    p.add_argument('-o', '--out', default='.')
    p.add_argument('--user', type=int)
    p = sub.add_parser('mkdsk', help='make a .DSK image from files')
    p.add_argument('out')
    p.add_argument('files', nargs='+')
    p.add_argument('--format', choices=['data', 'system'], default='data')
    p.add_argument('--extended', action='store_true')
    a = ap.parse_args(argv)
    try:
        return {'list': cmd_list, 'extract': cmd_extract, 'mkdsk': cmd_mkdsk}[a.cmd](a) or 0
    except (ValueError, OSError) as e:
        print('%s: %s' % (a.cmd, e), file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
