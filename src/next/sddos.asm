;;=============================================================================
;; SD CARD DOS: the AMSDOS replacement (upper ROM 7)
;;
;; Created with Claude Opus 5.5
;; Guided by Brett Hallen, Dec 2026
;;
;; Assembled for $C000-$FFFF and stored in pages NX_PG_DOS, NX_PG_DOS+1. The RAM
;; shim maps these pages into slots 6/7 when the firmware selects upper ROM 7,
;; so to the firmware this is a background ROM in the place of AMSDOS on a
;; 6128: KL ROM WALK initialises it, KL FIND COMMAND finds its commands, and
;; its init points the cassette jumpblock (CAS IN OPEN ... CAS CATALOG) at
;; it through far calls.
;;
;; Files are CPC files, as AMSDOS writes them (and as tools extract them from
;; .DSK images): a 128-byte header for BASIC and binary files, no header for
;; ASCII files. The data goes through the NextZXOS esxDOS API (RST $08), see
;; esx_call. The Next pages are RAM, so the variables and buffers are in this
;; "ROM" itself and BASIC's HIMEM drops only by the 4 bytes the kernel takes
;; for any background ROM.
;;
;; Not done: user numbers and drives (accepted, no effect), the AMSDOS BIOS
;; extensions (|^A ...), CP/M.
;;=============================================================================

;; firmware jumpblock entries used
J_TXT_OUTPUT    EQU $bb5a
J_TXT_GET_WINDOW EQU $bb69
J_KM_READ_CHAR  EQU $bb09

CAS_JB          EQU $bc77         ; CAS IN OPEN: the first of the 13 entries
CAS_JB_IN       EQU 8             ; IN OPEN .. TEST EOF, and CATALOG: see dos_patch
IN_HEADER       EQU $b11f         ; the cassette manager's header buffers,
OUT_HEADER      EQU $b164         ; free now that it has no tape

;; esxDOS (NextZXOS_and_esxDOS_APIs.pdf)
M_GETDATE       EQU $8e
F_OPEN          EQU $9a
F_CLOSE         EQU $9b
F_READ          EQU $9d
F_WRITE         EQU $9e
F_SEEK          EQU $9f
F_OPENDIR       EQU $a3
F_READDIR       EQU $a4
F_GETCWD        EQU $a8
F_CHDIR         EQU $a9
F_UNLINK        EQU $ad
F_RENAME        EQU $b0
F_GETFREE       EQU $b1
ESX_ENOENT      EQU 5
ESX_EEXIST      EQU 18
ESX_ENOSPC      EQU 9

;; AMSDOS error numbers (bit 7: already reported to the user)
E_NOTOPEN       EQU $0e
E_EOF           EQU $0f
E_BADCMD        EQU $10
E_EXISTS        EQU $11
E_NOTFOUND      EQU $12
E_DISCFULL      EQU $14
E_READONLY      EQU $16
E_SOFTEOF       EQU $1a
E_SD            EQU $48           ; FDC-style 'drive not ready' for other SD errors

;; file types (header byte 18)
T_ASCII         EQU $16

BUF_SIZE        EQU 2048

        ORG $c000
;; ---- background ROM header ----
        defb 1                    ; background ROM
        defb 1,0,0                ; mark, version, modification
        defw dos_names
        jp      dos_init          ; $C006
        jp      cmd_cpm
        jp      cmd_disc
        jp      cmd_disc_in
        jp      cmd_disc_out
        jp      cmd_tape
        jp      cmd_tape_in
        jp      cmd_tape_out
        jp      cmd_a
        jp      cmd_b
        jp      cmd_drive
        jp      cmd_user
        jp      cmd_dir
        jp      cmd_era
        jp      cmd_ren
        jp      cmd_cd

dos_names:
        defb "SD DO", 'S'+$80
        defb "CP", 'M'+$80
        defb "DIS", 'C'+$80
        defb "DISC.I", 'N'+$80
        defb "DISC.OU", 'T'+$80
        defb "TAP", 'E'+$80
        defb "TAPE.I", 'N'+$80
        defb "TAPE.OU", 'T'+$80
        defb 'A'+$80
        defb 'B'+$80
        defb "DRIV", 'E'+$80
        defb "USE", 'R'+$80
        defb "DI", 'R'+$80
        defb "ER", 'A'+$80
        defb "RE", 'N'+$80
        defb "C", 'D'+$80
        defb 0

;; Entries the cassette jumpblock is pointed at, in jumpblock order
dos_entries:
        defw cas_in_open, cas_in_close, cas_in_abandon, cas_in_char
        defw cas_in_direct, cas_return, cas_test_eof
        defw cas_out_open, cas_out_close, cas_out_abandon, cas_out_char
        defw cas_out_direct, cas_catalog

;;=============================================================================
;; Initialisation (KL INIT BACK): DE = lowest, HL = highest free address.
;; No memory is taken (the kernel takes 4 bytes below HL for the command
;; chain). Carry true = log our commands.
dos_init:
        push    de
        push    hl
        ;; a CPC reset does not reset the Next: close what we had open
        call    in_close_quiet
        call    out_abandon_quiet
        xor     a
        ld      (dos_user),a
        ;; keep the cassette entries for |TAPE, then build the far addresses
        ld      hl,CAS_JB
        ld      de,dos_tape_jb
        ld      bc,13*3
        ldir
        ;; in the RAM shim, per entry: RST 3 (FAR CALL) ; DEFW far ; RET ;
        ;; far: DEFW routine, DEFB 7. The jumpblock entries jump there.
        ld      hl,dos_entries
        ld      de,NX_DOS_FAR
        ld      b,13
_dos_init_1:
        ld      a,$df
        ld      (de),a
        inc     de
        push    hl
        ld      hl,3
        add     hl,de             ; the far address follows the RET
        ex      de,hl
        ld      (hl),e
        inc     hl
        ld      (hl),d
        inc     hl
        ld      (hl),$c9
        inc     hl
        ex      de,hl             ; DE = the far address
        pop     hl
        ld      a,(hl)            ; the routine (not LDI: B is the count)
        ld      (de),a
        inc     hl
        inc     de
        ld      a,(hl)
        ld      (de),a
        inc     hl
        inc     de
        ld      a,7
        ld      (de),a
        inc     de
        djnz    _dos_init_1
        call    cmd_disc
        call    dos_home
        pop     hl
        pop     de
        scf
        ret

;; Default folder: /LOCOBAS if there is one, else the folder NextZXOS
;; started us in (the .NEX's folder when run from the Browser). That folder
;; is remembered at the first start, so a CPC reset goes back to it too.
dos_home:
        ld      a,(dos_start_set)
        or      a
        jr      nz,_dos_home_1
        ld      a,F_GETCWD
        ld      (esx_fn),a
        ld      a,'*'
        ld      hl,dos_start_dir
        call    esx_call_buf
        jr      c,_dos_home_1
        ld      a,1
        ld      (dos_start_set),a
_dos_home_1:
        ld      hl,dos_home_dir
        call    dos_chdir
        ret     nc
        ld      a,(dos_start_set)
        or      a
        ret     z
        ld      hl,dos_start_dir
        jp      dos_chdir
dos_home_dir:   defb "/LOCOBAS",0

;;=============================================================================
;; |DISC |DISC.IN |DISC.OUT |TAPE |TAPE.IN |TAPE.OUT
;; Input = IN OPEN .. TEST EOF (7 entries) and CATALOG; output = OUT OPEN ..
;; OUT DIRECT (5 entries).
cmd_disc:
        call    cmd_disc_in
cmd_disc_out:
        ld      b,5
        ld      de,CAS_JB+7*3
        ld      hl,NX_DOS_FAR+7*7
        jr      dos_patch_far
cmd_disc_in:
        ld      b,7
        ld      de,CAS_JB
        ld      hl,NX_DOS_FAR
        call    dos_patch_far
        ld      b,1
        ld      de,CAS_JB+12*3
        ld      hl,NX_DOS_FAR+12*7
;; B jumpblock entries from DE: JP to the far call stubs at HL, HL+7 ...
dos_patch_far:
        ld      a,$c3
        ld      (de),a
        inc     de
        ld      a,l
        ld      (de),a
        inc     de
        ld      a,h
        ld      (de),a
        inc     de
        push    de
        ld      de,7
        add     hl,de
        pop     de
        djnz    dos_patch_far
        ret

cmd_tape:
        call    cmd_tape_in
cmd_tape_out:
        ld      hl,dos_tape_jb+7*3
        ld      de,CAS_JB+7*3
        ld      bc,5*3
        ldir
        ret
cmd_tape_in:
        ld      hl,dos_tape_jb
        ld      de,CAS_JB
        ld      bc,7*3
        ldir
        ld      hl,dos_tape_jb+12*3
        ld      bc,3
        ldir
        ret

;; |A |B |DRIVE: one SD card; accepted for compatibility
cmd_a:
cmd_b:
cmd_drive:
        ret
;; |USER,n: remembered (shown by |DIR), no effect on the files
cmd_user:
        or      a
        ret     z
        ld      a,(ix+0)
        and     $0f
        ld      (dos_user),a
        ret
;; |CPM
cmd_cpm:
        ld      hl,msg_nocpm
        jp      print_str

;;-----------------------------------------------------------------------------
;; |CD,"folder": change folder. |CD alone: show the current folder.
cmd_cd:
        or      a
        jr      nz,_cmd_cd_1
        ld      a,F_GETCWD
        ld      (esx_fn),a
        ld      a,'*'
        ld      hl,dos_path
        call    esx_call_buf
        ret     c
        ld      hl,dos_path
        call    print_str
        jp      print_crlf
_cmd_cd_1:
        call    param_string      ; -> dos_path, no checks
        ld      hl,dos_path
        call    dos_chdir
        ret     nc
        ld      hl,dos_path
        jp      report_not_found

;;-----------------------------------------------------------------------------
;; |DIR [,"pattern"]  and  CAS CATALOG (BASIC's CAT)
cmd_dir:
        ld      hl,dos_star
        or      a
        jr      z,_cmd_dir_1
        call    param_string
        ld      hl,dos_path
_cmd_dir_1:
        jp      dir_list

cas_catalog:
        call    in_close_quiet
        ld      hl,dos_star
        call    dir_list
        scf
        sbc     a,a               ; carry true...
        or      1                 ; ...zero false (A=1 keeps carry? no:)
        scf
        ret
dos_star:       defb "*.*",0

;; List the files matching the pattern at HL (in this ROM) in columns, AMSDOS
;; style, then the free space.
dir_list:
        ld      (dos_pattern_ptr),hl
        ld      hl,msg_drive
        call    print_str
        ld      a,(dos_user)
        ld      l,a
        ld      h,0
        ld      b,2
        call    print_dec16
        call    print_crlf
        call    print_crlf
        ;; entries per line: window width / 20, at least 1
        call    J_TXT_GET_WINDOW  ; H left, D right
        ld      a,d
        sub     h
        inc     a
        ld      b,0
_dir_list_w:
        inc     b
        sub     20
        jr      nc,_dir_list_w
        dec     b
        jr      nz,_dir_list_w2
        inc     b
_dir_list_w2:
        ld      a,b
        ld      (dos_cols),a
        ld      (dos_col),a
        ;; F_OPENDIR ".": short names, wildcard, no . and .. Not sorted by
        ;; NextZXOS: its sort takes memory from its page allocator, which does
        ;; not know that this program owns most of the Next's RAM (that hung
        ;; on a real Next). The entries are sorted here instead (dir_insert).
        xor     a
        ld      (dir_n),a
        ld      a,F_OPENDIR
        ld      (esx_fn),a
        ld      de,(dos_pattern_ptr)
        ld      hl,-$4000
        add     hl,de
        ex      de,hl             ; DE = pattern in the window
        ld      bc,$a020          ; B: filter + wildcards, short names; C: no dots
        ld      hl,dos_dot
        ld      a,'*'
        call    esx_call_buf
        jp      c,report_esx
        ld      (dos_dir_h),a
_dir_list_next:
        ld      a,F_READDIR
        ld      (esx_fn),a
        ld      de,(dos_pattern_ptr)
        ld      hl,-$4000
        add     hl,de
        ex      de,hl
        ld      hl,dos_dirent
        ld      a,(dos_dir_h)
        call    esx_call_buf
        jr      c,_dir_list_end
        or      a
        jr      z,_dir_list_end
        call    dir_pack
        call    dir_insert
        jr      _dir_list_next
_dir_list_end:
        ld      a,(dos_dir_h)
        call    dos_close
        ;; print them, in order
        ld      hl,dir_tab
        ld      a,(dir_n)
_dir_list_p:
        or      a
        jr      z,_dir_list_pe
        push    af
        push    hl
        call    dir_unpack
        call    dir_entry
        pop     hl
        ld      de,16
        add     hl,de
        pop     af
        dec     a
        jr      _dir_list_p
_dir_list_pe:
        ld      a,(dos_col)
        ld      hl,dos_cols
        cp      (hl)
        call    nz,print_crlf
        ;; free space: F_GETFREE -> BCDE 512-byte blocks
        ld      a,F_GETFREE
        ld      (esx_fn),a
        ld      a,'*'
        call    esx_call_buf
        ret     c
        srl     b
        rr      c
        rr      d
        rr      e
        ld      (dos_num),de
        ld      (dos_num+2),bc
        ld      b,1
        call    print_dec32
        ld      hl,msg_free
        jp      print_str
dos_dot:        defb ".",0

;; dos_dirent (attributes, "NAME.EXT", 0, time, date, size) -> dir_rec:
;; attributes, NAME padded to 8, EXT padded to 3 (the sort key), size
dir_pack:
        ld      hl,dir_rec+1
        ld      b,11
_dir_pack_0:
        ld      (hl),' '
        inc     hl
        djnz    _dir_pack_0
        ld      hl,dos_dirent
        ld      a,(hl)
        ld      (dir_rec),a
        inc     hl
        ld      de,dir_rec+1
        ld      b,8
_dir_pack_1:
        ld      a,(hl)
        or      a
        jr      z,_dir_pack_4
        inc     hl
        cp      '.'
        jr      z,_dir_pack_3
        ld      (de),a
        inc     de
        djnz    _dir_pack_1
_dir_pack_2:                      ; (a short name has no more than 8)
        ld      a,(hl)
        or      a
        jr      z,_dir_pack_4
        inc     hl
        cp      '.'
        jr      nz,_dir_pack_2
_dir_pack_3:
        ld      de,dir_rec+9
        ld      b,3
_dir_pack_3a:
        ld      a,(hl)
        or      a
        jr      z,_dir_pack_4
        inc     hl
        ld      (de),a
        inc     de
        djnz    _dir_pack_3a
_dir_pack_4:                      ; to the 0, then past time and date
        ld      a,(hl)
        inc     hl
        or      a
        jr      nz,_dir_pack_4
        ld      de,4
        add     hl,de
        ld      de,dir_rec+12
        ld      bc,4
        ldir
        ret

;; dir_rec into dir_tab (dir_n records of 16 bytes), sorted by name; a full
;; table drops the rest
dir_insert:
        ld      a,(dir_n)
        cp      DIR_MAX
        ret     nc
        ld      c,a               ; records left to compare
        ld      hl,dir_tab
_dir_insert_1:
        ld      a,c
        or      a
        jr      z,_dir_insert_2
        push    hl
        inc     hl
        ld      de,dir_rec+1
        call    cmp11
        pop     hl
        jr      z,_dir_insert_1n
        jr      nc,_dir_insert_2  ; this one comes after: insert here
_dir_insert_1n:
        ld      de,16
        add     hl,de
        dec     c
        jr      _dir_insert_1
_dir_insert_2:
        ;; move records HL..end up by 16 (C of them)
        push    hl
        ld      a,c
        or      a
        jr      z,_dir_insert_3
        ld      l,c
        ld      h,0
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        ld      b,h
        ld      c,l               ; bytes to move
        pop     hl
        push    hl
        add     hl,bc
        dec     hl                ; last byte
        ld      d,h
        ld      e,l
        push    bc
        ld      bc,16
        ex      de,hl
        add     hl,bc
        ex      de,hl
        pop     bc
        lddr
_dir_insert_3:
        pop     de
        ld      hl,dir_rec
        ld      bc,16
        ldir
        ld      hl,dir_n
        inc     (hl)
        ret

;; compare 11 bytes at HL with DE: Z equal, carry if (HL) is smaller
cmp11:
        ld      b,11
_cmp11_1:
        ld      a,(hl)
        ex      de,hl
        cp      (hl)
        ex      de,hl
        ret     nz
        inc     hl
        inc     de
        djnz    _cmp11_1
        ret

;; dir_tab record HL -> dos_dirent, as F_READDIR gave it
dir_unpack:
        push    hl
        ld      de,dos_dirent
        ldi                       ; attributes
        ld      b,8
_dir_unpack_1:
        ld      a,(hl)
        inc     hl
        cp      ' '
        jr      z,_dir_unpack_2
        ld      (de),a
        inc     de
_dir_unpack_2:
        djnz    _dir_unpack_1
        ld      a,(hl)
        cp      ' '
        jr      z,_dir_unpack_4
        ld      a,'.'
        ld      (de),a
        inc     de
        ld      b,3
_dir_unpack_3:
        ld      a,(hl)
        cp      ' '
        jr      z,_dir_unpack_4
        ld      (de),a
        inc     de
        inc     hl
        djnz    _dir_unpack_3
_dir_unpack_4:
        xor     a
        ld      b,5               ; the 0, time and date
_dir_unpack_5:
        ld      (de),a
        inc     de
        djnz    _dir_unpack_5
        pop     hl                ; the size: record + 12
        ld      bc,12
        add     hl,bc
        ld      bc,4
        ldir
        ret

;; One directory entry from dos_dirent: attributes, name, 0, time, date, size
dir_entry:
        ld      a,(dos_col)
        ld      hl,dos_cols
        cp      (hl)
        jr      nz,_dir_entry_1
        xor     a
        ld      (dos_col),a
_dir_entry_1:
        ld      hl,dos_dirent+1
        ld      b,8               ; name, padded to 8
_dir_entry_2:
        ld      a,(hl)
        or      a
        jr      z,_dir_entry_3
        cp      '.'
        jr      z,_dir_entry_3
        call    J_TXT_OUTPUT
        inc     hl
        djnz    _dir_entry_2
_dir_entry_3:
        inc     b
        dec     b
        call    nz,print_spaces
        ld      a,'.'
        call    J_TXT_OUTPUT
        ld      a,(hl)
        cp      '.'
        jr      nz,_dir_entry_4
        inc     hl
_dir_entry_4:
        ld      b,3
_dir_entry_5:
        ld      a,(hl)
        or      a
        jr      z,_dir_entry_6
        call    J_TXT_OUTPUT
        inc     hl
        djnz    _dir_entry_5
_dir_entry_6:
        inc     b
        dec     b
        call    nz,print_spaces
        ;; skip to the size: past the 0, time and date
_dir_entry_7:
        ld      a,(hl)
        inc     hl
        or      a
        jr      nz,_dir_entry_7
        inc     hl
        inc     hl
        inc     hl
        inc     hl
        ld      a,(dos_dirent)
        and     $10
        jr      z,_dir_entry_8
        ld      hl,msg_dirtag
        call    print_str
        jr      _dir_entry_9
_dir_entry_8:
        ;; K = (size + 1023) / 1024
        ld      de,dos_num
        ld      bc,4
        ldir
        ld      hl,(dos_num)
        ld      de,1023
        add     hl,de
        ld      (dos_num),hl
        ld      hl,(dos_num+2)
        ld      de,0
        adc     hl,de
        ld      (dos_num+2),hl
        ld      b,10
_dir_entry_k:
        ld      hl,dos_num+3
        srl     (hl)
        dec     hl
        rr      (hl)
        dec     hl
        rr      (hl)
        dec     hl
        rr      (hl)
        djnz    _dir_entry_k
        ld      b,5
        call    print_dec32
        ld      a,'K'
        call    J_TXT_OUTPUT
_dir_entry_9:
        ld      hl,dos_col
        inc     (hl)
        ld      a,(dos_cols)
        cp      (hl)
        jp      z,print_crlf
        ld      b,2               ; 18 characters + 2: 4 fit in 80 columns
        jp      print_spaces

;;-----------------------------------------------------------------------------
;; |ERA,"pattern": delete the matching files
cmd_era:
        or      a
        jp      z,report_badcmd
        call    param_string
        ld      hl,dos_path
        ld      (dos_pattern_ptr),hl
        xor     a
        ld      (dos_count),a
_cmd_era_1:
        ;; find the first match, close the directory, delete it, again
        ld      a,F_OPENDIR
        ld      (esx_fn),a
        ld      de,dos_path-$4000
        ld      bc,$a061          ; wildcards; no folders, no dots, short names
        ld      hl,dos_dot
        ld      a,'*'
        call    esx_call_buf
        jp      c,report_esx
        ld      (dos_dir_h),a
        ld      a,F_READDIR
        ld      (esx_fn),a
        ld      de,dos_path-$4000
        ld      hl,dos_dirent
        ld      a,(dos_dir_h)
        call    esx_call_buf
        push    af
        ld      a,(dos_dir_h)
        call    dos_close
        pop     af
        jr      c,_cmd_era_2
        or      a
        jr      z,_cmd_era_2
        ld      hl,dos_dirent+1
        call    dos_unlink
        jp      c,report_esx
        ld      hl,dos_count
        inc     (hl)
        jr      _cmd_era_1
_cmd_era_2:
        ld      a,(dos_count)
        or      a
        ret     nz
        ld      hl,dos_path
        jp      report_not_found

;;-----------------------------------------------------------------------------
;; |REN,"new","old"
cmd_ren:
        cp      2
        jp      nz,report_badcmd
        call    param_string      ; the last parameter: old name
        ld      hl,dos_path
        ld      de,dos_path2
        ld      bc,128
        ldir
        inc     ix
        inc     ix
        call    param_string      ; new name
        ld      hl,dos_path
        call    dos_exists
        jr      nc,_cmd_ren_1
        ld      hl,dos_path
        jp      report_exists
_cmd_ren_1:
        ld      hl,dos_path2
        ld      de,dos_path
        call    dos_rename
        ret     nc
        cp      ESX_ENOENT
        jp      nz,report_esx
        ld      hl,dos_path2
        jp      report_not_found

;; The RSX string parameter at IX -> dos_path, upper case, 0-terminated.
param_string:
        ld      l,(ix+0)
        ld      h,(ix+1)          ; string descriptor: length, address
        ld      b,(hl)
        inc     hl
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a
        ld      de,dos_path
        ld      a,b
        or      a
        jr      z,_param_string_2
        cp      127
        jr      c,_param_string_1
        ld      b,127
_param_string_1:
        ld      a,(hl)
        call    to_upper
        ld      (de),a
        inc     hl
        inc     de
        djnz    _param_string_1
_param_string_2:
        xor     a
        ld      (de),a
        ret

;;=============================================================================
;; CAS IN OPEN: B = name length, HL = name, DE = 2K buffer (not used: the
;; buffer is here). Out: carry true, zero false, HL = header, DE = data
;; location, BC = logical length, A = file type. Or carry false and A = error
;; (zero false: a file is already open; zero true: anything else).
cas_in_open:
        ld      a,(dos_in_h)
        or      a
        jp      nz,ret_notopen
        call    name_parse
        jp      nc,ret_badcmd
        ;; the name as given; with no type, then NAME.BAS and NAME.BIN
        ld      hl,nm_ext
        call    in_try
        jr      c,_cas_in_open_ok
        ld      hl,nm_hasdot
        inc     (hl)
        dec     (hl)
        jr      nz,_cas_in_open_nf
        ld      hl,ext_bas
        call    in_try
        jr      c,_cas_in_open_ok
        ld      hl,ext_bin
        call    in_try
        jr      c,_cas_in_open_ok
        push    af
        ld      hl,nm_ext
        call    name_make         ; the message names NAME as given
        pop     af
_cas_in_open_nf:
        cp      ESX_ENOENT
        jp      nz,ret_esx
        ld      hl,nm_full
        call    report_not_found
        jp      ret_err
_cas_in_open_ok:
        ld      (dos_in_h),a
        ;; header? read the first record and check its checksum
        ld      hl,dos_hdr
        ld      bc,128
        call    dos_read
        jp      c,ret_esx_in
        ld      a,b
        or      a
        jr      nz,_cas_in_open_3
        ld      a,c
        cp      128
        jr      nz,_cas_in_open_3
        call    hdr_sum
        ld      a,(dos_hdr+67)
        cp      l
        jr      nz,_cas_in_open_3
        ld      a,(dos_hdr+68)
        cp      h
        jr      nz,_cas_in_open_3
        ld      hl,(dos_hdr+64)   ; 24-bit length
        ld      (dos_in_left),hl
        ld      a,(dos_hdr+66)
        ld      (dos_in_left+2),a
        jr      _cas_in_open_4
_cas_in_open_3:
        ;; no header: a made-up ASCII one, read from the start up to the end
        call    hdr_fake
        ld      a,(dos_in_h)
        call    dos_seek0
        ld      hl,$ffff
        ld      (dos_in_left),hl
        ld      a,$ff
        ld      (dos_in_left+2),a
_cas_in_open_4:
        ld      hl,dos_hdr
        ld      de,IN_HEADER
        ld      bc,64
        ldir
        ld      a,1
        ld      (dos_in_state),a
        xor     a
        ld      (dos_in_ret),a
        ld      hl,0
        ld      (dos_in_pos),hl
        ld      (dos_in_len),hl
        ld      hl,IN_HEADER
        ld      de,(IN_HEADER+21)
        ld      bc,(IN_HEADER+24)
        ld      a,(IN_HEADER+18)
        jp      ret_ok_a

;; open nm_base + extension HL for reading. Carry true: A = handle.
in_try:
        call    name_make
        ld      hl,nm_full
        ld      b,$01             ; read, existing file
        call    dos_open
        ccf
        ret

;; header checksum: HL = sum of dos_hdr bytes 0-66
hdr_sum:
        ld      hl,0
        ld      de,dos_hdr
        ld      b,67
_hdr_sum_1:
        ld      a,(de)
        add     a,l
        ld      l,a
        jr      nc,_hdr_sum_2
        inc     h
_hdr_sum_2:
        inc     de
        djnz    _hdr_sum_1
        ret

;; dos_hdr = a header for the parsed name: user, name, type; type ASCII,
;; first block &FF, everything else 0
hdr_fake:
        ld      hl,dos_hdr
        ld      b,128
        xor     a
_hdr_fake_1:
        ld      (hl),a
        inc     hl
        djnz    _hdr_fake_1
        ld      a,(dos_user)
        ld      (dos_hdr),a
        ld      hl,nm_name83
        ld      de,dos_hdr+1
        ld      bc,11
        ldir
        ld      a,T_ASCII
        ld      (dos_hdr+18),a
        ld      a,$ff
        ld      (dos_hdr+23),a
        ret

;;-----------------------------------------------------------------------------
;; CAS IN CLOSE
cas_in_close:
        ld      a,(dos_in_h)
        or      a
        jp      z,ret_notopen
        call    in_close_quiet
        jp      ret_ok
;; CAS IN ABANDON
cas_in_abandon:
in_close_quiet:
        ld      a,(dos_in_h)
        or      a
        ret     z
        call    dos_close
        xor     a
        ld      (dos_in_h),a
        ld      (dos_in_state),a
        ret

;;-----------------------------------------------------------------------------
;; CAS IN CHAR: carry true, zero false, A = byte. End of file: carry false,
;; zero false, A = &1A (soft: a &1A byte; reading may go on) or &0F (hard).
cas_in_char:
        push    hl
        push    de
        push    bc
        call    in_check_char
        jr      nc,_cas_in_char_x
        ld      a,(dos_in_ret)
        or      a
        jr      z,_cas_in_char_1
        xor     a
        ld      (dos_in_ret),a
        ld      a,(dos_in_last)
        jr      _cas_in_char_ok
_cas_in_char_1:
        call    in_peek
        jr      nc,_cas_in_char_x
        ld      hl,(dos_in_pos)
        inc     hl
        ld      (dos_in_pos),hl
        ld      (dos_in_last),a
        cp      E_SOFTEOF
        jr      nz,_cas_in_char_ok
        or      a                 ; carry false, zero false, A = &1A
        jr      _cas_in_char_x
_cas_in_char_ok:
        pop     bc
        pop     de
        pop     hl
        jp      ret_ok_a
_cas_in_char_x:
        pop     bc
        pop     de
        pop     hl
        ret

;; CAS TEST EOF: carry true if not at the end
cas_test_eof:
        push    hl
        push    de
        push    bc
        call    in_check_char
        jr      nc,_cas_in_char_x
        ld      a,(dos_in_ret)
        or      a
        jr      nz,_cas_test_eof_ok
        call    in_peek
        jr      nc,_cas_in_char_x
        cp      E_SOFTEOF
        jr      nz,_cas_test_eof_ok
        or      a
        jr      _cas_in_char_x
_cas_test_eof_ok:
        pop     bc
        pop     de
        pop     hl
        jp      ret_ok

;; the input file must be open and not read directly; it is now in character
;; mode. Carry false with the error if not.
in_check_char:
        ld      a,(dos_in_h)
        or      a
        jp      z,ret_notopen
        ld      a,(dos_in_state)
        cp      3
        jp      z,ret_notopen
        ld      a,2
        ld      (dos_in_state),a
        scf
        ret

;; next byte without taking it: carry true, A = byte; at the end carry false,
;; zero false, A = &0F (or an error)
in_peek:
        ld      hl,(dos_in_pos)
        ld      de,(dos_in_len)
        or      a
        sbc     hl,de
        jr      c,_in_peek_2
        ;; refill: up to 2K, no more than what is left of the file
        ld      hl,(dos_in_left)
        ld      a,(dos_in_left+2)
        or      a
        ld      bc,BUF_SIZE
        jr      nz,_in_peek_1
        ld      a,h
        cp      HIGH BUF_SIZE
        jr      nc,_in_peek_1
        ld      b,h
        ld      c,l
_in_peek_1:
        ld      a,b
        or      c
        jr      z,_in_peek_eof
        ld      a,(dos_in_h)
        ld      hl,dos_ibuf
        call    dos_read
        jp      c,ret_esx
        ld      a,b
        or      c
        jr      z,_in_peek_eof
        ld      (dos_in_len),bc
        ld      hl,0
        ld      (dos_in_pos),hl
        ld      hl,(dos_in_left)
        or      a
        sbc     hl,bc
        ld      (dos_in_left),hl
        jr      nc,_in_peek_2
        ld      hl,dos_in_left+2
        dec     (hl)
_in_peek_2:
        ld      hl,(dos_in_pos)
        ld      de,dos_ibuf
        add     hl,de
        ld      a,(hl)
        scf
        ret
_in_peek_eof:
        ld      a,E_EOF
        or      a
        ret

;; CAS RETURN: the last byte read is read again. All registers kept.
cas_return:
        push    af
        ld      a,1
        ld      (dos_in_ret),a
        pop     af
        ret

;;-----------------------------------------------------------------------------
;; CAS IN DIRECT: HL = where to put the file. Out: carry true, zero false,
;; HL = entry address.
cas_in_direct:
        ld      a,(dos_in_h)
        or      a
        jp      z,ret_notopen
        ld      a,(dos_in_state)
        dec     a
        jp      nz,ret_notopen
        ld      a,3
        ld      (dos_in_state),a
        ex      de,hl             ; DE = CPC address
_cas_in_direct_1:
        ;; chunk: to the end of the 16K block, no more than what is left
        call    chunk_size        ; BC
        ld      hl,(dos_in_left)
        ld      a,(dos_in_left+2)
        or      a
        jr      nz,_cas_in_direct_2
        push    hl
        sbc     hl,bc
        pop     hl
        jr      nc,_cas_in_direct_2
        ld      b,h
        ld      c,l
_cas_in_direct_2:
        ld      a,b
        or      c
        jr      z,_cas_in_direct_end
        push    bc
        push    de
        ld      a,(dos_in_h)
        ld      hl,F_READ
        call    dos_xfer_cpc
        pop     de
        pop     hl                ; asked for
        jp      c,ret_esx
        ex      de,hl
        add     hl,bc             ; next address
        ex      de,hl
        push    hl
        ld      hl,(dos_in_left)
        or      a
        sbc     hl,bc
        ld      (dos_in_left),hl
        jr      nc,_cas_in_direct_3
        ld      hl,dos_in_left+2
        dec     (hl)
_cas_in_direct_3:
        pop     hl
        or      a
        sbc     hl,bc             ; got less than asked: end of file
        jr      z,_cas_in_direct_1
_cas_in_direct_end:
        call    dos_redraw
        ld      hl,(IN_HEADER+26)
        jp      ret_ok

;; The file may have gone into screen memory, which the firmware's drawing
;; hooks did not see: ask the driver for a full Layer 2 redraw at the next
;; frame (its drv_pending, reached by mapping the driver page into slot 4).
dos_redraw:
        ld      a,i
        di
        push    af
        nextreg NR_MMU0+4,NX_PG_DRV
        ld      a,1
        ld      (drv_pending - $2000 + $8000),a
        ld      a,(nx_blk_pg+2)
        nextreg NR_MMU0+4,a
        pop     af
        ret     po
        ei
        ret

;; BC = bytes from CPC address DE to the end of its 16K block
chunk_size:
        ld      a,d
        and     $3f
        ld      b,a
        ld      c,e
        ld      hl,$4000
        or      a
        sbc     hl,bc
        ld      b,h
        ld      c,l
        ret

;;=============================================================================
;; CAS OUT OPEN: B = name length, HL = name, DE = 2K buffer (not used).
;; Out: carry true, zero false, HL = the header to fill in (type, logical
;; length, entry address). Written as NAME.$$$ until CAS OUT CLOSE.
cas_out_open:
        ld      a,(dos_out_h)
        or      a
        jp      nz,ret_notopen
        call    name_parse
        jp      nc,ret_badcmd
        ld      hl,nm_ext             ; keep the name: CAS OUT CLOSE needs it
        ld      de,nm_out_ext
        ld      bc,4
        ldir
        ld      hl,nm_base
        ld      de,nm_out_base
        ld      bc,NM_BASE_LEN
        ldir
        ld      a,(nm_hasdot)
        ld      (nm_out_hasdot),a
        ld      hl,ext_tmp
        call    name_make
        ld      hl,nm_full
        ld      b,$0e             ; write, create (delete an old one)
        call    dos_open
        jp      c,ret_esx
        ld      (dos_out_h),a
        call    hdr_fake
        ld      hl,dos_hdr
        ld      de,OUT_HEADER
        ld      bc,64
        ldir
        ld      a,1
        ld      (dos_out_state),a
        xor     a
        ld      (dos_out_hdr),a
        ld      hl,0
        ld      (dos_out_pos),hl
        ld      (dos_out_count),hl
        ld      (dos_out_count+2),a
        ld      hl,OUT_HEADER
        jp      ret_ok

;; CAS OUT CHAR: A = byte
cas_out_char:
        push    hl
        push    de
        push    bc
        ld      c,a
        ld      a,(dos_out_h)
        or      a
        jr      z,_cas_out_char_no
        ld      a,(dos_out_state)
        cp      3
        jr      z,_cas_out_char_no
        cp      1
        jr      nz,_cas_out_char_1
        ld      a,2
        ld      (dos_out_state),a
        ;; not ASCII: the header goes first, written again at the close
        ld      a,(OUT_HEADER+18)
        cp      T_ASCII
        jr      z,_cas_out_char_1
        ld      a,1
        ld      (dos_out_hdr),a
        push    bc
        ld      hl,dos_hdr
        ld      bc,128
        ld      a,(dos_out_h)
        call    dos_write
        pop     bc
        jr      c,_cas_out_char_err
_cas_out_char_1:
        ld      hl,(dos_out_pos)
        ld      de,dos_obuf
        add     hl,de
        ld      (hl),c
        ld      hl,(dos_out_pos)
        inc     hl
        ld      (dos_out_pos),hl
        ld      hl,(dos_out_count)
        inc     hl
        ld      (dos_out_count),hl
        ld      a,h
        or      l
        jr      nz,_cas_out_char_2
        ld      hl,dos_out_count+2
        inc     (hl)
_cas_out_char_2:
        ld      a,(dos_out_pos+1)
        cp      HIGH BUF_SIZE
        jr      nz,_cas_out_char_3
        call    out_flush
        jr      c,_cas_out_char_err
_cas_out_char_3:
        pop     bc
        pop     de
        pop     hl
        jp      ret_ok
_cas_out_char_no:
        pop     bc
        pop     de
        pop     hl
        jp      ret_notopen
_cas_out_char_err:
        pop     bc
        pop     de
        pop     hl
        jp      ret_esx_out

;; write the output buffer. Carry true: esxDOS error A.
out_flush:
        ld      bc,(dos_out_pos)
        ld      a,b
        or      c
        ret     z
        ld      hl,dos_obuf
        ld      a,(dos_out_h)
        call    dos_write
        ret     c
        ld      hl,0
        ld      (dos_out_pos),hl
        or      a
        ret

;; CAS OUT DIRECT: HL = data, DE = length, BC = entry address, A = type
cas_out_direct:
        push    af
        ld      a,(dos_out_h)
        or      a
        jr      z,_cas_out_direct_no
        ld      a,(dos_out_state)
        dec     a
        jr      nz,_cas_out_direct_no
        pop     af
        ld      (OUT_HEADER+18),a
        ld      (OUT_HEADER+19),de
        ld      (OUT_HEADER+21),hl
        ld      (OUT_HEADER+24),de
        ld      (OUT_HEADER+26),bc
        ld      (dos_out_count),de
        xor     a
        ld      (dos_out_count+2),a
        ld      a,3
        ld      (dos_out_state),a
        push    hl
        push    de
        call    out_hdr_ext
        call    hdr_build
        ld      hl,dos_hdr
        ld      bc,128
        ld      a,(dos_out_h)
        call    dos_write
        pop     hl                ; length
        pop     de                ; CPC address
        jp      c,ret_esx_out
        ld      a,1
        ld      (dos_out_hdr),a
_cas_out_direct_1:
        ld      a,h
        or      l
        jp      z,ret_ok
        push    hl
        call    chunk_size
        pop     hl
        push    hl
        or      a
        sbc     hl,bc
        pop     hl
        jr      nc,_cas_out_direct_2
        ld      b,h
        ld      c,l
_cas_out_direct_2:
        push    hl
        push    de
        push    bc
        ld      a,(dos_out_h)
        ld      hl,F_WRITE
        call    dos_xfer_cpc
        pop     bc
        pop     de
        pop     hl
        jp      c,ret_esx_out
        or      a
        sbc     hl,bc
        ex      de,hl
        add     hl,bc
        ex      de,hl
        jr      _cas_out_direct_1
_cas_out_direct_no:
        pop     af
        jp      ret_notopen

;; No type given in the name: the header gets the one CAS OUT CLOSE will give
;; the file (BAS, BIN or none), as AMSDOS's does
out_hdr_ext:
        ld      a,(nm_out_hasdot)
        or      a
        ret     nz
        call    out_type_ext
        ld      de,OUT_HEADER+9
        ld      b,3
_out_hdr_ext_1:
        ld      a,(hl)
        or      a
        jr      z,_out_hdr_ext_2
        ld      (de),a
        inc     hl
        inc     de
        djnz    _out_hdr_ext_1
        ret
_out_hdr_ext_2:
        ld      a,' '
        ld      (de),a
        inc     de
        djnz    _out_hdr_ext_2
        ret

;; HL = the type for a file of header type (OUT_HEADER+18) given without one
out_type_ext:
        ld      hl,ext_bas
        ld      a,(OUT_HEADER+18)
        and     $0e
        ret     z
        ld      hl,ext_bin
        cp      2
        ret     z
        ld      hl,ext_none
        ret

;; dos_hdr = OUT_HEADER's 64 bytes, the 24-bit length, the checksum
hdr_build:
        ld      hl,dos_hdr
        ld      b,128
        xor     a
_hdr_build_1:
        ld      (hl),a
        inc     hl
        djnz    _hdr_build_1
        ld      hl,OUT_HEADER
        ld      de,dos_hdr
        ld      bc,64
        ldir
        ld      hl,(dos_out_count)
        ld      (dos_hdr+64),hl
        ld      a,(dos_out_count+2)
        ld      (dos_hdr+66),a
        call    hdr_sum
        ld      (dos_hdr+67),hl
        ret

;; CAS OUT CLOSE: NAME.$$$ becomes the file; an old file of that name
;; becomes NAME.BAK. No type given: .BAS for BASIC, .BIN for binary.
cas_out_close:
        ld      a,(dos_out_h)
        or      a
        jp      z,ret_notopen
        ld      a,(dos_out_state)
        dec     a
        jr      nz,_cas_out_close_1
        call    out_abandon_quiet ; nothing written: no file
        jp      ret_ok
_cas_out_close_1:
        call    out_flush
        jp      c,ret_esx_out
        ld      a,(dos_out_hdr)
        or      a
        jr      nz,_cas_out_close_2
        ;; ASCII: a &1A soft end of file unless the length is whole records
        ld      a,(dos_out_count)
        and     $7f
        jr      z,_cas_out_close_3
        ld      a,E_SOFTEOF
        ld      (dos_obuf),a
        ld      hl,dos_obuf
        ld      bc,1
        ld      a,(dos_out_h)
        call    dos_write
        jp      c,ret_esx_out
        jr      _cas_out_close_3
_cas_out_close_2:
        ld      a,(dos_out_state)
        cp      3
        jr      z,_cas_out_close_3
        ;; written with CAS OUT CHAR: the header again, with the length
        ld      hl,(OUT_HEADER+24)
        ld      a,h
        or      l
        jr      nz,_cas_out_close_2a
        ld      hl,(dos_out_count)
        ld      (OUT_HEADER+24),hl
_cas_out_close_2a:
        ld      hl,(dos_out_count)
        ld      (OUT_HEADER+19),hl
        call    out_hdr_ext
        call    hdr_build
        ld      a,(dos_out_h)
        call    dos_seek0
        ld      hl,dos_hdr
        ld      bc,128
        ld      a,(dos_out_h)
        call    dos_write
        jp      c,ret_esx_out
_cas_out_close_3:
        ld      a,(dos_out_h)
        call    dos_close
        xor     a
        ld      (dos_out_h),a
        ld      (dos_out_state),a
        ;; the names: NAME.$$$ -> nm_full, old -> NAME.BAK
        ld      hl,nm_out_base
        ld      de,nm_base
        ld      bc,NM_BASE_LEN
        ldir
        ld      hl,ext_tmp
        call    name_make
        ld      hl,nm_full
        ld      de,dos_path2
        ld      bc,NM_FULL_LEN
        ldir
        ld      hl,ext_bak
        call    name_make
        ld      hl,nm_full
        call    dos_unlink
        ld      hl,nm_out_ext
        ld      a,(nm_out_hasdot)
        or      a
        call    z,out_type_ext
        call    name_make
        ld      hl,nm_full
        ld      de,dos_path
        ld      bc,NM_FULL_LEN
        ldir
        ld      hl,ext_bak
        call    name_make
        ld      hl,dos_path       ; old file -> .BAK (if there is one)
        ld      de,nm_full
        call    dos_rename
        ld      hl,dos_path2      ; NAME.$$$ -> the name
        ld      de,dos_path
        call    dos_rename
        jp      c,ret_esx
        jp      ret_ok

;; CAS OUT ABANDON
cas_out_abandon:
out_abandon_quiet:
        ld      a,(dos_out_h)
        or      a
        ret     z
        call    dos_close
        xor     a
        ld      (dos_out_h),a
        ld      (dos_out_state),a
        ld      hl,nm_out_base
        ld      de,nm_base
        ld      bc,NM_BASE_LEN
        ldir
        ld      hl,ext_tmp
        call    name_make
        ld      hl,nm_full
        jp      dos_unlink

;;=============================================================================
;; Returns to the firmware's callers
ret_ok:
        ld      a,1
ret_ok_a:
        push    hl
        ld      h,a
        ld      a,1
        or      a                 ; zero false
        ld      a,h
        pop     hl
        scf
        ret
ret_notopen:
        ld      a,E_NOTOPEN
        or      a                 ; carry false, zero false
        ret
ret_badcmd:
        call    report_badcmd
ret_err:                          ; A = error: carry false, zero true
        cp      a
        ret
;; esxDOS error A: report it, return the AMSDOS error. The _in/_out forms
;; also abandon the file.
ret_esx_in:
        push    af
        call    in_close_quiet
        pop     af
        jr      ret_esx
ret_esx_out:
        push    af
        call    out_abandon_quiet
        pop     af
ret_esx:
        call    report_esx
        jr      ret_err

;; Messages. Each returns A = AMSDOS error number with bit 7 set (reported).
report_badcmd:
        ld      hl,msg_badcmd
        call    print_str
        ld      a,E_BADCMD+$80
        ret
report_not_found:                 ; HL = name
        call    print_str
        ld      hl,msg_notfound
        call    print_str
        ld      a,E_NOTFOUND+$80
        ret
report_exists:
        call    print_str
        ld      hl,msg_exists
        call    print_str
        ld      a,E_EXISTS+$80
        ret
;; esxDOS error A
report_esx:
        cp      ESX_ENOENT
        ld      hl,nm_full
        jr      z,report_not_found
        cp      ESX_EEXIST
        jr      z,report_exists
        cp      ESX_ENOSPC
        jr      z,_report_esx_full
        cp      24                ; read only
        jr      z,_report_esx_ro
        cp      8                 ; access denied
        jr      z,_report_esx_ro
        push    af
        ld      hl,msg_sderr
        call    print_str
        pop     af
        ld      l,a
        ld      h,0
        ld      b,1
        call    print_dec16
        call    print_crlf
        ld      a,E_SD+$80
        ret
_report_esx_full:
        ld      hl,msg_full
        call    print_str
        ld      a,E_DISCFULL+$80
        ret
_report_esx_ro:
        call    print_str
        ld      hl,msg_ro
        call    print_str
        ld      a,E_READONLY+$80
        ret

msg_badcmd:     defb "Bad command",13,10,0
msg_notfound:   defb " not found",13,10,0
msg_exists:     defb " already exists",13,10,0
msg_full:       defb "Drive A: disc full",13,10,0
msg_ro:         defb " is read only",13,10,0
msg_sderr:      defb "SD card error ",0
msg_nocpm:      defb "No CP/M on the Next",13,10,0
msg_drive:      defb "Drive A: user ",0
msg_free:       defb "K free",13,10,0
msg_dirtag:     defb "  DIR",0

;;=============================================================================
;; File names
;;
;; name_parse: B = length, HL = name (CPC memory). [user][drive]: is dropped;
;; the name is upper-cased; a folder part (with / or \) is kept as it is; the
;; name itself must be at most 8 characters and the type 3.
;; Out: carry true if good: nm_base (folder and name), nm_ext, nm_hasdot,
;; nm_name83 (11 bytes, space-padded, for headers).
NM_BASE_LEN     EQU 128
NM_FULL_LEN     EQU 133
name_parse:
        ld      de,nm_raw
        ld      c,0               ; characters kept
        ld      a,b
        or      a
        jr      z,_name_parse_2
_name_parse_1:
        ld      a,(hl)
        inc     hl
        and     $7f
        cp      ' '+1
        jr      c,_name_parse_1n  ; spaces and controls dropped
        call    to_upper
        ld      (de),a
        inc     de
        inc     c
        ld      a,c
        cp      NM_BASE_LEN-1
        jp      nc,_name_bad
_name_parse_1n:
        djnz    _name_parse_1
_name_parse_2:
        xor     a
        ld      (de),a
        ;; [user][drive]: prefix: digits then A or B, then ':'
        ld      hl,nm_raw
        ld      de,nm_raw
_name_parse_3:
        ld      a,(de)
        or      a
        jr      z,_name_parse_5
        inc     de
        cp      ':'
        jr      nz,_name_parse_3
        ;; check the prefix HL..DE-2
        push    de
        dec     de
_name_parse_4:
        ld      a,l
        cp      e
        jr      nz,_name_parse_4a
        ld      a,h
        cp      d
        jr      z,_name_parse_4b
_name_parse_4a:
        ld      a,(hl)
        inc     hl
        cp      '0'
        jr      c,_name_parse_4x
        cp      '9'+1
        jr      c,_name_parse_4
        cp      'A'
        jr      z,_name_parse_4
        cp      'B'
        jr      z,_name_parse_4
_name_parse_4x:
        pop     de
        jp      _name_bad
_name_parse_4b:
        pop     hl                ; the name starts after the ':'
_name_parse_5:
        ;; HL = name with folder. Copy to nm_base; find the last / or \.
        ld      de,nm_base
        ld      (nm_file),de
        xor     a
        ld      (nm_hasdot),a
_name_parse_6:
        ld      a,(hl)
        ld      (de),a
        or      a
        jr      z,_name_parse_8
        inc     hl
        inc     de
        cp      '/'
        jr      z,_name_parse_7
        cp      '\'
        jr      nz,_name_parse_6
_name_parse_7:
        ld      (nm_file),de
        jr      _name_parse_6
_name_parse_8:
        ;; nm_file: name[.ext] -> check, split at '.'
        ld      hl,nm_name83
        ld      b,11
_name_parse_9:
        ld      (hl),' '
        inc     hl
        djnz    _name_parse_9
        xor     a
        ld      (nm_ext),a
        ld      hl,(nm_file)
        ld      de,nm_name83
        ld      b,9               ; up to 8
_name_parse_10:
        ld      a,(hl)
        or      a
        jr      z,_name_parse_12
        cp      '.'
        jr      z,_name_parse_11
        call    name_char_ok
        jr      nc,_name_bad
        dec     b
        jr      z,_name_bad
        ld      (de),a
        inc     de
        inc     hl
        jr      _name_parse_10
_name_parse_11:
        ld      a,b
        cp      9
        jr      z,_name_bad       ; no name before the '.'
        ld      (hl),0            ; nm_base ends before the '.'
        inc     hl
        ld      a,1
        ld      (nm_hasdot),a
        ld      de,nm_ext
        ld      b,4               ; up to 3
_name_parse_11a:
        ld      a,(hl)
        or      a
        jr      z,_name_parse_11b
        call    name_char_ok
        jr      nc,_name_bad
        dec     b
        jr      z,_name_bad
        ld      (de),a
        inc     de
        inc     hl
        jr      _name_parse_11a
_name_parse_11b:
        xor     a
        ld      (de),a
        ld      hl,nm_ext
        ld      de,nm_name83+8
_name_parse_11c:
        ld      a,(hl)
        or      a
        jr      z,_name_parse_12
        ld      (de),a
        inc     hl
        inc     de
        jr      _name_parse_11c
_name_parse_12:
        ld      a,(nm_name83)
        cp      ' '
        jr      z,_name_bad       ; empty name
        scf
        ret
_name_bad:
        or      a
        ret

;; carry true if A may be in a file name
name_char_ok:
        push    hl
        push    bc
        ld      hl,name_bad_chars
        ld      b,name_bad_chars_end - name_bad_chars
_name_char_ok_1:
        cp      (hl)
        jr      z,_name_char_ok_2
        inc     hl
        djnz    _name_char_ok_1
        pop     bc
        pop     hl
        scf
        ret
_name_char_ok_2:
        pop     bc
        pop     hl
        or      a
        ret
name_bad_chars: defb '*?,;:<>=[]|"/\.'
name_bad_chars_end:

;; nm_full = nm_base + "." + extension at HL (none if it is empty)
name_make:
        push    hl
        ld      hl,nm_base
        ld      de,nm_full
_name_make_1:
        ld      a,(hl)
        or      a
        jr      z,_name_make_2
        ld      (de),a
        inc     hl
        inc     de
        jr      _name_make_1
_name_make_2:
        pop     hl
        ld      a,(hl)
        or      a
        jr      z,_name_make_4
        ld      a,'.'
        ld      (de),a
        inc     de
_name_make_3:
        ld      a,(hl)
        ld      (de),a
        or      a
        ret     z
        inc     hl
        inc     de
        jr      _name_make_3
_name_make_4:
        ld      (de),a
        ret

ext_none:       defb 0
ext_bas:        defb "BAS",0
ext_bin:        defb "BIN",0
ext_bak:        defb "BAK",0
ext_tmp:        defb "$$$",0

to_upper:
        cp      'a'
        ret     c
        cp      'z'+1
        ret     nc
        sub     $20
        ret

;;=============================================================================
;; Printing (through the firmware's TXT OUTPUT)
print_str:
        ld      a,(hl)
        or      a
        ret     z
        call    J_TXT_OUTPUT
        inc     hl
        jr      print_str
print_crlf:
        ld      a,13
        call    J_TXT_OUTPUT
        ld      a,10
        jp      J_TXT_OUTPUT
print_spaces:                     ; B spaces
        ld      a,' '
        call    J_TXT_OUTPUT
        djnz    print_spaces
        ret
;; HL in decimal, at least B characters wide
print_dec16:
        ld      (dos_num),hl
        ld      hl,0
        ld      (dos_num+2),hl
;; dos_num (32 bits) in decimal, at least B characters wide
print_dec32:
        ld      c,0               ; digits
_print_dec32_1:
        ;; dos_num /= 10, remainder -> stack
        push    bc
        ld      hl,dos_num+3
        ld      b,4
        xor     a
_print_dec32_2:
        ld      e,(hl)
        ld      c,8
_print_dec32_3:
        sla     e
        rla
        cp      10
        jr      c,_print_dec32_4
        sub     10
        inc     e
_print_dec32_4:
        dec     c
        jr      nz,_print_dec32_3
        ld      (hl),e
        dec     hl
        djnz    _print_dec32_2
        pop     bc
        add     a,'0'
        push    af
        inc     c
        ld      hl,(dos_num)
        ld      a,h
        or      l
        ld      hl,(dos_num+2)
        or      h
        or      l
        jr      nz,_print_dec32_1
        ld      a,b
        sub     c
        jr      c,_print_dec32_5
        jr      z,_print_dec32_5
        ld      b,a
        call    print_spaces
_print_dec32_5:
        pop     af
        call    J_TXT_OUTPUT
        dec     c
        jr      nz,_print_dec32_5
        ret

;;=============================================================================
;; esxDOS file calls. The names and buffers given in HL are in this ROM
;; ($C000-$FFFF); esx_call sees them through the window at $8000-$BFFF.

;; HL = name; B = mode. Carry false: A = handle; carry true: A = error.
dos_open:
        ld      a,F_OPEN
        ld      (esx_fn),a
        ld      a,'*'
        jr      esx_call_buf
;; A = handle
dos_close:
        push    af
        ld      a,F_CLOSE
        ld      (esx_fn),a
        pop     af
        jr      esx_call_buf
;; A = handle: back to the start
dos_seek0:
        push    af
        ld      a,F_SEEK
        ld      (esx_fn),a
        pop     af
        ld      bc,0
        ld      de,0
        ld      hl,0              ; IXL = 0: from the start
        jr      esx_call_nowin
;; A = handle, HL = buffer, BC = count. Out: BC = bytes done.
dos_read:
        push    af
        ld      a,F_READ
        ld      (esx_fn),a
        pop     af
        jr      esx_call_buf
dos_write:
        push    af
        ld      a,F_WRITE
        ld      (esx_fn),a
        pop     af
        jr      esx_call_buf
;; HL = name
dos_unlink:
        ld      a,F_UNLINK
        ld      (esx_fn),a
        ld      a,'*'
        jr      esx_call_buf
dos_chdir:
        ld      a,F_CHDIR
        ld      (esx_fn),a
        ld      a,'*'
        jr      esx_call_buf
;; HL = old name, DE = new name
dos_rename:
        push    hl
        ld      hl,-$4000
        add     hl,de
        ex      de,hl
        pop     hl
        ld      a,F_RENAME
        ld      (esx_fn),a
        ld      a,'*'
        jr      esx_call_buf
;; HL = name: carry true if there is such a file or folder
dos_exists:
        ld      b,$01
        call    dos_open
        ccf
        ret     nc
        call    dos_close
        scf
        ret

;; F_READ (HL = F_READ) or F_WRITE (HL = F_WRITE) of BC bytes (no more than
;; to the end of the 16K block) at CPC address DE, A = handle. The window is
;; the CPC RAM block's pages, so this works under the ROMs and for the screen.
dos_xfer_cpc:
        ld      h,a
        ld      a,l
        ld      (esx_fn),a
        ld      a,d
        rlca
        rlca
        and     3
        push    hl
        ld      hl,nx_blk_pg
        add     a,l
        ld      l,a
        jr      nc,_dos_xfer_cpc_1
        inc     h
_dos_xfer_cpc_1:
        ld      a,(hl)
        ld      (esx_img_win - esx_stub + esx_image),a
        pop     hl
        ld      a,d
        and     $3f
        or      $80
        ld      l,e
        ld      e,h               ; handle
        ld      h,a               ; HL = $8000 + offset in the block
        ld      a,e
        jr      esx_call_win

;; esx_call_buf: HL (and DE where the call takes a second name) point into
;; this ROM. esx_call_nowin: no pointers.
esx_call_buf:
        push    af
        ld      a,NX_PG_DOS
        ld      (esx_img_win - esx_stub + esx_image),a
        push    de
        ld      de,-$4000
        add     hl,de
        pop     de
        pop     af
        jr      esx_call_win
esx_call_nowin:
        push    af
        xor     a
        ld      (esx_img_win - esx_stub + esx_image),a
        pop     af
;;-----------------------------------------------------------------------------
;; esx_call: RST $08 function (esx_fn) with A, BC, DE as given, IX = HL.
;; The window page pair (0: none) is mapped at $8000-$BFFF during the call.
;; Out: AF, BC, DE, HL as the call returned them; carry true = error, A.
;;
;; NextZXOS needs its 48K world for the call: ROM 3 in slots 0/1 with DivMMC
;; automap on (RST $08 pages esxDOS in), bank 5 at $4000 (its system
;; variables: the ROM 3 interrupt handler and NextZXOS use them), a stack
;; below $BFE0 and IY = ERR NR. Bank 7 may be paged in at $C000, so nothing
;; of ours can be there. So: interrupts off, the stub is copied into bank 5
;; at $4000 (the ULA screen, which Layer 2 covers) and run from there.
esx_call:
esx_call_win:
        push    ix
        push    iy
        ld      (esx_image + esx_img_a - esx_stub),a
        ld      (esx_image + esx_img_bc - esx_stub),bc
        ld      (esx_image + esx_img_de - esx_stub),de
        ld      (esx_image + esx_img_ix - esx_stub),hl
        ld      a,(esx_fn)
        ld      (esx_image + esx_img_fn - esx_stub),a
        ld      a,i               ; P/V = IFF2
        di
        push    af
        ;; MMU slots as they are now, to put back
        ld      hl,esx_image + esx_img_mmu - esx_stub
        ld      bc,PORT_NR_SEL
        ld      a,NR_MMU0
_esx_call_1:
        out     (c),a
        inc     b
        ld      e,a
        in      a,(c)
        ld      (hl),a
        ld      a,e
        dec     b
        inc     hl
        inc     a
        cp      NR_MMU0+8
        jr      nz,_esx_call_1
        nextreg NR_MMU0+2,10      ; bank 5
        nextreg NR_MMU0+3,11
        ld      hl,esx_image
        ld      de,esx_stub
        ld      bc,esx_stub_end - esx_stub
        ldir
        call    esx_stub
        ld      hl,esx_res
        ld      de,esx_out
        ld      bc,8
        ldir
        ld      a,(esx_image + esx_img_mmu + 2 - esx_stub)
        nextreg NR_MMU0+2,a
        ld      a,(esx_image + esx_img_mmu + 3 - esx_stub)
        nextreg NR_MMU0+3,a
        pop     af
        jp      po,_esx_call_2
        ei
_esx_call_2:
        pop     iy
        pop     ix
        ld      hl,(esx_out)
        push    hl
        pop     af
        ld      bc,(esx_out+2)
        ld      de,(esx_out+4)
        ld      hl,(esx_out+6)
        ret

;; For the NEXT ROM's clock commands, which reach it with KL FAR PCHL (ROM 7):
;; M_GETDATE. Out: carry false and BC = date, DE = time (MS-DOS formats), H =
;; seconds (whole), or carry true: no clock (or no valid time).
dos_getdate:
        ld      a,M_GETDATE
        ld      (esx_fn),a
        jp      esx_call_nowin

;; The stub, run in bank 5 at $4000 with interrupts off
esx_image:
        DISP $4000
esx_stub:
        ld      (esx_img_sp),sp
        ld      sp,esx_stack
        ld      bc,PORT_L2
        ld      a,%00001010       ; Layer 2 write-paging off
        out     (c),a
        ld      bc,PORT_NR_SEL
        ld      a,NR_PERIPH5
        out     (c),a
        inc     b
        in      a,(c)
        ld      (esx_img_nr0a),a
        or      $10               ; DivMMC automap on
        out     (c),a
        ld      a,(esx_img_win)
        or      a
        jr      z,_esx_stub_1
        nextreg NR_MMU0+4,a
        inc     a
        nextreg NR_MMU0+5,a
_esx_stub_1:
        nextreg NR_MMU0+6,0       ; bank 0, as for a 48K program
        nextreg NR_MMU0+7,1
        nextreg $8e,%00000011     ; ROM 3 into slots 0/1 (MMU0/1 = $FF)
        ld      iy,$5c3a
        ld      ix,(esx_img_ix)
        ld      a,(esx_img_a)
        ld      bc,(esx_img_bc)
        ld      de,(esx_img_de)
        rst     $08
esx_img_fn:
        defb    0
        ld      (esx_res+6),hl
        push    af
        pop     hl
        ld      (esx_res),hl
        ld      (esx_res+2),bc
        ld      (esx_res+4),de
        ld      hl,esx_img_mmu
        ld      a,NR_MMU0
_esx_stub_2:
        ld      bc,PORT_NR_SEL
        out     (c),a
        inc     b
        ld      e,a
        ld      a,(hl)
        out     (c),a
        ld      a,e
        inc     hl
        inc     a
        cp      NR_MMU0+2         ; slots 2/3: this stub; the caller does those
        jr      nz,_esx_stub_3
        inc     hl
        inc     hl
        add     a,2
_esx_stub_3:
        cp      NR_MMU0+8
        jr      nz,_esx_stub_2
        ld      bc,PORT_NR_SEL
        ld      a,NR_PERIPH5
        out     (c),a
        inc     b
        ld      a,(esx_img_nr0a)
        out     (c),a
        ld      bc,PORT_L2
        ld      a,%00001011       ; write-paging on again
        out     (c),a
        ld      sp,(esx_img_sp)
        ret
esx_img_a:      defb 0
esx_img_bc:     defw 0
esx_img_de:     defw 0
esx_img_ix:     defw 0
esx_img_win:    defb 0
esx_img_nr0a:   defb 0
esx_img_sp:     defw 0
esx_img_mmu:    defs 8
esx_res:        defs 8            ; AF, BC, DE, HL
esx_stub_end:
        defs    $4200 - $
esx_stack:
        ENT

;;=============================================================================
;; Variables and buffers (this ROM's pages are RAM)
esx_fn:         defb 0
esx_out:        defs 8
dos_tape_jb:    defs 13*3         ; the cassette jumpblock entries, for |TAPE
dos_user:       defb 0
dos_in_h:       defb 0            ; esxDOS handle, 0 = closed
dos_in_state:   defb 0            ; 1 just opened, 2 characters, 3 read directly
dos_in_ret:     defb 0            ; CAS RETURN: give dos_in_last again
dos_in_last:    defb 0
dos_in_pos:     defw 0            ; next byte in dos_ibuf
dos_in_len:     defw 0            ; bytes in dos_ibuf
dos_in_left:    defs 3            ; bytes of the file not yet read
dos_out_h:      defb 0
dos_out_state:  defb 0            ; 1 just opened, 2 characters, 3 direct
dos_out_hdr:    defb 0            ; not 0: the file has a header
dos_out_pos:    defw 0
dos_out_count:  defs 3
dos_dir_h:      defb 0
dos_cols:       defb 0
dos_col:        defb 0
dos_count:      defb 0
dos_pattern_ptr: defw 0
dos_num:        defs 4
nm_hasdot:      defb 0
nm_out_hasdot:  defb 0
nm_file:        defw 0
nm_name83:      defs 11
nm_ext:         defs 4
nm_out_ext:     defs 4
nm_raw:         defs NM_BASE_LEN
nm_base:        defs NM_BASE_LEN
nm_out_base:    defs NM_BASE_LEN
nm_full:        defs NM_FULL_LEN
dos_path:       defs NM_FULL_LEN
dos_path2:      defs NM_FULL_LEN
dos_hdr:        defs 128
dos_dirent:     defs 300
dir_rec:        defs 16
dir_n:          defb 0
dos_start_set:  defb 0            ; dos_start_dir is set (kept across CPC resets)
dos_start_dir:  defs 262          ; the folder NextZXOS started us in
dos_code_end:
        ASSERT dos_code_end <= $e000
        ORG $e000
dos_ibuf:       defs BUF_SIZE
dos_obuf:       defs BUF_SIZE
DIR_MAX         EQU 255
dir_tab:        defs DIR_MAX*16   ; |DIR and CAT: the entries, sorted
dos_end:
        ASSERT dos_end <= $10000
