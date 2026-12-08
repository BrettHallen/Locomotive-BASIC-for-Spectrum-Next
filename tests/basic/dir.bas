' |DIR lists the files sorted by name. NextZXOS is not asked to sort (that
' hung on a real Next); nexemu gives them in reverse order. Run with nexemu
' -H on an empty folder; runbas.py --expect checks the first line.
'
' Created with Claude Opus 5.5
' Guided by Brett Hallen, Dec 2026
10 MEMORY &8FFF:POKE &9F00,0:MODE 1
20 FOR i=1 TO 5:OPENOUT MID$("CEABD",i,1)+".TXT":PRINT #9,i:CLOSEOUT:NEXT
30 |DIR,"*.TXT"
40 POKE &9F01,0:POKE &9F00,&AA
