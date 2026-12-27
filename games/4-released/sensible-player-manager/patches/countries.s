; ---------------------------------------------------------------------------
; Player Manager v1.2 — Multi-Country 1989-90 League Engine
;   - 4 Countries: England (92 clubs, 4 divs), Scotland (38 clubs, 3 divs),
;     Italy (74 clubs, Serie A/B + parallel C1/A & C1/B -> Serie B),
;     Spain (80 clubs, 4 divs).
;   - External 2-3 KB country data packs (FILES/LG_ENG/SCO/ITA/ESP.BIN)
;     loaded into a persistent 5 KB Malloc buffer (lg_pack_ptr).
;   - Native ST Low 2x2 Flag Country Picker on New Game.
;   - O(1) localized Division/Cup labels & 183-surname tables ($018a34).
;   - Authentic 1990 currency scaling: £ (K/M), L. x2000 (M/B), Pta x200 (K/M).
;   - Savegame country ID persistence at -$24c4(a4) (0=ENG,1=SCO,2=ITA,3=ESP).
; ---------------------------------------------------------------------------

; Header offsets inside LG_xxx.BIN (lg_pack_ptr)
LG_ID           equ     $00             ; .w (0=ENG,1=SCO,2=ITA,3=ESP)
LG_NUM_DIVS     equ     $02             ; .w (4 or 3)
LG_TOTAL_TEAMS  equ     $04             ; .w (92, 38, 74, 80)
LG_DIV_SIZES    equ     $06             ; 4 x .w
LG_DIV_CYCLES   equ     $0e             ; 4 x .b (2,2,2,2 or 4,3,3,0)
LG_QUOTAS       equ     $12             ; 16 x .b
LG_SQUAD_DIV    equ     $22             ; 16 x .b
LG_MAX_WEEKS    equ     $32             ; .w
LG_DIV1_WEEKS   equ     $34             ; .w
LG_HALF_WEEKS   equ     $36             ; .w
LG_XFER_WEEKS   equ     $38             ; .w
LG_CUP_WEEKS    equ     $3a             ; 6 x .b
LG_PROMO_MODE   equ     $40             ; .b (0=3up/dn, 1=SCO, 2=ITA parallel C1)
LG_CURR_MODE    equ     $41             ; .b (0=GBP, 1=ITL x2000, 2=ESP x200)
LG_CUP_R0_ST    equ     $42             ; .b
LG_CUP_R0_POOL  equ     $43             ; .b
LG_CUP_R0_PICK  equ     $44             ; .b
LG_CUP_R1_POOL  equ     $45             ; .b
LG_CUP_R1_PICK  equ     $46             ; .b
LG_EXT_FLAGS    equ     $47             ; .b (bit 0 = 1: v1.5 custom header at $90..$af)
LG_OFF_NAMES    equ     $48             ; .w
LG_OFF_KITS1    equ     $4a             ; .w
LG_OFF_KITS2    equ     $4c             ; .w
LG_OFF_SURNAMES equ     $4e             ; .w
LG_DIV_LABELS   equ     $50             ; 4 x 12 bytes
LG_CUP_NAME     equ     $80             ; 16 bytes
LG_C_NAME       equ     $90             ; 16 bytes custom country name (v1.5)
LG_C_FLAG       equ     $a0             ; 4 bytes (style 0..5, col1, col2, col3)
LG_C_CURR_SYM   equ     $a4             ; 4 bytes NUL-terminated custom currency symbol
LG_C_CURR_MULT  equ     $a8             ; .w custom currency multiplier vs £1K

PM_COUNTRY_OFF  equ     -$24c4          ; .w persisted in savegames (0=ENG backward-compat!)

; ---------------------------------------------------------------------------
; Install v1.2 hooks (called from reapply_pm_hooks at boot & after KO2 match)
; ---------------------------------------------------------------------------
init_countries_12:
        ; Hook $018a34 (get_string) -> get_string_12
        move.w  #$4ef9,$018a34.l
        move.l  #get_string_12,$018a36.l
        ; Hook $014a8c (promotion/relegation) -> promo_releg_12
        move.w  #$4ef9,$014a8c.l
        move.l  #promo_releg_12,$014a8e.l
        ; Hook $014608 (end of load_game) -> post_load_country_12
        move.w  #$4ef9,$014608.l
        move.l  #post_load_country_12,$01460a.l
        ; Hook $0172d6 (Finances money cell) -> fmt_finances_12
        move.w  #$4ef9,$0172d6.l
        move.l  #fmt_finances_12,$0172d8.l
        ; Hook $017b9c (widget num+suffix formatter) -> fmt_widget_num_12
        move.w  #$4ef9,$017b9c.l
        move.l  #fmt_widget_num_12,$017b9e.l

        ; Install v1.3 1-4 Player Hotseat hooks & v1.4 Squad & Season hooks!
        bsr.w   hs_init_13
        bsr.w   v14_init_14

        ; If returning from a KO2 match (lg_pack_ptr already loaded in RAM!), re-apply
        ; active country's patches to freshly reloaded PMCODE.BIN (zero disk I/O!).
        tst.l   lg_pack_ptr
        beq.s   .ic_ret
        move.w  cur_country_id(pc),d0
        moveq   #0,d1
        bsr.s   apply_country_pack
.ic_ret:
        rts

; ---------------------------------------------------------------------------
; apply_country_pack(d0.w = country_id 0..3, d1.w = reset_teams 0/1)
; Loads FILES/LG_xxx.BIN into lg_pack_ptr and configures all PM tables/loops.
; ---------------------------------------------------------------------------
apply_country_pack:
        movem.l d0-d7/a0-a6,-(sp)
        move.w  d0,d6                   ; d6 = country_id (0..7)
        move.w  d1,d7                   ; d7 = reset_teams (0/1)
        cmpi.w  #7,d6
        bls.s   .cid_ok
        moveq   #0,d6
.cid_ok:
        ; Allocate 5,120-byte persistent pack buffer once via GEMDOS Malloc
        tst.l   lg_pack_ptr
        bne.s   .buf_ok
        move.l  #5120,-(sp)
        move.w  #$48,-(sp)
        trap    #1
        addq.l  #6,sp
        tst.l   d0
        ble.w   .acp_done
        move.l  d0,lg_pack_ptr
.buf_ok:
        ; Load FILES/LG_xxx.BIN via PP HD mode ($6946) + load_hd_file, then restore PRD mode ($6942)!
        ; Skip disk read if this exact country pack is already resident in lg_pack_ptr.
        movea.l lg_pack_ptr(pc),a1
        tst.b   lg_pack_loaded
        beq.s   .do_ld
        cmp.w   LG_ID(a1),d6
        beq.s   .ld_ok
.do_ld:
        jsr     $006946.w               ; PP set_hd_mode ($6cba = 7)
        move.w  d6,d0
        mulu.w  #12,d0
        lea     lg_filenames(pc),a0
        adda.w  d0,a0
        movea.l lg_pack_ptr(pc),a1
        move.l  #5120,d0
        jsr     load_hd_file.l
        move.l  d0,-(sp)
        jsr     $006942.w               ; PP set_prd_mode ($6cba = 0)
        move.l  (sp)+,d0
        tst.l   d0
        bgt.s   .ld_set
        ; Missing custom pack (4..7) -> gracefully fall back to England (0)!
        tst.w   d6
        beq.w   .acp_done
        moveq   #0,d6
        bra.s   .do_ld
.ld_set:
        st      lg_pack_loaded
.ld_ok:

        movea.l lg_pack_ptr(pc),a5      ; a5 = loaded country pack header
        move.w  LG_ID(a5),cur_country_id
        move.w  LG_NUM_DIVS(a5),cur_num_divs
        move.w  LG_TOTAL_TEAMS(a5),cur_total_teams
        move.b  LG_PROMO_MODE(a5),cur_promo_mode
        move.b  LG_CURR_MODE(a5),cur_curr_mode

        ; 1. Division sizes -> $0225e8 (-$70b2(a4))
        lea     LG_DIV_SIZES(a5),a0
        lea     $0225e8.l,a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+

        ; 2. Bucket quotas -> $021978 (-$7d22(a4)) (16 bytes)
        lea     LG_QUOTAS(a5),a0
        lea     $021978.l,a1
        moveq   #3,d0
.cp_qt: move.l  (a0)+,(a1)+
        dbra    d0,.cp_qt

        ; 3. Expand squad_by_div -> lg_pack_ptr + 4096 (total_teams x 4 bytes)
        lea     4096(a5),a1
        moveq   #0,d2                   ; div 0..3
.sq_dv: move.w  d2,d0
        add.w   d0,d0
        move.w  LG_DIV_SIZES(a5,d0.w),d1
        beq.s   .sq_nx
        subq.w  #1,d1
        move.w  d2,d0
        lsl.w   #2,d0
        move.l  LG_SQUAD_DIV(a5,d0.w),d3
.sq_cp: move.l  d3,(a1)+
        dbra    d1,.sq_cp
.sq_nx: addq.w  #1,d2
        cmpi.w  #4,d2
        blt.s   .sq_dv

        ; 4. Patch all 12 team-count loops in PMCODE.BIN
        move.w  LG_TOTAL_TEAMS(a5),d0
        move.w  d0,$010a48.l            ; initial squad assignment (cmpi.w #N,d7)
        subq.w  #1,d0                   ; N - 1 for dbra
        ori.w   #$7e00,d0               ; moveq #(N-1),d7
        lea     lg_loop_sites(pc),a0
        moveq   #10,d1                  ; 11 moveq #N-1,d7 sites
.pt_lp: movea.l (a0)+,a1
        move.w  d0,(a1)
        dbra    d1,.pt_lp

        ; 5. Patch division boundaries for boot team init ($0101c6..$0101f0)
        move.w  LG_DIV_SIZES(a5),d0
        move.w  d0,$0101c6.l
        add.w   LG_DIV_SIZES+2(a5),d0
        move.w  d0,$0101d4.l
        add.w   LG_DIV_SIZES+4(a5),d0
        move.w  d0,$0101e2.l
        add.w   LG_DIV_SIZES+6(a5),d0
        move.w  d0,$0101f0.l

        ; 6. Patch season week thresholds
        move.w  LG_MAX_WEEKS(a5),d0
        move.w  d0,$0112e4.l
        move.w  d0,$0117ac.l
        move.w  d0,$01181e.l
        ; $0119d0 is hooked by v14_tr_deadline_chk (uses $0123a6 LG_XFER_WEEKS!)
        move.w  d0,$011e14.l
        move.w  LG_DIV1_WEEKS(a5),$012a4c.l
        move.w  LG_HALF_WEEKS(a5),$012db4.l
        move.w  LG_XFER_WEEKS(a5),d0
        move.w  d0,$0123a6.l
        move.w  d0,$016fa4.l

        ; 7. Cup weeks -> $0219e9 (-$7cb1(a4)) (6 bytes)
        lea     LG_CUP_WEEKS(a5),a0
        lea     $0219e9.l,a1
        moveq   #5,d0
.cp_cw: move.b  (a0)+,(a1)+
        dbra    d0,.cp_cw

        ; 8. Update 4 division base team pointers -$2e94..-$2e88(a4) (if team array allocated)
        move.l  $02969a-$2e94.l,d0
        beq.s   .acp_done
        movea.l d0,a2                   ; base = div 0 ptr
        lea     $02969a-$2e94.l,a3
        move.l  a2,(a3)+                ; div 0
        move.w  LG_DIV_SIZES(a5),d1
        mulu.w  #$64,d1
        adda.l  d1,a2
        move.l  a2,(a3)+                ; div 1
        move.w  LG_DIV_SIZES+2(a5),d1
        mulu.w  #$64,d1
        adda.l  d1,a2
        move.l  a2,(a3)+                ; div 2
        move.w  LG_DIV_SIZES+4(a5),d1
        mulu.w  #$64,d1
        adda.l  d1,a2
        move.l  a2,(a3)+                ; div 3

        ; 9. If New Game (reset_teams != 0): store country ID, set Player 1 Tier 3 club & init all team structs!
        tst.w   d7
        beq.s   .acp_done
        move.w  cur_country_id(pc),$02969a+PM_COUNTRY_OFF.l
        move.l  $02969a-$2e8c.l,$02969a-$2e78.l ; Player 1 starts at Tier 3 club #0!
        jsr     reset_team_names_92.l

.acp_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

lg_loop_sites:
        dc.l    $01236c,$012388,$012a20,$012f80,$014462,$0144da
        dc.l    $0149e2,$01746c,$0174ae,$017532,$01756a

; ---------------------------------------------------------------------------
; Post-Load Savegame Hook ($014608): restore country pack from -$24c4(a4)
; ---------------------------------------------------------------------------
post_load_country_12:
        move.l  a2,-$2e78(a4)           ; original $014608 instruction
        move.w  PM_COUNTRY_OFF(a4),d0
        moveq   #0,d1                   ; keep savegame's team structs!
        bsr.w   apply_country_pack
        cmpi.b  #1,hs_num_players
        ble.s   .plc_ok
        moveq   #0,d0
        move.b  hs_cur_p(pc),d0
        bsr.w   hs_load_player          ; restore exact saved hotseat player context!
.plc_ok:
        moveq   #-1,d0                  ; original $01460c: return success!
        rts

; ---------------------------------------------------------------------------
; O(1) Localized get_string Hook ($018a34)
;   - str[3]        ("The Cup")      -> localized cup name
;   - str[24..27]   ("Division 1-4") -> localized division labels
;   - str[400..582] (183 surnames)   -> country-specific 1990 surname table!
; ---------------------------------------------------------------------------
get_string_12:
        move.l  d0,-(sp)
        tst.l   lg_pack_ptr
        beq.s   .gs_orig
        movea.l lg_pack_ptr(pc),a2
        cmpi.w  #3,d0
        beq.s   .gs_cup
        cmpi.w  #24,d0
        blt.s   .gs_orig
        cmpi.w  #27,d0
        ble.s   .gs_div
        cmpi.w  #400,d0
        blt.s   .gs_orig
        cmpi.w  #582,d0
        bgt.s   .gs_orig
        ; O(1) surname lookup in lg_pack_ptr + off_surnames
        subi.w  #400,d0
        add.w   d0,d0
        adda.w  LG_OFF_SURNAMES(a2),a2
        move.w  (a2,d0.w),d0
        adda.w  d0,a2
        move.l  (sp)+,d0
        rts
.gs_cup:
        lea     LG_CUP_NAME(a2),a2
        move.l  (sp)+,d0
        rts
.gs_div:
        subi.w  #24,d0
        mulu.w  #12,d0
        lea     LG_DIV_LABELS(a2,d0.w),a2
        move.l  (sp)+,d0
        rts
.gs_orig:
        lsl.w   #1,d0
        lea     -$2474(a4),a2
        jmp     $018a3c.l

; ---------------------------------------------------------------------------
; Multi-Country Promotion & Relegation ($014a8c)
;   promo_mode == 0 (ENG/ESP): 3 up/dn across Div 0<->1, 1<->2, 2<->3
;   promo_mode == 1 (SCO):     1 up/dn Prem<->D1, 2 up/dn D1<->D2
;   promo_mode == 2 (ITA):     4 up/dn A<->B; B ranks 16,17 <-> C1/A 0,1;
;                              B ranks 18,19 <-> C1/B 0,1!
; ---------------------------------------------------------------------------
promo_releg_12:
        movem.l d0-d7/a0-a3/a5-a6,-(sp)
        move.b  cur_promo_mode(pc),d0
        cmpi.b  #1,d0
        beq.s   .pr_sco
        cmpi.b  #2,d0
        beq.s   .pr_ita

        ; Mode 0 (ENG & ESP): 3 up / 3 down between Div 2<->3, 1<->2, 0<->1
        moveq   #2,d7
.p0_dv: moveq   #2,d6                   ; 3 clubs (d6 = 2, 1, 0)
.p0_lp: move.w  d7,d0
        move.w  d7,d1
        addq.w  #1,d1
        move.w  d6,d2
        move.w  d6,d3
        bsr.s   .pr_swap_pair
        dbra    d6,.p0_lp
        dbra    d7,.p0_dv
        bra.s   .pr_done

.pr_sco:
        ; Mode 1 (SCO, 3 divs): 2 up/dn D1<->D2, 1 up/dn Prem<->D1
        lea     pr_sco_tbl(pc),a0
        bra.s   .pr_run_tbl
.pr_ita:
        ; Mode 2 (ITA): B bottom 4 <-> C1/B top 2 + C1/A top 2; A bottom 4 <-> B top 4!
        lea     pr_ita_tbl(pc),a0
.pr_run_tbl:
        moveq   #0,d0
        move.b  (a0)+,d0
        bmi.s   .pr_done
        moveq   #0,d1
        move.b  (a0)+,d1
        moveq   #0,d2
        move.b  (a0)+,d2
        moveq   #0,d3
        move.b  (a0)+,d3
        move.l  a0,-(sp)
        bsr.s   .pr_swap_pair
        movea.l (sp)+,a0
        bra.s   .pr_run_tbl

.pr_done:
        movem.l (sp)+,d0-d7/a0-a3/a5-a6
        rts

; Helper: swap (hi_div=d0, bottom_offset=d2) with (lo_div=d1, top_rank=d3) via PM's $014b14!
.pr_swap_pair:
        movem.l d0-d7/a0-a3/a5-a6,-(sp)
        lea     -$2e94(a4),a2
        lea     -$70b2(a4),a3
        ; Find relegated club a1 in hi_div (rank = div_size[hi] - 1 - d2)
        move.w  d0,d4
        add.w   d4,d4
        move.w  (a3,d4.w),d5
        subq.w  #1,d5
        sub.w   d2,d5                   ; target rank in hi_div
        add.w   d4,d4
        movea.l (a2,d4.w),a0
        move.w  d5,d2
        jsr     $014ba4.l               ; a0 = relegated club
        movea.l a0,a1
        ; Find promoted club a0 in lo_div (rank = d3)
        move.w  d1,d4
        lsl.w   #2,d4
        movea.l (a2,d4.w),a0
        move.w  d3,d2
        jsr     $014ba4.l               ; a0 = promoted club
        ; Jump into PM's native swap+morale+news+overdraft+player-club-ID routine!
        ; (Note: $014b14 pops our movem.l d0-d7/a0-a3/a5-a6 and rts!)
        jmp     $014b14.l

pr_sco_tbl:
        dc.b    1,2,0,0, 1,2,1,1, 0,1,0,0, -1
pr_ita_tbl:
        dc.b    1,3,0,0, 1,3,1,1, 1,2,2,0, 1,2,3,1
        dc.b    0,1,0,0, 0,1,1,1, 0,1,2,2, 0,1,3,3, -1
        even

; ---------------------------------------------------------------------------
; Localized Currency Formatting (Finances $0172d6 & Widget 'K' $017b9c)
;   Internal PM money unit = £1,000 (signed 16-bit in Finances, unsigned in widgets)
;   - Mode 0 (ENG/SCO £ x1):     £150K, £1.2M
;   - Mode 1 (ITA L. x2000):     L.10M, L.500M, L.2.0B
;   - Mode 2 (ESP Pta x200):     200K..800K, 1.0M, 50M, 200M
; ---------------------------------------------------------------------------
fmt_finances_12:
        movem.l d0-d7/a0-a3/a5-a6,-(sp)
        lea     -$2f94(a4),a2
        bsr.s   fmt_money_str_12        ; format signed d0.w (£K) into (a2)
        move.w  d1,d0                   ; widget ID
        jsr     $017f3a.l
        lea     -$2f94(a4),a3
        jsr     $017b14.l
        movem.l (sp)+,d0-d7/a0-a3/a5-a6
        rts

fmt_widget_num_12:
        ; Check if suffix a3 == -$7cb5(a4) ("K" -> money in £1,000s!)
        movem.l d0-d2/d7/a0-a3,-(sp)
        lea     -$7cb5(a4),a0
        cmpa.l  a0,a3
        bne.s   .fwn_orig
        move.w  d0,d7                   ; save widget ID
        move.w  d1,d0                   ; value in £K
        lea     -$313a(a4),a2
        bsr.s   fmt_money_str_12
        movea.l a2,a3
        move.w  d7,d0
        jsr     $017f3a.l
        move.l  a2,d0
        beq.s   .fwn_ex
        jsr     $0180c8.l
        jsr     $017b14.l
.fwn_ex:
        movem.l (sp)+,d0-d2/d7/a0-a3
        rts
.fwn_orig:
        ; Fall through to original $017ba2 (stack frame + d7 match $017b9c..$017ba1!)
        move.w  d0,d7
        jmp     $017ba2.l

; fmt_money_str_12(d0.w = signed £K, a2 = dst buf) — preserves a2
fmt_money_str_12:
        movem.l d0-d4/a0-a2,-(sp)
        movea.l a2,a0                   ; write cursor
        tst.w   d0
        bpl.s   .fm_pos
        move.b  #'-',(a0)+
        neg.w   d0
.fm_pos:
        moveq   #0,d2
        move.w  d0,d2                   ; d2.l = abs value in £K (0..32767)
        move.b  cur_curr_mode(pc),d3
        cmpi.b  #1,d3
        beq.s   .fm_ita
        cmpi.b  #2,d3
        beq.w   .fm_esp
        cmpi.b  #3,d3
        beq.w   .fm_cst

        ; --- Mode 0: GBP (£) x1 ---
        move.b  #$9c,(a0)+              ; Atari ST £ glyph
        tst.w   d2
        beq.w   .fm_zero
        cmpi.w  #1000,d2
        bge.s   .fm_gbp_m
        move.w  d2,d0
        bsr.w   fm_put_u16
        move.b  #'K',(a0)+
        bra.w   .fm_nul
.fm_gbp_m:
        ; d2 >= 1000 (£1.0M+): whole = d2/1000, tenths = (d2%1000)/100
        divu.w  #1000,d2
        move.w  d2,d0
        bsr.w   fm_put_u16
        swap    d2
        ext.l   d2
        divu.w  #100,d2
        tst.w   d2
        beq.s   .fm_gm_s
        move.b  #'.',(a0)+
        addi.b  #'0',d2
        move.b  d2,(a0)+
.fm_gm_s:
        move.b  #'M',(a0)+
        bra.w   .fm_nul

.fm_ita:
        ; --- Mode 1: Italian Lire (L.) x2000 (1 £K = L.2M!) ---
        move.b  #'L',(a0)+
        move.b  #'.',(a0)+
        tst.w   d2
        beq.w   .fm_zero
        add.l   d2,d2                   ; d2 = millions of Lire (2..65534)
        cmpi.l  #1000,d2
        bge.s   .fm_ita_b
        move.w  d2,d0
        bsr.w   fm_put_u16
        move.b  #'M',(a0)+
        bra.w   .fm_nul
.fm_ita_b:
        ; >= 1000M -> billions (L.1.5B)
        divu.w  #1000,d2
        move.w  d2,d0
        bsr.w   fm_put_u16
        swap    d2
        ext.l   d2
        divu.w  #100,d2
        tst.w   d2
        beq.s   .fm_ib_s
        move.b  #'.',(a0)+
        addi.b  #'0',d2
        move.b  d2,(a0)+
.fm_ib_s:
        move.b  #'B',(a0)+
        bra.w   .fm_nul

.fm_esp:
        ; --- Mode 2: Spanish Pesetas (P) x200 (1 £K = 200K Pta = 0.2M Pta!) ---
        move.b  #'P',(a0)+
        tst.w   d2
        beq.w   .fm_zero
        cmpi.w  #5,d2
        bge.s   .fm_esp_m
        mulu.w  #200,d2                 ; 200K, 400K, 600K, 800K
        move.w  d2,d0
        bsr.w   fm_put_u16
        move.b  #'K',(a0)+
        bra.w   .fm_nul
.fm_esp_m:
        ; d2 >= 5 -> millions (d2 / 5, remainder * 2 tenths!)
        divu.w  #5,d2
        move.w  d2,d0
        bsr.w   fm_put_u16
        cmpi.w  #100,d0                 ; if >= 100M, skip decimal to keep compact!
        bge.s   .fm_em_s
        swap    d2
        tst.w   d2
        beq.s   .fm_em_s
        add.w   d2,d2                   ; rem*2 = tenths (2,4,6,8)
        move.b  #'.',(a0)+
        addi.b  #'0',d2
        move.b  d2,(a0)+
.fm_em_s:
        move.b  #'M',(a0)+
        bra.w   .fm_nul

.fm_cst:
        ; --- Mode 3 (v1.5 Custom Nation): LG_C_CURR_SYM ($a4) + LG_C_CURR_MULT ($a8) ---
        movea.l lg_pack_ptr(pc),a2
        ; Copy 1..3 symbol chars (fallback '$' if empty)
        lea     LG_C_CURR_SYM(a2),a1
        tst.b   (a1)
        bne.s   .fc_cp
        move.b  #'$',(a0)+
        bra.s   .fc_sy0
.fc_cp: moveq   #2,d3                   ; max 3 chars
.fc_cl: move.b  (a1)+,d0
        beq.s   .fc_sy0
        move.b  d0,(a0)+
        dbra    d3,.fc_cl
.fc_sy0:
        tst.w   d2
        beq.s   .fm_zero
        move.w  LG_C_CURR_MULT(a2),d3
        bne.s   .fc_m1
        moveq   #1,d3
.fc_m1: mulu.w  d3,d2                   ; d2.l = value in custom-K (0..65,534,000)
        cmpi.l  #1000,d2
        bge.s   .fc_mb
        move.w  d2,d0
        bsr.s   fm_put_u16
        move.b  #'K',(a0)+
        bra.s   .fm_nul
.fc_mb:
        ; Divide by 1000 -> quotient = custom-M (1..65,534, always fits 16-bit!), rem = 0..999
        divu.w  #1000,d2
        cmpi.w  #1000,d2
        bge.s   .fc_b
        move.w  d2,d0
        bsr.s   fm_put_u16
        cmpi.w  #100,d0
        bge.s   .fc_ms
        swap    d2
        ext.l   d2
        divu.w  #100,d2
        tst.w   d2
        beq.s   .fc_ms
        move.b  #'.',(a0)+
        addi.b  #'0',d2
        move.b  d2,(a0)+
.fc_ms: move.b  #'M',(a0)+
        bra.s   .fm_nul
.fc_b:
        andi.l  #$ffff,d2               ; millions (1000..65534) -> billions
        divu.w  #1000,d2
        move.w  d2,d0
        bsr.s   fm_put_u16
        swap    d2
        ext.l   d2
        divu.w  #100,d2
        tst.w   d2
        beq.s   .fc_bs
        move.b  #'.',(a0)+
        addi.b  #'0',d2
        move.b  d2,(a0)+
.fc_bs: move.b  #'B',(a0)+
        bra.s   .fm_nul

.fm_zero:
        move.b  #'0',(a0)+
.fm_nul:
        clr.b   (a0)
        movem.l (sp)+,d0-d4/a0-a2
        rts

; Append unsigned d0.w (0..65535) decimal digits to (a0)+
fm_put_u16:
        movem.l d0-d1/a2,-(sp)
        movea.l a0,a2
        jsr     -$7f86(a4)              ; PM itoa(d0.w) -> (a2)
.fpu_e: tst.b   (a0)+
        bne.s   .fpu_e
        subq.l  #1,a0
        movem.l (sp)+,d0-d1/a2
        rts

; ---------------------------------------------------------------------------
; New Game Flag Country Picker (hooked at $0105c4 via new_game_reset_92!)
; Returns d0.w = 0..3 (chosen country) or -1 (cancelled -> back to scr3.men)
; ---------------------------------------------------------------------------
country_picker_12:
        movem.l d1-d7/a0-a3/a5-a6,-(sp)
        ; Cache ui_logbase & hold mouse hidden across full screen draw
        move.w  #3,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,ui_logbase
        tst.b   ui_mouse_held
        bne.s   .cp_mh
        st      ui_mouse_held
        jsr     -$7f26(a4)
.cp_mh:
        ; Disable existing scr3.men widget IDs (keep list non-NULL for $017eee!)
        movea.l -$3166(a4),a2
.cp_dw: move.l  a2,d0
        beq.s   .cp_dwd
        clr.w   $10(a2)
        movea.l (a2),a2
        bra.s   .cp_dw
.cp_dwd:
        ; Set dedicated 16-colour flag palette + Vsync
        pea     cp_palette(pc)
        move.w  #6,-(sp)
        trap    #14
        addq.l  #6,sp
        move.w  #$25,-(sp)
        trap    #14
        addq.l  #2,sp

.cp_redraw:
        ; Fill background (col 0) & outer cyan frame (col 15)
        moveq   #0,d0
        moveq   #0,d1
        move.w  #319,d2
        move.w  #199,d3
        moveq   #0,d4
        jsr     l92_fill_rect.l

        ; Title banner: x=36..283, y=6..21 (white border col 4, navy fill col 1)
        moveq   #36,d0
        moveq   #6,d1
        move.w  #283,d2
        moveq   #21,d3
        moveq   #4,d4
        jsr     l92_fill_rect.l
        moveq   #37,d0
        moveq   #7,d1
        move.w  #282,d2
        moveq   #20,d3
        moveq   #1,d4
        jsr     l92_fill_rect.l
        lea     cp_str_title(pc),a3
        moveq   #97,d0
        moveq   #11,d1
        moveq   #11,d2                  ; bright yellow
        jsr     l92_draw_str.l

        ; Draw 4 Country Cards (2x2 grid):
        ;   Card 0 (ENG): (10, 32)   Card 1 (SCO): (164, 32)
        ;   Card 2 (ITA): (10, 102)  Card 3 (ESP): (164, 102)
        ;   Size: 146 x 62 each!
        moveq   #0,d7
.cp_cd:
        bsr.w   cp_draw_card
        addq.w  #1,d7
        cmpi.w  #4,d7
        blt.s   .cp_cd

        ; Bottom row: [5. CUSTOM NATIONS] (x=20..186) + [Cancel] (x=204..299), y=175..191
        moveq   #20,d0
        move.w  #175,d1
        move.w  #186,d2
        move.w  #191,d3
        moveq   #4,d4
        jsr     l92_fill_rect.l
        moveq   #21,d0
        move.w  #176,d1
        move.w  #185,d2
        move.w  #190,d3
        moveq   #2,d4                   ; azure fill
        jsr     l92_fill_rect.l
        lea     cp_str_custom(pc),a3
        moveq   #32,d0
        move.w  #181,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        move.w  #204,d0
        move.w  #175,d1
        move.w  #299,d2
        move.w  #191,d3
        moveq   #4,d4
        jsr     l92_fill_rect.l
        move.w  #205,d0
        move.w  #176,d1
        move.w  #298,d2
        move.w  #190,d3
        moveq   #10,d4
        jsr     l92_fill_rect.l
        lea     cp_str_cancel(pc),a3
        move.w  #230,d0
        move.w  #181,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

.cp_wait:
        jsr     -$7ff8(a4)              ; wait_event (shows mouse ONCE!)
        tst.w   d1
        beq.s   .cp_key
        ; Mouse click at (-$3a2e(a4), -$3a2c(a4))
        move.w  -$3a2e(a4),d2           ; mx
        move.w  -$3a2c(a4),d3           ; my
        ; Check bottom row buttons (y=175..191)
        cmpi.w  #175,d3
        blt.s   .cp_chk_c
        cmpi.w  #191,d3
        bgt.s   .cp_wait
        cmpi.w  #20,d2
        blt.s   .cp_wait
        cmpi.w  #186,d2
        ble.s   .cp_go_cst
        cmpi.w  #204,d2
        blt.s   .cp_wait
        cmpi.w  #299,d2
        bgt.s   .cp_wait
        bra.s   .cp_canc

.cp_go_cst:
        bsr.w   custom_picker_15
        tst.w   d0
        bpl.s   .cp_pick                ; 4..7 selected!
        bra.w   .cp_redraw              ; Back -> redraw main country picker!

.cp_chk_c:
        ; Check 4 cards (row 0: y=32..93, row 1: y=102..163; col 0: x=10..155, col 1: x=164..309)
        moveq   #0,d0
        cmpi.w  #32,d3
        blt.s   .cp_wait
        cmpi.w  #93,d3
        ble.s   .cp_col
        cmpi.w  #102,d3
        blt.s   .cp_wait
        cmpi.w  #163,d3
        bgt.s   .cp_wait
        moveq   #2,d0                   ; row 1 -> card 2 or 3
.cp_col:
        cmpi.w  #10,d2
        blt.s   .cp_wait
        cmpi.w  #155,d2
        ble.s   .cp_pick
        cmpi.w  #164,d2
        blt.s   .cp_wait
        cmpi.w  #309,d2
        bgt.s   .cp_wait
        addq.w  #1,d0                   ; col 1
        bra.s   .cp_pick

.cp_key:
        cmpi.b  #$1b,d0                 ; Esc -> cancel
        beq.s   .cp_canc
        cmpi.b  #'5',d0                 ; '5' -> Custom Nations!
        beq.w   .cp_go_cst
        subi.b  #'1',d0                 ; '1'..'4' -> country 0..3
        bmi.w   .cp_wait
        cmpi.b  #3,d0
        bgt.w   .cp_wait
        andi.w  #3,d0
        bra.s   .cp_pick

.cp_canc:
        moveq   #-1,d0
.cp_pick:
        movem.l (sp)+,d1-d7/a0-a3/a5-a6
        rts

; Draw country card d7 (0..3) with pixel-drawn 44x28 flag + 3-line summary!
cp_draw_card:
        movem.l d0-d6/a0-a3,-(sp)
        moveq   #10,d5                  ; card x
        btst    #0,d7
        beq.s   .cc_x
        move.w  #164,d5
.cc_x:  moveq   #32,d6                  ; card y
        btst    #1,d7
        beq.s   .cc_y
        moveq   #102,d6
.cc_y:
        lea     cp_card_rects(pc),a0
        bsr.w   cp_rel_rects

        move.w  d5,d0
        addq.w  #6,d0                   ; fx = d5 + 6
        move.w  d6,d1
        addi.w  #21,d1                  ; fy = d6 + 21
        bsr.w   cp_draw_flag

        ; Draw card text lines from cp_card_strs[d7]
        move.w  d7,d0
        lsl.w   #2,d0
        lea     cp_card_tbl(pc),a1
        movea.l (a1,d0.w),a1
        ; Line 0: Country name centered in azure top bar (d5+8, d6+5)
        movea.l a1,a3
        move.w  d5,d0
        addi.w  #10,d0
        move.w  d6,d1
        addq.w  #5,d1
        moveq   #11,d2                  ; bright yellow
        jsr     l92_draw_str.l
        bsr.s   .adv_s
        ; Line 1: Clubs/Divs (d5+56, d6+23)
        movea.l a1,a3
        move.w  d5,d0
        addi.w  #56,d0
        move.w  d6,d1
        addi.w  #23,d1
        moveq   #4,d2                   ; crisp white
        jsr     l92_draw_str.l
        bsr.s   .adv_s
        ; Line 2: Cup & Currency (d5+56, d6+34)
        movea.l a1,a3
        move.w  d5,d0
        addi.w  #56,d0
        move.w  d6,d1
        addi.w  #34,d1
        moveq   #8,d2                   ; gold
        jsr     l92_draw_str.l
        bsr.s   .adv_s
        ; Line 3: Starting tier (d5+56, d6+45)
        movea.l a1,a3
        move.w  d5,d0
        addi.w  #56,d0
        move.w  d6,d1
        addi.w  #45,d1
        moveq   #15,d2                  ; cyan-white
        jsr     l92_draw_str.l

        movem.l (sp)+,d0-d6/a0-a3
        rts
.adv_s: tst.b   (a1)+
        bne.s   .adv_s
        rts

; Draw list of relative rects (dx1,dy1,dx2,dy2,col; $ff=end) offset by (d5,d6)
cp_rel_rects:
        moveq   #0,d0
        move.b  (a0)+,d0
        cmpi.b  #$ff,d0
        beq.s   .crr_ex
        add.w   d5,d0
        moveq   #0,d1
        move.b  (a0)+,d1
        add.w   d6,d1
        moveq   #0,d2
        move.b  (a0)+,d2
        add.w   d5,d2
        moveq   #0,d3
        move.b  (a0)+,d3
        add.w   d6,d3
        moveq   #0,d4
        move.b  (a0)+,d4
        jsr     l92_fill_rect.l
        bra.s   cp_rel_rects
.crr_ex:
        rts

; Draw 44x28 flag for country d7 (0=ENG, 1=SCO, 2=ITA, 3=ESP) at (d0=fx, d1=fy)
cp_draw_flag:
        movem.l d0-d6/a0,-(sp)
        move.w  d0,d5
        move.w  d1,d6
        cmpi.w  #1,d7
        beq.s   .fl_sco
        lea     fl_eng_rects(pc),a0
        tst.w   d7
        beq.s   .fl_run
        lea     fl_ita_rects(pc),a0
        cmpi.w  #2,d7
        beq.s   .fl_run
        lea     fl_esp_rects(pc),a0
.fl_run:
        bsr.s   cp_rel_rects
        bra.s   .fl_done

.fl_sco:
        ; --- SCOTLAND (Saltire: Royal blue field + crisp white diagonal X!) ---
        move.w  d5,d0
        move.w  d6,d1
        move.w  d5,d2
        addi.w  #43,d2
        move.w  d6,d3
        addi.w  #27,d3
        moveq   #6,d4                   ; Scottish blue
        jsr     l92_fill_rect.l
        moveq   #0,d4                   ; row r = 0..27
.sc_lp: move.w  d4,d0
        mulu.w  #37,d0
        divu.w  #27,d0                  ; x_off = (r * 37) / 27 (0..37)
        move.w  d5,d1
        add.w   d0,d1
        move.w  d1,d2
        addq.w  #6,d2
        move.w  d6,d3
        add.w   d4,d3
        movem.l d0/d4,-(sp)
        move.w  d1,d0
        move.w  d3,d1
        moveq   #4,d4                   ; white
        jsr     l92_fill_rect.l
        movem.l (sp)+,d0/d4
        moveq   #37,d1
        sub.w   d0,d1
        add.w   d5,d1
        move.w  d1,d2
        addq.w  #6,d2
        move.w  d6,d3
        add.w   d4,d3
        movem.l d4,-(sp)
        move.w  d1,d0
        move.w  d3,d1
        moveq   #4,d4
        jsr     l92_fill_rect.l
        movem.l (sp)+,d4
        addq.w  #1,d4
        cmpi.w  #28,d4
        blt.s   .sc_lp
.fl_done:
        movem.l (sp)+,d0-d6/a0
        rts

cp_card_rects:
        dc.b    2,2,147,63,9,  0,0,145,61,4,  1,1,144,60,1
        dc.b    2,2,143,13,2,  5,20,50,49,4,  $ff
fl_eng_rects:
        dc.b    0,0,43,27,4,  0,11,43,16,5,  19,0,24,27,5,  $ff
fl_ita_rects:
        dc.b    0,0,14,27,7,  15,0,28,27,4,  29,0,43,27,5,  $ff
fl_esp_rects:
        dc.b    0,0,43,6,5,   0,7,43,20,8,   0,21,43,27,5,  11,10,16,17,5,  $ff
        even

; ---------------------------------------------------------------------------
; Country Data & Strings (shared state vars live at $16c040 in pmext.s!)
; ---------------------------------------------------------------------------
lg_filenames:
        dc.b    "LG_ENG.BIN",0,0
        dc.b    "LG_SCO.BIN",0,0
        dc.b    "LG_ITA.BIN",0,0
        dc.b    "LG_ESP.BIN",0,0
        dc.b    "LG_CST1.BIN",0
        dc.b    "LG_CST2.BIN",0
        dc.b    "LG_CST3.BIN",0
        dc.b    "LG_CST4.BIN",0

cp_palette:
        dc.w    $001,$004,$027,$033,$777,$700,$037,$051
        dc.w    $760,$000,$020,$773,$005,$555,$444,$255

cp_card_tbl:
        dc.l    cp_s_eng,cp_s_sco,cp_s_ita,cp_s_esp

cp_str_title:   dc.b    "SELECT 1989-90 LEAGUE",0
cp_str_custom:  dc.b    "5. CUSTOM NATIONS",0
cp_str_cancel:  dc.b    "Cancel",0
cp_s_eng:       dc.b    "1. ENGLAND",0,"92 Clubs / 4D",0,"FA Cup   GBP",0,"Start: Div 3",0
cp_s_sco:       dc.b    "2. SCOTLAND",0,"38 Clubs / 3D",0,"Scot Cup GBP",0,"Start: Div 2",0
cp_s_ita:       dc.b    "3. ITALY",0,"74 Clubs A/B/C",0,"Coppa   Lire",0,"Start: C1/A",0
cp_s_esp:       dc.b    "4. SPAIN",0,"80 Clubs / 4D",0,"Copa Rey Pta",0,"Start: Seg B",0

; ---------------------------------------------------------------------------
; v1.5 Custom Nations Picker (slots 1..4 -> country IDs 4..7, or -1 Back)
; Probes LG_CST1..4.BIN headers into $0d0000 + slot*256 (idle STE arena!)
; ---------------------------------------------------------------------------
custom_picker_15:
        movem.l d1-d7/a0-a3/a5-a6,-(sp)
        tst.b   ui_mouse_held
        bne.s   .cp15_mh
        st      ui_mouse_held
        jsr     -$7f26(a4)              ; hide mouse cleanly before redraw!
.cp15_mh:
        ; Probe all 4 custom slots (headers only, 256 bytes each at $0d0000..$0d03ff)
        jsr     $006946.w               ; PP HD mode
        moveq   #0,d7                   ; slot 0..3
.cp15_pr:
        move.w  d7,d0
        lsl.w   #8,d0
        lea     $0d0000.l,a1
        adda.w  d0,a1
        clr.w   (a1)                    ; mark empty (LG_TOTAL_TEAMS = 0)
        clr.w   LG_TOTAL_TEAMS(a1)
        move.w  d7,d0
        addq.w  #4,d0
        mulu.w  #12,d0
        lea     lg_filenames(pc),a0
        adda.w  d0,a0
        move.l  #256,d0
        jsr     load_hd_file.l
        addq.w  #1,d7
        cmpi.w  #4,d7
        blt.s   .cp15_pr
        jsr     $006942.w               ; restore PRD mode

        ; Clear screen & draw title banner
        moveq   #0,d0
        moveq   #0,d1
        move.w  #319,d2
        move.w  #199,d3
        moveq   #0,d4
        jsr     l92_fill_rect.l

        moveq   #36,d0
        moveq   #6,d1
        move.w  #283,d2
        moveq   #21,d3
        moveq   #4,d4
        jsr     l92_fill_rect.l
        moveq   #37,d0
        moveq   #7,d1
        move.w  #282,d2
        moveq   #20,d3
        moveq   #1,d4
        jsr     l92_fill_rect.l
        lea     cp15_str_title(pc),a3
        moveq   #84,d0
        moveq   #11,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        ; Draw 4 custom slot cards (2x2 grid matching country_picker_12!)
        moveq   #0,d7
.cp15_cd:
        bsr.w   cp15_draw_card
        addq.w  #1,d7
        cmpi.w  #4,d7
        blt.s   .cp15_cd

        ; Bottom Back button (x=116..203, y=175..191)
        moveq   #116,d0
        move.w  #175,d1
        move.w  #203,d2
        move.w  #191,d3
        moveq   #4,d4
        jsr     l92_fill_rect.l
        moveq   #117,d0
        move.w  #176,d1
        move.w  #202,d2
        move.w  #190,d3
        moveq   #10,d4
        jsr     l92_fill_rect.l
        lea     cp15_str_back(pc),a3
        move.w  #146,d0
        move.w  #181,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

.cp15_wt:
        jsr     -$7ff8(a4)
        tst.w   d1
        beq.s   .cp15_ky
        move.w  -$3a2e(a4),d2
        move.w  -$3a2c(a4),d3
        cmpi.w  #175,d3
        blt.s   .cp15_cc
        cmpi.w  #191,d3
        bgt.s   .cp15_wt
        cmpi.w  #116,d2
        blt.s   .cp15_wt
        cmpi.w  #203,d2
        bgt.s   .cp15_wt
        bra.s   .cp15_bk

.cp15_cc:
        moveq   #0,d0
        cmpi.w  #32,d3
        blt.s   .cp15_wt
        cmpi.w  #93,d3
        ble.s   .cp15_cl
        cmpi.w  #102,d3
        blt.s   .cp15_wt
        cmpi.w  #163,d3
        bgt.s   .cp15_wt
        moveq   #2,d0
.cp15_cl:
        cmpi.w  #10,d2
        blt.s   .cp15_wt
        cmpi.w  #155,d2
        ble.s   .cp15_ck
        cmpi.w  #164,d2
        blt.s   .cp15_wt
        cmpi.w  #309,d2
        bgt.s   .cp15_wt
        addq.w  #1,d0
        bra.s   .cp15_ck

.cp15_ky:
        cmpi.b  #$1b,d0
        beq.s   .cp15_bk
        subi.b  #'1',d0
        bmi.w   .cp15_wt
        cmpi.b  #3,d0
        bgt.w   .cp15_wt
        andi.w  #3,d0

.cp15_ck:
        ; Verify slot d0 is populated (LG_TOTAL_TEAMS != 0)
        move.w  d0,d1
        lsl.w   #8,d1
        lea     $0d0000.l,a0
        tst.w   LG_TOTAL_TEAMS(a0,d1.w)
        beq.w   .cp15_wt                ; empty slot -> ignore click!
        addq.w  #4,d0                   ; return country ID 4..7!
        bra.s   .cp15_ex

.cp15_bk:
        moveq   #-1,d0
.cp15_ex:
        movem.l (sp)+,d1-d7/a0-a3/a5-a6
        rts

; Draw Custom Slot card d7 (0..3) using probed header at $0d0000 + d7*256
cp15_draw_card:
        movem.l d0-d6/a0-a3,-(sp)
        moveq   #10,d5
        btst    #0,d7
        beq.s   .c15_x
        move.w  #164,d5
.c15_x: moveq   #32,d6
        btst    #1,d7
        beq.s   .c15_y
        moveq   #102,d6
.c15_y:
        lea     cp_card_rects(pc),a0
        bsr.w   cp_rel_rects

        move.w  d7,d0
        lsl.w   #8,d0
        lea     $0d0000.l,a2
        adda.w  d0,a2
        tst.w   LG_TOTAL_TEAMS(a2)
        bne.s   .c15_pop

        ; Empty slot
        lea     cp15_str_empty(pc),a3
        move.w  d5,d0
        addi.w  #14,d0
        move.w  d6,d1
        addq.w  #5,d1
        moveq   #13,d2
        jsr     l92_draw_str.l
        lea     cp15_str_useed(pc),a3
        move.w  d5,d0
        addi.w  #56,d0
        move.w  d6,d1
        addi.w  #30,d1
        moveq   #13,d2
        jsr     l92_draw_str.l
        bra.w   .c15_dn

.c15_pop:
        ; Draw custom 44x28 flag at (d5+6, d6+21)
        move.w  d5,d0
        addq.w  #6,d0
        move.w  d6,d1
        addi.w  #21,d1
        bsr.w   cp15_draw_cflag

        ; Line 0: Country name (or "CUSTOM N")
        lea     LG_C_NAME(a2),a3
        tst.b   (a3)
        bne.s   .c15_nm
        lea     cp15_str_dflt(pc),a3
.c15_nm:
        move.w  d5,d0
        addi.w  #10,d0
        move.w  d6,d1
        addq.w  #5,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        ; Line 1: "<N> Clubs / <D>D"
        lea     cp15_tmp(pc),a0
        move.w  LG_TOTAL_TEAMS(a2),d0
        bsr.w   fm_put_u16
        move.b  #' ',(a0)+
        move.b  #'C',(a0)+
        move.b  #'l',(a0)+
        move.b  #'u',(a0)+
        move.b  #'b',(a0)+
        move.b  #'s',(a0)+
        move.b  #'/',(a0)+
        move.w  LG_NUM_DIVS(a2),d0
        addi.b  #'0',d0
        move.b  d0,(a0)+
        move.b  #'D',(a0)+
        clr.b   (a0)
        lea     cp15_tmp(pc),a3
        move.w  d5,d0
        addi.w  #56,d0
        move.w  d6,d1
        addi.w  #23,d1
        moveq   #4,d2
        jsr     l92_draw_str.l

        ; Line 2: Cup name (truncated to 12 chars)
        lea     LG_CUP_NAME(a2),a3
        move.w  d5,d0
        addi.w  #56,d0
        move.w  d6,d1
        addi.w  #34,d1
        moveq   #8,d2
        jsr     l92_draw_str.l

        ; Line 3: Currency symbol
        lea     LG_C_CURR_SYM(a2),a3
        move.w  d5,d0
        addi.w  #56,d0
        move.w  d6,d1
        addi.w  #45,d1
        moveq   #15,d2
        jsr     l92_draw_str.l

.c15_dn:
        movem.l (sp)+,d0-d6/a0-a3
        rts

; Draw 44x28 custom flag from LG_C_FLAG(a2) at (d0=fx, d1=fy) using cp_palette mapping
cp15_draw_cflag:
        movem.l d0-d7/a0-a1,-(sp)
        move.w  d0,d5                   ; fx
        move.w  d1,d6                   ; fy
        lea     cp15_fl_map(pc),a0
        moveq   #0,d7
        move.b  LG_C_FLAG(a2),d7        ; style 0..5
        moveq   #0,d0
        move.b  LG_C_FLAG+1(a2),d0
        andi.w  #15,d0
        move.b  0(a0,d0.w),d4           ; col1 in cp_palette
        move.w  d4,-(sp)                ; 4(sp) = col1
        moveq   #0,d0
        move.b  LG_C_FLAG+2(a2),d0
        andi.w  #15,d0
        move.b  0(a0,d0.w),d4
        move.w  d4,-(sp)                ; 2(sp) = col2
        moveq   #0,d0
        move.b  LG_C_FLAG+3(a2),d0
        andi.w  #15,d0
        move.b  0(a0,d0.w),d4
        move.w  d4,-(sp)                ; 0(sp) = col3

        ; Background fill in col1
        move.w  d5,d0
        move.w  d6,d1
        move.w  d5,d2
        addi.w  #43,d2
        move.w  d6,d3
        addi.w  #27,d3
        move.w  4(sp),d4
        jsr     l92_fill_rect.l

        tst.w   d7
        beq.w   .cf_htri
        cmpi.w  #1,d7
        beq.w   .cf_vtri
        cmpi.w  #2,d7
        beq.w   .cf_cross
        cmpi.w  #3,d7
        beq.w   .cf_nord
        cmpi.w  #4,d7
        beq.w   .cf_bico
        ; Style 5: Canton + stripes
        move.w  d5,d0
        move.w  d6,d1
        addq.w  #7,d1
        move.w  d5,d2
        addi.w  #43,d2
        move.w  d1,d3
        addq.w  #6,d3
        move.w  2(sp),d4
        jsr     l92_fill_rect.l
        move.w  d5,d0
        move.w  d6,d1
        addi.w  #21,d1
        move.w  d5,d2
        addi.w  #43,d2
        move.w  d6,d3
        addi.w  #27,d3
        move.w  2(sp),d4
        jsr     l92_fill_rect.l
        move.w  d5,d0
        move.w  d6,d1
        move.w  d5,d2
        addi.w  #17,d2
        move.w  d6,d3
        addi.w  #13,d3
        move.w  (sp),d4
        jsr     l92_fill_rect.l
        bra.w   .cf_end

.cf_htri:
        move.w  d5,d0
        move.w  d6,d1
        addi.w  #9,d1
        move.w  d5,d2
        addi.w  #43,d2
        move.w  d6,d3
        addi.w  #18,d3
        move.w  2(sp),d4
        jsr     l92_fill_rect.l
        move.w  d5,d0
        move.w  d6,d1
        addi.w  #19,d1
        move.w  d5,d2
        addi.w  #43,d2
        move.w  d6,d3
        addi.w  #27,d3
        move.w  (sp),d4
        jsr     l92_fill_rect.l
        bra.w   .cf_end

.cf_vtri:
        move.w  d5,d0
        addi.w  #15,d0
        move.w  d6,d1
        move.w  d5,d2
        addi.w  #28,d2
        move.w  d6,d3
        addi.w  #27,d3
        move.w  2(sp),d4
        jsr     l92_fill_rect.l
        move.w  d5,d0
        addi.w  #29,d0
        move.w  d6,d1
        move.w  d5,d2
        addi.w  #43,d2
        move.w  d6,d3
        addi.w  #27,d3
        move.w  (sp),d4
        jsr     l92_fill_rect.l
        bra.w   .cf_end

.cf_cross:
        move.w  d5,d0
        move.w  d6,d1
        addi.w  #11,d1
        move.w  d5,d2
        addi.w  #43,d2
        move.w  d6,d3
        addi.w  #16,d3
        move.w  2(sp),d4
        jsr     l92_fill_rect.l
        move.w  d5,d0
        addi.w  #19,d0
        move.w  d6,d1
        move.w  d5,d2
        addi.w  #24,d2
        move.w  d6,d3
        addi.w  #27,d3
        move.w  2(sp),d4
        jsr     l92_fill_rect.l
        bra.s   .cf_end

.cf_nord:
        move.w  d5,d0
        move.w  d6,d1
        addi.w  #11,d1
        move.w  d5,d2
        addi.w  #43,d2
        move.w  d6,d3
        addi.w  #16,d3
        move.w  2(sp),d4
        jsr     l92_fill_rect.l
        move.w  d5,d0
        addi.w  #12,d0
        move.w  d6,d1
        move.w  d5,d2
        addi.w  #17,d2
        move.w  d6,d3
        addi.w  #27,d3
        move.w  2(sp),d4
        jsr     l92_fill_rect.l
        bra.s   .cf_end

.cf_bico:
        move.w  d5,d0
        move.w  d6,d1
        addi.w  #14,d1
        move.w  d5,d2
        addi.w  #43,d2
        move.w  d6,d3
        addi.w  #27,d3
        move.w  2(sp),d4
        jsr     l92_fill_rect.l

.cf_end:
        addq.l  #6,sp
        movem.l (sp)+,d0-d7/a0-a1
        rts

; Map ed_palette index (0..15) -> cp_palette colour
cp15_fl_map:    dc.b    9,12,1,2,4,13,5,8,7,6,15,11,5,14,14,4
cp15_str_title: dc.b    "SELECT CUSTOM NATION",0
cp15_str_back:  dc.b    "Back",0
cp15_str_empty: dc.b    "EMPTY SLOT",0
cp15_str_useed: dc.b    "Use Editor",0
cp15_str_dflt:  dc.b    "CUSTOM NATION",0
                even
cp15_tmp:       ds.b    20
                even

; ---------------------------------------------------------------------------
; v1.5 Main Menu (scr3.men) Custom Nation Editor Button & On-Demand Launcher
; Entered from title_scr3_credit right after drawing scr3.men + credit line!
; ---------------------------------------------------------------------------
v15_scr3_menu:
        ; Cache ui_logbase so l92_fill_rect / l92_draw_str draw onto active screen
        movem.l d0-d4/a0-a3,-(sp)
        move.w  #3,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,ui_logbase
        ; Draw crisp CUSTOM NATION EDITOR (C) pill in the green gap y=29..37 (between title & New Game!)
        moveq   #80,d0
        moveq   #29,d1
        move.w  #239,d2
        moveq   #37,d3
        moveq   #15,d4                  ; bright border
        jsr     l92_fill_rect.l
        moveq   #81,d0
        moveq   #30,d1
        move.w  #238,d2
        moveq   #36,d3
        moveq   #2,d4                   ; dark blue fill
        jsr     l92_fill_rect.l
        lea     v15_str_edbtn(pc),a3
        moveq   #88,d0
        moveq   #31,d1
        moveq   #15,d2
        jsr     l92_draw_str.l
        movem.l (sp)+,d0-d4/a0-a3

.s3_wt:
        jsr     -$7ff8(a4)              ; wait_event()
        tst.w   d1
        bne.s   .s3_clk
        ; Key press
        cmpi.b  #'c',d0
        beq.s   .s3_ed
        cmpi.b  #'C',d0
        beq.s   .s3_ed
        cmpi.w  #$0076,d0               ; 'v' version easter egg
        beq.s   .s3_ver
        bra.s   .s3_wt
.s3_ver:
        jmp     $010560.l

.s3_clk:
        ; Check our Custom Nation Editor button (x=90..229, y=29..37)
        move.w  -$3a2e(a4),d2
        move.w  -$3a2c(a4),d3
        cmpi.w  #29,d3
        blt.s   .s3_orig
        cmpi.w  #37,d3
        bgt.s   .s3_orig
        cmpi.w  #90,d2
        blt.s   .s3_orig
        cmpi.w  #229,d2
        bgt.s   .s3_orig
        bra.s   .s3_ed

.s3_orig:
        ; Check native scr3.men widgets 1..4 (New/Continue/Demo/Restart)
        cmpi.w  #1,d0
        blt.s   .s3_wt
        cmpi.w  #4,d0
        bgt.s   .s3_wt
        jmp     $010570.l

.s3_ed:
        ; Load FILES/PMEDIT.BIN on-demand into $0d0000 (idle STE match arena!)
        jsr     $006946.w               ; PP HD mode
        lea     v15_ed_fname(pc),a0
        lea     $0d0000.l,a1
        move.l  #$c000,d0               ; max 48 KB
        jsr     load_hd_file.l
        move.l  d0,-(sp)
        jsr     $006942.w               ; restore PRD mode
        move.l  (sp)+,d0
        tst.l   d0
        ble.s   .s3_wt                  ; file missing -> stay on menu safely
        jsr     $0d0000.l               ; run Custom Nation Editor!
        clr.b   lg_pack_loaded          ; invalidate pack cache in case user edited active slot
        jmp     $01054c.l               ; cleanly redraw scr3.men + palette!

v15_str_edbtn:  dc.b    "CUSTOM NATION EDITOR (C)",0
v15_ed_fname:   dc.b    "PMEDIT.BIN",0
                even
