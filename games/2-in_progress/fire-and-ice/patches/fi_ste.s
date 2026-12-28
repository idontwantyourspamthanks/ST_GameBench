; ============================================================================
; Fire and Ice (Atari STE) — Decoupled 50 fps Engine
;   * 12.5 Hz fixed-timestep logic with 4-phase (50 fps) interpolation
;   * STE 2D hardware scrolling ($ff8265 + $ff820f + $ff8205-$09), 320x160 wide
;   * Dual cycle-exact Timer B splits with double-bclr Blitter pause/resume
;   * Non-HOG STE Blitter dirty-edge/animated tiles & masked sprites + save/restore
;   * 100% stock fallback on plain STfm / Mega ST / TT / Falcon
;
; Memory Map ($0a0000..$0d4bff = 211 KB free ST RAM on 1 MB STE):
;   $0a0000..$0a2aff ( 10.7 KB): fi_ste.bin code + scalar vars ('FIST' @ +0)
;   $0a2c00..$0a2fff (  1.0 KB): STE_SKY_TBL (160 B) + STE_TITLE_TBL (160 B) + star_save (480 B)
;   $0a3000..$0a3fff (  4.0 KB): VOL_TBL (16 x 256 B signed volume table)
;   $0a4000..$0b1bff ( 55.0 KB): BUF0 (176 B/line x 320 lines = $dc00)
;   $0b2000..$0bfbff ( 55.0 KB): BUF1 (176 B/line x 320 lines = $dc00)
;   $0c0000..$0c3fff ( 16.0 KB): SAVE_BUF0 (Blitter dirty-rect save pool)
;   $0c4000..$0c7fff ( 16.0 KB): SAVE_BUF1 (Blitter dirty-rect save pool)
;   $0c8000..$0c8fff (  4.0 KB): DIRTY_STACK0 (256 x 12 B = 3 KB)
;   $0c9000..$0c9fff (  4.0 KB): DIRTY_STACK1 (256 x 12 B = 3 KB)
;   $0ca000..$0cafff (  4.0 KB): ENT_PREV (64 x 16 B = 1 KB) + ENT_CURR (1 KB)
;   $0cb000..$0cb7ff (  2.0 KB): SPR_MASK_TMP (idx 6 fg-occluded mask+planes scratch)
;   $0cb800..$0cb8ff (  256 B):  ANIM_LIST_BASE (Frame-B replay list)
;   $0cb900..$0cc0ff (  2.0 KB): DMA_RING (4 x 500 B = 2000 B stereo 12,517 Hz)
;   $0cc100..$0cccff (  3.0 KB): FIAU relocated Amiga Jason Page Paula player (2,882 B)
;   $0ccd00..$0d4bff ( 31.75 KB): FA1..FA7 / FAT active world Amiga bank (max 30.8 KB)
;   $043400..$06b746 (164.8 KB): FA0 Title Amiga bank (116.1 KB, above FI5 $043026)
; ============================================================================

        org     $0a0000

; --- Hardware Registers ---
BLT_SXINC       equ     $ffff8a20
BLT_SYINC       equ     $ffff8a22
BLT_SADDR       equ     $ffff8a24
BLT_EM1         equ     $ffff8a28
BLT_EM2         equ     $ffff8a2a
BLT_EM3         equ     $ffff8a2c
BLT_DXINC       equ     $ffff8a2e
BLT_DYINC       equ     $ffff8a30
BLT_DADDR       equ     $ffff8a32
BLT_XCNT        equ     $ffff8a36
BLT_YCNT        equ     $ffff8a38
BLT_HOP         equ     $ffff8a3a
BLT_OP          equ     $ffff8a3b
BLT_CTRL        equ     $ffff8a3c
BLT_SKEW        equ     $ffff8a3d

; --- STE DMA & Microwire Registers ---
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
MW_DATA         equ     $ffff8922
MW_MASK         equ     $ffff8924

; --- Amiga Audio / Copper / Stars Memory Addresses ---
FIAU_BASE       equ     $0cc100         ; relocated Amiga Jason Page Paula player (2,882 B)
AM_TICK         equ     FIAU_BASE+$00e2
AM_INIT_MOD     equ     FIAU_BASE+$0100
AM_START_SONG   equ     FIAU_BASE+$01b6
AM_STOP_ALL     equ     FIAU_BASE+$02ae
AM_SET_FADE     equ     FIAU_BASE+$030e
AM_SFX_4CH      equ     FIAU_BASE+$033a
AM_SFX_1CH      equ     FIAU_BASE+$036a
FIAU_MAX_LEN    equ     3072

STE_SKY_TBL     equ     $0a2c00         ; 80 words = 160 B live gameplay sky copper
STE_TITLE_TBL   equ     $0a2ca0         ; 80 words = 160 B title screen copper bars
STAR_SAVE0      equ     $0a2d40         ; 40 * 6 B = 240 B (buf_addr.l, bit.w)
STAR_SAVE1      equ     $0a2e30         ; 40 * 6 B = 240 B
STAR_MAX        equ     40
HAGA_PB         equ     $0a2f20         ; 28 B HAGA parameter block ($0a2f20..$0a2f3b)
VCH_TABLE       equ     $0a2f3c         ; 4 * 48 B = 192 B Virtual Paula channels ($0a2f3c..$0a2ffb)

VOL_TBL_BASE    equ     $0a3000         ; 16 x 256 B signed volume table
DMA_RING_BASE   equ     $0cb900         ; 4 x 500 B = 2,000 B stereo 12,517 Hz (50.07 Hz/slot)
DMA_RING_BYTES  equ     2000
DMA_SLOT_BYTES  equ     500             ; 250 stereo samples = 20 ms = 1 Amiga PAL tick
DMA_SLOT_SAMPS  equ     250
FA_WORLD_BASE   equ     $0ccd00         ; FA1..FA7 / FAT buffer (32,512 B <= $0d4bff)
FA_WORLD_MAX    equ     32512
FA0_TITLE_BASE  equ     $043400         ; FA0 buffer above FI5 ($039554..$043026)
FA0_TITLE_MAX   equ     150000

; Copper gradient band heights (Title has no Blitter load -> 2px/80 bands; Gameplay -> 4px/40 bands)
TITLE_STEP      equ     2
TITLE_BANDS     equ     160/TITLE_STEP
SKY_STEP        equ     4
SKY_BANDS       equ     160/SKY_STEP

; Virtual Paula channel struct (48 bytes x 4)
VCH_CUR_PTR     equ     0               ; .l
VCH_CUR_LEN     equ     4               ; .l (bytes)
VCH_NEXT_PTR    equ     8               ; .l
VCH_NEXT_LEN    equ     12              ; .l (bytes)
VCH_POS_INT     equ     16              ; .w
VCH_POS_FRAC    equ     18              ; .w
VCH_STEP_INT    equ     20              ; .w
VCH_STEP_FRAC   equ     22              ; .w
VCH_VOL         equ     24              ; .w (0..63)
VCH_ACTIVE      equ     26              ; .b (0/1)
VCH_PENDING     equ     27              ; .b (1 = cmd 16 start latched for next update)
VCH_LAST_PER    equ     28              ; .w cached period | (dma_half_rate<<15)
VCH_CACHE_PTR   equ     30              ; .l cached source sample ptr (0 = invalid)
VCH_CACHE_LEN   equ     34              ; .w cached source loop len (16..448)
VCH_CACHE_VOL   equ     36              ; .w cached vol_lvl (1..15)
VCH_CACHE_BUF   equ     38              ; .l channel's 512 B WAVE_CACHE slot ptr
VCH_SIZE        equ     48

; --- RAM Layout Constants ---
HW_STRIDE       equ     176             ; 22 words/plane = 352 px
HW_ROWS         equ     320             ; 20 tiles tall sliding vertical window
WIN_TILES_H     equ     20              ; 20 tiles tall in BUF (max $de8f < $e000, 369 B margin)
VIEW_W          equ     320             ; full-width widescreen playfield!
VIEW_H          equ     160             ; 10 tiles high (st_y = 16..175)
VIS_TX_CNT      equ     21              ; 20 + 1 tile for fine horizontal scroll
VIS_TY_CNT      equ     11              ; 10 + 1 tile for fine vertical scroll

BUF0_BASE       equ     $0a4000
BUF1_BASE       equ     $0b2000
SAVE0_BASE      equ     $0c0000
SAVE1_BASE      equ     $0c4000
SAVE_SIZE       equ     $3e00           ; leave 512 B guard margin
DSTACK0_BASE    equ     $0c8000
DSTACK1_BASE    equ     $0c9000
DIRTY_MAX       equ     128             ; 128 * 12 = 1536 B per buffer
STAR_PRE_TBL    equ     $0c8600         ; 40 * 4 B = 160 B precomputed (y*HW_STRIDE, sx) in upper DSTACK0
ENT_PREV_BASE   equ     $0ca000         ; 64 * 16 = 1024 B
ENT_CURR_BASE   equ     $0ca400         ; 64 * 16 = 1024 B
ENT_MAX         equ     64
WAVE_CACHE_BASE equ     $0ca800         ; 4 x 512 B per-channel pre-scaled + 64 B tail cache ($0ca800..$0cafff)
WAVE_CACHE_SZ   equ     512
SPR_MASK_TMP    equ     $0cb000         ; 256 B mask + 1024 B planes scratch
BSS_ZERO_BASE   equ     $0c8000
ANIM_LIST_BASE  equ     $0cb800         ; 64 * 4 B = 256 B Frame-B replay list
ANIM_LIST_MAX   equ     64
BSS_ZERO_WORDS  equ     ($0cba00-$0c8000)/2

; --- Game RAM Addresses ---
MAP_STRIDE_B    equ     $d0             ; 104 tiles * 2 bytes/tile
G_SCR_DISP      equ     $2040           ; front/displayed screen base (HUD/banner)
G_SCR_DRAW      equ     $2044           ; back/draw screen base
G_TB_COLPTR     equ     $2054           ; Timer B color table cursor
G_HW_VBASE      equ     $20b8           ; packed $00XX00YY for move.l $20b8,$8200
G_SWAP_FN       equ     $20c4           ; sub_007634
G_WAIT_FN       equ     $20c8           ; sub_00766e
G_FRAME_DELAY   equ     $20d0
G_SPR_TBL       equ     $20f6
G_ST_DISP       equ     $20fc           ; display screen struct
G_ST_DRAW       equ     $2100           ; draw screen struct
G_CAM_X         equ     $2108
G_CAM_Y         equ     $210a
G_MAP_PTR       equ     $211e
G_TILE_TBL      equ     $2122
G_SKY_GRAD      equ     $2126
G_FRAME_CAP     equ     $227e           ; stock = 3 (4 VBLs/fr = 12.5 fps)
G_MAP_W         equ     $22ca
G_MAP_H         equ     $22cc
G_ENT_HEAD      equ     $2c76
G_CLIP_TBL      equ     $33ba
G_SYNC_AE       equ     $33ae
G_SYNC_AF       equ     $33af
G_VBL_CNT       equ     $45d8           ; free-running 50 Hz Timer D/VBL counter
G_TB_ENTRY_TOP  equ     $83fc           ; [12] y=15 (end of line 14!)
G_TB_ENTRY_13   equ     $8406           ; [13] y=16 (stock playfield top)
G_TB_ENTRY_45   equ     $8546           ; [45] y=160 (lines=17 -> 15)
G_TB_ENTRY_BOT  equ     $8550           ; [46] y=177 (stock banner top)
G_TB_ORIG_TOP   equ     $8778
G_TB_ORIG_SKY   equ     $8750
G_TB_ORIG_BOT   equ     $8640
G_BANNER_PAL    equ     $8686
G_BANNER_GRAD   equ     $86a4
G_TB_LINE_14    equ     $8410

LOGIC_PERIOD    equ     4               ; exact 12.5 Hz (4 VBLs @ 50 Hz)
MAX_CATCHUP     equ     2

; ============================================================================
; Header & Fixed Jump Table (readable offsets for tests & hooks)
; ============================================================================
fi_magic:           dc.b    'F','I','S','T'     ; +0
jt_init:            bra.w   fi_ste_init         ; +4
jt_fdc_poll:        bra.w   fi_fdc_poll_hook    ; +8
jt_frame_loop:      bra.w   fi_frame_loop_hook  ; +12
jt_swap_hook:       bra.w   fi_swap_hook        ; +16
jt_tb_top:          bra.w   ste_tb_top          ; +20
jt_tb_bot:          bra.w   ste_tb_bot          ; +24
jt_tb_sky:          bra.w   ste_tb_sky          ; +28
jt_draw_tiles:      bra.w   fi_draw_tiles_hook  ; +32
jt_spr1_setup:      bra.w   fi_spr1_hook        ; +36
jt_spr5_setup:      bra.w   fi_spr5_hook        ; +40
jt_spr6_setup:      bra.w   fi_spr6_hook        ; +44
jt_stars:           bra.w   fi_stars_hook       ; +48
jt_play_exit:       bra.w   fi_play_exit_hook   ; +52
jt_cam_clamp:       bra.w   fi_cam_clamp_hook   ; +56
jt_demo_loop:       bra.w   fi_frame_loop_hook  ; +60
jt_demo_exit:       bra.w   fi_demo_exit_hook   ; +64

; --- State variables (fixed offsets verified by automated tests) ---
fi_ste_enabled:     dc.w    0                   ; +68 ($0a0044)
fi_cpu_is_020:      dc.w    0                   ; +70 ($0a0046)
fi_has_blitter:     dc.w    0                   ; +72 ($0a0048)
fi_has_hscroll:     dc.w    0                   ; +74 ($0a004a)
fi_play_active:     dc.w    0                   ; +76 ($0a004c)
fi_logic_ticks:     dc.l    0                   ; +78 ($0a004e)
fi_render_frames:   dc.l    0                   ; +82 ($0a0052)

; --- Audio state variables (appended, preserving +0..+85 unchanged) ---
fi_dma_enabled:     dc.w    0                   ; +86 ($0a0056)
fi_dma_world:       dc.w    -1                  ; +88 ($0a0058): -1=none, 0..7=W0..W7, 8=TE01
fi_dma_song_id:     dc.w    -1                  ; +90 ($0a005a)
fi_dma_sfx_cnt:     dc.w    0                   ; +92 ($0a005c)
fi_dma_ticks:       dc.l    0                   ; +94 ($0a005e)
fi_dma_slots:       dc.l    0                   ; +98 ($0a0062)

; --- Extended Jump Table (keep offsets synced with tools/fipatch.py & amiga_assets.py) ---
jt_world_load:      bra.w   fi_world_load_hook  ; +102 ($0a0066)
jt_snd_init_ta:     bra.w   fi_snd_init_ta_hook ; +106 ($0a006a)
jt_snd_init_mod:    bra.w   fi_snd_init_mod_hook ; +110 ($0a006e)
jt_snd_start_song:  bra.w   fi_snd_start_song_hook ; +114 ($0a0072)
jt_snd_stop_all:    bra.w   fi_snd_stop_all_hook ; +118 ($0a0076)
jt_snd_fade:        bra.w   fi_snd_fade_hook    ; +122 ($0a007a)
jt_snd_sfx4:        bra.w   fi_snd_sfx4_hook    ; +126 ($0a007e)
jt_snd_sfx1:        bra.w   fi_snd_sfx1_hook    ; +130 ($0a0082)
jt_vpaula_silence:  bra.w   vpaula_silence      ; +134 ($0a0086)
jt_vpaula_update:   bra.w   vpaula_update       ; +138 ($0a008a)
jt_vpaula_start:    bra.w   vpaula_start        ; +142 ($0a008e)
jt_vpaula_stop:     bra.w   vpaula_stop         ; +146 ($0a0092)
jt_vbl_install:     bra.w   fi_vbl_install_hook ; +150 ($0a0096)
jt_play_fade:       bra.w   fi_play_fade_hook   ; +154 ($0a009a)

; ============================================================================
; Zone-Aware Blitter launch helper ($C0 HOG in TB-free zones, $80 near splits)
; ============================================================================
blt_go_nh:
        move.b  blt_mode(pc),BLT_CTRL.w
        btst.b  #7,BLT_CTRL.w           ; HOG finishes synchronously (bit 7 == 0 -> instant rts)
        beq.s   blt_go_done
blt_wait_nh:
        bset.b  #7,BLT_CTRL.w
        bne.s   blt_wait_nh
blt_go_done:
        rts

blt_wait_idle:
        tst.b   BLT_CTRL.w
        bpl.s   .bwi_ok
.bwi_lp:
        bset.b  #7,BLT_CTRL.w
        bne.s   .bwi_lp
.bwi_ok:
        rts

; Chunk multi-plane save/restore blits into <=12-row HOG-safe strips (<=1,152 cyc = 0.144 ms);
; in non-HOG mode ($80), run full height in one shot with literal #$80 (zero TOCTOU race with ste_tb_top!).
; Input: d0.w = rows (>0). Clobbers d0.w. BLT_SADDR/DADDR/XCNT auto-advance across strips.
blt_go_chunked:
        btst.b  #6,blt_mode(pc)         ; HOG active?
        beq.s   .ck_nh_once             ; non-HOG: 1 shot with literal #$80 (race-free!)
.ck_lp: cmp.w   #8,d0
        ble.s   .ck_last
        move.w  #8,BLT_YCNT.w
        bsr.s   blt_go_nh
        subi.w  #8,d0
        bra.s   .ck_lp
.ck_last:
        move.w  d0,BLT_YCNT.w
        bra.s   blt_go_nh
.ck_nh_once:
        move.w  d0,BLT_YCNT.w
        move.b  #$80,BLT_CTRL.w         ; explicit non-HOG: safe even if ste_tb_top fires!
        bra.s   blt_wait_nh

; ============================================================================
; fi_ste_init — Hardware probe (does NOT trust HAGA's $5a0 cookie jar)
; ============================================================================
fi_ste_init:
        movem.l d0-d2/a0-a2,-(a7)
        move.w  sr,-(a7)
        move.w  #$2700,sr

        lea     vars_start(pc),a0
        move.w  #(vars_end-vars_start)/2-1,d2
.zv:    clr.w   (a0)+
        dbra    d2,.zv
        lea     fi_ste_enabled(pc),a0
        moveq   #(fi_dma_slots+4-fi_ste_enabled)/2-1,d2
.zfi:   clr.w   (a0)+
        dbra    d2,.zfi
        move.l  #-1,fi_dma_world        ; fi_dma_world = -1, fi_dma_song_id = -1
        move.w  #-1,cur_world_id
        move.w  #-1,prev_title_fade
        move.b  #$80,blt_mode
        move.l  #(2000<<16)|500,dma_ring_bytes
        move.l  #(250<<16)|49,dma_slot_samps

        lea     BSS_ZERO_BASE,a0
        move.w  #BSS_ZERO_WORDS-1,d2
.zb:    clr.w   (a0)+
        dbra    d2,.zb

        ; 1. 68020+ scale-index test
        lea     .scale_tbl(pc),a0
        moveq   #2,d0
        dc.w    $2230,$0200             ; move.l 0(a0,d0.w*2),d1
        cmp.l   #$11112222,d1
        bne.s   .is_68000
        move.w  #1,fi_cpu_is_020
        bra.w   .done
.scale_tbl:
        dc.w    $0000,$0000,$1111,$2222,$3333,$4444

.is_68000:
        move.l  $8.w,a2
        move.l  a7,a1

        ; 2. Blitter probe
        move.l  #.no_blt,$8.w
        tst.b   BLT_CTRL.w
        move.w  #1,fi_has_blitter
.no_blt:
        move.l  a1,a7

        ; 3. STE HScroll probe ($ff8265 write/readback 5)
        move.l  #.no_hsc,$8.w
        move.b  $ffff8265.w,d2
        move.b  #5,$ffff8265.w
        move.b  $ffff8265.w,d0
        move.b  d2,$ffff8265.w
        and.b   #$0f,d0
        cmp.b   #5,d0
        bne.s   .no_hsc
        move.w  #1,fi_has_hscroll
.no_hsc:
        move.l  a1,a7
        move.l  a2,$8.w

        move.w  fi_has_blitter(pc),d0
        and.w   fi_has_hscroll(pc),d0
        beq.s   .done
        move.w  #1,fi_ste_enabled
        move.w  #VIEW_W,$006f5e.l       ; widen spawn cam_x clamp $120 -> $140 (320px STE)
        move.w  #VIEW_W-24,$023222.l    ; widen player right viewport clamp $108 -> $128 (G_MAP_W - 24)
        move.w  #VIEW_W+16,$007e70.l    ; widen stock draw-rect right bound $130 -> $150 (320px STE)
        lea     $008170.l,a0            ; RTS: disable stock ST map-dirtying ($8170/$8188/$8192 only called by $7de4!)
        move.w  #$4e75,d0
        move.w  d0,(a0)
        move.w  d0,$18(a0)
        move.w  d0,$22(a0)
.done:
        ; Blank ST palette before FIRA1 overwrites Graftgold's $078000 screen buffer
        lea     $ffff8240.w,a0
        moveq   #7,d0
.zpal:  clr.l   (a0)+
        dbra    d0,.zpal
        move.w  (a7)+,sr
        movem.l (a7)+,d0-d2/a0-a2
        rts

; ============================================================================
; fi_fdc_poll_hook — skip redundant legacy FDC poll on HD/STE (saves 1,314/VBL)
; ============================================================================
fi_fdc_poll_hook:
        tst.w   fi_ste_enabled
        bne.s   .skip
        movem.l d2/d7/a6,-(a7)          ; original $506c..$5073
        lea     $ffff8606.w,a6
        jmp     $005074.l
.skip:
        clr.w   $4512.w
        moveq   #0,d0
        rts

; ============================================================================
; fi_cam_clamp_hook — widen cam_x max clamp from 288 -> 320 on STE widescreen
; Replaces $229e4..$229eb (8 bytes)
; ============================================================================
fi_cam_clamp_hook:
        move.w  G_MAP_W.w,d1
        tst.w   fi_ste_enabled
        beq.s   .st
        subi.w  #VIEW_W,d1
        rts
.st:    subi.w  #$120,d1
        rts

; ============================================================================
; Play mode activation / deactivation (keeps menus/titles/loading 100% stock)
; ============================================================================
ste_play_enter:
        tst.w   fi_play_active
        bne.w   .pe_rts
        trap    #7                      ; game main loop runs in User mode (SR=$0300)!
        addq.w  #1,$0144.w              ; Forbid() with IRQs ON so DMA audio keeps ticking
        movem.l d0-d2/a0-a1,-(a7)

        bsr.w   blt_wait_idle           ; ensure Blitter idle before pre-building BUF0
        move.b  #$80,blt_mode           ; start safe in non-HOG mode

        ; Zero buffers and state
        lea     ste_loop_inited(pc),a0
        moveq   #(latch_dx+2-ste_loop_inited)/2-1,d0
.zst:   clr.w   (a0)+
        dbra    d0,.zst
        moveq   #-1,d0
        lea     buf_anim_gen(pc),a0
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,anim_list_gen
        clr.w   tb_top_ran
        clr.l   star_cnt0               ; star_cnt0 + star_cnt1
        clr.w   star_tbl_inited
        clr.l   prev_sky_ptr

        ; Pre-render BUF0 at real camera BEFORE activating Timer B (zero black/64px jump!)
        move.w  G_CAM_X.w,render_cam_x
        move.w  G_CAM_Y.w,render_cam_y
        clr.w   draw_buf_idx
        bsr.w   ste_draw_tiles
        bsr.w   blt_wait_idle

        ; Clear playfield rows (y=16..175) in both stock screens so stale bitmaps can never leak
        move.l  #$ffffffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM3.w
        move.w  #2,BLT_DXINC.w
        move.w  #2,BLT_DYINC.w
        clr.w   BLT_HOP.w               ; HOP=0, OP=0
        clr.b   BLT_SKEW.w
        lea     G_SCR_DISP.w,a0
        moveq   #1,d1
.cl_lp: move.l  (a0)+,d0
        addi.l  #2560,d0
        move.l  d0,BLT_DADDR.w
        move.w  #80,BLT_XCNT.w
        move.w  #160,BLT_YCNT.w
        move.b  #$80,BLT_CTRL.w
        bsr.w   blt_wait_idle
        dbra    d1,.cl_lp

        ; True double-buffering from Frame 0: display pre-rendered BUF0, draw next frame to BUF1
        move.l  draw_play_addr(pc),disp_play_addr
        move.b  draw_fine_x(pc),disp_fine_x
        move.b  draw_linewid(pc),disp_linewid
        clr.w   disp_buf_idx
        move.w  #1,draw_buf_idx

        ori.w   #$0700,sr               ; mask IRQs while patching Timer B & clip rect

        ; Note: VBL ($70.w) is permanently wrapped by ste_vbl_wrap (installed at $5fd8)
        ; Save Timer B table entries [1], [13], [45], [46] (leave [0], [2..12] stock!)
        move.l  $00838e.l,orig_tb1_fn
        move.l  G_TB_ENTRY_13.l,orig_tb13_fn
        move.w  G_TB_ENTRY_45+4.l,orig_tb45_lines
        move.l  G_TB_ENTRY_BOT.l,orig_tb46_fn

        ; Save stock clip rect ($33ba..$33c9)
        lea     G_CLIP_TBL.w,a0
        lea     orig_clip(pc),a1
        bsr.w   copy_9w

        ; Widen clip rect to full 320x160 widescreen (x=0..320, y=0..160)
        ; Note: stock sprites also read $33ba + $18 for 2nd rect -> widen both!
        lea     wide_clip_tbl(pc),a0
        lea     G_CLIP_TBL.w,a1
        bsr.w   copy_9w

        ; Lock silky-smooth 25.00 fps (2 VBLs/fr, 2-phase interpolation; >2.1x stock!)
        move.w  #1,G_FRAME_CAP.w
        move.w  #1,G_FRAME_DELAY.w

        bsr.w   prep_tb_vars
        move.l  #STE_SKY_TBL,sky_tbl_ptr
        bsr.w   ste_build_sky_grad

        ; Redirect [1] -> ste_tb_hud1 (178-cyc pointer-compare HUD chain -> ste_tb_top)
        move.l  #ste_tb_hud1,$00838e.l
        ; Redirect Timer B [13] -> ste_tb_top (fires end of line 14; lines=113, nxt=$8410 kept)
        move.l  #ste_tb_top,G_TB_ENTRY_13.l
        ; Redirect Timer B [45] lines 17 -> 16 (fires end of line 174) & [46] -> ste_tb_bot
        move.w  #16,G_TB_ENTRY_45+4.l
        move.l  #ste_tb_bot,G_TB_ENTRY_BOT.l

        ; Set play active & switch STE DMA to 6,258 Hz stereo (saves ~50% audio CPU during gameplay!)
        moveq   #1,d0
        bsr.w   ste_dma_set_rate
        move.w  #1,fi_play_active

        subq.w  #1,$0144.w
        movem.l (a7)+,d0-d2/a0-a1
        move.w  (a7)+,sr
.pe_rts:
        rts

ste_play_exit:
        tst.w   fi_play_active
        beq.w   .rts
        trap    #7
        ori.w   #$0700,sr
        movem.l d0/a0-a1,-(a7)

        clr.w   fi_play_active
        clr.w   ste_loop_inited
        clr.w   tb_top_ran
        move.b  #$80,blt_mode
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
        move.w  #3,G_FRAME_CAP.w

        ; Restore Timer B table entries (leave permanent VBL $70.w ste_vbl_wrap active!)
        move.l  orig_tb1_fn(pc),$00838e.l
        move.l  #G_TB_ORIG_TOP,G_TB_ENTRY_13.l
        move.w  #-1,prev_title_fade
        tst.w   cur_world_id
        bne.s   .ex_not_title
        tst.w   cur_fa_flags
        beq.s   .ex_not_title
        bsr.w   ste_maybe_build_title_tbl
        move.l  #ste_tb_title_top,G_TB_ENTRY_13.l
.ex_not_title:
        move.w  orig_tb45_lines(pc),G_TB_ENTRY_45+4.l
        move.l  orig_tb46_fn(pc),G_TB_ENTRY_BOT.l

        ; Restore full 12,517 Hz stereo STE DMA for Title / World Map
        moveq   #0,d0
        bsr.w   ste_dma_set_rate

        ; Restore stock clip rect
        lea     orig_clip(pc),a0
        lea     G_CLIP_TBL.w,a1
        bsr.s   copy_9w

        movem.l (a7)+,d0/a0-a1
        move.w  (a7)+,sr
.rts:   rts

copy_9w:
        moveq   #8,d0
.c9lp:  move.w  (a0)+,(a1)+
        dbra    d0,.c9lp
        rts
wide_clip_tbl:
        dc.w    0,0,VIEW_H,0,-16,-32,VIEW_W,VIEW_W-16,VIEW_W-32

fi_play_exit_hook:
        bsr.w   ste_play_exit
        bset.b  #7,G_SYNC_AF.w          ; original $6e18 / $6ee6
        rts

fi_demo_exit_hook:
        bsr.w   ste_play_exit
        bset.b  #7,G_SYNC_AF.w          ; original $6b2a
        rts

; ============================================================================
; Precompute Timer B HBlank-lock target words (clobbers d0 ONLY)
; ============================================================================
prep_tb_vars:
        ; Top split waits for end of black line 15 of stock disp_screen ($06ba00/$073700)
        move.l  G_SCR_DISP.w,d0
        addi.l  #16*160,d0
        move.w  d0,top_wait_tgt
        ; Bottom split waits for end of playfield line 175 of disp_play_addr
        move.l  disp_play_addr(pc),d0
        addi.l  #159*HW_STRIDE+160,d0
        tst.b   disp_fine_x
        beq.s   .nf
        addq.l  #8,d0
.nf:    move.w  d0,bot_wait_tgt
        ; Banner address = disp_screen + 176*160 (line 176 black guard + line 177..199 banner)
        move.l  G_SCR_DISP.w,d0
        addi.l  #176*160,d0
        move.b  d0,bot_ban_lo
        lsr.l   #8,d0
        move.w  d0,bot_ban_hmd
        ; Playfield disp_play_addr split into hi/mid/lo
        move.l  disp_play_addr(pc),d0
        move.b  d0,top_play_lo
        lsr.l   #8,d0
        move.w  d0,top_play_hmd
        rts

; ============================================================================
; fi_swap_hook — called inside sub_007634 after swapping $2040/$2044 & $20fc/$2100
; ============================================================================
fi_swap_hook:
        tst.w   fi_play_active
        beq.s   .done
        movem.l d0-d1,-(a7)
        move.w  draw_buf_idx(pc),d0
        move.w  d0,disp_buf_idx
        eori.w  #1,d0
        move.w  d0,draw_buf_idx
        move.l  draw_play_addr(pc),disp_play_addr
        move.b  draw_fine_x(pc),disp_fine_x
        move.b  draw_linewid(pc),disp_linewid
        bsr.w   prep_tb_vars
        addq.l  #1,fi_render_frames
        movem.l (a7)+,d0-d1
.done:
        bclr.b  #5,G_SYNC_AF.w          ; original $7666
        rts

; ============================================================================
; Cycle-Exact Dual Timer B Splits (double-bclr Blitter pause/resume!)
; ============================================================================
ste_tb_top:
        move.w  #$2700,sr
        bclr.b  #7,BLT_CTRL.w           ; pause Blitter if busy; Z=0 iff was active
        movem.l d0-d2/a1,-(a7)          ; slim 4-reg save preserves Z; flushes PRE_START burst!
        sne.b   d1
        beq.s   .t_p2ok
        bclr.b  #7,BLT_CTRL.w           ; guarantee pause if 1st bclr hit bus access #64
.t_p2ok:
        clr.b   $fffffa1b.w             ; stop Timer B so line 15 HBlank doesn't retrigger
        lea     $ffff8205.w,a1
        move.w  top_wait_tgt(pc),d2
        movep.w 2(a1),d0                ; guard against wrapped frame (>16 lines behind)
        sub.w   d2,d0
        bpl.s   .t_go
        cmp.w   #-16*160,d0
        blt.s   .t_go
.t_wait:
        movep.w 2(a1),d0                ; 16 cy: monotonic $ff8207:$ff8209
        sub.w   d2,d0                   ;  4 cy
        bmi.s   .t_wait                 ; 10 cy -> exits at line 15 cy 376..406
.t_go:
        move.w  top_play_hmd(pc),d0
        movep.w d0,0(a1)                ; $ff8205 / $ff8207
        move.b  top_play_lo(pc),4(a1)   ; $ff8209
        move.b  disp_fine_x(pc),$ffff8265.w
        move.b  disp_linewid(pc),$ffff820f.w
        move.l  a0,-(a7)
        tst.w   cur_sky_len
        beq.s   .t_nosky0
        movea.l sky_tbl_ptr(pc),a0
        move.w  (a0),$ffff8244.w ; set band 0 during line 16 left border (cyc 500..530 < 568)
.t_nosky0:

        ; Reload 16-color playfield palette from $20fc.w -> $2e(a0)
        movea.l G_ST_DISP.w,a0
        movea.w $2e(a0),a0
        lea     $ffff8240.w,a1
        move.l  (a0)+,(a1)+             ; pal[0..1]
        tst.w   cur_sky_len
        beq.s   .t_pal2_st
        addq.l  #2,a0                   ; skip pal[2] (already written at .t_go!)
        addq.l  #2,a1
        move.w  (a0)+,(a1)+             ; pal[3]
        bra.s   .t_pal4
.t_pal2_st:
        move.l  (a0)+,(a1)+             ; pal[2..3] stock
.t_pal4:
        move.l  (a0)+,(a1)+             ; pal[4..5]
        move.l  (a0)+,(a1)+             ; pal[6..7]
        move.l  (a0)+,(a1)+             ; pal[8..9]
        move.l  (a0)+,(a1)+             ; pal[10..11]
        move.l  (a0)+,(a1)+             ; pal[12..13]
        move.l  (a0)+,(a1)+             ; pal[14..15]
        ; Full-screen 40-band Amiga copper sky/ocean gradient if loaded, else stock 32-band fallback
        tst.w   cur_sky_len
        beq.s   .t_stock_sky
        movea.l sky_tbl_ptr(pc),a0
        lea     4(a0),a1
        move.l  a1,G_TB_COLPTR.w
        move.w  #1,tb_top_ran
        ; RLE 4px copper sky (9 splits W1 night, 29 W1 day; solid sky/cave d_0==156 enables HOG!)
        move.l  #ste_tb_sky_grad,$120.w
        move.b  2(a0),$fffffa21.w ; d_0 (live counter to 1st color change)
        move.b  #8,$fffffa1b.w
        move.b  3(a0),$fffffa21.w ; d_1 (reload latch after 1st change)
        cmpi.b  #156,2(a0)
        bne.s   .t_sky_done
        move.b  #$c0,blt_mode
        bra.s   .t_sky_done
.t_stock_sky:
        move.l  #G_SKY_GRAD,G_TB_COLPTR.w
        move.w  #1,tb_top_ran
        move.l  #ste_tb_sky_fast,$120.w
        move.b  #112,$fffffa21.w
        move.b  #8,$fffffa1b.w
        move.b  #8,$fffffa21.w
        move.l  #G_TB_LINE_14+10,$148.w
.t_sky_done:
        movea.l (a7)+,a0

        tst.b   d1
        beq.s   .t_nores
        bset.b  #7,BLT_CTRL.w
.t_nores:
        movem.l (a7)+,d0-d2/a1
        bclr.b  #0,$fffffa0f.w
        rte

ste_tb_bot:
        move.w  #$2700,sr
        bclr.b  #7,BLT_CTRL.w
        movem.l d0-d2/a1,-(a7)
        sne.b   d1
        beq.s   .b_p2ok
        bclr.b  #7,BLT_CTRL.w
.b_p2ok:
        clr.b   $fffffa1b.w             ; stop Timer B before wait/re-arm
        tst.w   tb_top_ran
        beq.s   .b_partial

        lea     $ffff8205.w,a1
        move.w  bot_wait_tgt(pc),d2
        movep.w 2(a1),d0                ; guard against wrapped frame (>20 lines behind)
        sub.w   d2,d0
        bpl.s   .b_go
        cmp.w   #-20*176,d0
        blt.s   .b_go
.b_wait:
        movep.w 2(a1),d0
        sub.w   d2,d0
        bmi.s   .b_wait                 ; exits at line 175 inside HBlank
.b_go:
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
        move.w  bot_ban_hmd(pc),d0
        movep.w d0,0(a1)
        move.b  bot_ban_lo(pc),4(a1)
        clr.w   $ffff8240.w
        moveq   #1,d2                   ; live counter = 1 (end of line 176)
        bra.s   .b_pal

.b_partial:
        moveq   #2,d2                   ; first partial frame: live = 2 (lines 175+176)

.b_pal:
        move.l  a0,-(a7)
        ; Load bottom banner palette ($8686 -> $ff8242..$ff825e)
        lea     G_BANNER_PAL.l,a0
        lea     $ffff8242.w,a1
        move.w  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  #G_BANNER_GRAD,G_TB_COLPTR.w

        ; Fast banner countdown: 22 splits ([47..68]) -> [69] -> stock $5f68 (HBL=262)
        move.l  #ste_tb_banner,$120.w
        move.b  d2,$fffffa21.w          ; live counter = 1 (or 2 on first partial frame)
        move.b  #8,$fffffa1b.w          ; start event count mode
        move.b  #1,$fffffa21.w          ; reload latch = 1
        movea.l (a7)+,a0

        tst.b   d1
        beq.s   .b_nores
        bset.b  #7,BLT_CTRL.w
.b_nores:
        movem.l (a7)+,d0-d2/a1
        bclr.b  #0,$fffffa0f.w
        rte

; Fast banner pointer-compare handlers (178 cyc; 22 splits $86a4..$86ce -> $86d0)
ste_tb_banner:
        move.l  a0,-(a7)
        movea.l G_TB_COLPTR.w,a0
        move.w  (a0)+,$ffff8244.w
        move.l  a0,G_TB_COLPTR.w
        cmpa.l  #G_BANNER_GRAD+44,a0
        beq.s   .b_last
        movea.l (a7)+,a0
        move.b  #$fe,$fffffa0f.w
        rte
.b_last:
        move.l  #ste_tb_ban_last,$120.w
        movea.l (a7)+,a0
        move.b  #$fe,$fffffa0f.w
        rte

ste_tb_ban_last:
        move.l  a0,-(a7)
        movea.l G_TB_COLPTR.w,a0
        move.w  (a0)+,$ffff8244.w
        move.l  a0,G_TB_COLPTR.w
        move.b  #$c0,blt_mode           ; bottom-border HOG (HBL 261..312 -> off at VBL HBL=0)
        andi.b  #$f0,$fffffa1b.w        ; inline stock $005f68 keeping $45d0 = #$8384 (never $5eae!)
        move.l  #$00005efe,$120.w
        move.b  #$50,$fffffa21.w
        ori.b   #$05,$fffffa1b.w
        move.l  #$00008384,$45d0.w
        movea.l $14c.w,a0
        jsr     (a0)
        movea.l (a7)+,a0
        move.b  #$fe,$fffffa0f.w
        rte

; Fast HUD countdown handlers (178 cyc; +50 cyc extra margin over 228-cyc table lookup!)
ste_tb_hud1:                            ; [1..5]: HBL 63..67 ($8738..$8741)
        move.l  a0,-(a7)
        movea.l G_TB_COLPTR.w,a0
        move.w  (a0)+,$ffff8244.w
        move.l  a0,G_TB_COLPTR.w
        cmpa.l  #$00008742,a0
        beq.s   .h1_end
        movea.l (a7)+,a0
        move.b  #$fe,$fffffa0f.w
        rte
.h1_end:
        move.l  #ste_tb_hud6,$120.w
        move.b  #3,$fffffa21.w          ; latch = 3 for [6] -> [7]
        movea.l (a7)+,a0
        move.b  #$fe,$fffffa0f.w
        rte

ste_tb_hud6:                            ; [6]: HBL 68 ($8742..$8743), next in 3 lines
        move.l  a0,-(a7)
        movea.l G_TB_COLPTR.w,a0
        move.w  (a0)+,$ffff8244.w
        move.l  a0,G_TB_COLPTR.w
        move.l  #ste_tb_hud2,$120.w
        move.b  #1,$fffffa21.w          ; latch = 1 for [7..12]
        movea.l (a7)+,a0
        move.b  #$fe,$fffffa0f.w
        rte

ste_tb_hud2:                            ; [7..11]: HBL 71..75 ($8744..$874d)
        move.l  a0,-(a7)
        movea.l G_TB_COLPTR.w,a0
        move.w  (a0)+,$ffff8244.w
        move.l  a0,G_TB_COLPTR.w
        cmpa.l  #$0000874e,a0
        beq.s   .h2_end
        movea.l (a7)+,a0
        move.b  #$fe,$fffffa0f.w
        rte
.h2_end:
        move.l  #ste_tb_hud12,$120.w
        movea.l (a7)+,a0
        move.b  #$fe,$fffffa0f.w
        rte

ste_tb_hud12:                           ; [12]: HBL 76 ($874e..$874f) -> [13] ste_tb_top
        move.l  a0,-(a7)
        movea.l G_TB_COLPTR.w,a0
        move.w  (a0)+,$ffff8244.w
        move.l  a0,G_TB_COLPTR.w
        move.l  #ste_tb_top,$120.w
        movea.l (a7)+,a0
        move.b  #$fe,$fffffa0f.w
        rte

; Fast sky/ocean/banner handler (204 cyc; 204+256=460 < 512 cyc scanline -> zero slips!)
; Only writes $ff8244.w (palette 2), never touches video base/scroll/Blitter regs.
ste_tb_sky_fast:
        move.l  a0,-(a7)
        movea.l G_TB_COLPTR.w,a0
        move.w  (a0)+,$ffff8244.w
        move.l  a0,G_TB_COLPTR.w
        movea.l $148.w,a0
        move.l  (a0)+,$120.w
        move.w  (a0)+,$fffffa20.w
        move.l  (a0)+,$148.w
        movea.l (a7)+,a0
        bclr.b  #0,$fffffa0f.w
        rte

; Sky/ocean/banner $8750 fallback hook (used outside gameplay / if called directly)
ste_tb_sky:
        tst.w   fi_play_active
        bne.s   ste_tb_sky_fast
        move.l  a0,-(a7)                ; original $8750..$8755
        movea.l G_TB_COLPTR.w,a0
        jmp     $008756.l

; ============================================================================
; Fixed-Timestep 12.5 Hz Decoupling + 4-Phase (50 fps) Interpolation
; ============================================================================
fi_frame_loop_hook:
        tst.w   fi_ste_enabled
        bne.s   fi_frame_loop_enter
        jsr     $008ec0.l               ; original $7714..$771b (STfm fallback!)
        subq.w  #1,$2328.w
        jmp     $00771c.l

; Widescreen copper-sky level/demo fade-in hook (replaces movea.l $2190.w,a0; bsr.w $7304)
fi_play_fade_hook:
        movea.l $2190.w,a0
        tst.w   fi_ste_enabled
        bne.s   .pf_ste
        jmp     $007304.l
.pf_ste:
        movem.l d2-d5,-(a7)
        move.w  (a0),d3
        jsr     $02152c.l               ; init fade ($2cd6 = 0)
        jsr     $0087bc.l               ; init time-of-day ($216a = 0)
        bsr.w   ste_play_enter          ; pre-build BUF0 & activate STE while $2cd6 == 0
.pf_lp: jsr     $0215d6.l               ; step fade ($2cd6: 0 -> 256)
        bsr.s   fi_frame_loop_enter     ; render 320x160 widescreen + copper sky + swap
        tst.w   $2cd0.w
        bne.s   .pf_lp
        move.w  d3,$2cce.w
        movem.l (a7)+,d2-d5
        rts

fi_frame_loop_enter:
        tst.w   fi_play_active
        bne.s   .already
        bsr.w   ste_play_enter
.already:
        movem.l d2-d7/a2-a6,-(a7)

        ; First frame after entering gameplay: initialize clock & run 1 logic tick
        tst.w   ste_loop_inited
        bne.s   .check_clock
        move.w  #1,ste_loop_inited
        move.l  G_VBL_CNT.w,d0
        move.l  d0,next_logic_vbl
        clr.w   latch_fire
        clr.l   latch_up                ; latch_up + latch_dx
        bsr.s   .do_logic_step
        move.w  curr_cam_x(pc),prev_cam_x
        move.w  curr_cam_y(pc),prev_cam_y
        moveq   #1,d7                   ; Frame A (just ran logic tick)
        bra.w   .render_phase

.check_clock:
        ; Latch joystick/fire presses every render VBL so taps between 12.5 Hz ticks stick
        bsr.w   sample_input_latch

        move.l  G_VBL_CNT.w,d0
        move.l  next_logic_vbl(pc),d1
        move.l  d0,d2
        moveq   #0,d7                   ; Frame B (no logic tick; set BEFORE sub.l so N flag stays intact!)
        sub.l   d1,d2                   ; d2 = now - next_logic_vbl
        bmi.w   .render_phase           ; still ahead of next 12.5 Hz tick!

        ; Resync if huge gap (pause / load / debugger halt)
        cmp.l   #16,d2
        ble.s   .no_resync
        move.l  d0,next_logic_vbl
.no_resync:
        moveq   #1,d7                   ; Frame A (running logic tick)
        moveq   #MAX_CATCHUP-1,d6
.tick_lp:
        bsr.s   .do_logic_step
        move.l  G_VBL_CNT.w,d0
        cmp.l   next_logic_vbl(pc),d0
        blt.s   .render_phase
        dbra    d6,.tick_lp
        bra.s   .render_phase

.do_logic_step:
        bsr.w   snap_prev_ents
        move.w  G_CAM_X.w,prev_cam_x
        move.w  G_CAM_Y.w,prev_cam_y
        bsr.w   run_logic_tick
        bsr.w   snap_curr_ents
        move.w  G_CAM_X.w,curr_cam_x
        move.w  G_CAM_Y.w,curr_cam_y
        bsr.w   match_prev_curr
        addq.l  #LOGIC_PERIOD,next_logic_vbl
        rts

.render_phase:
        ; Deterministic 2-phase interpolation (eliminates 3:1 scroll stutter!):
        ;   Frame A (d7=1): p=2 (exact 50% midpoint) unless logic already late (<=2 VBL left -> p=4).
        ;   Frame B (d7=0): p=4 (exact curr; skips apply/restore_curr_ents!).
        move.l  next_logic_vbl(pc),d4
        sub.l   G_VBL_CNT.w,d4
        tst.w   d7
        bne.s   .ph_a
        cmp.l   #1,d4
        bgt.s   .ph_curr
        clr.w   G_FRAME_DELAY.w         ; Frame B catch-up: swap immediately when done
        bra.s   .ph_curr
.ph_a:
        cmp.l   #2,d4
        ble.s   .ph_curr
        moveq   #2,d1                   ; Frame A midpoint: (prev + curr) >> 1
        move.w  curr_cam_x(pc),d2
        sub.w   prev_cam_x(pc),d2
        asr.w   #1,d2
        add.w   prev_cam_x(pc),d2
        move.w  curr_cam_y(pc),d3
        sub.w   prev_cam_y(pc),d3
        asr.w   #1,d3
        add.w   prev_cam_y(pc),d3
        bra.s   .ph_have
.ph_curr:
        moveq   #4,d1
        move.w  curr_cam_x(pc),d2
        move.w  curr_cam_y(pc),d3
.ph_have:
        move.w  d2,render_cam_x
        move.w  d3,render_cam_y

        ; Update draw screen struct $2100.w with interpolated camera
        movea.l G_ST_DRAW.w,a5
        move.w  d2,8(a5)
        move.w  d3,10(a5)
        move.w  d2,d4
        lsr.w   #4,d4
        move.w  d4,12(a5)
        move.w  d3,d4
        lsr.w   #4,d4
        move.w  d4,14(a5)
        move.w  d2,d4
        and.w   #$0f,d4
        move.w  d4,16(a5)
        move.w  d3,d4
        and.w   #$0f,d4
        move.w  d4,18(a5)

        ; Apply interpolated camera & objects only when d1==2 (skip both on exact curr!)
        move.w  render_cam_x(pc),G_CAM_X.w
        move.w  render_cam_y(pc),G_CAM_Y.w
        cmp.w   #4,d1
        beq.s   .no_ap
        bsr.w   apply_interp_ents
.no_ap:
        move.w  d1,-(a7)                ; save phase across $021b10

        ; 68GS Forbid() inside Supervisor prevents $5b34 Timer C 3.15 kHz storm!
        trap    #7
        addq.w  #1,$0144.w

        ; Restore sprites saved on draw buffer BUF[draw_buf_idx] before tile update
        bsr.w   ste_restore_sprites

        ; Render tiles + sprites (sub_021b10 calls idx 4 ste_draw_tiles then all sprites!)
        jsr     $021b10.l
        bsr.w   blt_wait_idle           ; safety fence for last pipelined sprite OR p3!

        ; 68GS Permit() and restore caller SR (back to User mode & USP)
        subq.w  #1,$0144.w
        move.w  (a7)+,sr

        ; Restore exact curr logic camera & object positions so physics stays bit-exact stock!
        move.w  (a7)+,d1
        move.w  curr_cam_x(pc),G_CAM_X.w
        move.w  curr_cam_y(pc),G_CAM_Y.w
        cmp.w   #4,d1
        beq.s   .no_rs
        bsr.w   restore_curr_ents
.no_rs:

; Update STE palette & rebuild Amiga copper sky, then wait for swap (sub_00766e -> $20c8)
        jsr     $007992.l
        bsr.w   ste_build_sky_grad
        movea.l G_WAIT_FN.w,a0
        jsr     (a0)

        movem.l (a7)+,d2-d7/a2-a6
        rts

; Sample joystick/fire presses on intermediate render VBLs (merge into next logic tick)
sample_input_latch:
        movem.l d0-d1/d7/a0-a1,-(a7)
        move.w  $2408.w,d0
        lea     $008f1e.l,a0
        movea.l (a0,d0.w),a0
        jsr     (a0)                    ; returns d0=(dx<<16)|dy, d1=fire_bits
        or.w    d1,latch_fire
        tst.w   d0                      ; low word = dy (-1 = UP)
        bpl.s   .no_up
        move.w  #1,latch_up
.no_up: swap    d0                      ; high word = dx (-1 = LEFT, +1 = RIGHT)
        tst.w   d0
        beq.s   .no_dx
        move.w  d0,latch_dx
.no_dx: movem.l (a7)+,d0-d1/d7/a0-a1
        rts

; Execute one exact stock 12.5 Hz gameplay logic tick (with latched fire/up/dx merged)
run_logic_tick:
        addq.l  #1,fi_logic_ticks
        addq.l  #1,anim_gen
        jsr     $008ec0.l
        ; Merge latched fire tap if joystick wasn't still held at tick instant
        move.w  latch_fire(pc),d0
        beq.s   .no_lf
        tst.w   $2336.w
        bne.s   .clr_lf
        move.w  d0,$2336.w
        tst.w   $2338.w
        bne.s   .clr_lf
        bset.b  #7,$233a.w
        clr.w   $233c.w
.clr_lf:
        clr.w   latch_fire
.no_lf: moveq   #0,d1
        tst.w   latch_up
        beq.s   .no_lu
        tst.w   $2334.w                 ; $2334.w = dy
        bne.s   .clr_lu
        move.w  #-1,$2334.w
        moveq   #1,d1
.clr_lu:
        clr.w   latch_up
.no_lu: move.w  latch_dx(pc),d0
        beq.s   .no_lx
        tst.w   $2332.w                 ; $2332.w = dx
        bne.s   .clr_lx
        move.w  d0,$2332.w
        moveq   #1,d1
.clr_lx:
        clr.w   latch_dx
.no_lx: tst.w   d1
        beq.s   .no_dir
        move.l  $2332.w,d0
        jsr     $008f3c.l
.no_dir:
        subq.w  #1,$2328.w
        jsr     $0087d0.l
        jsr     $0216e4.l
        jsr     $007de4.l
        jsr     $007a92.l
        jsr     $007872.l
        jsr     $008a9a.l
        rts

; --- Entity snapshot & 4-phase interpolation (16 bytes/entry) ---
; Entry: +0 obj_ptr.l, +4 x.w, +6 y.w, +8 wx.w, +10 wy.w, +12 dx.w, +14 dy.w (matched)
snap_prev_ents:
        lea     ENT_PREV_BASE,a1
        bsr.s   snap_ents_common
        move.w  d7,prev_ent_cnt
        rts

snap_curr_ents:
        lea     ENT_CURR_BASE,a1
        bsr.s   snap_ents_common
        move.w  d7,curr_ent_cnt
        rts

snap_ents_common:
        moveq   #0,d7
        move.l  G_ENT_HEAD.w,d0
.lp:    beq.s   .end
        cmp.w   #ENT_MAX,d7
        bge.s   .end
        movea.l d0,a2
        move.l  a2,(a1)+
        move.w  $22(a2),(a1)+
        move.w  $26(a2),(a1)+
        move.w  $2a(a2),(a1)+
        move.w  $2e(a2),(a1)+
        clr.l   (a1)+
        addq.w  #1,d7
        move.l  (a2),d0
        bra.s   .lp
.end:   rts

; Compute (prev_x, prev_y) delta into +12/+14 of ENT_CURR (0 if new or teleported >32 px)
match_prev_curr:
        movem.l d5-d6/a3-a4,-(a7)
        move.w  curr_ent_cnt(pc),d7
        beq.w   .done
        subq.w  #1,d7
        lea     ENT_CURR_BASE,a1
        lea     ENT_PREV_BASE,a3
        move.w  prev_ent_cnt(pc),d5
        lsl.w   #4,d5
        lea     ENT_PREV_BASE,a4
        adda.w  d5,a4
.clp:   move.l  (a1),d0
        cmpa.l  a4,a3
        bhs.s   .scan
        cmp.l   (a3),d0
        bne.s   .try_next
        movea.l a3,a0
        lea     16(a3),a3
        bra.s   .found
.try_next:
        lea     16(a3),a0
        cmpa.l  a4,a0
        bhs.s   .scan
        cmp.l   (a0),d0
        bne.s   .scan
        lea     16(a0),a3
        bra.s   .found
.scan:  move.w  prev_ent_cnt(pc),d6
        beq.s   .zero
        subq.w  #1,d6
        lea     ENT_PREV_BASE,a0
.plp:   cmp.l   (a0),d0
        beq.s   .found_scan
        lea     16(a0),a0
        dbra    d6,.plp
.zero:  clr.l   12(a1)
        bra.s   .next
.found_scan:
        lea     16(a0),a3
.found: move.w  4(a1),d2
        sub.w   4(a0),d2
        move.w  d2,d3
        bpl.s   .ax
        neg.w   d3
.ax:    cmp.w   #32,d3
        bgt.s   .zero
        move.w  6(a1),d3
        sub.w   6(a0),d3
        move.w  d3,d4
        bpl.s   .ay
        neg.w   d4
.ay:    cmp.w   #32,d4
        bgt.s   .zero
        move.w  d2,12(a1)
        move.w  d3,14(a1)
.next:  lea     16(a1),a1
        dbra    d7,.clp
.done:  movem.l (a7)+,d5-d6/a3-a4
        rts

; Exact 50% midpoint interpolation (only called on Frame A when d1==2!)
apply_interp_ents:
        move.w  curr_ent_cnt(pc),d7
        beq.s   .done
        subq.w  #1,d7
        lea     ENT_CURR_BASE,a1
.lp:    movea.l (a1),a2
        move.w  12(a1),d2               ; dx
        move.w  14(a1),d3               ; dy
        move.w  d2,d4
        or.w    d3,d4
        beq.s   .skip
        asr.w   #1,d2                   ; dx >> 1 (5x faster than muls/asr.l!)
        move.w  4(a1),d0
        sub.w   d2,d0
        move.w  d0,$22(a2)
        btst.b  #2,$b(a2)               ; bit 2 = screen-relative offset in $2a/$2e
        bne.s   .skip_wx
        move.w  8(a1),d0
        sub.w   d2,d0
        move.w  d0,$2a(a2)
.skip_wx:
        asr.w   #1,d3                   ; dy >> 1
        move.w  6(a1),d0
        sub.w   d3,d0
        move.w  d0,$26(a2)
        btst.b  #2,$b(a2)
        bne.s   .skip
        move.w  10(a1),d0
        sub.w   d3,d0
        move.w  d0,$2e(a2)
.skip:  lea     16(a1),a1
        dbra    d7,.lp
.done:  rts

restore_curr_ents:
        move.w  curr_ent_cnt(pc),d7
        beq.s   .done
        subq.w  #1,d7
        lea     ENT_CURR_BASE,a1
.lp:    movea.l (a1),a2
        move.w  4(a1),$22(a2)
        move.w  6(a1),$26(a2)
        move.w  8(a1),$2a(a2)
        move.w  10(a1),$2e(a2)
        lea     16(a1),a1
        dbra    d7,.lp
.done:  rts

; ============================================================================
; STE Blitter Dirty-Edge & Animated Tile Renderer (replaces $02797c)
; ============================================================================
fi_draw_tiles_hook:
        tst.w   fi_play_active
        bne.s   ste_draw_tiles
        movem.l d2-d6/a2-a6,-(a7)       ; original $2797c..$27983
        movea.l G_ST_DRAW.w,a1
        jmp     $027984.l

ste_draw_tiles:
        movem.l d2-d7/a2-a6,-(a7)
        move.w  draw_buf_idx(pc),d7
        move.w  d7,d6
        add.w   d6,d6                   ; d6 = idx*2
        move.w  d6,d5
        add.w   d5,d5                   ; d5 = idx*4

        lea     buf_bases(pc),a0
        movea.l (a0,d5.w),a4            ; a4 = BUF[cur] base

        move.w  render_cam_x(pc),d2
        move.w  render_cam_y(pc),d3
        move.w  d2,d4
        lsr.w   #4,d4                   ; new_tx
        move.w  d3,d0
        lsr.w   #4,d0                   ; new_ty

        ; Check if full rebuild needed (invalid, jumped >4 tiles, or Y outside sliding window)
        lea     buf_valid(pc),a0
        tst.w   (a0,d6.w)
        beq.w   .full_rebuild

        lea     buf_tx(pc),a0
        move.w  (a0,d6.w),d1            ; old_tx
        lea     buf_ty(pc),a1
        move.w  (a1,d6.w),d2            ; old_ty
        move.w  d4,d3
        sub.w   d1,d3                   ; dtx = new_tx - old_tx
        bpl.s   .adx
        neg.w   d3
.adx:   cmp.w   #4,d3
        bgt.w   .full_rebuild
        move.w  d0,d3
        sub.w   d2,d3                   ; dty = new_ty - old_ty
        bpl.s   .ady
        neg.w   d3
.ady:   cmp.w   #4,d3
        bgt.w   .full_rebuild

        ; Check if visible 11 tile rows fit inside [win_ty, win_ty + WIN_TILES_H - 1]
        lea     buf_win_ty(pc),a2
        move.w  (a2,d6.w),d3            ; win_ty
        cmp.w   d3,d0
        blt.w   .full_rebuild
        move.w  d0,d1
        addi.w  #VIS_TY_CNT,d1
        sub.w   d3,d1
        cmp.w   #WIN_TILES_H,d1
        bgt.w   .full_rebuild

        ; --- Incremental dirty-edge update ---
        bsr.w   blt_tile_setup
        lea     buf_tx(pc),a0
        move.w  (a0,d6.w),d1            ; old_tx
        ; Horizontal edge columns
        cmp.w   d1,d4
        beq.s   .chk_y
        bgt.s   .right_cols
.left_cols:
        move.w  d4,-(a7)
        move.w  d1,d3
        sub.w   d4,d3                   ; count
        subq.w  #1,d3
.lclp:  move.w  d4,d1
        move.w  d0,d2
        bsr.w   blt_draw_col
        addq.w  #1,d4
        dbra    d3,.lclp
        move.w  (a7)+,d4
        bra.s   .chk_y
.right_cols:
        move.w  d4,-(a7)
        move.w  d4,d3
        sub.w   d1,d3
        subq.w  #1,d3
        addi.w  #VIS_TX_CNT,d1
.rclp:  move.w  d1,d4
        move.w  d0,d2
        move.w  d4,-(a7)
        exg     d1,d4
        bsr.w   blt_draw_col
        move.w  (a7)+,d4
        addq.w  #1,d1
        dbra    d3,.rclp
        move.w  (a7)+,d4

.chk_y:
        lea     buf_ty(pc),a0
        move.w  (a0,d6.w),d2            ; old_ty
        cmp.w   d2,d0
        beq.s   .chk_anim
        bgt.s   .bot_rows
.top_rows:
        move.w  d0,-(a7)
        move.w  d2,d3
        sub.w   d0,d3
        subq.w  #1,d3
.trlp:  move.w  d4,d1
        move.w  d0,d2
        bsr.w   blt_draw_row
        addq.w  #1,d0
        dbra    d3,.trlp
        move.w  (a7)+,d0
        bra.s   .chk_anim
.bot_rows:
        move.w  d0,-(a7)
        move.w  d0,d3
        sub.w   d2,d3
        subq.w  #1,d3
        addi.w  #VIS_TY_CNT,d2
.brlp:  move.w  d4,d1
        bsr.w   blt_draw_row
        addq.w  #1,d2
        dbra    d3,.brlp
        move.w  (a7)+,d0

.chk_anim:
        ; Redraw animated / ice-bridge dirty tiles once per logic tick per buffer
        move.l  anim_gen(pc),d1
        lea     buf_anim_gen(pc),a0
        cmp.l   (a0,d5.w),d1
        beq.s   .update_cam
        move.l  d1,(a0,d5.w)
        bsr.w   blt_redraw_dirty_anim
        bra.s   .update_cam

.full_rebuild:
        ; Center sliding vertical window: win_ty = max(0, new_ty - 4)
        move.w  d0,d3
        subq.w  #4,d3
        bpl.s   .w_ok
        moveq   #0,d3
.w_ok:  lea     buf_win_ty(pc),a0
        move.w  d3,(a0,d6.w)
        lea     buf_valid(pc),a0
        move.w  #1,(a0,d6.w)
        lea     buf_anim_gen(pc),a0
        move.l  anim_gen(pc),(a0,d5.w)

        bsr.w   blt_tile_setup
        move.w  d0,d2                   ; row y
        moveq   #VIS_TY_CNT-1,d3
.frlp:  move.w  d4,d1
        bsr.w   blt_draw_row
        addq.w  #1,d2
        dbra    d3,.frlp

.update_cam:
        lea     buf_tx(pc),a0
        move.w  d4,(a0,d6.w)
        lea     buf_ty(pc),a0
        move.w  d0,(a0,d6.w)

        ; Compute draw_play_addr, draw_fine_x, draw_linewid
        move.w  render_cam_y(pc),d0
        lea     buf_win_ty(pc),a0
        move.w  (a0,d6.w),d1
        lsl.w   #4,d1
        sub.w   d1,d0                   ; y_off inside BUF
        mulu.w  #HW_STRIDE,d0
        moveq   #0,d1
        move.w  render_cam_x(pc),d1
        move.w  d1,d2
        lsr.w   #4,d1
        lsl.w   #3,d1                   ; col * 8
        add.l   d1,d0
        add.l   a4,d0
        move.l  d0,draw_play_addr
        and.w   #$0f,d2
        move.b  d2,draw_fine_x
        beq.s   .lw8
        move.b  #4,draw_linewid
        bra.s   .ret
.lw8:   move.b  #8,draw_linewid
.ret:   movem.l (a7)+,d2-d7/a2-a6
        rts

; Setup Blitter constants for unshifted 16x16 4-plane tile copies
blt_tile_setup:
        bsr.w   blt_wait_idle
        move.l  #$ffffffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM3.w
        move.w  #2,BLT_SXINC.w
        move.w  #2,BLT_SYINC.w
        move.w  #2,BLT_DXINC.w
        move.w  #HW_STRIDE-6,BLT_DYINC.w
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w
        move.b  #0,BLT_SKEW.w
        movea.l G_MAP_PTR.w,a2
        movea.l G_TILE_TBL.w,a3
        rts

; Compute a0 = &map[d2][d1], a1 = &BUF[(d2 - win_ty)*16][d1]. Clobbers d0, d3.
calc_tile_ptrs:
        move.w  d2,d0
        mulu.w  #MAP_STRIDE_B,d0
        movea.l a2,a0
        adda.l  d0,a0
        move.w  d1,d0
        add.w   d0,d0
        adda.w  d0,a0

        move.w  d2,d0
        lea     buf_win_ty(pc),a1
        sub.w   (a1,d6.w),d0
        mulu.w  #16*HW_STRIDE,d0
        moveq   #0,d3
        move.w  d1,d3
        lsl.w   #3,d3
        add.l   d3,d0
        movea.l a4,a1
        adda.l  d0,a1
        rts

; Draw 1 column of VIS_TY_CNT tiles at tile (d1=mx, d2=top_my); a4=BUF, d6=idx*2
blt_draw_col:
        movem.l d0-d5/a0-a1,-(a7)
        bsr.s   calc_tile_ptrs

        moveq   #VIS_TY_CNT-1,d4
.lp:    move.w  (a0),d0
        and.w   #$3ffc,d0
        move.l  (a3,d0.w),d0
        and.l   #$00ffffff,d0
        addq.l  #2,d0                   ; skip 2-byte shift header (tiles stay unshifted!)
        move.l  d0,BLT_SADDR.w
        move.l  a1,BLT_DADDR.w
        move.w  #4,BLT_XCNT.w
        move.w  #16,BLT_YCNT.w
        bsr.w   blt_go_nh
        lea     MAP_STRIDE_B(a0),a0
        lea     16*HW_STRIDE(a1),a1
        dbra    d4,.lp
        movem.l (a7)+,d0-d5/a0-a1
        rts

; Draw 1 row of VIS_TX_CNT tiles at tile (d1=left_mx, d2=my); a4=BUF, d6=idx*2
blt_draw_row:
        movem.l d0-d5/a0-a1,-(a7)
        bsr.s   calc_tile_ptrs

        moveq   #VIS_TX_CNT-1,d4
.lp:    move.w  (a0)+,d0
        and.w   #$3ffc,d0
        move.l  (a3,d0.w),d0
        and.l   #$00ffffff,d0
        addq.l  #2,d0
        move.l  d0,BLT_SADDR.w
        move.l  a1,BLT_DADDR.w
        move.w  #4,BLT_XCNT.w
        move.w  #16,BLT_YCNT.w
        bsr.w   blt_go_nh
        addq.l  #8,a1
        dbra    d4,.lp
        movem.l (a7)+,d0-d5/a0-a1
        rts

; Scan visible 21x11 tiles for animated (tile_tbl bit 31) or modified (map bits 0..1)
; Frame A scans & records (tx,ty) into ANIM_LIST_BASE; Frame B replays only recorded tiles!
blt_redraw_dirty_anim:
        movem.l d0-d7/a0-a1/a5-a6,-(a7)
        lea     buf_win_ty(pc),a0
        movea.w (a0,d6.w),a6            ; a6 = win_ty

        ; Frame-B fast replay when anim_list matches current anim_gen and didn't overflow
        move.l  anim_gen(pc),d1
        cmp.l   anim_list_gen(pc),d1
        bne.w   .scan
        move.w  anim_list_cnt(pc),d5
        bmi.w   .scan
        beq.w   .done
        subq.w  #1,d5
        move.w  #4,BLT_XCNT.w
        lea     ANIM_LIST_BASE,a5
.r_lp:  move.w  (a5)+,d1                ; tx
        move.w  (a5)+,d2                ; ty
        move.w  d1,d3
        sub.w   d4,d3
        cmp.w   #VIS_TX_CNT,d3
        bhs.s   .r_nxt
        move.w  d2,d3
        sub.w   d0,d3
        cmp.w   #VIS_TY_CNT,d3
        bhs.s   .r_nxt
        move.w  d2,d3
        mulu.w  #MAP_STRIDE_B,d3
        movea.l a2,a0
        adda.l  d3,a0
        move.w  d1,d3
        add.w   d3,d3
        adda.w  d3,a0
        move.w  (a0),d3
        btst    d7,d3
        beq.s   .r_noclr
        bclr    d7,1(a0)                ; clear ONLY this buffer's dirty bit
.r_noclr:
        and.w   #$3ffc,d3
        move.l  (a3,d3.w),d3
        and.l   #$00ffffff,d3
        addq.l  #2,d3
        sub.w   a6,d2                   ; ty - win_ty
        mulu.w  #16*HW_STRIDE,d2
        and.l   #$0000ffff,d1
        lsl.l   #3,d1                   ; tx * 8
        add.l   d1,d2
        movea.l a4,a1
        adda.l  d2,a1
        tst.b   BLT_CTRL.w              ; wait-before-launch: overlaps CPU addr math!
        bpl.s   .r_go
.r_w:   bset.b  #7,BLT_CTRL.w
        bne.s   .r_w
.r_go:  move.l  d3,BLT_SADDR.w
        move.l  a1,BLT_DADDR.w
        move.w  #16,BLT_YCNT.w
        move.b  blt_mode(pc),BLT_CTRL.w
.r_nxt: dbra    d5,.r_lp
        bra.w   .done

.scan:  move.l  anim_gen(pc),anim_list_gen
        clr.w   anim_list_cnt
        lea     ANIM_LIST_BASE,a5

        move.w  d4,-(a7)                ; 2(a7) = start_tx
        move.w  d0,-(a7)                ; 0(a7) = cur_ty

        move.w  d0,d2                   ; start_ty
        mulu.w  #MAP_STRIDE_B,d0
        movea.l a2,a0
        adda.l  d0,a0
        move.w  d4,d1
        add.w   d1,d1
        adda.w  d1,a0

        sub.w   a6,d2                   ; start_ty - win_ty
        mulu.w  #16*HW_STRIDE,d2
        moveq   #0,d1
        move.w  d4,d1
        lsl.l   #3,d1
        add.l   d1,d2
        movea.l a4,a1                   ; a1 = row_buf_base (no addq #8 inside .rx!)
        adda.l  d2,a1

        move.w  #$4000,d3
        move.w  #$3ffc,d6
        move.w  #4,BLT_XCNT.w
        moveq   #VIS_TY_CNT-1,d5
.ry:    move.l  a0,-(a7)
        move.l  a1,-(a7)
        moveq   #VIS_TX_CNT-1,d4
.rx:    move.w  (a0)+,d0
        cmp.w   d3,d0                   ; $4000 = unmodified static sky (~62% of screen)
        beq.s   .skip
        move.w  d0,d1
        and.w   d6,d0
        tst.b   (a3,d0.w)               ; bit 7 of byte 0 == bit 31 (animated dirty!)
        bmi.s   .dirty
        andi.w  #3,d1                   ; either buffer dirty bit set (ice step/bridge)
        beq.s   .skip
        bclr    d7,-1(a0)               ; clear ONLY this buffer's dirty bit (low byte of prev word)
.dirty: moveq   #VIS_TX_CNT-1,d2
        sub.w   d4,d2                   ; col_idx (0..20)
        move.w  10(a7),d1               ; start_tx
        add.w   d2,d1                   ; tx = start_tx + col_idx
        tst.w   anim_list_cnt
        bmi.s   .no_rec
        cmp.w   #ANIM_LIST_MAX,anim_list_cnt
        bge.s   .rec_ovf
        move.w  d1,(a5)+                ; record tx
        move.w  8(a7),(a5)+             ; record cur_ty
        addq.w  #1,anim_list_cnt
        bra.s   .no_rec
.rec_ovf:
        move.w  #-1,anim_list_cnt
.no_rec:
        lsl.w   #3,d2
        lea     (a1,d2.w),a6
        move.l  (a3,d0.w),d2
        and.l   #$00ffffff,d2
        addq.l  #2,d2
        tst.b   BLT_CTRL.w              ; wait-before-launch: overlaps scan & record!
        bpl.s   .d_go
.d_w:   bset.b  #7,BLT_CTRL.w
        bne.s   .d_w
.d_go:  move.l  d2,BLT_SADDR.w
        move.l  a6,BLT_DADDR.w
        move.w  #16,BLT_YCNT.w
        move.b  blt_mode(pc),BLT_CTRL.w
.skip:  dbra    d4,.rx
        movea.l (a7)+,a1
        movea.l (a7)+,a0
        addq.w  #1,(a7)                 ; cur_ty++
        lea     MAP_STRIDE_B(a0),a0
        lea     16*HW_STRIDE(a1),a1
        dbra    d5,.ry
        addq.l  #4,a7
.done:  bsr.w   blt_wait_idle
        movem.l (a7)+,d0-d7/a0-a1/a5-a6
        rts

; ============================================================================
; Per-Buffer LIFO Sprite Background Save / Restore (non-HOG STE Blitter)
; ============================================================================
ste_restore_sprites:
        movem.l d0-d5/a0-a3,-(a7)
        move.w  draw_buf_idx(pc),d0
        move.w  d0,d1
        add.w   d1,d1                   ; idx*2
        lea     dirty_cnt(pc),a0
        move.w  (a0,d1.w),d2
        beq.w   .reset
        clr.w   (a0,d1.w)

        add.w   d1,d1                   ; idx*4
        lea     dstack_bases(pc),a3
        movea.l (a3,d1.w),a3
        move.w  d2,d3
        add.w   d3,d3
        add.w   d3,d3
        move.w  d3,d0
        add.w   d3,d3
        add.w   d0,d3                   ; d3 = d2 * 12 (20 cyc vs 44 cyc mulu)
        adda.w  d3,a3

        bsr.w   blt_wait_idle
        move.l  #$ffffffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM3.w
        move.w  #2,BLT_SXINC.w
        move.w  #2,BLT_SYINC.w
        move.w  #2,BLT_DXINC.w
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w
        move.b  #0,BLT_SKEW.w

        subq.w  #1,d2
.rlp:   lea     -12(a3),a3
        move.l  (a3),d3                 ; dst_addr
        move.w  4(a3),d4                ; xwords (4*cols)
        move.w  6(a3),d5                ; rows
        move.l  8(a3),a1                ; save_ptr
        move.w  d4,d0
        add.w   d0,d0
        subq.w  #2,d0
        move.w  #HW_STRIDE,d1
        sub.w   d0,d1                   ; d1 = DYINC (computed while prev blit runs!)
        bsr.w   blt_wait_idle
        move.l  a1,BLT_SADDR.w
        move.l  d3,BLT_DADDR.w
        move.w  d1,BLT_DYINC.w
        move.w  d4,BLT_XCNT.w
        btst.b  #6,blt_mode(pc)
        beq.s   .r_nh
        move.w  d5,d0
        bsr.w   blt_go_chunked
        dbra    d2,.rlp
        bra.s   .reset
.r_nh:  move.w  d5,BLT_YCNT.w
        move.b  #$80,BLT_CTRL.w         ; fire & overlap next entry pop/DYINC!
        dbra    d2,.rlp

.reset:
        bsr.w   blt_wait_idle
        bsr.w   ste_stars_restore       ; LIFO: restore sprites BEFORE erasing stars!
        move.w  draw_buf_idx(pc),d1
        add.w   d1,d1
        add.w   d1,d1
        lea     save_bases(pc),a0
        move.l  (a0,d1.w),d0
        lea     save_ptr(pc),a0
        move.l  d0,(a0,d1.w)
        movem.l (a7)+,d0-d5/a0-a3
        rts

; ============================================================================
; Sprite Hooks: idx 1/9 ($0265c0), idx 5 ($026d1c), idx 6 ($02b3e2), idx 11 ($0273fa)
; ============================================================================
fi_spr1_hook:
        tst.w   fi_play_active
        bne.s   ste_spr1
        movem.l d2-d6/a3-a5,-(a7)       ; original $265c0..$265c7
        movea.l G_ST_DRAW.w,a5
        jmp     $0265c8.l

ste_spr1:
        clr.w   spr_flash_mode
        bra.s   ste_spr15_common

fi_spr5_hook:
        tst.w   fi_play_active
        bne.s   ste_spr5
        movem.l d2-d6/a3-a5,-(a7)       ; original $26d1c..$26d23
        movea.l G_ST_DRAW.w,a5
        jmp     $026d24.l

ste_spr5:
        move.w  #1,spr_flash_mode       ; p2 & p3 = ~mask (Blitter OP 13 = ~SRC | DST)
ste_spr15_common:
        move.w  $22(a2),d0
        sub.w   render_cam_x(pc),d0
        cmp.w   #-64,d0
        blt.s   .s15_out
        cmp.w   #VIEW_W+64,d0
        bge.s   .s15_out
        move.w  $26(a2),d0
        sub.w   render_cam_y(pc),d0
        cmp.w   #-64,d0
        blt.s   .s15_out
        cmp.w   #VIEW_H+64,d0
        blt.s   .s15_in
.s15_out:
        rts
.s15_in:
        movem.l d2-d7/a3-a6,-(a7)
        movea.l G_SPR_TBL.w,a4
        move.w  $68(a2),d3
        add.w   $6a(a2),d3
        add.w   $6c(a2),d3
        adda.w  d3,a4
        movea.l (a4)+,a1                ; sprite row data (mask, p0, p1, p2, p3)
        move.w  (a4)+,d7                ; h - 1
        move.w  (a4)+,d0                ; yoff
        move.w  (a4)+,d5                ; width (16 or 32)
        move.w  (a4)+,d1                ; xoff
        add.w   $26(a2),d0              ; wy = $26(a2) + yoff
        add.w   $22(a2),d1              ; wx = $22(a2) + xoff
        move.l  a1,a3                   ; mask_ptr = data_ptr
        moveq   #10,d3                  ; 16-px row stride
        moveq   #2,d4                   ; 16-px plane stride
        cmp.w   #16,d5
        ble.s   .w16
        moveq   #20,d3                  ; 32-px row stride
        moveq   #4,d4                   ; 32-px plane stride
.w16:   move.w  d3,spr_mask_stride
        move.w  d3,spr_src_stride
        move.w  d4,spr_plane_step
        bsr.w   ste_blit_sprite
        movem.l (a7)+,d2-d7/a3-a6
        rts

fi_spr6_hook:
        tst.w   fi_play_active
        bne.s   ste_spr6
        movem.l d2-d6/a3-a6,-(a7)       ; original $2b3e2..$2b3e9
        movea.l G_ST_DRAW.w,a5
        jmp     $02b3ea.l

ste_spr6:
        move.w  $22(a2),d0
        sub.w   render_cam_x(pc),d0
        cmp.w   #-64,d0
        blt.s   .s6_out
        cmp.w   #VIEW_W+64,d0
        bge.s   .s6_out
        move.w  $26(a2),d0
        sub.w   render_cam_y(pc),d0
        cmp.w   #-64,d0
        blt.s   .s6_out
        cmp.w   #VIEW_H+64,d0
        blt.s   .s6_in
.s6_out:
        rts
.s6_in:
        movem.l d2-d7/a3-a6,-(a7)
        movea.l G_SPR_TBL.w,a4
        movea.l a4,a6
        adda.w  $68(a2),a6              ; fg tile mask desc
        adda.w  $6a(a2),a4              ; sprite desc
        movea.l (a4),a4
        moveq   #0,d3
        move.w  $6c(a2),d3
        lsr.w   #2,d3                   ; frame * 3
        mulu.w  #$5556,d3               ; exact / 3 in high word (<=70 cyc vs 140 cyc divu)
        swap    d3                      ; d3.w = frame
        move.w  d3,d4
        lsl.w   #4,d3                   ; frame * 16
        lsl.w   #2,d4                   ; frame * 4
        add.w   d4,d3                   ; frame * 20
        adda.w  d3,a4                   ; a4 = sprite row data
        movea.l (a6)+,a1                ; a1 = fg mask source
        move.w  (a6)+,d7                ; h - 1
        move.w  (a6)+,d0                ; yoff
        move.w  (a6)+,d5                ; width (16 or 32)
        move.w  (a6)+,d1                ; xoff
        add.w   $26(a2),d0              ; wy
        add.w   $22(a2),d1              ; wx
        cmp.w   #63,d7
        ble.s   .h_ok
        moveq   #63,d7
.h_ok:
        ; Combine fg_mask | spr_mask and clip sprite planes by ~fg_mask into SPR_MASK_TMP
        lea     SPR_MASK_TMP,a3
        move.w  d7,d3
        cmp.w   #16,d5
        ble.s   .fg16
.fg32:  move.l  (a1)+,d6                ; fg_mask
        lea     16(a1),a1
        move.l  (a4)+,d4                ; spr_mask
        or.l    d6,d4
        move.l  d4,(a3)+                ; combined mask (+0)
        not.l   d6
        moveq   #3,d2
.fg32p: move.l  (a4)+,d4
        and.l   d6,d4
        move.l  d4,(a3)+                ; p0..p3
        dbra    d2,.fg32p
        dbra    d3,.fg32
        move.w  #20,spr_mask_stride
        move.w  #20,spr_src_stride
        move.w  #4,spr_plane_step
        bra.s   .go6
.fg16:  move.w  (a1)+,d6                ; fg tile mask (10 B/row)
        lea     8(a1),a1
        move.w  (a4)+,d4                ; sprite mask (20 B/row; high word of each long)
        addq.l  #2,a4
        or.w    d6,d4
        move.w  d4,(a3)+
        not.w   d6
        moveq   #3,d2
.fg16p: move.w  (a4)+,d4                ; p0..p3
        addq.l  #2,a4
        and.w   d6,d4
        move.w  d4,(a3)+
        dbra    d2,.fg16p
        dbra    d3,.fg16
        move.w  #10,spr_mask_stride
        move.w  #10,spr_src_stride
        move.w  #2,spr_plane_step
.go6:   lea     SPR_MASK_TMP,a1
        move.l  a1,a3
        clr.w   spr_flash_mode
        bsr.w   ste_blit_sprite
        movem.l (a7)+,d2-d7/a3-a6
        rts

; Night sky stars (idx 11, $0273fa): remap stock 160B screen offsets to BUF0/1
fi_stars_hook:
        tst.w   fi_play_active
        bne.s   ste_stars_draw
        movem.l d2-d3/a3-a4,-(a7)       ; original $273fa..$27401
        tst.w   $22ce.w
        jmp     $027402.l

ste_stars_restore:
        movem.l d0-d1/a0-a1,-(a7)
        move.w  draw_buf_idx(pc),d0
        beq.s   .sr_b0
        move.w  star_cnt1(pc),d1
        beq.s   .sr_done
        clr.w   star_cnt1
        lea     STAR_SAVE1,a0
        bra.s   .sr_lp_init
.sr_b0:
        move.w  star_cnt0(pc),d1
        beq.s   .sr_done
        clr.w   star_cnt0
        lea     STAR_SAVE0,a0
.sr_lp_init:
        subq.w  #1,d1
.sr_lp:
        movea.l (a0)+,a1
        move.w  (a0)+,d0
        bclr.b  d0,(a1)                 ; pure sky color 2: p0=0, p1=1, p2=0, p3=0
        bset.b  d0,2(a1)
        bclr.b  d0,4(a1)
        bclr.b  d0,6(a1)
        dbra    d1,.sr_lp
.sr_done:
        movem.l (a7)+,d0-d1/a0-a1
        rts

ste_stars_draw:
        tst.w   $22ce.w
        beq.w   .st_ret
        move.w  $216a.w,d0
        andi.w  #$1c,d0
        cmpi.w  #$10,d0
        bne.w   .st_ret
        movem.l d2-d7/a2-a5,-(a7)
        bsr.w   blt_wait_idle           ; ensure prior sprite/tile blit finished before CPU star reads!
        tst.w   star_tbl_inited
        bne.s   .st_pre_ok
        move.w  #1,star_tbl_inited
        lea     $02749c.l,a1
        lea     STAR_PRE_TBL,a2
        moveq   #STAR_MAX-1,d0
.st_pre_lp:
        moveq   #0,d5
        move.w  (a1),d5                 ; stock 160 B/row screen offset
        lea     6(a1),a1
        move.w  (a1)+,d2                ; bit_pos (<0 = end)
        bmi.s   .st_pre_ok
        divu.w  #160,d5                 ; y (20..126), rem = row_byte
        move.w  d5,d4
        mulu.w  #HW_STRIDE,d4
        move.w  d4,(a2)+                ; +0: y * HW_STRIDE
        swap    d5                      ; row_byte
        move.w  d5,d1
        lsr.w   #3,d1
        lsl.w   #4,d1
        btst    #0,d5
        beq.s   .st_pre_ev
        addq.w  #8,d1
.st_pre_ev:
        moveq   #7,d3
        sub.w   d2,d3
        add.w   d3,d1
        move.w  d1,(a2)+                ; +2: sx (0..319)
        dbra    d0,.st_pre_lp
.st_pre_ok:
        lea     $027474.l,a4            ; 40-byte star color table
        lea     $02749c.l,a0            ; stock 40-star descriptor table
        movea.l draw_play_addr(pc),a2
        moveq   #0,d6
        move.b  draw_fine_x(pc),d6      ; 0..15 horizontal scroll offset in BUF
        move.w  draw_buf_idx(pc),d0
        beq.s   .sd_b0
        lea     STAR_SAVE1,a5
        lea     star_cnt1(pc),a3
        bra.s   .sd_go
.sd_b0:
        lea     STAR_SAVE0,a5
        lea     star_cnt0(pc),a3
.sd_go:
        clr.w   (a3)
        moveq   #0,d7                   ; saved count
        move.l  a3,-(a7)
        lea     STAR_PRE_TBL,a3
.sd_lp:
        addq.l  #2,a0                   ; skip stock offset (precomputed in STAR_PRE_TBL!)
        move.w  (a0)+,d3                ; color table base
        move.w  (a0),d0                 ; phase 0..7
        add.w   d0,d3
        addq.w  #1,d0
        andi.w  #7,d0
        move.w  d0,(a0)+
        move.w  (a0)+,d2                ; bit_pos 0..7 (negative = end)
        bmi.s   .sd_end
        move.w  (a3)+,d4                ; y * HW_STRIDE
        move.w  (a3)+,d1                ; sx
        add.w   d6,d1                   ; buf_x = sx + draw_fine_x (0..334)
        move.w  d1,d0
        lsr.w   #4,d0
        lsl.w   #3,d0
        add.w   d0,d4                   ; + (buf_x >> 4) * 8
        btst    #3,d1
        beq.s   .sd_b_even
        addq.w  #1,d4
.sd_b_even:
        moveq   #7,d2
        move.w  d1,d0
        andi.w  #7,d0
        sub.w   d0,d2                   ; bit = 7 - (buf_x & 7)
        lea     (a2,d4.w),a1            ; pixel word byte address in BUF
        ; Draw only on pure sky color 2 (p0=0, p1=1, p2=0, p3=0)
        btst.b  d2,(a1)
        bne.s   .sd_lp
        btst.b  d2,2(a1)
        beq.s   .sd_lp
        btst.b  d2,4(a1)
        bne.s   .sd_lp
        btst.b  d2,6(a1)
        bne.s   .sd_lp
        move.b  (a4,d3.w),d1
        lsr.w   #1,d1
        bcc.s   .np0
        bset.b  d2,(a1)
.np0:   lsr.w   #1,d1
        bcs.s   .np1
        bclr.b  d2,2(a1)
.np1:   lsr.w   #1,d1
        bcc.s   .np2
        bset.b  d2,4(a1)
.np2:   lsr.w   #1,d1
        bcc.s   .np3
        bset.b  d2,6(a1)
.np3:   cmp.w   #STAR_MAX,d7
        bge.s   .sd_lp
        move.l  a1,(a5)+
        move.w  d2,(a5)+
        addq.w  #1,d7
        bra.s   .sd_lp
.sd_end:
        movea.l (a7)+,a3
        move.w  d7,(a3)
        movem.l (a7)+,d2-d7/a2-a5
.st_ret:
        rts

; ============================================================================
; ste_blit_sprite — Unified non-HOG STE Blitter masked sprite blitter
; Inputs:
;   a1 = plane source base (mask @ +0, p0..p3 @ +plane_step..+4*plane_step)
;   a3 = mask source base (same as a1 for idx 1/5/6)
;   a2 = object struct (sets $16(a2) bit 0 if drawn)
;   d0.w = world Y, d1.w = world X, d5.w = width (16 or 32), d7.w = height - 1
; ============================================================================
ste_blit_sprite:
        ; Y clip against [render_cam_y, render_cam_y + VIEW_H)
        move.w  render_cam_y(pc),d2
        add.w   #VIEW_H,d2              ; max_wy
        move.w  render_cam_y(pc),d3     ; min_wy
        cmp.w   d3,d0
        bge.s   .y_top_ok
        move.w  d3,d4
        sub.w   d0,d4                   ; top_clip
        cmp.w   d7,d4
        bgt.w   .s_done
        sub.w   d4,d7
        move.w  d3,d0                   ; clamped wy
        move.w  d4,d6
        mulu.w  spr_src_stride(pc),d4
        adda.w  d4,a1
        mulu.w  spr_mask_stride(pc),d6
        adda.w  d6,a3
        bra.s   .y_bot_ok
.y_top_ok:
        move.w  d2,d4
        sub.w   d0,d4                   ; rows remaining
        ble.w   .s_done
        cmp.w   d7,d4
        bgt.s   .y_bot_ok
        move.w  d4,d7
        subq.w  #1,d7
.y_bot_ok:
        addq.w  #1,d7                   ; d7 = visible rows (1..160)

        ; X clip against [render_cam_x, render_cam_x + VIEW_W)
        move.w  render_cam_x(pc),d2     ; min_wx
        move.w  d2,d3
        add.w   #VIEW_W,d3              ; max_wx
        move.w  d1,d4
        add.w   d5,d4                   ; spr_right = wx + w
        cmp.w   d2,d4
        ble.w   .s_done
        cmp.w   d3,d1
        bge.w   .s_done

        ; Sprite drawn! Set visibility flag $16(a2) bit 0
        bset.b  #0,$16(a2)

        ; Unclipped horizontal fast-path (~95% of sprites bypass general clipper)
        cmp.w   d2,d1
        blt.s   .gen_clip
        cmp.w   d3,d4
        bgt.s   .gen_clip
        move.w  d1,d2
        asr.w   #4,d2                   ; first_dcol
        move.w  d1,d4
        and.w   #$0f,d4                 ; skew (0..15)
        move.w  spr_plane_step(pc),d6
        lsr.w   #1,d6                   ; w_words (1 or 2)
        move.w  d6,d1
        subq.w  #1,d1
        add.w   d1,d1
        move.w  spr_src_stride(pc),d3
        sub.w   d1,d3
        move.w  d3,spr_src_yinc
        move.w  spr_mask_stride(pc),d3
        sub.w   d1,d3
        move.w  d3,spr_mask_yinc
        tst.w   d4
        beq.s   .uf_noskew
        addq.w  #1,d6                   ; xcount = w_words + 1 (2 or 3)
        move.w  #$ffff,d1
        lsr.w   d4,d1                   ; EM1 = $ffff >> skew
        move.w  d1,d5
        not.w   d5                      ; EM3 = ~EM1
        or.w    #$40,d4                 ; NFSR = 1, FXSR = 0
        bra.s   .uf_done
.uf_noskew:
        move.w  #$ffff,d1
        move.w  d1,d5
.uf_done:
        move.w  d4,spr_skew_ctrl
        move.w  d1,spr_em1
        move.w  d5,spr_em3
        move.w  d6,d3
        subq.w  #1,d3
        lsl.w   #3,d3
        move.w  #HW_STRIDE,d1
        sub.w   d3,d1
        move.w  d1,spr_dst_yinc
        bra.w   .have_dst_calc

.gen_clip:
        ; Compute BUF word range [first_dcol .. last_dcol] inside viewport [min_col .. max_col]
        move.w  d1,spr_wx
        move.w  d1,d6
        and.w   #$0f,d6                 ; skew = wx & 15
        move.w  d6,spr_skew

        move.w  d2,d4
        lsr.w   #4,d4                   ; min_col = min_wx >> 4
        move.w  d3,d6
        subq.w  #1,d6
        lsr.w   #4,d6                   ; max_col = (max_wx - 1) >> 4

        move.w  d1,d2
        asr.w   #4,d2                   ; spr_col0 = wx >> 4 (arithmetic for negative wx!)
        move.w  d1,d3
        add.w   d5,d3
        subq.w  #1,d3
        asr.w   #4,d3                   ; spr_col_last = (wx + w - 1) >> 4

        cmp.w   d4,d2
        bge.s   .cl_ok
        move.w  d4,d2                   ; first_dcol = max(min_col, spr_col0)
.cl_ok: cmp.w   d6,d3
        ble.s   .cr_ok
        move.w  d6,d3                   ; last_dcol = min(max_col, spr_col_last)
.cr_ok: move.w  d3,d6
        sub.w   d2,d6
        addq.w  #1,d6                   ; d6 = xcount (1..3)
        ble.w   .s_done
        move.w  d6,spr_xcount

        ; Compute FXSR/NFSR & src_off (in words)
        moveq   #0,d4                   ; skew_ctrl byte
        move.w  spr_wx(pc),d3
        asr.w   #4,d3
        move.w  d2,d5
        sub.w   d3,d5                   ; src_start_word = first_dcol - (wx >> 4)
        move.w  spr_plane_step(pc),d3
        lsr.w   #1,d3                   ; w_words (1 for 16px, 2 for 32px)
        move.w  spr_skew(pc),d4
        beq.s   .no_skew
        ; FXSR if src_start_word > 0
        moveq   #0,d1
        tst.w   d5
        beq.s   .no_fxsr
        subq.w  #1,d5
        or.w    #$80,d4                 ; FXSR = 1
        moveq   #1,d1
.no_fxsr:
        ; Never set NFSR when xcount == 1 (STE Blitter hardware bug: double-shift + missing SYINC)
        cmp.w   #1,d6
        beq.s   .no_nfsr_ok
        ; NFSR if (first_dcol - spr_col0 + xcount - 1) >= w_words
        movea.w d0,a6                   ; save wy in a6!
        move.w  spr_wx(pc),d0
        asr.w   #4,d0
        sub.w   d2,d0
        neg.w   d0                      ; first_dcol - spr_col0
        add.w   d6,d0
        subq.w  #1,d0
        cmp.w   d3,d0
        blt.s   .no_nfsr
        or.w    #$40,d4                 ; NFSR = 1
        subq.w  #1,d1                   ; net reads delta = FXSR - NFSR
.no_nfsr:
        move.w  a6,d0                   ; restore wy
.no_nfsr_ok:
        add.w   d6,d1                   ; reads = xcount + FXSR - NFSR
        bra.s   .have_ctrl
.no_skew:
        move.w  d6,d1                   ; reads = xcount
.have_ctrl:
        move.w  d4,spr_skew_ctrl
        add.w   d5,d5                   ; src byte offset
        adda.w  d5,a1
        adda.w  d5,a3

        ; syinc = stride - (reads - 1) * 2
        subq.w  #1,d1
        add.w   d1,d1
        move.w  spr_src_stride(pc),d3
        sub.w   d1,d3
        move.w  d3,spr_src_yinc
        move.w  spr_mask_stride(pc),d3
        sub.w   d1,d3
        move.w  d3,spr_mask_yinc

        ; dyinc = HW_STRIDE - (xcount - 1) * 8
        move.w  d6,d3
        subq.w  #1,d3
        lsl.w   #3,d3
        move.w  #HW_STRIDE,d1
        sub.w   d3,d1
        move.w  d1,spr_dst_yinc

        ; Build viewport-clipped endmasks EM1/EM2/EM3 (1 = write, 0 = protect DST!)
        ; Left pixel inside first_dcol: max(0, render_cam_x - (first_dcol<<4), spr_wx - (first_dcol<<4))
        move.w  d2,d3
        lsl.w   #4,d3                   ; col_px = first_dcol * 16
        move.w  render_cam_x(pc),d4
        sub.w   d3,d4
        bpl.s   .lb1
        moveq   #0,d4
.lb1:   move.w  spr_wx(pc),d5
        sub.w   d3,d5
        cmp.w   d4,d5
        ble.s   .lb2
        move.w  d5,d4
.lb2:   move.w  #$ffff,d1
        lsr.w   d4,d1                   ; d1 = EM1 candidate

        ; Right pixel inside last_dcol: min(15, (cam_x+319)-(last_dcol<<4), (wx+w-1)-(last_dcol<<4))
        move.w  d2,d3
        add.w   d6,d3
        subq.w  #1,d3
        lsl.w   #4,d3                   ; last_col_px
        move.w  render_cam_x(pc),d4
        addi.w  #VIEW_W-1,d4
        sub.w   d3,d4
        cmp.w   #15,d4
        ble.s   .rb1
        moveq   #15,d4
.rb1:   move.w  spr_wx(pc),d5
        move.w  spr_plane_step(pc),d3
        lsl.w   #3,d3                   ; 16 or 32
        add.w   d3,d5
        subq.w  #1,d5
        move.w  d2,d3
        add.w   d6,d3
        subq.w  #1,d3
        lsl.w   #4,d3
        sub.w   d3,d5
        cmp.w   d4,d5
        bge.s   .rb2
        move.w  d5,d4
.rb2:   moveq   #15,d3
        sub.w   d4,d3
        move.w  #$ffff,d5
        lsl.w   d3,d5                   ; d5 = EM3 candidate
        cmp.w   #1,d6
        bne.s   .em_ok
        and.w   d5,d1                   ; single word: merge EM1 & EM3!
.em_ok: move.w  d1,spr_em1
        move.w  d5,spr_em3

.have_dst_calc:
        ; Destination BUF address = BUF[draw_buf_idx] + (wy - win_ty*16)*HW_STRIDE + first_dcol*8
        move.w  draw_buf_idx(pc),d4
        move.w  d4,d5
        add.w   d5,d5                   ; idx*2
        move.w  d5,d3
        add.w   d3,d3                   ; idx*4
        lea     buf_bases(pc),a0
        movea.l (a0,d3.w),a4
        lea     buf_win_ty(pc),a0
        move.w  (a0,d5.w),d1
        lsl.w   #4,d1
        sub.w   d1,d0                   ; row offset inside BUF
        bmi.w   .s_done
        move.w  d0,d1
        add.w   d7,d1
        cmp.w   #HW_ROWS,d1
        bgt.w   .s_done
        mulu.w  #HW_STRIDE,d0
        and.l   #$0000ffff,d2
        lsl.l   #3,d2                   ; first_dcol * 8
        add.l   d2,d0
        adda.l  d0,a4                   ; a4 = dst address in BUF

        ; --- Save background rect onto per-buffer DIRTY_STACK & SAVE_BUF ---
        lea     dirty_cnt(pc),a0
        move.w  (a0,d5.w),d1
        cmp.w   #DIRTY_MAX,d1
        bge.w   .s_done                 ; stack full guard
        move.w  d6,d2
        lsl.w   #2,d2                   ; save_xwords = xcount * 4 (all 4 planes!)
        move.w  d2,d0
        add.w   d0,d0                   ; row bytes
        mulu.w  d7,d0                   ; total save bytes
        lea     save_ptr(pc),a0
        move.l  (a0,d3.w),d4            ; current save_ptr
        lea     save_bases(pc),a5
        move.l  (a5,d3.w),a6
        adda.l  #SAVE_SIZE,a6
        move.l  d4,d5
        add.l   d0,d5
        cmp.l   a6,d5
        bhi.w   .s_done                 ; save pool full guard
        move.l  d5,(a0,d3.w)

        ; Push dirty entry: (dst.l, save_xwords.w, rows.w, save_ptr.l)
        lea     dirty_cnt(pc),a0
        move.w  draw_buf_idx(pc),d5
        add.w   d5,d5
        addq.w  #1,(a0,d5.w)
        lea     dstack_bases(pc),a0
        movea.l (a0,d3.w),a0
        add.w   d1,d1
        add.w   d1,d1
        move.w  d1,d0
        add.w   d1,d1
        add.w   d0,d1                   ; d1 = d1 * 12 (20 cyc vs 44 cyc mulu)
        adda.w  d1,a0
        move.l  a4,(a0)+
        move.w  d2,(a0)+
        move.w  d7,(a0)+
        move.l  d4,(a0)+

        ; Blitter save: wait for prior sprite's pipelined OR p3 first!
        bsr.w   blt_wait_idle
        move.w  #$ffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  #$ffff,BLT_EM3.w
        move.w  #2,BLT_SXINC.w
        move.w  #2,BLT_DXINC.w
        move.w  #2,BLT_DYINC.w
        move.w  d2,d0
        add.w   d0,d0
        subq.w  #2,d0
        move.w  #HW_STRIDE,d1
        sub.w   d0,d1
        move.w  d1,BLT_SYINC.w
        move.l  a4,BLT_SADDR.w
        move.l  d4,BLT_DADDR.w
        move.w  d2,BLT_XCNT.w
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w
        move.b  #0,BLT_SKEW.w
        move.w  d7,d0
        bsr.w   blt_go_chunked

        ; --- Masked AND pass (4 planes, OP=1: SRC AND DST; BLT_EM2=$ffff & BLT_HOP=2 kept from SAVE) ---
        move.w  spr_em1(pc),BLT_EM1.w
        move.w  spr_em3(pc),BLT_EM3.w
        move.w  #2,BLT_SXINC.w
        move.w  #8,BLT_DXINC.w
        move.w  spr_dst_yinc(pc),BLT_DYINC.w
        move.w  spr_mask_yinc(pc),BLT_SYINC.w
        move.b  #1,BLT_OP.w             ; SRC AND DST
        move.b  spr_skew_ctrl+1(pc),BLT_SKEW.w

        lea     BLT_SADDR.w,a5          ; 0=SADDR, $e=DADDR, $12=XCNT, $14=YCNT, $18=CTRL
        move.w  d6,$12(a5)              ; BLT_XCNT persists across all 8 plane passes!
        movea.l a4,a0
        moveq   #3,d5
.and_lp:
        move.l  a3,(a5)
        move.l  a0,$e(a5)
        move.w  d7,$14(a5)
        move.b  blt_mode(pc),$18(a5)
        tst.b   $18(a5)
        bpl.s   .a_ok
.a_w:   bset.b  #7,$18(a5)
        bne.s   .a_w
.a_ok:  addq.l  #2,a0
        dbra    d5,.and_lp

        ; --- Plane OR pass (4 planes, OP=7: SRC OR DST; idx 5 planes 2/3 use ~mask OP=13) ---
        move.w  spr_plane_step(pc),d4
        move.w  spr_src_yinc(pc),BLT_SYINC.w
        move.b  #7,BLT_OP.w             ; SRC OR DST
        adda.w  d4,a1                   ; p0
        movea.l a4,a0
        bsr.s   .blt_or_wait
        adda.w  d4,a1                   ; p1
        addq.l  #2,a0
        bsr.s   .blt_or_wait
        adda.w  d4,a1                   ; p2
        addq.l  #2,a0

        tst.w   spr_flash_mode
        beq.s   .norm_p23
        move.w  spr_mask_yinc(pc),BLT_SYINC.w
        move.b  #13,BLT_OP.w            ; ~SRC OR DST (solid cyan/white flash)
        movea.l a3,a1
        bsr.s   .blt_or_wait
        addq.l  #2,a0
        bra.s   .fire_p3

.norm_p23:
        bsr.s   .blt_or_wait
        adda.w  d4,a1                   ; p3
        addq.l  #2,a0
.fire_p3:
        move.l  a1,(a5)
        move.l  a0,$e(a5)
        move.w  d7,$14(a5)
        move.b  blt_mode(pc),$18(a5)    ; fire & return immediately (overlaps next sprite!)
.s_done:
        rts

.blt_or_wait:
        move.l  a1,(a5)
        move.l  a0,$e(a5)
        move.w  d7,$14(a5)
        move.b  blt_mode(pc),$18(a5)
        tst.b   $18(a5)
        bpl.s   .bow_ok
.bow_w: bset.b  #7,$18(a5)
        bne.s   .bow_w
.bow_ok:
        rts

; ============================================================================
; Amiga 4-Ch 12,517 Hz Stereo STE DMA Audio + Virtual Paula + Copper + HAGA
; ============================================================================

; --- HAGA sidecar loader: a0=dest, d0=max_len, d1=4char name (e.g. 'FIAU') ---
; Returns d0.l = 1 if loaded (dest first long non-zero), 0 on failure.
haga_load_file:
        movem.l d1-d7/a0-a6,-(a7)
        trap    #7                      ; enter Supervisor, save caller SR on stack
        ori.w   #$0700,sr

        tst.w   $2cd6.w                 ; faded to black? blank HW pal so HAGA IRQ-mask never flashes $0bad!
        bne.s   .hl_noblk
        lea     $ffff8240.w,a2
        moveq   #7,d2
.hl_zp: clr.l   (a2)+
        dbra    d2,.hl_zp
.hl_noblk:
        tst.l   $08e4.l                 ; PP's resident HAGA base pointer
        beq.w   .hl_fail
        clr.l   (a0)                    ; sentinel so failure can never match stale magic

        ; Pause STE DMA cleanly during disk I/O (HAGA masks MFA & interrupts)
        tst.w   fi_dma_enabled
        beq.s   .hl_nodma1
        clr.b   DMA_CTRL.w
.hl_nodma1:
        lea     HAGA_PB,a2
        move.l  a0,(a2)                 ; +0: dest
        clr.l   4(a2)                   ; +4: offset = 0
        move.l  d0,8(a2)                ; +8: max_len
        clr.w   12(a2)                  ; +12: flags = 0 (read)
        move.l  d1,14(a2)               ; +14: 4-char filename (e.g. "FA0\0" or "FIAU")
        clr.l   18(a2)                  ; +18: NUL terminator + pad
        clr.l   22(a2)
        clr.w   26(a2)

        move.l  a0,-(a7)                ; save dest for sentinel check
        movea.l a2,a0
        movea.l $08e4.l,a1
        move.w  8(a1),d1
        jsr     (a1,d1.w)               ; HAGA load (preserves/restores MFA regs)
        movea.l (a7)+,a0

        tst.l   (a0)
        sne     d0
        ext.w   d0
        ext.l   d0
        neg.l   d0                      ; d0 = 1 if loaded, 0 if failed
        move.l  d0,-(a7)

        tst.w   fi_dma_enabled
        beq.s   .hl_nodma2
        move.w  dma_half_rate(pc),d0
        bsr.s   ste_dma_set_rate
.hl_nodma2:
        move.l  (a7)+,d0
        move.w  (a7)+,sr
        movem.l (a7)+,d1-d7/a0-a6
        rts
.hl_fail:
        moveq   #0,d0
        move.w  (a7)+,sr
        movem.l (a7)+,d1-d7/a0-a6
        rts

; Switch STE DMA sample rate (d0.w: 0=12,517 Hz/$01, 1=6,258 Hz/$00; caller SR=$2700)
ste_dma_set_rate:
        tst.w   fi_dma_enabled
        beq.w   .sr_rts
        movem.l d0-d1/a0,-(a7)
        clr.b   DMA_CTRL.w
        move.w  d0,dma_half_rate
        beq.s   .sr_12k
        move.l  #(1000<<16)|250,dma_ring_bytes
        move.l  #(125<<16)|24,dma_slot_samps
        move.b  #$00,DMA_MODE.w
        bra.s   .sr_go
.sr_12k:
        move.l  #(2000<<16)|500,dma_ring_bytes
        move.l  #(250<<16)|49,dma_slot_samps
        move.b  #$01,DMA_MODE.w
.sr_go:
        lea     DMA_RING_BASE,a0
        move.w  #(DMA_RING_BYTES/4)-1,d1
.sr_zr: clr.l   (a0)+
        dbra    d1,.sr_zr
        move.l  #DMA_RING_BASE,d0
        bsr.s   set_dma_ring
        move.b  #$03,DMA_CTRL.w
        move.w  #2,dma_wr_slot
        movem.l (a7)+,d0-d1/a0
.sr_rts:
        rts

; Set STE DMA frame start/end for active ring (dma_ring_bytes) at d0.l
set_dma_ring:
        move.l  d1,-(a7)
        move.l  d0,d1
        move.b  d1,DMA_START_LO.w
        lsr.l   #8,d1
        move.b  d1,DMA_START_MID.w
        lsr.w   #8,d1
        move.b  d1,DMA_START_HI.w
        moveq   #0,d1
        move.w  dma_ring_bytes(pc),d1
        add.l   d1,d0
        move.b  d0,DMA_END_LO.w
        lsr.l   #8,d0
        move.b  d0,DMA_END_MID.w
        lsr.w   #8,d0
        move.b  d0,DMA_END_HI.w
        move.l  (a7)+,d1
        rts

; Bus-error-safe Microwire send (d0.w = 11-bit LMC1992 command)
mw_send:
        move.w  #2000,d1
.mw_w1: cmpi.w  #$07ff,MW_MASK.w
        beq.s   .mw_go
        dbra    d1,.mw_w1
        rts
.mw_go: move.w  #$07ff,MW_MASK.w
        move.w  d0,MW_DATA.w
        move.w  #2000,d1
.mw_w2: cmpi.w  #$07ff,MW_MASK.w
        beq.s   .mw_ok
        dbra    d1,.mw_w2
.mw_ok: rts

; Initialize STE DMA Audio + LMC1992 + Virtual Paula + FIAU driver
; Returns fi_dma_enabled = 1 on success, 0 on fallback (STfm / missing FIAU).
ste_dma_init:
        movem.l d0-d3/a0-a2,-(a7)
        move.w  sr,-(a7)
        ori.w   #$0700,sr

        ; Bus-error-safe probe of STE DMA control register
        movea.l $8.w,a2
        movea.l a7,a1
        moveq   #0,d3
        move.l  #.no_dma,$8.w
        tst.b   DMA_CTRL.w
        moveq   #1,d3
.no_dma:
        movea.l a1,a7
        move.l  a2,$8.w
        tst.w   d3
        beq.w   .di_fail

        ; Load relocated Amiga Jason Page Paula player (FILES/FIAU -> $0a2000)
        lea     FIAU_BASE,a0
        move.l  #FIAU_MAX_LEN,d0
        move.l  #$46494155,d1           ; "FIAU"
        bsr.w   haga_load_file
        tst.l   d0
        beq.w   .di_fail
        cmpi.l  #$0eee0e17,FIAU_BASE    ; Jason Page period table magic check
        bne.w   .di_fail

        ; Build 16 x 256 B signed volume table at $0a3000: ((s8)samp * lvl) >> 5 (max +/-59)
        lea     VOL_TBL_BASE,a0
        moveq   #0,d1
.vt_l:  moveq   #0,d2
.vt_s:  move.b  d2,d0
        ext.w   d0
        muls.w  d1,d0
        asr.w   #5,d0
        move.b  d0,(a0)+
        addq.w  #1,d2
        cmp.w   #256,d2
        blt.s   .vt_s
        addq.w  #1,d1
        cmp.w   #16,d1
        blt.s   .vt_l

        ; Clear virtual Paula channels (4 x 48 B)
        lea     VCH_TABLE,a0
        moveq   #(4*VCH_SIZE/4)-1,d0
.zc:    clr.l   (a0)+
        dbra    d0,.zc
        lea     VCH_TABLE,a0
        move.l  #WAVE_CACHE_BASE,d0
        moveq   #3,d1
.zcb:   move.l  d0,VCH_CACHE_BUF(a0)
        addi.l  #WAVE_CACHE_SZ,d0
        lea     VCH_SIZE(a0),a0
        dbra    d1,.zcb
        clr.w   dummy_silence

        ; Stop Timer A & silence YM2149 safely (single-byte regs 7..10; preserve Port A reg 14!)
        clr.b   $fffffa19.w
        move.b  #7,$ffff8800.w
        move.b  $ffff8800.w,d0
        ori.b   #$3f,d0                 ; disable tone+noise on ch A/B/C
        move.b  #7,$ffff8800.w
        move.b  d0,$ffff8802.w
        moveq   #8,d0
.zym:   move.b  d0,$ffff8800.w
        clr.b   $ffff8802.w
        addq.b  #1,d0
        cmp.b   #10,d0
        ble.s   .zym

        ; Bus-error-safe LMC1992 Microwire init (0 dB master/L/R, flat EQ, mix YM+DMA)
        movea.l $8.w,a2
        movea.l a7,a1
        move.l  #.no_mw,$8.w
        lea     .mw_tbl(pc),a0
        moveq   #5,d2
.mw_lp: move.w  (a0)+,d0
        bsr.w   mw_send
        dbra    d2,.mw_lp
.no_mw: movea.l a1,a7
        move.l  a2,$8.w
        bra.s   .mw_done
.mw_tbl:
        dc.w    $04e8,$0554,$0514,$0486,$0446,$0401
.mw_done:

        ; Start continuous 12,517 Hz signed 8-bit stereo DMA ring
        clr.b   audio_busy
        move.w  #1,fi_dma_enabled
        moveq   #0,d0
        bsr.w   ste_dma_set_rate

.di_fail:
        move.w  (a7)+,sr
        movem.l (a7)+,d0-d3/a0-a2
        rts

; --- Load FA0..FA7 or FAT (d0.w = 0..7 for W0..W7, 8 for TE01) ---
load_fa_bank:
        movem.l d1-d2/a0-a1,-(a7)
        cmp.w   #8,d0
        beq.s   .lf_te
        cmp.w   #7,d0
        bhi.w   .lf_err
        move.w  d0,d2
        tst.w   d0
        bne.s   .lf_world
        lea     FA0_TITLE_BASE,a0
        move.l  #FA0_TITLE_MAX,d0
        move.l  #$46413000,d1           ; "FA0\0"
        bra.s   .lf_go
.lf_world:
        lea     FA_WORLD_BASE,a0
        move.l  #FA_WORLD_MAX,d0
        move.l  #$46413000,d1           ; "FA0\0"
        lsl.w   #8,d2
        add.w   d2,d1                   ; "FA1\0".."FA7\0"
        lsr.w   #8,d2
        bra.s   .lf_go
.lf_te:
        moveq   #8,d2
        lea     FA_WORLD_BASE,a0
        move.l  #FA_WORLD_MAX,d0
        move.l  #$46415400,d1           ; "FAT\0"
.lf_go:
        move.l  a0,-(a7)
        bsr.w   haga_load_file
        movea.l (a7)+,a0
        tst.l   d0
        beq.w   .lf_err
        cmpi.l  #$46494155,(a0)         ; "FIAU"
        bne.w   .lf_err
        move.l  a0,d0
        lea     cur_fa_base(pc),a1
        move.l  d0,(a1)+                ; cur_fa_base
        move.l  d0,d1
        add.l   4(a0),d1
        move.l  d1,(a1)+                ; cur_samp_ptr
        move.l  d0,d1
        add.l   8(a0),d1
        move.l  d1,(a1)+                ; cur_song_ptr
        move.w  d2,fi_dma_world         ; store real world_id (0..8) before reusing d2
        lea     12(a0),a0
        moveq   #1,d2                   ; cur_sky_ptr, cur_ocn_ptr
.lfp:   move.l  (a0)+,d1
        beq.s   .lfp0
        add.l   d0,d1
.lfp0:  move.l  d1,(a1)+
        dbra    d2,.lfp
        move.l  (a0)+,(a1)+             ; cur_sky_len + cur_ocn_len
        move.l  (a0)+,(a1)+             ; cur_num_songs + cur_fa_flags
        clr.l   prev_sky_ptr
        lea     VCH_TABLE,a1
        moveq   #3,d2
.lfc:   clr.l   VCH_CACHE_PTR(a1)
        lea     VCH_SIZE(a1),a1
        dbra    d2,.lfc
        moveq   #1,d0
        movem.l (a7)+,d1-d2/a0-a1
        rts
.lf_err:
        clr.w   cur_sky_len
        clr.w   cur_ocn_len
        clr.w   cur_fa_flags
        moveq   #0,d0
        movem.l (a7)+,d1-d2/a0-a1
        rts

; ============================================================================
; Audio API & World Load Hooks (100% stock YM2149 fallback when fi_dma_enabled=0)
; ============================================================================
fi_vbl_install_hook:
        tst.w   fi_ste_enabled
        bne.s   .vi_ste
        move.l  #$00005fe2,$70.w        ; original $5fd8..$5fdf
        rts
.vi_ste:
        move.l  #$00005fe2,orig_vbl_vec
        move.l  #ste_vbl_wrap,$70.w
        rts

fi_world_load_hook:
        move.w  d0,wl_req_id
        pea     .after_wl(pc)
        movem.l d2-d3/a2,-(a7)          ; original $73cc..$73d3
        cmp.w   $2174.w,d0
        jmp     $0073d4.l
.after_wl:
        tst.w   fi_ste_enabled
        beq.s   .wl_ret
        move.w  wl_req_id(pc),d0
        subq.w  #5,d0                   ; file_id 5..12 -> world 0..7
        bmi.s   .wl_ret
        cmp.w   #7,d0
        bhi.s   .wl_ret
        move.w  d0,cur_world_id
        tst.w   fi_dma_enabled
        beq.s   .wl_ret
        cmp.w   fi_dma_world(pc),d0
        beq.s   .wl_chk_tb
        bsr.w   load_fa_bank
.wl_chk_tb:
        tst.w   fi_play_active
        bne.s   .wl_ret
        tst.w   cur_world_id
        bne.s   .wl_tb_norm
        tst.w   cur_fa_flags
        beq.s   .wl_tb_norm
        move.w  #-1,prev_title_fade
        bsr.w   ste_maybe_build_title_tbl
        move.l  #ste_tb_title_top,G_TB_ENTRY_13.l
        rts
.wl_tb_norm:
        move.l  #G_TB_ORIG_TOP,G_TB_ENTRY_13.l
.wl_ret:
        rts

fi_snd_init_ta_hook:
        tst.w   fi_ste_enabled
        beq.s   .ta_fb
        bsr.w   ste_dma_init
        tst.w   fi_dma_enabled
        bne.s   .ta_rts
.ta_fb: clr.b   $fffffa19.w             ; original $306aa..$306b5 (STfm fallback!)
        move.l  #$000306d0,$134.w
        jmp     $000306b6.l
.ta_rts:
        rts

fi_snd_init_mod_hook:
        tst.w   fi_dma_enabled
        bne.s   .im_dma
        movea.l a1,a0                   ; original $306f0..$306f9
        movem.l a2-a3,-(a7)
        move.l  a0,$443e.w
        jmp     $000306fa.l
.im_dma:
        movem.l d0-d1/a0-a1,-(a7)
        cmpa.l  #$0002d55a,a1           ; TE01 map music inside FIRA1 ($2d55a..$305ff)?
        blo.s   .im_world
        cmpa.l  #$00030600,a1
        bhs.s   .im_world
        tst.w   fi_dma_world
        bmi.s   .im_load_te
        cmpi.l  #$00007546,16(a7)       ; skip redundant TE01 header-reset ($0077d0->$007540)
        beq.s   .im_done
.im_load_te:
        move.l  #G_TB_ORIG_TOP,G_TB_ENTRY_13.l ; clear Title copper bars before Map load!
        cmpi.w  #8,fi_dma_world
        beq.s   .im_go
        moveq   #8,d0                   ; load FAT (TE01)
        bsr.w   load_fa_bank
        bra.s   .im_go
.im_world:
        move.w  cur_world_id(pc),d0
        bmi.s   .im_done
        cmp.w   fi_dma_world(pc),d0
        beq.s   .im_go
        bsr.w   load_fa_bank            ; reload FA1..FA7 after returning from TE01!
.im_go:
        tst.l   cur_samp_ptr
        beq.s   .im_done
        movea.l cur_samp_ptr(pc),a0
        movea.l cur_song_ptr(pc),a1
        jsr     AM_INIT_MOD
.im_done:
        movem.l (a7)+,d0-d1/a0-a1
        rts

fi_snd_start_song_hook:
        tst.w   fi_dma_enabled
        bne.s   .ss_dma
        move.l  d0,-(a7)                ; original $30762..$30769
        moveq   #-1,d1
        move.w  d1,$44d0.w
        jmp     $0003076a.l
.ss_dma:
        cmp.w   cur_num_songs(pc),d0
        blo.s   .ss_ok
        moveq   #0,d0
.ss_ok: move.w  d0,fi_dma_song_id
        jmp     AM_START_SONG

fi_snd_stop_all_hook:
        tst.w   fi_dma_enabled
        bne.s   .sa_dma
        movem.l d3/a2,-(a7)             ; original $30874..$3087b
        trap    #7
        trap    #5
        jmp     $0003087c.l
.sa_dma:
        move.w  #-1,fi_dma_song_id
        jmp     AM_STOP_ALL

fi_snd_fade_hook:
        tst.w   fi_dma_enabled
        bne.s   .sf_dma
        move.b  d1,$44d6.w              ; original $308e4..$308eb
        move.b  d0,$44d7.w
        jmp     $000308ec.l
.sf_dma:
        jmp     AM_SET_FADE

fi_snd_sfx4_hook:
        tst.w   fi_dma_enabled
        bne.s   .x4_dma
        movem.l d2-d3,-(a7)             ; original $30910..$30917
        move.l  d0,d2
        move.l  d1,d3
        jmp     $00030918.l
.x4_dma:
        addq.w  #1,fi_dma_sfx_cnt
        jmp     AM_SFX_4CH

fi_snd_sfx1_hook:
        tst.w   fi_dma_enabled
        bne.s   .x1_dma
        cmpi.b  #-1,d0                  ; original $30940..$30947
        beq.s   .x1_eq
        cmpi.w  #3,d1
        jmp     $0003094a.l
.x1_eq: jmp     $00030988.l
.x1_dma:
        cmpi.b  #-1,d0
        beq.s   .x1_rts
        addq.w  #1,fi_dma_sfx_cnt
.x1_rts:
        jmp     AM_SFX_1CH

; ============================================================================
; Virtual Paula 4-Channel Engine (called by relocated FIAU @ $0a2000)
; Exact Amiga Paula latch semantics:
;   cmd 17 (stop) sets ACTIVE=0, NEXT=silence
;   cmd 16 (start) immediately latches NEXT_PTR/LEN -> CUR_PTR/LEN, POS=0, ACTIVE=(len>2)
;   update writes VOL, STEP, NEXT_PTR/LEN (for reload / next cmd 16)
; ============================================================================
vpaula_silence:
        movem.l d0/a0,-(a7)
        lea     VCH_TABLE,a0
        moveq   #3,d0
.vs_lp: clr.w   VCH_VOL(a0)
        clr.w   VCH_ACTIVE(a0)          ; clears ACTIVE + PENDING
        clr.w   VCH_LAST_PER(a0)
        lea     VCH_SIZE(a0),a0
        dbra    d0,.vs_lp
        movem.l (a7)+,d0/a0
        rts

; Called from FIAU+$6e0: d0.w = vol (0..63), d3.w = ch (0..3), a2 = am_ch_struct
vpaula_update:
        movem.l d0-d3/d7/a0-a1,-(a7)
        move.w  d3,d7
        lsl.w   #4,d7
        move.w  d7,d2
        add.w   d7,d7
        add.w   d2,d7                   ; ch * 48 (26 cyc vs 46 cyc mulu)
        lea     VCH_TABLE,a1
        adda.w  d7,a1

        ; Clamp volume 0..63
        tst.w   d0
        bpl.s   .vu_vp
        moveq   #0,d0
.vu_vp: cmp.w   #63,d0
        ble.s   .vu_vo
        moveq   #63,d0
.vu_vo: move.w  d0,VCH_VOL(a1)

        ; Period -> 16.16 step (cached by period | (dma_half_rate<<15) to skip 123-cyc divu.w!)
        move.w  $2a(a2),d1
        cmp.w   #71,d1
        blt.s   .vu_noper
        move.w  d1,d2
        tst.w   dma_half_rate
        beq.s   .vu_key
        bset    #15,d2
.vu_key:
        cmp.w   VCH_LAST_PER(a1),d2
        beq.s   .vu_noper
        move.w  d2,VCH_LAST_PER(a1)
        move.l  #4642439,d0
        divu.w  d1,d0
        and.l   #$0000ffff,d0
        lsl.l   #2,d0
        tst.w   dma_half_rate
        beq.s   .vu_r12
        add.l   d0,d0                   ; 6,258 Hz exact 2x step!
.vu_r12:
        swap    d0
        move.w  d0,VCH_STEP_INT(a1)
        swap    d0
        move.w  d0,VCH_STEP_FRAC(a1)
.vu_noper:
        ; Compute next DMA pointer & byte length (matches Amiga $a26f8..$a272e)
        move.l  $3c(a2),d0
        beq.s   .vu_sil
        moveq   #0,d1
        move.w  $38(a2),d1              ; word length
        add.l   d1,d1                   ; byte length
        movea.l $34(a2),a0
        adda.l  d1,a0
        suba.l  d0,a0
        move.l  a0,VCH_NEXT_PTR(a1)
        move.l  d1,VCH_NEXT_LEN(a1)
        bra.s   .vu_done
.vu_sil:
        lea     dummy_silence(pc),a0
        move.l  a0,VCH_NEXT_PTR(a1)
        move.l  #2,VCH_NEXT_LEN(a1)
.vu_done:
        movem.l (a7)+,d0-d3/d7/a0-a1
        rts

; Called from FIAU+$81e (cmd 16): d3.w = ch (0..3)
; Immediately latch NEXT_PTR/LEN (one-shot voices clear $3c(a2)=0 right after DMA_ON!).
vpaula_start:
        movem.l d0-d1/a0,-(a7)
        move.w  d3,d0
        mulu.w  #VCH_SIZE,d0
        lea     VCH_TABLE,a0
        adda.w  d0,a0
        move.l  VCH_NEXT_PTR(a0),VCH_CUR_PTR(a0)
        move.l  VCH_NEXT_LEN(a0),d0
        move.l  d0,VCH_CUR_LEN(a0)
        clr.w   VCH_POS_INT(a0)
        clr.w   VCH_POS_FRAC(a0)
        cmp.l   #2,d0
        sgt.b   d1
        neg.b   d1
        move.b  d1,VCH_ACTIVE(a0)
        movem.l (a7)+,d0-d1/a0
        rts

; Called from FIAU+$838 (cmd 17 & bsr.w): d3.w = ch (0..3), returns d2 = 1
vpaula_stop:
        movem.l d0/a0-a1,-(a7)
        move.w  d3,d0
        mulu.w  #VCH_SIZE,d0
        lea     VCH_TABLE,a0
        adda.w  d0,a0
        clr.w   VCH_ACTIVE(a0)          ; clears ACTIVE + PENDING
        lea     dummy_silence(pc),a1
        move.l  a1,VCH_NEXT_PTR(a0)
        move.l  #2,VCH_NEXT_LEN(a0)
        movem.l (a7)+,d0/a0-a1
        moveq   #1,d2
        rts

; ============================================================================
; Permanent VBL Wrapper (IPL 4 DMA mixing so IPL 6 Timer B always preempts!)
; ============================================================================
ste_vbl_wrap:
        tst.w   fi_play_active
        beq.s   .vw_menu
        move.b  #$80,blt_mode           ; drop bottom-border HOG at HBL=0
        bra.s   .vw_run_orig
.vw_menu:
        tst.w   cur_world_id
        bne.s   .vw_run_orig
        tst.w   cur_fa_flags
        beq.s   .vw_run_orig
        bsr.w   ste_maybe_build_title_tbl
.vw_run_orig:
        tst.w   fi_dma_enabled
        beq.s   .vw_tail
        ; Call orig_vbl_vec ($5fe2) FIRST so Timer D & TOS VBL always run at HBL=0!
        ; (fi_ste_enabled=1 guarantees 68000 6-byte exception frame: sr.w + pc.l)
        pea     .vw_after_orig(pc)
        move.w  sr,-(a7)
        move.l  orig_vbl_vec(pc),-(a7)
        rts
.vw_after_orig:
        bsr.s   dma_vbl_service
        rte
.vw_tail:
        move.l  orig_vbl_vec(pc),-(a7)
        rts

; Cursor-tracked 50.07 Hz stereo DMA ring service (4 x 500 B slots = 2,000 B)
dma_vbl_service:
        tas.b   audio_busy
        bne.w   .dvs_rts
        move.w  sr,-(a7)
        move.w  #$2400,sr               ; IPL 4: blocks VBL reentry, Timer B (IPL 6) preempts!
        movem.l d0-d7/a0-a6,-(a7)

        ; Atomic read of live 24-bit STE DMA playback cursor
.rd_cnt:
        moveq   #0,d0
        move.b  DMA_CNT_HI.w,d0
        move.b  DMA_CNT_MID.w,d1
        move.b  DMA_CNT_LO.w,d2
        cmp.b   DMA_CNT_MID.w,d1
        bne.s   .rd_cnt
        cmp.b   DMA_CNT_HI.w,d0
        bne.s   .rd_cnt
        lsl.l   #8,d0
        move.b  d1,d0
        lsl.l   #8,d0
        move.b  d2,d0

        lea     DMA_RING_BASE,a5
        sub.l   a5,d0                   ; rd_off (0..dma_ring_bytes-1)
        bmi.s   .rd_0
        moveq   #0,d1
        move.w  dma_ring_bytes(pc),d1
        cmp.l   d1,d0
        blt.s   .rd_ok
.rd_0:  moveq   #0,d0
.rd_ok:
        move.w  dma_wr_slot(pc),d1
        mulu.w  dma_slot_bytes(pc),d1
        sub.w   d1,d0                   ; free bytes behind rd_off
        bpl.s   .df_ok
        add.w   dma_ring_bytes(pc),d0
.df_ok:
        moveq   #1,d6                   ; max 2 slots per VBL
.sl_lp:
        cmp.w   dma_slot_bytes(pc),d0
        blt.s   .dvs_done
        sub.w   dma_slot_bytes(pc),d0
        move.w  d0,-(a7)
        move.w  d6,-(a7)

        move.w  dma_wr_slot(pc),d1
        mulu.w  dma_slot_bytes(pc),d1
        lea     (a5,d1.w),a4            ; slot start (500 B @ 12.5k or 250 B @ 6.25k)

        move.l  a4,-(a7)
        move.l  a5,-(a7)
        jsr     AM_TICK                 ; 1 exact 50.07 Hz PAL tick per 500 B slot!
        addq.l  #1,fi_dma_ticks
        move.l  4(a7),a4
        bsr.s   mix_250_stereo
        addq.l  #1,fi_dma_slots
        move.l  (a7)+,a5
        addq.l  #4,a7

        move.w  dma_wr_slot(pc),d1
        addq.w  #1,d1
        andi.w  #3,d1
        move.w  d1,dma_wr_slot

        move.w  (a7)+,d6
        move.w  (a7)+,d0
        dbra    d6,.sl_lp

.dvs_done:
        movem.l (a7)+,d0-d7/a0-a6
        move.w  (a7)+,sr
        clr.b   audio_busy
.dvs_rts:
        rts

; Mix dma_slot_samps stereo samples into a4 (1-pass stereo-pair fast path!):
;   Left  (even bytes): Ch 0 + Ch 3
;   Right (odd  bytes): Ch 1 + Ch 2
mix_250_stereo:
        lea     VCH_TABLE,a0            ; Ch 0
        lea     VCH_TABLE+3*VCH_SIZE,a1 ; Ch 3
        movea.l a4,a3
        bsr.s   mix_side_stereo
        lea     VCH_TABLE+1*VCH_SIZE,a0 ; Ch 1
        lea     VCH_TABLE+2*VCH_SIZE,a1 ; Ch 2
        lea     1(a4),a3
        bsr.s   mix_side_stereo
        tst.w   fi_play_active          ; gentle 75/25 stereo crossfeed on Title (FA0) & Map (FAT) only
        bne.s   .m2_rts
        movea.l a4,a0
        move.w  dma_slot_samps(pc),d7
        subq.w  #1,d7
.cf_lp: move.b  (a0),d0
        ext.w   d0
        move.b  1(a0),d1
        ext.w   d1
        move.w  d0,d2
        sub.w   d1,d2
        asr.w   #2,d2                   ; (L - R) >> 2 -> L' = 0.75*L + 0.25*R, R' = 0.75*R + 0.25*L
        sub.w   d2,d0
        add.w   d2,d1
        move.b  d0,(a0)+
        move.b  d1,(a0)+
        dbra    d7,.cf_lp
.m2_rts:
        rts

; Mix one stereo side: a0=chA, a1=chB, a3=dst (even or odd byte). Preserves a4!
mix_side_stereo:
        tst.b   VCH_ACTIVE(a0)
        beq.w   ms_onlyB
        cmp.w   #4,VCH_VOL(a0)
        blt.w   ms_onlyB
        tst.b   VCH_ACTIVE(a1)
        beq.w   ms_onlyA
        cmp.w   #4,VCH_VOL(a1)
        blt.w   ms_onlyA
        ; Both channels active (vol >= 4): try 1-pass cached stereo-pair mixers!
        movem.l a0-a1,-(a7)             ; 0(a7)=chA, 4(a7)=chB
        movea.l a0,a1
        bsr.w   try_prep_wave
        tst.w   d0
        beq.s   .ms_chkB
        move.l  a0,-(a7)                ; 2(a7)=cacheA
        move.w  d5,-(a7)                ; 0(a7)=lenA.w
        movea.l 10(a7),a1               ; chB
        bsr.w   try_prep_wave
        tst.w   d0
        bne.w   mix_pair_w
        movea.l 10(a7),a1               ; long=chB
        movea.l 6(a7),a2                ; wave=chA
        bra.w   mix_pair_lw
.ms_chkB:
        movea.l 4(a7),a1                ; chB
        bsr.w   try_prep_wave
        tst.w   d0
        beq.s   ms_fb2
        move.l  a0,-(a7)                ; 2(a7)=cacheB
        move.w  d5,-(a7)                ; 0(a7)=lenB.w
        movea.l 6(a7),a1                ; long=chA
        movea.l 10(a7),a2               ; wave=chB
        bra.w   mix_pair_lw
ms_fb2:
        movea.l 4(a7),a1                ; chB
        bsr.w   chk_nonwrap
        bhs.s   .ms_fb2_slow
        move.w  d2,d5                   ; d5 = posB_i (preserved across 2nd chk_nonwrap)
        movea.l 0(a7),a1                ; chA
        bsr.w   chk_nonwrap             ; d2 = posA_i, d3 = stepA_i, a1 = chA
        blo.w   mix_pair_ll
.ms_fb2_slow:
        movem.l (a7)+,a0-a1
        move.l  a1,-(a7)
        move.l  a3,-(a7)
        movea.l a0,a1
        bsr.w   mix_ch_replace_250
        movea.l (a7)+,a3
        movea.l (a7)+,a1
        bra.w   mix_ch_add_250
ms_onlyA:
        movea.l a0,a1
ms_onlyB:
        bra.w   mix_ch_replace_250

; 1-pass 5x-unrolled mixer: long non-wrapping sample (a1) + cached wave (a2).
; Entry stack: 0(a7)=lenW.w, 2(a7)=cacheW.l, 6(a7)=chA.l, 10(a7)=chB.l
mix_pair_lw:
        bsr.w   chk_nonwrap
        blo.s   .mplw_ok
        addq.l  #6,a7
        bra.w   ms_fb2
.mplw_ok:
        move.w  (a7)+,d5                ; lenW.w
        movea.l (a7)+,a0                ; cacheW
        addq.l  #8,a7                   ; drop chA/chB
        move.l  a4,-(a7)
        move.l  a1,-(a7)                ; chLong
        move.l  a2,-(a7)                ; chWave
        move.w  dma_loop_cnt(pc),-(a7)  ; 0(a7)=loop_cnt.w, 2(a7)=chWave, 6(a7)=chLong, 10(a7)=saved a4

        movea.l a0,a4                   ; tmp cacheW
        movea.l VCH_CUR_PTR(a1),a0      ; a0=long_src
        bsr.w   get_vol_row             ; a2=vol_tbl_row (clobbers d0)
        move.w  VCH_POS_FRAC(a1),d0
        move.w  VCH_STEP_FRAC(a1),d1
        movea.l 2(a7),a1                ; a1=chWave (from stack!)
        move.w  VCH_POS_FRAC(a1),d4
        move.w  VCH_POS_INT(a1),d6
        move.w  VCH_STEP_INT(a1),d7
        cmp.w   d5,d6
        blo.s   .mplw_w0
        moveq   #0,d6
.mplw_w0:
        movea.w d5,a5                   ; a5=lenW.w
        move.l  a4,d5
        movea.w VCH_STEP_FRAC(a1),a4    ; a4=stepW_frac
        movea.l d5,a1                   ; a1=cacheW
        moveq   #0,d5                   ; keep bits 8..31 == 0!
.mplw_lp:
        move.b  (a0,d2.w),d5
        move.b  (a2,d5.w),d5
        add.b   (a1,d6.w),d5
        move.b  d5,(a3)
        add.w   d1,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d6

        move.b  (a0,d2.w),d5
        move.b  (a2,d5.w),d5
        add.b   (a1,d6.w),d5
        move.b  d5,2(a3)
        add.w   d1,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d6

        move.b  (a0,d2.w),d5
        move.b  (a2,d5.w),d5
        add.b   (a1,d6.w),d5
        move.b  d5,4(a3)
        add.w   d1,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d6

        move.b  (a0,d2.w),d5
        move.b  (a2,d5.w),d5
        add.b   (a1,d6.w),d5
        move.b  d5,6(a3)
        add.w   d1,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d6

        move.b  (a0,d2.w),d5
        move.b  (a2,d5.w),d5
        add.b   (a1,d6.w),d5
        move.b  d5,8(a3)
        add.w   d1,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d6

        lea     10(a3),a3
.mplw_wr:
        cmp.w   a5,d6
        blo.s   .mplw_nx
        sub.w   a5,d6
        bra.s   .mplw_wr
.mplw_nx:
        subq.w  #1,(a7)
        bpl.w   .mplw_lp

        addq.l  #2,a7
        movea.l (a7)+,a2                ; chWave
        move.w  d4,VCH_POS_FRAC(a2)
        move.w  d6,VCH_POS_INT(a2)
        movea.l (a7)+,a2                ; chLong
        move.w  d0,VCH_POS_FRAC(a2)
        move.w  d2,VCH_POS_INT(a2)
        movea.l (a7)+,a4
        rts

; 1-pass 5x-unrolled stereo-pair mixer (ZERO add.b RMW!)
; Entry stack: 0(a7)=lenA.w, 2(a7)=cacheA.l, 6(a7)=chA.l, 10(a7)=chB.l
; Inputs: a0=cacheB, d5.w=lenB, a3=dst (a4 untouched)
mix_pair_w:
        move.w  (a7)+,d4                ; lenA.w
        movea.l a0,a1                   ; cacheB
        movea.l (a7)+,a0                ; cacheA
        movea.w d5,a5                   ; lenB.w
        move.w  d4,-(a7)                ; 2(a7)=lenA.w
        move.w  dma_loop_cnt(pc),-(a7)  ; 0(a7)=loop_cnt.w, 4(a7)=chA.l, 8(a7)=chB.l

        movea.l 4(a7),a2                ; chA
        move.w  VCH_POS_FRAC(a2),d0
        move.w  VCH_STEP_FRAC(a2),d1
        move.w  VCH_POS_INT(a2),d2
        move.w  VCH_STEP_INT(a2),d3
        cmp.w   d4,d2
        blo.s   .mpw_a0
        moveq   #0,d2
.mpw_a0:
        movea.l 8(a7),a2                ; chB
        move.w  VCH_POS_FRAC(a2),d4
        move.w  VCH_POS_INT(a2),d6
        move.w  VCH_STEP_INT(a2),d7
        cmp.w   a5,d6
        blo.s   .mpw_b0
        moveq   #0,d6
.mpw_b0:
        movea.w VCH_STEP_FRAC(a2),a2    ; stepB_frac (add.w An,Dn sets X=C!)

.mpw_lp:
        move.b  (a0,d2.w),d5
        add.b   (a1,d6.w),d5
        move.b  d5,(a3)
        add.w   d1,d0
        addx.w  d3,d2
        add.w   a2,d4
        addx.w  d7,d6

        move.b  (a0,d2.w),d5
        add.b   (a1,d6.w),d5
        move.b  d5,2(a3)
        add.w   d1,d0
        addx.w  d3,d2
        add.w   a2,d4
        addx.w  d7,d6

        move.b  (a0,d2.w),d5
        add.b   (a1,d6.w),d5
        move.b  d5,4(a3)
        add.w   d1,d0
        addx.w  d3,d2
        add.w   a2,d4
        addx.w  d7,d6

        move.b  (a0,d2.w),d5
        add.b   (a1,d6.w),d5
        move.b  d5,6(a3)
        add.w   d1,d0
        addx.w  d3,d2
        add.w   a2,d4
        addx.w  d7,d6

        move.b  (a0,d2.w),d5
        add.b   (a1,d6.w),d5
        move.b  d5,8(a3)
        add.w   d1,d0
        addx.w  d3,d2
        add.w   a2,d4
        addx.w  d7,d6

        lea     10(a3),a3
.mpw_wa:
        cmp.w   2(a7),d2
        blo.s   .mpw_wb
        sub.w   2(a7),d2
        bra.s   .mpw_wa
.mpw_wb:
        cmp.w   a5,d6
        blo.s   .mpw_nx
        sub.w   a5,d6
        bra.s   .mpw_wb
.mpw_nx:
        subq.w  #1,(a7)
        bpl.s   .mpw_lp

        addq.l  #4,a7                   ; drop loop_cnt.w + lenA.w
        movea.l (a7)+,a2                ; chA
        move.w  d0,VCH_POS_FRAC(a2)
        move.w  d2,VCH_POS_INT(a2)
        movea.l (a7)+,a2                ; chB
        move.w  d4,VCH_POS_FRAC(a2)
        move.w  d6,VCH_POS_INT(a2)
        rts

; 1-pass 5x-unrolled non-wrapping mixer: long (a1=chA) + long (10(a7)=chB), ZERO add.b RMW, ZERO wrap!
; Entry stack: 0(a7)=chA.l, 4(a7)=chB.l; d2.w=posA_i, d3.w=stepA_i, d5.w=posB_i
mix_pair_ll:
        move.l  a4,-(a7)
        move.w  dma_loop_cnt(pc),-(a7)  ; 0(a7)=loop_cnt, 2(a7)=saved_a4, 6(a7)=chA, 10(a7)=chB
        move.w  d5,d6                   ; d6=posB_i
        ; a1 is already chA from ms_fb2
        bsr.w   get_vol_row             ; a2=volA (clobbers d0, d7)
        movea.l a2,a5                   ; a5=volA
        movea.l 10(a7),a1               ; a1=chB
        bsr.w   get_vol_row             ; a2=volB (clobbers d0, d7)
        exg     a2,a5                   ; a2=volA, a5=volB
        move.w  VCH_STEP_INT(a1),d7     ; d7=stepB_i (MUST load after get_vol_row!)
        move.w  VCH_POS_FRAC(a1),d4     ; d4=posB_f
        movea.w VCH_STEP_FRAC(a1),a6    ; a6=stepB_f
        movea.l VCH_CUR_PTR(a1),a1      ; a1=srcB
        movea.l 6(a7),a0                ; a0=chA
        move.w  VCH_POS_FRAC(a0),d0     ; d0=posA_f
        movea.w VCH_STEP_FRAC(a0),a4    ; a4=stepA_f
        movea.l VCH_CUR_PTR(a0),a0      ; a0=srcA
        moveq   #0,d1                   ; keep bits 8..31 == 0
        moveq   #0,d5                   ; keep bits 8..31 == 0
.mpll_lp:
        move.b  (a0,d2.w),d1
        move.b  (a2,d1.w),d1
        move.b  (a1,d6.w),d5
        add.b   (a5,d5.w),d1
        move.b  d1,(a3)
        add.w   a4,d0
        addx.w  d3,d2
        add.w   a6,d4
        addx.w  d7,d6

        move.b  (a0,d2.w),d1
        move.b  (a2,d1.w),d1
        move.b  (a1,d6.w),d5
        add.b   (a5,d5.w),d1
        move.b  d1,2(a3)
        add.w   a4,d0
        addx.w  d3,d2
        add.w   a6,d4
        addx.w  d7,d6

        move.b  (a0,d2.w),d1
        move.b  (a2,d1.w),d1
        move.b  (a1,d6.w),d5
        add.b   (a5,d5.w),d1
        move.b  d1,4(a3)
        add.w   a4,d0
        addx.w  d3,d2
        add.w   a6,d4
        addx.w  d7,d6

        move.b  (a0,d2.w),d1
        move.b  (a2,d1.w),d1
        move.b  (a1,d6.w),d5
        add.b   (a5,d5.w),d1
        move.b  d1,6(a3)
        add.w   a4,d0
        addx.w  d3,d2
        add.w   a6,d4
        addx.w  d7,d6

        move.b  (a0,d2.w),d1
        move.b  (a2,d1.w),d1
        move.b  (a1,d6.w),d5
        add.b   (a5,d5.w),d1
        move.b  d1,8(a3)
        add.w   a4,d0
        addx.w  d3,d2
        add.w   a6,d4
        addx.w  d7,d6

        lea     10(a3),a3
        subq.w  #1,(a7)
        bpl.w   .mpll_lp

        addq.l  #2,a7                   ; drop loop_cnt
        movea.l (a7)+,a4                ; restore a4
        movea.l (a7)+,a2                ; chA
        move.w  d0,VCH_POS_FRAC(a2)
        move.w  d2,VCH_POS_INT(a2)
        movea.l (a7)+,a2                ; chB
        move.w  d4,VCH_POS_FRAC(a2)
        move.w  d6,VCH_POS_INT(a2)
        rts

; Shared volume-table row helper: a1=vch -> d7.w=vol_lvl (0..15), a2=VOL_TBL_BASE+(d7<<8). Clobbers d0.
get_vol_row:
        move.w  VCH_VOL(a1),d0
        lsr.w   #2,d0
        cmp.w   #15,d0
        ble.s   .gvr_ok
        moveq   #15,d0
.gvr_ok:
        move.w  d0,d7
        lsl.w   #8,d0
        lea     VOL_TBL_BASE,a2
        adda.w  d0,a2
        rts

; Check if vch (a1) is non-wrapping and < 32768 B for this DMA slot.
; Output: d2.l=pos_i (bits 16..31 == 0), d3.w=step_i, d6.l=end_pos;
;         Carry=1 (blo) iff safe (<32768 and <cur_len), else Carry=0 (bhs).
; Clobbers d2, d3, d6. Preserves a0-a5/d0/d1/d4/d5/d7.
chk_nonwrap:
        move.w  VCH_STEP_INT(a1),d3
        move.w  d3,d6
        addq.w  #1,d6
        mulu.w  dma_slot_samps(pc),d6
        moveq   #0,d2
        move.w  VCH_POS_INT(a1),d2
        add.l   d2,d6
        cmp.l   #32768,d6
        bhs.s   .cnw_no
        cmp.l   VCH_CUR_LEN(a1),d6
        rts
.cnw_no:
        andi    #$fe,ccr
        rts

; Check 4..448 B loop (or 4..128 B morphing) and build/reuse WAVE_CACHE slot.
; Input: a1=vch. Preserves a1/a3/a4. Returns d0=1, a0=cache, d5.w=L; or d0=0.
try_prep_wave:
        move.l  VCH_CUR_LEN(a1),d5
        cmp.l   #448,d5
        bhi.s   .tpw_no
        cmp.l   #4,d5
        blo.s   .tpw_no
        cmp.l   VCH_NEXT_LEN(a1),d5
        bne.s   .tpw_no
        movea.l VCH_CUR_PTR(a1),a0
        cmpa.l  VCH_NEXT_PTR(a1),a0
        beq.s   .tpw_ok
        cmp.w   #128,d5
        bhi.s   .tpw_no
        movea.l VCH_NEXT_PTR(a1),a0     ; morphing wavetable: latch NEXT_PTR
        move.l  a0,VCH_CUR_PTR(a1)
.tpw_ok:
        bsr.w   get_vol_row
        bsr.s   prep_wave_cache
        moveq   #1,d0
        rts
.tpw_no:
        moveq   #0,d0
        rts

; Build/reuse per-channel 512 B pre-scaled wavetable + 64 B wrapped tail
; Inputs: a0=src, a1=vch, a2=vol_tbl_row, d5.w=L (4..448 even), d7.w=vol_lvl (1..15)
; Output: a0=VCH_CACHE_BUF(a1). Preserves d0-d3/d5/a1-a4; clobbers d4/d6/a5.
prep_wave_cache:
        cmpa.l  VCH_CACHE_PTR(a1),a0
        bne.s   .pw_build
        cmp.w   VCH_CACHE_LEN(a1),d5
        bne.s   .pw_build
        cmp.w   VCH_CACHE_VOL(a1),d7
        bne.s   .pw_build
        movea.l VCH_CACHE_BUF(a1),a0
        rts
.pw_build:
        move.l  a0,VCH_CACHE_PTR(a1)
        move.w  d5,VCH_CACHE_LEN(a1)
        move.w  d7,VCH_CACHE_VOL(a1)
        movea.l VCH_CACHE_BUF(a1),a5
        moveq   #0,d4
        move.w  d5,d6
        lsr.w   #1,d6
        subq.w  #1,d6                   ; L/2 - 1 (all Amiga Paula sample lengths are even)
.pw_ps:
        move.b  (a0)+,d4
        move.b  (a2,d4.w),(a5)+
        move.b  (a0)+,d4
        move.b  (a2,d4.w),(a5)+
        dbra    d6,.pw_ps
        ; Append 64 wrapped tail bytes so 5-sample unrolled loop needs only 1 wrap check!
        movea.l VCH_CACHE_BUF(a1),a0
        cmp.w   #64,d5
        blo.s   .pw_tshort
        moveq   #15,d6                  ; 16 x 4 = 64 B fast copy
.pw_t4: move.l  (a0)+,(a5)+
        dbra    d6,.pw_t4
        movea.l VCH_CACHE_BUF(a1),a0
        rts
.pw_tshort:
        moveq   #0,d4
        moveq   #31,d6                  ; 32 x 2 = 64 B even-word tail copy (L is always even >= 4)
.pw_t2: move.w  (a0,d4.w),(a5)+
        addq.w  #2,d4
        cmp.w   d5,d4
        blo.s   .pw_t2n
        moveq   #0,d4
.pw_t2n:
        dbra    d6,.pw_t2
        rts

mix_ch_replace_250:
        tst.b   VCH_ACTIVE(a1)
        beq.w   .mcr_z
        move.w  VCH_VOL(a1),d0
        lsr.w   #2,d0                   ; 0..15
        beq.w   .mcr_z
        bsr.w   try_prep_wave
        tst.w   d0
        beq.s   .mcr_notw_ld
        move.w  VCH_POS_FRAC(a1),d0
        move.w  VCH_STEP_FRAC(a1),d1
        moveq   #0,d2
        move.w  VCH_POS_INT(a1),d2
        move.w  VCH_STEP_INT(a1),d3
        cmp.w   d5,d2
        blo.s   .mcr_w0
        moveq   #0,d2
.mcr_w0:
        move.w  dma_loop_cnt(pc),d7
.mcr_w:
        move.b  (a0,d2.w),(a3)
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),2(a3)
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),4(a3)
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),6(a3)
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),8(a3)
        add.w   d1,d0
        addx.w  d3,d2
        lea     10(a3),a3
.mcr_ww:
        cmp.w   d5,d2
        blo.s   .mcr_wn
        sub.w   d5,d2
        bra.s   .mcr_ww
.mcr_wn:
        dbra    d7,.mcr_w
        move.w  d0,VCH_POS_FRAC(a1)
        move.w  d2,VCH_POS_INT(a1)
        rts
.mcr_notw_ld:
        bsr.w   get_vol_row
        movea.l VCH_CUR_PTR(a1),a0
        move.w  VCH_POS_FRAC(a1),d0
        move.w  VCH_STEP_FRAC(a1),d1
        move.l  VCH_CUR_LEN(a1),d5
        moveq   #0,d4
        bsr.w   chk_nonwrap             ; sets d2.l=pos_i, d3.w=step_i
        bhs.s   .mcr_slow
        move.w  dma_slot_samps(pc),d7
        subq.w  #1,d7
.mcr_f:
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)
        addq.l  #2,a3
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.mcr_f
        move.w  d0,VCH_POS_FRAC(a1)
        move.w  d2,VCH_POS_INT(a1)
        rts

.mcr_z: move.w  dma_loop_cnt(pc),d7
.mcr_zl:
        clr.b   (a3)
        clr.b   2(a3)
        clr.b   4(a3)
        clr.b   6(a3)
        clr.b   8(a3)
        lea     10(a3),a3
        dbra    d7,.mcr_zl
        rts

.mcr_slow:
        move.w  dma_slot_samps(pc),d7
        subq.w  #1,d7
.mcr_s:
        cmp.l   d5,d2
        blo.s   .mcr_ok
        move.l  VCH_NEXT_LEN(a1),d6
        cmp.l   #2,d6
        ble.s   .mcr_stop
        sub.l   d5,d2
        movea.l VCH_NEXT_PTR(a1),a0
        move.l  a0,VCH_CUR_PTR(a1)
        move.l  d6,d5
        move.l  d6,VCH_CUR_LEN(a1)
        cmp.l   d5,d2
        blo.s   .mcr_ok
        moveq   #0,d2
.mcr_ok:
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),(a3)
        addq.l  #2,a3
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.mcr_s
        move.w  d0,VCH_POS_FRAC(a1)
        move.w  d2,VCH_POS_INT(a1)
        rts
.mcr_stop:
        clr.b   VCH_ACTIVE(a1)
.mcr_rem:
        clr.b   (a3)
        addq.l  #2,a3
        dbra    d7,.mcr_rem
        rts

mix_ch_add_250:
        tst.b   VCH_ACTIVE(a1)
        beq.w   .mca_ret
        bsr.w   get_vol_row
        tst.w   d7
        beq.w   .mca_ret
        movea.l VCH_CUR_PTR(a1),a0
        move.w  VCH_POS_FRAC(a1),d0
        move.w  VCH_STEP_FRAC(a1),d1
        moveq   #0,d2
        move.w  VCH_POS_INT(a1),d2
        move.w  VCH_STEP_INT(a1),d3
        move.l  VCH_CUR_LEN(a1),d5
        moveq   #0,d4
.mca_slow:
        move.w  dma_slot_samps(pc),d7
        subq.w  #1,d7
.mca_s:
        cmp.l   d5,d2
        blo.s   .mca_ok
        move.l  VCH_NEXT_LEN(a1),d6
        cmp.l   #2,d6
        ble.s   .mca_stop
        sub.l   d5,d2
        movea.l VCH_NEXT_PTR(a1),a0
        move.l  a0,VCH_CUR_PTR(a1)
        move.l  d6,d5
        move.l  d6,VCH_CUR_LEN(a1)
        cmp.l   d5,d2
        blo.s   .mca_ok
        moveq   #0,d2
.mca_ok:
        move.b  (a0,d2.w),d4
        move.b  (a2,d4.w),d6
        add.b   d6,(a3)
        addq.l  #2,a3
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.mca_s
        move.w  d0,VCH_POS_FRAC(a1)
        move.w  d2,VCH_POS_INT(a1)
.mca_ret:
        rts
.mca_stop:
        clr.b   VCH_ACTIVE(a1)
        rts

; ============================================================================
; Amiga 12-bit Copper Sky/Ocean Gradients & Title Copper Bars
; ============================================================================
; RLE 4px gameplay copper sky handler (non-HOG playfield -> 0 flicker, 9 splits W1 night!)
ste_tb_sky_grad:
        move.l  a0,-(a7)
        movea.l G_TB_COLPTR.w,a0
        move.w  (a0)+,$ffff8244.w
        move.b  (a0)+,$fffffa21.w       ; next interval latch (or 1 on last)
        tst.b   (a0)+                   ; last transition before ste_tb_bot?
        bne.s   .sg_last
        move.l  a0,G_TB_COLPTR.w
        movea.l (a7)+,a0
        move.b  #$fe,$fffffa0f.w
        rte
.sg_last:
        move.b  #$80,blt_mode           ; drop any solid-sky/cave HOG 2 lines before ste_tb_bot!
        move.l  #ste_tb_bot,$120.w      ; d_M already latched -> fires at HBL 237 exact!
        movea.l (a7)+,a0
        move.b  #$fe,$fffffa0f.w
        rte

; Title screen (TI01) Amiga horizontal copper bars (color index 0!)
ste_tb_title_top:
        move.l  a0,-(a7)
        move.l  a1,-(a7)
        clr.b   $fffffa1b.w
        move.w  STE_TITLE_TBL,$ffff8240.w
        move.l  #STE_TITLE_TBL+2,G_TB_COLPTR.w
        move.l  #ste_tb_title_bars,$120.w
        move.b  #TITLE_STEP,$fffffa21.w
        move.b  #8,$fffffa1b.w
        move.b  #TITLE_STEP,$fffffa21.w
        movea.l G_ST_DISP.w,a0
        movea.w $2e(a0),a0
        addq.l  #2,a0                   ; skip pal[0] ($400) so no red flash!
        lea     $ffff8242.w,a1
        move.w  (a0)+,(a1)+             ; pal[1]
        move.l  (a0)+,(a1)+             ; pal[2..3]
        move.l  (a0)+,(a1)+             ; pal[4..5]
        move.l  (a0)+,(a1)+             ; pal[6..7]
        move.l  (a0)+,(a1)+             ; pal[8..9]
        move.l  (a0)+,(a1)+             ; pal[10..11]
        move.l  (a0)+,(a1)+             ; pal[12..13]
        move.l  (a0)+,(a1)+             ; pal[14..15]
        movea.l (a7)+,a1
        movea.l (a7)+,a0
        move.b  #$fe,$fffffa0f.w
        rte

ste_tb_title_bars:
        move.l  a0,-(a7)
        movea.l G_TB_COLPTR.w,a0
        move.w  (a0)+,$ffff8240.w
        move.l  a0,G_TB_COLPTR.w
        cmpa.l  #STE_TITLE_TBL+TITLE_BANDS*2,a0
        beq.s   .tb_last
        movea.l (a7)+,a0
        move.b  #$fe,$fffffa0f.w
        rte
.tb_last:
        move.b  #1,$fffffa21.w          ; restore exact 1-line cadence before banner handoff
        move.l  #G_TB_ORIG_BOT,$120.w   ; hand off seamlessly to stock banner at HBL=238
        move.l  #$0000855a,$148.w
        movea.l (a7)+,a0
        move.b  #$fe,$fffffa0f.w
        rte

; Rebuild STE_TITLE_TBL only when $2cd6.w fade changes (preserves all regs for VBL!)
ste_maybe_build_title_tbl:
        move.l  d0,-(a7)
        move.w  $2cd6.w,d0
        cmp.w   prev_title_fade(pc),d0
        beq.w   .mbt_rts
        move.w  d0,prev_title_fade
        movem.l d1-d7/a0-a1,-(a7)
        move.l  cur_sky_ptr(pc),d1
        beq.s   .mbt_done
        movea.l d1,a0
        lea     STE_TITLE_TBL,a1
        bsr.s   get_fade16
        move.w  d0,d6
        move.w  #$0111,d4
        moveq   #TITLE_BANDS-1,d7
.mbt_lp:
        move.w  (a0),d0
        addq.l  #TITLE_STEP*2,a0
        bsr.s   am12_fade_swz
        move.w  d0,(a1)+
        dbra    d7,.mbt_lp
.mbt_done:
        movem.l (a7)+,d1-d7/a0-a1
.mbt_rts:
        move.l  (a7)+,d0
        rts

get_fade16:
        move.w  $2cd6.w,d0
        bpl.s   .gf_p
        moveq   #0,d0
.gf_p:  cmp.w   #256,d0
        ble.s   .gf_ok
        move.w  #256,d0
.gf_ok: lsr.w   #4,d0
        rts

; Scale Amiga 0x0RGB (d0.w) by brightness d6.w (0..16) and swizzle to STE 12-bit (d4.w=$0111)
am12_fade_swz:
        cmp.w   #16,d6
        beq.s   .af_swz
        tst.w   d6
        bne.s   .af_sc
        moveq   #0,d0
        rts
.af_sc: moveq   #0,d1
        moveq   #2,d2
.af_lp: move.w  d0,d5
        and.w   #$000f,d5
        mulu.w  d6,d5
        lsr.w   #4,d5
        ror.w   #4,d5
        lsr.w   #4,d1
        or.w    d5,d1
        lsr.w   #4,d0
        dbra    d2,.af_lp
        lsr.w   #4,d1
        move.w  d1,d0
.af_swz:
        move.w  d0,d5
        and.w   d4,d5
        eor.w   d5,d0
        lsr.w   #1,d0
        lsl.w   #3,d5
        or.w    d5,d0
        rts

; Rebuild STE_SKY_TBL (40 bands) from Amiga offs[4] sky + offs[5] sunset/dusk + fade (dirty-cached)
ste_build_sky_grad:
        movem.l d0-d7/a0-a2,-(a7)
        move.l  cur_sky_ptr(pc),d0
        beq.w   .bs_done
        movea.l d0,a0
        moveq   #0,d2
        move.w  cur_sky_len(pc),d1
        sub.w   #160,d1
        ble.s   .bs_y0_zero
        move.w  render_cam_y(pc),d2
        bpl.s   .bs_y0_p
        moveq   #0,d2
.bs_y0_p:
        lsr.w   #3,d2                   ; 8:1 vertical parallax (W1 igloo cam_y=572 -> y0=71, horizon@row 102!)
        cmp.w   d1,d2
        ble.s   .bs_y0_zero
        move.w  d1,d2
.bs_y0_zero:
        move.w  $216a.w,d0
        move.w  $2166.w,d3
        move.w  $2cd6.w,d4
        cmpa.l  prev_sky_ptr(pc),a0
        bne.s   .bs_rebuild
        cmp.w   prev_sky_y0(pc),d2
        bne.s   .bs_rebuild
        cmp.w   prev_sky_tod(pc),d0
        bne.s   .bs_rebuild
        cmp.w   prev_sky_dusk(pc),d3
        bne.s   .bs_rebuild
        cmp.w   prev_sky_fade(pc),d4
        beq.w   .bs_done
.bs_rebuild:
        move.l  a0,prev_sky_ptr
        move.w  d2,prev_sky_y0
        move.w  d0,prev_sky_tod
        move.w  d3,prev_sky_dusk
        move.w  d4,prev_sky_fade
        add.w   d2,d2
        adda.w  d2,a0
        ; Optional dusk/dawn blend against offs[5]
        moveq   #0,d3                   ; dusk blend 0..16 (0=day, 16=sunset/dusk)
        move.w  $216a.w,d0
        andi.w  #$1c,d0
        cmp.w   #$10,d0
        bne.s   .bs_not_night
        moveq   #3,d6                   ; night: dim sky to ~19% (deep midnight indigo) so stars pop!
        bra.s   .bs_chk_fade
.bs_not_night:
        moveq   #16,d6
        tst.w   d0
        beq.s   .bs_chk_fade
        move.w  $2166.w,d1              ; smooth Day -> Sunset -> Twilight -> Night ramp (0..64)
        lsr.w   #2,d1                   ; t = 0..16
        cmp.w   #16,d1
        ble.s   .bs_tok
        moveq   #16,d1
.bs_tok:
        cmp.w   #8,d1
        bgt.s   .bs_twilight
        move.w  d1,d3
        add.w   d3,d3                   ; d3 = 2*t (0..16: Day -> full Sunset), d6 = 16
        bra.s   .bs_chk_fade
.bs_twilight:
        moveq   #16,d3
        sub.w   d1,d3                   ; u = 16 - t (7..0)
        move.w  d3,d6
        mulu.w  #13,d6
        lsr.w   #3,d6
        addq.w  #3,d6                   ; d6 = 3 + ((u*13)>>3): 14 -> 3 (seamless join to Night!)
        add.w   d3,d3                   ; d3 = 2*u (14..0: cools Sunset toward indigo)
.bs_chk_fade:
        ; Combine with level fade $2cd6.w (0..256 -> 0..16)
        bsr.w   get_fade16
        mulu.w  d0,d6
        lsr.w   #4,d6                   ; final brightness 0..16

        movea.l cur_ocn_ptr(pc),a2
        cmpa.l  #0,a2
        bne.s   .bs_ocn_ok
        moveq   #0,d3
.bs_ocn_ok:
        lea     -SKY_BANDS*2(a7),a7     ; 80 B temp buffer for 40 swizzled band colors
        movea.l a7,a1
        move.w  #$0111,d4
        moveq   #SKY_BANDS-1,d7
.bs_lp:
        move.w  (a0),d0
        addq.l  #SKY_STEP*2,a0
        tst.w   d3
        beq.s   .bs_nobl
        ; Blend d0 (offs[4]) toward (a2) (offs[5]) by d3/16
        move.w  (a2),d1
        addq.l  #SKY_STEP*2,a2
        move.w  d3,d5                   ; save mix
        moveq   #16,d2
        sub.w   d5,d2                   ; inv = 16 - mix
        movem.w d3/d4/d7,-(a7)
        moveq   #0,d7
        moveq   #2,d4
.bl_nib:
        move.w  d0,d3
        and.w   #$000f,d3
        mulu.w  d2,d3
        move.w  d1,-(a7)
        and.w   #$000f,d1
        mulu.w  d5,d1
        add.w   d1,d3
        move.w  (a7)+,d1
        lsr.w   #4,d3
        ror.w   #4,d3
        lsr.w   #4,d7
        or.w    d3,d7
        lsr.w   #4,d0
        lsr.w   #4,d1
        dbra    d4,.bl_nib
        lsr.w   #4,d7
        move.w  d7,d0
        movem.w (a7)+,d3/d4/d7
.bs_nobl:
        bsr.w   am12_fade_swz
        move.w  d0,(a1)+
        dbra    d7,.bs_lp

        ; RLE-pack 40 band colors on caller stack -> inactive STE_SKY_TBL / STE_TITLE_TBL buffer
        movea.l a7,a0                   ; flat 32-bit addr of 40 temp words
        lea     STE_SKY_TBL,a1
        cmpa.l  sky_tbl_ptr(pc),a1
        bne.s   .rle_dst_ok
        lea     STE_SKY_TBL+160,a1      ; $0a2ca0 (STE_TITLE_TBL, unused during gameplay)
.rle_dst_ok:
        move.l  a1,-(a7)
        move.w  (a0)+,d0                ; band 0 color (prev_col)
        move.w  d0,(a1)+                ; +0.w: band0_color
        movea.l a1,a2                   ; +2.b: d_0 slot
        addq.l  #2,a1                   ; +4: first transition entry (col.w, next_latch.b, is_last.b)
        moveq   #0,d3                   ; prev_b = 0
        moveq   #0,d7                   ; M = 0 transitions emitted
        moveq   #1,d2                   ; b = 1..39
.rle_lp:
        move.w  (a0)+,d1
        cmp.w   d0,d1
        beq.s   .rle_nx
        move.w  d2,d4
        sub.w   d3,d4
        lsl.w   #2,d4                   ; 4 * (b - prev_b)
        move.b  d4,(a2)
        tst.w   d7
        beq.s   .rle_e0
        cmp.w   #1,d7
        beq.s   .rle_e1
        addq.l  #4,a2
        bra.s   .rle_ea
.rle_e0:
        addq.l  #1,a2                   ; +2 -> +3 (d_1 slot)
        bra.s   .rle_ea
.rle_e1:
        addq.l  #3,a2                   ; +3 -> +6 (entry[0].next_latch)
.rle_ea:
        move.w  d1,(a1)+
        clr.w   (a1)+
        move.w  d1,d0
        move.w  d2,d3
        addq.w  #1,d7
.rle_nx:
        addq.w  #1,d2
        cmp.w   #SKY_BANDS,d2
        blt.s   .rle_lp
        tst.w   d7
        bne.s   .rle_fin
        move.b  #156,(a2)+              ; solid sky fallback: 1 transition at b=39 (d_0=156, d_1=2)
        move.w  d0,(a1)+
        clr.w   (a1)+
        moveq   #39,d3
.rle_fin:
        move.w  #158,d4
        lsl.w   #2,d3
        sub.w   d3,d4                   ; d_M = 158 - 4*b_M (exact HBL 79 + 158 = 237!)
        move.b  d4,(a2)
        move.b  #1,-2(a1)               ; last entry next_latch = 1
        move.b  #1,-1(a1)               ; last entry is_last = 1
        move.l  (a7)+,sky_tbl_ptr
        lea     SKY_BANDS*2(a7),a7
.bs_done:
        movem.l (a7)+,d0-d7/a0-a2
        rts

; ============================================================================
; Constant pointer tables & cleared state variables
; ============================================================================
buf_bases:          dc.l    BUF0_BASE,BUF1_BASE
save_bases:         dc.l    SAVE0_BASE,SAVE1_BASE
dstack_bases:       dc.l    DSTACK0_BASE,DSTACK1_BASE

vars_start:
ste_loop_inited:    dc.w    0
draw_buf_idx:       dc.w    0
disp_buf_idx:       dc.w    0
buf_valid:          dc.w    0,0
buf_tx:             dc.w    0,0
buf_ty:             dc.w    0,0
buf_win_ty:         dc.w    0,0
dirty_cnt:          dc.w    0,0
save_ptr:           dc.l    0,0
buf_anim_gen:       dc.l    0,0
anim_gen:           dc.l    0
anim_list_gen:      dc.l    0
anim_list_cnt:      dc.w    0
next_logic_vbl:     dc.l    0
prev_cam_x:         dc.w    0
prev_cam_y:         dc.w    0
curr_cam_x:         dc.w    0
curr_cam_y:         dc.w    0
render_cam_x:       dc.w    0
render_cam_y:       dc.w    0
prev_ent_cnt:       dc.w    0
curr_ent_cnt:       dc.w    0
latch_fire:         dc.w    0
latch_up:           dc.w    0
latch_dx:           dc.w    0

draw_play_addr:     dc.l    0
disp_play_addr:     dc.l    0
draw_fine_x:        dc.b    0
disp_fine_x:        dc.b    0
draw_linewid:       dc.b    0
disp_linewid:       dc.b    0
top_play_lo:        dc.b    0
bot_ban_lo:         dc.b    0
top_play_hmd:       dc.w    0
bot_ban_hmd:        dc.w    0
top_wait_tgt:       dc.w    0
bot_wait_tgt:       dc.w    0

blt_mode:           dc.b    0
                    dc.b    0
orig_vbl_vec:       dc.l    0
orig_tb1_fn:        dc.l    0
tb_top_ran:         dc.w    0
orig_tb13_fn:       dc.l    0
orig_tb45_lines:    dc.w    0
orig_tb46_fn:       dc.l    0
orig_clip:          ds.w    9

spr_wx:             dc.w    0
spr_skew:           dc.w    0
spr_skew_ctrl:      dc.w    0
spr_xcount:         dc.w    0
spr_plane_step:     dc.w    0
spr_src_stride:     dc.w    0
spr_mask_stride:    dc.w    0
spr_src_yinc:       dc.w    0
spr_mask_yinc:      dc.w    0
spr_dst_yinc:       dc.w    0
spr_em1:            dc.w    0
spr_em3:            dc.w    0
spr_flash_mode:     dc.w    0
; --- Audio / Copper / Stars state ---
cur_world_id:       dc.w    0
wl_req_id:          dc.w    0
prev_title_fade:    dc.w    0
sky_tbl_ptr:        dc.l    0
prev_sky_ptr:       dc.l    0
prev_sky_y0:        dc.w    0
prev_sky_tod:       dc.w    0
prev_sky_dusk:      dc.w    0
prev_sky_fade:      dc.w    0
cur_fa_base:        dc.l    0
cur_samp_ptr:       dc.l    0
cur_song_ptr:       dc.l    0
cur_sky_ptr:        dc.l    0
cur_ocn_ptr:        dc.l    0
cur_sky_len:        dc.w    0
cur_ocn_len:        dc.w    0
cur_num_songs:      dc.w    0
cur_fa_flags:       dc.w    0
dma_wr_slot:        dc.w    0
dma_half_rate:      dc.w    0
dma_ring_bytes:     dc.w    0
dma_slot_bytes:     dc.w    0
dma_slot_samps:     dc.w    0
dma_loop_cnt:       dc.w    0
dummy_silence:      dc.w    0
audio_busy:         dc.b    0
                    dc.b    0
star_cnt0:          dc.w    0
star_cnt1:          dc.w    0
star_tbl_inited:    dc.w    0
vars_end:
