; ---------------------------------------------------------------------------
; Sensible Soccer v1.1 Match Engine Overlay Bridge (2 MB+ Atari ST/STE)
;
; Replaces ko2_bridge.s in Sensible Player Manager.
; Hooks PM's live human match path ($018EBE..$018F10) and runs Sensible Soccer
; v1.1 (SOCCERE.BIN @ $080000 + SENSIDAT.BIN @ $0D286C) natively in the first
; 1 MB while PM's low-RAM state is snapshotted in $100000..$158CFF and
; SENSI_RUN (SENSIRUN.BIN) executes at $159000..$16BFFF.
; AI-vs-AI quick sim ($018F12) stays 100% untouched.
; ---------------------------------------------------------------------------

BR_STATE        equ     $0b7b00
BR_HOME_SC      equ     BR_STATE+$000   ; .w
BR_AWAY_SC      equ     BR_STATE+$002   ; .w
BR_HOME_HUM     equ     BR_STATE+$004   ; .w
BR_AWAY_HUM     equ     BR_STATE+$006   ; .w
BR_FAST         equ     BR_STATE+$008   ; .w (0=Normal 5m, 1=Fast 3m)
BR_CUP_ET       equ     BR_STATE+$00a   ; .w (0=League, 1=Cup Extra Time)
BR_PM_A4        equ     BR_STATE+$00c   ; .l
BR_KICK_DIR     equ     BR_STATE+$018   ; .w
BR_WEEK_SEED    equ     BR_STATE+$01a   ; .w
BR_KBDVBASE     equ     BR_STATE+$024   ; .l saved Kbdvbase()
BR_SAV_MVEC     equ     BR_STATE+$028   ; .l saved Kbdvbase+$10
BR_SAV_JVEC     equ     BR_STATE+$02c   ; .l saved Kbdvbase+$18
BR_RESULTS      equ     BR_STATE+$040   ; 26 x 10 bytes = 260 bytes (+$040..+$143)
BR_HOME_K1      equ     BR_STATE+$184   ; .w
BR_HOME_K2      equ     BR_STATE+$186   ; .w
BR_AWAY_K1      equ     BR_STATE+$188   ; .w
BR_AWAY_K2      equ     BR_STATE+$18a   ; .w
BR_SAV_448      equ     BR_STATE+$190   ; .w
BR_SAV_820A     equ     BR_STATE+$192   ; .b
BR_DID_50HZ     equ     BR_STATE+$193   ; .b
BR_SAV_VBLQ     equ     BR_STATE+$194   ; .l
BR_LOAD_SCR     equ     BR_STATE+$198   ; .l
BR_WANT_DRV     equ     BR_STATE+$19e   ; .w: -1 = current drive, 0 = A:, 1 = B:
BR_FORCE_MC     equ     BR_STATE+$1a0   ; .w: 1 = force TOS hdv_mediach(0)=2 once

PM_HUM_KIT_OFF  equ     -$24c8          ; Home (1st) kit saved in every PM savegame & DEMO92.DAT!
PM_HUM_AWAY_OFF equ     -$24c6          ; Away (2nd) kit saved in every PM savegame & DEMO92.DAT!

; SENSI_RUN fixed addresses ($159000)
SENSI_RUN_BASE  equ     $159000
SR_PARAMS       equ     $159038
SR_CACHE_CNT    equ     SR_PARAMS+$00
SR_CACHE_END    equ     SR_PARAMS+$04
SR_HOME_HUM     equ     SR_PARAMS+$08
SR_AWAY_HUM     equ     SR_PARAMS+$0a
SR_HOME_PORT    equ     SR_PARAMS+$0c
SR_AWAY_PORT    equ     SR_PARAMS+$0e
SR_LENGTH       equ     SR_PARAMS+$10
SR_PITCH        equ     SR_PARAMS+$12
SR_CUP_ET       equ     SR_PARAMS+$14
SR_PIP_HOME_PTR equ     SR_PARAMS+$18
SR_PIP_AWAY_PTR equ     SR_PARAMS+$1c
SR_HOME_SC      equ     SR_PARAMS+$20
SR_AWAY_SC      equ     SR_PARAMS+$22
SR_SCORERS_H    equ     SR_PARAMS+$24
SR_SCORERS_A    equ     SR_PARAMS+$34
SR_CARDS_H      equ     SR_PARAMS+$44
SR_CARDS_A      equ     SR_PARAMS+$54
SR_SPEED_TBL    equ     SR_PARAMS+$64
SR_HOME_TEAM    equ     SR_PARAMS+$90
SR_AWAY_TEAM    equ     SR_PARAMS+$202
SR_SFX_LEN      equ     $1593b8
SR_DUMMY_HDR    equ     $1593c0

; Called from boot_entry; returns d0=0 ok, d0!=0 fail
init_sensi_bridge:
        cmpi.l  #$2f3c0001,$01d042.l    ; Malloc($1d4c0)
        bne.s   .sb_fail
        cmpi.w  #$d4c0,$01d046.l
        bne.s   .sb_fail
        cmpi.l  #$396cd28a,$018ebe.l    ; move.w -$2d76(a4),-$192c(a4)
        bne.s   .sb_fail

        ; 1. Shrink PM's boot match Malloc from $1d4c0 -> $2800 (AI-vs-AI quick sim)
        move.w  #$4ef9,$01d042.l
        move.l  #pm_slim_match_init,$01d044.l

        ; 2. Hook PM's live human match path ($018ebe) -> sensi_bridge_match
        move.w  #$4ef9,$018ebe.l
        move.l  #sensi_bridge_match,$018ec0.l

        moveq   #0,d0
        rts
.sb_fail:
        moveq   #1,d0
        rts

; Replaces $01d042..$01d086: allocate 10 KB for AI-vs-AI quick sim structs only
pm_slim_match_init:
        move.l  #$2800,-(sp)
        move.w  #$48,-(sp)
        trap    #1
        addq.l  #6,sp
        tst.l   d0
        ble.s   .oom
        movea.l d0,a5
        move.l  d0,-$192a(a4)
        jsr     -$7f32(a4)              ; $020e68: sets -$3d6a(a4) and -$3d26(a4)!
        rts
.oom:
        jmp     -$7f38(a4)

; ---------------------------------------------------------------------------
; Main Bridge: entered at $018ebe in User mode with PM's a4 = $02969a
; ---------------------------------------------------------------------------
sensi_bridge_match:
        move.l  a4,BR_PM_A4.l

        ; Unhook PM's live IKBD mousevec/joyvec & _vblqueue BEFORE overwriting $010000+
        movem.l d0-d7/a0-a3,-(sp)
        move.w  #$22,-(sp)              ; XBIOS Kbdvbase()
        trap    #14
        addq.l  #2,sp
        movea.l d0,a0
        move.l  a0,BR_KBDVBASE.l
        move.l  $10(a0),BR_SAV_MVEC.l
        move.l  $18(a0),BR_SAV_JVEC.l
        lea     dummy_ikbd_rts(pc),a1
        move.l  a1,$10(a0)
        move.l  a1,$18(a0)
        pea     unhook_pm_vblq(pc)
        move.w  #$26,-(sp)              ; XBIOS Supexec
        trap    #14
        addq.l  #6,sp
        move.w  #$0006,-(sp)
        move.w  #$1e,-(sp)              ; XBIOS Ongibit(0x06) deselect A:/B:
        trap    #14
        addq.l  #4,sp
        movem.l (sp)+,d0-d7/a0-a3

        movea.l -$1eec(a4),a0           ; PM home team
        movea.l -$1ee8(a4),a1           ; PM away team
        move.w  $28(a0),BR_HOME_HUM.l
        move.w  $28(a1),BR_AWAY_HUM.l
        move.w  -$2d76(a4),BR_FAST.l    ; 0=Normal (5m), 1=Fast (3m)
        move.w  -$1766(a4),BR_CUP_ET.l  ; 0=League, 1=Cup Extra Time
        move.w  -$1ee4(a4),BR_KICK_DIR.l
        move.w  -$336c(a4),BR_WEEK_SEED.l

        ; Choose non-clashing kits for Home (d6) & Away (d4)
        bsr.w   choose_match_kits       ; d6.w = Home kit, d4.w = Away kit

        ; Load SENSIRUN.BIN ($159000), SOCCERE.BIN ($080000), SENSIDAT.BIN ($0D286C)
        jsr     $006946.w               ; PP HD mode

        lea     sensi_run_fname(pc),a0
        lea     SENSI_RUN_BASE.l,a1
        move.l  #$4000,d0               ; max 16 KB
        bsr.w   load_hd_file
        tst.l   d0
        ble.w   .abort_restore_prd

        lea     sensi_dat_fname(pc),a0
        lea     $0d286c.l,a1
        move.l  #$02d794,d0
        bsr.w   load_hd_file
        tst.l   d0
        ble.w   .abort_restore_prd

        ; Store SENSIDAT.BIN count & end address in SR_PARAMS
        move.w  #17,SR_CACHE_CNT.l
        addi.l  #$0d286c,d0
        move.l  d0,SR_CACHE_END.l

        ; Load AMIGASFX.BIN directly into free high RAM ($174000..$18FFFF)
        clr.l   SR_SFX_LEN.l
        lea     amigasfx_fname(pc),a0
        lea     $174000.l,a1
        move.l  #$040000,d0
        bsr.w   load_hd_file
        tst.l   d0
        ble.s   .no_sfx
        move.l  d0,SR_SFX_LEN.l
.no_sfx:

        ; Pack Home & Away PM teams into SR_HOME_TEAM / SR_AWAY_TEAM + SR_SPEED_TBL
        movea.l -$1eec(a4),a0
        lea     SR_HOME_TEAM.l,a2
        lea     SR_SPEED_TBL.l,a3
        move.w  d6,d0
        bsr.w   pack_pm_to_sensi_team

        movea.l -$1ee8(a4),a0
        lea     SR_AWAY_TEAM.l,a2
        lea     SR_SPEED_TBL+22.l,a3
        move.w  d4,d0
        bsr.w   pack_pm_to_sensi_team

        ; Set SR_PARAMS match options
        move.w  BR_HOME_HUM.l,d0
        sne     d0
        andi.w  #1,d0
        move.w  d0,SR_HOME_HUM.l
        move.w  BR_AWAY_HUM.l,d0
        sne     d0
        andi.w  #1,d0
        move.w  d0,SR_AWAY_HUM.l
        ; Port routing: 1P -> Joy1 (Port 1), 2P -> Home Port 1 / Away Port 0
        move.w  #1,SR_HOME_PORT.l
        move.w  #0,SR_AWAY_PORT.l
        tst.w   SR_HOME_HUM.l
        bne.s   .pt_ok
        move.w  #1,SR_AWAY_PORT.l       ; Away-only human uses Joy1 (Port 1)!
.pt_ok:
        ; Match length: PM Normal (0) -> 5 mins (1), PM Fast (1) -> 3 mins (0)
        moveq   #1,d0
        tst.w   BR_FAST.l
        beq.s   .ln_ok
        moveq   #0,d0
.ln_ok: move.w  d0,SR_LENGTH.l
        ; Pitch type from week seed (-1 = random, or seasonal 0..6)
        move.w  #-1,SR_PITCH.l
        move.w  BR_CUP_ET.l,SR_CUP_ET.l
        clr.l   SR_PIP_HOME_PTR.l
        clr.l   SR_PIP_AWAY_PTR.l
        tst.w   -$2d78(a4)              ; 0 = Play in Position, !=0 = Play as Team
        bne.s   .pip_done
        tst.w   BR_HOME_HUM.l
        beq.s   .pip_away
        movea.l -$1eec(a4),a0
        bsr.w   find_pip_slot
        tst.w   d0
        bmi.s   .pip_away
        mulu.w  #$62,d0
        addi.l  #$09c46c,d0
        move.l  d0,SR_PIP_HOME_PTR.l
.pip_away:
        tst.w   BR_AWAY_HUM.l
        beq.s   .pip_done
        movea.l -$1ee8(a4),a0
        bsr.w   find_pip_slot
        tst.w   d0
        bmi.s   .pip_done
        mulu.w  #$62,d0
        addi.l  #$09c8a2,d0
        move.l  d0,SR_PIP_AWAY_PTR.l
.pip_done:

        ; Load SOCCERE.BIN directly into $080000! (overwrites $080000..$0A9F0B)
        lea     soccere_fname(pc),a0
        lea     $080000.l,a1
        move.l  #$030000,d0
        bsr.w   load_hd_file
        move.l  d0,-(sp)
        jsr     $006942.w               ; restore PP PRD mode before Supexec
        move.l  (sp)+,d0
        tst.l   d0
        ble.w   .abort_restore_vblq

        ; Enter Supervisor mode: snapshot PM low RAM -> $100000..$158CFF, run SENSI_RUN!
        pea     run_sensi_sup(pc)
        move.w  #$26,-(sp)              ; XBIOS Supexec
        trap    #14
        addq.l  #6,sp

        ; PM low RAM + TOS vectors + MFP + Shifter are now restored by SENSI_RUN!
        ; Reload PMCODE.BIN ($010000..$025900) via safe buffer $080000 (above HAGA's
        ; TOS 3.x/4.x low-RAM swap ceiling at $016868/$01e800!), then copy to $010000.
        jsr     $006946.w               ; PP HD mode
        lea     pm_code_fname(pc),a0
        lea     $080000.l,a1
        move.l  #$015900,d0
        bsr.w   load_hd_file
        lea     $080000.l,a0
        lea     $010000.l,a1
        move.w  #($015900/4-1),d0
.cp_pmc:move.l  (a0)+,(a1)+
        dbra    d0,.cp_pmc
        ; Restore PM mutable data 1 ($0219C0..$022100) AFTER PMCODE.BIN reload!
        lea     $100850.l,a0
        lea     $0219c0.l,a1
        move.w  #($0740/4-1),d0
.rs_d1: move.l  (a0)+,(a1)+
        dbra    d0,.rs_d1
        jsr     $006942.w               ; restore PP PRD mode
        jsr     reapply_pm_hooks
        bsr.w   sb_cflush_user          ; flush 68030 I+D cache after PMCODE.BIN copy + hook patch

        ; Re-hook PM's _vblqueue + IKBD vectors
        pea     restore_pm_vblq_ikbd(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp

        ; Convert SENSI_RUN results -> BR_RESULTS & commit back into PM!
        movea.l BR_PM_A4.l,a4
        move.w  SR_HOME_SC.l,BR_HOME_SC.l
        move.w  SR_AWAY_SC.l,BR_AWAY_SC.l
        move.w  BR_HOME_SC.l,-$3ce2(a4)
        move.w  BR_AWAY_SC.l,-$3ce0(a4)

        lea     BR_RESULTS.l,a2
        lea     SR_SCORERS_H.l,a0
        lea     SR_CARDS_H.l,a1
        bsr.w   build_pm_results_13
        lea     SR_SCORERS_A.l,a0
        lea     SR_CARDS_A.l,a1
        bsr.w   build_pm_results_13

        lea     BR_RESULTS.l,a2
        movea.l -$3d6a(a4),a0           ; PM home 13 players (stride $182)
        bsr.w   inject_pm_results
        movea.l -$3d26(a4),a0           ; PM away 13 players (stride $182)
        bsr.w   inject_pm_results
        jsr     $018f5e.l               ; commit goals/cards/played to 2600-player pool!

        ; Restore IKBD mouse handler & enable mouse reporting
        pea     $01b77e.l
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp

        move.w  -$3ce2(a4),d0
        move.w  -$3ce0(a4),d1
        movem.l (sp)+,d2-d7/a0-a6
        rts

.abort_restore_prd:
        jsr     $006942.w
.abort_restore_vblq:
        pea     restore_pm_vblq_ikbd(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp
        moveq   #0,d0
        moveq   #0,d1
        movem.l (sp)+,d2-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; Supervisor helper: snapshot PM low RAM -> $100000..$158CFF and call SENSI_RUN
; ---------------------------------------------------------------------------
run_sensi_sup:
        ; Auto-switch colour monitor to 50 Hz PAL for Sensible Soccer
        clr.b   BR_DID_50HZ.l
        move.b  $ffff8260.w,d0
        andi.b  #3,d0
        cmpi.b  #2,d0
        beq.s   .sync_ok
        move.w  $0448.w,BR_SAV_448.l
        move.b  $ffff820a.w,BR_SAV_820A.l
        move.b  #1,BR_DID_50HZ.l
        move.w  #1,$0448.w
        bset    #1,$ffff820a.w
.sync_ok:
        ; Snapshot PM low RAM -> $100000..$158CFF & $15A000..$165FFF
        lea     $004000.w,a0
        lea     $15a000.l,a1
        move.w  #($c000/16-1),d0
.sv0:   move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        dbra    d0,.sv0

        lea     $006800.w,a0
        lea     $100000.l,a1
        move.w  #($0850/4-1),d0
.sv1:   move.l  (a0)+,(a1)+
        dbra    d0,.sv1

        lea     $0219c0.l,a0
        lea     $100850.l,a1
        move.w  #($0740/4-1),d0
.sv2:   move.l  (a0)+,(a1)+
        dbra    d0,.sv2

        lea     $025900.l,a0
        lea     $101000.l,a1
        move.w  #($52700/16-1),d0
.sv3:   move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        dbra    d0,.sv3

        lea     $0b3000.l,a0
        lea     $153800.l,a1
        move.w  #($5500/4-1),d0
.sv4:   move.l  (a0)+,(a1)+
        dbra    d0,.sv4

        jsr     SENSI_RUN_BASE.l        ; === RUN SENSIBLE SOCCER v1.1 ===

        tst.b   BR_DID_50HZ.l
        beq.s   .no_rs
        move.w  BR_SAV_448.l,$0448.w
        move.b  BR_SAV_820A.l,$ffff820a.w
.no_rs: rts

; ---------------------------------------------------------------------------
; Kit Clash Avoidance (same logic as ko2_bridge.s) -> d6=Home, d4=Away
; ---------------------------------------------------------------------------
choose_match_kits:
        movea.l -$1eec(a4),a0
        bsr.s   get_pm_team_kits        ; d0 = 1st kit, d1 = 2nd kit
        move.w  d0,BR_HOME_K1.l
        move.w  d1,BR_HOME_K2.l
        movea.l -$1ee8(a4),a0
        bsr.s   get_pm_team_kits
        move.w  d0,BR_AWAY_K1.l
        move.w  d1,BR_AWAY_K2.l
        move.w  BR_HOME_K1.l,d6
        move.w  BR_AWAY_K1.l,d4
        move.w  d6,d0
        move.w  d4,d1
        bsr.w   kit_clash_check
        tst.w   d0
        beq.s   .kits_ok
        move.w  BR_AWAY_K2.l,d4
        move.w  d6,d0
        move.w  d4,d1
        bsr.w   kit_clash_check
        tst.w   d0
        beq.s   .kits_ok
        ; Pick highest-contrast 3rd kit from kit_3rd_pool
        lea     kit_3rd_pool(pc),a3
        moveq   #-1,d5
        moveq   #3,d7
.t3:    move.w  BR_HOME_K1.l,d0
        move.w  (a3)+,d1
        bsr.w   kit_contrast_score
        cmp.w   d5,d0
        ble.s   .t3n
        move.w  d0,d5
        move.w  -2(a3),d4
.t3n:   dbra    d7,.t3
.kits_ok:
        rts

get_pm_team_kits:
        movem.l d2-d3/a1-a3,-(sp)
        tst.w   $28(a0)
        beq.s   .ai
        move.w  PM_HUM_KIT_OFF(a4),d0
        bpl.s   .ai
        move.w  PM_HUM_AWAY_OFF(a4),d1
        bpl.s   .def_k2
        bra.s   .ret
.def_k2:move.w  #$8024,d1
        bra.s   .ret
.ai:    move.l  a0,d2
        sub.l   -$2e7c(a4),d2
        divu.w  #100,d2
        movea.l lg_pack_ptr.l,a3
        cmpa.l  #0,a3
        beq.s   .fb
        cmp.w   LG_TOTAL_TEAMS(a3),d2
        bhs.s   .fb
        add.w   d2,d2
        movea.l a3,a2
        adda.w  LG_OFF_KITS1(a3),a2
        adda.w  LG_OFF_KITS2(a3),a3
        move.w  0(a2,d2.w),d0
        move.w  0(a3,d2.w),d1
        bra.s   .ret
.fb:    move.w  #$8024,d0
        move.w  #$8180,d1
.ret:   movem.l (sp)+,d2-d3/a1-a3
        rts

kit_clash_check:
        movem.l d2-d3/a0,-(sp)
        lsr.w   #5,d0
        andi.w  #31,d0
        lsr.w   #5,d1
        andi.w  #31,d1
        lea     kit_family_tbl(pc),a0
        move.b  (a0,d0.w),d2
        move.b  (a0,d1.w),d3
        cmp.b   d2,d3
        seq     d0
        andi.w  #1,d0
        movem.l (sp)+,d2-d3/a0
        rts

kit_contrast_score:
        movem.l d0-d1/d3,-(sp)
        lsr.w   #5,d0
        andi.w  #31,d0
        lsr.w   #5,d1
        andi.w  #31,d1
        lea     kp_rgb_tbl(pc),a0
        lsl.w   #1,d0
        lsl.w   #1,d1
        move.w  (a0,d0.w),d0
        move.w  (a0,d1.w),d1
        move.w  d0,d2
        andi.w  #7,d2
        move.w  d1,d3
        andi.w  #7,d3
        sub.w   d3,d2
        bpl.s   .b_ok
        neg.w   d2
.b_ok:  lsr.w   #4,d0
        lsr.w   #4,d1
        move.w  d0,d3
        andi.w  #7,d3
        move.w  d1,-(sp)
        andi.w  #7,d1
        sub.w   d1,d3
        move.w  (sp)+,d1
        bpl.s   .g_ok
        neg.w   d3
.g_ok:  add.w   d3,d2
        add.w   d3,d2
        add.w   d3,d2
        lsr.w   #4,d0
        lsr.w   #4,d1
        andi.w  #7,d0
        andi.w  #7,d1
        sub.w   d1,d0
        bpl.s   .r_ok
        neg.w   d0
.r_ok:  add.w   d0,d2
        add.w   d0,d2
        movem.l (sp)+,d0-d1/d3
        rts

; ---------------------------------------------------------------------------
; find_pip_slot(a0=PM team, a4=PM a4) -> d0.w (0..10 if starter, else -1)
; ---------------------------------------------------------------------------
find_pip_slot:
        move.l  -$2e74(a4),d2           ; Player-Manager player struct ptr
        beq.s   .nf
        lea     $2c(a0),a1
        moveq   #0,d0
.lp:    move.w  (a1)+,d1
        bmi.s   .nx
        mulu.w  #$2a,d1
        add.l   -$2e80(a4),d1
        cmp.l   d2,d1
        beq.s   .ok
.nx:    addq.w  #1,d0
        cmpi.w  #11,d0
        blt.s   .lp
.nf:    moveq   #-1,d0
.ok:    rts

; ---------------------------------------------------------------------------
; pack_pm_to_sensi_team(a0=PM team, a2=dst $172B Sensi team, a3=dst 11W speed, d0.w=kit)
; ---------------------------------------------------------------------------
pack_pm_to_sensi_team:
        movem.l d0-d7/a0-a6,-(sp)
        move.w  d0,-(sp)                ; save kit word

        ; Clear $172 bytes
        movea.l a2,a1
        move.w  #($172/2-1),d1
.clr:   clr.w   (a1)+
        dbra    d1,.clr

        ; Copy team name -> +$10 (up to 19 chars, null-terminated)
        movea.l a0,a5
        lea     $10(a2),a1
        moveq   #18,d1
.cnm:   move.b  (a5)+,(a1)+
        dbra    d1,.cnm
        clr.b   (a1)

        ; Unpack PM kit word -> Sensi style (+$02), col1 (+$04), col2 (+$06), shorts (+$08), socks (+$0a)
        move.w  (sp)+,d0
        move.w  d0,d1
        andi.w  #31,d1                  ; PM col2 (0..19)
        lea     pm_to_sensi_col(pc),a1
        move.b  (a1,d1.w),d2
        ext.w   d2
        move.w  d2,$6(a2)               ; secondary colour
        move.w  d2,$8(a2)               ; shorts colour
        lsr.w   #5,d0
        move.w  d0,d1
        andi.w  #31,d1                  ; PM col1 (0..19)
        move.b  (a1,d1.w),d3
        ext.w   d3
        move.w  d3,$4(a2)               ; primary colour
        move.w  d3,$a(a2)               ; socks colour
        lsr.w   #5,d0
        andi.w  #7,d0                   ; PM style 0..5 -> Sensi style 0..3
        lea     pm_to_sensi_sty(pc),a1
        move.b  (a1,d0.w),d1
        ext.w   d1
        move.w  d1,$2(a2)

        ; Point +$0c(a2) to SR_DUMMY_HDR ($1593c0) above $100000!
        move.l  #SR_DUMMY_HDR,$c(a2)

        ; Init squad-order map +$22..+$31 = 0..15
        lea     $22(a2),a1
        moveq   #0,d1
.sm:    move.b  d1,(a1)+
        addq.w  #1,d1
        cmpi.w  #16,d1
        blt.s   .sm

        ; Copy up to 16 players from $2c(a0) -> +$32(a2) (20B each) + 11 speed words -> (a3)+
        lea     $2c(a0),a5              ; 25 word indices in PM team
        lea     $32(a2),a1              ; dst 20-byte Sensi player records
        moveq   #0,d5                   ; slot 0..15
.pl_lp: cmpi.w  #16,d5
        bge.s   .pl_done
        move.w  (a5)+,d0
        bmi.s   .pl_pad
        move.w  d0,d6                   ; save PM player idx
        mulu.w  #$2a,d0
        add.l   -$2e80(a4),d0
        movea.l d0,a6                   ; src 42-byte PM player

        ; +$00: star flag (set if overall pace+shoot+skill >= threshold, or top players)
        clr.b   (a1)
        ; +$01: role (0=G,1=D,2=M,3=F from $15(a6) >> 6)
        move.b  $15(a6),d1
        lsr.b   #6,d1
        move.b  d1,$1(a1)
        ; +$02: skin/hair (0..7)
        move.b  $14(a6),d1
        andi.b  #7,d1
        move.b  d1,$2(a1)
        ; +$03: star/skill byte
        clr.b   $3(a1)
        ; +$04: card status (0)
        clr.b   $4(a1)
        ; +$05..+$13: player surname (up to 14 chars from $00(a6))
        movea.l a6,a0
        lea     $5(a1),a2
        moveq   #13,d1
.pnm:   move.b  (a0)+,(a2)+
        dbra    d1,.pnm
        clr.b   (a2)

        ; If starter (0..10), compute 8.8 speed scale from PM Pace ($16(a6)) + Fitness
        cmpi.w  #11,d5
        bge.s   .nxt_p
        moveq   #0,d0
        move.b  $16(a6),d0              ; PM Pace (0..100)
        ; Map 0..100 -> $00C8 (78%) .. $012C (117%): $00C8 + pace
        addi.w  #$00c8,d0
        ; Scale by PM v1.4 fitness if available (ext_j_ko2_fit = $16c02c? read $16c040+?)
        move.w  d0,(a3)+
        bra.s   .nxt_p

.pl_pad:
        cmpi.w  #11,d5
        bge.s   .nxt_p
        move.w  #$0100,(a3)+            ; default 100% speed
.nxt_p:
        adda.w  #20,a1
        addq.w  #1,d5
        bra.s   .pl_lp

.pl_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; build_pm_results_13(a0=16B scorers, a1=16B cards, a2=dst 13x10B BR_RESULTS)
; ---------------------------------------------------------------------------
build_pm_results_13:
        moveq   #0,d0                   ; slot 0..12
.lp:    move.w  d0,(a2)+                ; shirt 0..12
        moveq   #0,d1
        cmpi.w  #11,d0
        bge.s   .pl_ok
        moveq   #1,d1                   ; starters played=1
.pl_ok: move.w  d1,(a2)+                ; played
        moveq   #0,d1
        move.b  (a1,d0.w),d1
        move.w  d1,(a2)+                ; cards
        moveq   #0,d1
        move.b  (a0,d0.w),d1
        move.w  d1,(a2)+                ; goals
        clr.w   (a2)+                   ; injury = 0
        addq.w  #1,d0
        cmpi.w  #13,d0
        blt.s   .lp
        rts

; Inject 13 x 10 bytes at (a2)+ -> PM 13 player structs (stride $182)
inject_pm_results:
        moveq   #12,d7
.in_lp:
        move.w  (a2)+,$14(a0)
        move.w  (a2)+,$34(a0)
        move.w  (a2)+,$a0(a0)
        move.w  (a2)+,$a8(a0)
        move.w  (a2)+,$aa(a0)
        adda.l  #$182,a0
        dbra    d7,.in_lp
        rts

unhook_pm_vblq:
        clr.l   BR_SAV_VBLQ.l
        move.l  $025c7e.l,d0
        beq.s   .uv_2
        movea.l d0,a0
        move.l  (a0),BR_SAV_VBLQ.l
        clr.l   (a0)
.uv_2:  move.l  -$4102(a4),d0
        beq.s   .uv_ok
        movea.l d0,a0
        clr.l   (a0)
.uv_ok:
dummy_ikbd_rts:
        rts

restore_pm_vblq_ikbd:
        move.l  $025c7e.l,d0
        beq.s   .rv_ik
        move.l  BR_SAV_VBLQ.l,d1
        beq.s   .rv_ik
        movea.l d0,a0
        move.l  d1,(a0)
.rv_ik: move.l  BR_KBDVBASE.l,d0
        beq.s   .rv_dn
        movea.l d0,a0
        move.l  BR_SAV_MVEC.l,$10(a0)
        move.l  BR_SAV_JVEC.l,$18(a0)
.rv_dn: rts

; ---------------------------------------------------------------------------
; Helper: load_hd_file(a0=filename, a1=dest, d0.l=maxlen) -> d0.l bytes read
; ---------------------------------------------------------------------------
load_hd_file:
        movem.l d1-d3/a1-a2,-(sp)
        move.l  d0,d3
        movea.l a1,a2
        move.w  #0,-(sp)
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .lf_err
        move.w  d0,d2
        move.l  a2,-(sp)
        move.l  d3,-(sp)
        move.w  d2,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        adda.l  #12,sp
        move.l  d0,d3
        move.w  d2,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        move.l  d3,d0
        movem.l (sp)+,d1-d3/a1-a2
        rts
.lf_err:
        moveq   #-1,d0
        movem.l (sp)+,d1-d3/a1-a2
        rts

; ---------------------------------------------------------------------------
; HAGA Fopen/Fcreate hook for Custom Nation Editor (.PMN) & Drive routing
; ---------------------------------------------------------------------------
ed_install_haga_hook:
        tst.b   ed_hooked
        bne.s   .eih_r
        move.w  #-1,BR_WANT_DRV.l
        pea     .eih_sup(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp
.eih_r: rts
.eih_sup:
        lea     $001f901e.l,a0
        cmpi.l  #$3f004e41,(a0)
        bne.s   .eih_no
        cmpi.l  #$508f3e00,4(a0)
        bne.s   .eih_no
        cmpi.w  #$6a0a,8(a0)
        bne.s   .eih_no
        move.w  #$4eb9,(a0)+
        move.l  #haga_fopen_hook,(a0)
        st      ed_hooked
.eih_no:
        rts
ed_hooked:
        dc.b    0
        even

haga_fopen_hook:
        move.w  d0,-(sp)
        move.l  $0404.w,-(sp)
        lea     .hfh_crit(pc),a0
        move.l  a0,$0404.w
        tst.w   BR_FORCE_MC.l
        beq.s   .hfh_no_mc
        clr.w   BR_FORCE_MC.l
        move.l  $047e.w,hfh_old_mc
        move.l  $0476.w,hfh_old_rw
        lea     .hfh_mc2(pc),a0
        move.l  a0,$047e.w
        lea     .hfh_rw14(pc),a0
        move.l  a0,$0476.w
        clr.w   -(sp)
        pea     pm_mc_dummy(pc)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        move.l  hfh_old_rw(pc),$0476.w
        move.l  hfh_old_mc(pc),$047e.w
        clr.w   -(sp)
        move.w  #$0e,-(sp)
        trap    #1
        addq.l  #4,sp
        bsr.w   .hfh_sf
.hfh_no_mc:
        move.w  BR_WANT_DRV.l,d1
        bmi.w   .hfh_op
        btst    #6,d1
        bne.s   .hfh_scan
        btst    #7,d1
        bne.w   .hfh_root
        move.w  d1,-(sp)
        move.w  #$0e,-(sp)
        trap    #1
        addq.l  #4,sp
        bsr.w   .hfh_sf
        bra.w   .hfh_op
.hfh_scan:
        move.w  #$19,-(sp)
        trap    #1
        addq.l  #2,sp
        move.w  d0,-(sp)
        move.w  BR_WANT_DRV.l,d1
        andi.w  #3,d1
        cmpi.w  #2,d1
        beq.s   .hfs_go
        move.w  d1,-(sp)
        move.w  #$0e,-(sp)
        trap    #1
        addq.l  #4,sp
        pea     pm_root_dir(pc)
        move.w  #$3b,-(sp)
        trap    #1
        addq.l  #6,sp
.hfs_go:
        pea     $0e2a00.l
        move.w  #$1a,-(sp)
        trap    #1
        addq.l  #6,sp
        clr.w   $0e2b00.l
        clr.w   -(sp)
        pea     pm_pmn_wild(pc)
        move.w  #$4e,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bne.s   .hfs_dn
        lea     $0e2a40.l,a2
.hfs_nx:
        lea     $0e2a00+30.l,a0
        movea.l a2,a1
        moveq   #13,d2
.hfs_cp: move.b (a0)+,(a1)+
        dbra    d2,.hfs_cp
        clr.b   (a1)
        adda.w  #16,a2
        addq.w  #1,$0e2b00.l
        cmpi.w  #12,$0e2b00.l
        bge.s   .hfs_dn
        move.w  #$4f,-(sp)
        trap    #1
        addq.l  #2,sp
        tst.w   d0
        beq.s   .hfs_nx
.hfs_dn:
        move.w  (sp)+,d0
        move.w  d0,-(sp)
        move.w  #$0e,-(sp)
        trap    #1
        addq.l  #4,sp
        bsr.w   .hfh_sf
        moveq   #-1,d0
        bra.w   .hfh_ok
.hfh_root:
        move.w  #$19,-(sp)
        trap    #1
        addq.l  #2,sp
        move.w  d0,-(sp)
        move.w  BR_WANT_DRV.l,d1
        andi.w  #7,d1
        move.w  d1,-(sp)
        move.w  #$0e,-(sp)
        trap    #1
        addq.l  #4,sp
        pea     pm_root_dir(pc)
        move.w  #$3b,-(sp)
        trap    #1
        addq.l  #6,sp
        move.w  6(sp),d0
        move.w  16(sp),-(sp)
        move.l  14(sp),-(sp)
        move.w  d0,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d3
        move.w  (sp)+,d0
        move.w  d0,-(sp)
        move.w  #$0e,-(sp)
        trap    #1
        addq.l  #4,sp
        bsr.s   .hfh_sf
        move.w  d3,d0
        bra.s   .hfh_ok
.hfh_op:
        move.w  4(sp),d0
        move.w  14(sp),-(sp)
        move.l  12(sp),-(sp)
        move.w  d0,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bpl.s   .hfh_ok
        cmpi.w  #$3d,4(sp)
        bne.s   .hfh_ok
        bsr.s   .hfh_sf
        move.w  14(sp),-(sp)
        move.l  12(sp),-(sp)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
.hfh_ok:
        move.l  (sp)+,$0404.w
        addq.l  #2,sp
        movea.l (sp)+,a0
        addq.l  #6,sp
        jmp     (a0)
.hfh_crit:
        move.w  4(sp),d0
        ext.l   d0
        rts
.hfh_mc2:
        moveq   #2,d0
        rts
.hfh_rw14:
        move.l  hfh_old_rw(pc),$0476.w
        move.l  hfh_old_mc(pc),$047e.w
        moveq   #-14,d0
        rts
.hfh_sf:
        pea     pm_files_dir(pc)
        move.w  #$3b,-(sp)
        trap    #1
        addq.l  #6,sp
        cmpi.w  #-14,d0
        beq.s   .hfh_sf
        rts

; ---------------------------------------------------------------------------
; sb_cflush_user: Cookie-free 68020/030/040/060 I+D cache flush via Supexec
; ---------------------------------------------------------------------------
sb_cflush_user:
        movem.l d0-d2/a0-a2,-(sp)
        pea     .sb_cf_sup(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp
        movem.l (sp)+,d0-d2/a0-a2
        rts
.sb_cf_sup:
        movem.l d0-d1/a0-a3,-(sp)
        movea.l sp,a2
        movea.l $10.w,a1
        movea.l $2c.w,a3
        lea     .sb_cf_trap(pc),a0
        move.l  a0,$10.w
        move.l  a0,$2c.w
        moveq   #0,d1
        dc.w    $4e7a,$0002             ; movec cacr,d0
        moveq   #1,d1
        dc.w    $f4f8                   ; cpusha bc
        bra.s   .sb_cf_done
.sb_cf_trap:
        movea.l a2,sp
        tst.w   d1
        beq.s   .sb_cf_done
        ori.w   #$0808,d0
        dc.w    $4e7b,$0002             ; movec d0,cacr
.sb_cf_done:
        move.l  a1,$10.w
        move.l  a3,$2c.w
        movem.l (sp)+,d0-d1/a0-a3
        rts

; ---------------------------------------------------------------------------
; Data Tables
; ---------------------------------------------------------------------------
; 0=Blue, 1=White/Grey, 2=Black, 3=Red/Orange/Claret, 4=Yellow, 5=Pink/Purple, 6=Green/Teal
kit_family_tbl:
        dc.b    0,0,0,0, 1,1,1, 2, 3,3,3,3, 4, 5,5,5, 6,6, 0,6
        even
; PM 20 colours (0..19) -> Sensi 16-colour palette index (TEAM1MK2.CJC CMAP)
pm_to_sensi_col:
        dc.b    11,11,11,11, 2,1,1,3, 4,4,10,6, 15, 10,4,4, 7,14, 11,7
        even
; PM 6 kit styles (0..5) -> Sensi 4 kit styles (0=plain, 1=sleeves, 2=stripes, 3=hoops)
pm_to_sensi_sty:
        dc.b    0,2,3,1,1,2
        even
kit_3rd_pool:
        dc.w    $8180,$8087,$8144,$8024

hfh_old_mc:     dc.l    0
hfh_old_rw:     dc.l    0
pm_files_dir:   dc.b    "\FILES",0
pm_mc_dummy:    dc.b    "A:\X",0
pm_root_dir:    dc.b    92,0
pm_pmn_wild:    dc.b    "*.PMN",0
pm_code_fname:  dc.b    "PMCODE.BIN",0
sensi_run_fname: dc.b   "SENSIRUN.BIN",0
sensi_dat_fname: dc.b   "SENSIDAT.BIN",0
amigasfx_fname: dc.b    "AMIGASFX.BIN",0
soccere_fname:  dc.b    "SOCCERE.BIN",0
        even
