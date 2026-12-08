;; Locomotive BASIC for Spectrum Next - shared constants
;;
;; Created with Claude Opus 5.5
;; Guided by Brett Hallen, Dec 2026
;;
;; See docs/memory-map.md for the full layout.

;; ---- Next 8K page numbers ------------------------------------------------
NX_PG_RAM       EQU 32          ; CPC RAM bank n (16K) = pages 32+2n, 33+2n (banks 0-7)
NX_PG_FW        EQU 48          ; ported firmware (lower ROM), 2 pages
NX_PG_BASIC     EQU 50          ; BASIC 1.1 (upper ROM 0), 2 pages
NX_PG_DRV       EQU 52          ; Next driver page (runs in slot 1, $2000-$3FFF)
NX_PG_DOS       EQU 54          ; SD card DOS, upper ROM 7 (src/next/sddos.asm), 2 pages
NX_PG_SHADOW    EQU 56          ; 2 pages: what Layer 2 shows of each CPC screen byte
NX_PG_NEXT      EQU 58          ; NEXT ROM, upper ROM 6 (src/next/nextrom.asm), 2 pages
NX_PG_L2        EQU 16          ; Layer 2 640x256x4: pages 16-25 (16K banks 8-12)
NX_L2_BANK16    EQU 8           ; Layer 2 start, as a 16K bank number (NR $12)
NX_RAM_BANK16   EQU 16          ; CPC RAM bank 0 as a 16K bank number (NR $13)

;; ---- BASIC 1.1 variables used by the Next ROMs ----------------------------
NX_BASIC_CURLINE EQU $ae1d      ; address of the line running; 0 in direct mode

;; ---- upper ROM numbers ------------------------------------------------------
NX_ROM_NEXT     EQU 6           ; the NEXT ROM: |FAST, |SLOW and later Next commands
NX_ROM_DOS      EQU 7           ; the SD card DOS, in AMSDOS's place

;; ---- RAM reserved for the Next kernel shim --------------------------------
;; 256 bytes just below BASIC's fixed variables (&AC00). The firmware passes
;; &AAFF instead of &ABFF to BASIC as its top of memory, so HIMEM starts at &AAFF.
NX_RAM          EQU $ab00
NX_RAM_SIZE     EQU $100
NX_BASIC_TOP    EQU NX_RAM-1
;; &AB90: the far calls (RST 3, far address, RET; address, ROM 7) the cassette
;; jumpblock entries jump to in the SD card DOS: 13 x 7 bytes, set up by its
;; initialisation
NX_DOS_FAR      EQU NX_RAM+$90
;; &ABFC: the NEXT ROM's 4-byte KL LOG EXT block (its commands' entry in the
;; kernel's command chain), so it costs BASIC no memory
NX_NEXT_RSX     EQU NX_RAM+$fc
        ASSERT NX_DOS_FAR + 13*7 <= NX_NEXT_RSX

;; ---- Driver page jump table (slot 1) ---------------------------------------
DRV_INIT        EQU $2000
DRV_MIRROR_BYTE EQU $2003
DRV_MIRROR_RUN  EQU $2006
DRV_SET_OFFSET  EQU $2009
DRV_MODE_CHECK  EQU $200c
DRV_SET_COLOUR  EQU $200f
DRV_KBD_SCAN    EQU $2012
DRV_SOUND_REG   EQU $2015
DRV_MODE_CLEAR  EQU $2018
DRV_FRAME       EQU $201b
DRV_SET_INKS    EQU $201e
DRV_NEXT        EQU $2021         ; the NEXT ROM's functions, A = one of:
DRV_NX_PALETTE  EQU 0             ;   |PALETTE: C = 0-31, DE = &GRB, HL = &GRB flashing
DRV_NX_RELEASE  EQU 1             ;   INK: C = 0 border, 1-16 pens 0-15

;; ---- Next registers ----------------------------------------------------------
NR_MACHINE      EQU $03         ; read: bits 6-4 display timing
NR_PERIPH1      EQU $05
NR_PERIPH2      EQU $06         ; bit 4 DRIVE button NMI, bit 3 M1 (NMI) button NMI enable
NR_TURBO        EQU $07
NR_PERIPH3      EQU $08
NR_PERIPH5      EQU $0a
NR_L2_BANK      EQU $12
NR_L2_SHADOW    EQU $13
NR_TRANSP       EQU $14
NR_L2_XOFS      EQU $16
NR_L2_YOFS      EQU $17
NR_L2_CLIP      EQU $18
NR_CLIP_CTRL    EQU $1c
NR_RASTER_MSB   EQU $1e
NR_RASTER_LSB   EQU $1f
NR_INT_CTRL     EQU $22
NR_INT_LINE     EQU $23
NR_PAL_IDX      EQU $40
NR_PAL_VAL8     EQU $41
NR_PAL_CTRL     EQU $43
NR_PAL_VAL9     EQU $44
NR_FALLBACK     EQU $4a
NR_MMU0         EQU $50
NR_ULA_CTRL     EQU $68
NR_DISP_CTRL    EQU $69
NR_TILEMAP_CTRL EQU $6b
NR_L2_CTRL      EQU $70
NR_L2_XOFS_MSB  EQU $71
NR_EXTKEYS0     EQU $b0
NR_INT_STATUS0  EQU $c8         ; bit 1: a line interrupt was generated (write 1 to clear)
NR_EXTKEYS1     EQU $b1

PORT_NR_SEL     EQU $243b
PORT_NR_DATA    EQU $253b
PORT_L2         EQU $123b
