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

; 12517 Hz stereo 8-bit signed: 2048-sample (4096-byte) continuous DMA ring buffer
RING_SAMPLES    equ     2048
RING_BYTES      equ     4096
MAX_MIX         equ     512
TARGET_LEAD     equ     560
POOL_BYTES      equ     86*1024         ; 64 KB insts + 4 KB ring + 4.3 KB vol_lut + 10 KB dialog bg save + align

; ---------------------------------------------------------------------------
; Fixed Jump / Flag Table at PATCH_BASE ($18550)
; ---------------------------------------------------------------------------
patch_table:
        bra.w   ste_init                ; +$00: hooked at 0x05f62 (initSound)
        bra.w   ste_play_song           ; +$04: hooked at 0x05e9c (playSong)
        bra.w   ste_stop_song           ; +$08: hooked at 0x05ed4 (stopSong)
        bra.w   ste_fade_song           ; +$0c: hooked at 0x05eb8 (fadeOutSong)
        bra.w   ste_exit_sound          ; +$10: hooked at 0x01f4c (appl_exit)
        bra.w   ste_play_sample         ; +$14: hooked at 0x08626 (playSample)
        bra.w   ste_blitter_copy32k     ; +$18: hooked at 0x0f322
        bra.w   ste_fade_hook           ; +$1c: hooked at 0x12102
        bra.w   ste_load_insts          ; +$20: hooked at 0x0489a (end of loadSong)
story_mode_flag:
        dc.w    1                       ; +$24: 1 = Story Mode ON, 0 = Full Mode
audio_mode_flag:
        dc.w    0                       ; +$26: 0=STe DMA, 1=MT-32 MIDI, 2=YM2149, 3=SFX Only, 4=Mute
maze_skip_req:
        dc.w    0                       ; +$28: 1 = F6 skip requested in LABY/EGOU
has_ste_dma:
        dc.w    0                       ; +$2a: 1 if STe/MegaSTE/Falcon DMA detected
has_blitter:
        dc.w    0                       ; +$2c: 1 if Blitter detected
        bra.w   ste_vq_mouse            ; +$2e: hooked at 0x03268 (vq_mouse)
        bra.w   ste_vsc_form            ; +$32: hooked at 0x031f0 (vsc_form)
        bra.w   ste_v_show_c            ; +$36: hooked at 0x03220 (v_show_c)
        bra.w   ste_v_hide_c            ; +$3a: hooked at 0x03248 (v_hide_c)
        bra.w   ste_blitter_rect        ; +$3e: hooked at 0x078c8 (rect copy)
        bra.w   ste_blitter_copylines   ; +$42: hooked at 0x0f34a (copyLines)
        bra.w   ste_blitter_clear32k    ; +$46: hooked at 0x0f3b6 (clear32k)
        bra.w   ste_script_hook         ; +$4a: hooked at 0x0ddfe (executeScript loop)
        bra.w   ste_sysmenu_hook        ; +$4e: hooked at 0x099f4 (both-mouse-buttons system menu)
        bra.w   ste_load_song           ; +$52: hooked at 0x05e74 (loadSong)
        bra.w   ste_lower_vol           ; +$56: hooked at 0x05ef0 (lowerSongVol)
        bra.w   ste_raise_vol           ; +$5a: hooked at 0x05f0c (raiseSongVol)
        bra.w   ste_fade_poll           ; +$5e: hooked at 0x05f8c (fadePoll)
active_mus_engine:
        dc.w    0                       ; +$62: 0=none, 1=STe DMA, 2=MT-32 MIDI, 3=YM2149
song_should_play:
        dc.w    0                       ; +$64: 1 if music should be playing
midi_vec_installed:
        dc.w    0                       ; +$66: 1 if $118.w MIDI IPL7 guard installed
ste_loading_amiga:
        dc.w    0                       ; +$68: 1 while loading Amiga song for STe DMA

; ---------------------------------------------------------------------------
; Internal State
; ---------------------------------------------------------------------------
saved_a4:       dc.l    0
saved_a5:       dc.l    0
linea_ptr:      dc.l    0               ; Line-A base for ste_vq_mouse
old_mousevec:   dc.l    0
kbdv_ptr:       dc.l    0
ste_mbtn:       dc.w    0
ste_mbtn_latch: dc.w    0               ; latched button presses until polled by ste_vq_mouse
linea_intin_tmp: dc.w   0
pool_ptr:       dc.l    0               ; 64 KB sample pool
ring_ptr:       dc.l    0               ; 2048-byte DMA ring (even-aligned)
vol_lut_ptr:    dc.l    0               ; 17*256 = 4352-byte volume LUT
dma_wr_idx:     dc.w    560             ; write cursor in stereo samples (0..2047)
cur_mix_cnt:    dc.w    250             ; stereo samples to mix this VBL
cur_mix_dst:    dc.l    0               ; mix destination (ring_ptr+wr*2 or mix_buf)
cur_mix_wraps:  dc.w    0               ; 1 if this VBL wraps ring_ptr boundary
sfx_play_cnt:   dc.w    0               ; diagnostic: SFX starts
underrun_cnt:   dc.w    0               ; diagnostic: DMA underruns
vbl_installed:  dc.w    0
old_vbl:        dc.l    0
kbd_iorec:      dc.l    0
last_ibuftl:    dc.w    0
intro_prompt_req:  dc.w 0
intro_prompt_busy: dc.w 0
audio_switch_req:  dc.w 0
midi_file_det:     dc.w 0
cur_song_name:     ds.b 16
st_song_name:      ds.b 16

; Plain ST YM2149 Timer-D digidrum SFX state (used only when has_ste_dma == 0)
st_sfx_active:     dc.w 0
st_sfx_old_td:     dc.l 0
st_sfx_ptr:        dc.l 0
st_sfx_pos_fp:     dc.l 0
st_sfx_step_fp:    dc.l 0
st_sfx_end_fp:     dc.l 0

dlg_save_ptr:   dc.l    0               ; 10240-byte screen save buffer for intro-skip dialog

; Music sequencer state
mus_active:     dc.w    0               ; 1 = playing
mus_song_ptr:   dc.l    0               ; pointer to SONG in RAM (-$288(a4))
mus_pat_base:   dc.l    0               ; SONG + $258
mus_num_orders: dc.w    0
mus_cur_order:  dc.w    0
mus_cur_row:    dc.w    0
mus_speed:      dc.w    6               ; VBLs per row
mus_tick_cnt:   dc.w    0
mus_row_samples: dc.w   1071            ; DMA stereo samples per SoundFX row
mus_row_rem:    dc.w    0               ; remaining DMA samples until next row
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

; 4 SFX channels (same 32-byte layout; +28.w = 1-pole LPF last_samp)
sfx_ch:         ds.b    4*CH_SIZE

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
; ste_init: Called from 0x05f62 (initSound). Saves a4/a5, applies localized BSS
; strings, probes STe DMA & Blitter, sets up DMA (STe) or YM/MIDI (plain ST),
; installs $70.w VBL unconditionally (so F6/F7/F8 & Story Mode work on plain ST).
; ---------------------------------------------------------------------------
ste_init:
        movem.l d0-d7/a0-a6,-(a7)
        lea     saved_a4(pc),a0
        move.l  a4,(a0)
        lea     saved_a5(pc),a0
        move.l  a5,(a0)

        ; Remember if MIDI.ON was detected by TEXT+0x016f0
        lea     midi_file_det(pc),a0
        move.w  -$6814(a4),(a0)

        ; Apply localized global BSS string overrides for non-EN editions
        bsr.w   ste_apply_lang_bss

        ; Call original init helpers ($b4(a5) and $30(a5)) so game timers/IO init
        jsr     $b4(a5)
        jsr     $30(a5)

        ; Cache XBIOS Iorec(1) keyboard ring buffer for non-destructive VBL hotkey peek
        move.w  #1,-(a7)
        move.w  #$0e,-(a7)
        trap    #14
        addq.l  #4,a7
        lea     kbd_iorec(pc),a0
        move.l  d0,(a0)
        movea.l d0,a1
        lea     last_ibuftl(pc),a0
        move.w  8(a1),(a0)

        ; Cache Line-A base for ste_vq_mouse (no VDI workstation needed)
        dc.w    $a000
        lea     linea_ptr(pc),a1
        move.l  a0,(a1)

        ; Chain Kbdvbase()->kb_mousevec (+16) to capture VDI button bits into ste_mbtn
        move.w  #$22,-(a7)
        trap    #14
        addq.l  #2,a7
        lea     kbdv_ptr(pc),a0
        move.l  d0,(a0)
        movea.l d0,a0
        lea     old_mousevec(pc),a1
        move.l  16(a0),(a1)
        lea     ste_mousevec(pc),a1
        move.l  a1,16(a0)

        ; Probe STe DMA & Blitter safely in Supervisor
        pea     sup_init(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7

        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        beq.w   .init_plain_st

        ; Malloc 86 KB (65536 inst pool + 4096 ring + 4352 vol_lut + 10240 dlg_save + slack)
        move.l  #POOL_BYTES,-(a7)
        move.w  #$48,-(a7)
        trap    #1
        addq.l  #6,a7
        tst.l   d0
        beq.w   .init_fail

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
        lea     dma_wr_idx(pc),a0
        move.w  #560,(a0)

        ; Build 17x256 volume LUT at ring_ptr + RING_BYTES: vol_lut[lvl][u8] = ((s8 * lvl) * 84) >> 13 (max [-21..+20])
        move.l  ring_ptr(pc),d0
        add.l   #RING_BYTES,d0
        lea     vol_lut_ptr(pc),a0
        move.l  d0,(a0)
        movea.l d0,a0
        moveq   #0,d2                   ; lvl = 0..16
.lut_lvl:
        moveq   #0,d3                   ; u8 = 0..255
.lut_byte:
        move.b  d3,d4
        ext.w   d4                      ; signed s8 (-128..127)
        muls.w  d2,d4                   ; s8 * lvl
        muls.w  #84,d4
        asr.l   #8,d4
        asr.l   #5,d4                   ; -> [-21..+20], soft-pan 8ch <= 124 (never wraps)
        move.b  d4,(a0)+
        addq.w  #1,d3
        cmp.w   #256,d3
        blt.s   .lut_byte
        addq.w  #1,d2
        cmp.w   #17,d2
        blt.s   .lut_lvl

        ; 10240-byte dialog background-save buffer at vol_lut_ptr + 4352 (even-aligned)
        move.l  vol_lut_ptr(pc),d0
        add.l   #4352,d0
        lea     dlg_save_ptr(pc),a0
        move.l  d0,(a0)

        ; Start DMA loop & install VBL hook in Supervisor
        pea     sup_start_dma(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
        bra.s   .init_audio_mode

.init_fail:
        lea     has_ste_dma(pc),a0
        clr.w   (a0)

.init_plain_st:
        ; Plain ST: allocate 10 KB dialog save buffer for Esc Skip Intro + install VBL
        move.l  #10240,-(a7)
        move.w  #$48,-(a7)
        trap    #1
        addq.l  #6,a7
        lea     dlg_save_ptr(pc),a0
        move.l  d0,(a0)

        pea     sup_install_vbl(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7

.init_audio_mode:
        ; Select default audio mode:
        ;   MIDI.ON present -> mode 1 (Roland MT-32 MIDI) + install $118.w guard
        ;   STe DMA present -> mode 0 (STe DMA Amiga Music + SFX)
        ;   Plain ST        -> mode 2 (YM2149 PSG Music)
        lea     midi_file_det(pc),a0
        tst.w   (a0)
        beq.s   .iam_no_midi
        lea     audio_mode_flag(pc),a0
        move.w  #1,(a0)
        bsr.w   ste_ensure_midi_vec
        bra.s   .init_done
.iam_no_midi:
        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        beq.s   .iam_st
        lea     audio_mode_flag(pc),a0
        clr.w   (a0)                    ; STe DMA default
        bra.s   .init_done
.iam_st:
        lea     audio_mode_flag(pc),a0
        move.w  #2,(a0)                 ; YM2149 default on plain ST
        clr.w   -$6814(a4)

.init_done:
        bsr.w   ste_mode_select
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Apply localized BSS strings directly into a4-relative game buffers (if LANG_ID != 0)
ste_apply_lang_bss:
        ifne    LANG_ID
        movem.l d0/a0-a1,-(a7)
        lea     lang_bss_preps(pc),a0
        lea     -$6fc2(a4),a1
        moveq   #34,d0
.alb1:  move.b  (a0)+,(a1)+
        dbra    d0,.alb1

        lea     lang_bss_verbs(pc),a0
        lea     -$704e(a4),a1
        move.w  #139,d0
.alb2:  move.b  (a0)+,(a1)+
        dbra    d0,.alb2

        lea     lang_bss_sysmenu(pc),a0
        lea     -$70b2(a4),a1
        moveq   #99,d0
.alb3:  move.b  (a0)+,(a1)+
        dbra    d0,.alb3

        lea     lang_bss_confirm(pc),a0
        lea     -$70da(a4),a1
        moveq   #39,d0
.alb4:  move.b  (a0)+,(a1)+
        dbra    d0,.alb4

        lea     lang_bss_drives(pc),a0
        lea     -$712a(a4),a1
        moveq   #79,d0
.alb5:  move.b  (a0)+,(a1)+
        dbra    d0,.alb5
        movem.l (a7)+,d0/a0-a1
        endc
        rts

; Install original DELPHINE MIDI $118.w IPL7 guard (TEXT+0x05f3a) once
ste_ensure_midi_vec:
        lea     midi_vec_installed(pc),a0
        tst.w   (a0)
        bne.s   .emv_ret
        move.w  #1,(a0)
        movea.l saved_a5(pc),a0
        pea     $5f3a(a0)               ; TEXT + $05f3a
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
.emv_ret:
        rts

sup_install_vbl:
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        lea     vbl_installed(pc),a0
        tst.w   (a0)
        bne.s   .siv_ok
        move.w  #1,(a0)
        lea     old_vbl(pc),a0
        move.l  $70.w,(a0)
        lea     ste_vbl_handler(pc),a0
        move.l  a0,$70.w
.siv_ok:
        move.w  (a7)+,sr
        rts

sup_init:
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

sup_start_dma:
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
; ste_exit_sound: Hooked at 0x01f4c (appl_exit)
; ---------------------------------------------------------------------------
ste_exit_sound:
        movem.l d0-d1/a0,-(a7)
        bsr.w   ste_stop_active_music
        bsr.w   ste_stop_st_sfx
        lea     sfx_ch(pc),a0
        clr.l   (a0)
        clr.l   CH_SIZE(a0)
        clr.l   2*CH_SIZE(a0)
        clr.l   3*CH_SIZE(a0)
        pea     .sup_exit(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
        lea     midi_vec_installed(pc),a0
        tst.w   (a0)
        beq.s   .ex_done
        clr.w   (a0)
        movea.l saved_a5(pc),a0
        pea     $5f52(a0)               ; TEXT + $05f52
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
.ex_done:
        movem.l (a7)+,d0-d1/a0
        rts

.sup_exit:
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        beq.s   .ex_no_dma
        clr.b   DMA_CTRL.w
.ex_no_dma:
        lea     vbl_installed(pc),a0
        tst.w   (a0)
        beq.s   .ex_sup_done
        clr.w   (a0)
        move.l  old_vbl(pc),$70.w
.ex_sup_done:
        move.l  kbdv_ptr(pc),d0
        beq.s   .ex_no_mv
        move.l  old_mousevec(pc),d1
        beq.s   .ex_no_mv
        movea.l d0,a0
        move.l  d1,16(a0)
.ex_no_mv:
        move.w  (a7)+,sr
        rts

; ---------------------------------------------------------------------------
; ste_load_insts: Hooked at 0x0489a (end of loadSong while SDSONS* is open!)
; Only loads Amiga .AMI instruments when ste_loading_amiga != 0.
; ---------------------------------------------------------------------------
ste_load_insts:
        move.w  #$1,-$28c(a4)           ; original 0x0489a instruction
        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        beq.w   .li_ret
        lea     ste_loading_amiga(pc),a0
        tst.w   (a0)
        beq.w   .li_ret
        movem.l d0-d7/a0-a6,-(a7)
        lea     mus_active(pc),a0
        clr.w   (a0)
        lea     sfx_ch(pc),a0
        clr.l   (a0)
        clr.l   CH_SIZE(a0)
        clr.l   2*CH_SIZE(a0)
        clr.l   3*CH_SIZE(a0)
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
; ste_load_song: Hooked at 0x05e74 (loadSong(name)). Dispatches between:
;   0 = STe DMA (Amiga SoundFX + .AMI), 1 = Roland MT-32 MIDI ("M_"+name),
;   2 = YM2149 PSG ("M_"+name), 3 = SFX Only, 4 = Mute.
; ---------------------------------------------------------------------------
ste_load_song:
        movem.l d1-d7/a0-a6,-(a7)       ; 14 regs = 56 bytes -> name at 60(sp)
        movea.l 60(a7),a0
        lea     cur_song_name(pc),a1
        cmpa.l  a0,a1
        beq.s   .ls_no_cp
        moveq   #14,d1
.ls_cp:
        move.b  (a0)+,(a1)+
        dbeq    d1,.ls_cp
        clr.b   (a1)
.ls_no_cp:
        lea     song_should_play(pc),a0
        clr.w   (a0)

        bsr.w   ste_stop_active_music

        move.w  audio_mode_flag(pc),d1
        beq.s   .ls_dma
        cmp.w   #1,d1
        beq.s   .ls_midi
        cmp.w   #2,d1
        beq.s   .ls_ym
        ; Mode 3 (SFX Only) or 4 (Mute)
        clr.w   -$6814(a4)
        moveq   #0,d0
        bra.s   .ls_ret

.ls_dma:
        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        beq.s   .ls_ym
        clr.w   -$6814(a4)
        lea     ste_loading_amiga(pc),a0
        move.w  #1,(a0)
        pea     cur_song_name(pc)
        jsr     $11a(a5)                ; YM loadSong (loads raw SONG + triggers ste_load_insts)
        addq.l  #4,a7
        lea     ste_loading_amiga(pc),a0
        clr.w   (a0)
        lea     active_mus_engine(pc),a0
        move.w  #1,(a0)
        bra.s   .ls_ret

.ls_midi:
        bsr.w   ste_ensure_midi_vec
        bsr.s   .ls_make_m_name
        move.w  #1,-$6814(a4)
        pea     st_song_name(pc)
        jsr     $14a(a5)                ; MIDI loadSong (TEXT+0x05840)
        addq.l  #4,a7
        lea     active_mus_engine(pc),a0
        move.w  #2,(a0)
        bra.s   .ls_ret

.ls_ym:
        bsr.w   ste_stop_st_sfx
        bsr.s   .ls_make_m_name
        clr.w   -$6814(a4)
        lea     ste_loading_amiga(pc),a0
        clr.w   (a0)
        pea     st_song_name(pc)
        jsr     $11a(a5)                ; YM loadSong (TEXT+0x04656)
        addq.l  #4,a7
        lea     active_mus_engine(pc),a0
        move.w  #3,(a0)

.ls_ret:
        movem.l (a7)+,d1-d7/a0-a6
        rts

.ls_make_m_name:
        lea     cur_song_name(pc),a0
        lea     st_song_name(pc),a1
        move.b  #'M',(a1)+
        move.b  #'_',(a1)+
        moveq   #12,d2
.lmn_cp:
        move.b  (a0)+,(a1)+
        dbeq    d2,.lmn_cp
        clr.b   (a1)
        rts

; Stop whichever music engine is currently active (preserves cur_song_name & song_should_play)
ste_stop_active_music:
        movem.l d0-d2/a0-a2/a4-a5,-(a7)
        move.l  saved_a4(pc),d0
        beq.s   .sam_done
        movea.l d0,a4
        move.l  saved_a5(pc),d0
        beq.s   .sam_done
        movea.l d0,a5
        lea     active_mus_engine(pc),a0
        move.w  (a0),d0
        clr.w   (a0)
        cmp.w   #1,d0
        beq.s   .sam_dma
        cmp.w   #2,d0
        beq.s   .sam_midi
        cmp.w   #3,d0
        beq.s   .sam_ym
        bra.s   .sam_done
.sam_dma:
        bsr.w   ste_stop_dma_internal
        bra.s   .sam_done
.sam_midi:
        move.w  #1,-$6814(a4)
        jsr     $144(a5)                ; MIDI stopSong (TEXT+0x05758)
        clr.w   -$6814(a4)
        bra.s   .sam_done
.sam_ym:
        clr.w   -$6814(a4)
        jsr     $114(a5)                ; YM stopSong (TEXT+0x045b8)
.sam_done:
        movem.l (a7)+,d0-d2/a0-a2/a4-a5
        rts

; Apply live audio mode switch (F8 or System Menu) in user mode
ste_apply_audio_switch:
        movem.l d0-d2/a0-a6,-(a7)
        movea.l saved_a4(pc),a4
        movea.l saved_a5(pc),a5
        move.w  song_should_play(pc),d2
        bsr.s   ste_stop_active_music
        move.w  audio_mode_flag(pc),d0
        cmp.w   #4,d0
        bne.s   .aas_not_mute
        lea     sfx_ch(pc),a0
        clr.l   (a0)
        clr.l   CH_SIZE(a0)
        clr.l   2*CH_SIZE(a0)
        clr.l   3*CH_SIZE(a0)
        bsr.w   ste_stop_st_sfx
.aas_not_mute:
        cmp.w   #1,d0
        bne.s   .aas_clr_m
        move.w  #1,-$6814(a4)
        bra.s   .aas_reload
.aas_clr_m:
        clr.w   -$6814(a4)
.aas_reload:
        tst.w   d2
        beq.s   .aas_done
        lea     cur_song_name(pc),a0
        tst.b   (a0)
        beq.s   .aas_done
        cmp.w   #2,d0
        bgt.s   .aas_done
        pea     cur_song_name(pc)
        bsr.w   ste_load_song
        addq.l  #4,a7
        bsr.w   ste_play_song
.aas_done:
        movem.l (a7)+,d0-d2/a0-a6
        rts

; ---------------------------------------------------------------------------
; ste_play_song: Hooked at 0x05e9c (playSong). Dispatches by active_mus_engine.
; ---------------------------------------------------------------------------
ste_play_song:
        lea     song_should_play(pc),a0
        move.w  #1,(a0)
        move.w  active_mus_engine(pc),d0
        cmp.w   #2,d0
        beq.s   .ps_midi
        cmp.w   #3,d0
        beq.s   .ps_ym
        cmp.w   #1,d0
        beq.s   .ps_dma
        rts
.ps_midi:
        move.w  #1,-$6814(a4)
        jmp     $13e(a5)                ; MIDI playSong (TEXT+0x05882)
.ps_ym:
        bsr.w   ste_stop_st_sfx
        clr.w   -$6814(a4)
        jmp     $10e(a5)                ; YM playSong (TEXT+0x0453a)
.ps_dma:
        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        bne.s   .ps_ste
        rts
.ps_ste:
        movem.l d0-d7/a0-a6,-(a7)
        lea     mus_active(pc),a0
        clr.w   (a0)
        lea     sfx_ch(pc),a0
        clr.l   (a0)
        clr.l   CH_SIZE(a0)
        clr.l   2*CH_SIZE(a0)
        clr.l   3*CH_SIZE(a0)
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

        moveq   #0,d0
        move.w  4(a3),d0
        bne.s   .dly_ok
        move.w  #14565,d0
.dly_ok:
        ; samples_per_row = (delay * 6 * 12517) / 709379 = (delay * 6938) >> 16
        mulu.w  #6938,d0
        swap    d0
        and.l   #$ffff,d0
        cmp.w   #200,d0
        bge.s   .rs_lo
        move.w  #200,d0
.rs_lo:
        cmp.w   #4000,d0
        ble.s   .rs_hi
        move.w  #4000,d0
.rs_hi:
        lea     mus_row_samples(pc),a0
        move.w  d0,(a0)
        lea     mus_row_rem(pc),a0
        clr.w   (a0)                    ; trigger row 0 immediately on first VBL

        lea     mus_active(pc),a0
        move.w  #1,(a0)
        move.w  #1,-$28a(a4)
        clr.w   -$28e(a4)

.ps_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; ste_stop_song (0x05ed4) / ste_fade_song (0x05eb8) /
; ste_lower_vol (0x05ef0) / ste_raise_vol (0x05f0c) / ste_fade_poll (0x05f8c)
; ---------------------------------------------------------------------------
ste_stop_song:
        lea     song_should_play(pc),a0
        clr.w   (a0)
        lea     cur_song_name(pc),a0
        clr.b   (a0)
        bra.w   ste_stop_active_music

ste_stop_dma_internal:
        movem.l d0-d2/a0-a2,-(a7)
        lea     mus_active(pc),a0
        clr.w   (a0)
        lea     sfx_ch(pc),a0
        clr.l   (a0)
        clr.l   CH_SIZE(a0)
        clr.l   2*CH_SIZE(a0)
        clr.l   3*CH_SIZE(a0)
        lea     mus_fading(pc),a0
        clr.w   (a0)
        lea     mus_ch(pc),a0
        clr.l   (a0)
        clr.l   CH_SIZE(a0)
        clr.l   2*CH_SIZE(a0)
        clr.l   3*CH_SIZE(a0)
        clr.w   -$28a(a4)
        clr.w   -$28e(a4)
        tst.w   -$28c(a4)
        beq.s   .ss_no_free
        move.l  -$288(a4),-(a7)
        jsr     $48(a5)
        addq.l  #4,a7
        clr.w   -$28c(a4)
        clr.b   -$29c(a4)
.ss_no_free:
        clr.l   -$282(a4)
        movem.l (a7)+,d0-d2/a0-a2
        rts

ste_fade_song:
        move.w  active_mus_engine(pc),d0
        cmp.w   #2,d0
        beq.s   .fs_midi
        cmp.w   #3,d0
        beq.s   .fs_ym
        cmp.w   #1,d0
        bne.s   .fs_done
        tst.w   -$28a(a4)
        beq.s   .fs_done
        move.w  #1,-$28e(a4)
        lea     mus_fading(pc),a0
        move.w  #1,(a0)
.fs_done:
        rts
.fs_midi:
        jmp     $156(a5)                ; MIDI fadeOutSong
.fs_ym:
        jmp     $12c(a5)                ; YM fadeOutSong

ste_lower_vol:
        move.w  active_mus_engine(pc),d0
        cmp.w   #2,d0
        beq.s   .lv_midi
        cmp.w   #3,d0
        beq.s   .lv_ym
        rts
.lv_midi:
        jmp     $15c(a5)
.lv_ym:
        jmp     $126(a5)

ste_raise_vol:
        move.w  active_mus_engine(pc),d0
        cmp.w   #2,d0
        beq.s   .rv_midi
        cmp.w   #3,d0
        beq.s   .rv_ym
        rts
.rv_midi:
        jmp     $150(a5)
.rv_ym:
        jmp     $120(a5)

ste_fade_poll:
        move.w  active_mus_engine(pc),d0
        cmp.w   #2,d0
        beq.s   .fp_midi
        cmp.w   #3,d0
        beq.s   .fp_ym
        rts
.fp_midi:
        jmp     $132(a5)
.fp_ym:
        jmp     $108(a5)

; ---------------------------------------------------------------------------
; ste_play_sample: Hooked at 0x08626 (playSample).
; Stack on entry (C cdecl): 4(sp)=ch, 6(sp)=freq, 8(sp)=repeat, 10(sp)=ptr, 14(sp)=size
; ---------------------------------------------------------------------------
ste_play_sample:
        movem.l d0-d2/a0-a2,-(a7)
        ; Check audio_mode_flag (4 = Mute)
        lea     audio_mode_flag(pc),a0
        cmpi.w  #4,(a0)
        beq.w   .sps_done

        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        beq.w   .sps_plain_st

        ; Offsets with 6 saved regs (24B): ch=28(sp), freq=30(sp), rep=32(sp), ptr=34(sp), size=38(sp)
        move.w  30(a7),d2
        bne.s   .sps_start
        ; freq == 0 -> stop ONLY sfx_ch[ch & 3]
        move.w  28(a7),d2
        andi.w  #3,d2
        muls.w  #CH_SIZE,d2
        lea     sfx_ch(pc),a0
        clr.l   (a0,d2.w)
        bra.w   .sps_done

.sps_start:
        movea.l 34(a7),a1               ; data_ptr
        move.l  a1,d0
        beq.w   .sps_done
        move.l  38(a7),d1               ; size
        cmp.l   #24,d1
        ble.w   .sps_done

        ; Check if 22-byte 'APL\0' header is present
        cmpi.l  #$41504c00,(a1)
        bne.s   .raw_pcm
        lea     22(a1),a1
        sub.l   #22,d1
.raw_pcm:
        ; Exact Amiga o2_playSample + $16314: period = (freq / 10) + 50
        cmp.w   #100,d2
        bge.s   .fq_lo_ok
        move.w  #100,d2
.fq_lo_ok:
        cmp.w   #25000,d2
        ble.s   .fq_hi_ok
        move.w  #25000,d2
.fq_hi_ok:
        moveq   #0,d0
        move.w  d2,d0
        divu.w  #10,d0
        add.w   #50,d0                  ; Paula AUDxPER = (freq / 10) + 50
        cmp.w   #80,d0
        bge.s   .per_ok
        move.w  #80,d0
.per_ok:
        move.w  d0,d2
        move.l  #4643305,d0
        divu.w  d2,d0
        and.l   #$ffff,d0
        lsl.l   #2,d0                   ; 16.16 fixed-point step

        ; Index dedicated SFX channel sfx_ch[ch & 3]
        move.w  28(a7),d2
        andi.w  #3,d2
        muls.w  #CH_SIZE,d2
        lea     sfx_ch(pc),a0
        adda.w  d2,a0

        move.l  a1,(a0)                 ; sample_ptr
        clr.l   4(a0)                   ; pos_fp = 0
        move.l  d0,8(a0)                ; step_fp
        lsl.l   #8,d1
        lsl.l   #8,d1                   ; d1 << 16
        move.l  d1,12(a0)               ; end_fp
        clr.l   16(a0)                  ; rep_start_fp
        clr.l   20(a0)                  ; unused for SFX
        move.w  #64,24(a0)              ; vol = 64 (matches Amiga hardcoded 63)
        clr.w   26(a0)                  ; repeat = 0 (matches Amiga hardcoded one-shot)
        clr.w   28(a0)                  ; reset 1-pole LPF state
        lea     sfx_play_cnt(pc),a0
        addq.w  #1,(a0)

.sps_done:
        movem.l (a7)+,d0-d2/a0-a2
        rts

; Plain ST YM2149 Timer-D digidrum SFX fallback (never clobbers active YM music or MT-32)
.sps_plain_st:
        move.w  audio_mode_flag(pc),d0
        cmp.w   #1,d0                   ; MT-32 handles SFX natively via 0x0592c
        beq.s   .sps_done
        cmp.w   #2,d0                   ; YM2149 mode: skip if YM music is actively playing
        bne.s   .sps_st_ok
        move.l  saved_a4(pc),d0
        beq.s   .sps_st_ok
        movea.l d0,a0
        tst.w   -$28a(a0)
        bne.s   .sps_done
.sps_st_ok:
        move.w  30(a7),d2               ; freq
        bne.s   .sps_st_start
        bsr.s   ste_stop_st_sfx
        bra.s   .sps_done
.sps_st_start:
        movea.l 34(a7),a1               ; data_ptr
        move.l  a1,d0
        beq.s   .sps_done
        move.l  38(a7),d1               ; size
        cmp.l   #24,d1
        ble.s   .sps_done
        cmpi.l  #$41504c00,(a1)         ; 'APL\0'?
        bne.s   .sps_st_raw
        lea     22(a1),a1
        sub.l   #22,d1
.sps_st_raw:
        bsr.s   ste_stop_st_sfx
        ; Fixed Timer-D rate ~6144 Hz (div 50, data 8): step_fp = (freq << 16) / 6144 ≈ (freq * 10) + freq/2
        cmp.w   #1000,d2
        bge.s   .st_fq_lo
        move.w  #1000,d2
.st_fq_lo:
        cmp.w   #24000,d2
        ble.s   .st_fq_hi
        move.w  #24000,d2
.st_fq_hi:
        moveq   #0,d0
        move.w  d2,d0
        mulu.w  #11,d0                  ; ~6000 Hz effective playback step
        lea     st_sfx_ptr(pc),a0
        move.l  a1,(a0)+                ; st_sfx_ptr
        clr.l   (a0)+                   ; st_sfx_pos_fp = 0
        move.l  d0,(a0)+                ; st_sfx_step_fp
        lsl.l   #8,d1
        lsl.l   #8,d1
        move.l  d1,(a0)                 ; st_sfx_end_fp
        pea     sup_st_sfx_on(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
        bra.w   .sps_done

ste_stop_st_sfx:
        lea     st_sfx_active(pc),a0
        tst.w   (a0)
        beq.s   .sss_ret
        pea     sup_st_sfx_off(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
.sss_ret:
        rts

sup_st_sfx_on:
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        lea     st_sfx_active(pc),a0
        move.w  #1,(a0)
        lea     st_sfx_old_td(pc),a0
        move.l  $110.w,(a0)
        ; Mute YM tone+noise on channels A/B/C while keeping Port A/B direction intact
        move.b  #7,$ffff8800.w
        move.b  $ffff8800.w,d0
        ori.b   #$3f,d0
        move.b  d0,$ffff8802.w
        lea     ste_st_sfx_isr(pc),a0
        move.l  a0,$110.w
        ori.b   #$10,$fffffa09.w        ; IERB enable Timer D
        ori.b   #$10,$fffffa15.w        ; IMRB unmask Timer D
        andi.b  #$f0,$fffffa1d.w
        move.b  #8,$fffffa25.w          ; 2.4576MHz / (50 * 8) = 6144 Hz
        ori.b   #$05,$fffffa1d.w        ; /50 prescaler -> start
        move.w  (a7)+,sr
        rts

sup_st_sfx_off:
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        lea     st_sfx_active(pc),a0
        tst.w   (a0)
        beq.s   .ssso_ret
        clr.w   (a0)
        andi.b  #$f0,$fffffa1d.w
        clr.b   $fffffa25.w
        andi.b  #$ef,$fffffa09.w
        andi.b  #$ef,$fffffa15.w
        move.l  st_sfx_old_td(pc),$110.w
        ; Silence YM vols A/B/C (never touch reg 14!)
        movea.l #$ffff8800,a0
        move.b  #8,(a0)
        clr.b   2(a0)
        move.b  #9,(a0)
        clr.b   2(a0)
        move.b  #10,(a0)
        clr.b   2(a0)
.ssso_ret:
        move.w  (a7)+,sr
        rts

ste_st_sfx_isr:
        movem.l d0-d2/a0-a2,-(a7)
        lea     st_sfx_ptr(pc),a2
        move.l  4(a2),d0                ; pos_fp
        cmp.l   12(a2),d0               ; end_fp
        bge.s   .ss_isr_stop
        add.l   8(a2),d0                ; + step_fp
        move.l  d0,4(a2)
        sub.l   8(a2),d0
        swap    d0
        andi.l  #$ffff,d0               ; unsigned 16-bit offset (safe >32 KB)
        movea.l (a2),a0
        move.b  0(a0,d0.l),d0           ; signed 8-bit PCM (-128..127)
        eor.b   #$7f,d0                 ; +127 -> 0 (loudest), -128 -> 255 (quietest)
        and.w   #$00f0,d0
        lsr.w   #1,d0                   ; ((idx) << 3)
        movea.l saved_a5(pc),a0
        adda.l  #$89c4,a0               ; TEXT + $089c4 (16x8B YM regs 8/9/10 LUT)
        movea.l #$ffff8800,a1
        move.l  0(a0,d0.w),d1
        move.w  4(a0,d0.w),d2
        movep.l d1,0(a1)
        movep.w d2,0(a1)
        move.b  #$ef,$fffffa11.w        ; clear Timer D in-service bit (MFP68901 EOI)
        movem.l (a7)+,d0-d2/a0-a2
        rte
.ss_isr_stop:
        move.b  #$ef,$fffffa11.w        ; clear Timer D in-service bit (MFP68901 EOI)
        bsr.w   sup_st_sfx_off
        movem.l (a7)+,d0-d2/a0-a2
        rte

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
        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        beq.s   .no_dma_mix
        bsr.w   mix_dma_frame
.no_dma_mix:
        movem.l (a7)+,d0-d7/a0-a6
        move.l  old_vbl(pc),-(a7)
        rts

; Peek XBIOS Iorec(1) keyboard buffer in RAM (never touch $fffffc02.w!) for F6/F7/F8
poll_hotkeys:
        move.l  kbd_iorec(pc),d0
        beq.w   .hk_done
        movea.l d0,a0
        move.w  8(a0),d1                ; current ibuftl
        cmp.w   last_ibuftl(pc),d1
        beq.w   .hk_done
        lea     last_ibuftl(pc),a1
        move.w  d1,(a1)
        movea.l (a0),a1                 ; ibuf ptr
        move.b  1(a1,d1.w),d0           ; scancode byte
        cmp.b   #$01,d0                 ; Esc -> request Skip-intro dialog if intro active
        bne.s   .chk_f6
        lea     intro_prompt_busy(pc),a0
        tst.w   (a0)
        bne.s   .hk_done
        move.l  saved_a4(pc),d0
        beq.s   .hk_done
        movea.l d0,a0
        adda.l  #-$6aaa,a0
        cmpi.w  #1,$1e8(a0)             ; global[0xf4] == 1?
        bne.s   .hk_done
        lea     intro_prompt_req(pc),a0
        move.w  #1,(a0)
        rts
.chk_f6:
        cmp.b   #$40,d0                 ; F6 -> maze_skip_req = 1
        bne.s   .chk_f7
        lea     maze_skip_req(pc),a0
        move.w  #1,(a0)
        rts
.chk_f7:
        cmp.b   #$41,d0                 ; F7 -> toggle story_mode_flag
        bne.s   .chk_f8
        lea     story_mode_flag(pc),a0
        eor.w   #1,(a0)
        rts
.chk_f8:
        cmp.b   #$42,d0                 ; F8 -> cycle audio_mode_flag (0->1->2->3->4->0; skip 0 on plain ST)
        bne.s   .hk_done
        lea     audio_mode_flag(pc),a0
        move.w  (a0),d1
        addq.w  #1,d1
        cmp.w   #5,d1
        blt.s   .f8_chk_st
        lea     has_ste_dma(pc),a1
        tst.w   (a1)
        bne.s   .f8_wrap0
        moveq   #1,d1                   ; plain ST skips STe DMA mode 0
        bra.s   .f8_chk_st
.f8_wrap0:
        moveq   #0,d1
.f8_chk_st:
        move.w  d1,(a0)
        lea     audio_switch_req(pc),a0
        move.w  #1,(a0)
.hk_done:
        rts

; ---------------------------------------------------------------------------
; mix_dma_frame: Advance SoundFX sequencer + mix into 1024-sample continuous ring
; ---------------------------------------------------------------------------
mix_dma_frame:
        ; Read current DMA play cursor atomically (guard against MID rollover)
.read_dma:
        moveq   #0,d0
        move.b  DMA_CUR_HI.w,d0
        lsl.l   #8,d0
        move.b  DMA_CUR_MID.w,d0
        move.b  d0,d1
        lsl.l   #8,d0
        move.b  DMA_CUR_LO.w,d0
        cmp.b   DMA_CUR_MID.w,d1
        bne.s   .read_dma
        sub.l   ring_ptr(pc),d0
        bmi.s   .read_dma
        cmp.l   #RING_BYTES,d0
        bge.s   .read_dma
        lsr.l   #1,d0
        andi.w  #RING_SAMPLES-1,d0      ; d0.w = rd_idx

        move.w  dma_wr_idx(pc),d1
        sub.w   d0,d1
        andi.w  #RING_SAMPLES-1,d1      ; d1.w = ahead
        cmp.w   #1200,d1
        ble.s   .no_underrun
        ; Underrun -> resync write cursor ahead of read cursor
        lea     underrun_cnt(pc),a0
        addq.w  #1,(a0)
        move.w  d0,d2
        add.w   #560,d2
        andi.w  #RING_SAMPLES-1,d2
        lea     dma_wr_idx(pc),a0
        move.w  d2,(a0)
        move.w  #250,d1
        bra.s   .got_cnt
.no_underrun:
        move.w  #TARGET_LEAD,d2
        sub.w   d1,d2                   ; d2 = TARGET_LEAD - ahead
        ble.w   .mdf_ret
        cmp.w   #MAX_MIX,d2
        ble.s   .cnt_ok
        move.w  #MAX_MIX,d2
.cnt_ok:
        move.w  d2,d1
.got_cnt:
        lea     cur_mix_cnt(pc),a0
        move.w  d1,(a0)

        ; Advance fade if fading (-2 per VBL = ~0.64s fadeout)
        lea     mus_fading(pc),a0
        tst.w   (a0)
        beq.s   .no_fade
        lea     mus_fade_vol(pc),a1
        subq.w  #2,(a1)
        bgt.s   .no_fade
        clr.w   (a1)
        clr.w   (a0)
        lea     mus_active(pc),a0
        clr.w   (a0)
        lea     sfx_ch(pc),a0
        clr.l   (a0)
        clr.l   CH_SIZE(a0)
        clr.l   2*CH_SIZE(a0)
        clr.l   3*CH_SIZE(a0)
        lea     mus_ch(pc),a0
        clr.l   (a0)
        clr.l   CH_SIZE(a0)
        clr.l   2*CH_SIZE(a0)
        clr.l   3*CH_SIZE(a0)
        ; Clear game's -$28a(a4) and -$28e(a4) so loadSong wait loop unblocks!
        move.l  saved_a4(pc),d0
        beq.s   .no_fade
        movea.l d0,a0
        clr.w   -$28a(a0)
        clr.w   -$28e(a0)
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

        ; If muted (audio_mode == 4), zero cur_mix_cnt samples and return
        lea     audio_mode_flag(pc),a0
        cmpi.w  #4,(a0)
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
        tst.l   2*CH_SIZE(a0)
        bne.s   .do_mix
        tst.l   3*CH_SIZE(a0)
        bne.s   .do_mix
.zero_buf:
        movea.l ring_ptr(pc),a6
        move.w  dma_wr_idx(pc),d1
        move.w  cur_mix_cnt(pc),d0
        subq.w  #1,d0
.zloop:
        move.w  d1,d2
        add.w   d2,d2
        clr.w   (a6,d2.w)
        addq.w  #1,d1
        andi.w  #RING_SAMPLES-1,d1
        dbra    d0,.zloop
        lea     dma_wr_idx(pc),a0
        move.w  d1,(a0)
.mdf_ret:
        rts

.do_mix:
        ; Mix directly into ring_ptr when non-wrapping; use mix_buf only on wrap (~25% of VBLs)
        move.w  dma_wr_idx(pc),d1
        move.w  cur_mix_cnt(pc),d0
        move.w  d1,d2
        add.w   d0,d2
        cmp.w   #RING_SAMPLES,d2
        bgt.s   .mix_wrap
        lea     cur_mix_wraps(pc),a0
        clr.w   (a0)
        movea.l ring_ptr(pc),a0
        move.w  d1,d2
        add.w   d2,d2
        adda.w  d2,a0
        bra.s   .set_dst
.mix_wrap:
        lea     cur_mix_wraps(pc),a0
        move.w  #1,(a0)
        lea     mix_buf(pc),a0
.set_dst:
        lea     cur_mix_dst(pc),a1
        move.l  a0,(a1)

        ; Clear d0 stereo samples (words) at a0 without overrunning ring end
        move.w  d0,d1
        lsr.w   #3,d1                   ; 8 words (4 longs) per iteration
        subq.w  #1,d1
        bmi.s   .clr_rem
.clr_acc:
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        dbra    d1,.clr_acc
.clr_rem:
        andi.w  #7,d0
        subq.w  #1,d0
        bmi.s   .clr_done
.clr_w:
        clr.w   (a0)+
        dbra    d0,.clr_w
.clr_done:

        ; Mix 4 music channels if audio_mode == 0 and mus_active != 0
        lea     audio_mode_flag(pc),a0
        tst.w   (a0)
        bne.s   .mix_sfx
        lea     mus_active(pc),a0
        tst.w   (a0)
        beq.s   .mix_sfx

        lea     mus_ch(pc),a0
        ; Ch 0 -> Left (+0), Ch 1 -> Right (+1), Ch 2 -> Right (+1), Ch 3 -> Left (+0)
        moveq   #0,d7
        bsr.w   mix_one_channel
        lea     mus_ch+CH_SIZE(pc),a0
        moveq   #1,d7
        bsr.w   mix_one_channel
        lea     mus_ch+2*CH_SIZE(pc),a0
        moveq   #1,d7
        bsr.w   mix_one_channel
        lea     mus_ch+3*CH_SIZE(pc),a0
        moveq   #0,d7
        bsr.w   mix_one_channel

.mix_sfx:
        ; Amiga Paula panning: ch 0,3 -> Left (d7=4), ch 1,2 -> Right (d7=5)
        lea     sfx_ch(pc),a0
        moveq   #4,d7
        bsr.w   mix_one_channel
        lea     sfx_ch+CH_SIZE(pc),a0
        moveq   #5,d7
        bsr.w   mix_one_channel
        lea     sfx_ch+2*CH_SIZE(pc),a0
        moveq   #5,d7
        bsr.w   mix_one_channel
        lea     sfx_ch+3*CH_SIZE(pc),a0
        moveq   #4,d7
        bsr.w   mix_one_channel

        ; Non-wrapping -> already mixed directly into ring_ptr, just advance dma_wr_idx!
        move.w  dma_wr_idx(pc),d1
        move.w  cur_mix_cnt(pc),d0
        lea     cur_mix_wraps(pc),a0
        tst.w   (a0)
        bne.s   .copy_wrapped
        add.w   d0,d1
        andi.w  #RING_SAMPLES-1,d1
        lea     dma_wr_idx(pc),a0
        move.w  d1,(a0)
        rts

.copy_wrapped:
        lea     mix_buf(pc),a0
        movea.l ring_ptr(pc),a6
        move.w  d1,d2
        add.w   d2,d2
        adda.w  d2,a6                   ; a6 = &ring_ptr[dma_wr_idx]
        move.w  #RING_SAMPLES,d3
        sub.w   d1,d3                   ; d3 = chunk 1 words until wrap
        move.w  d0,d2
        sub.w   d3,d2                   ; d2 = chunk 2 remainder after wrap
        move.w  d3,d0
        bsr.s   .fast_copy_words
        movea.l ring_ptr(pc),a6
        move.w  d2,d1                   ; new dma_wr_idx = remainder
        move.w  d2,d0
        bsr.s   .fast_copy_words
        lea     dma_wr_idx(pc),a0
        move.w  d1,(a0)
        rts

; Copy d0.w words from (a0)+ to (a6)+ (4x unrolled longs + word tail)
.fast_copy_words:
        move.w  d0,d4
        lsr.w   #3,d4
        subq.w  #1,d4
        bmi.s   .fcw_rem
.fcw_lp:
        move.l  (a0)+,(a6)+
        move.l  (a0)+,(a6)+
        move.l  (a0)+,(a6)+
        move.l  (a0)+,(a6)+
        dbra    d4,.fcw_lp
.fcw_rem:
        andi.w  #7,d0
        subq.w  #1,d0
        bmi.s   .fcw_done
.fcw_w:
        move.w  (a0)+,(a6)+
        dbra    d0,.fcw_w
.fcw_done:
        rts

; Mix one channel (a0) into cur_mix_dst; d7 = 0 (Mus L), 1 (Mus R), 4 (SFX L), 5 (SFX R)
mix_one_channel:
        move.l  (a0),d0                 ; sample_ptr
        beq.w   .moc_ret
        movea.l d0,a1                   ; a1 = PCM base
        move.l  4(a0),d1                ; pos_fp
        move.l  8(a0),d2                ; step_fp
        move.l  12(a0),d3               ; end_fp
        move.w  24(a0),d4               ; vol (0..64)
        beq.w   .moc_adv_only           ; volume 0 -> just advance pos
        movea.l cur_mix_dst(pc),a2
        cmp.w   #4,d7
        bge.s   .moc_sfx_setup
        mulu.w  mus_fade_vol(pc),d4
        lsr.w   #6,d4
        addq.w  #2,d4
        lsr.w   #2,d4                   ; lvl = (eff_vol + 2) >> 2 (0..16)
        beq.w   .moc_adv_only
        cmp.w   #16,d4
        ble.s   .lvl_ok
        moveq   #16,d4
.lvl_ok:
        lsl.w   #8,d4
        movea.l vol_lut_ptr(pc),a3
        adda.w  d4,a3                   ; a3 = vol_lut[lvl]
        bra.s   .moc_chk_fast

.moc_sfx_setup:
        addq.w  #2,d4
        lsr.w   #2,d4                   ; lvl = (vol + 2) >> 2 (0..16)
        beq.w   .moc_adv_only
        cmp.w   #16,d4
        ble.s   .slvl_ok
        moveq   #16,d4
.slvl_ok:
        lsl.w   #8,d4
        movea.l vol_lut_ptr(pc),a3
        adda.w  d4,a3

.moc_chk_fast:
        ; Check if pos_fp + cur_mix_cnt*step_fp + 2.0 < end_fp -> zero-branch 4x unrolled path!
        move.l  d2,d0
        lsr.l   #8,d0
        mulu.w  cur_mix_cnt(pc),d0
        lsl.l   #8,d0
        add.l   #$20000,d0
        add.l   d1,d0
        cmp.l   d3,d0
        bge.w   .moc_slow

        moveq   #0,d6
        move.w  cur_mix_cnt(pc),d4
        move.w  d4,d5
        lsr.w   #2,d5
        move.l  d1,d0
        swap    d0                      ; d0.w = pos_int, d1.w = pos_frac
        move.l  d2,d3
        swap    d3                      ; d3.w = step_int, d2.w = step_frac
        btst    #0,d7                   ; 0 = Left-primary (ch 0,3), 1 = Right-primary (ch 1,2)
        bne.w   .mocf_r_start

        ; --- Soft-pan Left-primary: L += 100%, R += 50% ---
        subq.w  #1,d5
        bmi.s   .mocf_l_rem
.mocf_l_lp:
        move.b  (a1,d0.w),d6
        move.b  (a3,d6.w),d7
        add.b   d7,(a2)+
        asr.b   #1,d7
        add.b   d7,(a2)+
        add.w   d2,d1
        addx.w  d3,d0

        move.b  (a1,d0.w),d6
        move.b  (a3,d6.w),d7
        add.b   d7,(a2)+
        asr.b   #1,d7
        add.b   d7,(a2)+
        add.w   d2,d1
        addx.w  d3,d0

        move.b  (a1,d0.w),d6
        move.b  (a3,d6.w),d7
        add.b   d7,(a2)+
        asr.b   #1,d7
        add.b   d7,(a2)+
        add.w   d2,d1
        addx.w  d3,d0

        move.b  (a1,d0.w),d6
        move.b  (a3,d6.w),d7
        add.b   d7,(a2)+
        asr.b   #1,d7
        add.b   d7,(a2)+
        add.w   d2,d1
        addx.w  d3,d0

        dbra    d5,.mocf_l_lp
.mocf_l_rem:
        andi.w  #3,d4
        subq.w  #1,d4
        bmi.w   .mocf_done
.mocfr_l_lp:
        move.b  (a1,d0.w),d6
        move.b  (a3,d6.w),d7
        add.b   d7,(a2)+
        asr.b   #1,d7
        add.b   d7,(a2)+
        add.w   d2,d1
        addx.w  d3,d0
        dbra    d4,.mocfr_l_lp
        bra.w   .mocf_done

        ; --- Soft-pan Right-primary: R += 100%, L += 50% ---
.mocf_r_start:
        subq.w  #1,d5
        bmi.s   .mocf_r_rem
.mocf_r_lp:
        move.b  (a1,d0.w),d6
        move.b  (a3,d6.w),d7
        add.b   d7,1(a2)
        asr.b   #1,d7
        add.b   d7,(a2)
        add.w   d2,d1
        addx.w  d3,d0

        move.b  (a1,d0.w),d6
        move.b  (a3,d6.w),d7
        add.b   d7,3(a2)
        asr.b   #1,d7
        add.b   d7,2(a2)
        add.w   d2,d1
        addx.w  d3,d0

        move.b  (a1,d0.w),d6
        move.b  (a3,d6.w),d7
        add.b   d7,5(a2)
        asr.b   #1,d7
        add.b   d7,4(a2)
        add.w   d2,d1
        addx.w  d3,d0

        move.b  (a1,d0.w),d6
        move.b  (a3,d6.w),d7
        add.b   d7,7(a2)
        asr.b   #1,d7
        add.b   d7,6(a2)
        add.w   d2,d1
        addx.w  d3,d0

        addq.l  #8,a2
        dbra    d5,.mocf_r_lp
.mocf_r_rem:
        andi.w  #3,d4
        subq.w  #1,d4
        bmi.s   .mocf_done
.mocfr_r_lp:
        move.b  (a1,d0.w),d6
        move.b  (a3,d6.w),d7
        add.b   d7,1(a2)
        asr.b   #1,d7
        add.b   d7,(a2)
        addq.l  #2,a2
        add.w   d2,d1
        addx.w  d3,d0
        dbra    d4,.mocfr_r_lp
.mocf_done:
        swap    d0
        move.w  d1,d0
        move.l  d0,4(a0)
        rts

.moc_slow:
        move.w  cur_mix_cnt(pc),d5
        subq.w  #1,d5
        moveq   #0,d6
        cmp.w   #4,d7
        bge.s   .mocs_slow
.mocm_slow:
        cmp.l   d3,d1
        blt.s   .mocms_s
        move.l  20(a0),d4               ; rep_len_fp
        beq.w   .moc_stop
        move.l  16(a0),d1               ; pos_fp = rep_start_fp
        add.l   d1,d4
        move.l  d4,d3                   ; end_fp = rep_start + rep_len
        move.l  d3,12(a0)
        cmp.l   d3,d1
        bge.w   .moc_stop
.mocms_s:
        move.l  d1,d0
        swap    d0
        move.b  (a1,d0.w),d6
        move.b  (a3,d6.w),d0
        btst    #0,d7
        bne.s   .mocms_r
        add.b   d0,(a2)
        asr.b   #1,d0
        add.b   d0,1(a2)
        bra.s   .mocms_n
.mocms_r:
        add.b   d0,1(a2)
        asr.b   #1,d0
        add.b   d0,(a2)
.mocms_n:
        addq.l  #2,a2
        add.l   d2,d1
        dbra    d5,.mocm_slow
        move.l  d1,4(a0)
        rts

.mocs_slow:
        cmp.l   d3,d1
        blt.s   .mocss_s
        move.w  26(a0),d4               ; signed repeat count
        beq.s   .moc_stop
        bmi.s   .mocss_inf
        subq.w  #1,26(a0)
.mocss_inf:
        moveq   #0,d1
.mocss_s:
        move.l  d1,d0
        swap    d0
        move.b  (a1,d0.w),d6
        move.b  (a3,d6.w),d0
        btst    #0,d7
        bne.s   .mocss_r
        add.b   d0,(a2)
        asr.b   #1,d0
        add.b   d0,1(a2)
        bra.s   .mocss_n
.mocss_r:
        add.b   d0,1(a2)
        asr.b   #1,d0
        add.b   d0,(a2)
.mocss_n:
        addq.l  #2,a2
        add.l   d2,d1
        dbra    d5,.mocs_slow
        move.l  d1,4(a0)
        rts

.moc_adv_only:
        move.l  d2,d0
        mulu.w  cur_mix_cnt(pc),d0
        add.l   d0,d1
        cmp.l   d3,d1
        blt.s   .moc_save
        cmp.w   #4,d7
        bge.s   .moc_stop
        move.l  20(a0),d6
        beq.s   .moc_stop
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
        lea     mus_row_rem(pc),a0
        move.w  cur_mix_cnt(pc),d0
        sub.w   d0,(a0)
        bgt.w   .seq_effects            ; not a new row yet -> run per-tick effects

        move.w  mus_row_samples(pc),d0
        add.w   d0,(a0)                 ; preserve fractional sample remainder across VBLs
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
        beq.w   .next_ch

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

        ; step_fp = ((1773447 / 12517) * 65536 / 4) / period << 2 (Amiga SoundFX uses period * 2)
        move.l  #2321652,d4
        divu.w  d0,d4
        and.l   #$ffff,d4
        lsl.l   #2,d4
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
; ste_blitter_rect: Hooked at 0x078c8 (rect copy: sub_0078e4)
; 4(sp)=src.l, 8(sp)=dst.l, 12(sp)=off.w, 14(sp)=n_chunks_8b.w,
; 16(sp)=gap.w, 18(sp)=n_rows.w
; ---------------------------------------------------------------------------
ste_blitter_rect:
        tst.w   14(a7)
        ble.s   .br_ret
        tst.w   18(a7)
        ble.s   .br_ret
        lea     has_blitter(pc),a0
        tst.w   (a0)
        beq.w   .cpu_rect
        movem.l d0-d2/a0-a2,-(a7)
        move.w  24+12(a7),d0            ; off.w (signed)
        ext.l   d0
        move.l  24+4(a7),d1
        add.l   d0,d1                   ; src + off
        move.l  24+8(a7),d2
        add.l   d0,d2                   ; dst + off
        lea     .br_src(pc),a0
        move.l  d1,(a0)+                ; .br_src
        move.l  d2,(a0)+                ; .br_dst
        move.w  24+14(a7),d0
        lsl.w   #2,d0                   ; x_cnt = n_chunks_8b * 4 words
        move.w  d0,(a0)+                ; .br_xcnt
        move.w  24+16(a7),d0
        addq.w  #2,d0                   ; y_inc = gap + 2
        move.w  d0,(a0)+                ; .br_yinc
        move.w  24+18(a7),(a0)          ; .br_ycnt = n_rows
        pea     .sup_blt_rect(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
        movem.l (a7)+,d0-d2/a0-a2
.br_ret:
        rts

.br_src:        dc.l    0
.br_dst:        dc.l    0
.br_xcnt:       dc.w    0
.br_yinc:       dc.w    0
.br_ycnt:       dc.w    0

.sup_blt_rect:
        move.w  #2,$ffff8a20.w          ; src x inc = 2
        move.w  .br_yinc(pc),$ffff8a22.w ; src y inc = gap + 2
        move.l  .br_src(pc),$ffff8a24.w
        move.w  #$ffff,$ffff8a28.w      ; endmask 1
        move.w  #$ffff,$ffff8a2a.w      ; endmask 2
        move.w  #$ffff,$ffff8a2c.w      ; endmask 3
        move.w  #2,$ffff8a2e.w          ; dst x inc = 2
        move.w  .br_yinc(pc),$ffff8a30.w ; dst y inc = gap + 2
        move.l  .br_dst(pc),$ffff8a32.w
        move.w  .br_xcnt(pc),$ffff8a36.w
        move.w  .br_ycnt(pc),$ffff8a38.w
        move.b  #2,$ffff8a3a.w          ; HOP = source
        move.b  #3,$ffff8a3b.w          ; OP = source
        clr.b   $ffff8a3d.w             ; skew = 0
        move.b  #$80,$ffff8a3c.w        ; busy, non-HOG (never starves IKBD ACIA)
.br_wait:
        tas.b   $ffff8a3c.w
        bmi.s   .br_wait
        rts

.cpu_rect:
        movem.l d2-d3,-(a7)
        movea.l 8+4(a7),a0              ; src
        movea.l 8+8(a7),a1              ; dst
        move.w  8+12(a7),d0             ; off.w
        ext.l   d0
        adda.l  d0,a0
        adda.l  d0,a1
        move.w  8+14(a7),d1             ; n_chunks_8b
        subq.w  #1,d1
        move.w  8+16(a7),d2             ; gap.w
        ext.l   d2
        move.w  8+18(a7),d0             ; n_rows
        subq.w  #1,d0
.cr_row:
        move.w  d1,d3
.cr_col:
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        dbra    d3,.cr_col
        adda.l  d2,a0
        adda.l  d2,a1
        dbra    d0,.cr_row
        movem.l (a7)+,d2-d3
        rts

; ---------------------------------------------------------------------------
; ste_blitter_copylines: Hooked at 0x0f34a (copyLines: sub_00f366)
; 4(sp)=unused.w, 6(sp)=n_lines.w, 8(sp)=src.l, 12(sp)=dst.l
; Copies n_lines * 160 bytes (80 words/line).
; ---------------------------------------------------------------------------
ste_blitter_copylines:
        tst.w   6(a7)
        ble.s   .bcl_ret
        lea     has_blitter(pc),a0
        tst.w   (a0)
        beq.w   .cpu_copylines
        movem.l d0-d2/a0-a2,-(a7)
        lea     .bcl_src(pc),a0
        move.l  24+8(a7),(a0)+          ; src
        move.l  24+12(a7),(a0)+         ; dst
        move.w  24+6(a7),(a0)           ; n_lines
        pea     .sup_blt_copylines(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
        movem.l (a7)+,d0-d2/a0-a2
.bcl_ret:
        rts

.bcl_src:       dc.l    0
.bcl_dst:       dc.l    0
.bcl_ycnt:      dc.w    0

.sup_blt_copylines:
        move.w  #2,$ffff8a20.w          ; src x inc = 2
        move.w  #2,$ffff8a22.w          ; src y inc = 2
        move.l  .bcl_src(pc),$ffff8a24.w
        move.w  #$ffff,$ffff8a28.w      ; endmask 1
        move.w  #$ffff,$ffff8a2a.w      ; endmask 2
        move.w  #$ffff,$ffff8a2c.w      ; endmask 3
        move.w  #2,$ffff8a2e.w          ; dst x inc = 2
        move.w  #2,$ffff8a30.w          ; dst y inc = 2
        move.l  .bcl_dst(pc),$ffff8a32.w
        move.w  #80,$ffff8a36.w         ; x_cnt = 80 words (160 bytes)
        move.w  .bcl_ycnt(pc),$ffff8a38.w
        move.b  #2,$ffff8a3a.w          ; HOP = source
        move.b  #3,$ffff8a3b.w          ; OP = source
        clr.b   $ffff8a3d.w             ; skew = 0
        move.b  #$80,$ffff8a3c.w        ; busy, non-HOG
.bcl_wait:
        tas.b   $ffff8a3c.w
        bmi.s   .bcl_wait
        rts

.cpu_copylines:
        move.w  6(a7),d0
        subq.w  #1,d0
        movea.l 8(a7),a0
        movea.l 12(a7),a1
.ccl_row:
        moveq   #4,d1                   ; 5 * 32 bytes = 160 bytes/line
.ccl_blk:
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        dbra    d1,.ccl_blk
        dbra    d0,.ccl_row
        rts

; ---------------------------------------------------------------------------
; ste_blitter_clear32k: Hooked at 0x0f3b6 (clear32k)
; 4(sp)=dst.l
; ---------------------------------------------------------------------------
ste_blitter_clear32k:
        lea     has_blitter(pc),a0
        tst.w   (a0)
        beq.w   .cpu_clear32k
        movem.l d0-d2/a0-a2,-(a7)
        lea     .bclr_dst(pc),a0
        move.l  24+4(a7),(a0)
        pea     .sup_blt_clear32k(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
        movem.l (a7)+,d0-d2/a0-a2
        rts

.bclr_dst:      dc.l    0

.sup_blt_clear32k:
        move.w  #$ffff,$ffff8a28.w      ; endmask 1
        move.w  #$ffff,$ffff8a2a.w      ; endmask 2
        move.w  #$ffff,$ffff8a2c.w      ; endmask 3
        move.w  #2,$ffff8a2e.w          ; dst x inc = 2
        move.w  #2,$ffff8a30.w          ; dst y inc = 2
        move.l  .bclr_dst(pc),$ffff8a32.w
        move.w  #160,$ffff8a36.w        ; x_cnt = 160 words
        move.w  #100,$ffff8a38.w        ; y_cnt = 100 rows (32,000 bytes)
        clr.b   $ffff8a3a.w             ; HOP = all ones
        clr.b   $ffff8a3b.w             ; OP = all zeros
        clr.b   $ffff8a3d.w             ; skew = 0
        move.b  #$80,$ffff8a3c.w        ; busy, non-HOG
.bclr_wait:
        tas.b   $ffff8a3c.w
        bmi.s   .bclr_wait
        rts

.cpu_clear32k:
        movea.l 4(a7),a0
        move.w  #999,d0
.cclr_lp:
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        dbra    d0,.cclr_lp
        rts

; ---------------------------------------------------------------------------
; ste_fade_hook: Hooked at 0x12102 (fadeColor(color, dr, dg, db) -> d0.w)
; Uses 4-bit STe RGB (bit 3 = LSB) when has_ste_dma != 0.
; ---------------------------------------------------------------------------
ste_fade_hook:
        movem.l d1-d5,-(a7)
        move.w  20+4(a7),d0             ; color
        lea     patch_table-$6150(pc),a0 ; TEXT + $12400
        cmpa.l  20(a7),a0               ; caller >= TEXT+$12400 (modifyColor)?
        ble.w   .fade_st
        lea     has_ste_dma(pc),a0
        tst.w   (a0)
        beq.w   .fade_st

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

; ---------------------------------------------------------------------------
; ste_mousevec: Chained on Kbdvbase()+16; captures IKBD button bits into ste_mbtn
; ---------------------------------------------------------------------------
ste_mousevec:
        movem.l d0-d1/a1,-(a7)
        move.b  (a0),d0                 ; IKBD mouse header ($f8..$fb)
        moveq   #0,d1
        btst    #1,d0                   ; IKBD bit 1 = Left
        beq.s   .smv_no_l
        or.w    #1,d1                   ; VDI bit 0 = Left
.smv_no_l:
        btst    #0,d0                   ; IKBD bit 0 = Right
        beq.s   .smv_no_r
        or.w    #2,d1                   ; VDI bit 1 = Right
.smv_no_r:
        lea     ste_mbtn(pc),a1
        move.w  d1,(a1)
        or.w    d1,2(a1)                ; latch button press until polled by ste_vq_mouse
        movem.l (a7)+,d0-d1/a1
        move.l  old_mousevec(pc),-(a7)
        rts

; ---------------------------------------------------------------------------
; ste_vq_mouse: Hooked at 0x03268 (vq_mouse(handle, &btn, &mx, &my))
; Reads ste_mbtn | ste_mbtn_latch + Line-A GCURX (-$25a), GCURY (-$258) without VDI.
; ---------------------------------------------------------------------------
ste_vq_mouse:
        movem.l d0/a0-a1,-(a7)
        move.l  linea_ptr(pc),d0
        beq.s   .vqm_zero
        movea.l d0,a0
        lea     ste_mbtn(pc),a1
        move.w  (a1),d0                 ; live button state
        bclr    #0,3(a1)                ; atomically consume Left press latch
        beq.s   .vqm_no_ll
        or.w    #1,d0
.vqm_no_ll:
        bclr    #1,3(a1)                ; atomically consume Right press latch
        beq.s   .vqm_no_rl
        or.w    #2,d0
.vqm_no_rl:
        movea.l 12+6(a7),a1             ; &btn
        move.w  d0,(a1)
        movea.l 12+10(a7),a1            ; &mx
        move.w  -$25a(a0),(a1)          ; GCURX
        movea.l 12+14(a7),a1            ; &my
        move.w  -$258(a0),(a1)          ; GCURY
        movem.l (a7)+,d0/a0-a1
        rts
.vqm_zero:
        movea.l 12+6(a7),a1
        clr.w   (a1)
        movea.l 12+10(a7),a1
        clr.w   (a1)
        movea.l 12+14(a7),a1
        clr.w   (a1)
        movem.l (a7)+,d0/a0-a1
        rts

; ---------------------------------------------------------------------------
; ste_vsc_form: Hooked at 0x031f0 (vsc_form(handle, pcurform)) -> Line-A $a00b
; ---------------------------------------------------------------------------
ste_vsc_form:
        movem.l d0-d2/a0-a2,-(a7)
        move.l  linea_ptr(pc),d0
        beq.s   .vsf_ret
        movea.l d0,a0
        move.l  8(a0),-(a7)             ; save INTIN
        move.l  28+6(a7),8(a0)          ; INTIN = pcurform
        dc.w    $a00b                   ; Line-A transform mouse
        movea.l linea_ptr(pc),a0
        move.l  (a7)+,8(a0)             ; restore INTIN
.vsf_ret:
        movem.l (a7)+,d0-d2/a0-a2
        rts

; ---------------------------------------------------------------------------
; ste_v_show_c: Hooked at 0x03220 (v_show_c(handle, reset)) -> Line-A $a009
; ---------------------------------------------------------------------------
ste_v_show_c:
        movem.l d0-d2/a0-a2,-(a7)
        move.l  linea_ptr(pc),d0
        beq.s   .vsc_ret
        movea.l d0,a0
        move.l  8(a0),-(a7)             ; save INTIN
        lea     linea_intin_tmp(pc),a1
        move.w  28+6(a7),(a1)           ; reset flag
        move.l  a1,8(a0)
        dc.w    $a009                   ; Line-A show mouse
        movea.l linea_ptr(pc),a0
        move.l  (a7)+,8(a0)             ; restore INTIN
.vsc_ret:
        movem.l (a7)+,d0-d2/a0-a2
        rts

; ---------------------------------------------------------------------------
; ste_v_hide_c: Hooked at 0x03248 (v_hide_c(handle)) -> Line-A $a00a
; ---------------------------------------------------------------------------
ste_v_hide_c:
        movem.l d0-d2/a0-a2,-(a7)
        dc.w    $a00a                   ; Line-A hide mouse
        movem.l (a7)+,d0-d2/a0-a2
        rts

; ---------------------------------------------------------------------------
; draw_card_tick: Draw a 6x5 colour-15 tick on the copy-protection menu when active
; 4(sp) on entry is src 32KB screen buffer.
; ---------------------------------------------------------------------------
draw_card_tick:
        movem.l d0-d7/a0-a2,-(a7)
        move.l  saved_a4(pc),d0
        beq.w   .dct_ret
        movea.l d0,a0
        adda.l  #-$6aaa,a0
        cmpi.w  #99,$190(a0)            ; global[0xc8] == 99?
        bne.w   .dct_ret
        move.w  $1c2(a0),d0             ; row = global[0xe1]
        bmi.w   .dct_ret
        cmpi.w  #12,d0
        bgt.w   .dct_ret
        move.w  $1c0(a0),d1             ; mx = global[0xe0]
        cmpi.w  #1,d1
        blt.w   .dct_ret
        cmpi.w  #300,d1
        bgt.w   .dct_ret

        mulu.w  #10,d0
        add.w   #41,d0                  ; y = 41 + row * 10
        subq.w  #8,d1                   ; x = mx - 8 (outside left menu border)
        cmpi.w  #2,d1
        bge.s   .dct_x_ok
        moveq   #2,d1
.dct_x_ok:
        movea.l 44+8(a7),a1             ; src screen buffer (11 regs=44B + bsr ret=4B + caller ret=4B)
        move.w  d0,d7
        subq.w  #1,d7                   ; y - 1
        mulu.w  #160,d7
        lea     0(a1,d7.l),a2           ; backing row 0 ptr

        ; Clear 8x7 black backing badge at (x-1, y-1)..(x+6, y+5)
        moveq   #6,d7                   ; 7 rows
.dct_bg_row:
        moveq   #7,d5                   ; 8 cols
        move.w  d1,d2
        subq.w  #1,d2                   ; px = x - 1
.dct_bg_col:
        move.w  d2,d3
        lsr.w   #4,d3
        lsl.w   #3,d3
        move.w  d2,d4
        andi.w  #15,d4
        move.w  #$8000,d6
        lsr.w   d4,d6
        not.w   d6
        and.w   d6,0(a2,d3.w)
        and.w   d6,2(a2,d3.w)
        and.w   d6,4(a2,d3.w)
        and.w   d6,6(a2,d3.w)
        addq.w  #1,d2
        dbra    d5,.dct_bg_col
        adda.w  #160,a2
        dbra    d7,.dct_bg_row

        mulu.w  #160,d0
        adda.l  d0,a1                   ; a1 = tick row 0 pointer

        lea     .tick_bmp(pc),a2
        moveq   #4,d7                   ; 5 rows
.dct_row:
        move.b  (a2)+,d6
        moveq   #5,d5                   ; 6 cols (bit 5..0)
        move.w  d1,d2                   ; px = x
.dct_col:
        btst    d5,d6
        beq.s   .dct_skip
        move.w  d2,d3
        lsr.w   #4,d3
        lsl.w   #3,d3                   ; word_off = (px >> 4) * 8
        move.w  d2,d4
        andi.w  #15,d4
        move.w  #$8000,d0
        lsr.w   d4,d0                   ; pixel mask
        or.w    d0,0(a1,d3.w)
        or.w    d0,2(a1,d3.w)
        or.w    d0,4(a1,d3.w)
        or.w    d0,6(a1,d3.w)
.dct_skip:
        addq.w  #1,d2
        dbra    d5,.dct_col
        adda.w  #160,a1
        dbra    d7,.dct_row
.dct_ret:
        movem.l (a7)+,d0-d7/a0-a2
        rts
.tick_bmp:
        dc.b    $01,$03,$26,$1c,$18,0

; ---------------------------------------------------------------------------
; ste_script_hook: Hooked at 0x0ddfe (replaces move.w -$6(a6),d0; beq.w $b3f0)
; ---------------------------------------------------------------------------
ste_script_hook:
        lea     audio_switch_req(pc),a0
        tst.w   (a0)
        beq.s   .ssh_no_aud
        clr.w   (a0)
        bsr.w   ste_apply_audio_switch
.ssh_no_aud:
        bsr.s   ste_check_intro_skip
        move.w  -$6(a6),d0
        bne.s   .ssh_exit
        movea.l a5,a0
        adda.l  #$b3f0,a0
        jmp     (a0)
.ssh_exit:
        movem.l (a7)+,d7/a3
        unlk    a6
        rts

; ---------------------------------------------------------------------------
; ste_check_intro_skip: User-mode handler for Esc -> "Skip intro? (Y/N)"
; ---------------------------------------------------------------------------
ste_check_intro_skip:
        lea     intro_prompt_req(pc),a0
        tst.w   (a0)
        beq.w   .cis_ret
        clr.w   (a0)
        lea     intro_prompt_busy(pc),a0
        move.w  #1,(a0)
        movem.l d0-d7/a0-a5,-(a7)
        move.l  saved_a4(pc),d0
        beq.w   .cis_done
        move.l  saved_a5(pc),d1
        beq.w   .cis_done

        ; Query physical screen base via XBIOS Physbase()
        move.w  #2,-(a7)
        trap    #14
        addq.l  #2,a7
        movea.l d0,a3                   ; a3 = physbase

        ; Save 64 scanlines (y=70..133 -> +11200, 10240 bytes) to dlg_save_ptr
        move.l  dlg_save_ptr(pc),d0
        beq.s   .cis_drain
        movea.l a3,a0
        adda.w  #11200,a0
        movea.l d0,a1
        move.w  #2559,d2
.cis_save_lp:
        move.l  (a0)+,(a1)+
        dbra    d2,.cis_save_lp

.cis_drain:
        move.w  #$0b,-(a7)              ; GEMDOS Cconis
        trap    #1
        addq.l  #2,a7
        tst.w   d0
        beq.s   .cis_draw_box
        move.w  #$07,-(a7)              ; GEMDOS Crawcin
        trap    #1
        addq.l  #2,a7
        bra.s   .cis_drain

.cis_draw_box:
        ; Save palette[0] and palette[15], set black bg + bright white fg
        pea     .sup_pal_on(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7

        ; Clear box area y=84..115 (32 rows), x=64..255 (col16 4..15 = 12 chunks = 96B/row)
        movea.l a3,a0
        adda.w  #84*160+32,a0           ; y=84, col16=4
        moveq   #31,d0
.cdb_clr_row:
        moveq   #23,d1                  ; 24 longs = 96 bytes
.cdb_clr_l:
        clr.l   (a0)+
        dbra    d1,.cdb_clr_l
        adda.w  #64,a0                  ; 160 - 96 = 64
        dbra    d0,.cdb_clr_row

        ; Draw 1px white border (colour 15 = all 4 planes): top y=85, bottom y=114
        movea.l a3,a0
        adda.w  #85*160+32,a0
        movea.l a3,a1
        adda.w  #114*160+32,a1
        moveq   #47,d0                  ; 12 chunks * 4 words = 48 words
.cdb_hbdr:
        move.w  #$ffff,(a0)+
        move.w  #$ffff,(a1)+
        dbra    d0,.cdb_hbdr

        ; Left (x=64 -> $8000 at +0) and right (x=255 -> $0001 at +88) edges y=86..113
        movea.l a3,a0
        adda.w  #86*160+32,a0
        moveq   #27,d0
.cdb_vbdr:
        move.w  #$8000,d1
        or.w    d1,(a0)
        or.w    d1,2(a0)
        or.w    d1,4(a0)
        or.w    d1,6(a0)
        moveq   #1,d1
        or.w    d1,88(a0)
        or.w    d1,90(a0)
        or.w    d1,92(a0)
        or.w    d1,94(a0)
        adda.w  #160,a0
        dbra    d0,.cdb_vbdr

        ; Draw "SKIP INTRO? (Y/N)" at y=96, x=88
        lea     skip_msg_str(pc),a0
        bsr.w   .cdb_draw_str

.cis_poll:
        move.w  #$0b,-(a7)              ; GEMDOS Cconis
        trap    #1
        addq.l  #2,a7
        tst.w   d0
        beq.s   .cis_poll
        move.w  #$07,-(a7)              ; GEMDOS Crawcin
        trap    #1
        addq.l  #2,a7

        cmp.b   #'y',d0
        beq.s   .cis_yes
        cmp.b   #'Y',d0
        beq.s   .cis_yes
        cmp.b   #'o',d0                 ; FR Oui
        beq.s   .cis_yes
        cmp.b   #'O',d0
        beq.s   .cis_yes
        cmp.b   #'s',d0                 ; ES/IT Si
        beq.s   .cis_yes
        cmp.b   #'S',d0
        beq.s   .cis_yes
        cmp.b   #'n',d0
        beq.s   .cis_no
        cmp.b   #'N',d0
        beq.s   .cis_no
        cmp.b   #$1b,d0                 ; Esc
        beq.s   .cis_no
        bra.s   .cis_poll

.cis_yes:
        ; Overwrite prompt with localized "LOADING..." and stop music immediately
        lea     loading_msg_str(pc),a0
        bsr.w   .cdb_draw_str
        movea.l saved_a4(pc),a4
        movea.l saved_a5(pc),a5
        bsr.w   ste_stop_song
        movea.l saved_a4(pc),a4
        ; Queue AIRPORT.PRC / AEROPORT.REL / AIRPORT.OBJ / AEROPORT.MSG directly
        lea     .air_prc(pc),a0
        lea     -$6808(a4),a1
        bsr.s   .cis_strcpy
        lea     .air_rel(pc),a0
        lea     -$67f4(a4),a1
        bsr.s   .cis_strcpy
        lea     .air_obj(pc),a0
        lea     -$67e0(a4),a1
        bsr.s   .cis_strcpy
        lea     .air_msg(pc),a0
        lea     -$67cc(a4),a1
        bsr.s   .cis_strcpy
        move.w  #1,-$680a(a4)           ; trigger part switch at mainLoop ($8ed6)!
        movea.l a4,a0
        adda.l  #-$6aaa,a0
        move.w  #2,$1e0(a0)             ; ensure global[0xf0] = 2 (Airport lobby)
        clr.w   $1e8(a0)                ; global[0xf4] = 0
        clr.w   $1ea(a0)                ; global[0xf5] = 0
        bra.s   .cis_sync_kbd

.cis_strcpy:
        move.b  (a0)+,(a1)+
        bne.s   .cis_strcpy
        rts

.cis_no:
        bsr.w   .cis_restore_bg
        pea     .sup_pal_off(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7

.cis_sync_kbd:
        move.l  kbd_iorec(pc),d0
        beq.s   .cis_done
        movea.l d0,a0
        lea     last_ibuftl(pc),a1
        move.w  8(a0),(a1)

.cis_done:
        lea     intro_prompt_busy(pc),a0
        clr.w   (a0)
        movem.l (a7)+,d0-d7/a0-a5
.cis_ret:
        rts

; Draw 0-terminated string a0 at y=96..103, x=88 on physbase a3 using TOS 8x8 ROM font
.cdb_draw_str:
        move.l  a0,-(a7)
        dc.w    $a000
        movea.l 4(a1),a2                ; 8x8 FONT_HDR
        movea.l $4c(a2),a1              ; dat_table
        move.w  $50(a2),d4              ; form_width
        movea.l (a7)+,a0
        movea.l a3,a2
        adda.w  #96*160+(88>>4)*8+1,a2  ; x=88 -> col16=5, low byte (+1)
        moveq   #1,d5
.cdb_ch_lp:
        moveq   #0,d0
        move.b  (a0)+,d0
        beq.s   .cdb_str_ret
        lea     0(a1,d0.w),a4
        movea.l a2,a5
        moveq   #7,d1
.cdb_glyph_row:
        move.b  (a4),d2
        move.b  d2,(a5)
        move.b  d2,2(a5)
        move.b  d2,4(a5)
        move.b  d2,6(a5)
        adda.w  d4,a4
        adda.w  #160,a5
        dbra    d1,.cdb_glyph_row
        cmp.w   #1,d5
        bne.s   .cdb_even_x
        addq.l  #7,a2
        moveq   #0,d5
        bra.s   .cdb_ch_lp
.cdb_even_x:
        addq.l  #1,a2
        moveq   #1,d5
        bra.s   .cdb_ch_lp
.cdb_str_ret:
        rts

.sup_pal_on:
        lea     .cis_pal0(pc),a0
        move.w  $ffff8240.w,(a0)+
        move.w  $ffff825e.w,(a0)
        clr.w   $ffff8240.w
        move.w  #$0777,$ffff825e.w
        rts

.sup_pal_off:
        lea     .cis_pal0(pc),a0
        move.w  (a0)+,$ffff8240.w
        move.w  (a0),$ffff825e.w
        rts

.cis_pal0:      dc.w    0
.cis_pal15:     dc.w    0

.cis_restore_bg:
        move.l  dlg_save_ptr(pc),d0
        beq.s   .crb_ret
        movea.l d0,a0
        movea.l a3,a1
        adda.w  #11200,a1
        move.w  #2559,d2
.crb_lp:
        move.l  (a0)+,(a1)+
        dbra    d2,.crb_lp
.crb_ret:
        rts

        even
.air_prc:
        dc.b    "AIRPORT.PRC",0
.air_rel:
        dc.b    "AEROPORT.REL",0
.air_obj:
        dc.b    "AIRPORT.OBJ",0
.air_msg:
        dc.b    "AEROPORT.MSG",0
        even

mix_buf:        ds.w    MAX_MIX

; ---------------------------------------------------------------------------
; ste_mode_select: Graphical 16-colour STe spy-dossier mode selection at boot
; ---------------------------------------------------------------------------
ste_mode_select:
        movem.l d0-d7/a0-a6,-(a7)

        move.w  #2,-(a7)                ; XBIOS Physbase()
        trap    #14
        addq.l  #2,a7
        movea.l d0,a3                   ; a3 = physbase

        ; Black out palette & clear screen
        pea     .sms_pal_black(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7

        movea.l a3,a0
        move.w  #7999,d0
.sms_clr_scr:
        clr.l   (a0)+
        dbra    d0,.sms_clr_scr

        ; Unpack 4 PackBits-RLE bitplanes from mode_screen_rle + 256 into physbase (a3)
        lea     mode_screen_rle+256(pc),a0
        moveq   #0,d7                   ; plane = 0..3
.sms_plane_lp:
        movea.l a3,a1
        move.w  d7,d0
        add.w   d0,d0
        adda.w  d0,a1                   ; a1 = a3 + plane*2
        moveq   #0,d6                   ; phase = 0 (hi byte) / 1 (lo byte)
        move.w  #8000,d5                ; bytes remaining in this plane
.sms_rle_tok:
        tst.w   d5
        ble.s   .sms_next_plane
        move.b  (a0)+,d0
        ext.w   d0
        bmi.s   .sms_rle_run
        ; Literal run of d0 + 1 bytes
        move.w  d0,d1
.sms_lit_lp:
        move.b  (a0)+,d2
        bsr.s   .sms_put_plane_byte
        subq.w  #1,d5
        dbra    d1,.sms_lit_lp
        bra.s   .sms_rle_tok
.sms_rle_run:
        cmp.w   #-128,d0
        beq.s   .sms_rle_tok
        neg.w   d0                      ; count - 1 = -d0
        move.w  d0,d1
        move.b  (a0)+,d2
.sms_run_lp:
        bsr.s   .sms_put_plane_byte
        subq.w  #1,d5
        dbra    d1,.sms_run_lp
        bra.s   .sms_rle_tok

.sms_next_plane:
        addq.w  #1,d7
        cmp.w   #4,d7
        blt.s   .sms_plane_lp

        ; Load 16-colour STe palette from mode_screen_rle
        pea     .sms_pal_load(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
        bra.s   .sms_drain

; Write byte d2.b to plane pointer a1 (toggling hi byte / lo byte+8)
.sms_put_plane_byte:
        tst.w   d6
        bne.s   .sms_ppb_lo
        move.b  d2,(a1)
        moveq   #1,d6
        rts
.sms_ppb_lo:
        move.b  d2,1(a1)
        addq.l  #8,a1
        moveq   #0,d6
        rts

.sms_drain:
        move.w  #$0b,-(a7)              ; GEMDOS Cconis
        trap    #1
        addq.l  #2,a7
        tst.w   d0
        beq.s   .sms_drained
        move.w  #$07,-(a7)              ; GEMDOS Crawcin
        trap    #1
        addq.l  #2,a7
        bra.s   .sms_drain
.sms_drained:
        lea     ste_mbtn_latch(pc),a0
        clr.w   (a0)

        ; Default d6 = 0 (Story Mode), d7 = 0 (t_top=0, t_bot=0)
        moveq   #0,d6
        moveq   #0,d7

        ; Position Line-A cursor at exact center (160, 100), set arrow shape, show cursor
        move.l  linea_ptr(pc),d0
        beq.s   .sms_loop
        movea.l d0,a0
        move.w  #160,-602(a0)
        move.w  #100,-600(a0)
        pea     .sms_arrow_mform(pc)
        clr.w   -(a7)
        bsr.w   ste_vsc_form
        addq.l  #6,a7
        clr.w   -(a7)                   ; reset = 0 (force show in Line-A $a009)
        clr.w   -(a7)
        bsr.w   ste_v_show_c
        addq.l  #4,a7

.sms_loop:
        move.w  #$25,-(a7)              ; XBIOS Vsync
        trap    #14
        addq.l  #2,a7

        ; Poll mouse position & left button
        move.l  linea_ptr(pc),d0
        beq.w   .sms_poll_kbd
        movea.l d0,a0
        move.w  -602(a0),d3             ; x
        move.w  -600(a0),d4             ; y

        moveq   #0,d5
        lea     ste_mbtn_latch(pc),a1
        bclr    #0,1(a1)
        bne.s   .sms_got_click
        lea     ste_mbtn(pc),a1
        btst    #0,1(a1)
        beq.s   .sms_check_hover
.sms_got_click:
        moveq   #1,d5

.sms_check_hover:
        ; Signed diagonal distance D = 5*x + 8*y - 1600
        muls.w  #5,d3
        lsl.w   #3,d4
        add.w   d4,d3
        sub.w   #1600,d3
        moveq   #0,d1                   ; t_top = 0
        moveq   #0,d2                   ; t_bot = 0
        tst.w   d3
        bge.s   .sms_in_bot
        moveq   #0,d6                   ; Story Mode (top-left)
        neg.w   d3
        ext.l   d3
        divs.w  #72,d3
        cmp.w   #15,d3
        ble.s   .sms_top_ok
        moveq   #15,d3
.sms_top_ok:
        move.w  d3,d1
        bra.s   .sms_chk_morph
.sms_in_bot:
        moveq   #1,d6                   ; Normal Mode (bottom-right)
        ext.l   d3
        divs.w  #72,d3
        cmp.w   #15,d3
        ble.s   .sms_bot_ok
        moveq   #15,d3
.sms_bot_ok:
        move.w  d3,d2
.sms_chk_morph:
        move.w  d1,d0
        lsl.w   #8,d0
        or.w    d2,d0
        cmp.w   d7,d0
        beq.s   .sms_chk_click
        move.w  d0,d7
        lea     .sms_cur_t(pc),a1
        move.w  d1,(a1)+
        move.w  d2,(a1)
        pea     .sms_pal_morph(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7
.sms_chk_click:
        tst.w   d5
        bne.w   .sms_confirm

.sms_poll_kbd:
        move.w  #$0b,-(a7)              ; GEMDOS Cconis
        trap    #1
        addq.l  #2,a7
        tst.w   d0
        beq.w   .sms_loop
        move.w  #$07,-(a7)              ; GEMDOS Crawcin
        trap    #1
        addq.l  #2,a7
        cmp.b   #'1',d0
        beq.s   .sms_pick0
        cmp.b   #'2',d0
        beq.s   .sms_pick1
        cmp.b   #$0d,d0                 ; Enter
        beq.s   .sms_confirm
        cmp.b   #' ',d0                 ; Space
        beq.s   .sms_confirm
        swap    d0                      ; scancode in low byte
        cmp.b   #$48,d0                 ; Up arrow
        beq.s   .sms_arrow0
        cmp.b   #$4b,d0                 ; Left arrow
        beq.s   .sms_arrow0
        cmp.b   #$50,d0                 ; Down arrow
        beq.s   .sms_arrow1
        cmp.b   #$4d,d0                 ; Right arrow
        beq.s   .sms_arrow1
        bra.w   .sms_loop

.sms_arrow0:
        move.w  #55,d3
        move.w  #35,d4
        bsr.s   .sms_move_cur
        bra.w   .sms_loop

.sms_arrow1:
        move.w  #265,d3
        move.w  #165,d4
        bsr.s   .sms_move_cur
        bra.w   .sms_loop

.sms_move_cur:
        move.l  linea_ptr(pc),d0
        beq.s   .smc_ret
        bsr.w   ste_v_hide_c
        movea.l linea_ptr(pc),a0
        move.w  d3,-602(a0)
        move.w  d4,-600(a0)
        clr.w   -(a7)
        clr.w   -(a7)
        bsr.w   ste_v_show_c
        addq.l  #4,a7
.smc_ret:
        rts

.sms_pick0:
        moveq   #0,d6
        bra.s   .sms_confirm
.sms_pick1:
        moveq   #1,d6

.sms_confirm:
        ; Set story_mode_flag = (d6 == 0) ? 1 : 0
        lea     story_mode_flag(pc),a0
        move.w  #1,(a0)
        tst.w   d6
        beq.s   .sms_hide_cur
        clr.w   (a0)

.sms_hide_cur:
        bsr.w   ste_v_hide_c

        ; Wait for mouse button release (50-VBL safety cap)
        moveq   #49,d7
.sms_rel_wait:
        lea     ste_mbtn(pc),a0
        tst.w   (a0)
        beq.s   .sms_rel_done
        move.w  #$25,-(a7)
        trap    #14
        addq.l  #2,a7
        dbra    d7,.sms_rel_wait
.sms_rel_done:
        lea     ste_mbtn_latch(pc),a0
        clr.w   (a0)

        ; Black out palette & clear physbase before AUTO00.PRC
        pea     .sms_pal_black(pc)
        move.w  #$26,-(a7)
        trap    #14
        addq.l  #6,a7

        movea.l a3,a0
        move.w  #7999,d0
.sms_clr_exit:
        clr.l   (a0)+
        dbra    d0,.sms_clr_exit

        ; Sync poll_hotkeys keyboard tail so key doesn't leak
        move.l  kbd_iorec(pc),d0
        beq.s   .sms_done
        movea.l d0,a0
        lea     last_ibuftl(pc),a1
        move.w  8(a0),(a1)

.sms_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

.sms_pal_black:
        lea     $ffff8240.w,a0
        moveq   #7,d0
.spb_lp:
        clr.l   (a0)+
        dbra    d0,.spb_lp
        rts

.sms_pal_load:
        lea     mode_screen_rle(pc),a0
        lea     $ffff8240.w,a1
        moveq   #7,d0
.spl_lp:
        move.l  (a0)+,(a1)+
        dbra    d0,.spl_lp
        rts

.sms_pal_morph:
        move.w  .sms_cur_t(pc),d0       ; t_top (0..15)
        lsl.w   #3,d0                   ; * 8 bytes (4 words)
        lea     mode_screen_rle+32(pc),a0
        adda.w  d0,a0
        lea     $ffff8242.w,a1
        move.l  (a0)+,(a1)+             ; indices 1, 2
        move.l  (a0)+,(a1)+             ; indices 3, 4
        move.w  .sms_cur_t+2(pc),d0     ; t_bot (0..15)
        mulu.w  #6,d0                   ; * 6 bytes (3 words)
        lea     mode_screen_rle+160(pc),a0
        adda.w  d0,a0
        move.l  (a0)+,(a1)+             ; indices 5, 6
        move.w  (a0)+,(a1)+             ; index 7
        rts

.sms_cur_t:     dc.w    0,0

        even
.sms_arrow_mform:
        dc.w    0,0,1,0,15
        ; 16-word mask (black outline)
        dc.w    $c000,$e000,$f000,$f800,$fc00,$fe00,$ff00,$ff80
        dc.w    $fe00,$fe00,$ef00,$cf00,$8780,$0780,$0380,$0000
        ; 16-word data (white arrow interior)
        dc.w    $0000,$4000,$6000,$7000,$7800,$7c00,$7e00,$7c00
        dc.w    $6c00,$4600,$0600,$0300,$0300,$0000,$0000,$0000

; ---------------------------------------------------------------------------
; ste_sysmenu_hook: Hooked at 0x0099f4 (replaces pea -$70b2(a4); jsr $34e(a5); adda.w #$c,a7)
; Entry stack: 4(sp)=count.w, 6(sp)=mx.w, 8(sp)=my.w, 10(sp)=width.w
; ---------------------------------------------------------------------------
ste_sysmenu_hook:
        movem.l d4-d7/a2-a3,-(a7)       ; +24 bytes -> args at 28..34(sp)
        move.w  28(a7),d4               ; count (4 or 5)
        move.w  30(a7),d5               ; mx
        move.w  32(a7),d6               ; my
        move.w  34(a7),d7               ; width

        ; Copy count * 20 bytes from -$70b2(a4) into .sysmenu_buf
        movea.l a4,a0
        adda.l  #-$70b2,a0
        lea     .sysmenu_buf(pc),a1
        move.w  d4,d0
        mulu.w  #20,d0
        subq.w  #1,d0
.ssm_cp:
        move.b  (a0)+,(a1)+
        dbra    d0,.ssm_cp

        ; Append localized "Story Mode: ON/OFF"
        lea     sm_on_str(pc),a2
        lea     story_mode_flag(pc),a3
        tst.w   (a3)
        bne.s   .ssm_app1
        lea     sm_off_str(pc),a2
.ssm_app1:
        moveq   #19,d0
.ssm_app1_lp:
        move.b  (a2)+,(a1)+
        dbra    d0,.ssm_app1_lp

        ; Append localized "Audio: ..." (20 bytes from aud_menu_strs[audio_mode_flag])
        move.w  audio_mode_flag(pc),d0
        cmp.w   #4,d0
        ble.s   .ssm_aidx_ok
        moveq   #0,d0
.ssm_aidx_ok:
        mulu.w  #20,d0
        lea     aud_menu_strs(pc),a2
        adda.w  d0,a2
        moveq   #19,d0
.ssm_app2_lp:
        move.b  (a2)+,(a1)+
        dbra    d0,.ssm_app2_lp

        ; Call makeSystemMenu(.sysmenu_buf, count+2, mx, my, width) via jsr $34e(a5)
        move.w  d7,-(a7)
        move.w  d6,-(a7)
        move.w  d5,-(a7)
        move.w  d4,d0
        addq.w  #2,d0
        move.w  d0,-(a7)
        pea     .sysmenu_buf(pc)
        jsr     $34e(a5)
        adda.w  #$c,a7

        cmp.w   d4,d0
        beq.s   .ssm_toggle_story
        addq.w  #1,d4
        cmp.w   d4,d0
        beq.s   .ssm_cycle_audio
        bra.w   .ssm_ret

.ssm_toggle_story:
        ; Selected our extra "Story Mode" entry -> toggle flag & mirror global[0xfe]
        lea     story_mode_flag(pc),a0
        eor.w   #1,(a0)
        move.w  (a0),d1
        movea.l a4,a1
        adda.l  #-$6aaa,a1
        move.w  d1,$1fc(a1)

        lea     sm_msg_on(pc),a0
        tst.w   d1
        bne.s   .ssm_box
        lea     sm_msg_off(pc),a0
        bra.s   .ssm_box

.ssm_cycle_audio:
        lea     audio_mode_flag(pc),a0
        move.w  (a0),d1
        addq.w  #1,d1
        cmp.w   #5,d1
        blt.s   .ssm_aud_set
        lea     has_ste_dma(pc),a1
        tst.w   (a1)
        bne.s   .ssm_aud_0
        moveq   #1,d1
        bra.s   .ssm_aud_set
.ssm_aud_0:
        moveq   #0,d1
.ssm_aud_set:
        move.w  d1,(a0)
        bsr.w   ste_apply_audio_switch
        lea     aud_msg_dma(pc),a0
        move.w  audio_mode_flag(pc),d0
        beq.s   .ssm_box
        lea     aud_msg_midi(pc),a0
        cmp.w   #1,d0
        beq.s   .ssm_box
        lea     aud_msg_ym(pc),a0
        cmp.w   #2,d0
        beq.s   .ssm_box
        lea     aud_msg_sfx(pc),a0
        cmp.w   #3,d0
        beq.s   .ssm_box
        lea     aud_msg_mute(pc),a0

.ssm_box:
        clr.w   -(a7)
        move.l  a0,-(a7)
        jsr     $2fa(a5)                ; drawSystemBox
        addq.l  #6,a7
        jsr     $3f0(a5)
        jsr     $3c6(a5)
        moveq   #-1,d0

.ssm_ret:
        movem.l (a7)+,d4-d7/a2-a3
        rts

.sysmenu_buf:   ds.b    140             ; up to 7 entries * 20 bytes
        even
        include "lang_inc.s"
        even
mode_screen_rle:
        incbin  "mode_screen.rle"
        even
