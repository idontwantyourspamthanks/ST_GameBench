; Only the editor copy of stairs and pressure pads uses indices 9/10.
; Convert their two stone inks to tan/ivory (1/15) before using those
; registers for foliage. Other shared map tiles and the live map stay intact.
pal_prepare_tiles:
        ; Free ink 7 for worms. In the four consecutive door tiles
        ; change dark wood (0111) to the existing brown edge (0011).
        lea     tile_door_ew_c,a0
        moveq   #63,d3
.wood:  move.w  (a0),d0
        and.w   2(a0),d0
        and.w   4(a0),d0
        move.w  6(a0),d1
        not.w   d1
        and.w   d1,d0
        eor.w   d0,4(a0)
        addq.l  #8,a0
        dbf     d3,.wood
        lea     tile_stairs_up,a0
        moveq   #8,d2
        moveq   #15,d3
        bsr.s   .stone
        lea     tile_stairs_dn,a0
        moveq   #15,d3
        bsr.s   .stone
        lea     pad_overlay+2,a0
        moveq   #10,d2
        moveq   #15,d3
.stone: move.w  6(a0),d0
        move.w  d0,d1
        and.w   (a0),d0                ; only index 9 in these tiles has bits 3+0
        eor.w   d0,6(a0)
        and.w   2(a0),d1               ; 10 -> 15
        or.w    d1,(a0)
        or.w    d1,4(a0)
        adda.w  d2,a0
        dbf     d3,.stone
        rts

; Install palettes on VBL, preserving both caller state and selected ID.
pal_colours:
        movem.l d0-d2/a0-a2,-(sp)
        bsr     pal_group
        beq.s   pal_normal
        lea     pal_items0,a0
        tst.w   ed_terrain
        beq.s   .type
        lea     pal_items1,a0
.type:  cmpi.w  #4,d7
        bne.s   pal_install
        lea     32(a0),a0
        bra.s   pal_install
pal_restore:
        movem.l d0-d2/a0-a2,-(sp)
pal_normal:
        lea     ed_palette,a0
pal_install:
        cmpa.l  pal_active,a0
        beq.s   .out
        move.l  a0,pal_active
        move.l  a0,-(sp)
        move.w  #6,-(sp)
        trap    #14
        addq.l  #6,sp
.out:   movem.l (sp)+,d0-d2/a0-a2
        rts

; DB -> group count and base. Each card is a 20-byte label plus planar art.
pal_group:
        move.w  d7,d0
        lsl.w   #2,d0
        lea     pal_groups,a0
        adda.w  d0,a0
        move.w  (a0),d0
        rts

pal_card:
        cmpi.w  #4,d7
        bne.s   .small
        mulu.w  #532,d0
        bra.s   .offset
.small: mulu.w  #148,d0
.offset:
        lea     pal_cards,a0
        adda.l  d0,a0
        move.w  d7,d0
        lsl.w   #2,d0
        lea     pal_groups+2,a1
        moveq   #0,d2
        move.w  (a1,d0.w),d2
        adda.l  d2,a0
        tst.w   ed_terrain
        beq.s   .dm
        adda.l  #PAL_BANK,a0
.dm:    rts

pal_preview:
        movem.l d0-d5/a0-a3,-(sp)
        bsr     pal_group
        beq.s   .out
        move.w  d0,d5
        moveq   #0,d0
        bsr     cp_read
        cmp.w   d5,d0
        bhs.s   .out
        bsr     pal_card
        ; Fixed identity panel above the editable fields.
        moveq   #14,d0
        subq.w  #2,d1
        move.w  #186,d2
        moveq   #36,d3
        moveq   #5,d4
        moveq   #2,d5
        jsr     gfx_draw_box
        addq.w  #2,d1
        moveq   #16,d0
        bsr     pal_picture
        moveq   #53,d0
        moveq   #37,d1
        moveq   #2,d2
        jsr     gfx_draw_str
        lea     .change(pc),a0
        moveq   #53,d0
        moveq   #52,d1
        moveq   #2,d2
        jsr     gfx_draw_str
        bra.s   .out
.change: dc.b "P OR CLICK TO CHANGE",0
        even
.out:   movem.l (sp)+,d0-d5/a0-a3
        rts

; x is word aligned. Monsters use a 32px crop directly from the front
; view. Expand item pixels in both axes without storing four copies.
pal_draw:
        bsr.s   pal_picture
        addi.w  #36,d0
        addi.w  #12,d1
        moveq   #2,d2
        jmp     gfx_draw_str

pal_picture:
        movem.l d0-d6/a0-a3,-(sp)
        subq.w  #2,d0
        subq.w  #2,d1
        moveq   #36,d2
        moveq   #36,d3
        moveq   #6,d4                  ; gold inner rim
        moveq   #8,d5                  ; shadow
        jsr     gfx_draw_box
        addq.w  #2,d0
        addq.w  #2,d1
        lea     20(a0),a0
        mulu.w  #160,d1
        lsr.w   #4,d0
        lsl.w   #3,d0
        movea.l ed_screen,a1
        adda.l  d1,a1
        adda.w  d0,a1
        cmpi.w  #4,d7
        bne.s   .item
        moveq   #31,d1
.large: move.l  (a0)+,(a1)
        move.l  (a0)+,4(a1)
        move.l  (a0)+,8(a1)
        move.l  (a0)+,12(a1)
        lea     160(a1),a1
        dbf     d1,.large
        bra.s   .name
.item:  moveq   #15,d1
.line:  moveq   #3,d2
.plane: move.w  (a0)+,d3
        moveq   #0,d4
        moveq   #15,d5
.bit:   lsl.l   #2,d4
        add.w   d3,d3
        bcc.s   .zero
        addq.l  #3,d4
.zero:  dbf     d5,.bit
        move.w  d4,8(a1)
        move.w  d4,168(a1)
        swap    d4
        move.w  d4,160(a1)
        move.w  d4,(a1)+
        dbf     d2,.plane
        lea     312(a1),a1
        dbf     d1,.line
.name:  movem.l (sp)+,d0-d6/a0-a3
        rts

; Ordinary editor: retain preset order, packed fields and numbered shortcuts.
pal_preset:
        movem.l d1-d7/a0-a6,-(sp)
        move.w  d1,d7
        move.w  d0,d6
        movea.l a0,a6
        lea     pal_ids,a5
        moveq   #0,d5
.loop:  move.w  (a1)+,d0
        cmpi.w  #4,d7
        bne.s   .item
        addq.l  #2,a1
.item:  cmpi.w  #8,d7
        bne.s   .id
        lsr.w   #8,d0
.id:    andi.b  #127,d0
        move.b  d0,(a5,d5.w)
        addq.w  #1,d5
        cmp.w   d6,d5
        blo.s   .loop
        moveq   #0,d5
        bra.w   pal_open

; CSB: d0 = current type (-1 for new). Return type or -1 on cancel.
pal_pick:
        movem.l d1-d7/a0-a6,-(sp)
        move.w  d0,d4
        move.w  d7,d0
        lsl.w   #2,d0
        lea     cp_types,a0
        movea.l (a0,d0.w),a6
        addq.l  #2,a6
        lea     pal_ids,a5
        bsr     pal_group
        move.w  d0,d6
        moveq   #0,d5
        moveq   #0,d1
        moveq   #0,d2
; Both archives leave potion icons 148..150 and 164..166 blank.
; Keep these IDs accessible numerically, outside the illustrated list.
.loop:  cmpi.w  #8,d7
        bne.s   .monster
        cmpi.w  #3,d1
        blo.w   .next
        cmpi.w  #16,d1
        blo.w   .add
        cmpi.w  #19,d1
        blo.w   .next
.monster:
        cmpi.w  #4,d7
        bne.w   .add
        tst.w   d4
        bpl.s   .graphics
        lea     ed_ents,a0
        move.w  dio_ent_hi,d3
        bra.s   .test
.ent:   cmpi.b  #4,ENT_DB(a0)
        bne.s   .skip
        move.w  eu_lvl,d0
        cmp.b   ENT_LVL(a0),d0
        bne.s   .skip
        cmp.b   ENT_W4(a0),d1
        beq.s   .add
.skip:  lea     ED_ENT_SZ(a0),a0
.test:  dbf     d3,.ent
        bra.w   .next
.graphics:
        move.w  eu_lvl,d0
        lea     ed_w,a0
        lea     ed_h,a1
        moveq   #0,d3
        move.b  (a0,d0.w),d3
        move.b  (a1,d0.w),d0
        mulu.w  d0,d3
        move.w  eu_lvl,d0
        lsl.w   #4,d0
        movea.l dio_descs_ptr,a1
        adda.w  d0,a1
        movea.l dio_map_ptr,a0
        adda.l  d3,a0
        moveq   #0,d0
        move.w  (a1),d0
        adda.l  d0,a0
        move.w  12(a1),d3
        lsr.w   #4,d3
        andi.w  #15,d3
        bra.s   .check
.find:  cmp.b   (a0)+,d1
        beq.s   .add
.check: dbf     d3,.find
        bra.w   .next
.add:   move.b  d1,(a5,d2.w)
        cmp.w   d4,d1
        bne.s   .inc
        move.w  d2,d5
.inc:   addq.w  #1,d2
.next:  addq.w  #1,d1
        cmp.w   d6,d1
        blo.w   .loop
        move.w  d2,d6
        bne.s   pal_open
        moveq   #-2,d0
        bra.w   pal_done

PAL_PAGE equ 8
; Preserve indices into the original preset/allowed list when filtering.
; d5 = selection, d6 = number of matches, d4 = first row on this page.
pal_open:
        bsr     pal_colours
        move.w  mouse_btn,prev_mbtn
        move.w  d6,pal_total
        clr.w   pal_length
        clr.b   pal_query
        bra.s   pal_filter
pal_reset:
        moveq   #0,d5
pal_filter:
        moveq   #0,d3
        moveq   #0,d6
        lea     pal_hits,a3
.loop:  moveq   #0,d0
        move.b  (a5,d3.w),d0
        bsr     pal_card
.try:   movea.l a0,a1
        lea     pal_query,a2
.test:  move.b  (a2)+,d0
        beq.s   .hit
        cmp.b   (a1)+,d0
        beq.s   .test
        tst.b   (a0)+
        bne.s   .try
        bra.s   .next
.hit:   move.b  d3,(a3)+
        addq.w  #1,d6
.next:  addq.w  #1,d3
        cmp.w   pal_total,d3
        blo.s   .loop
pal_show:
        jsr     cursor_restore
        moveq   #2,d0
        jsr     gfx_clear
        moveq   #7,d0
        moveq   #6,d1
        moveq   #14,d2
        movea.l a6,a0
        jsr     gfx_draw_str
        move.w  #131,d0
        lea     .prompt(pc),a0
        tst.w   pal_length
        beq.s   .prompted
        lea     .clear(pc),a0
        move.w  #246,d0
        jsr     gfx_draw_str
        lea     pal_query,a0
        move.w  #138,d0
.prompted:
        moveq   #15,d2
        jsr     gfx_draw_str
        move.w  d5,d4
        andi.w  #-PAL_PAGE,d4
        tst.w   d6
        bne.s   .results
        lea     .empty(pc),a0
        move.w  #130,d0
        moveq   #91,d1
        jsr     gfx_draw_str
        lea     .empty_help(pc),a0
        bra.w   .many
.results:
        moveq   #0,d0
        move.w  d5,d0
        addq.w  #1,d0
        lea     pal_text,a1
        jsr     fmt_u32_dec
        move.b  #'/',(a1)+
        moveq   #0,d0
        move.w  d6,d0
        jsr     fmt_u32_dec
        lea     pal_text,a0
        move.w  #271,d0
        moveq   #15,d2
        jsr     gfx_draw_str
        move.w  d4,d3
.row:   movem.l d3-d5,-(sp)
        sub.w   d4,d3
        moveq   #5,d0
        lsr.w   #1,d3
        bcc.s   .left
        addi.w  #160,d0
.left:  mulu.w  #40,d3
        move.w  d3,d1
        addi.w  #19,d1
        moveq   #38,d3
        moveq   #0,d4
        moveq   #4,d5
        move.l  (sp),d2
        cmp.w   10(sp),d2              ; low word of saved d5
        bne.s   .plain
        moveq   #15,d4
        moveq   #14,d5
.plain: move.w  #150,d2
        jsr     gfx_draw_box
        movem.l (sp)+,d3-d5
        move.w  d0,-(sp)
        moveq   #0,d0
        lea     pal_hits,a0
        move.b  (a0,d3.w),d0
        move.w  d0,-(sp)
        move.b  (a5,d0.w),d0
        bsr     pal_card
        move.w  (sp)+,d2
        move.w  (sp)+,d0
        addi.w  #11,d0
        addq.w  #3,d1
        move.w  d2,-(sp)
        bsr     pal_draw
        move.w  (sp)+,d2
        tst.w   ed_terrain
        bne.s   .next
        subi.w  #44,d0
        move.b  d2,pal_text
        addi.b  #'1',pal_text
        cmpi.w  #9,d2
        bne.s   .digit
        move.b  #'0',pal_text
.digit: clr.b   pal_text+1
        lea     pal_text,a0
        moveq   #2,d2
        jsr     gfx_draw_str
.next:  addq.w  #1,d3
        cmp.w   d6,d3
        bhs.s   .footer
        move.w  d3,d0
        sub.w   d4,d0
        cmpi.w  #PAL_PAGE,d0
        blo.w   .row
.footer:
        lea     .help(pc),a0
        cmpi.w  #PAL_PAGE,d6
        bhi.s   .many
        lea     .single(pc),a0
.many:  moveq   #12,d0
        move.w  #185,d1
        moveq   #15,d2
        jsr     gfx_draw_str
.wait:  jsr     wait_vbl
        jsr     poll_key
        tst.l   d0
        beq.w   .mouse
        cmpi.b  #27,d0
        beq.w   pal_cancel
        cmpi.b  #13,d0
        beq.w   .choose
        move.l  d0,d1
        swap    d1
        cmpi.b  #26,d1
        beq.w   .prev
        cmpi.b  #27,d1
        beq.w   .nextpage
        moveq   #-2,d2
        cmpi.b  #72,d1
        beq.w   .step
        moveq   #2,d2
        cmpi.b  #80,d1
        beq.w   .step
        moveq   #-1,d2
        cmpi.b  #75,d1
        beq.w   .step
        moveq   #1,d2
        cmpi.b  #77,d1
        beq.w   .step
        cmpi.b  #8,d0
        bne.s   .printable
        tst.w   pal_length
        beq.w   .wait
        subq.w  #1,pal_length
        bra.s   .terminate
.printable:
        andi.w  #255,d0
        cmpi.b  #' ',d0
        blo.w   .wait
        cmpi.b  #'z',d0
        bhi.w   .wait
        cmpi.b  #'a',d0
        blo.s   .upper
        subi.w  #32,d0
.upper: tst.w   ed_terrain
        bne.s   .append
        cmpi.b  #'0',d0
        blo.s   .append
        cmpi.b  #'9',d0
        bhi.s   .append
        subi.w  #'0',d0
        bhi.s   .number
        moveq   #10,d0
.number: subq.w #1,d0
        moveq   #0,d1
        lea     pal_hits,a0
.short: cmp.w   d6,d1
        bhs.w   .wait
        cmp.b   (a0)+,d0
        beq.w   pal_done
        addq.w  #1,d1
        bra.s   .short
.append:
        move.w  pal_length,d1
        cmpi.w  #16,d1
        bhs.w   .wait
        lea     pal_query,a0
        move.b  d0,(a0,d1.w)
        addq.w  #1,pal_length
.terminate:
        lea     pal_query,a0
        move.w  pal_length,d1
        clr.b   (a0,d1.w)
        bra.w   pal_reset
.mouse: bsr     cp_click
        tst.w   d0
        bmi.w   pal_cancel
        beq.w   .wait
        moveq   #0,d0
        move.w  mouse_y,d0
        subi.w  #19,d0
        bpl.s   .cards
        cmpi.w  #240,mouse_x
        blo.w   .wait
        cmpi.w  #270,mouse_x
        bhs.w   .wait
        clr.w   pal_length
        bra.w   .terminate
.cards: cmpi.w  #160,d0
        bhs.s   .buttons
        divu.w  #40,d0
        add.w   d0,d0
        cmpi.w  #160,mouse_x
        blo.s   .col
        addq.w  #1,d0
.col:   add.w   d4,d0
        cmp.w   d6,d0
        bhs.w   .wait
        move.w  d0,d5
.choose:
        tst.w   d6
        beq.w   .wait
        moveq   #0,d0
        lea     pal_hits,a0
        move.b  (a0,d5.w),d0
        tst.w   ed_terrain
        beq.w   pal_done
        move.b  (a5,d0.w),d0
        bra.w   pal_done
.buttons:
        cmpi.w  #240,mouse_x
        bhs.w   pal_cancel
        cmpi.w  #PAL_PAGE,d6
        bls.w   .wait
        cmpi.w  #78,mouse_x
        blo.s   .prev
        cmpi.w  #157,mouse_x
        bhs.w   .wait
.nextpage:
        move.w  d4,d5
        moveq   #PAL_PAGE,d2
        bra.s   .step
.prev:  move.w  d4,d5
        moveq   #-PAL_PAGE,d2
.step:  tst.w   d6
        beq.w   .wait
        add.w   d2,d5
        bpl.s   .max
        moveq   #0,d5
.max:   cmp.w   d6,d5
        blo.w   pal_show
        move.w  d6,d5
        subq.w  #1,d5
        bra.w   pal_show
.prompt: dc.b "TYPE TO SEARCH",0
.clear: dc.b "[X]",0
.empty: dc.b "NO MATCHES",0
.empty_help: dc.b "BACKSPACE TO EDIT   [X] CLEAR QUERY   ESC BACK",0
.help:  dc.b "[ PREVIOUS   ] NEXT     ENTER PICK    ESC BACK",0
.single:dc.b "CLICK OR ARROWS         ENTER PICK    ESC BACK",0
        even
pal_cancel:
        moveq   #-1,d0
pal_done:
        jsr     cursor_restore
        bsr     pal_restore
        movem.l (sp)+,d1-d7/a0-a6
        rts
        section bss
pal_active: ds.l 1
pal_ids: ds.b 64
pal_text: ds.b 16
pal_choice: ds.w 1
pal_total: ds.w 1
pal_length: ds.w 1
pal_hits: ds.b 64
pal_query: ds.b 18
