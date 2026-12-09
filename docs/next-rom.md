# The NEXT ROM: commands for the Next

Created with Claude\
Guided by Brett Hallen, Dec 2026

`src/next/nextrom.asm` is a CPC background ROM, upper ROM 6, for commands
that use the Next's own hardware. A CPC program never sees it unless it
uses one of its `|` commands, so everything Locomotive BASIC does stays as
it was. New Next commands go here, not in the SD card DOS (ROM 7, which
only does what AMSDOS did, plus `|CD`).

## Commands

| Command | Does |
|---------|------|
| `\|TURBO,n` | CPU speed *n*: 0 = 3.5MHz, 1 = 7MHz, 2 = 14MHz, 3 = 28MHz (the NEXTREG $07 values, as BBC BASIC for the Next's `*TURBO`) |
| `\|TURBO` | says the speed: `Speed is 28MHz` |
| `\|FAST` | 28MHz, the start-up speed (`\|TURBO,3`) |
| `\|SLOW` | 7MHz, about the speed of a CPC (`\|TURBO,1`) |
| `\|TIME` | prints the real-time clock's date and time: `Mon 07 Dec 2026 22:15:30` |
| `\|DATE` | prints the date: `Mon 07 Dec 2026` |
| `\|TIME,@h%,@m%,@s%` | the time into three integer variables |
| `\|DATE,@d%,@mo%,@y%` | the date into three integer variables (month 1-12, year as 2026) |
| `\|TIMES,@t$` | `"22:15:30"` into the first 8 characters of `t$` |
| `\|PALETTE,i,&GRB` | as the CPC Plus: colour *i* from 4096 (0-15 pens, 16 border, 17-31 sprite pens 1-15) |
| `\|PALETTE,i,&GRB,&GRB2` | the same, flashing between the two at `SPEED INK`'s rate |
| `\|SPRDEF,n,addr` | sprite *n* (0-127) from 256 bytes at *addr*: one pixel (pen 0-15) a byte, 16 a row |
| `\|SPRLOAD,"file",n[,count]` | the same from a file, into sprites *n*, *n*+1, ... |
| `\|SPRITE,n,x,y[,mag]` | show sprite *n* at *x* (MODE 2 pixels), *y* (lines) from the picture's top left; *mag* as the Plus |
| `\|SPRCLEAR` | hide every sprite |
| `\|SPRHIT,a,b,@r%` | `r%` = -1 if sprites *a* and *b* overlap, else 0 |
| `\|VER` | the start-up banner again, with the firmware's credit |

Setting the speed typed at `Ready` says `Speed now 28MHz` (or 3.5, 7,
14MHz). From a program it prints nothing, so the program's screen is left
alone. `\|TURBO` with no parameter always answers, in a program too.

`\|TURBO` with a number other than 0-3, or with more than one parameter,
gives BASIC's own **Improper argument** (error 5), which `ON ERROR GOTO`
can catch. The ROM raises it by jumping (`KL FAR PCHL`) to BASIC 1.1's
`Error_Improper_Argument` at &CB4D, which resets BASIC's stack, so nothing
is left behind; `main.asm` checks the ROM has `LD A,5` there. (The SD card
DOS's commands report like AMSDOS instead: a message such as "Bad command"
and on with the program.) `\|FAST` and `\|SLOW` ignore parameters.

**Direct mode or a program?** BASIC 1.1 keeps the address of the line it is
running at **&AE1D** (`address_of_line_number_LB_of_line_of_cur` in the
BASIC source; `get current line address` reads it, and it is what puts
"in 10" after an error message). It is 0 in direct mode: a line typed at
`Ready` has no line of its own. The command checks it after setting the
speed. `main.asm` asserts that the BASIC ROM it is built with reads the
variable there (`LD HL,(&AE1D)` at &DEB1).

**What the speed changes.** Only how fast programs run. The 300Hz tick,
TIME, `EVERY`/`AFTER`, `FRAME`, `SOUND` durations and pitches and the
keyboard come from the video timing and the AY clock, not the CPU, and are
the same at every speed (`tests/basic/speed.bas`).

A CPC reset (`CALL 0`, or CTRL+SHIFT+ESC) goes back to
28MHz: `nx_hw_init` sets NEXTREG $07 on every CPC start-up, as on the first.

**Why 7MHz and not 3.5MHz?** A CPC runs its Z80 at an effective 3.3MHz or
so, but the Next at 3.5MHz is slower than that: it does work a CPC's
hardware does for free. Measured in nexemu:

| `\|SLOW` vs `\|FAST` | 3.5MHz | 7MHz (`\|SLOW`) | 14MHz | 28MHz (`\|FAST`) |
|----------------------|--------|------|-------|-------|
| `FOR k=1 TO 1000:NEXT` | 1.7 s  | 0.7 s | 0.32 s | 0.15 s |
| 100 lines printed in MODE 2 (scrolling) | about 12 s | about 5.9 s | 3.2 s | 1.7 s |

(A CPC 6128 takes about 1.1 s for the `FOR` loop.) The costs:

- the 300Hz interrupt work: counting ticks from the raster, the keyboard
  scan of the Next keyboard, the screen check (`drv_sync`) and the driver
  calls' paging take roughly a quarter of the CPU at 3.5MHz, an eighth at
  7MHz and a few percent at 28MHz;
- every firmware call pages ROMs through the RAM shim (NEXTREGs) rather
  than one `OUT`;
- every screen write is drawn again on Layer 2 by the CPU, and a scroll
  redraws a character row: about 134,000 T-states with interrupts off.
  That is nearly a frame at 7MHz, so **TIME can lose a tick or two while
  the screen scrolls at 7MHz** (about 3% of them in a MODE 2 program that
  prints continuously; none in MODE 0 or 1 in the same test), and sound
  slows with it. At 3.5MHz it would be nearly two frames and a sixth of the
  ticks. At 28MHz nothing is lost.

So with `|SLOW` calculations run at about CPC speed and printing is
somewhat slower; it is for programs that are too fast at 28MHz (games
written for a CPC's speed), not an exact CPC.

## The real-time clock

`|TIME`, `|DATE` and `|TIMES` read the Next's RTC with the esxDOS call
`M_GETDATE` ($8E), made through the SD card DOS's own esxDOS caller: the
NEXT ROM calls the DOS's `dos_getdate` with `KL FAR PCHL` (ROM 7), which
pages the Next's ROM in for `RST $08` as every file command does. The call
gives the date and time in MS-DOS's packed form (BC: year-1980, month,
day; DE: hours, minutes, seconds/2) and, on NextZXOS, the seconds whole in
H, which are used when they are valid (0-59). The weekday is worked out
(the years 1980-2099 the format holds; 2100, not a leap year, is not
handled).

**No clock** (no RTC fitted or not set: the call returns carry, or a month
or day of 0): `|TIME` and `|DATE` print `No clock`, the variable forms set
every variable to 0 and `|TIMES` writes `00:00:00`. A program can test
`y%=0`.

**`|TIMES`, not `|TIME$`.** BASIC reads a bar command's name as letters,
digits and `.` only (`test_if_letter_period_or_digit`), so `|TIME$` would be
`|TIME` followed by a stray `$` (Syntax error). `@t$` passes the address of
the string's descriptor (length, address); the command writes into the
string's own characters (an RSX cannot make a new string), so the string
must already be 8 characters or more: `t$=SPACE$(8)`. A string
assigned from a literal in the program (`t$="        "`) points into the
program text, which would then be changed. Shorter than 8: Improper
argument and nothing written.

**Only the count is checked.** An RSX gets each `@` parameter as a bare
address, with nothing to say what the variable is, so `|TIME,@h,@m,@s` with
real variables writes 2 bytes into each 5-byte real (nonsense values) and
`|TIME,1,2,3` writes to addresses 1, 2 and 3. Use integer variables, and
give them a value first: BASIC gives Improper argument for `@` of a
variable it has not met. The wrong number of parameters gives Improper
argument (error 5).

**File dates.** Not done here: NextZXOS stamps a file it writes with the
RTC's date and time itself, so files saved from BASIC on a Next with a set
clock already have the right date. (`|DIR` does not show dates, as AMSDOS's
`CAT` did not.)

In nexemu, `-d "YYYY-MM-DD hh:mm:ss"` (with `-H`) gives the RTC that time
at the first frame, running on at 50 frames a second; without `-d` there is
no clock. `tests/basic/clock.bas` runs both ways.

## CPC Plus colours: |PALETTE

The Plus's ASIC gives each pen, the border and the 15 sprite pens a 12-bit
colour, `&0GRB` (4 bits each of green, red and blue: `&F00` green, `&0F0`
red, `&00F` blue, `&FFF` white), in place of the CPC's 27. `|PALETTE`
takes the same numbers in the ASIC's order: 0-15 the pens, 16 the border,
17-31 sprite pens 1-15 (sprite pen 0 is always transparent). The Next's
palettes are 9-bit, so each channel keeps its top 3 bits: `&123` shows as
`&022`. A colour number over 31, a colour over `&FFF` or the wrong number
of parameters: Improper argument.

A second colour makes the pen flash, as `INK` with two colours does, and
in step with it (`SPEED INK` sets the rate). `INK` on a pen (or `BORDER`)
gives it back to the CPC colours; so does a reset. While `|PALETTE` has a
pen, the firmware's ink flashing leaves it alone. `INK` itself still takes
only the CPC's 27 colours. (The firmware's `SCR GET INK` still gives the
pen's CPC colour: nothing in BASIC reads colours back.)

The sprite pens start as the CPC's start-up inks for pens 1-15, so a sprite
drawn with pens 1-15 looks as the same pens do on the screen at start-up.

How: the driver keeps the colours (`drv_pl_a`/`drv_pl_b`, one per flash
phase, as Next 9-bit pairs) and a bit for each colour it has. `DRV SET
COLOUR` (one pen) skips a pen whose bit is set; `DRV SET INKS`, which the
firmware's ink-flash event calls at each change of phase, tells the phase
from which ink table it is given (the second is &B7E5) and then writes the
`|PALETTE` colours for that phase. `SCR SET INK` and `SCR SET BORDER` clear
the bit (`nx_ink_release`), and the firmware then sets its own colour at the
next frame as usual. The NEXT ROM reaches the driver with a `LOW JUMP`
(`RST 1`) to `nx_d_next` in the lower ROM.

## CPC Plus sprites: |SPRDEF, |SPRITE

The Plus has 16 hardware sprites of 16 x 16 pixels, each pixel a pen 0-15
(0 see-through, 1-15 the sprite pens `|PALETTE` 17-31 sets). Here they are
the Next's hardware sprites, and there are 128: 0-15 are the Plus's, 16-127
work the same. Sprite *n* always shows pattern *n* (128 4-bit patterns fill
the Next's 16K pattern memory).

**Defining.** `|SPRDEF,n,addr` takes the Plus's layout: 256 bytes, a byte a
pixel with the pen in its low 4 bits, 16 bytes a row, the top row first, as
a Plus program writes them to the ASIC's sprite memory. The address can be
anywhere in RAM. `|SPRLOAD,"file",n,count` reads the same from the SD card:
`count` sprites (default 1) of 256 bytes each, into *n*, *n*+1, ... The
file can be one saved with `SAVE "BALLS.SPR",B,&9000,256*count` (or one
with no header); a short file fills what it has. A missing file is reported
by the DOS ("BALLS.SPR not found"), as `LOAD` does, and is not an error.

**Showing.** `|SPRITE,n,x,y,mag` uses the Plus's numbers: *x* in MODE 2
pixels (0-639 across the picture), *y* in lines (0-199 down), both from
the top-left corner of the CPC picture and both signed, so a sprite can
slide in from any edge. *mag* is the Plus's magnification byte: X in bits
3-2, Y in bits 1-0, each 0 = not shown, 1 = x1, 2 = x2, 3 = x4; 5 is
normal size, 0 hides. Without *mag* the sprite keeps its last one (normal
size if it had none). Sprites start hidden.

The Next's sprite pixels are twice as wide as a MODE 2 pixel (the screen
is 320 sprite pixels across), so a Plus x1 sprite (16 MODE 2 pixels) can
only be shown 32 wide:

| Plus *mag* | X x1 | X x2 | X x4 | Y x1 | Y x2 | Y x4 |
|------------|------|------|------|------|------|------|
| Next | x1 (twice the Plus's width) | x1 | x2 | x1 | x2 | x4 |

So x2 and x4 across are as on the Plus, x1 is twice as wide. A sprite's
position is rounded to an even MODE 2 pixel.

**Where.** The Next's sprite coordinates share Layer 2's 320 x 256 space
(in the 640 x 256 mode the CPC picture uses), and the picture is Layer 2
lines 28-227. So Next X = *x*/2 and Next Y = 28 + *y*. There is no 32-pixel
border offset: that applies to sprites over the 256 x 192 ULA screen.

**Layers and clipping.** NEXTREG $15 = %01100011: sprites on, over Layer 2
(and Layer 2 over the ULA, as before), sprite 0 in front of sprite 1 and so
on (the Plus's order), clipped to the CPC picture (NEXTREG $19: X 0-159,
doubled, Y 28-227) since on a Plus the border is in front of the sprites.
A sprite well off the picture (Next X outside -64..319 or Y outside
-64..255) is hidden rather than given to the hardware, whose 9-bit
coordinates would wrap it round to the other side.

`MODE`, `CLS`, scrolling and `INK` do not touch sprites: they are a layer
of their own. A reset (or another `KL ROM WALK`) hides them all.

**Collisions.** `|SPRHIT,a,b,@r%` sets `r%` to -1 if sprites *a* and *b* are
both shown and their boxes overlap (the 16 x 16 square at its size on the
Next, so transparent corners count), else 0. The Plus has no collision
detection in hardware; nor does this use the Next's (which flags only
that some sprites touched). `r%` must exist first (`r%=0`): BASIC gives
Improper argument for `@` of a variable it has not met.

Errors: a sprite number over 127, *mag* over 15, a count of 0 or one going
past 127, or the wrong number of parameters: Improper argument.

How: the NEXT ROM writes the Next's sprite ports itself (`$303B` select,
`$57` attributes, `$5B` patterns); the interrupt handler never uses them.
It keeps each sprite's *mag*, *x*, *y* (`spr_tab`, 5 bytes each) for
`|SPRHIT` and for `|SPRITE` without *mag*. `|SPRDEF` reads the bytes with
`RAM LAM` (`RST 4`), so RAM under the ROMs works too, and packs two pixels a
byte (left one high); `|SPRLOAD` uses `CAS IN OPEN`/`CAS IN CHAR`, so the SD
card DOS finds and reads the file.

Speed: each `|` command costs about half a millisecond at 28MHz (BASIC
looks the name up in every ROM's table each time), `|SPRDEF` about 1ms
for data in &4000-&BEFF (read directly) and about 4ms elsewhere (read with
`RAM LAM`). `examples/CPCMAN.BAS`, a maze game, moves four sprites and
animates them every 2 frames at 28MHz; at 7MHz BASIC is too slow for it
and it plays slower.

Not done: the Plus's raster interrupts, split screen, soft scroll and DMA
sound; and writing to the ASIC's registers (&4000-&7FFF with the ASIC
paged in) does nothing: a Plus program has to use these commands.

## The start-up banner and |VER

The CPC6128's banner (Amstrad's name and copyright, then BASIC's ` BASIC
1.1`) is replaced by the Next's, which this ROM prints:

     ZX Spectrum Next  Locomotive BASIC 1.1

     ©1985 Amstrad Consumer Electronics plc
              and Locomotive Software Ltd.

     Next port v0.1   28MHz   2048K

    Ready

- The text and the version are in [src/next/banner.asm](../src/next/banner.asm),
  with markers for the version, the speed now (NEXTREG $07 bits 5-4, read
  with interrupts off) and the memory, and one marking the line only
  `|VER` prints (` Firmware ©1985 Amstrad plc`). © is CPC character 164.
  Keep lines to 39 characters: at start-up the screen is MODE 1.
- The firmware's `display_boot_message` returns at once under `NEXT`.
  BASIC's sign-on text at &C033 is cut to nothing in the .NEX's copy of
  BASIC (`src/main.asm`: an `ORG`/`defb 0` over the `INCBIN`, after
  `ASSERT`s that the bytes there are BASIC 1.1's ` BASIC 1.1`,10,10,0 and
  that &C016 loads that address; another ROM image fails the build). The
  ROM file is not touched, so `make verify` still matches it.
- `KL ROM WALK`, which BASIC calls before its sign-on, runs this ROM's
  init; the first time (when it logs its commands) it prints the banner
  from column 1, line 2, as the CPC's starts. BASIC then prints `Ready`.
- `|VER` prints the same text with the `|VER`-only line, a word at a time:
  a word that would reach the window's last column starts a new line, so
  in MODE 0 (20 columns) the lines break between words.
- **Memory.** No register says how much memory the Next has, so the init
  maps page 223 into slot 3 and page 95 into slot 2 (interrupts off),
  writes &A5 then &5A to page 223 and checks it keeps them while page 95
  (where a 1MB Next could wrap to) stays 0. If so it is a 2MB Next (2048K),
  if not 1MB (1024K). Both bytes and both slots are put back. nexemu is a
  2MB Next; `-m 1` makes it a 1MB one (pages 96-223 read &FF).

## How it works

**ROM 6.** Pages 58-59 (`NX_PG_NEXT`). The RAM shim's ROM select
(`nx_rom_sel_s`) maps ROM 6 there, ROM 7 to the DOS and every other number
to BASIC. `KL ROM WALK` (BASIC at start-up) goes from ROM 15 down, so it
initialises the DOS, then this ROM.

**No memory taken.** A background ROM's init normally returns carry true
and the kernel then takes 4 bytes below HIMEM for the ROM's entry in its
command chain. This init instead calls `KL LOG EXT` itself, with its 4-byte
block in the RAM shim (`NX_NEXT_RSX`, &ABFC-&ABFF), and returns carry false.
HIMEM after a reset is unchanged at **43643**. Logging the same block twice
would make the command chain a loop, so the init first walks the chain
(&B8D3) and logs only if the block is not in it (a program can call
`KL ROM WALK` again).

**The speed.** `|FAST` and `|SLOW` write NEXTREG $07 (3 = 28MHz, 1 =
7MHz). The driver reads it back (bits 5-4: the speed now) on every frame
to size its screen check:

- at 28MHz `drv_sync` compares 128 bytes a tick (512 after a difference);
- below 28MHz it runs on the frame tick only, with six ticks' worth halved
  for each halving of the speed (7MHz: 192 or 768 bytes a frame; 3.5MHz:
  96 or 384), so it keeps the same share of the CPU. A `POKE` to the screen
  takes up to about 1.7 s to show at 7MHz rather than 0.4 s.

`|SLOW` was first 3.5MHz. Making that work needed three fixes elsewhere,
which also help at 7 and 28MHz (see [firmware-port.md](firmware-port.md#2b-interrupts)):

- `FRAME` hung: it waited for a 24-line window after the frame tick, and at
  3.5MHz the frame tick's own work lasts longer than that. The window is
  now "the frame tick has been handled and the second tick after it has not
  come" (`nx_int_next` is 1 or 2).
- The raster read (`nx_raster`) could read line 256 as 0 when the line
  changed between its two reads, and the tick count then took one interrupt
  for a whole frame: TIME ran about 5% fast at 3.5MHz.
- `MC SET INKS` (every ink flash, five times a second) made 17 driver calls,
  most of a tick at 3.5MHz, and a `FRAME` loop missed every flash frame. It
  is now one call (`DRV_SET_INKS`).

## Adding a command

Add a `jp` after the existing ones and its name (last letter + &80) in
`next_names`, in the same order. The command gets the usual RSX entry: A =
number of parameters, IX = the parameters (last one first). Variables can go
in the ROM's own pages (they are RAM). Keep the table's first name, `NEXT`,
which is the ROM's own (the init entry).

Ideas for later commands (none done): Layer 2 effects, the second and
third AY chips.
