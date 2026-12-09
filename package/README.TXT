LOCOMOTIVE BASIC FOR THE ZX SPECTRUM NEXT
=========================================

Created with Claude Opus 5.5
Guided by Brett Hallen, Dec 2026

Amstrad CPC 6128 Locomotive BASIC 1.1 and its firmware, running
natively on the Next. Programs see a CPC 6128: the same BASIC,
screen modes, colours, sound and keyboard, with files kept on
the SD card instead of floppy discs.

Not a CPC emulator (that's the Amstrad CPC core's job): just
Locomotive BASIC on the Next, for a bit of nostalgic fun.
CPC games and machine code software are out of scope.

ADDENDUM.TXT, in this folder, is a manual addendum to use with
the Amstrad CPC6128 manual: the differences from a CPC, the SD
card commands, and every Next command (|TURBO, |TIME, |PALETTE,
the sprites and the rest) set out as in the CPC manual.


STARTING
--------
1. Copy the LOCOBAS folder to the root of the SD card, so you
   have /LOCOBAS/LOCOBASIC.NEX.
2. In the NextZXOS Browser, open LOCOBAS and choose
   LOCOBASIC.NEX.
3. The start-up banner and "Ready" appear. Type BASIC.

The banner's last line gives the version, the CPU speed and
the Next's memory: "Next port v0.1   28MHz   1024K". |VER
shows the banner again.

The SD card's current folder is /LOCOBAS. If the folder is
somewhere else, it is the folder the .NEX was started from.

To try the examples, type:

    RUN "EXAMPLES/MENU"

To leave, reset the Next. There is no way back to NextZXOS
without a reset.


KEYS
----
Letters, digits, SPACE and ENTER are the CPC keys. CAPS SHIFT
held on its own is the CPC SHIFT key.

SYMBOL SHIFT + key types the character printed on the key
(" is SYMBOL SHIFT + P, | is SYMBOL SHIFT + S).

  CAPS SHIFT + SPACE (BREAK)  ESC: press twice to stop a program
  CAPS SHIFT + 1 (EDIT)       COPY
  CAPS SHIFT + 2              CAPS LOCK
  CAPS SHIFT + 3              CLR
  CAPS SHIFT + 4 or 9         TAB
  CAPS SHIFT + 5 6 7 8        cursor left, down, up, right
  CAPS SHIFT + 0              DEL
  CAPS SHIFT + SYMBOL SHIFT
    + letter                  CTRL + letter
    + 5 6 7 8                 SHIFT + cursor (the copy cursor)

On the Next keyboard's extra keys:

  INV VIDEO held + 0 to 9     the CPC function keys f0 to f9
  INV VIDEO held + M or .     keypad . (f.)
  INV VIDEO held + ENTER      the small ENTER key
  GRAPH                       CTRL (hold it, like the CPC key)
  EXTEND                      TAB
  TRUE VIDEO                  CLR
  EDIT                        COPY
  DELETE                      DEL
  BREAK                       ESC
  cursor keys                 cursor keys

Define the function keys with KEY, as on a CPC:
KEY 1,"LIST"+CHR$(13) makes INV VIDEO + 1 type LIST and ENTER.

The NMI and DRIVE buttons do nothing in Locomotive BASIC.
(Holding NMI still gives the Next's own NMI + key functions,
such as NMI + 1 to reset.)

A Kempston joystick is CPC joystick 0 (JOY(0)).


FILES
-----
Files are CPC files, as AMSDOS writes them, so files taken out
of .DSK disc images work and files saved here can go back into
one. Names are up to 8 letters with a type of up to 3
(NAME.BAS). A folder may go in front: LOAD "GAMES/ELITE".
Without a type, LOAD tries NAME, then NAME.BAS, then NAME.BIN.

  LOAD "name"               load a BASIC program (or binary)
  RUN "name"                load and run it
  SAVE "name"               save the program
  SAVE "name",A             save it as ASCII text
  SAVE "name",B,start,length[,entry]   save memory
  CHAIN, MERGE, CHAIN MERGE as on a CPC
  OPENOUT / PRINT #9 / WRITE #9 / CLOSEOUT    write a file
  OPENIN / INPUT #9 / LINE INPUT #9 / EOF / CLOSEIN
  CAT                       list the folder

  |DIR                      list the folder (|DIR,"*.BAS")
  |ERA,"name"               delete files (* and ? allowed)
  |REN,"new","old"          rename a file
  |CD                       show the current folder
  |CD,"folder"              change folder (|CD,".." goes up)

Saving over a file keeps the old one as NAME.BAK.

BASIC programs on .DSK disc images: copy them out on a PC or
Mac with tools/cpcfiles.py from the project (Python 3):
    python3 cpcfiles.py extract GAME.DSK -o LOCOBAS
It takes out BASIC programs and text files, not machine code.
Games and other machine code software for the CPC are not what
this is for: most of them use the CPC hardware directly and
will not work.

(The | character is SYMBOL SHIFT + S.)


SPEED
-----
BASIC starts at the Next's full speed, 28MHz: about seven times
as fast as a CPC.

  |SLOW                     7MHz, about the speed of a CPC
  |FAST                     28MHz again
  |TURBO,n                  n = 0 3.5MHz, 1 7MHz, 2 14MHz,
                            3 28MHz (as BBC BASIC's *TURBO)
  |TURBO                    say the speed now

Typed at Ready they say "Speed now 7MHz" and so on; in a
program they say nothing. Any other n: Improper argument.
TIME, FRAME, EVERY and AFTER, SOUND and the keys work the same
at every speed. A CPC reset (CALL 0) goes back to 28MHz.

At 7MHz calculations run at about CPC speed, printing a little
slower (the Next has to copy the screen, which the CPC's
hardware did for it). While the screen scrolls in MODE 2, TIME
and sound can fall a little behind.


CLOCK
-----
With the Next's real-time clock (set up in NextZXOS):

  |TIME                     Mon 07 Dec 2026 22:15:30
  |DATE                     Mon 07 Dec 2026
  |TIME,@h%,@m%,@s%         hours, minutes, seconds
  |DATE,@d%,@mo%,@y%        day, month (1-12), year (2026)
  |TIMES,@t$                "22:15:30" into t$

Use integer variables that already exist (h%=0:m%=0:s%=0
first: @ of a new variable is Improper argument), and make the
string first with t$=SPACE$(8): |TIMES writes into it (a
shorter string: Improper argument). TIME$ is not allowed as a
| command name, hence TIMES. With no clock |TIME and |DATE
say "No clock", the variables are set to 0 and t$ to
"00:00:00".


CPC PLUS COLOURS
----------------
  |PALETTE,i,&GRB           colour i from 4096, as on a CPC Plus:
                            i = 0-15 pens, 16 border,
                            17-31 sprite pens 1-15
  |PALETTE,i,&GRB,&GRB2     the same, flashing (as INK i,a,b)

&GRB is green, red and blue, 0-F each: &F00 green, &0F0 red,
&00F blue, &FFF white, &888 grey. The Next shows 512 colours,
so close colours can look the same. INK or BORDER on the pen
gives it back to the CPC's 27 colours.


CPC PLUS SPRITES
----------------
128 sprites of 16 x 16 pixels (0-15 are the Plus's 16):

  |SPRDEF,n,addr            sprite n from 256 bytes at addr:
                            one pixel (pen 0-15) a byte, 16 a
                            row, top row first; pen 0 is clear
  |SPRLOAD,"file",n,count   the same from a file (count
                            sprites, 256 bytes each)
  |SPRITE,n,x,y             show sprite n at x (0-639), y
                            (0-199) from the top left
  |SPRITE,n,x,y,mag         mag: 5 normal, &A tall, &F
                            biggest, 0 hidden (as the Plus)
  |SPRCLEAR                 hide them all
  |SPRHIT,a,b,@r%           r% = -1 if sprites a and b touch

Sprite pens 1-15 are |PALETTE 17-31. Sprites stay over the
screen through MODE and CLS. A sprite at normal size is 32
MODE 2 pixels wide here (16 on a Plus). Set r%=0 before using
@r%. EXAMPLES/SPRITES.BAS shows them.

EXAMPLES
--------
The EXAMPLES folder has short programs, with comments, that
show what Locomotive BASIC can do. RUN "EXAMPLES/MENU" picks
one, or LOAD and LIST them:

  TEXT.BAS      screen modes, PEN, PAPER, INK, WINDOW, LOCATE
  GRAPHICS.BAS  PLOT, DRAW, circles, FILL, ORIGIN, XOR, TAG
  SOUND.BAS     notes, ENV and ENT envelopes, noise, chords
  TUNE.BAS      a tune on two channels
  KEYS.BAS      INKEY$, INKEY, KEY DEF, function keys, JOY
  EVENTS.BAS    EVERY, AFTER, REMAIN, ON BREAK GOSUB, ON SQ
  FILES.BAS     data files, SAVE and LOAD of memory, |DIR
  MATHS.BAS     DEF FN, arrays, strings, RND, timing
  SPRITES.BAS   CPC Plus colours and sprites (|PALETTE,
                |SPRITE: Next only)
  CPCMAN.BAS    a maze chase game: CPC-Man, a chomping
                robot, collects the data bits on a circuit
                board while three bugs chase him; capacitors
                turn the bugs blue for a while. Cursor keys,
                Q A O P or a joystick. (Next only: sprites,
                |PALETTE, |TURBO and the clock.)
  MENU.BAS      lists these and runs the one you choose
                (0 for the tenth)


GOOD TO KNOW
------------
- HIMEM after a reset is 43643, 1024 bytes more than a 6128
  with a disc drive.
- Programs that use the CPC hardware directly (OUT to the CPC's
  ports, or machine code that does) will not work: only the
  firmware is converted to the Next.
- There is no cassette and no CP/M.
- LOCOBASIC.NEX contains the CPC6128 firmware and BASIC 1.1.
  Amstrad have kindly given their permission for the
  redistribution of their copyrighted material but retain that
  copyright. The copyright messages are unchanged, and the ROM
  code must not be sold. The source repository holds no ROM
  images: to build it, supply your own basic11.rom (CPC6128
  BASIC 1.1, 16K); make verify also uses your own os6128.rom
  to check that the firmware is byte-identical.
