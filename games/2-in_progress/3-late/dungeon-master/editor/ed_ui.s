; ============================================================================
; editor/ed_ui.s — Full Interactive Dungeon Architect Editor (Milestone C2)
; 15x11 parchment tile canvas (x=0..239, y=12..187) + 10-tool sidebar + modals
; Keys: Arrows:Cursor/Pan, Space/Enter:Apply, Backspace:Erase, 1..9,0:Tools,
;       [ / ]:Floor, +:AddFlr, Z:Size, F:File, A:Dest, I:Inspect,
;       V:Validate, S:Save, T:Playtest, Esc:CancelWire/Launcher
; ============================================================================

editor_run:
        clr.w   rc_count
        clr.w   rc_armed
        clr.w   cs_head
        clr.w   cs_past
        clr.w   cs_future
        clr.w   cs_stroke
        clr.w   eu_overview_on
        clr.b   ed_dirty
        clr.b   cs_active
        tst.w   ed_terrain
        beq.s   .ready
        move.w  #4,eu_lvl
        ; Centre the party where the level bounds permit.
        move.w  eu_cur_x,d0
        subq.w  #7,d0
        move.w  d0,eu_cam_x
        move.w  eu_cur_y,d0
        subq.w  #5,d0
        move.w  d0,eu_cam_y
        lea     terrain_help(pc),a0
        bsr     et_set_status
.ready:
        move.w  #-1,eu_hover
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
        cmpi.b  #'C',d6
        beq.w   .copy
        cmpi.b  #'R',d6
        beq.w   .recent
        cmpi.b  #'D',d6
        beq.w   .duplicate
        cmpi.b  #'O',d6
        bne.s   .key
        tst.w   ed_terrain
        bne.s   .key
.toggle_panel:
        not.w   eu_overview_on
        move.w  #1,eu_dirty
        bra.w   .e_m
.key:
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
        tst.w   ed_terrain
        beq.s   .tool_ok
        cmpi.w  #2,d0
        bhs.w   .terrain_locked
.tool_ok:
        clr.w   rc_armed
        move.w  d0,eu_tool
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        bra.w   .e_m
.ek_0:  cmpi.b  #'0',d6
        bne.s   .ek_p
        tst.w   ed_terrain
        bne.w   .terrain_locked
        clr.w   rc_armed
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
        cmpi.b  #'Y',d6
        beq.w   .e_redo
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

.source:
        move.w  #3,rc_armed
        bra.s   .changed
.copy:  clr.w   rc_armed
        bsr     rc_copy
        bra.s   .changed
.recent:
        clr.w   eu_wire_mode
        bsr     rc_drawer
        bra.s   .changed
.duplicate:
        clr.w   eu_wire_mode
        bsr     rc_place
.changed:
        move.w  #1,eu_dirty
        bra.w   .e_lp
.e_esc:
        tst.w   rc_armed
        beq.s   .no_copy
        clr.w   rc_armed
        clr.b   eu_status_lock
        bra.s   .changed
.no_copy:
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
        cmpi.w  #1,rc_armed
        beq.w   .source
        tst.w   rc_armed
        bne.w   .duplicate

        clr.w   cs_stroke
        move.w  eu_cur_x,d0
        move.w  eu_cur_y,d1
        bsr     et_apply_tool
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_erase:
        tst.w   rc_armed
        bne.w   .e_esc
        tst.w   eu_wire_mode
        beq.s   .ee_del
        clr.w   eu_wire_mode
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        bra.w   .e_m
.ee_del:
        tst.w   ed_terrain
        bne.w   .terrain_locked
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
        bsr     eu_ensure_cursor_vis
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
        bsr     eu_ensure_cursor_vis
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_add_fl:
        clr.w   rc_armed
        tst.w   ed_terrain
        bne.w   .terrain_locked
        bsr     et_add_floor
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_redo:
        clr.w   rc_armed
        tst.w   ed_terrain
        beq.w   .e_m
        bsr     cs_redo
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_size:
        clr.w   rc_armed
        tst.w   ed_terrain
        beq.s   .resize
        bsr     cs_undo
        move.w  #1,eu_dirty
        bra.w   .e_m
.resize:
        bsr     et_choose_size
        move.w  #1,eu_dirty
        bra.w   .e_m
.terrain_locked:
        lea     terrain_help(pc),a0
        bsr     et_set_status
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_rename:
        clr.w   rc_armed
        bsr     et_rename_dest
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_dest:
        clr.w   rc_armed
        bsr     et_toggle_dest
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_insp:
        clr.w   rc_armed
        move.w  eu_lvl,d7
        move.w  eu_cur_x,d0
        move.w  eu_cur_y,d1
        bsr     modal_inspect_tile
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_val:
        clr.w   rc_armed
        bsr     dun_validate
        bsr     et_set_status
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_save:
        clr.w   rc_armed
        bsr     eu_save_cur
        move.w  #1,eu_dirty
        bra.w   .e_m
.e_play:
        clr.w   rc_armed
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
        tst.b   ed_dirty
        beq.s   .leave
        lea     exit_title(pc),a0
        lea     exit_actions(pc),a1
        moveq   #3,d0
        bsr     modal_pick_list
        cmpi.w  #2,d0
        beq.s   .leave
        cmpi.w  #1,d0
        bne.s   .stay
        bsr     eu_save_cur
        tst.l   d0
        beq.s   .leave
.stay:  move.w  #1,eu_dirty
        bra.w   .e_lp
.leave:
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
        beq.w   .em_btn
.em_chk_cv:
        cmpi.w  #12,d3
        bhs.s   .body
        moveq   #20,d0
        cmpi.w  #276,d2
        bhs.w   .hover_ready
        moveq   #19,d0
        cmpi.w  #164,d2
        blo.s   .body
        cmpi.w  #213,d2
        blo.s   .hover_ready
        moveq   #-1,d0
        tst.b   ed_dirty
        beq.s   .panel_hover
        cmpi.w  #260,d2
        blo.s   .hover_ready
.panel_hover:
        tst.w   ed_terrain
        bne.s   .hover_ready
        moveq   #21,d0
        bra.s   .hover_ready
.body:  bsr     eu_action_at
        tst.w   d0
        bpl.s   .hover_ready
        cmpi.w  #240,d2
        blo.s   .hover_ready
        cmpi.w  #15,d3
        blo.s   .hover_ready
        cmpi.w  #145,d3
        bhs.w   .hover_ready
        move.w  ed_terrain,d0
        or.w    eu_overview_on,d0
        beq.s   .tool_hover
        cmpi.w  #41,d3
        blo.s   .tool_hover
        moveq   #11,d0
        cmpi.w  #57,d3
        blo.s   .hover_ready
        moveq   #14,d0
        cmpi.w  #73,d3
        bhs.w   .hover_ready
        moveq   #12,d0
        cmpi.w  #280,d2
        blo.s   .hover_ready
        addq.w  #1,d0
        bra.s   .hover_ready
.tool_hover:
        moveq   #0,d0
        move.w  d3,d0
        subi.w  #15,d0
        divu.w  #13,d0
        addi.w  #9,d0                   ; tool hints follow the nine action hints
.hover_ready:
        cmp.w   eu_hover,d0
        beq.s   .hover_same
        move.w  d0,eu_hover
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
.hover_same:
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
        tst.w   rc_armed
        bne.w   .e_esc
        tst.w   ed_terrain
        bne.w   .e_insp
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
        tst.w   eu_drag_x
        bmi.w   .e_lp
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
        clr.w   cs_stroke
        move.w  #-1,eu_drag_x
        ; Header right ESC button (y=0..11, x=276..319)
        cmpi.w  #12,d3
        bhs.s   .em_ck_s
        cmpi.w  #276,d2
        bhs.w   .e_esc
        cmpi.w  #164,d2
        blo.w   .e_lp
        cmpi.w  #213,d2
        blo.w   .recent
        tst.b   ed_dirty
        beq.s   .panel_click
        cmpi.w  #260,d2
        blo.w   .e_lp
.panel_click:
        tst.w   ed_terrain
        beq.w   .toggle_panel
        bra.w   .e_lp
.em_ck_s:
        ; Canvas click (x=0..239, y=12..187)
        cmpi.w  #240,d2
        bhs.w   .em_sb
        cmpi.w  #188,d3
        bhs.w   .e_lp
        tst.w   rc_armed
        beq.s   .normal_click
        ; Blank canvas beyond the edge of a small map is not a destination.
        lsr.w   #4,d2
        add.w   eu_cam_x,d2
        cmp.w   eu_cur_x,d2
        bne.w   .e_lp
        subi.w  #12,d3
        lsr.w   #4,d3
        add.w   eu_cam_y,d3
        cmp.w   eu_cur_y,d3
        bne.w   .e_lp
        cmpi.w  #1,rc_armed
        beq.w   .source
        bra.w   .duplicate
.normal_click:
        move.w  eu_cur_x,d0
        move.w  eu_cur_y,d1
        move.w  d0,eu_drag_x
        move.w  d1,eu_drag_y
        bsr     et_apply_tool
        move.w  #1,eu_dirty
        bra.w   .e_lp
.em_sb:
        tst.w   ed_terrain
        bne.s   .overview
        tst.w   eu_overview_on
        beq.s   .tools
.overview:
        cmpi.w  #41,d3
        blo.s   .tools
        cmpi.w  #145,d3
        bhs.s   .tools
        cmpi.w  #57,d3
        blo.w   .e_insp
        cmpi.w  #73,d3
        bhs.s   .jump
        tst.w   ed_terrain
        beq.s   .hide
        cmpi.w  #280,d2
        bhs.w   .e_redo
        bra.w   .e_size
.hide:  clr.w   eu_overview_on
        move.w  #1,eu_dirty
        bra.w   .e_lp
.jump:  bsr     eu_jump
        bra.w   .e_lp
.tools:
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
        tst.w   ed_terrain
        beq.s   .tool_click
        cmpi.w  #2,d3
        bhs.w   .terrain_locked
.tool_click:
        clr.w   rc_armed
        move.w  d3,eu_tool
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        bra.w   .e_lp
.em_act:
        bsr     eu_action_at
        tst.w   d0
        bmi.w   .e_lp
        tst.w   ed_terrain
        beq.s   .dispatch
        cmpi.w  #3,d0
        beq.s   .pick_canvas
        cmpi.w  #4,d0
        bne.s   .dispatch
        tst.w   rc_count
        beq.w   .recent
        move.w  #2,rc_armed
        bra.s   .arm
.pick_canvas:
        move.w  #1,rc_armed
.arm:   clr.w   eu_wire_mode
        clr.b   eu_status_lock
        bra.w   .changed
.dispatch:
        add.w   d0,d0
        lea     .actions(pc),a0
        move.w  (a0,d0.w),d0
        jmp     (a0,d0.w)
.actions:
        dc.w    .e_val-.actions,.e_save-.actions,.e_play-.actions
        dc.w    .e_add_fl-.actions,.e_size-.actions,.e_rename-.actions
        dc.w    .e_fl_prev-.actions,.e_fl_next-.actions,.e_insp-.actions

; Shared hover/click targets. Include the small gaps between buttons.
; d2/d3 = mouse coordinates, d0 = action index or -1
eu_action_at:
        moveq   #-1,d0
        cmpi.w  #240,d2
        blo.s   .out
        cmpi.w  #148,d3
        blo.s   .out
        cmpi.w  #186,d3
        bhs.s   .out
        moveq   #0,d0
        move.w  d3,d0
        subi.w  #148,d0
        divu.w  #13,d0
        mulu.w  #3,d0
        cmpi.w  #267,d2
        blo.s   .out
        addq.w  #1,d0
        cmpi.w  #292,d2
        blo.s   .out
        addq.w  #1,d0
.out:   rts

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
        ; Never let Rename + S/T bypass the failed-import protection.
        lea     ed_cur_name,a0
        lea     s_csb_protect(pc),a1
        bsr     cstr_eq_ci
        tst.w   d0
        bne.s   .reserved
        lea     s_pris_protect(pc),a1
        bsr     cstr_eq_ci
        tst.w   d0
        beq.s   .check_name
.reserved:
        lea     s_eu_reserved(pc),a0
        bra.w   .es_verr
.check_name:
        moveq   #0,d0
.scan:  cmpi.b  #'.',(a0)+
        beq.s   .ext
        tst.b   -1(a0)
        beq.s   .bad_name
        addq.w  #1,d0
        cmpi.w  #8,d0
        bls.s   .scan
.bad_name:
        lea     s_eu_name(pc),a0
        bra.w   .es_verr
.ext:   tst.w   d0
        beq.s   .bad_name
        lea     s_ext_dun(pc),a1
        subq.l  #1,a0
        bsr     cstr_eq_ci
        tst.w   d0
        beq.s   .bad_name
        bsr     dun_validate
        tst.w   d0
        bne.w   .es_verr
        lea     ed_io_buf,a0
        bsr     dun_compile_buf
        tst.l   d0
        ble.w   .es_verr
        move.l  d0,d4                   ; length
        bsr     eu_publish
        tst.l   d0
        bmi.s   .error
        lea     et_tmp_str,a1
        clr.b   ed_dirty
        clr.b   cs_active
        lea     s_eu_saved(pc),a0
        jsr     copy_cstr
        move.l  d4,d0
        jsr     fmt_u32_dec
        lea     et_tmp_str,a0
        bsr     et_set_status
        moveq   #0,d0
        rts
.error: lea     s_eu_serr(pc),a0
.es_verr:
        bsr     et_set_status
        moveq   #-1,d0
        rts

; Share close-before-rename and backup handling with the campaign copier.
; ed_cur_path, ed_cur_is_a, ed_io_buf and d4 = byte count.
eu_publish:
        moveq   #'B',d0
eu_publish_as:
        move.b  d0,eu_backup_kind
        jsr     critic_on
        ; Write and close a new sibling before touching the original.
        lea     eu_tmp,a1
        moveq   #'T',d5
        bsr     eu_free_name
        tst.l   d0
        bmi.w   .es_ferr
        clr.w   -(sp)
        pea     eu_tmp
        move.w  #$3C,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.w   .es_ferr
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
        tst.l   d0
        bmi.w   .es_drop
        cmp.l   d4,d3
        bne.w   .es_drop
        lea     ed_cur_path,a0
        bsr     eu_probe
        cmpi.l  #-33,d0                 ; EFILNF
        beq.s   .publish
        tst.l   d0
        bmi.w   .es_drop
        lea     eu_bak,a1
        move.b  eu_backup_kind,d5
        bsr     eu_free_name
        tst.l   d0
        bmi.w   .es_drop
        lea     ed_cur_path,a0
        lea     eu_bak,a1
        bsr     eu_rename
        tst.l   d0
        bmi.w   .es_drop
        lea     eu_tmp,a0
        lea     ed_cur_path,a1
        bsr     eu_rename
        tst.l   d0
        bpl.s   .flush
        lea     eu_bak,a0               ; restore previous name on failure
        lea     ed_cur_path,a1
        bsr     eu_rename
        bra.w   .es_ferr                ; retain temp for recovery
.publish:
        lea     eu_tmp,a0
        lea     ed_cur_path,a1
        bsr     eu_rename
        tst.l   d0
        bmi.w   .es_ferr
.flush:
        moveq   #0,d5
        tst.b   ed_cur_is_a
        beq.s   .es_df
        moveq   #1,d5
.es_df: move.w  d5,-(sp)
        pea     lnch_df_buf
        move.w  #$36,-(sp)
        trap    #1
        addq.l  #8,sp
        jsr     critic_off
        moveq   #0,d0
        rts
.es_drop:
        pea     eu_tmp
        move.w  #$41,-(sp)
        trap    #1
        addq.l  #6,sp
.es_ferr:
        jsr     critic_off
        moveq   #-1,d0
        rts

eu_rename:
        pea     (a1)
        pea     (a0)
        clr.w   -(sp)
        move.w  #$56,-(sp)
        trap    #1
        lea     12(sp),sp
        rts

eu_probe:
        clr.w   -(sp)
        pea     (a0)
        move.w  #$3D,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi.s   .out
        move.w  d0,-(sp)
        move.w  #$3E,-(sp)
        trap    #1
        addq.l  #4,sp
.out:   rts

; a1 = destination path, d5.b = T or B. Never reuse occupied names.
eu_free_name:
        movem.l a3-a4,-(sp)
        movea.l a1,a3
        lea     ed_cur_path,a0
.copy:  move.b  (a0)+,(a1)+
        cmpi.b  #'.',-1(a1)
        bne.s   .copy
        move.b  d5,(a1)+
        movea.l a1,a4
        move.b  #'0',(a1)+
        move.b  #'0',(a1)+
        clr.b   (a1)
.next:  movea.l a3,a0
        bsr     eu_probe
        cmpi.l  #-33,d0
        beq.s   .found
        tst.l   d0
        bmi.s   .end
        addq.b  #1,1(a4)
        cmpi.b  #'9',1(a4)
        bls.s   .next
        move.b  #'0',1(a4)
        addq.b  #1,(a4)
        cmpi.b  #'9',(a4)
        bls.s   .next
        moveq   #-1,d0
        bra.s   .end
.found: moveq   #0,d0
.end:   movem.l (sp)+,a3-a4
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
.bf_cp: jsr     copy_cstr
        movem.l (sp)+,d0-d7/a0-a2
        rts
.bf_nor:
        move.b  #'(',(a1)+
        move.w  eu_cur_x,d0
        jsr     fmt_u16_2d
        move.b  #',',(a1)+
        move.w  eu_cur_y,d0
        jsr     fmt_u16_2d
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
        jsr     copy_cstr
        move.l  a1,eu_detail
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
        jsr     copy_cstr
        bra.w   .bf_done
.bf_a1: lea     s_bf_tel(pc),a0
        jsr     copy_cstr
        moveq   #0,d0
        move.b  ENT_W4(a2),d0
        andi.w  #63,d0
        jsr     fmt_u16_2d
        move.b  #' ',(a1)+
        move.b  #'(',(a1)+
        move.w  ENT_W2(a2),d2
        andi.w  #31,d2
        move.w  d2,d0
        jsr     fmt_u16_2d
        move.b  #',',(a1)+
        move.w  ENT_W2(a2),d2
        lsr.w   #5,d2
        andi.w  #31,d2
        move.w  d2,d0
        jsr     fmt_u16_2d
        move.b  #')',(a1)+
        bra.w   .bf_done
.bf_a2: lea     s_bf_sgn(pc),a0
        jsr     copy_cstr
        move.w  ENT_TXT_IDX(a2),d2
        cmpi.w  #ED_MAX_TXTS,d2
        bhs.s   .bf_done
        mulu.w  #ED_TXT_SZ,d2
        lea     ed_texts,a0
        adda.l  d2,a0
        moveq   #16,d0
        jsr     copy_cstr_max
        bra.w   .bf_done
.bf_a3: move.w  ENT_W2(a2),d2
        andi.w  #$7F,d2
        cmpi.w  #127,d2
        bne.s   .bf_aw
        lea     s_in_mir(pc),a0
        jsr     copy_cstr
        bra.w   .bf_done
.bf_aw: lea     s_bf_act(pc),a0
        jsr     copy_cstr
        move.w  ENT_W6(a2),d0
        lsr.w   #6,d0
        andi.w  #31,d0
        jsr     fmt_u16_2d
        move.b  #',',(a1)+
        move.w  ENT_W6(a2),d0
        lsr.w   #8,d0
        lsr.w   #3,d0
        andi.w  #31,d0
        jsr     fmt_u16_2d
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
        clr.l   rc_focus
        clr.l   eu_caption
        moveq   #0,d0
        jsr     gfx_clear

        ; Header bar (y=0..11)
        moveq   #0,d0
        moveq   #0,d1
        move.w  #320,d2
        moveq   #12,d3
        moveq   #2,d4
        jsr     gfx_fill_rect
        lea     eu_hdr_buf,a1
        tst.b   ed_cur_is_a
        beq.s   .hd_hd
        lea     s_tag_a(pc),a0
        bra.s   .hd_tg
.hd_hd: lea     s_tag_hd(pc),a0
.hd_tg: jsr     copy_cstr
        lea     ed_cur_name,a0
        jsr     copy_cstr
        lea     s_eu_flr(pc),a0
        jsr     copy_cstr
        move.w  eu_lvl,d0
        jsr     fmt_u16_2d
        move.b  #'/',(a1)+
        move.w  ed_n_lvl,d0
        jsr     fmt_u16_2d
        move.b  #' ',(a1)+
        tst.w   ed_terrain
        bne.s   .trim
        lea     eu_hdr_buf+21,a0
        cmpa.l  a0,a1
        bls.s   .dimensions
.trim:  subq.l  #1,a1
        bra.s   .hdr_done
.dimensions:
        move.w  eu_lvl,d1
        lea     ed_w,a0
        moveq   #0,d0
        move.b  (a0,d1.w),d0
        jsr     fmt_u16_2d
        move.b  #'X',(a1)+
        lea     ed_h,a0
        moveq   #0,d0
        move.b  (a0,d1.w),d0
        jsr     fmt_u16_2d
.hdr_done:
        clr.b   (a1)
        lea     eu_hdr_buf,a0
        moveq   #4,d0
        moveq   #2,d1
        moveq   #15,d2
        jsr     gfx_draw_str
        tst.b   ed_dirty
        beq.s   .clean
        lea     pending_label(pc),a0
        move.w  #215,d0
        moveq   #2,d1
        moveq   #14,d2
        jsr     gfx_draw_str
        move.w  #260,d0
        moveq   #14,d2
        bra.s   .panel_box
.clean: move.w  #215,d0
        moveq   #59,d2
.panel_box:
        tst.w   ed_terrain
        bne.s   .no_changes
        moveq   #1,d1
        moveq   #10,d3
        moveq   #4,d4
        moveq   #15,d5
        cmpi.w  #21,eu_hover
        bne.s   .panel
        moveq   #14,d5
.panel: jsr     gfx_draw_box
        tst.b   ed_dirty
        beq.s   .long
        lea     .compact(pc),a0
        move.w  #264,d0
        bra.s   .text
.long:  lea     .map_btn(pc),a0
        tst.w   eu_overview_on
        beq.s   .mode
        lea     tg_tools(pc),a0
.mode:  move.w  #222,d0
.text:  moveq   #2,d1
        moveq   #15,d2
        jsr     gfx_draw_str
.no_changes:
        move.w  #164,d0
        moveq   #1,d1
        moveq   #49,d2
        moveq   #10,d3
        moveq   #4,d4
        moveq   #15,d5
        tst.w   rc_count
        beq.s   .rec
        moveq   #11,d4
.rec:   cmpi.w  #19,eu_hover
        bne.s   .recent_box
        moveq   #14,d5
.recent_box:
        jsr     gfx_draw_box
        lea     rc_badge(pc),a0
        tst.w   rc_armed
        beq.s   .wire_badge
        lea     .pick(pc),a0
        cmpi.w  #1,rc_armed
        beq.s   .badge_text
        lea     .place(pc),a0
        bra.s   .badge_text
.wire_badge:
        tst.w   eu_wire_mode
        beq.s   .badge_text
        lea     .target(pc),a0
.badge_text:
        move.w  #165,d0
        moveq   #2,d1
        moveq   #15,d2
        jsr     gfx_draw_str
        ; Right ESC badge
        move.w  #278,d0
        moveq   #1,d1
        moveq   #38,d2
        moveq   #10,d3
        moveq   #4,d4
        moveq   #15,d5
        cmpi.w  #20,eu_hover
        bne.s   .esc_box
        moveq   #14,d5
.esc_box:
        jsr     gfx_draw_box
        lea     s_hdr_esc(pc),a0
        move.w  #288,d0
        moveq   #2,d1
        moveq   #15,d2
        jsr     gfx_draw_str

        moveq   #11,d1
        jsr     gfx_bar_rule
        ; Sidebar (x=240..319, y=12..187)
        move.w  #240,d0
        moveq   #12,d1
        moveq   #80,d2
        move.w  #176,d3
        moveq   #3,d4
        moveq   #2,d5
        jsr     gfx_draw_box

        ; 10 clickable tool buttons (x=243, w=74, h=12, pitch=13, y0=15)
        moveq   #0,d7
.tb_lp:
        move.w  ed_terrain,d0
        or.w    eu_overview_on,d0
        beq.s   .tool
        cmpi.w  #2,d7
        beq.w   .guide
.tool:  move.w  d7,d1
        mulu.w  #13,d1
        addi.w  #15,d1
        move.w  #243,d0
        moveq   #74,d2
        moveq   #12,d3
        moveq   #2,d4                  ; dark ink panel
        moveq   #3,d5
        move.w  eu_hover,d6
        subi.w  #9,d6
        cmp.w   d7,d6
        bne.s   .tool_active
        moveq   #4,d4
        moveq   #14,d5
.tool_active:
        cmp.w   eu_tool,d7
        bne.s   .tb_bx
        tst.w   rc_armed
        bne.s   .tb_bx
        moveq   #14,d4                  ; gold highlight active tool
        moveq   #15,d5
.tb_bx: jsr     gfx_draw_box
        lea     tool_lbls(pc),a0
        move.w  d7,d0
        lsl.w   #2,d0
        movea.l (a0,d0.w),a0
        addq.w  #2,d1
        moveq   #15,d2
        cmp.w   eu_tool,d7
        bne.s   .tb_tx
        tst.w   rc_armed
        bne.s   .tb_tx
        moveq   #2,d2                   ; dark ink on gold
.tb_tx: move.w  #274,d0
        addq.l  #2,a0
        jsr     gfx_draw_str
        ; Shortcuts and tile sample share the button's hit rectangle.
        subq.l  #2,a0
        move.b  (a0),eu_digit
        lea     eu_digit,a0
        move.w  #246,d0
        jsr     gfx_draw_str
        move.w  d7,d0
        mulu.w  #80,d0
        lea     tool_art,a0
        adda.w  d0,a0
        subq.w  #1,d1
        mulu.w  #160,d1
        movea.l ed_screen,a1
        lea     128(a1),a1
        adda.l  d1,a1
        moveq   #9,d0
.sample:
        move.l  (a0)+,(a1)
        move.l  (a0)+,4(a1)
        lea     160(a1),a1
        dbf     d0,.sample
        addq.w  #1,d7
        cmpi.w  #10,d7
        blt.w   .tb_lp
        bra.w   .actions
.guide:
        bsr     eu_overview
        moveq   #0,d7
.drawer:
        move.w  #243,d0
        move.w  d7,d1
        lsl.w   #4,d1
        addi.w  #43,d1
        moveq   #74,d2
        moveq   #14,d3
        moveq   #11,d4
        moveq   #2,d5
        cmpi.w  #11,eu_hover
        bne.s   .drawer_label
        moveq   #14,d5
.drawer_label:
        lea     tg_objects(pc),a0
        tst.w   d7
        beq.s   .btn
        moveq   #4,d4
        moveq   #2,d5
        cmpi.w  #12,eu_hover
        blo.s   .second
        cmpi.w  #13,eu_hover
        bhi.s   .second
        moveq   #14,d5
.second:
        lea     tg_tools(pc),a0
        tst.w   ed_terrain
        beq.s   .btn
        lea     tg_undo(pc),a0
        move.w  cs_past,d6
        moveq   #12,d2
        bsr     eu_history_button
        addi.w  #37,d0
        lea     tg_redo(pc),a0
        move.w  cs_future,d6
        moveq   #13,d2
        bsr     eu_history_button
        bra.s   .drawer_next
.btn:   jsr     gfx_draw_box
        addq.w  #4,d0
        addq.w  #3,d1
        moveq   #15,d2
        jsr     gfx_draw_str
.drawer_next:
        addq.w  #1,d7
        cmpi.w  #2,d7
        blo.w   .drawer
.actions:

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
        cmpi.w  #3,d7
        bhs.s   .ab_hover
        moveq   #11,d4                  ; group Validate / Save / Test
.ab_hover:
        cmp.w   eu_hover,d7
        bne.s   .ab_box
        moveq   #14,d5
.ab_box:
        jsr     gfx_draw_box
        cmpi.w  #3,d7
        bhs.s   .text_action
        bsr     eu_action_icon
        bra.s   .next_action
.text_action:
        lea     act_lbls(pc),a0
        tst.w   ed_terrain
        beq.s   .label
        lea     cs_actions(pc),a0
.label: move.w  d7,d2
        lsl.w   #2,d2
        movea.l (a0,d2.w),a0
        addq.w  #3,d0
        addq.w  #2,d1
        moveq   #15,d2
        jsr     gfx_draw_str
.next_action:
        addq.w  #1,d7
        cmpi.w  #9,d7
        blt.w   .ab_lp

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
        movem.l d0-d4,-(sp)             ; pip colour must not replace map width
        move.w  d2,d0
        lsl.w   #4,d0
        move.w  d3,d1
        lsl.w   #4,d1
        addi.w  #12,d1
        jsr     gfx_blit_tile16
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
        jsr     gfx_fill_rect
.et_nfw:
        movem.l (sp)+,d0-d4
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

        ; Resolve the mouse source after this frame has selected its sprite.
        cmpi.w  #3,rc_armed
        bne.s   .wires
        bsr     rc_copy
.wires:
        ; Visual Wire / Rubber-band Overlay
        bsr     eu_draw_wires

        ; Gold outline cursor on (eu_cur_x, eu_cur_y)
        move.w  eu_cur_x,d0
        sub.w   eu_cam_x,d0
        bmi.w   .eu_ft
        cmpi.w  #15,d0
        bge.w   .eu_ft
        move.w  eu_cur_y,d1
        sub.w   eu_cam_y,d1
        bmi.w   .eu_ft
        cmpi.w  #11,d1
        bge.w   .eu_ft
        lsl.w   #4,d0
        lsl.w   #4,d1
        addi.w  #12,d1
        moveq   #16,d2
        moveq   #16,d3
        moveq   #14,d4
        tst.w   rc_armed
        bne.s   .destination
        tst.w   eu_wire_mode
        beq.s   .outline
.destination:
        moveq   #12,d4                  ; cyan when targeting
.outline:
        jsr     gfx_draw_rect_outline
        ; Keep a dark inner edge visible on pale floors.
        addq.w  #1,d0
        addq.w  #1,d1
        moveq   #14,d2
        moveq   #14,d3
        moveq   #2,d4
        jsr     gfx_draw_rect_outline

.eu_ft:
        clr.l   eu_detail
        ; Footer bar (y=188..199)
        moveq   #0,d0
        move.w  #188,d1
        move.w  #320,d2
        moveq   #12,d3
        moveq   #2,d4
        jsr     gfx_fill_rect
        jsr     gfx_bar_rule
        tst.w   rc_armed
        beq.s   .ordinary
        bsr     rc_prompt
        bra.w   .footer
.ordinary:
        lea     eu_status,a0
        tst.b   eu_status_lock
        bne.w   .footer
        move.w  eu_hover,d0
        bmi.w   .footer
        lea     .panel_help(pc),a0
        cmpi.w  #21,d0
        beq.w   .footer
        lea     .recent_help(pc),a0
        cmpi.w  #19,d0
        beq.w   .footer
        lea     .exit_help(pc),a0
        cmpi.w  #20,d0
        beq.w   .footer
        tst.w   ed_terrain
        bne.s   .cs_hint
        tst.w   eu_overview_on
        beq.s   .standard_hint
        cmpi.w  #11,d0
        bhs.w   .overview_hint
        bra.s   .standard_hint
.cs_hint:
        cmpi.w  #11,d0
        bhs.w   .overview_hint
        lea     cs_copy_hint(pc),a0
        cmpi.w  #3,d0
        beq.s   .footer
        lea     cs_dup_hint(pc),a0
        cmpi.w  #4,d0
        beq.s   .footer
        bra.s   .standard_hint
.overview_hint:
        lea     tg_map(pc),a0
        cmpi.w  #73,mouse_y
        bhs.s   .footer
        lea     tg_regular(pc),a0
        tst.w   ed_terrain
        beq.s   .footer
        lea     tg_objects_help(pc),a0
        cmpi.w  #11,d0
        beq.s   .footer
        lea     tg_undo_help(pc),a0
        cmpi.w  #12,d0
        beq.s   .footer
        lea     tg_redo_help(pc),a0
        bra.s   .footer
.standard_hint:
        lsl.w   #2,d0
        lea     act_help(pc),a0
        movea.l (a0,d0.w),a0
.footer:
        moveq   #4,d0
        move.w  #190,d1
        moveq   #15,d2
        jsr     gfx_draw_str
        ; Highlight exactly the displayed object name, leaving stack,
        ; attributes and keyboard help in the normal parchment ink.
        cmpa.l  #eu_status,a0
        bne.s   .end
        tst.l   eu_caption
        beq.s   .end
        movea.l eu_caption,a0
        movea.l eu_caption_end,a1
        move.b  (a1),d3
        clr.b   (a1)
        move.l  a0,d0
        subi.l  #eu_status,d0
        mulu.w  #6,d0
        addq.w  #4,d0
        moveq   #14,d2
        jsr     gfx_draw_str
        move.b  d3,(a1)
.end:   rts

.compact: dc.b "O",0
.map_btn: dc.b "O MAP",0
.panel_help: dc.b "O  SWITCH BETWEEN TOOLS AND FLOOR OVERVIEW",0
.pick: dc.b "R   PICK",0
.place: dc.b "R  PLACE",0
.target: dc.b "R TARGET",0
.recent_help: dc.b "R  REUSE AN OBJECT OR PICK ONE FROM THE MAP",0
.exit_help: dc.b "ESC  LEAVE EDITOR   UNSAVED CHANGES ARE CONFIRMED",0
        even

; Gold check, disk and play triangle beside their actual shortcuts.
eu_action_icon:
        lea     .glyphs(pc),a0
        move.w  d7,d3
        mulu.w  #9,d3
        adda.w  d3,a0
        addq.w  #3,d0
        addq.w  #2,d1
        moveq   #14,d2
        moveq   #6,d3
.row:   move.b  (a0)+,d4
        moveq   #6,d5
.bit:   add.b   d4,d4
        bcc.s   .skip
        jsr     gfx_put_pixel
.skip:  addq.w  #1,d0
        dbf     d5,.bit
        subq.w  #7,d0
        addq.w  #1,d1
        dbf     d3,.row
        subq.w  #7,d1
        addi.w  #11,d0
        moveq   #15,d2
        jmp     gfx_draw_str
.glyphs:
        dc.b $00,$02,$06,$8c,$d8,$70,$20,"V",0
        dc.b $fa,$aa,$ba,$82,$ba,$ba,$fe,"S",0
        dc.b $80,$e0,$f8,$fe,$f8,$e0,$80,"T",0
        even

; d2 hover index, d6 available steps. Show counts in a separate ink well.
eu_history_button:
        movem.l d0-d5/a0,-(sp)
        moveq   #2,d5
        cmp.w   eu_hover,d2
        bne.s   .draw
        moveq   #14,d5
.draw:  moveq   #37,d2
        moveq   #3,d4
        tst.w   d6
        beq.s   .empty
        moveq   #4,d4
.empty: jsr     gfx_draw_box
        addq.w  #2,d0
        addq.w  #3,d1
        moveq   #5,d2
        tst.w   d6
        beq.s   .name
        moveq   #15,d2
.name:  jsr     gfx_draw_str
        addi.w  #25,d0
        subq.w  #1,d1
        moveq   #9,d2
        moveq   #10,d3
        moveq   #2,d4
        jsr     gfx_fill_rect
        addq.w  #2,d0
        addq.w  #1,d1
        lea     eu_digit,a0
        moveq   #14,d2
        tst.w   d6
        bne.s   .count
        moveq   #4,d2
.count: addi.b  #'0',d6
        move.b  d6,(a0)
        jsr     gfx_draw_str
        movem.l (sp)+,d0-d5/a0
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
        jsr     gfx_draw_rect_outline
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
        jsr     gfx_draw_line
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
        jsr     gfx_draw_line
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
        jsr     gfx_draw_rect_outline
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

; Draw one representative object and mark stacks on tile (d7=lv, d0=tx, d1=ty) at screen (d2*16, 12+d3*16)
eu_draw_tile_pips:
        movem.l d0-d7/a0-a3,-(sp)
        suba.l  a3,a3                   ; representative top-level record
        clr.w   -(sp)                   ; visible object count
        move.w  d2,d6
        lsl.w   #4,d6
        move.w  d3,d5
        lsl.w   #4,d5
        addi.w  #12,d5
        lea     ed_ents,a2
        tst.w   ed_terrain
        beq.s   .all_ents
        ; Tile chains were indexed once at import. Do not scan 2,091
        ; entities for each of 165 visible tiles on every mouse move.
        move.w  d7,d4
        mulu.w  #1024,d4
        move.w  d0,d2
        lsl.w   #5,d2
        add.w   d2,d4
        add.w   d1,d4
        mulu.w  #4,d4
        lea     ed_pip_range,a0
        adda.l  d4,a0
        move.w  (a0)+,d2
        mulu.w  #ED_ENT_SZ,d2
        adda.l  d2,a2
        move.w  (a0),d4
        bra.s   .count
.all_ents:
        move.w  dio_ent_hi,d4
.count: tst.w   d4
        beq.w   .objects
        subq.w  #1,d4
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
        blo.w   .dp_pop
        cmpi.b  #10,d0
        bhi.w   .dp_pop
        ; Monsters outrank chests, then use the first loose item.
        ; Never draw a possession on top of its owner.
        addq.w  #1,20(sp)
        cmpa.l  #0,a3
        beq.s   .take
        cmpi.b  #4,ENT_DB(a3)
        beq.w   .dp_pop
        cmpi.b  #4,d0
        beq.s   .take
        cmpi.b  #9,d0
        bne.w   .dp_pop
.take:  movea.l a2,a3
        bra.w   .dp_pop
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
        jsr     gfx_fill_rect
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
        jsr     gfx_fill_rect
        bra.s   .dp_pop
.dp_ac_sw:
        cmpi.w  #3,d2
        bne.s   .dp_gold
        move.w  d6,d0
        move.w  d5,d1
        lea     pad_overlay,a0
        jsr     gfx_blit_masked16
.dp_pop:
        movem.l (sp)+,d0-d4
.dp_n:  adda.w  #ED_ENT_SZ,a2
        dbf     d4,.dp_lp
.objects:
        move.w  (sp)+,d4
        beq.s   .dp_start
        movem.l d0-d1,-(sp)
        cmp.w   eu_cur_x,d0
        bne.s   .draw_object
        cmp.w   eu_cur_y,d1
        bne.s   .draw_object
        move.l  a3,rc_focus
        tst.l   eu_detail
        beq.s   .draw_object
        bsr     eu_describe
.draw_object:
        bsr     eu_mini
        cmpi.w  #2,d4
        blo.s   .single
        ; Double corner tabs distinguish a stack from a single object.
        move.w  d6,d0
        addi.w  #9,d0
        move.w  d5,d1
        addi.w  #9,d1
        moveq   #6,d2
        moveq   #6,d3
        moveq   #8,d4
        jsr     gfx_fill_rect
        addq.w  #1,d0
        addq.w  #1,d1
        moveq   #4,d2
        moveq   #1,d3
        moveq   #14,d4
        jsr     gfx_fill_rect
        addq.w  #2,d1
        jsr     gfx_fill_rect
.single:
        movem.l (sp)+,d0-d1
.dp_start:
        tst.w   ed_terrain
        beq.s   .regular_start
        cmpi.w  #4,d7
        bra.s   .level_check
.regular_start:
        tst.w   d7
.level_check:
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
        jsr     gfx_blit_masked16
.dp_done:
        movem.l (sp)+,d0-d7/a0-a3
        rts


; Use the canvas winner, including on tiles with a hidden actuator.
; eu_detail is armed by the normal footer builder for one repaint only.
eu_describe:
        movem.l d0-d7/a0-a3,-(sp)
        bsr     eu_object_name
        movea.l eu_detail,a1
        move.b  #' ',(a1)+
        move.b  #' ',(a1)+
        move.l  a1,eu_caption
        jsr     copy_cstr
        move.l  a1,eu_caption_end
        subq.w  #1,d4
        beq.s   .hint
        move.b  #' ',(a1)+
        move.b  #'+',(a1)+
        moveq   #0,d0
        move.w  d4,d0
        jsr     fmt_u32_dec
.hint:
        ; Leave room for the inspection shortcut on long names and stacks.
        lea     eu_status+31,a0
        cmpa.l  a0,a1
        bhi.s   .short
        moveq   #0,d0
        move.w  ENT_W2(a3),d0
        lea     .hp(pc),a0
        cmpi.b  #4,ENT_DB(a3)
        bne.s   .weapon
        move.w  ENT_W6(a3),d0
        bra.s   .value
.weapon:
        cmpi.b  #5,ENT_DB(a3)
        bne.s   .potion
        lsr.w   #8,d0
        lsr.w   #2,d0
        andi.w  #15,d0
        beq.s   .side
        lea     .charges(pc),a0
        bra.s   .value
.potion:
        cmpi.b  #8,ENT_DB(a3)
        bne.s   .side
        andi.w  #255,d0
        lea     .power(pc),a0
.value: move.l  d0,-(sp)
        jsr     copy_cstr
        move.l  (sp)+,d0
        jsr     fmt_u32_dec
        bra.s   .short
.side:  lea     .face(pc),a0
        moveq   #0,d0
        move.b  ENT_SIDE(a3),d0
        andi.w  #3,d0
        lsl.w   #3,d0
        adda.w  d0,a0
        jsr     copy_cstr
.short: lea     eu_inspect_hint(pc),a0
        jsr     copy_cstr
.out:   movem.l (sp)+,d0-d7/a0-a3
        rts
.hp: dc.b " HP1 ",0
.charges: dc.b " CHG ",0
.power: dc.b " PWR ",0
.face: dc.b " NORTH",0,0," EAST",0,0,0," SOUTH",0,0," WEST",0,0,0
        even
; a3 = DB4..10 record -> a0 = shared label for the footer and inspector.
eu_object_name:
        moveq   #0,d2
        move.b  ENT_DB(a3),d2
        move.w  d2,d7
        lea     .scroll(pc),a0
        cmpi.w  #7,d7
        beq.s   .ok
        lea     .chest(pc),a0
        cmpi.w  #9,d7
        beq.s   .ok
        bsr     pal_group
        move.w  d0,d3
        bsr     eu_type
        cmp.w   d3,d0
        blo.s   .card
        lea     .unknown(pc),a0
        rts
.card:
        bsr     pal_card
.ok:    rts
.unknown: dc.b "UNKNOWN",0
.scroll: dc.b "SCROLL",0
.chest: dc.b "CHEST",0
eu_inspect_hint: dc.b "  I INSPECT",0
        even

; a3 = entity, d2 = database -> d0 = card/miniature index
eu_type:
        moveq   #0,d0
        cmpi.w  #4,d2
        bne.s   .gear
        move.b  ENT_W4(a3),d0
        bra.s   .done
.gear:  cmpi.w  #9,d2
        beq.s   .done
        move.w  ENT_W2(a3),d0
        cmpi.w  #7,d2
        bne.s   .item
        lsr.w   #8,d0
        lsr.w   #2,d0
        andi.w  #1,d0
        eori.w  #1,d0                   ; open graphic 30 precedes closed 31
        bra.s   .done
.item:  cmpi.w  #8,d2
        bne.s   .mask
        lsr.w   #8,d0
.mask:  andi.w  #127,d0
.done:  rts

; a3 = chosen entity, d6/d5 = pixel origin. Preserve d4 (stack size).
eu_mini:
        lea     mini_list0,a0
        tst.w   ed_terrain
        beq.s   .bank
        lea     mini_list1,a0
.bank:  moveq   #0,d2
        move.b  ENT_DB(a3),d2
        move.w  d2,d3
        subq.w  #4,d3
        lsl.w   #2,d3
        movea.l (a0,d3.w),a0
        bsr     eu_type
.lookup:
        cmp.w   (a0)+,d0
        bhs.s   .fallback
        add.w   d0,d0
        move.w  (a0,d0.w),d0
        bmi.s   .fallback
        mulu.w  #160,d0
        lea     mini_art,a0
        adda.l  d0,a0
        move.w  d6,d0
        move.w  d5,d1
        jmp     gfx_blit_masked16
.fallback:
        ; Unknown imported IDs and blank potion icons remain visible.
        move.w  d6,d0
        addq.w  #6,d0
        move.w  d5,d1
        addq.w  #6,d1
        moveq   #4,d3
        move.l  d4,-(sp)
        moveq   #15,d4
        cmpi.w  #4,d2
        bne.s   .pip
        moveq   #13,d4
.pip:   moveq   #4,d2
        jsr     gfx_fill_rect
        move.l  (sp)+,d4
        rts

        section data
        even
s_eu_flr:       dc.b " L",0
        even
exit_actions:   dc.l exit_stay,exit_save,exit_drop
exit_title:     dc.b "UNSAVED CHANGES",0
exit_stay:      dc.b "C  CONTINUE EDITING",0
exit_save:      dc.b "S  SAVE AND EXIT",0
exit_drop:      dc.b "D  DISCARD AND EXIT",0
        even
tg_objects: dc.b "I OBJECTS",0
tg_undo: dc.b "UNDO",0
tg_redo: dc.b "REDO",0
tg_tools: dc.b "O TOOLS",0
tg_map: dc.b "JUMP   GREEN MONSTER  GOLD ITEM  BLUE PORTAL",0
tg_regular: dc.b "I INSPECT   O RESTORES TOOLS",0
tg_objects_help: dc.b "I  INSPECT OR EDIT OBJECTS ON THE SELECTED TILE",0
tg_undo_help: dc.b "Z  UNDO THE LAST EDIT   NUMBER SHOWS STEPS LEFT",0
tg_redo_help: dc.b "Y  REDO AN EDIT   NUMBER SHOWS STEPS LEFT",0
terrain_help:   dc.b "CSB  1 WALL  2 FLOOR  I OBJECTS  F NAME YOUR COPY",0
rc_badge: dc.b "R RECENT",0
terrain_lock:   dc.b "PROTECTED TILE  PICK A PLAIN WALL OR FLOOR",0
pending_label:  dc.b "UNSAVED",0
s_hdr_esc:      dc.b "ESC",0
s_csb_protect:  dc.b "CSB.DUN",0
s_pris_protect: dc.b "CSBPRIS.DUN",0
s_eu_reserved:  dc.b "PROTECTED CAMPAIGN - F TO RENAME",0
s_eu_name:      dc.b "F TO RENAME - USE 1-8 CHARS AND .DUN",0
s_eu_saved:     dc.b "SAVED BYTES: ",0
s_eu_serr:      dc.b "ERR: SAVE FAILED",0
s_bf_tel:       dc.b "TELE->L",0
s_bf_sgn:       dc.b "SIGN ",0
s_bf_act:       dc.b "ACT->(",0

s_tl0:          dc.b "1 WALL",0
s_tl1:          dc.b "2 FLOOR",0
s_tl2:          dc.b "3 DOOR",0
s_tl3:          dc.b "4 STAIRS",0
s_tl4:          dc.b "5 PIT",0
s_tl5:          dc.b "6 TELE",0
s_tl6:          dc.b "7 FALSE",0
s_tl7:          dc.b "8 START",0
s_tl8:          dc.b "9 WIRE",0
s_tl9:          dc.b "0 OBJECT",0
        even
tool_lbls:
        dc.l    s_tl0,s_tl1,s_tl2,s_tl3,s_tl4,s_tl5,s_tl6,s_tl7,s_tl8,s_tl9

s_ac0:          dc.b "VAL",0
s_ac1:          dc.b "SAV",0
s_ac2:          dc.b "TST",0
s_ac3:          dc.b "+FL",0
s_ac4:          dc.b "SIZ",0
s_ac5:          dc.b "FIL",0
s_ac6:          dc.b "<FL",0
s_ac7:          dc.b "FL>",0
s_ac8:          dc.b "INF",0
        even
act_lbls:
        dc.l    s_ac0,s_ac1,s_ac2,s_ac3,s_ac4,s_ac5,s_ac6,s_ac7,s_ac8

cs_actions:
        dc.l    s_ac0,s_ac1,s_ac2,cs_copy_label,cs_dup_label,s_ac5,s_ac6,s_ac7,s_ac8
cs_copy_label: dc.b "CPY",0
cs_dup_label: dc.b "DUP",0
cs_copy_hint: dc.b "PICK AN OBJECT FROM THE CANVAS TO COPY",0
cs_dup_hint: dc.b "PICK A DESTINATION FOR THE MOST RECENT OBJECT",0
        even
act_help:
        dc.l    h_val,h_save,h_test,h_add,h_size,h_file,h_prev,h_next,h_info
        dc.l    h_wall,h_floor,h_door,h_stairs,h_pit,h_tele,h_fake,h_start,h_wire,h_obj
h_wall:   dc.b "1  DRAG TO PAINT WALLS",0
h_floor:  dc.b "2  DRAG TO CARVE A PASSAGE",0
h_door:   dc.b "3  CHOOSE DOOR STYLE AND ORIENTATION",0
h_stairs: dc.b "4  LINK STAIRS TO THE FLOOR BELOW",0
h_pit:    dc.b "5  CHOOSE AN OPEN, CLOSED OR INVISIBLE PIT",0
h_tele:   dc.b "6  PICK TELEPORTER, THEN DESTINATION",0
h_fake:   dc.b "7  PLACE A FALSE WALL",0
h_start:  dc.b "8  SET OR ROTATE THE START ON FLOOR 0",0
h_wire:   dc.b "9  SELECT A TRIGGER, THEN ITS TARGET",0
h_obj:    dc.b "0  PLACE AN OBJECT ON THE SELECTED TILE",0
h_val:  dc.b "V  CHECK DUNGEON FOR ERRORS",0
h_save: dc.b "S  SAVE DUNGEON AND BACK UP EXISTING FILE",0
h_test: dc.b "T  SAVE DUNGEON AND START PLAYTEST",0
h_add:  dc.b "+  ADD A NEW FLOOR",0
h_size: dc.b "Z  CHOOSE FLOOR SIZE  16 / 24 / 32",0
h_file: dc.b "F  CHANGE SAVE FILENAME",0
h_prev: dc.b "[  PREVIOUS FLOOR",0
h_next: dc.b "]  NEXT FLOOR",0
h_info: dc.b "I  INSPECT SELECTED TILE",0

        section bss
        even
eu_backup_kind: ds.w 1
eu_tmp:         ds.b    64
eu_bak:         ds.b    64
eu_hover:       ds.w    1
eu_dirty:       ds.w    1
eu_drag_x:      ds.w    1
eu_drag_y:      ds.w    1
eu_hdr_buf:     ds.b    48
        even

        section bss
        even
eu_overview_on: ds.w 1

        section bss
        even
eu_digit: ds.b 2
eu_caption: ds.l 1
eu_caption_end: ds.l 1
eu_detail: ds.l 1
