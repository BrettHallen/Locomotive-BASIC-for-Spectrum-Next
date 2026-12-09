# Locomotive BASIC for ZX Spectrum Next v0.1 (pre-release)

Amstrad CPC6128 Locomotive BASIC 1.1 running natively on the ZX Spectrum Next, as a standalone .NEX file. It is just a bit of nostalgic fun for typing in and running CPC BASIC programs. It isn't a CPC emulator, and machine-code games aren't the goal; for those, use the Next's CPC core.

This is a first pre-release. It has been tested on a real Next (core 3.03.03) and in the project's own test emulator.

## What's included

- **The full BASIC 1.1:** it runs on the CPC6128 firmware, ported to drive the Next's screen (Layer 2), keyboard, AY sound and SD card.
- **MODE 0, 1 and 2:** graphics, windows, INK and BORDER, SOUND, ENV and ENT, and EVERY, AFTER and the other timer events.
- **SD card file commands:** LOAD, SAVE, RUN, CAT, MERGE, OPENIN, OPENOUT and |DIR, using AMSDOS-compatible headers. Files go to /LOCOBAS by default.
- **New bar commands for the Next and the CPC Plus:**
  - CPU speed: |TURBO, |FAST and |SLOW
  - Real-time clock: |TIME, |DATE and |TIMES
  - Plus ASIC-style 4096-colour palette: |PALETTE
  - Plus-style hardware sprites: |SPRDEF, |SPRLOAD, |SPRITE, |SPRCLEAR and |SPRHIT
  - Version: |VER
- **11 example programs**, including MENU, SPRITES and the CPCMAN game.
- **A printable reference:** ADDENDUM.TXT (a manual addendum) and LOCOBAS-RSX-Reference.pdf (8 pages).

## Installing

1. Unzip LOCOBAS-v0.1.zip on your computer.
2. Copy the LOCOBAS folder to the root of the Next's SD card, so that you have /LOCOBAS/LOCOBASIC.NEX.
3. On the Next, open the Browser, go into LOCOBAS and choose LOCOBASIC.NEX.
4. Type BASIC as you would on a CPC6128. To try the examples, type RUN "EXAMPLES/MENU".
5. To leave, reset the Next.

README.TXT and the PDF at the top of the zip are for reading on your computer; they don't need to go on the card.

## Keyboard

The Next's keys type what is printed on them. For the CPC's f0 to f9 keypad, hold INV VIDEO and press a digit. The full key map is in ADDENDUM.TXT.

## Known limitations

- There is no DSK or tape support. tools/cpcfiles.py in the repository extracts BASIC programs from .DSK images on a Mac or PC.
- Machine-code programs that drive CPC hardware directly won't work.
- The NMI button does nothing in BASIC, because the Next's core uses NMI and the digit keys itself.

## Copyright and ROM permission

LOCOBASIC.NEX contains the Amstrad CPC6128 firmware and Locomotive BASIC 1.1. Both are ©1985 Amstrad Consumer Electronics plc and Locomotive Software Ltd., and their copyright messages are unchanged and shown on the start-up screen.

Amstrad have kindly given their permission for the redistribution of their copyrighted material but retain that copyright. This permission requires that the copyright messages are not altered and that no charge is made for the ROM code. This release is free and must not be sold.

See Cliff Lawson's statement for Amstrad: https://github.com/maziac/DeZog/blob/main/documentation/amstrad-rom-permissions.txt

The repository itself holds no ROM images. To build from source, supply your own roms/os6128.rom and roms/basic11.rom (see README.md).

The Next port's own code was created with Claude Opus 5.5 and guided by Brett Hallen, Dec 2026.
