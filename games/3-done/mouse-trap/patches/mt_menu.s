; =============================================================================
; Mouse Trap Enhanced: Title Menu Overlay, Level Pack Browser & 5x7 UI Toolkit
; Included by patches/mt_patch.s before `section bss`.
; =============================================================================

MENU_X          equ     64              ; 16-px aligned (4 groups in from left)
MENU_W          equ     112             ; 7 groups = 56 bytes/line
MENU_H          equ     11              ; 11 lines per menu box
MENU_STRIDE     equ     56
MENU_BOX_BYTES  equ     MENU_H*MENU_STRIDE      ; 616 bytes per box
MENU_COUNT      equ     4
MENU_Y0         equ     60
MENU_Y1         equ     75
MENU_Y2         equ     90
MENU_Y3         equ     105

PACK_MAX        equ     24              ; max .MTL files listed in browser
PACK_NAME_LEN   equ     16
PACK_PATH_LEN   equ     40
PACK_ENT_SIZE   equ     64              ; name(16) + path(40) + lvls(w) + size_kb(w) + pad(4)

; ---- [36] & [38] Title screen credit ($01b4 / $0140) -------------------------
hook_title_credit1:
        bsr.s   draw_title_credit
        move.w  #$2010,d7
        jmp     ORIG+$24a0

hook_title_credit:
        bsr.s   draw_title_credit
        move.w  #$4010,d7
        jmp     ORIG+$24a0

draw_title_credit:
        movem.l d0-d7/a0-a2,-(sp)
        movea.l #$38202,a0              ; MOUSE.PI1 palette (16 words)
        bsr     find_palette_cols       ; d3=brightest, d4=2nd brightest, d5=darkest
        movea.l #$78000,a0
        move.w  #84,d0
        move.w  #190,d1
        move.w  #152,d2
        move.w  #9,d3                   ; height 9
        move.w  d5,d4                   ; darkest colour backdrop
        move.w  #160,d7
        bsr     ui_fill_rect
        movea.l #$38202,a0
        bsr     find_palette_cols
        movea.l #$78000,a0
        move.w  #88,d0
        move.w  #191,d1
        move.w  d3,d2                   ; brightest colour
        move.w  #160,d7
        lea     str_credit(pc),a1
        bsr     ui_draw_str
        movem.l (sp)+,d0-d7/a0-a2
        rts

; ---- [34] Game start level ($1592: move.w #$27,$1736.l) ---------------------
hook_game_start:
        move.w  #39,ORIG+$1736
        tst.b   ed_test_mode
        beq.s   .chk_c
        move.w  ed_test_lvl,ORIG+$1736
        rts
.chk_c: tst.b   pack_custom
        beq.s   .ok
        clr.w   ORIG+$1736
.ok:    rts

; ---- [35] Next level ($1604: subq.w #1,$1736 / bmi $161a) --------------------
hook_next_level:
        tst.b   pack_custom
        bne.s   .cust
        subq.w  #1,ORIG+$1736
        bmi.s   .wrap
        jmp     ORIG+$160e
.wrap:  jmp     ORIG+$161a
.cust:  addq.w  #1,ORIG+$1736
        movea.l lvl_src,a0
        move.w  ORIG+$1736,d0
        cmp.w   6(a0),d0
        bcc.s   .wrap
        jmp     ORIG+$160e

; ---- [43] In-game keys ($17a4: bsr $1c00 / cmp.w #$1b,d0) ------------------
; L / Tab opens the in-game level selector for the active pack / campaign.
hook_ingame_keys:
        jsr     ORIG+$1c00
        cmpi.w  #$4c,d0                 ; 'L'
        beq.s   .lvl_sel
        cmpi.w  #$6c,d0                 ; 'l'
        beq.s   .lvl_sel
        cmpi.w  #$09,d0                 ; Tab
        beq.s   .lvl_sel
        cmpi.w  #$1b,d0
        jmp     ORIG+$17ac
.lvl_sel:
        bsr.w   menu_level_select       ; -> d0 >= 0 (new $1736 level), or -1 (cancelled)
        tst.w   d0
        bmi.s   .resume
        move.w  d0,ORIG+$1736
        clr.b   ORIG+$079a
        addq.l  #4,sp                   ; pop return to $15c4
        jmp     ORIG+$159e              ; build & start selected level immediately
.resume:
        moveq   #1,d0                   ; Z=0 -> continue current level
        rts

; ---- In-Game Level Selector Modal -------------------------------------------
; Lets the player jump to any level in the active pack (Lost / Custom / Main).
; Returns d0.w = target ORIG+$1736 index, or -1 if cancelled with Esc.
menu_level_select:
        movem.l d1-d7/a0-a6,-(sp)
        lea     saved_pal,a0
        lea     $ffff8240.w,a1
        moveq   #15,d0
.spal:  move.w  (a1)+,(a0)+
        dbra    d0,.spal
        move.b  pend_on,ls_pend
        move.b  disp_on,ls_disp

        move.w  sr,-(sp)
        ori.w   #$0700,sr
        move.b  #$80,$ffff8203.w
        move.b  #$07,$ffff8201.w
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
        sf      pend_on
        sf      disp_on
        move.w  (sp)+,sr
        move.w  ORIG+$18c,d0
.wv:    cmp.w   ORIG+$18c,d0
        beq.s   .wv
        lea     ui_pal(pc),a0
        lea     $ffff8240.w,a1
        moveq   #15,d0
.lpal:  move.w  (a0)+,(a1)+
        dbra    d0,.lpal

        movea.l lvl_src,a0
        move.w  6(a0),d0                ; total levels in active .MTL
        move.w  d0,ls_count
        move.w  ORIG+$1736,d1
        tst.b   pack_custom
        bne.s   .sel_ok
        sub.w   d1,d0
        subq.w  #1,d0
        move.w  d0,d1
.sel_ok:
        tst.w   d1
        bpl.s   .s0
        moveq   #0,d1
.s0:    cmp.w   ls_count,d1
        blt.s   .s1
        move.w  ls_count,d1
        subq.w  #1,d1
.s1:    move.w  d1,ls_sel
        subq.w  #5,d1
        bpl.s   .sc0
        moveq   #0,d1
.sc0:   move.w  ls_count,d2
        subi.w  #11,d2
        bmi.s   .sc1
        cmp.w   d2,d1
        ble.s   .sc2
        move.w  d2,d1
        bra.s   .sc2
.sc1:   moveq   #0,d1
.sc2:   move.w  d1,ls_scroll

        bsr     menu_poll_keys
        move.w  d0,menu_prev_btn
        st      pb_dirty

.loop:  tst.b   pb_dirty
        beq.s   .poll
        sf      pb_dirty
        bsr     ls_render
.poll:  move.w  ORIG+$18c,d0
.wv2:   cmp.w   ORIG+$18c,d0
        beq.s   .wv2
        bsr     menu_read_nav
        btst    #5,d0                   ; Esc -> resume
        bne.w   .cancel
        btst    #4,d0                   ; Space / Return / Fire -> jump!
        bne.w   .pick
        btst    #0,d0                   ; Up
        beq.s   .k_dn
        tst.w   ls_sel
        beq.s   .k_dn
        subq.w  #1,ls_sel
        move.w  ls_sel,d1
        cmp.w   ls_scroll,d1
        bge.s   .k_d1
        move.w  d1,ls_scroll
.k_d1:  st      pb_dirty
.k_dn:  btst    #1,d0                   ; Down
        beq.s   .k_lt
        move.w  ls_sel,d1
        addq.w  #1,d1
        cmp.w   ls_count,d1
        bcc.s   .k_lt
        move.w  d1,ls_sel
        move.w  ls_scroll,d2
        addi.w  #10,d2
        cmp.w   d2,d1
        ble.s   .k_d2
        subi.w  #10,d1
        move.w  d1,ls_scroll
.k_d2:  st      pb_dirty
.k_lt:  btst    #2,d0                   ; Left -> page up 10
        beq.s   .k_rt
        move.w  ls_sel,d1
        subi.w  #10,d1
        bpl.s   .p_ok
        moveq   #0,d1
        bra.s   .p_ok
.k_rt:  btst    #3,d0                   ; Right -> page down 10
        beq.w   .loop
        move.w  ls_sel,d1
        addi.w  #10,d1
        cmp.w   ls_count,d1
        blt.s   .p_ok
        move.w  ls_count,d1
        subq.w  #1,d1
.p_ok:  move.w  d1,ls_sel
        subq.w  #5,d1
        bpl.s   .ps0
        moveq   #0,d1
.ps0:   move.w  ls_count,d2
        subi.w  #11,d2
        bmi.s   .ps1
        cmp.w   d2,d1
        ble.s   .ps2
        move.w  d2,d1
        bra.s   .ps2
.ps1:   moveq   #0,d1
.ps2:   move.w  d1,ls_scroll
        st      pb_dirty
        bra.w   .loop

.pick:  move.w  ls_sel,d0
        tst.b   pack_custom
        bne.s   .pk_out
        move.w  ls_count,d1
        sub.w   d0,d1
        subq.w  #1,d1
        move.w  d1,d0
.pk_out:
        bra.s   .rest_pal

.cancel:
        tst.b   scroll
        bne.s   .c_scr
        movea.l #$70000,a0
        movea.l #$78000,a1
        move.w  #7999,d0
.cp_fb: move.l  (a0)+,(a1)+
        dbra    d0,.cp_fb
.c_scr: move.w  sr,-(sp)
        ori.w   #$0700,sr
        move.b  ORIG+$4e28,$ffff8203.w
        move.b  ORIG+$4e27,$ffff8201.w
        move.b  ls_pend,pend_on
        move.b  ls_disp,disp_on
        move.w  (sp)+,sr
        moveq   #-1,d0
.rest_pal:
        move.l  d0,-(sp)
        lea     saved_pal,a0
        lea     $ffff8240.w,a1
        moveq   #15,d1
.rpal:  move.w  (a0)+,(a1)+
        dbra    d1,.rpal
        move.l  (sp)+,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts

ls_render:
        movem.l d0-d7/a0-a3,-(sp)
        movea.l #$78000,a0
        move.w  #160,d7
        movea.l a0,a1
        move.w  #$1f3f,d0
.clr:   clr.l   (a1)+
        dbra    d0,.clr

        ; Header bar
        moveq   #8,d0
        moveq   #4,d1
        move.w  #304,d2
        moveq   #16,d3
        moveq   #2,d4
        moveq   #1,d5
        bsr     ui_draw_box
        moveq   #16,d0
        moveq   #9,d1
        moveq   #3,d2
        lea     str_ls_hdr(pc),a1
        bsr     ui_draw_str

        ; List frame (y=26, h=132)
        moveq   #8,d0
        moveq   #26,d1
        move.w  #304,d2
        move.w  #132,d3
        moveq   #2,d4
        moveq   #1,d5
        bsr     ui_draw_box

        moveq   #0,d6                   ; row 0..10
.row:   move.w  ls_scroll,d0
        add.w   d6,d0
        cmp.w   ls_count,d0
        bcc.w   .foot
        move.w  d6,d1
        mulu    #11,d1
        addi.w  #30,d1
        cmp.w   ls_sel,d0
        bne.s   .nsel
        movem.w d0-d1,-(sp)
        moveq   #10,d0
        move.w  #300,d2
        moveq   #10,d3
        moveq   #4,d4
        bsr     ui_fill_rect
        movem.w (sp)+,d0-d1
.nsel:  move.w  d0,d3                   ; row index
        ; Format "NN  <16-char name>" into tmp_str
        lea     tmp_str,a3
        move.w  d3,d4
        addq.w  #1,d4
        bsr     fmt_u2
        move.b  #' ',(a3)+
        move.b  #' ',(a3)+
        move.w  d3,d4
        tst.b   pack_custom
        bne.s   .idx_ok
        move.w  ls_count,d4
        sub.w   d3,d4
        subq.w  #1,d4
.idx_ok:
        movea.l lvl_src,a2
        lsl.w   #2,d4
        move.l  8(a2,d4.w),d4           ; level body offset
        adda.l  d4,a2
        addq.l  #4,a2                   ; +4 = 16-byte ASCII name
        moveq   #15,d4
.cp_nm: move.b  (a2)+,d5
        beq.s   .nm_end
        move.b  d5,(a3)+
        dbra    d4,.cp_nm
.nm_end:
        clr.b   (a3)
        moveq   #16,d0
        addq.w  #2,d1
        moveq   #3,d2
        cmp.w   ls_scroll,d3
        blt.s   .dc
        cmp.w   ls_sel,d3
        bne.s   .dc
        moveq   #0,d2                   ; dark text on gold highlight
.dc:    lea     tmp_str,a1
        bsr     ui_draw_str
        addq.w  #1,d6
        cmpi.w  #11,d6
        blt.w   .row

.foot:  moveq   #8,d0
        move.w  #166,d1
        move.w  #304,d2
        moveq   #20,d3
        moveq   #2,d4
        moveq   #1,d5
        bsr     ui_draw_box
        moveq   #16,d0
        move.w  #172,d1
        moveq   #5,d2
        lea     str_ls_ftr(pc),a1
        bsr     ui_draw_str
        movem.l (sp)+,d0-d7/a0-a3
        rts

str_ls_hdr: dc.b "SELECT LEVEL (UP/DN, FIRE=GO)",0
str_ls_ftr: dc.b "UP/DN=MOVE  LT/RT=PAGE  ESC=BACK",0
        even

; ---- [37] IKBD byte ($7cea: tst.b $7c10 / bne $7d7a) -------------------------
hook_ikbd_byte:
        tst.b   mouse_on
        beq.w   .orig
        move.b  m_state,d1
        beq.s   .idle
        cmpi.b  #1,d1
        beq.s   .dx
        ; d1 == 2: signed dy
        ext.w   d0
        add.w   mouse_y,d0
        bpl.s   .y0
        moveq   #0,d0
.y0:    cmpi.w  #199,d0
        ble.s   .y1
        move.w  #199,d0
.y1:    move.w  d0,mouse_y
        clr.b   m_state
        rts
.dx:    ext.w   d0
        add.w   mouse_x,d0
        bpl.s   .x0
        moveq   #0,d0
.x0:    cmpi.w  #319,d0
        ble.s   .x1
        move.w  #319,d0
.x1:    move.w  d0,mouse_x
        move.b  #2,m_state
        rts
.idle:  tst.b   ORIG+$7c10
        bne.s   .cont
        cmpi.b  #$f8,d0
        bcs.s   .norm
        cmpi.b  #$fb,d0
        bhi.s   .norm
        andi.w  #3,d0
        move.b  d0,mouse_btn
        st      mouse_moved
        move.b  #1,m_state
        rts
.orig:  tst.b   ORIG+$7c10
        bne.s   .cont
.norm:  jmp     ORIG+$7cf4
.cont:  jmp     ORIG+$7d7a

mouse_enable:
        movem.l d0/d2/a0,-(sp)
        move.w  #128,mouse_x
        move.w  #88,mouse_y
        clr.b   mouse_btn
        clr.b   m_state
        sf      mouse_moved
        st      mouse_on
        moveq   #$08,d0                 ; IKBD: relative mouse mode
        jsr     ORIG+$7da4
        movem.l (sp)+,d0/d2/a0
        rts

mouse_disable:
        movem.l d0/d2/a0,-(sp)
        sf      mouse_on
        clr.b   m_state
        clr.b   mouse_btn
        moveq   #$12,d0                 ; IKBD: disable mouse
        jsr     ORIG+$7da4
        movem.l (sp)+,d0/d2/a0
        rts

; ---- [39] After game loop ($0166: bsr $157c / bra $126) ----------------------
hook_after_game:
.play:  jsr     ORIG+$157c
        tst.b   ed_test_mode
        beq.s   .normal
        sf      ed_test_mode
        bsr.w   mouse_enable
        moveq   #1,d0                   ; resume from [TEST]
        move.w  ed_test_lvl,d1
        bsr.w   launch_editor
        tst.w   d0
        beq.s   .ed_done
        st      ed_test_mode
        move.w  d1,ed_test_lvl
        st      pack_custom
        st      lvl_dirty
        sf      menu_drawn
        sf      menu_drawn+1
        sf      cur_drawn
        sf      cur_drawn+1
        bsr.w   mouse_disable
        bra.s   .play
.ed_done:
        bsr.w   mouse_disable
        tst.b   lvl_dirty
        beq.s   .normal
        bsr.w   gemdos_load_main
        sf      lvl_dirty
        sf      pack_custom
.normal:
        jmp     ORIG+$126

; ---- [33] Attract mode menu & input ($1780: bsr $1c00 / cmp.w #$20,d0) -------
; Returns Z=1 to exit attract mode and start game, Z=0 to continue attract mode.
hook_attract_menu:
        tst.b   ed_test_mode
        beq.s   .chk_act
        sf      ed_test_mode
        movem.l d1-d7/a0-a6,-(sp)
        bsr.w   mouse_enable
        moveq   #1,d0                   ; resume from [TEST]
        move.w  ed_test_lvl,d1
        bra.w   .ed_enter
.chk_act:
        tst.b   menu_active
        bne.s   .on
        st      menu_active
        st      menu_rebuild
        sf      menu_drawn
        sf      menu_drawn+1
        sf      cur_drawn
        sf      cur_drawn+1
        bsr.w   mouse_enable
        bsr     menu_poll_keys          ; sync prev key state so held Space doesn't double-fire
        move.w  d0,menu_prev_btn
.on:    movem.l d1-d7/a0-a6,-(sp)
        ; Hover detection from mouse movement
        move.w  mouse_x,d0
        move.w  mouse_y,d1
        cmp.w   menu_prev_mx,d0
        bne.s   .moved
        cmp.w   menu_prev_my,d1
        beq.s   .no_mv
.moved: move.w  d0,menu_prev_mx
        move.w  d1,menu_prev_my
        bsr     menu_hit_test           ; -> d2 = 0..2 or -1
        bmi.s   .no_mv
        cmp.b   menu_sel,d2
        beq.s   .no_mv
        move.b  d2,menu_sel
        st      menu_rebuild
.no_mv:
        ; Keyboard / joystick navigation
        bsr     menu_read_nav           ; d0 = edge bits: 0=up,1=down,4=fire/act, 8=1,9=2,10=3
.k1:    btst    #8,d0
        beq.s   .k2
        move.b  #0,menu_sel
        st      menu_rebuild
        bra.w   .act
.k2:    btst    #9,d0
        beq.s   .k3
        move.b  #1,menu_sel
        st      menu_rebuild
        bra.w   .act
.k3:    btst    #10,d0
        beq.s   .k4
        move.b  #2,menu_sel
        st      menu_rebuild
        bra.w   .act
.k4:    btst    #11,d0
        beq.s   .kup
        move.b  #3,menu_sel
        st      menu_rebuild
        bra.w   .act
.kup:   btst    #0,d0
        beq.s   .kdn
        move.b  menu_sel,d1
        subq.b  #1,d1
        bpl.s   .su
        moveq   #3,d1
.su:    move.b  d1,menu_sel
        st      menu_rebuild
.kdn:   btst    #1,d0
        beq.s   .kfire
        move.b  menu_sel,d1
        addq.b  #1,d1
        cmpi.b  #4,d1
        bcs.s   .sd
        moveq   #0,d1
.sd:    move.b  d1,menu_sel
        st      menu_rebuild
.kfire: btst    #4,d0
        bne.s   .act
        ; Left mouse click on a menu box
        move.b  mouse_btn,d1
        move.b  menu_prev_mbtn,d2
        move.b  d1,menu_prev_mbtn
        andi.b  #2,d1                   ; bit 1 = left button in IKBD relative header
        beq.w   .stay
        andi.b  #2,d2
        bne.w   .stay
        move.w  mouse_x,d0
        move.w  mouse_y,d1
        bsr     menu_hit_test
        bmi.w   .stay
        move.b  d2,menu_sel
        st      menu_rebuild
.act:   move.b  menu_sel,d0
        beq.w   .start_main
        cmpi.b  #1,d0
        beq.w   .start_lost
        cmpi.b  #2,d0
        beq.w   .do_pack
        ; Selection 3: Level Editor (MTEDIT.BIN)
        sf      two_player
        moveq   #0,d0
        moveq   #0,d1
.ed_enter:
        bsr     launch_editor           ; -> d0 = 1 if [TEST], 0 if exit
        tst.w   d0
        beq.s   .ed_exit
        st      ed_test_mode
        move.w  d1,ed_test_lvl
        st      pack_custom
        st      lvl_dirty
        sf      menu_active
        sf      menu_drawn
        sf      menu_drawn+1
        sf      cur_drawn
        sf      cur_drawn+1
        bsr     mouse_disable
        movem.l (sp)+,d1-d7/a0-a6
        moveq   #0,d0                   ; Z=1 -> launch [TEST] level
        rts
.ed_exit:
        tst.b   lvl_dirty
        beq.w   .stay_redraw
        bsr     gemdos_load_main
        sf      lvl_dirty
        sf      pack_custom
        bra.w   .stay_redraw
.start_main:
        tst.b   lvl_dirty
        beq.s   .m_ok
        bsr     gemdos_load_main
        sf      lvl_dirty
.m_ok:  sf      pack_custom
        bra.s   .pick_players
.start_lost:
        bsr     gemdos_load_lost        ; -> d0 = 1 if loaded, 0 if missing
        tst.w   d0
        beq.w   .stay_redraw
        st      pack_custom
        st      lvl_dirty
.pick_players:
        bsr     .restore_cur_scr
        bsr     menu_player_select      ; -> d0 = 1 if started, 0 if cancelled
        tst.w   d0
        bne.s   .go_start
        tst.b   lvl_dirty
        beq.w   .stay_redraw
        bsr     gemdos_load_main
        sf      lvl_dirty
        sf      pack_custom
        bra.w   .stay_redraw
.go_start:
        sf      menu_active
        bsr     mouse_disable
        moveq   #$14,d0                 ; IKBD: joystick event mode (both DB9 ports)
        jsr     ORIG+$7da4
        movem.l (sp)+,d1-d7/a0-a6
        moveq   #0,d0                   ; Z=1 -> exit attract mode & start game
        rts
.do_pack:
        bsr     pack_browser            ; -> d0 = 1 if pack loaded, 0 if cancelled
        tst.w   d0
        beq.s   .stay_redraw
        st      pack_custom
        st      lvl_dirty
        bra.s   .pick_players
.restore_cur_scr:
        sf      menu_drawn
        sf      menu_drawn+1
        sf      cur_drawn
        sf      cur_drawn+1
        rts
.stay_redraw:
        sf      menu_drawn
        sf      menu_drawn+1
        sf      cur_drawn
        sf      cur_drawn+1
        st      menu_rebuild
        move.w  ORIG+$1736,d0
        jsr     ORIG+$14ac              ; rebuild current attract level cleanly
.stay:  movem.l (sp)+,d1-d7/a0-a6
        moveq   #1,d0                   ; Z=0 -> keep running attract mode
        rts

; Hit test (d0=x, d1=y) against the 4 menu boxes -> d2 = 0..3 or -1.
menu_hit_test:
        cmpi.w  #MENU_X,d0
        blt.s   .no
        cmpi.w  #MENU_X+MENU_W,d0
        bge.s   .no
        cmpi.w  #MENU_Y0,d1
        blt.s   .no
        cmpi.w  #MENU_Y0+MENU_H,d1
        blt.s   .b0
        cmpi.w  #MENU_Y1,d1
        blt.s   .no
        cmpi.w  #MENU_Y1+MENU_H,d1
        blt.s   .b1
        cmpi.w  #MENU_Y2,d1
        blt.s   .no
        cmpi.w  #MENU_Y2+MENU_H,d1
        blt.s   .b2
        cmpi.w  #MENU_Y3,d1
        blt.s   .no
        cmpi.w  #MENU_Y3+MENU_H,d1
        blt.s   .b3
.no:    moveq   #-1,d2
        rts
.b0:    moveq   #0,d2
        rts
.b1:    moveq   #1,d2
        rts
.b2:    moveq   #2,d2
        rts
.b3:    moveq   #3,d2
        rts

; Poll keyboard & joystick 1 -> d0 bitmask (0=up,1=dn,2=lt,3=rt,4=act,5=esc,6=tab,8=1,9=2,10=3)
menu_poll_keys:
        movem.l d1/a0,-(sp)
        moveq   #0,d0
        lea     ORIG+$7e28,a0           ; scancode keydown array
        tst.b   $48(a0)                 ; Up
        beq.s   .n_up
        bset    #0,d0
.n_up:  tst.b   $50(a0)                 ; Down
        beq.s   .n_dn
        bset    #1,d0
.n_dn:  tst.b   $4b(a0)                 ; Left
        beq.s   .n_lt
        bset    #2,d0
.n_lt:  tst.b   $4d(a0)                 ; Right
        beq.s   .n_rt
        bset    #3,d0
.n_rt:  tst.b   $39(a0)                 ; Space
        bne.s   .y_ac
        tst.b   $1c(a0)                 ; Return
        bne.s   .y_ac
        tst.b   $72(a0)                 ; Keypad Enter
        beq.s   .n_ac
.y_ac:  bset    #4,d0
.n_ac:  tst.b   $01(a0)                 ; Esc
        beq.s   .n_es
        bset    #5,d0
.n_es:  tst.b   $0f(a0)                 ; Tab
        beq.s   .n_tb
        bset    #6,d0
.n_tb:  tst.b   $02(a0)                 ; '1'
        beq.s   .n_1
        bset    #8,d0
.n_1:   tst.b   $03(a0)                 ; '2'
        beq.s   .n_2
        bset    #9,d0
.n_2:   tst.b   $04(a0)                 ; '3'
        beq.s   .n_3
        bset    #10,d0
.n_3:   tst.b   $05(a0)                 ; '4'
        beq.s   .n_4
        bset    #11,d0
.n_4:   move.b  ORIG+$7c5a,d1           ; Joystick 1
        btst    #0,d1
        beq.s   .j_dn
        bset    #0,d0
.j_dn:  btst    #1,d1
        beq.s   .j_lt
        bset    #1,d0
.j_lt:  btst    #2,d1
        beq.s   .j_rt
        bset    #2,d0
.j_rt:  btst    #3,d1
        beq.s   .j_fi
        bset    #3,d0
.j_fi:  btst    #7,d1
        beq.s   .done
        bset    #4,d0
.done:  movem.l (sp)+,d1/a0
        rts

menu_read_nav:
        bsr.w   menu_poll_keys
        move.w  menu_prev_btn,d1
        move.w  d0,menu_prev_btn
        not.w   d1
        and.w   d1,d0
        rts

; ---- Menu overlay render / save / restore over attract playfield -------------
; Pre-renders the 3 boxes into menu_img when menu_sel or lvl_cur changed.
menu_ensure_img:
        move.l  lvl_cur,d0
        cmp.l   menu_last_lvl,d0
        bne.s   .build
        tst.b   menu_rebuild
        beq.w   .ok
.build: move.l  d0,menu_last_lvl
        sf      menu_rebuild
        movem.l d0-d7/a0-a2,-(sp)
        lea     lvl_rec+$20,a0          ; current level's 16-word palette
        bsr     find_palette_cols       ; d3 = fg, d4 = hi, d5 = darkest bg
        move.w  d3,menu_col_fg
        move.w  d4,menu_col_hi
        move.w  d5,menu_col_bg
        moveq   #0,d6                   ; box index 0..2
        lea     menu_img,a2
.box:   move.w  menu_col_fg,d4          ; border colour
        move.w  menu_col_fg,d5          ; text colour
        cmp.b   menu_sel,d6
        bne.s   .drawb
        move.w  menu_col_hi,d4
        move.w  menu_col_hi,d5
.drawb: move.w  d5,-(sp)
        movea.l a2,a0
        moveq   #0,d0
        moveq   #0,d1
        move.w  #MENU_W,d2
        move.w  #MENU_H,d3
        move.w  menu_col_bg,d5          ; solid darkest fill
        move.w  #MENU_STRIDE,d7
        bsr     ui_draw_box
        move.w  (sp)+,d5
.txt:   lea     menu_strs(pc),a1
        move.w  d6,d0
        add.w   d0,d0
        adda.w  (a1,d0.w),a1
        movea.l a2,a0
        moveq   #14,d0                  ; 14..103 inside 112 px
        cmp.b   menu_sel,d6
        bne.s   .drt
        ; draw '>' indicator
        move.w  d0,-(sp)
        moveq   #5,d0
        moveq   #2,d1
        move.w  d5,d2
        move.w  #MENU_STRIDE,d7
        lea     str_arrow(pc),a1
        bsr     ui_draw_str
        move.w  (sp)+,d0
        lea     menu_strs(pc),a1
        move.w  d6,d1
        add.w   d1,d1
        adda.w  (a1,d1.w),a1
.drt:   moveq   #2,d1
        move.w  d5,d2
        move.w  #MENU_STRIDE,d7
        bsr     ui_draw_str
        adda.w  #MENU_BOX_BYTES,a2
        addq.w  #1,d6
        cmpi.w  #MENU_COUNT,d6
        blt.w   .box
        movem.l (sp)+,d0-d7/a0-a2
.ok:    rts

menu_strs:
        dc.w    str_m0-menu_strs
        dc.w    str_m1-menu_strs
        dc.w    str_m2-menu_strs
        dc.w    str_m3-menu_strs
str_m0: dc.b    "MAIN CAMPAIGN  ",0
str_m1: dc.b    "LOST LEVELS    ",0
str_m2: dc.b    "PLAY LEVEL PACK",0
str_m3: dc.b    "LEVEL EDITOR   ",0
str_arrow:
        dc.b    ">",0
str_credit:
        dc.b    "ENHANCED BY DAD_PRG V1.0.1",0
        even

; Wait: fix menu_strs indexing in .txt above: use add.w d1,d1 not lsl.w #2!
; Let's verify: in .txt above we used lsl.w #2 — let's make sure we fix that!

; Return screen base (a0), line stride (d7), and buffer index (d6 = 0 or 1)
; for the screen currently being drawn.
menu_scr_target:
        moveq   #0,d6
        btst    #7,ORIG+$4e28
        beq.s   .b0
        moveq   #1,d6
.b0:    tst.b   scroll
        beq.s   .flat
        movea.l act_base,a0
        move.w  ls,d7
        rts
.flat:  movea.l ORIG+$4e26,a0
        move.w  #160,d7
        rts

; Blit 3 menu boxes + mouse cursor onto active buffer before flip, saving background.
menu_draw_overlay:
        bsr     menu_ensure_img
        movem.l d0-d7/a0-a6,-(sp)
        bsr     menu_scr_target         ; a0=base, d7=stride, d6=buf 0/1
        lea     menu_drawn,a1
        st      (a1,d6.w)
        move.w  d7,d0
        mulu    #MENU_Y0,d0
        lea     32(a0,d0.l),a2          ; strip 0 addr on screen (x=64 -> +32 bytes)
        lea     menu_sav0,a4
        tst.w   d6
        beq.s   .sv
        lea     menu_sav1,a4
.sv:    lea     menu_img,a1
        move.w  d7,d4
        subi.w  #MENU_STRIDE-2,d4       ; screen y_inc
        move.w  d7,d5
        mulu    #15,d5                  ; 15 lines between box tops (60, 75, 90, 105)
        moveq   #MENU_COUNT-1,d0        ; 4 boxes
.bx:    move.w  d0,-(sp)
        tst.b   has_blitter
        ble.s   .cpu
        bsr     blt_full_masks
        ; On clean flat levels, restore comes straight from CLEAN_BG (skip save!)
        tst.b   scroll
        bne.s   .do_save
        tst.b   clean
        bne.s   .skip_save
.do_save:
        movem.l d4-d5/a1-a2,-(sp)
        movea.l a2,a3
        movea.l a4,a5
        moveq   #2,d2
        move.w  d4,d3
        moveq   #2,d4
        moveq   #2,d5
        move.w  #MENU_W/4,d6
        move.w  #MENU_H,d7
        move.w  #$0203,d0
        bsr     bltop
        movem.l (sp)+,d4-d5/a1-a2
.skip_save:
        movem.l d4-d5/a1-a2,-(sp)
        movea.l a1,a3
        movea.l a2,a5
        moveq   #2,d2
        moveq   #2,d3
        move.w  d4,d5
        moveq   #2,d4
        move.w  #MENU_W/4,d6
        move.w  #MENU_H,d7
        move.w  #$0203,d0
        bsr     bltop
        movem.l (sp)+,d4-d5/a1-a2
        bra.s   .adv
.cpu:   movem.l a1-a2/a4,-(sp)
        move.w  d4,d3
        addi.w  #MENU_STRIDE-2,d3       ; d3 = full screen stride
        moveq   #MENU_H-1,d7
.crow:  moveq   #MENU_STRIDE/4-1,d0
        movea.l a2,a3
        movea.l a4,a5
        movea.l a1,a6
.clong: move.l  (a3),(a5)+
        move.l  (a6)+,(a3)+
        dbra    d0,.clong
        adda.w  d3,a2
        adda.w  #MENU_STRIDE,a4
        adda.w  #MENU_STRIDE,a1
        dbra    d7,.crow
        movem.l (sp)+,a1-a2/a4
.adv:   adda.l  d5,a2
        adda.w  #MENU_BOX_BYTES,a4
        adda.w  #MENU_BOX_BYTES,a1
        move.w  (sp)+,d0
        dbra    d0,.bx
        tst.b   mouse_moved
        beq.s   .no_cur
        ; Draw mouse cursor on active buffer (x clamped to playfield/screen)
        bsr     menu_scr_target         ; a0=base, d7=stride, d6=buf 0/1
        move.w  mouse_x,d0
        cmpi.w  #304,d0
        ble.s   .cxok
        move.w  #304,d0
.cxok:  move.w  mouse_y,d1
        cmpi.w  #191,d1
        ble.s   .cyok
        move.w  #191,d1
.cyok:  move.w  menu_col_hi,d2
        bsr     cur_save_and_draw
.no_cur:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; Restore the 3 menu strips & cursor before sprite restores run.
menu_restore_overlay:
        movem.l d0-d7/a0-a6,-(sp)
        bsr     menu_scr_target         ; a0=base, d7=stride, d6=buf 0/1
        bsr     cur_restore
        lea     menu_drawn,a1
        tst.b   (a1,d6.w)
        beq.w   .out
        sf      (a1,d6.w)
        move.w  d7,d0
        mulu    #MENU_Y0,d0
        lea     32(a0,d0.l),a2
        move.w  d7,d4
        subi.w  #MENU_STRIDE-2,d4
        move.w  d7,d5
        mulu    #15,d5
        ; Clean flat levels restore directly from CLEAN_BG
        tst.b   scroll
        bne.s   .sav_src
        tst.b   clean
        beq.s   .sav_src
        lea     CLEAN_BG+32+MENU_Y0*160,a4
        move.w  #160-(MENU_STRIDE-2),d3 ; src_yinc for CLEAN_BG
        move.w  #15*160,d1              ; a4 step per box
        bra.s   .rgo
.sav_src:
        lea     menu_sav0,a4
        tst.w   d6
        beq.s   .rv
        lea     menu_sav1,a4
.rv:    moveq   #2,d3                   ; src_yinc for menu_sav
        move.w  #MENU_BOX_BYTES,d1      ; a4 step per box
.rgo:   moveq   #MENU_COUNT-1,d0
.rbx:   move.w  d0,-(sp)
        tst.b   has_blitter
        ble.s   .rcpu
        bsr     blt_full_masks
        movem.l d1/d3-d5/a2,-(sp)
        movea.l a4,a3
        movea.l a2,a5
        moveq   #2,d2
        ; d3 already holds src_yinc
        move.w  d4,d5
        moveq   #2,d4
        move.w  #MENU_W/4,d6
        move.w  #MENU_H,d7
        move.w  #$0203,d0
        bsr     bltop
        movem.l (sp)+,d1/d3-d5/a2
        bra.s   .radv
.rcpu:  movem.l d1/d3/a2/a4,-(sp)
        move.w  d4,d3
        addi.w  #MENU_STRIDE-2,d3
        moveq   #MENU_H-1,d7
.rcrow: moveq   #MENU_STRIDE/4-1,d0
        movea.l a4,a3
        movea.l a2,a5
.rcl:   move.l  (a3)+,(a5)+
        dbra    d0,.rcl
        adda.w  d3,a2
        adda.w  #MENU_STRIDE,a4
        dbra    d7,.rcrow
        movem.l (sp)+,d1/d3/a2/a4
.radv:  adda.l  d5,a2
        adda.w  d1,a4
        move.w  (sp)+,d0
        dbra    d0,.rbx
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts

; Scan 16-word ST/STE palette at a0 -> d3 = brightest, d4 = 2nd brightest, d5 = darkest
find_palette_cols:
        movem.l d0-d2/d6-d7/a0,-(sp)
        moveq   #1,d3                   ; best idx
        moveq   #1,d4                   ; 2nd best idx
        moveq   #0,d5                   ; darkest idx
        subq.l  #6,sp                   ; (sp) = min_luma, 2(sp) = max1, 4(sp) = max2
        move.w  #$7fff,(sp)             ; min_luma = 32767
        move.w  #-1,2(sp)               ; max1 = -1
        move.w  #-1,4(sp)               ; max2 = -1
        moveq   #0,d7
.lp:    move.w  (a0)+,d0
        move.w  d0,d1
        lsr.w   #8,d1
        andi.w  #7,d1
        move.w  d0,d2
        lsr.w   #4,d2
        andi.w  #7,d2
        add.w   d2,d1
        andi.w  #7,d0
        add.w   d0,d1                   ; luma 0..21
        cmp.w   (sp),d1
        bge.s   .not_min
        move.w  d1,(sp)
        move.w  d7,d5
.not_min:
        tst.w   d7
        beq.s   .nx                     ; skip colour 0 for fg
        cmp.w   2(sp),d1
        ble.s   .chk2
        move.w  2(sp),4(sp)
        move.w  d3,d4
        move.w  d1,2(sp)
        move.w  d7,d3
        bra.s   .nx
.chk2:  cmp.w   4(sp),d1
        ble.s   .nx
        move.w  d1,4(sp)
        move.w  d7,d4
.nx:    addq.w  #1,d7
        cmpi.w  #16,d7
        blt.s   .lp
        addq.l  #6,sp
        cmp.w   d3,d4
        bne.s   .done
        moveq   #15,d4
.done:  movem.l (sp)+,d0-d2/d6-d7/a0
        rts


; ---- Multi-Controller Reader (d0.b = 0..4 -> d0.b = U/D/L/R/Fire) -----------
; 0 = Main DB9 Joy ($7c5a), 1 = Mouse Port DB9 ($7c52),
; 2 = STE Port A / JagPad A, 3 = STE Port B / JagPad B, 4 = Keyboard
read_ctrl_port:
        andi.w  #7,d0
        beq.s   .p0
        cmpi.w  #1,d0
        beq.s   .p1
        cmpi.w  #2,d0
        beq.s   .p2
        cmpi.w  #3,d0
        beq.s   .p3
        ; Port 4: Keyboard (Arrows + Space/Return)
        move.l  a0,-(sp)
        lea     ORIG+$7e28,a0
        moveq   #0,d0
        tst.b   $48(a0)
        beq.s   .k_dn
        bset    #0,d0
.k_dn:  tst.b   $50(a0)
        beq.s   .k_lt
        bset    #1,d0
.k_lt:  tst.b   $4b(a0)
        beq.s   .k_rt
        bset    #2,d0
.k_rt:  tst.b   $4d(a0)
        beq.s   .k_fi
        bset    #3,d0
.k_fi:  tst.b   $39(a0)
        bne.s   .k_yf
        tst.b   $1c(a0)
        beq.s   .k_out
.k_yf:  bset    #7,d0
.k_out: movea.l (sp)+,a0
        rts
.p0:    move.b  ORIG+$7c5a,d0
        rts
.p1:    move.b  ORIG+$7c52,d0
        rts
.p2:    move.b  joy_ste_a,d0
        rts
.p3:    move.b  joy_ste_b,d0
        rts

; ---- FIFA-Style Controller Side-Picker (1P or 2P Co-op) ------------------------
; Move stick Left for P1 (-1), Right for P2 (+1); Fire on any port starts.
; Returns d0 = 1 if started (two_player/p1_port/p2_port set), 0 if cancelled (Esc).
menu_player_select:
        movem.l d1-d7/a0-a6,-(sp)
        lea     saved_pal,a0
        lea     $ffff8240.w,a1
        moveq   #15,d0
.spal:  move.w  (a1)+,(a0)+
        dbra    d0,.spal
        move.w  sr,-(sp)
        ori.w   #$0700,sr
        move.b  #$80,$ffff8203.w
        move.b  #$07,$ffff8201.w
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
        sf      pend_on
        sf      disp_on
        move.w  (sp)+,sr
        move.w  ORIG+$18c,d0
.wv:    cmp.w   ORIG+$18c,d0
        beq.s   .wv
        lea     ui_pal(pc),a0
        lea     $ffff8240.w,a1
        moveq   #15,d0
.lpal:  move.w  (a0)+,(a1)+
        dbra    d0,.lpal

        bsr     mouse_disable
        moveq   #$14,d0                 ; IKBD: joystick event mode (both DB9 ports)
        jsr     ORIG+$7da4
        ; Probe STE enhanced ports once so we know if rows 2..3 are available
        tst.b   jag_ok
        bne.s   .jp_ok
        bsr     jag_probe
.jp_ok:
        lea     ctrl_side,a0
        lea     ctrl_prev,a1
        moveq   #0,d5
.init_lp:
        clr.b   (a0,d5.w)               ; all start centered (0)
        move.w  d5,d0
        bsr     read_ctrl_port
        move.b  d0,(a1,d5.w)            ; sync initial state (no held-button misfire)
        addq.w  #1,d5
        cmpi.w  #5,d5
        blt.s   .init_lp

        st      pb_dirty
.loop:  tst.b   pb_dirty
        beq.s   .poll
        sf      pb_dirty
        bsr     ps_render

.poll:  move.w  ORIG+$18c,d0
.wv2:   cmp.w   ORIG+$18c,d0
        beq.s   .wv2
        tst.b   ORIG+$7e28+$01          ; Esc?
        bne.w   .cancel

        moveq   #0,d5                   ; port 0..4
.plp:   cmpi.w  #2,d5
        blt.s   .p_rd
        cmpi.w  #3,d5
        bgt.s   .p_rd
        tst.b   jag_ok
        ble.w   .pnx                    ; skip STE/Jag rows on non-STE
.p_rd:  move.w  d5,d0
        bsr     read_ctrl_port
        lea     ctrl_prev,a1
        move.b  (a1,d5.w),d1
        move.b  d0,(a1,d5.w)
        not.b   d1
        and.b   d0,d1                   ; d1 = rising edges (bits 2=L, 3=R, 7=Fire)

        ; Fire edge on any port -> try to start!
        btst    #7,d1
        bne.w   .try_start

        lea     ctrl_side,a0
        move.b  (a0,d5.w),d2            ; current side: -1, 0, +1
        ; Left edge
        btst    #2,d1
        beq.s   .chk_rt
        tst.b   d2
        bmi.s   .pnx                    ; already on P1
        bgt.s   .to_c                   ; P2 -> Center
        ; Center -> P1 only if no other port has -1
        moveq   #0,d3
.f_p1:  cmpi.b  #-1,(a0,d3.w)
        beq.s   .pnx                    ; P1 already taken!
        addq.w  #1,d3
        cmpi.w  #5,d3
        blt.s   .f_p1
        move.b  #-1,(a0,d5.w)
        st      pb_dirty
        bra.s   .pnx
.to_c:  clr.b   (a0,d5.w)
        st      pb_dirty
        bra.s   .pnx

.chk_rt:
        btst    #3,d1
        beq.s   .pnx
        tst.b   d2
        bgt.s   .pnx                    ; already on P2
        bmi.s   .to_c                   ; P1 -> Center
        ; Center -> P2 only if no other port has +1
        moveq   #0,d3
.f_p2:  cmpi.b  #1,(a0,d3.w)
        beq.s   .pnx                    ; P2 already taken!
        addq.w  #1,d3
        cmpi.w  #5,d3
        blt.s   .f_p2
        move.b  #1,(a0,d5.w)
        st      pb_dirty

.pnx:   addq.w  #1,d5
        cmpi.w  #5,d5
        blt.w   .plp
        bra.w   .loop

.try_start:
        lea     ctrl_side,a0
        moveq   #-1,d2                  ; d2 = P1 port
        moveq   #-1,d3                  ; d3 = P2 port
        moveq   #0,d4
.sc_lp: move.b  (a0,d4.w),d0
        cmpi.b  #-1,d0
        bne.s   .sc_r
        move.w  d4,d2
.sc_r:  cmpi.b  #1,d0
        bne.s   .sc_nx
        move.w  d4,d3
.sc_nx: addq.w  #1,d4
        cmpi.w  #5,d4
        blt.s   .sc_lp
        tst.w   d2
        bpl.s   .has_one
        tst.w   d3
        bmi.s   .pnx                    ; 0 players selected -> ignore Fire
        ; Only P2 side selected -> 1P using d3
        sf      two_player
        move.b  d3,p1_port
        bra.s   .ok
.has_one:
        tst.w   d3
        bpl.s   .both
        sf      two_player
        move.b  d2,p1_port
        bra.s   .ok
.both:  st      two_player
        move.b  d2,p1_port
        move.b  d3,p2_port
.ok:    moveq   #1,d0
        bra.s   .exit

.cancel:
        sf      two_player
        bsr     mouse_enable
        moveq   #0,d0
.exit:  move.l  d0,-(sp)
        lea     saved_pal,a0
        lea     $ffff8240.w,a1
        moveq   #15,d1
.rpal:  move.w  (a0)+,(a1)+
        dbra    d1,.rpal
        move.l  (sp)+,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts

; Render FIFA-style controller picker to $78000
ps_render:
        movem.l d0-d7/a0-a3,-(sp)
        movea.l #$78000,a0
        move.w  #160,d7
        movea.l a0,a1
        move.w  #$1f3f,d0
.clr:   clr.l   (a1)+
        dbra    d0,.clr

        ; Top title bar
        moveq   #8,d0
        moveq   #4,d1
        move.w  #304,d2
        moveq   #16,d3
        moveq   #2,d4
        moveq   #1,d5
        bsr     ui_draw_box
        moveq   #104,d0
        moveq   #9,d1
        moveq   #3,d2
        lea     str_ps_hdr(pc),a1
        bsr     ui_draw_str

        ; 3 Column Headers (y=24, h=14)
        moveq   #8,d0
        moveq   #24,d1
        moveq   #96,d2
        moveq   #14,d3
        moveq   #4,d4
        moveq   #1,d5
        bsr     ui_draw_box
        moveq   #28,d0
        moveq   #28,d1
        moveq   #4,d2
        lea     str_ps_p1(pc),a1
        bsr     ui_draw_str

        moveq   #112,d0
        moveq   #24,d1
        moveq   #96,d2
        moveq   #14,d3
        moveq   #2,d4
        moveq   #1,d5
        bsr     ui_draw_box
        moveq   #120,d0
        moveq   #28,d1
        moveq   #7,d2
        lea     str_ps_mid(pc),a1
        bsr     ui_draw_str

        move.w  #216,d0
        moveq   #24,d1
        moveq   #96,d2
        moveq   #14,d3
        moveq   #5,d4
        moveq   #1,d5
        bsr     ui_draw_box
        move.w  #236,d0
        moveq   #28,d1
        moveq   #5,d2
        lea     str_ps_p2(pc),a1
        bsr     ui_draw_str

        ; 5 Controller Rows (y = 44 + i*24)
        moveq   #0,d6                   ; count of selected players (0..2)
        moveq   #0,d5                   ; port 0..4
.row:   cmpi.w  #2,d5
        blt.s   .r_ok
        cmpi.w  #3,d5
        bgt.s   .r_ok
        tst.b   jag_ok
        ble.w   .r_nx
.r_ok:  move.w  d5,d1
        mulu    #24,d1
        addi.w  #44,d1                  ; y
        lea     ctrl_side,a1
        move.b  (a1,d5.w),d2
        bmi.s   .side_l
        bgt.s   .side_r
        moveq   #114,d0                 ; center X
        moveq   #2,d4                   ; border
        moveq   #3,d3                   ; text col
        bra.s   .draw_c
.side_l:
        addq.w  #1,d6
        moveq   #10,d0                  ; left X
        moveq   #4,d4                   ; gold
        moveq   #4,d3
        bra.s   .draw_c
.side_r:
        addq.w  #1,d6
        move.w  #218,d0                 ; right X
        moveq   #5,d4                   ; cyan
        moveq   #5,d3
.draw_c:
        movem.w d0-d1/d3-d5,-(sp)
        moveq   #92,d2
        moveq   #18,d3
        moveq   #1,d5
        bsr     ui_draw_box
        movem.w (sp)+,d0-d1/d3-d5
        bsr     ps_draw_joy_icon
        movem.w d0-d1/d3,-(sp)
        addi.w  #18,d0
        addq.w  #6,d1
        move.w  d3,d2
        move.w  d5,d4
        add.w   d4,d4
        lea     ps_names(pc),a1
        adda.w  (a1,d4.w),a1
        bsr     ui_draw_str
        movem.w (sp)+,d0-d1/d3
.r_nx:  addq.w  #1,d5
        cmpi.w  #5,d5
        blt.w   .row

        ; Footer bar (y=170, h=24)
        moveq   #8,d0
        move.w  #170,d1
        move.w  #304,d2
        moveq   #24,d3
        moveq   #2,d4
        moveq   #1,d5
        bsr     ui_draw_box
        moveq   #16,d0
        move.w  #174,d1
        moveq   #3,d2
        lea     str_ps_hlp(pc),a1
        bsr     ui_draw_str

        moveq   #16,d0
        move.w  #184,d1
        tst.w   d6
        beq.s   .st0
        cmpi.w  #1,d6
        beq.s   .st1
        moveq   #5,d2
        lea     str_ps_go2(pc),a1
        bra.s   .st_d
.st0:   moveq   #6,d2
        lea     str_ps_go0(pc),a1
        bra.s   .st_d
.st1:   moveq   #4,d2
        lea     str_ps_go1(pc),a1
.st_d:  bsr     ui_draw_str
        movem.l (sp)+,d0-d7/a0-a3
        rts

; Draw mini arcade joystick icon inside card at (d0=x, d1=y)
ps_draw_joy_icon:
        movem.l d0-d4,-(sp)
        addq.w  #4,d0
        addi.w  #10,d1
        moveq   #8,d2
        moveq   #5,d3
        moveq   #7,d4                   ; grey base
        bsr     ui_fill_rect
        addq.w  #1,d0
        subq.w  #2,d1
        moveq   #2,d2
        moveq   #2,d3
        moveq   #6,d4                   ; red fire button
        bsr     ui_fill_rect
        addq.w  #2,d0
        subq.w  #3,d1
        moveq   #2,d2
        moveq   #5,d3
        moveq   #3,d4                   ; white stick
        bsr     ui_fill_rect
        subq.w  #1,d0
        subq.w  #2,d1
        moveq   #4,d2
        moveq   #3,d3
        moveq   #6,d4                   ; red ball top
        bsr     ui_fill_rect
        movem.l (sp)+,d0-d4
        rts

ps_names:
        dc.w    pn_0-ps_names
        dc.w    pn_1-ps_names
        dc.w    pn_2-ps_names
        dc.w    pn_3-ps_names
        dc.w    pn_4-ps_names
pn_0:   dc.b    "1:JOY 1",0
pn_1:   dc.b    "2:MOUSE",0
pn_2:   dc.b    "3:STE A",0
pn_3:   dc.b    "4:STE B",0
pn_4:   dc.b    "5:KEYS",0
str_ps_hdr: dc.b "SELECT PLAYERS",0
str_ps_p1:  dc.b "PLAYER 1",0
str_ps_mid: dc.b "CONTROLLERS",0
str_ps_p2:  dc.b "PLAYER 2",0
str_ps_hlp: dc.b "LEFT=P1  RIGHT=P2  ESC=BACK",0
str_ps_go0: dc.b "MOVE STICK TO PICK PLAYER",0
str_ps_go1: dc.b "PRESS FIRE TO START 1P!",0
str_ps_go2: dc.b "PRESS FIRE TO START 2P!",0
        even

; ---- Level Pack Browser Modal ------------------------------------------------
; Returns d0 = 1 if a pack was loaded into LVL_BUF, 0 if cancelled.
pack_browser:
        movem.l d1-d7/a0-a6,-(sp)
        ; Save current hardware palette
        lea     saved_pal,a0
        lea     $ffff8240.w,a1
        moveq   #15,d0
.spal:  move.w  (a1)+,(a0)+
        dbra    d0,.spal
        ; Switch Shifter atomically to $78000, normal 160-byte stride
        move.w  sr,-(sp)
        ori.w   #$0700,sr
        move.b  #$80,$ffff8203.w
        move.b  #$07,$ffff8201.w
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
        sf      pend_on
        sf      disp_on
        move.w  (sp)+,sr
        move.w  ORIG+$18c,d0
.wv:    cmp.w   ORIG+$18c,d0
        beq.s   .wv
        ; Set clean 7-colour UI palette
        lea     ui_pal(pc),a0
        lea     $ffff8240.w,a1
        moveq   #15,d0
.lpal:  move.w  (a0)+,(a1)+
        dbra    d0,.lpal

        clr.w   pack_sel
        clr.w   pack_scroll
        sf      cur_drawn
        sf      cur_drawn+1
        bsr     menu_poll_keys
        move.w  d0,menu_prev_btn
        move.b  mouse_btn,menu_prev_mbtn
        bsr     gemdos_scan_packs
        st      pb_dirty

.loop:  tst.b   pb_dirty
        beq.s   .wait
        sf      pb_dirty
        sf      cur_drawn
        bsr     pb_render
.wait:  ; Wait 1 VBL and update software cursor on $78000
        move.w  ORIG+$18c,d0
.wv2:   cmp.w   ORIG+$18c,d0
        beq.s   .wv2
        movea.l #$78000,a0
        move.w  #160,d7
        moveq   #0,d6
        bsr     cur_restore
        move.w  mouse_x,d0
        cmpi.w  #304,d0
        ble.s   .cx
        move.w  #304,d0
.cx:    move.w  mouse_y,d1
        cmpi.w  #191,d1
        ble.s   .cy
        move.w  #191,d1
.cy:    moveq   #4,d2                   ; gold cursor
        bsr     cur_save_and_draw

        ; Keyboard / joystick
        bsr     menu_read_nav
        btst    #5,d0                   ; Esc -> cancel
        bne.w   .cancel
        btst    #0,d0                   ; Up
        beq.s   .k_dn
        tst.w   pack_sel
        beq.s   .k_dn
        subq.w  #1,pack_sel
        move.w  pack_sel,d1
        cmp.w   pack_scroll,d1
        bcc.s   .k_dr
        move.w  d1,pack_scroll
.k_dr:  st      pb_dirty
.k_dn:  btst    #1,d0                   ; Down
        beq.s   .k_lt
        move.w  pack_sel,d1
        addq.w  #1,d1
        cmp.w   pack_count,d1
        bcc.s   .k_lt
        move.w  d1,pack_sel
        move.w  pack_scroll,d2
        addi.w  #10,d2
        cmp.w   d2,d1
        ble.s   .k_dr2
        subi.w  #10,d1
        move.w  d1,pack_scroll
.k_dr2: st      pb_dirty
.k_lt:  btst    #2,d0                   ; Left -> prev source tab
        beq.s   .k_rt
        subq.w  #1,pack_src
        bpl.s   .src_chg
        move.w  #2,pack_src
        btst    #2,$4c5.l               ; C: drive present? (low byte of _drvbits)
        bne.s   .src_chg
        move.w  #1,pack_src
        bra.s   .src_chg
.k_rt:  btst    #3,d0                   ; Right -> next source tab
        beq.s   .k_tab
.nxtab: addq.w  #1,pack_src
        cmpi.w  #2,pack_src
        bne.s   .chk3
        btst    #2,$4c5.l
        bne.s   .src_chg
        clr.w   pack_src
        bra.s   .src_chg
.chk3:  cmpi.w  #3,pack_src
        bcs.s   .src_chg
        clr.w   pack_src
.src_chg:
        clr.w   pack_sel
        clr.w   pack_scroll
        bsr     gemdos_scan_packs
        st      pb_dirty
        bra     .loop
.k_tab: btst    #6,d0                   ; Tab -> next source tab
        bne.s   .nxtab
        btst    #4,d0                   ; Space / Return / Fire -> Play
        bne.w   .try_play

        ; Mouse click
        move.b  mouse_btn,d1
        move.b  menu_prev_mbtn,d2
        move.b  d1,menu_prev_mbtn
        andi.b  #2,d1
        beq     .loop
        andi.b  #2,d2
        bne     .loop
        move.w  mouse_x,d0
        move.w  mouse_y,d1
        ; Tabs y = 24..39
        cmpi.w  #24,d1
        blt.s   .m_list
        cmpi.w  #40,d1
        bge.s   .m_list
        cmpi.w  #108,d0
        blt.s   .t0
        cmpi.w  #210,d0
        blt.s   .t1
        btst    #2,$4c5.l
        beq     .loop
        move.w  #2,pack_src
        bra.w   .src_chg
.t0:    clr.w   pack_src
        bra.w   .src_chg
.t1:    move.w  #1,pack_src
        bra.w   .src_chg
.m_list:
        ; List rows y = 46..166 (11 rows * 11 px)
        cmpi.w  #46,d1
        blt.s   .m_btns
        cmpi.w  #167,d1
        bge.s   .m_btns
        subi.w  #46,d1
        ext.l   d1
        divu    #11,d1
        add.w   pack_scroll,d1
        cmp.w   pack_count,d1
        bcc     .loop
        cmp.w   pack_sel,d1
        bne.s   .nsel
        bra.s   .try_play               ; click on already-selected row -> Play!
.nsel:  move.w  d1,pack_sel
        st      pb_dirty
        bra     .loop
.m_btns:
        cmpi.w  #174,d1
        blt     .loop
        cmpi.w  #194,d1
        bge     .loop
        cmpi.w  #80,d0
        blt.s   .try_play               ; [PLAY]
        cmpi.w  #170,d0
        blt.s   .do_rescan              ; [RESCAN]
        cmpi.w  #218,d0
        bge.s   .cancel                 ; [BACK]
        bra     .loop
.do_rescan:
        clr.w   pack_sel
        clr.w   pack_scroll
        bsr     gemdos_scan_packs
        st      pb_dirty
        bra     .loop

.try_play:
        tst.w   pack_count
        beq     .loop
        move.w  pack_sel,d0
        bsr     gemdos_load_pack
        tst.w   d0
        beq     .loop
        bsr.s   .restore_pal
        movem.l (sp)+,d1-d7/a0-a6
        moveq   #1,d0
        rts

.cancel:
        bsr.s   .restore_pal
        movem.l (sp)+,d1-d7/a0-a6
        moveq   #0,d0
        rts

.restore_pal:
        lea     saved_pal,a0
        lea     $ffff8240.w,a1
        moveq   #15,d0
.rpl:   move.w  (a0)+,(a1)+
        dbra    d0,.rpl
        rts

pb_render:
        movem.l d0-d7/a0-a3,-(sp)
        movea.l #$78000,a0
        move.w  #160,d7
        ; Clear screen (colour 0)
        movea.l a0,a1
        move.w  #$1f3f,d0
.clr:   clr.l   (a1)+
        dbra    d0,.clr
        ; Header bar
        moveq   #8,d0
        moveq   #4,d1
        move.w  #304,d2
        moveq   #16,d3
        moveq   #2,d4
        moveq   #1,d5
        bsr     ui_draw_box
        moveq   #16,d0
        moveq   #9,d1
        moveq   #3,d2
        lea     str_pb_hdr(pc),a1
        bsr     ui_draw_str

        ; 3 Source tabs
        moveq   #0,d6
.tabs:  cmpi.w  #2,d6
        bne.s   .tok
        btst    #2,$4c5.l
        beq.s   .tdone
.tok:   move.w  d6,d0
        mulu    #102,d0
        addq.w  #8,d0
        moveq   #24,d1
        moveq   #98,d2
        moveq   #15,d3
        moveq   #2,d4
        moveq   #1,d5
        cmp.w   pack_src,d6
        bne.s   .tbx
        moveq   #4,d4                   ; gold border on active tab
.tbx:   bsr     ui_draw_box
        lea     pb_tab_strs(pc),a1
        move.w  d6,d1
        add.w   d1,d1
        adda.w  (a1,d1.w),a1
        addq.w  #8,d0
        moveq   #28,d1
        moveq   #3,d2
        cmp.w   pack_src,d6
        bne.s   .tstr
        moveq   #4,d2
.tstr:  bsr     ui_draw_str
        addq.w  #1,d6
        cmpi.w  #3,d6
        blt.s   .tabs
.tdone:
        ; List frame
        moveq   #8,d0
        moveq   #43,d1
        move.w  #304,d2
        moveq   #125,d3
        moveq   #2,d4
        moveq   #1,d5
        bsr     ui_draw_box
        tst.w   pack_count
        bne.s   .has_p
        moveq   #20,d0
        moveq   #96,d1
        moveq   #6,d2
        lea     str_no_packs(pc),a1
        bsr     ui_draw_str
        bra.w   .btns
.has_p: moveq   #0,d6                   ; row 0..10
.row:   move.w  pack_scroll,d0
        add.w   d6,d0
        cmp.w   pack_count,d0
        bcc.w   .btns
        move.w  d6,d1
        mulu    #11,d1
        addi.w  #46,d1
        cmp.w   pack_sel,d0
        bne.s   .nsel
        movem.w d0-d1,-(sp)
        moveq   #10,d0
        move.w  #300,d2
        moveq   #10,d3
        moveq   #4,d4
        bsr     ui_fill_rect
        movem.w (sp)+,d0-d1
.nsel:  move.w  d0,d3
        mulu    #PACK_ENT_SIZE,d3
        lea     pack_list,a2
        adda.w  d3,a2                   ; entry: +0 name, +56 lvls, +58 kb
        ; Format line into tmp_str: "NAME.MTL      NN LVLS  XXK"
        lea     tmp_str,a3
        movea.l a2,a1
        moveq   #13,d2
.cn:    move.b  (a1)+,d4
        beq.s   .sp
        move.b  d4,(a3)+
        dbra    d2,.cn
        bra.s   .lv
.sp:    move.b  #' ',(a3)+
        dbra    d2,.sp
.lv:    move.b  #' ',(a3)+
        move.b  #' ',(a3)+
        move.w  56(a2),d4               ; level count (0..99)
        bsr     fmt_u2
        move.b  #' ',(a3)+
        move.b  #'L',(a3)+
        move.b  #'V',(a3)+
        move.b  #'L',(a3)+
        move.b  #'S',(a3)+
        move.b  #' ',(a3)+
        move.b  #' ',(a3)+
        move.w  58(a2),d4               ; size KB
        bsr     fmt_u2
        move.b  #'K',(a3)+
        clr.b   (a3)
        moveq   #16,d0
        addq.w  #2,d1
        moveq   #3,d2                   ; white text
        move.w  pack_scroll,d4
        add.w   d6,d4
        cmp.w   pack_sel,d4
        bne.s   .drrow
        moveq   #0,d2                   ; black text on gold highlight
.drrow: lea     tmp_str,a1
        bsr     ui_draw_str
        addq.w  #1,d6
        cmpi.w  #11,d6
        blt.w   .row

.btns:  ; Bottom buttons: [PLAY] [RESCAN] [BACK (ESC)]
        moveq   #8,d0
        move.w  #174,d1
        moveq   #68,d2
        moveq   #18,d3
        moveq   #4,d4
        moveq   #1,d5
        bsr     ui_draw_box
        moveq   #28,d0
        move.w  #180,d1
        moveq   #4,d2
        lea     str_play(pc),a1
        bsr     ui_draw_str

        moveq   #82,d0
        move.w  #174,d1
        moveq   #84,d2
        moveq   #18,d3
        moveq   #2,d4
        moveq   #1,d5
        bsr     ui_draw_box
        move.w  #102,d0
        move.w  #180,d1
        moveq   #5,d2
        lea     str_rescan(pc),a1
        bsr     ui_draw_str

        move.w  #220,d0
        move.w  #174,d1
        moveq   #92,d2
        moveq   #18,d3
        moveq   #2,d4
        moveq   #1,d5
        bsr     ui_draw_box
        move.w  #234,d0
        move.w  #180,d1
        moveq   #3,d2
        lea     str_back(pc),a1
        bsr     ui_draw_str

        movem.l (sp)+,d0-d7/a0-a3
        rts

fmt_u2: ; d4 -> 2 decimal digits at (a3)+
        ext.l   d4
        divu    #10,d4
        addi.b  #'0',d4
        move.b  d4,(a3)+
        swap    d4
        addi.b  #'0',d4
        move.b  d4,(a3)+
        rts

pb_tab_strs:
        dc.w    str_t0-pb_tab_strs
        dc.w    str_t1-pb_tab_strs
        dc.w    str_t2-pb_tab_strs
str_t0: dc.b    "GAME PACKS",0
str_t1: dc.b    "FLOPPY A:",0
str_t2: dc.b    "HARD DISK",0
str_pb_hdr:
        dc.b    "MOUSE TRAP - PLAY LEVEL PACK",0
str_no_packs:
        dc.b    "NO .MTL PACKS FOUND IN THIS LOCATION",0
str_play:
        dc.b    "PLAY",0
str_rescan:
        dc.b    "RESCAN",0
str_back:
        dc.b    "BACK (ESC)",0
        even

ui_pal: dc.w    $001,$123,$246,$777,$760,$267,$522,$444
        dc.w    $000,$000,$000,$000,$000,$000,$000,$000

ED_LOAD_ADDR    equ     $90000

; Host API table passed to MTEDIT.BIN in a0 (16 longs)
ed_host_api:
        dc.l    ORIG                    ; +00
        dc.l    LVL_BUF                 ; +04
        dc.l    orig_vbl                ; +08 (pointer to long)
        dc.l    mouse_x                 ; +12 (pointer to word)
        dc.l    mouse_y                 ; +16 (pointer to word)
        dc.l    mouse_btn               ; +20 (pointer to byte)
        dc.l    has_blitter             ; +24 (pointer to byte)
        dc.l    ui_draw_str             ; +28
        dc.l    ui_fill_rect            ; +32
        dc.l    ui_draw_frame           ; +36
        dc.l    ui_draw_box             ; +40
        dc.l    cur_save_and_draw       ; +44
        dc.l    cur_restore             ; +48
        dc.l    gemdos_vbl_tos          ; +52
        dc.l    gemdos_vbl_game         ; +56
        dc.l    menu_poll_keys          ; +60
        dc.l    find_palette_cols       ; +64

; Load and run MTEDIT.BIN at $90000. In: d0=resume(0/1), d1=cur_lvl. Out: d0=1([TEST])/0(Exit), d1=cur_lvl.
launch_editor:
        movem.l d2-d7/a0-a6,-(sp)
        move.w  d0,d6                   ; save resume flag
        move.w  d1,d7                   ; save cur_lvl
        bsr     gemdos_vbl_tos
        clr.w   -(sp)
        pea     str_mtedit(pc)
        move.w  #$3d,-(sp)              ; Fopen "MTEDIT.BIN"
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .missing
        move.w  d0,d4
        pea     ED_LOAD_ADDR
        move.l  #65536,-(sp)
        move.w  d4,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d5
        move.w  d4,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        bsr     gemdos_vbl_game
        tst.l   d5
        ble.s   .miss_done
        lea     ed_host_api(pc),a0
        move.w  d6,d0
        move.w  d7,d1
        jsr     ED_LOAD_ADDR
        movem.l (sp)+,d2-d7/a0-a6
        rts
.missing:
        bsr     gemdos_vbl_game
.miss_done:
        bsr.s   editor_notice
        movem.l (sp)+,d2-d7/a0-a6
        moveq   #0,d0
        rts

str_mtedit:
        dc.b    "MTEDIT.BIN",0
        even

; ---- Fallback notice if MTEDIT.BIN is missing --------------------------------
editor_notice:
        movem.l d0-d7/a0-a1,-(sp)
        lea     saved_pal,a0
        lea     $ffff8240.w,a1
        moveq   #15,d0
.sp:    move.w  (a0)+,(a1)+
        dbra    d0,.sp
        move.w  sr,-(sp)
        ori.w   #$0700,sr
        move.b  #$80,$ffff8203.w
        move.b  #$07,$ffff8201.w
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
        sf      pend_on
        sf      disp_on
        move.w  (sp)+,sr
        move.w  ORIG+$18c,d0
.wv:    cmp.w   ORIG+$18c,d0
        beq.s   .wv
        lea     ui_pal(pc),a0
        lea     $ffff8240.w,a1
        moveq   #15,d0
.lp:    move.w  (a0)+,(a1)+
        dbra    d0,.lp
        movea.l #$78000,a0
        move.w  #160,d7
        moveq   #32,d0
        moveq   #72,d1
        move.w  #256,d2
        moveq   #52,d3
        moveq   #4,d4
        moveq   #1,d5
        bsr     ui_draw_box
        moveq   #54,d0
        moveq   #84,d1
        moveq   #4,d2
        lea     str_ed0(pc),a1
        bsr     ui_draw_str
        moveq   #48,d0
        moveq   #102,d1
        moveq   #3,d2
        lea     str_ed1(pc),a1
        bsr     ui_draw_str
        bsr     menu_poll_keys
        move.w  d0,menu_prev_btn
        move.b  mouse_btn,menu_prev_mbtn
.wait:  move.w  ORIG+$18c,d0
.wv2:   cmp.w   ORIG+$18c,d0
        beq.s   .wv2
        bsr     menu_read_nav
        tst.w   d0
        bne.s   .done
        move.b  mouse_btn,d1
        move.b  menu_prev_mbtn,d2
        move.b  d1,menu_prev_mbtn
        andi.b  #2,d1
        beq.s   .wait
        andi.b  #2,d2
        bne.s   .wait
.done:  lea     saved_pal,a0
        lea     $ffff8240.w,a1
        moveq   #15,d0
.rp:    move.w  (a0)+,(a1)+
        dbra    d0,.rp
        movem.l (sp)+,d0-d7/a0-a1
        rts

str_ed0: dc.b   "LEVEL EDITOR (MTEDIT.BIN)",0
str_ed1: dc.b   "COMING IN STEP 7 - PRESS KEY/CLICK",0
        even

; ---- GEMDOS Disk Helpers (restore orig_vbl for TOS floppy safety) ----------
gemdos_vbl_tos:
        move.l  orig_vbl,$70.w
        rts

gemdos_vbl_game:
        move.l  #ORIG+$182,$70.w
        rts

; Scan packs for current pack_src (0=Game PACKS\, 1=Floppy A:, 2=HD C:)
gemdos_scan_packs:
        movem.l d0-d7/a0-a4,-(sp)
        clr.w   pack_count
        bsr.s   gemdos_vbl_tos
        pea     dta_buf
        move.w  #$1a,-(sp)              ; Fsetdta
        trap    #1
        addq.l  #6,sp
        move.w  pack_src,d0
        beq.s   .s_game
        cmpi.w  #1,d0
        beq.s   .s_floppy
        ; Hard disk C:
        lea     pat_hd1(pc),a0
        bsr     scan_pattern
        lea     pat_hd2(pc),a0
        bsr     scan_pattern
        bra.s   .done
.s_game:
        lea     pat_game(pc),a0
        bsr     scan_pattern
        bra.s   .done
.s_floppy:
        lea     pat_fa1(pc),a0
        bsr     scan_pattern
        lea     pat_fa2(pc),a0
        bsr     scan_pattern
.done:  bsr.s   gemdos_vbl_game
        movem.l (sp)+,d0-d7/a0-a4
        rts

; Scan wildcard pattern a0 (e.g. "A:\PACKS\*.MTL"), appending valid MTLV v1 packs.
scan_pattern:
        movem.l d0-d5/a0-a4,-(sp)
        movea.l a0,a4                   ; save pattern to extract directory prefix
        clr.w   -(sp)                   ; attr 0
        move.l  a0,-(sp)
        move.w  #$4e,-(sp)              ; Fsfirst
        trap    #1
        addq.l  #8,sp
.lp:    tst.w   d0
        bne.w   .out
        cmpi.w  #PACK_MAX,pack_count
        bcc.w   .out
        ; Build full path in tmp_path = dir(a4) + dta_buf+30
        lea     tmp_path,a1
        movea.l a4,a2
        movea.l a1,a3                   ; track last '\'
.cp:    move.b  (a2)+,d1
        beq.s   .pend
        move.b  d1,(a1)+
        cmpi.b  #'\',d1
        bne.s   .cp
        movea.l a1,a3
        bra.s   .cp
.pend:  movea.l a3,a1
        lea     dta_buf+30,a2
.fn:    move.b  (a2)+,(a1)+
        bne.s   .fn
        ; Open file and read 8-byte header to validate MTLV v1
        clr.w   -(sp)
        pea     tmp_path
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.w   .next
        move.w  d0,d4                   ; handle
        pea     hdr_buf
        move.l  #8,-(sp)
        move.w  d4,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d5
        move.w  d4,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        cmpi.l  #8,d5
        bne.s   .next
        cmpi.l  #'MTLV',hdr_buf
        bne.s   .next
        cmpi.w  #1,hdr_buf+4
        bne.s   .next
        move.l  dta_buf+26,d1           ; file size
        cmpi.l  #LVL_MAX,d1
        bhi.s   .next
        ; Append entry to pack_list
        move.w  pack_count,d2
        mulu    #PACK_ENT_SIZE,d2
        lea     pack_list,a1
        adda.w  d2,a1
        lea     dta_buf+30,a2
        moveq   #15,d3
.en:    move.b  (a2)+,(a1)+
        dbra    d3,.en
        lea     tmp_path,a2
        moveq   #39,d3
.ep:    move.b  (a2)+,(a1)+
        dbra    d3,.ep
        move.w  hdr_buf+6,(a1)+         ; level count
        addi.l  #1023,d1
        lsr.l   #8,d1
        lsr.l   #2,d1                   ; size in KB
        move.w  d1,(a1)+
        addq.w  #1,pack_count
.next:  move.w  #$4f,-(sp)              ; Fsnext
        trap    #1
        addq.l  #2,sp
        bra     .lp
.out:   movem.l (sp)+,d0-d5/a0-a4
        rts

; Load pack d0 into LVL_BUF. Returns d0 = 1 ok, 0 fail.
gemdos_load_pack:
        movem.l d1-d4/a0-a1,-(sp)
        mulu    #PACK_ENT_SIZE,d0
        lea     pack_list+16,a0
        adda.w  d0,a0                   ; full path
        bsr     gemdos_vbl_tos
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .fail
        move.w  d0,d4
        pea     LVL_BUF
        move.l  #LVL_MAX,-(sp)
        move.w  d4,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d3
        move.w  d4,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        bsr     gemdos_vbl_game
        cmpi.l  #8,d3
        blt.s   .f0
        cmpi.l  #'MTLV',LVL_BUF
        bne.s   .f0
        movem.l (sp)+,d1-d4/a0-a1
        moveq   #1,d0
        rts
.fail:  bsr     gemdos_vbl_game
.f0:    movem.l (sp)+,d1-d4/a0-a1
        moveq   #0,d0
        rts

; Reload main LEVELS.MTL into LVL_BUF
gemdos_load_main:
        movem.l d0-d1/a0,-(sp)
        lea     lvl_name(pc),a0
        move.l  #LVL_BUF,d1
        move.l  #LVL_MAX,d0
        jsr     ORIG+$2fec
        movem.l (sp)+,d0-d1/a0
        rts

; Load bundled PACKS\LOSTLVLS.MTL into LVL_BUF -> d0 = 1 if ok, 0 if missing
gemdos_load_lost:
        movem.l d1-d2/a0-a1,-(sp)
        lea     lost_paths(pc),a1
.lp:    move.w  (a1)+,d0
        beq.s   .fail
        lea     lost_paths(pc),a0
        adda.w  d0,a0
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi.s   .lp
        move.w  d0,d2                   ; handle
        pea     LVL_BUF
        move.l  #LVL_MAX,-(sp)
        move.w  d2,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.w  d2,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        cmpi.l  #'MTLV',LVL_BUF
        bne.s   .fail
        moveq   #1,d0
        bra.s   .out
.fail:  moveq   #0,d0
.out:   movem.l (sp)+,d1-d2/a0-a1
        rts
lost_paths:
        dc.w    lp_0-lost_paths
        dc.w    lp_1-lost_paths
        dc.w    lp_2-lost_paths
        dc.w    0
lp_0:   dc.b    "PACKS\LOSTLVLS.MTL",0
lp_1:   dc.b    "C:\AUTO\PACKS\LOSTLVLS.MTL",0
lp_2:   dc.b    "A:\PACKS\LOSTLVLS.MTL",0

pat_game: dc.b  "PACKS\*.MTL",0
pat_fa1:  dc.b  "A:\*.MTL",0
pat_fa2:  dc.b  "A:\PACKS\*.MTL",0
pat_hd1:  dc.b  "C:\MOUSETRP\PACKS\*.MTL",0
pat_hd2:  dc.b  "C:\AUTO\PACKS\*.MTL",0
        even

; ---- 5x7 UI Primitives (4-bitplane low-res, screen a0, stride d7) ------------
; Draw filled rectangle: d0=x, d1=y, d2=w, d3=h, d4=colour (0..15), a0=base, d7=stride
ui_fill_rect:
        movem.l d0-d7/a0-a3,-(sp)
        subq.w  #1,d3
        bmi.w   .out
        move.w  d1,d5
        mulu    d7,d5
        adda.l  d5,a0
        move.w  d0,d5
        andi.w  #$fff0,d5
        lsr.w   #1,d5
        adda.w  d5,a0                   ; first 16-px group
        andi.w  #$f,d0                  ; start bit offset 0..15
        move.w  d0,d5
        add.w   d2,d5
        subq.w  #1,d5
        lsr.w   #4,d5                   ; group count - 1
.row:   movea.l a0,a1
        move.w  d0,d6                   ; cur x bit in group
        move.w  d2,a2                   ; remaining pixels
        move.w  d5,a3                   ; remaining groups
.grp:   ; compute 16-bit mask for [d6 .. min(15, d6+a2-1)]
        moveq   #-1,d1
        lsr.w   d6,d1                   ; mask from d6..15
        move.w  #16,d2
        sub.w   d6,d2                   ; pixels available in this group
        cmp.w   a2,d2
        ble.s   .m_ok
        move.w  d2,d0
        sub.w   a2,d0                   ; trailing clear bits
        moveq   #-1,d2
        lsl.w   d0,d2
        and.w   d2,d1
.m_ok:  move.w  d1,d0
        not.w   d0                      ; clear mask
        ; write 4 planes
        btst    #0,d4
        beq.s   .c0
        or.w    d1,(a1)+
        bra.s   .p1
.c0:    and.w   d0,(a1)+
.p1:    btst    #1,d4
        beq.s   .c1
        or.w    d1,(a1)+
        bra.s   .p2
.c1:    and.w   d0,(a1)+
.p2:    btst    #2,d4
        beq.s   .c2
        or.w    d1,(a1)+
        bra.s   .p3
.c2:    and.w   d0,(a1)+
.p3:    btst    #3,d4
        beq.s   .c3
        or.w    d1,(a1)+
        bra.s   .nx_g
.c3:    and.w   d0,(a1)+
.nx_g:  move.w  #16,d2
        sub.w   d6,d2
        suba.w  d2,a2
        moveq   #0,d6
        subq.w  #1,a3
        cmpa.w  #-1,a3
        bne.s   .grp
        adda.w  d7,a0
        movem.l (sp),d0-d2
        andi.w  #$f,d0
        dbra    d3,.row
.out:   movem.l (sp)+,d0-d7/a0-a3
        rts

; Draw 1-px outline frame: d0=x, d1=y, d2=w, d3=h, d4=border_col, a0=base, d7=stride
ui_draw_frame:
        movem.l d0-d3,-(sp)
        ; Top edge
        move.w  d3,-(sp)
        moveq   #1,d3
        bsr     ui_fill_rect
        move.w  (sp)+,d3
        ; Bottom edge
        movem.l d1/d3,-(sp)
        add.w   d3,d1
        subq.w  #1,d1
        moveq   #1,d3
        bsr     ui_fill_rect
        movem.l (sp)+,d1/d3
        ; Left edge
        move.w  d2,-(sp)
        moveq   #1,d2
        bsr     ui_fill_rect
        move.w  (sp)+,d2
        ; Right edge
        add.w   d2,d0
        subq.w  #1,d0
        moveq   #1,d2
        bsr     ui_fill_rect
        movem.l (sp)+,d0-d3
        rts

; Draw filled box + 1-px frame: d0=x, d1=y, d2=w, d3=h, d4=border, d5=fill, a0=base, d7=stride
ui_draw_box:
        movem.l d4,-(sp)
        move.w  d5,d4
        bsr     ui_fill_rect
        move.l  (sp)+,d4
        bra.s   ui_draw_frame

; Draw uppercase ASCII string a1 at (d0=x, d1=y) in colour d2, screen a0, stride d7
ui_draw_str:
        movem.l d0-d7/a0-a4,-(sp)
        move.w  d1,d3
        mulu    d7,d3
        adda.l  d3,a0                   ; row 0 base
.ch:    moveq   #0,d3
        move.b  (a1)+,d3
        beq     .done
        cmpi.b  #'a',d3
        bcs.s   .uc
        cmpi.b  #'z',d3
        bhi.s   .uc
        subi.b  #32,d3
.uc:    subi.w  #32,d3
        bcs.s   .adv
        cmpi.w  #64,d3
        bcc.s   .adv
        mulu    #7,d3
        lea     ui_font5x7(pc),a2
        adda.w  d3,a2
        ; Compute word offset & shift for x=d0
        move.w  d0,d4
        andi.w  #$fff0,d4
        lsr.w   #1,d4
        lea     (a0,d4.w),a3
        move.w  d0,d4
        andi.w  #$f,d4                  ; x & 15
        moveq   #6,d5                   ; 7 glyph rows
.grow:  moveq   #0,d6
        move.b  (a2)+,d6                ; 5 bits in bits 4..0
        beq.s   .gnx
        ror.l   #5,d6                   ; aligned to bits 31..27 of longword
        lsr.l   d4,d6                   ; shifted right by (x & 15)
        move.w  d6,d3                   ; spill into next 16-px group (bits 15..0)
        swap    d6                      ; main 16-px group (bits 15..0)
        bsr.s   .plot_w
        tst.w   d3
        beq.s   .gnx
        move.w  d3,d6
        addq.l  #8,a3
        bsr.s   .plot_w
        subq.l  #8,a3
.gnx:   adda.w  d7,a3
        dbra    d5,.grow
.adv:   addq.w  #6,d0
        bra     .ch
.done:  movem.l (sp)+,d0-d7/a0-a4
        rts

.plot_w:
        move.w  d6,d1
        not.w   d1
        btst    #0,d2
        beq.s   .p0c
        or.w    d6,(a3)
        bra.s   .p1t
.p0c:   and.w   d1,(a3)
.p1t:   btst    #1,d2
        beq.s   .p1c
        or.w    d6,2(a3)
        bra.s   .p2t
.p1c:   and.w   d1,2(a3)
.p2t:   btst    #2,d2
        beq.s   .p2c
        or.w    d6,4(a3)
        bra.s   .p3t
.p2c:   and.w   d1,4(a3)
.p3t:   btst    #3,d2
        beq.s   .p3c
        or.w    d6,6(a3)
        rts
.p3c:   and.w   d1,6(a3)
        rts

; ---- 8x8 Software Mouse Cursor (save/draw/restore for buf d6, stride d7) -----
cur_save_and_draw:
        movem.l d0-d6/a0-a3,-(sp)
        lea     cur_drawn,a1
        st      (a1,d6.w)
        move.w  d1,d3
        mulu    d7,d3
        moveq   #0,d4
        move.w  d0,d4
        andi.w  #$fff0,d4
        lsr.w   #1,d4
        add.l   d4,d3
        lea     cur_off,a1
        move.w  d6,d4
        lsl.w   #2,d4
        move.l  d3,(a1,d4.w)
        adda.l  d3,a0                   ; screen addr of 16-px group
        lea     cur_sav0,a2
        tst.w   d6
        beq.s   .sv
        lea     cur_sav1,a2
.sv:    move.w  d0,d4
        andi.w  #$f,d4                  ; shift 0..15
        lea     cur_mask(pc),a1
        lea     cur_bmp(pc),a3
        moveq   #9,d5
.lp:    ; Save 2 groups (16 bytes)
        move.l  (a0),(a2)+
        move.l  4(a0),(a2)+
        move.l  8(a0),(a2)+
        move.l  12(a0),(a2)+
        ; Draw 8x8 cursor with black outline + colour d2 fill
        moveq   #0,d0
        move.b  (a1)+,d0
        swap    d0
        lsl.l   #8,d0
        lsr.l   d4,d0
        move.w  d0,d1                   ; right-group outline mask
        swap    d0                      ; left-group outline mask
        not.w   d0
        not.w   d1
        and.w   d0,(a0)
        and.w   d0,2(a0)
        and.w   d0,4(a0)
        and.w   d0,6(a0)
        and.w   d1,8(a0)
        and.w   d1,10(a0)
        and.w   d1,12(a0)
        and.w   d1,14(a0)
        moveq   #0,d0
        move.b  (a3)+,d0
        swap    d0
        lsl.l   #8,d0
        lsr.l   d4,d0
        move.w  d0,d1
        swap    d0
        btst    #0,d2
        beq.s   .np0
        or.w    d0,(a0)
        or.w    d1,8(a0)
.np0:   btst    #1,d2
        beq.s   .np1
        or.w    d0,2(a0)
        or.w    d1,10(a0)
.np1:   btst    #2,d2
        beq.s   .np2
        or.w    d0,4(a0)
        or.w    d1,12(a0)
.np2:   btst    #3,d2
        beq.s   .np3
        or.w    d0,6(a0)
        or.w    d1,14(a0)
.np3:   adda.w  d7,a0
        dbra    d5,.lp
        movem.l (sp)+,d0-d6/a0-a3
        rts

cur_restore:
        movem.l d0/d5/a0-a2,-(sp)
        lea     cur_drawn,a1
        tst.b   (a1,d6.w)
        beq.s   .out
        sf      (a1,d6.w)
        lea     cur_off,a1
        move.w  d6,d0
        lsl.w   #2,d0
        adda.l  (a1,d0.w),a0
        lea     cur_sav0,a2
        tst.w   d6
        beq.s   .lp
        lea     cur_sav1,a2
.lp:    moveq   #9,d5
.r:     move.l  (a2)+,(a0)
        move.l  (a2)+,4(a0)
        move.l  (a2)+,8(a0)
        move.l  (a2)+,12(a0)
        adda.w  d7,a0
        dbra    d5,.r
.out:   movem.l (sp)+,d0/d5/a0-a2
        rts

cur_mask:
        dc.b    %11000000,%11100000,%11110000,%11111000,%11111100
        dc.b    %11111110,%11111000,%11011000,%10001100,%00001100
cur_bmp:
        dc.b    %00000000,%01000000,%01100000,%01110000,%01111000
        dc.b    %01111100,%01110000,%01000000,%00000000,%00000000

; 5x7 Uppercase Font: ASCII 32..95 (64 chars x 7 bytes)
ui_font5x7:
        dc.b    $00,$00,$00,$00,$00,$00,$00 ; ' '
        dc.b    $04,$04,$04,$04,$04,$00,$04 ; '!'
        dc.b    $0A,$0A,$00,$00,$00,$00,$00 ; '"'
        dc.b    $0A,$1F,$0A,$0A,$1F,$0A,$00 ; '#'
        dc.b    $04,$0F,$14,$0E,$05,$1E,$04 ; '$'
        dc.b    $18,$19,$02,$04,$08,$13,$03 ; '%'
        dc.b    $0C,$12,$14,$08,$15,$12,$0D ; '&'
        dc.b    $04,$04,$08,$00,$00,$00,$00 ; '''
        dc.b    $02,$04,$08,$08,$08,$04,$02 ; '('
        dc.b    $08,$04,$02,$02,$02,$04,$08 ; ')'
        dc.b    $00,$0A,$04,$1F,$04,$0A,$00 ; '*'
        dc.b    $00,$04,$04,$1F,$04,$04,$00 ; '+'
        dc.b    $00,$00,$00,$00,$04,$04,$08 ; ','
        dc.b    $00,$00,$00,$1F,$00,$00,$00 ; '-'
        dc.b    $00,$00,$00,$00,$00,$06,$06 ; '.'
        dc.b    $01,$01,$02,$04,$08,$10,$10 ; '/'
        dc.b    $0E,$11,$13,$15,$19,$11,$0E ; '0'
        dc.b    $04,$0C,$04,$04,$04,$04,$0E ; '1'
        dc.b    $0E,$11,$01,$02,$04,$08,$1F ; '2'
        dc.b    $1F,$02,$04,$02,$01,$11,$0E ; '3'
        dc.b    $02,$06,$0A,$12,$1F,$02,$02 ; '4'
        dc.b    $1F,$10,$1E,$01,$01,$11,$0E ; '5'
        dc.b    $06,$08,$10,$1E,$11,$11,$0E ; '6'
        dc.b    $1F,$01,$02,$04,$08,$08,$08 ; '7'
        dc.b    $0E,$11,$11,$0E,$11,$11,$0E ; '8'
        dc.b    $0E,$11,$11,$0F,$01,$02,$0C ; '9'
        dc.b    $00,$06,$06,$00,$06,$06,$00 ; ':'
        dc.b    $00,$06,$06,$00,$06,$04,$08 ; ';'
        dc.b    $02,$04,$08,$10,$08,$04,$02 ; '<'
        dc.b    $00,$00,$1F,$00,$1F,$00,$00 ; '='
        dc.b    $08,$04,$02,$01,$02,$04,$08 ; '>'
        dc.b    $0E,$11,$01,$02,$04,$00,$04 ; '?'
        dc.b    $0E,$11,$17,$15,$17,$10,$0E ; '@'
        dc.b    $0E,$11,$11,$1F,$11,$11,$11 ; 'A'
        dc.b    $1E,$11,$11,$1E,$11,$11,$1E ; 'B'
        dc.b    $0E,$11,$10,$10,$10,$11,$0E ; 'C'
        dc.b    $1C,$12,$11,$11,$11,$12,$1C ; 'D'
        dc.b    $1F,$10,$10,$1E,$10,$10,$1F ; 'E'
        dc.b    $1F,$10,$10,$1E,$10,$10,$10 ; 'F'
        dc.b    $0E,$11,$10,$17,$11,$11,$0F ; 'G'
        dc.b    $11,$11,$11,$1F,$11,$11,$11 ; 'H'
        dc.b    $0E,$04,$04,$04,$04,$04,$0E ; 'I'
        dc.b    $07,$02,$02,$02,$12,$12,$0C ; 'J'
        dc.b    $11,$12,$14,$18,$14,$12,$11 ; 'K'
        dc.b    $10,$10,$10,$10,$10,$10,$1F ; 'L'
        dc.b    $11,$1B,$15,$15,$11,$11,$11 ; 'M'
        dc.b    $11,$11,$19,$15,$13,$11,$11 ; 'N'
        dc.b    $0E,$11,$11,$11,$11,$11,$0E ; 'O'
        dc.b    $1E,$11,$11,$1E,$10,$10,$10 ; 'P'
        dc.b    $0E,$11,$11,$11,$15,$12,$0D ; 'Q'
        dc.b    $1E,$11,$11,$1E,$14,$12,$11 ; 'R'
        dc.b    $0F,$10,$10,$0E,$01,$01,$1E ; 'S'
        dc.b    $1F,$04,$04,$04,$04,$04,$04 ; 'T'
        dc.b    $11,$11,$11,$11,$11,$11,$0E ; 'U'
        dc.b    $11,$11,$11,$11,$11,$0A,$04 ; 'V'
        dc.b    $11,$11,$11,$15,$15,$1B,$11 ; 'W'
        dc.b    $11,$11,$0A,$04,$0A,$11,$11 ; 'X'
        dc.b    $11,$11,$0A,$04,$04,$04,$04 ; 'Y'
        dc.b    $1F,$01,$02,$04,$08,$10,$1F ; 'Z'
        dc.b    $0E,$08,$08,$08,$08,$08,$0E ; '['
        dc.b    $10,$10,$08,$04,$02,$01,$01 ; '\'
        dc.b    $0E,$02,$02,$02,$02,$02,$0E ; ']'
        dc.b    $04,$0A,$11,$00,$00,$00,$00 ; '^'
        dc.b    $00,$00,$00,$00,$00,$00,$1F ; '_'
        even

; ---- Menu & Browser Variables ------------------------------------------------
mouse_on:       dc.b    0
mouse_moved:    dc.b    0
m_state:        dc.b    0
mouse_btn:      dc.b    0
menu_sel:       dc.b    0
menu_rebuild:   dc.b    1
menu_drawn:     dc.b    0,0
cur_drawn:      dc.b    0,0
menu_prev_mbtn: dc.b    0
pb_dirty:       dc.b    0
                even
mouse_x:        dc.w    128
mouse_y:        dc.w    88
menu_prev_mx:   dc.w    128
menu_prev_my:   dc.w    88
menu_prev_btn:  dc.w    0
menu_col_fg:    dc.w    15
menu_col_hi:    dc.w    14
menu_col_bg:    dc.w    0
menu_last_lvl:  dc.l    -1
pack_src:       dc.w    0
pack_count:     dc.w    0
pack_sel:       dc.w    0
pack_scroll:    dc.w    0
ed_test_lvl:    dc.w    0
ed_test_mode:   dc.b    0
ls_pend:        dc.b    0
ls_disp:        dc.b    0
                even
ls_count:       dc.w    0
ls_sel:         dc.w    0
ls_scroll:      dc.w    0

        section bss
menu_img:       ds.b    MENU_BOX_BYTES*MENU_COUNT
menu_sav0:      ds.b    MENU_BOX_BYTES*MENU_COUNT
menu_sav1:      ds.b    MENU_BOX_BYTES*MENU_COUNT
cur_off:        ds.l    2
cur_sav0:       ds.b    160
cur_sav1:       ds.b    160
saved_pal:      ds.w    16
dta_buf:        ds.b    44
hdr_buf:        ds.l    2
tmp_str:        ds.b    64
tmp_path:       ds.b    64
pack_list:      ds.b    PACK_MAX*PACK_ENT_SIZE
ctrl_side:      ds.b    5
ctrl_prev:      ds.b    5
                even
        section text
