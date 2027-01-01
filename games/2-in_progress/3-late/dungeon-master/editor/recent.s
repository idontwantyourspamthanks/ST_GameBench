; Five most recently placed/copied portable objects. Slots are independent
; value templates, never pointers into the CSB database or undo buffers.
; Their entity layout lets the drawer use the same names and art as the map.
RC_SLOTS equ 5

; a0 = imported/created entity. Returns d0=0 when not portable.
rc_offer:
        movem.l d1-d7/a0-a4,-(sp)
        moveq   #0,d0
        move.b  ENT_DB(a0),d0
        cmpi.w  #4,d0
        blo.w   .skip
        cmpi.w  #10,d0
        bhi.w   .skip
        lea     rc_temp,a1
        move.w  ENT_DB(a0),ENT_DB(a1)
        lea     ENT_W2(a0),a2
        lea     ENT_W2(a1),a3
        moveq   #6,d1
.copy:  move.w  (a2)+,(a3)+
        dbf     d1,.copy
        clr.w   ENT_TXT_IDX(a1)
        cmpi.w  #4,d0
        beq.s   .parent
        cmpi.w  #9,d0
        beq.s   .parent
        cmpi.w  #7,d0
        bne.s   .find
        ; The ordinary compiler does not remap scroll text records.
        tst.w   ed_terrain
        beq.w   .skip
        move.w  ENT_W2(a1),d1
        andi.w  #1023,d1
        cmp.w   dio_db_cnt+4,d1
        bhs.w   .skip
        lsl.w   #2,d1
        movea.l dio_db_ptrs+8,a2
        move.w  2(a2,d1.w),ENT_TXT_IDX(a1)
        andi.w  #$fc00,ENT_W2(a1)
        bra.s   .find
.parent: move.w #$fffe,ENT_W2(a1)
.find:  bsr.s   rc_promote
        bra.w   rc_return
.skip:  moveq   #0,d0
        bra.w   rc_return
rc_promote:
        lea     rc_items,a2
        moveq   #0,d1
.scan:  cmp.w   rc_count,d1
        bhs.s   .new
        movea.l a2,a3
        movea.l a1,a4
        moveq   #ED_ENT_SZ/4-1,d2
.cmp:   cmpm.l  (a3)+,(a4)+
        dbne    d2,.cmp
        beq.s   .lift
        addq.w  #1,d1
        lea     ED_ENT_SZ(a2),a2
        bra.s   .scan
.new:   cmpi.w  #RC_SLOTS,d1
        blo.s   .grow
        subq.w  #1,d1
        lea     -ED_ENT_SZ(a2),a2
        bra.s   .lift
.grow:  addq.w  #1,rc_count
.lift:  movea.l a2,a3
        lea     ED_ENT_SZ(a2),a2
        lsl.w   #3,d1
        bra.s   .test
.shift: move.l  -(a3),-(a2)
.test:  dbf     d1,.shift
        lea     rc_items,a2
        moveq   #ED_ENT_SZ/4-1,d1
.put:   move.l  (a1)+,(a2)+
        dbf     d1,.put
        moveq   #1,d0
        rts
rc_return:
        movem.l (sp)+,d1-d7/a0-a4
        tst.w   d0
        rts

; Called after a successful CSB insertion, after all pointers were rebuilt.
rc_added:
        tst.l   cs_new
        beq.s   .out
        move.b  d7,rc_added_ent+ENT_DB
        move.b  rc_side+1,rc_added_ent+ENT_SIDE
        lea     cs_record+2,a0
        lea     rc_added_ent+ENT_W2,a1
        moveq   #6,d0
.loop:  move.w  (a0)+,(a1)+
        dbf     d0,.loop
        lea     rc_added_ent,a0
        bra     rc_offer
.out:   rts

; Undo may remove appended text. Evict just the affected scrolls before
; another edit can reuse their offsets. The text stream is append-only.
rc_prune:
        lea     rc_items,a0
        movea.l a0,a1
        move.w  rc_count,d0
        bra.s   .test
.loop:  cmpi.b  #7,ENT_DB(a0)
        bne.s   .keep
        move.w  ENT_TXT_IDX(a0),d1
        lsr.w   #3,d1
        cmp.w   dio_txt_wc,d1
        blo.s   .keep
        subq.w  #1,rc_count
        lea     ED_ENT_SZ(a0),a0
        bra.s   .test
.keep:  moveq   #7,d1
.cp:    move.l  (a0)+,(a1)+
        dbf     d1,.cp
.test:  dbf     d0,.loop
        rts

; Canvas C copies the representative drawn at the current position.
; Capture the coordinates when drawing to reject stale mouse selections.
rc_copy:
        movea.l rc_focus,a0
        cmpa.l  #0,a0
        beq.s   rc_missing
        move.w  eu_lvl,d0
        cmp.b   ENT_LVL(a0),d0
        bne.s   rc_missing
        move.w  eu_cur_x,d0
        cmp.b   ENT_X(a0),d0
        bne.s   rc_missing
        move.w  eu_cur_y,d0
        cmp.b   ENT_Y(a0),d0
        bne.s   rc_missing
rc_copy_ent:
        bsr     rc_offer
        beq.s   rc_missing
        cmpi.w  #3,rc_armed
        bne.s   .key
        move.w  #2,rc_armed
        clr.b   eu_status_lock
        rts
.key:
        lea     .copied(pc),a0
        bra     et_set_status
.copied: dc.b "COPIED   D DUPLICATE HERE   R RECENT",0
        even
rc_missing:
        clr.w   rc_armed
        lea     .msg(pc),a0
        bra     et_set_status
.msg:   dc.b "SELECT A MONSTER OR A PORTABLE ITEM",0
        even

; D places another instance at the current tile. R selects a template
; for the next click or Return. CSB uses the normal transactional insert.
rc_place:
        movem.l d0-d7/a0-a6,-(sp)
        clr.w   rc_armed
        tst.w   rc_count
        beq.w   .empty
        move.w  eu_lvl,d7
        move.w  eu_cur_x,d0
        move.w  eu_cur_y,d1
        bsr     et_is_open
        beq.w   .bad
        lea     rc_items,a3
        cmpi.b  #4,ENT_DB(a3)
        bne.s   .ready
        bsr     et_tile_ptr
        move.b  (a0),d2
        andi.b  #$e0,d2
        cmpi.b  #$20,d2
        bne.w   .bad
        tst.w   ed_terrain
        bne.s   .ready
        tst.w   d7
        bne.s   .check
        cmp.w   ed_start_x,d0
        bne.s   .check
        cmp.w   ed_start_y,d1
        beq.w   .bad
.check: lea     ed_ents,a0
        move.w  dio_ent_hi,d2
        bra.s   .test
.next:  tst.b   ENT_USED(a0)
        beq.s   .skip
        cmpi.b  #4,ENT_DB(a0)
        bne.s   .skip
        cmp.b   ENT_LVL(a0),d7
        bne.s   .skip
        cmp.b   ENT_X(a0),d0
        bne.s   .skip
        cmp.b   ENT_Y(a0),d1
        beq.w   .bad
.skip:  lea     ED_ENT_SZ(a0),a0
.test:  dbf     d2,.next
.ready: tst.w   ed_terrain
        beq.s   .dm
        moveq   #0,d7
        move.b  ENT_DB(a3),d7
        st      rc_pasting
        bra     cs_allocate
.dm:    bsr     et_alloc_ent
        tst.w   d0
        bmi.s   .full
        move.b  d7,ENT_LVL(a0)
        move.b  eu_cur_x+1,ENT_X(a0)
        move.b  eu_cur_y+1,ENT_Y(a0)
        move.w  ENT_DB(a3),ENT_DB(a0)
        lea     ENT_W2(a3),a1
        lea     ENT_W2(a0),a0
        moveq   #6,d1
.loop:  move.w  (a1)+,(a0)+
        dbf     d1,.loop
        lea     .ok(pc),a0
        bra.s   .msg
.empty: lea     .none(pc),a0
        bra.s   .msg
.full:  lea     .limit(pc),a0
        bra.s   .msg
.bad:   lea     .blocked(pc),a0
.msg:   bsr     et_set_status
        movem.l (sp)+,d0-d7/a0-a6
        rts
.ok: dc.b "DUPLICATED   D REPEAT   R RECENT",0
.none: dc.b "COPY WITH C OR ADD AN OBJECT FIRST",0
.limit: dc.b "OBJECT LIMIT   NO CHANGE",0
.blocked: dc.b "CHOOSE AN OPEN TILE   NO CHANGE",0
        even

; The modal shares the standard picker controls and click handling.
rc_drawer:
        clr.w   rc_armed
        lea     rc_title(pc),a0
        lea     rc_labels(pc),a1
        move.w  rc_count,d0
        addq.w  #1,d0
        bsr     modal_pick_list
        tst.w   d0
        bmi.s   .done
        bne.s   .pick
        move.w  #1,rc_armed
        bra.s   .ready
.pick:  subq.w  #1,d0
        lsl.w   #5,d0
        lea     rc_items,a0
        adda.w  d0,a0
        ; Existing templates are already detached. Promote by value.
        lea     rc_temp,a1
        moveq   #7,d0
.copy:  move.l  (a0)+,(a1)+
        dbf     d0,.copy
        lea     rc_temp,a1
        bsr     rc_promote
.arm:   move.w  #2,rc_armed
.ready:
        clr.b   eu_status_lock
.done:  rts
rc_prompt:
        lea     rc_source(pc),a0
        cmpi.w  #2,rc_armed
        bne.s   .done
        lea     rc_items,a3
        bsr     eu_object_name
        movea.l a0,a2
        lea     rc_line,a1
        lea     rc_placing(pc),a0
        jsr     copy_cstr
        movea.l a2,a0
        jsr     copy_cstr
        lea     rc_dest(pc),a0
        jsr     copy_cstr
        lea     rc_line,a0
.done:  rts
rc_title: dc.b "RECENT OBJECTS     ESC BACK",0
rc_source: dc.b "CLICK AN OBJECT TO COPY     ESC CANCEL",0
rc_placing: dc.b "PLACE  ",0
rc_dest: dc.b "   CLICK OR ENTER   ESC BACK",0
rc_copy_lbl: dc.b "C  PICK FROM CANVAS",0
rc_nums: dc.b "1",0,"2",0,"3",0,"4",0,"5",0
        even
rc_labels: dc.l rc_copy_lbl,rc_nums,rc_nums+2,rc_nums+4,rc_nums+6,rc_nums+8

rc_draw_rows:
        movem.l d0-d7/a0-a4,-(sp)
        moveq   #0,d6
.row:   move.w  d6,d1
        mulu.w  #20,d1
        addi.w  #38,d1
        moveq   #66,d0
        move.w  #188,d2
        moveq   #19,d3
        moveq   #0,d4
        cmp.w   d7,d6
        bne.s   .bg
        moveq   #14,d4
.bg:    jsr     gfx_fill_rect
        move.w  d6,d0
        lsl.w   #2,d0
        lea     rc_labels(pc),a0
        movea.l (a0,d0.w),a0
        moveq   #72,d0
        addq.w  #5,d1
        moveq   #2,d2
        jsr     gfx_draw_str
        tst.w   d6
        beq.w   .next
        movem.l d1/d6-d7,-(sp)
        move.w  d6,d0
        lsl.w   #5,d0
        lea     rc_items-ED_ENT_SZ,a3
        adda.w  d0,a3
        move.w  d1,d5
        subq.w  #4,d5
        moveq   #80,d6
        bsr     eu_mini
        bsr     eu_object_name
        movem.l (sp)+,d1/d6-d7
        moveq   #101,d0
        moveq   #2,d2
        jsr     gfx_draw_str
        ; Show the packed side, or make empty inventories explicit.
        lea     .empty_chest(pc),a0
        cmpi.b  #9,ENT_DB(a3)
        beq.s   .detail
        lea     .no_gear(pc),a0
        cmpi.b  #4,ENT_DB(a3)
        beq.s   .detail
        moveq   #0,d0
        move.b  ENT_SIDE(a3),d0
        andi.w  #3,d0
        lsl.w   #3,d0
        lea     .sides(pc),a0
        adda.w  d0,a0
.detail:
        move.w  #209,d0
        jsr     gfx_draw_str
.next:  addq.w  #1,d6
        cmp.w   rc_count,d6
        bls.w   .row
        lea     .hint(pc),a0
        tst.w   rc_count
        bne.s   .draw
        lea     .empty(pc),a0
.draw:  moveq   #70,d0
        addi.w  #17,d1
        moveq   #2,d2
        jsr     gfx_draw_str
        lea     .repeat(pc),a0
        tst.w   d7
        beq.s   .second
        move.w  d7,d0
        lsl.w   #5,d0
        lea     rc_items-ED_ENT_SZ,a3
        adda.w  d0,a3
        move.w  d1,-(sp)
        bsr     eu_object_name
        move.w  (sp)+,d1
        moveq   #70,d0
        moveq   #2,d2
.second: addi.w #12,d1
        jsr     gfx_draw_str
        movem.l (sp)+,d0-d7/a0-a4
        rts
.sides: dc.b "NORTH",0,0,0,"EAST",0,0,0,0,"SOUTH",0,0,0,"WEST",0,0,0,0
.empty_chest: dc.b "EMPTY",0
.no_gear: dc.b "NO GEAR",0
.repeat: dc.b "C COPY    D REPEAT ON MAP",0
.hint: dc.b "PICK THEN CLICK TO PLACE",0
.empty: dc.b "ADD OR COPY TO FILL THIS LIST",0
        even
        section bss
        even
rc_count: ds.w 1
rc_armed: ds.w 1
rc_pasting: ds.w 1
rc_side: ds.w 1
rc_focus: ds.l 1
rc_temp: ds.b ED_ENT_SZ
rc_added_ent: ds.b ED_ENT_SZ
rc_items: ds.b ED_ENT_SZ*RC_SLOTS
rc_line: ds.b 64
