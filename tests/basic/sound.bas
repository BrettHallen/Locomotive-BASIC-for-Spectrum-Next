' Sound pack on the Next AY. The program checks SQ, ON SQ GOSUB and RELEASE;
' runbas.py --ay checks the AY register values (periods x 7/4 for the
' Next's 1.75MHz AY): see the Makefile.
' Scale on channel A: C D E F G A B C (CPC periods 478 ... 239)
'
' Created with Claude Opus 5.5
' Guided by Brett Hallen, Dec 2026
10 MEMORY &9EFF:POKE &9F00,0:e=0
20 FOR i=1 TO 8:READ p:SOUND 1,p,8,12:NEXT
30 DATA 478,426,379,358,319,284,253,239
' hardware envelope 9, period 2000 (Next 3500), on channel B
40 ENV 1,=9,2000:SOUND 2,100,30,0,1
' noise period 10 (Next 18) on channel C, tone envelope on channel C
50 ENT 1,5,2,2:SOUND 4,300,20,15,0,1,10
' SQ: a held note waits for RELEASE (once the scale has finished)
55 t=TIME:WHILE SQ(1)<>4 AND TIME-t<900:WEND
60 SOUND 1+64,200,10,10:s=SQ(1)
70 IF (s AND 64)=0 THEN e=e+1:POKE &9F01+e,1
80 RELEASE 1:t=TIME:WHILE (SQ(1) AND 64)<>0 AND TIME-t<300:WEND
90 IF (SQ(1) AND 64)<>0 THEN e=e+1:POKE &9F01+e,2
' ON SQ GOSUB: fires when channel A has room again
100 f=0:ON SQ(1) GOSUB 500:t=TIME:WHILE f=0 AND TIME-t<900:WEND
110 IF f=0 THEN e=e+1:POKE &9F01+e,3
120 t=TIME:WHILE (SQ(1) AND 128)<>0 AND TIME-t<900:WEND
130 POKE &9F01,e:POKE &9F00,&AA
140 END
500 f=1:RETURN
