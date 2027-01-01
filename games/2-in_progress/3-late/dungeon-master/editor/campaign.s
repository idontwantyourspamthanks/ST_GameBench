; Campaign shelf. Never open a save or exploration file for writing.
; DMN1 = four 20-character labels with individual NUL terminators.
CM_LEN equ 4+4*21
cm_names:
        bsr     cm_drive
        lea     pv_path,a0
        tst.w   lnch_sel
        bne.s   .base
        lea     .dm(pc),a0
.base:  lea     ed_cur_path,a1
        jsr     strip_ext
        lea     .ext(pc),a0
        jsr     copy_cstr
        jsr     critic_on
        lea     cm_labels,a0
        moveq   #CM_LEN-1,d0
.zero:  clr.b   (a0)+
        dbf     d0,.zero
        clr.w   -(sp)
        pea     ed_cur_path
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        cmpi.l  #-33,d0
        bne.s   .exists
        move.l  #'DMN1',cm_labels
        bra.s   .ready
.exists:
        tst.l   d0
        bmi.w   .invalid
        move.w  d0,d7
        pea     cm_labels
        move.l  #CM_LEN+1,-(sp)
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d6
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        tst.l   d0
        bmi.w   .invalid
        cmpi.l  #CM_LEN,d6
        bne.w   .invalid
        cmpi.l  #'DMN1',cm_labels
        bne.w   .invalid
        lea     cm_labels+24,a0
        moveq   #3,d0
.check: tst.b   (a0)
        bne.w   .invalid
        lea     21(a0),a0
        dbf     d0,.check
.ready: jsr     cm_read_summaries
        jsr     critic_off
        moveq   #0,d7
.loop:  bsr     cm_row
        move.w  d7,d0
        add.w   d0,d0
        lea     pv_slots+7,a0
        move.b  (a0,d0.w),d1
        lea     .empty(pc),a0
        cmpi.b  #'-',d1
        beq.s   .label
        lea     .error(pc),a0
        cmpi.b  #'?',d1
        beq.s   .label
        lea     .saved(pc),a0
.label: jsr     copy_cstr
        move.w  d7,d0
        mulu.w  #21,d0
        lea     cm_labels+4,a0
        adda.w  d0,a0
        tst.b   (a0)
        bne.s   .named
        lea     .unnamed(pc),a0
.named: jsr     copy_cstr
        lea     cm_rows,a0
        lea     cm_slots,a1
        move.w  d7,d0
        lsl.w   #2,d0
        move.l  (a0,d0.w),(a1,d0.w)
        addq.w  #1,d7
        cmpi.w  #4,d7
        blo.s   .loop
        lea     .help(pc),a0
        bsr     cm_help
        lea     .title(pc),a0
        lea     cm_slots,a1
        moveq   #4,d0
        jsr     modal_pick_list
        tst.w   d0
        bmi.w   cm_cancel
        move.w  d0,-(sp)
        jsr     lnch_draw_all
        move.w  (sp)+,d0
        move.w  d0,d1
        addi.b  #'1',d1
        move.b  d1,.prompt+10
        mulu.w  #21,d0
        lea     cm_labels+4,a1
        adda.w  d0,a1
        lea     .prompt(pc),a0
        moveq   #20,d0
        moveq   #2,d1
        jsr     modal_text_input_s
        tst.w   d0
        beq.w   cm_cancel
        lea     cm_labels,a0
        lea     ed_io_buf,a1
        moveq   #CM_LEN/4-1,d0
.publish: move.l (a0)+,(a1)+
        dbf     d0,.publish
        moveq   #CM_LEN,d4
        moveq   #'N',d0
        jsr     eu_publish_as
        tst.l   d0
        bmi.w   cm_error
        lea     .ok(pc),a0
        bra.w   cm_report
.invalid:
        jsr     critic_off
        lea     .bad(pc),a0
        bra.w   cm_report
.dm:    dc.b "FILES\DMGAME.DAT",0
.ext:   dc.b ".NAM",0
.saved: dc.b "SAVE  ",0
.empty: dc.b "FREE  ",0
.error: dc.b "ERR   ",0
.unnamed: dc.b "-",0
.title: dc.b "SAVE SLOTS   SELECT TO NAME",0
.prompt: dc.b "NAME SLOT 1   BLANK CLEARS THE LABEL",0
.help:  dc.b "LABELS ONLY   CHOOSE THE SLOT AT THE ENTRANCE",0
.ok:    dc.b "SLOT NAME SAVED   S TO VIEW ALL FOUR",0
.bad:   dc.b "CANNOT READ NAMES   EXISTING FILE UNCHANGED",0
        even

; One-based numbered rows, 32 bytes each. d7 = zero-based row.
cm_row:
        move.w  d7,d0
        lsl.w   #5,d0
        lea     cm_text,a1
        adda.w  d0,a1
        move.w  d7,d0
        lsl.w   #2,d0
        lea     cm_rows,a0
        move.l  a1,(a0,d0.w)
        move.w  d7,d0
        addi.b  #'1',d0
        move.b  d0,(a1)+
        move.b  #' ',(a1)+
        rts

cm_drive:
        jsr     lnch_get_sel
        cmpi.b  #2,d0
        seq     ed_cur_is_a
        rts
cm_help:
        bsr     cm_report
        move.w  #-1,lnch_hover
        jsr     cursor_restore
        jmp     lnch_draw_all_footer
cm_cancel:
        lea     .msg(pc),a0
        bra.s   cm_report
.msg:   dc.b "CANCELLED   NO FILES CHANGED",0
        even
cm_error:
        lea     .msg(pc),a0
        bra.s   cm_report
.msg:   dc.b "WRITE FAILED   CHECK DISK AND FREE SPACE",0
        even
cm_report:
        lea     lnch_status,a1
        jmp     copy_cstr

; Only offer backups of the selected editable campaign. Scan in descending
; suffix order, with eight entries per page. Holes are allowed.
cm_backups:
        bsr     cm_drive
        tst.b   d0
        beq.w   .protected
        lea     2(a0),a2
        lea     s_csb_protect,a1
        movea.l a2,a0
        jsr     cstr_eq_ci
        tst.w   d0
        bne.w   .protected
        movea.l a2,a0
        lea     s_pris_protect,a1
        jsr     cstr_eq_ci
        tst.w   d0
        bne.w   .protected
        lea     pv_path,a0
        lea     ed_cur_path,a1
        jsr     copy_cstr
        lea     pv_path,a0
        lea     cm_source,a1
        jsr     strip_ext
        move.b  #'.',(a1)+
        move.b  #'B',(a1)+
        move.l  a1,cm_digits
        move.w  #99,cm_scan
.page:  moveq   #0,d7
        jsr     critic_on
.scan:  move.w  cm_scan,d0
        bmi.s   .end
        subq.w  #1,cm_scan
        movea.l cm_digits,a1
        jsr     fmt_u16_2d
        clr.b   (a1)
        lea     cm_source,a0
        jsr     eu_probe
        cmpi.l  #-33,d0
        beq.s   .scan
        tst.l   d0
        bmi.w   .failed
        cmpi.w  #8,d7
        blo.s   .entry
        addq.w  #1,cm_scan
        bsr     cm_row
        lea     .more(pc),a0
        jsr     copy_cstr
        addq.w  #1,d7
        bra.s   .end
.entry: bsr     cm_row
        lea     cm_source,a0
        jsr     copy_cstr
        addq.w  #1,d7
        bra.s   .scan
.end:   jsr     critic_off
        tst.w   d7
        beq.w   .none
        lea     .help(pc),a0
        bsr     cm_help
        lea     .title(pc),a0
        lea     cm_rows,a1
        move.w  d7,d0
        jsr     modal_pick_list
        tst.w   d0
        bmi.w   cm_cancel
        cmpi.w  #8,d0
        beq.w   .page
        lsl.w   #5,d0
        lea     cm_text+2,a0
        adda.w  d0,a0
        lea     cm_source,a1
        jsr     copy_cstr
        ; Draw the live file before reusing the preview buffer. Keep the
        ; same floor index on both sides, even if one lacks that floor.
        moveq   #0,d0
        jsr     gfx_clear
        moveq   #6,d7
        lea     .current(pc),a0
        bsr     cm_side
        move.w  pv_level,-(sp)
        jsr     critic_on
        lea     cm_source,a0
        jsr     pv_read
        move.w  (sp)+,pv_level
        tst.w   pv_levels
        beq.s   .bad
        move.l  d6,-(sp)
        move.w  #162,d7
        lea     .backup(pc),a0
        bsr     cm_side
        lea     .confirm(pc),a0
        bsr     cm_help
        lea     cm_source,a0
        lea     lnch_replace,a1
        moveq   #2,d0
        jsr     modal_pick_list
        move.l  (sp)+,d4
        cmpi.w  #1,d0
        bne.w   cm_cancel
        lea     csb_probe,a0
        lea     ed_io_buf,a1
        move.w  d4,d0
        subq.w  #1,d0
.copy:  move.b  (a0)+,(a1)+
        dbf     d0,.copy
        jsr     eu_publish
        tst.l   d0
        bmi.w   cm_error
        lea     .ok(pc),a0
        bra.w   cm_report
.failed:
        jsr     critic_off
.bad:   lea     .invalid(pc),a0
        bra.w   cm_report
.none:  lea     .missing(pc),a0
        bra.w   cm_report
.protected:
        lea     .locked(pc),a0
        bra.w   cm_report
.more:  dc.b "MORE BACKUPS >",0
.title: dc.b "RESTORE A DUNGEON BACKUP",0
.help:  dc.b "SELECT A BACKUP TO REVIEW   ESC CANCELS",0
.current: dc.b "CURRENT",0
.backup: dc.b "BACKUP",0
.confirm: dc.b "RESTORE BACKUP?   CURRENT FILE WILL BE KEPT",0
.ok:    dc.b "RESTORED   PREVIOUS DUNGEON KEPT AS A BACKUP",0
.invalid: dc.b "INVALID OR UNREADABLE BACKUP   NO CHANGES",0
.missing: dc.b "NO NUMBERED BACKUPS FOR THIS DUNGEON",0
.locked: dc.b "SELECT AN EDITABLE CUSTOM DUNGEON",0
        even
; d7 = panel left, a0 = caption. Preserve d6 (backup byte count).
cm_side:
        movem.l d0-d7/a0-a3,-(sp)
        move.w  d7,d0
        moveq   #78,d1
        move.w  #152,d2
        moveq   #99,d3
        moveq   #2,d4
        moveq   #4,d5
        jsr     gfx_draw_box
        addq.w  #7,d0
        moveq   #84,d1
        moveq   #14,d2
        jsr     gfx_draw_str
        lea     lnch_row_buf,a1
        move.b  #'L',(a1)+
        move.w  pv_level,d0
        jsr     fmt_u16_2d
        clr.b   (a1)
        lea     lnch_row_buf,a0
        move.w  d7,d0
        addi.w  #120,d0
        jsr     gfx_draw_str
        move.w  pv_level,d0
        cmp.w   pv_levels,d0
        bhs.s   .missing
        jsr     pv_terrain
        move.w  d7,d0
        addi.w  #36,d0
        move.w  #134,d1
        jsr     thumb_draw
        lea     lnch_row_buf,a1
        move.w  d5,d0
        jsr     fmt_u16_2d
        move.b  #'X',(a1)+
        move.w  d6,d0
        jsr     fmt_u16_2d
        clr.b   (a1)
        lea     lnch_row_buf,a0
        bra.s   .stats
.missing:
        lea     .absent(pc),a0
.stats: move.w  d7,d0
        addi.w  #75,d0
        moveq   #102,d1
        moveq   #15,d2
        jsr     gfx_draw_str
        tst.w   pv_levels
        beq.s   .out
        lea     lnch_row_buf,a1
        move.w  pv_levels,d0
        jsr     fmt_u16_2d
        lea     .levels(pc),a0
        jsr     copy_cstr
        lea     lnch_row_buf,a0
        move.w  d7,d0
        addi.w  #75,d0
        moveq   #118,d1
        jsr     gfx_draw_str
        lea     lnch_row_buf,a1
        moveq   #0,d0
        move.w  pv_records,d0
        jsr     fmt_u32_dec
        lea     lnch_row_buf,a0
        move.w  d7,d0
        addi.w  #75,d0
        move.w  #138,d1
        jsr     gfx_draw_str
        lea     .records(pc),a0
        addi.w  #11,d1
        jsr     gfx_draw_str
.out:   movem.l (sp)+,d0-d7/a0-a3
        rts
.absent: dc.b "NO PREVIEW",0
.levels: dc.b " FLOORS",0
.records: dc.b "RECORDS",0
        even
; One read per occupied slot when opening the shelf. The cached strings
; survive redraws and do not share storage with labels or the file buffer.
cm_read_summaries:
        moveq   #0,d7
        lea     cm_notes,a5
.slot:  move.w  d7,d0
        mulu.w  #6,d0
        lea     cm_positions,a0
        move.w  #-1,(a0,d0.w)
        clr.b   (a5)
        clr.b   32(a5)
        lea     pv_slots+7,a0
        move.w  d7,d0
        add.w   d0,d0
        cmpi.b  #'1',(a0,d0.w)
        blo.w   .free
        cmpi.b  #'4',(a0,d0.w)
        bhi.w   .bad
        lea     pv_save_base,a0
        tst.w   lnch_sel
        bne.s   .file
        lea     .dm(pc),a0
.file:  lea     pv_save_name,a1
        move.w  d7,d0
        jsr     build_slot_path
        lea     pv_save_name,a0
        jsr     save_summary_path
        tst.l   d0
        bne.w   .bad
        ; SaveGame $2864e..$28664 writes X, Y, direction, level to
        ; globals +$0c..+$12. The party records have an 800-byte stride.
        lea     ed_io_buf+512,a2
        move.w  18(a2),d0
        cmpi.w  #14,d0
        bhs.w   .bad
        move.w  12(a2),d1
        cmpi.w  #32,d1
        bhs.w   .bad
        move.w  14(a2),d2
        cmpi.w  #32,d2
        bhs.w   .bad
        move.w  d7,d3
        mulu.w  #6,d3
        lea     cm_positions,a0
        adda.w  d3,a0
        move.w  d0,(a0)+
        move.w  d1,(a0)+
        move.w  d2,(a0)
        movea.l a5,a1
        jsr     cp_coords
        move.w  16(a2),d0
        andi.w  #3,d0
        lsl.w   #3,d0
        lea     .dirs(pc),a0
        adda.w  d0,a0
        jsr     copy_cstr
        movea.l si_champs_ptr,a3
        lea     32(a5),a1
        move.w  si_n_ch,d6
.member:
        movea.l a3,a0
        moveq   #7,d0
        jsr     copy_cstr_max
        subq.w  #1,d6
        beq.s   .next
        move.b  #' ',(a1)+
        lea     800(a3),a3
        bra.s   .member
.free:  lea     .available(pc),a0
        bra.s   .note
.bad:   lea     .error(pc),a0
.note:  movea.l a5,a1
        jsr     copy_cstr
.next:  lea     64(a5),a5
        addq.w  #1,d7
        cmpi.w  #4,d7
        blo.w   .slot
        rts
.dm:    dc.b "FILES\DMGAME.DAT",0
.dirs:  dc.b "  NORTH",0,"  EAST",0,0,"  SOUTH",0,"  WEST",0,0
.error: dc.b "PARTY DETAILS UNAVAILABLE",0
.available: dc.b "NO SAVE YET",0
        even

cm_draw_summaries:
        movem.l d0-d7/a0-a3,-(sp)
        moveq   #0,d6
        lea     cm_notes,a2
.loop:  moveq   #42,d0
        move.w  d6,d1
        mulu.w  #35,d1
        addi.w  #38,d1
        move.w  #236,d2
        moveq   #34,d3
        moveq   #0,d4
        cmp.w   d7,d6
        bne.s   .box
        moveq   #2,d4
.box:   jsr     gfx_fill_rect
        bsr     cm_mini
        move.w  d6,d0
        lsl.w   #2,d0
        movea.l (a3,d0.w),a0
        moveq   #84,d0
        addq.w  #3,d1
        moveq   #2,d2
        cmp.w   d7,d6
        bne.s   .name
        moveq   #14,d2
.name:  jsr     gfx_draw_str
        moveq   #3,d2
        cmp.w   d7,d6
        bne.s   .info
        moveq   #15,d2
.info:  movea.l a2,a0
        addi.w  #10,d1
        jsr     gfx_draw_str
        lea     32(a2),a0
        addi.w  #10,d1
        jsr     gfx_draw_str
        lea     64(a2),a2
        addq.w  #1,d6
        cmpi.w  #4,d6
        blo.w   .loop
        movem.l (sp)+,d0-d7/a0-a3
        rts

; A 15x15 cutout at the saved coordinates on the selected dungeon.
; Centre the party in the cutout even at a map edge. Never read outside
; the validated floor. Empty or unreadable rows have no illustration.
cm_mini:
        movem.l d0-d7/a0-a3,-(sp)
        mulu.w  #6,d6
        lea     cm_positions,a3
        adda.w  d6,a3
        move.w  (a3),d0
        cmp.w   pv_levels,d0
        bhs.w   .out
        move.w  d1,d7
        jsr     pv_terrain
        cmp.w   2(a3),d5
        bls.w   .out
        cmp.w   4(a3),d6
        bls.w   .out
        moveq   #44,d0
        move.w  d7,d1
        addq.w  #1,d1
        moveq   #32,d2
        moveq   #32,d3
        moveq   #2,d4
        jsr     gfx_fill_rect
        lea     thumb_pixels,a0
        moveq   #45,d0
.col:   move.w  d0,d3
        subi.w  #59,d3
        asr.w   #1,d3
        add.w   2(a3),d3
        cmp.w   d5,d3
        bhs.s   .skip
        lsl.w   #5,d3
        lea     (a0,d3.w),a1
        moveq   #-7,d4
.row:   move.w  4(a3),d3
        add.w   d4,d3
        cmp.w   d6,d3
        bhs.s   .next
        move.b  (a1,d3.w),d2
        move.w  d4,d1
        add.w   d1,d1
        add.w   d7,d1
        addi.w  #16,d1
        jsr     gfx_put_pixel
        addq.w  #1,d0
        jsr     gfx_put_pixel
        addq.w  #1,d1
        jsr     gfx_put_pixel
        subq.w  #1,d0
        jsr     gfx_put_pixel
.next:  addq.w  #1,d4
        cmpi.w  #8,d4
        blt.s   .row
.skip:  addq.w  #2,d0
        cmpi.w  #75,d0
        blo.s   .col
        moveq   #58,d0
        move.w  d7,d1
        addi.w  #15,d1
        moveq   #4,d2
        moveq   #4,d3
        moveq   #13,d4
        moveq   #15,d5
        jsr     gfx_draw_box
.out:   movem.l (sp)+,d0-d7/a0-a3
        rts

        section bss
cm_positions: ds.w 12
cm_labels: ds.b CM_LEN+2
cm_slots: ds.l 4
cm_notes: ds.b 4*64
cm_scan: ds.w 1
cm_digits: ds.l 1
cm_source: ds.b 64
cm_rows: ds.l 9
cm_text: ds.b 9*32
