; ---------------------------------------------------------------------------
; Player Manager v1.4 — "Squad & Season Edition"
; Resident inside FILES/PMEXT.BIN ($16c000..$173fff)
;
; Features:
;   1. Per-player Match Fitness (0..100%) + Benched-Player Morale & Transfer
;      Requests + KO2 Bridge Pace/Agility fatigue scaling (zero KO2 edits!)
;   2. Colour-coded Fitness indicator on Select Team & The Squad + one-click
;      "LAST XI" button (and 'L' hotkey) on Select Team
;   3. Division Top Scorers (Golden Boot) table + 5-match Club Form (W/D/L)
;      + End-of-Season Awards & Career Trophy Cabinet
;   4. Direct Unsolicited Human-to-Human Transfer Approaches from Division
;      Tables + Transfer Deadline (Week 22) indicator
;   5. Backward-compatible "PM14" Save/Load tail
; ---------------------------------------------------------------------------

V14_MAX_PLRS    equ     2600
V14_MAX_CLUBS   equ     92

; ---------------------------------------------------------------------------
; v14_init_14: Install all v1.4 hooks (called from init_countries_12!)
; ---------------------------------------------------------------------------
v14_init_14:
        movem.l d0-d2/a0-a1,-(sp)

        ; 1. Hook sub_0131b4 injured/suspended filter ($0131dc..$0131e1) -> v14_row_filter
        ;    (so skipped rows never jump into the middle of our $013352 hook at $013354!)
        move.w  #$4ef9,$0131dc.l
        move.l  #v14_row_filter,$0131de.l
        ; 1b. Hook sub_0131b4 row tail ($013352..$013359) -> v14_draw_row_fit
        move.w  #$4ef9,$013352.l
        move.l  #v14_draw_row_fit,$013354.l
        move.w  #$4e71,$013358.l

        ; 2. Hook Select Team event loop ($011056..$01105b) -> v14_sel_event
        ;    Original: 4eac 8008 (jsr -$7ff8(a4)) 6616 (bne.b $11072)
        move.w  #$4ef9,$011056.l
        move.l  #v14_sel_event,$011058.l

        ; 3. Hook Select Team Done success ($011284..$011285 is bra.b $112a8)
        ;    Instead hook $011240..$011245? No, $0112a8 is right after validation!
        ;    At $011240: move.w d7,$62(a0) / moveq #$e,d0 -> safe at $011284? Only 2B.
        ;    Hook $01123c..$011243 (movea.l -$2e78(a4),a0 / move.w d7,$62(a0)): 8 bytes!
        ;    Save Last XI right when Done is clicked & validated via v14_save_last_xi
        ;    at $0112a8? Let's hook $01123c..$011243 -> v14_sel_done_chk!
        move.w  #$4ef9,$01123c.l
        move.l  #v14_sel_done_chk,$01123e.l
        move.w  #$4e71,$011242.l

        ; 4. Hook The Coach: Take a Break ($0118f0..$0118f5) & Extra Training ($011936..$01193b)
        move.w  #$4ef9,$0118f0.l
        move.l  #v14_coach_break,$0118f2.l

        ; 5. Hook Transfers Week 22 closed notice ($0119d0..$0119d9) -> v14_tr_deadline_chk
        ;    Original: 0c6c 0016 d284 (cmpi.w #$16,-$2d7c(a4)) 6c00 01d4 (bge.w $11bac)
        move.w  #$4ef9,$0119d0.l
        move.l  #v14_tr_deadline_chk,$0119d2.l
        move.w  #$4e71,$0119d6.l
        move.w  #$4e71,$0119d8.l

        ; 6. Hook Transfer List screen draw ($0119ee..$0119f3) -> v14_tr_draw_badge
        ;    Original: 4eba 01be (jsr $11bae) 7000 (moveq #0,d0)
        move.w  #$4ef9,$0119ee.l
        move.l  #v14_tr_draw_badge,$0119f0.l

        ; 7. Hook Player Detail screen ($01507c..$015083) -> v14_player_detail
        ;    Original: 4eba fe2a (jsr $14ea8) 4eac 8008 (jsr -$7ff8(a4))
        move.w  #$4ef9,$01507c.l
        move.l  #v14_player_detail,$01507e.l
        move.w  #$4e71,$015082.l

        ; Initialize arrays ONCE at cold boot (preserve across KO2 match returns!)
        tst.b   v14_initialized
        bne.s   .v14_in_dn
        st      v14_initialized
        bsr.w   v14_reset_all
.v14_in_dn:
        movem.l (sp)+,d0-d2/a0-a1
        rts

; ---------------------------------------------------------------------------
; v14_reset_all: Initialize all v1.4 arrays (called at boot & New Game!)
; ---------------------------------------------------------------------------
v14_reset_all:
        movem.l d0-d1/a0,-(sp)
        lea     v14_fitness(pc),a0
        move.w  #V14_MAX_PLRS-1,d0
        moveq   #100,d1
.rf_lp: move.b  d1,(a0)+
        dbra    d0,.rf_lp

        lea     v14_prev_matches(pc),a0
        move.w  #(V14_MAX_PLRS/4)-1,d0
.rm_lp: clr.l   (a0)+
        dbra    d0,.rm_lp

        lea     v14_bench_streak(pc),a0
        move.w  #(V14_MAX_PLRS/4)-1,d0
.rb_lp: clr.l   (a0)+
        dbra    d0,.rb_lp

        lea     v14_club_form(pc),a0
        move.w  #V14_MAX_CLUBS-1,d0
.rc_lp: clr.w   (a0)+
        dbra    d0,.rc_lp

        lea     v14_prev_pwd(pc),a0
        move.w  #(V14_MAX_CLUBS*3)-1,d0
.rp_lp: clr.b   (a0)+
        dbra    d0,.rp_lp

        lea     v14_last_xi(pc),a0
        move.w  #(4*13)-1,d0
        moveq   #-1,d1
.rx_lp: move.w  d1,(a0)+
        dbra    d0,.rx_lp

        lea     v14_trophies(pc),a0
        moveq   #(4*8/4)-1,d0
.rt_lp: clr.l   (a0)+
        dbra    d0,.rt_lp

        clr.b   v14_sel_btn_drawn
        movem.l (sp)+,d0-d1/a0
        rts

; ---------------------------------------------------------------------------
; v14_apply_ko2_fatigue(d0.w = player_idx 0..2599, a3 = dst 42B KO2 player)
; Called from ko2_bridge.s:pack_pm_to_ko2_team via ABI $16c02c!
; Applies smooth Pace/Agility/Stamina drop when fitness < 75% (zero KO2 edits!)
; ---------------------------------------------------------------------------
v14_apply_ko2_fatigue:
        movem.l d0-d3/a0,-(sp)
        tst.w   d0
        bmi.s   .kf_ret
        cmpi.w  #V14_MAX_PLRS,d0
        bge.s   .kf_ret
        lea     v14_fitness(pc),a0
        moveq   #0,d1
        move.b  0(a0,d0.w),d1           ; d1 = fitness (0..100)
        cmpi.w  #75,d1
        bge.s   .kf_ret                 ; >= 75%: full match sharpness!

        ; Compute scale factor in 60..100 (percent):
        ; pct = 60 + (fitness * 40) / 75
        move.w  d1,d2
        mulu.w  #40,d2
        divu.w  #75,d2
        addi.w  #60,d2                  ; d2 = 60..99 (%)

        ; Scale Pace ($0c), Agility ($0d), and Stamina ($0a) in KO2 copy (a3)
        moveq   #0,d3
        move.b  $0c(a3),d3              ; Pace
        mulu.w  d2,d3
        divu.w  #100,d3
        move.b  d3,$0c(a3)

        moveq   #0,d3
        move.b  $0d(a3),d3              ; Agility
        mulu.w  d2,d3
        divu.w  #100,d3
        move.b  d3,$0d(a3)

        moveq   #0,d3
        move.b  $0a(a3),d3              ; Stamina
        mulu.w  d2,d3
        divu.w  #100,d3
        move.b  d3,$0a(a3)
.kf_ret:
        movem.l (sp)+,d0-d3/a0
        rts

; ---------------------------------------------------------------------------
; v14_week_end_update: Called at end of pw_week_end via ABI $16c030!
;   1. Updates 2,600 players' Fitness & human Benched-Player Morale/Requests
;   2. Updates 92 clubs' 5-match Form (W/D/L)
; ---------------------------------------------------------------------------
v14_week_end_update:
        movem.l d0-d7/a0-a6,-(sp)

        ; --- Part A: Per-player Fitness & Benched Morale ---
        movea.l -$2e80(a4),a5           ; players base (42 bytes each)
        lea     v14_fitness(pc),a0
        lea     v14_prev_matches(pc),a1
        lea     v14_bench_streak(pc),a2
        move.w  #V14_MAX_PLRS-1,d7
.we_plp:
        move.b  $07(a5),d0              ; club index ($ff = free agent)
        bmi.w   .we_pnxt                ; free agent: stay 100%

        moveq   #0,d1
        move.b  $22(a5),d1              ; current Matches This yr
        moveq   #0,d2
        move.b  (a1),d2                 ; prev Matches This yr
        move.b  d1,(a1)                 ; update snapshot
        cmp.b   d2,d1
        bhi.w   .we_played

        ; --- Player RESTED this week -> recover fitness! ---
        moveq   #0,d3
        move.b  $0a(a5),d3              ; stamina (0..200)
        divu.w  #25,d3                  ; 0..8
        addi.w  #22,d3                  ; rec = 22..30%
        moveq   #0,d4
        move.b  (a0),d4
        add.w   d3,d4
        cmpi.w  #100,d4
        ble.s   .we_rclamp
        moveq   #100,d4
.we_rclamp:
        move.b  d4,(a0)

        ; Benched-player morale check (human clubs only, fit & eligible, not PM!)
        ext.w   d0
        mulu.w  #100,d0
        add.l   -$2e94(a4),d0
        movea.l d0,a3                   ; club struct
        tst.w   $28(a3)                 ; human club?
        beq.w   .we_pnxt
        tst.b   $16(a5)                 ; injured?
        bne.s   .we_clr_bs
        move.b  $17(a5),d0
        andi.w  #3,d0                   ; suspended?
        bne.s   .we_clr_bs
        ; Skip any human Player-Manager himself!
        bsr.w   v14_is_any_pm
        tst.w   d0
        bne.s   .we_clr_bs

        ; Increment bench streak (cap at 20)
        moveq   #0,d3
        move.b  (a2),d3
        cmpi.w  #20,d3
        bge.s   .we_bs_chk
        addq.w  #1,d3
        move.b  d3,(a2)
.we_bs_chk:
        cmpi.w  #4,d3                   ; 4+ weeks benched?
        blt.w   .we_pnxt
        ; Only established players (Age >= 21 and primary skill >= 95) grumble
        cmpi.b  #21,$04(a5)
        blt.w   .we_pnxt
        bsr.w   v14_primary_skill       ; d0 = primary skill (0..200)
        cmpi.w  #95,d0
        blt.w   .we_pnxt

        ; Drop morale ($18(a5), signed -100..+100) by -12
        move.b  $18(a5),d0
        ext.w   d0
        subi.w  #12,d0
        cmpi.w  #-100,d0
        bge.s   .we_mok
        moveq   #-100,d0
.we_mok:
        move.b  d0,$18(a5)

        ; If benched 6+ weeks and morale <= -40 and not already listed/requesting:
        ; trigger native Transfer Request ($1a(a5) = 2)!
        cmpi.w  #6,d3
        blt.s   .we_pnxt
        cmpi.w  #-40,d0
        bgt.s   .we_pnxt
        tst.b   $1a(a5)
        bne.s   .we_pnxt
        move.b  #2,$1a(a5)              ; native "requests a transfer"!
        bra.s   .we_pnxt

.we_clr_bs:
        clr.b   (a2)
        bra.s   .we_pnxt

.we_played:
        ; --- Player PLAYED this week -> drain fitness & clear bench streak! ---
        clr.b   (a2)
        ; drain = 26 - (stamina / 16) + max(0, (age - 28) / 2)
        moveq   #0,d3
        move.b  $0a(a5),d3              ; stamina (0..200)
        lsr.w   #4,d3                   ; 0..12
        moveq   #26,d4
        sub.w   d3,d4                   ; 14..26
        moveq   #0,d3
        move.b  $04(a5),d3              ; age
        subi.w  #28,d3
        ble.s   .we_age_ok
        lsr.w   #1,d3
        add.w   d3,d4
.we_age_ok:
        moveq   #0,d3
        move.b  (a0),d3
        sub.w   d4,d3
        cmpi.w  #20,d3
        bge.s   .we_dclamp
        moveq   #20,d3
.we_dclamp:
        move.b  d3,(a0)

.we_pnxt:
        addq.l  #1,a0
        addq.l  #1,a1
        addq.l  #1,a2
        adda.l  #$2a,a5
        dbra    d7,.we_plp

        ; --- Part B: 92 Clubs 5-Match Form (2 bits/match: 1=W, 2=D, 3=L) ---
        movea.l -$2e94(a4),a5           ; clubs base
        lea     v14_club_form(pc),a0
        lea     v14_prev_pwd(pc),a1
        move.w  cur_total_teams(pc),d7
        subq.w  #1,d7
.we_clp:
        move.w  $18(a5),d0              ; Played
        move.w  $1a(a5),d1              ; Won
        move.w  $1c(a5),d2              ; Drawn
        moveq   #0,d3
        move.b  (a1),d3                 ; prev P
        cmp.w   d3,d0
        ble.s   .we_csave               ; no new league match (or season reset!)
        moveq   #3,d4                   ; default = L (3)
        moveq   #0,d3
        move.b  1(a1),d3                ; prev W
        cmp.w   d3,d1
        bgt.s   .we_w
        moveq   #0,d3
        move.b  2(a1),d3                ; prev D
        cmp.w   d3,d2
        ble.s   .we_shift
        moveq   #2,d4                   ; D (2)
        bra.s   .we_shift
.we_w:  moveq   #1,d4                   ; W (1)
.we_shift:
        move.w  (a0),d5
        lsl.w   #2,d5
        or.w    d4,d5
        andi.w  #$03ff,d5               ; keep last 5 matches (10 bits)
        move.w  d5,(a0)
.we_csave:
        move.b  d0,(a1)+
        move.b  d1,(a1)+
        move.b  d2,(a1)+
        addq.l  #2,a0
        adda.l  #$64,a5
        dbra    d7,.we_clp

        movem.l (sp)+,d0-d7/a0-a6
        rts

; Helper: v14_is_any_pm(a5 = player ptr) -> d0.w = 1 if any human's PM, else 0
v14_is_any_pm:
        movem.l d1/a0,-(sp)
        moveq   #0,d1
        move.b  hs_num_players(pc),d1
        subq.w  #1,d1
        bmi.s   .ipm_no
        lea     hs_slots(pc),a0
.ipm_l: cmpa.l  HS_OFF_PMPLR(a0),a5
        beq.s   .ipm_yes
        adda.w  #HS_SLOT_SZ,a0
        dbra    d1,.ipm_l
.ipm_no:
        moveq   #0,d0
        movem.l (sp)+,d1/a0
        rts
.ipm_yes:
        moveq   #1,d0
        movem.l (sp)+,d1/a0
        rts

; Helper: v14_primary_skill(a5 = player ptr) -> d0.w = main skill for position
v14_primary_skill:
        moveq   #0,d0
        move.b  $05(a5),d0              ; 1=GK, 2=Def, 3=Mid, 4=Fwd
        cmpi.b  #1,d0
        beq.s   .ps_gk
        cmpi.b  #2,d0
        beq.s   .ps_def
        cmpi.b  #3,d0
        beq.s   .ps_mid
        move.b  $11(a5),d0              ; Shooting
        rts
.ps_gk: move.b  $13(a5),d0              ; Keeping
        rts
.ps_def: move.b $12(a5),d0              ; Tackling
        rts
.ps_mid: move.b $10(a5),d0              ; Passing
        rts

; ---------------------------------------------------------------------------
; The Coach Hook: Take a Break (+15% fitness)
; Hooked at $0118f0 (original: bset #0,-$2d7f(a4) = 6 bytes)
; ---------------------------------------------------------------------------
v14_coach_break:
        movem.l d0-d2/a0-a2,-(sp)
        movea.l -$2e78(a4),a0
        lea     $2c(a0),a1
        lea     v14_fitness(pc),a2
.cb_lp: move.w  (a1)+,d0
        bmi.s   .cb_dn
        moveq   #0,d1
        move.b  0(a2,d0.w),d1
        addi.w  #15,d1
        cmpi.w  #100,d1
        ble.s   .cb_ok
        moveq   #100,d1
.cb_ok: move.b  d1,0(a2,d0.w)
        bra.s   .cb_lp
.cb_dn: movem.l (sp)+,d0-d2/a0-a2
        bset.b  #0,-$2d7f(a4)           ; displaced $0118f0..$0118f5
        jmp     $0118f6.l

; ---------------------------------------------------------------------------
; sub_0131b4 Injured/Suspended Row Filter ($0131dc) — avoids jumping into $013354!
; ---------------------------------------------------------------------------
v14_row_filter:
        tst.w   d5
        beq.s   .rf_ok
        tst.b   $16(a5)                 ; injured?
        bne.s   .rf_skip
        move.b  $17(a5),d0
        andi.w  #3,d0                   ; suspended?
        bne.s   .rf_skip
.rf_ok: jmp     $0131f4.l
.rf_skip:
        addq.w  #2,d7
        jmp     $0131ca.l

; ---------------------------------------------------------------------------
; Fitness Indicator on Select Team (d5=1) & The Squad (d5=0)
; Hooked at $013352 inside sub_0131b4!
;   a5 = player struct, a6 = list widget, d1 = row rel_y, d5 = mode (0/1)
; ---------------------------------------------------------------------------
v14_draw_row_fit:
        movem.l d0-d6/a0-a3,-(sp)
        ; Compute player index (a5 - players_base) / 42
        move.l  a5,d0
        sub.l   -$2e80(a4),d0
        divu.w  #$2a,d0
        andi.w  #$ffff,d0
        cmpi.w  #V14_MAX_PLRS,d0
        bge.w   .drf_dn
        lea     v14_fitness(pc),a0
        moveq   #0,d4
        move.b  0(a0,d0.w),d4           ; d4 = fitness (0..100)

        ; Absolute screen Y = widget_y ($a(a6)) + d1
        move.w  $a(a6),d2
        add.w   d1,d2                   ; d2 = abs screen Y

        ; Ensure ui_logbase is cached (for direct l92_fill_rect / l92_draw_str)
        tst.l   ui_logbase.l
        bne.s   .drf_lb_ok
        move.w  #3,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,ui_logbase.l
.drf_lb_ok:
        ; Unified 6x6 5-state circular energy icon at x=113, y=d2+1
        ; (works cleanly on The Opponents, Select Team, and The Squad!)
        ; Level 4 (80..100): Full green; 3 (60..79): 3/4 green; 2 (40..59): 1/2 yellow;
        ; 1 (20..39): 1/4 red; 0 (0..19): Empty red outline
        moveq   #4,d3                   ; level 4
        moveq   #1,d6                   ; col 1 (bright green)
        cmpi.w  #80,d4
        bge.s   .dc_go
        moveq   #3,d3
        cmpi.w  #60,d4
        bge.s   .dc_go
        moveq   #2,d3
        moveq   #14,d6                  ; col 14 (yellow)
        cmpi.w  #40,d4
        bge.s   .dc_go
        moveq   #1,d3
        moveq   #4,d6                   ; col 4 (red)
        cmpi.w  #20,d4
        bge.s   .dc_go
        moveq   #0,d3
.dc_go:
        move.w  #113,d0
        move.w  d2,d1
        addq.w  #1,d1
        move.w  d3,d4
        move.w  d5,-(sp)                ; save mode (d5=1 Select Team, d5=0 Squad/Opponents)
        move.w  d6,d5                   ; d5 = colour
        bsr.w   v14_draw_circle
        move.w  (sp)+,d5

        tst.w   d5
        beq.s   .drf_dn

        ; Also draw "LAST XI" button once on Select Team title bar if a Last XI exists!
        tst.b   v14_sel_btn_drawn
        bne.s   .drf_dn
        st      v14_sel_btn_drawn
        bsr.s   v14_draw_lastxi_btn

.drf_dn:
        movem.l (sp)+,d0-d6/a0-a3
        addq.w  #6,d1                   ; displaced $013352..$013359
        addq.w  #2,d7
        jmp     $0131ca.l

; Returns d0.w = 1 if active human manager has a saved Last XI, else 0
v14_has_last_xi:
        movem.l d1/a2,-(sp)
        moveq   #0,d0
        move.b  hs_cur_p(pc),d0
        mulu.w  #26,d0
        lea     v14_last_xi(pc),a2
        adda.w  d0,a2
        tst.w   (a2)
        smi     d0
        not.b   d0
        andi.w  #1,d0
        movem.l (sp)+,d1/a2
        rts

; Draw "LAST XI" button on Select Team (x=154..204, y=7..17) only if a Last XI exists
v14_draw_lastxi_btn:
        bsr.w   v14_has_last_xi
        tst.w   d0
        beq.s   .no_btn
        movem.l d0-d4/a3,-(sp)
        move.w  #154,d0
        moveq   #7,d1
        move.w  #204,d2
        moveq   #17,d3
        moveq   #0,d4                   ; black border
        jsr     l92_fill_rect.l
        move.w  #155,d0
        moveq   #8,d1
        move.w  #203,d2
        moveq   #16,d3
        moveq   #2,d4                   ; dark blue fill (matches native PM buttons)
        jsr     l92_fill_rect.l
        lea     v14_str_lastxi(pc),a3
        move.w  #158,d0
        moveq   #10,d1
        moveq   #14,d2                  ; yellow text
        jsr     l92_draw_str.l
        movem.l (sp)+,d0-d4/a3
.no_btn:
        rts

; ---------------------------------------------------------------------------
; Select Team Event Hook ($011056): handle "LAST XI" click or 'L' key!
; ---------------------------------------------------------------------------
v14_sel_event:
        jsr     -$7ff8(a4)              ; wait for event (d0.w = widget, high word = key)
        tst.w   d0
        bne.s   .se_chk_btn
        ; Keyboard press! Check 'L' (scancode $26) -> apply Last XI!
        move.l  d0,-(sp)
        swap    d0
        cmpi.w  #$26,d0                 ; 'L' key?
        beq.s   .se_key_l
        move.l  (sp)+,d0
        jmp     $01105c.l               ; original F1..F4 tactics key check

.se_key_l:
        addq.l  #4,sp
        bsr.s   v14_apply_last_xi
        jmp     $011056.l

.se_chk_btn:
        ; Check if mouse click landed inside our "LAST XI" button (x=154..204, y=7..17)!
        cmpi.w  #154,-$3a2e(a4)
        blt.s   .se_orig
        cmpi.w  #204,-$3a2e(a4)
        bgt.s   .se_orig
        cmpi.w  #7,-$3a2c(a4)
        blt.s   .se_orig
        cmpi.w  #17,-$3a2c(a4)
        bgt.s   .se_orig
        bsr.w   v14_has_last_xi
        tst.w   d0
        beq.s   .se_orig
        bsr.s   v14_apply_last_xi
        jmp     $011056.l

.se_orig:
        jmp     $011072.l               ; original Select Team widget dispatch!

; Restore saved Last XI for active human manager (hs_cur_p)
v14_apply_last_xi:
        movem.l d0-d5/a0-a3/a5,-(sp)
        moveq   #0,d0
        move.b  hs_cur_p(pc),d0
        mulu.w  #26,d0                  ; 13 words = 26 bytes per player
        lea     v14_last_xi(pc),a2
        adda.w  d0,a2
        ; Check if any saved lineup exists (first entry >= 0)
        tst.w   (a2)
        bmi.w   .alx_dn

        ; 1. Clear all current shirts on active club
        movea.l -$2e78(a4),a0
        lea     $2c(a0),a1
.alx_c: move.w  (a1)+,d0
        bmi.s   .alx_asg
        mulu.w  #$2a,d0
        add.l   -$2e80(a4),d0
        movea.l d0,a5
        clr.b   $15(a5)
        bra.s   .alx_c

        ; 2. Assign saved players to shirts 1..12, 14 if still in club & eligible!
.alx_asg:
        moveq   #0,d2                   ; slot 0..12 (shirt = 1..12, 14)
.alx_lp:
        move.w  (a2)+,d3                ; saved player idx
        bmi.s   .alx_nx
        ; Verify player d3 is still in club a0
        lea     $2c(a0),a1
.alx_f: move.w  (a1)+,d0
        bmi.s   .alx_nx                 ; no longer in squad
        cmp.w   d0,d3
        bne.s   .alx_f
        ; Verify not injured and not suspended
        mulu.w  #$2a,d3
        add.l   -$2e80(a4),d3
        movea.l d3,a5
        tst.b   $16(a5)
        bne.s   .alx_nx
        move.b  $17(a5),d0
        andi.w  #3,d0
        bne.s   .alx_nx
        ; Map slot 0..11 -> shirt 1..12, slot 12 -> shirt 14
        move.w  d2,d0
        addq.w  #1,d0
        cmpi.w  #13,d0
        bne.s   .alx_sh
        moveq   #14,d0
.alx_sh:
        move.b  d0,$15(a5)
.alx_nx:
        addq.w  #1,d2
        cmpi.w  #13,d2
        blt.s   .alx_lp

        ; 3. Redraw squad list (sub_0131b4 with d5=1)
        moveq   #7,d0
        jsr     $017f3a.l
        jsr     -$7ffe(a4)              ; clear widget 7
        moveq   #1,d5
        movea.l -$2e78(a4),a0
        jsr     $0131b4.l
        bsr.w   v14_draw_lastxi_btn

.alx_dn:
        movem.l (sp)+,d0-d5/a0-a3/a5
        rts

; ---------------------------------------------------------------------------
; Select Team Done Hook ($01123c): Save current XI into v14_last_xi[hs_cur_p]!
; ---------------------------------------------------------------------------
v14_sel_done_chk:
        clr.b   v14_sel_btn_drawn
        movem.l d0-d3/a0-a2/a5,-(sp)
        moveq   #0,d0
        move.b  hs_cur_p(pc),d0
        mulu.w  #26,d0
        lea     v14_last_xi(pc),a2
        adda.w  d0,a2
        ; Clear 13 slots to -1
        movea.l a2,a1
        moveq   #12,d1
.slx_c: move.w  #-1,(a1)+
        dbra    d1,.slx_c
        ; Record player idx for shirts 1..12 (slot 0..11) and 14 (slot 12)
        movea.l -$2e78(a4),a0
        lea     $2c(a0),a1
.slx_l: move.w  (a1)+,d0
        bmi.s   .slx_dn
        move.w  d0,d1
        mulu.w  #$2a,d1
        add.l   -$2e80(a4),d1
        movea.l d1,a5
        moveq   #0,d2
        move.b  $15(a5),d2
        beq.s   .slx_l
        cmpi.w  #14,d2
        bne.s   .slx_n14
        moveq   #12,d2
        bra.s   .slx_st
.slx_n14:
        cmpi.w  #12,d2
        bgt.s   .slx_l
        subq.w  #1,d2
.slx_st:
        add.w   d2,d2
        move.w  d0,0(a2,d2.w)
        bra.s   .slx_l
.slx_dn:
        movem.l (sp)+,d0-d3/a0-a2/a5
        movea.l -$2e78(a4),a0           ; displaced $01123c..$011243
        move.w  d7,$62(a0)
        jmp     $011244.l

; ---------------------------------------------------------------------------
; Transfer Deadline Indicator (Week 22)
; 1. Hooked at $0119d0: if week >= 22, show friendly "TRANSFER WINDOW CLOSED"
;    modal instead of silently ignoring the click!
; 2. Hooked at $0119ee: draw "DEADLINE WK 22" badge on Transfer List title bar!
; ---------------------------------------------------------------------------
v14_tr_deadline_chk:
        move.w  $0123a6.l,d0            ; real per-country transfer deadline week!
        cmp.w   -$2d7c(a4),d0           ; d0 - cur_week: if cur_week < d0 -> open!
        bgt.s   .tdc_open
        lea     v14_str_closed(pc),a0
        bsr.w   hs_show_handoff
        jmp     $011bac.l               ; return cleanly to Main Office
.tdc_open:
        jmp     $0119da.l               ; proceed into Transfer List

v14_tr_draw_badge:
        jsr     $011bae.l               ; displaced $0119ee
        movem.l d0-d7/a0-a6,-(sp)
        ; Format "DL LEFT:NNW" into -$2f94(a4) (prefix is 8 bytes -> EVEN a2 for itoa!)
        lea     -$2f94(a4),a2
        lea     v14_str_dl_pre(pc),a3
.db_cp: move.b  (a3)+,(a2)+
        bne.s   .db_cp
        subq.l  #1,a2
        move.w  $0123a6.l,d0            ; real per-country transfer deadline week
        sub.w   -$2d7c(a4),d0
        bgt.s   .db_pos
        moveq   #0,d0
.db_pos:
        jsr     -$7f86(a4)              ; append weeks left (a2 is EVEN!)
.db_e:  tst.b   (a2)+
        bne.s   .db_e
        subq.l  #1,a2
        lea     v14_str_dl_suf(pc),a3
.db_c2: move.b  (a3)+,(a2)+
        bne.s   .db_c2

        ; Draw badge in top-right of Transfer List title bar (x=196, y=25)
        tst.l   ui_logbase.l
        bne.s   .db_lb
        move.w  #3,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,ui_logbase.l
.db_lb:
        lea     -$2f94(a4),a3
        move.w  #214,d0
        moveq   #10,d1
        moveq   #15,d2                  ; bright white inside dark green title bar
        jsr     l92_draw_str.l
        movem.l (sp)+,d0-d7/a0-a6
        moveq   #0,d0                   ; displaced $0119f2
        jmp     $0119f4.l

; ---------------------------------------------------------------------------
; 5-Match Club Form Renderer (called from league92.s Division Tables via $16c06c)
; In: a5 = club ptr, d1.w = screen Y
; Draws 5 chars (W/D/L/-) at x=282..311
; ---------------------------------------------------------------------------
v14_draw_club_form:
        movem.l d0-d6/a0/a3,-(sp)
        move.l  a5,d0
        sub.l   -$2e94(a4),d0
        divu.w  #100,d0
        andi.w  #$ffff,d0
        cmpi.w  #V14_MAX_CLUBS,d0
        bge.s   .dcf_dn
        add.w   d0,d0
        lea     v14_club_form(pc),a0
        move.w  0(a0,d0.w),d5           ; 10-bit form (bits 9..8 oldest, 1..0 newest)
        move.w  #282,d0                 ; start X
        moveq   #4,d6                   ; 5 slots (shift 8, 6, 4, 2, 0)
.dcf_lp:
        move.w  d6,d3
        add.w   d3,d3
        move.w  d5,d4
        lsr.w   d3,d4
        andi.w  #3,d4                   ; 0=none, 1=W, 2=D, 3=L
        beq.s   .dcf_none
        cmpi.w  #1,d4
        beq.s   .dcf_w
        cmpi.w  #2,d4
        beq.s   .dcf_d
        lea     v14_ch_l(pc),a3
        moveq   #13,d2                  ; bright red/magenta on scr22 palette
        bra.s   .dcf_drw
.dcf_w: lea     v14_ch_w(pc),a3
        moveq   #15,d2                  ; bright white on scr22 palette
        bra.s   .dcf_drw
.dcf_d: lea     v14_ch_d(pc),a3
        moveq   #11,d2                  ; bright yellow
        bra.s   .dcf_drw
.dcf_none:
        lea     v14_ch_dash(pc),a3
        moveq   #1,d2                   ; dim
.dcf_drw:
        jsr     l92_draw_str.l
        addq.w  #6,d0
        dbra    d6,.dcf_lp
.dcf_dn:
        movem.l (sp)+,d0-d6/a0/a3
        rts

; ---------------------------------------------------------------------------
; Division Top Scorers (Golden Boot) Screen ($16c060)
; In: d7.w = initial division (1..4)
; ---------------------------------------------------------------------------
v14_top_scorers_screen:
        movem.l d0-d7/a0-a6,-(sp)
        bsr.w   v14_enter_ui
.ts_redraw:
        ; Collect Top 15 scorers in division d7 into v14_top_buf (15 x 4B: .w goals, .w idx)
        lea     v14_top_buf(pc),a0
        moveq   #14,d0
.ts_clr:
        clr.w   (a0)+                   ; goals = 0
        move.w  #-1,(a0)+               ; idx = -1
        dbra    d0,.ts_clr

        movea.l -$2e80(a4),a5           ; players base
        moveq   #0,d6                   ; player idx 0..2599
.ts_scan:
        move.b  $07(a5),d0              ; club idx
        bmi.s   .ts_nxt
        cmp.b   $06(a5),d7              ; in division d7?
        bne.s   .ts_nxt
        moveq   #0,d1
        move.b  $20(a5),d1              ; Goals This yr
        beq.s   .ts_nxt                 ; skip 0-goal players
        ; Check if d1 > last slot (slot 14)
        lea     v14_top_buf(pc),a0
        cmp.w   14*4(a0),d1
        ble.s   .ts_nxt
        ; Insertion sort into top 15
        moveq   #14,d2
.ts_ins:
        tst.w   d2
        beq.s   .ts_put
        move.w  d2,d3
        subq.w  #1,d3
        lsl.w   #2,d3
        cmp.w   0(a0,d3.w),d1
        ble.s   .ts_put
        move.l  0(a0,d3.w),4(a0,d3.w)   ; shift down
        subq.w  #1,d2
        bra.s   .ts_ins
.ts_put:
        lsl.w   #2,d2
        move.w  d1,0(a0,d2.w)
        move.w  d6,2(a0,d2.w)
.ts_nxt:
        adda.l  #$2a,a5
        addq.w  #1,d6
        cmpi.w  #V14_MAX_PLRS,d6
        blt.s   .ts_scan

        ; Clear screen & draw header
        bsr.w   v14_cls_card
        lea     v14_str_ts_hdr(pc),a3
        move.w  #62,d0
        moveq   #12,d1
        moveq   #11,d2                  ; yellow
        jsr     l92_draw_str.l
        move.w  d7,d3
        move.w  #212,d0
        moveq   #12,d1
        moveq   #11,d2
        bsr.w   v14_draw_num

        ; Column header bar y=26..34
        moveq   #12,d0
        moveq   #26,d1
        move.w  #307,d2
        moveq   #34,d3
        moveq   #3,d4
        jsr     l92_fill_rect.l
        lea     v14_str_ts_col(pc),a3
        moveq   #16,d0
        moveq   #28,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        ; Draw 15 rows (y=38 + row*9)
        lea     v14_top_buf(pc),a2
        moveq   #0,d5                   ; row 0..14
.ts_row:
        move.w  (a2)+,d4                ; goals
        move.w  (a2)+,d6                ; player idx
        bmi.w   .ts_empty_chk
        move.w  d5,d1
        mulu.w  #9,d1
        addi.w  #38,d1                  ; screen Y

        ; Look up player & club
        move.w  d6,d0
        mulu.w  #$2a,d0
        add.l   -$2e80(a4),d0
        movea.l d0,a5                   ; player ptr
        moveq   #0,d0
        move.b  $07(a5),d0
        mulu.w  #100,d0
        add.l   -$2e94(a4),d0
        movea.l d0,a6                   ; club ptr

        ; Colour: bright yellow (11) if human club, white (4) otherwise
        moveq   #4,d2
        tst.w   $28(a6)
        beq.s   .ts_c
        moveq   #11,d2
.ts_c:
        ; Rank
        move.w  d5,d3
        addq.w  #1,d3
        moveq   #16,d0
        bsr.w   v14_draw_num
        ; Player name via native sub_014dac(a5) -> a3
        movem.l d1-d2/d4-d5/a2/a6,-(sp)
        jsr     $014dac.l               ; a3 = player name string
        movem.l (sp)+,d1-d2/d4-d5/a2/a6
        moveq   #40,d0
        jsr     l92_draw_str.l
        ; Club name
        lea     (a6),a3
        move.w  #164,d0
        jsr     l92_draw_str.l
        ; Goals
        move.w  d4,d3
        move.w  #286,d0
        bsr.w   v14_draw_num

        addq.w  #1,d5
        cmpi.w  #15,d5
        blt.w   .ts_row
        bra.s   .ts_footer

.ts_empty_chk:
        tst.w   d5
        bne.s   .ts_footer
        lea     v14_str_no_goals(pc),a3
        moveq   #74,d0
        moveq   #84,d1
        moveq   #15,d2
        jsr     l92_draw_str.l

.ts_footer:
        lea     v14_str_ts_foot(pc),a3
        moveq   #28,d0
        move.w  #184,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        ; Wait for key ('1'..'4' switches division, Esc or click exits!)
        clr.w   -$3a24(a4)
        jsr     -$7ff8(a4)
        tst.w   d1
        bne.s   .ts_exit                ; mouse click -> exit
        cmpi.b  #$1b,d0
        beq.s   .ts_exit
        subi.b  #'0',d0
        cmpi.b  #1,d0
        blt.s   .ts_exit
        andi.w  #7,d0
        cmp.w   cur_num_divs(pc),d0
        bgt.s   .ts_exit
        move.w  d0,d7
        bra.w   .ts_redraw

.ts_exit:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; Career Honours / Trophy Cabinet Screen ($16c064)
; ---------------------------------------------------------------------------
v14_honours_screen:
        movem.l d0-d7/a0-a6,-(sp)
        bsr.w   v14_enter_ui
        bsr.w   v14_cls_card

        lea     v14_str_hon_hdr(pc),a3
        moveq   #68,d0
        moveq   #12,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        ; Column header bar y=28..36
        moveq   #12,d0
        moveq   #28,d1
        move.w  #307,d2
        moveq   #36,d3
        moveq   #3,d4
        jsr     l92_fill_rect.l
        lea     v14_str_hon_col(pc),a3
        moveq   #16,d0
        moveq   #30,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        ; Ensure current player's slot is fresh
        moveq   #0,d0
        move.b  hs_cur_p(pc),d0
        bsr.w   hs_save_player

        ; Draw 1..4 human manager rows (y=48 + p*28)
        moveq   #0,d5                   ; p = 0..hs_num_players-1
.hs_lp:
        moveq   #0,d0
        move.b  hs_num_players(pc),d0
        cmp.w   d0,d5
        bge.w   .hs_foot

        move.w  d5,d1
        mulu.w  #28,d1
        addi.w  #48,d1                  ; row Y

        ; Slot ptr -> a5, trophies ptr -> a6
        move.w  d5,d0
        lsl.w   #8,d0
        lea     hs_slots(pc),a5
        adda.w  d0,a5
        move.w  d5,d0
        lsl.w   #3,d0
        lea     v14_trophies(pc),a6
        adda.w  d0,a6

        ; Club name (line 1) & Manager name (line 2)
        movea.l HS_OFF_CLUB(a5),a3
        moveq   #16,d0
        moveq   #11,d2                  ; yellow
        jsr     l92_draw_str.l
        lea     HS_OFF_MGRNAME(a5),a3
        moveq   #16,d0
        addq.w  #8,d1
        moveq   #15,d2                  ; cyan-white
        jsr     l92_draw_str.l
        subq.w  #8,d1

        ; Stats: Seasons(0), Titles(1), G.Boot(2), BestPos(3)
        moveq   #0,d3
        move.b  0(a6),d3                ; Seasons
        move.w  #156,d0
        moveq   #4,d2
        bsr.w   v14_draw_num

        moveq   #0,d3
        move.b  1(a6),d3                ; Div Titles
        move.w  #202,d0
        bsr.w   v14_draw_num

        moveq   #0,d3
        move.b  2(a6),d3                ; Golden Boots
        move.w  #248,d0
        bsr.w   v14_draw_num

        moveq   #0,d3
        move.b  3(a6),d3                ; Best Finish
        beq.s   .hs_nb
        move.w  #286,d0
        bsr.w   v14_draw_num
.hs_nb:
        addq.w  #1,d5
        bra.w   .hs_lp

.hs_foot:
        lea     hs_str_press(pc),a3
        moveq   #92,d0
        move.w  #178,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        clr.w   -$3a24(a4)
        jsr     -$7ff8(a4)
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; End-of-Season Awards & Summer Reset ($16c038, called at start of pw_season_end)
; ---------------------------------------------------------------------------
v14_season_awards:
        movem.l d0-d7/a0-a6,-(sp)

        ; Save active player's slot first
        moveq   #0,d0
        move.b  hs_cur_p(pc),d0
        bsr.w   hs_save_player

        ; Increment Seasons Played & update Best Finish / Titles for each human
        moveq   #0,d5
.sa_hlp:
        moveq   #0,d0
        move.b  hs_num_players(pc),d0
        cmp.w   d0,d5
        bge.s   .sa_gb
        move.w  d5,d0
        lsl.w   #8,d0
        lea     hs_slots(pc),a5
        adda.w  d0,a5
        movea.l HS_OFF_CLUB(a5),a2      ; human club ptr
        move.w  d5,d0
        lsl.w   #3,d0
        lea     v14_trophies(pc),a6
        adda.w  d0,a6
        addq.b  #1,0(a6)                ; Seasons Played++

        ; Compute human club's league position in its division (1 + #clubs with more pts)
        move.w  $16(a2),d7              ; division 1..4
        move.w  $1e(a2),d4              ; pts
        moveq   #1,d3                   ; pos = 1
        movea.l -$2e94(a4),a0
        move.w  cur_total_teams(pc),d6
        subq.w  #1,d6
.sa_pos:
        cmpa.l  a0,a2
        beq.s   .sa_pnx
        cmp.w   $16(a0),d7
        bne.s   .sa_pnx
        cmp.w   $1e(a0),d4
        bge.s   .sa_pnx
        addq.w  #1,d3
.sa_pnx:
        adda.l  #$64,a0
        dbra    d6,.sa_pos

        ; Update Best Finish (3(a6)) & Div Titles (1(a6))
        moveq   #0,d0
        move.b  3(a6),d0
        beq.s   .sa_bf
        cmp.w   d0,d3
        bge.s   .sa_chk1
.sa_bf: move.b  d3,3(a6)
.sa_chk1:
        cmpi.w  #1,d3
        bne.s   .sa_hnx
        addq.b  #1,1(a6)                ; Division Champion!
.sa_hnx:
        addq.w  #1,d5
        bra.s   .sa_hlp

.sa_gb:
        ; Find overall Top Scorer across the league & credit Golden Boot if human club!
        movea.l -$2e80(a4),a5
        moveq   #0,d4                   ; best goals
        suba.l  a3,a3                   ; best player ptr
        move.w  #V14_MAX_PLRS-1,d6
.sa_glp:
        tst.b   $07(a5)
        bmi.s   .sa_gnx
        moveq   #0,d0
        move.b  $20(a5),d0
        cmp.w   d4,d0
        ble.s   .sa_gnx
        move.w  d0,d4
        movea.l a5,a3
.sa_gnx:
        adda.l  #$2a,a5
        dbra    d6,.sa_glp

        move.l  a3,d0
        beq.s   .sa_show
        moveq   #0,d0
        move.b  $07(a3),d0
        mulu.w  #100,d0
        add.l   -$2e94(a4),d0
        movea.l d0,a2                   ; top scorer's club
        tst.w   $28(a2)
        beq.s   .sa_show
        ; Credit Golden Boot to owning human slot
        moveq   #0,d5
.sa_gbf:
        moveq   #0,d0
        move.b  hs_num_players(pc),d0
        cmp.w   d0,d5
        bge.s   .sa_show
        move.w  d5,d0
        lsl.w   #8,d0
        lea     hs_slots(pc),a5
        adda.w  d0,a5
        cmpa.l  HS_OFF_CLUB(a5),a2
        bne.s   .sa_gbn
        move.w  d5,d0
        lsl.w   #3,d0
        lea     v14_trophies(pc),a6
        addq.b  #1,2(a6,d0.w)           ; Golden Boot++
        bra.s   .sa_show
.sa_gbn:
        addq.w  #1,d5
        bra.s   .sa_gbf

.sa_show:
        ; Show crisp End-of-Season Awards card!
        movem.l d4/a3,-(sp)
        bsr.w   v14_enter_ui
        bsr.w   v14_cls_card
        lea     v14_str_aw_hdr(pc),a3
        moveq   #74,d0
        moveq   #16,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        movem.l (sp)+,d4/a3

        ; Display Golden Boot winner if goals > 0
        move.l  a3,d0
        beq.s   .sa_wait
        movea.l a3,a5
        lea     v14_str_gb_lbl(pc),a3
        moveq   #36,d0
        moveq   #56,d1
        moveq   #15,d2
        jsr     l92_draw_str.l
        movem.l d4/a5,-(sp)
        jsr     $014dac.l               ; a3 = player name
        movem.l (sp)+,d4/a5
        moveq   #36,d0
        moveq   #72,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        move.w  d4,d3
        move.w  #220,d0
        moveq   #72,d1
        moveq   #4,d2
        bsr.w   v14_draw_num
        lea     v14_str_goals(pc),a3
        move.w  #244,d0
        moveq   #72,d1
        moveq   #4,d2
        jsr     l92_draw_str.l

.sa_wait:
        lea     hs_str_press(pc),a3
        moveq   #92,d0
        move.w  #164,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        clr.w   -$3a24(a4)
        jsr     -$7ff8(a4)

        ; Summer break reset: restore all fitness to 100%, clear form/matches/streaks!
        lea     v14_fitness(pc),a0
        move.w  #V14_MAX_PLRS-1,d0
        moveq   #100,d1
.sa_rf: move.b  d1,(a0)+
        dbra    d0,.sa_rf
        lea     v14_prev_matches(pc),a0
        move.w  #(V14_MAX_PLRS/4)-1,d0
.sa_rm: clr.l   (a0)+
        dbra    d0,.sa_rm
        lea     v14_bench_streak(pc),a0
        move.w  #(V14_MAX_PLRS/4)-1,d0
.sa_rb: clr.l   (a0)+
        dbra    d0,.sa_rb
        lea     v14_club_form(pc),a0
        move.w  #V14_MAX_CLUBS-1,d0
.sa_rc: clr.w   (a0)+
        dbra    d0,.sa_rc
        lea     v14_prev_pwd(pc),a0
        move.w  #(V14_MAX_CLUBS*3)-1,d0
.sa_rp: clr.b   (a0)+
        dbra    d0,.sa_rp

        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; Direct Unsolicited Human-to-Human Transfer Approach from Division Tables ($16c068)
; In: d7.w = division (1..4), d0.w = clicked table row (0..23)
; Out: d0.w = 1 if modal opened (caller should redraw table), 0 otherwise
; ---------------------------------------------------------------------------
v14_div_row_click:
        movem.l d1-d7/a0-a6,-(sp)
        move.w  d0,d4                   ; target rank (0..23)
        ; Find club in division d7 with rank == d4 (same order as l92_draw_table_panel!)
        movea.l -$2e94(a4),a5
        move.w  cur_total_teams(pc),d6
        subq.w  #1,d6
.drc_f:
        cmp.w   $16(a5),d7
        bne.s   .drc_nx
        ; l92_draw_table_panel places club at rank = $24(a5) (0..N-1)!
        cmp.w   $24(a5),d4
        beq.s   .drc_got
.drc_nx:
        adda.l  #$64,a5
        dbra    d6,.drc_f
.drc_no:
        movem.l (sp)+,d1-d7/a0-a6
        moveq   #0,d0
        rts

.drc_got:
        ; Only allow unsolicited approach on ANOTHER human's club!
        tst.w   $28(a5)
        beq.s   .drc_no
        cmpa.l  -$2e78(a4),a5
        beq.s   .drc_no

        ; Open Club Squad Approach UI for human club a5!
        movea.l a5,a6                   ; a6 = target human club
.drc_draw:
        bsr.w   v14_enter_ui
        bsr.w   v14_cls_card

        ; Header: "APPROACH: <CLUB NAME>"
        lea     v14_str_app_hdr(pc),a3
        moveq   #16,d0
        moveq   #10,d1
        moveq   #11,d2
        jsr     l92_draw_str.l
        lea     (a6),a3
        moveq   #76,d0
        moveq   #10,d1
        moveq   #4,d2
        jsr     l92_draw_str.l

        ; Draw up to 20 squad players (y=24 + row*7)
        lea     $2c(a6),a2
        moveq   #0,d5                   ; row 0..19
.drc_plp:
        move.w  (a2)+,d0
        bmi.w   .drc_pfoot
        cmpi.w  #20,d5
        bge.w   .drc_pfoot
        mulu.w  #$2a,d0
        add.l   -$2e80(a4),d0
        movea.l d0,a5                   ; player ptr
        move.w  d5,d1
        mulu.w  #7,d1
        addi.w  #24,d1

        ; Dim colour if this is the other human's Player-Manager (unapproachable!)
        bsr.w   v14_is_any_pm
        moveq   #4,d2                   ; white
        tst.w   d0
        beq.s   .drc_pc
        moveq   #15,d2                  ; cyan (PM - protected)
.drc_pc:
        movem.l d1-d2/d5/a2/a5-a6,-(sp)
        jsr     $014dac.l               ; a3 = player name
        movem.l (sp)+,d1-d2/d5/a2/a5-a6
        moveq   #16,d0
        jsr     l92_draw_str.l

        ; Age
        moveq   #0,d3
        move.b  $04(a5),d3
        move.w  #146,d0
        bsr.w   v14_draw_num

        ; Position letter (G/D/M/F)
        moveq   #0,d0
        move.b  $05(a5),d0
        lea     v14_pos_ch(pc),a3
        adda.w  d0,a3
        add.w   d0,a3
        move.w  #172,d0
        jsr     l92_draw_str.l

        ; Board valuation via native sub_014de2(a5) -> d1.w (£K)
        movem.l d1-d2/d5/a2/a5-a6,-(sp)
        jsr     $014de2.l
        move.w  d1,d3
        movem.l (sp)+,d1-d2/d5/a2/a5-a6
        move.w  #230,d0
        moveq   #11,d2
        bsr.w   v14_draw_num

        addq.w  #1,d5
        bra.w   .drc_plp

.drc_pfoot:
        ; Footer / Done button at y=178..192
        moveq   #92,d0
        move.w  #178,d1
        move.w  #228,d2
        move.w  #192,d3
        moveq   #3,d4
        jsr     l92_fill_rect.l
        lea     v14_str_done_b(pc),a3
        move.w  #104,d0
        move.w  #182,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

.drc_wait:
        clr.w   -$3a24(a4)
        jsr     -$7ff8(a4)
        tst.w   d1
        beq.s   .drc_exit               ; any key -> exit
        move.w  -$3a2c(a4),d1           ; mouse Y!
        cmpi.w  #174,d1
        bge.s   .drc_exit               ; clicked Done -> exit
        subi.w  #24,d1
        blt.s   .drc_wait
        ext.l   d1
        divu.w  #7,d1                   ; clicked row 0..d5-1
        cmp.w   d5,d1
        bge.s   .drc_wait

        ; Look up clicked player a5
        add.w   d1,d1
        move.w  $2c(a6,d1.w),d0
        bmi.s   .drc_wait
        mulu.w  #$2a,d0
        add.l   -$2e80(a4),d0
        movea.l d0,a5

        ; Block poaching another human's Player-Manager!
        bsr.w   v14_is_any_pm
        tst.w   d0
        bne.s   .drc_wait

        ; Check per-country transfer deadline ($0123a6)!
        move.w  $0123a6.l,d0
        cmp.w   -$2d7c(a4),d0
        bgt.s   .drc_chk_sq
        lea     v14_str_closed(pc),a0
        bsr.w   hs_show_handoff
        bra.w   .drc_draw

.drc_chk_sq:
        ; Check buyer squad size < 24!
        movea.l -$2e78(a4),a0           ; buyer club
        lea     $2c(a0),a1
        moveq   #0,d0
.drc_cnt:
        tst.w   (a1)+
        bmi.s   .drc_cntd
        addq.w  #1,d0
        bra.s   .drc_cnt
.drc_cntd:
        cmpi.w  #24,d0
        bge.s   .drc_exit

        ; Launch live Pass-the-Mouse H2H negotiation!
        ; a0 = buyer club, a1 = seller club (a6), a5 = target player
        movea.l a6,a1
        jsr     $013d74.l               ; enters sub_013d74 -> hs_h2h_chk_13 -> live negotiation!
        bra.w   .drc_draw

.drc_exit:
        movem.l (sp)+,d1-d7/a0-a6
        moveq   #1,d0
        rts

; ---------------------------------------------------------------------------
; UI Helpers for v1.4 full-screen overlays (Top Scorers / Honours / Awards / Squad)
; ---------------------------------------------------------------------------
v14_draw_num:
        movem.l d0/a2-a3,-(sp)
        move.w  d0,-(sp)                ; save X
        move.w  d3,d0
        lea     -$2f94(a4),a2
        jsr     -$7f86(a4)              ; itoa(d3) -> -$2f94(a4)
        movea.l a2,a3
        move.w  (sp)+,d0                ; restore X
        jsr     l92_draw_str.l
        movem.l (sp)+,d0/a2-a3
        rts

v14_enter_ui:
        move.w  #3,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,ui_logbase.l
        tst.b   ui_mouse_held.l
        bne.s   .eu_dw
        st      ui_mouse_held.l
        jsr     -$7f26(a4)
.eu_dw: ; Disable underlying native screen widgets (keep list non-NULL for $017eee!)
        movea.l -$3166(a4),a2
.eu_wl: move.l  a2,d0
        beq.s   .eu_p
        clr.w   $10(a2)
        movea.l (a2),a2
        bra.s   .eu_wl
.eu_p:  pea     cp_palette(pc)
        move.w  #6,-(sp)
        trap    #14
        addq.l  #6,sp
        move.w  #$25,-(sp)
        trap    #14
        addq.l  #2,sp
        rts

v14_cls_card:
        moveq   #0,d0
        moveq   #0,d1
        move.w  #319,d2
        move.w  #199,d3
        moveq   #0,d4
        jsr     l92_fill_rect.l
        moveq   #6,d0
        moveq   #4,d1
        move.w  #313,d2
        move.w  #195,d3
        moveq   #4,d4                   ; white frame
        jsr     l92_fill_rect.l
        moveq   #7,d0
        moveq   #5,d1
        move.w  #312,d2
        move.w  #194,d3
        moveq   #2,d4                   ; navy fill
        jmp     l92_fill_rect.l

; ---------------------------------------------------------------------------
; Save/Load "PM14" Tail (called from hs_post_save_13 / hs_post_load_13)
; ---------------------------------------------------------------------------
v14_save_tail:
        movem.l d0-d2/a0-a2,-(sp)
        ; Write 4-byte magic 'PM14' + fitness(2600) + form(184) + last_xi(104) + trophies(32)
        lea     v14_magic_tag(pc),a0
        move.l  #'PM14',(a0)
        pea     v14_magic_tag(pc)
        move.l  #4,-(sp)
        move.w  -$3866(a4),-(sp)
        move.w  #$40,-(sp)
        trap    #1
        adda.l  #12,sp

        pea     v14_fitness(pc)
        move.l  #V14_MAX_PLRS,-(sp)
        move.w  -$3866(a4),-(sp)
        move.w  #$40,-(sp)
        trap    #1
        adda.l  #12,sp

        pea     v14_club_form(pc)
        move.l  #(V14_MAX_CLUBS*2),-(sp)
        move.w  -$3866(a4),-(sp)
        move.w  #$40,-(sp)
        trap    #1
        adda.l  #12,sp

        pea     v14_last_xi(pc)
        move.l  #(4*13*2+4*8),-(sp)     ; last_xi (104B) + trophies (32B) contiguous!
        move.w  -$3866(a4),-(sp)
        move.w  #$40,-(sp)
        trap    #1
        adda.l  #12,sp
        movem.l (sp)+,d0-d2/a0-a2
        rts

v14_load_tail:
        movem.l d0-d3/a0-a2,-(sp)
        bsr.w   v14_reset_all           ; default clean v1.4 state for older saves
        pea     v14_magic_tag(pc)
        move.l  #4,-(sp)
        move.w  -$3866(a4),-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        adda.l  #12,sp
        cmpi.l  #4,d0
        bne.s   .lt_snap
        cmpi.l  #'PM14',v14_magic_tag
        bne.s   .lt_snap

        pea     v14_fitness(pc)
        move.l  #V14_MAX_PLRS,-(sp)
        move.w  -$3866(a4),-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        adda.l  #12,sp

        pea     v14_club_form(pc)
        move.l  #(V14_MAX_CLUBS*2),-(sp)
        move.w  -$3866(a4),-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        adda.l  #12,sp

        pea     v14_last_xi(pc)
        move.l  #(4*13*2+4*8),-(sp)
        move.w  -$3866(a4),-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        adda.l  #12,sp

.lt_snap:
        ; Snapshot current $22(player) & $18/$1a/$1c(club) so next week's deltas are exact!
        movea.l -$2e80(a4),a0
        lea     v14_prev_matches(pc),a1
        move.w  #V14_MAX_PLRS-1,d0
.lt_sm: move.b  $22(a0),(a1)+
        adda.l  #$2a,a0
        dbra    d0,.lt_sm

        movea.l -$2e94(a4),a0
        lea     v14_prev_pwd(pc),a1
        move.w  cur_total_teams(pc),d0
        subq.w  #1,d0
.lt_sc: move.b  $19(a0),(a1)+           ; low byte of Played ($18.w)
        move.b  $1b(a0),(a1)+           ; low byte of Won ($1a.w)
        move.b  $1d(a0),(a1)+           ; low byte of Drawn ($1c.w)
        adda.l  #$64,a0
        dbra    d0,.lt_sc

        movem.l (sp)+,d0-d3/a0-a2
        rts

; ---------------------------------------------------------------------------
; v14_draw_circle(d0.w=x, d1.w=y, d4.w=level 0..4, d5.w=col 0..15)
; Draws a 6x6 circular energy pie icon directly into ui_logbase (ST Low 4bp).
; ---------------------------------------------------------------------------
v14_draw_circle:
        movem.l d0-d7/a0-a3,-(sp)
        movea.l ui_logbase.l,a0
        move.w  d0,d6                   ; d6 = base x
        move.w  d1,d7                   ; d7 = base y
        mulu.w  #6,d4
        lea     v14_circ_ring(pc),a1
        lea     v14_circ_int(pc),a2
        lea     v14_circ_fills(pc),a3
        adda.w  d4,a3
        moveq   #0,d3                   ; row = 0..5
.row_lp:
        moveq   #0,d0
        move.b  (a1)+,d0                ; ring_mask
        moveq   #0,d1
        move.b  (a3)+,d1                ; fill_mask
        or.b    d1,d0                   ; d0 = pixels in colour d5
        moveq   #0,d2
        move.b  (a2)+,d2                ; interior mask
        not.b   d1
        and.b   d1,d2                   ; d2 = empty interior pixels (col 0)

        moveq   #5,d4                   ; bit 5..0 -> px = base_x + (5 - bit)
.bit_lp:
        btst    d4,d0
        bne.s   .plot_fg
        btst    d4,d2
        beq.s   .nxt_b
        ; Plot background interior (col 0)
        moveq   #0,d1
        bra.s   .do_plot
.plot_fg:
        move.w  d5,d1
.do_plot:
        movem.l d0/d2-d4,-(sp)
        moveq   #5,d0
        sub.w   d4,d0
        add.w   d6,d0                   ; px
        move.w  d7,d2
        add.w   d3,d2                   ; py
        mulu.w  #160,d2
        move.w  d0,d3
        lsr.w   #4,d3
        lsl.w   #3,d3
        add.l   d3,d2                   ; word-group offset in a0
        andi.w  #15,d0
        moveq   #15,d3
        sub.w   d0,d3
        moveq   #1,d0
        lsl.w   d3,d0                   ; d0 = pixel mask
        move.w  d0,d3
        not.w   d3                      ; d3 = ~mask
        moveq   #3,d4                   ; 4 bitplanes
.pl_lp: and.w   d3,0(a0,d2.l)
        lsr.w   #1,d1
        bcc.s   .pl_nx
        or.w    d0,0(a0,d2.l)
.pl_nx: addq.l  #2,d2
        dbra    d4,.pl_lp
        movem.l (sp)+,d0/d2-d4
.nxt_b:
        dbra    d4,.bit_lp
        addq.w  #1,d3
        cmpi.w  #6,d3
        blt.s   .row_lp
        movem.l (sp)+,d0-d7/a0-a3
        rts

v14_circ_ring:  dc.b    $1e,$21,$21,$21,$21,$1e
v14_circ_int:   dc.b    $00,$1e,$1e,$1e,$1e,$00
v14_circ_fills: dc.b    $00,$00,$00,$00,$00,$00 ; 0: Empty
                dc.b    $00,$06,$06,$00,$00,$00 ; 1: 1/4
                dc.b    $00,$06,$06,$06,$06,$00 ; 2: 1/2
                dc.b    $00,$06,$06,$1e,$1e,$00 ; 3: 3/4
                dc.b    $00,$1e,$1e,$1e,$1e,$00 ; 4: Full
                even

; ---------------------------------------------------------------------------
; Player Detail Hook ($01507c): Draw native-style Energy + NN% boxes on Player Detail
; ---------------------------------------------------------------------------
v14_player_detail:
        jsr     $014ea8.l               ; draw native Player Detail screen (a5=player)
        movem.l d0-d6/a0-a3,-(sp)
        move.l  a5,d0
        sub.l   -$2e80(a4),d0
        divu.w  #$2a,d0
        andi.w  #$ffff,d0
        cmpi.w  #V14_MAX_PLRS,d0
        bge.w   .pd_dn
        lea     v14_fitness(pc),a0
        moveq   #0,d5
        move.b  0(a0,d0.w),d5           ; d5 = fitness (0..100)

        tst.l   ui_logbase.l
        bne.s   .pd_lb
        move.w  #3,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,ui_logbase.l
.pd_lb:
        ; Build "<N>%" in -$2f94(a4)
        lea     -$2f94(a4),a2
        move.w  d5,d0
        jsr     -$7f86(a4)              ; itoa -> (a2)
.pd_e:  tst.b   (a2)+
        bne.s   .pd_e
        move.b  #'%',-1(a2)
        clr.b   (a2)

        ; Detect Own-Player Info (wid=3 at y<30) vs Opposition Player Info (y>=30)
        moveq   #3,d0
        jsr     $017f3a.l               ; a2 = widget wid=3 (Position value box)
        move.l  a2,d0
        beq.w   .pd_opp
        cmpi.w  #30,$0a(a2)
        bge.w   .pd_opp

        ; --- Own-Player Info (Squad / Select Team): y=26..36 ---
        ; Draw "Energy" label box (x=200..256, y=26..36)
        move.w  #200,d0
        moveq   #26,d1
        move.w  #256,d2
        moveq   #36,d3
        moveq   #6,d4                   ; col 6 ($222) 1px dark grey border
        jsr     l92_fill_rect.l
        move.w  #201,d0
        moveq   #27,d1
        move.w  #255,d2
        moveq   #35,d3
        moveq   #13,d4                  ; col 13 ($000) pure black interior
        jsr     l92_fill_rect.l
        lea     v14_str_energy(pc),a3
        move.w  #210,d0
        moveq   #28,d1
        moveq   #2,d2                   ; col 2 ($662) yellow
        jsr     l92_draw_str.l

        ; Draw "<N>%" value box (x=263..300, y=26..36)
        move.w  #263,d0
        moveq   #26,d1
        move.w  #300,d2
        moveq   #36,d3
        moveq   #6,d4                   ; col 6 ($222) 1px dark grey border
        jsr     l92_fill_rect.l
        move.w  #264,d0
        moveq   #27,d1
        move.w  #299,d2
        moveq   #35,d3
        moveq   #13,d4                  ; col 13 ($000) pure black interior
        jsr     l92_fill_rect.l

        ; Center "<N>%" inside x=264..299
        move.w  #270,d0                 ; 3 digits + '%' (24px)
        cmpi.w  #100,d5
        bge.s   .pd_own_pct
        move.w  #273,d0                 ; 2 digits + '%' (18px)
        cmpi.w  #10,d5
        bge.s   .pd_own_pct
        move.w  #276,d0                 ; 1 digit + '%' (12px)
.pd_own_pct:
        lea     -$2f94(a4),a3
        moveq   #28,d1
        moveq   #15,d2                  ; col 15 ($777) pure white
        jsr     l92_draw_str.l
        bra.w   .pd_dn

.pd_opp:
        ; --- Opposition Player Info (The Opponents): y=34..45 ---
        ; Clear existing right-hand box area on Position row (x=167..288, y=34..45)
        move.w  #167,d0
        moveq   #34,d1
        move.w  #288,d2
        moveq   #45,d3
        moveq   #5,d4                   ; col 5 ($333) panel grey
        jsr     l92_fill_rect.l

        ; Draw "Energy" label box (x=167..241, y=34..45)
        move.w  #167,d0
        moveq   #34,d1
        move.w  #241,d2
        moveq   #45,d3
        moveq   #12,d4                  ; col 12 ($043) 1px dark teal border
        jsr     l92_fill_rect.l
        move.w  #168,d0
        moveq   #35,d1
        move.w  #240,d2
        moveq   #44,d3
        moveq   #10,d4                  ; col 10 ($000) pure black interior
        jsr     l92_fill_rect.l
        lea     v14_str_energy(pc),a3
        move.w  #186,d0
        moveq   #37,d1
        moveq   #3,d2                   ; col 3 ($740) golden yellow
        jsr     l92_draw_str.l

        ; Draw "<N>%" value box (x=245..288, y=34..45)
        move.w  #245,d0
        moveq   #34,d1
        move.w  #288,d2
        moveq   #45,d3
        moveq   #12,d4                  ; col 12 ($043) 1px dark teal border
        jsr     l92_fill_rect.l
        move.w  #246,d0
        moveq   #35,d1
        move.w  #287,d2
        moveq   #44,d3
        moveq   #10,d4                  ; col 10 ($000) pure black interior
        jsr     l92_fill_rect.l

        ; Center "<N>%" inside x=246..287
        move.w  #255,d0                 ; 3 digits + '%' (24px)
        cmpi.w  #100,d5
        bge.s   .pd_pct
        move.w  #258,d0                 ; 2 digits + '%' (18px)
        cmpi.w  #10,d5
        bge.s   .pd_pct
        move.w  #261,d0                 ; 1 digit + '%' (12px)
.pd_pct:
        lea     -$2f94(a4),a3
        moveq   #37,d1
        moveq   #15,d2                  ; col 15 ($777) pure white
        jsr     l92_draw_str.l
.pd_dn:
        movem.l (sp)+,d0-d6/a0-a3
.pd_wait:
        jsr     -$7ff8(a4)              ; original wait-for-click loop
        beq.s   .pd_wait
        jmp     $015088.l

; ---------------------------------------------------------------------------
; v1.4 Strings & Persistent State Arrays
; ---------------------------------------------------------------------------
v14_str_energy: dc.b    "Energy",0
v14_str_lastxi: dc.b    "LAST XI",0
v14_str_closed: dc.b    "TRANSFER WINDOW CLOSED!",0
v14_str_dl_pre: dc.b    "DL LEFT:",0
v14_str_dl_suf: dc.b    "W",0
v14_str_ts_hdr: dc.b    "TOP SCORERS - DIVISION ",0
v14_str_ts_col: dc.b    "#   PLAYER              CLUB             G",0
v14_str_ts_foot: dc.b   "Keys 1-4: Div  Click/Esc: Back",0
v14_str_no_goals: dc.b  "No goals scored yet.",0
v14_str_hon_hdr: dc.b   "CAREER HONOURS & TROPHIES",0
v14_str_hon_col: dc.b   "CLUB / MANAGER         SZN  TITLES  GB  BEST",0
v14_str_aw_hdr: dc.b    "END OF SEASON AWARDS",0
v14_str_gb_lbl: dc.b    "GOLDEN BOOT WINNER:",0
v14_str_goals:  dc.b    "GOALS",0
v14_str_app_hdr: dc.b   "APPROACH:",0
v14_str_done_b: dc.b    "Click Player / Done",0
v14_ch_w:       dc.b    "W",0
v14_ch_d:       dc.b    "D",0
v14_ch_l:       dc.b    "L",0
v14_ch_dash:    dc.b    "-",0
v14_pos_ch:     dc.b    "?",0,"G",0,"D",0,"M",0,"F",0
v14_sel_btn_drawn: dc.b 0
v14_initialized:   dc.b 0
                even
v14_magic_tag:  dc.l    0
v14_top_buf:    ds.l    15              ; 60 B temp top-15 scorer table

v14_fitness:      ds.b  V14_MAX_PLRS    ; 2,600 B: fitness 0..100 per player
v14_prev_matches: ds.b  V14_MAX_PLRS    ; 2,600 B: prev $22(player) snapshot
v14_bench_streak: ds.b  V14_MAX_PLRS    ; 2,600 B: consecutive weeks benched
v14_club_form:    ds.w  V14_MAX_CLUBS   ;   184 B: 5x2-bit W/D/L form per club
v14_prev_pwd:     ds.b  V14_MAX_CLUBS*3 ;   276 B: prev P/W/D bytes per club
v14_last_xi:      ds.w  4*13            ;   104 B: last XI player idx per human
v14_trophies:     ds.b  4*8             ;    32 B: career trophies per human
                  even
