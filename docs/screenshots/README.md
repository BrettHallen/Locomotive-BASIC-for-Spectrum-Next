# Screenshots

Created with Claude\
Guided by Brett Hallen, Dec 2026

`nexemu-*.png` come from the headless test harness in `tools/nexemu`
(`make smoke`), not from a real emulator or real hardware. They show what the
port draws into Layer 2 and the ULA border, at 640x512 (each Layer 2 line
doubled).

| File | Shows |
|------|-------|
| nexemu-ready.png | Sign-on and Ready after reset |
| nexemu-hello-loop.png | `10 PRINT "HELLO":GOTO 10` running (hardware scroll) |
| nexemu-break-list.png | ESC ESC → "Break in 10", then LIST |
| nexemu-mode0-pens.png | `MODE 0:BORDER 6:INK 0,0`, then PEN 1-15 (pen 5 is black on black) |

Screenshots from ZEsarUX or CSpect (step 2e) are still to come.
