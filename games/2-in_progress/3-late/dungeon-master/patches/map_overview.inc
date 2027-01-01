; Four pixels per square. Only exploration bits, pins and the party are
; read here. Hidden walls, pits and portals are never queried.
overview_on: dc.w 0
ov_left: dc.w 0
ov_top: dc.w 0
ov_hint: dc.b "O  EXPLORED FLOOR AND PINS",0
ov_help: dc.b "CLICK A PATH TO ZOOM    [ ] FLOOR    O BACK",0
ov_title: dc.b "EXPLORED FLOOR",0
ov_party: dc.b "PARTY",0
ov_path: dc.b "PATH",0
; Index 0 = trail, 1..8 correspond to pin_lbl_ptrs, 9 = party.
ov_ink: dc.b 5,15,14,6,13,10,12,11,9,13
        even

ov_toggle:
        not.w   overview_on
        clr.w   drag_active
        move.w  #1,map_dirty
        rts
ov_leave:
        tst.w   overview_on
        bne.s   ov_toggle
        rts

; Mouse to visited coordinates. Z clear on success, d4/d5 = tile.
ov_point:
        subi.w  #16,d4
        lsr.w   #2,d4
        sub.w   ov_left,d4
        cmp.w   cur_lvl_w,d4
        bhs.s   .outside
        subi.w  #36,d5
        lsr.w   #2,d5
        sub.w   ov_top,d5
        cmp.w   cur_lvl_h,d5
        bhs.s   .outside
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        lea     MAP_VISITED,a0
        bra     test_tile_bit
.outside:
        moveq   #0,d0
        rts

; Retain header navigation. Suppress dragging and all pin writes.
ov_event:
        not.w   d7
        and.w   d6,d7
        btst    #0,d7
        bne.w   ov_leave
        btst    #1,d7
        beq.s   .idle
        cmpi.w  #168,d5
        blo.s   .square
        cmpi.w  #182,d5
        bhs.s   .done
        cmpi.w  #32,d4
        blo.s   .done
        cmpi.w  #128,d4
        bhs.s   .done
        jmp     JR_BASE
.square:
        bsr     ov_point
        beq.s   .done
        bsr     ov_leave
        move.w  d5,d6
        lsl.w   #5,d6
        add.w   d4,d6
        moveq   #1,d7
        bra     zoom_to_tile
.idle:  tst.w   map_dirty
        bne     ov_render
        move.w  d4,d0
        swap    d0
        move.w  d5,d0
        cmp.l   prev_mouse_xy,d0
        beq.s   .done
        bsr     cursor_restore
        bsr     ov_footer
        bra     cursor_draw
.done:  rts

ov_footer:
        move.w  OFF_MOUSE_X(a4),d4
        move.w  OFF_MOUSE_Y(a4),d5
        lea     ov_help(pc),a0
        lea     ftr_buf,a1
        bsr     copy_str
        bsr     ov_point
        beq.s   .default
        ; The hover label uses dungeon coordinates, independent of pan.
        lea     ftr_buf,a1
        move.b  #'X',(a1)+
        movea.l a1,a0
        move.w  d4,d0
        bsr     fmt_2dec
        movea.l a0,a1
        move.b  #' ',(a1)+
        move.b  #'Y',(a1)+
        movea.l a1,a0
        move.w  d5,d0
        bsr     fmt_2dec
        movea.l a0,a1
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        bsr     get_tile_pin
        lsl.w   #2,d0
        lea     pin_lbl_ptrs(pc),a0
        movea.l (a0,d0.w),a0
        bsr     copy_str
        lea     .zoom(pc),a0
        bsr     copy_str
.default:
        clr.b   (a1)
        bra     draw_footer_bar
.zoom:  dc.b "   CLICK TO ZOOM",0
        even

ov_render:
        clr.w   map_dirty
        clr.w   cursor_drawn
        bsr     set_view_geometry
        moveq   #32,d0
        sub.w   cur_lvl_w,d0
        lsr.w   #1,d0
        move.w  d0,ov_left
        moveq   #32,d0
        sub.w   cur_lvl_h,d0
        lsr.w   #1,d0
        move.w  d0,ov_top
        bsr     build_header_str
        lea     .tab(pc),a0
        lea     hdr_buf,a1
        moveq   #9,d0
.copy:  move.b  (a0)+,(a1)+
        dbf     d0,.copy
        bsr     draw_header_bar
        lea     MAP_FB+12*160,a1
        move.w  #176*20-1,d0
.clear: move.l  #$0000ffff,(a1)+
        clr.l   (a1)+
        dbf     d0,.clear
        ; Dotted 4-square grid with top and bottom rules.
        lea     MAP_FB+34*160+8,a1
        moveq   #7,d0
.rule:  move.l  #-1,(a1)
        move.l  #-1,131*160(a1)
        addq.l  #8,a1
        dbf     d0,.rule
        lea     MAP_FB+36*160+8,a1
        moveq   #127,d1
.row:   moveq   #7,d2
        moveq   #-1,d0
        move.w  d1,d3
        andi.w  #15,d3
        bne.s   .fill
        move.w  #$7fff,d0
.fill:  move.w  d0,(a1)+
        move.w  d0,(a1)+
        not.w   d0
        move.w  d0,(a1)+
        not.w   d0
        addq.l  #2,a1
        dbf     d2,.fill
        lea     96(a1),a1
        dbf     d1,.row
        lea     ov_title(pc),a0
        moveq   #38,d0
        moveq   #20,d1
        bsr     draw_string_c15
        moveq   #0,d5
.y:     moveq   #0,d4
.x:     move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        lea     MAP_VISITED,a0
        bsr     test_tile_bit
        beq.s   .next
        move.w  view_level,d0
        move.w  d4,d1
        move.w  d5,d2
        bsr     get_tile_pin
        bsr     ov_mark
.next:  addq.w  #1,d4
        cmp.w   cur_lvl_w,d4
        blo.s   .x
        addq.w  #1,d5
        cmp.w   cur_lvl_h,d5
        blo.s   .y
        move.w  view_level,d0
        cmp.w   OFF_PARTY_LVL(a4),d0
        bne.s   .legend
        move.w  OFF_PARTY_X(a4),d4
        move.w  OFF_PARTY_Y(a4),d5
        cmp.w   cur_lvl_w,d4
        bhs.s   .legend
        cmp.w   cur_lvl_h,d5
        bhs.s   .legend
        moveq   #9,d0
        bsr     ov_mark
.legend:
        moveq   #1,d7
.icon:  move.w  d7,d5
        lsl.w   #2,d5
        subq.w  #7,d5
        moveq   #40,d4
        move.w  d7,d0
        bsr     ov_mark
        move.w  d7,d1
        lsl.w   #4,d1
        addi.w  #6,d1
        lea     MAP_FB-4*160+96,a3
        move.w  d1,d0
        mulu.w  #160,d0
        adda.l  d0,a3
        move.w  d1,-(sp)
        move.w  d7,d0
        move.w  #160,d2
        bsr     pin_badge
        move.w  (sp)+,d1
        move.w  d7,d0
        lsl.w   #2,d0
        lea     pin_lbl_ptrs(pc),a0
        movea.l (a0,d0.w),a0
        move.w  #212,d0
        bsr     draw_string_c15
        addq.w  #1,d7
        cmpi.w  #8,d7
        bls.s   .icon
        moveq   #40,d4
        moveq   #29,d5
        moveq   #9,d0
        bsr     ov_mark
        lea     ov_party(pc),a0
        move.w  #192,d0
        move.w  #150,d1
        bsr     draw_string_c15
        moveq   #58,d4
        moveq   #0,d0
        bsr     ov_mark
        lea     ov_path(pc),a0
        move.w  #260,d0
        bsr     draw_string_c15
        ; Match the blue live-map tab. The journal has its own hit box.
        lea     MAP_FB+168*160+16,a1
        moveq   #13,d1
.tabrow:
        moveq   #5,d0
.tabword:
        move.l  #-1,(a1)+
        move.l  #$0000ffff,(a1)+
        dbf     d0,.tabword
        lea     112(a1),a1
        dbf     d1,.tabrow
        lea     .journal(pc),a0
        moveq   #44,d0
        move.w  #171,d1
        bsr     draw_string_c15
        bsr     ov_frame
        bsr     ov_compass
        lea     .detail(pc),a0
        move.w  #192,d0
        move.w  #168,d1
        bsr     draw_string_c15
        move.w  #174,d4
        move.w  #171,d5
        moveq   #12,d1
        bsr     ov_dot
        addq.w  #3,d4
        bsr     ov_dot
        addq.w  #3,d4
        bsr     ov_dot
        bsr     ov_footer
        bra     cursor_draw
.journal: dc.b "J  JOURNAL >",0
.detail: dc.b "DETAIL VIEW",0
.tab:   dc.b "O DETAIL  "
        even

; d4/d5 square, d0 ink index. A 4-pixel run never crosses a planar word.
ov_mark:
        movem.l d1/d4-d5/d7,-(sp)
        cmpi.w  #32,d4
        bhs.s   .swatch
        add.w   ov_left,d4
        add.w   ov_top,d5
.swatch:
        lea     ov_ink(pc),a0
        move.b  (a0,d0.w),d6
        move.w  d4,d1
        andi.w  #3,d1
        lsl.w   #2,d1
        move.w  #$f000,d2
        lsr.w   d1,d2
        lea     MAP_FB+36*160+8,a1
        move.w  d5,d3
        muls.w  #640,d3
        adda.w  d3,a1
        move.w  d4,d3
        lsr.w   #2,d3
        lsl.w   #3,d3
        adda.w  d3,a1
        moveq   #3,d3
.row:   move.w  d2,d1
        ; Outline the pale unknown pin, including its legend sample.
        cmpi.w  #1,d0
        bne.s   .party
        moveq   #8,d6
        tst.w   d3
        beq.s   .solid
        cmpi.w  #3,d3
        beq.s   .solid
        ; Planes 0..2 white in the centre, plane 3 dark all across.
        move.w  d1,d7
        andi.w  #$6666,d7
        or.w    d7,(a1)
        or.w    d7,2(a1)
        or.w    d7,4(a1)
        or.w    d7,6(a1)
        andi.w  #$9999,d1
        bra.s   .solid
.party: cmpi.w  #9,d0
        bne.s   .solid
        cmpi.w  #3,d3
        beq.s   .cap
        tst.w   d3
        bne.s   .solid
.cap:   andi.w  #$6666,d1
.solid: move.w  d1,d7
        not.w   d7
        movem.w d0/d3,-(sp)
        moveq   #0,d0
.plane: and.w   d7,(a1)
        btst    d0,d6
        beq.s   .skip
        or.w    d1,(a1)
.skip:  addq.l  #2,a1
        addq.w  #1,d0
        cmpi.w  #4,d0
        blo.s   .plane
        movem.w (sp)+,d0/d3
        lea     152(a1),a1
        dbf     d3,.row
        movem.l (sp)+,d1/d4-d5/d7
        rts

; Project the 320x176 detail viewport at 1:4, clipping small floors.
; Single-pixel stitches leave markers legible even on the border.
ov_frame:
        move.w  ov_left,d4
        addq.w  #4,d4
        lsl.w   #2,d4
        move.w  d4,d6
        move.w  cam_px,d0
        lsr.w   #2,d0
        add.w   d0,d4
        move.w  cur_lvl_w,d0
        lsl.w   #2,d0
        add.w   d0,d6
        move.w  d4,d0
        addi.w  #80,d0
        cmp.w   d0,d6
        bls.s   .width
        move.w  d0,d6
.width: move.w  ov_top,d5
        lsl.w   #2,d5
        addi.w  #36,d5
        move.w  d5,d7
        move.w  cam_py,d0
        lsr.w   #2,d0
        add.w   d0,d5
        move.w  cur_lvl_h,d0
        lsl.w   #2,d0
        add.w   d0,d7
        move.w  d5,d0
        addi.w  #44,d0
        cmp.w   d0,d7
        bls.s   .height
        move.w  d0,d7
.height:
        subq.w  #1,d4
        subq.w  #1,d5
        move.w  d4,-(sp)
.h:     bsr.s   ov_dot
        exg     d5,d7
        bsr.s   ov_dot
        exg     d5,d7
        addq.w  #3,d4
        cmp.w   d6,d4
        blo.s   .h
        move.w  (sp)+,d4
.v:     bsr.s   ov_dot
        exg     d4,d6
        bsr.s   ov_dot
        exg     d4,d6
        addq.w  #3,d5
        cmp.w   d7,d5
        bls.s   .v
        rts
ov_dot: move.w  d5,d0
        mulu.w  #160,d0
        lea     MAP_FB,a0
        adda.l  d0,a0
        move.w  d4,d0
        lsr.w   #4,d0
        lsl.w   #3,d0
        adda.w  d0,a0
        move.w  d4,d0
        andi.w  #15,d0
        move.w  #$8000,d3
        lsr.w   d0,d3
        moveq   #12,d1
        bra     map_plot_mask

; North-up compass rose. The party needle follows the header's light rule.
ov_compass:
        lea     .rose(pc),a0
        lea     MAP_FB+73*160+144,a1
        moveq   #15,d0
.row:   move.w  (a0)+,d1
        or.w    d1,4(a1)
        or.w    d1,6(a1)
        lea     160(a1),a1
        dbf     d0,.row
        cmpi.w  #5,OFF_DARKNESS(a4)
        bge.s   .labels
        move.w  OFF_PARTY_DIR(a4),d0
        andi.w  #3,d0
        mulu.w  #160,d0
        lea     arrow_sprites,a2
        adda.w  d0,a2
        lea     MAP_FB+73*160+144,a3
        move.w  cur_stride,-(sp)
        move.w  #160,cur_stride
        bsr     blit_masked_16x16
        move.w  (sp)+,cur_stride
.labels:
        lea     .north(pc),a0
        move.w  #293,d0
        moveq   #62,d1
        bsr     draw_string_c15
        lea     .west(pc),a0
        move.w  #279,d0
        moveq   #77,d1
        bsr     draw_string_c15
        lea     .east(pc),a0
        move.w  #307,d0
        moveq   #77,d1
        bsr     draw_string_c15
        lea     .south(pc),a0
        move.w  #293,d0
        moveq   #92,d1
        bra     draw_string_c15
.north: dc.b "N",0
.west:  dc.b "W",0
.east:  dc.b "E",0
.south: dc.b "S",0
.rose:  dc.w $0180,$0180,$2184,$1388,$0bd0,$07e0,$1ff8,$ffff
        dc.w $ffff,$1ff8,$07e0,$0bd0,$1388,$2184,$0180,$0180
