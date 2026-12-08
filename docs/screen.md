# Screen design

Created with Claude\
Guided by Brett Hallen, Dec 2026

## The choice: mirror, not replace

The brief suggested replacing the firmware's low-level screen (SCR) routines
so that they draw straight into Layer 2. I went a different way. **CPC screen
memory stays where it is, and the SCR code is untouched.** Every byte the
firmware writes to the screen is also converted into Layer 2.

Why:

- **Programs keep working.** Many CPC programs read and write screen memory
  directly. They PEEK and POKE &C000-&FFFF, and their machine code calls
  `SCR NEXT LINE` and then writes bytes itself. If screen memory moved to Layer
  2, all of that would silently break. With mirroring, the CPC screen memory
  is still the real thing.
- **The firmware stays the firmware.** SCR, TXT and GRA remain byte-for-byte
  the original logic, apart from a handful of one-line hooks. That keeps to
  the "keep its jumpblocks and logic" approach.
- **Cost.** About one conversion per screen byte written. At 28MHz that costs
  less than the CPC's own drawing does at 4MHz.

What the hooks do not cover, a program that writes screen memory itself
(`POKE`, machine code), is caught by a background resync: see
[Writes the firmware does not make](#writes-the-firmware-does-not-make).

## Layer 2 format

- 640x256, 4 bits per pixel (NEXTREG $70 = %0010_0000), 16K banks 8-12.
- Memory is column-major: 8K page *p* holds 64 pixel columns.
- One CPC screen byte becomes **four Layer 2 bytes in one column**, one per
  256-byte step. In mode 2 that is 8 pixels shown 1:1; in mode 1, 4 pixels
  doubled; in mode 0, 2 pixels quadrupled.
- So a CPC character cell (8 lines) is 8 Layer 2 lines tall and the whole
  CPC picture is 640x200, centred vertically at Layer 2 lines 28-227. The
  clip window hides the rest.
- The CPC pixel encodings are converted by 256-entry tables in the driver
  page ($3000-$3FFF, one set of four tables per mode). A byte converts by 4
  lookups.

The **border** is the ULA border, not Layer 2. Above and below the clip
window the ULA shows through, and its border colour is ULA palette entry 16,
set to the CPC border colour. That palette is 9-bit, so the border matches
the pens exactly. (The 8-bit fallback colour, NEXTREG $4A, cannot do the
CPC's half-intensity blue.)

## Colours

The 27 CPC colours map to Next 9-bit RGB using levels **0, 4, 7** for the CPC's
0%, 50% and 100%. Pens 0-15 are Layer 2 palette entries 0-15.

`MC_SET_INKS` (called from the frame flyback for flashing inks) goes to
`DRV_SET_COLOUR` instead of the Gate Array. Transparency (NEXTREG $14) is
$25, a colour no CPC ink produces.

## Address conversion

The CPC screen is 16K at `base` (&C000 normally). Each pixel line *l* (0-7)
of the character rows is a 2K block, and the CRTC start offset rolls the
picture around within each block:

```
p   = address & &7FF                ; position within the line block
l   = (address >> 11) & 7           ; pixel line within the character row
q   = (p - offset) & &7FF           ; q >= 2000 is not displayed
row = q / 80,  col = q % 80         ; via the div5 table
L2 line   = 28 + row*8 + l + scroll ; scroll = Layer 2 Y offset (see below)
L2 page   = 16 + col / 8
L2 window = &E000 + (col & 7) * 1024 + L2 line   ; then +256, +512, +768
```

`drv_mirror_run` converts the first byte of each run once and then steps
through Layer 2: +4 window pages per byte, and the next 8K page every 8
columns. It splits runs at the end of a display row and at the 2K wrap.

## Hooks in the firmware

| Firmware routine              | Hook | Driver entry |
|-------------------------------|------|--------------|
| `SCR PIXELS` (all 4 write modes) | the final `RET` becomes `JP nx_d_mirror_byte` | `DRV_MIRROR_BYTE` |
| `SCR FLOOD BOX` (per line)    | after each line's fill | `DRV_MIRROR_RUN` |
| `SCR CHAR INVERT` (cursor)    | after each line | `DRV_MIRROR_RUN` |
| `SCR SW ROLL`                 | after each line copied | `DRV_MIRROR_RUN` |
| `SCR HW ROLL` → `MC SCREEN OFFSET` | `JP nx_d_set_offset` | `DRV_SET_OFFSET` |
| `SCR MODE CLEAR`              | after the clear | `DRV_MODE_CLEAR` (clears Layer 2 directly) |
| `MC SET MODE`                 | after the Gate Array write | `DRV_MODE_CHECK` (redraw at the next frame if the mode changed) |
| `MC SET INKS`                 | per pen | `DRV_SET_COLOUR` |
| `GRA FILL` (6128 `FILL`)      | its two direct screen writes call `nx_fill_put` | `DRV_MIRROR_BYTE` |

Character output (`SCR WRITE CHAR`) and graphics (`GRA LINE`, `PLOT`) all
end up in `SCR PIXELS` or `SCR FLOOD BOX`, so they need no hooks of their
own. `FILL` was the exception: it writes the screen bytes itself, so before
the `nx_fill_put` hook a filled area appeared in CPC memory but not on the
Next (found by `tests/basic/gfx.bas`).

## Hardware scrolling

`SCR HW ROLL` moves the CRTC offset by one character row (±80 bytes) and then
clears the exposed row. On the Next:

- **±80**: the Layer 2 Y offset (NEXTREG $17) moves by ±8 lines. Only the newly
  exposed row is redrawn from CPC memory (640 bytes). The firmware's clear of
  that row is mirrored as usual.
- **Any other change** (a direct `MC SCREEN OFFSET` call, or a screen base
  change to &4000): full redraw.

## Timing

Mirroring runs with interrupts disabled (inside `nx_drv`). Most calls are
short: a character is 8 runs of 1-2 bytes. The longest common one is the
hardware scroll, about 134,000 T-states at 28MHz. That is slightly more than
the 300Hz interval, so a tick in about every scroll can be lost. See
[interrupts](firmware-port.md#2b-interrupts) for how the 300Hz chain is kept
intact anyway. At 7MHz (`|SLOW`) the same scroll lasts nearly a frame with
interrupts off, so TIME (and sound) can lose a tick or two per scroll there
(3.5MHz would lose about a frame): see [next-rom.md](next-rom.md).

## Writes the firmware does not make

`POKE &C000,255`, or machine code drawing sprites, changes CPC screen memory
without going through a hook. The Next cannot trap memory writes, and
converting all 16K every frame would cost about three frames of CPU time. So
the driver keeps a **shadow**: pages 56-57 hold, for each byte of the
displayed 16K, the value Layer 2 was last drawn from. Every hook updates it
as it draws (`drv_shadow_put`, `drv_shadow_copy`), and a mode clear clears
it.

On every 300Hz tick, `drv_sync` (from `DRV_FRAME`) compares the next chunk
of screen memory with the shadow and redraws the bytes that differ:

| | Bytes per tick | Whole screen | CPU (of 28MHz) |
|-|----------------|--------------|----------------|
| Normally | 128 | about 0.43 s | about 4% |
| For 0.5 s after a difference | 512 | about 0.11 s | about 15% |
| Redraws per tick, at most | 24 | | |

The compare is about 34 T-states a byte, so even the fast rate adds only
about 17,000 T-states to a tick (one sixth of the interval between ticks),
and no ticks are lost. Firmware drawing speed is unchanged: the hooks only
gain a shadow write (a `NEXTREG` and a store per byte, an `LDIR` per run).

Trade-off: a `POKE` shows up after up to 0.4 s, not at once, and a stream
of pokes (a program drawing with `POKE`, or a machine code game) updates the
display about 9 times a second rather than 50. Programs that draw through the
firmware (`PRINT`, `PLOT`, `DRAW`, `FILL`, `SCR` calls) are not affected:
they are drawn at once. The redraw reads the 16K the CRTC shows (bank 1 or
3), whatever RAM configuration is selected.

Below 28MHz (`|SLOW`) the check runs on the frame tick only, with six ticks'
worth, and the amounts halve with each halving of the speed, so it keeps
the same share of the CPU: at 7MHz (`|SLOW`) 192 bytes a frame (768 after
a difference) and a whole screen in about 1.7 s.

The rates are `SYNC_SLOW`, `SYNC_FAST`, `SYNC_HOT` and `SYNC_MAXDIFF` in
`src/next/driver.asm`. `tests/basic/poke.bas` checks the catch-up.

### BASIC's POKE

`POKE` runs with BASIC paged in at &C000. A CPC writes "under" the ROM into
RAM; the Next has no such thing for &C000-&FFFF, so `POKE &C000,x` wrote into
the copy of BASIC itself and corrupted it (a `Syntax error` a few pokes
later). The copy of BASIC in Next memory has one change (`src/main.asm`; the
ROM file is untouched): POKE's call to evaluate its value becomes a jump to
`nx_basic_poke` in the RAM shim, which evaluates it the same way and writes
it with `KL LDIR`, which turns the ROMs off. Machine code started with
`CALL` already runs with both ROMs off, as on a CPC.
