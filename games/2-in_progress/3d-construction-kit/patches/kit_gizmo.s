; ===========================================================================
; Unified 3D Grab-Handle Gizmo for The 3D Construction Kit v1.20 (IS_3DKIT only)
; Included by patches/kit_payload.s when IS_3DKIT=1 and OPT_GIZMO=1.
;
; Features:
;   - Types 1,2,3,4..9 (Cuboid, Sensor, Rect, Pyramids): 7-handle gizmo
;       Center diamond: LMB drag = XZ plane move; RMB / Shift+LMB = Y move
;       Face squares (+X/-X/+Y/-Y/+Z/-Z): LMB drag = resize (opposite face
;         anchored!); RMB / Shift+LMB = 1-axis constrained move
;   - Types 10..14 (Line, Tri, Quad, Pent, Hex): Center + per-vertex handles
;       Vertex diamond: LMB drag = XZ drag; RMB / Shift+LMB = Y drag
;   - Type 15 (Group): Center + 3 axis move handles (+X/+Y/+Z) moving all children
;   - 50 Hz XOR wireframe preview during drag (exact erase/redraw on E_FRONT_SCR)
;   - Hover XOR ring on E_FRONT_SCR
;   - Snaps to active STEP ($bade); hold Alt or Ctrl for fine 1-unit precision
;   - Esc or opposite mouse button cancels drag cleanly
;   - Ctrl+G toggles gizmo visibility; Ctrl+Z toggles 1-step undo/redo
;
; Strictly IS_3DKIT-only: RUNNER and exported games are 100% untouched.
; Always use absolute ORG_BASE+$xxxx refs to base 3DKIT so 2-pass relocation
; discovers every single longword automatically.
; ===========================================================================

; ---------------------------------------------------------------------------
; Base 3DKIT.PRG addresses
; ---------------------------------------------------------------------------
G_OBJ_PTR       equ ORG_BASE+$00b42e          ; long: selected object ptr (0=none)
G_OBJ_TYPE      equ ORG_BASE+$00b43a          ; word: shape type 1..15
G_OBJ_ID        equ ORG_BASE+$00b448          ; word: selected object ID
G_STEP_SIZE     equ ORG_BASE+$00bade          ; word: active editor STEP size
G_SUBMODE       equ ORG_BASE+$00bac0          ; word: < 2 in main editor
G_MENU_OPEN     equ ORG_BASE+$00bac2          ; word: 0 when no menu/dialog open
G_BTN_LATCH2    equ ORG_BASE+$00bae6          ; byte: click latch ($03 = consumed)
G_STATUS_DRW    equ ORG_BASE+$00a6e8          ; sub: redraw P:/S:/PT: status bar
G_SEL_X         equ ORG_BASE+$00e3be          ; 6 words: X,Y,Z,SX,SY,SZ
G_SEL_VX        equ ORG_BASE+$00e3ca          ; 3 words: VX,VY,VZ
G_SEL_PT        equ ORG_BASE+$00e3d6          ; word: 1-based vertex index PT:

G_MAIN_PICK_CT  equ ORG_BASE+$00512e          ; resume normal viewport pick (MAIN)
G_VP_PICK_CT    equ ORG_BASE+$005692          ; resume normal viewport pick (EDIT)
G_ED_LOOP_CT    equ ORG_BASE+$0057da          ; resume main editor loop (EDIT)
G_SEL_PICK_CT   equ ORG_BASE+$006632          ; resume normal viewport pick (SELECT)
G_SEL_LOOP_CT   equ ORG_BASE+$006b9a          ; resume main editor loop (SELECT)
G_HILITE_OBJ    equ ORG_BASE+$01255a          ; draw selected object highlight
G_RENDER_FRAME  equ ORG_BASE+$014986          ; full 3D render pipeline (-> gizmo_render)
G_RENDER_3D     equ ORG_BASE+$016b6e          ; original 3D renderer (to E_BACK_SCR)
G_FLIP_FRAME    equ ORG_BASE+$016c9a          ; flip E_BACK_SCR -> E_FRONT_SCR
G_LINE_DRAW     equ ORG_BASE+$01904e          ; d0=x0,d1=y0,d2=x1,d3=y1,d4=mode,a6=scr
G_KEY_TBL       equ ORG_BASE+$0212dc          ; 128 B live scancode table
G_SHIFT_FLG     equ ORG_BASE+$0213ee          ; byte: live Shift flag
G_KEY_POLL      equ ORG_BASE+$02155c          ; original key poll
G_BTN_LATCH1    equ ORG_BASE+$021686          ; byte: click latch ($03 = consumed)
G_MOUSE_X       equ ORG_BASE+$02168e          ; word: 0..319
G_MOUSE_Y       equ ORG_BASE+$021690          ; word: 0..199
G_MOUSE_BTN     equ ORG_BASE+$021692          ; byte: active-low (bit1=LMB, bit0=RMB)
G_OBJ_FIND      equ ORG_BASE+$0220ea          ; find object ID G_OBJ_FINDID -> a0/d0
G_CAM_X         equ ORG_BASE+$022210          ; 3 words: camX, camY, camZ
G_OBJ_FINDID    equ ORG_BASE+$022228          ; word: object ID for G_OBJ_FIND
G_PROJ_CX       equ ORG_BASE+$02224e          ; word: viewport center X
G_PROJ_CY       equ ORG_BASE+$022250          ; word: viewport center Y_inv
G_PROJ_FX       equ ORG_BASE+$022252          ; word: focal X scale
G_PROJ_FY       equ ORG_BASE+$022254          ; word: focal Y scale
G_REDRAW_FLG    equ ORG_BASE+$02225a          ; byte/word: bset #4 + #3 -> redraw+flip
G_MODE_FLAG     equ ORG_BASE+$02225c          ; word: 0=Editor, non-zero=TEST
G_VBL_WAIT      equ ORG_BASE+$02225e          ; word: cleared/decremented by VBL ISR
G_CAM_MAT       equ ORG_BASE+$0226d0          ; 9 words: Q6 3x3 camera matrix
G_VP_RECT       equ ORG_BASE+$022a54          ; 4 words: xmin,xmax,ymax_inv,ymin_inv
G_KEY_CNT       equ ORG_BASE+$0234e8          ; word: queued key count
G_KEY_LAST      equ ORG_BASE+$0234ee          ; byte: last key code
G_OBJ_WORDS     equ ORG_BASE+$0234b2          ; word table: word len per obj type

; Handle struct (16 bytes each, max 16 handles)
H_SX            equ 0
H_SY            equ 2
H_CZ            equ 4
H_WX            equ 6
H_WY            equ 8
H_WZ            equ 10
H_FLAGS         equ 12                        ; bit 0 = front-facing, bit 1 = move-only
H_KIND          equ 14                        ; 0=center, 1..6=+X/-X/+Y/-Y/+Z/-Z, 10..15=vert
H_STRIDE        equ 16

; Snapshot buffer layout (for drag & undo)
;   0..63  : raw object bytes (up to 32 words)
;   64..75 : box/group bbox (x,y,z,sx,sy,sz)
;   76..81 : group delta (dx,dy,dz)
SNAP_SIZE       equ 82

; Drag modes
DM_XZ_MOVE      equ 0
DM_Y_MOVE       equ 1
DM_AXIS_MOVE    equ 2
DM_FACE_RESIZE  equ 3
DM_VERT_XZ      equ 4
DM_VERT_Y       equ 5

; ===========================================================================
; Helper: gz_mode_ok -> Z=1 if G_MODE_FLAG is 0 (Main), 1 (SELECT), or 3 (EDIT)
; Rejects TEST (-1), menus/dialogs (2/4/5).
; ===========================================================================
gz_mode_ok:
        move.w  G_MODE_FLAG,d0
        beq.s   .gmo_ok
        cmp.w   #1,d0
        beq.s   .gmo_ok
        cmp.w   #3,d0
.gmo_ok:
        rts

; ===========================================================================
; Helper: gz_force_redraw — render + highlight + flip immediately
; (Main Editor $25a / EDIT $57ec / SELECT $6bce call $16eb8 which clears
; G_REDRAW_FLG before $14986 runs; matches SELECT's own $671c..$6730 seq.)
; ===========================================================================
gz_force_redraw:
        movem.l d0-d7/a0-a6,-(a7)
        bset.b  #4,G_REDRAW_FLG
        bset.b  #3,G_REDRAW_FLG
        jsr     G_RENDER_FRAME
        jsr     G_HILITE_OBJ
        jsr     G_FLIP_FRAME
        clr.w   G_REDRAW_FLG
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ===========================================================================
; HOOK 1: gizmo_render (replaces jsr $16b6e.l at 3DKIT+$14a14)
; ===========================================================================
gizmo_render:
        jsr     G_RENDER_3D
        movem.l d0-d7/a0-a6,-(a7)

        clr.w   gz_handle_cnt
        move.w  #-1,gz_prev_hover
        move.w  #-1,gz_last_mode
        move.l  G_OBJ_PTR,gz_last_obj_ptr

        tst.b   gz_enabled
        beq.w   .gr_done
        bsr.s   gz_mode_ok
        bne.w   .gr_done
        cmpi.w  #2,G_SUBMODE
        bhs.w   .gr_done
        move.l  G_OBJ_PTR,d0
        beq.w   .gr_done
        move.w  G_OBJ_TYPE,d0
        cmp.w   #1,d0
        blt.w   .gr_done
        cmp.w   #15,d0
        bgt.w   .gr_done

        bsr.w   gz_cache_vp
        bsr.w   gz_build_handles
        move.w  gz_handle_cnt,d7
        beq.w   .gr_done

        move.w  G_MODE_FLAG,gz_last_mode
        movea.l E_BACK_SCR,a6

        ; Draw thin XOR stems from center (handle 0) to face/axis handles (kind 1..6)
        lea     gz_handles,a2
        move.w  H_SX(a2),d4
        move.w  H_SY(a2),d5
        cmpi.w  #10,G_OBJ_TYPE
        bge.s   .gr_no_stems
        tst.w   H_KIND(a2)                    ; skip stems if center was clipped
        bne.s   .gr_no_stems
        move.w  d7,d6
        subq.w  #1,d6
        lea     H_STRIDE(a2),a0
.gr_stem_lp:
        tst.w   d6
        beq.s   .gr_no_stems
        move.w  H_KIND(a0),d0
        cmp.w   #1,d0
        blt.s   .gr_stem_nxt
        cmp.w   #6,d0
        bgt.s   .gr_stem_nxt
        move.w  d4,d0
        move.w  d5,d1
        move.w  H_SX(a0),d2
        move.w  H_SY(a0),d3
        movem.l d4-d6/a0,-(a7)
        moveq   #$1f,d4
        bsr.w   gz_clip_line
        movem.l (a7)+,d4-d6/a0
.gr_stem_nxt:
        lea     H_STRIDE(a0),a0
        subq.w  #1,d6
        bra.s   .gr_stem_lp

.gr_no_stems:
        ; Pass 1: back-facing handles (flags bit 0 == 0)
        lea     gz_handles,a0
        move.w  gz_handle_cnt,d7
        subq.w  #1,d7
.gr_p1:
        tst.w   H_KIND(a0)
        beq.s   .gr_p1_nxt
        btst    #0,H_FLAGS+1(a0)
        bne.s   .gr_p1_nxt
        bsr.w   gz_draw_handle
.gr_p1_nxt:
        lea     H_STRIDE(a0),a0
        dbra    d7,.gr_p1

        ; Pass 2: front-facing handles (flags bit 0 == 1)
        lea     gz_handles,a0
        move.w  gz_handle_cnt,d7
        subq.w  #1,d7
.gr_p2:
        tst.w   H_KIND(a0)
        beq.s   .gr_p2_nxt
        btst    #0,H_FLAGS+1(a0)
        beq.s   .gr_p2_nxt
        bsr.w   gz_draw_handle
.gr_p2_nxt:
        lea     H_STRIDE(a0),a0
        dbra    d7,.gr_p2

        ; Pass 3: center handle on top (if visible at index 0 with kind == 0)
        lea     gz_handles,a0
        tst.w   H_KIND(a0)
        bne.s   .gr_done
        bsr.w   gz_draw_handle

.gr_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ===========================================================================
; HOOK 2c: gizmo_main_click (replaces move.w $2168e.l,$226ca.l at 3DKIT+$05124)
; Main Editor viewport click inside sub_0050ec (return d0=-1 to consume).
; ===========================================================================
gizmo_main_click:
        movem.l d0-d7/a0-a6,-(a7)
        tst.b   gz_enabled
        beq.w   .mc_pass
        bsr.w   gz_mode_ok
        bne.w   .mc_pass
        cmpi.w  #2,G_SUBMODE
        bhs.w   .mc_pass
        move.l  G_OBJ_PTR,d0
        beq.w   .mc_pass
        tst.w   gz_handle_cnt
        beq.w   .mc_pass

        move.w  G_MOUSE_X,d0
        move.w  G_MOUSE_Y,d1
        bsr.w   gz_hit_test
        tst.w   d0
        bmi.w   .mc_pass

        move.w  d0,gz_drag_idx
        bsr.w   gz_clear_hover
        bsr.w   gz_run_drag
        movem.l (a7)+,d0-d7/a0-a6
        move.b  #$03,G_BTN_LATCH1
        move.b  #$03,G_BTN_LATCH2
        move.w  #$ffff,d0
        rts

.mc_pass:
        movem.l (a7)+,d0-d7/a0-a6
        move.w  G_MOUSE_X,ORG_BASE+$0226ca
        jmp     G_MAIN_PICK_CT

; ===========================================================================
; HOOK 2: gizmo_vp_click (replaces move.b #$3,$bae6.l at 3DKIT+$0568a, EDIT)
; Intercepts clicks inside viewport before 3D object picker ($19628).
; ===========================================================================
gizmo_vp_click:
        movem.l d0-d7/a0-a6,-(a7)
        tst.b   gz_enabled
        beq.w   .vc_pass
        bsr.w   gz_mode_ok
        bne.w   .vc_pass
        cmpi.w  #2,G_SUBMODE
        bhs.w   .vc_pass
        move.l  G_OBJ_PTR,d0
        beq.w   .vc_pass
        tst.w   gz_handle_cnt
        beq.w   .vc_pass

        move.w  G_MOUSE_X,d0
        move.w  G_MOUSE_Y,d1
        bsr.w   gz_hit_test
        tst.w   d0
        bmi.w   .vc_pass

        ; A handle was hit! Index is in d0.
        move.w  d0,gz_drag_idx
        bsr.w   gz_clear_hover
        bsr.w   gz_run_drag
        movem.l (a7)+,d0-d7/a0-a6
        move.b  #$03,G_BTN_LATCH1
        move.b  #$03,G_BTN_LATCH2
        jmp     G_ED_LOOP_CT

.vc_pass:
        movem.l (a7)+,d0-d7/a0-a6
        move.b  #$03,G_BTN_LATCH2
        jmp     G_VP_PICK_CT

; ===========================================================================
; HOOK 2b: gizmo_sel_click (replaces move.b #$3,$21686.l at 3DKIT+$0662a, SELECT)
; ===========================================================================
gizmo_sel_click:
        movem.l d0-d7/a0-a6,-(a7)
        tst.b   gz_enabled
        beq.w   .sc_pass
        bsr.w   gz_mode_ok
        bne.w   .sc_pass
        cmpi.w  #2,G_SUBMODE
        bhs.w   .sc_pass
        move.l  G_OBJ_PTR,d0
        beq.w   .sc_pass
        tst.w   gz_handle_cnt
        beq.w   .sc_pass

        move.w  G_MOUSE_X,d0
        move.w  G_MOUSE_Y,d1
        bsr.w   gz_hit_test
        tst.w   d0
        bmi.w   .sc_pass

        move.w  d0,gz_drag_idx
        bsr.w   gz_clear_hover
        bsr.w   gz_run_drag
        movem.l (a7)+,d0-d7/a0-a6
        move.b  #$03,G_BTN_LATCH1
        move.b  #$03,G_BTN_LATCH2
        jmp     G_SEL_LOOP_CT

.sc_pass:
        movem.l (a7)+,d0-d7/a0-a6
        move.b  #$03,G_BTN_LATCH1
        jmp     G_SEL_PICK_CT

; ===========================================================================
; HOOK 3: gizmo_ed_poll (replaces jsr $2155c.l at 3DKIT+$057da & $06ba2)
; Handles Ctrl+G (toggle gizmo), Ctrl+Z (undo/redo), selection redraw, hover.
; ===========================================================================
gizmo_ed_poll:
        jsr     G_KEY_POLL
        movem.l d0-d7/a0-a6,-(a7)

        bsr.w   gz_mode_ok
        bne.w   .ep_inval
        cmpi.w  #2,G_SUBMODE
        bhs.w   .ep_inval

        ; Force redraw whenever selection or editor mode changes (even with HIGHL. off)
        tst.b   gz_enabled
        beq.s   .ep_no_selchg
        move.l  G_OBJ_PTR,d0
        move.w  G_MODE_FLAG,d1
        cmp.l   gz_last_obj_ptr,d0
        bne.s   .ep_selchg
        cmp.w   gz_last_mode,d1
        beq.s   .ep_no_selchg
.ep_selchg:
        move.l  d0,gz_last_obj_ptr
        move.w  d1,gz_last_mode
        tst.l   d0
        beq.s   .ep_no_selchg
        bsr.w   gz_force_redraw
.ep_no_selchg:

        lea     G_KEY_TBL,a0
        tst.b   $1d(a0)                       ; Ctrl held?
        beq.w   .ep_no_ctrl

        ; ---- Ctrl+G edge-triggered toggle ----
        move.b  $22(a0),d0                    ; scancode $22 = G
        beq.s   .ep_g_up
        tst.b   gz_prev_g
        bne.s   .ep_chk_z
        move.b  #1,gz_prev_g
        eori.b  #1,gz_enabled
        bsr.w   gz_clear_hover
        clr.w   G_KEY_CNT
        clr.b   G_KEY_LAST
        bsr.w   gz_force_redraw
        bra.w   .ep_done
.ep_g_up:
        clr.b   gz_prev_g

        ; ---- Ctrl+Z edge-triggered undo/redo ----
.ep_chk_z:
        move.b  $2c(a0),d0                    ; scancode $2c = Z
        beq.s   .ep_z_up
        tst.b   gz_prev_z
        bne.w   .ep_hover
        move.b  #1,gz_prev_z
        clr.w   G_KEY_CNT
        clr.b   G_KEY_LAST
        bsr.w   gz_do_undo
        bra.w   .ep_done
.ep_z_up:
        clr.b   gz_prev_z
        bra.s   .ep_btn_chk

.ep_no_ctrl:
        clr.b   gz_prev_g
        clr.b   gz_prev_z

        ; ---- Edge-triggered button-down handle grab (Main, SELECT, EDIT) ----
.ep_btn_chk:
        move.b  G_MOUSE_BTN,d0
        andi.b  #$03,d0
        move.b  gz_prev_btn,d1
        move.b  d0,gz_prev_btn
        cmp.b   #$03,d0
        beq.s   .ep_hover                     ; no button down
        cmp.b   #$03,d1
        bne.s   .ep_hover                     ; already held (don't hijack external drag)
        tst.b   gz_enabled
        beq.s   .ep_hover
        tst.w   gz_handle_cnt
        beq.s   .ep_hover
        move.w  G_MOUSE_X,d0
        move.w  G_MOUSE_Y,d1
        bsr.w   gz_hit_test
        tst.w   d0
        bmi.s   .ep_hover

        move.w  d0,gz_drag_idx
        bsr.w   gz_clear_hover
        bsr.w   gz_run_drag
        move.b  #$03,G_BTN_LATCH1
        move.b  #$03,G_BTN_LATCH2
        move.b  #$03,gz_prev_btn
        clr.w   G_KEY_CNT
        clr.b   G_KEY_LAST
        bra.w   .ep_done

        ; ---- Hover ring update ----
.ep_hover:
        tst.b   gz_enabled
        beq.s   .ep_clr_hov
        tst.w   gz_handle_cnt
        beq.s   .ep_clr_hov
        move.w  G_MOUSE_X,d0
        move.w  G_MOUSE_Y,d1
        bsr.w   gz_hit_test
        cmp.w   gz_prev_hover,d0
        beq.s   .ep_done
        move.w  d0,d5
        bsr.w   gz_clear_hover
        move.w  d5,gz_prev_hover
        bmi.s   .ep_done
        bsr.w   gz_draw_hover_idx
        bra.s   .ep_done
.ep_clr_hov:
        bsr.w   gz_clear_hover
        bra.s   .ep_done
.ep_inval:
        move.w  #-1,gz_last_mode
        move.b  G_MOUSE_BTN,d0
        andi.b  #$03,d0
        move.b  d0,gz_prev_btn
        bsr.w   gz_clear_hover
.ep_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ===========================================================================
; Viewport cache: gz_vp_xmin, gz_vp_xmax, gz_vp_ytop, gz_vp_ybot
; ===========================================================================
gz_cache_vp:
        lea     G_VP_RECT,a0
        move.w  (a0)+,gz_vp_xmin
        move.w  (a0)+,gz_vp_xmax
        move.w  #199,d0
        sub.w   (a0)+,d0
        move.w  d0,gz_vp_ytop
        move.w  #199,d0
        sub.w   (a0)+,d0
        move.w  d0,gz_vp_ybot
        rts

; ===========================================================================
; gz_project: world (d0.w, d1.w, d2.w) -> screen (d0.w=sx, d1.w=sy, d2.w=cz, d3.w=in_vp)
; Clobbers d0-d5, a0-a1. Uses exact 3DKIT camera matrix G_CAM_MAT ($226d0, Q6).
; ===========================================================================
gz_project:
        lea     G_CAM_X,a0
        sub.w   (a0)+,d0                      ; wx - camX
        sub.w   (a0)+,d1                      ; wy - camY
        sub.w   (a0)+,d2                      ; wz - camZ
        move.w  d0,gz_rel_x
        move.w  d1,gz_rel_y
        move.w  d2,gz_rel_z

        lea     G_CAM_MAT,a0
        ; cx
        move.w  (a0)+,d3
        muls.w  gz_rel_x,d3
        move.w  (a0)+,d4
        muls.w  gz_rel_y,d4
        add.l   d4,d3
        move.w  (a0)+,d4
        muls.w  gz_rel_z,d4
        add.l   d4,d3
        asr.l   #6,d3
        move.w  d3,gz_cam_x
        ; cy
        move.w  (a0)+,d3
        muls.w  gz_rel_x,d3
        move.w  (a0)+,d4
        muls.w  gz_rel_y,d4
        add.l   d4,d3
        move.w  (a0)+,d4
        muls.w  gz_rel_z,d4
        add.l   d4,d3
        asr.l   #6,d3
        move.w  d3,gz_cam_y
        ; cz
        move.w  (a0)+,d3
        muls.w  gz_rel_x,d3
        move.w  (a0)+,d4
        muls.w  gz_rel_y,d4
        add.l   d4,d3
        move.w  (a0)+,d4
        muls.w  gz_rel_z,d4
        add.l   d4,d3
        asr.l   #6,d3                         ; d3.w = cz

        cmp.w   #8,d3
        ble.w   .gp_behind

        move.w  d3,d2                         ; d2 = cz (> 8)
        ; sx = CX + clamp((cx * FX) / cz)
        move.w  gz_cam_x,d0
        muls.w  G_PROJ_FX,d0                  ; d0.l
        bsr.s   .gp_sdiv
        add.w   G_PROJ_CX,d0
        move.w  d0,d5                         ; d5 = sx

        ; sy = 199 - (CY + clamp((cy * FY) / cz))
        move.w  gz_cam_y,d0
        muls.w  G_PROJ_FY,d0                  ; d0.l
        bsr.s   .gp_sdiv
        add.w   G_PROJ_CY,d0
        move.w  #199,d1
        sub.w   d0,d1                         ; d1 = sy
        move.w  d5,d0                         ; d0 = sx

        ; Check viewport bounds
        moveq   #0,d3
        cmp.w   gz_vp_xmin,d0
        blt.s   .gp_ret
        cmp.w   gz_vp_xmax,d0
        bgt.s   .gp_ret
        cmp.w   gz_vp_ytop,d1
        blt.s   .gp_ret
        cmp.w   gz_vp_ybot,d1
        bgt.s   .gp_ret
        moveq   #1,d3
.gp_ret:
        rts

.gp_behind:
        moveq   #0,d0
        moveq   #0,d1
        move.w  d3,d2
        moveq   #0,d3
        rts

; Safe signed divide: d0.l / d2.w (d2 > 8) -> d0.w, clamped to [-16000, +16000]
.gp_sdiv:
        move.l  d0,d4
        bpl.s   .gsd_pos
        neg.l   d4
.gsd_pos:
        moveq   #0,d1
        move.w  d2,d1
        lsl.l   #8,d1                         ; 256 * cz
        lsl.l   #4,d1                         ; 4096 * cz
        cmp.l   d1,d4
        bhi.s   .gsd_clamp
        divs.w  d2,d0
        rts
.gsd_clamp:
        tst.l   d0
        bmi.s   .gsd_neg
        move.w  #4096,d0
        rts
.gsd_neg:
        move.w  #-4096,d0
        rts

; ===========================================================================
; gz_add_handle: d0=wx, d1=wy, d2=wz, d5=flags, d6=kind
; Projects and appends to gz_handles[] if cz > 8 && in_vp != 0.
; ===========================================================================
gz_add_handle:
        movem.l d0-d6/a0-a1,-(a7)
        cmpi.w  #16,gz_handle_cnt
        bhs.s   .ah_done
        move.w  d0,gz_tmp_wx
        move.w  d1,gz_tmp_wy
        move.w  d2,gz_tmp_wz
        move.w  d5,gz_tmp_flags
        bsr.w   gz_project
        tst.w   d3
        beq.s   .ah_done
        move.w  gz_handle_cnt,d4
        lsl.w   #4,d4
        lea     gz_handles,a0
        adda.w  d4,a0
        move.w  d0,H_SX(a0)
        move.w  d1,H_SY(a0)
        move.w  d2,H_CZ(a0)
        move.w  gz_tmp_wx,H_WX(a0)
        move.w  gz_tmp_wy,H_WY(a0)
        move.w  gz_tmp_wz,H_WZ(a0)
        move.w  gz_tmp_flags,H_FLAGS(a0)
        move.w  d6,H_KIND(a0)
        addq.w  #1,gz_handle_cnt
.ah_done:
        movem.l (a7)+,d0-d6/a0-a1
        rts

; ===========================================================================
; gz_build_handles: populate gz_handles[] for selected object
; ===========================================================================
gz_build_handles:
        movea.l G_OBJ_PTR,a4
        move.w  G_OBJ_TYPE,d7
        cmp.w   #15,d7
        beq.w   .bh_group
        cmp.w   #10,d7
        bge.w   .bh_poly

        ; ---- Types 1..9: Cuboid, Sensor, Rectangle, Pyramids ----
        lea     4(a4),a3
        move.w  (a3)+,d0                      ; x
        move.w  (a3)+,d1                      ; y
        move.w  (a3)+,d2                      ; z
        move.w  (a3)+,d3                      ; sx
        move.w  (a3)+,d4                      ; sy
        move.w  (a3)+,d5                      ; sz
        move.w  d0,gz_box_x
        move.w  d1,gz_box_y
        move.w  d2,gz_box_z
        move.w  d3,gz_box_sx
        move.w  d4,gz_box_sy
        move.w  d5,gz_box_sz

        ; Center (kind=0, front=1)
        move.w  d3,d0
        asr.w   #1,d0
        add.w   gz_box_x,d0
        move.w  d0,gz_cx
        move.w  d4,d1
        asr.w   #1,d1
        add.w   gz_box_y,d1
        move.w  d1,gz_cy
        move.w  d5,d2
        asr.w   #1,d2
        add.w   gz_box_z,d2
        move.w  d2,gz_cz
        moveq   #1,d5
        moveq   #0,d6
        bsr.w   gz_add_handle

        ; +X / -X (skip on rect if sx == 0)
        cmp.w   #3,d7
        bne.s   .bh_do_x
        tst.w   gz_box_sx
        beq.s   .bh_do_y
.bh_do_x:
        move.w  gz_box_x,d0
        add.w   gz_box_sx,d0
        moveq   #0,d5
        cmp.w   G_CAM_X,d0
        bge.s   .bh_px_b
        moveq   #1,d5
.bh_px_b:
        move.w  gz_cy,d1
        move.w  gz_cz,d2
        moveq   #1,d6
        bsr.w   gz_add_handle
        move.w  gz_box_x,d0
        moveq   #0,d5
        cmp.w   G_CAM_X,d0
        ble.s   .bh_nx_b
        moveq   #1,d5
.bh_nx_b:
        move.w  gz_cy,d1
        move.w  gz_cz,d2
        moveq   #2,d6
        bsr.w   gz_add_handle

.bh_do_y:
        cmp.w   #3,d7
        bne.s   .bh_y_ok
        tst.w   gz_box_sy
        beq.s   .bh_do_z
.bh_y_ok:
        move.w  gz_box_y,d1
        add.w   gz_box_sy,d1
        moveq   #0,d5
        cmp.w   G_CAM_X+2,d1
        bge.s   .bh_py_b
        moveq   #1,d5
.bh_py_b:
        move.w  gz_cx,d0
        move.w  gz_cz,d2
        moveq   #3,d6
        bsr.w   gz_add_handle
        move.w  gz_box_y,d1
        moveq   #0,d5
        cmp.w   G_CAM_X+2,d1
        ble.s   .bh_ny_b
        moveq   #1,d5
.bh_ny_b:
        move.w  gz_cx,d0
        move.w  gz_cz,d2
        moveq   #4,d6
        bsr.w   gz_add_handle

.bh_do_z:
        cmp.w   #3,d7
        bne.s   .bh_z_ok
        tst.w   gz_box_sz
        beq.s   .bh_ret
.bh_z_ok:
        move.w  gz_box_z,d2
        add.w   gz_box_sz,d2
        moveq   #0,d5
        cmp.w   G_CAM_X+4,d2
        bge.s   .bh_pz_b
        moveq   #1,d5
.bh_pz_b:
        move.w  gz_cx,d0
        move.w  gz_cy,d1
        moveq   #5,d6
        bsr.w   gz_add_handle
        move.w  gz_box_z,d2
        moveq   #0,d5
        cmp.w   G_CAM_X+4,d2
        ble.s   .bh_nz_b
        moveq   #1,d5
.bh_nz_b:
        move.w  gz_cx,d0
        move.w  gz_cy,d1
        moveq   #6,d6
        bsr.w   gz_add_handle
.bh_ret:
        rts

        ; ---- Types 10..14: Line, Tri, Quad, Pent, Hex ----
.bh_poly:
        move.w  4(a4),d0
        move.w  6(a4),d1
        move.w  8(a4),d2
        move.w  d0,gz_box_x
        move.w  d1,gz_box_y
        move.w  d2,gz_box_z
        move.w  10(a4),d3
        move.w  12(a4),d4
        move.w  14(a4),d5
        asr.w   #1,d3
        asr.w   #1,d4
        asr.w   #1,d5
        add.w   d3,d0
        add.w   d4,d1
        add.w   d5,d2
        moveq   #1,d5
        moveq   #0,d6
        bsr.w   gz_add_handle

        subq.w  #8,d7                         ; n_verts = type - 8 (2..6)
        lea     $16(a4),a3
        moveq   #10,d6                        ; kind = 10 + i
        subq.w  #1,d7
.bh_vlp:
        move.w  (a3)+,d0
        add.w   gz_box_x,d0
        move.w  (a3)+,d1
        add.w   gz_box_y,d1
        move.w  (a3)+,d2
        add.w   gz_box_z,d2
        moveq   #1,d5
        bsr.w   gz_add_handle
        addq.w  #1,d6
        dbra    d7,.bh_vlp
        rts

        ; ---- Type 15: Group ----
.bh_group:
        bsr.w   gz_compute_group_bbox
        move.w  gz_box_sx,d0
        asr.w   #1,d0
        add.w   gz_box_x,d0
        move.w  d0,gz_cx
        move.w  gz_box_sy,d1
        asr.w   #1,d1
        add.w   gz_box_y,d1
        move.w  d1,gz_cy
        move.w  gz_box_sz,d2
        asr.w   #1,d2
        add.w   gz_box_z,d2
        move.w  d2,gz_cz
        moveq   #3,d5                         ; front + move-only
        moveq   #0,d6
        bsr.w   gz_add_handle
        ; +X, +Y, +Z axis move handles
        move.w  gz_box_x,d0
        add.w   gz_box_sx,d0
        move.w  gz_cy,d1
        move.w  gz_cz,d2
        moveq   #3,d5
        moveq   #1,d6
        bsr.w   gz_add_handle
        move.w  gz_cx,d0
        move.w  gz_box_y,d1
        add.w   gz_box_sy,d1
        move.w  gz_cz,d2
        moveq   #3,d5
        moveq   #3,d6
        bsr.w   gz_add_handle
        move.w  gz_cx,d0
        move.w  gz_cy,d1
        move.w  gz_box_z,d2
        add.w   gz_box_sz,d2
        moveq   #3,d5
        moveq   #5,d6
        bsr.w   gz_add_handle
        rts

; Compute union bounding box of group a4 -> gz_box_{x,y,z,sx,sy,sz}
gz_compute_group_bbox:
        movem.l d0-d7/a0-a3,-(a7)
        move.w  #$7fff,d0                     ; minX
        move.w  #$7fff,d1                     ; minY
        move.w  #$7fff,d2                     ; minZ
        moveq   #0,d3                         ; maxX
        moveq   #0,d4                         ; maxY
        moveq   #0,d5                         ; maxZ
        move.w  2(a4),d7                      ; child count
        lea     $14(a4),a3
        btst    #7,(a4)
        beq.s   .gb_no_hdr
        addq.w  #6,a3
.gb_no_hdr:
        subq.w  #1,d7
        bmi.s   .gb_self
.gb_lp:
        move.w  (a3)+,G_OBJ_FINDID
        movem.l d0-d5/d7/a3,-(a7)
        clr.w   d0
        jsr     G_OBJ_FIND
        movea.l a0,a2
        movem.l (a7)+,d0-d5/d7/a3
        move.l  a2,d6
        beq.s   .gb_nxt
        move.w  4(a2),d6
        cmp.w   d0,d6
        bge.s   .gb_1
        move.w  d6,d0
.gb_1:  add.w   10(a2),d6
        cmp.w   d3,d6
        ble.s   .gb_2
        move.w  d6,d3
.gb_2:  move.w  6(a2),d6
        cmp.w   d1,d6
        bge.s   .gb_3
        move.w  d6,d1
.gb_3:  add.w   12(a2),d6
        cmp.w   d4,d6
        ble.s   .gb_4
        move.w  d6,d4
.gb_4:  move.w  8(a2),d6
        cmp.w   d2,d6
        bge.s   .gb_5
        move.w  d6,d2
.gb_5:  add.w   14(a2),d6
        cmp.w   d5,d6
        ble.s   .gb_nxt
        move.w  d6,d5
.gb_nxt:
        dbra    d7,.gb_lp
.gb_self:
        cmp.w   #$7fff,d0
        bne.s   .gb_store
        move.w  4(a4),d0
        move.w  6(a4),d1
        move.w  8(a4),d2
        move.w  d0,d3
        add.w   10(a4),d3
        move.w  d1,d4
        add.w   12(a4),d4
        move.w  d2,d5
        add.w   14(a4),d5
.gb_store:
        move.w  d0,gz_box_x
        move.w  d1,gz_box_y
        move.w  d2,gz_box_z
        sub.w   d0,d3
        sub.w   d1,d4
        sub.w   d2,d5
        move.w  d3,gz_box_sx
        move.w  d4,gz_box_sy
        move.w  d5,gz_box_sz
        movem.l (a7)+,d0-d7/a0-a3
        rts

; ===========================================================================
; gz_hit_test: (d0=mx, d1=my) -> d0=best index or -1
; Radius +/- 5 px, prefers front-facing then smallest Manhattan distance
; ===========================================================================
gz_hit_test:
        movem.l d1-d7/a0,-(a7)
        move.w  #-1,d5                        ; best index
        move.w  #999,d6                       ; best score
        lea     gz_handles,a0
        move.w  gz_handle_cnt,d7
        subq.w  #1,d7
        bmi.s   .ht_done
        moveq   #0,d4                         ; idx
.ht_lp:
        move.w  d0,d2
        sub.w   H_SX(a0),d2
        bpl.s   .ht_ax
        neg.w   d2
.ht_ax:
        cmp.w   #5,d2
        bgt.s   .ht_nxt
        move.w  d1,d3
        sub.w   H_SY(a0),d3
        bpl.s   .ht_ay
        neg.w   d3
.ht_ay:
        cmp.w   #5,d3
        bgt.s   .ht_nxt
        add.w   d3,d2                         ; Manhattan dist (0..10)
        btst    #0,H_FLAGS+1(a0)
        bne.s   .ht_front
        add.w   #16,d2                        ; prefer front-facing
.ht_front:
        tst.w   H_KIND(a0)
        beq.s   .ht_cmp
        addq.w  #1,d2                         ; tiny preference for center
.ht_cmp:
        cmp.w   d6,d2
        bge.s   .ht_nxt
        move.w  d2,d6
        move.w  d4,d5
.ht_nxt:
        addq.w  #1,d4
        lea     H_STRIDE(a0),a0
        dbra    d7,.ht_lp
.ht_done:
        move.w  d5,d0
        movem.l (a7)+,d1-d7/a0
        rts

; ===========================================================================
; Handle & Hover drawing primitives (all clipped to gz_vp_xmin..gz_vp_ybot)
; ===========================================================================
gz_put_px:
        ; d0=x, d1=y, d4=color (0..15) or $1f (XOR all 4 planes), a6=scr
        cmp.w   gz_vp_xmin,d0
        blt.s   .pp_ret
        cmp.w   gz_vp_xmax,d0
        bgt.s   .pp_ret
        cmp.w   gz_vp_ytop,d1
        blt.s   .pp_ret
        cmp.w   gz_vp_ybot,d1
        bgt.s   .pp_ret
        movem.l d0-d3/a0,-(a7)
        move.w  d1,d2
        lsl.w   #2,d2
        add.w   d1,d2
        lsl.w   #5,d2                         ; y * 160
        move.w  d0,d3
        lsr.w   #1,d3
        andi.w  #$00f8,d3
        add.w   d3,d2
        lea     (a6,d2.w),a0
        not.w   d0
        andi.w  #15,d0
        moveq   #0,d2
        bset    d0,d2                         ; bit mask
        cmp.b   #$1f,d4
        beq.s   .pp_xor
        move.w  d2,d3
        not.w   d3
        and.w   d3,(a0)
        and.w   d3,2(a0)
        and.w   d3,4(a0)
        and.w   d3,6(a0)
        btst    #0,d4
        beq.s   .pp_p1
        or.w    d2,(a0)
.pp_p1: btst    #1,d4
        beq.s   .pp_p2
        or.w    d2,2(a0)
.pp_p2: btst    #2,d4
        beq.s   .pp_p3
        or.w    d2,4(a0)
.pp_p3: btst    #3,d4
        beq.s   .pp_ret2
        or.w    d2,6(a0)
.pp_ret2:
        movem.l (a7)+,d0-d3/a0
.pp_ret:
        rts
.pp_xor:
        eor.w   d2,(a0)
        eor.w   d2,2(a0)
        eor.w   d2,4(a0)
        eor.w   d2,6(a0)
        movem.l (a7)+,d0-d3/a0
        rts

; Draw handle pointed to by a0 onto screen a6
gz_draw_handle:
        movem.l d0-d7/a0-a1,-(a7)
        move.w  H_SX(a0),d5
        move.w  H_SY(a0),d6
        move.w  H_KIND(a0),d7
        move.w  H_FLAGS(a0),d3

        tst.w   d7
        beq.w   .dh_center
        cmp.w   #10,d7
        bge.w   .dh_vert

        ; Face/axis handle: 5x5 square with high-contrast outline
        moveq   #2,d4                         ; X = red (color 2)
        cmp.w   #3,d7
        blt.s   .dh_col_ok
        moveq   #4,d4                         ; Y = green (color 4)
        cmp.w   #5,d7
        blt.s   .dh_col_ok
        moveq   #1,d4                         ; Z = blue (color 1)
.dh_col_ok:
        move.w  d4,gz_tmp_col
        ; Outer 5x5 border in XOR ($1f) for visibility on any palette
        moveq   #-2,d2
.dh_bx:
        move.w  d5,d0
        add.w   d2,d0
        move.w  d6,d1
        subq.w  #2,d1
        moveq   #$1f,d4
        bsr.w   gz_put_px
        move.w  d5,d0
        add.w   d2,d0
        move.w  d6,d1
        addq.w  #2,d1
        moveq   #$1f,d4
        bsr.w   gz_put_px
        addq.w  #1,d2
        cmp.w   #2,d2
        ble.s   .dh_bx
        moveq   #-1,d2
.dh_by:
        move.w  d5,d0
        subq.w  #2,d0
        move.w  d6,d1
        add.w   d2,d1
        moveq   #$1f,d4
        bsr.w   gz_put_px
        move.w  d5,d0
        addq.w  #2,d0
        move.w  d6,d1
        add.w   d2,d1
        moveq   #$1f,d4
        bsr.w   gz_put_px
        addq.w  #1,d2
        cmp.w   #1,d2
        ble.s   .dh_by

        ; Solid 3x3 fill only for front-facing handles
        btst    #0,d3
        beq.w   .dh_done
        move.w  gz_tmp_col,d4
        moveq   #-1,d3
.dh_fy:
        moveq   #-1,d2
.dh_fx:
        move.w  d5,d0
        add.w   d2,d0
        move.w  d6,d1
        add.w   d3,d1
        bsr.w   gz_put_px
        addq.w  #1,d2
        cmp.w   #1,d2
        ble.s   .dh_fx
        addq.w  #1,d3
        cmp.w   #1,d3
        ble.s   .dh_fy
        ; Bright center pip
        move.w  d5,d0
        move.w  d6,d1
        moveq   #15,d4
        bsr.w   gz_put_px
        bra.w   .dh_done

        ; Center handle: 7x7 diamond (XOR border + bright 3x3 core)
.dh_center:
        moveq   #3,d3
        bsr.s   .dh_diamond_xor
        move.w  d5,d0
        move.w  d6,d1
        moveq   #15,d4
        bsr.w   gz_put_px
        move.w  d5,d0
        subq.w  #1,d0
        move.w  d6,d1
        moveq   #14,d4
        bsr.w   gz_put_px
        move.w  d5,d0
        addq.w  #1,d0
        move.w  d6,d1
        bsr.w   gz_put_px
        move.w  d5,d0
        move.w  d6,d1
        subq.w  #1,d1
        bsr.w   gz_put_px
        move.w  d5,d0
        move.w  d6,d1
        addq.w  #1,d1
        bsr.w   gz_put_px
        bra.s   .dh_done

        ; Polygon vertex handle: diamond (radius 3 if active PT:, else 2)
.dh_vert:
        move.w  d7,d2
        sub.w   #9,d2                         ; 1-based vertex index
        moveq   #2,d3
        cmp.w   G_SEL_PT,d2
        bne.s   .dh_vdraw
        moveq   #3,d3
.dh_vdraw:
        bsr.s   .dh_diamond_xor
        move.w  d5,d0
        move.w  d6,d1
        moveq   #15,d4
        bsr.w   gz_put_px
.dh_done:
        movem.l (a7)+,d0-d7/a0-a1
        rts

; Draw hollow diamond of radius d3 around (d5, d6) in XOR mode
.dh_diamond_xor:
        moveq   #$1f,d4
        moveq   #0,d2
.dx_lp:
        move.w  d3,d7
        sub.w   d2,d7                         ; |dy| = r - |dx|
        move.w  d5,d0
        add.w   d2,d0
        move.w  d6,d1
        add.w   d7,d1
        bsr.w   gz_put_px
        tst.w   d7
        beq.s   .dx_ny
        move.w  d5,d0
        add.w   d2,d0
        move.w  d6,d1
        sub.w   d7,d1
        bsr.w   gz_put_px
.dx_ny:
        tst.w   d2
        beq.s   .dx_nxt
        move.w  d5,d0
        sub.w   d2,d0
        move.w  d6,d1
        add.w   d7,d1
        bsr.w   gz_put_px
        tst.w   d7
        beq.s   .dx_nxt
        move.w  d5,d0
        sub.w   d2,d0
        move.w  d6,d1
        sub.w   d7,d1
        bsr.w   gz_put_px
.dx_nxt:
        addq.w  #1,d2
        cmp.w   d3,d2
        ble.s   .dx_lp
        rts

; Hover XOR ring on E_FRONT_SCR
gz_clear_hover:
        tst.w   gz_prev_hover
        bmi.s   .ch_done
        bsr.s   gz_draw_hover_idx
        move.w  #-1,gz_prev_hover
.ch_done:
        rts

gz_draw_hover_idx:
        move.w  gz_prev_hover,d0
        bmi.s   .hi_done
        cmp.w   gz_handle_cnt,d0
        bhs.s   .hi_done
        lsl.w   #4,d0
        lea     gz_handles,a0
        adda.w  d0,a0
        move.w  H_SX(a0),d5
        move.w  H_SY(a0),d6
        movem.l d0-d7/a0-a6,-(a7)
        jsr     E_CUR_RESTORE
        movea.l E_FRONT_SCR,a6
        moveq   #$1f,d4
        moveq   #-4,d2
.hi_x:
        move.w  d5,d0
        add.w   d2,d0
        move.w  d6,d1
        subq.w  #4,d1
        bsr.w   gz_put_px
        move.w  d5,d0
        add.w   d2,d0
        move.w  d6,d1
        addq.w  #4,d1
        bsr.w   gz_put_px
        addq.w  #1,d2
        cmp.w   #4,d2
        ble.s   .hi_x
        moveq   #-3,d2
.hi_y:
        move.w  d5,d0
        subq.w  #4,d0
        move.w  d6,d1
        add.w   d2,d1
        bsr.w   gz_put_px
        move.w  d5,d0
        addq.w  #4,d0
        move.w  d6,d1
        add.w   d2,d1
        bsr.w   gz_put_px
        addq.w  #1,d2
        cmp.w   #3,d2
        ble.s   .hi_y
        jsr     E_CUR_DRAW
        movem.l (a7)+,d0-d7/a0-a6
.hi_done:
        rts

; ===========================================================================
; Cohen-Sutherland 4-bit clipped line drawer -> G_LINE_DRAW
; Input: d0=x0, d1=y0, d2=x1, d3=y1, d4=mode, a6=screen_base
; ===========================================================================
gz_outcode:
        moveq   #0,d7
        cmp.w   gz_vp_xmin,d5
        bge.s   .oc1
        bset    #0,d7
        bra.s   .oc2
.oc1:   cmp.w   gz_vp_xmax,d5
        ble.s   .oc2
        bset    #1,d7
.oc2:   cmp.w   gz_vp_ytop,d6
        bge.s   .oc3
        bset    #2,d7
        bra.s   .oc4
.oc3:   cmp.w   gz_vp_ybot,d6
        ble.s   .oc4
        bset    #3,d7
.oc4:   rts

gz_clip_line:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  d4,gz_line_mode
        move.l  a6,gz_line_scr
        moveq   #8,d4
        movea.w d4,a5                         ; iteration safety cap
.cl_loop:
        move.w  d0,d5
        move.w  d1,d6
        bsr.s   gz_outcode
        move.w  d7,a0                         ; c0
        move.w  d2,d5
        move.w  d3,d6
        bsr.s   gz_outcode
        move.w  d7,a1                         ; c1

        move.w  a0,d4
        or.w    d7,d4
        beq.w   .cl_accept
        move.w  a0,d4
        and.w   d7,d4
        bne.w   .cl_reject
        subq.w  #1,a5
        move.w  a5,d4
        bmi.w   .cl_reject

        move.w  a0,d4
        bne.s   .cl_c0
        move.w  a1,d4
.cl_c0:
        ; Compute intersection against violated edge
        btst    #3,d4                         ; y > ybot
        bne.s   .cl_bot
        btst    #2,d4                         ; y < ytop
        bne.s   .cl_top
        btst    #1,d4                         ; x > xmax
        bne.s   .cl_right
        ; x < xmin
        move.w  gz_vp_xmin,d5
        bra.s   .cl_ix
.cl_right:
        move.w  gz_vp_xmax,d5
.cl_ix:
        move.w  d2,d6
        sub.w   d0,d6
        beq.w   .cl_reject
        move.w  d3,d7
        sub.w   d1,d7
        move.w  d5,gz_tmp_wx
        sub.w   d0,gz_tmp_wx
        muls.w  gz_tmp_wx,d7
        divs.w  d6,d7
        add.w   d1,d7
        move.w  d7,d6
        bra.s   .cl_store

.cl_bot:
        move.w  gz_vp_ybot,d6
        bra.s   .cl_iy
.cl_top:
        move.w  gz_vp_ytop,d6
.cl_iy:
        move.w  d3,d7
        sub.w   d1,d7
        beq.w   .cl_reject
        move.w  d2,d5
        sub.w   d0,d5
        move.w  d6,gz_tmp_wy
        sub.w   d1,gz_tmp_wy
        muls.w  gz_tmp_wy,d5
        divs.w  d7,d5
        add.w   d0,d5
.cl_store:
        move.w  a0,d4
        beq.s   .cl_upd1
        move.w  d5,d0
        move.w  d6,d1
        bra.w   .cl_loop
.cl_upd1:
        move.w  d5,d2
        move.w  d6,d3
        bra.w   .cl_loop

.cl_accept:
        move.w  gz_line_mode,d4
        movea.l gz_line_scr,a6
        jsr     G_LINE_DRAW
.cl_reject:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ===========================================================================
; Snapshot / Restore object helpers (for drag, Esc cancel, and Ctrl+Z undo)
; ===========================================================================
gz_snap_obj:
        ; a0=dest buffer (SNAP_SIZE), G_OBJ_PTR = source
        movem.l d0/a0-a1,-(a7)
        movea.l G_OBJ_PTR,a1
        moveq   #15,d0                        ; 64 bytes = 16 longs
.so_lp:
        move.l  (a1)+,(a0)+
        dbra    d0,.so_lp
        move.w  gz_box_x,(a0)+
        move.w  gz_box_y,(a0)+
        move.w  gz_box_z,(a0)+
        move.w  gz_box_sx,(a0)+
        move.w  gz_box_sy,(a0)+
        move.w  gz_box_sz,(a0)+
        clr.w   (a0)+                         ; grp dx
        clr.w   (a0)+                         ; grp dy
        clr.w   (a0)+                         ; grp dz
        movem.l (a7)+,d0/a0-a1
        rts

gz_sync_sel_from_cand:
        ; Sync G_SEL_X..G_SEL_SZ (and G_SEL_VX if poly) from candidate state
        lea     G_SEL_X,a0
        move.w  gz_c_x,(a0)+
        move.w  gz_c_y,(a0)+
        move.w  gz_c_z,(a0)+
        move.w  gz_c_sx,(a0)+
        move.w  gz_c_sy,(a0)+
        move.w  gz_c_sz,(a0)+
        move.w  G_OBJ_TYPE,d0
        cmp.w   #10,d0
        blt.s   .sc_drw
        cmp.w   #14,d0
        bgt.s   .sc_drw
        move.w  gz_drag_vi,d0
        mulu.w  #6,d0
        lea     gz_c_verts,a1
        adda.w  d0,a1
        lea     G_SEL_VX,a0
        move.w  (a1)+,(a0)+
        move.w  (a1)+,(a0)+
        move.w  (a1)+,(a0)+
.sc_drw:
        jsr     G_STATUS_DRW
        rts

; ===========================================================================
; gz_apply_group_delta: add (d0=dx, d1=dy, d2=dz) to group ptr a4 and children
; ===========================================================================
gz_apply_group_delta:
        movem.l d0-d7/a0-a4,-(a7)
        add.w   d0,4(a4)
        add.w   d1,6(a4)
        add.w   d2,8(a4)
        move.w  2(a4),d7
        lea     $14(a4),a3
        btst    #7,(a4)
        beq.s   .ag_nh
        addq.w  #6,a3
.ag_nh:
        subq.w  #1,d7
        bmi.s   .ag_done
.ag_lp:
        move.w  (a3)+,G_OBJ_FINDID
        movem.l d0-d2/d7/a3,-(a7)
        clr.w   d0
        jsr     G_OBJ_FIND
        movea.l a0,a2
        movem.l (a7)+,d0-d2/d7/a3
        move.l  a2,d3
        beq.s   .ag_nxt
        add.w   d0,4(a2)
        add.w   d1,6(a2)
        add.w   d2,8(a2)
.ag_nxt:
        dbra    d7,.ag_lp
.ag_done:
        movem.l (a7)+,d0-d7/a0-a4
        rts

; ===========================================================================
; gz_do_undo: 1-step Undo / Redo toggle on currently selected object
; ===========================================================================
gz_do_undo:
        tst.b   gz_undo_valid
        beq.w   .un_done
        move.l  G_OBJ_PTR,d0
        beq.w   .un_done
        cmp.l   gz_undo_ptr,d0
        bne.w   .un_done
        move.w  G_OBJ_ID,d1
        cmp.w   gz_undo_id,d1
        bne.w   .un_done

        movea.l d0,a4
        move.w  gz_undo_type,d0
        cmp.w   #15,d0
        bne.s   .un_nongrp
        ; Negate stored group delta to undo/redo cleanly
        lea     gz_undo_buf+76,a0
        move.w  (a0),d0
        neg.w   d0
        move.w  d0,(a0)+
        move.w  (a0),d1
        neg.w   d1
        move.w  d1,(a0)+
        move.w  (a0),d2
        neg.w   d2
        move.w  d2,(a0)+
        bsr.w   gz_apply_group_delta
        add.w   d0,gz_box_x
        add.w   d1,gz_box_y
        add.w   d2,gz_box_z
        lea     G_SEL_X,a0
        move.w  gz_box_x,(a0)+
        move.w  gz_box_y,(a0)+
        move.w  gz_box_z,(a0)+
        bra.s   .un_redraw

.un_nongrp:
        ; Swap object words with gz_undo_buf
        lea     G_OBJ_WORDS,a0
        add.w   d0,d0
        move.w  (a0,d0.w),d7                  ; word count
        cmp.w   #32,d7
        ble.s   .un_wc_ok
        moveq   #32,d7
.un_wc_ok:
        lea     gz_undo_buf,a0
        movea.l a4,a1
        subq.w  #1,d7
.un_sw:
        move.w  (a0),d0
        move.w  (a1),(a0)+
        move.w  d0,(a1)+
        dbra    d7,.un_sw
        ; Sync status bar from restored object
        lea     G_SEL_X,a0
        move.w  4(a4),(a0)+
        move.w  6(a4),(a0)+
        move.w  8(a4),(a0)+
        move.w  10(a4),(a0)+
        move.w  12(a4),(a0)+
        move.w  14(a4),(a0)+
.un_redraw:
        jsr     G_STATUS_DRW
        bsr.w   gz_force_redraw
.un_done:
        rts

; ===========================================================================
; gz_run_drag: complete interactive 50 Hz XOR wireframe drag loop
; ===========================================================================
gz_run_drag:
        move.w  gz_drag_idx,d0
        lsl.w   #4,d0
        lea     gz_handles,a5
        adda.w  d0,a5                         ; a5 = grabbed handle entry

        move.w  H_KIND(a5),gz_drag_kind
        move.w  H_CZ(a5),gz_drag_cz
        move.w  H_WX(a5),gz_p0_x
        move.w  H_WY(a5),gz_p0_y
        move.w  H_WZ(a5),gz_p0_z
        move.w  G_MOUSE_X,gz_mx0
        move.w  G_MOUSE_Y,gz_my0
        move.w  G_MOUSE_X,gz_last_mx
        move.w  G_MOUSE_Y,gz_last_my
        clr.b   gz_last_fine

        ; Determine initiating mouse button (bit1=LMB, bit0=RMB active-low)
        move.b  G_MOUSE_BTN,d0
        btst    #1,d0
        beq.s   .rd_lmb
        moveq   #0,d1                         ; RMB bit 0
        moveq   #1,d2                         ; opposite = LMB bit 1
        bra.s   .rd_btn_ok
.rd_lmb:
        moveq   #1,d1                         ; LMB bit 1
        moveq   #0,d2                         ; opposite = RMB bit 0
.rd_btn_ok:
        move.b  d1,gz_drag_btn
        move.b  d2,gz_opp_btn

        ; Alt-mode if RMB drag or Shift held
        moveq   #0,d3
        tst.b   d1
        beq.s   .rd_alt                       ; RMB = alt mode
        tst.b   G_SHIFT_FLG
        bne.s   .rd_alt
        lea     G_KEY_TBL,a0
        tst.b   $2a(a0)
        bne.s   .rd_alt
        tst.b   $36(a0)
        beq.s   .rd_no_alt
.rd_alt:
        moveq   #1,d3
.rd_no_alt:
        ; Snapshot original object state
        lea     gz_drag_snap,a0
        bsr.w   gz_snap_obj
        move.l  G_OBJ_PTR,gz_snap_ptr
        move.w  G_OBJ_ID,gz_snap_id
        move.w  G_OBJ_TYPE,gz_snap_type
        bsr.w   gz_init_cand_from_snap

        ; Pick drag mode and axis
        move.w  gz_drag_kind,d0
        move.w  gz_snap_type,d4
        tst.w   d0
        beq.s   .rd_center
        cmp.w   #10,d0
        bge.s   .rd_vert

        ; Face/axis handle (1..6 -> axis 0=X,1=Y,2=Z, sign 0=+,1=-)
        subq.w  #1,d0
        move.w  d0,d1
        lsr.w   #1,d1
        move.w  d1,gz_drag_axis               ; 0=X, 1=Y, 2=Z
        andi.w  #1,d0
        move.w  d0,gz_drag_neg                ; 0=+, 1=-
        cmp.w   #15,d4
        beq.s   .rd_grp_axis
        tst.w   d3
        bne.s   .rd_axis_move
        move.w  #DM_FACE_RESIZE,gz_drag_mode
        bra.s   .rd_basis
.rd_grp_axis:
.rd_axis_move:
        move.w  #DM_AXIS_MOVE,gz_drag_mode
        bra.s   .rd_basis

.rd_center:
        tst.w   d3
        bne.s   .rd_cy
        move.w  #DM_XZ_MOVE,gz_drag_mode
        bra.s   .rd_basis
.rd_cy:
        move.w  #DM_Y_MOVE,gz_drag_mode
        move.w  #1,gz_drag_axis
        bra.s   .rd_basis

.rd_vert:
        sub.w   #10,d0
        move.w  d0,gz_drag_vi
        addq.w  #1,d0
        move.w  d0,G_SEL_PT                   ; update active PT:
        tst.w   d3
        bne.s   .rd_vy
        move.w  #DM_VERT_XZ,gz_drag_mode
        bra.s   .rd_basis
.rd_vy:
        move.w  #DM_VERT_Y,gz_drag_mode
        move.w  #1,gz_drag_axis

.rd_basis:
        bsr.w   gz_setup_basis
        clr.w   gz_prev_ecnt

        ; Draw initial XOR wireframe on E_FRONT_SCR
        jsr     E_CUR_RESTORE
        bsr.w   gz_draw_cand_wire
        jsr     E_CUR_DRAW

        ; ---- 50 Hz Drag Loop ----
.rd_loop:
        ; Wait 1 VBL for clean 50 Hz pacing
        clr.w   G_VBL_WAIT
.rd_wvbl:
        tst.w   G_VBL_WAIT
        bpl.s   .rd_wvbl

        ; Check Esc cancel
        lea     G_KEY_TBL,a0
        tst.b   $01(a0)
        bne.w   .rd_cancel

        ; Check opposite mouse button cancel / initiating button release
        move.b  G_MOUSE_BTN,d0
        moveq   #0,d1
        move.b  gz_opp_btn,d1
        btst    d1,d0
        beq.w   .rd_cancel
        move.b  gz_drag_btn,d1
        btst    d1,d0
        bne.w   .rd_commit                    ; initiating button released!

        ; Fine mode check (Alt $38 or Ctrl $1d)
        moveq   #0,d4
        tst.b   $38(a0)
        bne.s   .rd_fine
        tst.b   $1d(a0)
        beq.s   .rd_nofine
.rd_fine:
        moveq   #1,d4
.rd_nofine:
        move.w  G_MOUSE_X,d0
        move.w  G_MOUSE_Y,d1
        cmp.w   gz_last_mx,d0
        bne.s   .rd_upd
        cmp.w   gz_last_my,d1
        bne.s   .rd_upd
        cmp.b   gz_last_fine,d4
        beq.s   .rd_loop
.rd_upd:
        move.w  d0,gz_last_mx
        move.w  d1,gz_last_my
        move.b  d4,gz_last_fine

        ; Compute new candidate geometry from (mx - mx0, my - my0)
        sub.w   gz_mx0,d0
        sub.w   gz_my0,d1
        bsr.w   gz_update_candidate

        ; Erase old wireframe, draw new wireframe (XOR on E_FRONT_SCR)
        jsr     E_CUR_RESTORE
        bsr.w   gz_erase_prev_wire
        bsr.w   gz_draw_cand_wire
        jsr     E_CUR_DRAW
        bsr.w   gz_sync_sel_from_cand
        bra.w   .rd_loop

.rd_cancel:
        jsr     E_CUR_RESTORE
        bsr.w   gz_erase_prev_wire
        jsr     E_CUR_DRAW
        bsr.w   gz_init_cand_from_snap
        bsr.w   gz_sync_sel_from_cand
.rd_wait_up:
        move.b  G_MOUSE_BTN,d0
        andi.b  #$03,d0
        cmp.b   #$03,d0
        bne.s   .rd_wait_up
        rts

.rd_commit:
        jsr     E_CUR_RESTORE
        bsr.w   gz_erase_prev_wire
        jsr     E_CUR_DRAW
        bsr.w   gz_commit_candidate
        rts

; ===========================================================================
; Initialize candidate state from gz_drag_snap
; ===========================================================================
gz_init_cand_from_snap:
        lea     gz_drag_snap,a0
        move.w  gz_snap_type,d0
        cmp.w   #15,d0
        beq.s   .ic_grp
        move.w  4(a0),gz_c_x
        move.w  6(a0),gz_c_y
        move.w  8(a0),gz_c_z
        move.w  10(a0),gz_c_sx
        move.w  12(a0),gz_c_sy
        move.w  14(a0),gz_c_sz
        clr.w   gz_c_dx
        clr.w   gz_c_dy
        clr.w   gz_c_dz
        ; Copy pyramid insets (4 words at +$1a)
        move.w  $1a(a0),gz_c_pyr
        move.w  $1c(a0),gz_c_pyr+2
        move.w  $1e(a0),gz_c_pyr+4
        move.w  $20(a0),gz_c_pyr+6
        ; Copy polygon vertices (up to 6 verts * 3 words = 18 words at +$16)
        lea     $16(a0),a1
        lea     gz_c_verts,a2
        moveq   #8,d1
.ic_vl:
        move.l  (a1)+,(a2)+
        dbra    d1,.ic_vl
        rts
.ic_grp:
        move.w  64(a0),gz_c_x
        move.w  66(a0),gz_c_y
        move.w  68(a0),gz_c_z
        move.w  70(a0),gz_c_sx
        move.w  72(a0),gz_c_sy
        move.w  74(a0),gz_c_sz
        clr.w   gz_c_dx
        clr.w   gz_c_dy
        clr.w   gz_c_dz
        rts

; ===========================================================================
; Precompute perspective screen-to-world basis at gz_p0_{x,y,z}
; ===========================================================================
gz_setup_basis:
        ; Choose adaptive finite-difference step so distant objects stay precise
        cmpi.w  #512,gz_drag_cz
        blt.s   .sb_step64
        move.w  #256,gz_basis_step
        move.w  #8,gz_basis_sh
        bra.s   .sb_step_ok
.sb_step64:
        move.w  #64,gz_basis_step
        move.w  #6,gz_basis_sh
.sb_step_ok:
        move.w  gz_p0_x,d0
        move.w  gz_p0_y,d1
        move.w  gz_p0_z,d2
        bsr.w   gz_project
        move.w  d0,gz_b0_sx
        move.w  d1,gz_b0_sy

        ; Project P0 + step*X
        move.w  gz_p0_x,d0
        add.w   gz_basis_step,d0
        move.w  gz_p0_y,d1
        move.w  gz_p0_z,d2
        bsr.w   gz_project
        sub.w   gz_b0_sx,d0
        sub.w   gz_b0_sy,d1
        move.w  d0,gz_ux
        move.w  d1,gz_uy

        ; Project P0 + step*Y
        move.w  gz_p0_x,d0
        move.w  gz_p0_y,d1
        add.w   gz_basis_step,d1
        move.w  gz_p0_z,d2
        bsr.w   gz_project
        sub.w   gz_b0_sx,d0
        sub.w   gz_b0_sy,d1
        move.w  d0,gz_wx
        move.w  d1,gz_wy

        ; Project P0 + step*Z
        move.w  gz_p0_x,d0
        move.w  gz_p0_y,d1
        move.w  gz_p0_z,d2
        add.w   gz_basis_step,d2
        bsr.w   gz_project
        sub.w   gz_b0_sx,d0
        sub.w   gz_b0_sy,d1
        move.w  d0,gz_vx
        move.w  d1,gz_vy

        ; 1-axis denominator = ux^2 + uy^2 (or Y / Z depending on gz_drag_axis)
        move.w  gz_drag_axis,d0
        beq.s   .sb_ax_x
        cmp.w   #1,d0
        beq.s   .sb_ax_y
        move.w  gz_vx,d2
        move.w  gz_vy,d3
        bra.s   .sb_ax_go
.sb_ax_y:
        move.w  gz_wx,d2
        move.w  gz_wy,d3
        bra.s   .sb_ax_go
.sb_ax_x:
        move.w  gz_ux,d2
        move.w  gz_uy,d3
.sb_ax_go:
        move.w  d2,gz_ax_x
        move.w  d3,gz_ax_y
        muls.w  d2,d2
        muls.w  d3,d3
        add.l   d3,d2
        move.l  d2,gz_ax_len2

        ; 2x2 XZ determinant = ux*vy - vx*uy
        move.w  gz_ux,d0
        muls.w  gz_vy,d0
        move.w  gz_vx,d1
        muls.w  gz_uy,d1
        sub.l   d1,d0
        move.l  d0,gz_xz_det
        rts

; Snap d0.w to active STEP (or 1 if gz_last_fine != 0)
gz_snap_delta:
        tst.b   gz_last_fine
        bne.s   .sd_ret
        move.w  G_STEP_SIZE,d2
        cmp.w   #1,d2
        ble.s   .sd_ret
        move.w  d2,d3
        asr.w   #1,d3
        tst.w   d0
        bmi.s   .sd_neg
        add.w   d3,d0
        ext.l   d0
        divs.w  d2,d0
        muls.w  d2,d0
        rts
.sd_neg:
        sub.w   d3,d0
        ext.l   d0
        divs.w  d2,d0
        muls.w  d2,d0
.sd_ret:
        rts

; Map mouse delta (d0=dmx, d1=dmy) -> 1-axis world delta in d0.w
gz_map_1axis:
        move.l  gz_ax_len2,d2
        cmp.l   #4,d2
        blt.s   .m1_fb
        move.w  gz_ax_x,d3
        muls.w  d0,d3
        move.w  gz_ax_y,d4
        muls.w  d1,d4
        add.l   d4,d3
        move.w  gz_basis_sh,d5
        asl.l   d5,d3                         ; * gz_basis_step
        ; Avoid overflow in divs.w: shift both down if len2 > 32767
.m1_sh:
        cmp.l   #32760,d2
        ble.s   .m1_div
        asr.l   #1,d3
        asr.l   #1,d2
        bra.s   .m1_sh
.m1_div:
        move.l  d3,d4
        divs.w  d2,d3
        bvc.s   .m1_ok
        move.w  #8192,d3
        tst.l   d4
        bpl.s   .m1_ok
        neg.w   d3
.m1_ok:
        move.w  d3,d0
        bra.s   gz_snap_delta
.m1_fb:
        ; Edge-on fallback: 1 px = 4 units (vertical -> -dmy, horizontal -> dmx)
        cmpi.w  #1,gz_drag_axis
        bne.s   .m1_h
        neg.w   d1
        asl.w   #2,d1
        move.w  d1,d0
        bra.w   gz_snap_delta
.m1_h:
        asl.w   #2,d0
        bra.w   gz_snap_delta

; Map mouse delta (d0=dmx, d1=dmy) -> XZ world delta (d0=dx, d1=dz)
gz_map_xz:
        move.l  gz_xz_det,d2
        move.l  d2,d3
        bpl.s   .mxz_abs
        neg.l   d3
.mxz_abs:
        cmp.l   #8,d3
        blt.w   .mxz_fb
        ; dx = ((dmx * vy - vx * dmy) * step) / det
        move.w  gz_vy,d3
        muls.w  d0,d3
        move.w  gz_vx,d4
        muls.w  d1,d4
        sub.l   d4,d3
        move.w  gz_basis_sh,d5
        asl.l   d5,d3
        ; dz = ((ux * dmy - dmx * uy) * step) / det
        move.w  gz_ux,d4
        muls.w  d1,d4
        move.w  gz_uy,d5
        muls.w  d0,d5
        sub.l   d5,d4
        move.w  gz_basis_sh,d5
        asl.l   d5,d4
        ; Scale down so det fits in signed 16-bit
.mxz_sh:
        move.l  d2,d5
        bpl.s   .mxz_sp
        neg.l   d5
.mxz_sp:
        cmp.l   #32760,d5
        ble.s   .mxz_div
        asr.l   #1,d2
        asr.l   #1,d3
        asr.l   #1,d4
        bra.s   .mxz_sh
.mxz_div:
        move.l  d3,d5
        divs.w  d2,d3
        bvc.s   .mxz_dx_ok
        move.w  #8192,d3
        tst.l   d5
        bpl.s   .mxz_dx_ok
        neg.w   d3
.mxz_dx_ok:
        move.l  d4,d5
        divs.w  d2,d4
        bvc.s   .mxz_dz_ok
        move.w  #8192,d4
        tst.l   d5
        bpl.s   .mxz_dz_ok
        neg.w   d4
.mxz_dz_ok:
        move.w  d3,d0
        move.w  d4,gz_tmp_dz
        bsr.w   gz_snap_delta
        move.w  d0,gz_tmp_dx
        move.w  gz_tmp_dz,d0
        bsr.w   gz_snap_delta
        move.w  d0,d1
        move.w  gz_tmp_dx,d0
        rts
.mxz_fb:
        ; Edge-on fallback
        asl.w   #2,d0
        neg.w   d1
        asl.w   #2,d1
        move.w  d1,gz_tmp_dz
        bsr.w   gz_snap_delta
        move.w  d0,gz_tmp_dx
        move.w  gz_tmp_dz,d0
        bsr.w   gz_snap_delta
        move.w  d0,d1
        move.w  gz_tmp_dx,d0
        rts

; ===========================================================================
; gz_update_candidate: (d0=dmx, d1=dmy) -> updates gz_c_* clamped to [0..$2000]
; ===========================================================================
gz_update_candidate:
        move.w  d0,d6
        move.w  d1,d7
        bsr.w   gz_init_cand_from_snap
        move.w  d6,d0
        move.w  d7,d1
        move.w  gz_drag_mode,d2

        cmp.w   #DM_XZ_MOVE,d2
        beq.w   .uc_xz_move
        cmp.w   #DM_Y_MOVE,d2
        beq.w   .uc_axis_move
        cmp.w   #DM_AXIS_MOVE,d2
        beq.w   .uc_axis_move
        cmp.w   #DM_FACE_RESIZE,d2
        beq.w   .uc_resize
        cmp.w   #DM_VERT_XZ,d2
        beq.w   .uc_vert_xz
        ; DM_VERT_Y
        bsr.w   gz_map_1axis
        move.w  gz_drag_vi,d2
        mulu.w  #6,d2
        lea     gz_c_verts,a0
        adda.w  d2,a0
        move.w  2(a0),d1
        add.w   d0,d1
        move.w  gz_c_y,d2
        add.w   d2,d1
        cmp.w   #0,d1
        bge.s   .uvy_lo
        moveq   #0,d1
.uvy_lo: cmp.w  #$2000,d1
        ble.s   .uvy_hi
        move.w  #$2000,d1
.uvy_hi: sub.w  d2,d1
        move.w  d1,2(a0)
        rts

.uc_vert_xz:
        bsr.w   gz_map_xz
        move.w  gz_drag_vi,d2
        mulu.w  #6,d2
        lea     gz_c_verts,a0
        adda.w  d2,a0
        ; X
        move.w  (a0),d3
        add.w   d0,d3
        add.w   gz_c_x,d3
        tst.w   d3
        bpl.s   .uvx_lo
        moveq   #0,d3
.uvx_lo: cmp.w  #$2000,d3
        ble.s   .uvx_hi
        move.w  #$2000,d3
.uvx_hi: sub.w  gz_c_x,d3
        move.w  d3,(a0)
        ; Z
        move.w  4(a0),d3
        add.w   d1,d3
        add.w   gz_c_z,d3
        tst.w   d3
        bpl.s   .uvz_lo
        moveq   #0,d3
.uvz_lo: cmp.w  #$2000,d3
        ble.s   .uvz_hi
        move.w  #$2000,d3
.uvz_hi: sub.w  gz_c_z,d3
        move.w  d3,4(a0)
        rts

.uc_xz_move:
        bsr.w   gz_map_xz
        ; Clamp X
        move.w  gz_c_x,d2
        move.w  gz_c_sx,d3
        bsr.w   .uc_clamp_move
        move.w  d0,gz_c_dx
        add.w   d0,gz_c_x
        ; Clamp Z
        move.w  d1,d0
        move.w  gz_c_z,d2
        move.w  gz_c_sz,d3
        bsr.w   .uc_clamp_move
        move.w  d0,gz_c_dz
        add.w   d0,gz_c_z
        rts

.uc_axis_move:
        bsr.w   gz_map_1axis
        move.w  gz_drag_axis,d4
        beq.s   .am_x
        cmp.w   #1,d4
        beq.s   .am_y
        move.w  gz_c_z,d2
        move.w  gz_c_sz,d3
        bsr.w   .uc_clamp_move
        move.w  d0,gz_c_dz
        add.w   d0,gz_c_z
        rts
.am_y:  move.w  gz_c_y,d2
        move.w  gz_c_sy,d3
        bsr.w   .uc_clamp_move
        move.w  d0,gz_c_dy
        add.w   d0,gz_c_y
        rts
.am_x:  move.w  gz_c_x,d2
        move.w  gz_c_sx,d3
        bsr.w   .uc_clamp_move
        move.w  d0,gz_c_dx
        add.w   d0,gz_c_x
        rts

.uc_clamp_move:
        ; d0=delta, d2=pos, d3=size -> clamped delta in d0
        move.w  d2,d4
        add.w   d0,d4
        bpl.s   .cm_hi
        move.w  d2,d0
        neg.w   d0
        rts
.cm_hi:
        move.w  #$2000,d5
        sub.w   d3,d5
        cmp.w   d5,d4
        ble.s   .cm_ok
        move.w  d5,d0
        sub.w   d2,d0
.cm_ok:
        rts

.uc_resize:
        bsr.w   gz_map_1axis
        move.w  gz_drag_axis,d4
        lea     gz_c_x,a0
        lea     gz_c_sx,a1
        add.w   d4,d4
        adda.w  d4,a0                         ; &pos[axis]
        adda.w  d4,a1                         ; &size[axis]
        move.w  (a0),d2                       ; pos
        move.w  (a1),d3                       ; size
        tst.w   gz_drag_neg
        bne.s   .uc_res_neg

        ; Positive face (+): pos anchored, size += d0 (clamped [1, $2000-pos])
        add.w   d0,d3
        cmp.w   #1,d3
        bge.s   .rp_hi
        moveq   #1,d3
.rp_hi: move.w  #$2000,d5
        sub.w   d2,d5
        cmp.w   d5,d3
        ble.s   .rp_ok
        move.w  d5,d3
.rp_ok: move.w  d3,(a1)
        bra.s   .uc_clamp_pyr

.uc_res_neg:
        ; Negative face (-): far = pos + size anchored! pos += d0, size = far - pos
        move.w  d2,d5
        add.w   d3,d5                         ; far
        add.w   d0,d2                         ; new pos
        bpl.s   .rn_lo
        moveq   #0,d2
.rn_lo: move.w  d5,d4
        subq.w  #1,d4                         ; max pos = far - 1
        cmp.w   d4,d2
        ble.s   .rn_ok
        move.w  d4,d2
.rn_ok: move.w  d2,(a0)
        sub.w   d2,d5
        move.w  d5,(a1)

.uc_clamp_pyr:
        ; Clamp pyramid inset words (types 4..9) inside new box extents
        move.w  gz_snap_type,d0
        cmp.w   #4,d0
        blt.s   .cp_done
        cmp.w   #9,d0
        bgt.s   .cp_done
        ; Choose face dimensions (u, v) by pyramid axis
        cmp.w   #5,d0
        ble.s   .cp_yz
        cmp.w   #7,d0
        ble.s   .cp_xz
        move.w  gz_c_sx,d2
        move.w  gz_c_sy,d3
        bra.s   .cp_go
.cp_yz: move.w  gz_c_sy,d2
        move.w  gz_c_sz,d3
        bra.s   .cp_go
.cp_xz: move.w  gz_c_sx,d2
        move.w  gz_c_sz,d3
.cp_go:
        lea     gz_c_pyr,a0
        move.w  (a0),d4
        bsr.s   .cp_c
        move.w  d4,(a0)+
        move.w  (a0),d4
        exg     d2,d3
        bsr.s   .cp_c
        move.w  d4,(a0)+
        exg     d2,d3
        move.w  (a0),d4
        bsr.s   .cp_c
        move.w  d4,(a0)+
        move.w  (a0),d4
        exg     d2,d3
        bsr.s   .cp_c
        move.w  d4,(a0)+
.cp_done:
        rts
.cp_c:  tst.w   d4
        bpl.s   .cp_hi
        moveq   #0,d4
        rts
.cp_hi: cmp.w   d2,d4
        ble.s   .cp_ok
        move.w  d2,d4
.cp_ok: rts

; ===========================================================================
; gz_commit_candidate: persist candidate to G_OBJ_PTR & record undo buffer
; ===========================================================================
gz_commit_candidate:
        movea.l gz_snap_ptr,a4
        move.w  gz_snap_type,d0
        cmp.w   #15,d0
        beq.w   .cc_group
        cmp.w   #10,d0
        bge.w   .cc_poly

        ; Types 1..9: check if anything changed
        lea     gz_drag_snap,a0
        move.w  gz_c_x,d1
        cmp.w   4(a0),d1
        bne.s   .cc_box_chg
        move.w  gz_c_y,d1
        cmp.w   6(a0),d1
        bne.s   .cc_box_chg
        move.w  gz_c_z,d1
        cmp.w   8(a0),d1
        bne.s   .cc_box_chg
        move.w  gz_c_sx,d1
        cmp.w   10(a0),d1
        bne.s   .cc_box_chg
        move.w  gz_c_sy,d1
        cmp.w   12(a0),d1
        bne.s   .cc_box_chg
        move.w  gz_c_sz,d1
        cmp.w   14(a0),d1
        beq.w   .cc_no_chg
.cc_box_chg:
        bsr.w   gz_save_undo
        move.w  gz_c_x,4(a4)
        move.w  gz_c_y,6(a4)
        move.w  gz_c_z,8(a4)
        move.w  gz_c_sx,10(a4)
        move.w  gz_c_sy,12(a4)
        move.w  gz_c_sz,14(a4)
        cmp.w   #4,d0
        blt.w   .cc_fin
        cmp.w   #9,d0
        bgt.w   .cc_fin
        move.w  gz_c_pyr,$1a(a4)
        move.w  gz_c_pyr+2,$1c(a4)
        move.w  gz_c_pyr+4,$1e(a4)
        move.w  gz_c_pyr+6,$20(a4)
        bra.w   .cc_fin

        ; Types 10..14: recompute normalized bbox + relative vertices
.cc_poly:
        bsr.w   gz_save_undo
        move.w  d0,d7
        subq.w  #8,d7                         ; n_verts (2..6)
        ; Convert candidate verts to world coords and find min/max
        lea     gz_c_verts,a0
        move.w  #$7fff,d1                     ; minX
        move.w  #$7fff,d2                     ; minY
        move.w  #$7fff,d3                     ; minZ
        moveq   #0,d4                         ; maxX
        moveq   #0,d5                         ; maxY
        moveq   #0,d6                         ; maxZ
        move.w  d7,gz_tmp_nv
        subq.w  #1,d7
.cp_mm:
        move.w  (a0),d0
        add.w   gz_c_x,d0
        move.w  d0,(a0)+
        cmp.w   d1,d0
        bge.s   .m1
        move.w  d0,d1
.m1:    cmp.w   d4,d0
        ble.s   .m2
        move.w  d0,d4
.m2:    move.w  (a0),d0
        add.w   gz_c_y,d0
        move.w  d0,(a0)+
        cmp.w   d2,d0
        bge.s   .m3
        move.w  d0,d2
.m3:    cmp.w   d5,d0
        ble.s   .m4
        move.w  d0,d5
.m4:    move.w  (a0),d0
        add.w   gz_c_z,d0
        move.w  d0,(a0)+
        cmp.w   d3,d0
        bge.s   .m5
        move.w  d0,d3
.m5:    cmp.w   d6,d0
        ble.s   .m6
        move.w  d0,d6
.m6:    dbra    d7,.cp_mm
        ; Write origin, size, and relative vertices
        move.w  d1,4(a4)
        move.w  d2,6(a4)
        move.w  d3,8(a4)
        sub.w   d1,d4
        sub.w   d2,d5
        sub.w   d3,d6
        move.w  d4,10(a4)
        move.w  d5,12(a4)
        move.w  d6,14(a4)
        move.w  d1,gz_c_x
        move.w  d2,gz_c_y
        move.w  d3,gz_c_z
        move.w  d4,gz_c_sx
        move.w  d5,gz_c_sy
        move.w  d6,gz_c_sz
        lea     gz_c_verts,a0
        lea     $16(a4),a1
        move.w  gz_tmp_nv,d7
        subq.w  #1,d7
.cp_wr:
        move.w  (a0),d0
        sub.w   d1,d0
        move.w  d0,(a0)+
        move.w  d0,(a1)+
        move.w  (a0),d0
        sub.w   d2,d0
        move.w  d0,(a0)+
        move.w  d0,(a1)+
        move.w  (a0),d0
        sub.w   d3,d0
        move.w  d0,(a0)+
        move.w  d0,(a1)+
        dbra    d7,.cp_wr
        bra.s   .cc_fin

        ; Type 15: Group move
.cc_group:
        move.w  gz_c_dx,d0
        or.w    gz_c_dy,d0
        or.w    gz_c_dz,d0
        beq.s   .cc_no_chg
        bsr.s   gz_save_undo
        move.w  gz_c_dx,gz_undo_buf+76
        move.w  gz_c_dy,gz_undo_buf+78
        move.w  gz_c_dz,gz_undo_buf+80
        move.w  gz_c_dx,d0
        move.w  gz_c_dy,d1
        move.w  gz_c_dz,d2
        bsr.w   gz_apply_group_delta

.cc_fin:
        bsr.w   gz_sync_sel_from_cand
        bsr.w   gz_force_redraw
.cc_no_chg:
        rts

gz_save_undo:
        movem.l d0/a0-a1,-(a7)
        lea     gz_drag_snap,a0
        lea     gz_undo_buf,a1
        move.w  #(SNAP_SIZE/2)-1,d0
.su_lp:
        move.w  (a0)+,(a1)+
        dbra    d0,.su_lp
        move.l  gz_snap_ptr,gz_undo_ptr
        move.w  gz_snap_id,gz_undo_id
        move.w  gz_snap_type,gz_undo_type
        move.b  #1,gz_undo_valid
        movem.l (a7)+,d0/a0-a1
        rts

; ===========================================================================
; XOR Wireframe preview draw & exact erase (E_FRONT_SCR, mode $1f)
; Stores projected screen segments (x0,y0,x1,y1) in gz_prev_edges[] (max 16)
; ===========================================================================
gz_erase_prev_wire:
        move.w  gz_prev_ecnt,d7
        beq.s   .epw_done
        lea     gz_prev_edges,a3
        movea.l E_FRONT_SCR,a6
        subq.w  #1,d7
.epw_lp:
        move.w  (a3)+,d0
        move.w  (a3)+,d1
        move.w  (a3)+,d2
        move.w  (a3)+,d3
        moveq   #$1f,d4
        bsr.w   gz_clip_line
        dbra    d7,.epw_lp
        clr.w   gz_prev_ecnt
.epw_done:
        rts

gz_emit_edge:
        ; a0=vert idx A, a1=vert idx B (in gz_w_sx/sy/cz arrays)
        cmpi.w  #16,gz_prev_ecnt
        bhs.s   .ee_ret
        move.w  d0,d5
        add.w   d5,d5
        move.w  d1,d6
        add.w   d6,d6
        lea     gz_w_cz,a2
        cmp.w   #8,(a2,d5.w)
        ble.s   .ee_ret
        cmp.w   #8,(a2,d6.w)
        ble.s   .ee_ret
        lea     gz_w_sx,a2
        move.w  (a2,d5.w),d0
        move.w  (a2,d6.w),d2
        lea     gz_w_sy,a2
        move.w  (a2,d5.w),d1
        move.w  (a2,d6.w),d3
        move.w  gz_prev_ecnt,d4
        lsl.w   #3,d4
        lea     gz_prev_edges,a3
        adda.w  d4,a3
        move.w  d0,(a3)+
        move.w  d1,(a3)+
        move.w  d2,(a3)+
        move.w  d3,(a3)+
        addq.w  #1,gz_prev_ecnt
        moveq   #$1f,d4
        movea.l E_FRONT_SCR,a6
        bsr.w   gz_clip_line
.ee_ret:
        rts

gz_proj_wvert:
        ; d7=index (0..7), (d0,d1,d2)=world coord
        movem.l d0-d7/a0-a1,-(a7)
        bsr.w   gz_project
        add.w   d7,d7
        lea     gz_w_sx,a0
        move.w  d0,(a0,d7.w)
        lea     gz_w_sy,a0
        move.w  d1,(a0,d7.w)
        lea     gz_w_cz,a0
        move.w  d2,(a0,d7.w)
        movem.l (a7)+,d0-d7/a0-a1
        rts

gz_draw_cand_wire:
        clr.w   gz_prev_ecnt
        move.w  gz_snap_type,d0
        cmp.w   #10,d0
        blt.s   .dw_box
        cmp.w   #14,d0
        ble.w   .dw_poly

        ; ---- 12-edge bounding box wireframe (Types 1..9 & 15) ----
.dw_box:
        move.w  gz_c_x,d3
        move.w  d3,d4
        add.w   gz_c_sx,d4
        move.w  gz_c_y,d5
        move.w  d5,d6
        add.w   gz_c_sy,d6
        move.w  gz_c_z,a3
        move.w  gz_c_z,a4
        adda.w  gz_c_sz,a4

        ; Project 8 corners
        moveq   #0,d7
        move.w  d3,d0
        move.w  d5,d1
        move.w  a3,d2
        bsr.w   gz_proj_wvert
        moveq   #1,d7
        move.w  d4,d0
        move.w  d5,d1
        move.w  a3,d2
        bsr.w   gz_proj_wvert
        moveq   #2,d7
        move.w  d4,d0
        move.w  d6,d1
        move.w  a3,d2
        bsr.w   gz_proj_wvert
        moveq   #3,d7
        move.w  d3,d0
        move.w  d6,d1
        move.w  a3,d2
        bsr.w   gz_proj_wvert
        moveq   #4,d7
        move.w  d3,d0
        move.w  d5,d1
        move.w  a4,d2
        bsr.w   gz_proj_wvert
        moveq   #5,d7
        move.w  d4,d0
        move.w  d5,d1
        move.w  a4,d2
        bsr.w   gz_proj_wvert
        moveq   #6,d7
        move.w  d4,d0
        move.w  d6,d1
        move.w  a4,d2
        bsr.w   gz_proj_wvert
        moveq   #7,d7
        move.w  d3,d0
        move.w  d6,d1
        move.w  a4,d2
        bsr.w   gz_proj_wvert

        ; Draw 12 edges from table
        lea     gz_box_edges,a5
        moveq   #11,d7
.dw_blp:
        moveq   #0,d0
        move.b  (a5)+,d0
        moveq   #0,d1
        move.b  (a5)+,d1
        movem.l d7/a5,-(a7)
        bsr.w   gz_emit_edge
        movem.l (a7)+,d7/a5
        dbra    d7,.dw_blp
        rts

        ; ---- Polygon / line wireframe (Types 10..14) ----
.dw_poly:
        move.w  d0,d6
        subq.w  #8,d6                         ; n_verts (2..6)
        lea     gz_c_verts,a3
        moveq   #0,d7
.dw_pvl:
        move.w  (a3)+,d0
        add.w   gz_c_x,d0
        move.w  (a3)+,d1
        add.w   gz_c_y,d1
        move.w  (a3)+,d2
        add.w   gz_c_z,d2
        bsr.w   gz_proj_wvert
        addq.w  #1,d7
        cmp.w   d6,d7
        blt.s   .dw_pvl
        ; Lines between consecutive vertices (closed if n_verts >= 3)
        moveq   #0,d7
.dw_pel:
        move.w  d7,d0
        move.w  d7,d1
        addq.w  #1,d1
        cmp.w   d6,d1
        blt.s   .dw_pe_ok
        cmp.w   #2,d6
        beq.s   .dw_pe_done
        moveq   #0,d1
.dw_pe_ok:
        movem.l d6-d7,-(a7)
        bsr.w   gz_emit_edge
        movem.l (a7)+,d6-d7
        addq.w  #1,d7
        cmp.w   d6,d7
        blt.s   .dw_pel
.dw_pe_done:
        rts

; ===========================================================================
; Gizmo static tables & state buffers
; ===========================================================================
gz_box_edges:
        dc.b    0,1, 1,2, 2,3, 3,0
        dc.b    4,5, 5,6, 6,7, 7,4
        dc.b    0,4, 1,5, 2,6, 3,7

        even
gz_enabled:     dc.b    1
gz_prev_g:      dc.b    0
gz_prev_z:      dc.b    0
gz_undo_valid:  dc.b    0
gz_drag_btn:    dc.b    0
gz_opp_btn:     dc.b    0
gz_last_fine:   dc.b    0
gz_prev_btn:    dc.b    3

gz_handle_cnt:  dc.w    0
gz_prev_hover:  dc.w    -1
gz_last_mode:   dc.w    -1
gz_last_obj_ptr: dc.l   0
gz_vp_xmin:     dc.w    0
gz_vp_xmax:     dc.w    319
gz_vp_ytop:     dc.w    10
gz_vp_ybot:     dc.w    108
gz_rel_x:       dc.w    0
gz_rel_y:       dc.w    0
gz_rel_z:       dc.w    0
gz_cam_x:       dc.w    0
gz_cam_y:       dc.w    0
gz_cam_z:       dc.w    0
gz_tmp_wx:      dc.w    0
gz_tmp_wy:      dc.w    0
gz_tmp_wz:      dc.w    0
gz_tmp_col:     dc.w    0
gz_tmp_flags:   dc.w    0
gz_tmp_nv:      dc.w    0
gz_tmp_dx:      dc.w    0
gz_tmp_dz:      dc.w    0
gz_drag_cz:     dc.w    0
gz_basis_step:  dc.w    64
gz_basis_sh:    dc.w    6
gz_line_mode:   dc.w    0
gz_line_scr:    dc.l    0

gz_box_x:       dc.w    0
gz_box_y:       dc.w    0
gz_box_z:       dc.w    0
gz_box_sx:      dc.w    0
gz_box_sy:      dc.w    0
gz_box_sz:      dc.w    0
gz_cx:          dc.w    0
gz_cy:          dc.w    0
gz_cz:          dc.w    0

gz_drag_idx:    dc.w    0
gz_drag_kind:   dc.w    0
gz_drag_mode:   dc.w    0
gz_drag_axis:   dc.w    0
gz_drag_neg:    dc.w    0
gz_drag_vi:     dc.w    0
gz_mx0:         dc.w    0
gz_my0:         dc.w    0
gz_last_mx:     dc.w    0
gz_last_my:     dc.w    0
gz_p0_x:        dc.w    0
gz_p0_y:        dc.w    0
gz_p0_z:        dc.w    0
gz_b0_sx:       dc.w    0
gz_b0_sy:       dc.w    0
gz_ux:          dc.w    0
gz_uy:          dc.w    0
gz_wx:          dc.w    0
gz_wy:          dc.w    0
gz_vx:          dc.w    0
gz_vy:          dc.w    0
gz_ax_x:        dc.w    0
gz_ax_y:        dc.w    0
gz_ax_len2:     dc.l    0
gz_xz_det:      dc.l    0

gz_c_x:         dc.w    0
gz_c_y:         dc.w    0
gz_c_z:         dc.w    0
gz_c_sx:        dc.w    0
gz_c_sy:        dc.w    0
gz_c_sz:        dc.w    0
gz_c_dx:        dc.w    0
gz_c_dy:        dc.w    0
gz_c_dz:        dc.w    0
gz_c_pyr:       dcb.w   4,0
gz_c_verts:     dcb.w   18,0

gz_snap_ptr:    dc.l    0
gz_snap_id:     dc.w    0
gz_snap_type:   dc.w    0
gz_undo_ptr:    dc.l    0
gz_undo_id:     dc.w    0
gz_undo_type:   dc.w    0

gz_drag_snap:   dcb.b   SNAP_SIZE,0
gz_undo_buf:    dcb.b   SNAP_SIZE,0

gz_handles:     dcb.b   16*H_STRIDE,0
gz_prev_ecnt:   dc.w    0
gz_prev_edges:  dcb.w   16*4,0
gz_w_sx:        dcb.w   8,0
gz_w_sy:        dcb.w   8,0
gz_w_cz:        dcb.w   8,0
