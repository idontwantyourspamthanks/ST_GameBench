; mlm_snd.s - Fast STE DMA 4-channel MOD + 2-voice SFX + Speech mixer for Mega Lo Mania
; Assembled with: vasmm68k_mot -Fbin -m68000 -o build/snd_dma.bin src/mlm_snd.s
;
; Memory layout ($0cd000..$0cffff):
;   $0cd000..$0ce3ff : VOL_TBL (20 * 256 = 5120 bytes: (s8 * vol * 3) >> 8)
;   $0ce400..$0ce5ff : MIX_TMP (512-byte linear scratch buffer)
;   $0ce800..$0cefff : RING (2048-byte STE DMA ring buffer, 12517 Hz mono)
;   $0cf000..$0cffff : mlm_snd.s code & state

VOL_TBL    equ $0cd000
MIX_TMP    equ $0ce400
RING       equ $0ce800
RING_END   equ $0cf000
RING_SZ    equ 2048
RING_MASK  equ $07ff
LEAD       equ 512              ; samples kept ahead of DMA read pointer
MAX_MIX    equ 512              ; max samples produced per VBL (must fit MIX_TMP)

SFX_BASE   equ $0a6000          ; AMIGASFX.BIN loaded here
MOD_BASE   equ $0cf010          ; longword: pointer to MODMUSIC.BIN (set by boot)
SAV_DMA    equ $0d5026          ; byte: set by tos_in when DMA paused during GEMDOS

; Game audio flags in d1_MLM
FLG_MUSIC  equ $af7c            ; word: 1 = Music ON
FLG_SFX    equ $af7e            ; word: 1 = SFX ON
FLG_SPEECH equ $af80            ; word: 1 = Speech ON
FLG_SPMUTE equ $af82            ; word: 0 = Speech unmuted

        org     $0cf000

        ; Jump table ($0cf000..$0cf00f)
        bra.w   snd_init        ; $0cf000: init VOL_TBL + RING + MOD (DMA stays OFF during intro)
        bra.w   snd_vbl         ; $0cf004: VBL tick (MOD + fast per-channel mix into DMA ring)
        bra.w   snd_play_sfx    ; $0cf008: d0.w = SFX ID
        bra.w   snd_play_speech ; $0cf00c: a0 = PCM ptr, d0.l = length

mod_base_ptr: dc.l 0            ; $0cf010: filled by mlm_boot.s
snd_active:   dc.w 0            ; $0cf014: 0 during W.MOD intro, 1 in-game
write_idx:    dc.w 0            ; $0cf016: ring buffer write offset (0..2047)

; MOD sequencer state
mod_sample:   dc.l 0            ; pointer to sample 4 PCM data
mod_songlen:  dc.w 12
mod_speed:    dc.w 7
mod_tick:     dc.w 0
mod_songpos:  dc.w 0
mod_row:      dc.w 0

; 4 MOD channels: 16 bytes each
; +0: pos_int.w, +2: pos_frac.w, +4: step_int.w, +6: step_frac.w, +8: vol.w, +10: active.w, +12: cmd.b, +13: param.b
ch_state:     dcb.b 64,0

; 2 SFX voices: 8 bytes each (+0: ptr.l, +4: rem.l)
sfx_voices:   dcb.b 16,0
sfx_rr:       dc.w 0

; 1 Speech voice: (+0: ptr.l, +4: rem.l)
sp_ptr:       dc.l 0
sp_rem:       dc.l 0

; ---- $0cf000: snd_init ----
; Builds VOL_TBL, clears RING, inits MOD state. Keeps STE DMA OFF until intro ends.
snd_init:
        movem.l d0-d4/a0-a1,-(a7)
        clr.b   $ffff8901.w             ; keep DMA OFF during W.MOD intro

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

        ; Clear RING
        lea     RING.l,a0
        move.w  #(RING_SZ/4)-1,d0
.clr:   clr.l   (a0)+
        dbra    d0,.clr

        clr.w   write_idx
        clr.w   snd_active
        clr.l   sp_ptr
        clr.l   sp_rem
        bset.b  #0,$484.w               ; speech idle bit = 1
        lea     sfx_voices(pc),a0
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+

        ; Build VOL_TBL[0..19][0..255]: (s8 * vol * 3) >> 8
        lea     VOL_TBL.l,a0
        moveq   #0,d1                   ; vol = 0..19
.vt_v:  moveq   #0,d2                   ; u8 = 0..255
.vt_s:  move.b  d2,d0
        ext.w   d0                      ; s8 (-128..127)
        muls.w  d1,d0
        move.w  d0,d3
        add.w   d0,d0
        add.w   d3,d0                   ; * 3
        asr.w   #8,d0
        move.b  d0,(a0)+
        addq.w  #1,d2
        cmpi.w  #256,d2
        blo.s   .vt_s
        addq.w  #1,d1
        cmpi.w  #20,d1
        blo.s   .vt_v

        ; Init MOD state
        movea.l mod_base_ptr(pc),a0
        move.l  a0,d0
        beq.s   .no_mod
        moveq   #0,d0
        move.b  950(a0),d0
        move.w  d0,mod_songlen
        lea     952(a0),a1
        moveq   #0,d1
        subq.w  #1,d0
        bmi.s   .got_pat
.mp:    cmp.b   (a1),d1
        bhs.s   .mpn
        move.b  (a1),d1
.mpn:   addq.l  #1,a1
        dbra    d0,.mp
.got_pat:
        addq.w  #1,d1
        mulu.w  #1024,d1
        addi.l  #1084,d1
        lea     0(a0,d1.l),a1
        move.l  a1,mod_sample
.no_mod:
        move.w  #7,mod_speed
        clr.w   mod_tick
        clr.w   mod_songpos
        clr.w   mod_row
        lea     ch_state(pc),a0
        moveq   #15,d0
.cch:   clr.l   (a0)+
        dbra    d0,.cch

        movem.l (a7)+,d0-d4/a0-a1
        rts

; ---- $0cf004: snd_vbl ----
snd_vbl:
        movem.l d0-d7/a0-a6,-(a7)

        ; Gate on snd_active (stay off during W.MOD intro)
        tst.w   snd_active
        bne.w   .active
        tst.w   $40f6.w
        bne.s   .go_act
        tst.w   $17a74.l
        beq.w   .done
.go_act:
        move.w  #1,snd_active
        ; Silence YM2149 tone/noise channels (preserve Port A/B)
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

        ; Start continuous 12,517 Hz mono STE DMA loop ($0ce800..$0cf000)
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
        move.b  #$81,$ffff8921.w        ; 12517 Hz, 8-bit signed mono
        move.b  #$03,$ffff8901.w        ; play + loop

.active:
        ; Debounced DMA resume after GEMDOS pause
        tst.b   SAV_DMA.l
        beq.s   .dma_ok
        subq.b  #1,SAV_DMA.l
        bne.w   .done                   ; stay silent across back-to-back GEMDOS loads
        lea     RING.l,a0
        move.w  #(RING_SZ/4)-1,d0
.zring: clr.l   (a0)+
        dbra    d0,.zring
        clr.w   write_idx
        move.b  #$03,$ffff8901.w
.dma_ok:
        ; Step MOD sequencer 1 tick per VBL when game music is active
        tst.w   $009bca.l
        beq.s   .no_mod_step
        tst.w   FLG_MUSIC.l
        beq.s   .no_mod_step
        bsr.w   mod_step_vbl
.no_mod_step:

        ; Read DMA play pointer (double-read)
        lea     $ffff8909.w,a0
.rd:    movep.l 0(a0),d1
        movep.l 0(a0),d2
        cmp.l   d1,d2
        bne.s   .rd
        lsr.l   #8,d1
        subi.l  #RING,d1
        andi.l  #RING_MASK,d1           ; read_idx (0..2047)

        ; target = (read_idx + LEAD) & RING_MASK
        move.w  d1,d2
        addi.w  #LEAD,d2
        andi.w  #RING_MASK,d2
        move.w  write_idx(pc),d3
        sub.w   d3,d2
        andi.w  #RING_MASK,d2
        andi.w  #$fffe,d2               ; even sample count
        beq.w   .done
        cmpi.w  #MAX_MIX,d2
        bls.s   .ok_cnt
        move.w  #MAX_MIX,d2
.ok_cnt:
        move.w  d2,-(a7)                ; save todo on stack

        ; Clear MIX_TMP[0..todo-1]
        lea     MIX_TMP.l,a0
        move.w  d2,d0
        lsr.w   #2,d0
        beq.s   .clr_w
        subq.w  #1,d0
.clr_l: clr.l   (a0)+
        dbra    d0,.clr_l
.clr_w: btst    #1,d2
        beq.s   .clr_done
        clr.w   (a0)+
.clr_done:

        ; --- Pass 1: 4 MOD channels at 6258 Hz (todo/2 pairs) ---
        tst.w   $009bca.l
        beq.w   .skip_mod
        tst.w   FLG_MUSIC.l
        beq.w   .skip_mod
        movea.l mod_sample(pc),a0
        cmpa.w  #0,a0
        beq.w   .skip_mod

        move.w  (a7),d7
        lsr.w   #1,d7
        subq.w  #1,d7                   ; pair_cnt - 1
        lea     ch_state(pc),a3
        moveq   #3,d6                   ; 4 channels (first active writes, rest add)
        moveq   #0,d0
        clr.w   -(a7)                   ; wrote_first flag = 0

.ch_loop:
        tst.w   10(a3)                  ; active?
        beq.w   .ch_next
        move.w  8(a3),d1                ; vol (0..19)
        beq.w   .ch_next
        lsl.w   #8,d1
        lea     VOL_TBL.l,a1
        adda.w  d1,a1                   ; VOL_TBL + vol*256
        lea     MIX_TMP.l,a2
        move.w  0(a3),d2                ; pos_int
        move.w  2(a3),d1                ; pos_frac
        move.w  4(a3),d4                ; step_int
        move.w  6(a3),d3                ; step_frac
        move.w  d7,d5                   ; loop count

        tst.w   (a7)
        bne.s   .add_ch
        move.w  #1,(a7)
.wr_lp: move.b  0(a0,d2.w),d0
        move.b  0(a1,d0.w),d0
        move.b  d0,(a2)+
        move.b  d0,(a2)+
        add.w   d3,d1
        addx.w  d4,d2
        cmpi.w  #7722,d2
        blo.s   .wr_nw
        subi.w  #2868,d2
.wr_nw: dbra    d5,.wr_lp
        bra.s   .ch_save

.add_ch:
        move.b  0(a0,d2.w),d0
        move.b  0(a1,d0.w),d0
        add.b   d0,(a2)+
        add.b   d0,(a2)+
        add.w   d3,d1
        addx.w  d4,d2
        cmpi.w  #7722,d2
        blo.s   .ad_nw
        subi.w  #2868,d2
.ad_nw: dbra    d5,.add_ch

.ch_save:
        move.w  d2,0(a3)
        move.w  d1,2(a3)
        moveq   #0,d0
.ch_next:
        adda.w  #16,a3
        dbra    d6,.ch_loop
        addq.l  #2,a7                   ; pop wrote_first

.skip_mod:
        ; --- Pass 2: 2 SFX voices (1:1 @ 12517 Hz) ---
        tst.w   FLG_SFX.l
        beq.s   .skip_sfx
        lea     sfx_voices(pc),a3
        moveq   #1,d6
.sfx_v: move.l  4(a3),d5                ; rem
        beq.s   .sfx_n
        move.w  (a7),d4                 ; todo
        ext.l   d4
        cmp.l   d4,d5
        bhs.s   .sfx_go
        move.l  d5,d4
.sfx_go:
        sub.l   d4,4(a3)
        movea.l (a3),a0
        lea     MIX_TMP.l,a2
        subq.w  #1,d4
.sfx_lp:
        move.b  (a0)+,d0
        asr.b   #1,d0
        move.b  (a2),d1
        add.b   d0,d1
        bvc.s   .sfx_ok
        smi     d1
        addi.b  #$80,d1
.sfx_ok:
        move.b  d1,(a2)+
        dbra    d4,.sfx_lp
        move.l  a0,(a3)
.sfx_n: addq.l  #8,a3
        dbra    d6,.sfx_v
.skip_sfx:

        ; --- Pass 3: 1 Speech voice (1:1 @ 12517 Hz) ---
        tst.w   FLG_SPEECH.l
        beq.s   .sp_idle
        tst.w   FLG_SPMUTE.l
        bne.s   .sp_idle
        move.l  sp_rem(pc),d5
        beq.s   .sp_idle
        move.w  (a7),d4
        ext.l   d4
        cmp.l   d4,d5
        bhs.s   .sp_go
        move.l  d5,d4
.sp_go: sub.l   d4,sp_rem
        movea.l sp_ptr(pc),a0
        lea     MIX_TMP.l,a2
        subq.w  #1,d4
.sp_lp: move.b  (a0)+,d0
        move.b  (a2),d1
        add.b   d0,d1
        bvc.s   .sp_ok
        smi     d1
        addi.b  #$80,d1
.sp_ok: move.b  d1,(a2)+
        dbra    d4,.sp_lp
        move.l  a0,sp_ptr
        tst.l   sp_rem
        bne.s   .skip_sp
.sp_idle:
        bset.b  #0,$484.w               ; signal speech finished to $00b8cc
.skip_sp:

        ; --- Pass 4: Copy MIX_TMP (todo bytes) -> RING[write_idx] ---
        move.w  (a7)+,d2                ; pop todo (even)
        move.w  write_idx(pc),d3
        move.w  #RING_SZ,d4
        sub.w   d3,d4                   ; space before wrap (even)
        lea     MIX_TMP.l,a0
        lea     RING.l,a1
        adda.w  d3,a1

        cmp.w   d2,d4
        bhs.s   .one_span
        ; Span 1: d4 bytes, Span 2: (d2 - d4) bytes at RING
        move.w  d2,d5
        sub.w   d4,d5                   ; span2
        lsr.w   #1,d4
        subq.w  #1,d4
.cp1:   move.w  (a0)+,(a1)+
        dbra    d4,.cp1
        lea     RING.l,a1
        move.w  d5,write_idx
        lsr.w   #1,d5
        subq.w  #1,d5
.cp2:   move.w  (a0)+,(a1)+
        dbra    d5,.cp2
        bra.s   .done

.one_span:
        move.w  d3,d0
        add.w   d2,d0
        andi.w  #RING_MASK,d0
        move.w  d0,write_idx
        lsr.w   #1,d2
        subq.w  #1,d2
.cp0:   move.w  (a0)+,(a1)+
        dbra    d2,.cp0

.done:  movem.l (a7)+,d0-d7/a0-a6
        rts

; ---- mod_step_vbl: advance ProTracker sequencer 1 tick ----
mod_step_vbl:
        movea.l mod_base_ptr(pc),a0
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
        addi.l  #1084,d1
        lea     0(a0,d1.l),a2           ; row pointer

        lea     ch_state(pc),a3
        moveq   #3,d7
.row_ch:
        move.b  (a2)+,d0                ; b0
        move.b  (a2)+,d1                ; b1
        move.b  (a2)+,d2                ; b2
        move.b  (a2)+,d3                ; b3

        andi.w  #$0f,d0
        lsl.w   #8,d0
        andi.w  #$ff,d1
        or.w    d1,d0                   ; period

        move.b  d2,d4
        andi.b  #$0f,d4                 ; cmd
        move.b  d4,12(a3)
        move.b  d3,13(a3)               ; param

        tst.w   d0
        beq.s   .chk_f
        ; Trigger note at 6258 Hz (half of 12517 Hz): step = (9285642 / period) << 2
        move.l  #9285642,d1
        divu.w  d0,d1
        andi.l  #$ffff,d1
        lsl.l   #2,d1
        clr.l   0(a3)                   ; pos_int = 0, pos_frac = 0
        move.l  d1,4(a3)                ; step_int:step_frac
        move.w  #19,8(a3)               ; vol = 19
        move.w  #1,10(a3)               ; active = 1

.chk_f: cmpi.b  #$0f,d4                 ; Fxx: set speed
        bne.s   .nxt_ch
        andi.w  #$ff,d3
        beq.s   .nxt_ch
        cmpi.w  #32,d3
        bhs.s   .nxt_ch
        move.w  d3,mod_speed
.nxt_ch:
        adda.w  #16,a3
        dbra    d7,.row_ch
        bra.s   .adv

.fx_tick:
        lea     ch_state(pc),a3
        moveq   #3,d7
.ft_ch: cmpi.b  #$0a,12(a3)             ; A0x: volume slide down
        bne.s   .ft_n
        move.b  13(a3),d0
        andi.w  #$0f,d0
        sub.w   d0,8(a3)
        bpl.s   .ft_n
        clr.w   8(a3)
.ft_n:  adda.w  #16,a3
        dbra    d7,.ft_ch

.adv:   addq.w  #1,mod_tick
        move.w  mod_tick(pc),d0
        cmp.w   mod_speed(pc),d0
        blo.s   .rts
        clr.w   mod_tick
        addq.w  #1,mod_row
        cmpi.w  #64,mod_row
        blo.s   .rts
        clr.w   mod_row
        addq.w  #1,mod_songpos
        move.w  mod_songpos(pc),d0
        cmp.w   mod_songlen(pc),d0
        blo.s   .rts
        clr.w   mod_songpos
.rts:   rts

; ---- $0cf008: snd_play_sfx (d0.w = SFX ID) ----
snd_play_sfx:
        movem.l d0-d2/a0-a1,-(a7)
        tst.w   FLG_SFX.l
        beq.s   .done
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
.play:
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
        tst.l   12(a1)
        beq.s   .v1
        eori.w  #1,sfx_rr
        beq.s   .v0
.v1:    addq.l  #8,a1
.v0:    move.l  a0,(a1)+
        move.l  d2,(a1)
.done:  movem.l (a7)+,d0-d2/a0-a1
        rts

sfx_id_map:
        dc.w    $00
        dc.w    $83,$84,$8b,$8c         ; soldier deaths (epochs 1-6 & unarmed/def)
        dc.w    $6b,$6c,$6d             ; vehicle/mech deaths & explosions
        dc.w    $97,$98,$99             ; saucer impact explosions
        dc.w    $77,$78,$79             ; building/tower destroyed
        dc.w    $9a,$9b,$9c             ; nuke detonation
        dc.w    $8d,$8e                 ; melee hits (stick / thud)
        dc.w    $91,$68,$67             ; bow/sling, catapult, musket
        dc.w    $70,$71,$72,$73         ; cannon / artillery
        dc.w    $86                     ; aircraft machine gun
        dc.w    $7a,$7b,$7c             ; laser / laser defence
        dc.w    $74,$6a,$6f,$87         ; cannon def, MG def, missile def, missile launch
        dc.w    $94,$95,$96             ; saucer laser fire
        dc.w    $76,$75                 ; biplane flyby, jet flyby
        dc.w    $6e,$92,$93             ; ambient battle grunts/hits
        dc.w    -1
sfx_idx_tbl:
        dc.b    6                       ; $00 -> stick1 (UI click)
        dc.b    8,18,19,8               ; $83,$84,$8b,$8c -> GRUNT1d, harearg2B, harearg3b, GRUNT1d
        dc.b    1,1,1                   ; $6b,$6c,$6d -> xplo
        dc.b    1,1,1                   ; $97,$98,$99 -> xplo
        dc.b    1,1,16                  ; $77,$78,$79 -> xplo, xplo, lomg1b
        dc.b    1,16,12                 ; $9a,$9b,$9c -> xplo, lomg1b, tymp
        dc.b    6,17                    ; $8d,$8e -> stick1, stub2
        dc.b    7,11,9                  ; $91,$68,$67 -> throw, wwind2, musk
        dc.b    0,0,0,0                 ; $70..$73 -> cannon2
        dc.b    3                       ; $86 -> machinegun
        dc.b    4,4,4                   ; $7a..$7c -> laser2b
        dc.b    0,3,2,2                 ; $74,$6a,$6f,$87 -> cannon2, machinegun, missile1d, missile1d
        dc.b    4,4,4                   ; $94..$96 -> laser2b
        dc.b    5,11                    ; $76,$75 -> spit2, wwind2
        dc.b    8,6,17                  ; $6e,$92,$93 -> GRUNT1d, stick1, stub2
        even

; ---- $0cf00c: snd_play_speech (a0 = PCM ptr, d0.l = length) ----
snd_play_speech:
        tst.w   FLG_SPEECH.l
        beq.s   .idle
        tst.w   FLG_SPMUTE.l
        bne.s   .idle
        tst.l   d0
        beq.s   .idle
        bclr.b  #0,$484.w               ; speech busy (cleared until sp_rem == 0)
        move.l  a0,sp_ptr
        move.l  d0,sp_rem
        rts
.idle:  bset.b  #0,$484.w
        rts
