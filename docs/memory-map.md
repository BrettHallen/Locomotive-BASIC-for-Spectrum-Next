# Memory map

## Next 8K pages

| Pages  | 16K bank | Contents                                                  |
|--------|----------|-----------------------------------------------------------|
| 4-5    | 2        | Bootstrap (the .NEX entry at $8000, only used at start)   |
| 16-25  | 8-12     | Layer 2, 640x256, 4 bits per pixel (the display)          |
| 32-47  | 16-23    | CPC RAM banks 0-7 (6128: 128K). Bank *n* = pages 32+2n, 33+2n |
| 48-49  | -        | Ported firmware (the lower ROM), built from `src/firmware` |
| 50-51  | -        | BASIC 1.1, `roms/basic11.rom` loaded unmodified (upper ROM 0) |
| 52     | -        | Next driver page (`src/next/driver.asm`), runs in slot 1  |

Constants are in `src/next/defs.asm`.

## The CPC's 64K view

Each CPC 16K block is a pair of MMU slots (NEXTREG $50-$57).

| CPC address | CPC contents                     | Slots | Next mapping |
|-------------|----------------------------------|-------|--------------|
| 0000-3FFF   | Lower ROM or RAM block 0         | 0-1   | Pages 48-49 when the lower ROM is enabled, else the RAM block's pages. **Writes always go to RAM**: see below |
| 4000-7FFF   | RAM block 1                      | 2-3   | RAM pages for the current 6128 RAM configuration |
| 8000-BFFF   | RAM block 2 (firmware variables, jumpblocks) | 4-5 | RAM pages |
| C000-FFFF   | Upper ROM or RAM block 3 (screen) | 6-7  | Pages 50-51 when the upper ROM is enabled, else the RAM block's pages |

### Writing "under" the lower ROM

On a CPC a write to 0000-3FFF always reaches RAM, even with the ROM paged in.
The Next does the same with Layer 2 write-paging: port $123B = %00001011 with
NEXTREG $13 = 16 (the 16K bank of CPC RAM bank 0). Every write to 0000-3FFF
then goes to CPC RAM bank 0 while reads still come from the MMU mapping.

Layer 2 itself is displayed from NEXTREG $12 (bank 8), so this costs nothing.
The driver turns write-paging off while it runs and back on when it returns.

The upper ROM needs nothing special: the CPC screen and its variables are
always written with the upper ROM disabled, as on a real CPC.

### Gate Array and ROM select

The firmware's `OUT (C),C` to the Gate Array (&7Fxx) and the ROM select
(&DFxx) become calls into a 256-byte RAM shim at **&AB00-&ABFF** (`NX_RAM`,
source `src/next/ramshim.asm`). It has to be in RAM because it runs whatever
the ROM state is. The shim keeps the last ROM/mode value (`nx_ga_state`) and
the selected upper ROM, and reprograms slots 0/1 and 6/7.

- RAM configuration writes (&C0-&C7) go through `nx_ram_config_table` and set
  slots 2-5 and NEXTREG $13.
- Pen and colour writes never reach the shim: `MC_SET_INKS` and `MC_SET_MODE`
  call the driver directly.

Because the shim takes &AB00-&ABFF, the firmware gives BASIC **&AAFF** as its
top of memory instead of &ABFF. `HIMEM` after a reset is **43647** (&AA7F),
256 bytes less than a disc-less CPC (43903). A CPC 6128 with AMSDOS shows
42619. Programs that need more than that are rare. Programs that poke at
&AB00-&ABFF would break the Next.

### Firmware RAM areas that changed

| Area | Use |
|------|-----|
| B900-BAF4 | High kernel jumpblock. On the Next it is longer (the `OUT`s became `CALL`s) and uses part of the spare &BAE4-&BAFF. `ASSERT` checks that it ends below &BB00 |
| AB00-AB65 | RAM shim code and variables (rest of the page free) |

### Lower ROM layout

The ported firmware must still fit in 16K with the font at &3800. Next code
in the lower ROM:

- `NextFirmware.asm`: the trampoline, the stubs, the Gate Array shim
  dispatch, hardware init and the 300Hz interrupt.
- Driver call stubs.

It currently fills &0000-&37FF exactly: `Main.asm` asserts `$ <= $3800`.
Large Next code goes into the driver page, which has about 2K free below its
tables at $2F00. Small code that must run from the lower ROM has to be paid
for by removing CPC-only code; the cassette bit-level routines have already
gone.

## Driver page (page 52)

The driver runs in slot 1 ($2000-$3FFF), in place of the upper half of the
lower ROM. The firmware reaches it only through `nx_drv` (in the lower half,
slot 0), which:

1. saves the interrupt state and disables interrupts (before touching any of
   its variables: the interrupt handler calls `nx_drv` too);
2. maps page 52 into slot 1;
3. turns Layer 2 write-paging off, so the driver can write its own variables;
4. calls the jump-table entry ($2000-$201B, see `defs.asm`);
5. puts everything back.

On the way out, `nx_drv` checks NEXTREG $C8 for a line interrupt that came
while interrupts were off. If there was one, it delivers it with `RST $38`
(see [interrupts](firmware-port.md#2b-interrupts)).

While a driver routine runs it may borrow:

- slot 6 ($C000), to read CPC screen RAM;
- slot 7 ($E000), the Layer 2 write window.

`nx_ga_apply_hi` restores both slots from the ROM state.

| Driver page | Contents |
|-------------|----------|
| $2000-$201D | Jump table |
| $201E-...   | Variables, code, then the RAM shim image (copied to &AB00 at start-up) |
| $2F00-$2FFF | `div5` table: (q>>4)/5 and ((q>>4) mod 5)*16 for the screen address conversion |
| $3000-$3FFF | Pixel expansion tables: 4 tables x 256 for each mode (CPC byte → four Layer 2 bytes) |
