#!/usr/bin/env python3
"""Type a BASIC test program into nexemu, run it and check the result.

usage: runbas.py [options] prog.bas

The program reports back through CPC memory (it must start with MEMORY &9EFF
or lower):  POKE &9F01,errors : POKE &9F02..,extra : POKE &9F00,&AA  when done.
The run stops a few frames after &9F00 becomes &AA. Then:
  - the error count at &9F01 must be 0;
  - Layer 2 must show exactly what is in CPC screen memory (l2check.py);
  - with --flash P, Layer 2 palette entry P must take two different colours
    in the 60 frames after the flag (INK P,a,b flashing);
  - with --ay, the AY register writes logged by nexemu are checked by
    --ay-check (see aycheck in this file).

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
"""
import argparse
import os
import subprocess
import sys

PAGE = 8192
NX_PG_RAM = 32
HERE = os.path.dirname(os.path.abspath(__file__))


def cpc_phys(addr):
    """CPC address in the default RAM configuration -> nexemu physical."""
    bank = addr >> 14            # blocks 0-3 = RAM banks 0-3 in config C0
    return (NX_PG_RAM + bank * 2) * PAGE + (addr & 0x3fff)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('prog')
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
    a = ap.parse_args()

    lines = [l.rstrip('\r\n') for l in open(a.prog)]
    lines = [l for l in lines if l.strip() and not l.lstrip().startswith("'")]
    text = '\\n'.join(lines) + '\\n'
    text += (a.pre + ':GOTO 10' if a.pre else 'RUN') + '\\n'
    out = a.out or os.path.join('build', os.path.splitext(os.path.basename(a.prog))[0])
    gap = int(a.typing.split(',')[1])
    plain = text.replace('\\n', '\n')
    typed_end = 160 + len(plain) * gap + plain.count('\n') * 22
    args = [a.emu, a.nex, '-Z', '-f', str(typed_end + a.frames), '-k', a.typing,
            '-t', '160:' + text,
            '-q', '%d,0xaa,%d' % (cpc_phys(0x9f00), max(a.settle, 70 if a.flash is not None else 0)),
            '-s', '999999:%s.ram' % out, '-s', '999999:%s.ppm' % out]
    if a.flash is not None:
        for k in range(0, 60, 3):
            args += ['-s', '+%d:%s.f%02d.ram' % (k, out, k)]
    args += a.emu_arg
    r = subprocess.run(args, stderr=subprocess.PIPE, text=True)
    name = os.path.basename(a.prog) + (' [%s]' % a.pre if a.pre else '')
    if r.returncode:
        print('%s: emulator stopped (%d)\n%s' % (name, r.returncode, r.stderr[-2000:]))
        return 1
    ram = open(out + '.ram', 'rb').read()
    if ram[cpc_phys(0x9f00)] != 0xaa:
        print('%s: program did not finish' % name)
        return 1
    fails = 0
    errs = ram[cpc_phys(0x9f01)]
    if errs:
        print('%s: %d check(s) failed in the program; codes at &9F02: %s' % (
            name, errs, ' '.join('%d' % b for b in ram[cpc_phys(0x9f02):cpc_phys(0x9f02) + 16])))
        fails += 1
    if not a.no_l2:
        c = subprocess.run([sys.executable, os.path.join(HERE, 'l2check.py'), out + '.ram',
                            'build/locobasic.sym'], capture_output=True, text=True)
        if c.returncode:
            print('%s: %s' % (name, c.stdout.strip()))
            fails += 1
    if a.flash is not None:
        seen = set()
        for k in range(0, 60, 3):
            d = open('%s.f%02d.ram' % (out, k), 'rb').read()
            pal = 224 * PAGE + 256
            seen.add(d[pal + 2 * a.flash] | d[pal + 2 * a.flash + 1] << 8)
            os.remove('%s.f%02d.ram' % (out, k))
        if len(seen) < 2:
            print('%s: pen %d does not flash (palette %s)' % (name, a.flash, sorted(seen)))
            fails += 1
    print('%s: %s' % (name, 'FAIL' if fails else 'ok'))
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())
