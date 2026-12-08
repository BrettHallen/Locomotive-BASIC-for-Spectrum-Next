# Firmware port notes

Created with Claude\
Guided by Brett Hallen, Dec 2026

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
  50Hz). It is not shown: under `NEXT` `display_boot_message` returns at
  once, and BASIC's ` BASIC 1.1` sign-on is cut to nothing in the .NEX's
  copy of BASIC (`src/main.asm`, after `ASSERT`s on the ROM's bytes; the
  ROM file is not changed). The NEXT ROM prints the Next's banner instead
  (see [next-rom.md](next-rom.md#the-start-up-banner-and-ver)).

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
  the PPI, it calls `nx_int_tick` instead, which works out how many 300Hz
  ticks have passed and whether the frame tick is one of them.
- A **copper** list moves the line interrupt on from one table line to the
  next (`drv_copper_init`; at each table line it writes NEXTREG $22/$23 for
  the next one, and it restarts every frame).
- `MC WAIT FLYBACK` (BASIC's `FRAME`) waits for the frame tick: see below.

Two facts about Next line interrupts, from the core source
(`zxnext.vhd`, `zxula_timing.vhd`), shape all of this:

- **The interrupt is a pulse of only 32-36 CPU cycles**, and the acknowledge
  does not hold it. At 28MHz that is about 1/50 of a line. A CPC interrupt
  stays pending until it is taken; a Next one that arrives while interrupts
  are disabled is simply lost. Driver calls disable interrupts, and so does
  the firmware, for a few dozen cycles, on every jumpblock call (`RST 1`
  and friends). A busy BASIC program makes thousands of those a second.
- **It fires at the end of the line before the programmed line** ("before the
  line is drawn"), so a handler reading the raster usually still sees the
  previous line.

What keeps the 300Hz clock right:

1. **The copper drives the chain.** Up to December 2026 the interrupt handler
   programmed the next line itself. Then one lost interrupt stopped the chain
   until the same line came round a frame later: five more ticks gone. In a
   tight BASIC `FOR` loop the harness showed only 2 of the 6 ticks a frame
   arriving, and `TIME` ran at a third of its speed (sound and `EVERY`/`AFTER`
   slowed with it). With the copper, a lost interrupt loses only itself.
2. **Ticks are counted, not assumed.** `nx_int_tick` reads the raster line,
   adds one (for the point above) and finds the next table line still ahead
   (counting lines from entry 0, line 200; the table goes round the frame
   from there). `nx_raster` reads the line's high bit again after the low
   byte and starts over if it changed: from line 255 to 256 it could read 0,
   and that interrupt then counted as a whole frame of ticks (TIME ran about
   5% fast at 3.5MHz, where the two reads take an eighth of a line).
   The number of table entries between the one that was due and that one is
   the number of ticks that have passed, normally 1. The handler
   (`update_TIME`) runs its per-tick work (TIME, fast ticker, sound,
   keyboard counter) that many times, and the frame-flyback work once if the
   frame tick is among them. Only interrupts off for a whole frame lose time,
   which a CPC also does.
3. NEXTREG $C8 bit 1 records that a line interrupt was generated, whether or
   not it was taken (core 3.01.09 and later). `nx_int_tick` clears it. On the
   way out of every driver call, `nx_drv` reads it: if it is set, an
   interrupt came and went while interrupts were off, and `nx_drv` delivers it
   at once with `RST $38` rather than at the next tick.
4. `nx_drv` disables interrupts **before** it stores its call target. The
   interrupt handler calls `nx_drv` too (keyboard scan, sound, the frame
   hook), so an interrupt in between used to replace the target: a screen
   write could then run the keyboard scan with the caller's registers as its
   buffer pointers, writing over the firmware. That was the MODE 0 hang
   (blank screen, no recovery).

`tests/basic/time.bas` checks this: 50 `FRAME`s advance `TIME` by 300 (294
if the first one returns at once), and a busy `FOR` loop advances it by 6
ticks for every frame the harness ran. `tests/basic/speed.bas` does the same
at 7MHz (`|SLOW`).

### FRAME (MC WAIT FLYBACK)

On a CPC it waits while the PPI's VSYNC bit is low: it returns during the
8-line VSYNC. The Next version returns once per frame, after the frame tick
(line 200) has been handled and before the second tick after it (line 304
at 50Hz, 24 at 60Hz), that is while `nx_int_next` is 1 or 2:

- **Once per frame.** At 28MHz a `FOR ... FRAME ... NEXT` loop gets round three
  or four times inside an 8-line window, so `FRAME` no longer paced a program
  at 50Hz. It now remembers the frame it last returned in.
- **Interrupts stay on.** It used to read the raster with interrupts off,
  over and over, and lost most of the ticks that came while a program
  waited. It now only reads `nx_int_next` and `nx_frame_count`, which the
  handler sets.
- **A wider window.** The frame tick's own interrupt work takes 2-3 lines at
  28MHz, about 13 at 7MHz (`|SLOW`) and 27 at 3.5MHz, and the loop around `FRAME` needs
  time too. The window used to be lines 200-223: at 3.5MHz it was over before
  the handler returned and `FRAME` never returned. It is now about 100 lines,
  so a loop that starts inside it gets its first `FRAME` at once.

The Next's hardware IM 2 mode (NEXTREG $C0) holds interrupts pending until
serviced, which would remove the loss altogether, but only while the Z80 is
in IM 2 and only until a `RETI`. The CPC firmware runs in IM 1 and ends its
handler with `EI; RET`, and CPC programs that set IM 1 themselves would lose
every interrupt.

## 2c. Hardware access, replaced or stubbed

| CPC hardware | Where | On the Next |
|--------------|-------|-------------|
| Gate Array ROM/mode (&7Fxx, %10xxxxxx) | high jumpblock, `MC SET MODE`, `MC START PROGRAM` | RAM shim: MMU slots 0-1 / 6-7, and Layer 2 redraw on mode change |
| Gate Array RAM config (&7Fxx, %11xxxxxx) | `KL BANK SWITCH` | RAM shim: MMU slots 2-5 |
| Gate Array pens/colours | `MC SET INKS` | `DRV_SET_INKS` (all 17 in one driver call), `DRV_SET_COLOUR`: Layer 2 palette; border = ULA palette entry 16 |
| ROM select (&DFxx) | high jumpblock | RAM shim. ROM 7 is the SD card DOS, ROM 6 the NEXT ROM ([next-rom.md](next-rom.md)); every other number is BASIC (a 6128 with no expansion ROMs) |
| CRTC (&BCxx/&BDxx) | `STARTUP`, `MC SCREEN OFFSET` | init skipped; offset → `DRV_SET_OFFSET` (Layer 2 Y scroll or redraw) |
| PPI port B (VSYNC, links) | interrupt, `MC WAIT FLYBACK`, machine name | tick count and raster line; fixed links |
| PPI port A/C → AY (sound) | `MC SOUND REGISTER` | `DRV_SOUND_REG`: Next AY 1 via $FFFD/$BFFD, periods rescaled. See [Sound](#3b-sound) |
| PPI/AY keyboard matrix | `scan_keyboard` | `DRV_KBD_SCAN`, see [keyboard.md](keyboard.md) |
| Printer (&EFxx) | `MC SEND PRINTER`, `MC BUSY PRINTER` | stub: never busy; each character is accepted and discarded |
| Cassette (PPI, motor) | `CAS READ`, `CAS WRITE`, `CAS CHECK`, motor | stubs: block read/write fail at once as "break pressed" (A=0, carry clear); motor state remembered only. after `\|TAPE` (the SD card DOS has the jumpblock otherwise), `LOAD "X"` prompts "Press PLAY then any key:", then BASIC reports "Broken in"; nothing hangs |
| FDC (&FB7E/&FB7F) | AMSDOS (not in this ROM set) | not present. Upper ROM 7 is an AMSDOS replacement on SD card files through esxDOS: see [3c](#3c-sd-card-files) |

The screen is covered in [screen.md](screen.md).

## 3b. Sound

The firmware's sound pack (`SOUND`, `ENV`, `ENT`, `RELEASE`, `SQ`,
`ON SQ GOSUB`) is unchanged and runs from the 300Hz tick as on a CPC. Only
the register write at the bottom, `MC SOUND REGISTER`, is replaced, by
`DRV_SOUND_REG`, which writes the Next's first AY (selected with $FF to
$FFFD: AY 1, left and right on).

**Clock.** A CPC's AY-3-8912 is clocked at 1MHz; the Next's AYs at 1.75MHz
(28MHz / 16). Every period is multiplied by 7/4, rounded to the nearest, so
pitches match a CPC:

| Registers | CPC | Next | Limit |
|-----------|-----|------|-------|
| 0-5, tone periods (12 bits) | p | 7p/4 | 4095: CPC periods over 2340 (below about 27Hz) play at 27Hz |
| 6, noise period (5 bits) | n | 7n/4 | 31: CPC noise periods over 17 all play as 31 |
| 11-12, envelope period (16 bits) | e | 7e/4 | 65535: CPC periods over 37449 play as 65535 |

The driver keeps a copy of all 16 registers, so that a write to either half
of a 12- or 16-bit period rescales the whole period and writes both halves.
Rounding: the CPC's middle C (period 478) becomes 837 (836.5); the error is
at most half a step of the Next's period, under 0.1% in the musical range.

**Chip and stereo.** `drv_init` sets the sound chips to AY mode (NEXTREG $06
bits 1-0 = 01; the YM2149 has a different volume curve and a finer envelope)
and ABC stereo (NEXTREG $08 bit 5 = 0): channel A left, B both, C right, as a
CPC's stereo socket. The mono settings in NEXTREG $09 are the user's, and
are left alone.

`tests/basic/sound.bas` plays a scale, a hardware envelope, noise and a
tone envelope, and checks `SQ`, `RELEASE` and `ON SQ GOSUB`; the harness
checks the AY values written. `tests/basic/tune.bas` plays a tune on two
channels kept together by rendezvous: one to listen to on the Next.

## 3c. SD card files

AMSDOS is replaced by `src/next/sddos.asm`, a background ROM in ROM 7 that
takes over the cassette jumpblock as AMSDOS does, and keeps CPC files with
AMSDOS headers on the SD card through NextZXOS's esxDOS calls. LOAD, SAVE,
RUN, CHAIN, MERGE, CAT, OPENIN/OPENOUT and `|DIR`, `|ERA`, `|REN`, `|CD`,
`|DISC`, `|TAPE` and the rest are described in [sd-card.md](sd-card.md),
with the way esxDOS is called from under the CPC firmware.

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
- the CPU speed (NEXTREG $07, as `|SLOW` and `|FAST` set it): a line has
  1824 T-states at 28MHz, 912 at 14, 456 at 7 and 228 at 3.5, and reading
  the register gives the speed in bits 5-4; the INT pulse stays 36 T-states;
- the copper (NEXTREG $60-$63): `WAIT` on a line (the horizontal position is
  ignored), `MOVE`, `HALT`, and restart every frame;
- the 8x5 keyboard, driven by a typing script (characters a Spectrum
  keyboard types with SYMBOL SHIFT included), the GRAPH and INV VIDEO
  extended keys and the NMI button;
- raster line reads;
- hardware sprites for the NEXT ROM: the sprite palette, attributes (port
  $57), 4-bit patterns ($5B, $303B), NEXTREG $15 and the $19 clip window,
  drawn over Layer 2 in screenshots (no relative sprites, mirroring or
  rotation). A `.ram` dump has, after the Layer 2 palette, the ULA and
  sprite palettes, the 128 x 5 attribute bytes, the pattern RAM and the
  sprite clip window (`runbas.py --pal`, `--spr`, `--pat`, `--nr` check
  them).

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
| `-s F:file.ram` | memory dump at frame F (all pages, the NEXTREGs, then the 256 Layer 2 palette entries, 2 bytes each) |
| `-q A,V[,F]` | stop F frames (default 10) after physical RAM byte A first holds V. Screenshots still due are taken at the end; `-s +R:file` is R frames after the trigger |
| `-Z` | stop, exit status 2, if the program crashes (code running in plain RAM, PC=0, a stray MMU page) |
| `-R` | with `-Z`: code running in CPC RAM is not a crash (programs that `CALL` machine code) |
| `-A file` | log AY register writes (`frame register value`, `frame sel v` for chip selects) |
| `-H dir` | SD card: esxDOS file calls (`RST $08` with ROM 3 in slots 0/1 and DivMMC automap on) work on the files in host folder dir; opens, renames, deletes and errors are logged to stderr (`ESX ...`). Without `-H` every call fails (no device) |
| `-d "YYYY-MM-DD hh:mm:ss"` | with `-H`: a real-time clock for `M_GETDATE`, showing that time at frame 0 and running on at 50 frames a second. Without it `M_GETDATE` says there is no clock (carry set, BC = DE = 0) |
| `-m 1` | a 1MB Next: pages 96-223 are not there (they read &FF, writes are lost). The default is a 2MB Next, pages 0-223 |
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
RAM. `tools/nexemu/screentext.py dump.ram build/locobasic.sym` prints the text
on the CPC screen. `tools/nexemu/cpcscreen.py dump.ram build/locobasic.sym out.png` draws
CPC screen memory as a CPC would show it, to compare with the Layer 2
screenshot.

`tools/nexemu/runbas.py prog.bas` types a BASIC program in, runs it and checks
the result: the program reports through &9F00 (see the script). `make
basic-tests` (also run by `make smoke`) runs the programs in `tests/basic`:

| Program | Checks |
|---------|--------|
| `gfx.bas` (MODE 0, 1, 2) | PLOT/DRAW/DRAWR/MOVE/MOVER, TEST/TESTR/XPOS/YPOS, MASK, ink modes (CHR$(23) and PLOT's 4th parameter), FILL, TAG/TAGOFF, GRAPHICS PEN/PAPER (opaque and transparent), ORIGIN, WINDOW/WINDOW SWAP, CLG, flashing INK with SPEED INK; then Layer 2 = screen memory |
| `poke.bas` | POKE and machine code (LDIR) into screen memory: Layer 2 catches up within 12 frames |
| `time.bas` | TIME and FRAME keep 300Hz/50Hz, also in a busy loop |
| `sound.bas` | SOUND, ENV (hardware envelope), ENT, noise, SQ, RELEASE, ON SQ GOSUB; AY values ×7/4 (`--ay`) |
| `tune.bas` | two channels with rendezvous |
| `disc.bas` (`-H` on a folder from `sdfixtures.py`) | OPENOUT/PRINT #9/WRITE #9, OPENIN/LINE INPUT #9/INPUT #9/EOF, SAVE/LOAD ,B (own and other address), a header written by another program, \|REN, \|ERA, DERR 146, SAVE and LOAD of the screen (then Layer 2 = screen memory), CHAIN MERGE of a &1A-padded ASCII file, SAVE ,A, \|CD and a folder in a name, CAT, \|DIR with a pattern, SAVE then CHAIN into it, CHAIN of an ASCII program |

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
