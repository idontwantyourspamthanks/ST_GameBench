; Packed CSB edits. cs_rows[i] points at a record, cs_links[i] at the
; unique word owning it (tile head, previous record or inventory head).
; Never retain either pointer across an insertion or re-import.
cs_inspect:
        movem.l d0-d7/a0-a6,-(sp)
        bsr     cursor_restore
        moveq   #0,d6
cs_page:  bsr     cursor_restore
        lea     ed_ents,a4
        move.w  d6,d0
        mulu.w  #ED_ENT_SZ,d0
        adda.l  d0,a4
.find:  cmp.w   dio_ent_hi,d6
        bhs.w   .empty
        move.w  eu_lvl,d0
        cmp.b   ENT_LVL(a4),d0
        bne.s   .next
        move.w  eu_cur_x,d0
        cmp.b   ENT_X(a4),d0
        bne.s   .next
        move.w  eu_cur_y,d0
        cmp.b   ENT_Y(a4),d0
        beq.s   .found
.next:  addq.w  #1,d6
        lea     ED_ENT_SZ(a4),a4
        bra.s   .find
.empty: tst.w   cs_wrap
        bne.s   .blank
        st      cs_wrap
        moveq   #0,d6
        bra.w   cs_page
.blank: moveq   #11,d7
        bra.w   cs_card
.found: clr.w   cs_wrap
        move.w  d6,d0
        lsl.w   #2,d0
        lea     cs_rows,a0
        movea.l (a0,d0.w),a5
        lea     cs_links,a0
        movea.l (a0,d0.w),a6
        moveq   #0,d7
        move.b  ENT_DB(a4),d7
        bra.w   cs_card
cs_next:
        addq.w  #1,d6
        bra.w   cs_page
        include "csb_properties.s"
        section text
cs_rotate:
        bsr     cs_backup
        addi.w  #$4000,(a6)
        bra.w   cs_commit

; Replace text by appending a string. Never overwrite shared packed words.
cs_text:
        cmpi.w  #2,d7
        beq.s   .ask
        cmpi.w  #7,d7
        bne.w   cs_invalid
        move.w  2(a5),d0
        andi.w  #1023,d0
        lsl.w   #2,d0
        movea.l dio_db_ptrs+8,a5
        adda.w  d0,a5
.ask:   lea     .prompt(pc),a0
        lea     cs_field,a1
        clr.b   (a1)
        moveq   #36,d0
        moveq   #1,d1
        bsr     modal_text_input_s
        tst.w   d0
        beq.w   cs_exit
        bsr     cs_backup
        lea     cs_field,a0
        lea     cs_encoded,a1
        bsr     dun_text_encode
        andi.l  #$ffff,d0              ; encoder returns a word, insertion uses long
        move.w  dio_txt_wc,d1
        lsl.w   #3,d1
        andi.w  #7,2(a5)
        or.w    d1,2(a5)
        add.w   d0,ed_io_buf+6
        add.w   d0,d0
        movea.l dio_db_ptrs,a0
        bsr     cs_insert
        lea     cs_encoded,a1
.copy:  move.w  (a1)+,(a0)+
        subq.w  #2,d0
        bne.s   .copy
        bra.w   cs_commit
.prompt: dc.b "NEW TEXT   / FOR NEXT LINE",0
        even

; Find packed tile, column and head insertion point for a4 = entity.
; Returns a0=tile, a1=column, a2=head. No reliance on stale pip indices.
cs_locate:
        moveq   #0,d0
        move.b  ENT_LVL(a4),d0
        movea.l dio_descs_ptr,a0
        movea.l dio_col_ptr,a1
        lea     ed_w,a2
        moveq   #0,d1
        move.w  d0,d2
        bra.s   .test
.level: move.b  (a2)+,d1
        adda.w  d1,a1
        adda.w  d1,a1
        lea     16(a0),a0
.test:  dbf     d2,.level
        lea     ed_h,a2
        move.b  (a2,d0.w),d1
        moveq   #0,d2
        move.b  ENT_X(a4),d2
        adda.w  d2,a1
        adda.w  d2,a1
        mulu.w  d2,d1
        add.w   (a0),d1
        movea.l dio_map_ptr,a0
        adda.w  d1,a0
        movea.l dio_obj_ptr,a2
        adda.w  (a1),a2
        adda.w  (a1),a2
        moveq   #0,d2
        move.b  ENT_Y(a4),d2
        bra.s   .yt
.row:   btst    #4,(a0)+
        beq.s   .yt
        addq.l  #2,a2
.yt:    dbf     d2,.row
        rts

; Link at destination in database order. Keep existing peers in order.
; d4 = oid, a5 = record. cs_locate uses only d0-d2/a0-a2.
cs_place:
        lea     cs_dest,a4
        move.b  eu_lvl+1,ENT_LVL(a4)
        move.b  eu_cur_x+1,ENT_X(a4)
        move.b  eu_cur_y+1,ENT_Y(a4)
        bsr     cs_locate
        cmpi.w  #4,d7
        bhi.s   .tile
        cmpi.w  #2,d7
        beq.s   .tile
        cmpi.w  #3,d7
        beq.s   .tile
        move.b  (a0),d0
        andi.b  #$e0,d0
        cmpi.b  #$20,d0
        bne.w   cs_rollback
        cmpi.w  #4,eu_lvl
        bne.s   .tile
        cmpi.w  #22,eu_cur_x
        bne.s   .tile
        cmpi.w  #18,eu_cur_y
        beq.w   cs_rollback
.tile:  btst    #4,(a0)
        bne.s   .chain
        move.w  cs_heads,d0
        cmp.w   dio_obj_wc,d0
        bhs.w   cs_rollback
        bset    #4,(a0)
        movea.l dio_txt_ptr,a3
        subq.l  #2,a3
.shift: cmpa.l  a2,a3
        bls.s   .head
        move.w  -(a3),2(a3)
        bra.s   .shift
.head:  move.w  #$fffe,(a2)
        addq.w  #1,cs_heads
.col:   addq.l  #2,a1
        cmpa.l  dio_obj_ptr,a1
        bhs.s   .chain
        addq.w  #1,(a1)
        bra.s   .col
.chain: move.w  (a2),d0
        cmpi.w  #$fffe,d0
        bhs.s   cs_link
        move.w  d0,d1
        lsr.w   #8,d1
        lsr.w   #2,d1
        andi.w  #15,d1
        cmp.w   d7,d1
        bhi.s   cs_link
        cmpi.w  #4,d7
        bne.s   .follow
        cmp.w   d7,d1
        beq.w   cs_rollback
.follow:
        andi.w  #1023,d0
        lea     db_rec_sizes,a3
        moveq   #0,d2
        move.b  (a3,d1.w),d2
        mulu.w  d2,d0
        lsl.w   #2,d1
        lea     dio_db_ptrs,a3
        movea.l (a3,d1.w),a2
        adda.w  d0,a2
        bra.s   .chain
cs_link:
        move.w  (a2),(a5)
        move.w  d4,(a2)
        bra.w   cs_finish

cs_add:
        lea     cp_add_title(pc),a0
        lea     cp_types(pc),a1
        moveq   #11,d0
        bsr     modal_pick_list
        tst.w   d0
        bmi.w   cs_exit
        move.w  d0,d7
        clr.w   pal_choice
        bsr     pal_group
        beq.s   .no_type
        moveq   #-1,d0
        bsr     pal_pick
        cmpi.w  #-2,d0
        beq.w   cs_no_group
        tst.w   d0
        bmi.w   cs_exit
        move.w  d0,pal_choice
.no_type:
        clr.w   rc_pasting
cs_allocate:
        clr.w   rc_side
        move.w  d7,d0
        add.w   d0,d0
        lea     ed_io_buf+12,a1
        move.w  (a1,d0.w),d4
        cmpi.w  #1024,d4
        bhs.w   cs_full
        bsr     cs_backup
        addq.w  #1,(a1,d0.w)
        add.w   d0,d0
        lea     dio_db_ptrs+4,a1
        movea.l (a1,d0.w),a5
        move.w  d7,d0
        ror.w   #6,d0
        or.w    d0,d4
        ; Place before inserting the row. Use staging memory for its link.
        move.l  a5,cs_new
        lea     cs_record,a5
        clr.l   (a5)
        clr.l   4(a5)
        clr.l   8(a5)
        clr.l   12(a5)
        tst.w   rc_pasting
        beq.s   .fresh
        lea     rc_items,a0
        move.b  ENT_SIDE(a0),rc_side+1
        move.w  rc_side,d0
        ror.w   #2,d0
        or.w    d0,d4
        lea     ENT_W2(a0),a0
        lea     2(a5),a1
        moveq   #6,d0
.clone: move.w  (a0)+,(a1)+
        dbf     d0,.clone
        cmpi.w  #7,d7
        bne.w   cs_place
        move.w  dio_db_cnt+4,d0
        cmpi.w  #1024,d0
        bhs.w   cs_rollback
        or.w    d0,2(a5)
        bra.w   cs_place
.fresh:
        move.w  pal_choice,2(a5)
        cmpi.w  #8,d7
        bne.s   .normal
        move.b  pal_choice+1,2(a5)
        move.b  #120,3(a5)
.normal:
        cmpi.w  #2,d7
        bne.s   .scroll
        move.w  #1,2(a5)
.scroll:
        cmpi.w  #7,d7
        bne.s   .other
        move.w  dio_db_cnt+4,d0
        ori.w   #$400,d0
        move.w  d0,2(a5)
.other: cmpi.w  #4,d7
        beq.w   cs_monster
        cmpi.w  #9,d7
        bne.s   .go
.parent: move.w  #$fffe,2(a5)
.go:    bra.w   cs_place

        even
; Seed a new group from the first resident species and stats. Never
; copy its possessions. Imported level graphics lists remain immutable.
cs_monster:
        lea     ed_ents,a0
        move.w  dio_ent_hi,d0
        move.w  eu_lvl,d1
.loop:  cmpi.b  #4,ENT_DB(a0)
        bne.s   .next
        cmp.b   ENT_LVL(a0),d1
        bne.s   .next
        move.w  pal_choice,d2
        cmp.b   ENT_W4(a0),d2
        beq.s   .copy
.next:  lea     ED_ENT_SZ(a0),a0
        subq.w  #1,d0
        bne.s   .loop
        bra.w   cs_rollback
.copy:  move.w  #$fffe,2(a5)
        move.l  ENT_W4(a0),4(a5)
        move.l  ENT_W8(a0),8(a5)
        move.l  ENT_W12(a0),12(a5)
        bra.w   cs_place

cs_finish:
        tst.l   cs_new
        beq.w   cs_commit
        cmpi.w  #1,d7
        bhi.s   .insert
        ; New doors and teleporters require bare floor, now with head.
        bsr     cs_locate
        cmpi.b  #$30,(a0)
        bne.w   cs_rollback
        cmpi.w  #$fffe,(a5)
        bne.w   cs_rollback
        move.b  #$94,(a0)
        tst.w   d7
        beq.s   .insert
        move.b  #$b0,(a0)
.insert:
        lea     db_rec_sizes,a0
        moveq   #0,d0
        move.b  (a0,d7.w),d0
        movea.l cs_new,a0
        bsr     cs_insert
.copy:  move.w  (a5)+,(a0)+
        subq.w  #2,d0
        bne.s   .copy
        ; Each new scroll needs its own DB2 record. DB3 still starts at
        ; its old address because the first insertion was in DB7.
        cmpi.w  #7,d7
        bne.w   cs_commit
        moveq   #4,d0
        movea.l dio_db_ptrs+12,a0
        bsr     cs_insert
        move.l  #$fffe0001,(a0)
        tst.w   rc_pasting
        beq.s   .blank
        move.w  rc_items+ENT_TXT_IDX,2(a0)
.blank: addq.w  #1,ed_io_buf+16
        bra.w   cs_commit

cs_mark:
        cmpi.w  #2,d7
        blo.w   cs_invalid
        move.w  d6,cs_marked
        st      cs_active
        lea     .msg(pc),a0
        bra.w   cs_status
.msg:   dc.b "I AT TARGET THEN V TILE OR B INSIDE OWNER",0
        even
cs_inside:
        cmpi.w  #4,d7
        beq.s   .ok
        cmpi.w  #9,d7
        bne.w   cs_invalid
.ok:    lea     2(a5),a3
        bra.s   cs_source
cs_move:
        suba.l  a3,a3
cs_source:
        tst.b   cs_active
        beq.w   cs_invalid
        move.w  cs_marked,d0
        mulu.w  #ED_ENT_SZ,d0
        lea     ed_ents,a4
        adda.l  d0,a4
        moveq   #0,d7
        move.b  ENT_DB(a4),d7
        move.w  cs_marked,d0
        lsl.w   #2,d0
        lea     cs_rows,a0
        movea.l (a0,d0.w),a5
        lea     cs_links,a0
        movea.l (a0,d0.w),a6
        move.w  (a6),d4
        cmpa.w  #0,a3
        beq.s   .tile
        cmpi.w  #5,d7
        blo.w   cs_invalid
        cmpi.w  #9,d7                  ; no recursive chests
        beq.w   cs_invalid
        bsr     cs_backup
        bsr     cs_detach
        movea.l a3,a2
        bra.w   cs_link
.tile:  bsr     cs_backup
        bsr     cs_detach
        bra.w   cs_place

cs_delete:
        cmpi.w  #4,d7
        beq.s   .parent
        cmpi.w  #9,d7
        bne.s   .ask
.parent: cmpi.w #$fffe,2(a5)
        bne.w   cs_invalid
.ask:   lea     .prompt(pc),a0
        lea     cs_field,a1
        clr.b   (a1)
        moveq   #1,d0
        moveq   #0,d1
        bsr     modal_text_input_s
        cmpi.b  #'Y',cs_field
        bne.w   cs_exit
        tst.w   d0
        beq.w   cs_exit
        bsr     cs_backup
        bsr     cs_detach
        ; Retain the orphaned row, including any scroll target.
        move.w  #$fffe,(a5)
        cmpi.w  #1,d7
        bhi.w   cs_commit
        bsr     cs_locate
        andi.b  #$10,(a0)
        ori.b   #$20,(a0)
        bra.w   cs_commit
.prompt: dc.b "REMOVE OBJECT? TYPE Y AND ENTER",0
        even

cs_detach:
        move.w  (a5),(a6)
        cmpi.w  #$fffe,(a6)
        blo.s   .done
        cmpa.l  dio_obj_ptr,a6
        blo.s   .done
        cmpa.l  dio_txt_ptr,a6
        bhs.s   .done
        bsr     cs_locate
        bclr    #4,(a0)
        subq.w  #1,cs_heads
.shift: addq.l  #2,a2
        cmpa.l  dio_txt_ptr,a2
        bhs.s   .tail
        move.w  (a2),-2(a2)
        bra.s   .shift
.tail:  move.w  #$ffff,-2(a2)
.col:   addq.l  #2,a1
        cmpa.l  dio_obj_ptr,a1
        bhs.s   .done
        subq.w  #1,(a1)
        bra.s   .col
.done:  rts

; Insert d0 bytes at a0, copying backwards (file size may be odd).
cs_insert:
        move.l  dio_file_len,d1
        lea     ed_io_buf,a1
        adda.l  d1,a1
        add.l   d0,d1
        cmpi.l  #ED_MAX_DUN_SZ,d1
        bhi.s   .overflow
        move.l  d1,dio_file_len
        lea     (a1,d0.w),a2
.loop:  cmpa.l  a0,a1
        bls.s   .done
        move.b  -(a1),-(a2)
        bra.s   .loop
.done:  rts
.overflow:
        addq.l  #4,sp
        bra     cs_rollback
cs_backup:
        movem.l d0-d2/a0-a1,-(sp)
        clr.l   cs_new
        bsr     csb_store_tiles
        tst.l   d0
        bgt.s   .ready
        movem.l (sp)+,d0-d2/a0-a1
        addq.l  #4,sp
        bra.w   cs_invalid
.ready: move.l  d0,cs_length
        lea     ed_io_buf,a0
        lea     csb_probe,a1
        bsr.s   cs_copy
        movem.l (sp)+,d0-d2/a0-a1
        rts
cs_copy:
        subq.w  #1,d0
.loop:  move.b  (a0)+,(a1)+
        dbf     d0,.loop
        rts
cs_commit:
        lea     ed_io_buf,a0
        move.l  dio_file_len,d0
        bsr     dun_load_buf
        tst.l   d0
        bne.s   cs_rollback
        tst.w   ed_terrain
        beq.s   cs_rollback
        bsr     cs_remember
        bsr     rc_added
        st      ed_dirty
        clr.b   cs_active
        lea     .ok(pc),a0
        bra.w   cs_status
.ok:    dc.b "OBJECT UPDATED   S SAVE COPY",0
        even
cs_rollback:
        lea     csb_probe,a0
        lea     ed_io_buf,a1
        move.l  cs_length,d0
        bsr     cs_copy
        lea     ed_io_buf,a0
        move.l  cs_length,d0
        bsr     dun_load_buf
cs_invalid:
        lea     .err(pc),a0
        bra.w   cs_status
.err:   dc.b "INVALID EDIT OR LIMIT   NO CHANGE",0
        even
cs_no_group:
        lea     .empty(pc),a0
        bra.w   cs_status
.empty: dc.b "NO RESIDENT MONSTER TO COPY HERE",0
        even
cs_full:
        lea     .full(pc),a0
        bra.w   cs_status
.full:  dc.b "DATABASE FULL   1024 RECORD LIMIT",0
        even
cs_status:
        bsr     et_set_status
cs_exit:
        clr.w   rc_pasting
        bsr     cursor_restore
        bsr     pal_restore
        move.w  mouse_btn,prev_mbtn
        clr.w   cs_wrap
        movem.l (sp)+,d0-d7/a0-a6
        rts
        section bss
        even
cs_length: ds.l 1
cs_new: ds.l 1
cs_incoming: ds.l 1
cs_heads: ds.w 1
cs_marked: ds.w 1
cs_active: ds.w 1
cs_wrap: ds.w 1
cs_dest: ds.b ED_ENT_SZ
cs_record: ds.b 16
cs_field: ds.b 64
cs_encoded: ds.w 100
cs_rows: ds.l ED_BIG_ENTS
cs_links: ds.l ED_BIG_ENTS
cs_seen: ds.b 16384

; Keep rollback separate from user history. A failed edit must not evict
; the last successful change. A second Z exchanges the two images again.
; Eight complete images. Head points to the next write (first redo).
; Swap on traversal, so undo and redo share the same memory budget.
CS_DEPTH equ 8
cs_history: ds.b ED_MAX_DUN_SZ*CS_DEPTH
cs_hist_len: ds.l CS_DEPTH
cs_head: ds.w 1
cs_past: ds.w 1
cs_future: ds.w 1
cs_stroke: ds.w 1
        section text
cs_slot:
        move.w  cs_head,d1
        lea     cs_hist_len,a2
        lsl.w   #2,d1
        adda.w  d1,a2
        lea     cs_history,a1
        move.w  cs_head,d1
        mulu.w  #ED_MAX_DUN_SZ,d1
        adda.l  d1,a1
        rts
cs_advance:
        addq.w  #1,cs_head
        andi.w  #CS_DEPTH-1,cs_head
        rts
cs_remember:
        move.l  cs_length,d0
        lea     csb_probe,a0
cs_push:
        bsr     cs_slot
        move.l  d0,(a2)
        bsr     cs_copy
        clr.w   cs_future
        cmpi.w  #CS_DEPTH,cs_past
        bhs.s   cs_advance
        addq.w  #1,cs_past
        bra.s   cs_advance

cs_paint_begin:
        tst.w   cs_stroke
        bne.s   .out
        movem.l d0-d2/a0-a2,-(sp)
        bsr     csb_store_tiles
        tst.l   d0
        ble.s   .restore
        lea     ed_io_buf,a0
        bsr     cs_push
        st      cs_stroke
.restore:
        movem.l (sp)+,d0-d2/a0-a2
.out:   rts

cs_undo:
        moveq   #0,d3
        move.w  cs_past,d0
        bra.s   cs_traverse
cs_redo:
        moveq   #1,d3
        move.w  cs_future,d0
cs_traverse:
        tst.w   d0
        beq.w   .none
        bsr     csb_store_tiles
        tst.l   d0
        ble.w   .none
        move.l  d0,cs_length
        lea     ed_io_buf,a0
        lea     csb_probe,a1
        bsr     cs_copy
        tst.w   d3
        bne.s   .swap
        subq.w  #1,cs_head
        andi.w  #CS_DEPTH-1,cs_head
.swap:  bsr     cs_slot
        move.l  (a2),d0
        movea.l a1,a0
        lea     ed_io_buf,a1
        bsr     cs_copy
        bsr     cs_slot
        move.l  (a2),-(sp)
        move.l  cs_length,d0
        move.l  d0,(a2)
        lea     csb_probe,a0
        bsr     cs_copy
        tst.w   d3
        bne.s   .redo
        subq.w  #1,cs_past
        addq.w  #1,cs_future
        bra.s   .load
.redo:  bsr     cs_advance
        addq.w  #1,cs_past
        subq.w  #1,cs_future
.load:  move.l  (sp)+,d0
        lea     ed_io_buf,a0
        bsr     dun_load_buf
        bsr     rc_prune
        st      ed_dirty
        clr.b   cs_active
        clr.w   cs_stroke
        lea     .done(pc),a0
        bra.s   .status
.none:  lea     .empty(pc),a0
.status: bra.w  et_set_status
.done:  dc.b "RESTORED   Z UNDO   Y REDO",0
.empty: dc.b "NO MORE HISTORY",0
        even
