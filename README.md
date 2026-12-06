# Locomotive BASIC for Spectrum Next

Amstrad CPC6128 Locomotive BASIC v1.1 running natively on the ZX Spectrum Next,
delivered as a standalone `.NEX` file.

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
    make clean

## Layout

- `src/`        our Next code (NEX loader, memory map, ported firmware)
- `reference/`  Bread80's labelled CPC sources, unmodified, for reference
- `roms/`       user-supplied ROM images (not committed)
- `docs/`       design notes

## Credits

Firmware and BASIC labelled sources by Bread80:
https://github.com/Emashzed/CPC6128-Firmware-Source and
https://github.com/Emashzed/Amstrad-CPC-BASIC-Source
(no licence stated upstream; check before publishing derived code).
