; ============================================================================
; editor/ed_tools.s — Full Interactive Editor Tools, Modals & Presets (C2)
; Pure 68000 (STfm / STE / MegaSTE / TT030 / Falcon 030)
; Tools (eu_tool 0..9):
;   0:1 WALL   1:2 FLOOR  2:3 DOOR   3:4 STAIR  4:5 PIT
;   5:6 TELEP  6:7 FALSE  7:8 START  8:9 WIRE   9:0 OBJ
; ============================================================================

; ---- Shared helper: get tile ptr for (d7.w=lv, d0.w=tx, d1.w=ty) -> a0 ----
et_tile_ptr:
        move.w  d0,-(sp)
        move.w  d1,-(sp)
        move.w  d7,d0
        lsl.w   #8,d0
        lsl.w   #2,d0
        move.w  2(sp),d1
        lsl.w   #5,d1
        add.w   d1,d0
        add.w   (sp),d0
        lea     ed_tiles,a0
        adda.w  d0,a0
        move.w  (sp)+,d1
        move.w  (sp)+,d0
        rts

; ---- Helper: is tile (d7=lv, d0=tx, d1=ty) walkable/open? -> Z=0 if open ----
et_is_open:
        movem.l d0-d2/a0,-(sp)
        lea     ed_w,a0
        moveq   #0,d2
        move.b  (a0,d7.w),d2
        cmp.w   d2,d0
        bhs.s   .io_no
        lea     ed_h,a0
        moveq   #0,d2
        move.b  (a0,d7.w),d2
        cmp.w   d2,d1
        bhs.s   .io_no
        bsr     et_tile_ptr
        move.b  (a0),d2
        lsr.b   #5,d2
        beq.s   .io_no                  ; TILE_WALL
        cmpi.b  #6,d2                   ; TILE_FALSE closed?
        bne.s   .io_yes
        btst    #2,(a0)
        beq.s   .io_no
.io_yes:
        moveq   #1,d2
        movem.l (sp)+,d0-d2/a0
        rts
.io_no: moveq   #0,d2
        movem.l (sp)+,d0-d2/a0
        rts

; ---- Auto wall face (d7=lv, d0=tx, d1=ty) -> d0.w = 0(N),1(E),2(S),3(W) ----
et_auto_wall_face:
        movem.l d1-d3,-(sp)
        move.w  d0,d2
        move.w  d1,d3
        ; Try N (0,-1)
        move.w  d2,d0
        move.w  d3,d1
        subq.w  #1,d1
        bsr     et_is_open
        bne.s   .aw_n
        ; Try E (1,0)
        move.w  d2,d0
        addq.w  #1,d0
        move.w  d3,d1
        bsr     et_is_open
        bne.s   .aw_e
        ; Try S (0,1)
        move.w  d2,d0
        move.w  d3,d1
        addq.w  #1,d1
        bsr     et_is_open
        bne.s   .aw_s
        ; Try W (-1,0)
        move.w  d2,d0
        subq.w  #1,d0
        move.w  d3,d1
        bsr     et_is_open
        bne.s   .aw_w
.aw_s:  moveq   #2,d0
        movem.l (sp)+,d1-d3
        rts
.aw_n:  moveq   #0,d0
        movem.l (sp)+,d1-d3
        rts
.aw_e:  moveq   #1,d0
        movem.l (sp)+,d1-d3
        rts
.aw_w:  moveq   #3,d0
        movem.l (sp)+,d1-d3
        rts

et_alloc_ent:
        bsr     alloc_ent
        tst.w   d0
        bmi.s   .failed
        st      ed_dirty
.failed:
        rts

; Delete entities at d7=level, d0=x, d1=y.
et_delete_tile_ents:
        movem.l d0-d4/a0-a1,-(sp)
        move.w  dio_ent_hi,d4
        beq.s   .dt_dn
        subq.w  #1,d4
        lea     ed_ents,a0
        moveq   #0,d3                   ; entity index
.dt_lp: tst.b   ENT_USED(a0)
        beq.s   .dt_nx
        cmp.b   ENT_LVL(a0),d7
        bne.s   .dt_nx
        cmp.b   ENT_X(a0),d0
        bne.s   .dt_nx
        cmp.b   ENT_Y(a0),d1
        bne.s   .dt_nx
        st      ed_dirty
        clr.b   ENT_USED(a0)
.dt_nx: adda.w  #ED_ENT_SZ,a0
        addq.w  #1,d3
        dbf     d4,.dt_lp
.dt_dn: movem.l (sp)+,d0-d4/a0-a1
        rts

; ---- Delete only entities of DB d2.b on (d7=lv, d0=tx, d1=ty) ----
et_delete_tile_db:
        movem.l d0-d4/a0,-(sp)
        move.w  dio_ent_hi,d4
        beq.s   .dd_dn
        subq.w  #1,d4
        lea     ed_ents,a0
.dd_lp: tst.b   ENT_USED(a0)
        beq.s   .dd_nx
        btst    #0,ENT_FLAGS(a0)
        bne.s   .dd_nx
        cmp.b   ENT_LVL(a0),d7
        bne.s   .dd_nx
        cmp.b   ENT_X(a0),d0
        bne.s   .dd_nx
        cmp.b   ENT_Y(a0),d1
        bne.s   .dd_nx
        cmp.b   ENT_DB(a0),d2
        bne.s   .dd_nx
        st      ed_dirty
        clr.b   ENT_USED(a0)
.dd_nx: adda.w  #ED_ENT_SZ,a0
        dbf     d4,.dd_lp
.dd_dn: movem.l (sp)+,d0-d4/a0
        rts

; ---- Encode Champion Mirror DB2 text (a0=name, a1=title, a2=dst) ----
; Base-16 nibbles (A=0..P=15): hp=85(AAFF), stam=65*10=650(ACIK), mana=25(AABJ)
; stats: luck=45(CN) str=48(DA) dex=44(CM) wis=42(CK) vit=45(CN) am=40(CI) af=42(CK)
et_encode_mirror_text:
        movem.l a0-a2/d0,-(sp)
        exg     a1,a2                   ; a1=dst, a2=title
        bsr     copy_cstr               ; NAME
        move.b  #10,(a1)+               ; \n
        movea.l a2,a0
        bsr     copy_cstr               ; TITLE
        lea     s_mir_stats(pc),a0
        bsr     copy_cstr               ; \n\nM\nAAFFACIKAABJ\nCNDACMCKCNCICK\nCACAAAAAAAAAAAAA
        movem.l (sp)+,a0-a2/d0
        rts

; ---- Set eu_status and lock it until next cursor move ----
et_set_status:
        movem.l a0-a1,-(sp)
        lea     eu_status,a1
        bsr     copy_cstr
        move.b  #1,eu_status_lock
        movem.l (sp)+,a0-a1
        rts

; ---- Rebuild ed_cur_path from ed_cur_is_a + ed_cur_name ----
et_rebuild_cur_path:
        movem.l a0-a1,-(sp)
        lea     ed_cur_path,a1
        tst.b   ed_cur_is_a
        beq.s   .rp_hd
        lea     s_pfx_a(pc),a0
        bra.s   .rp_go
.rp_hd: lea     s_pfx_fhd(pc),a0
.rp_go: bsr     copy_cstr
        lea     ed_cur_name,a0
        bsr     copy_cstr
        move.b  #1,ed_has_path
        movem.l (sp)+,a0-a1
        rts

; ============================================================================
; Inline Modal Dialogs
; ============================================================================

; modal_text_input(a0=title, a1=buf, d0.w=max_len, d1.w=allow_slash_nl) -> d0.w (1=OK, 0=CANCEL)
modal_text_input:
        movem.l d2-d7/a2-a4,-(sp)
        movea.l a0,a2                   ; title
        movea.l a1,a3                   ; dst buf
        move.w  d0,d4                   ; max_len
        move.w  d1,d7                   ; allow_slash_nl
        ; Copy current buf into et_tmp_str & compute len in d3
        lea     et_tmp_str,a4
        movea.l a3,a0
        movea.l a4,a1
        move.w  d4,d0
        bsr     copy_cstr_max
        moveq   #0,d3
.mt_ln: tst.b   (a4,d3.w)
        beq.s   .mt_drw
        addq.w  #1,d3
        bra.s   .mt_ln
.mt_drw:
        bsr     cursor_restore
        ; Centered box (x=30, y=68, w=260, h=56)
        moveq   #30,d0
        moveq   #68,d1
        move.w  #260,d2
        moveq   #56,d3
        moveq   #5,d4
        moveq   #2,d5
        bsr     gfx_draw_box
        ; Recount d3 (clobbered by box!)
        moveq   #0,d3
.mt_rc: tst.b   (a4,d3.w)
        beq.s   .mt_tt
        addq.w  #1,d3
        bra.s   .mt_rc
.mt_tt:
        ; Header strip
        moveq   #30,d0
        moveq   #68,d1
        move.w  #260,d2
        moveq   #13,d3
        moveq   #2,d4
        bsr     gfx_fill_rect
        movea.l a2,a0
        moveq   #36,d0
        moveq   #71,d1
        moveq   #15,d2
        bsr     gfx_draw_str
        ; Recount d3
        moveq   #0,d3
.mt_r2: tst.b   (a4,d3.w)
        beq.s   .mt_bx
        addq.w  #1,d3
        bra.s   .mt_r2
.mt_bx:
        ; Input field box
        moveq   #38,d0
        moveq   #88,d1
        move.w  #244,d2
        moveq   #15,d3
        moveq   #15,d4
        moveq   #2,d5
        bsr     gfx_draw_box
        movea.l a4,a0
        moveq   #42,d0
        moveq   #92,d1
        moveq   #2,d2
        bsr     gfx_draw_str
        ; Hint
        lea     s_mt_hint(pc),a0
        cmpi.w  #2,d7
        bne.s   .mt_hint
        lea     s_mt_label(pc),a0
.mt_hint:
        moveq   #38,d0
        moveq   #110,d1
        moveq   #3,d2
        bsr     gfx_draw_str
        ; Recount len in d3, fall through
.mt_ok:
        moveq   #0,d3
.mt_r3: tst.b   (a4,d3.w)
        beq.s   .mt_lp
        addq.w  #1,d3
        bra.s   .mt_r3
.mt_lp:
        bsr     wait_vbl
        bsr     poll_key
        tst.l   d0
        beq.s   .mt_lp
        move.b  d0,d6                   ; ascii
        swap    d0
        move.b  d0,d5                   ; scancode
        cmpi.b  #$01,d5                 ; Escape
        beq.w   .mt_cancel
        cmpi.b  #$1B,d6
        beq.w   .mt_cancel
        cmpi.b  #$1C,d5                 ; Enter
        beq.w   .mt_accept
        cmpi.b  #$0D,d6
        beq.w   .mt_accept
        cmpi.b  #$0E,d5                 ; Backspace
        beq.w   .mt_bs
        cmpi.b  #$08,d6
        beq.w   .mt_bs
        ; Fold lowercase to uppercase
        cmpi.b  #'a',d6
        blo.s   .mt_chk
        cmpi.b  #'z',d6
        bhi.s   .mt_chk
        subi.b  #$20,d6
.mt_chk:
        cmp.w   et_modal_max,d3
        bge.w   .mt_lp
        ; Accept A-Z, 0-9, Space, ., -, !, ?, /, _
        cmpi.b  #'A',d6
        blo.s   .mt_dg
        cmpi.b  #'Z',d6
        bls.s   .mt_add
.mt_dg: cmpi.b  #'0',d6
        blo.s   .mt_sym
        cmpi.b  #'9',d6
        bls.s   .mt_add
.mt_sym:
        cmpi.b  #'.',d6
        beq.s   .mt_add
        cmpi.b  #'-',d6
        beq.s   .mt_add
        cmpi.w  #2,d7                   ; campaign label, single line
        bne.s   .mode
        cmpi.b  #' ',d6
        beq.s   .mt_add
        bra.s   .mt_fn
.mode:  tst.w   d7
        beq.s   .mt_fn
        cmpi.b  #' ',d6
        beq.s   .mt_add
        cmpi.b  #'!',d6
        beq.s   .mt_add
        cmpi.b  #'?',d6
        beq.s   .mt_add
        cmpi.b  #'/',d6
        beq.s   .mt_add
        bra.w   .mt_lp
.mt_fn: cmpi.b  #'_',d6
        beq.s   .mt_add
        bra.w   .mt_lp
.mt_add:
        move.b  d6,(a4,d3.w)
        addq.w  #1,d3
        clr.b   (a4,d3.w)
        bsr     .mt_redraw_field
        bra.w   .mt_lp
.mt_bs: tst.w   d3
        beq.w   .mt_lp
        subq.w  #1,d3
        clr.b   (a4,d3.w)
        bsr     .mt_redraw_field
        bra.w   .mt_lp
.mt_redraw_field:
        movem.l d3/d4,-(sp)
        moveq   #38,d0
        moveq   #88,d1
        move.w  #244,d2
        moveq   #15,d3
        moveq   #15,d4
        moveq   #2,d5
        bsr     gfx_draw_box
        movea.l a4,a0
        moveq   #42,d0
        moveq   #92,d1
        moveq   #2,d2
        bsr     gfx_draw_str
        movem.l (sp)+,d3/d4
        rts
.mt_accept:
        ; Copy et_tmp_str -> a3; if allow_slash_nl != 0, convert '/' -> '\n' (10)
        movea.l a4,a0
        movea.l a3,a1
.mt_cp: move.b  (a0)+,d0
        tst.w   d7
        beq.s   .mt_cn
        cmpi.b  #'/',d0
        bne.s   .mt_cn
        moveq   #10,d0
.mt_cn: move.b  d0,(a1)+
        bne.s   .mt_cp
        moveq   #1,d0
        movem.l (sp)+,d2-d7/a2-a4
        rts
.mt_cancel:
        moveq   #0,d0
        movem.l (sp)+,d2-d7/a2-a4
        rts

; Wrapper saving max_len into et_modal_max before entering modal_text_input
modal_text_input_s:
        move.w  d0,et_modal_max
        bra.w   modal_text_input

; A modal over the canvas owns the bottom hint until the next editor redraw.
et_modal_footer:
        movem.l d0-d4/a0,-(sp)
        moveq   #0,d0
        move.w  #189,d1
        move.w  #320,d2
        moveq   #11,d3
        moveq   #2,d4
        jsr     gfx_fill_rect
        moveq   #4,d0
        move.w  #190,d1
        moveq   #15,d2
        jsr     gfx_draw_str
        movem.l (sp)+,d0-d4/a0
        rts

; modal_pick_list(a0=title, a1=ptr_array, d0.w=count) -> d0.w (0..count-1 or -1)
modal_pick_list:
        movem.l d1-d7/a2-a4,-(sp)
        movea.l a0,a2                   ; title
        movea.l a1,a3                   ; label ptrs
        move.w  d0,d6                   ; count
        clr.w   d7                      ; sel = 0
        move.w  mouse_btn,prev_mbtn
        ; Box dimensions: x=64, y=22, w=192, h=22 + count*12
        move.w  d6,d5
        move.w  #35,et_pitch
        lea     cm_slots,a0
        cmpa.l  a3,a0
        beq.s   .pitch
        move.w  #12,et_pitch
        lea     rc_labels,a0
        cmpa.l  a3,a0
        bne.s   .pitch
        move.w  #20,et_pitch
        addq.w  #1,d5
.pitch: mulu.w  et_pitch,d5
        addi.w  #24,d5
        move.w  d5,et_mp_h
        bsr     cursor_restore
        bsr     .mp_draw
        cmpi.w  #20,et_pitch
        bne.s   .show
        lea     s_drawer_keys(pc),a0
        bsr     et_modal_footer
.show:  bsr     cursor_draw
.mp_lp: bsr     wait_vbl
        bsr     poll_key
        tst.l   d0
        beq.w   .mp_m
        move.b  d0,d4                   ; ascii
        swap    d0
        move.b  d0,d3                   ; scancode
        cmpi.b  #'a',d4
        blo.s   .mp_u
        cmpi.b  #'z',d4
        bhi.s   .mp_u
        subi.b  #$20,d4
.mp_u:
        cmpi.b  #$01,d3                 ; Esc
        beq.w   .mp_cancel
        cmpi.b  #$1B,d4
        beq.w   .mp_cancel
        cmpi.b  #$48,d3                 ; Up
        beq.w   .mp_up
        cmpi.b  #$50,d3                 ; Down
        beq.w   .mp_dn
        cmpi.b  #$1C,d3                 ; Enter
        beq.w   .mp_ok
        cmpi.b  #$0D,d4
        beq.w   .mp_ok
        ; Match hotkey against label[0] (1..9, 0, etc.)
        moveq   #0,d0
.mp_hk: cmp.w   d6,d0
        bge.s   .mp_az
        move.w  d0,d1
        lsl.w   #2,d1
        movea.l (a3,d1.w),a0
        cmp.b   (a0),d4
        beq.s   .mp_pick
        addq.w  #1,d0
        bra.s   .mp_hk
.mp_az: ; Never accept an unrelated letter in a destructive prompt.
        lea     crop_actions(pc),a0
        cmpa.l  a0,a3
        beq.w   .mp_m
        lea     exit_actions(pc),a0
        cmpa.l  a0,a3
        beq.w   .mp_m
        lea     lnch_replace,a0
        cmpa.l  a0,a3
        beq.w   .mp_m
        lea     in_delete_actions(pc),a0
        cmpa.l  a0,a3
        beq.w   .mp_m
        lea     rc_labels,a0
        cmpa.l  a0,a3
        beq.w   .mp_m
        ; Fallback A..J -> 0..9
        cmpi.b  #'A',d4
        blo.w   .mp_m
        cmpi.b  #'J',d4
        bhi.w   .mp_m
        moveq   #0,d0
        move.b  d4,d0
        subi.b  #'A',d0
        cmp.w   d6,d0
        bge.w   .mp_m
.mp_pick:
        move.w  d0,d7
        bra.w   .mp_ok
.mp_up: tst.w   d7
        beq.w   .mp_m
        subq.w  #1,d7
        bsr     cursor_restore
        bsr     .mp_draw
        bsr     cursor_draw
        bra.w   .mp_m
.mp_dn: move.w  d7,d0
        addq.w  #1,d0
        cmp.w   d6,d0
        bge.w   .mp_m
        move.w  d0,d7
        bsr     cursor_restore
        bsr     .mp_draw
        bsr     cursor_draw
.mp_m:
        move.w  mouse_x,d0
        cmp.w   cursor_x,d0
        bne.s   .mp_mv
        move.w  mouse_y,d0
        cmp.w   cursor_y,d0
        beq.s   .mp_mb
.mp_mv:
        ; Follow the pointer only in Recent. Confirmation defaults must
        ; never change just because the mouse moved.
        cmpi.w  #20,et_pitch
        bne.s   .pointer
        move.w  mouse_x,d0
        subi.w  #64,d0
        cmpi.w  #192,d0
        bhs.s   .pointer
        moveq   #0,d0
        move.w  mouse_y,d0
        subi.w  #38,d0
        divu.w  et_pitch,d0
        cmp.w   d6,d0
        bhs.s   .pointer
        cmp.w   d7,d0
        beq.s   .pointer
        move.w  d0,d7
        bsr     cursor_restore
        bsr     .mp_draw
.pointer:
        bsr     cursor_draw
.mp_mb:
        move.w  mouse_btn,d0
        move.w  prev_mbtn,d1
        move.w  d0,prev_mbtn
        btst    #0,d0                   ; right-click cancels
        beq.s   .mp_chk_l
        btst    #0,d1
        beq.w   .mp_cancel
.mp_chk_l:
        btst    #1,d0                   ; left-click
        beq.w   .mp_lp
        btst    #1,d1
        bne.w   .mp_lp
        move.w  mouse_x,d2
        move.w  mouse_y,d3
        cmpi.w  #35,et_pitch
        bne.s   .standard
        subi.w  #40,d2
        cmpi.w  #240,d2
        bhs.w   .mp_cancel
        bra.s   .check_y
.standard:
        cmpi.w  #64,d2
        blt.w   .mp_cancel
        cmpi.w  #255,d2
        bgt.w   .mp_cancel
.check_y:
        cmpi.w  #38,d3
        blt.w   .mp_lp
        subi.w  #38,d3
        ext.l   d3
        divu.w  et_pitch,d3
        cmp.w   d6,d3
        bge.w   .mp_lp
        move.w  d3,d7
.mp_ok: move.w  d7,d0
        bsr     cursor_restore
        movem.l (sp)+,d1-d7/a2-a4
        rts
.mp_cancel:
        bsr     cursor_restore
        moveq   #-1,d0
        movem.l (sp)+,d1-d7/a2-a4
        rts

.mp_draw:
        movem.l d6-d7,-(sp)
        moveq   #64,d0
        moveq   #22,d1
        move.w  #192,d2
        cmpi.w  #35,et_pitch
        bne.s   .frame
        moveq   #40,d0
        move.w  #240,d2
.frame:
        move.w  et_mp_h,d3
        moveq   #5,d4
        moveq   #2,d5
        bsr     gfx_draw_box
        moveq   #13,d3
        moveq   #2,d4
        bsr     gfx_fill_rect
        movea.l a2,a0
        moveq   #70,d0
        moveq   #25,d1
        moveq   #15,d2
        bsr     gfx_draw_str
        movem.l (sp),d6-d7
        cmpi.w  #35,et_pitch
        bne.s   .ordinary
        jsr     cm_draw_summaries
        bra.w   .mp_rd
.ordinary:
        lea     rc_labels,a0
        cmpa.l  a3,a0
        bne.s   .normal
        bsr     rc_draw_rows
        bra.w   .mp_rd
.normal:
        moveq   #0,d4                   ; row idx
.mp_rl: cmp.w   d6,d4
        bge.s   .mp_rd
        move.w  d4,d1
        mulu.w  #12,d1
        addi.w  #38,d1
        cmp.w   d7,d4
        bne.s   .mp_rt
        moveq   #66,d0
        move.w  #188,d2
        moveq   #11,d3
        movem.w d4/d1,-(sp)
        moveq   #2,d4
        bsr     gfx_fill_rect
        movem.w (sp)+,d4/d1
.mp_rt: move.w  d4,d0
        lsl.w   #2,d0
        movea.l (a3,d0.w),a0
        moveq   #72,d0
        addq.w  #2,d1
        moveq   #2,d2
        cmp.w   d7,d4
        bne.s   .mp_dc
        moveq   #14,d2
.mp_dc: bsr     gfx_draw_str
        addq.w  #1,d4
        bra.s   .mp_rl
.mp_rd: movem.l (sp)+,d6-d7
        rts

; ---- modal_inspect_tile(d7=lv, d0.w=tx, d1.w=ty) ----
modal_inspect_tile:
        tst.w   ed_terrain
        bne.w   cs_inspect
        movem.l d0-d7/a0-a3,-(sp)
        move.w  d0,d4                   ; tx
        move.w  d1,d5                   ; ty
        bsr     cursor_restore
        moveq   #24,d0
        moveq   #24,d1
        move.w  #272,d2
        move.w  #164,d3
        moveq   #5,d4
        moveq   #2,d5
        bsr     gfx_draw_box
        movem.l (sp),d0-d7
        move.w  d0,d4                   ; tx
        move.w  d1,d5                   ; ty
        moveq   #24,d0
        moveq   #24,d1
        move.w  #272,d2
        moveq   #13,d3
        movem.w d4-d5,-(sp)
        moveq   #2,d4
        bsr     gfx_fill_rect
        movem.w (sp)+,d4-d5
        ; Build header "TILE (XX,YY)  <TYPE>"
        lea     et_tmp_str,a1
        lea     s_in_hdr(pc),a0
        bsr     copy_cstr
        move.w  d4,d0
        bsr     fmt_u16_2d
        move.b  #',',(a1)+
        move.w  d5,d0
        bsr     fmt_u16_2d
        move.b  #')',(a1)+
        move.b  #' ',(a1)+
        move.w  d4,d0
        move.w  d5,d1
        bsr     et_tile_ptr
        moveq   #0,d0
        move.b  (a0),d0
        lsr.w   #5,d0
        lsl.w   #2,d0
        lea     tile_type_names(pc),a0
        movea.l (a0,d0.w),a0
        bsr     copy_cstr
        lea     et_tmp_str,a0
        moveq   #30,d0
        moveq   #27,d1
        moveq   #15,d2
        bsr     gfx_draw_str

        lea     in_copy_rows,a0
        moveq   #7,d0
.clear: clr.l   (a0)+
        dbf     d0,.clear
        ; List up to 8 entities on (d7=lv, d4=tx, d5=ty)
        moveq   #40,d6                  ; y pos
        moveq   #0,d3                   ; row count
        move.w  dio_ent_hi,d2
        beq.w   .in_none
        subq.w  #1,d2
        lea     ed_ents,a2
.in_lp: tst.b   ENT_USED(a2)
        beq.w   .in_nx
        cmp.b   ENT_LVL(a2),d7
        bne.w   .in_nx
        cmp.b   ENT_X(a2),d4
        bne.w   .in_nx
        cmp.b   ENT_Y(a2),d5
        bne.w   .in_nx
        cmpi.w  #8,d3
        bge.w   .in_hint
        move.w  d2,-(sp)                ; preserve loop counter across text/draw
        ; Align each entry with a full-height sprite and alternate paper tones.
        movem.l d3-d5,-(sp)
        moveq   #28,d0
        move.w  d6,d1
        move.w  #264,d2
        moveq   #0,d4
        btst    #0,d3
        beq.s   .paper
        moveq   #5,d4
.paper: moveq   #16,d3
        bsr     gfx_fill_rect
        movem.l (sp)+,d3-d5
        lea     et_tmp_str,a1
        btst    #0,ENT_FLAGS(a2)
        beq.s   .in_db
        move.b  #'*',(a1)+              ; inside chest
.in_db: moveq   #0,d0
        move.b  ENT_DB(a2),d0
        lea     in_categories(pc),a0
        lsl.w   #2,d0
        movea.l (a0,d0.w),a0
        bsr     copy_cstr
        lea     et_tmp_str+10,a0
.pad:   move.b  #' ',(a1)+
        cmpa.l  a0,a1
        blo.s   .pad
        ; Extra details for DB2/DB3/DB4
        cmpi.b  #2,ENT_DB(a2)
        bne.s   .in_c3
        move.w  ENT_TXT_IDX(a2),d0
        cmpi.w  #ED_MAX_TXTS,d0
        bhs.w   .in_drw
        mulu.w  #ED_TXT_SZ,d0
        lea     ed_texts,a0
        adda.l  d0,a0
        moveq   #22,d0
        bsr     copy_cstr_max
        bra.w   .in_drw
.in_c3: cmpi.b  #3,ENT_DB(a2)
        bne.s   .in_c4
        move.w  ENT_W2(a2),d0
        andi.w  #$7F,d0
        cmpi.w  #127,d0
        bne.s   .in_c3t
        lea     s_in_mir(pc),a0
        bsr     copy_cstr
        bra.w   .in_drw
.in_c3t:
        lea     s_in_tgt(pc),a0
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
        bra.w   .in_drw
.in_c4: cmpi.b  #4,ENT_DB(a2)
        blo.s   .in_drw
        cmpi.b  #10,ENT_DB(a2)
        bhi.s   .in_drw
        movem.l d3-d7/a1-a3,-(sp)
        movea.l a2,a3
        move.w  d6,d5
        moveq   #32,d6
        bsr     eu_mini
        bsr     eu_object_name
        movem.l (sp)+,d3-d7/a1-a3
        bsr     copy_cstr
.in_drw:
        clr.b   (a1)                    ; end each row before the previous label tail
        lea     et_tmp_str,a0
        moveq   #54,d0
        move.w  d6,d1
        addq.w  #4,d1
        moveq   #2,d2
        bsr     gfx_draw_str
        cmpi.b  #4,ENT_DB(a2)
        blo.s   .no_copy
        cmpi.b  #10,ENT_DB(a2)
        bhi.s   .no_copy
        cmpi.b  #7,ENT_DB(a2)
        beq.s   .no_copy
        lea     in_copy_rows,a0
        move.w  d3,d0
        lsl.w   #2,d0
        move.l  a2,(a0,d0.w)
        move.w  d3,d0
        addi.b  #'1',d0
        move.b  d0,et_tmp_str
        clr.b   et_tmp_str+1
        lea     et_tmp_str,a0
        move.w  #280,d0
        bsr     gfx_draw_str
.no_copy:
        addi.w  #16,d6
        addq.w  #1,d3
        move.w  (sp)+,d2
.in_nx: adda.w  #ED_ENT_SZ,a2
        subq.w  #1,d2
        bpl.w   .in_lp
        tst.w   d3
        bne.s   .in_hint
.in_none:
        lea     s_in_empty(pc),a0
        moveq   #32,d0
        moveq   #44,d1
        moveq   #3,d2
        bsr     gfx_draw_str
.in_hint:
        move.w  d3,in_row_count
        moveq   #-1,d7                  ; focused row, tile already enumerated
        moveq   #1,d6
        bsr     .step
        lea     s_in_hint(pc),a0
        tst.w   d7
        bpl.s   .instruction
        lea     s_in_locked(pc),a0
.instruction:
        moveq   #24,d0
        move.w  #171,d1
        move.w  #272,d2
        moveq   #17,d3
        move.w  d4,-(sp)
        moveq   #2,d4
        bsr     gfx_fill_rect
        move.w  (sp)+,d4
        moveq   #30,d0
        move.w  #175,d1
        moveq   #15,d2
        bsr     gfx_draw_str
        lea     s_in_keys(pc),a0
        tst.w   d7
        bpl.s   .keys
        lea     s_in_back(pc),a0
.keys:  bsr     et_modal_footer
        move.w  mouse_btn,prev_mbtn
.in_wt: bsr     wait_vbl
        move.w  mouse_x,d0
        cmp.w   cursor_x,d0
        bne.s   .track
        move.w  mouse_y,d0
        cmp.w   cursor_y,d0
        beq.s   .draw
.track: move.w  mouse_x,d0
        subi.w  #28,d0
        cmpi.w  #264,d0
        bhs.s   .draw
        move.w  mouse_y,d0
        subi.w  #40,d0
        lsr.w   #4,d0
        bsr     .focus
.draw:  bsr     cursor_draw
        bsr     poll_key
        tst.l   d0
        beq.w   .in_mk
        move.b  d0,d6
        swap    d0
        cmpi.b  #$48,d0
        beq.s   .up
        cmpi.b  #$50,d0
        beq.s   .down
        cmpi.b  #$1c,d0
        bne.s   .other
        move.w  d7,d0
        bra.w   .pick_row
.up:    moveq   #-1,d6
        bra.s   .move
.down:  moveq   #1,d6
.move:  bsr     .step
        bra.w   .in_wt
.other: cmpi.b  #27,d6
        beq.w   .in_cl
        cmpi.b  #'a',d6
        blo.s   .in_ku
        cmpi.b  #'z',d6
        bhi.s   .in_ku
        subi.b  #$20,d6
.in_ku: cmpi.b  #'D',d6
        beq.s   .delete
        moveq   #0,d0
        move.b  d6,d0
        subi.w  #'1',d0
        bra.s   .pick_row
.delete:
        lea     in_delete_title(pc),a0
        lea     in_delete_actions(pc),a1
        moveq   #2,d0
        bsr     modal_pick_list
        cmpi.w  #1,d0
        bne.w   .in_cl
        move.w  d4,d0
        move.w  d5,d1
        bsr     et_delete_tile_ents
        lea     s_erased(pc),a0
        bsr     et_set_status
        bra.s   .in_cl
.in_mk: move.w  mouse_btn,d0
        move.w  prev_mbtn,d1
        move.w  d0,prev_mbtn
        andi.w  #3,d0
        beq.w   .in_wt
        andi.w  #3,d1
        bne.w   .in_wt
        cmpi.w  #2,d0
        bne.s   .in_cl
        cmpi.w  #28,mouse_x
        blo.s   .in_cl
        cmpi.w  #292,mouse_x
        bhs.s   .in_cl
        move.w  mouse_y,d0
        subi.w  #40,d0
        lsr.w   #4,d0
        cmpi.w  #8,d0
        bhs.s   .in_cl
.pick_row:
        cmpi.w  #8,d0
        bhs.w   .in_wt
        lsl.w   #2,d0
        lea     in_copy_rows,a0
        movea.l (a0,d0.w),a0
        cmpa.l  #0,a0
        beq.w   .in_wt
        bsr     rc_copy_ent
        move.w  #2,rc_armed
.in_cl: bsr     cursor_restore
        jsr     pal_restore
        movem.l (sp)+,d0-d7/a0-a3
        rts
; Scan once around the visible rows, skipping inscriptions and fixtures.
.step:  move.w  d7,d0
        moveq   #7,d1
.scan:  add.w   d6,d0
        andi.w  #7,d0
        bsr.s   .focus
        cmp.w   d0,d7
        dbeq    d1,.scan
        rts
.focus: cmpi.w  #8,d0
        bhs.s   .skip
        cmp.w   d7,d0
        beq.s   .skip
        movem.l d0-d6/a0-a3,-(sp)
        lea     in_copy_rows,a0
        move.w  d0,d2
        lsl.w   #2,d2
        movea.l (a0,d2.w),a3
        cmpa.l  #0,a3
        beq.s   .restore
        bsr     cursor_restore
        move.w  d0,d6
        tst.w   d7
        bmi.s   .first
        moveq   #0,d4
        btst    #0,d7
        beq.s   .old
        moveq   #5,d4
.old:   bsr.s   .badge
.first: move.w  d6,d7
        moveq   #14,d4
        bsr.s   .badge
        bsr     in_portrait
        move.w  d7,-(sp)
        bsr     eu_object_name
        move.w  (sp)+,d7
        move.w  #190,d0
        moveq   #26,d1
        moveq   #104,d2
        moveq   #9,d3
        moveq   #2,d4
        bsr     gfx_fill_rect
        moveq   #14,d2
        bsr     gfx_draw_str
.restore:
        movem.l (sp)+,d0-d6/a0-a3
.skip:  rts
.badge: move.w  d7,d1
        lsl.w   #4,d1
        addi.w  #41,d1
        move.w  #276,d0
        moveq   #14,d2
        moveq   #14,d3
        bsr     gfx_fill_rect
        move.w  d7,d0
        addi.b  #'1',d0
        move.b  d0,et_tmp_str
        clr.b   et_tmp_str+1
        lea     et_tmp_str,a0
        move.w  #280,d0
        addq.w  #3,d1
        moveq   #2,d2
        bra     gfx_draw_str


; ============================================================================
 ; Keep all eight rows accessible on crowded tiles. Otherwise the selected
; item gets a large card below the stack without changing row hit targets.
in_portrait:
        cmpi.w  #5,in_row_count
        bhi.s   .out
        movem.l d0-d7/a0-a3,-(sp)
        moveq   #29,d0
        move.w  #125,d1
        move.w  #262,d2
        moveq   #42,d3
        moveq   #0,d4
        moveq   #2,d5
        jsr     gfx_draw_box
        moveq   #0,d7
        move.b  ENT_DB(a3),d7
        jsr     pal_colours
        jsr     pal_group
        beq.s   .end
        move.w  d0,d3
        move.w  d7,d2
        jsr     eu_type
        cmp.w   d3,d0
        bhs.s   .end
        jsr     pal_card
        moveq   #48,d0
        move.w  #130,d1
        jsr     pal_draw
.end:   movem.l (sp)+,d0-d7/a0-a3
.out:   rts

; Apply Current Tool (eu_tool) at (d7=eu_lvl, d0.w=tx, d1.w=ty)
; ============================================================================
et_apply_tool:
        movem.l d0-d7/a0-a3,-(sp)
        move.w  eu_lvl,d7
        move.w  d0,d4                   ; tx
        move.w  d1,d5                   ; ty

        tst.w   ed_terrain
        beq.s   .normal
        cmpi.w  #4,d7
        bne.s   .check_tile
        cmp.w   ed_start_x,d0
        bne.s   .check_tile
        cmp.w   ed_start_y,d1
        beq.s   .protected
.check_tile:
        bsr     et_tile_ptr
        move.b  (a0),d2
        andi.b  #$DF,d2                 ; allow only exact $00 and $20
        bne.s   .protected
        cmpi.w  #1,eu_tool
        bhi.s   .protected
        move.w  eu_tool,d2
        lsl.w   #5,d2
        cmp.b   (a0),d2
        beq.w   .at_done
        bsr     cs_paint_begin
        move.b  d2,(a0)
        st      ed_dirty
        clr.b   eu_status_lock
        bra.w   .at_done
.protected:
        lea     terrain_lock(pc),a0
        bsr     et_set_status
        bra.w   .at_done
.normal:
        ; Active 2-step Wire or Teleporter placement?
        move.w  eu_wire_mode,d2
        cmpi.w  #1,d2
        beq.w   .at_wire_dst
        cmpi.w  #2,d2
        beq.w   .at_telep_dst

        move.w  eu_tool,d2
        cmpi.w  #0,d2
        beq.w   .at_wall
        cmpi.w  #1,d2
        beq.w   .at_floor
        cmpi.w  #2,d2
        beq.w   .at_door
        cmpi.w  #3,d2
        beq.w   .at_stair
        cmpi.w  #4,d2
        beq.w   .at_pit
        cmpi.w  #5,d2
        beq.w   .at_telep_src
        cmpi.w  #6,d2
        beq.w   .at_false
        cmpi.w  #7,d2
        beq.w   .at_start
        cmpi.w  #8,d2
        beq.w   .at_wire_src
        cmpi.w  #9,d2
        beq.w   .at_obj
        bra.w   .at_done

.at_wall:
        st      ed_dirty
        bsr     et_tile_ptr
        clr.b   (a0)
        clr.b   eu_status_lock
        bra.w   .at_done

.at_floor:
        st      ed_dirty
        bsr     et_tile_ptr
        move.b  #$20,(a0)
        clr.b   eu_status_lock
        bra.w   .at_done

.at_door:
        ; Cycle: EW wood($8C,w2=$80) -> NS wood($84,w2=$80) -> EW grate($8C,w2=1,dorn=4) -> NS grate($84,w2=1,dorn=4)
        bsr     et_tile_ptr
        move.b  (a0),d3
        moveq   #0,d6                   ; next mode 0..3
        move.b  d3,d0
        lsr.b   #5,d0
        cmpi.b  #4,d0                   ; already a door?
        bne.s   .ad_set
        ; Check existing DB0 door_type
        moveq   #0,d2
        btst    #3,d3                   ; EW?
        bne.s   .ad_ew
        moveq   #1,d2
.ad_ew: move.w  dio_ent_hi,d1
        beq.s   .ad_nx
        subq.w  #1,d1
        lea     ed_ents,a1
.ad_fl: tst.b   ENT_USED(a1)
        beq.s   .ad_fn
        cmp.b   ENT_LVL(a1),d7
        bne.s   .ad_fn
        cmp.b   ENT_X(a1),d4
        bne.s   .ad_fn
        cmp.b   ENT_Y(a1),d5
        bne.s   .ad_fn
        cmpi.b  #0,ENT_DB(a1)
        bne.s   .ad_fn
        btst    #0,ENT_W2+1(a1)
        beq.s   .ad_nx
        addq.w  #2,d2
        bra.s   .ad_nx
.ad_fn: adda.w  #ED_ENT_SZ,a1
        dbf     d1,.ad_fl
.ad_nx: addq.w  #1,d2
        andi.w  #3,d2
        move.w  d2,d6
.ad_set:
        st      ed_dirty
        move.w  d4,d0
        move.w  d5,d1
        moveq   #0,d2
        bsr     et_delete_tile_db
        move.w  d4,d0
        move.w  d5,d1
        bsr     et_tile_ptr
        btst    #0,d6
        bne.s   .ad_ns
        move.b  #$8C,(a0)               ; EW closed
        bra.s   .ad_db
.ad_ns: move.b  #$84,(a0)               ; NS closed
.ad_db: bsr     alloc_ent
        tst.w   d0
        bmi.w   .at_done
        move.b  d7,ENT_LVL(a0)
        move.b  d4,ENT_X(a0)
        move.b  d5,ENT_Y(a0)
        move.b  #0,ENT_DB(a0)
        btst    #1,d6
        bne.s   .ad_pt
        move.w  #$0080,ENT_W2(a0)       ; wood door (chop=1)
        lea     s_st_wood(pc),a0
        bsr     et_set_status
        bra.w   .at_done
.ad_pt: move.w  #$0001,ENT_W2(a0)       ; portcullis
        move.w  #4,ENT_RAW_GFX(a0)      ; DORN_GRATE
        lea     s_st_grate(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.at_stair:
        st      ed_dirty
        bsr     et_tile_ptr
        move.b  (a0),d0
        lsr.b   #5,d0
        cmpi.b  #3,d0
        bne.s   .as_dn
        btst    #2,(a0)
        bne.s   .as_dn
        ; Toggle existing stairs down -> up
        move.b  #$64,(a0)
        lea     s_st_stup(pc),a0
        bsr     et_set_status
        bra.w   .at_done
.as_dn:
        move.b  #$60,(a0)               ; stairs DOWN
        move.w  d7,d6
        addq.w  #1,d6                   ; next level
        cmp.w   ed_n_lvl,d6
        blt.s   .as_ex
        cmpi.w  #ED_MAX_LVLS,d6
        bge.w   .as_msg
        ; Auto-create next floor d6 with matching dimensions & 3x3 room + aligned stairs UP
        move.w  d6,d0
        addq.w  #1,d0
        move.w  d0,ed_n_lvl
        lea     ed_w,a1
        move.b  (a1,d7.w),(a1,d6.w)
        lea     ed_h,a1
        move.b  (a1,d7.w),(a1,d6.w)
        lea     ed_xoff,a1
        move.b  (a1,d7.w),(a1,d6.w)
        lea     ed_yoff,a1
        move.b  (a1,d7.w),(a1,d6.w)
        lea     ed_door1,a1
        clr.b   (a1,d6.w)
        lea     ed_door2,a1
        move.b  #1,(a1,d6.w)
        lea     ed_diff,a1
        move.b  d6,(a1,d6.w)
        ; Zero tiles on new floor
        move.w  d6,d0
        lsl.w   #8,d0
        lsl.w   #2,d0
        lea     ed_tiles,a1
        adda.w  d0,a1
        move.w  #255,d0
.as_z:  clr.l   (a1)+
        dbf     d0,.as_z
.as_ex:
        ; Compute aligned (nx, ny) on floor d6
        lea     ed_xoff,a1
        moveq   #0,d0
        move.b  (a1,d7.w),d0
        add.w   d4,d0
        moveq   #0,d1
        move.b  (a1,d6.w),d1
        sub.w   d1,d0                   ; nx
        lea     ed_yoff,a1
        moveq   #0,d1
        move.b  (a1,d7.w),d1
        add.w   d5,d1
        moveq   #0,d2
        move.b  (a1,d6.w),d2
        sub.w   d2,d1                   ; ny
        move.w  d0,d2                   ; save nx
        move.w  d1,d3                   ; save ny
        ; Carve 3x3 floor around (d2, d3) on floor d6
        move.w  d6,d7                   ; temporarily target level d6
        moveq   #-1,d6
.as_rx: moveq   #-1,d1
.as_ry: movem.w d1/d6,-(sp)
        move.w  d2,d0
        add.w   d6,d0
        move.w  d3,d1
        add.w   (sp),d1
        tst.w   d0
        bmi.s   .as_sk
        tst.w   d1
        bmi.s   .as_sk
        lea     ed_w,a1
        moveq   #0,d6
        move.b  (a1,d7.w),d6
        cmp.w   d6,d0
        bge.s   .as_sk
        lea     ed_h,a1
        moveq   #0,d6
        move.b  (a1,d7.w),d6
        cmp.w   d6,d1
        bge.s   .as_sk
        bsr     et_tile_ptr
        move.b  #$20,(a0)
.as_sk: movem.w (sp)+,d1/d6
        addq.w  #1,d1
        cmpi.w  #1,d1
        ble.s   .as_ry
        addq.w  #1,d6
        cmpi.w  #1,d6
        ble.s   .as_rx
        ; Place stairs UP at (d2, d3)
        move.w  d2,d0
        move.w  d3,d1
        bsr     et_tile_ptr
        move.b  #$64,(a0)
        move.w  eu_lvl,d7
.as_msg:
        lea     s_st_stdn(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.at_pit:
        st      ed_dirty
        ; Cycle open($48) -> closed($40) -> invisible($4C)
        bsr     et_tile_ptr
        move.b  (a0),d0
        cmpi.b  #$48,d0
        beq.s   .ap_c
        cmpi.b  #$40,d0
        beq.s   .ap_i
        move.b  #$48,(a0)
        lea     s_st_pit_o(pc),a0
        bsr     et_set_status
        bra.w   .at_done
.ap_c:  move.b  #$40,(a0)
        lea     s_st_pit_c(pc),a0
        bsr     et_set_status
        bra.w   .at_done
.ap_i:  move.b  #$4C,(a0)
        lea     s_st_pit_i(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.at_telep_src:
        move.w  d7,eu_wire_lvl
        move.w  d4,eu_wire_x
        move.w  d5,eu_wire_y
        move.w  #2,eu_wire_mode
        lea     s_st_teldst(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.at_telep_dst:
        st      ed_dirty
        ; Create DB1 teleporter on (eu_wire_lvl, eu_wire_x, eu_wire_y) -> (d7, d4, d5)
        move.w  eu_wire_lvl,d7
        move.w  eu_wire_x,d0
        move.w  eu_wire_y,d1
        moveq   #1,d2
        bsr     et_delete_tile_db
        bsr     et_tile_ptr
        move.b  #$AC,(a0)               ; TILE_TELE open + haze
        bsr     et_alloc_ent
        tst.w   d0
        bmi.s   .td_ex
        move.b  eu_wire_lvl+1,ENT_LVL(a0)
        move.b  eu_wire_x+1,ENT_X(a0)
        move.b  eu_wire_y+1,ENT_Y(a0)
        move.b  #1,ENT_DB(a0)
        move.w  d5,d1
        lsl.w   #5,d1
        or.w    d4,d1
        ori.w   #$4000,d1               ; scope = 2 (anything)
        move.w  d1,ENT_W2(a0)
        move.w  eu_lvl,d1
        lsl.w   #8,d1
        move.w  d1,ENT_W4(a0)
.td_ex: clr.w   eu_wire_mode
        lea     s_st_telok(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.at_false:
        st      ed_dirty
        bsr     et_tile_ptr
        move.b  (a0),d0
        cmpi.b  #$C0,d0
        beq.s   .af_o
        move.b  #$C0,(a0)
        lea     s_st_fw_c(pc),a0
        bsr     et_set_status
        bra.w   .at_done
.af_o:  move.b  #$C4,(a0)
        lea     s_st_fw_o(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.at_start:
        tst.w   d7
        beq.s   .ast_l0
        lea     s_st_stl0(pc),a0
        bsr     et_set_status
        bra.w   .at_done
.ast_l0:
        st      ed_dirty
        cmp.w   ed_start_x,d4
        bne.s   .ast_mv
        cmp.w   ed_start_y,d5
        bne.s   .ast_mv
        addq.w  #1,ed_start_dir
        andi.w  #3,ed_start_dir
        lea     s_st_strot(pc),a0
        bsr     et_set_status
        bra.w   .at_done
.ast_mv:
        move.w  d4,ed_start_x
        move.w  d5,ed_start_y
        bsr     et_tile_ptr
        move.b  (a0),d0
        lsr.b   #5,d0
        cmpi.b  #1,d0
        beq.s   .ast_ok
        cmpi.b  #3,d0
        beq.s   .ast_ok
        cmpi.b  #5,d0
        beq.s   .ast_ok
        move.b  #$20,(a0)               ; auto-carve walkable floor
.ast_ok:
        lea     s_st_stset(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.at_wire_src:
        lea     s_wp_title(pc),a0
        lea     wire_presets(pc),a1
        moveq   #8,d0
        bsr     modal_pick_list
        tst.w   d0
        bmi.w   .at_done
        move.w  d0,eu_wire_preset
        move.w  d7,eu_wire_lvl
        move.w  d4,eu_wire_x
        move.w  d5,eu_wire_y
        move.w  #1,eu_wire_mode
        lea     s_st_wirdst(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.at_wire_dst:
        ; Build DB3 actuator on (eu_wire_lvl, eu_wire_x, eu_wire_y) targeting (d4, d5)
        move.w  eu_wire_preset,d6
        bsr     et_alloc_ent
        tst.w   d0
        bmi.w   .wd_ex
        movea.l a0,a2
        move.b  eu_wire_lvl+1,ENT_LVL(a2)
        move.b  eu_wire_x+1,ENT_X(a2)
        move.b  eu_wire_y+1,ENT_Y(a2)
        move.b  #3,ENT_DB(a2)
        ; w6 = (ty<<11) | (tx<<6)
        move.w  d5,d0
        lsl.w   #8,d0
        lsl.w   #3,d0
        move.w  d4,d1
        lsl.w   #6,d1
        or.w    d1,d0
        move.w  d0,ENT_W6(a2)
        ; Lookup preset table: 8 bytes each (w2.w, w4.w, gfx.w, is_wall.w)
        move.w  d6,d0
        lsl.w   #3,d0
        lea     wire_preset_tbl(pc),a1
        adda.w  d0,a1
        move.w  (a1)+,ENT_W2(a2)
        move.w  (a1)+,ENT_W4(a2)
        move.w  (a1)+,ENT_RAW_GFX(a2)
        tst.w   (a1)                    ; wall actuator?
        beq.s   .wd_fl
        move.w  eu_wire_lvl,d7
        move.w  eu_wire_x,d0
        move.w  eu_wire_y,d1
        bsr     et_auto_wall_face
        move.b  d0,ENT_SIDE(a2)
        bra.s   .wd_ex
.wd_fl: clr.b   ENT_SIDE(a2)
.wd_ex: clr.w   eu_wire_mode
        lea     s_st_wirok(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.at_obj:
        lea     s_ob_title(pc),a0
        lea     obj_menu(pc),a1
        moveq   #10,d0
        bsr     modal_pick_list
        tst.w   d0
        bmi.w   .at_done
        cmpi.w  #0,d0
        beq.w   .ob_sign
        cmpi.w  #1,d0
        beq.w   .ob_mir
        cmpi.w  #2,d0
        beq.w   .ob_fnt
        cmpi.w  #3,d0
        beq.w   .ob_mon
        cmpi.w  #4,d0
        beq.w   .ob_wpn
        cmpi.w  #5,d0
        beq.w   .ob_pot
        cmpi.w  #6,d0
        beq.w   .ob_key
        cmpi.w  #7,d0
        beq.w   .ob_food
        cmpi.w  #8,d0
        beq.w   .ob_chest
        ; 9: clear tile
        move.w  d4,d0
        move.w  d5,d1
        bsr     et_delete_tile_ents
        lea     s_erased(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.ob_sign:
        clr.b   et_in_buf
        lea     s_sn_title(pc),a0
        lea     et_in_buf,a1
        moveq   #36,d0
        moveq   #1,d1                   ; '/' -> '\n'
        bsr     modal_text_input_s
        tst.w   d0
        beq.w   .at_done
        bsr     et_alloc_ent
        tst.w   d0
        bmi.w   .at_done
        movea.l a0,a2
        move.b  d7,ENT_LVL(a2)
        move.b  d4,ENT_X(a2)
        move.b  d5,ENT_Y(a2)
        move.b  #2,ENT_DB(a2)
        move.w  #1,ENT_W2(a2)           ; visible=1
        move.w  d4,d0
        move.w  d5,d1
        bsr     et_auto_wall_face
        move.b  d0,ENT_SIDE(a2)
        bsr     alloc_txt
        tst.w   d0
        bmi.w   .at_done
        move.w  d0,ENT_TXT_IDX(a2)
        lea     et_in_buf,a0
        bsr     copy_cstr
        lea     s_st_sign(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.ob_mir:
        clr.b   et_in_buf
        lea     s_mn_title(pc),a0
        lea     et_in_buf,a1
        moveq   #10,d0
        moveq   #0,d1
        bsr     modal_text_input_s
        tst.w   d0
        beq.w   .at_done
        tst.b   et_in_buf
        beq.w   .at_done
        clr.b   et_in_buf2
        lea     s_mt_title(pc),a0
        lea     et_in_buf2,a1
        moveq   #16,d0
        moveq   #0,d1
        bsr     modal_text_input_s
        tst.w   d0
        beq.w   .at_done
        ; Auto-pick facing side
        move.w  d4,d0
        move.w  d5,d1
        bsr     et_auto_wall_face
        move.w  d0,d6                   ; side
        ; Place DB3 Champion Mirror on wall (d4, d5)
        bsr     et_alloc_ent
        tst.w   d0
        bmi.w   .at_done
        move.b  d7,ENT_LVL(a0)
        move.b  d4,ENT_X(a0)
        move.b  d5,ENT_Y(a0)
        move.b  #3,ENT_DB(a0)
        move.b  d6,ENT_SIDE(a0)
        moveq   #0,d0
        move.b  eu_mir_pid,d0
        addq.b  #1,eu_mir_pid
        cmpi.b  #24,eu_mir_pid
        blo.s   .om_pid
        clr.b   eu_mir_pid
.om_pid:
        lsl.w   #7,d0
        ori.w   #127,d0                 ; atype=127 mirror
        move.w  d0,ENT_W2(a0)
        move.w  #$0080,ENT_W4(a0)
        ; w6 = (wy<<11)|(wx<<6)|(side<<4)
        move.w  d5,d0
        lsl.w   #8,d0
        lsl.w   #3,d0
        move.w  d4,d1
        lsl.w   #6,d1
        or.w    d1,d0
        move.w  d6,d1
        lsl.w   #4,d1
        or.w    d1,d0
        move.w  d0,ENT_W6(a0)
        move.w  #43,ENT_RAW_GFX(a0)     ; WGFX_MIRROR
        ; Compute facing floor tile (fx, fy)
        move.w  d4,d2
        move.w  d5,d3
        cmpi.w  #0,d6
        bne.s   .om_e
        subq.w  #1,d3
        bra.s   .om_d2
.om_e:  cmpi.w  #1,d6
        bne.s   .om_s
        addq.w  #1,d2
        bra.s   .om_d2
.om_s:  cmpi.w  #2,d6
        bne.s   .om_w
        addq.w  #1,d3
        bra.s   .om_d2
.om_w:  subq.w  #1,d2
.om_d2:
        ; Place hidden DB2 mirror text on facing floor tile
        bsr     et_alloc_ent
        tst.w   d0
        bmi.w   .at_done
        movea.l a0,a2
        move.b  d7,ENT_LVL(a2)
        move.b  d2,ENT_X(a2)
        move.b  d3,ENT_Y(a2)
        move.b  #2,ENT_DB(a2)
        clr.b   ENT_SIDE(a2)
        clr.w   ENT_W2(a2)              ; visible=0
        bsr     alloc_txt
        tst.w   d0
        bmi.w   .at_done
        move.w  d0,ENT_TXT_IDX(a2)
        lea     et_in_buf,a0
        movea.l a1,a2
        lea     et_in_buf2,a1
        bsr     et_encode_mirror_text
        lea     s_st_mir(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.ob_fnt:
        bsr     et_alloc_ent
        tst.w   d0
        bmi.w   .at_done
        move.b  d7,ENT_LVL(a0)
        move.b  d4,ENT_X(a0)
        move.b  d5,ENT_Y(a0)
        move.b  #3,ENT_DB(a0)
        move.w  #$0080,ENT_W4(a0)
        move.w  d5,d0
        lsl.w   #8,d0
        lsl.w   #3,d0
        move.w  d4,d1
        lsl.w   #6,d1
        or.w    d1,d0
        move.w  d0,ENT_W6(a0)
        move.w  #35,ENT_RAW_GFX(a0)     ; WGFX_FOUNTAIN
        movea.l a0,a2
        move.w  d4,d0
        move.w  d5,d1
        bsr     et_auto_wall_face
        move.b  d0,ENT_SIDE(a2)
        lea     s_st_fnt(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.ob_mon:
        lea     s_mo_title(pc),a0
        lea     mon_tbl(pc),a1
        moveq   #10,d0
        move.w  d1,-(sp)
        moveq   #4,d1
        bsr     pal_preset
        move.w  (sp)+,d1
        tst.w   d0
        bmi.w   .at_done
        lsl.w   #2,d0
        lea     mon_tbl(pc),a1
        adda.w  d0,a1                   ; (mon_type.w, hp.w)
        bsr     et_alloc_ent
        tst.w   d0
        bmi.w   .at_done
        move.b  d7,ENT_LVL(a0)
        move.b  d4,ENT_X(a0)
        move.b  d5,ENT_Y(a0)
        move.b  #4,ENT_DB(a0)
        move.w  #$FFFE,ENT_W2(a0)
        move.w  (a1)+,d0
        lsl.w   #8,d0
        ori.w   #$00FF,d0
        move.w  d0,ENT_W4(a0)           ; (mon_type<<8)|0xFF
        move.w  (a1),d0
        move.w  d0,ENT_W6(a0)
        move.w  d0,ENT_W8(a0)
        move.w  d0,ENT_W10(a0)
        move.w  d0,ENT_W12(a0)
        move.w  #$0400,ENT_W14(a0)
        bsr     rc_offer
        lea     s_st_mon(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.ob_wpn:
        lea     s_wpn_title(pc),a0
        lea     wpn_tbl(pc),a1
        moveq   #7,d0
        move.w  d1,-(sp)
        moveq   #5,d1
        bsr     pal_preset
        move.w  (sp)+,d1
        tst.w   d0
        bmi.w   .at_done
        add.w   d0,d0
        lea     wpn_tbl(pc),a1
        move.w  (a1,d0.w),d6
        moveq   #5,d2
        bra.s   .ob_item

.ob_pot:
        lea     s_pot_title(pc),a0
        lea     pot_tbl(pc),a1
        moveq   #4,d0
        move.w  d1,-(sp)
        moveq   #8,d1
        bsr     pal_preset
        move.w  (sp)+,d1
        tst.w   d0
        bmi.w   .at_done
        add.w   d0,d0
        lea     pot_tbl(pc),a1
        move.w  (a1,d0.w),d6
        moveq   #8,d2
        bra.s   .ob_item

.ob_key:
        lea     s_key_title(pc),a0
        lea     key_tbl(pc),a1
        moveq   #4,d0
        move.w  d1,-(sp)
        moveq   #10,d1
        bsr     pal_preset
        move.w  (sp)+,d1
        tst.w   d0
        bmi.w   .at_done
        add.w   d0,d0
        lea     key_tbl(pc),a1
        move.w  (a1,d0.w),d6
        moveq   #10,d2
        bra.s   .ob_item

.ob_food:
        lea     s_fd_title(pc),a0
        lea     food_tbl(pc),a1
        moveq   #6,d0
        move.w  d1,-(sp)
        moveq   #10,d1
        bsr     pal_preset
        move.w  (sp)+,d1
        tst.w   d0
        bmi.w   .at_done
        add.w   d0,d0
        lea     food_tbl(pc),a1
        move.w  (a1,d0.w),d6
        moveq   #10,d2
.ob_item:
        bsr     et_alloc_ent
        tst.w   d0
        bmi.w   .at_done
        move.b  d7,ENT_LVL(a0)
        move.b  d4,ENT_X(a0)
        move.b  d5,ENT_Y(a0)
        move.b  d2,ENT_DB(a0)
        move.w  d6,ENT_W2(a0)
        bsr     rc_offer
        lea     s_st_item(pc),a0
        bsr     et_set_status
        bra.w   .at_done

.ob_chest:
        bsr     et_alloc_ent
        tst.w   d0
        bmi.s   .at_done
        move.w  d0,d6                   ; chest parent idx
        move.b  d7,ENT_LVL(a0)
        move.b  d4,ENT_X(a0)
        move.b  d5,ENT_Y(a0)
        move.b  #9,ENT_DB(a0)
        move.w  #$FFFE,ENT_W2(a0)
        bsr     rc_offer
        ; Child 1: VI potion (power=140 -> $0E8C)
        bsr     et_alloc_ent
        tst.w   d0
        bmi.s   .oc_msg
        move.b  d7,ENT_LVL(a0)
        move.b  d4,ENT_X(a0)
        move.b  d5,ENT_Y(a0)
        move.b  #8,ENT_DB(a0)
        move.b  #1,ENT_FLAGS(a0)
        move.w  d6,ENT_CHEST_ID(a0)
        move.w  #$0E8C,ENT_W2(a0)
        ; Child 2: Gold coin ($0088)
        bsr     et_alloc_ent
        tst.w   d0
        bmi.s   .oc_msg
        move.b  d7,ENT_LVL(a0)
        move.b  d4,ENT_X(a0)
        move.b  d5,ENT_Y(a0)
        move.b  #10,ENT_DB(a0)
        move.b  #1,ENT_FLAGS(a0)
        move.w  d6,ENT_CHEST_ID(a0)
        move.w  #$0088,ENT_W2(a0)
.oc_msg:
        lea     s_st_chest(pc),a0
        bsr     et_set_status

.at_done:
        movem.l (sp)+,d0-d7/a0-a3
        rts

; ============================================================================
; Utility Actions: Add Floor, Cycle Size, Rename / Dest Toggle
; ============================================================================
et_add_floor:
        movem.l d0-d1/a0-a1,-(sp)
        move.w  ed_n_lvl,d0
        cmpi.w  #ED_MAX_LVLS,d0
        bge.w   .af_max
        st      ed_dirty
        move.w  d0,d1                   ; new idx
        addq.w  #1,d0
        move.w  d0,ed_n_lvl
        lea     ed_w,a0
        move.b  #16,(a0,d1.w)
        lea     ed_h,a0
        move.b  #16,(a0,d1.w)
        lea     ed_xoff,a0
        clr.b   (a0,d1.w)
        lea     ed_yoff,a0
        clr.b   (a0,d1.w)
        lea     ed_door1,a0
        clr.b   (a0,d1.w)
        lea     ed_door2,a0
        move.b  #1,(a0,d1.w)
        lea     ed_diff,a0
        move.b  d1,(a0,d1.w)
        ; Zero tiles to wall
        move.w  d1,d0
        lsl.w   #8,d0
        lsl.w   #2,d0
        lea     ed_tiles,a0
        adda.w  d0,a0
        move.w  #255,d0
.af_z:  clr.l   (a0)+
        dbf     d0,.af_z
        ; Carve center 3x3 room (7..9, 7..9)
        move.w  d1,eu_lvl
        clr.w   eu_cam_x
        clr.w   eu_cam_y
        move.w  #8,eu_cur_x
        move.w  #8,eu_cur_y
        moveq   #7,d7
.af_rx: moveq   #7,d0
.af_ry: move.w  d1,d2
        lsl.w   #8,d2
        lsl.w   #2,d2
        move.w  d7,d3
        lsl.w   #5,d3
        add.w   d3,d2
        add.w   d0,d2
        lea     ed_tiles,a0
        move.b  #$20,(a0,d2.w)
        addq.w  #1,d0
        cmpi.w  #9,d0
        ble.s   .af_ry
        addq.w  #1,d7
        cmpi.w  #9,d7
        ble.s   .af_rx
        lea     s_st_addfl(pc),a0
        bsr     et_set_status
        bra.s   .af_out
.af_max:
        lea     s_st_maxfl(pc),a0
        bsr     et_set_status
.af_out:
        movem.l (sp)+,d0-d1/a0-a1
        rts

et_choose_size:
        movem.l d0-d2/a0-a1,-(sp)
        lea     size_title(pc),a0
        lea     size_actions(pc),a1
        moveq   #3,d0
        bsr     modal_pick_list
        tst.w   d0
        bmi.w   .done
        lsl.w   #3,d0
        addi.w  #16,d0
        move.w  d0,d2
        move.w  eu_lvl,d0
        lea     ed_w,a0
        cmp.b   (a0,d0.w),d2
        blo.s   .confirm
        lea     ed_h,a1
        cmp.b   (a1,d0.w),d2
        blo.s   .confirm
        bne.s   .resize
        cmp.b   (a0,d0.w),d2
        beq.w   .done
        bra.s   .resize
.confirm:
        ; The first picker restored its cursor but left its larger box.
        move.w  d2,-(sp)
        bsr     eu_draw_all
        move.w  (sp)+,d2
        lea     crop_title(pc),a0
        lea     crop_actions(pc),a1
        moveq   #2,d0
        bsr     modal_pick_list
        cmpi.w  #1,d0
        bne.w   .done
.resize:
        st      ed_dirty
        move.w  eu_lvl,d0
        lea     ed_w,a0
        move.b  d2,(a0,d0.w)
        lea     ed_h,a0
        move.b  d2,(a0,d0.w)
        move.w  d2,d1
        ; Clamp cursor & camera
        moveq   #0,d0
        move.b  d1,d0
        subq.w  #1,d0
        cmp.w   eu_cur_x,d0
        bge.s   .cs_cy
        move.w  d0,eu_cur_x
.cs_cy: cmp.w   eu_cur_y,d0
        bge.s   .cs_cm
        move.w  d0,eu_cur_y
.cs_cm: bsr     eu_clamp_cam
        move.w  d2,d1
        lea     et_tmp_str,a1
        lea     s_st_sz(pc),a0
        bsr     copy_cstr
        moveq   #0,d0
        move.b  d1,d0
        bsr     fmt_u16_2d
        move.b  #'X',(a1)+
        moveq   #0,d0
        move.b  d1,d0
        bsr     fmt_u16_2d
        clr.b   (a1)
        lea     et_tmp_str,a0
        bsr     et_set_status
.done:  movem.l (sp)+,d0-d2/a0-a1
        rts

        even
size_actions:   dc.l size_small,size_med,size_big
crop_actions:   dc.l crop_keep,crop_yes
size_title:     dc.b "NEW FLOOR SIZE",0
size_small:     dc.b "1  SMALL    16 X 16",0
size_med:       dc.b "2  MEDIUM   24 X 24",0
size_big:       dc.b "3  LARGE    32 X 32",0
crop_title:     dc.b "CROP OUTER TILES ON SAVE?",0
crop_keep:      dc.b "C  KEEP CURRENT SIZE",0
crop_yes:       dc.b "Y  SHRINK FLOOR",0
        even

et_toggle_dest:
        st      ed_dirty
        eori.b  #1,ed_cur_is_a
        bsr     et_rebuild_cur_path
        lea     et_tmp_str,a1
        lea     s_st_dest(pc),a0
        bsr     copy_cstr
        lea     ed_cur_path,a0
        bsr     copy_cstr
        lea     et_tmp_str,a0
        bsr     et_set_status
        rts

et_rename_dest:
        lea     s_rn_title(pc),a0
        lea     ed_cur_name,a1
        moveq   #12,d0
        moveq   #0,d1
        bsr     modal_text_input_s
        tst.w   d0
        beq.s   .rn_out
        tst.b   ed_cur_name
        bne.s   .rn_ext
        lea     s_tmpl_name(pc),a0
        lea     ed_cur_name,a1
        bsr     copy_cstr
.rn_ext:
        ; Append .DUN if no '.' present (truncate stem to 8 chars max)
        lea     ed_cur_name,a0
        moveq   #0,d1
.rn_sc: move.b  (a0),d0
        beq.s   .rn_ap
        cmpi.b  #'.',d0
        beq.s   .rn_ok
        addq.l  #1,a0
        addq.w  #1,d1
        cmpi.w  #8,d1
        blt.s   .rn_sc
.rn_ap: lea     s_ext_dun(pc),a1
        exg     a0,a1
        bsr     copy_cstr
.rn_ok: st      ed_dirty
        bsr     et_rebuild_cur_path
        lea     et_tmp_str,a1
        lea     s_st_dest(pc),a0
        bsr     copy_cstr
        lea     ed_cur_path,a0
        bsr     copy_cstr
        lea     et_tmp_str,a0
        bsr     et_set_status
.rn_out:
        rts

; ============================================================================
; Data Tables
; ============================================================================
        section data
        even
s_mir_stats:    dc.b 10,10,"M",10,"AAFFACIKAABJ",10,"CNDACMCKCNCICK",10,"CACAAAAAAAAAAAAA",0
s_ext_dun:      dc.b ".DUN",0
s_mt_label:     dc.b "ENTER SAVE  ESC CANCEL  8 SHOWN AT DOOR",0
s_mt_hint:      dc.b "ENTER:OK  ESC:CANCEL  /:NEWLINE",0
s_wp_title:     dc.b "WIRE PRESET (PICK SOURCE)",0
s_ob_title:     dc.b "PLACE OBJECT / ENTITY",0
s_mo_title:     dc.b "PICK MONSTER",0
s_wpn_title:    dc.b "PICK WEAPON / TORCH",0
s_pot_title:    dc.b "PICK POTION",0
s_key_title:    dc.b "PICK KEY",0
s_fd_title:     dc.b "PICK FOOD / GEAR",0
s_sn_title:     dc.b "WALL SIGN (/ = NEWLINE)",0
s_mn_title:     dc.b "CHAMPION NAME",0
s_mt_title:     dc.b "CHAMPION TITLE",0
s_rn_title:     dc.b "SAVE FILENAME (8.3)",0
s_in_hdr:       dc.b "TILE (",0
s_in_mir:       dc.b "CHAMPION MIRROR",0
s_in_tgt:       dc.b "TGT (",0
        even
in_categories:
        dc.l    s_db0,s_db1,s_db2,s_db3,in_mon,in_weapon,in_armour,s_db7
        dc.l    in_potion,s_db9,s_db10,s_dbx,s_dbx,s_dbx,s_dbx,s_dbx
in_mon: dc.b "MONSTER ",0
in_weapon: dc.b "WEAPON  ",0
in_armour: dc.b "ARMOUR  ",0
in_potion: dc.b "POTION  ",0
s_in_empty:     dc.b "(NO ENTITIES ON TILE)",0
s_drawer_keys: dc.b "UP/DOWN SELECT    ENTER CHOOSE    ESC CANCEL",0
s_in_keys: dc.b "UP/DN SELECT   ENTER COPY   D DELETE ALL   ESC BACK",0
s_in_back: dc.b "D DELETE ALL    ESC BACK",0
s_in_locked:    dc.b "NO COPYABLE OBJECTS ON THIS TILE",0
s_in_hint: dc.b "CLICK OR TYPE THE NUMBER TO COPY",0
in_delete_title: dc.b "DELETE EVERYTHING ON TILE?",0
in_back: dc.b "N  KEEP ALL",0
in_remove: dc.b "Y  DELETE ALL",0
        even
in_delete_actions: dc.l in_back,in_remove
s_erased:       dc.b "TILE ENTITIES CLEARED",0
s_st_wood:      dc.b "WOOD DOOR PLACED",0
s_st_grate:     dc.b "PORTCULLIS PLACED",0
s_st_stup:      dc.b "STAIRS UP PLACED",0
s_st_stdn:      dc.b "STAIRS DOWN (+ALIGNED UP)",0
s_st_pit_o:     dc.b "PIT: OPEN",0
s_st_pit_c:     dc.b "PIT: CLOSED",0
s_st_pit_i:     dc.b "PIT: INVISIBLE",0
s_st_teldst:    dc.b "PICK TELEP DEST (ESC:CANCEL)",0
s_st_telok:     dc.b "TELEPORTER WIRED",0
s_st_fw_c:      dc.b "FALSE WALL: CLOSED",0
s_st_fw_o:      dc.b "FALSE WALL: OPEN",0
s_st_stl0:      dc.b "START MUST BE ON L0",0
s_st_strot:     dc.b "START ROTATED",0
s_st_stset:     dc.b "START MOVED",0
s_st_wirdst:    dc.b "PICK TARGET TILE (ESC:CANCEL)",0
s_st_wirok:     dc.b "WIRE CONNECTED!",0
s_st_sign:      dc.b "WALL SIGN PLACED",0
s_st_mir:       dc.b "CHAMPION MIRROR PLACED",0
s_st_fnt:       dc.b "FOUNTAIN PLACED",0
s_st_mon:       dc.b "MONSTER PLACED",0
s_st_item:      dc.b "ITEM PLACED",0
s_st_chest:     dc.b "CHEST (VI+GOLD) PLACED",0
s_st_addfl:     dc.b "NEW FLOOR ADDED",0
s_st_maxfl:     dc.b "MAX 14 FLOORS",0
s_st_sz:        dc.b "FLOOR SIZE: ",0
s_st_dest:      dc.b "DEST: ",0

; Wire preset labels + table (w2, w4, raw_gfx, is_wall)
s_wp1:          dc.b "1 PAD->OPEN",0
s_wp2:          dc.b "2 PAD->TOGGLE",0
s_wp3:          dc.b "3 HIDDEN PAD",0
s_wp4:          dc.b "4 BTN->TOGGLE",0
s_wp5:          dc.b "5 SECRET BTN",0
s_wp6:          dc.b "6 IRON KEYHOLE",0
s_wp7:          dc.b "7 GOLD KEYHOLE",0
s_wp8:          dc.b "8 TURQ KEYHOLE",0
        even
wire_presets:
        dc.l    s_wp1,s_wp2,s_wp3,s_wp4,s_wp5,s_wp6,s_wp7,s_wp8
wire_preset_tbl:
        dc.w    3,$00C0,1,0             ; PAD->OPEN
        dc.w    3,$00D0,1,0             ; PAD->TOGGLE
        dc.w    3,$00C0,$FFFF,0         ; HIDDEN PAD
        dc.w    1,$00D0,51,1            ; BTN->TOGGLE
        dc.w    1,$00D0,7,1             ; SECRET BTN
        dc.w    $5804,$00C4,5,1         ; IRON KEYHOLE
        dc.w    $5C04,$00C4,26,1        ; GOLD KEYHOLE
        dc.w    $5A04,$00C4,27,1        ; TURQ KEYHOLE

; Object menu
s_ob1:          dc.b "1 WALL SIGN",0
s_ob2:          dc.b "2 CHAMP MIRROR",0
s_ob3:          dc.b "3 FOUNTAIN",0
s_ob4:          dc.b "4 MONSTER...",0
s_ob5:          dc.b "5 WEAPON...",0
s_ob6:          dc.b "6 POTION...",0
s_ob7:          dc.b "7 KEY...",0
s_ob8:          dc.b "8 FOOD/GEAR...",0
s_ob9:          dc.b "9 CHEST (VI+COIN)",0
s_ob0:          dc.b "0 CLEAR TILE",0
        even
obj_menu:
        dc.l    s_ob1,s_ob2,s_ob3,s_ob4,s_ob5,s_ob6,s_ob7,s_ob8,s_ob9,s_ob0

; Monster sub-menu
mon_tbl:
        dc.w    6,46, 10,80, 12,100, 16,75, 4,120
        dc.w    7,120, 0,180, 14,137, 15,180, 24,400

; Weapon sub-menu (DB5 w2 = (charges<<10) | id)
wpn_tbl:
        dc.w    $3C02,8,10,16,18,20,23

; Potion sub-menu (DB8 w2 = (id<<8) | power)
pot_tbl:
        dc.w    $0C78,$0D78,$0E8C,$0F64

; Key sub-menu (DB10 w2 = id | $80)
key_tbl:
        dc.w    $89,$8D,$91,$98

; Food/Gear sub-menu (DB10 w2 = id | $80)
food_tbl:
        dc.w    $9D,$9F,$A0,$81,$80,$88

; Tile type names & DB short names
s_tt0:          dc.b "WALL",0
s_tt1:          dc.b "FLOOR",0
s_tt2:          dc.b "PIT",0
s_tt3:          dc.b "STAIRS",0
s_tt4:          dc.b "DOOR",0
s_tt5:          dc.b "TELEP",0
s_tt6:          dc.b "FALSE",0
s_tt7:          dc.b "?",0
        even
tile_type_names:
        dc.l    s_tt0,s_tt1,s_tt2,s_tt3,s_tt4,s_tt5,s_tt6,s_tt7

s_db0:          dc.b "DOOR",0
s_db1:          dc.b "TELE",0
s_db2:          dc.b "TEXT",0
s_db3:          dc.b "ACT ",0
s_db4:          dc.b "MON ",0
s_db5:          dc.b "WPN ",0
s_db6:          dc.b "ARM ",0
s_db7:          dc.b "SCRL",0
s_db8:          dc.b "POT ",0
s_db9:          dc.b "CHST",0
s_db10:         dc.b "MISC",0
s_dbx:          dc.b "ITEM",0
        even
db_short_names:
        dc.l    s_db0,s_db1,s_db2,s_db3,s_db4,s_db5,s_db6,s_db7
        dc.l    s_db8,s_db9,s_db10,s_dbx,s_dbx,s_dbx,s_dbx,s_dbx

        section bss
        even
et_modal_max:   ds.w    1
in_row_count: ds.w 1
in_copy_rows: ds.l 8
et_pitch: ds.w 1
et_mp_h:        ds.w    1
eu_tool:        ds.w    1
eu_wire_mode:   ds.w    1               ; 0=none, 1=wire target, 2=telep dst
eu_wire_preset: ds.w    1
eu_wire_lvl:    ds.w    1
eu_wire_x:      ds.w    1
eu_wire_y:      ds.w    1
eu_mir_pid:     ds.b    1
eu_status_lock: ds.b    1
et_tmp_str:     ds.b    64
et_in_buf:      ds.b    48
et_in_buf2:     ds.b    32
        even
