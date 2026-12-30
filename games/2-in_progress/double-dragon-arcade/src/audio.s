; ============================================================================
; Double Dragon (Atari STE / Mega STE / Falcon) — 6-Ch Warm-Stereo YM2151 DMA
;
; 6-channel 12,517 Hz Warm-Stereo signed 8-bit Virtual Paula mixer driven by
; live STE DMA playback cursor ($ffff8909/$0b/$0d). Zero Timer A overhead!
;   Ch 0 (Center): Lead melody (4-op YM2151 patch synth + ADSR)
;   Ch 1 (Center): Bassline (4-op YM2151 patch synth + ADSR)
;   Ch 2 (Left):   Harmony / Brass L (4-op YM2151 patch synth + ADSR)
;   Ch 3 (Right):  Harmony / Brass R (4-op YM2151 patch synth + ADSR)
;   Ch 4 (Center): Arcade FM Drum Kit (Kick, Snare, Hi-Hat, Tom; 1:1 fast add)
;   Ch 5 (Center): Dedicated MSM5205 ADPCM SFX (1:1 add w/ bvc clamp!)
;
; Loaded from FILES/DDD (BAR1.DD) into $0da000.
;
; Memory Map:
;   $0da000..$0dafff ( 4 KB): dd_audio.bin code + status + vars
;   $0db000..$0dbfff ( 4 KB): VOL_TBL (16 levels x 256 signed bytes)
;   $0dc000..$0dc7ff ( 2 KB): DMA_RING (8 x 250 B = 2000 B stereo ring)
;   $0dc800..$0e7fff (46 KB): ARC_MUS (SCALE.DD = work/ARC_MUS.BIN)
;   $0298ec..$030081 (26 KB): ARC_SFX (LINK1.DD = work/ARC_SFX.BIN)
;   $0b67a0..$0b68bf (288 B): ch_table (6 x 48 B in free BSS)
;   $0b68c0..$0b693f (128 B): MIX_CENTER (125 B linear center bus)
; ============================================================================

; Adapted for native 68k Double Dragon Arcade (relocatable Malloc buffers!)

DMA_CTRL        equ     $ffff8901
DMA_START_HI    equ     $ffff8903
DMA_START_MID   equ     $ffff8905
DMA_START_LO    equ     $ffff8907
DMA_CNT_HI      equ     $ffff8909
DMA_CNT_MID     equ     $ffff890b
DMA_CNT_LO      equ     $ffff890d
DMA_END_HI      equ     $ffff890f
DMA_END_MID     equ     $ffff8911
DMA_END_LO      equ     $ffff8913
DMA_MODE        equ     $ffff8921
DMA_RING_BYTES  equ     1008            ; 8 x 126 B (even, 63 pairs! 2x126=252 > 250.41/VBL -> ZERO 3-slot spikes!)

; [relocated] VOL_TBL_BASE    equ     $0db000
; [relocated] DMA_RING_BASE   equ     $0dc000
; [relocated] ARC_MUS_BASE    equ     $0dc800
; [relocated] ARC_SFX_BASE    equ     $0298ec
; [relocated] ch_table        equ     $0b67a0         ; 6 x 48 = 288 B in free BSS ($0b67a0..$0b68bf)
; [relocated] MIX_CENTER      equ     $0b68c0         ; 128 B linear center bus ($0b68c0..$0b693f)

; Channel struct (48 bytes x 6)
CH_SAMP_PTR     equ     0               ; .l
CH_SAMP_LEN     equ     4               ; .l
CH_LOOP_PTR     equ     8               ; .l
CH_LOOP_LEN     equ     12              ; .l (0 = one-shot)
CH_POS_INT      equ     16              ; .w
CH_POS_FRAC     equ     18              ; .w
CH_STEP_INT     equ     20              ; .w
CH_STEP_FRAC    equ     22              ; .w
CH_VOL          equ     24              ; .w (base track vol 0..15)
CH_ACTIVE       equ     26              ; .b (0/1)
CH_INST         equ     27              ; .b (0..9)
CH_TRK_PTR      equ     28              ; .l
CH_TRK_LOOP     equ     32              ; .l
CH_TRK_REM      equ     36              ; .w
CH_VOL_CUR      equ     38              ; .w (8.8 live ADSR vol)
CH_DECAY        equ     40              ; .w (8.8 decay/10ms)
CH_SUST         equ     42              ; .w (8.8 sustain floor)
CH_PAD          equ     44              ; .l
CH_SIZE         equ     48

; ============================================================================
; Fixed Jump Table & Status Block at $0da000 (UNCHANGED offsets!)
; ============================================================================
aud_jt_init:        bra.w   dma_init        ; $0da000 (+0):  d0.w = is_falcon
aud_jt_vbl_tick:    bra.w   dma_vbl_tick    ; $0da004 (+4)
aud_jt_play_song:   bra.w   dma_play_song   ; $0da008 (+8):  d0.w = song_id (0..7)
aud_jt_play_sfx:    bra.w   dma_play_sfx    ; $0da00c (+12): a6 = DDM SFX addr
aud_jt_stop_music:  bra.w   dma_stop_music  ; $0da010 (+16)

; Fixed-offset observable status words ($0da014..$0da01f)
cur_song_id:    dc.w    -1              ; $0da014
dma_running:    dc.w    0               ; $0da016
sfx_lock_ticks: dc.w    0               ; $0da018 (always 0: Ch 5 is dedicated SFX!)
dma_wr_slot:    dc.w    0               ; $0da01a
sfx_play_cnt:   dc.w    0               ; $0da01c
audio_busy:     dc.b    0               ; $0da01e
sfx_prio:       dc.b    0               ; $0da01f (1 = active death scream/explosion)

aud_jt_pause:       bra.w   dma_pause       ; $0da020 (+32): pause DMA for HAGA disk I/O
aud_jt_resume:      bra.w   dma_resume      ; $0da024 (+36): resume DMA after HAGA disk I/O

; ============================================================================
; +0: dma_init (d0.w = is_falcon)
; ============================================================================
dma_init:
        movem.l d0-d3/a0-a2,-(a7)
        move.w  d0,d3                   ; save is_falcon

        move.w  #-1,cur_song_id
        clr.w   dma_running
        clr.w   sfx_lock_ticks
        clr.w   dma_wr_slot
        clr.w   sfx_play_cnt
        clr.b   audio_busy
        clr.b   sfx_prio
        clr.w   dma_paused
        clr.w   song_speed
        clr.w   tick_acc
        clr.l   inst_tbl_ptr
        clr.l   song_tbl_ptr
        clr.l   step_tbl_ptr
        clr.w   num_songs_w
        lea     ch_table,a0
        moveq   #(6*CH_SIZE/4)-1,d0
.zch:   clr.l   (a0)+
        dbra    d0,.zch

        ; Cache ARC_MUS header pointers if valid ('DDAM')
        movea.l aud_mus_ptr(pc),a0
        cmpi.l  #$4444414d,(a0) ; 'DDAM'
        bne.s   .no_mus
        move.w  6(a0),num_songs_w
        move.l  aud_mus_ptr(pc),d0
        move.l  d0,d1
        add.l   8(a0),d1
        move.l  d1,inst_tbl_ptr
        move.l  d0,d1
        add.l   12(a0),d1
        move.l  d1,song_tbl_ptr
        move.l  d0,d1
        add.l   16(a0),d1
        move.l  d1,step_tbl_ptr
.no_mus:

        ; Build 16 x 256 signed volume table at VOL_TBL_BASE ($0db000)
        ; Formula: (s8 * lvl * 3) >> 7 -> max (127 * 15 * 3) >> 7 = 44 (zero clip!)
        movea.l aud_vol_ptr(pc),a0
        moveq   #0,d1
.vt_l:  moveq   #0,d2
.vt_s:  move.b  d2,d0
        ext.w   d0
        muls.w  d1,d0
        muls.w  #3,d0
        asr.w   #7,d0
        move.b  d0,(a0)+
        addq.w  #1,d2
        cmpi.w  #256,d2
        blt.s   .vt_s
        addq.w  #1,d1
        cmpi.w  #16,d1
        blt.s   .vt_l

        ; Clear 2000-byte DMA ring buffer ($0dc000)
        movea.l aud_ring_ptr(pc),a0
        move.w  #499,d0
.clr_r: clr.l   (a0)+
        dbra    d0,.clr_r

        ; Stop Timer A and silence YM2149 safely (single-byte $ff8800/$ff8802)
        clr.b   $fffffa19.w
        bsr.w   ym_silence

        ; Falcon 030 DMA crossbar setup (TOS 4.02 cold boot leaves handshake on!)
        tst.w   d3
        beq.s   .no_falc
        movea.l a7,a2
        movea.l $8.w,a1
        lea     .cb_err(pc),a0
        move.l  a0,$8.w
        tst.w   $ffff8930.w
        move.w  #$0001,$ffff8930.w
        clr.w   $ffff8932.w
        clr.w   $ffff8934.w
        clr.b   $ffff8936.w
        move.b  #$03,$ffff8937.w
        clr.w   $ffff893a.w
        clr.b   $ffff8920.w
.cb_err:
        movea.l a2,a7
        move.l  a1,$8.w
.no_falc:

        ; Start continuous 12,517 Hz mono signed 8-bit STE DMA loop (matches 1987 mono arcade!)
        clr.b   DMA_CTRL.w
        move.b  #$81,DMA_MODE.w
        move.l  aud_ring_ptr(pc),d0
        move.l  d0,d1
        addi.l  #DMA_RING_BYTES,d1
        move.b  d0,DMA_START_LO.w
        lsr.l   #8,d0
        move.b  d0,DMA_START_MID.w
        lsr.w   #8,d0
        move.b  d0,DMA_START_HI.w
        move.b  d1,DMA_END_LO.w
        lsr.l   #8,d1
        move.b  d1,DMA_END_MID.w
        lsr.w   #8,d1
        move.b  d1,DMA_END_HI.w
        move.b  #$03,DMA_CTRL.w
        move.w  #4,dma_wr_slot
        move.w  #1,dma_running

        movem.l (a7)+,d0-d3/a0-a2
        rts

; ============================================================================
; +8: dma_play_song (d0.w = song_id 0..7)
; ============================================================================
dma_play_song:
        movem.l d0-d2/a0-a2,-(a7)
        tst.w   dma_running
        beq.w   .ps_ret
        movea.l aud_mus_ptr(pc),a0
        cmpi.l  #$4444414d,(a0) ; 'DDAM'
        bne.w   .ps_ret
        tst.w   d0
        bmi.w   .ps_ret
        cmp.w   num_songs_w(pc),d0
        bge.w   .ps_ret
        cmp.w   cur_song_id(pc),d0
        beq.w   .ps_ret

        move.w  sr,-(a7)
        move.w  #$2700,sr
        move.w  d0,cur_song_id
        mulu.w  #24,d0                  ; 24 B per song table entry (5 tracks)
        movea.l song_tbl_ptr(pc),a0
        adda.w  d0,a0
        move.w  (a0)+,song_speed
        addq.l  #2,a0                   ; skip pad
        move.w  #256,tick_acc           ; fire first note immediately!

        lea     ch_table,a1
        moveq   #4,d2                   ; Ch 0..4 (leave Ch 5 dedicated SFX running!)
.ps_ch:
        move.l  (a0)+,d1
        add.l   aud_mus_ptr(pc),d1
        move.l  d1,CH_TRK_PTR(a1)
        move.l  d1,CH_TRK_LOOP(a1)
        clr.w   CH_TRK_REM(a1)
        clr.w   CH_POS_INT(a1)
        clr.w   CH_POS_FRAC(a1)
        clr.b   CH_ACTIVE(a1)
        clr.b   CH_INST(a1)
        move.w  #12,CH_VOL(a1)
        move.w  #12<<8,CH_VOL_CUR(a1)
        clr.w   CH_DECAY(a1)
        move.w  #12<<8,CH_SUST(a1)
        lea     CH_SIZE(a1),a1
        dbra    d2,.ps_ch
        move.w  (a7)+,sr
.ps_ret:
        movem.l (a7)+,d0-d2/a0-a2
        rts

; ============================================================================
; +16: dma_stop_music (leaves Ch 5 dedicated SFX untouched!)
; ============================================================================
dma_stop_music:
        movem.l a0,-(a7)
        move.w  sr,-(a7)
        move.w  #$2700,sr
        move.w  #-1,cur_song_id
        clr.w   song_speed
        lea     ch_table,a0
        clr.b   CH_ACTIVE(a0)
        clr.b   CH_ACTIVE+CH_SIZE(a0)
        clr.b   CH_ACTIVE+2*CH_SIZE(a0)
        clr.b   CH_ACTIVE+3*CH_SIZE(a0)
        clr.b   CH_ACTIVE+4*CH_SIZE(a0)
        move.w  (a7)+,sr
        movem.l (a7)+,a0
        rts

; ============================================================================
; +32: dma_pause — silence & stop STE DMA before HAGA/TOS disk I/O
; ============================================================================
dma_pause:
        movem.l d0/a0,-(a7)
        move.w  sr,-(a7)
        move.w  #$2700,sr
        tst.w   dma_running
        beq.s   .dp_ret
        move.w  #1,dma_paused
        clr.w   dma_running
        clr.b   DMA_CTRL.w
        movea.l aud_ring_ptr(pc),a0
        move.w  #499,d0
.dp_z:  clr.l   (a0)+
        dbra    d0,.dp_z
.dp_ret:
        move.w  (a7)+,sr
        movem.l (a7)+,d0/a0
        rts

; ============================================================================
; +36: dma_resume — cleanly restart STE DMA ring after HAGA/TOS disk I/O
; ============================================================================
dma_resume:
        movem.l d0-d1/a0,-(a7)
        move.w  sr,-(a7)
        move.w  #$2700,sr
        tst.w   dma_paused
        beq.s   .dr_ret
        clr.w   dma_paused
        movea.l aud_ring_ptr(pc),a0
        move.w  #499,d0
.dr_z:  clr.l   (a0)+
        dbra    d0,.dr_z
        clr.b   DMA_CTRL.w
        move.b  #$81,DMA_MODE.w
        move.l  aud_ring_ptr(pc),d0
        move.l  d0,d1
        addi.l  #DMA_RING_BYTES,d1
        move.b  d0,DMA_START_LO.w
        lsr.l   #8,d0
        move.b  d0,DMA_START_MID.w
        lsr.w   #8,d0
        move.b  d0,DMA_START_HI.w
        move.b  d1,DMA_END_LO.w
        lsr.l   #8,d1
        move.b  d1,DMA_END_MID.w
        lsr.w   #8,d1
        move.b  d1,DMA_END_HI.w
        move.w  #4,dma_wr_slot
        move.b  #$03,DMA_CTRL.w
        move.w  #1,dma_running
.dr_ret:
        move.w  (a7)+,sr
        movem.l (a7)+,d0-d1/a0
        rts

; ============================================================================
; +12: dma_play_sfx (a6 = original DDM SFX address) -> Dedicated Ch 5!
; Priority-protects death screams ($0298ec/$02a25a) & explosions ($02bbc8/$02f6ce).
; Never touches or locks Ch 4 Drums!
; ============================================================================
dma_play_sfx:
        movem.l d0-d2/a0-a1,-(a7)
        tst.w   dma_running
        beq.w   .sx_ret
        movea.l aud_sfx_ptr(pc),a0
        cmpi.l  #$44445358,(a0) ; 'DDSX'
        bne.w   .sx_ret
        move.w  4(a0),d0       ; count (13)
        beq.w   .sx_ret
        subq.w  #1,d0
        lea     8(a0),a0
.sx_lp:
        cmp.l   (a0),a6
        beq.s   .sx_hit
        lea     12(a0),a0
        dbra    d0,.sx_lp
        bra.s   .sx_ret
.sx_hit:
        ; Classify incoming priority (d2.b = 1 for death screams & explosions)
        moveq   #0,d2
        cmpa.l  #$0298ec,a6             ; male enemy death scream
        beq.s   .sx_hi
        cmpa.l  #$02a25a,a6             ; female/Linda death scream
        beq.s   .sx_hi
        cmpa.l  #$02bbc8,a6             ; dynamite explosion
        beq.s   .sx_hi
        cmpa.l  #$02f6ce,a6             ; wall smash / boulder
        bne.s   .sx_chk
.sx_hi: moveq   #1,d2
.sx_chk:
        move.l  4(a0),d0                ; samp_off relative to ARC_SFX_BASE
        add.l   aud_sfx_ptr(pc),d0
        move.l  8(a0),d1                ; samp_len
        move.w  sr,-(a7)
        move.w  #$2700,sr
        lea     ch_table+5*CH_SIZE,a1
        tst.b   CH_ACTIVE(a1)
        beq.s   .sx_go
        tst.b   sfx_prio
        beq.s   .sx_go
        tst.b   d2
        beq.s   .sx_skip                ; keep active death scream / explosion!
.sx_go:
        move.l  d0,CH_SAMP_PTR(a1)
        move.l  d1,CH_SAMP_LEN(a1)
        clr.l   CH_LOOP_PTR(a1)
        clr.l   CH_LOOP_LEN(a1)
        clr.w   CH_POS_INT(a1)
        clr.w   CH_POS_FRAC(a1)
        move.b  d2,sfx_prio
        move.b  #1,CH_ACTIVE(a1)
        addq.w  #1,sfx_play_cnt
.sx_skip:
        move.w  (a7)+,sr
.sx_ret:
        movem.l (a7)+,d0-d2/a0-a1
        rts

; ============================================================================
; +4: dma_vbl_tick — Cursor-tracked 12,517 Hz Warm-Stereo DMA ring filler
; Called at tail of VBL after Timer B arm & ISRB clear (interruptible!).
; ============================================================================
dma_vbl_tick:
        tst.w   dma_running
        beq.w   .vt_ret
        bset.b  #0,audio_busy
        bne.w   .vt_ret
        movem.l d0-d7/a0-a6,-(a7)

        ; Atomically read 24-bit live DMA cursor ($ff8909/$0b/$0d)
.rd_c:  moveq   #0,d0
        move.b  DMA_CNT_HI.w,d0
        move.b  DMA_CNT_MID.w,d1
        move.b  DMA_CNT_LO.w,d2
        cmp.b   DMA_CNT_MID.w,d1
        bne.s   .rd_c
        cmp.b   DMA_CNT_HI.w,d0
        bne.s   .rd_c
        lsl.l   #8,d0
        move.b  d1,d0
        lsl.l   #8,d0
        move.b  d2,d0

        movea.l aud_ring_ptr(pc),a5
        sub.l   a5,d0                   ; rd_off (0..1999)
        bmi.s   .rd0
        cmpi.l  #DMA_RING_BYTES,d0
        blt.s   .rdok
.rd0:   moveq   #0,d0
.rdok:
        move.w  dma_wr_slot(pc),d1
        mulu.w  #126,d1
        sub.w   d1,d0
        bpl.s   .dpos
        addi.w  #DMA_RING_BYTES,d0
.dpos:
        moveq   #2,d6                   ; fill up to 3 x 126B slots/VBL (steady state = 2!)
.sl_lp:
        cmpi.w  #126,d0
        blt.s   .vt_done
        subi.w  #126,d0
        movem.w d0/d6,-(a7)
        move.w  dma_wr_slot(pc),d1
        mulu.w  #126,d1
        lea     (a5,d1.w),a4
        move.l  a5,-(a7)
        bsr.s   seq_tick_10ms
        bsr.w   mix_125_mono
        movea.l (a7)+,a5
        move.w  dma_wr_slot(pc),d1
        addq.w  #1,d1
        andi.w  #7,d1
        move.w  d1,dma_wr_slot
        movem.w (a7)+,d0/d6
        dbra    d6,.sl_lp

.vt_done:
        movem.l (a7)+,d0-d7/a0-a6
        clr.b   audio_busy
.vt_ret:
        rts

; ============================================================================
; Advance 10 ms sequencer tick + per-tick ADSR envelope decay on Ch 0..3
; ============================================================================
seq_tick_10ms:
        ; Per-tick ADSR decay on active melodic channels 0..3
        lea     ch_table,a1
        moveq   #3,d7
.env_lp:
        tst.b   CH_ACTIVE(a1)
        beq.s   .env_nxt
        move.w  CH_VOL_CUR(a1),d0
        move.w  CH_SUST(a1),d1
        cmp.w   d1,d0
        ble.s   .env_nxt
        sub.w   CH_DECAY(a1),d0
        cmp.w   d1,d0
        bge.s   .env_st
        move.w  d1,d0
.env_st:
        move.w  d0,CH_VOL_CUR(a1)
.env_nxt:
        lea     CH_SIZE(a1),a1
        dbra    d7,.env_lp

        tst.w   cur_song_id
        bmi.w   .st_ret
        move.w  song_speed(pc),d0
        beq.w   .st_ret
        add.w   d0,tick_acc
.st_lp:
        cmpi.w  #256,tick_acc
        blt.w   .st_ret
        subi.w  #256,tick_acc

        lea     ch_table,a1
        moveq   #0,d7                   ; ch idx 0..4
.ch_lp:
        move.w  CH_TRK_REM(a1),d0
        beq.s   .fetch
        subq.w  #1,d0
        move.w  d0,CH_TRK_REM(a1)
        bne.w   .ch_nxt
.fetch:
        movea.l CH_TRK_PTR(a1),a0
        moveq   #15,d5                  ; guard against malformed loops
.f_lp:
        moveq   #0,d0
        move.b  (a0)+,d0
        cmpi.b  #$80,d0
        bne.s   .not_80
        move.l  a0,CH_TRK_LOOP(a1)      ; set loop point
        dbra    d5,.f_lp
        bra.w   .f_save
.not_80:
        cmpi.b  #$81,d0
        bne.s   .not_81
        move.b  (a0)+,CH_INST(a1)       ; set instrument
        dbra    d5,.f_lp
        bra.w   .f_save
.not_81:
        cmpi.b  #$82,d0
        bne.s   .not_82
        moveq   #0,d1
        move.b  (a0)+,d1
        move.w  d1,CH_VOL(a1)           ; set base track vol 0..15
        dbra    d5,.f_lp
        bra.w   .f_save
.not_82:
        cmpi.b  #$83,d0
        bne.s   .not_83
        movea.l CH_TRK_LOOP(a1),a0      ; loop back
        dbra    d5,.f_lp
        bra.w   .f_save
.not_83:
        cmpi.b  #$84,d0
        bne.s   .not_84
        subq.l  #1,a0                   ; stay parked on $84
        move.w  #255,CH_TRK_REM(a1)
        clr.b   CH_ACTIVE(a1)
        bra.w   .f_save
.not_84:
        moveq   #0,d1
        move.b  (a0)+,d1
        move.w  d1,CH_TRK_REM(a1)
        tst.w   d0
        bne.s   .note_on
        clr.b   CH_ACTIVE(a1)           ; rest: key off
        bra.s   .f_save
.note_on:
        moveq   #0,d2
        move.b  CH_INST(a1),d2
        mulu.w  #20,d2                  ; 20 B per instrument table entry
        movea.l inst_tbl_ptr(pc),a2
        adda.w  d2,a2
        move.l  aud_mus_ptr(pc),d3
        move.l  (a2)+,d2
        add.l   d3,d2
        move.l  d2,CH_SAMP_PTR(a1)
        move.l  (a2)+,CH_SAMP_LEN(a1)
        move.l  (a2)+,d2
        add.l   d3,d2
        move.l  d2,CH_LOOP_PTR(a1)
        move.l  (a2)+,CH_LOOP_LEN(a1)
        move.w  (a2)+,CH_DECAY(a1)
        move.w  (a2)+,d2                ; sust_vol (0..15)
        move.w  CH_VOL(a1),d1
        mulu.w  d1,d2
        lsr.w   #4,d2
        lsl.w   #8,d2
        move.w  d2,CH_SUST(a1)          ; ((sust_vol * CH_VOL) >> 4) << 8
        lsl.w   #8,d1
        move.w  d1,CH_VOL_CUR(a1)       ; CH_VOL << 8
        clr.w   CH_POS_INT(a1)
        clr.w   CH_POS_FRAC(a1)
        cmpi.w  #4,d7                   ; Ch 4 = Drums (1:1 12,517 Hz)
        bne.s   .fm_step
        move.w  #1,CH_STEP_INT(a1)
        clr.w   CH_STEP_FRAC(a1)
        bra.s   .on_act
.fm_step:
        lsl.w   #2,d0
        movea.l step_tbl_ptr(pc),a2
        move.l  (a2,d0.w),d2
        move.w  d2,CH_STEP_FRAC(a1)
        swap    d2
        move.w  d2,CH_STEP_INT(a1)
.on_act:
        move.b  #1,CH_ACTIVE(a1)
.f_save:
        move.l  a0,CH_TRK_PTR(a1)
.ch_nxt:
        lea     CH_SIZE(a1),a1
        addq.w  #1,d7
        cmpi.w  #5,d7
        blt.w   .ch_lp
        bra.w   .st_lp
.st_ret:
        rts

; ============================================================================
; 6-Channel Direct-to-Ring Mono Mixer: 126 samples @ 12,517 Hz directly into a4
;   Path A (Ch 0 silent or < C5): mix Ch 0..3 @ 6,258.5 Hz into MIX_CENTER (63 B),
;     then fused expand + Ch 4 drum add -> a4 (126 B), then Ch 5 SFX clamp.
;   Path B (Ch 0 active >= C5):   mix Ch 0 @ 12,517 Hz into a4 (126 B), Ch 1..3 @
;     6,258.5 Hz into MIX_CENTER (63 B), expand-add -> a4, Ch 4 drum, Ch 5 SFX.
; ============================================================================
mix_125_mono:
        lea     ch_table,a1             ; Ch 0 (Lead)
        tst.b   CH_ACTIVE(a1)
        beq.s   .m_path_a
        cmpi.w  #4,CH_STEP_INT(a1)
        bge.w   .m_path_b

.m_path_a:
        lea     MIX_CENTER,a3
        bsr.w   mix_half_replace        ; Ch 0 -> MIX_CENTER (63 B)
        lea     ch_table+CH_SIZE,a1
        lea     MIX_CENTER,a3
        bsr.w   mix_half_add            ; Ch 1 -> MIX_CENTER (63 B)
        lea     ch_table+2*CH_SIZE,a1
        lea     MIX_CENTER,a3
        bsr.w   mix_half_add            ; Ch 2 -> MIX_CENTER (63 B)
        lea     ch_table+3*CH_SIZE,a1
        lea     MIX_CENTER,a3
        bsr.w   mix_half_add            ; Ch 3 -> MIX_CENTER (63 B)

        ; Fused expand (63 -> 126 B) + optional Ch 4 drum add in ONE pass!
        lea     ch_table+4*CH_SIZE,a1
        tst.b   CH_ACTIVE(a1)
        beq.w   .ma_nodr
        move.w  CH_POS_INT(a1),d2
        move.l  CH_SAMP_LEN(a1),d6
        sub.w   d2,d6
        cmpi.w  #126,d6
        blt.s   .ma_dr_tail
        lea     MIX_CENTER,a0
        movea.l CH_SAMP_PTR(a1),a2
        adda.w  d2,a2
        movea.l a4,a3
        moveq   #8,d7                   ; 9 x 7 = 63 pairs = 126 samples
.ma_fd:
        move.b  (a0)+,d0
        move.b  d0,d1
        add.b   (a2)+,d0
        move.b  d0,(a3)+
        add.b   (a2)+,d1
        move.b  d1,(a3)+
        move.b  (a0)+,d0
        move.b  d0,d1
        add.b   (a2)+,d0
        move.b  d0,(a3)+
        add.b   (a2)+,d1
        move.b  d1,(a3)+
        move.b  (a0)+,d0
        move.b  d0,d1
        add.b   (a2)+,d0
        move.b  d0,(a3)+
        add.b   (a2)+,d1
        move.b  d1,(a3)+
        move.b  (a0)+,d0
        move.b  d0,d1
        add.b   (a2)+,d0
        move.b  d0,(a3)+
        add.b   (a2)+,d1
        move.b  d1,(a3)+
        move.b  (a0)+,d0
        move.b  d0,d1
        add.b   (a2)+,d0
        move.b  d0,(a3)+
        add.b   (a2)+,d1
        move.b  d1,(a3)+
        move.b  (a0)+,d0
        move.b  d0,d1
        add.b   (a2)+,d0
        move.b  d0,(a3)+
        add.b   (a2)+,d1
        move.b  d1,(a3)+
        move.b  (a0)+,d0
        move.b  d0,d1
        add.b   (a2)+,d0
        move.b  d0,(a3)+
        add.b   (a2)+,d1
        move.b  d1,(a3)+
        dbra    d7,.ma_fd
        addi.w  #126,CH_POS_INT(a1)
        lea     ch_table+5*CH_SIZE,a1
        movea.l a4,a3
        bra.w   mix_mono_sfx_clamp

.ma_dr_tail:
        bsr.s   .expand_63_to_126
        lea     ch_table+4*CH_SIZE,a1
        movea.l a4,a3
        bsr.w   mix_mono_fast_add
        lea     ch_table+5*CH_SIZE,a1
        movea.l a4,a3
        bra.w   mix_mono_sfx_clamp

.ma_nodr:
        bsr.s   .expand_63_to_126
        lea     ch_table+5*CH_SIZE,a1
        movea.l a4,a3
        bra.w   mix_mono_sfx_clamp

.expand_63_to_126:
        lea     MIX_CENTER,a0
        movea.l a4,a3
        moveq   #8,d7                   ; 9 x 7 = 63 pairs = 126 samples
.ex_lp:
        move.b  (a0)+,d0
        move.b  d0,(a3)+
        move.b  d0,(a3)+
        move.b  (a0)+,d0
        move.b  d0,(a3)+
        move.b  d0,(a3)+
        move.b  (a0)+,d0
        move.b  d0,(a3)+
        move.b  d0,(a3)+
        move.b  (a0)+,d0
        move.b  d0,(a3)+
        move.b  d0,(a3)+
        move.b  (a0)+,d0
        move.b  d0,(a3)+
        move.b  d0,(a3)+
        move.b  (a0)+,d0
        move.b  d0,(a3)+
        move.b  d0,(a3)+
        move.b  (a0)+,d0
        move.b  d0,(a3)+
        move.b  d0,(a3)+
        dbra    d7,.ex_lp
        rts

.m_path_b:
        movea.l a4,a3
        bsr.w   mix_ch0_1x_replace      ; Ch 0 -> a4 (126 B @ 12,517 Hz)
        lea     ch_table+CH_SIZE,a1
        lea     MIX_CENTER,a3
        bsr.w   mix_half_replace        ; Ch 1 -> MIX_CENTER (63 B)
        lea     ch_table+2*CH_SIZE,a1
        lea     MIX_CENTER,a3
        bsr.w   mix_half_add            ; Ch 2 -> MIX_CENTER (63 B)
        lea     ch_table+3*CH_SIZE,a1
        lea     MIX_CENTER,a3
        bsr.w   mix_half_add            ; Ch 3 -> MIX_CENTER (63 B)
        ; Expand-add MIX_CENTER (63 B) onto a4 (126 B)
        lea     MIX_CENTER,a0
        movea.l a4,a3
        moveq   #8,d7                   ; 9 x 7 = 63 pairs = 126 samples
.ea_lp:
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        add.b   d0,(a3)+
        dbra    d7,.ea_lp
        lea     ch_table+4*CH_SIZE,a1
        movea.l a4,a3
        bsr.w   mix_mono_fast_add
        lea     ch_table+5*CH_SIZE,a1
        movea.l a4,a3
        bra.w   mix_mono_sfx_clamp

; Helper: compute VOL_TBL pointer for channel a1 into a2; returns Z=1 if silent!
get_vol_tbl:
        tst.b   CH_ACTIVE(a1)
        beq.s   .gvt_z
        move.w  CH_VOL_CUR(a1),d0
        lsr.w   #8,d0
        beq.s   .gvt_z
        cmpi.w  #15,d0
        ble.s   .gvt_ok
        moveq   #15,d0
.gvt_ok:
        lsl.w   #8,d0
        movea.l aud_vol_ptr(pc),a2
        adda.w  d0,a2
        rts
.gvt_z:
        moveq   #0,d0
        rts

; Half-rate replace (63 B -> MIX_CENTER, representing 126 samples @ 12,517 Hz!)
mix_half_replace:
        bsr.s   get_vol_tbl
        beq.w   .mhr_z
        movea.l CH_SAMP_PTR(a1),a0
        move.w  CH_POS_FRAC(a1),d0
        move.w  CH_STEP_FRAC(a1),d1
        move.w  CH_POS_INT(a1),d2
        move.w  CH_STEP_INT(a1),d3
        move.l  CH_SAMP_LEN(a1),d5
        moveq   #0,d4

        move.w  d3,d6
        addq.w  #1,d6
        lsl.w   #7,d6                   ; 128 * (step_int + 1) >= 126 * step
        add.w   d2,d6
        bcs.w   .mhr_sl
        cmp.w   d5,d6
        bhs.w   .mhr_sl

        add.w   d1,d1                   ; 2 * step_frac
        addx.w  d3,d3                   ; 2 * step_int
        moveq   #8,d7                   ; 9 x 7 = 63 bytes
.mhr_fl:
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.mhr_fl
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
        rts
.mhr_z:
        moveq   #15,d7                  ; 16 longs = 64 bytes
.mhr_zl:
        clr.l   (a3)+
        dbra    d7,.mhr_zl
        rts
.mhr_sl:
        add.w   d1,d1
        addx.w  d3,d3
        moveq   #62,d7                  ; 63 half-rate steps (2x paired loop-wrap!)
.mhr_sp:
        cmp.w   d5,d2
        blo.s   .mhr_ok
        move.l  CH_LOOP_LEN(a1),d6
        beq.s   .mhr_end
        sub.w   d5,d2
        movea.l CH_LOOP_PTR(a1),a0
        move.l  a0,CH_SAMP_PTR(a1)
        move.l  d6,d5
        move.l  d6,CH_SAMP_LEN(a1)
        cmp.w   d5,d2
        blo.s   .mhr_ok
        moveq   #0,d2
.mhr_ok:
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.mhr_sp
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
        rts
.mhr_end:
        clr.b   CH_ACTIVE(a1)
.mhr_rm:
        clr.b   (a3)+
        dbra    d7,.mhr_rm
        rts

; Ch 0 high-lead 1x replace (126 B -> a4 @ 12,517 Hz, notes >= C5)
mix_ch0_1x_replace:
        bsr.w   get_vol_tbl
        beq.w   .mc1_z
        movea.l CH_SAMP_PTR(a1),a0
        move.w  CH_POS_FRAC(a1),d0
        move.w  CH_STEP_FRAC(a1),d1
        move.w  CH_POS_INT(a1),d2
        move.w  CH_STEP_INT(a1),d3
        move.l  CH_SAMP_LEN(a1),d5
        moveq   #0,d4

        move.w  d3,d6
        addq.w  #1,d6
        lsl.w   #7,d6
        add.w   d2,d6
        bcs.w   .mc1_sl
        cmp.w   d5,d6
        bhs.w   .mc1_sl

        moveq   #20,d7                  ; 21 x 6 = 126 samples
.mc1_fl:
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.mc1_fl
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
        rts
.mc1_z:
        moveq   #20,d7                  ; 21 x 6 = 126 bytes
.mc1_zl:
        clr.b   (a3)+
        clr.b   (a3)+
        clr.b   (a3)+
        clr.b   (a3)+
        clr.b   (a3)+
        clr.b   (a3)+
        dbra    d7,.mc1_zl
        rts
.mc1_sl:
        moveq   #125,d7                 ; 126 samples
.mc1_sp:
        cmp.w   d5,d2
        blo.s   .mc1_ok
        move.l  CH_LOOP_LEN(a1),d6
        beq.s   .mc1_end
        sub.w   d5,d2
        movea.l CH_LOOP_PTR(a1),a0
        move.l  a0,CH_SAMP_PTR(a1)
        move.l  d6,d5
        move.l  d6,CH_SAMP_LEN(a1)
        cmp.w   d5,d2
        blo.s   .mc1_ok
        moveq   #0,d2
.mc1_ok:
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.mc1_sp
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
        rts
.mc1_end:
        clr.b   CH_ACTIVE(a1)
.mc1_rm:
        clr.b   (a3)+
        dbra    d7,.mc1_rm
        rts

; Half-rate add (63 B -> MIX_CENTER, representing 126 samples @ 12,517 Hz!)
mix_half_add:
        bsr.w   get_vol_tbl
        beq.w   .mha_rt
        movea.l CH_SAMP_PTR(a1),a0
        move.w  CH_POS_FRAC(a1),d0
        move.w  CH_STEP_FRAC(a1),d1
        move.w  CH_POS_INT(a1),d2
        move.w  CH_STEP_INT(a1),d3
        move.l  CH_SAMP_LEN(a1),d5
        moveq   #0,d4

        move.w  d3,d6
        addq.w  #1,d6
        lsl.w   #7,d6                   ; 128 * (step_int + 1) >= 126 * step
        add.w   d2,d6
        bcs.w   .mha_sl
        cmp.w   d5,d6
        bhs.w   .mha_sl

        add.w   d1,d1                   ; 2 * step_frac
        addx.w  d3,d3                   ; 2 * step_int
        moveq   #8,d7                   ; 9 x 7 = 63 bytes
.mha_fl:
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.mha_fl
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
.mha_rt:
        rts
.mha_sl:
        add.w   d1,d1
        addx.w  d3,d3
        moveq   #62,d7                  ; 63 half-rate steps
.mha_sp:
        cmp.w   d5,d2
        blo.s   .mha_ok
        move.l  CH_LOOP_LEN(a1),d6
        beq.s   .mha_end
        sub.w   d5,d2
        movea.l CH_LOOP_PTR(a1),a0
        move.l  a0,CH_SAMP_PTR(a1)
        move.l  d6,d5
        move.l  d6,CH_SAMP_LEN(a1)
        cmp.w   d5,d2
        blo.s   .mha_ok
        moveq   #0,d2
.mha_ok:
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.mha_sp
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
        rts
.mha_end:
        clr.b   CH_ACTIVE(a1)
        rts

; Ch 4 (FM Drums) -> a4 (ultra-fast 1:1 12,517 Hz add, 126 bytes)
mix_mono_fast_add:
        tst.b   CH_ACTIVE(a1)
        beq.s   .mf_rt
        move.w  CH_POS_INT(a1),d2
        move.l  CH_SAMP_LEN(a1),d5
        move.l  d5,d6
        sub.w   d2,d6
        ble.s   .mf_end
        movea.l CH_SAMP_PTR(a1),a0
        adda.w  d2,a0
        cmpi.w  #126,d6
        blo.s   .mf_sl
        moveq   #20,d7                  ; 21 x 6 = 126 samples
.mf_fl:
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        dbra    d7,.mf_fl
        addi.w  #126,CH_POS_INT(a1)
.mf_rt:
        rts
.mf_sl:
        subq.w  #1,d6
.mf_lp:
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        dbra    d6,.mf_lp
.mf_end:
        clr.b   CH_ACTIVE(a1)
        rts

; Ch 5 (Dedicated 6,258.5 Hz ADPCM SFX) -> a4 (exact 63 pairs = 126 B w/ bvc clamp!)
mix_mono_sfx_clamp:
        tst.b   CH_ACTIVE(a1)
        beq.s   .ms_rt
        move.w  CH_POS_INT(a1),d2
        move.l  CH_SAMP_LEN(a1),d5
        move.l  d5,d6
        sub.w   d2,d6
        ble.s   .ms_end
        movea.l CH_SAMP_PTR(a1),a0
        adda.w  d2,a0
        cmpi.w  #63,d6
        blo.s   .ms_sl
        moveq   #62,d7                  ; 63 pairs = 126 bytes
.ms_fl:
        move.b  (a0)+,d1
        move.b  d1,d0
        add.b   (a3),d0
        bvc.s   .ms_0a
        spl     d0
        eori.b  #$80,d0
.ms_0a: move.b  d0,(a3)+
        add.b   (a3),d1
        bvc.s   .ms_0b
        spl     d1
        eori.b  #$80,d1
.ms_0b: move.b  d1,(a3)+
        dbra    d7,.ms_fl
        addi.w  #63,CH_POS_INT(a1)
.ms_rt:
        rts
.ms_sl:
        moveq   #62,d7
.ms_lp:
        cmp.w   d5,d2
        bhs.s   .ms_end
        move.b  (a0)+,d1
        move.b  d1,d0
        add.b   (a3),d0
        bvc.s   .ms_sa
        spl     d0
        eori.b  #$80,d0
.ms_sa: move.b  d0,(a3)+
        add.b   (a3),d1
        bvc.s   .ms_sb
        spl     d1
        eori.b  #$80,d1
.ms_sb: move.b  d1,(a3)+
        addq.w  #1,d2
        dbra    d7,.ms_lp
        move.w  d2,CH_POS_INT(a1)
        rts
.ms_end:
        clr.b   CH_ACTIVE(a1)
        clr.b   sfx_prio
        rts

; Ch 2 Warm Cross-Bleed Output: (a3)+ <- (a5)+val2 [L], (a3)+ <- (a5)+(val2>>1) [R]
; Fast copy path when Ch 2 is silent!
mix_stereo_ch2:
        bsr.w   get_vol_tbl
        beq.w   .m2_copy
        movea.l CH_SAMP_PTR(a1),a0
        move.w  CH_POS_FRAC(a1),d0
        move.w  CH_STEP_FRAC(a1),d1
        move.w  CH_POS_INT(a1),d2
        move.w  CH_STEP_INT(a1),d3
        move.l  CH_SAMP_LEN(a1),d5
        moveq   #0,d4

        move.w  d3,d6
        addq.w  #1,d6
        mulu.w  #125,d6
        add.w   d2,d6
        bcs.w   .m2_sl
        cmp.w   d5,d6
        bhs.w   .m2_sl

        add.w   d1,d1                   ; d1 = 2 * step_frac (X = carry)
        addx.w  d3,d3                   ; d3 = 2 * step_int
        moveq   #30,d7                  ; 31 x 2 = 62 pairs (124 samples)
.m2_fl:
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6            ; d6 = val2 (L)
        move.b  d6,d5
        asr.b   #1,d5                   ; d5 = val2 >> 1 (R)
        sub.b   d6,d5                   ; d5 = (val2>>1) - val2
        move.b  (a5)+,d4
        add.b   d6,d4
        move.b  d4,(a3)+                ; L0 = c0 + val2
        add.b   d5,d4
        move.b  d4,(a3)+                ; R0 = c0 + (val2>>1)
        move.b  (a5)+,d4
        add.b   d6,d4
        move.b  d4,(a3)+                ; L1 = c1 + val2
        add.b   d5,d4
        move.b  d4,(a3)+                ; R1 = c1 + (val2>>1)
        moveq   #0,d4
        add.w   d1,d0
        addx.w  d3,d2

        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        move.b  d6,d5
        asr.b   #1,d5
        sub.b   d6,d5
        move.b  (a5)+,d4
        add.b   d6,d4
        move.b  d4,(a3)+
        add.b   d5,d4
        move.b  d4,(a3)+
        move.b  (a5)+,d4
        add.b   d6,d4
        move.b  d4,(a3)+
        add.b   d5,d4
        move.b  d4,(a3)+
        moveq   #0,d4
        add.w   d1,d0
        addx.w  d3,d2

        dbra    d7,.m2_fl
        ; 125th sample (single step!)
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        move.b  d6,d5
        asr.b   #1,d5
        add.b   (a5),d6
        move.b  d6,(a3)+
        add.b   (a5)+,d5
        move.b  d5,(a3)+
        move.w  CH_STEP_FRAC(a1),d1
        move.w  CH_STEP_INT(a1),d3
        add.w   d1,d0
        addx.w  d3,d2
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
        rts

.m2_copy:
        moveq   #24,d7
.m2_cl:
        move.b  (a5)+,d0
        move.b  d0,(a3)+
        move.b  d0,(a3)+
        move.b  (a5)+,d0
        move.b  d0,(a3)+
        move.b  d0,(a3)+
        move.b  (a5)+,d0
        move.b  d0,(a3)+
        move.b  d0,(a3)+
        move.b  (a5)+,d0
        move.b  d0,(a3)+
        move.b  d0,(a3)+
        move.b  (a5)+,d0
        move.b  d0,(a3)+
        move.b  d0,(a3)+
        dbra    d7,.m2_cl
        rts

.m2_sl:
        moveq   #124,d7
.m2_sp:
        cmp.w   d5,d2
        blo.s   .m2_ok
        move.l  CH_LOOP_LEN(a1),d6
        beq.s   .m2_end
        sub.w   d5,d2
        movea.l CH_LOOP_PTR(a1),a0
        move.l  a0,CH_SAMP_PTR(a1)
        move.l  d6,d5
        move.l  d6,CH_SAMP_LEN(a1)
        cmp.w   d5,d2
        blo.s   .m2_ok
        moveq   #0,d2
.m2_ok:
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        move.b  d6,d4
        asr.b   #1,d4
        add.b   (a5),d6
        move.b  d6,(a3)+
        add.b   (a5)+,d4
        move.b  d4,(a3)+
        moveq   #0,d4
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.m2_sp
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
        rts
.m2_end:
        clr.b   CH_ACTIVE(a1)
.m2_rm:
        move.b  (a5)+,d6
        move.b  d6,(a3)+
        move.b  d6,(a3)+
        dbra    d7,.m2_rm
        rts

; Ch 3 Warm Cross-Bleed Add (in-place on a4): L += (val3>>1), R += val3
; Returns immediately when Ch 3 is silent!
mix_stereo_ch3:
        bsr.w   get_vol_tbl
        beq.w   .m3_rt
        movea.l CH_SAMP_PTR(a1),a0
        move.w  CH_POS_FRAC(a1),d0
        move.w  CH_STEP_FRAC(a1),d1
        move.w  CH_POS_INT(a1),d2
        move.w  CH_STEP_INT(a1),d3
        move.l  CH_SAMP_LEN(a1),d5
        moveq   #0,d4

        move.w  d3,d6
        addq.w  #1,d6
        mulu.w  #125,d6
        add.w   d2,d6
        bcs.w   .m3_sl
        cmp.w   d5,d6
        bhs.w   .m3_sl

        add.w   d1,d1                   ; d1 = 2 * step_frac (X = carry)
        addx.w  d3,d3                   ; d3 = 2 * step_int
        moveq   #30,d7                  ; 31 x 2 = 62 pairs (124 samples)
.m3_fl:
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6            ; R = val3
        move.b  d6,d5
        asr.b   #1,d5                   ; L = val3 >> 1
        add.b   d5,(a3)+
        add.b   d6,(a3)+
        add.b   d5,(a3)+
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2

        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        move.b  d6,d5
        asr.b   #1,d5
        add.b   d5,(a3)+
        add.b   d6,(a3)+
        add.b   d5,(a3)+
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2

        dbra    d7,.m3_fl
        ; 125th sample (single step!)
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        move.b  d6,d5
        asr.b   #1,d5
        add.b   d5,(a3)+
        add.b   d6,(a3)+
        move.w  CH_STEP_FRAC(a1),d1
        move.w  CH_STEP_INT(a1),d3
        add.w   d1,d0
        addx.w  d3,d2
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
.m3_rt:
        rts

.m3_sl:
        moveq   #124,d7
.m3_sp:
        cmp.w   d5,d2
        blo.s   .m3_ok
        move.l  CH_LOOP_LEN(a1),d6
        beq.s   .m3_end
        sub.w   d5,d2
        movea.l CH_LOOP_PTR(a1),a0
        move.l  a0,CH_SAMP_PTR(a1)
        move.l  d6,d5
        move.l  d6,CH_SAMP_LEN(a1)
        cmp.w   d5,d2
        blo.s   .m3_ok
        moveq   #0,d2
.m3_ok:
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        asr.b   #1,d6
        add.b   d6,(a3)+
        move.b  (a2,d4.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.m3_sp
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
        rts
.m3_end:
        clr.b   CH_ACTIVE(a1)
        rts

; ============================================================================
; Mutable State (cleared unconditionally in dma_init)
; ============================================================================
        align   2
song_speed:     dc.w    0
tick_acc:       dc.w    0
num_songs_w:    dc.w    0
dma_paused:     dc.w    0
inst_tbl_ptr:   dc.l    0
song_tbl_ptr:   dc.l    0
step_tbl_ptr:   dc.l    0

; Direct SFX trigger by index d0.w (0..12) in ARC_SFX.BIN
audio_play_sfx_idx:
        movem.l d0-d2/a0-a1,-(a7)
        tst.w   dma_running
        beq.w   .si_ret
        movea.l aud_sfx_ptr(pc),a0
        cmpi.l  #$44445358,(a0)         ; "DDSX"
        bne.w   .si_ret
        cmp.w   4(a0),d0
        bhs.w   .si_ret
        move.w  d0,d2                   ; index
        mulu.w  #12,d0
        lea     8(a0,d0.w),a1
        move.l  4(a1),d0
        add.l   aud_sfx_ptr(pc),d0      ; samp ptr
        move.l  8(a1),d1                ; samp len
        ; Priority flag for death screams (0,1), explosion (5), & wall break (11)
        cmpi.w  #0,d2
        beq.s   .si_hi
        cmpi.w  #1,d2
        beq.s   .si_hi
        cmpi.w  #5,d2
        beq.s   .si_hi
        cmpi.w  #11,d2
        beq.s   .si_hi
        moveq   #0,d2
        bra.s   .si_go
.si_hi: moveq   #1,d2
.si_go:
        move.w  sr,-(a7)
        move.w  #$2700,sr
        lea     ch_table+5*CH_SIZE,a1
        tst.b   CH_ACTIVE(a1)
        beq.s   .si_set
        tst.b   sfx_prio
        beq.s   .si_set
        tst.b   d2
        beq.s   .si_skip
.si_set:
        move.l  d0,CH_SAMP_PTR(a1)
        move.l  d1,CH_SAMP_LEN(a1)
        clr.l   CH_LOOP_PTR(a1)
        clr.l   CH_LOOP_LEN(a1)
        clr.w   CH_POS_INT(a1)
        clr.w   CH_POS_FRAC(a1)
        move.b  d2,sfx_prio
        move.b  #1,CH_ACTIVE(a1)
        addq.w  #1,sfx_play_cnt
.si_skip:
        move.w  (a7)+,sr
.si_ret:
        movem.l (a7)+,d0-d2/a0-a1
        rts

; Wrapper aliases used by engine
audio_vbl_tick:
        bra.w   dma_vbl_tick
audio_play_song:
        bra.w   dma_play_song
audio_stop:
        bra.w   dma_stop_music

aud_mus_ptr:    dc.l    0
aud_sfx_ptr:    dc.l    0
aud_vol_ptr:    dc.l    0
aud_ring_ptr:   dc.l    0
ch_table:       dcb.b   6*CH_SIZE,0
MIX_CENTER:     dcb.b   128,0
