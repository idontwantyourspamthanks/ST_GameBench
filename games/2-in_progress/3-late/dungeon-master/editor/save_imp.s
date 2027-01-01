; ============================================================================
; editor/save_imp.s — Native 68000 DMGAME.DAT XOR Decryptor & DMIMPORT.TMP Exporter
; Exact port of tools/dm_dungeon_lib.py (decrypt_dmgame & extract_party_from_save).
; Verified against live DM SaveGame ($0285d2..$028980) & LoadGame ($028f70..$029220):
;   - 512 B header: 32-iter checksum d6, seed=hdr[$14], decrypt hdr[256..511]
;   - body_hdr+$36: 5 u16 block_keys; body_hdr+$56: 5 u16 block_sums
;   - Blocks: g0 (0x80 B), timers (n_timers*16), champs (0xD00 B), q3 (n_q*10), q4 (n_q*2)
;   - Trailing uncompressed Dungeon: DB_SIZES = (4,6,4,8,16,4,4,4,4,8,4,0,0,0,8,4)
; ============================================================================

; Exact DM $02775a XOR block decryptor
; _xor_block(a0=buf, d0.l=byte_len (even), d1.w=key) -> d0.w = checksum
si_xor_block:
        movem.l d1-d5/a0,-(sp)
        lsr.l   #1,d0                   ; wc = len / 2
        move.w  d0,d2                   ; wc - i
        move.w  d1,d3                   ; csum = key
        move.w  d1,d4                   ; d7 = key
        bra.s   .xb_nxt
.xb_lp: move.w  (a0),d5
        add.w   d5,d3                   ; csum += orig
        eor.w   d4,d5                   ; w ^= d7
        move.w  d5,(a0)+
        add.w   d5,d3                   ; csum += dec
        add.w   d2,d4                   ; d7 += (wc - i)
        subq.w  #1,d2
.xb_nxt:
        subq.l  #1,d0
        bpl.s   .xb_lp
        move.w  d3,d0
        movem.l (sp)+,d1-d5/a0
        rts

; save_imp_run(d0.b=write_file_flag, d1.b=keep_gear_flag) -> d0.l (0=OK, <0=err)
; On OK: fills imp_n_ch, imp_n_items, imp_name_buf; writes FILES\DMIMPORT.TMP if d0.b != 0.
save_imp_run:
        lea     s_dmgame_path,a0
; a0 = complete GEMDOS path. The CSB selector uses the same native save
; format as the campaign picker, but can select a Prison or DM slot.
save_imp_path:
        clr.b   si_preview
        bra.s   si_open
; Read-only campaign browser stops once the native importer has validated
; the party block. Do not touch import settings or walk inventory links.
save_summary_path:
        st      si_preview
si_open:
        movem.l d1-d7/a0-a6,-(sp)
        tst.b   si_preview
        bne.s   .read
        move.b  d0,si_do_write
        move.b  d1,si_keep_gear
        clr.w   imp_n_ch
        clr.w   imp_n_items
        clr.b   imp_name_buf

.read:  ; Open selected save into ed_io_buf
        clr.w   -(sp)
        pea     (a0)
        move.w  #$3D,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.w   .si_nosave

        pea     ed_io_buf
        move.l  #ED_IO_SZ,-(sp)
        move.w  d7,-(sp)
        move.w  #$3F,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,si_file_len

        move.w  d7,-(sp)
        move.w  #$3E,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp

        cmpi.l  #512+128+3328,si_file_len
        blt.w   .si_bad

        ; 1. Header checksum (32 iters, 4 words/iter)
        lea     ed_io_buf,a6
        movea.l a6,a0
        moveq   #0,d6
        moveq   #31,d0
.si_hc: move.w  (a0)+,d1
        add.w   d1,d6
        move.w  (a0)+,d1
        eor.w   d1,d6
        move.w  (a0)+,d1
        sub.w   d1,d6
        move.w  (a0)+,d1
        eor.w   d1,d6
        dbf     d0,.si_hc

        ; 2. Decrypt body_hdr = hdr[256..511] using seed = hdr[$14]
        lea     256(a6),a5
        movea.l a5,a0
        move.l  #256,d0
        move.w  $14(a6),d1
        bsr     si_xor_block

        ; Sum 128 words of body_hdr and compare to d6
        movea.l a5,a0
        moveq   #0,d5
        moveq   #127,d0
.si_hs: add.w   (a0)+,d5
        dbf     d0,.si_hs
        cmp.w   d6,d5
        bne.w   .si_bad

        ; Copy block keys ($36) and sums ($56)
        lea     $36(a5),a0
        lea     si_keys,a1
        moveq   #4,d0
.si_k:  move.w  (a0)+,(a1)+
        dbf     d0,.si_k
        lea     $56(a5),a0
        lea     si_sums,a1
        moveq   #4,d0
.si_s:  move.w  (a0)+,(a1)+
        dbf     d0,.si_s

        ; 3. Decrypt 5 blocks starting at offset 512
        lea     512(a6),a4              ; cur ptr
        move.l  a4,d7
        sub.l   a6,d7                   ; cur offset

        ; Block 0: g0 (0x80 B)
        move.l  #128,d4
        moveq   #0,d5
        bsr     si_dec_blk
        bne.w   .si_bad
        movea.l a3,a2                   ; g0 ptr
        move.w  $0A(a2),d0              ; n_champs
        move.w  d0,si_n_ch
        beq.w   .si_bad
        cmpi.w  #4,d0
        bhi.w   .si_bad
        move.w  $1C(a2),si_n_q
        move.w  $2E(a2),si_n_timers

        ; Block 1: timers (n_timers * 16 B)
        moveq   #0,d4
        move.w  si_n_timers,d4
        lsl.l   #4,d4
        moveq   #1,d5
        bsr     si_dec_blk
        bne.w   .si_bad

        ; Block 2: champs (0xD00 = 3328 B)
        move.l  #$0D00,d4
        moveq   #2,d5
        bsr     si_dec_blk
        bne.w   .si_bad
        move.l  a3,si_champs_ptr
        tst.b   si_preview
        bne.w   .si_ok

        ; Block 3: q3 (n_q * 10 B)
        moveq   #0,d4
        move.w  si_n_q,d4
        mulu.w  #10,d4
        moveq   #3,d5
        bsr     si_dec_blk
        bne.w   .si_bad

        ; Block 4: q4 (n_q * 2 B)
        moveq   #0,d4
        move.w  si_n_q,d4
        add.l   d4,d4
        moveq   #4,d5
        bsr     si_dec_blk
        bne.w   .si_bad

        ; 4. Locate DB pointers inside trailing uncompressed Dungeon at a4
        ; header(44) + n_lvl*16 + sum(w)*2 + obj_wc*2 + txt_wc*2
        move.l  si_file_len,d0
        move.l  a4,d1
        sub.l   a6,d1
        sub.l   d1,d0
        cmpi.l  #60,d0
        blt.w   .si_bad
        movea.l a4,a0                   ; dun hdr
        moveq   #0,d3
        move.b  4(a0),d3                ; n_lvl
        lea     44(a0),a1               ; descs
        moveq   #0,d2                   ; total cols
        move.w  d3,d1
        subq.w  #1,d1
.si_wc: move.w  8(a1),d0
        lsr.w   #6,d0
        andi.w  #31,d0
        addq.w  #1,d0
        add.w   d0,d2
        lea     16(a1),a1
        dbf     d1,.si_wc
        add.w   d2,d2
        adda.w  d2,a1                   ; skip col_obj_idx
        move.w  10(a0),d0               ; obj_wc
        add.w   d0,d0
        adda.l  d0,a1
        move.w  6(a0),d0                ; txt_wc
        add.w   d0,d0
        adda.l  d0,a1                   ; DB0 start!

        lea     12(a0),a2               ; db_counts[16]
        lea     si_db_cnt,a3
        lea     si_db_ptrs,a5
        lea     db_rec_sizes,a6
        moveq   #0,d1
.si_dp: move.w  (a2)+,d0
        move.w  d0,(a3)+
        move.l  a1,(a5)+
        moveq   #0,d2
        move.b  (a6)+,d2
        mulu.w  d2,d0
        adda.l  d0,a1
        addq.w  #1,d1
        cmpi.w  #16,d1
        blt.s   .si_dp

        ; Copy champion 0 name (up to 7 chars) into imp_name_buf
        movea.l si_champs_ptr,a0
        lea     imp_name_buf,a1
        moveq   #7,d0
        bsr     copy_cstr_max
        move.w  si_n_ch,imp_n_ch

        ; 5. Build DMIMPORT.TMP inside si_out_buf
        lea     si_out_buf,a5
        move.l  #'DMIP',(a5)+
        move.w  si_n_ch,(a5)+
        moveq   #0,d0
        move.b  si_keep_gear,d0
        move.w  d0,(a5)+
        move.l  a5,si_nitems_ptr
        clr.w   (a5)+                   ; n_items placeholder
        clr.w   (a5)+                   ; reserved = 0

        ; Copy n_ch * 800 B champion structs
        movea.l si_champs_ptr,a0
        move.w  si_n_ch,d0
        mulu.w  #200,d0                 ; 800 / 4 longs
        subq.w  #1,d0
.si_cc: move.l  (a0)+,(a5)+
        dbf     d0,.si_cc

        ; Extract carried gear items (DB5, DB6, DB8, DB10 excluding keys 9..24)
        clr.w   si_n_items
        tst.b   si_keep_gear
        beq.w   .si_write

        moveq   #0,d7                   ; ci
.si_cl: cmp.w   si_n_ch,d7
        bge.w   .si_write
        movea.l si_champs_ptr,a2
        move.w  d7,d0
        mulu.w  #$320,d0
        adda.w  d0,a2
        lea     $D4(a2),a2              ; 30 inventory slots
        moveq   #0,d6                   ; si
.si_sl: cmpi.w  #30,d6
        bge.w   .si_cnxt
        move.w  (a2)+,d0                ; oid
        cmpi.w  #$FFFF,d0
        beq.w   .si_snxt
        cmpi.w  #$FFFE,d0
        beq.w   .si_snxt
        move.w  d0,d1
        lsr.w   #8,d1
        lsr.w   #2,d1
        andi.w  #15,d1                  ; db
        cmpi.w  #5,d1
        beq.s   .si_dbok
        cmpi.w  #6,d1
        beq.s   .si_dbok
        cmpi.w  #8,d1
        beq.s   .si_dbok
        cmpi.w  #10,d1
        bne.s   .si_snxt
.si_dbok:
        andi.w  #$03FF,d0               ; ri
        lea     si_db_cnt,a0
        move.w  d1,d2
        add.w   d2,d2
        cmp.w   (a0,d2.w),d0
        bhs.s   .si_snxt
        lea     db_rec_sizes,a0
        moveq   #0,d3
        move.b  (a0,d1.w),d3            ; rec_sz (4 B for DB5/6/8/10)
        lea     si_db_ptrs,a0
        move.w  d1,d2
        lsl.w   #2,d2
        movea.l (a0,d2.w),a0
        mulu.w  d3,d0
        adda.l  d0,a0                   ; rec ptr
        cmpi.w  #10,d1                  ; skip keys (id 9..24)
        bne.s   .si_emit
        move.w  2(a0),d2
        andi.w  #$7F,d2
        cmpi.w  #9,d2
        blo.s   .si_emit
        cmpi.w  #24,d2
        bls.s   .si_snxt
.si_emit:
        cmpi.w  #120,si_n_items
        bhs.s   .si_snxt
        move.b  d7,(a5)+                ; champ_idx
        move.b  d6,(a5)+                ; slot_idx
        move.b  d1,(a5)+                ; db_idx
        clr.b   (a5)+                   ; flags = 0
        move.w  2(a0),(a5)+             ; payload bytes 0..1
        clr.w   (a5)+                   ; payload bytes 2..3
        clr.l   (a5)+                   ; payload bytes 4..7
        addq.w  #1,si_n_items
.si_snxt:
        addq.w  #1,d6
        bra.w   .si_sl
.si_cnxt:
        addq.w  #1,d7
        bra.w   .si_cl

.si_write:
        movea.l si_nitems_ptr,a0
        move.w  si_n_items,(a0)
        move.w  si_n_items,imp_n_items
        tst.b   si_do_write
        beq.s   .si_ok
        lea     si_out_buf,a0
        move.l  a5,d4
        sub.l   a0,d4                   ; byte count
        clr.w   -(sp)
        pea     s_dmimp_path
        move.w  #$3C,-(sp)              ; Fcreate
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.s   .si_bad
        pea     si_out_buf
        move.l  d4,-(sp)
        move.w  d7,-(sp)
        move.w  #$40,-(sp)              ; Fwrite
        trap    #1
        lea     12(sp),sp
        move.l  d0,d5
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        cmp.l   d4,d5
        bne.s   .si_bad
.si_ok:
        moveq   #0,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts
.si_nosave:
        moveq   #-1,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts
.si_bad:
        moveq   #-2,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts

; Helper: decrypt block d5 (0..4), length d4.l at a4 -> returns a3=block start, Z=1 if OK
si_dec_blk:
        move.l  d7,d0
        add.l   d4,d0
        cmp.l   si_file_len,d0
        bhi.s   .sdb_bad
        movea.l a4,a3
        movea.l a4,a0
        move.l  d4,d0
        lea     si_keys,a1
        move.w  d5,d2
        add.w   d2,d2
        move.w  (a1,d2.w),d1
        bsr     si_xor_block
        lea     si_sums,a1
        cmp.w   (a1,d2.w),d0
        bne.s   .sdb_bad
        adda.l  d4,a4
        add.l   d4,d7
        moveq   #0,d0                   ; Z=1
        rts
.sdb_bad:
        moveq   #1,d0                   ; Z=0
        rts

        section data
        even
s_dmgame_path:  dc.b "FILES\DMGAME.DAT",0
s_dmimp_path:   dc.b "FILES\DMIMPORT.TMP",0
        even

        section bss
        even
si_file_len:    ds.l    1
si_champs_ptr:  ds.l    1
si_nitems_ptr:  ds.l    1
si_db_ptrs:     ds.l    16
si_db_cnt:      ds.w    16
si_keys:        ds.w    5
si_sums:        ds.w    5
si_n_ch:        ds.w    1
si_n_q:         ds.w    1
si_n_timers:    ds.w    1
si_n_items:     ds.w    1
si_preview:     ds.w    1
si_do_write:    ds.b    1
si_keep_gear:   ds.b    1
        even
si_out_buf:     ds.b    5120
        even
