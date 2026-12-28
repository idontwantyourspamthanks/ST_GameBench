; ============================================================================
; editor/ed_ui.s — Full Interactive Dungeon Architect Editor (Milestone C2)
; 15x11 parchment tile canvas (x=0..239, y=12..187) + 10-tool sidebar + modals
; Keys: Arrows:Cursor/Pan, Space/Enter:Apply, Backspace:Erase, 1..9,0:Tools,
;       [ / ]:Floor, +:AddFlr, Z:Size, F:File, A:Dest, I:Inspect,
;       V:Validate, S:Save, T:Playtest, Esc:CancelWire/Launcher
; ============================================================================

editor_run:
        clr.w   cursor_drawn
        clr.w   eu_wire_mode
        move.w  #-1,eu_drag_x
        move.w  #-1,eu_drag_y
        move.w  mouse_btn,prev_mbtn
        bsr     eu_ensure_cursor_vis
        tst.b   eu_status_lock
        bne.s   .er_drw
        bsr     eu_build_footer
.er_drw:
        bsr     eu_draw_all
        clr.w   eu_dirty
        bsr     cursor_draw
.e_lp:  bsr     wait_vbl
        tst.w   eu_dirty
        beq.s   .e_k
        clr.w   eu_dirty
        tst.b   eu_status_lock
        bne.s   .e_drw
        bsr     eu_build_footer
.e_drw: bsr     cursor_restore
        bsr     eu_draw_all
        bsr     cursor_draw
.e_k:   bsr     poll_key
        tst.l   d0
        beq.w   .e_m
        move.b  d0,d6                   ; ascii
        swap    d0
        move.b  d0,d5                   ; scancode
        cmpi.b  #'a',d6
        blo.s   .ek_u
        cmpi.b  #'z',d6
        bhi.s   .ek_u
        subi.b  #$20,d6
.ek_u:
        cmpi.b  #$01,d5                 ; Esc (scancode)
        beq.w   .e_esc
        cmpi.b  #$1B,d6                 ; Esc (ascii)
        beq.w   .e_esc
        cmpi.b  #$48,d5                 ; Up
        beq.w   .e_up
        cmpi.b  #$50,d5                 ; Down
        beq.w   .e_dn
        cmpi.b  #$4B,d5                 ; Left
        beq.w   .e_lf
        cmpi.b  #$4D,d5                 ; Right
        beq.w   .e_rt
        cmpi.b  #$1C,d5                 ; Enter -> apply tool
        beq.w   .e_apply
        cmpi.b  #' ',d6                 ; Space -> apply tool
        beq.w   .e_apply
        cmpi.b  #$0E,d5                 ; Backspace -> erase / cancel wire
        beq.w   .e_erase
        cmpi.b  #$08,d6
        beq.w   .e_erase
        ; Tool keys 1..9, 0
        cmpi.b  #'1',d6
        blo.s   .ek_0
        cmpi.b  #'9',d6
        bhi.s   .ek_p
        moveq   #0,d0
        move.b  d6,d0
        subi.b  #'1',d0
        move.w  d0,eu_tool
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        bra.w   .e_m
.ek_0:  cmpi.b  #'0',d6
        bne.s   .ek_p
        move.w  #9,eu_tool
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        bra.w   .e_m
.ek_p:
        cmpi.b  #$1A,d5                 ; [
        beq.w   .e_fl_prev
        cmpi.b  #'[',d6
        beq.w   .e_fl_prev
        cmpi.b  #$1B,d5                 ; ]
        beq.w   .e_fl_next
        cmpi.b  #']',d6
        beq.w   .e_fl_next
        cmpi.b  #'+',d6
        beq.w   .e_add_fl
        cmpi.b  #'=',d6
        beq.w   .e_add_fl
        cmpi.b  #'Z',d6
        beq.w   .e_size
        cmpi.b  #'F',d6
        beq.w   .e_rename
        cmpi.b  #'A',d6
        beq.w   .e_dest
        cmpi.b  #'I',d6
        beq.w   .e_insp
        cmpi.b  #'V',d6
        beq.w   .e_val
        cmpi.b  #'S',d6
        beq.w   .e_save
        cmpi.b  #'T',d6
        beq.w   .e_play
        bra.w   .e_m

.e_esc:
        tst.w   eu_wire_mode
        beq.w   .e_back
        clr.w   eu_wire_mode
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_up:  tst.w   eu_cur_y
        beq.w   .e_m
        subq.w  #1,eu_cur_y
        bsr     eu_ensure_cursor_vis
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_dn:  move.w  eu_lvl,d0
        lea     ed_h,a0
        moveq   #0,d1
        move.b  (a0,d0.w),d1
        subq.w  #1,d1
        cmp.w   eu_cur_y,d1
        ble.w   .e_m
        addq.w  #1,eu_cur_y
        bsr     eu_ensure_cursor_vis
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_lf:  tst.w   eu_cur_x
        beq.w   .e_m
        subq.w  #1,eu_cur_x
        bsr     eu_ensure_cursor_vis
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_rt:  move.w  eu_lvl,d0
        lea     ed_w,a0
        moveq   #0,d1
        move.b  (a0,d0.w),d1
        subq.w  #1,d1
        cmp.w   eu_cur_x,d1
        ble.w   .e_m
        addq.w  #1,eu_cur_x
        bsr     eu_ensure_cursor_vis
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_apply:
        move.w  eu_cur_x,d0
        move.w  eu_cur_y,d1
        bsr     et_apply_tool
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_erase:
        tst.w   eu_wire_mode
        beq.s   .ee_del
        clr.w   eu_wire_mode
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        bra.w   .e_m
.ee_del:
        move.w  eu_lvl,d7
        move.w  eu_cur_x,d0
        move.w  eu_cur_y,d1
        bsr     et_delete_tile_ents
        lea     s_erased(pc),a0
        bsr     et_set_status
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_fl_prev:
        tst.w   eu_lvl
        beq.w   .e_m
        subq.w  #1,eu_lvl
        clr.w   eu_cam_x
        clr.w   eu_cam_y
        bsr     eu_clamp_cursor
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_fl_next:
        move.w  eu_lvl,d0
        addq.w  #1,d0
        cmp.w   ed_n_lvl,d0
        bge.w   .e_m
        move.w  d0,eu_lvl
        clr.w   eu_cam_x
        clr.w   eu_cam_y
        bsr     eu_clamp_cursor
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_add_fl:
        bsr     et_add_floor
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_size:
        bsr     et_cycle_size
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_rename:
        bsr     et_rename_dest
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_dest:
        bsr     et_toggle_dest
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_insp:
        move.w  eu_lvl,d7
        move.w  eu_cur_x,d0
        move.w  eu_cur_y,d1
        bsr     modal_inspect_tile
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_val:
        bsr     dun_validate
        bsr     et_set_status
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_save:
        bsr     eu_save_cur
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_play:
        bsr     eu_save_cur
        tst.l   d0
        bne.s   .ep_er
        move.b  ed_cur_is_a,d0
        addq.b  #1,d0                   ; 1=HD, 2=A:
        lea     ed_cur_name,a2
        bsr     build_cfg_paths
        lea     lnch_dun_p,a0
        lea     lnch_sav_p,a1
        lea     lnch_map_p,a2
        moveq   #0,d0
        moveq   #0,d1
        bsr     write_dmactive_cfg
        tst.l   d0
        bne.s   .ep_er
        move.w  #MODE_LAUNCH_DM,app_mode
        rts
.ep_er: move.w  #1,eu_dirty
        bra.w   .e_m
.e_back:
        bsr     lnch_rescan
        clr.b   lnch_need_a_scan
        move.w  #MODE_LAUNCHER,app_mode
        rts

; ---- Mouse hover, click, drag & sidebar handling ----
.e_m:
        move.w  mouse_x,d2
        move.w  mouse_y,d3
        ; Only update cursor & sync editor tile when the mouse ACTUALLY moves!
        cmp.w   cursor_x,d2
        bne.s   .em_chk_cv
        cmp.w   cursor_y,d3
        beq.s   .em_btn
.em_chk_cv:
        ; Sync editor tile cursor when mouse hovers inside canvas (x=0..239, y=12..187)
        cmpi.w  #240,d2
        bhs.s   .em_cd
        cmpi.w  #12,d3
        blo.s   .em_cd
        cmpi.w  #188,d3
        bhs.s   .em_cd
        move.w  d2,d0
        lsr.w   #4,d0
        add.w   eu_cam_x,d0
        move.w  d3,d1
        subi.w  #12,d1
        lsr.w   #4,d1
        add.w   eu_cam_y,d1
        ; Bounds check against current floor
        move.w  eu_lvl,d4
        lea     ed_w,a0
        moveq   #0,d5
        move.b  (a0,d4.w),d5
        cmp.w   d5,d0
        bhs.s   .em_cd
        lea     ed_h,a0
        moveq   #0,d5
        move.b  (a0,d4.w),d5
        cmp.w   d5,d1
        bhs.s   .em_cd
        cmp.w   eu_cur_x,d0
        bne.s   .em_mv
        cmp.w   eu_cur_y,d1
        beq.s   .em_cd
.em_mv: move.w  d0,eu_cur_x
        move.w  d1,eu_cur_y
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
.em_cd: bsr     cursor_draw
.em_btn:
        move.w  mouse_btn,d0
        move.w  prev_mbtn,d1
        move.w  d0,prev_mbtn
        ; Right button rising edge inside canvas -> cancel wire / erase tile
        btst    #0,d0
        beq.s   .em_l
        btst    #0,d1
        bne.s   .em_l
        cmpi.w  #240,d2
        bhs.s   .em_l
        cmpi.w  #12,d3
        blo.s   .em_l
        cmpi.w  #188,d3
        bhs.s   .em_l
        bra.w   .e_erase
.em_l:
        btst    #1,d0                   ; left button held?
        bne.s   .em_ld
        move.w  #-1,eu_drag_x
        move.w  #-1,eu_drag_y
        bra.w   .e_lp
.em_ld:
        btst    #1,d1                   ; rising edge?
        beq.w   .em_click
        ; Continuous drag paint inside canvas for tools 0 (WALL), 1 (FLOOR), 4 (PIT), 6 (FALSE)
        tst.w   eu_wire_mode
        bne.w   .e_lp
        move.w  eu_tool,d4
        cmpi.w  #0,d4
        beq.s   .em_drg
        cmpi.w  #1,d4
        beq.s   .em_drg
        cmpi.w  #4,d4
        beq.s   .em_drg
        cmpi.w  #6,d4
        beq.s   .em_drg
        bra.w   .e_lp
.em_drg:
        cmpi.w  #240,d2
        bhs.w   .e_lp
        cmpi.w  #12,d3
        blo.w   .e_lp
        cmpi.w  #188,d3
        bhs.w   .e_lp
        move.w  eu_cur_x,d0
        move.w  eu_cur_y,d1
        cmp.w   eu_drag_x,d0
        bne.s   .em_dp
        cmp.w   eu_drag_y,d1
        beq.w   .e_lp
.em_dp: move.w  d0,eu_drag_x
        move.w  d1,eu_drag_y
        bsr     et_apply_tool
        move.w  #1,eu_dirty
        bra.w   .e_lp

.em_click:
        ; Header right ESC button (y=0..11, x=276..319)
        cmpi.w  #12,d3
        bhs.s   .em_ck_s
        cmpi.w  #276,d2
        bhs.w   .e_esc
        bra.w   .e_lp
.em_ck_s:
        ; Canvas click (x=0..239, y=12..187)
        cmpi.w  #240,d2
        bhs.s   .em_sb
        cmpi.w  #188,d3
        bhs.w   .e_lp
        move.w  eu_cur_x,d0
        move.w  eu_cur_y,d1
        move.w  d0,eu_drag_x
        move.w  d1,eu_drag_y
        bsr     et_apply_tool
        move.w  #1,eu_dirty
        bra.w   .e_lp
.em_sb:
        ; Sidebar tool buttons (x=243..316, y=15..144, pitch=13)
        cmpi.w  #15,d3
        blo.w   .e_lp
        cmpi.w  #145,d3
        bhs.s   .em_act
        subi.w  #15,d3
        ext.l   d3
        divu.w  #13,d3
        cmpi.w  #10,d3
        bge.w   .e_lp
        move.w  d3,eu_tool
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        bra.w   .e_lp
.em_act:
        ; 3 compact rows of 3 buttons:
        ;   y=148..159: [V] [S] [T]
        ;   y=161..172: [+] [Z] [F]
        ;   y=174..185: [<] [>] [I]
        cmpi.w  #148,d3
        blo.w   .e_lp
        cmpi.w  #186,d3
        bhs.w   .e_lp
        subi.w  #148,d3
        ext.l   d3
        divu.w  #13,d3                  ; row 0..2
        ; Column: x=243..265 (0), 268..290 (1), 293..317 (2)
        moveq   #0,d4
        cmpi.w  #267,d2
        blo.s   .em_c0
        moveq   #1,d4
        cmpi.w  #292,d2
        blo.s   .em_c0
        moveq   #2,d4
.em_c0:
        tst.w   d3
        bne.s   .em_r1
        tst.w   d4
        beq.w   .e_val
        cmpi.w  #1,d4
        beq.w   .e_save
        bra.w   .e_play
.em_r1: cmpi.w  #1,d3
        bne.s   .em_r2
        tst.w   d4
        beq.w   .e_add_fl
        cmpi.w  #1,d4
        beq.w   .e_size
        bra.w   .e_rename
.em_r2: tst.w   d4
        beq.w   .e_fl_prev
        cmpi.w  #1,d4
        beq.w   .e_fl_next
        bra.w   .e_insp

eu_clamp_cursor:
        move.w  eu_lvl,d0
        lea     ed_w,a0
        moveq   #0,d1
        move.b  (a0,d0.w),d1
        subq.w  #1,d1
        cmp.w   eu_cur_x,d1
        bge.s   .cr_y
        move.w  d1,eu_cur_x
.cr_y:  lea     ed_h,a0
        moveq   #0,d1
        move.b  (a0,d0.w),d1
        subq.w  #1,d1
        cmp.w   eu_cur_y,d1
        bge.s   .cr_r
        move.w  d1,eu_cur_y
.cr_r:  rts

eu_ensure_cursor_vis:
        move.w  eu_cur_x,d0
        cmp.w   eu_cam_x,d0
        bge.s   .ev_xr
        move.w  d0,eu_cam_x
.ev_xr: move.w  eu_cam_x,d1
        addi.w  #14,d1
        cmp.w   d1,d0
        ble.s   .ev_yl
        subi.w  #14,d0
        move.w  d0,eu_cam_x
.ev_yl: move.w  eu_cur_y,d0
        cmp.w   eu_cam_y,d0
        bge.s   .ev_yr
        move.w  d0,eu_cam_y
.ev_yr: move.w  eu_cam_y,d1
        addi.w  #10,d1
        cmp.w   d1,d0
        ble.s   .ev_cl
        subi.w  #10,d0
        move.w  d0,eu_cam_y
.ev_cl:
eu_clamp_cam:
        move.w  eu_lvl,d0
        lea     ed_w,a0
        moveq   #0,d1
        move.b  (a0,d0.w),d1
        subi.w  #15,d1
        bpl.s   .cc_wx
        moveq   #0,d1
.cc_wx: cmp.w   eu_cam_x,d1
        bge.s   .cc_y
        move.w  d1,eu_cam_x
.cc_y:  lea     ed_h,a0
        moveq   #0,d1
        move.b  (a0,d0.w),d1
        subi.w  #11,d1
        bpl.s   .cc_hy
        moveq   #0,d1
.cc_hy: cmp.w   eu_cam_y,d1
        bge.s   .cc_r
        move.w  d1,eu_cam_y
.cc_r:  rts

; ---- Save current dungeon to ed_cur_path ----
eu_save_cur:
        bsr     dun_validate
        tst.w   d0
        bne.w   .es_verr
        lea     ed_io_buf,a0
        bsr     dun_compile_buf
        tst.l   d0
        ble.w   .es_verr
        move.l  d0,d4                   ; length
        bsr     critic_on
        clr.w   -(sp)
        pea     ed_cur_path
        move.w  #$3C,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.s   .es_ferr
        pea     ed_io_buf
        move.l  d4,-(sp)
        move.w  d7,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d3
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)
        trap    #1
        addq.l  #4,sp
        cmp.l   d4,d3
        bne.s   .es_ferr
        moveq   #0,d5
        tst.b   ed_cur_is_a
        beq.s   .es_df
        moveq   #1,d5
.es_df: move.w  d5,-(sp)
        pea     lnch_df_buf
        move.w  #$36,-(sp)
        trap    #1
        addq.l  #8,sp
        bsr     critic_off
        lea     et_tmp_str,a1
        lea     s_eu_saved(pc),a0
        bsr     copy_cstr
        move.l  d4,d0
        bsr     fmt_u32_dec
        lea     et_tmp_str,a0
        bsr     et_set_status
        moveq   #0,d0
        rts
.es_verr:
        bsr     et_set_status
        moveq   #-1,d0
        rts
.es_ferr:
        bsr     critic_off
        lea     s_eu_serr(pc),a0
        bsr     et_set_status
        moveq   #-1,d0
        rts

; ---- Build live context footer "(XX,YY) <TYPE>  <DETAIL>" ----
eu_build_footer:
        movem.l d0-d7/a0-a2,-(sp)
        lea     eu_status,a1
        tst.w   eu_wire_mode
        beq.s   .bf_nor
        cmpi.w  #2,eu_wire_mode
        beq.s   .bf_tel
        lea     s_st_wirdst(pc),a0
        bra.s   .bf_cp
.bf_tel:
        lea     s_st_teldst(pc),a0
.bf_cp: bsr     copy_cstr
        movem.l (sp)+,d0-d7/a0-a2
        rts
.bf_nor:
        move.b  #'(',(a1)+
        move.w  eu_cur_x,d0
        bsr     fmt_u16_2d
        move.b  #',',(a1)+
        move.w  eu_cur_y,d0
        bsr     fmt_u16_2d
        move.b  #')',(a1)+
        move.b  #' ',(a1)+
        move.w  eu_lvl,d7
        move.w  eu_cur_x,d0
        move.w  eu_cur_y,d1
        bsr     et_tile_ptr
        moveq   #0,d0
        move.b  (a0),d0
        lsr.w   #5,d0
        lsl.w   #2,d0
        lea     tile_type_names(pc),a0
        movea.l (a0,d0.w),a0
        bsr     copy_cstr
        ; Append first interesting entity on tile
        move.w  eu_cur_x,d0
        move.w  eu_cur_y,d1
        move.w  dio_ent_hi,d4
        beq.w   .bf_done
        subq.w  #1,d4
        lea     ed_ents,a2
.bf_lp: tst.b   ENT_USED(a2)
        beq.w   .bf_nx
        btst    #0,ENT_FLAGS(a2)
        bne.w   .bf_nx
        cmp.b   ENT_LVL(a2),d7
        bne.w   .bf_nx
        cmp.b   ENT_X(a2),d0
        bne.w   .bf_nx
        cmp.b   ENT_Y(a2),d1
        bne.w   .bf_nx
        move.b  #' ',(a1)+
        move.b  #' ',(a1)+
        cmpi.b  #3,ENT_DB(a2)
        beq.w   .bf_a3
        cmpi.b  #2,ENT_DB(a2)
        beq.s   .bf_a2
        cmpi.b  #1,ENT_DB(a2)
        beq.s   .bf_a1
        moveq   #0,d2
        move.b  ENT_DB(a2),d2
        lsl.w   #2,d2
        lea     db_short_names(pc),a0
        movea.l (a0,d2.w),a0
        bsr     copy_cstr
        bra.w   .bf_done
.bf_a1: lea     s_bf_tel(pc),a0
        bsr     copy_cstr
        move.w  ENT_W2(a2),d2
        andi.w  #31,d2
        move.w  d2,d0
        bsr     fmt_u16_2d
        move.b  #',',(a1)+
        move.w  ENT_W2(a2),d2
        lsr.w   #5,d2
        andi.w  #31,d2
        move.w  d2,d0
        bsr     fmt_u16_2d
        move.b  #')',(a1)+
        bra.w   .bf_done
.bf_a2: lea     s_bf_sgn(pc),a0
        bsr     copy_cstr
        move.w  ENT_TXT_IDX(a2),d2
        cmpi.w  #ED_MAX_TXTS,d2
        bhs.s   .bf_done
        mulu.w  #ED_TXT_SZ,d2
        lea     ed_texts,a0
        adda.l  d2,a0
        moveq   #16,d0
        bsr     copy_cstr_max
        bra.w   .bf_done
.bf_a3: move.w  ENT_W2(a2),d2
        andi.w  #$7F,d2
        cmpi.w  #127,d2
        bne.s   .bf_aw
        lea     s_in_mir(pc),a0
        bsr     copy_cstr
        bra.w   .bf_done
.bf_aw: lea     s_bf_act(pc),a0
        bsr     copy_cstr
        move.w  ENT_W6(a2),d0
        lsr.w   #6,d0
        andi.w  #31,d0
        bsr     fmt_u16_2d
        move.b  #',',(a1)+
        move.w  ENT_W6(a2),d0
        lsr.w   #8,d0
        lsr.w   #3,d0
        andi.w  #31,d0
        bsr     fmt_u16_2d
        move.b  #')',(a1)+
        bra.w   .bf_done
.bf_nx: adda.w  #ED_ENT_SZ,a2
        dbf     d4,.bf_lp
.bf_done:
        clr.b   (a1)
        movem.l (sp)+,d0-d7/a0-a2
        rts

; ============================================================================
; Render Full Editor Screen
; ============================================================================
eu_draw_all:
        moveq   #0,d0
        bsr     gfx_clear

        ; Header bar (y=0..11)
        moveq   #0,d0
        moveq   #0,d1
        move.w  #320,d2
        moveq   #12,d3
        moveq   #2,d4
        bsr     gfx_fill_rect
        lea     eu_hdr_buf,a1
        tst.b   ed_cur_is_a
        beq.s   .hd_hd
        lea     s_tag_a(pc),a0
        bra.s   .hd_tg
.hd_hd: lea     s_tag_hd(pc),a0
.hd_tg: bsr     copy_cstr
        lea     ed_cur_name,a0
        bsr     copy_cstr
        lea     s_eu_flr(pc),a0
        bsr     copy_cstr
        move.w  eu_lvl,d0
        bsr     fmt_u16_2d
        move.b  #'/',(a1)+
        move.w  ed_n_lvl,d0
        bsr     fmt_u16_2d
        move.b  #' ',(a1)+
        move.w  eu_lvl,d1
        lea     ed_w,a0
        moveq   #0,d0
        move.b  (a0,d1.w),d0
        bsr     fmt_u16_2d
        move.b  #'X',(a1)+
        lea     ed_h,a0
        moveq   #0,d0
        move.b  (a0,d1.w),d0
        bsr     fmt_u16_2d
        clr.b   (a1)
        lea     eu_hdr_buf,a0
        moveq   #4,d0
        moveq   #2,d1
        moveq   #15,d2
        bsr     gfx_draw_str
        ; Right ESC badge
        move.w  #278,d0
        moveq   #1,d1
        moveq   #38,d2
        moveq   #10,d3
        moveq   #4,d4
        moveq   #15,d5
        bsr     gfx_draw_box
        lea     s_hdr_esc(pc),a0
        move.w  #288,d0
        moveq   #2,d1
        moveq   #15,d2
        bsr     gfx_draw_str

        ; Sidebar (x=240..319, y=12..187)
        move.w  #240,d0
        moveq   #12,d1
        moveq   #80,d2
        move.w  #176,d3
        moveq   #3,d4
        moveq   #2,d5
        bsr     gfx_draw_box

        ; 10 clickable tool buttons (x=243, w=74, h=12, pitch=13, y0=15)
        moveq   #0,d7
.tb_lp: move.w  d7,d1
        mulu.w  #13,d1
        addi.w  #15,d1
        move.w  #243,d0
        moveq   #74,d2
        moveq   #12,d3
        moveq   #4,d4
        moveq   #2,d5
        cmp.w   eu_tool,d7
        bne.s   .tb_bx
        moveq   #14,d4                  ; gold highlight active tool
        moveq   #15,d5
.tb_bx: bsr     gfx_draw_box
        lea     tool_lbls(pc),a0
        move.w  d7,d0
        lsl.w   #2,d0
        movea.l (a0,d0.w),a0
        move.w  #247,d0
        addq.w  #2,d1
        moveq   #15,d2
        cmp.w   eu_tool,d7
        bne.s   .tb_tx
        moveq   #2,d2                   ; dark ink on gold
.tb_tx: bsr     gfx_draw_str
        addq.w  #1,d7
        cmpi.w  #10,d7
        blt.s   .tb_lp

        ; 3 compact rows of action buttons (y=148, 161, 174)
        moveq   #0,d7
.ab_lp: move.w  d7,d0
        ext.l   d0
        divu.w  #3,d0
        move.w  d0,d1
        mulu.w  #13,d1
        addi.w  #148,d1                 ; y
        swap    d0                      ; col 0..2
        mulu.w  #25,d0
        addi.w  #243,d0                 ; x
        moveq   #23,d2
        moveq   #11,d3
        moveq   #4,d4
        moveq   #2,d5
        bsr     gfx_draw_box
        lea     act_lbls(pc),a0
        move.w  d7,d2
        lsl.w   #2,d2
        movea.l (a0,d2.w),a0
        addq.w  #8,d0
        addq.w  #2,d1
        moveq   #15,d2
        bsr     gfx_draw_str
        addq.w  #1,d7
        cmpi.w  #9,d7
        blt.s   .ab_lp

        ; 15x11 Tile Canvas (x=0..239, y=12..187)
        move.w  eu_lvl,d7
        lea     ed_w,a0
        moveq   #0,d4
        move.b  (a0,d7.w),d4            ; w
        lea     ed_h,a0
        moveq   #0,d5
        move.b  (a0,d7.w),d5            ; h

        moveq   #0,d3                   ; vy = 0..10
.et_y:  moveq   #0,d2                   ; vx = 0..14
.et_x:  move.w  eu_cam_x,d0
        add.w   d2,d0                   ; tx
        move.w  eu_cam_y,d1
        add.w   d3,d1                   ; ty
        cmp.w   d4,d0
        bhs.s   .et_blk
        cmp.w   d5,d1
        bhs.s   .et_blk
        move.w  d7,d6
        lsl.w   #8,d6
        lsl.w   #2,d6
        move.w  d0,-(sp)
        lsl.w   #5,d0
        add.w   d0,d6
        add.w   d1,d6
        move.w  (sp)+,d0
        lea     ed_tiles,a0
        move.b  (a0,d6.w),d6
        bsr     eu_pick_sprite
        bra.s   .et_drw
.et_blk:
        lea     tile_blank,a0
        moveq   #0,d6
.et_drw:
        movem.l d0-d3,-(sp)
        move.w  d2,d0
        lsl.w   #4,d0
        move.w  d3,d1
        lsl.w   #4,d1
        addi.w  #12,d1
        bsr     gfx_blit_tile16
        ; Cyan corner pip on closed false walls ($C0)
        move.b  d6,d2
        andi.b  #$E4,d2
        cmpi.b  #$C0,d2
        bne.s   .et_nfw
        addq.w  #1,d0
        addq.w  #1,d1
        moveq   #4,d2
        moveq   #4,d3
        moveq   #12,d4
        bsr     gfx_fill_rect
.et_nfw:
        movem.l (sp)+,d0-d3
        cmp.w   d4,d0
        bhs.s   .et_nx
        cmp.w   d5,d1
        bhs.s   .et_nx
        bsr     eu_draw_tile_pips
.et_nx: addq.w  #1,d2
        cmpi.w  #15,d2
        blt.w   .et_x
        addq.w  #1,d3
        cmpi.w  #11,d3
        blt.w   .et_y

        ; Visual Wire / Rubber-band Overlay
        bsr     eu_draw_wires

        ; Gold outline cursor on (eu_cur_x, eu_cur_y)
        move.w  eu_cur_x,d0
        sub.w   eu_cam_x,d0
        bmi.s   .eu_ft
        cmpi.w  #15,d0
        bge.s   .eu_ft
        move.w  eu_cur_y,d1
        sub.w   eu_cam_y,d1
        bmi.s   .eu_ft
        cmpi.w  #11,d1
        bge.s   .eu_ft
        lsl.w   #4,d0
        lsl.w   #4,d1
        addi.w  #12,d1
        moveq   #16,d2
        moveq   #16,d3
        moveq   #14,d4
        bsr     gfx_draw_rect_outline

.eu_ft:
        ; Footer bar (y=188..199)
        moveq   #0,d0
        move.w  #188,d1
        move.w  #320,d2
        moveq   #12,d3
        moveq   #2,d4
        bsr     gfx_fill_rect
        lea     eu_status,a0
        moveq   #4,d0
        move.w  #190,d1
        moveq   #15,d2
        bsr     gfx_draw_str
        rts

; ---- Clamp screen coordinate (d0=x, d1=y) into canvas [0..239, 12..187] ----
eu_clamp_cv:
        tst.w   d0
        bpl.s   .cv_x1
        moveq   #0,d0
.cv_x1: cmpi.w  #239,d0
        ble.s   .cv_y0
        move.w  #239,d0
.cv_y0: cmpi.w  #12,d1
        bge.s   .cv_y1
        moveq   #12,d1
.cv_y1: cmpi.w  #187,d1
        ble.s   .cv_ok
        move.w  #187,d1
.cv_ok: rts

; ---- Visual wire overlay (rubber-band or cursor entity targets) ----
eu_draw_wires:
        movem.l d0-d7/a0-a2,-(sp)
        move.w  eu_lvl,d7
        tst.w   eu_wire_mode
        beq.w   .dw_cur
        cmp.w   eu_wire_lvl,d7
        bne.w   .dw_done
        ; Rubber-band line from wire source center -> cursor center
        move.w  eu_wire_x,d0
        sub.w   eu_cam_x,d0
        lsl.w   #4,d0
        addq.w  #8,d0
        move.w  eu_wire_y,d1
        sub.w   eu_cam_y,d1
        lsl.w   #4,d1
        addi.w  #20,d1
        bsr     eu_clamp_cv
        move.w  d0,d4
        move.w  d1,d5
        ; Outline source tile if in view
        move.w  eu_wire_x,d0
        sub.w   eu_cam_x,d0
        bmi.s   .dw_rb
        cmpi.w  #15,d0
        bge.s   .dw_rb
        move.w  eu_wire_y,d1
        sub.w   eu_cam_y,d1
        bmi.s   .dw_rb
        cmpi.w  #11,d1
        bge.s   .dw_rb
        lsl.w   #4,d0
        lsl.w   #4,d1
        addi.w  #12,d1
        moveq   #16,d2
        moveq   #16,d3
        movem.w d4-d5,-(sp)
        moveq   #12,d4
        bsr     gfx_draw_rect_outline
        movem.w (sp)+,d4-d5
.dw_rb:
        move.w  eu_cur_x,d0
        sub.w   eu_cam_x,d0
        lsl.w   #4,d0
        addq.w  #8,d0
        move.w  eu_cur_y,d1
        sub.w   eu_cam_y,d1
        lsl.w   #4,d1
        addi.w  #20,d1
        bsr     eu_clamp_cv
        move.w  d0,d2
        move.w  d1,d3
        move.w  d4,d0
        move.w  d5,d1
        moveq   #12,d4                  ; cyan wire
        bsr     gfx_draw_line
        bra.w   .dw_done

.dw_cur:
        move.w  dio_ent_hi,d6
        beq.w   .dw_done
        subq.w  #1,d6
        lea     ed_ents,a2
.dw_lp: tst.b   ENT_USED(a2)
        beq.w   .dw_nx
        btst    #0,ENT_FLAGS(a2)
        bne.w   .dw_nx
        cmp.b   ENT_LVL(a2),d7
        bne.w   .dw_nx
        moveq   #0,d0
        move.b  ENT_X(a2),d0
        cmp.w   eu_cur_x,d0
        bne.w   .dw_nx
        moveq   #0,d0
        move.b  ENT_Y(a2),d0
        cmp.w   eu_cur_y,d0
        bne.w   .dw_nx
        cmpi.b  #3,ENT_DB(a2)
        beq.s   .dw_a3
        cmpi.b  #1,ENT_DB(a2)
        bne.w   .dw_nx
        ; DB1 teleporter on same level?
        move.w  ENT_W4(a2),d0
        lsr.w   #8,d0
        andi.w  #63,d0
        cmp.w   d7,d0
        bne.w   .dw_nx
        move.w  ENT_W2(a2),d4
        andi.w  #31,d4                  ; tx
        move.w  ENT_W2(a2),d5
        lsr.w   #5,d5
        andi.w  #31,d5                  ; ty
        bra.s   .dw_ln
.dw_a3: move.w  ENT_W2(a2),d0
        andi.w  #$7F,d0
        beq.w   .dw_nx                  ; fountain
        cmpi.w  #6,d0                   ; monster gen
        beq.w   .dw_nx
        cmpi.w  #127,d0                 ; mirror
        beq.w   .dw_nx
        move.w  ENT_W6(a2),d4
        lsr.w   #6,d4
        andi.w  #31,d4                  ; tx
        move.w  ENT_W6(a2),d5
        lsr.w   #8,d5
        lsr.w   #3,d5
        andi.w  #31,d5                  ; ty
.dw_ln:
        ; Draw cyan line from (eu_cur_x, eu_cur_y) center to (d4, d5) center
        movem.w d6,-(sp)
        move.w  eu_cur_x,d0
        sub.w   eu_cam_x,d0
        lsl.w   #4,d0
        addq.w  #8,d0
        move.w  eu_cur_y,d1
        sub.w   eu_cam_y,d1
        lsl.w   #4,d1
        addi.w  #20,d1
        bsr     eu_clamp_cv
        move.w  d0,-(sp)
        move.w  d1,-(sp)
        move.w  d4,d0
        sub.w   eu_cam_x,d0
        lsl.w   #4,d0
        addq.w  #8,d0
        move.w  d5,d1
        sub.w   eu_cam_y,d1
        lsl.w   #4,d1
        addi.w  #20,d1
        bsr     eu_clamp_cv
        move.w  d0,d2
        move.w  d1,d3
        move.w  (sp)+,d1
        move.w  (sp)+,d0
        movem.w d4-d5,-(sp)
        moveq   #12,d4
        bsr     gfx_draw_line
        movem.w (sp)+,d4-d5
        ; Outline target tile in cyan if visible
        move.w  d4,d0
        sub.w   eu_cam_x,d0
        bmi.s   .dw_np
        cmpi.w  #15,d0
        bge.s   .dw_np
        move.w  d5,d1
        sub.w   eu_cam_y,d1
        bmi.s   .dw_np
        cmpi.w  #11,d1
        bge.s   .dw_np
        lsl.w   #4,d0
        lsl.w   #4,d1
        addi.w  #12,d1
        moveq   #16,d2
        moveq   #16,d3
        moveq   #12,d4
        bsr     gfx_draw_rect_outline
.dw_np: movem.w (sp)+,d6
.dw_nx: adda.w  #ED_ENT_SZ,a2
        dbf     d6,.dw_lp
.dw_done:
        movem.l (sp)+,d0-d7/a0-a2
        rts

; d6.b = tile byte -> a0 = sprite ptr (preserves d0!)
eu_pick_sprite:
        move.w  d0,-(sp)
        moveq   #0,d0
        move.b  d6,d0
        lsr.w   #5,d0
        beq.s   .ps_w
        cmpi.w  #1,d0
        beq.s   .ps_f
        cmpi.w  #2,d0
        beq.s   .ps_p
        cmpi.w  #3,d0
        beq.s   .ps_s
        cmpi.w  #4,d0
        beq.s   .ps_d
        cmpi.w  #5,d0
        beq.s   .ps_t
        cmpi.w  #6,d0
        beq.s   .ps_fw
.ps_w:  lea     tile_wall,a0
        bra.s   .ps_ret
.ps_f:  lea     tile_floor,a0
        bra.s   .ps_ret
.ps_p:  btst    #3,d6
        beq.s   .ps_pc
        lea     tile_pit_open,a0
        bra.s   .ps_ret
.ps_pc: lea     tile_pit_closed,a0
        bra.s   .ps_ret
.ps_s:  btst    #2,d6
        beq.s   .ps_sd
        lea     tile_stairs_up,a0
        bra.s   .ps_ret
.ps_sd: lea     tile_stairs_dn,a0
        bra.s   .ps_ret
.ps_d:  move.b  d6,d0
        andi.b  #7,d0
        btst    #3,d6
        beq.s   .ps_dns
        tst.b   d0
        beq.s   .ps_deo
        lea     tile_door_ew_c,a0
        bra.s   .ps_ret
.ps_deo: lea    tile_door_ew_o,a0
        bra.s   .ps_ret
.ps_dns: tst.b  d0
        beq.s   .ps_dno
        lea     tile_door_ns_c,a0
        bra.s   .ps_ret
.ps_dno: lea    tile_door_ns_o,a0
        bra.s   .ps_ret
.ps_t:  lea     tile_tele,a0
        bra.s   .ps_ret
.ps_fw: btst    #2,d6
        beq.s   .ps_w
        lea     tile_false_open,a0
.ps_ret:
        move.w  (sp)+,d0
        rts

; Draw entity indicator pips on tile (d7=lv, d0=tx, d1=ty) at screen (d2*16, 12+d3*16)
eu_draw_tile_pips:
        movem.l d0-d7/a0-a2,-(sp)
        move.w  d2,d6
        lsl.w   #4,d6
        move.w  d3,d5
        lsl.w   #4,d5
        addi.w  #12,d5
        move.w  dio_ent_hi,d4
        beq.w   .dp_start
        subq.w  #1,d4
        lea     ed_ents,a2
.dp_lp: tst.b   ENT_USED(a2)
        beq.w   .dp_n
        btst    #0,ENT_FLAGS(a2)
        bne.w   .dp_n
        cmp.b   ENT_LVL(a2),d7
        bne.w   .dp_n
        cmp.b   ENT_X(a2),d0
        bne.w   .dp_n
        cmp.b   ENT_Y(a2),d1
        bne.w   .dp_n
        movem.l d0-d4,-(sp)
        move.b  ENT_DB(a2),d0
        cmpi.b  #2,d0
        beq.s   .dp_sign
        cmpi.b  #3,d0
        beq.s   .dp_act
        cmpi.b  #4,d0
        beq.s   .dp_mon
        cmpi.b  #5,d0
        bge.s   .dp_loot
        bra.s   .dp_pop
.dp_sign:
        btst    #0,ENT_W2+1(a2)         ; check low byte bit 0 (68000 big-endian!)
        beq.s   .dp_pop
.dp_gold:
        move.w  d6,d0
        addq.w  #5,d0
        move.w  d5,d1
        addq.w  #5,d1
        moveq   #6,d2
        moveq   #6,d3
        moveq   #14,d4
        bsr     gfx_fill_rect
        bra.s   .dp_pop
.dp_act:
        move.w  ENT_W2(a2),d2
        andi.w  #$7F,d2
        cmpi.w  #127,d2
        bne.s   .dp_ac_sw
        move.w  d6,d0
        addq.w  #4,d0
        move.w  d5,d1
        addq.w  #4,d1
        moveq   #8,d2
        moveq   #8,d3
        moveq   #12,d4
        bsr     gfx_fill_rect
        bra.s   .dp_pop
.dp_ac_sw:
        cmpi.w  #3,d2
        bne.s   .dp_gold
        move.w  d6,d0
        move.w  d5,d1
        lea     pad_overlay,a0
        bsr     gfx_blit_masked16
        bra.s   .dp_pop
.dp_mon:
        move.w  d6,d0
        addq.w  #4,d0
        move.w  d5,d1
        addq.w  #4,d1
        moveq   #8,d2
        moveq   #8,d3
        moveq   #13,d4
        bsr     gfx_fill_rect
        bra.s   .dp_pop
.dp_loot:
        move.w  d6,d0
        addq.w  #6,d0
        move.w  d5,d1
        addq.w  #6,d1
        moveq   #4,d2
        moveq   #4,d3
        moveq   #15,d4
        bsr     gfx_fill_rect
.dp_pop:
        movem.l (sp)+,d0-d4
.dp_n:  adda.w  #ED_ENT_SZ,a2
        dbf     d4,.dp_lp
.dp_start:
        tst.w   d7
        bne.s   .dp_done
        cmp.w   ed_start_x,d0
        bne.s   .dp_done
        cmp.w   ed_start_y,d1
        bne.s   .dp_done
        lea     arrow_sprites,a0
        move.w  ed_start_dir,d2
        andi.w  #3,d2
        mulu.w  #160,d2
        adda.w  d2,a0
        move.w  d6,d0
        move.w  d5,d1
        bsr     gfx_blit_masked16
.dp_done:
        movem.l (sp)+,d0-d7/a0-a2
        rts

        section data
        even
s_eu_flr:       dc.b " L",0
s_hdr_esc:      dc.b "ESC",0
s_eu_saved:     dc.b "SAVED BYTES: ",0
s_eu_serr:      dc.b "ERR: SAVE FAILED",0
s_bf_tel:       dc.b "TELE->(",0
s_bf_sgn:       dc.b "SIGN ",0
s_bf_act:       dc.b "ACT->(",0

s_tl0:          dc.b "1 WALL",0
s_tl1:          dc.b "2 FLOOR",0
s_tl2:          dc.b "3 DOOR",0
s_tl3:          dc.b "4 STAIR",0
s_tl4:          dc.b "5 PIT",0
s_tl5:          dc.b "6 TELEP",0
s_tl6:          dc.b "7 FALSE",0
s_tl7:          dc.b "8 START",0
s_tl8:          dc.b "9 WIRE",0
s_tl9:          dc.b "0 OBJ",0
        even
tool_lbls:
        dc.l    s_tl0,s_tl1,s_tl2,s_tl3,s_tl4,s_tl5,s_tl6,s_tl7,s_tl8,s_tl9

s_ac0:          dc.b "V",0
s_ac1:          dc.b "S",0
s_ac2:          dc.b "T",0
s_ac3:          dc.b "+",0
s_ac4:          dc.b "Z",0
s_ac5:          dc.b "F",0
s_ac6:          dc.b "<",0
s_ac7:          dc.b ">",0
s_ac8:          dc.b "I",0
        even
act_lbls:
        dc.l    s_ac0,s_ac1,s_ac2,s_ac3,s_ac4,s_ac5,s_ac6,s_ac7,s_ac8

        section bss
        even
eu_dirty:       ds.w    1
eu_drag_x:      ds.w    1
eu_drag_y:      ds.w    1
eu_hdr_buf:     ds.b    48
        even
