# SD card files (the AMSDOS replacement)

Created with Claude\
Guided by Brett Hallen, Dec 2026

On a 6128, AMSDOS (upper ROM 7) takes over the cassette jumpblock so that
`LOAD`, `SAVE`, `CAT`, `OPENIN` and so on use the disc. Here the same job is
done by `src/next/sddos.asm`, also upper ROM 7, using files on the Next's SD
card through NextZXOS's esxDOS calls. BASIC and the firmware are not
changed: they see a background ROM in ROM 7, as on a 6128.

## For the user

**Folder.** At start-up the DOS changes to `/LOCOBAS` on the SD card if
that folder exists (`make sd` builds it: copy it to the card's root).
Otherwise it uses the folder NextZXOS started it in: the .NEX file's folder
when it was started from the Browser. That folder is remembered, so a CPC
reset (which does not reload the .NEX) goes back to it as well. `|CD`
changes folder.

**Files.** CPC files as AMSDOS writes them, so files extracted from .DSK
images work, and files saved here can go back into a .DSK:

- BASIC and binary files have AMSDOS's 128-byte header (user, name, type,
  load address, length, entry address, checksum). A file whose first 128
  bytes do not have a valid checksum is read as an ASCII file without a
  header, as AMSDOS does.
- ASCII files (`SAVE "x",A`, `OPENOUT`) have no header. A file that is not a
  whole number of 128-byte records gets a &1A end-of-file byte, and a &1A
  ends an ASCII file on reading (the padding of files from .DSK images).

**BASIC programs from .DSK images.** `tools/cpcfiles.py` (Python 3, on a
PC or Mac, not on the Next) lists a .DSK image (standard or extended, DATA
or SYSTEM format) and copies out its BASIC programs, tokenised or ASCII,
and its ASCII text files (the data files programs read with `OPENIN`),
ready for the SD card:

    python3 tools/cpcfiles.py list GAME.DSK
    python3 tools/cpcfiles.py extract GAME.DSK -o /Volumes/NEXT/LOCOBAS

Binaries and screens are listed as skipped, since the aim is to run BASIC
programs, not CPC software in general. Tests:
`tests/tools/test_cpcfiles.py` (in `make smoke`).

**Names.** `[user][drive:]name[.type]`, upper-cased, the name up to 8
characters and the type up to 3. User and drive are accepted and ignored.
A folder may be given in front, with `/` or `\` (`LOAD "games/elite"`); this
is the one addition to AMSDOS's names. A bad name gives "Bad command".

- Reading a name given without a type tries the name as it is, then `.BAS`,
  then `.BIN`.
- Writing goes to `NAME.$$$` until the file is closed. Then an old file of
  the same name becomes `NAME.BAK` (an old `.BAK` is deleted), and the new
  file gets its name. With no type given: `.BAS` for BASIC, `.BIN` for
  binary, none for ASCII (`OPENOUT "data"` makes `DATA`).

**BASIC.** `LOAD`, `SAVE` (with `,A`, `,P`, `,B,start,length[,entry]`), `RUN`
and `CHAIN` of a file, `CHAIN MERGE`, `MERGE`, `CAT`, `OPENOUT`/`PRINT #9`/
`WRITE #9`/`CLOSEOUT`, `OPENIN`/`INPUT #9`/`LINE INPUT #9`/`EOF`/`CLOSEIN`.
Errors are AMSDOS's messages and numbers: `LOAD "NOPE"` prints "NOPE not
found" and sets `DERR` to 146 (&92: error &12, bit 7 "already reported").

**Commands.**

| Command | Does |
|---------|------|
| `\|DIR [,"pattern"]` | list files: name, type and size in K, in columns, then the free space. `*` and `?` wildcards. Folders show `DIR` |
| `\|ERA,"pattern"` | delete files (wildcards allowed) |
| `\|REN,"new","old"` | rename |
| `\|CD [,"folder"]` | change folder (`".."` up); with no folder, print the current one. Not in AMSDOS |
| `\|DISC`, `\|DISC.IN`, `\|DISC.OUT` | send the cassette routines (both, input, output) to the SD card. Start-up does `\|DISC` |
| `\|TAPE`, `\|TAPE.IN`, `\|TAPE.OUT` | give them back to the cassette manager. There is no tape on the Next: loading then asks for PLAY and gives up |
| `\|A`, `\|B`, `\|DRIVE` | accepted, do nothing (one SD card) |
| `\|USER,n` | remembered (shown by `\|DIR`), no effect on the files |
| `\|CPM` | prints "No CP/M on the Next" |

Not done: AMSDOS's BIOS commands (`|^A` and so on, for sector access) and
CP/M. Escape is not checked during a file operation.

**Memory.** The DOS keeps its variables and its two 2K buffers in its own
pages, so it takes none of BASIC's memory. The kernel still takes 4 bytes
below HIMEM for it, as for any background ROM (the NEXT ROM avoids that, see
[next-rom.md](next-rom.md)): HIMEM after a reset is **43643**
(a 6128 with AMSDOS: 42619). BASIC's own file buffers are allocated by BASIC,
as on a CPC.

## How it works

**ROM 7.** Pages 54-55 (`NX_PG_DOS`). The RAM shim's ROM select maps ROM 7
to them (ROM 6 to the NEXT ROM) and every other number to BASIC. The firmware's `KL ROM WALK` (called
by BASIC at start-up) finds a background ROM there and calls its
initialisation at &C006, which:

- closes any file a previous run left open (a CPC reset does not reset the
  Next);
- copies the 13 cassette jumpblock entries (CAS IN OPEN at &BC77 to CAS
  CATALOG at &BC9B) for `|TAPE`;
- writes 13 far-call stubs into the RAM shim at &AB90 (`RST 3`, the far
  address, `RET`, then the far address: routine, ROM 7), and points the
  jumpblock entries at them with `JP` (`|DISC`). The `RET` is needed because
  a FAR CALL returns to the byte after its address, which in the jumpblock
  would be the next entry;
- changes to `/LOCOBAS` if it exists, else to the folder NextZXOS
  started it in (read with `F_GETCWD` at the first start and kept in the
  DOS's pages: `dos_home`).

The commands are found by `KL FIND COMMAND` in the ROM's name table, as
AMSDOS's are.

The pages are RAM, so the DOS's variables and buffers live in the ROM
itself. Writes to CPC memory at &C000-&FFFF (a screen load) cannot go
through the ROM's own address space; file data is moved by the esxDOS call
straight into the CPC RAM pages instead (below).

**Headers for BASIC.** `CAS IN OPEN` and `CAS OUT OPEN` return the header in
the cassette manager's own header buffers (&B11F and &B164), which BASIC
reads and fills in as it would on a CPC.

**esxDOS calls** (`esx_call`). NextZXOS's esxDOS API (`RST $08 ; DEFB
function`, NextZXOS_and_esxDOS_APIs.pdf) expects the 48K Spectrum world, and
the CPC firmware owns &0000-&3FFF and uses RST 1 (&0008) itself, with DivMMC
automap off (`nx_hw_init`). For each call, with interrupts off:

1. The DOS saves MMU slots 0-7 (read back from NEXTREG $50-$57), maps bank 5
   (pages 10-11) into slots 2-3 and copies a small stub to &4000. That is the
   top of the ULA screen, which Layer 2 covers. NextZXOS's system variables
   in bank 5 are left alone.
2. The stub moves the stack to &4200. It turns Layer 2 write-paging off and
   DivMMC automap on (NEXTREG $0A bit 4). It maps the transfer window into
   slots 4-5 (&8000-&BFFF) and bank 0 into slots 6-7. Then `NEXTREG $8E,3`
   puts ROM 3 into slots 0-1 and leaves slots 2-7 alone (bit 3 clear: no
   RAM change). It sets IY = &5C3A and does `RST $08`.
3. Afterwards it puts back slots 0-1 and 4-7, NEXTREG $0A and write-paging,
   and returns. The DOS then puts back slots 2-3.

The window is either the DOS's own pages (names, the header record and the
2K buffers: an address &C000+n in the ROM is &8000+n in the window) or the
two pages of the CPC RAM block being loaded or saved. So `CAS IN DIRECT` and
`CAS OUT DIRECT` transfer up to 16K per call directly between the file and
CPC RAM, under the ROMs and into screen memory alike. After a direct load,
the DOS asks the driver for a full Layer 2 redraw (`drv_pending`), since the
screen may have been loaded.

**Directories.** `|DIR` and `CAT` read the folder with `F_OPENDIR` (8.3
names, wildcard, no `.`/`..`) and `F_READDIR`, and sort the entries
themselves (up to 255, in the DOS's pages). Asking NextZXOS to sort them
hung a real Next (core 3.03.03): its sort takes memory from its bank
allocator (`IDE_BANK`), and the DOS no longer asks for it. `nexemu` stops
with an error if the DOS does, and gives entries in reverse order, so
`tests/basic/dir.bas` checks the sorting.

**NextZXOS's bank allocator.** The pages this program uses (CPC RAM 32-47,
firmware, BASIC, driver, DOS and shadow 48-57, Layer 2 16-25) are not
reserved with NextZXOS's allocator, which hands out free 8K banks from the
highest number down. Of the esxDOS calls the DOS makes, only the directory
sort is documented to allocate, and it is no longer used. Reserving the
pages at start-up (`IDE_BANK` reason 2 through `M_P3DOS`, called with RAM 7
paged and NextZXOS's TSTACK) is possible but has not been done: it would be
a new kind of call (alternate registers, +3DOS error conventions) that
`nexemu` cannot check, and a mistake there would stop the program at
start-up on every Next. Worth doing if another NextZXOS call that
allocates is ever needed.

esxDOS errors become AMSDOS's: no such file &12 ("not found"), exists &11,
disc full &14, read-only or access denied &16. Any other is reported as "SD
card error n" and returned as &48 (bit 6, like an FDC "not ready").

Time: interrupts are off during each call, so TIME stops and sound pauses
while the card is busy. A CPC's disc access does the same.

## Testing

`nexemu -H folder` emulates the esxDOS file calls on a folder of the host
(only the calls the DOS makes; case-insensitive names, 8.3 short names for
`F_READDIR`); `-c /path/` sets the folder it starts in, as NextZXOS does
for the .NEX's folder. `tools/nexemu/sdfixtures.py` makes the test folders.
In `make basic-tests`, `tests/basic/disc.bas` covers everything above
except `|TAPE` (its files are in `/LOCOBAS`), and `tests/basic/home.bas`
the fallback to the start folder when there is no `/LOCOBAS`. `tools/nexemu/screentext.py dump.ram build/locobasic.sym`
prints the CPC screen as text, to see messages and `|DIR` listings.

The emulator does not run NextZXOS, so the call method itself (paging,
automap, NEXTREG $8E) is only checked against the core source and the API
document. It has to be tried on a Next.
