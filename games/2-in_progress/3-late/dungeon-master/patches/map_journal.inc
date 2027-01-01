; Copied out of the install tail before clearing the exploration bitmaps.
; Internal branches and strings are PC relative. All external addresses
; are absolute. The scroll strip is idle until the journal closes.
JR_BASE equ $b1400
nt_mode equ ROW_STRIP+144
nt_dest equ ROW_STRIP+146
nt_buf  equ ROW_STRIP+150
jr_query equ ROW_STRIP
jr_len   equ ROW_STRIP+12
jr_skip  equ ROW_STRIP+14
jr_sel   equ ROW_STRIP+16
jr_count equ ROW_STRIP+18
jr_rows  equ ROW_STRIP+20
jr_text  equ ROW_STRIP+40

jr_image:
jr_open:
        clr.w   nt_mode
        st      jr_on
        clr.w   drag_active
        clr.w   jr_len
        clr.b   jr_query
        bra     jr_reset
jr_mouse:
        not.w   d7
        and.w   d6,d7
        beq.w   .move
        tst.w   nt_mode
        beq.s   .browse
        btst    #0,d7
        bne.w   nt_cancel
        cmpi.w  #188,d5
        bhs.w   nt_apply
        clr.w   nt_mode
        cmpi.w  #96,d5
        blo.w   nt_toggle
        move.w  #1,nt_mode
        bra.w   nt_toggle
.browse:
        btst    #0,d7
        bne.w   jr_close
        cmpi.w  #188,d5
        bhs.w   jr_close
        cmpi.w  #24,d5
        bhs.s   .row
        cmpi.w  #64,d4
        blo.w   jr_prev
        cmpi.w  #256,d4
        bhs.w   jr_next
        rts
.row:   cmpi.w  #32,d4
        blo.s   .out
        cmpi.w  #288,d4
        bhs.s   .out
        subi.w  #24,d5
        lsr.w   #4,d5
        cmpi.w  #8,d5
        bhs.s   .out
        cmp.w   jr_count,d5
        bhs.s   .out
        move.w  d5,jr_sel
        cmpi.w  #194,d4
        bhs.w   nt_open
        bra     jr_jump
.move:  move.w  d4,d0
        swap    d0
        move.w  d5,d0
        cmp.l   prev_mouse_xy,d0
        beq.s   .out
        jsr     (cursor_restore).l
        jmp     (cursor_draw).l
.out:   rts

jr_key:
        tst.w   nt_mode
        bne.w   nt_key
        cmpi.b  #15,d5
        beq.w   nt_open
        cmpi.b  #1,d5
        beq.w   jr_close
        cmpi.b  #28,d5
        beq.w   jr_jump
        cmpi.b  #75,d5
        beq.w   jr_prev
        cmpi.b  #77,d5
        beq.w   jr_next
        cmpi.b  #72,d5
        beq.s   .up
        cmpi.b  #80,d5
        beq.s   .down
        move.w  jr_len,d0
        lea     jr_query,a0
        cmpi.b  #14,d5
        bne.s   .add
        tst.w   d0
        beq.s   .out
        subq.w  #1,d0
        bra.s   .finish
.add:   cmpi.w  #10,d0
        bhs.s   .out
        cmpi.b  #' ',d6
        blo.s   .out
        cmpi.b  #'a',d6
        blo.s   .upper
        subi.b  #32,d6
.upper: cmpi.b  #'Z',d6
        bhi.s   .out
        move.b  d6,(a0,d0.w)
        addq.w  #1,d0
.finish:
        clr.b   (a0,d0.w)
        move.w  d0,jr_len
        bra.s   jr_reset
.up:    tst.w   jr_sel
        beq.s   jr_prev
        subq.w  #1,jr_sel
        bra     jr_render
.down:  move.w  jr_sel,d0
        addq.w  #1,d0
        cmpi.w  #8,d0
        bhs.s   jr_next
        cmp.w   jr_count,d0
        bhs.s   .out
        move.w  d0,jr_sel
        bra     jr_render
.out:   rts
jr_prev:
        tst.w   jr_skip
        beq.s   .out
        subq.w  #8,jr_skip
        bra.s   jr_first
.out:   rts
jr_next:
        cmpi.w  #8,jr_count
        bls.s   .out
        addq.w  #8,jr_skip
        bra.s   jr_first
.out:   rts
jr_reset:
        clr.w   jr_skip
jr_first:
        clr.w   jr_sel
        bra.s   jr_render

jr_jump:
        tst.w   jr_count
        beq.s   jr_out
        jsr     (remember_camera).l
        lea     jr_rows,a0
        move.w  jr_sel,d0
        add.w   d0,d0
        move.w  (a0,d0.w),d6
        move.w  d6,d0
        lsr.w   #8,d0
        lsr.w   #2,d0
        move.w  d0,view_level
        andi.w  #1023,d6
        move.w  d6,d4
        andi.w  #31,d4
        move.w  d6,d5
        lsr.w   #5,d5
        moveq   #1,d7
        clr.w   overview_on
        jsr     (zoom_to_tile).l
jr_close:
        clr.b   jr_on
        move.w  #1,map_dirty
jr_out:   rts

jr_render:
        clr.w   cursor_drawn
        lea     (MAP_FB).l,a0
        move.w  #3999,d0
.clear: move.l  #$0000ffff,(a0)+
        clr.l   (a0)+
        dbf     d0,.clear
        clr.w   jr_count
        move.w  jr_skip,d5
        moveq   #0,d7
.floor: move.l  (lvl_visited_mask).l,d0
        btst    d7,d0
        beq.w   .next
        move.w  d7,d0
        movem.l d4-d5,-(sp)
        jsr     (get_level_info).l
        movem.l (sp)+,d4-d5
        move.w  d1,d4
        move.w  d2,d6
        lsl.w   #5,d6
        lea     (MAP_VISITED).l,a3
        move.w  d7,d0
        lsl.w   #7,d0
        adda.w  d0,a3
.tile:  subq.w  #1,d6
        bmi.s   .next
        move.w  d6,d0
        lsr.w   #3,d0
        btst    d6,(a3,d0.w)
        beq.s   .tile
        move.w  d6,d1
        andi.w  #31,d1
        cmp.w   d4,d1
        bhs.s   .tile
        move.w  d6,d2
        lsr.w   #5,d2
        move.w  d7,d0
        jsr     (get_tile_pin).l
        tst.w   d0
        beq.s   .tile
        movem.l d4/d6-d7/a3,-(sp)
        bsr     jr_match
        movem.l (sp)+,d4/d6-d7/a3
        cmpi.w  #8,jr_count
        bls.s   .tile
        bra.s   .done
.next:  addq.w  #1,d7
        cmpi.w  #14,d7
        bhs.s   .done
        movea.l OFF_DUN_HDR(a4),a0
        cmp.b   4(a0),d7
        blo.w   .floor
.done:  lea     .title(pc),a0
        moveq   #94,d0
        moveq   #7,d1
        jsr     (draw_string_c15).l
        tst.w   jr_skip
        beq.s   .more
        lea     .prev(pc),a0
        moveq   #12,d0
        jsr     (draw_string_c15).l
.more:  cmpi.w  #8,jr_count
        bls.s   .empty
        lea     .nextpage(pc),a0
        move.w  #264,d0
        jsr     (draw_string_c15).l
.empty: tst.w   jr_count
        bne.s   .find
        lea     .none(pc),a0
        moveq   #80,d0
        moveq   #80,d1
        jsr     (draw_string_c15).l
.find:  lea     .search(pc),a0
        moveq   #26,d0
        move.w  #165,d1
        jsr     (draw_string_c15).l
        lea     jr_query,a0
        moveq   #80,d0
        jsr     (draw_string_c15).l
        lea     .help(pc),a0
        lea     (ftr_buf).l,a1
        jsr     (copy_str).l
        clr.b   (a1)
        jsr     (draw_footer_bar).l
        jmp     (cursor_draw).l
.title: dc.b "ANNOTATION JOURNAL",0
.prev: dc.b "< PREV",0
.nextpage: dc.b "NEXT >",0
.none: dc.b "NO MATCHING EXPLORED PINS",0
.search: dc.b "SEARCH   __________    PIN NAME NOTE L00",0
.help: dc.b "ARROWS MOVE  TAB EDIT  ENTER ZOOM  ESC BACK",0
        even

; Match the same text that will appear in the row, including coordinates.
jr_match:
        move.w  d0,d4
        bsr     jr_coords
        movea.l a0,a1
        lea     (pin_lbl_ptrs).l,a0
        move.w  d4,d0
        lsl.w   #2,d0
        movea.l (a0,d0.w),a0
        jsr     (copy_str).l
        clr.b   (a1)
        move.w  d7,d0
        lsl.w   #8,d0
        lsl.w   #2,d0
        add.w   d6,d0
        addq.w  #1,d0
        jsr     (nt_find).l
        bne.s   .plain
        move.l  a0,nt_dest
        move.b  #' ',(a1)+
        addq.l  #2,a0
        jsr     (copy_str).l
        move.b  #' ',(a1)+
        movea.l nt_dest,a0
        lea     18(a0),a0
        jsr     (copy_str).l
        clr.b   (a1)
        bra.s   .query
.plain: clr.l   nt_dest
.query: lea     jr_text,a0
.start: movea.l a0,a1
        lea     jr_query,a2
.cmp:   move.b  (a2)+,d0
        beq.s   .yes
        cmp.b   (a1)+,d0
        beq.s   .cmp
        tst.b   (a0)+
        bne.s   .start
        rts
.yes:   tst.w   d5
        beq.s   .show
        subq.w  #1,d5
        rts
.show:  move.w  jr_count,d0
        addq.w  #1,jr_count
        cmpi.w  #8,d0
        bhs.w   .out
        lsl.w   #8,d7
        lsl.w   #2,d7
        or.w    d6,d7
        lea     jr_rows,a0
        move.w  d0,d1
        add.w   d1,d1
        move.w  d7,(a0,d1.w)
        move.w  d0,d1
        lsl.w   #4,d1
        addi.w  #24,d1
        move.w  d1,d2
        mulu.w  #160,d2
        lea     (MAP_FB+16).l,a3
        adda.l  d2,a3
        movea.l a3,a1
        moveq   #0,d7
        cmp.w   jr_sel,d0
        bne.s   .normal
        move.w  #-1,d7
.normal:
        moveq   #14,d3
.line:  moveq   #15,d2
.fill:  move.l  #-1,(a1)+
        move.l  d7,(a1)+
        dbf     d2,.fill
        lea     32(a1),a1
        dbf     d3,.line
        move.w  d1,-(sp)
        move.w  #160,d2
        move.w  d4,d0
        jsr     (pin_badge).l
        move.w  (sp)+,d1
        addq.w  #4,d1
        movea.l nt_dest,a0
        move.l  a0,d0
        beq.s   .empty
        addq.l  #2,a0
        tst.b   (a0)
        bne.s   .named
        lea     .note(pc),a0
        bra.s   .named
.empty: lea     .go(pc),a0
.named: move.w  #196,d0
        jsr     (draw_string_c15).l
        moveq   #54,d0
        lea     jr_text,a0
        lea     11(a0),a1
.cut:   tst.b   (a1)
        beq.s   .trim
        cmpi.b  #']',(a1)+
        bne.s   .cut
.trim:  clr.b   (a1)
        jmp     (draw_string_c15).l
.out:   rts
.go:   dc.b "+ EDIT",0
.note:  dc.b "READ NOTE",0
        even

nt_open:
        tst.w   jr_count
        beq.w   jr_out
        lea     jr_rows,a0
        move.w  jr_sel,d0
        add.w   d0,d0
        move.w  (a0,d0.w),d0
        addq.w  #1,d0
        jsr     (nt_find).l
        lea     nt_buf,a1
        bne.s   .new
        move.l  a0,nt_dest
        moveq   #15,d0
.copy:  move.l  (a0)+,(a1)+
        dbf     d0,.copy
        bra.s   nt_toggle
.new:   move.l  a2,nt_dest
        beq.w   nt_full
        move.w  d0,(a1)+
        moveq   #30,d0
.zero:  clr.w   (a1)+
        dbf     d0,.zero
nt_toggle:
        cmpi.w  #1,nt_mode
        beq.s   .second
        move.w  #1,nt_mode
        bra.w   nt_draw
.second: move.w  #2,nt_mode
        tst.w   nt_mode
        bne.w   nt_draw
nt_cancel:
        clr.w   nt_mode
        bra     jr_render
nt_apply:
        lea     nt_buf,a0
        tst.b   2(a0)
        bne.s   .commit
        tst.b   18(a0)
        bne.s   .commit
        clr.w   (a0)
.commit:
        movea.l nt_dest,a1
        moveq   #15,d0
.copy:  move.l  (a0)+,(a1)+
        dbf     d0,.copy
        clr.w   nt_mode
        clr.w   jr_len
        clr.b   jr_query
        bra     jr_reset
nt_key:
        cmpi.b  #1,d5
        beq.s   nt_cancel
        cmpi.b  #28,d5
        beq.s   nt_apply
        cmpi.b  #15,d5
        beq.s   nt_toggle
        bsr     nt_field
        cmpi.b  #83,d5
        beq.s   .end
        moveq   #0,d0
.len:   tst.b   (a0,d0.w)
        beq.s   .ready
        addq.w  #1,d0
        bra.s   .len
.ready: cmpi.b  #14,d5
        bne.s   .add
        tst.w   d0
        beq.s   .out
        subq.w  #1,d0
        adda.w  d0,a0
        bra.s   .end
.add:   cmp.w   d2,d0
        bhs.s   .out
        cmpi.b  #' ',d6
        blo.s   .out
        cmpi.b  #'a',d6
        blo.s   .upper
        subi.b  #32,d6
.upper: cmpi.b  #'_',d6
        bhi.s   .out
        adda.w  d0,a0
        move.b  d6,(a0)+
.end:   clr.b   (a0)
        bra.s   nt_draw
.out:   rts
nt_field:
        lea     nt_buf+2,a0
        moveq   #15,d2
        moveq   #78,d1
        cmpi.w  #2,nt_mode
        bne.s   .out
        lea     16(a0),a0
        moveq   #45,d2
        moveq   #124,d1
.out:   rts
nt_full:
        lea     .full(pc),a0
        bra.w   nt_footer
.full:  dc.b "19 TEXT SLOTS FULL   CLEAR A NAME AND NOTE",0
        even
nt_draw:
        clr.w   cursor_drawn
        lea     MAP_FB,a0
        move.w  #3999,d0
.bg:    move.l  #$0000ffff,(a0)+
        clr.l   (a0)+
        dbf     d0,.bg
        bsr.s   nt_field
        move.w  d1,d0
        subq.w  #4,d0
        mulu.w  #160,d0
        lea     MAP_FB+8,a1
        adda.l  d0,a1
        moveq   #15,d2
.row:   moveq   #17,d3
.col:   move.l  #-1,(a1)+
        move.l  #$0000ffff,(a1)+
        dbf     d3,.col
        lea     16(a1),a1
        dbf     d2,.row
        moveq   #24,d0
        moveq   #24,d1
        lea     .title(pc),a0
        jsr     (draw_string_c15).l
        lea     jr_text,a0
        move.w  nt_buf,d6
        subq.w  #1,d6
        move.w  d6,d7
        lsr.w   #8,d7
        lsr.w   #2,d7
        andi.w  #1023,d6
        bsr     jr_coords
        clr.b   (a0)
        lea     jr_text,a0
        move.w  #222,d0
        jsr     (draw_string_c15).l
        moveq   #24,d0
        moveq   #60,d1
        lea     .name(pc),a0
        jsr     (draw_string_c15).l
        moveq   #78,d1
        lea     nt_buf+2,a0
        jsr     (draw_string_c15).l
        moveq   #106,d1
        lea     .note(pc),a0
        jsr     (draw_string_c15).l
        moveq   #124,d1
        lea     nt_buf+18,a0
        jsr     (draw_string_c15).l
        move.w  #156,d1
        lea     .hint(pc),a0
        jsr     (draw_string_c15).l
        lea     .keys(pc),a0
        bra.w   nt_footer
.title: dc.b "JOURNAL  /  EDIT PIN",0
.name:  dc.b "NAME   /   15 CHARACTERS",0
.note:  dc.b "NOTE   /   45 CHARACTERS",0
.hint:  dc.b "DEL CLEARS FIELD   SAVE GAME TO KEEP CHANGES",0
.keys:  dc.b "TAB SWITCH   ENTER APPLY   ESC CANCEL",0
        even
nt_footer:
        lea     (ftr_buf).l,a1
        jsr     (copy_str).l
        clr.b   (a1)
        jsr     (draw_footer_bar).l
        jmp     (cursor_draw).l
jr_coords:
        lea     jr_text,a0
        move.b  #'L',(a0)+
        move.w  d7,d0
        jsr     (fmt_2dec).l
        move.b  #' ',(a0)+
        move.b  #'X',(a0)+
        move.w  d6,d0
        andi.w  #31,d0
        jsr     (fmt_2dec).l
        move.b  #' ',(a0)+
        move.b  #'Y',(a0)+
        move.w  d6,d0
        lsr.w   #5,d0
        jsr     (fmt_2dec).l
        rts
jr_end:
