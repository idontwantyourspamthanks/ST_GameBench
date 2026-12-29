; ============================================================================
; Double Dragon (Atari STE) — Full 320x160 Hardware Scroll + Blitter Sprites
;   + Dirty-Checked HUD + Locked 25.0 fps (2-Phase Midpoint Interpolation)
;
; Assembled with: vasmm68k_mot -Fbin -m68000 -spaces -o work/dd_ste.bin patches/dd_ste.s
; Loaded into $0b4000 (strictly above HAGA cache end $0b1d40, below $0e8000).
;
; Memory Map ($0b1e00..$0e7fff on 1 MB STE, strictly above HAGA cache $0b1d40):
;   $0b1e00..$0b2dff ( 4 KB): MASK_LUT (1024 x 4 B lazy sprite mask table)
;   $0b4000..$0b6fff (12 KB): dd_ste.bin code + vars + stacks + prev + dyn_mask
;   $0b7000..$0bf3ff (33 KB): BUF0 (176 B/line x 192 lines = $8400)
;   $0bf400..$0c77ff (33 KB): BUF1 (176 B/line x 192 lines = $8400)
;   $0c7800..$0c9bff ( 9 KB): SAVE_BUF0 (Blitter dirty-rect save pool)
;   $0c9c00..$0cbfff ( 9 KB): SAVE_BUF1 (Blitter dirty-rect save pool)
;   $0cc000..$0ce7ff (10 KB): MASK_POOL (1-plane sprite masks)
;   $0ce800..$0d369f (20 KB): WEAPONS sprite pool (unflipped + flipped)
;   $0d3800..$0d9fff (26 KB): LINDA 1:1 native sprite pool (unflipped + flipped)
;   $0da000..$0e49ff (42 KB): dd_audio.bin + VOL_TBL + DMA_RING + ARC_MUS
;   $0e4a00..$0e7fff (13.5KB): BIG2 1:1 native sprite pool (unflipped + flipped)
; ============================================================================

        org     $0b4000

; --- Hardware Registers ---
HW_JAG_BTN      equ     $ffff9200       ; word read only on STE (byte faults!)
HW_JAG_DIR      equ     $ffff9202       ; word read/write only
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

; --- RAM Layout Constants ---
HW_STRIDE       equ     176             ; 22 words/plane = 352 px
HW_LINES        equ     192             ; 8 slack top + 160 vis + 24 slack bot
HW_TOP_SLACK    equ     8
HW_TOP_OFF      equ     HW_TOP_SLACK*HW_STRIDE ; 1408 ($0580)
HW_BUF_BYTES    equ     HW_STRIDE*HW_LINES     ; 33792 ($8400)

BUF0_BASE       equ     $0b7000
BUF1_BASE       equ     $0bf400
SAVE0_BASE      equ     $0c7800
SAVE1_BASE      equ     $0c9c00
SAVE_SIZE       equ     $2400           ; 9 KB per buffer
MASK_LUT_BASE   equ     $0b1e00
MASK_LUT_CNT    equ     1024            ; 1024 * 4 = 4 KB
REMAP_CACHE_BASE equ    $0b2e00         ; 4 x $480 = 4,608 B ($0b2e00..$0b3fff)
REMAP_SLOT_SZ   equ     $0480           ; 12 B hdr + 1,140 B (max 142 words)
REMAP_MAX_WORDS equ     142
MASK_POOL_BASE  equ     $0cc000
MASK_POOL_END   equ     $0ce700

DIRTY_MAX       equ     48              ; max saved sprites per buffer
PLAY_W          equ     320
PLAY_H          equ     160
VIEW_TOP_LINE   equ     22              ; fire at end of line 21, HBlank-lock end of line 23!
HUD_BOT_OFF     equ     184*160         ; $7300

DIRTY_STACK0   equ     $0b6000         ; 48 * 12 = 576 B ($0b6000-$0b623f)
DIRTY_STACK1   equ     $0b6240         ; 48 * 12 = 576 B ($0b6240-$0b647f)
ENT_PREV_BUF    equ     $0b6480         ; 24 * 8  = 192 B ($0b6480-$0b653f)
ENT_SAVED_BUF   equ     $0b6540         ; 24 * 4  =  96 B ($0b6540-$0b659f)
SPR_DYN_MASK    equ     $0b6940         ; 768 B (384 words, above MIX_CENTER $0b68c0..$0b693f!)
DYN_MASK_WORDS  equ     384
BSS_ZERO_BASE   equ     $0b6000
BSS_ZERO_WORDS  equ     ($0b67a0-$0b6000)/2

; --- DDM Addresses ---
DDM_MAP_BASE    equ     $065f62
DDM_TILE_BASE   equ     $06867a
DDM_REMAP_BUF   equ     $023810
DDM_ENT_BASE    equ     $02955c
DDM_ENT_CNT     equ     24
DDM_ENT_STRIDE  equ     $26
DDM_SORT_BASE   equ     $030a82
DDM_SORT_CNT    equ     $021df8
DDM_SORT_SHOW   equ     $021dfa
DDM_ST_FRONT    equ     $021de0
DDM_ST_BACK     equ     $021de4
DDM_MAP_ROW_B   equ     $021de8
DDM_MAP_H_PX    equ     $021dea
DDM_VBL_CNT     equ     $021e10
DDM_FLIP_PEND   equ     $021e12
DDM_PARITY      equ     $021e13
DDM_CAM_TX      equ     $021e22
DDM_CAM_FX      equ     $021e24
DDM_CAM_TY      equ     $021e26
DDM_CAM_FY      equ     $021e28
DDM_SCR_BACK    equ     $022004
DDM_SCR_FRONT   equ     $022008
DDM_SCR_HUD     equ     $02200c
DDM_LEVEL       equ     $01cd02
DDM_SCORE1      equ     $01f32c
DDM_SCORE2      equ     $01f330
DDM_LIVES1      equ     $01f338
DDM_LIVES2      equ     $01f339
DDM_CREDITS     equ     $01f33a
DDM_TIME        equ     $011e28
DDM_PAUSED      equ     $021e1a
DDM_DEMO        equ     $010d5e
DDM_IKBD_LAST   equ     $011e2b
DDM_JOY0        equ     $011e2c
DDM_JOY1        equ     $011e2d
DDM_P1_DEB      equ     $0155aa
DDM_P2_DEB      equ     $0155ab
DDM_ACT_IN      equ     $015ce2
DDM_KEY_CHR     equ     $021e14
DDM_TITLE_F     equ     $01dfae

; --- JagPad Normalized Button Bits ---
JBTN_PUNCH      equ     0               ; C ($01)
JBTN_JUMP       equ     1               ; B ($02)
JBTN_KICK       equ     2               ; A ($04)
JBTN_PAUSE      equ     3               ; Pause ($08)
JBTN_OPT        equ     4               ; Option ($10)
JBTN_K1         equ     5               ; Keypad 1 ($20)
JBTN_K2         equ     6               ; Keypad 2 ($40)

; ============================================================================
; Fixed Jump Table at $0b4000 (+0, +4, ..., +60)
; ============================================================================
jt_init:            bra.w   dd_ste_init         ; +0
jt_play_enter:      bra.w   dd_play_enter       ; +4
jt_play_exit_title: bra.w   dd_play_exit_title  ; +8
jt_play_exit_mc:    bra.w   dd_play_exit_mc     ; +12
jt_init_map_hook:   bra.w   dd_init_map_hook    ; +16
jt_vbl_tb_arm:      bra.w   dd_vbl_tb_arm       ; +20
jt_restore_bg:      bra.w   dd_restore_bg       ; +24
jt_draw_sprite:     bra.w   dd_draw_sprite      ; +28
jt_vscroll_hook:    bra.w   dd_vscroll_hook     ; +32
jt_hscroll_hook:    bra.w   dd_hscroll_hook     ; +36
jt_loop_top:        bra.w   dd_loop_top         ; +40
jt_sort_hook:       bra.w   dd_sort_hook        ; +44
jt_hud_hook:        bra.w   dd_hud_hook         ; +48
jt_loop_tail:       bra.w   dd_loop_tail        ; +52
jt_vbl_wait:        bra.w   dd_vbl_wait         ; +56
jt_play_exit_lvl:   bra.w   dd_play_exit_lvl    ; +60
jt_p1_input:        bra.w   dd_p1_input         ; +64
jt_p2_input:        bra.w   dd_p2_input         ; +68
jt_midair_hook:     bra.w   dd_midair_hook      ; +72
jt_arcade_attack:   bra.w   dd_arcade_attack    ; +76
jt_music_init:      bra.w   dd_music_init_hook  ; +80
jt_sfx_load:        bra.w   dd_sfx_load_hook    ; +84
jt_sfx_play:        bra.w   dd_sfx_play_hook    ; +88
jt_spawn_hook:      bra.w   dd_spawn_hook       ; +92
jt_cru_depack:      bra.w   dd_cru_depack       ; +96
jt_ste_pal_flush:   bra.w   dd_ste_pal_flush    ; +100
jt_ikbd_key:        bra.w   dd_ikbd_key         ; +104
jt_cut_sprites:     bra.w   dd_cut_sprites      ; +108
jt_hud_portraits:   bra.w   dd_hud_portraits    ; +112

; ============================================================================
; Non-HOG Blitter Launch (blocks <= 16 lines so IKBD ACIA never overruns)
; ============================================================================
blt_go_nh:
        move.b  #$80,BLT_CTRL.w         ; BUSY=1, HOG=0 (shared bus!)
.bw:    bset.b  #7,BLT_CTRL.w
        bne.s   .bw
        rts

; ============================================================================
; +0: dd_ste_init (direct bus-error-guarded ST/STE/Falcon hardware probe)
; Zeroes ALL patch state unconditionally (safe for dirty RAM / MiSTer).
; ============================================================================
dd_ste_init:
        move.w  sr,-(a7)
        move.w  #$2700,sr
        movem.l d0-d2/a0-a3,-(a7)
        lea     vars_start(pc),a0
        move.w  #(vars_end-vars_start)/2-1,d2
.zlp:   clr.w   (a0)+
        dbra    d2,.zlp

        ; Clear external BSS arrays ($0b6000..$0b679f) and SPR_DYN_MASK ($0b6940..$0b6c3f)
        lea     BSS_ZERO_BASE,a0
        move.w  #BSS_ZERO_WORDS-1,d2
.bz:    clr.w   (a0)+
        dbra    d2,.bz
        lea     SPR_DYN_MASK,a0
        move.w  #DYN_MASK_WORDS-1,d2
.bz2:   clr.w   (a0)+
        dbra    d2,.bz2
        lea     REMAP_CACHE_BASE,a0
        moveq   #3,d2
.rc_i:  clr.l   (a0)
        lea     REMAP_SLOT_SZ(a0),a0
        dbra    d2,.rc_i

        ; Detect machine via TOS _p_cookies ($5a0.l) -> _MCH ($5f4d4348)
        ; (dd_ste_init runs at $010000 right after RUNME.TOS, before DDM overwrites low RAM)
        move.l  $05a0.w,d0
        beq.w   .done
        movea.l d0,a0
        moveq   #63,d2                  ; max 64 cookie entries
.ck_lp: move.l  (a0)+,d0
        beq.w   .done
        move.l  (a0)+,d1
        cmpi.l  #$5f4d4348,d0           ; '_MCH'
        beq.s   .got_mch
        dbra    d2,.ck_lp
        bra.s   .done
.got_mch:
        cmpi.l  #$00010000,d1           ; Atari STE
        beq.s   .is_ste
        cmpi.l  #$00010010,d1           ; Atari Mega STE (no JagPad ports -> DIP switches!)
        beq.s   .is_mste
        cmpi.l  #$00030000,d1           ; Atari Falcon030 (DMA + JagPad; keep ST render)
        bne.s   .done
        move.w  #1,has_dma
        move.w  #1,is_falcon
        bsr.w   jag_probe
        bra.s   .done
.is_ste:
        move.b  #1,dd_mach_id
        move.w  #1,dd_ste_enabled
        move.w  #1,has_dma
        bsr.w   reset_state_all
        bsr.w   jag_probe
        bra.s   .done
.is_mste:
        move.b  #1,dd_mach_id
        move.w  #1,dd_ste_enabled
        move.w  #1,has_dma
        bsr.w   reset_state_all
.done:
        tst.w   has_dma
        beq.s   .no_hwrap
        bsr.w   patch_haga_io
.no_hwrap:
        movem.l (a7)+,d0-d2/a0-a3
        move.w  (a7)+,sr
        rts

; Wrap HAGA's two disk-read call sites ($07f0c2, $07f106) so TOS disk I/O
; cleanly pauses/resumes STE DMA and never sticks the 80 ms DMA ring.
patch_haga_io:
        moveq   #0,d0
        cmpi.l  #$227a031e,$07f0c2.l
        bne.s   .ph2
        cmpi.l  #$4eb11000,$07f0ca.l
        bne.s   .ph2
        move.w  #$4eb9,$07f0c2.l
        move.l  #dd_haga_io_wrap,$07f0c4.l
        move.w  #$4e71,$07f0c8.l
        move.l  #$4e714e71,$07f0ca.l
        moveq   #1,d0
.ph2:
        cmpi.l  #$227a02da,$07f106.l
        bne.s   .ph_fl
        cmpi.l  #$4eb11000,$07f10e.l
        bne.s   .ph_fl
        move.w  #$4eb9,$07f106.l
        move.l  #dd_haga_io_wrap,$07f108.l
        move.w  #$4e71,$07f10c.l
        move.l  #$4e714e71,$07f10e.l
        moveq   #1,d0
.ph_fl:
        tst.w   d0
        beq.s   .ph_ret
        bsr.w   flush_icache_safe
.ph_ret:
        rts

dd_haga_io_wrap:
        tst.w   dma_ready
        beq.s   .hi_call
        movem.l d0-d7/a0-a6,-(a7)
        jsr     $0da020.l               ; dma_pause
        movem.l (a7)+,d0-d7/a0-a6
.hi_call:
        movea.l $07f3e2.l,a1
        move.w  $8(a1),d1
        jsr     (a1,d1.w)
        bsr.s   clear_stale_inputs
        tst.w   dma_ready
        beq.s   .hi_ret
        movem.l d0-d7/a0-a6,-(a7)
        jsr     $0da024.l               ; dma_resume
        movem.l (a7)+,d0-d7/a0-a6
.hi_ret:
        rts

clear_stale_inputs:
        move.w  sr,-(a7)
        move.w  #$2700,sr
        clr.b   DDM_IKBD_LAST.l
        clr.b   DDM_JOY0.l
        clr.b   DDM_JOY1.l
        clr.b   DDM_KEY_CHR.l
        clr.b   jag_p1_latch
        clr.b   jag_p2_latch
        clr.b   kbd_p1_dir
        clr.b   kbd_p1_held
        clr.b   kbd_p1_latch
        clr.b   cur_arcade_btn
        clr.b   cur_arcade_held
        move.w  (a7)+,sr
        rts

; Bus-error-guarded enhanced joystick port probe (STE / Falcon only, never Mega STE / TT)
; Clobbers: d0-d2/a0-a2 (all saved by dd_ste_init)
jag_probe:
        movea.l a7,a2
        movea.l $8.w,a1
        lea     .j_berr(pc),a0
        move.l  a0,$8.w
        moveq   #0,d2                   ; stage 0: SCU ($ff8e01) MUST bus-error!
        tst.b   $ffff8e01.w
        bra.s   .j_done                 ; SCU answered -> Mega STE / TT, abort
.j_berr:
        movea.l a2,a7
        tst.w   d2
        bne.s   .j_done                 ; fault in stage 1 -> no pad ports
        moveq   #1,d2
        move.w  #$ffff,HW_JAG_DIR.w     ; deselect all groups (word access only!)
        move.w  HW_JAG_DIR.w,d0
        move.w  HW_JAG_BTN.w,d1
        andi.w  #$ff00,d0
        cmpi.w  #$ff00,d0
        bne.s   .j_done
        andi.w  #$000f,d1
        cmpi.w  #$000f,d1
        bne.s   .j_done
        move.w  #1,jag_enabled
.j_done:
        move.l  a1,$8.w
        rts

reset_state_all:
        movem.l d0/a0,-(a7)
        clr.w   buf_valid
        clr.w   buf_valid+2
        clr.w   dirty_cnt
        clr.w   dirty_cnt+2
        move.l  #SAVE0_BASE,save_ptr
        move.l  #SAVE1_BASE,save_ptr+4
        clr.w   back_buf_idx
        clr.w   dd_play_ready
        clr.w   dd_play_front
        clr.w   interp_phase
        clr.w   vbl_debt
        clr.w   prev_valid
        clr.w   ent_saved_flag
        clr.w   hud_valid
        clr.w   hud_valid+2
        clr.b   jag_p1_latch
        clr.b   jag_p2_latch
        clr.b   kbd_p1_dir
        clr.b   kbd_p1_held
        clr.b   kbd_p1_latch
        clr.b   cur_arcade_btn
        clr.b   cur_arcade_held
        st.b    DDM_P1_DEB.l
        st.b    DDM_P2_DEB.l
        move.b  #0,back_fine_x
        move.b  #0,front_fine_x
        move.b  #8,back_linewid
        move.b  #8,front_linewid
        move.l  #BUF0_BASE+HW_TOP_OFF,back_disp_addr
        move.l  #BUF0_BASE+HW_TOP_OFF,front_disp_addr
        ; Clear MASK_LUT and reset MASK_POOL
        lea     MASK_LUT_BASE,a0
        move.w  #MASK_LUT_CNT-1,d0
.ml:    clr.l   (a0)+
        dbra    d0,.ml
        move.l  #MASK_POOL_BASE,spr_pool_ptr
        lea     REMAP_CACHE_BASE,a0
        moveq   #3,d0
.rc_cl: clr.l   (a0)
        lea     REMAP_SLOT_SZ(a0),a0
        dbra    d0,.rc_cl
        movem.l (a7)+,d0/a0
        rts

; ============================================================================
; Gameplay Mode Gates
; ============================================================================
; +4: replaces jsr $1fea2.l at $010162
dd_play_enter:
        tst.w   dd_ste_enabled
        beq.s   .orig
        bsr.w   reset_state_all
        move.w  #1,dd_play_active
.orig:
        tst.w   dma_ready
        beq.s   .no_m
        move.w  d0,-(a7)
        move.w  DDM_LEVEL.l,d0
        subq.w  #1,d0
        bpl.s   .lv_lo
        moveq   #0,d0
.lv_lo: cmpi.w  #4,d0
        ble.s   .lv_hi
        moveq   #4,d0
.lv_hi: jsr     $0da008.l               ; play Mission 1..5 arcade theme!
        move.w  (a7)+,d0
.no_m:
        jsr     $01fea2.l
        rts

; +8: replaces jsr $1f33e.l at $01d3ac (title screen entry)
dd_play_exit_title:
        bsr.w   disable_play_hw
        bsr.w   clear_stale_inputs
        tst.w   dma_ready
        beq.s   .no_t
        move.w  d0,-(a7)
        moveq   #5,d0                   ; Song 5 = Title (continues seamlessly from cover!)
        jsr     $0da008.l
        move.w  (a7)+,d0
.no_t:
        jmp     $01f33e.l

; +12: replaces $01e1c8..$01e1d7 (mission complete entry)
dd_play_exit_mc:
        bsr.w   disable_play_hw
        tst.w   dma_ready
        beq.s   .no_mc
        move.w  d0,-(a7)
        moveq   #6,d0                   ; Song 6 = Mission Clear Fanfare
        jsr     $0da008.l
        move.w  (a7)+,d0
.no_mc:
        movea.l DDM_SCR_FRONT.l,a0
        movea.l DDM_SCR_BACK.l,a1
        move.w  #$1f3f,d7
        jmp     $01e1d8.l

; +60: replaces jsr $1cd04.l at $010150 (level load)
dd_play_exit_lvl:
        bsr.w   disable_play_hw
        jmp     $01cd04.l

disable_play_hw:
        tst.w   dd_ste_enabled
        beq.s   .ret
        clr.w   dd_play_active
        clr.w   dd_play_ready
        clr.w   dd_play_front
        clr.w   interp_phase
        clr.w   vbl_debt
        clr.w   prev_valid
        move.w  sr,-(a7)
        move.w  #$2700,sr
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
        move.l  #$011db2,$120.w
        move.w  (a7)+,sr
.ret:
        rts

; +16: replaces lea.l $65f62.l,a1 at $01fed6 (inside $01fea2)
; Skip drawing the 256px tilemap onto $200/$8000; jump straight to static HUD!
dd_init_map_hook:
        tst.w   dd_ste_enabled
        beq.s   .orig
        tst.w   dd_play_active
        beq.s   .orig
        jmp     $01ffb2.l
.orig:
        lea.l   DDM_MAP_BASE,a1
        jmp     $01fedc.l

; Helper: precompute Timer B split values in RAM (I-cache safe, zero self-mod!)
; Clobbers: d0 ONLY (preserves d1 Blitter-pause flag in ste_tb_bot!)
prep_tb_vars:
        move.l  front_disp_addr(pc),d0
        move.b  d0,front_disp_lo
        lsr.l   #8,d0
        move.w  d0,front_disp_hmd

        move.l  front_hud_addr(pc),d0
        addi.l  #$0f00,d0               ; $1100 ($000200) or $8f00 ($008000) at line 23 cy 376
        lsr.l   #8,d0
        move.b  d0,top_wait_mid

        move.l  front_hud_addr(pc),d0
        addi.l  #HUD_BOT_OFF,d0
        move.b  d0,bot_hud_lo
        lsr.l   #8,d0
        move.w  d0,bot_hud_hmd

        move.l  front_disp_addr(pc),d0
        addi.l  #160*HW_STRIDE,d0       ; +$6e00: exact addr reached at line 183 cy 376 for all fine_x
        move.w  d0,bot_wait_tgt
        rts

; ============================================================================
; +20: VBL Timer B arm hook (replaces $011c52..$011c6b)
; All registers already popped before $011c52.
; ============================================================================
dd_vbl_tb_arm:
        bsr.w   jag_poll_vbl
        tst.w   dd_ste_enabled
        beq.w   .orig
        tst.w   dd_play_front
        beq.w   .orig_clr

        ; Top HUD (lines 0..23): stationary, HSCROLL=0, LINEWID=0, base=$22008
        movem.l d0-d1,-(a7)
        clr.b   $fffffa1b.w
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
        move.l  DDM_SCR_FRONT.l,d0
        move.l  d0,front_hud_addr
        move.l  d0,d1
        swap    d1
        move.b  d1,$ffff8201.w
        move.l  d0,d1
        lsr.w   #8,d1
        move.b  d1,$ffff8203.w
        clr.b   $ffff820d.w
        bsr.w   prep_tb_vars
        move.l  #ste_tb_top,$120.w
        move.b  #VIEW_TOP_LINE,$fffffa21.w ; fires at end of line 21
        move.b  #8,$fffffa1b.w
        movem.l (a7)+,d0-d1
        bclr.b  #0,$fffffa0f.w
        tst.w   dma_ready
        beq.s   .va1
        jsr     $0da004.l
.va1:
        rte

.orig_clr:
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
        tst.w   dd_play_active
        beq.s   .orig_vec
        move.l  #ste_tb_bot_init,$120.w
        bra.s   .orig
.orig_vec:
        move.l  #$011db2,$120.w
.orig:
        move.b  #$be,$fffffa21.w
        move.b  #8,$fffffa1b.w
        bclr.b  #0,$fffffa0f.w
        tst.w   dma_ready
        beq.s   .va2
        jsr     $0da004.l
.va2:
        rte

; Timer B init-phase handler: swaps $000200/$008000 normally until dd_play_ready != 0,
; then latches BUF[0] and switches dd_play_front = 1 for dual Timer B splits next VBL!
ste_tb_bot_init:
        clr.b   $fffffa1b.w
        addq.w  #1,DDM_VBL_CNT.l
        tst.b   DDM_FLIP_PEND.l
        beq.w   .tbi_done
        movem.l d0-d1/a0,-(a7)
        sf.b    DDM_FLIP_PEND.l
        movea.l DDM_ST_FRONT.l,a0
        move.l  DDM_ST_BACK.l,DDM_ST_FRONT.l
        move.l  a0,DDM_ST_BACK.l
        move.l  DDM_SCR_BACK.l,d1
        move.l  DDM_SCR_FRONT.l,DDM_SCR_BACK.l
        move.l  d1,DDM_SCR_FRONT.l
        move.l  d1,front_hud_addr
        move.l  d1,d0
        swap    d0
        move.b  d0,$ffff8201.w
        move.l  d1,d0
        lsr.w   #8,d0
        move.b  d0,$ffff8203.w
        clr.b   $ffff820d.w
        move.l  DDM_SCR_BACK.l,DDM_SCR_HUD.l
        tst.w   dd_play_ready
        beq.s   .tbi_pop
        move.l  back_disp_addr(pc),front_disp_addr
        move.b  back_fine_x(pc),front_fine_x
        move.b  back_linewid(pc),front_linewid
        bsr.w   prep_tb_vars
        move.w  #1,dd_play_front
        eori.w  #1,back_buf_idx
.tbi_pop:
        movem.l (a7)+,d0-d1/a0
.tbi_done:
        bclr.b  #0,$fffffa0f.w
        rte

; Timer B #1: fires at end of line 21 (2 lines early), pauses non-HOG Blitter so
; it can never steal the bus mid-split, and HBlank-locks end of line 23 via $ff8207.
ste_tb_top:
        move.w  #$2700,sr
        bclr.b  #7,BLT_CTRL.w           ; pause Blitter if in COUNT_CPU_BUS; Z=0 iff was busy
        movem.l d0-d6/a1,-(a7)          ; preserves Z; flushes any PRE_START burst now!
        sne.b   d1                      ; d1.b = $ff iff Blitter was busy
        beq.s   .t_p2ok
        bclr.b  #7,BLT_CTRL.w           ; guarantee PAUSE if 1st bclr hit bus access #64 (PRE_START)
.t_p2ok:
        lea     $ffff8205.w,a1          ; 0(a1)=$8205, 2(a1)=$8207, 4(a1)=$8209
        move.w  front_disp_hmd(pc),d3
        move.b  front_disp_lo(pc),d4
        move.b  front_fine_x(pc),d5
        move.b  front_linewid(pc),d6
        move.b  top_wait_mid(pc),d0     ; $11 ($000200) or $8f ($008000)
.t_wait:
        cmp.b   2(a1),d0                ; 8 cy: d0 - ($ff8207); loops while ($ff8207) < target
        bhi.s   .t_wait                 ; 10 cy -> 18 cy/loop! Exits at line 23 cy 376..394
        movep.w d3,0(a1)                ; 16 cy -> $ff8205 (hi) & $ff8207 (mid)
        move.b  d4,4(a1)                ; 12 cy -> $ff8209 (lo)
        move.b  d5,$ffff8265.w          ; 12 cy (<=16 w/ sync) -> HSCROLL
        move.b  d6,$ffff820f.w          ; 12 cy -> LINEWID (all 5 writes finish by cy ~457 < 512!)
        clr.b   $fffffa1b.w
        move.l  #ste_tb_bot,$120.w
        move.b  #PLAY_H-2,$fffffa21.w   ; 158 lines (line 24..181) -> fires at end of line 181!
        move.b  #8,$fffffa1b.w
        tst.b   d1
        beq.s   .t_nores
        bset.b  #7,BLT_CTRL.w           ; resume Blitter right where it paused
.t_nores:
        movem.l (a7)+,d0-d6/a1
        bclr.b  #0,$fffffa0f.w
        rte

; Timer B #2: fires at end of line 181, pauses non-HOG Blitter, and locks to EXACT
; end of line 183 cy 376 via monotonic movep.w ($ff8207:$ff8209) -> Bottom HUD + flip!
ste_tb_bot:
        move.w  #$2700,sr
        bclr.b  #7,BLT_CTRL.w           ; pause Blitter if in COUNT_CPU_BUS; Z=0 iff was busy
        movem.l d0-d4/a0-a1,-(a7)       ; preserves Z; flushes any PRE_START burst now!
        sne.b   d1                      ; d1.b = $ff iff Blitter was busy
        beq.s   .b_p2ok
        bclr.b  #7,BLT_CTRL.w           ; guarantee PAUSE if 1st bclr hit bus access #64 (PRE_START)
.b_p2ok:
        lea     $ffff8205.w,a1          ; 0(a1)=$8205, 2(a1)=$8207, 4(a1)=$8209
        move.w  bot_hud_hmd(pc),d3
        move.b  bot_hud_lo(pc),d4
        move.w  bot_wait_tgt(pc),d2     ; (front_disp_addr + 160*HW_STRIDE) & $ffff
.b_wait:
        movep.w 2(a1),d0                ; 16 cy: reads $8207 (mid) then $8209 (lo)
        sub.w   d2,d0                   ;  4 cy: signed diff wraps cleanly across $ffff->$0000
        bmi.s   .b_wait                 ; 10 cy -> 30 cy/loop! Exits at line 183 cy 376..432
        clr.b   $ffff8265.w             ; 12 cy (<=16 w/ sync)
        clr.b   $ffff820f.w             ; 12 cy
        movep.w d3,0(a1)                ; 16 cy -> $ff8205 (hi) & $ff8207 (mid)
        move.b  d4,4(a1)                ; 12 cy -> $ff8209 (lo) (finishes <= cy 488 < 512!)
        clr.b   $fffffa1b.w

        ; Original Timer B swap logic ($011db8..$011e1a), preserving d1.b!
        addq.w  #1,DDM_VBL_CNT.l
        tst.b   DDM_FLIP_PEND.l
        beq.w   .no_flip
        sf.b    DDM_FLIP_PEND.l

        ; Swap DDM state structs & HUD buffers ($000200 <-> $008000)
        movea.l DDM_ST_FRONT.l,a0
        move.l  DDM_ST_BACK.l,DDM_ST_FRONT.l
        move.l  a0,DDM_ST_BACK.l
        move.l  DDM_SCR_BACK.l,d2
        move.l  DDM_SCR_FRONT.l,DDM_SCR_BACK.l
        move.l  d2,DDM_SCR_FRONT.l
        move.l  d2,front_hud_addr
        move.l  d2,d0
        swap    d0
        move.b  d0,$ffff8201.w
        move.l  d2,d0
        lsr.w   #8,d0
        move.b  d0,$ffff8203.w          ; keeps $ff8203 flipping $02 <-> $80!
        clr.b   $ffff820d.w
        move.l  DDM_SCR_BACK.l,DDM_SCR_HUD.l

        ; Latch STE playfield buffer for next frame & precompute Timer B vars (d0 only!)
        move.l  back_disp_addr(pc),front_disp_addr
        move.b  back_fine_x(pc),front_fine_x
        move.b  back_linewid(pc),front_linewid
        bsr.w   prep_tb_vars
        move.w  dd_play_active(pc),dd_play_front
        eori.w  #1,back_buf_idx
.no_flip:
        tst.b   d1
        beq.s   .b_nores
        bset.b  #7,BLT_CTRL.w           ; resume paused Blitter
.b_nores:
        movem.l (a7)+,d0-d4/a0-a1
        bclr.b  #0,$fffffa0f.w
        rte

; ============================================================================
; Blitter Background Save / Restore (non-HOG)
; ============================================================================
; +24: replaces $0125ce..$0125d3
dd_restore_bg:
        tst.w   dd_ste_enabled
        beq.s   .orig
        tst.w   dd_play_active
        beq.s   .orig
        bra.w   ste_restore_dirty
.orig:
        movea.l DDM_ST_FRONT.l,a4
        jmp     $0125d4.l

ste_restore_dirty:
        movem.l d0-d5/a0-a3,-(a7)
        move.w  back_buf_idx(pc),d0
        move.w  d0,d1
        add.w   d1,d1                   ; b*2
        lea     dirty_cnt(pc),a0
        move.w  (a0,d1.w),d2
        beq.w   .reset
        clr.w   (a0,d1.w)

        add.w   d1,d1                   ; b*4
        lea     dstack_bases(pc),a3
        movea.l (a3,d1.w),a3
        move.w  d2,d3
        mulu.w  #12,d3
        adda.w  d3,a3

        move.w  #$ffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  #$ffff,BLT_EM3.w
        move.w  #2,BLT_SXINC.w
        move.w  #2,BLT_SYINC.w
        move.w  #2,BLT_DXINC.w
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w
        move.b  #0,BLT_SKEW.w

        subq.w  #1,d2
.lp:    lea     -12(a3),a3
        move.l  (a3),BLT_DADDR.w        ; dst in BUF[b]
        move.l  4(a3),BLT_SADDR.w       ; src in SAVE_BUF[b]
        move.w  8(a3),d4                ; x_words
        move.w  10(a3),d5               ; y_lines
        move.w  #HW_STRIDE+2,d3
        sub.w   d4,d3
        sub.w   d4,d3
        move.w  d3,BLT_DYINC.w
        move.w  d4,BLT_XCNT.w
        move.w  d5,BLT_YCNT.w
        bsr.w   blt_go_nh
        dbra    d2,.lp

.reset:
        move.w  back_buf_idx(pc),d0
        lsl.w   #2,d0
        lea     sbuf_bases(pc),a2
        lea     save_ptr(pc),a3
        move.l  (a2,d0.w),(a3,d0.w)
        movem.l (a7)+,d0-d5/a0-a3
        rts

; ============================================================================
; Torus-Linear 320x160 Blitter Tile Engine
; ============================================================================
; +32: replaces $01bfa8..$01bfad (called every frame at $0104a0)
dd_vscroll_hook:
        tst.w   dd_ste_enabled
        beq.s   .orig
        tst.w   dd_play_active
        beq.s   .orig
        bsr.w   restore_ent_pos         ; restore real world coords after sort-list build!
        bra.w   ste_update_playfield
.orig:
        move.w  DDM_CAM_TY.l,d0
        jmp     $01bfae.l

; +36: replaces $01b07a..$01b07f (hscroll already handled in ste_update_playfield!)
dd_hscroll_hook:
        tst.w   dd_ste_enabled
        beq.s   .orig
        tst.w   dd_play_active
        beq.s   .orig
        rts
.orig:
        move.w  DDM_CAM_TX.l,d0
        jmp     $01b080.l

; Draw single 16x16 4-plane tile at (d5=tx, d6=ty) into BUF[b]
; Uses: d0-d4, a0-a2. Preserves: d5-d7, a3-a6.
blit_tile_xy:
        tst.w   d5
        bmi.s   .bt_ret
        cmp.w   map_w_tiles(pc),d5
        bge.s   .bt_ret
        tst.w   d6
        bmi.s   .bt_ret
        cmp.w   map_h_tiles(pc),d6
        bge.s   .bt_ret

        ; map_word = DDM_MAP_BASE + ty * row_bytes + tx * 2
        move.w  d6,d0
        mulu.w  DDM_MAP_ROW_B.l,d0
        move.w  d5,d1
        add.w   d1,d1
        add.l   d1,d0
        lea     DDM_MAP_BASE,a0
        moveq   #0,d2
        move.w  (a0,d0.l),d2
        andi.w  #$1ff,d2
        lsl.l   #7,d2                   ; * 128 bytes/tile
        lea     DDM_TILE_BASE,a1
        adda.l  d2,a1                   ; a1 = tile pixels

        ; dst = buf_base + HW_TOP_OFF + (tx - org_tx)*8 + (ty*16 - org_y)*HW_STRIDE
        move.w  d5,d0
        sub.w   a4_org_tx(pc),d0
        ext.l   d0
        asl.l   #3,d0                   ; * 8 bytes
        move.w  d6,d1
        lsl.w   #4,d1                   ; ty * 16
        sub.w   a4_org_y(pc),d1
        muls.w  #HW_STRIDE,d1
        add.l   d1,d0
        addi.l  #HW_TOP_OFF,d0
        lea     (a6,d0.l),a2

        move.l  a1,BLT_SADDR.w
        move.l  a2,BLT_DADDR.w
        move.w  #4,BLT_XCNT.w
        move.w  #16,BLT_YCNT.w
        bsr.w   blt_go_nh
.bt_ret:
        rts

ste_update_playfield:
        movem.l d0-d7/a0-a6,-(a7)

        ; Compute map dims
        move.w  DDM_MAP_ROW_B.l,d0
        lsr.w   #1,d0
        move.w  d0,map_w_tiles
        lsl.w   #4,d0                   ; map_w_px = W_tiles * 16
        move.w  DDM_MAP_H_PX.l,d1
        lsr.w   #4,d1
        move.w  d1,map_h_tiles

        ; Logical camera (exact current or midpoint interpolated)
        move.w  render_cam_x(pc),d2
        move.w  render_cam_y(pc),d3
        ; view_x = clamp(cam_x - 32, 0, map_w_px - 320)
        subi.w  #32,d2
        bpl.s   .vx_min_ok
        moveq   #0,d2
.vx_min_ok:
        move.w  d0,d4
        subi.w  #PLAY_W,d4
        bmi.s   .vx_zero
        cmp.w   d4,d2
        ble.s   .vx_ok
        move.w  d4,d2
        bra.s   .vx_ok
.vx_zero:
        moveq   #0,d2
.vx_ok:
        ; Clamp view_y >= 0
        tst.w   d3
        bpl.s   .vy_ok
        moveq   #0,d3
.vy_ok:
        move.w  d2,cur_view_x
        move.w  d3,cur_view_y

        move.w  d2,d4
        asr.w   #4,d4                   ; view_tx
        andi.w  #15,d2                  ; fine_x (0..15)
        move.b  d2,back_fine_x
        tst.w   d2
        beq.s   .lw8
        move.b  #4,back_linewid
        bra.s   .lw_ok
.lw8:   move.b  #8,back_linewid
.lw_ok:
        move.w  d3,d5
        asr.w   #4,d5                   ; view_ty

        ; Buffer pointers & state
        move.w  back_buf_idx(pc),d0
        move.w  d0,d1
        add.w   d1,d1                   ; b*2
        move.w  d1,d2
        add.w   d2,d2                   ; b*4
        lea     buf_bases(pc),a0
        movea.l (a0,d2.w),a6            ; a6 = BUF_BASE[b]

        ; Setup constant Blitter regs for 16x16 4-plane tile copies
        move.w  #2,BLT_SXINC.w
        move.w  #2,BLT_SYINC.w
        move.w  #2,BLT_DXINC.w
        move.w  #HW_STRIDE-8+2,BLT_DYINC.w ; 170
        move.w  #$ffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  #$ffff,BLT_EM3.w
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w
        move.b  #0,BLT_SKEW.w

        ; Check if recenter needed
        lea     buf_valid(pc),a0
        tst.w   (a0,d1.w)
        beq.w   .recenter
        lea     buf_level(pc),a0
        move.w  DDM_LEVEL.l,d6
        cmp.w   (a0,d1.w),d6
        bne.w   .recenter
        lea     buf_org_y(pc),a0
        move.w  (a0,d1.w),d6            ; org_y
        move.w  d3,d7
        sub.w   d6,d7                   ; view_y - org_y
        bmi.w   .recenter
        cmpi.w  #15,d7
        bgt.w   .recenter
        lea     buf_org_tx(pc),a0
        move.w  (a0,d1.w),d7            ; org_tx
        move.w  d4,d6
        sub.w   d7,d6                   ; view_tx - org_tx (keep within [-128, +128])
        cmpi.w  #128,d6
        bgt.w   .recenter
        cmpi.w  #-128,d6
        blt.w   .recenter
        ; Large jump check vs previous view_tx/view_ty
        lea     buf_tx(pc),a0
        move.w  d4,d6
        sub.w   (a0,d1.w),d6
        cmpi.w  #2,d6
        bgt.w   .recenter
        cmpi.w  #-2,d6
        blt.w   .recenter
        lea     buf_ty(pc),a0
        move.w  d5,d6
        sub.w   (a0,d1.w),d6
        cmpi.w  #1,d6
        bgt.w   .recenter
        cmpi.w  #-1,d6
        blt.w   .recenter

        ; Incremental update!
        lea     buf_org_tx(pc),a0
        move.w  (a0,d1.w),a4_org_tx
        lea     buf_org_y(pc),a0
        move.w  (a0,d1.w),a4_org_y

        ; Horizontal columns entering?
        lea     buf_tx(pc),a0
        move.w  (a0,d1.w),d7            ; old_tx
        cmp.w   d4,d7
        beq.s   .chk_y_inc
        bgt.s   .inc_left
.inc_right:
        ; Draw columns old_tx+21 .. view_tx+20 (up to 2 cols)
        addi.w  #21,d7
        move.w  d4,d3
        addi.w  #20,d3
.ir_col:
        move.w  d5,d6                   ; start ty = view_ty
        move.w  #10,d0                  ; 11 rows (view_ty..view_ty+10)
.ir_row:
        movem.w d0-d1/d3-d5/d7,-(a7)
        move.w  d7,d5                   ; d5 = tx
        bsr.w   blit_tile_xy
        movem.w (a7)+,d0-d1/d3-d5/d7
        addq.w  #1,d6
        dbra    d0,.ir_row
        addq.w  #1,d7
        cmp.w   d3,d7
        ble.s   .ir_col
        bra.s   .chk_y_inc

.inc_left:
        ; Draw columns view_tx .. old_tx-1
        move.w  d4,d7
        lea     buf_tx(pc),a0
        move.w  (a0,d1.w),d3
        subq.w  #1,d3
.il_col:
        move.w  d5,d6
        move.w  #10,d0
.il_row:
        movem.w d0-d1/d3-d5/d7,-(a7)
        move.w  d7,d5
        bsr.w   blit_tile_xy
        movem.w (a7)+,d0-d1/d3-d5/d7
        addq.w  #1,d6
        dbra    d0,.il_row
        addq.w  #1,d7
        cmp.w   d3,d7
        ble.s   .il_col

.chk_y_inc:
        ; Vertical row entering? (reload d1 explicitly after blit_tile_xy!)
        move.w  back_buf_idx(pc),d1
        add.w   d1,d1
        lea     buf_ty(pc),a0
        move.w  (a0,d1.w),d7            ; old_ty
        cmp.w   d5,d7
        beq.s   .inc_done
        bgt.s   .inc_up
.inc_down:
        move.w  d5,d6
        addi.w  #10,d6                  ; bottom entering row
        bra.s   .iy_draw
.inc_up:
        move.w  d5,d6                   ; top entering row
.iy_draw:
        move.w  d4,d7                   ; start tx = view_tx
        move.w  #20,d0                  ; 21 cols
.iy_lp:
        movem.w d0/d4-d7,-(a7)
        move.w  d7,d5
        bsr.w   blit_tile_xy
        movem.w (a7)+,d0/d4-d7
        addq.w  #1,d7
        dbra    d0,.iy_lp

.inc_done:
        bra.s   .finish_disp

.recenter:
        lea     buf_valid(pc),a0
        move.w  #1,(a0,d1.w)
        lea     buf_level(pc),a0
        move.w  DDM_LEVEL.l,(a0,d1.w)
        lea     buf_org_tx(pc),a0
        move.w  d4,(a0,d1.w)
        move.w  d4,a4_org_tx
        ; org_y = view_ty << 4 (keeps ty*16 - org_y >= 0 inside 192-line buffer)
        move.w  d5,d6
        lsl.w   #4,d6
        lea     buf_org_y(pc),a0
        move.w  d6,(a0,d1.w)
        move.w  d6,a4_org_y

        ; Draw full 21 x 11 visible tile grid
        move.w  d5,d6                   ; ty = view_ty
        move.w  #10,d3                  ; 11 rows
.rc_row:
        move.w  d4,d7                   ; tx = view_tx
        move.w  #20,d0                  ; 21 cols
.rc_col:
        movem.w d0/d3-d7,-(a7)
        move.w  d7,d5
        bsr.w   blit_tile_xy
        movem.w (a7)+,d0/d3-d7
        addq.w  #1,d7
        dbra    d0,.rc_col
        addq.w  #1,d6
        dbra    d3,.rc_row

.finish_disp:
        move.w  back_buf_idx(pc),d1
        add.w   d1,d1
        lea     buf_tx(pc),a0
        move.w  d4,(a0,d1.w)
        lea     buf_ty(pc),a0
        move.w  d5,(a0,d1.w)

        ; Compute back_disp_addr = buf_base + HW_TOP_OFF + (view_tx - org_tx)*8 + (view_y - org_y)*HW_STRIDE
        move.w  d4,d0
        sub.w   a4_org_tx(pc),d0
        ext.l   d0
        asl.l   #3,d0
        move.w  cur_view_y(pc),d2
        sub.w   a4_org_y(pc),d2
        muls.w  #HW_STRIDE,d2
        add.l   d2,d0
        addi.l  #HW_TOP_OFF,d0
        lea     (a6,d0.l),a5
        move.l  a5,back_disp_addr
        move.w  #1,dd_play_ready

        movem.l (a7)+,d0-d7/a0-a6
        rts

; ============================================================================
; +28: Unified Clipped STE Blitter Masked Sprite Drawer (replaces $01266e)
; Inputs: d0.w = world_x, d1.w = world_y, d2.w = w_words (1..4),
;         d3.w = h_lines, a0 = src_ptr, a1 = remap_fn_ptr (0 if none)
; ============================================================================
dd_draw_sprite:
        tst.w   dd_ste_enabled
        beq.s   .orig
        tst.w   dd_play_active
        beq.s   .orig
        bra.w   ste_draw_sprite
.orig:
        movea.l DDM_ST_FRONT.l,a4
        jmp     $012674.l

ste_draw_sprite:
        movem.l d0-d7/a0-a6,-(a7)
        ; Screen coordinates relative to cur_view_x / cur_view_y
        sub.w   cur_view_x(pc),d0       ; sx
        sub.w   cur_view_y(pc),d1       ; sy
        tst.w   d2
        ble.w   .done
        cmpi.w  #4,d2
        bgt.w   .done
        tst.w   d3
        ble.w   .done

        ; Vertical clip to [0, 160) BEFORE mask lookup or software color remap
        tst.w   d1
        bpl.s   .y_top_ok
        add.w   d1,d3                   ; h_rem = h + sy
        ble.w   .done
        neg.w   d1                      ; skip_rows = -sy
        move.w  d2,d4
        lsl.w   #3,d4                   ; row_bytes = w_words * 8
        mulu.w  d4,d1
        adda.l  d1,a0
        moveq   #0,d1
        bra.s   .y_bot_chk
.y_top_ok:
        cmpi.w  #PLAY_H,d1
        bge.w   .done
.y_bot_chk:
        move.w  d1,d4
        add.w   d3,d4
        cmpi.w  #PLAY_H,d4
        ble.s   .y_ok
        move.w  #PLAY_H,d3
        sub.w   d1,d3
        ble.w   .done
.y_ok:
        ; Horizontal clip in buffer pixel coordinates [vis_L, vis_R)
        ; where vis_L = back_fine_x, vis_R = back_fine_x + 320
        moveq   #0,d4
        move.b  back_fine_x(pc),d4      ; vis_L
        add.w   d4,d0                   ; buf_x = sx + back_fine_x
        move.w  d4,d5
        addi.w  #PLAY_W,d5              ; vis_R = vis_L + 320

        ; Sprite interval [buf_x, buf_x + w_words*16)
        move.w  d2,d7
        lsl.w   #4,d7                   ; w_px
        add.w   d0,d7                   ; spr_R

        ; clip_L = max(buf_x, vis_L), clip_R = min(spr_R, vis_R)
        move.w  d0,spr_clip_l
        cmp.w   d4,d0
        bge.s   .cl_ok
        move.w  d4,spr_clip_l
.cl_ok:
        move.w  d7,spr_clip_r
        cmp.w   d5,d7
        ble.s   .cr_ok
        move.w  d5,spr_clip_r
.cr_ok:
        move.w  spr_clip_r(pc),d4
        sub.w   spr_clip_l(pc),d4
        ble.w   .done                   ; completely off-screen horizontally

        ; Save d0=buf_x, d1=sy, d2=w_words, d3=h_lines, a0=unremapped src
        move.w  d0,spr_buf_x
        move.w  d1,spr_sy
        move.w  d2,spr_w_words
        move.w  d3,spr_h
        move.l  a0,spr_src_ptr

        ; Build/fetch 1-plane mask from unremapped src (remappers preserve 0 <-> non-zero!)
        bsr.w   get_sprite_mask         ; returns a4 = mask_ptr (0 if oversized)
        move.l  a4,d4
        beq.w   .done
        move.l  a4,spr_mask_ptr

        ; Optional color remap with 4-slot cache ($0b2e00..$0b3fff)
        ; Slot hash = (remap_fn >> 5) & 3 (Billy=0, BlkGry=1, WhtGry=2, Dark=3)
        move.l  a1,d4
        beq.w   .no_remap
        move.w  spr_w_words(pc),d5
        mulu.w  spr_h(pc),d5            ; total_words = w_words * h_lines
        cmpi.w  #REMAP_MAX_WORDS,d5
        bhi.s   .rm_uncached
        lsr.w   #5,d4
        andi.w  #3,d4
        mulu.w  #REMAP_SLOT_SZ,d4
        lea     REMAP_CACHE_BASE,a2
        adda.w  d4,a2
        move.l  spr_src_ptr(pc),d0
        cmp.l   (a2),d0                 ; tag: unremapped src_ptr
        bne.s   .rm_miss
        cmp.l   4(a2),a1                ; tag: remap_fn_ptr
        bne.s   .rm_miss
        cmp.w   8(a2),d5                ; tag: total_words
        bne.s   .rm_miss
        lea     12(a2),a2               ; CACHE HIT (~35 cycles vs ~25,000!)
        move.l  a2,spr_src_ptr
        bra.s   .no_remap
.rm_miss:
        move.l  d0,(a2)                 ; write tags before jsr (a1)
        move.l  a1,4(a2)
        move.w  d5,8(a2)
        movem.l d5/a2,-(a7)
        movea.l d0,a0
        move.w  spr_w_words(pc),d2
        move.w  spr_h(pc),d3
        jsr     (a1)                    ; writes DDM_REMAP_BUF ($023810)
        movem.l (a7)+,d5/a2
        lea     DDM_REMAP_BUF,a0
        lea     12(a2),a3
        move.l  a3,spr_src_ptr
        add.w   d5,d5                   ; total_words * 2 = total longs
        subq.w  #1,d5
.rm_cp: move.l  (a0)+,(a3)+
        dbra    d5,.rm_cp
        bra.s   .no_remap
.rm_uncached:
        movea.l spr_src_ptr(pc),a0
        move.w  spr_w_words(pc),d2
        move.w  spr_h(pc),d3
        jsr     (a1)
        move.l  #DDM_REMAP_BUF,spr_src_ptr
.no_remap:

        ; Compute destination word span [d_first .. d_last]
        move.w  spr_clip_l(pc),d4
        asr.w   #4,d4                   ; d_first
        move.w  spr_clip_r(pc),d5
        subq.w  #1,d5
        asr.w   #4,d5                   ; d_last
        move.w  d5,d7
        sub.w   d4,d7
        addq.w  #1,d7                   ; xcnt = d_last - d_first + 1 (1..5)
        move.w  d7,spr_xcnt

        ; Endmasks from clip_L & 15 and (clip_R - 1) & 15
        move.w  spr_clip_l(pc),d0
        andi.w  #15,d0
        move.l  #$0000ffff,d1
        lsr.w   d0,d1                   ; em_left
        move.w  spr_clip_r(pc),d0
        subq.w  #1,d0
        andi.w  #15,d0
        moveq   #15,d2
        sub.w   d0,d2
        move.w  #$ffff,d0
        lsl.w   d2,d0                   ; em_right
        cmpi.w  #1,d7
        bne.s   .em_multi
        and.w   d0,d1
        move.w  d1,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  #$ffff,BLT_EM3.w
        bra.s   .em_done
.em_multi:
        move.w  d1,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  d0,BLT_EM3.w
.em_done:

        ; Compute skew, FXSR, NFSR, source start column s_start, and n_reads
        move.w  spr_buf_x(pc),d0
        move.w  d0,d1
        andi.w  #15,d1                  ; skew (0..15)
        asr.w   #4,d0                   ; spr_col0 = floor(buf_x / 16)
        move.w  d4,d2
        sub.w   d0,d2                   ; s_col0 = d_first - spr_col0 (>= 0)
        move.w  d2,d3
        add.w   d7,d3
        subq.w  #1,d3                   ; s_col_last = s_col0 + xcnt - 1

        moveq   #0,d6                   ; flags = FXSR/NFSR
        move.w  d7,d5                   ; n_reads = xcnt
        move.w  d2,d0                   ; s_start = s_col0
        tst.w   d1
        beq.s   .skew_zero
        ; FXSR if s_col0 >= 1
        tst.w   d2
        beq.s   .no_fxsr
        ori.w   #$80,d6                 ; FXSR
        subq.w  #1,d0                   ; s_start = s_col0 - 1
        addq.w  #1,d5                   ; n_reads++
.no_fxsr:
        ; NFSR if s_col_last >= spr_w_words
        cmp.w   spr_w_words(pc),d3
        blt.s   .no_nfsr
        ori.w   #$40,d6                 ; NFSR
        subq.w  #1,d5                   ; n_reads--
.no_nfsr:
.skew_zero:
        or.w    d1,d6                   ; BLT_SKEW byte = FXSR|NFSR|skew
        move.b  d6,spr_skew_byte
        move.w  d0,spr_s_start
        move.w  d5,spr_n_reads

        ; dst_addr = back_disp_addr + sy * 176 + d_first * 8
        movea.l back_disp_addr(pc),a3
        move.w  spr_sy(pc),d0
        mulu.w  #HW_STRIDE,d0
        adda.l  d0,a3
        move.w  d4,d0
        ext.l   d0
        asl.l   #3,d0
        adda.l  d0,a3
        move.l  a3,spr_dst_addr

        ; --- Step 1: Save destination background strip (non-HOG, 4 planes at once) ---
        move.w  back_buf_idx(pc),d0
        move.w  d0,d1
        add.w   d1,d1
        lea     dirty_cnt(pc),a0
        move.w  (a0,d1.w),d2
        cmpi.w  #DIRTY_MAX,d2
        bge.w   .done                   ; stack full -> skip safely
        add.w   d1,d1                   ; b*4
        lea     save_ptr(pc),a1
        move.l  (a1,d1.w),d3            ; cur save addr
        move.w  d7,d4                   ; xcnt (16px clusters)
        lsl.w   #2,d4                   ; x_words = xcnt * 4
        move.w  d4,d5
        add.w   d5,d5                   ; bytes/row = xcnt * 8
        mulu.w  spr_h(pc),d5
        move.l  d3,d0
        add.l   d5,d0
        lea     sbuf_bases(pc),a2
        move.l  (a2,d1.w),d6
        addi.l  #SAVE_SIZE,d6
        cmp.l   d6,d0
        bhi.w   .done                   ; save pool full -> skip safely

        ; Push dirty entry {dst_addr, save_ptr, x_words, y_lines}
        move.l  d0,(a1,d1.w)
        move.w  back_buf_idx(pc),d6
        add.w   d6,d6
        addq.w  #1,(a0,d6.w)
        lea     dstack_bases(pc),a2
        movea.l (a2,d1.w),a2
        mulu.w  #12,d2
        adda.w  d2,a2
        move.l  a3,(a2)+
        move.l  d3,(a2)+
        move.w  d4,(a2)+
        move.w  spr_h(pc),(a2)+

        ; Save EM1..3 around save copy (save copy uses $ffff!)
        move.w  BLT_EM1.w,-(a7)
        move.w  BLT_EM2.w,-(a7)
        move.w  BLT_EM3.w,-(a7)
        move.w  #$ffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  #$ffff,BLT_EM3.w
        move.w  #2,BLT_SXINC.w
        move.w  #HW_STRIDE+2,d0
        sub.w   d4,d0
        sub.w   d4,d0
        move.w  d0,BLT_SYINC.w
        move.l  a3,BLT_SADDR.w
        move.w  #2,BLT_DXINC.w
        move.w  #2,BLT_DYINC.w
        move.l  d3,BLT_DADDR.w
        move.w  d4,BLT_XCNT.w
        move.w  spr_h(pc),BLT_YCNT.w
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w
        move.b  #0,BLT_SKEW.w
        bsr.w   blt_go_nh
        move.w  (a7)+,BLT_EM3.w
        move.w  (a7)+,BLT_EM2.w
        move.w  (a7)+,BLT_EM1.w

        ; --- Step 2: Punch 1-plane mask across all 4 planes (OP=4: ~S & D) ---
        move.w  spr_xcnt(pc),d7
        move.w  #8,BLT_DXINC.w
        move.w  #HW_STRIDE+8,d0
        move.w  d7,d1
        lsl.w   #3,d1
        sub.w   d1,d0                   ; DST_YINC = 176 - xcnt*8 + 8
        move.w  d0,BLT_DYINC.w

        move.w  spr_w_words(pc),d2
        move.w  d2,d0
        add.w   d0,d0                   ; mask row bytes = w_words * 2
        move.w  spr_n_reads(pc),d1
        subq.w  #1,d1
        add.w   d1,d1                   ; (n_reads - 1) * 2
        sub.w   d1,d0                   ; mask SYINC
        move.w  #2,BLT_SXINC.w
        move.w  d0,BLT_SYINC.w

        movea.l spr_mask_ptr(pc),a4
        move.w  spr_s_start(pc),d0
        add.w   d0,d0
        adda.w  d0,a4                   ; mask start word
        movea.l spr_dst_addr(pc),a3
        move.b  #2,BLT_HOP.w
        move.b  #4,BLT_OP.w             ; ~S & D
        move.b  spr_skew_byte(pc),BLT_SKEW.w

        moveq   #3,d6
.mask_pl:
        move.l  a4,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d7,BLT_XCNT.w
        move.w  spr_h(pc),BLT_YCNT.w
        bsr.w   blt_go_nh
        addq.l  #2,a3
        dbra    d6,.mask_pl

        ; --- Step 3: OR 4 color planes (OP=7: S | D) ---
        move.w  spr_w_words(pc),d2
        lsl.w   #3,d2                   ; color row bytes = w_words * 8
        move.w  spr_n_reads(pc),d1
        subq.w  #1,d1
        lsl.w   #3,d1                   ; (n_reads - 1) * 8
        sub.w   d1,d2                   ; color SYINC
        move.w  #8,BLT_SXINC.w
        move.w  d2,BLT_SYINC.w

        movea.l spr_src_ptr(pc),a4
        move.w  spr_s_start(pc),d0
        lsl.w   #3,d0
        adda.w  d0,a4                   ; color start word
        movea.l spr_dst_addr(pc),a3
        move.b  #7,BLT_OP.w             ; S | D

        moveq   #3,d6
.col_pl:
        move.l  a4,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d7,BLT_XCNT.w
        move.w  spr_h(pc),BLT_YCNT.w
        bsr.w   blt_go_nh
        addq.l  #2,a4
        addq.l  #2,a3
        dbra    d6,.col_pl

.done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Fetch or lazily build 1-plane mask (OR of 4 interleaved planes)
; Uses spr_src_ptr, spr_w_words, spr_h, d6 (1=remapped->dyn_mask)
; Returns a4 = mask pointer (word aligned). Preserves d0-d3/d7/a0-a3.
get_sprite_mask:
        movem.l d0-d3/d5/d7/a0-a3,-(a7)
        movea.l spr_src_ptr(pc),a0
        move.w  spr_w_words(pc),d2
        move.w  spr_h(pc),d3
        move.w  d2,d5
        mulu.w  d3,d5                   ; total words = w_words * h
        cmpi.w  #DYN_MASK_WORDS,d5      ; covers max sprite in DDM (320 words!)
        bls.s   .sz_ok
        suba.l  a4,a4
        bra.s   .ret
.sz_ok:

        ; Mutable ANIMATE.CRU sprites ($05b1b2..$05d8b1) shift pixels in place
        ; (e.g. Level 1 sliding double doors & wall breaks) -> never cache mask!
        cmpa.l  #$05b1b2,a0
        blo.s   .not_anim
        cmpa.l  #$05d8b2,a0
        blo.s   .dyn
.not_anim:

        ; Hash lookup in MASK_LUT (keyed on (a0, d5) -> 1024-entry direct-mapped cache)
        move.l  a0,d0
        lsr.l   #4,d0
        andi.w  #(MASK_LUT_CNT-1),d0
        lsl.w   #2,d0
        lea     MASK_LUT_BASE,a1
        move.l  (a1,d0.w),d1
        beq.s   .miss
        movea.l d1,a4
        cmp.l   (a4),a0                 ; tag: src_ptr
        bne.s   .miss
        cmp.w   4(a4),d5                ; tag: total_words
        bne.s   .miss
        lea     8(a4),a4
        bra.s   .ret

.miss:
        ; Allocate (8 + d5*2) bytes from MASK_POOL
        move.w  d5,d4
        add.w   d4,d4
        addq.w  #8,d4
        move.l  spr_pool_ptr(pc),d1
        move.l  d1,d7
        add.l   d4,d7
        cmpi.l  #MASK_POOL_END,d7
        bhi.s   .dyn
        move.l  d7,spr_pool_ptr
        movea.l d1,a4
        move.l  a0,(a4)+                ; tag: src_ptr
        move.w  d5,(a4)+                ; tag: total_words
        clr.w   (a4)+
        move.l  d1,(a1,d0.w)
        move.l  a4,d1
        bra.s   .build

.dyn:
        lea     SPR_DYN_MASK,a4
        move.l  a4,d1
.build:
        subq.w  #1,d5
.blp:   move.w  (a0)+,d0
        or.w    (a0)+,d0
        or.w    (a0)+,d0
        or.w    (a0)+,d0
        move.w  d0,(a4)+
        dbra    d5,.blp
        movea.l d1,a4
.ret:
        movem.l (a7)+,d0-d3/d5/d7/a0-a3
        rts

; ============================================================================
; 2-Phase Exact Midpoint Interpolation (12.5 Hz sim -> Locked 25.0 fps!)
; ============================================================================
; +40: replaces jsr $125ce.l at $010234
dd_loop_top:
        tst.w   dd_ste_enabled
        beq.s   .orig
        tst.w   dd_play_active
        beq.s   .orig
        tst.b   DDM_PAUSED.l
        bne.s   .paused
        tst.b   DDM_DEMO.l
        bne.s   .paused

        tst.w   interp_phase
        bne.s   .phase1

        ; --- Phase 0: snapshot prev cam + entities, restore bg, run sim! ---
        bsr.w   snapshot_prev_state
        bsr.w   ste_restore_dirty
        jmp     $01023a.l

.phase1:
        ; --- Phase 1: restore bg, SKIP sim ($1023a..$103a1), render exact curr! ---
        bsr.w   ste_restore_dirty
        jmp     $0103a2.l

.paused:
        clr.w   interp_phase
        clr.w   vbl_debt
        clr.w   prev_valid
        bsr.w   ste_restore_dirty
        jmp     $01023a.l

.orig:
        jsr     $0125ce.l
        jmp     $01023a.l

snapshot_prev_state:
        movem.l d0/a0-a1,-(a7)
        move.w  DDM_CAM_TX.l,d0
        lsl.w   #4,d0
        add.w   DDM_CAM_FX.l,d0
        move.w  d0,prev_cam_x
        move.w  DDM_CAM_TY.l,d0
        lsl.w   #4,d0
        add.w   DDM_CAM_FY.l,d0
        move.w  d0,prev_cam_y

        lea     DDM_ENT_BASE,a0
        lea     ENT_PREV_BUF,a1
        moveq   #DDM_ENT_CNT-1,d0
.slp:   move.w  0(a0),(a1)+             ; act
        move.w  4(a0),(a1)+             ; x
        move.w  6(a0),(a1)+             ; y
        clr.w   (a1)+                   ; pad
        lea     DDM_ENT_STRIDE(a0),a0
        dbra    d0,.slp
        move.w  #1,prev_valid
        movem.l (a7)+,d0/a0-a1
        rts

; +44: replaces lea.l $2955c.l,a0 at $0103a2 (right before sort-list build)
dd_sort_hook:
        tst.w   dd_ste_enabled
        beq.w   .orig
        tst.w   dd_play_active
        beq.w   .orig

        movem.l d0-d3/a0-a2,-(a7)
        ; Compute current camera pixels
        move.w  DDM_CAM_TX.l,d0
        lsl.w   #4,d0
        add.w   DDM_CAM_FX.l,d0         ; curr_cam_x
        move.w  DDM_CAM_TY.l,d1
        lsl.w   #4,d1
        add.w   DDM_CAM_FY.l,d1         ; curr_cam_y

        tst.w   interp_phase
        bne.w   .exact_curr
        tst.w   prev_valid
        beq.w   .exact_curr
        tst.b   DDM_PAUSED.l
        bne.w   .exact_curr
        tst.b   DDM_DEMO.l
        bne.w   .exact_curr

        ; Phase 0: midpoint camera if |delta| <= 32
        move.w  d0,d2
        sub.w   prev_cam_x(pc),d2
        cmpi.w  #32,d2
        bgt.w   .exact_curr
        cmpi.w  #-32,d2
        blt.w   .exact_curr
        move.w  d1,d3
        sub.w   prev_cam_y(pc),d3
        cmpi.w  #32,d3
        bgt.w   .exact_curr
        cmpi.w  #-32,d3
        blt.w   .exact_curr

        asr.w   #1,d2
        add.w   prev_cam_x(pc),d2
        move.w  d2,render_cam_x
        asr.w   #1,d3
        add.w   prev_cam_y(pc),d3
        move.w  d3,render_cam_y

        ; Temporarily apply midpoint (x, y) to active entities during sort-list build!
        lea     DDM_ENT_BASE,a0
        lea     ENT_PREV_BUF,a1
        lea     ENT_SAVED_BUF,a2
        moveq   #DDM_ENT_CNT-1,d0
.elp:
        move.w  4(a0),(a2)+             ; save real curr x
        move.w  6(a0),(a2)+             ; save real curr y
        tst.w   (a0)                    ; curr active?
        beq.s   .enxt
        tst.w   (a1)                    ; prev active?
        beq.s   .enxt
        move.w  4(a0),d2
        sub.w   2(a1),d2                ; dx = curr_x - prev_x
        cmpi.w  #32,d2
        bgt.s   .enxt
        cmpi.w  #-32,d2
        blt.s   .enxt
        move.w  6(a0),d3
        sub.w   4(a1),d3                ; dy = curr_y - prev_y
        cmpi.w  #32,d3
        bgt.s   .enxt
        cmpi.w  #-32,d3
        blt.s   .enxt
        asr.w   #1,d2
        add.w   2(a1),d2
        move.w  d2,4(a0)
        asr.w   #1,d3
        add.w   4(a1),d3
        move.w  d3,6(a0)
.enxt:
        addq.l  #8,a1
        lea     DDM_ENT_STRIDE(a0),a0
        dbra    d0,.elp
        move.w  #1,ent_saved_flag
        bra.s   .s_done

.exact_curr:
        move.w  d0,render_cam_x
        move.w  d1,render_cam_y
        clr.w   ent_saved_flag
.s_done:
        movem.l (a7)+,d0-d3/a0-a2
.orig:
        lea.l   DDM_ENT_BASE,a0
        jmp     $0103a8.l

restore_ent_pos:
        tst.w   ent_saved_flag
        beq.s   .ret
        clr.w   ent_saved_flag
        movem.l d0/a0-a1,-(a7)
        lea     DDM_ENT_BASE,a0
        lea     ENT_SAVED_BUF,a1
        moveq   #DDM_ENT_CNT-1,d0
.rlp:   move.w  (a1)+,4(a0)
        move.w  (a1)+,6(a0)
        lea     DDM_ENT_STRIDE(a0),a0
        dbra    d0,.rlp
        movem.l (a7)+,d0/a0-a1
.ret:
        rts

; ============================================================================
; +48: Dirty-Checked HUD (replaces $0104ac..$0104c3)
; ============================================================================
dd_hud_hook:
        tst.w   dd_ste_enabled
        beq.w   .orig
        tst.w   dd_play_active
        beq.w   .orig

        movem.l d0-d2/a0,-(a7)
        moveq   #0,d0
        cmpi.l  #$000200,DDM_SCR_HUD.l
        beq.s   .hb_ok
        moveq   #1,d0
.hb_ok:
        move.w  d0,d1
        add.w   d1,d1                   ; b*2
        move.w  d1,hud_b2
        lea     hud_valid(pc),a0
        tst.w   (a0,d1.w)
        beq.w   .force_all

        ; Check credits ($1f33a.b)
        lea     hc_cred(pc),a0
        move.b  DDM_CREDITS.l,d0
        cmp.b   (a0,d1.w),d0
        beq.s   .skip_cred
        move.b  d0,(a0,d1.w)
        jsr     $01f898.l
        move.w  hud_b2(pc),d1
.skip_cred:
        ; Check health bars ($2956e.b, $29594.b)
        lea     hc_hp1(pc),a0
        move.b  DDM_ENT_BASE+$12,d0
        cmp.b   (a0,d1.w),d0
        bne.s   .do_hp
        lea     hc_hp2(pc),a0
        move.b  DDM_ENT_BASE+DDM_ENT_STRIDE+$12,d0
        cmp.b   (a0,d1.w),d0
        beq.s   .skip_hp
.do_hp:
        lea     hc_hp1(pc),a0
        move.b  DDM_ENT_BASE+$12,(a0,d1.w)
        lea     hc_hp2(pc),a0
        move.b  DDM_ENT_BASE+DDM_ENT_STRIDE+$12,(a0,d1.w)
        jsr     $01f7ca.l
        move.w  hud_b2(pc),d1
.skip_hp:
        ; Check timer ($11e28.b; always draw if 0 for blink)
        move.b  DDM_TIME.l,d0
        beq.s   .do_time
        lea     hc_time(pc),a0
        cmp.b   (a0,d1.w),d0
        beq.s   .skip_time
.do_time:
        lea     hc_time(pc),a0
        move.b  d0,(a0,d1.w)
        jsr     $01f9a6.l
        move.w  hud_b2(pc),d1
.skip_time:
        ; Check lives + scores ($1f338.b, $1f339.b, $1f32c.l, $1f330.l)
        move.w  d1,d0
        add.w   d0,d0                   ; b*4
        lea     hc_sc1(pc),a0
        move.l  DDM_SCORE1.l,d2
        cmp.l   (a0,d0.w),d2
        bne.s   .do_sc
        lea     hc_sc2(pc),a0
        move.l  DDM_SCORE2.l,d2
        cmp.l   (a0,d0.w),d2
        bne.s   .do_sc
        lea     hc_lv1(pc),a0
        move.b  DDM_LIVES1.l,d2
        cmp.b   (a0,d1.w),d2
        bne.s   .do_sc
        lea     hc_lv2(pc),a0
        move.b  DDM_LIVES2.l,d2
        cmp.b   (a0,d1.w),d2
        beq.s   .skip_sc
.do_sc:
        lea     hc_sc1(pc),a0
        move.l  DDM_SCORE1.l,(a0,d0.w)
        lea     hc_sc2(pc),a0
        move.l  DDM_SCORE2.l,(a0,d0.w)
        lea     hc_lv1(pc),a0
        move.b  DDM_LIVES1.l,(a0,d1.w)
        lea     hc_lv2(pc),a0
        move.b  DDM_LIVES2.l,(a0,d1.w)
        jsr     $01f8b0.l
.skip_sc:
        movem.l (a7)+,d0-d2/a0
        jmp     $0104c4.l

.force_all:
        move.w  #1,(a0,d1.w)
        lea     hc_cred(pc),a0
        move.b  DDM_CREDITS.l,(a0,d1.w)
        lea     hc_hp1(pc),a0
        move.b  DDM_ENT_BASE+$12,(a0,d1.w)
        lea     hc_hp2(pc),a0
        move.b  DDM_ENT_BASE+DDM_ENT_STRIDE+$12,(a0,d1.w)
        lea     hc_time(pc),a0
        move.b  DDM_TIME.l,(a0,d1.w)
        lea     hc_lv1(pc),a0
        move.b  DDM_LIVES1.l,(a0,d1.w)
        lea     hc_lv2(pc),a0
        move.b  DDM_LIVES2.l,(a0,d1.w)
        move.w  d1,d0
        add.w   d0,d0
        lea     hc_sc1(pc),a0
        move.l  DDM_SCORE1.l,(a0,d0.w)
        lea     hc_sc2(pc),a0
        move.l  DDM_SCORE2.l,(a0,d0.w)
        movem.l (a7)+,d0-d2/a0
.orig:
        jsr     $01f898.l
        jsr     $01f7ca.l
        jsr     $01f9a6.l
        jsr     $01f8b0.l
        jmp     $0104c4.l

; ============================================================================
; +52: Loop tail parity & interp_phase toggle (replaces $0104f2..$0104ff)
; ============================================================================
dd_loop_tail:
        tst.w   dd_ste_enabled
        beq.s   .orig
        tst.w   dd_play_active
        beq.s   .orig
        tst.b   DDM_PAUSED.l
        bne.s   .orig
        tst.b   DDM_DEMO.l
        bne.s   .orig
        tst.w   interp_phase
        bne.s   .to_p0
        ; Finishing Phase 0 -> advance parity once per sim tick, next is Phase 1
        addq.b  #1,DDM_PARITY.l
        andi.b  #3,DDM_PARITY.l
        move.w  #1,interp_phase
        jmp     $010500.l
.to_p0:
        ; Finishing Phase 1 -> do NOT advance parity, next is Phase 0
        clr.w   interp_phase
        jmp     $010500.l
.orig:
        addq.b  #1,DDM_PARITY.l
        andi.b  #3,DDM_PARITY.l
        jmp     $010500.l

; ============================================================================
; +56: VBL Wait Cap (replaces $010530..$01053b: cumulative 4 VBLs/sim = 12.5 Hz!)
; Compensates overruns on BOTH Phase 0 and Phase 1 via clamped vbl_debt (0..4).
; ============================================================================
dd_vbl_wait:
        move.w  DDM_VBL_CNT.l,d0
        tst.w   dd_ste_enabled
        beq.s   .cap4
        tst.w   dd_play_active
        beq.s   .cap4
        tst.b   DDM_PAUSED.l
        bne.s   .cap2
        tst.b   DDM_DEMO.l
        bne.s   .cap2
        moveq   #2,d1
        tst.w   vbl_debt
        ble.s   .vw_cmp
        moveq   #1,d1
.vw_cmp:
        cmp.w   d1,d0
        bcs.s   .wait_more
        ; vbl_debt = clamp(vbl_debt + d0 - 2, 0, 4)
        move.w  vbl_debt(pc),d1
        add.w   d0,d1
        subq.w  #2,d1
        bpl.s   .vd_pos
        moveq   #0,d1
.vd_pos:
        cmpi.w  #4,d1
        ble.s   .vd_ok
        moveq   #4,d1
.vd_ok:
        move.w  d1,vbl_debt
        jmp     $01053c.l
.cap2:
        cmpi.w  #2,d0
        bcs.s   .wait_more
        jmp     $01053c.l
.cap4:
        cmpi.w  #4,d0
        bcs.s   .wait_more
        jmp     $01053c.l
.wait_more:
        jmp     $010528.l

; ============================================================================
; STE / Falcon Jaguar Pad 50 Hz Poller & Arcade 3-Button Dispatch
; ============================================================================
jag_poll_vbl:
        tst.w   jag_enabled
        beq.w   .jp_ret
        movem.l d0-d4/a0,-(a7)
        moveq   #0,d2                   ; d2 = P1 normalized buttons
        moveq   #0,d3                   ; d3 = P2 normalized buttons

        ; Group 4 ($ffee): D-pad + A (Kick) + Pause
        move.w  #$ffee,HW_JAG_DIR.w
        moveq   #19,d4
.jw4:   dbra    d4,.jw4
        move.w  HW_JAG_DIR.w,d0
        not.w   d0
        lsr.w   #8,d0
        move.b  d0,d1
        andi.b  #$0f,d1
        move.b  d1,jag_p1_dir           ; bit 0=U, 1=D, 2=L, 3=R (IKBD layout)
        lsr.w   #4,d0
        andi.b  #$0f,d0
        move.b  d0,jag_p2_dir
        move.w  HW_JAG_BTN.w,d1
        not.w   d1
        btst    #0,d1
        beq.s   .p1_nop
        bset    #JBTN_PAUSE,d2
.p1_nop:
        btst    #1,d1
        beq.s   .p1_noa
        bset    #JBTN_KICK,d2
.p1_noa:
        btst    #2,d1
        beq.s   .p2_nop
        bset    #JBTN_PAUSE,d3
.p2_nop:
        btst    #3,d1
        beq.s   .p2_noa
        bset    #JBTN_KICK,d3
.p2_noa:

        ; Group 3 ($ffdd): B (Jump) + P1 Keypad '1'
        move.w  #$ffdd,HW_JAG_DIR.w
        moveq   #19,d4
.jw3:   dbra    d4,.jw3
        move.w  HW_JAG_BTN.w,d1
        not.w   d1
        btst    #1,d1
        beq.s   .p1_nob
        bset    #JBTN_JUMP,d2
.p1_nob:
        btst    #3,d1
        beq.s   .p2_nob
        bset    #JBTN_JUMP,d3
.p2_nob:
        move.w  HW_JAG_DIR.w,d0
        not.w   d0
        btst    #11,d0
        beq.s   .p1_nok1
        bset    #JBTN_K1,d2
.p1_nok1:

        ; Group 2 ($ffbb): C (Punch) + P1 Keypad '2'
        move.w  #$ffbb,HW_JAG_DIR.w
        moveq   #19,d4
.jw2:   dbra    d4,.jw2
        move.w  HW_JAG_BTN.w,d1
        not.w   d1
        btst    #1,d1
        beq.s   .p1_noc
        bset    #JBTN_PUNCH,d2
.p1_noc:
        btst    #3,d1
        beq.s   .p2_noc
        bset    #JBTN_PUNCH,d3
.p2_noc:
        move.w  HW_JAG_DIR.w,d0
        not.w   d0
        btst    #11,d0
        beq.s   .p1_nok2
        bset    #JBTN_K2,d2
.p1_nok2:

        ; Group 1 ($ff77): Option (Start)
        move.w  #$ff77,HW_JAG_DIR.w
        moveq   #19,d4
.jw1:   dbra    d4,.jw1
        move.w  HW_JAG_BTN.w,d1
        not.w   d1
        btst    #1,d1
        beq.s   .p1_noo
        bset    #JBTN_OPT,d2
.p1_noo:
        btst    #3,d1
        beq.s   .p2_noo
        bset    #JBTN_OPT,d3
.p2_noo:

        ; Deselect all groups (Team Tap / adapter safe)
        move.w  #$ffff,HW_JAG_DIR.w

        ; Prime previous state on first poll so initial levels never fire phantom edges
        tst.w   jag_primed
        bne.s   .jp_edges
        move.w  #1,jag_primed
        move.b  d2,jag_p1_prev
        move.b  d2,jag_p1_held
        move.b  d3,jag_p2_prev
        move.b  d3,jag_p2_held
        clr.b   jag_p1_latch
        clr.b   jag_p2_latch
        bra.w   .jp_pop
.jp_edges:
        ; Update held + rising edges + latched combat buttons (bits 0..2)
        move.b  jag_p1_prev(pc),d0
        not.b   d0
        and.b   d2,d0                   ; d0 = P1 rising edges
        move.b  d2,jag_p1_prev
        move.b  d2,jag_p1_held
        move.b  d0,d4
        andi.b  #$07,d4
        or.b    d4,jag_p1_latch

        move.b  jag_p2_prev(pc),d1
        not.b   d1
        and.b   d3,d1                   ; d1 = P2 rising edges
        move.b  d3,jag_p2_prev
        move.b  d3,jag_p2_held
        move.b  d1,d4
        andi.b  #$07,d4
        or.b    d4,jag_p2_latch

        ; Pause toggle (Space = $20 -> DDM $0101a6 loop)
        move.b  d0,d4
        or.b    d1,d4
        btst    #JBTN_PAUSE,d4
        beq.s   .jp_title
        tst.w   dd_ste_enabled
        beq.s   .jp_pchk_f
        tst.w   dd_play_active
        beq.s   .jp_title
        bra.s   .jp_do_pause
.jp_pchk_f:
        tst.b   DDM_TITLE_F.l
        bne.s   .jp_title
.jp_do_pause:
        move.b  #$20,DDM_KEY_CHR.l

.jp_title:
        tst.b   DDM_TITLE_F.l
        beq.s   .jp_pop
        move.b  d1,d4
        andi.b  #$17,d4                 ; P2 Option/Punch/Jump/Kick
        bne.s   .jp_start2
        btst    #JBTN_K2,d0             ; P1 Keypad '2'
        bne.s   .jp_start2
        move.b  d0,d4
        andi.b  #$37,d4                 ; P1 Option/Punch/Jump/Kick/'1'
        beq.s   .jp_pop
        move.b  #$31,DDM_KEY_CHR.l      ; '1' = 1P start
        bra.s   .jp_pop
.jp_start2:
        move.b  #$32,DDM_KEY_CHR.l      ; '2' = 2P start
.jp_pop:
        movem.l (a7)+,d0-d4/a0
.jp_ret:
        rts

; +64: replaces move.b $11e2d.l,d0 at $015580 (Player 1)
dd_p1_input:
        move.b  DDM_JOY1.l,d0
        lea     DDM_P1_DEB.l,a1
        moveq   #0,d2
        bra.s   merge_player_input

; +68: replaces move.b $11e2c.l,d0 at $01554c (Player 2)
dd_p2_input:
        move.b  DDM_JOY0.l,d0
        lea     DDM_P2_DEB.l,a1
        moveq   #1,d2

; Shared IKBD + JagPad + 3-button Keyboard merge -> jmp $0154de.l
merge_player_input:
        btst    #7,d0
        beq.s   .mpi_clr
        tst.b   (a1)
        beq.s   .mpi_jag
        andi.b  #$7f,d0
        bra.s   .mpi_jag
.mpi_clr:
        sf.b    (a1)
.mpi_jag:
        moveq   #0,d1                   ; d1 = latched combat buttons
        moveq   #0,d3                   ; d3 = held combat buttons
        tst.w   jag_enabled
        beq.s   .mpi_kbd
        move.w  sr,-(a7)
        move.w  #$2700,sr
        lea     jag_p1_latch(pc),a1
        move.b  (a1,d2.w),d1
        clr.b   (a1,d2.w)
        move.w  (a7)+,sr
        lea     jag_p1_held(pc),a1
        move.b  (a1,d2.w),d3
        lea     jag_p1_dir(pc),a1
        or.b    (a1,d2.w),d0
.mpi_kbd:
        tst.w   d2                      ; Player 1 also gets 3-button keyboard (Arrows + Z/X/C)
        bne.s   .mpi_fin
        move.w  sr,-(a7)
        move.w  #$2700,sr
        or.b    kbd_p1_latch(pc),d1
        clr.b   kbd_p1_latch
        move.w  (a7)+,sr
        or.b    kbd_p1_held(pc),d3
        or.b    kbd_p1_dir(pc),d0
.mpi_fin:
        move.b  d1,cur_arcade_btn
        move.b  d3,cur_arcade_held
        tst.b   d1
        beq.s   .mpi_go
        bset    #7,d0                   ; fresh arcade button edge always triggers
.mpi_go:
        jmp     $0154de.l

; +72: replaces move.b $14(a0),d1; cmp.b #$36,d1 at $015e42 (mid-air Jump Kick)
dd_midair_hook:
        cmpa.l  #DDM_ENT_BASE,a0
        beq.s   .ma_plr
        cmpa.l  #DDM_ENT_BASE+DDM_ENT_STRIDE,a0
        bne.s   .ma_done
.ma_plr:
        move.b  cur_arcade_btn(pc),d1
        andi.b  #$05,d1                 ; Punch (C) or Kick (A)
        beq.s   .ma_done
        cmpi.b  #12,$15(a0)
        bcc.s   .ma_done
        move.b  $14(a0),d1
        cmpi.b  #$1a,d1
        beq.s   .ma_r
        cmpi.b  #$1b,d1
        beq.s   .ma_r
        cmpi.b  #$1d,d1
        beq.s   .ma_l
        cmpi.b  #$1e,d1
        bne.s   .ma_done
.ma_l:
        clr.b   cur_arcade_btn
        move.b  #$1f,$14(a0)            ; Flying Jump Kick Left
        move.w  #$4e,$16(a0)
        bra.s   .ma_done
.ma_r:
        clr.b   cur_arcade_btn
        move.b  #$1c,$14(a0)            ; Flying Jump Kick Right
        move.w  #$13,$16(a0)
.ma_done:
        move.b  $14(a0),d1
        cmpi.b  #$36,d1
        jmp     $015e4a.l

; +76: replaces move.w $16(a0),d7; subi.w #$3b,d7 at $016730 (3-button dispatch)
dd_arcade_attack:
        cmpa.l  #DDM_ENT_BASE,a0
        beq.s   .aa_plr
        cmpa.l  #DDM_ENT_BASE+DDM_ENT_STRIDE,a0
        bne.w   .aa_orig
.aa_plr:
        moveq   #0,d2
        move.b  cur_arcade_btn(pc),d2
        beq.w   .aa_orig
        clr.b   cur_arcade_btn
        moveq   #0,d3
        move.b  cur_arcade_held(pc),d3
        move.b  DDM_ACT_IN.l,d0
        andi.w  #$0f,d0                 ; 1=U, 2=D, 4=L, 8=R
        moveq   #0,d4                   ; d4 = 0 facing right, 1 facing left
        cmpi.w  #$3b,$16(a0)
        bcs.s   .aa_fr
        moveq   #1,d4
.aa_fr:
        clr.b   $15(a0)
        clr.w   $18(a0)
        bclr.b  #7,DDM_ACT_IN.l

        ; Jump + Attack chord -> immediate Flying Jump Kick ($1c right / $1f left)
        btst    #JBTN_JUMP,d2
        beq.s   .aa_chk_atk_jump
        move.b  d3,d1
        andi.b  #$05,d1
        bne.s   .aa_jk
        ; Jump (B) alone
        movem.w d0/d2-d4,-(a7)
        jsr     $01681a.l
        movem.w (a7)+,d0/d2-d4
        beq.w   .aa_66d8
        btst    #3,d0                   ; D-pad Right
        beq.s   .aa_jl
        move.b  #$1b,$14(a0)
        jmp     $016002.l
.aa_jl:
        btst    #2,d0                   ; D-pad Left
        beq.s   .aa_jv
        move.b  #$1e,$14(a0)
        jmp     $016002.l
.aa_jv:
        move.b  #$1a,$14(a0)
        tst.w   d4
        beq.s   .aa_jvgo
        move.b  #$1d,$14(a0)
.aa_jvgo:
        jmp     $016002.l

.aa_chk_atk_jump:
        btst    #JBTN_JUMP,d3
        beq.s   .aa_nojk
.aa_jk:
        move.b  #$1c,$14(a0)
        tst.w   d4
        beq.s   .aa_jkgo
        move.b  #$1f,$14(a0)
.aa_jkgo:
        jmp     $016002.l

.aa_nojk:
        ; Weapon swing / pickup check (Punch C or Kick A)
        tst.w   $1a(a0)
        beq.s   .aa_pick
        moveq   #$2a,d1
        tst.w   d4
        beq.s   .aa_wgo
        moveq   #$2b,d1
.aa_wgo:
        jmp     $01680c.l
.aa_pick:
        movem.w d0/d2-d4,-(a7)
        jsr     $020e70.l
        movem.w (a7)+,d0/d2-d4
        bmi.w   .aa_pick_neg
        bne.w   .aa_6002
        movem.w d0/d2-d4,-(a7)
        jsr     $01681a.l
        movem.w (a7)+,d0/d2-d4
        beq.w   .aa_66d8

        ; Punch (C)
        btst    #JBTN_PUNCH,d2
        beq.w   .aa_kick
        tst.w   d4
        bne.s   .aa_p_left
        ; Facing right
        btst    #2,d0                   ; Back (Left) -> Elbow Smash
        bne.s   .aa_elb_r
        btst    #1,d0                   ; Down -> Uppercut/Headbutt
        bne.s   .aa_up_r
        btst    #3,d0                   ; Forward (Right) -> Grab else 1-2 Punch
        beq.s   .aa_12_r
        jsr     $01792c.l
        cmpi.b  #$36,$14(a0)
        beq.w   .aa_6002
.aa_12_r:
        move.b  #$12,$14(a0)
        bra.w   .aa_6002
.aa_elb_r:
        move.b  #$16,$14(a0)
        bra.w   .aa_6002
.aa_up_r:
        move.b  #$14,$14(a0)
        bra.w   .aa_6002
.aa_p_left:
        btst    #3,d0                   ; Back (Right) -> Elbow Smash
        bne.s   .aa_elb_l
        btst    #1,d0                   ; Down -> Uppercut/Headbutt
        bne.s   .aa_up_l
        btst    #2,d0                   ; Forward (Left) -> Grab else 1-2 Punch
        beq.s   .aa_12_l
        jsr     $017a04.l
        cmpi.b  #$36,$14(a0)
        beq.w   .aa_6002
.aa_12_l:
        move.b  #$13,$14(a0)
        bra.w   .aa_6002
.aa_elb_l:
        move.b  #$17,$14(a0)
        bra.w   .aa_6002
.aa_up_l:
        move.b  #$15,$14(a0)
        bra.w   .aa_6002

        ; Kick (A)
.aa_kick:
        tst.w   d4
        bne.s   .aa_k_left
        ; Facing right
        btst    #2,d0                   ; Back (Left) -> Back Spin Kick
        bne.s   .aa_bk_r
        btst    #1,d0                   ; Down -> Uppercut/Low
        bne.s   .aa_up_r
        btst    #3,d0                   ; Forward (Right) -> Grab else Kick
        beq.s   .aa_kk_r
        jsr     $01792c.l
        cmpi.b  #$36,$14(a0)
        beq.s   .aa_6002
.aa_kk_r:
        move.b  #$18,$14(a0)
        bra.s   .aa_6002
.aa_bk_r:
        move.b  #$20,$14(a0)
        bra.s   .aa_6002
.aa_k_left:
        btst    #3,d0                   ; Back (Right) -> Back Spin Kick
        bne.s   .aa_bk_l
        btst    #1,d0                   ; Down -> Uppercut/Low
        bne.s   .aa_up_l
        btst    #2,d0                   ; Forward (Left) -> Grab else Kick
        beq.s   .aa_kk_l
        jsr     $017a04.l
        cmpi.b  #$36,$14(a0)
        beq.s   .aa_6002
.aa_kk_l:
        move.b  #$19,$14(a0)
        bra.s   .aa_6002
.aa_bk_l:
        move.b  #$21,$14(a0)
        bra.s   .aa_6002

.aa_pick_neg:
        tst.w   d4
        bne.s   .aa_pn_l
        jmp     $0167f8.l
.aa_pn_l:
        jmp     $016802.l
.aa_6002:
        jmp     $016002.l
.aa_66d8:
        jmp     $0166d8.l
.aa_orig:
        move.w  $16(a0),d7
        subi.w  #$3b,d7
        jmp     $016738.l

; ============================================================================
; +92: Widescreen Spawn Lookahead (replaces $01e574..$01e57f)
; On 320px STE widescreen (view_right extends +32px further than 256px ST), add +112 px
; lookahead for background overlays & hidden wall/door entities (act < 0: $fffe/$ffff)
; so intact walls/doors always spawn off-screen right before scrolling into view.
; ============================================================================
dd_spawn_hook:
        movea.l $01eb7a.l,a1
        move.w  $0(a1),d1
        tst.w   dd_ste_enabled
        beq.s   .sp_cmp
        tst.w   dd_play_active
        beq.s   .sp_cmp
        tst.w   $a(a1)
        bpl.s   .sp_cmp
        addi.w  #112,d0
.sp_cmp:
        cmp.w   d1,d0
        jmp     $01e580.l

; ============================================================================
; STE / Mega STE / Falcon Arcade DMA Audio Hooks ($0da000 engine)
; ============================================================================
; Cookie-free 68020/030 I+D cache flush after loading BAR1.DD into $0da000
flush_icache_safe:
        movem.l d0/a0-a2,-(a7)
        movea.l a7,a2
        movea.l $10.w,a1
        lea     .fi_done(pc),a0
        move.l  a0,$10.w                ; illegal instruction trap (68000 safe)
        dc.w    $4e7a,$0002             ; movec cacr,d0
        ori.w   #$0808,d0               ; clear I + D cache (68020/030)
        dc.w    $4e7b,$0002             ; movec d0,cacr
.fi_done:
        movea.l a2,a7
        move.l  a1,$10.w
        movem.l (a7)+,d0/a0-a2
        rts

; +80: replaces lea.l $2955c.l,a0 at $02017c (music_init)
dd_music_init_hook:
        tst.w   has_dma
        bne.s   .mi_dma
        rts                             ; STfm: skip dead .DD loads
.mi_dma:
        movem.l d0-d2/a0-a2/a5-a6,-(a7)
        lea     $0da000.l,a5            ; BAR1.DD -> dd_audio.bin
        lea     $020132.l,a6
        jsr     $010f8c.l
        lea     $0dc800.l,a5            ; SCALE.DD -> ARC_MUS.BIN
        lea     $02011a.l,a6
        jsr     $010f8c.l
        bsr.s   flush_icache_safe
        move.w  is_falcon(pc),d0
        jsr     $0da000.l               ; dma_init(is_falcon)
        move.w  #1,dma_ready
        moveq   #5,d0                   ; Song 5 = Title / Credits
        jsr     $0da008.l
        movem.l (a7)+,d0-d2/a0-a2/a5-a6
        rts

; +84: replaces lea.l $298ec.l,a5 at $020156 (sfx_load)
dd_sfx_load_hook:
        tst.w   dma_ready
        beq.s   .sl_orig
        movem.l d0-d2/a0-a2/a5-a6,-(a7)
        lea     $0298ec.l,a5            ; LINK1.DD -> ARC_SFX.BIN
        lea     $02010e.l,a6
        jsr     $010f8c.l
        movem.l (a7)+,d0-d2/a0-a2/a5-a6
        rts
.sl_orig:
        lea     $0298ec.l,a5
        jmp     $02015c.l

; +88: replaces $020312..$02031b (sfx_trigger: a6 = original DDM SFX addr)
dd_sfx_play_hook:
        tst.w   dma_ready
        beq.s   .sp_orig
        jsr     $0da00c.l               ; dma_play_sfx (zero Timer A / YM mirrors!)
        rts
.sp_orig:
        movem.l d0/a5,-(a7)
        movea.l $020386.l,a5
        jmp     $02031c.l

; ============================================================================
; +96: PPLZ LZSS Depacker Hook at $011e30 (16 bytes replaced)
; Supports 'PPLZ' ($50504c5a) LZSS assets for smaller HAGA cache footprint &
; faster loading, while falling back cleanly to original 'Vice'/Huffman CRU.
; Entry: a6 = source buffer, a3 = destination buffer (32,034 B Degas PI1)
; Format: 'PPLZ' (4B) + u32 uncompressed_len (4B) + LZSS stream:
;   flag byte (LSB first): 0 = literal byte, 1 = match (b0, b1):
;     off = (((b0 & 0x0f) << 8) | b1) + 1 (1..4096)
;     len = (b0 >> 4) + 3 (3..18)
; ============================================================================
dd_cru_depack:
        move.l  (a6),d7
        cmpi.l  #$50505257,d7           ; 'PPRW'? (1:1 raw planar sprite sheet)
        beq.s   .pprw
        cmpi.l  #$50504333,d7           ; 'PPC3'? (DP-optimal C3 byte-aligned LZSS)
        beq.s   .ppc3
        cmpi.l  #$50504c5a,d7           ; 'PPLZ'?
        beq.s   .pplz
        cmpi.l  #$56696365,d7           ; original 'Vice' check
        bne.s   .orig_nv
        addq.l  #4,a6
.orig_nv:
        jmp     $00011e40.l

.pprw:
        movem.l d0/a0-a1,-(a7)
        lea     4(a6),a0                ; 32-byte palette after 'PPRW'
        lea     2(a3),a1                ; PI1 palette slot at ($022004)-32
        moveq   #7,d0
.rw_pal:
        move.l  (a0)+,(a1)+
        dbra    d0,.rw_pal
        move.l  #$52415731,(a1)+        ; 'RAW1' marker at ($022004)
        move.l  a0,(a1)                 ; ptr to u32 len + PPLZ LZSS stream
        movem.l (a7)+,d0/a0-a1
        rts

.ppc3:
        movem.l d0-d7/a0-a6,-(a7)
        addq.l  #4,a6                   ; skip 'PPC3'
.c3_lp: moveq   #0,d0
        move.b  (a6)+,d0
        beq.s   .c3_done                ; 0 = end of stream
        bmi.s   .c3_mat
        subq.w  #1,d0                   ; 1..127 literals
.c3_lt: move.b  (a6)+,(a3)+
        dbra    d0,.c3_lt
        bra.s   .c3_lp
.c3_mat:
        move.w  d0,d1
        andi.w  #$003f,d1               ; cnt = c & 0x3f
        btst    #6,d0
        bne.s   .c3_far
        addq.w  #2,d1                   ; near: copy (cnt+2)+1 bytes -> dbra = cnt+2
        moveq   #0,d2
        move.b  (a6)+,d2                ; 1-byte offset (1..255)
        bra.s   .c3_cp
.c3_far:
        addq.w  #3,d1                   ; far: copy (cnt+3)+1 bytes -> dbra = cnt+3
        moveq   #0,d2
        move.b  (a6)+,d2
        lsl.w   #8,d2
        move.b  (a6)+,d2                ; 2-byte big-endian offset (1..65535)
.c3_cp:
        neg.l   d2
        lea     (a3,d2.l),a4
.c3_cl: move.b  (a4)+,(a3)+
        dbra    d1,.c3_cl
        bra.s   .c3_lp
.c3_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

.pplz:
        movem.l d0-d7/a0-a6,-(a7)
        addq.l  #4,a6                   ; skip magic
        bsr.s   pplz_stream
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Decode PPLZ stream (u32 len + LZSS tokens) from a6 -> a3
pplz_stream:
        move.l  (a6)+,d3                ; uncompressed length
        lea     (a3,d3.l),a0            ; end pointer
.lz_blk:
        cmpa.l  a0,a3
        bcc.s   .lz_done
        move.b  (a6)+,d1                ; flag byte
        moveq   #7,d2                   ; 8 tokens per flag byte
.lz_bit:
        lsr.b   #1,d1
        bcs.s   .lz_mat
        move.b  (a6)+,(a3)+             ; literal
        cmpa.l  a0,a3
        bcc.s   .lz_done
        dbra    d2,.lz_bit
        bra.s   .lz_blk
.lz_mat:
        moveq   #0,d0
        move.b  (a6)+,d0                ; hi: len-3 (7..4) | off hi (3..0)
        move.w  d0,d3
        lsr.w   #4,d3
        addq.w  #2,d3                   ; (len-3) -> dbra count = len-1
        andi.w  #$000f,d0
        lsl.w   #8,d0
        move.b  (a6)+,d0                ; off lo
        addq.w  #1,d0                   ; off = 1..4096
        neg.l   d0
        lea     (a3,d0.l),a4            ; match src
.lz_cp:
        move.b  (a4)+,(a3)+
        dbra    d3,.lz_cp
        cmpa.l  a0,a3
        bcc.s   .lz_done
        dbra    d2,.lz_bit
        bra.s   .lz_blk
.lz_done:
        rts

; ============================================================================
; +108: 1:1 Raw Planar Sprite Loader Hook at $012236 (6 B)
; If (a0) == 'RAW1', stream LZSS-packed 1:1 planar cuts directly to a1
; and return updated end pointer in a1; otherwise run original cut_sprites.
; ============================================================================
dd_cut_sprites:
        cmpi.l  #$52415731,(a0)         ; 'RAW1'?
        beq.s   .cs_raw
        moveq   #0,d0
        move.l  d0,d1
        move.l  d1,d2
        jmp     $0001223c.l
.cs_raw:
        movem.l d0-d7/a0/a2-a6,-(a7)
        movea.l 4(a0),a6                ; ptr to u32 len + PPLZ LZSS stream
        move.l  (a6),-(a7)              ; save uncompressed length
        movea.l a1,a3                   ; dst = sprite pool pointer
        bsr.s   pplz_stream
        move.l  (a7)+,d0
        adda.l  d0,a1                   ; advance end pointer past raw sheet
        movem.l (a7)+,d0-d7/a0/a2-a6
        rts

; ============================================================================
; +112: Bottom HUD Portrait Blit Hook at $01ffe4 (6 B -> resumes $020024)
; Copies word 0 of 2-word-wide 1:1 WALK1#00 ($030c32) for Billy & Jimmy.
; ============================================================================
dd_hud_portraits:
        lea     $00030c32.l,a0
        moveq   #2,d2                   ; WALK1#00 is 2 words (32px) wide
        move.w  #16,d3                  ; top 16 rows (head)
        jsr     $00015194.l             ; remap Billy -> $023810
        moveq   #15,d3
        lea     $00030c32.l,a0          ; Jimmy unremapped
        lea     $00023810.l,a1          ; Billy remapped
        movea.l $0002200c.l,a2
        lea     $7310(a2),a2
.hp_lp:
        move.l  (a1)+,(a2)+             ; Billy word 0 (4 planes)
        move.l  (a1)+,(a2)+
        addq.l  #8,a1                   ; skip Billy word 1
        lea     $50(a2),a2
        move.l  (a0)+,(a2)+             ; Jimmy word 0 (4 planes)
        move.l  (a0)+,(a2)+
        addq.l  #8,a0                   ; skip Jimmy word 1
        lea     $40(a2),a2
        dbra    d3,.hp_lp
        jmp     $00020024.l

; ============================================================================
; +100: Fade-Safe STE 12-bit Palette Flush Hook at $01ddc8..$01ddeb (36 B)
; On STE/Mega STE, when $1df8e matches the settled gameplay palette $29248,
; emit the true 12-bit STE palette words directly to $ff8240 (preserving
; color 11 skip so HUD/flash $ff8256 stays 100% untouched).
; ============================================================================
dd_ste_pal_flush:
        lea     $0001df8e.l,a0
        lea     $00ff8240.l,a2
        tst.b   dd_mach_id
        beq.s   .pf_copy
        ; Verify $1df8e matches settled gameplay palette $29248 (16 words)
        move.l  a1,-(a7)
        lea     $00029248.l,a1
        moveq   #7,d0
.pf_chk:
        cmpm.l  (a0)+,(a1)+
        bne.s   .pf_norm
        dbra    d0,.pf_chk
        movea.l (a7)+,a1
        ; Index per-level 12-bit STE palette (DDM_LEVEL 1..5 -> offset 0,32,64,96,128)
        move.w  DDM_LEVEL.l,d0
        subq.w  #1,d0
        bpl.s   .pl_lo
        moveq   #0,d0
.pl_lo: cmpi.w  #4,d0
        ble.s   .pl_hi
        moveq   #4,d0
.pl_hi: lsl.w   #5,d0
        lea     ste_level_pals(pc),a0
        adda.w  d0,a0
        bra.s   .pf_copy
.pf_norm:
        movea.l (a7)+,a1
        lea     $0001df8e.l,a0
.pf_copy:
        moveq   #10,d0
.pf_l1: move.w  (a0)+,(a2)+
        dbra    d0,.pf_l1
        addq.l  #2,a0                   ; skip color 11 ($ff8256)
        addq.l  #2,a2
        moveq   #3,d0
.pf_l2: move.w  (a0)+,(a2)+
        dbra    d0,.pf_l2
        jmp     $0001ddec.l

; Per-level 12-bit STE gameplay palettes (matches extract_arcade_gfx.STE_LEVEL_PAL_WORDS 1..5)
        align   2
ste_level_pals:
        ; Mission 1 — Slums
        dc.w    $0000,$0531,$0ddd,$0fd4,$0642,$0718,$0831,$0333
        dc.w    $0fd0,$09d2,$0888,$0fff,$0428,$093e,$0518,$0e98
        ; Mission 2 — Industrial Factory
        dc.w    $0000,$0c39,$05d6,$0fd4,$0642,$0718,$0039,$0a3b
        dc.w    $0f60,$016a,$0888,$0fff,$0b21,$093e,$0518,$0e98
        ; Mission 3 — Forest / Woods
        dc.w    $0000,$0ca1,$0dd5,$0fd4,$0649,$0718,$08a8,$0a3a
        dc.w    $0fd0,$0951,$0888,$0fff,$0398,$093e,$0518,$0e98
        ; Mission 4 — Cliff / Military Base
        dc.w    $0000,$0ca9,$05d6,$0fd4,$0d42,$0e10,$0832,$0a34
        dc.w    $0fd0,$09db,$0888,$0fff,$0399,$093e,$0518,$0e98
        ; Mission 5 — Temple / Hideout
        dc.w    $0000,$0d31,$06dc,$0fd4,$0ec2,$0788,$0831,$0b3a
        dc.w    $0f60,$09d2,$0888,$0fff,$0b98,$093e,$0588,$0e98

; ============================================================================
; +104: IKBD 3-Button Keyboard Hook at $0118f4..$0118ff (12 B)
; Preserves d0/d1/a0 cleanly before jumping back to $011900 (or $011966).
; Maps Arrows -> kbd_p1_dir (U=0, D=1, L=2, R=3) and Z/X/C -> Punch/Jump/Kick
; for full 3-button arcade controls on ST / Mega STE / no-JagPad STE!
; ============================================================================
dd_ikbd_key:
        move.b  d0,DDM_IKBD_LAST.l
        cmpi.b  #$fd,d0
        bcc.w   .ik_joy
        move.b  d0,d1
        andi.b  #$7f,d1                 ; d1 = base make scancode
        ; Check Arrow keys ($48=Up, $50=Down, $4b=Left, $4d=Right)
        lea     kbd_p1_dir(pc),a0
        cmpi.b  #$48,d1
        bne.s   .ik_d
        moveq   #0,d1
        bra.s   .ik_upd
.ik_d:  cmpi.b  #$50,d1
        bne.s   .ik_l
        moveq   #1,d1
        bra.s   .ik_upd
.ik_l:  cmpi.b  #$4b,d1
        bne.s   .ik_r
        moveq   #2,d1
        bra.s   .ik_upd
.ik_r:  cmpi.b  #$4d,d1
        bne.s   .ik_btn
        moveq   #3,d1
.ik_upd:
        tst.b   d0
        bmi.s   .ik_clr
        bset    d1,(a0)
        bra.s   .ik_ret
.ik_clr:
        bclr    d1,(a0)
        bra.s   .ik_ret
.ik_btn:
        ; Check 3-button combat keys ($2c=Z Punch, $2d=X Jump, $2e=C Kick)
        cmpi.b  #$2c,d1
        bne.s   .ik_x
        moveq   #JBTN_PUNCH,d1
        bra.s   .ik_bupd
.ik_x:  cmpi.b  #$2d,d1
        bne.s   .ik_c
        moveq   #JBTN_JUMP,d1
        bra.s   .ik_bupd
.ik_c:  cmpi.b  #$2e,d1
        bne.s   .ik_ret
        moveq   #JBTN_KICK,d1
.ik_bupd:
        lea     kbd_p1_held(pc),a0
        tst.b   d0
        bmi.s   .ik_bclr
        btst    d1,(a0)                 ; already held (autorepeat)? no new edge
        bne.s   .ik_ret
        bset    d1,(a0)
        tst.w   dd_play_active
        beq.s   .ik_ret
        lea     kbd_p1_latch(pc),a0
        bset    d1,(a0)
        bra.s   .ik_ret
.ik_bclr:
        bclr    d1,(a0)
.ik_ret:
        moveq   #0,d1
        jmp     $00011900.l
.ik_joy:
        jmp     $00011966.l

; ============================================================================
; Read-only Pointer Tables
; ============================================================================
buf_bases:      dc.l    BUF0_BASE, BUF1_BASE
sbuf_bases:     dc.l    SAVE0_BASE, SAVE1_BASE
dstack_bases:   dc.l    DIRTY_STACK0, DIRTY_STACK1

; ============================================================================
; Mutable State (ALL cleared unconditionally by dd_ste_init)
; ============================================================================
        align   2
vars_start:
dd_ste_enabled: dc.w    0
dd_play_active: dc.w    0
dd_play_ready:  dc.w    0
dd_play_front:  dc.w    0
dd_mach_id:     dc.b    0
dd_ram_units:   dc.b    0

back_buf_idx:   dc.w    0
back_fine_x:    dc.b    0
front_fine_x:   dc.b    0
back_linewid:   dc.b    8
front_linewid:  dc.b    8
back_disp_addr: dc.l    0
front_disp_addr: dc.l   0
front_hud_addr: dc.l    0
front_disp_hmd: dc.w    0
front_disp_lo:  dc.b    0
top_wait_mid:   dc.b    0
bot_hud_hmd:    dc.w    0
bot_hud_lo:     dc.b    0
                dc.b    0
bot_wait_tgt:   dc.w    0

buf_valid:      dc.w    0, 0
buf_level:      dc.w    0, 0
buf_org_tx:     dc.w    0, 0
buf_org_y:      dc.w    0, 0
buf_tx:         dc.w    0, 0
buf_ty:         dc.w    0, 0
dirty_cnt:      dc.w    0, 0
save_ptr:       dc.l    0, 0
spr_pool_ptr:   dc.l    0

a4_org_tx:      dc.w    0
a4_org_y:       dc.w    0
map_w_tiles:    dc.w    0
map_h_tiles:    dc.w    0
cur_view_x:     dc.w    0
cur_view_y:     dc.w    0
render_cam_x:   dc.w    0
render_cam_y:   dc.w    0

interp_phase:   dc.w    0
vbl_debt:       dc.w    0
prev_valid:     dc.w    0
prev_cam_x:     dc.w    0
prev_cam_y:     dc.w    0
ent_saved_flag: dc.w    0

spr_clip_l:     dc.w    0
spr_clip_r:     dc.w    0
spr_buf_x:      dc.w    0
spr_sy:         dc.w    0
spr_w_words:    dc.w    0
spr_h:          dc.w    0
spr_xcnt:       dc.w    0
spr_s_start:    dc.w    0
spr_n_reads:    dc.w    0
spr_skew_byte:  dc.b    0
                dc.b    0
spr_src_ptr:    dc.l    0
spr_mask_ptr:   dc.l    0
spr_dst_addr:   dc.l    0

hud_b2:         dc.w    0
hud_valid:      dc.w    0, 0
hc_cred:        dc.w    0, 0
hc_hp1:         dc.w    0, 0
hc_hp2:         dc.w    0, 0
hc_time:        dc.w    0, 0
hc_lv1:         dc.w    0, 0
hc_lv2:         dc.w    0, 0
hc_sc1:         dc.l    0, 0
hc_sc2:         dc.l    0, 0

jag_enabled:    dc.w    0
jag_primed:     dc.w    0
jag_p1_dir:     dc.b    0
jag_p2_dir:     dc.b    0
jag_p1_held:    dc.b    0
jag_p2_held:    dc.b    0
jag_p1_prev:    dc.b    0
jag_p2_prev:    dc.b    0
jag_p1_latch:   dc.b    0
jag_p2_latch:   dc.b    0
kbd_p1_dir:     dc.b    0
kbd_p1_held:    dc.b    0
kbd_p1_latch:   dc.b    0
                dc.b    0
cur_arcade_btn: dc.b    0
cur_arcade_held: dc.b   0
has_dma:        dc.w    0
is_falcon:      dc.w    0
dma_ready:      dc.w    0
vars_end:
        end
