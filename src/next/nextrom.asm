;;=============================================================================
;; NEXT ROM: commands for the Next's own hardware (upper ROM 6)
;;
;; Created with Claude Opus 5.5
;; Guided by Brett Hallen, Dec 2026
;;
;; Assembled for $C000-$FFFF and stored in pages NX_PG_NEXT, NX_PG_NEXT+1. The
;; RAM shim maps them into slots 6/7 when the firmware selects upper ROM 6, so
;; to the firmware this is a background ROM like any CPC expansion ROM:
;; KL ROM WALK initialises it and KL FIND COMMAND finds its | commands. See
;; docs/next-rom.md.
;;
;; Commands:
;;   |TURBO,n  CPU speed n: 0 = 3.5MHz, 1 = 7, 2 = 14, 3 = 28 (NEXTREG $07,
;;             as BBC BASIC for the Next's *TURBO); |TURBO says the speed
;;   |FAST     28MHz (the start-up speed), = |TURBO,3
;;   |SLOW     7MHz: with the Next's extra work, about the speed of a CPC,
;;             = |TURBO,1
;;   |TIME     print the date and time: Mon 07 Dec 2026 22:15:30
;;   |TIME,@h%,@m%,@s%    |DATE,@d%,@mo%,@y%    |DATE (print the date)
;;   |TIMES,@t$           "HH:MM:SS" into t$ (8 characters or more)
;;   |PALETTE,i,&GRB[,&GRB2]  as the CPC Plus: colour i (0-15 pens, 16
;;             border, 17-31 sprite pens 1-15) from 4096, flashing with INK's
;;             timing if a second is given; INK on the pen gives it back
;;   |SPRDEF,n,addr    sprite n (0-127; 0-15 the Plus's) from 256 bytes at
;;                     addr, one pixel (pen 0-15) a byte, 16 a row
;;   |SPRLOAD,"file",n[,count]  the same from a file, for sprites n..
;;   |SPRITE,n,x,y[,mag]  show sprite n at x (mode 2 pixels), y (lines) from
;;                     the picture's top-left; mag as the Plus (0 hides)
;;   |SPRCLEAR         hide them all
;;   |SPRHIT,a,b,@r%   r% = -1 if sprites a and b overlap, else 0
;;   |VER              the start-up banner again, with the firmware's credit
;;
;; Everything a CPC program can do still works the same: these are new
;; commands, with names no CPC ROM of note uses, and nothing changes until a
;; program uses one. New Next commands go in the table below.
;;
;; Memory: none of BASIC's. The init logs the command table itself (KL LOG
;; EXT) with its 4-byte block in the RAM shim (NX_NEXT_RSX) and returns
;; carry false, so the kernel does not take 4 bytes below HIMEM for it.
;; Variables, when commands need them, go in this "ROM" (the pages are RAM).
;;=============================================================================

J_KL_LOG_EXT    EQU $bcd1           ; (J_TXT_OUTPUT: sddos.asm)
J_TXT_SET_CURSOR EQU $bb75          ; H = column, L = row (from 1)
J_TXT_GET_CURSOR EQU $bb78

        ORG $c000
;; ---- background ROM header ----
        defb 1                    ; background ROM
        defb 1,0,0                ; mark, version, modification
        defw next_names
        jp      next_init         ; $C006
        jp      cmd_fast
        jp      cmd_slow
        jp      cmd_turbo
        jp      cmd_time
        jp      cmd_date
        jp      cmd_times
        jp      cmd_palette
        jp      cmd_sprdef
        jp      cmd_sprload
        jp      cmd_sprite
        jp      cmd_sprclear
        jp      cmd_sprhit
        jp      cmd_ver

next_names:
        defb "NEX", 'T'+$80       ; the ROM's name (the init entry)
        defb "FAS", 'T'+$80
        defb "SLO", 'W'+$80
        defb "TURB", 'O'+$80
        defb "TIM", 'E'+$80
        defb "DAT", 'E'+$80
        defb "TIME", 'S'+$80      ; (BASIC takes only letters, digits and '.'
                                  ; in a | name: no TIME$)
        defb "PALETT", 'E'+$80
        defb "SPRDE", 'F'+$80
        defb "SPRLOA", 'D'+$80
        defb "SPRIT", 'E'+$80
        defb "SPRCLEA", 'R'+$80
        defb "SPRHI", 'T'+$80
        defb "VE", 'R'+$80
        defb 0

;; BASIC 1.1's 'Improper argument' (error 5): LD A,5 then raise_error, which
;; resets the stack and goes to ON ERROR GOTO or the error message, so it
;; never returns. main.asm checks the ROM has it there.
BASIC_ERR_IMPROPER EQU $cb4d

;;=============================================================================
;; Initialisation (KL INIT BACK): DE = lowest, HL = highest free address.
;; Logs our commands in NX_NEXT_RSX, unless a second KL ROM WALK finds them
;; already in the chain (logging the same block twice would make the chain a
;; loop). Returns DE, HL unchanged and carry false: no memory taken.
next_init:
        push    de
        push    hl
        ld      de,NX_NEXT_RSX
        ld      hl,(address_of_first_ROM_or_RSX_chaining_blo)
_next_init_1:
        ld      a,h
        or      l
        jr      z,_next_init_2    ; end of the chain: not logged yet
        or      a
        sbc     hl,de
        jr      z,_next_init_3    ; already there
        add     hl,de
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a
        jr      _next_init_1
_next_init_2:
        ld      bc,NX_ROM_NEXT    ; B = 0: a ROM's table; C = its number
        ex      de,hl
        call    J_KL_LOG_EXT
        call    next_banner       ; the first time: the start-up banner
_next_init_3:
        call    spr_reset
        pop     hl
        pop     de
        or      a
        ret

;;=============================================================================
;; |TURBO,n, |FAST, |SLOW: the CPU speed (NEXTREG $07). Video, sound and the
;; 300Hz clock run from the video timing, so TIME, EVERY/AFTER, FRAME and
;; SOUND pitches stay the same; only programs run slower or faster. A CPC
;; reset (CALL 0, CTRL+SHIFT+ESC) goes back to 28MHz. |FAST and |SLOW ignore
;; parameters. The driver reads the speed back (NEXTREG $07 bits 5-4) to size
;; its screen check per tick.
;;
;; Setting the speed typed at Ready (direct mode) says "Speed now ...". From
;; a running program it says nothing, so its screen is left alone: BASIC
;; keeps the address of the line it is running at &AE1D, and that is 0 in
;; direct mode (BASIC 1.1: 'get current line address', also what puts "in
;; 10" after an error message; main.asm checks the ROM uses that address).
;; |TURBO with no parameter always says "Speed is ...": it was asked.
cmd_fast:
        ld      a,3
        jr      next_set
cmd_slow:
        ld      a,1               ; 7MHz (3.5MHz, 0, is slower than a CPC here)
        jr      next_set
cmd_turbo:                        ; A = parameters, IX = them
        or      a
        jr      z,_cmd_turbo_ask
        dec     a
        jr      nz,next_improper  ; more than one
        ld      a,(ix+1)
        or      a
        jr      nz,next_improper  ; > 255 (or negative)
        ld      a,(ix+0)
        cp      4
        jr      nc,next_improper
next_set:                         ; A = 0-3
        nextreg NR_TURBO,a
        ld      hl,msg_now
        ld      de,(NX_BASIC_CURLINE)
        ld      c,a
        ld      a,d
        or      e
        ret     nz                ; in a program: no message
        ld      a,c
        jr      next_say
_cmd_turbo_ask:
        ld      bc,PORT_NR_SEL
        ld      a,NR_TURBO
        out     (c),a
        inc     b
        in      a,(c)
        rrca
        rrca
        rrca
        rrca
        and     3                 ; bits 5-4: the speed now
        ld      hl,msg_is
;; "Speed now " / "Speed is " (HL), then speed A's MHz and a new line
next_say:
        push    af
        call    next_print
        pop     af
        ld      hl,msg_mhz
        or      a
        jr      z,_next_say_2
_next_say_1:
        inc     hl                ; skip a name: to the byte after its 0
        bit     7,(hl)
        jr      z,_next_say_1
        inc     hl
        dec     a
        jr      nz,_next_say_1
_next_say_2:
next_print:                       ; HL: text, ended by a byte with bit 7 set
        ld      a,(hl)
        and     $7f
        call    J_TXT_OUTPUT
        bit     7,(hl)
        inc     hl
        jr      z,next_print
        ret

next_improper:
        ld      hl,BASIC_ERR_IMPROPER
        ld      c,0               ; in BASIC (ROM 0)
        jp      LOW_KL_FAR_PCHL   ; (&001B) HL = address, C = upper ROM

;;=============================================================================
;; The real-time clock: NextZXOS M_GETDATE, through the SD card DOS's esxDOS
;; call (dos_getdate, ROM 7, by KL FAR PCHL). Parameters are addresses (@v),
;; last one first at IX: an RSX cannot tell @h% from @h or a number, so only
;; their count is checked; integer variables are what work. With no clock
;; (no RTC module, or no valid time) the numbers are all 0 and |TIME and
;; |DATE print "No clock".
;;
;; |TIME: "Mon 07 Dec 2026 22:15:30"; |TIME,@h%,@m%,@s%
cmd_time:
        or      a
        jr      nz,_cmd_time_1
        call    clk_read
        jp      c,clk_none
        call    clk_put_date
        ld      (hl),' '
        inc     hl
        call    clk_put_time
        jp      clk_print
_cmd_time_1:
        cp      3
        jr      nz,next_improper
        call    clk_read
        ld      a,(clk_s)
        ld      e,0
        call    clk_store         ; IX+0: seconds
        ld      a,(clk_m)
        call    clk_store         ; IX+2: minutes
        ld      a,(clk_h)
        jr      clk_store         ; IX+4: hours

;; |DATE: "Mon 07 Dec 2026"; |DATE,@d%,@mo%,@y%
cmd_date:
        or      a
        jr      nz,_cmd_date_1
        call    clk_read
        jr      c,clk_none
        call    clk_put_date
        jr      clk_print
_cmd_date_1:
        cp      3
        jr      nz,next_improper
        call    clk_read
        ld      e,0
        ld      hl,(clk_y)
        call    clk_store_hl      ; IX+0: year (1980-2107)
        ld      a,(clk_mo)
        call    clk_store         ; IX+2: month (1-12)
        ld      a,(clk_d)
        jr      clk_store         ; IX+4: day

;; |TIMES,@t$: "HH:MM:SS" into the first 8 characters of t$ (as t$ =
;; SPACE$(8) makes it; a string in the program text would be changed in the
;; program). Shorter than 8: Improper argument, nothing written.
cmd_times:
        dec     a
        jr      nz,next_improper
        ld      l,(ix+0)
        ld      h,(ix+1)          ; HL = the string's descriptor
        ld      a,(hl)            ; length
        cp      8
        jr      c,next_improper
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)            ; DE = its characters
        push    de
        call    clk_read
        ld      hl,clk_buf
        call    clk_put_time
        pop     de
        ld      hl,clk_buf
        ld      bc,8
        ldir
        ret

;; store A (E = 0, high byte) at the address at IX+0, then IX += 2
clk_store:
        ld      l,a
        ld      h,e
clk_store_hl:
        push    de
        ld      e,(ix+0)
        ld      d,(ix+1)
        ex      de,hl
        ld      (hl),e
        inc     hl
        ld      (hl),d
        pop     de
        inc     ix
        inc     ix
        ret

clk_none:
        ld      hl,msg_noclock
        jp      next_print
;; print clk_buf up to HL, then a new line
clk_print:
        ld      (hl),13
        inc     hl
        ld      (hl),10+$80
        ld      hl,clk_buf
        jp      next_print

;; Read the clock into clk_*: carry true if there is none (all 0 then).
clk_read:
        push    ix
        ld      hl,dos_getdate
        ld      c,NX_ROM_DOS
        call    LOW_KL_FAR_PCHL
        pop     ix
        jr      c,_clk_read_none
        ld      a,b
        srl     a
        push    hl                ; H = seconds
        ld      l,a
        ld      h,0
        push    de
        ld      de,1980
        add     hl,de
        pop     de
        ld      (clk_y),hl
        ld      a,c
        and     31
        jr      z,_clk_read_bad
        ld      (clk_d),a
        ld      a,c               ; month: B bit 0, C bits 7-5
        rlca
        rlca
        rlca
        and     7
        bit     0,b
        jr      z,_clk_read_0
        or      8
_clk_read_0:
        or      a
        jr      z,_clk_read_bad
        cp      13
        jr      nc,_clk_read_bad
        ld      (clk_mo),a
        ld      a,d
        rrca
        rrca
        rrca
        and     31
        ld      (clk_h),a
        ld      a,e
        and     31
        add     a,a
        ld      (clk_secs2),a     ; DE has seconds / 2
        rl      e                 ; minutes: D bits 2-0, E bits 7-5
        rl      d
        rl      e
        rl      d
        rl      e
        rl      d
        ld      a,d
        and     63
        ld      (clk_m),a
        pop     hl
        ld      a,h
        cp      60
        jr      c,_clk_read_1
        ld      a,(clk_secs2)     ; no whole seconds: the 2-second ones
_clk_read_1:
        ld      (clk_s),a
        or      a
        ret
_clk_read_bad:
        pop     hl
_clk_read_none:
        ld      hl,clk_d
        ld      b,clk_end - clk_d
_clk_read_2:
        ld      (hl),0
        inc     hl
        djnz    _clk_read_2
        scf
        ret

;; "Mon 07 Dec 2026" at clk_buf; HL = the end
clk_put_date:
        ;; weekday: 1980-01-01 was a Tuesday; 365 = 1 mod 7, so
        ;; (y + leap years before y + days before the month + leap day + d + 1)
        ;; mod 7, y = year - 1980, 0 = Sunday
        ld      a,(clk_y)
        sub     1980 and $ff      ; y (the year is 1980-2107: low byte works)
        ld      c,a
        add     a,3
        srl     a
        srl     a
        add     a,c               ; + leap years before
        ld      b,a
        ld      a,(clk_mo)
        ld      e,a
        ld      d,0
        ld      hl,clk_mdays-1
        add     hl,de
        ld      a,(hl)
        add     a,b
        ld      b,a
        ld      a,e
        cp      3
        jr      c,_clk_put_date_1
        ld      a,c
        and     3
        jr      nz,_clk_put_date_1
        inc     b                 ; after February in a leap year
_clk_put_date_1:
        ld      a,(clk_d)
        inc     a
        add     a,b
_clk_put_date_2:
        sub     7
        jr      nc,_clk_put_date_2
        add     a,7               ; 0-6
        ld      hl,clk_days
        call    clk_name
        ld      de,clk_buf
        ld      bc,3
        ldir
        ex      de,hl
        ld      (hl),' '
        inc     hl
        ld      a,(clk_d)
        call    clk_put2
        ld      (hl),' '
        inc     hl
        push    hl
        ld      a,(clk_mo)
        dec     a
        ld      hl,clk_months
        call    clk_name
        pop     de
        ld      bc,3
        ldir
        ex      de,hl
        ld      (hl),' '
        inc     hl
        push    hl
        ld      hl,(clk_y)
        ld      de,100
        xor     a                 ; (carry false)
_clk_put_date_3:
        sbc     hl,de
        jr      c,_clk_put_date_4
        inc     a
        jr      _clk_put_date_3
_clk_put_date_4:
        add     hl,de
        ld      c,l               ; year mod 100
        pop     hl
        call    clk_put2          ; century
        ld      a,c
        jr      clk_put2

;; HL = names (3 letters each), A = index: HL = that name
clk_name:
        ld      e,a
        add     a,a
        add     a,e
        ld      e,a
        ld      d,0
        add     hl,de
        ret

;; "HH:MM:SS" at HL; HL = the end
clk_put_time:
        ld      a,(clk_h)
        call    clk_put2
        ld      (hl),':'
        inc     hl
        ld      a,(clk_m)
        call    clk_put2
        ld      (hl),':'
        inc     hl
        ld      a,(clk_s)
;; A (0-99) as two digits at HL
clk_put2:
        ld      b,'0'-1
_clk_put2_1:
        inc     b
        sub     10
        jr      nc,_clk_put2_1
        add     a,'0'+10
        ld      (hl),b
        inc     hl
        ld      (hl),a
        inc     hl
        ret

clk_days:       defb "SunMonTueWedThuFriSat"
clk_months:     defb "JanFebMarAprMayJunJulAugSepOctNovDec"
;; days before each month, mod 7
clk_mdays:      defb 0,3,3,6,1,4,6,2,5,0,3,5
msg_noclock:    defb "No clock",13,10+$80

;; variables (this "ROM" is RAM)
clk_d:          defb 0
clk_mo:         defb 0
clk_y:          defw 0
clk_h:          defb 0
clk_m:          defb 0
clk_s:          defb 0
clk_secs2:      defb 0
clk_end:
clk_buf:        defs 32

        include "banner.asm"

msg_now:        defb "Speed now", ' '+$80
msg_is:         defb "Speed is", ' '+$80
msg_mhz:        defb "3.5MHz",13,10+$80
                defb "7MHz",13,10+$80
                defb "14MHz",13,10+$80
                defb "28MHz",13,10+$80

next_end:
        ASSERT next_end <= $10000

;;=============================================================================
;; The start-up banner and |VER. The text is in banner.asm. At start-up the
;; firmware prints nothing (its Amstrad banner is left out under NEXT) and
;; BASIC's " BASIC 1.1" is cut to nothing in the Next's copy of BASIC
;; (main.asm), so KL ROM WALK's call of next_init, which comes before BASIC's
;; sign-on and its Ready, prints this banner on the cleared MODE 1 screen.
BNR_VER         EQU $fc
BNR_VERSION     EQU $fd
BNR_SPEED       EQU $fe
BNR_RAM         EQU $ff

cmd_ver:
        or      a
        jp      nz,next_improper
        ld      c,1
        jr      ver_print
next_banner:
        call    ram_probe
        ld      hl,$0102          ; column 1, line 2: where the CPC's starts
        call    J_TXT_SET_CURSOR
        ld      c,0
ver_print:                        ; C = 1: |VER, with BNR_VER's lines
        ld      hl,banner_text
_ver_print_line:                  ; each line goes into ver_buf, then out
        ld      de,ver_buf
_ver_print_1:
        ld      a,(hl)
        inc     hl
        or      a
        jp      z,ver_flush       ; the end
        cp      13
        jr      z,_ver_print_1    ; (ver_flush's new line is CR LF)
        cp      10
        jr      z,_ver_print_lf
        cp      BNR_VER
        jr      z,_ver_print_ver
        cp      BNR_VERSION
        jr      z,_ver_print_version
        cp      BNR_SPEED
        jr      z,_ver_print_speed
        cp      BNR_RAM
        jr      z,_ver_print_ram
        call    _ver_print_put
        jr      _ver_print_1
_ver_print_lf:
        call    ver_flush
        ld      a,13
        call    J_TXT_OUTPUT
        ld      a,10
        call    J_TXT_OUTPUT
        jr      _ver_print_line
_ver_print_ver:
        ld      a,c
        or      a
        jr      nz,_ver_print_1
_ver_print_skip:                  ; not |VER: skip the line
        ld      a,(hl)
        inc     hl
        cp      10
        jr      nz,_ver_print_skip
        jr      _ver_print_1
_ver_print_version:
        push    hl
        ld      hl,banner_version
        jr      _ver_print_text
_ver_print_ram:
        push    hl
        ld      hl,msg_1024
        ld      a,(ram_2m)
        or      a
        jr      z,_ver_print_text
        ld      hl,msg_2048
        jr      _ver_print_text
_ver_print_speed:                 ; the name of the speed now (bits 5-4)
        push    hl
        ld      a,NR_TURBO
        call    nr_read
        rrca
        rrca
        rrca
        rrca
        and     3
        ld      hl,msg_mhz
        jr      z,_ver_print_text
_ver_print_speed_1:
        inc     hl                ; skip a name (to the byte after its end)
        bit     7,(hl)
        jr      z,_ver_print_speed_1
        inc     hl
        dec     a
        jr      nz,_ver_print_speed_1
_ver_print_text:                  ; HL's text, to a byte under 32, into the line
        ld      a,(hl)
        inc     hl
        cp      ' '
        call    nc,_ver_print_put
        jr      nc,_ver_print_text
        pop     hl
        jr      _ver_print_1
_ver_print_put:                   ; A into the line (64 characters at most)
        push    af
        ld      a,e
        cp      low (ver_buf+64)
        jr      z,_ver_print_put_1
        pop     af
        ld      (de),a
        inc     de
        or      a                 ; (no carry)
        ret
_ver_print_put_1:
        pop     af
        or      a
        ret

;; Print the line in ver_buf (to DE), a word at a time: a word that would not
;; fit before the window's last column starts a new line (so MODE 0's 20
;; columns break the banner between words). HL, C kept.
ver_flush:
        push    hl
        push    bc
        xor     a
        ld      (de),a
        call    J_TXT_GET_WINDOW  ; H = left, D = right column
        ld      a,d
        sub     h
        ld      (ver_w),a         ; the columns a line uses: width - 1
        ld      hl,ver_buf
_ver_flush_1:                     ; B = a word's length with its spaces before
        ld      a,(hl)
        or      a
        jr      z,_ver_flush_end
        ld      d,h
        ld      e,l
        ld      b,0
_ver_flush_sp:
        ld      a,(hl)
        cp      ' '
        jr      nz,_ver_flush_word
        inc     b
        inc     hl
        jr      _ver_flush_sp
_ver_flush_word:
        ld      a,(hl)
        or      a
        jr      z,_ver_flush_fit
        cp      ' '
        jr      z,_ver_flush_fit
        inc     b
        inc     hl
        jr      _ver_flush_word
_ver_flush_fit:
        push    hl
        push    de
        call    J_TXT_GET_CURSOR  ; H = column, from 1
        pop     de
        ld      a,h
        dec     a                 ; the columns used
        jr      z,_ver_flush_out  ; at the start of a line: it goes here
        add     a,b
        ld      hl,ver_w
        cp      (hl)
        jr      c,_ver_flush_out
        jr      z,_ver_flush_out
        ld      a,13              ; a new line, without the spaces
        call    J_TXT_OUTPUT
        ld      a,10
        call    J_TXT_OUTPUT
_ver_flush_skip:
        ld      a,(de)
        cp      ' '
        jr      nz,_ver_flush_out
        inc     de
        jr      _ver_flush_skip
_ver_flush_out:
        pop     hl                ; the word's end
_ver_flush_2:
        ld      a,e
        cp      l
        jr      nz,_ver_flush_3
        ld      a,d
        cp      h
        jr      z,_ver_flush_1
_ver_flush_3:
        ld      a,(de)
        call    J_TXT_OUTPUT
        inc     de
        jr      _ver_flush_2
_ver_flush_end:
        pop     bc
        pop     hl
        ret

;; A = NEXTREG; returns its value in A (BC, DE, HL kept). With interrupts
;; off: the interrupt selects registers too.
nr_read:
        push    bc
        ld      c,a
        ld      a,i               ; P/V = interrupts on
        push    af
        di
        ld      a,c
        call    nr_get
        ld      c,a
        pop     af
        jp      po,_nr_read_1
        ei
_nr_read_1:
        ld      a,c
        pop     bc
        ret
nr_get:                           ; the same, interrupts already off; uses BC
        ld      bc,PORT_NR_SEL
        out     (c),a
        inc     b
        in      a,(c)
        ret

;; How much memory the Next has: 1MB (768K for programs, pages 0-95) or 2MB
;; (pages 0-223). No register says, so page 223 is tried: on a 2MB Next it
;; keeps what is written to it, and page 95 (where a 1MB Next could wrap to)
;; does not change. Both pages are put back as they were.
ram_probe:
        ld      a,i
        push    af
        di
        ld      a,NR_MMU0+2
        call    nr_get
        ld      d,a               ; D, E = the pages in slots 2, 3
        ld      a,NR_MMU0+3
        call    nr_get
        ld      e,a
        push    de
        nextreg NR_MMU0+2,95
        nextreg NR_MMU0+3,223
        ld      hl,$4000          ; page 95
        ld      de,$6000          ; page 223
        ld      b,(hl)
        ld      a,(de)
        ld      c,a
        ld      (hl),0
        ld      a,$a5
        call    _ram_probe_try
        ld      a,$5a
        call    nc,_ram_probe_try
        ld      a,0
        jr      c,_ram_probe_1
        inc     a                 ; 2MB
_ram_probe_1:
        ld      (ram_2m),a
        ld      a,c
        ld      (de),a
        ld      (hl),b
        pop     de
        ld      a,d
        nextreg NR_MMU0+2,a
        ld      a,e
        nextreg NR_MMU0+3,a
        pop     af
        ret     po
        ei
        ret
_ram_probe_try:                   ; carry if page 223 is not there
        ld      (de),a
        ex      de,hl
        cp      (hl)
        ex      de,hl
        scf
        ret     nz
        ld      a,(hl)
        or      a                 ; (clears carry)
        ret     z
        scf
        ret

msg_1024:       defb "1024",0
msg_2048:       defb "2048",0
ram_2m:         defb 0
ver_w:          defb 0
ver_buf:        defs 65

;;=============================================================================
;; |PALETTE,i,&GRB[,&GRB2]: colour i = &0GRB (the Plus ASIC's 12 bits; the
;; Next keeps the top 3 of each 4), flashing with &GRB2 at INK's speed. The
;; driver keeps the colours (it shows them on each ink flash and the
;; firmware's inks no longer reach a pen it has; SCR SET INK gives the pen
;; back). i over 31 or a colour over &FFF: Improper argument.
cmd_palette:
        cp      2
        jr      z,_cmd_palette_2
        cp      3
        jp      nz,next_improper
        call    pal_colour        ; IX+0: the second colour
        push    de
        call    pal_colour        ; IX+2: the first
        pop     hl
        jr      _cmd_palette_3
_cmd_palette_2:
        call    pal_colour
        ld      h,d
        ld      l,e
_cmd_palette_3:
        ld      a,(ix+1)          ; the colour number
        or      a
        jp      nz,next_improper
        ld      a,(ix+0)
        cp      32
        jp      nc,next_improper
        ld      c,a
        ld      a,DRV_NX_PALETTE
        rst     $08               ; LOW JUMP: lower ROM on, to the driver
        defw    nx_d_next
        ret

;; DE = the parameter at IX, 0-&FFF (or Improper argument); IX += 2
pal_colour:
        ld      e,(ix+0)
        ld      d,(ix+1)
        inc     ix
        inc     ix
        ld      a,d
        and     $f0
        ret     z
        jp      next_improper

;;=============================================================================
;; Sprites: the CPC Plus's 16, on the Next's hardware sprites, and 112 more.
;; Sprite n (0-127) shows 4-bit pattern n (the 16K pattern RAM holds 128),
;; pen 0 transparent, pens 1-15 from |PALETTE 17-31 (the driver keeps the
;; sprites' first palette, entries 1-15). Positions are the Plus's: x in mode
;; 2 pixels, y in lines, from the top-left of the CPC picture, which is at
;; Layer 2 (0,28) in the 320x256 coordinates sprites share with Layer 2's
;; 640x256 mode: Next X = x/2, Y = 28+y. Sprites are clipped to the picture
;; (on a Plus the border is in front of them) and sprite 0 is in front, as
;; on the Plus. See docs/next-rom.md.

NR_SPR_LAYERS   EQU $15
NR_SPR_CLIP     EQU $19
NR_SPR_TRANSP   EQU $4b
NX_SPR_SEL      EQU $303b
NX_SPR_ATTR     EQU $57
NX_SPR_PAT      EQU $5b
J_CAS_IN_OPEN   EQU $bc77
J_CAS_IN_CLOSE  EQU $bc7a
J_CAS_IN_CHAR   EQU $bc80
RST_RAM_LAM     EQU $20               ; LD A,(HL) from RAM, ROMs off

;; all hidden, layers on (sprites over Layer 2 over the ULA, sprite 0 in
;; front, over the border but clipped to the CPC picture), pen 0 clear
spr_reset:
        nextreg NR_SPR_TRANSP,0
        nextreg NR_CLIP_CTRL,%00000010    ; sprite clip index to x1
        nextreg NR_SPR_CLIP,0
        nextreg NR_SPR_CLIP,159           ; (X doubled over the border)
        nextreg NR_SPR_CLIP,28
        nextreg NR_SPR_CLIP,28+199
        nextreg NR_SPR_LAYERS,%01100011   ; 0 in front, clip, SLU, border, on
;; |SPRCLEAR: every sprite hidden (positions kept)
cmd_sprclear:
        ld      hl,spr_tab
        ld      de,5
        ld      b,128
_spr_clear_1:
        ld      (hl),0            ; byte 0: magnification
        add     hl,de
        djnz    _spr_clear_1
        ld      bc,NX_SPR_SEL
        xor     a
        out     (c),a
        ld      e,128
_spr_clear_2:
        out     (NX_SPR_ATTR),a   ; 4 bytes (attribute 3 bit 6 clear): hidden
        out     (NX_SPR_ATTR),a
        out     (NX_SPR_ATTR),a
        out     (NX_SPR_ATTR),a
        dec     e
        jr      nz,_spr_clear_2
        ret

;; A = the parameter at IX as a sprite number 0-127 (or Improper argument);
;; HL = its entry in spr_tab. IX kept.
spr_num:
        ld      a,(ix+1)
        or      a
        jp      nz,next_improper
        ld      a,(ix+0)
        cp      128
        jp      nc,next_improper
spr_entry:                        ; A = 0-127 -> HL = spr_tab + 5*A
        push    de
        ld      l,a
        ld      h,0
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl
        add     hl,de
        ld      de,spr_tab
        add     hl,de
        pop     de
        ret

;; |SPRDEF,n,addr: 256 bytes at addr (RAM, under the ROMs too), the Plus's
;; layout: a byte a pixel, its low 4 bits the pen, 16 to a row, top first.
cmd_sprdef:
        cp      2
        jp      nz,next_improper
        ld      l,(ix+0)
        ld      h,(ix+1)
        inc     ix
        inc     ix
        push    hl
        call    spr_num
        pop     hl
        ld      de,spr_buf
        ld      b,128
        ;; all of it in &4000-&BFFF (where a program's data usually is):
        ;; plain RAM here, read directly; else through RAM LAM, which is
        ;; slower (about 4ms a sprite at 28MHz) but sees under the ROMs
        ld      a,h
        cp      $40
        jr      c,_cmd_sprdef_1
        cp      $bf
        jr      nc,_cmd_sprdef_1
_cmd_sprdef_0:
        ld      a,(hl)
        inc     hl
        add     a,a
        add     a,a
        add     a,a
        add     a,a
        ld      c,a
        ld      a,(hl)
        inc     hl
        and     $0f
        or      c
        ld      (de),a
        inc     de
        djnz    _cmd_sprdef_0
        jr      _cmd_sprdef_2
_cmd_sprdef_1:
        rst     RST_RAM_LAM
        inc     hl
        add     a,a
        add     a,a
        add     a,a
        add     a,a
        ld      c,a
        rst     RST_RAM_LAM
        inc     hl
        and     $0f
        or      c
        ld      (de),a
        inc     de
        djnz    _cmd_sprdef_1
_cmd_sprdef_2:
        ld      a,(ix+0)
;; pattern A from spr_buf (128 bytes, two pixels a byte, left one high)
spr_pattern:
        srl     a                 ; select: 256-byte slot, bit 7 the half
        jr      nc,_spr_pattern_1
        or      $80
_spr_pattern_1:
        ld      bc,NX_SPR_SEL
        out     (c),a
        ld      hl,spr_buf
        ld      bc,128*256+NX_SPR_PAT
        otir
        ret

;; |SPRLOAD,"file",n[,count]: count (default 1) sprites of 256 bytes each,
;; as |SPRDEF, from a file (a binary file saved with SAVE "f",B,addr,256*count
;; or one with no header), into n, n+1, ... A shorter file fills what it has
;; (the last one padded with pen 0). The SD card DOS reports a missing file
;; itself, as for LOAD, and nothing changes.
cmd_sprload:
        ld      c,1
        cp      2
        jr      z,_cmd_sprload_2
        cp      3
        jp      nz,next_improper
        ld      a,(ix+1)
        or      a
        jp      nz,next_improper
        ld      c,(ix+0)          ; the count, 1-128
        inc     ix
        inc     ix
_cmd_sprload_2:
        call    spr_num           ; n
        ld      b,a
        ld      a,c
        or      a
        jp      z,next_improper
        add     a,b
        cp      129
        jp      nc,next_improper  ; past sprite 127
        ld      a,b
        ld      (spr_ld_n),a
        ld      a,c
        ld      (spr_ld_count),a
        ld      l,(ix+2)          ; the name's descriptor: length, address
        ld      h,(ix+3)
        ld      b,(hl)
        inc     hl
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a
        ld      de,0              ; (the DOS has its own buffer)
        call    J_CAS_IN_OPEN
        ret     nc                ; not there (reported) or a file open
        xor     a
        ld      (spr_ld_eof),a
_cmd_sprload_3:
        xor     a
        ld      (spr_ld_got),a
        ld      hl,spr_buf
        ld      b,128
_cmd_sprload_4:
        call    spr_in_char
        add     a,a
        add     a,a
        add     a,a
        add     a,a
        ld      c,a
        call    spr_in_char
        and     $0f
        or      c
        ld      (hl),a
        inc     hl
        djnz    _cmd_sprload_4
        ld      a,(spr_ld_got)
        or      a
        jr      z,_cmd_sprload_5  ; nothing of this one in the file
        ld      a,(spr_ld_n)
        call    spr_pattern
        ld      hl,spr_ld_n
        inc     (hl)
        ld      hl,spr_ld_count
        dec     (hl)
        jr      z,_cmd_sprload_5
        ld      a,(spr_ld_eof)
        or      a
        jr      z,_cmd_sprload_3
_cmd_sprload_5:
        jp      J_CAS_IN_CLOSE

;; the next byte of the file, 0 after its end (spr_ld_eof); spr_ld_got: a
;; byte of this sprite came from the file. Keeps BC, HL.
spr_in_char:
        ld      a,(spr_ld_eof)
        or      a
        ld      a,0
        ret     nz
        push    bc
        push    hl
        call    J_CAS_IN_CHAR
        pop     hl
        pop     bc
        jr      c,_spr_in_char_ok
        cp      $1a               ; a byte &1A: CAS IN CHAR's soft end, read on
        jr      z,_spr_in_char_ok
        ld      a,1
        ld      (spr_ld_eof),a
        xor     a
        ret
_spr_in_char_ok:
        push    af
        ld      a,1
        ld      (spr_ld_got),a
        pop     af
        ret

;; |SPRITE,n,x,y[,mag]: x, y signed; mag the Plus's magnification: X in bits
;; 3-2, Y in bits 1-0, each 0 hidden, 1, 2, 3 = x1, x2, x4. With no mag: the
;; sprite's last one, or x1 (5) if it has none (hidden).
cmd_sprite:
        cp      3
        jr      z,_cmd_sprite_3
        cp      4
        jp      nz,next_improper
        ld      a,(ix+1)
        or      a
        jp      nz,next_improper
        ld      a,(ix+0)
        cp      16
        jp      nc,next_improper
        inc     ix
        inc     ix
        jr      _cmd_sprite_4
_cmd_sprite_3:
        ld      a,$ff             ; none given
_cmd_sprite_4:
        ld      (spr_mag),a
        ld      e,(ix+0)
        ld      d,(ix+1)
        ld      (spr_y),de
        ld      e,(ix+2)
        ld      d,(ix+3)
        ld      (spr_x),de
        inc     ix
        inc     ix
        inc     ix
        inc     ix
        call    spr_num           ; A = n, HL = its entry
        ld      c,a
        ld      a,(spr_mag)
        cp      $ff
        jr      nz,_cmd_sprite_5
        ld      a,(hl)
        or      a
        jr      nz,_cmd_sprite_5
        ld      a,5
_cmd_sprite_5:
        ld      (hl),a
        inc     hl
        ld      de,(spr_x)
        ld      (hl),e
        inc     hl
        ld      (hl),d
        inc     hl
        ld      de,(spr_y)
        ld      (hl),e
        inc     hl
        ld      (hl),d
        ld      a,c
;; sprite A's attributes, from spr_tab: X = x/2, Y = 28+y (9 bits each, the
;; hardware wraps at 512, so one well off the picture is hidden instead)
spr_show:
        ld      (spr_n),a
        call    spr_entry
        ld      c,(hl)            ; mag
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)            ; DE = x
        inc     hl
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a               ; HL = y
        sra     d
        rr      e                 ; DE = X
        push    bc
        ld      bc,28
        add     hl,bc             ; HL = Y
        push    hl                ; X in -64..319?
        ld      hl,64
        add     hl,de
        ld      bc,384
        or      a
        sbc     hl,bc
        pop     hl
        jr      nc,_spr_show_off
        push    hl                ; Y in -64..255?
        ld      bc,64
        add     hl,bc
        ld      bc,320
        or      a
        sbc     hl,bc
        pop     hl
        jr      nc,_spr_show_off
        pop     bc
        ld      a,c
        and     $0c
        jr      z,_spr_show_hide
        ld      a,c
        and     $03
        jr      z,_spr_show_hide
        ;; attribute 4: 4-bit, N6, X scale (Plus x1, x2: Next x1; x4: x2),
        ;; Y scale (x1, x2, x4), Y bit 8
        dec     a
        add     a,a
        or      $80
        ld      b,a
        ld      a,c
        and     $0c
        cp      $0c
        jr      nz,_spr_show_1
        set     3,b
_spr_show_1:
        ld      a,h
        and     1
        or      b
        ld      b,a
        ld      a,(spr_n)
        rrca
        jr      nc,_spr_show_2
        set     6,b
_spr_show_2:
        ld      a,(spr_n)
        push    bc
        ld      bc,NX_SPR_SEL
        out     (c),a
        pop     bc
        ld      a,e
        out     (NX_SPR_ATTR),a   ; X
        ld      a,l
        out     (NX_SPR_ATTR),a   ; Y
        ld      a,d
        and     1
        out     (NX_SPR_ATTR),a   ; palette offset 0, X bit 8
        ld      a,(spr_n)
        srl     a
        or      $c0
        out     (NX_SPR_ATTR),a   ; visible, attribute 4 follows, pattern
        ld      a,b
        out     (NX_SPR_ATTR),a
        ret
_spr_show_off:
        pop     bc
_spr_show_hide:
        ld      a,(spr_n)
        ld      bc,NX_SPR_SEL
        out     (c),a
        xor     a
        out     (NX_SPR_ATTR),a
        out     (NX_SPR_ATTR),a
        out     (NX_SPR_ATTR),a
        out     (NX_SPR_ATTR),a
        ret

;; |SPRHIT,a,b,@r%: r% = -1 if both are shown and their boxes (as the Next
;; shows them) overlap, else 0
cmd_sprhit:
        cp      3
        jp      nz,next_improper
        ld      l,(ix+0)
        ld      h,(ix+1)
        ld      (spr_res),hl
        inc     ix
        inc     ix
        call    spr_num
        ld      de,spr_box_b
        call    spr_box
        push    af
        inc     ix
        inc     ix
        call    spr_num
        ld      de,spr_box_a
        call    spr_box
        jr      c,_cmd_sprhit_no
        pop     af
        jr      c,_cmd_sprhit_no2
        ld      hl,spr_box_a+0    ; a.left < b.right
        ld      de,spr_box_b+2
        call    spr_lt
        jr      nc,_cmd_sprhit_no2
        ld      hl,spr_box_b+0    ; b.left < a.right
        ld      de,spr_box_a+2
        call    spr_lt
        jr      nc,_cmd_sprhit_no2
        ld      hl,spr_box_a+4    ; a.top < b.bottom
        ld      de,spr_box_b+6
        call    spr_lt
        jr      nc,_cmd_sprhit_no2
        ld      hl,spr_box_b+4    ; b.top < a.bottom
        ld      de,spr_box_a+6
        call    spr_lt
        jr      nc,_cmd_sprhit_no2
        ld      de,$ffff
        jr      _cmd_sprhit_out
_cmd_sprhit_no:
        pop     af
_cmd_sprhit_no2:
        ld      de,0
_cmd_sprhit_out:
        ld      hl,(spr_res)
        ld      (hl),e
        inc     hl
        ld      (hl),d
        ret

;; carry if the word at HL < the word at DE
spr_lt:
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a
        ld      a,(de)
        inc     de
        ld      b,a
        ld      a,(de)
        ld      d,a
        ld      e,b
        or      a
        sbc     hl,de
        ret

;; the box of sprite entry HL at DE: left, right, top, bottom (Next pixels
;; and lines, + &8000 so they compare unsigned). Carry: hidden.
spr_box:
        ld      c,(hl)            ; mag
        ld      a,c
        and     $0c
        scf
        ret     z
        ld      a,c
        and     $03
        scf
        ret     z
        push    de
        inc     hl
        ld      e,(hl)
        inc     hl
        ld      d,(hl)
        inc     hl
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a               ; HL = y
        sra     d
        rr      e                 ; DE = X
        ex      (sp),hl           ; HL = the box, (SP) = y
        ld      a,d
        xor     $80
        ld      d,a
        ld      (hl),e            ; left
        inc     hl
        ld      (hl),d
        inc     hl
        push    hl
        ld      hl,16
        ld      a,c
        and     $0c
        cp      $0c
        jr      nz,_spr_box_1
        add     hl,hl             ; X x4 on the Plus: 32 Next pixels
_spr_box_1:
        add     hl,de
        ex      de,hl
        pop     hl
        ld      (hl),e            ; right
        inc     hl
        ld      (hl),d
        inc     hl
        pop     de                ; y
        ld      a,d
        xor     $80
        ld      d,a
        ld      (hl),e            ; top
        inc     hl
        ld      (hl),d
        inc     hl
        push    hl
        ld      hl,16
        ld      a,c
        and     $03
_spr_box_2:
        dec     a
        jr      z,_spr_box_3
        add     hl,hl
        jr      _spr_box_2
_spr_box_3:
        add     hl,de
        ex      de,hl
        pop     hl
        ld      (hl),e            ; bottom
        inc     hl
        ld      (hl),d
        or      a
        ret

;; ---- sprite variables ----
spr_tab:        defs 128*5        ; per sprite: mag, x, y (the Plus's values)
spr_buf:        defs 128          ; a pattern, Next 4-bit
spr_n:          defb 0
spr_mag:        defb 0
spr_x:          defw 0
spr_y:          defw 0
spr_res:        defw 0
spr_ld_n:       defb 0
spr_ld_count:   defb 0
spr_ld_got:     defb 0
spr_ld_eof:     defb 0
spr_box_a:      defs 8
spr_box_b:      defs 8
