; mlm_editor.s - In-game Island & Campaign Editor overlay (at $080000)
; Assembled with: vasmm68k_mot -Fbin -m68000 -o build/hd/DATA/EDITOR.BIN src/mlm_editor.s

PACK_BUF     equ $088000        ; 20B header + 28 * 160B = 4500 B
MAX_ISLANDS  equ 28
REC_SIZE     equ 160
HDR_SIZE     equ 20

; Editor state in RAM above PACK_BUF ($089200..$089300)
ED_VARS      equ $089200
ED_LOADED    equ ED_VARS+0      ; byte: $ff once initialized
ED_DRIVE     equ ED_VARS+1      ; byte: 0 = HD (CUSTOM.MLM), 1 = A:\CUSTOM.MLM
ED_PICK_EL   equ ED_VARS+2      ; byte: $ff when 20-element picker open
ED_SCREEN    equ ED_VARS+3      ; byte: 0 = list, 1 = island editor
ED_PAGE      equ ED_VARS+4      ; word: list page (0..4)
ED_CUR       equ ED_VARS+6      ; word: active island index (0..N-1)
ED_SEC       equ ED_VARS+8      ; word: active sector index (0..15)
ED_STAT_TM   equ ED_VARS+10     ; word: status display timer
ED_STAT_PTR  equ ED_VARS+12     ; long: status string ptr
ED_SLOT_MAP  equ ED_VARS+16     ; 4 B: raw slot indices for displayed slots 0..3
ED_MASK_TMP  equ ED_VARS+20     ; 16 B: temp land/sea mask for auto-tiling
ED_PREV_RB   equ ED_VARS+36     ; byte: previous right-button state (edge latch)

HD_DISP      equ $0d0008
SND_SFX      equ $0cf008
HITBOX       equ $012406

        org     $080000

ed_entry:
        movem.l d0-d7/a0-a6,-(a7)
        tst.w   $40f6.w
        bne.s   .pal_ok
        clr.w   $40c4.w
        jsr     $481e.w
.pal_ok:
        tst.l   $6180.l
        bne.s   .cur_ok
        jsr     $6296.w
.cur_ok:
        tst.b   ED_LOADED.l
        bne.s   .go_list
        bsr.w   ed_load_file
        beq.s   .init_ok
        bsr.w   ed_seed_default
.init_ok:
        st      ED_LOADED.l
        clr.w   ED_PAGE.l
        clr.w   ED_CUR.l
        move.w  #5,ED_SEC.l
        clr.b   ED_PICK_EL.l
        clr.w   ED_STAT_TM.l
        clr.l   ED_STAT_PTR.l
.go_list:
        bsr.w   ed_list_screen
        moveq   #0,d0
        jsr     SND_SFX.l
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---- Seed default 1-island campaign ----
ed_seed_default:
        lea     PACK_BUF.l,a0
        move.l  #'MLMC',(a0)
        move.b  #1,4(a0)                ; version
        move.b  #1,5(a0)                ; num_islands = 1
        clr.w   18(a0)
        lea     6(a0),a1
        lea     str_def_pack(pc),a2
        bsr.w   ed_strcpy12
        moveq   #0,d0
        bsr.w   ed_init_island
        rts

; Initialize island d0.w with default 2x2 center land, Ep1, 2g, Grass
ed_init_island:
        movem.l d0-d2/a0-a2,-(a7)
        bsr.w   ed_get_rec              ; a0 = island record
        movea.l a0,a1
        move.w  #(REC_SIZE/2)-1,d1
.cl:    clr.w   (a1)+
        dbra    d1,.cl
        movea.l a0,a1
        lea     str_def_isl(pc),a2
        bsr.w   ed_strcpy12
        clr.b   12(a0)                  ; epoch 0 (=1)
        move.b  #2,13(a0)               ; 2 gods
        clr.b   14(a0)                  ; colour 0 (GRASS)
        ; Center 2x2 land (sectors 5, 6, 9, 10)
        move.b  #1,16+5(a0)
        move.b  #1,16+6(a0)
        move.b  #1,16+9(a0)
        move.b  #1,16+10(a0)
        bsr.w   ed_autotile
        ; Clear all 16*4 resource slots to $ff
        lea     32(a0),a1
        moveq   #63,d1
.rs_cl: move.b  #$ff,(a1)+
        clr.b   (a1)+
        dbra    d1,.rs_cl
        bsr.w   ed_auto_res
        movem.l (a7)+,d0-d2/a0-a2
        rts

; Copy up to 11 chars + NUL from a2 to a1 (12-byte field)
ed_strcpy12:
        movem.l d0/a1-a2,-(a7)
        moveq   #10,d0
.lp:    move.b  (a2)+,d1
        move.b  d1,(a1)+
        beq.s   .pad
        dbra    d0,.lp
        clr.b   (a1)+
        bra.s   .dn
.pad:   subq.w  #1,d0
        bmi.s   .dn
.p2:    clr.b   (a1)+
        dbra    d0,.p2
.dn:    movem.l (a7)+,d0/a1-a2
        rts

; d0.w = island index -> a0 = PACK_BUF + 20 + d0*160
ed_get_rec:
        move.l  d0,-(a7)
        andi.l  #$ff,d0
        mulu.w  #REC_SIZE,d0
        lea     PACK_BUF+HDR_SIZE.l,a0
        adda.l  d0,a0
        move.l  (a7)+,d0
        rts

; ---- Auto-tile 16-byte map at 16(a0) ----
ed_autotile:
        movem.l d0-d5/a0-a2,-(a7)
        lea     16(a0),a1
        lea     ED_MASK_TMP.l,a2
        moveq   #15,d0
.cp:    tst.b   (a1)+
        sne     (a2)+
        dbra    d0,.cp

        lea     16(a0),a1
        lea     ED_MASK_TMP.l,a2
        lea     auto_tile_tbl(pc),a3
        moveq   #0,d0                   ; idx 0..15
.lp:    tst.b   0(a2,d0.w)
        bne.s   .land
        clr.b   0(a1,d0.w)
        bra.s   .nx
.land:  moveq   #0,d1                   ; mask: bit0=N, bit1=E, bit2=S, bit3=W
        move.w  d0,d2
        andi.w  #3,d2                   ; col
        move.w  d0,d3
        lsr.w   #2,d3                   ; row
        tst.w   d3
        beq.s   .no_n
        move.w  d0,d4
        subq.w  #4,d4
        tst.b   0(a2,d4.w)
        beq.s   .no_n
        bset    #0,d1
.no_n:  cmpi.w  #3,d2
        beq.s   .no_e
        move.w  d0,d4
        addq.w  #1,d4
        tst.b   0(a2,d4.w)
        beq.s   .no_e
        bset    #1,d1
.no_e:  cmpi.w  #3,d3
        beq.s   .no_s
        move.w  d0,d4
        addq.w  #4,d4
        tst.b   0(a2,d4.w)
        beq.s   .no_s
        bset    #2,d1
.no_s:  tst.w   d2
        beq.s   .no_w
        move.w  d0,d4
        subq.w  #1,d4
        tst.b   0(a2,d4.w)
        beq.s   .no_w
        bset    #3,d1
.no_w:  move.b  0(a3,d1.w),0(a1,d0.w)
.nx:    addq.w  #1,d0
        cmpi.w  #16,d0
        blo.s   .lp
        movem.l (a7)+,d0-d5/a0-a2
        rts

; 4-bit N/E/S/W neighbor mask -> clean island tile ID (tiles 44..52 + 19,27,28,7,8,13,14)
auto_tile_tbl:
        dc.b    19,28, 7,50, 27,13,44,47
        dc.b     8,52,14,51, 46,49,45,48

; ---- Auto-generate balanced resources for island a0 ----
ed_auto_res:
        movem.l d0-d6/a0-a2,-(a7)
        moveq   #0,d5
        move.b  12(a0),d5               ; epoch 0..9
        move.w  $40c2.w,d6
        move.w  $006102.l,d4
        eor.w   d4,d6
        ori.w   #1,d6
        moveq   #0,d0                   ; sector 0..15
.slp:   move.w  d0,d1
        lsl.w   #3,d1
        lea     32(a0,d1.w),a1          ; 4 slots * 2B
        tst.b   16(a0,d0.w)
        bne.s   .is_l
        moveq   #3,d2
.c_s:   move.b  #$ff,(a1)+
        clr.b   (a1)+
        dbra    d2,.c_s
        bra.s   .snx
.is_l:  ; Slot 0: WOOD (0) or ROCKS (1)
        bsr.s   .rng
        move.w  d4,d2
        andi.b  #1,d2
        move.b  d2,(a1)+
        bsr.s   .amt
        move.b  d4,(a1)+
        ; Slot 1: ROCKS (1) or BONES (2) or SLATE (3)
        bsr.s   .rng
        andi.w  #3,d4
        bne.s   .s1_ok
        moveq   #1,d4
.s1_ok: move.b  d4,(a1)+
        bsr.s   .amt
        move.b  d4,(a1)+
        ; Slot 2: Epoch-scaled gatherable/mineable (4 + epoch..19)
        bsr.s   .rng
        move.w  d5,d2
        addq.w  #3,d2
        cmpi.w  #15,d2
        bls.s   .s2_c
        moveq   #15,d2
.s2_c:  andi.w  #$ff,d4
        divu.w  d2,d4
        swap    d4
        addq.w  #4,d4
        cmpi.w  #19,d4
        bls.s   .s2_w
        moveq   #19,d4
.s2_w:  move.b  d4,(a1)+
        bsr.s   .amt
        move.b  d4,(a1)+
        ; Slot 3: Extra mineable if epoch >= 2, else empty
        cmpi.w  #2,d5
        blo.s   .s3_e
        bsr.s   .rng
        andi.w  #7,d4
        addq.w  #8,d4
        move.b  d4,(a1)+
        bsr.s   .amt
        move.b  d4,(a1)+
        bra.s   .snx
.s3_e:  move.b  #$ff,(a1)+
        clr.b   (a1)+
.snx:   addq.w  #1,d0
        cmpi.w  #16,d0
        blo.w   .slp
        movem.l (a7)+,d0-d6/a0-a2
        rts
.rng:   mulu.w  #25173,d6
        addi.w  #13849,d6
        move.w  d6,d4
        lsr.w   #4,d4
        rts
.amt:   bsr.s   .rng
        andi.w  #3,d4
        addq.w  #2,d4                   ; 2..5 units (100..250)
        rts

; ---- Save / Load CUSTOM.MLM ----
ed_get_fname:
        tst.b   ED_DRIVE.l
        bne.s   .flp
        lea     str_fn_hd(pc),a0
        rts
.flp:   lea     str_fn_flp(pc),a0
        rts

ed_load_file:
        movem.l d1-d2/a0-a1,-(a7)
        bsr.s   ed_get_fname
        lea     PACK_BUF.l,a1
        move.l  #HDR_SIZE+(MAX_ISLANDS*REC_SIZE),d1
        moveq   #$08,d0                 ; cmd_read
        jsr     HD_DISP.l
        bne.s   .err
        lea     PACK_BUF.l,a0
        cmpi.l  #'MLMC',(a0)
        bne.s   .err
        tst.b   5(a0)
        beq.s   .err
        cmpi.b  #MAX_ISLANDS,5(a0)
        bhi.s   .err
        clr.w   d0                      ; Z=1 ok
        movem.l (a7)+,d1-d2/a0-a1
        rts
.err:   moveq   #-1,d0                  ; Z=0 err
        movem.l (a7)+,d1-d2/a0-a1
        rts

ed_save_file:
        movem.l d1-d2/a0-a1,-(a7)
        lea     PACK_BUF.l,a1
        moveq   #0,d1
        move.b  5(a1),d1                ; num_islands
        mulu.w  #REC_SIZE,d1
        addi.l  #HDR_SIZE,d1
        bsr.s   ed_get_fname
        moveq   #$0c,d0                 ; cmd_write
        jsr     HD_DISP.l
        movem.l (a7)+,d1-d2/a0-a1
        rts

; ============================================================================
; SCREEN 1: CAMPAIGN / ISLAND LIST
; ============================================================================
ed_list_screen:
.el_drw:
        bsr.w   ed_draw_list
.el_lp:
        move.w  $40c2.w,d0
.el_v:  cmp.w   $40c2.w,d0
        beq.s   .el_v
        jsr     $6070.w
        jsr     $6026.w
        jsr     $6020.w
        cmpi.w  #$1b,d0                 ; Esc -> Exit
        beq.w   .el_exit
        tst.w   ED_STAT_TM.l
        beq.s   .el_m
        subq.w  #1,ED_STAT_TM.l
        bne.s   .el_m
        clr.l   ED_STAT_PTR.l
        bra.w   .el_drw
.el_m:
        tst.b   $40a6.w
        beq.w   .el_lp

        ; Pack Name box (12, 32, 168, 16)
        move.w  #12,d1
        move.w  #32,d2
        move.w  #168,d3
        move.w  #16,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .el_chk_pg
        moveq   #0,d0
        jsr     SND_SFX.l
        lea     PACK_BUF+6.l,a0
        move.w  #50,d5
        move.w  #37,d2
        bsr.w   ed_edit_text
        bra.w   .el_drw

.el_chk_pg:
        ; < PREV (240, 32, 20, 16)
        move.w  #240,d1
        move.w  #32,d2
        move.w  #20,d3
        move.w  #16,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .el_chk_nx
        tst.w   ED_PAGE.l
        beq.w   .el_lp
        subq.w  #1,ED_PAGE.l
        moveq   #0,d0
        jsr     SND_SFX.l
        bra.w   .el_drw

.el_chk_nx:
        ; NEXT > (264, 32, 20, 16)
        move.w  #264,d1
        move.w  #32,d2
        move.w  #20,d3
        move.w  #16,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .el_chk_cards
        move.w  ED_PAGE.l,d0
        addq.w  #1,d0
        mulu.w  #6,d0
        moveq   #0,d1
        move.b  PACK_BUF+5.l,d1
        cmp.w   d1,d0
        bhi.w   .el_lp
        addq.w  #1,ED_PAGE.l
        moveq   #0,d0
        jsr     SND_SFX.l
        bra.w   .el_drw

.el_chk_cards:
        moveq   #0,d7
.el_cl:
        move.w  d7,d0
        ext.l   d0
        divu.w  #3,d0
        move.w  d0,d2                   ; row 0..1
        swap    d0                      ; col 0..2
        mulu.w  #98,d0
        addi.w  #14,d0                  ; x = 14 + col*98
        mulu.w  #50,d2
        addi.w  #54,d2                  ; y = 54 + row*50
        move.w  d0,d1
        move.w  #92,d3
        move.w  #46,d4
        jsr     HITBOX.l
        tst.l   d0
        bne.s   .el_hit_card
        addq.w  #1,d7
        cmpi.w  #6,d7
        blo.s   .el_cl
        bra.s   .el_chk_bot

.el_hit_card:
        move.w  ED_PAGE.l,d0
        mulu.w  #6,d0
        add.w   d7,d0                   ; island index
        moveq   #0,d1
        move.b  PACK_BUF+5.l,d1
        cmp.w   d1,d0
        blo.s   .el_open_isl
        bne.w   .el_lp
        cmpi.b  #MAX_ISLANDS,d1
        bhs.w   .el_lp
        ; + ADD clicked
        addq.b  #1,PACK_BUF+5.l
        bsr.w   ed_init_island
.el_open_isl:
        move.w  d0,ED_CUR.l
        move.w  #5,ED_SEC.l
        moveq   #0,d0
        jsr     SND_SFX.l
        bsr.w   ed_island_screen
        bra.w   .el_drw

.el_chk_bot:
        ; SAVE (12, 164, 52, 20)
        move.w  #12,d1
        move.w  #164,d2
        move.w  #52,d3
        move.w  #20,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .el_chk_ld
        moveq   #0,d0
        jsr     SND_SFX.l
        bsr.w   ed_save_file
        beq.s   .el_sv_ok
        lea     str_err(pc),a0
        bra.s   .el_st
.el_sv_ok:
        lea     str_saved(pc),a0
.el_st: move.l  a0,ED_STAT_PTR.l
        move.w  #100,ED_STAT_TM.l
        bra.w   .el_drw

.el_chk_ld:
        ; LOAD (68, 164, 52, 20)
        move.w  #68,d1
        move.w  #164,d2
        move.w  #52,d3
        move.w  #20,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .el_chk_dr
        moveq   #0,d0
        jsr     SND_SFX.l
        bsr.w   ed_load_file
        beq.s   .el_ld_ok
        lea     str_nofile(pc),a0
        bra.s   .el_st
.el_ld_ok:
        clr.w   ED_PAGE.l
        lea     str_loaded(pc),a0
        bra.s   .el_st

.el_chk_dr:
        ; HD / A: (124, 164, 48, 20)
        move.w  #124,d1
        move.w  #164,d2
        move.w  #48,d3
        move.w  #20,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .el_chk_ex
        eori.b  #1,ED_DRIVE.l
        moveq   #0,d0
        jsr     SND_SFX.l
        bra.w   .el_drw

.el_chk_ex:
        ; EXIT (252, 164, 56, 20)
        move.w  #252,d1
        move.w  #164,d2
        move.w  #56,d3
        move.w  #20,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.w   .el_lp
.el_exit:
        rts

; Draw Screen 1 (Campaign / Island List)
ed_draw_list:
        bsr.w   ed_clear_bg
        lea     str_ed_title(pc),a0
        move.w  #82,d5
        move.w  #10,d2
        bsr.w   ed_draw_shaded

        ; Pack Name box (12, 32, 168, 16)
        move.w  #12,d1
        move.w  #32,d2
        move.w  #168,d3
        move.w  #16,d5
        moveq   #13,d4
        moveq   #5,d0
        bsr.w   ed_bevel_box
        lea     str_pack(pc),a0
        move.w  #18,d5
        move.w  #37,d2
        moveq   #15,d4
        bsr.w   ed_draw_str
        lea     PACK_BUF+6.l,a0
        move.w  #50,d5
        move.w  #37,d2
        moveq   #2,d4
        bsr.w   ed_draw_str

        ; Count & Paging buttons
        moveq   #0,d0
        move.b  PACK_BUF+5.l,d0
        move.w  #188,d5
        move.w  #37,d2
        moveq   #13,d4
        bsr.w   ed_draw_num
        lea     str_of28(pc),a0
        move.w  #202,d5
        bsr.w   ed_draw_str

        move.w  #240,d1
        move.w  #32,d2
        move.w  #20,d3
        move.w  #16,d5
        moveq   #5,d4
        moveq   #4,d0
        bsr.w   ed_bevel_box
        lea     str_lt(pc),a0
        move.w  #247,d5
        move.w  #37,d2
        moveq   #2,d4
        bsr.w   ed_draw_str

        move.w  #264,d1
        move.w  #32,d2
        move.w  #20,d3
        move.w  #16,d5
        moveq   #5,d4
        moveq   #4,d0
        bsr.w   ed_bevel_box
        lea     str_gt(pc),a0
        move.w  #271,d5
        move.w  #37,d2
        moveq   #2,d4
        bsr.w   ed_draw_str

        ; 2x3 island cards
        moveq   #0,d7
.dl_lp:
        move.w  ED_PAGE.l,d6
        mulu.w  #6,d6
        add.w   d7,d6                   ; island idx
        moveq   #0,d1
        move.b  PACK_BUF+5.l,d1
        cmp.w   d1,d6
        bhi.w   .dl_nx

        move.w  d7,d0
        ext.l   d0
        divu.w  #3,d0
        move.w  d0,d2
        swap    d0
        mulu.w  #98,d0
        addi.w  #14,d0                  ; x
        mulu.w  #50,d2
        addi.w  #54,d2                  ; y

        cmp.w   d1,d6
        beq.s   .dl_add
        ; Valid island card
        move.w  d0,d1
        move.w  #92,d3
        move.w  #46,d5
        moveq   #13,d4
        moveq   #5,d0
        bsr.w   ed_bevel_box

        move.w  d6,d0
        bsr.w   ed_get_rec              ; a0 = rec
        ; Draw 4x4 mini-map at (d1+6, d2+6), 4x4 px per sector
        movem.l d1-d2,-(a7)
        addi.w  #6,d1
        addi.w  #6,d2
        bsr.w   ed_draw_minimap
        movem.l (a7)+,d1-d2

        ; Name + EP + Gods
        move.w  d1,d5
        addi.w  #26,d5
        addq.w  #8,d2
        moveq   #2,d4
        bsr.w   ed_draw_str             ; a0 = name (first field of rec)
        lea     str_ep(pc),a0
        addi.w  #12,d2
        moveq   #15,d4
        bsr.w   ed_draw_str
        move.w  d6,d0
        bsr.w   ed_get_rec
        moveq   #0,d0
        move.b  12(a0),d0
        addq.w  #1,d0
        addi.w  #18,d5
        moveq   #13,d4
        bsr.w   ed_draw_num
        moveq   #0,d0
        move.b  13(a0),d0
        addi.w  #22,d5
        bsr.w   ed_draw_num
        lea     str_g(pc),a0
        addq.w  #6,d5
        bsr.w   ed_draw_str
        bra.s   .dl_nx

.dl_add:
        cmpi.b  #MAX_ISLANDS,d1
        bhs.s   .dl_nx
        move.w  d0,d1
        move.w  #92,d3
        move.w  #46,d5
        moveq   #15,d4
        moveq   #6,d0
        bsr.w   ed_bevel_box
        lea     str_add_isl(pc),a0
        move.w  d1,d5
        addi.w  #24,d5
        addi.w  #20,d2
        moveq   #15,d4
        bsr.w   ed_draw_str
.dl_nx: addq.w  #1,d7
        cmpi.w  #6,d7
        blo.w   .dl_lp

        ; Bottom bar
        move.w  #12,d1
        move.w  #164,d2
        move.w  #52,d3
        move.w  #20,d5
        moveq   #13,d4
        moveq   #5,d0
        bsr.w   ed_bevel_box
        lea     str_save(pc),a0
        move.w  #26,d5
        move.w  #171,d2
        moveq   #2,d4
        bsr.w   ed_draw_str

        move.w  #68,d1
        move.w  #164,d2
        move.w  #52,d3
        move.w  #20,d5
        moveq   #13,d4
        moveq   #5,d0
        bsr.w   ed_bevel_box
        lea     str_load(pc),a0
        move.w  #82,d5
        move.w  #171,d2
        moveq   #2,d4
        bsr.w   ed_draw_str

        move.w  #124,d1
        move.w  #164,d2
        move.w  #48,d3
        move.w  #20,d5
        moveq   #15,d4
        moveq   #6,d0
        bsr.w   ed_bevel_box
        lea     str_hd(pc),a0
        tst.b   ED_DRIVE.l
        beq.s   .dl_dr
        lea     str_flp(pc),a0
.dl_dr: move.w  #140,d5
        move.w  #171,d2
        moveq   #15,d4
        bsr.w   ed_draw_str

        move.l  ED_STAT_PTR.l,d0
        beq.s   .dl_ex
        movea.l d0,a0
        move.w  #180,d5
        move.w  #171,d2
        moveq   #14,d4
        bsr.w   ed_draw_str
.dl_ex:
        move.w  #252,d1
        move.w  #164,d2
        move.w  #56,d3
        move.w  #20,d5
        moveq   #13,d4
        moveq   #9,d0
        bsr.w   ed_bevel_box
        lea     str_exit(pc),a0
        move.w  #268,d5
        move.w  #171,d2
        moveq   #2,d4
        bsr.w   ed_draw_str
        move.w  #1,$40ee.w
        clr.b   $40a6.w
        rts

; Draw 16x16 mini-map of island a0 at (d1, d2)
ed_draw_minimap:
        movem.l d0-d7/a0-a1,-(a7)
        moveq   #0,d0
        move.b  14(a0),d0               ; colour 0..6
        lea     theme_cols(pc),a1
        move.b  0(a1,d0.w),d7           ; land colour
        moveq   #0,d6                   ; idx 0..15
.mm_lp: move.w  d6,d0
        ext.l   d0
        divu.w  #4,d0
        move.w  d0,d3
        swap    d0                      ; col
        lsl.w   #2,d0
        lsl.w   #2,d3
        add.w   d1,d0                   ; px x
        add.w   d2,d3                   ; px y
        moveq   #1,d4                   ; sea = dark blue
        tst.b   16(a0,d6.w)
        beq.s   .mm_d
        move.w  d7,d4
.mm_d:  movem.l d1-d3/d5,-(a7)
        move.w  d0,d1
        move.w  d3,d2
        moveq   #4,d3
        moveq   #4,d5
        bsr.w   ed_fill_rect
        movem.l (a7)+,d1-d3/d5
        addq.w  #1,d6
        cmpi.w  #16,d6
        blo.s   .mm_lp
        movem.l (a7)+,d0-d7/a0-a1
        rts

; ============================================================================
; SCREEN 2: ISLAND EDITOR
; ============================================================================
ed_island_screen:
        clr.b   ED_PREV_RB.l
.ei_drw:
        bsr.w   ed_draw_island
.ei_lp:
        move.w  $40c2.w,d0
.ei_v:  cmp.w   $40c2.w,d0
        beq.s   .ei_v
        jsr     $6070.w
        jsr     $6026.w
        jsr     $6020.w
        cmpi.w  #$1b,d0                 ; Esc
        bne.s   .ei_chk_click
        tst.b   ED_PICK_EL.l
        beq.w   .ei_back
        clr.b   ED_PICK_EL.l
        bra.w   .ei_drw

.ei_chk_click:
        ; Right click ($40a5.w) on 4x4 grid quick-toggles Land/Sea (edge-triggered)
        tst.b   $40a5.w
        bne.s   .ei_rclick
        clr.b   ED_PREV_RB.l
        tst.b   $40a4.w
        bne.s   .ei_lclick
        bra.w   .ei_lp
.ei_rclick:
        tst.b   ED_PREV_RB.l
        bne.w   .ei_lp
        st      ED_PREV_RB.l
        tst.b   ED_PICK_EL.l
        bne.w   .ei_lp
        bsr.w   ed_hit_grid
        bmi.w   .ei_lp
        move.w  d0,ED_SEC.l
        bsr.w   ed_toggle_sec
        moveq   #0,d0
        jsr     SND_SFX.l
        bra.w   .ei_drw

.ei_lclick:
        tst.b   ED_PICK_EL.l
        beq.s   .ei_main
        bsr.w   ed_handle_el_pick
        bra.w   .ei_drw

.ei_main:
        ; 4x4 grid
        bsr.w   ed_hit_grid
        bmi.s   .ei_not_grid
        move.w  d0,ED_SEC.l
        moveq   #0,d0
        jsr     SND_SFX.l
        bra.w   .ei_drw

.ei_not_grid:
        ; AUTO RES (12, 152, 62, 18)
        move.w  #12,d1
        move.w  #152,d2
        move.w  #62,d3
        move.w  #18,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .ei_chk_del
        move.w  ED_CUR.l,d0
        bsr.w   ed_get_rec
        bsr.w   ed_auto_res
        moveq   #0,d0
        jsr     SND_SFX.l
        bra.w   .ei_drw

.ei_chk_del:
        ; DEL (78, 152, 50, 18)
        move.w  #78,d1
        move.w  #152,d2
        move.w  #50,d3
        move.w  #18,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .ei_chk_bk
        cmpi.b  #1,PACK_BUF+5.l
        bls.w   .ei_lp
        bsr.w   ed_delete_cur
        moveq   #0,d0
        jsr     SND_SFX.l
        rts

.ei_chk_bk:
        ; BACK (12, 174, 116, 18)
        move.w  #12,d1
        move.w  #174,d2
        move.w  #116,d3
        move.w  #18,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .ei_chk_nm
.ei_back:
        moveq   #0,d0
        jsr     SND_SFX.l
        rts

.ei_chk_nm:
        ; NAME (142, 34, 166, 14)
        move.w  #142,d1
        move.w  #34,d2
        move.w  #166,d3
        move.w  #14,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .ei_chk_ep
        moveq   #0,d0
        jsr     SND_SFX.l
        move.w  ED_CUR.l,d0
        bsr.w   ed_get_rec
        move.w  #178,d5
        move.w  #39,d2
        bsr.w   ed_edit_text
        bra.w   .ei_drw

.ei_chk_ep:
        move.w  ED_CUR.l,d0
        bsr.w   ed_get_rec
        movea.l a0,a4                   ; a4 = island rec
        ; EPOCH < (254, 50, 14, 12)
        move.w  #254,d1
        move.w  #50,d2
        move.w  #14,d3
        move.w  #12,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .ei_ep_gt
        tst.b   12(a4)
        beq.s   .ei_ep_w
        subq.b  #1,12(a4)
        bra.w   .ei_sfx_drw
.ei_ep_w: move.b #9,12(a4)
        bra.w   .ei_sfx_drw
.ei_ep_gt:
        move.w  #294,d1
        move.w  #50,d2
        move.w  #14,d3
        move.w  #12,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .ei_chk_gd
        addq.b  #1,12(a4)
        cmpi.b  #10,12(a4)
        blo.w   .ei_sfx_drw
        clr.b   12(a4)
        bra.w   .ei_sfx_drw

.ei_chk_gd:
        ; GODS < (254, 64, 14, 12) / > (294, 64, 14, 12)
        move.w  #254,d1
        move.w  #64,d2
        move.w  #14,d3
        move.w  #12,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .ei_gd_gt
        subq.b  #1,13(a4)
        cmpi.b  #2,13(a4)
        bhs.w   .ei_sfx_drw
        move.b  #4,13(a4)
        bra.w   .ei_sfx_drw
.ei_gd_gt:
        move.w  #294,d1
        move.w  #64,d2
        move.w  #14,d3
        move.w  #12,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .ei_chk_th
        addq.b  #1,13(a4)
        cmpi.b  #5,13(a4)
        blo.w   .ei_sfx_drw
        move.b  #2,13(a4)
        bra.w   .ei_sfx_drw

.ei_chk_th:
        ; THEME < (242, 78, 14, 12) / > (294, 78, 14, 12)
        move.w  #242,d1
        move.w  #78,d2
        move.w  #14,d3
        move.w  #12,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .ei_th_gt
        tst.b   14(a4)
        beq.s   .ei_th_w
        subq.b  #1,14(a4)
        bra.w   .ei_sfx_drw
.ei_th_w: move.b #6,14(a4)
        bra.w   .ei_sfx_drw
.ei_th_gt:
        move.w  #294,d1
        move.w  #78,d2
        move.w  #14,d3
        move.w  #12,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .ei_chk_ls
        addq.b  #1,14(a4)
        cmpi.b  #7,14(a4)
        blo.w   .ei_sfx_drw
        clr.b   14(a4)
.ei_sfx_drw:
        moveq   #0,d0
        jsr     SND_SFX.l
        bra.w   .ei_drw

.ei_chk_ls:
        ; LAND/SEA toggle (224, 96, 84, 14)
        move.w  #224,d1
        move.w  #96,d2
        move.w  #84,d3
        move.w  #14,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .ei_chk_res
        move.w  ED_SEC.l,d0
        bsr.w   ed_toggle_sec
        bra.w   .ei_sfx_drw

.ei_chk_res:
        ; Only if selected sector is LAND
        move.w  ED_SEC.l,d6
        tst.b   16(a4,d6.w)
        beq.w   .ei_lp
        move.w  d6,d5
        lsl.w   #3,d5
        lea     32(a4,d5.w),a5          ; a5 = sector 4x2B slots
        ; Check active slots 0..3
        moveq   #0,d7                   ; displayed row 0..3
.ei_rl:
        lea     ED_SLOT_MAP.l,a0
        move.b  0(a0,d7.w),d6
        bmi.w   .ei_chk_add
        ext.w   d6
        add.w   d6,d6
        move.w  d7,d2
        mulu.w  #14,d2
        addi.w  #114,d2                 ; y
        ; '-' button (248, y, 16, 12)
        move.w  #248,d1
        move.w  #16,d3
        move.w  #12,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .ei_rp
        cmpi.b  #1,1(a5,d6.w)
        bls.s   .ei_rm
        subq.b  #1,1(a5,d6.w)
        bra.w   .ei_sfx_drw
.ei_rp:
        ; '+' button (266, y, 16, 12)
        move.w  #266,d1
        move.w  #16,d3
        move.w  #12,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .ei_rx
        cmpi.b  #10,1(a5,d6.w)
        bhs.w   .ei_lp
        addq.b  #1,1(a5,d6.w)
        bra.w   .ei_sfx_drw
.ei_rx:
        ; 'X' button (286, y, 20, 12)
        move.w  #286,d1
        move.w  #20,d3
        move.w  #12,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.s   .ei_rn
.ei_rm: move.b  #$ff,0(a5,d6.w)
        clr.b   1(a5,d6.w)
        bra.w   .ei_sfx_drw
.ei_rn: addq.w  #1,d7
        cmpi.w  #4,d7
        blo.w   .ei_rl

.ei_chk_add:
        cmpi.w  #4,d7
        bhs.w   .ei_lp
        ; + ADD ELEMENT button (142, 174, 166, 18)
        move.w  #142,d1
        move.w  #174,d2
        move.w  #166,d3
        move.w  #18,d4
        jsr     HITBOX.l
        tst.l   d0
        beq.w   .ei_lp
        st      ED_PICK_EL.l
        bra.w   .ei_sfx_drw

; Returns d0.w = 0..15 if mouse clicked in 4x4 grid, else -1
ed_hit_grid:
        moveq   #0,d5
.hg_lp: move.w  d5,d0
        ext.l   d0
        divu.w  #4,d0
        move.w  d0,d2
        swap    d0
        mulu.w  #30,d0
        addi.w  #12,d0
        mulu.w  #28,d2
        addi.w  #34,d2
        move.w  d0,d1
        move.w  #28,d3
        move.w  #26,d4
        jsr     HITBOX.l
        tst.l   d0
        bne.s   .hg_ok
        addq.w  #1,d5
        cmpi.w  #16,d5
        blo.s   .hg_lp
        moveq   #-1,d0
        rts
.hg_ok: move.w  d5,d0
        rts

; Toggle sector d0.w Land/Sea on ED_CUR, auto-tile, seed default res if newly Land
ed_toggle_sec:
        movem.l d0-d2/a0-a1,-(a7)
        move.w  d0,d1
        move.w  ED_CUR.l,d0
        bsr.w   ed_get_rec
        tst.b   16(a0,d1.w)
        bne.s   .ts_sea
        move.b  #1,16(a0,d1.w)
        bsr.w   ed_autotile
        ; Seed WOOD 100 + ROCKS 100 if all 4 slots are empty
        move.w  d1,d2
        lsl.w   #3,d2
        lea     32(a0,d2.w),a1
        cmpi.b  #$ff,(a1)
        bne.s   .ts_dn
        move.b  #0,(a1)                 ; WOOD
        move.b  #2,1(a1)                ; 100
        move.b  #1,2(a1)                ; ROCKS
        move.b  #2,3(a1)                ; 100
        bra.s   .ts_dn
.ts_sea:
        clr.b   16(a0,d1.w)
        bsr.w   ed_autotile
        move.w  d1,d2
        lsl.w   #3,d2
        lea     32(a0,d2.w),a1
        moveq   #3,d0
.ts_cl: move.b  #$ff,(a1)+
        clr.b   (a1)+
        dbra    d0,.ts_cl
.ts_dn: movem.l (a7)+,d0-d2/a0-a1
        rts

; Delete ED_CUR island (shift remaining down)
ed_delete_cur:
        movem.l d0-d2/a0-a1,-(a7)
        moveq   #0,d1
        move.b  PACK_BUF+5.l,d1
        subq.w  #1,d1
        move.b  d1,PACK_BUF+5.l
        move.w  ED_CUR.l,d0
        cmp.w   d1,d0
        bhs.s   .dc_dn
        bsr.w   ed_get_rec
        movea.l a0,a1                   ; dst
        lea     REC_SIZE(a0),a0         ; src
        sub.w   d0,d1
        mulu.w  #REC_SIZE,d1
        subq.w  #1,d1
.dc_cp: move.b  (a0)+,(a1)+
        dbra    d1,.dc_cp
.dc_dn: clr.w   ED_PAGE.l
        movem.l (a7)+,d0-d2/a0-a1
        rts

; Handle click inside 20-element picker overlay
ed_handle_el_pick:
        ; CANCEL (110, 162, 100, 14)
        move.w  #110,d1
        move.w  #162,d2
        move.w  #100,d3
        move.w  #14,d4
        jsr     HITBOX.l
        tst.l   d0
        bne.s   .hep_cl
        moveq   #0,d5                   ; elem 0..19
.hep_l: move.w  d5,d0
        ext.l   d0
        divu.w  #10,d0                  ; col 0..1
        move.w  d0,d1
        swap    d0                      ; row 0..9
        mulu.w  #130,d1
        addi.w  #32,d1                  ; x
        mulu.w  #12,d0
        addi.w  #38,d0                  ; y
        move.w  d0,d2
        move.w  #126,d3
        move.w  #11,d4
        jsr     HITBOX.l
        tst.l   d0
        bne.s   .hep_pk
        addq.w  #1,d5
        cmpi.w  #20,d5
        blo.s   .hep_l
        rts
.hep_pk:
        move.w  ED_CUR.l,d0
        bsr.w   ed_get_rec
        move.w  ED_SEC.l,d1
        lsl.w   #3,d1
        lea     32(a0,d1.w),a1
        moveq   #3,d2
.hep_f: cmpi.b  #$ff,(a1)
        beq.s   .hep_w
        addq.l  #2,a1
        dbra    d2,.hep_f
        bra.s   .hep_cl
.hep_w: move.b  d5,(a1)
        move.b  #2,1(a1)                ; default 100
.hep_cl:
        clr.b   ED_PICK_EL.l
        moveq   #0,d0
        jsr     SND_SFX.l
        rts

; Draw Screen 2 (Island Editor)
ed_draw_island:
        bsr.w   ed_clear_bg
        move.w  ED_CUR.l,d0
        bsr.w   ed_get_rec
        movea.l a0,a4                   ; a4 = island rec

        lea     str_edit_isl(pc),a0
        move.w  #88,d5
        move.w  #10,d2
        bsr.w   ed_draw_shaded

        ; Left: 4x4 interactive grid
        moveq   #0,d0
        move.b  14(a4),d0
        lea     theme_cols(pc),a0
        move.b  0(a0,d0.w),d7           ; land col
        moveq   #0,d6
.di_g:  move.w  d6,d0
        ext.l   d0
        divu.w  #4,d0
        move.w  d0,d2
        swap    d0
        mulu.w  #30,d0
        addi.w  #12,d0
        mulu.w  #28,d2
        addi.w  #34,d2
        move.w  d0,d1
        moveq   #5,d4
        moveq   #4,d0
        cmp.w   ED_SEC.l,d6
        bne.s   .di_gb
        moveq   #15,d4
        moveq   #15,d0
.di_gb: move.w  #28,d3
        move.w  #26,d5
        bsr.w   ed_bevel_box
        moveq   #1,d4
        tst.b   16(a4,d6.w)
        beq.s   .di_gf
        move.w  d7,d4
.di_gf: movem.l d1-d3/d5,-(a7)
        addq.w  #2,d1
        addq.w  #2,d2
        moveq   #24,d3
        moveq   #22,d5
        bsr.w   ed_fill_rect
        movem.l (a7)+,d1-d3/d5
        addq.w  #1,d6
        cmpi.w  #16,d6
        blo.s   .di_g

        ; AUTO RES / DEL / BACK
        move.w  #12,d1
        move.w  #152,d2
        move.w  #62,d3
        move.w  #18,d5
        moveq   #13,d4
        moveq   #5,d0
        bsr.w   ed_bevel_box
        lea     str_autores(pc),a0
        move.w  #18,d5
        move.w  #158,d2
        moveq   #2,d4
        bsr.w   ed_draw_str

        move.w  #78,d1
        move.w  #152,d2
        move.w  #50,d3
        move.w  #18,d5
        moveq   #10,d4
        moveq   #4,d0
        bsr.w   ed_bevel_box
        lea     str_del(pc),a0
        move.w  #94,d5
        move.w  #158,d2
        moveq   #2,d4
        bsr.w   ed_draw_str

        move.w  #12,d1
        move.w  #174,d2
        move.w  #116,d3
        move.w  #18,d5
        moveq   #13,d4
        moveq   #9,d0
        bsr.w   ed_bevel_box
        lea     str_back(pc),a0
        move.w  #58,d5
        move.w  #180,d2
        moveq   #2,d4
        bsr.w   ed_draw_str

        ; Right top: NAME, EPOCH, GODS, THEME
        move.w  #142,d1
        move.w  #34,d2
        move.w  #166,d3
        move.w  #14,d5
        moveq   #13,d4
        moveq   #5,d0
        bsr.w   ed_bevel_box
        lea     str_name(pc),a0
        move.w  #146,d5
        move.w  #39,d2
        moveq   #15,d4
        bsr.w   ed_draw_str
        movea.l a4,a0
        move.w  #178,d5
        moveq   #2,d4
        bsr.w   ed_draw_str

        lea     str_epoch(pc),a0
        move.w  #146,d5
        move.w  #53,d2
        moveq   #15,d4
        bsr.w   ed_draw_str
        move.w  #254,d1
        move.w  #50,d2
        bsr.w   ed_draw_lr
        moveq   #0,d0
        move.b  12(a4),d0
        addq.w  #1,d0
        move.w  #274,d5
        move.w  #53,d2
        moveq   #2,d4
        bsr.w   ed_draw_num

        lea     str_gods(pc),a0
        move.w  #146,d5
        move.w  #67,d2
        moveq   #15,d4
        bsr.w   ed_draw_str
        move.w  #254,d1
        move.w  #64,d2
        bsr.s   ed_draw_lr
        moveq   #0,d0
        move.b  13(a4),d0
        move.w  #277,d5
        move.w  #67,d2
        moveq   #2,d4
        bsr.w   ed_draw_num

        lea     str_theme(pc),a0
        move.w  #146,d5
        move.w  #81,d2
        moveq   #15,d4
        bsr.w   ed_draw_str
        move.w  #242,d1
        move.w  #78,d2
        bsr.s   ed_draw_lr2
        moveq   #0,d0
        move.b  14(a4),d0
        lsl.w   #2,d0
        lea     theme_names(pc),a0
        movea.l 0(a0,d0.w),a0
        move.w  #260,d5
        move.w  #81,d2
        moveq   #2,d4
        bsr.w   ed_draw_str
        bra.w   ed_draw_island_sec

ed_draw_lr:
        move.w  #14,d3
        move.w  #12,d5
        moveq   #5,d4
        moveq   #4,d0
        bsr.w   ed_bevel_box
        lea     str_lt(pc),a0
        move.w  d1,d5
        addq.w  #5,d5
        addq.w  #3,d2
        moveq   #2,d4
        bsr.w   ed_draw_str
        subq.w  #3,d2
        move.w  #294,d1
        move.w  #12,d5
        moveq   #5,d4
        moveq   #4,d0
        bsr.w   ed_bevel_box
        lea     str_gt(pc),a0
        move.w  #299,d5
        addq.w  #3,d2
        moveq   #2,d4
        bsr.w   ed_draw_str
        rts

ed_draw_lr2:
        move.w  #14,d3
        move.w  #12,d5
        moveq   #5,d4
        moveq   #4,d0
        bsr.w   ed_bevel_box
        lea     str_lt(pc),a0
        move.w  d1,d5
        addq.w  #5,d5
        addq.w  #3,d2
        moveq   #2,d4
        bsr.w   ed_draw_str
        subq.w  #3,d2
        move.w  #294,d1
        move.w  #12,d5
        moveq   #5,d4
        moveq   #4,d0
        bsr.w   ed_bevel_box
        lea     str_gt(pc),a0
        move.w  #299,d5
        addq.w  #3,d2
        moveq   #2,d4
        bsr.w   ed_draw_str
        rts

ed_draw_island_sec:
        ; Selected sector header + LAND/SEA button
        lea     str_sec(pc),a0
        move.w  #146,d5
        move.w  #100,d2
        moveq   #13,d4
        bsr.w   ed_draw_str
        move.w  ED_SEC.l,d0
        move.w  #170,d5
        bsr.w   ed_draw_num

        move.w  #224,d1
        move.w  #96,d2
        move.w  #84,d3
        move.w  #14,d5
        moveq   #13,d4
        moveq   #5,d0
        bsr.w   ed_bevel_box
        move.w  ED_SEC.l,d6
        lea     str_sea(pc),a0
        moveq   #14,d4
        tst.b   16(a4,d6.w)
        beq.s   .di_ls
        lea     str_land(pc),a0
        moveq   #13,d4
.di_ls: move.w  #254,d5
        move.w  #100,d2
        bsr.w   ed_draw_str

        tst.b   16(a4,d6.w)
        beq.w   .di_chk_ov

        ; Resource list (up to 4 slots)
        move.w  d6,d5
        lsl.w   #3,d5
        lea     32(a4,d5.w),a5
        lea     ED_SLOT_MAP.l,a3
        move.l  #$ffffffff,(a3)
        moveq   #0,d7                   ; displayed row 0..3
        moveq   #0,d6                   ; raw slot 0..3
.di_rl:
        move.w  d6,d3
        add.w   d3,d3
        moveq   #0,d0
        move.b  0(a5,d3.w),d0
        cmpi.b  #20,d0
        bhs.w   .di_rn
        move.b  d6,0(a3,d7.w)
        move.w  d7,d2
        mulu.w  #14,d2
        addi.w  #114,d2                 ; y
        lsl.w   #2,d0
        lea     elem_names(pc),a0
        movea.l 0(a0,d0.w),a0
        move.w  #144,d5
        addq.w  #4,d2
        moveq   #2,d4
        bsr.w   ed_draw_str
        move.w  d6,d3
        add.w   d3,d3
        moveq   #0,d0
        move.b  1(a5,d3.w),d0
        mulu.w  #50,d0
        move.w  #216,d5
        moveq   #15,d4
        bsr.w   ed_draw_num
        subq.w  #4,d2
        ; '-', '+', 'X' buttons
        move.w  #248,d1
        move.w  #16,d3
        move.w  #12,d5
        moveq   #5,d4
        moveq   #4,d0
        bsr.w   ed_bevel_box
        lea     str_minus(pc),a0
        move.w  #254,d5
        addq.w  #4,d2
        moveq   #2,d4
        bsr.w   ed_draw_str
        subq.w  #4,d2
        move.w  #266,d1
        move.w  #16,d3
        move.w  #12,d5
        moveq   #5,d4
        moveq   #4,d0
        bsr.w   ed_bevel_box
        lea     str_plus(pc),a0
        move.w  #272,d5
        addq.w  #4,d2
        moveq   #2,d4
        bsr.w   ed_draw_str
        subq.w  #4,d2
        move.w  #286,d1
        move.w  #20,d3
        move.w  #12,d5
        moveq   #10,d4
        moveq   #4,d0
        bsr.w   ed_bevel_box
        lea     str_x(pc),a0
        move.w  #294,d5
        addq.w  #4,d2
        moveq   #2,d4
        bsr.w   ed_draw_str
        addq.w  #1,d7
.di_rn: addq.w  #1,d6
        cmpi.w  #4,d6
        blo.w   .di_rl

        cmpi.w  #4,d7
        bhs.s   .di_chk_ov
        move.w  #142,d1
        move.w  #174,d2
        move.w  #166,d3
        move.w  #18,d5
        moveq   #15,d4
        moveq   #6,d0
        bsr.w   ed_bevel_box
        lea     str_add_el(pc),a0
        move.w  #186,d5
        move.w  #180,d2
        moveq   #15,d4
        bsr.w   ed_draw_str

.di_chk_ov:
        tst.b   ED_PICK_EL.l
        beq.s   .di_done
        bsr.w   ed_draw_el_pick
.di_done:
        move.w  #1,$40ee.w
        clr.b   $40a4.w
        clr.b   $40a6.w
        rts

; Draw 20-element picker modal
ed_draw_el_pick:
        move.w  #24,d1
        move.w  #20,d2
        move.w  #272,d3
        move.w  #162,d5
        moveq   #15,d4
        moveq   #6,d0
        bsr.w   ed_bevel_box
        lea     str_pick_el(pc),a0
        move.w  #118,d5
        move.w  #26,d2
        moveq   #15,d4
        bsr.w   ed_draw_str
        moveq   #0,d6
.ep_l:  move.w  d6,d0
        ext.l   d0
        divu.w  #10,d0
        move.w  d0,d1
        swap    d0
        mulu.w  #130,d1
        addi.w  #32,d1
        mulu.w  #12,d0
        addi.w  #38,d0
        move.w  d0,d2
        move.w  #126,d3
        move.w  #11,d5
        moveq   #5,d4
        moveq   #4,d0
        bsr.w   ed_bevel_box
        move.w  d6,d0
        lsl.w   #2,d0
        lea     elem_names(pc),a0
        movea.l 0(a0,d0.w),a0
        move.w  d1,d5
        addq.w  #6,d5
        addq.w  #3,d2
        moveq   #2,d4
        bsr.w   ed_draw_str
        addq.w  #1,d6
        cmpi.w  #20,d6
        blo.s   .ep_l

        move.w  #110,d1
        move.w  #162,d2
        move.w  #100,d3
        move.w  #14,d5
        moveq   #13,d4
        moveq   #9,d0
        bsr.w   ed_bevel_box
        lea     str_cancel(pc),a0
        move.w  #142,d5
        move.w  #167,d2
        moveq   #2,d4
        bsr.w   ed_draw_str
        rts

; ---- Inline text editor for 12B NUL-terminated buffer a0 at (d5, d2) ----
ed_edit_text:
        movem.l d0-d7/a0-a2,-(a7)
        movea.l a0,a2
        move.w  d5,d6
        move.w  d2,d7
.et_dr:
        move.w  d6,d1
        move.w  d7,d2
        subq.w  #2,d2
        move.w  #80,d3
        move.w  #9,d5
        moveq   #4,d4
        bsr.w   ed_fill_rect
        movea.l a2,a0
        move.w  d6,d5
        move.w  d7,d2
        moveq   #15,d4
        bsr.w   ed_draw_str
.et_lp:
        move.w  $40c2.w,d0
.et_v:  cmp.w   $40c2.w,d0
        beq.s   .et_v
        jsr     $6070.w
        jsr     $6026.w
        jsr     $6020.w
        tst.b   $40a6.w
        bne.s   .et_dn
        tst.w   d0
        beq.s   .et_lp
        cmpi.w  #13,d0                  ; Return
        beq.s   .et_dn
        cmpi.w  #$1b,d0                 ; Esc
        beq.s   .et_dn
        cmpi.w  #8,d0                   ; Backspace
        bne.s   .et_ch
        movea.l a2,a0
        moveq   #0,d1
.et_ln: tst.b   (a0)+
        beq.s   .et_bs
        addq.w  #1,d1
        bra.s   .et_ln
.et_bs: tst.w   d1
        beq.s   .et_lp
        clr.b   -1(a2,d1.w)
        bra.s   .et_dr
.et_ch: cmpi.w  #'a',d0
        blo.s   .et_uc
        cmpi.w  #'z',d0
        bhi.s   .et_uc
        subi.w  #$20,d0
.et_uc: cmpi.w  #' ',d0
        blo.s   .et_lp
        cmpi.w  #'Z',d0
        bhi.s   .et_lp
        movea.l a2,a0
        moveq   #0,d1
.et_l2: tst.b   (a0)+
        beq.s   .et_ap
        addq.w  #1,d1
        bra.s   .et_l2
.et_ap: cmpi.w  #10,d1
        bhs.s   .et_lp
        move.b  d0,0(a2,d1.w)
        clr.b   1(a2,d1.w)
        bra.w   .et_dr
.et_dn: clr.b   $40a6.w
        movem.l (a7)+,d0-d7/a0-a2
        rts

; ============================================================================
; COMPACT GRAPHICS PRIMITIVES (ST-Low 4-plane)
; ============================================================================
ed_clear_bg:
        clr.w   $40ee.w
        move.w  $40c2.w,d0
.ec_v:  cmp.w   $40c2.w,d0
        beq.s   .ec_v
        clr.l   $6184.l
        moveq   #0,d0
        move.b  $ffff8201.w,d0
        swap    d0
        move.b  $ffff8203.w,d0
        lsl.w   #8,d0
        movea.l d0,a6
        movea.l a6,a0
        move.w  #7999,d0
.ec_cl: clr.l   (a0)+
        dbra    d0,.ec_cl
        rts

; 16-entry x 4-word plane mask table for colors 0..15
ed_col_tbl:
        dc.w    $0000,$0000,$0000,$0000 ; 0
        dc.w    $ffff,$0000,$0000,$0000 ; 1
        dc.w    $0000,$ffff,$0000,$0000 ; 2
        dc.w    $ffff,$ffff,$0000,$0000 ; 3
        dc.w    $0000,$0000,$ffff,$0000 ; 4
        dc.w    $ffff,$0000,$ffff,$0000 ; 5
        dc.w    $0000,$ffff,$ffff,$0000 ; 6
        dc.w    $ffff,$ffff,$ffff,$0000 ; 7
        dc.w    $0000,$0000,$0000,$ffff ; 8
        dc.w    $ffff,$0000,$0000,$ffff ; 9
        dc.w    $0000,$ffff,$0000,$ffff ; 10
        dc.w    $ffff,$ffff,$0000,$ffff ; 11
        dc.w    $0000,$0000,$ffff,$ffff ; 12
        dc.w    $ffff,$0000,$ffff,$ffff ; 13
        dc.w    $0000,$ffff,$ffff,$ffff ; 14
        dc.w    $ffff,$ffff,$ffff,$ffff ; 15

; d1=x, d2=y, d3=w, d5=h, d4=color, a6=screen (word-wide 16px ST-Low filler)
ed_fill_rect:
        movem.l d0-d7/a0-a2,-(a7)
        tst.w   d3
        ble.w   .fr_dn
        tst.w   d5
        ble.w   .fr_dn

        andi.w  #$0f,d4
        lsl.w   #3,d4
        lea     ed_col_tbl(pc),a2
        adda.w  d4,a2
        movem.l (a2),d6-d7              ; d6=p0:p1, d7=p2:p3

        move.w  d1,d4
        add.w   d3,d4
        subq.w  #1,d4                   ; d4 = x2 = x + w - 1

        move.w  d1,d0
        andi.w  #$0f,d0
        move.w  #$ffff,d3
        lsr.w   d0,d3
        move.w  d3,d0                   ; d0 = lm = $ffff >> (x & 15)

        move.w  d4,d3
        andi.w  #$0f,d3
        eori.w  #$0f,d3
        move.w  #$ffff,a0               ; temp via d3? no, use d1 after w1
        move.w  d1,-(a7)                ; save x on stack briefly
        move.w  #$ffff,d1
        lsl.w   d3,d1                   ; d1 = rm = $ffff << (15 - (x2 & 15))

        move.w  (a7)+,d3                ; d3 = x
        lsr.w   #4,d3                   ; d3 = w1 = x >> 4
        lsr.w   #4,d4                   ; d4 = w2 = x2 >> 4

        mulu.w  #160,d2
        move.w  d3,a0                   ; temp
        ext.l   d3
        lsl.l   #3,d3
        add.l   d3,d2
        lea     0(a6,d2.l),a1           ; a1 = row start (a6 + y*160 + w1*8)

        move.w  a0,d3                   ; d3 = w1
        sub.w   d3,d4                   ; d4 = w2 - w1
        subq.w  #1,d5                   ; d5 = h - 1
        tst.w   d4
        bne.s   .fr_multi

        ; Single-chunk case (w1 == w2)
        and.w   d1,d0                   ; d0 = combined mask M
        move.w  d0,d2
        not.w   d2                      ; d2 = ~M
.fr_s1: movea.l a1,a0
        and.w   d2,(a0)
        move.w  0(a2),d4
        and.w   d0,d4
        or.w    d4,(a0)+
        and.w   d2,(a0)
        move.w  2(a2),d4
        and.w   d0,d4
        or.w    d4,(a0)+
        and.w   d2,(a0)
        move.w  4(a2),d4
        and.w   d0,d4
        or.w    d4,(a0)+
        and.w   d2,(a0)
        move.w  6(a2),d4
        and.w   d0,d4
        or.w    d4,(a0)+
        lea     160(a1),a1
        dbra    d5,.fr_s1
        bra.s   .fr_dn

        ; Multi-chunk case (w1 < w2)
.fr_multi:
        move.w  d4,d3
        subq.w  #2,d3                   ; d3 = mid_cnt - 1 (negative if adjacent)
.fr_row:
        movea.l a1,a0
        ; Left edge (mask d0)
        move.w  d0,d2
        not.w   d2
        and.w   d2,(a0)
        move.w  0(a2),d4
        and.w   d0,d4
        or.w    d4,(a0)+
        and.w   d2,(a0)
        move.w  2(a2),d4
        and.w   d0,d4
        or.w    d4,(a0)+
        and.w   d2,(a0)
        move.w  4(a2),d4
        and.w   d0,d4
        or.w    d4,(a0)+
        and.w   d2,(a0)
        move.w  6(a2),d4
        and.w   d0,d4
        or.w    d4,(a0)+

        ; Middle full 16px chunks
        move.w  d3,d4
        bmi.s   .fr_rt
.fr_m:  move.l  d6,(a0)+
        move.l  d7,(a0)+
        dbra    d4,.fr_m

        ; Right edge (mask d1)
.fr_rt: move.w  d1,d2
        not.w   d2
        and.w   d2,(a0)
        move.w  0(a2),d4
        and.w   d1,d4
        or.w    d4,(a0)+
        and.w   d2,(a0)
        move.w  2(a2),d4
        and.w   d1,d4
        or.w    d4,(a0)+
        and.w   d2,(a0)
        move.w  4(a2),d4
        and.w   d1,d4
        or.w    d4,(a0)+
        and.w   d2,(a0)
        move.w  6(a2),d4
        and.w   d1,d4
        or.w    d4,(a0)+

        lea     160(a1),a1
        dbra    d5,.fr_row

.fr_dn: movem.l (a7)+,d0-d7/a0-a2
        rts

; d1=x, d2=y, d3=w, d5=h, d4=hi_col, d0=lo_col, a6=screen
ed_bevel_box:
        movem.l d0-d7/a1-a2,-(a7)
        move.w  d0,d6                   ; lo_col
        move.w  d4,d7                   ; hi_col
        addq.w  #1,d1
        addq.w  #1,d2
        subq.w  #2,d3
        subq.w  #2,d5
        moveq   #4,d4
        bsr.w   ed_fill_rect
        subq.w  #1,d1
        subq.w  #1,d2
        addq.w  #2,d3
        addq.w  #2,d5
        move.w  d5,d0                   ; save h
        moveq   #1,d5
        move.w  d7,d4                   ; hi_col
        bsr.w   ed_fill_rect            ; top border (x, y, w, 1)
        move.w  d0,d5                   ; restore h
        move.w  d3,d0                   ; save w
        moveq   #1,d3
        bsr.w   ed_fill_rect            ; left border (x, y, 1, h)
        add.w   d0,d1
        subq.w  #1,d1                   ; x + w - 1
        move.w  d6,d4                   ; lo_col
        bsr.w   ed_fill_rect            ; right border (x+w-1, y, 1, h)
        sub.w   d0,d1
        addq.w  #1,d1                   ; restore x
        move.w  d0,d3                   ; restore w
        add.w   d5,d2
        subq.w  #1,d2                   ; y + h - 1
        moveq   #1,d5
        bsr.w   ed_fill_rect            ; bottom border (x, y+h-1, w, 1)
        movem.l (a7)+,d0-d7/a1-a2
        rts

; a1=row ptr, d3.w=x, d4.b=color (0..15). Preserves all regs.
ed_plot_px:
        movem.l d0-d3/a0,-(a7)
        move.w  d3,d0
        andi.w  #$0f,d0
        move.w  #$8000,d1
        lsr.w   d0,d1
        move.w  d1,d2
        not.w   d2
        lsr.w   #4,d3
        lsl.w   #3,d3
        lea     0(a1,d3.w),a0
        moveq   #3,d0
        move.b  d4,d3
.epx_l: and.w   d2,(a0)
        lsr.b   #1,d3
        bcc.s   .epx_n
        or.w    d1,(a0)
.epx_n: addq.l  #2,a0
        dbra    d0,.epx_l
        movem.l (a7)+,d0-d3/a0
        rts

; a0=ASCII, d5=x, d2=y, d4=color, a6=screen (1x scale)
ed_draw_shaded:
        movem.l d4-d5/a0,-(a7)
        addq.w  #1,d5
        addq.w  #1,d2
        moveq   #8,d4
        bsr.s   ed_draw_str_2x
        subq.w  #1,d5
        subq.w  #1,d2
        moveq   #15,d4
        bsr.s   ed_draw_str_2x
        movem.l (a7)+,d4-d5/a0
        rts

ed_draw_str_2x:
        moveq   #2,d1
        bra.s   ed_ds_go
ed_draw_str:
        moveq   #1,d1
ed_ds_go:
        movem.l d0-d7/a0-a3,-(a7)
        mulu.w  #160,d2
        lea     0(a6,d2.l),a3
        move.w  d1,d6
.dsc_c: moveq   #0,d0
        move.b  (a0)+,d0
        beq.w   .dsc_dn
        cmpi.b  #'A',d0
        blo.s   .n_az
        cmpi.b  #'Z',d0
        bhi.s   .n_az
        subi.b  #'A',d0
        bra.s   .got_i
.n_az:  cmpi.b  #'a',d0
        blo.s   .n_lc
        cmpi.b  #'z',d0
        bhi.s   .n_lc
        subi.b  #'a',d0
        bra.s   .got_i
.n_lc:  cmpi.b  #'0',d0
        blo.s   .n_09
        cmpi.b  #'9',d0
        bhi.s   .n_09
        subi.b  #'0'-26,d0
        bra.s   .got_i
.n_09:  moveq   #36,d0
        cmpi.b  #'.',-1(a0)
        bne.s   .n1
        moveq   #37,d0
        bra.s   .got_i
.n1:    cmpi.b  #':',-1(a0)
        bne.s   .n2
        moveq   #38,d0
        bra.s   .got_i
.n2:    cmpi.b  #'-',-1(a0)
        bne.s   .n3
        moveq   #39,d0
        bra.s   .got_i
.n3:    cmpi.b  #'+',-1(a0)
        bne.s   .n4
        moveq   #40,d0
        bra.s   .got_i
.n4:    cmpi.b  #'/',-1(a0)
        bne.s   .n5
        moveq   #41,d0
        bra.s   .got_i
.n5:    cmpi.b  #'<',-1(a0)
        bne.s   .n6
        moveq   #42,d0
        bra.s   .got_i
.n6:    cmpi.b  #'>',-1(a0)
        bne.s   .got_i
        moveq   #43,d0
.got_i: mulu.w  #5,d0
        lea     ed_font(pc),a2
        adda.w  d0,a2
        movea.l a3,a1
        moveq   #4,d7
.dsc_r: move.b  (a2)+,d2
        move.w  d6,d0
        subq.w  #1,d0
.dsc_sy:
        move.w  d5,d3
        moveq   #4,d1
        move.b  d2,-(a7)
.dsc_p: btst    d1,(a7)
        beq.s   .dsc_sp
        bsr.w   ed_plot_px
        cmpi.w  #2,d6
        bne.s   .dsc_sp
        addq.w  #1,d3
        bsr.w   ed_plot_px
        subq.w  #1,d3
.dsc_sp:
        add.w   d6,d3
        dbra    d1,.dsc_p
        move.b  (a7)+,d2
        lea     160(a1),a1
        dbra    d0,.dsc_sy
        dbra    d7,.dsc_r
        move.w  d6,d0
        mulu.w  #6,d0
        add.w   d0,d5
        bra.w   .dsc_c
.dsc_dn:
        movem.l (a7)+,d0-d7/a0-a3
        rts

; Draw unsigned number d0.w at (d5, d2), color d4, a6=screen
ed_draw_num:
        movem.l d0-d2/a0,-(a7)
        lea     .nbuf+6(pc),a0
        clr.b   (a0)
        andi.l  #$ffff,d0
        bne.s   .nl
        move.b  #'0',-(a0)
        bra.s   .nd
.nl:    divu.w  #10,d0
        swap    d0
        addi.b  #'0',d0
        move.b  d0,-(a0)
        clr.w   d0
        swap    d0
        bne.s   .nl
.nd:    bsr.w   ed_draw_str
        movem.l (a7)+,d0-d2/a0
        rts
.nbuf:  dcb.b   8,0

; ============================================================================
; TABLES & STRINGS
; ============================================================================
theme_cols:
        dc.b    13,14,2,12,10,5,7,0     ; GRASS, SAND, ICE, SWAMP, LAVA, STONE, ALIEN
theme_names:
        dc.l    th_0,th_1,th_2,th_3,th_4,th_5,th_6
th_0:   dc.b    "GRASS",0
th_1:   dc.b    "SAND",0
th_2:   dc.b    "ICE",0
th_3:   dc.b    "SWAMP",0
th_4:   dc.b    "LAVA",0
th_5:   dc.b    "STONE",0
th_6:   dc.b    "ALIEN",0

elem_names:
        dc.l    el_0,el_1,el_2,el_3,el_4,el_5,el_6,el_7,el_8,el_9
        dc.l    el_10,el_11,el_12,el_13,el_14,el_15,el_16,el_17,el_18,el_19
el_0:   dc.b    "WOOD",0
el_1:   dc.b    "ROCKS",0
el_2:   dc.b    "BONES",0
el_3:   dc.b    "SLATE",0
el_4:   dc.b    "MOONLITE",0
el_5:   dc.b    "PLANETAR",0
el_6:   dc.b    "BETHLIUM",0
el_7:   dc.b    "SOLARIUM",0
el_8:   dc.b    "ARULDITE",0
el_9:   dc.b    "HERBIRIT",0
el_10:  dc.b    "YERIDIUM",0
el_11:  dc.b    "VALIUM",0
el_12:  dc.b    "PARASITE",0
el_13:  dc.b    "AQUARIUM",0
el_14:  dc.b    "PALADIUM",0
el_15:  dc.b    "ONION",0
el_16:  dc.b    "TEDIUM",0
el_17:  dc.b    "MORON",0
el_18:  dc.b    "MAAMITE",0
el_19:  dc.b    "ALIEN",0

str_ed_title: dc.b "ISLAND EDITOR",0
str_edit_isl: dc.b "EDIT ISLAND",0
str_def_pack: dc.b "MY CAMPAIGN",0
str_def_isl:  dc.b "NEW ISLAND",0
str_fn_hd:    dc.b "CUSTOM.MLM",0
str_fn_flp:   dc.b "A:\CUSTOM.MLM",0
str_pack:     dc.b "PACK:",0
str_of28:     dc.b "/28",0
str_ep:       dc.b "EP",0
str_g:        dc.b "G",0
str_add_isl:  dc.b "+ ADD",0
str_save:     dc.b "SAVE",0
str_load:     dc.b "LOAD",0
str_hd:       dc.b "HD",0
str_flp:      dc.b "A:",0
str_exit:     dc.b "EXIT",0
str_saved:    dc.b "SAVED",0
str_loaded:   dc.b "LOADED",0
str_err:      dc.b "ERR",0
str_nofile:   dc.b "NO FILE",0
str_autores:  dc.b "AUTO RES",0
str_del:      dc.b "DEL",0
str_back:     dc.b "BACK",0
str_name:     dc.b "NAME:",0
str_epoch:    dc.b "EPOCH:",0
str_gods:     dc.b "GODS:",0
str_theme:    dc.b "THEME:",0
str_sec:      dc.b "SEC",0
str_land:     dc.b "LAND",0
str_sea:      dc.b "SEA",0
str_add_el:   dc.b "+ ADD ELEMENT",0
str_pick_el:  dc.b "PICK ELEMENT",0
str_cancel:   dc.b "CANCEL",0
str_minus:    dc.b "-",0
str_plus:     dc.b "+",0
str_x:        dc.b "X",0
str_lt:       dc.b "<",0
str_gt:       dc.b ">",0
        even

; 5x5 font: A..Z (0..25), 0..9 (26..35), space(36), .(37), :(38), -(39), +(40), /(41), <(42), >(43)
ed_font:
        dc.b $0e,$11,$1f,$11,$11, $1e,$11,$1e,$11,$1e, $0e,$11,$10,$11,$0e, $1c,$12,$12,$12,$1c
        dc.b $1f,$10,$1e,$10,$1f, $1f,$10,$1e,$10,$10, $0e,$10,$13,$11,$0e, $11,$11,$1f,$11,$11
        dc.b $0e,$04,$04,$04,$0e, $07,$02,$02,$12,$0c, $11,$12,$1c,$12,$11, $10,$10,$10,$10,$1f
        dc.b $11,$1b,$15,$11,$11, $11,$19,$15,$13,$11, $0e,$11,$11,$11,$0e, $1e,$11,$1e,$10,$10
        dc.b $0e,$11,$15,$12,$0d, $1e,$11,$1e,$12,$11, $0f,$10,$0e,$01,$1e, $1f,$04,$04,$04,$04
        dc.b $11,$11,$11,$11,$0e, $11,$11,$11,$0a,$04, $11,$11,$15,$1b,$11, $11,$0a,$04,$0a,$11
        dc.b $11,$0a,$04,$04,$04, $1f,$02,$04,$08,$1f
        dc.b $0e,$13,$15,$19,$0e, $04,$0c,$04,$04,$0e, $1e,$01,$0e,$10,$1f, $1e,$01,$0e,$01,$1e
        dc.b $12,$12,$1f,$02,$02, $1f,$10,$1e,$01,$1e, $0e,$10,$1e,$11,$0e, $1f,$01,$02,$04,$04
        dc.b $0e,$11,$0e,$11,$0e, $0e,$11,$0f,$01,$0e
        dc.b $00,$00,$00,$00,$00, $00,$00,$00,$00,$04, $00,$04,$00,$04,$00, $00,$00,$0e,$00,$00
        dc.b $00,$04,$0e,$04,$00, $01,$02,$04,$08,$10, $02,$04,$08,$04,$02, $08,$04,$02,$04,$08
