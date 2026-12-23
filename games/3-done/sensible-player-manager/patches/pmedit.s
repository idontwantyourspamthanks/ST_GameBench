; ---------------------------------------------------------------------------
; Player Manager v1.5 — In-Game Custom Nation Editor (FILES/PMEDIT.BIN)
; Loaded on-demand from the Main Menu into $0d0000 (idle STE match arena,
; ~600 KB free RAM on Title Menu -> ZERO impact on PMLA or PMEXT.BIN!).
;
; Saves directly to FILES/LG_CST1.BIN..LG_CST4.BIN (save-as-you-go!) and
; supports Export/Import of shareable .PMN nation packs to/from blank
; floppies (A: / B:) or HD (CUSTOM\*.PMN).
; ---------------------------------------------------------------------------

        include "build/tmp/pm_base_syms.inc"

        org     $0d0000

; Workspace RAM at $0e0000 (not stored in PMEDIT.BIN on disk!)
ED_PACK_BUF     equ     $0e0000         ; 5,120 B raw LG_*.BIN load/compile buffer
ED_COUNTRY      equ     $0e1400         ; 16 B Country Name
ED_CUP          equ     $0e1410         ; 16 B Cup Name
ED_DIV_LBL      equ     $0e1420         ; 4 x 12 = 48 B Div 1..4 labels
ED_FLAG_ST      equ     $0e1450         ; 4 B: style(0..5), col1, col2, col3
ED_CURR_SYM     equ     $0e1454         ; 4 B: 1..3 char currency symbol
ED_CURR_MULT    equ     $0e1458         ; .w multiplier index (0..9)
ED_NUM_DIVS     equ     $0e145a         ; .w (3 or 4)
ED_DIV_SIZES    equ     $0e145c         ; 4 x .w club counts
ED_PROMO        equ     $0e1464         ; .w (0=Std 3up/dn, 1=Sco 3D, 2=Ita C1)
ED_XFER_WK      equ     $0e1466         ; .w transfer deadline week (10..36)
ED_SLOT         equ     $0e1468         ; .w active slot 0..3 (LG_CST1..4.BIN)
ED_DIRTY        equ     $0e146a         ; .w 1 = unsaved changes
ED_CUR_DIV      equ     $0e146c         ; .w active div tab 0..3 in Clubs screen
ED_SUR_PAGE     equ     $0e146e         ; .w active page 0..9 in Surnames screen
ED_CLUBS        equ     $0e1500         ; 92 x 20 = 1,840 B club names
ED_KITS1        equ     $0e1c40         ; 92 x 2  = 184 B home kits
ED_KITS2        equ     $0e1cf8         ; 92 x 2  = 184 B away kits
ED_SURNAMES     equ     $0e1e00         ; 183 x 16 = 2,928 B surnames
ED_DTA          equ     $0e2a00         ; 44 B GEMDOS DTA
ED_IMP_LIST     equ     $0e2a40         ; 12 x 16 = 192 B discovered .PMN names
ED_IMP_CNT      equ     $0e2b00         ; .w count of discovered .PMN files
ED_FNAME_BUF    equ     $0e2b10         ; 32 B temp path buffer
ED_STR_TMP      equ     $0e2b40         ; 64 B temp display string buffer
BR_WANT_DRV     equ     $0b7b00+$19e    ; shared HAGA Fopen/Fcreate drive router
BR_FORCE_MC     equ     $0b7b00+$1a0    ; shared HAGA media-change flush flag

; Header offsets inside LG_*.BIN
LG_ID           equ     $00
LG_NUM_DIVS     equ     $02
LG_TOTAL_TEAMS  equ     $04
LG_DIV_SIZES    equ     $06
LG_DIV_CYCLES   equ     $0e
LG_QUOTAS       equ     $12
LG_SQUAD_DIV    equ     $22
LG_MAX_WEEKS    equ     $32
LG_DIV1_WEEKS   equ     $34
LG_HALF_WEEKS   equ     $36
LG_XFER_WEEKS   equ     $38
LG_CUP_WEEKS    equ     $3a
LG_PROMO_MODE   equ     $40
LG_CURR_MODE    equ     $41
LG_CUP_R0_ST    equ     $42
LG_CUP_R0_POOL  equ     $43
LG_CUP_R0_PICK  equ     $44
LG_CUP_R1_POOL  equ     $45
LG_CUP_R1_PICK  equ     $46
LG_EXT_FLAGS    equ     $47
LG_OFF_NAMES    equ     $48
LG_OFF_KITS1    equ     $4a
LG_OFF_KITS2    equ     $4c
LG_OFF_SURNAMES equ     $4e
LG_DIV_LABELS   equ     $50
LG_CUP_NAME     equ     $80
; Extended v1.5 Custom Nation Header ($90..$af, present when LG_EXT_FLAGS & 1)
LG_C_NAME       equ     $90             ; 16 B
LG_C_FLAG       equ     $a0             ; 4 B (style, col1, col2, col3)
LG_C_CURR_SYM   equ     $a4             ; 4 B
LG_C_CURR_MULT  equ     $a8             ; .w

; ---------------------------------------------------------------------------
; Entry Point ($0d0000): pmedit_main(a4 = PM $02969a)
; ---------------------------------------------------------------------------
pmedit_main:
        movem.l d0-d7/a0-a6,-(sp)

        ; Cache screen logbase & set clean 16-colour editor palette
        move.w  #3,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,ui_logbase.l
        bsr.w   ed_set_palette

        ; Default to Custom Slot 1 (0): load LG_CST1.BIN if it exists, else clone England!
        clr.w   ED_SLOT.l
        clr.w   ED_DIRTY.l
        clr.w   ED_CUR_DIV.l
        clr.w   ED_SUR_PAGE.l
        moveq   #0,d0
        bsr.w   ed_load_custom_slot
        tst.w   d0
        bne.s   .hub_loop
        ; Slot 1 empty -> clone England (template 0) as friendly starting base!
        moveq   #0,d0
        bsr.w   ed_clone_builtin
        clr.w   ED_DIRTY.l

; ===========================================================================
; EDITOR HUB SCREEN
; ===========================================================================
.hub_loop:
        bsr.w   ed_draw_hub
.hub_ev:
        bsr.w   ed_wait_ev
        tst.w   d0
        beq.s   .hub_key
        ; Mouse click: d1 = x, d2 = y
        cmpi.w  #176,d2
        bge.s   .hub_bot
        ; 6 menu buttons: 2 columns x 3 rows (y=78..104, 108..134, 138..164)
        cmpi.w  #78,d2
        blt.s   .hub_ev
        cmpi.w  #166,d2
        bgt.s   .hub_ev
        move.w  d2,d3
        subi.w  #78,d3
        ext.l   d3
        divu.w  #30,d3                  ; row 0..2
        moveq   #0,d4                   ; col 0 (left) or 1 (right)
        cmpi.w  #160,d1
        blt.s   .hc_ok
        moveq   #1,d4
.hc_ok:
        add.w   d3,d3
        add.w   d4,d3                   ; index 0..5!
        bra.s   .hub_go

.hub_bot:
        cmpi.w  #160,d1
        blt.s   .hub_save
        bra.s   .hub_exit

.hub_key:
        ; Keys: 1..6 = subscreens, S = Save, Esc = Exit
        cmpi.b  #$1b,d1
        beq.s   .hub_exit
        cmpi.b  #'s',d1
        beq.s   .hub_save
        cmpi.b  #'S',d1
        beq.s   .hub_save
        subi.b  #'1',d1
        bmi.s   .hub_ev
        cmpi.b  #5,d1
        bgt.s   .hub_ev
        moveq   #0,d3
        move.b  d1,d3

.hub_go:
        cmpi.w  #0,d3
        beq.s   .go_1
        cmpi.w  #1,d3
        beq.s   .go_2
        cmpi.w  #2,d3
        beq.s   .go_3
        cmpi.w  #3,d3
        beq.s   .go_4
        cmpi.w  #4,d3
        beq.s   .go_5
        bsr.w   ed_scr_export_import
        bra.w   .hub_loop
.go_1:  bsr.w   ed_scr_identity
        bra.w   .hub_loop
.go_2:  bsr.w   ed_scr_league_curr
        bra.w   .hub_loop
.go_3:  bsr.w   ed_scr_clubs_kits
        bra.w   .hub_loop
.go_4:  bsr.w   ed_scr_surnames
        bra.w   .hub_loop
.go_5:  bsr.w   ed_scr_slots_clone
        bra.w   .hub_loop

.hub_save:
        bsr.w   ed_save_custom_slot
        bra.w   .hub_loop

.hub_exit:
        tst.w   ED_DIRTY.l
        beq.s   .hub_quit
        ; Warn unsaved changes: Y = Save & Exit, N = Discard, Esc = Cancel
        lea     ed_str_unsaved(pc),a0
        bsr.w   ed_confirm_bar
        cmpi.w  #1,d0                   ; 1 = Save & Exit
        bne.s   .he_chk
        bsr.w   ed_save_custom_slot
        bra.s   .hub_quit
.he_chk:
        tst.w   d0                      ; 0 = Cancel -> stay in hub
        beq.w   .hub_loop
.hub_quit:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; Draw Hub Screen
; ---------------------------------------------------------------------------
ed_draw_hub:
        bsr.w   ed_cls_frame
        lea     ed_str_hub_hdr(pc),a3
        moveq   #44,d0
        moveq   #10,d1
        moveq   #11,d2                  ; yellow
        jsr     l92_draw_str.l

        ; Info card y=24..70: Flag on left (x=18, y=34), Country + Stats on right
        moveq   #12,d0
        moveq   #24,d1
        move.w  #307,d2
        moveq   #70,d3
        moveq   #1,d4                   ; dark navy panel
        jsr     l92_fill_rect.l

        ; Draw live 40x24 flag at x=20, y=34
        lea     ED_FLAG_ST.l,a0
        moveq   #20,d0
        moveq   #34,d1
        moveq   #0,d2
        move.b  0(a0),d2                ; style
        moveq   #0,d3
        move.b  1(a0),d3                ; col1
        moveq   #0,d4
        move.b  2(a0),d4                ; col2
        moveq   #0,d5
        move.b  3(a0),d5                ; col3
        bsr.w   ed_draw_flag

        ; Slot header: "SLOT X: <COUNTRY>"
        lea     ed_str_slot_p(pc),a3
        moveq   #70,d0
        moveq   #29,d1
        moveq   #15,d2
        jsr     l92_draw_str.l
        move.w  ED_SLOT.l,d3
        addq.w  #1,d3
        moveq   #100,d0
        moveq   #29,d1
        moveq   #11,d2
        bsr.w   ed_draw_num
        lea     ED_COUNTRY.l,a3
        moveq   #114,d0
        moveq   #29,d1
        moveq   #4,d2                   ; white
        jsr     l92_draw_str.l

        ; Line 2: "<N> CLUBS  DIVS: <D>  <CUP>"
        bsr.w   ed_total_clubs          ; d3 = total clubs
        moveq   #70,d0
        moveq   #41,d1
        moveq   #11,d2
        bsr.w   ed_draw_num
        lea     ed_str_clb_d(pc),a3
        moveq   #88,d0
        moveq   #41,d1
        moveq   #15,d2
        jsr     l92_draw_str.l
        move.w  ED_NUM_DIVS.l,d3
        move.w  #170,d0
        moveq   #41,d1
        moveq   #11,d2
        bsr.w   ed_draw_num
        lea     ED_CUP.l,a3
        move.w  #190,d0
        moveq   #41,d1
        moveq   #4,d2
        jsr     l92_draw_str.l

        ; Line 3: Currency + Unsaved indicator
        lea     ed_str_cur_lbl(pc),a3
        moveq   #70,d0
        moveq   #54,d1
        moveq   #15,d2
        jsr     l92_draw_str.l
        lea     ED_CURR_SYM.l,a3
        moveq   #114,d0
        moveq   #54,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        lea     ed_str_x(pc),a3
        move.w  #138,d0
        moveq   #54,d1
        moveq   #15,d2
        jsr     l92_draw_str.l
        move.w  ED_CURR_MULT.l,d0
        add.w   d0,d0
        lea     ed_mult_tbl(pc),a0
        move.w  0(a0,d0.w),d3
        move.w  #146,d0
        moveq   #54,d1
        moveq   #11,d2
        bsr.w   ed_draw_num

        tst.w   ED_DIRTY.l
        beq.s   .hd_btns
        lea     ed_str_dirty(pc),a3
        move.w  #224,d0
        moveq   #54,d1
        moveq   #6,d2                   ; red warning
        jsr     l92_draw_str.l

.hd_btns:
        ; 6 menu buttons (2 cols x 3 rows)
        lea     ed_hub_btns(pc),a2
        moveq   #0,d5
.hb_lp:
        move.w  d5,d0
        andi.w  #1,d0
        mulu.w  #148,d0
        addi.w  #14,d0                  ; x1 = 14 or 162
        move.w  d5,d1
        lsr.w   #1,d1
        mulu.w  #30,d1
        addi.w  #78,d1                  ; y1 = 78, 108, 138
        move.w  d0,d2
        addi.w  #143,d2
        move.w  d1,d3
        addi.w  #24,d3
        moveq   #3,d4                   ; blue button
        bsr.w   ed_draw_btn
        movea.l a2,a3
        addq.w  #6,d0
        addi.w  #9,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
.hb_sk: tst.b   (a2)+
        bne.s   .hb_sk
        addq.w  #1,d5
        cmpi.w  #6,d5
        blt.s   .hb_lp

        ; Bottom bar: SAVE NOW (S) on left, EXIT (Esc) on right
        moveq   #14,d0
        move.w  #174,d1
        move.w  #156,d2
        move.w  #191,d3
        moveq   #8,d4                   ; green save button
        bsr.w   ed_draw_btn
        lea     ed_str_save_b(pc),a3
        moveq   #36,d0
        move.w  #180,d1
        moveq   #4,d2
        jsr     l92_draw_str.l

        move.w  #164,d0
        move.w  #174,d1
        move.w  #306,d2
        move.w  #191,d3
        moveq   #6,d4                   ; red exit button
        bsr.w   ed_draw_btn
        lea     ed_str_exit_b(pc),a3
        move.w  #198,d0
        move.w  #180,d1
        moveq   #4,d2
        jsr     l92_draw_str.l
        rts

; ===========================================================================
; SUB-SCREEN 1: NATION IDENTITY & FLAG DESIGNER
; ===========================================================================
ed_scr_identity:
.id_lp:
        bsr.w   ed_cls_frame
        lea     ed_str_s1_hdr(pc),a3
        moveq   #56,d0
        moveq   #10,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        ; 6 text fields: Country, Cup, Div 1..4 (y=26 + i*16)
        lea     ed_s1_lbls(pc),a2
        moveq   #0,d5
.id_fl:
        move.w  d5,d1
        mulu.w  #16,d1
        addi.w  #26,d1
        movea.l a2,a3
        moveq   #16,d0
        moveq   #15,d2
        jsr     l92_draw_str.l
        ; Value box x=116..244
        moveq   #116,d0
        subq.w  #2,d1
        move.w  #244,d2
        move.w  d1,d3
        addi.w  #11,d3
        moveq   #1,d4
        jsr     l92_fill_rect.l
        addq.w  #2,d1
        bsr.w   ed_get_s1_ptr           ; a3 = field ptr
        moveq   #120,d0
        moveq   #4,d2
        jsr     l92_draw_str.l
.id_sk: tst.b   (a2)+
        bne.s   .id_sk
        addq.w  #1,d5
        cmpi.w  #6,d5
        blt.s   .id_fl

        ; Flag preview on right (x=256, y=38)
        lea     ED_FLAG_ST.l,a0
        move.w  #256,d0
        moveq   #38,d1
        moveq   #0,d2
        move.b  0(a0),d2
        moveq   #0,d3
        move.b  1(a0),d3
        moveq   #0,d4
        move.b  2(a0),d4
        moveq   #0,d5
        move.b  3(a0),d5
        bsr.w   ed_draw_flag

        ; Flag controls y=126..164: Style, Col 1, Col 2, Col 3 (click to cycle!)
        lea     ed_str_fl_ctl(pc),a3
        moveq   #16,d0
        move.w  #126,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        ; Style button (x=16..154, y=138..154)
        moveq   #16,d0
        move.w  #138,d1
        move.w  #154,d2
        move.w  #154,d3
        moveq   #3,d4
        bsr.w   ed_draw_btn
        moveq   #0,d0
        move.b  ED_FLAG_ST.l,d0
        mulu.w  #14,d0
        lea     ed_flag_names(pc),a3
        adda.w  d0,a3
        moveq   #22,d0
        move.w  #143,d1
        moveq   #4,d2
        jsr     l92_draw_str.l

        ; Colour 1, 2, 3 swatch buttons (x=164, 212, 260, y=138..154)
        moveq   #0,d5
.fc_lp:
        move.w  d5,d0
        mulu.w  #48,d0
        addi.w  #164,d0
        move.w  #138,d1
        move.w  d0,d2
        addi.w  #42,d2
        move.w  #154,d3
        lea     ED_FLAG_ST+1.l,a0
        moveq   #0,d4
        move.b  0(a0,d5.w),d4
        bsr.w   ed_draw_btn
        addq.w  #1,d5
        cmpi.w  #3,d5
        blt.s   .fc_lp

        bsr.w   ed_draw_back_bar

        bsr.w   ed_wait_ev
        tst.w   d0
        beq.w   .id_key
        cmpi.w  #172,d2
        bge.w   .id_ret
        ; Clicked text field? (y=24..118)
        cmpi.w  #120,d2
        bge.s   .id_fclk
        cmpi.w  #24,d2
        blt.w   .id_lp
        subi.w  #24,d2
        ext.l   d2
        divu.w  #16,d2
        cmpi.w  #6,d2
        bge.w   .id_lp
        move.w  d2,d5
        bsr.w   ed_get_s1_ptr           ; a3 = field ptr, d0 = max len
        movea.l a3,a0
        move.w  d5,d2
        mulu.w  #16,d2
        addi.w  #26,d2
        moveq   #120,d1
        bsr.w   ed_edit_str
        move.w  #1,ED_DIRTY.l
        bra.w   .id_lp

.id_fclk:
        ; Clicked flag style or colour swatch? (y=136..158)
        cmpi.w  #136,d2
        blt.w   .id_lp
        cmpi.w  #158,d2
        bgt.w   .id_lp
        move.w  #1,ED_DIRTY.l
        cmpi.w  #160,d1
        bge.s   .id_csw
        ; Cycle flag style 0..5
        move.b  ED_FLAG_ST.l,d0
        addq.b  #1,d0
        cmpi.b  #6,d0
        blt.s   .ifs
        moveq   #0,d0
.ifs:   move.b  d0,ED_FLAG_ST.l
        bra.w   .id_lp
.id_csw:
        subi.w  #164,d1
        blt.w   .id_lp
        ext.l   d1
        divu.w  #48,d1
        cmpi.w  #3,d1
        bge.w   .id_lp
        lea     ED_FLAG_ST+1.l,a0
        move.b  0(a0,d1.w),d0
        addq.b  #1,d0
        andi.b  #15,d0
        move.b  d0,0(a0,d1.w)
        bra.w   .id_lp

.id_key:
        cmpi.b  #$1b,d1
        beq.s   .id_ret
        bra.w   .id_lp
.id_ret:
        rts

; Helper: d5 = 0..5 -> a3 = field ptr, d0.w = max_len
ed_get_s1_ptr:
        cmpi.w  #0,d5
        bne.s   .g1
        lea     ED_COUNTRY.l,a3
        moveq   #14,d0
        rts
.g1:    cmpi.w  #1,d5
        bne.s   .g2
        lea     ED_CUP.l,a3
        moveq   #14,d0
        rts
.g2:    move.w  d5,d0
        subq.w  #2,d0
        mulu.w  #12,d0
        lea     ED_DIV_LBL.l,a3
        adda.w  d0,a3
        moveq   #11,d0
        rts

; ===========================================================================
; SUB-SCREEN 2: LEAGUE STRUCTURE & CURRENCY
; ===========================================================================
ed_scr_league_curr:
.lc_lp:
        bsr.w   ed_cls_frame
        lea     ed_str_s2_hdr(pc),a3
        moveq   #48,d0
        moveq   #10,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        ; Row 0 (y=28): Divisions (3 or 4)
        lea     ed_str_ndiv(pc),a3
        moveq   #16,d0
        moveq   #28,d1
        moveq   #15,d2
        jsr     l92_draw_str.l
        move.w  ED_NUM_DIVS.l,d3
        move.w  #156,d0
        moveq   #28,d1
        moveq   #11,d2
        bsr.w   ed_draw_num
        bsr.w   ed_draw_toggle_btn      ; at x=204..294, y=26..36

        ; Rows 1..4 (y=44, 60, 76, 92): Div 1..4 Club Counts (-2 / +2)
        moveq   #0,d5
.lc_dv:
        move.w  d5,d1
        mulu.w  #16,d1
        addi.w  #44,d1
        lea     ed_str_dsize(pc),a3
        moveq   #16,d0
        moveq   #15,d2
        jsr     l92_draw_str.l
        move.w  d5,d3
        addq.w  #1,d3
        moveq   #40,d0
        bsr.w   ed_draw_num
        move.w  d5,d0
        add.w   d0,d0
        lea     ED_DIV_SIZES.l,a0
        move.w  0(a0,d0.w),d3
        move.w  #156,d0
        moveq   #11,d2
        bsr.w   ed_draw_num
        bsr.w   ed_draw_pm_btns         ; [-] at x=204..244, [+] at x=250..294
        addq.w  #1,d5
        cmpi.w  #4,d5
        blt.s   .lc_dv

        ; Row 5 (y=108): Promo/Releg Mode
        lea     ed_str_promo(pc),a3
        moveq   #16,d0
        moveq   #108,d1
        moveq   #15,d2
        jsr     l92_draw_str.l
        move.w  ED_PROMO.l,d0
        mulu.w  #14,d0
        lea     ed_promo_names(pc),a3
        adda.w  d0,a3
        move.w  #120,d0
        moveq   #108,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        bsr.w   ed_draw_toggle_btn

        ; Row 6 (y=124): Transfer Deadline Week (-1 / +1)
        lea     ed_str_xwk(pc),a3
        moveq   #16,d0
        moveq   #124,d1
        moveq   #15,d2
        jsr     l92_draw_str.l
        move.w  ED_XFER_WK.l,d3
        move.w  #156,d0
        moveq   #124,d1
        moveq   #11,d2
        bsr.w   ed_draw_num
        bsr.w   ed_draw_pm_btns

        ; Row 7 (y=140): Currency Symbol (click to edit)
        lea     ed_str_csym(pc),a3
        moveq   #16,d0
        move.w  #140,d1
        moveq   #15,d2
        jsr     l92_draw_str.l
        lea     ED_CURR_SYM.l,a3
        move.w  #156,d0
        move.w  #140,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        bsr.w   ed_draw_toggle_btn

        ; Row 8 (y=156): Currency Multiplier (- / +)
        lea     ed_str_cmul(pc),a3
        moveq   #16,d0
        move.w  #156,d1
        moveq   #15,d2
        jsr     l92_draw_str.l
        move.w  ED_CURR_MULT.l,d0
        add.w   d0,d0
        lea     ed_mult_tbl(pc),a0
        move.w  0(a0,d0.w),d3
        move.w  #156,d0
        move.w  #156,d1
        moveq   #11,d2
        bsr.w   ed_draw_num
        bsr.w   ed_draw_pm_btns

        bsr.w   ed_draw_back_bar

        bsr.w   ed_wait_ev
        tst.w   d0
        beq.w   .lc_key
        cmpi.w  #172,d2
        bge.w   .lc_ret
        cmpi.w  #24,d2
        blt.w   .lc_lp
        subi.w  #24,d2
        ext.l   d2
        divu.w  #16,d2                  ; row 0..8
        cmpi.w  #9,d2
        bge.w   .lc_lp
        move.w  #1,ED_DIRTY.l

        ; Dispatch row 0..8
        tst.w   d2
        beq.s   .lc_r0
        cmpi.w  #5,d2
        blt.s   .lc_rdv
        beq.w   .lc_r5
        cmpi.w  #6,d2
        beq.w   .lc_r6
        cmpi.w  #7,d2
        beq.w   .lc_r7
        ; Row 8: Multiplier (- / +)
        move.w  ED_CURR_MULT.l,d0
        cmpi.w  #248,d1
        blt.s   .lm_d
        cmpi.w  #9,d0
        bge.w   .lc_lp
        addq.w  #1,d0
        bra.s   .lm_s
.lm_d:  tst.w   d0
        ble.w   .lc_lp
        subq.w  #1,d0
.lm_s:  move.w  d0,ED_CURR_MULT.l
        bra.w   .lc_lp

.lc_r0: ; Toggle 3 <-> 4 divisions
        move.w  ED_NUM_DIVS.l,d0
        cmpi.w  #4,d0
        beq.s   .r0_3
        move.w  #4,ED_NUM_DIVS.l
        tst.w   ED_DIV_SIZES+6.l
        bne.w   .lc_lp
        move.w  #18,ED_DIV_SIZES+6.l
        bra.w   .lc_lp
.r0_3:  move.w  #3,ED_NUM_DIVS.l
        clr.w   ED_DIV_SIZES+6.l
        bra.w   .lc_lp

.lc_rdv: ; Rows 1..4: Div 1..4 club counts (-2 / +2, clamped 10..24 and sum <= 92)
        subq.w  #1,d2
        add.w   d2,d2
        lea     ED_DIV_SIZES.l,a0
        move.w  0(a0,d2.w),d0
        cmpi.w  #248,d1
        blt.s   .dv_m
        ; +2 (check <= 24 and total + 2 <= 92)
        cmpi.w  #24,d0
        bge.w   .lc_lp
        bsr.w   ed_total_clubs
        cmpi.w  #90,d3
        bgt.w   .lc_lp
        addq.w  #2,d0
        move.w  d0,0(a0,d2.w)
        bra.w   .lc_lp
.dv_m:  cmpi.w  #10,d0
        ble.w   .lc_lp
        subq.w  #2,d0
        move.w  d0,0(a0,d2.w)
        bra.w   .lc_lp

.lc_r5: ; Promo mode 0..2
        move.w  ED_PROMO.l,d0
        addq.w  #1,d0
        cmpi.w  #3,d0
        blt.s   .r5_s
        moveq   #0,d0
.r5_s:  move.w  d0,ED_PROMO.l
        bra.w   .lc_lp

.lc_r6: ; Transfer deadline week 10..36
        move.w  ED_XFER_WK.l,d0
        cmpi.w  #248,d1
        blt.s   .r6_m
        cmpi.w  #36,d0
        bge.w   .lc_lp
        addq.w  #1,d0
        bra.s   .r6_s
.r6_m:  cmpi.w  #10,d0
        ble.w   .lc_lp
        subq.w  #1,d0
.r6_s:  move.w  d0,ED_XFER_WK.l
        bra.w   .lc_lp

.lc_r7: ; Edit Currency Symbol inline (max 3 chars)
        lea     ED_CURR_SYM.l,a0
        moveq   #3,d0
        move.w  #156,d1
        move.w  #140,d2
        bsr.w   ed_edit_str
        bra.w   .lc_lp

.lc_key:
        cmpi.b  #$1b,d1
        beq.s   .lc_ret
        bra.w   .lc_lp
.lc_ret:
        rts

; Small UI button helpers for Sub-Screen 2 (d1 = text y)
ed_draw_toggle_btn:
        movem.l d0-d4/a3,-(sp)
        move.w  #204,d0
        subq.w  #2,d1
        move.w  #294,d2
        move.w  d1,d3
        addi.w  #10,d3
        moveq   #3,d4
        bsr.w   ed_draw_btn
        lea     ed_str_chg(pc),a3
        move.w  #224,d0
        addq.w  #2,d1
        moveq   #4,d2
        jsr     l92_draw_str.l
        movem.l (sp)+,d0-d4/a3
        rts

ed_draw_pm_btns:
        movem.l d0-d4/a3,-(sp)
        move.w  #204,d0
        subq.w  #2,d1
        move.w  #244,d2
        move.w  d1,d3
        addi.w  #10,d3
        moveq   #3,d4
        bsr.w   ed_draw_btn
        lea     ed_str_minus(pc),a3
        move.w  #221,d0
        addq.w  #2,d1
        moveq   #4,d2
        jsr     l92_draw_str.l

        move.w  #250,d0
        subq.w  #2,d1
        move.w  #294,d2
        move.w  d1,d3
        addi.w  #10,d3
        moveq   #3,d4
        bsr.w   ed_draw_btn
        lea     ed_str_plus(pc),a3
        move.w  #269,d0
        addq.w  #2,d1
        moveq   #4,d2
        jsr     l92_draw_str.l
        movem.l (sp)+,d0-d4/a3
        rts

; ===========================================================================
; SUB-SCREEN 3: CLUBS & HOME/AWAY KITS (Single-Screen 2-Column Division View)
; ===========================================================================
ed_scr_clubs_kits:
.ck_lp:
        bsr.w   ed_cls_frame
        lea     ed_str_s3_hdr(pc),a3
        moveq   #32,d0
        moveq   #8,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        ; Division tabs (y=20..30): Div 1..ED_NUM_DIVS
        moveq   #0,d5
.ck_tb:
        cmp.w   ED_NUM_DIVS.l,d5
        bge.s   .ck_rows
        move.w  d5,d0
        mulu.w  #74,d0
        addi.w  #14,d0
        moveq   #20,d1
        move.w  d0,d2
        addi.w  #70,d2
        moveq   #30,d3
        moveq   #3,d4
        cmp.w   ED_CUR_DIV.l,d5
        bne.s   .tb_c
        moveq   #8,d4                   ; active green tab
.tb_c:  bsr.w   ed_draw_btn
        move.w  d5,d1
        mulu.w  #12,d1
        lea     ED_DIV_LBL.l,a3
        adda.w  d1,a3
        addq.w  #4,d0
        moveq   #22,d1
        moveq   #4,d2
        jsr     l92_draw_str.l
        addq.w  #1,d5
        bra.s   .ck_tb

.ck_rows:
        ; Compute base club index (d6) and count (d7) for ED_CUR_DIV
        bsr.w   ed_div_range            ; d6 = start_idx, d7 = count (10..24)
        ; Draw 2 columns of up to 12 clubs (y=36 + row*11)
        moveq   #0,d5                   ; i = 0..d7-1
.ck_rl:
        cmp.w   d7,d5
        bge.s   .ck_ft
        move.w  d5,d0
        moveq   #14,d1                  ; left col X
        cmpi.w  #12,d0
        blt.s   .ck_xy
        subi.w  #12,d0
        move.w  #164,d1                 ; right col X
.ck_xy:
        mulu.w  #11,d0
        addi.w  #36,d0                  ; screen Y
        exg     d0,d1                   ; d0 = X, d1 = Y

        ; Club name (up to 16 chars)
        move.w  d6,d3
        add.w   d5,d3
        mulu.w  #20,d3
        lea     ED_CLUBS.l,a3
        adda.w  d3,a3
        moveq   #4,d2
        jsr     l92_draw_str.l

        ; [K] kit button at X+124..X+142
        movem.l d0-d4,-(sp)
        addi.w  #124,d0
        subq.w  #1,d1
        move.w  d0,d2
        addi.w  #18,d2
        move.w  d1,d3
        addq.w  #8,d3
        moveq   #3,d4
        jsr     l92_fill_rect.l
        lea     ed_str_k(pc),a3
        addq.w  #6,d0
        addq.w  #1,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        movem.l (sp)+,d0-d4

        addq.w  #1,d5
        bra.s   .ck_rl

.ck_ft:
        bsr.w   ed_draw_back_bar
        bsr.w   ed_wait_ev
        tst.w   d0
        beq.w   .ck_key
        cmpi.w  #172,d2
        bge.w   .ck_ret
        ; Clicked division tab? (y=18..32)
        cmpi.w  #33,d2
        bge.s   .ck_rclk
        cmpi.w  #18,d2
        blt.w   .ck_lp
        subi.w  #14,d1
        blt.w   .ck_lp
        ext.l   d1
        divu.w  #74,d1
        cmp.w   ED_NUM_DIVS.l,d1
        bge.w   .ck_lp
        move.w  d1,ED_CUR_DIV.l
        bra.w   .ck_lp

.ck_rclk:
        ; Clicked a club row (y=35..168)
        subi.w  #35,d2
        blt.w   .ck_lp
        ext.l   d2
        divu.w  #11,d2                  ; row 0..11
        cmpi.w  #12,d2
        bge.w   .ck_lp
        moveq   #0,d4                   ; col 0 or 1
        move.w  d1,d3                   ; save mouse X
        cmpi.w  #160,d1
        blt.s   .cr_c0
        moveq   #12,d4
        subi.w  #150,d3                 ; local X in col 1
.cr_c0:
        add.w   d2,d4                   ; local club idx 0..23
        bsr.w   ed_div_range            ; d6 = start_idx, d7 = count
        cmp.w   d7,d4
        bge.w   .ck_lp
        add.w   d6,d4                   ; global club idx 0..91!
        move.w  #1,ED_DIRTY.l

        ; Clicked [K] kit button (local X >= 134)?
        cmpi.w  #134,d3
        bge.s   .cr_kit
        ; Inline rename club d4!
        move.w  d4,d0
        mulu.w  #20,d0
        lea     ED_CLUBS.l,a0
        adda.w  d0,a0
        moveq   #15,d0
        moveq   #14,d1
        cmpi.w  #160,d1                 ; restore col X from mouse X
        move.w  d2,d2                   ; row 0..11
        mulu.w  #11,d2
        addi.w  #36,d2
        ; Put edit X = 14 (left) or 164 (right)
        move.w  -$3a2e(a4),d1
        cmpi.w  #160,d1
        blt.s   .cr_lx
        move.w  #164,d1
        bra.s   .cr_ed
.cr_lx: moveq   #14,d1
.cr_ed: bsr.w   ed_edit_str
        bra.w   .ck_lp

.cr_kit:
        move.w  d4,d0                   ; club idx 0..91
        bsr.w   ed_edit_club_kits
        bra.w   .ck_lp

.ck_key:
        cmpi.b  #$1b,d1
        beq.s   .ck_ret
        subi.b  #'1',d1
        bmi.w   .ck_lp
        ext.w   d1
        cmp.w   ED_NUM_DIVS.l,d1
        bge.w   .ck_lp
        move.w  d1,ED_CUR_DIV.l
        bra.w   .ck_lp
.ck_ret:
        rts

; ---------------------------------------------------------------------------
; Built-in Home + Away Kit Editor for Club d0.w (0..91)
; ---------------------------------------------------------------------------
ed_edit_club_kits:
        movem.l d0-d7/a0-a3,-(sp)
        move.w  d0,d6                   ; club idx
        moveq   #0,d7                   ; 0 = Home (1st), 1 = Away (2nd)
.ek_lp:
        bsr.w   ed_cls_frame
        ; Header: "<CLUB> - HOME KIT" / "AWAY KIT"
        move.w  d6,d0
        mulu.w  #20,d0
        lea     ED_CLUBS.l,a3
        adda.w  d0,a3
        moveq   #18,d0
        moveq   #12,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        lea     ed_str_home_k(pc),a3
        tst.w   d7
        beq.s   .ek_h
        lea     ed_str_away_k(pc),a3
.ek_h:  move.w  #190,d0
        moveq   #12,d1
        moveq   #4,d2
        jsr     l92_draw_str.l

        ; Read current packed kit word -> d3=style(0..5), d4=col1(0..19), d5=col2(0..19)
        move.w  d6,d0
        add.w   d0,d0
        lea     ED_KITS1.l,a0
        tst.w   d7
        beq.s   .ek_rd
        lea     ED_KITS2.l,a0
.ek_rd: move.w  0(a0,d0.w),d2
        move.w  d2,d5
        andi.w  #31,d5                  ; col2
        lsr.w   #5,d2
        move.w  d2,d4
        andi.w  #31,d4                  ; col1
        lsr.w   #5,d2
        move.w  d2,d3
        andi.w  #7,d3                   ; style

        ; Draw simple jersey preview box (x=30..94, y=42..118)
        movem.l d3-d6,-(sp)
        moveq   #30,d0
        moveq   #42,d1
        moveq   #94,d2
        moveq   #118,d3
        moveq   #8,d4                   ; green pitch bg
        jsr     l92_fill_rect.l
        movem.l (sp),d3-d6
        ; Map KO2 col1/col2 (0..19) -> editor palette col (0..15)
        lea     ed_ko2_pal_map(pc),a1
        moveq   #0,d0
        move.b  0(a1,d4.w),d4           ; shirt pal col
        move.b  0(a1,d5.w),d5           ; trim/shorts pal col
        ; Shirt body (x=44..80, y=50..86) + sleeves (x=36..88, y=50..66)
        ; Style: 0=plain, 1=vertical stripes, 2=chest band, 3=contrasting sleeves
        move.w  d3,d6                   ; d6 = kit style (0..3)
        move.w  d4,-(sp)                ; save pal col1
        move.w  d5,-(sp)                ; save pal col2
        ; Sleeves (col2 if style==3, else col1)
        moveq   #36,d0
        moveq   #50,d1
        moveq   #88,d2
        moveq   #66,d3
        cmpi.w  #3,d6
        bne.s   .ek_sl1
        move.w  (sp),d4                 ; col2 sleeves
.ek_sl1:
        jsr     l92_fill_rect.l
        ; Main torso (col1)
        move.w  2(sp),d4                ; col1
        moveq   #44,d0
        moveq   #50,d1
        moveq   #80,d2
        moveq   #86,d3
        jsr     l92_fill_rect.l
        ; Style 1: 3 vertical stripes in col2
        cmpi.w  #1,d6
        bne.s   .ek_st2
        moveq   #48,d0
        moveq   #50,d1
        moveq   #52,d2
        moveq   #86,d3
        move.w  (sp),d4
        jsr     l92_fill_rect.l
        moveq   #59,d0
        moveq   #50,d1
        moveq   #65,d2
        moveq   #86,d3
        move.w  (sp),d4
        jsr     l92_fill_rect.l
        moveq   #72,d0
        moveq   #50,d1
        moveq   #76,d2
        moveq   #86,d3
        move.w  (sp),d4
        jsr     l92_fill_rect.l
        bra.s   .ek_shrt
.ek_st2:
        ; Style 2: horizontal chest band in col2
        cmpi.w  #2,d6
        bne.s   .ek_shrt
        moveq   #44,d0
        moveq   #62,d1
        moveq   #80,d2
        moveq   #73,d3
        move.w  (sp),d4
        jsr     l92_fill_rect.l
.ek_shrt:
        ; Shorts in col2
        moveq   #48,d0
        moveq   #90,d1
        moveq   #76,d2
        moveq   #110,d3
        move.w  (sp),d4
        jsr     l92_fill_rect.l
        addq.l  #4,sp                   ; drop saved pal col1/col2
        movem.l (sp)+,d3-d6

        ; Right side controls (y=46, 74, 102): Style, Shirt Col, Trim Col
        lea     ed_str_ksty(pc),a3
        moveq   #114,d0
        moveq   #46,d1
        moveq   #15,d2
        jsr     l92_draw_str.l
        move.w  d3,d0
        mulu.w  #10,d0
        lea     ed_ksty_names(pc),a3
        adda.w  d0,a3
        move.w  #196,d0
        moveq   #46,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        lea     ed_str_kc1(pc),a3
        moveq   #114,d0
        moveq   #74,d1
        moveq   #15,d2
        jsr     l92_draw_str.l
        move.w  d4,d3
        move.w  #196,d0
        moveq   #74,d1
        moveq   #11,d2
        bsr.w   ed_draw_num

        lea     ed_str_kc2(pc),a3
        moveq   #114,d0
        moveq   #102,d1
        moveq   #15,d2
        jsr     l92_draw_str.l
        move.w  d5,d3
        move.w  #196,d0
        moveq   #102,d1
        moveq   #11,d2
        bsr.w   ed_draw_num

        ; Toggle Home/Away button (x=114..294, y=132..148)
        moveq   #114,d0
        move.w  #132,d1
        move.w  #294,d2
        move.w  #148,d3
        moveq   #3,d4
        bsr.w   ed_draw_btn
        lea     ed_str_sw_ha(pc),a3
        move.w  #128,d0
        move.w  #137,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        bsr.w   ed_draw_back_bar

        bsr.w   ed_wait_ev
        tst.w   d0
        beq.w   .ek_key
        cmpi.w  #172,d2
        bge.w   .ek_ret
        cmpi.w  #130,d2
        blt.s   .ek_mod
        eori.w  #1,d7                   ; toggle Home <-> Away!
        bra.w   .ek_lp

.ek_mod:
        ; Re-read kit word -> d3=style, d4=col1, d5=col2
        move.w  d6,d0
        add.w   d0,d0
        lea     ED_KITS1.l,a0
        tst.w   d7
        beq.s   .em_r
        lea     ED_KITS2.l,a0
.em_r:  move.w  0(a0,d0.w),d1
        move.w  d1,d5
        andi.w  #31,d5
        lsr.w   #5,d1
        move.w  d1,d4
        andi.w  #31,d4
        lsr.w   #5,d1
        move.w  d1,d3
        andi.w  #7,d3

        cmpi.w  #64,d2
        blt.s   .em_st
        cmpi.w  #92,d2
        blt.s   .em_c1
        addq.w  #1,d5
        cmpi.w  #20,d5
        blt.s   .em_wr
        moveq   #0,d5
        bra.s   .em_wr
.em_st: addq.w  #1,d3
        cmpi.w  #6,d3
        blt.s   .em_wr
        moveq   #0,d3
        bra.s   .em_wr
.em_c1: addq.w  #1,d4
        cmpi.w  #20,d4
        blt.s   .em_wr
        moveq   #0,d4
.em_wr:
        ; Pack $8000 | (d3<<10) | (d4<<5) | d5
        lsl.w   #5,d3
        or.w    d4,d3
        lsl.w   #5,d3
        or.w    d5,d3
        ori.w   #$8000,d3
        move.w  d3,0(a0,d0.w)
        bra.w   .ek_lp

.ek_key:
        cmpi.b  #$1b,d1
        beq.s   .ek_ret
        cmpi.b  #' ',d1
        beq.s   .ek_ret
        bra.w   .ek_lp
.ek_ret:
        movem.l (sp)+,d0-d7/a0-a3
        rts

; ===========================================================================
; SUB-SCREEN 4: SURNAME POOL EDITOR (183 Surnames, 10 Pages)
; ===========================================================================
ed_scr_surnames:
.su_lp:
        bsr.w   ed_cls_frame
        lea     ed_str_s4_hdr(pc),a3
        moveq   #18,d0
        moveq   #10,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        move.w  ED_SUR_PAGE.l,d3
        addq.w  #1,d3
        move.w  #224,d0
        moveq   #10,d1
        moveq   #4,d2
        bsr.w   ed_draw_num

        ; Draw 20 surnames (2 cols x 10 rows, y=28 + row*12)
        move.w  ED_SUR_PAGE.l,d6
        mulu.w  #20,d6                  ; start idx
        moveq   #0,d5                   ; local 0..19
.su_rl:
        move.w  d6,d3
        add.w   d5,d3
        cmpi.w  #183,d3
        bge.s   .su_bt
        move.w  d5,d1
        moveq   #18,d0
        cmpi.w  #10,d1
        blt.s   .su_xy
        subi.w  #10,d1
        move.w  #166,d0
.su_xy:
        mulu.w  #12,d1
        addi.w  #28,d1
        lsl.w   #4,d3                   ; * 16 bytes
        lea     ED_SURNAMES.l,a3
        adda.w  d3,a3
        moveq   #4,d2
        jsr     l92_draw_str.l
        addq.w  #1,d5
        cmpi.w  #20,d5
        blt.s   .su_rl

.su_bt:
        ; Nav bar y=152..166: PREV | NEXT | SEED ENG | BACK
        moveq   #14,d0
        move.w  #152,d1
        moveq   #84,d2
        move.w  #166,d3
        moveq   #3,d4
        bsr.w   ed_draw_btn
        lea     ed_str_prev(pc),a3
        moveq   #30,d0
        move.w  #156,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        moveq   #92,d0
        move.w  #152,d1
        move.w  #162,d2
        move.w  #166,d3
        moveq   #3,d4
        bsr.w   ed_draw_btn
        lea     ed_str_next(pc),a3
        moveq   #108,d0
        move.w  #156,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        move.w  #170,d0
        move.w  #152,d1
        move.w  #306,d2
        move.w  #166,d3
        moveq   #8,d4
        bsr.w   ed_draw_btn
        lea     ed_str_seed(pc),a3
        move.w  #180,d0
        move.w  #156,d1
        moveq   #4,d2
        jsr     l92_draw_str.l

        bsr.w   ed_draw_back_bar

        bsr.w   ed_wait_ev
        tst.w   d0
        beq.w   .su_key
        cmpi.w  #172,d2
        bge.w   .su_ret
        cmpi.w  #150,d2
        blt.s   .su_rclk
        ; Nav bar click
        cmpi.w  #88,d1
        blt.s   .su_prv
        cmpi.w  #166,d1
        blt.s   .su_nxt
        ; Cycle seed country (0..3) and reload surnames!
        move.w  ed_seed_idx(pc),d0
        addq.w  #1,d0
        andi.w  #3,d0
        move.w  d0,ed_seed_idx
        bsr.w   ed_seed_surnames
        move.w  #1,ED_DIRTY.l
        bra.w   .su_lp
.su_prv:
        tst.w   ED_SUR_PAGE.l
        beq.w   .su_lp
        subq.w  #1,ED_SUR_PAGE.l
        bra.w   .su_lp
.su_nxt:
        cmpi.w  #9,ED_SUR_PAGE.l
        bge.w   .su_lp
        addq.w  #1,ED_SUR_PAGE.l
        bra.w   .su_lp

.su_rclk:
        subi.w  #26,d2
        blt.w   .su_lp
        ext.l   d2
        divu.w  #12,d2                  ; row 0..9
        cmpi.w  #10,d2
        bge.w   .su_lp
        moveq   #0,d4
        moveq   #18,d3
        cmpi.w  #160,d1
        blt.s   .sr_c0
        moveq   #10,d4
        move.w  #166,d3
.sr_c0: add.w   d2,d4
        move.w  ED_SUR_PAGE.l,d0
        mulu.w  #20,d0
        add.w   d4,d0
        cmpi.w  #183,d0
        bge.w   .su_lp
        lsl.w   #4,d0
        lea     ED_SURNAMES.l,a0
        adda.w  d0,a0
        moveq   #14,d0
        move.w  d3,d1
        mulu.w  #12,d2
        addi.w  #28,d2
        bsr.w   ed_edit_str
        move.w  #1,ED_DIRTY.l
        bra.w   .su_lp

.su_key:
        cmpi.b  #$1b,d1
        beq.s   .su_ret
        bra.w   .su_lp
.su_ret:
        rts

ed_seed_idx:    dc.w    0

; ===========================================================================
; SUB-SCREEN 5: SLOTS (1-4) & CLONE FROM BUILT-IN COUNTRY
; ===========================================================================
ed_scr_slots_clone:
.sc_lp:
        bsr.w   ed_cls_frame
        lea     ed_str_s5_hdr(pc),a3
        moveq   #48,d0
        moveq   #10,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        ; 4 Custom Slot buttons (y=28, 48, 68, 88)
        moveq   #0,d5
.sc_sl:
        move.w  d5,d1
        mulu.w  #20,d1
        addi.w  #28,d1
        moveq   #18,d0
        move.w  #301,d2
        move.w  d1,d3
        addi.w  #16,d3
        moveq   #3,d4
        cmp.w   ED_SLOT.l,d5
        bne.s   .sl_c
        moveq   #8,d4                   ; active slot green
.sl_c:  bsr.w   ed_draw_btn
        lea     ed_str_slot_p(pc),a3
        moveq   #26,d0
        addq.w  #5,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        move.w  d5,d3
        addq.w  #1,d3
        moveq   #58,d0
        bsr.w   ed_draw_num
        ; Probe slot d5 name from disk (or show active ED_COUNTRY if active slot)
        cmp.w   ED_SLOT.l,d5
        bne.s   .sl_pr
        lea     ED_COUNTRY.l,a3
        bra.s   .sl_nm
.sl_pr: move.w  d5,d0
        bsr.w   ed_probe_slot_name      ; a3 = name or "(EMPTY)"
.sl_nm: moveq   #76,d0
        moveq   #4,d2
        jsr     l92_draw_str.l
        addq.w  #1,d5
        cmpi.w  #4,d5
        blt.s   .sc_sl

        ; Clone template buttons (y=118..162): 2x2 ENG / SCO / ITA / ESP
        lea     ed_str_clone_h(pc),a3
        moveq   #18,d0
        moveq   #114,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        lea     ed_tpl_names(pc),a2
        moveq   #0,d5
.sc_tp:
        move.w  d5,d0
        andi.w  #1,d0
        mulu.w  #144,d0
        addi.w  #18,d0
        move.w  d5,d1
        lsr.w   #1,d1
        mulu.w  #20,d1
        addi.w  #126,d1
        move.w  d0,d2
        addi.w  #138,d2
        move.w  d1,d3
        addi.w  #16,d3
        moveq   #3,d4
        bsr.w   ed_draw_btn
        movea.l a2,a3
        addq.w  #8,d0
        addq.w  #5,d1
        moveq   #4,d2
        jsr     l92_draw_str.l
.tp_sk: tst.b   (a2)+
        bne.s   .tp_sk
        addq.w  #1,d5
        cmpi.w  #4,d5
        blt.s   .sc_tp

        bsr.w   ed_draw_back_bar

        bsr.w   ed_wait_ev
        tst.w   d0
        beq.s   .sc_key
        cmpi.w  #172,d2
        bge.w   .sc_ret
        cmpi.w  #112,d2
        blt.s   .sc_sclk
        ; Clicked Clone button (y=124..166)
        cmpi.w  #124,d2
        blt.w   .sc_lp
        subi.w  #124,d2
        ext.l   d2
        divu.w  #20,d2
        cmpi.w  #2,d2
        bge.w   .sc_lp
        add.w   d2,d2
        cmpi.w  #160,d1
        blt.s   .tc_0
        addq.w  #1,d2
.tc_0:  move.w  d2,d0
        bsr.w   ed_clone_builtin
        move.w  #1,ED_DIRTY.l
        bra.w   .sc_lp

.sc_sclk:
        cmpi.w  #26,d2
        blt.w   .sc_lp
        subi.w  #26,d2
        ext.l   d2
        divu.w  #20,d2
        cmpi.w  #4,d2
        bge.w   .sc_lp
        move.w  d2,ED_SLOT.l
        move.w  d2,d0
        bsr.w   ed_load_custom_slot
        tst.w   d0
        bne.s   .ss_ok
        moveq   #0,d0
        bsr.w   ed_clone_builtin
.ss_ok: clr.w   ED_DIRTY.l
        bra.w   .sc_lp

.sc_key:
        cmpi.b  #$1b,d1
        beq.s   .sc_ret
        bra.w   .sc_lp
.sc_ret:
        rts

; ===========================================================================
; SUB-SCREEN 6: EXPORT / IMPORT SHAREABLE .PMN NATION PACKS (A: / B: / CUSTOM\)
; ===========================================================================
ed_scr_export_import:
.ei_lp:
        bsr.w   ed_cls_frame
        lea     ed_str_s6_hdr(pc),a3
        moveq   #26,d0
        moveq   #10,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        lea     ed_str_ei_sub(pc),a3
        moveq   #20,d0
        moveq   #28,d1
        moveq   #15,d2
        jsr     l92_draw_str.l

        ; 6 buttons (2 cols x 3 rows: Export left, Import right; A:, B:, HD CUSTOM\)
        lea     ed_ei_btns(pc),a2
        moveq   #0,d5
.ei_bl:
        move.w  d5,d0
        andi.w  #1,d0
        mulu.w  #146,d0
        addi.w  #16,d0
        move.w  d5,d1
        lsr.w   #1,d1
        mulu.w  #36,d1
        addi.w  #50,d1
        move.w  d0,d2
        addi.w  #140,d2
        move.w  d1,d3
        addi.w  #26,d3
        moveq   #8,d4                   ; Export = green
        btst    #0,d5
        beq.s   .eb_c
        moveq   #3,d4                   ; Import = blue
.eb_c:  bsr.w   ed_draw_btn
        movea.l a2,a3
        addq.w  #6,d0
        addi.w  #10,d1
        moveq   #4,d2
        jsr     l92_draw_str.l
.eb_sk: tst.b   (a2)+
        bne.s   .eb_sk
        addq.w  #1,d5
        cmpi.w  #6,d5
        blt.s   .ei_bl

        bsr.w   ed_draw_back_bar

        bsr.w   ed_wait_ev
        tst.w   d0
        beq.s   .ei_key
        cmpi.w  #172,d2
        bge.w   .ei_ret
        cmpi.w  #48,d2
        blt.w   .ei_lp
        cmpi.w  #158,d2
        bgt.w   .ei_lp
        subi.w  #48,d2
        ext.l   d2
        divu.w  #36,d2                  ; target 0=A:, 1=B:, 2=CUSTOM\
        cmpi.w  #3,d2
        bge.w   .ei_lp
        move.w  d2,d0
        cmpi.w  #160,d1
        bge.s   .ei_imp
        bsr.w   ed_do_export            ; d0 = 0(A:), 1(B:), 2(CUSTOM\)
        bra.w   .ei_lp
.ei_imp:
        bsr.w   ed_do_import            ; d0 = 0(A:), 1(B:), 2(CUSTOM\)
        bra.w   .ei_lp

.ei_key:
        cmpi.b  #$1b,d1
        beq.s   .ei_ret
        cmpi.b  #'1',d1
        beq.s   .eik_1
        cmpi.b  #'2',d1
        beq.s   .eik_2
        cmpi.b  #'3',d1
        beq.s   .eik_3
        cmpi.b  #'4',d1
        beq.s   .eik_4
        cmpi.b  #'5',d1
        beq.s   .eik_5
        cmpi.b  #'6',d1
        beq.s   .eik_6
        bra.w   .ei_lp
.eik_1: moveq   #0,d0
        bsr.w   ed_do_export
        bra.w   .ei_lp
.eik_2: moveq   #0,d0
        bsr.w   ed_do_import
        bra.w   .ei_lp
.eik_3: moveq   #1,d0
        bsr.w   ed_do_export
        bra.w   .ei_lp
.eik_4: moveq   #1,d0
        bsr.w   ed_do_import
        bra.w   .ei_lp
.eik_5: moveq   #2,d0
        bsr.w   ed_do_export
        bra.w   .ei_lp
.eik_6: moveq   #2,d0
        bsr.w   ed_do_import
        bra.w   .ei_lp
.ei_ret:
        rts

; ---------------------------------------------------------------------------
; Export active Custom Nation to A:\<SLUG>.PMN, B:\<SLUG>.PMN, or CUSTOM\<SLUG>.PMN
; ---------------------------------------------------------------------------
ed_do_export:
        movem.l d0-d7/a0-a3,-(sp)
        move.w  d0,d6                   ; 0=A:, 1=B:, 2=HD FILES\
        cmpi.w  #2,d6
        beq.s   .ex_path
        lea     ed_str_ins_dk(pc),a0
        bsr.w   ed_toast_wait
.ex_path:
        ; Build clean 8.3 filename "<SLUG>.PMN" into ED_FNAME_BUF (drive routed via haga_fopen_hook!)
        lea     ED_FNAME_BUF.l,a1
        lea     ED_COUNTRY.l,a0
        moveq   #7,d1
.exn_l: move.b  (a0)+,d0
        beq.s   .exn_e
        cmpi.b  #' ',d0
        beq.s   .exn_l
        cmpi.b  #'a',d0
        blt.s   .exn_u
        cmpi.b  #'z',d0
        bgt.s   .exn_u
        subi.b  #$20,d0
.exn_u: move.b  d0,(a1)+
        dbra    d1,.exn_l
.exn_e: move.b  #'.',(a1)+
        move.b  #'P',(a1)+
        move.b  #'M',(a1)+
        move.b  #'N',(a1)+
        clr.b   (a1)

        ; Compile pack -> ED_PACK_BUF, d0.l = size
        bsr.w   ed_compile_buf
        move.l  d0,d7

        ; Install HAGA TOS hook so A: ($80) / B: ($81) write directly to real TOS floppy root!
        jsr     ed_install_haga_hook.l
        move.w  #-1,BR_WANT_DRV.l
        clr.w   BR_FORCE_MC.l
        cmpi.w  #2,d6
        beq.s   .ex_go
        move.w  d6,d0
        ori.w   #$0080,d0               ; $80 = A:\, $81 = B:\
        move.w  d0,BR_WANT_DRV.l
        tst.w   d6
        bne.s   .ex_go
        move.w  #1,BR_FORCE_MC.l        ; flush A: media-change cache!
.ex_go:
        jsr     $006946.w               ; PP HD mode
        move.w  #0,-(sp)
        pea     ED_FNAME_BUF.l
        move.w  #$3c,-(sp)              ; Fcreate
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .ex_err
        move.w  d0,d5
        pea     ED_PACK_BUF.l
        move.l  d7,-(sp)
        move.w  d5,-(sp)
        move.w  #$40,-(sp)              ; Fwrite
        trap    #1
        adda.l  #12,sp
        move.l  d0,d4
        move.w  d5,-(sp)
        move.w  #$3e,-(sp)              ; Fclose (HAGA flushes to TOS via $1f901e HERE!)
        trap    #1
        addq.l  #4,sp
        move.w  #-1,BR_WANT_DRV.l
        jsr     $006942.w
        cmp.l   d7,d4
        bne.s   .ex_err2
        lea     ed_str_exp_ok(pc),a0
        bsr.w   ed_toast_wait
        bra.s   .ex_dn
.ex_err:
        move.w  #-1,BR_WANT_DRV.l
        jsr     $006942.w
.ex_err2:
        lea     ed_str_io_err(pc),a0
        bsr.w   ed_toast_wait
.ex_dn: movem.l (sp)+,d0-d7/a0-a3
        rts

; ---------------------------------------------------------------------------
; Import .PMN Nation Pack from A:, B:, or HD FILES\ into Active Custom Slot
; ---------------------------------------------------------------------------
ed_do_import:
        movem.l d0-d7/a0-a3,-(sp)
        move.w  d0,d6                   ; 0=A:, 1=B:, 2=HD FILES\
        cmpi.w  #2,d6
        beq.s   .im_sc
        lea     ed_str_ins_imp(pc),a0
        bsr.w   ed_toast_wait
.im_sc:
        ; Scan *.PMN inside live TOS via haga_fopen_hook ($c0=A:, $c1=B:, $c2=HD FILES\)!
        jsr     ed_install_haga_hook.l
        move.w  d6,d0
        ori.w   #$00c0,d0
        move.w  d0,BR_WANT_DRV.l
        clr.w   BR_FORCE_MC.l
        tst.w   d6
        bne.s   .im_tr
        move.w  #1,BR_FORCE_MC.l        ; flush A: media-change cache!
.im_tr: jsr     $006946.w
        lea     ed_str_dummy_x(pc),a0
        lea     ED_DTA.l,a1
        moveq   #4,d0
        jsr     load_hd_file.l          ; Fopen+Fread triggers HAGA's $1f901e -> live TOS Fsfirst/Fsnext!
        move.w  #-1,BR_WANT_DRV.l
        jsr     $006942.w

        tst.w   ED_IMP_CNT.l
        bne.s   .im_pick
        lea     ed_str_no_pmn(pc),a0
        bsr.w   ed_toast_wait
        bra.w   .im_dn

.im_pick:
        ; Draw discovered .PMN files list (up to 12 rows, y=30 + i*11)
        bsr.w   ed_cls_frame
        lea     ed_str_imp_hdr(pc),a3
        moveq   #36,d0
        moveq   #10,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        moveq   #0,d5
.ip_l:  cmp.w   ED_IMP_CNT.l,d5
        bge.s   .ip_ft
        move.w  d5,d1
        mulu.w  #11,d1
        addi.w  #30,d1
        move.w  d5,d0
        lsl.w   #4,d0
        lea     ED_IMP_LIST.l,a3
        adda.w  d0,a3
        moveq   #28,d0
        moveq   #4,d2
        jsr     l92_draw_str.l
        addq.w  #1,d5
        bra.s   .ip_l
.ip_ft:
        bsr.w   ed_draw_back_bar
        bsr.w   ed_wait_ev
        tst.w   d0
        beq.w   .im_dn
        cmpi.w  #172,d2
        bge.w   .im_dn
        subi.w  #28,d2
        blt.s   .im_pick
        ext.l   d2
        divu.w  #11,d2
        cmp.w   ED_IMP_CNT.l,d2
        bge.s   .im_pick

        ; Load chosen filename directly from A:\ ($80), B:\ ($81), or HD FILES\ (-1)!
        lsl.w   #4,d2
        lea     ED_IMP_LIST.l,a0
        adda.w  d2,a0
        lea     ED_FNAME_BUF.l,a1
.ipf_l: move.b  (a0)+,(a1)+
        bne.s   .ipf_l

        move.w  #-1,BR_WANT_DRV.l
        cmpi.w  #2,d6
        beq.s   .ip_rd
        move.w  d6,d0
        ori.w   #$0080,d0
        move.w  d0,BR_WANT_DRV.l
.ip_rd: jsr     $006946.w
        lea     ED_FNAME_BUF.l,a0
        lea     ED_PACK_BUF.l,a1
        move.l  #5120,d0
        jsr     load_hd_file.l
        move.l  d0,d4
        move.w  #-1,BR_WANT_DRV.l
        jsr     $006942.w
        tst.l   d4
        ble.s   .im_err
        bsr.w   ed_unpack_buf
        move.w  #1,ED_DIRTY.l
        lea     ed_str_imp_ok(pc),a0
        bsr.w   ed_toast_wait
        bra.s   .im_dn
.im_err:
        lea     ed_str_io_err(pc),a0
        bsr.w   ed_toast_wait
.im_dn: movem.l (sp)+,d0-d7/a0-a3
        rts

; ===========================================================================
; PACK LOAD / SAVE / CLONE / UNPACK / COMPILE ENGINE
; ===========================================================================
; Load Custom Slot d0.w (0..3 -> FILES\LG_CST1..4.BIN). Out: d0.w = 1 if ok, 0 if missing
ed_load_custom_slot:
        movem.l d1-d3/a0-a1,-(sp)
        move.w  d0,d3
        jsr     $006946.w
        move.w  d3,d0
        mulu.w  #12,d0
        lea     ed_cst_fnames(pc),a0
        adda.w  d0,a0
        lea     ED_PACK_BUF.l,a1
        move.l  #5120,d0
        jsr     load_hd_file.l
        move.l  d0,d2
        jsr     $006942.w
        tst.l   d2
        ble.s   .lcs_no
        bsr.w   ed_unpack_buf
        movem.l (sp)+,d1-d3/a0-a1
        moveq   #1,d0
        rts
.lcs_no:
        movem.l (sp)+,d1-d3/a0-a1
        moveq   #0,d0
        rts

; Probe Custom Slot d0.w name -> a3 (returns ED_STR_TMP or "(EMPTY)")
ed_probe_slot_name:
        movem.l d0-d3/a0-a1,-(sp)
        move.w  d0,d3
        jsr     $006946.w
        move.w  d3,d0
        mulu.w  #12,d0
        lea     ed_cst_fnames(pc),a0
        adda.w  d0,a0
        lea     ED_PACK_BUF.l,a1
        move.l  #256,d0                 ; only need header!
        jsr     load_hd_file.l
        move.l  d0,d2
        jsr     $006942.w
        tst.l   d2
        ble.s   .psn_e
        lea     ED_PACK_BUF+LG_C_NAME.l,a0
        tst.b   (a0)
        beq.s   .psn_e
        lea     ED_STR_TMP.l,a1
        moveq   #15,d1
.psn_c: move.b  (a0)+,(a1)+
        dbra    d1,.psn_c
        lea     ED_STR_TMP.l,a3
        movem.l (sp)+,d0-d3/a0-a1
        rts
.psn_e: lea     ed_str_empty(pc),a3
        movem.l (sp)+,d0-d3/a0-a1
        rts

; Save active Custom Slot (ED_SLOT 0..3) -> FILES\LG_CST1..4.BIN!
ed_save_custom_slot:
        movem.l d0-d7/a0-a3,-(sp)
        bsr.w   ed_compile_buf          ; d0.l = compiled size
        move.l  d0,d7
        jsr     $006946.w
        move.w  ED_SLOT.l,d0
        mulu.w  #12,d0
        lea     ed_cst_fnames(pc),a0
        adda.w  d0,a0
        move.w  #0,-(sp)
        move.l  a0,-(sp)
        move.w  #$3c,-(sp)              ; Fcreate
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .scs_er
        move.w  d0,d5
        pea     ED_PACK_BUF.l
        move.l  d7,-(sp)
        move.w  d5,-(sp)
        move.w  #$40,-(sp)              ; Fwrite
        trap    #1
        adda.l  #12,sp
        move.w  d5,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        jsr     $006942.w
        clr.w   ED_DIRTY.l
        lea     ed_str_saved(pc),a0
        bsr.w   ed_toast_wait
        bra.s   .scs_dn
.scs_er:
        jsr     $006942.w
        lea     ed_str_io_err(pc),a0
        bsr.w   ed_toast_wait
.scs_dn:
        movem.l (sp)+,d0-d7/a0-a3
        rts

; Clone built-in country d0.w (0=ENG, 1=SCO, 2=ITA, 3=ESP) into workspace
ed_clone_builtin:
        movem.l d0-d3/a0-a2,-(sp)
        move.w  d0,d3
        jsr     $006946.w
        move.w  d3,d0
        mulu.w  #12,d0
        lea     ed_bi_fnames(pc),a0
        adda.w  d0,a0
        lea     ED_PACK_BUF.l,a1
        move.l  #5120,d0
        jsr     load_hd_file.l
        jsr     $006942.w
        bsr.w   ed_unpack_buf
        ; Set friendly default Country Name & Flag for built-in template d3
        move.w  d3,d0
        mulu.w  #16,d0
        lea     ed_bi_names(pc),a0
        adda.w  d0,a0
        lea     ED_COUNTRY.l,a1
        moveq   #15,d1
.cb_n:  move.b  (a0)+,(a1)+
        dbra    d1,.cb_n
        move.w  d3,d0
        lsl.w   #2,d0
        lea     ed_bi_flags(pc),a0
        move.l  0(a0,d0.w),ED_FLAG_ST.l
        movem.l (sp)+,d0-d3/a0-a2
        rts

; Seed only surnames from built-in country d0.w (0..3)
ed_seed_surnames:
        movem.l d0-d3/a0-a2,-(sp)
        move.w  d0,d3
        jsr     $006946.w
        move.w  d3,d0
        mulu.w  #12,d0
        lea     ed_bi_fnames(pc),a0
        adda.w  d0,a0
        lea     ED_PACK_BUF.l,a1
        move.l  #5120,d0
        jsr     load_hd_file.l
        jsr     $006942.w
        lea     ED_PACK_BUF.l,a5
        moveq   #0,d0
        move.w  LG_OFF_SURNAMES(a5),d0
        lea     0(a5,d0.l),a0
        bsr.w   ed_unpack_surnames
        movem.l (sp)+,d0-d3/a0-a2
        rts

; Unpack ED_PACK_BUF -> editable workspace arrays
ed_unpack_buf:
        movem.l d0-d7/a0-a5,-(sp)
        lea     ED_PACK_BUF.l,a5
        move.w  LG_NUM_DIVS(a5),ED_NUM_DIVS.l
        lea     LG_DIV_SIZES(a5),a0
        lea     ED_DIV_SIZES.l,a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        moveq   #0,d0
        move.b  LG_PROMO_MODE(a5),d0
        move.w  d0,ED_PROMO.l
        move.w  LG_XFER_WEEKS(a5),ED_XFER_WK.l

        ; Div labels (4 x 12 = 48 bytes) -> ED_DIV_LBL
        lea     LG_DIV_LABELS(a5),a0
        lea     ED_DIV_LBL.l,a1
        moveq   #11,d0
.up_lb: move.l  (a0)+,(a1)+
        dbra    d0,.up_lb
        ; Cup name (16 bytes) -> ED_CUP
        lea     LG_CUP_NAME(a5),a0
        lea     ED_CUP.l,a1
        moveq   #3,d0
.up_cp: move.l  (a0)+,(a1)+
        dbra    d0,.up_cp

        ; Extended v1.5 custom header?
        btst    #0,LG_EXT_FLAGS(a5)
        beq.s   .up_def_ext
        lea     LG_C_NAME(a5),a0
        lea     ED_COUNTRY.l,a1
        moveq   #3,d0
.up_cn: move.l  (a0)+,(a1)+
        dbra    d0,.up_cn
        move.l  LG_C_FLAG(a5),ED_FLAG_ST.l
        move.l  LG_C_CURR_SYM(a5),ED_CURR_SYM.l
        move.w  LG_C_CURR_MULT(a5),d1
        bsr.w   ed_mult_to_idx
        move.w  d0,ED_CURR_MULT.l
        bra.s   .up_clbs

.up_def_ext:
        ; Built-in pack: map LG_CURR_MODE (0=GBP x1, 1=ITL x2000, 2=ESP x200)
        move.b  LG_CURR_MODE(a5),d0
        cmpi.b  #1,d0
        beq.s   .ud_it
        cmpi.b  #2,d0
        beq.s   .ud_es
        move.l  #$9c000000,ED_CURR_SYM.l ; '£' (ST Atari charset $9c)
        move.w  #0,ED_CURR_MULT.l        ; x1
        bra.s   .up_clbs
.ud_it: move.l  #$4c2e0000,ED_CURR_SYM.l ; "L."
        move.w  #9,ED_CURR_MULT.l        ; x2000
        bra.s   .up_clbs
.ud_es: move.l  #$50000000,ED_CURR_SYM.l ; "P"
        move.w  #6,ED_CURR_MULT.l        ; x200

.up_clbs:
        ; Clear all 92 club slots & fill from packed names + kits
        lea     ED_CLUBS.l,a1
        move.w  #(92*20/4)-1,d0
.uc_cl: clr.l   (a1)+
        dbra    d0,.uc_cl

        move.w  LG_TOTAL_TEAMS(a5),d7
        cmpi.w  #92,d7
        ble.s   .uc_cnt
        moveq   #92,d7
.uc_cnt:
        moveq   #0,d0
        move.w  LG_OFF_NAMES(a5),d0
        lea     0(a5,d0.l),a0
        lea     ED_CLUBS.l,a1
        move.w  d7,d6
        subq.w  #1,d6
        bmi.s   .up_k
.uc_nl: movea.l a1,a2
        moveq   #18,d1
.uc_c:  move.b  (a0)+,d0
        move.b  d0,(a2)+
        beq.s   .uc_nx
        dbra    d1,.uc_c
        clr.b   (a2)
.uc_sk: tst.b   (a0)+
        bne.s   .uc_sk
.uc_nx: adda.w  #20,a1
        dbra    d6,.uc_nl

.up_k:  ; Copy kits1 & kits2 (default rest to royal blue/white $8024)
        moveq   #0,d0
        move.w  LG_OFF_KITS1(a5),d0
        lea     0(a5,d0.l),a0
        lea     ED_KITS1.l,a1
        moveq   #0,d0
        move.w  LG_OFF_KITS2(a5),d0
        lea     0(a5,d0.l),a2
        lea     ED_KITS2.l,a3
        moveq   #0,d5
.uk_l:  cmp.w   d7,d5
        blt.s   .uk_cp
        move.w  #$8024,(a1)+
        move.w  #$8081,(a3)+
        bra.s   .uk_nx
.uk_cp: move.w  (a0)+,(a1)+
        move.w  (a2)+,(a3)+
.uk_nx: addq.w  #1,d5
        cmpi.w  #92,d5
        blt.s   .uk_l

        ; Fill any remaining club names (> d7) with "CLUB XX" so growing a division works!
        move.w  d7,d5
.uf_l:  cmpi.w  #92,d5
        bge.s   .up_sur
        move.w  d5,d0
        mulu.w  #20,d0
        lea     ED_CLUBS.l,a1
        adda.w  d0,a1
        move.b  #'C',(a1)+
        move.b  #'L',(a1)+
        move.b  #'U',(a1)+
        move.b  #'B',(a1)+
        move.b  #' ',(a1)+
        move.w  d5,d0
        addq.w  #1,d0
        movea.l a1,a2
        jsr     -$7f86(a4)
        addq.w  #1,d5
        bra.s   .uf_l

.up_sur:
        moveq   #0,d0
        move.w  LG_OFF_SURNAMES(a5),d0
        lea     0(a5,d0.l),a0
        bsr.s   ed_unpack_surnames
        movem.l (sp)+,d0-d7/a0-a5
        rts

; Unpack 183 surnames using the O(1) 183-word offset table at (a0)
ed_unpack_surnames:
        movem.l d0-d1/d5-d6/a0-a3,-(sp)
        movea.l a0,a3                   ; a3 = base of surname table (183 x .w offsets)
        lea     ED_SURNAMES.l,a1
        moveq   #0,d5                   ; index 0..182
.us_l:  move.w  d5,d0
        add.w   d0,d0
        move.w  0(a3,d0.w),d0           ; byte offset from a3
        lea     0(a3,d0.w),a0           ; NUL-terminated surname string
        movea.l a1,a2
        moveq   #14,d1
.us_c:  move.b  (a0)+,d0
        move.b  d0,(a2)+
        beq.s   .us_nx
        dbra    d1,.us_c
        clr.b   (a2)
.us_nx: adda.w  #16,a1
        addq.w  #1,d5
        cmpi.w  #183,d5
        blt.s   .us_l
        movem.l (sp)+,d0-d1/d5-d6/a0-a3
        rts

; ---------------------------------------------------------------------------
; Compile Editable Workspace -> Compact Valid LG_*.BIN in ED_PACK_BUF
; Out: d0.l = total bytes (always <= 5,120)
; ---------------------------------------------------------------------------
ed_compile_buf:
        movem.l d1-d7/a0-a5,-(sp)
        lea     ED_PACK_BUF.l,a5
        ; Clear $b0-byte header
        movea.l a5,a0
        moveq   #($b0/4)-1,d0
.ec_cl: clr.l   (a0)+
        dbra    d0,.ec_cl

        ; Basic header fields
        move.w  ED_SLOT.l,d0
        addq.w  #4,d0                   ; custom country_id = 4..7!
        move.w  d0,LG_ID(a5)
        move.w  ED_NUM_DIVS.l,d5
        move.w  d5,LG_NUM_DIVS(a5)
        bsr.w   ed_total_clubs          ; d3 = total teams
        move.w  d3,LG_TOTAL_TEAMS(a5)
        move.w  d3,d7                   ; d7 = total teams

        lea     ED_DIV_SIZES.l,a0
        lea     LG_DIV_SIZES(a5),a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+

        ; Compute cycles (2 per div; or 4,3,3,0 if 3-div Scotland style with <=14 clubs!)
        lea     LG_DIV_CYCLES(a5),a1
        cmpi.w  #3,d5
        bne.s   .ec_c4
        move.b  #4,(a1)+
        move.b  #3,(a1)+
        move.b  #3,(a1)+
        clr.b   (a1)+
        bra.s   .ec_wk
.ec_c4: move.b  #2,(a1)+
        move.b  #2,(a1)+
        move.b  #2,(a1)+
        move.b  #2,(a1)+

.ec_wk: ; Compute max_weeks = max over divs of (size-1)*cycles, div1_weeks, half_weeks
        moveq   #0,d4                   ; max_weeks
        moveq   #0,d6                   ; div 0..3
.ew_lp: move.w  d6,d0
        add.w   d0,d0
        move.w  LG_DIV_SIZES(a5,d0.w),d1
        beq.s   .ew_nx
        subq.w  #1,d1
        moveq   #0,d2
        move.b  LG_DIV_CYCLES(a5,d6.w),d2
        mulu.w  d2,d1
        tst.w   d6
        bne.s   .ew_m
        move.w  d1,LG_DIV1_WEEKS(a5)
.ew_m:  cmp.w   d4,d1
        ble.s   .ew_nx
        move.w  d1,d4
.ew_nx: addq.w  #1,d6
        cmpi.w  #4,d6
        blt.s   .ew_lp
        move.w  d4,LG_MAX_WEEKS(a5)
        move.w  d4,d0
        lsr.w   #1,d0
        move.w  d0,LG_HALF_WEEKS(a5)
        move.w  ED_XFER_WK.l,LG_XFER_WEEKS(a5)

        ; Cup weeks spaced evenly across max_weeks (6 rounds)
        lea     LG_CUP_WEEKS(a5),a1
        moveq   #1,d6
.cw_l:  move.w  d4,d0
        mulu.w  d6,d0
        divu.w  #7,d0
        addq.w  #1,d0
        move.b  d0,(a1)+
        addq.w  #1,d6
        cmpi.w  #7,d6
        blt.s   .cw_l

        ; Auto-scale quotas & squad_by_div cleanly from div_sizes
        lea     LG_QUOTAS(a5),a1
        lea     LG_SQUAD_DIV(a5),a2
        moveq   #0,d6
.eq_l:  move.w  d6,d0
        add.w   d0,d0
        move.w  LG_DIV_SIZES(a5,d0.w),d1
        beq.s   .eq_z
        move.w  d1,d2
        add.w   d2,d2                   ; GK quota = 2*N
        move.b  d2,(a1)+
        move.w  d1,d2
        mulu.w  #6,d2                   ; Def quota = 6*N
        move.b  d2,(a1)+
        move.b  d2,(a1)+                ; Mid quota = 6*N
        move.w  d1,d2
        lsl.w   #2,d2                   ; Fwd quota = 4*N
        move.b  d2,(a1)+
        move.b  #2,(a2)+
        move.b  #6,(a2)+
        move.b  #6,(a2)+
        move.b  #4,(a2)+
        bra.s   .eq_nx
.eq_z:  clr.l   (a1)+
        clr.l   (a2)+
.eq_nx: addq.w  #1,d6
        cmpi.w  #4,d6
        blt.s   .eq_l

        ; Promo mode, Custom Currency mode (3!), & Cup R0/R1 pools
        move.w  ED_PROMO.l,d0
        move.b  d0,LG_PROMO_MODE(a5)
        move.b  #3,LG_CURR_MODE(a5)     ; 3 = Custom Currency from $a4/$a8!

        ; Cup pools: upper = Div 1 + Div 2, lower = remaining clubs
        move.w  LG_DIV_SIZES(a5),d0
        add.w   LG_DIV_SIZES+2(a5),d0   ; upper count
        move.w  d7,d1
        sub.w   d0,d1                   ; lower count
        move.b  d0,LG_CUP_R0_ST(a5)
        move.b  d1,LG_CUP_R0_POOL(a5)
        move.b  #24,LG_CUP_R0_PICK(a5)
        cmpi.w  #24,d1
        bge.s   .cp_ok
        move.b  #12,LG_CUP_R0_PICK(a5)
.cp_ok: move.b  d0,LG_CUP_R1_POOL(a5)
        moveq   #32,d2
        moveq   #0,d3
        move.b  LG_CUP_R0_PICK(a5),d3
        lsr.w   #1,d3                   ; R0 winners
        sub.w   d3,d2
        move.b  d2,LG_CUP_R1_PICK(a5)
        move.b  #1,LG_EXT_FLAGS(a5)     ; bit0 = v1.5 extended header present!

        ; Copy Div labels (48 B) -> $50, Cup name (16 B) -> $80, Extended header -> $90..$af
        lea     ED_DIV_LBL.l,a0
        lea     LG_DIV_LABELS(a5),a1
        moveq   #11,d0
.el_c:  move.l  (a0)+,(a1)+
        dbra    d0,.el_c
        lea     ED_CUP.l,a0
        lea     LG_CUP_NAME(a5),a1
        moveq   #3,d0
.ecp_c: move.l  (a0)+,(a1)+
        dbra    d0,.ecp_c
        lea     ED_COUNTRY.l,a0
        lea     LG_C_NAME(a5),a1
        moveq   #3,d0
.en_c:  move.l  (a0)+,(a1)+
        dbra    d0,.en_c
        move.l  ED_FLAG_ST.l,LG_C_FLAG(a5)
        move.l  ED_CURR_SYM.l,LG_C_CURR_SYM(a5)
        move.w  ED_CURR_MULT.l,d0
        add.w   d0,d0
        lea     ed_mult_tbl(pc),a0
        move.w  0(a0,d0.w),LG_C_CURR_MULT(a5)

        ; Pack NUL-terminated Club Names starting at $b0
        lea     $b0(a5),a1
        move.w  #$b0,LG_OFF_NAMES(a5)
        lea     ED_CLUBS.l,a0
        move.w  d7,d6
        subq.w  #1,d6
.pn_l:  movea.l a0,a2
.pn_c:  move.b  (a2)+,(a1)+
        bne.s   .pn_c
        adda.w  #20,a0
        dbra    d6,.pn_l
        ; Pad to even offset
        move.l  a1,d0
        btst    #0,d0
        beq.s   .pn_ev
        clr.b   (a1)+
.pn_ev:
        ; Pack Kits 1
        move.l  a1,d0
        sub.l   a5,d0
        move.w  d0,LG_OFF_KITS1(a5)
        lea     ED_KITS1.l,a0
        move.w  d7,d6
        subq.w  #1,d6
.pk1:   move.w  (a0)+,(a1)+
        dbra    d6,.pk1

        ; Pack Kits 2
        move.l  a1,d0
        sub.l   a5,d0
        move.w  d0,LG_OFF_KITS2(a5)
        lea     ED_KITS2.l,a0
        move.w  d7,d6
        subq.w  #1,d6
.pk2:   move.w  (a0)+,(a1)+
        dbra    d6,.pk2

        ; Pack 183-word O(1) offset table (366 bytes) + 183 NUL-terminated Surnames!
        move.l  a1,d0
        sub.l   a5,d0
        move.w  d0,LG_OFF_SURNAMES(a5)
        movea.l a1,a3                   ; a3 = base of surname offset table
        lea     366(a3),a1              ; a1 = write cursor for surname strings
        lea     ED_SURNAMES.l,a0
        moveq   #0,d6                   ; index 0..182
.ps_l:  move.l  a1,d0
        sub.l   a3,d0                   ; offset from surname table base
        move.w  d6,d1
        add.w   d1,d1
        move.w  d0,0(a3,d1.w)           ; store O(1) offset word!
        movea.l a0,a2
.ps_c:  move.b  (a2)+,(a1)+
        bne.s   .ps_c
        adda.w  #16,a0
        addq.w  #1,d6
        cmpi.w  #183,d6
        blt.s   .ps_l

        move.l  a1,d0
        sub.l   a5,d0                   ; total compiled bytes!
        movem.l (sp)+,d1-d7/a0-a5
        rts

; ===========================================================================
; SHARED UI / GRAPHICS / INPUT HELPERS
; ===========================================================================
ed_set_palette:
        bsr.w   ed_hold_mouse
        pea     ed_palette(pc)
        move.w  #6,-(sp)
        trap    #14
        addq.l  #6,sp
        move.w  #$25,-(sp)
        trap    #14
        addq.l  #2,sp
        rts

; fast_wait_event releases this hold once the next screen is ready.
ed_hold_mouse:
        tst.b   ui_mouse_held.l
        bne.s   .held
        st      ui_mouse_held.l
        jmp     -$7f26(a4)
.held:  rts

ed_cls_frame:
        bsr.w   ed_hold_mouse
        moveq   #0,d0
        moveq   #0,d1
        move.w  #319,d2
        move.w  #199,d3
        moveq   #0,d4
        jsr     l92_fill_rect.l
        moveq   #4,d0
        moveq   #3,d1
        move.w  #315,d2
        move.w  #196,d3
        moveq   #4,d4                   ; white frame
        jsr     l92_fill_rect.l
        moveq   #5,d0
        moveq   #4,d1
        move.w  #314,d2
        move.w  #195,d3
        moveq   #2,d4                   ; navy interior
        jmp     l92_fill_rect.l

; ed_draw_btn(d0=x1, d1=y1, d2=x2, d3=y2, d4=fill_col) — preserves d0-d3
ed_draw_btn:
        movem.l d0-d4,-(sp)
        moveq   #4,d4                   ; white border
        jsr     l92_fill_rect.l
        movem.l (sp),d0-d4
        addq.w  #1,d0
        addq.w  #1,d1
        subq.w  #1,d2
        subq.w  #1,d3
        jsr     l92_fill_rect.l
        movem.l (sp)+,d0-d4
        rts

ed_draw_back_bar:
        moveq   #100,d0
        move.w  #174,d1
        move.w  #219,d2
        move.w  #191,d3
        moveq   #6,d4
        bsr.s   ed_draw_btn
        lea     ed_str_back_b(pc),a3
        move.w  #128,d0
        move.w  #180,d1
        moveq   #4,d2
        jmp     l92_draw_str.l

; ed_wait_ev -> d0.w = 1(click) or 0(key); click: d1=x, d2=y; key: d1.b=ascii
ed_wait_ev:
        clr.w   -$3a24(a4)
        jsr     -$7ff8(a4)
        tst.w   d1
        beq.s   .we_k
        moveq   #1,d0
        move.w  -$3a2e(a4),d1
        move.w  -$3a2c(a4),d2
        rts
.we_k:  move.b  d0,d1
        moveq   #0,d0
        rts

; ed_edit_str(a0 = buf, d0.w = max_len, d1.w = x, d2.w = y)
ed_edit_str:
        movem.l d0-d6/a0-a3,-(sp)
        ; Remove the pointer before repainting its saved background.
        ; Otherwise moving it during Cnecin restores a stale 32-pixel strip.
        bsr.w   ed_hold_mouse
        movem.l (sp),d0-d6/a0-a3        ; restore arguments after mouse call
        move.w  d0,d5                   ; max_len
        move.w  d1,d6                   ; x
        move.w  d2,d4                   ; y
        ; Find current string length -> d3
        moveq   #0,d3
.es_ln: tst.b   0(a0,d3.w)
        beq.s   .es_drw
        addq.w  #1,d3
        cmp.w   d5,d3
        blt.s   .es_ln
.es_drw:
        ; Highlight edit box in dark red/black
        movem.l d3-d6/a0,-(sp)
        move.w  d6,d0
        subq.w  #2,d0
        move.w  d4,d1
        subq.w  #1,d1
        move.w  d5,d2
        addq.w  #2,d2
        mulu.w  #6,d2
        add.w   d6,d2
        move.w  d4,d3
        addq.w  #7,d3
        moveq   #0,d4
        jsr     l92_fill_rect.l
        movem.l (sp)+,d3-d6/a0

        ; Draw string + '_' cursor
        movea.l a0,a3
        move.w  d6,d0
        move.w  d4,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        lea     ed_str_cur(pc),a3
        move.w  d3,d0
        mulu.w  #6,d0
        add.w   d6,d0
        move.w  d4,d1
        moveq   #6,d2
        jsr     l92_draw_str.l

        ; Wait for key via GEMDOS Cnecin ($08)
        move.l  a0,-(sp)                ; GEMDOS may clobber the field pointer
        move.w  #$08,-(sp)
        trap    #1
        addq.l  #2,sp
        movea.l (sp)+,a0
        andi.w  #$ff,d0
        cmpi.b  #$0d,d0                 ; Return -> done!
        beq.s   .es_dn
        cmpi.b  #$1b,d0                 ; Esc -> done!
        beq.s   .es_dn
        cmpi.b  #$08,d0                 ; Backspace
        bne.s   .es_ch
        tst.w   d3
        beq.s   .es_drw
        subq.w  #1,d3
        clr.b   0(a0,d3.w)
        bra.s   .es_drw
.es_ch: cmpi.b  #$20,d0
        blt.s   .es_drw
        cmpi.b  #$7e,d0
        bgt.w   .es_drw
        cmp.w   d5,d3
        bge.w   .es_drw
        move.b  d0,0(a0,d3.w)
        addq.w  #1,d3
        clr.b   0(a0,d3.w)
        bra.w   .es_drw
.es_dn: movem.l (sp)+,d0-d6/a0-a3
        rts

; ed_draw_flag(d0=x, d1=y, d2=style 0..5, d3=c1, d4=c2, d5=c3) — 40x24 flag
ed_draw_flag:
        movem.l d0-d7/a0,-(sp)
        move.w  d0,d6                   ; x
        move.w  d1,d7                   ; y
        ; White 1px border (x-1..x+40, y-1..y+24)
        movem.l d2-d5,-(sp)
        subq.w  #1,d0
        subq.w  #1,d1
        move.w  d6,d2
        addi.w  #40,d2
        move.w  d7,d3
        addi.w  #24,d3
        moveq   #4,d4
        jsr     l92_fill_rect.l
        movem.l (sp)+,d2-d5

        ; Fill base with c1 (d3)
        movem.l d2-d5,-(sp)
        move.w  d6,d0
        move.w  d7,d1
        move.w  d6,d2
        addi.w  #39,d2
        move.w  d7,d3
        addi.w  #23,d3
        move.w  6(sp),d4                ; low word of saved d3 (c1)
        jsr     l92_fill_rect.l
        movem.l (sp)+,d2-d5

        cmpi.w  #0,d2
        beq.s   .fl_htri
        cmpi.w  #1,d2
        beq.w   .fl_vtri
        cmpi.w  #2,d2
        beq.w   .fl_cross
        cmpi.w  #3,d2
        beq.w   .fl_salt
        cmpi.w  #4,d2
        beq.w   .fl_bi
        ; Style 5: Nordic Cross (c2 vertical at x+12..17 + horizontal y+9..14)
        move.w  d6,d0
        addi.w  #12,d0
        move.w  d7,d1
        move.w  d0,d2
        addq.w  #5,d2
        move.w  d7,d3
        addi.w  #23,d3
        jsr     l92_fill_rect.l
        move.w  d6,d0
        move.w  d7,d1
        addi.w  #9,d1
        move.w  d6,d2
        addi.w  #39,d2
        move.w  d1,d3
        addq.w  #5,d3
        jsr     l92_fill_rect.l
        bra.w   .fl_dn

.fl_htri: ; Horizontal Tricolour (c1 top 8, c2 mid 8, c3 bot 8)
        move.w  d6,d0
        move.w  d7,d1
        addq.w  #8,d1
        move.w  d6,d2
        addi.w  #39,d2
        move.w  d1,d3
        addq.w  #7,d3
        jsr     l92_fill_rect.l
        move.w  d6,d0
        move.w  d7,d1
        addi.w  #16,d1
        move.w  d6,d2
        addi.w  #39,d2
        move.w  d7,d3
        addi.w  #23,d3
        move.w  d5,d4
        jsr     l92_fill_rect.l
        bra.w   .fl_dn

.fl_vtri: ; Vertical Tricolour (c1 13, c2 14, c3 13)
        move.w  d6,d0
        addi.w  #13,d0
        move.w  d7,d1
        move.w  d6,d2
        addi.w  #26,d2
        move.w  d7,d3
        addi.w  #23,d3
        jsr     l92_fill_rect.l
        move.w  d6,d0
        addi.w  #27,d0
        move.w  d7,d1
        move.w  d6,d2
        addi.w  #39,d2
        move.w  d7,d3
        addi.w  #23,d3
        move.w  d5,d4
        jsr     l92_fill_rect.l
        bra.w   .fl_dn

.fl_cross: ; Centered Cross (c2)
        move.w  d6,d0
        addi.w  #17,d0
        move.w  d7,d1
        move.w  d0,d2
        addq.w  #5,d2
        move.w  d7,d3
        addi.w  #23,d3
        jsr     l92_fill_rect.l
        move.w  d6,d0
        move.w  d7,d1
        addi.w  #9,d1
        move.w  d6,d2
        addi.w  #39,d2
        move.w  d1,d3
        addq.w  #5,d3
        jsr     l92_fill_rect.l
        bra.s   .fl_dn

.fl_salt: ; Diagonal Saltire (c2) — 8 stepped 6x3 blocks along both diagonals
        moveq   #0,d5
.fs_l:  move.w  d5,d0
        mulu.w  #5,d0
        add.w   d6,d0
        move.w  d5,d1
        mulu.w  #3,d1
        add.w   d7,d1
        move.w  d0,d2
        addq.w  #4,d2
        move.w  d1,d3
        addq.w  #2,d3
        jsr     l92_fill_rect.l
        moveq   #7,d0
        sub.w   d5,d0
        mulu.w  #5,d0
        add.w   d6,d0
        move.w  d0,d2
        addq.w  #4,d2
        jsr     l92_fill_rect.l
        addq.w  #1,d5
        cmpi.w  #8,d5
        blt.s   .fs_l
        bra.s   .fl_dn

.fl_bi: ; Horizontal Bicolour (c1 top 12, c2 bottom 12)
        move.w  d6,d0
        move.w  d7,d1
        addi.w  #12,d1
        move.w  d6,d2
        addi.w  #39,d2
        move.w  d7,d3
        addi.w  #23,d3
        jsr     l92_fill_rect.l
.fl_dn: movem.l (sp)+,d0-d7/a0
        rts

; ed_toast_wait(a0 = message string)
ed_toast_wait:
        movem.l d0-d4/a0/a3,-(sp)
        tst.b   ui_mouse_held.l
        bne.s   .tw_nh
        st      ui_mouse_held.l
        jsr     -$7f26(a4)
.tw_nh:
        moveq   #24,d0
        moveq   #82,d1
        move.w  #295,d2
        moveq   #118,d3
        moveq   #1,d4
        bsr.w   ed_draw_btn
        movea.l a0,a3
        moveq   #34,d0
        moveq   #92,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        lea     ed_str_anykey(pc),a3
        moveq   #88,d0
        moveq   #106,d1
        moveq   #4,d2
        jsr     l92_draw_str.l
        bsr.w   ed_wait_ev
        movem.l (sp)+,d0-d4/a0/a3
        rts

; ed_confirm_bar(a0 = prompt) -> d0 = 1(Save), 2(Discard), 0(Cancel)
ed_confirm_bar:
        movem.l d1-d4/a0/a3,-(sp)
        moveq   #20,d0
        moveq   #78,d1
        move.w  #299,d2
        moveq   #122,d3
        moveq   #1,d4
        bsr.w   ed_draw_btn
        movea.l a0,a3
        moveq   #30,d0
        moveq   #88,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        lea     ed_str_ync(pc),a3
        moveq   #30,d0
        moveq   #104,d1
        moveq   #4,d2
        jsr     l92_draw_str.l
.cf_w:  bsr.w   ed_wait_ev
        tst.w   d0
        bne.s   .cf_s                   ; click -> save & exit
        cmpi.b  #'y',d1
        beq.s   .cf_s
        cmpi.b  #'Y',d1
        beq.s   .cf_s
        cmpi.b  #'n',d1
        beq.s   .cf_d
        cmpi.b  #'N',d1
        beq.s   .cf_d
        cmpi.b  #$1b,d1
        beq.s   .cf_c
        bra.s   .cf_w
.cf_s:  moveq   #1,d0
        bra.s   .cf_r
.cf_d:  moveq   #2,d0
        bra.s   .cf_r
.cf_c:  moveq   #0,d0
.cf_r:  movem.l (sp)+,d1-d4/a0/a3
        rts

; Helpers: ed_total_clubs -> d3.w, ed_div_range -> d6=start, d7=count
ed_total_clubs:
        lea     ED_DIV_SIZES.l,a0
        move.w  (a0),d3
        add.w   2(a0),d3
        add.w   4(a0),d3
        cmpi.w  #4,ED_NUM_DIVS.l
        blt.s   .tc_r
        add.w   6(a0),d3
.tc_r:  rts

ed_div_range:
        moveq   #0,d6
        moveq   #0,d0
        lea     ED_DIV_SIZES.l,a0
.dr_l:  cmp.w   ED_CUR_DIV.l,d0
        beq.s   .dr_g
        add.w   (a0)+,d6
        addq.w  #1,d0
        bra.s   .dr_l
.dr_g:  move.w  (a0),d7
        rts

ed_draw_num:
        movem.l d0/a2-a3,-(sp)
        move.w  d0,-(sp)
        move.w  d3,d0
        lea     -$2f94(a4),a2
        jsr     -$7f86(a4)
        movea.l a2,a3
        move.w  (sp)+,d0
        jsr     l92_draw_str.l
        movem.l (sp)+,d0/a2-a3
        rts

ed_mult_to_idx:
        lea     ed_mult_tbl(pc),a0
        moveq   #0,d0
.mi_l:  cmp.w   (a0)+,d1
        beq.s   .mi_r
        addq.w  #1,d0
        cmpi.w  #10,d0
        blt.s   .mi_l
        moveq   #0,d0
.mi_r:  rts

; Silent etv_critic ($0404.w) for safe floppy Export/Import probing
ed_install_silent_critic:
        movem.l d0/a0,-(sp)
        clr.l   -(sp)
        move.w  #$20,-(sp)              ; Super(0)
        trap    #1
        addq.l  #6,sp
        move.l  $0404.w,ed_saved_critic
        move.l  #ed_silent_crit_fn,$0404.w
        move.l  d0,-(sp)
        move.w  #$20,-(sp)
        trap    #1
        addq.l  #6,sp
        movem.l (sp)+,d0/a0
        rts

ed_restore_critic:
        movem.l d0/a0,-(sp)
        clr.l   -(sp)
        move.w  #$20,-(sp)
        trap    #1
        addq.l  #6,sp
        move.l  ed_saved_critic(pc),$0404.w
        move.l  d0,-(sp)
        move.w  #$20,-(sp)
        trap    #1
        addq.l  #6,sp
        movem.l (sp)+,d0/a0
        rts

ed_silent_crit_fn:
        move.w  4(sp),d0                ; return error code silently (no TOS alert!)
        ext.l   d0
        rts

ed_saved_critic: dc.l   0

; ===========================================================================
; PALETTE, TABLES & STRINGS
; ===========================================================================
ed_palette:
        dc.w    $0000,$0013,$0025,$0037,$0777,$0555,$0600,$0730
        dc.w    $0051,$0036,$0057,$0770,$0625,$0404,$0321,$0567

ed_mult_tbl:
        dc.w    1, 2, 5, 10, 50, 100, 200, 500, 1000, 2000

; Map KO2 20 colours (0..19) -> ed_palette index (0..15)
ed_ko2_pal_map:
        dc.b    1, 2, 10, 15, 4, 5, 5, 0, 6, 6
        dc.b    6, 7, 11, 12, 12, 13, 8, 8, 9, 9

ed_bi_fnames:
        dc.b    "LG_ENG.BIN",0,0
        dc.b    "LG_SCO.BIN",0,0
        dc.b    "LG_ITA.BIN",0,0
        dc.b    "LG_ESP.BIN",0,0

ed_cst_fnames:
        dc.b    "LG_CST1.BIN",0
        dc.b    "LG_CST2.BIN",0
        dc.b    "LG_CST3.BIN",0
        dc.b    "LG_CST4.BIN",0

ed_cst_paths:
        dc.b    "FILES",92,"LG_CST1.BIN",0
        dc.b    "FILES",92,"LG_CST2.BIN",0
        dc.b    "FILES",92,"LG_CST3.BIN",0
        dc.b    "FILES",92,"LG_CST4.BIN",0

ed_bi_names:
        dc.b    "ENGLAND",0,0,0,0,0,0,0,0,0
        dc.b    "SCOTLAND",0,0,0,0,0,0,0,0
        dc.b    "ITALY",0,0,0,0,0,0,0,0,0,0,0
        dc.b    "SPAIN",0,0,0,0,0,0,0,0,0,0,0

ed_bi_flags:
        dc.b    2, 4, 6, 6              ; ENG: Cross white/red
        dc.b    3, 9, 4, 4              ; SCO: Saltire blue/white
        dc.b    1, 8, 4, 6              ; ITA: V-Tri green/white/red
        dc.b    0, 6, 11, 6             ; ESP: H-Tri red/yellow/red

ed_imp_wilds:
        dc.b    "A:",92,"*.PMN",0,0,0,0,0,0
        dc.b    "B:",92,"*.PMN",0,0,0,0,0,0
        dc.b    "*.PMN",0,0,0,0,0,0,0,0,0

ed_hub_btns:
        dc.b    "1. IDENTITY & FLAG",0
        dc.b    "2. LEAGUE & CURR",0
        dc.b    "3. CLUBS & KITS",0
        dc.b    "4. SURNAME POOL",0
        dc.b    "5. SLOTS & CLONE",0
        dc.b    "6. EXPORT / IMPORT",0

ed_s1_lbls:
        dc.b    "COUNTRY NAME:",0
        dc.b    "CUP NAME:",0
        dc.b    "DIVISION 1:",0
        dc.b    "DIVISION 2:",0
        dc.b    "DIVISION 3:",0
        dc.b    "DIVISION 4:",0

ed_flag_names:
        dc.b    "H-TRICOLOUR  ",0
        dc.b    "V-TRICOLOUR  ",0
        dc.b    "CROSS        ",0
        dc.b    "SALTIRE      ",0
        dc.b    "BICOLOUR     ",0
        dc.b    "NORDIC CROSS ",0

ed_promo_names:
        dc.b    "STD 3 UP/DN  ",0
        dc.b    "SCOTLAND 3D  ",0
        dc.b    "PARALLEL C1  ",0

ed_ksty_names:
        dc.b    "PLAIN    ",0
        dc.b    "STRIPES  ",0
        dc.b    "HOOPS    ",0
        dc.b    "SLEEVES  ",0
        dc.b    "SHOULDER ",0
        dc.b    "SASH     ",0

ed_tpl_names:
        dc.b    "CLONE ENGLAND",0
        dc.b    "CLONE SCOTLAND",0
        dc.b    "CLONE ITALY",0
        dc.b    "CLONE SPAIN",0

ed_ei_btns:
        dc.b    "EXPORT TO A:",0
        dc.b    "IMPORT FROM A:",0
        dc.b    "EXPORT TO B:",0
        dc.b    "IMPORT FROM B:",0
        dc.b    "EXPORT TO HD",0
        dc.b    "IMPORT FROM HD",0

ed_str_hub_hdr: dc.b    "CUSTOM NATION EDITOR v1.5.3",0
ed_str_slot_p:  dc.b    "SLOT ",0
ed_str_clb_d:   dc.b    " CLUBS  DIVS:",0
ed_str_cur_lbl: dc.b    "CURR:",0
ed_str_x:       dc.b    "x",0
ed_str_dirty:   dc.b    "*UNSAVED*",0
ed_str_save_b:  dc.b    "SAVE NOW (S)",0
ed_str_exit_b:  dc.b    "EXIT (ESC)",0
ed_str_back_b:  dc.b    "BACK (ESC)",0
ed_str_s1_hdr:  dc.b    "1. IDENTITY & FLAG DESIGNER",0
ed_str_fl_ctl:  dc.b    "CLICK STYLE OR COLOURS 1-3:",0
ed_str_s2_hdr:  dc.b    "2. LEAGUE STRUCTURE & CURRENCY",0
ed_str_ndiv:    dc.b    "DIVISIONS (3/4):",0
ed_str_dsize:   dc.b    "DIV   CLUBS:",0
ed_str_promo:   dc.b    "PROMO MODE:",0
ed_str_xwk:     dc.b    "DEADLINE WEEK:",0
ed_str_csym:    dc.b    "CURRENCY SYM:",0
ed_str_cmul:    dc.b    "EXCH RATE (x):",0
ed_str_chg:     dc.b    "CHANGE",0
ed_str_minus:   dc.b    "-",0
ed_str_plus:    dc.b    "+",0
ed_str_s3_hdr:  dc.b    "3. CLUBS (CLICK NAME) & KITS [K]",0
ed_str_k:       dc.b    "K",0
ed_str_home_k:  dc.b    "HOME KIT",0
ed_str_away_k:  dc.b    "AWAY KIT",0
ed_str_ksty:    dc.b    "STYLE:",0
ed_str_kc1:     dc.b    "SHIRT COL:",0
ed_str_kc2:     dc.b    "TRIM COL:",0
ed_str_sw_ha:   dc.b    "SWITCH HOME / AWAY",0
ed_str_s4_hdr:  dc.b    "4. SURNAMES (CLICK TO EDIT) PG",0
ed_str_prev:    dc.b    "< PREV",0
ed_str_next:    dc.b    "NEXT >",0
ed_str_seed:    dc.b    "SEED SURNAMES",0
ed_str_s5_hdr:  dc.b    "5. CUSTOM SLOTS (1-4) & CLONE",0
ed_str_clone_h: dc.b    "CLONE TEMPLATE INTO ACTIVE SLOT:",0
ed_str_s6_hdr:  dc.b    "6. SHAREABLE .PMN EXPORT / IMPORT",0
ed_str_ei_sub:  dc.b    "WRITE TO BLANK DISK OR HD FILES",92,0
ed_str_ins_dk:  dc.b    "INSERT BLANK DISK & PRESS KEY",0
ed_str_ins_imp: dc.b    "INSERT PACK DISK & PRESS KEY",0
ed_str_custdir: dc.b    "CUSTOM",0
ed_str_dummy_x: dc.b    "X",0
ed_str_custpre: dc.b    "CUSTOM",92,0
ed_str_exp_ok:  dc.b    "EXPORTED .PMN PACK OK!",0
ed_str_imp_ok:  dc.b    "IMPORTED INTO ACTIVE SLOT!",0
ed_str_no_pmn:  dc.b    "NO .PMN FILES FOUND!",0
ed_str_imp_hdr: dc.b    "SELECT .PMN NATION TO IMPORT:",0
ed_str_saved:   dc.b    "SAVED TO CUSTOM SLOT!",0
ed_str_io_err:  dc.b    "DISK ERROR - CHECK MEDIA!",0
ed_str_empty:   dc.b    "(EMPTY)",0
ed_str_cur:     dc.b    "_",0
ed_str_anykey:  dc.b    "Click or Press Key",0
ed_str_unsaved: dc.b    "UNSAVED CHANGES IN SLOT!",0
ed_str_ync:     dc.b    "[Y] Save  [N] Discard  [Esc] Stay",0
                even
pmedit_end:
