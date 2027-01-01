; ============================================================================
; editor/dun_io.s — Pure Atari ST v1.2 .DUN Parser, 5-bit Codec, Compiler & Validator
; Verified bit-for-bit against tools/dm_dungeon_lib.py & originals/DMHAGA/FILES/DRD:
;   DB_SIZES = (4,6,4,8,16,4,4,4,4,8,4,0,0,0,8,4)
;   LevelDesc.w12: n_mon=(w12>>4)&15, n_dorn=w12&15
;   DB3 w4: bits 12..15=gfx_slot, bit11=local, bits 7..10=delay, bit6=sound,
;           bit5=invert, bits 3..4=action, bit2=once
;   DB0 w2: bit0=door_type, bits 1..4=orn_slot, bit6=btn, bit7=chop, bit8=bash
; ============================================================================

; ---- Exact 5-bit DM TEXT_DATA Decoder ----
; dun_text_decode(a0=text_words, d0.w=word_off, a1=dst_ascii, d1.w=max_chars)
dun_text_decode:
        movem.l d0-d6/a0-a3,-(sp)
        add.w   d0,d0
        adda.w  d0,a0
        moveq   #0,d4                   ; esc state (0, 29, 30)
        subq.w  #1,d1                   ; max chars - 1
.td_wd: move.w  (a0)+,d5
        moveq   #2,d6                   ; 3 chars per word (bits 14..10, 9..5, 4..0)
.td_ch: tst.w   d6
        beq.s   .td_c0
        cmpi.w  #1,d6
        beq.s   .td_c1
        move.w  d5,d0
        lsr.w   #8,d0
        lsr.w   #2,d0
        bra.s   .td_m
.td_c1: move.w  d5,d0
        lsr.w   #5,d0
        bra.s   .td_m
.td_c0: move.w  d5,d0
.td_m:  andi.w  #31,d0
        cmpi.w  #30,d4
        bne.s   .td_n30
        moveq   #0,d4
        cmpi.w  #4,d0
        bhs.s   .td_nxt
        lea     esc30_tbl,a2
        lsl.w   #3,d0
        adda.w  d0,a2
.td_e3: move.b  (a2)+,d2
        beq.s   .td_nxt
        tst.w   d1
        ble.s   .td_done
        move.b  d2,(a1)+
        subq.w  #1,d1
        bra.s   .td_e3
.td_n30:
        cmpi.w  #29,d4
        bne.s   .td_nor
        moveq   #0,d4
        lea     esc29_tbl,a2
        move.b  (a2,d0.w),d2
        beq.s   .td_nxt
        tst.w   d1
        ble.s   .td_done
        move.b  d2,(a1)+
        subq.w  #1,d1
        bra.s   .td_nxt
.td_nor:
        cmpi.w  #31,d0
        beq.s   .td_done
        cmpi.w  #29,d0
        beq.s   .td_set
        cmpi.w  #30,d0
        beq.s   .td_set
        cmpi.w  #28,d0
        bne.s   .td_p27
        moveq   #10,d2                  ; '\n'
        bra.s   .td_out
.td_p27:
        cmpi.w  #27,d0
        bne.s   .td_p26
        moveq   #'.',d2
        bra.s   .td_out
.td_p26:
        cmpi.w  #26,d0
        bne.s   .td_az
        moveq   #' ',d2
        bra.s   .td_out
.td_az: move.w  d0,d2
        addi.b  #'A',d2
.td_out:
        tst.w   d1
        ble.s   .td_done
        move.b  d2,(a1)+
        subq.w  #1,d1
        bra.s   .td_nxt
.td_set:
        move.w  d0,d4
.td_nxt:
        dbf     d6,.td_ch
        bra.w   .td_wd
.td_done:
        clr.b   (a1)
        movem.l (sp)+,d0-d6/a0-a3
        rts

; ---- Exact 5-bit DM TEXT_DATA Encoder ----
; dun_text_encode(a0=NUL-term ASCII, a1=dst_words) -> d0.w = word count
dun_text_encode:
        movem.l d1-d5/a0-a2,-(sp)
        lea     enc_codes_buf,a2
        moveq   #0,d3                   ; code count
.te_lp: cmpi.w  #290,d3
        bhs.w   .te_pad
        move.b  (a0),d0
        beq.w   .te_pad
        ; Check "THE " / "YOU "
        cmpi.b  #'T',d0
        beq.s   .te_the
        cmpi.b  #'t',d0
        bne.s   .te_cy
.te_the:
        move.b  1(a0),d1
        andi.b  #$DF,d1
        cmpi.b  #'H',d1
        bne.s   .te_ch
        move.b  2(a0),d1
        andi.b  #$DF,d1
        cmpi.b  #'E',d1
        bne.s   .te_ch
        cmpi.b  #' ',3(a0)
        bne.s   .te_ch
        move.b  #30,(a2)+
        move.b  #2,(a2)+
        addq.w  #2,d3
        addq.l  #4,a0
        bra.s   .te_lp
.te_cy: cmpi.b  #'Y',d0
        beq.s   .te_you
        cmpi.b  #'y',d0
        bne.s   .te_ch
.te_you:
        move.b  1(a0),d1
        andi.b  #$DF,d1
        cmpi.b  #'O',d1
        bne.s   .te_ch
        move.b  2(a0),d1
        andi.b  #$DF,d1
        cmpi.b  #'U',d1
        bne.s   .te_ch
        cmpi.b  #' ',3(a0)
        bne.s   .te_ch
        move.b  #30,(a2)+
        move.b  #3,(a2)+
        addq.w  #2,d3
        addq.l  #4,a0
        bra.w   .te_lp
.te_ch: addq.l  #1,a0
        cmpi.b  #'a',d0
        blo.s   .te_up
        cmpi.b  #'z',d0
        bhi.s   .te_up
        subi.b  #$20,d0
.te_up: cmpi.b  #'A',d0
        blo.s   .te_sp
        cmpi.b  #'Z',d0
        bhi.s   .te_sp
        subi.b  #'A',d0
        move.b  d0,(a2)+
        addq.w  #1,d3
        bra.w   .te_lp
.te_sp: cmpi.b  #' ',d0
        bne.s   .te_dt
        move.b  #26,(a2)+
        addq.w  #1,d3
        bra.w   .te_lp
.te_dt: cmpi.b  #'.',d0
        bne.s   .te_nl
        move.b  #27,(a2)+
        addq.w  #1,d3
        bra.w   .te_lp
.te_nl: cmpi.b  #10,d0
        bne.s   .te_qu
        move.b  #28,(a2)+
        addq.w  #1,d3
        bra.w   .te_lp
.te_qu: cmpi.b  #'?',d0
        bne.s   .te_ex
        move.b  #30,(a2)+
        move.b  #0,(a2)+
        addq.w  #2,d3
        bra.w   .te_lp
.te_ex: cmpi.b  #'!',d0
        bne.s   .te_dg
        move.b  #30,(a2)+
        move.b  #1,(a2)+
        addq.w  #2,d3
        bra.w   .te_lp
.te_dg: cmpi.b  #'0',d0
        blo.s   .te_fb
        cmpi.b  #'7',d0
        bhi.s   .te_fb
        move.b  #29,(a2)+
        subi.b  #'0',d0
        addi.b  #24,d0
        move.b  d0,(a2)+
        addq.w  #2,d3
        bra.w   .te_lp
.te_fb: move.b  #26,(a2)+               ; fallback space
        addq.w  #1,d3
        bra.w   .te_lp
.te_pad:
        move.b  #31,(a2)+
        addq.w  #1,d3
.te_p3: move.w  d3,d0
        ext.l   d0
        divu.w  #3,d0
        swap    d0
        tst.w   d0
        beq.s   .te_pk
        move.b  #31,(a2)+
        addq.w  #1,d3
        bra.s   .te_p3
.te_pk: lea     enc_codes_buf,a2
        ext.l   d3
        divu.w  #3,d3                   ; word count
        move.w  d3,d0
        move.w  d3,d4
        subq.w  #1,d4
.te_wl: moveq   #0,d1
        move.b  (a2)+,d1
        lsl.w   #5,d1
        moveq   #0,d2
        move.b  (a2)+,d2
        or.w    d2,d1
        lsl.w   #5,d1
        move.b  (a2)+,d2
        or.w    d2,d1
        move.w  d1,(a1)+
        dbf     d4,.te_wl
        movem.l (sp)+,d1-d5/a0-a2
        rts

; CSB copies retain the seed, map size, level count, entrance, head
; capacity and all 11 descriptors. Only text and DB counts can grow.
; a0 = file, d0.l = length. Returns Z on a complete matching layout.
csb_layout:
        movem.l d0-d5/a0-a3,-(sp)
        cmpi.l  #CSB_FILE_LEN,d0
        blo.s   .bad
        cmpi.l  #ED_MAX_DUN_SZ,d0
        bhi.s   .bad
        move.l  d0,d5
        moveq   #0,d0
        moveq   #0,d1
        moveq   #5,d2
        bsr.s   .hash
        addq.l  #2,a0
        moveq   #3,d2
        bsr.s   .hash
        movea.l a0,a1
        lea     32(a0),a0
        move.w  #175,d2
        bsr.s   .hash
        cmpi.l  #$3ede36e3,d0
        bne.s   .bad
        lea     .minimum(pc),a2
        lea     db_rec_sizes,a3
        moveq   #15,d2
        moveq   #0,d3
        move.w  -6(a1),d3
        cmpi.w  #333,d3
        blo.s   .bad
        add.l   d3,d3
        addi.l  #CSB_FILE_LEN-666,d3
.count: move.w  (a1)+,d4
        sub.w   (a2)+,d4
        bcs.s   .bad
        move.b  (a3)+,d1
        mulu.w  d1,d4
        add.l   d4,d3
        dbf     d2,.count
        cmp.l   d3,d5
        bra.s   .out
.bad:   moveq   #-1,d0
.out:   movem.l (sp)+,d0-d5/a0-a3
        rts
.hash:  rol.l   #5,d0
        move.b  (a0)+,d1
        add.l   d1,d0
        dbf     d2,.hash
        rts
.minimum: dc.w 122,324,42,1018,153,97,61,5,46,14,224,0,0,0,0,0

; ---- Clear Editor Workspace ----
dun_clear_all:
        movem.l d0/a0,-(sp)
        clr.w   ed_terrain
        lea     ed_tiles,a0
        move.w  #(ED_MAX_LVLS*1024/4)-1,d0
.dca_t: clr.l   (a0)+
        dbf     d0,.dca_t
        lea     ed_ents,a0
        move.w  #(ED_BIG_ENTS*ED_ENT_SZ/4)-1,d0
.dca_e: clr.l   (a0)+
        dbf     d0,.dca_e
        lea     ed_texts,a0
        move.w  #(ED_MAX_TXTS*ED_TXT_SZ/4)-1,d0
.dca_x: clr.l   (a0)+
        dbf     d0,.dca_x
        clr.w   ed_n_lvl
        clr.w   dio_ent_cnt
        clr.w   dio_ent_hi
        clr.w   dio_txt_cnt
        movem.l (sp)+,d0/a0
        rts

; Allocate entity slot -> d0.w (idx) or -1, a0 = ptr
alloc_ent:
        ; The imported terrain index is append-only. No O(n^2) free-slot scan.
        tst.w   ed_terrain
        beq.s   .standard
        move.w  dio_ent_hi,d0
        cmpi.w  #ED_BIG_ENTS,d0
        bhs.s   .full
        lea     ed_ents,a0
        move.w  d0,d1
        mulu.w  #ED_ENT_SZ,d1
        adda.l  d1,a0
        bra.s   .ae_ok
.standard:
        lea     ed_ents,a0
        moveq   #0,d0
.ae_lp: tst.b   ENT_USED(a0)
        beq.s   .ae_ok
        adda.w  #ED_ENT_SZ,a0
        addq.w  #1,d0
        cmpi.w  #ED_MAX_ENTS,d0
        blt.s   .ae_lp
.full:  moveq   #-1,d0
        rts
.ae_ok: movem.l d0/a0,-(sp)
        moveq   #(ED_ENT_SZ/4)-1,d1
.ae_cl: clr.l   (a0)+
        dbf     d1,.ae_cl
        movem.l (sp)+,d0/a0
        move.b  #1,ENT_USED(a0)
        move.w  #$FFFF,ENT_RAW_GFX(a0)
        move.w  #$FFFF,ENT_TXT_IDX(a0)
        move.w  #$FFFF,ENT_CHEST_ID(a0)
        move.w  #$FFFF,ENT_ORIG_OID(a0)
        move.w  d0,d1
        addq.w  #1,d1
        cmp.w   dio_ent_hi,d1
        ble.s   .ae_hi
        move.w  d1,dio_ent_hi
.ae_hi: rts

; Allocate text slot -> d0.w (idx) or -1, a1 = dst ASCII ptr
alloc_txt:
        move.w  dio_txt_cnt,d0
        cmpi.w  #ED_MAX_TXTS,d0
        bhs.s   .at_no
        addq.w  #1,dio_txt_cnt
        move.w  d0,d1
        mulu.w  #ED_TXT_SZ,d1
        lea     ed_texts,a1
        adda.l  d1,a1
        clr.b   (a1)
        rts
.at_no: moveq   #-1,d0
        rts

; ---- Parse .DUN file buffer into Editor Workspace ----
; dun_load_buf(a0=buf, d0.l=len) -> d0.l (0=ok, <0=err)
dun_load_buf:
        movem.l d1-d7/a0-a6,-(sp)
        cmpi.l  #60,d0
        blt.w   .dl_err
        movea.l a0,a6                   ; base ptr
        move.l  d0,dio_file_len
        bsr     dun_clear_all

        move.l  dio_file_len,d0
        movea.l a6,a0
        bsr     csb_layout
        bne.s   .ordinary
        move.w  #1,ed_terrain
        lea     cs_seen,a0
        move.w  #4095,d0
.reset: clr.l   (a0)+
        dbf     d0,.reset
        clr.w   cs_heads
.ordinary:
        ; Parse 44-byte header
        move.w  (a6),ed_seed
        move.w  2(a6),dio_map_sz
        moveq   #0,d7
        move.b  4(a6),d7                ; n_lvl
        beq.w   .dl_err
        cmpi.w  #ED_MAX_LVLS,d7
        bhi.w   .dl_err
        move.w  d7,ed_n_lvl
        move.b  5(a6),d0
        andi.w  #$FF,d0
        move.w  d0,ed_pad
        move.w  6(a6),dio_txt_wc
        move.w  8(a6),d0                ; start_pos
        move.w  d0,d1
        andi.w  #31,d1
        move.w  d1,ed_start_x
        move.w  d0,d1
        lsr.w   #5,d1
        andi.w  #31,d1
        move.w  d1,ed_start_y
        lsr.w   #8,d0
        lsr.w   #2,d0
        andi.w  #3,d0
        move.w  d0,ed_start_dir
        move.w  10(a6),dio_obj_wc

        ; Copy db_counts[16]
        lea     12(a6),a0
        lea     dio_db_cnt,a1
        moveq   #15,d0
.dl_dc: move.w  (a0)+,(a1)+
        dbf     d0,.dl_dc

        ; The compiler only emits imported records. Never authorize a
        ; partial workspace, even when the dropped chains are off screen.
        tst.w   ed_terrain
        bne.s   .packed
        cmpi.w  #ED_MAX_TXTS,dio_db_cnt+4
        bhi.w   .dl_limit
.packed:
        lea     dio_db_cnt,a0
        moveq   #15,d0
.dl_count:
        move.w  (a0)+,d1
        cmpi.w  #ED_MAX_ENTS,d1
        bhi.w   .dl_limit
        add.w   d1,dio_ent_cnt
        tst.w   ed_terrain
        bne.s   .count_next
        cmpi.w  #ED_MAX_ENTS,dio_ent_cnt
        bhi.w   .dl_limit
.count_next:
        dbf     d0,.dl_count

        ; Parse LEVEL_DESCS (16 B each)
        lea     44(a6),a0
        move.l  a0,dio_descs_ptr
        moveq   #0,d4                   ; lvl
        moveq   #0,d5                   ; n_cols total
.dl_ld: cmp.w   ed_n_lvl,d4
        bge.w   .dl_off
        lea     ed_raw_mid,a1
        move.w  d4,d0
        lsl.w   #2,d0
        move.l  2(a0),(a1,d0.w)
        lea     ed_xoff,a1
        move.b  6(a0),(a1,d4.w)
        lea     ed_yoff,a1
        move.b  7(a0),(a1,d4.w)
        move.w  8(a0),d0                ; w8
        move.w  d0,d1
        lsr.w   #6,d1
        andi.w  #31,d1
        addq.w  #1,d1
        lea     ed_w,a1
        move.b  d1,(a1,d4.w)
        add.w   d1,d5                   ; total cols
        move.w  d0,d1
        lsr.w   #8,d1
        lsr.w   #3,d1
        andi.w  #31,d1
        addq.w  #1,d1
        lea     ed_h,a1
        move.b  d1,(a1,d4.w)
        move.w  10(a0),d0               ; w10
        move.w  d0,d1
        lsr.w   #8,d1
        lsr.w   #4,d1
        lea     ed_rflr,a1
        move.b  d1,(a1,d4.w)
        move.w  d0,d1
        lsr.w   #4,d1
        andi.w  #15,d1
        lea     ed_rwall,a1
        move.b  d1,(a1,d4.w)
        move.w  12(a0),d0               ; w12
        move.w  d0,d1
        lsr.w   #8,d1
        lsr.w   #4,d1
        lea     ed_diff,a1
        move.b  d1,(a1,d4.w)
        move.w  d0,d1
        lsr.w   #8,d1
        andi.w  #15,d1
        lea     ed_dorn_hi,a1
        move.b  d1,(a1,d4.w)
        move.w  14(a0),d0               ; w14
        move.w  d0,d1
        lsr.w   #8,d1
        lsr.w   #4,d1
        lea     ed_door2,a1
        move.b  d1,(a1,d4.w)
        move.w  d0,d1
        lsr.w   #8,d1
        andi.w  #15,d1
        lea     ed_door1,a1
        move.b  d1,(a1,d4.w)
        move.w  d0,d1
        lsr.w   #4,d1
        andi.w  #15,d1
        lea     ed_fset,a1
        move.b  d1,(a1,d4.w)
        andi.w  #15,d0
        lea     ed_wset,a1
        move.b  d0,(a1,d4.w)
        lea     16(a0),a0
        addq.w  #1,d4
        bra.w   .dl_ld

.dl_off:
        ; Section pointers
        move.l  a0,dio_col_ptr          ; u16 col_obj_idx[n_cols]
        move.w  d5,d0
        add.w   d0,d0
        adda.w  d0,a0
        move.l  a0,dio_obj_ptr          ; u16 obj_list[obj_wc]
        move.w  dio_obj_wc,d0
        add.w   d0,d0
        adda.w  d0,a0
        move.l  a0,dio_txt_ptr          ; u16 text_words[txt_wc]
        move.w  dio_txt_wc,d0
        add.w   d0,d0
        adda.w  d0,a0

        ; Compute db_ptrs[0..15]
        lea     dio_db_ptrs,a1
        lea     dio_db_cnt,a2
        lea     db_rec_sizes,a3
        moveq   #0,d4
.dl_dp: move.l  a0,(a1)+
        move.w  (a2)+,d0
        moveq   #0,d1
        move.b  (a3)+,d1
        mulu.w  d1,d0
        adda.l  d0,a0
        addq.w  #1,d4
        cmpi.w  #16,d4
        blt.s   .dl_dp
        move.l  a0,dio_map_ptr          ; map_data start

        ; Bounds check map_data fits in file
        move.l  a0,d0
        sub.l   a6,d0
        moveq   #0,d1
        move.w  dio_map_sz,d1
        add.l   d1,d0
        cmp.l   dio_file_len,d0
        bhi.w   .dl_err

        ; Load each level's tiles & walk object chains
        moveq   #0,d7                   ; lv
        moveq   #0,d6                   ; col_off
.dl_lv: cmp.w   ed_n_lvl,d7
        bge.w   .dl_link_chests
        movea.l dio_descs_ptr,a4
        move.w  d7,d0
        lsl.w   #4,d0
        adda.w  d0,a4                   ; LevelDesc ptr
        moveq   #0,d0
        move.w  (a4),d0                 ; map_off
        movea.l dio_map_ptr,a5
        adda.l  d0,a5                   ; tiles start
        lea     ed_w,a0
        moveq   #0,d4
        move.b  (a0,d7.w),d4            ; w
        lea     ed_h,a0
        moveq   #0,d5
        move.b  (a0,d7.w),d5            ; h
        move.w  d4,d0
        mulu.w  d5,d0                   ; tlen = w * h
        lea     (a5,d0.w),a0            ; tail ptr
        move.l  a0,dio_tail_ptr

        ; Extract tail slice offsets (n_mon, n_wall, n_flr, n_dorn)
        move.w  12(a4),d0
        lsr.w   #4,d0
        andi.w  #15,d0                  ; n_mon
        move.w  d0,dio_n_mon
        move.w  12(a4),d0
        andi.w  #15,d0                  ; n_dorn
        move.w  d0,dio_n_dorn
        move.w  10(a4),d0
        andi.w  #15,d0                  ; n_wall
        move.w  d0,dio_n_wall
        move.w  10(a4),d0
        lsr.w   #8,d0
        andi.w  #15,d0                  ; n_flr
        move.w  d0,dio_n_flr

        ; Copy tile bytes into ed_tiles[lv*1024 + x*32 + y] (clear obj bit 4)
        moveq   #0,d2                   ; x
.dl_cx: cmp.w   d4,d2
        bge.w   .dl_lv_nxt
        movea.l dio_col_ptr,a0
        move.w  d6,d0
        add.w   d2,d0
        add.w   d0,d0
        move.w  (a0,d0.w),dio_ci        ; cur obj_list index for col
        tst.w   ed_terrain
        beq.s   .column
        move.w  cs_heads,d0
        cmp.w   dio_ci,d0
        bne.w   .dl_err
.column:
        moveq   #0,d3                   ; y
.dl_cy: cmp.w   d5,d3
        bge.w   .dl_cx_nxt
        move.w  d2,d0
        mulu.w  d5,d0
        add.w   d3,d0
        move.b  (a5,d0.w),d1            ; raw tile byte
        move.b  d1,dio_cur_tb
        tst.w   ed_terrain
        bne.s   .raw
        andi.b  #$EF,d1                 ; clear obj bit 4 (recomputed on compile)
.raw:   move.w  d7,d0
        lsl.w   #8,d0
        lsl.w   #2,d0                   ; lv * 1024
        move.w  d2,-(sp)
        lsl.w   #5,d2
        add.w   d2,d0
        add.w   d3,d0
        move.w  (sp)+,d2
        lea     ed_tiles,a0
        move.b  d1,(a0,d0.w)

        tst.w   ed_terrain
        beq.s   .no_range
        mulu.w  #4,d0
        lea     ed_pip_range,a1
        adda.l  d0,a1
        move.w  dio_ent_hi,(a1)
        clr.w   2(a1)
.no_range:
        btst    #4,dio_cur_tb
        beq.w   .dl_cy_nxt
        move.w  dio_ci,d0
        cmp.w   dio_obj_wc,d0
        bhs.w   .dl_err
        movea.l dio_obj_ptr,a0
        move.w  dio_ci,d0
        add.w   d0,d0
        lea     (a0,d0.w),a0
        move.l  a0,cs_incoming
        move.w  (a0),d0                 ; head OID
        addq.w  #1,cs_heads
        addq.w  #1,dio_ci
        movem.l d2-d7/a4-a6,-(sp)
        move.w  d7,d4                   ; lv
        move.w  d2,d5                   ; x
        move.w  d3,d6                   ; y
        move.b  dio_cur_tb,d7
        lsr.b   #5,d7                   ; tile type (0=wall)
        moveq   #0,d3                   ; is_chest_child = 0
        move.l  a1,-(sp)
        bsr     dl_import_chain
        movea.l (sp)+,a1
        movem.l (sp)+,d2-d7/a4-a6
        bcs.w   .dl_err
        tst.w   ed_terrain
        beq.s   .dl_cy_nxt
        move.w  dio_ent_hi,d0
        sub.w   (a1),d0
        move.w  d0,2(a1)
        beq.w   .dl_err
.dl_cy_nxt:
        addq.w  #1,d3
        bra.w   .dl_cy
.dl_cx_nxt:
        addq.w  #1,d2
        bra.w   .dl_cx
.dl_lv_nxt:
        add.w   d4,d6                   ; col_off += w
        addq.w  #1,d7
        bra.w   .dl_lv

.dl_link_chests:
        ; Second pass: resolve DB9 chest contents (w2 = head oid of child chain)
        lea     ed_ents,a3
        moveq   #0,d7                   ; parent idx
.dc_lp: cmp.w   dio_ent_hi,d7
        bge.w   .dl_ok
        tst.b   ENT_USED(a3)
        beq.s   .dc_nxt
        tst.w   ed_terrain
        beq.s   .chest
        cmpi.b  #4,ENT_DB(a3)
        beq.s   .contents
.chest: cmpi.b  #9,ENT_DB(a3)
        bne.s   .dc_nxt
.contents:
        move.w  ENT_W2(a3),d0           ; head OID inside chest
        cmpi.w  #$FFFE,d0
        beq.s   .dc_nxt
        cmpi.w  #$FFFF,d0
        beq.s   .dc_nxt
        movem.l d7/a3,-(sp)
        move.w  d7,d1
        lsl.w   #2,d1
        lea     cs_rows,a0
        move.l  (a0,d1.w),cs_incoming
        addq.l  #2,cs_incoming
        move.w  d7,dio_parent_idx
        moveq   #0,d4
        move.b  ENT_LVL(a3),d4
        moveq   #0,d5
        move.b  ENT_X(a3),d5
        moveq   #0,d6
        move.b  ENT_Y(a3),d6
        moveq   #1,d7                   ; floor tile type
        moveq   #1,d3                   ; is_chest_child = 1
        bsr     dl_import_chain
        movem.l (sp)+,d7/a3
        bcs.w   .dl_err
.dc_nxt:
        adda.w  #ED_ENT_SZ,a3
        addq.w  #1,d7
        bra.w   .dc_lp

.dl_limit:
        moveq   #-2,d0
        bra.s   .dl_return
.dl_ok: tst.w   ed_terrain
        beq.s   .regular_count
        move.w  cs_heads,d0
        add.w   d0,d0
        movea.l dio_obj_ptr,a0
        adda.w  d0,a0
.spare: cmpa.l  dio_txt_ptr,a0
        bhs.s   .start
        cmpi.w  #$ffff,(a0)+
        bne.s   .dl_err
        bra.s   .spare
.start:
        ; Display the real new-adventure start, not the MINI.DAT entrance.
        ; The packed header remains untouched.
        move.w  #22,ed_start_x
        move.w  #18,ed_start_y
        move.w  #2,ed_start_dir
        moveq   #0,d0
        bra.s   .dl_return
.regular_count:
        move.w  dio_ent_cnt,d0
        cmp.w   dio_ent_hi,d0
        bne.s   .dl_err
        move.w  dio_db_cnt+4,d0
        cmp.w   dio_txt_cnt,d0
        bne.s   .dl_err
        moveq   #0,d0
.dl_return:
        movem.l (sp)+,d1-d7/a0-a6
        rts
.dl_err:
        moveq   #-1,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts

; Helper: walk an OID chain into ed_ents
; d0.w=head_oid, d4.w=lv, d5.w=x, d6.w=y, d7.b=tile_type, d3.b=is_chest_child
dl_import_chain:
        move.w  #64,dio_guard
.ic_lp: subq.w  #1,dio_guard
        ble.w   .ic_fail
        cmpi.w  #$FFFE,d0
        beq.w   .ic_out
        cmpi.w  #$FFFF,d0
        beq.w   .ic_out
        move.w  d0,d1                   ; save oid
        move.w  d0,d2
        lsr.w   #8,d2
        lsr.w   #2,d2
        andi.w  #15,d2                  ; db
        lea     dio_db_cnt,a0
        move.w  d2,d0
        add.w   d0,d0
        move.w  (a0,d0.w),d0            ; count
        move.w  d1,d1
        move.w  d1,-(sp)
        andi.w  #$03FF,d1               ; ri
        cmp.w   d0,d1
        bhs.w   .ic_pop_out
        lea     db_rec_sizes,a0
        moveq   #0,d0
        move.b  (a0,d2.w),d0            ; rec_sz
        beq.w   .ic_pop_out
        lea     dio_db_ptrs,a0
        move.w  d2,-(sp)
        lsl.w   #2,d2
        movea.l (a0,d2.w),a2
        move.w  (sp)+,d2
        mulu.w  d1,d0
        adda.l  d0,a2                   ; rec ptr
        move.w  (sp)+,d1                ; restore full oid
        move.w  (a2),dio_next_oid       ; next oid

        ; Allocate unpacked entity
        movem.l d1-d7/a2,-(sp)
        bsr     alloc_ent
        move.w  d0,dio_new_ent
        move.l  a0,dio_new_ptr
        movem.l (sp)+,d1-d7/a2
        tst.w   dio_new_ent
        bmi.w   .ic_fail
        movea.l dio_new_ptr,a0
        tst.w   ed_terrain
        beq.w   .plain
        move.w  d1,d0
        andi.w  #$3fff,d0
        lea     cs_seen,a1
        tst.b   (a1,d0.w)
        bne.w   .ic_fail
        st      (a1,d0.w)
        move.w  dio_new_ent,d0
        lsl.w   #2,d0
        lea     cs_rows,a1
        move.l  a2,(a1,d0.w)
        lea     cs_links,a1
        move.l  cs_incoming,(a1,d0.w)
        move.l  a2,cs_incoming
        cmpi.w  #4,d2
        bne.s   .scroll
        ; A floor can only display the species in its graphics list.
        movea.l dio_tail_ptr,a1
        move.w  dio_n_mon,d0
        move.l  d1,-(sp)
        move.b  4(a2),d1
        bra.s   .test_mon
.mon:   cmp.b   (a1)+,d1
        beq.s   .allowed
.test_mon:
        dbf     d0,.mon
        addq.l  #4,sp
        bra.w   .ic_fail
.allowed:
        move.l  (sp)+,d1
.scroll:
        cmpi.w  #7,d2
        bne.s   .text
        move.w  2(a2),d0
        andi.w  #1023,d0
        cmp.w   dio_db_cnt+4,d0
        bhs.w   .ic_fail
.text:  cmpi.w  #2,d2
        bne.s   .plain
        move.w  2(a2),d0
        lsr.w   #3,d0
        cmp.w   dio_txt_wc,d0
        bhs.w   .ic_fail
.plain: move.b  d4,ENT_LVL(a0)
        move.b  d5,ENT_X(a0)
        move.b  d6,ENT_Y(a0)
        move.b  d2,ENT_DB(a0)
        move.w  d1,d0
        lsr.w   #8,d0
        lsr.w   #6,d0
        andi.w  #3,d0
        move.b  d0,ENT_SIDE(a0)
        move.w  d1,ENT_ORIG_OID(a0)
        tst.b   d3
        beq.s   .ic_no_ch
        move.b  #1,ENT_FLAGS(a0)
        move.w  dio_parent_idx,ENT_CHEST_ID(a0)
.ic_no_ch:
        ; Copy record payload words
        lea     db_rec_sizes,a1
        moveq   #0,d0
        move.b  (a1,d2.w),d0
        cmpi.w  #4,d0
        blt.s   .ic_sp
        move.w  2(a2),ENT_W2(a0)
        cmpi.w  #6,d0
        blt.s   .ic_sp
        move.w  4(a2),ENT_W4(a0)
        cmpi.w  #8,d0
        blt.s   .ic_sp
        move.w  6(a2),ENT_W6(a0)
        cmpi.w  #16,d0
        blt.s   .ic_sp
        move.w  8(a2),ENT_W8(a0)
        move.w  10(a2),ENT_W10(a0)
        move.w  12(a2),ENT_W12(a0)
        move.w  14(a2),ENT_W14(a0)
.ic_sp:
        ; Resolve DB-specific slots/texts
        cmpi.w  #0,d2                   ; DB0 Door ornament slot -> raw DORN_*
        bne.s   .ic_d2
        move.w  ENT_W2(a0),d0
        lsr.w   #1,d0
        andi.w  #15,d0
        beq.w   .ic_nxt
        cmp.w   dio_n_dorn,d0
        bhi.w   .ic_nxt
        movea.l dio_tail_ptr,a1
        adda.w  dio_n_mon,a1
        adda.w  dio_n_wall,a1
        adda.w  dio_n_flr,a1
        subq.w  #1,d0
        moveq   #0,d1
        move.b  (a1,d0.w),d1
        move.w  d1,ENT_RAW_GFX(a0)
        andi.w  #$FFE1,ENT_W2(a0)       ; clear slot bits 1..4
        bra.w   .ic_nxt
.ic_d2: cmpi.w  #2,d2                   ; DB2 Wall Text -> decode ASCII into ed_texts
        bne.s   .ic_d3
        ; Only cache as many previews as fit. CSB saves packed DB2.
        cmpi.w  #ED_MAX_TXTS,dio_txt_cnt
        bhs.w   .ic_nxt
        movem.l d2-d7/a0,-(sp)
        bsr     alloc_txt
        move.w  d0,dio_tmp_ti
        move.l  a1,dio_tmp_tp
        movem.l (sp)+,d2-d7/a0
        tst.w   dio_tmp_ti
        bmi.w   .ic_fail
        move.w  dio_tmp_ti,ENT_TXT_IDX(a0)
        movem.l d0-d7/a0-a1,-(sp)
        move.w  ENT_W2(a0),d0
        lsr.w   #3,d0
        movea.l dio_txt_ptr,a0
        movea.l dio_tmp_tp,a1
        move.w  #ED_TXT_SZ-1,d1
        bsr     dun_text_decode
        movem.l (sp)+,d0-d7/a0-a1
        bra.s   .ic_nxt
.ic_d3: cmpi.w  #3,d2                   ; DB3 Actuator gfx slot -> raw WGFX/FGFX
        bne.s   .ic_nxt
        move.w  ENT_W4(a0),d0
        lsr.w   #8,d0
        lsr.w   #4,d0
        andi.w  #15,d0
        beq.s   .ic_nxt
        movea.l dio_tail_ptr,a1
        adda.w  dio_n_mon,a1
        tst.b   d7                      ; tile_type==0 -> wall_gfx
        bne.s   .ic_flr
        cmp.w   dio_n_wall,d0
        bhi.s   .ic_nxt
        subq.w  #1,d0
        moveq   #0,d1
        move.b  (a1,d0.w),d1
        move.w  d1,ENT_RAW_GFX(a0)
        andi.w  #$0FFF,ENT_W4(a0)
        bra.s   .ic_nxt
.ic_flr:
        adda.w  dio_n_wall,a1
        cmp.w   dio_n_flr,d0
        bhi.s   .ic_nxt
        subq.w  #1,d0
        moveq   #0,d1
        move.b  (a1,d0.w),d1
        move.w  d1,ENT_RAW_GFX(a0)
        andi.w  #$0FFF,ENT_W4(a0)
.ic_nxt:
        move.w  dio_next_oid,d0
        bra.w   .ic_lp
.ic_pop_out:
        addq.l  #2,sp
.ic_fail:
        ori.b   #1,ccr
        rts
.ic_out:
        andi.b  #$fe,ccr
        rts

; ---- Validate current Editor Dungeon ----
; dun_validate() -> d0.w (0=OK, >0=err code), a0=status message
dun_validate:
        tst.w   ed_terrain
        beq.s   .normal
        lea     s_csb_valid(pc),a0
        moveq   #0,d0
        rts
.normal:
        movem.l d1-d7/a1-a3,-(sp)
        move.w  ed_n_lvl,d0
        beq.w   .dv_nlvl
        cmpi.w  #ED_MAX_LVLS,d0
        bhi.w   .dv_nlvl

        ; Check start tile is walkable on L0 (floor=1, stairs=3, tele=5)
        lea     ed_w,a0
        moveq   #0,d1
        move.b  (a0),d1
        lea     ed_h,a0
        moveq   #0,d2
        move.b  (a0),d2
        cmp.w   ed_start_x,d1
        bls.w   .dv_soob
        cmp.w   ed_start_y,d2
        bls.w   .dv_soob
        move.w  ed_start_x,d0
        lsl.w   #5,d0
        add.w   ed_start_y,d0
        lea     ed_tiles,a0
        move.b  (a0,d0.w),d0
        lsr.b   #5,d0
        cmpi.b  #1,d0
        beq.s   .dv_st_ok
        cmpi.b  #3,d0
        beq.s   .dv_st_ok
        cmpi.b  #5,d0
        bne.w   .dv_swalk
.dv_st_ok:

        ; Check stairs down on L align with stairs up on L+1
        moveq   #0,d7                   ; lv
.dv_sl: move.w  ed_n_lvl,d0
        subq.w  #1,d0
        cmp.w   d0,d7
        bge.w   .dv_mir
        lea     ed_w,a0
        moveq   #0,d4
        move.b  (a0,d7.w),d4
        lea     ed_h,a0
        moveq   #0,d5
        move.b  (a0,d7.w),d5
        moveq   #0,d2                   ; x
.dv_sx: cmp.w   d4,d2
        bge.w   .dv_sl_n
        moveq   #0,d3                   ; y
.dv_sy: cmp.w   d5,d3
        bge.w   .dv_sx_n
        move.w  d7,d0
        lsl.w   #8,d0
        lsl.w   #2,d0
        move.w  d2,d1
        lsl.w   #5,d1
        add.w   d1,d0
        add.w   d3,d0
        lea     ed_tiles,a0
        move.b  (a0,d0.w),d0
        move.b  d0,d1
        lsr.b   #5,d1
        cmpi.b  #3,d1                   ; TILE_STAIRS?
        bne.w   .dv_sy_n
        btst    #2,d0                   ; up bit clear = stairs DOWN
        bne.w   .dv_sy_n
        ; nx = x + xoff[lv] - xoff[lv+1], ny = y + yoff[lv] - yoff[lv+1]
        lea     ed_xoff,a0
        moveq   #0,d0
        move.b  (a0,d7.w),d0
        move.w  d2,d1
        add.w   d0,d1
        moveq   #0,d0
        move.b  1(a0,d7.w),d0
        sub.w   d0,d1                   ; nx
        lea     ed_yoff,a0
        moveq   #0,d0
        move.b  (a0,d7.w),d0
        move.w  d3,d6
        add.w   d0,d6
        moveq   #0,d0
        move.b  1(a0,d7.w),d0
        sub.w   d0,d6                   ; ny
        lea     ed_w,a0
        moveq   #0,d0
        move.b  1(a0,d7.w),d0
        cmp.w   d0,d1
        bhs.w   .dv_st_err
        lea     ed_h,a0
        moveq   #0,d0
        move.b  1(a0,d7.w),d0
        cmp.w   d0,d6
        bhs.w   .dv_st_err
        move.w  d7,d0
        addq.w  #1,d0
        lsl.w   #8,d0
        lsl.w   #2,d0
        lsl.w   #5,d1
        add.w   d1,d0
        add.w   d6,d0
        lea     ed_tiles,a0
        move.b  (a0,d0.w),d0
        move.b  d0,d1
        lsr.b   #5,d1
        cmpi.b  #3,d1
        bne.w   .dv_st_err
        btst    #2,d0                   ; must be stairs UP
        beq.w   .dv_st_err
.dv_sy_n:
        addq.w  #1,d3
        bra.w   .dv_sy
.dv_sx_n:
        addq.w  #1,d2
        bra.w   .dv_sx
.dv_sl_n:
        addq.w  #1,d7
        bra.w   .dv_sl

.dv_mir:
        ; Check DM engine invariant: levels with Champion Mirror (DB3 at==127) must have 0 monsters
        ; Use 32-bit registers d3 (mirrors) & d4 (monsters) since memory bset is modulo-8!
        moveq   #0,d3
        moveq   #0,d4
        move.w  dio_ent_hi,d0
        beq.s   .dv_mir_ok
        subq.w  #1,d0
        lea     ed_ents,a0
.dv_ml: tst.b   ENT_USED(a0)
        beq.s   .dv_mn
        moveq   #0,d1
        move.b  ENT_LVL(a0),d1
        cmpi.b  #4,ENT_DB(a0)
        bne.s   .dv_mc3
        bset    d1,d4
        bra.s   .dv_mn
.dv_mc3:
        cmpi.b  #3,ENT_DB(a0)
        bne.s   .dv_mn
        move.w  ENT_W2(a0),d2
        andi.w  #$7F,d2
        cmpi.w  #127,d2
        bne.s   .dv_mc6
        bset    d1,d3
        bra.s   .dv_mn
.dv_mc6:
        cmpi.w  #6,d2                   ; monster generator
        bne.s   .dv_mn
        bset    d1,d4
.dv_mn: adda.w  #ED_ENT_SZ,a0
        dbf     d0,.dv_ml
        and.w   d4,d3
        bne.s   .dv_mir_err
.dv_mir_ok:

        ; Check compiled size <= 34,000 B by test-compiling into ed_io_buf
        lea     ed_io_buf,a0
        bsr     dun_compile_buf
        tst.l   d0
        bmi.s   .dv_cmp_err
        cmpi.l  #ED_MAX_DUN_SZ,d0
        bhi.s   .dv_sz_err

        moveq   #0,d0
        lea     s_val_ok,a0
        movem.l (sp)+,d1-d7/a1-a3
        rts
.dv_nlvl:
        moveq   #1,d0
        lea     s_val_nlvl,a0
        movem.l (sp)+,d1-d7/a1-a3
        rts
.dv_soob:
        moveq   #2,d0
        lea     s_val_soob,a0
        movem.l (sp)+,d1-d7/a1-a3
        rts
.dv_swalk:
        moveq   #3,d0
        lea     s_val_swalk,a0
        movem.l (sp)+,d1-d7/a1-a3
        rts
.dv_st_err:
        moveq   #4,d0
        lea     s_val_stairs,a0
        movem.l (sp)+,d1-d7/a1-a3
        rts
.dv_mir_err:
        moveq   #5,d0
        lea     s_val_mir,a0
        movem.l (sp)+,d1-d7/a1-a3
        rts
.dv_cmp_err:
        moveq   #6,d0
        lea     s_val_cmp,a0
        movem.l (sp)+,d1-d7/a1-a3
        rts
.dv_sz_err:
        moveq   #7,d0
        lea     s_val_sz,a0
        movem.l (sp)+,d1-d7/a1-a3
        rts

; ---- Auto-Compile Editor Workspace -> Pure Atari ST v1.2 .DUN Binary ----
; dun_compile_buf(a0=out_buf) -> d0.l = byte length or <0 on error
; In terrain mode ed_io_buf retains the exact imported image. Only
; write editable tiles, never regenerate order-sensitive CSB records.
csb_store_tiles:
        movem.l d1-d7/a0-a4,-(sp)
        movea.l dio_descs_ptr,a1
        lea     ed_tiles,a2
        moveq   #0,d7
.level: movea.l dio_map_ptr,a3
        adda.w  (a1),a3
        lea     ed_w,a0
        moveq   #0,d4
        move.b  (a0,d7.w),d4
        subq.w  #1,d4
        lea     ed_h,a0
        moveq   #0,d5
        move.b  (a0,d7.w),d5
        subq.w  #1,d5
        movea.l a2,a4
.col:   move.w  d5,d3
        movea.l a4,a0
.row:   move.b  (a0)+,d0
        cmp.b   (a3),d0
        beq.s   .same
        move.b  (a3),d1
        or.b    d0,d1
        andi.b  #$DF,d1
        bne.s   .invalid
        move.b  d0,(a3)
.same:  addq.l  #1,a3
        dbf     d3,.row
        lea     32(a4),a4
        dbf     d4,.col
        lea     1024(a2),a2
        lea     16(a1),a1
        addq.w  #1,d7
        cmp.w   ed_n_lvl,d7
        blt.s   .level
        move.l  dio_file_len,d0
        bra.s   .done
.invalid:
        moveq   #-1,d0
.done:  movem.l (sp)+,d1-d7/a0-a4
        rts
s_csb_valid: dc.b "CSB  PACKED OBJECT LINKS CHECKED",0
        even

dun_compile_buf:
        tst.w   ed_terrain
        bne.w   csb_store_tiles
        movem.l d1-d7/a0-a6,-(sp)
        movea.l a0,a6                   ; out base

        ; 1. Zero db_counts[16] & assign ENT_ORIG_IDX per DB
        lea     dio_db_cnt,a0
        moveq   #15,d0
.dc_z:  clr.w   (a0)+
        dbf     d0,.dc_z
        move.w  dio_ent_hi,d4
        beq.s   .dc_ai_dn
        subq.w  #1,d4
        lea     ed_ents,a0
.dc_ai: tst.b   ENT_USED(a0)
        beq.s   .dc_an
        moveq   #0,d0
        move.b  ENT_DB(a0),d0
        cmpi.w  #16,d0
        bhs.s   .dc_an
        lea     dio_db_cnt,a1
        move.w  d0,d1
        add.w   d1,d1
        move.w  (a1,d1.w),d2
        cmpi.w  #1024,d2
        bhs.w   .dc_err
        move.w  d2,ENT_ORIG_IDX(a0)
        addq.w  #1,d2
        move.w  d2,(a1,d1.w)
.dc_an: adda.w  #ED_ENT_SZ,a0
        dbf     d4,.dc_ai
.dc_ai_dn:

        ; 2. Header placeholder (44 B) + LEVEL_DESCS placeholder (n_lvl * 16 B)
        lea     44(a6),a5               ; descs ptr
        move.l  a5,dio_descs_ptr
        move.w  ed_n_lvl,d0
        lsl.w   #4,d0
        lea     (a5,d0.w),a4            ; col_obj_idx ptr
        move.l  a4,dio_col_ptr

        ; Count total cols
        moveq   #0,d5
        moveq   #0,d4
.dc_cc: cmp.w   ed_n_lvl,d4
        bge.s   .dc_ol
        lea     ed_w,a0
        moveq   #0,d0
        move.b  (a0,d4.w),d0
        add.w   d0,d5
        addq.w  #1,d4
        bra.s   .dc_cc
.dc_ol: add.w   d5,d5
        lea     (a4,d5.w),a3            ; obj_list ptr
        move.l  a3,dio_obj_ptr

        ; 3. Build COL_OBJ_IDX, OBJ_LIST, and clear/set tile bit 4 (wait: map written later)
        clr.w   dio_obj_wc
        moveq   #0,d7                   ; lv
.dc_ov: cmp.w   ed_n_lvl,d7
        bge.w   .dc_tx
        lea     ed_w,a0
        moveq   #0,d4
        move.b  (a0,d7.w),d4            ; w
        lea     ed_h,a0
        moveq   #0,d5
        move.b  (a0,d7.w),d5            ; h
        moveq   #0,d2                   ; x
.dc_ox: cmp.w   d4,d2
        bge.s   .dc_ovn
        move.w  dio_obj_wc,(a4)+        ; col_obj_idx[col]
        moveq   #0,d3                   ; y
.dc_oy: cmp.w   d5,d3
        bge.s   .dc_oxn
        ; Find first non-chest-child entity on (lv, x, y) & stamp tile bit 4 directly
        bsr     dc_find_tile_head
        move.w  d7,d1
        lsl.w   #8,d1
        lsl.w   #2,d1
        move.w  d2,d6
        lsl.w   #5,d6
        add.w   d6,d1
        add.w   d3,d1
        lea     ed_tiles,a0
        cmpi.w  #$FFFF,d0
        beq.s   .dc_oy_clr
        bset    #4,(a0,d1.w)
        move.w  d0,(a3)+                ; obj_list[ci] = head oid
        addq.w  #1,dio_obj_wc
        bra.s   .dc_oyn
.dc_oy_clr:
        bclr    #4,(a0,d1.w)
.dc_oyn:
        addq.w  #1,d3
        bra.s   .dc_oy
.dc_oxn:
        addq.w  #1,d2
        bra.s   .dc_ox
.dc_ovn:
        addq.w  #1,d7
        bra.w   .dc_ov

.dc_tx:
        ; 4. Encode all active DB2 texts into TEXT_DATA starting at a3
        move.l  a3,dio_txt_ptr
        clr.w   dio_txt_wc
        move.w  dio_ent_hi,d4
        beq.s   .dc_tl_dn
        subq.w  #1,d4
        lea     ed_ents,a0
.dc_tl: tst.b   ENT_USED(a0)
        beq.s   .dc_tn
        cmpi.b  #2,ENT_DB(a0)
        bne.s   .dc_tn
        move.w  ENT_TXT_IDX(a0),d0
        cmpi.w  #ED_MAX_TXTS,d0
        bhs.s   .dc_tn
        move.w  dio_txt_wc,d1           ; word offset
        move.w  d1,d2
        lsl.w   #3,d2
        move.w  ENT_W2(a0),d5
        andi.w  #1,d5                   ; preserve visible bit
        or.w    d2,d5
        move.w  d5,ENT_W2(a0)
        movem.l d4/a0/a3,-(sp)
        mulu.w  #ED_TXT_SZ,d0
        lea     ed_texts,a0
        adda.l  d0,a0
        movea.l a3,a1
        bsr     dun_text_encode
        move.w  d0,dio_tmp_ti
        movem.l (sp)+,d4/a0/a3
        move.w  dio_tmp_ti,d0
        add.w   d0,dio_txt_wc
        add.w   d0,d0
        adda.w  d0,a3
.dc_tn: adda.w  #ED_ENT_SZ,a0
        dbf     d4,.dc_tl
.dc_tl_dn:

        ; 5. Reserve DB0..DB15 space and record dio_db_ptrs
        lea     dio_db_ptrs,a1
        lea     dio_db_cnt,a2
        lea     db_rec_sizes,a4
        moveq   #0,d4
.dc_dp: move.l  a3,(a1)+
        move.w  (a2)+,d0
        moveq   #0,d1
        move.b  (a4)+,d1
        mulu.w  d1,d0
        adda.l  d0,a3
        addq.w  #1,d4
        cmpi.w  #16,d4
        blt.s   .dc_dp
        move.l  a3,dio_map_ptr          ; map_data start

        ; 6. Build map_data + allow-lists + emit DB records + patch links/slots
        clr.w   dio_map_sz
        moveq   #0,d7                   ; lv
.dc_ml: cmp.w   ed_n_lvl,d7
        bge.w   .dc_fin
        lea     ed_w,a0
        moveq   #0,d4
        move.b  (a0,d7.w),d4
        lea     ed_h,a0
        moveq   #0,d5
        move.b  (a0,d7.w),d5

        ; Reset per-level allow-lists
        clr.w   dio_n_mon
        clr.w   dio_n_wall
        clr.w   dio_n_flr
        clr.w   dio_n_dorn

        ; Record map_off in LEVEL_DESCS[lv]
        move.l  a3,d0
        sub.l   dio_map_ptr,d0
        move.w  d0,(a5)                 ; map_off
        lea     ed_raw_mid,a0
        move.w  d7,d1
        lsl.w   #2,d1
        move.l  (a0,d1.w),2(a5)
        lea     ed_xoff,a0
        move.b  (a0,d7.w),6(a5)
        lea     ed_yoff,a0
        move.b  (a0,d7.w),7(a5)
        move.w  d5,d0
        subq.w  #1,d0
        lsl.w   #8,d0
        lsl.w   #3,d0
        move.w  d4,d1
        subq.w  #1,d1
        lsl.w   #6,d1
        or.w    d1,d0
        or.w    d7,d0
        move.w  d0,8(a5)                ; w8

        ; Emit column-major tiles (bit 4 already stamped accurately in Pass 3!)
        moveq   #0,d2                   ; x
.dc_mx: cmp.w   d4,d2
        bge.s   .dc_ml_al
        moveq   #0,d3                   ; y
.dc_my: cmp.w   d5,d3
        bge.s   .dc_mxn
        move.w  d7,d0
        lsl.w   #8,d0
        lsl.w   #2,d0
        move.w  d2,d1
        lsl.w   #5,d1
        add.w   d1,d0
        add.w   d3,d0
        lea     ed_tiles,a0
        move.b  (a0,d0.w),(a3)+
        addq.w  #1,d3
        bra.s   .dc_my
.dc_mxn:
        addq.w  #1,d2
        bra.s   .dc_mx

.dc_ml_al:
        ; Collect allow-lists & emit DB records for all entities on level d7
        move.w  dio_ent_hi,d6
        beq.w   .dc_el_dn
        subq.w  #1,d6
        lea     ed_ents,a2
.dc_el: tst.b   ENT_USED(a2)
        beq.w   .dc_en
        moveq   #0,d0
        move.b  ENT_LVL(a2),d0
        cmp.w   d7,d0
        bne.w   .dc_en
        ; Determine tile type
        moveq   #0,d0
        move.b  ENT_X(a2),d0
        lsl.w   #5,d0
        moveq   #0,d1
        move.b  ENT_Y(a2),d1
        add.w   d1,d0
        move.w  d7,d1
        lsl.w   #8,d1
        lsl.w   #2,d1
        add.w   d1,d0
        lea     ed_tiles,a0
        move.b  (a0,d0.w),d0
        lsr.b   #5,d0
        move.b  d0,dio_cur_tb

        ; Copy words to DB record ptr
        moveq   #0,d2
        move.b  ENT_DB(a2),d2
        move.w  ENT_ORIG_IDX(a2),d1
        lea     db_rec_sizes,a0
        moveq   #0,d0
        move.b  (a0,d2.w),d0
        lea     dio_db_ptrs,a0
        move.w  d2,-(sp)
        lsl.w   #2,d2
        movea.l (a0,d2.w),a1
        move.w  (sp)+,d2
        mulu.w  d1,d0
        adda.l  d0,a1                   ; DB rec dst
        move.w  #$FFFE,(a1)             ; default end-of-chain (patched below)
        lea     db_rec_sizes,a0
        moveq   #0,d0
        move.b  (a0,d2.w),d0
        move.w  ENT_W2(a2),2(a1)
        cmpi.w  #6,d0
        blt.s   .dc_sp
        move.w  ENT_W4(a2),4(a1)
        cmpi.w  #8,d0
        blt.s   .dc_sp
        move.w  ENT_W6(a2),6(a1)
        cmpi.w  #16,d0
        blt.s   .dc_sp
        move.w  ENT_W8(a2),8(a1)
        move.w  ENT_W10(a2),10(a1)
        move.w  ENT_W12(a2),12(a1)
        move.w  ENT_W14(a2),14(a1)
.dc_sp:
        ; Populate allow-lists & patch slot indices
        cmpi.w  #0,d2                   ; DB0 door ornament
        bne.s   .dc_s3
        move.w  ENT_RAW_GFX(a2),d0
        cmpi.w  #$FFFF,d0
        beq.w   .dc_en
        lea     dio_dorn_lst,a0
        lea     dio_n_dorn,a4
        bsr     dc_ensure_list
        bmi.w   .dc_err
        andi.w  #$FFE1,2(a1)
        lsl.w   #1,d0
        or.w    d0,2(a1)
        bra.w   .dc_en
.dc_s3: cmpi.w  #3,d2                   ; DB3 actuator gfx & monster gen
        bne.s   .dc_s4
        move.w  ENT_W2(a2),d0
        andi.w  #$7F,d0
        cmpi.w  #6,d0                   ; monster generator
        bne.s   .dc_s3g
        move.w  ENT_W6(a2),d0
        lsr.w   #6,d0
        andi.w  #31,d0
        lea     dio_mon_lst,a0
        lea     dio_n_mon,a4
        bsr     dc_ensure_list
        bmi.w   .dc_err
.dc_s3g:
        move.w  ENT_RAW_GFX(a2),d0
        cmpi.w  #$FFFF,d0
        beq.s   .dc_en
        tst.b   dio_cur_tb
        bne.s   .dc_s3f
        lea     dio_wall_lst,a0
        lea     dio_n_wall,a4
        bsr     dc_ensure_list
        bmi.w   .dc_err
        bra.s   .dc_s3p
.dc_s3f:
        lea     dio_flr_lst,a0
        lea     dio_n_flr,a4
        bsr     dc_ensure_list
        bmi.w   .dc_err
.dc_s3p:
        andi.w  #$0FFF,4(a1)
        lsl.w   #8,d0
        lsl.w   #4,d0
        or.w    d0,4(a1)
        bra.s   .dc_en
.dc_s4: cmpi.w  #4,d2                   ; DB4 monster type
        bne.s   .dc_en
        move.w  ENT_W4(a2),d0           ; mon_type is byte 4 = high byte of ENT_W4
        lsr.w   #8,d0
        lea     dio_mon_lst,a0
        lea     dio_n_mon,a4
        bsr     dc_ensure_list
        bmi.w   .dc_err
.dc_en: adda.w  #ED_ENT_SZ,a2
        dbf     d6,.dc_el
.dc_el_dn:

        ; Write tail bytes: mon + wall + flr + dorn
        lea     dio_mon_lst,a0
        move.w  dio_n_mon,d0
        bsr     dc_emit_bytes
        lea     dio_wall_lst,a0
        move.w  dio_n_wall,d0
        bsr     dc_emit_bytes
        lea     dio_flr_lst,a0
        move.w  dio_n_flr,d0
        bsr     dc_emit_bytes
        lea     dio_dorn_lst,a0
        move.w  dio_n_dorn,d0
        bsr     dc_emit_bytes

        ; Finalize w10, w12, w14 in LEVEL_DESCS[lv]
        lea     ed_rflr,a0
        moveq   #0,d0
        move.b  (a0,d7.w),d0
        lsl.w   #4,d0
        or.w    dio_n_flr,d0
        lsl.w   #4,d0
        lea     ed_rwall,a0
        moveq   #0,d1
        move.b  (a0,d7.w),d1
        or.w    d1,d0
        lsl.w   #4,d0
        or.w    dio_n_wall,d0
        move.w  d0,10(a5)               ; w10

        lea     ed_diff,a0
        moveq   #0,d0
        move.b  (a0,d7.w),d0
        lsl.w   #4,d0
        lea     ed_dorn_hi,a0
        moveq   #0,d1
        move.b  (a0,d7.w),d1
        or.w    d1,d0
        lsl.w   #4,d0
        or.w    dio_n_mon,d0
        lsl.w   #4,d0
        or.w    dio_n_dorn,d0
        move.w  d0,12(a5)               ; w12

        lea     ed_door2,a0
        moveq   #0,d0
        move.b  (a0,d7.w),d0
        lsl.w   #4,d0
        lea     ed_door1,a0
        moveq   #0,d1
        move.b  (a0,d7.w),d1
        or.w    d1,d0
        lsl.w   #4,d0
        lea     ed_fset,a0
        moveq   #0,d1
        move.b  (a0,d7.w),d1
        or.w    d1,d0
        lsl.w   #4,d0
        lea     ed_wset,a0
        moveq   #0,d1
        move.b  (a0,d7.w),d1
        or.w    d1,d0
        move.w  d0,14(a5)               ; w14

        lea     16(a5),a5
        addq.w  #1,d7
        bra.w   .dc_ml

.dc_fin:
        ; 7. Link per-tile chains and DB9 chest content chains
        bsr     dc_link_all_chains

        ; 8. Write 44-byte header
        move.l  a3,d0
        sub.l   dio_map_ptr,d0
        move.w  d0,dio_map_sz
        move.w  ed_seed,(a6)
        move.w  d0,2(a6)
        move.b  ed_n_lvl+1,4(a6)
        move.b  ed_pad+1,5(a6)
        move.w  dio_txt_wc,6(a6)
        move.w  ed_start_dir,d0
        lsl.w   #5,d0
        or.w    ed_start_y,d0
        lsl.w   #5,d0
        or.w    ed_start_x,d0
        move.w  d0,8(a6)
        move.w  dio_obj_wc,10(a6)
        lea     dio_db_cnt,a0
        lea     12(a6),a1
        moveq   #15,d0
.dc_hc: move.w  (a0)+,(a1)+
        dbf     d0,.dc_hc

        move.l  a3,d0
        sub.l   a6,d0                   ; total byte length
        movem.l (sp)+,d1-d7/a0-a6
        rts
.dc_err:
        moveq   #-1,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts

; Helper: find first non-chest-child entity on (d7=lv, d2=x, d3=y) -> d0.w = OID or -1
dc_find_tile_head:
        movem.l a0/d4,-(sp)
        move.w  dio_ent_hi,d4
        beq.s   .fh_no
        subq.w  #1,d4
        lea     ed_ents,a0
.fh_lp: tst.b   ENT_USED(a0)
        beq.s   .fh_n
        btst    #0,ENT_FLAGS(a0)
        bne.s   .fh_n
        cmp.b   ENT_LVL(a0),d7
        bne.s   .fh_n
        cmp.b   ENT_X(a0),d2
        bne.s   .fh_n
        cmp.b   ENT_Y(a0),d3
        bne.s   .fh_n
        bsr     dc_ent_oid
        movem.l (sp)+,a0/d4
        rts
.fh_n:  adda.w  #ED_ENT_SZ,a0
        dbf     d4,.fh_lp
.fh_no: moveq   #-1,d0
        movem.l (sp)+,a0/d4
        rts

; Helper: build OID for entity at a0 -> d0.w
dc_ent_oid:
        moveq   #0,d0
        move.b  ENT_SIDE(a0),d0
        lsl.w   #4,d0
        moveq   #0,d1
        move.b  ENT_DB(a0),d1
        or.w    d1,d0
        lsl.w   #8,d0
        lsl.w   #2,d0
        or.w    ENT_ORIG_IDX(a0),d0
        rts

; Helper: get DB record ptr for entity at a0 -> a1
dc_ent_dbptr:
        moveq   #0,d0
        move.b  ENT_DB(a0),d0
        lea     db_rec_sizes,a1
        moveq   #0,d1
        move.b  (a1,d0.w),d1
        mulu.w  ENT_ORIG_IDX(a0),d1
        lea     dio_db_ptrs,a1
        lsl.w   #2,d0
        movea.l (a1,d0.w),a1
        adda.l  d1,a1
        rts

; Helper: link every entity's next pointer within its tile or parent chest
dc_link_all_chains:
        movem.l d0-d7/a0-a3,-(sp)
        tst.w   dio_ent_hi
        beq.w   .lch_d
        ; Pass 1: link tile chains (non-chest-child)
        lea     ed_ents,a2
        moveq   #0,d7                   ; i
.lc_o:  cmp.w   dio_ent_hi,d7
        bge.s   .lc_ch
        tst.b   ENT_USED(a2)
        beq.s   .lc_on
        btst    #0,ENT_FLAGS(a2)
        bne.s   .lc_on
        ; Search for next entity after index d7 with same (lvl,x,y)
        lea     ED_ENT_SZ(a2),a3
        move.w  d7,d6
        addq.w  #1,d6
.lc_i:  cmp.w   dio_ent_hi,d6
        bge.s   .lc_on
        tst.b   ENT_USED(a3)
        beq.s   .lc_in
        btst    #0,ENT_FLAGS(a3)
        bne.s   .lc_in
        move.b  ENT_LVL(a2),d0
        cmp.b   ENT_LVL(a3),d0
        bne.s   .lc_in
        move.b  ENT_X(a2),d0
        cmp.b   ENT_X(a3),d0
        bne.s   .lc_in
        move.b  ENT_Y(a2),d0
        cmp.b   ENT_Y(a3),d0
        bne.s   .lc_in
        movea.l a3,a0
        bsr     dc_ent_oid
        move.w  d0,d5
        movea.l a2,a0
        bsr     dc_ent_dbptr
        move.w  d5,(a1)
        bra.s   .lc_on
.lc_in: adda.w  #ED_ENT_SZ,a3
        addq.w  #1,d6
        bra.s   .lc_i
.lc_on: adda.w  #ED_ENT_SZ,a2
        addq.w  #1,d7
        bra.s   .lc_o

.lc_ch:
        ; Pass 2: link DB9 chest contents
        lea     ed_ents,a2
        moveq   #0,d7                   ; parent idx
.lch_o: cmp.w   dio_ent_hi,d7
        bge.s   .lch_d
        tst.b   ENT_USED(a2)
        beq.s   .lch_n
        cmpi.b  #9,ENT_DB(a2)
        bne.s   .lch_n
        move.w  #$FFFE,d5               ; head oid
        lea     ed_ents,a3
        move.w  dio_ent_hi,d6
        subq.w  #1,d6
.lch_i: tst.b   ENT_USED(a3)
        beq.s   .lch_in
        btst    #0,ENT_FLAGS(a3)
        beq.s   .lch_in
        cmp.w   ENT_CHEST_ID(a3),d7
        bne.s   .lch_in
        movea.l a3,a0
        bsr     dc_ent_dbptr
        move.w  d5,(a1)                 ; child->next = prev head
        movea.l a3,a0
        bsr     dc_ent_oid
        move.w  d0,d5                   ; head = child oid
.lch_in:
        adda.w  #ED_ENT_SZ,a3
        dbf     d6,.lch_i
        movea.l a2,a0
        bsr     dc_ent_dbptr
        move.w  d5,2(a1)                ; chest.w2 = head oid
.lch_n: adda.w  #ED_ENT_SZ,a2
        addq.w  #1,d7
        bra.s   .lch_o
.lch_d: movem.l (sp)+,d0-d7/a0-a3
        rts

; Helper: ensure byte d0.b in list at a0, count word at a4 -> returns 1-based slot in d0.w (or -1 if >15)
dc_ensure_list:
        move.w  (a4),d2                 ; cur count
        moveq   #0,d1
.el_lp: cmp.w   d2,d1
        bge.s   .el_add
        cmp.b   (a0,d1.w),d0
        beq.s   .el_fnd
        addq.w  #1,d1
        bra.s   .el_lp
.el_fnd:
        move.w  d1,d0
        addq.w  #1,d0
        rts
.el_add:
        cmpi.w  #15,d2
        bhs.s   .el_ov
        move.b  d0,(a0,d2.w)
        addq.w  #1,d2
        move.w  d2,(a4)
        move.w  d2,d0
        rts
.el_ov: moveq   #-1,d0
        rts

dc_emit_bytes:
        subq.w  #1,d0
        bmi.s   .eb_r
.eb_lp: move.b  (a0)+,(a3)+
        dbf     d0,.eb_lp
.eb_r:  rts

; ---- Create clean starter 1-floor 16x16 template dungeon ----
dun_new_template:
        movem.l d0-d3/a0-a1,-(sp)
        bsr     dun_clear_all
        move.w  #$0063,ed_seed
        clr.w   ed_pad
        move.w  #1,ed_n_lvl
        move.w  #2,ed_start_x
        move.w  #2,ed_start_y
        move.w  #2,ed_start_dir
        move.b  #16,ed_w
        move.b  #16,ed_h
        move.b  #0,ed_door1
        move.b  #1,ed_door2
        ; Carve floor room x=2..6, y=2..6
        moveq   #2,d2
.nt_x:  moveq   #2,d3
.nt_y:  move.w  d2,d0
        lsl.w   #5,d0
        add.w   d3,d0
        lea     ed_tiles,a0
        move.b  #$20,(a0,d0.w)          ; TILE_FLOOR
        addq.w  #1,d3
        cmpi.w  #6,d3
        ble.s   .nt_y
        addq.w  #1,d2
        cmpi.w  #6,d2
        ble.s   .nt_x
        ; Wall sign at (1,2) face 1
        bsr     alloc_ent
        move.b  #1,ENT_X(a0)
        move.b  #2,ENT_Y(a0)
        move.b  #2,ENT_DB(a0)
        move.b  #1,ENT_SIDE(a0)
        move.w  #1,ENT_W2(a0)           ; visible=1
        move.l  a0,-(sp)
        bsr     alloc_txt
        movea.l (sp)+,a0
        move.w  d0,ENT_TXT_IDX(a0)
        lea     s_tmpl_sign,a0
        bsr     copy_cstr
        ; Torch at (2,3)
        bsr     alloc_ent
        move.b  #2,ENT_X(a0)
        move.b  #3,ENT_Y(a0)
        move.b  #5,ENT_DB(a0)
        move.w  #$3C02,ENT_W2(a0)       ; torch, 15 charges
        ; Set default name
        lea     s_tmpl_name,a0
        lea     ed_cur_name,a1
        bsr     copy_cstr
        lea     s_tmpl_path,a0
        lea     ed_cur_path,a1
        bsr     copy_cstr
        move.b  #1,ed_has_path
        clr.b   ed_cur_is_a
        movem.l (sp)+,d0-d3/a0-a1
        rts

        section data
        even
esc29_tbl:
        dc.b    "ABCDEFGHIJKLMNOPQRSTUVWX01234567"
esc30_tbl:
        dc.b    "?",0,0,0,0,0,0,0
        dc.b    "!",0,0,0,0,0,0,0
        dc.b    "THE ",0,0,0,0
        dc.b    "YOU ",0,0,0,0
s_tmpl_sign:    dc.b "NEW DUNGEON",0
s_tmpl_name:    dc.b "NEWDUN.DUN",0
s_tmpl_path:    dc.b "FILES\CUSTOM\NEWDUN.DUN",0
s_val_ok:       dc.b "VALID: OK",0
s_val_nlvl:     dc.b "ERR: NEED 1-14 FLOORS",0
s_val_soob:     dc.b "ERR: START OUT OF BOUNDS",0
s_val_swalk:    dc.b "ERR: START NOT WALKABLE",0
s_val_stairs:   dc.b "ERR: STAIRS MISALIGNED",0
s_val_mir:      dc.b "ERR: MIRROR LVL HAS MON",0
s_val_cmp:      dc.b "ERR: ALLOW-LIST OVERFLOW",0
s_val_sz:       dc.b "ERR: FILE > 34000 BYTES",0
        even

        section bss
        even
dio_file_len:   ds.l    1
dio_descs_ptr:  ds.l    1
dio_col_ptr:    ds.l    1
dio_obj_ptr:    ds.l    1
dio_txt_ptr:    ds.l    1
dio_map_ptr:    ds.l    1
dio_tail_ptr:   ds.l    1
dio_new_ptr:    ds.l    1
dio_tmp_tp:     ds.l    1
dio_db_ptrs:    ds.l    16
dio_db_cnt:     ds.w    16
dio_map_sz:     ds.w    1
dio_txt_wc:     ds.w    1
dio_obj_wc:     ds.w    1
dio_n_mon:      ds.w    1
dio_n_wall:     ds.w    1
dio_n_flr:      ds.w    1
dio_n_dorn:     ds.w    1
dio_ci:         ds.w    1
dio_guard:      ds.w    1
dio_next_oid:   ds.w    1
dio_new_ent:    ds.w    1
dio_parent_idx: ds.w    1
dio_tmp_ti:     ds.w    1
dio_ent_cnt:    ds.w    1
dio_ent_hi:     ds.w    1
dio_txt_cnt:    ds.w    1
dio_lvl_has_mir: ds.w   1
dio_lvl_has_mon: ds.w   1
dio_cur_tb:     ds.b    1
dio_mon_lst:    ds.b    16
dio_wall_lst:   ds.b    16
dio_flr_lst:    ds.b    16
dio_dorn_lst:   ds.b    16
enc_codes_buf:  ds.b    304
        even
