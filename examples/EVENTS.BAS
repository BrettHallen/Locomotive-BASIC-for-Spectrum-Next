10 ' EVENTS.BAS - EVERY, AFTER, REMAIN, ON BREAK GOSUB, ON SQ
11 ' Created with Claude Opus 5.5
12 ' Guided by Brett Hallen, Dec 2026
20 ' BASIC has four timers, 0 to 3 (3 has the highest priority).
30 ' EVERY t,n GOSUB l calls line l every t/50 s on timer n;
40 ' AFTER t,n GOSUB l calls it once. The subroutines run between
50 ' statements of the main program, which goes on as usual.
60 MODE 1
70 ' a window for each part of the screen, so they do not mix
80 WINDOW #1,1,40,1,3:WINDOW #2,1,40,5,9:WINDOW #3,1,40,11,25
90 PRINT #1,"EVERY: a clock (timer 1) and a spinner"
100 PRINT #1,"(timer 0); AFTER: a message in 5 s"
110 s=0:sp=0:b=0:quit=0
120 EVERY 50,1 GOSUB 500
130 EVERY 5,0 GOSUB 600
140 AFTER 250,2 GOSUB 700
150 '
160 ' --- ON SQ(channel) GOSUB: called when the sound queue has
170 ' room. It works once: the subroutine sets it up again.
180 RESTORE 1000:ON SQ(1) GOSUB 800
190 '
200 ' --- ON BREAK GOSUB: ESC calls a subroutine, not a stop ---
210 ON BREAK GOSUB 900
220 PRINT #3,"Press ESC: it is caught by ON BREAK"
230 PRINT #3,"GOSUB. The main loop counts:"
240 n=0:t=TIME+3000
250 n=n+1:LOCATE #3,1,5:PRINT #3,"Main loop";n
260 IF TIME<t THEN 250
270 '
280 ' --- REMAIN(n) stops timer n and gives the time it had left
290 ON BREAK STOP:quit=1
300 r1=REMAIN(1):r0=REMAIN(0)
310 PRINT #3:PRINT #3,"Timers stopped. REMAIN(1) was";r1
320 PRINT #3,"ESC stops programs again."
330 GOTO 9900
500 ' timer 1: every second
510 s=s+1:LOCATE #2,1,1:PRINT #2,"Seconds:";s:RETURN
600 ' timer 0: every 1/10 s
610 sp=(sp+1) MOD 4:LOCATE #2,20,1:PRINT #2,MID$("|/-\",sp+1,1)
620 RETURN
700 ' timer 2: once
710 LOCATE #2,1,3:PRINT #2,"AFTER: 5 seconds have gone":RETURN
800 ' the sound queue for channel A has room: one more note
805 IF quit THEN RETURN
810 READ p:IF p=0 THEN RESTORE 1000:READ p
820 SOUND 1,p,20,8
830 ON SQ(1) GOSUB 800:RETURN
900 ' ESC was pressed
910 b=b+1:LOCATE #2,1,5:PRINT #2,"ESC caught, count:";b:RETURN
1000 DATA 478,379,319,239,319,379,0
9900 ' the end: back to the menu if MENU.BAS started us
9910 LOCATE 1,24:PRINT "End of EVENTS.BAS";
9920 SOUND 129,0,0,0
9930 IF menu THEN t=TIME+600:WHILE INKEY$="" AND TIME<t:WEND:CHAIN "MENU"
9940 END
