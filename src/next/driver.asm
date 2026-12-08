;;=============================================================================
;; NEXT DRIVER PAGE
;;
;; Created with Claude Opus 5.5
;; Guided by Brett Hallen, Dec 2026
;;
;; Assembled for $2000-$3FFF and stored in page NX_PG_DRV. The firmware maps it
;; into slot 1 (in place of the upper half of the lower ROM) through nx_drv,
;; which also disables interrupts for the duration of the call.
;;
;; While a driver routine runs it may borrow slot 6 ($C000, CPC RAM source)
;; and slot 7 ($E000, Layer 2 window); nx_ga_apply_hi puts back whatever the CPC
;; ROM state says belongs there.
;;
;; Screen model: CPC screen memory stays in CPC RAM and the firmware keeps
;; drawing into it exactly as on a CPC. Every byte the firmware writes is also
;; converted into Layer 2 (640x256, 4 bits per pixel). A CPC screen byte
;; becomes 4 Layer 2 bytes in one column (mode 2 1:1, mode 1 pixels doubled,
;; mode 0 pixels quadrupled). The CPC's 200 lines sit at Layer 2 rows 28-227.
;; A one-row CRTC hardware roll becomes a Layer 2 Y-scroll of 8 lines.
;;=============================================================================

        MACRO CPCCOL r,g,b
        defb (((r)*7+1)/2 << 5) | (((g)*7+1)/2 << 2) | (((b)*7+1)/2 >> 1)
        defb (((b)*7+1)/2) & 1
        ENDM

L2_TOP          EQU 28            ; first Layer 2 row of the CPC picture
L2_WIN          EQU $e000         ; slot 7 window
SRC_WIN         EQU $c000         ; slot 6 window

        ORG $2000
        jp      drv_init          ; $2000
        jp      drv_mirror_byte   ; $2003
        jp      drv_mirror_run    ; $2006
        jp      drv_set_offset    ; $2009
        jp      drv_mode_check    ; $200c
        jp      drv_set_colour    ; $200f
        jp      drv_kbd_scan      ; $2012
        jp      drv_sound_reg     ; $2015
        jp      drv_mode_clear    ; $2018
        jp      drv_frame         ; $201b
        jp      drv_set_inks      ; $201e
        jp      drv_next          ; $2021

;; ---- variables (this page is RAM, so they persist) ----
drv_base:       defb $c0          ; displayed 16K block (high byte)
drv_offset:     defw 0            ; CRTC offset in bytes (0-&7FE)
drv_scroll:     defb 0            ; Layer 2 Y offset
drv_mode:       defb 1            ; mode the Layer 2 picture is drawn in
drv_tabs_hi:    defb HIGH drv_mode_tables + 4
drv_pending:    defb 0            ; full redraw wanted at next frame
drv_sp_save:    defw 0
drv_run_left:   defb 0            ; drv_mirror_run: bytes still to do
drv_run_src:    defw 0            ;   CPC address of the next one
drv_matrix:     defs 10           ; CPC keyboard matrix being built (0 = pressed)
drv_zx:         defs 8            ; ZX keyboard rows, 1 = pressed
drv_kflags:     defb 0
drv_kcount:     defb 0
drv_klayer:     defb 0
drv_kfn:        defb 0            ; INV VIDEO held: function keypad layer
drv_ext:        defw 0            ; NR $B1 (low), NR $B0 (high): extended keys, 1 = pressed
drv_nr06_save:  defb 0            ; NR $06 as found at start-up
drv_ay_shadow:  defs 16
drv_sync_pos:   defw 0            ; resync: next offset in the screen's 16K (0-&3FFF)
drv_sync_hot:   defb 0            ; resync: ticks left at the fast rate
drv_sync_hi:    defb 0            ;   CPC address high bits of the chunk being checked
drv_sync_shpg:  defb 0            ;   its shadow page
drv_sync_ndiff: defb 0            ;   differences found in this chunk
drv_sync_maxd:  defb SYNC_MAXDIFF ;   redraws allowed in this chunk (by CPU speed)
;; |PALETTE (the NEXT ROM): colours 0-15 pens, 16 border, 17-31 sprite pens
;; 1-15 (the Plus ASIC's order), as Next 9-bit pairs (RRRGGGBB, B lsb); a
;; set bit in drv_pl_mask: the colour is |PALETTE's, not the firmware's
;; (sprite pens always). drv_pl_a for the first ink flash phase, _b the
;; second.
drv_pl_mask:    defs 4
drv_pl_phase:   defb 0            ; 0 first inks shown, 1 second
drv_pl_flash:   defb 0            ; not 0: a |PALETTE colour has flashed
drv_pl_pens:    defb 0            ; not 0: |PALETTE has a pen or the border
drv_pl_a:       defs 64
drv_pl_b:       defs 64

;;=============================================================================
;; Initialise Layer 2, palette control, keyboard and AY
drv_init:
        nextreg NR_L2_BANK,NX_L2_BANK16
        nextreg NR_L2_CTRL,%00100000      ; 640x256x4, palette offset 0
        nextreg NR_L2_XOFS,0
        nextreg NR_L2_XOFS_MSB,0
        nextreg NR_L2_YOFS,0
        nextreg NR_CLIP_CTRL,%00000001    ; reset Layer 2 clip index
        nextreg NR_L2_CLIP,0              ; x1
        nextreg NR_L2_CLIP,159            ; x2 (units of 2 pixels: whole width)
        nextreg NR_L2_CLIP,L2_TOP         ; y1
        nextreg NR_L2_CLIP,L2_TOP+199     ; y2
        nextreg NR_TRANSP,$25             ; transparent colour no CPC ink uses
        nextreg NR_FALLBACK,0             ; border shows through as fallback
        nextreg NR_TILEMAP_CTRL,0
        nextreg $15,0                     ; sprites off
        ld      bc,PORT_NR_SEL
        ld      a,NR_ULA_CTRL
        out     (c),a
        inc     b
        in      a,(c)
        and     %01111111                 ; ULA on: its border shows outside the Layer 2 clip
        or      %00010000                 ; extended keys not in 8x5 matrix
        out     (c),a
        ;; The NMI and DRIVE buttons must not fire a Multiface/divMMC NMI: that
        ;; pages NextZXOS's NMI code in over the running firmware. Clear NR $06
        ;; bits 4-3. The original value is kept in drv_nr06_save; nothing exits
        ;; back to NextZXOS today (only a reset, and a hard reset clears these
        ;; bits anyway).
        dec     b
        ld      a,NR_PERIPH2
        out     (c),a
        inc     b
        in      a,(c)
        ld      (drv_nr06_save),a
        and     %11100100
        or      %00000001                 ; sound chips in AY mode (a CPC has an AY-3-8912)
        out     (c),a
        ;; CPC stereo is ABC (A left, B both, C right): NR $08 bit 5 = 0.
        ;; Bit 7 reads as 'port $7FFD unlocked' but writing 1 unlocks it: 0.
        dec     b
        ld      a,NR_PERIPH3
        out     (c),a
        inc     b
        in      a,(c)
        and     %01011111
        out     (c),a
        xor     a
        out     ($fe),a                   ; ULA border = paper 0 = ULA palette entry 16
        ld      bc,$fffd                  ; AY 1, both channels
        ld      a,$ff
        out     (c),a
        xor     a
        ld      (drv_scroll),a
        ld      (drv_pending),a
        ld      hl,0
        ld      (drv_offset),hl
        ld      a,$c0
        ld      (drv_base),a
        call    drv_copper_init
        call    drv_pl_reset
        ld      a,1
        call    drv_set_tables
        call    drv_shadow_clear
        jp      drv_l2_clear

;; The 300Hz chain: a copper list that, at each of the six interrupt lines in
;; nx_line_tab, sets the line interrupt to the next one. Started in 'restart
;; every frame' mode, it keeps the chain going even when an interrupt is lost
;; to a DI. The list is in line order from the smallest line.
drv_copper_init:
        nextreg $62,0             ; stop, write address 0
        nextreg $61,0
        ;; C = index of the smallest line
        ld      hl,(nx_line_tab)
        ld      de,$ffff
        ld      b,0
_drv_cop_1:
        push    hl
        call    drv_tab_line      ; HL = line of entry B
        push    hl
        or      a
        sbc     hl,de
        pop     hl
        jr      nc,_drv_cop_2
        ex      de,hl
        ld      c,b
_drv_cop_2:
        pop     hl
        inc     b
        ld      a,b
        cp      6
        jr      c,_drv_cop_1
        ld      b,6
_drv_cop_3:
        push    bc
        ld      b,c
        ld      hl,(nx_line_tab)
        call    drv_tab_line      ; WAIT for this line
        ld      a,h
        or      $80
        nextreg $63,a
        ld      a,l
        nextreg $63,a
        ld      a,c               ; then the next entry's line
        inc     a
        cp      6
        jr      c,_drv_cop_4
        xor     a
_drv_cop_4:
        add     a,a
        ld      hl,(nx_line_tab)
        add     a,l
        ld      l,a
        adc     a,h
        sub     l
        ld      h,a
        ld      e,(hl)            ; low byte
        inc     hl
        ld      d,(hl)            ; NR $22 value (with the high bit)
        nextreg $63,NR_INT_CTRL
        ld      a,d
        nextreg $63,a
        nextreg $63,NR_INT_LINE
        ld      a,e
        nextreg $63,a
        pop     bc
        inc     c
        ld      a,c
        cp      6
        jr      c,_drv_cop_5
        ld      c,0
_drv_cop_5:
        djnz    _drv_cop_3
        nextreg $63,$ff           ; HALT
        nextreg $63,$ff
        nextreg $62,%11000000     ; run, from the top at every frame
        ret

;; HL = line table, B = entry: HL = its line (0-511). Uses A.
drv_tab_line:
        ld      a,b
        add     a,a
        add     a,l
        ld      l,a
        adc     a,h
        sub     l
        ld      h,a
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a
        ld      a,h
        and     1
        ld      h,a
        ret

;; A = mode: select conversion tables
drv_set_tables:
        and     3
        ld      (drv_mode),a
        add     a,a
        add     a,a
        add     a,HIGH drv_mode_tables
        ld      (drv_tabs_hi),a
        ret

;; Clear all of Layer 2 to pen 0 (8K at a time through slot 7)
drv_l2_clear:
        ld      a,NX_PG_L2
        ld      c,NX_PG_L2+10
;; Clear pages A to C-1 (through slot 7)
drv_pages_clear:
        ld      (drv_sp_save),sp
_drv_l2_clear_1:
        nextreg $57,a
        ld      sp,0
        ld      hl,0
        ld      b,0
_drv_l2_clear_2:
        DUP 16
        push    hl
        EDUP
        djnz    _drv_l2_clear_2
        inc     a
        cp      c
        jr      nz,_drv_l2_clear_1
        ld      sp,(drv_sp_save)
        jp      nx_ga_apply_hi

;; The screen was cleared to 0 (Layer 2 and CPC memory): so is the shadow
drv_shadow_clear:
        ld      a,NX_PG_SHADOW
        ld      c,NX_PG_SHADOW+2
        jr      drv_pages_clear

;;=============================================================================
;; Screen address -> Layer 2
;; In:  HL = CPC screen address
;; Out: carry set if the byte is not on the visible screen,
;;      else A = Layer 2 page and HL = address in the slot 7 window
;; Uses BC, DE
drv_addr_to_l2:
        ld      a,h
        rrca
        rrca
        rrca
        and     7
        ld      e,a               ; E = line within character row
        ld      a,h
        and     7
        ld      h,a               ; HL = position in the 2K line block
        ld      bc,(drv_offset)
        or      a
        sbc     hl,bc
        ld      a,h
        and     7
        ld      h,a               ; HL = q = (p - offset) & &7FF
        cp      7
        jr      c,_drv_a2l_vis
        ld      a,l
        cp      $d0               ; q >= 2000 is off screen
        ccf
        ret     c
_drv_a2l_vis:
        ld      a,l
        and     15
        ld      c,a               ; C = q & 15
        ld      a,l
        srl     h
        rra
        srl     h
        rra
        srl     h
        rra
        srl     h
        rra                       ; A = q >> 4 (0-124)
        ld      l,a
        ld      h,HIGH drv_div5
        ld      d,(hl)            ; D = row = (q>>4)/5
        set     7,l
        ld      a,(hl)            ; ((q>>4) mod 5) * 16
        add     a,c
        ld      c,a               ; C = column 0-79
        ld      a,d
        add     a,a
        add     a,a
        add     a,a
        add     a,e               ; display line 0-199
        add     a,L2_TOP
        ld      b,a
        ld      a,(drv_scroll)
        add     a,b
        ld      l,a               ; L = Layer 2 row
        ld      a,c
        and     7
        add     a,a
        add     a,a
        add     a,HIGH L2_WIN
        ld      h,a               ; H = window column base
        ld      a,c
        rrca
        rrca
        rrca
        and     31
        add     a,NX_PG_L2        ; never carries
        ret

;; A = CPC screen byte, HL = window address: write the 4 Layer 2 bytes
drv_put_byte:
        ld      e,a
        ld      a,(drv_tabs_hi)
        ld      d,a
        ld      a,(de)
        ld      (hl),a
        inc     h
        inc     d
        ld      a,(de)
        ld      (hl),a
        inc     h
        inc     d
        ld      a,(de)
        ld      (hl),a
        inc     h
        inc     d
        ld      a,(de)
        ld      (hl),a
        ret

;; HL = CPC address: map its 8K RAM page into slot 6
drv_map_src:
        push    af
        push    de
        push    hl
        ld      a,h
        rlca
        rlca
        and     3
        ld      e,a
        ld      d,0
        ld      a,h
        ld      hl,nx_blk_pg
        add     hl,de
        and     $20
        ld      a,(hl)
        jr      z,_drv_map_src_1
        inc     a
_drv_map_src_1:
        nextreg $56,a
        pop     hl
        pop     de
        pop     af
        ret

;; Read the CPC screen byte at HL (source page already in slot 6)
drv_read_src:
        ld      a,h
        and     $1f
        or      HIGH SRC_WIN
        ld      d,a
        ld      e,l
        ld      a,(de)
        ret

;; Mirror the byte at HL (value A) if it is on screen. Uses BC, DE, HL.
drv_mirror_one:
        push    af
        call    drv_addr_to_l2
        jr      c,_drv_mirror_one_1
        nextreg $57,a
        pop     af
        jp      drv_put_byte
_drv_mirror_one_1:
        pop     af
        ret

;;-----------------------------------------------------------------------------
;; Shadow: pages NX_PG_SHADOW, +1 hold, for every byte of the displayed 16K,
;; the value Layer 2 was last drawn from. drv_sync compares it with CPC screen
;; memory a little at a time and redraws what differs, which catches writes
;; that do not go through the firmware (POKE, machine code).

;; HL = CPC screen address (displayed block), A = value: store it in the
;; shadow. Borrows slot 7. Changes H.
drv_shadow_put:
        push    af
        ld      a,h
        rlca
        rlca
        rlca
        and     1
        add     a,NX_PG_SHADOW
        nextreg $57,a
        ld      a,h
        or      HIGH L2_WIN       ; &E000 + (address & &1FFF)
        ld      h,a
        pop     af
        ld      (hl),a
        ret

;; HL = CPC screen address, B = bytes (1-80, not crossing 2K): copy them from
;; the source page in slot 6 to the shadow (slot 7). Uses AF, BC, DE, HL.
drv_shadow_copy:
        ld      a,h
        rlca
        rlca
        rlca
        and     1
        add     a,NX_PG_SHADOW
        nextreg $57,a
        ld      a,h
        or      HIGH L2_WIN
        ld      d,a
        ld      e,l
        ld      a,h
        and     $1f
        or      HIGH SRC_WIN
        ld      h,a
        ld      c,b
        ld      b,0
        ldir
        ret

;;=============================================================================
;; DRV MIRROR BYTE: HL = screen address just written, A = value. Keeps all.
drv_mirror_byte:
        push    af
        push    bc
        push    de
        push    hl
        ld      c,a
        ld      a,h
        and     $c0
        ld      b,a
        ld      a,(drv_base)
        cp      b
        jr      nz,_drv_mirror_byte_1
        ld      a,c
        push    hl
        call    drv_shadow_put
        pop     hl
        call    drv_mirror_one
        call    nx_ga_apply_hi
_drv_mirror_byte_1:
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

;; DRV MIRROR RUN: HL = screen address, B = bytes (SCR NEXT BYTE order). Keeps all.
;; The run is cut into segments that stay on one display row and do not cross
;; the 2K wrap; each segment converts its first address once and then steps
;; through Layer 2 (4 bytes down a column, 8 columns per 8K page).
drv_mirror_run:
        push    af
        push    bc
        push    de
        push    hl
        push    ix
        ld      a,b
        or      a
        jp      z,_drv_mirror_run_out
        ld      a,h
        and     $c0
        ld      c,a
        ld      a,(drv_base)
        cp      c
        jp      nz,_drv_mirror_run_out
        call    drv_map_src       ; a run never leaves its 2K line block
        ld      a,b
        ld      (drv_run_left),a
_drv_mirror_run_seg:
        ld      (drv_run_src),hl
        ld      a,h               ; IX = source in the slot 6 window
        and     $1f
        or      HIGH SRC_WIN
        ld      ixh,a
        ld      a,l
        ld      ixl,a
        call    drv_addr_to_l2    ; A = page, HL = window, C = column; uses B, DE
        jr      c,_drv_mirror_run_hidden
        nextreg $57,a
        ld      e,a               ; E = page
        ;; segment length = min(left, 80 - column, bytes to the 2K wrap)
        ld      a,80
        sub     c
        ld      d,a
        ld      a,(drv_run_left)
        cp      d
        jr      c,_drv_mirror_run_2
        ld      a,d
_drv_mirror_run_2:
        ld      d,a               ; D = min(left, to row end)
        ld      a,(drv_run_src)
        ld      b,a
        ld      a,(drv_run_src+1)
        and     7
        cp      7
        jr      nz,_drv_mirror_run_3
        xor     a
        sub     b                 ; to wrap
        jr      z,_drv_mirror_run_3
        cp      d
        jr      nc,_drv_mirror_run_3
        ld      d,a
_drv_mirror_run_3:
        ld      b,d               ; B = segment length (1-80)
        ld      a,(drv_run_left)
        sub     b
        ld      (drv_run_left),a
        push    bc                ; segment length for the source advance
_drv_mirror_run_4:
        push    de
        ld      a,(drv_tabs_hi)
        ld      d,a
        ld      a,(ix+0)
        inc     ix
        ld      e,a
        ld      a,(de)
        ld      (hl),a
        inc     h
        inc     d
        ld      a,(de)
        ld      (hl),a
        inc     h
        inc     d
        ld      a,(de)
        ld      (hl),a
        inc     h
        inc     d
        ld      a,(de)
        ld      (hl),a
        inc     h
        pop     de
        inc     c
        ld      a,c
        and     7
        jr      nz,_drv_mirror_run_5
        inc     e                 ; next 8 columns: next Layer 2 page
        ld      a,e
        nextreg $57,a
        ld      a,h
        sub     32
        ld      h,a
_drv_mirror_run_5:
        djnz    _drv_mirror_run_4
        pop     bc                ; B = segment length
        push    bc
        ld      hl,(drv_run_src)
        call    drv_shadow_copy
        pop     bc
        ld      a,b
        jr      _drv_mirror_run_next
_drv_mirror_run_hidden:
        ld      a,(drv_run_left)  ; off-screen byte: skip it
        dec     a
        ld      (drv_run_left),a
        ld      a,1
_drv_mirror_run_next:
        ;; drv_run_src += A, wrapping within its 2K block
        ld      hl,(drv_run_src)
        add     a,l
        ld      l,a
        jr      nc,_drv_mirror_run_6
        ld      a,h
        inc     a
        xor     h
        and     7
        xor     h
        ld      h,a
_drv_mirror_run_6:
        ld      a,(drv_run_left)
        or      a
        jp      nz,_drv_mirror_run_seg
        call    nx_ga_apply_hi
_drv_mirror_run_out:
        pop     ix
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

;; Redraw the whole Layer 2 picture from CPC screen memory
drv_render_all:
        push    af
        xor     a
_drv_render_all_1:
        call    drv_render_row
        inc     a
        cp      25
        jr      c,_drv_render_all_1
        pop     af
        ret

;; A = display character row (0-24): redraw it from CPC screen memory
drv_render_row:
        push    af
        push    bc
        push    hl
        push    de
        ld      l,a
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl             ; row*16
        ld      d,h
        ld      e,l
        add     hl,hl
        add     hl,hl             ; row*64
        add     hl,de             ; row*80
        ld      de,(drv_offset)
        add     hl,de
        ld      a,h
        and     7
        ld      h,a
        ld      a,(drv_base)
        or      h
        ld      h,a
        ld      b,80
        ld      c,8
_drv_render_row_1:
        call    drv_mirror_run
        ld      a,h
        add     a,8
        ld      h,a
        dec     c
        jr      nz,_drv_render_row_1
        pop     de
        pop     hl
        pop     bc
        pop     af
        ret

;;=============================================================================
;; DRV SET OFFSET (MC SCREEN OFFSET): HL = offset, A = base. Keeps all.
drv_set_offset:
        push    af
        push    bc
        push    de
        push    hl
        and     $c0
        ld      b,a
        ld      a,h
        and     7
        ld      h,a
        res     0,l
        ld      a,(drv_base)
        cp      b
        jr      nz,_drv_set_offset_full
        ld      de,(drv_offset)
        push    hl
        or      a
        sbc     hl,de
        ld      a,h
        and     7
        ld      h,a               ; HL = delta
        or      l
        jr      z,_drv_set_offset_same
        ld      a,h
        or      a
        jr      nz,_drv_set_offset_1
        ld      a,l
        cp      80
        jr      z,_drv_set_offset_up
_drv_set_offset_1:
        ld      a,h
        cp      7
        jr      nz,_drv_set_offset_fullpop
        ld      a,l
        cp      $b0               ; &7B0 = -80
        jr      nz,_drv_set_offset_fullpop
        pop     hl                ; roll down one character row
        ld      (drv_offset),hl
        ld      a,(drv_scroll)
        sub     8
        ld      (drv_scroll),a
        nextreg NR_L2_YOFS,a
        xor     a
        call    drv_render_row
        jr      _drv_set_offset_out
_drv_set_offset_up:
        pop     hl                ; roll up one character row
        ld      (drv_offset),hl
        ld      a,(drv_scroll)
        add     a,8
        ld      (drv_scroll),a
        nextreg NR_L2_YOFS,a
        ld      a,24
        call    drv_render_row
        jr      _drv_set_offset_out
_drv_set_offset_same:
        pop     hl
        jr      _drv_set_offset_out
_drv_set_offset_fullpop:
        pop     hl
_drv_set_offset_full:
        ld      a,b
        ld      (drv_base),a
        ld      (drv_offset),hl
        xor     a
        ld      (drv_scroll),a
        nextreg NR_L2_YOFS,a
        call    drv_render_all
_drv_set_offset_out:
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

;; DRV MODE CLEAR: screen memory was just cleared; A = base. Keeps all.
drv_mode_clear:
        push    af
        push    bc
        push    de
        push    hl
        and     $c0
        ld      (drv_base),a
        ld      hl,0
        ld      (drv_offset),hl
        xor     a
        ld      (drv_scroll),a
        ld      (drv_pending),a
        nextreg NR_L2_YOFS,a
        ld      a,(nx_ga_state)
        call    drv_set_tables
        call    drv_l2_clear
        call    drv_shadow_clear
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

;; DRV MODE CHECK: after a Gate Array mode change. Keeps all.
drv_mode_check:
        push    af
        ld      a,(nx_ga_state)
        and     3
        push    hl
        ld      hl,drv_mode
        cp      (hl)
        pop     hl
        jr      z,_drv_mode_check_1
        call    drv_set_tables
        ld      a,1
        ld      (drv_pending),a   ; redraw at the next frame unless cleared first
_drv_mode_check_1:
        pop     af
        ret

;; DRV FRAME: every 300Hz tick, from the interrupt; A = 0 on the frame
;; (VSYNC) tick. Keeps all.
drv_frame:
        push    af
        push    bc
        push    de
        push    hl
        or      a
        jr      nz,_drv_frame_1
        ld      a,(drv_pending)
        or      a
        jr      z,_drv_frame_1
        xor     a
        ld      (drv_pending),a
        call    drv_render_all
_drv_frame_1:
        pop     hl                ; A = 0 on the frame tick again
        pop     de
        pop     bc
        pop     af
        push    af
        push    bc
        push    de
        push    hl
        call    drv_sync
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

;;-----------------------------------------------------------------------------
;; Screen resync: compare the next chunk of CPC screen memory with the shadow
;; and redraw the bytes that differ. A chunk is SYNC_SLOW bytes per tick
;; (the whole 16K in about 0.4s, ~4% of the CPU) or SYNC_FAST for a while
;; after a difference was found (about 0.1s, ~17%). At most SYNC_MAXDIFF
;; redraws per tick. Those are the 28MHz figures. Below 28MHz (|SLOW) the
;; check runs only on the frame tick, with six ticks' worth, to save five
;; set-ups a frame; and the amounts are halved for each halving of the
;; speed, so the check keeps the same share of the CPU. At 3.5MHz: 96 or 384
;; bytes and 18 redraws a frame, the whole screen in about 3.4s.
;; A = 0 on the frame tick. Uses AF, BC, DE, HL.
SYNC_SLOW       EQU 128
SYNC_FAST       EQU 512
SYNC_HOT        EQU 150           ; ticks at the fast rate after a difference
SYNC_MAXDIFF    EQU 24
drv_sync:
        ld      e,a               ; E = 0: the frame tick
        ld      bc,PORT_NR_SEL    ; the interrupt handler reads NEXTREGs anyway
        ld      a,NR_TURBO        ; (nx_int_tick): code that selects one with
        out     (c),a             ; interrupts on allows for it
        inc     b
        in      a,(c)             ; bits 5-4: the speed now, 3 = 28MHz
        cpl
        and     $30
        rrca
        rrca
        rrca
        rrca                      ; A = 3 - speed: halvings
        ld      d,a
        ld      c,1               ; ticks this chunk stands for
        or      a
        jr      z,_drv_sync_0
        inc     e
        dec     e
        ret     nz                ; below 28MHz: the frame tick only
        ld      c,6
_drv_sync_0:
        ld      b,SYNC_SLOW/8
        ld      a,(drv_sync_hot)
        sub     c
        jr      c,_drv_sync_1     ; (not hot, or ending now)
        ld      (drv_sync_hot),a
        ld      b,SYNC_FAST/8
_drv_sync_1:
        ld      a,c
        cp      1
        ld      a,SYNC_MAXDIFF
        jr      z,_drv_sync_1b
        ld      a,SYNC_MAXDIFF*6
_drv_sync_1a:
        srl     b
        srl     a
        dec     d
        jr      nz,_drv_sync_1a
        ld      d,a
        ld      a,b               ; x6: six ticks' worth
        add     a,a
        add     a,b
        add     a,a
        ld      b,a
        ld      a,d
_drv_sync_1b:
        ld      (drv_sync_maxd),a
        xor     a
        ld      (drv_sync_ndiff),a
        ld      hl,(drv_sync_pos)
        ld      a,h
        and     $20               ; which 8K half
        ld      c,a
        ld      a,(drv_base)
        or      c
        ld      (drv_sync_hi),a
        ld      a,c
        rlca
        rlca
        rlca
        and     1
        ld      c,a
        add     a,NX_PG_SHADOW
        ld      (drv_sync_shpg),a
        nextreg $57,a
        ld      a,(drv_base)      ; the CRTC shows bank 1 or 3 whatever the
        rlca                      ; RAM configuration
        rlca
        and     3
        add     a,a
        add     a,c
        add     a,NX_PG_RAM
        nextreg $56,a
        ld      a,h
        and     $1f
        or      HIGH SRC_WIN
        ld      h,a               ; HL = CPC byte (slot 6)
        or      HIGH L2_WIN
        ld      d,a
        ld      e,l               ; DE = shadow byte (slot 7)
_drv_sync_2:
        DUP 7
        ld      a,(de)
        cp      (hl)
        call    nz,drv_sync_diff
        inc     l
        inc     e
        EDUP
        ld      a,(de)
        cp      (hl)
        call    nz,drv_sync_diff
        inc     hl
        inc     de
        ld      a,l
        or      a
        jr      nz,_drv_sync_3
        ld      a,h
        cp      HIGH L2_WIN       ; end of the 8K half: stop there
        jr      z,_drv_sync_4
_drv_sync_3:
        djnz    _drv_sync_2
_drv_sync_4:
        ;; next position: this 8K half + bytes done, wrapping at 16K
        ld      a,(drv_sync_hi)
        and     $20
        ld      c,a
        ld      a,h
        sub     HIGH SRC_WIN
        add     a,c
        and     $3f
        ld      h,a
        ld      (drv_sync_pos),hl
        ld      a,(drv_sync_ndiff)
        or      a
        jp      z,nx_ga_apply_hi
        ld      a,SYNC_HOT
        ld      (drv_sync_hot),a
        jp      nx_ga_apply_hi

;; A byte differs: HL = CPC byte in slot 6, DE = its shadow in slot 7.
;; Keeps BC, DE, HL (B = 1 when the per-tick limit is reached).
drv_sync_diff:
        push    bc
        push    de
        push    hl
        ld      a,(hl)
        ld      (de),a
        ld      c,a
        ld      a,h
        and     $1f
        ld      h,a
        ld      a,(drv_sync_hi)
        or      h
        ld      h,a               ; HL = CPC address
        ld      a,c
        call    drv_mirror_one
        ld      a,(drv_sync_shpg)
        nextreg $57,a
        ld      a,(drv_sync_ndiff)
        inc     a
        ld      (drv_sync_ndiff),a
        ld      hl,drv_sync_maxd
        cp      (hl)              ; (POPs keep the flags)
        pop     hl
        pop     de
        pop     bc
        ret     c
        ld      b,1               ; stop after this group of 8
        ret

;;=============================================================================
;; DRV SET COLOUR: C = pen (0-15, 16 = border), A = hardware colour. Keeps all.
drv_set_colour:
        push    af
        ld      a,(drv_pl_pens)
        or      a
        jr      z,_drv_set_colour_0
        ld      a,c
        call    drv_pl_test
        jr      z,_drv_set_colour_0
        pop     af                ; |PALETTE has this pen: leave it
        ret
_drv_set_colour_0:
        pop     af
        push    af
        push    de
        push    hl
        and     $1f
        add     a,a
        ld      e,a
        ld      d,0
        ld      hl,drv_hw_colours
        add     hl,de
        ld      a,c
        cp      16
        jr      nc,_drv_set_colour_border
        nextreg NR_PAL_CTRL,%10010000     ; Layer 2 first palette, no auto-increment
        nextreg NR_PAL_IDX,a
        ld      a,(hl)
        nextreg NR_PAL_VAL9,a
        inc     hl
        ld      a,(hl)
        nextreg NR_PAL_VAL9,a
        jr      _drv_set_colour_1
_drv_set_colour_border:
        ;; The border is the ULA border (ULA palette entry 16, 9-bit) so that it
        ;; matches the Layer 2 pens exactly; the 8-bit fallback colour is kept
        ;; in step as well.
        ld      a,(hl)
        nextreg NR_FALLBACK,a
        nextreg NR_PAL_CTRL,%10000000     ; ULA first palette, no auto-increment
        nextreg NR_PAL_IDX,16
        nextreg NR_PAL_VAL9,a
        inc     hl
        ld      a,(hl)
        nextreg NR_PAL_VAL9,a
_drv_set_colour_1:
        pop     hl
        pop     de
        pop     af
        ret

;; DRV SET INKS (MC SET INKS): DE = 17 hardware colours, the border's then
;; pens 0-15'; HL = the step between pens (1, or 0 for all the same). Keeps
;; all.
drv_set_inks:
        push    af
        push    bc
        push    de
        push    hl
        ;; which flash phase: DE = the second inks (&B7E5) or the first
        push    hl
        ld      hl,$b7e5          ; Border_and_Pens_Second_Inks_
        or      a
        sbc     hl,de
        ld      a,0
        jr      nz,_drv_set_inks_0
        inc     a
_drv_set_inks_0:
        ld      (drv_pl_phase),a
        pop     hl
        ex      de,hl
        ld      c,16              ; the border
        ld      a,(hl)
        call    drv_set_colour
        inc     hl
        ld      c,0
_drv_set_inks_1:
        ld      a,(hl)
        call    drv_set_colour
        add     hl,de
        inc     c
        ld      a,c
        cp      16
        jr      nz,_drv_set_inks_1
        call    drv_pl_show       ; |PALETTE's colours in this phase
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

;;=============================================================================
;; DRV NEXT: the NEXT ROM's functions (DRV_NX_xxx in A). Keeps all.
drv_next:
        push    af
        push    bc
        push    de
        push    hl
        or      a
        jr      nz,_drv_next_1
        ;; DRV_NX_PALETTE: C = colour 0-31, DE = &GRB, HL = &GRB (flash)
        push    hl
        or      a
        sbc     hl,de
        jr      z,_drv_next_0
        ld      a,1
        ld      (drv_pl_flash),a
_drv_next_0:
        call    drv_grb9
        ld      b,c
        ld      hl,drv_pl_a
        call    drv_pl_put
        pop     de
        call    drv_grb9
        ld      hl,drv_pl_b
        call    drv_pl_put
        call    drv_pl_bit
        or      (hl)
        ld      (hl),a
        call    drv_pl_show1
        jr      _drv_next_out
_drv_next_1:
        ;; DRV_NX_RELEASE: C = 0 border, 1-16 pens 0-15 (the firmware's numbers)
        ld      a,c
        dec     a
        and     $1f
        cp      16
        jr      c,_drv_next_2
        ld      a,16
_drv_next_2:
        ld      b,a
        call    drv_pl_bit
        cpl
        and     (hl)
        ld      (hl),a
_drv_next_out:
        ld      hl,drv_pl_mask+2  ; drv_pl_pens = any of colours 0-16 had
        ld      a,(hl)
        and     1
        dec     hl
        or      (hl)
        dec     hl
        or      (hl)
        ld      (drv_pl_pens),a
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

;; DE = &0GRB (4 bits a channel) -> D = RRRGGGBB, E = B lsb: the top 3 bits
;; of each. Uses A.
drv_grb9:
        ld      a,e
        and     $e0               ; R
        push    af
        ld      a,d
        and     $0e               ; G >> 1, << 2
        add     a,a
        ld      d,a
        pop     af
        or      d
        ld      d,a
        ld      a,e
        and     $0c               ; B >> 2
        rrca
        rrca
        or      d
        ld      d,a
        ld      a,e
        rrca
        and     1                 ; B bit 1
        ld      e,a
        ret

;; colour B (0-31) of table HL = D, E
drv_pl_put:
        ld      a,b
        add     a,a
        add     a,l
        ld      l,a
        adc     a,h
        sub     l
        ld      h,a
        ld      (hl),d
        inc     hl
        ld      (hl),e
        ret

;; colour B: HL = its byte in drv_pl_mask, A = its bit
drv_pl_bit:
        ld      a,b
        rrca
        rrca
        rrca
        and     3
        add     a,LOW drv_pl_mask
        ld      l,a
        adc     a,HIGH drv_pl_mask
        sub     l
        ld      h,a
        push    bc
        ld      a,b
        and     7
        ld      b,a
        ld      a,1
        jr      z,_drv_pl_bit_2
_drv_pl_bit_1:
        add     a,a
        djnz    _drv_pl_bit_1
_drv_pl_bit_2:
        pop     bc
        ret

;; A = colour 0-31: NZ if |PALETTE has it. Keeps BC, DE, HL.
drv_pl_test:
        push    bc
        push    hl
        ld      b,a
        call    drv_pl_bit
        and     (hl)
        pop     hl
        pop     bc
        ret

;; at a change of flash phase: the flashing colours |PALETTE has (the
;; others are on the hardware already). Nothing to do, and quick, unless a
;; |PALETTE colour has ever flashed since the reset. Uses all.
drv_pl_show:
        ld      a,(drv_pl_flash)
        or      a
        ret     z
        ld      b,31
_drv_pl_show_1:
        call    drv_pl_bit
        and     (hl)
        jr      z,_drv_pl_show_2
        ld      a,b
        add     a,a
        ld      e,a
        ld      d,0
        ld      hl,drv_pl_a
        add     hl,de
        ld      a,(hl)
        inc     hl
        ld      c,(hl)
        ld      hl,drv_pl_b
        add     hl,de
        cp      (hl)
        jr      nz,_drv_pl_show_3
        inc     hl
        ld      a,c
        cp      (hl)
_drv_pl_show_3:
        call    nz,drv_pl_show1
_drv_pl_show_2:
        dec     b
        jp      p,_drv_pl_show_1
        ret

;; every colour |PALETTE has (after the reset). Uses all.
drv_pl_show_all:
        ld      b,31
_drv_pl_show_all_1:
        call    drv_pl_bit
        and     (hl)
        call    nz,drv_pl_show1
        dec     b
        jp      p,_drv_pl_show_all_1
        ret

;; colour B to the hardware in the current flash phase. Keeps B.
drv_pl_show1:
        ld      hl,drv_pl_a
        ld      a,(drv_pl_phase)
        or      a
        jr      z,_drv_pl_show1_1
        ld      hl,drv_pl_b
_drv_pl_show1_1:
        ld      a,b
        add     a,a
        add     a,l
        ld      l,a
        adc     a,h
        sub     l
        ld      h,a
        ld      a,b
        cp      16
        jr      z,_drv_pl_show1_b
        jr      c,_drv_pl_show1_l2
        sub     16
        nextreg NR_PAL_CTRL,%10100000     ; sprites' first palette
        jr      _drv_pl_show1_2
_drv_pl_show1_l2:
        nextreg NR_PAL_CTRL,%10010000     ; Layer 2's first palette
_drv_pl_show1_2:
        nextreg NR_PAL_IDX,a
        ld      a,(hl)
        nextreg NR_PAL_VAL9,a
        inc     hl
        ld      a,(hl)
        nextreg NR_PAL_VAL9,a
        ret
_drv_pl_show1_b:
        ld      a,(hl)                    ; the border: as drv_set_colour
        nextreg NR_FALLBACK,a
        nextreg NR_PAL_CTRL,%10000000
        nextreg NR_PAL_IDX,16
        nextreg NR_PAL_VAL9,a
        inc     hl
        ld      a,(hl)
        nextreg NR_PAL_VAL9,a
        ret

;; reset: pens and border the firmware's, sprite pens 1-15 the CPC's
;; start-up inks for pens 1-15 (both phases), sprite pen 0 black
;; (transparent anyway).
drv_pl_reset:
        ld      hl,drv_pl_mask
        ld      (hl),0
        inc     hl
        ld      (hl),0
        inc     hl
        ld      (hl),$fe          ; 17-23
        inc     hl
        ld      (hl),$ff          ; 24-31
        xor     a
        ld      (drv_pl_phase),a
        ld      (drv_pl_flash),a
        ld      (drv_pl_pens),a
        ld      hl,drv_pl_sprdef
        ld      de,drv_pl_a+17*2
        ld      bc,15*2
        ldir
        ld      hl,drv_pl_sprdef
        ld      de,drv_pl_b+17*2
        ld      bc,15*2
        ldir
        nextreg NR_PAL_CTRL,%10100000
        nextreg NR_PAL_IDX,0
        nextreg NR_PAL_VAL9,0
        nextreg NR_PAL_VAL9,0
        jp      drv_pl_show_all
drv_pl_sprdef:
        ;; software colours 24 20 6 26 0 2 8 10 12 14 16 18 22 1 16
        CPCCOL 2,2,0
        CPCCOL 0,2,2
        CPCCOL 2,0,0
        CPCCOL 2,2,2
        CPCCOL 0,0,0
        CPCCOL 0,0,2
        CPCCOL 2,0,2
        CPCCOL 0,1,1
        CPCCOL 1,1,0
        CPCCOL 1,1,2
        CPCCOL 2,1,1
        CPCCOL 0,2,0
        CPCCOL 1,2,1
        CPCCOL 0,0,1
        CPCCOL 2,1,1

;; CPC hardware colours 0-31 as Next 9-bit colours (RRRGGGBB, then B lsb).
;; CPC levels 0 / half / full map to 0 / 4 / 7.
drv_hw_colours:
        CPCCOL 1,1,1      ; 0  white (grey)
        CPCCOL 1,1,1      ; 1  white
        CPCCOL 0,2,1      ; 2  sea green
        CPCCOL 2,2,1      ; 3  pastel yellow
        CPCCOL 0,0,1      ; 4  blue
        CPCCOL 2,0,1      ; 5  purple
        CPCCOL 0,1,1      ; 6  cyan
        CPCCOL 2,1,1      ; 7  pink
        CPCCOL 2,0,1      ; 8  purple
        CPCCOL 2,2,1      ; 9  pastel yellow
        CPCCOL 2,2,0      ; 10 bright yellow
        CPCCOL 2,2,2      ; 11 bright white
        CPCCOL 2,0,0      ; 12 bright red
        CPCCOL 2,0,2      ; 13 bright magenta
        CPCCOL 2,1,0      ; 14 orange
        CPCCOL 2,1,2      ; 15 pastel magenta
        CPCCOL 0,0,1      ; 16 blue
        CPCCOL 0,2,1      ; 17 sea green
        CPCCOL 0,2,0      ; 18 bright green
        CPCCOL 0,2,2      ; 19 bright cyan
        CPCCOL 0,0,0      ; 20 black
        CPCCOL 0,0,2      ; 21 bright blue
        CPCCOL 0,1,0      ; 22 green
        CPCCOL 0,1,2      ; 23 sky blue
        CPCCOL 1,0,1      ; 24 magenta
        CPCCOL 1,2,1      ; 25 pastel green
        CPCCOL 1,2,0      ; 26 lime
        CPCCOL 1,2,2      ; 27 pastel cyan
        CPCCOL 1,0,0      ; 28 red
        CPCCOL 1,0,2      ; 29 mauve
        CPCCOL 1,1,0      ; 30 yellow
        CPCCOL 1,1,2      ; 31 pastel blue

;;=============================================================================
;; DRV KBD SCAN (replaces the PPI/PSG matrix read)
;; HL = current matrix state buffer, DE = changed-keys buffer, as scan_keyboard.
;; The Next keyboard is translated to the CPC matrix by meaning: Symbol Shift
;; combinations press the CPC key that types the same character (with or
;; without CPC SHIFT), Caps Shift + digits give the cursor/edit keys.
;; See docs/keyboard.md.
drv_kbd_scan:
        push    ix
        push    hl
        push    de
        ld      hl,drv_matrix
        ld      b,10
_drv_kbd_1:
        ld      (hl),$ff
        inc     hl
        djnz    _drv_kbd_1
        xor     a
        ld      (drv_kflags),a
        ld      (drv_kcount),a
        ;; ZX 8x5 matrix
        ld      hl,drv_zx
        ld      bc,$fefe
_drv_kbd_2:
        in      a,(c)
        cpl
        and     $1f
        ld      (hl),a
        inc     hl
        rlc     b
        jr      c,_drv_kbd_2
        ld      a,(drv_zx)
        and     1                 ; caps shift
        ld      e,a
        ld      a,(drv_zx+7)
        and     2                 ; symbol shift
        or      e
        ld      (drv_klayer),a
        ;; Next extended keys (cursor keys, DELETE, EDIT, BREAK, GRAPH ...)
        ld      bc,PORT_NR_SEL
        ld      a,NR_EXTKEYS0
        out     (c),a
        inc     b
        in      d,(c)
        dec     b
        ld      a,NR_EXTKEYS1
        out     (c),a
        inc     b
        in      e,(c)
        ld      a,d
        and     e
        inc     a
        jr      nz,_drv_kbd_2b
        ld      d,a               ; both &FF: not supported, none pressed
        ld      e,a
_drv_kbd_2b:
        ld      (drv_ext),de
        ld      a,e
        and     16                ; INV VIDEO held: function keypad layer
        ld      (drv_kfn),a
        ld      a,(drv_klayer)
        ld      e,a
        jr      z,_drv_kbd_2a
        ;; function keypad layer: Caps Shift = CPC SHIFT, Caps+Symbol = CTRL
        ld      d,0
        ld      hl,drv_fn_flags
        add     hl,de
        ld      a,(hl)
        ld      (drv_kflags),a
        ld      a,1
        ld      (drv_kcount),a    ; Caps Shift is not a SHIFT of its own here
        ld      a,4
_drv_kbd_2a:
        add     a,a
        ld      e,a
        ld      d,0
        ld      hl,drv_kmap_ptrs
        add     hl,de
        ld      e,(hl)
        inc     hl
        ld      d,(hl)            ; DE = map for this shift layer
        ld      hl,drv_zx
        ld      c,8
_drv_kbd_3:
        ld      a,(hl)
        or      a
        jr      z,_drv_kbd_3a     ; nothing held in this row (most of the time)
        ld      b,5
_drv_kbd_4:
        rrca
        jr      nc,_drv_kbd_5
        push    af
        ld      a,(de)
        cp      $ff
        jr      z,_drv_kbd_6
        call    drv_press
        inc     de
        ld      a,(de)
        dec     de
        push    hl
        ld      hl,drv_kflags
        or      (hl)
        ld      (hl),a
        ld      hl,drv_kcount
        inc     (hl)
        pop     hl
_drv_kbd_6:
        pop     af
_drv_kbd_5:
        inc     de
        inc     de
        djnz    _drv_kbd_4
_drv_kbd_3b:
        inc     hl
        dec     c
        jr      nz,_drv_kbd_3
        jr      _drv_kbd_3c
_drv_kbd_3a:
        ld      a,10              ; skip the row's 5 map entries
        add     a,e
        ld      e,a
        adc     a,d
        sub     e
        ld      d,a
        jr      _drv_kbd_3b
_drv_kbd_3c:
        ;; Next extended keys, as read above
        ld      de,(drv_ext)
        ld      a,d
        or      e
        jr      z,_drv_kbd_9      ; no extended key held
        ld      hl,drv_ext_map
        ld      a,(drv_kfn)
        or      a
        jr      z,_drv_kbd_6a
        ld      hl,drv_ext_map_fn
_drv_kbd_6a:
        ld      b,16
_drv_kbd_7:
        sla     e
        rl      d
        jr      nc,_drv_kbd_8
        ld      a,(hl)
        cp      NOKEY
        jr      z,_drv_kbd_8      ; INV VIDEO: a modifier only
        call    drv_press
        inc     hl
        ld      a,(drv_kflags)
        or      (hl)
        ld      (drv_kflags),a
        dec     hl
_drv_kbd_8:
        inc     hl
        inc     hl
        djnz    _drv_kbd_7
_drv_kbd_9:
        ;; Kempston joystick -> CPC joystick 0
        in      a,($1f)
        ld      e,a
        and     $c0
        jr      nz,_drv_kbd_11    ; no Kempston interface answering
        ld      hl,drv_joy_map
        ld      b,6
_drv_kbd_10:
        rr      e
        jr      nc,_drv_kbd_10a
        ld      a,(hl)
        call    drv_press
_drv_kbd_10a:
        inc     hl
        djnz    _drv_kbd_10
_drv_kbd_11:
        ;; CPC SHIFT and CTRL
        ld      a,(drv_kflags)
        rrca
        jr      c,_drv_kbd_12
        ld      a,(drv_klayer)
        rrca
        jr      nc,_drv_kbd_13    ; caps shift not held
        ld      a,(drv_kcount)
        or      a
        jr      nz,_drv_kbd_13    ; caps shift used for a combination
_drv_kbd_12:
        ld      a,21              ; SHIFT
        call    drv_press
_drv_kbd_13:
        ld      a,(drv_kflags)
        and     2
        jr      z,_drv_kbd_14
        ld      a,23              ; CTRL
        call    drv_press
_drv_kbd_14:
        ;; as the original scan: store state, report changes
        pop     de
        pop     hl
        ld      ix,drv_matrix
        ld      b,10
_drv_kbd_15:
        ld      a,(ix+0)
        ld      c,(hl)
        ld      (hl),a
        and     c
        cpl
        ld      (de),a
        inc     hl
        inc     de
        inc     ix
        djnz    _drv_kbd_15
        pop     ix
        ret

;; A = CPC key number 0-79: mark it pressed in drv_matrix
drv_press:
        push    hl
        push    bc
        ld      c,a
        rrca
        rrca
        rrca
        and     15
        ld      hl,drv_matrix
        add     a,l
        ld      l,a
        adc     a,h
        sub     l
        ld      h,a
        ld      a,c
        and     7
        ld      b,a
        ld      a,$fe
        jr      z,_drv_press_2
_drv_press_1:
        rlca
        djnz    _drv_press_1
_drv_press_2:
        and     (hl)
        ld      (hl),a
        pop     bc
        pop     hl
        ret

;; CPC key numbers
K_UP    EQU 0
K_RIGHT EQU 1
K_DOWN  EQU 2
K_ENTER EQU 6
K_LEFT  EQU 8
K_COPY  EQU 9
K_CLR   EQU 16
K_LBRK  EQU 17
K_RET   EQU 18
K_RBRK  EQU 19
K_SHIFT EQU 21
K_BSL   EQU 22
K_CTRL  EQU 23
K_CARET EQU 24
K_MINUS EQU 25
K_AT    EQU 26
K_P     EQU 27
K_SEMI  EQU 28
K_COLON EQU 29
K_SLASH EQU 30
K_DOT   EQU 31
K_0     EQU 32
K_9     EQU 33
K_O     EQU 34
K_I     EQU 35
K_L     EQU 36
K_K     EQU 37
K_M     EQU 38
K_COMMA EQU 39
K_8     EQU 40
K_7     EQU 41
K_U     EQU 42
K_Y     EQU 43
K_H     EQU 44
K_J     EQU 45
K_N     EQU 46
K_SPACE EQU 47
K_6     EQU 48
K_5     EQU 49
K_R     EQU 50
K_T     EQU 51
K_G     EQU 52
K_F     EQU 53
K_B     EQU 54
K_V     EQU 55
K_4     EQU 56
K_3     EQU 57
K_E     EQU 58
K_W     EQU 59
K_S     EQU 60
K_D     EQU 61
K_C     EQU 62
K_X     EQU 63
K_1     EQU 64
K_2     EQU 65
K_ESC   EQU 66
K_Q     EQU 67
K_TAB   EQU 68
K_A     EQU 69
K_CAPS  EQU 70
K_Z     EQU 71
K_JUP   EQU 72
K_JDOWN EQU 73
K_JLEFT EQU 74
K_JRIGHT EQU 75
K_FIRE2 EQU 76
K_FIRE1 EQU 77
K_DEL   EQU 79
K_F0    EQU 15                    ; function keypad
K_F1    EQU 13
K_F2    EQU 14
K_F3    EQU 5
K_F4    EQU 20
K_F5    EQU 12
K_F6    EQU 4
K_F7    EQU 10
K_F8    EQU 11
K_F9    EQU 3
K_FDOT  EQU 7
NOKEY   EQU $ff
SH      EQU 1                     ; flag: CPC SHIFT
CT      EQU 2                     ; flag: CPC CTRL

drv_kmap_ptrs:
        defw drv_kmap_plain, drv_kmap_cs, drv_kmap_ss, drv_kmap_csss
        defw drv_kmap_fn
;; CPC SHIFT/CTRL for the function keypad layer, by Caps/Symbol Shift state
drv_fn_flags:
        defb 0, SH, 0, CT

;; Entries in ZX order: rows FE,FD,FB,F7,EF,DF,BF,7F; bits 0-4. (key, flags)
drv_kmap_plain:
        defb NOKEY,0, K_Z,0, K_X,0, K_C,0, K_V,0
        defb K_A,0, K_S,0, K_D,0, K_F,0, K_G,0
        defb K_Q,0, K_W,0, K_E,0, K_R,0, K_T,0
        defb K_1,0, K_2,0, K_3,0, K_4,0, K_5,0
        defb K_0,0, K_9,0, K_8,0, K_7,0, K_6,0
        defb K_P,0, K_O,0, K_I,0, K_U,0, K_Y,0
        defb K_RET,0, K_L,0, K_K,0, K_J,0, K_H,0
        defb K_SPACE,0, NOKEY,0, K_M,0, K_N,0, K_B,0
;; Caps Shift: capitals; 1 EDIT=COPY, 2 CAPS LOCK, 3 CLR, 4 TAB, 5-8 cursors,
;; 9 TAB, 0 DELETE, SPACE (BREAK) = ESC
drv_kmap_cs:
        defb NOKEY,0, K_Z,SH, K_X,SH, K_C,SH, K_V,SH
        defb K_A,SH, K_S,SH, K_D,SH, K_F,SH, K_G,SH
        defb K_Q,SH, K_W,SH, K_E,SH, K_R,SH, K_T,SH
        defb K_COPY,0, K_CAPS,0, K_CLR,0, K_TAB,0, K_LEFT,0
        defb K_DEL,0, K_TAB,0, K_RIGHT,0, K_UP,0, K_DOWN,0
        defb K_P,SH, K_O,SH, K_I,SH, K_U,SH, K_Y,SH
        defb K_RET,SH, K_L,SH, K_K,SH, K_J,SH, K_H,SH
        defb K_ESC,0, NOKEY,0, K_M,SH, K_N,SH, K_B,SH
;; Symbol Shift: the CPC key (and shift state) that types the same character
drv_kmap_ss:
        defb NOKEY,0, K_COLON,0, K_CARET,SH, K_SLASH,SH, K_SLASH,0   ; Z : X £ C ? V /
        defb NOKEY,0, K_AT,SH, K_BSL,0, K_LBRK,SH, K_RBRK,SH         ; A - S | D \ F { G }
        defb NOKEY,0, NOKEY,0, NOKEY,0, K_COMMA,SH, K_DOT,SH         ; Q W E - R < T >
        defb K_1,SH, K_AT,0, K_3,SH, K_4,SH, K_5,SH                  ; ! @ # $ %
        defb K_0,SH, K_9,SH, K_8,SH, K_7,SH, K_6,SH                  ; _ ) ( ' &
        defb K_2,SH, K_SEMI,0, NOKEY,0, K_RBRK,0, K_LBRK,0           ; P " O ; I - U ] Y [
        defb K_RET,0, K_MINUS,SH, K_SEMI,SH, K_MINUS,0, K_CARET,0    ; L = K + J - H ^
        defb K_SPACE,0, NOKEY,0, K_DOT,0, K_COMMA,0, K_COLON,SH      ; M . N , B *
;; Caps + Symbol Shift: CTRL + key; 5-8 SHIFT + cursor (copy cursor)
drv_kmap_csss:
        defb NOKEY,0, K_Z,CT, K_X,CT, K_C,CT, K_V,CT
        defb K_A,CT, K_S,CT, K_D,CT, K_F,CT, K_G,CT
        defb K_Q,CT, K_W,CT, K_E,CT, K_R,CT, K_T,CT
        defb K_COPY,0, K_2,CT, K_3,CT, K_4,CT, K_LEFT,SH
        defb K_DEL,0, K_9,CT, K_RIGHT,SH, K_UP,SH, K_DOWN,SH
        defb K_P,CT, K_O,CT, K_I,CT, K_U,CT, K_Y,CT
        defb K_ENTER,0, K_L,CT, K_K,CT, K_J,CT, K_H,CT
        defb K_ESC,0, NOKEY,0, K_M,CT, K_N,CT, K_B,CT
;; INV VIDEO held: CPC function keypad. 0-9 = f0-f9, M (the key with '.')
;; = keypad '.', ENTER = small ENTER. Other keys do nothing.
drv_kmap_fn:
        defb NOKEY,0, NOKEY,0, NOKEY,0, NOKEY,0, NOKEY,0
        defb NOKEY,0, NOKEY,0, NOKEY,0, NOKEY,0, NOKEY,0
        defb NOKEY,0, NOKEY,0, NOKEY,0, NOKEY,0, NOKEY,0
        defb K_F1,0, K_F2,0, K_F3,0, K_F4,0, K_F5,0                  ; 1 2 3 4 5
        defb K_F0,0, K_F9,0, K_F8,0, K_F7,0, K_F6,0                  ; 0 9 8 7 6
        defb NOKEY,0, NOKEY,0, NOKEY,0, NOKEY,0, NOKEY,0
        defb K_ENTER,0, NOKEY,0, NOKEY,0, NOKEY,0, NOKEY,0           ; ENTER
        defb NOKEY,0, NOKEY,0, K_FDOT,0, NOKEY,0, NOKEY,0            ; M
;; Next extended keys: NR $B0 bits 7-0, then NR $B1 bits 7-0
drv_ext_map:
        defb K_SEMI,0, K_2,SH, K_COMMA,0, K_DOT,0
        defb K_UP,0, K_DOWN,0, K_LEFT,0, K_RIGHT,0
        defb K_DEL,0, K_COPY,0, K_ESC,0, NOKEY,0          ; DELETE EDIT BREAK INV VIDEO
        defb K_CLR,0, K_CTRL,0, K_CAPS,0, K_TAB,0         ; TRUE VIDEO GRAPH CAPS LOCK EXTEND
;; the same with INV VIDEO held: the '.' key is keypad '.'
drv_ext_map_fn:
        defb K_SEMI,0, K_2,SH, K_COMMA,0, K_FDOT,0
        defb K_UP,0, K_DOWN,0, K_LEFT,0, K_RIGHT,0
        defb K_DEL,0, K_COPY,0, K_ESC,0, NOKEY,0
        defb K_CLR,0, K_CTRL,0, K_CAPS,0, K_TAB,0
;; Kempston bits 0-5: right, left, down, up, fire 1, fire 2
drv_joy_map:
        defb K_JRIGHT, K_JLEFT, K_JDOWN, K_JUP, K_FIRE1, K_FIRE2

;;=============================================================================
;; DRV SOUND REG (MC SOUND REGISTER): A = AY register, C = data. Keeps all.
;; The CPC PSG is clocked at 1MHz, the Next AY at 1.75MHz, so tone, noise and
;; envelope periods are multiplied by 7/4.
drv_sound_reg:
        push    af
        push    bc
        push    de
        push    hl
        and     15
        ld      e,a
        ld      d,0
        ld      hl,drv_ay_shadow
        add     hl,de
        ld      (hl),c
        cp      6
        jr      c,_drv_snd_tone
        jr      z,_drv_snd_noise
        cp      11
        jr      z,_drv_snd_env
        cp      12
        jr      z,_drv_snd_env
        call    drv_ay_write
        jr      _drv_snd_out
_drv_snd_tone:
        and     $fe
        ld      e,a
        ld      hl,drv_ay_shadow
        add     hl,de
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a
        ld      a,h
        and     15
        ld      h,a
        call    drv_scale
        ld      a,h
        cp      16
        jr      c,_drv_snd_tone_1
        ld      hl,$0fff
_drv_snd_tone_1:
        ld      a,e
        ld      c,l
        call    drv_ay_write
        inc     a
        ld      c,h
        call    drv_ay_write
        jr      _drv_snd_out
_drv_snd_noise:
        ld      a,c
        and     31
        ld      l,a
        ld      h,0
        call    drv_scale
        ld      a,l
        cp      32
        jr      c,_drv_snd_noise_1
        ld      a,31
_drv_snd_noise_1:
        ld      c,a
        ld      a,6
        call    drv_ay_write
        jr      _drv_snd_out
_drv_snd_env:
        ld      hl,(drv_ay_shadow+11)
        call    drv_scale
        jr      nc,_drv_snd_env_1
        ld      hl,$ffff
_drv_snd_env_1:
        ld      a,11
        ld      c,l
        call    drv_ay_write
        ld      a,12
        ld      c,h
        call    drv_ay_write
_drv_snd_out:
        pop     hl
        pop     de
        pop     bc
        pop     af
        ret

;; HL = HL * 7/4 rounded to nearest, carry if that is over 65535. Uses A.
drv_scale:
        push    bc
        ld      b,h
        ld      c,l
        xor     a                 ; A:HL = 24 bits
        add     hl,hl
        adc     a,a
        add     hl,hl
        adc     a,a
        add     hl,hl
        adc     a,a               ; x8
        or      a
        sbc     hl,bc
        sbc     a,0               ; x7
        ld      bc,2
        add     hl,bc
        adc     a,0               ; + 2, then / 4
        srl     a
        rr      h
        rr      l
        srl     a
        rr      h
        rr      l
        pop     bc
        add     a,$ff             ; carry if anything above 16 bits
        ret

;; A = AY register, C = value. Keeps all.
drv_ay_write:
        push    bc
        push    de
        ld      d,c
        ld      bc,$fffd
        out     (c),a
        ld      b,$bf
        out     (c),d
        pop     de
        pop     bc
        ret

        include "ramshim.asm"

drv_code_end:
        ASSERT drv_code_end <= $2f00

;;=============================================================================
;; Tables
        ORG $2f00
;; [0-127] = n/5, [128-255] = (n mod 5)*16
drv_div5:
N = 0
        DUP 128
        defb N/5
N = N + 1
        EDUP
N = 0
        DUP 128
        defb (N % 5) * 16
N = N + 1
        EDUP

;; CPC byte -> 4 Layer 2 bytes. Mode m, Layer 2 byte k is at
;; drv_mode_tables + (m*4 + k)*256. Left pixel in the high nibble.
        ORG $3000
drv_mode_tables:

        ;; mode 0: two pixels of 4 bits (bits 7,3,5,1 and 6,2,4,0)
        DUP 2,K
V = 0
        DUP 256
        defb ((((V)>>7)&1) | ((((V)>>3)&1)<<1) | ((((V)>>5)&1)<<2) | ((((V)>>1)&1)<<3)) * $11
V = V + 1
        EDUP
        EDUP
        DUP 2,K
V = 0
        DUP 256
        defb ((((V)>>6)&1) | ((((V)>>2)&1)<<1) | ((((V)>>4)&1)<<2) | (((V)&1)<<3)) * $11
V = V + 1
        EDUP
        EDUP
        ;; mode 1: four pixels of 2 bits (bit 7-i low, bit 3-i high)
        DUP 4,K
V = 0
        DUP 256
        defb ((((V)>>(7-K))&1) | ((((V)>>(3-K))&1)<<1)) * $11
V = V + 1
        EDUP
        EDUP
        ;; mode 2: eight pixels of 1 bit, two per Layer 2 byte
        DUP 4,K
V = 0
        DUP 256
        defb ((((V)>>(7-2*K))&1)<<4) | (((V)>>(6-2*K))&1)
V = V + 1
        EDUP
        EDUP
        ;; mode 3: two pixels of 2 bits
        DUP 2,K
V = 0
        DUP 256
        defb ((((V)>>7)&1) | ((((V)>>3)&1)<<1)) * $11
V = V + 1
        EDUP
        EDUP
        DUP 2,K
V = 0
        DUP 256
        defb ((((V)>>6)&1) | ((((V)>>2)&1)<<1)) * $11
V = V + 1
        EDUP
        EDUP
drv_end:
        ASSERT drv_end == $4000
