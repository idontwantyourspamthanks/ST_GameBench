; ---------------------------------------------------------------------------
; Player Manager v1.3 — 1-4 Player Hotseat Multiplayer & 2P Head-to-Head Engine
; Resident inside FILES/PMEXT.BIN ($16c000..$173fff)
; ---------------------------------------------------------------------------

HS_SLOT_SZ      equ     256             ; 256 bytes per player (4 x 256 = 1,024 bytes)
HS_OFF_CLUB     equ     $00             ; .l club ptr (saved as club idx in file!)
HS_OFF_PMPLR    equ     $04             ; .l Player-Manager player ptr (saved as idx!)
HS_OFF_CLBIDX   equ     $08             ; .w -$2e42(a4)
HS_OFF_KIT1     equ     $0a             ; .w -$24c8(a4) Home kit
HS_OFF_KIT2     equ     $0c             ; .w -$24c6(a4) Away kit
HS_OFF_EXP      equ     $0e             ; .w -$2d78(a4)
HS_OFF_FLG1     equ     $10             ; .w -$2e84(a4)
HS_OFF_FLG2     equ     $12             ; .w -$2e82(a4)
HS_OFF_RESIGN   equ     $14             ; .w -$2e7c(a4)
HS_OFF_SACK     equ     $16             ; .w -$2e7a(a4)
HS_OFF_MGRNAME  equ     $18             ; 22 bytes (-$2e58(a4))
HS_OFF_FIN      equ     $30             ; 48 bytes (-$2da8(a4)..-$2d79(a4))
HS_OFF_CAREER   equ     $60             ; 100 bytes (-$2e3c(a4)..-$2dd9(a4))

; ---------------------------------------------------------------------------
; Install v1.3 Hotseat hooks (called from init_countries_12!)
; ---------------------------------------------------------------------------
hs_init_13:
        ; 1. Redirect Main Office wid 8 (Match day, -$7d46+28 = $021970) -> hs_matchday_btn_13
        move.l  #hs_matchday_btn_13,$021970.l
        ; 2. Hook Main Office Week banner ($0112da..$0112e1) -> hs_week_banner_13
        move.w  #$4ef9,$0112da.l
        move.l  #hs_week_banner_13,$0112dc.l
        move.w  #$4e71,$0112e0.l
        ; 3. Hook Match Day pre-match Home/Away dispatcher ($012000) -> hs_match_pre_13
        move.w  #$4ef9,$012000.l
        move.l  #hs_match_pre_13,$012002.l
        ; 4. Hook Save Game before Fclose ($0143ec) -> hs_post_save_13
        move.w  #$4ef9,$0143ec.l
        move.l  #hs_post_save_13,$0143ee.l
        ; 5. Hook Load Game before Fclose ($0145ce) -> hs_post_load_13
        move.w  #$4ef9,$0145ce.l
        move.l  #hs_post_load_13,$0145d0.l
        ; 6. Hook Transfer Negotiation Human-vs-Human ($013d82..$013d89) -> hs_h2h_chk_13
        move.w  #$4ef9,$013d82.l
        move.l  #hs_h2h_chk_13,$013d84.l
        move.w  #$4e71,$013d88.l
        rts

; ---------------------------------------------------------------------------
; Context Save / Load / Switch Helpers (d0.w = player index 0..3)
; ---------------------------------------------------------------------------
hs_save_player:
        movem.l d0-d1/a0-a2,-(sp)
        andi.w  #3,d0
        lsl.w   #8,d0
        lea     hs_slots(pc),a0
        adda.w  d0,a0
        move.l  -$2e78(a4),HS_OFF_CLUB(a0)
        move.l  -$2e74(a4),HS_OFF_PMPLR(a0)
        move.w  -$2e42(a4),HS_OFF_CLBIDX(a0)
        move.w  -$24c8(a4),HS_OFF_KIT1(a0)
        move.w  -$24c6(a4),HS_OFF_KIT2(a0)
        move.w  -$2d78(a4),HS_OFF_EXP(a0)
        move.w  -$2e84(a4),HS_OFF_FLG1(a0)
        move.w  -$2e82(a4),HS_OFF_FLG2(a0)
        move.w  -$2e7c(a4),HS_OFF_RESIGN(a0)
        move.w  -$2e7a(a4),HS_OFF_SACK(a0)
        ; Copy 22-byte manager name (-$2e58(a4))
        lea     -$2e58(a4),a1
        lea     HS_OFF_MGRNAME(a0),a2
        moveq   #10,d1
.sp_nm: move.w  (a1)+,(a2)+
        dbra    d1,.sp_nm
        ; Copy 48-byte weekly finances (-$2da8(a4))
        lea     -$2da8(a4),a1
        lea     HS_OFF_FIN(a0),a2
        moveq   #11,d1
.sp_fn: move.l  (a1)+,(a2)+
        dbra    d1,.sp_fn
        ; Copy 100-byte career history (-$2e3c(a4))
        lea     -$2e3c(a4),a1
        lea     HS_OFF_CAREER(a0),a2
        moveq   #24,d1
.sp_cr: move.l  (a1)+,(a2)+
        dbra    d1,.sp_cr
        movem.l (sp)+,d0-d1/a0-a2
        rts

hs_load_player:
        movem.l d0-d1/a0-a2,-(sp)
        andi.w  #3,d0
        move.b  d0,hs_cur_p
        lsl.w   #8,d0
        lea     hs_slots(pc),a0
        adda.w  d0,a0
        move.l  HS_OFF_CLUB(a0),-$2e78(a4)
        move.l  HS_OFF_PMPLR(a0),-$2e74(a4)
        move.w  HS_OFF_CLBIDX(a0),-$2e42(a4)
        move.w  HS_OFF_KIT1(a0),-$24c8(a4)
        move.w  HS_OFF_KIT2(a0),-$24c6(a4)
        move.w  HS_OFF_EXP(a0),-$2d78(a4)
        move.w  HS_OFF_FLG1(a0),-$2e84(a4)
        move.w  HS_OFF_FLG2(a0),-$2e82(a4)
        move.w  HS_OFF_RESIGN(a0),-$2e7c(a4)
        move.w  HS_OFF_SACK(a0),-$2e7a(a4)
        lea     HS_OFF_MGRNAME(a0),a1
        lea     -$2e58(a4),a2
        moveq   #10,d1
.lp_nm: move.w  (a1)+,(a2)+
        dbra    d1,.lp_nm
        lea     HS_OFF_FIN(a0),a1
        lea     -$2da8(a4),a2
        moveq   #11,d1
.lp_fn: move.l  (a1)+,(a2)+
        dbra    d1,.lp_fn
        lea     HS_OFF_CAREER(a0),a1
        lea     -$2e3c(a4),a2
        moveq   #24,d1
.lp_cr: move.l  (a1)+,(a2)+
        dbra    d1,.lp_cr
        movem.l (sp)+,d0-d1/a0-a2
        rts

; Switch active context to player d0.w (0..3) if different from hs_cur_p
hs_switch_to:
        movem.l d0-d1,-(sp)
        moveq   #0,d1
        move.b  hs_cur_p(pc),d1
        cmp.w   d1,d0
        beq.s   .sw_ok
        move.w  d0,-(sp)
        move.w  d1,d0
        bsr.w   hs_save_player
        move.w  (sp)+,d0
        bsr.w   hs_load_player
.sw_ok: movem.l (sp)+,d0-d1
        rts

; Exported at $16c028: hs_get_player_kits(d0.w = human_tag 1..4) -> d0.w=kit1, d1.w=kit2
hs_get_player_kits:
        move.l  a0,-(sp)
        subq.w  #1,d0
        andi.w  #3,d0
        lsl.w   #8,d0
        lea     hs_slots(pc),a0
        adda.w  d0,a0
        move.w  HS_OFF_KIT1(a0),d0
        move.w  HS_OFF_KIT2(a0),d1
        movea.l (sp)+,a0
        rts

; ---------------------------------------------------------------------------
; 1. New Game Entry: Country Picker -> 1-4 Player Count Picker!
; ---------------------------------------------------------------------------
hs_new_game_13:
        bsr.w   country_picker_12       ; d0 = 0..3 or -1 (cancelled)
        tst.w   d0
        bmi.s   .hng_canc
        move.w  d0,-(sp)                ; save chosen country_id
        bsr.s   hs_pick_num_players     ; d0 = 1..4 or -1 (back to country picker!)
        tst.w   d0
        bmi.s   .hng_back
        move.b  d0,hs_num_players
        clr.b   hs_cur_p
        clr.b   hs_in_matchday
        ; Clear all 4 hotseat slots
        lea     hs_slots(pc),a0
        move.w  #(HS_SLOT_SZ-1),d1
.hng_cl: clr.l  (a0)+
        dbra    d1,.hng_cl
        move.w  (sp)+,d0                ; country_id
        moveq   #1,d1                   ; reset_teams = 1
        bsr.w   apply_country_pack
        movem.l d0-d7/a0-a6,-(sp)       ; displaced $0105c4
        jsr     $6942.w                 ; displaced $0105c8
        bsr.w   v14_reset_all           ; fresh v1.4 fitness/form/last-XI/trophies!
        jmp     $0105cc.l
.hng_back:
        addq.l  #2,sp
        bra.s   hs_new_game_13
.hng_canc:
        jmp     $01054c.l

; Native ST Low 1-4 Players Picker Screen -> returns d0 = 1..4 or -1 (Back/Esc)
hs_pick_num_players:
        movem.l d1-d7/a0-a3,-(sp)
        move.w  #3,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,ui_logbase
        tst.b   ui_mouse_held
        bne.s   .np_mh
        st      ui_mouse_held
        jsr     -$7f26(a4)
.np_mh:
        ; Clear screen (col 0) & draw banner + 4 horizontal cards + Back button
        moveq   #0,d0
        moveq   #0,d1
        move.w  #319,d2
        move.w  #199,d3
        moveq   #0,d4
        jsr     l92_fill_rect.l

        ; Title banner (x=40..279, y=10..25)
        moveq   #40,d0
        moveq   #10,d1
        move.w  #279,d2
        moveq   #25,d3
        moveq   #4,d4
        jsr     l92_fill_rect.l
        moveq   #41,d0
        moveq   #11,d1
        move.w  #278,d2
        moveq   #24,d3
        moveq   #1,d4
        jsr     l92_fill_rect.l
        lea     hs_str_np_hdr(pc),a3
        moveq   #85,d0
        moveq   #15,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

        ; 4 player-count buttons (x=54..265, h=22, y=42, 72, 102, 132)
        lea     hs_np_strs(pc),a1
        moveq   #0,d5
.np_lp: move.w  d5,d6
        mulu.w  #30,d6
        addi.w  #42,d6                  ; y1
        moveq   #54,d0
        move.w  d6,d1
        move.w  #265,d2
        move.w  d6,d3
        addi.w  #21,d3
        moveq   #4,d4                   ; white border
        jsr     l92_fill_rect.l
        addq.w  #1,d0
        addq.w  #1,d1
        subq.w  #1,d2
        subq.w  #1,d3
        moveq   #2,d4                   ; azure fill
        jsr     l92_fill_rect.l
        movea.l a1,a3
        moveq   #72,d0
        move.w  d6,d1
        addq.w  #8,d1
        moveq   #11,d2                  ; bright yellow
        jsr     l92_draw_str.l
.np_as: tst.b   (a1)+
        bne.s   .np_as
        addq.w  #1,d5
        cmpi.w  #4,d5
        blt.s   .np_lp

        ; Back button (x=116..203, y=172..188)
        moveq   #116,d0
        move.w  #172,d1
        move.w  #203,d2
        move.w  #188,d3
        moveq   #4,d4
        jsr     l92_fill_rect.l
        moveq   #117,d0
        move.w  #173,d1
        move.w  #202,d2
        move.w  #187,d3
        moveq   #10,d4
        jsr     l92_fill_rect.l
        lea     hs_str_back(pc),a3
        move.w  #148,d0
        move.w  #178,d1
        moveq   #11,d2
        jsr     l92_draw_str.l

.np_wt: jsr     -$7ff8(a4)
        tst.w   d1
        beq.s   .np_key
        move.w  -$3a2e(a4),d2
        move.w  -$3a2c(a4),d3
        cmpi.w  #172,d3
        blt.s   .np_btn
        cmpi.w  #188,d3
        bgt.s   .np_wt
        cmpi.w  #116,d2
        blt.s   .np_wt
        cmpi.w  #203,d2
        bgt.s   .np_wt
        bra.s   .np_bk
.np_btn:
        cmpi.w  #54,d2
        blt.s   .np_wt
        cmpi.w  #265,d2
        bgt.s   .np_wt
        subi.w  #42,d3
        bmi.s   .np_wt
        ext.l   d3
        divu.w  #30,d3                  ; low = idx 0..3, high = rem 0..29
        cmpi.w  #4,d3
        bge.s   .np_wt
        move.w  d3,d0
        swap    d3
        cmpi.w  #22,d3
        bge.s   .np_wt
        addq.w  #1,d0                   ; 1..4
        bra.s   .np_ret
.np_key:
        cmpi.b  #$1b,d0
        beq.s   .np_bk
        subi.b  #'0',d0
        cmpi.b  #1,d0
        blt.s   .np_wt
        cmpi.b  #4,d0
        bgt.s   .np_wt
        andi.w  #7,d0
        bra.s   .np_ret
.np_bk: moveq   #-1,d0
.np_ret:
        movem.l (sp)+,d1-d7/a0-a3
        rts

; ---------------------------------------------------------------------------
; 2. After scr4.men + club_kit_picker: loop for Players 2..4 in Tier 3!
; ---------------------------------------------------------------------------
hs_after_scr4_13:
        ; Tag active club with player number 1..4 ($28(club) = hs_cur_p + 1)
        moveq   #0,d0
        move.b  hs_cur_p(pc),d0
        bne.s   .hs4_ny
        move.w  -$2d7a(a4),hs_start_year ; lock Player 1's starting year for all managers!
.hs4_ny:
        movea.l -$2e78(a4),a0
        move.w  d0,d1
        addq.w  #1,d1
        move.w  d1,$28(a0)              ; $28(club) = 1, 2, 3, or 4!
        ; Update -$2e42(a4) (global club index) & save player slot
        move.l  a0,d1
        sub.l   -$2e94(a4),d1
        divu.w  #100,d1
        move.w  d1,-$2e42(a4)
        bsr.w   hs_save_player

        ; More players to set up?
        addq.w  #1,d0
        cmp.b   hs_num_players(pc),d0
        bge.w   .hs4_all_done

        ; Advance to next UNUSED club in Tier 3 (-$2e8c(a4), first with $28(a0)==0)!
        move.b  d0,hs_cur_p
        movea.l -$2e8c(a4),a0           ; Tier 3 base club ptr
.hs4_find:
        tst.w   $28(a0)                 ; already owned by an earlier human manager?
        beq.s   .hs4_got
        adda.w  #100,a0
        bra.s   .hs4_find
.hs4_got:
        move.l  a0,-$2e78(a4)
        move.l  a0,d1
        sub.l   -$2e94(a4),d1
        divu.w  #100,d1
        move.w  d1,-$2e42(a4)
        ; Allocate a fresh Player-Manager player struct for this player!
        jsr     $014d3c.l
        movea.l -$2e74(a4),a2
        move.b  #$64,$7(a2)
        ; Pre-fill unique defaults ("PLAYER X" + this club's own name) BEFORE handoff!
        lea     hs_str_plx(pc),a2
        move.b  hs_cur_p(pc),d1
        addi.b  #'1',d1
        move.b  d1,7(a2)
        lea     -$2e58(a4),a3
        jsr     -$7f7a(a4)              ; default Manager Name = "PLAYER 2/3/4"
        movea.l -$2e78(a4),a2           ; default Club Name = Tier 3 club's real name!
        lea     -$2e6e(a4),a3
        jsr     -$7f7a(a4)
        ; Show crisp handoff banner before scr4.men for Player 2..4!
        lea     hs_str_setup(pc),a0
        bsr.w   hs_show_handoff
        ; Load scr4.men & enter setup loop with Starting Year locked to Player 1's year!
        lea     -$7e96(a4),a2
        jsr     $017d0c.l
        moveq   #1,d0
        jsr     $017f3a.l
        lea     -$2e58(a4),a3
        jsr     $017b14.l               ; draw Manager Name (widget 1)
        moveq   #2,d0
        jsr     $017f3a.l
        lea     -$2e6e(a4),a3
        jsr     $017b14.l               ; draw Club Name (widget 2)
        move.w  hs_start_year(pc),d1
        move.w  d1,-$2d7a(a4)           ; keep Player 1's chosen year!
        moveq   #6,d0
        lea     -$7dd1(a4),a3
        jsr     $017b9c.l               ; display locked year in widget 6
        moveq   #6,d0
        jsr     $017f3a.l
        clr.w   $10(a2)                 ; disable widget 6 so P2..P4 cannot time-travel!
        movea.l -$2e74(a4),a5           ; a5 = new Player-Manager struct (needed at $010908!)
        jmp     $0108fa.l               ; skip year reset ($0108e6) & enter scr4 -> club_kit_picker!

.hs4_all_done:
        ; Restore Player 1 as active manager and proceed to squad assignment + League Names!
        moveq   #0,d0
        bsr.w   hs_load_player
        jmp     $010a3e.l

; ---------------------------------------------------------------------------
; 3. Main Office Week Banner ($0112da): append " (P1)" in hotseat! (single line)
; ---------------------------------------------------------------------------
hs_week_banner_13:
        cmpi.b  #1,hs_num_players
        ble.s   .wb_draw
        ; Append " (P<N>)" to -$2f94(a4) -> "Week 1 (P1)" (fits cleanly on 1 line!)
        lea     -$2f94(a4),a0
.wb_e:  tst.b   (a0)+
        bne.s   .wb_e
        subq.l  #1,a0
        move.b  #' ',(a0)+
        move.b  #'(',(a0)+
        move.b  #'P',(a0)+
        move.b  hs_cur_p(pc),d0
        addi.b  #'1',d0
        move.b  d0,(a0)+
        move.b  #')',(a0)+
        clr.b   (a0)
.wb_draw:
        lea     -$2f94(a4),a3
        jsr     $017b14.l
        jmp     $0112e2.l

; ---------------------------------------------------------------------------
; 4. Main Office Match Day Button ($021970 -> replaces $011df2 in hotseat!)
; ---------------------------------------------------------------------------
hs_matchday_btn_13:
        cmpi.b  #1,hs_num_players
        ble.s   .md_single
        ; Save current player's context
        moveq   #0,d0
        move.b  hs_cur_p(pc),d0
        bsr.w   hs_save_player
        addq.w  #1,d0
        cmp.b   hs_num_players(pc),d0
        bge.s   .md_run_all
        ; Hand off to next player for their management turn!
        bsr.w   hs_load_player
        lea     hs_str_turn(pc),a0
        bsr.w   hs_show_handoff
        rts                             ; return straight to Main Office ($0112ae)!

.md_run_all:
        ; Last player clicked Match Day -> run all weekly matches + end-of-week!
        st      hs_in_matchday
        jsr     $011df2.l
        clr.b   hs_in_matchday
        ; Save whoever was active last, then hand off to Player 1 for the new week!
        moveq   #0,d0
        move.b  hs_cur_p(pc),d0
        bsr.w   hs_save_player
        moveq   #0,d0
        bsr.w   hs_load_player
        lea     hs_str_new_wk(pc),a0
        bsr.w   hs_show_handoff
        rts

.md_single:
        jmp     $011df2.l

; ---------------------------------------------------------------------------
; 5. Match Day Pre-Match Dispatcher ($012000): switch context for Home & Away!
;    In: a0 = home club, a1 = away club, (sp) = d0.w (cup flag), 2(sp) = a6
; ---------------------------------------------------------------------------
hs_match_pre_13:
        ; --- Home club (a0) ---
        move.w  $28(a0),d0
        beq.s   .mp_h_ai
        subq.w  #1,d0                   ; player index 0..3
        bsr.w   hs_switch_to
        cmpi.b  #1,hs_num_players
        ble.s   .mp_h_go
        movem.l d0-d1/a0-a1,-(sp)
        lea     hs_str_home(pc),a0
        bsr.w   hs_show_handoff
        movem.l (sp)+,d0-d1/a0-a1
.mp_h_go:
        jsr     $010e46.l               ; The Opponents (Home)
        jsr     $010f9c.l               ; Select Team (Home)
        bra.s   .mp_away
.mp_h_ai:
        movea.l a0,a5
        jsr     $016eee.l               ; AI selects Home XI

.mp_away:
        ; --- Away club (a1) ---
        move.w  $28(a1),d0
        beq.s   .mp_a_ai
        subq.w  #1,d0                   ; player index 0..3
        bsr.w   hs_switch_to
        cmpi.b  #1,hs_num_players
        ble.s   .mp_a_go
        movem.l d0-d1/a0-a1,-(sp)
        lea     hs_str_away(pc),a0
        bsr.w   hs_show_handoff
        movem.l (sp)+,d0-d1/a0-a1
.mp_a_go:
        jsr     $010e46.l               ; The Opponents (Away)
        jsr     $010f9c.l               ; Select Team (Away)
        bra.s   .mp_go
.mp_a_ai:
        movea.l a1,a5
        jsr     $016eee.l               ; AI selects Away XI
.mp_go:
        jmp     $01202c.l               ; pop d0 -> jsr $016682 (Line-Up + KO2 Match!)

; ---------------------------------------------------------------------------
; 6. Save & Load Hotseat State ("HS13" tail, backward-compatible with 1P saves!)
; ---------------------------------------------------------------------------
hs_post_save_13:
        movem.l d0-d7/a0-a3,-(sp)
        moveq   #0,d0
        move.b  hs_cur_p(pc),d0
        bsr.w   hs_save_player
        ; Build portable 1,032-byte HS13 save buffer (converting ptrs -> indices!)
        lea     hs_io_buf(pc),a1
        move.l  #'HS13',(a1)+
        move.b  hs_num_players(pc),(a1)+
        move.b  hs_cur_p(pc),(a1)+
        clr.w   (a1)+
        lea     hs_slots(pc),a0
        moveq   #3,d7
.sv_p:  movea.l a1,a2
        moveq   #63,d6
.sv_cp: move.l  (a0)+,(a2)+
        dbra    d6,.sv_cp
        ; Convert club ptr -> club idx (0..91) and PM player ptr -> player idx (0..2599)
        move.l  HS_OFF_CLUB(a1),d0
        beq.s   .sv_c0
        sub.l   -$2e94(a4),d0
        divu.w  #100,d0
        andi.l  #$ffff,d0
.sv_c0: move.l  d0,HS_OFF_CLUB(a1)
        move.l  HS_OFF_PMPLR(a1),d0
        beq.s   .sv_p0
        sub.l   -$2e80(a4),d0
        divu.w  #42,d0
        andi.l  #$ffff,d0
.sv_p0: move.l  d0,HS_OFF_PMPLR(a1)
        adda.w  #HS_SLOT_SZ,a1
        dbra    d7,.sv_p
        ; GEMDOS Fwrite(handle, 1032, hs_io_buf)
        pea     hs_io_buf(pc)
        move.l  #1032,-(sp)
        move.w  -$3866(a4),-(sp)
        move.w  #$40,-(sp)
        trap    #1
        adda.l  #12,sp
        bsr.w   v14_save_tail           ; append v1.4 "PM14" fitness/form/last-XI/trophies!
        movem.l (sp)+,d0-d7/a0-a3
.sv_close:
        move.w  -$3866(a4),-(sp)        ; displaced $0143ec..$0143f3
        move.w  #$3e,-(sp)
        jmp     $0143f4.l

hs_post_load_13:
        movem.l d0-d7/a0-a3,-(sp)
        move.b  #1,hs_num_players       ; default 1P for v1.1/v1.2 single-player saves!
        clr.b   hs_cur_p
        ; Try reading optional 1,032-byte HS13 tail
        pea     hs_io_buf(pc)
        move.l  #1032,-(sp)
        move.w  -$3866(a4),-(sp)
        move.w  #$3f,-(sp)              ; GEMDOS Fread
        trap    #1
        adda.l  #12,sp
        cmpi.l  #1032,d0
        bne.s   .ld_done
        lea     hs_io_buf(pc),a0
        cmpi.l  #'HS13',(a0)+
        bne.s   .ld_done
        move.b  (a0)+,hs_num_players
        move.b  (a0)+,hs_cur_p
        addq.l  #2,a0
        lea     hs_slots(pc),a1
        moveq   #3,d7
.ld_p:  movea.l a1,a2
        moveq   #63,d6
.ld_cp: move.l  (a0)+,(a2)+
        dbra    d6,.ld_cp
        ; Convert club idx -> live club ptr & player idx -> live player ptr!
        move.l  HS_OFF_CLUB(a1),d0
        mulu.w  #100,d0
        add.l   -$2e94(a4),d0
        move.l  d0,HS_OFF_CLUB(a1)
        move.l  HS_OFF_PMPLR(a1),d0
        mulu.w  #42,d0
        add.l   -$2e80(a4),d0
        move.l  d0,HS_OFF_PMPLR(a1)
        adda.w  #HS_SLOT_SZ,a1
        dbra    d7,.ld_p
        moveq   #0,d0
        move.b  hs_cur_p(pc),d0
        bsr.w   hs_load_player
.ld_done:
        bsr.w   v14_load_tail           ; read optional v1.4 "PM14" tail (or reset cleanly)
        movem.l (sp)+,d0-d7/a0-a3
        move.w  -$3866(a4),-(sp)        ; displaced $0145ce..$0145d5
        move.w  #$3e,-(sp)
        jmp     $0145d6.l

; ---------------------------------------------------------------------------
; Crisp Full-Screen Hotseat Handoff Modal (a0 = header title string)
; Shows: Header, "PLAYER X", Manager Name, Club Name, "Click or Press Space"
; ---------------------------------------------------------------------------
hs_show_handoff:
        movem.l d0-d7/a0-a5,-(sp)
        movea.l a0,a5                   ; save title string
        move.w  #3,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,ui_logbase
        tst.b   ui_mouse_held
        bne.s   .ho_mh
        st      ui_mouse_held
        jsr     -$7f26(a4)
.ho_mh:
        ; Use our clean 16-colour flag palette so colours are always crisp!
        pea     cp_palette(pc)
        move.w  #6,-(sp)
        trap    #14
        addq.l  #6,sp
        move.w  #$25,-(sp)
        trap    #14
        addq.l  #2,sp

        ; Background col 0 + centered card (x=36..283, y=44..155)
        moveq   #0,d0
        moveq   #0,d1
        move.w  #319,d2
        move.w  #199,d3
        moveq   #0,d4
        jsr     l92_fill_rect.l

        moveq   #36,d0
        moveq   #44,d1
        move.w  #283,d2
        move.w  #155,d3
        moveq   #4,d4                   ; white border
        jsr     l92_fill_rect.l
        moveq   #37,d0
        moveq   #45,d1
        move.w  #282,d2
        move.w  #154,d3
        moveq   #1,d4                   ; navy fill
        jsr     l92_fill_rect.l
        moveq   #38,d0
        moveq   #46,d1
        move.w  #281,d2
        moveq   #60,d3
        moveq   #2,d4                   ; azure title strip
        jsr     l92_fill_rect.l

        ; Header title centered in azure strip (y=50)
        movea.l a5,a3
        moveq   #50,d1
        moveq   #11,d2
        bsr.s   .ho_center_str

        ; "PLAYER X" (y=72)
        lea     hs_str_plx(pc),a3
        move.b  hs_cur_p(pc),d0
        addi.b  #'1',d0
        move.b  d0,7(a3)
        moveq   #72,d1
        moveq   #8,d2                   ; gold
        bsr.s   .ho_center_str

        ; Active club name (-$2e78(a4)) (y=92)
        movea.l -$2e78(a4),a3
        moveq   #92,d1
        moveq   #4,d2                   ; crisp white
        bsr.s   .ho_center_str

        ; Active manager name (-$2e58(a4)) (y=108)
        lea     -$2e58(a4),a3
        tst.b   (a3)
        beq.s   .ho_prm
        moveq   #108,d1
        moveq   #15,d2                  ; cyan-white
        bsr.s   .ho_center_str

.ho_prm:
        lea     hs_str_press(pc),a3
        move.w  #136,d1
        moveq   #11,d2                  ; bright yellow
        bsr.s   .ho_center_str

        ; Wait for mouse click or key press!
        clr.w   -$3a24(a4)
        jsr     -$7ff8(a4)
        movem.l (sp)+,d0-d7/a0-a5
        rts

; Center string a3 horizontally at y=d1, col=d2
.ho_center_str:
        movea.l a3,a0
        moveq   #0,d0
.hcs_l: tst.b   (a0)+
        beq.s   .hcs_d
        addq.w  #6,d0
        bra.s   .hcs_l
.hcs_d: neg.w   d0
        addi.w  #320,d0
        asr.w   #1,d0
        jmp     l92_draw_str.l

hs_match_post_13:
        rts

; ---------------------------------------------------------------------------
; Live "Pass-the-Mouse" Human-to-Human Transfer Negotiation ($013d82)
; Entered from sub_013d74 when buyer (a0) is human and seller (a1) != NULL.
;   a0 = buying club ptr, a1 = selling club ptr, a5 = player ptr
; ---------------------------------------------------------------------------
hs_h2h_chk_13:
        tst.w   $28(a1)                 ; is selling club human?
        bne.s   hs_h2h_transfer_13
        jmp     $013d8a.l               ; AI seller -> normal native buy flow

hs_h2h_transfer_13:
        ; Find seller player slot index (0..hs_num_players-1) matching club a1
        moveq   #0,d0
        move.b  hs_num_players(pc),d0
        subq.w  #1,d0
        bmi.w   .h2h_bail
        lea     hs_slots(pc),a2
        moveq   #0,d1
.h2h_fs:
        cmpa.l  HS_OFF_CLUB(a2),a1
        beq.s   .h2h_found
        adda.w  #HS_SLOT_SZ,a2
        addq.w  #1,d1
        dbra    d0,.h2h_fs
.h2h_bail:
        jmp     $013f04.l

.h2h_found:
        moveq   #0,d0
        move.b  hs_cur_p(pc),d0
        cmp.w   d0,d1                   ; safety: cannot negotiate with self
        beq.s   .h2h_bail
        move.b  d0,hs_tr_buyer
        move.b  d1,hs_tr_seller
        move.b  #1,hs_tr_first
        bsr.w   hs_save_player          ; keep buyer's slot up to date

        ; Safely scan Transfer List -$2c9a(a4) for player a5 (NEVER call $012e58 which asserts "PNFITL"!)
        movem.l d0-d1/a0-a2/a5,-(sp)
        move.l  a5,d0
        sub.l   -$2e80(a4),d0
        divu.w  #$2a,d0                 ; d0.w = player index
        lea     -$2c9a(a4),a2
        moveq   #0,d7
.h2h_tl:
        move.w  (a2),d1
        beq.s   .h2h_nlist              ; end of transfer list -> unsolicited approach!
        cmp.w   2(a2),d0
        beq.s   .h2h_flist
        addq.l  #4,a2
        bra.s   .h2h_tl
.h2h_flist:
        move.w  d1,d7                   ; listed asking price (£K)
        bra.s   .h2h_gotp
.h2h_nlist:
        jsr     $014de2.l               ; Board Valuation -> d1.w (£K)
        move.w  d1,d7
        bne.s   .h2h_gotp
        moveq   #10,d7
.h2h_gotp:
        movem.l (sp)+,d0-d1/a0-a2/a5
        move.w  d7,d6
        movem.l d6-d7/a0-a1/a5,-(sp)
        jsr     $0172bc.l               ; d1 = buyer available funds
        movem.l (sp)+,d6-d7/a0-a1/a5
        cmp.w   d1,d6
        ble.s   .h2h_iok
        move.w  d1,d6
.h2h_iok:
        tst.w   d6
        bgt.s   .h2h_buyer_turn
        moveq   #1,d6

; --- Buyer's Turn (scr25.men + sub_013f8c) ---
.h2h_buyer_turn:
        tst.b   hs_tr_first
        bne.s   .h2h_b_draw             ; first bid: buyer already has the mouse
        move.l  a0,-(sp)
        lea     hs_str_tr_cnt(pc),a0
        bsr.w   hs_show_handoff         ; hand mouse back to buyer (hs_cur_p)
        movea.l (sp)+,a0

.h2h_b_draw:
        ; Clamp buyer offer d6 to 1..min(d7, buyer_cash)
        movem.l d6-d7/a0-a1/a5,-(sp)
        jsr     $0172bc.l               ; d1 = buyer available funds
        movem.l (sp)+,d6-d7/a0-a1/a5
        cmp.w   d7,d6
        ble.s   .h2h_bc1
        move.w  d7,d6
.h2h_bc1:
        cmp.w   d1,d6
        ble.s   .h2h_bc2
        move.w  d1,d6
.h2h_bc2:
        tst.w   d6
        bgt.s   .h2h_bc3
        moveq   #1,d6
.h2h_bc3:
        ; Draw native Buyer screen (scr25.men)
        movem.l d6-d7/a0-a1/a5,-(sp)
        lea     -$7ce7(a4),a2           ; "scr25.men"
        jsr     $017d0c.l               ; draw screen
        jsr     $0172bc.l               ; d1 = buyer funds
        moveq   #$3c,d0
        lea     -$7cba(a4),a3           ; "K"
        jsr     $017b9c.l               ; draw available funds
        jsr     $012ed6.l               ; draw player stats
        jsr     $015052.l               ; draw player details
        movem.l (sp)+,d6-d7/a0-a1/a5

        ; Run native Buyer offer UI (returns d6 = offer, or -1 if Quit)
        jsr     $013f8c.l
        tst.w   d6
        bmi.w   .h2h_bail               ; buyer quit -> straight back to market

        ; If seller already countered (not first turn) and buyer matched d7 -> deal!
        tst.b   hs_tr_first
        bne.s   .h2h_go_seller
        cmp.w   d7,d6
        beq.s   .h2h_agreed
.h2h_go_seller:
        clr.b   hs_tr_first

; --- Seller's Turn (scr26.men + sub_014112) ---
.h2h_seller_turn:
        ; Pass-the-mouse handoff for Seller
        movem.l d6-d7/a0-a1/a5,-(sp)
        moveq   #0,d0
        move.b  hs_tr_seller(pc),d0
        bsr.w   hs_load_player          ; load seller's name/club for handoff card
        lea     hs_str_tr_in(pc),a0
        bsr.w   hs_show_handoff
        moveq   #0,d0
        move.b  hs_tr_buyer(pc),d0
        bsr.w   hs_load_player          ; restore buyer's a4 context immediately
        movem.l (sp)+,d6-d7/a0-a1/a5

        ; Ensure seller counter d7 >= buyer offer d6
        cmp.w   d6,d7
        bge.s   .h2h_s_draw
        move.w  d6,d7
.h2h_s_draw:
        ; Draw native Seller screen (scr26.men)
        movem.l d6-d7/a0-a1/a5,-(sp)
        lea     -$7cdd(a4),a2           ; "scr26.men"
        jsr     $017d0c.l               ; draw screen
        jsr     $015052.l               ; draw player details
        lea     (a0),a3                 ; buying club name
        moveq   #$36,d0
        jsr     $017f3a.l
        jsr     $017b14.l               ; draw buying club name in wid $36
        movem.l (sp)+,d6-d7/a0-a1/a5

        ; Run native Seller offer UI (ACCEPT -> d7=d6, COUNTER -> d7>=d6, QUIT -> d7=-1)
        jsr     $014112.l
        tst.w   d7
        bmi.s   .h2h_rejected
        cmp.w   d6,d7
        beq.s   .h2h_agreed
        bra.w   .h2h_buyer_turn         ; seller countered -> back to buyer!

.h2h_rejected:
        lea     hs_str_tr_rej(pc),a0
        bsr.w   hs_show_handoff         ; return mouse to buyer (hs_cur_p)
        jmp     $013f04.l

.h2h_agreed:
        ; If player a5 was NOT on the Transfer List (unsolicited approach!), temporarily append
        ; (d7, player_idx) to -$2c9a(a4) so native sub_013f0a finds & removes them cleanly!
        movem.l d0-d1/a2,-(sp)
        move.l  a5,d0
        sub.l   -$2e80(a4),d0
        divu.w  #$2a,d0                 ; d0.w = player idx
        lea     -$2c9a(a4),a2
.h2h_al:
        tst.w   (a2)
        beq.s   .h2h_add
        cmp.w   2(a2),d0
        beq.s   .h2h_in
        addq.l  #4,a2
        bra.s   .h2h_al
.h2h_add:
        move.w  d7,(a2)
        move.w  d0,2(a2)
        clr.w   4(a2)
.h2h_in:
        movem.l (sp)+,d0-d1/a2

        ; Execute native transfer (temporarily clear seller's human flag so
        ; sub_013f0a doesn't credit seller's Players Sold to buyer's finances!)
        move.w  $28(a1),-(sp)           ; preserve exact player number (1..4)!
        clr.w   $28(a1)
        movem.l d7/a0-a1/a5,-(sp)
        jsr     $013f0a.l               ; bank, squads, market removal, buyer Players Bought
        movem.l (sp)+,d7/a0-a1/a5
        move.w  (sp)+,$28(a1)           ; restore seller's exact player number!

        ; Credit seller's Players Sold directly in seller's HS_OFF_FIN slot!
        moveq   #0,d0
        move.b  hs_tr_seller(pc),d0
        lsl.w   #8,d0
        lea     hs_slots(pc),a2
        adda.w  d0,a2
        add.w   d7,HS_OFF_FIN+$22(a2)   ; -$2d86(a4) weekly Players Sold
        add.w   d7,HS_OFF_FIN+$18(a2)   ; -$2d90(a4) season Players Sold

        ; Save buyer's updated context & return mouse to buyer with confirmation
        moveq   #0,d0
        move.b  hs_tr_buyer(pc),d0
        bsr.w   hs_save_player
        lea     hs_str_tr_ok(pc),a0
        bsr.w   hs_show_handoff
        jmp     $013f04.l

hs_tr_buyer:    dc.b    0
hs_tr_seller:   dc.b    0
hs_tr_first:    dc.b    0
                even
hs_start_year:  dc.w    1990

; ---------------------------------------------------------------------------
; Hotseat Strings & Persistent Buffers
; ---------------------------------------------------------------------------
hs_str_np_hdr:  dc.b    "HOW MANY MANAGERS? (1-4)",0
hs_str_back:    dc.b    "Back",0
hs_np_strs:
        dc.b    "1.  1 PLAYER  (SOLO CAREER)",0
        dc.b    "2.  2 PLAYERS (HOTSEAT + 2P)",0
        dc.b    "3.  3 PLAYERS (HOTSEAT + 2P)",0
        dc.b    "4.  4 PLAYERS (HOTSEAT + 2P)",0
hs_str_setup:   dc.b    "NEXT MANAGER SETUP",0
hs_str_turn:    dc.b    "NEXT MANAGER TURN",0
hs_str_new_wk:  dc.b    "NEW WEEK - READY",0
hs_str_home:    dc.b    "MATCH DAY - HOME TEAM",0
hs_str_away:    dc.b    "MATCH DAY - AWAY TEAM",0
hs_str_tr_in:   dc.b    "INCOMING TRANSFER OFFER",0
hs_str_tr_cnt:  dc.b    "TRANSFER COUNTER-OFFER",0
hs_str_tr_ok:   dc.b    "TRANSFER AGREED!",0
hs_str_tr_rej:  dc.b    "OFFER REJECTED!",0
hs_str_plx:     dc.b    "PLAYER 1",0
hs_str_press:   dc.b    "Click or Press Any Key",0
                even

hs_slots:       ds.b    4*HS_SLOT_SZ    ; 1,024 bytes (4 x 256B player contexts)
hs_io_buf:      ds.b    1032            ; 1,032 bytes portable save/load buffer
                even
