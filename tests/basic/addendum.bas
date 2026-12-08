' The examples in docs/ADDENDUM.md, run as they are printed there (with the
' runner's clock at 2026-12-07 22:14:00 and an SD card folder). Checks: the
' values they give, no BASIC error (ON ERROR counts any), and the runner's
' --expect on the last screen ("Speed is 7MHz" from |TURBO in a program).
'
' Created with Claude Opus 5.5
' Guided by Brett Hallen, Dec 2026
10 MEMORY &8FFF:POKE &9F00,0:e=0:ON ERROR GOTO 900
20 d%=0:mo%=0:y%=0
30 |DATE,@d%,@mo%,@y%
40 IF y%=0 THEN PRINT "No clock" ELSE PRINT d%;mo%;y%
50 IF d%<>7 OR mo%<>12 OR y%<>2026 THEN e=e+1:POKE &9F01+e,1
60 h%=0:m%=0:s%=0
70 |TIME,@h%,@m%,@s%
80 PRINT "It is";h%;"hours";m%;"minutes"
90 IF h%<>22 OR m%<14 OR m%>17 THEN e=e+1:POKE &9F01+e,2
100 t$=SPACE$(8)
110 |TIMES,@t$
120 PRINT "The time is ";t$
130 IF LEFT$(t$,3)<>"22:" THEN e=e+1:POKE &9F01+e,3
140 MODE 0
150 FOR p=1 TO 15:PEN p:PRINT "Pen";p:|PALETTE,p,p*&100:NEXT
160 |PALETTE,16,&00F,&FFF
170 FOR y=0 TO 15:FOR x=0 TO 15
180 POKE &9000+y*16+x,1+(x+y) MOD 15
190 NEXT:NEXT
200 |SPRDEF,0,&9000
210 |SPRITE,0,304,92
220 FOR x=0 TO 608 STEP 4
230 |SPRITE,0,x,92:FRAME
240 NEXT
250 |SPRITE,1,600,92,5:r%=0
260 |SPRHIT,0,1,@r%
270 IF r% THEN PRINT "Crash!" ELSE e=e+1:POKE &9F01+e,4
280 SAVE "BALL.SPR",B,&9000,256
290 |SPRLOAD,"BALL.SPR",1
300 |SPRITE,0,304,92,5:|SPRITE,1,320,100,&A:|SPRITE,2,0,0,&E:|SPRITE,3,40,40,&F
310 |SPRCLEAR
320 |CD,"/":|CD:|DIR:|USER,3:|A:|B:|DRIVE:|CPM:|DISC
330 INK 1,24:BORDER 1:MODE 1:|TURBO,1:|TURBO:|FAST
340 POKE &9F01,e:POKE &9F00,&AA:END
900 e=e+1:POKE &9F01+e,100+ERR:RESUME NEXT
