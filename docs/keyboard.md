# Keyboard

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
| INV VIDEO | TAB |
| TRUE VIDEO | CLR |
| GRAPH   | CTRL |
| CAPS LOCK | CAPS LOCK |
| EXTEND  | TAB |

## Joystick

A Kempston joystick (port $1F, NEXTREG $05 joystick 1 set to Kempston) is CPC
joystick 0: up, down, left, right, fire 1 and fire 2. With no Kempston
interface answering (bits 7-6 not zero) it is ignored.

## Not yet

- No CPC joystick 1.
- No keyboard layouts other than the default.
- The numeric keypad's function keys f0-f9 have no Next equivalent yet; CTRL
  + digit could be added if wanted.
