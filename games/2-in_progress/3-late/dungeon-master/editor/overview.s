; Two pixels per tile. Each aligned pair fits in a single planar word.
; Level storage is column-major. The viewport uses the same origin as
; the canvas and the red marker tracks the exact editing square.
eu_overview:
        movem.l d0-d7/a0-a3,-(sp)
        move.w  #246,d0
        moveq   #76,d1
        moveq   #68,d2
        moveq   #68,d3
        moveq   #2,d4
        moveq   #4,d5
        bsr     gfx_draw_box
        move.w  eu_lvl,d7
        lea     ed_w,a0
        moveq   #0,d5
        move.b  (a0,d7.w),d5
        lea     ed_h,a0
        moveq   #0,d6
        move.b  (a0,d7.w),d6
        move.w  d7,d0
        mulu.w  #1024,d0
        lea     ed_tiles,a0
        adda.w  d0,a0
        moveq   #32,d0
        bsr     thumb_terrain
        ; Overlay only loose, visible objects. A group wins over dropped loot.
        lea     ed_ents,a0
        lea     thumb_pixels,a1
        move.w  dio_ent_hi,d4
        bra.s   .test
.obj:   cmp.b   ENT_LVL(a0),d7
        bne.s   .next
        tst.b   ENT_USED(a0)
        beq.s   .next
        btst    #0,ENT_FLAGS(a0)
        bne.s   .next
        move.b  ENT_DB(a0),d0
        cmpi.b  #4,d0
        blo.s   .next
        cmpi.b  #10,d0
        bhi.s   .next
        moveq   #0,d1
        move.b  ENT_X(a0),d1
        lsl.w   #5,d1
        moveq   #0,d2
        move.b  ENT_Y(a0),d2
        add.w   d2,d1
        cmpi.w  #1024,d1
        bhs.s   .next
        cmpi.b  #10,(a1,d1.w)
        beq.s   .next
        move.b  #14,(a1,d1.w)
        cmpi.b  #4,d0
        bne.s   .next
        move.b  #10,(a1,d1.w)
.next:  lea     ED_ENT_SZ(a0),a0
.test:  dbf     d4,.obj
        move.w  #280,d0
        moveq   #110,d1
        bsr     thumb_draw
        move.w  eu_cam_x,d0
        move.w  eu_cam_y,d1
        bsr.s   .xy
        moveq   #15,d2
        cmp.w   d5,d2
        bls.s   .width
        move.w  d5,d2
.width: moveq   #11,d3
        cmp.w   d6,d3
        bls.s   .height
        move.w  d6,d3
.height: mulu.w thumb_scale,d2
        mulu.w  thumb_scale,d3
        moveq   #12,d4
        bsr     gfx_draw_rect_outline
        move.w  eu_cur_x,d0
        move.w  eu_cur_y,d1
        bsr.s   .xy
        move.w  thumb_scale,d2
        move.w  d2,d3
        moveq   #13,d4
        bsr     gfx_fill_rect
        movem.l (sp)+,d0-d7/a0-a3
        rts
.xy:    mulu.w  thumb_scale,d0
        add.w   thumb_x,d0
        mulu.w  thumb_scale,d1
        add.w   thumb_y,d1
        rts

; d2,d3 mouse position. Returns nonzero for a valid destination.
eu_jump:
        sub.w   thumb_x,d2
        cmpi.w  #64,d2
        bhs.w   .out
        sub.w   thumb_y,d3
        cmpi.w  #64,d3
        bhs.w   .out
        andi.l  #63,d2
        andi.l  #63,d3
        divu.w  thumb_scale,d2
        divu.w  thumb_scale,d3
        andi.w  #31,d2
        andi.w  #31,d3
        move.w  eu_lvl,d0
        lea     ed_w,a0
        cmp.b   (a0,d0.w),d2
        bhs.w   .out
        lea     ed_h,a0
        cmp.b   (a0,d0.w),d3
        bhs.w   .out
        move.w  d2,eu_cur_x
        move.w  d3,eu_cur_y
        subq.w  #7,d2
        bpl.s   .x
        moveq   #0,d2
.x:     subq.w  #5,d3
        bpl.s   .y
        moveq   #0,d3
.y:     move.w  d2,eu_cam_x
        move.w  d3,eu_cam_y
        bsr     eu_clamp_cam
        clr.b   eu_status_lock
        move.w  #1,eu_dirty
        moveq   #1,d0
        rts
.out:   moveq   #0,d0
        rts

; Shared 2:1 pixel thumbnails. a0 source, d0 column stride, d5/d6 w/h.
; Each output column has 32 bytes, leaving room for object overlays.
thumb_terrain:
        movem.l d0-d7/a0-a3,-(sp)
        lea     thumb_pixels,a1
        lea     .inks(pc),a2
        move.w  d5,d3
        subq.w  #1,d3
.col:   movea.l a0,a3
        moveq   #0,d4
.row:   moveq   #0,d2
        move.b  (a3)+,d2
        lsr.w   #5,d2
        move.b  (a2,d2.w),(a1,d4.w)
        addq.w  #1,d4
        cmp.w   d6,d4
        blo.s   .row
        adda.w  d0,a0
        lea     32(a1),a1
        dbf     d3,.col
        movem.l (sp)+,d0-d7/a0-a3
        rts
; wall, passage, pit, stairs, door, portal, false wall, unused
.inks:  dc.b 3,5,8,15,6,11,4,2

; Centre on d0/d1. Small floors use four pixels per square. Expand
; backwards in place so a source column survives until it is consumed.
thumb_draw:
        movem.l d0-d7/a0-a3,-(sp)
        lea     thumb_pixels,a0
        move.w  #2,thumb_scale
        cmpi.w  #16,d5
        bhi.s   .origin
        cmpi.w  #16,d6
        bhi.s   .origin
        move.w  #4,thumb_scale
        move.w  d5,d2
.expand:
        subq.w  #1,d2
        move.w  d2,d3
        lsl.w   #5,d3
        lea     (a0,d3.w),a2
        add.w   d3,d3
        lea     (a0,d3.w),a3
        move.w  d6,d3
.double:
        subq.w  #1,d3
        move.b  (a2,d3.w),d4
        move.w  d3,d7
        add.w   d7,d7
        move.b  d4,(a3,d7.w)
        move.b  d4,1(a3,d7.w)
        move.b  d4,32(a3,d7.w)
        move.b  d4,33(a3,d7.w)
        tst.w   d3
        bne.s   .double
        tst.w   d2
        bne.s   .expand
        add.w   d5,d5
        add.w   d6,d6
.origin:
        sub.w   d5,d0
        andi.w  #-2,d0
        sub.w   d6,d1
        move.w  d0,thumb_x
        move.w  d1,thumb_y
        movea.l ed_screen,a1
        mulu.w  #160,d1
        adda.l  d1,a1
        lsr.w   #1,d0
        move.w  d0,d7
        moveq   #0,d3
.col:   move.w  d3,d0
        add.w   d7,d0
        move.w  d0,d1
        andi.w  #7,d1
        add.w   d1,d1
        move.w  #$c000,d2
        lsr.w   d1,d2
        andi.w  #$fff8,d0
        lea     (a1,d0.w),a2
        movea.l a0,a3
        move.w  d6,d4
        subq.w  #1,d4
.row:   move.b  (a3)+,d0
        cmpi.b  #2,d0
        beq.s   .next
        btst    #0,d0
        beq.s   .second
        or.w    d2,(a2)
        or.w    d2,160(a2)
.second: btst   #1,d0
        bne.s   .third
        eor.w   d2,2(a2)
        eor.w   d2,162(a2)
.third: btst    #2,d0
        beq.s   .fourth
        or.w    d2,4(a2)
        or.w    d2,164(a2)
.fourth: btst   #3,d0
        beq.s   .next
        or.w    d2,6(a2)
        or.w    d2,166(a2)
.next:  lea     320(a2),a2
        dbf     d4,.row
        lea     32(a0),a0
        addq.w  #1,d3
        cmp.w   d5,d3
        blo.s   .col
        movem.l (sp)+,d0-d7/a0-a3
        rts
        section bss
        even
thumb_x: ds.w 1
thumb_y: ds.w 1
thumb_scale: ds.w 1
thumb_pixels: ds.b 1024
        section text
