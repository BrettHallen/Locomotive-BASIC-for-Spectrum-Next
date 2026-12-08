' Typed at Ready, |SLOW, |FAST and |TURBO,n say "Speed now ..." and |TURBO
' says "Speed is ..." (the runner types e.g. "|SLOW:GOTO 10" and checks the
' screen); from a program setting the speed prints nothing.
'
' Created with Claude Opus 5.5
' Guided by Brett Hallen, Dec 2026
10 MEMORY &9EFF:POKE &9F00,0:e=0:v=VPOS(#0):p=POS(#0)
20 |FAST:IF VPOS(#0)<>v OR POS(#0)<>p THEN e=e+1:POKE &9F01+e,1
30 |SLOW:IF VPOS(#0)<>v OR POS(#0)<>p THEN e=e+1:POKE &9F01+e,2
40 |TURBO,2:IF VPOS(#0)<>v OR POS(#0)<>p THEN e=e+1:POKE &9F01+e,3
50 |FAST:POKE &9F01,e:POKE &9F00,&AA
