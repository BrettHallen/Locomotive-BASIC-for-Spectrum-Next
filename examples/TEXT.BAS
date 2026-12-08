10 ' TEXT.BAS - screen modes, pens and inks, windows and LOCATE
11 ' Created with Claude Opus 5.5
12 ' Guided by Brett Hallen, Dec 2026
20 ' Each part waits for a key, or a few seconds, then goes on.
30 '
40 ' --- the three screen modes ---
50 ' MODE 0: 20 columns, 16 pens. MODE 1: 40 columns, 4 pens.
60 ' MODE 2: 80 columns, 2 pens. All have 25 rows.
70 FOR m=0 TO 2
80 READ wide,pens
90 MODE m
100 PRINT "MODE";m;"-";wide;"columns,";pens;"pens"
110 PRINT
120 FOR p=1 TO pens-1:PEN p:PRINT "Pen";p:NEXT
130 PEN 1:PRINT:PRINT "Press a key";
140 w=900:GOSUB 9000
150 NEXT
160 DATA 20,16,40,4,80,2
170 '
180 ' --- PEN, PAPER and INK ---
190 ' PEN n chooses the pen for the text, PAPER n the background.
200 ' INK n,c gives pen n one of the 27 colours (0-26).
210 MODE 1:INK 0,1:INK 1,24:INK 2,20:INK 3,6
220 PRINT "PEN 1 on PAPER 0"
230 PAPER 2:PEN 0:PRINT " PEN 0 on PAPER 2 ":PAPER 0:PEN 1
240 PRINT:PRINT "INK 3 goes through all 27 colours:"
250 PEN 3:PRINT STRING$(30,143):PEN 1
260 FOR c=0 TO 26:INK 3,c:LOCATE 32,4:PRINT c;" "
270 w=30:GOSUB 9000:NEXT
280 ' INK n,a,b flashes pen n between colours a and b;
290 ' SPEED INK sets how long each lasts (in 1/50 s).
300 INK 3,6,24:SPEED INK 15,15
310 PRINT:PEN 3:PRINT "Pen 3 now flashes red and yellow":PEN 1
320 PRINT:PRINT "Press a key";
330 w=900:GOSUB 9000
340 INK 3,6:SPEED INK 10,10
350 '
360 ' --- WINDOW: up to 8 text windows (streams #0 to #7) ---
370 ' WINDOW #s,left,right,top,bottom. Each scrolls on its own.
380 MODE 1
390 PRINT "Two windows, #1 and #2:"
400 WINDOW #1,2,19,4,20:PAPER #1,2:PEN #1,0:CLS #1
410 WINDOW #2,22,39,4,20:PAPER #2,3:PEN #2,1:CLS #2
420 FOR i=1 TO 40
430 PRINT #1,"Left";i
440 PRINT #2,i;"squared";i*i
450 NEXT
460 LOCATE 1,23:PRINT "Press a key";
470 w=900:GOSUB 9000
480 '
490 ' --- LOCATE column,row moves the text cursor ---
500 MODE 1
510 FOR i=1 TO 60
520 LOCATE 1+INT(RND*39),2+INT(RND*22)
530 PEN 1+INT(RND*3):PRINT CHR$(231);
540 NEXT
550 PEN 1:LOCATE 14,12:PRINT " LOCATE 14,12 "
560 LOCATE 1,1:PRINT "Top left";
570 LOCATE 29,25:PRINT "Bottom right";
580 w=900:GOSUB 9000
590 GOTO 9900
9000 ' wait for a key, or w/300 seconds
9010 t=TIME+w:WHILE INKEY$="" AND TIME<t:WEND:RETURN
9900 ' the end: back to the menu if MENU.BAS started us
9910 LOCATE 1,24:PRINT "End of TEXT.BAS";
9920 IF menu THEN w=600:GOSUB 9000:CHAIN "MENU"
9930 END
