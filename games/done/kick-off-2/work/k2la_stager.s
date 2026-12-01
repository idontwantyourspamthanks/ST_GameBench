
        org     $d00a
stager:
        movem.l d0-d7/a0-a6,-(sp)
        lea     stager(pc),a5
        suba.l  #$d00a,a5               ; a5 = K2LA TEXT base

        ; 1. Detect Atari STE ($ff8901 + $ff8a3c) & 2MB+ RAM ($169ffc vs $069ffc)
        move.w  sr,d3
        move.w  #$2700,sr
        move.l  $8.w,a2
        move.l  sp,a3
        lea     .probe_fail(pc),a0
        move.l  a0,$8.w
        moveq   #0,d4

        ; STE hardware probe
        tst.b   $00ff8901.l
        tst.b   $00ff8a3c.l

        ; RAM size check ($42e.w or $608.w >= $16a000)
        cmpi.l  #$16a000,$42e.w
        bge.s   .ram_probe
        cmpi.l  #$16a000,$608.w
        blt.s   .probe_fail

.ram_probe:
        move.l  $169ffc.l,d5
        move.l  $069ffc.l,d6
        move.l  #$5a3c96e1,$169ffc.l
        nop
        cmpi.l  #$5a3c96e1,$169ffc.l
        bne.s   .probe_rest
        cmp.l   $069ffc.l,d6
        bne.s   .probe_rest
        move.l  #$a5c3691e,$169ffc.l
        nop
        cmpi.l  #$a5c3691e,$169ffc.l
        bne.s   .probe_rest
        moveq   #1,d4
.probe_rest:
        move.l  d5,$169ffc.l
.probe_fail:
        move.l  a3,sp
        move.l  a2,$8.w
        move.w  d3,sr
        tst.w   d4
        beq.s   .done

        ; 2. Save $608.w (HAGA base) in Supervisor mode, copy stager_load -> $0c0000,
        ;    and patch K2LA TEXT+$0150 -> jmp $0c0000.l
        lea     haga_base(pc),a0
        move.l  $608.w,(a0)
        lea     stager_load(pc),a0
        lea     $0c0000.l,a1
        move.w  #((stager_end-stager_load)/2-1),d0
.cp_sl: move.w  (a0)+,(a1)+
        dbra    d0,.cp_sl
        move.w  #$4ef9,$0150(a5)
        move.l  #$000c0000,$0152(a5)

.done:
        movem.l (sp)+,d0-d7/a0-a6
        lea     stager(pc),a1
        suba.l  #($d00a-$008e),a1       ; restore a1 = base + $8e
        lea     ($007c-$008e)(a1),a0    ; resume at base + $7c (lea $6800.w,a2)
        jmp     (a0)

; Runs at K2LA+$0150 ($68c2) in User mode with $84.w = $68c8; .STE/.SND go through HAGA HD reader!
stager_load:
        movem.l d0-d7/a0-a6,-(sp)
        move.l  haga_base(pc),$6cb8.w   ; ensure K2LA $6a76 HAGA ptr matches actual HAGA base!
        lea     file_tbl(pc),a4
.load_lp:
        move.l  (a4)+,d7                ; dst addr (0 = end)
        beq.s   .check_ok
        move.l  (a4)+,d6                ; max bytes
        movea.l d7,a3
        lea     (a4),a0                 ; "KO2STE.STE" / "AMIGASND.SND"
        bsr.s   .load_one
        tst.l   d0
        ble.s   .load_fail
        adda.w  #16,a4
        bra.s   .load_lp

.check_ok:
        cmpi.w  #$6000,$0c8000.l
        bne.s   .load_fail
        movem.l (sp)+,d0-d7/a0-a6
        jmp     $0c8000.l               ; ste_boot_entry -> installs hooks -> jmp $010000

.load_fail:
        movem.l (sp)+,d0-d7/a0-a6
        jmp     $010000.l               ; graceful Classic ST fallback

.load_one:
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .lo_err
        move.w  d0,d5
        move.l  a3,-(sp)
        move.l  d6,-(sp)
        move.w  d5,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d4
        move.w  d5,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        move.l  d4,d0
        rts
.lo_err:
        moveq   #-1,d0
        rts

haga_base:
        dc.l    0
file_tbl:
        dc.l    $0c8000,10240
        dc.b    "KO2STE.STE",0,0,0,0,0,0
        dc.l    $0ca800,22528
        dc.b    "AMIGASND.SND",0,0,0,0
        dc.l    0
        even
stager_end:
