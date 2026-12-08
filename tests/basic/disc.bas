' SD card files through the AMSDOS replacement. Run with nexemu -H on a folder
' made by tools/nexemu/sdfixtures.py: FIX.BIN (a binary with a header written
' by another program), DSKFILE.BAS (an ASCII line padded with &1A to 128
' bytes, as extracted from a .DSK image) and a folder SUB, all in /LOCOBAS,
' and ROOT.TXT in the root.
'
' Created with Claude Opus 5.5
' Guided by Brett Hallen, Dec 2026
10 MEMORY &8FFF:POKE &9F00,0:e=0:n=0:ON ERROR GOTO 900
20 MODE 1:PRINT "SD test"
' the DOS starts in /LOCOBAS: ROOT.TXT is not here but one folder up
22 d=0:OPENIN "root.txt":IF d<>146 THEN c=12:GOSUB 800:CLOSEIN
24 OPENIN "/root.txt":LINE INPUT #9,a$:CLOSEIN:IF a$<>"root" THEN c=13:GOSUB 800
' ASCII files: OPENOUT, PRINT #9, WRITE #9 / OPENIN, LINE INPUT #9, INPUT #9, EOF
30 OPENOUT "data.txt":PRINT #9,"hello";42:WRITE #9,"a,b",3.5:PRINT #9,"line two":CLOSEOUT
40 OPENIN "data.txt":LINE INPUT #9,a$:IF a$<>"hello 42 " THEN c=1:GOSUB 800
50 INPUT #9,b$,c1:IF b$<>"a,b" OR c1<>3.5 THEN c=2:GOSUB 800
60 LINE INPUT #9,d$:IF d$<>"line two" THEN c=3:GOSUB 800
70 IF NOT EOF THEN c=4:GOSUB 800
80 CLOSEIN
' binary: SAVE ,B with an entry address, LOAD at its own and another address
90 FOR i=0 TO 255:POKE &9000+i,i:NEXT
100 SAVE "bin",B,&9000,256,&1234
110 FOR i=0 TO 255:POKE &9000+i,0:NEXT
120 LOAD "bin":FOR i=0 TO 255:IF PEEK(&9000+i)<>i THEN c=5:GOSUB 800:i=255
130 NEXT
140 LOAD "BIN.BIN",&9400:IF PEEK(&9400)<>0 OR PEEK(&94FF)<>255 THEN c=6:GOSUB 800
' a header written by another program
150 LOAD "fix.bin":IF PEEK(&9100)<>1 OR PEEK(&9103)<>4 THEN c=7:GOSUB 800
' |REN and |ERA; a missing file is DERR 146
160 |REN,"bin2.bin","bin.bin"
170 |ERA,"bin2.bin"
180 d=0:LOAD "bin2.bin"
190 IF d<>146 THEN c=8:GOSUB 800
' the screen: SAVE and LOAD &C000 (Layer 2 must follow it: l2check)
200 FOR i=1 TO 20:PRINT STRING$(30,64+i):NEXT
210 SAVE "scr",B,&C000,&4000:CLS
220 LOAD "scr",&C000
' an ASCII program from a disc image
240 CHAIN MERGE "dskfile",250
250 GOSUB 7000:IF z<>85 THEN c=9:GOSUB 800
' SAVE ,A is ASCII
260 SAVE "asc",A
270 OPENIN "asc":LINE INPUT #9,a$:CLOSEIN:IF LEFT$(a$,9)<>"10 MEMORY" THEN c=10:GOSUB 800
' folders: |CD, a path in a name
280 |CD,"SUB":OPENOUT "x":PRINT #9,"in sub":CLOSEOUT:|CD,".."
290 OPENIN "sub/x":LINE INPUT #9,a$:CLOSEIN:IF a$<>"in sub" THEN c=11:GOSUB 800
300 CAT:|DIR,"*.BIN"
' a tokenised SAVE, then CHAIN into it (variables kept) and on to an ASCII one
310 SAVE "self":CHAIN "self",600
600 OPENOUT "part2":PRINT #9,"1 POKE &9F01,e:POKE &9F00,&AA":CLOSEOUT
610 CHAIN "part2"
800 POKE &9F02+n,c:n=n+1:e=e+1:RETURN
900 IF ERR=32 THEN d=DERR:RESUME NEXT
910 c=100+ERR:GOSUB 800:RESUME NEXT
