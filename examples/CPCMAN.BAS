10 ' CPCMAN.BAS - a maze chase on the Next's CPC Plus commands
11 ' Created with Claude Opus 5.5
12 ' Guided by Brett Hallen, Dec 2026
20 ' CPC-Man, a little chomping robot, collects the data bits on a
30 ' circuit board while three bugs chase him. A capacitor (a big
40 ' dot) charges him up for a while: the bugs turn blue, slow
50 ' down, and he can zap them. Clear the board for the next one.
60 ' It uses the NEXT ROM's commands: |SPRDEF, |SPRITE, |SPRHIT
70 ' (CPC Plus sprites), |PALETTE (Plus colours, flashing),
80 ' |TURBO (CPU speed) and |DATE, |TIMES (the Next's clock).
90 ' Keys: cursor keys or Q A O P, or a joystick.
100 DEFINT a-z:MEMORY &7FFF:tb=3:|TURBO,tb
110 DIM m(19,11),dx(3),dy(3),ex(3),ey(3),ed(3),bf(3),bh(3)
120 FOR d=0 TO 3:READ dx(d),dy(d):NEXT:DATA 1,0,0,1,-1,0,0,-1
130 ' (d = 0 right, 1 down, 2 left, 3 up; (d+2) MOD 4 = back)
140 h%=0:dd%=0:mm%=0:yy%=0:t$=SPACE$(8):hi!=0:ch=300
150 MODE 1:GOSUB 7900:PEN 1:LOCATE 12,12:PRINT "Building sprites..."
160 GOSUB 5000:GOSUB 6000
170 '
200 ' --- the title page ---
210 MODE 1:GOSUB 7900:PAPER 0
220 FOR b=0 TO 3:|SPRITE,b,0,0,0:NEXT
230 PEN 1:LOCATE 14,2:PRINT "C P C - M A N"
240 PEN 2:LOCATE 4,4:PRINT "a maze chase with CPC Plus sprites"
250 ' mag &E: four times as wide and twice as tall as mag 5
260 |SPRDEF,0,&8100:|SPRITE,0,288,40,&E
270 RESTORE 8400:FOR b=1 TO 3:READ n$,d$
280 |SPRDEF,b,&8500+(b-1)*512:|SPRITE,b,96,64+b*24,5
290 PEN 2:LOCATE 10,9+3*b:PRINT n$:PEN 1:LOCATE 10,10+3*b:PRINT d$:NEXT
300 PEN 1:LOCATE 7,21:PRINT USING "High score ######";hi!
310 LOCATE 3,24:PRINT "SPACE/fire: play  T: speed  X: stop";
320 GOSUB 380:LOCATE 7,23:|TURBO
330 ' a little tune, queued: it plays while we wait for a key
340 RESTORE 8200:FOR i=1 TO 5:READ p,l:SOUND 1,p,l,12:SOUND 2,p*2,l,8:NEXT
350 tt!=TIME
360 k$=UPPER$(INKEY$):j=JOY(0):IF k$=" " OR (j AND 16) THEN 1000
370 IF k$="T" THEN tb=4-tb:|TURBO,tb:LOCATE 7,23:|TURBO
372 IF k$="X" THEN 9900
374 IF TIME>tt! THEN tt!=TIME+300:GOSUB 380
376 GOTO 360
380 ' the Next's clock: |DATE gives 0s if there is none
390 |DATE,@dd%,@mm%,@yy%:LOCATE 7,22
400 IF yy%=0 THEN PRINT "(no clock set)":RETURN
410 |TIMES,@t$:PRINT "Time now ";t$:RETURN
420 '
1000 ' --- a new game ---
1010 sc!=0:lives=3:lv=1:pt!=TIME
1100 ' --- a new board, full of data bits ---
1110 MODE 1:GOSUB 7900:RESTORE 8000:nd=0
1120 FOR r=0 TO 11:READ a$:FOR c=0 TO 19
1130 k=INSTR(" #.o",MID$(a$,c+1,1))-1:m(c,r)=k:IF k>1 THEN nd=nd+1
1140 NEXT c,r
1150 GOSUB 7000
1160 ' the bugs get faster: they miss one step in bk
1170 bk=MIN(3+lv,12):fd!=300*MAX(3,9-lv)
1180 RESTORE 8200:FOR i=1 TO 5:READ p,l:SOUND 1,p,l,12:NEXT
1200 ' --- CPC-Man and the bugs to their places ---
1210 ex(0)=36:ey(0)=32:ed(0)=2:RESTORE 8500
1220 FOR b=1 TO 3:READ ex(b),ey(b),ed(b):bf(b)=0:bh(b)=b*12-12:NEXT
1230 fr=0:fl=0:dead=0:sn=0:|PALETTE,23,&F
1240 |SPRDEF,0,&8000:FOR b=1 TO 3:|SPRDEF,b,&8500+(b-1)*512:NEXT
1250 FOR b=0 TO 3:|SPRITE,b,ex(b)*8,ey(b)*4,5:NEXT
1260 GOSUB 7500:PAPER 2:PEN 0:LOCATE 18,14:PRINT "READY!";
1270 t!=TIME+600:WHILE TIME<t!:WEND:LOCATE 18,14:PRINT "      ";:PAPER 0
1280 nt!=TIME
2000 ' --- the game: a step every 2 frames (12 ticks of TIME), so
2010 ' it plays the same at any CPU speed fast enough to keep up ---
2020 WHILE TIME<nt!:WEND:nt!=nt!+12:IF TIME>nt!+24 THEN nt!=TIME
2030 sn=sn+1:GOSUB 3000
2040 FOR b=1 TO 3:GOSUB 3500:NEXT
2050 ' |SPRHIT sets h% to -1 if two sprites overlap
2060 FOR b=1 TO 3:|SPRHIT,0,b,@h%:IF h% THEN GOSUB 4000
2070 NEXT:IF dead THEN GOSUB 4500:IF lives=0 THEN 4900 ELSE 1200
2080 IF nd=0 THEN 4700
2090 IF fr THEN IF TIME>fe! THEN GOSUB 4300 ELSE IF fl=0 AND TIME>fe!-600 THEN fl=1:|PALETTE,23,&F,&FFF
2100 IF sn MOD 25=0 THEN GOSUB 7500
2110 GOTO 2020
3000 ' --- CPC-Man: the keys, then a step ---
3010 j=JOY(0):w=-1
3020 IF INKEY(1)>=0 OR INKEY(27)>=0 OR (j AND 8) THEN w=0
3030 IF INKEY(2)>=0 OR INKEY(69)>=0 OR (j AND 2) THEN w=1
3040 IF INKEY(8)>=0 OR INKEY(34)>=0 OR (j AND 4) THEN w=2
3050 IF INKEY(0)>=0 OR INKEY(67)>=0 OR (j AND 1) THEN w=3
3060 x=ex(0):y=ey(0):d=ed(0)
3070 IF (x OR y) AND 3 THEN 3150
3080 ' on a tile: eat what is there, then turn if he can
3090 c=x\4:r=y\4:k=m(c,r):IF k>1 THEN GOSUB 3300
3100 IF w>=0 THEN IF m(c+dx(w),r+dy(w))<>1 THEN d=w
3110 IF m(c+dx(d),r+dy(d))=1 THEN 3200
3120 GOTO 3160
3150 IF w=(d+2) MOD 4 THEN d=w
3160 ex(0)=x+dx(d):ey(0)=y+dy(d):ed(0)=d
3170 ' a sprite shows its own pattern: |SPRDEF again to animate
3175 ' (every other step: each | command takes about 0.5 ms)
3180 IF sn AND 1 THEN pf=1-pf:|SPRDEF,0,&8000+pf*(1+d)*256
3190 |SPRITE,0,ex(0)*8,ey(0)*4
3200 RETURN
3300 ' eat a data bit (k=2) or a capacitor (k=3)
3310 m(c,r)=0:nd=nd-1:PAPER 0
3320 LOCATE c*2+1,r*2+1:PRINT "  ";:LOCATE c*2+1,r*2+2:PRINT "  ";
3330 IF k=3 THEN 3360
3340 sc!=sc!+10:ch=500-ch:SOUND 129,ch,3,10
3350 RETURN
3360 sc!=sc!+50:SOUND 129,400,25,12,0,1
3370 fr=1:fe!=TIME+fd!:fl=0:ek=0:|PALETTE,23,&F
3380 FOR b=1 TO 3:IF bh(b)=0 THEN bf(b)=1:ed(b)=(ed(b)+2) MOD 4:|SPRDEF,b,&8B00
3390 NEXT:RETURN
3500 ' --- bug b: a step, choosing a way on each tile ---
3510 IF bh(b) THEN bh(b)=bh(b)-1:RETURN
3520 IF bf(b) THEN IF sn AND 1 THEN RETURN
3530 IF bf(b)=0 AND sn MOD bk=0 THEN RETURN
3540 x=ex(b):y=ey(b):d=ed(b)
3550 IF ((x OR y) AND 3)=0 THEN c=x\4:r=y\4:GOSUB 3700
3560 ex(b)=x+dx(d):ey(b)=y+dy(d):ed(b)=d
3570 IF sn MOD 4=b THEN |SPRDEF,b,&8500+(((b-1)*(1-bf(b))+3*bf(b))*2+(sn\4 AND 1))*256
3580 |SPRITE,b,ex(b)*8,ey(b)*4
3590 RETURN
3700 ' which way: never back, never into a wall
3710 tx=ex(0)\4:ty=ey(0)\4:best=-1:bd=32000
3720 ' a blue bug, and Glitch most of the time, just wander
3730 IF bf(b) OR (b=2 AND RND<0.7) THEN 3800
3740 ' Byte aims 3 tiles ahead of CPC-Man; Spark aims at him
3750 IF b=3 THEN tx=tx+3*dx(ed(0)):ty=ty+3*dy(ed(0))
3760 FOR k=0 TO 3:IF k=(d+2) MOD 4 THEN 3790
3770 IF m(c+dx(k),r+dy(k))=1 THEN 3790
3780 v=(c+dx(k)-tx)^2+(r+dy(k)-ty)^2:IF v<bd THEN bd=v:best=k
3790 NEXT
3795 IF best<0 THEN best=(d+2) MOD 4
3797 d=best:RETURN
3800 k=INT(RND*4):FOR i=1 TO 4:k=(k+1) MOD 4
3810 IF k<>(d+2) MOD 4 THEN IF m(c+dx(k),r+dy(k))<>1 THEN best=k:i=4
3820 NEXT:GOTO 3795
4000 ' --- CPC-Man meets bug b ---
4010 IF bh(b) THEN RETURN
4020 IF bf(b)=0 THEN dead=1:RETURN
4030 ' a blue bug: zapped! 200, 400, 800 points; it goes home
4040 ek=ek+1:sc!=sc!+100*2^ek:SOUND 130,300,15,15,0,2
4050 bf(b)=0:bh(b)=40:ex(b)=40:ey(b)=12:ed(b)=3
4060 |SPRDEF,b,&8500+(b-1)*512:|SPRITE,b,0,0,0:RETURN
4300 ' the charge has run out: the bugs are dangerous again
4310 fr=0:|PALETTE,23,&F:FOR b=1 TO 3:IF bf(b) THEN bf(b)=0:|SPRDEF,b,&8500+(b-1)*512
4320 NEXT:RETURN
4500 ' --- caught: CPC-Man spins and is gone ---
4510 SOUND 129,100,90,15,0,3:FOR b=1 TO 3:|SPRITE,b,0,0,0:NEXT
4520 FOR i=0 TO 11:|SPRDEF,0,&8100+(i MOD 4)*256:t!=TIME+24:WHILE TIME<t!:WEND:NEXT
4530 |SPRITE,0,0,0,0:lives=lives-1:GOSUB 4300:GOSUB 7500
4540 t!=TIME+300:WHILE TIME<t!:WEND:RETURN
4700 ' --- every bit collected: the board flashes, then the next ---
4710 |SPRCLEAR:GOSUB 4300:|PALETTE,2,&6C2,&FFF
4720 RESTORE 8300:FOR i=1 TO 8:READ p:SOUND 1,p,12,12:NEXT
4730 t!=TIME+600:WHILE TIME<t!:WEND
4740 lv=lv+1:GOTO 1100
4900 ' --- game over ---
4910 |SPRCLEAR:PAPER 2:PEN 0:LOCATE 16,14:PRINT "GAME OVER";
4920 IF sc!>hi! THEN hi!=sc!:LOCATE 16,15:PRINT "HIGH SCORE";
4930 PAPER 0:t!=TIME+900:WHILE TIME<t!:WEND:GOTO 200
5000 ' --- the sprites: 16 x 16 pixels, a byte each (pen 0 clear) ---
5010 ' CPC-Man, a round robot, at &8000: shut, then chomping right,
5020 ' down, left, up (the way dx(d),dy(d) points, d=frame-1).
5030 ' i, j: from the middle; al: along the way he looks, ac across.
5040 FOR f=0 TO 4:a=&8000+f*256:u=1:v=0:IF f THEN u=dx(f-1):v=dy(f-1)
5050 FOR y=0 TO 15:FOR x=0 TO 15:p=0:i=2*x-15:j=2*y-15
5060 al=i*u+j*v:ac=j*u*u-i*v:q=i*i+j*j
5070 IF q<=225 THEN p=1:IF q>150 THEN p=2
5080 IF f>0 AND al>0 AND ABS(ac)*5<al*4 THEN p=0
5090 IF p>0 AND (al-1)^2+(ac+8)^2<10 THEN p=3
5100 POKE a+y*16+x,p:NEXT x,y,f
5110 ' a bug at &8500 (two frames: the legs move): pen 4 (red)
5120 FOR k=0 TO 1:a=&8500+k*256
5130 FOR y=0 TO 15:FOR x=0 TO 15:p=0:i=2*x-15:j=2*y-17
5140 IF i*i*25+j*j*36<3600 THEN p=4
5150 IF y>12 AND x>2 AND x<13 AND (x-3-k) MOD 4=0 THEN p=4
5160 IF y>0 AND y<4 AND (x=y+2 OR x=13-y) THEN p=4
5170 IF y>4 AND y<8 AND (x=5 OR x=6 OR x=9 OR x=10) THEN p=8
5180 IF y=7 AND (x=6 OR x=10) THEN p=9
5190 POKE a+y*16+x,p:NEXT x,y,k
5200 ' copies in pens 5 (green), 6 (magenta), 7 (blue: charged)
5210 FOR ci=1 TO 3:FOR k=0 TO 1:a=&8500+k*256:a2=&8500+(ci*2+k)*256
5220 FOR i=0 TO 255:p=PEEK(a+i):IF p=4 THEN p=4+ci
5230 POKE a2+i,p:NEXT i,k,ci:RETURN
6000 ' --- the board's characters, and envelopes for the sounds ---
6010 ' a data bit and a capacitor, each 2 x 2 characters
6020 SYMBOL 240,0,0,0,0,0,0,3,3:SYMBOL 241,0,0,0,0,0,0,&C0,&C0
6030 SYMBOL 242,3,3:SYMBOL 243,&C0,&C0
6040 SYMBOL 244,0,0,0,0,3,7,15,15:SYMBOL 245,0,0,0,0,&C0,&E0,&F0,&F0
6050 SYMBOL 246,15,15,7,3:SYMBOL 247,&F0,&F0,&E0,&C0
6060 w$=STRING$(4,143):FOR i=240 TO 247:w$=w$+CHR$(i):NEXT
6070 ENT 1,25,-8,1:ENT 2,15,-15,1:ENT 3,90,3,1
6080 RETURN
7000 ' --- draw the board: tracks pen 2, bits pen 1, capacitors pen 3
7010 ' a row at a time: CHR$(15)+CHR$(n) in a string sets the pen
7020 CLS:FOR r=0 TO 11:a$="":b$="":FOR c=0 TO 19:k=m(c,r)
7030 IF k=0 THEN a$=a$+"  ":b$=b$+"  ":GOTO 7045
7040 q$=CHR$(15)+CHR$(ASC(MID$("213",k,1))-48):a$=a$+q$+MID$(w$,k*4-3,2):b$=b$+q$+MID$(w$,k*4-1,2)
7045 NEXT c:LOCATE 1,r*2+1:PRINT a$;:LOCATE 1,r*2+2:PRINT b$;:NEXT r
7050 ' the chip in the middle
7060 PAPER 2:PEN 0:LOCATE 17,11:PRINT "CPC-MAN";:LOCATE 17,12:PRINT "Z80 CPU";:PAPER 0
7070 RETURN
7500 ' --- the bottom line: score, high score, level, lives, time ---
7510 t=(TIME-pt!)/300:PEN 1:PAPER 0:LOCATE 1,25
7520 PRINT USING "SCORE ######  HI ######";sc!;hi!;
7530 PRINT USING "  LV##  x#  ";lv;lives;
7540 PRINT RIGHT$(" "+MID$(STR$(t\60),2),2);":";RIGHT$("0"+MID$(STR$(t MOD 60),2),2);
7550 RETURN
7900 ' --- Plus colours (&GRB): board, bits, tracks, capacitors ---
7910 |PALETTE,0,&301:|PALETTE,1,&EF6:|PALETTE,2,&6C2:|PALETTE,3,&F0F,&FFF
7920 |PALETTE,16,&100
7930 ' sprite pens 1-10: yellow, orange, visor, red, green, magenta,
7940 ' blue, white, black, grey (|PALETTE 17-26)
7950 RESTORE 8600:FOR p=17 TO 26:READ g:|PALETTE,p,g:NEXT:RETURN
8000 DATA "####################"
8010 DATA "#o.......##.......o#"
8020 DATA "#.##.###....###.##.#"
8030 DATA "#.##.#........#.##.#"
8040 DATA "#....#.######.#....#"
8050 DATA "###.##.######.##.###"
8060 DATA "###....######....###"
8070 DATA "###.##.######.##.###"
8080 DATA "#...#..........#...#"
8090 DATA "#.#.#.###..###.#.#.#"
8100 DATA "#o................o#"
8110 DATA "####################"
8200 ' tune: period, length (1/100 s)
8210 DATA 190,20,159,20,119,40,142,20,159,40
8300 DATA 239,213,190,159,190,159,127,119
8400 DATA "SPARK","chases you, wherever you go"
8410 DATA "GLITCH","goes wherever it likes"
8420 DATA "BYTE","heads you off at the next turn"
8500 ' the bugs' tiles (x4) and ways
8510 DATA 36,12,2,40,12,0,44,12,0
8600 DATA &FF0,&8F0,&004,&0F0,&F20,&0FF,&00F,&FFF,&000,&888
9900 ' --- the end: everything back as it was ---
9910 |SPRCLEAR:|TURBO,3:MODE 1:INK 0,1:INK 1,24:INK 2,20:INK 3,6:BORDER 1
9920 LOCATE 1,25:PRINT "End of CPCMAN.BAS";
9930 IF menu! THEN CHAIN "MENU"
9940 END
