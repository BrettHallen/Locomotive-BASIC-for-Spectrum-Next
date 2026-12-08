' A tune to listen to on the Next (Ode to Joy, Beethoven): melody on
' channel A, the same an octave lower on C, kept together by rendezvous.
' runbas.py checks that both channels got their notes.
'
' Created with Claude Opus 5.5
' Guided by Brett Hallen, Dec 2026
10 MEMORY &9EFF:POKE &9F00,0:ENV 1,5,-1,8
20 READ p,d:IF p=0 THEN 60
30 SOUND 1+32,p,d,14,1:SOUND 4+8,p*2,d,11,1:GOTO 20
40 DATA 379,25,379,25,358,25,319,25,319,25,358,25,379,25,426,25,478,25,478,25,426,25,379,25,379,37,426,13,426,50
50 DATA 379,25,379,25,358,25,319,25,319,25,358,25,379,25,426,25,478,25,478,25,426,25,379,25,426,37,478,13,478,50,0,0
60 WHILE SQ(1)<>4:WEND:POKE &9F01,0:POKE &9F00,&AA
