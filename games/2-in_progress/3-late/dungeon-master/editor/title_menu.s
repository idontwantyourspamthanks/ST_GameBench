; ============================================================================
; editor/title_menu.s — Pre-Door Pixel-Art Title Selector (320x200 ST-Low)
; Loads FILES\TITLE.PI1 (32,034 B) into idle ed_io_buf (0 B extra BSS!).
; Choices (y=114, 135, 156 inside carved stone plinth x=42..277, y=104..182):
;   0: DUNGEON MASTER      -> delete FILES\DMACTIVE.CFG -> Pterm(42) (DM Door)
;   1: CHAOS STRIKES BACK  -> write DMACTIVE.CFG (CSB.DUN, csb_door=1) -> Pterm(42)
;   2: CUSTOM CAMPAIGN     -> switch to MODE_LAUNCHER (existing campaign picker)
; Controls: Up/Down, Enter/Space, 1/2/3, Esc/Q (Pterm(0)), Mouse hover & click
; ============================================================================

TM_ROW_X0       equ     52
TM_ROW_W        equ     216
TM_ROW_H        equ     18
TM_ROW_Y0       equ     114
TM_ROW_PITCH    equ     21

title_menu_run:
        clr.w   cursor_drawn
        clr.b   title_want_quit
        clr.b   title_has_pi1

        ; Load FILES\TITLE.PI1 (32,034 B) into ed_io_buf (idle in MODE_TITLE!)
        clr.w   -(sp)
        pea     s_title_pi1(pc)
        move.w  #$3D,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.s   .tm_fallback
        pea     ed_io_buf
        move.l  #32034,-(sp)
        move.w  d7,-(sp)
        move.w  #$3F,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d6
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        cmpi.l  #32034,d6
        bne.s   .tm_fallback

        ; Apply TITLE.PI1 palette & blit 32,000 B bitmap to ed_screen
        pea     ed_io_buf+2
        move.w  #6,-(sp)                ; Setpalette
        trap    #14
        addq.l  #6,sp
        lea     ed_io_buf+34,a0
        movea.l ed_screen,a1
        move.w  #7999,d0                ; 32,000 / 4 = 8,000 longs
.tm_cp: move.l  (a0)+,(a1)+
        dbf     d0,.tm_cp
        move.b  #1,title_has_pi1
        bra.s   .tm_ready

.tm_fallback:
        moveq   #1,d0
        bsr     gfx_clear

.tm_ready:
        bsr     tm_draw_rows
        move.w  mouse_btn,prev_mbtn
        bsr     cursor_draw

.tm_lp: bsr     wait_vbl
        ; Keyboard handling
        bsr     poll_key
        tst.l   d0
        beq.w   .tm_mouse
        move.b  d0,d6                   ; ascii
        swap    d0
        move.b  d0,d5                   ; scancode
        ; Fold lowercase
        cmpi.b  #'a',d6
        blo.s   .tk_u
        cmpi.b  #'z',d6
        bhi.s   .tk_u
        subi.b  #$20,d6
.tk_u:
        cmpi.b  #$48,d5                 ; Up arrow
        beq.s   .tk_up
        cmpi.b  #$50,d5                 ; Down arrow
        beq.s   .tk_dn
        cmpi.b  #$1C,d5                 ; Enter
        beq.w   .tk_act
        cmpi.b  #$39,d5                 ; Space
        beq.w   .tk_act
        cmpi.b  #'1',d6
        beq.s   .tk_1
        cmpi.b  #'2',d6
        beq.s   .tk_2
        cmpi.b  #'3',d6
        beq.s   .tk_3
        cmpi.b  #'Q',d6
        beq.w   .tk_quit
        cmpi.b  #$01,d5                 ; Esc (scancode)
        beq.w   .tk_quit
        cmpi.b  #$1B,d6                 ; Esc (ascii)
        beq.w   .tk_quit
        bra.w   .tm_mouse

.tk_up: move.w  title_sel,d0
        beq.s   .tu_wrap
        subq.w  #1,d0
        bra.s   .tu_set
.tu_wrap:
        moveq   #2,d0
.tu_set:
        move.w  d0,title_sel
        bsr     cursor_restore
        bsr     tm_draw_rows
        bsr     cursor_draw
        bra.w   .tm_mouse

.tk_dn: move.w  title_sel,d0
        addq.w  #1,d0
        cmpi.w  #3,d0
        blt.s   .td_set
        moveq   #0,d0
.td_set:
        move.w  d0,title_sel
        bsr     cursor_restore
        bsr     tm_draw_rows
        bsr     cursor_draw
        bra.w   .tm_mouse

.tk_1:  clr.w   title_sel
        bra.w   .tk_act
.tk_2:  move.w  #1,title_sel
        bra.w   .tk_act
.tk_3:  move.w  #2,title_sel
        bra.w   .tk_act

.tm_mouse:
        ; Check cursor movement
        move.w  mouse_x,d0
        move.w  mouse_y,d1
        cmp.w   cursor_x,d0
        bne.s   .tmm_mv
        cmp.w   cursor_y,d1
        beq.s   .tmm_btn
.tmm_mv:
        bsr     cursor_draw
        ; Update hover highlight if inside a row
        move.w  mouse_x,d0
        move.w  mouse_y,d1
        bsr     tm_hit_row
        tst.w   d0
        bmi.s   .tmm_btn
        cmp.w   title_sel,d0
        beq.s   .tmm_btn
        move.w  d0,title_sel
        bsr     cursor_restore
        bsr     tm_draw_rows
        bsr     cursor_draw

.tmm_btn:
        move.w  mouse_btn,d0
        move.w  prev_mbtn,d1
        move.w  d0,prev_mbtn
        btst    #1,d0                   ; left button down?
        beq.w   .tm_lp
        btst    #1,d1                   ; rising edge?
        bne.w   .tm_lp
        move.w  mouse_x,d0
        move.w  mouse_y,d1
        bsr     tm_hit_row
        tst.w   d0
        bmi.w   .tm_lp
        move.w  d0,title_sel

.tk_act:
        move.w  title_sel,d0
        beq.s   .act_dm
        cmpi.w  #1,d0
        beq.s   .act_csb
        bra.w   .act_custom

.act_dm:
        ; Row 0: Original Dungeon Master -> delete FILES\DMACTIVE.CFG -> DM Door
        pea     s_cfg_path(pc)
        move.w  #$41,-(sp)              ; Fdelete
        trap    #1
        addq.l  #6,sp
        move.w  #MODE_LAUNCH_DM,app_mode
        rts

.act_csb:
        ; Offer only saves present on the writable drive. A clean first
        ; launch keeps the original two-key route to the Prison door.
        lea     csb_sources(pc),a2
        lea     csb_rows,a3
        lea     csb_paths,a4
        move.l  #s_csb_door,(a3)+
        moveq   #1,d6
        moveq   #7,d7
.scan:  clr.w   -(sp)
        move.l  (a2),-(sp)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi.s   .skip
        move.w  d0,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        move.l  (a2),(a4)+
        move.l  4(a2),(a3)+
        addq.w  #1,d6
.skip:  addq.l  #8,a2
        dbf     d7,.scan
        moveq   #0,d0
        cmpi.w  #1,d6
        beq.w   .csb_write
        bsr     cursor_restore
        pea     ed_palette
        move.w  #6,-(sp)
        trap    #14
        addq.l  #6,sp
        moveq   #0,d0
        bsr     gfx_clear
        lea     s_csb_help(pc),a0
        moveq   #34,d0
        move.w  #170,d1
        moveq   #2,d2
        bsr     gfx_draw_str
        lea     s_csb_choose(pc),a0
.choose:
        lea     csb_rows,a1
        move.w  d6,d0
        bsr     modal_pick_list
        tst.w   d0
        bmi.w   title_menu_run
        beq.w   .csb_write
        subq.w  #1,d0
        lsl.w   #2,d0
        lea     csb_paths,a0
        movea.l (a0,d0.w),a0
        moveq   #1,d0
        moveq   #0,d1                   ; new adventure strips equipment
        bsr     save_imp_path
        lea     s_csb_bad(pc),a0
        tst.l   d0
        bmi.s   .choose
        moveq   #1,d0
.csb_write:
        lea     s_csb_dun_cfg(pc),a0
        lea     s_csb_sav_cfg(pc),a1
        lea     s_csb_map_cfg(pc),a2
        moveq   #0,d1
        moveq   #1,d2
        bsr     write_dmactive_cfg_ex
        tst.l   d0
        bmi.w   title_menu_run
        move.w  #MODE_LAUNCH_DM,app_mode
        rts

.act_custom:
        ; Row 2: Custom Campaign Picker (existing Launcher UI)
        pea     ed_palette
        move.w  #6,-(sp)                ; restore parchment palette
        trap    #14
        addq.l  #6,sp
        bsr     lnch_scan_hd
        move.b  #1,lnch_need_a_scan
        bsr     lnch_preselect_active
        move.w  #MODE_LAUNCHER,app_mode
        rts

.tk_quit:
        move.b  #1,title_want_quit
        move.w  #MODE_QUIT,app_mode
        rts

; tm_hit_row(d0.w=x, d1.w=y) -> d0.w = 0..2 if inside menu row, else -1
tm_hit_row:
        cmpi.w  #TM_ROW_X0,d0
        blt.s   .thr_no
        cmpi.w  #TM_ROW_X0+TM_ROW_W-1,d0
        bgt.s   .thr_no
        cmpi.w  #TM_ROW_Y0,d1
        blt.s   .thr_no
        subi.w  #TM_ROW_Y0,d1
        ext.l   d1
        divu.w  #TM_ROW_PITCH,d1        ; low=row, high=rem
        cmpi.w  #3,d1
        bge.s   .thr_no
        move.l  d1,d0
        swap    d0
        cmpi.w  #TM_ROW_H,d0
        bge.s   .thr_no
        move.w  d1,d0
        rts
.thr_no:
        moveq   #-1,d0
        rts

; tm_draw_rows: restore clean plinth rows y=111..177 from PI1 & draw 3 options
tm_draw_rows:
        movem.l d0-d7/a0-a2,-(sp)
        tst.b   title_has_pi1
        beq.s   .tdr_clr
        ; Restore clean obsidian plinth slice y=111..177 from ed_io_buf+34
        lea     ed_io_buf+34+111*160,a0
        movea.l ed_screen,a1
        lea     111*160(a1),a1
        move.w  #(67*40)-1,d0           ; 67 rows * 160 B / 4 = 2,680 longs
.tdr_rst:
        move.l  (a0)+,(a1)+
        dbf     d0,.tdr_rst
        bra.s   .tdr_loop
.tdr_clr:
        move.w  #TM_ROW_X0,d0
        move.w  #TM_ROW_Y0-2,d1
        move.w  #TM_ROW_W,d2
        move.w  #68,d3
        moveq   #0,d4
        bsr     gfx_fill_rect

.tdr_loop:
        moveq   #0,d7                   ; row 0..2
.tdr_r:
        move.w  d7,d1
        mulu.w  #TM_ROW_PITCH,d1
        addi.w  #TM_ROW_Y0,d1           ; row top y

        ; Selected row gets subtle glowing gold frame & deep midnight/umber highlight
        cmp.w   title_sel,d7
        bne.s   .tdr_unsel
        move.w  #TM_ROW_X0,d0
        move.w  #TM_ROW_W,d2
        move.w  #TM_ROW_H,d3
        moveq   #1,d4                   ; deep midnight fill
        cmpi.w  #0,d7
        bne.s   .tdr_sf1
        moveq   #5,d4                   ; warm umber highlight for DM
        bra.s   .tdr_sbox
.tdr_sf1:
        cmpi.w  #1,d7
        bne.s   .tdr_sbox
        moveq   #11,d4                  ; deep crimson highlight for CSB
.tdr_sbox:
        moveq   #14,d5                  ; bright gold outline
        bsr     gfx_draw_box
        bra.s   .tdr_gem

.tdr_unsel:
        ; Subtle recessed dark border on unselected rows
        move.w  #TM_ROW_X0,d0
        move.w  #TM_ROW_W,d2
        move.w  #TM_ROW_H,d3
        moveq   #0,d4
        moveq   #5,d5
        bsr     gfx_draw_box

.tdr_gem:
        ; Draw crisp 9x9 diamond gem at (TM_ROW_X0 + 13, y + 8)
        lea     tm_gem_pals(pc),a0
        move.w  d7,d0
        lsl.w   #2,d0
        adda.w  d0,a0                   ; (outline, dark, bright, glint)
        move.w  #TM_ROW_X0+13,d0
        move.w  d1,d2
        addi.w  #9,d2
        move.w  d1,-(sp)
        move.w  d2,d1
        bsr     tm_draw_gem
        move.w  (sp)+,d1

        ; Draw label text (shifted 1px shadow + bright foreground)
        lea     tm_labels(pc),a1
        move.w  d7,d0
        lsl.w   #2,d0
        movea.l (a1,d0.w),a0
        move.w  #TM_ROW_X0+28,d0
        move.w  d1,d3
        addq.w  #5,d3                   ; vertical center
        moveq   #8,d2                   ; unselected: warm sandstone
        cmp.w   title_sel,d7
        bne.s   .tdr_txt
        moveq   #15,d2                  ; selected: crisp white!
.tdr_txt:
        move.w  d3,d1
        bsr     gfx_draw_str

        addq.w  #1,d7
        cmpi.w  #3,d7
        blt.w   .tdr_r
        movem.l (sp)+,d0-d7/a0-a2
        rts

; tm_draw_gem(d0.w=cx, d1.w=cy, a0=pal4: outline, dark, bright, glint)
tm_draw_gem:
        movem.l d0-d7/a0,-(sp)
        move.w  d0,d6                   ; cx
        move.w  d1,d7                   ; cy
        moveq   #-4,d5                  ; dy
.tg_y:  moveq   #-4,d4                  ; dx
.tg_x:  move.w  d4,d2
        bpl.s   .tg_ax
        neg.w   d2
.tg_ax: move.w  d5,d3
        bpl.s   .tg_ay
        neg.w   d3
.tg_ay: add.w   d3,d2                   ; |dx| + |dy|
        cmpi.w  #4,d2
        bgt.s   .tg_nx
        beq.s   .tg_c0
        cmpi.w  #-1,d4
        bne.s   .tg_nf
        cmpi.w  #-1,d5
        bne.s   .tg_nf
        move.b  3(a0),d2                ; specular glint
        bra.s   .tg_pl
.tg_nf: move.w  d4,d3
        add.w   d5,d3
        ble.s   .tg_br
        move.b  1(a0),d2                ; lower-right dark facet
        bra.s   .tg_pl
.tg_br: move.b  2(a0),d2                ; upper-left bright facet
        bra.s   .tg_pl
.tg_c0: move.b  (a0),d2                 ; black outline
.tg_pl: andi.w  #$00FF,d2
        move.w  d6,d0
        add.w   d4,d0
        move.w  d7,d1
        add.w   d5,d1
        bsr     gfx_put_pixel
.tg_nx: addq.w  #1,d4
        cmpi.w  #4,d4
        ble.s   .tg_x
        addq.w  #1,d5
        cmpi.w  #4,d5
        ble.s   .tg_y
        movem.l (sp)+,d0-d7/a0
        rts

        section data
        even
s_title_pi1:    dc.b "FILES\TITLE.PI1",0
s_csb_dun_cfg:  dc.b "CUSTOM\CSB.DUN",0
s_csb_sav_cfg:  dc.b "CUSTOM\CSB.SAV",0
s_csb_map_cfg:  dc.b "CUSTOM\CSB.MAP",0
s_tm_dm:        dc.b "1. DUNGEON MASTER",0
s_tm_csb:       dc.b "2. CHAOS STRIKES BACK",0
s_tm_cust:      dc.b "3. CUSTOM CAMPAIGN",0
        even
tm_gem_pals:
        dc.b    0,9,10,15               ; DM: emerald
        dc.b    0,11,12,15              ; CSB: crimson ruby
        dc.b    0,13,14,15              ; Custom: bright gold/amber
tm_labels:
        dc.l    s_tm_dm,s_tm_csb,s_tm_cust

        section bss
        even
title_sel:      ds.w    1
title_has_pi1:  ds.b    1
title_want_quit: ds.b   1
        even

        section data
        even
csb_sources:
        dc.l    s_pr1,s_pr1_label,s_pr2,s_pr2_label,s_pr3,s_pr3_label,s_pr4,s_pr4_label
        dc.l    s_dmgame_path,s_dm1_label,s_dm2,s_dm2_label,s_dm3,s_dm3_label,s_dm4,s_dm4_label
s_csb_help:   dc.b "CHOOSE PARTY THEN CHAOS AT THE DOOR. ESC BACK",0
s_csb_choose: dc.b "NEW ADVENTURE / NO GEAR",0
s_csb_bad:    dc.b "SAVE UNAVAILABLE - TRY AGAIN",0
s_csb_door:   dc.b "0 PRISON / RESUME / QUICK",0
s_pr1: dc.b "FILES\CUSTOM\CSBPRIS.SAV",0
s_pr1_label: dc.b "1 IMPORT PRISON SLOT 1",0
s_dm1_label: dc.b "5 IMPORT DM SLOT 1",0
s_pr2: dc.b "FILES\CUSTOM\CSBPRIS2.SAV",0
s_dm2: dc.b "FILES\DMGAME2.DAT",0
s_pr2_label: dc.b "2 IMPORT PRISON SLOT 2",0
s_dm2_label: dc.b "6 IMPORT DM SLOT 2",0
s_pr3: dc.b "FILES\CUSTOM\CSBPRIS3.SAV",0
s_dm3: dc.b "FILES\DMGAME3.DAT",0
s_pr3_label: dc.b "3 IMPORT PRISON SLOT 3",0
s_dm3_label: dc.b "7 IMPORT DM SLOT 3",0
s_pr4: dc.b "FILES\CUSTOM\CSBPRIS4.SAV",0
s_dm4: dc.b "FILES\DMGAME4.DAT",0
s_pr4_label: dc.b "4 IMPORT PRISON SLOT 4",0
s_dm4_label: dc.b "8 IMPORT DM SLOT 4",0

        section bss
        even
csb_rows:  ds.l  9
csb_paths: ds.l  8
