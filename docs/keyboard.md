# Keyboard

Created with Claude\
Guided by Brett Hallen, Dec 2026

The CPC firmware scans a 10x8 key matrix, 50 times a second, through the PPI
and the AY. On the Next, `scan_keyboard` jumps to `DRV_KBD_SCAN` instead.
That routine builds the same 10-byte matrix from the Next keyboard and hands
it back to the unchanged firmware code. Key repeat, the shift and control
tables, `KEY DEF`, `INKEY` and `JOY` all work as on a CPC.

The Next keyboard has fewer keys than a CPC's, so the mapping goes **by
meaning**: a key combination presses the CPC key that produces the same
character, or does the same job. NEXTREG $68 bit 4 is set, so the extended
keys arrive only through NEXTREG $B0/$B1 and never as their Caps/Symbol Shift
equivalents in the 8x5 matrix.

The source tables are in `src/next/driver.asm` (`drv_kmap_*`, `drv_ext_map`,
`drv_joy_map`).

## Plain keys

Letters, digits, SPACE and ENTER are the CPC keys of the same name (RETURN for
ENTER). **Caps Shift held on its own** is CPC SHIFT, so shift-clicks and
`INKEY(21)` work.

## Caps Shift (CS) + key

| Next          | CPC         |
|---------------|-------------|
| CS + letter   | SHIFT + letter (capitals) |
| CS + 1 (EDIT) | COPY |
| CS + 2        | CAPS LOCK |
| CS + 3        | CLR |
| CS + 4        | TAB |
| CS + 5/6/7/8  | cursor left/down/up/right |
| CS + 9        | TAB |
| CS + 0        | DEL |
| CS + SPACE (BREAK) | ESC |
| CS + ENTER    | SHIFT + RETURN |

## Symbol Shift (SS) + key

Gives the character printed on the Next key, by pressing the CPC key (with or
without CPC SHIFT) that types that character on a CPC.

| Next | Char | Next | Char | Next | Char |
|------|------|------|------|------|------|
| SS+Z | `:`  | SS+X | `£`  | SS+C | `?`  |
| SS+V | `/`  | SS+B | `*`  | SS+N | `,`  |
| SS+M | `.`  | SS+S | `\|` | SS+D | `\`  |
| SS+F | `{`  | SS+G | `}`  | SS+SPACE | SPACE |
| SS+R | `<`  | SS+T | `>`  | SS+Y | `[`  |
| SS+U | `]`  | SS+O | `;`  | SS+P | `"`  |
| SS+H | `^`  | SS+J | `-`  | SS+K | `+`  |
| SS+L | `=`  | SS+1 | `!`  | SS+2 | `@`  |
| SS+3 | `#`  | SS+4 | `$`  | SS+5 | `%`  |
| SS+6 | `&`  | SS+7 | `'`  | SS+8 | `(`  |
| SS+9 | `)`  | SS+0 | `_`  | SS+ENTER | RETURN |

SS+Q, SS+W and SS+E (`<=`, `<>`, `>=` on a Spectrum, which are single
keywords there), SS+A (`STOP`) and SS+I (`AT`) do nothing.

## Caps Shift + Symbol Shift + key

| Next            | CPC |
|-----------------|-----|
| CS+SS + letter  | CTRL + letter |
| CS+SS + 2/3/4/9 | CTRL + 2/3/4/9 |
| CS+SS + 5/6/7/8 | SHIFT + cursor (moves the copy cursor) |
| CS+SS + 0       | DEL |
| CS+SS + 1       | COPY |
| CS+SS + ENTER   | small ENTER |
| CS+SS + SPACE   | ESC |

## Next extended keys (NEXTREG $B0/$B1)

On a Next keyboard (or one emulated with the extra keys), these keys are read
directly:

| Next key | CPC |
|----------|-----|
| `;` `"` `,` `.` | the same characters |
| cursor keys | cursor keys |
| DELETE  | DEL |
| EDIT    | COPY |
| BREAK   | ESC |
| INV VIDEO | held: the CPC function keypad (below) |
| TRUE VIDEO | CLR |
| GRAPH   | CTRL (held, like the CPC key) |
| CAPS LOCK | CAPS LOCK |
| EXTEND  | TAB |

GRAPH is the only way to type CTRL+1, CTRL+5-8, CTRL+0 and CTRL+cursor (the
editor's jump to line start/end), because those CS+SS combinations are used
for COPY, the copy cursor and DEL.

## INV VIDEO: the CPC function keypad

Hold **INV VIDEO** to reach the CPC's numeric keypad:

| Next (INV VIDEO held)    | CPC |
|--------------------------|-----|
| 0 - 9                    | f0 - f9 |
| M, SS+M or the extra `.` key | keypad `.` (f.) |
| ENTER                    | small ENTER |
| CS + any of the above    | SHIFT + that key |
| CS+SS + any of the above | CTRL + that key |

Other keys on the 8x5 matrix do nothing while INV VIDEO is held. The f-keys send
their CPC expansion tokens, so `KEY 0,"..."` to `KEY 9,"..."`, `KEY 10` (f.)
and `KEY 11` (small ENTER) define them as on a CPC; by default they type the
digit, `.`, and RETURN. INV VIDEO is NEXTREG $B1 bit 4 (`drv_kmap_fn`,
`drv_ext_map_fn`).

INV VIDEO is a key of its own on the Next keyboard (membrane column 6, row
2, in the core's `membrane.vhd`), not wired through the 8x5 matrix. With
NEXTREG $68 bit 4 set, as `drv_init` does, the core also stops entering it
there as Caps Shift + 4, so INV VIDEO + 4 is not mistaken for Caps Shift + 4
(TAB here). The core reserves no INV VIDEO combinations for itself. On a PS/2
keyboard, INV VIDEO is whatever key the keymap gives it.

### Why not the NMI button

The Sinclair QL core uses NMI + digit for its function keys, but the Next
core does not let a program see that. While the NMI (M1) button is held, the
core's `emu_fnkeys.vhd` takes over the membrane: the program reads no keys at
all, and NMI + 1..0 become the core's own F1..F10 (NMI + 1 resets the
machine, NMI + 4 is a soft reset, NMI + 8 changes CPU speed, NMI + 9 / 0 are
the Multiface / divMMC NMIs).

### NMI and DRIVE buttons

From the Next core's register list,
[`cores/zxnext/nextreg.txt`](https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA/-/raw/master/cores/zxnext/nextreg.txt):
**NEXTREG $06** (Peripheral 2) bit 4 enables the divMMC NMI by the DRIVE
button and bit 3 the Multiface NMI by the M1 (NMI) button (both 0 after a
hard reset). `drv_init` clears both, so the buttons cannot page NextZXOS's
NMI menu in over the running firmware, and keeps the value it found in
`drv_nr06_save`. Nothing returns to NextZXOS today (the program leaves only by
a reset), so nothing restores it yet; an exit path should write it back. The
core's own NMI + digit hotkeys above still work.

## Joystick

A Kempston joystick (port $1F, NEXTREG $05 joystick 1 set to Kempston) is CPC
joystick 0: up, down, left, right, fire 1 and fire 2. With no Kempston
interface answering (bits 7-6 not zero) it is ignored.

## Not yet

- No CPC joystick 1.
- No keyboard layouts other than the default.
- The INV VIDEO keypad layer is tested only in `nexemu`
  (`make smoke`, build/smoke-fkeys.png), not yet on a real Next.
