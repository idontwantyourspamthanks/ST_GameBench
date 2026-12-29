
        org     $7200
stub_start:
        movem.l d0-d3/d7/a0-a2, -(a7)

        ; Falcon 030 VIDEL ST-Low compatibility mode (RUNME.TOS is already in supervisor mode!)
        move.l  $5a0.w, d0
        beq.s   .no_falc
        movea.l d0, a0
.vdo_lp:
        move.l  (a0)+, d0
        beq.s   .no_falc
        move.l  (a0)+, d1
        cmp.l   #'_VDO', d0
        bne.s   .vdo_lp
        swap    d1
        cmp.w   #3, d1                  ; 3 = Falcon 030 VIDEL
        bne.s   .no_falc
        ; VsetMode(-1) -> XBIOS 88
        move.w  #-1, -(a7)
        move.w  #88, -(a7)
        trap    #14
        addq.l  #4, a7
        ; Compute ST-Low compat mode: (mode & $0030) | $0082 | (VGA ? $0100 : 0)
        move.w  d0, d1
        and.w   #$0030, d0
        or.w    #$0082, d0
        btst    #4, d1                  ; VGA monitor?
        beq.s   .not_vga
        or.w    #$0100, d0
.not_vga:
        ; VsetScreen(-1, -1, 3, d0) -> XBIOS 5
        move.w  d0, -(a7)
        move.w  #3, -(a7)
        move.l  #-1, -(a7)
        move.l  #-1, -(a7)
        move.w  #5, -(a7)
        trap    #14
        lea     14(a7), a7
.no_falc:

        ; Load FILES\BLSTE.BIN -> $000bd000
        clr.w   -(a7)
        pea     fn_blste(pc)
        move.w  #$3d, -(a7)         ; Fopen
        trap    #1
        addq.l  #8, a7
        move.w  d0, d7
        bmi.s   .skip_ste
        pea     $000bd000
        pea     $3000
        move.w  d7, -(a7)
        move.w  #$3f, -(a7)         ; Fread
        trap    #1
        lea     12(a7), a7
        move.w  d7, -(a7)
        move.w  #$3e, -(a7)         ; Fclose
        trap    #1
        addq.l  #4, a7
        ; Save _MCH machine ID into BLST hdr_flags ($0bd006) BEFORE BLAL.FIC overwrites $5a0.w!
        ; 0=ST/unknown, 1=STE, 2=Mega STE, 3=Falcon 030, 4=TT030
        moveq   #0, d2
        move.l  $5a0.w, d0
        beq.s   .mch_wr
        movea.l d0, a0
.mch_lp:
        move.l  (a0)+, d0
        beq.s   .mch_wr
        move.l  (a0)+, d1
        cmp.l   #'_MCH', d0
        bne.s   .mch_lp
        move.l  d1, d0
        swap    d1
        cmp.w   #3, d1
        beq.s   .mch_falc
        cmp.w   #2, d1
        beq.s   .mch_tt
        cmp.w   #1, d1
        bne.s   .mch_wr
        moveq   #1, d2
        cmp.w   #$0010, d0
        bne.s   .mch_wr
        moveq   #2, d2
        bra.s   .mch_wr
.mch_falc:
        moveq   #3, d2
        bra.s   .mch_wr
.mch_tt:
        moveq   #4, d2
.mch_wr:
        move.w  d2, $000bd006.l
        move.l  $42e.w, $0bc5fc.l       ; save _phystop before BLAL.FIC wipes it
.skip_ste:

        ; Load FILES\BLAUD.BIN -> $000cf800
        clr.w   -(a7)
        pea     fn_blaud(pc)
        move.w  #$3d, -(a7)         ; Fopen
        trap    #1
        addq.l  #8, a7
        move.w  d0, d7
        bmi.s   .skip_aud
        pea     $000cf800
        pea     $a900
        move.w  d7, -(a7)
        move.w  #$3f, -(a7)         ; Fread
        trap    #1
        lea     12(a7), a7
        move.w  d7, -(a7)
        move.w  #$3e, -(a7)         ; Fclose
        trap    #1
        addq.l  #4, a7
.skip_aud:

        ; Load FILES\BLC64.BIN -> $000e5400
        clr.w   -(a7)
        pea     fn_blc64(pc)
        move.w  #$3d, -(a7)         ; Fopen
        trap    #1
        addq.l  #8, a7
        move.w  d0, d7
        bmi.s   .skip_c64
        pea     $000e5400
        pea     $2e00
        move.w  d7, -(a7)
        move.w  #$3f, -(a7)         ; Fread
        trap    #1
        lea     12(a7), a7
        move.w  d7, -(a7)
        move.w  #$3e, -(a7)         ; Fclose
        trap    #1
        addq.l  #4, a7
.skip_c64:

        movem.l (a7)+, d0-d3/d7/a0-a2
        ; Displaced instruction from text+$2e4: movea.l $422(pc), a1
        movea.l $422(pc), a1
        rts
fn_blste: dc.b 'BLSTE.BIN', 0
fn_blaud: dc.b 'BLAUD.BIN', 0
fn_blc64: dc.b 'BLC64.BIN', 0
        even
