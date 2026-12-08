10 ' FILES.BAS - files on the SD card
11 ' Created with Claude Opus 5.5
12 ' Guided by Brett Hallen, Dec 2026
20 ' Files go in the current folder: |CD on its own shows it,
30 ' |CD,"name" changes it. CAT and |DIR list it.
40 ' This program writes SCORES.TXT and BYTES.BIN and then
50 ' deletes them again.
60 MEMORY &8FFF:' keep &9000 upwards free for the binary part
70 MODE 1:ON ERROR GOTO 900
80 PRINT "The current folder is ";:|CD
90 '
100 ' --- an ASCII data file: OPENOUT, PRINT #9 or WRITE #9 ---
110 ' Stream #9 is the file. WRITE puts strings in quotes and
120 ' commas between items, so INPUT #9 can read them back.
130 OPENOUT "scores.txt"
140 FOR i=1 TO 5:READ n$,sc:WRITE #9,n$,sc:NEXT
150 CLOSEOUT
160 DATA Amy,1200,Bob,950,Cat,1500,Dan,700,Eve,1100
170 PRINT "Wrote SCORES.TXT"
180 '
190 ' --- read it back: OPENIN, INPUT #9, EOF, CLOSEIN ---
200 OPENIN "scores.txt"
210 WHILE NOT EOF
220 INPUT #9,n$,sc:PRINT "  ";n$;TAB(10);sc
230 WEND
240 CLOSEIN
250 '
260 ' --- a binary file: SAVE "name",B,start,length and LOAD ---
270 FOR i=0 TO 255:POKE &9000+i,i:NEXT
280 SAVE "bytes",B,&9000,256
290 PRINT "Saved 256 bytes from &9000 as BYTES.BIN"
300 FOR i=0 TO 255:POKE &9000+i,0:NEXT
310 ' LOAD "name",address loads it somewhere else if you like
320 LOAD "bytes",&9000
330 ok=1:FOR i=0 TO 255:IF PEEK(&9000+i)<>i THEN ok=0
340 NEXT
350 IF ok THEN PRINT "Loaded back: all 256 bytes match" ELSE PRINT "Loaded back: different!"
360 '
370 ' --- the folder: |DIR with a pattern (* and ? wildcards) ---
380 PRINT:|DIR,"*.TXT":|DIR,"BYTES.*"
390 '
400 ' --- a file that is not there: ERR 32, DERR says why ---
410 PRINT "Opening NOFILE.TXT:"
420 OPENIN "nofile.txt"
430 '
440 ' --- tidy up: |ERA deletes (wildcards allowed) ---
450 ' Saving over a file keeps the old one as .BAK, so the
460 ' pattern takes those too.
470 |ERA,"SCORES.*":|ERA,"BYTES.*"
480 PRINT "Deleted them again."
490 GOTO 9900
900 ' errors come here: ERR 32 is a disc (SD card) error
910 IF ERR=32 THEN PRINT "Disc error, DERR =";DERR:RESUME NEXT
920 PRINT "Error";ERR;"in line";ERL:RESUME 9900
9900 ' the end: back to the menu if MENU.BAS started us
9910 PRINT:PRINT "End of FILES.BAS";
9920 IF menu THEN t=TIME+600:WHILE INKEY$="" AND TIME<t:WEND:CHAIN "MENU"
9930 END
