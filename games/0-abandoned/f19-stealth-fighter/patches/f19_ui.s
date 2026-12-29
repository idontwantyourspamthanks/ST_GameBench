; F-19 Stealth Fighter — Milestone 3 Pause Config Menu & MFD Throttle
; Assembled at $0c0500 (3,840 B gap between F19SFX end $0c04c1 and F19MUS $0c1400).
; Zero direct hardware register writes: all HW/DMA/palette/cache actions go through
; the f19_ste service API table at $0a40d0..$0a40e4.

        org     $0c0500

; ---- Entry jump table ($0c0500..$0c051f) ----------------------------------
jt_pause_menu:  bra.w   fn_pause_menu           ; $0c0500
jt_mfd_left:    bra.w   fn_mfd_left             ; $0c0504
jt_mfd_right1:  bra.w   fn_mfd_right1           ; $0c0508
jt_mfd_right2:  bra.w   fn_mfd_right2           ; $0c050c
jt_rebuild_pal: rts                             ; $0c0510 (moved to f19_ste.s)
                dc.w    0
jt_apply_model: bra.w   fn_apply_model          ; $0c0514
jt_restore_mod: bra.w   fn_restore_models       ; $0c0518
jt_sky_tilted:  rts                             ; $0c051c (horizon bands removed)
                dc.w    0

; ---- Fixed f19_ste state & API addresses ----------------------------------
HW_DMA_OK       equ     $0a401c                 ; .w
OPT_FLAGS       equ     $0a4020                 ; .w (bit 2 = OPT_PROJ_LUT)
PROJ_3D_JT      equ     $0a4064                 ; fn_proj_3d entry
HW_STE_PAL_OK   equ     $0a40a0                 ; .w
HW_CAM_OK       equ     $0a40ec                 ; .w 1 if F19CAM loaded at $0d9000
CFG_F117_MODEL  equ     $0a40a2                 ; .w
CFG_STE_PAL     equ     $0a40a4                 ; .w
CFG_COCKPIT_SPL equ     $0a40a6                 ; .w
CFG_SKY_GRAD    equ     $0a40aa                 ; .w 1=tilted sky gradient
ORIG_MOD_6C     equ     $0a40ac                 ; .l saved stock $4376
ORIG_MOD_6D     equ     $0a40b0                 ; .l saved stock $437a
ORIG_MOD_7B     equ     $0a40b4                 ; .l saved stock $43b2
PAL_CACHE_KEY   equ     $0a40b8                 ; .l
CFG_JET_ENG     equ     $0a40c4                 ; .w
CFG_MFD_SPEED   equ     $0a40c6                 ; .w 0=1X, 1=2X, 2=4X
RECIP_Z_BUILT   equ     $0a40c8                 ; .w
UI_MENU_ACTIVE  equ     $0a40ca                 ; .w
UI_CURSOR       equ     $0a40cc                 ; .w 0..7
MFD_LAST_MODE   equ     $0a40ce                 ; .w

API_APPLY_MODEL equ     $0a40d0
API_BUILD_RECIP equ     $0a40d4
API_FLUSH_CACHE equ     $0a40d8
API_CLICK       equ     $0a40dc
API_RESTORE_PAL equ     $0a40e0
API_SILENCE_YM  equ     $0a40e4

F19MOD_BASE     equ     $0d5000
F23_HEAD_SIG    equ     $0215b8
F23_MOD_6C      equ     $004376
F23_MOD_6D      equ     $00437a
F23_MOD_70      equ     $004386
F23_MOD_7A      equ     $0043ae
F23_MOD_7B      equ     $0043b2
F23_MOD_7C      equ     $0043b6
F23_SRC_70      equ     $0004c9ca               ; F23 init copy table src for $70 (MiG-23)
F23_SRC_7A      equ     $0004c9f2               ; F23 init copy table src for $7a (MiG-29)
F1A_AC_SU27_MOD equ     $0b496e         ; $0b48c0 + 4*36 + 30 (Su-27 model_id)
F23_PAL_DAY_L1  equ     $0046ba
F23_PAL_DAY_SKY equ     $0046c6
F23_NIGHT_FLG   equ     $005b0c

; ---- Game RAM & routine addresses -----------------------------------------
F1A_SND_LVL     equ     $00cd22                 ; .l-accessed as .w at $00cd22
F1A_SND_DIGIT   equ     $00706f                 ; .b '0'..'3' in "SOUNDS X"
F1A_VBL_OFF     equ     $00cd28                 ; .w display base >> 8
F1A_DISP        equ     $00dace                 ; .l displayed buffer
F1A_DRAW        equ     $00dad2                 ; .l drawing buffer
F1A_LAST_KEY    equ     $00d086                 ; .b IKBD make scancode
F1A_PAUSED      equ     $00cea0                 ; .w
F1A_WAIT_UP     equ     $00e18e                 ; wait until all keys released
F1A_TEXT_POS    equ     $00c96e                 ; d1=x, d2=y -> sets $ca8e, a0
F1A_TEXT_DRAW   equ     $00e1da                 ; a2=null-term ASCII
F1A_CUR_FONT    equ     $00e4f0                 ; .l font pointer
F1A_FONT3       equ     $00f78e                 ; 5x5 tactical uppercase
F1A_CUR_COLOR   equ     $00ca90                 ; .l 4-plane color mask
F1A_CUR_BITOFF  equ     $00ca8e                 ; .w pixel shift 0..7

F23_MFD_MODE    equ     $0030bc                 ; .w 0=MAP, 1=ALT
F23_TCAM_PREV   equ     $002028                 ; .w prev frame TRACKCAM drawn flag
F23_TCAM_DRAWN  equ     $00202a                 ; .w current frame TRACKCAM drawn flag
F23_FRAME_CNT   equ     $005b40                 ; .w frame counter
F23_PROJ_HOOK   equ     $024284                 ; 6 B: exact=$45f90004a21a, lut=$4ef9000b3064
F23_DETAIL      equ     $03e4ce                 ; .w 0=LOW, 1=HIGH
F23_DETAIL_CHR  equ     $03dce1                 ; .b '0'/'1'
F23_SENS        equ     $03dcd2                 ; .w 1=LOW, 2=MED, 3=HIGH
F23_SENS_CHR    equ     $03dd03                 ; .b '1'..'3'

F23_MFD_LEFT_MAP equ    $04222c
F23_MFD_LEFT_ALT equ    $043a40
F23_MFD_RECT_CPY equ    $044696
F23_MFD_R1_COPY  equ    $02fcac
F23_MFD_R1_DRAW  equ    $02fcbe
F23_MFD_R2_COPY  equ    $02fdf8
F23_MFD_R2_DRAW  equ    $02fe0a

; ---- Color masks for $00ca90 (never use index 13 — VBL strobes it!) -------
COL_DIM         equ     $ffffff00               ; idx 14 muted slate (STE $0aab/$03bc)
COL_CYAN        equ     $ffff0000               ; idx 12 bright steel-silver (STE $0567/$05de)
COL_WHITE       equ     $ffffffff               ; idx 15 pure white
COL_AMBER       equ     $00ff0000               ; idx 4 vivid amber-orange

NUM_ROWS        equ     10
M6_FLIR_MODE    equ     $0a39a4                 ; .w 0=OFF, 1=GREEN, 2=AMBER
M6_HW_STE_JOY   equ     $0a39a6                 ; .w 1 if $ff9202 present
M6_CTRL_MODE    equ     $0a39a8                 ; .w 0=STD, 1=JAGPAD, 2=PADDLE

; ===========================================================================
; 1. Flicker-Free Triple-Buffered MFD Throttling ($0d0004, $0d0008, $0d000c)
; ===========================================================================

; Replaces F23 $03ede4..$03edf5 via jsr $0d0004.l (18 B)
fn_mfd_left:
        move.w  F23_MFD_MODE.w,d0
        move.w  CFG_MFD_SPEED.l,d1
        beq.s   .ml_1x
        cmpi.w  #1,d0
        beq.s   .ml_alt                 ; $43a40 is already 4x-throttled
        cmp.w   MFD_LAST_MODE.l,d0
        bne.s   .ml_map_force
        move.w  F23_FRAME_CNT.w,d1
        cmpi.w  #2,CFG_MFD_SPEED.l
        beq.s   .ml_4x
        ; 2X: redraw on odd frames so player white dot ($04223c) always plots!
        andi.w  #1,d1
        bne.s   .ml_map
        bra.s   .ml_copy
.ml_4x:
        ; 4X: redraw on ($5b40 & 3) == 1 so player white dot always plots!
        andi.w  #3,d1
        cmpi.w  #1,d1
        beq.s   .ml_map
.ml_copy:
        movea.l F1A_DISP.l,a0
        movea.l F1A_DRAW.l,a1
        jmp     F23_MFD_RECT_CPY.l
.ml_map_force:
        move.w  d0,MFD_LAST_MODE.l
.ml_map:
        jmp     F23_MFD_LEFT_MAP.l
.ml_1x:
        move.w  d0,MFD_LAST_MODE.l
        cmpi.w  #1,d0
        beq.s   .ml_alt
        jmp     F23_MFD_LEFT_MAP.l
.ml_alt:
        move.w  d0,MFD_LAST_MODE.l
        jmp     F23_MFD_LEFT_ALT.l

; Shared helper for Right MFD 1 & 2: returns Z=0 redraw, Z=1 copy
; Preserves d1-d7/a0-a6, clobbers only d0
mfd_right_decide:
        move.w  CFG_MFD_SPEED.l,d0
        beq.s   .mr_1x
        cmpi.w  #2,d0
        beq.s   .mr_4x
        ; 2X (overrides DETAIL=HIGH)
        move.w  F23_FRAME_CNT.w,d0
        andi.w  #1,d0
        rts
.mr_4x:
        move.w  F23_FRAME_CNT.w,d0
        andi.w  #3,d0
        bne.s   .mr_copy
        moveq   #1,d0                   ; Z=0 -> redraw
        rts
.mr_copy:
        moveq   #0,d0                   ; Z=1 -> copy
        rts
.mr_1x:
        tst.w   F23_DETAIL.l
        bne.s   .mr_redraw
        move.w  F23_FRAME_CNT.w,d0
        andi.w  #1,d0
        rts
.mr_redraw:
        moveq   #1,d0                   ; Z=0 -> redraw
        rts

; Replaces F23 $02fc98..$02fcab via jmp $0d0008.l (20 B)
fn_mfd_right1:
        tst.w   F23_TCAM_PREV.w
        beq.s   .r1_dr
        bsr.s   mfd_right_decide
        bne.s   .r1_dr
        st.b    F23_TCAM_DRAWN.w
        jmp     F23_MFD_R1_COPY.l
.r1_dr: jmp     F23_MFD_R1_DRAW.l

; Replaces F23 $02fde4..$02fdf7 via jmp $0d000c.l (20 B)
fn_mfd_right2:
        tst.w   F23_TCAM_PREV.w
        beq.s   .r2_dr
        bsr.s   mfd_right_decide
        bne.s   .r2_dr
        st.b    F23_TCAM_DRAWN.w
        jmp     F23_MFD_R2_COPY.l
.r2_dr: jmp     F23_MFD_R2_DRAW.l

; ===========================================================================
; 2. Amiga F-117A-Style Pause Configuration Menu ($0d0000)
;    Hooks F23 $03d30a (Alt+P) and $03c984 (plain P).
; ===========================================================================
fn_pause_menu:
        movem.l d0-d7/a0-a6,-(a7)
        clr.b   F1A_LAST_KEY.l
        move.w  #1,F1A_PAUSED.l
        move.w  #1,UI_MENU_ACTIVE.l

        ; Wait for P / Alt release before polling menu keys
        jsr     F1A_WAIT_UP.l
        clr.b   F1A_LAST_KEY.l

        ; Save display offset and text renderer state
        move.w  F1A_VBL_OFF.l,-(a7)
        move.l  F1A_CUR_FONT.l,-(a7)
        move.l  F1A_CUR_COLOR.l,-(a7)
        move.w  F1A_CUR_BITOFF.l,-(a7)

        ; Copy displayed buffer ($dace) -> draw buffer ($dad2) so $dace stays pristine
        movea.l F1A_DISP.l,a0
        movea.l F1A_DRAW.l,a1
        move.l  a1,d0
        move.w  #7999,d1                ; 8,000 longs = 32,000 B
.cp_scr:
        move.l  (a0)+,(a1)+
        dbra    d1,.cp_scr
        lsr.l   #8,d0
        move.w  d0,F1A_VBL_OFF.l        ; VBL immediately displays $dad2 (menu buffer)

        move.l  #F1A_FONT3,F1A_CUR_FONT.l
        bsr.w   ui_redraw

.poll:
        move.b  F1A_LAST_KEY.l,d0
        beq.s   .poll
        clr.b   F1A_LAST_KEY.l
        tst.b   d0
        bmi.s   .poll                   ; ignore break codes

        cmpi.b  #$01,d0                 ; ESC -> resume
        beq.w   .exit_click
        cmpi.b  #$19,d0                 ; P -> resume
        beq.w   .exit_click

        cmpi.b  #$48,d0                 ; UP
        bne.s   .chk_dn
        move.w  UI_CURSOR.l,d1
        subq.w  #1,d1
        bpl.s   .cu_ok
        moveq   #NUM_ROWS-1,d1
.cu_ok: move.w  d1,UI_CURSOR.l
        jsr     API_CLICK.l
        bsr.w   ui_redraw
        bra.s   .poll

.chk_dn:
        cmpi.b  #$50,d0                 ; DOWN
        bne.s   .chk_lt
        move.w  UI_CURSOR.l,d1
        addq.w  #1,d1
        cmpi.w  #NUM_ROWS,d1
        bcs.s   .cd_ok
        moveq   #0,d1
.cd_ok: move.w  d1,UI_CURSOR.l
        jsr     API_CLICK.l
        bsr.w   ui_redraw
        bra.s   .poll

.chk_lt:
        cmpi.b  #$4b,d0                 ; LEFT
        bne.s   .chk_rt
        moveq   #-1,d6
        bsr.w   ui_apply_change
        jsr     API_CLICK.l
        bsr.w   ui_redraw
        bra.w   .poll

.chk_rt:
        cmpi.b  #$4d,d0                 ; RIGHT
        beq.s   .do_inc
        cmpi.b  #$39,d0                 ; SPACE
        beq.s   .do_inc
        cmpi.b  #$1c,d0                 ; RETURN
        beq.s   .do_inc
        cmpi.b  #$72,d0                 ; ENTER (numpad)
        bne.w   .poll
.do_inc:
        moveq   #1,d6
        bsr.w   ui_apply_change
        jsr     API_CLICK.l
        bsr.w   ui_redraw
        bra.w   .poll

.exit_click:
        jsr     API_CLICK.l
        ; Restore display buffer ($dace) & text renderer state
        move.w  (a7)+,F1A_CUR_BITOFF.l
        move.l  (a7)+,F1A_CUR_COLOR.l
        move.l  (a7)+,F1A_CUR_FONT.l
        move.w  (a7)+,F1A_VBL_OFF.l
        clr.w   UI_MENU_ACTIVE.l
        jsr     F1A_WAIT_UP.l
        clr.b   F1A_LAST_KEY.l
        clr.w   F1A_PAUSED.l
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---- Draw full Pause Configuration Menu into $dad2.l ----------------------
; Box: x=32..287 (16 word-aligned chunks), y=2..105 (cleanly above y=108 split)
ui_redraw:
        movea.l F1A_DRAW.l,a5

        ; 1. Fill interior color 0 (y=2..105, 104 rows, byte_off=16, 16 chunks)
        moveq   #2,d0
        moveq   #103,d7                 ; 104 rows
        moveq   #0,d1                   ; p01 = 0
        moveq   #0,d2                   ; p23 = 0
        bsr.w   ui_fill_band

        ; 2. Fill header bar color 8 (y=3..11, 9 rows: p01=$00000000, p23=$0000ffff)
        moveq   #3,d0
        moveq   #8,d7
        moveq   #0,d1
        move.l  #$0000ffff,d2
        bsr.w   ui_fill_band

        ; 3. Fill selected row highlight bar color 8 (y = 13 + cursor*7, 7 rows)
        move.w  UI_CURSOR.l,d0
        mulu.w  #7,d0
        addi.w  #13,d0
        moveq   #6,d7
        moveq   #0,d1
        move.l  #$0000ffff,d2
        bsr.w   ui_fill_band

        ; 4. Horizontal borders & dividers in color 12 (p01=$00000000, p23=$ffffffff)
        moveq   #0,d1
        move.l  #$ffffffff,d2
        moveq   #2,d0
        bsr.w   ui_hline
        moveq   #12,d0
        bsr.w   ui_hline
        moveq   #86,d0
        bsr.w   ui_hline
        moveq   #105,d0
        bsr.w   ui_hline

        ; 5. Left (x=32) and right (x=287) 1-px vertical borders in color 12
        lea     (2*160)+16(a5),a0       ; chunk 2, x=32
        lea     (2*160)+136(a5),a1      ; chunk 17, x=287
        moveq   #103,d7                 ; 104 rows (y=2..105)
.vlp:
        and.w   #$7fff,(a0)
        and.w   #$7fff,2(a0)
        or.w    #$8000,4(a0)
        or.w    #$8000,6(a0)
        and.w   #$fffe,(a1)
        and.w   #$fffe,2(a1)
        or.w    #$0001,4(a1)
        or.w    #$0001,6(a1)
        adda.w  #160,a0
        adda.w  #160,a1
        dbra    d7,.vlp

        ; 6. Title text
        move.w  #96,d1
        moveq   #5,d2
        move.l  #COL_WHITE,d3
        lea     str_title(pc),a2
        bsr.w   ui_draw_str

        ; 7. Draw all 10 rows (y = 14, 21, ..., 77)
        moveq   #0,d7
.row_lp:
        move.w  d7,-(a7)
        bsr.s   ui_draw_row
        move.w  (a7)+,d7
        addq.w  #1,d7
        cmpi.w  #NUM_ROWS,d7
        blt.s   .row_lp

        ; 8. Footer lines
        moveq   #92,d1
        moveq   #89,d2
        move.l  #COL_DIM,d3
        lea     str_foot1(pc),a2
        bsr.w   ui_draw_str

        moveq   #92,d1
        moveq   #97,d2
        move.l  #COL_CYAN,d3
        lea     str_foot2(pc),a2
        bsr.w   ui_draw_str
        rts

; Draw row d7 (0..9)
ui_draw_row:
        move.w  d7,d5                   ; save row index
        move.w  d7,d4
        mulu.w  #7,d4
        addi.w  #14,d4                  ; d4 = y coordinate
        move.w  UI_CURSOR.l,d6
        cmp.w   d5,d6
        seq     d6                      ; d6.b = $ff if selected, else 0

        ; Cursor '>' on selected row
        tst.b   d6
        beq.s   .no_cur
        moveq   #38,d1
        move.w  d4,d2
        move.l  #COL_AMBER,d3
        lea     str_gt(pc),a2
        bsr.w   ui_draw_str
.no_cur:

        ; Label string (white if selected, cyan otherwise)
        move.w  d5,d0
        add.w   d0,d0
        lea     row_label_offs(pc),a0
        move.w  0(a0,d0.w),d0
        lea     0(a0,d0.w),a2
        moveq   #46,d1
        move.w  d4,d2
        move.l  #COL_CYAN,d3
        tst.b   d6
        beq.s   .lbl_go
        move.l  #COL_WHITE,d3
.lbl_go:
        bsr.w   ui_draw_str

        ; Resolve value string pointer (a2) and color (d3 = COL_AMBER if selected, COL_WHITE else, COL_DIM for N/A)
        move.l  #COL_WHITE,d3
        tst.b   d6
        beq.s   .val_col
        move.l  #COL_AMBER,d3
.val_col:
        move.w  d5,d0
        add.w   d0,d0
        lea     val_jmp_offs(pc),a0
        move.w  0(a0,d0.w),d0
        jmp     0(a0,d0.w)

v_audio:
        move.w  F1A_SND_LVL.l,d0
        andi.w  #3,d0
        add.w   d0,d0
        lea     aud_offs(pc),a0
        move.w  0(a0,d0.w),d0
        lea     0(a0,d0.w),a2
        bra.w   ui_draw_val

v_jet:
        tst.w   HW_DMA_OK.l
        bne.s   .vj_ok
        lea     str_na(pc),a2
        move.l  #COL_DIM,d3
        bra.w   ui_draw_val
.vj_ok: lea     str_off(pc),a2
        tst.w   CFG_JET_ENG.l
        beq.w   ui_draw_val
        lea     str_on(pc),a2
        bra.w   ui_draw_val

v_mfd:
        move.w  CFG_MFD_SPEED.l,d0
        andi.w  #3,d0
        cmpi.w  #2,d0
        ble.s   .vm_ok
        moveq   #0,d0
.vm_ok: add.w   d0,d0
        lea     mfd_offs(pc),a0
        move.w  0(a0,d0.w),d0
        lea     0(a0,d0.w),a2
        bra.w   ui_draw_val

v_proj:
        lea     str_exact(pc),a2
        btst    #2,OPT_FLAGS+1.l
        beq.w   ui_draw_val
        lea     str_lut(pc),a2
        bra.w   ui_draw_val

v_air:
        lea     str_f19(pc),a2
        cmpi.l  #'F19G',F19MOD_BASE.l
        bne.w   ui_draw_val
        tst.w   CFG_F117_MODEL.l
        beq.w   ui_draw_val
        lea     str_f117a(pc),a2
        bra.w   ui_draw_val

v_pal:
        tst.w   HW_STE_PAL_OK.l
        bne.s   .vp_ok
        lea     str_na(pc),a2
        move.l  #COL_DIM,d3
        bra.w   ui_draw_val
.vp_ok: lea     str_off(pc),a2
        tst.w   CFG_STE_PAL.l
        beq.w   ui_draw_val
        lea     str_on(pc),a2
        bra.w   ui_draw_val

v_det:
        lea     str_low(pc),a2
        tst.w   F23_DETAIL.l
        beq.s   .vd_go
        lea     str_high(pc),a2
.vd_go: bra.s   ui_draw_val

v_sens:
        move.w  F23_SENS.l,d0
        subq.w  #1,d0
        cmpi.w  #2,d0
        bls.s   .vs_ok
        moveq   #1,d0
.vs_ok: add.w   d0,d0
        lea     sens_offs(pc),a0
        move.w  0(a0,d0.w),d0
        lea     0(a0,d0.w),a2
        bra.s   ui_draw_val

v_flir:
        tst.w   HW_STE_PAL_OK.l
        bne.s   .vf_ok
        lea     str_na(pc),a2
        move.l  #COL_DIM,d3
        bra.s   ui_draw_val
.vf_ok: move.w  M6_FLIR_MODE.l,d0
        cmpi.w  #2,d0
        bls.s   .vf_c
        moveq   #0,d0
.vf_c:  add.w   d0,d0
        lea     flir_offs(pc),a0
        move.w  0(a0,d0.w),d0
        lea     0(a0,d0.w),a2
        bra.s   ui_draw_val

v_ctrl:
        tst.w   M6_HW_STE_JOY.l
        bne.s   .vc_ok
        lea     str_na(pc),a2
        move.l  #COL_DIM,d3
        bra.s   ui_draw_val
.vc_ok: move.w  M6_CTRL_MODE.l,d0
        cmpi.w  #2,d0
        bls.s   .vc_c
        moveq   #0,d0
.vc_c:  add.w   d0,d0
        lea     ctrl_offs(pc),a0
        move.w  0(a0,d0.w),d0
        lea     0(a0,d0.w),a2

ui_draw_val:
        move.l  a2,-(a7)
        move.l  d3,-(a7)
        tst.b   d6
        beq.s   .no_br
        move.w  #196,d1
        move.w  d4,d2
        lea     str_lt(pc),a2
        bsr.s   ui_draw_str
        move.w  #244,d1
        move.w  d4,d2
        move.l  (a7),d3
        lea     str_gt(pc),a2
        bsr.s   ui_draw_str
.no_br:
        move.l  (a7)+,d3
        movea.l (a7)+,a2
        move.w  #204,d1
        move.w  d4,d2
        bsr.s   ui_draw_str
        rts

; ---- Low-level drawing helpers --------------------------------------------
; ui_draw_str: d1.w=x, d2.w=y, d3.l=color mask, a2=null-term ASCII
ui_draw_str:
        move.l  d3,F1A_CUR_COLOR.l
        jsr     F1A_TEXT_POS.l
        jsr     F1A_TEXT_DRAW.l
        rts

; ui_fill_band: a5=$dad2, d0.w=start y, d7.w=row_count-1, d1.l=p01, d2.l=p23
ui_fill_band:
        mulu.w  #160,d0
        lea     16(a5,d0.w),a0          ; x=32 (byte offset 16)
.fb_row:
        movea.l a0,a1
        moveq   #15,d0
.fb_c:  move.l  d1,(a1)+
        move.l  d2,(a1)+
        dbra    d0,.fb_c
        adda.w  #160,a0
        dbra    d7,.fb_row
        rts

; ui_hline: a5=$dad2, d0.w=y, d1.l=p01, d2.l=p23
ui_hline:
        mulu.w  #160,d0
        lea     16(a5,d0.w),a0
        moveq   #15,d0
.hl_c:  move.l  d1,(a0)+
        move.l  d2,(a0)+
        dbra    d0,.hl_c
        rts

; ===========================================================================
; 3. Live Toggle Dispatch (d6.w = -1 LEFT, +1 RIGHT/SPACE/RETURN)
; ===========================================================================
ui_apply_change:
        move.w  UI_CURSOR.l,d0
        add.w   d0,d0
        lea     chg_jmp_offs(pc),a0
        move.w  0(a0,d0.w),d0
        jmp     0(a0,d0.w)

c_audio:
        move.w  F1A_SND_LVL.l,d0
        add.w   d6,d0
        andi.w  #3,d0
        move.w  d0,F1A_SND_LVL.l
        addi.b  #'0',d0
        move.b  d0,F1A_SND_DIGIT.l
        tst.w   F1A_SND_LVL.l
        bne.s   .ca_ret
        jsr     API_SILENCE_YM.l
.ca_ret:
        rts

c_jet:
        tst.w   HW_DMA_OK.l
        beq.s   .cj_ret
        eori.w  #1,CFG_JET_ENG.l
.cj_ret:
        rts

c_mfd:
        move.w  CFG_MFD_SPEED.l,d0
        add.w   d6,d0
        bpl.s   .cm_pos
        moveq   #2,d0
        bra.s   .cm_st
.cm_pos:
        cmpi.w  #2,d0
        ble.s   .cm_st
        moveq   #0,d0
.cm_st: move.w  d0,CFG_MFD_SPEED.l
        move.w  #$ffff,MFD_LAST_MODE.l  ; force immediate clean redraw on resume
        rts

c_proj:
        bchg    #2,OPT_FLAGS+1.l
        btst    #2,OPT_FLAGS+1.l
        beq.s   .cp_exact
        ; Switch ON: build RECIP_Z_TBL lazily if not yet built
        tst.w   RECIP_Z_BUILT.l
        bne.s   .cp_patch_lut
        jsr     API_BUILD_RECIP.l
        move.w  #1,RECIP_Z_BUILT.l
.cp_patch_lut:
        lea     F23_PROJ_HOOK.l,a0
        move.w  #$4ef9,(a0)+            ; jmp $0b3064.l
        move.l  #PROJ_3D_JT,(a0)
        jsr     API_FLUSH_CACHE.l
        rts
.cp_exact:
        lea     F23_PROJ_HOOK.l,a0
        move.w  #$45f9,(a0)+            ; lea $04a21a.l,a2
        move.l  #$0004a21a,(a0)
        jsr     API_FLUSH_CACHE.l
        rts

c_air:
        cmpi.l  #'F19G',F19MOD_BASE.l
        bne.s   .car_ret
        eori.w  #1,CFG_F117_MODEL.l
        jsr     API_APPLY_MODEL.l
.car_ret:
        rts

c_pal:
        tst.w   HW_STE_PAL_OK.l
        beq.s   .cpl_ret
        clr.w   CFG_SKY_GRAD.l
        eori.w  #1,CFG_STE_PAL.l
        bne.s   .cpl_on
        clr.w   CFG_COCKPIT_SPL.l
        jsr     API_RESTORE_PAL.l
        rts
.cpl_on:
        move.w  #1,CFG_COCKPIT_SPL.l
        move.l  #-1,PAL_CACHE_KEY.l
.cpl_ret:
        rts

c_det:
        eori.w  #1,F23_DETAIL.l
        move.w  F23_DETAIL.l,d0
        addi.b  #'0',d0
        move.b  d0,F23_DETAIL_CHR.l
        rts

c_sens:
        move.w  F23_SENS.l,d0
        add.w   d6,d0
        cmpi.w  #1,d0
        bge.s   .cs_hi
        moveq   #3,d0
        bra.s   .cs_st
.cs_hi: cmpi.w  #3,d0
        ble.s   .cs_st
        moveq   #1,d0
.cs_st: move.w  d0,F23_SENS.l
        addi.b  #'0',d0
        move.b  d0,F23_SENS_CHR.l
        rts

c_flir:
        tst.w   HW_STE_PAL_OK.l
        beq.s   .cf_ret
        move.w  M6_FLIR_MODE.l,d0
        add.w   d6,d0
        bpl.s   .cf_hi
        moveq   #2,d0
        bra.s   .cf_st
.cf_hi: cmpi.w  #2,d0
        ble.s   .cf_st
        moveq   #0,d0
.cf_st: move.w  d0,M6_FLIR_MODE.l
        beq.s   .cf_inv
        move.w  #1,CFG_STE_PAL.l
        move.w  #1,CFG_COCKPIT_SPL.l
.cf_inv:
        move.l  #-1,PAL_CACHE_KEY.l
.cf_ret:
        rts

c_ctrl:
        tst.w   M6_HW_STE_JOY.l
        beq.s   .cc_ret
        move.w  M6_CTRL_MODE.l,d0
        add.w   d6,d0
        bpl.s   .cc_hi
        moveq   #2,d0
        bra.s   .cc_st
.cc_hi: cmpi.w  #2,d0
        ble.s   .cc_st
        moveq   #0,d0
.cc_st: move.w  d0,M6_CTRL_MODE.l
.cc_ret:
        rts

; ===========================================================================
; 4. Relative Offset Tables & Tactical Uppercase Strings
; ===========================================================================
        even
row_label_offs:
        dc.w    str_r0-row_label_offs
        dc.w    str_r1-row_label_offs
        dc.w    str_r2-row_label_offs
        dc.w    str_r3-row_label_offs
        dc.w    str_r4-row_label_offs
        dc.w    str_r5-row_label_offs
        dc.w    str_r6-row_label_offs
        dc.w    str_r7-row_label_offs
        dc.w    str_r8-row_label_offs
        dc.w    str_r9-row_label_offs

val_jmp_offs:
        dc.w    v_audio-val_jmp_offs
        dc.w    v_jet-val_jmp_offs
        dc.w    v_mfd-val_jmp_offs
        dc.w    v_proj-val_jmp_offs
        dc.w    v_air-val_jmp_offs
        dc.w    v_pal-val_jmp_offs
        dc.w    v_det-val_jmp_offs
        dc.w    v_sens-val_jmp_offs
        dc.w    v_flir-val_jmp_offs
        dc.w    v_ctrl-val_jmp_offs

chg_jmp_offs:
        dc.w    c_audio-chg_jmp_offs
        dc.w    c_jet-chg_jmp_offs
        dc.w    c_mfd-chg_jmp_offs
        dc.w    c_proj-chg_jmp_offs
        dc.w    c_air-chg_jmp_offs
        dc.w    c_pal-chg_jmp_offs
        dc.w    c_det-chg_jmp_offs
        dc.w    c_sens-chg_jmp_offs
        dc.w    c_flir-chg_jmp_offs
        dc.w    c_ctrl-chg_jmp_offs

aud_offs:
        dc.w    str_off-aud_offs
        dc.w    str_min-aud_offs
        dc.w    str_med-aud_offs
        dc.w    str_all-aud_offs

mfd_offs:
        dc.w    str_1x-mfd_offs
        dc.w    str_2x-mfd_offs
        dc.w    str_4x-mfd_offs

sens_offs:
        dc.w    str_low-sens_offs
        dc.w    str_med-sens_offs
        dc.w    str_high-sens_offs

flir_offs:
        dc.w    str_off-flir_offs
        dc.w    str_green-flir_offs
        dc.w    str_amber-flir_offs

ctrl_offs:
        dc.w    str_std-ctrl_offs
        dc.w    str_jagpad-ctrl_offs
        dc.w    str_paddle-ctrl_offs

str_title:      dc.b    '-- GAME PAUSED / CONFIG --',0
str_foot1:      dc.b    'UP/DN:MOVE  L/R/SPC:SET',0
str_foot2:      dc.b    'P / ESC : RESUME FLIGHT',0
str_gt:         dc.b    '>',0
str_lt:         dc.b    '<',0

str_r0:         dc.b    'AUDIO LEVEL',0
str_r1:         dc.b    'JET ENGINE',0
str_r2:         dc.b    'MFD UPDATE',0
str_r3:         dc.b    '3D PROJECTION',0
str_r4:         dc.b    'AIRCRAFT',0
str_r5:         dc.b    'STE 32-COL',0
str_r6:         dc.b    'DETAIL LEVEL',0
str_r7:         dc.b    'SENSITIVITY',0
str_r8:         dc.b    'FLIR VIEW',0
str_r9:         dc.b    'STE CTRL',0

str_off:        dc.b    'OFF',0
str_on:         dc.b    'ON',0
str_na:         dc.b    'N/A',0
str_min:        dc.b    'MIN',0
str_med:        dc.b    'MED',0
str_all:        dc.b    'ALL',0
str_1x:         dc.b    '1X',0
str_2x:         dc.b    '2X',0
str_4x:         dc.b    '4X',0
str_exact:      dc.b    'EXACT',0
str_lut:        dc.b    'LUT',0
str_f117a:      dc.b    'F-117A',0
str_f19:        dc.b    'F-19',0
str_low:        dc.b    'LOW',0
str_high:       dc.b    'HIGH',0
str_green:      dc.b    'GREEN',0
str_amber:      dc.b    'AMBER',0
str_std:        dc.b    'STD',0
str_jagpad:     dc.b    'JAGPAD',0
str_paddle:     dc.b    'PADDLE',0
        even

; ===========================================================================
; 6. Pure-RAM 6-Model Swap & Cold-Boot Init Table Patch ($0cf514, $0cf518)
;    Updates BOTH active slots ($43ae/$4386) AND F23's $04c9a2 copy-table
;    source entries ($04c9f2/$04c9ca) so F23 $01f002 preserves MiG-29/MiG-23
;    on cold boot. Preserves all CPU registers; zero direct HW writes.
; ===========================================================================
ui_orig_7a:     dc.l    0
ui_orig_70:     dc.l    0

fn_apply_model:
        cmpi.l  #'HEAD',F23_HEAD_SIG.l
        bne.w   .am_ret
        tst.l   ORIG_MOD_6C.l
        bne.s   .am_have_orig
        move.l  F23_MOD_6C.w,ORIG_MOD_6C.l
        move.l  F23_MOD_6D.w,ORIG_MOD_6D.l
        move.l  F23_MOD_7B.w,ORIG_MOD_7B.l
        move.l  F23_SRC_7A.l,ui_orig_7a
        move.l  F23_SRC_70.l,ui_orig_70
.am_have_orig:
        tst.w   CFG_F117_MODEL.l
        beq.s   .am_stock
        cmpi.l  #'F19G',F19MOD_BASE.l
        bne.s   .am_stock
        move.l  F19MOD_BASE+4.l,F23_MOD_6C.w
        move.l  F19MOD_BASE+8.l,F23_MOD_6D.w
        move.l  F19MOD_BASE+12.l,F23_MOD_7B.w
        move.l  F19MOD_BASE+16.l,F23_MOD_7A.w
        move.l  F19MOD_BASE+16.l,F23_SRC_7A.l
        move.l  F19MOD_BASE+20.l,F23_MOD_7C.w
        move.l  F19MOD_BASE+24.l,F23_MOD_70.w
        move.l  F19MOD_BASE+24.l,F23_SRC_70.l
        move.w  #$0016,F1A_AC_SU27_MOD.l
        tst.w   HW_CAM_OK.l
        beq.s   .am_done
        jsr     $0d906c.l               ; install MIRAGE ($7d) & MIG21 ($7e)
.am_done:
        rts
.am_stock:
        move.l  ORIG_MOD_6C.l,F23_MOD_6C.w
        move.l  ORIG_MOD_6D.l,F23_MOD_6D.w
        move.l  ORIG_MOD_7B.l,F23_MOD_7B.w
        move.l  ui_orig_7a(pc),F23_MOD_7A.w
        move.l  ui_orig_7a(pc),F23_SRC_7A.l
        move.l  ui_orig_70(pc),F23_MOD_70.w
        move.l  ui_orig_70(pc),F23_SRC_70.l
        clr.l   F23_MOD_7C.w
        move.w  #$0014,F1A_AC_SU27_MOD.l
        tst.w   HW_CAM_OK.l
        beq.s   .am_ret
        jsr     $0d9070.l               ; restore Mirage/MiG-21 fallback slots
.am_ret:
        rts

fn_restore_models:
        tst.l   ORIG_MOD_6C.l
        beq.s   .rm_ret
        move.l  ORIG_MOD_6C.l,F23_MOD_6C.w
        move.l  ORIG_MOD_6D.l,F23_MOD_6D.w
        move.l  ORIG_MOD_7B.l,F23_MOD_7B.w
        move.l  ui_orig_7a(pc),F23_MOD_7A.w
        move.l  ui_orig_70(pc),F23_MOD_70.w
        clr.l   F23_MOD_7C.w
        move.w  #$0014,F1A_AC_SU27_MOD.l
        tst.w   HW_CAM_OK.l
        beq.s   .rm_noext
        jsr     $0d9070.l
.rm_noext:
        cmpi.l  #'HEAD',F23_HEAD_SIG.l
        bne.s   .rm_clr
        move.l  ui_orig_7a(pc),F23_SRC_7A.l
        move.l  ui_orig_70(pc),F23_SRC_70.l
.rm_clr:
        clr.l   ORIG_MOD_6C.l
        clr.l   ui_orig_7a
        clr.l   ui_orig_70
.rm_ret:
        rts
