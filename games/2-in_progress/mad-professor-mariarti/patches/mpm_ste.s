; Mad Professor Mariarti — Atari STE Enhancement Payload (mpm_ste.s)
; Phase 1: Relocatable loader + RAM cache + title credit
; Phase 2: STE Blitter 32px masked sprite draw + enemy BG save/restore
; Phase 3: STE hardware horizontal scroll (dual-mirror 640x144) + Timer B HUD split
;
; Assembled with: vasmm68k_mot -Fbin -m68000 -o build/mpm_ste.bin patches/mpm_ste.s
; Appended directly after PROF0 text at offset `payload_off` (16-byte aligned).
; All internal references are PC-relative (zero extra relocs inside payload).

; ============================================================================
; Hardware Registers
; ============================================================================
BLT_SRC_XINC    equ $ff8a20
BLT_SRC_YINC    equ $ff8a22
BLT_SRC_ADDR    equ $ff8a24
BLT_ENDMASK1    equ $ff8a28
BLT_ENDMASK2    equ $ff8a2a
BLT_ENDMASK3    equ $ff8a2c
BLT_DST_XINC    equ $ff8a2e
BLT_DST_YINC    equ $ff8a30
BLT_DST_ADDR    equ $ff8a32
BLT_XCOUNT      equ $ff8a36
BLT_YCOUNT      equ $ff8a38
BLT_HOP         equ $ff8a3a
BLT_OP          equ $ff8a3b
BLT_CTRL        equ $ff8a3c
BLT_SKEW        equ $ff8a3d

VID_BASE_HI     equ $ff8201
VID_BASE_MID    equ $ff8203
VID_BASE_LO     equ $ff820d
VID_CNT_HI      equ $ff8205
VID_CNT_MID     equ $ff8207
VID_CNT_LO      equ $ff8209
VID_LINEWID     equ $ff820f
VID_HSCROLL     equ $ff8265
VID_PAL         equ $ff8240

SCROLL_BUF_SZ   equ 51040               ; 704x145 (352 B/row * 145 rows, incl. black line 144)
SCROLL_STRIDE   equ 352
SCROLL_COLS     equ 22
SCROLL_HALF_PX  equ 352
SCROLL_HALF_B   equ 176
HUD_SPLIT_LINE  equ 144                 ; exact black separator scanline
HUD_START_OFF   equ (145*160)           ; $5aa0: HUD pixels start at scanline 145
MAX_DIRTY       equ 64                  ; max sprites/coins/shots per buffer

; ============================================================================
; Entry Jump Table at payload offset +0 (matched by tools/build.py)
; ============================================================================
mpm_entry_table:
        bra.w   mpm_boot_init           ; +$00: startup hook (rel 0x0006)
        bra.w   mpm_load_file           ; +$04: file loader hook (rel 0x916c)
        bra.w   mpm_title_hook          ; +$08: title credit hook (rel 0x7788)
        bra.w   mpm_spr32_hook          ; +$0c: primary 32px sprite draw (rel 0x062c)
        bra.w   mpm_spr16_hook          ; +$10: secondary 16px sprite draw (rel 0x2ec2)
        bra.w   mpm_enemy_save_hook     ; +$14: enemy bg save / scroll prep (rel 0x1e2a)
        bra.w   mpm_enemy_rest_hook     ; +$18: enemy bg restore (rel 0x1e80)
        bra.w   mpm_cam_hook            ; +$1c: camera scroll/flip (rel 0x31e4)
        bra.w   mpm_room_draw_hook      ; +$20: full room draw (rel 0xb1d4)
        bra.w   mpm_anim_tiles_hook     ; +$24: animated tiles (rel 0xb2cc)
        bra.w   mpm_tb_hook             ; +$28: Timer B HUD split (rel 0x28e4)
        bra.w   mpm_vbl_hook            ; +$2c: VBL scroll regs & flip (rel 0x1f36)
        bra.w   mpm_player_save_hook    ; +$30: skip VBL front-buf player save in scroll (rel 0x2584)
        bra.w   mpm_audio_tick_hook     ; +$34: YM/DMA audio tick + F10 toggle (rel 0x6e58)
        bra.w   mpm_sfx_force_hook      ; +$38: SFX trigger (rel 0x6f9e, covers 0x6f92 too)
        bra.w   mpm_music_start_hook    ; +$3c: music start (rel 0x7440)
        bra.w   mpm_music_stop_hook     ; +$40: music stop (rel 0x74a8)
        bra.w   mpm_sfx_prio_hook       ; +$44: SFX priority gate (rel 0x6f92)
        bra.w   mpm_flip_wait_hook      ; +$48: locked 25 Hz flip pacing (rel 0xb180)
        bra.w   mpm_input_hook          ; +$4c: STE Joypad / JagPad input (rel 0x20d4)
        bra.w   mpm_pause_hook          ; +$50: Pause Lab Map overlay (rel 0x998a)
        bra.w   mpm_hiscore_hook        ; +$54: High-score save hook (rel 0x80f6)
        bra.w   mpm_pause_key_hook      ; +$58: F1 / JagPad Pause check (rel 0x97f4)

; Config filled by tools/build.py at payload +$5c..+$60:
cfg_prof0_base:     dc.l    0           ; +$5c: runtime PROF0 text[0]
cfg_payload_off:    dc.l    0           ; +$60: offset of mpm_entry_table from text[0]
cfg_orig_startup:   dc.l    $00009660   ; +$64: rel offset of PROF0 real entry
cfg_orig_titlecpy:  dc.l    $00007790   ; +$68: rel offset of title copy loop body

; Runtime capabilities & state (at payload +$54)
mpm_has_blt:        dc.w    0           ; +$54: 1 if Blitter present
mpm_has_hscroll:    dc.w    0           ; +$56: 1 if STE/MegaSTE Shifter hscroll
mpm_has_dma:        dc.w    0           ; +$58: 1 if STE DMA sound present
mpm_has_1mb:        dc.w    0           ; +$5a: 1 if >= 1 MB RAM
mpm_is_68030:       dc.w    0           ; +$5c: 1 if 68020+ (TT/Falcon)
mpm_cache_ready:    dc.w    0           ; +$5e: 1 if PROF2..PROF7 cached in RAM
mpm_mch_cookie:     dc.l    0           ; +$60: _MCH cookie value
mpm_snd_cookie:     dc.l    0           ; +$64: _SND cookie value

; Allocated pointers (256-byte aligned for scroll buffers)
mpm_scroll_buf0:    dc.l    0           ; +$68: 704x145 (51040 B)
mpm_scroll_buf1:    dc.l    0           ; +$6c: 704x145 (51040 B)
mpm_scroll_bg:      dc.l    0           ; +$70: 704x145 (51040 B)
mpm_mod_title:      dc.l    0           ; +$74: MPTITLE.MOD (119928 B)
mpm_mod_title_sz:   dc.l    0           ; +$78
mpm_mod_game:       dc.l    0           ; +$7c: PROFY.MOD (119046 B)
mpm_mod_game_sz:    dc.l    0           ; +$80
mpm_dma_ring:       dc.l    0           ; +$84: 2000 B (4 x 500 B stereo DMA ring)
mpm_vol_tbl:        dc.l    0           ; +$88: 4096 B (16 x 256 signed vol table)
mpm_audio_mode:     dc.w    2           ; +$8c: 0=DMA MOD+SFX, 1=YM+DMA SFX, 2=YM orig
mpm_dma_enabled:    dc.w    0           ; +$8e: 1 if STE DMA hardware initialized

; File cache table (7 entries: PROF1..PROF7, each ptr.l + size.l)
mpm_file_ptrs:
        ds.l    7*2                     ; +$90

; Active rendering geometry & scrolling state
mpm_line_stride:    dc.w    160         ; +$b8: 160 normal, 320 scroll
mpm_clip_w:         dc.w    320         ; +$ba: 320 normal, 640 scroll
mpm_scroll_active:  dc.w    0           ; +$bc: 1 while hardware scrolling active
mpm_blt_busy:       dc.w    0           ; +$be: guard flag
mpm_scroll_a6:      dc.l    0           ; saved game vars ptr a6
mpm_bg_col_left:    dc.w    0           ; leftmost column currently rendered in scroll_bg
mpm_bg_band_y:      dc.w    -1          ; cam_y of current band in scroll_bg
mpm_back_idx:        dc.w    0           ; 0 or 1 (matches $112(a6))
mpm_disp_idx:        dc.w    1           ; 0 or 1 (displayed scroll buffer index)
mpm_back_cam_x:      dc.w    0           ; cam_x used when drawing current back buffer
mpm_disp_cam_x:      dc.w    0           ; cam_x latched for display in VBL
mpm_disp_hud_ptr:    dc.l    0           ; $1b2 + HUD_START_OFF latched for display
mpm_hud_hi:          dc.b    0           ; pre-split HUD pointer bytes (must immediately follow mpm_disp_hud_ptr!)
mpm_hud_mid:         dc.b    0
mpm_hud_lo:          dc.b    0
        even
mpm_line144_addr:    dc.l    0           ; exact Shifter addr 16 B into black line 144
mpm_scroll_need_fill: dc.w   0           ; 1 when vertical band/room changed
mpm_scroll_suppress_vbl_pl: dc.w 0      ; unused legacy guard
mpm_in_vbl_player:  dc.w    0           ; 1 while executing 50 Hz VBL player draw
mpm_cam_freeze:     dc.w    0           ; 1 while main loop renders a scroll frame
mpm_snap_pl_x:      dc.w    0           ; flip-VBL phase-locked $19c(a6)
mpm_snap_pl_y:      dc.w    0           ; flip-VBL phase-locked $19e(a6)
mpm_snap_pl_frame:  dc.w    0           ; flip-VBL phase-locked $1aa(a6)
mpm_has_joypad:     dc.w    0           ; 1 if STE $ff9200/$ff9202 joypad regs present
mpm_hud_toast_cnt:  dc.w    0           ; 50 Hz countdown to restore room name after toast
mpm_map_stride:     dc.w    160         ; byte stride for sc_glyph (160 normal, 352 Lab Map)
mpm_jp_pause_prev:  dc.b    0           ; JagPad Pause edge-detect latch
mpm_jp_pause_trig:  dc.b    0           ; JagPad Pause pending trigger
mpm_his_crc:        dc.l    0           ; checksum of last loaded/saved high-score table
mpm_prev_dirty_cnt: dc.w    0,0         ; dirty rect counts for buf0, buf1
; Dirty rect entries: x.w (word-aligned offset in px), y.w, w_words.w, h.w (8 B each)
mpm_dirty_buf0:     ds.b    MAX_DIRTY*8
mpm_dirty_buf1:     ds.b    MAX_DIRTY*8
; Pending tile-sync bitmasks (22 cols * 9 rows = 198 bits <= 26 bytes per buffer)
mpm_anim_pend0:     ds.b    26
mpm_anim_pend1:     ds.b    26
        even

mpm_dummy_rts:
        rts

; ============================================================================
; Boot Init — runs before PROF0 steals vectors/interrupts
; ============================================================================
mpm_boot_init:
        movem.l d0-d7/a0-a6,-(a7)

        ; Capture basepage pointer (4(a7) at entry + 60 B pushed regs = 64(a7))
        movea.l 64(a7),a4

        lea     mpm_entry_table(pc),a0
        move.l  a0,d0
        sub.l   cfg_payload_off(pc),d0
        lea     cfg_prof0_base(pc),a1
        move.l  d0,(a1)

        ; Mshrink our TPA to exact PRG size ($100 + text + data + bss + $1000 stack)
        ; so GEMDOS Malloc() succeeds for scroll buffers, RAM cache, and MODs!
        move.l  #$100,d3
        add.l   $0c(a4),d3              ; p_tlen
        add.l   $14(a4),d3              ; p_dlen
        add.l   $1c(a4),d3              ; p_blen
        addi.l  #$1000,d3               ; safety stack margin
        ; Switch temporarily to a safe stack inside our shrunk TPA if current SP is above it
        ; (skip Mshrink on tight 512 KB ST where d4 >= p_hitpa)
        move.l  a4,d4
        add.l   d3,d4
        and.l   #$fffffffe,d4
        cmp.l   4(a4),d4
        bhs.s   .skip_mshrink
        cmpa.l  d4,a7
        bls.s   .sp_ok
        move.l  a7,d5                   ; remember old SP (we'll never return above Mshrink anyway)
        movea.l d4,a7
        subq.l  #8,a7
.sp_ok:
        move.l  d3,-(a7)
        pea     (a4)
        clr.w   -(a7)
        move.w  #$4a,-(a7)              ; Mshrink(0, bp, size)
        trap    #1
        lea     12(a7),a7
.skip_mshrink:

        clr.l   -(a7)
        move.w  #$20,-(a7)              ; Super(0)
        trap    #1
        addq.l  #6,a7
        move.l  d0,d7

        move.l  $42e.w,d0               ; phystop
        cmp.l   #$0e0000,d0
        blo.s   .not_1mb
        lea     mpm_has_1mb(pc),a0
        move.w  #1,(a0)
.not_1mb:

        move.l  $5a0.w,d0               ; _p_cookies
        beq.s   .no_cookies
        movea.l d0,a0
.ck_loop:
        move.l  (a0)+,d1
        beq.s   .no_cookies
        move.l  (a0)+,d2
        cmp.l   #'_MCH',d1
        bne.s   .ck_snd
        lea     mpm_mch_cookie(pc),a1
        move.l  d2,(a1)
        bra.s   .ck_loop
.ck_snd:
        cmp.l   #'_SND',d1
        bne.s   .ck_cpu
        lea     mpm_snd_cookie(pc),a1
        move.l  d2,(a1)
        bra.s   .ck_loop
.ck_cpu:
        cmp.l   #'_CPU',d1
        bne.s   .ck_loop
        cmp.l   #20,d2
        blo.s   .ck_loop
        lea     mpm_is_68030(pc),a1
        move.w  #1,(a1)
        bra.s   .ck_loop
.no_cookies:

        move.l  mpm_mch_cookie(pc),d0
        swap    d0
        cmp.w   #1,d0                   ; STE / Mega STE
        beq.s   .yes_hscroll
        cmp.w   #3,d0                   ; Falcon 030
        bne.s   .chk_dma
.yes_hscroll:
        lea     mpm_has_hscroll(pc),a0
        move.w  #1,(a0)
.chk_dma:
        move.l  mpm_snd_cookie(pc),d0
        btst    #1,d0                   ; STE DMA sound
        beq.s   .chk_blt
        lea     mpm_has_dma(pc),a0
        move.w  #1,(a0)
.chk_blt:
        move.l  $8.w,-(a7)
        move.l  a7,d6
        lea     .no_blt(pc),a0
        move.l  a0,$8.w
        tst.b   BLT_CTRL.l
        lea     mpm_has_blt(pc),a0
        move.w  #1,(a0)
.no_blt:
        movea.l d6,a7
        move.l  (a7)+,$8.w

        ; Bus-error-safe probe of STE Enhanced Joypad / JagPad regs ($ff9200/$ff9202 WORD only!)
        move.w  mpm_has_hscroll(pc),d0
        beq.s   .no_jpad
        move.l  $8.w,-(a7)
        move.l  a7,d6
        lea     .jp_berr(pc),a0
        move.l  a0,$8.w
        tst.w   $ff9200.l
        move.w  #$ffff,$ff9202.l
        lea     mpm_has_joypad(pc),a0
        move.w  #1,(a0)
.jp_berr:
        movea.l d6,a7
        move.l  (a7)+,$8.w
.no_jpad:

        move.l  d7,-(a7)
        move.w  #$20,-(a7)
        trap    #1
        addq.l  #6,a7

        ; Falcon 030: ensure VIDEL ST-Low compatibility mode before game takes video
        move.w  mpm_mch_cookie(pc),d0   ; high word of _MCH
        cmp.w   #3,d0
        bne.s   .not_falcon_vid
        move.w  #-1,-(a7)
        move.w  #88,-(a7)               ; VsetMode(-1)
        trap    #14
        addq.l  #4,a7
        move.w  d0,d1
        andi.w  #$0030,d1               ; preserve PAL/VGA bits
        ori.w   #$0082,d1               ; ST-Low compat (320x200x4bpp)
        btst    #4,d0                   ; VGA?
        beq.s   .fv_rgb
        ori.w   #$0100,d1               ; VGA vertical doubling
.fv_rgb:
        move.w  d1,-(a7)
        move.w  #3,-(a7)
        move.l  #-1,-(a7)
        move.l  #-1,-(a7)
        move.w  #5,-(a7)                ; VsetScreen(-1, -1, 3, mode)
        trap    #14
        lea     14(a7),a7
.not_falcon_vid:

        ; If launched from AUTO\ (e.g. 720 KB floppy), step up to root dir for assets & .HIS
        clr.w   -(a7)
        pea     fn_prof2_probe(pc)
        move.w  #$3d,-(a7)              ; Fopen("PROF2", 0)
        trap    #1
        addq.l  #8,a7
        tst.l   d0
        bpl.s   .cwd_ok
        pea     fn_dotdot(pc)
        move.w  #$3b,-(a7)              ; Dsetpath("..")
        trap    #1
        addq.l  #6,a7
        bra.s   .cwd_done
.cwd_ok:
        move.w  d0,-(a7)
        move.w  #$3e,-(a7)              ; Fclose
        trap    #1
        addq.l  #4,a7
.cwd_done:
        ; Load persistent high scores on all machines (incl. 512 KB ST floppy)
        bsr.w   mpm_load_hiscores

        move.w  mpm_has_1mb(pc),d0
        beq.s   .done_init
        bsr.w   mpm_preload_all
        bsr.w   mpm_dma_init

.done_init:
        movea.l cfg_prof0_base(pc),a0
        adda.l  cfg_orig_startup(pc),a0
        jmp     (a0)

; ============================================================================
; Preload PROF1..PROF7, MODs, and scroll buffers on >= 1 MB RAM
; ============================================================================
mpm_preload_all:
        move.w  mpm_has_hscroll(pc),d0
        beq.s   .skip_scroll_alloc
        move.l  #3*SCROLL_BUF_SZ+256,-(a7)
        move.w  #$48,-(a7)
        trap    #1
        addq.l  #6,a7
        tst.l   d0
        beq.s   .skip_scroll_alloc
        add.l   #255,d0
        and.l   #$ffffff00,d0
        lea     mpm_scroll_buf0(pc),a0
        move.l  d0,(a0)+
        add.l   #SCROLL_BUF_SZ,d0
        move.l  d0,(a0)+
        add.l   #SCROLL_BUF_SZ,d0
        move.l  d0,(a0)+
        ; Zero black separator row 144 in all 3 scroll buffers
        bsr.w   mpm_clear_row144
.skip_scroll_alloc:

        ; Allocate DMA ring (2000 B) + 16x256 signed vol table (4096 B) on STE
        move.w  mpm_has_dma(pc),d0
        beq.s   .skip_dma_alloc
        move.l  #2000+4096+256,-(a7)
        move.w  #$48,-(a7)
        trap    #1
        addq.l  #6,a7
        tst.l   d0
        beq.s   .skip_dma_alloc
        add.l   #15,d0
        and.l   #$fffffff0,d0
        lea     mpm_dma_ring(pc),a0
        move.l  d0,(a0)+
        add.l   #2000,d0
        move.l  d0,(a0)+
.skip_dma_alloc:

        ; Preload all 3 MODs first so F9 soundtrack toggle works even on 1 MB STE:
        ; PROFY.MOD (119 KB), ARCPROF.MOD (84 KB music-only), MPTITLE.MOD (120 KB)
        move.w  mpm_has_dma(pc),d0
        beq.s   .no_mods
        lea     fn_profy(pc),a0
        bsr.w   mpm_malloc_load
        lea     mpm_mod_game(pc),a1
        move.l  a0,(a1)+
        move.l  d0,(a1)+
        ; Load ARCPROF.MOD if >= 100 KB free (shares S13..S27 SFX from PROFY.MOD)
        move.l  #-1,-(a7)
        move.w  #$48,-(a7)
        trap    #1
        addq.l  #6,a7
        cmp.l   #100*1024,d0
        blo.s   .skip_arc_mod
        lea     fn_arcprof(pc),a0
        bsr.w   mpm_malloc_load
        lea     mpm_mod_arc(pc),a1
        move.l  a0,(a1)+
        move.l  d0,(a1)+
.skip_arc_mod:
        lea     fn_mptitle(pc),a0
        bsr.w   mpm_malloc_load
        lea     mpm_mod_title(pc),a1
        move.l  a0,(a1)+
        move.l  d0,(a1)+
.no_mods:
        ; Preload PROF files in priority order: PROF7 (Door Hub), PROF2..6, PROF1.
        ; Require >= 36 KB free before each file (uncached levels fall back to GEMDOS).
        lea     preload_order_tbl(pc),a3
.pl_loop:
        moveq   #0,d3
        move.b  (a3)+,d3
        bmi.s   .pl_done
        move.l  #-1,-(a7)
        move.w  #$48,-(a7)
        trap    #1
        addq.l  #6,a7
        cmp.l   #36*1024,d0
        blo.s   .pl_loop
        lea     prof_names_tbl(pc),a4
        move.w  d3,d1
        mulu.w  #12,d1
        lea     0(a4,d1.w),a0
        bsr.w   mpm_malloc_load
        lea     mpm_file_ptrs(pc),a5
        move.w  d3,d1
        lsl.w   #3,d1
        move.l  a0,0(a5,d1.w)
        move.l  d0,4(a5,d1.w)
        bra.s   .pl_loop
.pl_done:
        lea     mpm_file_ptrs+8(pc),a5
        moveq   #5,d6
        moveq   #1,d5
.chk_loop:
        tst.l   (a5)
        bne.s   .ok_one
        moveq   #0,d5
.ok_one:
        addq.l  #8,a5
        dbra    d6,.chk_loop
        lea     mpm_cache_ready(pc),a0
        move.w  d5,(a0)
        rts

preload_order_tbl:
        dc.b    6,1,2,3,4,5,0,-1
        even

mpm_malloc_load:
        movem.l d1-d7/a1-a6,-(a7)
        move.l  a0,a4
        clr.w   -(a7)
        pea     (a4)
        move.w  #$3d,-(a7)
        trap    #1
        addq.l  #8,a7
        tst.l   d0
        bmi.s   .ml_fail
        move.w  d0,d6
        move.w  #2,-(a7)
        move.w  d6,-(a7)
        clr.l   -(a7)
        move.w  #$42,-(a7)
        trap    #1
        lea     10(a7),a7
        move.l  d0,d5
        ble.s   .ml_close_fail
        clr.w   -(a7)
        move.w  d6,-(a7)
        clr.l   -(a7)
        move.w  #$42,-(a7)
        trap    #1
        lea     10(a7),a7
        move.l  d5,-(a7)
        move.w  #$48,-(a7)
        trap    #1
        addq.l  #6,a7
        tst.l   d0
        beq.s   .ml_close_fail
        movea.l d0,a5
        pea     (a5)
        move.l  d5,-(a7)
        move.w  d6,-(a7)
        move.w  #$3f,-(a7)
        trap    #1
        lea     12(a7),a7
        move.l  d0,d4
        move.w  d6,-(a7)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
        movea.l a5,a0
        move.l  d4,d0
        movem.l (a7)+,d1-d7/a1-a6
        rts
.ml_close_fail:
        move.w  d6,-(a7)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
.ml_fail:
        suba.l  a0,a0
        moveq   #0,d0
        movem.l (a7)+,d1-d7/a1-a6
        rts

; ============================================================================
; File Loader Hook (replaces PROF0 rel 0x916c)
; ============================================================================
mpm_load_file:
        movem.l d0-d7/a0-a6,-(a7)
        movea.l a0,a6
        lea     prof_id_tbl(pc),a1
        moveq   #6,d2
        moveq   #0,d3
.find_id:
        cmp.w   (a1)+,d0
        beq.s   .found
        addq.w  #1,d3
        dbra    d2,.find_id
        bra.s   .lf_done
.found:
        ; Per-file cache lookup (lets PROF1 fall back to GEMDOS on 1 MB STE while PROF2..7 stay cached!)
        lea     mpm_file_ptrs(pc),a2
        move.w  d3,d1
        lsl.w   #3,d1
        movea.l 0(a2,d1.w),a3
        move.l  a3,d0
        beq.s   .gemdos_fb
        move.l  4(a2,d1.w),d4
        tst.l   d4
        beq.s   .gemdos_fb
        move.l  d4,d5
        lsr.l   #2,d5
        beq.s   .cp_tail
        subq.l  #1,d5
.cp_l:
        move.l  (a3)+,(a6)+
        dbra    d5,.cp_l
.cp_tail:
        and.w   #3,d4
        beq.s   .lf_done
        subq.w  #1,d4
.cp_b:
        move.b  (a3)+,(a6)+
        dbra    d4,.cp_b
        bra.s   .lf_done

.gemdos_fb:
        move.w  sr,-(a7)
        lea     prof_names_tbl(pc),a4
        mulu.w  #12,d3
        adda.w  d3,a4
        clr.w   -(a7)
        pea     (a4)
        move.w  #$3d,-(a7)
        trap    #1
        addq.l  #8,a7
        tst.l   d0
        bmi.s   .fb_sr
        move.w  d0,d6
        pea     (a6)
        move.l  #$00020000,-(a7)
        move.w  d6,-(a7)
        move.w  #$3f,-(a7)
        trap    #1
        lea     12(a7),a7
        move.w  d6,-(a7)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
.fb_sr:
        move.w  (a7)+,sr
.lf_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

prof_id_tbl:
        dc.w    $02d6,$0276,$0246,$0216,$01e6,$01b6,$02a6

prof_names_tbl:
        dc.b    'PROF1',0,0,0,0,0,0,0
        dc.b    'PROF2',0,0,0,0,0,0,0
        dc.b    'PROF3',0,0,0,0,0,0,0
        dc.b    'PROF4',0,0,0,0,0,0,0
        dc.b    'PROF5',0,0,0,0,0,0,0
        dc.b    'PROF6',0,0,0,0,0,0,0
        dc.b    'PROF7',0,0,0,0,0,0,0
fn_mptitle:
        dc.b    'MPTITLE.MOD',0
fn_profy:
        dc.b    'PROFY.MOD',0
fn_arcprof:
        dc.b    'ARCPROF.MOD',0
fn_prof2_probe:
        dc.b    'PROF2',0
fn_dotdot:
        dc.b    '..',0
fn_hiscore:
        dc.b    'MARIARTI.HIS',0
        even

; ============================================================================
; Scroll Helpers (22-column dual-mirror = 44 tiles = 704 px, stride 352 B)
; ============================================================================
; Compute d0 = vx = cam_x % 352 (0..351) from d0.w
mpm_mod352:
        tst.w   d0
        bpl.s   .m_lp
        moveq   #0,d0
        rts
.m_lp:
        cmp.w   #SCROLL_HALF_PX,d0
        blt.s   .m_ok
        subi.w  #SCROLL_HALF_PX,d0
        bra.s   .m_lp
.m_ok:
        rts

; Get active back scroll buffer in a0 (matching mpm_back_idx)
mpm_get_back_sbuf:
        move.w  mpm_back_idx(pc),d4
        bne.s   .gb1
        movea.l mpm_scroll_buf0(pc),a0
        rts
.gb1:
        movea.l mpm_scroll_buf1(pc),a0
        rts

; Get displayed scroll buffer in a0 (matching mpm_disp_idx)
mpm_get_disp_sbuf:
        move.w  mpm_disp_idx(pc),d4
        bne.s   .gd1
        movea.l mpm_scroll_buf0(pc),a0
        rts
.gd1:
        movea.l mpm_scroll_buf1(pc),a0
        rts

; Clean version of mpm_add_dirty(d0=x, d1=y, d2=w_words, d3=h)
mpm_record_dirty:
        movem.l d4-d5/a0-a1,-(a7)
        move.w  mpm_back_idx(pc),d4
        add.w   d4,d4
        lea     mpm_prev_dirty_cnt(pc),a0
        move.w  0(a0,d4.w),d5
        cmp.w   #MAX_DIRTY,d5
        bge.s   .rd_done
        addq.w  #1,0(a0,d4.w)
        lea     mpm_dirty_buf0(pc),a1
        tst.w   d4
        beq.s   .rd_ok
        lea     mpm_dirty_buf1(pc),a1
.rd_ok:
        lsl.w   #3,d5
        adda.w  d5,a1
        move.w  d0,d5
        andi.w  #$fff0,d5
        move.w  d5,(a1)+
        move.w  d1,(a1)+
        move.w  d2,(a1)+
        move.w  d3,(a1)+
.rd_done:
        movem.l (a7)+,d4-d5/a0-a1
        rts

; Erase all recorded dirty rects on back scroll buffer from mpm_scroll_bg via Blitter
mpm_clear_back_dirty:
        movem.l d0-d7/a0-a3,-(a7)
        move.w  mpm_back_idx(pc),d4
        add.w   d4,d4
        lea     mpm_prev_dirty_cnt(pc),a0
        move.w  0(a0,d4.w),d6
        beq.w   .cb_done
        clr.w   0(a0,d4.w)
        subq.w  #1,d6
        lea     mpm_dirty_buf0(pc),a1
        tst.w   d4
        beq.s   .cb_b0
        lea     mpm_dirty_buf1(pc),a1
.cb_b0:
        movea.l mpm_scroll_bg(pc),a2
        bsr.w   mpm_get_back_sbuf
        movea.l a0,a3                   ; dst = back scroll buffer

        move.w  #2,BLT_SRC_XINC.l
        move.w  #2,BLT_DST_XINC.l
        move.w  #$ffff,BLT_ENDMASK1.l
        move.w  #$ffff,BLT_ENDMASK2.l
        move.w  #$ffff,BLT_ENDMASK3.l
        move.b  #2,BLT_HOP.l
        move.b  #3,BLT_OP.l
        move.b  #0,BLT_SKEW.l
.cb_lp:
        moveq   #0,d0
        move.w  (a1)+,d0                ; x (multiple of 16)
        move.w  (a1)+,d1                ; y
        move.w  (a1)+,d2                ; width in words
        move.w  (a1)+,d3                ; height in rows
        tst.w   d3
        ble.s   .cb_nxt
        tst.w   d0
        bmi.s   .cb_nxt
        cmp.w   #704,d0
        bge.s   .cb_nxt
        ; offset = y*352 + x/2
        mulu.w  #SCROLL_STRIDE,d1
        lsr.w   #1,d0
        add.l   d0,d1
        ; yinc = 320 - (w_words - 1)*2
        move.w  d2,d4
        subq.w  #1,d4
        add.w   d4,d4
        move.w  #SCROLL_STRIDE,d5
        sub.w   d4,d5
        move.w  d5,BLT_SRC_YINC.l
        move.w  d5,BLT_DST_YINC.l
        lea     0(a2,d1.l),a0
        move.l  a0,BLT_SRC_ADDR.l
        lea     0(a3,d1.l),a0
        move.l  a0,BLT_DST_ADDR.l
        move.w  d2,BLT_XCOUNT.l
        move.w  d3,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_cb: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_cb
.cb_nxt:
        dbra    d6,.cb_lp
.cb_done:
        movem.l (a7)+,d0-d7/a0-a3
        rts

; Table of byte offsets for screen rows 0..8 (row * 16 * 352 = row * 5632)
row_off_tbl:
        dc.l    0, 5632, 11264, 16896, 22528, 28160, 33792, 39424, 45056

; Configure Blitter once for linear 16x16 tile (128 B) -> 352-stride scroll buffer
mpm_blt_tile_cfg:
        move.w  #2,BLT_SRC_XINC.l
        move.w  #2,BLT_SRC_YINC.l
        move.w  #$ffff,BLT_ENDMASK1.l
        move.w  #$ffff,BLT_ENDMASK2.l
        move.w  #$ffff,BLT_ENDMASK3.l
        move.w  #2,BLT_DST_XINC.l
        move.w  #SCROLL_STRIDE-6,BLT_DST_YINC.l
        move.b  #2,BLT_HOP.l
        move.b  #3,BLT_OP.l
        move.b  #0,BLT_SKEW.l
        rts

; Blit 16x16 tile (a3 = 128 B interleaved tile) to BOTH mirror halves of
; scroll_bg, scroll_buf0, scroll_buf1 at world column d0, row d1 (0..8).
mpm_draw_tile_mirror:
        movem.l d0-d5/a0-a4,-(a7)
        ; col_mod = d0 % 22
.tm_mod:
        cmp.w   #SCROLL_COLS,d0
        blt.s   .tm_ok
        subi.w  #SCROLL_COLS,d0
        bra.s   .tm_mod
.tm_ok:
        tst.w   d0
        bpl.s   .tm_pos
        addi.w  #SCROLL_COLS,d0
        bra.s   .tm_ok
.tm_pos:
        ; dst_off = row_off_tbl[row] + col_mod*8
        add.w   d1,d1
        add.w   d1,d1
        lea     row_off_tbl(pc),a0
        move.l  0(a0,d1.w),d1
        andi.l  #$ffff,d0
        lsl.w   #3,d0
        add.l   d0,d1

        bsr.w   mpm_blt_tile_cfg
        movea.l mpm_scroll_bg(pc),a0
        adda.l  d1,a0
        movea.l mpm_scroll_buf0(pc),a1
        adda.l  d1,a1
        movea.l mpm_scroll_buf1(pc),a2
        adda.l  d1,a2

        move.l  a3,BLT_SRC_ADDR.l
        move.l  a0,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_m0: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_m0

        lea     SCROLL_HALF_B(a0),a4
        move.l  a3,BLT_SRC_ADDR.l
        move.l  a4,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_m1: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_m1

        move.l  a3,BLT_SRC_ADDR.l
        move.l  a1,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_m2: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_m2

        lea     SCROLL_HALF_B(a1),a4
        move.l  a3,BLT_SRC_ADDR.l
        move.l  a4,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_m3: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_m3

        move.l  a3,BLT_SRC_ADDR.l
        move.l  a2,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_m4: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_m4

        lea     SCROLL_HALF_B(a2),a4
        move.l  a3,BLT_SRC_ADDR.l
        move.l  a4,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_m5: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_m5

        movem.l (a7)+,d0-d5/a0-a4
        rts

; Blit 16x16 tile (a3 = 128 B interleaved tile) to BOTH mirror halves of
; scroll_bg and BACK scroll buffer ONLY (never touches displayed front buffer!).
; Marks tile bit (row*22 + col_mod) pending for the opposite buffer.
mpm_draw_tile_back:
        movem.l d0-d6/a0-a4,-(a7)
        ; col_mod = d0 % 22
.tb_mod:
        cmp.w   #SCROLL_COLS,d0
        blt.s   .tb_ok
        subi.w  #SCROLL_COLS,d0
        bra.s   .tb_mod
.tb_ok:
        tst.w   d0
        bpl.s   .tb_pos
        addi.w  #SCROLL_COLS,d0
        bra.s   .tb_ok
.tb_pos:
        ; Save bit index = row*22 + col_mod in d6
        move.w  d1,d6
        mulu.w  #SCROLL_COLS,d6
        add.w   d0,d6

        ; dst_off = row_off_tbl[row] + col_mod*8
        add.w   d1,d1
        add.w   d1,d1
        lea     row_off_tbl(pc),a0
        move.l  0(a0,d1.w),d1
        andi.l  #$ffff,d0
        lsl.w   #3,d0
        add.l   d0,d1

        bsr.w   mpm_blt_tile_cfg
        movea.l mpm_scroll_bg(pc),a2
        adda.l  d1,a2
        bsr.w   mpm_get_back_sbuf
        movea.l a0,a1
        adda.l  d1,a1

        move.l  a3,BLT_SRC_ADDR.l
        move.l  a2,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_t0: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_t0

        lea     SCROLL_HALF_B(a2),a4
        move.l  a3,BLT_SRC_ADDR.l
        move.l  a4,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_t1: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_t1

        move.l  a3,BLT_SRC_ADDR.l
        move.l  a1,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_t2: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_t2

        lea     SCROLL_HALF_B(a1),a4
        move.l  a3,BLT_SRC_ADDR.l
        move.l  a4,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_t3: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_t3

        ; Mark bit pending for other buffer, clear for current back buffer
        move.w  d6,d2
        lsr.w   #3,d2                   ; byte_off (0..25)
        andi.w  #7,d6                   ; bit_num (0..7)
        lea     mpm_anim_pend0(pc),a0
        lea     mpm_anim_pend1(pc),a1
        move.w  mpm_back_idx(pc),d0
        beq.s   .tb_pend_ok
        exg     a0,a1                   ; a0 = cur back, a1 = other
.tb_pend_ok:
        bclr.b  d6,0(a0,d2.w)
        bset.b  d6,0(a1,d2.w)
        movem.l (a7)+,d0-d6/a0-a4
        rts

; Copy any tiles marked pending for the current back buffer from scroll_bg -> back_sbuf
mpm_sync_anim_pend:
        movem.l d0-d7/a0-a5,-(a7)
        lea     mpm_anim_pend0(pc),a4
        move.w  mpm_back_idx(pc),d0
        beq.s   .sap_b0
        lea     mpm_anim_pend1(pc),a4
.sap_b0:
        ; Fast check: bail immediately if all 26 pending bytes are 0
        movea.l a4,a0
        move.l  (a0)+,d0
        or.l    (a0)+,d0
        or.l    (a0)+,d0
        or.l    (a0)+,d0
        or.l    (a0)+,d0
        or.l    (a0)+,d0
        or.w    (a0)+,d0
        beq.w   .sap_done

        ; Configure Blitter ONCE for scroll_bg (352 stride) -> back_sbuf (352 stride)
        move.w  #2,BLT_SRC_XINC.l
        move.w  #SCROLL_STRIDE-6,BLT_SRC_YINC.l
        move.w  #$ffff,BLT_ENDMASK1.l
        move.w  #$ffff,BLT_ENDMASK2.l
        move.w  #$ffff,BLT_ENDMASK3.l
        move.w  #2,BLT_DST_XINC.l
        move.w  #SCROLL_STRIDE-6,BLT_DST_YINC.l
        move.b  #2,BLT_HOP.l
        move.b  #3,BLT_OP.l
        move.b  #0,BLT_SKEW.l

        movea.l mpm_scroll_bg(pc),a2
        bsr.w   mpm_get_back_sbuf
        movea.l a0,a3                   ; a3 = back scroll buffer
        lea     row_off_tbl(pc),a5
        moveq   #0,d7                   ; byte_off 0..25
.sap_byte:
        move.b  0(a4,d7.w),d6
        beq.w   .sap_next_byte
        clr.b   0(a4,d7.w)
        moveq   #0,d5                   ; bit 0..7
.sap_bit:
        btst    d5,d6
        beq.w   .sap_next_bit
        moveq   #0,d2
        move.w  d7,d2
        lsl.w   #3,d2
        add.w   d5,d2                   ; bit_idx = byte_off*8 + bit
        divu.w  #SCROLL_COLS,d2         ; d2.w = row, d2.hi = col_mod
        move.w  d2,d1
        cmp.w   #9,d1
        bge.w   .sap_next_bit
        add.w   d1,d1
        add.w   d1,d1
        move.l  0(a5,d1.w),d1
        swap    d2
        andi.l  #$ffff,d2
        lsl.w   #3,d2
        add.l   d2,d1
        lea     0(a2,d1.l),a0
        lea     0(a3,d1.l),a1

        move.l  a0,BLT_SRC_ADDR.l
        move.l  a1,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_s0: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_s0

        lea     SCROLL_HALF_B(a0),a0
        lea     SCROLL_HALF_B(a1),a1
        move.l  a0,BLT_SRC_ADDR.l
        move.l  a1,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_s1: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_s1
.sap_next_bit:
        addq.w  #1,d5
        cmp.w   #8,d5
        blt.w   .sap_bit
.sap_next_byte:
        addq.w  #1,d7
        cmp.w   #26,d7
        blt.w   .sap_byte
.sap_done:
        movem.l (a7)+,d0-d7/a0-a5
        rts

; Draw 1 vertical column (9 tiles, rows 0..8) at world tile col d0, band cam_y in a6->$19a
; d1.w = 0: write all 3 buffers (full band init); d1.w = 1: write scroll_bg + back buf only
mpm_fill_scroll_col:
        movem.l d0-d7/a0-a5,-(a7)
        move.w  d0,d4                   ; world col
        move.w  d1,d3                   ; mode (0=all, 1=back only)
        movea.l mpm_scroll_a6(pc),a6
        movea.l $1be(a6),a5             ; room ptr
        move.l  $14(a5),d5              ; map_w_tiles
        cmp.w   d5,d4
        bge.s   .fc_done
        tst.w   d4
        bmi.s   .fc_done
        move.w  $19a(a6),d1             ; cam_y
        lsr.w   #4,d1                   ; start tile row
        mulu.w  d5,d1
        add.w   d4,d1
        mulu.w  #6,d1
        movea.l a5,a1
        adda.l  $c(a5),a1               ; map data base
        adda.l  d1,a1
        movea.l a5,a4
        adda.l  $8(a5),a4               ; tileset base
        mulu.w  #6,d5                   ; row byte stride in map
        moveq   #8,d7                   ; 9 rows (0..8)
        moveq   #0,d6
.fc_lp:
        move.w  (a1),d0
        andi.l  #$7fff,d0
        lsl.l   #7,d0                   ; * 128 bytes/tile
        lea     0(a4,d0.l),a3
        move.w  d4,d0                   ; world col
        move.w  d6,d1                   ; screen row 0..8
        tst.w   d3
        bne.s   .fc_back
        bsr.w   mpm_draw_tile_mirror
        bra.s   .fc_next
.fc_back:
        bsr.w   mpm_draw_tile_back
.fc_next:
        adda.w  d5,a1
        addq.w  #1,d6
        dbra    d7,.fc_lp
.fc_done:
        movem.l (a7)+,d0-d7/a0-a5
        rts

; Helper: zero black separator row 144 in all 3 scroll buffers
mpm_clear_row144:
        movem.l d0/a0-a2,-(a7)
        movea.l mpm_scroll_buf0(pc),a0
        movea.l mpm_scroll_buf1(pc),a1
        movea.l mpm_scroll_bg(pc),a2
        adda.l  #144*SCROLL_STRIDE,a0
        adda.l  #144*SCROLL_STRIDE,a1
        adda.l  #144*SCROLL_STRIDE,a2
        moveq   #87,d0                  ; 352 / 4 - 1 = 87 longs
.cr144: clr.l   (a0)+
        clr.l   (a1)+
        clr.l   (a2)+
        dbra    d0,.cr144
        movem.l (a7)+,d0/a0-a2
        rts

; Populate full 21 visible columns for current cam_x / cam_y
mpm_fill_scroll_band:
        movem.l d0-d7/a0-a6,-(a7)
        bsr.s   mpm_clear_row144
        movea.l mpm_scroll_a6(pc),a6
        move.w  $198(a6),d0
        lsr.w   #4,d0                   ; left col
        lea     mpm_bg_col_left(pc),a0
        move.w  d0,(a0)
        lea     mpm_bg_band_y(pc),a0
        move.w  $19a(a6),(a0)
        ; Clear dirty lists & pending tile bitmasks since all 3 buffers are fresh
        lea     mpm_prev_dirty_cnt(pc),a0
        clr.l   (a0)
        lea     mpm_anim_pend0(pc),a0
        moveq   #12,d7                  ; 13 longs = 52 bytes (pend0 + pend1)
.clr_ap:
        clr.l   (a0)+
        dbra    d7,.clr_ap
        move.w  d0,d6
        moveq   #20,d7                  ; 21 columns (0..20)
.fb_lp:
        move.w  d6,d0
        moveq   #0,d1                   ; fill all 3 buffers
        bsr.w   mpm_fill_scroll_col
        addq.w  #1,d6
        dbra    d7,.fb_lp
        lea     mpm_scroll_need_fill(pc),a0
        clr.w   (a0)
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Sync revealed columns when cam_x moves horizontally (writes scroll_bg + back buf only!)
mpm_sync_scroll_cols:
        movem.l d0-d5/a0,-(a7)
        movea.l mpm_scroll_a6(pc),a0
        move.w  $198(a0),d2
        lsr.w   #4,d2                   ; new left col
        move.w  mpm_bg_col_left(pc),d3
        cmp.w   d3,d2
        beq.s   .sc_ok
        bgt.s   .sc_right
        ; Scrolled left: fill [new_left .. old_left-1]
        move.w  d2,d4
.sc_ll:
        cmp.w   d3,d4
        bge.s   .sc_set
        move.w  d4,d0
        moveq   #1,d1                   ; back buffer + scroll_bg only
        bsr.w   mpm_fill_scroll_col
        addq.w  #1,d4
        bra.s   .sc_ll
.sc_right:
        ; Scrolled right: fill [old_left+21 .. new_left+20]
        move.w  d3,d4
        addi.w  #21,d4
        move.w  d2,d5
        addi.w  #20,d5
.sc_rl:
        cmp.w   d5,d4
        bgt.s   .sc_set
        move.w  d4,d0
        moveq   #1,d1                   ; back buffer + scroll_bg only
        bsr.w   mpm_fill_scroll_col
        addq.w  #1,d4
        bra.s   .sc_rl
.sc_set:
        lea     mpm_bg_col_left(pc),a0
        move.w  d2,(a0)
.sc_ok:
        movem.l (a7)+,d0-d5/a0
        rts

; ============================================================================
; Phase 3: Full Room Draw Hook (replaces rel 0xb1d4)
; Activates scroll mode when inside a multi-screen room (map_w > 20 & map_h > 9).
; ============================================================================
mpm_room_draw_hook:
        movem.l d0-d7/a0-a6,-(a7)
        lea     mpm_scroll_a6(pc),a0
        move.l  a6,(a0)
        ; Check if STE hardware scroll is available
        move.w  mpm_has_hscroll(pc),d0
        beq.w   .rd_disable
        move.w  mpm_has_blt(pc),d0
        beq.w   .rd_disable
        move.l  mpm_scroll_buf0(pc),d0
        beq.w   .rd_disable
        ; Do not scroll on title screen, attract demo ($1a2!=0), or non-HUD screens ($1f32==0)
        tst.w   $1ac(a6)
        bne.w   .rd_disable
        tst.w   $1a2(a6)
        bne.w   .rd_disable
        movea.l cfg_prof0_base(pc),a5
        tst.b   $1f32(a5)
        beq.w   .rd_disable
        movea.l $1be(a6),a5
        cmp.l   #20,$14(a5)             ; map_w_tiles > 20?
        ble.w   .rd_disable
        cmp.l   #9,$18(a5)              ; map_h_tiles > 9? (excludes 60x9 Door Hub!)
        ble.w   .rd_disable

        ; Enable STE hardware horizontal scroll!
        move.w  mpm_scroll_active(pc),d3 ; remember if already scrolling
        lea     mpm_scroll_active(pc),a0
        move.w  #1,(a0)
        lea     mpm_cam_freeze(pc),a0
        clr.w   (a0)
        ; Clear BOTH enemy sprite queues (prevents stale title "AD" / garbage!)
        movea.l cfg_prof0_base(pc),a5
        clr.w   $1d66(a5)
        clr.w   $1dc8(a5)
        sf.b    $11a(a6)
        sf.b    $11c(a6)
        ; Sync buffer indices with $112(a6) so frame 0 never draws onto displayed buffer
        move.w  $112(a6),d0
        andi.w  #1,d0
        lea     mpm_back_idx(pc),a0
        move.w  d0,(a0)
        eori.w  #1,d0
        lea     mpm_disp_idx(pc),a0
        move.w  d0,(a0)
        ; Initialize camera from player_x cleanly if entering room
        move.w  $198(a6),d0
        lea     mpm_back_cam_x(pc),a0
        move.w  d0,(a0)
        lea     mpm_disp_cam_x(pc),a0
        move.w  d0,(a0)
        lea     mpm_snap_pl_x(pc),a0
        move.w  $19c(a6),(a0)+
        move.w  $19e(a6),(a0)+
        move.w  $1aa(a6),(a0)
        move.l  $1b2(a6),d1
        add.l   #HUD_START_OFF,d1
        lea     mpm_disp_hud_ptr(pc),a0
        move.l  d1,(a0)+
        move.b  d1,2(a0)                ; mpm_hud_lo
        lsr.l   #8,d1
        move.b  d1,1(a0)                ; mpm_hud_mid
        lsr.w   #8,d1
        move.b  d1,(a0)                 ; mpm_hud_hi
        ; Skip duplicate full band fill on vertical transitions (0x09c2a calls twice!)
        tst.w   d3
        beq.s   .rd_do_fill
        move.w  $19a(a6),d0
        cmp.w   mpm_bg_band_y(pc),d0
        bne.s   .rd_do_fill
        move.w  $198(a6),d0
        lsr.w   #4,d0
        cmp.w   mpm_bg_col_left(pc),d0
        beq.s   .rd_skip_fill
.rd_do_fill:
        bsr.w   mpm_fill_scroll_band
.rd_skip_fill:
        lea     mpm_scroll_need_fill(pc),a0
        clr.w   (a0)
        movem.l (a7)+,d0-d7/a0-a6
        rts

.rd_disable:
        move.w  mpm_scroll_active(pc),d0
        beq.s   .rd_dis_clr
        tst.w   $1ac(a6)                ; preserve Title screen's intentional cam=(960,288)
        bne.s   .rd_dis_clr
        bsr.s   mpm_snap_cam_nonscroll
.rd_dis_clr:
        lea     mpm_scroll_active(pc),a0
        clr.w   (a0)
        lea     mpm_cam_freeze(pc),a0
        clr.w   (a0)
        movem.l (a7)+,d0-d7/a0-a6
.rd_orig_body:
        moveq   #0,d0
        moveq   #0,d1
        move.w  $198(a6),d0
        movea.l cfg_prof0_base(pc),a5
        adda.l  #$b1dc,a5
        jmp     (a5)

; Helper: snap $198(a6)/$19a(a6) to page-aligned non-scroll coords when leaving scroll mode
mpm_snap_cam_nonscroll:
        movem.l d0-d1,-(a7)
        moveq   #0,d0
        move.w  $190(a6),d0
        bpl.s   .scn_xok
        moveq   #0,d0
.scn_xok:
        divu.w  #320,d0
        mulu.w  #320,d0
        move.w  d0,$198(a6)
        moveq   #0,d1
        move.w  $192(a6),d1
        bpl.s   .scn_yok
        moveq   #0,d1
.scn_yok:
        divu.w  #144,d1
        mulu.w  #144,d1
        move.w  d1,$19a(a6)
        movem.l (a7)+,d0-d1
        rts

; ============================================================================
; Phase 3: Camera Hook (replaces rel 0x31e4)
; Amiga-identical smooth horizontal follow ([-8,+8] px @ 25 Hz), 144px V-band flip.
; ============================================================================
mpm_cam_hook:
        move.w  mpm_scroll_active(pc),d0
        beq.s   .cam_orig
        ; Guard: if exiting a scrolled room directly into Door Hub / title / demo,
        ; disable scroll mode and snap camera to page multiples BEFORE original logic runs!
        tst.w   $1ac(a6)
        bne.s   .cam_exit_scr
        tst.w   $1a2(a6)
        bne.s   .cam_exit_scr
        movea.l $1be(a6),a5
        cmp.l   #20,$14(a5)
        ble.s   .cam_exit_scr
        cmp.l   #9,$18(a5)
        bgt.s   .cam_scroll
.cam_exit_scr:
        lea     mpm_scroll_active(pc),a5
        clr.w   (a5)
        lea     mpm_cam_freeze(pc),a5
        clr.w   (a5)
        bsr.s   mpm_snap_cam_nonscroll
.cam_orig:
        ; Original rel 0x31e4: move.w $190(a6),d0; move.w $192(a6),d1
        move.w  $190(a6),d0
        move.w  $192(a6),d1
        movea.l cfg_prof0_base(pc),a5
        adda.l  #$31ec,a5
        jmp     (a5)

.cam_scroll:
        movem.l d2-d7/a5,-(a7)
        move.w  $190(a6),d0             ; player_x
        move.w  $192(a6),d1             ; player_y
        move.w  $198(a6),d2             ; cam_x
        move.w  $19a(a6),d3             ; cam_y
        ; If main loop is mid-render, keep camera frozen so enemies/scroll/tiles stay aligned!
        move.w  mpm_cam_freeze(pc),d4
        bne.w   .cam_update_rel
        movea.l $1be(a6),a5
        move.l  $14(a5),d4
        lsl.l   #4,d4                   ; room_w_px
        move.l  $18(a5),d5
        lsl.l   #4,d5                   ; room_h_px

        ; Vertical: exact 144px ($90) band flips
        move.w  d1,d7
        sub.w   d3,d7
        bpl.s   .vy_ok_lo
        subi.w  #144,d3
        bmi.s   .vy_clamp_back
        move.w  d3,$19a(a6)
        move.w  #1,$17a(a6)
        bra.s   .vy_recompute
.vy_ok_lo:
        cmp.w   #144,d7
        bcs.s   .vx_smooth
        addi.w  #144,d3
        cmp.w   d5,d3
        bcc.s   .vy_clamp_back
        move.w  d3,$19a(a6)
        move.w  #1,$17a(a6)
.vy_recompute:
        move.w  d1,d7
        sub.w   d3,d7
        bra.s   .vx_smooth
.vy_clamp_back:
        move.w  $ec(a6),$190(a6)
        move.w  $ee(a6),$192(a6)
        movem.l (a7)+,d2-d7/a5
        rts

.vx_smooth:
        ; Horizontal: target = clamp(player_x - 144, 0, room_w_px - 320)
        move.w  d0,d6
        subi.w  #144,d6
        bpl.s   .tx_lo
        moveq   #0,d6
.tx_lo:
        move.w  d4,d5
        subi.w  #320,d5
        bpl.s   .tx_hi
        moveq   #0,d5
.tx_hi:
        cmp.w   d5,d6
        ble.s   .tx_ok
        move.w  d5,d6
.tx_ok:
        ; delta = clamp(target - cam_x, -8, +8) (1 step per 25 Hz frame = same 200 px/s as Amiga +-4 @ 50 Hz)
        sub.w   d2,d6
        cmp.w   #-8,d6
        bge.s   .dx_lo
        moveq   #-8,d6
.dx_lo:
        cmp.w   #8,d6
        ble.s   .dx_hi
        moveq   #8,d6
.dx_hi:
        add.w   d6,d2
        bpl.s   .cx_lo
        moveq   #0,d2
.cx_lo:
        cmp.w   d5,d2
        ble.s   .cx_ok
        move.w  d5,d2
.cx_ok:
        move.w  d2,$198(a6)             ; updated smooth cam_x

.cam_update_rel:
        ; Screen-relative player coords ($19c/$19e = player - cam - 16)
        move.w  d0,d6
        sub.w   d2,d6
        subi.w  #16,d6
        move.w  d6,$19c(a6)
        move.w  d1,d7
        sub.w   d3,d7
        subi.w  #16,d7
        move.w  d7,$19e(a6)
        movem.l (a7)+,d2-d7/a5
        rts

; ============================================================================
; Phase 3: Animated Tiles Hook (replaces rel 0xb2cc)
; In scroll mode, draws animated tiles into BOTH mirror halves of all 3 buffers.
; ============================================================================
mpm_anim_tiles_hook:
        move.w  mpm_scroll_active(pc),d0
        bne.s   .at_scroll
        ; Original rel 0xb2cc..0xb2d4: moveq #0,d0; moveq #0,d1; move.w $198(a6),d0
        moveq   #0,d0
        moveq   #0,d1
        move.w  $198(a6),d0
        movea.l cfg_prof0_base(pc),a5
        adda.l  #$b2d4,a5
        jmp     (a5)

.at_scroll:
        movem.l d0-d7/a0-a6,-(a7)
        lea     mpm_scroll_a6(pc),a0
        move.l  a6,(a0)
        ; Sync back buffer index and freeze camera across the entire frame render
        move.w  $112(a6),d0
        andi.w  #1,d0
        lea     mpm_back_idx(pc),a0
        move.w  d0,(a0)
        lea     mpm_cam_freeze(pc),a0
        move.w  #1,(a0)

        ; Fast early-out if NO animation timer slot (0..15) has bit 15 set!
        move.w  0(a6),d0
        or.w    4(a6),d0
        or.w    8(a6),d0
        or.w    12(a6),d0
        or.w    16(a6),d0
        or.w    20(a6),d0
        or.w    24(a6),d0
        or.w    28(a6),d0
        or.w    32(a6),d0
        or.w    36(a6),d0
        or.w    40(a6),d0
        or.w    44(a6),d0
        or.w    48(a6),d0
        or.w    52(a6),d0
        or.w    56(a6),d0
        or.w    60(a6),d0
        bpl.w   .at_done

        ; Hoist Blitter tile config & buffer pointers ONCE outside 9x21 loop!
        bsr.w   mpm_blt_tile_cfg
        movea.l mpm_scroll_bg(pc),a2
        bsr.w   mpm_get_back_sbuf
        movea.l a0,a0                   ; a0 = back scroll buffer
        move.l  a0,-(a7)                ; save back_sbuf base on stack

        move.w  $198(a6),d0
        lsr.w   #4,d0                   ; left col
        ; Compute initial col_mod = left_col % 22
        move.w  d0,d3
.at_cmod:
        cmp.w   #SCROLL_COLS,d3
        blt.s   .at_cm_ok
        subi.w  #SCROLL_COLS,d3
        bra.s   .at_cmod
.at_cm_ok:
        move.w  $19a(a6),d1
        lsr.w   #4,d1                   ; top row
        movea.l $1be(a6),a5
        move.l  $14(a5),d2              ; map_w
        mulu.w  d2,d1
        add.w   d0,d1
        mulu.w  #6,d1
        movea.l a5,a1
        adda.l  $c(a5),a1
        adda.l  d1,a1
        movea.l a5,a4
        adda.l  $8(a5),a4               ; tileset
        mulu.w  #6,d2                   ; map row stride
        moveq   #0,d5                   ; screen row 0..8
        lea     row_off_tbl(pc),a5
.at_row:
        movem.l d2-d3/d5/a1,-(a7)
        move.l  0(a5,d5.w),-(a7)        ; save row byte offset (d5 is scaled by 4!)
        moveq   #20,d7                  ; 21 cols
.at_col:
        moveq   #0,d1
        move.b  4(a1),d1
        andi.w  #$7f,d1
        beq.w   .at_next
        moveq   #0,d6
        move.b  5(a1),d6
        add.w   d6,d6
        add.w   d6,d6
        move.w  0(a6,d6.w),d6
        bpl.w   .at_next
        divu.w  d1,d6
        swap    d6
        moveq   #0,d0
        move.w  0(a1),d0
        move.b  4(a1),d1
        bpl.s   .at_fwd
        andi.w  #$7f,d1
        subq.w  #1,d1
        add.w   d1,d0
        sub.w   d6,d0
        bra.s   .at_draw
.at_fwd:
        add.w   d6,d0
.at_draw:
        andi.l  #$7fff,d0
        lsl.l   #7,d0
        lea     0(a4,d0.l),a3           ; tile src ptr (128 B)
        move.l  (a7),d1                 ; row byte offset
        moveq   #0,d0
        move.w  d3,d0                   ; running col_mod (0..21)
        lsl.w   #3,d0
        add.l   d0,d1
        ; Blit to both mirror halves of scroll_bg (a2) and back_sbuf (20(a7))
        lea     0(a2,d1.l),a0
        move.l  a3,BLT_SRC_ADDR.l
        move.l  a0,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_a0: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_a0

        lea     SCROLL_HALF_B(a0),a0
        move.l  a3,BLT_SRC_ADDR.l
        move.l  a0,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_a1: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_a1

        movea.l 20(a7),a0               ; back_sbuf base (4B row_off + 16B movem)
        adda.l  d1,a0
        move.l  a3,BLT_SRC_ADDR.l
        move.l  a0,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_a2: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_a2

        lea     SCROLL_HALF_B(a0),a0
        move.l  a3,BLT_SRC_ADDR.l
        move.l  a0,BLT_DST_ADDR.l
        move.w  #4,BLT_XCOUNT.l
        move.w  #16,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_a3: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_a3
.at_next:
        addq.l  #6,a1
        addq.w  #1,d3
        cmp.w   #SCROLL_COLS,d3
        blt.s   .at_nc
        moveq   #0,d3
.at_nc:
        dbra    d7,.at_col
        addq.l  #4,a7                   ; pop row byte offset
        movem.l (a7)+,d2-d3/d5/a1
        adda.w  d2,a1
        addq.w  #4,d5                   ; next row_off_tbl long entry
        cmp.w   #36,d5
        blt.w   .at_row
        addq.l  #4,a7                   ; pop back_sbuf base
.at_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ============================================================================
; Phase 3: VBL Hook (replaces rel 0x1f36..0x1f40: movem.l + tst.b $123c6.l)
; Handles atomic $1a8 flip latch + STE Shifter scroll regs + Timer B @ line 144
; + keeps original 50 Hz input/physics (rel 0x2034), YM audio, HUD dial & keys!
; ============================================================================
mpm_vbl_hook:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  mpm_scroll_active(pc),d0
        beq.w   .vbl_orig
        movea.l cfg_prof0_base(pc),a5
        tst.b   $1f32(a5)               ; gameplay HUD flag ($12352)?
        beq.w   .vbl_orig

        ; Latch pending flip atomically at top of VBL (released on $1a8(a6))
        movea.l mpm_scroll_a6(pc),a6
        tst.w   $1a8(a6)
        beq.s   .vbl_no_flip
        lea     mpm_disp_cam_x(pc),a0
        move.w  mpm_back_cam_x(pc),(a0)
        lea     mpm_disp_idx(pc),a0
        move.w  mpm_back_idx(pc),(a0)
        move.l  $1b2(a6),d0
        add.l   #HUD_START_OFF,d0
        lea     mpm_disp_hud_ptr(pc),a0
        move.l  d0,(a0)+
        move.b  d0,2(a0)                ; mpm_hud_lo
        lsr.l   #8,d0
        move.b  d0,1(a0)                ; mpm_hud_mid
        lsr.w   #8,d0
        move.b  d0,(a0)                 ; mpm_hud_hi
        ; Keep original $28dc (cur_disp) synced so player/other checks stay valid
        move.l  $28e0(a5),d0
        beq.s   .vbl_clr_1a8
        move.l  d0,$28dc(a5)
        clr.l   $28e0(a5)
.vbl_clr_1a8:
        lea     mpm_cam_freeze(pc),a0
        clr.w   (a0)
        clr.w   $1a8(a6)                ; release main-loop flip wait!
.vbl_no_flip:
        ; Compute Shifter video base & hscroll for displayed 704x144 scroll buffer
        move.w  mpm_disp_cam_x(pc),d0
        bsr.w   mpm_mod352              ; d0 = vx (0..351)
        move.w  d0,d1
        andi.w  #15,d1                  ; d1 = hscroll (0..15)
        andi.w  #$fff0,d0
        lsr.w   #1,d0                   ; byte offset = (vx >> 4) * 8
        bsr.w   mpm_get_disp_sbuf       ; a0 = displayed scroll buffer
        adda.w  d0,a0
        move.l  a0,d0
        add.l   #(HUD_SPLIT_LINE*SCROLL_STRIDE)+16,d0
        lea     mpm_line144_addr(pc),a1
        move.l  d0,(a1)
        move.l  a0,d0
        move.l  d0,d2
        swap    d2
        lsr.w   #8,d0
        move.b  d2,VID_BASE_HI.l
        move.b  d0,VID_BASE_MID.l
        move.w  a0,d0
        move.b  d0,VID_BASE_LO.l
        ; Also update VID_CNT immediately during VBL so base flips atomically with HSCROLL/LINEWID
        move.l  a0,d0
        lsr.w   #8,d0
        move.b  d2,VID_CNT_HI.l
        move.b  d0,VID_CNT_MID.l
        move.w  a0,d0
        move.b  d0,VID_CNT_LO.l
        move.b  d1,VID_HSCROLL.l
        move.b  #96,d2                  ; hscroll==0: 96 words (160+192=352)
        tst.w   d1
        beq.s   .lw_ok
        move.b  #92,d2                  ; hscroll!=0: 92 words (168+184=352)
.lw_ok:
        move.b  d2,VID_LINEWID.l

        ; Set playfield palette (same as original rel 0x1f52)
        lea     $298a(a5),a0
        lea     VID_PAL.l,a1
        moveq   #7,d0
.vp_lp:
        move.l  (a0)+,(a1)+
        dbra    d0,.vp_lp

        ; Update original VBL counters (a6 = rel $ad26: +$1a4=$aeca, +$1a6=$aecc, +$1a8=$aece)
        move.w  #1,$1f34(a5)            ; original $12354
        addq.w  #1,$1a4(a6)             ; orig $1b2ea
        addq.w  #1,$1a6(a6)             ; orig $1b2ec (frame cap counter)

        ; Original $1c4(a6) countdown timer (rel 0x1f7a..0x1f88)
        tst.w   $1c4(a6)
        beq.s   .no_1c4
        subq.w  #1,$1c4(a6)
        bne.s   .no_1c4
        movea.l cfg_prof0_base(pc),a0
        adda.l  #$93f8,a0
        jsr     (a0)
.no_1c4:

        ; Arm Timer B for stationary bottom HUD split at black scanline 144
        ; Mask Timer C (IMRB bit 5) across scanlines 0..144 so TOS 200 Hz never delays TB;
        ; pending Timer C latches in IPRB and runs freely after mpm_tb_hook re-enables bit 5!
        bclr.b  #5,$fffffa15.w
        clr.b   $fffffa1b.w
        move.b  #(HUD_SPLIT_LINE-2),$fffffa21.w
        move.b  #8,$fffffa1b.w
        bset.b  #0,$fffffa07.w
        bset.b  #0,$fffffa13.w

        ; Run 50 Hz player input/physics/collision/camera (rel 0x2034)
        ; (VBL front-buffer player save/draw are skipped automatically via explicit flag!)
        lea     mpm_in_vbl_player(pc),a0
        move.w  #1,(a0)
        jsr     $2034(a5)
        lea     mpm_in_vbl_player(pc),a0
        clr.w   (a0)
        ; Latch player screen pos & anim frame ONLY when camera updated (mpm_cam_freeze==0),
        ; keeping player sprite 100% phase-locked to back_cam_x across VBL #1!
        move.w  mpm_cam_freeze(pc),d0
        bne.s   .vbl_no_pl_snap
        movea.l mpm_scroll_a6(pc),a6
        lea     mpm_snap_pl_x(pc),a0
        move.w  $19c(a6),(a0)+
        move.w  $19e(a6),(a0)+
        move.w  $1aa(a6),(a0)
.vbl_no_pl_snap:
        ; Run YM audio (rel 0x6e58) + HUD dial (rel 0xb5c2) + keyboard/pause & rte (rel 0x1fda)
        ; Note: $2034 clobbers a5, so reload cfg_prof0_base before calling $6e58!
        movea.l cfg_prof0_base(pc),a5
        jsr     $6e58(a5)
        movea.l cfg_prof0_base(pc),a0
        adda.l  #$b5c2,a0
        jsr     (a0)
        movea.l cfg_prof0_base(pc),a5
        adda.l  #$1fda,a5
        jmp     (a5)

.vbl_orig:
        ; Ensure guards & Timer C (IMRB bit 5) are always clean on non-scroll screens
        lea     mpm_cam_freeze(pc),a0
        clr.w   (a0)
        lea     mpm_in_vbl_player(pc),a0
        clr.w   (a0)
        bset.b  #5,$fffffa15.w
        ; Reset STE scroll regs safely on non-scroll screens
        move.w  mpm_has_hscroll(pc),d0
        beq.s   .vo_skip
        clr.b   VID_HSCROLL.l
        clr.b   VID_LINEWID.l
.vo_skip:
        ; Emulate overwritten rel 0x1f3a (tst.b $123c6.l; beq $1f52; else $1f42)
        movea.l cfg_prof0_base(pc),a0
        tst.b   $1fa6(a0)
        beq.s   .vo_1f52
        adda.l  #$1f42,a0
        jmp     (a0)
.vo_1f52:
        adda.l  #$1f52,a0
        jmp     (a0)

; ============================================================================
; Phase 3: Skip VBL Front-Buffer Player BG Save while scrolling (rel 0x2584)
; ============================================================================
mpm_player_save_hook:
        movem.l d0-d5/d7/a0-a1,-(a7)
        move.w  mpm_scroll_active(pc),d0
        beq.s   .ps_orig
        movem.l (a7)+,d0-d5/d7/a0-a1
        rts
.ps_orig:
        move.l  (a7),d0                 ; restore original player screen X
        movea.l cfg_prof0_base(pc),a0
        jsr     $05d4(a0)
        movea.l cfg_prof0_base(pc),a2
        adda.l  #$258c,a2
        jmp     (a2)

; ============================================================================
; Phase 3: Timer B Hook (replaces rel 0x28e4: tst.w $12354.l)
; In scroll mode: stationary bottom HUD split on black scanline 144!
; ============================================================================
mpm_tb_hook:
        movem.l d0-d5/a0-a1,-(a7)
        move.w  mpm_scroll_active(pc),d0
        beq.w   .tb_orig
        movea.l cfg_prof0_base(pc),a0
        tst.b   $1f32(a0)
        beq.w   .tb_orig

        ; Disable Timer B until next VBL
        clr.b   $fffffa1b.w
        bclr.b  #0,$fffffa07.w
        bclr.b  #0,$fffffa13.w

        ; Pause active non-HOG Blitter across HBLANK split (256-cyc bursts otherwise step over HBLANK!)
        moveq   #0,d5
        move.w  mpm_has_blt(pc),d0
        beq.s   .tb_noblt
        move.b  BLT_CTRL.l,d0
        bpl.s   .tb_noblt
        move.b  d0,d5                   ; save active ctrl (bit 7=1 + halftone line)
        andi.b  #$7f,d0
        move.b  d0,BLT_CTRL.l           ; pause cleanly without losing state
.tb_noblt:

        ; 1) Wait until Shifter VID_CNT reaches black line 144 (+16 B), robust to both
        ;    early TB entry (line 142/143) and late entry (already inside line 144/HBLANK).
        move.l  mpm_line144_addr(pc),d2
        move.w  #255,d1
.tb_w144:
        moveq   #0,d0
        move.b  VID_CNT_HI.l,d0
        swap    d0
        move.b  VID_CNT_MID.l,d3
        move.b  VID_CNT_LO.l,d0
        cmp.b   VID_CNT_MID.l,d3
        bne.s   .tb_w144
        lsl.w   #8,d3
        move.b  d0,d3
        move.w  d3,d0
        cmp.l   d2,d0
        dbcc    d1,.tb_w144

        ; Preload HUD pointer bytes before HBLANK sync for zero-overhead write burst
        move.b  mpm_hud_hi(pc),d2
        move.b  mpm_hud_mid(pc),d3
        move.b  mpm_hud_lo(pc),d4

        ; 2) Wait until VID_CNT_LO stops changing across 1 nop (exact HBLANK before HUD line 145!)
        lea     VID_CNT_HI.l,a1
        lea     4(a1),a0                ; VID_CNT_LO ($ff8209)
        move.w  #127,d1
.tb_wh: move.b  (a0),d0
        nop
        cmp.b   (a0),d0
        dbeq    d1,.tb_wh
        ; 3) Inside 192-cycle HBLANK: reset STE scroll regs & reload VID_CNT via (a1) offsets!
        clr.b   $60(a1)                 ; VID_HSCROLL ($ff8265)
        clr.b   $0a(a1)                 ; VID_LINEWID ($ff820f)
        move.b  d2,(a1)                 ; VID_CNT_HI ($ff8205)
        move.b  d3,2(a1)                ; VID_CNT_MID ($ff8207)
        move.b  d4,4(a1)                ; VID_CNT_LO ($ff8209)

        ; Swap in HUD 16-color palette ($29aa)
        movea.l cfg_prof0_base(pc),a0
        adda.l  #$29aa,a0
        lea     VID_PAL.l,a1
        moveq   #7,d0
.tp_lp:
        move.l  (a0)+,(a1)+
        dbra    d0,.tp_lp

        ; Re-enable Timer C immediately on scanline 145 (pending ticks run across 145..312!)
        bset.b  #5,$fffffa15.w
        tst.b   d5
        bpl.s   .tb_nores
        move.b  d5,BLT_CTRL.l           ; resume paused Blitter from exact interrupted word
.tb_nores:
        movem.l (a7)+,d0-d5/a0-a1
        rte

.tb_orig:
        bset.b  #5,$fffffa15.w
        movem.l (a7)+,d0-d5/a0-a1
        subq.l  #4,a7                   ; reserve jump target slot
        movem.l a0,-(a7)
        movea.l cfg_prof0_base(pc),a0
        tst.w   $1f34(a0)
        bne.s   .tb_o_p2
        adda.l  #$28ee,a0
        move.l  a0,4(a7)
        movem.l (a7)+,a0
        rts                             ; jumps to $28ee with all regs intact
.tb_o_p2:
        adda.l  #$2932,a0
        move.l  a0,4(a7)
        movem.l (a7)+,a0
        rts                             ; jumps to $2932 with all regs intact

; ============================================================================
; Phase 3: Flip/Pace Hook (replaces rel 0xb180: move.w #-1,$1a8(a6))
; Locks scrolling to exact 25.00 Hz (dt=2 VBLs/flip) by waiting >= 1 VBL
; BEFORE flipping so 1.05-VBL frames never cause dt=1/dt=3 whiplash!
; ============================================================================
mpm_flip_wait_hook:
        move.w  d0,-(a7)
        move.w  mpm_scroll_active(pc),d0
        beq.s   .fw_orig
        tst.w   $ea(a6)
        bne.s   .fw_orig
.fw_c1: cmpi.w  #1,$1a6(a6)
        blo.s   .fw_c1
        move.w  #-1,$1a8(a6)
.fw_wt: tst.w   $1a8(a6)
        bne.s   .fw_wt
        clr.w   $1a6(a6)
        move.w  (a7)+,d0
        rts
.fw_orig:
        move.w  (a7)+,d0
        move.w  #-1,$1a8(a6)
        subq.l  #4,a7
        move.l  a0,-(a7)
        movea.l cfg_prof0_base(pc),a0
        adda.l  #$b186,a0
        move.l  a0,4(a7)
        movea.l (a7)+,a0
        rts

; ============================================================================
; Phase 2/3: Primary 32px Masked Sprite Draw (replaces rel 0x062c)
; Entry: d0.w = x, d1.w = y, d7.w = height-1, a0 = screen_base, a1 = src
; ============================================================================
mpm_spr32_hook:
        movem.l d0-d7/a0-a5,-(a7)
        move.w  mpm_has_blt(pc),d2
        beq.w   .spr_cpu_orig

        ; Redirect to dual-mirror scroll buffer if scroll active
        move.w  mpm_scroll_active(pc),d2
        beq.s   .spr_no_scr
        ; Skip VBL front-buffer player draw (player is drawn double-buffered!)
        move.w  mpm_in_vbl_player(pc),d2
        bne.w   .spr_done
        move.w  mpm_back_cam_x(pc),d2
        exg     d0,d2
        bsr.w   mpm_mod352              ; d0 = vx (0..351)
        add.w   d2,d0                   ; d0 = vx + screen_x (in 0..703!)
        bsr.w   mpm_get_back_sbuf       ; a0 = back scroll buffer
        move.w  #SCROLL_STRIDE,d3       ; stride = 352
        move.w  #704,d6                 ; clip_w = 704
        bra.s   .spr_yclip
.spr_no_scr:
        move.w  #160,d3
        move.w  #320,d6

.spr_yclip:
        tst.w   d1
        bpl.s   .y_pos
        neg.w   d1
        sub.w   d1,d7
        bmi.w   .spr_done
        mulu.w  #20,d1
        adda.w  d1,a1
        moveq   #0,d1
        bra.s   .x_chk
.y_pos:
        cmp.w   #$70,d1
        bcs.s   .x_chk
        move.w  d1,d2
        subi.w  #$70,d2
        sub.w   d2,d7
        bmi.w   .spr_done
.x_chk:
        tst.w   d0
        bmi.w   .spr_cpu_clip
        move.w  d6,d2
        subi.w  #32,d2
        cmp.w   d2,d0
        bgt.w   .spr_cpu_clip

        ; Record dirty rect for scroll mode before drawing
        move.w  mpm_scroll_active(pc),d2
        beq.s   .no_rec32
        move.w  #12,d2                  ; 3 word groups = 12 words (covers skew 1..15)
        move.w  d7,d4
        addq.w  #1,d4
        exg     d3,d4                   ; d3 = h
        bsr.w   mpm_record_dirty
        exg     d3,d4                   ; restore d3 = stride
.no_rec32:
        ; Destination address
        mulu.w  d3,d1
        adda.l  d1,a0
        move.w  d0,d2
        andi.w  #$fff0,d2
        lsr.w   #1,d2
        adda.w  d2,a0

        andi.w  #15,d0
        addq.w  #1,d7

        lea     BLT_SRC_XINC.l,a2
        move.w  #2,(a2)+
        move.w  #18,(a2)+
        addq.l  #4,a2

        tst.w   d0
        bne.s   .skewed
        move.w  #$ffff,(a2)+
        move.w  #$ffff,(a2)+
        move.w  #$ffff,(a2)+
        move.w  #8,(a2)+
        move.w  d3,d4
        subq.w  #8,d4
        move.w  d4,(a2)+
        moveq   #2,d5
        moveq   #0,d6
        bra.s   .do_blt
.skewed:
        move.w  #$ffff,d4
        lsr.w   d0,d4
        move.w  d4,(a2)+
        move.w  #$ffff,(a2)+
        moveq   #16,d4
        sub.w   d0,d4
        move.w  #$ffff,d5
        lsl.w   d4,d5
        move.w  d5,(a2)+
        move.w  #8,(a2)+
        move.w  d3,d4
        subi.w  #16,d4
        move.w  d4,(a2)+
        moveq   #3,d5
        move.w  d0,d6
        ori.w   #$40,d6
.do_blt:
        move.b  #2,BLT_HOP.l
        move.b  d6,BLT_SKEW.l
        move.b  #1,BLT_OP.l
        moveq   #3,d4
        movea.l a0,a4
.msk_pl:
        move.l  a1,BLT_SRC_ADDR.l
        move.l  a4,BLT_DST_ADDR.l
        move.w  d5,BLT_XCOUNT.l
        move.w  d7,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_s32m: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_s32m
        addq.l  #2,a4
        dbra    d4,.msk_pl

        move.b  #7,BLT_OP.l
        addq.l  #4,a1
        moveq   #3,d4
        movea.l a0,a4
.pln_lp:
        move.l  a1,BLT_SRC_ADDR.l
        move.l  a4,BLT_DST_ADDR.l
        move.w  d5,BLT_XCOUNT.l
        move.w  d7,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_s32p: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_s32p
        addq.l  #4,a1
        addq.l  #2,a4
        dbra    d4,.pln_lp
.spr_done:
        movem.l (a7)+,d0-d7/a0-a5
        rts

.spr_cpu_clip:
        movem.l (a7)+,d0-d7/a0-a5
        move.w  mpm_scroll_active(pc),d2
        bne.s   .skip_sc
        bra.s   .run_orig_spr
.skip_sc:
        rts

.spr_cpu_orig:
        movem.l (a7)+,d0-d7/a0-a5
.run_orig_spr:
        tst.w   d1
        bpl.s   .ro_pos
        neg.w   d1
        movea.l cfg_prof0_base(pc),a2
        adda.l  #$0632,a2
        jmp     (a2)
.ro_pos:
        movea.l cfg_prof0_base(pc),a2
        adda.l  #$0642,a2
        jmp     (a2)

; ============================================================================
; Phase 3: Secondary 16px Masked Sprite Draw (replaces rel 0x2ec2)
; Entry: d0.w = x, d1.w = y, d7.w = height-1, a0 = screen_base, a1 = src (10 B/row)
; ============================================================================
mpm_spr16_hook:
        movem.l d0-d7/a0-a5,-(a7)
        move.w  mpm_scroll_active(pc),d2
        beq.w   .s16_orig
        ; Only redirect playfield draws targeting $1ae(a6); leave $1b2 overlay/HUD icons (0x2e78) alone!
        movea.l mpm_scroll_a6(pc),a2
        cmpa.l  $1ae(a2),a0
        bne.w   .s16_orig

        move.w  mpm_back_cam_x(pc),d2
        exg     d0,d2
        bsr.w   mpm_mod352
        add.w   d2,d0
        bsr.w   mpm_get_back_sbuf

        tst.w   d1
        bpl.s   .s16_yp
        neg.w   d1
        sub.w   d1,d7
        bmi.w   .s16_done
        mulu.w  #10,d1
        adda.w  d1,a1
        moveq   #0,d1
        bra.s   .s16_xc
.s16_yp:
        cmp.w   #$80,d1
        bcs.s   .s16_xc
        move.w  d1,d2
        subi.w  #$80,d2
        sub.w   d2,d7
        bmi.w   .s16_done
.s16_xc:
        tst.w   d0
        bmi.w   .s16_done
        cmp.w   #688,d0
        bgt.w   .s16_done

        moveq   #8,d2                   ; 2 word groups = 8 words
        move.w  d7,d3
        addq.w  #1,d3
        bsr.w   mpm_record_dirty

        mulu.w  #SCROLL_STRIDE,d1
        adda.l  d1,a0
        move.w  d0,d2
        andi.w  #$fff0,d2
        lsr.w   #1,d2
        adda.w  d2,a0
        andi.w  #15,d0
        addq.w  #1,d7

        lea     BLT_SRC_XINC.l,a2
        move.w  #2,(a2)+
        move.w  #10,(a2)+               ; 10 B row stride (1 word read per row!)
        addq.l  #4,a2
        tst.w   d0
        bne.s   .s16_sk
        move.w  #$ffff,(a2)+
        move.w  #$ffff,(a2)+
        move.w  #$ffff,(a2)+
        move.w  #8,(a2)+
        move.w  #SCROLL_STRIDE,(a2)+
        moveq   #1,d5
        moveq   #0,d6
        bra.s   .s16_go
.s16_sk:
        move.w  #$ffff,d4
        lsr.w   d0,d4
        move.w  d4,(a2)+
        move.w  #$ffff,(a2)+
        moveq   #16,d4
        sub.w   d0,d4
        move.w  #$ffff,d5
        lsl.w   d4,d5
        move.w  d5,(a2)+
        move.w  #8,(a2)+
        move.w  #SCROLL_STRIDE-8,(a2)+
        moveq   #2,d5
        move.w  d0,d6
        ori.w   #$40,d6
.s16_go:
        move.b  #2,BLT_HOP.l
        move.b  d6,BLT_SKEW.l
        move.b  #1,BLT_OP.l
        moveq   #3,d4
        movea.l a0,a4
.s16_mp:
        move.l  a1,BLT_SRC_ADDR.l
        move.l  a4,BLT_DST_ADDR.l
        move.w  d5,BLT_XCOUNT.l
        move.w  d7,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_s16m: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_s16m
        addq.l  #2,a4
        dbra    d4,.s16_mp

        move.b  #7,BLT_OP.l
        addq.l  #2,a1                   ; past mask.w
        moveq   #3,d4
        movea.l a0,a4
.s16_pp:
        move.l  a1,BLT_SRC_ADDR.l
        move.l  a4,BLT_DST_ADDR.l
        move.w  d5,BLT_XCOUNT.l
        move.w  d7,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_s16p: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_s16p
        addq.l  #2,a1
        addq.l  #2,a4
        dbra    d4,.s16_pp
.s16_done:
        movem.l (a7)+,d0-d7/a0-a5
        rts

.s16_orig:
        movem.l (a7)+,d0-d7/a0-a5
        tst.w   d1
        bpl.s   .s16_op
        neg.w   d1
        movea.l cfg_prof0_base(pc),a2
        adda.l  #$2ec8,a2
        jmp     (a2)
.s16_op:
        movea.l cfg_prof0_base(pc),a2
        adda.l  #$2ed8,a2
        jmp     (a2)

; ============================================================================
; Phase 2/3: Enemy BG Save Hook (replaces rel 0x1e2a)
; In scroll mode: syncs camera columns, clears dirty rects on back scroll_buf,
; and draws the player sprite cleanly onto back scroll_buf!
; ============================================================================
mpm_enemy_save_hook:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  mpm_scroll_active(pc),d0
        beq.w   .es_normal

        ; Track back buffer index (matches $112(a6): 0 or 1)
        lea     mpm_scroll_a6(pc),a0
        move.l  a6,(a0)
        lea     mpm_back_idx(pc),a0
        move.w  $112(a6),(a0)
        lea     mpm_back_cam_x(pc),a0
        move.w  $198(a6),(a0)

        ; Ensure scroll buffers have revealed columns (or full band if needed)
        move.w  mpm_scroll_need_fill(pc),d0
        beq.s   .es_chk_band
        bsr.w   mpm_fill_scroll_band
        bra.s   .es_cleared
.es_chk_band:
        move.w  $19a(a6),d0
        cmp.w   mpm_bg_band_y(pc),d0
        beq.s   .es_sync_col
        bsr.w   mpm_fill_scroll_band
        bra.s   .es_cleared
.es_sync_col:
        bsr.w   mpm_sync_scroll_cols
.es_cleared:
        ; Erase previous frame's sprites on back scroll_buf from scroll_bg!
        bsr.w   mpm_clear_back_dirty
        ; Sync any animated tiles or scrolled columns written during the previous frame
        bsr.w   mpm_sync_anim_pend

        ; Draw player sprite onto back scroll_buf (if visible)
        tst.w   $17a(a6)
        bne.s   .es_skip_pl
        tst.w   $16e(a6)
        bne.s   .es_skip_pl
        tst.w   $a6(a6)
        beq.s   .es_pl_go
        btst.b  #0,$1a5(a6)
        beq.s   .es_skip_pl
.es_pl_go:
        movea.l cfg_prof0_base(pc),a1
        adda.l  #$202ba,a1              ; player sprite sheet ($306da - $10420)
        moveq   #0,d2
        move.w  mpm_snap_pl_frame(pc),d2
        mulu.w  #$280,d2
        adda.l  d2,a1
        move.w  mpm_snap_pl_x(pc),d0    ; phase-locked player screen x
        move.w  mpm_snap_pl_y(pc),d1    ; phase-locked player screen y
        moveq   #$1f,d7
        movea.l $1ae(a6),a0             ; mpm_spr32_hook redirects to scroll_buf!
        bsr.w   mpm_spr32_hook
.es_skip_pl:
        ; Tell VBL a fresh frame will be ready after flip
        movem.l (a7)+,d0-d7/a0-a6
        rts

.es_normal:
        move.w  mpm_has_blt(pc),d0
        beq.w   .es_orig
        movea.l cfg_prof0_base(pc),a5
        lea     $1d66(a5),a4
        movea.l a5,a1
        adda.l  #$42e1a,a1
        lea     $11a(a6),a3
        tst.w   $112(a6)
        beq.s   .es_go
        lea     $1dc8(a5),a4
        movea.l a5,a1
        adda.l  #$4461a,a1
        lea     $11c(a6),a3
.es_go:
        move.w  (a4)+,d6
        beq.w   .es_done
        st.b    (a3)
        subq.w  #1,d6
        move.w  #2,BLT_SRC_XINC.l
        move.w  #160-22,BLT_SRC_YINC.l
        move.w  #$ffff,BLT_ENDMASK1.l
        move.w  #$ffff,BLT_ENDMASK2.l
        move.w  #$ffff,BLT_ENDMASK3.l
        move.w  #2,BLT_DST_XINC.l
        move.w  #2,BLT_DST_YINC.l
        move.b  #2,BLT_HOP.l
        move.b  #3,BLT_OP.l
        move.b  #0,BLT_SKEW.l
.es_loop:
        move.w  0(a4),d0
        move.w  2(a4),d1
        movea.l cfg_prof0_base(pc),a5
        jsr     $1edc(a5)
        beq.s   .es_next
        addq.w  #1,d7
        move.l  a0,BLT_SRC_ADDR.l
        move.l  a1,BLT_DST_ADDR.l
        move.w  #12,BLT_XCOUNT.l
        move.w  d7,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_es: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_es
        mulu.w  #24,d7
        adda.w  d7,a1
.es_next:
        lea     8(a4),a4
        dbra    d6,.es_loop
.es_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts
.es_orig:
        movem.l (a7)+,d0-d7/a0-a6
        movea.l cfg_prof0_base(pc),a4
        movea.l a4,a1
        adda.l  #$42e1a,a1
        lea     $1d66(a4),a4
        movea.l cfg_prof0_base(pc),a2
        adda.l  #$1e34,a2
        jmp     (a2)

; ============================================================================
; Phase 2/3: Enemy BG Restore Hook (replaces rel 0x1e80)
; In scroll mode: flags pending_flip for VBL right after flip finishes!
; ============================================================================
mpm_enemy_rest_hook:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  mpm_scroll_active(pc),d0
        beq.s   .er_normal
        ; In scroll mode, erasing happens on next draw frame via mpm_clear_back_dirty,
        ; BUT we MUST still clear the current back buffer's enemy sprite queue ($1d66/$1dc8)
        ; just like original 0x1e80 does, otherwise it overflows into stale title "AD" / garbage!
        movea.l cfg_prof0_base(pc),a5
        lea     $1d66(a5),a4
        lea     $11a(a6),a3
        tst.w   $112(a6)
        beq.s   .er_sc_clr
        lea     $1dc8(a5),a4
        lea     $11c(a6),a3
.er_sc_clr:
        clr.w   (a4)
        sf.b    (a3)
        movem.l (a7)+,d0-d7/a0-a6
        rts

.er_normal:
        move.w  mpm_has_blt(pc),d0
        beq.w   .er_orig
        movea.l cfg_prof0_base(pc),a5
        lea     $1d66(a5),a4
        movea.l a5,a1
        adda.l  #$42e1a,a1
        lea     $11a(a6),a3
        tst.w   $112(a6)
        beq.s   .er_go
        lea     $1dc8(a5),a4
        movea.l a5,a1
        adda.l  #$4461a,a1
        lea     $11c(a6),a3
.er_go:
        move.w  (a4),d6
        beq.w   .er_done
        clr.w   (a4)
        tst.w   (a3)
        beq.w   .er_done
        sf.b    (a3)
        addq.l  #2,a4
        subq.w  #1,d6
        move.w  #2,BLT_SRC_XINC.l
        move.w  #2,BLT_SRC_YINC.l
        move.w  #$ffff,BLT_ENDMASK1.l
        move.w  #$ffff,BLT_ENDMASK2.l
        move.w  #$ffff,BLT_ENDMASK3.l
        move.w  #2,BLT_DST_XINC.l
        move.w  #160-22,BLT_DST_YINC.l
        move.b  #2,BLT_HOP.l
        move.b  #3,BLT_OP.l
        move.b  #0,BLT_SKEW.l
.er_loop:
        move.w  0(a4),d0
        move.w  2(a4),d1
        movea.l cfg_prof0_base(pc),a5
        jsr     $1edc(a5)
        beq.s   .er_next
        addq.w  #1,d7
        move.l  a1,BLT_SRC_ADDR.l
        move.l  a0,BLT_DST_ADDR.l
        move.w  #12,BLT_XCOUNT.l
        move.w  d7,BLT_YCOUNT.l
        move.b  #$80,BLT_CTRL.l
.bw_er: nop
        bset.b  #7,BLT_CTRL.l
        bne.s   .bw_er
        mulu.w  #24,d7
        adda.w  d7,a1
.er_next:
        lea     8(a4),a4
        dbra    d6,.er_loop
.er_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts
.er_orig:
        movem.l (a7)+,d0-d7/a0-a6
        movea.l cfg_prof0_base(pc),a4
        movea.l a4,a1
        adda.l  #$42e1a,a1
        lea     $1d66(a4),a4
        movea.l cfg_prof0_base(pc),a2
        adda.l  #$1e8a,a2
        jmp     (a2)

; ============================================================================
; Title Screen Hook (replaces rel 0x7788) + Discreet Credit
; ============================================================================
mpm_title_hook:
        lea     mpm_scroll_active(pc),a2
        clr.w   (a2)
        movem.l a0-a1,-(a7)
        lea     $7a80(a1),a1
        move.w  #$31,d7
        movea.l cfg_prof0_base(pc),a2
        adda.l  cfg_orig_titlecpy(pc),a2
        jsr     (a2)
        movem.l (a7)+,a0-a1
        bsr.s   mpm_stamp_credit
        movea.l a1,a0
        bsr.s   mpm_stamp_credit
        rts

mpm_stamp_credit:
        movem.l d0-d7/a0-a4,-(a7)
        move.w  mpm_dma_enabled(pc),d0
        beq.s   .sc_no_hint
        lea     audio_hint_str(pc),a3
        move.w  #101,d5
        move.w  #187,d6
        moveq   #0,d4
        bsr.s   sc_draw_str
        lea     audio_hint_str(pc),a3
        move.w  #100,d5
        move.w  #186,d6
        moveq   #10,d4
        bsr.s   sc_draw_str
.sc_no_hint:
        lea     credit_str(pc),a3
        move.w  #119,d5
        move.w  #194,d6
        moveq   #0,d4
        bsr.s   sc_draw_str
        lea     credit_str(pc),a3
        move.w  #118,d5
        move.w  #193,d6
        moveq   #10,d4
        bsr.s   sc_draw_str
        movem.l (a7)+,d0-d7/a0-a4
        rts

sc_draw_str:
.sc_ch:
        moveq   #0,d0
        move.b  (a3)+,d0
        beq.s   .sc_done
        cmp.b   #' ',d0
        beq.s   .sc_sp
        bsr.s   sc_glyph
        addq.w  #5,d5
        bra.s   .sc_ch
.sc_sp:
        addq.w  #3,d5
        bra.s   .sc_ch
.sc_done:
        rts

sc_glyph:
        movem.l d0-d7/a1-a3,-(a7)
        lea     font_map(pc),a1
.fm_find:
        move.b  (a1),d1
        beq.s   .gl_done
        cmp.b   d0,d1
        beq.s   .fm_hit
        addq.l  #6,a1
        bra.s   .fm_find
.fm_hit:
        addq.l  #1,a1
        moveq   #4,d7
        move.w  d6,d3
.gl_row:
        move.b  (a1)+,d2
        move.w  d5,d0
        moveq   #3,d6
.gl_col:
        btst    #7,d2
        beq.s   .gl_skip
        move.w  d3,d1
        mulu.w  mpm_map_stride(pc),d1
        movea.l a0,a2
        adda.l  d1,a2
        move.w  d0,d1
        and.w   #$fff0,d1
        lsr.w   #1,d1
        adda.w  d1,a2
        move.w  d0,d1
        and.w   #15,d1
        moveq   #15,d0
        sub.w   d1,d0
        moveq   #1,d1
        lsl.w   d0,d1
        move.w  d1,d0
        not.w   d0
        tst.w   d4
        beq.s   .plot_black
        and.w   d0,0(a2)
        or.w    d1,2(a2)
        and.w   d0,4(a2)
        or.w    d1,6(a2)
        bra.s   .plot_done
.plot_black:
        and.w   d0,0(a2)
        and.w   d0,2(a2)
        and.w   d0,4(a2)
        and.w   d0,6(a2)
.plot_done:
        move.w  d5,d0
        addq.w  #3,d0
        sub.w   d6,d0
.gl_skip:
        lsl.b   #1,d2
        addq.w  #1,d0
        dbra    d6,.gl_col
        addq.w  #1,d3
        dbra    d7,.gl_row
.gl_done:
        movem.l (a7)+,d0-d7/a1-a3
        rts

credit_str:
        dc.b    'enhanced by dad_prg v1.1',0
audio_hint_str:
        dc.b    'f9: arc/ami  f10: dma/ym',0
title_audio_card_str:
        dc.b    'F9:ARC/AMI F10:AUDIO'
toast_arc_str:
        dc.b    '  AUDIO: ARCHIMEDES MOD  ',0
toast_ami_str:
        dc.b    '    AUDIO: AMIGA MOD     ',0
toast_ymsfx_str:
        dc.b    '   AUDIO: YM + DMA SFX   ',0
toast_ym_str:
        dc.b    '  AUDIO: ORIGINAL ST YM  ',0
map_title_str:
        dc.b    'lab map',0
map_labs_str:
        dc.b    'labs:',0
map_legend2_str:
        dc.b    'f4-f7: lang  f2/pause: go',0
        even

font_map:
        dc.b 'a',%01100000,%10010000,%11110000,%10010000,%10010000
        dc.b 'b',%11100000,%10010000,%11100000,%10010000,%11100000
        dc.b 'c',%01110000,%10000000,%10000000,%10000000,%01110000
        dc.b 'd',%11100000,%10010000,%10010000,%10010000,%11100000
        dc.b 'e',%11110000,%10000000,%11100000,%10000000,%11110000
        dc.b 'f',%11110000,%10000000,%11100000,%10000000,%10000000
        dc.b 'g',%01110000,%10000000,%10110000,%10010000,%01110000
        dc.b 'h',%10010000,%10010000,%11110000,%10010000,%10010000
        dc.b 'i',%01100000,%01000000,%01000000,%01000000,%01100000
        dc.b 'k',%10010000,%10100000,%11000000,%10100000,%10010000
        dc.b 'l',%10000000,%10000000,%10000000,%10000000,%11110000
        dc.b 'm',%10010000,%11110000,%11110000,%10010000,%10010000
        dc.b 'n',%10010000,%11010000,%10110000,%10010000,%10010000
        dc.b 'o',%01100000,%10010000,%10010000,%10010000,%01100000
        dc.b 'p',%11100000,%10010000,%11100000,%10000000,%10000000
        dc.b 'r',%11100000,%10010000,%11100000,%10100000,%10010000
        dc.b 's',%01110000,%10000000,%01100000,%00010000,%11100000
        dc.b 't',%11100000,%01000000,%01000000,%01000000,%01000000
        dc.b 'u',%10010000,%10010000,%10010000,%10010000,%01100000
        dc.b 'v',%10010000,%10010000,%10010000,%01100000,%01100000
        dc.b 'w',%10010000,%10010000,%11110000,%11110000,%10010000
        dc.b 'y',%10010000,%10010000,%01100000,%01100000,%01100000
        dc.b '/',%00010000,%00100000,%01000000,%10000000,%00000000
        dc.b ':',%00000000,%01000000,%00000000,%01000000,%00000000
        dc.b '-',%00000000,%00000000,%11100000,%00000000,%00000000
        dc.b '_',%00000000,%00000000,%00000000,%00000000,%11110000
        dc.b '.',%00000000,%00000000,%00000000,%00000000,%01000000
        dc.b '0',%01100000,%10010000,%10010000,%10010000,%01100000
        dc.b '1',%01000000,%11000000,%01000000,%01000000,%11100000
        dc.b '2',%11100000,%00010000,%01100000,%10000000,%11110000
        dc.b '3',%11100000,%00010000,%01100000,%00010000,%11100000
        dc.b '4',%10010000,%10010000,%11110000,%00010000,%00010000
        dc.b '5',%11110000,%10000000,%11100000,%00010000,%11100000
        dc.b '6',%01110000,%10000000,%11100000,%10010000,%01100000
        dc.b '7',%11110000,%00010000,%00100000,%01000000,%01000000
        dc.b '8',%01100000,%10010000,%01100000,%10010000,%01100000
        dc.b '9',%01100000,%10010000,%01110000,%00010000,%11100000
        dc.b 0
        even

; ============================================================================
; Phase 4: STE DMA 12,517 Hz Stereo 4-Ch ProTracker Player + 15 Amiga SFX
; ============================================================================
DMA_CTRL        equ $ff8901
DMA_START_HI    equ $ff8903
DMA_START_MID   equ $ff8905
DMA_START_LO    equ $ff8907
DMA_CNT_HI      equ $ff8909
DMA_CNT_MID     equ $ff890b
DMA_CNT_LO      equ $ff890d
DMA_END_HI      equ $ff890f
DMA_END_MID     equ $ff8911
DMA_END_LO      equ $ff8913
DMA_MODE        equ $ff8921
MW_DATA         equ $ff8922
MW_MASK         equ $ff8924

DMA_RING_BYTES  equ 1000                ; 4 x 250 B mono slots (multiple of 4)
DMA_SLOT_BYTES  equ 250                 ; 250 mono samples @ 12,517 Hz (50.07 Hz)
DMA_SLOT_SAMPS  equ 250

; Virtual channel offsets (32 bytes per channel, 4 channels = 128 bytes)
VCH_PTR         equ 0                   ; .l sample base (0=inactive)
VCH_POS_INT     equ 4                   ; .w integer byte offset
VCH_POS_FRAC    equ 6                   ; .w fractional offset (0..65535)
VCH_LEN         equ 8                   ; .w length in bytes
VCH_REP_ST      equ 10                  ; .w repeat start offset
VCH_REP_LEN     equ 12                  ; .w repeat length (<=2 = one-shot)
VCH_STEP_INT    equ 14                  ; .w step integer
VCH_STEP_FRAC   equ 16                  ; .w step fraction
VCH_PER         equ 18                  ; .w current Amiga period
VCH_BASE_PER    equ 20                  ; .w base note period (arp/vib)
VCH_VOL         equ 22                  ; .w volume (0..64)
VCH_SAMP        equ 24                  ; .w sample index (0..30)
VCH_FX          equ 26                  ; .b effect (0..15)
VCH_FXP         equ 27                  ; .b effect param
VCH_VIB_POS     equ 28                  ; .b vibrato phase (0..63)
VCH_VIB_MEM     equ 29                  ; .b vibrato param memory
VCH_ACTIVE      equ 30                  ; .b 1=playing, 0=silent
VCH_PAD         equ 31
VCH_SIZE        equ 32

; MOD runtime state
dma_busy:           dc.b    0
dma_f10_prev:       dc.b    0
dma_f9_prev:        dc.b    0
mpm_use_arc:        dc.b    1           ; 0=PROFY.MOD (Amiga), 1=ARCPROF.MOD (Archimedes default)
dma_cur_track:      dc.b    10          ; logical track 0..10 (10=silence)
dma_playing:        dc.b    0
dma_is_title:       dc.b    0
dma_sfx_was_prio:   dc.b    0
dma_sfx_from_prio:  dc.b    0
dma_pad_arc:        dc.b    0
dma_sfx_lock:       dc.w    0
mpm_mod_arc:        dc.l    0
mpm_mod_arc_sz:     dc.l    0
dma_wr_slot:        dc.w    2
dma_speed:          dc.w    6
dma_tick:           dc.w    0
dma_ord:            dc.w    0
dma_row:            dc.w    0
dma_song_len:       dc.w    0
dma_break_flag:     dc.w    0
dma_break_ord:      dc.w    0
dma_active_mod:     dc.l    0
dma_pat_base:       dc.l    0
dma_orders_ptr:     dc.l    0
dma_sinfo_tbl:      ds.b    31*10       ; cached ptr.l, len.w, rep_st.w, rep_len.w (wait: 12 B)
dma_sinfo_pad:      ds.b    31*2        ; total 31*12 = 372 B
dma_sfx_sinfo_tbl:  ds.b    31*12       ; permanent SFX sample table from PROFY.MOD (372 B)
dma_vch:            ds.b    4*VCH_SIZE
dma_def_vol:        ds.b    32          ; default volume per sample (0..64)

; Bus-error-safe Microwire send (d0.w = 11-bit LMC1992 command)
mpm_mw_send:
        move.w  #2000,d1
.mw1:   tst.w   MW_DATA.l
        beq.s   .mwgo
        dbra    d1,.mw1
        rts
.mwgo:  move.w  #$07ff,MW_MASK.l
        move.w  d0,MW_DATA.l
        move.w  #2000,d1
.mw2:   tst.w   MW_DATA.l
        beq.s   .mwok
        dbra    d1,.mw2
.mwok:  rts

; Initialize STE DMA hardware, volume table, LMC1992, and continuous ring
mpm_dma_init:
        movem.l d0-d7/a0-a4,-(a7)
        move.w  mpm_has_dma(pc),d0
        beq.w   .di_exit
        move.l  mpm_dma_ring(pc),d0
        beq.w   .di_exit
        move.l  mpm_vol_tbl(pc),d0
        beq.w   .di_exit
        move.l  mpm_mod_game(pc),d0
        beq.w   .di_exit

        ; Enter supervisor briefly for hardware probe & init
        clr.l   -(a7)
        move.w  #$20,-(a7)
        trap    #1
        addq.l  #6,a7
        move.l  d0,d7

        move.w  sr,-(a7)
        ori.w   #$0700,sr

        ; Bus-error-safe probe of DMA_CTRL
        movea.l $8.w,a2
        movea.l a7,a3
        moveq   #0,d3
        lea     .no_dma(pc),a0
        move.l  a0,$8.w
        tst.b   DMA_CTRL.l
        moveq   #1,d3
.no_dma:
        movea.l a3,a7
        move.l  a2,$8.w
        tst.w   d3
        beq.w   .di_restore

        ; Build 16 x 256 signed volume table: ((s8)s * lvl * 3) >> 7 (max 45/ch)
        movea.l mpm_vol_tbl(pc),a0
        moveq   #0,d1
.vt_l:  moveq   #0,d2
.vt_s:  move.b  d2,d0
        ext.w   d0
        muls.w  d1,d0
        move.w  d0,d4
        add.w   d0,d0
        add.w   d4,d0
        asr.w   #7,d0
        move.b  d0,(a0)+
        addq.w  #1,d2
        cmp.w   #256,d2
        blt.s   .vt_s
        addq.w  #1,d1
        cmp.w   #16,d1
        blt.s   .vt_l

        ; Zero DMA ring & virtual channels
        movea.l mpm_dma_ring(pc),a0
        move.w  #(DMA_RING_BYTES/4)-1,d0
.zr:    clr.l   (a0)+
        dbra    d0,.zr
        lea     dma_vch(pc),a0
        moveq   #(4*VCH_SIZE/4)-1,d0
.zv:    clr.l   (a0)+
        dbra    d0,.zv

        ; Bus-error-safe LMC1992 Microwire init (0 dB master/L/R, flat EQ, mix YM+DMA)
        movea.l $8.w,a2
        movea.l a7,a3
        lea     .no_mw(pc),a0
        move.l  a0,$8.w
        lea     .mw_tbl(pc),a4
        moveq   #5,d2
.mwlp:  move.w  (a4)+,d0
        bsr.w   mpm_mw_send
        dbra    d2,.mwlp
.no_mw: movea.l a3,a7
        move.l  a2,$8.w
        bra.s   .mw_done
.mw_tbl:
        dc.w    $04e8,$0554,$0514,$0486,$0446,$0401
.mw_done:

        ; Bus-error-safe Falcon 030 DMA sound crossbar init (replaces FPATCH.PRG)
        movea.l $8.w,a2
        movea.l a7,a3
        lea     .no_xbar(pc),a0
        move.l  a0,$8.w
        tst.w   $ffff8930.w
        move.w  #$0001,$ffff8930.w      ; DMA playback -> DAC, no handshake
        clr.w   $ffff8932.w
        clr.w   $ffff8934.w
        clr.b   $ffff8936.w
        move.b  #$03,$ffff8937.w        ; DAC src = adder/matrix
        clr.w   $ffff893a.w
        clr.b   $ffff8920.w             ; track 0 / mono-compatible prescale
.no_xbar:
        movea.l a3,a7
        move.l  a2,$8.w

        ; Start continuous 12,517 Hz MONO signed 8-bit DMA ring (HI->MID->LO!)
        ; Hardware mirrors the full 4-ch mix equally to both Left and Right outputs.
        clr.b   DMA_CTRL.l
        move.b  #$81,DMA_MODE.l
        move.l  mpm_dma_ring(pc),d0
        move.l  d0,d1
        swap    d1
        move.b  d1,DMA_START_HI.l
        move.l  d0,d1
        lsr.w   #8,d1
        move.b  d1,DMA_START_MID.l
        move.b  d0,DMA_START_LO.l
        add.l   #DMA_RING_BYTES,d0
        move.l  d0,d1
        swap    d1
        move.b  d1,DMA_END_HI.l
        move.l  d0,d1
        lsr.w   #8,d1
        move.b  d1,DMA_END_MID.l
        move.b  d0,DMA_END_LO.l
        move.b  #$03,DMA_CTRL.l

        lea     dma_wr_slot(pc),a0
        move.w  #2,(a0)
        lea     mpm_dma_enabled(pc),a0
        move.w  #1,(a0)
        lea     mpm_audio_mode(pc),a0
        clr.w   (a0)                    ; default mode 0 = DMA MOD + DMA SFX

        ; Surface F9/F10 controls on animated title cards ONLY when DMA audio is active
        ; Patches MAD MUSIC BY ($7d29) + all 4 language PRESS FIRE cards (EN/FR/IT/DE)
        movea.l cfg_prof0_base(pc),a0
        lea     .card_offs_tbl(pc),a3
        moveq   #4,d1
.pt_card_lp:
        movea.l a0,a2
        adda.w  (a3)+,a2
        lea     title_audio_card_str(pc),a1
        moveq   #19,d0
.pt_card:
        move.b  (a1)+,(a2)+
        dbra    d0,.pt_card
        dbra    d1,.pt_card_lp
        bra.s   .pt_card_done
        even
.card_offs_tbl:
        dc.w    $7d29,$7db3,$7df8,$7e3d,$7e82
.pt_card_done:

        ; Populate permanent SFX sample table once from PROFY.MOD so ARCPROF.MOD
        ; can be music-only (84 KB) while all 15 SFX stay 100% identical!
        movea.l mpm_mod_game(pc),a0
        bsr.w   mpm_parse_mod
        lea     dma_sinfo_tbl(pc),a0
        lea     dma_sfx_sinfo_tbl(pc),a1
        moveq   #(31*3)-1,d0
.cp_sfx:
        move.l  (a0)+,(a1)+
        dbra    d0,.cp_sfx

.di_restore:
        move.w  (a7)+,sr
        move.l  d7,-(a7)
        move.w  #$20,-(a7)
        trap    #1
        addq.l  #6,a7
.di_exit:
        movem.l (a7)+,d0-d7/a0-a4
        rts

; Parse MOD header at a0 -> fills dma_sinfo_tbl, dma_def_vol, dma_orders_ptr, dma_pat_base, dma_song_len
mpm_parse_mod:
        movem.l d0-d7/a0-a4,-(a7)
        lea     dma_active_mod(pc),a1
        move.l  a0,(a1)
        moveq   #0,d0
        move.b  950(a0),d0
        lea     dma_song_len(pc),a1
        move.w  d0,(a1)
        lea     952(a0),a2
        lea     dma_orders_ptr(pc),a1
        move.l  a2,(a1)
        ; Find max pattern index across orders 0..127
        moveq   #0,d1
        moveq   #127,d7
.mxp:   moveq   #0,d2
        move.b  (a2)+,d2
        cmp.w   d1,d2
        bls.s   .mxn
        move.w  d2,d1
.mxn:   dbra    d7,.mxp
        addq.w  #1,d1                   ; num_patterns
        lea     1084(a0),a3             ; pattern data base
        lea     dma_pat_base(pc),a1
        move.l  a3,(a1)
        mulu.w  #1024,d1
        adda.l  d1,a3                   ; a3 = sample data base

        ; Build 31 sample info entries (12 B each: ptr.l, len.w, rep_st.w, rep_len.w)
        lea     20(a0),a2               ; sample headers in MOD
        lea     dma_sinfo_tbl(pc),a4
        lea     dma_def_vol(pc),a1
        moveq   #30,d7
.si_lp:
        moveq   #0,d0
        move.w  22(a2),d0               ; len in words
        add.l   d0,d0                   ; len in bytes
        move.l  a3,(a4)+                ; ptr.l
        move.w  d0,(a4)+                ; len.w
        move.w  26(a2),d2
        add.w   d2,d2
        move.w  d2,(a4)+                ; rep_st.w
        move.w  28(a2),d2
        add.w   d2,d2                   ; rep_len in bytes
        ; Clamp rep_len so rep_st + rep_len <= len (e.g. PROFY.MOD S08 rmb8 has len=8, rep_len=44)
        cmp.w   #2,d2
        bls.s   .si_rep_ok
        move.w  -2(a4),d3               ; rep_st
        cmp.w   d0,d3
        bhs.s   .si_rep_zero
        move.w  d0,d4
        sub.w   d3,d4                   ; max_rep = len - rep_st
        cmp.w   d4,d2
        bls.s   .si_rep_ok
        move.w  d4,d2
        bra.s   .si_rep_ok
.si_rep_zero:
        moveq   #0,d2
.si_rep_ok:
        move.w  d2,(a4)+                ; rep_len.w
        clr.w   (a4)+                   ; pad to 12 bytes/entry!
        move.b  25(a2),(a1)+            ; default volume (0..64)
        adda.l  d0,a3
        lea     30(a2),a2
        dbra    d7,.si_lp
        movem.l (a7)+,d0-d7/a0-a4
        rts

; Helper: silence YM2149 ch A/B/C while preserving PSG Port A bits 6-7
mpm_mute_ym:
        move.w  d0,-(a7)
        move.b  #7,$ffff8800.l
        move.b  $ffff8800.l,d0
        ori.b   #$3f,d0
        move.b  #7,$ffff8800.l
        move.b  d0,$ffff8802.l
        move.b  #8,$ffff8800.l
        clr.b   $ffff8802.l
        move.b  #9,$ffff8800.l
        clr.b   $ffff8802.l
        move.b  #10,$ffff8800.l
        clr.b   $ffff8802.l
        move.w  (a7)+,d0
        rts

; Compute 16.16 resampler step from Amiga period d0.w -> d1.w=int, d2.w=frac
mpm_per_to_step:
        move.l  d3,-(a7)
        move.l  d4,-(a7)
        cmp.w   #113,d0
        bhs.s   .ps_ok
        move.w  #113,d0
.ps_ok:
        move.l  #$011b5dc0,d3           ; (3546895 / 12517) * 65536
        move.w  d3,d4                   ; d4.w = $5dc0
        clr.w   d3
        swap    d3                      ; d3.l = $0000011b (prevents divu overflow!)
        divu.w  d0,d3
        move.w  d3,d1                   ; step_int
        move.w  d4,d3                   ; (rem_hi << 16) | $5dc0
        divu.w  d0,d3
        move.w  d3,d2                   ; step_frac
        move.l  (a7)+,d4
        move.l  (a7)+,d3
        rts

; ============================================================================
; Audio Tick Hook (replaces rel 0x6e58: movem.l + lea $ff8800)
; Handles F10 mode cycling, STE DMA servicing, and YM2149 gating/muting.
; ============================================================================
mpm_audio_tick_hook:
        movem.l d0-d7/a0-a6,-(a7)

        ; Decrement Amiga-exact 20-tick force-SFX priority lock once per VBL
        lea     dma_sfx_lock(pc),a0
        tst.w   (a0)
        beq.s   .sl_ok
        subq.w  #1,(a0)
.sl_ok:
        ; Decrement HUD audio-toast auto-restore timer once per VBL
        lea     mpm_hud_toast_cnt(pc),a0
        tst.w   (a0)
        beq.s   .ht_ok
        subq.w  #1,(a0)
        bne.s   .ht_ok
        move.l  mpm_scroll_a6(pc),d0
        beq.s   .ht_ok
        movea.l d0,a1
        clr.l   $102(a1)                ; force PROF0 to redraw current room name!
.ht_ok:
        ; Edge-detect F10 (scancode $44 in IKBD table at prof0_base + $01ae)
        move.w  mpm_dma_enabled(pc),d0
        beq.w   .at_ym_only
        movea.l cfg_prof0_base(pc),a0
        tst.b   $01ae+$44(a0)
        beq.s   .f10_up
        move.b  dma_f10_prev(pc),d0
        bne.s   .f10_done
        lea     dma_f10_prev(pc),a1
        st.b    (a1)
        ; Cycle audio mode: 0 (DMA MOD+SFX) -> 1 (YM+DMA SFX) -> 2 (YM orig) -> 0
        lea     mpm_audio_mode(pc),a1
        move.w  (a1),d0
        addq.w  #1,d0
        cmp.w   #3,d0
        blo.s   .m_ok
        moveq   #0,d0
.m_ok:  move.w  d0,(a1)
        bne.s   .f10_not0
        bsr.w   mpm_mute_ym
        bra.s   .f10_toast
.f10_not0:
        ; Stopping DMA music channels (ch 0..2) when switching to mode 1 or 2
        lea     dma_vch(pc),a2
        clr.b   VCH_ACTIVE(a2)
        clr.b   VCH_ACTIVE+VCH_SIZE(a2)
        clr.b   VCH_ACTIVE+2*VCH_SIZE(a2)
        cmp.w   #2,d0
        bne.s   .f10_toast
        clr.b   VCH_ACTIVE+3*VCH_SIZE(a2)
.f10_toast:
        bsr.w   mpm_show_audio_toast
        bra.s   .f10_done
.f10_up:
        lea     dma_f10_prev(pc),a1
        clr.b   (a1)
.f10_done:

        ; Edge-detect F9 (scancode $43): live toggle Amiga PROFY.MOD <-> Archimedes ARCPROF.MOD
        move.l  mpm_mod_arc(pc),d0
        beq.s   .f9_done
        movea.l cfg_prof0_base(pc),a0
        tst.b   $01ae+$43(a0)
        beq.s   .f9_up
        move.b  dma_f9_prev(pc),d0
        bne.s   .f9_done
        lea     dma_f9_prev(pc),a1
        st.b    (a1)
        lea     mpm_use_arc(pc),a1
        eori.b  #1,(a1)
        ; Switch immediately if in-game (not on Title screen)
        move.b  dma_is_title(pc),d0
        bne.s   .f9_done
        move.w  mpm_audio_mode(pc),d0
        beq.s   .f9_switch
        lea     mpm_audio_mode(pc),a1
        clr.w   (a1)
        bsr.w   mpm_mute_ym
.f9_switch:
        moveq   #0,d0
        move.b  dma_cur_track(pc),d0
        bsr.w   mpm_start_game_track
        bsr.w   mpm_show_audio_toast
        bra.s   .f9_done
.f9_up:
        lea     dma_f9_prev(pc),a1
        clr.b   (a1)
.f9_done:

        move.w  mpm_audio_mode(pc),d0
        cmp.w   #2,d0
        beq.s   .at_ym_only
        bsr.w   mpm_dma_service
        move.w  mpm_audio_mode(pc),d0
        bne.s   .at_ym_only
        bsr.w   mpm_mute_ym
        movem.l (a7)+,d0-d7/a0-a6
        rts

.at_ym_only:
        movem.l (a7)+,d0-d7/a0-a6
        movem.l d0-d7/a0-a6,-(a7)
        lea     $ff8800.l,a5
        movea.l cfg_prof0_base(pc),a0
        adda.l  #$6e62,a0
        jmp     (a0)

; ============================================================================
; Music Start Hook (replaces rel 0x7440: move.w #$7f,$17a0e.l)
; Detects title screen via caller return address (0x767e), otherwise PROFY.MOD!
; ============================================================================
mpm_music_start_hook:
        movem.l d0-d2/a0-a2,-(a7)
        move.w  mpm_dma_enabled(pc),d0
        beq.w   .ms_orig
        ; Save previous dma_is_title so Title->Door Hub transition clears ch3 drone!
        move.b  dma_is_title(pc),d2
        ; Check if caller is title screen ($767a -> return addr $767e)
        movea.l cfg_prof0_base(pc),a1
        move.l  24(a7),d0               ; caller PC (6 regs * 4 = 24)
        sub.l   a1,d0
        cmp.l   #$767e,d0
        bne.s   .ms_not_title
        ; Title screen: play MPTITLE.MOD (ch 0..3) if loaded, else PROFY.MOD ord 0
        move.l  mpm_mod_title(pc),d1
        beq.s   .ms_game_ord0
        movea.l d1,a0
        bsr.w   mpm_parse_mod
        lea     dma_is_title(pc),a2
        st.b    (a2)
        moveq   #0,d0
        bra.w   .ms_start
.ms_game_ord0:
        movea.l mpm_mod_game(pc),a0
        bsr.w   mpm_parse_mod
        lea     dma_is_title(pc),a2
        clr.b   (a2)
        moveq   #0,d0
        bra.w   .ms_start
.ms_not_title:
        move.l  mpm_mod_game(pc),d1
        beq.w   .ms_orig
        lea     dma_is_title(pc),a2
        clr.b   (a2)
        ; Check if caller is room-clear fanfare ($9a72 -> return addr $9a76) -> track 2
        cmp.l   #$9a76,d0
        bne.s   .ms_game_tbl
        moveq   #2,d0
        bra.s   .ms_game_go
.ms_game_tbl:
        ; Map ST track byte ($766b = rel $17a8b - $10420) -> logical track 0..10
        moveq   #0,d0
        move.b  $766b(a1),d0
        beq.s   .mt_10                  ; $00 -> Silence (Door Hub, Music Off, Reset!)
        cmp.b   #$01,d0
        beq.s   .mt_0                   ; Lab 0 / Main theme
        cmp.b   #$08,d0
        beq.s   .mt_1                   ; Lab 1 theme
        cmp.b   #$0e,d0
        beq.s   .mt_3                   ; Danger / Alarm
        cmp.b   #$10,d0
        beq.s   .mt_5                   ; Lab 2 theme
        cmp.b   #$16,d0
        beq.s   .mt_8                   ; Lab 3 theme
        cmp.b   #$1e,d0
        beq.s   .mt_6                   ; Death / Game Over
        cmp.b   #$1f,d0
        beq.s   .mt_4                   ; Lab 4 theme
        cmp.b   #$26,d0
        beq.s   .mt_9                   ; Bonus / Win
        cmp.b   #$28,d0
        beq.s   .mt_7                   ; Congrats / High Score
.mt_0:  moveq   #0,d0
        bra.s   .ms_game_go
.mt_1:  moveq   #1,d0
        bra.s   .ms_game_go
.mt_3:  moveq   #3,d0
        bra.s   .ms_game_go
.mt_4:  moveq   #4,d0
        bra.s   .ms_game_go
.mt_5:  moveq   #5,d0
        bra.s   .ms_game_go
.mt_6:  moveq   #6,d0
        bra.s   .ms_game_go
.mt_7:  moveq   #7,d0
        bra.s   .ms_game_go
.mt_8:  moveq   #8,d0
        bra.s   .ms_game_go
.mt_9:  moveq   #9,d0
        bra.s   .ms_game_go
.mt_10: moveq   #10,d0
.ms_game_go:
        lea     dma_cur_track(pc),a2
        move.b  d0,(a2)
        bsr.s   mpm_start_game_track
        tst.b   d2
        beq.s   .ms_orig
        lea     dma_vch(pc),a2
        clr.b   VCH_ACTIVE+3*VCH_SIZE(a2)
        lea     dma_sfx_lock(pc),a2
        clr.w   (a2)
        lea     dma_sfx_was_prio(pc),a2
        clr.b   (a2)
        bra.s   .ms_orig
.ms_start:
        lea     dma_ord(pc),a2
        move.w  d0,(a2)
        lea     dma_row(pc),a2
        clr.w   (a2)
        lea     dma_tick(pc),a2
        clr.w   (a2)
        lea     dma_speed(pc),a2
        move.w  #6,(a2)
        lea     dma_break_flag(pc),a2
        clr.w   (a2)
        lea     dma_vch(pc),a2
        clr.b   VCH_ACTIVE(a2)
        clr.b   VCH_ACTIVE+VCH_SIZE(a2)
        clr.b   VCH_ACTIVE+2*VCH_SIZE(a2)
        or.b    dma_is_title(pc),d2
        beq.s   .ms_keep_sfx
        clr.b   VCH_ACTIVE+3*VCH_SIZE(a2)
        lea     dma_sfx_lock(pc),a2
        clr.w   (a2)
        lea     dma_sfx_was_prio(pc),a2
        clr.b   (a2)
.ms_keep_sfx:
        lea     dma_playing(pc),a2
        st.b    (a2)
.ms_orig:
        movem.l (a7)+,d0-d2/a0-a2
        movea.l cfg_prof0_base(pc),a0
        move.w  #$7f,$75ee(a0)          ; orig $17a0e
        adda.l  #$7448,a0
        jmp     (a0)

; Start logical game track d0.w (0..10) using active MOD (PROFY.MOD or ARCPROF.MOD)
; Preserves ch3 SFX channel!
mpm_start_game_track:
        movem.l d0-d2/a0-a2,-(a7)
        cmp.w   #10,d0
        bls.s   .sg_ok
        moveq   #0,d0
.sg_ok:
        move.w  d0,d1
        lea     pro_ord_tbl(pc),a1
        movea.l mpm_mod_game(pc),a0
        move.b  mpm_use_arc(pc),d2
        beq.s   .sg_mod
        move.l  mpm_mod_arc(pc),d2
        beq.s   .sg_mod
        movea.l d2,a0
        lea     arc_ord_tbl(pc),a1
.sg_mod:
        move.l  a0,d2
        beq.s   .sg_rts
        bsr.w   mpm_parse_mod
        moveq   #0,d0
        move.b  0(a1,d1.w),d0
        lea     dma_ord(pc),a2
        move.w  d0,(a2)
        lea     dma_row(pc),a2
        clr.w   (a2)
        lea     dma_tick(pc),a2
        clr.w   (a2)
        lea     dma_speed(pc),a2
        move.w  #6,(a2)
        lea     dma_break_flag(pc),a2
        clr.w   (a2)
        lea     dma_vch(pc),a2
        clr.b   VCH_ACTIVE(a2)
        clr.b   VCH_ACTIVE+VCH_SIZE(a2)
        clr.b   VCH_ACTIVE+2*VCH_SIZE(a2)
        lea     dma_playing(pc),a2
        st.b    (a2)
.sg_rts:
        movem.l (a7)+,d0-d2/a0-a2
        rts

; Subsong order tables (indexed by logical track 0..10):
;  0=Lab0, 1=Lab1, 2=RoomClear, 3=Danger, 4=Lab4, 5=Lab2, 6=Death, 7=Congrats, 8=Lab3, 9=Bonus, 10=Silence
pro_ord_tbl:
        dc.b    $00,$05,$0b,$0c,$0e,$15,$1b,$1c,$1d,$24,$26,0
arc_ord_tbl:
        dc.b    $00,$06,$05,$0c,$1c,$0e,$1b,$23,$15,$24,$26,0
        even

; ============================================================================
; Music Stop Hook (replaces rel 0x74a8: lea $ff8800.l,a5)
; ============================================================================
mpm_music_stop_hook:
        lea     dma_playing(pc),a5
        clr.b   (a5)
        lea     dma_vch(pc),a5
        clr.b   VCH_ACTIVE(a5)
        clr.b   VCH_ACTIVE+VCH_SIZE(a5)
        clr.b   VCH_ACTIVE+2*VCH_SIZE(a5)
        clr.b   VCH_ACTIVE+3*VCH_SIZE(a5)
        lea     $ff8800.l,a5
        movea.l cfg_prof0_base(pc),a0
        adda.l  #$74ae,a0
        jmp     (a0)

; ============================================================================
; SFX Priority Gate Hook (replaces rel 0x6f92: tst.w $17a0c.l)
; Matches Amiga 0xb152a..0xb154e: suppressed for 20 ticks after any force SFX.
; ============================================================================
mpm_sfx_prio_hook:
        movem.l d0-d4/a0-a2,-(a7)
        lea     dma_sfx_from_prio(pc),a0
        st.b    (a0)
        move.w  mpm_dma_enabled(pc),d2
        beq.w   mpm_sf_prio_orig
        move.w  mpm_audio_mode(pc),d2
        cmp.w   #2,d2
        beq.w   mpm_sf_prio_orig
        move.b  dma_is_title(pc),d2
        bne.w   mpm_sf_prio_orig
        ; Amiga priority gate: if last SFX wasn't prio AND lock timer > 0, drop it!
        move.b  dma_sfx_was_prio(pc),d2
        bne.s   .sp_allow
        move.w  dma_sfx_lock(pc),d2
        bne.w   mpm_sf_done_no_ym
.sp_allow:
        lea     dma_sfx_was_prio(pc),a0
        st.b    (a0)
        bra.s   mpm_sf_common

; ============================================================================
; SFX Force Trigger Hook (replaces rel 0x6f9e: move.l a1,-(a7); move.w d0,$17a0c.l)
; Maps ST SFX ID (d1.w) -> exact Amiga PROFY.MOD sample & period on DMA ch 3!
; ============================================================================
mpm_sfx_force_hook:
        movem.l d0-d4/a0-a2,-(a7)
        lea     dma_sfx_from_prio(pc),a0
        clr.b   (a0)
        move.w  mpm_dma_enabled(pc),d2
        beq.w   mpm_sf_orig
        move.w  mpm_audio_mode(pc),d2
        cmp.w   #2,d2
        beq.w   mpm_sf_orig
        move.b  dma_is_title(pc),d2
        bne.w   mpm_sf_orig
        ; Force SFX locks out priority SFX for 20 ticks (Amiga 0xb155e)
        lea     dma_sfx_lock(pc),a0
        move.w  #20,(a0)
        lea     dma_sfx_was_prio(pc),a0
        clr.b   (a0)

mpm_sf_common:
        move.l  mpm_mod_game(pc),d2
        beq.w   .sf_end
        ; Look up (sample_0based, note_idx) in 2-byte-per-entry table
        move.w  d1,d2
        cmp.w   #102,d2
        bhs.w   .sf_end
        add.w   d2,d2
        lea     sfx_map_tbl(pc),a0
        moveq   #0,d3
        move.b  0(a0,d2.w),d3           ; sample index 0..30 ($ff = unmapped/skip)
        cmp.b   #$ff,d3
        beq.w   .sf_end
        moveq   #0,d4
        move.b  1(a0,d2.w),d4           ; note index 0..35

        ; Special-case Door Hub caller $8512 with ST SFX $53 -> Amiga am_id 39 (S23 hitenemy @ 856)
        cmp.w   #$53,d1
        bne.s   .sf_no_ov
        move.l  32(a7),d2               ; caller PC (8 regs * 4 = 32)
        sub.l   cfg_prof0_base(pc),d2
        cmp.l   #$8512,d2
        bne.s   .sf_no_ov
        moveq   #22,d3                  ; S23 (0-based 22)
        moveq   #0,d4                   ; note 0 -> period 856
.sf_no_ov:
        lea     dma_sfx_sinfo_tbl(pc),a0
        mulu.w  #12,d3
        adda.w  d3,a0
        move.l  (a0),d0                 ; sample ptr
        beq.s   .sf_end
        lea     dma_vch+3*VCH_SIZE(pc),a1
        move.l  d0,VCH_PTR(a1)
        clr.w   VCH_POS_INT(a1)
        clr.w   VCH_POS_FRAC(a1)
        move.w  4(a0),VCH_LEN(a1)
        clr.w   VCH_REP_ST(a1)
        clr.w   VCH_REP_LEN(a1)         ; one-shot SFX
        ; Exact Amiga ProTracker period from pt_period_tbl[note_idx]
        cmp.w   #35,d4
        bls.s   .sf_n_ok
        moveq   #12,d4
.sf_n_ok:
        add.w   d4,d4
        lea     pt_period_tbl(pc),a2
        move.w  0(a2,d4.w),d0
        move.w  d0,VCH_PER(a1)
        move.w  d0,VCH_BASE_PER(a1)
        bsr.w   mpm_per_to_step
        move.w  d1,VCH_STEP_INT(a1)
        move.w  d2,VCH_STEP_FRAC(a1)
        move.w  #60,VCH_VOL(a1)         ; punchy SFX volume
        move.b  #1,VCH_ACTIVE(a1)
.sf_end:
        move.w  mpm_audio_mode(pc),d2
        beq.s   mpm_sf_done_no_ym
        move.b  dma_sfx_from_prio(pc),d2
        beq.s   mpm_sf_orig
mpm_sf_prio_orig:
        movea.l cfg_prof0_base(pc),a1
        tst.w   $75ec(a1)
        bmi.s   mpm_sf_orig
        bra.s   mpm_sf_done_no_ym
mpm_sf_orig:
        movem.l (a7)+,d0-d4/a0-a2
        move.l  a1,-(a7)
        movea.l cfg_prof0_base(pc),a1
        move.w  d0,$75ec(a1)            ; orig $17a0c
        adda.l  #$6fa6,a1
        jmp     (a1)
mpm_sf_done_no_ym:
        movem.l (a7)+,d0-d4/a0-a2
        rts

; Amiga ProTracker 36-note period table (ADF 0xb1f8a)
pt_period_tbl:
        dc.w    856,808,762,720,678,640,604,570,538,508,480,453
        dc.w    428,404,381,360,339,320,302,285,269,254,240,226
        dc.w    214,202,190,180,170,160,151,143,135,127,120,113

; Exact ST SFX ID (0..101) -> (PROFY.MOD sample 0-based, note_idx 0..35); $ff=unmapped
sfx_map_tbl:
        dc.b $ff, 0,  24, 0,  13,12,  12,12,  24,12,  14,12,  25,12,  15,18 ; 00..07
        dc.b  17,12, $ff, 0, $ff, 0,  20,24,  18,12,  25, 0,  20,12,  15, 0 ; 08..0F
        dc.b  21, 0,  13, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0 ; 10..17
        dc.b $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0,  19,24,  19,17,  21,24 ; 18..1F
        dc.b  16,24,  20,30,   8,24,  16,12,  12, 8,  18,24, $ff, 0, $ff, 0 ; 20..27
        dc.b $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0,  13,29,  14, 0,  10,24 ; 28..2F
        dc.b  22,12, $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0 ; 30..37
        dc.b $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0 ; 38..3F
        dc.b $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0 ; 40..47
        dc.b $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0,  26,12,  23,12,  26, 8 ; 48..4F
        dc.b  23,17,  22, 0,  21,12,  23, 0,  26,17,  18,24, $ff, 0, $ff, 0 ; 50..57
        dc.b $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0 ; 58..5F
        dc.b $ff, 0, $ff, 0, $ff, 0, $ff, 0, $ff, 0,  20, 0                 ; 60..65
        even

; ============================================================================
; Cursor-Tracked STE DMA Ring Service (4 x 500 B slots = 2,000 B)
; Runs at IPL 4 so Timer B (IPL 6) preempts cleanly with ZERO HUD jitter!
; ============================================================================
mpm_dma_service:
        lea     dma_busy(pc),a0
        tas.b   (a0)
        bne.w   .ds_rts
        move.w  sr,-(a7)
        move.w  #$2400,sr               ; IPL 4: Timer B (IPL 6) preempts!
        movem.l d0-d7/a0-a6,-(a7)

        ; Atomic read of live 24-bit DMA playback cursor
.rdc:   moveq   #0,d0
        move.b  DMA_CNT_HI.l,d0
        move.b  DMA_CNT_MID.l,d1
        move.b  DMA_CNT_LO.l,d2
        cmp.b   DMA_CNT_MID.l,d1
        bne.s   .rdc
        cmp.b   DMA_CNT_HI.l,d0
        bne.s   .rdc
        lsl.l   #8,d0
        move.b  d1,d0
        lsl.l   #8,d0
        move.b  d2,d0

        movea.l mpm_dma_ring(pc),a5
        sub.l   a5,d0
        bmi.s   .rd0
        cmp.l   #DMA_RING_BYTES,d0
        blt.s   .rdok
.rd0:   moveq   #0,d0
.rdok:  move.w  dma_wr_slot(pc),d1
        mulu.w  #DMA_SLOT_BYTES,d1
        sub.w   d1,d0
        bpl.s   .dfok
        addi.w  #DMA_RING_BYTES,d0
.dfok:  moveq   #1,d6                   ; max 2 slots per VBL
.sllp:  cmp.w   #DMA_SLOT_BYTES,d0
        blt.s   .ds_done
        subi.w  #DMA_SLOT_BYTES,d0
        move.w  d0,-(a7)
        move.w  d6,-(a7)

        move.w  dma_wr_slot(pc),d1
        mulu.w  #DMA_SLOT_BYTES,d1
        lea     0(a5,d1.w),a4           ; slot start (500 B)

        bsr.w   mpm_pt_tick             ; 1 exact 50 Hz ProTracker tick
        bsr.w   mpm_mix_slot            ; mix 4 channels -> 250 stereo frames into a4

        lea     dma_wr_slot(pc),a0
        move.w  (a0),d1
        addq.w  #1,d1
        andi.w  #3,d1
        move.w  d1,(a0)

        move.w  (a7)+,d6
        move.w  (a7)+,d0
        dbra    d6,.sllp

.ds_done:
        movem.l (a7)+,d0-d7/a0-a6
        move.w  (a7)+,sr
        lea     dma_busy(pc),a0
        clr.b   (a0)
.ds_rts:
        rts

; ============================================================================
; ProTracker Sequencer Tick (effects: 0, 1, 4, A, B, C, D, F)
; ============================================================================
mpm_pt_tick:
        move.b  dma_playing(pc),d0
        beq.w   .pt_done
        move.w  mpm_audio_mode(pc),d0
        bne.w   .pt_done
        move.l  dma_active_mod(pc),d0
        beq.w   .pt_done

        move.w  dma_tick(pc),d0
        beq.s   .pt_row
        ; Effect ticks (tick 1..speed-1)
        addq.w  #1,d0
        cmp.w   dma_speed(pc),d0
        blo.s   .pt_tk_ok
        moveq   #0,d0
.pt_tk_ok:
        lea     dma_tick(pc),a0
        move.w  d0,(a0)
        bsr.w   mpm_pt_fx_tick
        rts

.pt_row:
        moveq   #1,d0
        cmp.w   dma_speed(pc),d0
        blo.s   .pt_st1
        moveq   #0,d0
.pt_st1:
        lea     dma_tick(pc),a0
        move.w  d0,(a0)

        movea.l dma_orders_ptr(pc),a0
        move.w  dma_ord(pc),d0
        moveq   #0,d1
        move.b  0(a0,d0.w),d1           ; pattern index
        mulu.w  #1024,d1
        movea.l dma_pat_base(pc),a3
        adda.l  d1,a3
        move.w  dma_row(pc),d0
        lsl.w   #4,d0                   ; row * 16 bytes
        adda.w  d0,a3

        lea     dma_break_flag(pc),a0
        clr.w   (a0)

        ; Process 4 channels (or 3 for PROFY.MOD so ch3 stays dedicated to SFX!)
        moveq   #2,d7
        move.b  dma_is_title(pc),d0
        beq.s   .pt_ch_cnt
        moveq   #3,d7
.pt_ch_cnt:
        lea     dma_vch(pc),a1
.pt_ch:
        moveq   #0,d0
        move.b  (a3),d0
        move.w  d0,d1
        andi.w  #$f0,d1
        moveq   #0,d2
        move.b  2(a3),d2
        move.w  d2,d3
        lsr.w   #4,d3
        or.w    d3,d1                   ; d1 = sample (1..31, 0=none)
        andi.w  #$0f,d0
        lsl.w   #8,d0
        move.b  1(a3),d0                ; d0 = period (0=none)
        andi.w  #$0f,d2                 ; d2 = fx
        moveq   #0,d3
        move.b  3(a3),d3                ; d3 = fx_param
        addq.l  #4,a3

        move.b  d2,VCH_FX(a1)
        move.b  d3,VCH_FXP(a1)

        tst.w   d1
        beq.s   .pt_no_samp
        subq.w  #1,d1
        move.w  d1,VCH_SAMP(a1)
        lea     dma_def_vol(pc),a0
        moveq   #0,d4
        move.b  0(a0,d1.w),d4
        move.w  d4,VCH_VOL(a1)
.pt_no_samp:
        tst.w   d0
        beq.s   .pt_no_note
        move.w  d0,VCH_PER(a1)
        move.w  d0,VCH_BASE_PER(a1)
        clr.b   VCH_VIB_POS(a1)
        move.w  VCH_SAMP(a1),d4
        mulu.w  #12,d4
        lea     dma_sinfo_tbl(pc),a0
        adda.w  d4,a0
        move.l  (a0),VCH_PTR(a1)
        move.w  4(a0),VCH_LEN(a1)
        move.w  6(a0),VCH_REP_ST(a1)
        move.w  8(a0),VCH_REP_LEN(a1)
        clr.w   VCH_POS_INT(a1)
        clr.w   VCH_POS_FRAC(a1)
        bsr.w   mpm_per_to_step
        move.w  d1,VCH_STEP_INT(a1)
        move.w  d2,VCH_STEP_FRAC(a1)
        move.b  #1,VCH_ACTIVE(a1)
        bra.s   .pt_fx0
.pt_no_note:
        ; If no new note and no arpeggio/vibrato, restore base period cleanly
        tst.b   VCH_ACTIVE(a1)
        beq.s   .pt_fx0
        tst.w   d2
        bne.s   .pt_fx0
        tst.w   d3
        bne.s   .pt_fx0
        move.w  VCH_BASE_PER(a1),d0
        beq.s   .pt_fx0
        cmp.w   VCH_PER(a1),d0
        beq.s   .pt_fx0
        move.w  d0,VCH_PER(a1)
        bsr.w   mpm_per_to_step
        move.w  d1,VCH_STEP_INT(a1)
        move.w  d2,VCH_STEP_FRAC(a1)
.pt_fx0:
        ; Row-0 effects: B (pos jump), C (set vol), D (break), F (set speed)
        moveq   #0,d2
        move.b  VCH_FX(a1),d2
        moveq   #0,d3
        move.b  VCH_FXP(a1),d3
        cmp.w   #$0c,d2
        bne.s   .fx_chk_f
        cmp.w   #64,d3
        bls.s   .vc_ok
        moveq   #64,d3
.vc_ok: move.w  d3,VCH_VOL(a1)
        bra.s   .pt_nx_ch
.fx_chk_f:
        cmp.w   #$0f,d2
        bne.s   .fx_chk_b
        tst.w   d3
        beq.s   .pt_nx_ch
        cmp.w   #32,d3
        bhs.s   .pt_nx_ch
        lea     dma_speed(pc),a0
        move.w  d3,(a0)
        bra.s   .pt_nx_ch
.fx_chk_b:
        cmp.w   #$0b,d2
        bne.s   .fx_chk_d
        lea     dma_break_flag(pc),a0
        move.w  #2,(a0)
        lea     dma_break_ord(pc),a0
        move.w  d3,(a0)
        bra.s   .pt_nx_ch
.fx_chk_d:
        cmp.w   #$0d,d2
        bne.s   .pt_nx_ch
        lea     dma_break_flag(pc),a0
        tst.w   (a0)
        bne.s   .pt_nx_ch
        move.w  #1,(a0)
.pt_nx_ch:
        lea     VCH_SIZE(a1),a1
        dbra    d7,.pt_ch

        ; Advance row / order
        move.w  dma_break_flag(pc),d0
        cmp.w   #2,d0
        beq.s   .adv_jump
        cmp.w   #1,d0
        beq.s   .adv_next_ord
        move.w  dma_row(pc),d0
        addq.w  #1,d0
        cmp.w   #64,d0
        blo.s   .adv_set_row
.adv_next_ord:
        move.w  dma_ord(pc),d0
        addq.w  #1,d0
        cmp.w   dma_song_len(pc),d0
        blo.s   .adv_ord_ok
        moveq   #0,d0
.adv_ord_ok:
        lea     dma_ord(pc),a0
        move.w  d0,(a0)
        moveq   #0,d0
        bra.s   .adv_set_row
.adv_jump:
        move.w  dma_break_ord(pc),d0
        cmp.w   dma_song_len(pc),d0
        blo.s   .aj_ok
        moveq   #0,d0
.aj_ok: lea     dma_ord(pc),a0
        move.w  d0,(a0)
        moveq   #0,d0
.adv_set_row:
        lea     dma_row(pc),a0
        move.w  d0,(a0)
.pt_done:
        rts

; Effect tick handler for ticks 1..speed-1 (0=arp, 1=porta up, 4=vib, A=vol slide)
mpm_pt_fx_tick:
        moveq   #2,d7
        move.b  dma_is_title(pc),d0
        beq.s   .ft_go
        moveq   #3,d7
.ft_go: lea     dma_vch(pc),a1
.ft_ch:
        tst.b   VCH_ACTIVE(a1)
        beq.w   .ft_nx
        moveq   #0,d2
        move.b  VCH_FX(a1),d2
        moveq   #0,d3
        move.b  VCH_FXP(a1),d3
        tst.w   d2                      ; 0xy arpeggio
        bne.s   .ft_chka
        tst.w   d3
        beq.w   .ft_nx
        move.w  dma_tick(pc),d4
        ext.l   d4
        divu.w  #3,d4
        swap    d4                      ; d4 = tick % 3 (0, 1, 2)
        beq.s   .arp_base
        cmp.w   #1,d4
        beq.s   .arp_hi
        andi.w  #$0f,d3                 ; tick 2: y semitones
        bra.s   .arp_find
.arp_hi:
        lsr.w   #4,d3                   ; tick 1: x semitones
        bra.s   .arp_find
.arp_base:
        moveq   #0,d3
.arp_find:
        move.w  VCH_BASE_PER(a1),d0
        beq.w   .ft_nx
        lea     pt_period_tbl(pc),a0
        moveq   #0,d5
.arp_lp:
        cmp.w   0(a0,d5.w),d0
        bhs.s   .arp_hit
        addq.w  #2,d5
        cmp.w   #70,d5
        bls.s   .arp_lp
        moveq   #70,d5
.arp_hit:
        add.w   d3,d3
        add.w   d3,d5
        cmp.w   #70,d5
        bls.s   .arp_ok
        moveq   #70,d5
.arp_ok:
        move.w  0(a0,d5.w),d0
        move.w  d0,VCH_PER(a1)
        bsr.w   mpm_per_to_step
        move.w  d1,VCH_STEP_INT(a1)
        move.w  d2,VCH_STEP_FRAC(a1)
        bra.w   .ft_nx
.ft_chka:
        cmp.w   #$0a,d2                 ; Axy volume slide
        bne.s   .ft_chk1
        move.w  d3,d4
        lsr.w   #4,d4                   ; up
        andi.w  #$0f,d3                 ; down
        move.w  VCH_VOL(a1),d0
        add.w   d4,d0
        sub.w   d3,d0
        bpl.s   .vs_lo
        moveq   #0,d0
.vs_lo: cmp.w   #64,d0
        bls.s   .vs_hi
        moveq   #64,d0
.vs_hi: move.w  d0,VCH_VOL(a1)
        bra.w   .ft_nx
.ft_chk1:
        cmp.w   #$01,d2                 ; 1xx porta up
        bne.s   .ft_chk2
        move.w  VCH_PER(a1),d0
        sub.w   d3,d0
        cmp.w   #113,d0
        bhs.s   .p1_ok
        move.w  #113,d0
.p1_ok: move.w  d0,VCH_PER(a1)
        bsr.w   mpm_per_to_step
        move.w  d1,VCH_STEP_INT(a1)
        move.w  d2,VCH_STEP_FRAC(a1)
        bra.s   .ft_nx
.ft_chk2:
        cmp.w   #$02,d2                 ; 2xx porta down (used by ARCPROF.MOD)
        bne.s   .ft_chk4
        move.w  VCH_PER(a1),d0
        add.w   d3,d0
        cmp.w   #856,d0
        bls.s   .p2_ok
        move.w  #856,d0
.p2_ok: move.w  d0,VCH_PER(a1)
        bsr.w   mpm_per_to_step
        move.w  d1,VCH_STEP_INT(a1)
        move.w  d2,VCH_STEP_FRAC(a1)
        bra.s   .ft_nx
.ft_chk4:
        cmp.w   #$04,d2                 ; 4xy vibrato
        bne.s   .ft_nx
        tst.b   d3
        beq.s   .vb_mem
        move.b  d3,VCH_VIB_MEM(a1)
        bra.s   .vb_go
.vb_mem: move.b VCH_VIB_MEM(a1),d3
.vb_go: move.w  d3,d4
        lsr.w   #4,d4                   ; speed
        andi.w  #$0f,d3                 ; depth
        moveq   #0,d5
        move.b  VCH_VIB_POS(a1),d5
        move.w  d5,d6
        andi.w  #$1f,d6
        lea     pt_sin_tbl(pc),a0
        moveq   #0,d0
        move.b  0(a0,d6.w),d0
        mulu.w  d3,d0
        lsr.w   #7,d0
        btst    #5,d5
        beq.s   .vb_pos
        neg.w   d0
.vb_pos:
        add.w   VCH_BASE_PER(a1),d0
        bsr.w   mpm_per_to_step
        move.w  d1,VCH_STEP_INT(a1)
        move.w  d2,VCH_STEP_FRAC(a1)
        add.b   d4,VCH_VIB_POS(a1)
.ft_nx: lea     VCH_SIZE(a1),a1
        dbra    d7,.ft_ch
        rts

pt_sin_tbl:
        dc.b   0, 24, 49, 74, 97,120,141,161
        dc.b 180,197,212,224,235,244,250,253
        dc.b 255,253,250,244,235,224,212,197
        dc.b 180,161,141,120, 97, 74, 49, 24

; ============================================================================
; Fast 4-Ch Mono Mixer (250 mono samples -> 250 B at a4)
;   All 4 channels mixed together so BOTH Left & Right outputs hear everything!
; ============================================================================
mpm_mix_slot:
        movea.l mpm_vol_tbl(pc),a6
        move.b  dma_is_title(pc),d0
        beq.s   .ms_profy
        ; Title (MPTITLE.MOD): all 4 channels into mono slot, d5=0 (max 30/ch -> 4ch max 120)
        lea     dma_vch(pc),a0
        movea.l a4,a3
        moveq   #0,d5
        bsr.s   mpm_mix_one_write
        lea     dma_vch+1*VCH_SIZE(pc),a0
        movea.l a4,a3
        moveq   #0,d5
        bsr.w   mpm_mix_one_add
        lea     dma_vch+2*VCH_SIZE(pc),a0
        movea.l a4,a3
        moveq   #0,d5
        bsr.w   mpm_mix_one_add
        lea     dma_vch+3*VCH_SIZE(pc),a0
        movea.l a4,a3
        moveq   #0,d5
        bsr.w   mpm_mix_one_add
        rts
.ms_profy:
        ; In-game (PROFY.MOD or ARCPROF.MOD + SFX): all 4 channels into mono slot!
        ; PROFY.MOD ch0..2: d5=1 (max 36/ch); ARCPROF.MOD ch0..2: d5=0 (max 30/ch, louder PCM);
        ; ch3 SFX always punchy (d5=2, max 45/ch).
        moveq   #1,d5
        move.b  mpm_use_arc(pc),d0
        beq.s   .mp_gain_ok
        move.l  mpm_mod_arc(pc),d0
        beq.s   .mp_gain_ok
        moveq   #0,d5
.mp_gain_ok:
        move.w  d5,-(a7)
        lea     dma_vch(pc),a0
        movea.l a4,a3
        bsr.s   mpm_mix_one_write
        lea     dma_vch+1*VCH_SIZE(pc),a0
        movea.l a4,a3
        move.w  (a7),d5
        bsr.w   mpm_mix_one_add
        lea     dma_vch+2*VCH_SIZE(pc),a0
        movea.l a4,a3
        move.w  (a7)+,d5
        bsr.w   mpm_mix_one_add
        lea     dma_vch+3*VCH_SIZE(pc),a0
        movea.l a4,a3
        moveq   #2,d5
        bsr.w   mpm_mix_one_add
        rts

mpm_mix_one_write:
        tst.b   VCH_ACTIVE(a0)
        beq.w   .mw_zero
        move.w  VCH_VOL(a0),d4
        beq.w   .mw_zero
        tst.w   d5
        beq.s   .mw_vtitle
        cmp.w   #1,d5
        beq.s   .mw_vprofy
        ; d5=2: SFX (lvl = min(15, vol >> 2) -> max 45/ch)
        lsr.w   #2,d4
        beq.w   .mw_zero
        cmp.w   #15,d4
        bls.s   .mw_vok
        moveq   #15,d4
        bra.s   .mw_vok
.mw_vtitle:
        addq.w  #3,d4                   ; Title: lvl = min(10, (vol + 3) >> 2) -> max 30/ch
        lsr.w   #2,d4
        cmp.w   #10,d4
        bls.s   .mw_vok
        moveq   #10,d4
        bra.s   .mw_vok
.mw_vprofy:
        addq.w  #1,d4                   ; PROFY: lvl = min(12, (vol + 1) >> 1) -> max 36/ch
        lsr.w   #1,d4
        cmp.w   #12,d4
        bls.s   .mw_vok
        moveq   #12,d4
.mw_vok:
        lsl.w   #8,d4
        lea     0(a6,d4.w),a2           ; vol table row
        movea.l VCH_PTR(a0),a1
        move.w  VCH_POS_INT(a0),d0
        move.w  VCH_POS_FRAC(a0),d1
        move.w  VCH_STEP_INT(a0),d2
        move.w  VCH_STEP_FRAC(a0),d3
        move.w  VCH_LEN(a0),d5
        move.w  VCH_REP_LEN(a0),d6
        ; Branch-free fast path if entire 250-sample slice stays inside [0..len-1]
        moveq   #0,d4
        move.w  d2,d4
        addq.w  #1,d4
        mulu.w  #DMA_SLOT_SAMPS,d4
        moveq   #0,d7
        move.w  d0,d7
        add.l   d7,d4
        moveq   #0,d7
        move.w  d5,d7
        cmp.l   d7,d4
        bhs.s   .mw_slow
        move.w  #(DMA_SLOT_SAMPS/2)-1,d7
        moveq   #0,d4
.mw_fast:
        move.b  0(a1,d0.w),d4
        move.b  0(a2,d4.w),(a3)+
        add.w   d3,d1
        addx.w  d2,d0
        move.b  0(a1,d0.w),d4
        move.b  0(a2,d4.w),(a3)+
        add.w   d3,d1
        addx.w  d2,d0
        dbra    d7,.mw_fast
        move.w  d0,VCH_POS_INT(a0)
        move.w  d1,VCH_POS_FRAC(a0)
        rts
.mw_slow:
        move.w  #DMA_SLOT_SAMPS-1,d7
        moveq   #0,d4
.mw_lp:
        cmp.w   d5,d0
        blo.s   .mw_in
        cmp.w   #2,d6
        bls.s   .mw_stop
        sub.w   d6,d0
        cmp.w   d5,d0
        blo.s   .mw_in
        move.w  VCH_REP_ST(a0),d0
.mw_in: move.b  0(a1,d0.w),d4
        move.b  0(a2,d4.w),(a3)+
        add.w   d3,d1
        addx.w  d2,d0
        dbra    d7,.mw_lp
        move.w  d0,VCH_POS_INT(a0)
        move.w  d1,VCH_POS_FRAC(a0)
        rts
.mw_stop:
        clr.b   VCH_ACTIVE(a0)
        bra.s   .mw_zrem
.mw_zero:
        move.w  #DMA_SLOT_SAMPS-1,d7
.mw_zrem:
        clr.b   (a3)+
        dbra    d7,.mw_zrem
        rts

mpm_mix_one_add:
        tst.b   VCH_ACTIVE(a0)
        beq.w   .ma_rts
        move.w  VCH_VOL(a0),d4
        beq.w   .ma_rts
        tst.w   d5
        beq.s   .ma_vtitle
        cmp.w   #1,d5
        beq.s   .ma_vprofy
        ; d5=2: SFX (lvl = min(15, vol >> 2) -> max 45/ch)
        lsr.w   #2,d4
        beq.w   .ma_rts
        cmp.w   #15,d4
        bls.s   .ma_vok
        moveq   #15,d4
        bra.s   .ma_vok
.ma_vtitle:
        addq.w  #3,d4                   ; Title: lvl = min(10, (vol + 3) >> 2) -> max 30/ch
        lsr.w   #2,d4
        cmp.w   #10,d4
        bls.s   .ma_vok
        moveq   #10,d4
        bra.s   .ma_vok
.ma_vprofy:
        addq.w  #1,d4                   ; PROFY: lvl = min(12, (vol + 1) >> 1) -> max 36/ch
        lsr.w   #1,d4
        cmp.w   #12,d4
        bls.s   .ma_vok
        moveq   #12,d4
.ma_vok:
        lsl.w   #8,d4
        lea     0(a6,d4.w),a2
        movea.l VCH_PTR(a0),a1
        move.w  VCH_POS_INT(a0),d0
        move.w  VCH_POS_FRAC(a0),d1
        move.w  VCH_STEP_INT(a0),d2
        move.w  VCH_STEP_FRAC(a0),d3
        move.w  VCH_LEN(a0),d5
        move.w  VCH_REP_LEN(a0),d6
        ; Branch-free fast path if entire 250-sample slice stays inside [0..len-1]
        moveq   #0,d4
        move.w  d2,d4
        addq.w  #1,d4
        mulu.w  #DMA_SLOT_SAMPS,d4
        moveq   #0,d7
        move.w  d0,d7
        add.l   d7,d4
        moveq   #0,d7
        move.w  d5,d7
        cmp.l   d7,d4
        bhs.s   .ma_slow
        move.w  #(DMA_SLOT_SAMPS/2)-1,d7
        moveq   #0,d4
.ma_fast:
        move.b  0(a1,d0.w),d4
        move.b  0(a2,d4.w),d4
        add.b   d4,(a3)+
        add.w   d3,d1
        addx.w  d2,d0
        move.b  0(a1,d0.w),d4
        move.b  0(a2,d4.w),d4
        add.b   d4,(a3)+
        add.w   d3,d1
        addx.w  d2,d0
        dbra    d7,.ma_fast
        move.w  d0,VCH_POS_INT(a0)
        move.w  d1,VCH_POS_FRAC(a0)
        rts
.ma_slow:
        move.w  #DMA_SLOT_SAMPS-1,d7
        moveq   #0,d4
.ma_lp:
        cmp.w   d5,d0
        blo.s   .ma_in
        cmp.w   #2,d6
        bls.s   .ma_stop
        sub.w   d6,d0
        cmp.w   d5,d0
        blo.s   .ma_in
        move.w  VCH_REP_ST(a0),d0
.ma_in: move.b  0(a1,d0.w),d4
        move.b  0(a2,d4.w),d4
        add.b   d4,(a3)+
        add.w   d3,d1
        addx.w  d2,d0
        dbra    d7,.ma_lp
        move.w  d0,VCH_POS_INT(a0)
        move.w  d1,VCH_POS_FRAC(a0)
.ma_rts:
        rts
.ma_stop:
        clr.b   VCH_ACTIVE(a0)
        rts

; ============================================================================
; Phase 5: Show 2-Second Native Yellow HUD Toast for F9/F10 Audio Changes
; ============================================================================
mpm_show_audio_toast:
        movem.l d0-d7/a0-a6,-(a7)
        move.l  mpm_scroll_a6(pc),d0
        beq.s   .st_done
        movea.l d0,a6
        movea.l cfg_prof0_base(pc),a5
        tst.b   $1f32(a5)               ; HUD active?
        beq.s   .st_done
        tst.w   $1ac(a6)                ; skip on title screen
        bne.s   .st_done
        move.w  mpm_audio_mode(pc),d0
        cmp.w   #2,d0
        beq.s   .st_ym
        cmp.w   #1,d0
        beq.s   .st_ymsfx
        move.b  mpm_use_arc(pc),d0
        beq.s   .st_ami
        move.l  mpm_mod_arc(pc),d0
        beq.s   .st_ami
        lea     toast_arc_str(pc),a0
        bra.s   .st_print
.st_ami:
        lea     toast_ami_str(pc),a0
        bra.s   .st_print
.st_ymsfx:
        lea     toast_ymsfx_str(pc),a0
        bra.s   .st_print
.st_ym:
        lea     toast_ym_str(pc),a0
.st_print:
        moveq   #14,d1                  ; HUD room-name banner column
        moveq   #1,d2                   ; HUD room-name banner row
        movea.l a5,a1
        adda.l  #$0a91a,a1              ; native HUD printer (draws BOTH $1ae & $1b2!)
        jsr     (a1)
        lea     mpm_hud_toast_cnt(pc),a0
        move.w  #100,(a0)               ; auto-restore room name after ~2.0 s
.st_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ============================================================================
; Phase 5: STE Enhanced Joypad / JagPad + 2+ Button Input Hook (rel 0x20d4)
; Preserves all registers except d0.w (returns IKBD Joy1 | Joypad A state).
;   D-Pad  -> UP/DOWN/LEFT/RIGHT (bits 0..3)
;   Fire A -> Action / Use / Start (bit 7)
;   Fire B -> Dedicated JUMP (bit 0) in-game/Door Hub, Start (bit 7) on Title
;   Fire C -> Inventory Scroll Down ($82) in-game
;   Option -> Inventory Scroll Up ($81) in-game
; ============================================================================
mpm_input_hook:
        movem.l d1-d2/a0-a1,-(a7)
        moveq   #0,d0
        movea.l cfg_prof0_base(pc),a0
        move.b  $0231(a0),d0            ; IKBD Joystick 1
        move.w  mpm_has_joypad(pc),d1
        beq.w   .in_done_jp

        ; Row 0 ($fffe): D-Pad + Fire A (WORD accesses ONLY on STE!)
        move.w  #$fffe,$ff9202.l
        move.w  $ff9202.l,d1
        not.w   d1
        lsr.w   #8,d1
        andi.w  #$0f,d1
        or.b    d1,d0
        move.w  $ff9200.l,d1
        btst    #0,d1                   ; JagPad Pause (row $fffe, bit 0 active-low)
        bne.s   .jp_pause_up
        move.b  mpm_jp_pause_prev(pc),d2
        bne.s   .jp_pause_done
        lea     mpm_jp_pause_prev(pc),a1
        st.b    (a1)
        tst.w   $1ac(a6)
        bne.s   .jp_pause_done
        tst.w   $1a2(a6)
        bne.s   .jp_pause_done
        tst.b   $1f32(a0)
        beq.s   .jp_pause_done
        lea     mpm_jp_pause_trig(pc),a1
        st.b    (a1)
        bra.s   .jp_pause_done
.jp_pause_up:
        lea     mpm_jp_pause_prev(pc),a1
        sf.b    (a1)
.jp_pause_done:
        btst    #1,d1
        bne.s   .jp_no_a
        bset    #7,d0                   ; Fire A = Action / Use / Start
.jp_no_a:
        ; Row 1 ($fffd): Fire B -> Dedicated JUMP (or Start on Title/menus)
        move.w  #$fffd,$ff9202.l
        move.w  $ff9200.l,d1
        btst    #1,d1
        bne.s   .jp_no_b
        tst.w   $1ac(a6)
        bne.s   .jp_b_fire
        tst.b   $1f32(a0)
        beq.s   .jp_b_fire
        bset    #0,d0                   ; Fire B = JUMP
        bra.s   .jp_no_b
.jp_b_fire:
        bset    #7,d0                   ; Fire B = Start on Title/menus
.jp_no_b:
        ; Row 2 ($fffb): Fire C -> Inventory Scroll Down ($82) in-game
        move.w  #$fffb,$ff9202.l
        move.w  $ff9200.l,d1
        btst    #1,d1
        bne.s   .jp_no_c
        tst.w   $1ac(a6)
        bne.s   .jp_no_c
        tst.w   $1a2(a6)
        bne.s   .jp_no_c
        tst.b   $1f32(a0)
        beq.s   .jp_no_c
        move.b  #$82,d0
.jp_no_c:
        ; Row 3 ($fff7): Option -> Inventory Scroll Up ($81) in-game
        move.w  #$fff7,$ff9202.l
        move.w  $ff9200.l,d1
        btst    #1,d1
        bne.s   .jp_no_opt
        tst.w   $1ac(a6)
        bne.s   .jp_no_opt
        tst.w   $1a2(a6)
        bne.s   .jp_no_opt
        tst.b   $1f32(a0)
        beq.s   .jp_no_opt
        move.b  #$81,d0
.jp_no_opt:
        move.w  #$ffff,$ff9202.l
.in_done_jp:
        ; Keyboard Arrow keys + Q/A/[/] inventory keys when Joy1/JagPad idle
        tst.b   d0
        bne.s   .in_skip_kbd
        tst.b   $01ae+$48(a0)           ; Up arrow
        beq.s   .ka_d
        bset    #0,d0
.ka_d:  tst.b   $01ae+$50(a0)           ; Down arrow
        beq.s   .ka_l
        bset    #1,d0
.ka_l:  tst.b   $01ae+$4b(a0)           ; Left arrow
        beq.s   .ka_r
        bset    #2,d0
.ka_r:  tst.b   $01ae+$4d(a0)           ; Right arrow
        beq.s   .ka_inv
        bset    #3,d0
.ka_inv:
        tst.b   d0
        bne.s   .in_skip_kbd
        tst.w   $1ac(a6)                ; title screen?
        bne.s   .in_skip_kbd
        tst.w   $1a2(a6)                ; attract demo?
        bne.s   .in_skip_kbd
        tst.b   $1f32(a0)               ; in-game HUD active?
        beq.s   .in_skip_kbd
        tst.b   $01ae+$10(a0)           ; Q -> Inventory Up
        bne.s   .ka_inv_up
        tst.b   $01ae+$1a(a0)           ; [ -> Inventory Up
        beq.s   .ka_inv_chk_dn
.ka_inv_up:
        move.b  #$81,d0
        bra.s   .in_skip_kbd
.ka_inv_chk_dn:
        tst.b   $01ae+$1e(a0)           ; A -> Inventory Down
        bne.s   .ka_inv_dn
        tst.b   $01ae+$1b(a0)           ; ] -> Inventory Down
        beq.s   .in_skip_kbd
.ka_inv_dn:
        move.b  #$82,d0
.in_skip_kbd:
        movem.l (a7)+,d1-d2/a0-a1
        subq.l  #4,a7
        move.l  a0,-(a7)
        movea.l cfg_prof0_base(pc),a0
        tst.b   d0
        bne.s   .in_store
        adda.l  #$20de,a0               ; fall back to keyboard Z/X/P/L/Space
        move.l  a0,4(a7)
        movea.l (a7)+,a0
        rts
.in_store:
        adda.l  #$2118,a0               ; store d0 into $178(a6)
        move.l  a0,4(a7)
        movea.l (a7)+,a0
        rts

; ============================================================================
; Phase 6 (v1.1): Persistent High Scores (MARIARTI.HIS)
; Format: 'MPHS' (4 B) + 10 x 20-byte sorted records = 204 bytes total.
; ============================================================================
mpm_his_buf:
        ds.b    204

; Compute simple additive/rotate checksum in d0.l over 200 bytes at a0
mpm_his_crc_calc:
        movem.l d1-d2/a0,-(a7)
        moveq   #0,d0
        moveq   #49,d2                  ; 50 longs = 200 bytes
.hc_lp:
        rol.l   #3,d0
        move.l  (a0)+,d1
        eor.l   d1,d0
        add.l   d1,d0
        dbra    d2,.hc_lp
        movem.l (a7)+,d1-d2/a0
        rts

; Pack current top-10 sorted records (via prof0_base+$82d8) into mpm_his_buf+4
mpm_his_pack:
        movem.l d0-d1/a0-a3,-(a7)
        lea     mpm_his_buf(pc),a1
        move.l  #'MPHS',(a1)+
        movea.l cfg_prof0_base(pc),a0
        movea.l a0,a2
        adda.l  #$82d8,a2               ; sorted pointer table (0..9)
        moveq   #9,d0
.hp_rec:
        movea.l (a2)+,a3
        moveq   #4,d1                   ; 5 longs = 20 bytes
.hp_cp:
        move.l  (a3)+,(a1)+
        dbra    d1,.hp_cp
        dbra    d0,.hp_rec
        movem.l (a7)+,d0-d1/a0-a3
        rts

; Load MARIARTI.HIS into prof0_base + $081fc at boot (safe if missing/corrupt)
mpm_load_hiscores:
        movem.l d0-d7/a0-a6,-(a7)
        clr.w   -(a7)
        pea     fn_hiscore(pc)
        move.w  #$3d,-(a7)              ; Fopen("MARIARTI.HIS", 0)
        trap    #1
        addq.l  #8,a7
        tst.l   d0
        bmi.s   .lh_baseline
        move.w  d0,d6
        pea     mpm_his_buf(pc)
        move.l  #204,-(a7)
        move.w  d6,-(a7)
        move.w  #$3f,-(a7)              ; Fread
        trap    #1
        lea     12(a7),a7
        move.l  d0,d5
        move.w  d6,-(a7)
        move.w  #$3e,-(a7)              ; Fclose
        trap    #1
        addq.l  #4,a7
        cmp.l   #204,d5
        bne.s   .lh_baseline
        lea     mpm_his_buf(pc),a0
        cmp.l   #'MPHS',(a0)+
        bne.s   .lh_baseline
        movea.l cfg_prof0_base(pc),a1
        adda.l  #$81fc,a1
        moveq   #49,d0                  ; copy 200 bytes (10 x 20 B)
.lh_cp:
        move.l  (a0)+,(a1)+
        dbra    d0,.lh_cp
.lh_baseline:
        bsr.w   mpm_his_pack
        lea     mpm_his_buf+4(pc),a0
        bsr.w   mpm_his_crc_calc
        lea     mpm_his_crc(pc),a1
        move.l  d0,(a1)
        movem.l (a7)+,d0-d7/a0-a6
        rts

; High-score sort hook (replaces rel 0x80f6: bsr.w $8304; bsr.w $79b8)
mpm_hiscore_hook:
        movea.l cfg_prof0_base(pc),a0
        adda.l  #$8304,a0
        jsr     (a0)                    ; run original top-10 sort
        movem.l d0-d7/a0-a6,-(a7)
        bsr.w   mpm_his_pack
        lea     mpm_his_buf+4(pc),a0
        bsr.w   mpm_his_crc_calc
        cmp.l   mpm_his_crc(pc),d0
        beq.s   .hs_no_save
        lea     mpm_his_crc(pc),a1
        move.l  d0,(a1)
        bset.b  #5,$fffffa15.w          ; ensure Timer C enabled for GEMDOS/FDC
        clr.w   -(a7)
        pea     fn_hiscore(pc)
        move.w  #$3c,-(a7)              ; Fcreate("MARIARTI.HIS", 0)
        trap    #1
        addq.l  #8,a7
        tst.l   d0
        bmi.s   .hs_no_save             ; ignore errors (e.g. write-protected floppy)
        move.w  d0,d6
        pea     mpm_his_buf(pc)
        move.l  #204,-(a7)
        move.w  d6,-(a7)
        move.w  #$40,-(a7)              ; Fwrite
        trap    #1
        lea     12(a7),a7
        move.w  d6,-(a7)
        move.w  #$3e,-(a7)              ; Fclose
        trap    #1
        addq.l  #4,a7
.hs_no_save:
        movem.l (a7)+,d0-d7/a0-a6
        movea.l cfg_prof0_base(pc),a0
        jsr     $79b8(a0)               ; run original clear/finish
        movea.l cfg_prof0_base(pc),a0
        adda.l  #$80fe,a0
        jmp     (a0)

; ============================================================================
; Phase 6 (v1.1): Pause Key Check Hook (replaces rel 0x97f4: tst.b $01e9.l)
; Sets CCR Z=0 (bne) to enter Pause on either F1 or JagPad Pause edge.
; ============================================================================
mpm_pause_key_hook:
        move.l  a0,-(a7)
        movea.l cfg_prof0_base(pc),a0
        tst.b   $01e9(a0)               ; F1 pressed?
        bne.s   .pk_yes
        lea     mpm_jp_pause_trig(pc),a0
        tst.b   (a0)                    ; JagPad Pause triggered?
        bne.s   .pk_yes_jp
        movea.l (a7)+,a0
        bra.s   .pk_ret_no
.pk_yes_jp:
        sf.b    (a0)
.pk_yes:
        movea.l (a7)+,a0
        subq.l  #4,a7
        move.l  a0,-(a7)
        movea.l cfg_prof0_base(pc),a0
        adda.l  #$97fa,a0
        move.l  a0,4(a7)
        movea.l (a7)+,a0
        move.w  #0,ccr                  ; Z=0 -> bne.w $998a enters Pause!
        rts
.pk_ret_no:
        subq.l  #4,a7
        move.l  a0,-(a7)
        movea.l cfg_prof0_base(pc),a0
        adda.l  #$97fa,a0
        move.l  a0,4(a7)
        movea.l (a7)+,a0
        move.w  #4,ccr                  ; Z=1 -> skip Pause!
        rts

; ============================================================================
; Phase 6 (v1.1): In-Game Pause Lab Map Overlay (replaces rel 0x998a)
; Draws live blueprint tilemap, viewport outline, blinking player dot,
; 5-lab shutdown indicators, and key legend directly on displayed scroll buf.
; ============================================================================
mpm_pause_hook:
        move.w  mpm_scroll_active(pc),d0
        bne.s   .pm_scroll
        movea.l cfg_prof0_base(pc),a5
        lea     $6ba0(a5),a0
        adda.l  #$9990,a5
        jmp     (a5)

.pm_scroll:
        st.b    $c4(a6)                 ; freeze gameplay / enemy motion
        movem.l d0-d7/a0-a6,-(a7)

        ; Wait 1 VBL so displayed buffer & camera settle completely
        move.w  $1a4(a6),d0
.pm_w1: cmp.w   $1a4(a6),d0
        beq.s   .pm_w1

        ; Compute displayed buffer pointer & viewport x origin (vx = cam_x % 352)
        move.w  mpm_disp_cam_x(pc),d0
        bsr.w   mpm_mod352
        move.w  d0,d7                   ; d7 = vx (0..351)
        bsr.w   mpm_get_disp_sbuf       ; a0 = displayed 704x145 scroll buffer

        ; Panel frame: x=[vx+32 .. vx+287] (w=256), y=[6 .. 137] (h=132)
        move.w  d7,d0
        addi.w  #32,d0
        moveq   #6,d1
        move.w  #256,d2
        move.w  #132,d3
        moveq   #0,d4                   ; solid black interior
        bsr.w   map_fill_rect

        ; Outer yellow border (color 10)
        move.w  d7,d0
        addi.w  #32,d0
        moveq   #6,d1
        move.w  #256,d2
        moveq   #10,d4
        bsr.w   map_hline
        move.w  #137,d1
        bsr.w   map_hline
        move.w  d7,d0
        addi.w  #32,d0
        moveq   #6,d1
        move.w  #132,d3
        moveq   #10,d4
        bsr.w   map_vline
        move.w  d7,d0
        addi.w  #287,d0
        bsr.w   map_vline

        ; Header & footer divider lines
        move.w  d7,d0
        addi.w  #33,d0
        moveq   #15,d1
        move.w  #254,d2
        moveq   #10,d4
        bsr.w   map_hline
        moveq   #118,d1
        bsr.w   map_hline

        ; Use SCROLL_STRIDE (352) for sc_draw_str
        lea     mpm_map_stride(pc),a1
        move.w  #SCROLL_STRIDE,(a1)

        ; Draw "lab map" at (vx+40, 8)
        lea     map_title_str(pc),a3
        move.w  d7,d5
        addi.w  #40,d5
        moveq   #8,d6
        moveq   #10,d4
        bsr.w   sc_draw_str

        ; Draw "labs:" + 5 shutdown boxes (solid = shut down, hollow = open)
        lea     map_labs_str(pc),a3
        move.w  d7,d5
        addi.w  #188,d5
        moveq   #8,d6
        moveq   #10,d4
        bsr.w   sc_draw_str

        movea.l cfg_prof0_base(pc),a5
        movea.l a5,a4
        adda.l  #$8876,a4               ; 5 lab shutdown flag words
        moveq   #4,d6                   ; 5 labs (0..4)
        move.w  d7,d5
        addi.w  #224,d5
.pm_lab_lp:
        move.w  d5,d0
        moveq   #8,d1
        moveq   #6,d2
        moveq   #5,d3
        tst.w   (a4)+
        bmi.s   .pm_lab_done            ; bit 15 ($8000+) = shut down; $0001 = entered/open
        ; Open lab: hollow yellow outline
        moveq   #10,d4
        bsr.w   map_hline
        moveq   #12,d1
        bsr.w   map_hline
        moveq   #8,d1
        moveq   #5,d3
        bsr.w   map_vline
        move.w  d5,d0
        addq.w  #5,d0
        bsr.w   map_vline
        bra.s   .pm_lab_nx
.pm_lab_done:
        ; Shut down lab: solid yellow fill
        moveq   #10,d4
        bsr.w   map_fill_rect
.pm_lab_nx:
        addi.w  #10,d5
        dbra    d6,.pm_lab_lp

        ; Legend lines (y=121 and y=129)
        lea     audio_hint_str(pc),a3
        move.w  d7,d5
        addi.w  #104,d5
        moveq   #121,d6
        moveq   #10,d4
        bsr.w   sc_draw_str

        lea     map_legend2_str(pc),a3
        move.w  d7,d5
        addi.w  #101,d5
        move.w  #129,d6
        moveq   #10,d4
        bsr.w   sc_draw_str

        ; Restore sc_glyph stride back to 160 immediately
        lea     mpm_map_stride(pc),a1
        move.w  #160,(a1)

        ; ---- Render Live Tilemap Blueprint inside (vx+40, 18, 240, 96) ----
        movea.l $1be(a6),a5             ; room struct
        move.l  $14(a5),d4              ; map_w (tiles)
        move.l  $18(a5),d5              ; map_h (tiles)
        tst.w   d4
        ble.w   .pm_no_map
        tst.w   d5
        ble.w   .pm_no_map

        ; tw = min(4, max(1, 240 / map_w))
        move.l  #240,d0
        divu.w  d4,d0
        tst.w   d0
        bne.s   .tw_nz
        moveq   #1,d0
.tw_nz: cmp.w   #4,d0
        ble.s   .tw_ok
        moveq   #4,d0
.tw_ok: move.w  d0,-(a7)                ; stack: (a7)=tw

        ; th = min(4, max(1, 96 / map_h))
        move.l  #96,d0
        divu.w  d5,d0
        tst.w   d0
        bne.s   .th_nz
        moveq   #1,d0
.th_nz: cmp.w   #4,d0
        ble.s   .th_ok
        moveq   #4,d0
.th_ok: move.w  d0,-(a7)                ; stack: (a7)=th, 2(a7)=tw

        ; Centering origin: ox = vx + 40 + (240 - map_w*tw)/2, oy = 18 + (96 - map_h*th)/2
        move.w  d4,d0
        mulu.w  2(a7),d0                ; map_w * tw
        move.w  #240,d1
        sub.w   d0,d1
        lsr.w   #1,d1
        add.w   d7,d1
        addi.w  #40,d1
        move.w  d1,-(a7)                ; stack: (a7)=ox, 2(a7)=th, 4(a7)=tw

        move.w  d5,d0
        mulu.w  2(a7),d0                ; map_h * th
        move.w  #96,d1
        sub.w   d0,d1
        lsr.w   #1,d1
        addi.w  #18,d1
        move.w  d1,-(a7)                ; stack: (a7)=oy, 2(a7)=ox, 4(a7)=th, 6(a7)=tw

        ; Draw each tile from room map_data (6 bytes/cell, type word at +2)
        movea.l a5,a4
        adda.l  $0c(a5),a4              ; map_data
        moveq   #0,d6                   ; row = 0
.pm_row_lp:
        cmp.w   d5,d6
        bge.s   .pm_tiles_done
        move.w  (a7),d1                 ; oy
        move.w  d6,d0
        mulu.w  4(a7),d0                ; row * th
        add.w   d0,d1
        move.w  d1,-(a7)                ; save py at (a7)
        moveq   #0,d7                   ; col = 0
.pm_col_lp:
        cmp.w   d4,d7
        bge.s   .pm_col_done
        move.w  2(a4),d0                ; tile type word
        addq.l  #6,a4
        beq.s   .pm_col_nx
        ; Choose color: 1 (solid floor/wall) -> color 15; >=2 (interactive/ladder/hazard) -> color 3
        cmp.w   #1,d0
        beq.s   .pm_c_solid
        moveq   #3,d0
        bra.s   .pm_c_draw
.pm_c_solid:
        moveq   #15,d0
.pm_c_draw:
        movem.l d4-d5,-(a7)
        move.w  d0,d4
        move.w  12(a7),d0               ; ox (shifted by 2+8=10? py=2B, d4-d5=8B -> 2+8+2=12)
        move.w  d7,d1
        mulu.w  16(a7),d1               ; col * tw (6+2+8=16)
        add.w   d1,d0
        move.w  8(a7),d1                ; py
        move.w  16(a7),d2               ; tw
        move.w  14(a7),d3               ; th
        bsr.w   map_fill_rect
        movem.l (a7)+,d4-d5
.pm_col_nx:
        addq.w  #1,d7
        bra.s   .pm_col_lp
.pm_col_done:
        addq.l  #2,a7                   ; drop py
        addq.w  #1,d6
        bra.s   .pm_row_lp
.pm_tiles_done:
        ; Restore local frame: (a7)=oy, 2(a7)=ox, 4(a7)=th, 6(a7)=tw
        ; Draw viewport rectangle outline (20 x 9 tiles) in color 15
        move.w  mpm_disp_cam_x(pc),d0
        lsr.w   #4,d0                   ; vx_tile
        mulu.w  6(a7),d0
        add.w   2(a7),d0                ; x0 = ox + vx_tile * tw
        move.w  $19a(a6),d1
        lsr.w   #4,d1                   ; vy_tile
        mulu.w  4(a7),d1
        add.w   (a7),d1                 ; y0 = oy + vy_tile * th
        moveq   #20,d2
        mulu.w  6(a7),d2                ; w = 20 * tw
        moveq   #9,d3
        mulu.w  4(a7),d3                ; h = 9 * th
        moveq   #10,d4                  ; bright white viewport outline (distinct from yellow walls)
        movem.l d0-d3,-(a7)
        bsr.w   map_hline               ; top
        move.w  6(a7),d1
        add.w   14(a7),d1
        subq.w  #1,d1
        bsr.w   map_hline               ; bottom
        movem.l (a7)+,d0-d3
        movem.l d0-d3,-(a7)
        bsr.w   map_vline               ; left
        move.w  2(a7),d0
        add.w   10(a7),d0
        subq.w  #1,d0
        bsr.w   map_vline               ; right
        movem.l (a7)+,d0-d3

        ; Compute blinking 4x4 player dot position (d5=dot_x, d6=dot_y)
        move.w  mpm_disp_cam_x(pc),d0
        add.w   $19c(a6),d0
        addi.w  #16,d0
        lsr.w   #4,d0
        mulu.w  6(a7),d0
        add.w   2(a7),d0
        subq.w  #1,d0
        move.w  d0,d5                   ; dot_x

        move.w  $19a(a6),d1
        add.w   $19e(a6),d1
        addi.w  #16,d1
        lsr.w   #4,d1
        mulu.w  4(a7),d1
        add.w   (a7),d1
        subq.w  #1,d1
        move.w  d1,d6                   ; dot_y

        addq.l  #8,a7                   ; drop oy, ox, th, tw
        bra.s   .pm_wait_rel

.pm_no_map:
        moveq   #0,d5
        moveq   #0,d6

.pm_wait_rel:
        ; Debounce entering F1 / JagPad Pause release
        movea.l cfg_prof0_base(pc),a5
        lea     mpm_jp_pause_trig(pc),a1
        sf.b    (a1)
.pm_deb:
        tst.b   $01e9(a5)
        bne.s   .pm_deb

        ; Blink player dot every 12 VBLs between white (10) and red (3) until F2, F1, or JagPad Pause
        moveq   #1,d4                   ; 1 = white (10), 0 = red (3) — never punches a black hole
        move.w  $1a4(a6),d7             ; last toggle VBL counter
.pm_loop:
        tst.w   d5
        beq.s   .pm_no_dot
        move.w  d5,d0
        move.w  d6,d1
        moveq   #4,d2
        moveq   #4,d3
        move.w  d4,-(a7)
        tst.w   d4
        beq.s   .pm_dot_alt
        moveq   #10,d4
        bra.s   .pm_dot_draw
.pm_dot_alt:
        moveq   #3,d4
.pm_dot_draw:
        bsr.w   map_fill_rect
        move.w  (a7)+,d4
.pm_no_dot:
        ; Poll exit keys while checking 12-VBL blink timer
.pm_poll:
        tst.b   $01ea(a5)               ; F2 = resume
        bne.s   .pm_exit
        tst.b   $01e9(a5)               ; F1 = resume
        bne.s   .pm_exit_wait
        lea     mpm_jp_pause_trig(pc),a1
        tst.b   (a1)                    ; JagPad Pause = resume
        bne.s   .pm_exit_jp
        move.w  $1a4(a6),d0
        sub.w   d7,d0
        cmp.w   #12,d0
        blt.s   .pm_poll
        move.w  $1a4(a6),d7
        eori.w  #1,d4
        bra.s   .pm_loop

.pm_exit_jp:
        lea     mpm_jp_pause_trig(pc),a1
        sf.b    (a1)
        bra.s   .pm_exit
.pm_exit_wait:
        tst.b   $01e9(a5)
        bne.s   .pm_exit_wait
.pm_exit:
        ; Fully redraw all 3 scroll buffers cleanly from room tiles
        bsr.w   mpm_fill_scroll_band
        movem.l (a7)+,d0-d7/a0-a6
        sf.b    $c4(a6)                 ; unfreeze gameplay
        clr.l   $102(a6)                ; redraw room name in HUD
        movea.l cfg_prof0_base(pc),a5
        adda.l  #$99aa,a5               ; bra.w $97f4
        jmp     (a5)

; ---- Minimal 4bpp Scroll-Buffer Drawing Helpers (stride = SCROLL_STRIDE 352) ----
; map_hline: a0=buf, d0.w=x, d1.w=y, d2.w=w, d4.w=color. Preserves all regs.
map_hline:
        movem.l d0-d3,-(a7)
        moveq   #1,d3
        bsr.s   map_fill_rect
        movem.l (a7)+,d0-d3
        rts

; map_vline: a0=buf, d0.w=x, d1.w=y, d3.w=h, d4.w=color. Preserves all regs.
map_vline:
        movem.l d0-d3,-(a7)
        moveq   #1,d2
        bsr.s   map_fill_rect
        movem.l (a7)+,d0-d3
        rts

; map_fill_rect: a0=buf, d0.w=x, d1.w=y, d2.w=w, d3.w=h, d4.w=color (0..15).
; Fast word-chunked 4bpp fill using SCROLL_STRIDE (352 B). Preserves all regs.
map_fill_rect:
        movem.l d0-d7/a0-a3,-(a7)
        tst.w   d2
        ble.w   .fr_done
        tst.w   d3
        ble.w   .fr_done
        cmp.w   #144,d1
        bhs.w   .fr_done
        ; Clip height to scanline 143
        move.w  d1,d5
        add.w   d3,d5
        cmp.w   #144,d5
        ble.s   .fr_hok
        move.w  #144,d3
        sub.w   d1,d3
        ble.w   .fr_done
.fr_hok:
        ; Start row ptr a2 = a0 + y*352 + (x>>4)*8 (adda.l because y*352 can exceed 32767!)
        move.w  d1,d5
        mulu.w  #SCROLL_STRIDE,d5
        movea.l a0,a2
        adda.l  d5,a2
        move.w  d0,d5
        andi.w  #$fff0,d5
        lsr.w   #1,d5
        adda.w  d5,a2
        ; Compute end pixel x1 = x + w - 1, word span
        move.w  d0,d6
        add.w   d2,d6
        subq.w  #1,d6                   ; x1
        move.w  d0,d5
        lsr.w   #4,d5                   ; w0
        move.w  d6,d7
        lsr.w   #4,d7                   ; w1
        sub.w   d5,d7                   ; d7 = word count - 1 (0 = single word)
        ; Left mask = $ffff >> (x & 15)
        andi.w  #15,d0
        moveq   #-1,d5
        lsr.w   d0,d5                   ; d5 = left mask
        ; Right mask = $ffff << (15 - (x1 & 15))
        andi.w  #15,d6
        moveq   #15,d0
        sub.w   d6,d0
        moveq   #-1,d6
        lsl.w   d0,d6                   ; d6 = right mask
        ; Precompute plane fill pattern words (d4 bits 0..3) — store on stack via a3
        tst.w   d7
        bne.s   .fr_multi
        and.w   d6,d5                   ; single-word rect: combine masks
.fr_multi:
        subq.w  #1,d3                   ; h - 1 for dbra
.fr_row:
        movea.l a2,a1
        move.w  d4,d0
        move.w  d5,d1
        bsr.s   .fr_word
        tst.w   d7
        beq.s   .fr_next_row
        move.w  d7,d2
        subq.w  #2,d2                   ; middle full words - 1
        bmi.s   .fr_last_word
.fr_mid:
        move.w  d2,-(a7)
        move.w  d4,d0
        moveq   #-1,d1
        bsr.s   .fr_word
        move.w  (a7)+,d2
        dbra    d2,.fr_mid
.fr_last_word:
        move.w  d4,d0
        move.w  d6,d1
        bsr.s   .fr_word
.fr_next_row:
        adda.w  #SCROLL_STRIDE,a2
        dbra    d3,.fr_row
.fr_done:
        movem.l (a7)+,d0-d7/a0-a3
        rts

; Write masked color d0.w (0..15) with mask d1.w to 4 planes at (a1)+
.fr_word:
        move.w  d1,d2
        not.w   d2
        btst    #0,d0
        beq.s   .fw0
        or.w    d1,(a1)+
        bra.s   .fw1
.fw0:   and.w   d2,(a1)+
.fw1:   btst    #1,d0
        beq.s   .fw2
        or.w    d1,(a1)+
        bra.s   .fw3
.fw2:   and.w   d2,(a1)+
.fw3:   btst    #2,d0
        beq.s   .fw4
        or.w    d1,(a1)+
        bra.s   .fw5
.fw4:   and.w   d2,(a1)+
.fw5:   btst    #3,d0
        beq.s   .fw6
        or.w    d1,(a1)+
        rts
.fw6:   and.w   d2,(a1)+
        rts
