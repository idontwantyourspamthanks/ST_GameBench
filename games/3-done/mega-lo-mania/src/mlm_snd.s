; mlm_snd.s - Stereo STE DMA (12.5 / 25 kHz) 4-ch Amiga MOD + 2-voice panned SFX + Speech mixer
; Assembled with: vasmm68k_mot -Fbin -m68000 -o build/snd_dma.bin src/mlm_snd.s
;
; Memory layout:
;   $0a4e00..$0a5eff : VOL_TBL (17 * 256 = 4352 B: (s8 * v * 3) >> 7 for v=0..16)
;   $0a6000..$0ccae7 : AMIGASFX.BIN + MODMUSIC.BIN
;   $0cd000..$0cdfff : RING (4096 B interleaved stereo 8-bit signed DMA ring buffer)
;   $0ce000..$0ce7ff : MIX_TMP (2048 B linear interleaved stereo scratch buffer)
;   $0ce800..$0cf6ff : mlm_snd.s code & state (max 3840 B)

VOL_TBL    equ $0a4e00
RING       equ $0cd000
RING_END   equ $0ce000
RING_SZ    equ 4096
RING_MASK  equ $0fff
MIX_TMP    equ $0ce000

SFX_BASE   equ $0a6000          ; AMIGASFX.BIN loaded here
SAV_DMA    equ $0d5026          ; byte: set by tos_in when DMA paused during GEMDOS
SND_RATE_25K equ $0d53d1        ; byte: $ff = 25033 Hz stereo, 0 = 12517 Hz stereo

; Game audio flags in d1_MLM
FLG_MUSIC  equ $af7c            ; word: 1 = Music ON
FLG_SFX    equ $af7e            ; word: 1 = SFX ON
FLG_SPEECH equ $af80            ; word: 1 = Speech ON
FLG_SPMUTE equ $af82            ; word: 0 = Speech unmuted

        org     $0ce800

        ; Jump table ($0ce800..$0ce817)
        bra.w   snd_init            ; $0ce800: init VOL_TBL + RING + MODMUSIC (DMA OFF until intro)
        bra.w   snd_vbl             ; $0ce804: VBL tick (MOD + L-R-R-L stereo + panned SFX + speech)
        bra.w   snd_play_sfx        ; $0ce808: d0.w = SFX ID (a0 may be sector ptr)
        bra.w   snd_play_speech     ; $0ce80c: a0 = PCM ptr, d0.l = length
        bra.w   snd_start_intro_mod ; $0ce810: a0 = WARINTRO.MOD ptr -> start stereo DMA immediately
        bra.w   snd_stop_intro_mod  ; $0ce814: stop intro MOD, switch cleanly to MODMUSIC.BIN

mod_base_ptr: dc.l 0            ; $0ce818: filled by mlm_boot.s (MODMUSIC.BIN)
cur_mod_ptr:  dc.l 0            ; active MOD pointer
snd_active:   dc.w 0            ; 0=idle/off, 1=in-game, 2=WARINTRO.MOD intro
dma_started:  dc.w 0            ; 1 once continuous DMA loop is running
dma_kick:     dc.w 0            ; 1 to pre-fill RING[0..lead-1] before starting DMA
write_idx:    dc.w 0            ; ring buffer write byte offset (0..4095, multiple of 4)
lead_bytes:   dc.w 1024         ; 1024 @ 12.5k stereo, 2048 @ 25k stereo
max_mix_b:    dc.w 1024         ; 1024 @ 12.5k stereo, 2048 @ 25k stereo
step_shift:   dc.w 3            ; 3 @ 12.5k (6.25k MOD), 2 @ 25k (12.5k MOD)

; MOD sequencer state
mod_songlen:  dc.w 12
mod_speed:    dc.w 6
mod_tick:     dc.w 0
mod_songpos:  dc.w 0
mod_row:      dc.w 0
mod_pat_base: dc.l 0
mod_brk_flag: dc.w 0
mod_brk_row:  dc.w 0

; 31-entry sample table (16 B each = 496 B):
; +0: ptr.l, +4: len.w, +6: loop_end.w, +8: loop_len.w, +10: def_vol.w, +12: pad.l
samp_tbl:     dcb.b 31*16,0

; 4 MOD channels (24 B each = 96 B):
; +0: samp_ptr.l, +4: pos_int.w, +6: pos_frac.w, +8: step_int.w, +10: step_frac.w,
; +12: end.w, +14: loop_len.w, +16: vol.w (0..64), +18: active.w, +20: cmd.b, +21: param.b, +22: pad.w
ch_state:     dcb.b 4*24,0

; 2 SFX voices (12 B each = 24 B): +0: ptr.l, +4: rem.l, +8: pan.w (0..4), +10: pad.w
sfx_voices:   dcb.b 24,0
sfx_rr:       dc.w 0

; 1 Speech voice
sp_ptr:       dc.l 0
sp_rem:       dc.l 0

; ---- $0ce800: snd_init ----
snd_init:
        movem.l d0-d4/a0-a1,-(a7)
        clr.b   $ffff8901.w             ; keep DMA OFF until intro MOD or game starts

        ; Falcon 030 DMA sound crossbar init (bus-error guarded, replaces FPATCH.PRG)
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        move.l  $0008.w,d4
        movea.l a7,a1
        lea     .fb_err(pc),a0
        move.l  a0,$0008.w
        tst.w   $ffff8930.w
        move.w  #$0001,$ffff8930.w      ; DMAPLAY -> DAC (no handshake)
        clr.w   $ffff8932.w
        clr.w   $ffff8934.w
        clr.b   $ffff8936.w
        move.b  #$03,$ffff8937.w        ; Adder input = matrix
        clr.w   $ffff893a.w
        clr.b   $ffff8920.w
.fb_err:
        movea.l a1,a7
        move.l  d4,$0008.w
        move.w  (a7)+,sr

        ; Configure rate parameters from SND_RATE_25K
        tst.b   SND_RATE_25K.l
        beq.s   .r12k
        move.w  #2048,lead_bytes
        move.w  #2048,max_mix_b
        move.w  #2,step_shift
        bra.s   .r_ok
.r12k:  move.w  #1024,lead_bytes
        move.w  #1024,max_mix_b
        move.w  #3,step_shift
.r_ok:
        bsr.w   clear_ring
        clr.w   snd_active
        clr.w   dma_started
        clr.w   dma_kick
        clr.l   sp_ptr
        clr.l   sp_rem
        bset.b  #0,$484.w               ; speech idle bit = 1
        lea     sfx_voices(pc),a0
        moveq   #5,d0
.csfx:  clr.l   (a0)+
        dbra    d0,.csfx

        ; Build VOL_TBL[0..16][0..255]: (s8 * v * 3) >> 7
        lea     VOL_TBL.l,a0
        moveq   #0,d1                   ; v = 0..16
.vt_v:  moveq   #0,d2                   ; u8 = 0..255
.vt_s:  move.b  d2,d0
        ext.w   d0                      ; s8 (-128..127)
        muls.w  d1,d0
        move.w  d0,d3
        add.w   d0,d0
        add.w   d3,d0                   ; * 3
        asr.w   #7,d0
        move.b  d0,(a0)+
        addq.w  #1,d2
        cmpi.w  #256,d2
        blo.s   .vt_s
        addq.w  #1,d1
        cmpi.w  #17,d1
        blo.s   .vt_v

        ; Pre-parse in-game MODMUSIC.BIN
        movea.l mod_base_ptr(pc),a0
        cmpa.w  #0,a0
        beq.s   .no_m
        bsr.w   mod_parse
.no_m:  movem.l (a7)+,d0-d4/a0-a1
        rts

; ---- Helper: zero RING & reset write_idx ----
clear_ring:
        lea     RING.l,a0
        move.w  #(RING_SZ/4)-1,d0
.zr:    clr.l   (a0)+
        dbra    d0,.zr
        clr.w   write_idx
        rts

; ---- Helper: silence YM2149 tone/noise (preserve Port A/B drive/RS-232 bits) ----
silence_ym:
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        move.b  #7,$ffff8800.w
        move.b  $ffff8800.w,d0
        ori.b   #$3f,d0
        move.b  #7,$ffff8800.w
        move.b  d0,$ffff8802.w
        move.b  #8,$ffff8800.w
        clr.b   $ffff8802.w
        move.b  #9,$ffff8800.w
        clr.b   $ffff8802.w
        move.b  #10,$ffff8800.w
        clr.b   $ffff8802.w
        move.w  (a7)+,sr
        rts

; ---- Helper: start continuous stereo STE DMA loop ----
start_dma_hw:
        tst.w   dma_started
        bne.s   .sd_dn
        bsr.s   silence_ym
        bsr.s   clear_ring
        clr.b   $ffff8901.w
        move.l  #RING,d0
        move.b  d0,$ffff8907.w
        lsr.l   #8,d0
        move.b  d0,$ffff8905.w
        lsr.l   #8,d0
        move.b  d0,$ffff8903.w
        move.l  #RING_END,d0
        move.b  d0,$ffff8913.w
        lsr.l   #8,d0
        move.b  d0,$ffff8911.w
        lsr.l   #8,d0
        move.b  d0,$ffff890f.w
        move.b  #$01,d0                 ; 12517 Hz, 8-bit signed STEREO
        tst.b   SND_RATE_25K.l
        beq.s   .sd_r
        move.b  #$02,d0                 ; 25033 Hz, 8-bit signed STEREO
.sd_r:  move.b  d0,$ffff8921.w
        move.b  #$03,$ffff8901.w        ; play + loop
        move.w  #1,dma_started
.sd_dn: rts

; ---- Helper: parse 31-sample ProTracker M.K. MOD at a0 ----
mod_parse:
        movem.l d0-d5/a0-a3,-(a7)
        move.l  a0,cur_mod_ptr
        moveq   #0,d0
        move.b  950(a0),d0
        move.w  d0,mod_songlen
        ; Scan all 128 order bytes for max pattern index
        lea     952(a0),a1
        moveq   #0,d1
        moveq   #127,d2
.mp:    cmp.b   (a1),d1
        bhs.s   .mpn
        move.b  (a1),d1
.mpn:   addq.l  #1,a1
        dbra    d2,.mp
        addq.w  #1,d1
        mulu.w  #1024,d1
        addi.l  #1084,d1
        lea     1084(a0),a2
        move.l  a2,mod_pat_base
        lea     0(a0,d1.l),a2           ; first sample PCM data ptr

        lea     20(a0),a1               ; sample headers (30 B each)
        lea     samp_tbl(pc),a3
        moveq   #30,d5                  ; 31 samples
.sp_lp:
        move.l  a2,(a3)+                ; +0: ptr.l
        moveq   #0,d0
        move.w  22(a1),d0               ; length in words
        add.l   d0,d0                   ; bytes
        move.l  d0,d4                   ; total bytes to advance a2
        cmpi.l  #$7fff,d0
        bls.s   .sl_ok
        move.w  #$7fff,d0
.sl_ok: move.w  d0,(a3)+                ; +4: len.w
        moveq   #0,d1
        move.w  26(a1),d1               ; loop start words
        add.l   d1,d1
        moveq   #0,d2
        move.w  28(a1),d2               ; loop len words
        add.l   d2,d2
        cmpi.l  #2,d2
        bls.s   .no_lp
        move.l  d1,d3
        add.l   d2,d3                   ; loop_end
        cmp.l   d0,d3
        bls.s   .le_ok
        move.l  d0,d3
        move.l  d3,d2
        sub.l   d1,d2
        bpl.s   .le_ok
        moveq   #0,d2
.le_ok: move.w  d3,(a3)+                ; +6: loop_end.w
        move.w  d2,(a3)+                ; +8: loop_len.w
        bra.s   .s_vol
.no_lp: move.w  d0,(a3)+                ; +6: loop_end = len
        clr.w   (a3)+                   ; +8: loop_len = 0
.s_vol: moveq   #0,d0
        move.b  25(a1),d0               ; default volume (0..64)
        cmpi.w  #64,d0
        bls.s   .sv_ok
        moveq   #64,d0
.sv_ok: move.w  d0,(a3)+                ; +10: def_vol.w
        clr.l   (a3)+                   ; +12: pad
        adda.l  d4,a2                   ; next sample PCM start
        lea     30(a1),a1
        dbra    d5,.sp_lp

        move.w  #6,mod_speed
        clr.w   mod_tick
        clr.w   mod_songpos
        clr.w   mod_row
        clr.w   mod_brk_flag
        clr.w   mod_brk_row
        lea     ch_state(pc),a0
        moveq   #(4*24/4)-1,d0
.cch:   clr.l   (a0)+
        dbra    d0,.cch
        movem.l (a7)+,d0-d5/a0-a3
        rts

; ---- $0ce810: snd_start_intro_mod (a0 = WARINTRO.MOD ptr) ----
snd_start_intro_mod:
        movem.l d0-d1/a0-a1,-(a7)
        move.w  #0,snd_active           ; pause mixer while parsing
        bsr.w   mod_parse
        bsr.w   start_dma_hw
        move.w  #2,snd_active           ; intro MOD active
        movem.l (a7)+,d0-d1/a0-a1
        rts

; ---- $0ce814: snd_stop_intro_mod ----
snd_stop_intro_mod:
        movem.l d0-d1/a0-a1,-(a7)
        move.w  #0,snd_active
        bsr.w   clear_ring
        movea.l mod_base_ptr(pc),a0
        cmpa.w  #0,a0
        beq.s   .si_dn
        bsr.w   mod_parse
        move.w  #7,mod_speed
.si_dn: move.w  #1,snd_active           ; ready for in-game music/SFX/speech
        movem.l (a7)+,d0-d1/a0-a1
        rts

; ---- $0ce804: snd_vbl ----
snd_vbl:
        movem.l d0-d7/a0-a6,-(a7)

        ; Gate on snd_active
        move.w  snd_active(pc),d0
        bne.s   .active
        tst.w   $40f6.w
        bne.s   .go_act
        tst.w   $17a74.l
        beq.w   .done
.go_act:
        move.w  #1,snd_active
        bsr.w   start_dma_hw

.active:
        ; Debounced DMA resume after GEMDOS pause: pre-fill RING before starting DMA!
        tst.b   SAV_DMA.l
        beq.s   .dma_ok
        subq.b  #1,SAV_DMA.l
        bne.w   .done                   ; stay silent across back-to-back GEMDOS loads
        bsr.w   clear_ring
        move.w  #1,dma_kick             ; start $ffff8901=$03 AFTER Pass 4 fills RING[0..lead-1]
.dma_ok:
        ; Step MOD sequencer 1 tick/VBL when intro active OR in-game music enabled
        cmpi.w  #2,snd_active
        beq.s   .do_step
        tst.w   $009bca.l
        beq.s   .no_mod_step
        tst.w   FLG_MUSIC.l
        beq.s   .no_mod_step
.do_step:
        bsr.w   mod_step_vbl
.no_mod_step:

        ; If resuming DMA after GEMDOS pause, fill RING[0..lead_bytes-1] before reading $ff8909
        tst.w   dma_kick
        beq.s   .rd_dma
        move.w  lead_bytes(pc),d2
        bra.s   .ok_cnt
.rd_dma:
        ; Read DMA play pointer (double-read)
        lea     $ffff8909.w,a0
.rd:    movep.l 0(a0),d1
        movep.l 0(a0),d2
        cmp.l   d1,d2
        bne.s   .rd
        lsr.l   #8,d1
        subi.l  #RING,d1
        andi.l  #RING_MASK,d1           ; read_idx (0..4095)

        ; todo = ((read_idx + lead_bytes) - write_idx) & RING_MASK & ~3
        move.w  d1,d2
        add.w   lead_bytes(pc),d2
        andi.w  #RING_MASK,d2
        move.w  write_idx(pc),d3
        sub.w   d3,d2
        andi.w  #RING_MASK,d2
        andi.w  #$fffc,d2               ; multiple of 4 bytes (2 stereo frames)
        beq.w   .done
        cmp.w   max_mix_b(pc),d2
        bls.s   .ok_cnt
        move.w  max_mix_b(pc),d2
.ok_cnt:
        move.w  d2,-(a7)                ; save todo bytes on stack

        ; Clear MIX_TMP[0..todo-1]
        lea     MIX_TMP.l,a0
        move.w  d2,d0
        lsr.w   #2,d0
        subq.w  #1,d0
.clr_l: clr.l   (a0)+
        dbra    d0,.clr_l

        ; --- Pass 1: 4 MOD channels in authentic Amiga L-R-R-L stereo ---
        cmpi.w  #2,snd_active
        beq.s   .do_mod
        tst.w   $009bca.l
        beq.w   .skip_mod
        tst.w   FLG_MUSIC.l
        beq.w   .skip_mod
.do_mod:
        move.w  (a7),d7
        lsr.w   #2,d7
        subq.w  #1,d7                   ; (todo / 4) - 1 stereo pairs
        lea     ch_state(pc),a3
        moveq   #0,d6                   ; channel index 0..3
        moveq   #0,d0

.ch_loop:
        tst.w   18(a3)                  ; active?
        beq.w   .ch_next
        movea.l 0(a3),a0                ; samp_ptr
        cmpa.w  #0,a0
        beq.w   .ch_next
        move.w  16(a3),d1               ; vol (0..64)
        addq.w  #2,d1
        lsr.w   #2,d1                   ; 0..16
        beq.w   .ch_next
        cmpi.w  #16,d1
        bls.s   .v_ok
        moveq   #16,d1
.v_ok:  lsl.w   #8,d1
        lea     VOL_TBL.l,a1
        adda.w  d1,a1                   ; VOL_TBL + v*256
        lea     MIX_TMP.l,a2
        ; Amiga L-R-R-L panning: ch 0,3 -> Left (+0), ch 1,2 -> Right (+1)
        cmpi.w  #1,d6
        beq.s   .ch_r
        cmpi.w  #2,d6
        bne.s   .ch_lr
.ch_r:  addq.l  #1,a2
.ch_lr:
        move.w  4(a3),d2                ; pos_int
        move.w  6(a3),d1                ; pos_frac
        move.w  8(a3),d4                ; step_int
        move.w  10(a3),d3               ; step_frac
        move.w  d7,d5                   ; pair count - 1
        move.w  12(a3),a4               ; end (unsigned)
        move.w  14(a3),a5               ; loop_len (0 if one-shot)
        moveq   #0,d0

.ml_lp: move.b  0(a0,d2.w),d0
        move.b  0(a1,d0.w),d0
        add.b   d0,0(a2)
        add.b   d0,2(a2)
        addq.l  #4,a2
        add.w   d3,d1
        addx.w  d4,d2
        cmp.w   a4,d2
        blo.s   .ml_nw
        move.w  a5,d0
        cmpi.w  #2,d0
        bls.s   .ml_stop
        sub.w   d0,d2
        moveq   #0,d0
        bra.s   .ml_nw
.ml_stop:
        clr.w   18(a3)
        bra.s   .ch_next
.ml_nw: dbra    d5,.ml_lp

        move.w  d2,4(a3)
        move.w  d1,6(a3)
.ch_next:
        lea     24(a3),a3
        addq.w  #1,d6
        cmpi.w  #4,d6
        blo.w   .ch_loop

.skip_mod:
        ; Intro mode skips in-game SFX & speech
        cmpi.w  #2,snd_active
        beq.w   .copy_ring

        ; --- Pass 2: 2 SFX voices with Sector-X Stereo Panning ---
        tst.w   FLG_SFX.l
        beq.w   .skip_sfx
        lea     sfx_voices(pc),a3
        moveq   #1,d6
.sfx_v: move.l  4(a3),d5                ; rem bytes (at 12.5 kHz)
        beq.w   .sfx_n
        move.w  (a7),d4                 ; todo bytes
        ext.l   d4
        lsr.l   #1,d4                   ; stereo frames = todo / 2
        tst.b   SND_RATE_25K.l
        beq.s   .sf_12
        lsr.l   #1,d4                   ; at 25k: 2 stereo frames per source byte
.sf_12: cmp.l   d4,d5
        bhs.s   .sfx_go
        move.l  d5,d4
.sfx_go:
        sub.l   d4,4(a3)
        movea.l (a3),a0
        lea     MIX_TMP.l,a2
        move.w  8(a3),d7                ; pan 0..4
        subq.w  #1,d4
.sfx_lp:
        move.b  (a0)+,d0
        ; Compute L in d2.b, R in d3.b via shift gains
        move.b  d0,d2
        asr.b   #1,d2                   ; half = s>>1
        move.b  d2,d3                   ; default center L=R=s>>1
        cmpi.w  #2,d7
        beq.s   .sp_ok
        cmpi.w  #0,d7
        bne.s   .sp_1
        asr.b   #2,d3                   ; pan 0 (far L): L=s>>1, R=s>>3
        bra.s   .sp_ok
.sp_1:  cmpi.w  #1,d7
        bne.s   .sp_3
        move.b  d0,d3                   ; pan 1 (mid L): L=s>>1, R=(s>>2)+(s>>3)
        asr.b   #2,d3
        move.b  d3,d1
        asr.b   #1,d1
        add.b   d1,d3
        bra.s   .sp_ok
.sp_3:  cmpi.w  #3,d7
        bne.s   .sp_4
        move.b  d0,d2                   ; pan 3 (mid R): L=(s>>2)+(s>>3), R=s>>1
        asr.b   #2,d2
        move.b  d2,d1
        asr.b   #1,d1
        add.b   d1,d2
        bra.s   .sp_ok
.sp_4:  asr.b   #2,d2                   ; pan 4 (far R): L=s>>3, R=s>>1
.sp_ok:
        ; Saturating add L
        move.b  (a2),d1
        add.b   d2,d1
        bvc.s   .sl1
        smi     d1
        addi.b  #$80,d1
.sl1:   move.b  d1,(a2)+
        ; Saturating add R
        move.b  (a2),d1
        add.b   d3,d1
        bvc.s   .sr1
        smi     d1
        addi.b  #$80,d1
.sr1:   move.b  d1,(a2)+
        ; Duplicate stereo frame on 25 kHz DMA
        tst.b   SND_RATE_25K.l
        beq.s   .s_ndup
        move.b  -2(a2),(a2)+
        move.b  -2(a2),(a2)+
.s_ndup:
        dbra    d4,.sfx_lp
        move.l  a0,(a3)
.sfx_n: lea     12(a3),a3
        dbra    d6,.sfx_v
.skip_sfx:

        ; --- Pass 3: 1 Speech voice (centered stereo) ---
        tst.w   FLG_SPEECH.l
        beq.s   .sp_idle
        tst.w   FLG_SPMUTE.l
        bne.s   .sp_idle
        move.l  sp_rem(pc),d5
        beq.s   .sp_idle
        move.w  (a7),d4
        ext.l   d4
        lsr.l   #1,d4
        tst.b   SND_RATE_25K.l
        beq.s   .sp_12
        lsr.l   #1,d4
.sp_12: cmp.l   d4,d5
        bhs.s   .sp_go
        move.l  d5,d4
.sp_go: sub.l   d4,sp_rem
        movea.l sp_ptr(pc),a0
        lea     MIX_TMP.l,a2
        subq.w  #1,d4
.sp_lp: move.b  (a0)+,d0
        move.b  (a2),d1
        add.b   d0,d1
        bvc.s   .sp_l
        smi     d1
        addi.b  #$80,d1
.sp_l:  move.b  d1,(a2)+
        move.b  (a2),d1
        add.b   d0,d1
        bvc.s   .sp_r
        smi     d1
        addi.b  #$80,d1
.sp_r:  move.b  d1,(a2)+
        tst.b   SND_RATE_25K.l
        beq.s   .sp_nd
        move.b  -2(a2),(a2)+
        move.b  -2(a2),(a2)+
.sp_nd: dbra    d4,.sp_lp
        move.l  a0,sp_ptr
        tst.l   sp_rem
        bne.s   .copy_ring
.sp_idle:
        bset.b  #0,$484.w               ; signal speech finished to $00b8cc

.copy_ring:
        ; --- Pass 4: Copy MIX_TMP (todo bytes) -> RING[write_idx] ---
        move.w  (a7)+,d2                ; pop todo (multiple of 4)
        move.w  write_idx(pc),d3
        move.w  #RING_SZ,d4
        sub.w   d3,d4                   ; space before wrap
        lea     MIX_TMP.l,a0
        lea     RING.l,a1
        adda.w  d3,a1

        cmp.w   d2,d4
        bhs.s   .one_span
        move.w  d2,d5
        sub.w   d4,d5
        lsr.w   #2,d4
        subq.w  #1,d4
.cp1:   move.l  (a0)+,(a1)+
        dbra    d4,.cp1
        lea     RING.l,a1
        move.w  d5,write_idx
        lsr.w   #2,d5
        subq.w  #1,d5
.cp2:   move.l  (a0)+,(a1)+
        dbra    d5,.cp2
        bra.s   .done

.one_span:
        move.w  d3,d0
        add.w   d2,d0
        andi.w  #RING_MASK,d0
        move.w  d0,write_idx
        lsr.w   #2,d2
        subq.w  #1,d2
.cp0:   move.l  (a0)+,(a1)+
        dbra    d2,.cp0

.done:  tst.w   dma_kick
        beq.s   .ret
        clr.w   dma_kick
        move.b  #$03,$ffff8901.w        ; start DMA now that RING[0..lead-1] is pre-filled
.ret:   movem.l (a7)+,d0-d7/a0-a6
        rts

; ---- mod_step_vbl: advance ProTracker sequencer 1 tick ----
mod_step_vbl:
        movea.l cur_mod_ptr(pc),a0
        cmpa.w  #0,a0
        beq.w   .rts
        tst.w   mod_tick
        bne.w   .fx_tick

        ; Tick 0: read row
        move.w  mod_songpos(pc),d0
        moveq   #0,d1
        lea     952(a0),a2
        move.b  0(a2,d0.w),d1           ; pattern index
        mulu.w  #1024,d1
        moveq   #0,d0
        move.w  mod_row(pc),d0
        lsl.w   #4,d0                   ; row * 16
        add.l   d0,d1
        movea.l mod_pat_base(pc),a2
        adda.l  d1,a2

        clr.w   mod_brk_flag
        lea     ch_state(pc),a3
        moveq   #3,d7
.row_ch:
        move.b  (a2)+,d0                ; b0
        move.b  (a2)+,d1                ; b1
        move.b  (a2)+,d2                ; b2
        move.b  (a2)+,d3                ; b3

        ; sample number = (b0 & $f0) | (b2 >> 4)
        move.b  d0,d4
        andi.w  #$f0,d4
        move.b  d2,d5
        lsr.b   #4,d5
        andi.w  #$0f,d5
        or.w    d5,d4                   ; 0..31

        ; period = ((b0 & $0f) << 8) | b1
        andi.w  #$0f,d0
        lsl.w   #8,d0
        andi.w  #$ff,d1
        or.w    d1,d0

        move.b  d2,d5
        andi.b  #$0f,d5                 ; cmd
        move.b  d5,20(a3)
        move.b  d3,21(a3)               ; param

        tst.w   d4
        beq.s   .chk_per
        cmpi.w  #31,d4
        bhi.s   .chk_per
        subq.w  #1,d4
        lsl.w   #4,d4                   ; * 16
        lea     samp_tbl(pc),a1
        adda.w  d4,a1
        move.l  0(a1),0(a3)             ; samp_ptr
        move.w  6(a1),12(a3)            ; end = loop_end
        move.w  8(a1),14(a3)            ; loop_len
        move.w  10(a1),16(a3)           ; vol = def_vol

.chk_per:
        tst.w   d0
        beq.s   .chk_fx
        cmpi.w  #113,d0
        bhs.s   .p_ok
        move.w  #113,d0
.p_ok:  move.l  #4642821,d1
        divu.w  d0,d1
        andi.l  #$ffff,d1
        move.w  step_shift(pc),d0
        lsl.l   d0,d1
        clr.l   4(a3)                   ; pos_int = 0, pos_frac = 0
        move.l  d1,8(a3)                ; step_int:step_frac
        move.w  #1,18(a3)               ; active = 1

.chk_fx:
        andi.w  #$ff,d3
        cmpi.b  #$0c,d5                 ; Cxx: set volume
        bne.s   .fx_d
        cmpi.w  #64,d3
        bls.s   .cv_ok
        moveq   #64,d3
.cv_ok: move.w  d3,16(a3)
        bra.s   .nxt_ch
.fx_d:  cmpi.b  #$0d,d5                 ; Dxx: pattern break (BCD row)
        bne.s   .fx_f
        move.w  d3,d0
        lsr.w   #4,d0
        mulu.w  #10,d0
        andi.w  #$0f,d3
        add.w   d3,d0
        cmpi.w  #64,d0
        blo.s   .dr_ok
        moveq   #0,d0
.dr_ok: move.w  d0,mod_brk_row
        move.w  #1,mod_brk_flag
        bra.s   .nxt_ch
.fx_f:  cmpi.b  #$0f,d5                 ; Fxx: set speed (1..31)
        bne.s   .nxt_ch
        tst.w   d3
        beq.s   .nxt_ch
        cmpi.w  #32,d3
        bhs.s   .nxt_ch
        move.w  d3,mod_speed
.nxt_ch:
        lea     24(a3),a3
        dbra    d7,.row_ch
        bra.s   .adv

.fx_tick:
        lea     ch_state(pc),a3
        moveq   #3,d7
.ft_ch: cmpi.b  #$0a,20(a3)             ; Axy: volume slide
        bne.s   .ft_n
        move.b  21(a3),d0
        move.b  d0,d1
        lsr.b   #4,d1
        andi.w  #$0f,d1                 ; slide up
        beq.s   .ft_dn
        add.w   d1,16(a3)
        cmpi.w  #64,16(a3)
        bls.s   .ft_n
        move.w  #64,16(a3)
        bra.s   .ft_n
.ft_dn: andi.w  #$0f,d0                 ; slide down
        sub.w   d0,16(a3)
        bpl.s   .ft_n
        clr.w   16(a3)
.ft_n:  lea     24(a3),a3
        dbra    d7,.ft_ch

.adv:   addq.w  #1,mod_tick
        move.w  mod_tick(pc),d0
        cmp.w   mod_speed(pc),d0
        blo.s   .rts
        clr.w   mod_tick
        tst.w   mod_brk_flag
        beq.s   .adv_r
        clr.w   mod_brk_flag
        move.w  mod_brk_row(pc),mod_row
        bra.s   .adv_s
.adv_r: addq.w  #1,mod_row
        cmpi.w  #64,mod_row
        blo.s   .rts
        clr.w   mod_row
.adv_s: addq.w  #1,mod_songpos
        move.w  mod_songpos(pc),d0
        cmp.w   mod_songlen(pc),d0
        blo.s   .rts
        clr.w   mod_songpos
.rts:   rts

; ---- $0ce808: snd_play_sfx (d0.w = SFX ID; a0 optionally sector ptr) ----
snd_play_sfx:
        movem.l d0-d4/a0-a2,-(a7)
        tst.w   FLG_SFX.l
        beq.w   .done

        ; Derive Sector-X stereo pan (0..4; default 2=center)
        moveq   #2,d3
        tst.w   d0
        beq.s   .got_pan                ; UI click -> center
        cmpi.w  #4,$017a74.l
        bne.s   .got_pan
        move.l  a0,d4
        lea     $022f8e.l,a1
        moveq   #15,d2
.chk_s: cmp.l   (a1)+,d4
        beq.s   .use_a0
        dbra    d2,.chk_s
        move.l  $017a7c.l,d4
        beq.s   .got_pan
        movea.l d4,a0
.use_a0:
        move.w  $402(a0),d2
        andi.w  #3,d2
        lea     pan_col_tbl(pc),a1
        move.b  0(a1,d2.w),d3
        andi.w  #$00ff,d3
.got_pan:
        lea     sfx_id_map(pc),a0
        moveq   #0,d1
.find:  move.w  (a0)+,d2
        bmi.s   .done
        cmp.w   d2,d0
        beq.s   .found
        addq.w  #1,d1
        bra.s   .find
.found:
        lea     sfx_idx_tbl(pc),a0
        move.b  0(a0,d1.w),d1
        andi.w  #$ff,d1
        lea     SFX_BASE.l,a0
        cmp.w   (a0),d1
        bhs.s   .done
        lsl.w   #3,d1
        lea     2(a0,d1.w),a1
        move.l  (a1)+,d0
        move.l  (a1),d2
        adda.l  d0,a0

        lea     sfx_voices(pc),a1
        tst.l   4(a1)
        beq.s   .v0
        tst.l   16(a1)
        beq.s   .v1
        eori.w  #1,sfx_rr
        beq.s   .v0
.v1:    lea     12(a1),a1
.v0:    move.l  a0,(a1)+
        move.l  d2,(a1)+
        move.w  d3,(a1)
.done:  movem.l (a7)+,d0-d4/a0-a2
        rts

pan_col_tbl:
        dc.b    0,1,3,4
sfx_id_map:
        dc.w    $00
        dc.w    $83,$84,$8b,$8c         ; soldier deaths
        dc.w    $6b,$6c,$6d             ; vehicle/mech deaths & explosions
        dc.w    $97,$98,$99             ; saucer impact explosions
        dc.w    $77,$78,$79             ; building/tower destroyed
        dc.w    $9a,$9b,$9c             ; nuke detonation
        dc.w    $8d,$8e                 ; melee hits
        dc.w    $91,$68,$67             ; bow/sling, catapult, musket
        dc.w    $70,$71,$72,$73         ; cannon / artillery
        dc.w    $86                     ; aircraft machine gun
        dc.w    $7a,$7b,$7c             ; laser / laser defence
        dc.w    $74,$6a,$6f,$87         ; cannon/MG/missile def & launch
        dc.w    $94,$95,$96             ; saucer laser fire
        dc.w    $76,$75                 ; biplane/jet flyby
        dc.w    $6e,$92,$93             ; ambient battle grunts/hits
        dc.w    -1
sfx_idx_tbl:
        dc.b    6                       ; $00 -> stick1 (UI click)
        dc.b    8,18,19,8
        dc.b    1,1,1
        dc.b    1,1,1
        dc.b    1,1,16
        dc.b    1,16,12
        dc.b    6,17
        dc.b    7,11,9
        dc.b    0,0,0,0
        dc.b    3
        dc.b    4,4,4
        dc.b    0,3,2,2
        dc.b    4,4,4
        dc.b    5,11
        dc.b    8,6,17
        even

; ---- $0ce80c: snd_play_speech (a0 = PCM ptr, d0.l = length) ----
snd_play_speech:
        tst.w   FLG_SPEECH.l
        beq.s   .idle
        tst.w   FLG_SPMUTE.l
        bne.s   .idle
        tst.l   d0
        beq.s   .idle
        bclr.b  #0,$484.w               ; speech busy
        move.l  a0,sp_ptr
        move.l  d0,sp_rem
        tst.b   SAV_DMA.l
        beq.s   .sp_ok
        move.b  #1,SAV_DMA.l            ; resume DMA next VBL after on-demand .SPL cmd_read
.sp_ok: rts
.idle:  bset.b  #0,$484.w
        rts
