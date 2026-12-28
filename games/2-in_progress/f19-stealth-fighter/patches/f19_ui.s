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
jt_rebuild_pal: bra.w   fn_rebuild_pal          ; $0c0510
jt_apply_model: bra.w   fn_apply_model          ; $0c0514
jt_restore_mod: bra.w   fn_restore_models       ; $0c0518
jt_sky_tilted:  bra.w   fn_sky_tilted           ; $0c051c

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

NUM_ROWS        equ     8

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
        andi.w  #7,d1
        move.w  d1,UI_CURSOR.l
        jsr     API_CLICK.l
        bsr.w   ui_redraw
        bra.s   .poll

.chk_dn:
        cmpi.b  #$50,d0                 ; DOWN
        bne.s   .chk_lt
        move.w  UI_CURSOR.l,d1
        addq.w  #1,d1
        andi.w  #7,d1
        move.w  d1,UI_CURSOR.l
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

        ; 2. Fill header bar color 8 (y=3..14, 12 rows: p01=$00000000, p23=$0000ffff)
        moveq   #3,d0
        moveq   #11,d7
        moveq   #0,d1
        move.l  #$0000ffff,d2
        bsr.w   ui_fill_band

        ; 3. Fill selected row highlight bar color 8 (y = 18 + cursor*8, 8 rows)
        move.w  UI_CURSOR.l,d0
        lsl.w   #3,d0
        addi.w  #18,d0
        moveq   #7,d7
        moveq   #0,d1
        move.l  #$0000ffff,d2
        bsr.w   ui_fill_band

        ; 4. Horizontal borders & dividers in color 12 (p01=$00000000, p23=$ffffffff)
        moveq   #0,d1
        move.l  #$ffffffff,d2
        moveq   #2,d0
        bsr.w   ui_hline
        moveq   #15,d0
        bsr.w   ui_hline
        moveq   #85,d0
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
        moveq   #6,d2
        move.l  #COL_WHITE,d3
        lea     str_title(pc),a2
        bsr.w   ui_draw_str

        ; 7. Draw all 8 rows (y = 19, 27, ..., 75)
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

; Draw row d7 (0..7)
ui_draw_row:
        move.w  d7,d5                   ; save row index
        move.w  d7,d4
        lsl.w   #3,d4
        addi.w  #19,d4                  ; d4 = y coordinate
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
        tst.w   CFG_SKY_GRAD.l
        beq.w   ui_draw_val
        lea     str_psky(pc),a2
        bra.w   ui_draw_val

v_det:
        lea     str_low(pc),a2
        tst.w   F23_DETAIL.l
        beq.s   ui_draw_val
        lea     str_high(pc),a2
        bra.s   ui_draw_val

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
        moveq   #0,d0
        tst.w   CFG_STE_PAL.l
        beq.s   .cpl_have
        moveq   #1,d0
        tst.w   CFG_SKY_GRAD.l
        beq.s   .cpl_have
        moveq   #2,d0
.cpl_have:
        add.w   d6,d0
        bpl.s   .cpl_pos
        moveq   #2,d0
        bra.s   .cpl_set
.cpl_pos:
        cmpi.w  #2,d0
        ble.s   .cpl_set
        moveq   #0,d0
.cpl_set:
        tst.w   d0
        bne.s   .cpl_not0
        clr.w   CFG_STE_PAL.l
        clr.w   CFG_COCKPIT_SPL.l
        clr.w   CFG_SKY_GRAD.l
        jsr     API_RESTORE_PAL.l
        rts
.cpl_not0:
        move.w  #1,CFG_STE_PAL.l
        move.w  #1,CFG_COCKPIT_SPL.l
        subq.w  #1,d0                   ; 1 -> 0 (ON), 2 -> 1 (+SKY)
        move.w  d0,CFG_SKY_GRAD.l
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

val_jmp_offs:
        dc.w    v_audio-val_jmp_offs
        dc.w    v_jet-val_jmp_offs
        dc.w    v_mfd-val_jmp_offs
        dc.w    v_proj-val_jmp_offs
        dc.w    v_air-val_jmp_offs
        dc.w    v_pal-val_jmp_offs
        dc.w    v_det-val_jmp_offs
        dc.w    v_sens-val_jmp_offs

chg_jmp_offs:
        dc.w    c_audio-chg_jmp_offs
        dc.w    c_jet-chg_jmp_offs
        dc.w    c_mfd-chg_jmp_offs
        dc.w    c_proj-chg_jmp_offs
        dc.w    c_air-chg_jmp_offs
        dc.w    c_pal-chg_jmp_offs
        dc.w    c_det-chg_jmp_offs
        dc.w    c_sens-chg_jmp_offs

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

str_off:        dc.b    'OFF',0
str_on:         dc.b    'ON',0
str_psky:       dc.b    '+SKY',0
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
        even

; ===========================================================================
; 5. Pure-RAM 12-bit STE Palette Builder ($0cf510)
;    Input: a1 -> [top_pal (32 B)][bot_pal (32 B)]
;    Zero direct hardware register writes.
; ===========================================================================
fn_rebuild_pal:
        movem.l d0-d3/d7/a0-a2,-(a7)
        ; Identify theater index 0..8 directly from $2072.w (clamped)
        move.w  $2072.w,d3
        cmpi.w  #8,d3
        bls.s   .rt_cl
        moveq   #0,d3
.rt_cl: add.w   d3,d3
        add.w   d3,d3                   ; d3 = theater * 4 (0, 4, .., 32)
.rt_ok:
        tst.w   F23_NIGHT_FLG.w
        bne.s   .rt_night

        ; Day viewport + cockpit palettes
        lea     ste_vp_day_base(pc),a0
        movea.l a1,a2
        moveq   #7,d7
.rd_vp: move.l  (a0)+,(a2)+
        dbra    d7,.rd_vp
        lea     ste_cp_day_base(pc),a0
        moveq   #7,d7
.rd_cp: move.l  (a0)+,(a2)+
        dbra    d7,.rd_cp
        ; Theater land1/land2 override (idx 1, 2 -> +2 B / +34 B)
        lea     ste_land_day(pc),a0
        move.l  0(a0,d3.w),d0
        move.l  d0,2(a1)
        move.l  d0,34(a1)
        ; Theater sky triad override: idx 5 (mid), idx 6 (zenith), idx 7 (horizon haze)
        move.w  d3,d0
        lsr.w   #1,d0
        add.w   d3,d0                   ; theater * 6 (0, 6, .., 48)
        lea     ste_sky_triad(pc),a0
        adda.w  d0,a0
        move.l  (a0)+,10(a1)            ; idx 5, 6
        move.w  (a0)+,14(a1)            ; idx 7
        bra.s   .rp_done

.rt_night:
        ; Night viewport + backlit night cockpit
        lea     ste_vp_ngt_base(pc),a0
        movea.l a1,a2
        moveq   #7,d7
.rn_vp: move.l  (a0)+,(a2)+
        dbra    d7,.rn_vp
        lea     ste_cp_ngt_base(pc),a0
        moveq   #7,d7
.rn_cp: move.l  (a0)+,(a2)+
        dbra    d7,.rn_cp
        lea     ste_land_ngt_vp(pc),a0
        move.l  0(a0,d3.w),2(a1)
        lea     ste_land_ngt_cp(pc),a0
        move.l  0(a0,d3.w),34(a1)
.rp_done:
        movem.l (a7)+,d0-d3/d7/a0-a2
        rts

ste_vp_day_base:
        dc.w    $0000,$0638,$02c1,$0f80,$0f48,$08ae,$0014,$095f
        dc.w    $0119,$02a3,$03b4,$04c5,$05de,$0fd2,$03bc,$0fff
ste_vp_ngt_base:
        dc.w    $0000,$0a10,$0918,$0f80,$0f48,$001a,$0089,$0000
        dc.w    $0119,$0223,$0334,$04cd,$0567,$0fd2,$0aab,$0fff
ste_cp_day_base:
        dc.w    $0000,$0638,$02c1,$0f88,$0fc8,$08b7,$001b,$089a
        dc.w    $0992,$022b,$0a3c,$0b4d,$0c5e,$0fd2,$044e,$0fff
ste_cp_ngt_base:
        dc.w    $0000,$0da8,$02c1,$0f88,$0fc8,$01c7,$0013,$089a
        dc.w    $0119,$0923,$0a34,$0b45,$0c56,$0fd2,$03bc,$0fff

ste_land_day:
        dc.w    $0638,$02c1             ; 0: Libya (desert ochre)
        dc.w    $0531,$0ec9             ; 1: Persian Gulf (sand)
        dc.w    $0d6e,$0b4c             ; 2: North Cape (snow/slate)
        dc.w    $01b1,$0251             ; 3: Central Europe (lush green)
        dc.w    $00c0,$0258             ; 4: Vietnam (dense jungle emerald)
        dc.w    $0d42,$06a9             ; 5: Middle East (arid terracotta/tan)
        dc.w    $0da1,$0eb9             ; 6: Desert Storm (golden desert)
        dc.w    $00c9,$02d9             ; 7: Cuba (tropical emerald)
        dc.w    $0149,$04c4             ; 8: Korea (mountain pine/slate)
ste_land_ngt_vp:
        dc.w    $0a10,$0918             ; 0: Libya
        dc.w    $0a10,$0918             ; 1: Persian Gulf
        dc.w    $02a3,$0192             ; 2: North Cape
        dc.w    $0098,$0828             ; 3: Central Europe
        dc.w    $0088,$0020             ; 4: Vietnam
        dc.w    $0910,$0a18             ; 5: Middle East
        dc.w    $0a18,$0b20             ; 6: Desert Storm
        dc.w    $0090,$00a8             ; 7: Cuba
        dc.w    $0192,$00a0             ; 8: Korea
ste_land_ngt_cp:
        dc.w    $0da8,$02c1             ; 0: Libya
        dc.w    $0da8,$0ec9             ; 1: Persian Gulf
        dc.w    $0c5d,$03bc             ; 2: North Cape
        dc.w    $0141,$02d9             ; 3: Central Europe
        dc.w    $00c0,$0258             ; 4: Vietnam
        dc.w    $0d42,$06a9             ; 5: Middle East
        dc.w    $0da1,$0eb9             ; 6: Desert Storm
        dc.w    $00c9,$02d9             ; 7: Cuba
        dc.w    $0149,$04c4             ; 8: Korea

; Day sky triads (idx 5 mid-sky, idx 6 zenith cobalt, idx 7 horizon haze)
; Tuned strictly monotonic bright horizon -> mid blue -> deep zenith!
ste_sky_triad:
        dc.w    $09bd,$001b,$04ef       ; 0: Libya
        dc.w    $09bd,$0013,$0bdf       ; 1: Persian Gulf
        dc.w    $02ac,$0089,$045e       ; 2: North Cape
        dc.w    $093d,$0013,$0b57       ; 3: Central Europe
        dc.w    $093d,$001b,$0c6f       ; 4: Vietnam (humid tropical blue)
        dc.w    $09bd,$0013,$0d7f       ; 5: Middle East (bright desert haze)
        dc.w    $09bd,$0013,$06ff       ; 6: Desert Storm (sunlit dusty sky)
        dc.w    $09be,$001b,$05ff       ; 7: Cuba (vivid Caribbean sky)
        dc.w    $02ac,$008a,$0cd7       ; 8: Korea (crisp highland azure)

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

; ===========================================================================
; 7. True Tilted Horizon-Parallel 5-Band Sky Gradient ($0cf51c)
;    Uses exact F23_MAT row Z: h(x,y) = (x - X_off)*m6 + f*m7 - (y - Y_off)*m8
;    Zero direct hardware register writes (screen RAM $dad2.l only).
; ===========================================================================
SPAN_L_ZERO     equ     $0b0480
SPAN_R_ZERO     equ     $0b0a80
F23_SHIFT       equ     $0241fc
F23_XOFF        equ     $024ea4
F23_YOFF        equ     $024ea6

fn_sky_tilted:
        tst.w   d0
        ble.w   .sky_rts
        movem.l d0-d7/a0-a6,-(a7)
        cmpi.w  #200,d0
        ble.s   .sk_cl
        move.w  #200,d0
.sk_cl:
        move.w  d0,d7
        subq.w  #1,d7                   ; d7 = rows - 1
        movea.l F1A_DRAW.l,a5           ; row pointer
        lea     sky_pat_tbl(pc),a4
        tst.w   F23_NIGHT_FLG.w
        beq.s   .sk_day
        lea     32(a4),a4               ; night shares bands 2..4 of day
.sk_day:
        ; Compute exact horizon plane normal N = Row0 x Row1 (Q15, 0.00 px error!)
        lea     $020424.l,a0            ; m0..m5 at 0,2,4,6,8,10(a0)
        move.w  2(a0),d4                ; m1
        muls.w  10(a0),d4               ; m1*m5
        move.w  4(a0),d0                ; m2
        muls.w  8(a0),d0                ; m2*m4
        sub.l   d0,d4
        add.l   d4,d4
        swap    d4                      ; d4.w = N_x

        move.w  4(a0),d1                ; m2
        muls.w  6(a0),d1                ; m2*m3
        move.w  0(a0),d0                ; m0
        muls.w  10(a0),d0               ; m0*m5
        sub.l   d0,d1
        add.l   d1,d1
        swap    d1                      ; d1.w = N_y

        move.w  0(a0),d5                ; m0
        muls.w  8(a0),d5                ; m0*m4
        move.w  2(a0),d0                ; m1
        muls.w  6(a0),d0                ; m1*m3
        sub.l   d0,d5
        add.l   d5,d5
        swap    d5                      ; d5.w = N_z
        ext.l   d1
        lsl.l   #7,d1
        cmpi.w  #8,F23_SHIFT.l
        bne.s   .sk_fok
        add.l   d1,d1                   ; f = 256 when shift=8, else 128
.sk_fok:
        move.w  F23_YOFF.l,d2
        muls.w  d5,d2
        add.l   d2,d1                   ; d1 = f*m7 + Y_off*m8

        move.w  d4,d0
        bpl.s   .sk_am6
        neg.w   d0
.sk_am6:
        cmpi.w  #512,d0
        bge.s   .sk_bank

        ; ---- Level fast path (|m6| < 512, |roll| < 0.9 deg) ----
        ext.l   d5
        neg.l   d5                      ; d5 = -m8 per row
        moveq   #0,d6                   ; row parity offset (0 or 8)
.lv_lp:
        move.l  d1,d0
        add.l   d0,d0
        swap    d0                      ; d0 = E = h >> 15
        asr.w   #4,d0                   ; band = E >> 4
        bpl.s   .lv_b0
        moveq   #0,d0
        bra.s   .lv_bok
.lv_b0: cmpi.w  #4,d0
        ble.s   .lv_bok
        moveq   #4,d0
.lv_bok:
        lsl.w   #4,d0
        or.w    d6,d0
        move.l  0(a4,d0.w),d2
        move.l  4(a4,d0.w),d3
        move.w  d6,-(a7)
        bsr.w   sky_fill_full
        move.w  (a7)+,d6
        add.l   d5,d1
        eori.w  #8,d6
        dbra    d7,.lv_lp
        movem.l (a7)+,d0-d7/a0-a6
.sky_rts:
        rts

        ; ---- Banked tilted path (|m6| >= 512) ----
.sk_bank:
        move.l  d1,a2                   ; save f*m7 + Y_off*m8
        move.w  d5,d0
        ext.l   d0
        move.w  d4,d1
        bsr.w   sdiv32_16_fp8           ; d0 = dx_dy_fp8
        move.l  d0,a3
        move.l  #(16<<15),d0
        move.w  d4,d1
        bsr.w   sdiv32_16_fp8           ; d0 = dx_band_fp8
        move.l  d0,a6
        move.l  #(16<<15),d0
        sub.l   a2,d0
        move.w  d4,d1
        bsr.w   sdiv32_16_fp8           ; d0 = rel x0_fp8
        move.w  F23_XOFF.l,d2
        ext.l   d2
        lsl.l   #8,d2
        add.l   d2,d0                   ; d0 = x0_fp8 (crossing T=16)

        tst.w   d4
        bpl.s   .bk_pos
        ; m6 < 0: start at T=64 = x0 + 3*dx_band, step = -dx_band > 0, bands 4..0
        move.l  a6,d1
        add.l   d1,d0
        add.l   d1,d0
        add.l   d1,d0
        neg.l   d1
        move.l  d1,a6
        moveq   #-16,d1                 ; band stride = -16
        lea     64(a4),a4               ; start at band 4
        bra.s   .bk_go
.bk_pos:
        moveq   #16,d1                  ; band stride = +16
.bk_go:
        ; Stack: 0(sp)=xa_fp8, 4(sp)=dx_dy_fp8, 8(sp)=step_fp8, 12(sp)=stride.w, 14(sp)=parity.w
        clr.w   -(a7)
        move.w  d1,-(a7)
        move.l  a6,-(a7)
        move.l  a3,-(a7)
        move.l  d0,-(a7)

.bk_row:
        move.l  (a7),d6                 ; xa_fp8
        move.l  8(a7),d5                ; step_fp8
        move.l  d6,d0
        asr.l   #8,d0
        cmpi.l  #320,d0
        blt.s   .bk_chk_end
        move.w  14(a7),d0
        move.l  0(a4,d0.w),d2
        move.l  4(a4,d0.w),d3
        bsr.w   sky_fill_full
        bra.w   .bk_next
.bk_chk_end:
        move.l  d6,d1
        add.l   d5,d1
        add.l   d5,d1
        add.l   d5,d1
        asr.l   #8,d1
        bgt.s   .bk_scan
        move.w  12(a7),d0
        lsl.w   #2,d0
        add.w   14(a7),d0
        move.l  0(a4,d0.w),d2
        move.l  4(a4,d0.w),d3
        bsr.w   sky_fill_full
        bra.w   .bk_next

.bk_scan:
        ; Save row counter d7; stack shifts +2 (10=step, 14=stride.w, 16=parity.w)
        move.w  d7,-(a7)
        movea.w 14(a7),a2               ; stride (+16 or -16)
        move.w  16(a7),d0               ; parity (0 or 8)
        lea     0(a4,d0.w),a1
        moveq   #3,d1                   ; 4 crossings remaining (3..0)
.bs_skip_l:
        move.l  d6,d0
        asr.l   #8,d0
        bgt.s   .bs_start
        adda.w  a2,a1
        add.l   d5,d6
        dbra    d1,.bs_skip_l
        move.l  (a1),d2
        move.l  4(a1),d3
        bsr.w   sky_fill_full
        move.w  (a7)+,d7
        bra.w   .bk_next
.bs_start:
        cmpi.l  #320,d0
        blt.s   .bs_init
        move.l  (a1),d2
        move.l  4(a1),d3
        bsr.w   sky_fill_full
        move.w  (a7)+,d7
        bra.w   .bk_next
.bs_init:
        movea.l a5,a0
        lea     sky_lmask32(pc),a3
        lea     .bs_fill_end(pc),a6
        move.l  (a1),d2
        move.l  4(a1),d3
        moveq   #0,d7                   ; cur_chunk = 0
.bs_xloop:
        move.w  d0,d4
        lsr.w   #4,d4
        sub.w   d7,d4
        ble.s   .bs_fill_end
        add.w   d4,d7
        neg.w   d4
        add.w   d4,d4
        add.w   d4,d4
        jmp     0(a6,d4.w)
        rept    20
        move.l  d2,(a0)+
        move.l  d3,(a0)+
        endr
.bs_fill_end:
        tst.w   d1
        bmi.s   .bs_done
        adda.w  a2,a1
        andi.w  #15,d0
        beq.s   .bs_aligned
        cmpi.w  #20,d7
        bge.s   .bs_aligned
        add.w   d0,d0
        add.w   d0,d0
        move.l  0(a3,d0.w),d0
        move.l  (a1),d4
        move.l  4(a1),d5
        eor.l   d4,d2
        and.l   d0,d2
        eor.l   d4,d2
        move.l  d2,(a0)+
        eor.l   d5,d3
        and.l   d0,d3
        eor.l   d5,d3
        move.l  d3,(a0)+
        move.l  d4,d2
        move.l  d5,d3
        addq.w  #1,d7
        bra.s   .bs_next_x
.bs_aligned:
        move.l  (a1),d2
        move.l  4(a1),d3
.bs_next_x:
        subq.w  #1,d1
        bmi.s   .bs_tail
        add.l   10(a7),d6
        move.l  d6,d0
        asr.l   #8,d0
        cmpi.l  #320,d0
        blt.w   .bs_xloop
.bs_tail:
        moveq   #-1,d1
        move.w  #320,d0
        bra.w   .bs_xloop
.bs_done:
        movea.l a0,a5
        move.w  (a7)+,d7
.bk_next:
        move.l  4(a7),d0
        add.l   d0,(a7)
        eori.w  #8,14(a7)
        dbra    d7,.bk_row
        lea     16(a7),a7
        movem.l (a7)+,d0-d7/a0-a6
        rts

sky_lmask32:
        dc.l    $00000000,$80008000,$c000c000,$e000e000
        dc.l    $f000f000,$f800f800,$fc00fc00,$fe00fe00
        dc.l    $ff00ff00,$ff80ff80,$ffc0ffc0,$ffe0ffe0
        dc.l    $fff0fff0,$fff8fff8,$fffcfffc,$fffefffe

; Fill full 160 B row at a5 with (d2=p01, d3=p23), advances a5 += 160
sky_fill_full:
        lea     160(a5),a5
        movea.l a5,a6
        move.l  d2,d4
        move.l  d3,d6
        movea.l d2,a0
        movea.l d3,a1
        movea.l d2,a2
        movea.l d3,a3
        movem.l d2-d4/d6/a0-a3,-(a6)
        movem.l d2-d4/d6/a0-a3,-(a6)
        movem.l d2-d4/d6/a0-a3,-(a6)
        movem.l d2-d4/d6/a0-a3,-(a6)
        movem.l d2-d4/d6/a0-a3,-(a6)
        rts

; Signed 32/16 -> 24.8 fixed point: d0.l = (d0.l << 8) / d1.w  (|d1| >= 512)
sdiv32_16_fp8:
        moveq   #0,d3
        tst.l   d0
        bpl.s   .sd_p0
        neg.l   d0
        not.w   d3
.sd_p0: tst.w   d1
        bpl.s   .sd_p1
        neg.w   d1
        not.w   d3
.sd_p1: move.w  d0,d2
        clr.w   d0
        swap    d0                      ; hi
        divu.w  d1,d0                   ; r_hi.hi | q_hi.lo
        move.w  d0,a0                   ; save q_hi
        move.w  d2,d0                   ; (r_hi << 16) | lo
        divu.w  d1,d0                   ; r_lo.hi | q_lo.lo
        move.w  a0,d2
        swap    d2
        move.w  d0,d2                   ; (q_hi << 16) | q_lo
        lsl.l   #8,d2
        clr.w   d0
        swap    d0                      ; r_lo
        lsl.l   #8,d0
        divu.w  d1,d0                   ; q_frac.lo (0..255)
        move.b  d0,d2
        move.l  d2,d0
        tst.w   d3
        beq.s   .sd_rts
        neg.l   d0
.sd_rts:
        rts

; 7 shared bands x 2 row parities x 8 B = 112 B (Day=0..4, Night=2..6)
sky_pat_tbl:
        dc.l    $ffffffff,$ffff0000,$ffffffff,$ffff0000 ; 0: solid 7 (day horizon)
        dc.l    $ffffaaaa,$ffff0000,$ffff5555,$ffff0000 ; 1: 5/7 dither
        dc.l    $ffff0000,$ffff0000,$ffff0000,$ffff0000 ; 2: solid 5 (day mid / night horizon)
        dc.l    $aaaa5555,$ffff0000,$5555aaaa,$ffff0000 ; 3: 6/5 dither
        dc.l    $0000ffff,$ffff0000,$0000ffff,$ffff0000 ; 4: solid 6 (day zenith / night mid)
        dc.l    $0000aaaa,$aaaa0000,$00005555,$55550000 ; 5: 0/6 dither
        dc.l    $00000000,$00000000,$00000000,$00000000 ; 6: solid 0 (night zenith)
