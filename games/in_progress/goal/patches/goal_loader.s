; Position-independent loader stub placed in GOAL.PRG's unused depacker cave ($01de..$029b, 190 bytes).
; Entered from $01a2 (bra.s $01de) right after PROG is loaded to $0c4000 and Fclosed.
; Preserves a3 (entry point of PROG) and jumps to (a3) at exit.

        org     $01de

loader_start:
        move.l  a3,-(sp)
        pea     check_ste_2mb(pc)
        move.w  #38,-(sp)               ; XBIOS Supexec
        trap    #14
        addq.l  #6,sp
        tst.l   d0
        beq.s   .done

        ; Load GOALSTE.BIN -> $1c0000
        lea     fn_ste(pc),a0
        movea.l #$1c0000,a1
        bsr.s   load_file
        tst.l   d0
        bmi.s   .done

        ; Load AMIGASND.SND -> $1c4000
        lea     fn_snd(pc),a0
        movea.l #$1c4000,a1
        bsr.s   load_file
        tst.l   d0
        bmi.s   .done

        jsr     $1c0000.l               ; ste_boot_install

.done:
        movea.l (sp)+,a3
        jmp     (a3)

; Sub: check _MCH high word == 1 and _phystop ($42e.w) >= $200000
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

; Sub: load_file(a0=filename, a1=dst) -> d0 >= 0 ok, < 0 err
load_file:
        clr.w   -(sp)                   ; read-only
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        move.w  d0,d3
        bmi.s   .lerr
        move.l  a1,-(sp)
        move.l  #$40000,-(sp)           ; up to 256 KB
        move.w  d3,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d4
        move.w  d3,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        move.l  d4,d0
.lerr:
        rts

fn_ste: dc.b    "GOALSTE.BIN",0
fn_snd: dc.b    "AMIGASND.SND",0
        even
