; =============================================================================
; MTEDIT.BIN — In-Game Mouse-Driven Level Editor for Mouse Trap Enhanced
; Assembled as flat binary at $90000 (vasmm68k_mot -Fbin -m68000).
;
; Entry: a0 = ed_host_api, d0.w = resume(0=fresh, 1=return from [TEST]), d1.w = cur_lvl
; Exit:  d0.w = 1 ([TEST], d1.w = cur_lvl) or 0 (Exit Editor)
; =============================================================================

        org     $90000

; ---- Workspace above MTEDIT.BIN ($a0000..$c8fff) ------------------------------
ED_PACK         equ     $a0000          ; 64 KB working .MTL pack
ED_LVL          equ     $b0000          ; 4 KB unpacked working level
ED_UNDO         equ     $b1000          ; 8 x 4 KB undo ring ($b1000..$b8fff)
ED_SCRATCH      equ     $b9000          ; 64 KB temp rebuild buffer
ED_MAX_PACK     equ     65536
ED_LVL_BYTES    equ     3522
ED_UNDO_MAX     equ     8
ED_PACK_MAX_FILES equ   24
ED_PACK_ENT_SZ  equ     64

; Offsets inside ED_LVL
EL_W            equ     0
EL_H            equ     1
EL_FLAGS        equ     2
EL_NAME         equ     4
EL_SX           equ     20
EL_SY           equ     22
EL_SFLAGS       equ     24
EL_COUNT        equ     25
EL_SLOTS        equ     26
EL_PAL          equ     58
EL_CELLS        equ     90              ; 64 * 48 = 3072 bytes (row*64 + col)
EL_ENEMIES      equ     3162            ; 15 * 24 = 360 bytes

; Host API offsets (passed in a0)
API_ORIG        equ     0
API_LVL_BUF     equ     4
API_ORIG_VBL    equ     8
API_MX          equ     12
API_MY          equ     16
API_MBTN        equ     20
API_BLITTER     equ     24
API_DRAW_STR    equ     28
API_FILL_RECT   equ     32
API_DRAW_FRAME  equ     36
API_DRAW_BOX    equ     40
API_CUR_DRAW    equ     44
API_CUR_RESTORE equ     48
API_VBL_TOS     equ     52
API_VBL_GAME    equ     56
API_POLL_KEYS   equ     60
API_PAL_COLS    equ     64

; Modes
MODE_TILE       equ     0
MODE_ENMY       equ     1
MODE_STRT       equ     2

; Roles for slot auto-allocation
ROLE_PLAT       equ     0
ROLE_WALL       equ     1
ROLE_CRMB       equ     2
ROLE_SPRG       equ     3
ROLE_CHSE       equ     4
ROLE_EXIT       equ     5

; ---- Entry Point -------------------------------------------------------------
ed_entry:
        movem.l d2-d7/a1-a6,-(sp)
        move.l  a0,api_ptr
        move.l  API_ORIG(a0),ed_orig_base
        move.w  d0,d6                   ; resume flag
        move.w  d1,d7                   ; cur_lvl
        bsr     ed_apply_mute
        ; Save current hardware palette
        lea     ed_saved_pal(pc),a1
        lea     $ffff8240.w,a2
        moveq   #15,d0
.spal:  move.w  (a2)+,(a1)+
        dbra    d0,.spal
        ; Switch Shifter atomically to $78000, normal 160-byte stride
        move.w  sr,-(sp)
        ori.w   #$0700,sr
        move.b  #$80,$ffff8203.w
        move.b  #$07,$ffff8201.w
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
        move.w  (sp)+,sr
        bsr     ed_wait_vbl

        ; Always restore ED_PACK from LVL_BUF (RING0/CLEAN_BG can overwrite $a0000 during TEST)
        movea.l api_ptr(pc),a0
        movea.l API_LVL_BUF(a0),a1
        lea     ED_PACK,a2
        move.w  #ED_MAX_PACK/4-1,d0
.cp:    move.l  (a1)+,(a2)+
        dbra    d0,.cp
        clr.w   undo_cnt
        clr.w   undo_head

        ; Fresh entry picks start level; resume keeps d7
        tst.w   d6
        bne.w   .resume
        lea     ED_PACK,a1
        move.w  6(a1),d0                ; level count
        subq.w  #1,d0
        cmpi.w  #39,d0
        bls.w   .setl
        moveq   #0,d0
.setl:  move.w  d0,cur_lvl
        bra.w   .init_ui
.resume:
        move.w  d7,cur_lvl
.init_ui:
        move.w  cur_lvl(pc),d0
        bsr     ed_unpack_level
        clr.w   cam_col
        clr.w   cam_row
        clr.b   cur_mode
        st      show_overlays
        st      tile_align
        clr.w   cur_tile
        move.b  #ROLE_WALL,cur_role
        clr.w   sel_enemy
        sf      box_drag
        st      ed_dirty
        bsr     ed_sync_input
        bsr     ed_apply_lvl_pal
        bsr     ed_cur_restore

; ---- Main Editor Loop --------------------------------------------------------
ed_main_loop:
        tst.b ed_dirty
        beq.w   .wait
        sf      ed_dirty
        bsr     ed_render_all
.wait:  bsr     ed_wait_vbl
        bsr     ed_cursor_tick
        bsr     ed_read_keys            ; d0 = edge keys, d1 = held keys
        ; Global hotkeys
        btst    #5,d0                   ; Esc -> exit editor
        bne.w   ed_exit_cancel
        ; Check letter/function keys via raw scancodes
        bsr     ed_check_hotkeys
        tst.w ed_exit_code
        bmi.w   .no_exit
        beq.w   ed_exit_cancel
        bra.w   ed_exit_test
.no_exit:
        ; Arrow keys pan camera
        btst    #0,d0                   ; Up
        beq.w   .p_dn
        tst.w cam_row
        beq.w   .p_dn
        subq.w  #1,cam_row
        st      ed_dirty
.p_dn:  btst    #1,d0                   ; Down
        beq.w   .p_lt
        bsr     ed_pan_down
.p_lt:  btst    #2,d0                   ; Left
        beq.w   .p_rt
        tst.w cam_col
        beq.w   .p_rt
        subq.w  #1,cam_col
        st      ed_dirty
.p_rt:  btst    #3,d0                   ; Right
        beq.w   .m_chk
        bsr     ed_pan_right
.m_chk:
        ; Mouse button handling
        movea.l api_ptr(pc),a0
        movea.l API_MBTN(a0),a1
        move.b  (a1),d2                 ; bit 1 = left, bit 0 = right
        move.b  prev_mbtn(pc),d3
        move.b  d2,prev_mbtn
        movea.l API_MX(a0),a1
        move.w  (a1),d4                 ; mx
        movea.l API_MY(a0),a1
        move.w  (a1),d5                 ; my
        ; Check newly pressed left button
        btst    #1,d2
        beq.w   .chk_drag
        btst    #1,d3
        bne.w   .chk_drag
        ; Fresh left click at (d4, d5)
        cmpi.w  #184,d5
        bcc.w   ed_click_bar
        cmpi.w  #256,d4
        bcc.w   ed_click_panel
        bsr     ed_click_canvas
        bra     ed_main_loop
.chk_drag:
        ; Continuous drag painting in TILE mode (left or right button held on canvas)
        cmpi.b  #MODE_TILE,cur_mode
        bne     ed_main_loop
        cmpi.w  #184,d5
        bcc     ed_main_loop
        cmpi.w  #256,d4
        bcc     ed_main_loop
        btst    #1,d2
        bne.w   .dr_paint
        btst    #0,d2
        beq     ed_main_loop
        ; Right-click/drag erase
        bsr     ed_erase_at_xy
        bra     ed_main_loop
.dr_paint:
        bsr     ed_paint_at_xy
        bra     ed_main_loop

ed_exit_test:
        bsr     ed_commit_level
        ; Copy ED_PACK -> LVL_BUF
        movea.l api_ptr(pc),a0
        movea.l API_LVL_BUF(a0),a2
        lea     ED_PACK,a1
        move.w  #ED_MAX_PACK/4-1,d0
.cp:    move.l  (a1)+,(a2)+
        dbra    d0,.cp
        bsr     ed_restore_pal
        movea.l api_ptr(pc),a0
        movea.l API_VBL_GAME(a0),a1
        jsr     (a1)
        move.w  cur_lvl(pc),d1
        moveq   #1,d0
        movem.l (sp)+,d2-d7/a1-a6
        rts

ed_exit_cancel:
        bsr     ed_restore_pal
        movea.l api_ptr(pc),a0
        movea.l API_VBL_GAME(a0),a1
        jsr     (a1)
        moveq   #0,d0
        movem.l (sp)+,d2-d7/a1-a6
        rts

ed_vbl_muted:
        move.l  a0,-(sp)
        movea.l ed_orig_base(pc),a0
        addq.w  #1,$18c(a0)
        movea.l (sp)+,a0
        rte

ed_apply_mute:
        movem.l d0/a0-a1,-(sp)
        tst.b   ed_muted
        beq.w   .unmute
        move.w  sr,-(sp)
        ori.w   #$0700,sr
        move.b  #8,$ffff8800.w
        clr.b   $ffff8802.w
        move.b  #9,$ffff8800.w
        clr.b   $ffff8802.w
        move.b  #10,$ffff8800.w
        clr.b   $ffff8802.w
        move.l  #ed_vbl_muted,$70.w
        move.w  (sp)+,sr
        movem.l (sp)+,d0/a0-a1
        rts
.unmute:
        movea.l api_ptr(pc),a0
        movea.l API_VBL_GAME(a0),a1
        jsr     (a1)
        movem.l (sp)+,d0/a0-a1
        rts

; ---- Helpers: VBL, Cursor, Palette, Input ------------------------------------
ed_wait_vbl:
        movea.l api_ptr(pc),a0
        movea.l API_ORIG(a0),a0
        move.w  $18c(a0),d0
.w:     cmp.w   $18c(a0),d0
        beq.w   .w
        rts

ed_cur_restore:
        movem.l d6-d7/a0/a2-a3,-(sp)
        movea.l #$78000,a0
        move.w  #160,d7
        moveq   #0,d6
        movea.l api_ptr(pc),a2
        movea.l API_CUR_RESTORE(a2),a3
        jsr     (a3)
        movem.l (sp)+,d6-d7/a0/a2-a3
        rts

ed_cursor_tick:
        movea.l #$78000,a0
        move.w  #160,d7
        moveq   #0,d6
        movea.l api_ptr(pc),a2
        movea.l API_CUR_RESTORE(a2),a3
        jsr     (a3)
        movea.l API_MX(a2),a1
        move.w  (a1),d0
        cmpi.w  #304,d0
        ble.w   .cx
        move.w  #304,d0
.cx:    movea.l API_MY(a2),a1
        move.w  (a1),d1
        cmpi.w  #191,d1
        ble.w   .cy
        move.w  #191,d1
.cy:    move.w  col_hi(pc),d2
        movea.l API_CUR_DRAW(a2),a3
        jsr     (a3)
        rts

ed_apply_lvl_pal:
        movem.l d0-d5/a0-a1,-(sp)
        lea     ED_LVL+EL_PAL,a0
        lea     $ffff8240.w,a1
        moveq   #15,d0
.lp:    move.w  (a0)+,(a1)+
        dbra    d0,.lp
        lea     ED_LVL+EL_PAL,a0
        movea.l api_ptr(pc),a1
        movea.l API_PAL_COLS(a1),a1
        jsr     (a1)                    ; d3=brightest, d4=2nd, d5=darkest
        move.w  d3,col_fg
        move.w  d4,col_hi
        move.w  d5,col_bg
        movem.l (sp)+,d0-d5/a0-a1
        rts

ed_restore_pal:
        lea     ed_saved_pal(pc),a0
        lea     $ffff8240.w,a1
        moveq   #15,d0
.lp:    move.w  (a0)+,(a1)+
        dbra    d0,.lp
        rts

ed_sync_input:
        movea.l api_ptr(pc),a0
        movea.l API_POLL_KEYS(a0),a1
        jsr     (a1)
        move.w  d0,prev_keys
        movea.l API_MBTN(a0),a1
        move.b  (a1),prev_mbtn
        move.w  #-1,ed_exit_code
        rts

ed_read_keys:
        movea.l api_ptr(pc),a0
        movea.l API_POLL_KEYS(a0),a1
        jsr     (a1)
        move.w  d0,d1
        move.w  prev_keys(pc),d2
        move.w  d0,prev_keys
        not.w   d2
        and.w   d2,d0                   ; edge bits in d0, held in d1
        rts

; Check raw scancodes for single-key shortcuts (edge-triggered via prev_raw)
ed_check_hotkeys:
        movem.l d1-d3/a0-a2,-(sp)
        movea.l api_ptr(pc),a0
        movea.l API_ORIG(a0),a1
        lea     $7e28(a1),a1            ; scancode keydown array
        lea     hotkey_tab(pc),a2
.lp:    moveq   #0,d1
        move.b  (a2)+,d1
        beq.w   .done
        move.b  (a2)+,d2                ; action id
        tst.b   (a1,d1.w)
        beq.w   .not_dn
        lea     hk_prev(pc),a0
        tst.b   (a0,d2.w)
        bne.w   .lp
        st      (a0,d2.w)
        bsr.w   ed_do_hotkey
        bra.w   .lp
.not_dn:
        lea     hk_prev(pc),a0
        sf      (a0,d2.w)
        bra.w   .lp
.done:  movem.l (sp)+,d1-d3/a0-a2
        rts

ed_do_hotkey:
        ; d2 = action id 0..11
        cmpi.b  #0,d2                   ; T -> TILE mode
        bne.w   .h1
        move.b  #MODE_TILE,cur_mode
        st      ed_dirty
        rts
.h1:    cmpi.b  #1,d2                   ; E -> ENMY mode
        bne.w   .h2
        move.b  #MODE_ENMY,cur_mode
        st      ed_dirty
        rts
.h2:    cmpi.b  #2,d2                   ; S -> STRT mode
        bne.w   .h3
        move.b  #MODE_STRT,cur_mode
        st      ed_dirty
        rts
.h3:    cmpi.b  #3,d2                   ; P -> PAL modal
        bne.w   .h4
        bsr     ed_modal_pal
        st      ed_dirty
        rts
.h4:    cmpi.b  #4,d2                   ; M -> MAP modal
        bne.w   .h5
        bsr     ed_modal_map
        st      ed_dirty
        rts
.h5:    cmpi.b  #5,d2                   ; K -> PACK modal
        bne.w   .h6
        bsr     ed_modal_pack
        st      ed_dirty
        rts
.h6:    cmpi.b  #6,d2                   ; F -> FILE modal
        bne.w   .h7
        bsr     ed_modal_file
        st      ed_dirty
        rts
.h7:    cmpi.b  #7,d2                   ; Z -> UNDO
        bne.w   .h8
        bsr     ed_pop_undo
        st      ed_dirty
        rts
.h8:    cmpi.b  #8,d2                   ; O -> toggle overlays
        bne.w   .h9
        not.b   show_overlays
        st      ed_dirty
        rts
.h9:    cmpi.b  #9,d2                   ; G -> TILE or ENMY picker
        bne.w   .h10
        cmpi.b  #MODE_ENMY,cur_mode
        bne.w   .gtl_pk
        bsr     ed_modal_enemies
        bra.w   .g_dn
.gtl_pk:
        bsr     ed_modal_tiles
.g_dn:  st      ed_dirty
        rts
.h10:   cmpi.b  #10,d2                  ; F5 / Space -> TEST
        bne.w   .h11
        move.w  #1,ed_exit_code
        rts
.h11:   cmpi.b  #11,d2                  ; N -> toggle music mute
        bne.w   .h12
        not.b   ed_muted
        bsr     ed_apply_mute
        st      ed_dirty
.h12:   rts

hotkey_tab:
        dc.b    $14,0   ; T
        dc.b    $12,1   ; E
        dc.b    $1f,2   ; S
        dc.b    $19,3   ; P
        dc.b    $32,4   ; M
        dc.b    $25,5   ; K
        dc.b    $21,6   ; F
        dc.b    $2c,7   ; Z
        dc.b    $18,8   ; O
        dc.b    $22,9   ; G
        dc.b    $3f,10  ; F5
        dc.b    $39,10  ; Space
        dc.b    $31,11  ; N
        dc.b    0,0
        even

; ---- Unpack, Commit, Undo ----------------------------------------------------
ed_unpack_level:
        movem.l d0-d4/a0-a3,-(sp)
        lea     ED_PACK,a0
        cmp.w   6(a0),d0
        bcs.w   .ok
        moveq   #0,d0
        move.w  d0,cur_lvl
.ok:    add.w   d0,d0
        add.w   d0,d0
        movea.l a0,a1
        adda.l  8(a0,d0.w),a1           ; source level in ED_PACK
        ; Clear ED_LVL first
        lea     ED_LVL,a2
        move.w  #ED_LVL_BYTES/4,d1
.clr:   clr.l   (a2)+
        dbra    d1,.clr
        lea     ED_LVL,a2
        ; Copy 90-byte header (w,h,flags,name,sx,sy,sflags,count,slots,pal)
        movea.l a1,a0
        movea.l a2,a3
        moveq   #89,d1
.hd:    move.b  (a0)+,(a3)+
        dbra    d1,.hd
        ; Copy w*h cells into 64-col stride at EL_CELLS (clamped to 1..64 x 1..48)
        moveq   #0,d2
        move.b  EL_W(a2),d2
        bne.s   .w_nz
        moveq   #16,d2
        move.b  d2,EL_W(a2)
.w_nz:  cmpi.w  #64,d2
        bls.s   .w_ok
        moveq   #64,d2
        move.b  d2,EL_W(a2)
.w_ok:  moveq   #0,d3
        move.b  EL_H(a2),d3
        bne.s   .h_nz
        moveq   #12,d3
        move.b  d3,EL_H(a2)
.h_nz:  cmpi.w  #48,d3
        bls.s   .h_ok
        moveq   #48,d3
        move.b  d3,EL_H(a2)
.h_ok:  lea     EL_CELLS(a2),a3
        move.w  d3,d4
        subq.w  #1,d4
.crow:  moveq   #0,d1
.ccol:  move.b  (a0)+,(a3,d1.w)
        addq.w  #1,d1
        cmp.w   d2,d1
        blt.w   .ccol
        lea     64(a3),a3
        dbra    d4,.crow
        ; Word-align enemy pointer in source
        move.l  a0,d1
        addq.l  #1,d1
        andi.w  #-2,d1
        movea.l d1,a0
        moveq   #0,d1
        move.b  EL_COUNT(a2),d1
        cmpi.w  #15,d1
        bls.w   .ecnt
        moveq   #15,d1
        move.b  d1,EL_COUNT(a2)
.ecnt:  mulu    #24,d1
        lea     EL_ENEMIES(a2),a3
        bra.w   .enx
.ecp:   move.b  (a0)+,(a3)+
.enx:   dbra    d1,.ecp
        movem.l (sp)+,d0-d4/a0-a3
        rts

; Rebuild ED_PACK in ED_SCRATCH replacing cur_lvl with ED_LVL, then copy back.
ed_commit_level:
        movem.l d0-d7/a0-a4,-(sp)
        lea     ED_PACK,a0
        lea     ED_SCRATCH,a1
        move.w  6(a0),d7                ; level count N
        move.l  #'MTLV',(a1)+
        move.w  #1,(a1)+
        move.w  d7,(a1)+
        move.w  d7,d6
        lsl.w   #2,d6
        lea     (a1,d6.w),a2            ; write cursor for level bodies
        moveq   #0,d5                   ; level index 0..N-1
.lvl:   move.l  a2,d0
        subi.l  #ED_SCRATCH,d0
        move.l  d0,(a1)+                ; offset table entry
        cmp.w   cur_lvl(pc),d5
        bne.w   .copy_old
        ; Serialize ED_LVL at a2
        lea     ED_LVL,a3
        moveq   #89,d1
.sh:    move.b  (a3)+,(a2)+
        dbra    d1,.sh
        lea     ED_LVL,a3
        moveq   #0,d2
        move.b  EL_W(a3),d2
        moveq   #0,d3
        move.b  EL_H(a3),d3
        lea     EL_CELLS(a3),a4
        move.w  d3,d4
        subq.w  #1,d4
.sr:    moveq   #0,d1
.sc:    move.b  (a4,d1.w),(a2)+
        addq.w  #1,d1
        cmp.w   d2,d1
        blt.w   .sc
        lea     64(a4),a4
        dbra    d4,.sr
        move.l  a2,d0
        btst    #0,d0
        beq.w   .ev
        clr.b   (a2)+
.ev:    moveq   #0,d1
        move.b  EL_COUNT(a3),d1
        mulu    #24,d1
        lea     EL_ENEMIES(a3),a4
        bra.w   .senx
.secp:  move.b  (a4)+,(a2)+
.senx:  dbra    d1,.secp
        bra.w   .nx_l
.copy_old:
        ; Copy level d5 from ED_PACK -> a2
        move.w  d5,d0
        add.w   d0,d0
        add.w   d0,d0
        lea     ED_PACK,a3
        adda.l  8(a3,d0.w),a3
        moveq   #0,d2
        move.b  0(a3),d2
        moveq   #0,d3
        move.b  1(a3),d3
        mulu    d2,d3
        addi.l  #91,d3
        andi.l  #-2,d3                  ; even cell end
        moveq   #0,d1
        move.b  25(a3),d1
        mulu    #24,d1
        add.l   d1,d3                   ; total level bytes
        subq.l  #1,d3
.ocp:   move.b  (a3)+,(a2)+
        dbra    d3,.ocp
.nx_l:  addq.w  #1,d5
        cmp.w   d7,d5
        blt.w   .lvl
        move.l  a2,d0
        subi.l  #ED_SCRATCH,d0
        cmpi.l  #ED_MAX_PACK,d0
        bhi.w   .fail
        move.l  d0,pack_bytes
        ; Copy ED_SCRATCH -> ED_PACK
        lea     ED_SCRATCH,a0
        lea     ED_PACK,a1
        addi.l  #3,d0
        lsr.l   #2,d0
        subq.l  #1,d0
.bk:    move.l  (a0)+,(a1)+
        dbra    d0,.bk
.fail:  movem.l (sp)+,d0-d7/a0-a4
        rts

ed_push_undo:
        movem.l d0/a0-a1,-(sp)
        move.w  undo_head(pc),d0
        mulu    #4096,d0
        lea     ED_UNDO,a1
        adda.l  d0,a1
        lea     ED_LVL,a0
        move.w  #ED_LVL_BYTES/4,d0
.cp:    move.l  (a0)+,(a1)+
        dbra    d0,.cp
        move.w  undo_head(pc),d0
        addq.w  #1,d0
        andi.w  #ED_UNDO_MAX-1,d0
        move.w  d0,undo_head
        cmpi.w  #ED_UNDO_MAX,undo_cnt
        bcc.w   .out
        addq.w  #1,undo_cnt
.out:   movem.l (sp)+,d0/a0-a1
        rts

ed_pop_undo:
        tst.w undo_cnt
        beq.w   .out
        movem.l d0/a0-a1,-(sp)
        subq.w  #1,undo_cnt
        move.w  undo_head(pc),d0
        subq.w  #1,d0
        andi.w  #ED_UNDO_MAX-1,d0
        move.w  d0,undo_head
        mulu    #4096,d0
        lea     ED_UNDO,a0
        adda.l  d0,a0
        lea     ED_LVL,a1
        move.w  #ED_LVL_BYTES/4,d0
.cp:    move.l  (a0)+,(a1)+
        dbra    d0,.cp
        bsr     ed_apply_lvl_pal
        movem.l (sp)+,d0/a0-a1
.out:   rts

; ---- Slot Auto-Allocation & Counting -----------------------------------------
; Allocate or reuse slot for (cur_tile, cur_role) -> d0 = slot 1..31 (0 if full)
ed_alloc_slot:
        movem.l d1-d5/a0-a2,-(sp)
        move.b  cur_role(pc),d4
        move.w  cur_tile(pc),d5
        lea     ED_LVL+EL_SLOTS,a0
        tst.b   1(a0)
        bne.w   .s1ok
        move.b  #1,1(a0)                ; preserve open-exit graphic
.s1ok:
        ; Singletons first
        cmpi.b  #ROLE_CRMB,d4
        bne.w   .n9
        moveq   #9,d0
        move.b  d5,(a0,d0.w)
        bra.w   .ret
.n9:    cmpi.b  #ROLE_SPRG,d4
        bne.w   .n7
        moveq   #7,d0
        move.b  d5,(a0,d0.w)
        bra.w   .ret
.n7:    cmpi.b  #ROLE_CHSE,d4
        bne.w   .n15
        moveq   #15,d0
        move.b  d5,(a0,d0.w)
        bra.w   .ret
.n15:   cmpi.b  #ROLE_EXIT,d4
        bne.w   .list
        moveq   #6,d0
        move.b  d5,(a0,d0.w)
        bra.w   .ret
.list:  lea     plat_slots(pc),a1
        cmpi.b  #ROLE_WALL,d4
        bne.w   .find
        lea     wall_slots(pc),a1
.find:  ; Pass 1: already mapped?
        movea.l a1,a2
.p1:    moveq   #0,d0
        move.b  (a2)+,d0
        beq.w   .p2_init
        cmp.b   (a0,d0.w),d5
        beq.w   .ret
        bra.w   .p1
.p2_init:
        ; Pass 2: unused slot in map
        movea.l a1,a2
.p2:    moveq   #0,d0
        move.b  (a2)+,d0
        beq.w   .full
        bsr.w   ed_slot_in_use
        bne.w   .p2
        move.b  d5,(a0,d0.w)
        bra.w   .ret
.full:  moveq   #0,d0
.ret:   movem.l (sp)+,d1-d5/a0-a2
        tst.w   d0
        rts

; Returns Z=0 if slot d0 is referenced in ED_LVL cells, Z=1 if free.
ed_slot_in_use:
        movem.l d1-d3/a0,-(sp)
        lea     ED_LVL,a0
        moveq   #0,d2
        move.b  EL_H(a0),d2
        subq.w  #1,d2
        lea     EL_CELLS(a0),a0
.r:     moveq   #0,d3
        move.b  ED_LVL+EL_W,d3
        subq.w  #1,d3
.c:     move.b  (a0,d3.w),d1
        andi.b  #$1f,d1
        cmp.b   d0,d1
        beq.w   .used
        dbra    d3,.c
        lea     64(a0),a0
        dbra    d2,.r
        moveq   #0,d1                   ; Z=1 free
        movem.l (sp)+,d1-d3/a0
        rts
.used:  moveq   #1,d1                   ; Z=0 used
        movem.l (sp)+,d1-d3/a0
        rts

plat_slots: dc.b 2,3,10,11,17,18,19,25,26,27,0
wall_slots: dc.b 4,5,12,13,14,20,21,22,23,28,29,30,31,0
        even

; ---- Canvas Paint / Erase / Click / Pan --------------------------------------
ed_pan_down:
        moveq   #0,d1
        move.b  ED_LVL+EL_H,d1
        subi.w  #12,d1
        bls.w   .no
        cmp.w   cam_row(pc),d1
        bls.w   .no
        addq.w  #1,cam_row
        st      ed_dirty
.no:    rts

ed_pan_right:
        moveq   #0,d1
        move.b  ED_LVL+EL_W,d1
        subi.w  #16,d1
        bls.w   .no
        cmp.w   cam_col(pc),d1
        bls.w   .no
        addq.w  #1,cam_col
        st      ed_dirty
.no:    rts

ed_paint_at_xy:
        movem.l d0-d5/a0,-(sp)
        lsr.w   #4,d4
        add.w   cam_col(pc),d4
        lsr.w   #4,d5
        add.w   cam_row(pc),d5
        cmp.b   ED_LVL+EL_W,d4
        bcc.w   .out
        cmp.b   ED_LVL+EL_H,d5
        bcc.w   .out
        bsr     ed_alloc_slot           ; -> d0 = slot 1..31
        beq.w   .out
        tst.b tile_align
        beq.w   .na
        bset    #5,d0
.na:    mulu    #64,d5
        add.w   d4,d5
        lea     ED_LVL+EL_CELLS,a0
        cmp.b   (a0,d5.w),d0
        beq.w   .out
        bsr     ed_push_undo
        move.b  d0,(a0,d5.w)
        st      ed_dirty
.out:   movem.l (sp)+,d0-d5/a0
        rts

ed_erase_at_xy:
        movem.l d4-d5/a0,-(sp)
        lsr.w   #4,d4
        add.w   cam_col(pc),d4
        lsr.w   #4,d5
        add.w   cam_row(pc),d5
        cmp.b   ED_LVL+EL_W,d4
        bcc.w   .out
        cmp.b   ED_LVL+EL_H,d5
        bcc.w   .out
        mulu    #64,d5
        add.w   d4,d5
        lea     ED_LVL+EL_CELLS,a0
        tst.b   (a0,d5.w)
        beq.w   .out
        bsr     ed_push_undo
        clr.b   (a0,d5.w)
        st      ed_dirty
.out:   movem.l (sp)+,d4-d5/a0
        rts

ed_click_canvas:
        move.b  cur_mode(pc),d0
        beq.w   ed_paint_at_xy
        cmpi.b  #MODE_STRT,d0
        bne.w   .enmy
        bsr     ed_push_undo
        move.w  cam_col(pc),d0
        lsl.w   #4,d0
        add.w   d4,d0
        andi.w  #$fffc,d0
        move.w  d0,ED_LVL+EL_SX
        move.w  cam_row(pc),d0
        lsl.w   #4,d0
        add.w   d5,d0
        andi.w  #$fffc,d0
        move.w  d0,ED_LVL+EL_SY
        st      ed_dirty
        rts
.enmy:  ; ENMY mode: convert (d4,d5) to world (wx,wy)
        move.w  cam_col(pc),d0
        lsl.w   #4,d0
        add.w   d4,d0                   ; wx
        move.w  cam_row(pc),d1
        lsl.w   #4,d1
        add.w   d5,d1                   ; wy
        tst.b   ED_LVL+EL_COUNT
        beq.w   .out
        ; If not dragging patrol box, clicking an enemy selects it!
        tst.b   box_drag
        bne.w   .do_ed
        lea     ED_LVL+EL_ENEMIES,a0
        moveq   #0,d2
        move.b  ED_LVL+EL_COUNT,d2
        subq.w  #1,d2
        moveq   #0,d3
.hit_e: move.w  0(a0),d6
        cmp.w   d6,d0
        blt.w   .hnx
        addi.w  #36,d6
        cmp.w   d6,d0
        bge.w   .hnx
        move.w  2(a0),d6
        cmp.w   d6,d1
        blt.w   .hnx
        addi.w  #28,d6
        cmp.w   d6,d1
        bge.w   .hnx
        cmp.w   sel_enemy(pc),d3
        beq.w   .do_ed                  ; already selected -> move it
        move.w  d3,sel_enemy
        moveq   #0,d6
        move.b  10(a0),d6
        move.w  d6,cur_enemy_type
        st      ed_dirty
        rts
.hnx:   lea     24(a0),a0
        addq.w  #1,d3
        dbra    d2,.hit_e
.do_ed: cmpi.b  #1,box_drag
        beq.s   .no_u
        bsr     ed_push_undo
.no_u:  move.w  sel_enemy(pc),d2
        mulu    #24,d2
        lea     ED_LVL+EL_ENEMIES,a0
        adda.w  d2,a0
        move.b  box_drag(pc),d3
        beq.w   .move_pos
        cmpi.b  #1,d3
        beq.w   .box_min
        ; box_drag == 2 -> sort corners, subtract sprite (w,h) for full-envelope xmax/ymax, clamp enemy
        move.w  box_x1(pc),d2
        cmp.w   d0,d2
        ble.s   .xord
        exg     d0,d2
.xord:  move.w  box_y1(pc),d3
        cmp.w   d1,d3
        ble.s   .yord
        exg     d1,d3
.yord:  move.w  d2,-(sp)
        moveq   #0,d2
        move.b  10(a0),d2
        bsr     ed_enemy_size           ; d6=spr_w, d7=spr_h
        move.w  (sp)+,d2
        sub.w   d6,d0
        cmp.w   d2,d0
        bge.s   .xmax_ok
        move.w  d2,d0
.xmax_ok:
        sub.w   d7,d1
        cmp.w   d3,d1
        bge.s   .ymax_ok
        move.w  d3,d1
.ymax_ok:
        move.w  d2,16(a0)               ; xmin
        move.w  d0,18(a0)               ; xmax
        move.w  d3,20(a0)               ; ymin
        move.w  d1,22(a0)               ; ymax
        ; Clamp enemy (x,y) into [xmin..xmax, ymin..ymax]
        cmp.w   0(a0),d2
        ble.s   .cx1
        move.w  d2,0(a0)
.cx1:   cmp.w   0(a0),d0
        bge.s   .cy0
        move.w  d0,0(a0)
.cy0:   cmp.w   2(a0),d3
        ble.s   .cy1
        move.w  d3,2(a0)
.cy1:   cmp.w   2(a0),d1
        bge.s   .bdone
        move.w  d1,2(a0)
.bdone: clr.b   box_drag
        st      ed_dirty
        rts
.box_min:
        move.w  d0,box_x1
        move.w  d1,box_y1
        move.b  #2,box_drag
        st      ed_dirty
        rts
.move_pos:
        move.w  d0,d2
        sub.w   0(a0),d2                ; dx_shift
        move.w  d1,d3
        sub.w   2(a0),d3                ; dy_shift
        move.w  d0,0(a0)
        move.w  d1,2(a0)
        add.w   d2,16(a0)               ; shift patrol box with enemy
        add.w   d2,18(a0)
        add.w   d3,20(a0)
        add.w   d3,22(a0)
        st      ed_dirty
.out:   rts

; ---- Main Screen Renderer ($78000) -------------------------------------------
ed_render_all:
        movem.l d0-d7/a0-a6,-(sp)
        bsr     ed_cur_restore
        movea.l #$78000,a0
        move.w  #160,d7
        ; Clear playfield (0..255 x 0..183) to colour 0 so EOR tiles match the game
        moveq   #0,d0
        moveq   #0,d1
        move.w  #256,d2
        move.w  #184,d3
        moveq   #0,d4
        bsr     ed_fill_rect
        bsr     ed_draw_playfield
        bsr     ed_draw_side_panel
        bsr     ed_draw_bottom_bar
        bsr     ed_cursor_tick
        movem.l (sp)+,d0-d7/a0-a6
        rts

ed_draw_playfield:
        ; Draw tiles from cam_row-1..cam_row+11, cam_col..cam_col+15
        move.w  cam_row(pc),d5
        subq.w  #1,d5
        bpl.w   .r_ok
        moveq   #0,d5
.r_ok:  move.w  cam_row(pc),d6
        addi.w  #11,d6
.rlp:   cmp.b   ED_LVL+EL_H,d5
        bcc.w   .tiles_done
        move.w  cam_col(pc),d4
        moveq   #15,d3                  ; 16 visible cols
.clp:   cmp.b   ED_LVL+EL_W,d4
        bcc.w   .next_r
        move.w  d5,d0
        mulu    #64,d0
        add.w   d4,d0
        lea     ED_LVL+EL_CELLS,a0
        moveq   #0,d1
        move.b  (a0,d0.w),d1
        move.b  d1,d2
        andi.w  #$1f,d1
        beq.w   .next_c
        lea     ED_LVL+EL_SLOTS,a0
        moveq   #0,d0
        move.b  (a0,d1.w),d0            ; tile index
        move.w  d4,d1
        sub.w   cam_col(pc),d1
        lsl.w   #4,d1                   ; sx = (col-cam_col)*16
        move.w  d5,d7
        sub.w   cam_row(pc),d7
        lsl.w   #4,d7
        btst    #5,d2
        bne.w   .al
        addq.w  #8,d7
.al:    bsr     ed_eor_tile             ; draw tile d0 at (d1=sx, d7=sy) clipped 0..183
.next_c:
        addq.w  #1,d4
        dbra    d3,.clp
.next_r:
        addq.w  #1,d5
        cmp.w   d6,d5
        ble.w   .rlp
.tiles_done:
        ; Draw enemies
        moveq   #0,d6
        move.b  ED_LVL+EL_COUNT,d6
        beq.w   .draw_start
        subq.w  #1,d6
        lea     ED_LVL+EL_ENEMIES,a4
        moveq   #0,d5
.elp:   move.w  0(a4),d0                ; world x
        move.w  2(a4),d1                ; world y
        move.w  cam_col(pc),d2
        lsl.w   #4,d2
        sub.w   d2,d0                   ; sx
        move.w  cam_row(pc),d2
        lsl.w   #4,d2
        sub.w   d2,d1                   ; sy
        moveq   #0,d2
        move.b  10(a4),d2               ; type
        bsr     ed_draw_enemy_type
        ; Patrol box overlay if show_overlays and (cur_mode==ENMY && d5==sel_enemy)
        tst.b show_overlays
        beq.w   .enx
        cmpi.b  #MODE_ENMY,cur_mode
        bne.w   .enx
        cmp.w   sel_enemy(pc),d5
        bne.w   .enx
        bsr     ed_draw_patrol_box
.enx:   lea     24(a4),a4
        addq.w  #1,d5
        dbra    d6,.elp
.draw_start:
        ; Mouse start position
        move.w  ED_LVL+EL_SX,d0
        move.w  ED_LVL+EL_SY,d1
        move.w  cam_col(pc),d2
        lsl.w   #4,d2
        sub.w   d2,d0
        move.w  cam_row(pc),d2
        lsl.w   #4,d2
        sub.w   d2,d1
        moveq   #0,d2                   ; type 0 = mouse
        bsr     ed_draw_enemy_type
        tst.b show_overlays
        beq.w   .pf_done
        cmpi.w  #-16,d0
        ble.w   .pf_done
        cmpi.w  #256,d0
        bge.w   .pf_done
        cmpi.w  #0,d1
        blt.w   .pf_done
        cmpi.w  #176,d1
        bge.w   .pf_done
        movea.l #$78000,a0
        move.w  #160,d7
        lea     str_start_tag(pc),a1
        move.w  col_hi(pc),d2
        bsr     ed_draw_str
.pf_done:
        tst.b   box_drag
        beq.s   .pf_ret
        movea.l #$78000,a0
        move.w  #160,d7
        moveq   #0,d0
        moveq   #0,d1
        move.w  #256,d2
        moveq   #11,d3
        move.w  col_hi(pc),d4
        move.w  col_hi(pc),d5
        bsr     ed_draw_box
        lea     str_pat1(pc),a1
        cmpi.b  #1,box_drag
        beq.s   .p_ban
        lea     str_pat2(pc),a1
.p_ban: moveq   #6,d0
        moveq   #2,d1
        move.w  col_bg(pc),d2
        bsr     ed_draw_str
.pf_ret:
        rts

; Return d6.w = sprite_w, d7.w = sprite_h for enemy type d2.w (0..55)
ed_enemy_size:
        movem.l d2/a0-a1,-(sp)
        moveq   #16,d6
        moveq   #16,d7
        cmpi.w  #56,d2
        bcc.s   .sz_out
        movea.l api_ptr(pc),a0
        movea.l API_ORIG(a0),a0
        lsl.w   #2,d2
        lea     $2792(a0),a1
        move.w  (a1,d2.w),d2            ; first frame index
        mulu    #10,d2
        lea     $2876(a0),a1
        adda.w  d2,a1
        move.w  0(a1),d6
        addq.w  #1,d6
        move.w  2(a1),d7
        addq.w  #1,d7
.sz_out:
        movem.l (sp)+,d2/a0-a1
        rts

ed_draw_patrol_box:
        movem.l d0-d7/a0,-(sp)
        moveq   #0,d2
        move.b  10(a4),d2
        bsr     ed_enemy_size           ; d6=spr_w, d7=spr_h
        move.w  16(a4),d0               ; xmin
        move.w  20(a4),d1               ; ymin
        move.w  18(a4),d2               ; xmax
        add.w   d6,d2
        subq.w  #1,d2                   ; xmax + spr_w - 1
        move.w  22(a4),d3               ; ymax
        add.w   d7,d3
        subq.w  #1,d3                   ; ymax + spr_h - 1
        move.w  cam_col(pc),d4
        lsl.w   #4,d4
        sub.w   d4,d0
        sub.w   d4,d2
        move.w  cam_row(pc),d4
        lsl.w   #4,d4
        sub.w   d4,d1
        sub.w   d4,d3
        ; Clamp to 0..255 x 0..183
        tst.w   d0
        bpl.w   .x0
        moveq   #0,d0
.x0:    tst.w   d1
        bpl.w   .y0
        moveq   #0,d1
.y0:    cmpi.w  #255,d2
        ble.w   .x1
        move.w  #255,d2
.x1:    cmpi.w  #183,d3
        ble.w   .y1
        move.w  #183,d3
.y1:    sub.w   d0,d2
        addq.w  #1,d2
        ble.w   .out
        sub.w   d1,d3
        addq.w  #1,d3
        ble.w   .out
        movea.l #$78000,a0
        move.w  col_hi(pc),d4
        move.w  #160,d7
        bsr     ed_draw_frame
.out:   cmpi.b  #2,box_drag
        bne.s   .ret
        ; Draw 7x7 corner-1 marker centered at (box_x1 - cam_col*16, box_y1 - cam_row*16)
        move.w  box_x1(pc),d0
        move.w  cam_col(pc),d4
        lsl.w   #4,d4
        sub.w   d4,d0
        subq.w  #3,d0
        bpl.s   .mx0
        moveq   #0,d0
.mx0:   cmpi.w  #248,d0
        ble.s   .mx1
        move.w  #248,d0
.mx1:   move.w  box_y1(pc),d1
        move.w  cam_row(pc),d4
        lsl.w   #4,d4
        sub.w   d4,d1
        subq.w  #3,d1
        bpl.s   .my0
        moveq   #0,d1
.my0:   cmpi.w  #176,d1
        ble.s   .my1
        move.w  #176,d1
.my1:   moveq   #7,d2
        moveq   #7,d3
        movea.l #$78000,a0
        move.w  col_hi(pc),d4
        move.w  #160,d7
        bsr     ed_draw_frame
.ret:   movem.l (sp)+,d0-d7/a0
        rts

; EOR 16x16 tile d0 at (d1=sx, d7=sy) onto $78000, clipped to y in [0..183]
ed_eor_tile:
        movem.l d0-d7/a0-a1,-(sp)
        tst.w   d1
        bmi.w   .out
        cmpi.w  #256,d1
        bcc.w   .out
        lsl.l   #7,d0
        movea.l api_ptr(pc),a0
        movea.l API_ORIG(a0),a0
        add.l   $2674(a0),d0            ; tile base pointer ($48000 + 92*128)
        movea.l d0,a1                   ; tile data (16 lines * 8 bytes)
        moveq   #15,d3                  ; 16 lines
        moveq   #0,d2                   ; first line
.row:   move.w  d7,d4
        add.w   d2,d4
        bmi.w   .nx
        cmpi.w  #184,d4
        bcc.w   .nx
        mulu    #160,d4
        move.w  d1,d5
        lsr.w   #1,d5                   ; (sx/16)*8
        add.w   d5,d4
        movea.l #$78000,a0
        adda.l  d4,a0
        move.l  (a1)+,d6
        eor.l   d6,(a0)+
        move.l  (a1)+,d6
        eor.l   d6,(a0)+
        bra.w   .cnt
.nx:    addq.l  #8,a1
.cnt:   addq.w  #1,d2
        dbra    d3,.row
.out:   movem.l (sp)+,d0-d7/a0-a1
        rts

; ---- Real MON1-4.PI1 Sprite Drawer (clipped to 0..255 x 0..183) ---------------
; Draw enemy type d2 at (d0=sx, d1=sy) onto $78000. Preserves d0-d1.
ed_draw_enemy_type:
        movem.l d0-d7/a0-a4,-(sp)
        cmpi.w  #56,d2
        bcc     .out
        movea.l api_ptr(pc),a0
        movea.l API_ORIG(a0),a0
        move.w  d2,d3
        lsl.w   #2,d3
        lea     $2792(a0),a1
        move.w  (a1,d3.w),d4            ; first frame index (0..190)
        cmpi.w  #191,d4
        bcc     .out
        mulu    #10,d4
        lea     $2876(a0),a1
        adda.w  d4,a1                   ; frame: w-1(w), h-1(w), groups(w), data_ptr(l)
        move.w  0(a1),d2                ; w-1
        addq.w  #1,d2                   ; width px
        move.w  2(a1),d3                ; h-1
        addq.w  #1,d3                   ; height px
        move.w  d2,d4
        addi.w  #15,d4
        lsr.w   #4,d4                   ; groups per line (1..4)
        movea.l 6(a1),a1                ; cut sprite data (groups * 8 bytes/row)
        move.w  d0,d5
        andi.w  #$f,d5                  ; x shift 0..15
        moveq   #0,d6                   ; row 0..h-1
.row:   move.w  d1,d7
        add.w   d6,d7                   ; screen y
        bmi.w   .skip_row
        cmp.w   ed_clip_h(pc),d7
        bcc.w   .out
        move.w  d7,d2
        mulu    #160,d2
        movea.l #$78000,a0
        adda.l  d2,a0                   ; row base
        moveq   #0,d7                   ; group index 0..d4-1
.grp:   move.w  d0,d2
        andi.w  #$fff0,d2
        move.w  d7,d3
        lsl.w   #4,d3
        add.w   d3,d2                   ; group screen x (multiple of 16)
        ; Compute non-transparent 16-bit mask of sprite group
        move.w  (a1),d3
        or.w    2(a1),d3
        or.w    4(a1),d3
        or.w    6(a1),d3
        beq.w   .nx_g
        ; Plot left half (if d2 in 0..ed_clip_w-1)
        cmp.w   ed_clip_w(pc),d2
        bcc.w   .chk_rt
        move.w  d2,d3
        lsr.w   #1,d3
        lea     (a0,d3.w),a4            ; dst group
        moveq   #0,d3
        move.w  (a1),d3
        or.w    2(a1),d3
        or.w    4(a1),d3
        or.w    6(a1),d3
        swap    d3
        lsr.l   d5,d3
        swap    d3                      ; left-group mask
        not.w   d3
        and.w   d3,(a4)
        and.w   d3,2(a4)
        and.w   d3,4(a4)
        and.w   d3,6(a4)
        moveq   #0,d3
        move.w  0(a1),d3
        swap    d3
        lsr.l   d5,d3
        swap    d3
        or.w    d3,(a4)
        moveq   #0,d3
        move.w  2(a1),d3
        swap    d3
        lsr.l   d5,d3
        swap    d3
        or.w    d3,2(a4)
        moveq   #0,d3
        move.w  4(a1),d3
        swap    d3
        lsr.l   d5,d3
        swap    d3
        or.w    d3,4(a4)
        moveq   #0,d3
        move.w  6(a1),d3
        swap    d3
        lsr.l   d5,d3
        swap    d3
        or.w    d3,6(a4)
.chk_rt:
        tst.w   d5
        beq.w   .nx_g
        addi.w  #16,d2
        cmp.w   ed_clip_w(pc),d2
        bcc.w   .nx_g
        move.w  d2,d3
        lsr.w   #1,d3
        lea     (a0,d3.w),a4
        moveq   #0,d3
        move.w  (a1),d3
        or.w    2(a1),d3
        or.w    4(a1),d3
        or.w    6(a1),d3
        swap    d3
        lsr.l   d5,d3                   ; right-group mask in low word
        not.w   d3
        and.w   d3,(a4)
        and.w   d3,2(a4)
        and.w   d3,4(a4)
        and.w   d3,6(a4)
        moveq   #0,d3
        move.w  0(a1),d3
        swap    d3
        lsr.l   d5,d3
        or.w    d3,(a4)
        moveq   #0,d3
        move.w  2(a1),d3
        swap    d3
        lsr.l   d5,d3
        or.w    d3,2(a4)
        moveq   #0,d3
        move.w  4(a1),d3
        swap    d3
        lsr.l   d5,d3
        or.w    d3,4(a4)
        moveq   #0,d3
        move.w  6(a1),d3
        swap    d3
        lsr.l   d5,d3
        or.w    d3,6(a4)
.nx_g:  addq.l  #8,a1
        addq.w  #1,d7
        cmp.w   d4,d7
        blt     .grp
        bra.w   .row_end
.skip_row:
        move.w  d4,d7
        lsl.w   #3,d7
        adda.w  d7,a1
.row_end:
        addq.w  #1,d6
        ; compare against height (re-read h-1 from frame table? keep in stack or use d6 < h)
        movea.l api_ptr(pc),a0
        movea.l API_ORIG(a0),a0
        move.w  8(sp),d3                ; saved d2 = type
        lsl.w   #2,d3
        lea     $2792(a0),a2
        move.w  (a2,d3.w),d3
        mulu    #10,d3
        lea     $2876(a0),a2
        move.w  2(a2,d3.w),d3           ; h-1
        cmp.w   d3,d6
        ble     .row
.out:   movem.l (sp)+,d0-d7/a0-a4
        rts

; ---- Side Panel (x=256..319, y=0..183) ---------------------------------------
ed_draw_side_panel:
        movea.l #$78000,a0
        move.w  #160,d7
        move.w  #256,d0
        moveq   #0,d1
        moveq   #64,d2
        move.w  #184,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box

        ; Header: LV nn/NN
        lea     ed_str_buf(pc),a3
        move.b  #'L',(a3)+
        move.b  #'V',(a3)+
        move.w  cur_lvl(pc),d4
        addq.w  #1,d4
        bsr     ed_fmt_u2
        move.b  #'/',(a3)+
        lea     ED_PACK,a1
        move.w  6(a1),d4
        bsr     ed_fmt_u2
        clr.b   (a3)
        move.w  #260,d0
        moveq   #4,d1
        move.w  col_hi(pc),d2
        lea     ed_str_buf(pc),a1
        bsr     ed_draw_str

        ; Size + Scroll: "32x24 S"
        lea     ed_str_buf(pc),a3
        moveq   #0,d4
        move.b  ED_LVL+EL_W,d4
        bsr     ed_fmt_u2
        move.b  #'X',(a3)+
        moveq   #0,d4
        move.b  ED_LVL+EL_H,d4
        bsr     ed_fmt_u2
        move.b  #' ',(a3)+
        move.b  #'F',d0
        btst    #0,ED_LVL+EL_FLAGS+1
        beq.w   .sc_f
        move.b  #'S',d0
.sc_f:  move.b  d0,(a3)+
        clr.b   (a3)
        move.w  #260,d0
        moveq   #14,d1
        move.w  col_fg(pc),d2
        lea     ed_str_buf(pc),a1
        bsr     ed_draw_str

        ; Used slots: "SL:nn/31"
        bsr     ed_count_used_slots     ; -> d4
        lea     ed_str_buf(pc),a3
        move.b  #'S',(a3)+
        move.b  #'L',(a3)+
        move.b  #':',(a3)+
        bsr     ed_fmt_u2
        move.b  #'/',(a3)+
        move.b  #'3',(a3)+
        move.b  #'1',(a3)+
        clr.b   (a3)
        move.w  #260,d0
        moveq   #24,d1
        move.w  col_fg(pc),d2
        lea     ed_str_buf(pc),a1
        bsr     ed_draw_str

        ; Mode-specific area (y=34..125) framed & bannered in col_hi to match active tab
        move.w  #257,d0
        moveq   #34,d1
        moveq   #62,d2
        moveq   #92,d3
        move.w  col_hi(pc),d4
        bsr     ed_draw_frame
        move.w  #257,d0
        moveq   #34,d1
        moveq   #62,d2
        moveq   #11,d3
        move.w  col_hi(pc),d4
        move.w  col_hi(pc),d5
        bsr     ed_draw_box
        moveq   #0,d0
        move.b  cur_mode(pc),d0
        add.w   d0,d0
        lea     mode_hdr_strs(pc),a1
        adda.w  (a1,d0.w),a1
        move.w  #261,d0
        moveq   #36,d1
        move.w  col_bg(pc),d2
        bsr     ed_draw_str

        move.b  cur_mode(pc),d0
        beq.w   .m_tile
        cmpi.b  #MODE_ENMY,d0
        beq.w   .m_enmy
        ; MODE_STRT
        move.w  #260,d0
        moveq   #50,d1
        move.w  col_fg(pc),d2
        lea     str_m_strt2(pc),a1
        bsr     ed_draw_str
        lea     str_face_r(pc),a1
        btst    #3,ED_LVL+EL_SFLAGS
        beq.w   .fc
        lea     str_face_l(pc),a1
.fc:    move.w  #260,d0
        moveq   #64,d1
        moveq   #56,d2
        moveq   #14,d3
        move.w  col_hi(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #264,d0
        moveq   #68,d1
        move.w  col_fg(pc),d2
        bsr     ed_draw_str
        bra.w   .common_btns

.m_tile:
        ; Active tile preview at (280, 48)
        move.w  #278,d0
        moveq   #47,d1
        moveq   #20,d2
        moveq   #18,d3
        move.w  col_hi(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  cur_tile(pc),d0
        move.w  #280,d1
        moveq   #48,d2
        bsr     ed_draw_tile_abs
        ; Role button (y=67..77)
        move.w  #260,d0
        moveq   #67,d1
        moveq   #56,d2
        moveq   #10,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #0,d0
        move.b  cur_role(pc),d0
        mulu    #5,d0
        lea     role_names(pc),a1
        adda.w  d0,a1
        move.w  #266,d0
        moveq   #69,d1
        move.w  col_hi(pc),d2
        bsr     ed_draw_str
        ; [8PX] align toggle (y=79..89)
        move.w  #260,d0
        moveq   #79,d1
        moveq   #56,d2
        moveq   #10,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        lea     str_al_16(pc),a1
        tst.b tile_align
        bne.w   .al16
        lea     str_al_08(pc),a1
.al16:  move.w  #264,d0
        moveq   #81,d1
        move.w  col_fg(pc),d2
        bsr     ed_draw_str
        ; [PICK] button (y=91..101)
        move.w  #260,d0
        moveq   #91,d1
        moveq   #56,d2
        moveq   #10,d3
        move.w  col_hi(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #268,d0
        moveq   #93,d1
        move.w  col_hi(pc),d2
        lea     str_pick(pc),a1
        bsr     ed_draw_str
        ; 2 Recent tiles (16-px aligned at x=272, 288, y=105..123)
        move.w  #271,d0
        moveq   #104,d1
        moveq   #34,d2
        moveq   #18,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        lea     recent_tiles(pc),a1
        move.w  0(a1),d0
        move.w  #272,d1
        moveq   #105,d2
        bsr     ed_draw_tile_abs
        lea     recent_tiles(pc),a1
        move.w  2(a1),d0
        move.w  #288,d1
        moveq   #105,d2
        bsr     ed_draw_tile_abs
        bra.w   .common_btns

.m_enmy:
        ; Enemy count / selector: "01/07 M15" (y=48)
        lea     ed_str_buf(pc),a3
        move.w  sel_enemy(pc),d4
        addq.w  #1,d4
        tst.b   ED_LVL+EL_COUNT
        bne.w   .eh
        moveq   #0,d4
.eh:    bsr     ed_fmt_u2
        move.b  #'/',(a3)+
        moveq   #0,d4
        move.b  ED_LVL+EL_COUNT,d4
        bsr     ed_fmt_u2
        move.b  #' ',(a3)+
        move.b  #'M',(a3)+
        move.b  #'1',(a3)+
        move.b  #'5',(a3)+
        clr.b   (a3)
        move.w  #259,d0
        moveq   #48,d1
        move.w  col_hi(pc),d2
        lea     ed_str_buf(pc),a1
        bsr     ed_draw_str
        ; [<] [>] buttons (y=57..67)
        move.w  #260,d0
        moveq   #57,d1
        moveq   #26,d2
        moveq   #10,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #270,d0
        moveq   #59,d1
        move.w  col_fg(pc),d2
        lea     str_lt(pc),a1
        bsr     ed_draw_str
        move.w  #290,d0
        moveq   #57,d1
        moveq   #26,d2
        moveq   #10,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #300,d0
        moveq   #59,d1
        move.w  col_fg(pc),d2
        lea     str_gt(pc),a1
        bsr     ed_draw_str
        ; [PICK Tnn] visual enemy picker (y=69..79)
        move.w  #260,d0
        moveq   #69,d1
        moveq   #56,d2
        moveq   #10,d3
        move.w  col_hi(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        lea     ed_str_buf(pc),a3
        move.b  #'P',(a3)+
        move.b  #'I',(a3)+
        move.b  #'C',(a3)+
        move.b  #'K',(a3)+
        move.b  #' ',(a3)+
        move.b  #'T',(a3)+
        move.w  cur_enemy_type(pc),d4
        tst.b   ED_LVL+EL_COUNT
        beq.w   .tp0
        bsr     ed_sel_enemy_ptr
        moveq   #0,d4
        move.b  10(a0),d4
        movea.l #$78000,a0
.tp0:   bsr     ed_fmt_u2
        clr.b   (a3)
        move.w  #263,d0
        moveq   #71,d1
        move.w  col_hi(pc),d2
        lea     ed_str_buf(pc),a1
        bsr     ed_draw_str
        ; [PATROL] / [CANCEL] (y=81..91)
        move.w  #260,d0
        moveq   #81,d1
        moveq   #56,d2
        moveq   #10,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        move.w  col_hi(pc),d2
        tst.b   box_drag
        beq.s   .nbx
        move.w  col_hi(pc),d4
        move.w  col_hi(pc),d5
        move.w  col_bg(pc),d2
.nbx:   move.w  d2,-(sp)
        moveq   #56,d2
        bsr     ed_draw_box
        move.w  (sp)+,d2
        lea     str_box(pc),a1
        move.w  #268,d0
        tst.b   box_drag
        beq.s   .pb_dr
        lea     str_cancel(pc),a1
.pb_dr: moveq   #83,d1
        bsr     ed_draw_str
        ; [X:+1] [Y: 0] live speed buttons (y=93..103)
        move.w  #260,d0
        moveq   #93,d1
        moveq   #26,d2
        moveq   #10,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #290,d0
        moveq   #93,d1
        moveq   #26,d2
        moveq   #10,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #0,d4                   ; default dx=0, dy=0 if no enemies
        moveq   #0,d5
        tst.b   ED_LVL+EL_COUNT
        beq.s   .fmt_xy
        bsr     ed_sel_enemy_ptr
        move.b  12(a0),d4
        move.b  14(a0),d5
        movea.l #$78000,a0
.fmt_xy:
        lea     ed_str_buf(pc),a3
        move.b  #'X',(a3)+
        move.b  #':',(a3)+
        move.b  d4,d0
        bsr     ed_fmt_s1
        clr.b   (a3)
        move.w  #261,d0
        moveq   #95,d1
        move.w  col_fg(pc),d2
        lea     ed_str_buf(pc),a1
        bsr     ed_draw_str
        lea     ed_str_buf(pc),a3
        move.b  #'Y',(a3)+
        move.b  #':',(a3)+
        move.b  d5,d0
        bsr     ed_fmt_s1
        clr.b   (a3)
        move.w  #291,d0
        moveq   #95,d1
        move.w  col_fg(pc),d2
        lea     ed_str_buf(pc),a1
        bsr     ed_draw_str
        ; [ADD] [DEL] (y=105..115)
        move.w  #260,d0
        moveq   #105,d1
        moveq   #26,d2
        moveq   #10,d3
        move.w  col_hi(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #264,d0
        moveq   #107,d1
        move.w  col_hi(pc),d2
        lea     str_add(pc),a1
        bsr     ed_draw_str
        move.w  #290,d0
        moveq   #105,d1
        moveq   #26,d2
        moveq   #10,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #294,d0
        moveq   #107,d1
        move.w  col_fg(pc),d2
        lea     str_del(pc),a1
        bsr     ed_draw_str
        ; [OPTS] button (y=116..125)
        move.w  #260,d0
        moveq   #116,d1
        moveq   #56,d2
        moveq   #9,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #276,d0
        moveq   #117,d1
        move.w  col_hi(pc),d2
        lea     str_opts(pc),a1
        bsr     ed_draw_str

.common_btns:
        ; [MUS:OFF]/[MUS:ON ] (y=128..137)
        move.w  #260,d0
        move.w  #128,d1
        moveq   #56,d2
        moveq   #9,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        lea     str_mus_off(pc),a1
        tst.b   ed_muted
        bne.w   .m_dr
        lea     str_mus_on(pc),a1
.m_dr:  move.w  #264,d0
        move.w  #129,d1
        move.w  col_hi(pc),d2
        bsr     ed_draw_str

        ; Pan buttons: U(280,139) L(260,149) R(298,149) D(280,159)
        move.w  #280,d0
        move.w  #139,d1
        moveq   #16,d2
        moveq   #9,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #285,d0
        move.w  #140,d1
        move.w  col_fg(pc),d2
        lea     str_u(pc),a1
        bsr     ed_draw_str

        move.w  #260,d0
        move.w  #149,d1
        moveq   #18,d2
        moveq   #9,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #266,d0
        move.w  #150,d1
        move.w  col_fg(pc),d2
        lea     str_lt(pc),a1
        bsr     ed_draw_str

        move.w  #298,d0
        move.w  #149,d1
        moveq   #18,d2
        moveq   #9,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #304,d0
        move.w  #150,d1
        move.w  col_fg(pc),d2
        lea     str_gt(pc),a1
        bsr     ed_draw_str

        move.w  #280,d0
        move.w  #159,d1
        moveq   #16,d2
        moveq   #9,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #285,d0
        move.w  #160,d1
        move.w  col_fg(pc),d2
        lea     str_d(pc),a1
        bsr     ed_draw_str

        ; [UNDO] [BOX] (y=171..182)
        move.w  #260,d0
        move.w  #171,d1
        moveq   #28,d2
        moveq   #11,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #262,d0
        move.w  #173,d1
        move.w  col_fg(pc),d2
        lea     str_und(pc),a1
        bsr     ed_draw_str

        move.w  #290,d0
        move.w  #171,d1
        moveq   #26,d2
        moveq   #11,d3
        move.w  col_fg(pc),d4
        tst.b   show_overlays
        beq.w   .bxb
        move.w  col_hi(pc),d4
.bxb:   move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #294,d0
        move.w  #173,d1
        move.w  col_fg(pc),d2
        lea     str_ovr(pc),a1
        bsr     ed_draw_str
        rts

; Draw tile d0 (16x16) raw-copied at (d1=x, d2=y) onto $78000 (no clipping, UI preview)
ed_draw_tile_abs:
        movem.l d0-d3/a0-a1,-(sp)
        lsl.l   #7,d0
        movea.l api_ptr(pc),a0
        movea.l API_ORIG(a0),a0
        add.l   $2674(a0),d0
        movea.l d0,a1
        mulu    #160,d2
        move.w  d1,d3
        andi.w  #$fff0,d3
        lsr.w   #1,d3
        add.w   d3,d2
        movea.l #$78000,a0
        adda.l  d2,a0
        moveq   #15,d3
.lp:    move.l  (a1)+,(a0)
        move.l  (a1)+,4(a0)
        lea     160(a0),a0
        dbra    d3,.lp
        movem.l (sp)+,d0-d3/a0-a1
        rts

ed_count_used_slots:
        movem.l d0/a0,-(sp)
        moveq   #0,d4
        moveq   #1,d0
.lp:    bsr     ed_slot_in_use
        beq.w   .nx
        addq.w  #1,d4
.nx:    addq.w  #1,d0
        cmpi.w  #32,d0
        blt.w   .lp
        movem.l (sp)+,d0/a0
        rts

; ---- Bottom Command Bar (y=184..199, 8 x 40 px buttons) ----------------------
ed_draw_bottom_bar:
        moveq   #0,d6
.lp:    move.w  d6,d0
        mulu    #40,d0
        move.w  #184,d1
        moveq   #40,d2
        moveq   #16,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        cmp.b   cur_mode(pc),d6
        bne.w   .bx
        move.w  col_hi(pc),d4
        move.w  col_hi(pc),d5           ; solid highlight tab for active mode
.bx:    bsr     ed_draw_box
        lea     bar_strs(pc),a1
        move.w  d6,d2
        add.w   d2,d2
        adda.w  (a1,d2.w),a1
        addq.w  #8,d0
        move.w  #189,d1
        move.w  col_fg(pc),d2
        cmp.b   cur_mode(pc),d6
        bne.w   .st
        move.w  col_bg(pc),d2           ; inverted dark text on active tab
.st:    bsr     ed_draw_str
        addq.w  #1,d6
        cmpi.w  #8,d6
        blt.w   .lp
        rts

ed_click_bar:
        ; d4 = mx (0..319) -> button 0..7
        lsr.w   #3,d4
        ext.l   d4
        divu    #5,d4                   ; mx / 40
        cmpi.w  #3,d4
        bcs.w   .set_mode
        cmpi.w  #3,d4
        bne.w   .b4
        bsr     ed_modal_pal
        st      ed_dirty
        bra     ed_main_loop
.b4:    cmpi.w  #4,d4
        bne.w   .b5
        bsr     ed_modal_map
        st      ed_dirty
        bra     ed_main_loop
.b5:    cmpi.w  #5,d4
        bne.w   .b6
        bsr     ed_modal_pack
        st      ed_dirty
        bra     ed_main_loop
.b6:    cmpi.w  #6,d4
        bne.w   .b7
        bra     ed_exit_test
.b7:    bsr     ed_modal_file
        tst.w ed_exit_code
        beq     ed_exit_cancel
        st      ed_dirty
        bra     ed_main_loop
.set_mode:
        move.b  d4,cur_mode
        clr.b   box_drag
        st      ed_dirty
        bra     ed_main_loop

; ---- Side Panel Click Handler ------------------------------------------------
ed_click_panel:
        ; Common bottom area first (y >= 128)
        cmpi.w  #128,d5
        blt.w   .mode_area
        cmpi.w  #139,d5
        bge.w   .p_up
        not.b   ed_muted
        bsr     ed_apply_mute
        st      ed_dirty
        bra     ed_main_loop
.p_up:  cmpi.w  #149,d5
        bge.w   .p1
        tst.w cam_row
        beq     ed_main_loop
        subq.w  #1,cam_row
        st      ed_dirty
        bra     ed_main_loop
.p1:    cmpi.w  #159,d5
        bge.w   .p2
        cmpi.w  #288,d4
        bge.w   .pr
        tst.w cam_col
        beq     ed_main_loop
        subq.w  #1,cam_col
        st      ed_dirty
        bra     ed_main_loop
.pr:    bsr     ed_pan_right
        bra     ed_main_loop
.p2:    cmpi.w  #170,d5
        bge.w   .p3
        bsr     ed_pan_down
        bra     ed_main_loop
.p3:    cmpi.w  #289,d4
        bge.w   .ovr
        bsr     ed_pop_undo
        st      ed_dirty
        bra     ed_main_loop
.ovr:   not.b   show_overlays
        st      ed_dirty
        bra     ed_main_loop

.mode_area:
        move.b  cur_mode(pc),d0
        beq.w   .ptile
        cmpi.b  #MODE_ENMY,d0
        beq.w   .penmy
        ; STRT: toggle facing at y=64..78
        cmpi.w  #64,d5
        blt     ed_main_loop
        cmpi.w  #78,d5
        bgt     ed_main_loop
        bsr     ed_push_undo
        bchg    #3,ED_LVL+EL_SFLAGS
        st      ed_dirty
        bra     ed_main_loop

.ptile: cmpi.w  #67,d5
        blt     ed_main_loop
        cmpi.w  #78,d5
        bge.w   .pt1
        move.b  cur_role(pc),d0
        addq.b  #1,d0
        cmpi.b  #6,d0
        bcs.w   .sr
        moveq   #0,d0
.sr:    move.b  d0,cur_role
        st      ed_dirty
        bra     ed_main_loop
.pt1:   cmpi.w  #90,d5
        bge.w   .pt2
        not.b   tile_align
        st      ed_dirty
        bra     ed_main_loop
.pt2:   cmpi.w  #103,d5
        bge.w   .pt3
        bsr     ed_modal_tiles
        st      ed_dirty
        bra     ed_main_loop
.pt3:   cmpi.w  #104,d5
        blt     ed_main_loop
        cmpi.w  #123,d5
        bgt     ed_main_loop
        cmpi.w  #272,d4
        blt     ed_main_loop
        cmpi.w  #304,d4
        bge     ed_main_loop
        lea     recent_tiles(pc),a0
        move.w  0(a0),cur_tile
        cmpi.w  #288,d4
        blt.s   .rc_ok
        move.w  2(a0),cur_tile
.rc_ok: st      ed_dirty
        bra     ed_main_loop

.penmy: cmpi.w  #57,d5
        blt     ed_main_loop
        cmpi.w  #68,d5
        bge.w   .pe1
        tst.b   ED_LVL+EL_COUNT
        beq     ed_main_loop
        clr.b   box_drag
        cmpi.w  #288,d4
        bge.w   .en_nx
        tst.w sel_enemy
        beq     ed_main_loop
        subq.w  #1,sel_enemy
        st      ed_dirty
        bra     ed_main_loop
.en_nx: move.w  sel_enemy(pc),d0
        addq.w  #1,d0
        cmp.b   ED_LVL+EL_COUNT,d0
        bcc     ed_main_loop
        move.w  d0,sel_enemy
        st      ed_dirty
        bra     ed_main_loop
.pe1:   cmpi.w  #80,d5
        bge.w   .pe2
        clr.b   box_drag
        bsr     ed_modal_enemies
        st      ed_dirty
        bra     ed_main_loop
.pe2:   cmpi.w  #92,d5
        bge.w   .pe3
        tst.b   ED_LVL+EL_COUNT
        beq     ed_main_loop
        tst.b   box_drag
        beq.s   .bx_on
        clr.b   box_drag
        st      ed_dirty
        bra     ed_main_loop
.bx_on: move.b  #1,box_drag
        st      ed_dirty
        bra     ed_main_loop
.pe3:   cmpi.w  #104,d5
        bge.w   .pe4
        tst.b   ED_LVL+EL_COUNT
        beq     ed_main_loop
        bsr     ed_push_undo
        bsr     ed_sel_enemy_ptr
        cmpi.w  #288,d4
        bge.w   .dy_p
        addq.b  #1,12(a0)               ; cycle dx (-2..+2)
        cmpi.b  #3,12(a0)
        blt.s   .dx_ok
        move.b  #-2,12(a0)
.dx_ok: tst.b   12(a0)
        bne.s   .dx_nz
        clr.b   13(a0)                  ; x_rate = 0 when dx == 0
        bra.s   .dx_dn
.dx_nz: tst.b   13(a0)
        bne.s   .dx_rt
        move.b  #$ff,13(a0)             ; default x_rate = $ff when dx becomes non-zero
.dx_rt: btst    #1,4(a0)                ; pre-shift bit ($0200) set?
        bne.s   .dx_sh
        move.w  #$0704,4(a0)            ; upgrade to masked + pre-shift for smooth 1px X motion
        move.w  #$0102,8(a0)            ; and proper background restore
.dx_sh: move.w  16(a0),d0
        cmp.w   18(a0),d0
        bne.s   .dx_dn
        move.w  0(a0),d0
        subi.w  #32,d0
        bpl.s   .dx_mn
        moveq   #0,d0
.dx_mn: move.w  d0,16(a0)
        move.w  0(a0),d0
        addi.w  #32,d0
        move.w  d0,18(a0)
.dx_dn: st      ed_dirty
        bra     ed_main_loop
.dy_p:  addq.b  #1,14(a0)               ; cycle dy (-2..+2)
        cmpi.b  #3,14(a0)
        blt.s   .dy_ok
        move.b  #-2,14(a0)
.dy_ok: tst.b   14(a0)
        bne.s   .dy_nz
        clr.b   15(a0)                  ; y_rate = 0 when dy == 0
        bra.s   .dy_dn
.dy_nz: tst.b   15(a0)
        bne.s   .dy_rt
        move.b  #$ff,15(a0)             ; default y_rate = $ff when dy becomes non-zero
.dy_rt: move.w  20(a0),d0
        cmp.w   22(a0),d0
        bne.s   .dy_dn
        move.w  2(a0),d0
        subi.w  #16,d0
        bpl.s   .dy_mn
        moveq   #0,d0
.dy_mn: move.w  d0,20(a0)
        move.w  2(a0),d0
        addi.w  #16,d0
        move.w  d0,22(a0)
.dy_dn: st      ed_dirty
        bra     ed_main_loop
.pe4:   cmpi.w  #116,d5
        bge.w   .pe5
        cmpi.w  #288,d4
        bge.w   .ed_del
        ; Add enemy (max 15)
        moveq   #0,d0
        move.b  ED_LVL+EL_COUNT,d0
        cmpi.w  #15,d0
        bcc     ed_main_loop
        clr.b   box_drag
        bsr     ed_push_undo
        move.w  d0,sel_enemy
        addq.b  #1,ED_LVL+EL_COUNT
        bsr     ed_sel_enemy_ptr
        move.w  cam_col(pc),d1
        lsl.w   #4,d1
        addi.w  #96,d1
        move.w  d1,0(a0)
        move.w  cam_row(pc),d2
        lsl.w   #4,d2
        addi.w  #80,d2
        move.w  d2,2(a0)
        move.w  #$0704,4(a0)            ; masked draw
        move.w  #4,6(a0)                ; anim delay
        move.w  #$0102,8(a0)            ; restore
        move.w  cur_enemy_type(pc),d3
        bsr     ed_enemy_default_flags  ; -> d0.b ($04 for L/R pairs, else $00)
        lsl.w   #8,d3
        or.b    d0,d3
        move.w  d3,10(a0)
        move.w  #$0000,12(a0)           ; dx=0, rate=0 (stationary until user sets X)
        move.w  #$0000,14(a0)           ; dy=0, rate=0
        move.w  d1,d3
        subi.w  #32,d3
        bpl.s   .ax0
        moveq   #0,d3
.ax0:   move.w  d3,16(a0)               ; xmin = max(0, x-32)
        moveq   #0,d3
        move.b  ED_LVL+EL_W,d3
        lsl.w   #4,d3
        subi.w  #32,d3
        move.w  d1,d4
        addi.w  #32,d4
        cmp.w   d3,d4
        ble.s   .ax1
        move.w  d3,d4
.ax1:   cmp.w   d1,d4
        bge.s   .ax2
        move.w  d1,d4
.ax2:   move.w  d4,18(a0)               ; xmax = min(W*16-32, x+32)
        move.w  d2,20(a0)
        move.w  d2,22(a0)
        st      ed_dirty
        bra     ed_main_loop
.ed_del:
        clr.b   box_drag
        moveq   #0,d0
        move.b  ED_LVL+EL_COUNT,d0
        beq     ed_main_loop
        bsr     ed_push_undo
        subq.w  #1,d0
        move.b  d0,ED_LVL+EL_COUNT
        move.w  sel_enemy(pc),d1
        cmp.w   d0,d1
        bcc.w   .dl_clamp
        ; Shift remaining enemies down
        move.w  d0,d2
        sub.w   d1,d2
        mulu    #24,d2
        bsr     ed_sel_enemy_ptr
        lea     24(a0),a1
        subq.w  #1,d2
.shf:   move.b  (a1)+,(a0)+
        dbra    d2,.shf
        bra.w   .dl_ok
.dl_clamp:
        tst.w   d0
        beq.w   .dl_z
        subq.w  #1,d0
.dl_z:  move.w  d0,sel_enemy
.dl_ok: st      ed_dirty
        bra     ed_main_loop
.pe5:   tst.b   ED_LVL+EL_COUNT
        beq     ed_main_loop
        clr.b   box_drag
        bsr     ed_modal_enemy_opts
        st      ed_dirty
        bra     ed_main_loop

; Return d0.b = $04 (flip_on_x_bounce) for L/R pairs (10,14,40,50,52), $08 (rideable) for platforms (28,42), else $00
ed_enemy_default_flags:
        moveq   #0,d0
        cmpi.w  #28,d3
        beq.s   .ride
        cmpi.w  #42,d3
        beq.s   .ride
        cmpi.w  #10,d3
        beq.s   .flip
        cmpi.w  #14,d3
        beq.s   .flip
        cmpi.w  #40,d3
        beq.s   .flip
        cmpi.w  #50,d3
        beq.s   .flip
        cmpi.w  #52,d3
        bne.s   .done
.flip:  moveq   #4,d0
        rts
.ride:  moveq   #8,d0
.done:  rts

ed_sel_enemy_ptr:
        move.w  sel_enemy(pc),d2
        mulu    #24,d2
        lea     ED_LVL+EL_ENEMIES,a0
        adda.w  d2,a0
        rts

; ---- Host API Trampolines ----------------------------------------------------
ed_draw_str:
        move.l  a4,-(sp)
        movea.l api_ptr(pc),a4
        movea.l API_DRAW_STR(a4),a4
        jsr     (a4)
        movea.l (sp)+,a4
        rts
ed_fill_rect:
        move.l  a4,-(sp)
        movea.l api_ptr(pc),a4
        movea.l API_FILL_RECT(a4),a4
        jsr     (a4)
        movea.l (sp)+,a4
        rts
ed_draw_frame:
        move.l  a4,-(sp)
        movea.l api_ptr(pc),a4
        movea.l API_DRAW_FRAME(a4),a4
        jsr     (a4)
        movea.l (sp)+,a4
        rts
ed_draw_box:
        move.l  a4,-(sp)
        movea.l api_ptr(pc),a4
        movea.l API_DRAW_BOX(a4),a4
        jsr     (a4)
        movea.l (sp)+,a4
        rts

ed_fmt_u2:
        ext.l   d4
        divu    #10,d4
        addi.b  #'0',d4
        move.b  d4,(a3)+
        swap    d4
        addi.b  #'0',d4
        move.b  d4,(a3)+
        rts

; Format signed byte d0 (-9..+9) as "+n", "-n", or " 0" into (a3)+
ed_fmt_s1:
        ext.w   d0
        beq.s   .z
        bpl.s   .pos
        move.b  #'-',(a3)+
        neg.w   d0
        bra.s   .dig
.pos:   move.b  #'+',(a3)+
        bra.s   .dig
.z:     move.b  #' ',(a3)+
.dig:   addi.b  #'0',d0
        move.b  d0,(a3)+
        rts

; =============================================================================
; Modals: TILE Picker, PAL & Settings, MAP Minimap, PACK Manager, FILE Save/Load
; =============================================================================

; Helper: wait for next VBL, update cursor, return edge keys (d0) & fresh click (d2 bit 1, d4=x, d5=y)
ed_modal_poll:
        bsr     ed_wait_vbl
        bsr     ed_cursor_tick
        bsr     ed_read_keys            ; d0 = edge keys
        movea.l api_ptr(pc),a0
        movea.l API_MBTN(a0),a1
        move.b  (a1),d2
        move.b  prev_mbtn(pc),d3
        move.b  d2,prev_mbtn
        moveq   #0,d6                   ; d6.b = 1 if fresh left click
        btst    #1,d2
        beq.w   .no_clk
        btst    #1,d3
        bne.w   .no_clk
        moveq   #1,d6
.no_clk:
        movea.l API_MX(a0),a1
        move.w  (a1),d4
        movea.l API_MY(a0),a1
        move.w  (a1),d5
        rts

; ---- 1. TILE Picker Modal (127 tiles from MCHARS.PI1, 16x8 grid) -------------
ed_modal_tiles:
        movem.l d0-d7/a0-a4,-(sp)
        st      modal_dirty
.loop:  tst.b modal_dirty
        beq.w   .wait
        sf      modal_dirty
        bsr     ed_cur_restore
        movea.l #$78000,a0
        move.w  #160,d7
        moveq   #8,d0
        moveq   #8,d1
        move.w  #304,d2
        move.w  #184,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #16,d0
        moveq   #13,d1
        move.w  col_hi(pc),d2
        lea     str_tp_hdr(pc),a1
        bsr     ed_draw_str
        ; [X] Close button in top-right corner (x=286, y=10, w=22, h=11)
        move.w  #286,d0
        moveq   #10,d1
        moveq   #22,d2
        moveq   #11,d3
        move.w  col_hi(pc),d4
        move.w  col_hi(pc),d5
        bsr     ed_draw_box
        move.w  #294,d0
        moveq   #12,d1
        move.w  col_bg(pc),d2
        lea     str_x(pc),a1
        bsr     ed_draw_str
        ; Role buttons (y=24..36, 6 buttons x 48 px)
        moveq   #0,d6
.rbtn:  move.w  d6,d0
        mulu    #48,d0
        addi.w  #16,d0
        moveq   #24,d1
        moveq   #46,d2
        moveq   #12,d3
        move.w  col_fg(pc),d4
        cmp.b   cur_role(pc),d6
        bne.w   .rbx
        move.w  col_hi(pc),d4
.rbx:   move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  d6,d2
        mulu    #5,d2
        lea     role_names(pc),a1
        adda.w  d2,a1
        addq.w  #8,d0
        moveq   #27,d1
        move.w  col_fg(pc),d2
        cmp.b   cur_role(pc),d6
        bne.w   .rst
        move.w  col_hi(pc),d2
.rst:   bsr     ed_draw_str
        addq.w  #1,d6
        cmpi.w  #6,d6
        blt.w   .rbtn
        ; Draw 16x8 grid of tiles 0..126 at x=32 + col*16, y=42 + row*18
        moveq   #0,d6                   ; tile 0..126
.gtl:   move.w  d6,d1
        andi.w  #15,d1
        lsl.w   #4,d1
        addi.w  #32,d1
        move.w  d6,d2
        lsr.w   #4,d2
        mulu    #18,d2
        addi.w  #42,d2
        move.w  d6,d0
        bsr     ed_draw_tile_abs
        cmp.w   cur_tile(pc),d6
        bne.w   .gnx
        move.w  d1,d0
        subq.w  #1,d0
        move.w  d2,d1
        subq.w  #1,d1
        moveq   #18,d2
        moveq   #18,d3
        move.w  col_hi(pc),d4
        bsr     ed_draw_frame
.gnx:   addq.w  #1,d6
        cmpi.w  #127,d6
        blt.w   .gtl
.wait:  bsr     ed_modal_poll
        btst    #5,d0                   ; Esc -> close
        bne.w   .out
        tst.w   d6
        beq.w   .wait
        ; Click outside -> close
        cmpi.w  #8,d4
        blt.w   .out
        cmpi.w  #312,d4
        bge.w   .out
        cmpi.w  #8,d5
        blt.w   .out
        cmpi.w  #192,d5
        bge.w   .out
        ; [X] Close button in header (x >= 284, y < 24)
        cmpi.w  #24,d5
        bge.w   .role_bar
        cmpi.w  #284,d4
        bcc.w   .out
        bra.w   .wait
.role_bar:
        ; Role bar y=24..36
        cmpi.w  #24,d5
        blt.w   .wait
        cmpi.w  #37,d5
        bge.w   .chk_grid
        subi.w  #16,d4
        bmi.w   .wait
        ext.l   d4
        divu    #48,d4
        cmpi.w  #6,d4
        bcc.w   .wait
        move.b  d4,cur_role
        st      modal_dirty
        bra     .loop
.chk_grid:
        cmpi.w  #42,d5
        blt     .wait
        subi.w  #32,d4
        bmi     .wait
        subi.w  #42,d5
        bmi     .wait
        lsr.w   #4,d4
        cmpi.w  #16,d4
        bcc     .wait
        ext.l   d5
        divu    #18,d5
        cmpi.w  #8,d5
        bcc     .wait
        lsl.w   #4,d5
        add.w   d4,d5
        cmpi.w  #127,d5
        bcc     .wait
        ; Push old cur_tile into recent_tiles if different
        move.w  cur_tile(pc),d0
        cmp.w   d0,d5
        beq.w   .sel_ok
        lea     recent_tiles(pc),a0
        move.w  2(a0),4(a0)
        move.w  0(a0),2(a0)
        move.w  d0,0(a0)
        move.w  d5,cur_tile
.sel_ok:
.out:   movem.l (sp)+,d0-d7/a0-a4
        rts

; ---- 1b. Visual Enemy Sprite Picker Modal (2 pages of 28 = 55 types) ---------
ed_modal_enemies:
        movem.l d0-d7/a0-a4,-(sp)
        move.w  #308,ed_clip_w
        move.w  #156,ed_clip_h
        st      modal_dirty
.loop:  tst.b   modal_dirty
        beq.w   .wait
        sf      modal_dirty
        bsr     ed_cur_restore
        movea.l #$78000,a0
        move.w  #160,d7
        moveq   #8,d0
        moveq   #8,d1
        move.w  #304,d2
        move.w  #184,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #16,d0
        moveq   #13,d1
        move.w  col_hi(pc),d2
        lea     str_en_hdr(pc),a1
        bsr     ed_draw_str

        ; Draw 7x4 grid of sprites (base = en_page * 28)
        move.w  en_page(pc),d6
        mulu    #28,d6
        moveq   #0,d5                   ; slot 0..27
.gr:    move.w  d6,d2
        add.w   d5,d2
        cmpi.w  #55,d2
        bcc.w   .btns
        move.w  d5,d0
        ext.l   d0
        divu    #7,d0
        move.w  d0,d1                   ; row 0..3
        swap    d0                      ; col 0..6
        mulu    #40,d0
        addi.w  #18,d0
        mulu    #32,d1
        addi.w  #26,d1
        cmp.w   cur_enemy_type(pc),d2
        bne.w   .dr_sp
        movem.w d0-d2,-(sp)
        moveq   #38,d2
        moveq   #30,d3
        move.w  col_hi(pc),d4
        bsr     ed_draw_frame
        movem.w (sp)+,d0-d2
.dr_sp: addq.w  #2,d0
        addq.w  #2,d1
        bsr     ed_draw_enemy_type
        addq.w  #1,d5
        cmpi.w  #28,d5
        blt.w   .gr

.btns:  move.w  #160,d7
        moveq   #18,d0
        move.w  #164,d1
        moveq   #60,d2
        moveq   #18,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #32,d0
        move.w  #170,d1
        move.w  col_fg(pc),d2
        lea     str_prev(pc),a1
        bsr     ed_draw_str

        moveq   #86,d0
        move.w  #164,d1
        moveq   #60,d2
        moveq   #18,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #100,d0
        move.w  #170,d1
        move.w  col_fg(pc),d2
        lea     str_next(pc),a1
        bsr     ed_draw_str

        lea     ed_str_buf(pc),a3
        move.b  #'T',(a3)+
        move.b  #'Y',(a3)+
        move.b  #'P',(a3)+
        move.b  #'E',(a3)+
        move.b  #':',(a3)+
        move.w  cur_enemy_type(pc),d4
        bsr     ed_fmt_u2
        clr.b   (a3)
        move.w  #156,d0
        move.w  #170,d1
        move.w  col_hi(pc),d2
        lea     ed_str_buf(pc),a1
        bsr     ed_draw_str

        move.w  #232,d0
        move.w  #164,d1
        moveq   #66,d2
        moveq   #18,d3
        move.w  col_hi(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #250,d0
        move.w  #170,d1
        move.w  col_hi(pc),d2
        lea     str_ok(pc),a1
        bsr     ed_draw_str

.wait:  bsr     ed_modal_poll
        btst    #5,d0
        bne.w   .out
        tst.w   d6
        beq.w   .wait
        cmpi.w  #164,d5
        bge.w   .mbtn
        cmpi.w  #26,d5
        blt.w   .wait
        cmpi.w  #154,d5
        bge.w   .wait
        subi.w  #18,d4
        bmi.w   .wait
        subi.w  #26,d5
        ext.l   d4
        divu    #40,d4
        cmpi.w  #7,d4
        bcc.w   .wait
        ext.l   d5
        divu    #32,d5
        cmpi.w  #4,d5
        bcc.w   .wait
        mulu    #7,d5
        add.w   d4,d5
        move.w  en_page(pc),d0
        mulu    #28,d0
        add.w   d5,d0
        cmpi.w  #55,d0
        bcc.w   .wait
        move.w  d0,cur_enemy_type
        tst.b   ED_LVL+EL_COUNT
        beq.w   .out
        bsr     ed_push_undo
        bsr     ed_sel_enemy_ptr
        move.w  #$0704,4(a0)            ; masked + pre-shift for smooth motion
        move.w  #$0102,8(a0)            ; proper background restore
        move.b  d0,10(a0)
        move.w  d0,d3
        bsr     ed_enemy_default_flags
        move.b  d0,11(a0)
        clr.w   12(a0)                  ; reset X/Y speed to 0 on type change
        clr.w   14(a0)
        bra.w   .out
.mbtn:  cmpi.w  #82,d4
        bge.w   .mnx
        eor.w   #1,en_page
        st      modal_dirty
        bra     .loop
.mnx:   cmpi.w  #150,d4
        bge.w   .mok
        eor.w   #1,en_page
        st      modal_dirty
        bra     .loop
.mok:   cmpi.w  #230,d4
        bge.w   .out
        bra     .wait
.out:   move.w  #256,ed_clip_w
        move.w  #184,ed_clip_h
        movem.l (sp)+,d0-d7/a0-a4
        rts

; ---- 1b. Enemy Options Modal -------------------------------------------------
ed_modal_enemy_opts:
        movem.l d0-d7/a0-a4,-(sp)
        st      modal_dirty
.loop:  tst.b   modal_dirty
        beq.w   .wait
        sf      modal_dirty
        bsr     ed_cur_restore
        movea.l #$78000,a0
        move.w  #160,d7
        moveq   #32,d0
        moveq   #26,d1
        move.w  #256,d2
        move.w  #148,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #42,d0
        moveq   #32,d1
        move.w  col_hi(pc),d2
        lea     str_eo_hdr(pc),a1
        bsr     ed_draw_str

        bsr     ed_sel_enemy_ptr
        movea.l a0,a4                   ; a4 = selected enemy record
        movea.l #$78000,a0
        move.w  #160,d7

        ; Row 1 (y=50..64): PLATFORM (RIDE): ON / OFF
        moveq   #42,d0
        moveq   #50,d1
        move.w  #236,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        btst    #3,11(a4)
        beq.s   .r1b
        move.w  col_hi(pc),d4
.r1b:   move.w  col_bg(pc),d5
        bsr     ed_draw_box
        lea     str_eo_rdoff(pc),a1
        move.w  col_fg(pc),d2
        btst    #3,11(a4)
        beq.s   .r1t
        lea     str_eo_rdon(pc),a1
        move.w  col_hi(pc),d2
.r1t:   moveq   #50,d0
        moveq   #54,d1
        bsr     ed_draw_str

        ; Row 2 (y=68..82): WRAP X (left) & WRAP Y (right)
        moveq   #42,d0
        moveq   #68,d1
        moveq   #114,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        btst    #0,11(a4)
        beq.s   .wxb
        move.w  col_hi(pc),d4
.wxb:   move.w  col_bg(pc),d5
        bsr     ed_draw_box
        lea     str_eo_wxoff(pc),a1
        move.w  col_fg(pc),d2
        btst    #0,11(a4)
        beq.s   .wxt
        lea     str_eo_wxon(pc),a1
        move.w  col_hi(pc),d2
.wxt:   moveq   #50,d0
        moveq   #72,d1
        bsr     ed_draw_str

        move.w  #162,d0
        moveq   #68,d1
        moveq   #116,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        btst    #1,11(a4)
        beq.s   .wyb
        move.w  col_hi(pc),d4
.wyb:   move.w  col_bg(pc),d5
        bsr     ed_draw_box
        lea     str_eo_wyoff(pc),a1
        move.w  col_fg(pc),d2
        btst    #1,11(a4)
        beq.s   .wyt
        lea     str_eo_wyon(pc),a1
        move.w  col_hi(pc),d2
.wyt:   move.w  #170,d0
        moveq   #72,d1
        bsr     ed_draw_str

        ; Row 3 (y=86..100): FLIP ON BOUNCE: ON / OFF
        moveq   #42,d0
        moveq   #86,d1
        move.w  #236,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        btst    #2,11(a4)
        beq.s   .flb
        move.w  col_hi(pc),d4
.flb:   move.w  col_bg(pc),d5
        bsr     ed_draw_box
        lea     str_eo_floff(pc),a1
        move.w  col_fg(pc),d2
        btst    #2,11(a4)
        beq.s   .flt
        lea     str_eo_flon(pc),a1
        move.w  col_hi(pc),d2
.flt:   moveq   #50,d0
        moveq   #90,d1
        bsr     ed_draw_str

        ; Row 4 (y=104..118): SPEED: FULL / HALF / SLOW
        moveq   #42,d0
        moveq   #104,d1
        move.w  #236,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.b  13(a4),d0
        tst.b   12(a4)
        bne.s   .sp_c
        tst.b   14(a4)
        beq.s   .sp_c
        move.b  15(a4),d0
.sp_c:  lea     str_eo_sfull(pc),a1
        cmpi.b  #$c0,d0
        bcc.s   .sp_d
        tst.b   d0
        beq.s   .sp_d
        lea     str_eo_shalf(pc),a1
        cmpi.b  #$60,d0
        bcc.s   .sp_d
        lea     str_eo_sslow(pc),a1
.sp_d:  moveq   #50,d0
        moveq   #108,d1
        move.w  col_fg(pc),d2
        bsr     ed_draw_str

        ; Row 5 (y=122..136): ANIM DELAY: nn [-] [+]
        lea     ed_str_buf(pc),a3
        lea     str_eo_anim(pc),a1
.acp:   move.b  (a1)+,(a3)+
        bne.s   .acp
        subq.l  #1,a3
        move.w  6(a4),d4
        bsr     ed_fmt_u2
        clr.b   (a3)
        moveq   #42,d0
        moveq   #126,d1
        move.w  col_fg(pc),d2
        lea     ed_str_buf(pc),a1
        bsr     ed_draw_str

        move.w  #162,d0
        moveq   #122,d1
        moveq   #26,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #172,d0
        moveq   #126,d1
        move.w  col_fg(pc),d2
        lea     str_minus(pc),a1
        bsr     ed_draw_str

        move.w  #194,d0
        moveq   #122,d1
        moveq   #26,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #204,d0
        moveq   #126,d1
        move.w  col_fg(pc),d2
        lea     str_plus(pc),a1
        bsr     ed_draw_str

        ; Row 6 (y=148..164): [OK]
        move.w  #212,d0
        move.w  #148,d1
        moveq   #66,d2
        moveq   #16,d3
        move.w  col_hi(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #238,d0
        move.w  #153,d1
        move.w  col_hi(pc),d2
        lea     str_ok(pc),a1
        bsr     ed_draw_str

.wait:  bsr     ed_modal_poll
        btst    #5,d0                   ; Esc closes
        bne.w   .done
        tst.w   d6
        beq.w   .wait
        ; Row 6: [OK] (x=212..278, y=148..164)
        cmpi.w  #148,d5
        blt.s   .chk_r5
        cmpi.w  #165,d5
        bge.w   .wait
        cmpi.w  #212,d4
        bge.w   .done
        bra.w   .wait
.chk_r5:
        cmpi.w  #122,d5
        blt.s   .chk_r4
        cmpi.w  #137,d5
        bge.w   .wait
        cmpi.w  #162,d4
        blt.w   .wait
        cmpi.w  #188,d4
        bge.s   .an_p
        bsr     ed_push_undo
        bsr     ed_sel_enemy_ptr
        tst.w   6(a0)
        beq.w   .wait
        subq.w  #1,6(a0)
        st      modal_dirty
        bra     .loop
.an_p:  cmpi.w  #194,d4
        blt.w   .wait
        cmpi.w  #220,d4
        bge.w   .wait
        bsr     ed_push_undo
        bsr     ed_sel_enemy_ptr
        cmpi.w  #20,6(a0)
        bcc.w   .wait
        addq.w  #1,6(a0)
        st      modal_dirty
        bra     .loop
.chk_r4:
        cmpi.w  #104,d5
        blt.s   .chk_r3
        cmpi.w  #119,d5
        bge.w   .wait
        bsr     ed_push_undo
        bsr     ed_sel_enemy_ptr
        move.b  13(a0),d0
        tst.b   12(a0)
        bne.s   .sp_n
        tst.b   14(a0)
        beq.s   .sp_n
        move.b  15(a0),d0
.sp_n:  move.b  #$80,d1
        cmpi.b  #$c0,d0
        bcc.s   .sp_w
        tst.b   d0
        beq.s   .sp_w
        move.b  #$40,d1
        cmpi.b  #$60,d0
        bcc.s   .sp_w
        move.b  #$ff,d1
.sp_w:  tst.b   12(a0)
        beq.s   .sp_y
        move.b  d1,13(a0)
.sp_y:  tst.b   14(a0)
        beq.s   .sp_z
        move.b  d1,15(a0)
.sp_z:  tst.b   12(a0)
        bne.s   .sp_ok
        tst.b   14(a0)
        bne.s   .sp_ok
        move.b  d1,13(a0)
.sp_ok: st      modal_dirty
        bra     .loop
.chk_r3:
        cmpi.w  #86,d5
        blt.s   .chk_r2
        cmpi.w  #101,d5
        bge.w   .wait
        bsr     ed_push_undo
        bsr     ed_sel_enemy_ptr
        bchg    #2,11(a0)
        st      modal_dirty
        bra     .loop
.chk_r2:
        cmpi.w  #68,d5
        blt.s   .chk_r1
        cmpi.w  #83,d5
        bge.w   .wait
        bsr     ed_push_undo
        bsr     ed_sel_enemy_ptr
        cmpi.w  #160,d4
        bge.s   .wy_t
        bchg    #0,11(a0)
        st      modal_dirty
        bra     .loop
.wy_t:  bchg    #1,11(a0)
        st      modal_dirty
        bra     .loop
.chk_r1:
        cmpi.w  #50,d5
        blt.w   .wait
        cmpi.w  #65,d5
        bge.w   .wait
        bsr     ed_push_undo
        bsr     ed_sel_enemy_ptr
        bchg    #3,11(a0)
        st      modal_dirty
        bra     .loop
.done:  movem.l (sp)+,d0-d7/a0-a4
        rts

; ---- 2. PAL & Level Settings Modal -------------------------------------------
ed_modal_pal:
        movem.l d0-d7/a0-a4,-(sp)
        clr.w   pal_sel
        st      modal_dirty
.loop:  tst.b modal_dirty
        beq.w   .wait
        sf      modal_dirty
        bsr     ed_cur_restore
        bsr     ed_apply_lvl_pal
        movea.l #$78000,a0
        move.w  #160,d7
        moveq   #16,d0
        moveq   #16,d1
        move.w  #288,d2
        move.w  #164,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #24,d0
        moveq   #22,d1
        move.w  col_hi(pc),d2
        lea     str_pal_hdr(pc),a1
        bsr     ed_draw_str

        ; 16 Swatches (y=36..54, 16 x 16 px)
        moveq   #0,d6
.sw:    move.w  d6,d0
        lsl.w   #4,d0
        addi.w  #24,d0
        moveq   #36,d1
        moveq   #15,d2
        moveq   #18,d3
        move.w  col_fg(pc),d4
        cmp.w   pal_sel(pc),d6
        bne.w   .swb
        move.w  col_hi(pc),d4
.swb:   move.w  d6,d5
        bsr     ed_draw_box
        addq.w  #1,d6
        cmpi.w  #16,d6
        blt.w   .sw

        ; Deadly note under swatches 12..15
        move.w  #216,d0
        moveq   #57,d1
        move.w  col_hi(pc),d2
        lea     str_deadly(pc),a1
        bsr     ed_draw_str

        ; RGB -/+ buttons for pal_sel (y=68..82) with separate [-] [+] boxes
        lea     ED_LVL+EL_PAL,a2
        move.w  pal_sel(pc),d0
        add.w   d0,d0
        move.w  (a2,d0.w),d6            ; STE RGB word
        moveq   #0,d3                   ; channel 0=R, 1=G, 2=B
.rgb:   move.w  d3,d0
        mulu    #88,d0
        addi.w  #24,d0
        moveq   #68,d1
        moveq   #32,d2
        move.w  d3,-(sp)
        moveq   #14,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  (sp),d3
        lea     ed_str_buf(pc),a3
        lea     str_rgb_ch(pc),a1
        move.b  (a1,d3.w),(a3)+
        move.b  #':',(a3)+
        move.w  d6,d4
        cmpi.w  #0,d3
        bne.w   .g_sh
        lsr.w   #8,d4
        bra.w   .mk
.g_sh:  cmpi.w  #1,d3
        bne.w   .mk
        lsr.w   #4,d4
.mk:    andi.w  #7,d4
        addi.b  #'0',d4
        move.b  d4,(a3)+
        clr.b   (a3)
        addq.w  #5,d0
        moveq   #72,d1
        move.w  col_hi(pc),d2
        lea     ed_str_buf(pc),a1
        bsr     ed_draw_str
        subq.w  #5,d0
        ; [-] box at x+34, w=22; [+] box at x+58, w=22
        addi.w  #34,d0
        moveq   #68,d1
        moveq   #22,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        addq.w  #8,d0
        moveq   #72,d1
        move.w  col_fg(pc),d2
        lea     str_minus(pc),a1
        bsr     ed_draw_str
        addi.w  #16,d0
        moveq   #68,d1
        moveq   #22,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        addq.w  #8,d0
        moveq   #72,d1
        move.w  col_fg(pc),d2
        lea     str_plus(pc),a1
        bsr     ed_draw_str
        move.w  (sp)+,d3
        addq.w  #1,d3
        cmpi.w  #3,d3
        blt.w   .rgb

        ; Level Size & Scroll controls (y=96..110) with separate [-] [+] boxes
        lea     ed_str_buf(pc),a3
        move.b  #'W',(a3)+
        move.b  #':',(a3)+
        moveq   #0,d4
        move.b  ED_LVL+EL_W,d4
        bsr     ed_fmt_u2
        clr.b   (a3)
        moveq   #24,d0
        moveq   #96,d1
        moveq   #38,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #28,d0
        moveq   #100,d1
        move.w  col_hi(pc),d2
        lea     ed_str_buf(pc),a1
        bsr     ed_draw_str
        moveq   #64,d0
        moveq   #96,d1
        moveq   #18,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #70,d0
        moveq   #100,d1
        move.w  col_fg(pc),d2
        lea     str_minus(pc),a1
        bsr     ed_draw_str
        moveq   #84,d0
        moveq   #96,d1
        moveq   #18,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #90,d0
        moveq   #100,d1
        move.w  col_fg(pc),d2
        lea     str_plus(pc),a1
        bsr     ed_draw_str

        lea     ed_str_buf(pc),a3
        move.b  #'H',(a3)+
        move.b  #':',(a3)+
        moveq   #0,d4
        move.b  ED_LVL+EL_H,d4
        bsr     ed_fmt_u2
        clr.b   (a3)
        moveq   #112,d0
        moveq   #96,d1
        moveq   #38,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #116,d0
        moveq   #100,d1
        move.w  col_hi(pc),d2
        lea     ed_str_buf(pc),a1
        bsr     ed_draw_str
        move.w  #152,d0
        moveq   #96,d1
        moveq   #18,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #158,d0
        moveq   #100,d1
        move.w  col_fg(pc),d2
        lea     str_minus(pc),a1
        bsr     ed_draw_str
        move.w  #172,d0
        moveq   #96,d1
        moveq   #18,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #178,d0
        moveq   #100,d1
        move.w  col_fg(pc),d2
        lea     str_plus(pc),a1
        bsr     ed_draw_str

        ; Scroll toggle
        move.w  #200,d0
        moveq   #96,d1
        moveq   #88,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        btst    #0,ED_LVL+EL_FLAGS+1
        beq.w   .scb
        move.w  col_hi(pc),d4
.scb:   move.w  col_bg(pc),d5
        bsr     ed_draw_box
        lea     str_scr_off(pc),a1
        btst    #0,ED_LVL+EL_FLAGS+1
        beq.w   .sct
        lea     str_scr_on(pc),a1
.sct:   move.w  #208,d0
        moveq   #100,d1
        move.w  col_hi(pc),d2
        bsr     ed_draw_str

        ; Level name + [OK]
        moveq   #24,d0
        moveq   #124,d1
        move.w  col_fg(pc),d2
        lea     str_lvname(pc),a1
        bsr     ed_draw_str
        lea     ED_LVL+EL_NAME,a1
        moveq   #64,d0
        moveq   #124,d1
        move.w  col_hi(pc),d2
        bsr     ed_draw_str

        move.w  #224,d0
        move.w  #152,d1
        moveq   #64,d2
        moveq   #16,d3
        move.w  col_hi(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #248,d0
        move.w  #157,d1
        move.w  col_hi(pc),d2
        lea     str_ok(pc),a1
        bsr     ed_draw_str

.wait:  bsr     ed_modal_poll
        btst    #5,d0
        bne.w   .out
        tst.w   d6
        beq.w   .wait
        ; Swatches y=36..54
        cmpi.w  #36,d5
        blt.w   .wait
        cmpi.w  #55,d5
        bge.w   .c_rgb
        subi.w  #24,d4
        bmi.w   .wait
        lsr.w   #4,d4
        cmpi.w  #16,d4
        bcc.w   .wait
        move.w  d4,pal_sel
        st      modal_dirty
        bra     .loop
.c_rgb: cmpi.w  #68,d5
        blt     .wait
        cmpi.w  #83,d5
        bge.w   .c_sz
        subi.w  #24,d4
        bmi     .wait
        ext.l   d4
        divu    #88,d4                  ; channel 0..2
        cmpi.w  #3,d4
        bcc     .wait
        swap    d4                      ; x within button
        bsr     ed_push_undo
        lea     ED_LVL+EL_PAL,a0
        move.w  pal_sel(pc),d1
        add.w   d1,d1
        adda.w  d1,a0
        move.w  (a0),d2
        swap    d4                      ; ch 0..2
        moveq   #8,d3
        tst.w   d4
        beq.w   .sh_r
        moveq   #4,d3
        cmpi.w  #1,d4
        beq.w   .sh_r
        moveq   #0,d3
.sh_r:  move.w  d2,d1
        lsr.w   d3,d1
        andi.w  #7,d1
        swap    d4
        cmpi.w  #34,d4
        blt     .wait
        cmpi.w  #57,d4
        bcc.w   .inc
        subq.w  #1,d1
        bra.w   .msk
.inc:   addq.w  #1,d1
.msk:   andi.w  #7,d1
        lsl.w   d3,d1
        moveq   #7,d0
        lsl.w   d3,d0
        not.w   d0
        and.w   d0,d2
        or.w    d1,d2
        move.w  d2,(a0)
        st      modal_dirty
        bra     .loop
.c_sz:  cmpi.w  #96,d5
        blt     .wait
        cmpi.w  #111,d5
        bge.w   .c_ok
        bsr     ed_push_undo
        cmpi.w  #108,d4
        bge.w   .chk_h
        cmpi.w  #64,d4
        blt     .wait
        move.b  ED_LVL+EL_W,d1
        cmpi.w  #84,d4
        bcc.w   .wp
        cmpi.b  #16,d1
        bls     .wait
        subq.b  #4,d1
        bra.w   .ws
.wp:    cmpi.b  #64,d1
        bcc     .wait
        addq.b  #4,d1
        bset    #0,ED_LVL+EL_FLAGS+1    ; auto-enable scroll when W > 16
.ws:    move.b  d1,ED_LVL+EL_W
        st      modal_dirty
        bra     .loop
.chk_h: cmpi.w  #196,d4
        bge.w   .t_scr
        cmpi.w  #152,d4
        blt     .wait
        move.b  ED_LVL+EL_H,d1
        cmpi.w  #172,d4
        bcc.w   .hp
        cmpi.b  #12,d1
        bls     .wait
        subq.b  #4,d1
        bra.w   .hs
.hp:    cmpi.b  #48,d1
        bcc     .wait
        addq.b  #4,d1
        bset    #0,ED_LVL+EL_FLAGS+1    ; auto-enable scroll when H > 12
.hs:    move.b  d1,ED_LVL+EL_H
        st      modal_dirty
        bra     .loop
.t_scr: bchg    #0,ED_LVL+EL_FLAGS+1
        st      modal_dirty
        bra     .loop
.c_ok:  cmpi.w  #152,d5
        blt     .wait
        cmpi.w  #224,d4
        blt     .wait
.out:   movem.l (sp)+,d0-d7/a0-a4
        rts

; ---- 3. MAP Minimap Modal (click anywhere to jump camera) --------------------
ed_modal_map:
        movem.l d0-d7/a0-a3,-(sp)
        bsr     ed_cur_restore
        movea.l #$78000,a0
        move.w  #160,d7
        moveq   #24,d0
        moveq   #16,d1
        move.w  #272,d2
        move.w  #168,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #32,d0
        moveq   #22,d1
        move.w  col_hi(pc),d2
        lea     str_map_hdr(pc),a1
        bsr     ed_draw_str
        ; Draw cells scaled 4x3 px starting at (32, 34)
        moveq   #0,d5                   ; row
.mr:    cmp.b   ED_LVL+EL_H,d5
        bcc.w   .m_vp
        moveq   #0,d6                   ; col
.mc:    cmp.b   ED_LVL+EL_W,d6
        bcc.w   .mnr
        move.w  d5,d0
        mulu    #64,d0
        add.w   d6,d0
        lea     ED_LVL+EL_CELLS,a1
        move.b  (a1,d0.w),d4
        andi.w  #$1f,d4
        beq.w   .mnc
        move.w  d6,d0
        lsl.w   #2,d0
        addi.w  #32,d0
        move.w  d5,d1
        mulu    #3,d1
        addi.w  #34,d1
        moveq   #4,d2
        moveq   #3,d3
        move.w  col_fg(pc),d4
        bsr     ed_fill_rect
.mnc:   addq.w  #1,d6
        bra.w   .mc
.mnr:   addq.w  #1,d5
        bra.w   .mr
.m_vp:  ; Viewport rectangle
        move.w  cam_col(pc),d0
        lsl.w   #2,d0
        addi.w  #32,d0
        move.w  cam_row(pc),d1
        mulu    #3,d1
        addi.w  #34,d1
        moveq   #64,d2
        moveq   #36,d3
        move.w  col_hi(pc),d4
        bsr     ed_draw_frame
.wait:  bsr     ed_modal_poll
        btst    #5,d0
        bne.w   .out
        tst.w   d6
        beq.w   .wait
        subi.w  #32,d4
        bmi.w   .out
        subi.w  #34,d5
        bmi.w   .out
        lsr.w   #2,d4
        ext.l   d5
        divu    #3,d5
        subq.w  #8,d4
        bpl.w   .cx
        moveq   #0,d4
.cx:    subq.w  #6,d5
        bpl.w   .cy
        moveq   #0,d5
.cy:    moveq   #0,d0
        move.b  ED_LVL+EL_W,d0
        subi.w  #16,d0
        bpl.w   .mx
        moveq   #0,d0
.mx:    cmp.w   d0,d4
        ble.w   .sx
        move.w  d0,d4
.sx:    moveq   #0,d0
        move.b  ED_LVL+EL_H,d0
        subi.w  #12,d0
        bpl.w   .my
        moveq   #0,d0
.my:    cmp.w   d0,d5
        ble.w   .sy
        move.w  d0,d5
.sy:    move.w  d4,cam_col
        move.w  d5,cam_row
.out:   movem.l (sp)+,d0-d7/a0-a3
        rts

; ---- 4. PACK Manager Modal ---------------------------------------------------
ed_modal_pack:
        movem.l d0-d7/a0-a4,-(sp)
        bsr     ed_commit_level
        move.w  cur_lvl(pc),pk_scroll
        subi.w  #5,pk_scroll
        bpl.w   .sc_ok
        clr.w   pk_scroll
.sc_ok: st      modal_dirty
.loop:  tst.b modal_dirty
        beq.w   .wait
        sf      modal_dirty
        bsr     ed_cur_restore
        movea.l #$78000,a0
        move.w  #160,d7
        moveq   #16,d0
        moveq   #12,d1
        move.w  #288,d2
        move.w  #172,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #24,d0
        moveq   #18,d1
        move.w  col_hi(pc),d2
        lea     str_pk_hdr(pc),a1
        bsr     ed_draw_str
        lea     ED_PACK,a2
        move.w  6(a2),d7                ; count N
        moveq   #0,d6                   ; row 0..10
.row:   move.w  pk_scroll(pc),d0
        add.w   d6,d0
        cmp.w   d7,d0
        bcc.w   .btns
        move.w  d6,d1
        mulu    #11,d1
        addi.w  #32,d1
        cmp.w   cur_lvl(pc),d0
        bne.w   .ns
        movem.w d0-d1,-(sp)
        moveq   #20,d0
        move.w  #280,d2
        moveq   #10,d3
        move.w  col_hi(pc),d4
        move.w  #160,d7
        bsr     ed_fill_rect
        movem.w (sp)+,d0-d1
        lea     ED_PACK,a2
        move.w  6(a2),d7
.ns:    move.w  d0,d2
        add.w   d2,d2
        add.w   d2,d2
        movea.l a2,a3
        adda.l  8(a2,d2.w),a3           ; level pointer
        ; Format "NN  NAME              WxH"
        movem.l d6-d7/a3,-(sp)
        lea     ed_str_buf(pc),a3
        move.w  d0,d4
        addq.w  #1,d4
        bsr     ed_fmt_u2
        move.b  #' ',(a3)+
        move.b  #' ',(a3)+
        move.l  8(sp),a1
        addq.l  #4,a1                   ; level name
        moveq   #15,d3
.nm:    move.b  (a1)+,d4
        beq.w   .nsp
        move.b  d4,(a3)+
        dbra    d3,.nm
        bra.w   .sz
.nsp:   move.b  #' ',(a3)+
        dbra    d3,.nsp
.sz:    move.b  #' ',(a3)+
        move.l  8(sp),a1
        moveq   #0,d4
        move.b  0(a1),d4
        bsr     ed_fmt_u2
        move.b  #'X',(a3)+
        move.b  1(a1),d4
        bsr     ed_fmt_u2
        clr.b   (a3)
        moveq   #24,d0
        addq.w  #2,d1
        move.w  col_fg(pc),d2
        move.w  pk_scroll(pc),d4
        add.w   d6,d4
        cmp.w   cur_lvl(pc),d4
        bne.w   .dr
        move.w  col_bg(pc),d2
.dr:    move.w  #160,d7
        lea     ed_str_buf(pc),a1
        bsr     ed_draw_str
        movem.l (sp)+,d6-d7/a3
        addq.w  #1,d6
        cmpi.w  #11,d6
        blt     .row

.btns:  move.w  #160,d7
        moveq   #24,d0
        move.w  #160,d1
        moveq   #60,d2
        moveq   #16,d3
        move.w  col_hi(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #38,d0
        move.w  #165,d1
        move.w  col_hi(pc),d2
        lea     str_edit(pc),a1
        bsr     ed_draw_str

        moveq   #92,d0
        move.w  #160,d1
        moveq   #60,d2
        moveq   #16,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #104,d0
        move.w  #165,d1
        move.w  col_fg(pc),d2
        lea     str_new(pc),a1
        bsr     ed_draw_str

        move.w  #232,d0
        move.w  #160,d1
        moveq   #64,d2
        moveq   #16,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #248,d0
        move.w  #165,d1
        move.w  col_fg(pc),d2
        lea     str_back(pc),a1
        bsr     ed_draw_str

.wait:  bsr     ed_modal_poll
        btst    #5,d0
        bne.w   .out
        btst    #0,d0                   ; Up
        beq.w   .kdn
        tst.w cur_lvl
        beq.w   .kdn
        subq.w  #1,cur_lvl
        move.w  cur_lvl(pc),d1
        cmp.w   pk_scroll(pc),d1
        bcc.w   .kdr
        move.w  d1,pk_scroll
.kdr:   st      modal_dirty
.kdn:   btst    #1,d0                   ; Down
        beq.w   .kact
        lea     ED_PACK,a0
        move.w  cur_lvl(pc),d1
        addq.w  #1,d1
        cmp.w   6(a0),d1
        bcc.w   .kact
        move.w  d1,cur_lvl
        move.w  pk_scroll(pc),d2
        addi.w  #10,d2
        cmp.w   d2,d1
        ble.w   .kdr2
        subi.w  #10,d1
        move.w  d1,pk_scroll
.kdr2:  st      modal_dirty
.kact:  btst    #4,d0
        bne.w   .load_sel
        tst.w   d6
        beq     .wait
        cmpi.w  #160,d5
        bge.w   .mbtn
        cmpi.w  #32,d5
        blt     .wait
        cmpi.w  #153,d5
        bge     .wait
        subi.w  #32,d5
        ext.l   d5
        divu    #11,d5
        add.w   pk_scroll(pc),d5
        lea     ED_PACK,a0
        cmp.w   6(a0),d5
        bcc     .wait
        cmp.w   cur_lvl(pc),d5
        beq.w   .load_sel
        move.w  d5,cur_lvl
        st      modal_dirty
        bra     .loop
.mbtn:  cmpi.w  #88,d4
        blt.w   .load_sel
        cmpi.w  #156,d4
        blt.w   .add_new
        cmpi.w  #230,d4
        bge.w   .out
        bra     .wait
.add_new:
        bsr     ed_pack_append_blank
        st      modal_dirty
        bra     .loop
.load_sel:
        move.w  cur_lvl(pc),d0
        bsr     ed_unpack_level
        clr.w   cam_col
        clr.w   cam_row
        clr.w   undo_cnt
        clr.w   undo_head
        bsr     ed_apply_lvl_pal
.out:   movem.l (sp)+,d0-d7/a0-a4
        rts

; Append a blank 16x12 level to ED_PACK and select it
ed_pack_append_blank:
        movem.l d0-d3/a0-a2,-(sp)
        lea     ED_PACK,a0
        move.w  6(a0),d0
        cmpi.w  #60,d0
        bcc.w   .out
        ; Copy current level template header/palette into ED_LVL as blank
        move.b  #16,ED_LVL+EL_W
        move.b  #12,ED_LVL+EL_H
        clr.w   ED_LVL+EL_FLAGS
        clr.b   ED_LVL+EL_COUNT
        lea     ED_LVL+EL_CELLS,a1
        move.w  #64*48/4-1,d1
.clr:   clr.l   (a1)+
        dbra    d1,.clr
        ; Shift offsets in ED_PACK by +4 bytes to make room for 1 new u32 offset, append at end
        ; Simplest: set cur_lvl = N (new), increment count N->N+1 in ED_SCRATCH via ed_commit_level!
        move.w  d0,cur_lvl
        ; Insert dummy 4-byte slot at offset table end by shifting body +4 bytes
        move.l  pack_bytes(pc),d1
        beq.w   .out
        cmpi.l  #ED_MAX_PACK-320,d1
        bcc.w   .out
        movea.l a0,a1
        adda.l  d1,a1                   ; end of pack
        lea     4(a1),a2
        subq.l  #8,d1
        sub.w   d0,d1
        sub.w   d0,d1
        sub.w   d0,d1
        sub.w   d0,d1
        subq.l  #1,d1
.sh:    move.b  -(a1),-(a2)
        dbra    d1,.sh
        ; Bump existing offsets by +4
        move.w  d0,d2
        subq.w  #1,d2
        lea     8(a0),a1
.bo:    addq.l  #4,(a1)+
        dbra    d2,.bo
        addq.w  #1,6(a0)
        bsr     ed_commit_level
.out:   movem.l (sp)+,d0-d3/a0-a2
        rts

; ---- 5. FILE Save/Load Modal (3 locations: GAME PACKS, FLOPPY A:, HARD DISK) -
ed_modal_file:
        movem.l d0-d7/a0-a4,-(sp)
        bsr     ed_commit_level
        clr.w   ef_src
        clr.w   ef_sel
        bsr     ed_scan_files
        st      modal_dirty
.loop:  tst.b modal_dirty
        beq.w   .wait
        sf      modal_dirty
        bsr     ed_cur_restore
        movea.l #$78000,a0
        move.w  #160,d7
        moveq   #8,d0
        moveq   #8,d1
        move.w  #304,d2
        move.w  #184,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #16,d0
        moveq   #14,d1
        move.w  col_hi(pc),d2
        lea     str_fl_hdr(pc),a1
        bsr     ed_draw_str
        ; 3 Tabs (y=26..40)
        moveq   #0,d6
.ftab:  cmpi.w  #2,d6
        bne.w   .ftok
        btst    #2,$4c5.l
        beq.w   .ftdone
.ftok:  move.w  d6,d0
        mulu    #98,d0
        addi.w  #14,d0
        moveq   #26,d1
        moveq   #94,d2
        moveq   #14,d3
        move.w  col_fg(pc),d4
        cmp.w   ef_src(pc),d6
        bne.w   .ftb
        move.w  col_hi(pc),d4
.ftb:   move.w  col_bg(pc),d5
        bsr     ed_draw_box
        lea     ef_tab_strs(pc),a1
        move.w  d6,d1
        add.w   d1,d1
        adda.w  (a1,d1.w),a1
        addq.w  #8,d0
        moveq   #30,d1
        move.w  col_fg(pc),d2
        cmp.w   ef_src(pc),d6
        bne.w   .fts
        move.w  col_hi(pc),d2
.fts:   bsr     ed_draw_str
        addq.w  #1,d6
        cmpi.w  #3,d6
        blt.w   .ftab
.ftdone:
        ; File list box (y=44..144)
        moveq   #14,d0
        moveq   #44,d1
        move.w  #292,d2
        moveq   #98,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #0,d6
.frow:  cmp.w   ef_count(pc),d6
        bcc.w   .fbtns
        cmpi.w  #8,d6
        bcc.w   .fbtns
        move.w  d6,d1
        mulu    #11,d1
        addi.w  #48,d1
        cmp.w   ef_sel(pc),d6
        bne.w   .fns
        movem.w d1,-(sp)
        moveq   #16,d0
        move.w  #288,d2
        moveq   #10,d3
        move.w  col_hi(pc),d4
        bsr     ed_fill_rect
        movem.w (sp)+,d1
.fns:   move.w  d6,d3
        mulu    #ED_PACK_ENT_SZ,d3
        lea     ef_list,a1
        adda.w  d3,a1
        moveq   #20,d0
        addq.w  #2,d1
        move.w  col_fg(pc),d2
        cmp.w   ef_sel(pc),d6
        bne.w   .fdr
        move.w  col_bg(pc),d2
.fdr:   bsr     ed_draw_str
        addq.w  #1,d6
        bra.w   .frow

.fbtns: ; Save name + [SAVE] [LOAD] [EXIT] (y=164..182)
        moveq   #14,d0
        move.w  #148,d1
        move.w  col_fg(pc),d2
        lea     str_sav_as(pc),a1
        bsr     ed_draw_str
        moveq   #72,d0
        move.w  #148,d1
        move.w  col_hi(pc),d2
        lea     save_fname(pc),a1
        bsr     ed_draw_str

        moveq   #14,d0
        move.w  #164,d1
        moveq   #68,d2
        moveq   #18,d3
        move.w  col_hi(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #32,d0
        move.w  #170,d1
        move.w  col_hi(pc),d2
        lea     str_save(pc),a1
        bsr     ed_draw_str

        moveq   #90,d0
        move.w  #164,d1
        moveq   #68,d2
        moveq   #18,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        moveq   #108,d0
        move.w  #170,d1
        move.w  col_fg(pc),d2
        lea     str_load(pc),a1
        bsr     ed_draw_str

        move.w  #168,d0
        move.w  #164,d1
        moveq   #66,d2
        moveq   #18,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #184,d0
        move.w  #170,d1
        move.w  col_fg(pc),d2
        lea     str_back(pc),a1
        bsr     ed_draw_str

        move.w  #240,d0
        move.w  #164,d1
        moveq   #66,d2
        moveq   #18,d3
        move.w  col_fg(pc),d4
        move.w  col_bg(pc),d5
        bsr     ed_draw_box
        move.w  #256,d0
        move.w  #170,d1
        move.w  col_fg(pc),d2
        lea     str_exit(pc),a1
        bsr     ed_draw_str

.wait:  bsr     ed_modal_poll
        btst    #5,d0
        bne.w   .back
        tst.w   d6
        beq.w   .wait
        ; Tabs y=26..40
        cmpi.w  #26,d5
        blt.w   .wait
        cmpi.w  #41,d5
        bge.w   .flist
        cmpi.w  #112,d4
        blt.w   .ft0
        cmpi.w  #210,d4
        blt.w   .ft1
        btst    #2,$4c5.l
        beq.w   .wait
        move.w  #2,ef_src
        bra.w   .fchg
.ft0:   clr.w   ef_src
        bra.w   .fchg
.ft1:   move.w  #1,ef_src
.fchg:  clr.w   ef_sel
        bsr     ed_scan_files
        st      modal_dirty
        bra     .loop
.flist: cmpi.w  #48,d5
        blt     .wait
        cmpi.w  #140,d5
        bge.w   .fbtn
        subi.w  #48,d5
        ext.l   d5
        divu    #11,d5
        cmp.w   ef_count(pc),d5
        bcc     .wait
        move.w  d5,ef_sel
        ; Copy selected filename into save_fname
        mulu    #ED_PACK_ENT_SZ,d5
        lea     ef_list,a0
        adda.w  d5,a0
        lea     save_fname(pc),a1
        moveq   #15,d1
.cfn:   move.b  (a0)+,(a1)+
        dbra    d1,.cfn
        st      modal_dirty
        bra     .loop
.fbtn:  cmpi.w  #164,d5
        blt     .wait
        cmpi.w  #84,d4
        blt.w   .do_save
        cmpi.w  #162,d4
        blt.w   .do_load
        cmpi.w  #236,d4
        blt.w   .back
        ; [EXIT] -> return to attract mode
        clr.w   ed_exit_code
        bra.w   .back
.do_save:
        bsr     ed_save_pack_file
        bsr     ed_scan_files
        st      modal_dirty
        bra     .loop
.do_load:
        tst.w ef_count
        beq     .wait
        bsr     ed_load_pack_file
        tst.w   d0
        beq     .wait
        clr.w   cur_lvl
        moveq   #0,d0
        bsr     ed_unpack_level
        clr.w   cam_col
        clr.w   cam_row
        bsr     ed_apply_lvl_pal
.back:  movem.l (sp)+,d0-d7/a0-a4
        rts

; Scan .MTL files for ef_src (0=PACKS\, 1=A:\PACKS\, 2=C:\MOUSETRP\PACKS\)
ed_scan_files:
        movem.l d0-d5/a0-a4,-(sp)
        clr.w   ef_count
        movea.l api_ptr(pc),a0
        movea.l API_VBL_TOS(a0),a1
        jsr     (a1)
        pea     ef_dta(pc)
        move.w  #$1a,-(sp)
        trap    #1
        addq.l  #6,sp
        lea     ef_pat0(pc),a0
        move.w  ef_src(pc),d0
        beq.w   .sc
        lea     ef_pat1(pc),a0
        cmpi.w  #1,d0
        beq.w   .sc
        lea     ef_pat2(pc),a0
.sc:    movea.l a0,a4
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$4e,-(sp)
        trap    #1
        addq.l  #8,sp
.lp:    tst.w   d0
        bne.w   .done
        cmpi.w  #ED_PACK_MAX_FILES,ef_count
        bcc.w   .done
        move.w  ef_count(pc),d1
        mulu    #ED_PACK_ENT_SZ,d1
        lea     ef_list,a1
        adda.w  d1,a1
        lea     ef_dta+30(pc),a2
        moveq   #15,d2
.cn:    move.b  (a2)+,(a1)+
        dbra    d2,.cn
        ; Full path: prefix of a4 + ef_dta+30
        movea.l a4,a2
        movea.l a1,a3
.cp:    move.b  (a2)+,d2
        beq.w   .pe
        move.b  d2,(a1)+
        cmpi.b  #'\',d2
        bne.w   .cp
        movea.l a1,a3
        bra.w   .cp
.pe:    movea.l a3,a1
        lea     ef_dta+30(pc),a2
.fn:    move.b  (a2)+,(a1)+
        bne.w   .fn
        addq.w  #1,ef_count
        move.w  #$4f,-(sp)
        trap    #1
        addq.l  #2,sp
        bra.w   .lp
.done:  movea.l api_ptr(pc),a0
        movea.l API_VBL_GAME(a0),a1
        jsr     (a1)
        bsr     ed_apply_mute
        movem.l (sp)+,d0-d5/a0-a4
        rts

ed_save_pack_file:
        movem.l d0-d4/a0-a2,-(sp)
        bsr     ed_commit_level
        ; Build path in ef_path = prefix(ef_src) + save_fname
        lea     ef_pat0(pc),a0
        move.w  ef_src(pc),d0
        beq.w   .bp
        lea     ef_pat1(pc),a0
        cmpi.w  #1,d0
        beq.w   .bp
        lea     ef_pat2(pc),a0
.bp:    lea     ef_path(pc),a1
        movea.l a1,a2
.cp:    move.b  (a0)+,d1
        beq.w   .pe
        move.b  d1,(a1)+
        cmpi.b  #'\',d1
        bne.w   .cp
        movea.l a1,a2
        bra.w   .cp
.pe:    movea.l a2,a1
        lea     save_fname(pc),a0
.fn:    move.b  (a0)+,(a1)+
        bne.w   .fn
        movea.l api_ptr(pc),a0
        movea.l API_VBL_TOS(a0),a1
        jsr     (a1)
        clr.w   -(sp)
        pea     ef_path(pc)
        move.w  #$3c,-(sp)              ; Fcreate
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.w   .done
        move.w  d0,d4
        pea     ED_PACK
        move.l  pack_bytes(pc),-(sp)
        move.w  d4,-(sp)
        move.w  #$40,-(sp)              ; Fwrite
        trap    #1
        lea     12(sp),sp
        move.w  d4,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
.done:  movea.l api_ptr(pc),a0
        movea.l API_VBL_GAME(a0),a1
        jsr     (a1)
        bsr     ed_apply_mute
        movem.l (sp)+,d0-d4/a0-a2
        rts

ed_load_pack_file:
        movem.l d1-d4/a0-a1,-(sp)
        move.w  ef_sel(pc),d0
        mulu    #ED_PACK_ENT_SZ,d0
        lea     ef_list+16,a0
        adda.w  d0,a0
        movea.l api_ptr(pc),a1
        movea.l API_VBL_TOS(a1),a1
        jsr     (a1)
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.w   .fail
        move.w  d0,d4
        pea     ED_PACK
        move.l  #ED_MAX_PACK,-(sp)
        move.w  d4,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d3
        move.w  d4,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        movea.l api_ptr(pc),a1
        movea.l API_VBL_GAME(a1),a1
        jsr     (a1)
        bsr     ed_apply_mute
        cmpi.l  #8,d3
        blt.w   .f0
        cmpi.l  #'MTLV',ED_PACK
        bne.w   .f0
        move.l  d3,pack_bytes
        movem.l (sp)+,d1-d4/a0-a1
        moveq   #1,d0
        rts
.fail:  movea.l api_ptr(pc),a1
        movea.l API_VBL_GAME(a1),a1
        jsr     (a1)
        bsr     ed_apply_mute
.f0:    movem.l (sp)+,d1-d4/a0-a1
        moveq   #0,d0
        rts

; ---- Strings & State Variables (inside MTEDIT.BIN) ---------------------------
bar_strs:
        dc.w    s_b0-bar_strs, s_b1-bar_strs, s_b2-bar_strs, s_b3-bar_strs
        dc.w    s_b4-bar_strs, s_b5-bar_strs, s_b6-bar_strs, s_b7-bar_strs
s_b0:   dc.b    "TILE",0
s_b1:   dc.b    "ENMY",0
s_b2:   dc.b    "STRT",0
s_b3:   dc.b    "LVL ",0
s_b4:   dc.b    "MAP ",0
s_b5:   dc.b    "PACK",0
s_b6:   dc.b    "TEST",0
s_b7:   dc.b    "FILE",0

role_names:
        dc.b    "PLAT",0
        dc.b    "WALL",0
        dc.b    "CRMB",0
        dc.b    "SPRG",0
        dc.b    "CHSE",0
        dc.b    "DOOR",0

mode_hdr_strs:
        dc.w    s_mh0-mode_hdr_strs, s_mh1-mode_hdr_strs, s_mh2-mode_hdr_strs
s_mh0:  dc.b    "TILE MODE",0
s_mh1:  dc.b    "ENMY MODE",0
s_mh2:  dc.b    "STRT MODE",0
str_x:  dc.b    "X",0

str_al_16:      dc.b "16PX",0
str_al_08:      dc.b "+8PX",0
str_pick:       dc.b "PICK",0
str_m_strt:     dc.b "SET START",0
str_m_strt2:    dc.b "CLICK LVL",0
str_face_l:     dc.b "FACE: L",0
str_face_r:     dc.b "FACE: R",0
str_start_tag:  dc.b "START",0
str_lt:         dc.b "<",0
str_gt:         dc.b ">",0
str_u:          dc.b "U",0
str_d:          dc.b "D",0
str_tp_m:       dc.b "TP-",0
str_tp_p:       dc.b "TP+",0
str_box:        dc.b "PATROL",0
str_cancel:     dc.b "CANCEL",0
str_pat1:       dc.b "PATROL 1/2: CLICK CORNER 1 ON MAP",0
str_pat2:       dc.b "PATROL 2/2: CLICK OPPOSITE CORNER",0
str_opts:       dc.b "OPTS",0
str_eo_hdr:     dc.b "ENEMY OPTIONS (ESC:CLOSE)",0
str_eo_rdon:    dc.b "PLATFORM (RIDE): ON ",0
str_eo_rdoff:   dc.b "PLATFORM (RIDE): OFF",0
str_eo_wxon:    dc.b "WRAP X: ON ",0
str_eo_wxoff:   dc.b "WRAP X: OFF",0
str_eo_wyon:    dc.b "WRAP Y: ON ",0
str_eo_wyoff:   dc.b "WRAP Y: OFF",0
str_eo_flon:    dc.b "FLIP ON BOUNCE: ON ",0
str_eo_floff:   dc.b "FLIP ON BOUNCE: OFF",0
str_eo_sfull:   dc.b "SPEED: FULL (100%)",0
str_eo_shalf:   dc.b "SPEED: HALF (50%) ",0
str_eo_sslow:   dc.b "SPEED: SLOW (25%) ",0
str_eo_anim:    dc.b "ANIM DELAY: ",0
str_add:        dc.b "ADD",0
str_del:        dc.b "DEL",0
str_und:        dc.b "UNDO",0
str_ovr:        dc.b "BOX",0
str_mus_off:    dc.b "MUS:OFF",0
str_mus_on:     dc.b "MUS:ON ",0
str_en_hdr:     dc.b "PICK ENEMY TYPE (ESC:CLOSE)",0
str_prev:       dc.b "PREV",0
str_next:       dc.b "NEXT",0
str_minus:      dc.b "-",0
str_plus:       dc.b "+",0
str_tp_hdr:     dc.b "PICK TILE & ROLE (ESC:CLOSE)",0
str_pal_hdr:    dc.b "PALETTE & LEVEL SETTINGS",0
str_deadly:     dc.b "12-15:DEADLY",0
str_rgb_ch:     dc.b "RGB",0
str_scr_on:     dc.b "SCROLL:ON ",0
str_scr_off:    dc.b "SCROLL:OFF",0
str_lvname:     dc.b "NAME:",0
str_ok:         dc.b "OK",0
str_map_hdr:    dc.b "MINIMAP - CLICK TO PAN",0
str_pk_hdr:     dc.b "PACK LEVELS",0
str_edit:       dc.b "EDIT",0
str_new:        dc.b "+NEW",0
str_back:       dc.b "BACK",0
str_fl_hdr:     dc.b "SAVE / LOAD PACK (.MTL)",0
str_sav_as:     dc.b "SAVE AS:",0
str_save:       dc.b "SAVE",0
str_load:       dc.b "LOAD",0
str_exit:       dc.b "EXIT",0

ef_tab_strs:
        dc.w    s_ft0-ef_tab_strs, s_ft1-ef_tab_strs, s_ft2-ef_tab_strs
s_ft0:  dc.b    "GAME PACKS",0
s_ft1:  dc.b    "FLOPPY A:",0
s_ft2:  dc.b    "HARD DISK",0
ef_pat0: dc.b   "PACKS\*.MTL",0
ef_pat1: dc.b   "A:\PACKS\*.MTL",0
ef_pat2: dc.b   "C:\MOUSETRP\PACKS\*.MTL",0
save_fname: dc.b "CUSTOM.MTL",0,0,0,0,0,0
        even

api_ptr:        dc.l    0
ed_clip_w:      dc.w    256
ed_clip_h:      dc.w    184
ed_orig_base:   dc.l    0
ed_muted:       dc.b    1
                even
cur_enemy_type: dc.w    12
en_page:        dc.w    0
pack_bytes:     dc.l    14088
cur_lvl:        dc.w    39
cam_col:        dc.w    0
cam_row:        dc.w    0
cur_tile:       dc.w    0
recent_tiles:   dc.w    1,2,3
sel_enemy:      dc.w    0
pal_sel:        dc.w    0
pk_scroll:      dc.w    0
undo_cnt:       dc.w    0
undo_head:      dc.w    0
prev_keys:      dc.w    0
ed_exit_code:   dc.w    -1
col_fg:         dc.w    15
col_hi:         dc.w    14
col_bg:         dc.w    0
ef_src:         dc.w    0
ef_count:       dc.w    0
ef_sel:         dc.w    0
cur_mode:       dc.b    0
cur_role:       dc.b    ROLE_WALL
show_overlays:  dc.b    1
tile_align:     dc.b    1
box_drag:       dc.b    0
                even
box_x1:         dc.w    0
box_y1:         dc.w    0
ed_dirty:       dc.b    1
modal_dirty:    dc.b    1
prev_mbtn:      dc.b    0
hk_prev:        dcb.b   16,0
                even
ed_saved_pal:   ds.w    16
ed_str_buf:     ds.b    48
ef_dta:         ds.b    44
ef_path:        ds.b    64
ef_list:        ds.b    ED_PACK_MAX_FILES*ED_PACK_ENT_SZ
