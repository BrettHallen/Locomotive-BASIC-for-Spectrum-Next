10 ' SPRITES.BAS - CPC Plus colours and hardware sprites
11 ' Created with Claude Opus 5.5
12 ' Guided by Brett Hallen, Dec 2026
20 ' These | commands are the Next's own (the NEXT ROM): they do
30 ' what a CPC Plus's ASIC does, on the Next's hardware.
40 ' Each part waits for a key, or a few seconds, then goes on.
50 '
60 ' --- |PALETTE: 4096 colours ---
70 ' |PALETTE,pen,&GRB gives a pen any of 4096 colours: green, red
80 ' and blue, 0-F each (&F00 green, &0F0 red, &00F blue).
90 MODE 0:BORDER 0:INK 0,0
100 FOR p=1 TO 15:PEN p:PRINT STRING$(20,143);:NEXT
110 PEN 15:LOCATE 1,17:PRINT "|PALETTE: reds"
120 FOR p=1 TO 15:|PALETTE,p,p*&10:NEXT
130 w=600:GOSUB 9000
140 LOCATE 1,17:PRINT "greens, then blues "
150 FOR p=1 TO 15:|PALETTE,p,p*&100:NEXT
160 w=300:GOSUB 9000
170 FOR p=1 TO 15:|PALETTE,p,p:NEXT
180 w=300:GOSUB 9000
190 ' a second colour makes the pen flash, as INK p,a,b does
200 LOCATE 1,17:PRINT "flashing (pens 1-3)"
210 |PALETTE,1,&F00,&00F:|PALETTE,2,&FF0,&0F0:|PALETTE,3,&FFF,&000
220 w=600:GOSUB 9000
230 ' INK gives a pen back to the CPC's 27 colours
240 FOR p=1 TO 15:INK p,p+5:NEXT:INK 1,24
250 '
260 ' --- sprites ---
270 ' A sprite is 16 x 16 pixels, one pen (0-15) a pixel; pen 0 is
280 ' see-through. |SPRDEF,n,address takes 256 bytes, one a pixel,
290 ' row by row. Make a ball: brighter pens near its top left.
300 MODE 1:INK 0,1:INK 1,24:BORDER 1
310 MEMORY &8FFF
320 FOR y=0 TO 15:FOR x=0 TO 15
330 d=(x-7.5)^2+(y-7.5)^2:c=0
340 IF d<60 THEN c=15-INT(SQR((x-5)^2+(y-5)^2)*1.4):c=MAX(c,1)
350 POKE &9000+y*16+x,c
360 NEXT:NEXT
370 FOR n=0 TO 7:|SPRDEF,n,&9000:NEXT
380 ' sprite pens 1-15 are |PALETTE 17-31: yellow to red
390 FOR p=1 TO 15:|PALETTE,16+p,(p-1)*&100+&F0:NEXT
400 ' |SPRITE,n,x,y,mag: x in MODE 2 pixels (0-639), y in lines
410 ' (0-199) from the top left. mag: 5 normal, 0 hidden, &E big.
420 PRINT "|SPRITE: 8 balls over the text screen"
430 PRINT "|SPRHIT: does ball 0 touch another?"
440 DIM x(7),y(7),dx(7),dy(7):r%=0
450 FOR n=0 TO 7:x(n)=RND*560:y(n)=20+RND*140
460 dx(n)=(4+RND*8)*SGN(RND-0.5):dy(n)=(2+RND*4)*SGN(RND-0.5):NEXT
470 |SPRITE,0,x(0),y(0),&E
480 t=TIME+3000
490 FOR n=0 TO 7
500 x(n)=x(n)+dx(n):IF x(n)<0 OR x(n)>576 THEN dx(n)=-dx(n)
510 y(n)=y(n)+dy(n):IF y(n)<16 OR y(n)>168 THEN dy(n)=-dy(n)
520 |SPRITE,n,x(n),y(n)
530 NEXT
540 h=0:FOR n=1 TO 7:|SPRHIT,0,n,@r%:IF r% THEN h=n
550 NEXT
560 LOCATE 1,4:IF h THEN PRINT "Ball 0 hits ball";h;" " ELSE PRINT SPACE$(20)
570 FRAME:IF INKEY$="" AND TIME<t THEN 490
580 ' |SPRCLEAR hides them all
590 |SPRCLEAR
600 GOTO 9900
9000 ' wait for a key, or w/300 seconds
9010 t=TIME+w:WHILE INKEY$="" AND TIME<t:WEND:RETURN
9900 ' the end: back to the menu if MENU.BAS started us
9910 LOCATE 1,25:PRINT "End of SPRITES.BAS";
9920 IF menu THEN w=600:GOSUB 9000:CHAIN "MENU"
9930 END
