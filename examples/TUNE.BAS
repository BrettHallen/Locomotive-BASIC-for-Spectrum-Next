10 ' TUNE.BAS - Ode to Joy (Beethoven) on two channels
11 ' Created with Claude Opus 5.5
12 ' Guided by Brett Hallen, Dec 2026
20 ' The melody plays on channel A and the same an octave lower
30 ' (twice the period) on channel C. Each SOUND to A waits for
40 ' C (+32) and each to C waits for A (+8): a rendezvous, so
50 ' the two channels stay together.
60 MODE 1:PRINT "Ode to Joy":PRINT
70 ENV 1,5,-1,8
80 READ p,d:IF p=0 THEN 120
90 SOUND 1+32,p,d,14,1
100 SOUND 4+8,p*2,d,11,1
110 PRINT ".";:GOTO 80
120 ' wait until channel A has finished
130 WHILE SQ(1)<>4:WEND
140 GOTO 9900
150 ' period, duration (1/100 s); 379 = E, 358 = F, 319 = G ...
160 DATA 379,25,379,25,358,25,319,25,319,25,358,25,379,25,426,25
170 DATA 478,25,478,25,426,25,379,25,379,37,426,13,426,50
180 DATA 379,25,379,25,358,25,319,25,319,25,358,25,379,25,426,25
190 DATA 478,25,478,25,426,25,379,25,426,37,478,13,478,50,0,0
9900 ' the end: back to the menu if MENU.BAS started us
9910 PRINT:PRINT:PRINT "End of TUNE.BAS";
9920 IF menu THEN t=TIME+600:WHILE INKEY$="" AND TIME<t:WEND:CHAIN "MENU"
9930 END
