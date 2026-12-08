' |VER prints the start-up banner (src/next/banner.asm) and the firmware's
' credit: 6 lines in MODE 1 and 2 (5 and a blank one); in MODE 0's 20
' columns its lines break between words (11 lines). |VER,1 is Improper
' argument. The runner checks the last screen (MODE 1) shows the firmware's
' line, and the speed and memory (2MB, or 1MB with nexemu -m 1).
'
' Created with Claude Opus 5.5
' Guided by Brett Hallen, Dec 2026
10 MEMORY &9EFF:POKE &9F00,0:e=0:ON ERROR GOTO 900
20 FOR md=0 TO 2:MODE md:LOCATE 1,3:|VER
30 n=VPOS(#0)-3:IF md THEN w=6 ELSE w=11
40 IF n<>w THEN e=e+1:POKE &9F01+e,10+md:POKE &9F10+md,n
50 NEXT
60 MODE 1:LOCATE 1,3:|VER:r=0
70 |VER,1
80 IF r<>5 THEN e=e+1:POKE &9F01+e,20
90 POKE &9F01,e:POKE &9F00,&AA:END
900 r=ERR:RESUME NEXT
