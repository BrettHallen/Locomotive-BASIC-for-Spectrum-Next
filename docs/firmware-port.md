# Firmware port notes

## 2a. Source import (RASM to sjasmplus)

`src/firmware/` is a copy of the modular sources from
`reference/CPC6128-Firmware-Source` (Main.asm + 14 modules + Includes/).
The conversion needed only three mechanical changes:

| RASM                         | sjasmplus                         | Where                 |
|------------------------------|-----------------------------------|-----------------------|
| `include` / `org` in column 0 | indented (column 0 = label in sjasmplus) | all files      |
| `org $b900,$` ... `org $`     | `DISP $b900` ... `ENT`             | HighJumpblock.asm     |
| trailing comma on a `defb`    | removed                            | Machine.asm           |

`make verify` checks:

- `src/firmware/Main.asm` assembled **without** `-DNEXT` is byte-identical to
  `roms/os6128.rom`.
- `reference/Amstrad-CPC-BASIC-Source/Main.asm` (assembled from a scratch copy
  in `build/`, with `--dirbol` and one 68-character label shortened because
  sjasmplus caps label length) is byte-identical to `roms/basic11.rom`.

The BASIC sources are only a reference: the .NEX build `incbin`s the user's
`roms/basic11.rom` unmodified.

## Rule for all later changes

Every Next-specific change to `src/firmware` is wrapped in

    IFDEF NEXT
        ; Next code
    ELSE
        ; original CPC code, untouched
    ENDIF

so `make verify` keeps proving that the untouched paths still match the
original ROM. The .NEX build defines `NEXT`.

One kind of change is allowed outside `IFDEF NEXT`: replacing a hard-coded
firmware address with the label it stands for, when the pristine build stays
byte-identical. The disassembly had a few such literals. Once Next code moves
things they point at the wrong bytes. The one found so far was
`software_colour_to_hardware_colour`, which added `$0d99` as two immediate
bytes, so `INK` and `BORDER` picked the wrong colours. A scan of every
16-bit literal in the firmware against the labels that moved found no others
(the rest are counts and constants).

## 2b. Next layout and start-up

- The .NEX (`src/main.asm`, `SAVENEX`) holds:
  - the firmware in pages 48-49;
  - `roms/basic11.rom` in pages 50-51;
  - the driver in page 52;
  - a few-byte bootstrap at $8000.

  The bootstrap sets 28MHz, maps the firmware into slots 0-1 and jumps to
  &0000, as a CPC does at reset. See [memory-map.md](memory-map.md).
- `STARTUP` skips the PPI/CRTC setup and goes straight on. `MC START PROGRAM`
  (the firmware's reset path) maps CPC RAM into slots 2-5 and calls
  `nx_hw_init`, which:
  - copies the RAM shim from the driver page to &AB00;
  - turns DivMMC automap off (NEXTREG $0A bit 4, port $E3 = 0), so the
    firmware's RSTs never page in esxDOS. NextZXOS is gone once the .NEX
    has started; nothing of it is called;
  - enables Layer 2 write-paging (writes to &0000-&3FFF reach CPC RAM bank 0);
  - picks the 50Hz or 60Hz line table from NEXTREG $05 and starts the line
    interrupt;
  - calls `DRV_INIT`: Layer 2, palette, clip window, ULA border, AY.
- Lower/upper ROM enable and disable become MMU writes through the shim (see
  [memory-map.md](memory-map.md#gate-array-and-rom-select)). `KL BANK
  SWITCH` and the 6128 RAM configurations &C0-&C7 are implemented in the
  shim but not yet exercised by a test.
- Only firmware calls are redirected. A program that talks to the CPC
  hardware itself, such as BASIC `OUT &7F00,...` or `OUT &BC00,...` or
  machine code doing the same, reaches Next ports instead and does nothing
  useful. Trapping that would need port emulation, which is out of scope for
  this step.
- The machine name comes from fixed link settings, as a UK 6128 (Amstrad,
  50Hz).

### 2b. Interrupts

The CPC Gate Array interrupts 300 times a second, and the firmware treats
every sixth one, the one that coincides with VSYNC, as frame flyback. The
Next does this with **line interrupts**. Six lines per frame are programmed
in turn (NEXTREG $22/$23, ULA interrupt off):

| Video | Lines |
|-------|-------|
| 50Hz  | 200, 252, 304, 44, 96, 148 |
| 60Hz  | 200, 244, 24, 68, 112, 156 |

A frame is 312 lines at 50Hz with 48K display timing, 311 with 128K/+3
timing and 320 with Pentagon timing; at 60Hz it is 264 lines. `nx_hw_init`
reads the timing from NEXTREG $03 bits 6-4 (from the core's
`zxula_timing.vhd`).

Line 200 is right after the last displayed CPC line, so the "VSYNC" interrupt
falls just after the picture, as on a CPC.

- The firmware's IM 1 handler at &0038 is unchanged. Where it reads VSYNC from
  the PPI, it calls `nx_int_tick` instead. That programs the next line and
  returns carry on the frame interrupt.
- `MC WAIT FLYBACK` polls the raster line (NEXTREG $1E/$1F) for lines
  200-207.

Two facts about Next line interrupts, from the core source
(`zxnext.vhd`, `zxula_timing.vhd`), shape all of this:

- **The interrupt is a pulse of only 32-36 CPU cycles**, and the acknowledge
  does not hold it. At 28MHz that is about 1/50 of a line. A CPC interrupt
  stays pending until it is taken; a Next one that arrives while interrupts
  are disabled is simply lost. Driver calls disable interrupts, and so do
  parts of the firmware.
- **It fires at the end of the line before the programmed line** ("before the
  line is drawn"), so a handler reading the raster usually still sees the
  previous line.

What keeps the 300Hz chain intact:

1. `nx_int_tick` does not step a phase counter. It reads the raster line,
   adds one (for the point above) and programs the next table line still
   ahead of it. A lost interrupt costs one tick, not the rest of the frame.
   Without the "add one" it reprogrammed the line it had just taken, and the
   chain ran at 50Hz instead of 300Hz: the keyboard was scanned about 8 times
   a second, so short key presses were missed.
2. NEXTREG $C8 bit 1 records that a line interrupt was generated, whether or
   not it was taken (core 3.01.09 and later). `nx_int_tick` clears it. On the
   way out of every driver call, `nx_drv` reads it: if it is set, an
   interrupt came and went while interrupts were off, and `nx_drv` delivers it
   with `RST $38`.
3. `nx_drv` disables interrupts **before** it stores its call target. The
   interrupt handler calls `nx_drv` too (keyboard scan, sound, the frame
   hook), so an interrupt in between used to replace the target: a screen
   write could then run the keyboard scan with the caller's registers as its
   buffer pointers, writing over the firmware. That was the MODE 0 hang
   (blank screen, no recovery).

In the test harness, idle, all six lines are taken every frame and the
keyboard is scanned 50 times a second. While `10 PRINT "HELLO":GOTO 10`
scrolls, about 75-90% of keyboard scans still happen; the rest are lost
because a one-row scroll holds interrupts off for longer than one 300Hz
interval. `TIME` can therefore fall a little behind while the screen scrolls
fast.

The Next's hardware IM 2 mode (NEXTREG $C0) holds interrupts pending until
serviced, which would remove the loss altogether, but the CPC firmware runs
in IM 1 and ends its handler with `EI; RET`, not `RETI`.

## 2c. Hardware access, replaced or stubbed

| CPC hardware | Where | On the Next |
|--------------|-------|-------------|
| Gate Array ROM/mode (&7Fxx, %10xxxxxx) | high jumpblock, `MC SET MODE`, `MC START PROGRAM` | RAM shim: MMU slots 0-1 / 6-7, and Layer 2 redraw on mode change |
| Gate Array RAM config (&7Fxx, %11xxxxxx) | `KL BANK SWITCH` | RAM shim: MMU slots 2-5 |
| Gate Array pens/colours | `MC SET INKS` | `DRV_SET_COLOUR`: Layer 2 palette; border = ULA palette entry 16 |
| ROM select (&DFxx) | high jumpblock | RAM shim. Every ROM number is BASIC for now (a 6128 with no expansion ROMs) |
| CRTC (&BCxx/&BDxx) | `STARTUP`, `MC SCREEN OFFSET` | init skipped; offset → `DRV_SET_OFFSET` (Layer 2 Y scroll or redraw) |
| PPI port B (VSYNC, links) | interrupt, `MC WAIT FLYBACK`, machine name | raster line; fixed links |
| PPI port A/C → AY (sound) | `MC SOUND REGISTER` | `DRV_SOUND_REG`: Next AY 1 via $FFFD/$BFFD. Tone and noise periods scaled ×7/4 (CPC AY 1MHz, Next 1.75MHz), with shadow registers so fine/coarse pairs scale together |
| PPI/AY keyboard matrix | `scan_keyboard` | `DRV_KBD_SCAN`, see [keyboard.md](keyboard.md) |
| Printer (&EFxx) | `MC SEND PRINTER`, `MC BUSY PRINTER` | stub: never busy; each character is accepted and discarded |
| Cassette (PPI, motor) | `CAS READ`, `CAS WRITE`, `CAS CHECK`, motor | stubs: block read/write fail at once as "break pressed" (A=0, carry clear); motor state remembered only. `LOAD "X"` still prompts "Press PLAY then any key:", then BASIC reports "Broken in"; nothing hangs |
| FDC (&FB7E/&FB7F) | AMSDOS (not in this ROM set) | not present. Disc access is a later step (an AMSDOS replacement on esxDOS/NextZXOS files) |

The screen is covered in [screen.md](screen.md).

## Test harness (tools/nexemu)

The test emulators the brief named could not be installed. Building ZEsarUX
was blocked, and CSpect needs Mono. So I wrote a small headless Next model for
automated checks. **It is not a reference emulator.** It models only what this
port uses:

- the Z80 and the Z80N `NEXTREG` instructions;
- MMU slots, Layer 2 write-paging, Layer 2 640x256x4 with palette, clip and
  Y scroll, and the ULA border;
- line interrupts as on the Next: fired at pixel clock 255 of the line
  before, as a 36 T-state pulse that the acknowledge does not clear, with the
  NEXTREG $C8 status bit; 128K display timing (311 lines of 1824 T-states),
  or 48K timing with `-48`;
- the 8x5 keyboard, driven by a typing script, the GRAPH and INV VIDEO
  extended keys and the NMI button;
- raster line reads.

Before December 2026 it modelled the interrupt as a 256 T-state pulse cleared
by the acknowledge and fired at the start of the line. That hid both the
missed-keys bug and the 50Hz chain (see [interrupts](#2b-interrupts)).

```
cc -O2 -Wall -o build/nexemu tools/nexemu/nexemu.c tools/nexemu/z80.c
build/nexemu build/locobasic.nex -f 600 \
    -t '160:10 PRINT "HELLO":GOTO 10\nRUN\n' -s 590:shot.ppm
```

Options:

| Option | Does |
|--------|------|
| `-f N` | run N frames |
| `-t F:text` | type text from frame F (`\n` ENTER, `\e` BREAK, `\I` press or release INV VIDEO, `\G` GRAPH, `\N` the NMI button) |
| `-k D,G` | for the following `-t`: hold each key D frames, press the next G frames later (default 3,6; D > G overlaps keys) |
| `-s F:file.ppm` | screenshot at frame F |
| `-s F:file.ram` | memory dump at frame F (all pages, then the NEXTREGs) |
| `-Z` | stop, exit status 2, if the program crashes (code running in plain RAM, PC=0, a stray MMU page) |
| `-L T` / `-p T` / `-48` | T-states per line / interrupt pulse length / 48K display timing |
| `-X addr` | watch writes to a physical RAM address (page*8192+offset) |
| `-B addr` | print registers whenever PC reaches addr (from the `-E` frame) |
| `-E F` | from frame F, log interrupts taken and EI |
| `-T` / `-N n` | print the last n PCs at exit (default 64) |
| `-I N` / `-S F` | trace N instructions from frame F |
| `-P` | PC profile |
| `-D` | report long DI stretches |
| `-W addr` | watch writes |
| `-C addr` | count PC hits |

`tools/nexemu/symtrace.py` annotates traces with labels from
`build/locobasic.sym`. `tools/nexemu/l2check.py dump.ram build/locobasic.sym`
checks that Layer 2 shows exactly what CPC screen memory holds (take the dump
when nothing is printing: mid-print dumps show the row being drawn).
`tools/nexemu/findtext.py dump.ram TEXT` checks that typed text reached CPC
RAM.

What it showed working:

- the sign-on and Ready;
- typing, editing and RUN;
- the HELLO loop with scrolling;
- ESC ESC giving "Break in 10", and LIST;
- MODE 0/1, PEN 1-15, INK and BORDER;
- HIMEM and TIME.

Real hardware or a real emulator is still needed: video timing, the real
interrupt pulse length, extended keys, the joystick and sound are only
modelled or untested.
