LOCOMOTIVE BASIC FOR THE ZX SPECTRUM NEXT
=========================================

Amstrad CPC 6128 Locomotive BASIC 1.1 and its firmware, running
natively on the Next. Programs see a CPC 6128: the same BASIC,
screen modes, colours, sound and keyboard, with files kept on
the SD card instead of floppy discs.

Not a CPC emulator (that's the Amstrad CPC core's job): just
Locomotive BASIC on the Next, for a bit of nostalgic fun.
CPC games and machine code software are out of scope.


STARTING
--------
1. Copy the LOCOBASIC folder to the root of the SD card, so you
   have /LOCOBASIC/LOCOBASIC.NEX.
2. In the NextZXOS Browser, open LOCOBASIC and choose
   LOCOBASIC.NEX.
3. The CPC start-up message and "Ready" appear. Type BASIC.

The SD card's current folder is /LOCOBASIC. If the folder is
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
    python3 cpcfiles.py extract GAME.DSK -o LOCOBASIC
It takes out BASIC programs and text files, not machine code.
Games and other machine code software for the CPC are not what
this is for: most of them use the CPC hardware directly and
will not work.

(The | character is SYMBOL SHIFT + S.)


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
  MENU.BAS      lists these and runs the one you choose


GOOD TO KNOW
------------
- HIMEM after a reset is 43643, 1024 bytes more than a 6128
  with a disc drive.
- Programs that use the CPC hardware directly (OUT to the CPC's
  ports, or machine code that does) will not work: only the
  firmware is converted to the Next.
- There is no cassette and no CP/M.
- The Amstrad ROMs are not part of this project; the .NEX holds
  the copy of BASIC 1.1 it was built with.
