10 ' MENU.BAS - pick an example and CHAIN it
11 ' Created with Claude Opus 5.5
12 ' Guided by Brett Hallen, Dec 2026
20 ' CHAIN "name" loads and runs a program but keeps the
30 ' variables: menu=1 tells the example to come back here.
40 ' CLEAR first, so arrays an example made are gone.
50 CLEAR
60 ' Find the examples: here, or in the EXAMPLES folder.
70 ' (|CD prints a message if there is no such folder.)
80 |CD,"EXAMPLES"
90 MODE 1:INK 0,1:INK 1,24:INK 2,20:INK 3,6:BORDER 1
100 PAPER 0:PEN 1:SPEED INK 10,10:ORIGIN 0,0
110 PEN 2:PRINT "Locomotive BASIC for the Spectrum Next"
120 PRINT STRING$(38,"-"):PEN 1:PRINT
130 RESTORE 500
140 FOR i=1 TO 10
150 READ f$,d$
160 PEN 3:PRINT i MOD 10;:PEN 1:PRINT f$;TAB(13);d$
170 NEXT
180 PRINT:PRINT "Press 1 to 9 or 0 (ESC to stop)."
190 PRINT "LIST and LOAD them to see how they work."
200 k$=INKEY$:IF k$<"0" OR k$>"9" THEN 200
210 RESTORE 500
220 k=VAL(k$):IF k=0 THEN k=10
225 FOR i=1 TO k:READ f$,d$:NEXT
230 menu=1
240 CHAIN f$
500 DATA TEXT,"Modes, colours, windows"
510 DATA GRAPHICS,"Lines, circles, FILL, TAG"
520 DATA SOUND,"Notes, envelopes, chords"
530 DATA TUNE,"Ode to Joy"
540 DATA KEYS,"Keyboard and joystick"
550 DATA EVENTS,"Timers, ON BREAK, ON SQ"
560 DATA FILES,"Files on the SD card"
570 DATA MATHS,"Functions, arrays, strings"
580 DATA SPRITES,"CPC Plus colours, sprites"
590 DATA CPCMAN,"A maze chase game"
