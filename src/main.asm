; Locomotive BASIC for Spectrum Next - NEX entry point (step 1 skeleton)
; Proves the toolchain: builds a .NEX that boots, sets 28MHz,
; and shows a sign-on line on the ULA screen.

        DEVICE ZXSPECTRUMNEXT
        OPT --syntax=abf

        IFNDEF NEXFILE
        DEFINE NEXFILE "build/locobasic.nex"
        ENDIF

        ORG $8000
start:
        di
        nextreg $07,3                   ; CPU speed 28MHz
        ld sp,stack_top

        ; clear ULA bitmap + attributes (white on black)
        ld hl,$4000
        ld de,$4001
        ld bc,$1800
        ld (hl),0
        ldir
        ld (hl),%01000111
        ld bc,$02FF
        ldir
        xor a
        out ($FE),a                     ; black border

        ld hl,signon
        ld de,$4000                     ; row 0, column 0
.print:
        ld a,(hl)
        or a
        jr z,.done
        push hl
        push de
        call draw_char
        pop de
        pop hl
        inc hl
        inc e
        jr .print
.done:
        jr $

; draw char A at ULA address DE using the Spectrum ROM font at $3D00
draw_char:
        sub 32
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        ld bc,$3D00
        add hl,bc
        ld b,8
.row:
        ld a,(hl)
        ld (de),a
        inc hl
        inc d
        djnz .row
        ret

signon: db "Locomotive BASIC for Next - toolchain OK",0

        ds 256
stack_top:

        SAVENEX OPEN NEXFILE, start, stack_top
        SAVENEX CORE 3,0,0
        SAVENEX CFG 0,0,0,0
        SAVENEX AUTO
        SAVENEX CLOSE
