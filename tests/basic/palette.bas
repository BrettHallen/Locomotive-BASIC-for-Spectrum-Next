' |PALETTE (NEXT ROM): Plus colours &0GRB, 4 bits a channel; the Next keeps
' the top 3 (9-bit colours: the runner checks them with --pal). Pens 1-7,
' the border (16) and sprite pen 1 (17); pen 4 flashes with INK's timing
' (--flash 4); pen 7 had a flashing INK, which |PALETTE stops; INK 6 after
' |PALETTE gives pen 6 back to INK. Sprite pens 2 and 15 keep their
' start-up colours. A colour number over 31, a colour over &FFF or the
' wrong number of parameters: Improper argument (5 of them).
'
' Created with Claude Opus 5.5
' Guided by Brett Hallen, Dec 2026
10 MEMORY &9EFF:POKE &9F00,0:e=0:MODE 0
20 |PALETTE,1,&F00:|PALETTE,2,&F0:|PALETTE,3,&F:|PALETTE,5,&123
30 INK 7,2,6:|PALETTE,7,&F0:|PALETTE,16,&888:|PALETTE,17,&FFF
40 |PALETTE,4,&F00,&F:|PALETTE,6,&F:INK 6,6
50 n=0:ON ERROR GOTO 200
60 |PALETTE,32,0:|PALETTE,1,&1000:|PALETTE,1:|PALETTE,1,2,3,4:|PALETTE,-1,0
70 ON ERROR GOTO 0:IF n<>5 THEN e=e+1:POKE &9F01+e,1
80 FOR i=1 TO 15:PEN i:PRINT "PEN";i:NEXT
90 FOR i=1 TO 50:FRAME:NEXT
100 POKE &9F01,e:POKE &9F00,&AA:END
200 IF ERR=5 THEN n=n+1:RESUME NEXT
210 e=e+1:POKE &9F01+e,2:RESUME NEXT
