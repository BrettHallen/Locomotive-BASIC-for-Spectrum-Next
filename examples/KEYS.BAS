10 ' KEYS.BAS - INKEY$, INKEY, KEY DEF, function keys and JOY
11 ' Created with Claude Opus 5.5
12 ' Guided by Brett Hallen, Dec 2026
20 ' On the Next: hold INV VIDEO and press 0-9 for the CPC
30 ' function keys f0-f9. GRAPH is CTRL, EXTEND is TAB.
40 MODE 1
50 '
60 ' --- INKEY$: the next key typed, or "" if there is none ---
70 PRINT "INKEY$: type some keys (ENTER ends)"
80 PRINT
90 t=TIME+3000
100 k$=INKEY$:IF k$="" THEN IF TIME<t THEN 100 ELSE 140
110 IF k$=CHR$(13) THEN 140
120 PRINT k$;" is code";ASC(k$)
130 GOTO 100
140 '
150 ' --- INKEY(n): is key number n held down right now? ---
160 ' -1 = no, 0 = yes, 32 = with SHIFT, 128 = with CTRL.
170 ' Key numbers: 0 up, 2 down, 8 left, 1 right, 47 SPACE.
180 ' JOY(0) is the joystick: 1 up, 2 down, 4 left, 8 right,
190 ' 16 fire 2, 32 fire 1 (added together).
200 CLS:PRINT "INKEY and JOY: hold the cursor keys"
210 PRINT "(CAPS SHIFT + 5 to 8), SPACE, or move"
220 PRINT "a joystick. ENTER ends."
230 t=TIME+3000
240 WHILE INKEY(18)=-1 AND TIME<t
250 LOCATE 1,6:PRINT "Up";INKEY(0);" Down";INKEY(2);" "
260 PRINT "Left";INKEY(8);" Right";INKEY(1);" "
270 PRINT "Space";INKEY(47);" Joystick";JOY(0);" "
280 WEND
290 WHILE INKEY$<>"":WEND
300 '
310 ' --- KEY DEF: change what a key types ---
320 ' KEY DEF key number,repeat,normal[,shift[,ctrl]]
330 CLS:PRINT "KEY DEF: SPACE now types a *."
340 PRINT "Type something, ENTER ends:"
350 KEY DEF 47,1,42
360 LINE INPUT a$
370 KEY DEF 47,1,32,32
380 PRINT "SPACE is SPACE again."
390 '
400 ' --- KEY n,"text": what a function key types ---
410 ' KEY 0 to KEY 9 are f0-f9, KEY 10 is the keypad '.' (INV
420 ' VIDEO + M) and KEY 11 the small ENTER (INV VIDEO + ENTER).
430 KEY 1,"Hello from f1"
440 KEY 2,"LIST"+CHR$(13)
450 PRINT:PRINT "Hold INV VIDEO and press 1, then ENTER:"
460 LINE INPUT a$
470 PRINT "You typed: ";a$
480 PRINT:PRINT "At the Ready prompt, INV VIDEO + 2"
490 PRINT "now types LIST and ENTER."
500 GOTO 9900
9900 ' the end: back to the menu if MENU.BAS started us
9910 PRINT:PRINT "End of KEYS.BAS";
9920 IF menu THEN t=TIME+600:WHILE INKEY$="" AND TIME<t:WEND:CHAIN "MENU"
9930 END
