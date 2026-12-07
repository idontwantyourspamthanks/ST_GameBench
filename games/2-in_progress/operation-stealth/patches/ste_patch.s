; ============================================================================
; Operation Stealth — 1 MB Atari STe Enhancement Patch (ste_patch.s)
; Appended to DELPHINE.PRG TEXT at +$18550 (100% PC-relative code + local vars)
; ============================================================================

DMA_CTRL        equ     $ffff8901
DMA_START_HI    equ     $ffff8903
DMA_START_MID   equ     $ffff8905
DMA_START_LO    equ     $ffff8907
DMA_CUR_HI      equ     $ffff8909
DMA_CUR_MID     equ     $ffff890b
DMA_CUR_LO      equ     $ffff890d
DMA_END_HI      equ     $ffff890f
DMA_END_MID     equ     $ffff8911
DMA_END_LO      equ     $ffff8913
DMA_MODE        equ     $ffff8921
MW_DATA         equ     $ffff8922
MW_MASK         equ     $ffff8924

; 12517 Hz / 50 Hz = 250 stereo sample pairs per VBL = 500 bytes per half-buffer
HALF_SAMPLES    equ     250
HALF_BYTES      equ     500
RING_BYTES      equ     1000
POOL_BYTES      equ     68*1024         ; 64 KB instruments + 4 KB DMA ring/align

; ---------------------------------------------------------------------------
; Fixed Jump / Flag Table at PATCH_BASE ($18550)
; ---------------------------------------------------------------------------
patch_table:
        bra.w   ste_init                ; +$00: hooked at 0x05f80
        bra.w   ste_play_song           ; +$04: hooked at 0x0453a
        bra.w   ste_stop_song           ; +$08: hooked at 0x045a2
        bra.w   ste_fade_song           ; +$0c: hooked at 0x045b8
        bra.w   ste_exit_sound          ; +$10: hooked at 0x045f2
        bra.w   ste_play_sample         ; +$14: hooked at 0x08626
        bra.w   ste_blitter_copy32k     ; +$18: (Milestone 5)
        bra.w   ste_fade_hook           ; +$1c: (Milestone 5)
        bra.w   ste_load_insts          ; +$20: hooked at 0x0489a (end of loadSong)
story_mode_flag:
        dc.w    1                       ; +$24: 1 = Story Mode ON, 0 = Full Mode
audio_mode_flag:
        dc.w    0                       ; +$26: 0 = Music+SFX, 1 = SFX only, 2 = Mute
maze_skip_req:
        dc.w    0                       ; +$28: 1 = F6 skip requested in LABY/EGOU
has_ste_dma:
        dc.w    0                       ; +$2a: 1 if STe/MegaSTE/Falcon DMA detected
has_blitter:
        dc.w    0                       ; +$2c: 1 if Blitter detected

; ---------------------------------------------------------------------------
; Internal State
; ---------------------------------------------------------------------------
saved_a4:       dc.l    0
saved_a5:       dc.l    0
pool_ptr:       dc.l    0               ; 64 KB sample pool
ring_ptr:       dc.l    0               ; 1000-byte DMA ring (even-aligned)
ring_half:      dc.w    0               ; 0 or 1: next half to fill
vbl_installed:  dc.w    0
old_vbl:        dc.l    0
f6_deb:         dc.b    0
f7_deb:         dc.b    0
f8_deb:         dc.b    0
                even

; Music sequencer state
mus_active:     dc.w    0               ; 1 = playing
mus_song_ptr:   dc.l    0               ; pointer to SONG in RAM (-$288(a4))
mus_pat_base:   dc.l    0               ; SONG + $258
mus_num_orders: dc.w    0
mus_cur_order:  dc.w    0
mus_cur_row:    dc.w    0
mus_speed:      dc.w    6               ; VBLs per row
mus_tick_cnt:   dc.w    0
mus_fade_vol:   dc.w    64              ; 0..64 master music volume
mus_fading:     dc.w    0               ; 1 = fading out

; 15 instruments: ptr.l (4), len.l (4), rep_start.l (4), rep_len.l (4), vol.w (2), pad.w (2) = 20B each
inst_table:     ds.b    15*20

; 4 music channels:
;   +0.l  sample_ptr (0 = silent)
;   +4.l  pos_fp (16.16 fixed point)
;   +8.l  step_fp (16.16 fixed point)
;   +12.l end_fp (length << 16)
;   +16.l rep_start_fp
;   +20.l rep_len_fp (0 = no loop)
;   +24.w vol (0..64)
;   +26.w period
;   +28.b inst_idx
;   +29.b effect
;   +30.b param
;   +31.b pad
CH_SIZE         equ     32
mus_ch:         ds.b    4*CH_SIZE

; 2 SFX channels (same 32-byte layout, simple oneshot/loop)
sfx_ch:         ds.b    2*CH_SIZE
sfx_next:       dc.w    0

; ---------------------------------------------------------------------------
; ste_mw_write: Send 11-bit LMC1992 Microwire command in d0.w (bus-error safe)
; ---------------------------------------------------------------------------
ste_mw_write:
        movem.l d1/a0-a2,-(a7)
        movea.l $8.w,a1
        lea     .mw_berr(pc),a0
        move.l  a0,$8.w
        movea.l a7,a2
        move.w  #$07ff,MW_MASK.w
        move.w  d0,MW_DATA.w
        move.w  #128,d1
.mw_dly:
        nop
        dbra    d1,.mw_dly
        move.w  #512,d1
.mw_wait:
        cmpi.w  #$07ff,MW_MASK.w
        beq.s   .mw_done
        dbra    d1,.mw_wait
.mw_berr:
        movea.l a2,a7
.mw_done:
        move.l  a1,$8.w
        movem.l (a7)+,d1/a0-a2
        rts

; ---------------------------------------------------------------------------
; ste_falcon_xbar: Bus-error-safe Falcon DMA sound crossbar init (TOS 4.0x)
; ---------------------------------------------------------------------------
ste_falcon_xbar:
        movem.l a0-a2,-(a7)
        movea.l $8.w,a1
        lea     .fx_berr(pc),a0
        move.l  a0,$8.w
        movea.l a7,a2
        tst.w   $ffff8930.w
        move.w  #$0001,$ffff8930.w      ; DMAPLAY -> DAC, 25.175 MHz
        clr.w   $ffff8932.w
        clr.w   $ffff8934.w
        clr.b   $ffff8936.w
        move.b  #$03,$ffff8937.w        ; DAC receives PSG + DMA
        clr.w   $ffff893a.w
        clr.b   $ffff8920.w
.fx_berr:
        movea.l a2,a7
        move.l  a1,$8.w
        movem.l (a7)+,a0-a2
        rts

; ---------------------------------------------------------------------------
; ste_init: Called from 0x05f80 (initSound). Saves a4/a5, probes STe DMA & Blitter,
; Mallocs 68 KB pool+ring, inits Microwire + DMA ring, hooks $70.w VBL.
; ---------------------------------------------------------------------------
ste_init:
        movem.l d0-d7/a0-a6,-(a7)
        lea     saved_a4(pc),a0
        move.l  a4,(a0)
        lea     saved_a5(pc),a0
        move.l  a5,(a0)

        ; Call original init helpers ($b4(a5) and $30(a5)) so game timers/IO init
        jsr     $b4(a5)
        jsr     $30(a5)

        ; Probe STe DMA safely in Supervisor
        pea     .sup_init(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7

        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        beq.s   .init_done

        ; Malloc 68 KB (65536 inst pool + 1024 ring + slack)
        move.l  #POOL_BYTES,-(a7)
        move.w  #$48,-(a7)
        trap    #1
        addq.l  #6,a7
        tst.l   d0
        beq.s   .init_fail

        lea     pool_ptr(pc),a0
        move.l  d0,(a0)
        add.l   #65536,d0
        addq.l  #1,d0
        andi.l  #$fffffffe,d0
        lea     ring_ptr(pc),a0
        move.l  d0,(a0)

        ; Clear ring buffer
        movea.l d0,a0
        move.w  #(RING_BYTES/4)-1,d1
.clr_ring:
        clr.l   (a0)+
        dbra    d1,.clr_ring

        ; Start DMA loop & install VBL hook in Supervisor
        pea     .sup_start_dma(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
        bra.s   .init_done

.init_fail:
        lea     has_ste_dma(pc),a0
        clr.w   (a0)
.init_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

.sup_init:
        ; Probe DMA_MODE ($ffff8921) for STe/MegaSTE/Falcon
        movea.l $8.w,a1
        lea     .no_dma(pc),a0
        move.l  a0,$8.w
        movea.l a7,a2
        tst.b   DMA_MODE.w
        lea     has_ste_dma(pc),a0
        move.w  #1,(a0)
.no_dma:
        movea.l a2,a7
        move.l  a1,$8.w

        ; Probe Blitter ($ffff8a3c)
        movea.l $8.w,a1
        lea     .no_blt(pc),a0
        move.l  a0,$8.w
        movea.l a7,a2
        tst.b   $ffff8a3c.w
        lea     has_blitter(pc),a0
        move.w  #1,(a0)
.no_blt:
        movea.l a2,a7
        move.l  a1,$8.w

        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        beq.s   .sup_ret

        ; Init LMC1992 Microwire (master 0dB, L/R 0dB, bass/treble flat, mix DMA+YM)
        move.w  #$04c0|40,d0            ; Master volume 0dB
        bsr.w   ste_mw_write
        move.w  #$0540|20,d0            ; Left volume 0dB
        bsr.w   ste_mw_write
        move.w  #$0500|20,d0            ; Right volume 0dB
        bsr.w   ste_mw_write
        move.w  #$0480|6,d0             ; Treble flat
        bsr.w   ste_mw_write
        move.w  #$0440|6,d0             ; Bass flat
        bsr.w   ste_mw_write
        move.w  #$0401,d0               ; Mix: DMA + YM2149
        bsr.w   ste_mw_write
        bsr.w   ste_falcon_xbar
.sup_ret:
        rts

.sup_start_dma:
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        clr.b   DMA_CTRL.w
        nop
        nop
        move.l  ring_ptr(pc),d0
        move.b  d0,DMA_START_LO.w
        lsr.l   #8,d0
        move.b  d0,DMA_START_MID.w
        lsr.l   #8,d0
        move.b  d0,DMA_START_HI.w

        move.l  ring_ptr(pc),d0
        add.l   #RING_BYTES,d0
        move.b  d0,DMA_END_LO.w
        lsr.l   #8,d0
        move.b  d0,DMA_END_MID.w
        lsr.l   #8,d0
        move.b  d0,DMA_END_HI.w

        move.b  #$01,DMA_MODE.w         ; 12517 Hz stereo 8-bit signed
        move.b  #$03,DMA_CTRL.w         ; Enable + loop

        lea     vbl_installed(pc),a0
        tst.w   (a0)
        bne.s   .vbl_ok
        move.w  #1,(a0)
        lea     old_vbl(pc),a0
        move.l  $70.w,(a0)
        lea     ste_vbl_handler(pc),a0
        move.l  a0,$70.w
.vbl_ok:
        move.w  (a7)+,sr
        rts

; ---------------------------------------------------------------------------
; ste_exit_sound: Hooked at 0x045f2 (exitSound)
; ---------------------------------------------------------------------------
ste_exit_sound:
        movem.l d0-d1/a0,-(a7)
        lea     mus_active(pc),a0
        clr.w   (a0)
        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        beq.s   .ex_done
        pea     .sup_exit(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
.ex_done:
        movem.l (a7)+,d0-d1/a0
        rts

.sup_exit:
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        clr.b   DMA_CTRL.w
        lea     vbl_installed(pc),a0
        tst.w   (a0)
        beq.s   .ex_sup_done
        clr.w   (a0)
        move.l  old_vbl(pc),$70.w
.ex_sup_done:
        move.w  (a7)+,sr
        rts

; ---------------------------------------------------------------------------
; ste_load_insts: Hooked at 0x0489a (end of loadSong while SDSONS* is open!)
; ---------------------------------------------------------------------------
ste_load_insts:
        move.w  #$1,-$28c(a4)           ; original 0x0489a instruction
        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        beq.w   .li_ret
        movem.l d0-d7/a0-a6,-(a7)
        lea     mus_active(pc),a0
        clr.w   (a0)
        move.l  -$288(a4),d0
        beq.w   .li_done
        movea.l d0,a3
        cmpi.l  #$534f4e47,(a3)         ; 'SONG'
        bne.w   .li_done

        ; Load up to 15 .AMI instruments into pool_ptr (64 KB)
        movea.l pool_ptr(pc),a2
        move.l  a2,d6
        add.l   #65536,d6
        lea     inst_table(pc),a6
        lea     $14(a3),a1
        moveq   #14,d7
.inst_loop:
        clr.l   (a6)
        clr.l   4(a6)
        clr.l   8(a6)
        clr.l   12(a6)
        clr.w   16(a6)

        tst.b   (a1)
        beq.w   .inst_next

        movem.l d6-d7/a1-a3/a6,-(a7)
        move.l  a1,-(a7)
        jsr     $354(a5)
        addq.l  #4,a7
        movem.l (a7)+,d6-d7/a1-a3/a6
        tst.w   d0
        bmi.w   .inst_next

        move.w  d0,d5
        movea.l -$a04(a4),a0
        muls.w  #$1e,d0
        adda.w  d0,a0
        move.l  $12(a0),d3
        move.l  $16(a0),d4
        cmp.l   #24,d4
        blt.w   .inst_next

        move.l  a2,d0
        add.l   d4,d0
        cmp.l   d6,d0
        bgt.w   .inst_next

        movem.l d3-d7/a1-a3/a6,-(a7)
        move.l  a2,-(a7)
        move.w  d5,-(a7)
        jsr     $384(a5)
        addq.l  #6,a7
        movem.l (a7)+,d3-d7/a1-a3/a6

        lea     22(a2),a0
        move.l  a0,(a6)
        move.l  d4,d0
        sub.l   #22,d0
        move.l  d0,4(a6)
        moveq   #0,d1
        move.w  24(a1),d1
        cmp.w   #64,d1
        ble.s   .v_ok
        moveq   #64,d1
.v_ok:
        move.w  d1,16(a6)
        moveq   #0,d1
        move.w  26(a1),d1
        move.l  d1,8(a6)
        moveq   #0,d1
        move.w  28(a1),d1
        cmp.w   #1,d1
        ble.s   .no_rep
        add.l   d1,d1
        move.l  d1,12(a6)
        bra.s   .adv_pool
.no_rep:
        clr.l   12(a6)
.adv_pool:
        add.l   d4,a2
        move.l  a2,d0
        addq.l  #1,d0
        andi.l  #$fffffffe,d0
        movea.l d0,a2
.inst_next:
        adda.w  #30,a1
        adda.w  #20,a6
        dbra    d7,.inst_loop
.li_done:
        movem.l (a7)+,d0-d7/a0-a6
.li_ret:
        rts

; ---------------------------------------------------------------------------
; ste_play_song: Hooked at 0x0453a (playSong). Starts SoundFX sequencer.
; ---------------------------------------------------------------------------
ste_play_song:
        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        bne.s   .ps_ste
        rts
.ps_ste:
        movem.l d0-d7/a0-a6,-(a7)
        lea     mus_active(pc),a0
        clr.w   (a0)
        lea     mus_fading(pc),a0
        clr.w   (a0)
        lea     mus_fade_vol(pc),a0
        move.w  #64,(a0)

        lea     mus_ch(pc),a0
        move.w  #(4*CH_SIZE/4)-1,d0
.clr_ch:
        clr.l   (a0)+
        dbra    d0,.clr_ch

        tst.w   -$28c(a4)
        beq.w   .ps_done
        move.l  -$288(a4),d0
        beq.w   .ps_done
        movea.l d0,a3
        cmpi.l  #$534f4e47,(a3)
        bne.w   .ps_done

        lea     mus_song_ptr(pc),a0
        move.l  a3,(a0)
        lea     $258(a3),a0
        lea     mus_pat_base(pc),a1
        move.l  a0,(a1)

        moveq   #0,d0
        move.b  $1d6(a3),d0
        lea     mus_num_orders(pc),a0
        move.w  d0,(a0)
        lea     mus_cur_order(pc),a0
        clr.w   (a0)
        lea     mus_cur_row(pc),a0
        clr.w   (a0)

        move.w  4(a3),d0
        lsr.w   #8,d0
        lsr.w   #3,d0
        addq.w  #1,d0
        cmp.w   #2,d0
        bge.s   .spd_ok
        moveq   #2,d0
.spd_ok:
        cmp.w   #16,d0
        ble.s   .spd_ok2
        moveq   #16,d0
.spd_ok2:
        lea     mus_speed(pc),a0
        move.w  d0,(a0)
        lea     mus_tick_cnt(pc),a0
        move.w  #1,(a0)

        lea     mus_active(pc),a0
        move.w  #1,(a0)
        move.w  #1,-$28a(a4)
        clr.w   -$28e(a4)

.ps_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; ste_stop_song / ste_fade_song
; ---------------------------------------------------------------------------
ste_stop_song:
        lea     mus_active(pc),a0
        clr.w   (a0)
        clr.w   -$28e(a4)
        rts

ste_fade_song:
        lea     mus_fading(pc),a0
        move.w  #1,(a0)
        rts

; ---------------------------------------------------------------------------
; ste_play_sample: Hooked at 0x08626 (playSample).
; Stack on entry (C cdecl): 4(sp)=ch, 6(sp)=param, 8(sp)=repeat, 10(sp)=ptr, 14(sp)=size
; ---------------------------------------------------------------------------
ste_play_sample:
        movem.l d0-d2/a0-a2,-(a7)
        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        beq.w   .sps_done

        ; Check audio_mode_flag (2 = Mute)
        lea     audio_mode_flag(pc),a0
        cmpi.w  #2,(a0)
        beq.w   .sps_done

        ; Check param: 6(a7) + 24 saved = 30(a7) -> ch=28(sp), param=30(sp), rep=32(sp), ptr=34(sp), size=38(sp)
        tst.w   30(a7)
        bne.s   .sps_start
        ; Stop SFX channels
        lea     sfx_ch(pc),a0
        clr.l   (a0)
        clr.l   CH_SIZE(a0)
        bra.s   .sps_done

.sps_start:
        movea.l 34(a7),a1               ; data_ptr
        move.l  a1,d0
        beq.w   .sps_done
        move.l  38(a7),d1               ; size
        cmp.l   #24,d1
        ble.s   .sps_done

        ; Check if 22-byte 'APL\0' header is present
        cmpi.l  #$41504c00,(a1)
        bne.s   .raw_pcm
        lea     22(a1),a1
        sub.l   #22,d1
.raw_pcm:
        ; Pick SFX slot 0 or 1 alternating
        lea     sfx_next(pc),a0
        move.w  (a0),d0
        eor.w   #1,(a0)
        muls.w  #CH_SIZE,d0
        lea     sfx_ch(pc),a0
        adda.w  d0,a0

        move.l  a1,(a0)                 ; sample_ptr
        clr.l   4(a0)                   ; pos_fp = 0
        ; 11025 Hz / 12517 Hz = 0.8808 -> 57724 in 16.16 fixed point
        move.l  #57724,8(a0)            ; step_fp
        lsl.l   #8,d1
        lsl.l   #8,d1                   ; d1 << 16
        move.l  d1,12(a0)               ; end_fp
        clr.l   16(a0)                  ; rep_start_fp
        tst.w   32(a7)                  ; repeat?
        beq.s   .sps_noloop
        move.l  d1,20(a0)               ; rep_len_fp = full len
        bra.s   .sps_vol
.sps_noloop:
        clr.l   20(a0)
.sps_vol:
        move.w  #64,24(a0)

.sps_done:
        movem.l (a7)+,d0-d2/a0-a2
        rts

; ---------------------------------------------------------------------------
; ste_vbl_handler: Installed at $70.w. Calls hotkey poll + DMA audio mix,
; then jumps to original VBL vector.
; ---------------------------------------------------------------------------
ste_vbl_handler:
        movem.l d0-d7/a0-a6,-(a7)
        bsr.s   poll_hotkeys
        ; Mirror story_mode_flag -> global[0xfe] and maze_skip_req -> global[0xfd]
        move.l  saved_a4(pc),d0
        beq.s   .no_mirror
        movea.l d0,a0
        adda.l  #-$6aaa,a0
        move.w  story_mode_flag(pc),$1fc(a0)
        lea     maze_skip_req(pc),a1
        tst.w   (a1)
        beq.s   .no_mirror
        move.w  #1,$1fa(a0)
        clr.w   (a1)
.no_mirror:
        bsr.w   mix_dma_frame
        movem.l (a7)+,d0-d7/a0-a6
        move.l  old_vbl(pc),-(a7)
        rts

; Poll IKBD data register ($fffffc02) non-destructively for F6 ($40), F7 ($41), F8 ($42)
poll_hotkeys:
        move.b  $fffffc02.w,d0
        ; F6 ($40) -> maze_skip_req = 1
        cmp.b   #$40,d0
        bne.s   .chk_f6_rel
        lea     f6_deb(pc),a0
        tst.b   (a0)
        bne.s   .chk_f7
        move.b  #1,(a0)
        lea     maze_skip_req(pc),a0
        move.w  #1,(a0)
        bra.s   .chk_f7
.chk_f6_rel:
        cmp.b   #$c0,d0
        bne.s   .chk_f7
        lea     f6_deb(pc),a0
        clr.b   (a0)
.chk_f7:
        ; F7 ($41) -> toggle story_mode_flag
        cmp.b   #$41,d0
        bne.s   .chk_f7_rel
        lea     f7_deb(pc),a0
        tst.b   (a0)
        bne.s   .chk_f8
        move.b  #1,(a0)
        lea     story_mode_flag(pc),a0
        eor.w   #1,(a0)
        bra.s   .chk_f8
.chk_f7_rel:
        cmp.b   #$c1,d0
        bne.s   .chk_f8
        lea     f7_deb(pc),a0
        clr.b   (a0)
.chk_f8:
        ; F8 ($42) -> cycle audio_mode_flag (0 -> 1 -> 2 -> 0)
        cmp.b   #$42,d0
        bne.s   .chk_f8_rel
        lea     f8_deb(pc),a0
        tst.b   (a0)
        bne.s   .hk_done
        move.b  #1,(a0)
        lea     audio_mode_flag(pc),a0
        move.w  (a0),d1
        addq.w  #1,d1
        cmp.w   #3,d1
        blt.s   .f8_st
        moveq   #0,d1
.f8_st:
        move.w  d1,(a0)
        bra.s   .hk_done
.chk_f8_rel:
        cmp.b   #$c2,d0
        bne.s   .hk_done
        lea     f8_deb(pc),a0
        clr.b   (a0)
.hk_done:
        rts

; ---------------------------------------------------------------------------
; mix_dma_frame: Advance SoundFX sequencer + mix 250 stereo pairs into inactive half
; ---------------------------------------------------------------------------
mix_dma_frame:
        ; Determine which half of ring_ptr DMA is currently playing
        moveq   #0,d0
        move.b  DMA_CUR_HI.w,d0
        lsl.l   #8,d0
        move.b  DMA_CUR_MID.w,d0
        lsl.l   #8,d0
        move.b  DMA_CUR_LO.w,d0
        move.l  ring_ptr(pc),d1
        add.l   #HALF_BYTES,d1
        cmp.l   d1,d0
        blt.s   .dma_in_first
        ; DMA is in 2nd half -> fill 1st half (ring_ptr)
        movea.l ring_ptr(pc),a6
        bra.s   .got_buf
.dma_in_first:
        ; DMA is in 1st half -> fill 2nd half (ring_ptr + HALF_BYTES)
        movea.l d1,a6
.got_buf:

        ; Advance fade if fading
        lea     mus_fading(pc),a0
        tst.w   (a0)
        beq.s   .no_fade
        lea     mus_fade_vol(pc),a1
        subq.w  #1,(a1)
        bgt.s   .no_fade
        clr.w   (a1)
        clr.w   (a0)
        lea     mus_active(pc),a0
        clr.w   (a0)
.no_fade:

        ; Advance SoundFX sequencer if mus_active && audio_mode_flag == 0
        lea     audio_mode_flag(pc),a0
        tst.w   (a0)
        bne.s   .skip_seq
        lea     mus_active(pc),a0
        tst.w   (a0)
        beq.s   .skip_seq
        bsr.w   step_soundfx_seq
.skip_seq:

        ; If muted (audio_mode == 2), zero buffer and return
        lea     audio_mode_flag(pc),a0
        cmpi.w  #2,(a0)
        beq.s   .zero_buf

        ; Quick check: anything active?
        lea     mus_active(pc),a0
        tst.w   (a0)
        bne.s   .do_mix
        lea     sfx_ch(pc),a0
        tst.l   (a0)
        bne.s   .do_mix
        tst.l   CH_SIZE(a0)
        bne.s   .do_mix
.zero_buf:
        move.w  #(HALF_BYTES/4)-1,d0
.zloop:
        clr.l   (a6)+
        dbra    d0,.zloop
        rts

.do_mix:
        ; Clear 250 stereo word accumulators? Fast approach: zero output buffer,
        ; then add each active channel into (a6) with clamping, OR mix 250 samples in stack/pool.
        ; Using a 500-word (1000-byte) scratch L/R accumulator on stack or static is super fast!
        ; Even faster: zero the 500-byte output buffer? Wait: 8-bit add can overflow if not clamped.
        ; Let us use a 1000-byte (250 * 2 words) static scratch buffer `mix_acc`!
        lea     mix_acc(pc),a0
        move.w  #(HALF_SAMPLES)-1,d0
.clr_acc:
        clr.l   (a0)+                   ; clears L.w + R.w
        dbra    d0,.clr_acc

        ; Mix 4 music channels if audio_mode == 0 and mus_active != 0
        lea     audio_mode_flag(pc),a0
        tst.w   (a0)
        bne.s   .mix_sfx
        lea     mus_active(pc),a0
        tst.w   (a0)
        beq.s   .mix_sfx

        lea     mus_ch(pc),a0
        ; Ch 0 -> Left (+0), Ch 1 -> Right (+2), Ch 2 -> Right (+2), Ch 3 -> Left (+0)
        moveq   #0,d7                   ; offset 0 = Left
        bsr.s   mix_one_channel
        lea     mus_ch+CH_SIZE(pc),a0
        moveq   #2,d7                   ; offset 2 = Right
        bsr.s   mix_one_channel
        lea     mus_ch+2*CH_SIZE(pc),a0
        moveq   #2,d7                   ; offset 2 = Right
        bsr.s   mix_one_channel
        lea     mus_ch+3*CH_SIZE(pc),a0
        moveq   #0,d7                   ; offset 0 = Left
        bsr.s   mix_one_channel

.mix_sfx:
        lea     sfx_ch(pc),a0
        moveq   #4,d7                   ; 4 = Center (both L and R)
        bsr.s   mix_one_channel
        lea     sfx_ch+CH_SIZE(pc),a0
        moveq   #4,d7
        bsr.s   mix_one_channel

        ; Clamp mix_acc (250 L.w, R.w) -> output (a6) bytes
        lea     mix_acc(pc),a0
        move.w  #HALF_SAMPLES-1,d0
        moveq   #127,d3
        move.w  #-128,d4
.clamp_loop:
        move.w  (a0)+,d1                ; Left
        asr.w   #1,d1                   ; /2 headroom
        cmp.w   d3,d1
        ble.s   .l_min
        move.w  d3,d1
        bra.s   .l_ok
.l_min:
        cmp.w   d4,d1
        bge.s   .l_ok
        move.w  d4,d1
.l_ok:
        move.b  d1,(a6)+

        move.w  (a0)+,d2                ; Right
        asr.w   #1,d2
        cmp.w   d3,d2
        ble.s   .r_min
        move.w  d3,d2
        bra.s   .r_ok
.r_min:
        cmp.w   d4,d2
        bge.s   .r_ok
        move.w  d4,d2
.r_ok:
        move.b  d2,(a6)+
        dbra    d0,.clamp_loop
        rts

; Mix one channel (a0) into mix_acc; d7 = 0 (L), 2 (R), 4 (Center)
mix_one_channel:
        move.l  (a0),d0                 ; sample_ptr
        beq.w   .moc_ret
        movea.l d0,a1                   ; a1 = PCM base
        move.l  4(a0),d1                ; pos_fp
        move.l  8(a0),d2                ; step_fp
        move.l  12(a0),d3               ; end_fp
        move.w  24(a0),d4               ; vol (0..64)
        beq.w   .moc_adv_only           ; volume 0 -> just advance pos
        lea     mix_acc(pc),a2
        cmp.w   #4,d7
        beq.s   .moc_center
        adda.w  d7,a2                   ; +0 (L) or +2 (R)
        move.w  #HALF_SAMPLES-1,d5
.moc_loop:
        cmp.l   d3,d1
        blt.s   .moc_sample
        ; Reached end: check loop
        move.l  20(a0),d6               ; rep_len_fp
        beq.w   .moc_stop
        move.l  16(a0),d1               ; pos_fp = rep_start_fp
        add.l   d1,d6
        move.l  d6,d3                   ; end_fp = rep_start + rep_len
        move.l  d3,12(a0)
        cmp.l   d3,d1
        bge.s   .moc_stop
.moc_sample:
        move.l  d1,d0
        swap    d0                      ; integer index
        move.b  (a1,d0.w),d6
        ext.w   d6
        muls.w  d4,d6                   ; * vol (0..64)
        asr.w   #6,d6                   ; / 64
        add.w   d6,(a2)
        addq.l  #4,a2
        add.l   d2,d1
        dbra    d5,.moc_loop
        move.l  d1,4(a0)
        rts

.moc_center:
        move.w  #HALF_SAMPLES-1,d5
.mocc_loop:
        cmp.l   d3,d1
        blt.s   .mocc_sample
        move.l  20(a0),d6
        beq.w   .moc_stop
        move.l  16(a0),d1
        add.l   d1,d6
        move.l  d6,d3
        move.l  d3,12(a0)
        cmp.l   d3,d1
        bge.s   .moc_stop
.mocc_sample:
        move.l  d1,d0
        swap    d0
        move.b  (a1,d0.w),d6
        ext.w   d6
        add.w   d6,(a2)+
        add.w   d6,(a2)+
        add.l   d2,d1
        dbra    d5,.mocc_loop
        move.l  d1,4(a0)
        rts

.moc_adv_only:
        move.l  d2,d0
        mulu.w  #HALF_SAMPLES,d0
        add.l   d0,d1
        cmp.l   d3,d1
        blt.s   .moc_save
        move.l  20(a0),d6
        beq.w   .moc_stop
        move.l  16(a0),d1
.moc_save:
        move.l  d1,4(a0)
        rts

.moc_stop:
        clr.l   (a0)
.moc_ret:
        rts

; ---------------------------------------------------------------------------
; step_soundfx_seq: Advance SoundFX 1.3 pattern/row once per VBL
; ---------------------------------------------------------------------------
step_soundfx_seq:
        lea     mus_tick_cnt(pc),a0
        subq.w  #1,(a0)
        bgt.w   .seq_effects            ; not a new row yet -> run per-tick effects

        move.w  mus_speed(pc),(a0)      ; reset tick counter
        movea.l mus_song_ptr(pc),a1
        move.w  mus_cur_order(pc),d0
        moveq   #0,d1
        adda.w  #$1d8,a1
        move.b  (a1,d0.w),d1            ; pattern index
        mulu.w  #1024,d1
        movea.l mus_pat_base(pc),a2
        adda.l  d1,a2                   ; a2 = pattern base
        move.w  mus_cur_row(pc),d0
        lsl.w   #4,d0                   ; row * 16 bytes
        adda.w  d0,a2                   ; a2 = row[0..3]

        lea     mus_ch(pc),a3
        moveq   #3,d7                   ; 4 channels
.row_loop:
        move.w  (a2)+,d0                ; period (or $fffe note off, $fffd PIC)
        move.b  (a2)+,d1                ; (inst << 4) | effect
        move.b  (a2)+,d2                ; param
        move.b  d1,d3
        and.b   #$0f,d3
        move.b  d3,29(a3)               ; effect
        move.b  d2,30(a3)               ; param

        cmp.w   #$fffe,d0
        bne.s   .chk_note
        clr.l   (a3)                    ; note off -> silence channel
        bra.w   .next_ch
.chk_note:
        tst.w   d0
        beq.s   .chk_fx_only
        cmp.w   #90,d0
        blt.s   .chk_fx_only

        ; Extract inst index (1..15 -> 0..14)
        moveq   #0,d3
        move.b  d1,d3
        lsr.b   #4,d3
        beq.s   .keep_inst
        subq.w  #1,d3
        move.b  d3,28(a3)
        bra.s   .got_inst
.keep_inst:
        moveq   #0,d3
        move.b  28(a3),d3
.got_inst:
        mulu.w  #20,d3
        lea     inst_table(pc),a4
        adda.w  d3,a4
        move.l  (a4),d4                 ; sample_ptr
        beq.s   .next_ch

        move.l  d4,(a3)                 ; sample_ptr
        clr.l   4(a3)                   ; pos_fp = 0
        move.l  4(a4),d4                ; len bytes
        lsl.l   #8,d4
        lsl.l   #8,d4
        move.l  d4,12(a3)               ; end_fp
        move.l  8(a4),d4                ; rep_start
        lsl.l   #8,d4
        lsl.l   #8,d4
        move.l  d4,16(a3)               ; rep_start_fp
        move.l  12(a4),d4               ; rep_len
        lsl.l   #8,d4
        lsl.l   #8,d4
        move.l  d4,20(a3)               ; rep_len_fp
        move.w  16(a4),24(a3)           ; vol
        move.w  d0,26(a3)               ; period

        ; step_fp = 18573222 / period
        move.l  #18573222,d4
        divu.w  d0,d4                   ; quotient in low word
        and.l   #$ffff,d4
        move.l  d4,8(a3)

.chk_fx_only:
        ; Volume slide / set volume (effect $06 / $0c / $0f speed)
        move.b  29(a3),d3
        cmp.b   #$0c,d3                 ; Set volume?
        bne.s   .chk_spd
        moveq   #0,d4
        move.b  30(a3),d4
        cmp.w   #64,d4
        ble.s   .sv_ok
        moveq   #64,d4
.sv_ok:
        move.w  d4,24(a3)
        bra.s   .next_ch
.chk_spd:
        cmp.b   #$0f,d3                 ; Set speed?
        bne.s   .next_ch
        moveq   #0,d4
        move.b  30(a3),d4
        beq.s   .next_ch
        cmp.w   #16,d4
        bgt.s   .next_ch
        lea     mus_speed(pc),a4
        move.w  d4,(a4)
.next_ch:
        adda.w  #CH_SIZE,a3
        dbra    d7,.row_loop

        ; Advance row / order
        lea     mus_cur_row(pc),a0
        addq.w  #1,(a0)
        cmpi.w  #64,(a0)
        blt.s   .seq_done
        clr.w   (a0)
        lea     mus_cur_order(pc),a0
        addq.w  #1,(a0)
        move.w  mus_num_orders(pc),d0
        cmp.w   (a0),d0
        bgt.s   .seq_done
        clr.w   (a0)
.seq_done:
        rts

.seq_effects:
        rts

; ---------------------------------------------------------------------------
; ste_blitter_copy32k: Hooked at 0x0f322 (copy32k(src, dst))
; 4(sp) = src, 8(sp) = dst
; ---------------------------------------------------------------------------
ste_blitter_copy32k:
        lea     has_blitter(pc),a0
        tst.w   (a0)
        beq.w   .cpu_copy32k
        movem.l d0-d2/a0-a2,-(a7)
        move.l  24+4(a7),d1             ; src
        move.l  24+8(a7),d2             ; dst
        lea     .blt_src(pc),a0
        move.l  d1,(a0)+
        move.l  d2,(a0)
        pea     .sup_blt32k(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
        movem.l (a7)+,d0-d2/a0-a2
        rts

.blt_src:       dc.l    0
.blt_dst:       dc.l    0

.sup_blt32k:
        move.w  #2,$ffff8a20.w          ; src x inc = 2
        move.w  #2,$ffff8a22.w          ; src y inc = 2
        move.l  .blt_src(pc),$ffff8a24.w
        move.w  #$ffff,$ffff8a28.w      ; endmask 1
        move.w  #$ffff,$ffff8a2a.w      ; endmask 2
        move.w  #$ffff,$ffff8a2c.w      ; endmask 3
        move.w  #2,$ffff8a2e.w          ; dst x inc = 2
        move.w  #2,$ffff8a30.w          ; dst y inc = 2
        move.l  .blt_dst(pc),$ffff8a32.w
        move.w  #160,$ffff8a36.w        ; x count = 160 words (320 bytes/line)
        move.w  #100,$ffff8a38.w        ; y count = 100 lines (32000 bytes)
        move.b  #2,$ffff8a3a.w          ; HOP = source
        move.b  #3,$ffff8a3b.w          ; OP = source
        clr.b   $ffff8a3d.w             ; skew = 0
        move.b  #$80,$ffff8a3c.w        ; busy, non-HOG (never starves IKBD ACIA)
.blt_wait:
        tas.b   $ffff8a3c.w
        bmi.s   .blt_wait
        rts

.cpu_copy32k:
        movea.l 4(a7),a0
        movea.l 8(a7),a1
        move.w  #999,d0
.cc_lp:
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        dbra    d0,.cc_lp
        rts

; ---------------------------------------------------------------------------
; ste_fade_hook: Hooked at 0x12102 (fadeColor(color, dr, dg, db) -> d0.w)
; Uses 4-bit STe RGB (bit 3 = LSB) when has_ste_dma != 0.
; ---------------------------------------------------------------------------
ste_fade_hook:
        movem.l d1-d5,-(a7)
        move.w  20+4(a7),d0             ; color
        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        beq.s   .fade_st

        ; Process 3 nibbles: B (shift 0, delta 20+10), G (shift 4, delta 20+8), R (shift 8, delta 20+6)
        ; B
        move.w  d0,d1
        and.w   #$000f,d1
        bsr.s   .ste_nib_unpack
        add.w   20+10(a7),d1
        bsr.s   .ste_nib_pack
        move.w  d1,d3
        ; G
        move.w  d0,d1
        lsr.w   #4,d1
        and.w   #$000f,d1
        bsr.s   .ste_nib_unpack
        add.w   20+8(a7),d1
        bsr.s   .ste_nib_pack
        lsl.w   #4,d1
        or.w    d1,d3
        ; R
        move.w  d0,d1
        lsr.w   #8,d1
        and.w   #$000f,d1
        bsr.s   .ste_nib_unpack
        add.w   20+6(a7),d1
        bsr.s   .ste_nib_pack
        lsl.w   #8,d1
        or.w    d3,d1
        move.w  d1,d0
        movem.l (a7)+,d1-d5
        rts

.ste_nib_unpack:
        ; d1 = STe nibble [b3 b2 b1 b0] -> linear 0..15 [b2 b1 b0 b3]
        move.w  d1,d2
        and.w   #7,d1
        add.w   d1,d1
        btst    #3,d2
        beq.s   .snu_ret
        or.w    #1,d1
.snu_ret:
        rts

.ste_nib_pack:
        ; d1 = signed clamped to 0..15, packed to STe nibble [b0 b3 b2 b1]
        tst.w   d1
        bpl.s   .snp_max
        moveq   #0,d1
        rts
.snp_max:
        cmp.w   #15,d1
        ble.s   .snp_ok
        moveq   #15,d1
.snp_ok:
        move.w  d1,d2
        lsr.w   #1,d1
        btst    #0,d2
        beq.s   .snp_ret
        or.w    #8,d1
.snp_ret:
        rts

.fade_st:
        ; Plain ST 3-bit fallback
        move.w  d0,d1
        and.w   #7,d1
        add.w   20+10(a7),d1
        bsr.s   .st_clamp
        move.w  d1,d3
        move.w  d0,d1
        lsr.w   #4,d1
        and.w   #7,d1
        add.w   20+8(a7),d1
        bsr.s   .st_clamp
        lsl.w   #4,d1
        or.w    d1,d3
        move.w  d0,d1
        lsr.w   #8,d1
        and.w   #7,d1
        add.w   20+6(a7),d1
        bsr.s   .st_clamp
        lsl.w   #8,d1
        or.w    d3,d1
        move.w  d1,d0
        movem.l (a7)+,d1-d5
        rts

.st_clamp:
        tst.w   d1
        bpl.s   .sc_max
        moveq   #0,d1
        rts
.sc_max:
        cmp.w   #7,d1
        ble.s   .sc_ret
        moveq   #7,d1
.sc_ret:
        rts

mix_acc:        ds.l    HALF_SAMPLES
