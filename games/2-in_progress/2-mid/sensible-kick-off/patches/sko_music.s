; ---------------------------------------------------------------------------
; sko_music.s — "Goal Scoring Superstar Hero" Menu Music Engine (STE DMA)
; Plays pre-compiled TCB Tracker TITLE.MOD (SKOMUS.SMU @ $082000) via a
; zero-click 4,096-byte circular hardware-looping DMA ring ($0B6000..$0B6FFF)
; at 12,517 Hz mono signed 8-bit PCM — strictly in KO2 menus ($0231c8 == 0)!
;
; Included from patches/sko_ste.s (Supervisor mode VBL hook).
; ---------------------------------------------------------------------------

SKO_MUS_RING    equ     $0b6000         ; 4,096-byte circular DMA ring ($0b6000..$0b6fff)
SKO_MUS_RING_SZ equ     4096
SKO_MUS_RING_MK equ     $0fff
SKO_MUS_BASE    equ     $082000         ; SKOMUS.SMU preload (<= 184,320 B @ $082000..$0aefff)
SKO_MUS_MAGIC   equ     $001c           ; header +0: song_len.w == 28
SKO_MUS_SMP_OFF equ     184             ; 8 + 32 + 36*4 = 184 (16 x 12B sample table)
SKO_MUS_PAT_OFF equ     376             ; 184 + 16*12 = 376 (11 x 512B pre-decoded patterns)

; Per-channel state struct (24 bytes x 4 channels = 96 bytes)
MCH_POS         equ     0               ; .l current sample byte pointer
MCH_END         equ     4               ; .l sample end byte pointer
MCH_LOOP        equ     8               ; .l loop length bytes (0 = one-shot)
MCH_STEP        equ     12              ; .l 16.16 fixed-point phase increment @ 12517 Hz
MCH_FRAC        equ     16              ; .w fractional phase (0..65535)
MCH_ACT         equ     18              ; .b 1 = active, 0 = muted
MCH_PAD         equ     19              ; .b
MCH_PAD2        equ     20              ; .l
MCH_SIZE        equ     24

; Runtime music state
SKO_MUS_ON:     dc.w    0               ; 1 = DMA ring actively playing menu music
SKO_MUS_INIT:   dc.w    0               ; 1 = sequencer state initialized
SKO_MUS_OK:     dc.w    0               ; 1 = SKOMUS.SMU verified at $082000
SKO_MUS_MUTE:   dc.w    0               ; 1 = suppressed during pitch load / stats
SKO_MUS_WR:     dc.w    0               ; ring write cursor (0..4095)
SKO_MUS_ORD:    dc.w    0               ; current order index (0..song_len-1)
SKO_MUS_ROW:    dc.w    0               ; current row (0..63)
SKO_MUS_TCK:    dc.w    0               ; sub-row tick (0..speed-1)
SKO_MUS_SPD:    dc.w    5               ; ticks per row
SKO_MUS_LEN:    dc.w    28              ; song order length
SKO_MUS_TICKS:  dc.l    0               ; telemetry: VBL mix ticks executed
SKO_MUS_CH:     ds.b    MCH_SIZE*4      ; 4 channels

; ---------------------------------------------------------------------------
; sko_mus_init_flag: Verify SKOMUS.SMU header & reset runtime state
; ---------------------------------------------------------------------------
sko_mus_init_flag:
        clr.w   SKO_MUS_ON
        clr.w   SKO_MUS_INIT
        clr.w   SKO_MUS_OK
        clr.w   SKO_MUS_MUTE
        clr.l   SKO_MUS_TICKS
        cmpi.w  #SKO_MUS_MAGIC,SKO_MUS_BASE.l
        bne.s   .mif_no
        cmpi.w  #1,SKO_MUS_BASE+2.l
        blt.s   .mif_no
        cmpi.w  #16,SKO_MUS_BASE+2.l
        bgt.s   .mif_no
        move.w  #1,SKO_MUS_OK
.mif_no:rts

; ---------------------------------------------------------------------------
; sko_mus_stop: Cleanly silence menu music ONCE on transition 1 -> 0
; Safe to call anytime; leaves match DMA untouched when SKO_MUS_ON == 0!
; ---------------------------------------------------------------------------
sko_mus_stop:
        tst.w   SKO_MUS_ON
        beq.s   .mst_r
        clr.w   SKO_MUS_ON
        clr.b   $ffff8901.w
.mst_r: rts

; ---------------------------------------------------------------------------
; sko_mus_vbl: Called on every VBL while KO2 is in menus ($0231c8 == 0)!
; Preserves ALL registers.
; ---------------------------------------------------------------------------
sko_mus_vbl:
        tst.w   SKO_MUS_OK
        beq.w   .mv_ret
        tst.w   SKO_MUS_MUTE
        bne.w   sko_mus_stop
        movem.l d0-d7/a0-a6,-(sp)
        tst.w   SKO_MUS_ON
        bne.w   .mv_run

        ; --- Cold start or resume menu music ---
        tst.w   SKO_MUS_INIT
        bne.s   .mv_start_dma
        bsr.w   sko_mus_reset_seq
        move.w  #1,SKO_MUS_INIT
.mv_start_dma:
        ; Zero 4,096-byte ring buffer
        lea     SKO_MUS_RING.l,a0
        move.w  #(SKO_MUS_RING_SZ/4-1),d0
        moveq   #0,d1
.mv_z:  move.l  d1,(a0)+
        dbra    d0,.mv_z
        clr.w   SKO_MUS_WR
        ; Pre-mix 750 samples (3 VBLs ahead: 250 + 250 + 250 = 60 ms lead)
        bsr.w   sko_mus_step_seq
        move.w  #250,d7
        bsr.w   sko_mus_mix_chunk
        bsr.w   sko_mus_step_seq
        move.w  #250,d7
        bsr.w   sko_mus_mix_chunk
        bsr.w   sko_mus_step_seq
        move.w  #250,d7
        bsr.w   sko_mus_mix_chunk
        ; Program STE DMA circular loop: $0B6000..$0B7000 @ 12,517 Hz mono!
        clr.b   $ffff8901.w
        move.l  #SKO_MUS_RING,d0
        move.b  d0,$ffff8907.w
        lsr.l   #8,d0
        move.b  d0,$ffff8905.w
        lsr.l   #8,d0
        move.b  d0,$ffff8903.w
        move.l  #(SKO_MUS_RING+SKO_MUS_RING_SZ),d0
        move.b  d0,$ffff8913.w
        lsr.l   #8,d0
        move.b  d0,$ffff8911.w
        lsr.l   #8,d0
        move.b  d0,$ffff890f.w
        move.b  #$81,$ffff8921.w        ; 12,517 Hz mono signed 8-bit PCM
        move.b  #$03,$ffff8901.w        ; DMA Play + Loop ON!
        move.w  #1,SKO_MUS_ON
        addq.l  #1,SKO_MUS_TICKS
        bra.w   .mv_done

.mv_run:
        ; Read live DMA frame counter safely (retry if hi/mid changes mid-read)
        moveq   #3,d3
.mv_rd: moveq   #0,d0
        move.b  $ffff8909.w,d0
        lsl.l   #8,d0
        move.b  $ffff890b.w,d0
        lsl.l   #8,d0
        move.b  $ffff890d.w,d0
        moveq   #0,d1
        move.b  $ffff8909.w,d1
        lsl.l   #8,d1
        move.b  $ffff890b.w,d1
        lsl.l   #8,d1
        move.b  $ffff890d.w,d1
        move.l  d0,d2
        eor.l   d1,d2
        andi.l  #$ffff00,d2
        beq.s   .mv_cur_ok
        dbra    d3,.mv_rd
.mv_cur_ok:
        subi.l  #SKO_MUS_RING,d1
        andi.w  #SKO_MUS_RING_MK,d1     ; play_off (0..4095)
        move.w  SKO_MUS_WR(pc),d7
        sub.w   d1,d7
        andi.w  #SKO_MUS_RING_MK,d7     ; lead = unplayed samples ahead of DMA
        cmpi.w  #2048,d7
        ble.s   .mv_no_und
        ; Underrun recovery: DMA overtook WR during disk load/pause -> snap ahead!
        move.w  d1,d7
        addi.w  #250,d7
        andi.w  #SKO_MUS_RING_MK,d7
        move.w  d7,SKO_MUS_WR
        move.w  #250,d7
.mv_no_und:
        ; Phase-locked refill (max 2 chunks of 250 samples per VBL to hold ~750 lead)
        move.w  d7,-(sp)                ; 2(sp) = lead
        move.w  #2,-(sp)                ; (sp)  = remaining chunks allowed
.mv_refill:
        cmpi.w  #750,2(sp)
        bge.s   .mv_ref_done
        subq.w  #1,(sp)
        bmi.s   .mv_ref_done
        bsr.w   sko_mus_step_seq
        move.w  #250,d7
        bsr.w   sko_mus_mix_chunk
        addi.w  #250,2(sp)
        addq.l  #1,SKO_MUS_TICKS
        bra.s   .mv_refill
.mv_ref_done:
        addq.l  #4,sp
.mv_done:
        movem.l (sp)+,d0-d7/a0-a6
.mv_ret:rts

; ---------------------------------------------------------------------------
; sko_mus_reset_seq: Reset song position & mute all 4 channels
; ---------------------------------------------------------------------------
sko_mus_reset_seq:
        lea     SKO_MUS_BASE.l,a0
        move.w  (a0),SKO_MUS_LEN
        move.w  2(a0),d0
        move.w  d0,SKO_MUS_SPD
        subq.w  #1,d0
        move.w  d0,SKO_MUS_TCK          ; trigger row 0 on very first step!
        clr.w   SKO_MUS_ORD
        clr.w   SKO_MUS_ROW
        lea     SKO_MUS_CH(pc),a1
        moveq   #3,d0
.rs_lp: clr.l   MCH_POS(a1)
        clr.l   MCH_END(a1)
        clr.l   MCH_LOOP(a1)
        clr.l   MCH_STEP(a1)
        clr.w   MCH_FRAC(a1)
        clr.b   MCH_ACT(a1)
        lea     MCH_SIZE(a1),a1
        dbra    d0,.rs_lp
        rts

; ---------------------------------------------------------------------------
; sko_mus_step_seq: Advance TCB Tracker sequencer by 1 VBL tick
; ---------------------------------------------------------------------------
sko_mus_step_seq:
        move.w  SKO_MUS_TCK(pc),d0
        addq.w  #1,d0
        cmp.w   SKO_MUS_SPD(pc),d0
        blt.w   .ss_save
        clr.w   SKO_MUS_TCK

        lea     SKO_MUS_BASE.l,a5       ; module base
        move.w  SKO_MUS_ORD(pc),d0
        moveq   #0,d1
        move.b  8(a5,d0.w),d1           ; pattern index
        lsl.w   #8,d1
        lsl.w   #1,d1                   ; * 512
        move.w  SKO_MUS_ROW(pc),d2
        lsl.w   #3,d2                   ; * 8
        add.w   d2,d1
        lea     SKO_MUS_PAT_OFF(a5),a2  ; patterns base
        adda.w  d1,a2                   ; row ptr (4 x 2B)

        lea     SKO_MUS_CH(pc),a3
        moveq   #0,d6                   ; pat_break flag
        moveq   #3,d4                   ; 4 channels
.ss_ch:
        moveq   #0,d0
        move.b  (a2)+,d0                ; note_idx_plus1 (0=none, 1..36)
        moveq   #0,d1
        move.b  (a2)+,d1                ; (inst<<4) | eff
        move.w  d1,d2
        andi.w  #$0f,d2                 ; effect nibble
        cmpi.w  #$0b,d2                 ; 0xB = note cut / mute channel
        bne.s   .ss_e2
        clr.b   MCH_ACT(a3)
        bra.s   .ss_note
.ss_e2: cmpi.w  #$0d,d2                 ; 0xD = pattern break
        bne.s   .ss_note
        moveq   #1,d6
.ss_note:
        tst.w   d0
        beq.s   .ss_nx
        lsr.w   #4,d1                   ; inst 0..15
        mulu.w  #12,d1
        lea     SKO_MUS_SMP_OFF(a5),a4
        adda.w  d1,a4
        move.l  (a4)+,d2                ; data_off
        move.l  (a4)+,d3                ; len
        beq.s   .ss_nx
        move.l  (a4),MCH_LOOP(a3)       ; loop_len
        lea     0(a5,d2.l),a0
        move.l  a0,MCH_POS(a3)
        adda.l  d3,a0
        move.l  a0,MCH_END(a3)
        subq.w  #1,d0
        lsl.w   #2,d0
        move.l  40(a5,d0.w),MCH_STEP(a3); 16.16 note step
        clr.w   MCH_FRAC(a3)
        move.b  #1,MCH_ACT(a3)
.ss_nx: lea     MCH_SIZE(a3),a3
        dbra    d4,.ss_ch

        ; Advance row / order (wrap order cleanly)
        tst.w   d6
        bne.s   .ss_brk
        move.w  SKO_MUS_ROW(pc),d0
        addq.w  #1,d0
        cmpi.w  #64,d0
        bge.s   .ss_brk
        move.w  d0,SKO_MUS_ROW
        rts
.ss_brk:clr.w   SKO_MUS_ROW
        move.w  SKO_MUS_ORD(pc),d0
        addq.w  #1,d0
        cmp.w   SKO_MUS_LEN(pc),d0
        blt.s   .ss_os
        moveq   #0,d0
.ss_os: move.w  d0,SKO_MUS_ORD
        rts
.ss_save:
        move.w  d0,SKO_MUS_TCK
        rts

; ---------------------------------------------------------------------------
; sko_mus_mix_chunk: Mix d7.w samples (16..320) into circular SKO_MUS_RING!
; Channel 0 writes (=), Channels 1..3 accumulate (+=). Sample tails = 1,024B.
; ---------------------------------------------------------------------------
sko_mus_mix_chunk:
        move.w  SKO_MUS_WR(pc),d6
        ; Compute ring bytes until wrap
        move.w  #SKO_MUS_RING_SZ,d5
        sub.w   d6,d5                   ; avail_to_end
        cmp.w   d7,d5
        ble.s   .mc_split
        ; Single contiguous chunk [wr .. wr+d7)
        bsr.s   .mc_one
        add.w   d7,d6
        andi.w  #SKO_MUS_RING_MK,d6
        move.w  d6,SKO_MUS_WR
        rts
.mc_split:
        ; First part: [wr .. SKO_MUS_RING_SZ) — preserve d5 (avail) across .mc_one!
        movem.w d5/d7,-(sp)
        move.w  d5,d7
        bsr.s   .mc_one
        movem.w (sp)+,d5/d7
        sub.w   d5,d7                   ; remainder at offset 0
        moveq   #0,d6
        tst.w   d7
        ble.s   .mc_sw
        bsr.s   .mc_one
        move.w  d7,d6
.mc_sw: move.w  d6,SKO_MUS_WR
        rts

; Mix d7.w (>0, <=320) samples starting at ring offset d6.w (no wrap inside!)
.mc_one:
        lea     SKO_MUS_RING.l,a6
        adda.w  d6,a6                   ; dst ptr
        lea     SKO_MUS_CH(pc),a3
        move.w  d7,-(sp)

        ; --- Channel 0: overwrite (or zero fill if inactive) ---
        tst.b   MCH_ACT(a3)
        bne.s   .mc_ch0_on
        movea.l a6,a1
        move.w  d7,d0
        subq.w  #1,d0
.mc_z0: clr.b   (a1)+
        dbra    d0,.mc_z0
        bra.s   .mc_ch123
.mc_ch0_on:
        movea.l a6,a1
        movea.l MCH_POS(a3),a0
        move.w  MCH_FRAC(a3),d1
        move.w  MCH_STEP(a3),d2         ; step_int
        move.w  MCH_STEP+2(a3),d3       ; step_frac
        moveq   #0,d5                   ; integer sample offset (stays < 1024!)
        move.w  d7,d0
        subq.w  #1,d0
.mc_l0: move.b  0(a0,d5.w),(a1)+
        add.w   d3,d1
        addx.w  d2,d5
        dbra    d0,.mc_l0
        adda.w  d5,a0
        move.l  a0,MCH_POS(a3)
        move.w  d1,MCH_FRAC(a3)
        bsr.s   .mc_wrap_ch

.mc_ch123:
        moveq   #2,d4                   ; channels 1, 2, 3
.mc_cn: lea     MCH_SIZE(a3),a3
        tst.b   MCH_ACT(a3)
        beq.s   .mc_cnx
        movea.l a6,a1
        movea.l MCH_POS(a3),a0
        move.w  MCH_FRAC(a3),d1
        move.w  MCH_STEP(a3),d2
        move.w  MCH_STEP+2(a3),d3
        moveq   #0,d5
        move.w  (sp),d0                 ; saved d7
        subq.w  #1,d0
.mc_ln: move.b  0(a0,d5.w),d7
        add.b   d7,(a1)+                ; pre-scaled [-31..+31] -> NEVER overflows!
        add.w   d3,d1
        addx.w  d2,d5
        dbra    d0,.mc_ln
        adda.w  d5,a0
        move.l  a0,MCH_POS(a3)
        move.w  d1,MCH_FRAC(a3)
        bsr.s   .mc_wrap_ch
.mc_cnx:dbra    d4,.mc_cn
        move.w  (sp)+,d7
        rts

; Wrap or deactivate channel a3 if MCH_POS >= MCH_END
.mc_wrap_ch:
        movea.l MCH_POS(a3),a0
        cmpa.l  MCH_END(a3),a0
        bcs.s   .mwc_ok
        move.l  MCH_LOOP(a3),d0
        beq.s   .mwc_off
.mwc_lp:suba.l  d0,a0
        cmpa.l  MCH_END(a3),a0
        bcc.s   .mwc_lp
        move.l  a0,MCH_POS(a3)
        rts
.mwc_off:
        clr.b   MCH_ACT(a3)
.mwc_ok:rts
