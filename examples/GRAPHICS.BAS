10 ' GRAPHICS.BAS - PLOT, DRAW, circles, FILL, ORIGIN, XOR and TAG
11 ' Created with Claude Opus 5.5
12 ' Guided by Brett Hallen, Dec 2026
20 ' The graphics screen is 640 x 400 points in every mode, with
30 ' (0,0) at the bottom left. PLOT x,y,pen sets a point; DRAW
40 ' x,y,pen draws a line from the graphics cursor to x,y.
50 MODE 1:INK 0,1:INK 1,24:INK 2,20:INK 3,6
60 '
70 ' --- PLOT: random points ---
80 PRINT "PLOT: points"
90 FOR i=1 TO 300:PLOT RND*640,RND*380,1+INT(RND*3):NEXT
100 w=600:GOSUB 9000
110 '
120 ' --- DRAW and DRAWR (relative): lines ---
130 CLS:PRINT "DRAW: lines"
140 FOR x=0 TO 640 STEP 20
150 MOVE 320,0:DRAW x,380,1+(x/20) MOD 3
160 NEXT
170 ' DRAWR draws relative to where the cursor is: a box
180 MOVE 220,100:DRAWR 200,0,1:DRAWR 0,120:DRAWR -200,0:DRAWR 0,-120
190 w=600:GOSUB 9000
200 '
210 ' --- circles from SIN and COS, filled with FILL ---
220 ' ORIGIN x,y moves (0,0), so each circle is drawn round 0,0.
230 CLS:PRINT "Circles, ORIGIN and FILL"
240 DEG
250 FOR i=1 TO 5
260 ORIGIN 60+i*90,100+i*40
270 r=20+i*8:c=1+i MOD 3:GOSUB 800
280 ' FILL pen fills outwards from the graphics cursor
290 MOVE 0,0:FILL 1+(i+1) MOD 3
300 NEXT
310 ORIGIN 0,0
320 w=600:GOSUB 9000
330 '
340 ' --- XOR: the 4th DRAW parameter is the ink mode ---
350 ' 0 normal, 1 XOR, 2 AND, 3 OR. Drawing the same line twice
360 ' in XOR mode puts the screen back as it was.
370 CLS:PRINT "XOR: a line that sweeps round"
380 ORIGIN 320,200
390 FOR i=1 TO 20:MOVE 0,0:DRAW 0,RND*150,3:NEXT
400 FOR a=0 TO 720 STEP 6
410 x=150*COS(a):y=150*SIN(a)
420 MOVE 0,0:DRAW x,y,1,1
430 FRAME
440 MOVE 0,0:DRAW x,y,1,1
450 NEXT
460 ORIGIN 0,0
470 '
480 ' --- TAG: PRINT at the graphics cursor, to the point ---
490 ' End each PRINT with ; under TAG, or the CR and LF show.
500 ' CHR$(23);CHR$(1) is XOR mode too (as DRAW ...,1 left it):
510 ' printing "Hello" twice in one place rubs it out again.
520 CLS:PRINT "TAG: text anywhere";
530 PRINT CHR$(23);CHR$(1);
540 x=0:y=300:dx=6:dy=-4
550 FOR i=1 TO 150
560 TAG:MOVE x,y:PRINT "Hello";
570 FRAME
580 MOVE x,y:PRINT "Hello";:TAGOFF
590 x=x+dx:y=y+dy
600 IF x<0 OR x>540 THEN dx=-dx
602 IF y<32 OR y>380 THEN dy=-dy
604 NEXT
606 TAG:MOVE x,y:PRINT "Hello";:TAGOFF
608 PRINT CHR$(23);CHR$(0);
610 RAD
620 GOTO 9900
800 ' a circle of radius r round (0,0) in pen c
810 MOVE r,0
820 FOR a=0 TO 360 STEP 10:DRAW r*COS(a),r*SIN(a),c:NEXT
830 RETURN
9000 ' wait for a key, or w/300 seconds
9010 t=TIME+w:WHILE INKEY$="" AND TIME<t:WEND:RETURN
9900 ' the end: back to the menu if MENU.BAS started us
9910 LOCATE 1,25:PRINT "End of GRAPHICS.BAS";
9920 IF menu THEN w=600:GOSUB 9000:CHAIN "MENU"
9930 END
