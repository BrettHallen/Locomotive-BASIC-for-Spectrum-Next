# Locomotive BASIC for Spectrum Next

Created with Claude\
Guided by Brett Hallen, Dec 2026

Amstrad CPC6128 Locomotive BASIC v1.1 running natively on the ZX Spectrum Next,
delivered as a standalone `.NEX` file.

This isn't meant as an alternative to the forthcoming Amstrad CPC core for
the Next. It simply lets you run Locomotive BASIC programs on the Next, in a
similar spirit to the BBC BASIC implementation for the Next: just a bit of
nostalgic fun! CPC games and machine-code software are out of scope.

## Approach

BASIC 1.1 talks to the machine almost entirely through the CPC firmware jumpblock.
This project ports the CPC6128 firmware to the Next, keeping its jumpblocks and
logic, and replaces only the hardware drivers:

| CPC hardware            | Next replacement                         |
|-------------------------|------------------------------------------|
| Gate Array / CRTC video | Layer 2 (320x256 / 640x256 modes)        |
| PPI keyboard matrix     | Next keyboard ports                       |
| AY-3-8912 via PPI       | Next AY chips (ports $FFFD/$BFFD)         |
| ROM/RAM paging          | Next MMU (NEXTREG $50-$57)                |
| uPD765 FDC / AMSDOS     | NextZXOS file API (esxDOS rst $08)        |

## ROMs

The repository holds no ROM images. To build from source, supply your own
`roms/basic11.rom` (CPC6128 BASIC 1.1, 16K); `make verify` also uses your own
`roms/os6128.rom`, to check that the firmware source assembles to it
byte-for-byte. Release builds of `LOCOBASIC.NEX` contain the CPC6128 firmware
and BASIC 1.1: Amstrad have kindly given their permission for the
redistribution of their copyrighted material but retain that copyright. The
copyright messages are unchanged, and the ROM code must not be sold. See
`roms/README.md`.

## Building

Requires [sjasmplus](https://github.com/z00m128/sjasmplus).

    make            # builds build/locobasic.nex
    make sd         # builds build/sd/LOCOBAS: the folder for the SD card
    make verify     # the sources still assemble to the original ROMs
    make smoke      # headless tests in tools/nexemu (BASIC tests, examples)
    make clean

## On the Next

`make sd` makes `build/sd/LOCOBAS/` with `LOCOBASIC.NEX`, a `README.TXT`
for users (starting it, the keys, the file commands), `ADDENDUM.TXT` (the
manual addendum below) and `EXAMPLES/`, the commented BASIC programs from
`examples/` (as ASCII files with CR LF). Copy
the `LOCOBAS` folder to the root of the SD card and start `LOCOBASIC.NEX`
from the Browser. Its file commands work in `/LOCOBAS` (see
[docs/sd-card.md](docs/sd-card.md)); `RUN "EXAMPLES/MENU"` runs the examples.

Next-only commands live in a ROM of their own, the NEXT ROM
([docs/next-rom.md](docs/next-rom.md)): so far `|FAST` (28MHz, the start-up
speed) and `|SLOW` (7MHz, about the speed of a CPC), or `|TURBO,n` for
any of 3.5, 7, 14 and 28MHz (n = 0-3, as BBC BASIC for the Next's `*TURBO`);
and the real-time clock: `|TIME` and `|DATE` print it (`Mon 07 Dec 2026
22:15:30`), `|TIME,@h%,@m%,@s%`, `|DATE,@d%,@mo%,@y%` and `|TIMES,@t$`
put it in variables; and CPC Plus colours: `|PALETTE,i,&GRB` (4096 colours
for pens, border and sprite pens, shown in the Next's 512) and sprites:
`|SPRDEF`, `|SPRLOAD`, `|SPRITE`, `|SPRCLEAR`, `|SPRHIT` (the Plus's 16 and
112 more, on the Next's hardware sprites).

At start-up a Next banner takes the place of the CPC6128's: the version of
the port (v0.1), the CPU speed and the Next's memory, read from the machine.
`|VER` prints it again with the firmware's credit. Its text and the version
are in one file, [src/next/banner.asm](src/next/banner.asm).

[docs/ADDENDUM.md](docs/ADDENDUM.md) is a manual addendum to use with the
Amstrad CPC6128 User Instructions: what differs from a CPC6128 (keyboard,
screen, memory, speed, sound), the SD card and its commands, and every Next
command in the CPC manual's keyword style. `make sd` puts a plain-text copy
(`tools/md2txt.py`, CR LF) on the card as `ADDENDUM.TXT`; `make smoke` runs
its examples (`tests/basic/addendum.bas`).

[docs/LOCOBAS-RSX-Reference.pdf](docs/LOCOBAS-RSX-Reference.pdf) is a printable 8-page reference card of the `|` commands.

## Layout

- `src/`        our Next code (NEX loader, memory map, ported firmware)
- `reference/`  Bread80's labelled CPC sources, unmodified, for reference
- `roms/`       user-supplied ROM images (not committed)
- `docs/`       design notes
- `examples/`   example BASIC programs for the SD card (`make sd`)
- `package/`    README.TXT for the SD card folder
- `tests/`      BASIC test programs run by `make smoke`
- `tools/`      the headless test emulator and its helpers

## Credits

Firmware and BASIC labelled sources by Bread80:
https://github.com/Emashzed/CPC6128-Firmware-Source and
https://github.com/Emashzed/Amstrad-CPC-BASIC-Source
(no licence stated upstream; check before publishing derived code).
