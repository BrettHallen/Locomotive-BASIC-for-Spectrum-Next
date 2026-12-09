# Locomotive BASIC for the ZX Spectrum Next: Addendum

Created with Claude\
Guided by Brett Hallen, Dec 2026

To use with the Amstrad CPC6128 User Instructions. The CPC manual describes
the BASIC, and everything in it works the same here unless this addendum
says otherwise. This addendum covers what is different on the Next: the
keyboard, the screen, speed and sound, files on the SD card, and the new
`|` commands for the Next's hardware.

A printable reference card of the `|` commands is in
[LOCOBAS-RSX-Reference.pdf](LOCOBAS-RSX-Reference.pdf).

## 1. Introduction

### What it is

This is Amstrad CPC6128 Locomotive BASIC 1.1 and its firmware, running
natively on the ZX Spectrum Next. Programs see a CPC6128: the same BASIC,
the same screen modes, colours, sound and keyboard. Files are kept on the
SD card instead of floppy discs.

It is not a CPC emulator; the Next's Amstrad CPC core does that job. It is
Locomotive BASIC on the Next, for a bit of nostalgic fun. It runs BASIC
programs. CPC games and machine code programs mostly drive the CPC's
hardware directly, so they will not work.

### Installing

1. Copy the `LOCOBAS` folder to the root of the SD card. You should then
   have `/LOCOBAS/LOCOBASIC.NEX`. The folder also holds `README.TXT`, this
   addendum as `ADDENDUM.TXT`, and the `EXAMPLES` folder.
2. In the NextZXOS Browser, open `LOCOBAS` and choose `LOCOBASIC.NEX`.
3. The start-up banner and `Ready` appear. Type BASIC as on a CPC.

The banner takes the place of the CPC6128's:

     ZX Spectrum Next  Locomotive BASIC 1.1

     ©1985 Amstrad Consumer Electronics plc
              and Locomotive Software Ltd.

     Next port v0.1   28MHz   1024K

    Ready

The last line gives the version of this port, the CPU speed and the Next's
memory (1024K or 2048K). |VER (section 4) shows it again.

To leave, reset the Next. There is no way back to NextZXOS without a reset.

The Amstrad ROMs are not part of the project. To build `LOCOBAS` yourself,
put your own copy of the CPC6128's BASIC 1.1 ROM (`basic11.rom`, 16384
bytes) in the project's `roms` folder, install sjasmplus, and type:

    make            build build/locobasic.nex
    make sd         build build/sd/LOCOBAS, the folder for the SD card

## 2. Differences from a CPC6128

### The keyboard

The Next has fewer keys than a CPC, so keys are mapped by meaning: a key
combination presses the CPC key that types the same character, or does the
same job.

Letters, digits, SPACE and ENTER are the CPC keys of the same name. CAPS
SHIFT held on its own is the CPC's SHIFT. SYMBOL SHIFT with a key types the
character printed on that key (`"` is SYMBOL SHIFT + P, `|` is SYMBOL SHIFT
+ S).

| Next keys                        | CPC key                          |
|----------------------------------|----------------------------------|
| CAPS SHIFT + SPACE (BREAK)       | ESC (twice stops a program)      |
| CAPS SHIFT + 1 (EDIT)            | COPY                             |
| CAPS SHIFT + 2                   | CAPS LOCK                        |
| CAPS SHIFT + 3                   | CLR                              |
| CAPS SHIFT + 4 or 9              | TAB                              |
| CAPS SHIFT + 5, 6, 7, 8          | cursor left, down, up, right     |
| CAPS SHIFT + 0                   | DEL                              |
| CAPS SHIFT + SYMBOL SHIFT + key  | CTRL + key                       |
| CAPS SHIFT + SYMBOL SHIFT + 5-8  | SHIFT + cursor (copy cursor)     |
| CAPS SHIFT + SYMBOL SHIFT + 1    | COPY                             |
| CAPS SHIFT + SYMBOL SHIFT + 0    | DEL                              |
| CAPS SHIFT + SYMBOL SHIFT + ENTER | the small ENTER key             |

The Next keyboard's extra keys:

| Next key                     | CPC key                              |
|------------------------------|--------------------------------------|
| INV VIDEO held + 0 to 9      | function keys f0 to f9               |
| INV VIDEO held + M or .      | keypad `.` (f.)                      |
| INV VIDEO held + ENTER       | the small ENTER key                  |
| GRAPH (held)                 | CTRL                                 |
| EXTEND                       | TAB                                  |
| TRUE VIDEO                   | CLR                                  |
| EDIT                         | COPY                                 |
| DELETE                       | DEL                                  |
| BREAK                        | ESC                                  |
| CAPS LOCK                    | CAPS LOCK                            |
| cursor keys                  | cursor keys                          |

With INV VIDEO held, CAPS SHIFT adds the CPC's SHIFT and CAPS SHIFT +
SYMBOL SHIFT adds CTRL. The function keys are defined with `KEY` as on a
CPC: `KEY 1,"LIST"+CHR$(13)` makes INV VIDEO + 1 type LIST and ENTER.
GRAPH is the only way to get CTRL with 1, 5 to 8, 0 and the cursor keys,
because CAPS SHIFT + SYMBOL SHIFT with those keys is used for COPY, the
copy cursor and DEL.

SYMBOL SHIFT with Q, W, E, A and I does nothing; on a Spectrum these keys
give `<=`, `<>`, `>=`, STOP and AT.

The NMI and DRIVE buttons do nothing in Locomotive BASIC. Holding NMI still
gives the Next's own NMI + key functions, such as NMI + 1 to reset.

A Kempston joystick is CPC joystick 0, read with `JOY(0)`, with fire 1 and
fire 2. There is no joystick 1.

`INKEY(n)` uses the CPC's key numbers (CPC manual, the key numbers
diagram). Each Next key combination above presses the CPC key it stands
for, so `INKEY(0)` is cursor up whether it comes from CAPS SHIFT + 7 or the
cursor key.

### The screen

The CPC screen is shown on the Next's Layer 2. MODE 0, 1 and 2, the 27
colours, flashing inks, windows and graphics all work as on a CPC. The
screen memory at &C000-&FFFF is still there, so `PEEK` and `POKE` to the
screen work. The CPC picture (640 x 200 in MODE 2) sits in the middle of
the Next's 256 lines, with the border above and below.

The firmware's own drawing shows at once. A `POKE` to the screen, or
machine code writing to it, is found by a check that runs in the
background. It shows after up to about 0.4 seconds at 28MHz, or about 1.7
seconds at 7MHz.

The 27 CPC colours use the Next's levels 0, 4 and 7 (of 7) for the CPC's
off, half and full.

### Memory

HIMEM after a reset is 43643. That is 1024 bytes more than a CPC6128 with
its disc drive (42619): the SD card DOS keeps its buffers in its own memory.

### Speed

BASIC starts at the Next's full speed, 28MHz: about seven times as fast as
a CPC. `|SLOW` (7MHz) is about a CPC's speed for calculations; see `|TURBO`
in section 4. TIME, `EVERY`, `AFTER`, `FRAME`, `SOUND` and the keyboard are
timed by the video, not the CPU, so they keep their CPC timings at every
speed.

### Sound

The Next's AY chip runs at 1.75MHz and a CPC's at 1MHz. Tone and noise
periods and envelope periods are converted, so `SOUND`, `ENV` and `ENT`
give the CPC's pitches and timings. The CPC's channels A, B and C are
stereo as on a CPC (A left, B both, C right).

### What does not work

- Cassette. `|TAPE` exists (section 3), but there is no tape to read.
- Direct hardware access: `OUT` to the CPC's ports (Gate Array, CRTC, PPI,
  AY) and `INP` from them do nothing useful. Only the firmware is converted
  to the Next. (`OUT` and `INP` reach the Next's own ports instead.)
- Machine code that drives the CPC hardware, and so most CPC games.
- CP/M and AMSDOS's disc sector commands (`|^A` and so on).
- Disc drives A and B: there is one SD card (section 3).

## 3. Files on the SD card

The SD card DOS takes the place of AMSDOS (the CPC's disc system). All of
BASIC's file commands work as in the CPC manual's disc chapters: `LOAD`,
`SAVE` (with `,A`, `,P` and `,B`), `RUN "name"`, `CHAIN`, `MERGE`,
`CHAIN MERGE`, `CAT`, `OPENOUT`, `PRINT #9`, `WRITE #9`, `CLOSEOUT`,
`OPENIN`, `INPUT #9`, `LINE INPUT #9`, `EOF`, `CLOSEIN`.

**The folder.** At start-up the DOS uses `/LOCOBAS` on the SD card. If
there is no such folder, it uses the folder the `.NEX` was started from.
`|CD` changes folder.

**Names.** `name.typ`, upper case, up to 8 characters of name and 3 of
type, as on a CPC disc. A user number and drive letter in front (`0A:`) are
accepted and ignored. A folder can go in front, with `/` or `\`, which is
new: `LOAD "GAMES/ELITE"`. A name that cannot be a CPC file name (too
long, or with a character such as `< > = [ ] ; ,`) gives "Bad command".

- `LOAD`, `RUN` and so on with no type try the name as given, then `.BAS`,
  then `.BIN`.
- `SAVE` with no type adds `.BAS` for BASIC and `.BIN` for binary. ASCII
  files (`SAVE "x",A` and `OPENOUT`) get no type.
- Saving over a file keeps the old one as `name.BAK`, as AMSDOS does. The
  new file is written as `name.$$$` until it is closed.

**The files are CPC files.** BASIC and binary files have AMSDOS's 128-byte
header; ASCII files have none. So files copied out of `.DSK` disc images
load here, and files saved here can go back into a `.DSK`. A file with no
valid header is read as an ASCII file, and a &1A byte ends an ASCII file.

**Error messages** are AMSDOS's. After a BASIC file command, `DERR` gives
the same numbers as AMSDOS:

| Message                    | When                              | DERR |
|----------------------------|-----------------------------------|------|
| `NAME not found`           | no such file or folder            | 146  |
| `NAME already exists`      | `|REN` to a name in use           | 145  |
| `Drive A: disc full`       | the SD card is full               | 148  |
| `NAME is read only`        | a read-only file                  | 150  |
| `SD card error n`          | any other SD card error *n*       | 200  |
| `Bad command`              | a bad name or a missing parameter | 144  |

### The disc commands

**|DIR** `[,"pattern"]` lists the files in the current folder: name, type
and size in K, four to a line in MODE 2, and then the free space. `*` and
`?` are wildcards: `|DIR,"*.BAS"`. Folders show as `DIR`. `CAT` does the
same for all files.

**|ERA**`,"pattern"` deletes the files that match. Wildcards are allowed:
`|ERA,"*.BAK"`.

**|REN**`,"new name","old name"` renames a file.

**|CD** prints the current folder. **|CD**`,"folder"` changes to it;
`|CD,".."` goes up one, `|CD,"/"` to the top. This command is new: AMSDOS
has no folders.

**|DISC**, **|DISC.IN** and **|DISC.OUT** send BASIC's file commands
(both, reading, writing) to the SD card. Start-up does `|DISC`.

**|TAPE**, **|TAPE.IN** and **|TAPE.OUT** give them back to the cassette
routines. There is no tape on the Next, so loading then asks for PLAY and
gives up. Type `|DISC` to go back to the SD card.

**|A**, **|B** and **|DRIVE** are accepted and do nothing: there is one SD
card.

**|USER**`,n` is remembered and shown by `|DIR`, but has no effect on the
files.

**|CPM** prints "No CP/M on the Next".

## 4. Next commands

These commands belong to the NEXT ROM, the Next's own expansion ROM. Like
any CPC expansion ROM command they start with `|` (SYMBOL SHIFT + S). Each
entry is set out as in the CPC manual's keyword chapter.

All of them check their parameters. A number out of range or the wrong
number of parameters gives BASIC's own error 5, **Improper argument**,
which `ON ERROR GOTO` can catch.

Where a command takes `@variable`, the variable must already exist: BASIC
gives Improper argument for `@` of a variable it has not met. Give it a
value first (`h%=0`). Use integer variables (`%`) where the entry says so:
a command is passed only the variable's address, and cannot tell what kind
of variable it is.

### |DATE

    |DATE
    |DATE,@<day%>,@<month%>,@<year%>

    |DATE
    Mon 07 Dec 2026

With no parameters, prints the date from the Next's real-time clock: day of
the week, day, month and year. With three integer variables, puts the day
(1-31), the month (1-12) and the year (such as 2026) in them.

If the Next has no clock, or it is not set, `|DATE` prints `No clock` and
the variables are set to 0. NextZXOS sets the clock.

    10 d%=0:mo%=0:y%=0
    20 |DATE,@d%,@mo%,@y%
    30 IF y%=0 THEN PRINT "No clock" ELSE PRINT d%;mo%;y%

Associated keywords: |TIME, |TIMES

### |FAST

    |FAST

    |FAST
    Speed now 28MHz

Sets the CPU to 28MHz, the start-up speed. It is the same as `|TURBO,3`.
Typed at `Ready` it says `Speed now 28MHz`; in a program it says nothing.

Associated keywords: |SLOW, |TURBO

### |PALETTE

    |PALETTE,<colour number>,<colour>[,<flash colour>]

    |PALETTE,1,&0F0

Gives a pen, the border or a sprite pen any of 4096 colours, as the CPC
Plus does. The CPC6128's `INK` has 27 colours.

The colour number is the Plus's:

| Colour number | Is             |
|---------------|----------------|
| 0 to 15       | pens 0 to 15   |
| 16            | the border     |
| 17 to 31      | sprite pens 1 to 15 |

The colour is a number `&GRB`: green, red and blue, 0 to F each. `&F00` is
green, `&0F0` red, `&00F` blue, `&FFF` white, `&888` grey and `&000` black.
The Next shows 512 colours, keeping the top 3 bits of each 0 to F, so
colours close together can look the same: `&123` shows as `&022`.

With a flash colour the pen flashes between the two, like `INK` with two
colours, at the rate `SPEED INK` sets.

`INK` on that pen, or `BORDER` for the border, gives it back to the CPC's
colours; so does a reset. `MODE` and `CLS` do not.

A colour number over 31, a colour over `&FFF`, or the wrong number of
parameters: Improper argument.

    10 MODE 0
    20 FOR p=1 TO 15:PEN p:PRINT "Pen";p:|PALETTE,p,p*&100:NEXT
    30 |PALETTE,16,&00F,&FFF

Associated keywords: BORDER, INK, SPEED INK, |SPRITE

### |SLOW

    |SLOW

    |SLOW
    Speed now 7MHz

Sets the CPU to 7MHz, about the speed of a CPC (`|TURBO,1`). Use it for a
program that is too fast at 28MHz, such as a game written for a CPC. Typed
at `Ready` it says `Speed now 7MHz`; in a program it says nothing.

Calculations run at about a CPC's speed. Printing is a little slower than
on a CPC, because the Next copies the screen onto Layer 2 itself.

Associated keywords: |FAST, |TURBO

### |SPRCLEAR

    |SPRCLEAR

Hides every sprite. The sprites' patterns and positions are kept: `|SPRITE`
shows one again.

Associated keywords: |SPRITE

### |SPRDEF

    |SPRDEF,<sprite number>,<address>

    |SPRDEF,0,&9000

Defines sprite 0 to 127 from 256 bytes of memory at the address, laid out
as for a CPC Plus sprite. Each byte is one pixel: its low 4 bits are the
pen, 0 to 15. There are 16 bytes to a row and the top row comes first.
Pen 0 is see-through, and pens 1 to 15 take the colours of `|PALETTE` 17
to 31.

Sprite *n* always shows the pattern defined for sprite *n*. To animate a
sprite, define it again with the next picture. `|SPRDEF` is quickest for
data between &4000 and &BEFF.

A sprite number over 127 or the wrong number of parameters: Improper
argument.

    10 MEMORY &8FFF
    20 FOR y=0 TO 15:FOR x=0 TO 15
    30 POKE &9000+y*16+x,1+(x+y) MOD 15
    40 NEXT:NEXT
    50 |SPRDEF,0,&9000
    60 |SPRITE,0,304,92

Associated keywords: |SPRITE, |SPRLOAD, |PALETTE

### |SPRHIT

    |SPRHIT,<sprite number>,<sprite number>,@<result%>

    |SPRHIT,0,1,@r%

Sets the integer variable to -1 if the two sprites are both shown and
overlap, or to 0 if not. Each sprite counts as its whole square, at the
size it is shown, so see-through corners count too.

    10 r%=0
    20 |SPRHIT,0,1,@r%
    30 IF r% THEN PRINT "Crash!"

Associated keywords: |SPRITE

### |SPRITE

    |SPRITE,<sprite number>,<x>,<y>[,<magnification>]

    |SPRITE,0,304,92,5

Shows sprite 0 to 127 with its top-left corner at *x*, *y*. *x* counts
MODE 2 pixels across the CPC picture, from 0 at the left to 639 at the
right. *y* counts lines down from 0 at the top to 199 at the bottom.
Unlike the graphics commands, (0,0) is the top-left corner. Both can be
negative or past the edge, so a sprite can move on from any side; the part
outside the picture is not shown. The position is rounded to an even *x*.

The magnification is the Plus's: 4 times the width setting plus the height
setting. Each setting is 0 for not shown, 1 for normal, 2 for twice and 3
for four times. So:

| Magnification | Shows                                        |
|---------------|----------------------------------------------|
| 5             | normal size: 32 x 16 MODE 2 pixels           |
| &A (10)       | twice as tall                                |
| &E (14)       | twice as wide and twice as tall              |
| &F (15)       | twice as wide and four times as tall         |
| 0             | hidden                                       |

Without a magnification, the sprite keeps the one it had, or 5 if it was
hidden.

Sprites start hidden. They are drawn over the screen, with sprite 0 in
front of sprite 1 and so on, and the border in front of them all.
Text, graphics, `MODE`, `CLS` and scrolling do not touch them.

The Next's sprite pixels are twice as wide as a MODE 2 pixel, so at width
setting 1 a sprite is 32 MODE 2 pixels wide. On a CPC Plus it is 16. Width
settings 2 and 3 give 32 and 64, as on the Plus.

A sprite number over 127, a magnification over 15, or the wrong number of
parameters: Improper argument.

    10 FOR x=0 TO 608 STEP 4
    20 |SPRITE,0,x,92:FRAME
    30 NEXT

Associated keywords: |SPRDEF, |SPRCLEAR, |SPRHIT

### |SPRLOAD

    |SPRLOAD,"<file name>",<sprite number>[,<count>]

    |SPRLOAD,"BALLS.SPR",4,2

Defines sprites from a file on the SD card: *count* sprites (1 if not
given) of 256 bytes each, in the `|SPRDEF` layout, into the sprite number
given and the ones after it. A file saved with `SAVE "name",B,address,
256*count` will do. A file shorter than that fills what it has.

If the file is not there the DOS says `NAME not found`, as `LOAD` does, and
the program goes on. A sprite number over 127, a count of 0, a count that
goes past sprite 127, or the wrong number of parameters: Improper argument.

    10 SAVE "BALL.SPR",B,&9000,256
    20 |SPRLOAD,"BALL.SPR",1

Associated keywords: |SPRDEF

### |TIME

    |TIME
    |TIME,@<hours%>,@<minutes%>,@<seconds%>

    |TIME
    Mon 07 Dec 2026 22:15:30

With no parameters, prints the date and the time from the Next's real-time
clock. With three integer variables, puts the hours (0-23), minutes and
seconds in them. If there is no clock, `|TIME` prints `No clock` and the
variables are set to 0.

`|TIME` is not BASIC's `TIME`: `TIME` still counts in 300ths of a second
since the CPC was switched on.

    10 h%=0:m%=0:s%=0
    20 |TIME,@h%,@m%,@s%
    30 PRINT "It is";h%;"hours";m%;"minutes"

Associated keywords: |DATE, |TIMES, TIME

### |TIMES

    |TIMES,@<string$>

    |TIMES,@t$

Puts the time, as 8 characters `HH:MM:SS`, into the first 8 characters of
the string. The command writes into the string itself, so the string must
already be 8 characters or longer. Make it with `t$=SPACE$(8)`, not with a
string in quotes, which is part of the program. A string shorter than 8:
Improper argument, and nothing is written. With no clock it writes
`00:00:00`.

The name is `|TIMES` because `$` cannot be part of a `|` command's name.

    10 t$=SPACE$(8)
    20 |TIMES,@t$
    30 PRINT "The time is ";t$

Associated keywords: |TIME, |DATE

### |TURBO

    |TURBO[,<speed>]

    |TURBO,1
    Speed now 7MHz

Sets the CPU speed: 0 for 3.5MHz, 1 for 7MHz, 2 for 14MHz, 3 for 28MHz.
These are the numbers BBC BASIC for the Next's `*TURBO` uses. Typed at
`Ready` it says `Speed now ...`; in a program it says nothing, so the
screen is left alone.

With no parameter it prints the speed, in a program too:

    |TURBO
    Speed is 28MHz

A speed other than 0 to 3, or more than one parameter: Improper argument.
A CPC reset (`CALL 0`) goes back to 28MHz. TIME, `EVERY`, `AFTER`,
`FRAME`, `SOUND` and the keyboard keep their timing at every speed: only the
program runs faster or slower.

Associated keywords: |FAST, |SLOW

### |VER

    |VER

    |VER
     ZX Spectrum Next  Locomotive BASIC 1.1

     ©1985 Amstrad Consumer Electronics plc
              and Locomotive Software Ltd.
     Firmware ©1985 Amstrad plc

     Next port v0.1   28MHz   1024K

Prints the start-up banner again, with the credit for the CPC firmware: the
version of this port, the CPU speed now and the Next's memory (1024K or
2048K). Use it to check which version is on the SD card. In MODE 0 the lines
break between words. Any parameter: Improper argument.

Associated keywords: |TURBO

## Appendix A: sprite data

A sprite is 16 x 16 pixels, 256 bytes, one byte a pixel. Bits 0-3 hold the
pen and bits 4-7 are ignored. The first 16 bytes are the top row, left to
right.

    byte = 16 * row + column        (row and column 0 to 15)

Pen 0 is see-through. Pens 1 to 15 are set with `|PALETTE,16+pen,&GRB`. At
start-up they are the CPC's start-up colours for pens 1 to 15: bright
yellow, bright cyan, bright red, bright white, black, bright blue, bright
magenta, cyan, yellow, pastel blue, pink, bright green, pastel green, blue,
pink.

The patterns stay defined when a program ends or another is loaded (a
reset hides the sprites but keeps the patterns), so a program that
`CHAIN`s another can define its sprites once.

## Appendix B: Plus colours

`&GRB`: the first hex digit is green, then red, then blue, each 0 to F.

| Colour      | &GRB  | Colour        | &GRB  |
|-------------|-------|---------------|-------|
| black       | &000  | white         | &FFF  |
| blue        | &00F  | grey          | &888  |
| red         | &0F0  | dark blue     | &008  |
| magenta     | &0FF  | dark red      | &080  |
| green       | &F00  | dark green    | &800  |
| cyan        | &F0F  | orange        | &8F0  |
| yellow      | &FF0  | pink          | &8F8  |

The Next keeps 3 bits of each: values 0-1, 2-3, ..., E-F look the same.

## Appendix C: speeds

Measured in nexemu, the emulator the project is tested with:

| `|TURBO` | Speed  | FOR k=1 TO 1000:NEXT | 100 lines printed in MODE 2 |
|----------|--------|----------------------|-----------------------------|
| 0        | 3.5MHz | 1.7 s                | about 12 s                  |
| 1        | 7MHz   | 0.7 s                | about 5.9 s                 |
| 2        | 14MHz  | 0.32 s               | 3.2 s                       |
| 3        | 28MHz  | 0.15 s               | 1.7 s                       |

A CPC6128 takes about 1.1 s for the `FOR` loop.

## Appendix D: the examples

The `EXAMPLES` folder holds BASIC programs with comments. `RUN
"EXAMPLES/MENU"` picks one; or `LOAD` and `LIST` them.

| File         | Shows                                                       |
|--------------|-------------------------------------------------------------|
| TEXT.BAS     | screen modes, PEN, PAPER, INK, WINDOW, LOCATE               |
| GRAPHICS.BAS | PLOT, DRAW, circles, FILL, ORIGIN, XOR, TAG                 |
| SOUND.BAS    | notes, ENV and ENT envelopes, noise, chords                 |
| TUNE.BAS     | a tune on two channels                                      |
| KEYS.BAS     | INKEY$, INKEY, KEY DEF, function keys, JOY                  |
| EVENTS.BAS   | EVERY, AFTER, REMAIN, ON BREAK GOSUB, ON SQ                 |
| FILES.BAS    | data files, SAVE and LOAD of memory, `|DIR`                 |
| MATHS.BAS    | DEF FN, arrays, strings, RND, timing                        |
| SPRITES.BAS  | `|PALETTE` and the sprite commands                          |
| CPCMAN.BAS   | a maze chase game with sprites, `|PALETTE`, `|TURBO`, clock |
| MENU.BAS     | lists these and runs the one you choose                     |

## Appendix E: BASIC programs from CPC disc images

CPC software is often kept as `.DSK` disc images. `cpcfiles.py`, in the
project's `tools` folder, copies the BASIC programs and text files out of
an image, ready for the SD card. It is a Python 3 program that runs on a
PC or Mac, not on the Next.

    python3 cpcfiles.py list GAME.DSK
    python3 cpcfiles.py extract GAME.DSK -o LOCOBAS

`list` shows the files: `*` marks a BASIC program and `+` a text file.
`extract` writes them to the folder after `-o`; you can give particular
names after the image. `--user n` takes the files of user number *n*.
Machine code files and screens are listed but not copied.
