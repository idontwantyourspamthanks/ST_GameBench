; ============================================================================
; Flood (Bullfrog, 1990) — STE Blitter + 25 Hz Pacer + Amiga Visuals + Full Amiga STE DMA Audio
; Assembled with: vasmm68k_mot -Ftos -m68000 -spaces -o flood_patch.tos flood_patch.s
; Linked into FLO.PRG by tools/build_flood.py (relocatable TOS .PRG).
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
DMA_RING_SLOTS  equ     8               ; 8 x 250 B = 2000 B ring buffer (80ms @ 12517Hz)
DMA_RING_BYTES  equ     2000

; Virtual Paula channel struct (32 bytes per channel, 4 channels = 128 bytes)
VCH_SAMP_PTR    equ     0       ; .l sample start addr
VCH_SAMP_LEN    equ     4       ; .l sample length in bytes
VCH_LOOP_PTR    equ     8       ; .l loop start addr
VCH_LOOP_LEN    equ     12      ; .l loop length in bytes (<=4 = one-shot)
VCH_POS_INT     equ     16      ; .w integer byte offset
VCH_POS_FRAC    equ     18      ; .w 16-bit fractional offset
VCH_STEP_INT    equ     20      ; .w integer step per 12517 Hz sample
VCH_STEP_FRAC   equ     22      ; .w fractional step per 12517 Hz sample
VCH_VOL         equ     24      ; .w volume (0..64)
VCH_ACTIVE      equ     26      ; .b 0=off, 1=playing
VCH_SIZE        equ     32

; Exported jump table at start of patch (fixed offsets for build_flood.py):
;   +0:  patch_init        (replaces jsr $1ab48 at text+$0042)
;   +4:  patch_vbl_pace    (replaces jsr $126dc at text+$0d18)
;   +8:  patch_draw_tiles  (replaces code at text+$1170)
;   +12: patch_spr32       (replaces code at text+$bcd2)
;   +16: patch_ym_safe     (replaces movep.l/w at text+$875e)
;   +20: patch_cam_x       (replaces jerky chunk scroll at text+$1090 = RAM $13606)
;   +24: patch_vbl_audio   (replaces jsr $1b4fa at text+$012e)
;   +28: patch_title_hook  (replaces jsr $14d08 at text+$0606)
;   +32: patch_game_hook   (replaces jsr $12dec at text+$0632)
;   +36: patch_sfx_hook    (replaces entry of sub_01b7be at text+$9248)
;   +40: patch_exit_hook   (replaces jsr $1b598 at text+$0668)
;   +44: vpaula_update     (called from Amiga blob +$0aa2)
;   +48: vpaula_stop_ch    (called from Amiga blob +$0e8c)
;   +52: vpaula_stop_all   (called from Amiga blob +$06ee)
;   +56: patch_water_scroll (replaces entry of sub_013988 at text+$1412)
;
; Pointer slots patched by build_flood.py (and relocated by TOS):
;   +60:  ptr_orig_init      (.l -> text+$85d2)
;   +64:  ptr_vbl_cnt        (.l -> BSS VBL counter)
;   +68:  ptr_vbl_flag       (.l -> BSS VBL flag)
;   +72:  ptr_tiles_cpu_eq   (.l -> text+$11f6)
;   +76:  ptr_tiles_cpu_ne   (.l -> text+$1178)
;   +80:  ptr_spr32_cpu      (.l -> text+$bcd8)
;   +84:  ptr_scroll_x       (.l -> BSS $1e874)
;   +88:  ptr_player_x       (.l -> BSS $1e6f8)
;   +92:  ptr_orig_vbl_mus   (.l -> text+$8f84 = RAM $1b4fa)
;   +96:  ptr_orig_title     (.l -> text+$2792 = RAM $14d08)
;   +100: ptr_orig_game      (.l -> text+$0876 = RAM $12dec)
;   +104: ptr_orig_sfx_cont  (.l -> text+$9250 = RAM $1b7c6)
;   +108: ptr_orig_exit      (.l -> text+$9022 = RAM $1b598)
;   +112: ptr_am_blob        (.l -> relocated 3932B Amiga sequencer blob)
;   +116: ptr_max_scroll_x   (.l -> text+$926a = RAM $1b7e0)
;   +120: ptr_cam_y_cont     (.l -> text+$1134 = RAM $136aa)
;   +124: ptr_cam_x_cpu      (.l -> text+$1096 = RAM $1360c)
;   +128: ptr_water_map      (.l -> BSS $1e75c)
;   +132: ptr_wblocks_ptr    (.l -> BSS $1e7de)
;   +136: ptr_water_tog      (.l -> BSS $1e674)
;   +140: ptr_scroll_y       (.l -> BSS $1e876)
;   +144: ptr_backbuf        (.l -> BSS $2695a)
;   +148: ptr_water_cpu      (.l -> text+$141c = RAM $13992)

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
ptr_joy_byte:      dc.l 0               ; +156 (BSS $26a68 = Joy 1 state)
ptr_orig_kbd_key:  dc.l 0               ; +160 (text+$02ce = RAM $012844)
        bra.w   patch_ikbd_isr          ; +164 (replaces IKBD vector $127f0)
ptr_surf_bits:     dc.l 0               ; +168 (DATA $1e7be = surface contact bits)
ptr_water_depth:   dc.l 0               ; +172 (TEXT $1a192 = sub_01a192)
        bra.w   patch_anim_step         ; +176 (replaces add.w $1e674.l,d5 at text+$ae4e)
        bra.w   patch_spr_entry         ; +180 (replaces entry of $01dbde at text+$b668)
        bra.w   patch_hwscroll_flip     ; +184 (replaces jsr $12702 at text+$100c)
ptr_player_y:      dc.l 0               ; +188 (DATA $1e6fc)
ptr_max_scroll_y:  dc.l 0               ; +192 (TEXT $1b7de)
ptr_map_base:      dc.l 0               ; +196 (DATA $1e7b8)
ptr_tileset_ptr:   dc.l 0               ; +200 (DATA $1e8a0)
ptr_spr16_ptr:     dc.l 0               ; +204 (BSS $6694a)
ptr_spr32_ptr_loc: dc.l 0               ; +208 (TEXT $1dbda)
ptr_orig_spr_cont: dc.l 0               ; +212 (TEXT $1dbe8)
ptr_orig_flip:     dc.l 0               ; +216 (TEXT $12702)
ptr_water_active:  dc.l 0               ; +220 (DATA $1e7e6)
        bra.w   patch_hwscroll_dissolve ; +224 (replaces jsr $14bb4 at text+$0fea)
ptr_orig_dissolve: dc.l 0               ; +228 (TEXT $14bb4)
        bra.w   patch_load_level_hook   ; +232 (replaces jsr $af1e at text+$0fc4)
ptr_orig_load_level: dc.l 0             ; +236 (TEXT $1d494 = text+$0af1e)
ptr_disk_busy:     dc.l 0               ; +240 (DATA $b12a = Flood floppy-busy flag)

; ============================================================================
; 1. patch_init — switch to ST Low (fixes TT Medium / ST Med), call orig init,
;                 probe STE Blitter/DMA, load Amiga audio
; ============================================================================
patch_init:
        ; Save current rez and switch to ST Low (0 = 320x200x16) if needed (fixes TT Medium!)
        movem.l d0-d2/a0-a2, -(a7)
        move.w  #4, -(a7)               ; XBIOS Getrez()
        trap    #14
        addq.l  #2, a7
        move.w  d0, orig_rez
        tst.w   d0
        beq.s   .already_low
        clr.w   -(a7)                   ; rez = 0 (ST Low)
        move.l  #-1, -(a7)              ; phys = unchanged
        move.l  #-1, -(a7)              ; log  = unchanged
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

        ; Probe STE Blitter ($ffff8a3c.w)
        move.l  $8.w, a2
        move.l  a7, a1
        lea     .no_blitter(pc), a0
        move.l  a0, $8.w
        clr.b   has_blitter
        tst.b   $ffff8a3c.w
        st.b    has_blitter
.no_blitter:
        move.l  a1, a7
        move.l  a2, $8.w

        ; Probe STE DMA audio ($ffff8901.w)
        lea     .no_dma(pc), a0
        move.l  a0, $8.w
        clr.b   has_dma
        tst.b   $ffff8901.w
        st.b    has_dma
.no_dma:
        move.l  a1, a7
        move.l  a2, $8.w

        ; Probe Falcon030 VIDEL ($ffff8282.w) — bus-errors on ST/STE/MegaSTE/TT
        clr.b   is_falcon
        lea     .no_falcon_snd(pc), a0
        move.l  a0, $8.w
        tst.w   $ffff8282.w
        st.b    is_falcon
        ; Route Falcon030 sound crossbar DMAPLAY -> DAC
        move.w  #$0001, $ffff8930.w     ; DMAPLAY -> Matrix (no handshake)
        clr.w   $ffff8932.w             ; DAC <- DMAPLAY
        clr.w   $ffff8934.w             ; STE compatible prescale
        clr.b   $ffff8936.w             ; 1 playback track
        move.b  #$03, $ffff8937.w       ; CODEC input = Matrix + ADC
        clr.w   $ffff893a.w             ; 0 dB DAC attenuation
        clr.b   $ffff8920.w             ; 1 playback track (8-bit STE mode)
.no_falcon_snd:
        move.l  a1, a7
        move.l  a2, $8.w

        ; Detect Jaguar Joypad port ($ffff9200/$ffff9202) safely via _MCH cookie:
        ; ONLY enable on STE ($00010000) or Falcon ($00030000) — NEVER Mega STE ($00010010), TT ($00020000), or STFM!
        clr.b   has_jagpad
        move.l  $5a0.w, d0
        beq.s   .no_jagpad
        move.l  d0, a0
.jag_ck_lp:
        move.l  (a0)+, d0
        beq.s   .no_jagpad
        cmp.l   #'_MCH', d0
        beq.s   .jag_ck_hit
        addq.l  #4, a0
        bra.s   .jag_ck_lp
.jag_ck_hit:
        move.l  (a0), d0
        cmp.l   #$00010000, d0
        beq.s   .jag_probe
        cmp.l   #$00030000, d0
        bne.s   .no_jagpad
.jag_probe:
        lea     .no_jagpad(pc), a0
        move.l  a0, $8.w
        tst.w   $ffff9200.w
        st.b    has_jagpad
.no_jagpad:
        move.l  a1, a7
        move.l  a2, $8.w

        ; STE Hardware Scroll capability: has_blitter && has_dma && !is_falcon
        clr.b   has_hwscroll
        clr.b   hwscroll_active
        tst.b   has_blitter
        beq.s   .no_hws_cap
        tst.b   has_dma
        beq.s   .no_hws_cap
        tst.b   is_falcon
        bne.s   .no_hws_cap
        st.b    has_hwscroll
.no_hws_cap:

        ; Disable IKBD mouse reporting ($12) so mouse motion never corrupts Joy1/keys!
.ikbd_wait_m:
        btst.b  #1, $fffffc00.w
        beq.s   .ikbd_wait_m
        move.b  #$12, $fffffc02.w

        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), last_frame_vbl
        clr.b   ikbd_state
        st.b    ikbd_need_resync        ; sample a joystick already held at boot

        move.w  (a7)+, sr

        ; If STE DMA present, try to load AM_MUS.BIN + AM_SFX.BIN into Malloc RAM
        clr.b   am_dma_ready
        clr.b   loading_valid
        clr.b   seen_title
        clr.l   loading_screen
        clr.l   bg_cache_ptr
        clr.b   bg_valid
        tst.b   has_dma
        beq.w   .try_bg_only

        ; If has_hwscroll, try 460,800 B (audio + 3 x 74,624 B 22x13 corkscrew ring buffers)
        tst.b   has_hwscroll
        beq.w   .alloc_std
        move.l  #460800, -(a7)
        move.w  #$48, -(a7)             ; GEMDOS Malloc
        trap    #1
        addq.l  #6, a7
        tst.l   d0
        ble.s   .hws_malloc_fail
        move.l  d0, a5
        move.l  a5, am_mus_buf          ; +0: AM_MUS.BIN (129920 B)
        adda.l  #130048, a5
        move.l  a5, am_sfx_buf          ; +130048: AM_SFX.BIN (99460 B)
        adda.l  #99584, a5
        move.l  a5, vol_tbl_ptr         ; 4096 B volume table
        lea     4096(a5), a5
        move.l  a5, dma_ring_ptr        ; 2000 B DMA ring
        lea     2048(a5), a5
        move.l  a5, pf_buf0             ; 74624 B front/back playfield ring 0
        adda.l  #RING_BUF_BYTES, a5
        move.l  a5, pf_buf1             ; 74624 B front/back playfield ring 1
        adda.l  #RING_BUF_BYTES, a5
        move.l  a5, bg_ring             ; 74624 B clean dry-tile ring
        move.l  a5, bg_cache_ptr
        bsr.w   alloc_loading_snapshot
        bra.w   .load_am_audio

.hws_malloc_fail:
        clr.b   has_hwscroll
.alloc_std:
        ; Allocate 268,288 B (AM_MUS 130048 + AM_SFX 99584 + 4KB vol_tbl + 2KB dma_ring + 32256 bg_cache)
        move.l  #268288, -(a7)
        move.w  #$48, -(a7)             ; GEMDOS Malloc
        trap    #1
        addq.l  #6, a7
        tst.l   d0
        ble.s   .try_bg_only            ; low RAM (e.g. 512KB or heavy HD driver): still try 32KB bg_cache!

        move.l  d0, a5                  ; a5 = allocated audio+bg arena
        move.l  a5, am_mus_buf          ; +0: AM_MUS.BIN (129920 B)
        move.l  a5, a4
        adda.l  #130048, a4             ; even-aligned
        move.l  a4, am_sfx_buf          ; +130048: AM_SFX.BIN (99460 B)
        move.l  a4, a3
        adda.l  #99584, a3
        move.l  a3, vol_tbl_ptr         ; 4096 B volume lookup table
        lea     4096(a3), a2
        move.l  a2, dma_ring_ptr        ; 2000 B (8 x 250B) circular stereo DMA ring
        lea     2048(a2), a2
        move.l  a2, bg_cache_ptr        ; 32256 B (21 tiles = 168B/line x 192 lines)
        bsr.w   alloc_loading_snapshot  ; also save/restore title screen on TT/Falcon/non-hws STE
        bra.w   .load_am_audio

.try_bg_only:
        tst.b   has_blitter
        bne.s   .alloc_bg_only
        tst.b   has_dma
        beq.w   .init_done
.alloc_bg_only:
        move.l  #32256, -(a7)
        move.w  #$48, -(a7)
        trap    #1
        addq.l  #6, a7
        tst.l   d0
        ble.w   .init_done
        move.l  d0, bg_cache_ptr
        bra.w   .init_done

.load_am_audio:

        ; Load AM_MUS.BIN (129920 B)
        lea     fn_am_mus(pc), a0
        move.l  am_mus_buf(pc), a1
        move.l  #129920, d0
        bsr.w   load_file
        tst.l   d0
        ble.w   .init_done

        ; Load AM_SFX.BIN (99460 B)
        lea     fn_am_sfx(pc), a0
        move.l  am_sfx_buf(pc), a1
        move.l  #99460, d0
        bsr.w   load_file
        tst.l   d0
        ble.w   .init_done

        ; Build 16-level x 256-byte signed volume table (max output +/-63 so 2ch never clip!)
        ; vol_tbl[lvl * 256 + (u8)samp] = ((s8)samp * lvl) >> 5
        ; lvl = 0..15 -> max = (127 * 15) >> 5 = 59 (safe headroom for 2 channels per ear!)
        move.l  vol_tbl_ptr(pc), a0
        moveq   #0, d1                  ; lvl = 0..15
.vt_lvl:
        moveq   #0, d2                  ; sample byte = 0..255
.vt_samp:
        move.b  d2, d0
        ext.w   d0                      ; signed -128..+127
        muls.w  d1, d0
        asr.w   #5, d0                  ; / 32 -> -60..+59
        move.b  d0, (a0)+
        addq.w  #1, d2
        cmp.w   #256, d2
        blt.s   .vt_samp
        addq.w  #1, d1
        cmp.w   #16, d1
        blt.s   .vt_lvl

        ; Clear 2000 B DMA ring buffer (500 longs) and virtual Paula channels
        move.l  dma_ring_ptr(pc), a0
        move.w  #499, d0
.clr_dma:
        clr.l   (a0)+
        dbra    d0, .clr_dma
        bsr.w   vpaula_stop_all

        ; Start STE DMA stereo 12,517 Hz continuous loop over 2000-byte ring buffer
        ; (Hardware cursor-tracked in VBL: works identically at 50 Hz, 60 Hz, and 71 Hz!)
        clr.b   DMA_CTRL.w
        move.b  #$01, DMA_MODE.w        ; $01 = 12,517 Hz, stereo signed 8-bit
        move.l  dma_ring_ptr(pc), d0
        bsr.w   set_dma_ring
        move.b  #$03, DMA_CTRL.w        ; play + loop continuously
        move.w  #4, dma_wr_slot         ; start writing 4 slots (40ms) ahead of DMA cursor
        clr.b   am_mode
        st.b    am_dma_ready

.init_done:
        movem.l (a7)+, d0-d7/a0-a6
        rts

; Helper: load_file(a0=filename, a1=buf, d0=max_len) -> d0=bytes_read (or <=0)
load_file:
        movem.l d1-d2/a0-a2, -(a7)
        move.l  d0, d2
        move.l  a1, a2
        clr.w   -(a7)                   ; read-only
        move.l  a0, -(a7)
        move.w  #$3d, -(a7)             ; Fopen
        trap    #1
        addq.l  #8, a7
        tst.l   d0
        bmi.s   .lf_err
        move.w  d0, d1                  ; handle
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

; Helper: set_dma_ring(d0 = ring_start, length = 2000 bytes)
set_dma_ring:
        move.l  d0, d1
        addi.l  #DMA_RING_BYTES, d1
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
; 2. patch_vbl_pace — fixed 25.0 Hz (2 VBLs/frame) gameplay pacer
; ============================================================================
patch_vbl_pace:
        tst.b   hwscroll_active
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
; 3. patch_draw_tiles — STE Blitter 1-pixel smooth horizontal + vertical tilemap
;    Renders 21-tile-wide (336x192, stride 168B) bg_cache when coarse_x/y/tiles
;    change, then STE-Blitter shifts bg_cache -> backbuffer (stride 160B) by fine_x!
; ============================================================================
patch_draw_tiles:
        tst.b   hwscroll_active
        beq.s   .not_hws_tiles
        clr.w   spr_curr_cnt
        movem.l (a7)+, d1-d7/a0-a6
        rts
.not_hws_tiles:
        tst.l   bg_cache_ptr
        beq.s   .cpu_tiles              ; no bg_cache RAM: fall back to original CPU tilemap renderer!
        tst.b   has_blitter
        bne.s   .blt_tiles
        tst.b   has_dma
        bne.w   .tt_tiles               ; TT (32 MHz, DMA, no Blitter): CPU smooth 1px scroll!
.cpu_tiles:
        andi.w  #$f, d6
        beq.s   .cpu_eq
        move.l  ptr_tiles_cpu_ne(pc), a0
        jmp     (a0)
.cpu_eq:
        move.l  ptr_tiles_cpu_eq(pc), a0
        jmp     (a0)

.blt_tiles:
        andi.w  #$f, d6
        move.l  a6, bg_cur_a6
        move.l  a5, bg_cur_a5

        ; Check if 21-tile bg_cache is valid and matches (a6, d6, d1, 21x13 tiles)
        tst.b   bg_valid
        beq.s   .rebuild_cache
        cmp.l   bg_last_a6(pc), a6
        bne.s   .rebuild_cache
        cmp.w   bg_last_d6(pc), d6
        bne.s   .rebuild_cache
        cmp.l   bg_last_d1(pc), d1
        bne.s   .rebuild_cache

        ; Verify all 13 visible rows x 21 bytes match bg_map_copy (byte-safe for odd coarse_x!)
        move.l  a6, a0
        lea     bg_map_copy(pc), a1
        moveq   #12, d3
.cmp_row:
        rept    21
        cmpm.b  (a0)+, (a1)+
        bne.s   .rebuild_cache
        endr
        lea     $6b(a0), a0             ; 128 - 21 = 107 ($6b)
        dbra    d3, .cmp_row
        bra.w   .blit_from_cache

.rebuild_cache:
        ; Snapshot 21x13 tile IDs into bg_map_copy (byte-safe for odd coarse_x!)
        move.l  a6, a0
        lea     bg_map_copy(pc), a1
        moveq   #12, d3
.snap_row:
        rept    21
        move.b  (a0)+, (a1)+
        endr
        lea     $6b(a0), a0
        dbra    d3, .snap_row

        move.l  a6, bg_last_a6
        move.w  d6, bg_last_d6
        move.l  d1, bg_last_d1
        st.b    bg_valid

        ; Render 21 tiles wide x 192 lines into bg_cache_ptr (stride 168 B/line!)
        move.l  bg_cache_ptr(pc), a5
        lea     BLT_BASE.w, a4
        move.w  #2, BLT_SRC_XINC(a4)
        move.w  #2, BLT_SRC_YINC(a4)
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #2, BLT_DST_XINC(a4)
        move.w  #162, BLT_DST_YINC(a4)  ; 168 - 3*2 = 162!
        move.w  #4, BLT_XCOUNT(a4)
        move.w  #$0203, BLT_HOP(a4)
        clr.b   BLT_SKEW(a4)
        moveq   #$ffffffc0, d7

        tst.w   d6
        beq.s   .full_12_rows

        move.w  d6, d0
        lsl.w   #3, d0
        ext.l   d0
        move.l  d1, d2
        add.l   d0, d2

        moveq   #16, d5
        sub.w   d6, d5
        moveq   #20, d4                 ; 21 tiles across!
.top_col:
        moveq   #0, d0
        move.b  (a6)+, d0
        lsl.w   #7, d0
        add.l   d2, d0
        move.l  d0, BLT_SRC_ADDR(a4)
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d5, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)
        addq.l  #8, a5
        dbra    d4, .top_col

        move.w  d5, d0
        subq.w  #1, d0
        mulu.w  #168, d0                ; stride 168!
        adda.w  d0, a5
        lea     $6b(a6), a6             ; 128 - 21 = $6b

        moveq   #10, d3
        bra.s   .mid_rows

.full_12_rows:
        moveq   #11, d3
.mid_rows:
        moveq   #16, d5
.row_loop:
        moveq   #20, d4                 ; 21 tiles across!
.col_loop:
        moveq   #0, d0
        move.b  (a6)+, d0
        lsl.w   #7, d0
        add.l   d1, d0
        move.l  d0, BLT_SRC_ADDR(a4)
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d5, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)
        addq.l  #8, a5
        dbra    d4, .col_loop

        lea     2520(a5), a5            ; +15*168 (total +16*168)
        lea     $6b(a6), a6
        dbra    d3, .row_loop

        tst.w   d6
        beq.s   .blit_from_cache
        moveq   #20, d4                 ; 21 tiles across!
.bot_col:
        moveq   #0, d0
        move.b  (a6)+, d0
        lsl.w   #7, d0
        add.l   d1, d0
        move.l  d0, BLT_SRC_ADDR(a4)
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d6, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)
        addq.l  #8, a5
        dbra    d4, .bot_col

.blit_from_cache:
        ; Copy bg_cache_ptr (stride 168) -> bg_cur_a5 (stride 160), shifted left by fine_x!
        lea     BLT_BASE.w, a4
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #$0203, BLT_HOP(a4)
        moveq   #$ffffffc0, d7

        move.l  ptr_scroll_x(pc), a0
        move.w  (a0), d0
        andi.w  #$f, d0                 ; d0 = fine_x (0..15)
        bne.s   .blit_shifted

        ; fine_x == 0: 32 chunks x 6 lines, all 4 planes together (max ~0.48ms HOG burst for IKBD safety)
        move.w  #2, BLT_SRC_XINC(a4)
        move.w  #10, BLT_SRC_YINC(a4)   ; 168 - 79*2 = 10
        move.w  #2, BLT_DST_XINC(a4)
        move.w  #2, BLT_DST_YINC(a4)    ; 160 - 79*2 = 2
        move.w  #80, BLT_XCOUNT(a4)
        clr.b   BLT_SKEW(a4)
        move.l  bg_cache_ptr(pc), BLT_SRC_ADDR(a4)
        move.l  bg_cur_a5(pc), BLT_DST_ADDR(a4)
        moveq   #31, d3
.copy_unshifted:
        move.w  #6, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)
        dbra    d3, .copy_unshifted
        bra.s   .tiles_done

.blit_shifted:
        ; fine_x = 1..15: 4 bitplane passes x 12 chunks x 16 lines (max ~0.33ms HOG burst -> zero ACIA overruns!)
        moveq   #16, d1
        sub.w   d0, d1
        ori.b   #$80, d1                ; FXSR | (16 - fine_x)
        move.b  d1, BLT_SKEW(a4)
        move.w  #8, BLT_SRC_XINC(a4)
        move.w  #8, BLT_SRC_YINC(a4)    ; with FXSR=1 & XCOUNT=20: reads 21 words (+160), +8 = 168!
        move.w  #8, BLT_DST_XINC(a4)
        move.w  #8, BLT_DST_YINC(a4)    ; writes 20 words (+152), +8 = 160!
        move.w  #20, BLT_XCOUNT(a4)

        move.l  bg_cache_ptr(pc), a0
        move.l  bg_cur_a5(pc), a1
        moveq   #3, d2                  ; 4 bitplanes
.plane_lp:
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        moveq   #11, d3                 ; 12 chunks x 16 lines = 192 lines
.chunk_lp:
        move.w  #16, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)
        dbra    d3, .chunk_lp
        addq.l  #2, a0
        addq.l  #2, a1
        dbra    d2, .plane_lp

.tiles_done:
        movem.l (a7)+, d1-d7/a0-a6
        rts

; --- TT (32 MHz 68030, no Blitter) CPU 1-pixel smooth tilemap ---
; Uses the exact same 21-tile bg_cache (168 B/line x 192 lines), then shifts left by fine_x!
.tt_tiles:
        andi.w  #$f, d6
        move.l  a6, bg_cur_a6
        move.l  a5, bg_cur_a5
        tst.b   bg_valid
        beq.s   .tt_rebuild
        cmp.l   bg_last_a6(pc), a6
        bne.s   .tt_rebuild
        cmp.w   bg_last_d6(pc), d6
        bne.s   .tt_rebuild
        cmp.l   bg_last_d1(pc), d1
        bne.s   .tt_rebuild

        move.l  a6, a0
        lea     bg_map_copy(pc), a1
        moveq   #12, d3
.tt_cmp_row:
        rept    21
        cmpm.b  (a0)+, (a1)+
        bne.s   .tt_rebuild
        endr
        lea     $6b(a0), a0
        dbra    d3, .tt_cmp_row
        bra.w   .tt_copy_from_cache

.tt_rebuild:
        move.l  a6, a0
        lea     bg_map_copy(pc), a1
        moveq   #12, d3
.tt_snap_row:
        rept    21
        move.b  (a0)+, (a1)+
        endr
        lea     $6b(a0), a0
        dbra    d3, .tt_snap_row

        move.l  a6, bg_last_a6
        move.w  d6, bg_last_d6
        move.l  d1, bg_last_d1
        st.b    bg_valid

        ; CPU render 21 tiles wide x 192 lines into bg_cache_ptr (stride 168 B/line)
        move.l  bg_cache_ptr(pc), a5
        tst.w   d6
        beq.s   .tt_full_12

        ; Top partial row: height = 16 - d6, src offset = d6*8
        move.w  d6, d0
        lsl.w   #3, d0
        ext.l   d0
        move.l  d1, d2
        add.l   d0, d2
        moveq   #16, d5
        sub.w   d6, d5                  ; h_top (1..15)
        bsr.s   .tt_draw_tile_row
        move.w  d5, d0
        mulu.w  #168, d0
        adda.w  d0, a5
        lea     $6b(a6), a6

        moveq   #10, d3                 ; 11 middle rows
        bra.s   .tt_mid_rows

.tt_full_12:
        moveq   #11, d3                 ; 12 middle rows
.tt_mid_rows:
        move.l  d1, d2
        moveq   #16, d5
.tt_mid_lp:
        bsr.s   .tt_draw_tile_row
        lea     2688(a5), a5            ; +16*168
        lea     $6b(a6), a6
        dbra    d3, .tt_mid_lp

        tst.w   d6
        beq.s   .tt_copy_from_cache
        move.l  d1, d2
        move.w  d6, d5
        bsr.s   .tt_draw_tile_row
        bra.s   .tt_copy_from_cache

; Helper: draw 1 row of 21 tiles (height d5, src base d2) into a5 (stride 168), advancing a6 by +21
.tt_draw_tile_row:
        movem.l d3-d4/a5, -(a7)
        moveq   #20, d4                 ; 21 tiles
.tt_col_lp:
        moveq   #0, d0
        move.b  (a6)+, d0
        lsl.w   #7, d0
        add.l   d2, d0
        move.l  d0, a0
        move.l  a5, a1
        move.w  d5, d3
        subq.w  #1, d3
.tt_ln_lp:
        move.l  (a0)+, (a1)+
        move.l  (a0)+, (a1)+
        lea     160(a1), a1             ; +168 total
        dbra    d3, .tt_ln_lp
        addq.l  #8, a5
        dbra    d4, .tt_col_lp
        movem.l (a7)+, d3-d4/a5
        rts

.tt_copy_from_cache:
        move.l  bg_cache_ptr(pc), a0
        move.l  bg_cur_a5(pc), a1
        move.l  ptr_scroll_x(pc), a2
        move.w  (a2), d7
        andi.w  #$f, d7                 ; d7 = fine_x (0..15)
        bne.s   .tt_copy_shifted

        ; fine_x == 0: 192 lines x 40 longs (160B), +8 skip on src
        move.w  #191, d3
.tt_c0_ln:
        moveq   #9, d4                  ; 10 x 16B = 160B
.tt_c0_col:
        move.l  (a0)+, (a1)+
        move.l  (a0)+, (a1)+
        move.l  (a0)+, (a1)+
        move.l  (a0)+, (a1)+
        dbra    d4, .tt_c0_col
        addq.l  #8, a0
        dbra    d3, .tt_c0_ln
        bra.w   .tiles_done

.tt_copy_shifted:
        ; fine_x = 1..15: 192 lines x 20 tile-cols x 4 planes, left-shifted by d7!
        move.w  #191, d3
.tt_cs_ln:
        moveq   #19, d4                 ; 20 x 8B = 160B
.tt_cs_col:
        rept    4
        move.w  (a0), d0
        swap    d0
        move.w  8(a0), d0
        lsl.l   d7, d0
        swap    d0
        move.w  d0, (a1)+
        addq.l  #2, a0
        endr
        dbra    d4, .tt_cs_col
        addq.l  #8, a0                  ; skip 21st tile (168B stride)
        dbra    d3, .tt_cs_ln
        bra.w   .tiles_done

; ============================================================================
; 4. patch_spr32 — STE Blitter 32x32 unclipped masked sprite renderer
; ============================================================================
patch_spr32:
        tst.b   has_blitter
        bne.s   .blt_spr32
        moveq   #$78, d1
        neg.b   d1
        subq.w  #1, d2
        move.l  ptr_spr32_cpu(pc), a0
        jmp     (a0)

.blt_spr32:
        movem.l a4-a5, -(a7)
        lea     BLT_BASE.w, a4
        move.w  #10, BLT_SRC_XINC(a4)
        move.w  #10, BLT_SRC_YINC(a4)
        move.w  #8, BLT_DST_XINC(a4)
        move.b  #2, BLT_HOP(a4)

        tst.w   d0
        beq.s   .shift_zero

        move.w  #144, BLT_DST_YINC(a4)
        move.w  #3, BLT_XCOUNT(a4)
        moveq   #-1, d3
        lsr.w   d0, d3
        move.w  d3, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK2(a4)
        not.w   d3
        move.w  d3, BLT_ENDMASK3(a4)
        ori.b   #$40, d0
        move.b  d0, BLT_SKEW(a4)
        bra.s   .run_loop

.shift_zero:
        move.w  #152, BLT_DST_YINC(a4)
        move.w  #2, BLT_XCOUNT(a4)
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        clr.b   BLT_SKEW(a4)

.run_loop:
        tst.w   d2
        ble.w   .spr_done
.skip_zero:
        moveq   #0, d4
        move.w  (a2)+, d4
        bne.s   .got_run
        lea     160(a1), a1
        subq.w  #1, d2
        bgt.s   .skip_zero
        bra.w   .spr_done

.got_run:
        lea     (a3, d4.l), a0
        move.w  d4, d6
        moveq   #1, d5
        subq.w  #1, d2
        beq.s   .do_blit_run
.count_run:
        addi.w  #20, d6
        cmp.w   (a2), d6
        bne.s   .do_blit_run
        addq.l  #2, a2
        addq.w  #1, d5
        subq.w  #1, d2
        bne.s   .count_run

.do_blit_run:
        moveq   #$ffffffc0, d7
        move.l  a1, a5

        move.b  #1, BLT_OP(a4)
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d5, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)

        move.l  a0, BLT_SRC_ADDR(a4)
        addq.l  #2, a5
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d5, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)

        move.l  a0, BLT_SRC_ADDR(a4)
        addq.l  #2, a5
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d5, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)

        move.l  a0, BLT_SRC_ADDR(a4)
        addq.l  #2, a5
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d5, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)

        move.b  #7, BLT_OP(a4)
        move.l  a1, a5
        addq.l  #2, a0

        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d5, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)

        addq.l  #2, a0
        addq.l  #2, a5
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d5, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)

        addq.l  #2, a0
        addq.l  #2, a5
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d5, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)

        addq.l  #2, a0
        addq.l  #2, a5
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d5, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)

        mulu.w  #160, d5
        adda.w  d5, a1
        bra.w   .run_loop

.spr_done:
        movem.l (a7)+, a4-a5
        rts

; ============================================================================
; 5. patch_ym_safe — Falcon-safe YM2149 digi-SFX write
; ============================================================================
patch_ym_safe:
        swap    d1
        movep.w d1, -$720f(a0)
        swap    d1
        movep.w d1, -$720f(a0)
        movep.w d0, -$720f(a0)
        rts

; ============================================================================
; 6. patch_cam_x — Smooth 1-pixel horizontal camera tracking Quiffy!
;    Replaces jerky 128-pixel chunk scrolling at RAM $013606 (text+$1090).
;    Entry: a6 = map base ($1e7b8). Exit: jumps to RAM $0136aa (scroll_y).
; ============================================================================
patch_cam_x:
        tst.b   has_hwscroll
        beq.w   .cam_not_hws
        ; Enable hardware-scroll mode on first gameplay frame
        tst.b   hwscroll_active
        bne.w   .hws_already_on
        clr.b   hw_bg_valid0
        clr.b   hw_bg_valid1
        clr.b   cam_valid
        clr.b   hws_pending_swap
        clr.w   spr_curr_cnt
        clr.w   spr_prev_cnt
        clr.w   dirty_cnt0
        clr.w   dirty_cnt1
        clr.l   hud_save0
        clr.l   hud_save1
        clr.b   pf_front_idx
        move.l  ptr_frontbuf(pc), a0
        move.l  (a0), disp_vbase
        clr.b   disp_hscroll
        clr.b   disp_linewid
        move.l  ptr_player_x(pc), a0
        move.w  (a0), d0
        move.w  d0, prev_px
        move.w  d0, curr_px
        subi.w  #152, d0
        move.l  ptr_player_y(pc), a0
        move.w  (a0), d1
        move.w  d1, prev_py
        move.w  d1, curr_py
        subi.w  #80, d1
        bsr.w   step_smooth_camera      ; snap cam_x/y & ptr_scroll_x/y BEFORE Frame-1 banner!
        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), last_frame_vbl
        st.b    hwscroll_active
.hws_already_on:
        move.l  ptr_player_x(pc), a0
        move.w  (a0), curr_px
        move.l  ptr_player_y(pc), a0
        move.w  (a0), curr_py
        clr.w   spr_curr_cnt
        movem.l (a7)+, d1-d7/a0-a6
        rts

.cam_not_hws:
        tst.b   has_blitter
        bne.s   .cam_x_smooth
        tst.b   has_dma
        beq.s   .cam_x_cpu              ; plain ST only; STE/MegaSTE/TT/Falcon all smooth-scroll!
.cam_x_smooth:
        tst.l   bg_cache_ptr
        beq.s   .cam_x_cpu

        move.l  ptr_player_x(pc), a0
        move.w  (a0), d0                ; player_x
        subi.w  #152, d0                ; center Quiffy (32px wide -> 160-8=152)
        bpl.s   .cx_ge0
        moveq   #0, d0
.cx_ge0:
        move.l  ptr_max_scroll_x(pc), a0
        cmp.w   (a0), d0
        ble.s   .cx_ok
        move.w  (a0), d0
.cx_ok:
        move.l  ptr_scroll_x(pc), a0
        move.w  d0, (a0)
        lsr.w   #4, d0
        adda.w  d0, a6
        move.l  ptr_cam_y_cont(pc), a0
        jmp     (a0)

.cam_x_cpu:
        ; Plain ST / TT (no Blitter) fallback: run original chunk-scroll camera
        ; ptr_cam_x_cpu = $1360c; $135fa = -18(a0); $1362a = $1e(a0)
        move.l  ptr_cam_x_cpu(pc), a0
        move.w  -18(a0), d0             ; original `move.w $135fa(pc), d0`
        beq.s   .cam_x_zero
        jmp     (a0)                    ; $1360c (bmi.b $1361a)
.cam_x_zero:
        jmp     $1e(a0)                 ; $1362a (original `beq.b $1362a`)

; ============================================================================
; 6b. patch_water_scroll — 1-pixel smooth water overlay matching fine_x!
;     Replaces entry of sub_013988 (text+$1412 = RAM $013988).
;     Uses native ST W_BLOCKS.BLK (2 frames x 42 tiles x 32B — no "Who's The Twat"!)
; ============================================================================
patch_water_scroll:
        tst.b   hwscroll_active
        beq.s   .ws_std
        rts
.ws_std:
        movem.l d1-d7/a0-a6, -(a7)
        move.l  ptr_water_map(pc), a0
        move.l  (a0), a6                ; a6 = water map base ($1e75c)
        move.l  ptr_scroll_x(pc), a0
        move.w  (a0), d7
        andi.w  #$f, d7                 ; d7 = fine_x (0..15)
        bne.s   .water_shifted
        ; fine_x == 0: jump straight to original fast unshifted water renderer ($13992)
        move.l  ptr_water_cpu(pc), a0
        jmp     (a0)

.water_shifted:
        move.l  ptr_wblocks_ptr(pc), a0
        move.l  (a0), a4                ; a4 = W_BLOCKS.BLK base ($1e7de)
        move.l  ptr_water_tog(pc), a0
        tst.w   (a0)
        bne.s   .wt_f0
        lea     $540(a4), a4
.wt_f0:
        move.l  ptr_scroll_x(pc), a0
        move.w  (a0), d0
        lsr.w   #4, d0
        adda.w  d0, a6                  ; + coarse_x

        move.l  ptr_scroll_y(pc), a0
        move.w  (a0), d0
        move.w  d0, d6                  ; d6 = scroll_y
        andi.w  #$fff0, d0
        lsl.w   #3, d0
        adda.w  d0, a6                  ; + coarse_y * 128

        move.l  ptr_backbuf(pc), a0
        move.l  (a0), a1
        addq.l  #4, a1                  ; a1 = backbuf + 4 (planes 2 & 3!)

        andi.w  #$f, d6                 ; d6 = fine_y (0..15)
        moveq   #16, d5
        sub.w   d6, d5                  ; d5 = h_top = 16 - fine_y
        move.w  d6, d2
        add.w   d2, d2                  ; d2 = top tile byte offset = fine_y * 2
        ; Row 0 (top partial row, height d5, tile src + d2)
        bsr.s   .draw_w_row
        move.w  d5, d0
        mulu.w  #160, d0
        adda.w  d0, a1
        lea     $6b(a6), a6             ; 128 - 21 = $6b

        ; Middle 11 full rows (height 16, tile src + 0)
        moveq   #0, d2
        moveq   #16, d5
        moveq   #10, d3                 ; 11 rows
.w_mid_lp:
        bsr.s   .draw_w_row
        lea     2560(a1), a1            ; +16*160
        lea     $6b(a6), a6
        dbra    d3, .w_mid_lp

        ; Bottom partial row (if fine_y != 0, height = fine_y)
        tst.w   d6
        beq.s   .w_done
        move.w  d6, d5
        bsr.s   .draw_w_row

.w_done:
        movem.l (a7)+, d1-d7/a0-a6
        rts

; Draw one row of 21 water tiles shifted left by d7 (1..15) pixels!
; Inputs: a6=water map row, a4=W_BLOCKS frame, a1=screen row + 4, d5=height (1..16), d2=src_y_off, d7=fine_x
.draw_w_row:
        movem.l d3-d6/a1, -(a7)
        moveq   #0, d4                  ; col = 0..20
.w_col_lp:
        moveq   #0, d0
        move.b  (a6)+, d0
        beq.s   .w_next_col
        lsl.w   #5, d0                  ; * 32 bytes per 1-plane water tile
        lea     (a4, d0.w), a0
        adda.w  d2, a0                  ; + top-clip byte offset
        move.l  a1, a5                  ; screen ptr for col (planes 2 & 3)
        move.w  d5, d1
        subq.w  #1, d1                  ; line dbra count

        ; Check if col==0 (clip left), col==20 (clip right), or interior (1..19)
        tst.w   d4
        beq.s   .w_col0
        cmp.w   #20, d4
        beq.s   .w_col20

        ; Interior column (1..19): write low word to (a5), high word to -8(a5)
.w_int_ln:
        moveq   #0, d0
        move.w  (a0)+, d0
        lsl.l   d7, d0
        or.w    d0, (a5)
        or.w    d0, 2(a5)
        swap    d0
        or.w    d0, -8(a5)
        or.w    d0, -6(a5)
        lea     160(a5), a5
        dbra    d1, .w_int_ln
        bra.s   .w_next_col

.w_col0:
        ; Column 0: only write low word to (a5) (left overflow clipped)
.w_c0_ln:
        move.w  (a0)+, d0
        lsl.w   d7, d0
        or.w    d0, (a5)
        or.w    d0, 2(a5)
        lea     160(a5), a5
        dbra    d1, .w_c0_ln
        bra.s   .w_next_col

.w_col20:
        ; Column 20: only write high word to -8(a5) (right overflow clipped)
.w_c20_ln:
        moveq   #0, d0
        move.w  (a0)+, d0
        lsl.l   d7, d0
        swap    d0
        or.w    d0, -8(a5)
        or.w    d0, -6(a5)
        lea     160(a5), a5
        dbra    d1, .w_c20_ln

.w_next_col:
        addq.l  #8, a1
        addq.w  #1, d4
        cmp.w   #21, d4
        blt.s   .w_col_lp
        movem.l (a7)+, d3-d6/a1
        rts

; ============================================================================
; 7. PHASE 3 — FULL AMIGA AUDIO ON STE DMA (12,517 Hz Stereo)
; ============================================================================

; Amiga blob relative offsets (from ptr_am_blob):
;   +$0000: am_play_sfx_id(id.w on stack)
;   +$0148: am_ws ($16720)
;   +$04f8: am_inst_ptr ($16ad0) -> points to INSTR.DA+4 or FLDFX.IN+4
;   +$0700: am_play_sfx(id.w, flags.w on stack)
;   +$087e: am_init_song(song_idx.w, song_ptr.l on stack)
;   +$093e: am_play_music(id.w, flags.w on stack)
;   +$0a66: am_tick_core (expects a6 = am_ws, saves d0-d7/a0-a5, returns via rts)

; --- Start Amiga Title Music (TRACK.DA + INSTR.DA) ---
start_amiga_music:
        tst.b   am_dma_ready
        beq.s   .sam_ret
        movem.l d0-d2/a0-a2, -(a7)
        move.w  sr, -(a7)
        ori.w   #$0700, sr              ; atomic switch vs VBL

        clr.b   am_mode
        bsr.w   vpaula_stop_all

        move.l  ptr_am_blob(pc), a2
        ; Set am_inst_ptr ($16ad0 = blob+$04f8) = am_mus_buf + 9344 + 4
        move.l  am_mus_buf(pc), d0
        addi.l  #9348, d0
        move.l  d0, $04f8(a2)

        ; Call am_init_song(0, am_mus_buf)
        move.l  am_mus_buf(pc), -(a7)
        clr.w   -(a7)
        jsr     $087e(a2)
        addq.l  #6, a7

        ; Call am_play_music(0, $00a0) -> start + loop!
        move.w  #$00a0, -(a7)
        clr.w   -(a7)
        jsr     $093e(a2)
        addq.l  #4, a7

        move.b  #1, am_mode             ; 1 = music active
        move.w  (a7)+, sr
        movem.l (a7)+, d0-d2/a0-a2
.sam_ret:
        rts

; --- Switch to Amiga In-Game SFX (FLDFX.DU + FLDFX.IN) ---
start_amiga_sfx:
        tst.b   am_dma_ready
        beq.s   .sas_ret
        movem.l d0-d2/a0-a2, -(a7)
        move.w  sr, -(a7)
        ori.w   #$0700, sr

        clr.b   am_mode
        bsr.w   vpaula_stop_all

        move.l  ptr_am_blob(pc), a2
        ; Set am_inst_ptr ($16ad0 = blob+$04f8) = am_sfx_buf + 2112 + 4
        move.l  am_sfx_buf(pc), d0
        addi.l  #2116, d0
        move.l  d0, $04f8(a2)

        ; Call am_init_song(0, am_sfx_buf)
        move.l  am_sfx_buf(pc), -(a7)
        clr.w   -(a7)
        jsr     $087e(a2)
        addq.l  #6, a7

        ; Enable sequencer tick flag $1a(am_ws) = $ff
        st.b    $0148+$1a(a2)
        move.b  #2, am_mode             ; 2 = SFX active
        move.w  (a7)+, sr
        movem.l (a7)+, d0-d2/a0-a2
.sas_ret:
        rts

; --- Hook: Title Screen (replaces jsr $14d08) ---
patch_title_hook:
        bsr.w   hwscroll_disable
        st.b    ikbd_need_resync        ; refresh joystick state entering title/after high scores
        bsr.w   start_amiga_music
        ; The return from high scores branches to $0606, skipping the original
        ; title load at $05d2. Rebuild the menu background off screen. The
        ; selector overwrites the loading box at exactly the same coordinates.
        tst.b   loading_valid
        beq.s   .first_title
        move.l  loading_screen(pc), a0
        move.l  ptr_backbuf(pc), a1
        move.l  (a1), a1
        bsr.w   copy_loading_screen
        tst.b   has_hwscroll
        beq.s   .restore_title_linear
        move.l  ptr_frontbuf(pc), a0
        move.l  ptr_backbuf(pc), a1
        move.l  (a0), d0
        move.l  (a1), (a0)
        move.l  d0, (a1)
        move.l  (a0), disp_vbase
        clr.b   disp_hscroll
        clr.b   disp_linewid
        lea     loading_palette(pc), a0
        move.l  a0, disp_palette
        ; Arm only after all registers are ready. Keep the linear display
        ; active for a complete VBL, then return control to the title code.
        st.b    hwscroll_active
        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), d0
.wait_title:
        cmp.l   (a0), d0
        beq.s   .wait_title
        bsr.w   hwscroll_disable
        bra.s   .menu
.restore_title_linear:
        ; TT030 / Falcon 030 / non-hwscroll fallback: apply palette 3 and flip
        ; frontbuf<->backbuf via orig_flip, then wait 1 VBL to latch cleanly.
        move.l  ptr_orig_flip(pc), a0
        move.w  #3*32, $4c(a0)
        jsr     (a0)
        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), d0
.wait_title_lin:
        cmp.l   (a0), d0
        beq.s   .wait_title_lin
        bra.s   .menu
.first_title:
        tst.b   seen_title
        beq.s   .draw_first_credit
        ; Low-RAM fallback without snapshot: still restore palette 3 after high scores.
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
        jsr     (a0)                    ; returns chosen level in d0.w
        ; Pop up native-font "LOADING LEVEL / PLEASE WAIT" box while level loads
        movem.l d0-d4/a0-a2, -(a7)
        lea     loading_box_str(pc), a0
        move.l  ptr_frontbuf(pc), a1
        move.l  (a1), a1
        moveq   #$50, d2                ; y = 80 (matches PLAY LEVEL / PASSWORD box)
        moveq   #$12, d3                ; 18 bytes per line
        moveq   #$0a, d4                ; x = 10
        moveq   #$03, d1                ; 4 lines (dbra)
        move.l  ptr_orig_title(pc), a2
        jsr     $130(a2)                ; Flood's native box renderer (text+$28c2)
        tst.b   loading_valid
        bne.s   .no_snapshot
        tst.l   loading_screen
        beq.s   .no_snapshot
        move.l  ptr_frontbuf(pc), a0
        move.l  (a0), a0
        move.l  loading_screen(pc), a1
        bsr.w   copy_loading_screen
        ; Palette 3 is the title palette selected at text+$05c2.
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

; Interruptible, used only at title selection and between levels.
copy_loading_screen:
        move.w  #999, d0
.copy:
        rept    8
        move.l  (a0)+, (a1)+
        endr
        dbra    d0, .copy
        rts

alloc_loading_snapshot:
        ; Optional snapshot. Keep the renderer on memory-constrained machines.
        move.l  #32000, -(a7)
        move.w  #$48, -(a7)
        trap    #1
        addq.l  #6, a7
        tst.l   d0
        ble.s   .no_snapshot
        move.l  d0, loading_screen
.no_snapshot:
        rts

loading_box_str:
        dc.b    '!"""""""""""""""#',0
        dc.b    '$ LOADING LEVEL %',0
        dc.b    '$  PLEASE WAIT  %',0
        dc.b    '&)))))))))))))))(',0
        even

; --- Draw small "enhanced by dad_prg v1.1" at top-left (x=4, y=4) of Title Screen ($26956) ---
; Uses compact 5x5 pixel bitmap font with 1px black drop-shadow (color 0) + color 15 text.
draw_credit_banner:
        movem.l d0-d7/a0-a4, -(a7)
        move.l  ptr_frontbuf(pc), a0
        move.l  (a0), a3                ; a3 = visible title screen buffer ($26956)
        lea     credit_str(pc), a2
        moveq   #4, d4                  ; x = 4 px
.cb_char:
        moveq   #0, d0
        move.b  (a2)+, d0
        beq.s   .cb_done
        ; Look up glyph index in credit_chars table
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
        ; Glyph is 5 rows x 1 byte (top 5 bits = 5 pixels) at credit_glyphs + d1*5
        move.w  d1, d2
        add.w   d1, d1
        add.w   d1, d1
        add.w   d2, d1                  ; d1 *= 5
        lea     credit_glyphs(pc), a1
        adda.w  d1, a1

        moveq   #0, d5                  ; row = 0..4
.cb_row:
        move.b  (a1)+, d6               ; 5-bit row mask in bits 7..3
        moveq   #0, d7                  ; col = 0..4
.cb_col:
        btst    #7, d6
        beq.s   .cb_next_px
        ; Draw black shadow at (d4+d7+1, 4+d5+1) then color 15 at (d4+d7, 4+d5)
        move.w  d4, d0
        add.w   d7, d0
        addq.w  #1, d0                  ; sx = x + col + 1
        move.w  d5, d1
        addq.w  #5, d1                  ; sy = 4 + row + 1
        bsr.s   .plot_black
        move.w  d4, d0
        add.w   d7, d0                  ; px = x + col
        move.w  d5, d1
        addq.w  #4, d1                  ; py = 4 + row
        bsr.s   .plot_white
.cb_next_px:
        add.b   d6, d6
        addq.w  #1, d7
        cmp.w   #5, d7
        blt.s   .cb_col
        addq.w  #1, d5
        cmp.w   #5, d5
        blt.s   .cb_row
.cb_space:
        addq.w  #6, d4                  ; 5px glyph + 1px gap = 6px advance
        bra.s   .cb_char
.cb_done:
        movem.l (a7)+, d0-d7/a0-a4
        rts

; Plot color 0 (black) at (d0=x, d1=y) on 320x200x4bpp screen a3
.plot_black:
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

; Plot color 15 (all 4 planes set = bright white/silver) at (d0=x, d1=y) on a3
.plot_white:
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

credit_str:     dc.b    "enhanced by dad_prg v1.2.4",0
credit_chars:   dc.b    "enhacdbypgrv1.0_234",0
        even
; 5x5 bitmap glyphs (MSB = leftmost pixel, bits 7..3)
credit_glyphs:
        dc.b    $70,$88,$f8,$80,$78     ; e
        dc.b    $00,$f0,$88,$88,$88     ; n
        dc.b    $80,$f0,$88,$88,$88     ; h
        dc.b    $00,$78,$88,$88,$78     ; a
        dc.b    $00,$78,$80,$80,$78     ; c
        dc.b    $08,$78,$88,$88,$78     ; d
        dc.b    $80,$f0,$88,$88,$f0     ; b
        dc.b    $88,$88,$78,$08,$70     ; y
        dc.b    $00,$f0,$88,$f0,$80     ; p
        dc.b    $78,$88,$78,$08,$70     ; g
        dc.b    $00,$70,$80,$80,$80     ; r
        dc.b    $00,$88,$88,$50,$20     ; v
        dc.b    $20,$60,$20,$20,$70     ; 1
        dc.b    $00,$00,$00,$00,$20     ; .
        dc.b    $70,$88,$88,$88,$70     ; 0
        dc.b    $00,$00,$00,$00,$f8     ; _
        dc.b    $f0,$08,$70,$80,$f8     ; 2
        dc.b    $f0,$08,$70,$08,$f0     ; 3
        dc.b    $90,$90,$f8,$10,$10     ; 4
        even

; --- Hook: Gameplay Loop (replaces jsr $12dec) ---
patch_game_hook:
        bsr.w   hwscroll_disable
        bsr.w   start_amiga_sfx
        move.l  ptr_orig_game(pc), a0
        jsr     (a0)
        bsr.w   hwscroll_disable
        st.b    ikbd_need_resync        ; refresh joystick state leaving gameplay
        bsr.w   start_amiga_music       ; resume Amiga music for Ending/High-Score!
        rts

; --- Hook: In-Game SFX trigger (replaces entry of sub_01b7be) ---
; Input: d0.w = 1-based ST sound ID
patch_sfx_hook:
        tst.b   am_dma_ready
        bne.s   .do_am_sfx
        ; Plain ST fallback: execute original 6 bytes of sub_01b7be and jump to +6
        movem.l d0-d7/a0-a6, -(a7)
        move.w  #$80, -(a7)
        move.l  ptr_orig_sfx_cont(pc), a0
        jmp     (a0)

.do_am_sfx:
        cmp.b   #2, am_mode
        bne.s   .sfx_ret
        ; Guard: Amiga routing table covers 1-based SFX IDs 1..63
        tst.w   d0
        ble.s   .sfx_ret
        cmp.w   #64, d0
        bge.s   .sfx_ret
        movem.l d0-d2/a0-a2, -(a7)
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        ; Call Amiga am_play_sfx_id(d0.w) at blob+$0000
        move.w  d0, -(a7)
        move.l  ptr_am_blob(pc), a2
        jsr     (a2)
        addq.l  #2, a7
        move.w  (a7)+, sr
        movem.l (a7)+, d0-d2/a0-a2
.sfx_ret:
        rts

; --- Hook: Clean exit (replaces jsr $1b598) ---
patch_exit_hook:
        bsr.w   hwscroll_disable
        ; Disable IKBD joystick reporting ($1a) and re-enable relative mouse ($08) for TOS Desktop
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

; --- Virtual Paula: update channel d7 (called from Amiga blob +$0aa2) ---
; Inputs: d7.w = channel (0..3), a6 = am_ws ($16720)
;   $0(a6) = volume (0..64), $2(a6) = period, $18(a6) = new instr ($ff = none)
; Must preserve all regs (called inside movem/movem block in blob).
vpaula_update:
        movem.l d0-d3/a0-a2, -(a7)
        move.w  d7, d0
        lsl.w   #5, d0                  ; * 32 (VCH_SIZE)
        lea     vch_table(pc), a1
        adda.w  d0, a1

        ; Volume (clamp 0..64)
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

        ; Period -> 16.16 step @ 12,517 Hz: (4,642,439 / period) << 2
        move.w  $2(a6), d1
        cmp.w   #71, d1
        blt.s   .no_per
        move.l  #4642439, d0
        divu.w  d1, d0
        and.l   #$ffff, d0
        lsl.l   #2, d0
        swap    d0
        move.w  d0, VCH_STEP_INT(a1)
        swap    d0
        move.w  d0, VCH_STEP_FRAC(a1)
.no_per:
        ; Check for new instrument trigger ($18(a6) != $ff)
        moveq   #0, d0
        move.b  $18(a6), d0
        cmp.b   #$ff, d0
        beq.s   .vp_done
        move.b  #$ff, $18(a6)

        lsl.w   #4, d0                  ; * 16 bytes per sample descriptor
        move.l  ptr_am_blob(pc), a2
        move.l  $04f8(a2), a0           ; a0 = am_inst_ptr (INSTR.DA+4 or FLDFX.IN+4)
        move.l  (a0, d0.w), d1
        add.l   a0, d1
        move.l  d1, VCH_SAMP_PTR(a1)
        moveq   #0, d2
        move.w  $c(a0, d0.w), d2        ; len in words
        add.l   d2, d2                  ; len in bytes
        move.l  d2, VCH_SAMP_LEN(a1)

        move.l  $4(a0, d0.w), d1
        add.l   a0, d1
        move.l  d1, VCH_LOOP_PTR(a1)
        moveq   #0, d3
        move.w  $e(a0, d0.w), d3        ; loop len in words
        add.l   d3, d3                  ; loop len in bytes
        move.l  d3, VCH_LOOP_LEN(a1)

        clr.w   VCH_POS_INT(a1)
        clr.w   VCH_POS_FRAC(a1)
        cmp.l   #4, d2
        sle.b   d0
        not.b   d0
        move.b  d0, VCH_ACTIVE(a1)
.vp_done:
        movem.l (a7)+, d0-d3/a0-a2
        rts

; --- Virtual Paula: stop channel d7 (0..3) ---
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

; --- Virtual Paula: stop all 4 channels ---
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

; --- Hook: VBL Audio Tick + Cursor-Tracked 12,517 Hz Stereo DMA Ring Mixer ---
; Replaces jsr $1b4fa in VBL IRQ ($0126a4).
; Tracks live STE DMA hardware playback cursor ($ff8909/$0b/$0d) over a 2000-byte
; (8 x 250B) ring buffer, so audio NEVER glitches or drifts at 50 Hz, 60 Hz, or 71 Hz!
patch_vbl_audio:
        ; Poll Jaguar Joypad Port A ($ffff9200/$ffff9202) on STE / Falcon only
        tst.b   has_jagpad
        beq.s   .vbl_no_jag
        bsr.w   poll_jagpad_ste
.vbl_no_jag:
        ; STE Hardware Scroll: latch VBASE/HSCROLL/LINEWID for the complete 200-line frame
        tst.b   hwscroll_active
        beq.w   .vbl_no_hws
        move.l  disp_vbase(pc), d0
        move.b  d0, d2                  ; LO
        lsr.l   #8, d0
        move.b  d0, d1                  ; MID
        lsr.w   #8, d0                  ; HI
        move.b  d0, $ffff8201.w         ; VBASE HI
        move.b  d1, $ffff8203.w         ; VBASE MID
        move.b  d2, $ffff820d.w         ; VBASE LO (after HI/MID)
        move.b  d0, $ffff8205.w         ; VCOUNT HI (latches THIS frame immediately!)
        move.b  d1, $ffff8207.w         ; VCOUNT MID
        move.b  d2, $ffff8209.w         ; VCOUNT LO
        move.b  disp_hscroll(pc), $ffff8265.w
        move.b  disp_linewid(pc), $ffff820f.w
        ; Consume only a palette published with its completed frame.
        tst.l   disp_palette
        beq.s   .no_palette
        move.l  disp_palette(pc), a0
        movem.l (a0), d0-d7
        movem.l d0-d7, $ffff8240.w
        clr.l   disp_palette
.no_palette:
        bra.s   .vbl_hws_done
.vbl_no_hws:
        tst.b   has_hwscroll
        beq.s   .vbl_hws_done
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
.vbl_hws_done:
        ; One-shot IKBD joystick resync ($16) after any ACIA overrun so a dropped release never sticks
        tst.b   ikbd_need_resync
        beq.s   .no_ikbd_resync
        btst.b  #1, $fffffc00.w
        beq.s   .no_ikbd_resync
        clr.b   ikbd_need_resync
        move.b  #$16, $fffffc02.w
.no_ikbd_resync:
        ; Safe floppy drive deselect (replaces FLO.FIC +$00f2..+$0126 blind $8802 RMW):
        ; Never touch FDC or YM Port A while TOS _flock ($43e.w) or Flood disk_busy is set.
        tst.w   $43e.w
        bne.s   .flop_done
        move.l  ptr_disk_busy(pc), a0
        tst.w   (a0)
        bne.s   .flop_done
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.b  #$0e, $ffff8800.w
        move.b  $ffff8800.w, d0         ; read Port A from $8800 (NOT write-only $8802!)
        move.b  d0, d1
        andi.b  #$06, d1
        cmp.b   #$06, d1
        beq.s   .flop_sr                ; both drives already deselected -> skip FDC touch
        move.w  #$80, $ffff8606.w
        move.w  $ffff8604.w, d1         ; word read of FDC status (never byte $8605)
        btst    #7, d1                  ; Motor On?
        bne.s   .flop_sr
        ori.b   #$06, d0                ; deselect drives A & B, preserving bits 7..3 & 0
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
        ; Atomically read 24-bit live STE DMA playback cursor (guard HI/MID/LO carry)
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
        sub.l   a5, d0                  ; d0 = rd_off (0..1999)
        bmi.s   .rd_clamp0
        cmp.l   #DMA_RING_BYTES, d0
        blt.s   .rd_ok
.rd_clamp0:
        moveq   #0, d0
.rd_ok:
        ; Compute how many 250-byte slots are free behind rd_off (keep 1-slot safety margin)
        move.w  dma_wr_slot(pc), d1
        mulu.w  #250, d1                ; d1 = wr_off (0..1750)
        sub.w   d1, d0                  ; d0 = rd_off - wr_off
        bpl.s   .diff_pos
        addi.w  #DMA_RING_BYTES, d0
.diff_pos:
        ; Fill up to 3 slots (max 750 B) per VBL while d0 >= 250
        moveq   #2, d6                  ; max 3 slots per VBL (dbra)
.slot_lp:
        cmp.w   #250, d0
        blt.s   .vbl_done
        subi.w  #250, d0
        move.w  d0, -(a7)
        move.w  d6, -(a7)

        move.w  dma_wr_slot(pc), d1
        mulu.w  #250, d1
        lea     (a5, d1.w), a4          ; a4 = current 250-byte slot

        tst.b   am_mode
        bne.s   .mix_slot
        ; Silent: clear 250 bytes (62 longs + 1 word)
        move.l  a4, a0
        moveq   #61, d2
.clr_sl:
        clr.l   (a0)+
        dbra    d2, .clr_sl
        clr.w   (a0)
        bra.s   .adv_slot

.mix_slot:
        move.l  a4, -(a7)
        move.l  a5, -(a7)
        bsr.s   run_am_tick
        move.l  4(a7), a4
        bsr.s   mix_125_stereo
        move.l  (a7)+, a5
        addq.l  #4, a7

.adv_slot:
        move.w  dma_wr_slot(pc), d1
        addq.w  #1, d1
        andi.w  #7, d1
        move.w  d1, dma_wr_slot

        move.w  (a7)+, d6
        move.w  (a7)+, d0
        dbra    d6, .slot_lp

.vbl_done:
        rts

; Run 1 tick of Amiga sequencer if $1a(am_ws) != 0
run_am_tick:
        move.l  ptr_am_blob(pc), a0
        lea     $0148(a0), a6           ; a6 = am_ws ($16720)
        tst.b   $1a(a6)
        beq.s   .rat_ret
        sf.b    $1a(a6)
        jsr     $0a66(a0)               ; am_tick_core (saves d0-d7/a0-a5, sets $1a=$ff)
.rat_ret:
        rts

; Mix 125 stereo samples (250 bytes) into a4:
;   Left  (even bytes: a4+0, +2, ...): Ch 0 (replace) + Ch 3 (add)
;   Right (odd  bytes: a4+1, +3, ...): Ch 1 (replace) + Ch 2 (add)
mix_125_stereo:
        cmp.b   #2, am_mode
        beq.s   .mix_sfx_fast

        ; Title Music (am_mode != 2): full stereo
        lea     vch_table(pc), a1       ; Ch 0
        move.l  a4, a3
        bsr.w   mix_ch_replace
        lea     vch_table+3*VCH_SIZE(pc), a1 ; Ch 3
        move.l  a4, a3
        bsr.w   mix_ch_add

        lea     vch_table+1*VCH_SIZE(pc), a1 ; Ch 1
        lea     1(a4), a3
        bsr.w   mix_ch_replace
        lea     vch_table+2*VCH_SIZE(pc), a1 ; Ch 2
        lea     1(a4), a3
        bsr.w   mix_ch_add
        rts

.mix_sfx_fast:
        ; In-game SFX (am_mode == 2): skip silent channels/sides & fast-center-mix active sides
        lea     vch_table(pc), a1
        moveq   #0, d5                  ; bit 0 = L active, bit 1 = R active
        tst.b   VCH_ACTIVE(a1)
        beq.s   .chk_ch3
        cmp.w   #4, VCH_VOL(a1)
        bge.s   .l_act
.chk_ch3:
        tst.b   VCH_ACTIVE+3*VCH_SIZE(a1)
        beq.s   .chk_r
        cmp.w   #4, VCH_VOL+3*VCH_SIZE(a1)
        blt.s   .chk_r
.l_act:
        bset    #0, d5
.chk_r:
        tst.b   VCH_ACTIVE+1*VCH_SIZE(a1)
        beq.s   .chk_ch2
        cmp.w   #4, VCH_VOL+1*VCH_SIZE(a1)
        bge.s   .r_act
.chk_ch2:
        tst.b   VCH_ACTIVE+2*VCH_SIZE(a1)
        beq.s   .chk_any
        cmp.w   #4, VCH_VOL+2*VCH_SIZE(a1)
        blt.s   .chk_any
.r_act:
        bset    #1, d5
.chk_any:
        tst.w   d5
        bne.s   .sfx_has_act
        ; All 4 SFX channels silent -> clear 250 bytes directly
        move.l  a4, a0
        moveq   #61, d2
.sfx_clr_lp:
        clr.l   (a0)+
        dbra    d2, .sfx_clr_lp
        clr.w   (a0)
        rts

.sfx_has_act:
        move.w  d5, -(a7)               ; save active side mask (mix_ch_* clobbers d5)
        btst    #0, d5
        beq.s   .sfx_skip_l
        lea     vch_table(pc), a1       ; Ch 0
        move.l  a4, a3
        bsr.w   mix_ch_replace
        lea     vch_table+3*VCH_SIZE(pc), a1 ; Ch 3
        move.l  a4, a3
        bsr.w   mix_ch_add
.sfx_skip_l:
        move.w  (a7), d5
        btst    #1, d5
        beq.s   .sfx_skip_r
        lea     vch_table+1*VCH_SIZE(pc), a1 ; Ch 1
        lea     1(a4), a3
        bsr.w   mix_ch_replace
        lea     vch_table+2*VCH_SIZE(pc), a1 ; Ch 2
        lea     1(a4), a3
        bsr.w   mix_ch_add
.sfx_skip_r:
        move.w  (a7)+, d5
        move.l  a4, a0
        moveq   #24, d2                 ; 25 * 5 = 125 samples
        cmp.w   #1, d5
        beq.s   .sfx_dup_l
        cmp.w   #2, d5
        beq.s   .sfx_dup_r
        bra.s   .sfx_sum_lr

.sfx_dup_l:
        rept    5
        move.b  (a0), 1(a0)
        addq.l  #2, a0
        endr
        dbra    d2, .sfx_dup_l
        rts

.sfx_dup_r:
        rept    5
        move.b  1(a0), (a0)
        addq.l  #2, a0
        endr
        dbra    d2, .sfx_dup_r
        rts

.sfx_sum_lr:
        ; Both L and R active: 5x unrolled clamped L + R
        move.b  (a0), d0
        ext.w   d0
        move.b  1(a0), d1
        ext.w   d1
        add.w   d1, d0
        cmp.w   #127, d0
        ble.s   .sm_nh1
        moveq   #127, d0
        bra.s   .sm_st1
.sm_nh1:
        cmp.w   #-128, d0
        bge.s   .sm_st1
        moveq   #-128, d0
.sm_st1:
        move.b  d0, (a0)+
        move.b  d0, (a0)+

        move.b  (a0), d0
        ext.w   d0
        move.b  1(a0), d1
        ext.w   d1
        add.w   d1, d0
        cmp.w   #127, d0
        ble.s   .sm_nh2
        moveq   #127, d0
        bra.s   .sm_st2
.sm_nh2:
        cmp.w   #-128, d0
        bge.s   .sm_st2
        moveq   #-128, d0
.sm_st2:
        move.b  d0, (a0)+
        move.b  d0, (a0)+

        move.b  (a0), d0
        ext.w   d0
        move.b  1(a0), d1
        ext.w   d1
        add.w   d1, d0
        cmp.w   #127, d0
        ble.s   .sm_nh3
        moveq   #127, d0
        bra.s   .sm_st3
.sm_nh3:
        cmp.w   #-128, d0
        bge.s   .sm_st3
        moveq   #-128, d0
.sm_st3:
        move.b  d0, (a0)+
        move.b  d0, (a0)+

        move.b  (a0), d0
        ext.w   d0
        move.b  1(a0), d1
        ext.w   d1
        add.w   d1, d0
        cmp.w   #127, d0
        ble.s   .sm_nh4
        moveq   #127, d0
        bra.s   .sm_st4
.sm_nh4:
        cmp.w   #-128, d0
        bge.s   .sm_st4
        moveq   #-128, d0
.sm_st4:
        move.b  d0, (a0)+
        move.b  d0, (a0)+

        move.b  (a0), d0
        ext.w   d0
        move.b  1(a0), d1
        ext.w   d1
        add.w   d1, d0
        cmp.w   #127, d0
        ble.s   .sm_nh5
        moveq   #127, d0
        bra.s   .sm_st5
.sm_nh5:
        cmp.w   #-128, d0
        bge.s   .sm_st5
        moveq   #-128, d0
.sm_st5:
        move.b  d0, (a0)+
        move.b  d0, (a0)+
        dbra    d2, .sfx_sum_lr
        rts

; Mix 125 samples from channel a1 into stride-2 buffer a3 (REPLACE)
mix_ch_replace:
        tst.b   VCH_ACTIVE(a1)
        beq.w   .mcr_zero
        move.w  VCH_VOL(a1), d0
        lsr.w   #2, d0                  ; 0..16 -> clamp 0..15
        beq.w   .mcr_zero
        cmp.w   #15, d0
        ble.s   .mcr_vok
        moveq   #15, d0
.mcr_vok:
        lsl.w   #8, d0                  ; * 256
        move.l  vol_tbl_ptr(pc), a2
        adda.w  d0, a2                  ; a2 = vol_tbl[lvl]

        move.l  VCH_SAMP_PTR(a1), a0
        move.w  VCH_POS_FRAC(a1), d0
        move.w  VCH_STEP_FRAC(a1), d1
        move.w  VCH_POS_INT(a1), d2
        move.w  VCH_STEP_INT(a1), d3
        move.l  VCH_SAMP_LEN(a1), d5    ; d5.w = samp_len (< 32KB)
        moveq   #0, d4

        ; Fast path check: if pos_int + 125*(step_int+1) < samp_len, NO bounds check!
        move.w  d3, d6
        addq.w  #1, d6
        mulu.w  #125, d6
        add.w   d2, d6
        bcs.s   .mcr_slow               ; unsigned overflow -> slow
        cmp.w   d5, d6
        bhs.s   .mcr_slow

        ; --- FAST UNROLLED LOOP (5x unrolled x 25 = 125 samples, ZERO bounds checks!) ---
        moveq   #24, d7
.mcr_fast:
        rept    5
        move.b  (a0, d2.w), d4
        move.b  (a2, d4.w), (a3)
        addq.l  #2, a3
        add.w   d1, d0
        addx.w  d3, d2
        endr
        dbra    d7, .mcr_fast

        move.w  d0, VCH_POS_FRAC(a1)
        move.w  d2, VCH_POS_INT(a1)
        rts

.mcr_zero:
        moveq   #24, d7
.mcr_zlp:
        rept    5
        clr.b   (a3)
        addq.l  #2, a3
        endr
        dbra    d7, .mcr_zlp
        rts

.mcr_slow:
        moveq   #124, d7
.mcr_slp:
        cmp.w   d5, d2
        blo.s   .mcr_ok
        ; Handle loop or stop
        move.l  VCH_LOOP_LEN(a1), d6
        cmp.l   #4, d6
        ble.s   .mcr_stop
        sub.w   d5, d2
        move.l  VCH_LOOP_PTR(a1), a0
        move.l  a0, VCH_SAMP_PTR(a1)
        move.l  d6, d5
        move.l  d6, VCH_SAMP_LEN(a1)
        cmp.w   d5, d2
        blo.s   .mcr_ok
        moveq   #0, d2
.mcr_ok:
        move.b  (a0, d2.w), d4
        move.b  (a2, d4.w), (a3)
        addq.l  #2, a3
        add.w   d1, d0
        addx.w  d3, d2
        dbra    d7, .mcr_slp
        move.w  d0, VCH_POS_FRAC(a1)
        move.w  d2, VCH_POS_INT(a1)
        rts

.mcr_stop:
        clr.b   VCH_ACTIVE(a1)
.mcr_rem:
        clr.b   (a3)
        addq.l  #2, a3
        dbra    d7, .mcr_rem
        rts

; Mix 125 samples from channel a1 into stride-2 buffer a3 (ADD)
mix_ch_add:
        tst.b   VCH_ACTIVE(a1)
        beq.w   .mca_ret
        move.w  VCH_VOL(a1), d0
        lsr.w   #2, d0
        beq.w   .mca_ret
        cmp.w   #15, d0
        ble.s   .mca_vok
        moveq   #15, d0
.mca_vok:
        lsl.w   #8, d0
        move.l  vol_tbl_ptr(pc), a2
        adda.w  d0, a2

        move.l  VCH_SAMP_PTR(a1), a0
        move.w  VCH_POS_FRAC(a1), d0
        move.w  VCH_STEP_FRAC(a1), d1
        move.w  VCH_POS_INT(a1), d2
        move.w  VCH_STEP_INT(a1), d3
        move.l  VCH_SAMP_LEN(a1), d5
        moveq   #0, d4

        move.w  d3, d6
        addq.w  #1, d6
        mulu.w  #125, d6
        add.w   d2, d6
        bcs.s   .mca_slow
        cmp.w   d5, d6
        bhs.s   .mca_slow

        ; --- FAST UNROLLED LOOP (5x unrolled x 25 = 125 samples) ---
        moveq   #24, d7
.mca_fast:
        rept    5
        move.b  (a0, d2.w), d4
        move.b  (a2, d4.w), d6
        add.b   d6, (a3)
        addq.l  #2, a3
        add.w   d1, d0
        addx.w  d3, d2
        endr
        dbra    d7, .mca_fast

        move.w  d0, VCH_POS_FRAC(a1)
        move.w  d2, VCH_POS_INT(a1)
.mca_ret:
        rts

.mca_slow:
        moveq   #124, d7
.mca_slp:
        cmp.w   d5, d2
        blo.s   .mca_ok
        move.l  VCH_LOOP_LEN(a1), d6
        cmp.l   #4, d6
        ble.s   .mca_stop
        sub.w   d5, d2
        move.l  VCH_LOOP_PTR(a1), a0
        move.l  a0, VCH_SAMP_PTR(a1)
        move.l  d6, d5
        move.l  d6, VCH_SAMP_LEN(a1)
        cmp.w   d5, d2
        blo.s   .mca_ok
        moveq   #0, d2
.mca_ok:
        move.b  (a0, d2.w), d4
        move.b  (a2, d4.w), d6
        add.b   d6, (a3)
        addq.l  #2, a3
        add.w   d1, d0
        addx.w  d3, d2
        dbra    d7, .mca_slp
        move.w  d0, VCH_POS_FRAC(a1)
        move.w  d2, VCH_POS_INT(a1)
        rts

.mca_stop:
        clr.b   VCH_ACTIVE(a1)
        rts

; ============================================================================
; 8. Zero-Lag IKBD Event-Mode ISR (replaces $0127f0)
;    Works with IKBD $14 (Joystick Event Reporting) so Joy 1 changes ($ff, byte)
;    update $26a68 immediately (~2.5ms) with zero 1-frame ($16) polling lag.
;    Drains ACIA in a loop, resyncs on OVRN, and drains MIDI ACIA if needed.
; ============================================================================
patch_ikbd_isr:
        movem.l d0-d2/a0-a1, -(a7)
        lea     $fffffc00.w, a1
.ikbd_loop:
        move.b  (a1), d2                ; ACIA status
        andi.b  #$21, d2                ; RDRF or latched overrun requires a data read
        beq.w   .ikbd_drain_midi
        move.b  2(a1), d0               ; read ACIA data (also clears OVRN)
        btst    #5, d2                  ; OVRN?
        beq.s   .no_ovrn
        clr.b   ikbd_state              ; resync packet state on overrun
        st.b    ikbd_need_resync        ; schedule 1-shot $16 joystick interrogate in VBL
        bra.s   .ikbd_loop              ; discard ambiguous byte, VBL will request both ports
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
        move.b  d0, (a0)                ; live Joy 1 state -> $26a68
        clr.b   ikbd_state
        bra.s   .ikbd_loop

.state_skip1:
        clr.b   ikbd_state              ; discard Joy 0 byte
        bra.s   .ikbd_loop

.state_fd_joy0:
        move.b  #1, ikbd_state          ; $fd reply: discard Joy 0, next byte is Joy 1
        bra.s   .ikbd_loop

.state_idle:
        cmp.b   #$f6, d0
        blo.s   .is_key
        cmp.b   #$ff, d0
        beq.s   .hdr_ff                 ; Joy 1 event (1 byte)
        cmp.b   #$fe, d0
        beq.s   .hdr_fe                 ; Joy 0 event (1 byte)
        cmp.b   #$fd, d0
        beq.s   .hdr_fd                 ; Joy interrogate reply (joy0, joy1)
        cmp.b   #$fc, d0
        beq.s   .hdr_fc                 ; Clock (6 bytes)
        cmp.b   #$f7, d0
        beq.s   .hdr_f7                 ; Abs mouse (5 bytes)
        cmp.b   #$f6, d0
        beq.s   .hdr_f6                 ; Status (7 bytes)
        move.b  #5, ikbd_state          ; $f8..$fb rel mouse (2 bytes)
        bra.w   .ikbd_loop
.hdr_ff:
        move.b  #1, ikbd_state
        bra.w   .ikbd_loop
.hdr_fe:
        move.b  #2, ikbd_state
        bra.w   .ikbd_loop
.hdr_fd:
        move.b  #3, ikbd_state
        bra.w   .ikbd_loop
.hdr_fc:
        move.b  #9, ikbd_state
        bra.w   .ikbd_loop
.hdr_f7:
        move.b  #8, ikbd_state
        bra.w   .ikbd_loop
.hdr_f6:
        move.b  #10, ikbd_state
        bra.w   .ikbd_loop

.is_key:
        move.l  ptr_orig_kbd_key(pc), a0
        jsr     (a0)                    ; Flood's keyboard scancode handler ($012844)
        bra.w   .ikbd_loop

.ikbd_drain_midi:
        move.b  $fffffc04.w, d2
        andi.b  #$21, d2                ; clear MIDI overruns on shared GPIP4 too
        beq.s   .chk_gpip4
        tst.b   $fffffc06.w
        bra.s   .ikbd_drain_midi
.chk_gpip4:
        btst.b  #4, $fffffa01.w         ; GPIP4 is falling-edge triggered; loop if still low!
        beq.w   .ikbd_loop
        move.b  #$bf, $fffffa11.w       ; atomically clear MFP ISRB bit 6
        movem.l (a7)+, d0-d2/a0-a1
        rte

; ============================================================================
; 9. Staircase Walk-Animation Anti-Aliasing Fix (replaces text+$ae4e = $01d3c4)
;    In original Flood, anim_frame ($1e7ae) keeps ticking modulo 4 every 2 frames
;    (8-frame period) even while falling in dry mid-air when Quiffy's sprite is
;    frozen. Walking down 1-tile-drop, 2-tile-wide stairs also has an exact 8-frame
;    period (6 frames falling + 2 frames on step), aliasing anim_frame back to the
;    same value on every step so Quiffy slides down frozen in one frame!
;    Fix: pause anim_frame while in dry mid-air (surf.b == 0 && water_depth == 0).
; ============================================================================
patch_anim_step:
        move.l  ptr_surf_bits(pc), a0
        tst.b   1(a0)                   ; ($1e7be).b != 0 (touching surface)?
        bne.s   .do_anim_step
        move.l  d0, -(a7)
        move.l  ptr_water_depth(pc), a0
        jsr     (a0)                    ; sub_01a192(d1=px, d2=py) -> d0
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
; 10. STE 50 Hz Hardware Scrolling + Buffered HUD + 50 Hz Interpolation
; ============================================================================
RING_STRIDE     equ     176             ; 22 tiles x 8 bytes
RING_ROW_BYTES  equ     2816            ; 16 lines x 176 bytes
RING_HALF       equ     36608           ; 13 rows x 16 lines x 176 bytes (208 lines)
RING_BUF_BYTES  equ     74624           ; 424 lines x 176 bytes (26 rows + 8 guard lines)
MAX_HWS_SPR     equ     96

; Disable hardware scroll mode & restore normal ST screen registers
hwscroll_disable:
        clr.b   hwscroll_active
        clr.l   disp_palette
        clr.l   next_palette
        clr.b   hws_pending_swap
        clr.w   hws_25hz_hold
        clr.l   hws_logic_vbl
        tst.b   has_hwscroll
        beq.s   .hwd_ret
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        clr.b   $ffff8265.w             ; HSCROLL = 0
        clr.b   $ffff820f.w             ; LINEWID = 0
        move.l  ptr_frontbuf(pc), a0
        move.l  (a0), d0
        move.b  d0, d1
        lsr.l   #8, d0
        move.b  d0, $ffff8203.w
        lsr.w   #8, d0
        move.b  d0, $ffff8201.w
        move.b  d1, $ffff820d.w
        move.w  (a7)+, sr
.hwd_ret:
        rts

; Hook at $01353a (replaces jsr $af1e before mid-game level disk load)
patch_load_level_hook:
        clr.b   bg_valid                ; same tileset address can hold different data
        tst.b   hwscroll_active
        beq.w   .load
        movem.l d0-d7/a0-a6, -(a7)
        bsr.w   hws_wait_pending_vbl
        ; Neither linear buffer is guaranteed to contain title pixels. Prepare
        ; the current one off screen while the Shifter still reads the ring.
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
        moveq   #0, d0
        move.b  disp_hscroll(pc), d0
        bsr.w   blit_ring_to_160
.publish:
        clr.b   next_hscroll
        clr.b   next_linewid
        bsr.w   hws_wait_1vbl_and_publish
        bsr.w   hwscroll_disable
        movem.l (a7)+, d0-d7/a0-a6
.load:
        move.l  ptr_orig_load_level(pc), a0
        jsr     (a0)
        st.b    ikbd_need_resync        ; resync joystick after disk I/O (catches missed releases)
        rts

; Hook at $01dbde (sprite draw entry: stack 4(sp)=id.w, 6(sp)=x.w, 8(sp)=y.w)
patch_spr_entry:
        tst.b   hwscroll_active
        bne.s   .rec_spr
        movem.l d1-d7/a0-a3, -(a7)
        movem.w $32(a7), d0-d1
        move.l  ptr_orig_spr_cont(pc), a0
        jmp     (a0)
.rec_spr:
        move.w  spr_curr_cnt(pc), d0
        cmp.w   #MAX_HWS_SPR, d0
        bge.s   .rec_full
        addq.w  #1, spr_curr_cnt
        lsl.w   #3, d0                  ; 8 bytes per entry: id.w, x.w, y.w, pad.w
        move.l  a0, -(a7)
        lea     spr_curr(pc), a0
        adda.w  d0, a0
        move.w  8(a7), (a0)+            ; id
        move.w  10(a7), (a0)+           ; world_x
        move.w  12(a7), (a0)+           ; world_y
        clr.w   (a0)
        move.l  (a7)+, a0
.rec_full:
        rts

; Hook at $013582 (replaces jsr $12702; 1 .l palette arg on stack at 4(sp))
patch_hwscroll_flip:
        tst.b   hwscroll_active
        bne.s   .hws_2sub
        ; The old frame ends at $100c after $0fc4 loads the next level.
        ; Its back buffer is stale. Leave the new palette queued for rendering.
        tst.b   has_hwscroll
        beq.s   .software_flip
        rts
.software_flip:
        move.l  ptr_orig_flip(pc), a0
        jmp     (a0)

.hws_2sub:
        movem.l d0-d7/a0-a6, -(a7)

        ; Apply pending palette update from ($01274e).w (orig_flip+$4c), table at orig_flip+$4e
        move.l  ptr_orig_flip(pc), a0
        lea     $4c(a0), a0
        move.w  (a0), d0
        bmi.s   .hws_no_pal
        lea     2(a0, d0.w), a1
        move.l  a1, next_palette
        move.w  #$ffff, (a0)
        clr.b   hw_bg_valid0
        clr.b   hw_bg_valid1
.hws_no_pal:
        bsr.w   hws_wait_pending_vbl
        tst.w   d0
        beq.s   .hws_chk_hold
        move.w  #25, hws_25hz_hold      ; overran 1 VBL -> hold steady 25 fps for 1.0s
        bra.s   .hws_skip_sf1
.hws_chk_hold:
        tst.w   hws_25hz_hold
        beq.s   .hws_do_sf1
        subq.w  #1, hws_25hz_hold
        bra.s   .hws_skip_sf1
.hws_do_sf1:

        ; --- Sub-frame 1 (t = 0.5, interpolated sprites & 50 Hz damped camera) ---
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
        moveq   #1, d7                  ; d7 = 1 (interpolated sprites)
        bsr.w   render_hws_subframe
        bsr.w   hws_wait_1vbl_and_publish
        bra.s   .hws_do_sf2

.hws_skip_sf1:
        ; Logic/render overran 1 VBL: keep camera damping pace, skip Sub-frame 1 (25 fps fallback)
        move.w  curr_px(pc), d0
        subi.w  #152, d0
        move.w  curr_py(pc), d1
        subi.w  #80, d1
        bsr.w   step_smooth_camera

.hws_do_sf2:
        ; --- Sub-frame 2 (t = 1.0, exact sprites & 50 Hz damped camera) ---
        move.w  curr_px(pc), d0
        subi.w  #152, d0
        move.w  curr_py(pc), d1
        subi.w  #80, d1
        bsr.w   step_smooth_camera
        moveq   #0, d7                  ; d7 = 0 (exact sprites)
        bsr.w   render_hws_subframe
        ; Enforce minimum 2 VBLs per logic tick; if total tick > 2 VBLs, engage 25 fps hold!
        move.l  ptr_vbl_cnt(pc), a0
        move.l  hws_logic_vbl(pc), d1
        beq.s   .hws_pace_ok            ; first frame: initialize clock without false overrun
        addq.l  #2, d1
        move.l  (a0), d0
        sub.l   d1, d0
        bgt.s   .hws_overran
.hws_pace_lp:
        move.l  (a0), d0
        sub.l   d1, d0
        blt.s   .hws_pace_lp
        bra.s   .hws_pace_ok
.hws_overran:
        move.w  #25, hws_25hz_hold
.hws_pace_ok:
        move.l  (a0), hws_logic_vbl
        bsr.w   hws_publish_async

        ; Swap Flood frontbuf <-> backbuf (without overwriting $ffff8200.l) and clear VBL flag
        move.l  ptr_frontbuf(pc), a0
        move.l  ptr_backbuf(pc), a1
        move.l  (a0), d0
        move.l  (a1), (a0)
        move.l  d0, (a1)
        move.l  ptr_vbl_flag(pc), a0
        clr.w   (a0)

        ; Copy spr_curr -> spr_prev, curr_px/y -> prev_px/y
        move.w  spr_curr_cnt(pc), d0
        move.w  d0, spr_prev_cnt
        beq.s   .no_spr_cp
        subq.w  #1, d0
        lea     spr_curr(pc), a0
        lea     spr_prev(pc), a1
.cp_spr:
        move.l  (a0)+, (a1)+
        move.l  (a0)+, (a1)+
        dbra    d0, .cp_spr
.no_spr_cp:
        clr.w   spr_curr_cnt
        move.w  curr_px(pc), prev_px
        move.w  curr_py(pc), prev_py

        movem.l (a7)+, d0-d7/a0-a6
        rts

; Hook at $013560 (replaces jsr $14bb4 when $1d6a4 == 9: level start / transporter dissolve)
patch_hwscroll_dissolve:
        tst.b   hwscroll_active
        bne.s   .hws_dis
        move.l  ptr_orig_dissolve(pc), a0
        jmp     (a0)

.hws_dis:
        movem.l d0-d7/a0-a6, -(a7)

        ; Apply pending palette update from ($01274e).w (orig_flip+$4c), table at orig_flip+$4e
        move.l  ptr_orig_flip(pc), a0
        lea     $4c(a0), a0
        move.w  (a0), d0
        bmi.s   .dis_no_pal
        movem.l 2(a0, d0.w), d0-d7
        movem.l d0-d7, $ffff8240.w
        move.w  #$ffff, (a0)
.dis_no_pal:
        bsr.w   hws_wait_pending_vbl

        ; Prepare frontbuf as the "from" screen:
        ; On Frame 1 of a session (both hw_bg_valid0/1 == 0), frontbuf already holds the
        ; Loading/Title screen and disp_vbase is already frontbuf.
        tst.b   hw_bg_valid0
        bne.s   .dis_copy_from
        tst.b   hw_bg_valid1
        beq.s   .dis_from_ready
.dis_copy_from:
        move.l  disp_vbase(pc), a0
        move.l  ptr_frontbuf(pc), a1
        move.l  (a1), a1
        moveq   #0, d0
        move.b  disp_hscroll(pc), d0
        bsr.w   blit_ring_to_160

        ; Switch live display atomically to frontbuf and wait 1 VBL to latch
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.l  ptr_frontbuf(pc), a0
        move.l  (a0), disp_vbase
        clr.b   disp_hscroll
        clr.b   disp_linewid
        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), d1
        move.w  (a7)+, sr
.dis_w1:
        cmp.l   (a0), d1
        beq.s   .dis_w1

.dis_from_ready:
        ; Snap camera to destination coordinates and render destination into cur_pf_back
        clr.b   cam_valid
        move.w  curr_px(pc), d0
        subi.w  #152, d0
        move.w  curr_py(pc), d1
        subi.w  #80, d1
        bsr.w   step_smooth_camera
        moveq   #0, d7                  ; exact sprites
        bsr.w   render_hws_subframe

        ; Copy destination view from cur_pf_back (next_vbase, next_hscroll) -> backbuf
        move.l  next_vbase(pc), a0
        move.l  ptr_backbuf(pc), a1
        move.l  (a1), a1
        moveq   #0, d0
        move.b  next_hscroll(pc), d0
        bsr.w   blit_ring_to_160

        ; Run Bullfrog's authentic LCG pixel dissolve (backbuf -> live frontbuf)
        move.l  ptr_orig_dissolve(pc), a0
        jsr     (a0)

        ; Hand display back to cur_pf_back cleanly on next VBL
        bsr.w   hws_wait_1vbl_and_publish

        ; Sync frame state (do NOT swap frontbuf <-> backbuf, matching $01356c)
        move.l  ptr_vbl_flag(pc), a0
        clr.w   (a0)
        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), last_frame_vbl
        move.l  (a0), hws_logic_vbl
        clr.w   hws_25hz_hold

        move.w  spr_curr_cnt(pc), d0
        move.w  d0, spr_prev_cnt
        beq.s   .dis_no_spr
        subq.w  #1, d0
        lea     spr_curr(pc), a0
        lea     spr_prev(pc), a1
.dis_cp_spr:
        move.l  (a0)+, (a1)+
        move.l  (a0)+, (a1)+
        dbra    d0, .dis_cp_spr
.dis_no_spr:
        clr.w   spr_curr_cnt
        move.w  curr_px(pc), prev_px
        move.w  curr_py(pc), prev_py

        movem.l (a7)+, d0-d7/a0-a6
        rts

; Blit 320x192 view from ring buffer a0 (stride 176, fine_x in d0.w) -> a1 (stride 160)
blit_ring_to_160:
        movem.l d0-d3/d7/a0-a1/a4, -(a7)
        lea     BLT_BASE.w, a4
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #$0203, BLT_HOP(a4)
        moveq   #$ffffffc0, d7

        andi.w  #$f, d0
        bne.s   .br_shifted

        ; fine_x == 0: 32 chunks x 6 lines (~0.48ms HOG burst, IKBD-safe)
        move.w  #2, BLT_SRC_XINC(a4)
        move.w  #18, BLT_SRC_YINC(a4)   ; 176 - 79*2 = 18
        move.w  #2, BLT_DST_XINC(a4)
        move.w  #2, BLT_DST_YINC(a4)    ; 160 - 79*2 = 2
        move.w  #80, BLT_XCOUNT(a4)
        clr.b   BLT_SKEW(a4)
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        moveq   #31, d3
.br_unsh_lp:
        move.w  #6, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)
        dbra    d3, .br_unsh_lp
        bra.s   .br_done

.br_shifted:
        ; fine_x = 1..15: 4 bitplane passes x 12 chunks x 16 lines (~0.33ms HOG burst)
        moveq   #16, d1
        sub.w   d0, d1
        ori.b   #$80, d1                ; FXSR | (16 - fine_x)
        move.b  d1, BLT_SKEW(a4)
        move.w  #8, BLT_SRC_XINC(a4)
        move.w  #16, BLT_SRC_YINC(a4)   ; 176 - 20*8 = 16 (FXSR=1 reads 21 words)
        move.w  #8, BLT_DST_XINC(a4)
        move.w  #8, BLT_DST_YINC(a4)    ; 160 - 19*8 = 8
        move.w  #20, BLT_XCOUNT(a4)

        moveq   #3, d2                  ; 4 bitplanes
.br_plane_lp:
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        moveq   #11, d3                 ; 12 chunks x 16 lines = 192 lines
.br_chunk_lp:
        move.w  #16, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)
        dbra    d3, .br_chunk_lp
        addq.l  #2, a0
        addq.l  #2, a1
        dbra    d2, .br_plane_lp

.br_done:
        movem.l (a7)+, d0-d3/d7/a0-a1/a4
        rts
hws_wait_1vbl_and_publish:
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.l  next_palette(pc), disp_palette
        clr.l   next_palette
        move.l  next_vbase(pc), disp_vbase
        move.b  next_hscroll(pc), disp_hscroll
        move.b  next_linewid(pc), disp_linewid
        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), d1                ; snapshot VBL count BEFORE releasing IRQs
        move.w  (a7)+, sr
.wv_lp:
        cmp.l   (a0), d1                ; wait until VBL actually fires & latches disp_vbase!
        beq.s   .wv_lp
        eor.b   #1, pf_front_idx        ; NOW the old front buffer is 100% off-screen!
        rts

; Publish Sub-frame 2 registers asynchronously; next game logic tick runs in parallel!
hws_publish_async:
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.l  next_palette(pc), disp_palette
        clr.l   next_palette
        move.l  next_vbase(pc), disp_vbase
        move.b  next_hscroll(pc), disp_hscroll
        move.b  next_linewid(pc), disp_linewid
        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), hws_pending_vbl
        st.b    hws_pending_swap
        move.w  (a7)+, sr
        rts

; Wait for Sub-frame 2's published VBL to latch before touching the old front buffer
; Returns d0.w = 0 if on time, 1 if VBL already fired while logic ran (adaptive skip)
hws_wait_pending_vbl:
        moveq   #0, d0
        tst.b   hws_pending_swap
        beq.s   .wpv_ret
        move.l  ptr_vbl_cnt(pc), a0
        move.l  hws_pending_vbl(pc), d1
        cmp.l   (a0), d1
        bne.s   .wpv_late
.wpv_lp:
        cmp.l   (a0), d1
        beq.s   .wpv_lp
        bra.s   .wpv_done
.wpv_late:
        moveq   #1, d0
.wpv_done:
        eor.b   #1, pf_front_idx
        clr.b   hws_pending_swap
.wpv_ret:
        rts

; Smooth 50 Hz 1-pixel damped camera: d0 = target_x, d1 = target_y
step_smooth_camera:
        tst.w   d0
        bpl.s   .tx_ge0
        moveq   #0, d0
.tx_ge0:
        move.l  ptr_max_scroll_x(pc), a0
        cmp.w   (a0), d0
        ble.s   .tx_ok
        move.w  (a0), d0
.tx_ok:
        tst.w   d1
        bpl.s   .ty_ge0
        moveq   #0, d1
.ty_ge0:
        move.l  ptr_max_scroll_y(pc), a0
        cmp.w   (a0), d1
        ble.s   .ty_ok
        move.w  (a0), d1
.ty_ok:
        tst.b   cam_valid
        beq.s   .cam_snap
        move.w  d0, d2
        sub.w   cam_x(pc), d2
        move.w  d2, d4
        bpl.s   .dx_p
        neg.w   d4
.dx_p:
        cmp.w   #96, d4
        bgt.s   .cam_snap
        move.w  d1, d3
        sub.w   cam_y(pc), d3
        move.w  d3, d4
        bpl.s   .dy_p
        neg.w   d4
.dy_p:
        cmp.w   #96, d4
        bgt.s   .cam_snap

        ; Ease X
        tst.w   d2
        beq.s   .ease_y
        move.w  d2, d4
        asr.w   #2, d4
        bne.s   .sx_nz
        moveq   #1, d4
        tst.w   d2
        bpl.s   .sx_nz
        moveq   #-1, d4
.sx_nz:
        cmp.w   #4, d4
        ble.s   .sx_hi
        moveq   #4, d4
.sx_hi:
        cmp.w   #-4, d4
        bge.s   .sx_lo
        moveq   #-4, d4
.sx_lo:
        add.w   d4, cam_x

.ease_y:
        tst.w   d3
        beq.s   .cam_store
        move.w  d3, d4
        asr.w   #2, d4
        bne.s   .sy_nz
        moveq   #1, d4
        tst.w   d3
        bpl.s   .sy_nz
        moveq   #-1, d4
.sy_nz:
        cmp.w   #6, d4
        ble.s   .sy_hi
        moveq   #6, d4
.sy_hi:
        cmp.w   #-6, d4
        bge.s   .sy_lo
        moveq   #-6, d4
.sy_lo:
        add.w   d4, cam_y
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

; Render one 50 Hz subframe into back pf_buf (d7 = 1 interp, 0 exact)
render_hws_subframe:
        move.w  d7, -(a7)
        ; Select back buffer & per-buffer metadata
        tst.b   pf_front_idx
        bne.s   .back_is_0
        move.l  pf_buf1(pc), a5
        lea     dirty_cnt1(pc), a0
        move.l  a0, cur_dirty_cnt_p
        lea     dirty_arr1(pc), a0
        move.l  a0, cur_dirty_arr_p
        lea     wstate1(pc), a0
        move.l  a0, cur_wstate_p
        lea     hw_bg_valid1(pc), a0
        move.l  a0, cur_bg_valid_p
        lea     hw_last_tset1(pc), a0
        move.l  a0, cur_last_tset_p
        lea     hw_last_cx1(pc), a0
        move.l  a0, cur_last_cx_p
        lea     hw_last_cy1(pc), a0
        move.l  a0, cur_last_cy_p
        lea     hw_map_copy1(pc), a0
        move.l  a0, cur_map_copy_p
        lea     anim_cnt1(pc), a0
        move.l  a0, cur_anim_cnt_p
        lea     anim_list1(pc), a0
        move.l  a0, cur_anim_list_p
        bra.s   .got_back
.back_is_0:
        move.l  pf_buf0(pc), a5
        lea     dirty_cnt0(pc), a0
        move.l  a0, cur_dirty_cnt_p
        lea     dirty_arr0(pc), a0
        move.l  a0, cur_dirty_arr_p
        lea     wstate0(pc), a0
        move.l  a0, cur_wstate_p
        lea     hw_bg_valid0(pc), a0
        move.l  a0, cur_bg_valid_p
        lea     hw_last_tset0(pc), a0
        move.l  a0, cur_last_tset_p
        lea     hw_last_cx0(pc), a0
        move.l  a0, cur_last_cx_p
        lea     hw_last_cy0(pc), a0
        move.l  a0, cur_last_cy_p
        lea     hw_map_copy0(pc), a0
        move.l  a0, cur_map_copy_p
        lea     anim_cnt0(pc), a0
        move.l  a0, cur_anim_cnt_p
        lea     anim_list0(pc), a0
        move.l  a0, cur_anim_list_p
.got_back:
        move.l  a5, cur_pf_back

        ; Compute cx, cy, fine_x, y_mod, vbase_off
        moveq   #0, d0
        move.w  cam_x(pc), d0
        move.w  d0, d1
        andi.w  #$f, d1
        move.b  d1, next_hscroll
        tst.w   d1
        beq.s   .lw_4
        move.b  #4, next_linewid        ; 168 + 8 = 176
        bra.s   .lw_ok
.lw_4:
        move.b  #8, next_linewid        ; 160 + 16 = 176
.lw_ok:
        lsr.w   #4, d0
        move.w  d0, cur_cx

        move.w  cam_y(pc), d1
        move.w  d1, d2
        lsr.w   #4, d1
        move.w  d1, cur_cy
        ; y_mod = cam_y % 208
        ext.l   d2
        divu.w  #208, d2
        swap    d2                      ; d2.w = cam_y % 208
        move.w  d2, cur_ymod
        mulu.w  #RING_STRIDE, d2
        andi.l  #$ffff, d0
        lsl.w   #3, d0                  ; cx * 8
        add.l   d0, d2
        move.l  d2, cur_vbase_off
        move.l  cur_pf_back(pc), a0
        adda.l  d2, a0
        move.l  a0, next_vbase

        ; 1. Restore previous dirty rects on cur_pf_back from bg_ring
        bsr.w   restore_hud
        bsr.w   restore_dirty_rects
        ; 2. Incremental background & animated/changed tile updates (into bg_ring, pf_buf0, pf_buf1)
        move.w  (a7), d7                ; d7 = 1 (subframe 1) or 0 (subframe 2)
        bsr.w   update_ring_bg
        ; 3. Aligned water overlay on cur_pf_back
        bsr.w   update_ring_water
        ; 4. Draw sprites (interpolated if d7 != 0, exact if d7 == 0)
        move.w  (a7)+, d7
        bsr.w   draw_sprites_hws
        ; 5. Re-apply translucent water over sprite dirty rects so underwater sprites sit behind water
        bsr.w   overlay_water_on_sprites
        bra.w   draw_hud

; Keep the HUD in the same scanout as the playfield. No raster interrupt,
; beam polling or writes to the live buffer. Undo the overlay BEFORE dirty
; sprite restoration, including when the camera crosses the ring seam.
hud_slot:
        lea     hud_save1(pc), a2
        tst.b   pf_front_idx
        beq.s   .selected
        lea     hud_save0(pc), a2
.selected:
        lea     BLT_BASE.w, a4
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #$0203, BLT_HOP(a4)
        move.w  #2, BLT_SRC_XINC(a4)
        move.w  #2, BLT_DST_XINC(a4)
        move.w  #84, BLT_XCOUNT(a4)
        clr.b   BLT_SKEW(a4)
        rts

restore_hud:
        bsr.s   hud_slot
        tst.l   (a2)
        beq.s   .done
        move.l  (a2), a1
        lea     4(a2), a0
        move.w  #2, BLT_SRC_YINC(a4)
        move.w  #10, BLT_DST_YINC(a4)
        bra.s   copy_hud_strip
.done:
        rts

; Two 336-word copies keep individual HOG intervals below 0.5 ms.
copy_hud_strip:
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        rept    2
        move.w  #4, BLT_YCOUNT(a4)
        move.b  #$c0, BLT_LINE_NUM(a4)
        endr
        rts

draw_hud:
        bsr.w   hud_slot
        move.l  next_vbase(pc), a0
        adda.l  #192*RING_STRIDE, a0
        move.l  a0, (a2)
        lea     4(a2), a1
        move.w  #10, BLT_SRC_YINC(a4)
        move.w  #2, BLT_DST_YINC(a4)
        bsr.s   copy_hud_strip

        ; The original renderer has drawn this tick's HUD into backbuf.
        ; Shift right by the exact amount the Shifter will discard on the
        ; left. NFSR supplies the spill word without reading past line 199.
        move.l  ptr_backbuf(pc), a0
        move.l  (a0), a0
        lea     $7800(a0), a0
        move.l  (a2), a1
        move.b  next_hscroll(pc), d0
        bne.s   .shift
        move.w  #80, BLT_XCOUNT(a4)
        move.w  #2, BLT_SRC_YINC(a4)
        move.w  #18, BLT_DST_YINC(a4)
        bra.s   copy_hud_strip
.shift:
        ori.b   #$40, d0
        move.b  d0, BLT_SKEW(a4)
        move.w  #8, BLT_SRC_XINC(a4)
        move.w  #8, BLT_DST_XINC(a4)
        move.w  #8, BLT_SRC_YINC(a4)
        move.w  #16, BLT_DST_YINC(a4)
        move.w  #21, BLT_XCOUNT(a4)
        moveq   #3, d0
.plane:
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        move.w  #8, BLT_YCOUNT(a4)
        move.b  #$c0, BLT_LINE_NUM(a4)
        addq.l  #2, a0
        addq.l  #2, a1
        dbra    d0, .plane
        rts

; Restore dirty rects on cur_pf_back from bg_ring
restore_dirty_rects:
        move.l  cur_dirty_cnt_p(pc), a0
        move.w  (a0), d6
        beq.w   .rdr_done
        clr.w   (a0)
        move.l  cur_dirty_arr_p(pc), a1
        move.l  bg_ring(pc), a2
        move.l  cur_pf_back(pc), a3
        lea     BLT_BASE.w, a4
        move.w  #2, BLT_SRC_XINC(a4)
        move.w  #2, BLT_DST_XINC(a4)
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #$0203, BLT_HOP(a4)
        clr.b   BLT_SKEW(a4)
        moveq   #$ffffffc0, d7
        subq.w  #1, d6
.rdr_lp:
        move.l  (a1)+, d0               ; offset from ring start
        move.w  (a1)+, d1               ; xcount_words (4 * word_cols)
        move.w  (a1)+, d2               ; ycount_lines
        move.w  #RING_STRIDE, d3
        move.w  d1, d4
        subq.w  #1, d4
        add.w   d4, d4
        sub.w   d4, d3                  ; yinc = 168 - (xcount-1)*2
        move.w  d3, BLT_SRC_YINC(a4)
        move.w  d3, BLT_DST_YINC(a4)
        move.w  d1, BLT_XCOUNT(a4)
        lea     (a2, d0.l), a0
        move.l  a0, BLT_SRC_ADDR(a4)
        lea     (a3, d0.l), a0
        move.l  a0, BLT_DST_ADDR(a4)
        move.w  d2, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)
        ; Mark only the world tiles overlapped by this dirty rect in cur_wstate_p
        move.l  ptr_water_active(pc), a0
        tst.w   (a0)
        beq.w   .rdr_next_rect
        movem.l d5-d7/a2-a3, -(a7)
        moveq   #0, d0
        move.b  (a1), d0                ; tx0
        moveq   #0, d1
        move.b  1(a1), d1               ; ty0
        moveq   #0, d2
        move.b  2(a1), d2               ; tx1
        moveq   #0, d3
        move.b  3(a1), d3               ; ty1
        move.l  cur_last_cx_p(pc), a0
        move.w  (a0), d4
        move.l  cur_last_cy_p(pc), a0
        move.w  (a0), d5
        cmp.w   d4, d0
        bge.s   .rc0_ok
        move.w  d4, d0
.rc0_ok:
        move.w  d4, d7
        addi.w  #20, d7
        cmp.w   d7, d2
        ble.s   .rc1_ok
        move.w  d7, d2
.rc1_ok:
        sub.w   d0, d2                  ; col_dbra = tx1 - tx0
        bmi.s   .rdr_ws_skip
        cmp.w   d5, d1
        bge.s   .rr0_ok
        move.w  d5, d1
.rr0_ok:
        move.w  d5, d7
        addi.w  #12, d7
        cmp.w   d7, d3
        ble.s   .rr1_ok
        move.w  d7, d3
.rr1_ok:
        sub.w   d1, d3                  ; row_dbra = ty1 - ty0
        bmi.s   .rdr_ws_skip
        sub.w   d4, d0                  ; local c0 (0..20)
        sub.w   d5, d1                  ; local r0 (0..12)
        mulu.w  #21, d1
        add.w   d0, d1
        move.l  cur_wstate_p(pc), a2
        adda.w  d1, a2
        moveq   #-1, d7
.rdr_mr:
        move.l  a2, a3
        move.w  d2, d4
.rdr_mc:
        tst.b   (a3)
        beq.s   .rdr_mc_dry
        move.b  d7, (a3)
.rdr_mc_dry:
        addq.l  #1, a3
        dbra    d4, .rdr_mc
        lea     21(a2), a2
        dbra    d3, .rdr_mr
.rdr_ws_skip:
        movem.l (a7)+, d5-d7/a2-a3
.rdr_next_rect:
        addq.l  #4, a1                  ; skip tx0, ty0, tx1, ty1
        dbra    d6, .rdr_lp
.rdr_done:
        rts

; Blit 1 tile (tx=d4, ty=d5) from tileset+tile_id*128 into bg_ring & cur_pf_back (both halves!)
; Clobbers: d0-d3/a0-a2. Preserves: d4-d7/a3-a6.
blit_tile_bg_and_back:
        move.w  d5, d0
        lsl.w   #7, d0                  ; ty * 128
        add.w   d4, d0                  ; + tx
        move.l  ptr_map_base(pc), a0
        move.l  (a0), a0
        moveq   #0, d1
        move.b  (a0, d0.w), d1          ; tile_id
        lsl.w   #7, d1
        move.l  ptr_tileset_ptr(pc), a0
        add.l   (a0), d1                ; src = tileset + tile_id*128

        ; Compute off_a = row_off_tbl[mod13[ty]] + tx*8
        lea     mod13_tbl(pc), a0
        moveq   #0, d0
        move.b  (a0, d5.w), d0
        lsl.w   #2, d0
        lea     row_off_tbl(pc), a0
        move.l  (a0, d0.w), d0
        moveq   #0, d2
        move.w  d4, d2
        lsl.w   #3, d2
        add.l   d2, d0                  ; off_a

        ; Caller sets up Blitter constants (XINC=2, YINC=170, XCOUNT=4, HOP=$0203, SKEW=0, ENDMASK=-1)
        move.l  bg_ring(pc), a0
        bsr.s   .bt_one
        move.l  cur_pf_back(pc), a0
.bt_one:
        lea     (a0, d0.l), a1
        move.l  d1, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        move.w  #16, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)
        adda.l  #RING_HALF, a1
        move.l  d1, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        move.w  #16, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)
        rts

setup_tile_blitter:
        lea     BLT_BASE.w, a4
        move.w  #2, BLT_SRC_XINC(a4)
        move.w  #2, BLT_SRC_YINC(a4)
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #2, BLT_DST_XINC(a4)
        move.w  #RING_STRIDE-6, BLT_DST_YINC(a4)
        move.w  #4, BLT_XCOUNT(a4)
        move.w  #$0203, BLT_HOP(a4)
        clr.b   BLT_SKEW(a4)
        moveq   #$ffffffc0, d7
        rts

; Incremental ring background update (writes ONLY to bg_ring + cur_pf_back!)
update_ring_bg:
        move.w  d7, subf_flag
        bsr.s   setup_tile_blitter
        move.w  cur_cx(pc), d4
        move.w  cur_cy(pc), d5
        move.l  ptr_tileset_ptr(pc), a0
        move.l  (a0), d0

        move.l  cur_bg_valid_p(pc), a0
        tst.b   (a0)
        beq.s   .urb_full
        move.l  cur_last_tset_p(pc), a0
        cmp.l   (a0), d0
        bne.s   .urb_full
        move.l  cur_last_cx_p(pc), a0
        move.w  d4, d1
        sub.w   (a0), d1
        bpl.s   .dx_ok
        neg.w   d1
.dx_ok:
        cmp.w   #2, d1
        bgt.s   .urb_full
        move.l  cur_last_cy_p(pc), a0
        move.w  d5, d1
        sub.w   (a0), d1
        bpl.s   .dy_ok
        neg.w   d1
.dy_ok:
        cmp.w   #2, d1
        ble.s   .urb_incr

.urb_full:
        move.l  cur_last_tset_p(pc), a0
        move.l  d0, (a0)
        move.l  cur_last_cx_p(pc), a0
        move.w  d4, (a0)
        move.l  cur_last_cy_p(pc), a0
        move.w  d5, (a0)
        move.l  cur_bg_valid_p(pc), a0
        st.b    (a0)
        move.l  cur_dirty_cnt_p(pc), a0
        clr.w   (a0)
        bsr.w   clear_wstate_cur
        bsr.w   snap_hw_map

        moveq   #12, d6                 ; 13 rows
.uf_row:
        moveq   #20, d3                 ; 21 cols
.uf_col:
        movem.w d3-d6, -(a7)
        add.w   d3, d4
        add.w   d6, d5
        bsr.w   blit_tile_bg_and_back
        movem.w (a7)+, d3-d6
        dbra    d3, .uf_col
        dbra    d6, .uf_row
        rts

.urb_incr:
        ; Check if cx moved (supports 1 or 2 tile steps incrementally!)
        move.l  cur_last_cx_p(pc), a0
        move.w  (a0), d0                ; d0 = working last_cx
.cx_lp:
        cmp.w   d0, d4
        beq.s   .chk_cy
        blt.s   .cx_left
        addq.w  #1, d0
        movem.w d0/d4, -(a7)
        move.w  d0, d4
        addi.w  #20, d4
        bsr.w   .draw_col_13
        movem.w (a7)+, d0/d4
        movem.w d0/d4, -(a7)
        move.w  d0, d4                  ; snapshot this step's edge, not the final edge
        bsr.w   shift_wstates_left
        bsr.w   shift_map_left
        movem.w (a7)+, d0/d4
        bra.s   .cx_lp
.cx_left:
        subq.w  #1, d0
        movem.w d0/d4, -(a7)
        move.w  d0, d4
        bsr.w   .draw_col_13
        movem.w (a7)+, d0/d4
        movem.w d0/d4, -(a7)
        move.w  d0, d4                  ; snapshot this step's edge, not the final edge
        bsr.w   shift_wstates_right
        bsr.w   shift_map_right
        movem.w (a7)+, d0/d4
        bra.s   .cx_lp
.chk_cy:
        move.l  cur_last_cy_p(pc), a0
        move.w  (a0), d0                ; d0 = working last_cy
.cy_lp:
        cmp.w   d0, d5
        beq.w   .chk_anim
        blt.s   .cy_up
        addq.w  #1, d0
        movem.w d0/d5, -(a7)
        move.w  d0, d5
        addi.w  #12, d5
        bsr.s   .draw_row_21
        movem.w (a7)+, d0/d5
        movem.w d0/d5, -(a7)
        move.w  d0, d5                  ; snapshot this step's edge, not the final edge
        bsr.w   shift_wstates_up
        bsr.w   shift_map_up
        movem.w (a7)+, d0/d5
        bra.s   .cy_lp
.cy_up:
        subq.w  #1, d0
        movem.w d0/d5, -(a7)
        move.w  d0, d5
        bsr.s   .draw_row_21
        movem.w (a7)+, d0/d5
        movem.w d0/d5, -(a7)
        move.w  d0, d5                  ; snapshot this step's edge, not the final edge
        bsr.w   shift_wstates_down
        bsr.w   shift_map_down
        movem.w (a7)+, d0/d5
        bra.s   .cy_lp

.draw_col_13:
        moveq   #12, d6
.dc_lp:
        movem.w d5-d6, -(a7)
        add.w   d6, d5
        bsr.w   blit_tile_bg_and_back
        movem.w (a7)+, d5-d6
        dbra    d6, .dc_lp
        rts

.draw_row_21:
        moveq   #20, d6
.dr_lp:
        movem.w d4/d6, -(a7)
        add.w   d6, d4
        bsr.w   blit_tile_bg_and_back
        movem.w (a7)+, d4/d6
        dbra    d6, .dr_lp
        rts

.chk_anim:
        move.l  cur_last_cx_p(pc), a0
        move.w  d4, d1
        cmp.w   (a0), d1
        bne.s   .ca_shifted
        move.l  cur_last_cy_p(pc), a1
        move.w  d5, d1
        cmp.w   (a1), d1
        beq.s   .ca_no_shift
.ca_shifted:
        move.w  d4, (a0)
        move.l  cur_last_cy_p(pc), a1
        move.w  d5, (a1)
        bsr.w   rebuild_anim_list
        ; Fall through to .ca_no_shift so any interior map change (e.g. coke can pickup) is never swallowed!
.ca_no_shift:
        ; Fast unrolled 13x21 cmpm.b check (saves ~24,000 cycles/subframe when map unchanged!)
        move.l  ptr_map_base(pc), a0
        move.l  (a0), a0
        move.w  d5, d0
        lsl.w   #7, d0
        add.w   d4, d0
        adda.w  d0, a0
        move.l  cur_map_copy_p(pc), a1
        moveq   #12, d3
.ca_fast_row:
        rept    21
        cmpm.b  (a0)+, (a1)+
        bne.w   .ca_full_diff
        endr
        lea     $6b(a0), a0
        dbra    d3, .ca_fast_row

.ca_anim_only:
        move.l  cur_anim_cnt_p(pc), a0
        move.w  (a0), d3
        beq.w   .ca_done
        subq.w  #1, d3
        move.l  cur_anim_list_p(pc), a2
.ca_al_lp:
        moveq   #0, d0
        move.b  (a2)+, d0               ; col (0..20)
        moveq   #0, d1
        move.b  (a2)+, d1               ; row (0..12)
        movem.l d3-d5/a2, -(a7)
        move.w  d1, d6
        mulu.w  #21, d6
        add.w   d0, d6
        move.l  cur_wstate_p(pc), a0
        clr.b   (a0, d6.w)
        add.w   d0, d4                  ; tx = cur_cx + col
        add.w   d1, d5                  ; ty = cur_cy + row
        bsr.w   blit_tile_bg_and_back
        movem.l (a7)+, d3-d5/a2
        dbra    d3, .ca_al_lp
        rts

.ca_full_diff:
        ; Scan visible 21x13 tiles for map changes or animated tiles (29, 32, 71, 72)
        move.l  ptr_map_base(pc), a0
        move.l  (a0), a0
        move.w  d5, d0
        lsl.w   #7, d0
        add.w   d4, d0
        adda.w  d0, a0
        move.l  cur_map_copy_p(pc), a1
        moveq   #0, d6                  ; row 0..12
.ca_row:
        moveq   #0, d3                  ; col 0..20
.ca_col:
        move.b  (a0)+, d0
        cmp.b   (a1)+, d0
        bne.s   .ca_dirty
        cmp.b   #29, d0
        beq.s   .ca_dirty
        cmp.b   #32, d0
        beq.s   .ca_dirty
        cmp.b   #71, d0
        beq.s   .ca_dirty
        cmp.b   #72, d0
        bne.s   .ca_next
.ca_dirty:
        move.b  d0, -1(a1)
        movem.l d3-d6/a0-a1, -(a7)
        mulu.w  #21, d6
        add.w   d3, d6
        move.l  cur_wstate_p(pc), a0
        clr.b   (a0, d6.w)
        movem.l (a7), d3-d6/a0-a1
        add.w   d3, d4
        add.w   d6, d5
        bsr.w   blit_tile_bg_and_back
        movem.l (a7)+, d3-d6/a0-a1
.ca_next:
        addq.w  #1, d3
        cmp.w   #21, d3
        blt.s   .ca_col
        lea     $6b(a0), a0
        addq.w  #1, d6
        cmp.w   #13, d6
        blt.s   .ca_row
        bsr.s   snap_hw_map
.ca_done:
        rts

snap_hw_map:
        movem.l d1-d6/a0-a2, -(a7)
        move.l  ptr_map_base(pc), a0
        move.l  (a0), a0
        move.w  cur_cy(pc), d0
        lsl.w   #7, d0
        add.w   cur_cx(pc), d0
        adda.w  d0, a0
        move.l  cur_map_copy_p(pc), a1
        move.l  cur_anim_list_p(pc), a2
        moveq   #0, d4                  ; anim_cnt (max 32)
        moveq   #0, d3                  ; row 0..12
.shm_r:
        moveq   #0, d2                  ; col 0..20
.shm_c:
        move.b  (a0)+, d0
        move.b  d0, (a1)+
        cmp.b   #29, d0
        beq.s   .shm_anim
        cmp.b   #32, d0
        beq.s   .shm_anim
        cmp.b   #71, d0
        beq.s   .shm_anim
        cmp.b   #72, d0
        bne.s   .shm_nc
.shm_anim:
        cmp.w   #32, d4
        bge.s   .shm_nc
        move.b  d2, (a2)+
        move.b  d3, (a2)+
        addq.w  #1, d4
.shm_nc:
        addq.w  #1, d2
        cmp.w   #21, d2
        blt.s   .shm_c
        lea     $6b(a0), a0
        addq.w  #1, d3
        cmp.w   #13, d3
        blt.s   .shm_r
        move.l  cur_anim_cnt_p(pc), a0
        move.w  d4, (a0)
        movem.l (a7)+, d1-d6/a0-a2
        rts

clear_wstate_cur:
        move.l  cur_wstate_p(pc), a0
        move.w  #272, d0
.cws_lp:
        clr.b   (a0)+
        dbra    d0, .cws_lp
        rts

shift_wstates_left:
        move.l  cur_wstate_p(pc), a0
        moveq   #12, d0
.swl_r:
        rept    20
        move.b  1(a0), (a0)+
        endr
        clr.b   (a0)+
        dbra    d0, .swl_r
        rts

shift_wstates_right:
        move.l  cur_wstate_p(pc), a0
        adda.w  #273, a0
        moveq   #12, d0
.swr_r:
        rept    20
        move.b  -2(a0), -(a0)
        endr
        clr.b   -(a0)
        dbra    d0, .swr_r
        rts

shift_wstates_up:
        move.l  cur_wstate_p(pc), a0
        lea     21(a0), a1
        move.w  #251, d0                ; 12 * 21 = 252 bytes
.swu_cp:
        move.b  (a1)+, (a0)+
        dbra    d0, .swu_cp
        moveq   #20, d0
.swu_z:
        clr.b   (a0)+
        dbra    d0, .swu_z
        rts

shift_wstates_down:
        move.l  cur_wstate_p(pc), a0
        adda.w  #273, a0
        lea     -21(a0), a1
        move.w  #251, d0                ; 12 * 21 = 252 bytes
.swd_cp:
        move.b  -(a1), -(a0)
        dbra    d0, .swd_cp
        moveq   #20, d0
.swd_z:
        clr.b   -(a0)
        dbra    d0, .swd_z
        rts

; Shift cur_map_copy_p on 1-tile scrolls and fill the newly exposed edge from map_base
; Preserves d4 (cur_cx) and d5 (cur_cy).
shift_map_left:
        move.l  ptr_map_base(pc), a1
        move.l  (a1), a1
        move.l  cur_last_cy_p(pc), a0
        move.w  (a0), d0                ; old_cy
        lsl.w   #7, d0
        add.w   d4, d0
        addi.w  #20, d0                 ; map_base + old_cy*128 + (cur_cx + 20)
        adda.w  d0, a1
        move.l  cur_map_copy_p(pc), a0
        moveq   #12, d0
.sml_r:
        rept    20
        move.b  1(a0), (a0)+
        endr
        move.b  (a1), (a0)+
        lea     128(a1), a1
        dbra    d0, .sml_r
        rts

shift_map_right:
        move.l  ptr_map_base(pc), a1
        move.l  (a1), a1
        move.l  cur_last_cy_p(pc), a0
        move.w  (a0), d0                ; old_cy
        addi.w  #12, d0                 ; start from bottom row (old_cy + 12)
        lsl.w   #7, d0
        add.w   d4, d0                  ; map_base + (old_cy+12)*128 + cur_cx
        adda.w  d0, a1
        move.l  cur_map_copy_p(pc), a0
        adda.w  #273, a0
        moveq   #12, d0
.smr_r:
        rept    20
        move.b  -2(a0), -(a0)
        endr
        move.b  (a1), -(a0)
        lea     -128(a1), a1
        dbra    d0, .smr_r
        rts

shift_map_up:
        move.l  cur_map_copy_p(pc), a0
        lea     21(a0), a1
        move.w  #251, d0                ; 12 * 21 = 252 bytes
.smu_cp:
        move.b  (a1)+, (a0)+
        dbra    d0, .smu_cp
        move.l  ptr_map_base(pc), a1
        move.l  (a1), a1
        move.w  d5, d0
        addi.w  #12, d0
        lsl.w   #7, d0
        add.w   d4, d0
        adda.w  d0, a1                  ; map_base + (cur_cy+12)*128 + cur_cx
        moveq   #20, d0
.smu_fill:
        move.b  (a1)+, (a0)+
        dbra    d0, .smu_fill
        rts

shift_map_down:
        move.l  cur_map_copy_p(pc), a0
        adda.w  #273, a0
        lea     -21(a0), a1
        move.w  #251, d0                ; 12 * 21 = 252 bytes
.smd_cp:
        move.b  -(a1), -(a0)
        dbra    d0, .smd_cp
        move.l  ptr_map_base(pc), a1
        move.l  (a1), a1
        move.w  d5, d0
        lsl.w   #7, d0
        add.w   d4, d0
        adda.w  d0, a1                  ; map_base + cur_cy*128 + cur_cx
        adda.w  #21, a1
        moveq   #20, d0
.smd_fill:
        move.b  -(a1), -(a0)
        dbra    d0, .smd_fill
        rts

; Rebuild cur_anim_list_p from cur_map_copy_p (preserves d4, d5)
rebuild_anim_list:
        movem.l d2-d4/a0-a2, -(a7)
        move.l  cur_map_copy_p(pc), a0
        move.l  cur_anim_list_p(pc), a1
        lea     anim_tile_tbl(pc), a2
        moveq   #0, d0
        moveq   #0, d4                  ; anim_cnt
        moveq   #0, d3                  ; row 0..12
.ral_r:
        moveq   #20, d2                 ; col countdown 20..0
.ral_c:
        move.b  (a0)+, d0
        beq.s   .ral_nc                 ; fast skip empty air (tile 0)
        tst.b   (a2, d0.w)
        bne.s   .ral_hit
.ral_nc:
        dbra    d2, .ral_c
        addq.w  #1, d3
        cmp.w   #13, d3
        blt.s   .ral_r
        move.l  cur_anim_cnt_p(pc), a0
        move.w  d4, (a0)
        movem.l (a7)+, d2-d4/a0-a2
        rts
.ral_hit:
        cmp.w   #32, d4
        bge.s   .ral_nc
        moveq   #20, d0
        sub.w   d2, d0                  ; col = 20 - d2
        move.b  d0, (a1)+
        move.b  d3, (a1)+
        addq.w  #1, d4
        moveq   #0, d0                  ; keep upper byte of d0 = 0
        bra.s   .ral_nc

; Aligned water overlay on cur_pf_back (zero bit-shifting!)
update_ring_water:
        move.l  ptr_water_active(pc), a0
        tst.w   (a0)
        beq.w   .urw_done
        move.l  ptr_water_map(pc), a0
        move.l  (a0), a6
        move.w  cur_cy(pc), d0
        lsl.w   #7, d0
        add.w   cur_cx(pc), d0
        adda.w  d0, a6

        move.l  ptr_wblocks_ptr(pc), a0
        move.l  (a0), a3
        move.l  ptr_water_tog(pc), a0
        move.w  (a0), d6
        tst.w   d6
        bne.s   .urw_f0
        lea     $540(a3), a3
        moveq   #$ffffff80, d6          ; bit 7 = frame 1
        bra.s   .urw_go
.urw_f0:
        moveq   #0, d6                  ; bit 7 = frame 0
.urw_go:
        move.l  cur_wstate_p(pc), a2
        move.w  cur_cy(pc), d5          ; ty
        moveq   #12, d3                 ; 13 rows
.urw_row:
        moveq   #20, d2                 ; 21 cols
.urw_col:
        move.b  (a6)+, d0               ; water_id
        bne.s   .urw_has_w
        tst.b   (a2)+
        bne.s   .urw_was_wet
.urw_dry_next:
        dbra    d2, .urw_col
        lea     $6b(a6), a6
        addq.w  #1, d5
        dbra    d3, .urw_row
        rts
.urw_was_wet:
        subq.l  #1, a2
        moveq   #0, d0
        moveq   #0, d1
        bra.s   .urw_chk
.urw_has_w:
        andi.w  #$ff, d0
        cmp.b   #40, d0
        beq.s   .urw_want40
        move.b  d0, d1
        or.b    d6, d1                  ; desired = id | frame_bit
        bra.s   .urw_chk
.urw_want40:
        moveq   #40, d1
.urw_chk:
        cmp.b   (a2), d1
        beq.w   .urw_next
        move.b  (a2), d7                ; old state
        move.b  d1, (a2)
        ; Compute tx = cur_cx + 20 - d2 ONLY when updating a tile!
        move.w  cur_cx(pc), d4
        addi.w  #20, d4
        sub.w   d2, d4
        ; Compute ring offset for (tx=d4, ty=d5) via row_off_tbl
        lea     mod13_tbl(pc), a0
        moveq   #0, d1
        move.b  (a0, d5.w), d1
        lsl.w   #2, d1
        lea     row_off_tbl(pc), a0
        move.l  (a0, d1.w), d1
        move.w  d7, -(a7)
        moveq   #0, d7
        move.w  d4, d7
        lsl.w   #3, d7
        add.l   d7, d1                  ; ring_off
        move.w  (a7)+, d7

        cmp.w   #40, d0
        beq.w   .urw_solid40
        tst.b   d7
        beq.s   .urw_no_rest
        ; Restore clean tile from bg_ring -> cur_pf_back (both halves)
        movem.l d0-d3/a0-a1, -(a7)
        move.l  bg_ring(pc), a0
        adda.l  d1, a0
        move.l  cur_pf_back(pc), a1
        adda.l  d1, a1
        bsr.w   .copy_1tile_both
        movem.l (a7)+, d0-d3/a0-a1
.urw_no_rest:
        tst.w   d0
        beq.w   .urw_next
        ; OR 1-plane water tile into planes 2 & 3 of cur_pf_back (both halves), 4x unrolled
        lsl.w   #5, d0
        lea     (a3, d0.w), a0
        move.l  cur_pf_back(pc), a1
        adda.l  d1, a1
        addq.l  #4, a1
        move.l  a1, a4
        adda.l  #RING_HALF, a4
        moveq   #3, d7
.urw_or_ln:
        rept    4
        move.w  (a0)+, d0
        or.w    d0, (a1)
        or.w    d0, 2(a1)
        or.w    d0, (a4)
        or.w    d0, 2(a4)
        lea     RING_STRIDE(a1), a1
        lea     RING_STRIDE(a4), a4
        endr
        dbra    d7, .urw_or_ln
        bra.w   .urw_next
.urw_solid40:
        ; Solid water (id == 40, all $ffff): skip restore, overwrite planes 2 & 3 directly
        move.l  cur_pf_back(pc), a1
        adda.l  d1, a1
        addq.l  #4, a1
        move.l  a1, a4
        adda.l  #RING_HALF, a4
        moveq   #-1, d0
        rept    16
        move.l  d0, (a1)
        move.l  d0, (a4)
        lea     RING_STRIDE(a1), a1
        lea     RING_STRIDE(a4), a4
        endr
.urw_next:
        addq.l  #1, a2
        bra.w   .urw_dry_next
.urw_done:
        rts

.copy_1tile_both:
        ; Fast STE Blitter 1-tile copy: a0 -> a1 and a1+RING_HALF (16 lines x 4 words)
        lea     BLT_BASE.w, a4
        move.w  #2, BLT_SRC_XINC(a4)
        move.w  #RING_STRIDE-6, BLT_SRC_YINC(a4)
        move.w  #2, BLT_DST_XINC(a4)
        move.w  #RING_STRIDE-6, BLT_DST_YINC(a4)
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #4, BLT_XCOUNT(a4)
        move.w  #$0203, BLT_HOP(a4)
        clr.b   BLT_SKEW(a4)
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        move.w  #16, BLT_YCOUNT(a4)
        move.b  #$c0, BLT_LINE_NUM(a4)
        move.l  a1, a4
        adda.l  #RING_HALF, a4
        move.l  a4, BLT_BASE+BLT_DST_ADDR.w
        move.l  a0, BLT_BASE+BLT_SRC_ADDR.w
        move.w  #16, BLT_BASE+BLT_YCOUNT.w
        move.b  #$c0, BLT_BASE+BLT_LINE_NUM.w
        rts

; Draw all recorded sprites for current subframe (d7 = 1 interp, 0 exact)
draw_sprites_hws:
        move.w  spr_curr_cnt(pc), d6
        beq.w   .dsh_done
        lea     spr_curr(pc), a6
        moveq   #0, d5                  ; index i
.dsh_lp:
        move.w  (a6)+, d2               ; id
        move.w  (a6)+, d0               ; curr_x
        move.w  (a6)+, d1               ; curr_y
        addq.l  #2, a6
        tst.w   d7
        beq.s   .dsh_draw
        ; Interpolate against spr_prev
        movem.l d5-d7/a6, -(a7)
        bsr.s   find_prev_and_interp
        movem.l (a7)+, d5-d7/a6
.dsh_draw:
        movem.l d5-d7/a6, -(a7)
        bsr.w   blit_sprite_168
        movem.l (a7)+, d5-d7/a6
        addq.w  #1, d5
        cmp.w   d6, d5
        blt.s   .dsh_lp
.dsh_done:
        rts

; Match sprite (d2=id, d0=cx, d1=cy, d5=idx) in spr_prev -> midpoint (d0, d1)
find_prev_and_interp:
        move.w  spr_prev_cnt(pc), d7
        beq.s   .fpi_ret
        ; Fast check at same index d5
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
        ; Same category (id < $50 vs >= $50) and |dx|<=16, |dy|<=16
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
        moveq   #0, d3                  ; Z=1 match
        rts
.fpi_no:
        moveq   #1, d3                  ; Z=0 no match
        rts

; ============================================================================
; Unified Clipped 168-Stride STE Blitter Sprite Drawer
; Inputs: d2.w = sprite_id, d0.w = world_x, d1.w = world_y
; ============================================================================
blit_sprite_168:
        move.w  cur_cx(pc), d3
        lsl.w   #4, d3
        sub.w   d3, d0                  ; sx = world_x - coarse_x*16
        sub.w   cam_y(pc), d1           ; sy = world_y - cam_y

        cmp.w   #$50, d2
        bge.w   .bs_spr32

        ; --- SPR_16 (16x16, 10 B/row) ---
        mulu.w  #160, d2
        move.l  ptr_spr16_ptr(pc), a0
        move.l  (a0), a0
        adda.l  d2, a0                  ; a0 = sprite src
        moveq   #16, d2                 ; height = 16
        ; Vertical clip
        tst.w   d1
        bpl.s   .s16_yok
        neg.w   d1
        sub.w   d1, d2
        ble.w   .bs_ret
        mulu.w  #10, d1
        adda.w  d1, a0
        moveq   #0, d1
        bra.s   .s16_ybot
.s16_yok:
        cmp.w   #192, d1
        bge.w   .bs_ret
        move.w  d1, d3
        add.w   d2, d3
        subi.w  #192, d3
        ble.s   .s16_ybot
        sub.w   d3, d2
.s16_ybot:
        ; Horizontal clip (sx in -15..335)
        cmp.w   #-15, d0
        blt.w   .bs_ret
        cmp.w   #336, d0
        bge.w   .bs_ret

        move.w  d0, d3
        andi.w  #$f, d3                 ; skew = sx & 15
        asr.w   #4, d0                  ; col = sx >> 4 (-1..20)
        move.w  d1, cur_spr_sy
        move.w  d0, cur_spr_col
        bpl.s   .s16_col_pos
        clr.w   cur_spr_col
.s16_col_pos:
        mulu.w  #RING_STRIDE, d1
        move.l  cur_vbase_off(pc), d4
        add.l   d1, d4                  ; dst_off_from_pf_back (row start)

        lea     BLT_BASE.w, a4
        move.b  #2, BLT_HOP(a4)
        move.w  #10, BLT_SRC_XINC(a4)
        move.w  #8, BLT_DST_XINC(a4)

        tst.w   d3
        bne.s   .s16_skew
        ; skew == 0: col must be 0..20
        tst.w   d0
        bmi.w   .bs_ret
        cmp.w   #20, d0
        bgt.w   .bs_ret
        lsl.w   #3, d0
        ext.l   d0
        add.l   d0, d4
        move.w  #10, BLT_SRC_YINC(a4)
        move.w  #RING_STRIDE, BLT_DST_YINC(a4)
        move.w  #1, BLT_XCOUNT(a4)
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        clr.b   BLT_SKEW(a4)
        moveq   #1, d5                  ; xcount for dirty rect
        bra.w   .s16_blit

.s16_skew:
        moveq   #-1, d6
        lsr.w   d3, d6                  ; left_mask = $ffff >> skew
        tst.w   d0
        bmi.s   .s16_clip_l
        cmp.w   #20, d0
        beq.s   .s16_clip_r
        ; Normal 2-word span (0 <= col <= 19)
        lsl.w   #3, d0
        ext.l   d0
        add.l   d0, d4
        move.w  #10, BLT_SRC_YINC(a4)   ; NFSR=1 with XCOUNT=2 reads 1 src word/row -> YINC=10 advances +10B!
        move.w  #RING_STRIDE-8, BLT_DST_YINC(a4)
        move.w  #2, BLT_XCOUNT(a4)
        move.w  d6, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK2(a4)
        not.w   d6
        move.w  d6, BLT_ENDMASK3(a4)
        ori.b   #$40, d3                ; NFSR
        move.b  d3, BLT_SKEW(a4)
        moveq   #2, d5
        bra.w   .s16_blit

.s16_clip_l:
        ; col == -1: draw only right word at col 0 using FXSR
        not.w   d6
        move.w  d6, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK2(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        clr.w   BLT_SRC_YINC(a4)        ; FXSR already read +10
        move.w  #RING_STRIDE, BLT_DST_YINC(a4)
        move.w  #1, BLT_XCOUNT(a4)
        ori.b   #$80, d3                ; FXSR
        move.b  d3, BLT_SKEW(a4)
        moveq   #1, d5
        bra.w   .s16_blit

.s16_clip_r:
        ; col == 20: draw only left word at col 20
        lsl.w   #3, d0
        ext.l   d0
        add.l   d0, d4
        move.w  d6, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK2(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #10, BLT_SRC_YINC(a4)
        move.w  #RING_STRIDE, BLT_DST_YINC(a4)
        move.w  #1, BLT_XCOUNT(a4)
        move.b  d3, BLT_SKEW(a4)
        moveq   #1, d5

.s16_blit:
        ; Record dirty rect (d4 = dst_off, xwords = d5*4, ylines = d2)
        bsr.w   record_dirty_rect
        move.l  cur_pf_back(pc), a1
        adda.l  d4, a1
        moveq   #$ffffffc0, d7

        ; Mask pass (OP = 1: S AND D) across 4 planes (unrolled)
        move.b  #1, BLT_OP(a4)
        move.l  a1, a5
        rept    4
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d2, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)
        addq.l  #2, a5
        endr

        ; Sprite pass (OP = 7: S OR D) across 4 planes (unrolled)
        move.b  #7, BLT_OP(a4)
        addq.l  #2, a0
        move.l  a1, a5
        rept    4
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d2, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)
        addq.l  #2, a0
        addq.l  #2, a5
        endr
.bs_ret:
        rts

        ; --- SPR_32 (32x31 packed rows, 20 B/row) ---
.bs_spr32:
        subi.w  #$50, d2
        lsl.w   #6, d2
        move.l  ptr_spr32_ptr_loc(pc), a3
        move.l  (a3), a3                ; SPR_32 base
        lea     (a3, d2.w), a2          ; row offset table (32 words)
        moveq   #31, d2                 ; height = 31
        ; Vertical clip
        tst.w   d1
        bpl.s   .s32_yok
        neg.w   d1
        sub.w   d1, d2
        ble.s   .bs_ret
        add.w   d1, d1
        adda.w  d1, a2
        moveq   #0, d1
        bra.s   .s32_ybot
.s32_yok:
        cmp.w   #192, d1
        bge.s   .bs_ret
        move.w  d1, d3
        add.w   d2, d3
        subi.w  #192, d3
        ble.s   .s32_ybot
        sub.w   d3, d2
.s32_ybot:
        ; Horizontal clip (sx in -31..335)
        cmp.w   #-31, d0
        blt.s   .bs_ret
        cmp.w   #336, d0
        bge.s   .bs_ret

        move.w  d0, d3
        andi.w  #$f, d3                 ; skew = sx & 15
        asr.w   #4, d0                  ; col = sx >> 4 (-2..20)
        move.w  d1, cur_spr_sy
        move.w  d0, cur_spr_col
        bpl.s   .s32_col_pos
        clr.w   cur_spr_col
.s32_col_pos:
        mulu.w  #RING_STRIDE, d1
        move.l  cur_vbase_off(pc), d4
        add.l   d1, d4                  ; dst_off row start

        lea     BLT_BASE.w, a4
        move.b  #2, BLT_HOP(a4)
        move.w  #10, BLT_SRC_XINC(a4)
        move.w  #10, BLT_SRC_YINC(a4)
        move.w  #8, BLT_DST_XINC(a4)

        ; Compute xcount, endmasks, skew, dst_yinc, src_col_off(d6)
        clr.w   spr32_src_off
        tst.w   d3
        bne.s   .s32_skew
        ; skew == 0: 2 words at col..col+1
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        clr.b   BLT_SKEW(a4)
        cmp.w   #-1, d0
        beq.s   .s32_s0_cl
        cmp.w   #20, d0
        beq.s   .s32_s0_cr
        ; Normal 2 words
        lsl.w   #3, d0
        ext.l   d0
        add.l   d0, d4
        move.w  #2, BLT_XCOUNT(a4)
        move.w  #RING_STRIDE-8, BLT_DST_YINC(a4)
        moveq   #2, d5
        bra.w   .s32_go
.s32_s0_cl:
        move.w  #10, spr32_src_off
        move.w  #1, BLT_XCOUNT(a4)
        move.w  #20, BLT_SRC_YINC(a4)
        move.w  #RING_STRIDE, BLT_DST_YINC(a4)
        moveq   #1, d5
        bra.w   .s32_go
.s32_s0_cr:
        lsl.w   #3, d0
        ext.l   d0
        add.l   d0, d4
        move.w  #1, BLT_XCOUNT(a4)
        move.w  #20, BLT_SRC_YINC(a4)
        move.w  #RING_STRIDE, BLT_DST_YINC(a4)
        moveq   #1, d5
        bra.w   .s32_go

.s32_skew:
        moveq   #-1, d6
        lsr.w   d3, d6                  ; left_mask
        tst.w   d0
        bmi.s   .s32_clip_l
        cmp.w   #19, d0
        bge.w   .s32_clip_r
        ; Normal 3-word span (0 <= col <= 18)
        lsl.w   #3, d0
        ext.l   d0
        add.l   d0, d4
        move.w  #3, BLT_XCOUNT(a4)
        move.w  #RING_STRIDE-16, BLT_DST_YINC(a4)
        move.w  d6, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK2(a4)
        not.w   d6
        move.w  d6, BLT_ENDMASK3(a4)
        ori.b   #$40, d3                ; NFSR
        move.b  d3, BLT_SKEW(a4)
        moveq   #3, d5
        bra.w   .s32_go

.s32_clip_l:
        cmp.w   #-2, d0
        beq.s   .s32_cl2
        ; col == -1: 2 words at col 0..1 using FXSR | NFSR (reads 2 src words/row)
        move.w  d6, d1
        not.w   d1
        move.w  #$ffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK2(a4)
        move.w  d1, BLT_ENDMASK3(a4)
        move.w  #2, BLT_XCOUNT(a4)
        move.w  #10, BLT_SRC_YINC(a4)
        move.w  #RING_STRIDE-8, BLT_DST_YINC(a4)
        ori.b   #$c0, d3                ; FXSR | NFSR
        move.b  d3, BLT_SKEW(a4)
        moveq   #2, d5
        bra.w   .s32_go
.s32_cl2:
        ; col == -2: 1 word at col 0 using FXSR + src_off=10
        move.w  #10, spr32_src_off
        not.w   d6
        move.w  d6, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK2(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #1, BLT_XCOUNT(a4)
        move.w  #10, BLT_SRC_YINC(a4)
        move.w  #RING_STRIDE, BLT_DST_YINC(a4)
        ori.b   #$80, d3                ; FXSR
        move.b  d3, BLT_SKEW(a4)
        moveq   #1, d5
        bra.w   .s32_go

.s32_clip_r:
        cmp.w   #20, d0
        beq.s   .s32_cr1
        ; col == 19: 2 words at col 19..20 (NFSR=0)
        lsl.w   #3, d0
        ext.l   d0
        add.l   d0, d4
        move.w  d6, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK2(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #2, BLT_XCOUNT(a4)
        move.w  #RING_STRIDE-8, BLT_DST_YINC(a4)
        move.b  d3, BLT_SKEW(a4)
        moveq   #2, d5
        bra.w   .s32_go
.s32_cr1:
        ; col == 20: 1 word at col 20
        lsl.w   #3, d0
        ext.l   d0
        add.l   d0, d4
        move.w  d6, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK2(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #1, BLT_XCOUNT(a4)
        move.w  #20, BLT_SRC_YINC(a4)
        move.w  #RING_STRIDE, BLT_DST_YINC(a4)
        move.b  d3, BLT_SKEW(a4)
        moveq   #1, d5

.s32_go:
        bsr.w   record_dirty_rect
        move.l  cur_pf_back(pc), a1
        adda.l  d4, a1
        moveq   #$ffffffc0, d7
.s32_run:
        tst.w   d2
        ble.w   .bs_ret
.s32_skip:
        moveq   #0, d4
        move.w  (a2)+, d4
        bne.s   .s32_got
        lea     RING_STRIDE(a1), a1
        subq.w  #1, d2
        bgt.s   .s32_skip
        rts
.s32_got:
        lea     (a3, d4.l), a0
        adda.w  spr32_src_off(pc), a0
        move.w  d4, d6
        moveq   #1, d5
        subq.w  #1, d2
        beq.s   .s32_do
.s32_cnt:
        addi.w  #20, d6
        cmp.w   (a2), d6
        bne.s   .s32_do
        addq.l  #2, a2
        addq.w  #1, d5
        subq.w  #1, d2
        bne.s   .s32_cnt
.s32_do:
        move.b  #1, BLT_OP(a4)
        move.l  a1, a5
        rept    4
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d5, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)
        addq.l  #2, a5
        endr

        move.b  #7, BLT_OP(a4)
        addq.l  #2, a0
        move.l  a1, a5
        rept    4
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a5, BLT_DST_ADDR(a4)
        move.w  d5, BLT_YCOUNT(a4)
        move.b  d7, BLT_LINE_NUM(a4)
        addq.l  #2, a0
        addq.l  #2, a5
        endr

        mulu.w  #RING_STRIDE, d5
        adda.w  d5, a1
        bra.w   .s32_run

; Re-apply 1-plane water overlay over current frame's sprite dirty rects
; so underwater sprites (snails, Quiffy, pickups) render BEHIND the water!
overlay_water_on_sprites:
        move.l  ptr_water_active(pc), a0
        tst.w   (a0)
        beq.w   .ows_done
        move.l  cur_dirty_cnt_p(pc), a0
        move.w  (a0), d6
        beq.w   .ows_done

        move.l  ptr_wblocks_ptr(pc), a0
        move.l  (a0), a3
        move.l  ptr_water_tog(pc), a0
        tst.w   (a0)
        bne.s   .ows_f0
        lea     $540(a3), a3
.ows_f0:
        move.l  ptr_water_map(pc), a0
        move.l  (a0), a6
        move.l  cur_dirty_arr_p(pc), a2
        subq.w  #1, d6
.ows_rect_lp:
        addq.l  #8, a2                  ; skip offset.l, xcount.w, ycount.w
        moveq   #0, d0
        move.b  (a2)+, d0               ; tx0
        moveq   #0, d1
        move.b  (a2)+, d1               ; ty0
        moveq   #0, d2
        move.b  (a2)+, d2               ; tx1
        moveq   #0, d3
        move.b  (a2)+, d3               ; ty1

        ; Clamp to visible 21x13 window (cur_cx..cur_cx+20, cur_cy..cur_cy+12)
        move.w  cur_cx(pc), d4
        cmp.w   d4, d0
        bge.s   .oc0_ok
        move.w  d4, d0
.oc0_ok:
        addi.w  #20, d4
        cmp.w   d4, d2
        ble.s   .oc1_ok
        move.w  d4, d2
.oc1_ok:
        sub.w   d0, d2                  ; col_dbra = tx1 - tx0
        bmi.w   .ows_next_rect

        move.w  cur_cy(pc), d4
        cmp.w   d4, d1
        bge.s   .or0_ok
        move.w  d4, d1
.or0_ok:
        addi.w  #12, d4
        cmp.w   d4, d3
        ble.s   .or1_ok
        move.w  d4, d3
.or1_ok:
        sub.w   d1, d3                  ; row_dbra = ty1 - ty0
        bmi.w   .ows_next_rect

        ; Loop ty = d1 .. d1+d3, tx = d0 .. d0+d2
        move.w  d6, -(a7)
.ows_row_lp:
        move.w  d0, d4                  ; tx = tx0
        move.w  d2, d5                  ; col_dbra
        move.w  d1, d7
        lsl.w   #7, d7
        add.w   d4, d7                  ; map_idx = ty*128 + tx0
.ows_col_lp:
        moveq   #0, d6
        move.b  (a6, d7.w), d6          ; water_id
        beq.w   .ows_next_col

        ; ring_off = row_off_tbl[mod13[ty]] + tx*8
        lea     mod13_tbl(pc), a0
        moveq   #0, d6
        move.b  (a0, d1.w), d6
        lsl.w   #2, d6
        lea     row_off_tbl(pc), a0
        move.l  (a0, d6.w), d6
        movem.l d0-d1/d4-d5, -(a7)
        moveq   #0, d0
        move.w  d4, d0
        lsl.w   #3, d0
        add.l   d0, d6                  ; d6 = ring_off

        move.l  cur_pf_back(pc), a1
        adda.l  d6, a1
        addq.l  #4, a1                  ; planes 2 & 3
        ; Only OR into the visible ring half: (mod13[cur_cy] + (ty - cur_cy)) < 13 -> half 0, else +RING_HALF
        lea     mod13_tbl(pc), a4
        move.w  cur_cy(pc), d0
        moveq   #0, d4
        move.b  (a4, d0.w), d4          ; mod13[cur_cy]
        add.w   d1, d4
        sub.w   d0, d4                  ; mod13[cur_cy] + (ty - cur_cy)
        cmp.w   #13, d4
        blt.s   .ows_half0
        adda.l  #RING_HALF, a1
.ows_half0:
        moveq   #0, d0
        move.b  (a6, d7.w), d0
        cmp.w   #40, d0
        beq.s   .ows_solid40
        lsl.w   #5, d0
        lea     (a3, d0.w), a0          ; water tile 1-plane src
        moveq   #3, d1
.ows_or_ln:
        rept    4
        move.w  (a0)+, d0
        or.w    d0, (a1)
        or.w    d0, 2(a1)
        lea     RING_STRIDE(a1), a1
        endr
        dbra    d1, .ows_or_ln
        bra.s   .ows_done_tile
.ows_solid40:
        moveq   #-1, d0
        rept    16
        move.l  d0, (a1)
        lea     RING_STRIDE(a1), a1
        endr
.ows_done_tile:
        movem.l (a7)+, d0-d1/d4-d5

.ows_next_col:
        addq.w  #1, d4
        addq.w  #1, d7
        dbra    d5, .ows_col_lp
        addq.w  #1, d1
        dbra    d3, .ows_row_lp
        move.w  (a7)+, d6
.ows_next_rect:
        dbra    d6, .ows_rect_lp
.ows_done:
        rts

; Record dirty rect (12B): offset.l, xcount.w, ycount.w, tx0.b, ty0.b, tx1.b, ty1.b
; Preserves a0, d4, d5, d2!
record_dirty_rect:
        move.l  a0, -(a7)
        move.l  cur_dirty_cnt_p(pc), a0
        move.w  (a0), d0
        cmp.w   #MAX_HWS_SPR, d0
        bge.s   .rdr_cap
        addq.w  #1, (a0)
        move.w  d0, d1
        lsl.w   #3, d0
        lsl.w   #2, d1
        add.w   d1, d0                  ; d0 * 12
        move.l  cur_dirty_arr_p(pc), a0
        adda.w  d0, a0
        move.l  d4, (a0)+               ; +0: offset
        move.w  d5, d0
        lsl.w   #2, d0                  ; 4 * word_cols = 4, 8, or 12 words
        move.w  d0, (a0)+               ; +4: xcount
        move.w  d2, (a0)+               ; +6: ycount
        ; World tile bounds (tx0, ty0, tx1, ty1)
        move.w  cur_cx(pc), d0
        add.w   cur_spr_col(pc), d0
        move.b  d0, (a0)+               ; +8: tx0
        move.w  cam_y(pc), d1
        add.w   cur_spr_sy(pc), d1
        move.w  d1, d6
        lsr.w   #4, d1
        move.b  d1, (a0)+               ; +9: ty0
        add.w   d5, d0
        subq.w  #1, d0
        move.b  d0, (a0)+               ; +10: tx1
        add.w   d2, d6
        subq.w  #1, d6
        lsr.w   #4, d6
        move.b  d6, (a0)+               ; +11: ty1
.rdr_cap:
        move.l  (a7)+, a0
        rts

; ============================================================================
; Patch Data & State
; ============================================================================
        even
fn_am_mus:      dc.b    "AM_MUS.BIN",0
fn_am_sfx:      dc.b    "AM_SFX.BIN",0
        even
last_frame_vbl: dc.l    0
am_mus_buf:     dc.l    0
am_sfx_buf:     dc.l    0
vol_tbl_ptr:    dc.l    0
dma_ring_ptr:   dc.l    0
bg_cache_ptr:   dc.l    0
bg_cur_a6:      dc.l    0
bg_cur_a5:      dc.l    0
bg_last_a6:     dc.l    0
bg_last_d1:     dc.l    0
bg_last_d6:     dc.w    0
orig_rez:       dc.w    0
dma_wr_slot:    dc.w    0
bg_valid:       dc.b    0
ikbd_state:     dc.b    0
ikbd_need_resync: dc.b  0
        even
bg_map_copy:    dcb.b   280, 0
vch_table:      dcb.b   4*VCH_SIZE, 0
has_blitter:    dc.b    0
has_dma:        dc.b    0
has_jagpad:     dc.b    0
ikbd_joy1_byte: dc.b    0
jag_joy_byte:   dc.b    0
jag_prev_spec:  dc.b    0
        even
; STE / Falcon Jaguar Joypad Port A poll ($ffff9200/$ffff9202)
poll_jagpad_ste:
        movem.l d0-d3/a0, -(a7)
        moveq   #0, d2
        moveq   #0, d3
        move.w  #$fffe, $ffff9202.w
        move.w  $ffff9202.w, d0
        move.w  $ffff9200.w, d1
        not.w   d0
        lsr.w   #8, d0
        andi.w  #$0f, d0
        move.b  d0, d2
        btst    #0, d1
        bne.s   .pjs_na
        bset    #0, d3                  ; Pause -> P
.pjs_na: btst   #1, d1
        bne.s   .pjs_r1
        bset    #7, d2                  ; Fire A
.pjs_r1:
        move.w  #$fffd, $ffff9202.w
        move.w  $ffff9200.w, d1
        move.w  $ffff9202.w, d0
        btst    #1, d1
        bne.s   .pjs_ns
        bset    #7, d2                  ; Fire B
.pjs_ns: btst   #11, d0
        bne.s   .pjs_r2
        bset    #1, d3                  ; '*' -> R
.pjs_r2:
        move.w  #$fffb, $ffff9202.w
        move.w  $ffff9200.w, d1
        btst    #1, d1
        bne.s   .pjs_done
        bset    #7, d2                  ; Fire C
.pjs_done:
        move.w  #$ffff, $ffff9202.w
        move.b  d2, jag_joy_byte
        or.b    ikbd_joy1_byte(pc), d2
        move.l  ptr_joy_byte(pc), a0
        move.b  d2, (a0)
        move.b  jag_prev_spec(pc), d0
        move.b  d3, jag_prev_spec
        not.b   d0
        and.b   d0, d3
        beq.s   .pjs_ret
        btst    #0, d3
        beq.s   .pjs_nr
        move.b  #$19, d0                ; P = Pause
        move.l  ptr_orig_kbd_key(pc), a0
        jsr     (a0)
.pjs_nr: btst   #1, d3
        beq.s   .pjs_ret
        move.b  #$13, d0                ; R = Restart life
        move.l  ptr_orig_kbd_key(pc), a0
        jsr     (a0)
.pjs_ret:
        movem.l (a7)+, d0-d3/a0
        rts

is_falcon:      dc.b    0
has_hwscroll:   dc.b    0
hwscroll_active: dc.b   0
am_dma_ready:   dc.b    0
am_mode:        dc.b    0               ; 0=silent, 1=music, 2=sfx
pf_front_idx:   dc.b    0
hw_bg_valid0:   dc.b    0
hw_bg_valid1:   dc.b    0
cam_valid:      dc.b    0
disp_hscroll:   dc.b    0
disp_linewid:   dc.b    0
next_hscroll:   dc.b    0
next_linewid:   dc.b    0
hws_pending_swap: dc.b  0
loading_valid:  dc.b    0
seen_title:     dc.b    0
        even
loading_screen: dc.l    0
loading_palette: ds.w   16
next_palette:   dc.l    0
disp_palette:   dc.l    0
hws_pending_vbl: dc.l   0
hws_logic_vbl:  dc.l    0
hws_25hz_hold:  dc.w    0
; Each playfield owns its own saved 8-line strip (168 bytes/line).
hud_save0:      dc.l    0
                ds.b    8*168
hud_save1:      dc.l    0
                ds.b    8*168
pf_buf0:        dc.l    0
pf_buf1:        dc.l    0
bg_ring:        dc.l    0
cur_pf_back:    dc.l    0
cur_dirty_cnt_p: dc.l   0
cur_dirty_arr_p: dc.l   0
cur_wstate_p:   dc.l    0
cur_bg_valid_p: dc.l    0
cur_last_tset_p: dc.l   0
cur_last_cx_p:  dc.l    0
cur_last_cy_p:  dc.l    0
cur_map_copy_p: dc.l    0
cur_anim_cnt_p: dc.l    0
cur_anim_list_p: dc.l   0
cur_vbase_off:  dc.l    0
disp_vbase:     dc.l    0
next_vbase:     dc.l    0
hw_last_tset0:  dc.l    0
hw_last_tset1:  dc.l    0
cam_x:          dc.w    0
cam_y:          dc.w    0
cur_cx:         dc.w    0
cur_cy:         dc.w    0
cur_ymod:       dc.w    0
hw_last_cx0:    dc.w    0
hw_last_cx1:    dc.w    0
hw_last_cy0:    dc.w    0
hw_last_cy1:    dc.w    0
prev_px:        dc.w    0
prev_py:        dc.w    0
curr_px:        dc.w    0
curr_py:        dc.w    0
spr_curr_cnt:   dc.w    0
spr_prev_cnt:   dc.w    0
dirty_cnt0:     dc.w    0
dirty_cnt1:     dc.w    0
spr32_src_off:  dc.w    0
subf_flag:      dc.w    0
cur_spr_col:    dc.w    0
cur_spr_sy:     dc.w    0
spr_curr:       dcb.b   MAX_HWS_SPR*8, 0
spr_prev:       dcb.b   MAX_HWS_SPR*8, 0
dirty_arr0:     dcb.b   MAX_HWS_SPR*12, 0
dirty_arr1:     dcb.b   MAX_HWS_SPR*12, 0
wstate0:        dcb.b   276, 0
wstate1:        dcb.b   276, 0
hw_map_copy0:   dcb.b   280, 0
hw_map_copy1:   dcb.b   280, 0
anim_cnt0:      dc.w    0
anim_cnt1:      dc.w    0
anim_list0:     dcb.b   64, 0
anim_list1:     dcb.b   64, 0
row_off_tbl:
        dc.l    0,2816,5632,8448,11264,14080,16896,19712,22528,25344,28160,30976,33792
mod13_tbl:
        dc.b    0,1,2,3,4,5,6,7,8,9,10,11,12
        dc.b    0,1,2,3,4,5,6,7,8,9,10,11,12
        dc.b    0,1,2,3,4,5,6,7,8,9,10,11,12
        dc.b    0,1,2,3,4,5,6,7,8,9,10,11,12
        dc.b    0,1,2,3,4,5,6,7,8,9,10,11,12
        dc.b    0,1,2,3,4,5,6,7,8,9,10,11,12
        dc.b    0,1,2,3,4,5,6,7,8,9,10,11,12
        dc.b    0,1,2,3,4,5,6,7,8,9,10,11,12
        dc.b    0,1,2,3,4,5,6,7,8,9,10,11,12
        dc.b    0,1,2,3,4,5,6,7,8,9,10
anim_tile_tbl:
        dcb.b   29, 0
        dc.b    1                       ; 29
        dcb.b   2, 0
        dc.b    1                       ; 32
        dcb.b   38, 0
        dc.b    1, 1                    ; 71, 72
        dcb.b   183, 0
        even
