; Position-independent loader stub placed in GOAL.PRG's unused depacker cave ($01de..$029b, 190 bytes).
; Entered from $01a2 (bra.s $01de) right after PROG is loaded to $0c4000 and Fclosed.

        org     $01de

loader_start:
        movem.l d0-d7/a0-a6,-(sp)
        pea     check_ste_2mb(pc)
        move.w  #38,-(sp)               ; XBIOS Supexec
        trap    #14
        addq.l  #6,sp
        tst.l   d0
        beq.s   .done

        ; Load GOALSTE.BIN -> $1c0000 (above Goal!'s $0f8000 screen and $1031e0..$16a000 heap)
        clr.w   -(sp)
        pea     fn_ste(pc)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        move.w  d0,d3
        bmi.s   .done
        move.l  #$1c0000,-(sp)
        move.l  #$4000,-(sp)
        move.w  d3,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d4
        move.w  d3,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        tst.l   d4
        bmi.s   .done

        movea.l #$1c0000,a0
        jsr     (a0)                    ; ste_boot_install(a0=$1c0000)

.done:
        movem.l (sp)+,d0-d7/a0-a6
        jmp     (a3)

check_ste_2mb:
        moveq   #0,d0
        cmpi.l  #$200000,$42e.w
        blt.s   .fail
        move.l  $5a0.w,d1
        beq.s   .fail
        movea.l d1,a0
.loop:
        move.l  (a0)+,d1
        beq.s   .fail
        move.l  (a0)+,d2
        cmpi.l  #'_MCH',d1
        bne.s   .loop
        swap    d2
        cmpi.w  #1,d2
        bne.s   .fail
        moveq   #1,d0
.fail:
        rts

fn_ste: dc.b    "GOALSTE.BIN",0
        even
