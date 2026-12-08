;; Locomotive BASIC for Spectrum Next - NEX build
;;
;; Created with Claude Opus 5.5
;; Guided by Brett Hallen, Dec 2026
;;
;; Next memory (8K pages):
;;   32-47  CPC RAM, 6128 banks 0-7       48-49  firmware (lower ROM, ported)
;;   50-51  BASIC 1.1 (user's ROM image)  52     Next driver page
;;   54-55  SD card DOS (upper ROM 7)     56-57  screen shadow
;;   58-59  NEXT ROM (upper ROM 6)
;;   16-25  Layer 2 640x256x4
;; Bank 2 ($8000) only holds the bootstrap, used once.

        DEVICE ZXSPECTRUMNEXT
        DEFINE NEXT

        IFNDEF NEXFILE
        DEFINE NEXFILE "build/locobasic.nex"
        ENDIF

        include "next/defs.asm"

;; ---- lower ROM: the ported CPC6128 firmware -----------------------------------
        MMU 0 1, NX_PG_FW, $0000
        include "firmware/Main.asm"
fw_end:
        ASSERT fw_end <= $4000

;; ---- upper ROM 0: BASIC 1.1, unmodified -----------------------------------------
        MMU 6 7, NX_PG_BASIC, $c000
        ORG $c000
        INCBIN "../roms/basic11.rom", 0, $4000
        ;; The one change to the copy of BASIC in Next memory (the ROM file is
        ;; not touched): POKE writes with BASIC paged in at &C000, which on a
        ;; CPC still reaches RAM but on the Next would overwrite BASIC itself.
        ;; Its 'call eval byte' becomes a jump to nx_basic_poke in the RAM
        ;; shim, which does the same and then writes through KL LDIR.
        ASSERT {b $f213} == $cd && {$f214} == $f23f && {$f216} == $12d1
        ORG $f213
        jp      nx_basic_poke
        ;; The NEXT ROM tells direct mode from a program by BASIC's current
        ;; line address: 'get current line address' is LD HL,(&AE1D) here.
        ASSERT {b $deb1} == $2a && {$deb2} == NX_BASIC_CURLINE
        ;; BASIC's sign-on " BASIC 1.1",10,10 is cut to nothing: the NEXT
        ;; ROM prints the Next's banner instead (src/next/banner.asm). Its
        ;; text must be BASIC 1.1's, at the address 'ld hl,...' at &C016 gives.
        ASSERT {b $c016} == $21 && {$c017} == $c033
        ASSERT {$c033} == $4220 && {$c035} == $5341 && {$c037} == $4349 && {$c039} == $3120 && {$c03b} == $312e && {$c03d} == $0a0a && {b $c03f} == 0
        ORG $c033
        defb    0
        ;; |TURBO's 'Improper argument': LD A,5 at BASIC_ERR_IMPROPER (&CB4D)
        ASSERT {b $cb4d} == $3e && {b $cb4e} == 5

;; ---- upper ROM 7: the SD card DOS (AMSDOS replacement) --------------------------
        MMU 6 7, NX_PG_DOS, $c000
        include "next/sddos.asm"

;; ---- upper ROM 6: the NEXT ROM (Next-only commands) -------------------------------
        MMU 6 7, NX_PG_NEXT, $c000
        include "next/nextrom.asm"

;; ---- Next driver page ------------------------------------------------------------
        MMU 1, NX_PG_DRV, $2000
        include "next/driver.asm"

;; ---- bootstrap (NEX entry) -------------------------------------------------------
        MMU 4 5, 4, $8000         ; bank 2
        ORG $8000
boot:
        di
        nextreg NR_TURBO,3
        nextreg $50,NX_PG_FW
        nextreg $51,NX_PG_FW+1
        jp      $0000             ; RST 0: firmware cold start

        SAVENEX OPEN NEXFILE, boot, $c000, 0
        SAVENEX CORE 3,1,0
        SAVENEX CFG 0,0,0,0
        SAVENEX BANK 2, NX_PG_FW/2, NX_PG_BASIC/2, NX_PG_DRV/2, NX_PG_DOS/2, NX_PG_NEXT/2
        SAVENEX CLOSE
