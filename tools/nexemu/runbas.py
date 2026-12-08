#!/usr/bin/env python3
# Created with Claude Opus 5.5
# Guided by Brett Hallen, Dec 2026
"""Type a BASIC test program into nexemu, run it and check the result.

usage: runbas.py [options] prog.bas
       runbas.py --file NAME --run N [options]

With --file, nothing is typed in: RUN "NAME" loads the program from the SD
card (give --emu-arg=-H --emu-arg=folder), it runs for N frames, then BREAK
twice and  POKE &9F01,ERR:POKE &9F02,ERL...:POKE &9F00,&AA  are typed. So
any BASIC error the program stopped with fails the test (ERR stays 0 after
a BREAK). --type F:text types text F frames after the RUN (repeatable).
--expect TEXT: the screen must show TEXT at the end (e.g. the program's
last message, to show it got there). --allow-err N: error N (e.g. 32, a
disc error the program handled itself) is not a failure.

The program reports back through CPC memory (it must start with MEMORY &9EFF
or lower):  POKE &9F01,errors : POKE &9F02..,extra : POKE &9F00,&AA  when done.
The run stops a few frames after &9F00 becomes &AA. Then:
  - the error count at &9F01 must be 0;
  - Layer 2 must show exactly what is in CPC screen memory (l2check.py);
  - with --flash P, Layer 2 palette entry P must take two different colours
    in the 60 frames after the flag (INK P,a,b flashing);
  - with --ay R=V,R=V..., each AY register R must have been written with V
    at some point (nexemu -A log), AY 1 must have been selected with both
    channels on ($FF to $FFFD), and the chips must be in AY mode (NR $06).

options:
  --pre TEXT     typed after the program instead of RUN: TEXT:GOTO 10
                 (variables set in TEXT survive, e.g. --pre md=0)
  --out PREFIX   output files PREFIX.ram / PREFIX.ppm (default build/<prog>)
  --frames N     give up N frames after the typing ends (default 3000)
  --flash P      check that pen P flashes
  --emu, --nex   paths (default build/nexemu, build/locobasic.nex)
  --typing D,G   key timing (default 2,4: a repeated key needs a release)
  --emu-arg ARG  extra nexemu argument (repeatable)
  --no-l2        skip the Layer 2 check
  --settle N     frames to run after the flag before checking (default 10)
  --pal SPEC     palette entries that must hold a 9-bit value at the end
                 and (with --flash) in every frame checked for the flash:
                 L5=448 (Layer 2 entry 5), U16=292 (ULA: the border is
                 entry 16), S1=511 (sprites' first palette), comma-separated
  --spr SPEC     sprite attributes: N=a0.a1.a2.a3.a4 (hex), comma-separated
  --nr SPEC      NEXTREGs at the end: R=V (hex), comma-separated; C0-C3 the
                 sprite clip window (NR $19's four values)
  --pat SPEC     pattern RAM: N=hex (the first bytes of 4-bit pattern N)
  --timed        the program writes 1 then 2 to &9F05 around a section and
                 its TIME difference to &9F06: it must match the frames the
                 emulator ran (6 ticks a frame, +/-2%)
"""
import argparse
import os
import subprocess
import sys

PAGE = 8192
NX_PG_RAM = 32
HERE = os.path.dirname(os.path.abspath(__file__))
# nexemu's .ram dump: RAM, the NEXTREGs, the Layer 2, ULA and sprite palettes
# (2 bytes an entry), sprite attributes (5 bytes each), pattern RAM, sprite clip
DUMP_PAL = {'L': 224 * PAGE + 256, 'U': 224 * PAGE + 768, 'S': 224 * PAGE + 1280}
DUMP_SATTR = 224 * PAGE + 1792
DUMP_PAT = DUMP_SATTR + 640


def cpc_phys(addr):
    """CPC address in the default RAM configuration -> nexemu physical."""
    bank = addr >> 14            # blocks 0-3 = RAM banks 0-3 in config C0
    return (NX_PG_RAM + bank * 2) * PAGE + (addr & 0x3fff)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('prog', nargs='?')
    ap.add_argument('--file')
    ap.add_argument('--run', type=int, default=500)
    ap.add_argument('--type', action='append', default=[])
    ap.add_argument('--expect')
    ap.add_argument('--allow-err', type=int, action='append', default=[])
    ap.add_argument('--pre')
    ap.add_argument('--out')
    ap.add_argument('--frames', type=int, default=3000)
    ap.add_argument('--flash', type=int)
    ap.add_argument('--emu', default='build/nexemu')
    ap.add_argument('--nex', default='build/locobasic.nex')
    ap.add_argument('--typing', default='2,4')
    ap.add_argument('--emu-arg', action='append', default=[])
    ap.add_argument('--no-l2', action='store_true')
    ap.add_argument('--settle', type=int, default=10)
    ap.add_argument('--timed', action='store_true')
    ap.add_argument('--ay')
    ap.add_argument('--pal')
    ap.add_argument('--spr')
    ap.add_argument('--pat')
    ap.add_argument('--nr')
    a = ap.parse_args()

    gap = int(a.typing.split(',')[1])

    def typing_time(t):
        plain = t.replace('\\n', '\n')
        return len(plain) * gap + plain.count('\n') * 22

    if a.file:
        prog = a.file
        text = 'RUN "%s"\\n' % a.file
        start = 160 + typing_time(text)
        tail = ('\\e\\e\\nPOKE &9F01,ERR:POKE &9F02,ERL AND 255:'
                'POKE &9F03,INT(ERL/256):POKE &9F00,&AA\\n')
        typed_end = start + a.run + typing_time(tail)
        extra = []                # typed in order: each waits for the one before
        for t in a.type:
            f, txt = t.split(':', 1)
            extra += ['-t', '%d:%s' % (start + int(f), txt)]
        extra += ['-t', '%d:%s' % (start + a.run, tail)]
    else:
        prog = a.prog
        lines = [l.rstrip('\r\n') for l in open(a.prog)]
        lines = [l for l in lines if l.strip() and not l.lstrip().startswith("'")]
        text = '\\n'.join(lines) + '\\n'
        text += (a.pre + ':GOTO 10' if a.pre else 'RUN') + '\\n'
        typed_end = 160 + typing_time(text)
        extra = []
    out = a.out or os.path.join('build', os.path.splitext(os.path.basename(prog))[0])
    args = [a.emu, a.nex, '-Z', '-f', str(typed_end + a.frames), '-k', a.typing,
            '-t', '160:' + text] + extra + [
            '-q', '%d,0xaa,%d' % (cpc_phys(0x9f00), max(a.settle, 70 if a.flash is not None else 0)),
            '-s', '999999:%s.ram' % out, '-s', '999999:%s.ppm' % out]
    if a.flash is not None:
        for k in range(0, 60, 3):
            args += ['-s', '+%d:%s.f%02d.ram' % (k, out, k)]
    if a.timed:
        args += ['-X', str(cpc_phys(0x9f05))]
    if a.ay:
        args += ['-A', out + '.ay']
    args += a.emu_arg
    r = subprocess.run(args, stderr=subprocess.PIPE, text=True)
    name = os.path.basename(prog) + (' [%s]' % a.pre if a.pre else '')
    if r.returncode:
        print('%s: emulator stopped (%d)\n%s' % (name, r.returncode, r.stderr[-2000:]))
        return 1
    ram = open(out + '.ram', 'rb').read()
    if ram[cpc_phys(0x9f00)] != 0xaa:
        print('%s: program did not finish' % name)
        return 1
    fails = 0
    errs = ram[cpc_phys(0x9f01)]
    if a.file and errs and errs not in a.allow_err:
        print('%s: stopped with error %d in line %d' % (
            name, errs, ram[cpc_phys(0x9f02)] | ram[cpc_phys(0x9f03)] << 8))
        fails += 1
    elif errs and not a.file:
        print('%s: %d check(s) failed in the program; codes at &9F02: %s' % (
            name, errs, ' '.join('%d' % b for b in ram[cpc_phys(0x9f02):cpc_phys(0x9f02) + 16])))
        fails += 1
    if a.expect:
        c = subprocess.run([sys.executable, os.path.join(HERE, 'screentext.py'), out + '.ram',
                            'build/locobasic.sym'], capture_output=True, text=True)
        if a.expect not in c.stdout:
            print('%s: the screen does not show "%s":\n%s' % (name, a.expect, c.stdout.rstrip()))
            fails += 1
    if not a.no_l2:
        c = subprocess.run([sys.executable, os.path.join(HERE, 'l2check.py'), out + '.ram',
                            'build/locobasic.sym'], capture_output=True, text=True)
        if c.returncode:
            print('%s: %s' % (name, c.stdout.strip()))
            fails += 1
    if a.ay:
        log = [l.split() for l in open(out + '.ay')]
        seen = {(int(l[1]), int(l[2])) for l in log if l[1] != 'sel'}
        missing = [rv for rv in a.ay.split(',')
                   if (int(rv.split('=')[0]), int(rv.split('=')[1], 0)) not in seen]
        if missing:
            print('%s: AY writes missing: %s' % (name, ' '.join(missing)))
            fails += 1
        if not any(l[1] == 'sel' and l[2] == 'ff' for l in log):
            print('%s: AY 1 was not selected with both channels on' % name)
            fails += 1
        if ram[224 * PAGE + 6] & 3 != 1:
            print('%s: NR $06 = %02x: not AY mode' % (name, ram[224 * PAGE + 6]))
            fails += 1
    if a.timed:
        fr = [int(l.split(' f=')[1].split()[0]) for l in r.stderr.splitlines()
              if l.startswith('P ') and '=01 ' in l or l.startswith('P ') and '=02 ' in l]
        t = ram[cpc_phys(0x9f06)] | ram[cpc_phys(0x9f07)] << 8
        if len(fr) < 2 or abs(t - 6 * (fr[-1] - fr[0])) > max(6, 0.02 * t):
            print('%s: TIME %d ticks over %s frames' % (name, t, fr[-1] - fr[0] if len(fr) > 1 else '?'))
            fails += 1
    def pal_fails(d, when):
        bad = []
        for spec in (a.pal or '').split(',') if a.pal else []:
            k, v = spec.split('=')
            off = DUMP_PAL[k[0]] + 2 * int(k[1:])
            got = d[off] | d[off + 1] << 8
            if got != int(v, 0):
                bad.append('%s=%d' % (k, got))
        if bad:
            print('%s: palette %s: %s' % (name, when, ' '.join(bad)))
        return 1 if bad else 0
    fails += pal_fails(ram, 'at the end')
    if a.spr:
        for spec in a.spr.split(','):
            n, v = spec.split('=')
            want = [int(x, 16) for x in v.split('.')]
            got = list(ram[DUMP_SATTR + 5 * int(n):DUMP_SATTR + 5 * int(n) + 5])
            if got != want:
                print('%s: sprite %s attributes %s, not %s' % (
                    name, n, '.'.join('%02x' % x for x in got), v))
                fails += 1
    if a.nr:
        for spec in a.nr.split(','):
            r, v = spec.split('=')
            if r[0] in 'Cc':
                got = ram[DUMP_PAT + 16384 + int(r[1:])]
            else:
                got = ram[224 * PAGE + int(r, 16)]
            if got != int(v, 16):
                print('%s: NEXTREG %s is %02x, not %s' % (name, r, got, v))
                fails += 1
    if a.pat:
        for spec in a.pat.split(','):
            n, v = spec.split('=')
            want = bytes.fromhex(v)
            got = ram[DUMP_PAT + 128 * int(n):DUMP_PAT + 128 * int(n) + len(want)]
            if got != want:
                print('%s: pattern %s is %s, not %s' % (name, n, got.hex(), v))
                fails += 1
    if a.flash is not None:
        seen = set()
        for k in range(0, 60, 3):
            d = open('%s.f%02d.ram' % (out, k), 'rb').read()
            pal = 224 * PAGE + 256
            seen.add(d[pal + 2 * a.flash] | d[pal + 2 * a.flash + 1] << 8)
            if pal_fails(d, '%d frames after the end' % k):
                fails += 1
                break
            os.remove('%s.f%02d.ram' % (out, k))
        if len(seen) < 2:
            print('%s: pen %d does not flash (palette %s)' % (name, a.flash, sorted(seen)))
            fails += 1
    print('%s: %s' % (name, 'FAIL' if fails else 'ok'))
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())
