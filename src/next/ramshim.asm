;; Created with Claude Opus 5.5
;; Guided by Brett Hallen, Dec 2026
;;
;; Included by src/next/driver.asm: the image lives in the driver page and
;; nx_hw_init copies it to NX_RAM with the driver page mapped into slot 1.
;;-----------------------------------------------------------------------------
;; RAM shim: copied to NX_RAM (&AB00) at start-up. Code here runs whatever the
;; ROM state is, so it is what the high kernel jumpblock calls in place of
;; OUT (C),C to the Gate Array (&7Fxx) and the ROM select port (&DFxx).
nx_ramshim_image:
        DISP NX_RAM
nx_ramshim_start:
nx_ga_out_e:
        push    af
        ld      a,e
        jr      nx_ga_rmr_s
nx_ga_out_a:
        push    af
        jr      nx_ga_rmr_s
nx_ga_out_c:
        push    af
        ld      a,c
nx_ga_rmr_s:
nx_ga_rmr_pushed:
        ld      (nx_ga_state),a
nx_ga_apply_pushed:
        ld      a,(nx_ga_state)
        bit     2,a
        ld      a,NX_PG_FW
        jr      z,_nx_ga_lo
        ld      a,(nx_blk_pg+0)
_nx_ga_lo:
        nextreg $50,a
        inc     a
        nextreg $51,a
nx_ga_apply_hi_pushed:
        ld      a,(nx_ga_state)
        bit     3,a
        ld      a,(nx_urom_pg)
        jr      z,_nx_ga_hi
        ld      a,(nx_blk_pg+3)
_nx_ga_hi:
        nextreg $56,a
        inc     a
        nextreg $57,a
        pop     af
        ret
nx_ga_apply:
        push    af
        jr      nx_ga_apply_pushed
;; Slots 6/7 only (&C000-&FFFF): used by the driver, which runs in slot 1.
nx_ga_apply_hi:
        push    af
        jr      nx_ga_apply_hi_pushed

;; Upper ROM select (&DFxx). ROM 7 is the SD card DOS (in AMSDOS's place),
;; ROM 6 the NEXT ROM (the Next's own commands); every other number reads as
;; BASIC, as on a 6128 with no expansion ROMs.
nx_rom_sel_a:
        push    af
        jr      nx_rom_sel_s
nx_rom_sel_c:
        push    af
        ld      a,c
nx_rom_sel_s:
        ld      (nx_urom_num),a
        cp      NX_ROM_DOS
        ld      a,NX_PG_DOS
        jr      z,_nx_rom_sel_1
        ld      a,(nx_urom_num)
        cp      NX_ROM_NEXT
        ld      a,NX_PG_NEXT
        jr      z,_nx_rom_sel_1
        ld      a,NX_PG_BASIC
_nx_rom_sel_1:
        ld      (nx_urom_pg),a
        jr      nx_ga_apply_pushed

;; RST 6 issued with the lower ROM enabled: disable it, then run the user's
;; RST 6 code in RAM (see END_OF_LOW_KERNEL_JUMPBLOCK)
nx_rst6_tail:
        call    nx_ga_out_c
        jp      $002e

;; BASIC's POKE (patched in main.asm): 'POKE address,byte' must reach RAM even
;; at &C000-&FFFF, where BASIC itself is paged in while it runs.
nx_basic_poke:
        call    $f23f             ; BASIC: evaluate ',byte' -> A
        pop     de                ; the address
        push    hl                ; BASIC's parser position
        ld      hl,nx_poke_val
        ld      (hl),a
        ld      bc,1
        call    $b91b             ; KL LDIR: copy with the ROMs off
        pop     hl
        ret

;; ---- variables ----
nx_ga_state:    defb $89          ; last Gate Array ROM/mode value
nx_urom_pg:     defb NX_PG_BASIC  ; page of the selected upper ROM
nx_urom_num:    defb 0
nx_blk_pg:      defb NX_PG_RAM+0, NX_PG_RAM+2, NX_PG_RAM+4, NX_PG_RAM+6
RAM_bank_number_next: defb 0
nx_iff:         defb 0
nx_tgt:         defw 0
nx_int_next:    defb 0
nx_int_prev:    defb 0
nx_ticks:       defb 1            ; 300Hz ticks for the interrupt handler to run
nx_line_tab:    defw 0
nx_cas_motor:   defb 0
nx_frame_lines: defw 312
nx_poke_val:    defb 0
nx_frame_count: defb 0            ; +1 at every frame (VSYNC) tick
nx_flyback_frame: defb $ff        ; frame in which MC WAIT FLYBACK last returned
nx_ramshim_end:
        ASSERT nx_ramshim_end <= NX_DOS_FAR
        ENT
