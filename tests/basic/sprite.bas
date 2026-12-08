' Sprites (NEXT ROM): |SPRDEF, |SPRLOAD, |SPRITE, |SPRCLEAR, |SPRHIT. The
' runner checks the Next's sprite attributes (--spr: X = x/2, Y = 28+y, 9
' bits; attribute 4: 4-bit, N6, scales), the patterns (--pat: two pixels a
' byte) and the layer and clip NEXTREGs (--nr), after MODE 1 and CLS, which
' must leave sprites alone. |SPRLOAD reads a file this program saves (SD
' card: nexemu -H). A missing file is reported by the DOS (not an error).
' Wrong parameters: Improper argument (8 of them).
'
' Created with Claude Opus 5.5
' Guided by Brett Hallen, Dec 2026
10 MEMORY &8FFF:POKE &9F00,0:e=0:MODE 0
20 FOR i=0 TO 255:POKE &9000+i,i MOD 16:POKE &9100+i,255:POKE &9200+i,(i\16) MOD 16:NEXT
30 |SPRITE,10,0,0:|SPRCLEAR:r%=1:|SPRHIT,10,10,@r%:IF r%<>0 THEN e=e+1:POKE &9F01+e,1
40 |SPRDEF,0,&9000:|SPRDEF,127,&9000:|SPRDEF,3,&9100
50 |SPRITE,0,100,50:|SPRITE,127,-20,-10,&F:|SPRITE,3,600,190,&9
60 |SPRITE,5,0,0,0:|SPRITE,6,2000,0:|SPRITE,1,120,60:|SPRITE,2,200,50
70 r%=0:|SPRHIT,0,1,@r%:IF r%<>-1 THEN e=e+1:POKE &9F01+e,2
80 r%=1:|SPRHIT,0,2,@r%:IF r%<>0 THEN e=e+1:POKE &9F01+e,3
90 r%=1:|SPRHIT,0,5,@r%:IF r%<>0 THEN e=e+1:POKE &9F01+e,4
100 |SPRITE,4,60,30,&F:r%=0:|SPRHIT,4,0,@r%:IF r%<>-1 THEN e=e+1:POKE &9F01+e,5
110 |SPRITE,4,90,45,0:|SPRITE,4,90,45:r%=0:|SPRHIT,0,4,@r%:IF r%<>-1 THEN e=e+1:POKE &9F01+e,6
120 SAVE "SPR.BIN",B,&9100,512:|SPRLOAD,"SPR.BIN",20,2:|SPRLOAD,"NOSUCH",30
130 n=0:ON ERROR GOTO 300
140 |SPRITE,128,0,0:|SPRITE,0,0,0,16:|SPRITE,0,0:|SPRDEF,0:|SPRDEF,-1,&9000
150 |SPRHIT,0,1:|SPRLOAD,"SPR.BIN",127,2:|SPRLOAD,"SPR.BIN",0,0
160 ON ERROR GOTO 0:IF n<>8 THEN e=e+1:POKE &9F01+e,7
170 MODE 1:CLS:PRINT "Sprites"
180 POKE &9F01,e:POKE &9F00,&AA:END
300 IF ERR=5 THEN n=n+1:RESUME NEXT
310 e=e+1:POKE &9F01+e,8:RESUME NEXT
