; ============================================================================
; Austerlitz Usability Suite (v4) — UI Core, 4x6 Font, Overlays & Order Builder
; Included at the end of austerlitz_fast.s (before terrain_cache_bss).
; All routines are position-independent 68000 code.
; ============================================================================

ORIG_3CE4E_OFF  equ     $2a8d8          ; jsr $40e60 (evnt_multi in sub_03ce00)
ORIG_40E60_OFF  equ     $2e8ea          ; sub_040e60 (AES evnt_multi)
ORIG_362F6_OFF  equ     $23d80          ; unit draw block inside sub_0361cc
ORIG_2C12C_OFF  equ     $19bb6          ; clear_to_eol in Order line editor
ORIG_MOUSE_SHOW_OFF equ $2b21a          ; v_show_c(vdi_handle, 0)
ORIG_MOUSE_HIDE_OFF equ $2b230          ; v_hide_c(vdi_handle)
DATA_59BF4      equ     $4767e          ; $59bf4 - $12576 (generals table)
DATA_649D0      equ     $5245a          ; $649d0 - $12576 (side gen counts)
DATA_6C28E      equ     $59d18          ; $6c28e - $12576 (ZLEX.TAB in RAM)
VAR_64A50       equ     $524da          ; $64a50 - $12576 (vx, vy, dir)
VAR_5240E       equ     $5240e          ; current side (0=French, 1=Allies)
VAR_5241A       equ     $5241a          ; see_other_eyes[2] (longs: Fr, Al)
VAR_5C23E       equ     $5c23e          ; Order cursor pos (long)
VAR_5C242       equ     $5c242          ; Order buffer len (long)

; ----------------------------------------------------------------------------
; Helper: get RAM pointer from PAYLOAD_OFF-relative offset
; Macro-free helper: caller passes offset in d0 -> returns addr in a0
; ----------------------------------------------------------------------------
ui_get_ptr:
        lea     payload_start(pc), a0
        adda.l  d0, a0
        rts

; ----------------------------------------------------------------------------
; VDI Mouse Hide / Show (via Austerlitz's own v_hide_c / v_show_c wrappers)
; ----------------------------------------------------------------------------
ui_mouse_hide:
        movem.l d0-d2/a0-a2, -(sp)
        lea     payload_start(pc), a0
        adda.l  #(ORIG_MOUSE_HIDE_OFF-PAYLOAD_OFF), a0
        jsr     (a0)
        movem.l (sp)+, d0-d2/a0-a2
        rts

ui_mouse_show:
        movem.l d0-d2/a0-a2, -(sp)
        lea     payload_start(pc), a0
        adda.l  #(ORIG_MOUSE_SHOW_OFF-PAYLOAD_OFF), a0
        jsr     (a0)
        movem.l (sp)+, d0-d2/a0-a2
        rts

; ----------------------------------------------------------------------------
; Screen Save / Restore (32,000 bytes between real_scr_base and ui_save_bss)
; ----------------------------------------------------------------------------
ui_save_screen:
        bsr.w   ui_mouse_hide
        movem.l d0-d7/a0-a4, -(sp)
        movea.l real_scr_base(pc), a0
        lea     terrain_cache_bss(pc), a1
        adda.l  #32256, a1              ; ui_save_bss
        move.w  #799, d7
.sl:    movem.l (a0)+, d0-d6/a2-a4
        movem.l d0-d6/a2-a4, (a1)
        lea     40(a1), a1
        dbra    d7, .sl
        movem.l (sp)+, d0-d7/a0-a4
        rts

ui_restore_screen:
        movem.l d0-d7/a0-a4, -(sp)
        lea     terrain_cache_bss(pc), a0
        adda.l  #32256, a0              ; ui_save_bss
        movea.l real_scr_base(pc), a1
        move.w  #799, d7
.rl:    movem.l (a0)+, d0-d6/a2-a4
        movem.l d0-d6/a2-a4, (a1)
        lea     40(a1), a1
        dbra    d7, .rl
        movem.l (sp)+, d0-d7/a0-a4
        bsr.w   ui_mouse_show
        rts

; ----------------------------------------------------------------------------
; ui_fill_rect(d0=x, d1=y, d2=w, d3=h, d4=hw_color 0..15)
; Clobbers nothing. Clipped to 320x200.
; ----------------------------------------------------------------------------
ui_fill_rect:
        movem.l d0-d7/a0-a3, -(sp)
        tst.w   d2
        ble.w   .fr_done
        tst.w   d3
        ble.w   .fr_done
        move.w  d0, d5                  ; x0
        move.w  d0, d6
        add.w   d2, d6
        subq.w  #1, d6                  ; x1 = x + w - 1
        cmpi.w  #319, d5
        bgt.w   .fr_done
        tst.w   d6
        blt.w   .fr_done
        tst.w   d5
        bge.s   .x0_ok
        moveq   #0, d5
.x0_ok: cmpi.w  #319, d6
        ble.s   .x1_ok
        move.w  #319, d6
.x1_ok:
        move.w  d1, d2                  ; y0
        add.w   d2, d3
        subq.w  #1, d3                  ; y1 = y + h - 1
        cmpi.w  #199, d2
        bgt.w   .fr_done
        tst.w   d3
        blt.w   .fr_done
        tst.w   d2
        bge.s   .y0_ok
        moveq   #0, d2
.y0_ok: cmpi.w  #199, d3
        ble.s   .y1_ok
        move.w  #199, d3
.y1_ok:
        sub.w   d2, d3                  ; rows - 1
        ; Row base = real_scr_base + y0 * 160
        movea.l real_scr_base(pc), a0
        move.w  d2, d0
        mulu.w  #160, d0
        adda.l  d0, a0
        ; Plane fill words -> d0 (p0/p1), d1 (p2/p3)
        andi.w  #$f, d4
        lsl.w   #3, d4
        lea     plane_fills(pc), a1
        adda.w  d4, a1
        move.l  (a1)+, d0               ; p0|p1
        move.l  (a1), d1                ; p2|p3
        ; Save d5/d6 = x0/x1, compute word indices
        move.w  d5, d2
        lsr.w   #4, d2                  ; w0
        move.w  d6, d4
        lsr.w   #4, d4                  ; w1
        andi.w  #15, d5
        add.w   d5, d5
        lea     left_mask_tbl(pc), a2
        move.w  0(a2, d5.w), d5         ; left_mask
        andi.w  #15, d6
        add.w   d6, d6
        lea     right_mask_tbl(pc), a2
        move.w  0(a2, d6.w), d6         ; right_mask
        lsl.w   #3, d2
        adda.w  d2, a0                  ; start word ptr
        lsr.w   #3, d2
        sub.w   d2, d4                  ; word_span = w1 - w0
        bne.s   .multi_word
        and.w   d6, d5                  ; single word mask
        move.w  d5, d6
        not.w   d6                      ; ~mask
.sw_loop:
        and.w   d6, (a0)
        move.l  d0, d2
        swap    d2
        and.w   d5, d2
        or.w    d2, (a0)+
        and.w   d6, (a0)
        move.w  d0, d2
        and.w   d5, d2
        or.w    d2, (a0)+
        and.w   d6, (a0)
        move.l  d1, d2
        swap    d2
        and.w   d5, d2
        or.w    d2, (a0)+
        and.w   d6, (a0)
        move.w  d1, d2
        and.w   d5, d2
        or.w    d2, (a0)+
        lea     152(a0), a0
        dbra    d3, .sw_loop
        bra.s   .fr_done

.multi_word:
        subq.w  #1, d4                  ; mid_plus_1; inner = d4 - 1
        move.w  d4, a2                  ; save word_span-1
        move.w  #160, d7
        addq.w  #1, d4
        lsl.w   #3, d4
        sub.w   d4, d7
        subq.w  #8, d7                  ; row_advance = 160 - (span+1)*8
        movea.w d7, a3
.mw_row:
        ; Left word
        move.w  d5, d7
        not.w   d7
        and.w   d7, (a0)
        move.l  d0, d2
        swap    d2
        and.w   d5, d2
        or.w    d2, (a0)+
        and.w   d7, (a0)
        move.w  d0, d2
        and.w   d5, d2
        or.w    d2, (a0)+
        and.w   d7, (a0)
        move.l  d1, d2
        swap    d2
        and.w   d5, d2
        or.w    d2, (a0)+
        and.w   d7, (a0)
        move.w  d1, d2
        and.w   d5, d2
        or.w    d2, (a0)+
        ; Middle full words
        move.w  a2, d4
        subq.w  #1, d4
        bmi.s   .mw_right
.mw_mid:
        move.l  d0, (a0)+
        move.l  d1, (a0)+
        dbra    d4, .mw_mid
.mw_right:
        move.w  d6, d7
        not.w   d7
        and.w   d7, (a0)
        move.l  d0, d2
        swap    d2
        and.w   d6, d2
        or.w    d2, (a0)+
        and.w   d7, (a0)
        move.w  d0, d2
        and.w   d6, d2
        or.w    d2, (a0)+
        and.w   d7, (a0)
        move.l  d1, d2
        swap    d2
        and.w   d6, d2
        or.w    d2, (a0)+
        and.w   d7, (a0)
        move.w  d1, d2
        and.w   d6, d2
        or.w    d2, (a0)+
        adda.w  a3, a0
        dbra    d3, .mw_row
.fr_done:
        movem.l (sp)+, d0-d7/a0-a3
        rts

; ----------------------------------------------------------------------------
; ui_draw_box(d0=x, d1=y, d2=w, d3=h, d4=bg_color, d5=border_color)
; ----------------------------------------------------------------------------
ui_draw_box:
        movem.l d0-d5, -(sp)
        bsr.w   ui_fill_rect            ; background
        ; Top border
        movem.l d2-d4, -(sp)
        move.w  d5, d4
        moveq   #1, d3
        bsr.w   ui_fill_rect
        movem.l (sp)+, d2-d4
        ; Bottom border
        movem.l d1-d4, -(sp)
        add.w   d3, d1
        subq.w  #1, d1
        moveq   #1, d3
        move.w  d5, d4
        bsr.w   ui_fill_rect
        movem.l (sp)+, d1-d4
        ; Left border
        movem.l d2-d4, -(sp)
        moveq   #1, d2
        move.w  d5, d4
        bsr.w   ui_fill_rect
        movem.l (sp)+, d2-d4
        ; Right border
        movem.l d0/d2/d4, -(sp)
        add.w   d2, d0
        subq.w  #1, d0
        moveq   #1, d2
        move.w  d5, d4
        bsr.w   ui_fill_rect
        movem.l (sp)+, d0/d2/d4
        movem.l (sp)+, d0-d5
        rts

; ----------------------------------------------------------------------------
; ui_draw_str(d0=x, d1=y, d2=fg_hw, d3=bg_hw, a0=null_term_str)
; Draws 4x6 characters with 5px advance (bg_hw < 0 means transparent bg).
; ----------------------------------------------------------------------------
ui_draw_str:
        movem.l d0-d7/a0-a4, -(sp)
        movea.l a0, a1                  ; str ptr
        move.w  d0, d4                  ; cur_x
        move.w  d1, d5                  ; cur_y
.str_loop:
        moveq   #0, d6
        move.b  (a1)+, d6
        beq.w   .str_done
        cmpi.w  #315, d4
        bgt.w   .str_done
        ; Optional solid background cell (5x7)
        tst.w   d3
        bmi.s   .no_bg
        movem.l d0-d4, -(sp)
        move.w  d4, d0
        move.w  d5, d1
        move.w  d3, d4
        moveq   #5, d2
        moveq   #7, d3
        bsr.w   ui_fill_rect
        movem.l (sp)+, d0-d4
.no_bg:
        subi.w  #$20, d6
        bcs.s   .next_ch
        cmpi.w  #94, d6
        bhi.s   .next_ch
        mulu.w  #6, d6
        lea     font_4x6(pc), a2
        adda.w  d6, a2                  ; 6 glyph rows
        ; Screen row base
        movea.l real_scr_base(pc), a3
        move.w  d5, d0
        mulu.w  #160, d0
        adda.l  d0, a3
        move.w  d4, d0
        lsr.w   #4, d0
        lsl.w   #3, d0
        adda.w  d0, a3                  ; base word of char x
        move.w  d4, d7
        andi.w  #15, d7                 ; bit offset 0..15
        moveq   #5, d6                  ; 6 rows
.ch_row:
        moveq   #0, d0
        move.b  (a2)+, d0
        lsr.w   #4, d0                  ; 4-bit glyph row in bits 3..0
        beq.s   .ch_next_row
        ; Shift 4-bit nibble into 32-bit mask at bit (31 - d7 .. 28 - d7)
        swap    d0
        lsl.l   #8, d0
        lsl.l   #4, d0                  ; bits 31..28
        lsr.l   d7, d0                  ; upper word = word0 mask, lower word = word1 mask
        movea.l a3, a4
        ; Plot word0
        move.l  d0, d1
        swap    d1                      ; word0 mask in d1.w
        beq.s   .try_w1
        move.w  d0, -(sp)
        bsr.s   .plot_word_mask
        move.w  (sp)+, d0
.try_w1:
        tst.w   d0                      ; word1 mask in d0.w
        beq.s   .ch_next_row
        lea     8(a3), a4
        move.w  d0, d1
        bsr.s   .plot_word_mask
.ch_next_row:
        lea     160(a3), a3
        dbra    d6, .ch_row
.next_ch:
        addq.w  #5, d4
        bra.w   .str_loop
.str_done:
        movem.l (sp)+, d0-d7/a0-a4
        rts

; Helper: plot 16-bit mask d1.w at (a4) with hw color d2.w
.plot_word_mask:
        move.w  d1, d0
        not.w   d0
        btst    #0, d2
        beq.s   .p0_clr
        or.w    d1, (a4)+
        bra.s   .p1
.p0_clr:
        and.w   d0, (a4)+
.p1:    btst    #1, d2
        beq.s   .p1_clr
        or.w    d1, (a4)+
        bra.s   .p2
.p1_clr:
        and.w   d0, (a4)+
.p2:    btst    #2, d2
        beq.s   .p2_clr
        or.w    d1, (a4)+
        bra.s   .p3
.p2_clr:
        and.w   d0, (a4)+
.p3:    btst    #3, d2
        beq.s   .p3_clr
        or.w    d1, (a4)+
        rts
.p3_clr:
        and.w   d0, (a4)+
        rts

; ----------------------------------------------------------------------------
; ui_wait_key: GEMDOS 0x08 Cnecin() -> d0.l (low byte=ASCII, bits 23..16=scan)
; ----------------------------------------------------------------------------
ui_wait_key:
        movem.l d1-d2/a0-a2, -(sp)
        move.w  #8, -(sp)
        trap    #1
        addq.l  #2, sp
        movem.l (sp)+, d1-d2/a0-a2
        rts

; ----------------------------------------------------------------------------
; Queue command string at a0 (null-terminated) into cmd_inject_buf
; ----------------------------------------------------------------------------
ui_queue_cmd:
        movem.l d0/a0-a1, -(sp)
        lea     cmd_inject_buf(pc), a1
        moveq   #0, d0
.ql:    move.b  (a0)+, (a1)+
        beq.s   .qd
        addq.w  #1, d0
        cmpi.w  #78, d0
        blt.s   .ql
.qd:    lea     cmd_inject_len(pc), a0
        move.w  d0, (a0)
        lea     cmd_inject_pos(pc), a0
        clr.w   (a0)
        movem.l (sp)+, d0/a0-a1
        rts

; ----------------------------------------------------------------------------
; Clear Austerlitz's Order: line buffer ($5c144) and screen text cleanly
; ----------------------------------------------------------------------------
ui_clear_order_line:
        movem.l d0-d2/a0-a2, -(sp)
        lea     payload_start(pc), a0
        adda.l  #(VAR_5C242-PAYLOAD_OFF), a0
        tst.l   (a0)
        beq.s   .col_done
        lea     payload_start(pc), a0
        adda.l  #(VAR_5C23E-PAYLOAD_OFF), a0
        clr.l   (a0)                    ; cursor = 0
        lea     payload_start(pc), a2
        adda.l  #(ORIG_2C12C_OFF-PAYLOAD_OFF), a2
        bsr.w   ui_mouse_hide
        jsr     (a2)                    ; erases 0..len on screen + RAM, sets len=0
        bsr.w   ui_mouse_show
.col_done:
        movem.l (sp)+, d0-d2/a0-a2
        rts

; ----------------------------------------------------------------------------
; Check if current side enabled "see other than from your own eyes" ($5241a)
; Returns d0.w = 1 if enabled, 0 if disabled
; ----------------------------------------------------------------------------
ui_can_look_other:
        move.l  a0, -(sp)
        lea     payload_start(pc), a0
        adda.l  #(VAR_5240E-PAYLOAD_OFF), a0
        move.l  (a0), d0
        asl.l   #2, d0
        lea     payload_start(pc), a0
        adda.l  #(VAR_5241A-PAYLOAD_OFF), a0
        tst.l   0(a0, d0.l)
        sne     d0
        andi.w  #1, d0
        movea.l (sp)+, a0
        rts

; ----------------------------------------------------------------------------
; Modal notice explaining why LOOK FROM is disabled when setup option was N
; ----------------------------------------------------------------------------
ui_show_look_disabled:
        movem.l d0-d5/a0, -(sp)
        moveq   #36, d0
        moveq   #56, d1
        move.w  #248, d2
        moveq   #76, d3
        moveq   #15, d4                 ; black bg (hw 15)
        moveq   #1, d5                  ; red border (hw 1)
        bsr.w   ui_draw_box
        moveq   #46, d0
        moveq   #64, d1
        moveq   #13, d2                 ; yellow title (hw 13)
        moveq   #-1, d3
        lea     str_lookdis_0(pc), a0
        bsr.w   ui_draw_str
        moveq   #46, d0
        moveq   #78, d1
        moveq   #0, d2                  ; white text (hw 0)
        moveq   #-1, d3
        lea     str_lookdis_1(pc), a0
        bsr.w   ui_draw_str
        moveq   #46, d0
        moveq   #88, d1
        lea     str_lookdis_2(pc), a0
        bsr.w   ui_draw_str
        moveq   #46, d0
        moveq   #102, d1
        moveq   #9, d2                  ; cyan tip (hw 9)
        lea     str_lookdis_3(pc), a0
        bsr.w   ui_draw_str
        moveq   #46, d0
        moveq   #112, d1
        lea     str_lookdis_4(pc), a0
        bsr.w   ui_draw_str
        moveq   #46, d0
        moveq   #122, d1
        moveq   #0, d2
        lea     str_lookdis_5(pc), a0
        bsr.w   ui_draw_str
        bsr.w   ui_wait_key
        movem.l (sp)+, d0-d5/a0
        rts

; ----------------------------------------------------------------------------
; Hook: 0x03ce4e (AES evnt_multi inside sub_03ce00 command loop)
; ----------------------------------------------------------------------------
hook_3ce4e:
        bsr.w   ensure_screen_init
        ; 1. If queued command chars remain, inject one per call
        move.w  cmd_inject_pos(pc), d0
        cmp.w   cmd_inject_len(pc), d0
        bge.s   .no_inject
        lea     cmd_inject_buf(pc), a0
        moveq   #0, d1
        move.b  0(a0, d0.w), d1
        addq.w  #1, d0
        lea     cmd_inject_pos(pc), a0
        move.w  d0, (a0)
        move.w  d1, -2(a6)              ; key word (ASCII in low byte)
        moveq   #1, d0                  ; MU_KEYBD
        lea     payload_start(pc), a0
        adda.l  #(ORIG_3CE4E_OFF+6-PAYLOAD_OFF), a0
        jmp     (a0)

.no_inject:
        ; Draw unobtrusive bottom Hotkey Hint Bar (y=192..199)
        movem.l d0-d4/a0, -(sp)
        bsr.w   ui_mouse_hide
        moveq   #0, d0
        move.w  #192, d1
        move.w  #320, d2
        moveq   #8, d3
        moveq   #15, d4                 ; black bar (hw 15)
        bsr.w   ui_fill_rect
        moveq   #2, d0
        move.w  #193, d1
        moveq   #0, d2                  ; white/grey text (hw 0)
        moveq   #-1, d3                 ; transparent
        lea     str_hintbar(pc), a0
        bsr.w   ui_draw_str
        bsr.w   ui_mouse_show
        movem.l (sp)+, d0-d4/a0

.re_poll:
        ; Call original AES evnt_multi ($40e60) with args already on stack!
        ; Wait: our call pushed nothing, and 0x03ce54 does lea $5c(sp),sp.
        ; So we call $40e60 via jsr (a0) and check result in d0!
        lea     payload_start(pc), a0
        adda.l  #(ORIG_40E60_OFF-PAYLOAD_OFF), a0
        jsr     (a0)
        cmpi.l  #1, d0
        bne.s   .chk_btn

        ; MU_KEYBD: check scan code in high byte of -2(a6)
        move.w  -2(a6), d1
        lsr.w   #8, d1
        cmpi.b  #$3b, d1                ; F1
        beq.s   .do_help
        cmpi.b  #$62, d1                ; Help
        beq.s   .do_help
        cmpi.b  #$3c, d1                ; F2
        beq.s   .do_map
        cmpi.b  #$0f, d1                ; Tab
        beq.s   .do_map
        cmpi.b  #$3d, d1                ; F3
        beq.s   .do_oob
        cmpi.b  #$3e, d1                ; F4
        beq.s   .do_order
        cmpi.b  #$3f, d1                ; F5 (rotate view left)
        beq.s   .turn_left
        cmpi.b  #$40, d1                ; F6 (rotate view right)
        beq.s   .turn_right
        bra.w   .ret_evnt

.chk_btn:
        cmpi.l  #2, d0
        bne.w   .ret_evnt
        bsr.w   ui_try_click_unit
        tst.w   d0
        bne.s   .after_overlay
        bra.w   .ret_evnt

.do_help:
        bsr.w   ui_show_help
        bra.s   .after_overlay
.do_map:
        bsr.w   ui_show_map
        bra.s   .after_overlay
.do_oob:
        bsr.w   ui_show_oob
        bra.s   .after_overlay
.do_order:
        moveq   #-1, d0
        bsr.w   ui_show_order_builder
.after_overlay:
        ; If overlay queued a command, optionally clear Order: line first, then inject
        move.w  cmd_inject_pos(pc), d0
        cmp.w   cmd_inject_len(pc), d0
        bge.w   .re_poll
        move.w  cmd_clear_first(pc), d0
        beq.w   hook_3ce4e
        lea     cmd_clear_first(pc), a0
        clr.w   (a0)
        bsr.w   ui_clear_order_line
        bra.w   hook_3ce4e

.turn_left:
        moveq   #-2, d0
        bra.s   .do_turn
.turn_right:
        moveq   #2, d0
.do_turn:
        movem.l d0-d7/a0-a5, -(sp)
        lea     payload_start(pc), a0
        adda.l  #(VAR_64A50-PAYLOAD_OFF), a0
        ; Guard: only rotate when on the 3D battlefield (hit_count != 0)
        move.w  hit_count(pc), d1
        beq.w   .dt_done
        bsr.w   ui_mouse_hide
        add.l   8(a0), d0               ; dir = (dir +- 2) & 6 (cardinal 0,2,4,6)
        andi.l  #6, d0
        move.l  d0, 8(a0)
        ; Save bottom 54 scanlines (y=146..199, Order: box + hint bar)
        movea.l real_scr_base(pc), a3
        adda.l  #23360, a3
        lea     terrain_cache_bss(pc), a4
        adda.l  #(32256+23360), a4
        move.w  #215, d7                ; 216 * 40 = 8640 bytes
.dt_sv: movem.l (a3)+, d0-d6/a1-a2/a5
        movem.l d0-d6/a1-a2/a5, (a4)
        lea     40(a4), a4
        dbra    d7, .dt_sv
        ; Call sub_036a42(vx, vy, dir)
        move.l  8(a0), -(sp)            ; dir ($64a58)
        move.l  4(a0), -(sp)            ; vy  ($64a54)
        move.l  (a0), -(sp)             ; vx  ($64a50)
        lea     payload_start(pc), a2
        adda.l  #(ORIG_36A42_OFF-PAYLOAD_OFF), a2
        jsr     (a2)
        lea     12(sp), sp
        ; Restore bottom 54 scanlines (y=146..199)
        lea     terrain_cache_bss(pc), a3
        adda.l  #(32256+23360), a3
        movea.l real_scr_base(pc), a4
        adda.l  #23360, a4
        move.w  #215, d7
.dt_rs: movem.l (a3)+, d0-d6/a1-a2/a5
        movem.l d0-d6/a1-a2/a5, (a4)
        lea     40(a4), a4
        dbra    d7, .dt_rs
        bsr.w   ui_mouse_show
.dt_done:
        movem.l (sp)+, d0-d7/a0-a5
        bra.w   .re_poll

.ret_evnt:
        lea     payload_start(pc), a0
        adda.l  #(ORIG_3CE4E_OFF+6-PAYLOAD_OFF), a0
        jmp     (a0)

; ----------------------------------------------------------------------------
; Overlay 1: F1 / Help — Command & Syntax Reference Card
; ----------------------------------------------------------------------------
ui_show_help:
        movem.l d0-d5/a0-a1, -(sp)
        bsr.w   ui_save_screen
        moveq   #10, d0
        moveq   #8, d1
        move.w  #300, d2
        move.w  #180, d3
        moveq   #15, d4                 ; black bg (hw 15)
        moveq   #0, d5                  ; white border (hw 0)
        bsr.w   ui_draw_box

        moveq   #18, d0
        moveq   #14, d1
        moveq   #13, d2                 ; bright yellow title (hw 13)
        moveq   #-1, d3
        lea     str_help_0(pc), a0
        bsr.w   ui_draw_str

        lea     help_lines(pc), a1
        moveq   #26, d1
        moveq   #0, d2                  ; white body text (hw 0)
.hlp_loop:
        move.w  (a1)+, d0
        beq.s   .hlp_wait
        lea     payload_start(pc), a0
        adda.w  d0, a0
        moveq   #16, d0
        bsr.w   ui_draw_str
        addi.w  #10, d1
        bra.s   .hlp_loop
.hlp_wait:
        bsr.w   ui_wait_key
        bsr.w   ui_restore_screen
        movem.l (sp)+, d0-d5/a0-a1
        rts

; ----------------------------------------------------------------------------
; Overlay 2: F2 / Tab — 2D Tactical Map Overlay
; ----------------------------------------------------------------------------
ui_show_map:
        movem.l d0-d7/a0-a4, -(sp)
        bsr.w   ui_save_screen
        moveq   #10, d0
        moveq   #6, d1
        move.w  #300, d2
        move.w  #188, d3
        moveq   #15, d4                 ; black bg
        moveq   #0, d5                  ; white border
        bsr.w   ui_draw_box

        moveq   #16, d0
        moveq   #10, d1
        moveq   #13, d2                 ; yellow title
        moveq   #-1, d3
        lea     str_map_title(pc), a0
        bsr.w   ui_draw_str

        ; Fast 2x2 plotter for 80x130 terrain grid at sx=32+y*2, sy=20+x*2
        lea     payload_start(pc), a2
        adda.l  #(DATA_4517C-PAYLOAD_OFF), a2
        movea.l real_scr_base(pc), a0
        adda.w  #(20*160+16), a0        ; sx=32 (word 2 = +16 bytes), sy=20
        moveq   #0, d5                  ; x = 0..79
.map_x:
        movea.l a2, a3
        movea.l a0, a4                  ; row word ptr
        move.w  #$c000, d1              ; 2-bit pixel mask
        moveq   #0, d6                  ; y = 0..129
.map_y:
        move.b  1(a3), d4
        andi.w  #$0f, d4
        moveq   #2, d7                  ; 0: bright green
        cmpi.b  #1, d4
        beq.s   .t_darkg
        cmpi.b  #2, d4
        beq.s   .t_river
        cmpi.b  #3, d4
        beq.s   .t_road
        cmpi.b  #4, d4
        beq.s   .t_town
        bra.s   .t_unit
.t_darkg:
        moveq   #5, d7                  ; dark green
        bra.s   .t_unit
.t_river:
        moveq   #4, d7                  ; blue
        bra.s   .t_unit
.t_road:
        moveq   #3, d7                  ; brown/orange
        bra.s   .t_unit
.t_town:
        moveq   #0, d7                  ; white/grey
.t_unit:
        cmpi.b  #$ff, 3(a3)
        beq.s   .plot_fast
        moveq   #13, d7                 ; bright yellow for occupied cell
.plot_fast:
        ; Plot 2px mask d1.w with hw color d7.w into (a4) and 160(a4)
        move.w  d1, d0
        not.w   d0
        btst    #0, d7
        beq.s   .mp0c
        or.w    d1, (a4)
        or.w    d1, 160(a4)
        bra.s   .mp1
.mp0c:  and.w   d0, (a4)
        and.w   d0, 160(a4)
.mp1:   btst    #1, d7
        beq.s   .mp1c
        or.w    d1, 2(a4)
        or.w    d1, 162(a4)
        bra.s   .mp2
.mp1c:  and.w   d0, 2(a4)
        and.w   d0, 162(a4)
.mp2:   btst    #2, d7
        beq.s   .mp2c
        or.w    d1, 4(a4)
        or.w    d1, 164(a4)
        bra.s   .mp3
.mp2c:  and.w   d0, 4(a4)
        and.w   d0, 164(a4)
.mp3:   btst    #3, d7
        beq.s   .mp3c
        or.w    d1, 6(a4)
        or.w    d1, 166(a4)
        bra.s   .mp_nxt
.mp3c:  and.w   d0, 6(a4)
        and.w   d0, 166(a4)
.mp_nxt:
        lsr.w   #2, d1
        bne.s   .mp_same_w
        move.w  #$c000, d1
        addq.l  #8, a4
.mp_same_w:
        addq.l  #6, a3
        addq.w  #1, d6
        cmpi.w  #130, d6
        blt.w   .map_y
        adda.w  #$30c, a2
        lea     320(a0), a0             ; next 2 scanlines
        addq.w  #1, d5
        cmpi.w  #80, d5
        blt.w   .map_x

        ; Overlay French (cyan=9) and Allied (red=1) generals from DATA_59BF4
        moveq   #0, d5                  ; side = 0 (French)
        bsr.w   .plot_side_gens
        moveq   #1, d5                  ; side = 1 (Allies)
        bsr.w   .plot_side_gens

        ; Plot camera crosshair at (vx, vy)
        lea     payload_start(pc), a0
        adda.l  #(VAR_64A50-PAYLOAD_OFF), a0
        move.l  (a0), d5                ; vx (0..79)
        move.l  4(a0), d6               ; vy (0..129)
        move.w  d6, d0
        add.w   d0, d0
        addi.w  #30, d0
        move.w  d5, d1
        add.w   d1, d1
        addi.w  #20, d1
        moveq   #5, d2
        moveq   #1, d3
        moveq   #0, d4                  ; white horizontal bar
        bsr.w   ui_fill_rect
        addq.w  #2, d0
        subq.w  #2, d1
        moveq   #1, d2
        moveq   #5, d3
        bsr.w   ui_fill_rect

        ; Initialize cursor at (vx, vy) and draw XOR crosshair, then show mouse
        lea     map_last_mx(pc), a0
        move.w  #-1, (a0)
        lea     map_last_my(pc), a0
        move.w  #-1, (a0)
        bsr.w   .xor_crosshair
        bsr.w   .draw_map_footer
        bsr.w   ui_mouse_show

        ; Interactive cursor + mouse loop: (d5=cur_x, d6=cur_y)
.map_loop:
        bsr.w   .map_evnt_multi         ; d0.l = event flags
        move.l  d0, d7                  ; save flags in d7

        ; 1. Check if mouse moved inside map grid (sx=32..291, sy=20..179)
        move.w  map_ev_mx(pc), d0
        move.w  map_ev_my(pc), d1
        cmp.w   map_last_mx(pc), d0
        bne.s   .chk_mpos
        cmp.w   map_last_my(pc), d1
        beq.s   .chk_mbtn
.chk_mpos:
        cmpi.w  #32, d0
        blt.s   .chk_mbtn
        cmpi.w  #292, d0
        bge.s   .chk_mbtn
        cmpi.w  #20, d1
        blt.s   .chk_mbtn
        cmpi.w  #180, d1
        bge.s   .chk_mbtn
        lea     map_last_mx(pc), a0
        move.w  d0, (a0)
        lea     map_last_my(pc), a0
        move.w  d1, (a0)
        subi.w  #20, d1
        lsr.w   #1, d1                  ; new_x = 0..79
        subi.w  #32, d0
        lsr.w   #1, d0                  ; new_y = 0..129
        cmp.w   d5, d1
        bne.s   .upd_cur
        cmp.w   d6, d0
        beq.s   .chk_mbtn
.upd_cur:
        bsr.w   ui_mouse_hide
        bsr.w   .xor_crosshair          ; erase old
        move.w  d1, d5
        move.w  d0, d6
        bsr.w   .xor_crosshair          ; draw new
        bsr.w   .draw_map_footer
        bsr.w   ui_mouse_show

.chk_mbtn:
        ; 2. Left click inside map grid -> LOOK E FROM nearest place
        btst    #1, d7                  ; MU_BUTTON?
        beq.s   .chk_mkey
        move.w  map_ev_mx(pc), d0
        move.w  map_ev_my(pc), d1
        cmpi.w  #32, d0
        blt.s   .chk_mkey
        cmpi.w  #292, d0
        bge.s   .chk_mkey
        cmpi.w  #20, d1
        blt.s   .chk_mkey
        cmpi.w  #180, d1
        bge.s   .chk_mkey
        subi.w  #20, d1
        lsr.w   #1, d1
        subi.w  #32, d0
        lsr.w   #1, d0
        move.w  d1, d5
        move.w  d0, d6
        bra.w   .m_look

.chk_mkey:
        btst    #0, d7                  ; MU_KEYBD?
        beq.w   .map_loop
        move.w  map_ev_key(pc), d0
        move.w  d0, d1
        lsr.w   #8, d1                  ; d1.b = scan code
        cmpi.b  #$1b, d0                ; ASCII Esc
        beq.w   .map_close
        cmpi.b  #$09, d0                ; ASCII Tab
        beq.w   .map_close
        cmpi.b  #$01, d1                ; Esc
        beq.w   .map_close
        cmpi.b  #$3c, d1                ; F2
        beq.w   .map_close
        cmpi.b  #$0f, d1                ; Tab
        beq.w   .map_close
        cmpi.b  #$48, d1                ; Up
        beq.s   .m_up
        cmpi.b  #$50, d1                ; Down
        beq.s   .m_dn
        cmpi.b  #$4b, d1                ; Left
        beq.s   .m_lt
        cmpi.b  #$4d, d1                ; Right
        beq.s   .m_rt
        andi.b  #$df, d0                ; uppercase ASCII
        cmpi.b  #'L', d0
        beq.s   .m_look
        cmpi.b  #'O', d0
        beq.w   .m_order
        bra.w   .map_loop

.m_up:  move.w  d5, d1
        move.w  d6, d0
        subq.w  #4, d1
        bge.s   .m_mv
        moveq   #0, d1
        bra.s   .m_mv
.m_dn:  move.w  d5, d1
        move.w  d6, d0
        addq.w  #4, d1
        cmpi.w  #79, d1
        ble.s   .m_mv
        move.w  #79, d1
        bra.s   .m_mv
.m_lt:  move.w  d5, d1
        move.w  d6, d0
        subq.w  #5, d0
        bge.s   .m_mv
        moveq   #0, d0
        bra.s   .m_mv
.m_rt:  move.w  d5, d1
        move.w  d6, d0
        addq.w  #5, d0
        cmpi.w  #129, d0
        ble.s   .m_mv
        move.w  #129, d0
.m_mv:  cmp.w   d5, d1
        bne.s   .m_mv2
        cmp.w   d6, d0
        beq.w   .map_loop
.m_mv2: bsr.w   ui_mouse_hide
        bsr.w   .xor_crosshair
        move.w  d1, d5
        move.w  d0, d6
        bsr.w   .xor_crosshair
        bsr.w   .draw_map_footer
        bsr.w   ui_mouse_show
        bra.w   .map_loop

.m_look:
        bsr.w   ui_can_look_other
        tst.w   d0
        bne.s   .m_look_ok
        bsr.w   ui_mouse_hide
        bsr.w   ui_show_look_disabled
        bra.s   .map_close_hidden
.m_look_ok:
        bsr.w   .find_nearest_place     ; a0 -> place name
        lea     cmd_inject_buf(pc), a1
        lea     str_look_from(pc), a2
.ml1:   move.b  (a2)+, (a1)+
        bne.s   .ml1
        subq.l  #1, a1
.ml2:   move.b  (a0)+, (a1)+
        bne.s   .ml2
        subq.l  #1, a1
        move.b  #13, (a1)+
        clr.b   (a1)
        lea     cmd_inject_buf(pc), a0
        bsr.w   ui_queue_cmd
        lea     cmd_clear_first(pc), a0
        move.w  #1, (a0)
        bra.s   .map_close

.m_order:
        bsr.w   ui_mouse_hide
        bsr.w   ui_restore_screen
        moveq   #-1, d0
        bsr.w   ui_show_order_builder
        movem.l (sp)+, d0-d7/a0-a4
        rts

.map_close:
        bsr.w   ui_mouse_hide
.map_close_hidden:
        bsr.w   ui_restore_screen
        movem.l (sp)+, d0-d7/a0-a4
        rts

; Helper: poll AES evnt_multi(MU_KEYBD|MU_BUTTON|MU_TIMER, 50ms) -> d0.l
.map_evnt_multi:
        movem.l d1-d7/a0-a5, -(sp)
        pea     map_ev_clicks(pc)
        pea     map_ev_key(pc)
        pea     map_ev_kstate(pc)
        pea     map_ev_btn(pc)
        pea     map_ev_my(pc)
        pea     map_ev_mx(pc)
        clr.l   -(sp)                   ; hicount = 0
        move.l  #50, -(sp)              ; locount = 50ms
        pea     map_ev_msg(pc)
        moveq   #9, d0
.mem_z: clr.l   -(sp)
        dbra    d0, .mem_z
        moveq   #1, d0
        move.l  d0, -(sp)               ; bstate = 1
        move.l  d0, -(sp)               ; bmask = 1
        move.l  d0, -(sp)               ; bclicks = 1
        moveq   #$23, d0
        move.l  d0, -(sp)               ; MU_KEYBD|MU_BUTTON|MU_TIMER
        lea     payload_start(pc), a0
        adda.l  #(ORIG_40E60_OFF-PAYLOAD_OFF), a0
        jsr     (a0)
        lea     $5c(sp), sp
        movem.l (sp)+, d1-d7/a0-a5
        rts

; Helper: XOR 7x7 crosshair at map cell (d5=x 0..79, d6=y 0..129)
.xor_crosshair:
        movem.l d0-d4/a0, -(sp)
        move.w  d6, d2
        add.w   d2, d2
        addi.w  #32, d2                 ; cx
        move.w  d5, d3
        add.w   d3, d3
        addi.w  #20, d3                 ; cy
        ; Horizontal bar: dx = cx-3..cx+3, dy = cy
        moveq   #-3, d4
.xc_h:  move.w  d2, d0
        add.w   d4, d0
        move.w  d3, d1
        bsr.s   .xor_px
        addq.w  #1, d4
        cmpi.w  #3, d4
        ble.s   .xc_h
        ; Vertical bar: dx = cx, dy = cy-3..cy+3 (skip dy==cy)
        moveq   #-3, d4
.xc_v:  tst.w   d4
        beq.s   .xc_vn
        move.w  d2, d0
        move.w  d3, d1
        add.w   d4, d1
        bsr.s   .xor_px
.xc_vn: addq.w  #1, d4
        cmpi.w  #3, d4
        ble.s   .xc_v
        movem.l (sp)+, d0-d4/a0
        rts

.xor_px:
        cmpi.w  #32, d0
        blt.s   .xp_r
        cmpi.w  #291, d0
        bgt.s   .xp_r
        cmpi.w  #20, d1
        blt.s   .xp_r
        cmpi.w  #179, d1
        bgt.s   .xp_r
        movea.l real_scr_base(pc), a0
        mulu.w  #160, d1
        adda.l  d1, a0
        move.w  d0, d1
        lsr.w   #4, d1
        lsl.w   #3, d1
        adda.w  d1, a0
        andi.w  #15, d0
        move.w  #$8000, d1
        lsr.w   d0, d1
        eor.w   d1, (a0)+
        eor.w   d1, (a0)+
        eor.w   d1, (a0)+
        eor.w   d1, (a0)+
.xp_r:  rts

; Helper: plot all generals of side d5 (0=French cyan=6, 1=Allies red=1)
.plot_side_gens:
        movem.l d0-d7/a0-a2, -(sp)
        lea     payload_start(pc), a0
        adda.l  #(DATA_649D0-PAYLOAD_OFF), a0
        move.w  d5, d0
        mulu.w  #$14, d0
        move.l  0(a0, d0.w), d7         ; count
        subq.w  #1, d7
        bmi.s   .psg_done
        lea     payload_start(pc), a1
        adda.l  #(DATA_59BF4-PAYLOAD_OFF), a1
        move.w  d5, d0
        mulu.w  #$4458, d0
        adda.l  d0, a1
        moveq   #9, d4                  ; French = bright cyan (9)
        tst.w   d5
        beq.s   .psg_loop
        moveq   #1, d4                  ; Allies = red (1)
.psg_loop:
        moveq   #0, d1
        move.b  $c(a1), d1              ; area_x (0..15)
        mulu.w  #10, d1                 ; * 5 cells * 2 px
        addi.w  #22, d1
        moveq   #0, d0
        move.b  $d(a1), d0              ; area_y (0..21)
        mulu.w  #12, d0                 ; * 6 cells * 2 px
        addi.w  #34, d0
        moveq   #3, d2
        moveq   #3, d3
        bsr.w   ui_fill_rect
        adda.w  #$144, a1
        dbra    d7, .psg_loop
.psg_done:
        movem.l (sp)+, d0-d7/a0-a2
        rts

; Helper: find nearest place in ZLEX.TAB (classes 23/25) to (d5=x, d6=y) -> a0=name
.find_nearest_place:
        movem.l d0-d4/d7/a1, -(sp)
        move.w  d5, d2
        divu.w  #5, d2                  ; cur area_x (0..15)
        move.w  d6, d3
        divu.w  #6, d3                  ; cur area_y (0..21)
        lea     payload_start(pc), a1
        adda.l  #(DATA_6C28E-PAYLOAD_OFF), a1
        lea     str_hq(pc), a0
        move.w  #999, d4                ; best dist
        move.w  #276, d7
.fnp_l: move.b  $15(a1), d0
        cmpi.b  #23, d0
        beq.s   .fnp_chk
        cmpi.b  #25, d0
        bne.s   .fnp_n
.fnp_chk:
        moveq   #0, d0
        move.b  $17(a1), d0             ; area_x
        sub.w   d2, d0
        bge.s   .dxp
        neg.w   d0
.dxp:   moveq   #0, d1
        move.b  $18(a1), d1             ; area_y
        sub.w   d3, d1
        bge.s   .dyp
        neg.w   d1
.dyp:   add.w   d1, d0
        cmp.w   d4, d0
        bge.s   .fnp_n
        move.w  d0, d4
        lea     1(a1), a0
.fnp_n: adda.w  #$19, a1
        dbra    d7, .fnp_l
        movem.l (sp)+, d0-d4/d7/a1
        rts

; Helper: draw footer at y=183 showing nearest landmark to cursor (d5, d6)
.draw_map_footer:
        movem.l d0-d4/a0-a1, -(sp)
        moveq   #12, d0
        move.w  #182, d1
        move.w  #296, d2
        moveq   #10, d3
        moveq   #15, d4
        bsr.w   ui_fill_rect
        moveq   #16, d0
        move.w  #184, d1
        moveq   #0, d2
        moveq   #-1, d3
        lea     str_map_near(pc), a0
        bsr.w   ui_draw_str
        bsr.w   .find_nearest_place
        moveq   #80, d0
        move.w  #184, d1
        moveq   #9, d2                  ; bright cyan landmark name
        moveq   #-1, d3
        bsr.w   ui_draw_str
        movem.l (sp)+, d0-d4/a0-a1
        rts

; ----------------------------------------------------------------------------
; Hook: 0x0362f6 — record visible unit bounding box in hit_tbl during Pass 2
; ----------------------------------------------------------------------------
hook_362f6:
        move.b  render_phase(pc), d0
        cmpi.b  #2, d0
        bne.w   .h362f6_orig
        move.w  hit_count(pc), d0
        cmpi.w  #128, d0
        bge.w   .h362f6_orig
        movem.l d1-d5/a0-a1, -(sp)
        movea.l 16(a6), a0              ; pts_ptr (4 corner x,y longs)
        move.w  2(a0), d1               ; xmin
        move.w  d1, d2                  ; xmax
        move.w  6(a0), d3               ; ymin
        move.w  d3, d4                  ; ymax
        moveq   #2, d5
.bb_l:  addq.l  #8, a0
        move.w  2(a0), d0
        cmp.w   d1, d0
        bge.s   .bb1
        move.w  d0, d1
.bb1:   cmp.w   d2, d0
        ble.s   .bb2
        move.w  d0, d2
.bb2:   move.w  6(a0), d0
        cmp.w   d3, d0
        bge.s   .bb3
        move.w  d0, d3
.bb3:   cmp.w   d4, d0
        ble.s   .bb4
        move.w  d0, d4
.bb4:   dbra    d5, .bb_l
        ; Convert bottom-up y (d3..d4) to screen y (199-d4 .. 199-d3)
        move.w  #199, d0
        sub.w   d4, d0                  ; scr_y0
        move.w  #199, d5
        sub.w   d3, d5                  ; scr_y1
        subq.w  #4, d1
        addq.w  #4, d2
        subq.w  #6, d0
        addq.w  #4, d5
        lea     hit_count(pc), a1
        move.w  (a1), d3
        addq.w  #1, (a1)
        mulu.w  #12, d3
        lea     hit_tbl(pc), a1
        adda.w  d3, a1
        move.w  d1, (a1)+               ; x0
        move.w  d0, (a1)+               ; y0
        move.w  d2, (a1)+               ; x1
        move.w  d5, (a1)+               ; y1
        move.w  -2(a6), (a1)+           ; unit_id (low word of -4(a6))
        move.b  11(a6), (a1)+           ; cell_x
        move.b  15(a6), (a1)+           ; cell_y
        movem.l (sp)+, d1-d5/a0-a1
.h362f6_orig:
        move.l  12(a6), -(sp)
        move.l  8(a6), -(sp)
        lea     payload_start(pc), a0
        adda.l  #(ORIG_362F6_OFF+8-PAYLOAD_OFF), a0
        jmp     (a0)

; Helper: lookup general name in ZLEX.TAB (side=d0, gen_id=d1) -> a0 (or str_hq)
ui_find_gen_name:
        movem.l d2-d3/a1, -(sp)
        lea     payload_start(pc), a1
        adda.l  #(DATA_6C28E-PAYLOAD_OFF), a1
        lea     str_hq(pc), a0
        move.w  #276, d3
.fgn_l: move.b  $15(a1), d2
        cmpi.b  #2, d2
        bgt.s   .fgn_n
        cmp.b   $16(a1), d0
        bne.s   .fgn_n
        cmp.b   $17(a1), d1
        bne.s   .fgn_n
        lea     1(a1), a0
        bra.s   .fgn_d
.fgn_n: adda.w  #$19, a1
        dbra    d3, .fgn_l
.fgn_d: movem.l (sp)+, d2-d3/a1
        rts

; Helper: check mouse click (-4(a6), -6(a6)) against hit_tbl -> d0=1 if handled
ui_try_click_unit:
        movem.l d1-d6/a0-a2, -(sp)
        move.w  -4(a6), d4              ; mx
        move.w  -6(a6), d5              ; my
        cmpi.w  #170, d5
        bge.s   .tcu_miss
        move.w  hit_count(pc), d6
        subq.w  #1, d6
        bmi.s   .tcu_miss
        lea     hit_tbl(pc), a1
        move.w  d6, d0
        mulu.w  #12, d0
        adda.w  d0, a1
.tcu_l: cmp.w   (a1), d4
        blt.s   .tcu_n
        cmp.w   4(a1), d4
        bgt.s   .tcu_n
        cmp.w   2(a1), d5
        blt.s   .tcu_n
        cmp.w   6(a1), d5
        bgt.s   .tcu_n
        ; Hit! unit_id = 8(a1)
        move.w  8(a1), d1
        bsr.s   ui_show_unit_banner
        moveq   #1, d0
        bra.s   .tcu_ret
.tcu_n: suba.w  #12, a1
        dbra    d6, .tcu_l
.tcu_miss:
        moveq   #0, d0
.tcu_ret:
        movem.l (sp)+, d1-d6/a0-a2
        rts

; Banner for unit_id = d1
ui_show_unit_banner:
        movem.l d0-d5/a0-a2, -(sp)
        bsr.w   ui_save_screen
        moveq   #10, d0
        moveq   #6, d1
        move.w  #300, d2
        moveq   #32, d3
        moveq   #15, d4                 ; black bg
        moveq   #0, d5                  ; white border
        bsr.w   ui_draw_box
        ; Find side (0=French if d1 < 40, else check)
        moveq   #0, d0                  ; try French first
        move.w  8(a1), d1
        bsr.w   ui_find_gen_name
        moveq   #16, d0
        moveq   #11, d1
        moveq   #9, d2                  ; bright cyan name
        moveq   #-1, d3
        bsr.w   ui_draw_str
        moveq   #16, d0
        moveq   #23, d1
        moveq   #0, d2                  ; white actions
        moveq   #-1, d3
        lea     str_banner_act(pc), a0
        bsr.w   ui_draw_str
        movea.l a0, a2                  ; save? no, re-fetch name!
        moveq   #0, d0
        move.w  8(a1), d1
        bsr.w   ui_find_gen_name
        movea.l a0, a2                  ; a2 = commander name
        bsr.w   ui_wait_key
        andi.b  #$df, d0
        cmpi.b  #'I', d0
        beq.s   .ub_ins
        cmpi.b  #'L', d0
        beq.s   .ub_look
        cmpi.b  #'O', d0
        beq.s   .ub_ord
        bsr.w   ui_restore_screen
        movem.l (sp)+, d0-d5/a0-a2
        rts
.ub_ins:
        lea     cmd_inject_buf(pc), a1
.ubi1:  move.b  (a2)+, (a1)+
        bne.s   .ubi1
        move.b  #' ', -1(a1)
        clr.b   (a1)
        lea     cmd_inject_buf(pc), a0
        bsr.w   ui_queue_cmd
        bsr.w   ui_restore_screen
        movem.l (sp)+, d0-d5/a0-a2
        rts
.ub_look:
        bsr.w   ui_can_look_other
        tst.w   d0
        bne.s   .ub_look_ok
        bsr.w   ui_show_look_disabled
        bsr.w   ui_restore_screen
        movem.l (sp)+, d0-d5/a0-a2
        rts
.ub_look_ok:
        lea     cmd_inject_buf(pc), a1
        lea     str_look_from(pc), a0
.ubl1:  move.b  (a0)+, (a1)+
        bne.s   .ubl1
        subq.l  #1, a1
.ubl2:  move.b  (a2)+, (a1)+
        bne.s   .ubl2
        move.b  #13, -1(a1)
        clr.b   (a1)
        lea     cmd_inject_buf(pc), a0
        bsr.w   ui_queue_cmd
        lea     cmd_clear_first(pc), a0
        move.w  #1, (a0)
        bsr.w   ui_restore_screen
        movem.l (sp)+, d0-d5/a0-a2
        rts
.ub_ord:
        bsr.w   ui_restore_screen
        move.w  8(a1), d0
        bsr.w   ui_show_order_builder
        movem.l (sp)+, d0-d5/a0-a2
        rts

; ----------------------------------------------------------------------------
; Overlay 3: F3 — Live Order of Battle Roster
; ----------------------------------------------------------------------------
ui_show_oob:
        movem.l d0-d7/a0-a4, -(sp)
        bsr.w   ui_save_screen
        moveq   #0, d5                  ; side = 0 (French)
        moveq   #0, d6                  ; top index
        moveq   #0, d7                  ; selected index
.oob_redraw:
        moveq   #10, d0
        moveq   #6, d1
        move.w  #300, d2
        move.w  #186, d3
        moveq   #15, d4
        move.l  d5, -(sp)
        moveq   #0, d5
        bsr.w   ui_draw_box
        move.l  (sp)+, d5

        moveq   #16, d0
        moveq   #10, d1
        moveq   #13, d2                 ; bright yellow title
        moveq   #-1, d3
        lea     str_oob_fr(pc), a0
        tst.w   d5
        beq.s   .oob_hdr
        lea     str_oob_al(pc), a0
.oob_hdr:
        bsr.w   ui_draw_str

        ; Get count for side d5
        lea     payload_start(pc), a0
        adda.l  #(DATA_649D0-PAYLOAD_OFF), a0
        move.w  d5, d0
        mulu.w  #$14, d0
        move.l  0(a0, d0.w), d4         ; total count
        ; Draw up to 14 rows starting at d6
        moveq   #0, d3                  ; row = 0..13
.oob_row:
        move.w  d6, d1
        add.w   d3, d1                  ; gen_idx = top + row
        cmp.w   d4, d1
        bge.w   .oob_ftr
        move.w  d3, d0
        mulu.w  #11, d0
        addi.w  #24, d0                 ; y = 24 + row*11
        movem.l d3-d4, -(sp)
        move.w  d0, d4                  ; y
        ; Cursor '>' if gen_idx == selected
        cmp.w   d7, d1
        bne.s   .oob_nsel
        moveq   #16, d0
        move.w  d4, d1
        moveq   #13, d2
        moveq   #-1, d3
        lea     str_gt(pc), a0
        bsr.w   ui_draw_str
        move.w  d6, d1
        add.w   2(sp), d1               ; restore gen_idx
.oob_nsel:
        move.w  d5, d0                  ; side
        bsr.w   ui_find_gen_name        ; a0 -> name
        moveq   #24, d0
        move.w  d4, d1
        moveq   #0, d2
        moveq   #-1, d3
        bsr.w   ui_draw_str

        ; Read rank/arm/area from DATA_59BF4
        lea     payload_start(pc), a2
        adda.l  #(DATA_59BF4-PAYLOAD_OFF), a2
        move.w  d5, d0
        mulu.w  #$4458, d0
        adda.l  d0, a2
        move.w  d6, d0
        add.w   2(sp), d0               ; gen_idx
        mulu.w  #$144, d0
        adda.l  d0, a2
        ; Arm string
        lea     str_inf(pc), a0
        cmpi.b  #2, $b(a2)
        beq.s   .arm_c
        cmpi.b  #3, $b(a2)
        beq.s   .arm_a
        bra.s   .arm_d
.arm_c: lea     str_cav(pc), a0
        bra.s   .arm_d
.arm_a: lea     str_art(pc), a0
.arm_d: move.w  #150, d0
        move.w  d4, d1
        moveq   #2, d2                  ; green arm tag
        moveq   #-1, d3
        bsr.w   ui_draw_str

        ; Rank string
        lea     str_div(pc), a0
        tst.b   $a(a2)
        beq.s   .rk_hq
        cmpi.b  #1, $a(a2)
        beq.s   .rk_cp
        bra.s   .rk_d
.rk_hq: lea     str_hq(pc), a0
        bra.s   .rk_d
.rk_cp: lea     str_corps(pc), a0
.rk_d:  move.w  #185, d0
        move.w  d4, d1
        moveq   #0, d2
        moveq   #-1, d3
        bsr.w   ui_draw_str

        movem.l (sp)+, d3-d4
        addq.w  #1, d3
        cmpi.w  #14, d3
        blt.w   .oob_row

.oob_ftr:
        moveq   #16, d0
        move.w  #180, d1
        moveq   #9, d2
        moveq   #-1, d3
        lea     str_oob_ftr(pc), a0
        bsr.w   ui_draw_str

.oob_key:
        bsr.w   ui_wait_key
        move.l  d0, d1
        swap    d1
        cmpi.b  #$1b, d0                ; ASCII Esc
        beq.w   .oob_close
        cmpi.b  #$01, d1                ; Esc
        beq.w   .oob_close
        cmpi.b  #$3d, d1                ; F3
        beq.w   .oob_close
        cmpi.b  #$48, d1                ; Up
        beq.s   .oob_up
        cmpi.b  #$50, d1                ; Down
        beq.s   .oob_dn
        cmpi.b  #$0d, d0                ; Return ASCII
        beq.w   .oob_ord
        cmpi.b  #$1c, d1                ; Return scan
        beq.w   .oob_ord
        andi.b  #$df, d0
        cmpi.b  #'S', d0
        beq.s   .oob_side
        cmpi.b  #'I', d0
        beq.s   .oob_ins
        cmpi.b  #'L', d0
        beq.s   .oob_look
        cmpi.b  #'O', d0
        beq.w   .oob_ord
        bra.s   .oob_key

.oob_up:
        tst.w   d7
        beq.s   .oob_key
        subq.w  #1, d7
        cmp.w   d6, d7
        bge.w   .oob_redraw
        move.w  d7, d6
        bra.w   .oob_redraw
.oob_dn:
        move.w  d7, d0
        addq.w  #1, d0
        cmp.w   d4, d0
        bge.s   .oob_key
        move.w  d0, d7
        move.w  d6, d0
        addi.w  #13, d0
        cmp.w   d0, d7
        ble.w   .oob_redraw
        addq.w  #1, d6
        bra.w   .oob_redraw
.oob_side:
        eor.w   #1, d5
        moveq   #0, d6
        moveq   #0, d7
        bra.w   .oob_redraw
.oob_ins:
        move.w  d5, d0
        move.w  d7, d1
        bsr.w   ui_find_gen_name
        lea     cmd_inject_buf(pc), a1
.oi1:   move.b  (a0)+, (a1)+
        bne.s   .oi1
        move.b  #' ', -1(a1)
        clr.b   (a1)
        lea     cmd_inject_buf(pc), a0
        bsr.w   ui_queue_cmd
        bra.s   .oob_close
.oob_look:
        bsr.w   ui_can_look_other
        tst.w   d0
        bne.s   .oob_look_ok
        bsr.w   ui_show_look_disabled
        bra.s   .oob_close
.oob_look_ok:
        move.w  d5, d0
        move.w  d7, d1
        bsr.w   ui_find_gen_name
        lea     cmd_inject_buf(pc), a1
        lea     str_look_from(pc), a2
.ol1:   move.b  (a2)+, (a1)+
        bne.s   .ol1
        subq.l  #1, a1
.ol2:   move.b  (a0)+, (a1)+
        bne.s   .ol2
        move.b  #13, -1(a1)
        clr.b   (a1)
        lea     cmd_inject_buf(pc), a0
        bsr.w   ui_queue_cmd
        lea     cmd_clear_first(pc), a0
        move.w  #1, (a0)
        bra.s   .oob_close
.oob_ord:
        bsr.w   ui_restore_screen
        move.w  d7, d0
        bsr.w   ui_show_order_builder
        movem.l (sp)+, d0-d7/a0-a4
        rts
.oob_close:
        bsr.w   ui_restore_screen
        movem.l (sp)+, d0-d7/a0-a4
        rts

; ----------------------------------------------------------------------------
; Overlay 4: F4 — Guided Order Builder (d0 = preselected gen_id or -1)
; ----------------------------------------------------------------------------
ui_show_order_builder:
        movem.l d0-d7/a0-a4, -(sp)
        bsr.w   ui_save_screen
        ; Build place_idx_tbl from ZLEX.TAB (classes 23 & 25)
        lea     payload_start(pc), a1
        adda.l  #(DATA_6C28E-PAYLOAD_OFF), a1
        lea     place_idx_tbl(pc), a2
        moveq   #0, d2                  ; place_count
        moveq   #0, d3                  ; zlex idx
.ob_pl: move.b  $15(a1), d1
        cmpi.b  #23, d1
        beq.s   .ob_padd
        cmpi.b  #25, d1
        bne.s   .ob_pnxt
.ob_padd:
        cmpi.w  #64, d2
        bge.s   .ob_pnxt
        move.w  d3, (a2)+
        addq.w  #1, d2
.ob_pnxt:
        adda.w  #$19, a1
        addq.w  #1, d3
        cmpi.w  #277, d3
        blt.s   .ob_pl
        lea     place_count(pc), a2
        move.w  d2, (a2)

        ; State: ob_step (0=cmdr, 1=act, 2=target, 3=confirm)
        ; d4 = sel_gen, d5 = sel_act, d6 = sel_place, d7 = step
        move.w  d0, d4
        moveq   #0, d5
        moveq   #0, d6
        moveq   #0, d7
        tst.w   d4
        bge.s   .ob_pre_gen
        moveq   #0, d4
        bra.s   .ob_redraw
.ob_pre_gen:
        moveq   #1, d7                  ; jump straight to Action if preselected

.ob_redraw:
        moveq   #10, d0
        moveq   #6, d1
        move.w  #300, d2
        move.w  #186, d3
        move.l  d4, -(sp)
        move.l  d5, -(sp)
        moveq   #15, d4
        moveq   #0, d5
        bsr.w   ui_draw_box
        move.l  (sp)+, d5
        move.l  (sp)+, d4

        moveq   #16, d0
        moveq   #10, d1
        moveq   #13, d2
        moveq   #-1, d3
        lea     str_ob_title(pc), a0
        bsr.w   ui_draw_str

        ; Dispatch draw by step d7
        tst.w   d7
        beq.s   .ob_draw_gen
        cmpi.w  #1, d7
        beq.w   .ob_draw_act
        cmpi.w  #2, d7
        beq.w   .ob_draw_tgt
        bra.w   .ob_draw_conf

.ob_draw_gen:
        moveq   #16, d0
        moveq   #22, d1
        moveq   #2, d2
        moveq   #-1, d3
        lea     str_ob_s0(pc), a0
        bsr.w   ui_draw_str
        lea     payload_start(pc), a0
        adda.l  #(DATA_649D0-PAYLOAD_OFF), a0
        move.l  (a0), d3                ; French general count
        ; Window start = max(0, d4 - 6)
        move.w  d4, d2
        subq.w  #6, d2
        bge.s   .ob_gw_ok
        moveq   #0, d2
.ob_gw_ok:
        moveq   #0, d1                  ; row 0..12
.ob_gl: move.w  d2, d0
        add.w   d1, d0
        cmp.w   d3, d0
        bge.w   .ob_ftr
        movem.l d1-d3, -(sp)
        move.w  d1, d2
        mulu.w  #11, d2
        addi.w  #36, d2                 ; y
        cmp.w   d4, d0
        bne.s   .ob_gns
        movem.l d0/d2, -(sp)
        moveq   #16, d0
        move.w  d2, d1
        moveq   #13, d2
        moveq   #-1, d3
        lea     str_gt(pc), a0
        bsr.w   ui_draw_str
        movem.l (sp)+, d0/d2
.ob_gns:
        move.w  d0, d1
        moveq   #0, d0
        bsr.w   ui_find_gen_name        ; a0 -> name
        moveq   #24, d0
        move.w  d2, d1
        moveq   #0, d2
        moveq   #-1, d3
        bsr.w   ui_draw_str
        movem.l (sp)+, d1-d3
        addq.w  #1, d1
        cmpi.w  #13, d1
        blt.s   .ob_gl
        bra.w   .ob_ftr

.ob_draw_act:
        moveq   #16, d0
        moveq   #22, d1
        moveq   #2, d2
        moveq   #-1, d3
        lea     str_ob_s1(pc), a0
        bsr.w   ui_draw_str
        moveq   #0, d1                  ; 0..9
        lea     ob_act_labels(pc), a1
.ob_al: move.w  (a1)+, d0
        beq.w   .ob_ftr
        movem.l d1/a1, -(sp)
        move.w  d1, d2
        mulu.w  #12, d2
        addi.w  #36, d2
        cmp.w   d5, d1
        bne.s   .ob_ans
        movem.l d0/d2, -(sp)
        moveq   #16, d0
        move.w  d2, d1
        moveq   #13, d2
        moveq   #-1, d3
        lea     str_gt(pc), a0
        bsr.w   ui_draw_str
        movem.l (sp)+, d0/d2
.ob_ans:
        lea     payload_start(pc), a0
        adda.w  d0, a0
        moveq   #24, d0
        move.w  d2, d1
        moveq   #0, d2
        moveq   #-1, d3
        bsr.w   ui_draw_str
        movem.l (sp)+, d1/a1
        addq.w  #1, d1
        bra.s   .ob_al

.ob_draw_tgt:
        moveq   #16, d0
        moveq   #22, d1
        moveq   #2, d2
        moveq   #-1, d3
        lea     str_ob_s2(pc), a0
        bsr.w   ui_draw_str
        move.w  place_count(pc), d3
        move.w  d6, d2
        subq.w  #6, d2
        bge.s   .ob_tw_ok
        moveq   #0, d2
.ob_tw_ok:
        moveq   #0, d1                  ; row 0..12
.ob_tl: move.w  d2, d0
        add.w   d1, d0
        cmp.w   d3, d0
        bge.w   .ob_ftr
        movem.l d1-d3, -(sp)
        move.w  d1, d2
        mulu.w  #11, d2
        addi.w  #36, d2                 ; y
        cmp.w   d6, d0
        bne.s   .ob_tns
        movem.l d0/d2, -(sp)
        moveq   #16, d0
        move.w  d2, d1
        moveq   #13, d2
        moveq   #-1, d3
        lea     str_gt(pc), a0
        bsr.w   ui_draw_str
        movem.l (sp)+, d0/d2
.ob_tns:
        lea     place_idx_tbl(pc), a0
        add.w   d0, d0
        move.w  0(a0, d0.w), d0         ; zlex index
        mulu.w  #$19, d0
        lea     payload_start(pc), a0
        adda.l  #(DATA_6C28E-PAYLOAD_OFF), a0
        adda.l  d0, a0
        addq.l  #1, a0                  ; name
        moveq   #24, d0
        move.w  d2, d1
        moveq   #0, d2
        moveq   #-1, d3
        bsr.w   ui_draw_str
        movem.l (sp)+, d1-d3
        addq.w  #1, d1
        cmpi.w  #13, d1
        blt.s   .ob_tl
        bra.s   .ob_ftr

.ob_draw_conf:
        moveq   #16, d0
        moveq   #22, d1
        moveq   #2, d2
        moveq   #-1, d3
        lea     str_ob_s3(pc), a0
        bsr.w   ui_draw_str
        bsr.w   .ob_build_cmd           ; builds cmd_inject_buf (without CR)
        moveq   #16, d0
        moveq   #52, d1
        moveq   #0, d2
        moveq   #-1, d3
        lea     cmd_inject_buf(pc), a0
        bsr.w   ui_draw_str

.ob_ftr:
        moveq   #16, d0
        move.w  #180, d1
        moveq   #9, d2
        moveq   #-1, d3
        lea     str_ob_ftr(pc), a0
        bsr.w   ui_draw_str

.ob_key:
        bsr.w   ui_wait_key
        move.l  d0, d1
        swap    d1
        cmpi.b  #$1b, d0                ; ASCII Esc
        beq.w   .ob_back
        cmpi.b  #$01, d1                ; Esc
        beq.w   .ob_back
        cmpi.b  #$3e, d1                ; F4
        beq.w   .ob_cancel
        cmpi.b  #$48, d1                ; Up
        beq.s   .ob_up
        cmpi.b  #$50, d1                ; Down
        beq.s   .ob_dn
        cmpi.b  #13, d0                 ; Return
        beq.w   .ob_next
        bra.s   .ob_key

.ob_up:
        tst.w   d7
        beq.s   .u0
        cmpi.w  #1, d7
        beq.s   .u1
        cmpi.w  #2, d7
        beq.s   .u2
        bra.s   .ob_key
.u0:    tst.w   d4
        beq.s   .ob_key
        subq.w  #1, d4
        bra.w   .ob_redraw
.u1:    tst.w   d5
        beq.s   .ob_key
        subq.w  #1, d5
        bra.w   .ob_redraw
.u2:    tst.w   d6
        beq.s   .ob_key
        subq.w  #1, d6
        bra.w   .ob_redraw

.ob_dn:
        tst.w   d7
        beq.s   .d0
        cmpi.w  #1, d7
        beq.s   .d1
        cmpi.w  #2, d7
        beq.s   .d2
        bra.s   .ob_key
.d0:    lea     payload_start(pc), a0
        adda.l  #(DATA_649D0-PAYLOAD_OFF), a0
        move.l  (a0), d0
        subq.w  #1, d0
        cmp.w   d0, d4
        bge.w   .ob_key
        addq.w  #1, d4
        bra.w   .ob_redraw
.d1:    cmpi.w  #9, d5
        bge.w   .ob_key
        addq.w  #1, d5
        bra.w   .ob_redraw
.d2:    move.w  place_count(pc), d0
        subq.w  #1, d0
        cmp.w   d0, d6
        bge.w   .ob_key
        addq.w  #1, d6
        bra.w   .ob_redraw

.ob_back:
        tst.w   d7
        beq.w   .ob_cancel
        cmpi.w  #3, d7
        bne.s   .ob_b1
        ; Skip step 2 back if action doesn't take target (6,7,8)
        cmpi.w  #6, d5
        blt.s   .ob_b1
        cmpi.w  #8, d5
        bgt.s   .ob_b1
        moveq   #1, d7
        bra.w   .ob_redraw
.ob_b1: subq.w  #1, d7
        bra.w   .ob_redraw

.ob_next:
        cmpi.w  #3, d7
        beq.s   .ob_send
        cmpi.w  #1, d7
        bne.s   .ob_n1
        cmpi.w  #6, d5
        blt.s   .ob_n1
        cmpi.w  #8, d5
        bgt.s   .ob_n1
        moveq   #3, d7
        bra.w   .ob_redraw
.ob_n1: addq.w  #1, d7
        bra.w   .ob_redraw

.ob_send:
        cmpi.w  #9, d5                  ; LOOK FROM?
        bne.s   .obs_go
        bsr.w   ui_can_look_other
        tst.w   d0
        bne.s   .obs_go
        bsr.w   ui_show_look_disabled
        bra.s   .ob_cancel
.obs_go:
        bsr.s   .ob_build_cmd
        ; Replace trailing '.' with CR so Austerlitz submits cleanly once
        lea     cmd_inject_buf(pc), a0
        moveq   #0, d0
.obs1:  tst.b   (a0)+
        beq.s   .obs2
        addq.w  #1, d0
        bra.s   .obs1
.obs2:  tst.w   d0
        beq.s   .ob_cancel
        move.b  #13, -2(a0)             ; overwrite '.' with CR (keep length d0)
        clr.b   -1(a0)
        lea     cmd_inject_len(pc), a0
        move.w  d0, (a0)
        lea     cmd_inject_pos(pc), a0
        clr.w   (a0)
        lea     cmd_clear_first(pc), a0
        move.w  #1, (a0)

.ob_cancel:
        bsr.w   ui_restore_screen
        movem.l (sp)+, d0-d7/a0-a4
        rts

; Build synthesized English command into cmd_inject_buf (null-terminated, no CR)
.ob_build_cmd:
        movem.l d0-d1/a0-a2, -(sp)
        lea     cmd_inject_buf(pc), a1
        cmpi.w  #9, d5                  ; LOOK FROM?
        beq.s   .obc_look
        moveq   #0, d0
        move.w  d4, d1
        bsr.w   ui_find_gen_name        ; a0 -> commander
.obc1:  move.b  (a0)+, (a1)+
        bne.s   .obc1
        move.b  #' ', -1(a1)
        move.w  d5, d0
        add.w   d0, d0
        lea     ob_act_verbs(pc), a2
        move.w  0(a2, d0.w), d0
        lea     payload_start(pc), a0
        adda.w  d0, a0
.obc2:  move.b  (a0)+, (a1)+
        bne.s   .obc2
        subq.l  #1, a1
        cmpi.w  #6, d5
        blt.s   .obc_tgt
        cmpi.w  #8, d5
        ble.s   .obc_dot
.obc_tgt:
        move.b  #' ', (a1)+
        lea     place_idx_tbl(pc), a0
        move.w  d6, d0
        add.w   d0, d0
        move.w  0(a0, d0.w), d0
        mulu.w  #$19, d0
        lea     payload_start(pc), a0
        adda.l  #(DATA_6C28E-PAYLOAD_OFF), a0
        adda.l  d0, a0
        addq.l  #1, a0
.obc3:  move.b  (a0)+, (a1)+
        bne.s   .obc3
        subq.l  #1, a1
.obc_dot:
        move.b  #'.', (a1)+
        clr.b   (a1)
        movem.l (sp)+, d0-d1/a0-a2
        rts

.obc_look:
        lea     str_look_from(pc), a0
.obcl1: move.b  (a0)+, (a1)+
        bne.s   .obcl1
        subq.l  #1, a1
        bra.s   .obc_tgt+2              ; skip extra space (str_look_from ends with ' ')

; ----------------------------------------------------------------------------
; UI Strings & Data Tables
; ----------------------------------------------------------------------------
str_hintbar:    dc.b    "F1:Help  F2:Map  F3:OOB  F4:Order  F5/F6:Turn  Click:ID",0
str_look_from:  dc.b    "LOOK E FROM ",0
str_hq:         dc.b    "HQ",0
str_map_title:  dc.b    "2D MAP  (Point/Click or L:Look  O:Order  Esc:Close)",0
str_map_near:   dc.b    "NEAREST:",0
str_banner_act: dc.b    "[I] Insert   [L] Look From   [O] Order   [Esc] Close",0
str_oob_fr:     dc.b    "ORDER OF BATTLE - FRENCH ARMY",0
str_oob_al:     dc.b    "ORDER OF BATTLE - ALLIED ARMY",0
str_oob_ftr:    dc.b    "Up/Dn:Sel  S:Side  I:Ins  L:Look  O/Ret:Order  Esc:Cls",0
str_gt:         dc.b    ">",0
str_inf:        dc.b    "INF",0
str_cav:        dc.b    "CAV",0
str_art:        dc.b    "ART",0
str_corps:      dc.b    "CORPS",0
str_div:        dc.b    "DIV",0
str_ob_title:   dc.b    "GUIDED ORDER BUILDER",0
str_ob_s0:      dc.b    "STEP 1: SELECT COMMANDER",0
str_ob_s1:      dc.b    "STEP 2: SELECT ACTION",0
str_ob_s2:      dc.b    "STEP 3: SELECT TARGET LANDMARK",0
str_ob_s3:      dc.b    "STEP 4: CONFIRM ORDER",0
str_ob_ftr:     dc.b    "Up/Dn:Select   Return:Next/Send   Esc:Back/Cancel",0
str_act_0:      dc.b    "attack",0
str_act_1:      dc.b    "defend",0
str_act_2:      dc.b    "move to",0
str_act_3:      dc.b    "shell",0
str_act_4:      dc.b    "support",0
str_act_5:      dc.b    "retreat to",0
str_act_6:      dc.b    "go into reserve",0
str_act_7:      dc.b    "change strategy to attack",0
str_act_8:      dc.b    "change strategy to defend",0
str_act_9:      dc.b    "LOOK FROM",0
                even
ob_act_labels:
        dc.w    str_act_0-payload_start, str_act_1-payload_start
        dc.w    str_act_2-payload_start, str_act_3-payload_start
        dc.w    str_act_4-payload_start, str_act_5-payload_start
        dc.w    str_act_6-payload_start, str_act_7-payload_start
        dc.w    str_act_8-payload_start, str_act_9-payload_start
        dc.w    0
ob_act_verbs:
        dc.w    str_act_0-payload_start, str_act_1-payload_start
        dc.w    str_act_2-payload_start, str_act_3-payload_start
        dc.w    str_act_4-payload_start, str_act_5-payload_start
        dc.w    str_act_6-payload_start, str_act_7-payload_start
        dc.w    str_act_8-payload_start, str_act_9-payload_start
str_help_0:     dc.b    "AUSTERLITZ COMMAND & HOTKEY REFERENCE",0
str_help_1:     dc.b    "HOTKEYS:  F1:Help  F2/Tab:2D Map  F3:OOB  F4:Order",0
str_help_2:     dc.b    "          F5/F6:Rotate View       Click:Identify Unit",0
str_help_3:     dc.b    "ORDER VERBS: ATTACK, DEFEND, MOVE, SHELL, SUPPORT,",0
str_help_4:     dc.b    "             RETREAT, RESERVE, STOP, CHANGE STRATEGY",0
str_help_5:     dc.b    "EXAMPLES:",0
str_help_6:     dc.b    "  Soult attack Pratzeberg.",0
str_help_7:     dc.b    "  Lannes order your artillery to defend the Santon.",0
str_help_8:     dc.b    "  Davout at 9 am move to Sokolnitz for 2 hours.",0
str_help_9:     dc.b    "QUERIES:  LOOK <N/E/S/W> [FROM <place/gen>]",0
str_help_10:    dc.b    "          WHERE <gen> | WHO | REPORTS | POINTS",0
str_help_11:    dc.b    "SYSTEM:   PAUSE (C to resume) | SAVE | QUIT",0
str_help_12:    dc.b    "             [Press any key to close]",0
str_lookdis_0:  dc.b    "LOOK FROM DISABLED",0
str_lookdis_1:  dc.b    "You chose 'N' to seeing the battlefield",0
str_lookdis_2:  dc.b    "other than through your own eyes at setup.",0
str_lookdis_3:  dc.b    "Use F5/F6 to rotate your HQ view, or pick",0
str_lookdis_4:  dc.b    "'Y' at setup to enable remote LOOK FROM.",0
str_lookdis_5:  dc.b    "         [Press any key to continue]",0
                even

help_lines:
        dc.w    str_help_1-payload_start
        dc.w    str_help_2-payload_start
        dc.w    str_help_3-payload_start
        dc.w    str_help_4-payload_start
        dc.w    str_help_5-payload_start
        dc.w    str_help_6-payload_start
        dc.w    str_help_7-payload_start
        dc.w    str_help_8-payload_start
        dc.w    str_help_9-payload_start
        dc.w    str_help_10-payload_start
        dc.w    str_help_11-payload_start
        dc.w    str_help_12-payload_start
        dc.w    0

cmd_clear_first: dc.w   0
cmd_inject_len: dc.w    0
cmd_inject_pos: dc.w    0
cmd_inject_buf: ds.b    80
hit_count:      dc.w    0
hit_tbl:        ds.b    1536            ; 128 * 12 bytes
place_count:    dc.w    0
place_idx_tbl:  ds.w    64
map_ev_msg:     ds.b    16
map_ev_mx:      dc.w    0
map_ev_my:      dc.w    0
map_ev_btn:     dc.w    0
map_ev_kstate:  dc.w    0
map_ev_key:     dc.w    0
map_ev_clicks:  dc.w    0
map_last_mx:    dc.w    -1
map_last_my:    dc.w    -1
                even

; 4x6 bitmap font for ASCII $20..$7E (6 bytes/char, upper nibble = 4 pixels)
font_4x6:
        dc.b    $00,$00,$00,$00,$00,$00 ; ' '
        dc.b    $40,$40,$40,$00,$40,$00 ; '!'
        dc.b    $a0,$a0,$00,$00,$00,$00 ; '"'
        dc.b    $a0,$f0,$a0,$f0,$a0,$00 ; '#'
        dc.b    $60,$c0,$60,$30,$e0,$00 ; '$'
        dc.b    $90,$20,$40,$90,$00,$00 ; '%'
        dc.b    $60,$90,$60,$90,$60,$00 ; '&'
        dc.b    $40,$40,$00,$00,$00,$00 ; '''
        dc.b    $20,$40,$40,$40,$20,$00 ; '('
        dc.b    $40,$20,$20,$20,$40,$00 ; ')'
        dc.b    $90,$60,$f0,$60,$90,$00 ; '*'
        dc.b    $00,$40,$e0,$40,$00,$00 ; '+'
        dc.b    $00,$00,$00,$40,$80,$00 ; ','
        dc.b    $00,$00,$e0,$00,$00,$00 ; '-'
        dc.b    $00,$00,$00,$00,$40,$00 ; '.'
        dc.b    $10,$20,$40,$80,$00,$00 ; '/'
        dc.b    $60,$90,$90,$90,$60,$00 ; '0'
        dc.b    $40,$c0,$40,$40,$e0,$00 ; '1'
        dc.b    $e0,$10,$60,$80,$f0,$00 ; '2'
        dc.b    $e0,$10,$60,$10,$e0,$00 ; '3'
        dc.b    $90,$90,$f0,$10,$10,$00 ; '4'
        dc.b    $f0,$80,$e0,$10,$e0,$00 ; '5'
        dc.b    $60,$80,$e0,$90,$60,$00 ; '6'
        dc.b    $f0,$10,$20,$40,$40,$00 ; '7'
        dc.b    $60,$90,$60,$90,$60,$00 ; '8'
        dc.b    $60,$90,$70,$10,$60,$00 ; '9'
        dc.b    $00,$40,$00,$40,$00,$00 ; ':'
        dc.b    $00,$40,$00,$40,$80,$00 ; ';'
        dc.b    $20,$40,$80,$40,$20,$00 ; '<'
        dc.b    $00,$e0,$00,$e0,$00,$00 ; '='
        dc.b    $80,$40,$20,$40,$80,$00 ; '>'
        dc.b    $60,$90,$20,$00,$20,$00 ; '?'
        dc.b    $60,$90,$b0,$80,$60,$00 ; '@'
        dc.b    $60,$90,$f0,$90,$90,$00 ; 'A'
        dc.b    $e0,$90,$e0,$90,$e0,$00 ; 'B'
        dc.b    $70,$80,$80,$80,$70,$00 ; 'C'
        dc.b    $e0,$90,$90,$90,$e0,$00 ; 'D'
        dc.b    $f0,$80,$e0,$80,$f0,$00 ; 'E'
        dc.b    $f0,$80,$e0,$80,$80,$00 ; 'F'
        dc.b    $70,$80,$b0,$90,$70,$00 ; 'G'
        dc.b    $90,$90,$f0,$90,$90,$00 ; 'H'
        dc.b    $e0,$40,$40,$40,$e0,$00 ; 'I'
        dc.b    $10,$10,$10,$90,$60,$00 ; 'J'
        dc.b    $90,$a0,$c0,$a0,$90,$00 ; 'K'
        dc.b    $80,$80,$80,$80,$f0,$00 ; 'L'
        dc.b    $90,$f0,$90,$90,$90,$00 ; 'M'
        dc.b    $90,$d0,$b0,$90,$90,$00 ; 'N'
        dc.b    $60,$90,$90,$90,$60,$00 ; 'O'
        dc.b    $e0,$90,$e0,$80,$80,$00 ; 'P'
        dc.b    $60,$90,$90,$a0,$50,$00 ; 'Q'
        dc.b    $e0,$90,$e0,$a0,$90,$00 ; 'R'
        dc.b    $70,$80,$60,$10,$e0,$00 ; 'S'
        dc.b    $e0,$40,$40,$40,$40,$00 ; 'T'
        dc.b    $90,$90,$90,$90,$60,$00 ; 'U'
        dc.b    $90,$90,$90,$60,$60,$00 ; 'V'
        dc.b    $90,$90,$90,$f0,$90,$00 ; 'W'
        dc.b    $90,$90,$60,$90,$90,$00 ; 'X'
        dc.b    $90,$90,$60,$40,$40,$00 ; 'Y'
        dc.b    $f0,$20,$40,$80,$f0,$00 ; 'Z'
        dc.b    $60,$40,$40,$40,$60,$00 ; '['
        dc.b    $80,$40,$20,$10,$00,$00 ; '\'
        dc.b    $60,$20,$20,$20,$60,$00 ; ']'
        dc.b    $40,$a0,$00,$00,$00,$00 ; '^'
        dc.b    $00,$00,$00,$00,$f0,$00 ; '_'
        dc.b    $40,$20,$00,$00,$00,$00 ; '`'
        dc.b    $00,$60,$90,$70,$90,$00 ; 'a'
        dc.b    $80,$e0,$90,$90,$e0,$00 ; 'b'
        dc.b    $00,$70,$80,$80,$70,$00 ; 'c'
        dc.b    $10,$70,$90,$90,$70,$00 ; 'd'
        dc.b    $00,$60,$f0,$80,$70,$00 ; 'e'
        dc.b    $30,$40,$e0,$40,$40,$00 ; 'f'
        dc.b    $00,$70,$90,$70,$10,$60 ; 'g'
        dc.b    $80,$e0,$90,$90,$90,$00 ; 'h'
        dc.b    $40,$00,$40,$40,$40,$00 ; 'i'
        dc.b    $20,$00,$20,$20,$40,$00 ; 'j'
        dc.b    $80,$90,$a0,$c0,$90,$00 ; 'k'
        dc.b    $40,$40,$40,$40,$60,$00 ; 'l'
        dc.b    $00,$f0,$90,$90,$90,$00 ; 'm'
        dc.b    $00,$e0,$90,$90,$90,$00 ; 'n'
        dc.b    $00,$60,$90,$90,$60,$00 ; 'o'
        dc.b    $00,$e0,$90,$e0,$80,$00 ; 'p'
        dc.b    $00,$70,$90,$70,$10,$00 ; 'q'
        dc.b    $00,$60,$80,$80,$80,$00 ; 'r'
        dc.b    $00,$70,$c0,$30,$e0,$00 ; 's'
        dc.b    $40,$e0,$40,$40,$30,$00 ; 't'
        dc.b    $00,$90,$90,$90,$70,$00 ; 'u'
        dc.b    $00,$90,$90,$60,$60,$00 ; 'v'
        dc.b    $00,$90,$90,$f0,$90,$00 ; 'w'
        dc.b    $00,$90,$60,$60,$90,$00 ; 'x'
        dc.b    $00,$90,$90,$70,$10,$60 ; 'y'
        dc.b    $00,$f0,$20,$40,$f0,$00 ; 'z'
        dc.b    $30,$40,$80,$40,$30,$00 ; '{'
        dc.b    $40,$40,$40,$40,$40,$00 ; '|'
        dc.b    $c0,$20,$10,$20,$c0,$00 ; '}'
        dc.b    $50,$a0,$00,$00,$00,$00 ; '~'
        even
