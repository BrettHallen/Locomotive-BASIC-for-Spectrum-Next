' The real-time clock (NEXT ROM): |TIME,@h%,@m%,@s%, |DATE,@d%,@mo%,@y%,
' |TIMES,@t$ (M_GETDATE through the SD card DOS). The runner starts nexemu
' with -d "2026-12-07 22:14:00" (the clock runs on from there, 50 frames a
' second; typing the program in takes a minute or so); with --pre nc=1 there is no -d: no clock, so every value is 0 and
' t$ is "00:00:00". |TIME (as the runner's --expect checks) prints the date
' and the time; with no clock, "No clock". Wrong parameter counts and a
' string shorter than 8: Improper argument, which ON ERROR catches.
'
' Created with Claude Opus 5.5
' Guided by Brett Hallen, Dec 2026
10 MEMORY &9EFF:POKE &9F00,0:e=0:CLS
20 h%=-1:m%=-1:s%=-1:|TIME,@h%,@m%,@s%
30 d%=-1:mo%=-1:y%=-1:|DATE,@d%,@mo%,@y%
40 t$=SPACE$(8):|TIMES,@t$
50 IF nc=1 THEN 90
60 IF h%<>22 OR m%<14 OR m%>17 OR s%<0 OR s%>59 THEN e=e+1:POKE &9F01+e,1
70 IF d%<>7 OR mo%<>12 OR y%<>2026 THEN e=e+1:POKE &9F01+e,2
80 IF LEFT$(t$,3)<>"22:" OR VAL(MID$(t$,4,2))*60+VAL(RIGHT$(t$,2))-m%*60-s%>1 THEN e=e+1:POKE &9F01+e,3
85 GOTO 100
90 IF h%+m%+s%+d%+mo%+y%<>0 OR t$<>"00:00:00" THEN e=e+1:POKE &9F01+e,4
100 n=0:ON ERROR GOTO 200:u$=SPACE$(7)
110 |TIME,@h%:|TIME,@h%,@m%:|DATE,@d%:|DATE,@d%,@mo%,@y%,@y%:|TIMES:|TIMES,@t$,@t$:|TIMES,@u$
120 ON ERROR GOTO 0:IF n<>7 THEN e=e+1:POKE &9F01+e,5
130 IF u$<>SPACE$(7) THEN e=e+1:POKE &9F01+e,6
140 CLS:|TIME
150 POKE &9F01,e:POKE &9F00,&AA:END
200 IF ERR=5 THEN n=n+1:RESUME NEXT
210 e=e+1:POKE &9F01+e,7:RESUME NEXT
