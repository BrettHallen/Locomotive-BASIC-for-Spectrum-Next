;;=============================================================================
;; The start-up banner and |VER: the text, and the version, in one place.
;;
;; Created with Claude Opus 5.5
;; Guided by Brett Hallen, Dec 2026
;;
;; Included by nextrom.asm (the NEXT ROM prints it: docs/next-rom.md).
;;
;; At start-up the banner starts at the top left of the screen's second line,
;; in MODE 1: keep every line to 39 characters or fewer (40 columns, and a
;; 40th character would leave the cursor at the start of the next line). In
;; MODE 0 (20 columns) |VER breaks its longer lines between words.
;;
;; The text is CPC characters, with:
;;   13,10        a new line
;;   $A4          the copyright sign (CPC character 164)
;;   BNR_VERSION  the version below
;;   BNR_SPEED    the CPU speed now: 3.5MHz, 7MHz, 14MHz or 28MHz (5-6 chars)
;;   BNR_RAM      the Next's memory in K: 1024 or 2048 (4 characters)
;;   BNR_VER      at the start of a line: only |VER prints this line
;;   0            the end
;; After the banner, BASIC prints Ready.
;;=============================================================================

banner_version:
        defb "v0.1",0

banner_text:
        defb " ZX Spectrum Next  Locomotive BASIC 1.1",13,10
        defb 13,10
        defb " ",$a4,"1985 Amstrad Consumer Electronics plc",13,10
        defb "          and Locomotive Software Ltd.",13,10
        defb BNR_VER," Firmware ",$a4,"1985 Amstrad plc",13,10
        defb 13,10
        defb " Next port ",BNR_VERSION,"   ",BNR_SPEED,"   ",BNR_RAM,"K",13,10
        defb 13,10
        defb 0
