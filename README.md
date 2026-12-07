# Locomotive BASIC for Spectrum Next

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

No Amstrad ROM images are included. Put your own `basic11.rom` (CPC6128 BASIC 1.1,
16K) in `roms/` before building. See `roms/README.md`.

## Building

Requires [sjasmplus](https://github.com/z00m128/sjasmplus).

    make            # builds build/locobasic.nex
    make sd         # builds build/sd/LOCOBASIC: the folder for the SD card
    make verify     # the sources still assemble to the original ROMs
    make smoke      # headless tests in tools/nexemu (BASIC tests, examples)
    make clean

## On the Next

`make sd` makes `build/sd/LOCOBASIC/` with `LOCOBASIC.NEX`, a `README.TXT`
for users (starting it, the keys, the file commands) and `EXAMPLES/`, the
commented BASIC programs from `examples/` (as ASCII files with CR LF). Copy
the `LOCOBASIC` folder to the root of the SD card and start `LOCOBASIC.NEX`
from the Browser. Its file commands work in `/LOCOBASIC` (see
[docs/sd-card.md](docs/sd-card.md)); `RUN "EXAMPLES/MENU"` runs the examples.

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
