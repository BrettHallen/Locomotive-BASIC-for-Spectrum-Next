# Memory map (plan)

The CPC sees four 16K blocks; the Next MMU gives eight 8K slots (NEXTREG $50-$57),
so each CPC block is two slots.

| CPC address | CPC contents                   | Next MMU slots | Mapping                          |
|-------------|--------------------------------|----------------|----------------------------------|
| 0000-3FFF   | Lower ROM (firmware) or RAM    | 0-1            | firmware pages / RAM pages swap  |
| 4000-7FFF   | RAM                            | 2-3            | RAM                              |
| 8000-BFFF   | RAM (firmware jumpblocks at B9xx-BDxx, vars) | 4-5 | RAM                    |
| C000-FFFF   | Upper ROM (BASIC) or screen RAM| 6-7            | BASIC pages / RAM pages swap     |

KL_L_ROM_ENABLE / KL_U_ROM_ENABLE etc. become NEXTREG writes to slots 0-1 / 6-7
instead of Gate Array writes. Screen memory moves to Layer 2 banks and is only
touched by the ported SCR/GRA/TXT drivers, so BASIC never sees the difference.
