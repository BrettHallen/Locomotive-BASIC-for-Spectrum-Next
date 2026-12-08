' TIME must count 300 ticks a second, FRAME must wait one frame (50Hz), also
' while BASIC is busy (interrupts that come during a DI must not be lost).
' 50 FRAMEs: TIME advances 294-300 (49-50 frames: the first FRAME returns at
' once if the loop starts inside the window after the frame tick), +/-6. A
' busy loop of 250 FRAMEs mixed with arithmetic: 1500 (+/-12).
'
' Created with Claude Opus 5.5
' Guided by Brett Hallen, Dec 2026
10 MEMORY &9EFF:POKE &9F00,0:e=0
20 t=TIME:FOR i=1 TO 50:FRAME:NEXT:t=TIME-t
30 IF t<288 OR t>306 THEN e=e+1:POKE &9F01+e,1
40 t=TIME:FOR i=1 TO 250:x=SIN(i)*COS(i)+SQR(i):FRAME:NEXT:t=TIME-t
50 IF t<1488 OR t>1512 THEN e=e+1:POKE &9F01+e,2
' Busy loop timed by the runner too (--timed): &9F05 = 1 then 2 around it,
' TIME difference at &9F06.
70 POKE &9F05,1:t=TIME:FOR i=1 TO 15000:x=i*2:NEXT:t=TIME-t:POKE &9F05,2
80 POKE &9F06,t MOD 256:POKE &9F07,INT(t/256):POKE &9F01,e:POKE &9F00,&AA
