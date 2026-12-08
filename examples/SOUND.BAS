10 ' SOUND.BAS - notes, envelopes, noise and chords
11 ' Created with Claude Opus 5.5
12 ' Guided by Brett Hallen, Dec 2026
20 ' SOUND channel,period,duration,volume,ENV,ENT,noise
30 '  channel: 1 = A, 2 = B, 4 = C (add 8, 16, 32 to wait for
40 '    A, B, C: a rendezvous, so channels start together)
50 '  period: 125000 / frequency in Hz (478 is middle C)
60 '  duration: in 1/100 s; volume: 0-15
70 MODE 1
80 '
90 ' --- a scale of C major ---
100 PRINT "A scale of C major"
110 FOR i=1 TO 8:READ p:PRINT p;:SOUND 1,p,25,12:NEXT
120 DATA 478,426,379,358,319,284,253,239
130 GOSUB 900:PRINT
140 '
150 ' --- ENV: volume envelopes ---
160 ' ENV n,steps,change per step,time per step (1/100 s)
170 ' A duration of 0 lets the envelope decide how long.
180 PRINT:PRINT "ENV: a plucked note (fades out)"
190 ENV 1,15,-1,4
200 FOR i=1 TO 4:READ p:SOUND 1,p,0,15,1:NEXT
210 DATA 319,253,213,159
220 GOSUB 900
230 PRINT "ENV: a slow swell, then a fade"
240 ENV 2,10,1,10,10,-1,10
250 SOUND 1,319,0,5,2:GOSUB 900
260 '
270 ' --- ENT: tone envelopes change the pitch ---
280 ' ENT n,steps,change of period per step,time per step
290 ' A negative n repeats the envelope for the whole note.
300 PRINT "ENT: a falling note"
310 ENT 1,100,2,1
320 SOUND 1,100,100,12,0,1:GOSUB 900
330 PRINT "ENT: a siren"
340 ENT -2,20,5,2,20,-5,2
350 SOUND 1,200,300,12,0,2:GOSUB 900
360 '
370 ' --- noise: the 7th parameter (1-31); period 0 = no tone ---
380 PRINT "Noise: a steam train and a bang"
390 ENV 3,5,-3,2
400 FOR i=1 TO 12:SOUND 1,0,0,15,3,0,8:SOUND 1,0,10,0:NEXT
410 GOSUB 900
420 ENV 4,15,-1,8
430 SOUND 1,0,0,15,4,0,31:GOSUB 900
440 '
450 ' --- chords on all three channels ---
460 ' Each SOUND waits (rendezvous) for the other two channels.
470 PRINT "Chords: C, F, G7, C"
480 ENV 5,10,-1,10
490 FOR i=1 TO 4
500 READ a,b,c
510 SOUND 1+16+32,a,0,12,5
520 SOUND 2+8+32,b,0,12,5
530 SOUND 4+8+16,c,0,12,5
540 NEXT
550 DATA 478,379,319, 358,284,239, 319,253,179, 478,379,319
560 GOSUB 900
570 GOTO 9900
900 ' wait until all three channels have finished
910 WHILE SQ(1)<>4 OR SQ(2)<>4 OR SQ(4)<>4:WEND:RETURN
9900 ' the end: back to the menu if MENU.BAS started us
9910 PRINT:PRINT "End of SOUND.BAS";
9920 IF menu THEN t=TIME+600:WHILE INKEY$="" AND TIME<t:WEND:CHAIN "MENU"
9930 END
