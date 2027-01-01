; CSB inspector. A staged copy holds the incoming ID, payload and tile
; flags. Write only described fields. Preserve next, inventory and text IDs.
; a4=entity, a5=record, a6=owner link, d6=index, d7=database (11 empty).
cs_card:
        move.w  d7,cp_db
        clr.w   cp_sel
        clr.w   cp_changed
        clr.w   cp_count
        clr.w   cp_target
        cmpi.w  #11,d7
        beq.w   cp_render
        move.w  (a6),cp_data
        lea     db_rec_sizes,a0
        moveq   #0,d0
        move.b  (a0,d7.w),d0
        subq.w  #2,d0
        move.w  d0,cp_bytes
        lea     2(a5),a0
        lea     cp_data+2,a1
.copy:  move.w  (a0)+,(a1)+
        subq.w  #2,d0
        bne.s   .copy
        bsr     cs_locate
        clr.w   cp_data+16
        move.b  (a0),cp_data+17
        lea     cp_lists(pc),a0
        move.w  d7,d0
        lsl.w   #2,d0
        movea.l (a0,d0.w),a0
        move.l  a0,cp_list
.count: tst.l   (a0)
        beq.s   .target
        addq.w  #1,cp_count
        addq.l  #8,a0
        bra.s   .count
.target:
        cmpi.w  #1,d7
        beq.s   .enabled
        cmpi.w  #3,d7
        bne.s   cp_render
        btst    #3,cp_data+4            ; local effects have no target tile
        beq.s   .enabled
        subq.w  #1,cp_count            ; hide target face too
        bra.s   cp_render
.enabled:
        st      cp_target

cp_render:
        bsr     cursor_restore
        bsr     pal_colours
        ; Cover both old status bars, including after returning from a pick.
        moveq   #3,d0
        bsr     gfx_clear
        moveq   #8,d0
        moveq   #6,d1
        move.w  #304,d2
        move.w  #188,d3
        moveq   #0,d4
        moveq   #2,d5
        bsr     gfx_draw_box
        moveq   #10,d0
        moveq   #8,d1
        move.w  #300,d2
        moveq   #16,d3
        moveq   #2,d4
        bsr     gfx_fill_rect
        lea     cp_types(pc),a0
        move.w  d7,d0
        lsl.w   #2,d0
        movea.l (a0,d0.w),a0
        addq.l  #2,a0
        lea     cs_field,a1
        bsr     copy_cstr
        cmpi.w  #11,d7
        beq.s   .title
        lea     .num(pc),a0
        bsr     copy_cstr
        move.w  (a6),d0
        andi.l  #1023,d0
        bsr     fmt_u32_dec
        move.w  ENT_CHEST_ID(a4),d0
        bmi.s   .title
        mulu.w  #ED_ENT_SZ,d0
        lea     ed_ents,a0
        adda.l  d0,a0
        move.w  ENT_ORIG_OID(a0),d3
        lea     .inside(pc),a0
        bsr     copy_cstr
        move.w  d3,d0
        andi.l  #1023,d0
        bsr     fmt_u32_dec
.title: lea     cs_field,a0
        moveq   #17,d0
        moveq   #12,d1
        moveq   #14,d2
        bsr     gfx_draw_str
        lea     cs_field,a1
        move.w  eu_lvl,d0
        move.w  eu_cur_x,d1
        move.w  eu_cur_y,d2
        bsr     cp_coords
        lea     cs_field,a0
        move.w  #216,d0
        moveq   #12,d1
        moveq   #15,d2
        bsr     gfx_draw_str
        ; Recess the fields and separate the fixed action column.
        moveq   #12,d0
        moveq   #27,d1
        move.w  #190,d2
        move.w  #135,d3
        moveq   #0,d4
        moveq   #2,d5
        bsr     gfx_draw_box
        move.w  #204,d0
        moveq   #103,d2
        move.w  #146,d3
        bsr     gfx_draw_box
        ; Item sheets reserve the same portrait rail regardless of type.
        ; Field layout is also used for mouse hit testing.
        move.w  #29,cp_first
        move.w  #13,cp_pitch
        bsr     pal_group
        beq.s   .plain
        move.w  #72,cp_first
        move.w  #15,cp_pitch
        cmpi.w  #4,d7
        beq.s   .portrait
        move.w  #22,cp_pitch
.portrait:
        moveq   #31,d1
        bsr     pal_preview
        bra.s   .fields
.plain: cmpi.w  #6,cp_count
        bhi.s   .fields
        move.w  #19,cp_pitch
.fields:
        moveq   #0,d5
.row:   cmp.w   cp_count,d5
        bhs.w   .actions
        move.w  d5,d1
        mulu.w  cp_pitch,d1
        add.w   cp_first,d1
        moveq   #14,d0
        move.w  #186,d2
        move.w  cp_pitch,d3
        subq.w  #1,d3
        moveq   #5,d4
        cmp.w   cp_sel,d5
        bne.s   .bg
        moveq   #11,d4
.bg:    bsr     gfx_fill_rect
        ; Distinguish the two click steppers from the editable value.
        moveq   #108,d0
        moveq   #20,d2
        moveq   #4,d4
        cmp.w   cp_sel,d5
        bne.s   .stepper
        moveq   #2,d4
.stepper:
        bsr     gfx_fill_rect
        move.w  #179,d0
        moveq   #21,d2
        bsr     gfx_fill_rect
        move.w  d3,d0
        subq.w  #8,d0
        lsr.w   #1,d0
        add.w   d0,d1
        move.w  d5,d0
        bsr     cp_read
        move.w  d0,d3
        moveq   #2,d2
        cmp.w   cp_sel,d5
        bne.s   .label
        moveq   #15,d2
.label: movea.l (a2),a0
        moveq   #19,d0
        bsr     gfx_draw_str
        moveq   #15,d2
        lea     .minus(pc),a0
        moveq   #117,d0
        bsr     gfx_draw_str
        lea     .plus(pc),a0
        move.w  #186,d0
        bsr     gfx_draw_str
        move.w  d3,d0
        bsr     cp_format
        moveq   #2,d2
        cmp.w   cp_sel,d5
        bne.s   .value
        moveq   #15,d2
.value: move.w  #132,d0
        bsr     gfx_draw_str
        addq.w  #1,d5
        bra.w   .row
.actions:
        moveq   #0,d5
.btn:   move.w  d5,d0
        bsr     cp_action
        tst.b   d0
        beq.s   .skip
        move.w  d5,d1
        mulu.w  #13,d1
        addi.w  #29,d1
        move.w  #206,d0
        moveq   #99,d2
        moveq   #12,d3
        moveq   #4,d4
        cmpi.w  #9,d5
        bne.s   .box
        moveq   #11,d4
.box:   move.w  d5,-(sp)
        moveq   #2,d5
        bsr     gfx_draw_box
        move.w  (sp)+,d5
        move.w  d5,d0
        lsl.w   #2,d0
        lea     cp_buttons(pc),a0
        movea.l (a0,d0.w),a0
        cmpi.w  #10,d5
        bne.s   .caption
        tst.w   cp_changed
        beq.s   .caption
        lea     .cancel(pc),a0
.caption:
        move.w  #211,d0
        addq.w  #2,d1
        moveq   #15,d2
        bsr     gfx_draw_str
.skip:  addq.w  #1,d5
        cmpi.w  #11,d5
        blo.s   .btn
        bsr     cp_details
        lea     .hint(pc),a0
        tst.w   cp_count
        bne.s   .has
        lea     .empty(pc),a0
.has:   tst.w   cp_target
        beq.s   .hintrow
        bsr     cp_decode
        lea     cs_field,a1
        bsr     cp_coords
        lea     .dest(pc),a0
        moveq   #18,d0
        move.w  #164,d1
        moveq   #2,d2
        bsr     gfx_draw_str
        lea     cs_field,a0
        moveq   #81,d0
        bra.s   .hintdraw
.hintrow:
        move.l  a0,-(sp)
        bsr     pal_group
        movea.l (sp)+,a0
        tst.w   d0
        beq.s   .normal
        lea     .browse(pc),a0
.normal:
        moveq   #18,d0
        move.w  #164,d1
.hintdraw:
        moveq   #2,d2
        bsr     gfx_draw_str
        moveq   #10,d0
        move.w  #176,d1
        move.w  #300,d2
        moveq   #16,d3
        moveq   #2,d4
        bsr     gfx_fill_rect
        lea     .footer(pc),a0
        tst.w   cp_changed
        beq.s   .foot
        lea     .pending(pc),a0
.foot:  moveq   #17,d0
        move.w  #180,d1
        moveq   #15,d2
        tst.w   cp_changed
        beq.s   .ink
        moveq   #14,d2
.ink:   bsr     gfx_draw_str
        move.w  mouse_btn,prev_mbtn
        bsr     cursor_draw
        bra.w   cp_wait
.num:   dc.b " #",0
.inside: dc.b "  IN #",0
.browse: dc.b "UP/DOWN FIELD   +/- ADJUST",0
.hint:  dc.b "UP/DOWN SELECT   +/- CHANGE",0
.empty: dc.b "A  ADD AN OBJECT HERE",0
.dest:  dc.b "TARGET",0
.minus: dc.b "-",0
.plus:  dc.b "+",0
.footer: dc.b "CLICK VALUE TO EDIT   C COPY   ESC BACK",0
.cancel: dc.b "ESC CANCEL",0
.pending: dc.b "UNSAVED   ENTER APPLY   ESC CANCEL",0
        even

; Each descriptor is label.l, byte offset, shift, unshifted mask.w.
cp_read:
        movea.l cp_list,a2
        lsl.w   #3,d0
        adda.w  d0,a2
        moveq   #0,d0
        move.b  4(a2),d0
        lea     cp_data,a3
        adda.w  d0,a3
        moveq   #0,d4
        move.b  5(a2),d4
        move.w  (a3),d0
        lsr.w   d4,d0
        and.w   6(a2),d0
        rts
cp_format:
        cmpi.w  #1,6(a2)
        bne.s   .enum
        lea     .off(pc),a0
        tst.w   d0
        beq.s   .out
        lea     .on(pc),a0
.out:   rts
.enum:  cmpi.b  #16,4(a2)
        bne.s   .trigger
        ; Only door state uses a multi-bit tile field.
        lea     .opened(pc),a0
        tst.w   d0
        beq.s   .out
        lea     .closed(pc),a0
        cmpi.w  #4,d0
        beq.s   .out
        bra.s   .dec
.trigger:
        cmpi.w  #3,d7
        bne.s   .orient
        cmpi.w  #127,6(a2)
        bne.s   .orient
        cmpi.b  #$20,cp_data+17
        bhs.s   .pad
        lea     .key(pc),a0
        cmpi.w  #4,d0
        beq.s   .out
        lea     .mirror(pc),a0
        cmpi.w  #127,d0
        beq.s   .out
        bra.s   .dec
.pad:   lea     .step(pc),a0
        cmpi.w  #3,d0
        beq.s   .out
.orient:
        lea     .faces(pc),a0
        tst.b   4(a2)
        beq.s   .word
        cmpi.b  #6,4(a2)
        bne.s   .action
        cmpi.w  #3,d7
        beq.s   .word
.action:
        cmpi.w  #3,d7
        bne.s   .dec
        cmpi.b  #3,5(a2)
        bne.s   .dec
        lea     .actions(pc),a0
.word:  lsl.w   #3,d0
        adda.w  d0,a0
        rts
.dec:   lea     cs_field,a1
        bsr     fmt_u32_dec
        lea     cs_field,a0
        rts
.opened: dc.b "OPEN",0
.closed: dc.b "CLOSED",0
.key:   dc.b "KEYHOLE",0
.mirror: dc.b "MIRROR",0
.step: dc.b "STEP",0
.off:   dc.b "OFF",0
.on:    dc.b "ON",0
.faces: dc.b "NORTH",0,0,0,"EAST",0,0,0,0,"SOUTH",0,0,0,"WEST",0,0,0,0
.actions: dc.b "OPEN",0,0,0,0,"CLOSE",0,0,0,"TOGGLE",0,0,"HOLD",0,0,0,0
        even

cp_coords:
        move.b  #'L',(a1)+
        bsr     fmt_u16_2d
        move.b  #' ',(a1)+
        move.b  #'X',(a1)+
        move.w  d1,d0
        bsr     fmt_u16_2d
        move.b  #' ',(a1)+
        move.b  #'Y',(a1)+
        move.w  d2,d0
        bsr     fmt_u16_2d
        clr.b   (a1)
        rts

; Same availability checks for hotkeys and mouse buttons.
cp_action:
        lea     cp_keys(pc),a0
        move.b  (a0,d0.w),d0
        cmpi.b  #27,d0
        beq.s   .yes
        cmpi.b  #'A',d0
        beq.s   .clean
        cmpi.b  #'V',d0
        beq.s   .mark
        cmpi.w  #11,d7
        beq.s   .no
        cmpi.b  #13,d0
        beq.s   .yes
        cmpi.b  #'E',d0
        beq.s   .yes
        cmpi.b  #'G',d0
        bne.s   .text
        tst.w   cp_target
        beq.s   .no
        rts
.text:  cmpi.b  #'T',d0
        bne.s   .inside
        cmpi.w  #2,d7
        beq.s   .clean
        cmpi.w  #7,d7
        bne.s   .no
        bra.s   .clean
.inside:
        cmpi.b  #'B',d0
        bne.s   .move
        cmpi.w  #4,d7
        beq.s   .mark
        cmpi.w  #9,d7
        bne.s   .no
.mark:  tst.b   cs_active
        beq.s   .no
        bra.s   .clean
.move:  cmpi.b  #'M',d0
        bne.s   .clean
        cmpi.w  #2,d7
        blo.s   .no
.clean: tst.w   cp_changed
        bne.s   .no
.yes:   rts
.no:    moveq   #0,d0
        rts

cp_wait:
        bsr     wait_vbl
        bsr     poll_key
        tst.l   d0
        beq.w   .mouse
        move.l  d0,d1
        swap    d1
        cmpi.b  #72,d1
        beq.w   .up
        cmpi.b  #80,d1
        beq.w   .down
        cmpi.b  #75,d1
        beq.w   .minus
        cmpi.b  #77,d1
        beq.w   .plus
        cmpi.b  #'-',d0
        beq.w   .minus
        cmpi.b  #'+',d0
        beq.w   .plus
        cmpi.b  #'a',d0
        blo.s   .key
        andi.b  #$df,d0
.key:   cmpi.b  #'C',d0
        bne.s   .rotate
        tst.w   cp_changed
        bne.w   cp_wait
        cmpi.w  #11,d7
        beq.w   cp_wait
        movea.l a4,a0
        bsr     rc_copy_ent
        bra.w   cs_exit
.rotate: cmpi.b  #'R',d0
        bne.s   .lookup
        tst.w   cp_count
        beq.w   cp_wait
        tst.w   cp_changed
        beq.w   cs_rotate
        bra.w   cp_wait
.lookup:
        cmpi.b  #'P',d0
        beq.w   cp_browse
        lea     cp_keys(pc),a0
        moveq   #10,d1
.loop:  cmp.b   (a0,d1.w),d0
        beq.s   .button
        dbf     d1,.loop
        cmpi.b  #'D',d0
        beq.w   cs_exit
        bra.w   cp_wait
.mouse: bsr     cp_click
        tst.w   d0
        beq.w   cp_wait
        bmi.w   cs_exit
        moveq   #0,d1
        move.w  mouse_y,d1
        subi.w  #29,d1
        bmi.w   cp_wait
        move.w  mouse_x,d0
        cmpi.w  #206,d0
        blo.w   .row
        cmpi.w  #305,d0
        bhs.w   cp_wait
        divu.w  #13,d1
        cmpi.w  #11,d1
        bhs.w   cp_wait
.button:
        move.w  d1,d0
        bsr     cp_action
        tst.b   d0
        beq.w   cp_wait
        bsr     cursor_restore
        cmpi.b  #27,d0
        beq.w   cs_exit
        cmpi.b  #13,d0
        beq.w   cp_apply
        cmpi.b  #'N',d0
        beq.w   cs_next
        cmpi.b  #'A',d0
        beq.w   cs_add
        cmpi.b  #'T',d0
        beq.w   cs_text
        cmpi.b  #'G',d0
        beq.w   cp_pick
        cmpi.b  #'M',d0
        beq.w   cs_mark
        cmpi.b  #'V',d0
        beq.w   cs_move
        cmpi.b  #'B',d0
        beq.w   cs_inside
        cmpi.b  #'X',d0
        beq.w   cs_delete
        bra.w   cp_number
.row:   cmpi.w  #14,d0
        blo.w   cp_wait
        cmpi.w  #200,d0
        bhs.w   cp_wait
        move.w  mouse_y,d1
        sub.w   cp_first,d1
        bmi.w   cp_browse
        divu.w  cp_pitch,d1
        cmp.w   cp_count,d1
        bhs.w   cp_wait
        move.w  d1,cp_sel
        cmpi.w  #108,d0
        blo.w   cp_render
        cmpi.w  #129,d0
        blo.s   .minus
        cmpi.w  #178,d0
        blo.w   cp_number
.plus:  moveq   #1,d5
        bra.s   .adjust
.minus: moveq   #-1,d5
.adjust:
        tst.w   cp_count
        beq.w   cp_wait
        move.w  cp_sel,d0
        bsr     cp_read
        add.w   d5,d0
        and.w   6(a2),d0
        bsr     cp_write
        bra.w   cp_render
.up:    tst.w   cp_sel
        beq.w   cp_wait
        subq.w  #1,cp_sel
        bra.w   cp_render
.down:  move.w  cp_sel,d0
        addq.w  #1,d0
        cmp.w   cp_count,d0
        bhs.w   cp_wait
        move.w  d0,cp_sel
        bra.w   cp_render

cp_number:
        move.w  cp_sel,d0
        bsr     cp_read
        cmpi.w  #1,6(a2)
        bne.s   .ask
        eori.w  #1,d0
        bsr     cp_write
        bra.w   cp_render
.ask:   lea     cs_field,a1
        bsr     fmt_u32_dec
        movea.l (a2),a0
        lea     cs_field,a1
        moveq   #5,d0
        moveq   #0,d1
        bsr     modal_text_input_s
        tst.w   d0
        beq.w   cp_render
        lea     cs_field,a0
        moveq   #0,d0
        tst.b   (a0)
        beq.w   cp_render
.digit: moveq   #0,d1
        move.b  (a0)+,d1
        subi.w  #'0',d1
        cmpi.w  #9,d1
        bhi.w   cp_render
        mulu.w  #10,d0
        add.l   d1,d0
        tst.b   (a0)
        bne.s   .digit
        moveq   #0,d1
        move.w  6(a2),d1
        cmp.l   d1,d0
        bhi.w   cp_render
        bsr     cp_write
        bra.w   cp_render
cp_write:
        move.w  6(a2),d1
        lsl.w   d4,d1
        not.w   d1
        and.w   d1,(a3)
        lsl.w   d4,d0
        or.w    d0,(a3)
        st      cp_changed
        rts

cp_apply:
        tst.w   cp_changed
        beq.w   cs_exit
        bsr     cs_backup
        move.w  cp_data,(a6)
        lea     cp_data+2,a0
        lea     2(a5),a1
        move.w  cp_bytes,d0
.loop:  move.w  (a0)+,(a1)+
        subq.w  #2,d0
        bne.s   .loop
        bsr     cs_locate
        move.b  cp_data+17,(a0)
        bra.w   cs_commit

cp_click:
        bsr     cursor_draw
        move.w  mouse_btn,d0
        move.w  prev_mbtn,d1
        move.w  d0,prev_mbtn
        not.w   d1
        and.w   d1,d0
        btst    #0,d0
        beq.s   .left
        moveq   #-1,d0
        rts
.left:  andi.w  #2,d0
        rts
cp_keys: dc.b "NAEGTMVBX",13,27
cp_add_title: dc.b "ADD TO THIS TILE",0
        even
cp_types: dc.l cp_types0,cp_types1,cp_types2,cp_types3,cp_types4,cp_types5,cp_types6,cp_types7,cp_types8,cp_types9,cp_types10,cp_types11
cp_types0: dc.b "0 DOOR",0
cp_types1: dc.b "1 TELEPORTER",0
cp_types2: dc.b "2 WALL TEXT",0
cp_types3: dc.b "3 ACTUATOR",0
cp_types4: dc.b "4 MONSTER",0
cp_types5: dc.b "5 WEAPON",0
cp_types6: dc.b "6 ARMOUR",0
cp_types7: dc.b "7 SCROLL",0
cp_types8: dc.b "8 POTION",0
cp_types9: dc.b "9 CHEST",0
cp_types10: dc.b "A MISC ITEM",0
cp_types11: dc.b "B EMPTY TILE",0
        even
cp_buttons: dc.l cp_buttons0,cp_buttons1,cp_buttons2,cp_buttons3,cp_buttons4,cp_buttons5,cp_buttons6,cp_buttons7,cp_buttons8,cp_buttons9,cp_buttons10
cp_buttons0: dc.b "N NEXT OBJECT",0
cp_buttons1: dc.b "A ADD OBJECT",0
cp_buttons2: dc.b "E EDIT VALUE",0
cp_buttons3: dc.b "G PICK TARGET",0
cp_buttons4: dc.b "T WRITE TEXT",0
cp_buttons5: dc.b "M MOVE",0
cp_buttons6: dc.b "V PLACE HERE",0
cp_buttons7: dc.b "B PUT INSIDE",0
cp_buttons8: dc.b "X REMOVE",0
cp_buttons9: dc.b "ENTER APPLY",0
cp_buttons10: dc.b "ESC BACK",0
        even
cp_lists: dc.l cp_db0,cp_db1,cp_db2,cp_db3,cp_db4,cp_db5,cp_db6,cp_db7,cp_db8,cp_db9,cp_db10
cp_db0:
        dc.l    cp_second_type
        dc.b    2,0
        dc.w    1
        dc.l    cp_ornament
        dc.b    2,1
        dc.w    15
        dc.l    cp_button
        dc.b    2,6
        dc.w    1
        dc.l    cp_chop
        dc.b    2,7
        dc.w    1
        dc.l    cp_bash
        dc.b    2,8
        dc.w    1
        dc.l    cp_east_west
        dc.b    16,3
        dc.w    1
        dc.l    cp_door_state
        dc.b    16,0
        dc.w    7
        dc.l    cp_side
        dc.b    0,14
        dc.w    3
        dc.l    0
cp_db1:
        dc.l    cp_active
        dc.b    16,3
        dc.w    1
        dc.l    cp_blue_haze
        dc.b    16,2
        dc.w    1
        dc.l    cp_rotation
        dc.b    2,10
        dc.w    3
        dc.l    cp_scope
        dc.b    2,13
        dc.w    3
        dc.l    cp_side
        dc.b    0,14
        dc.w    3
        dc.l    0
cp_db2:
        dc.l    cp_visible
        dc.b    2,0
        dc.w    1
        dc.l    cp_side
        dc.b    0,14
        dc.w    3
        dc.l    0
cp_db3:
        dc.l    cp_trigger_type
        dc.b    2,0
        dc.w    127
        dc.l    cp_value
        dc.b    2,7
        dc.w    511
        dc.l    cp_action_name
        dc.b    4,3
        dc.w    3
        dc.l    cp_delay
        dc.b    4,7
        dc.w    15
        dc.l    cp_sound
        dc.b    4,6
        dc.w    1
        dc.l    cp_invert
        dc.b    4,5
        dc.w    1
        dc.l    cp_once
        dc.b    4,2
        dc.w    1
        dc.l    cp_art_slot
        dc.b    4,12
        dc.w    15
        dc.l    cp_side
        dc.b    0,14
        dc.w    3
        dc.l    cp_target_face
        dc.b    6,4
        dc.w    3
        dc.l    0
cp_db4:
        dc.l    cp_species
        dc.b    4,8
        dc.w    255
        dc.l    cp_health_1
        dc.b    6,0
        dc.w    65535
        dc.l    cp_health_2
        dc.b    8,0
        dc.w    65535
        dc.l    cp_health_3
        dc.b    10,0
        dc.w    65535
        dc.l    cp_health_4
        dc.b    12,0
        dc.w    65535
        dc.l    cp_side
        dc.b    0,14
        dc.w    3
        dc.l    0
cp_db5:
        dc.l    cp_weapon_type
        dc.b    2,0
        dc.w    127
        dc.l    cp_charges
        dc.b    2,10
        dc.w    15
        dc.l    cp_side
        dc.b    0,14
        dc.w    3
        dc.l    0
cp_db6:
        dc.l    cp_armour_type
        dc.b    2,0
        dc.w    127
        dc.l    cp_side
        dc.b    0,14
        dc.w    3
        dc.l    0
cp_db7:
        dc.l    cp_open
        dc.b    2,10
        dc.w    1
        dc.l    cp_side
        dc.b    0,14
        dc.w    3
        dc.l    0
cp_db8:
        dc.l    cp_potion_type
        dc.b    2,8
        dc.w    127
        dc.l    cp_power
        dc.b    2,0
        dc.w    255
        dc.l    cp_side
        dc.b    0,14
        dc.w    3
        dc.l    0
cp_db9:
        dc.l    cp_side
        dc.b    0,14
        dc.w    3
        dc.l    0
cp_db10:
        dc.l    cp_item_type
        dc.b    2,0
        dc.w    127
        dc.l    cp_subtype
        dc.b    2,14
        dc.w    3
        dc.l    cp_side
        dc.b    0,14
        dc.w    3
        dc.l    0
cp_second_type: dc.b "SECOND TYPE",0
cp_ornament: dc.b "ORNAMENT",0
cp_button: dc.b "BUTTON",0
cp_chop: dc.b "CHOP",0
cp_bash: dc.b "BASH",0
cp_east_west: dc.b "EAST WEST",0
cp_door_state: dc.b "DOOR STATE",0
cp_side: dc.b "SIDE",0
cp_active: dc.b "ACTIVE",0
cp_blue_haze: dc.b "BLUE HAZE",0
cp_rotation: dc.b "ROTATION",0
cp_scope: dc.b "SCOPE",0
cp_visible: dc.b "VISIBLE",0
cp_trigger_type: dc.b "TRIGGER TYPE",0
cp_value: dc.b "VALUE",0
cp_action_name: dc.b "ACTION",0
cp_delay: dc.b "DELAY",0
cp_sound: dc.b "SOUND",0
cp_invert: dc.b "INVERT",0
cp_once: dc.b "ONCE",0
cp_art_slot: dc.b "ART SLOT",0
cp_target_face: dc.b "TARGET FACE",0
cp_species: dc.b "SPECIES",0
cp_health_1: dc.b "HEALTH 1",0
cp_health_2: dc.b "HEALTH 2",0
cp_health_3: dc.b "HEALTH 3",0
cp_health_4: dc.b "HEALTH 4",0
cp_weapon_type: dc.b "WEAPON TYPE",0
cp_charges: dc.b "CHARGES",0
cp_armour_type: dc.b "ARMOUR TYPE",0
cp_open: dc.b "OPEN",0
cp_potion_type: dc.b "POTION TYPE",0
cp_power: dc.b "POWER",0
cp_item_type: dc.b "ITEM TYPE",0
cp_subtype: dc.b "SUBTYPE",0
        even
        section bss
        even
cp_data: ds.b 18
cp_bytes: ds.w 1
cp_list: ds.l 1
cp_first: ds.w 1
cp_pitch: ds.w 1
cp_count: ds.w 1
cp_sel: ds.w 1
cp_changed: ds.w 1
cp_target: ds.w 1
cp_db: ds.w 1

        section text
; Teleporter: 5+5 coordinate bits and a separate 6-bit level.
; Remote actuator: preserve face and low nibble, stay on source level.
cp_decode:
        move.w  eu_lvl,d0
        move.w  cp_data+6,d1
        lsr.w   #6,d1
        cmpi.w  #1,d7
        bne.s   .xy
        moveq   #0,d0
        move.b  cp_data+4,d0
        andi.w  #63,d0
        move.w  cp_data+2,d1
.xy:    move.w  d1,d2
        lsr.w   #5,d2
        andi.w  #31,d2
        andi.w  #31,d1
        rts

; Borrow the normal editor viewport, camera and wire renderer. No paint
; commands are dispatched while picking. Restore the source on both exits.
cp_pick:
        movem.l d6-d7/a4-a6,-(sp)
        move.l  eu_lvl,-(sp)
        move.l  eu_cam_y,-(sp)
        move.w  eu_cur_y,-(sp)
        move.w  eu_lvl,eu_wire_lvl
        move.w  eu_cur_x,eu_wire_x
        move.w  eu_cur_y,eu_wire_y
        move.w  #1,eu_wire_mode
        bsr     cp_decode
        cmp.w   ed_n_lvl,d0
        bhs.s   .draw
        move.w  d0,eu_lvl
        move.w  d1,eu_cur_x
        move.w  d2,eu_cur_y
.draw:  bsr     cursor_restore
        bsr     eu_clamp_cursor
        bsr     eu_ensure_cursor_vis
        bsr     eu_clamp_cam
        bsr     eu_draw_all
        ; Four bright corners are visible even on striped stair treads.
        move.w  eu_cur_x,d0
        sub.w   eu_cam_x,d0
        lsl.w   #4,d0
        move.w  eu_cur_y,d1
        sub.w   eu_cam_y,d1
        lsl.w   #4,d1
        addi.w  #12,d1
        moveq   #4,d2
        moveq   #4,d3
        moveq   #12,d4
        bsr     gfx_fill_rect
        addi.w  #12,d0
        bsr     gfx_fill_rect
        addi.w  #12,d1
        bsr     gfx_fill_rect
        subi.w  #12,d0
        bsr     gfx_fill_rect
        move.w  #240,d0
        moveq   #12,d1
        moveq   #80,d2
        move.w  #176,d3
        moveq   #2,d4
        bsr     gfx_fill_rect
        move.w  #246,d0
        moveq   #20,d1
        moveq   #14,d2
        bsr     eu_overview
        lea     .target(pc),a0
        bsr     gfx_draw_str
        moveq   #0,d5
.btn:   cmpi.w  #2,d5
        bhs.s   .button
        cmpi.w  #1,cp_db
        bne.s   .next
.button:
        move.w  d5,d1
        mulu.w  #11,d1
        addi.w  #29,d1
        move.w  #244,d0
        moveq   #72,d2
        moveq   #10,d3
        moveq   #4,d4
        cmpi.w  #2,d5
        bne.s   .fill
        moveq   #11,d4
.fill:  bsr     gfx_fill_rect
        addq.w  #3,d0
        addq.w  #1,d1
        moveq   #15,d2
        lea     .buttons(pc),a0
        move.w  d5,d3
        lsl.w   #2,d3
        movea.l (a0,d3.w),a0
        bsr     gfx_draw_str
.next:  addq.w  #1,d5
        cmpi.w  #4,d5
        blo.s   .btn
        moveq   #0,d0
        move.w  #188,d1
        move.w  #320,d2
        moveq   #12,d3
        moveq   #2,d4
        bsr     gfx_fill_rect
        lea     cs_field,a1
        move.w  eu_lvl,d0
        move.w  eu_cur_x,d1
        move.w  eu_cur_y,d2
        bsr     cp_coords
        lea     .help(pc),a0
        bsr     copy_cstr
        lea     cs_field,a0
        moveq   #4,d0
        move.w  #190,d1
        moveq   #15,d2
        bsr     gfx_draw_str
        bsr     cursor_draw
        move.w  mouse_btn,prev_mbtn
.wait:  bsr     wait_vbl
        bsr     poll_key
        tst.l   d0
        beq.s   .mouse
        swap    d0
        cmpi.b  #1,d0
        beq.w   .cancel
        cmpi.b  #28,d0
        beq.w   .use
        cmpi.b  #26,d0
        beq.w   .prev
        cmpi.b  #27,d0
        beq.w   .after
        cmpi.b  #75,d0
        beq.w   .west
        cmpi.b  #72,d0
        beq.w   .north
        cmpi.b  #77,d0
        beq.w   .east
        cmpi.b  #80,d0
        bne.s   .wait
        addq.w  #1,eu_cur_y
        bra.w   .draw
.mouse: bsr     cp_click
        tst.w   d0
        beq.s   .wait
        bmi.w   .cancel
        move.w  mouse_x,d0
        move.w  mouse_y,d1
        cmpi.w  #240,d0
        bhs.s   .sidebar
        subi.w  #12,d1
        cmpi.w  #176,d1
        bhs.s   .wait
        lsr.w   #4,d0
        lsr.w   #4,d1
        add.w   eu_cam_x,d0
        add.w   eu_cam_y,d1
        move.w  eu_lvl,d2
        lea     ed_w,a0
        cmp.b   (a0,d2.w),d0
        bhs.w   .wait
        lea     ed_h,a0
        cmp.b   (a0,d2.w),d1
        bhs.w   .wait
        move.w  d0,eu_cur_x
        move.w  d1,eu_cur_y
        bra.w   .draw
.sidebar:
        cmpi.w  #78,d1
        blo.s   .controls
        move.w  d0,d2
        move.w  d1,d3
        bsr     eu_jump
        bra.w   .draw
.controls:
        subi.w  #29,d1
        cmpi.w  #44,d1
        bhs.w   .wait
        cmpi.w  #11,d1
        blo.s   .prev
        cmpi.w  #22,d1
        blo.s   .after
        cmpi.w  #33,d1
        blo.s   .use
        bra.w   .cancel
.west:  tst.w   eu_cur_x
        beq.w   .wait
        subq.w  #1,eu_cur_x
        bra.w   .draw
.east:  addq.w  #1,eu_cur_x
        bra.w   .draw
.north: tst.w   eu_cur_y
        beq.w   .wait
        subq.w  #1,eu_cur_y
        bra.w   .draw
.prev:  moveq   #-1,d0
        bra.s   .floor
.after: moveq   #1,d0
.floor: cmpi.w  #1,cp_db
        bne.w   .wait
        add.w   eu_lvl,d0
        cmp.w   ed_n_lvl,d0
        bhs.w   .wait
        move.w  d0,eu_lvl
        bra.w   .draw
.use:   move.w  eu_cur_y,d0
        lsl.w   #5,d0
        or.w    eu_cur_x,d0
        cmpi.w  #1,cp_db
        bne.s   .wire
        andi.w  #$fc00,cp_data+2
        or.w    d0,cp_data+2
        andi.b  #$c0,cp_data+4
        move.w  eu_lvl,d0
        or.b    d0,cp_data+4
        bra.s   .done
.wire:  lsl.w   #6,d0
        andi.w  #$003f,cp_data+6
        or.w    d0,cp_data+6
.done:  st      cp_changed
.cancel:
        clr.w   eu_wire_mode
        move.w  (sp)+,eu_cur_y
        move.l  (sp)+,eu_cam_y
        move.l  (sp)+,eu_lvl
        movem.l (sp)+,d6-d7/a4-a6
        bra.w   cp_render
.buttons: dc.l .back,.forward,.apply,.escape
.target: dc.b "PICK TARGET",0
.back: dc.b "[ PREV LVL",0
.forward: dc.b "] NEXT LVL",0
.apply: dc.b "ENTER USE",0
.escape: dc.b "ESC CANCEL",0
.help: dc.b "   CLICK OR ARROWS TO AIM   ENTER USE",0
        even

; Use the same item vocabulary as the ordinary editor and dungeon builder.
; Unknown IDs stay numeric. The text preview is never used as input data.
cp_details:
        cmpi.w  #11,d7
        beq.w   .out
        move.w  cp_count,d1
        mulu.w  cp_pitch,d1
        addi.w  #37,d1
        cmpi.w  #150,d1
        bhs.w   .out
        moveq   #18,d0
        moveq   #2,d2
        cmpi.w  #2,d7
        beq.s   .sign
        cmpi.w  #7,d7
        bne.s   .item
        move.w  cp_data+2,d3
        andi.w  #1023,d3
        lsl.w   #2,d3
        movea.l dio_db_ptrs+8,a0
        move.w  2(a0,d3.w),d3
        bra.s   .text
.sign:  move.w  cp_data+2,d3
.text:  lsr.w   #3,d3
        cmp.w   dio_txt_wc,d3
        bhs.w   .out
        movem.l d0-d1,-(sp)
        movea.l dio_txt_ptr,a0
        move.w  d3,d0
        lea     cs_field,a1
        moveq   #30,d1
        bsr     dun_text_decode
        movem.l (sp)+,d0-d1
        lea     cs_field,a0
        bra.w   gfx_draw_str
.item:  cmpi.w  #9,d7
        bne.w   .out
.inventory:
        lea     .inside(pc),a0
        lea     cs_field,a1
        bsr     copy_cstr
        moveq   #0,d0
        move.w  dio_ent_hi,d3
        lea     ed_ents,a0
.child: cmp.w   ENT_CHEST_ID(a0),d6
        bne.s   .skip
        addq.w  #1,d0
.skip:  lea     ED_ENT_SZ(a0),a0
        subq.w  #1,d3
        bne.s   .child
        bsr     fmt_u32_dec
        lea     cs_field,a0
        moveq   #18,d0
        bra.w   gfx_draw_str
.out:   rts
.inside: dc.b "ITEMS INSIDE  ",0
        even

cp_browse:
        bsr     pal_group
        beq.w   cp_wait
        moveq   #0,d0
        bsr     cp_read
        bsr     pal_pick
        tst.w   d0
        bmi.w   cp_render
        bsr     cp_write
        clr.w   cp_sel
        bra.w   cp_render
