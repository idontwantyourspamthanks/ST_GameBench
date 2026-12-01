; Goal! Atari STE DMA Audio Engine (Stage 2)
; Loaded at $1c0000 by GOAL.PRG loader stub on 2 MB+ Atari STE/Mega STE.
; AMIGASND.SND is preloaded at $1c4000.

        org     $1c0000

; ---------------------------------------------------------------------------
; Header & Fixed State Variables
; ---------------------------------------------------------------------------
ste_entry:
        bra.w   ste_boot_install        ; +$00 (4 bytes)

STE_SND_BASE:   dc.l    $1c4000         ; +$04: base of AMIGASND.SND
STE_SCRIPT_ST:  dc.l    0               ; +$08: start of current SFX script
STE_SCRIPT_PTR: dc.l    0               ; +$0c: current script word pointer
STE_DMA_CNT:    dc.w    0               ; +$10: DMA trigger counter (for verify)
STE_REPEAT_CNT: dc.w    0               ; +$12: negative repeat counter
STE_ORIG_VBL:   dc.l    0               ; +$14: saved $70.w VBL vector
STE_VBL_HOOKED: dc.w    0               ; +$18: 1 = $70.w hooked

; ---------------------------------------------------------------------------
; ste_boot_install (User mode, called from GOAL.PRG before jmp (a3))
; ---------------------------------------------------------------------------
ste_boot_install:
        movem.l d0-d2/a0-a2,-(sp)
        pea     ste_patch_init(pc)
        move.w  #38,-(sp)               ; XBIOS Supexec
        trap    #14
        addq.l  #6,sp
        movem.l (sp)+,d0-d2/a0-a2
        rts

ste_patch_init:
        ; Patch PROG init_sfx at $0cb65a -> jmp ste_init_sfx
        lea     $0cb65a.l,a0
        move.w  #$4ef9,(a0)+
        lea     ste_init_sfx(pc),a1
        move.l  a1,(a0)
        rts

; ---------------------------------------------------------------------------
; ste_init_sfx (replaces $0cb65a; called in Supervisor mode)
; ---------------------------------------------------------------------------
ste_init_sfx:
        tst.w   -$5ad8(a5)              ; already initialized?
        bne.s   .done_flags
        move.w  #1,-$5ad8(a5)           ; mark SFX initialized

        ; Patch PROG SFX entry points in RAM
        lea     $0cb696.l,a0            ; play_sfx_if_idle
        move.w  #$4ef9,(a0)+
        lea     ste_play_if_idle(pc),a1
        move.l  a1,(a0)

        lea     $0cb69e.l,a0            ; play_sfx
        move.w  #$4ef9,(a0)+
        lea     ste_play_sfx(pc),a1
        move.l  a1,(a0)

        lea     $0cb730.l,a0            ; stop_sfx
        move.w  #$4ef9,(a0)+
        lea     ste_stop_sfx(pc),a1
        move.l  a1,(a0)

        ; Hook VBL ($70.w) once
        tst.w   STE_VBL_HOOKED
        bne.s   .done_flags
        move.w  sr,d0
        move.w  #$2700,sr
        move.l  $70.w,STE_ORIG_VBL
        lea     ste_vbl_audio(pc),a0
        move.l  a0,$70.w
        move.w  #1,STE_VBL_HOOKED
        move.w  d0,sr

.done_flags:
        clr.w   -$2924(a5)              ; clear active flag
        clr.w   -$2922(a5)              ; clear priority
        rts

; ---------------------------------------------------------------------------
; ste_play_if_idle (replaces $0cb696; a2 = script ptr)
; ---------------------------------------------------------------------------
ste_play_if_idle:
        tst.w   -$2924(a5)
        beq.s   ste_play_sfx
        rts

; ---------------------------------------------------------------------------
; ste_play_sfx (replaces $0cb69e; a2 = script ptr, called in Supervisor)
; ---------------------------------------------------------------------------
ste_play_sfx:
        tst.w   -$5ada(a5)              ; muted?
        bne.s   .ret
        movem.l d0-d3/a0-a2,-(sp)
        move.w  sr,d3
        move.w  #$2700,sr

        move.l  a2,STE_SCRIPT_ST
        move.l  a2,STE_SCRIPT_PTR
        clr.w   STE_REPEAT_CNT
        move.w  #1,-$2924(a5)           ; active = 1

        clr.b   $ffff8901.w             ; stop any active DMA
        bsr.s   ste_step_script         ; start first sample immediately

        move.w  d3,sr
        movem.l (sp)+,d0-d3/a0-a2
.ret:
        rts

; ---------------------------------------------------------------------------
; ste_stop_sfx (replaces $0cb730)
; ---------------------------------------------------------------------------
ste_stop_sfx:
        clr.b   $ffff8901.w
        clr.l   STE_SCRIPT_PTR
        clr.w   -$2924(a5)
        clr.w   -$2922(a5)
        rts

; ---------------------------------------------------------------------------
; ste_vbl_audio (chained on $70.w)
; ---------------------------------------------------------------------------
ste_vbl_audio:
        tst.w   $0eacdc.l               ; active (-$2924(a5))?
        beq.s   .chain
        btst    #0,$ffff8901.w          ; DMA still playing?
        bne.s   .chain
        movem.l d0-d2/a0-a2,-(sp)
        bsr.s   ste_step_script
        movem.l (sp)+,d0-d2/a0-a2
.chain:
        move.l  STE_ORIG_VBL(pc),-(sp)
        rts

; ---------------------------------------------------------------------------
; ste_step_script: advance STE_SCRIPT_PTR and start next DMA sample (or stop)
; ---------------------------------------------------------------------------
ste_step_script:
        movea.l STE_SCRIPT_PTR(pc),a0
        move.l  a0,d0
        beq.w   .stop
.next:
        addq.w  #1,STE_REPEAT_CNT
        blt.s   .read_word
        addq.l  #2,STE_SCRIPT_PTR
.read_word:
        move.w  (a0),d0
        beq.w   .stop
        bmi.w   .neg
        cmp.w   #200,d0                 ; >= 200: pitch command (ignored at 12.5 kHz)
        bge.s   .adv
        cmp.w   #130,d0                 ; 130..199: nop
        bge.s   .adv
        cmp.w   #100,d0                 ; 100..129: sample (d0 - 101)
        blt.s   .norm
        sub.w   #101,d0
        bra.s   .play
.norm:
        subq.w  #1,d0                   ; 1..99: sample (d0 - 1)
.play:
        cmp.w   #17,d0
        bhs.s   .stop
        lsl.w   #3,d0                   ; * 8 bytes per (offset.l, length.l)
        movea.l STE_SND_BASE(pc),a1
        move.l  0(a1,d0.w),d1           ; offset
        move.l  4(a1,d0.w),d2           ; length
        beq.s   .adv
        add.l   a1,d1                   ; start addr
        add.l   d1,d2                   ; end addr

        clr.b   $ffff8901.w
        move.b  d1,$ffff8907.w          ; frame start low
        lsr.l   #8,d1
        move.b  d1,$ffff8905.w          ; frame start mid
        lsr.w   #8,d1
        move.b  d1,$ffff8903.w          ; frame start high

        move.b  d2,$ffff8913.w          ; frame end low
        lsr.l   #8,d2
        move.b  d2,$ffff8911.w          ; frame end mid
        lsr.w   #8,d2
        move.b  d2,$ffff890f.w          ; frame end high

        move.b  #$81,$ffff8921.w        ; 12,517 Hz mono, 8-bit signed
        move.b  #$01,$ffff8901.w        ; play once
        addq.w  #1,STE_DMA_CNT
        rts

.adv:
        movea.l STE_SCRIPT_PTR(pc),a0
        bra.w   .next

.neg:
        cmp.w   #-1,d0
        beq.s   .loop
        move.w  d0,STE_REPEAT_CNT
        movea.l STE_SCRIPT_PTR(pc),a0
        bra.w   .next

.loop:
        movea.l STE_SCRIPT_ST(pc),a0
        move.l  a0,STE_SCRIPT_PTR
        bra.w   .read_word

.stop:
        clr.b   $ffff8901.w
        clr.l   STE_SCRIPT_PTR
        clr.w   $0eacdc.l
        clr.w   $0eacde.l
        rts
