;;=============================================================================
;; NEXT HARDWARE LAYER (lower ROM part)
;;
;; Created with Claude Opus 5.5
;; Guided by Brett Hallen, Dec 2026
;;
;; Only assembled with NEXT defined. Lives in the first 8K of the firmware so it
;; stays visible while the driver page is mapped into slot 1 ($2000-$3FFF).
;;
;; CPC hardware is replaced as follows:
;;   Gate Array ROM/mode    -> MMU slots 0,1 (lower ROM) and 6,7 (upper ROM)
;;   Gate Array RAM config  -> MMU slots 2-5 + Layer 2 write-paging bank
;;   Gate Array pen/colour  -> Layer 2 palette / fallback colour (border)
;;   CRTC offset / base     -> driver: Layer 2 Y scroll or full redraw
;;   300Hz interrupt + VSYNC-> Next line interrupt, 6 per frame
;;   PPI/PSG keyboard       -> driver: Next keyboard mapped to CPC matrix
;;   PSG sound              -> driver: Next AY (pitch rescaled 1MHz -> 1.75MHz)
;;   Screen RAM             -> stays in CPC RAM; every firmware write is
;;                             mirrored into Layer 2 by the driver
;;=============================================================================

;;-----------------------------------------------------------------------------
;; Driver call trampoline
;; Usage:   call nx_drv
;;          defw DRV_xxx
;; Maps the driver page into slot 1, calls DRV_xxx with all registers as
;; passed, restores slot 1 and the interrupt state and returns to the caller
;; of the stub with the registers DRV_xxx returned.
nx_drv:
        ex      (sp),hl           ; HL -> inline address, (SP) = caller's HL
        push    af
        ;; Interrupts off before nx_tgt is written: the interrupt handler calls
        ;; nx_drv too (keyboard scan, sound), and one arriving between storing
        ;; nx_tgt and the DI would replace the target, so this call would run
        ;; the keyboard scan with the caller's registers as its buffer pointers
        ;; and write over the firmware (the MODE 0 crash).
        ld      a,i               ; P/V = IFF2
        di
        push    af
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a
        ld      (nx_tgt),hl
        pop     af                ; P/V = IFF2 again
        ld      a,0
        jp      po,_nx_drv_1
        inc     a
_nx_drv_1:
        ld      (nx_iff),a
        nextreg $51,NX_PG_DRV
        push    bc                ; write-paging off: driver writes reach its page
        ld      bc,PORT_L2
        ld      a,%00001010
        out     (c),a
        pop     bc
        pop     af
        pop     hl                ; caller's HL; (SP) = return to stub's caller
        call    _nx_drv_jp
        push    af
        push    bc                ; write-paging back on (&0000-&3FFF -> CPC RAM)
        ld      bc,PORT_L2
        ld      a,%00001011
        out     (c),a
        pop     bc
        nextreg $51,NX_PG_FW+1
        ld      a,(nx_iff)
        or      a
        jr      z,_nx_drv_2
        call    nx_late_check
        jr      nz,_nx_drv_late
        pop     af
        ei
        ret
_nx_drv_late:
        ;; The 300Hz line interrupt came and went while we held interrupts
        ;; off: deliver it now. The handler ends with EI; RET.
        pop     af
        rst     $38
        ret
_nx_drv_2:
        pop     af
        ret
_nx_drv_jp:
        push    hl
        ld      hl,(nx_tgt)
        ex      (sp),hl
        ret

;; HL = current raster line (NR $1E/$1F). Uses A, BC. The line can change
;; between the two reads: from 255 to 256 that read 0 (MSB 0, then LSB 0),
;; and the tick count took the interrupt for a whole frame of ticks. So the
;; MSB is read again, and all of it again if it changed. (At 3.5MHz the
;; reads take an eighth of a line, so this was seen there first.)
nx_raster:
        ld      bc,PORT_NR_SEL
        ld      a,NR_RASTER_MSB
        out     (c),a
        inc     b
        in      a,(c)
        and     1
        ld      h,a
        dec     b
        ld      a,NR_RASTER_LSB
        out     (c),a
        inc     b
        in      l,(c)
        dec     b
        ld      a,NR_RASTER_MSB
        out     (c),a
        inc     b
        in      a,(c)
        and     1
        cp      h
        jr      nz,nx_raster
        ret

;; A Next line interrupt is a pulse of only 32-36 CPU cycles that the
;; acknowledge does not hold (zxnext.vhd), so one that arrives while a driver
;; call holds interrupts off is lost. NEXTREG $C8 bit 1 records that a line
;; interrupt was generated (core 3.01.09 on); nx_int_tick clears it, so if it
;; is set here an interrupt came and was not serviced. On the way out of
;; nx_drv: NZ if so. Keeps BC, DE, HL.
nx_late_check:
        push    bc
        ld      bc,PORT_NR_SEL
        ld      a,NR_INT_STATUS0
        out     (c),a
        inc     b
        in      a,(c)
        pop     bc
        and     2
        ret

;; after SBC: if it borrowed, add the lines per frame
nx_mod_frame:
        ret     nc
        push    de
        ld      de,(nx_frame_lines)
        add     hl,de
        pop     de
        ret

;; Driver entry stubs
nx_d_mirror_byte:
        call    nx_drv
        defw    DRV_MIRROR_BYTE
nx_d_mirror_run:
        call    nx_drv
        defw    DRV_MIRROR_RUN
nx_d_set_offset:
        call    nx_drv
        defw    DRV_SET_OFFSET
nx_d_mode_check:
        call    nx_drv
        defw    DRV_MODE_CHECK
nx_d_set_colour:
        call    nx_drv
        defw    DRV_SET_COLOUR
nx_d_kbd_scan:
        call    nx_drv
        defw    DRV_KBD_SCAN
nx_d_sound_reg:
        call    nx_drv
        defw    DRV_SOUND_REG
nx_d_mode_clear:
        call    nx_drv
        defw    DRV_MODE_CLEAR
nx_d_set_inks:
        call    nx_drv
        defw    DRV_SET_INKS
nx_d_frame:
        call    nx_drv
        defw    DRV_FRAME
nx_d_next:                        ; the NEXT ROM's driver calls (RST 1 here)
        call    nx_drv
        defw    DRV_NEXT

;; SCR SET INK / SCR SET BORDER: A = pen (0 border, 1-16 pens 0-15) is the
;; firmware's again if |PALETTE had it. Keeps all.
nx_ink_release:
        push    bc
        push    af
        ld      c,a
        ld      a,DRV_NX_RELEASE
        call    nx_d_next
        pop     af
        pop     bc
        ret

;; Mirror a line of D/C bytes starting at screen address HL (registers kept)
nx_mirror_run_d:
        push    bc
        ld      b,d
        call    nx_d_mirror_run
        pop     bc
        ret
nx_mirror_run_c:
        push    bc
        ld      b,c
        call    nx_d_mirror_run
        pop     bc
        ret

;; SCR SW ROLL helper: copy one line (original routine) then mirror it
;; DE = destination, C = byte count
nx_sw_roll_line:
        push    de
        push    bc
        call    _scr_sw_roll_65
        pop     bc
        pop     hl
        jr      nx_mirror_run_c

;;-----------------------------------------------------------------------------
;; Gate Array write from lower-ROM code (any function).
;; A = value as it would be written to &7Fxx. All registers and flags kept.
nx_ga_out_rom_c:
        push    af
        ld      a,c
        jr      _nx_ga_rom
nx_ga_out_rom_a:
        push    af
_nx_ga_rom:
        bit     7,a
        jr      z,_nx_ga_rom_pen  ; pen select/colour: only used by set_colour_for_a_pen
        bit     6,a
        jp      z,nx_ga_rmr_pushed; ROM/mode register
;; RAM configuration (6128 banking)
        push    bc
        push    de
        push    hl
        and     $07
        ld      (RAM_bank_number_next),a
        add     a,a
        add     a,a               ; A = config*4
        ld      de,nx_ram_config_table
        add     a,e
        ld      e,a
        adc     a,d
        sub     e
        ld      d,a               ; DE -> four bank numbers
        ld      hl,nx_blk_pg
        ld      b,4
_nx_ga_rom_cfg:
        ld      a,(de)
        add     a,a
        add     a,NX_PG_RAM
        ld      (hl),a
        inc     de
        inc     hl
        djnz    _nx_ga_rom_cfg
        ld      a,(nx_blk_pg+1)
        nextreg $52,a
        inc     a
        nextreg $53,a
        ld      a,(nx_blk_pg+2)
        nextreg $54,a
        inc     a
        nextreg $55,a
        ld      a,(nx_blk_pg+0)   ; Layer 2 write-paging follows block 0
        srl     a
        nextreg NR_L2_SHADOW,a
        pop     hl
        pop     de
        pop     bc
        jp      nx_ga_apply_pushed
_nx_ga_rom_pen:
        pop     af
        ret

;; 6128 RAM configurations: bank for blocks 0-3
nx_ram_config_table:
        defb 0,1,2,3, 0,1,2,7, 4,5,6,7, 0,3,2,7
        defb 0,4,2,3, 0,5,2,3, 0,6,2,3, 0,7,2,3

;;-----------------------------------------------------------------------------
;; One-off hardware set-up, called from MC START PROGRAM with SP valid and the
;; CPC RAM configuration 0 already in slots 2-5.
nx_hw_init:
        nextreg $51,NX_PG_DRV     ; the shim image is in the driver page
        ld      hl,nx_ramshim_image
        ld      de,NX_RAM
        ld      bc,nx_ramshim_end - nx_ramshim_start
        ldir
        nextreg $51,NX_PG_FW+1
        nextreg NR_TURBO,3        ; 28MHz
        ;; DivMMC automap off: our RSTs must not page in esxDOS
        ld      bc,PORT_NR_SEL
        ld      a,NR_PERIPH5
        out     (c),a
        inc     b
        in      a,(c)
        and     $ef
        out     (c),a
        xor     a
        out     ($e3),a
        ;; Layer 2 write-paging for &0000-&3FFF -> CPC RAM bank 0, so writes
        ;; under the lower ROM reach RAM exactly as on the CPC. Layer 2 visible.
        nextreg NR_L2_SHADOW,NX_RAM_BANK16
        ld      bc,PORT_L2
        ld      a,%00001011       ; shadow bank, visible, write-paging on
        out     (c),a
        ;; 300Hz interrupt from line interrupts: ULA interrupt off
        ld      hl,nx_lines_50
        ld      bc,PORT_NR_SEL
        ld      a,NR_PERIPH1
        out     (c),a
        inc     b
        in      a,(c)
        bit     2,a               ; 1 = 60Hz
        jr      z,_nx_hw_init_1
        ld      hl,nx_lines_60
_nx_hw_init_1:
        ld      (nx_line_tab),hl
        ld      de,12
        add     hl,de
        ld      e,(hl)
        inc     hl
        ld      d,(hl)
        ;; at 50Hz the frame is 312 lines with 48K display timing, 311 with
        ;; 128K/+3 and 320 with Pentagon (NR $03 bits 6-4, zxula_timing.vhd)
        ld      a,e
        cp      264 and $ff
        jr      z,_nx_hw_init_2   ; 60Hz: 264 lines in every timing
        ld      a,NR_MACHINE
        dec     b
        out     (c),a
        inc     b
        in      a,(c)
        and     $70
        cp      $10
        jr      z,_nx_hw_init_2   ; 48K: 312
        dec     de                ; 128K, +3: 311
        cp      $40
        jr      nz,_nx_hw_init_2
        ld      de,320            ; Pentagon
_nx_hw_init_2:
        ld      (nx_frame_lines),de
        ld      hl,(nx_line_tab)
        xor     a
        ld      (nx_int_next),a
        ld      a,(hl)
        nextreg NR_INT_LINE,a
        inc     hl
        ld      a,(hl)
        nextreg NR_INT_CTRL,a
        call    nx_drv
        defw    DRV_INIT
        ret

;; Line interrupt table: 6 per frame, entry 0 is the 'VSYNC' interrupt.
;; Each entry: line LSB, NR $22 value (bit 2 ULA int off, bit 1 line int on,
;; bit 0 line MSB).
nx_lines_50:
        defb 200 and $ff, %110 | (200 >> 8)
        defb 252 and $ff, %110 | (252 >> 8)
        defb 304 and $ff, %110 | (304 >> 8)
        defb 44, %110
        defb 96, %110
        defb 148, %110
        defw 312                  ; lines per frame
nx_lines_60:
        defb 200 and $ff, %110 | (200 >> 8)
        defb 244 and $ff, %110 | (244 >> 8)
        defb 24, %110
        defb 68, %110
        defb 112, %110
        defb 156, %110
        defw 264

NX_VSYNC_LINE   EQU 200

;;-----------------------------------------------------------------------------
;; Called from the interrupt handler instead of reading PPI port B.
;; Exit: nx_ticks = 300Hz ticks that have
;; passed since the last call (1-6), carry = the VSYNC tick is one of them.
nx_int_tick:
        ;; A line interrupt that comes while interrupts are off is lost (it is
        ;; a 36-cycle pulse, not held like the CPC's). The firmware turns
        ;; interrupts off for a moment on every jumpblock call, so in a busy
        ;; BASIC loop that happens to a good share of the ticks. Two things
        ;; make that harmless:
        ;; - the copper, not this handler, moves the line interrupt on to the
        ;;   next line, so one lost interrupt cannot stop the chain;
        ;; - the ticks are counted from where the raster is in the table: the
        ;;   interrupt handler runs its per-tick work nx_ticks times.
        ;; Find the first table line still ahead of the raster: the one after
        ;; it is nx_int_next.
        push    bc
        push    de
        push    hl
        nextreg NR_INT_STATUS0,2  ; serviced: see nx_late_check
        ld      a,(nx_int_next)
        ld      (nx_int_prev),a   ; the entry that was due
        ;; A line interrupt fires at the end of the line before its line
        ;; (zxula_timing.vhd), so the raster usually still reads one less than
        ;; the line just taken. Count from the next line, or that same line is
        ;; programmed again and the chain drops to one interrupt per frame.
        ;; Entry 0 is line NX_VSYNC_LINE and the table goes round the frame
        ;; from there, so the next entry is the first one more lines after
        ;; entry 0 than the raster is (or entry 0 if none is). A few hundred
        ;; T-states: it matters at 3.5MHz (|SLOW), where a tick is 11,667.
        call    nx_raster
        inc     hl                ; HL = raster line now + 1
        ld      bc,NX_VSYNC_LINE
        or      a
        sbc     hl,bc
        call    nx_mod_frame
        ex      de,hl             ; DE = its lines after entry 0
        ld      hl,(nx_line_tab)
        inc     hl
        inc     hl                ; entry 1
        ld      a,1
_nx_int_tick_1:
        ld      (nx_int_next),a
        ld      a,(hl)
        inc     hl
        push    hl
        ld      h,(hl)
        ld      l,a
        ld      a,h
        and     1
        ld      h,a               ; HL = the entry's line
        or      a
        sbc     hl,bc
        call    nx_mod_frame      ; its lines after entry 0
        scf
        sbc     hl,de             ; carry: not after the raster
        pop     hl
        inc     hl
        jr      nc,_nx_int_tick_3
        ld      a,(nx_int_next)
        inc     a
        cp      6
        jr      c,_nx_int_tick_1
        xor     a
        ld      (nx_int_next),a
_nx_int_tick_3:
        ;; The copper moves the line interrupt on to the next table line
        ;; (drv_init builds its list), so nothing is programmed here.
        ;; ticks = entries from the one that was due up to the one before
        ;; the next: (next - due) mod 6, where 0 means a whole frame (6)
        ld      a,(nx_int_prev)
        ld      c,a
        ld      a,(nx_int_next)
        sub     c
        jr      nc,_nx_int_tick_6
        add     a,6
_nx_int_tick_6:
        jr      nz,_nx_int_tick_7
        ld      a,6
_nx_int_tick_7:
        ld      (nx_ticks),a
        ld      b,a
        ld      a,6               ; entry 0 (VSYNC) is (6 - due) mod 6 after due
        sub     c
        cp      6
        jr      c,_nx_int_tick_8
        xor     a
_nx_int_tick_8:
        cp      b                 ; carry: entry 0 is among the ticks
        sbc     a,a
        inc     a                 ; A = 0: a frame (VSYNC) tick
        call    nx_d_frame        ; every tick: screen resync; per frame: redraws
        cp      1                 ; carry = VSYNC
        jr      nc,_nx_int_tick_5
        ld      hl,nx_frame_count
        inc     (hl)              ; keeps carry
_nx_int_tick_5:
        pop     hl
        pop     de
        pop     bc
        ret

;; MC WAIT FLYBACK: return once per frame, in the 'VSYNC' window: after the
;; frame tick (line 200) has been handled and before the second tick after
;; it (line 304 at 50Hz, 24 at 60Hz), i.e. while the next table entry is 1
;; or 2. The window is far wider than the CPC's 8-line VSYNC because the
;; frame tick's own interrupt work takes 2-3 lines at 28MHz and about 27 at
;; 3.5MHz (|SLOW), and a BASIC FRAME loop must get round inside it. Only once
;; per frame: at 28MHz the same loop comes back many times inside the window,
;; so FRAME would no longer pace at 50Hz. Interrupts stay on throughout
;; (polling with them off lost the 300Hz ticks that came while a program
;; waited here, and TIME ran slow). Uses A (BC saved by the caller).
nx_wait_flyback:
        push    hl
_nx_wait_flyback_1:
        ld      a,(nx_int_next)
        dec     a
        cp      2
        jr      nc,_nx_wait_flyback_1 ; not between the frame tick and tick 2
        ld      a,(nx_frame_count)
        ld      hl,nx_flyback_frame
        cp      (hl)
        jr      z,_nx_wait_flyback_1  ; this frame's flyback has been seen
        ld      (hl),a
        pop     hl
        ret
