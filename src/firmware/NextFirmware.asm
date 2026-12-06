;;=============================================================================
;; NEXT HARDWARE LAYER (lower ROM part)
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
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a
        ld      (nx_tgt),hl
        ld      a,i               ; P/V = IFF2
        di
        ld      a,0
        jp      po,_nx_drv_1
        inc     a
_nx_drv_1:
        ld      (nx_iff),a
        or      a
        jr      z,_nx_drv_3
        push    bc                ; note the raster line: see nx_late_check
        push    hl
        call    nx_raster
        ld      (nx_drv_l0),hl
        pop     hl
        pop     bc
_nx_drv_3:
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

;; HL = current raster line (NR $1E/$1F). Uses A, BC.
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
        ret

;; A Next line interrupt is a short pulse, so one that arrives while a driver
;; call holds interrupts off is lost, and with it the rest of the 300Hz chain
;; for that frame (the next line is programmed by the handler). On the way out
;; of nx_drv: NZ if the programmed line was passed since nx_drv_l0.
;; Keeps BC, DE, HL.
nx_late_check:
        push    bc
        push    de
        push    hl
        call    nx_raster
        ld      de,(nx_drv_l0)
        or      a
        sbc     hl,de
        call    nx_mod_frame
        push    hl                ; lines elapsed during the call
        ld      a,(nx_int_next)
        add     a,a
        ld      c,a
        ld      b,0
        ld      hl,(nx_line_tab)
        add     hl,bc
        ld      c,(hl)
        inc     hl
        ld      a,(hl)
        and     1
        ld      h,a
        ld      l,c               ; HL = programmed interrupt line
        or      a
        sbc     hl,de
        call    nx_mod_frame      ; lines from call start to interrupt line
        pop     de
        ld      a,h
        or      l
        jr      z,_nx_late_no     ; on the entry line: it may have been taken
        ex      de,hl
        or      a
        sbc     hl,de
        jr      c,_nx_late_no
        ld      a,1
        or      a
        jr      _nx_late_out
_nx_late_no:
        xor     a
_nx_late_out:
        pop     hl
        pop     de
        pop     bc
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
nx_d_frame:
        call    nx_drv
        defw    DRV_FRAME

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
        defb 26, %110
        defb 70, %110
        defb 113, %110
        defb 157, %110
        defw 262

NX_VSYNC_LINE   EQU 200

;;-----------------------------------------------------------------------------
;; Called from the interrupt handler instead of reading PPI port B.
;; Programs the next line interrupt. Exit: carry = this was the VSYNC interrupt.
nx_int_tick:
        ;; Self-synchronising: rather than step a phase counter, find the
        ;; first table line still ahead of the raster and program that. A lost
        ;; interrupt then costs one tick instead of breaking the chain.
        push    bc
        push    de
        push    hl
        call    nx_raster
        ex      de,hl             ; DE = raster line now
        ld      hl,$ffff
        ld      (nx_best_d),hl
        ld      hl,(nx_line_tab)
        ld      c,0
_nx_int_tick_1:
        push    hl
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a
        ld      a,h
        and     1
        ld      h,a               ; HL = line of entry C
        or      a
        sbc     hl,de
        call    nx_mod_frame      ; lines until it comes round
        ld      a,h
        or      l
        jr      z,_nx_int_tick_2  ; this line, now: already passed
        push    de
        ld      de,(nx_best_d)
        push    hl
        or      a
        sbc     hl,de
        pop     hl
        pop     de
        jr      nc,_nx_int_tick_2
        ld      (nx_best_d),hl
        ld      a,c
        ld      (nx_int_next),a
_nx_int_tick_2:
        pop     hl
        inc     hl
        inc     hl
        inc     c
        ld      a,c
        cp      6
        jr      c,_nx_int_tick_1
        ld      a,(nx_int_next)
        add     a,a
        ld      hl,(nx_line_tab)
        add     a,l
        ld      l,a
        adc     a,h
        sub     l
        ld      h,a
        ld      a,(hl)
        nextreg NR_INT_LINE,a
        inc     hl
        ld      a,(hl)
        nextreg NR_INT_CTRL,a
        ld      a,(nx_int_next)   ; the interrupt just taken was the one before
        cp      1
        jr      nz,_nx_int_tick_3
        call    nx_d_frame        ; once per frame: deferred screen work
        scf
        jr      _nx_int_tick_4
_nx_int_tick_3:
        or      a
_nx_int_tick_4:
        pop     hl
        pop     de
        pop     bc
        ret

;; Carry set while the raster is in our 8-line 'VSYNC' window.
nx_vsync_test:
        push    bc
        push    de
        ld      a,i               ; P/V = IFF2; IN r,(C) changes P/V, so keep it
        push    af
        di
        ld      bc,PORT_NR_SEL
        ld      a,NR_RASTER_MSB
        out     (c),a
        inc     b
        in      d,(c)
        dec     b
        ld      a,NR_RASTER_LSB
        out     (c),a
        inc     b
        in      e,(c)
        pop     af
        jp      po,_nx_vsync_test_1
        ei
_nx_vsync_test_1:
        ld      a,d
        and     1
        jr      nz,_nx_vsync_test_no
        ld      a,e
        sub     NX_VSYNC_LINE
        cp      8                 ; carry if 0..7
        pop     de
        pop     bc
        ret
_nx_vsync_test_no:
        or      a
        pop     de
        pop     bc
        ret
