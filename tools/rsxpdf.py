# Builds docs/LOCOBAS-RSX-Reference.pdf. Usage: python3 tools/rsxpdf.py docs/LOCOBAS-RSX-Reference.pdf (needs reportlab)
# Created with Claude Opus 5.5 / Guided by Brett Hallen, Dec 2026
from reportlab.lib.pagesizes import A4
from reportlab.platypus import (SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle,
                                Preformatted, KeepTogether, PageBreak)
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib import colors
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
import sys

from reportlab.lib.fonts import addMapping


INK=colors.HexColor("#1b1b1b"); ACC=colors.HexColor("#0a3d91"); BOX=colors.HexColor("#eef2f8"); RULE=colors.HexColor("#9aa9c4")
body=ParagraphStyle("b",fontName="Helvetica",fontSize=9.2,leading=12.6,textColor=INK,spaceAfter=4)
small=ParagraphStyle("s",parent=body,fontSize=8.2,leading=10.8)
h1=ParagraphStyle("h1",fontName="Helvetica-Bold",fontSize=20,leading=24,textColor=ACC,spaceAfter=4)
sub=ParagraphStyle("sub",fontName="Helvetica",fontSize=10.5,leading=14,textColor=INK,spaceAfter=10)
h2=ParagraphStyle("h2",fontName="Helvetica-Bold",fontSize=13,leading=16,textColor=ACC,spaceBefore=10,spaceAfter=6)
kw=ParagraphStyle("kw",fontName="Courier-Bold",fontSize=13,leading=16,textColor=ACC,spaceBefore=8,spaceAfter=3)
lab=ParagraphStyle("lab",fontName="Helvetica-Bold",fontSize=8,leading=10,textColor=ACC,spaceBefore=3,spaceAfter=1)
mono=ParagraphStyle("m",fontName="Courier",fontSize=8.6,leading=11,textColor=INK)
cell=ParagraphStyle("c",parent=body,fontSize=8.4,leading=10.6,spaceAfter=0)
cellm=ParagraphStyle("cm",parent=cell,fontName="Courier")
cellh=ParagraphStyle("ch",parent=cell,fontName="Helvetica-Bold",textColor=colors.white)

def P(t,s=body): return Paragraph(t,s)
def code(text):
    t=Table([[Preformatted(text,mono)]],colWidths=[170*mm])
    t.setStyle(TableStyle([("BACKGROUND",(0,0),(-1,-1),BOX),("LEFTPADDING",(0,0),(-1,-1),6),
        ("RIGHTPADDING",(0,0),(-1,-1),6),("TOPPADDING",(0,0),(-1,-1),4),("BOTTOMPADDING",(0,0),(-1,-1),4)]))
    return t
def table(rows,widths,monocol=()):
    data=[[P(c,cellh) for c in rows[0]]]
    for r in rows[1:]:
        data.append([P(c,cellm if i in monocol else cell) for i,c in enumerate(r)])
    t=Table(data,colWidths=[w*mm for w in widths],repeatRows=1)
    t.setStyle(TableStyle([("BACKGROUND",(0,0),(-1,0),ACC),("GRID",(0,0),(-1,-1),0.4,RULE),
        ("ROWBACKGROUNDS",(0,1),(-1,-1),[colors.white,BOX]),("VALIGN",(0,0),(-1,-1),"TOP"),
        ("TOPPADDING",(0,0),(-1,-1),3),("BOTTOMPADDING",(0,0),(-1,-1),3)]))
    return t
def c(s): return f'<font name="Courier">{s}</font>'

def entry(name,syntax,example,desc,assoc,extra=None):
    parts=[P(name,kw),P("SYNTAX",lab),code(syntax),P("EXAMPLE",lab),code(example),P("DESCRIPTION",lab)]
    parts+= [P(d) for d in desc]
    if extra: parts+=extra
    parts.append(P(f"<b>Associated keywords:</b> {assoc}",small))
    parts.append(Spacer(1,4))
    return [KeepTogether(parts[:6])]+parts[6:]

S=[]
S.append(P("Locomotive BASIC for ZX Spectrum Next",h1))
S.append(P("RSX command reference: an addendum to the Amstrad CPC6128 User Instructions &nbsp;·&nbsp; Next port v0.1",sub))
S.append(P("RSX (bar) commands start with "+c("|")+" (SYMBOL SHIFT + S). The Next commands belong to the NEXT ROM; the disc commands belong to the SD card DOS, which takes the place of AMSDOS. All Next commands check their parameters: a number out of range or the wrong number of parameters gives BASIC's own error 5, <b>Improper argument</b>, which "+c("ON ERROR GOTO")+" can catch."))
S.append(P("Where a command takes "+c("@variable")+", the variable must already exist (give it a value first, e.g. "+c("h%=0")+"), and integer variables ("+c("%")+") must be used where shown: a command only receives the variable's address."))

S.append(P("Command summary",h2))
summ=[["Command","Syntax","What it does"],
["|DATE","|DATE[,@d%,@mo%,@y%]","Prints the date from the real-time clock, or reads day, month, year."],
["|FAST","|FAST","CPU to 28MHz (same as |TURBO,3)."],
["|PALETTE","|PALETTE,n,&amp;GRB[,&amp;GRB2]","CPC Plus 4096-colour palette for pens, border and sprite pens; optional flash."],
["|SLOW","|SLOW","CPU to 7MHz, about CPC speed (same as |TURBO,1)."],
["|SPRCLEAR","|SPRCLEAR","Hides every sprite."],
["|SPRDEF","|SPRDEF,n,address","Defines sprite n (0-127) from 256 bytes in CPC Plus layout."],
["|SPRHIT","|SPRHIT,a,b,@r%","Sets r% to -1 if sprites a and b overlap, else 0."],
["|SPRITE","|SPRITE,n,x,y[,mag]","Shows sprite n at x,y with Plus magnification."],
["|SPRLOAD","|SPRLOAD,\"file\",n[,count]","Defines sprites from a file on the SD card."],
["|TIME","|TIME[,@h%,@m%,@s%]","Prints date and time, or reads hours, minutes, seconds."],
["|TIMES","|TIMES,@t$","Writes the time as HH:MM:SS into t$."],
["|TURBO","|TURBO[,0-3]","Sets 3.5 / 7 / 14 / 28MHz, or prints the speed."],
["|VER","|VER","Prints the start-up banner, version, speed and memory."],
["|DIR","|DIR[,\"pattern\"]","Lists files in the current folder, then free space."],
["|ERA","|ERA,\"pattern\"","Deletes matching files."],
["|REN","|REN,\"new\",\"old\"","Renames a file."],
["|CD","|CD[,\"folder\"]","Prints or changes the current folder (new; AMSDOS has no folders)."],
["|DISC","|DISC  |DISC.IN  |DISC.OUT","Sends file commands to the SD card (start-up default)."],
["|TAPE","|TAPE  |TAPE.IN  |TAPE.OUT","Gives file commands back to the cassette routines (no tape on the Next)."],
["|A |B |DRIVE","|A  |B  |DRIVE","Accepted; do nothing (one SD card)."],
["|USER","|USER,n","Remembered and shown by |DIR; no effect on files."],
["|CPM","|CPM","Prints \"No CP/M on the Next\"."]]
S.append(table(summ,[24,52,94],monocol=(0,1)))

S.append(PageBreak())
S.append(P("Next commands (NEXT ROM)",h2))

S.extend(entry("|DATE","|DATE\n|DATE,@<day%>,@<month%>,@<year%>","|DATE\nMon 07 Dec 2026",
 ["With no parameters, prints the date from the Next's real-time clock: day of the week, day, month and year. With three integer variables, puts the day (1-31), the month (1-12) and the year (such as 2026) in them.",
  "If the Next has no clock, or it is not set, "+c("|DATE")+" prints "+c("No clock")+" and the variables are set to 0. NextZXOS sets the clock."],
 "|TIME, |TIMES",[code('10 d%=0:mo%=0:y%=0\n20 |DATE,@d%,@mo%,@y%\n30 IF y%=0 THEN PRINT "No clock" ELSE PRINT d%;mo%;y%')]))

S.extend(entry("|FAST","|FAST","|FAST\nSpeed now 28MHz",
 ["Sets the CPU to 28MHz, the start-up speed. It is the same as "+c("|TURBO,3")+". Typed at "+c("Ready")+" it says "+c("Speed now 28MHz")+"; in a program it says nothing."],
 "|SLOW, |TURBO"))

pal_tab=table([["Colour number","Is"],["0 to 15","pens 0 to 15"],["16","the border"],["17 to 31","sprite pens 1 to 15"]],[40,60],monocol=(0,))
S.extend(entry("|PALETTE","|PALETTE,<colour number>,<colour>[,<flash colour>]","|PALETTE,1,&0F0",
 ["Gives a pen, the border or a sprite pen any of 4096 colours, as the CPC Plus does (the CPC6128's "+c("INK")+" has 27). The colour number is the Plus's:"],
 "BORDER, INK, SPEED INK, |SPRITE",
 [pal_tab,Spacer(1,4),
  P("The colour is a number "+c("&amp;GRB")+": green, red and blue, 0 to F each. "+c("&amp;F00")+" is green, "+c("&amp;0F0")+" red, "+c("&amp;00F")+" blue, "+c("&amp;FFF")+" white. The Next shows 512 colours, keeping the top 3 bits of each digit, so "+c("&amp;123")+" shows as "+c("&amp;022")+"."),
  P("With a flash colour the pen flashes between the two, like "+c("INK")+" with two colours, at the rate "+c("SPEED INK")+" sets. "+c("INK")+" on that pen, or "+c("BORDER")+" for the border, gives it back to the CPC's colours; so does a reset. "+c("MODE")+" and "+c("CLS")+" do not."),
  P("A colour number over 31, a colour over "+c("&amp;FFF")+", or the wrong number of parameters: Improper argument."),
  code('10 MODE 0\n20 FOR p=1 TO 15:PEN p:PRINT "Pen";p:|PALETTE,p,p*&100:NEXT\n30 |PALETTE,16,&00F,&FFF')]))

S.extend(entry("|SLOW","|SLOW","|SLOW\nSpeed now 7MHz",
 ["Sets the CPU to 7MHz, about the speed of a CPC ("+c("|TURBO,1")+"). Use it for a program that is too fast at 28MHz. Typed at "+c("Ready")+" it says "+c("Speed now 7MHz")+"; in a program it says nothing.",
  "Calculations run at about a CPC's speed. Printing is a little slower than on a CPC, because the Next copies the screen onto Layer 2 itself."],
 "|FAST, |TURBO"))

S.extend(entry("|SPRCLEAR","|SPRCLEAR","|SPRCLEAR",
 ["Hides every sprite. The sprites' patterns and positions are kept: "+c("|SPRITE")+" shows one again."],"|SPRITE"))

S.extend(entry("|SPRDEF","|SPRDEF,<sprite number>,<address>","|SPRDEF,0,&9000",
 ["Defines sprite 0 to 127 from 256 bytes of memory at the address, laid out as for a CPC Plus sprite. Each byte is one pixel: its low 4 bits are the pen, 0 to 15. There are 16 bytes to a row and the top row comes first. Pen 0 is see-through, and pens 1 to 15 take the colours of "+c("|PALETTE")+" 17 to 31.",
  "Sprite <i>n</i> always shows the pattern defined for sprite <i>n</i>. To animate a sprite, define it again with the next picture. "+c("|SPRDEF")+" is quickest for data between &amp;4000 and &amp;BEFF.",
  "A sprite number over 127 or the wrong number of parameters: Improper argument."],
 "|SPRITE, |SPRLOAD, |PALETTE",
 [code("10 MEMORY &8FFF\n20 FOR y=0 TO 15:FOR x=0 TO 15\n30 POKE &9000+y*16+x,1+(x+y) MOD 15\n40 NEXT:NEXT\n50 |SPRDEF,0,&9000\n60 |SPRITE,0,304,92")]))

S.extend(entry("|SPRHIT","|SPRHIT,<sprite number>,<sprite number>,@<result%>","|SPRHIT,0,1,@r%",
 ["Sets the integer variable to -1 if the two sprites are both shown and overlap, or to 0 if not. Each sprite counts as its whole square, at the size it is shown, so see-through corners count too."],
 "|SPRITE",[code('10 r%=0\n20 |SPRHIT,0,1,@r%\n30 IF r% THEN PRINT "Crash!"')]))

mag=table([["Magnification","Shows"],["5","normal size: 32 x 16 MODE 2 pixels"],["&amp;A (10)","twice as tall"],["&amp;E (14)","twice as wide and twice as tall"],["&amp;F (15)","twice as wide and four times as tall"],["0","hidden"]],[40,100],monocol=(0,))
S.extend(entry("|SPRITE","|SPRITE,<sprite number>,<x>,<y>[,<magnification>]","|SPRITE,0,304,92,5",
 ["Shows sprite 0 to 127 with its top-left corner at <i>x</i>, <i>y</i>. <i>x</i> counts MODE 2 pixels across the CPC picture, from 0 at the left to 639 at the right; <i>y</i> counts lines down from 0 at the top to 199 at the bottom. Unlike the graphics commands, (0,0) is the top-left corner. Both can be negative or past the edge; the part outside the picture is not shown. <i>x</i> is rounded to an even number.",
  "The magnification is the Plus's: 4 times the width setting plus the height setting, each 0 (not shown), 1 (normal), 2 (twice) or 3 (four times):"],
 "|SPRDEF, |SPRCLEAR, |SPRHIT",
 [mag,Spacer(1,4),
  P("Without a magnification the sprite keeps the one it had, or 5 if it was hidden. Sprites start hidden. They are drawn over the screen, sprite 0 in front of sprite 1 and so on, with the border in front of them all. Text, graphics, "+c("MODE")+", "+c("CLS")+" and scrolling do not touch them."),
  P("The Next's sprite pixels are twice as wide as a MODE 2 pixel, so at width setting 1 a sprite is 32 MODE 2 pixels wide (16 on a CPC Plus). Width settings 2 and 3 give 32 and 64, as on the Plus."),
  P("A sprite number over 127, a magnification over 15, or the wrong number of parameters: Improper argument."),
  code("10 FOR x=0 TO 608 STEP 4\n20 |SPRITE,0,x,92:FRAME\n30 NEXT")]))

S.extend(entry("|SPRLOAD",'|SPRLOAD,"<file name>",<sprite number>[,<count>]','|SPRLOAD,"BALLS.SPR",4,2',
 ["Defines sprites from a file on the SD card: <i>count</i> sprites (1 if not given) of 256 bytes each, in the "+c("|SPRDEF")+" layout, into the sprite number given and the ones after it. A file saved with "+c('SAVE "name",B,address,256*count')+" will do. A shorter file fills what it has.",
  "If the file is not there the DOS says "+c("NAME not found")+", as "+c("LOAD")+" does, and the program goes on. A sprite number over 127, a count of 0, a count that goes past sprite 127, or the wrong number of parameters: Improper argument."],
 "|SPRDEF",[code('10 SAVE "BALL.SPR",B,&9000,256\n20 |SPRLOAD,"BALL.SPR",1')]))

S.extend(entry("|TIME","|TIME\n|TIME,@<hours%>,@<minutes%>,@<seconds%>","|TIME\nMon 07 Dec 2026 22:15:30",
 ["With no parameters, prints the date and the time from the Next's real-time clock. With three integer variables, puts the hours (0-23), minutes and seconds in them. If there is no clock, "+c("|TIME")+" prints "+c("No clock")+" and the variables are set to 0.",
  c("|TIME")+" is not BASIC's "+c("TIME")+": "+c("TIME")+" still counts in 300ths of a second since the machine was switched on."],
 "|DATE, |TIMES, TIME",[code('10 h%=0:m%=0:s%=0\n20 |TIME,@h%,@m%,@s%\n30 PRINT "It is";h%;"hours";m%;"minutes"')]))

S.extend(entry("|TIMES","|TIMES,@<string$>","|TIMES,@t$",
 ["Puts the time, as 8 characters "+c("HH:MM:SS")+", into the first 8 characters of the string. The string must already be 8 characters or longer: make it with "+c("t$=SPACE$(8)")+", not with a string in quotes, which is part of the program. A shorter string: Improper argument, and nothing is written. With no clock it writes "+c("00:00:00")+".",
  "The name is "+c("|TIMES")+" because "+c("$")+" cannot be part of a "+c("|")+" command's name."],
 "|TIME, |DATE",[code('10 t$=SPACE$(8)\n20 |TIMES,@t$\n30 PRINT "The time is ";t$')]))

S.extend(entry("|TURBO","|TURBO[,<speed>]","|TURBO,1\nSpeed now 7MHz\n|TURBO\nSpeed is 28MHz",
 ["Sets the CPU speed: 0 for 3.5MHz, 1 for 7MHz, 2 for 14MHz, 3 for 28MHz, the same numbers as BBC BASIC for the Next's "+c("*TURBO")+". Typed at "+c("Ready")+" it says "+c("Speed now ...")+"; in a program it says nothing. With no parameter it prints the speed, in a program too.",
  "A speed other than 0 to 3, or more than one parameter: Improper argument. A reset ("+c("CALL 0")+") goes back to 28MHz. "+c("TIME")+", "+c("EVERY")+", "+c("AFTER")+", "+c("FRAME")+", "+c("SOUND")+" and the keyboard keep their timing at every speed: only the program runs faster or slower."],
 "|FAST, |SLOW"))

S.extend(entry("|VER","|VER","|VER\n ZX Spectrum Next  Locomotive BASIC 1.1\n\n ©1985 Amstrad Consumer Electronics plc\n          and Locomotive Software Ltd.\n Firmware ©1985 Amstrad plc\n\n Next port v0.1   28MHz   1024K",
 ["Prints the start-up banner again, with the credit for the CPC firmware: the version of this port, the CPU speed now and the Next's memory (1024K or 2048K). Use it to check which version is on the SD card. In MODE 0 the lines break between words. Any parameter: Improper argument."],
 "|TURBO"))

S.append(PageBreak())
S.append(P("SD card commands (replacing AMSDOS)",h2))
S.append(P("Files live in "+c("/LOCOBAS")+" on the SD card, or in the folder the "+c(".NEX")+" was started from if there is no such folder. Names are CPC-style "+c("name.typ")+"; a folder can go in front ("+c('LOAD "GAMES/ELITE"')+"). Files keep AMSDOS's 128-byte header, so they swap freely with CPC discs. Saving over a file keeps the old one as "+c("name.BAK")+"."))
disc=[["Command","Description"],
["|DIR [,\"pattern\"]","Lists the files in the current folder: name, type and size in K, then the free space. "+c("*")+" and "+c("?")+" are wildcards ("+c('|DIR,"*.BAS"')+"). Folders show as DIR. "+c("CAT")+" does the same for all files."],
["|ERA,\"pattern\"","Deletes the files that match; wildcards allowed ("+c('|ERA,"*.BAK"')+")."],
["|REN,\"new\",\"old\"","Renames a file."],
["|CD [,\"folder\"]","Prints the current folder, or changes to it. "+c('|CD,".."')+" goes up one, "+c('|CD,"/"')+" to the top. New: AMSDOS has no folders."],
["|DISC  |DISC.IN  |DISC.OUT","Send BASIC's file commands (both, reading, writing) to the SD card. Start-up does "+c("|DISC")+"."],
["|TAPE  |TAPE.IN  |TAPE.OUT","Give them back to the cassette routines. There is no tape on the Next, so loading asks for PLAY and gives up; type "+c("|DISC")+" to go back."],
["|A  |B  |DRIVE","Accepted and do nothing: there is one SD card."],
["|USER,n","Remembered and shown by "+c("|DIR")+", no effect on files."],
["|CPM","Prints \"No CP/M on the Next\"."]]
S.append(table(disc,[50,120],monocol=(0,)))
S.append(Spacer(1,8))
S.append(P("Disc error messages",h2))
err=[["Message","When","DERR"],["NAME not found","no such file or folder","146"],["NAME already exists","|REN to a name in use","145"],
["Drive A: disc full","the SD card is full","148"],["NAME is read only","a read-only file","150"],["SD card error n","any other SD card error n","200"],["Bad command","a bad name or a missing parameter","144"]]
S.append(table(err,[55,95,20],monocol=(0,)))

S.append(P("Appendix: sprite data and Plus colours",h2))
S.append(P("A sprite is 16 × 16 pixels, 256 bytes, one byte per pixel: "+c("byte = 16 * row + column")+" (row and column 0 to 15). Bits 0-3 hold the pen; bits 4-7 are ignored. Pen 0 is see-through; pens 1 to 15 are set with "+c("|PALETTE,16+pen,&amp;GRB")+". Patterns stay defined when a program ends or "+c("CHAIN")+"s another; a reset hides the sprites but keeps the patterns."))
cols=[["Colour","&amp;GRB","Colour","&amp;GRB"],["black","&amp;000","white","&amp;FFF"],["blue","&amp;00F","grey","&amp;888"],["red","&amp;0F0","dark blue","&amp;008"],
["magenta","&amp;0FF","dark red","&amp;080"],["green","&amp;F00","dark green","&amp;800"],["cyan","&amp;F0F","orange","&amp;8F0"],["yellow","&amp;FF0","pink","&amp;8F8"]]
S.append(table(cols,[40,25,40,25],monocol=(1,3)))
S.append(Spacer(1,6))
spd=[["|TURBO","Speed","FOR k=1 TO 1000:NEXT","100 lines printed in MODE 2"],["0","3.5MHz","1.7 s","about 12 s"],["1  (|SLOW)","7MHz","0.7 s","about 5.9 s"],["2","14MHz","0.32 s","3.2 s"],["3  (|FAST)","28MHz","0.15 s","1.7 s"]]
S.append(KeepTogether([P("CPU speeds",h2),table(spd,[30,25,50,65],monocol=(0,))]))
S.append(P("Measured in the project's test emulator. A CPC6128 takes about 1.1 s for the FOR loop.",small))

def deco(cv,doc):
    cv.saveState(); cv.setFont("Helvetica",6.8); cv.setFillColor(colors.grey)
    cv.drawString(20*mm,10*mm,"Locomotive BASIC for ZX Spectrum Next  ·  RSX reference  ·  v0.1")
    cv.drawRightString(190*mm,10*mm,f"Page {doc.page}")
    cv.drawString(20*mm,6.5*mm,"Created with Claude Opus 5.5  ·  Guided by Brett Hallen, Dec 2026")
    cv.drawRightString(190*mm,6.5*mm,"©1985 Amstrad Consumer Electronics plc and Locomotive Software Ltd.")
    cv.restoreState()
doc=SimpleDocTemplate(sys.argv[1],pagesize=A4,leftMargin=20*mm,rightMargin=20*mm,topMargin=16*mm,bottomMargin=18*mm,
    title="Locomotive BASIC for ZX Spectrum Next - RSX reference",author="Brett Hallen")
doc.build(S,onFirstPage=deco,onLaterPages=deco)
