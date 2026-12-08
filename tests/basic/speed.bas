' |TURBO,n (n = 0-3: 3.5, 7, 14, 28MHz), |SLOW (7MHz) and |FAST (28MHz), from
' the NEXT ROM. The 300Hz clock and sound run from the video timing, so at
' every speed: 50 FRAMEs advance TIME by 294-300 (see time.bas), a 1-second
' note lasts 300 ticks and AFTER 50 fires after 300 ticks.
' NEXTREG $07 bits 5-4 (read with OUT/INP) show the speed (read up to 3
' times: an interrupt between the OUT and the INP selects another register).
' The runner times the busy loop at 3.5MHz (--timed): TIME must count every
' tick there too.
' In a program setting the speed prints nothing ("Speed now" is for direct
' mode). A speed over 3, a negative one or two parameters: Improper argument.
'
' Created with Claude Opus 5.5
' Guided by Brett Hallen, Dec 2026
10 MEMORY &9EFF:POKE &9F00,0:e=0:CLS
20 FOR sp=0 TO 3:|TURBO,sp:GOSUB 100:NEXT
30 |TURBO,0:POKE &9F05,1:t=TIME:FOR i=1 TO 1000:x=i*2:NEXT:t=TIME-t:POKE &9F05,2
40 POKE &9F06,t MOD 256:POKE &9F07,INT(t/256)
50 |SLOW:sp=1:GOSUB 300:|FAST:sp=3:GOSUB 300
60 n=0:ON ERROR GOTO 400:|TURBO,4:|TURBO,-1:|TURBO,1,2:|TURBO,256:ON ERROR GOTO 0
70 IF n<>4 THEN e=e+1:POKE &9F01+e,20
80 GOSUB 300:IF VPOS(#0)<>1 OR POS(#0)<>1 THEN e=e+1:POKE &9F01+e,21
90 POKE &9F01,e:POKE &9F00,&AA:END
' speed, FRAME, SOUND and AFTER at the speed sp (codes 1-4 + 4*sp)
100 GOSUB 300
110 t=TIME:FOR i=1 TO 50:FRAME:NEXT:t=TIME-t
120 IF t<288 OR t>306 THEN e=e+1:POKE &9F01+e,2+4*sp
130 SOUND 1,478,100,12:t=TIME:WHILE SQ(1)<128:WEND:WHILE SQ(1)>127:WEND:t=TIME-t
140 IF t<288 OR t>312 THEN e=e+1:POKE &9F01+e,3+4*sp
150 f=0:AFTER 50 GOSUB 200:t=TIME:WHILE f=0 AND TIME-t<900:WEND:t=TIME-t
160 IF t<294 OR t>312 THEN e=e+1:POKE &9F01+e,4+4*sp
170 RETURN
200 f=1:RETURN
300 FOR k=1 TO 3:OUT &243B,7:v=INP(&253B) AND &30:IF v=sp*16 THEN k=3
310 NEXT:IF v<>sp*16 THEN e=e+1:POKE &9F01+e,1+4*sp
320 RETURN
400 IF ERR=5 THEN n=n+1:RESUME NEXT
410 e=e+1:POKE &9F01+e,22:RESUME NEXT
