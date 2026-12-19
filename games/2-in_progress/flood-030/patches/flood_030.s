; ============================================================================
; Flood 030 (TT030 / Falcon 030 Deluxe Edition) — Milestone 1
;   - Native 68030 build (vasmm68k_mot -Ftos -m68030)
;   - _MCH cookie detection + TT-RAM/FastRAM Mxalloc (DMA/video strict ST-RAM)
;   - Cookie-free 68030 I+D cache flush helper
;   - 25,033 Hz linearly interpolated 4-ch stereo Virtual Paula DMA mixer
;     (full 65-level Amiga volume resolution, exact divu.l period stepping)
;   - Locked 50 Hz interpolated rendering (sprites + 1px smooth X & Y camera)
;     on clean linear ST-Low 320x200 ST-RAM buffers (RGB & VGA safe)
;   - Full v1.2.3 stability fixes (24-bit frontbuf, IKBD resync, TOS-safe
;     YM Port A motor-off, High-Score restore, staircase walk-anim fix)
;
; Linked into FLO_030.PRG by tools/build_flood_030.py (relocatable TOS .PRG).
; ============================================================================

; Hardware registers
BLT_BASE        equ     $ffff8a00
BLT_SRC_XINC    equ     $20
BLT_SRC_YINC    equ     $22
BLT_SRC_ADDR    equ     $24
BLT_ENDMASK1    equ     $28
BLT_ENDMASK2    equ     $2a
BLT_ENDMASK3    equ     $2c
BLT_DST_XINC    equ     $2e
BLT_DST_YINC    equ     $30
BLT_DST_ADDR    equ     $32
BLT_XCOUNT      equ     $36
BLT_YCOUNT      equ     $38
BLT_HOP         equ     $3a
BLT_OP          equ     $3b
BLT_LINE_NUM    equ     $3c
BLT_SKEW        equ     $3d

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

; 25,033 Hz stereo 8-bit: 500 bytes = 250 stereo frames = 9.987 ms/slot
; 8 slots x 500 B = 4,000 B ring buffer (~80 ms) strictly in ST-RAM.
DMA_RING_SLOTS  equ     8
DMA_SLOT_BYTES  equ     500
DMA_SLOT_FRAMES equ     250
DMA_RING_BYTES  equ     4000
DMA_STEP_NUM    equ     9285332         ; (3,546,895 << 16) / 25,033

; Virtual Paula channel struct (32 bytes per channel)
VCH_SAMP_PTR    equ     0       ; .l sample start addr
VCH_SAMP_LEN    equ     4       ; .l sample length in bytes
VCH_LOOP_PTR    equ     8       ; .l loop start addr
VCH_LOOP_LEN    equ     12      ; .l loop length in bytes (<=4 = one-shot)
VCH_POS_INT     equ     16      ; .l integer byte offset (full 32-bit for >32KB!)
VCH_POS_FRAC    equ     20      ; .w 16-bit fractional offset
VCH_STEP_INT    equ     22      ; .w integer step per 25,033 Hz sample
VCH_STEP_FRAC   equ     24      ; .w fractional step per 25,033 Hz sample
VCH_VOL         equ     26      ; .w volume (0..64)
VCH_ACTIVE      equ     28      ; .b 0=off, 1=playing
VCH_SIZE        equ     32

MAX_LIN_SPR     equ     96

; Exported jump table at start of patch (fixed offsets matching build_flood_030.py)
        section text

patch_entry:
        bra.w   patch_init              ; +0
        bra.w   patch_vbl_pace          ; +4
        bra.w   patch_draw_tiles        ; +8
        bra.w   patch_spr32             ; +12
        bra.w   patch_ym_safe           ; +16
        bra.w   patch_cam_x             ; +20
        bra.w   patch_vbl_audio         ; +24
        bra.w   patch_title_hook        ; +28
        bra.w   patch_game_hook         ; +32
        bra.w   patch_sfx_hook          ; +36
        bra.w   patch_exit_hook         ; +40
        bra.w   vpaula_update           ; +44
        bra.w   vpaula_stop_ch          ; +48
        bra.w   vpaula_stop_all         ; +52
        bra.w   patch_water_scroll      ; +56

ptr_orig_init:     dc.l 0               ; +60
ptr_vbl_cnt:       dc.l 0               ; +64
ptr_vbl_flag:      dc.l 0               ; +68
ptr_tiles_cpu_eq:  dc.l 0               ; +72
ptr_tiles_cpu_ne:  dc.l 0               ; +76
ptr_spr32_cpu:     dc.l 0               ; +80
ptr_scroll_x:      dc.l 0               ; +84
ptr_player_x:      dc.l 0               ; +88
ptr_orig_vbl_mus:  dc.l 0               ; +92
ptr_orig_title:    dc.l 0               ; +96
ptr_orig_game:     dc.l 0               ; +100
ptr_orig_sfx_cont: dc.l 0               ; +104
ptr_orig_exit:     dc.l 0               ; +108
ptr_am_blob:       dc.l 0               ; +112
ptr_max_scroll_x:  dc.l 0               ; +116
ptr_cam_y_cont:    dc.l 0               ; +120
ptr_cam_x_cpu:     dc.l 0               ; +124
ptr_water_map:     dc.l 0               ; +128
ptr_wblocks_ptr:   dc.l 0               ; +132
ptr_water_tog:     dc.l 0               ; +136
ptr_scroll_y:      dc.l 0               ; +140
ptr_backbuf:       dc.l 0               ; +144
ptr_water_cpu:     dc.l 0               ; +148
ptr_frontbuf:      dc.l 0               ; +152
ptr_joy_byte:      dc.l 0               ; +156
ptr_orig_kbd_key:  dc.l 0               ; +160
        bra.w   patch_ikbd_isr          ; +164
ptr_surf_bits:     dc.l 0               ; +168
ptr_water_depth:   dc.l 0               ; +172
        bra.w   patch_anim_step         ; +176
        bra.w   patch_spr_entry         ; +180
        bra.w   patch_lin50_flip        ; +184
ptr_player_y:      dc.l 0               ; +188
ptr_max_scroll_y:  dc.l 0               ; +192
ptr_map_base:      dc.l 0               ; +196
ptr_tileset_ptr:   dc.l 0               ; +200
ptr_spr16_ptr:     dc.l 0               ; +204
ptr_spr32_ptr_loc: dc.l 0               ; +208
ptr_orig_spr_cont: dc.l 0               ; +212
ptr_orig_flip:     dc.l 0               ; +216
ptr_water_active:  dc.l 0               ; +220
        bra.w   patch_lin50_dissolve    ; +224
ptr_orig_dissolve: dc.l 0               ; +228
        bra.w   patch_load_level_hook   ; +232
ptr_orig_load_level: dc.l 0             ; +236
ptr_disk_busy:     dc.l 0               ; +240

; Fixed diagnostic header (+244) so test harness can inspect live telemetry
diag_block:
diag_magic:        dc.l "F030"          ; +244
diag_mch:          dc.l 0               ; +248 (_MCH cookie value)
diag_flags:        dc.l 0               ; +252 bit0=is_tt, bit1=is_falcon, bit2=blt, bit3=dma, bit4=ttram_used, bit5=lin50_ready, bit6=am_dma_ready, bit7=cache_flushed
diag_audio_rate:   dc.l 25033           ; +256
diag_dma_ring:     dc.l 0               ; +260 (must be ST-RAM < $01000000)
diag_am_mus:       dc.l 0               ; +264 (TT-RAM preferred)
diag_am_sfx:       dc.l 0               ; +268 (TT-RAM preferred)
diag_lin_flips:    dc.l 0               ; +272 total 50 Hz display flips
diag_logic_ticks:  dc.l 0               ; +276 total 25 Hz logic ticks
diag_sf1_count:    dc.l 0               ; +280 total interpolated subframes rendered
diag_dma_slots:    dc.l 0               ; +284 total 25 kHz audio slots mixed
diag_lin_buf0:     dc.l 0               ; +288 (ST-RAM)
diag_lin_buf1:     dc.l 0               ; +292 (ST-RAM)
diag_bg_cache:     dc.l 0               ; +296 (ST-RAM on Blitter, TT-RAM preferred on TT)
diag_gfx_buf:      dc.l 0               ; +300 (AM_GFX.BIN, TT-RAM preferred)
diag_v256_buf0:    dc.l 0               ; +304 (8-plane ST-RAM 256B-aligned)
diag_intro_frames: dc.l 0               ; +308 (BIG_PIC. frames played)
diag_end_frames:   dc.l 0               ; +312 (END_SCRE frames played)
diag_end_trigger:  dc.l 0               ; +316 (write 1 to play END_SCRE ending)
        bra.w   patch_hss_hook          ; +320 (text+$06a2: show Amiga TEMPFILE HSS backdrop)
        bra.w   patch_hss_sync_hook     ; +324 (text+$06b0: draw native HSS text over TEMPFILE)
        bra.w   patch_ending_hook       ; +328 (text+$0642: Level 42 completion -> END_SCRE!)
ptr_orig_set_pal:  dc.l 0               ; +332 (FLO.FIC +$017e)
ptr_orig_victory:  dc.l 0               ; +336 (FLO.FIC +$2a5c)
ptr_orig_hss_draw: dc.l 0               ; +340 (FLO.FIC +$64e8)
        bra.w   patch_hss_vbl_sync      ; +344 (FLO.FIC +$6528: live HSS name-entry sync)
ptr_orig_wait_vbl: dc.l 0               ; +348 (FLO.FIC +$0166)
ptr_hss_names:     dc.l 0               ; +352 (FLO.FIC DATA +$c1a8, 60 B)
ptr_hss_scores:    dc.l 0               ; +356 (FLO.FIC DATA +$c1ee, 20 B)

; ============================================================================
; 1. Machine Init — _MCH cookie, ST-Low switch, Mxalloc, 25 kHz DMA, 50 Hz Lin
; ============================================================================
patch_init:
        ; Read _MCH cookie ($5a0.w) before orig_init touches system state
        movem.l d0-d2/a0-a2, -(a7)
        moveq   #0, d0
        move.l  $5a0.w, d1
        beq.s   .mch_done
        move.l  d1, a0
.mch_scan:
        move.l  (a0)+, d2
        beq.s   .mch_done
        move.l  (a0)+, d1
        cmp.l   #'_MCH', d2
        bne.s   .mch_scan
        move.l  d1, d0
.mch_done:
        move.l  d0, diag_mch
        clr.b   is_tt
        clr.b   is_falcon
        swap    d0
        cmp.w   #2, d0
        bne.s   .not_tt_mch
        st.b    is_tt
        bra.s   .mch_rez
.not_tt_mch:
        cmp.w   #3, d0
        bne.s   .mch_rez
        st.b    is_falcon

.mch_rez:
        ; Save current rez and switch to ST Low (0 = 320x200x16) if needed
        move.w  #4, -(a7)               ; XBIOS Getrez()
        trap    #14
        addq.l  #2, a7
        move.w  d0, orig_rez
        tst.w   d0
        beq.s   .already_low
        clr.w   -(a7)                   ; rez = 0 (ST Low)
        move.l  #-1, -(a7)
        move.l  #-1, -(a7)
        move.w  #5, -(a7)               ; XBIOS Setscreen
        trap    #14
        lea     12(a7), a7
.already_low:
        movem.l (a7)+, d0-d2/a0-a2

        move.l  ptr_orig_init(pc), a0
        jsr     (a0)

        movem.l d0-d7/a0-a6, -(a7)
        move.w  sr, -(a7)
        ori.w   #$0700, sr

        ; Zero all mutable patch state (never trust uninitialized/junk RAM)
        clr.b   has_blitter
        clr.b   has_dma
        clr.b   has_lin50
        clr.b   lin50_active
        clr.b   am_dma_ready
        clr.b   am_mode
        clr.b   loading_valid
        clr.b   seen_title
        clr.b   bg_valid
        clr.b   cam_valid
        clr.b   ikbd_state
        clr.b   ikbd_need_resync
        clr.b   lin_front_idx
        clr.b   lin_pending_swap
        clr.l   loading_screen
        clr.l   lin_buf0
        clr.l   lin_buf1
        clr.l   bg_cache_ptr
        clr.l   am_mus_buf
        clr.l   am_sfx_buf
        clr.l   vol_tbl_ptr
        clr.l   dma_ring_ptr
        clr.l   disp_palette
        clr.l   next_palette
        clr.l   disp_vbase
        clr.l   next_vbase
        clr.l   lin_logic_vbl
        clr.w   lin_25hz_hold
        clr.b   audio_50k
        clr.b   tog_v256_req
        clr.b   tog_50k_req
        clr.b   tog_scan_req
        clr.b   bg_cache_only
        move.w  #250, cur_slot_frames
        move.w  #500, cur_slot_bytes
        move.w  #4000, cur_ring_bytes
        move.l  #9285715, cur_step_num
        move.l  #25033, diag_audio_rate
        clr.w   spr_curr_cnt
        clr.w   spr_prev_cnt
        clr.l   diag_flags
        clr.l   diag_dma_ring
        clr.l   diag_am_mus
        clr.l   diag_am_sfx
        clr.l   diag_lin_flips
        clr.l   diag_logic_ticks
        clr.l   diag_sf1_count
        clr.l   diag_dma_slots
        clr.l   diag_lin_buf0
        clr.l   diag_lin_buf1
        clr.l   diag_bg_cache
        clr.l   diag_gfx_buf
        clr.l   diag_v256_buf0
        clr.l   diag_intro_frames
        clr.l   diag_end_frames
        clr.l   diag_end_trigger

        ; Probe Blitter ($ffff8a3c.w) — skip on TT030 (never has a Blitter; avoids bus error!)
        move.l  $8.w, a2
        move.l  a7, a1
        tst.b   is_tt
        bne.s   .no_blitter
        lea     .no_blitter(pc), a0
        move.l  a0, $8.w
        tst.b   $ffff8a3c.w
        st.b    has_blitter
.no_blitter:
        move.l  a1, a7
        move.l  a2, $8.w

        ; Probe DMA audio ($ffff8901.w)
        lea     .no_dma(pc), a0
        move.l  a0, $8.w
        tst.b   $ffff8901.w
        st.b    has_dma
.no_dma:
        move.l  a1, a7
        move.l  a2, $8.w

        ; Probe Falcon030 VIDEL ($ffff8282.w) & route crossbar DMAPLAY -> DAC
        ; Skip on TT030 (never has a Falcon VIDEL; avoids bus error!)
        tst.b   is_tt
        bne.s   .no_falcon_snd
        lea     .no_falcon_snd(pc), a0
        move.l  a0, $8.w
        tst.w   $ffff8282.w
        st.b    is_falcon
        move.w  #$0001, $ffff8930.w     ; DMAPLAY -> Matrix (no handshake)
        clr.w   $ffff8932.w             ; DAC <- DMAPLAY
        clr.w   $ffff8934.w             ; STE-compatible prescale (25,033 Hz @ mode $02)
        clr.b   $ffff8936.w             ; 1 playback track
        move.b  #$03, $ffff8937.w       ; CODEC input = Matrix + ADC
        clr.w   $ffff893a.w             ; 0 dB DAC attenuation
        clr.b   $ffff8920.w             ; 8-bit STE-compatible playback mode
.no_falcon_snd:
        move.l  a1, a7
        move.l  a2, $8.w

        ; Record hardware flags
        moveq   #0, d0
        tst.b   is_tt
        beq.s   .f0
        bset    #0, d0
.f0:    tst.b   is_falcon
        beq.s   .f1
        bset    #1, d0
.f1:    tst.b   has_blitter
        beq.s   .f2
        bset    #2, d0
.f2:    tst.b   has_dma
        beq.s   .f3
        bset    #3, d0
.f3:    move.l  d0, diag_flags

        ; Disable IKBD mouse reporting ($12)
.ikbd_wait_m:
        btst.b  #1, $fffffc00.w
        beq.s   .ikbd_wait_m
        move.b  #$12, $fffffc02.w

        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), last_frame_vbl
        st.b    ikbd_need_resync

        move.w  (a7)+, sr

        ; --- Allocate STRICT ST-RAM buffers (DMA / video / Blitter safe) ---
        ; 1. 25,033 / 50,066 Hz DMA ring buffer (8,192 B ST-RAM max for F9 50 kHz!)
        tst.b   has_dma
        beq.s   .skip_dma_alloc
        move.l  #8192, d0
        bsr.w   alloc_st_ram
        ble.s   .skip_dma_alloc
        move.l  d0, dma_ring_ptr
        move.l  d0, diag_dma_ring
.skip_dma_alloc:

        ; 2. Linear 50 Hz display buffers (2 x 38,400 B cleared, 256B-aligned in ST-RAM — covers Falcon VGA 320x240x4!)
        move.l  #38656, d0
        bsr.w   alloc_st_ram
        ble.w   .no_lin_alloc
        addi.l  #255, d0
        andi.l  #$ffffff00, d0
        move.l  d0, lin_buf0
        move.l  d0, diag_lin_buf0
        move.l  d0, a0
        move.w  #9599, d0
.clrb0: clr.l   (a0)+
        dbra    d0, .clrb0
        move.l  #38656, d0
        bsr.w   alloc_st_ram
        ble.w   .no_lin_alloc
        addi.l  #255, d0
        andi.l  #$ffffff00, d0
        move.l  d0, lin_buf1
        move.l  d0, diag_lin_buf1
        move.l  d0, a0
        move.w  #9599, d0
.clrb1: clr.l   (a0)+
        dbra    d0, .clrb1
        st.b    has_lin50
        bset.b  #5, diag_flags+3
.no_lin_alloc:
        move.l  #32000, d0
        bsr.w   alloc_st_ram
        ble.s   .no_snap_alloc
        move.l  d0, loading_screen
.no_snap_alloc:

        ; 3. 21-tile bg_cache (32,256 B): ST-RAM if Blitter present, FastRAM preferred on TT
        move.l  #32256, d0
        tst.b   has_blitter
        beq.s   .bg_fast
        bsr.w   alloc_st_ram
        bra.s   .bg_got
.bg_fast:
        bsr.w   alloc_fast_ram
.bg_got:
        ble.s   .no_bg_alloc
        move.l  d0, bg_cache_ptr
        move.l  d0, diag_bg_cache
.no_bg_alloc:

        ; --- Allocate TT-RAM / FastRAM preferred assets & tables ---
        tst.l   dma_ring_ptr
        beq.w   .init_cache_flush

        move.l  #130048, d0             ; AM_MUS.BIN (129,920 B)
        bsr.w   alloc_fast_ram
        ble.w   .init_cache_flush
        move.l  d0, am_mus_buf
        move.l  d0, diag_am_mus
        cmp.l   #$01000000, d0
        blo.s   .mus_stram
        bset.b  #4, diag_flags+3        ; bit 4 = TT-RAM/FastRAM in use
.mus_stram:

        move.l  #99584, d0              ; AM_SFX.BIN (99,460 B)
        bsr.w   alloc_fast_ram
        ble.w   .init_cache_flush
        move.l  d0, am_sfx_buf
        move.l  d0, diag_am_sfx

        move.l  #16640, d0              ; 65 x 256 B full Amiga volume LUT (0..64)
        bsr.w   alloc_fast_ram
        ble.w   .init_cache_flush
        move.l  d0, vol_tbl_ptr

        ; Load AM_MUS.BIN (129,920 B)
        lea     fn_am_mus(pc), a0
        move.l  am_mus_buf(pc), a1
        move.l  #129920, d0
        bsr.w   load_file
        tst.l   d0
        ble.w   .init_cache_flush

        ; Load AM_SFX.BIN (99,460 B)
        lea     fn_am_sfx(pc), a0
        move.l  am_sfx_buf(pc), a1
        move.l  #99460, d0
        bsr.w   load_file
        tst.l   d0
        ble.w   .init_cache_flush

        ; Build full 65-level x 256-byte signed volume LUT:
        ;   vol_tbl[v * 256 + (u8)s] = ((s8)s * v) >> 7   (range -64..+63; 2ch/ear safe!)
        move.l  vol_tbl_ptr(pc), a0
        moveq   #0, d1                  ; v = 0..64
.vt_lvl:
        moveq   #0, d2                  ; s = 0..255
.vt_samp:
        move.b  d2, d0
        ext.w   d0
        muls.w  d1, d0
        asr.w   #7, d0
        move.b  d0, (a0)+
        addq.w  #1, d2
        cmp.w   #256, d2
        blt.s   .vt_samp
        addq.w  #1, d1
        cmp.w   #64, d1
        ble.s   .vt_lvl

        ; Clear 4,000 B DMA ring buffer (1,000 longs) and virtual Paula channels
        move.l  dma_ring_ptr(pc), a0
        move.w  #999, d0
.clr_dma:
        clr.l   (a0)+
        dbra    d0, .clr_dma
        bsr.w   vpaula_stop_all

        ; Flush 68030 I+D caches before starting DMA playback
        bsr.w   cache_flush_030

        ; Start 25,033 Hz stereo 8-bit DMA continuous loop over 4,000-byte ST-RAM ring
        clr.b   DMA_CTRL.w
        move.b  #$02, DMA_MODE.w        ; $02 = 25,033 Hz, stereo signed 8-bit
        move.l  dma_ring_ptr(pc), d0
        bsr.w   set_dma_ring
        move.b  #$03, DMA_CTRL.w        ; play + loop continuously
        move.w  #4, dma_wr_slot         ; 4 slots (40 ms) lead ahead of DMA cursor
        clr.b   am_mode
        st.b    am_dma_ready
        bset.b  #6, diag_flags+3

.init_cache_flush:
        bsr.w   cache_flush_030
        bset.b  #7, diag_flags+3
        ; Load persistent High-Score table (FLOOD030.HIS) if present & valid
        bsr.w   hss_load_file
        ; Try Falcon 030 DSP 56001 49,170 Hz 16-bit stereo audio engine (falls back cleanly to DMA)
        tst.b   is_falcon
        beq.s   .init_no_dsp
        bsr.w   am_dsp_init
.init_no_dsp:
        ; Initialize Milestone 2/3 256-color engine (loads AM_GFX.BIN, switches TT Low / Falcon VIDEL 256c)
        bsr.w   gfx256_init
        movem.l (a7)+, d0-d7/a0-a6
        rts

; Cookie-free 68030 I+D cache flush (clears CACR bits 3 & 11 = CI | CD)
cache_flush_030:
        movem.l d0/a0-a2, -(a7)
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.l  $10.w, a1               ; save Illegal Instruction vector
        move.l  $2c.w, a2               ; save Line-F vector
        move.l  a7, d0
        move.l  d0, -(a7)               ; save SP on stack top? keep in a0 via wrapper
        lea     .cf_trap(pc), a0
        move.l  a0, $10.w
        move.l  a0, $2c.w
        move.l  a7, cf_saved_sp
        movec   cacr, d0
        ori.w   #$0808, d0              ; bit 11 = clear I-cache, bit 3 = clear D-cache
        movec   d0, cacr
.cf_trap:
        move.l  cf_saved_sp(pc), a7
        addq.l  #4, a7
        move.l  a1, $10.w
        move.l  a2, $2c.w
        move.w  (a7)+, sr
        movem.l (a7)+, d0/a0-a2
        rts

; Fast 68030 Data-Cache-only flush after Falcon Blitter writes ST-RAM (keeps I-cache hot!)
dcache_flush_030:
        move.l  d0, -(a7)
        movec   cacr, d0
        ori.w   #$0800, d0              ; bit 11 (CD) = clear 68030 Data Cache
        movec   d0, cacr
        move.l  (a7)+, d0
        rts

; alloc_st_ram(d0.l = size) -> d0.l = addr (ST-RAM only, <= $00ffffff) or <= 0
alloc_st_ram:
        movem.l d1-d2/a0-a2, -(a7)
        move.l  d0, d2
        clr.w   -(a7)                   ; mode 0 = ST-RAM only
        move.l  d2, -(a7)
        move.w  #$44, -(a7)             ; GEMDOS Mxalloc
        trap    #1
        addq.l  #8, a7
        cmp.l   #-32, d0                ; EINVFN on older TOS?
        bne.s   .as_done
        move.l  d2, -(a7)
        move.w  #$48, -(a7)             ; fallback Malloc
        trap    #1
        addq.l  #6, a7
.as_done:
        tst.l   d0
        movem.l (a7)+, d1-d2/a0-a2
        rts

; alloc_fast_ram(d0.l = size) -> d0.l = addr (TT-RAM preferred, falls back to ST-RAM) or <= 0
alloc_fast_ram:
        movem.l d1-d2/a0-a2, -(a7)
        move.l  d0, d2
        move.w  #1, -(a7)               ; mode 1 = Alt-RAM / TT-RAM only
        move.l  d2, -(a7)
        move.w  #$44, -(a7)             ; GEMDOS Mxalloc
        trap    #1
        addq.l  #8, a7
        tst.l   d0
        bgt.s   .af_done
        move.l  d2, d0
        bsr.s   alloc_st_ram
.af_done:
        tst.l   d0
        movem.l (a7)+, d1-d2/a0-a2
        rts

; Helper: load_file(a0=filename, a1=buf, d0=max_len) -> d0=bytes_read (or <=0)
load_file:
        movem.l d1-d2/a0-a2, -(a7)
        move.l  d0, d2
        move.l  a1, a2
        clr.w   -(a7)
        move.l  a0, -(a7)
        move.w  #$3d, -(a7)             ; Fopen
        trap    #1
        addq.l  #8, a7
        tst.l   d0
        bmi.s   .lf_err
        move.w  d0, d1
        move.l  a2, -(a7)
        move.l  d2, -(a7)
        move.w  d1, -(a7)
        move.w  #$3f, -(a7)             ; Fread
        trap    #1
        lea     12(a7), a7
        move.l  d0, d2
        move.w  d1, -(a7)
        move.w  #$3e, -(a7)             ; Fclose
        trap    #1
        addq.l  #4, a7
        move.l  d2, d0
.lf_err:
        movem.l (a7)+, d1-d2/a0-a2
        rts

; Helper: set_dma_ring(d0 = ring_start, length = cur_ring_bytes)
set_dma_ring:
        move.l  d0, d1
        moveq   #0, d2
        move.w  cur_ring_bytes(pc), d2
        add.l   d2, d1
        move.b  d0, DMA_START_LO.w
        lsr.l   #8, d0
        move.b  d0, DMA_START_MID.w
        lsr.l   #8, d0
        move.b  d0, DMA_START_HI.w
        move.b  d1, DMA_END_LO.w
        lsr.l   #8, d1
        move.b  d1, DMA_END_MID.w
        lsr.l   #8, d1
        move.b  d1, DMA_END_HI.w
        rts

; ============================================================================
; 2. patch_vbl_pace — fixed 25.0 Hz logic pacer (bypassed when lin50_active)
; ============================================================================
patch_vbl_pace:
        tst.b   lin50_active
        bne.s   .pace_ret
        movem.l d0-d1/a0-a1, -(a7)
        move.l  ptr_vbl_cnt(pc), a0
        move.l  ptr_vbl_flag(pc), a1
        move.l  last_frame_vbl(pc), d1
.wait_2vbl:
        move.l  (a0), d0
        sub.l   d1, d0
        cmp.l   #2, d0
        blt.s   .wait_2vbl
        tst.w   (a1)
        beq.s   .wait_2vbl
        cmp.l   #4, d0
        bgt.s   .snap
        addq.l  #2, d1
        move.l  d1, last_frame_vbl
        bra.s   .done
.snap:
        move.l  (a0), last_frame_vbl
.done:
        movem.l (a7)+, d0-d1/a0-a1
.pace_ret:
        rts

; ============================================================================
; 3. patch_draw_tiles — bypassed when lin50_active; otherwise falls back clean
; ============================================================================
patch_draw_tiles:
        tst.b   lin50_active
        beq.s   .not_l50_tiles
        clr.w   spr_curr_cnt
        movem.l (a7)+, d1-d7/a0-a6
        rts
.not_l50_tiles:
        andi.w  #$f, d6
        beq.s   .cpu_eq
        move.l  ptr_tiles_cpu_ne(pc), a0
        jmp     (a0)
.cpu_eq:
        move.l  ptr_tiles_cpu_eq(pc), a0
        jmp     (a0)

; ============================================================================
; 4. patch_spr32 — fallback for non-lin50 screens (uses original CPU renderer)
; ============================================================================
patch_spr32:
        moveq   #$78, d1
        neg.b   d1
        subq.w  #1, d2
        move.l  ptr_spr32_cpu(pc), a0
        jmp     (a0)

; ============================================================================
; 5. patch_ym_safe — Falcon-safe YM digi-SFX write (never touches drive bits)
; ============================================================================
patch_ym_safe:
        movem.l d0-d1, -(a7)
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.l  a0, -(a7)
        lea     $ffff8800.w, a0
        move.b  #8, (a0)
        move.b  d1, 2(a0)
        move.b  #9, (a0)
        move.b  d2, 2(a0)
        move.b  #10, (a0)
        move.b  d3, 2(a0)
        move.l  (a7)+, a0
        move.w  (a7)+, sr
        movem.l (a7)+, d0-d1
        rts

; ============================================================================
; 6. patch_cam_x — Records player world coords & activates 50 Hz linear engine
;    Replaces jerky chunk scroll at text+$1090 (RAM $13606)
; ============================================================================
patch_cam_x:
        tst.b   has_lin50
        beq.w   .cam_x_cpu
        tst.l   bg_cache_ptr
        beq.w   .cam_x_cpu

        ; Record exact player position for 50 Hz camera + sprite interpolation
        move.l  ptr_player_x(pc), a0
        move.w  (a0), curr_px
        move.l  ptr_player_y(pc), a0
        move.w  (a0), curr_py

        tst.b   lin50_active
        bne.s   .cx_armed
        ; Arm 50 Hz linear engine on Level start / restart!
        st.b    lin50_active
        clr.b   bg_valid
        clr.b   cam_valid
        clr.b   lin_pending_swap
        clr.w   spr_curr_cnt
        clr.w   spr_prev_cnt
        clr.w   lin_25hz_hold
        clr.l   lin_logic_vbl
        move.w  curr_px(pc), prev_px
        move.w  curr_py(pc), prev_py
        move.w  curr_px(pc), d0
        subi.w  #152, d0
        move.w  curr_py(pc), d1
        subi.w  #80, d1
        bsr.w   step_smooth_camera

.cx_armed:
        ; Keep Flood's internal scroll_x/scroll_y synced with our damped camera
.cx_keep_in_bounds:
        move.w  cam_x(pc), d0
        bpl.s   .cx_lo_ok
        moveq   #0, d0
.cx_lo_ok:
        move.l  ptr_max_scroll_x(pc), a0
        cmp.w   (a0), d0
        ble.s   .cx_hi_ok
        move.w  (a0), d0
.cx_hi_ok:
        move.l  ptr_scroll_x(pc), a0
        move.w  d0, (a0)
        lsr.w   #4, d0
        adda.w  d0, a6
        move.l  ptr_cam_y_cont(pc), a0
        jmp     (a0)

.cam_x_cpu:
        move.l  ptr_cam_x_cpu(pc), a0
        move.w  -18(a0), d0
        beq.s   .cam_x_zero
        jmp     (a0)
.cam_x_zero:
        jmp     $1e(a0)

; ============================================================================
; 6b. patch_water_scroll — bypassed when lin50_active (drawn in render_lin50)
; ============================================================================
patch_water_scroll:
        tst.b   lin50_active
        beq.s   .ws_cpu
        rts
.ws_cpu:
        movem.l d1-d7/a0-a6, -(a7)
        move.l  ptr_water_cpu(pc), a0
        jmp     (a0)

; ============================================================================
; 7. Amiga Sequencer & 25,033 Hz Linearly Interpolated Virtual Paula Mixer
; ============================================================================
start_amiga_music:
        tst.b   am_dma_ready
        beq.s   .sam_ret
        movem.l d0-d2/a0-a2, -(a7)
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        clr.b   am_mode
        bsr.w   vpaula_stop_all
        move.l  ptr_am_blob(pc), a2
        move.l  am_mus_buf(pc), d0
        addi.l  #9348, d0
        move.l  d0, $04f8(a2)
        move.l  am_mus_buf(pc), -(a7)
        clr.w   -(a7)
        jsr     $087e(a2)
        addq.l  #6, a7
        move.w  #$00a0, -(a7)
        clr.w   -(a7)
        jsr     $093e(a2)
        addq.l  #4, a7
        move.b  #1, am_mode
        move.w  (a7)+, sr
        movem.l (a7)+, d0-d2/a0-a2
.sam_ret:
        rts

start_amiga_sfx:
        tst.b   am_dma_ready
        beq.s   .sas_ret
        movem.l d0-d2/a0-a2, -(a7)
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        clr.b   am_mode
        bsr.w   vpaula_stop_all
        move.l  ptr_am_blob(pc), a2
        move.l  am_sfx_buf(pc), d0
        addi.l  #2116, d0
        move.l  d0, $04f8(a2)
        move.l  am_sfx_buf(pc), -(a7)
        clr.w   -(a7)
        jsr     $087e(a2)
        addq.l  #6, a7
        st.b    $0148+$1a(a2)
        move.b  #2, am_mode
        move.w  (a7)+, sr
        movem.l (a7)+, d0-d2/a0-a2
.sas_ret:
        rts

; --- Hook: Title Screen ---
patch_title_hook:
        bsr.w   lin50_disable
        st.b    ikbd_need_resync
        bsr.w   start_amiga_music
        tst.b   has_256
        beq.s   .st_title_path
        bsr.w   gfx256_protect_st_bufs
        ; Play Amiga BIG_PIC. animated intro once at startup (skippable!)
        bsr.w   gfx256_play_intro
        ; Display true 32-color Amiga TITLE.SC + discreet v0.2 credit
        bsr.w   gfx256_show_title
        move.l  ptr_orig_title(pc), a0
        jsr     (a0)
        ; Keep loading box mirrored cleanly over 32-color TITLE.SC during level load
        movem.l d0-d4/a0-a2, -(a7)
        lea     loading_box_str(pc), a0
        move.l  ptr_frontbuf(pc), a1
        move.l  (a1), a1
        moveq   #$50, d2
        moveq   #$12, d3
        moveq   #$0a, d4
        moveq   #$03, d1
        move.l  ptr_orig_title(pc), a2
        jsr     $130(a2)
        bsr.w   gfx256_sync_title_menu
        clr.b   v256_title_mode
        movem.l (a7)+, d0-d4/a0-a2
        rts
.st_title_path:
        tst.b   loading_valid
        beq.s   .first_title
        move.l  loading_screen(pc), a0
        move.l  ptr_backbuf(pc), a1
        move.l  (a1), a1
        bsr.w   copy_loading_screen
        move.l  ptr_orig_flip(pc), a0
        move.w  #3*32, $4c(a0)          ; restore title palette 3
        jsr     (a0)                    ; flip frontbuf <-> backbuf
        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), d0
.wait_title_lin:
        cmp.l   (a0), d0
        beq.s   .wait_title_lin
        bra.s   .menu
.first_title:
        tst.b   seen_title
        beq.s   .draw_first_credit
        move.l  ptr_orig_flip(pc), a0
        lea     $4e+3*32(a0), a0
        movem.l (a0), d0-d7
        movem.l d0-d7, $ffff8240.w
        bra.s   .menu
.draw_first_credit:
        st.b    seen_title
        bsr.w   draw_credit_banner
.menu:
        move.l  ptr_orig_title(pc), a0
        jsr     (a0)
        ; Pop up native-font "LOADING LEVEL / PLEASE WAIT" box
        movem.l d0-d4/a0-a2, -(a7)
        lea     loading_box_str(pc), a0
        move.l  ptr_frontbuf(pc), a1
        move.l  (a1), a1
        moveq   #$50, d2
        moveq   #$12, d3
        moveq   #$0a, d4
        moveq   #$03, d1
        move.l  ptr_orig_title(pc), a2
        jsr     $130(a2)
        tst.b   loading_valid
        bne.s   .no_snapshot
        tst.l   loading_screen
        beq.s   .no_snapshot
        move.l  ptr_frontbuf(pc), a0
        move.l  (a0), a0
        move.l  loading_screen(pc), a1
        bsr.w   copy_loading_screen
        move.l  ptr_orig_flip(pc), a0
        lea     $4e+3*32(a0), a0
        lea     loading_palette(pc), a1
        rept    8
        move.l  (a0)+, (a1)+
        endr
        st.b    loading_valid
.no_snapshot:
        movem.l (a7)+, d0-d4/a0-a2
        rts

copy_loading_screen:
        move.w  #999, d0
.copy:
        rept    8
        move.l  (a0)+, (a1)+
        endr
        dbra    d0, .copy
        rts

loading_box_str:
        dc.b    '!"""""""""""""""#',0
        dc.b    '$ LOADING LEVEL %',0
        dc.b    '$  PLEASE WAIT  %',0
        dc.b    '&)))))))))))))))(',0
        even

; --- Discreet top-left credit banner: "enhanced by dad_prg 030 v0.1" ---
draw_credit_banner:
        movem.l d0-d7/a0-a4, -(a7)
        move.l  ptr_frontbuf(pc), a0
        move.l  (a0), a3
        lea     credit_str(pc), a2
        moveq   #4, d4
.cb_char:
        moveq   #0, d0
        move.b  (a2)+, d0
        beq.s   .cb_done
        lea     credit_chars(pc), a0
        moveq   #0, d1
.cb_find:
        move.b  (a0)+, d2
        beq.s   .cb_space
        cmp.b   d2, d0
        beq.s   .cb_found
        addq.w  #1, d1
        bra.s   .cb_find
.cb_found:
        move.w  d1, d2
        add.w   d1, d1
        add.w   d1, d1
        add.w   d2, d1
        lea     credit_glyphs(pc), a1
        adda.w  d1, a1
        moveq   #0, d5
.cb_row:
        move.b  (a1)+, d6
        moveq   #0, d7
.cb_col:
        btst    #7, d6
        beq.s   .cb_next_px
        move.w  d4, d0
        add.w   d7, d0
        addq.w  #1, d0
        move.w  d5, d1
        addq.w  #5, d1
        bsr.w   st_plot_black
        move.w  d4, d0
        add.w   d7, d0
        move.w  d5, d1
        addq.w  #4, d1
        bsr.w   st_plot_white
.cb_next_px:
        add.b   d6, d6
        addq.w  #1, d7
        cmp.w   #5, d7
        blt.s   .cb_col
        addq.w  #1, d5
        cmp.w   #5, d5
        blt.s   .cb_row
.cb_space:
        addq.w  #6, d4
        bra.s   .cb_char
.cb_done:
        movem.l (a7)+, d0-d7/a0-a4
        rts

st_plot_black:
        mulu.w  #160, d1
        move.w  d0, d2
        lsr.w   #4, d2
        lsl.w   #3, d2
        add.w   d2, d1
        lea     (a3, d1.w), a4
        andi.w  #15, d0
        moveq   #15, d2
        sub.w   d0, d2
        moveq   #0, d3
        bset    d2, d3
        not.w   d3
        and.w   d3, (a4)+
        and.w   d3, (a4)+
        and.w   d3, (a4)+
        and.w   d3, (a4)
        rts

st_plot_white:
        mulu.w  #160, d1
        move.w  d0, d2
        lsr.w   #4, d2
        lsl.w   #3, d2
        add.w   d2, d1
        lea     (a3, d1.w), a4
        andi.w  #15, d0
        moveq   #15, d2
        sub.w   d0, d2
        moveq   #0, d3
        bset    d2, d3
        or.w    d3, (a4)+
        or.w    d3, (a4)+
        or.w    d3, (a4)+
        or.w    d3, (a4)
        rts

credit_str:     dc.b    "enhanced by dad_prg 030 v0.7",0
credit_chars:   dc.b    "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._",0
        even
credit_glyphs:
        dc.b    $70,$88,$f8,$88,$88     ; A
        dc.b    $f0,$88,$f0,$88,$f0     ; B
        dc.b    $78,$80,$80,$80,$78     ; C
        dc.b    $f0,$88,$88,$88,$f0     ; D
        dc.b    $f8,$80,$f0,$80,$f8     ; E
        dc.b    $f8,$80,$f0,$80,$80     ; F
        dc.b    $78,$80,$98,$88,$78     ; G
        dc.b    $88,$88,$f8,$88,$88     ; H
        dc.b    $70,$20,$20,$20,$70     ; I
        dc.b    $38,$10,$10,$90,$60     ; J
        dc.b    $88,$90,$e0,$90,$88     ; K
        dc.b    $80,$80,$80,$80,$f8     ; L
        dc.b    $88,$d8,$a8,$88,$88     ; M
        dc.b    $88,$c8,$a8,$98,$88     ; N
        dc.b    $70,$88,$88,$88,$70     ; O
        dc.b    $f0,$88,$f0,$80,$80     ; P
        dc.b    $70,$88,$a8,$90,$68     ; Q
        dc.b    $f0,$88,$f0,$90,$88     ; R
        dc.b    $78,$80,$70,$08,$f0     ; S
        dc.b    $f8,$20,$20,$20,$20     ; T
        dc.b    $88,$88,$88,$88,$70     ; U
        dc.b    $88,$88,$88,$50,$20     ; V
        dc.b    $88,$88,$a8,$d8,$88     ; W
        dc.b    $88,$50,$20,$50,$88     ; X
        dc.b    $88,$50,$20,$20,$20     ; Y
        dc.b    $f8,$10,$20,$40,$f8     ; Z
        dc.b    $70,$88,$88,$88,$70     ; 0
        dc.b    $20,$60,$20,$20,$70     ; 1
        dc.b    $f0,$08,$70,$80,$f8     ; 2
        dc.b    $f0,$08,$70,$08,$f0     ; 3
        dc.b    $90,$90,$f8,$10,$10     ; 4
        dc.b    $f8,$80,$f0,$08,$f0     ; 5
        dc.b    $78,$80,$f0,$88,$70     ; 6
        dc.b    $f8,$08,$10,$20,$20     ; 7
        dc.b    $70,$88,$70,$88,$70     ; 8
        dc.b    $70,$88,$78,$08,$70     ; 9
        dc.b    $00,$00,$00,$00,$20     ; .
        dc.b    $00,$00,$00,$00,$f8     ; _
        even

toast_str_scan_on:  dc.b "SCANLINES ON",0
toast_str_scan_off: dc.b "SCANLINES OFF",0
toast_str_256_on:   dc.b "256 COLOR MODE",0
toast_str_stlow:    dc.b "ST LOW FAST",0
toast_str_aud_50k:  dc.b "AUDIO 50 KHZ",0
toast_str_aud_25k:  dc.b "AUDIO 25 KHZ",0
toast_str_dsp_49k:  dc.b "DSP 49 KHZ 16B",0
toast_str_his_save: dc.b "SAVED SCORES",0
fn_his_file:        dc.b "FLOOD030.HIS",0
        even
toast_timer:    dc.w    0
toast_ptr:      dc.l    0

; set_toast(a0 = string ptr) — show toast for ~1.5s (75 frames)
set_toast:
        move.l  a0, toast_ptr
        move.w  #75, toast_timer
        rts

; draw_toast_stlow — draw active toast onto ST-Low cur_lin_back (160 B/line)
draw_toast_stlow:
        tst.w   toast_timer
        beq.w   .dts_ret
        subq.w  #1, toast_timer
        movem.l d0-d7/a0-a4, -(a7)
        move.l  cur_lin_back(pc), a3
        move.l  toast_ptr(pc), a2
        move.l  a2, d0
        beq.s   .dts_done
        moveq   #4, d4
.dts_ch:
        moveq   #0, d0
        move.b  (a2)+, d0
        beq.s   .dts_done
        cmp.b   #'a', d0
        blo.s   .dts_up
        cmp.b   #'z', d0
        bhi.s   .dts_up
        subi.b  #32, d0
.dts_up:
        lea     credit_chars(pc), a0
        moveq   #0, d1
.dts_fd:
        move.b  (a0)+, d2
        beq.s   .dts_sp
        cmp.b   d2, d0
        beq.s   .dts_hit
        addq.w  #1, d1
        bra.s   .dts_fd
.dts_hit:
        move.w  d1, d2
        add.w   d1, d1
        add.w   d1, d1
        add.w   d2, d1
        lea     credit_glyphs(pc), a1
        adda.w  d1, a1
        moveq   #0, d5
.dts_row:
        move.b  (a1)+, d6
        moveq   #0, d7
.dts_col:
        btst    #7, d6
        beq.s   .dts_npx
        move.w  d4, d0
        add.w   d7, d0
        addq.w  #1, d0
        move.w  d5, d1
        addq.w  #5, d1
        bsr.w   st_plot_black
        move.w  d4, d0
        add.w   d7, d0
        move.w  d5, d1
        addq.w  #4, d1
        bsr.w   st_plot_white
.dts_npx:
        add.b   d6, d6
        addq.w  #1, d7
        cmp.w   #5, d7
        blt.s   .dts_col
        addq.w  #1, d5
        cmp.w   #5, d5
        blt.s   .dts_row
.dts_sp:
        addq.w  #6, d4
        bra.s   .dts_ch
.dts_done:
        movem.l (a7)+, d0-d7/a0-a4
.dts_ret:
        rts

; ----------------------------------------------------------------------------
; Persistent High-Score Table: FLOOD030.HIS (88 B = "FLHS" + 60B names + 20B scores + 4B sum)
; ----------------------------------------------------------------------------
hss_load_file:
        movem.l d0-d3/a0-a3, -(a7)
        move.l  ptr_hss_names(pc), d0
        beq.w   .hlf_ret
        move.l  ptr_hss_scores(pc), d0
        beq.w   .hlf_ret
        clr.w   -(a7)                   ; Fopen read-only
        pea     fn_his_file(pc)
        move.w  #$3d, -(a7)
        trap    #1
        addq.l  #8, a7
        tst.l   d0
        bmi.w   .hlf_ret
        move.w  d0, d3
        pea     his_buf(pc)
        move.l  #88, -(a7)
        move.w  d3, -(a7)
        move.w  #$3f, -(a7)             ; Fread
        trap    #1
        lea     12(a7), a7
        move.l  d0, d2
        move.w  d3, -(a7)
        move.w  #$3e, -(a7)             ; Fclose
        trap    #1
        addq.l  #4, a7
        cmp.l   #88, d2
        bne.s   .hlf_ret
        lea     his_buf(pc), a0
        cmp.l   #'FLHS', (a0)
        bne.s   .hlf_ret
        ; Verify 32-bit additive checksum of bytes 0..83
        moveq   #0, d0
        moveq   #20, d1
        move.l  a0, a1
.hlf_sum:
        add.l   (a1)+, d0
        dbra    d1, .hlf_sum
        cmp.l   84(a0), d0
        bne.s   .hlf_ret
        ; Valid! Copy 60 B names + 20 B scores into live game tables
        addq.l  #4, a0
        move.l  ptr_hss_names(pc), a1
        moveq   #14, d1
.hlf_cn:
        move.l  (a0)+, (a1)+
        dbra    d1, .hlf_cn
        move.l  ptr_hss_scores(pc), a1
        moveq   #4, d1
.hlf_cs:
        move.l  (a0)+, (a1)+
        dbra    d1, .hlf_cs
.hlf_ret:
        movem.l (a7)+, d0-d3/a0-a3
        rts

hss_save_file:
        movem.l d0-d3/a0-a3, -(a7)
        move.l  ptr_hss_names(pc), d0
        beq.w   .hsf_ret
        move.l  ptr_hss_scores(pc), d0
        beq.w   .hsf_ret
        lea     his_buf(pc), a0
        move.l  #'FLHS', (a0)+
        move.l  ptr_hss_names(pc), a1
        moveq   #14, d1
.hsf_cn:
        move.l  (a1)+, (a0)+
        dbra    d1, .hsf_cn
        move.l  ptr_hss_scores(pc), a1
        moveq   #4, d1
.hsf_cs:
        move.l  (a1)+, (a0)+
        dbra    d1, .hsf_cs
        lea     his_buf(pc), a1
        moveq   #0, d0
        moveq   #20, d1
.hsf_sum:
        add.l   (a1)+, d0
        dbra    d1, .hsf_sum
        move.l  d0, (a0)
        clr.w   -(a7)                   ; normal file
        pea     fn_his_file(pc)
        move.w  #$3c, -(a7)             ; Fcreate
        trap    #1
        addq.l  #8, a7
        tst.l   d0
        bmi.s   .hsf_ret
        move.w  d0, d3
        pea     his_buf(pc)
        move.l  #88, -(a7)
        move.w  d3, -(a7)
        move.w  #$40, -(a7)             ; Fwrite
        trap    #1
        lea     12(a7), a7
        move.w  d3, -(a7)
        move.w  #$3e, -(a7)             ; Fclose
        trap    #1
        addq.l  #4, a7
.hsf_ret:
        movem.l (a7)+, d0-d3/a0-a3
        rts

his_buf:        ds.b    88

; --- Hook: High-Score screen (FLO.FIC +$06a2: replaces jsr set_pal(4)) ---
; Note: Skip ST set_pal(4) in 256-color mode so ST $ff8240 -> TT $ff8400
; aliasing can never race TEMPFILE's palette! Activate TEMPFILE at +$06b0.
patch_hss_hook:
        bsr.w   lin50_disable
        tst.b   has_256
        bne.s   .phh_done
        move.l  ptr_orig_set_pal(pc), a0
        move.w  4(a7), -(a7)
        jsr     (a0)
        addq.l  #2, a7
.phh_done:
        rts

; --- Hook: High-Score text/name-entry (FLO.FIC +$06b0: after $06aa swap!) ---
patch_hss_sync_hook:
        tst.b   has_256
        beq.s   .phs_st
        bsr.w   gfx256_show_hss
        bsr.w   gfx256_sync_hss_text
        move.l  ptr_orig_hss_draw(pc), a0
        jsr     (a0)
        bsr.w   gfx256_sync_hss_text
        bsr.w   hss_save_file
        rts
.phs_st:
        move.l  ptr_orig_hss_draw(pc), a0
        jsr     (a0)
        bsr.w   hss_save_file
        rts

; --- Hook: Live HSS name-entry VBL wait (FLO.FIC +$6528: jsr $0166) ---
; Original wait_vbl preserves ALL registers ($64e8 holds screen ptr in a0!).
patch_hss_vbl_sync:
        movem.l d0-d7/a0-a6, -(a7)
        move.l  ptr_orig_wait_vbl(pc), a0
        jsr     (a0)
        tst.b   has_256
        beq.s   .phv_ret
        bsr.w   gfx256_sync_hss_text
.phv_ret:
        movem.l (a7)+, d0-d7/a0-a6
        rts

; --- Hook: Level 42 completion / victory (FLO.FIC +$0642: replaces jsr $2a5c) ---
patch_ending_hook:
        bsr.w   lin50_disable
        tst.b   has_256
        beq.s   .peh_st
        bsr.w   gfx256_show_ending
        rts
.peh_st:
        move.l  ptr_orig_victory(pc), a0
        jmp     (a0)

; --- Hook: Gameplay Loop ---
patch_game_hook:
        bsr.w   lin50_disable
        tst.b   has_256
        beq.s   .pgh_go
        bsr.w   gfx256_protect_st_bufs
.pgh_go:
        bsr.w   start_amiga_sfx
        move.l  ptr_orig_game(pc), a0
        jsr     (a0)
        bsr.w   lin50_disable
        st.b    ikbd_need_resync
        bsr.w   start_amiga_music
        rts

; --- Hook: In-Game SFX trigger ---
patch_sfx_hook:
        tst.b   am_dma_ready
        bne.s   .do_am_sfx
        movem.l d0-d7/a0-a6, -(a7)
        move.w  #$80, -(a7)
        move.l  ptr_orig_sfx_cont(pc), a0
        jmp     (a0)
.do_am_sfx:
        cmp.b   #2, am_mode
        bne.s   .sfx_ret
        tst.w   d0
        ble.s   .sfx_ret
        cmp.w   #64, d0
        bge.s   .sfx_ret
        movem.l d0-d2/a0-a2, -(a7)
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.w  d0, -(a7)
        move.l  ptr_am_blob(pc), a2
        jsr     (a2)
        addq.l  #2, a7
        move.w  (a7)+, sr
        movem.l (a7)+, d0-d2/a0-a2
.sfx_ret:
        rts

; --- Hook: Clean exit ---
patch_exit_hook:
        bsr.w   lin50_disable
.ikbd_wait_j:
        btst.b  #1, $fffffc00.w
        beq.s   .ikbd_wait_j
        move.b  #$1a, $fffffc02.w
.ikbd_wait_e:
        btst.b  #1, $fffffc00.w
        beq.s   .ikbd_wait_e
        move.b  #$08, $fffffc02.w
        tst.b   am_dma_ready
        beq.s   .no_dma_stop
        clr.b   DMA_CTRL.w
        clr.b   am_dma_ready
.no_dma_stop:
        tst.b   is_falcon
        beq.s   .no_xbar_rst
        clr.b   dsp_audio_active
        move.w  #$0001, $ffff8930.w
        clr.w   $ffff8932.w
        clr.b   $ffff8935.w
        clr.b   $ffff8921.w
.no_xbar_rst:
        tst.b   has_256
        beq.s   .exit_st_rez
        bsr.w   gfx256_exit
        bra.s   .no_rez_restore
.exit_st_rez:
        move.w  orig_rez(pc), d0
        beq.s   .no_rez_restore
        move.w  d0, -(a7)
        move.l  #-1, -(a7)
        move.l  #-1, -(a7)
        move.w  #5, -(a7)
        trap    #14
        lea     12(a7), a7
.no_rez_restore:
        move.l  ptr_orig_exit(pc), a0
        jmp     (a0)

; --- Virtual Paula: update channel d7 (exact 68030 divu.l for 25,033 Hz!) ---
vpaula_update:
        movem.l d0-d3/a0-a2, -(a7)
        move.w  d7, d0
        lsl.w   #5, d0
        lea     vch_table(pc), a1
        adda.w  d0, a1

        move.w  $0(a6), d0
        cmp.w   #64, d0
        ble.s   .vol_ok
        moveq   #64, d0
.vol_ok:
        tst.w   d0
        bpl.s   .vol_pos
        moveq   #0, d0
.vol_pos:
        move.w  d0, VCH_VOL(a1)

        ; Period -> 16.16 step @ cur_audio_rate (single 68030 divu.l!)
        moveq   #0, d1
        move.w  $2(a6), d1
        cmp.w   #71, d1
        blt.s   .no_per
        move.l  cur_step_num(pc), d0
        divu.l  d1, d0
        swap    d0
        move.w  d0, VCH_STEP_INT(a1)
        swap    d0
        move.w  d0, VCH_STEP_FRAC(a1)
.no_per:
        moveq   #0, d0
        move.b  $18(a6), d0
        cmp.b   #$ff, d0
        beq.s   .vp_done
        move.b  #$ff, $18(a6)

        lsl.w   #4, d0
        move.l  ptr_am_blob(pc), a2
        move.l  $04f8(a2), a0
        move.l  (a0, d0.w), d1
        add.l   a0, d1
        move.l  d1, VCH_SAMP_PTR(a1)
        moveq   #0, d2
        move.w  $c(a0, d0.w), d2
        add.l   d2, d2
        move.l  d2, VCH_SAMP_LEN(a1)

        move.l  $4(a0, d0.w), d1
        add.l   a0, d1
        move.l  d1, VCH_LOOP_PTR(a1)
        moveq   #0, d3
        move.w  $e(a0, d0.w), d3
        add.l   d3, d3
        move.l  d3, VCH_LOOP_LEN(a1)

        clr.l   VCH_POS_INT(a1)
        clr.w   VCH_POS_FRAC(a1)
        cmp.l   #4, d2
        sle.b   d0
        not.b   d0
        move.b  d0, VCH_ACTIVE(a1)
.vp_done:
        movem.l (a7)+, d0-d3/a0-a2
        rts

vpaula_stop_ch:
        movem.l d0/a1, -(a7)
        move.w  d7, d0
        lsl.w   #5, d0
        lea     vch_table(pc), a1
        adda.w  d0, a1
        clr.w   VCH_VOL(a1)
        clr.b   VCH_ACTIVE(a1)
        movem.l (a7)+, d0/a1
        rts

vpaula_stop_all:
        movem.l d0/a1, -(a7)
        lea     vch_table(pc), a1
        moveq   #3, d0
.vsa_lp:
        clr.w   VCH_VOL(a1)
        clr.b   VCH_ACTIVE(a1)
        lea     VCH_SIZE(a1), a1
        dbra    d0, .vsa_lp
        movem.l (a7)+, d0/a1
        rts

; ============================================================================
; VBL ISR Hook — Linear 50 Hz VBASE latch, IKBD resync, TOS-safe floppy off,
;                and 25,033 Hz linearly interpolated stereo DMA mixer!
; ============================================================================
patch_vbl_audio:
        ; Poll Falcon 030 Jaguar Joypad Port A ($ffff9200/$ffff9202) — never touches TT030!
        tst.b   is_falcon
        beq.s   .vbl_no_jag
        bsr.w   poll_jagpad_falcon
.vbl_no_jag:
        tst.b   v256_title_mode
        beq.s   .vbl_no_t256
        bsr.w   gfx256_sync_title_menu
        ; Keep TT030 ($ff8400) & Falcon ($ff9800) TITLE.SC entries 0..15 safe from ST $ff8240 writes
        move.l  gfx_buf_ptr(pc), a0
        move.l  FGX_OFF_TITLE_PAL(a0), d0
        lea     (a0, d0.l), a0
        moveq   #0, d0
        moveq   #16, d1
        bsr.w   gfx256_set_pal
.vbl_no_t256:
        tst.b   lin50_active
        beq.s   .vbl_no_lin
        tst.l   disp_vbase
        beq.s   .vbl_no_lin
        ; Latch linear VBASE (ST-Low or 256-color TT Low / Falcon VIDEL)
        move.l  disp_vbase(pc), d0
        move.b  d0, d2
        lsr.l   #8, d0
        move.b  d0, d1
        lsr.w   #8, d0
        move.b  d0, $ffff8201.w         ; VBASE HI
        move.b  d1, $ffff8203.w         ; VBASE MID (clears LO!)
        move.b  d2, $ffff820d.w         ; VBASE LO (after MID!)
        tst.l   disp_palette
        beq.s   .vbl_no_lin
        move.l  disp_palette(pc), a0
        tst.b   has_256
        beq.s   .vbl_pal_st
        movem.l (a0), d0-d7
        movem.l d0-d7, $ffff8240.w
        clr.l   disp_palette
        clr.b   v256_game_mode          ; force 128-color bank refresh on palette change!
        bra.s   .vbl_no_lin
.vbl_pal_st:
        movem.l (a0), d0-d7
        movem.l d0-d7, $ffff8240.w
        clr.l   disp_palette
.vbl_no_lin:
        ; One-shot IKBD joystick resync ($16) after overrun/load/transition
        tst.b   ikbd_need_resync
        beq.s   .no_ikbd_resync
        btst.b  #1, $fffffc00.w
        beq.s   .no_ikbd_resync
        clr.b   ikbd_need_resync
        move.b  #$16, $fffffc02.w
.no_ikbd_resync:
        ; TOS-safe floppy drive deselect (reads $8800, respects _flock & disk_busy)
        tst.w   $43e.w
        bne.s   .flop_done
        move.l  ptr_disk_busy(pc), a0
        tst.w   (a0)
        bne.s   .flop_done
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.b  #$0e, $ffff8800.w
        move.b  $ffff8800.w, d0
        move.b  d0, d1
        andi.b  #$06, d1
        cmp.b   #$06, d1
        beq.s   .flop_sr
        move.w  #$80, $ffff8606.w
        move.w  $ffff8604.w, d1
        btst    #7, d1
        bne.s   .flop_sr
        ori.b   #$06, d0
        move.b  #$0e, $ffff8800.w
        move.b  d0, $ffff8802.w
.flop_sr:
        move.w  (a7)+, sr
.flop_done:
        tst.b   am_dma_ready
        bne.s   .run_dma_vbl
        move.l  ptr_orig_vbl_mus(pc), a0
        jmp     (a0)

.run_dma_vbl:
        tst.b   dsp_audio_active
        bne.w   vbl_dsp_audio
        ; Atomically read 24-bit live DMA playback cursor
.rd_cnt:
        moveq   #0, d0
        move.b  DMA_CNT_HI.w, d0
        move.b  DMA_CNT_MID.w, d1
        move.b  DMA_CNT_LO.w, d2
        cmp.b   DMA_CNT_MID.w, d1
        bne.s   .rd_cnt
        cmp.b   DMA_CNT_HI.w, d0
        bne.s   .rd_cnt
        lsl.l   #8, d0
        move.b  d1, d0
        lsl.l   #8, d0
        move.b  d2, d0

        move.l  dma_ring_ptr(pc), a5
        sub.l   a5, d0
        bmi.s   .rd_clamp0
        moveq   #0, d2
        move.w  cur_ring_bytes(pc), d2
        cmp.l   d2, d0
        blt.s   .rd_ok
.rd_clamp0:
        moveq   #0, d0
.rd_ok:
        move.w  dma_wr_slot(pc), d1
        move.w  cur_slot_bytes(pc), d2
        mulu.w  d2, d1
        sub.w   d1, d0
        bpl.s   .diff_pos
        add.w   cur_ring_bytes(pc), d0
.diff_pos:
        ; Fill up to 4 slots (40 ms) per VBL while d0 >= cur_slot_bytes
        moveq   #3, d6
.slot_lp:
        cmp.w   cur_slot_bytes(pc), d0
        blt.s   .vbl_done
        sub.w   cur_slot_bytes(pc), d0
        move.w  d0, -(a7)
        move.w  d6, -(a7)

        move.w  dma_wr_slot(pc), d1
        mulu.w  cur_slot_bytes(pc), d1
        lea     (a5, d1.w), a4

        tst.b   am_mode
        bne.s   .mix_slot
        move.l  a4, a0
        move.w  cur_slot_bytes(pc), d2
        lsr.w   #2, d2
        subq.w  #1, d2
.clr_sl:
        clr.l   (a0)+
        dbra    d2, .clr_sl
        bra.s   .adv_slot

.mix_slot:
        move.l  a4, -(a7)
        move.l  a5, -(a7)
        bsr.s   run_am_tick
        move.l  4(a7), a4
        bsr.s   mix_250_stereo_interp
        ; Fast 1-pole underwater low-pass filter on TT030/Falcon DMA when submerged!
        tst.b   underwater_audio
        beq.s   .no_dma_lpf
        bsr.w   apply_dma_underwater_lpf
.no_dma_lpf:
        move.l  (a7)+, a5
        addq.l  #4, a7
        addq.l  #1, diag_dma_slots

.adv_slot:
        move.w  dma_wr_slot(pc), d1
        addq.w  #1, d1
        andi.w  #DMA_RING_SLOTS-1, d1
        move.w  d1, dma_wr_slot

        move.w  (a7)+, d6
        move.w  (a7)+, d0
        dbra    d6, .slot_lp
.vbl_done:
        rts

run_am_tick:
        move.l  ptr_am_blob(pc), a0
        lea     $0148(a0), a6
        tst.b   $1a(a6)
        beq.s   .rat_ret
        sf.b    $1a(a6)
        jsr     $0a66(a0)
.rat_ret:
        rts

; Mix 250 stereo frames (500 bytes) @ 25,033 Hz with linear interpolation & full 0..64 vol!
;   Left  (even bytes): Ch 0 (replace) + Ch 3 (add)
;   Right (odd  bytes): Ch 1 (replace) + Ch 2 (add)
mix_250_stereo_interp:
        cmp.b   #2, am_mode
        beq.s   .mix_sfx_mode

        lea     vch_table(pc), a1       ; Ch 0 -> L replace
        move.l  a4, a3
        bsr.w   mix_ch_interp_rep
        lea     vch_table+3*VCH_SIZE(pc), a1 ; Ch 3 -> L add
        move.l  a4, a3
        bsr.w   mix_ch_interp_add

        lea     vch_table+1*VCH_SIZE(pc), a1 ; Ch 1 -> R replace
        lea     1(a4), a3
        bsr.w   mix_ch_interp_rep
        lea     vch_table+2*VCH_SIZE(pc), a1 ; Ch 2 -> R add
        lea     1(a4), a3
        bra.w   mix_ch_interp_add

.mix_sfx_mode:
        ; Center-mixed SFX: mix L and R, then average L+R into both ears
        lea     vch_table(pc), a1
        moveq   #0, d5
        tst.b   VCH_ACTIVE(a1)
        beq.s   .chk3
        tst.w   VCH_VOL(a1)
        bgt.s   .l_on
.chk3:  tst.b   VCH_ACTIVE+3*VCH_SIZE(a1)
        beq.s   .chk_r
        tst.w   VCH_VOL+3*VCH_SIZE(a1)
        ble.s   .chk_r
.l_on:  bset    #0, d5
.chk_r: tst.b   VCH_ACTIVE+1*VCH_SIZE(a1)
        beq.s   .chk2
        tst.w   VCH_VOL+1*VCH_SIZE(a1)
        bgt.s   .r_on
.chk2:  tst.b   VCH_ACTIVE+2*VCH_SIZE(a1)
        beq.s   .chk_any
        tst.w   VCH_VOL+2*VCH_SIZE(a1)
        ble.s   .chk_any
.r_on:  bset    #1, d5
.chk_any:
        tst.w   d5
        bne.s   .sfx_mix
        move.l  a4, a0
        moveq   #124, d2
.sfx_clr:
        clr.l   (a0)+
        dbra    d2, .sfx_clr
        rts
.sfx_mix:
        move.w  d5, -(a7)
        btst    #0, d5
        beq.s   .sk_l
        lea     vch_table(pc), a1
        move.l  a4, a3
        bsr.s   mix_ch_interp_rep
        lea     vch_table+3*VCH_SIZE(pc), a1
        move.l  a4, a3
        bsr.w   mix_ch_interp_add
.sk_l:  move.w  (a7), d5
        btst    #1, d5
        beq.s   .sk_r
        lea     vch_table+1*VCH_SIZE(pc), a1
        lea     1(a4), a3
        bsr.s   mix_ch_interp_rep
        lea     vch_table+2*VCH_SIZE(pc), a1
        lea     1(a4), a3
        bsr.w   mix_ch_interp_add
.sk_r:  move.w  (a7)+, d5
        move.l  a4, a0
        move.w  #249, d2
        cmp.w   #1, d5
        beq.s   .dup_l
        cmp.w   #2, d5
        beq.s   .dup_r
.sum_lr:
        move.b  (a0), d0
        add.b   1(a0), d0
        move.b  d0, (a0)+
        move.b  d0, (a0)+
        dbra    d2, .sum_lr
        rts
.dup_l:
        move.b  (a0), 1(a0)
        addq.l  #2, a0
        dbra    d2, .dup_l
        rts
.dup_r:
        move.b  1(a0), (a0)
        addq.l  #2, a0
        dbra    d2, .dup_r
        rts

; Linearly interpolated channel mix (REPLACE) into stride-2 buffer a3 (250 frames)
mix_ch_interp_rep:
        tst.b   VCH_ACTIVE(a1)
        beq.w   .mcr_zero
        move.w  VCH_VOL(a1), d0
        beq.w   .mcr_zero
        cmp.w   #64, d0
        ble.s   .mcr_vok
        moveq   #64, d0
.mcr_vok:
        lsl.w   #8, d0
        move.l  vol_tbl_ptr(pc), a2
        adda.w  d0, a2                  ; a2 = vol_tbl[0..64] (256 B, D-cache resident!)

        move.l  VCH_SAMP_PTR(a1), a0
        move.w  VCH_POS_FRAC(a1), d0
        move.w  VCH_STEP_FRAC(a1), d1
        move.l  VCH_POS_INT(a1), d2
        moveq   #0, d3
        move.w  VCH_STEP_INT(a1), d3
        move.l  VCH_SAMP_LEN(a1), d5

        ; Fast-path check: need pos_int + cur_slot_frames*(step_int+1) + 1 < samp_len
        move.l  d3, d6
        addq.l  #1, d6
        mulu.w  cur_slot_frames(pc), d6
        addq.l  #1, d6
        add.l   d2, d6
        cmp.l   d5, d6
        bhs.s   .mcr_slow

        ; --- FAST LINEARLY INTERPOLATED LOOP (zero bounds checks!) ---
        move.w  cur_slot_frames(pc), d7
        subq.w  #1, d7
.mcr_fast:
        move.b  (a0, d2.l), d4
        ext.w   d4                      ; s0
        move.b  1(a0, d2.l), d6
        ext.w   d6                      ; s1
        sub.w   d4, d6                  ; d = s1 - s0
        move.w  d0, d5
        lsr.w   #8, d5                  ; frac8 (0..255)
        muls.w  d5, d6                  ; d * frac8
        asr.w   #8, d6                  ; ((s1 - s0) * frac8) >> 8
        add.w   d4, d6                  ; interpolated signed byte (-128..+127)
        and.w   #$00ff, d6
        move.b  (a2, d6.w), (a3)
        addq.l  #2, a3
        add.w   d1, d0
        addx.l  d3, d2
        dbra    d7, .mcr_fast

        move.w  d0, VCH_POS_FRAC(a1)
        move.l  d2, VCH_POS_INT(a1)
        rts

.mcr_zero:
        move.w  cur_slot_frames(pc), d7
        subq.w  #1, d7
.mcr_zlp:
        clr.b   (a3)
        addq.l  #2, a3
        dbra    d7, .mcr_zlp
        rts

.mcr_slow:
        move.w  cur_slot_frames(pc), d7
        subq.w  #1, d7
.mcr_slp:
        cmp.l   d5, d2
        blo.s   .mcr_ok
        move.l  VCH_LOOP_LEN(a1), d6
        cmp.l   #4, d6
        ble.s   .mcr_stop
        sub.l   d5, d2
        move.l  VCH_LOOP_PTR(a1), a0
        move.l  a0, VCH_SAMP_PTR(a1)
        move.l  d6, d5
        move.l  d6, VCH_SAMP_LEN(a1)
        cmp.l   d5, d2
        blo.s   .mcr_ok
        moveq   #0, d2
.mcr_ok:
        move.b  (a0, d2.l), d4
        ext.w   d4                      ; s0
        move.l  d2, d6
        addq.l  #1, d6
        cmp.l   d5, d6
        blo.s   .mcr_s1_in
        move.l  VCH_LOOP_LEN(a1), d6
        cmp.l   #4, d6
        ble.s   .mcr_s1_z
        bra.s   .mcr_s1_loop
.mcr_s1_in:
        move.b  (a0, d6.l), d6
        ext.w   d6
.mcr_interp:
        bra.s   .mcr_do_it
.mcr_s1_z:
        moveq   #0, d6
        bra.s   .mcr_do_it
.mcr_s1_loop:
        move.l  a4, -(a7)
        move.l  VCH_LOOP_PTR(a1), a4
        move.b  (a4), d6
        ext.w   d6
        move.l  (a7)+, a4
.mcr_do_it:
        sub.w   d4, d6
        move.w  d0, -(a7)
        lsr.w   #8, d0
        muls.w  d0, d6
        move.w  (a7)+, d0
        asr.w   #8, d6
        add.w   d4, d6
        and.w   #$00ff, d6
        move.b  (a2, d6.w), (a3)
        addq.l  #2, a3
        add.w   d1, d0
        addx.l  d3, d2
        dbra    d7, .mcr_slp
        move.w  d0, VCH_POS_FRAC(a1)
        move.l  d2, VCH_POS_INT(a1)
        rts

.mcr_stop:
        clr.b   VCH_ACTIVE(a1)
.mcr_rem:
        clr.b   (a3)
        addq.l  #2, a3
        dbra    d7, .mcr_rem
        rts

; Linearly interpolated channel mix (ADD) into stride-2 buffer a3 (250 frames)
mix_ch_interp_add:
        tst.b   VCH_ACTIVE(a1)
        beq.w   .mca_ret
        move.w  VCH_VOL(a1), d0
        beq.w   .mca_ret
        cmp.w   #64, d0
        ble.s   .mca_vok
        moveq   #64, d0
.mca_vok:
        lsl.w   #8, d0
        move.l  vol_tbl_ptr(pc), a2
        adda.w  d0, a2

        move.l  VCH_SAMP_PTR(a1), a0
        move.w  VCH_POS_FRAC(a1), d0
        move.w  VCH_STEP_FRAC(a1), d1
        move.l  VCH_POS_INT(a1), d2
        moveq   #0, d3
        move.w  VCH_STEP_INT(a1), d3
        move.l  VCH_SAMP_LEN(a1), d5

        move.l  d3, d6
        addq.l  #1, d6
        mulu.w  cur_slot_frames(pc), d6
        addq.l  #1, d6
        add.l   d2, d6
        cmp.l   d5, d6
        bhs.s   .mca_slow

        move.w  cur_slot_frames(pc), d7
        subq.w  #1, d7
.mca_fast:
        move.b  (a0, d2.l), d4
        ext.w   d4
        move.b  1(a0, d2.l), d6
        ext.w   d6
        sub.w   d4, d6
        move.w  d0, d5
        lsr.w   #8, d5
        muls.w  d5, d6
        asr.w   #8, d6
        add.w   d4, d6
        and.w   #$00ff, d6
        move.b  (a2, d6.w), d6
        add.b   d6, (a3)
        addq.l  #2, a3
        add.w   d1, d0
        addx.l  d3, d2
        dbra    d7, .mca_fast

        move.w  d0, VCH_POS_FRAC(a1)
        move.l  d2, VCH_POS_INT(a1)
.mca_ret:
        rts

.mca_slow:
        move.w  cur_slot_frames(pc), d7
        subq.w  #1, d7
.mca_slp:
        cmp.l   d5, d2
        blo.s   .mca_ok
        move.l  VCH_LOOP_LEN(a1), d6
        cmp.l   #4, d6
        ble.s   .mca_stop
        sub.l   d5, d2
        move.l  VCH_LOOP_PTR(a1), a0
        move.l  a0, VCH_SAMP_PTR(a1)
        move.l  d6, d5
        move.l  d6, VCH_SAMP_LEN(a1)
        cmp.l   d5, d2
        blo.s   .mca_ok
        moveq   #0, d2
.mca_ok:
        move.b  (a0, d2.l), d4
        ext.w   d4
        move.l  d2, d6
        addq.l  #1, d6
        cmp.l   d5, d6
        blo.s   .mca_s1_in
        move.l  VCH_LOOP_LEN(a1), d6
        cmp.l   #4, d6
        ble.s   .mca_s1_z
        bra.s   .mca_s1_loop
.mca_s1_in:
        move.b  (a0, d6.l), d6
        ext.w   d6
.mca_interp:
        bra.s   .mca_do_it
.mca_s1_z:
        moveq   #0, d6
        bra.s   .mca_do_it
.mca_s1_loop:
        move.l  a4, -(a7)
        move.l  VCH_LOOP_PTR(a1), a4
        move.b  (a4), d6
        ext.w   d6
        move.l  (a7)+, a4
.mca_do_it:
        sub.w   d4, d6
        move.w  d0, -(a7)
        lsr.w   #8, d0
        muls.w  d0, d6
        move.w  (a7)+, d0
        asr.w   #8, d6
        add.w   d4, d6
        and.w   #$00ff, d6
        move.b  (a2, d6.w), d6
        add.b   d6, (a3)
        addq.l  #2, a3
        add.w   d1, d0
        addx.l  d3, d2
        dbra    d7, .mca_slp
        move.w  d0, VCH_POS_FRAC(a1)
        move.l  d2, VCH_POS_INT(a1)
        rts

.mca_stop:
        clr.b   VCH_ACTIVE(a1)
        rts

; ============================================================================
; 8. Zero-Lag IKBD Event-Mode ISR (with overrun, MIDI & GPIP4 drain)
; ============================================================================
patch_ikbd_isr:
        movem.l d0-d2/a0-a1, -(a7)
        lea     $fffffc00.w, a1
.ikbd_loop:
        move.b  (a1), d2
        andi.b  #$21, d2
        beq.w   .ikbd_drain_midi
        move.b  2(a1), d0
        btst    #5, d2
        beq.s   .no_ovrn
        clr.b   ikbd_state
        st.b    ikbd_need_resync
        bra.s   .ikbd_loop
.no_ovrn:
        move.b  ikbd_state(pc), d1
        beq.s   .state_idle
        cmp.b   #1, d1
        beq.s   .state_joy1
        cmp.b   #2, d1
        beq.s   .state_skip1
        cmp.b   #3, d1
        beq.s   .state_fd_joy0
        subq.b  #1, d1
        cmp.b   #3, d1
        bgt.s   .save_st
        moveq   #0, d1
.save_st:
        move.b  d1, ikbd_state
        bra.s   .ikbd_loop
.state_joy1:
        move.b  d0, ikbd_joy1_byte
        or.b    jag_joy_byte(pc), d0
        move.l  ptr_joy_byte(pc), a0
        move.b  d0, (a0)
        clr.b   ikbd_state
        bra.s   .ikbd_loop
.state_skip1:
        clr.b   ikbd_state
        bra.s   .ikbd_loop
.state_fd_joy0:
        move.b  #1, ikbd_state
        bra.s   .ikbd_loop
.state_idle:
        cmp.b   #$f6, d0
        blo.s   .is_key
        cmp.b   #$ff, d0
        beq.s   .hdr_ff
        cmp.b   #$fe, d0
        beq.s   .hdr_fe
        cmp.b   #$fd, d0
        beq.s   .hdr_fd
        cmp.b   #$fc, d0
        beq.s   .hdr_fc
        cmp.b   #$f7, d0
        beq.s   .hdr_f7
        cmp.b   #$f6, d0
        beq.s   .hdr_f6
        move.b  #5, ikbd_state
        bra.w   .ikbd_loop
.hdr_ff: move.b #1, ikbd_state
        bra.w   .ikbd_loop
.hdr_fe: move.b #2, ikbd_state
        bra.w   .ikbd_loop
.hdr_fd: move.b #3, ikbd_state
        bra.w   .ikbd_loop
.hdr_fc: move.b #9, ikbd_state
        bra.w   .ikbd_loop
.hdr_f7: move.b #8, ikbd_state
        bra.w   .ikbd_loop
.hdr_f6: move.b #10, ikbd_state
        bra.w   .ikbd_loop
.is_key:
        ; Power-user runtime toggles (make scancodes):
        ;   F7 ($41): toggle TT030 CRT scanlines (double-speed 320x480)
        ;   F8 ($42): toggle 256-color Deluxe <-> Classic ST-Low Fast
        ;   F9 ($43): toggle 25,033 Hz <-> 50,066 Hz stereo DMA
        cmp.b   #$41, d0
        beq.s   .ik_f7
        cmp.b   #$42, d0
        beq.s   .ik_f8
        cmp.b   #$43, d0
        beq.s   .ik_f9
        move.l  ptr_orig_kbd_key(pc), a0
        jsr     (a0)
        bra.w   .ikbd_loop
.ik_f7: st.b    tog_scan_req
        bra.w   .ikbd_loop
.ik_f8: st.b    tog_v256_req
        bra.w   .ikbd_loop
.ik_f9: st.b    tog_50k_req
        bra.w   .ikbd_loop
.ikbd_drain_midi:
        move.b  $fffffc04.w, d2
        andi.b  #$21, d2
        beq.s   .chk_gpip4
        tst.b   $fffffc06.w
        bra.s   .ikbd_drain_midi
.chk_gpip4:
        btst.b  #4, $fffffa01.w
        beq.w   .ikbd_loop
        move.b  #$bf, $fffffa11.w
        movem.l (a7)+, d0-d2/a0-a1
        rte

; ============================================================================
; 9. Staircase Walk-Animation Anti-Aliasing Fix
; ============================================================================
patch_anim_step:
        move.l  ptr_surf_bits(pc), a0
        tst.b   1(a0)
        bne.s   .do_anim_step
        move.l  d0, -(a7)
        move.l  ptr_water_depth(pc), a0
        jsr     (a0)
        tst.l   d0
        beq.s   .dry_air
        move.l  (a7)+, d0
.do_anim_step:
        move.l  ptr_water_tog(pc), a0
        add.w   (a0), d5
        rts
.dry_air:
        move.l  (a7)+, d0
        rts

; ============================================================================
; 10. Linear ST-Low 320x200 50 Hz Interpolated Rendering Engine
;     Works identically on TT030 (RGB/VGA) & Falcon 030 (RGB/VGA).
;     Never touches STE HSCROLL ($8265) or LINEWID ($820f)!
; ============================================================================
lin50_disable:
        clr.b   lin50_active
        clr.b   underwater_audio
        clr.l   disp_palette
        clr.l   next_palette
        clr.b   lin_pending_swap
        clr.w   lin_25hz_hold
        clr.l   lin_logic_vbl
        clr.b   bg_valid
        clr.b   cam_valid
        tst.b   has_256
        bne.s   .ld_ret                 ; keep 8-plane TT Low / Falcon VIDEL display untouched!
        move.l  ptr_frontbuf(pc), a0
        move.l  (a0), d0
        beq.s   .ld_ret
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.b  d0, d1
        lsr.l   #8, d0
        move.b  d0, $ffff8203.w
        lsr.w   #8, d0
        move.b  d0, $ffff8201.w
        move.b  d1, $ffff820d.w
        move.w  (a7)+, sr
.ld_ret:
        rts

; Hook before mid-game level disk load ($01353a)
patch_load_level_hook:
        clr.b   bg_valid
        tst.b   has_256
        beq.s   .pl_st
        movem.l d0-d7/a0-a6, -(a7)
        bsr.w   lin50_disable
        ; Pre-draw native gold "LOADING LEVEL / PLEASE WAIT" box into frontbuf BEFORE
        ; gfx256_show_title displays TITLE.SC so VBL can never paint a black rectangle!
        lea     loading_box_str(pc), a0
        move.l  ptr_frontbuf(pc), a1
        move.l  (a1), a1
        moveq   #$50, d2
        moveq   #$12, d3
        moveq   #$0a, d4
        moveq   #$03, d1
        move.l  ptr_orig_title(pc), a2
        jsr     $130(a2)
        bsr.w   gfx256_show_title
        bsr.w   gfx256_sync_title_menu
        clr.b   v256_title_mode
        movem.l (a7)+, d0-d7/a0-a6
        bra.w   .load
.pl_st:
        tst.b   lin50_active
        beq.w   .load
        movem.l d0-d7/a0-a6, -(a7)
        bsr.w   lin_wait_pending_vbl
        move.l  ptr_frontbuf(pc), a1
        move.l  (a1), a1
        move.l  a1, next_vbase
        tst.b   loading_valid
        beq.s   .freeze
        move.l  loading_screen(pc), a0
        bsr.w   copy_loading_screen
        lea     loading_palette(pc), a0
        move.l  a0, next_palette
        bra.s   .publish
.freeze:
        move.l  disp_vbase(pc), a0
        beq.s   .publish
        bsr.w   copy_loading_screen
.publish:
        bsr.w   lin_wait_1vbl_and_publish
        bsr.w   lin50_disable
        movem.l (a7)+, d0-d7/a0-a6
.load:
        move.l  ptr_orig_load_level(pc), a0
        jsr     (a0)
        st.b    ikbd_need_resync
        rts

; Hook at $01dbde (sprite draw entry: 4(sp)=id.w, 6(sp)=x.w, 8(sp)=y.w)
patch_spr_entry:
        tst.b   lin50_active
        bne.s   .rec_spr
        movem.l d1-d7/a0-a3, -(a7)
        movem.w $32(a7), d0-d1
        move.l  ptr_orig_spr_cont(pc), a0
        jmp     (a0)
.rec_spr:
        move.w  spr_curr_cnt(pc), d0
        cmp.w   #MAX_LIN_SPR, d0
        bge.s   .rec_full
        addq.w  #1, spr_curr_cnt
        lsl.w   #3, d0
        move.l  a0, -(a7)
        lea     spr_curr(pc), a0
        adda.w  d0, a0
        move.w  8(a7), (a0)+
        move.w  10(a7), (a0)+
        move.w  12(a7), (a0)+
        clr.w   (a0)
        move.l  (a7)+, a0
.rec_full:
        rts

; Hook at $013582 (replaces jsr $12702)
patch_lin50_flip:
        tst.b   lin50_active
        bne.s   .l50_2sub
        move.l  ptr_orig_flip(pc), a0
        jmp     (a0)

.l50_2sub:
        movem.l d0-d7/a0-a6, -(a7)
        ; Handle F7 live toggle: TT030 CRT scanlines (even lines only)
        tst.b   tog_scan_req
        beq.s   .no_f7_tog
        clr.b   tog_scan_req
        bsr.w   gfx256_toggle_tt_scanlines
        tst.b   is_tt
        beq.s   .no_f7_tog
        lea     toast_str_scan_off(pc), a0
        tst.b   v256_tt_scanlines
        beq.s   .f7_tst
        lea     toast_str_scan_on(pc), a0
.f7_tst: bsr.w  set_toast
.no_f7_tog:
        ; Handle F8 live toggle: 256-color Deluxe <-> Fast ST-Low
        tst.b   tog_v256_req
        beq.s   .no_f8_tog
        clr.b   tog_v256_req
        tst.b   has_256
        beq.s   .f8_on
        bsr.w   gfx256_soft_exit_to_stlow
        clr.b   bg_valid
        lea     toast_str_stlow(pc), a0
        bsr.w   set_toast
        bra.s   .no_f8_tog
.f8_on: bsr.w   gfx256_reenter
        lea     toast_str_256_on(pc), a0
        bsr.w   set_toast
.no_f8_tog:
        ; Handle F9 live toggle: 25,033 Hz <-> 50,066 Hz stereo DMA
        tst.b   tog_50k_req
        beq.s   .no_f9_tog
        clr.b   tog_50k_req
        bsr.w   toggle_audio_rate
.no_f9_tog:
        tst.l   diag_end_trigger
        beq.s   .no_end_trig
        clr.l   diag_end_trigger
        bsr.w   gfx256_show_ending
        bsr.w   gfx256_update_game_pal
.no_end_trig:
        addq.l  #1, diag_logic_ticks

        ; Apply pending palette update from orig_flip+$4c
        move.l  ptr_orig_flip(pc), a0
        lea     $4c(a0), a0
        move.w  (a0), d0
        bmi.s   .no_pal
        lea     2(a0, d0.w), a1
        move.l  a1, next_palette
        move.w  #$ffff, (a0)
        clr.b   bg_valid
.no_pal:
        bsr.w   lin_wait_pending_vbl
        tst.w   d0
        beq.s   .chk_hold
        move.w  #2, lin_25hz_hold
        bra.s   .skip_sf1
.chk_hold:
        tst.w   lin_25hz_hold
        beq.s   .do_sf1
        subq.w  #1, lin_25hz_hold
        bra.s   .skip_sf1

.do_sf1:
        ; --- Sub-frame 1 (t = 0.5, interpolated sprites + smooth 1px camera) ---
        move.w  curr_px(pc), d0
        move.w  prev_px(pc), d2
        move.w  d0, d3
        sub.w   d2, d3
        bpl.s   .dx_abs
        neg.w   d3
.dx_abs:
        cmp.w   #24, d3
        bgt.s   .use_cx
        add.w   d2, d0
        asr.w   #1, d0
.use_cx:
        subi.w  #152, d0
        move.w  curr_py(pc), d1
        move.w  prev_py(pc), d2
        move.w  d1, d3
        sub.w   d2, d3
        bpl.s   .dy_abs
        neg.w   d3
.dy_abs:
        cmp.w   #24, d3
        bgt.s   .use_cy
        add.w   d2, d1
        asr.w   #1, d1
.use_cy:
        subi.w  #80, d1
        bsr.w   step_smooth_camera
        moveq   #1, d7
        bsr.w   render_lin50_subframe
        addq.l  #1, diag_sf1_count
        bsr.w   lin_wait_1vbl_and_publish
        bra.s   .do_sf2

.skip_sf1:
        move.w  curr_px(pc), d0
        subi.w  #152, d0
        move.w  curr_py(pc), d1
        subi.w  #80, d1
        bsr.w   step_smooth_camera

.do_sf2:
        ; --- Sub-frame 2 (t = 1.0, exact sprites + smooth 1px camera) ---
        move.w  curr_px(pc), d0
        subi.w  #152, d0
        move.w  curr_py(pc), d1
        subi.w  #80, d1
        bsr.w   step_smooth_camera
        moveq   #0, d7
        bsr.w   render_lin50_subframe

        ; Pace to minimum 2 VBLs per logic tick
        move.l  ptr_vbl_cnt(pc), a0
        move.l  lin_logic_vbl(pc), d1
        beq.s   .pace_ok
        addq.l  #2, d1
        move.l  (a0), d0
        sub.l   d1, d0
        bgt.s   .overran
.pace_lp:
        move.l  (a0), d0
        sub.l   d1, d0
        blt.s   .pace_lp
        bra.s   .pace_ok
.overran:
        move.w  #2, lin_25hz_hold
.pace_ok:
        move.l  (a0), lin_logic_vbl
        bsr.w   lin_publish_async

        ; Swap Flood frontbuf <-> backbuf and clear VBL flag
        move.l  ptr_frontbuf(pc), a0
        move.l  ptr_backbuf(pc), a1
        move.l  (a0), d0
        move.l  (a1), (a0)
        move.l  d0, (a1)
        move.l  ptr_vbl_flag(pc), a0
        clr.w   (a0)

        ; Save spr_curr -> spr_prev, curr_px/y -> prev_px/y
        move.w  spr_curr_cnt(pc), d0
        move.w  d0, spr_prev_cnt
        beq.s   .no_cp
        subq.w  #1, d0
        lea     spr_curr(pc), a0
        lea     spr_prev(pc), a1
.cp_lp:
        move.l  (a0)+, (a1)+
        move.l  (a0)+, (a1)+
        dbra    d0, .cp_lp
.no_cp:
        clr.w   spr_curr_cnt
        move.w  curr_px(pc), prev_px
        move.w  curr_py(pc), prev_py
        movem.l (a7)+, d0-d7/a0-a6
        rts

; Hook at $013560 (level start / transporter dissolve)
patch_lin50_dissolve:
        tst.b   lin50_active
        bne.s   .l50_dis
        move.l  ptr_orig_dissolve(pc), a0
        jmp     (a0)
.l50_dis:
        movem.l d0-d7/a0-a6, -(a7)
        move.l  ptr_orig_flip(pc), a0
        lea     $4c(a0), a0
        move.w  (a0), d0
        bmi.s   .dis_np
        movem.l 2(a0, d0.w), d0-d7
        movem.l d0-d7, $ffff8240.w
        move.w  #$ffff, (a0)
.dis_np:
        bsr.w   lin_wait_pending_vbl
        tst.b   has_256
        beq.s   .dis_st_mode
        ; In 256c mode, render destination directly into v256_back and present cleanly
        clr.b   cam_valid
        move.w  curr_px(pc), d0
        subi.w  #152, d0
        move.w  curr_py(pc), d1
        subi.w  #80, d1
        bsr.w   step_smooth_camera
        moveq   #0, d7
        bsr.w   render_lin50_subframe
        bsr.w   lin_wait_1vbl_and_publish
        move.w  curr_px(pc), prev_px
        move.w  curr_py(pc), prev_py
        clr.w   spr_prev_cnt
        clr.w   spr_curr_cnt
        movem.l (a7)+, d0-d7/a0-a6
        rts
.dis_st_mode:
        ; Copy current visible display into frontbuf as "from" screen (if not already)
        move.l  disp_vbase(pc), d0
        beq.s   .dis_from_ok
        move.l  d0, a0
        move.l  ptr_frontbuf(pc), a1
        move.l  (a1), a1
        bsr.w   copy_loading_screen
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.l  ptr_frontbuf(pc), a0
        move.l  (a0), disp_vbase
        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), d1
        move.w  (a7)+, sr
.dis_w1:
        cmp.l   (a0), d1
        beq.s   .dis_w1
.dis_from_ok:
        clr.b   cam_valid
        move.w  curr_px(pc), d0
        subi.w  #152, d0
        move.w  curr_py(pc), d1
        subi.w  #80, d1
        bsr.w   step_smooth_camera
        moveq   #0, d7
        bsr.w   render_lin50_subframe
        move.l  next_vbase(pc), a0
        move.l  ptr_backbuf(pc), a1
        move.l  (a1), a1
        bsr.w   copy_loading_screen
        move.l  ptr_orig_dissolve(pc), a0
        jsr     (a0)
        bsr.w   lin_wait_1vbl_and_publish
        move.w  curr_px(pc), prev_px
        move.w  curr_py(pc), prev_py
        clr.w   spr_prev_cnt
        clr.w   spr_curr_cnt
        movem.l (a7)+, d0-d7/a0-a6
        rts

; Write 24-bit ST-RAM address in d0.l directly to VBASE HW regs ($ff8201/$03/$0d).
; Caller must hold SR >= $0700 so HI->MID->LO is atomic before next VBL latches it.
latch_vbase_hw:
        movem.l d0-d2, -(a7)
        move.b  d0, d2
        lsr.l   #8, d0
        move.b  d0, d1
        lsr.w   #8, d0
        move.b  d0, $ffff8201.w         ; VBASE HI
        move.b  d1, $ffff8203.w         ; VBASE MID (clears LO!)
        move.b  d2, $ffff820d.w         ; VBASE LO (after MID!)
        movem.l (a7)+, d0-d2
        rts

lin_wait_pending_vbl:
        tst.b   lin_pending_swap
        beq.s   .no_wait
        move.l  ptr_vbl_cnt(pc), a0
        move.l  lin_pending_vbl(pc), d1
        move.l  (a0), d0
        sub.l   d1, d0
        cmp.l   #1, d0
        beq.s   .on_time
        bgt.s   .overran
.wait_lp:
        cmp.l   (a0), d1
        bge.s   .wait_lp
.on_time:
        clr.b   lin_pending_swap
        moveq   #0, d0
        rts
.overran:
        clr.b   lin_pending_swap
        moveq   #1, d0
        rts
.no_wait:
        moveq   #0, d0
        rts

lin_wait_1vbl_and_publish:
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.l  next_vbase(pc), d0
        move.l  d0, disp_vbase
        bsr.w   latch_vbase_hw          ; latch HW BEFORE VBL start reads $ff8201/$03/$0d!
        tst.l   next_palette
        beq.s   .lwp_np
        move.l  next_palette(pc), disp_palette
        clr.l   next_palette
.lwp_np:
        eor.b   #1, lin_front_idx
        eor.b   #1, v256_front_idx
        addq.l  #1, diag_lin_flips
        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), d1
        move.w  (a7)+, sr
.lw_lp: cmp.l   (a0), d1
        beq.s   .lw_lp
        rts

lin_publish_async:
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.l  next_vbase(pc), d0
        move.l  d0, disp_vbase
        bsr.w   latch_vbase_hw          ; latch HW BEFORE VBL start reads $ff8201/$03/$0d!
        tst.l   next_palette
        beq.s   .lpa_np
        move.l  next_palette(pc), disp_palette
        clr.l   next_palette
.lpa_np:
        eor.b   #1, lin_front_idx
        eor.b   #1, v256_front_idx
        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), lin_pending_vbl
        st.b    lin_pending_swap
        addq.l  #1, diag_lin_flips
        move.w  (a7)+, sr
        rts

; Smooth 1-pixel horizontal & vertical camera damping (target d0=tx, d1=ty)
step_smooth_camera:
        tst.w   d0
        bpl.s   .tx_lo
        moveq   #0, d0
.tx_lo: move.l  ptr_max_scroll_x(pc), a0
        cmp.w   (a0), d0
        ble.s   .tx_hi
        move.w  (a0), d0
.tx_hi: tst.w   d1
        bpl.s   .ty_lo
        moveq   #0, d1
.ty_lo: move.l  ptr_max_scroll_y(pc), a0
        cmp.w   (a0), d1
        ble.s   .ty_hi
        move.w  (a0), d1
.ty_hi: tst.b   cam_valid
        beq.s   .cam_snap
        move.w  d0, d2
        sub.w   cam_x(pc), d2
        move.w  d1, d3
        sub.w   cam_y(pc), d3
        ; Snap on large jumps (teleport / respawn)
        move.w  d2, d4
        bpl.s   .adx
        neg.w   d4
.adx:   cmp.w   #48, d4
        bgt.s   .cam_snap
        move.w  d3, d4
        bpl.s   .ady
        neg.w   d4
.ady:   cmp.w   #48, d4
        bgt.s   .cam_snap
        ; Smooth ease X (max +/-4 px per subframe = 200 px/s!)
        tst.w   d2
        beq.s   .ease_y
        move.w  d2, d4
        asr.w   #2, d4
        bne.s   .sx_nz
        moveq   #1, d4
        tst.w   d2
        bpl.s   .sx_nz
        moveq   #-1, d4
.sx_nz: cmp.w   #4, d4
        ble.s   .sx_hi
        moveq   #4, d4
.sx_hi: cmp.w   #-4, d4
        bge.s   .sx_lo
        moveq   #-4, d4
.sx_lo: add.w   d4, cam_x
.ease_y:
        ; Smooth ease Y (max +/-6 px per subframe = 300 px/s!)
        tst.w   d3
        beq.s   .cam_store
        move.w  d3, d4
        asr.w   #2, d4
        bne.s   .sy_nz
        moveq   #1, d4
        tst.w   d3
        bpl.s   .sy_nz
        moveq   #-1, d4
.sy_nz: cmp.w   #6, d4
        ble.s   .sy_hi
        moveq   #6, d4
.sy_hi: cmp.w   #-6, d4
        bge.s   .sy_lo
        moveq   #-6, d4
.sy_lo: add.w   d4, cam_y
        bra.s   .cam_store
.cam_snap:
        move.w  d0, cam_x
        move.w  d1, cam_y
        st.b    cam_valid
.cam_store:
        move.l  ptr_scroll_x(pc), a0
        move.w  cam_x(pc), (a0)
        move.l  ptr_scroll_y(pc), a0
        move.w  cam_y(pc), (a0)
        rts

; ============================================================================
; render_lin50_subframe (d7 = 1 interpolated, 0 exact)
;   Pipeline: BG (cached 21x192 -> shifted 20x192) -> Sprites -> Water -> HUD
; ============================================================================
render_lin50_subframe:
        move.w  d7, -(a7)

        moveq   #0, d0
        move.w  cam_x(pc), d0
        move.w  d0, d1
        andi.w  #$f, d1
        move.w  d1, cur_fine_x
        lsr.w   #4, d0
        move.w  d0, cur_cx

        moveq   #0, d0
        move.w  cam_y(pc), d0
        move.w  d0, d1
        andi.w  #$f, d1
        move.w  d1, cur_fine_y
        lsr.w   #4, d0
        move.w  d0, cur_cy

        tst.b   has_256
        beq.s   .rls_stlow
        tst.b   has_blitter
        beq.s   .rls_tt256

        ; --- Falcon 030 256c Blitter Direct-to-v256_back Path (NO cur_lin_back!) ---
        bsr.w   render_lin50_bg_cache_only
        move.w  (a7)+, d7
        bsr.w   gfx256_render_falcon_direct
        move.l  a0, next_vbase
        rts

.rls_tt256:
        ; --- TT030 256c Fast TT-RAM Scratch Path ---
        move.l  tt_lin_buf(pc), a5
        tst.l   a5
        bne.s   .got_tt_lin
        move.l  lin_buf1(pc), a5
        tst.b   lin_front_idx
        beq.s   .got_tt_lin
        move.l  lin_buf0(pc), a5
.got_tt_lin:
        move.l  a5, cur_lin_back
        bsr.w   render_lin50_bg
        move.w  (a7)+, d7
        bsr.w   render_lin50_sprites
        bsr.w   copy_hud_linear
        bsr.w   gfx256_present_gameplay
        move.l  a0, next_vbase
        rts

.rls_stlow:
        ; --- Classic ST-Low Fast Path (F8 toggle or non-256 fallback) ---
        move.l  lin_buf1(pc), a5
        tst.b   lin_front_idx
        beq.s   .got_back
        move.l  lin_buf0(pc), a5
.got_back:
        move.l  a5, cur_lin_back
        move.l  a5, next_vbase
        bsr.w   render_lin50_bg
        move.w  (a7)+, d7
        bsr.w   render_lin50_sprites
        bsr.w   render_lin50_water
        bsr.w   copy_hud_linear
        bsr.w   draw_toast_stlow
        rts

; --- Step 1a: Rebuild bg_cache (+ bg_air_cache) only, skip shift-out ---
render_lin50_bg_cache_only:
        st.b    bg_cache_only
        bsr.s   render_lin50_bg
        clr.b   bg_cache_only
        rts

; --- Step 1: 21-tile bg_cache (168 B/line x 192 lines) -> cur_lin_back (160 B/line) ---
render_lin50_bg:
        move.l  ptr_map_base(pc), a0
        move.l  (a0), a6
        move.w  cur_cy(pc), d0
        lsl.w   #7, d0
        add.w   cur_cx(pc), d0
        adda.w  d0, a6                  ; a6 = visible top-left tile in 128x? map

        move.l  ptr_tileset_ptr(pc), a0
        move.l  (a0), d1                ; d1 = tileset base
        move.w  cur_fine_y(pc), d6      ; d6 = fine_y (0..15)

        tst.b   bg_valid
        beq.w   .rb_rebuild
        cmp.w   bg_last_d6(pc), d6
        bne.w   .rb_rebuild
        cmp.l   bg_last_d1(pc), d1
        bne.w   .rb_rebuild
        move.l  a6, d0
        sub.l   bg_last_a6(pc), d0
        beq.s   .rb_cmp_same
        cmp.l   #1, d0
        beq.w   .rb_inc_right
        cmp.l   #-1, d0
        beq.w   .rb_inc_left
        bra.w   .rb_rebuild

.rb_cmp_same:
        ; Byte-safe compare 13 x 21 visible tile IDs (catches animated/destroyed tiles!)
        move.l  a6, a0
        lea     bg_map_copy(pc), a1
        moveq   #12, d3
.rb_cmp_row:
        rept    21
        cmpm.b  (a0)+, (a1)+
        bne.w   .rb_rebuild
        endr
        lea     $6b(a0), a0
        dbra    d3, .rb_cmp_row
        bra.w   .rb_shift_out

; --- Incremental +1 column scroll right (shift cached 20 cols left, draw ONLY col 20) ---
.rb_inc_right:
        move.l  a6, a0
        lea     bg_map_copy+1(pc), a1
        moveq   #12, d3
.rb_cr_row:
        rept    20
        cmpm.b  (a0)+, (a1)+
        bne.w   .rb_rebuild
        endr
        lea     $6c(a0), a0             ; 128 - 20 = 108 ($6c)
        addq.l  #1, a1                  ; 21 - 20 = 1
        dbra    d3, .rb_cr_row
        ; Snapshot new 13x21 map copy
        move.l  a6, a0
        lea     bg_map_copy(pc), a1
        moveq   #12, d3
.rb_sr_row:
        rept    21
        move.b  (a0)+, (a1)+
        endr
        lea     $6b(a0), a0
        dbra    d3, .rb_sr_row
        move.l  a6, bg_last_a6
        ; Shift bg_cache left by 8 bytes (col 1..20 -> col 0..19)
        movem.l d1/d6/a6, -(a7)
        move.l  bg_cache_ptr(pc), a1
        tst.b   has_blitter
        beq.s   .rb_sr_cpu
        lea     BLT_BASE.w, a4
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #80, BLT_XCOUNT(a4)
        move.w  #2, BLT_SRC_XINC(a4)
        move.w  #2, BLT_DST_XINC(a4)
        move.w  #10, BLT_SRC_YINC(a4)   ; 168 - 79*2 = 10
        move.w  #10, BLT_DST_YINC(a4)
        move.w  #$0203, BLT_HOP(a4)
        clr.b   BLT_SKEW(a4)
        lea     8(a1), a0
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        moveq   #31, d3                 ; 32 x 6-line HOG chunks (<=0.25 ms!)
.rb_sr_blt:
        move.w  #6, BLT_YCOUNT(a4)
        move.b  #$c0, BLT_LINE_NUM(a4)
        dbra    d3, .rb_sr_blt
        bra.s   .rb_sr_col
.rb_sr_cpu:
        lea     8(a1), a0
        move.w  #191, d3
.rb_sr_ln:
        movem.l (a0)+, d0-d2/d4-d7/a2-a4
        movem.l d0-d2/d4-d7/a2-a4, (a1)
        movem.l (a0)+, d0-d2/d4-d7/a2-a4
        movem.l d0-d2/d4-d7/a2-a4, 40(a1)
        movem.l (a0)+, d0-d2/d4-d7/a2-a4
        movem.l d0-d2/d4-d7/a2-a4, 80(a1)
        movem.l (a0)+, d0-d2/d4-d7/a2-a4
        movem.l d0-d2/d4-d7/a2-a4, 120(a1)
        addq.l  #8, a0
        lea     168(a1), a1
        dbra    d3, .rb_sr_ln
.rb_sr_col:
        movem.l (a7)+, d1/d6/a6
        move.l  bg_cache_ptr(pc), a5
        lea     160(a5), a5             ; col 20
        lea     20(a6), a6              ; col 20 in map
        bsr.w   .rb_draw_col
        tst.b   has_256
        beq.w   .rb_shift_out
        bsr.w   gfx256_shift_air_right
        bra.w   .rb_shift_out

; --- Incremental -1 column scroll left (shift cached 20 cols right, draw ONLY col 0) ---
.rb_inc_left:
        move.l  a6, a0
        addq.l  #1, a0
        lea     bg_map_copy(pc), a1
        moveq   #12, d3
.rb_cl_row:
        rept    20
        cmpm.b  (a0)+, (a1)+
        bne.w   .rb_rebuild
        endr
        lea     $6c(a0), a0
        addq.l  #1, a1
        dbra    d3, .rb_cl_row
        ; Snapshot new 13x21 map copy
        move.l  a6, a0
        lea     bg_map_copy(pc), a1
        moveq   #12, d3
.rb_sl_row:
        rept    21
        move.b  (a0)+, (a1)+
        endr
        lea     $6b(a0), a0
        dbra    d3, .rb_sl_row
        move.l  a6, bg_last_a6
        ; Shift bg_cache right by 8 bytes (col 0..19 -> col 1..20, backwards!)
        ; Use 32-bit backwards movem.l on both Falcon & TT030 (avoids Blitter negative-XINC
        ; barrel-shifter +2B offset with SKEW=0!). Flush D-cache first on Falcon.
        movem.l d1/d6/a6, -(a7)
        bsr.w   dcache_flush_030
        move.l  bg_cache_ptr(pc), a0
        move.w  #191, d3
.rb_sl_ln:
        movem.l 120(a0), d0-d2/d4-d7/a2-a4
        movem.l d0-d2/d4-d7/a2-a4, 128(a0)
        movem.l 80(a0), d0-d2/d4-d7/a2-a4
        movem.l d0-d2/d4-d7/a2-a4, 88(a0)
        movem.l 40(a0), d0-d2/d4-d7/a2-a4
        movem.l d0-d2/d4-d7/a2-a4, 48(a0)
        movem.l (a0), d0-d2/d4-d7/a2-a4
        movem.l d0-d2/d4-d7/a2-a4, 8(a0)
        lea     168(a0), a0
        dbra    d3, .rb_sl_ln
.rb_sl_col:
        movem.l (a7)+, d1/d6/a6
        move.l  bg_cache_ptr(pc), a5    ; col 0
        bsr.w   .rb_draw_col
        tst.b   has_256
        beq.w   .rb_shift_out
        bsr.w   gfx256_shift_air_left
        bra.w   .rb_shift_out

; --- Draw ONE vertical tile column (a5=bg_cache+col*8, a6=map+col, d1=tset, d6=fine_y) ---
.rb_draw_col:
        movem.l d0-d6/a0-a1/a5-a6, -(a7)
        tst.w   d6
        beq.s   .rdc_full12
        ; Top partial tile: h = 16 - fine_y
        move.w  d6, d0
        lsl.w   #3, d0
        ext.l   d0
        move.l  d1, d2
        add.l   d0, d2
        moveq   #16, d5
        sub.w   d6, d5
        bsr.s   .rdc_one
        lea     128(a6), a6
        moveq   #10, d4
        bra.s   .rdc_mid
.rdc_full12:
        moveq   #11, d4
.rdc_mid:
        move.l  d1, d2
        moveq   #16, d5
.rdc_mid_lp:
        bsr.s   .rdc_one
        lea     128(a6), a6
        dbra    d4, .rdc_mid_lp
        tst.w   d6
        beq.s   .rdc_done
        move.l  d1, d2
        move.w  d6, d5
        bsr.s   .rdc_one
.rdc_done:
        movem.l (a7)+, d0-d6/a0-a1/a5-a6
        rts
.rdc_one:
        moveq   #0, d0
        move.b  (a6), d0
        lsl.w   #7, d0
        add.l   d2, d0
        move.l  d0, a0
        move.w  d5, d3
        subq.w  #1, d3
.rdc_ln:
        move.l  (a0)+, (a5)
        move.l  (a0)+, 4(a5)
        lea     168(a5), a5
        dbra    d3, .rdc_ln
        rts

.rb_rebuild:
        move.l  a6, a0
        lea     bg_map_copy(pc), a1
        moveq   #12, d3
.rb_snap_row:
        rept    21
        move.b  (a0)+, (a1)+
        endr
        lea     $6b(a0), a0
        dbra    d3, .rb_snap_row

        move.l  a6, bg_last_a6
        move.w  d6, bg_last_d6
        move.l  d1, bg_last_d1
        st.b    bg_valid

        move.l  bg_cache_ptr(pc), a5
        tst.w   d6
        beq.s   .rb_full12

        ; Top partial row: h = 16 - fine_y
        move.w  d6, d0
        lsl.w   #3, d0
        ext.l   d0
        move.l  d1, d2
        add.l   d0, d2
        moveq   #16, d5
        sub.w   d6, d5
        bsr.s   .rb_draw_row
        move.w  d5, d0
        mulu.w  #168, d0
        adda.w  d0, a5
        lea     $6b(a6), a6
        moveq   #10, d3
        bra.s   .rb_mid
.rb_full12:
        moveq   #11, d3
.rb_mid:
        move.l  d1, d2
        moveq   #16, d5
.rb_mid_lp:
        bsr.s   .rb_draw_row
        lea     2688(a5), a5            ; 16 * 168
        lea     $6b(a6), a6
        dbra    d3, .rb_mid_lp
        tst.w   d6
        beq.s   .rb_air_chk
        move.l  d1, d2
        move.w  d6, d5
        bsr.s   .rb_draw_row
.rb_air_chk:
        tst.b   has_256
        beq.s   .rb_shift_out
        bsr.w   gfx256_rebuild_air_cache
        bra.s   .rb_shift_out

.rb_draw_row:
        movem.l d3-d4/a5, -(a7)
        moveq   #20, d4
.rb_col_lp:
        moveq   #0, d0
        move.b  (a6)+, d0
        lsl.w   #7, d0
        add.l   d2, d0
        move.l  d0, a0
        move.l  a5, a1
        move.w  d5, d3
        subq.w  #1, d3
.rb_ln_lp:
        move.l  (a0)+, (a1)+
        move.l  (a0)+, (a1)+
        lea     160(a1), a1
        dbra    d3, .rb_ln_lp
        addq.l  #8, a5
        dbra    d4, .rb_col_lp
        movem.l (a7)+, d3-d4/a5
        rts

.rb_shift_out:
        tst.b   bg_cache_only
        beq.s   .rb_do_shift
        rts
.rb_do_shift:
        move.l  bg_cache_ptr(pc), a0
        move.l  cur_lin_back(pc), a1
        move.w  cur_fine_x(pc), d7
        beq.s   .rb_copy_aligned

        tst.b   has_blitter
        beq.w   .rb_cpu_shift

        ; Falcon 030: Hardware Blitter 1-pass skew copy per plane (336x192 -> 320x192)
        ; Split into 12 x 16-line chunks (~0.33 ms HOG burst max -> ACIA-safe!)
        lea     BLT_BASE.w, a4
        move.w  #8, BLT_SRC_XINC(a4)
        move.w  #8, BLT_SRC_YINC(a4)    ; FXSR=1 & XCOUNT=20 reads 21 words (+160), +8 = 168
        move.w  #8, BLT_DST_XINC(a4)
        move.w  #8, BLT_DST_YINC(a4)    ; XCOUNT=20 writes 20 words (+152), +8 = 160
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #20, BLT_XCOUNT(a4)
        move.w  #$0203, BLT_HOP(a4)
        moveq   #16, d0
        sub.w   d7, d0
        ori.b   #$80, d0                ; FXSR = 1
        move.b  d0, BLT_SKEW(a4)
        moveq   #3, d2                  ; 4 bitplanes
.rb_blt_pl:
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        moveq   #11, d3                 ; 12 chunks x 16 lines = 192 lines
.rb_blt_st:
        move.w  #16, BLT_YCOUNT(a4)
        move.b  #$c0, BLT_LINE_NUM(a4)
        dbra    d3, .rb_blt_st
        addq.l  #2, a0
        addq.l  #2, a1
        dbra    d2, .rb_blt_pl
        bsr.w   dcache_flush_030
        rts

.rb_copy_aligned:
        tst.b   has_blitter
        beq.s   .rb_al_cpu
        ; Falcon 030: Hardware Blitter unshifted copy (32 chunks x 6 lines, <=0.48 ms HOG)
        lea     BLT_BASE.w, a4
        move.w  #2, BLT_SRC_XINC(a4)
        move.w  #10, BLT_SRC_YINC(a4)   ; 168 - 79*2 = 10
        move.w  #2, BLT_DST_XINC(a4)
        move.w  #2, BLT_DST_YINC(a4)    ; 160 - 79*2 = 2
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #80, BLT_XCOUNT(a4)
        move.w  #$0203, BLT_HOP(a4)
        clr.b   BLT_SKEW(a4)
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        moveq   #31, d3
.rb_al_blt:
        move.w  #6, BLT_YCOUNT(a4)
        move.b  #$c0, BLT_LINE_NUM(a4)
        dbra    d3, .rb_al_blt
        bsr.w   dcache_flush_030
        rts
.rb_al_cpu:
        ; Aligned fine_x == 0: 192 lines x 160 B using 32-bit movem.l burst (d3 = line counter, NOT clobbered!)
        move.w  #191, d3
.rb_al_ln:
        movem.l (a0)+, d0-d2/d4-d7/a2-a4
        movem.l d0-d2/d4-d7/a2-a4, (a1)
        movem.l (a0)+, d0-d2/d4-d7/a2-a4
        movem.l d0-d2/d4-d7/a2-a4, 40(a1)
        movem.l (a0)+, d0-d2/d4-d7/a2-a4
        movem.l d0-d2/d4-d7/a2-a4, 80(a1)
        movem.l (a0)+, d0-d2/d4-d7/a2-a4
        movem.l d0-d2/d4-d7/a2-a4, 120(a1)
        lea     160(a1), a1
        addq.l  #8, a0                  ; skip 21st tile (168 B stride)
        dbra    d3, .rb_al_ln
        rts

.rb_cpu_shift:
        ; TT030 fast 32-bit sliding-window shifter:
        ; Reads each tile-col ONCE (2 longs), writes 2 longs/col, fits in 256 B I-cache!
        move.w  #191, d6
.rb_cs_ln:
        move.l  (a0)+, d0               ; col 0: (p0, p1)
        move.l  (a0)+, d1               ; col 0: (p2, p3)
        moveq   #19, d5                 ; 20 tile columns
.rb_cs_col:
        move.l  (a0)+, d2               ; next: (np0, np1)
        move.l  (a0)+, d3               ; next: (np2, np3)
        ; Planes 0 & 1
        move.w  d0, d4                  ; p1
        swap    d4
        move.w  d2, d4                  ; (p1, np1)
        lsl.l   d7, d4
        swap    d4                      ; d4.lo = sh_p1
        move.l  d2, a2                  ; save (np0, np1)
        swap    d2                      ; d2.lo = np0
        move.w  d2, d0                  ; (p0, np0)
        lsl.l   d7, d0
        move.w  d4, d0                  ; (sh_p0, sh_p1)
        move.l  d0, (a1)+
        move.l  a2, d0                  ; carry (np0, np1) -> next col d0
        ; Planes 2 & 3
        move.w  d1, d4                  ; p3
        swap    d4
        move.w  d3, d4                  ; (p3, np3)
        lsl.l   d7, d4
        swap    d4                      ; d4.lo = sh_p3
        move.l  d3, a2                  ; save (np2, np3)
        swap    d3                      ; d3.lo = np2
        move.w  d3, d1                  ; (p2, np2)
        lsl.l   d7, d1
        move.w  d4, d1                  ; (sh_p2, sh_p3)
        move.l  d1, (a1)+
        move.l  a2, d1                  ; carry (np2, np3) -> next col d1
        dbra    d5, .rb_cs_col
        dbra    d6, .rb_cs_ln
        rts

; --- Step 2: Clipped, interpolated sprites onto cur_lin_back (160 B/line) ---
; d7 = 1 (interpolated against spr_prev), 0 (exact)
render_lin50_sprites:
        move.w  spr_curr_cnt(pc), d6
        beq.w   .rls_done
        lea     spr_curr(pc), a6
        moveq   #0, d5
.rls_lp:
        move.w  (a6)+, d2               ; sprite id
        move.w  (a6)+, d0               ; world_x
        move.w  (a6)+, d1               ; world_y
        addq.l  #2, a6
        tst.w   d7
        beq.s   .rls_draw
        movem.l d5-d7/a6, -(a7)
        bsr.s   find_prev_and_interp
        movem.l (a7)+, d5-d7/a6
.rls_draw:
        movem.l d5-d7/a6, -(a7)
        bsr.s   draw_sprite_lin160
        movem.l (a7)+, d5-d7/a6
        addq.w  #1, d5
        cmp.w   d6, d5
        blt.s   .rls_lp
.rls_done:
        rts

find_prev_and_interp:
        move.w  spr_prev_cnt(pc), d7
        beq.s   .fpi_ret
        cmp.w   d7, d5
        bge.s   .fpi_scan
        lea     spr_prev(pc), a0
        move.w  d5, d3
        lsl.w   #3, d3
        adda.w  d3, a0
        bsr.s   .fpi_chk
        beq.s   .fpi_found
.fpi_scan:
        lea     spr_prev(pc), a0
        subq.w  #1, d7
.fpi_slp:
        bsr.s   .fpi_chk
        beq.s   .fpi_found
        addq.l  #8, a0
        dbra    d7, .fpi_slp
.fpi_ret:
        rts
.fpi_found:
        add.w   2(a0), d0
        asr.w   #1, d0
        add.w   4(a0), d1
        asr.w   #1, d1
        rts
.fpi_chk:
        move.w  (a0), d3
        cmp.w   #$50, d3
        slt.b   d3
        cmp.w   #$50, d2
        slt.b   d4
        cmp.b   d3, d4
        bne.s   .fpi_no
        move.w  d0, d3
        sub.w   2(a0), d3
        bpl.s   .fpi_dxp
        neg.w   d3
.fpi_dxp:
        cmp.w   #24, d3
        bgt.s   .fpi_no
        move.w  d1, d3
        sub.w   4(a0), d3
        bpl.s   .fpi_dyp
        neg.w   d3
.fpi_dyp:
        cmp.w   #24, d3
        bgt.s   .fpi_no
        moveq   #0, d3
        rts
.fpi_no:
        moveq   #1, d3
        rts

; Draw one clipped sprite (d2=id, d0=world_x, d1=world_y) onto cur_lin_back
draw_sprite_lin160:
        sub.w   cam_x(pc), d0           ; sx = world_x - cam_x
        sub.w   cam_y(pc), d1           ; sy = world_y - cam_y
        cmp.w   #$50, d2
        bge.s   .dsl_spr32

        ; --- SPR_16 (16x16, 160 B/sprite, 10 B/row) ---
        cmp.w   #-15, d0
        blt.w   .dsl_ret
        cmp.w   #320, d0
        bge.w   .dsl_ret
        mulu.w  #160, d2
        move.l  ptr_spr16_ptr(pc), a0
        move.l  (a0), a0
        adda.l  d2, a0
        moveq   #16, d2                 ; height
        tst.w   d1
        bpl.s   .s16_yok
        neg.w   d1
        sub.w   d1, d2
        ble.w   .dsl_ret
        mulu.w  #10, d1
        adda.w  d1, a0
        moveq   #0, d1
        bra.s   .s16_yb
.s16_yok:
        cmp.w   #192, d1
        bge.w   .dsl_ret
        move.w  d1, d3
        add.w   d2, d3
        subi.w  #192, d3
        ble.s   .s16_yb
        sub.w   d3, d2
.s16_yb:
        move.l  cur_lin_back(pc), a1
        mulu.w  #160, d1
        adda.w  d1, a1                  ; a1 = dst line start (x=0)
        moveq   #10, d7                 ; src row stride = 10 B
        bra.w   draw_16span_col

.dsl_spr32:
        ; --- SPR_32 (32x31, row offset table at base + (id-$50)*64) ---
        cmp.w   #-31, d0
        blt.w   .dsl_ret
        cmp.w   #320, d0
        bge.w   .dsl_ret
        subi.w  #$50, d2
        lsl.w   #6, d2
        move.l  ptr_spr32_ptr_loc(pc), a3
        move.l  (a3), a3
        lea     (a3, d2.w), a2          ; row offset table
        moveq   #31, d2                 ; height
        tst.w   d1
        bpl.s   .s32_yok
        neg.w   d1
        sub.w   d1, d2
        ble.w   .dsl_ret
        add.w   d1, d1
        adda.w  d1, a2
        moveq   #0, d1
        bra.s   .s32_yb
.s32_yok:
        cmp.w   #192, d1
        bge.w   .dsl_ret
        move.w  d1, d3
        add.w   d2, d3
        subi.w  #192, d3
        ble.s   .s32_yb
        sub.w   d3, d2
.s32_yb:
        move.l  cur_lin_back(pc), a1
        mulu.w  #160, d1
        adda.w  d1, a1
        move.w  d0, d3
        andi.w  #$f, d3                 ; skew (0..15)
        asr.w   #4, d0                  ; left col (-2..19)
        subq.w  #1, d2                  ; dbra count
.s32_row:
        moveq   #0, d4
        move.w  (a2)+, d4
        beq.s   .s32_next
        lea     (a3, d4.l), a0          ; left 16px chunk at a0, right at a0+10
        ; Left chunk at col = d0
        cmp.w   #-1, d0
        blt.s   .s32_right
        cmp.w   #19, d0
        bgt.s   .s32_next
        movem.l d0/a0/a1, -(a7)
        bsr.s   blit_one_16px_row
        movem.l (a7)+, d0/a0/a1
.s32_right:
        ; Right chunk at col = d0 + 1
        addq.w  #1, d0
        cmp.w   #-1, d0
        blt.s   .s32_rback
        cmp.w   #19, d0
        bgt.s   .s32_rback
        lea     10(a0), a0
        movem.l d0/a1, -(a7)
        bsr.s   blit_one_16px_row
        movem.l (a7)+, d0/a1
.s32_rback:
        subq.w  #1, d0
.s32_next:
        lea     160(a1), a1
        dbra    d2, .s32_row
.dsl_ret:
        rts

; Draw d2 rows of a single 16px-wide masked span (a0=src, d7=src_stride, a1=screen row, d0=sx)
draw_16span_col:
        move.w  d0, d3
        andi.w  #$f, d3
        asr.w   #4, d0
        subq.w  #1, d2
.d16_lp:
        movem.l d0/a0/a1, -(a7)
        bsr.s   blit_one_16px_row
        movem.l (a7)+, d0/a0/a1
        adda.w  d7, a0
        lea     160(a1), a1
        dbra    d2, .d16_lp
        rts

; Blit 1 row of a 16px masked chunk (a0=10B [mask,p0,p1,p2,p3], a1=screen row x=0,
;                                     d0=col [-1..19], d3=skew [0..15])
blit_one_16px_row:
        move.w  d0, d4
        lsl.w   #3, d4
        adda.w  d4, a1                  ; dst = a1 + col*8 (valid only if col >= 0)
        tst.w   d3
        bne.s   .b16_shift
        ; Unshifted: skip if col < 0 or col > 19
        tst.w   d0
        bmi.s   .b16_ret
        cmp.w   #19, d0
        bgt.s   .b16_ret
        move.w  (a0)+, d4
        beq.s   .b16_opaque
        cmp.w   #$ffff, d4
        beq.s   .b16_ret
        and.w   d4, (a1)
        and.w   d4, 2(a1)
        and.w   d4, 4(a1)
        and.w   d4, 6(a1)
        move.l  (a0)+, d5
        or.l    d5, (a1)+
        move.l  (a0)+, d5
        or.l    d5, (a1)
        rts
.b16_opaque:
        move.l  (a0)+, (a1)+
        move.l  (a0)+, (a1)
.b16_ret:
        rts

.b16_shift:
        ; Build shifted mask: 1 = keep bg, 0 = draw sprite
        move.w  (a0)+, d4
        cmp.w   #$ffff, d4
        beq.s   .b16_ret
        not.w   d4
        swap    d4
        clr.w   d4
        lsr.l   d3, d4
        not.l   d4                      ; d4.hi = left_mask, d4.lo = right_mask
        tst.w   d0
        bmi.w   .b16_only_r
        cmp.w   #19, d0
        beq.w   .b16_only_l
        ; Both left (col) and right (col+1) visible
        swap    d4                      ; d4.lo = left_mask, d4.hi = right_mask
        and.w   d4, (a1)
        and.w   d4, 2(a1)
        and.w   d4, 4(a1)
        and.w   d4, 6(a1)
        swap    d4                      ; d4.lo = right_mask
        and.w   d4, 8(a1)
        and.w   d4, 10(a1)
        and.w   d4, 12(a1)
        and.w   d4, 14(a1)
        rept    4
        moveq   #0, d5
        move.w  (a0)+, d5
        swap    d5
        lsr.l   d3, d5
        or.w    d5, 8(a1)
        swap    d5
        or.w    d5, (a1)+
        endr
        rts
.b16_only_l:
        swap    d4                      ; d4.lo = left_mask
        and.w   d4, (a1)
        and.w   d4, 2(a1)
        and.w   d4, 4(a1)
        and.w   d4, 6(a1)
        rept    4
        move.w  (a0)+, d5
        lsr.w   d3, d5
        or.w    d5, (a1)+
        endr
        rts
.b16_only_r:
        ; col == -1: draw right half into col 0 (a1 + 8)
        addq.l  #8, a1
        and.w   d4, (a1)
        and.w   d4, 2(a1)
        and.w   d4, 4(a1)
        and.w   d4, 6(a1)
        rept    4
        moveq   #0, d5
        move.w  (a0)+, d5
        swap    d5
        lsr.l   d3, d5
        or.w    d5, (a1)+
        endr
        rts

; ============================================================================
; render_lin50_sprites_v256 — Direct 8-plane sprite drawer into cur_v256_back
;   (320 B/line, 16 B/col, writes planes 0..3 and clears plane 5 so sprites
;    render cleanly in Bank 0 over the cavern depth gradient!)
; d7 = 1 (interpolated against spr_prev), 0 (exact)
; ============================================================================
render_lin50_sprites_v256:
        move.w  spr_curr_cnt(pc), d6
        beq.w   .rls2_done
        lea     spr_curr(pc), a6
        moveq   #0, d5
.rls2_lp:
        move.w  (a6)+, d2               ; sprite id
        move.w  (a6)+, d0               ; world_x
        move.w  (a6)+, d1               ; world_y
        addq.l  #2, a6
        tst.w   d7
        beq.s   .rls2_draw
        movem.l d5-d7/a6, -(a7)
        bsr.w   find_prev_and_interp
        movem.l (a7)+, d5-d7/a6
.rls2_draw:
        movem.l d5-d7/a6, -(a7)
        bsr.s   draw_sprite_v256
        movem.l (a7)+, d5-d7/a6
        addq.w  #1, d5
        cmp.w   d6, d5
        blt.s   .rls2_lp
.rls2_done:
        rts

draw_sprite_v256:
        sub.w   cam_x(pc), d0
        sub.w   cam_y(pc), d1
        cmp.w   #$50, d2
        bge.s   .dv_spr32

        ; --- SPR_16 (16x16, 160 B/sprite, 10 B/row) ---
        cmp.w   #-15, d0
        blt.w   .dv_ret
        cmp.w   #320, d0
        bge.w   .dv_ret
        mulu.w  #160, d2
        move.l  ptr_spr16_ptr(pc), a0
        move.l  (a0), a0
        adda.l  d2, a0
        moveq   #16, d2
        tst.w   d1
        bpl.s   .dv16_yok
        neg.w   d1
        sub.w   d1, d2
        ble.w   .dv_ret
        mulu.w  #10, d1
        adda.w  d1, a0
        moveq   #0, d1
        bra.s   .dv16_yb
.dv16_yok:
        cmp.w   #192, d1
        bge.w   .dv_ret
        move.w  d1, d3
        add.w   d2, d3
        subi.w  #192, d3
        ble.s   .dv16_yb
        sub.w   d3, d2
.dv16_yb:
        move.l  cur_v256_back(pc), a1
        mulu.w  #320, d1
        adda.l  d1, a1                  ; unsigned 32-bit! (191*320 = 61,120 > 32KB!)
        move.w  d0, d3
        andi.w  #$f, d3
        asr.w   #4, d0
        subq.w  #1, d2
.dv16_lp:
        movem.l d0/a0/a1, -(a7)
        bsr.w   blit_one_16px_row_v256
        movem.l (a7)+, d0/a0/a1
        lea     10(a0), a0
        lea     320(a1), a1
        dbra    d2, .dv16_lp
        rts

.dv_spr32:
        ; --- SPR_32 (32x31, row offset table at base + (id-$50)*64) ---
        cmp.w   #-31, d0
        blt.w   .dv_ret
        cmp.w   #320, d0
        bge.w   .dv_ret
        subi.w  #$50, d2
        lsl.w   #6, d2
        move.l  ptr_spr32_ptr_loc(pc), a3
        move.l  (a3), a3
        lea     (a3, d2.w), a2
        moveq   #31, d2
        tst.w   d1
        bpl.s   .dv32_yok
        neg.w   d1
        sub.w   d1, d2
        ble.w   .dv_ret
        add.w   d1, d1
        adda.w  d1, a2
        moveq   #0, d1
        bra.s   .dv32_yb
.dv32_yok:
        cmp.w   #192, d1
        bge.w   .dv_ret
        move.w  d1, d3
        add.w   d2, d3
        subi.w  #192, d3
        ble.s   .dv32_yb
        sub.w   d3, d2
.dv32_yb:
        move.l  cur_v256_back(pc), a1
        mulu.w  #320, d1
        adda.l  d1, a1                  ; unsigned 32-bit!
        move.w  d0, d3
        andi.w  #$f, d3
        asr.w   #4, d0
        subq.w  #1, d2
.dv32_row:
        moveq   #0, d4
        move.w  (a2)+, d4
        beq.s   .dv32_next
        lea     (a3, d4.l), a0
        cmp.w   #-1, d0
        blt.s   .dv32_right
        cmp.w   #19, d0
        bgt.s   .dv32_next
        movem.l d0/a0/a1, -(a7)
        bsr.w   blit_one_16px_row_v256
        movem.l (a7)+, d0/a0/a1
.dv32_right:
        addq.w  #1, d0
        cmp.w   #-1, d0
        blt.s   .dv32_rback
        cmp.w   #19, d0
        bgt.s   .dv32_rback
        lea     10(a0), a0
        movem.l d0/a1, -(a7)
        bsr.w   blit_one_16px_row_v256
        movem.l (a7)+, d0/a1
.dv32_rback:
        subq.w  #1, d0
.dv32_next:
        lea     320(a1), a1
        dbra    d2, .dv32_row
.dv_ret:
        rts

; Blit 1 row of a 16px masked chunk straight into 8-plane v256_back (16 B/col)
; Clears plane 5 (+10 / +26) on sprite pixels so Bank 0 renders over gradient!
blit_one_16px_row_v256:
        move.w  d0, d4
        lsl.w   #4, d4                  ; col * 16 bytes
        adda.w  d4, a1
        tst.w   d3
        bne.s   .bv_shift
        tst.w   d0
        bmi.s   .bv_ret
        cmp.w   #19, d0
        bgt.s   .bv_ret
        move.w  (a0)+, d4
        beq.s   .bv_opaque
        cmp.w   #$ffff, d4
        beq.s   .bv_ret
        and.w   d4, (a1)
        and.w   d4, 2(a1)
        and.w   d4, 4(a1)
        and.w   d4, 6(a1)
        and.w   d4, 10(a1)              ; clear p5 (air/gradient bit!)
        and.w   d4, 14(a1)              ; clear p7 (bottom-half 32-step bank bit!)
        move.l  (a0)+, d5
        or.l    d5, (a1)+
        move.l  (a0)+, d5
        or.l    d5, (a1)
        rts
.bv_opaque:
        move.l  (a0)+, (a1)+
        move.l  (a0)+, (a1)
        clr.w   6(a1)                   ; a1 is at +4, so +6 = +10 (p5!)
        clr.w   10(a1)                  ; +10 = +14 (p7!)
.bv_ret:
        rts

.bv_shift:
        move.w  (a0)+, d4
        cmp.w   #$ffff, d4
        beq.s   .bv_ret
        not.w   d4
        swap    d4
        clr.w   d4
        lsr.l   d3, d4
        not.l   d4                      ; d4.hi = left_mask, d4.lo = right_mask
        tst.w   d0
        bmi.w   .bv_only_r
        cmp.w   #19, d0
        beq.w   .bv_only_l
        ; Both left (col) and right (col+1 at +16)
        swap    d4
        and.w   d4, (a1)
        and.w   d4, 2(a1)
        and.w   d4, 4(a1)
        and.w   d4, 6(a1)
        and.w   d4, 10(a1)              ; clear left p5
        and.w   d4, 14(a1)              ; clear left p7
        swap    d4
        and.w   d4, 16(a1)
        and.w   d4, 18(a1)
        and.w   d4, 20(a1)
        and.w   d4, 22(a1)
        and.w   d4, 26(a1)              ; clear right p5
        and.w   d4, 30(a1)              ; clear right p7
        rept    4
        moveq   #0, d5
        move.w  (a0)+, d5
        swap    d5
        lsr.l   d3, d5
        or.w    d5, 16(a1)
        swap    d5
        or.w    d5, (a1)+
        endr
        rts
.bv_only_l:
        swap    d4
        and.w   d4, (a1)
        and.w   d4, 2(a1)
        and.w   d4, 4(a1)
        and.w   d4, 6(a1)
        and.w   d4, 10(a1)              ; clear left p5
        and.w   d4, 14(a1)              ; clear left p7
        rept    4
        move.w  (a0)+, d5
        lsr.w   d3, d5
        or.w    d5, (a1)+
        endr
        rts
.bv_only_r:
        lea     16(a1), a1
        and.w   d4, (a1)
        and.w   d4, 2(a1)
        and.w   d4, 4(a1)
        and.w   d4, 6(a1)
        and.w   d4, 10(a1)              ; clear right p5
        and.w   d4, 14(a1)              ; clear right p7
        rept    4
        moveq   #0, d5
        move.w  (a0)+, d5
        swap    d5
        lsr.l   d3, d5
        or.w    d5, (a1)+
        endr
        rts

; --- Step 3: Translucent 1-plane water overlay on planes 2 & 3 (clipped 0..191) ---
render_lin50_water:
        move.l  ptr_water_active(pc), a0
        tst.w   (a0)
        beq.w   .rw_done
        move.l  ptr_water_map(pc), a0
        move.l  (a0), a6
        move.w  cur_cy(pc), d0
        lsl.w   #7, d0
        add.w   cur_cx(pc), d0
        adda.w  d0, a6

        move.l  ptr_wblocks_ptr(pc), a0
        move.l  (a0), a4
        move.l  ptr_water_tog(pc), a0
        tst.w   (a0)
        bne.s   .rw_f0
        lea     $540(a4), a4
.rw_f0:
        move.l  cur_lin_back(pc), a1
        addq.l  #4, a1                  ; planes 2 & 3
        move.w  cur_fine_x(pc), d7
        move.w  cur_fine_y(pc), d6
        moveq   #16, d5
        sub.w   d6, d5                  ; h_top (1..16)
        move.w  d6, d2
        add.w   d2, d2                  ; src_y_off = fine_y * 2
        bsr.s   .rw_row
        move.w  d5, d0
        mulu.w  #160, d0
        adda.w  d0, a1
        lea     $6b(a6), a6

        moveq   #0, d2
        moveq   #16, d5
        moveq   #10, d3                 ; 11 middle rows
.rw_mid:
        bsr.s   .rw_row
        lea     2560(a1), a1
        lea     $6b(a6), a6
        dbra    d3, .rw_mid

        tst.w   d6
        beq.s   .rw_done
        move.w  d6, d5
        bsr.s   .rw_row
.rw_done:
        rts

.rw_row:
        movem.l d3-d6/a1, -(a7)
        moveq   #0, d4                  ; col 0..20
.rw_col:
        moveq   #0, d0
        move.b  (a6)+, d0
        beq.w   .rw_nc
        tst.w   d7
        bne.s   .rw_sh
        cmp.w   #20, d4
        beq.w   .rw_nc
        lsl.w   #5, d0
        lea     (a4, d0.w), a0
        adda.w  d2, a0
        move.l  a1, a5
        move.w  d5, d1
        subq.w  #1, d1
.rw_u_lp:
        move.w  (a0)+, d0
        or.w    d0, (a5)
        or.w    d0, 2(a5)
        lea     160(a5), a5
        dbra    d1, .rw_u_lp
        bra.s   .rw_nc
.rw_sh:
        lsl.w   #5, d0
        lea     (a4, d0.w), a0
        adda.w  d2, a0
        move.l  a1, a5
        move.w  d5, d1
        subq.w  #1, d1
        tst.w   d4
        beq.s   .rw_c0
        cmp.w   #20, d4
        beq.s   .rw_c20
.rw_mid_lp:
        moveq   #0, d0
        move.w  (a0)+, d0
        lsl.l   d7, d0
        or.w    d0, (a5)
        or.w    d0, 2(a5)
        swap    d0
        or.w    d0, -8(a5)
        or.w    d0, -6(a5)
        lea     160(a5), a5
        dbra    d1, .rw_mid_lp
        bra.s   .rw_nc
.rw_c0:
        move.w  (a0)+, d0
        lsl.w   d7, d0
        or.w    d0, (a5)
        or.w    d0, 2(a5)
        lea     160(a5), a5
        dbra    d1, .rw_c0
        bra.s   .rw_nc
.rw_c20:
        moveq   #0, d0
        move.w  (a0)+, d0
        lsl.l   d7, d0
        swap    d0
        or.w    d0, -8(a5)
        or.w    d0, -6(a5)
        lea     160(a5), a5
        dbra    d1, .rw_c20
.rw_nc:
        addq.l  #8, a1
        addq.w  #1, d4
        cmp.w   #21, d4
        blt.w   .rw_col
        movem.l (a7)+, d3-d6/a1
        rts

; --- Step 4: Copy 8-line HUD (1,280 B) from ptr_backbuf+$7800 -> cur_lin_back+$7800 ---
copy_hud_linear:
        move.l  ptr_backbuf(pc), a0
        move.l  (a0), a0
        lea     $7800(a0), a0
        move.l  cur_lin_back(pc), a1
        lea     $7800(a1), a1
        moveq   #31, d0                 ; 32 x 40 B = 1,280 B
.hud_lp:
        movem.l (a0)+, d1-d7/a2-a4
        movem.l d1-d7/a2-a4, (a1)
        lea     40(a1), a1
        dbra    d0, .hud_lp
        rts

; ============================================================================
; Patch Data & State
; ============================================================================
        even
fn_am_mus:      dc.b    "AM_MUS.BIN",0
fn_am_sfx:      dc.b    "AM_SFX.BIN",0
        even
cf_saved_sp:    dc.l    0
last_frame_vbl: dc.l    0
am_mus_buf:     dc.l    0
am_sfx_buf:     dc.l    0
vol_tbl_ptr:    dc.l    0
dma_ring_ptr:   dc.l    0
bg_cache_ptr:   dc.l    0
bg_last_a6:     dc.l    0
bg_last_d1:     dc.l    0
bg_last_d6:     dc.w    0
orig_rez:       dc.w    0
dma_wr_slot:    dc.w    0
bg_valid:       dc.b    0
ikbd_state:     dc.b    0
ikbd_need_resync: dc.b  0
is_tt:          dc.b    0
is_falcon:      dc.b    0
has_blitter:    dc.b    0
has_dma:        dc.b    0
has_lin50:      dc.b    0
lin50_active:   dc.b    0
am_dma_ready:   dc.b    0
am_mode:        dc.b    0
lin_front_idx:  dc.b    0
lin_pending_swap: dc.b  0
cam_valid:      dc.b    0
loading_valid:  dc.b    0
seen_title:     dc.b    0
        even
loading_screen: dc.l    0
loading_palette: ds.w   16
lin_buf0:       dc.l    0
lin_buf1:       dc.l    0
cur_lin_back:   dc.l    0
disp_vbase:     dc.l    0
next_vbase:     dc.l    0
disp_palette:   dc.l    0
next_palette:   dc.l    0
lin_pending_vbl: dc.l   0
lin_logic_vbl:  dc.l    0
lin_25hz_hold:  dc.w    0
audio_50k:      dc.b    0
tog_v256_req:   dc.b    0
tog_50k_req:    dc.b    0
tog_scan_req:   dc.b    0
bg_cache_only:  dc.b    0
        even
cur_slot_frames: dc.w   250
cur_slot_bytes:  dc.w   500
cur_ring_bytes:  dc.w   4000
cur_step_num:    dc.l   9285715

; 1-pole underwater low-pass filter on DMA buffer a4 (cur_slot_frames stereo byte pairs)
apply_dma_underwater_lpf:
        movem.l d0-d4/a0, -(a7)
        move.l  a4, a0
        move.w  cur_slot_frames(pc), d2
        subq.w  #1, d2
        move.w  lpf_l(pc), d3
        move.w  lpf_r(pc), d4
.lpf_lp:
        move.b  (a0), d0
        ext.w   d0
        move.w  d3, d1
        add.w   d3, d1
        add.w   d3, d1                  ; lpf_l * 3
        add.w   d0, d1
        asr.w   #2, d1                  ; / 4
        move.w  d1, d3
        move.b  d1, (a0)+
        move.b  (a0), d0
        ext.w   d0
        move.w  d4, d1
        add.w   d4, d1
        add.w   d4, d1                  ; lpf_r * 3
        add.w   d0, d1
        asr.w   #2, d1
        move.w  d1, d4
        move.b  d1, (a0)+
        dbra    d2, .lpf_lp
        move.w  d3, lpf_l
        move.w  d4, lpf_r
        movem.l (a7)+, d0-d4/a0
        rts

; Falcon 030 Jaguar Joypad Port A poll ($ffff9200/$ffff9202) — never called on TT030!
poll_jagpad_falcon:
        movem.l d0-d3/a0, -(a7)
        moveq   #0, d2                  ; d2 = jag_joy_byte
        ; Row 0: $fffe -> D-pad (b8=Up,b9=Dn,b10=Lt,b11=Rt) + Pause (b0) + Fire A (b1)
        move.w  #$fffe, $ffff9202.w
        move.w  $ffff9202.w, d0
        move.w  $ffff9200.w, d1
        not.w   d0
        lsr.w   #8, d0
        andi.w  #$0f, d0
        move.b  d0, d2
        moveq   #0, d3                  ; d3 = special buttons (b0=Pause,b1=Opt,b2=*,b3=9)
        btst    #0, d1
        bne.s   .pjf_na
        bset    #0, d3                  ; Pause
.pjf_na: btst   #1, d1
        bne.s   .pjf_r1
        bset    #7, d2                  ; Fire A
.pjf_r1:
        ; Row 1: $fffd -> Fire B (b1 of $9200) + '*' (b11 of $9202)
        move.w  #$fffd, $ffff9202.w
        move.w  $ffff9200.w, d1
        move.w  $ffff9202.w, d0
        btst    #1, d1
        bne.s   .pjf_ns
        bset    #7, d2                  ; Fire B
.pjf_ns: btst   #11, d0
        bne.s   .pjf_r2
        bset    #2, d3                  ; '*' -> Restart
.pjf_r2:
        ; Row 2: $fffb -> Fire C (b1 of $9200)
        move.w  #$fffb, $ffff9202.w
        move.w  $ffff9200.w, d1
        btst    #1, d1
        bne.s   .pjf_r3
        bset    #7, d2                  ; Fire C
.pjf_r3:
        ; Row 3: $fff7 -> Option (b1 of $9200) + '9' (b10 of $9202)
        move.w  #$fff7, $ffff9202.w
        move.w  $ffff9200.w, d1
        move.w  $ffff9202.w, d0
        btst    #1, d1
        bne.s   .pjf_n9
        bset    #1, d3                  ; Option -> F8
.pjf_n9: btst   #10, d0
        bne.s   .pjf_done
        bset    #3, d3                  ; '9' -> F9
.pjf_done:
        move.w  #$ffff, $ffff9202.w
        move.b  d2, jag_joy_byte
        or.b    ikbd_joy1_byte(pc), d2
        move.l  ptr_joy_byte(pc), a0
        move.b  d2, (a0)
        ; Rising-edge special buttons
        move.b  jag_prev_special(pc), d0
        move.b  d3, jag_prev_special
        not.b   d0
        and.b   d0, d3
        beq.s   .pjf_ret
        btst    #0, d3
        beq.s   .pjf_npo
        move.b  #$19, d0                ; P = Pause
        move.l  ptr_orig_kbd_key(pc), a0
        jsr     (a0)
.pjf_npo: btst  #1, d3
        beq.s   .pjf_nopt
        st.b    tog_v256_req
.pjf_nopt: btst #2, d3
        beq.s   .pjf_nr
        move.b  #$13, d0                ; R = Restart life
        move.l  ptr_orig_kbd_key(pc), a0
        jsr     (a0)
.pjf_nr: btst   #3, d3
        beq.s   .pjf_ret
        st.b    tog_50k_req
.pjf_ret:
        movem.l (a7)+, d0-d3/a0
        rts

underwater_audio: dc.b  0
ikbd_joy1_byte:   dc.b  0
jag_joy_byte:     dc.b  0
jag_prev_special: dc.b  0
has_dsp:          dc.b  0
dsp_audio_active: dc.b  0
lpf_l:            dc.w  0
lpf_r:            dc.w  0
fn_am_dsp:        dc.b  "AM_DSP.BIN",0
        even
dsp_tmp_buf:      ds.b  1536

; ----------------------------------------------------------------------------
; Falcon 030 Motorola DSP 56001 49,170 Hz 16-bit Stereo Audio Driver
; ----------------------------------------------------------------------------
am_dsp_init:
        movem.l d0-d3/a0-a2, -(a7)
        clr.b   has_dsp
        clr.b   dsp_audio_active
        ; Open AM_DSP.BIN
        clr.w   -(a7)
        pea     fn_am_dsp(pc)
        move.w  #$3d, -(a7)             ; Fopen
        trap    #1
        addq.l  #8, a7
        tst.l   d0
        bmi.w   .adi_ret
        move.w  d0, d3
        pea     dsp_tmp_buf(pc)
        move.l  #1536, -(a7)
        move.w  d3, -(a7)
        move.w  #$3f, -(a7)             ; Fread
        trap    #1
        lea     12(a7), a7
        move.l  d0, d2
        move.w  d3, -(a7)
        move.w  #$3e, -(a7)             ; Fclose
        trap    #1
        addq.l  #4, a7
        cmp.l   #192, d2
        blt.w   .adi_ret
        divu.w  #3, d2
        and.l   #$0000ffff, d2          ; d2 = DSP word count (512)
        ; Load & execute at P:$0000 via TOS 4.02 XBIOS Dsp_ExecBoot(buf, n_words, ability=1)
        move.w  #1, -(a7)
        move.l  d2, -(a7)
        pea     dsp_tmp_buf(pc)
        move.w  #110, -(a7)
        trap    #14
        lea     12(a7), a7
        ; Bounded wait for DSP boot handshake "F03" ($00463033)
        move.w  #65000, d3
.adi_wait:
        btst.b  #0, $ffffa202.w         ; RXDF
        bne.s   .adi_got
        dbra    d3, .adi_wait
        bra.s   .adi_ret                ; --dsp none or no response -> fallback to DMA
.adi_got:
        move.l  $ffffa204.w, d0
        and.l   #$00ffffff, d0
        cmp.l   #$00463033, d0
        bne.s   .adi_ret
        ; Handshake OK! Enable Falcon DSP 56001 49,170 Hz 16-bit stereo!
        st.b    has_dsp
        st.b    dsp_audio_active
        bset.b  #2, diag_flags+2        ; bit 10 ($0400) = DSP 56001 active
        move.l  #49170, diag_audio_rate
        move.l  #4726925, cur_step_num  ; (3546895 << 16) / 49170
        bsr.s   dsp_route_crossbar_on
.adi_ret:
        movem.l (a7)+, d0-d3/a0-a2
        rts

dsp_route_crossbar_on:
        clr.b   DMA_CTRL.w
        move.w  #$0090, $ffff8930.w     ; DSP XMIT -> Matrix
        move.w  #$2000, $ffff8932.w     ; Matrix -> DAC
        clr.b   $ffff8934.w
        move.b  #$01, $ffff8935.w       ; 49,170 Hz internal clock
        clr.w   $ffff8920.w
        move.b  #$40, $ffff8921.w       ; 16-bit stereo
        clr.b   $ffff8936.w
        move.b  #$03, $ffff8937.w
        clr.w   $ffff893a.w
        rts

; Bounded Host TX helper: sends d0.l (24-bit) to $ffffa204.w (Z=1 ok, Z=0 timeout)
dsp_tx:
        move.w  #16383, d6
.dtx_w: btst.b  #1, $ffffa202.w         ; TXDE
        bne.s   .dtx_go
        dbra    d6, .dtx_w
        moveq   #1, d6                  ; timeout (Z=0)
        rts
.dtx_go:
        move.l  d0, $ffffa204.w
        moveq   #0, d6                  ; OK (Z=1)
        rts

; Bounded Host RX helper: reads 24-bit word into d0.l (Z=1 ok, Z=0 timeout)
dsp_rx:
        move.w  #16383, d6
.drx_w: btst.b  #0, $ffffa202.w         ; RXDF
        bne.s   .drx_go
        dbra    d6, .drx_w
        moveq   #1, d6
        rts
.drx_go:
        move.l  $ffffa204.w, d0
        and.l   #$00ffffff, d0
        moveq   #0, d6
        rts

; VBL DSP 56001 Feed — up to 3 x 492-frame (10 ms) slots per VBL
vbl_dsp_audio:
        moveq   #2, d7                  ; max 3 slots
.vda_sl:
        ; Drain up to 4 stale RXDF words before sending Cmd 1
        moveq   #3, d6
.vda_drain:
        btst.b  #0, $ffffa202.w
        beq.s   .vda_drained
        tst.l   $ffffa204.w
        dbra    d6, .vda_drain
.vda_drained:
        moveq   #1, d0                  ; Cmd 1: Query free space
        bsr.s   dsp_tx
        bne.w   .vda_done
        bsr.s   dsp_rx
        bne.w   .vda_done
        tst.l   d0
        beq.w   .vda_done               ; ring full -> wait next VBL

        tst.b   am_mode
        beq.s   .vda_notk
        move.w  d7, -(a7)
        bsr.w   run_am_tick
        move.w  (a7)+, d7
.vda_notk:
        moveq   #2, d0                  ; Cmd 2: Mix one 492-frame stereo slot
        bsr.w   dsp_tx
        bne.w   .vda_done
        move.l  #$007fffff, d0          ; dry bypass
        tst.b   underwater_audio
        beq.s   .vda_al
        move.l  #$00080000, d0          ; ~500 Hz underwater muffle!
.vda_al:
        bsr.w   dsp_tx
        bne.w   .vda_done

        lea     vch_table(pc), a1
        moveq   #0, d5                  ; channel index 0..3
.vda_ch:
        tst.b   am_mode
        beq.w   .vda_skip
        tst.b   VCH_ACTIVE(a1)
        beq.w   .vda_skip
        move.w  VCH_VOL(a1), d1
        beq.w   .vda_skip
        cmp.w   #64, d1
        ble.s   .vda_vok
        moveq   #64, d1
.vda_vok:
        moveq   #1, d0                  ; channel active
        bsr.w   dsp_tx
        bne.w   .vda_done

        ; Compute stereo gains (vol_l, vol_r) — keep 4-ch sum <= 0.49 so A->X0 never saturates
        cmp.b   #2, am_mode
        bne.s   .vda_mus_pan
        move.w  d1, d0
        mulu.w  #36000, d0              ; SFX center
        move.l  d0, d2
        bra.s   .vda_send_v
.vda_mus_pan:
        move.w  d1, d0
        mulu.w  #48000, d0              ; primary ear
        move.w  d1, d2
        mulu.w  #16000, d2              ; 33% crossfeed
        cmp.w   #1, d5
        beq.s   .vda_swap_p
        cmp.w   #2, d5
        bne.s   .vda_send_v
.vda_swap_p:
        exg     d0, d2
.vda_send_v:
        bsr.w   dsp_tx                  ; vol_l
        bne.w   .vda_done
        move.l  d2, d0
        bsr.w   dsp_tx                  ; vol_r
        bne.w   .vda_done

        ; Step & frac parameters
        moveq   #0, d0
        move.w  VCH_STEP_INT(a1), d0
        move.w  d0, d2                  ; save step_int
        bsr.w   dsp_tx                  ; step_int
        bne.w   .vda_done
        moveq   #0, d0
        move.w  VCH_STEP_FRAC(a1), d0
        move.w  d0, d3                  ; save step_frac16
        lsl.l   #7, d0                  ; -> 23-bit frac
        bsr.w   dsp_tx                  ; step_frac23
        bne.w   .vda_done
        moveq   #0, d0
        move.w  VCH_POS_FRAC(a1), d0
        moveq   #0, d4
        move.w  d0, d4                  ; save init_frac16 (zero-extended)
        lsl.l   #7, d0                  ; -> 23-bit frac
        bsr.w   dsp_tx                  ; init_frac23
        bne.w   .vda_done

        ; Compute total advance across 492 frames (exact Q16)
        move.w  d2, d0
        mulu.w  #492, d0
        swap    d0
        clr.w   d0                      ; (492 * step_int) << 16
        move.w  d3, d1
        mulu.w  #492, d1                ; 492 * step_frac16
        add.l   d1, d0
        moveq   #0, d1
        move.w  d4, d1
        add.l   d1, d0                  ; + init_frac16
        move.w  d0, VCH_POS_FRAC(a1)    ; save next-slot frac16!
        clr.w   d0
        swap    d0                      ; d0 = n_adv (integer samples advanced)
        moveq   #0, d4
        move.w  d0, d4                  ; save n_adv (zero-extended)
        addq.w  #2, d0                  ; n_src = n_adv + 2 (guard sample for interp)
        cmp.w   #1020, d0
        bls.s   .vda_ns_ok
        move.w  #1020, d0
.vda_ns_ok:
        move.w  d0, d3                  ; save n_src
        moveq   #0, d0
        move.w  d3, d0                  ; ensure clean 24-bit host word
        bsr.w   dsp_tx                  ; send n_src
        bne.w   .vda_done

        ; Stream n_src signed bytes shifted <<16 (handling loop wrap cleanly!)
        move.l  VCH_SAMP_PTR(a1), a0
        move.l  VCH_POS_INT(a1), d2
        move.l  VCH_SAMP_LEN(a1), a2
        move.w  d3, -(a7)
        move.w  d4, -(a7)
        subq.w  #1, d3
.vda_up:
        cmp.l   a2, d2
        blo.s   .vda_in
        move.l  VCH_LOOP_LEN(a1), d1
        cmp.l   #4, d1
        ble.s   .vda_z
        sub.l   a2, d2
        move.l  VCH_LOOP_PTR(a1), a0
        move.l  d1, a2
        cmp.l   a2, d2
        blo.s   .vda_in
        moveq   #0, d2
.vda_in:
        move.b  (a0, d2.l), d0
        ext.w   d0
        ext.l   d0
        lsl.l   #8, d0
        lsl.l   #7, d0                  ; signed 8-bit -> <<15 ([-0.5, +0.496]) so s1-s0 never saturates
        and.l   #$00ffffff, d0
        bra.s   .vda_sb
.vda_z: moveq   #0, d0
.vda_sb:
        bsr.w   dsp_tx
        bne.s   .vda_up_ab
        addq.l  #1, d2
        dbra    d3, .vda_up

        ; Advance VCH_POS_INT by exact n_adv (32-bit zero-extended; O(1) loop wrap!)
        moveq   #0, d4
        move.w  (a7)+, d4               ; n_adv (0..1018)
        addq.w  #2, a7                  ; pop n_src
        move.l  VCH_POS_INT(a1), d2
        add.l   d4, d2
        move.l  VCH_SAMP_LEN(a1), d1
        cmp.l   d1, d2
        blo.s   .vda_sv
        move.l  VCH_LOOP_LEN(a1), d0
        cmp.l   #4, d0
        ble.s   .vda_stp
        sub.l   d1, d2
        move.l  VCH_LOOP_PTR(a1), VCH_SAMP_PTR(a1)
        move.l  d0, VCH_SAMP_LEN(a1)
        cmp.l   d0, d2
        blo.s   .vda_sv
        moveq   #0, d1
        divul.l d0, d1:d2               ; O(1) unsigned remainder -> d1 (NEVER loops!)
        move.l  d1, d2
        bra.s   .vda_sv
.vda_stp:
        clr.b   VCH_ACTIVE(a1)
        bra.s   .vda_next
.vda_sv:
        move.l  d2, VCH_POS_INT(a1)
        bra.s   .vda_next
.vda_up_ab:
        addq.l  #4, a7
        bra.s   .vda_done

.vda_skip:
        moveq   #0, d0
        bsr.w   dsp_tx
        bne.s   .vda_done
.vda_next:
        lea     VCH_SIZE(a1), a1
        addq.w  #1, d5
        cmp.w   #4, d5
        blt.w   .vda_ch

        addq.l  #1, diag_dma_slots
        dbra    d7, .vda_sl
.vda_done:
        rts

; Toggle live audio rate:
;   - Falcon w/ DSP: DSP 49,170 Hz 16-bit <-> DMA 25,033 Hz 8-bit
;   - TT030 / no DSP: DMA 25,033 Hz <-> DMA 50,066 Hz
toggle_audio_rate:
        tst.b   has_dsp
        beq.w   .tar_dma_only
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        not.b   dsp_audio_active
        beq.s   .tar_dsp_off
        ; Switch DMA 25k -> DSP 49k 16-bit
        move.l  #4726925, cur_step_num
        move.l  #49170, diag_audio_rate
        lea     vch_table(pc), a0
        moveq   #3, d0
.tar_d2s:
        move.l  VCH_STEP_INT(a0), d1
        lsr.l   #1, d1
        move.l  d1, VCH_STEP_INT(a0)
        lea     VCH_SIZE(a0), a0
        dbra    d0, .tar_d2s
        bsr.w   dsp_route_crossbar_on
        move.w  (a7)+, sr
        lea     toast_str_dsp_49k(pc), a0
        bra.w   set_toast
.tar_dsp_off:
        ; Switch DSP 49k -> DMA 25k 8-bit
        move.w  #250, cur_slot_frames
        move.w  #500, cur_slot_bytes
        move.w  #4000, cur_ring_bytes
        move.l  #9285715, cur_step_num
        move.l  #25033, diag_audio_rate
        lea     vch_table(pc), a0
        moveq   #3, d0
.tar_s2d:
        move.l  VCH_STEP_INT(a0), d1
        add.l   d1, d1
        move.l  d1, VCH_STEP_INT(a0)
        lea     VCH_SIZE(a0), a0
        dbra    d0, .tar_s2d
        move.w  #$0001, $ffff8930.w
        clr.w   $ffff8932.w
        clr.b   $ffff8935.w
        move.b  #$02, DMA_MODE.w
        move.l  dma_ring_ptr(pc), d0
        bsr.w   set_dma_ring
        move.w  #4, dma_wr_slot
        move.b  #$03, DMA_CTRL.w
        move.w  (a7)+, sr
        lea     toast_str_aud_25k(pc), a0
        bra.w   set_toast

.tar_dma_only:
        tst.b   am_dma_ready
        beq.w   .tar_ret
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        clr.b   DMA_CTRL.w
        not.b   audio_50k
        beq.s   .tar_25k
        ; Switch to 50,066 Hz stereo DMA (exact 2x 25,033 Hz!)
        move.w  #500, cur_slot_frames
        move.w  #1000, cur_slot_bytes
        move.w  #8000, cur_ring_bytes
        move.l  #4642858, cur_step_num
        move.l  #50066, diag_audio_rate
        move.b  #$03, d2
        ; Halve active channel step sizes immediately so live audio stays in tune!
        lea     vch_table(pc), a0
        moveq   #3, d0
.tar_dn:
        move.l  VCH_STEP_INT(a0), d1
        lsr.l   #1, d1
        move.l  d1, VCH_STEP_INT(a0)
        lea     VCH_SIZE(a0), a0
        dbra    d0, .tar_dn
        bra.s   .tar_go
.tar_25k:
        move.w  #250, cur_slot_frames
        move.w  #500, cur_slot_bytes
        move.w  #4000, cur_ring_bytes
        move.l  #9285715, cur_step_num
        move.l  #25033, diag_audio_rate
        move.b  #$02, d2
        ; Double active channel step sizes immediately so live audio stays in tune!
        lea     vch_table(pc), a0
        moveq   #3, d0
.tar_up:
        move.l  VCH_STEP_INT(a0), d1
        add.l   d1, d1
        move.l  d1, VCH_STEP_INT(a0)
        lea     VCH_SIZE(a0), a0
        dbra    d0, .tar_up
.tar_go:
        ; Clear full 8,000 B ring (2,000 longs) and restart DMA cleanly
        move.l  dma_ring_ptr(pc), a0
        move.w  #1999, d0
.tar_clr:
        clr.l   (a0)+
        dbra    d0, .tar_clr
        bsr.w   cache_flush_030
        move.b  d2, DMA_MODE.w
        move.l  dma_ring_ptr(pc), d0
        bsr.w   set_dma_ring
        move.w  #4, dma_wr_slot
        move.b  #$03, DMA_CTRL.w
        move.w  (a7)+, sr
        lea     toast_str_aud_25k(pc), a0
        tst.b   audio_50k
        beq.s   .tar_tst
        lea     toast_str_aud_50k(pc), a0
.tar_tst: bsr.w set_toast
.tar_ret:
        rts
cam_x:          dc.w    0
cam_y:          dc.w    0
cur_cx:         dc.w    0
cur_cy:         dc.w    0
cur_fine_x:     dc.w    0
cur_fine_y:     dc.w    0
prev_px:        dc.w    0
prev_py:        dc.w    0
curr_px:        dc.w    0
curr_py:        dc.w    0
spr_curr_cnt:   dc.w    0
spr_prev_cnt:   dc.w    0
bg_map_copy:    dcb.b   280, 0
vch_table:      dcb.b   4*VCH_SIZE, 0
spr_curr:       dcb.b   MAX_LIN_SPR*8, 0
spr_prev:       dcb.b   MAX_LIN_SPR*8, 0
        even

        include "gfx256.s"

