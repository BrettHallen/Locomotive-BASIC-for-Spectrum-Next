' Screen memory written directly (POKE, machine code): Layer 2 must catch up.
' Run with a few seconds' settling time after the flag.
'
' Created with Claude Opus 5.5
' Guided by Brett Hallen, Dec 2026
10 MEMORY &9DFF:POKE &9F00,0:MODE 1
20 FOR i=0 TO 79:POKE &C000+i,&F0:POKE &C800+i,i:NEXT
30 v=0:FOR a=&D000 TO &D7CF STEP 7:POKE a,v:v=(v+3) MOD 256:NEXT
40 FOR i=0 TO 11:READ v:POKE &9E00+i,v:NEXT
50 DATA &21,&00,&01,&11,&00,&E0,&01,&00,&10,&ED,&B0,&C9
60 CALL &9E00
70 POKE &9F01,0:POKE &9F00,&AA
