# Firmware port notes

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
