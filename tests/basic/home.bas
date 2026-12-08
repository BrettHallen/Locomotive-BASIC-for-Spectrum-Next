' The DOS's default folder when there is no /LOCOBAS: the folder NextZXOS
' started the .NEX in. Run with nexemu -H on a folder made by
' tools/nexemu/sdfixtures.py --home, and -c /APPS/LOCO/ (HOME.TXT is there).
'
' Created with Claude Opus 5.5
' Guided by Brett Hallen, Dec 2026
10 MEMORY &8FFF:POKE &9F00,0:e=0:n=0:ON ERROR GOTO 900
20 OPENIN "home.txt":LINE INPUT #9,a$:CLOSEIN:IF a$<>"home" THEN c=1:GOSUB 800
30 |CD,"/":d=0:OPENIN "home.txt":IF d<>146 THEN c=2:GOSUB 800:CLOSEIN
40 POKE &9F01,e:POKE &9F00,&AA:END
800 POKE &9F02+n,c:n=n+1:e=e+1:RETURN
900 IF ERR=32 THEN d=DERR:RESUME NEXT
910 c=100+ERR:GOSUB 800:RESUME NEXT
