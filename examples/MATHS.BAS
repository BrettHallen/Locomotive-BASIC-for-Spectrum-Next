10 ' MATHS.BAS - DEF FN, arrays, strings, RND and a TIME benchmark
11 ' Created with Claude Opus 5.5
12 ' Guided by Brett Hallen, Dec 2026
20 MODE 2
30 '
40 ' --- DEF FN: functions of your own ---
50 DEF FNarea(r)=PI*r*r
60 DEF FNhyp(a,b)=SQR(a*a+b*b)
70 DEF FNc2f(c)=c*9/5+32
80 PRINT "DEF FN:  area of a circle of radius 3 =";FNarea(3)
90 PRINT "         hypotenuse of 3 and 4 =";FNhyp(3,4)
100 PRINT "         100 C is";FNc2f(100);"F"
110 '
120 ' --- arrays: DIM, then sort 12 random numbers ---
130 ' RANDOMIZE TIME gives different numbers each run.
140 RANDOMIZE TIME
150 DIM n(12)
160 FOR i=1 TO 12:n(i)=INT(RND*100):NEXT
170 PRINT:PRINT "Random: ";:FOR i=1 TO 12:PRINT n(i);:NEXT:PRINT
180 ' a bubble sort: swap neighbours until all are in order
190 FOR i=1 TO 11:FOR j=1 TO 12-i
200 IF n(j)>n(j+1) THEN t=n(j):n(j)=n(j+1):n(j+1)=t
210 NEXT:NEXT
220 PRINT "Sorted: ";:FOR i=1 TO 12:PRINT n(i);:NEXT:PRINT
230 '
240 ' --- RND: roll two dice 600 times and count the totals ---
250 DIM tot(12)
260 FOR i=1 TO 600:d=INT(RND*6)+INT(RND*6)+2:tot(d)=tot(d)+1:NEXT
270 PRINT:PRINT "Two dice, 600 rolls:"
280 FOR d=2 TO 12:PRINT USING "##";d;:PRINT " ";STRING$(tot(d)/4,"*");tot(d):NEXT
290 '
300 ' --- strings ---
310 a$="Locomotive BASIC"
320 PRINT:PRINT "a$ = ";CHR$(34);a$;CHR$(34);", LEN(a$) =";LEN(a$)
330 PRINT "LEFT$(a$,4) = ";LEFT$(a$,4);"   RIGHT$(a$,5) = ";RIGHT$(a$,5);
340 PRINT "   MID$(a$,5,6) = ";MID$(a$,5,6)
350 PRINT "UPPER$ = ";UPPER$(a$);"   LOWER$ = ";LOWER$(a$);
360 PRINT "   INSTR(a$,";CHR$(34);"BASIC";CHR$(34);") =";INSTR(a$,"BASIC")
370 b$="":FOR i=LEN(a$) TO 1 STEP -1:b$=b$+MID$(a$,i,1):NEXT
380 PRINT "Backwards: ";b$;"   HEX$(255) = ";HEX$(255);"   BIN$(10) = ";BIN$(10)
390 PRINT "STR$(PI) = ";STR$(PI);"   VAL('12.5')*2 =";VAL("12.5")*2
400 '
410 ' --- TIME counts in 1/300 s: how fast is a loop? ---
420 ' Integer variables (name%) are faster than real ones.
430 PRINT
440 t=TIME:FOR i=1 TO 2000:x=x+1:NEXT:t=TIME-t
450 PRINT "2000 times x=x+1 took";t/300;"seconds"
460 t=TIME:FOR i%=1 TO 2000:x%=x%+1:NEXT:t=TIME-t
470 PRINT "2000 times x%=x%+1 took";t/300;"seconds"
480 GOTO 9900
9900 ' the end: back to the menu if MENU.BAS started us
9910 PRINT:PRINT "End of MATHS.BAS";
9920 IF menu THEN t=TIME+900:WHILE INKEY$="" AND TIME<t:WEND:CHAIN "MENU"
9930 END
