; build_slot_path: a0=src NUL-term, d0.w=slot (0..3), a1=dst_buf (64 B)
; Preserves A4/A5. slot 0: copy verbatim. slot 1..3: insert '1'+slot before '.', stem<=7.
build_slot_path:
        movem.l d0-d3/a0-a3,-(sp)
        tst.w   d0
        beq.s   .bsp_raw
        move.w  d0,d3                   ; slot 1..3
        movea.l a0,a2                   ; stem start
        suba.l  a3,a3                   ; dot ptr (0 if none)
        move.l  a0,-(sp)                ; save src base on stack
.bsp_sc:
        move.b  (a0),d1
        beq.s   .bsp_got
        cmpi.b  #'\',d1
        beq.s   .bsp_sep
        cmpi.b  #':',d1
        beq.s   .bsp_sep
        cmpi.b  #'.',d1
        bne.s   .bsp_nx
        movea.l a0,a3
        bra.s   .bsp_nx
.bsp_sep:
        lea     1(a0),a2
        suba.l  a3,a3
.bsp_nx:
        addq.l  #1,a0
        bra.s   .bsp_sc
.bsp_got:
        movea.l (sp)+,a0                ; restore src start
        ; Copy directory prefix [a0 .. a2)
.bsp_dir:
        cmpa.l  a2,a0
        bhs.s   .bsp_stem
        move.b  (a0)+,(a1)+
        bra.s   .bsp_dir
.bsp_stem:
        ; Copy up to 7 chars of stem [a2 .. a3 or NUL)
        moveq   #0,d2
.bsp_st:
        cmpa.l  a3,a0
        beq.s   .bsp_dig
        move.b  (a0),d1
        beq.s   .bsp_dig
        cmpi.w  #7,d2
        bge.s   .bsp_sk
        move.b  d1,(a1)+
        addq.w  #1,d2
.bsp_sk:
        addq.l  #1,a0
        bra.s   .bsp_st
.bsp_dig:
        addi.b  #'1',d3                 ; '2'..'4'
        move.b  d3,(a1)+
        ; Copy extension starting from a3 (if present)
        move.l  a3,d0
        beq.s   .bsp_end
.bsp_ext:
        move.b  (a3)+,(a1)+
        bne.s   .bsp_ext
        bra.s   .bsp_out
.bsp_raw:
        move.b  (a0)+,(a1)+
        bne.s   .bsp_raw
        bra.s   .bsp_out
.bsp_end:
        clr.b   (a1)
.bsp_out:
        movem.l (sp)+,d0-d3/a0-a3
        rts
