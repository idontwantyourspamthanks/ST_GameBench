; Launcher-only read-only preview. Never import a dungeon into the editor
; just to browse it. Reuse the idle CSB staging area, not the workspace.
pv_load:
        move.w  lnch_sel,d0
        cmp.w   pv_slot,d0
        beq.w   .return
        move.w  d0,pv_slot
        clr.w   pv_levels
        clr.w   pv_level
        bsr     lnch_get_sel
        movea.l a0,a2
        lea     pv_path,a1
        tst.b   d0
        bne.s   .custom
        lea     .drd(pc),a0
        bra.s   .name
.custom:
        lea     s_pfx_fhd,a0
        cmpi.b  #1,d0
        beq.s   .prefix
        lea     s_pfx_a,a0
.prefix: jsr    copy_cstr
        lea     2(a2),a0
.name:  jsr     copy_cstr
        jsr     critic_on
        bsr     pv_saves
        lea     pv_path,a0
        bra.s   pv_read
.return: rts
.drd:   dc.b "FILES\DRD",0
        even
; a0 = selected path, critical handler already installed. No import.
pv_read:
        clr.w   pv_levels
        clr.w   -(sp)
        pea     (a0)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.w   .fail
        move.l  #ED_MAX_DUN_SZ+1,d0
        tst.w   pv_slot
        bne.s   .read
        move.l  #$82a2,d0              ; DRD dungeon ends before graphics
.read:  pea     csb_probe
        move.l  d0,-(sp)
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d6
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        move.l  d0,-(sp)
        jsr     critic_off
        tst.l   (sp)+
        bmi.w   .return
        cmpi.l  #60,d6
        blt.w   .return
        cmpi.l  #ED_MAX_DUN_SZ,d6
        bhi.w   .return
        lea     csb_probe,a0
        moveq   #0,d5
        move.b  4(a0),d5
        beq.w   .return
        cmpi.w  #ED_MAX_LVLS,d5
        bhi.w   .return
        ; Compute all offsets as longs. Reject truncated tables, even for
        ; an unselected floor, before allowing the user to page through.
        move.w  d5,d1
        mulu.w  #16,d1
        addi.l  #44,d1
        cmp.l   d6,d1
        bhi.w   .return
        moveq   #0,d0
        move.w  6(a0),d0
        add.l   d0,d1
        add.l   d0,d1
        move.w  10(a0),d0
        add.l   d0,d1
        add.l   d0,d1
        lea     db_rec_sizes,a1
        lea     12(a0),a2
        moveq   #0,d2
        moveq   #15,d3
.db:    moveq   #0,d0
        move.w  (a2)+,d0
        cmpi.w  #1024,d0
        bhi.w   .return
        add.w   d0,d2
        moveq   #0,d4
        move.b  (a1)+,d4
        mulu.w  d4,d0
        add.l   d0,d1
        dbf     d3,.db
        move.w  d2,pv_records
        moveq   #0,d4
        move.w  2(a0),d4
        move.w  d5,d3
        subq.w  #1,d3
.floor: move.w  8(a2),d0
        move.w  d0,d2
        lsr.w   #6,d0
        andi.w  #31,d0
        addq.w  #1,d0
        add.l   d0,d1
        add.l   d0,d1
        rol.w   #5,d2
        andi.w  #31,d2
        addq.w  #1,d2
        mulu.w  d2,d0
        moveq   #0,d2
        move.w  (a2),d2
        add.l   d2,d0
        cmp.l   d4,d0
        bhi.s   .return
        lea     16(a2),a2
        dbf     d3,.floor
        add.l   d1,d4
        cmp.l   d6,d4
        bhi.s   .return
        move.w  d5,pv_levels
        lea     (a0,d1.l),a1
        move.l  a1,pv_base
        move.l  d6,d0
        bsr     csb_layout
        bne.s   .return
        move.w  #4,pv_level
.return: rts
.fail:  jmp     critic_off
        even

; d0 = validated floor. Share the same terrain and colours in all previews.
pv_terrain:
        lsl.w   #4,d0
        lea     csb_probe+44,a2
        adda.w  d0,a2
        move.w  8(a2),d5
        move.w  d5,d6
        lsr.w   #6,d5
        andi.w  #31,d5
        addq.w  #1,d5
        rol.w   #5,d6
        andi.w  #31,d6
        addq.w  #1,d6
        movea.l pv_base,a0
        moveq   #0,d0
        move.w  (a2),d0
        adda.l  d0,a0
        move.w  d6,d0
        bsr     thumb_terrain
        rts

pv_draw:
        bsr     pv_load
        moveq   #10,d0
        moveq   #110,d1
        move.w  #184,d2
        moveq   #66,d3
        moveq   #2,d4
        jsr     gfx_fill_rect
        tst.w   pv_levels
        bne.s   .map
        moveq   #26,d0
        move.w  #139,d1
        moveq   #15,d2
        lea     .unavailable(pc),a0
        jmp     gfx_draw_str
.map:   move.w  pv_level,d0
        bsr     pv_terrain
        moveq   #44,d0
        move.w  #143,d1
        bsr     thumb_draw
        lea     lnch_row_buf,a1
        lea     .levels(pc),a0
        jsr     copy_cstr
        move.w  pv_levels,d0
        jsr     fmt_u16_2d
        clr.b   (a1)
        lea     lnch_row_buf,a0
        moveq   #86,d0
        moveq   #113,d1
        moveq   #14,d2
        jsr     gfx_draw_str
        lea     lnch_row_buf,a1
        move.w  d5,d0
        jsr     fmt_u16_2d
        move.b  #'X',(a1)+
        move.w  d6,d0
        jsr     fmt_u16_2d
        lea     .size(pc),a0
        jsr     copy_cstr
        lea     lnch_row_buf,a0
        moveq   #86,d0
        moveq   #123,d1
        moveq   #15,d2
        jsr     gfx_draw_str
        lea     lnch_row_buf,a1
        moveq   #0,d0
        move.w  pv_records,d0
        jsr     fmt_u32_dec
        lea     .records(pc),a0
        jsr     copy_cstr
        lea     lnch_row_buf,a0
        moveq   #86,d0
        move.w  #133,d1
        moveq   #15,d2
        jsr     gfx_draw_str
        lea     pv_slots,a0
        move.w  #143,d1
        moveq   #14,d2
        jsr     gfx_draw_str
        moveq   #84,d0
        move.w  #155,d1
        moveq   #104,d2
        moveq   #16,d3
        moveq   #4,d4
        jsr     gfx_fill_rect
        lea     lnch_row_buf,a1
        lea     .label(pc),a0
        jsr     copy_cstr
        move.w  pv_level,d0
        jsr     fmt_u16_2d
        lea     .end(pc),a0
        jsr     copy_cstr
        lea     lnch_row_buf,a0
        moveq   #91,d0
        move.w  #159,d1
        moveq   #15,d2
        jmp     gfx_draw_str
.unavailable: dc.b "PREVIEW UNAVAILABLE",0
.levels: dc.b "FLOORS  ",0
.size: dc.b " TILES",0
.records: dc.b " RECORDS",0
.label: dc.b "<   FLOOR ",0
.end: dc.b "  >",0
        even
; Use exactly the game runtime's slot suffix and eight-character rules.
; Probes are read-only and cached for the selected file, even while paging.
        include "../patches/slot_path.inc"
pv_saves:
        lea     .original(pc),a0
        tst.w   pv_slot
        beq.s   .base
        lea     pv_path,a0
        lea     pv_save_base,a1
        jsr     strip_ext
        lea     s_ext_sav,a0
        jsr     copy_cstr
        lea     pv_save_base,a0
.base:  movea.l a0,a2
        moveq   #0,d7
.slot:  movea.l a2,a0
        lea     pv_save_name,a1
        move.w  d7,d0
        bsr     build_slot_path
        lea     pv_save_name,a0
        jsr     eu_probe
        moveq   #'-',d1
        cmpi.l  #-33,d0
        beq.s   .draw
        moveq   #'?',d1
        tst.l   d0
        bmi.s   .draw
        moveq   #'1',d1
        add.b   d7,d1
.draw:  lea     pv_slots+7,a0
        move.w  d7,d0
        add.w   d0,d0
        move.b  d1,(a0,d0.w)
        addq.w  #1,d7
        cmpi.w  #4,d7
        blo.s   .slot
        rts
.original: dc.b "FILES\DMGAME.DAT",0
pv_slots: dc.b "SAVES  - - - -",0
        even
        section bss
pv_save_base: ds.b 40
pv_save_name: ds.b 64
        even
pv_slot: ds.w 1
pv_levels: ds.w 1
pv_level: ds.w 1
pv_records: ds.w 1
pv_base: ds.l 1
pv_path: ds.b 40
lnch_top: ds.w 1
        section text
