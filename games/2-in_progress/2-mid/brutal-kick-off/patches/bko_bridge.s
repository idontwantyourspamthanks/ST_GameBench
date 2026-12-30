; ---------------------------------------------------------------------------
; bko_bridge.s — Brutal Kick Off (v1.0) Rosetta Stone Dual-Engine Bridge
; True Dual-Binary Co-Execution: Kick Off 2 (KO2STE) + Relocated Speedball 2
; (SB2SIM.SB2 @ $082000, SB2_STATE @ $08c000, pristine snapshot @ $094000).
;
; Canonical Brutal Kick Off Geometry (KO2 world coords; map = world + (176,64)):
;   North (Speedball 2 Steel Arena): X = 136..776 (640px), Y = 152..696 (544px)
;     96px armored goal X = 408..504, Y = 152 (cage back Y = 120)
;     Step-in steel bulkheads at Y = 696 (X = 0..136 and X = 776..912)
;   South (Kick Off 2 Grass Pitch):  X = 0..912 (912px), Y = 696..1392 (696px)
;     96px goal X = 408..504, Y = 1392
;   Rosetta Stone Transform:
;     x_sb = x_ko - 136   |  y_sb = y_ko - 120
;     x_ko = x_sb + 136   |  y_ko = y_sb + 120
;     32x32 top-left map: map_x = x_sb + 296 (= x_ko + 160)
;                         map_y = y_sb + 168 (= y_ko + 48)
; ---------------------------------------------------------------------------

BKO_K_X0        equ     0
BKO_K_X1        equ     912
BKO_K_Y1        equ     1392
BKO_HALF_Y      equ     696
SKO_HALF_MAP_Y  equ     760             ; 696 + 64 (used by ste_vbl_end Timer B split!)

BKO_S_X0        equ     136
BKO_S_X1        equ     776
BKO_S_Y0        equ     152
BKO_S_GOAL_X0   equ     408             ; exact 96px goal width matching KO2!
BKO_S_GOAL_X1   equ     504
BKO_S_GOAL_TOP  equ     120
BKO_S_GOAL_BAR  equ     24
BKO_S_PEN_X0    equ     280
BKO_S_PEN_X1    equ     632
BKO_S_PEN_Y1    equ     280
BKO_S_SPOT_Y    equ     232
BKO_CX          equ     456

BKO_SKIN_STE    equ     $07ca

; SB2_STATE ($08c000 = old $000400, delta = -$0400)
SB2_MODE        equ     SB2_STATE+$00ae ; .b: bit7=pause/medic, bit0=Blue CPU, bit1=Red CPU
SB2_CAM_X       equ     SB2_STATE+$00cc ; .w
SB2_CAM_Y       equ     SB2_STATE+$00ce ; .w
SB2_CARR        equ     SB2_STATE+$00f6 ; .l carrier struct ptr (0 = loose)
SB2_LAST_THROW  equ     SB2_STATE+$00f2 ; .l last thrower struct ptr (NEVER NULL!)
SB2_STARS_B     equ     SB2_STATE+$0130 ; .b 5-star bitmask (Blue)
SB2_STARS_R     equ     SB2_STATE+$0131 ; .b 5-star bitmask (Red)
SB2_SCORE_B     equ     SB2_STATE+$385a ; .w Blue (Team B)
SB2_SCORE_R     equ     SB2_STATE+$385c ; .w Red (Team A)
SB2_MULT_B      equ     SB2_STATE+$386e ; .b (0=1x, 1=1.5x, 2=2x)
SB2_MULT_R      equ     SB2_STATE+$386f ; .b
SB2_BALL        equ     SB2_STATE+$4412 ; ball entity struct
SB2_CHUTER      equ     SB2_STATE+$443a ; halfway chuter (320, 576)
SB2_ITEMS       equ     SB2_STATE+$448a ; 7 floor tokens/items (stride $28)
SB2_DOME_N      equ     SB2_STATE+$470a ; North bounce dome (320, 320)
SB2_DOME_S      equ     SB2_STATE+$4734 ; South bounce dome (disabled on grass!)
SB2_WARP_L      equ     SB2_STATE+$475e ; relocated to North left portal (20, 300)
SB2_WARP_R      equ     SB2_STATE+$4788 ; relocated to North right portal (620, 300)
SB2_BLUE0       equ     SB2_STATE+$47b2 ; 9 Blue cyborgs ($47b2..$4b42, stride $72; [0]=GK)
SB2_RED0        equ     SB2_STATE+$4bb4 ; 9 Red mirrors ($4bb4..$4f44, stride $72; [0]=GK)
SB2_MEDIC1      equ     SB2_STATE+$4fb6 ; Medic stretcher bot 1
SB2_MEDIC2      equ     SB2_STATE+$4fde ; Medic stretcher bot 2
SB2_P_STRIDE    equ     $72
SB2_BLUE_END    equ     SB2_BLUE0+(9*SB2_P_STRIDE)
SB2_RED_END     equ     SB2_RED0+(9*SB2_P_STRIDE)

; KO2 team/ball offsets relative to KO2_A4 ($0284aa)
KO2_BALL_HANDLE equ     KO2_A4-$1698    ; a3 value passed to ste_draw_id for KO2 ball!

; --- Runtime Bridge State (explicitly cleared in sko_install_extra_hooks & bko_match_init) ---
BKO_SB2_ACTIVE:         dc.w    0       ; 1 = SB2 binary initialized & live in match
BKO_SPR32_CNT:          dc.w    0       ; active 32x32 sprite requests (0..16)
BKO_SIM_PHASE:          dc.w    0       ; 0/1 alternating 25 Hz SB2 tick + 50 Hz interp
BKO_BALL_OWNER:         dc.w    0       ; 0 = KO2/loose, 1 = SB2 Blue holds ball
BKO_CARRY_AGE:          dc.w    0       ; ticks current Blue carrier has held ball
BKO_NO_PICKUP_TMR:      dc.w    0       ; 25 Hz cooldown blocking instant re-pickup after KO2 steal
BKO_STOLEN_BLUE:        dc.l    0       ; Blue struct whose $22 bit 2 was set by KO2 steal
BKO_SB2_HALF:           dc.w    0       ; 0 = defend North / atk South, 1 = defend South / atk North
BKO_SB2_SIDE:           dc.w    -1      ; last applied KO2 -$4fbc+$8(a4) (-1 = force apply)
BKO_CANCEL_MEDIC:       dc.w    0       ; 1 = grass injury cancelled, convert to KO2 foul
BKO_MEDIC_FSAFE:        dc.w    0       ; failsafe countdown if bit7 of $00ae stays stuck
BKO_PRE_BX:             dc.w    0       ; pre-tick SB2 ball X (detect gimmick impulse)
BKO_PRE_BY:             dc.w    0       ; pre-tick SB2 ball Y
BKO_PRE_BVX:            dc.w    0       ; pre-tick SB2 ball VX
BKO_PRE_BVY:            dc.w    0       ; pre-tick SB2 ball VY
BKO_OVL_TICK:           dc.w    0       ; animation tick for steel/electro ball & stars
BKO_GRASS_FOUL_VICTIM:  dc.l    0       ; deferred KO2 Team A foul victim ptr
BKO_GRASS_FOUL_OFFEND:  dc.l    0       ; deferred KO2 Team B puppet offender ptr
BKO_GRASS_FOUL_KIND:    dc.w    0       ; 0 = normal tackle (40%), 1 = KO-level tackle (75%)
BKO_LAST_BLUE_CARR:     dc.l    0       ; last SB2 Blue carrier (for throw velocity)
BKO_RED_CARR_PTR:       dc.l    0       ; SB2 Red mirror ptr for KO2 Team A carrier
BKO_RED_TO_KO2:         ds.w    9       ; SB2 Red idx 0..8 -> KO2 Team A slot 0..10
BKO_KO2_HP:             ds.b    11      ; persistent Speedball HP (0..80) per KO2 Team A slot
                        even
BKO_KO2_TACKLE_CD:      ds.b    11      ; post-tackle immunity ticks (~2.2s) per KO2 Team A slot
                        even
BKO_KO2_INJ_TMR:        ds.w    11      ; sideline recovery timer in VBLs (500 = 10s)
BKO_PREV_BX:            ds.w    9       ; Blue prev X (for 50 Hz half-step interp)
BKO_PREV_BY:            ds.w    9       ; Blue prev Y
BKO_CURR_BX:            ds.w    9       ; Blue curr X
BKO_CURR_BY:            ds.w    9       ; Blue curr Y
BKO_TEAM_B_CACHE:       dc.l    0       ; cached -$4fbc(a4) ptr for ste_draw_id fast test
BKO_MATCH_MODE:         dc.w    0       ; 0=KO2vKO2, 1=KO2vSB2, 2=SB2vKO2, 3=SB2vSB2
BKO_SUPPRESS_A:         dc.l    0       ; -$5012(a4) ptr when Team A is SB2, else 0
BKO_SUPPRESS_B:         dc.l    0       ; -$4fbc(a4) ptr when Team B is SB2, else 0
BKO_GETREADY_PEND:      dc.w    0       ; 1 = play "GET READY!" DMA voice when walkout ends
BKO_SB2_TEAM_HDR:       dc.l    0       ; active SB2 team KO2 header (Mode 1/2)
BKO_KO2_TEAM_HDR:       dc.l    0       ; active KO2 team KO2 header (Mode 1/2)
BKO_SB2_PAL13:          dc.w    $0147   ; STE color 13 (primary SB2 team armor)
BKO_SB2_PAL12:          dc.w    $0711   ; STE color 12 (rival SB2 team armor in Mode 3)
BKO_PRAC_SB2:           dc.w    0       ; 0=KO2 Practice, 1=SB2 Practice
BKO_PREV_RX:            ds.w    9       ; Red prev X (Mode 3 50 Hz interp)
BKO_PREV_RY:            ds.w    9       ; Red prev Y
BKO_CURR_RX:            ds.w    9       ; Red curr X
BKO_CURR_RY:            ds.w    9       ; Red curr Y
BKO_LAST_RED_CARR:      dc.l    0       ; last SB2 Red carrier (Mode 3)
BKO_DBG_WALL_CNT:       dc.l    0       ; telemetry: steel wall ricochet count
BKO_DBG_FOUL_CNT:       dc.l    0       ; telemetry: grass foul calls sent to KO2 ref
BKO_DBG_INJ_CNT:        dc.l    0       ; telemetry: steel-half injury KOs
BKO_DBG_PTS_CNT:        dc.l    0       ; telemetry: SB2 bonus point awards
BKO_DBG_GIMMICK_CNT:    dc.l    0       ; telemetry: dome/warp/chuter ball impulses
BKO_DBG_TICKS:          dc.l    0       ; telemetry: sb2_sim_tick executions
BKO_DBG_TACKLE_CNT:     dc.l    0       ; telemetry: real landed SB2 tackles on KO2
BKO_DBG_PICKUP_CNT:     dc.l    0       ; telemetry: Blue ball acquisitions (owner 0->1)
BKO_DBG_THROW_CNT:      dc.l    0       ; telemetry: Blue ball throws/passes/shots (1->0)
BKO_DBG_CARRY_TICKS:    dc.l    0       ; telemetry: 25 Hz ticks Blue holds ball
BKO_DBG_GRASS_TICKS:    dc.l    0       ; telemetry: 25 Hz ticks >=1 Blue cyborg in Grass half (y_sb>=610)
BKO_TOK_SUB:            dc.w    0       ; 25 Hz sub-counter for 1s SB2 floor-token timer
BKO_WARP_CD:            dc.w    0       ; 50 Hz warp portal re-trigger cooldown (15 VBLs)
BKO_DOME_CD:            dc.w    0       ; 50 Hz bounce dome re-trigger cooldown (10 VBLs)
BKO_MULT_CD:            dc.w    0       ; 50 Hz multiplier ramp re-trigger cooldown (25 VBLs)
BKO_ELEC_CD:            dc.w    0       ; 50 Hz electro-bumper re-trigger cooldown (12 VBLs)
BKO_ELEC_TMR:           dc.w    0       ; 50 Hz electrified ball lifetime (150 VBLs = 3s)
BKO_STAR_CD:            dc.w    0       ; 50 Hz 5-star bank re-trigger cooldown (8 VBLs)
BKO_DBG_STAR_CNT:       dc.l    0       ; telemetry: 5-star bank hits
BKO_DBG_WARP_CNT:       dc.l    0       ; telemetry: warp portal teleports
BKO_DBG_DOME_CNT:       dc.l    0       ; telemetry: bounce dome hits
BKO_DBG_MULT_CNT:       dc.l    0       ; telemetry: multiplier ramp hits
BKO_DBG_ELEC_CNT:       dc.l    0       ; telemetry: electro-bumper hits

str_bko_dome:           dc.b    "BOUNCE DOME +2",0
str_bko_star:           dc.b    "STAR BANK +2",0
str_bko_5star:          dc.b    "5 STARS! +10",0
str_bko_warp:           dc.b    "WARP PORTAL!",0
str_bko_elec:           dc.b    "ELECTRO BALL!",0
str_bko_m15:            dc.b    "MULTIPLIER X1.5",0
str_bko_m20:            dc.b    "MULTIPLIER X2.0",0
str_bko_mrst:           dc.b    "MULT CANCELLED!",0
                        even

; Static fake (a3) handles for up to 10 SB2 16x16 overlays (5-star lights / floor tokens)
BKO_OVL_HANDLES:        ds.l    10

; KO2 dir (0..7: N,NE,E,SE,S,SW,W,NW) -> SB2 IKBD joy bits (0=U,1=D,2=L,3=R)
bko_dir_to_joy:
        dc.b    $01,$09,$08,$0a,$02,$06,$04,$05
; Knockback displacement (+/-6px) per SB2 facing dir (0=N..7=NW)
bko_kb_dx:
        dc.b    0,4,6,4,0,-4,-6,-4
bko_kb_dy:
        dc.b    -6,-4,0,4,6,4,0,-4
; 8-dir 25 Hz Red mirror velocity tables (N,NE,E,SE,S,SW,W,NW)
bko_red_vx:
        dc.b    0,4,5,4,0,-4,-5,-4
bko_red_vy:
        dc.b    -5,-4,0,4,5,4,0,-4
; Role-tuned Brutal Deluxe AGG: GK=180, Def=150 (enforcers), Mid=125/135, Fwd=95
bko_blue_agg:
        dc.b    180,150,150,125,125,135,95,95,95
        even

; Brutal Kick Off T-shaped radar table (Steel North 136..776,152..696 + KO2 South 0..912,696..1392)
sko_rad_tbl:
        ; Horizontal lines
        dc.w    136, 152, 776           ; SB2 North goal line
        dc.w    0,   696, 912           ; Full halfway line + 136px steel bulkheads
        dc.w    192, 1176, 720          ; KO2 South penalty box top
        dc.w    336, 1320, 576          ; KO2 South 6-yard box top
        dc.w    0,   1392, 912          ; KO2 South goal line
        dc.w    -1
        ; Vertical lines
        dc.w    136, 152, 696           ; SB2 North left steel wall
        dc.w    776, 152, 696           ; SB2 North right steel wall
        dc.w    0,   696, 1392          ; KO2 South left touchline
        dc.w    912, 696, 1392          ; KO2 South right touchline
        dc.w    192, 1176, 1392         ; KO2 South box L
        dc.w    720, 1176, 1392         ; KO2 South box R
        dc.w    336, 1320, 1392         ; KO2 South 6-yd L
        dc.w    576, 1320, 1392         ; KO2 South 6-yd R
        dc.w    -1

; ---------------------------------------------------------------------------
; sko_install_extra_hooks: Patch KO2 hybrid pitch geometry, goals, fouls & loop
; ---------------------------------------------------------------------------
sko_install_extra_hooks:
        clr.w   BKO_SB2_ACTIVE
        clr.w   BKO_SPR32_CNT
        clr.w   BKO_SIM_PHASE
        clr.w   BKO_BALL_OWNER
        clr.w   BKO_CARRY_AGE
        clr.w   BKO_NO_PICKUP_TMR
        clr.l   BKO_STOLEN_BLUE
        clr.w   BKO_SB2_HALF
        move.w  #-1,BKO_SB2_SIDE
        clr.w   BKO_CANCEL_MEDIC
        clr.w   BKO_MEDIC_FSAFE
        clr.w   BKO_OVL_TICK
        clr.l   BKO_GRASS_FOUL_VICTIM
        clr.l   BKO_GRASS_FOUL_OFFEND
        clr.w   BKO_GRASS_FOUL_KIND
        clr.l   BKO_LAST_BLUE_CARR
        clr.l   BKO_RED_CARR_PTR
        clr.l   BKO_TEAM_B_CACHE
        clr.w   BKO_MATCH_MODE
        clr.w   BKO_GETREADY_PEND
        clr.l   BKO_SUPPRESS_A
        clr.l   BKO_SUPPRESS_B
        clr.l   BKO_SB2_TEAM_HDR
        clr.l   BKO_KO2_TEAM_HDR
        move.w  #$0147,BKO_SB2_PAL13
        move.w  #$0711,BKO_SB2_PAL12
        clr.w   BKO_PRAC_SB2
        clr.l   BKO_LAST_RED_CARR
        clr.l   BKO_DBG_WALL_CNT
        clr.l   BKO_DBG_FOUL_CNT
        clr.l   BKO_DBG_INJ_CNT
        clr.l   BKO_DBG_PTS_CNT
        clr.l   BKO_DBG_GIMMICK_CNT
        clr.l   BKO_DBG_TICKS
        clr.l   BKO_DBG_TACKLE_CNT
        clr.l   BKO_DBG_PICKUP_CNT
        clr.l   BKO_DBG_THROW_CNT
        clr.l   BKO_DBG_CARRY_TICKS
        clr.l   BKO_DBG_GRASS_TICKS
        clr.w   BKO_TOK_SUB
        clr.w   BKO_WARP_CD
        clr.w   BKO_DOME_CD
        clr.w   BKO_MULT_CD
        clr.w   BKO_ELEC_CD
        clr.w   BKO_ELEC_TMR
        clr.w   BKO_STAR_CD
        clr.l   BKO_DBG_STAR_CNT
        clr.l   BKO_DBG_WARP_CNT
        clr.l   BKO_DBG_DOME_CNT
        clr.l   BKO_DBG_MULT_CNT
        clr.l   BKO_DBG_ELEC_CNT
        bsr.w   bko_clear_ovl_handles

        ; Apply jmp/nop patch table into KO2 engine ($010000..$0204ac)
        lea     bko_patch_tbl(pc),a0
.bp_lp: move.l  (a0)+,d0
        beq.s   .bp_done
        movea.l d0,a1
        move.w  (a0)+,d1
        movea.l (a0)+,a2
        move.w  #$4ef9,(a1)+
        move.l  a2,(a1)+
        subq.w  #6,d1
        bls.s   .bp_lp
        lsr.w   #1,d1
        subq.w  #1,d1
.bp_nop:move.w  #$4e71,(a1)+
        dbra    d1,.bp_nop
        bra.s   .bp_lp
.bp_done:
        ; Inline North goal/box/camera immediates matching Brutal Kick Off geometry
        move.w  #BKO_S_GOAL_X0,$01eb6a+2.l
        move.w  #BKO_S_GOAL_X1,$01eb70+2.l
        move.w  #BKO_S_GOAL_X0-12,$01ebd0+2.l
        move.w  #BKO_S_GOAL_X1+12,$01ebd6+2.l
        move.w  #BKO_S_GOAL_X0+14,$01eb88+2.l
        move.w  #BKO_S_GOAL_X0+14,$01eb8e+2.l
        move.w  #BKO_S_GOAL_X1-14,$01eb92+2.l
        move.w  #BKO_S_GOAL_X1-14,$01eb98+2.l
        move.w  #BKO_S_PEN_X0,$01eb7c+2.l
        move.w  #BKO_S_PEN_X1,$01eb82+2.l
        move.w  #BKO_S_PEN_Y1,$01ecb6+2.l
        move.w  #BKO_S_PEN_X0,$01ecc8+2.l
        move.w  #BKO_S_PEN_X1,$01ecd2+2.l
        move.l  #$00d80000,$01ce64+2.l   ; North camera focus Y = 216
        move.l  #$00d80000,$01dcc2+2.l
        move.w  #BKO_S_SPOT_Y,$01dd7a+2.l
        move.w  #BKO_S_Y0+8,$01d660+2.l
        move.w  #BKO_S_Y0+16,$01d1e6+2.l
        move.w  #BKO_S_Y0+16,$01d252+2.l
        rts

bko_patch_tbl:
        dc.l    $0163b8
        dc.w    6
        dc.l    bko_ball_x_bounds
        dc.l    $0163ea
        dc.w    10
        dc.l    bko_ball_y_bounds
        dc.l    $01ca9c
        dc.w    6
        dc.l    bko_foul_filter
        dc.l    $01d0b8
        dc.w    8
        dc.l    bko_goal_a
        dc.l    $01d138
        dc.w    10
        dc.l    bko_goal_b
        dc.l    $01de22
        dc.w    12
        dc.l    bko_pen_goal
        dc.l    $01cf72
        dc.w    22
        dc.l    bko_corner_vs_gk
        dc.l    $01d644
        dc.w    6
        dc.l    bko_corner_ball_x
        dc.l    $01d65a
        dc.w    6
        dc.l    bko_corner_ball_y
        dc.l    $01dee6
        dc.w    32
        dc.l    bko_pen_box_check
        dc.l    $01df2e
        dc.w    18
        dc.l    bko_fk_dist_north
        dc.l    $01e0c8
        dc.w    8
        dc.l    bko_fk_wall_north
        dc.l    $0175fe
        dc.w    10
        dc.l    bko_ai_target_north
        dc.l    $017ebe
        dc.w    10
        dc.l    bko_ai_shoot_north
        dc.l    $01eb58
        dc.w    14
        dc.l    bko_gk_north_y1
        dc.l    $01eba6
        dc.w    12
        dc.l    bko_gk_north_y2
        dc.l    $01ebc4
        dc.w    12
        dc.l    bko_gk_save_north
        dc.l    $01ecc0
        dc.w    8
        dc.l    bko_gk_box_north_y
        dc.l    $01edc2
        dc.w    12
        dc.l    bko_gk_gkick_run
        dc.l    $01edee
        dc.w    12
        dc.l    bko_gk_gkick_ball
        dc.l    $01f74c
        dc.w    6
        dc.l    bko_walkout_pos
        dc.l    $01f776
        dc.w    6
        dc.l    bko_halftime_flip
        dc.l    $01f8ba
        dc.w    10
        dc.l    bko_tactic_postload
        dc.l    $010114
        dc.w    6
        dc.l    bko_init_all_teams
        dc.l    $0105f0
        dc.w    12
        dc.l    bko_protect_options_team
        dc.l    $01063c
        dc.w    8
        dc.l    bko_practice_menu
        dc.l    $0106c2
        dc.w    8
        dc.l    bko_practice_teams
        dc.l    $014b80
        dc.w    6
        dc.l    bko_get_player_name
        dc.l    $0160c8
        dc.w    8
        dc.l    bko_on_match_start
        dc.l    $01f8d2
        dc.w    42
        dc.l    bko_teams_loop
        dc.l    $01bfa2
        dc.w    46
        dc.l    bko_human_clamp
        dc.l    0

bko_clear_ovl_handles:
        movem.l d0/a0,-(sp)
        lea     BKO_OVL_HANDLES(pc),a0
        moveq   #9,d0
.coh:   clr.l   (a0)+
        dbra    d0,.coh
        movem.l (sp)+,d0/a0
        rts

; ---------------------------------------------------------------------------
; bko_match_init: Initialize SB2_STATE snapshot, callbacks & Rosetta mappings
; Called once at match start (when BKO_SB2_ACTIVE == 0) in User mode.
; ---------------------------------------------------------------------------
bko_match_init:
        movem.l d0-d7/a0-a6,-(sp)
        ; Copy pristine 24,064B SB2STA.SB2 ($094000) -> live SB2_STATE ($08c000)
        lea     SB2_STA_PRELOAD.l,a0
        lea     SB2_STATE.l,a1
        move.w  #(24064/4-1),d0
.bmi_cp:move.l  (a0)+,(a1)+
        dbra    d0,.bmi_cp

        ; Register all 5 relocated callbacks into SB2SIM.SB2 header ($082010..$082020)
        move.l  #bko_cb_award_pts,(SB2_SIM_BASE+$10).l
        move.l  #bko_cb_wall_bounds,(SB2_SIM_BASE+$14).l
        move.l  #bko_cb_injury_ko,(SB2_SIM_BASE+$18).l
        move.l  #bko_cb_tackle_hit,(SB2_SIM_BASE+$1c).l
        move.l  #bko_cb_score_hud,(SB2_SIM_BASE+$20).l
        clr.b   (SB2_SIM_BASE+$24).l    ; sb2_joy1
        clr.b   (SB2_SIM_BASE+$25).l    ; sb2_joy2
        clr.b   (SB2_SIM_BASE+$26).l    ; sb2_ym_mute

        ; Un-hide SB2 ball, clear scores, release carrier, set mode byte
        bclr.b  #7,(SB2_BALL+$22).l
        clr.l   (SB2_CARR).l
        move.l  #SB2_RED0,(SB2_LAST_THROW).l
        clr.w   (SB2_SCORE_B).l
        clr.w   (SB2_SCORE_R).l
        clr.b   (SB2_MULT_B).l
        clr.b   (SB2_MULT_R).l
        clr.b   (SB2_STARS_B).l
        clr.b   (SB2_STARS_R).l
        clr.w   (SB2_STATE+$2c4c).l     ; clear active floor-token timer/type
        clr.l   (SB2_STATE+$2c4e).l     ; clear active floor-token owner
        clr.b   (SB2_STATE+$00b0).l     ; clear electro zap counter
        bclr.b  #3,(SB2_BALL+$22).l     ; clear electrified ball flag
        ; Hide & scatter all 7 floor tokens off the (320,576) kickoff spot!
        lea     SB2_ITEMS.l,a0
        moveq   #0,d0
.bmi_it:bset.b  #7,$22(a0)
        move.w  d0,d1
        mulu.w  #48,d1
        addi.w  #160,d1
        move.w  d1,$14(a0)              ; x_sb = 160 + i*48
        move.w  d0,d1
        andi.w  #3,d1
        mulu.w  #80,d1
        addi.w  #180,d1
        move.w  d1,$16(a0)              ; y_sb = 180 + (i&3)*80 (North Steel only!)
        move.w  d0,d1
        mulu.w  #35,d1
        addi.w  #60,d1
        move.b  d1,$1f(a0)              ; staggered respawn timer
        lea     $28(a0),a0
        addq.w  #1,d0
        cmpi.w  #7,d0
        blt.s   .bmi_it
        move.b  #$03,(SB2_MODE).l       ; Red=mirrored(bit1=1), Blue=CPU initially(bit0=1), play(bit7=0)
        clr.b   (SB2_MODE+1).l
        lea     KO2_A4.l,a4

        ; Detect Match Mode (0=KO2vKO2, 1=KO2vSB2, 2=SB2vKO2, 3=SB2vSB2) from $41e +$16 tag ($FF = SB2)
        moveq   #0,d5                   ; Team A is SB2?
        moveq   #0,d6                   ; Team B is SB2?
        movea.l -$16fa(a4),a0
        cmpa.l  #0,a0
        beq.s   .bmi_ta_ok
        cmpi.b  #$ff,$16(a0)
        bne.s   .bmi_ta_ok
        moveq   #1,d5
.bmi_ta_ok:
        tst.w   -$5014(a4)              ; Practice mode: Team B is always lone KO2 GK!
        bne.s   .bmi_tb_ok
        movea.l -$16f6(a4),a1
        cmpa.l  #0,a1
        beq.s   .bmi_tb_ok
        cmpi.b  #$ff,$16(a1)
        bne.s   .bmi_tb_ok
        moveq   #1,d6
.bmi_tb_ok:
        move.w  d5,d0
        add.w   d0,d0
        or.w    d6,d0                   ; 0=KO2vKO2, 1=KO2vSB2, 2=SB2vKO2, 3=SB2vSB2
        move.w  d0,BKO_MATCH_MODE
        clr.l   BKO_SUPPRESS_A
        clr.l   BKO_SUPPRESS_B
        move.w  #$0147,BKO_SB2_PAL13
        move.w  #$0711,BKO_SB2_PAL12
        lea     bko_sb2_pal_tbl(pc),a2
        ; Mode-specific team header pointers & armor colors
        cmpi.w  #1,d0
        beq.w   .bmi_m1
        cmpi.w  #2,d0
        beq.w   .bmi_m2
        cmpi.w  #3,d0
        beq.w   .bmi_m3
        ; Mode 0: KO2 vs KO2
        lea     -$5012(a4),a0
        move.l  a0,BKO_KO2_TEAM_HDR
        lea     -$4fbc(a4),a0
        move.l  a0,BKO_SB2_TEAM_HDR
        bra.w   .bmi_m_done
.bmi_m1: ; Mode 1: KO2 (A) vs SB2 (B)
        move.l  -$4fbc(a4),BKO_SUPPRESS_B
        lea     -$4fbc(a4),a0
        move.l  a0,BKO_SB2_TEAM_HDR
        lea     -$5012(a4),a0
        move.l  a0,BKO_KO2_TEAM_HDR
        movea.l -$16f6(a4),a1
        moveq   #0,d1
        move.b  $17(a1),d1
        andi.w  #3,d1
        add.w   d1,d1
        move.w  0(a2,d1.w),BKO_SB2_PAL13
        bra.w   .bmi_m_done
.bmi_m2: ; Mode 2: SB2 (A) vs KO2 (B)
        move.l  -$5012(a4),BKO_SUPPRESS_A
        lea     -$5012(a4),a0
        move.l  a0,BKO_SB2_TEAM_HDR
        lea     -$4fbc(a4),a0
        move.l  a0,BKO_KO2_TEAM_HDR
        movea.l -$16fa(a4),a1
        moveq   #0,d1
        move.b  $17(a1),d1
        andi.w  #3,d1
        add.w   d1,d1
        move.w  0(a2,d1.w),BKO_SB2_PAL13
        bra.s   .bmi_m_done
.bmi_m3: ; Mode 3: SB2 (A = Blue/pal13) vs SB2 (B = Red/pal12)
        move.l  -$5012(a4),BKO_SUPPRESS_A
        move.l  -$4fbc(a4),BKO_SUPPRESS_B
        lea     -$5012(a4),a0
        move.l  a0,BKO_SB2_TEAM_HDR
        lea     -$4fbc(a4),a0
        move.l  a0,BKO_KO2_TEAM_HDR
        movea.l -$16fa(a4),a1
        moveq   #0,d1
        move.b  $17(a1),d1
        andi.w  #3,d1
        add.w   d1,d1
        move.w  0(a2,d1.w),BKO_SB2_PAL13
        movea.l -$16f6(a4),a1
        moveq   #0,d1
        move.b  $17(a1),d1
        andi.w  #3,d1
        add.w   d1,d1
        move.w  0(a2,d1.w),d2
        cmp.w   BKO_SB2_PAL13(pc),d2
        bne.s   .bmi_p12
        eori.w  #$0660,d2               ; guarantee distinct away color if same team!
.bmi_p12:move.w d2,BKO_SB2_PAL12
.bmi_m_done:
        ; Strictly enforce 9-player count on any SB2 team (slots 9 & 10 inactive!)
        move.l  BKO_SUPPRESS_A(pc),d0
        beq.s   .bmi_9b
        movea.l d0,a0
        clr.w   (9*$186+$c)(a0)
        clr.w   (10*$186+$c)(a0)
.bmi_9b:move.l  BKO_SUPPRESS_B(pc),d0
        beq.s   .bmi_9ok
        movea.l d0,a0
        clr.w   (9*$186+$c)(a0)
        clr.w   (10*$186+$c)(a0)
.bmi_9ok:
        ; Lenient Kick Off 2 referee on Grass South (Steel North remains lawless!)
        cmpi.w  #55,-$f48(a4)
        ble.s   .bmi_foul_ok
        move.w  #55,-$f48(a4)           ; cap KO2 foul% at 55 (lenient)
.bmi_foul_ok:
        cmpi.w  #20,-$f4e(a4)
        bge.s   .bmi_card_ok
        move.w  #20,-$f4e(a4)           ; floor KO2 card divisor at 20 (lenient)
.bmi_card_ok:
        ; Set SB2 human joystick control bits from active team(s)
        cmpi.w  #3,BKO_MATCH_MODE
        beq.s   .bmi_j_m3
        movea.l BKO_SB2_TEAM_HDR(pc),a0
        tst.l   $12(a0)
        beq.s   .bmi_bcpu
        bclr.b  #0,(SB2_MODE).l
        bra.s   .bmi_bcpu
.bmi_j_m3:
        bclr.b  #1,(SB2_MODE).l
        tst.l   -$5012+$12(a4)
        beq.s   .bmi_m3_b1
        bclr.b  #0,(SB2_MODE).l
.bmi_m3_b1:
        tst.l   -$4fbc+$12(a4)
        bne.s   .bmi_bcpu
        bset.b  #1,(SB2_MODE).l
.bmi_bcpu:
        ; Disable unused South Bounce Dome so South Grass has ZERO steel arena gimmicks!
        bset.b  #7,(SB2_DOME_S+$22).l
        ; Align both Electro-Bounce pads with drawn Electro-Bumpers on rows 12-13 (y_sb=408..472, center 440)
        move.w  #28,(SB2_WARP_L+$14).l
        move.w  #440,(SB2_WARP_L+$16).l
        move.w  #612,(SB2_WARP_R+$14).l
        move.w  #440,(SB2_WARP_R+$16).l
        ; Ensure North Bounce Dome is visible at (320, 320) -> Y_ko=440
        bclr.b  #7,(SB2_DOME_N+$22).l
        move.w  #135,(SB2_DOME_N+$20).l
        move.w  #320,(SB2_DOME_N+$14).l
        move.w  #320,(SB2_DOME_N+$16).l

        ; Role-tuned Brutal Deluxe cyborg stats (SB2_BLUE0[0..8]):
        ;   AGG from bko_blue_agg (carriers are still tackled 100% by sb2_L00e8ba!)
        lea     SB2_BLUE0.l,a0
        lea     bko_blue_agg(pc),a1
        moveq   #8,d0
.bmi_bs:move.b  (a1)+,$48(a0)           ; AGG: role-tuned
        move.b  #200,$49(a0)            ; ATT
        move.b  #175,$4a(a0)            ; DEF
        move.b  #185,$4b(a0)            ; SPD (tier 2 > 170)
        move.b  #210,$4c(a0)            ; THR
        move.b  #195,$4d(a0)            ; POW
        move.b  #180,$4e(a0)            ; STA
        move.b  #250,$4f(a0)            ; INT
        lea     SB2_P_STRIDE(a0),a0
        dbra    d0,.bmi_bs
        move.b  #245,(SB2_BLUE0+$49).l  ; GK ATT (matches original SB2 250!)
        move.b  #205,(SB2_BLUE0+$4b).l  ; GK SPD (tier 3 > 200 for full diving reach!)

        ; Cyborg stats for SB2_RED0[0..8]: unarmored KO2 in Modes 0..2, full cyborgs in Mode 3!
        cmpi.w  #3,BKO_MATCH_MODE
        beq.s   .bmi_rs_cyb
        lea     SB2_RED0.l,a0
        moveq   #8,d0
.bmi_rs:move.b  #115,$4a(a0)            ; DEF
        move.b  #180,$4c(a0)            ; THR (rebound power off steel gimmicks)
        move.b  #100,$4e(a0)            ; STA
        lea     SB2_P_STRIDE(a0),a0
        dbra    d0,.bmi_rs
        bra.s   .bmi_rs_done
.bmi_rs_cyb:
        lea     SB2_RED0.l,a0
        lea     bko_blue_agg(pc),a1
        moveq   #8,d0
.bmi_rc:move.b  (a1)+,$48(a0)
        move.b  #200,$49(a0)
        move.b  #175,$4a(a0)
        move.b  #185,$4b(a0)
        move.b  #210,$4c(a0)
        move.b  #195,$4d(a0)
        move.b  #180,$4e(a0)
        move.b  #250,$4f(a0)
        lea     SB2_P_STRIDE(a0),a0
        dbra    d0,.bmi_rc
        move.b  #245,(SB2_RED0+$49).l
        move.b  #205,(SB2_RED0+$4b).l
.bmi_rs_done:

        ; Reset persistent Team A HP (80), tackle grace cooldown (0) & injury timers (0)
        lea     BKO_KO2_HP(pc),a0
        lea     BKO_KO2_INJ_TMR(pc),a1
        lea     BKO_KO2_TACKLE_CD(pc),a2
        moveq   #10,d0
.bmi_hp:move.b  #80,(a0)+
        clr.w   (a1)+
        clr.b   (a2)+
        dbra    d0,.bmi_hp

        ; Reset mapping & interpolation buffers
        lea     BKO_RED_TO_KO2(pc),a0
        lea     SB2_BLUE0.l,a1
        lea     BKO_PREV_BX(pc),a2
        lea     BKO_PREV_BY(pc),a3
        lea     BKO_CURR_BX(pc),a5
        lea     BKO_CURR_BY(pc),a6
        moveq   #8,d0
.bmi_mp:move.w  d0,d1
        neg.w   d1
        addq.w  #8,d1
        move.w  d1,(a0)+
        move.w  $14(a1),(a2)+
        move.w  $14(a1),(a5)+
        move.w  $16(a1),(a3)+
        move.w  $16(a1),(a6)+
        lea     SB2_P_STRIDE(a1),a1
        dbra    d0,.bmi_mp
        lea     SB2_RED0.l,a1
        lea     BKO_PREV_RX(pc),a2
        lea     BKO_PREV_RY(pc),a3
        lea     BKO_CURR_RX(pc),a5
        lea     BKO_CURR_RY(pc),a6
        moveq   #8,d0
.bmi_mr:move.w  $14(a1),(a2)+
        move.w  $14(a1),(a5)+
        move.w  $16(a1),(a3)+
        move.w  $16(a1),(a6)+
        lea     SB2_P_STRIDE(a1),a1
        dbra    d0,.bmi_mr
        clr.l   BKO_LAST_RED_CARR

        move.l  -$4fbc(a4),BKO_TEAM_B_CACHE
        clr.w   BKO_SIM_PHASE
        clr.w   BKO_BALL_OWNER
        clr.w   BKO_CARRY_AGE
        clr.w   BKO_NO_PICKUP_TMR
        clr.l   BKO_STOLEN_BLUE
        clr.w   BKO_SB2_HALF
        move.w  #-1,BKO_SB2_SIDE
        clr.w   BKO_CANCEL_MEDIC
        clr.w   BKO_MEDIC_FSAFE
        clr.l   BKO_GRASS_FOUL_VICTIM
        clr.l   BKO_GRASS_FOUL_OFFEND
        clr.w   BKO_GRASS_FOUL_KIND
        clr.l   BKO_LAST_BLUE_CARR
        clr.l   BKO_RED_CARR_PTR
        clr.l   BKO_DBG_WALL_CNT
        clr.l   BKO_DBG_FOUL_CNT
        clr.l   BKO_DBG_INJ_CNT
        clr.l   BKO_DBG_PTS_CNT
        clr.l   BKO_DBG_GIMMICK_CNT
        clr.l   BKO_DBG_TICKS
        clr.l   BKO_DBG_TACKLE_CNT
        clr.l   BKO_DBG_PICKUP_CNT
        clr.l   BKO_DBG_THROW_CNT
        clr.l   BKO_DBG_CARRY_TICKS
        clr.l   BKO_DBG_GRASS_TICKS
        clr.w   BKO_TOK_SUB
        clr.w   BKO_WARP_CD
        clr.w   BKO_DOME_CD
        clr.w   BKO_MULT_CD
        clr.w   BKO_ELEC_CD
        clr.w   BKO_ELEC_TMR
        clr.w   BKO_STAR_CD
        clr.l   BKO_DBG_STAR_CNT
        clr.l   BKO_DBG_WARP_CNT
        clr.l   BKO_DBG_DOME_CNT
        clr.l   BKO_DBG_MULT_CNT
        clr.l   BKO_DBG_ELEC_CNT
        bsr.w   bko_clear_ovl_handles

        move.w  #1,BKO_GETREADY_PEND
        move.w  #1,BKO_SB2_ACTIVE
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; Play SB2 YM2149 sound effect safely (d0=sfx, d1=prio)
; ---------------------------------------------------------------------------
bko_ym_play:
        movem.l d0-d7/a0-a6,-(sp)
        jsr     (SB2_SIM_BASE+$08).l
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; Play iconic Amiga Speedball 2 STE DMA voice/gong sample (slot 17..19)
; Inputs: a2 = script ptr (bko_scr_*), d0.w = BKO_DMA_LOCK duration in VBLs
; Safe from ANY context including SB2SIM callbacks (temporarily sets a4=KO2_A4).
; ---------------------------------------------------------------------------
bko_scr_icecream:       dc.w    18, 18, 0       ; "ICE CREAM! ICE CREAM!" (slot 17 x2)
bko_scr_getready:       dc.w    19, 0           ; "GET READY!" (slot 18)
bko_scr_gong:           dc.w    20, 0           ; Steel Gong (slot 19)

bko_play_dma_voice:
        movem.l d0/a2/a4,-(sp)
        lea     KO2_A4.l,a4
        tst.w   -$5eec(a4)              ; sound muted?
        bne.s   .pdv_r
        tst.l   STE_SND_BASE
        beq.s   .pdv_r
        move.w  d0,BKO_DMA_LOCK
        bsr.w   ste_play_voice_hi
.pdv_r: movem.l (sp)+,d0/a2/a4
        rts

; ---------------------------------------------------------------------------
; Helper: multiply base points d0.w by SB2 multiplier byte d1.b (0=1x,1=1.5x,2=2x)
; ---------------------------------------------------------------------------
bko_apply_mult:
        andi.w  #3,d1
        beq.s   .bam_r
        cmpi.w  #1,d1
        beq.s   .bam_15
        add.w   d0,d0
        rts
.bam_15:move.w  d0,d1
        lsr.w   #1,d1
        add.w   d1,d0
.bam_r: rts

; ---------------------------------------------------------------------------
; Unified 10-Point Goal Hooks ($01d0b8, $01d138, $01de22)
; ---------------------------------------------------------------------------
bko_goal_a:
        movem.l d0-d1,-(sp)
        moveq   #10,d0
        move.b  (SB2_MULT_R).l,d1
        cmpi.w  #2,BKO_MATCH_MODE
        blt.s   .bga_m
        move.b  (SB2_MULT_B).l,d1
.bga_m: bsr.s   bko_apply_mult
        add.w   d0,-$4f66(a4)
        movem.l (sp)+,d0-d1
        tst.w   -$5014(a4)
        jmp     $01d0c0.l

bko_goal_b:
        movem.l d0-d1,-(sp)
        moveq   #10,d0
        move.b  (SB2_MULT_B).l,d1
        cmpi.w  #2,BKO_MATCH_MODE
        blt.s   .bgb_m
        move.b  (SB2_MULT_R).l,d1
.bgb_m: bsr.s   bko_apply_mult
        add.w   d0,-$4f64(a4)
        movem.l (sp)+,d0-d1
        clr.w   -$4f50(a4)
        jmp     $01d142.l

bko_pen_goal:
        beq.s   .bpg_a
        movem.l d0-d1,-(sp)
        moveq   #10,d0
        move.b  (SB2_MULT_B).l,d1
        cmpi.w  #2,BKO_MATCH_MODE
        blt.s   .bpg_bm
        move.b  (SB2_MULT_R).l,d1
.bpg_bm:bsr.w   bko_apply_mult
        add.w   d0,-$4f64(a4)
        movem.l (sp)+,d0-d1
        jmp     $01de2e.l
.bpg_a: movem.l d0-d1,-(sp)
        moveq   #10,d0
        move.b  (SB2_MULT_R).l,d1
        cmpi.w  #2,BKO_MATCH_MODE
        blt.s   .bpg_am
        move.b  (SB2_MULT_B).l,d1
.bpg_am:bsr.w   bko_apply_mult
        add.w   d0,-$4f66(a4)
        movem.l (sp)+,d0-d1
        jmp     $01de2e.l

; ---------------------------------------------------------------------------
; Lawless Steel North Foul Filter ($01ca9c)
; Any tackle/foul in Steel North (victim Y < 696) is ignored by KO2 Referee!
; ---------------------------------------------------------------------------
bko_foul_filter:
        cmpi.w  #BKO_HALF_Y,$4(a6)
        blt.s   .bff_rts
        tst.w   -$4f32(a4)
        bne.s   .bff_rts
        jmp     $01caa2.l
.bff_rts:
        rts

; ---------------------------------------------------------------------------
; 5 Relocated SB2 Simulation Callbacks (called from inside SB2SIM.SB2!)
; ---------------------------------------------------------------------------
bko_cb_award_pts:
        ; a0 = SB2 score ptr ($385a Blue, $385c Red), d1.w = base pts
        tst.w   BKO_CANCEL_MEDIC
        bne.s   .cap_r
        move.w  d1,d0
        lea     KO2_A4.l,a4
        cmpa.l  #SB2_SCORE_B,a0
        beq.s   .cap_b
        move.b  (SB2_MULT_R).l,d1
        bsr.w   bko_apply_mult
        cmpi.w  #2,BKO_MATCH_MODE
        blt.s   .cap_ra
        add.w   d0,-$4f64(a4)           ; Modes 2/3: Red = Team B
        addq.l  #1,BKO_DBG_PTS_CNT
        rts
.cap_ra:add.w   d0,-$4f66(a4)           ; Modes 0/1: Red = Team A
        addq.l  #1,BKO_DBG_PTS_CNT
        rts
.cap_b: move.b  (SB2_MULT_B).l,d1
        bsr.w   bko_apply_mult
        cmpi.w  #2,BKO_MATCH_MODE
        blt.s   .cap_bb
        add.w   d0,-$4f66(a4)           ; Modes 2/3: Blue = Team A
        addq.l  #1,BKO_DBG_PTS_CNT
        rts
.cap_bb:add.w   d0,-$4f64(a4)           ; Modes 0/1: Blue = Team B
        addq.l  #1,BKO_DBG_PTS_CNT
.cap_r: rts

bko_cb_wall_bounds:
        ; a5 = SB2 entity, d6.w = margin -> return d0.b=1 to skip SB2 steel wall bounce
        btst.b  #7,$22(a5)
        bne.s   .cwb_ret1
        cmpi.w  #(BKO_HALF_Y-120),$16(a5) ; y_sb >= 576 => South Grass Half!
        blt.s   .cwb_steel
        ; CRITICAL: integrate authentic SB2 velocity (X += VX, Y += VY) on South Grass!
        move.w  $18(a5),d1
        add.w   d1,$14(a5)
        move.w  $1a(a5),d1
        add.w   d1,$16(a5)
        ; If crossing North into Steel half outside corridor [32..608], slide along bulkhead!
        cmpi.w  #(BKO_HALF_Y-120),$16(a5)
        bge.s   .cwb_grass_x
        cmpi.w  #32,$14(a5)
        blt.s   .cwb_bulk_l
        cmpi.w  #608,$14(a5)
        ble.s   .cwb_ret1               ; crossed cleanly North into 640px steel corridor!
        move.w  #(BKO_HALF_Y-120),$16(a5)
        subq.w  #4,$14(a5)              ; slide smoothly inward along right bulkhead
        bra.s   .cwb_grass_x
.cwb_bulk_l:
        move.w  #(BKO_HALF_Y-120),$16(a5)
        addq.w  #4,$14(a5)              ; slide smoothly inward along left bulkhead
.cwb_grass_x:
        ; Clamp to full wide KO2 grass pitch: x_sb in [-120..760], y_sb <= 1256 (Y_ko <= 1376)
        move.w  #-120,d1
        cmp.w   $14(a5),d1
        ble.s   .cwb_xhi
        move.w  d1,$14(a5)
        bra.s   .cwb_y
.cwb_xhi:
        move.w  #760,d1
        cmp.w   $14(a5),d1
        bge.s   .cwb_y
        move.w  d1,$14(a5)
.cwb_y:
        move.w  #1260,d1
        cmpa.l  #SB2_BALL,a5
        bne.s   .cwb_yc
        move.w  #1300,d1                ; let shots cross South goal line (1272) cleanly!
.cwb_yc:cmp.w   $16(a5),d1
        bge.s   .cwb_ret1
        move.w  d1,$16(a5)
.cwb_ret1:
        moveq   #1,d0
        rts
.cwb_steel:
        moveq   #0,d0                   ; let SB2 execute authentic steel wall bounce + velocity!
        rts

bko_cb_injury_ko:
        ; Mode 3 (SB2 vs SB2): SB2 handles both teams' injuries & medics natively!
        cmpi.w  #3,BKO_MATCH_MODE
        beq.s   .cik_ic
        ; a5 = SB2 victim ptr
        cmpa.l  #SB2_RED0,a5
        bcs.s   .cik_r
        cmpa.l  #SB2_RED_END,a5
        bcc.s   .cik_r
        ; Map SB2 Red struct -> KO2 Team A slot index
        bsr.w   bko_red_ptr_to_ko2
        tst.l   d0
        beq.s   .cik_r
        movea.l d0,a6                   ; a6 = KO2 Team A player struct
        cmpi.w  #(BKO_HALF_Y-120),$16(a5)
        bge.s   .cik_grass
        ; Steel North KO! Sideline KO2 player for 10 seconds (500 VBLs) while medics run!
        move.w  #1,BKO_MEDIC_FSAFE      ; start failsafe (counts up)
        clr.w   $c(a6)                  ; sideline KO2 player
        lea     BKO_KO2_INJ_TMR(pc),a1
        add.w   d1,d1
        move.w  #500,0(a1,d1.w)         ; 500 VBLs = 10s
        addq.l  #1,BKO_DBG_INJ_CNT
.cik_ic:lea     bko_scr_icecream(pc),a2
        move.w  #132,d0
        bsr.w   bko_play_dma_voice
        rts
.cik_grass:
        ; Grass South KO -> cancel SB2 medic pause & turn into a real KO2 Grass Foul!
        move.w  #1,BKO_CANCEL_MEDIC
        move.b  #48,$45(a5)             ; keep player alive on grass
        bsr.w   bko_queue_grass_foul
.cik_r: rts

bko_cb_tackle_hit:
        ; Mode 3 (SB2 vs SB2): SB2 handles both teams' tackles natively!
        cmpi.w  #3,BKO_MATCH_MODE
        beq.w   .cth_r
        ; a4 = SB2 tackler (Blue), a5 = SB2 victim (Red)
        cmpa.l  #SB2_BLUE0,a4
        bcs.w   .cth_r
        cmpa.l  #SB2_BLUE_END,a4
        bcc.w   .cth_r
        cmpa.l  #SB2_RED0,a5
        bcs.w   .cth_r
        cmpa.l  #SB2_RED_END,a5
        bcc.w   .cth_r
        movea.l a4,a2                   ; preserve SB2 Blue tackler ptr
        bsr.w   bko_red_ptr_to_ko2      ; returns d0 = KO2 Team A victim (sets a4 = KO2_A4)
        tst.l   d0
        beq.w   .cth_r
        movea.l d0,a6                   ; a6 = KO2 Team A footballer victim
        ; Map exact SB2 Blue tackler (a2) -> KO2 Team B puppet offender (a3)
        move.l  a2,d0
        subi.l  #SB2_BLUE0,d0
        divu.w  #SB2_P_STRIDE,d0
        cmpi.w  #9,d0
        bcc.w   .cth_r
        mulu.w  #$186,d0
        movea.l BKO_SB2_TEAM_HDR(pc),a0
        movea.l (a0),a3
        adda.l  d0,a3                   ; a3 = exact KO2 offender puppet for SB2 team
        addq.l  #1,BKO_DBG_TACKLE_CNT

        ; ALWAYS dislodge carrier, knock KO2 footballer FLAT briefly (~1.0s), set immunity & knockback!
        movea.l BKO_KO2_TEAM_HDR(pc),a0
        cmpa.l  4(a0),a6
        bne.s   .cth_kd
        clr.l   4(a0)
.cth_kd:move.w  #$0e,$c(a6)             ; grounded tumble state!
        move.w  #$0500,$a2(a6)          ; 40 frames = ~1.0s crisp tumble & recovery!
        clr.w   $10(a6)
        ; Set ~2.2s (110 VBL) post-tackle grace cooldown on KO2 slot d1.w
        cmpi.w  #11,d1
        bcc.s   .cth_nocd
        lea     BKO_KO2_TACKLE_CD(pc),a0
        move.b  #110,0(a0,d1.w)
.cth_nocd:
        ; Apply ±6px knockback in tackler's facing direction ($1e(a2))
        moveq   #0,d0
        move.b  $1e(a2),d0
        andi.w  #7,d0
        lea     bko_kb_dx(pc),a0
        move.b  0(a0,d0.w),d1
        ext.w   d1
        add.w   (a6),d1
        lea     bko_kb_dy(pc),a0
        move.b  0(a0,d0.w),d2
        ext.w   d2
        add.w   $4(a6),d2
        ; Clamp Y to [BKO_S_Y0+16 .. BKO_K_Y1-16]
        cmpi.w  #(BKO_S_Y0+16),d2
        bge.s   .cth_y1
        move.w  #(BKO_S_Y0+16),d2
        bra.s   .cth_xc
.cth_y1:cmpi.w  #(BKO_K_Y1-16),d2
        ble.s   .cth_xc
        move.w  #(BKO_K_Y1-16),d2
.cth_xc:cmpi.w  #BKO_HALF_Y,d2
        bge.s   .cth_xs
        cmpi.w  #(BKO_S_X0+32),d1
        bge.s   .cth_xn
        move.w  #(BKO_S_X0+32),d1
        bra.s   .cth_wr
.cth_xn:cmpi.w  #(BKO_S_X1-32),d1
        ble.s   .cth_wr
        move.w  #(BKO_S_X1-32),d1
        bra.s   .cth_wr
.cth_xs:cmpi.w  #16,d1
        bge.s   .cth_x2
        moveq   #16,d1
        bra.s   .cth_wr
.cth_x2:cmpi.w  #896,d1
        ble.s   .cth_wr
        move.w  #896,d1
.cth_wr:move.w  d1,(a6)
        move.w  d2,$4(a6)

        ; Grass South only: queue real KO2 Referee foul/card call using exact offender!
        cmpi.w  #(BKO_HALF_Y-120),$16(a5)
        blt.s   .cth_r
        tst.w   -$f82(a4)
        bne.s   .cth_r
        tst.w   -$4f32(a4)
        bne.s   .cth_r
        tst.l   BKO_GRASS_FOUL_VICTIM
        bne.s   .cth_r
        move.l  a6,BKO_GRASS_FOUL_VICTIM
        move.l  a3,BKO_GRASS_FOUL_OFFEND
        clr.w   BKO_GRASS_FOUL_KIND     ; normal tackle on Grass South (40%)
.cth_r: rts

bko_cb_score_hud:
        rts                             ; KO2 $01b1a8 auto-refreshes HUD scores!

; Helper: a5 = SB2 Red ptr -> returns d0.l = KO2 Team A player ptr (0 if invalid), d1.w = KO2 slot
bko_red_ptr_to_ko2:
        move.l  a5,d0
        subi.l  #SB2_RED0,d0
        divu.w  #SB2_P_STRIDE,d0        ; d0.w = Red index 0..8
        cmpi.w  #9,d0
        bcc.s   .r2k_0
        lea     BKO_RED_TO_KO2(pc),a0
        add.w   d0,d0
        move.w  0(a0,d0.w),d1           ; KO2 Team A slot (0..10)
        cmpi.w  #11,d1
        bcc.s   .r2k_0
        lea     KO2_A4.l,a4
        movea.l BKO_KO2_TEAM_HDR(pc),a0
        movea.l (a0),a0
        move.w  d1,d0
        mulu.w  #$186,d0
        adda.l  d0,a0
        move.l  a0,d0
        rts
.r2k_0: moveq   #0,d0
        rts

; Helper: queue deferred KO2 foul on grass (a6 = KO2 victim ptr, a5 = SB2 victim ptr)
bko_queue_grass_foul:
        tst.l   BKO_GRASS_FOUL_VICTIM
        bne.s   .qgf_r
        move.l  a6,BKO_GRASS_FOUL_VICTIM
        ; Pick nearest SB2 Blue player (KO2 Team B slot 0..8) as offender puppet a5
        lea     SB2_BLUE0.l,a0
        move.w  $14(a5),d2
        move.w  $16(a5),d3
        moveq   #0,d4                   ; best idx
        move.l  #$7fffffff,d5           ; best L1 dist
        moveq   #8,d7
        moveq   #0,d6
.qgf_lp:move.w  $14(a0),d0
        sub.w   d2,d0
        bpl.s   .qgf_x
        neg.w   d0
.qgf_x: move.w  $16(a0),d1
        sub.w   d3,d1
        bpl.s   .qgf_y
        neg.w   d1
.qgf_y: add.w   d1,d0
        ext.l   d0
        cmp.l   d5,d0
        bge.s   .qgf_nx
        move.l  d0,d5
        move.w  d6,d4
.qgf_nx:lea     SB2_P_STRIDE(a0),a0
        addq.w  #1,d6
        dbra    d7,.qgf_lp
        lea     KO2_A4.l,a4
        movea.l BKO_SB2_TEAM_HDR(pc),a0
        movea.l (a0),a0
        mulu.w  #$186,d4
        adda.l  d4,a0
        move.l  a0,BKO_GRASS_FOUL_OFFEND
        move.w  #1,BKO_GRASS_FOUL_KIND  ; KO-level tackle on Grass South (75%)
.qgf_r: rts

; ---------------------------------------------------------------------------
; Unified Dual-Engine Team Loop Hook ($01f8d2..$01f8fb, replaces KO2 A+B loop!)
; Handles all 4 modes: 0=KO2vKO2, 1=KO2vSB2, 2=SB2vKO2, 3=SB2vSB2
; ---------------------------------------------------------------------------
bko_teams_loop:
        ; Ensure SB2 binary is initialized at start of every match
        tst.w   BKO_SB2_ACTIVE
        bne.s   .tbl_act
        tst.w   STE_PITCH_OK
        beq.w   .tbl_orig_both
        bsr.w   bko_match_init
.tbl_act:
        move.l  -$4fbc(a4),BKO_TEAM_B_CACHE
        addq.w  #1,BKO_OVL_TICK
        tst.w   BKO_GETREADY_PEND
        beq.s   .tbl_gr_ok
        tst.w   STE_WALKOUT
        bne.s   .tbl_gr_ok
        clr.w   BKO_GETREADY_PEND
        lea     bko_scr_getready(pc),a2
        moveq   #45,d0
        bsr.w   bko_play_dma_voice
.tbl_gr_ok:

        ; Enforce 9-player count on any SB2 team (even during walkout/deadball!)
        move.l  BKO_SUPPRESS_A(pc),d0
        beq.s   .tbl_9b
        movea.l d0,a2
        clr.w   (9*$186+$c)(a2)
        clr.w   (10*$186+$c)(a2)
.tbl_9b:move.l  BKO_SUPPRESS_B(pc),d0
        beq.s   .tbl_9ok
        movea.l d0,a2
        clr.w   (9*$186+$c)(a2)
        clr.w   (10*$186+$c)(a2)
.tbl_9ok:
        move.w  BKO_MATCH_MODE(pc),d0
        beq.w   .tbl_m0_ko2
        cmpi.w  #2,d0
        beq.w   .tbl_m2_sb2_a
        cmpi.w  #3,d0
        beq.w   .tbl_m3_sb2_both

        ; --- Mode 1: KO2 (Team A) vs SB2 (Team B) ---
        lea     -$5012(a4),a0
        lea     -$4fbc(a4),a1
        clr.w   -$14f4(a4)
        move.w  #4,-$ecc(a4)
        jsr     $01f8fc.l
        lea     -$4fbc(a4),a0
        lea     -$5012(a4),a1
        move.w  #2,-$ecc(a4)
        move.w  #$64,-$14f4(a4)
        bra.w   .tbl_sb2_side

.tbl_m2_sb2_a:
        ; --- Mode 2: SB2 (Team A) vs KO2 (Team B) ---
        lea     -$4fbc(a4),a0
        lea     -$5012(a4),a1
        move.w  #2,-$ecc(a4)
        move.w  #$64,-$14f4(a4)
        jsr     $01f8fc.l
        lea     -$5012(a4),a0
        lea     -$4fbc(a4),a1
        clr.w   -$14f4(a4)
        move.w  #4,-$ecc(a4)
        bra.w   .tbl_sb2_side

.tbl_m0_ko2:
        ; --- Mode 0: KO2 vs KO2 on hybrid Steel/Grass pitch (+50 Hz pinball!) ---
        bsr.w   .tbl_orig_both
        bsr.w   bko_build_spr32_dome_only
        bra.w   bko_sync_ovl16

.tbl_m3_sb2_both:
        ; --- Mode 3: SB2 (Team A = Blue) vs SB2 (Team B = Red) ---
        move.w  -$5012+$8(a4),d0
        cmp.w   BKO_SB2_SIDE(pc),d0
        beq.s   .m3_sok
        move.w  d0,BKO_SB2_SIDE
        bsr.w   bko_apply_sb2_side
.m3_sok:tst.w   -$f82(a4)
        beq.s   .m3_open
        ; Deadball: let KO2 position both teams (slots 9..10 already zeroed!)
        bsr.w   .tbl_orig_both
        clr.l   (SB2_CARR).l
        clr.w   BKO_BALL_OWNER
        clr.b   (SB2_SIM_BASE+$24).l
        clr.b   (SB2_SIM_BASE+$25).l
        bsr.w   bko_sync_deadball_spr32_both
        bra.w   bko_build_spr32_deadball
.m3_open:
        movem.l d0-d7/a0-a6,-(sp)
        bsr.w   bko_open_play_tick_m3
        movem.l (sp)+,d0-d7/a0-a6
        rts

.tbl_orig_both:
        lea     -$5012(a4),a0
        lea     -$4fbc(a4),a1
        clr.w   -$14f4(a4)
        move.w  #4,-$ecc(a4)
        jsr     $01f8fc.l
        lea     -$4fbc(a4),a0
        lea     -$5012(a4),a1
        move.w  #2,-$ecc(a4)
        move.w  #$64,-$14f4(a4)
        jmp     $01f8fc.l

.tbl_sb2_side:
        ; Dynamic side-aware SB2 formation & attack dir (handles kickoff & halftime cleanly!)
        movea.l BKO_SB2_TEAM_HDR(pc),a2
        move.w  $8(a2),d0
        cmp.w   BKO_SB2_SIDE(pc),d0
        beq.s   .tbl_side_ok
        move.w  d0,BKO_SB2_SIDE
        bsr.w   bko_apply_sb2_side
.tbl_side_ok:
        ; Step injury recovery timers for KO2 team (10s = 500 VBLs sideline!)
        bsr.w   bko_step_injuries

        ; Dead-ball / set-piece / celebration / walkout -> KO2 owns positioning!
        tst.w   -$f82(a4)
        beq.w   .tbl_open
        clr.l   (SB2_CARR).l
        tst.l   (SB2_LAST_THROW).l
        bne.s   .tbl_lt_ok
        move.l  #SB2_RED0,(SB2_LAST_THROW).l
.tbl_lt_ok:
        clr.w   BKO_BALL_OWNER
        clr.w   BKO_CARRY_AGE
        clr.w   BKO_NO_PICKUP_TMR
        move.l  BKO_STOLEN_BLUE(pc),d0
        beq.s   .tbl_sb_ok
        movea.l d0,a2
        bclr.b  #2,$22(a2)
        clr.l   BKO_STOLEN_BLUE
.tbl_sb_ok:
        clr.l   BKO_GRASS_FOUL_VICTIM
        clr.w   BKO_GRASS_FOUL_KIND
        clr.l   BKO_LAST_BLUE_CARR
        clr.b   (SB2_SIM_BASE+$24).l
        move.b  #$03,(SB2_MODE).l
        movea.l BKO_SB2_TEAM_HDR(pc),a2
        tst.l   $12(a2)
        beq.s   .tbl_db_go
        bclr.b  #0,(SB2_MODE).l
.tbl_db_go:
        jsr     $01f8fc.l
        bsr.w   bko_sync_deadball_spr32
        bra.w   bko_build_spr32_deadball

.tbl_open:
        movem.l d0-d7/a0-a6,-(sp)
        bsr.w   bko_open_play_tick
        movem.l (sp)+,d0-d7/a0-a6
        rts

bko_step_injuries:
        movem.l d0-d1/a0-a3,-(sp)
        lea     BKO_KO2_INJ_TMR(pc),a0
        lea     BKO_KO2_HP(pc),a1
        movea.l BKO_KO2_TEAM_HDR(pc),a2
        movea.l (a2),a2
        lea     BKO_KO2_TACKLE_CD(pc),a3
        moveq   #10,d0
.bsi_lp:tst.b   (a3)
        beq.s   .bsi_cd_ok
        subq.b  #1,(a3)
.bsi_cd_ok:
        move.w  (a0),d1
        beq.s   .bsi_nx
        subq.w  #1,d1
        move.w  d1,(a0)
        bne.s   .bsi_nx
        ; Return player to midfield touchline at full HP (80)!
        move.b  #80,(a1)
        move.w  #1,$c(a2)
        move.w  #BKO_S_X0+24,(a2)
        move.w  #BKO_HALF_Y,$4(a2)
.bsi_nx:; Open-play North Steel wall clamp & smooth bulkhead approach funnel for KO2 Team A
        tst.w   -$f82(a4)
        bne.w   .bsi_clok
        tst.w   $c(a2)
        beq.w   .bsi_clok
        cmpi.w  #BKO_HALF_Y,$4(a2)
        bge.s   .bsi_south_fun
        cmpi.w  #(BKO_S_X0+32),(a2)
        blt.s   .bsi_wl
        cmpi.w  #(BKO_S_X1-32),(a2)
        bgt.s   .bsi_wr
        bra.s   .bsi_ylo
.bsi_wl:cmpi.w  #(BKO_HALF_Y-16),$4(a2)
        blt.s   .bsi_wl_c
        move.w  #(BKO_HALF_Y+2),$4(a2)
        addq.w  #4,(a2)
        bra.s   .bsi_clok
.bsi_wl_c:
        move.w  #(BKO_S_X0+32),(a2)
        bra.s   .bsi_ylo
.bsi_wr:cmpi.w  #(BKO_HALF_Y-16),$4(a2)
        blt.s   .bsi_wr_c
        move.w  #(BKO_HALF_Y+2),$4(a2)
        subq.w  #4,(a2)
        bra.s   .bsi_clok
.bsi_wr_c:
        move.w  #(BKO_S_X1-32),(a2)
.bsi_ylo:
        cmpi.w  #(BKO_S_Y0+4),$4(a2)
        bge.s   .bsi_clok
        move.w  #(BKO_S_Y0+4),$4(a2)
        bra.s   .bsi_clok
.bsi_south_fun:
        ; South Grass bulkhead approach pocket (696..749): funnel North-bound wingers inward!
        cmpi.w  #(BKO_HALF_Y+54),$4(a2)
        bge.s   .bsi_clok
        cmpi.w  #(BKO_S_X0+36),(a2)
        blt.s   .bsi_fl
        cmpi.w  #(BKO_S_X1-36),(a2)
        ble.s   .bsi_clok
        move.b  $9(a2),d1
        andi.b  #7,d1
        beq.s   .bsi_fr_go
        cmpi.b  #1,d1
        beq.s   .bsi_fr_go
        cmpi.b  #7,d1
        bne.s   .bsi_clok
.bsi_fr_go:
        subq.w  #2,(a2)
        move.w  #7,$8(a2)
        bra.s   .bsi_clok
.bsi_fl:move.b  $9(a2),d1
        andi.b  #7,d1
        beq.s   .bsi_fl_go
        cmpi.b  #1,d1
        beq.s   .bsi_fl_go
        cmpi.b  #7,d1
        bne.s   .bsi_clok
.bsi_fl_go:
        addq.w  #2,(a2)
        move.w  #1,$8(a2)
.bsi_clok:
        addq.l  #2,a0
        addq.l  #1,a1
        addq.l  #1,a3
        lea     $186(a2),a2
        dbra    d0,.bsi_lp
        movem.l (sp)+,d0-d1/a0-a3
        rts

; ---------------------------------------------------------------------------
; bko_open_play_tick: 25 Hz full SB2 simulation + 50 Hz visual interpolation
; ---------------------------------------------------------------------------
bko_open_play_tick:
        lea     KO2_A4.l,a4
        eori.w  #1,BKO_SIM_PHASE
        tst.w   BKO_SIM_PHASE
        beq.w   bko_odd_vbl_interp

        ; === EVEN VBL: Full Rosetta Stone Sync -> sb2_sim_tick -> Write-Back ===
        ; 1. Sync SB2 camera ($04cc/$04ce) from KO2 STE camera (full Grass South wings/goal!)
        move.w  STE_CUR_WX(pc),d0
        subi.w  #312,d0
        cmpi.w  #-136,d0
        bge.s   .cx0
        move.w  #-136,d0
.cx0:   cmpi.w  #456,d0
        ble.s   .cx1
        move.w  #456,d0
.cx1:   move.w  d0,(SB2_CAM_X).l
        move.w  STE_CUR_WY(pc),d0
        subi.w  #184,d0
        bge.s   .cy0
        moveq   #0,d0
.cy0:   cmpi.w  #1120,d0
        ble.s   .cy1
        move.w  #1120,d0
.cy1:   move.w  d0,(SB2_CAM_Y).l

        ; 2. Translate SB2 team human joystick -> sb2_joy1 ($082024) + $04ae bit 0
        movea.l BKO_SB2_TEAM_HDR(pc),a2
        move.l  $12(a2),d0
        beq.s   .b_cpu
        bclr.b  #0,(SB2_MODE).l
        movea.l d0,a2
        moveq   #0,d1
        move.w  (a2),d0
        bmi.s   .b_fire
        andi.w  #7,d0
        lea     bko_dir_to_joy(pc),a0
        move.b  0(a0,d0.w),d1
.b_fire:tst.w   2(a2)
        bpl.s   .b_jwr
        ori.b   #$80,d1
.b_jwr: move.b  d1,(SB2_SIM_BASE+$24).l
        bra.s   .b_jok
.b_cpu: bset.b  #0,(SB2_MODE).l
.b_jok:
        bset.b  #1,(SB2_MODE).l          ; Red is ALWAYS mirrored from KO2 opponent!

        ; 3. Mirror KO2 opponent (GK + 8 nearest outfielders) -> SB2 Red 9
        bsr.w   bko_mirror_ko2_to_red

        ; Step post-steal re-pickup cooldown so Blue tacklee doesn't instantly re-grab
        tst.w   BKO_NO_PICKUP_TMR
        beq.s   .np_ok
        subq.w  #1,BKO_NO_PICKUP_TMR
        bne.s   .np_ok
        move.l  BKO_STOLEN_BLUE(pc),d0
        beq.s   .np_ok
        movea.l d0,a0
        bclr.b  #2,$22(a0)
        clr.l   BKO_STOLEN_BLUE
.np_ok:
        ; 4. Pre-tick Ball Sync
        tst.w   BKO_BALL_OWNER
        bne.w   .ball_sb2_held
        ; KO2 owns/loose ball -> push into SB2_BALL & record pre-tick snapshot
        move.w  -$16d4(a4),d0
        subi.w  #BKO_S_X0,d0
        move.w  d0,(SB2_BALL+$14).l
        move.w  d0,BKO_PRE_BX
        move.w  -$16d0(a4),d1
        subi.w  #120,d1
        move.w  d1,(SB2_BALL+$16).l
        move.w  d1,BKO_PRE_BY
        move.l  -$16c8(a4),d0           ; vx 16.16 -> 25 Hz SB2 px/tick
        asr.l   #8,d0
        asr.l   #7,d0                   ; /32768 (~2x per-tick px)
        move.w  d0,(SB2_BALL+$18).l
        move.w  d0,BKO_PRE_BVX
        move.l  -$16c4(a4),d1
        asr.l   #8,d1
        asr.l   #7,d1
        move.w  d1,(SB2_BALL+$1a).l
        move.w  d1,BKO_PRE_BVY
        move.w  -$16cc(a4),d2           ; height z_ko -> SB2 $20 (0..2 catchable, 4 high)
        cmpi.w  #26,d2
        blt.s   .bh_low
        move.w  #4,(SB2_BALL+$20).l
        bra.s   .bh_ok
.bh_low:lsr.w   #3,d2
        cmpi.w  #2,d2
        ble.s   .bh_wr
        moveq   #2,d2
.bh_wr: move.w  d2,(SB2_BALL+$20).l
.bh_ok: ; Keep electro-ball flag synced with live BKO_ELEC_TMR (don't wipe it)
        bclr.b  #7,(SB2_BALL+$22).l
        ; Sync KO2 Team A carrier ptr into SB2_CARR so SB2 AI aggressively hunts & tackles him!
        move.l  BKO_RED_CARR_PTR(pc),(SB2_CARR).l
        move.l  BKO_RED_CARR_PTR(pc),d0
        beq.s   .lt_loose
        move.l  d0,(SB2_LAST_THROW).l
        bra.s   .run_sb2
.lt_loose:
        movea.l BKO_KO2_TEAM_HDR(pc),a0
        cmpa.l  -$4f3e(a4),a0           ; KO2 opponent last touched the loose ball?
        bne.s   .run_sb2
        move.l  #SB2_RED0,(SB2_LAST_THROW).l
        bra.s   .run_sb2

.ball_sb2_held:
        ; SB2 Blue holds ball -> check if any KO2 Team A player is tackling within 14px!
        bsr.w   bko_check_ko2_steal

.run_sb2:
        ; 5. Execute REAL Speedball 2 68000 simulation tick!
        clr.w   BKO_CANCEL_MEDIC
        movem.l d0-d7/a0-a6,-(sp)
        jsr     (SB2_SIM_BASE+$00).l
        movem.l (sp)+,d0-d7/a0-a6
        lea     KO2_A4.l,a4
        addq.l  #1,BKO_DBG_TICKS

        ; Decrement 1-second SB2 floor-token effect timer ($2c4c) & expire via sb2_L00ffc0!
        tst.b   (SB2_STATE+$2c4c).l
        beq.s   .tok_clr
        addq.w  #1,BKO_TOK_SUB
        cmpi.w  #25,BKO_TOK_SUB
        blt.s   .tok_ok
        clr.w   BKO_TOK_SUB
        subq.b  #1,(SB2_STATE+$2c4c).l
        bne.s   .tok_ok
        movem.l d0-d7/a0-a6,-(sp)
        jsr     (SB2_SIM_BASE+$28).l    ; sb2_L00ffc0: expire Freeze/Zap/Shield token!
        movem.l (sp)+,d0-d7/a0-a6
        lea     KO2_A4.l,a4
        bra.s   .tok_ok
.tok_clr:
        clr.w   BKO_TOK_SUB
.tok_ok:

        ; Handle cancelled grass-injury medic pause OR stuck-medic failsafe!
        tst.w   BKO_CANCEL_MEDIC
        beq.s   .chk_fsafe
        clr.w   BKO_CANCEL_MEDIC
        bclr.b  #7,(SB2_MODE).l
        bclr.b  #3,(SB2_MODE).l
        bset.b  #7,(SB2_MEDIC1+$22).l
        bset.b  #7,(SB2_MEDIC2+$22).l
        clr.w   BKO_MEDIC_FSAFE
        bra.s   .post_hp
.chk_fsafe:
        btst.b  #7,(SB2_MODE).l
        beq.s   .clr_fsafe
        ; If both medics are hidden/done, resume play immediately!
        btst.b  #7,(SB2_MEDIC1+$22).l
        beq.s   .fsafe_tick
        btst.b  #7,(SB2_MEDIC2+$22).l
        bne.s   .fsafe_clr
.fsafe_tick:
        addq.w  #1,BKO_MEDIC_FSAFE
        cmpi.w  #45,BKO_MEDIC_FSAFE     ; max ~1.8s medic pause before auto-resume!
        blt.s   .post_hp
.fsafe_clr:
        bclr.b  #7,(SB2_MODE).l
        bclr.b  #3,(SB2_MODE).l
        bset.b  #7,(SB2_MEDIC1+$22).l
        bset.b  #7,(SB2_MEDIC2+$22).l
.clr_fsafe:
        clr.w   BKO_MEDIC_FSAFE

.post_hp:
        ; 6. Write persistent SB2 Red HP back -> BKO_KO2_HP[slot]
        lea     SB2_RED0.l,a0
        lea     BKO_RED_TO_KO2(pc),a1
        lea     BKO_KO2_HP(pc),a2
        moveq   #8,d7
.whp:   move.w  (a1)+,d0
        cmpi.w  #11,d0
        bcc.s   .whpn
        move.b  $45(a0),0(a2,d0.w)
.whpn:  lea     SB2_P_STRIDE(a0),a0
        dbra    d7,.whp

        ; 7. Post-tick Ball Ownership & Gimmick Impulse Write-Back
        move.l  (SB2_CARR).l,d0
        beq.w   .post_ball_loose
        cmpi.l  #SB2_BLUE0,d0
        bcs.w   .post_ball_red
        cmpi.l  #SB2_BLUE_END,d0
        bcc.w   .post_ball_red
        ; SB2 Blue holds ball!
        tst.w   BKO_BALL_OWNER
        bne.s   .pbb_held
        addq.l  #1,BKO_DBG_PICKUP_CNT
        clr.w   BKO_CARRY_AGE
        bra.s   .pbb_age_ok
.pbb_held:
        addq.w  #1,BKO_CARRY_AGE
.pbb_age_ok:
        addq.l  #1,BKO_DBG_CARRY_TICKS
        move.w  #1,BKO_BALL_OWNER
        move.l  d0,BKO_LAST_BLUE_CARR
        bsr.w   bko_record_blue_touch
        movea.l d0,a0
        move.w  $14(a0),d1
        addi.w  #BKO_S_X0,d1
        move.w  d1,-$16d4(a4)
        clr.w   -$16d2(a4)
        move.w  $16(a0),d1
        addi.w  #120,d1
        move.w  d1,-$16d0(a4)
        clr.w   -$16ce(a4)
        move.w  #10,-$16cc(a4)
        clr.w   -$16ca(a4)
        clr.l   -$16c8(a4)
        clr.l   -$16c4(a4)
        clr.l   -$16c0(a4)
        movea.l BKO_KO2_TEAM_HDR(pc),a2
        clr.l   4(a2)                   ; release KO2 opponent carrier!
        bra.w   .post_blue

.post_ball_red:
        ; Don't let SB2 hijack ball permanently for Red — KO2 owns Team A dribbling!
        clr.l   (SB2_CARR).l
        bra.w   .post_blue              ; skip gimmick jump check on KO2 dribble!
.post_ball_loose:
        tst.w   BKO_BALL_OWNER
        beq.w   .post_ball_gimmick
        ; Blue just THREW/RELEASED the ball -> inject SB2 velocity into KO2!
        addq.l  #1,BKO_DBG_THROW_CNT
        clr.w   BKO_BALL_OWNER
        clr.w   BKO_CARRY_AGE
        move.l  BKO_LAST_BLUE_CARR(pc),d0
        bsr.w   bko_record_blue_touch
        move.l  BKO_STOLEN_BLUE(pc),d1
        beq.s   .pbl_np_set
        movea.l d1,a0
        bclr.b  #2,$22(a0)
.pbl_np_set:
        tst.l   d0
        beq.s   .pbl_np_ok
        movea.l d0,a0
        bset.b  #2,$22(a0)              ; prevent thrower from re-catching his own shot!
        move.l  a0,BKO_STOLEN_BLUE
        move.w  #8,BKO_NO_PICKUP_TMR
.pbl_np_ok:
        move.w  (SB2_BALL+$14).l,d0
        addi.w  #BKO_S_X0,d0
        move.w  d0,-$16d4(a4)
        clr.w   -$16d2(a4)
        move.w  (SB2_BALL+$16).l,d0
        addi.w  #120,d0
        move.w  d0,-$16d0(a4)
        clr.w   -$16ce(a4)
        move.w  (SB2_BALL+$18).l,d0
        ext.l   d0
        asl.l   #8,d0
        asl.l   #7,d0
        move.l  d0,-$16c8(a4)
        move.w  (SB2_BALL+$1a).l,d0
        ext.l   d0
        asl.l   #8,d0
        asl.l   #7,d0
        move.l  d0,-$16c4(a4)
        cmpi.l  #(SB2_STATE+$50c6),(SB2_BALL+$0c).l
        beq.s   .pbl_lob
        move.w  #4,-$16cc(a4)
        clr.w   -$16ca(a4)
        move.l  #$00010000,-$16c0(a4)   ; crisp flat pass/shot (stays under 24px bar & catchable!)
        bra.w   .post_blue
.pbl_lob:
        move.w  #10,-$16cc(a4)
        clr.w   -$16ca(a4)
        move.l  #$00028000,-$16c0(a4)   ; authentic SB2 overhead lob!
        bra.w   .post_blue

.post_ball_gimmick:
        ; North Steel pinball-table impulses are now handled cleanly at 50 Hz in bko_ball_x_bounds!
        bra.w   .post_blue

.post_blue:
        ; 8. Mirror SB2 Blue 9 -> KO2 Team B slots 0..8 (and save prev/curr for 50 Hz interp!)
        bsr.w   bko_mirror_blue_to_ko2

        ; 9. Deferred Grass Foul execution (lenient KO2 Referee on Grass South only!)
        move.l  BKO_GRASS_FOUL_VICTIM(pc),d0
        beq.s   .post_spr
        clr.l   BKO_GRASS_FOUL_VICTIM
        move.w  BKO_GRASS_FOUL_KIND(pc),d2
        clr.w   BKO_GRASS_FOUL_KIND
        movea.l d0,a6
        movea.l BKO_GRASS_FOUL_OFFEND(pc),a5
        movea.l BKO_SB2_TEAM_HDR(pc),a0
        movea.l BKO_KO2_TEAM_HDR(pc),a1
        ; Roll lenient foul probability: 40% normal tackle, 75% KO-level tackle
        movem.l d2-d7/a0-a6,-(sp)
        jsr     -$7e54(a4)
        move.w  -$4cf6(a4),d0
        movem.l (sp)+,d2-d7/a0-a6
        andi.l  #$ffff,d0
        divu.w  #100,d0
        swap    d0
        moveq   #30,d1
        tst.w   d2
        beq.s   .gf_chk
        moveq   #65,d1
.gf_chk:cmp.w   d1,d0
        bge.s   .post_spr
        movem.l d0-d7/a0-a6,-(sp)
        jsr     $01ca9c.l               ; real KO2 foul handler (via bko_foul_filter -> $01caa2 if Y>=696!)
        movem.l (sp)+,d0-d7/a0-a6
        lea     KO2_A4.l,a4
        tst.w   -$4f32(a4)
        beq.s   .post_spr
        addq.l  #1,BKO_DBG_FOUL_CNT
        clr.w   BKO_BALL_OWNER
        clr.l   (SB2_CARR).l

.post_spr:
        bsr.w   bko_build_spr32_list
        bra.w   bko_sync_ovl16

; ---------------------------------------------------------------------------
; Odd VBL: Monotonic 50 Hz step (EVEN wrote MID, ODD writes CURR!) + carried ball
; ---------------------------------------------------------------------------
bko_odd_vbl_interp:
        lea     SB2_BLUE0.l,a0
        lea     BKO_CURR_BX(pc),a3
        lea     BKO_CURR_BY(pc),a5
        movea.l BKO_SB2_TEAM_HDR(pc),a6
        movea.l (a6),a6
        move.w  BKO_BALL_OWNER(pc),d4
        move.l  BKO_LAST_BLUE_CARR(pc),d5
        moveq   #8,d7
.ovi_lp:move.w  (a3)+,d0
        move.w  (a5)+,d1
        addi.w  #BKO_S_X0,d0
        addi.w  #120,d1
        move.w  d0,(a6)
        move.w  d1,$4(a6)
        tst.w   d4
        beq.s   .ovi_nb
        cmp.l   a0,d5
        bne.s   .ovi_nb
        move.w  d0,-$16d4(a4)
        move.w  d1,-$16d0(a4)
        move.w  #10,-$16cc(a4)
        clr.w   -$16ca(a4)
        clr.l   -$16c8(a4)
        clr.l   -$16c4(a4)
        clr.l   -$16c0(a4)
        movea.l BKO_KO2_TEAM_HDR(pc),a1
        clr.l   4(a1)
.ovi_nb:lea     $186(a6),a6
        lea     SB2_P_STRIDE(a0),a0
        dbra    d7,.ovi_lp
        bsr.w   bko_build_spr32_list
        bra.w   bko_sync_ovl16

; ---------------------------------------------------------------------------
; bko_mirror_ko2_to_red: Mirror KO2 Team A GK + 8 nearest outfielders -> SB2 Red
; ---------------------------------------------------------------------------
bko_mirror_ko2_to_red:
        clr.l   BKO_RED_CARR_PTR
        ; Find KO2 opponent ball carrier slot index (0..10, or -1 if none)
        movea.l BKO_KO2_TEAM_HDR(pc),a5
        moveq   #-1,d5
        move.l  4(a5),d0
        beq.s   .mkr_nocarr
        sub.l   (a5),d0
        bmi.s   .mkr_nocarr
        divu.w  #$186,d0
        cmpi.w  #11,d0
        bcc.s   .mkr_nocarr
        move.w  d0,d5                   ; d5 = carrier slot (0..10)
.mkr_nocarr:
        ; Red[0] = KO2 opponent slot 0 (GK)
        lea     BKO_RED_TO_KO2(pc),a3
        clr.w   (a3)
        moveq   #1,d4
        ; Guarantee active outfield carrier is placed in Red[1] so SB2 ALWAYS sees him!
        cmpi.w  #1,d5
        blt.s   .mkr_scan
        move.w  d5,d0
        mulu.w  #$186,d0
        movea.l (a5),a0
        adda.l  d0,a0
        tst.w   $c(a0)
        beq.s   .mkr_scan
        move.w  d5,2(a3)                ; Red[1] = KO2 opponent ball carrier!
        moveq   #2,d4
.mkr_scan:
        moveq   #1,d3
        movea.l (a5),a0
        lea     $186(a0),a0
.mkr_pick:
        cmpi.w  #9,d4
        bcc.s   .mkr_go
        cmpi.w  #11,d3
        bcc.s   .mkr_fill
        cmp.w   d5,d3                   ; skip carrier (already placed in Red[1])
        beq.s   .mkr_p_nx
        tst.w   $c(a0)                  ; active on pitch?
        beq.s   .mkr_p_nx
        move.w  d4,d0
        add.w   d0,d0
        move.w  d3,0(a3,d0.w)
        addq.w  #1,d4
.mkr_p_nx:
        lea     $186(a0),a0
        addq.w  #1,d3
        bra.s   .mkr_pick
.mkr_fill:
        ; Fewer than 8 active outfielders (injuries/red cards/Practice!) -> mark 255
        add.w   d4,d4
        move.w  #255,0(a3,d4.w)
        lsr.w   #1,d4
        addq.w  #1,d4
        cmpi.w  #9,d4
        blt.s   .mkr_fill

.mkr_go:
        lea     SB2_RED0.l,a1
        lea     BKO_RED_TO_KO2(pc),a3
        lea     BKO_KO2_HP(pc),a2
        move.l  4(a5),d5
        movea.l (a5),a5
        moveq   #8,d7
.mkr_lp:move.w  (a3)+,d0
        cmpi.w  #11,d0
        bcc.w   .mkr_hide
        move.w  d0,d1
        mulu.w  #$186,d1
        lea     0(a5,d1.l),a0           ; KO2 Team A player struct
        tst.w   $c(a0)
        beq.w   .mkr_hide
        move.w  (a0),d2
        subi.w  #BKO_S_X0,d2
        move.w  d2,$14(a1)
        move.w  $4(a0),d2
        subi.w  #120,d2
        move.w  d2,$16(a1)
        move.b  $9(a0),d2
        andi.w  #7,d2
        move.b  d2,$1e(a1)              ; facing dir (0..7)
        clr.w   $18(a1)
        clr.w   $1a(a1)
        tst.w   $a(a0)                  ; KO2 player moving?
        beq.s   .mkr_vok
        lea     bko_red_vx(pc),a6
        move.b  0(a6,d2.w),d1
        ext.w   d1
        move.w  d1,$18(a1)
        lea     bko_red_vy(pc),a6
        move.b  0(a6,d2.w),d1
        ext.w   d1
        move.w  d1,$1a(a1)
.mkr_vok:
        move.b  0(a2,d0.w),$45(a1)      ; persistent HP
        bclr.b  #7,$22(a1)
        bset.b  #0,$22(a1)              ; suppress SB2 Red AI (KO2 owns Team A movement!)
        ; Sync prone/knockdown/immunity bit 4 from KO2 state ($0e/$1e) OR post-tackle cooldown
        lea     BKO_KO2_TACKLE_CD(pc),a6
        tst.b   0(a6,d0.w)
        bne.s   .mkr_kd
        cmpi.w  #$0e,$c(a0)
        beq.s   .mkr_kd
        cmpi.w  #$1e,$c(a0)
        beq.s   .mkr_kd
        bclr.b  #4,$22(a1)
        bra.s   .mkr_cp
.mkr_kd:bset.b  #4,$22(a1)
.mkr_cp:cmpa.l  d5,a0
        bne.s   .mkr_nx
        move.l  a1,BKO_RED_CARR_PTR
        bra.s   .mkr_nx
.mkr_hide:
        move.w  #-2000,$14(a1)
        move.w  #-2000,$16(a1)
        bset.b  #6,$22(a1)
        bset.b  #7,$22(a1)
.mkr_nx:lea     SB2_P_STRIDE(a1),a1
        dbra    d7,.mkr_lp
        rts

; ---------------------------------------------------------------------------
; bko_check_ko2_steal: Let KO2 Team A tacklers dislodge ball from SB2 Blue!
; ---------------------------------------------------------------------------
bko_check_ko2_steal:
        move.l  (SB2_CARR).l,d0
        beq.w   .cks_r
        cmpi.w  #4,BKO_CARRY_AGE        ; fresh pickup always gets >= 4 ticks
        blt.w   .cks_r
        movea.l d0,a0
        btst.b  #2,$22(a0)              ; NEVER interrupt a Blue player mid-throw windup!
        bne.w   .cks_r
        move.w  $14(a0),d2
        addi.w  #BKO_S_X0,d2
        move.w  $16(a0),d3
        addi.w  #120,d3
        movea.l BKO_KO2_TEAM_HDR(pc),a1
        movea.l (a1),a1
        lea     BKO_KO2_TACKLE_CD(pc),a2
        moveq   #10,d7
.cks_lp:tst.w   $c(a1)
        beq.w   .cks_nx
        tst.b   (a2)                    ; skip post-tackle cooldown immunity
        bne.w   .cks_nx
        cmpi.w  #$0e,$c(a1)             ; skip knocked-down / tumbling players
        beq.w   .cks_nx
        cmpi.w  #$1e,$c(a1)             ; skip recovering players on floor
        beq.w   .cks_nx
        move.w  (a1),d0
        sub.w   d2,d0
        bpl.s   .cks_x
        neg.w   d0
.cks_x: cmpi.w  #14,d0
        bgt.w   .cks_nx
        move.w  $4(a1),d1
        sub.w   d3,d1
        bpl.s   .cks_y
        neg.w   d1
.cks_y: cmpi.w  #14,d1
        bgt.w   .cks_nx
        ; Active KO2 slide-tackle ($c == $2c) within 14px wins immediately
        cmpi.w  #$2c,$c(a1)
        beq.s   .cks_hit
        ; Standing contest (<= 6px): never passively strip GK or fresh carries (< 18 ticks)
        cmpa.l  #SB2_BLUE0,a0
        beq.w   .cks_nx
        cmpi.w  #18,BKO_CARRY_AGE
        blt.w   .cks_nx
        cmpi.w  #6,d0
        bgt.w   .cks_nx
        cmpi.w  #6,d1
        bgt.w   .cks_nx
.cks_hit:
        clr.l   (SB2_CARR).l
        clr.w   BKO_BALL_OWNER
        clr.w   BKO_CARRY_AGE
        move.l  BKO_STOLEN_BLUE(pc),d0
        beq.s   .cks_sb_clr
        movea.l d0,a3
        bclr.b  #2,$22(a3)
.cks_sb_clr:
        bset.b  #2,$22(a0)              ; block instant re-pickup via sb2_L00d520!
        move.b  #8,$1f(a0)              ; brief 8-tick stagger
        move.l  a0,BKO_STOLEN_BLUE
        move.w  #12,BKO_NO_PICKUP_TMR   ; ~0.5s cooldown
        movea.l BKO_KO2_TEAM_HDR(pc),a3
        move.l  a1,4(a3)                ; KO2 opponent tackler wins possession cleanly!
        move.w  (a1),d2
        move.w  $4(a1),d3
        move.w  d2,-$16d4(a4)
        move.w  d3,-$16d0(a4)
        clr.w   -$16cc(a4)
        clr.w   -$16ca(a4)
        subi.w  #BKO_S_X0,d2
        subi.w  #120,d3
        move.w  d2,(SB2_BALL+$14).l
        move.w  d3,(SB2_BALL+$16).l
        clr.w   (SB2_BALL+$20).l
        rts
.cks_nx:addq.l  #1,a2
        lea     $186(a1),a1
        dbra    d7,.cks_lp
.cks_r: rts

; ---------------------------------------------------------------------------
; bko_mirror_blue_to_ko2: Mirror SB2 Blue 9 -> KO2 Team B slots 0..8 (+ radar!)
; ---------------------------------------------------------------------------
bko_mirror_blue_to_ko2:
        lea     SB2_BLUE0.l,a0
        movea.l BKO_SB2_TEAM_HDR(pc),a5
        clr.w   $3a(a5)
        movea.l (a5),a5
        lea     BKO_PREV_BX(pc),a1
        lea     BKO_PREV_BY(pc),a2
        lea     BKO_CURR_BX(pc),a3
        lea     BKO_CURR_BY(pc),a6
        move.l  #$7fffffff,-$130c(a4)
        move.l  #$7fffffff,-$1308(a4)
        clr.l   -$ebe(a4)
        moveq   #8,d7
.mbk_lp:move.w  (a3),d2                 ; old curr X
        move.w  (a6),d3                 ; old curr Y
        move.w  $14(a0),d0              ; new curr X
        move.w  $16(a0),d1              ; new curr Y
        ; Teleport guard (>32px jump on kickoff/warp): snap prev = curr!
        move.w  d0,d4
        sub.w   d2,d4
        bpl.s   .mbk_gx
        neg.w   d4
.mbk_gx:cmpi.w  #32,d4
        bgt.s   .mbk_sn
        move.w  d1,d4
        sub.w   d3,d4
        bpl.s   .mbk_gy
        neg.w   d4
.mbk_gy:cmpi.w  #32,d4
        ble.s   .mbk_sv
.mbk_sn:move.w  d0,d2
        move.w  d1,d3
.mbk_sv:move.w  d2,(a1)+                ; store prev X
        move.w  d3,(a2)+                ; store prev Y
        move.w  d0,(a3)+                ; store new curr X
        move.w  d1,(a6)+                ; store new curr Y
        ; EVEN VBL draws midpoint (prev + curr)/2; ODD VBL writes curr -> monotonic 50 Hz!
        add.w   d2,d0
        asr.w   #1,d0
        add.w   d3,d1
        asr.w   #1,d1
        addi.w  #BKO_S_X0,d0
        addi.w  #120,d1
        move.w  d0,(a5)
        clr.w   $2(a5)
        move.w  d1,$4(a5)
        clr.w   $6(a5)
        ; Keep carried ball locked pixel-for-pixel with interpolated Blue carrier!
        tst.w   BKO_BALL_OWNER
        beq.s   .mbk_f
        cmpa.l  BKO_LAST_BLUE_CARR(pc),a0
        bne.s   .mbk_f
        move.w  d0,-$16d4(a4)
        move.w  d1,-$16d0(a4)
.mbk_f: moveq   #0,d2
        move.b  $1e(a0),d2
        andi.w  #7,d2
        move.w  d2,$8(a5)
        cmpi.w  #2,$a0(a5)              ; sent off by KO2 Referee (red card)?
        bne.s   .mbk_nc
        cmpi.w  #8,d7                   ; protect Blue GK (slot 0) from empty-goal send-off!
        bne.s   .mbk_rc
        move.w  #1,$a0(a5)
        bra.s   .mbk_nc
.mbk_rc:bset.b  #7,$22(a0)              ; keep red-carded cyborg off the pitch!
        clr.w   $c(a5)
        bra.s   .mbk_rad
.mbk_nc:move.w  #1,$c(a5)
        btst.b  #7,$22(a0)
        beq.s   .mbk_rad
        clr.w   $c(a5)
.mbk_rad:
        ; Update KO2 Team B radar dot coords ($20/$22) via KO2 helper $01fcbe!
        movem.l d0-d7/a0-a6,-(sp)
        move.w  -$ecc(a4),d6
        jsr     $01fcbe.l
        movem.l (sp)+,d0-d7/a0-a6
        lea     SB2_P_STRIDE(a0),a0
        lea     $186(a5),a5
        dbra    d7,.mbk_lp
        ; Park unused Team B slots 9 & 10 inactive so KO2 never tackles ghosts
        clr.w   $c(a5)
        clr.w   ($186+$c)(a5)
        ; Sync KO2 SB2-team carrier ptr so KO2 AI marks/tackles the real SB2 carrier!
        movea.l BKO_SB2_TEAM_HDR(pc),a0
        clr.l   4(a0)
        tst.w   BKO_BALL_OWNER
        beq.s   .mbk_r
        move.l  BKO_LAST_BLUE_CARR(pc),d0
        cmpi.l  #SB2_BLUE0,d0
        bcs.s   .mbk_r
        cmpi.l  #SB2_BLUE_END,d0
        bcc.s   .mbk_r
        subi.l  #SB2_BLUE0,d0
        divu.w  #SB2_P_STRIDE,d0
        cmpi.w  #9,d0
        bcc.s   .mbk_r
        mulu.w  #$186,d0
        movea.l (a0),a1
        adda.l  d0,a1
        move.l  a1,4(a0)
.mbk_r: ; Telemetry: count 25 Hz ticks with >=1 Blue cyborg deep in Kick Off Grass half (y_sb>=610)
        lea     SB2_BLUE0.l,a0
        moveq   #8,d7
.mbk_gr:cmpi.w  #610,$16(a0)
        bge.s   .mbk_gr_hit
        lea     SB2_P_STRIDE(a0),a0
        dbra    d7,.mbk_gr
        rts
.mbk_gr_hit:
        addq.l  #1,BKO_DBG_GRASS_TICKS
        rts

; ---------------------------------------------------------------------------
; bko_build_spr32_list: Populate & Y-sort BKO_SPR32_LIST (max 16 entries)
;   [slot.w, map_x_tl.w, map_y_tl.w, flags.w]
; ---------------------------------------------------------------------------
bko_build_spr32_list:
        lea     BKO_SPR32_LIST.l,a2
        moveq   #0,d6
        ; 1. North Bounce Dome ($470a) — sprite 135 (dark) / 136 (lit)
        btst.b  #7,(SB2_DOME_N+$22).l
        bne.s   .bs_med1
        move.w  (SB2_DOME_N+$20).l,d0
        cmpi.w  #147,d0
        bcs.s   .bs_dok
        move.w  #135,d0
.bs_dok:move.w  d0,(a2)+
        move.w  (SB2_DOME_N+$14).l,d1
        addi.w  #296,d1
        move.w  d1,(a2)+
        move.w  (SB2_DOME_N+$16).l,d1
        addi.w  #168,d1
        move.w  d1,(a2)+
        clr.w   (a2)+
        addq.w  #1,d6
.bs_med1:
        ; 2. Medic Stretcher Bots ($4fb6, $4fde)
        lea     SB2_MEDIC1.l,a0
        bsr.w   .bs_add_ent
        lea     SB2_MEDIC2.l,a0
        bsr.w   .bs_add_ent
        ; 3. All 9 SB2 Blue cyborgs (viewport-culled, flags=0 -> palette index 13!)
        lea     SB2_BLUE0.l,a0
        movea.l BKO_SB2_TEAM_HDR(pc),a1
        movea.l (a1),a1
        moveq   #0,d3                   ; remap flag = 0 (index 13)
        bsr.w   .bs_add_team
        ; 4. In Mode 3 (SB2 vs SB2), also add all 9 SB2 Red cyborgs (flags=1 -> palette index 12!)
        cmpi.w  #3,BKO_MATCH_MODE
        bne.s   .bs_sort
        lea     SB2_RED0.l,a0
        movea.l -$4fbc(a4),a1
        moveq   #1,d3                   ; remap flag = 1 (index 13 -> 12!)
        bsr.w   .bs_add_team
        bra.s   .bs_sort

.bs_add_team:
        moveq   #8,d7
.bs_blp:btst.b  #7,$22(a0)
        bne.s   .bs_bnx
        cmpi.w  #16,d6
        bcc.s   .bs_at_r
        move.w  (a1),d1                 ; KO2 world_x (interpolated!)
        addi.w  #160,d1                 ; map_x top-left = world_x + 176 - 16
        move.w  $4(a1),d2               ; KO2 world_y (interpolated!)
        addi.w  #48,d2                  ; map_y top-left = world_y + 64 - 16
        ; Viewport cull (320x200 camera + 32px margin) so Mode 3's 18+ sprites fit in 16 slots!
        move.w  d1,d4
        sub.w   STE_CUR_WX(pc),d4
        cmpi.w  #-32,d4
        ble.s   .bs_bnx
        cmpi.w  #320,d4
        bge.s   .bs_bnx
        move.w  d2,d4
        sub.w   STE_CUR_WY(pc),d4
        cmpi.w  #-32,d4
        ble.s   .bs_bnx
        cmpi.w  #PITCH_VIS_H,d4
        bge.s   .bs_bnx
        move.w  $20(a0),d0
        cmpi.w  #147,d0
        bcs.s   .bs_bok
        moveq   #0,d0
.bs_bok:move.w  d0,(a2)+
        move.w  d1,(a2)+
        move.w  d2,(a2)+
        move.w  d3,(a2)+                ; 0 = pal13, 1 = pal12 (13->12 remap!)
        addq.w  #1,d6
.bs_bnx:lea     SB2_P_STRIDE(a0),a0
        lea     $186(a1),a1
        dbra    d7,.bs_blp
.bs_at_r:
        rts

.bs_sort:
        move.w  d6,BKO_SPR32_CNT
        ; Simple insertion sort by map_y (offset +4) for crisp painter's order!
        cmpi.w  #2,d6
        blt.s   .bs_r
        lea     BKO_SPR32_LIST.l,a0
        moveq   #1,d1
.bs_si: cmp.w   d6,d1
        bcc.s   .bs_r
        move.w  d1,d2
.bs_sj: tst.w   d2
        ble.s   .bs_snx
        move.w  d2,d3
        lsl.w   #3,d3
        move.w  4-8(a0,d3.w),d4         ; prev.y
        move.w  4(a0,d3.w),d5           ; curr.y
        cmp.w   d5,d4
        ble.s   .bs_snx
        move.l  -8(a0,d3.w),d4
        move.l  4-8(a0,d3.w),d5
        move.l  0(a0,d3.w),-8(a0,d3.w)
        move.l  4(a0,d3.w),4-8(a0,d3.w)
        move.l  d4,0(a0,d3.w)
        move.l  d5,4(a0,d3.w)
        subq.w  #1,d2
        bra.s   .bs_sj
.bs_snx:addq.w  #1,d1
        bra.s   .bs_si
.bs_r:  rts

.bs_add_ent:
        btst.b  #7,$22(a0)
        bne.s   .bae_r
        cmpi.w  #16,d6
        bcc.s   .bae_r
        move.w  $20(a0),d0
        cmpi.w  #147,d0
        bcs.s   .bae_ok
        move.w  #120,d0
.bae_ok:move.w  d0,(a2)+
        move.w  $14(a0),d1
        addi.w  #296,d1
        move.w  d1,(a2)+
        move.w  $16(a0),d1
        addi.w  #168,d1
        move.w  d1,(a2)+
        clr.w   (a2)+
        addq.w  #1,d6
.bae_r: rts

bko_record_blue_touch:
        movem.l d0/a0-a1/a5,-(sp)
        cmpi.l  #SB2_BLUE0,d0
        bcs.s   .rbt_r
        cmpi.l  #SB2_BLUE_END,d0
        bcc.s   .rbt_r
        subi.l  #SB2_BLUE0,d0
        divu.w  #SB2_P_STRIDE,d0
        cmpi.w  #9,d0
        bcc.s   .rbt_r
        mulu.w  #$186,d0
        movea.l BKO_SB2_TEAM_HDR(pc),a0
        movea.l (a0),a5
        adda.l  d0,a5
        move.l  a5,-$4ef4(a4)
        movea.l BKO_KO2_TEAM_HDR(pc),a1 ; opponent / restart-awarded team
        jsr     $01e6e6.l
.rbt_r: movem.l (sp)+,d0/a0-a1/a5
        rts

; Dead-ball helper: render Blue cyborgs standing at KO2's set-piece positions
; and keep odd-VBL interpolation buffers synchronized so open play never snaps back!
bko_sync_deadball_spr32:
        movem.l d0-d2/a0-a3/a5-a6,-(sp)
        lea     SB2_BLUE0.l,a0
        movea.l BKO_SB2_TEAM_HDR(pc),a1
        movea.l (a1),a1
        lea     BKO_PREV_BX(pc),a2
        lea     BKO_PREV_BY(pc),a3
        lea     BKO_CURR_BX(pc),a5
        lea     BKO_CURR_BY(pc),a6
        moveq   #8,d0
.sdb:   move.w  (a1),d1
        subi.w  #BKO_S_X0,d1
        move.w  d1,$14(a0)
        move.w  d1,(a2)+
        move.w  d1,(a5)+
        move.w  $4(a1),d1
        subi.w  #120,d1
        move.w  d1,$16(a0)
        move.w  d1,(a3)+
        move.w  d1,(a6)+
        ; Pick standing frame (0..7) or animated 4-frame SB2 run cycle (16 + dir*4 + phase) when moving!
        move.w  $8(a1),d1
        andi.w  #7,d1
        move.b  d1,$1e(a0)
        tst.w   $a(a1)                  ; KO2 player speed > 0 (walkout / jogging to position)?
        beq.s   .sdb_st
        lsl.w   #2,d1                   ; dir * 4
        addi.w  #16,d1                  ; SB2 run cycle base: 16..47
        move.w  BKO_OVL_TICK(pc),d2
        add.w   d0,d2                   ; per-player stride phase offset
        add.w   d0,d2
        lsr.w   #2,d2                   ; ~12.5 Hz stride animation
        andi.w  #3,d2
        add.w   d2,d1
.sdb_st:
        move.w  d1,$20(a0)
        lea     SB2_P_STRIDE(a0),a0
        lea     $186(a1),a1
        dbra    d0,.sdb
        movem.l (sp)+,d0-d2/a0-a3/a5-a6
        rts

; ---------------------------------------------------------------------------
; Side-aware SB2 formation & attack direction tables
; Each 14B entry: home_x.w, home_y.w, zx0.w, zx1.w, zy0.w, zy1.w, atk.w
; ---------------------------------------------------------------------------
bko_sb2_defend_north:
        ; Used when KO2 -$4fbc+$8(a4) == 0 (defend North Y=152, attack South Y=1392 -> atk=4)
        dc.w    320,  48, 220, 420,  36,  180, 4 ; [0] GK
        dc.w    230, 220,  64, 360,  80,  540, 4 ; [1] L Def
        dc.w    410, 220, 280, 576,  80,  540, 4 ; [2] R Def
        dc.w    160, 540,  32, 280, 340,  940, 4 ; [3] L Mid ($34=640)
        dc.w    480, 540, 360, 608, 340,  940, 4 ; [4] R Mid ($34=640)
        dc.w    320, 520, 180, 460, 340,  940, 4 ; [5] C Mid ($34=640)
        dc.w    120, 860, -96, 280, 640, 1220, 4 ; [6] L Fwd ($34=930)
        dc.w    520, 860, 360, 736, 640, 1220, 4 ; [7] R Fwd ($34=930)
        dc.w    320, 920, 180, 460, 640, 1220, 4 ; [8] C Fwd ($34=930)

bko_sb2_defend_south:
        ; Used when KO2 -$4fbc+$8(a4) != 0 (defend South Y=1392, attack North Y=152 -> atk=0)
        dc.w    320,1244, 220, 420,1080, 1252, 0 ; [0] GK (zy1<=1260 clamp so GK settles cleanly!)
        dc.w    230,1050, -80, 360, 760, 1220, 0 ; [1] L Def
        dc.w    410,1050, 280, 720, 760, 1220, 0 ; [2] R Def
        dc.w    160, 740, -80, 280, 450, 1000, 0 ; [3] L Mid
        dc.w    480, 740, 360, 720, 450, 1000, 0 ; [4] R Mid
        dc.w    320, 760, 180, 460, 450, 1000, 0 ; [5] C Mid
        dc.w    160, 380,  48, 280,  64,  620, 0 ; [6] L Fwd ($34=342)
        dc.w    480, 380, 360, 592,  64,  620, 0 ; [7] R Fwd ($34=342)
        dc.w    320, 340, 180, 460,  64,  620, 0 ; [8] C Fwd ($34=342)

; Input: d0.w = KO2 -$4fbc+$8(a4) (0 = defend North, !=0 = defend South)
bko_apply_sb2_side:
        movem.l d0-d7/a0-a6,-(sp)
        move.w  d0,-(sp)
        jsr     (SB2_SIM_BASE+$28).l    ; sb2_L00ffc0: expire any active floor token across halftime!
        clr.w   (SB2_STATE+$2c4c).l
        clr.l   (SB2_STATE+$2c4e).l
        clr.w   BKO_TOK_SUB
        move.w  (sp)+,d0
        tst.w   d0
        beq.s   .ass_n
        lea     bko_sb2_defend_south(pc),a0
        move.w  #1,BKO_SB2_HALF
        bra.s   .ass_go
.ass_n: lea     bko_sb2_defend_north(pc),a0
        clr.w   BKO_SB2_HALF
.ass_go:lea     SB2_BLUE0.l,a1
        moveq   #8,d1
.ass_lp:move.w  (a0)+,$2e(a1)           ; home_x
        move.w  (a0)+,$30(a1)           ; home_y
        move.w  (a0)+,d0                ; zx0
        move.w  d0,$36(a1)
        move.w  (a0)+,d2                ; zx1
        move.w  d2,$38(a1)
        add.w   d2,d0
        asr.w   #1,d0
        move.w  d0,$32(a1)              ; zone mid X!
        move.w  (a0)+,d0                ; zy0
        move.w  d0,$3a(a1)
        move.w  (a0)+,d2                ; zy1
        move.w  d2,$3c(a1)
        add.w   d2,d0
        asr.w   #1,d0
        move.w  d0,$34(a1)              ; zone mid Y!
        move.w  (a0)+,d0
        move.b  d0,$46(a1)              ; atk dir (0=North, 4=South)
        andi.b  #$c8,$22(a1)            ; clear transient action bits (keep team/vis/offscreen)
        clr.l   $18(a1)                 ; clear vel
        clr.b   $1f(a1)                 ; clear stagger timer
        move.l  (SB2_SIM_BASE+$2c).l,$8(a1) ; reset handler -> sb2_L00f344
        lea     SB2_P_STRIDE(a1),a1
        dbra    d1,.ass_lp
        eori.b  #4,d0                   ; Red attacks opposite end from Blue!
        ; In Mode 3 (SB2 vs SB2), populate full symmetric zones/homes/handlers for Red too!
        cmpi.w  #3,BKO_MATCH_MODE
        beq.s   .ass_r_full
        lea     SB2_RED0.l,a1
        moveq   #8,d1
.ass_rlp:
        move.b  d0,$46(a1)
        lea     SB2_P_STRIDE(a1),a1
        dbra    d1,.ass_rlp
        movem.l (sp)+,d0-d7/a0-a6
        rts
.ass_r_full:
        tst.b   d0
        beq.s   .ass_rn
        lea     bko_sb2_defend_north(pc),a0
        bra.s   .ass_rgo
.ass_rn:lea     bko_sb2_defend_south(pc),a0
.ass_rgo:
        lea     SB2_RED0.l,a1
        moveq   #8,d1
.ass_rfl:
        move.w  (a0)+,$2e(a1)
        move.w  (a0)+,$30(a1)
        move.w  (a0)+,d0
        move.w  d0,$36(a1)
        move.w  (a0)+,d2
        move.w  d2,$38(a1)
        add.w   d2,d0
        asr.w   #1,d0
        move.w  d0,$32(a1)
        move.w  (a0)+,d0
        move.w  d0,$3a(a1)
        move.w  (a0)+,d2
        move.w  d2,$3c(a1)
        add.w   d2,d0
        asr.w   #1,d0
        move.w  d0,$34(a1)
        move.w  (a0)+,d0
        move.b  d0,$46(a1)
        andi.b  #$c8,$22(a1)
        bclr.b  #0,$22(a1)              ; enable native Red AI in Mode 3!
        clr.l   $18(a1)
        clr.b   $1f(a1)
        move.l  (SB2_SIM_BASE+$2c).l,$8(a1)
        lea     SB2_P_STRIDE(a1),a1
        dbra    d1,.ass_rfl
        movem.l (sp)+,d0-d7/a0-a6
        rts

bko_build_spr32_deadball:
        movem.l d0-d7/a0-a2,-(sp)
        bsr.w   bko_build_spr32_list
        movem.l (sp)+,d0-d7/a0-a2
        rts

; ---------------------------------------------------------------------------
; bko_sync_ovl16: Push active North-half SB2 16x16 floor tokens into STE_SPR_LIST
; ---------------------------------------------------------------------------
bko_sync_ovl16:
        lea     SB2_ITEMS.l,a5
        lea     BKO_OVL_HANDLES(pc),a6
        moveq   #6,d7
.so_lp: btst.b  #7,$22(a5)
        bne.s   .so_off
        move.w  $16(a5),d1
        cmpi.w  #(BKO_HALF_Y-120),d1    ; North Steel Half only!
        bge.s   .so_off
        move.w  $20(a5),d0
        cmpi.w  #90,d0
        bcc.s   .so_off
        move.w  $14(a5),d2
        addi.w  #BKO_S_X0+176-8,d2      ; map_x
        addi.w  #120+64-8,d1            ; map_y
        lsl.w   #8,d0
        ext.l   d0
        lea     BKO_SPR16_BASE.l,a1
        adda.l  d0,a1
        bsr.s   bko_upsert_ovl16
        bra.s   .so_nx
.so_off:movea.l a6,a3
        bsr.w   ste_erase_spr
.so_nx: lea     $28(a5),a5
        addq.l  #4,a6
        dbra    d7,.so_lp
        rts

bko_upsert_ovl16:
        ; a6 = &handle, a1 = BKO_SPR16 slot ptr, d2 = map_x, d1 = map_y
        movem.l d0/d3/a0/a3,-(sp)
        movea.l a6,a3
        lea     STE_SPR_LIST.l,a0
        move.w  STE_SPR_CNT(pc),d3
        move.l  (a3),d0
        subq.w  #1,d0
        cmp.w   d3,d0
        bcc.s   .uo_add
        lsl.w   #4,d0
        adda.w  d0,a0
        cmpa.l  (a0),a3
        beq.s   .uo_upd
        lea     STE_SPR_LIST.l,a0
.uo_add:cmpi.w  #32,d3
        bcc.s   .uo_r
        moveq   #0,d0
        move.w  d3,d0
        addq.w  #1,d0
        ori.l   #$00070000,d0
        move.l  d0,(a3)
        move.w  d3,d0
        lsl.w   #4,d0
        adda.w  d0,a0
        move.l  a3,(a0)
        addq.w  #1,d3
        move.w  d3,STE_SPR_CNT
.uo_upd:move.l  a1,4(a0)
        move.w  d2,8(a0)
        move.w  d1,10(a0)
.uo_r:  movem.l (sp)+,d0/d3/a0/a3
        rts

; ---------------------------------------------------------------------------
; 50 Hz Pinball-Table Helpers (shared by Kick Off 2 Team A & Speedball 2 Team B)
; ---------------------------------------------------------------------------
bko_hud_flash:
        ; a3 = null-terminated uppercase ASCII string, a4 = KO2_A4
        move.l  a3,-$11d8(a4)
        move.w  #65,-$11d4(a4)
        clr.w   STE_HUD_TICK
        move.l  #-1,STE_HUD_HASH
        rts

bko_pinball_is_blue:
        ; Returns d7.w = 1 if SB2_BLUE side last touched, 0 if SB2_RED side last touched.
        ; Modes 0/1: Team B = Blue, Team A = Red. Modes 2/3: Team A = Blue, Team B = Red.
        cmpi.w  #2,BKO_MATCH_MODE
        bge.s   .pib_flip
        lea     -$4fbc(a4),a0
        cmpa.l  -$4f3e(a4),a0
        beq.s   .pib_b
.pib_r: moveq   #0,d7
        move.l  #SB2_RED0,(SB2_LAST_THROW).l
        rts
.pib_flip:
        lea     -$5012(a4),a0
        cmpa.l  -$4f3e(a4),a0
        bne.s   .pib_r
.pib_b: moveq   #1,d7
        move.l  #SB2_BLUE0,(SB2_LAST_THROW).l
        rts

bko_pinball_award:
        ; d1.w = base points, d7.w = 0 (Red) or 1 (Blue)
        movem.l d0-d7/a0-a6,-(sp)
        lea     SB2_SCORE_R.l,a0
        tst.w   d7
        beq.s   .pa_go
        lea     SB2_SCORE_B.l,a0
.pa_go: bsr.w   bko_cb_award_pts
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; Lawless Steel North / Refereed Grass South Ball Physics ($0163b8, $0163ea)
; Includes full 50 Hz North Steel Pinball-Table Elements for BOTH teams!
; ---------------------------------------------------------------------------
bko_ball_x_bounds:
        movem.l d2-d7/a0-a3/a5-a6,-(sp)
        ; Step 50 Hz pinball cooldown timers
        tst.w   BKO_WARP_CD
        beq.s   .cd_w
        subq.w  #1,BKO_WARP_CD
.cd_w:  tst.w   BKO_DOME_CD
        beq.s   .cd_d
        subq.w  #1,BKO_DOME_CD
.cd_d:  tst.w   BKO_MULT_CD
        beq.s   .cd_m
        subq.w  #1,BKO_MULT_CD
.cd_m:  tst.w   BKO_ELEC_CD
        beq.s   .cd_e
        subq.w  #1,BKO_ELEC_CD
.cd_e:  tst.w   BKO_STAR_CD
        beq.s   .cd_s
        subq.w  #1,BKO_STAR_CD
.cd_s:  tst.w   BKO_ELEC_TMR
        beq.s   .cd_et
        subq.w  #1,BKO_ELEC_TMR
        bne.s   .cd_et
        bclr.b  #3,(SB2_BALL+$22).l
        clr.b   (SB2_STATE+$00b0).l
.cd_et:
        move.w  -$16d4(a4),d2           ; ball_x
        move.w  -$16d0(a4),d3           ; ball_y
        cmpi.w  #BKO_HALF_Y,d3
        bge.w   .bbx_south

        ; === NORTH STEEL HALF: 50 Hz PINBALL GIMMICKS (open play & loose/KO2 ball only!) ===
        tst.w   -$f82(a4)
        bne.w   .bbx_walls_only
        tst.w   BKO_BALL_OWNER
        bne.w   .bbx_walls_only
        cmpi.w  #26,-$16cc(a4)          ; ball height z_ko < 26 (reachable by dome/wall gimmicks)
        bge.w   .bbx_walls_only

        ; A. Center Bounce Dome at KO2 (456, 440) = SB2 (320, 320)
        tst.w   BKO_DOME_CD
        bne.w   .bbx_walls_chk
        move.w  d2,d4
        subi.w  #BKO_CX,d4              ; dx
        move.w  d4,d6
        bpl.s   .dm_ax
        neg.w   d6
.dm_ax: cmpi.w  #18,d6
        bgt.w   .bbx_walls_chk
        move.w  d3,d5
        subi.w  #440,d5                 ; dy
        move.w  d5,d7
        bpl.s   .dm_ay
        neg.w   d7
.dm_ay: cmpi.w  #18,d7
        bgt.w   .bbx_walls_chk
        add.w   d6,d7
        cmpi.w  #24,d7
        bgt.w   .bbx_walls_chk
        ; HIT BOUNCE DOME!
        clr.l   -$5012+4(a4)            ; dislodge KO2 carrier
        move.w  #10,BKO_DOME_CD
        clr.w   (SB2_DOME_N+$1c).l
        move.w  #136,(SB2_DOME_N+$20).l ; light up dome!
        ; Compute radial outward exit (push outside radius 20)
        tst.w   d4
        bne.s   .dm_px
        tst.w   d5
        bne.s   .dm_px
        ; Dead-center hit: reverse incoming velocity
        neg.l   d0
        neg.l   d1
        tst.l   d0
        bne.s   .dm_dy_c
        tst.l   d1
        bne.s   .dm_dy_c
        move.l  #$00040000,d1
.dm_dy_c:
        tst.l   d1
        bpl.s   .dm_dc_s
        move.w  #418,-$16d0(a4)
        bra.s   .dm_fx
.dm_dc_s:
        move.w  #462,-$16d0(a4)
        bra.s   .dm_fx
.dm_px: tst.w   d4
        beq.s   .dm_sx0
        bmi.s   .dm_sxl
        move.l  #$00040000,d0
        addi.w  #8,d2
        bra.s   .dm_sy
.dm_sxl:move.l  #-$00040000,d0
        subi.w  #8,d2
        bra.s   .dm_sy
.dm_sx0:clr.l   d0
.dm_sy: tst.w   d5
        beq.s   .dm_sy0
        bmi.s   .dm_syl
        move.l  #$00040000,d1
        addi.w  #8,d3
        bra.s   .dm_sv
.dm_syl:move.l  #-$00040000,d1
        subi.w  #8,d3
        bra.s   .dm_sv
.dm_sy0:clr.l   d1
.dm_sv: ; Clamp pushed pos safely outside dome box (min 20px from center)
        move.w  d2,-$16d4(a4)
        move.w  d3,-$16d0(a4)
        cmpi.w  #(BKO_CX-20),d2
        blt.s   .dm_fx
        cmpi.w  #(BKO_CX+20),d2
        bgt.s   .dm_fx
        cmpi.w  #(440-20),d3
        blt.s   .dm_fx
        cmpi.w  #(440+20),d3
        bgt.s   .dm_fx
        tst.w   d5
        bmi.s   .dm_pn
        move.w  #462,-$16d0(a4)
        bra.s   .dm_fx
.dm_pn: move.w  #418,-$16d0(a4)
.dm_fx: bsr.w   bko_pinball_is_blue     ; d7 = 0 (Red/KO2) or 1 (Blue/SB2)
        moveq   #2,d1
        bsr.w   bko_pinball_award
        lea     str_bko_dome(pc),a3
        bsr.w   bko_hud_flash
        movem.l d0-d1,-(sp)
        moveq   #$1c,d0
        moveq   #5,d1
        bsr.w   bko_ym_play
        movem.l (sp)+,d0-d1
        addq.l  #1,BKO_DBG_DOME_CNT
        addq.l  #1,BKO_DBG_GIMMICK_CNT
        bra.w   .bbx_clr_tb

.bbx_walls_chk:
        moveq   #1,d6                   ; d6=1 => pinball wall triggers active!
        bra.s   .bbx_wtst
.bbx_walls_only:
        moveq   #0,d6                   ; d6=0 => plain steel wall bounce only
.bbx_wtst:
        ; === NORTH STEEL HALF: LAWLESS RICOCHET WALLS (flush with 32px chrome walls!) ===
        cmpi.w  #(BKO_S_X0+28),d2
        blt.s   .bbx_lwall
        cmpi.w  #(BKO_S_X1-28),d2
        bgt.s   .bbx_rwall
        bra.w   .bbx_clr_tb
.bbx_lwall:
        moveq   #0,d4                   ; d4 = 0 (left wall)
        move.w  #(BKO_S_X0+30),d5       ; default rebound X
        bra.s   .bbx_whit
.bbx_rwall:
        moveq   #1,d4                   ; d4 = 1 (right wall)
        move.w  #(BKO_S_X1-30),d5       ; default rebound X
.bbx_whit:
        tst.w   d6
        beq.w   .bbx_do_wall

        ; y_sb = ball_y - 120 (check Warp -> 5-Star Bank -> Multiplier Ramp -> Electro-Bumper)
        move.w  d3,d6
        subi.w  #120,d6                 ; d6 = y_sb

        ; 1. Warp Portal (row 8: drawn y_sb 280..311, trigger 278..320)
        cmpi.w  #278,d6
        blt.w   .w_not_warp
        cmpi.w  #320,d6
        bgt.w   .w_not_warp
        tst.w   BKO_WARP_CD
        bne.w   .bbx_do_wall
        clr.l   -$5012+4(a4)            ; dislodge KO2 carrier
        move.w  #15,BKO_WARP_CD
        tst.w   d4
        bne.s   .warp_fr
        ; Left portal -> exit right portal (738) heading West (d0 < 0)!
        move.w  #(BKO_S_X1-38),-$16d4(a4)
        tst.l   d0
        bpl.s   .warp_lneg
        neg.l   d0
.warp_lneg:
        neg.l   d0
        cmpi.l  #-$00048000,d0
        ble.s   .warp_sfx
        move.l  #-$00048000,d0
        bra.s   .warp_sfx
.warp_fr:
        ; Right portal -> exit left portal (174) heading East (d0 > 0)!
        move.w  #(BKO_S_X0+38),-$16d4(a4)
        tst.l   d0
        bpl.s   .warp_rpos
        neg.l   d0
.warp_rpos:
        cmpi.l  #$00048000,d0
        bge.s   .warp_sfx
        move.l  #$00048000,d0
.warp_sfx:
        bsr.w   bko_pinball_is_blue
        lea     str_bko_warp(pc),a3
        bsr.w   bko_hud_flash
        movem.l d0-d1,-(sp)
        moveq   #$0e,d0
        moveq   #7,d1
        bsr.w   bko_ym_play
        movem.l (sp)+,d0-d1
        addq.l  #1,BKO_DBG_WARP_CNT
        addq.l  #1,BKO_DBG_GIMMICK_CNT
        bra.w   .bbx_clr_tb

.w_not_warp:
        ; 2. 5-Star Bank (rows 3..7: drawn y_sb 120..279, trigger 120..277)
        cmpi.w  #120,d6
        blt.w   .w_not_star
        cmpi.w  #277,d6
        bgt.w   .w_not_star
        tst.w   BKO_STAR_CD
        bne.w   .bbx_do_wall
        subi.w  #120,d6
        lsr.w   #5,d6                   ; star_idx = 0..4
        cmpi.w  #4,d6
        ble.s   .st_idx
        moveq   #4,d6
.st_idx:clr.l   -$5012+4(a4)            ; dislodge KO2 carrier on star bounce
        bsr.w   bko_pinball_is_blue     ; d7 = 0 (Red/KO2) or 1 (Blue/SB2)
        lea     SB2_STARS_R.l,a0
        tst.w   d7
        beq.s   .st_ptr
        lea     SB2_STARS_B.l,a0
.st_ptr:move.b  (a0),d2
        btst    d6,d2
        bne.w   .bbx_do_wall            ; star already lit!
        bset    d6,d2
        move.b  d2,(a0)
        move.w  #8,BKO_STAR_CD
        addq.l  #1,BKO_DBG_STAR_CNT
        addq.l  #1,BKO_DBG_GIMMICK_CNT
        andi.b  #$1f,d2
        cmpi.b  #$1f,d2
        bne.s   .st_one
        clr.b   (a0)                    ; all 5 stars lit -> reset & +10 bonus!
        moveq   #10,d1
        bsr.w   bko_pinball_award
        lea     str_bko_5star(pc),a3
        bsr.w   bko_hud_flash
        lea     bko_scr_gong(pc),a2
        moveq   #22,d0
        bsr.w   bko_play_dma_voice
        bra.s   .st_sfx
.st_one:moveq   #2,d1
        bsr.w   bko_pinball_award
        lea     str_bko_star(pc),a3
        bsr.w   bko_hud_flash
.st_sfx:movem.l d0-d1,-(sp)
        moveq   #9,d0
        moveq   #8,d1
        bsr.w   bko_ym_play
        movem.l (sp)+,d0-d1
        bra.w   .bbx_do_wall

.w_not_star:
        ; 3. Multiplier Ramp (rows 10..11: drawn y_sb 344..407, trigger 340..412)
        cmpi.w  #340,d6
        blt.w   .w_not_mult
        cmpi.w  #412,d6
        bgt.w   .w_not_mult
        tst.w   BKO_MULT_CD
        bne.w   .bbx_do_wall
        clr.l   -$5012+4(a4)            ; dislodge KO2 carrier
        move.w  #25,BKO_MULT_CD
        bsr.w   bko_pinball_is_blue     ; d7 = 0 (Red/KO2) or 1 (Blue/SB2)
        lea     SB2_MULT_R.l,a0         ; own mult
        lea     SB2_MULT_B.l,a1         ; opp mult
        tst.w   d7
        beq.s   .mr_go
        exg     a0,a1
.mr_go: tst.b   (a1)
        beq.s   .mr_inc
        subq.b  #1,(a1)                 ; cancel 1 step of opponent multiplier!
        lea     str_bko_mrst(pc),a3
        bsr.w   bko_hud_flash
        bra.s   .mr_sfx
.mr_inc:cmpi.b  #2,(a0)
        bge.s   .mr_sfx
        addq.b  #1,(a0)
        cmpi.b  #1,(a0)
        bne.s   .mr_20
        lea     str_bko_m15(pc),a3
        bsr.w   bko_hud_flash
        bra.s   .mr_sfx
.mr_20: lea     str_bko_m20(pc),a3
        bsr.w   bko_hud_flash
        lea     bko_scr_gong(pc),a2
        moveq   #22,d0
        bsr.w   bko_play_dma_voice
.mr_sfx:movem.l d0-d1,-(sp)
        moveq   #$17,d0
        moveq   #8,d1
        bsr.w   bko_ym_play
        movem.l (sp)+,d0-d1
        addq.l  #1,BKO_DBG_MULT_CNT
        addq.l  #1,BKO_DBG_GIMMICK_CNT
        ; Crisp angled ramp exit (boosted inward velocity!)
        move.w  d5,-$16d4(a4)
        neg.l   d0
        tst.w   d4
        bne.s   .mr_rw
        cmpi.l  #$00038000,d0
        bge.s   .mr_vy
        move.l  #$00038000,d0
        bra.s   .mr_vy
.mr_rw: cmpi.l  #-$00038000,d0
        ble.s   .mr_vy
        move.l  #-$00038000,d0
.mr_vy: tst.l   d1
        bmi.s   .mr_vn
        add.l   #$00018000,d1
        bra.w   .bbx_clr_tb
.mr_vn: sub.l   #$00018000,d1
        bra.w   .bbx_clr_tb

.w_not_mult:
        ; 4. Electro-Bumper (rows 12..13: drawn y_sb 408..471, trigger 413..476)
        cmpi.w  #413,d6
        blt.w   .bbx_do_wall
        cmpi.w  #476,d6
        bgt.w   .bbx_do_wall
        tst.w   BKO_ELEC_CD
        bne.s   .bbx_do_wall
        clr.l   -$5012+4(a4)            ; dislodge KO2 carrier
        move.w  #12,BKO_ELEC_CD
        move.w  #150,BKO_ELEC_TMR       ; 3s electrified ball
        bsr.w   bko_pinball_is_blue     ; d7 = 0 (Red/KO2) or 1 (Blue/SB2)
        bset.b  #3,(SB2_BALL+$22).l
        lea     SB2_MULT_R.l,a0
        tst.w   d7
        beq.s   .el_zap
        lea     SB2_MULT_B.l,a0
.el_zap:move.b  (a0),d2
        addq.b  #1,d2                   ; 1..3 zaps!
        move.b  d2,(SB2_STATE+$00b0).l
        lea     str_bko_elec(pc),a3
        bsr.w   bko_hud_flash
        movem.l d0-d1,-(sp)
        moveq   #$12,d0
        moveq   #7,d1
        bsr.w   bko_ym_play
        movem.l (sp)+,d0-d1
        addq.l  #1,BKO_DBG_ELEC_CNT
        addq.l  #1,BKO_DBG_GIMMICK_CNT
        ; Fast electro rebound inward!
        move.w  d5,-$16d4(a4)
        tst.w   d4
        bne.s   .el_rw
        move.l  #$00050000,d0
        bra.w   .bbx_clr_tb
.el_rw: move.l  #-$00050000,d0
        bra.w   .bbx_clr_tb

.bbx_do_wall:
        move.w  d5,-$16d4(a4)
        clr.l   -$5012+4(a4)            ; prevent KO2 carrier sticking to steel wall
.bbx_bounce:
        neg.l   d0
        move.l  d0,d2
        asr.l   #3,d2
        sub.l   d2,d0                   ; slight steel damping (7/8)
        movem.l d0-d1,-(sp)
        moveq   #2,d0                   ; SB2 YM2149 steel wall clang!
        moveq   #5,d1
        bsr.w   bko_ym_play
        movem.l (sp)+,d0-d1
        addq.l  #1,BKO_DBG_WALL_CNT
.bbx_clr_tb:
        cmpi.w  #1,-$16ac(a4)
        bne.w   .bbx_done
        clr.w   -$16ac(a4)
        bra.w   .bbx_done

.bbx_south:
        ; Check step-in armored steel bulkheads at Y=696 when travelling North outside [136..776]!
        tst.l   d1
        bpl.s   .bbx_sk_ko2
        cmpi.w  #(BKO_HALF_Y+14),d3
        bgt.s   .bbx_sk_ko2
        cmpi.w  #(BKO_S_X0+10),d2
        blt.s   .bbx_bulk
        cmpi.w  #(BKO_S_X1-10),d2
        ble.s   .bbx_sk_ko2
.bbx_bulk:
        move.w  #(BKO_HALF_Y+18),-$16d0(a4) ; clear trigger line (714 > 710)
        clr.l   -$5012+4(a4)                ; dislodge KO2 winger from bulkhead corner
        neg.l   d1
        cmpi.l  #$00020000,d1               ; min +2.0 px/VBL South rebound
        bge.s   .bbx_byok
        move.l  #$00020000,d1
.bbx_byok:
        ; Angled deflection strongly inward toward open steel corridor (X=136..776)!
        cmpi.w  #BKO_CX,d2
        bge.s   .bbx_br
        cmpi.l  #$00040000,d0
        bge.s   .bbx_bsnd
        move.l  #$00040000,d0               ; +4.0 px/VBL East from left bulkhead
        bra.s   .bbx_bsnd
.bbx_br:
        cmpi.l  #-$00040000,d0
        ble.s   .bbx_bsnd
        move.l  #-$00040000,d0              ; -4.0 px/VBL West from right bulkhead
.bbx_bsnd:
        movem.l d0-d1,-(sp)
        moveq   #2,d0
        moveq   #5,d1
        bsr.w   bko_ym_play
        movem.l (sp)+,d0-d1
        addq.l  #1,BKO_DBG_WALL_CNT
.bbx_sk_ko2:
        ; Standard KO2 South grass touchlines [0..912)
        cmpi.w  #BKO_K_X1,d2
        bcc.s   .bbx_out_s
        bra.w   .bbx_clr_tb
.bbx_out_s:
        tst.w   -$16ac(a4)
        bne.s   .bbx_done
        move.w  #1,-$16ac(a4)
        move.w  d2,-$16b0(a4)
        move.w  d3,-$16ae(a4)
.bbx_done:
        movem.l (sp)+,d2-d7/a0-a3/a5-a6
        jmp     $0163e6.l

bko_ball_y_bounds:
        ; Displaced $0163ea..$0163f3: d0=vx, d1=vy, d2=vz
        move.w  -$16d0(a4),d3
        cmpi.w  #BKO_K_Y1,d3
        bge.w   .bby_south_out
        cmpi.w  #BKO_S_Y0,d3
        bge.w   .bby_in_play

        ; === NORTH STEEL GOAL LINE CROSSED (ball_y < 152)! ===
        cmpi.w  #BKO_S_GOAL_TOP-4,d3
        bgt.s   .bby_n_chk
        clr.l   d0
        clr.l   d1
        jmp     $0166d2.l
.bby_n_chk:
        cmpi.w  #3,-$16ac(a4)
        beq.w   .bby_n_net
        cmpi.w  #4,-$16ac(a4)
        beq.w   .bby_n_net

        move.w  -$16d4(a4),d4           ; ball_x
        move.w  -$16cc(a4),d5           ; ball_z
        cmpi.w  #BKO_S_GOAL_X0,d4
        blt.s   .bby_n_wall
        cmpi.w  #BKO_S_GOAL_X1,d4
        bgt.s   .bby_n_wall
        cmpi.w  #BKO_S_GOAL_BAR,d5
        bge.s   .bby_n_wall

        ; Inside 96px steel goal mouth -> GOAL!!
        move.w  #3,-$16ac(a4)
        tst.w   -$4f52(a4)
        beq.s   .bby_ng_snd
        eori.w  #7,-$16ac(a4)
.bby_ng_snd:
        clr.w   BKO_BALL_OWNER
        clr.l   (SB2_CARR).l
        movem.l d0-d1,-(sp)
        moveq   #1,d0                   ; SB2 goal siren!
        moveq   #9,d1
        bsr.w   bko_ym_play
        movem.l (sp)+,d0-d1
        jmp     $0166d2.l

.bby_n_wall:
        ; Lawless steel rear wall! Ricochet with YM clang, NO corner or goal kick!
        move.w  #BKO_S_Y0+4,-$16d0(a4)
        neg.l   d1
        move.l  d1,d3
        asr.l   #3,d3
        sub.l   d3,d1
        movem.l d0-d1,-(sp)
        moveq   #2,d0
        moveq   #5,d1
        bsr.w   bko_ym_play
        movem.l (sp)+,d0-d1
        addq.l  #1,BKO_DBG_WALL_CNT
        jmp     $0166d2.l

.bby_n_net:
        cmpi.w  #BKO_S_GOAL_TOP+4,d3
        bgt.s   .bby_nn_x
        asr.l   #1,d0
        clr.l   d1
        move.w  #BKO_S_GOAL_TOP+4,-$16d0(a4)
.bby_nn_x:
        move.w  -$16d4(a4),d4
        cmpi.w  #BKO_S_GOAL_X0+2,d4
        blt.s   .bby_nn_st
        cmpi.w  #BKO_S_GOAL_X1-2,d4
        ble.s   .bby_nn_ok
.bby_nn_st:
        clr.l   d0
.bby_nn_ok:
        jmp     $0166d2.l

.bby_in_play:
        jmp     $01664a.l
.bby_south_out:
        jmp     $016404.l

; ---------------------------------------------------------------------------
; North-Half Set-Piece, AI, GK & Halftime End-Swap Hooks
; ---------------------------------------------------------------------------
bko_corner_vs_gk:
        tst.w   $8(a0)
        beq.s   .cvg_a0
        cmpi.w  #BKO_HALF_Y,-$16ae(a4)
        blt.s   .cvg_cor
        bra.s   .cvg_gk
.cvg_a0:cmpi.w  #BKO_HALF_Y,-$16ae(a4)
        bge.s   .cvg_cor
.cvg_gk:jmp     $01cf98.l
.cvg_cor:
        jmp     $01cf8a.l

bko_corner_ball_x:
        cmpi.w  #BKO_HALF_Y,-$16ae(a4)
        blt.s   .cbx_n
        cmpi.w  #BKO_CX,-$16b0(a4)
        bge.s   .cbx_sr
        move.w  #8,-$16d4(a4)
        jmp     $01d65a.l
.cbx_sr:move.w  #904,-$16d4(a4)
        jmp     $01d65a.l
.cbx_n: cmpi.w  #BKO_CX,-$16b0(a4)
        bge.s   .cbx_nr
        move.w  #(BKO_S_X0+8),-$16d4(a4)
        jmp     $01d65a.l
.cbx_nr:move.w  #(BKO_S_X1-8),-$16d4(a4)
        jmp     $01d65a.l

bko_corner_ball_y:
        cmpi.w  #BKO_HALF_Y,-$16ae(a4)
        bge.s   .cby_s
        jmp     $01d660.l
.cby_s: jmp     $01d668.l

bko_pen_box_check:
        move.w  -$4f2e(a4),d0
        cmpi.w  #BKO_HALF_Y,d0
        bge.s   .pbc_s
        cmpi.w  #BKO_S_PEN_Y1,d0
        bgt.s   .pbc_no
        move.w  -$4f30(a4),d0
        cmpi.w  #BKO_S_PEN_X0,d0
        blt.s   .pbc_no
        cmpi.w  #BKO_S_PEN_X1,d0
        bgt.s   .pbc_no
        jmp     $01df06.l
.pbc_s: cmpi.w  #$498,d0
        blt.s   .pbc_no
        move.w  -$4f30(a4),d0
        cmpi.w  #$c0,d0
        blt.s   .pbc_no
        cmpi.w  #$2d0,d0
        bgt.s   .pbc_no
        jmp     $01df06.l
.pbc_no:jmp     $01df26.l

bko_fk_dist_north:
        move.w  #BKO_S_Y0,d2
        tst.w   $8(a2)
        bne.s   .fdn_sub
        move.w  #BKO_K_Y1,d2
.fdn_sub:
        sub.w   -$4f2e(a4),d2
        jmp     $01df40.l

bko_fk_wall_north:
        move.w  #BKO_S_Y0,d3
        cmpi.w  #BKO_HALF_Y,-$4f2e(a4)
        jmp     $01e0d0.l

bko_ai_target_north:
        bne.s   .atn_n
        jmp     $017608.l
.atn_n: move.w  #BKO_CX,d0
        move.w  #BKO_S_Y0,d1
        jmp     $017610.l

bko_ai_shoot_north:
        move.w  #BKO_S_Y0,d2
        tst.w   $8(a0)
        bne.s   .asn_go
        move.w  #BKO_K_Y1,d2
.asn_go:jmp     $017eca.l

bko_gk_north_y1:
        tst.w   $8(a0)
        bne.s   .gky1_go
        move.w  #BKO_S_Y0+6,d2
.gky1_go:
        move.w  d2,d0
        jsr     $01e87c.l
        jmp     $01eb66.l

bko_gk_north_y2:
        tst.w   $8(a0)
        bne.s   .gky2_go
        move.w  #BKO_S_Y0+6,d1
.gky2_go:
        jsr     $018304.l
        jmp     $01ebb2.l

bko_gk_save_north:
        tst.w   $8(a0)
        bne.s   .gksn_go
        move.w  #BKO_S_Y0,d0
.gksn_go:
        jsr     $01e87c.l
        jmp     $01ebd0.l

bko_gk_box_north_y:
        cmpi.w  #BKO_S_Y0,-$16d0(a4)
        blt.s   .gbn_out
        jmp     $01ecc8.l
.gbn_out:
        jmp     $01eb78.l

bko_gk_gkick_run:
        move.w  #BKO_S_Y0+12,d1
        tst.w   $8(a0)
        beq.s   .gkr_go
        move.w  #$564,d1
.gkr_go:jmp     $01edce.l

bko_gk_gkick_ball:
        move.w  #BKO_S_Y0+36,d1
        tst.w   $8(a0)
        beq.s   .gkb_go
        move.w  #$52e,d1
.gkb_go:jmp     $01edfa.l

bko_walkout_pos:
        move.w  #4,$c(a5)
        ; Strictly enforce 9-player walkout for Speedball 2 teams (slots 9 & 10 stay inactive!)
        cmpi.w  #2,d7                   ; dbra counts 10..0 -> d7<=1 means slots 9 or 10!
        bge.s   .wop_go
        lea     -$5012(a4),a0
        cmpa.l  a0,a1
        bne.s   .wop_tb
        movea.l -$16fa(a4),a0
        bra.s   .wop_chk
.wop_tb:movea.l -$16f6(a4),a0
.wop_chk:
        cmpa.l  #0,a0
        beq.s   .wop_go
        cmpi.b  #$ff,$16(a0)
        bne.s   .wop_go
        clr.w   $c(a5)                  ; hide SB2 slots 9 & 10 during walkout!
.wop_go:move.w  (a3)+,d1
        addi.w  #152,d1                 ; center walkout inside 640px steel deck!
        move.w  (a3)+,d2
        jmp     $01f756.l

bko_tactic_postload:
        tst.w   $8(a1)
        beq.s   .tp_comp
        bsr.w   bko_flip_raw_zones
.tp_comp:
        bsr.w   bko_compress_north_zones
        rts

bko_halftime_flip:
        ; Flip KO2 zones using exact Brutal Kick Off North aspect ratios
        movem.l d0-d7/a0-a6,-(sp)
        move.w  #1,BKO_GETREADY_PEND
        lea     bko_scr_gong(pc),a2
        moveq   #22,d0
        bsr.w   bko_play_dma_voice
        movea.l (a1),a5
        moveq   #10,d7
.hf_ep: moveq   #0,d6
.hf_ez: move.w  $48(a5,d6.w),d0
        cmpi.w  #BKO_HALF_Y,d0
        bge.s   .hf_enx
        subi.w  #BKO_S_Y0,d0
        bge.s   .hf_ey0
        moveq   #0,d0
.hf_ey0:mulu.w  #327,d0                 ; 696/544 ≈ 327/256
        lsr.l   #8,d0
        cmpi.w  #BKO_HALF_Y,d0
        ble.s   .hf_ey1
        move.w  #BKO_HALF_Y,d0
.hf_ey1:move.w  d0,$48(a5,d6.w)
        move.w  $46(a5,d6.w),d1
        subi.w  #176,d1
        bge.s   .hf_ex0
        moveq   #0,d1
.hf_ex0:mulu.w  #417,d1                 ; 912/560 ≈ 417/256
        lsr.l   #8,d1
        cmpi.w  #BKO_K_X1,d1
        ble.s   .hf_ex1
        move.w  #BKO_K_X1,d1
.hf_ex1:move.w  d1,$46(a5,d6.w)
.hf_enx:addq.w  #4,d6
        cmpi.w  #$50,d6
        bne.s   .hf_ez
        lea     $186(a5),a5
        dbra    d7,.hf_ep

        movem.l (sp)+,d0-d7/a0-a6
        bsr.s   bko_flip_raw_zones
        bsr.s   bko_compress_north_zones
        rts

bko_flip_raw_zones:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l (a1),a5
        moveq   #10,d7
.frz_p: moveq   #0,d6
.frz_z: move.w  #BKO_K_Y1,d0
        sub.w   $48(a5,d6.w),d0
        move.w  d0,$48(a5,d6.w)
        cmpi.w  #$40,d6
        bge.s   .frz_nx
        move.w  #BKO_K_X1,d1
        sub.w   $46(a5,d6.w),d1
        move.w  d1,$46(a5,d6.w)
.frz_nx:addq.w  #4,d6
        cmpi.w  #$50,d6
        bne.s   .frz_z
        lea     $186(a5),a5
        dbra    d7,.frz_p
        movem.l (sp)+,d0-d7/a0-a6
        rts

bko_compress_north_zones:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l (a1),a5
        moveq   #10,d7
.cnz_p: moveq   #0,d6
.cnz_z: move.w  $48(a5,d6.w),d0
        cmpi.w  #BKO_HALF_Y,d0
        bge.s   .cnz_south
        tst.w   d0
        bge.s   .cnz_y0
        moveq   #0,d0
.cnz_y0:mulu.w  #200,d0                 ; 544/696 ≈ 200/256
        lsr.l   #8,d0
        addi.w  #BKO_S_Y0,d0
        move.w  d0,$48(a5,d6.w)
        move.w  $46(a5,d6.w),d1
        tst.w   d1
        bge.s   .cnz_x0
        moveq   #0,d1
        bra.s   .cnz_xm
.cnz_x0:cmpi.w  #BKO_K_X1,d1
        ble.s   .cnz_xm
        move.w  #BKO_K_X1,d1
.cnz_xm:mulu.w  #157,d1                 ; 560/912 ≈ 157/256 -> X in [176..735] inside chrome walls!
        lsr.l   #8,d1
        addi.w  #176,d1
        move.w  d1,$46(a5,d6.w)
        bra.s   .cnz_nx
.cnz_south:
        ; Taper South Grass wing zones near halfway (696..880) into [180..732] steel corridor!
        cmpi.w  #(BKO_HALF_Y+184),d0
        bge.s   .cnz_nx
        cmpi.w  #$40,d6
        bge.s   .cnz_nx
        move.w  $46(a5,d6.w),d1
        cmpi.w  #180,d1
        bge.s   .cnz_sxh
        move.w  #180,$46(a5,d6.w)
        bra.s   .cnz_nx
.cnz_sxh:
        cmpi.w  #732,d1
        ble.s   .cnz_nx
        move.w  #732,$46(a5,d6.w)
.cnz_nx:addq.w  #4,d6
        cmpi.w  #$50,d6
        bne.s   .cnz_z
        lea     $186(a5),a5
        dbra    d7,.cnz_p
        movem.l (sp)+,d0-d7/a0-a6
        rts

bko_human_clamp:
        move.w  $4(a5),d0
        cmpi.w  #(BKO_S_Y0-8),d0
        bge.s   .hc_ylo
        move.w  #(BKO_S_Y0-8),$4(a5)
        move.w  #(BKO_S_Y0-8),d0
        bra.s   .hc_x
.hc_ylo:cmpi.w  #$598,d0
        ble.s   .hc_x
        move.w  #$598,$4(a5)
        move.w  #$598,d0
.hc_x:  cmpi.w  #BKO_HALF_Y,d0
        bge.s   .hc_xs
        cmpi.w  #(BKO_S_X0-4),(a5)
        bge.s   .hc_xnr
        move.w  #(BKO_S_X0-4),(a5)
        rts
.hc_xnr:cmpi.w  #(BKO_S_X1+4),(a5)
        ble.s   .hc_ret
        move.w  #(BKO_S_X1+4),(a5)
        rts
.hc_xs: cmpi.w  #-40,(a5)
        bge.s   .hc_xsr
        move.w  #-40,(a5)
        rts
.hc_xsr:cmpi.w  #$3b8,(a5)
        ble.s   .hc_ret
        move.w  #$3b8,(a5)
.hc_ret:rts

; ===========================================================================
; Brutal Kick Off Meta-Game Overhaul
;   - Single Game: BRIGHTON & HOVE (KO2) vs BRUTAL DELUXE (SB2)
;   - League / Cup / Int. Friendly (8 teams):
;       0: BRIGHTON       (KO2, Blue/White stripes)
;       1: ENGLAND        (KO2, int1.sqd)
;       2: ITALY          (KO2, copied from slot 4 int5.sqd)
;       3: GERMANY        (KO2, int4.sqd)
;       4: BRUTAL DELUXE  (SB2, Electric Blue $0147)
;       5: REVOLVER       (SB2, Cyan-Teal $0075)
;       6: STEEL FURY     (SB2, Crimson $0711)
;       7: SUPER NASHWAN  (SB2, Imperial Gold $0750)
;   - Authentic Speedball 2 & Brighton player names via $014b80 hook
;   - Practice team selector (Kick Off 2 vs Speedball 2)
;   - Mode 0 (KO2vKO2) & Mode 3 (SB2vSB2) runtime helpers
; ===========================================================================

bko_sb2_pal_tbl:
        dc.w    $0147                   ; 0: BRUTAL DELUXE (electric blue)
        dc.w    $0075                   ; 1: REVOLVER (cyan-teal)
        dc.w    $0711                   ; 2: STEEL FURY (crimson red)
        dc.w    $0750                   ; 3: SUPER NASHWAN (imperial gold)

str_bko_bri_full:       dc.b    "BRIGHTON & HOVE",0
str_bko_bri_short:      dc.b    "BRIGHTON",0
str_bko_bd:             dc.b    "BRUTAL DELUXE",0
str_bko_rev:            dc.b    "REVOLVER",0
str_bko_sf:             dc.b    "STEEL FURY",0
str_bko_sn:             dc.b    "SUPER NASHWAN",0
str_prac_ko2:           dc.b    "KICK OFF 2",0
str_prac_sb2:           dc.b    "SPEEDBALL 2",0
                        even

; Authentic Speedball 2 player name indices (extracted from work/sb2_live_ram.bin)
bko_roster_bd:  dc.b    0,1,2,3,4,5,6,7,8,9,10,9,11,0
bko_roster_rev: dc.b    12,13,14,15,16,17,18,19,20,21,22,21,23,0
bko_roster_sf:  dc.b    29,27,26,28,25,24,23,22,21,16,15,19,14,0
bko_roster_sn:  dc.b    16,26,22,21,15,18,27,29,14,23,24,19,13,0
                even

bko_sb2_names:
        dc.l    sbn_0,sbn_1,sbn_2,sbn_3,sbn_4,sbn_5,sbn_6,sbn_7,sbn_8,sbn_9
        dc.l    sbn_10,sbn_11,sbn_12,sbn_13,sbn_14,sbn_15,sbn_16,sbn_17,sbn_18,sbn_19
        dc.l    sbn_20,sbn_21,sbn_22,sbn_23,sbn_24,sbn_25,sbn_26,sbn_27,sbn_28,sbn_29
sbn_0:  dc.b    "BARRY",0
sbn_1:  dc.b    "COLIN",0
sbn_2:  dc.b    "JUSTIN",0
sbn_3:  dc.b    "NIGEL",0
sbn_4:  dc.b    "DARREN",0
sbn_5:  dc.b    "GRAHAM",0
sbn_6:  dc.b    "ARNOLD",0
sbn_7:  dc.b    "ROBIN",0
sbn_8:  dc.b    "TREVOR",0
sbn_9:  dc.b    "STUART",0
sbn_10: dc.b    "GORDON",0
sbn_11: dc.b    "KEVIN",0
sbn_12: dc.b    "JAMS",0
sbn_13: dc.b    "NORMAN",0
sbn_14: dc.b    "CAZA",0
sbn_15: dc.b    "WEISS",0
sbn_16: dc.b    "GARRIK",0
sbn_17: dc.b    "ROSCOPP",0
sbn_18: dc.b    "MONTEZ",0
sbn_19: dc.b    "SHORN",0
sbn_20: dc.b    "QUISS",0
sbn_21: dc.b    "QUAID",0
sbn_22: dc.b    "ROCCO",0
sbn_23: dc.b    "LUTHOR",0
sbn_24: dc.b    "JENSON",0
sbn_25: dc.b    "COOPER",0
sbn_26: dc.b    "STAVIA",0
sbn_27: dc.b    "MIDIA",0
sbn_28: dc.b    "SELINE",0
sbn_29: dc.b    "BODINI",0
        even

bko_ko2_names:
        dc.l    skn_0,skn_1,skn_2,skn_3,skn_4,skn_5,skn_6,skn_7,skn_8,skn_9
        dc.l    skn_10,skn_11,skn_12
skn_0:  dc.b    "P.Keeley",0
skn_1:  dc.b    "G.Chivers",0
skn_2:  dc.b    "I.Chapman",0
skn_3:  dc.b    "S.Gatting",0
skn_4:  dc.b    "N.Bissett",0
skn_5:  dc.b    "M.Barham",0
skn_6:  dc.b    "R.Wilkins",0
skn_7:  dc.b    "J.Byrne",0
skn_8:  dc.b    "G.Nelson",0
skn_9:  dc.b    "K.Bremner",0
skn_10: dc.b    "M.Small",0
skn_11: dc.b    "R.Codner",0
skn_12: dc.b    "D.Dublin",0
        even

; ---------------------------------------------------------------------------
; bko_on_match_start ($0160c8): Reset active engine state on every match entry
; ---------------------------------------------------------------------------
bko_on_match_start:
        clr.w   BKO_SB2_ACTIVE
        clr.w   BKO_GETREADY_PEND
        clr.l   BKO_HUD_SB2_SIG
        clr.l   BKO_SUPPRESS_A
        clr.l   BKO_SUPPRESS_B
        clr.w   BKO_MATCH_MODE
        move.w  #-1,BKO_SB2_SIDE
        movem.l d2-d7/a0-a6,-(sp)
        move.l  a0,-$16fa(a4)
        jmp     $0160d0.l

; ---------------------------------------------------------------------------
; bko_get_player_name ($014b80): Custom Speedball 2 ($FF) & Brighton ($FE) names
; ---------------------------------------------------------------------------
bko_get_player_name:
        movem.l d0-d7/a0-a2,-(sp)
        move.b  (a5),d1
        cmpi.b  #$ff,d1
        beq.s   .gpn_sb2
        cmpi.b  #$fe,d1
        beq.s   .gpn_ko2
        move.l  (a5),d0
        jmp     $014b86.l
.gpn_sb2:
        moveq   #0,d0
        move.b  3(a5),d0
        cmpi.w  #30,d0
        bcs.s   .gpn_s_ok
        moveq   #0,d0
.gpn_s_ok:
        lsl.w   #2,d0
        lea     bko_sb2_names(pc),a0
        movea.l 0(a0,d0.w),a0
        bra.s   .gpn_cp
.gpn_ko2:
        moveq   #0,d0
        move.b  3(a5),d0
        cmpi.w  #13,d0
        bcs.s   .gpn_k_ok
        moveq   #0,d0
.gpn_k_ok:
        lsl.w   #2,d0
        lea     bko_ko2_names(pc),a0
        movea.l 0(a0,d0.w),a0
.gpn_cp:lea     -$32b4(a4),a3
        movea.l a3,a1
.gpn_cl:move.b  (a0)+,(a1)+
        bne.s   .gpn_cl
        movem.l (sp)+,d0-d7/a0-a2
        rts

; ---------------------------------------------------------------------------
; bko_init_all_teams ($010114): Single Game + 4 KO2 / 4 SB2 League & Cup roster
; ---------------------------------------------------------------------------
bko_init_all_teams:
        jsr     $010a2e.l               ; original KO2 loader for 8 teams at -$4450(a4)
        movem.l d0-d7/a0-a6,-(sp)

        ; 1. Single Game defaults: Team A = BRIGHTON & HOVE, Team B = BRUTAL DELUXE
        lea     -$4c94(a4),a0
        lea     str_bko_bri_full(pc),a1
        bsr.w   bko_apply_ko2_brighton

        lea     -$4876(a4),a0
        lea     str_bko_bd(pc),a1
        lea     bko_roster_bd(pc),a2
        moveq   #0,d0                   ; team_id = 0 (Electric Blue $0147)
        moveq   #0,d1                   ; solid armored kit
        moveq   #1,d2                   ; bright blue
        moveq   #4,d3                   ; white trim
        bsr.w   bko_apply_sb2_team

        ; 2. League / Cup / Int. Friendly 8-team array at -$4450(a4), stride $41e
        movea.l -$4450(a4),a6
        cmpa.l  #0,a6
        beq.w   .iat_done

        ; Copy Slot 0 (ENGLAND) -> Slot 1 BEFORE overwriting Slot 0 with BRIGHTON!
        movea.l a6,a0
        lea     (1*$41e)(a6),a1
        move.w  #($41e/2-1),d0
.iat_en:move.w  (a0)+,(a1)+
        dbra    d0,.iat_en

        ; Copy Slot 4 (ITALY) -> Slot 2 BEFORE overwriting Slot 4! (Slot 3=GERMANY kept!)
        lea     (4*$41e)(a6),a0
        lea     (2*$41e)(a6),a1
        move.w  #($41e/2-1),d0
.iat_it:move.w  (a0)+,(a1)+
        dbra    d0,.iat_it

        ; Slot 0: BRIGHTON (KO2, Blue & White stripes)
        movea.l a6,a0
        lea     str_bko_bri_short(pc),a1
        bsr.w   bko_apply_ko2_brighton

        ; Slot 4: BRUTAL DELUXE (SB2 id=0, Electric Blue)
        lea     (4*$41e)(a6),a0
        lea     str_bko_bd(pc),a1
        lea     bko_roster_bd(pc),a2
        moveq   #0,d0
        moveq   #0,d1
        moveq   #1,d2
        moveq   #4,d3
        bsr.w   bko_apply_sb2_team

        ; Slot 5: REVOLVER (SB2 id=1, Cyan-Teal)
        lea     (5*$41e)(a6),a0
        lea     str_bko_rev(pc),a1
        lea     bko_roster_rev(pc),a2
        moveq   #1,d0
        moveq   #0,d1
        moveq   #3,d2
        moveq   #4,d3
        bsr.w   bko_apply_sb2_team

        ; Slot 6: STEEL FURY (SB2 id=2, Crimson)
        lea     (6*$41e)(a6),a0
        lea     str_bko_sf(pc),a1
        lea     bko_roster_sf(pc),a2
        moveq   #2,d0
        moveq   #0,d1
        moveq   #10,d2
        moveq   #5,d3
        bsr.w   bko_apply_sb2_team

        ; Slot 7: SUPER NASHWAN (SB2 id=3, Imperial Gold)
        lea     (7*$41e)(a6),a0
        lea     str_bko_sn(pc),a1
        lea     bko_roster_sn(pc),a2
        moveq   #3,d0
        moveq   #0,d1
        moveq   #12,d2
        moveq   #7,d3
        bsr.w   bko_apply_sb2_team

.iat_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; bko_protect_options_team ($0105f0): Keep Brighton/Brutal Deluxe after Options reload
; ---------------------------------------------------------------------------
bko_protect_options_team:
        movea.l a2,a3
        move.w  d7,d0
        jsr     $014ebe.l
        jsr     -$7ff2(a4)
        movem.l d0-d3/a0-a2,-(sp)
        lea     -$4c94(a4),a0
        cmpa.l  a0,a2
        bne.s   .pot_b
        lea     str_bko_bri_full(pc),a1
        bsr.w   bko_apply_ko2_brighton
        bra.s   .pot_r
.pot_b: lea     -$4876(a4),a0
        cmpa.l  a0,a2
        bne.s   .pot_r
        lea     str_bko_bd(pc),a1
        lea     bko_roster_bd(pc),a2
        moveq   #0,d0
        moveq   #0,d1
        moveq   #1,d2
        moveq   #4,d3
        bsr.w   bko_apply_sb2_team
.pot_r: movem.l (sp)+,d0-d3/a0-a2
        jmp     $0105fc.l

; Helper: copy team name (a1 -> a0, 20B NUL-padded)
bko_copy_team_name:
        movem.l d0/a0-a1,-(sp)
        moveq   #19,d0
.ctn_z: clr.b   0(a0,d0.w)
        dbra    d0,.ctn_z
        moveq   #18,d0
.ctn_c: move.b  (a1)+,d1
        beq.s   .ctn_r
        move.b  d1,(a0)+
        dbra    d0,.ctn_c
.ctn_r: movem.l (sp)+,d0/a0-a1
        rts

; Helper: tag a $41e team struct as Brighton & Hove Albion ($FE name seeds + Blue/White kit)
bko_apply_ko2_brighton:
        movem.l d0-d3/a0-a3,-(sp)
        bsr.s   bko_copy_team_name
        move.w  #1,$418(a0)             ; vertical stripes
        move.w  #1,$41a(a0)             ; bright blue
        move.w  #4,$41c(a0)             ; white
        move.w  $14(a0),d2
        ble.s   .akb_r
        subq.w  #1,d2
        lea     $16(a0),a3
.akb_lp:moveq   #0,d0
        move.b  $15(a3),d0
        andi.w  #$0f,d0
        bsr.w   bko_shirt_to_idx        ; 1..11 -> 0..10, 12 -> 11, 14 -> 12
        ori.l   #$fe000000,d0
        move.l  d0,(a3)
        lea     $2a(a3),a3
        dbra    d2,.akb_lp
.akb_r: movem.l (sp)+,d0-d3/a0-a3
        rts

; Helper: tag a $41e team struct as Speedball 2 ($FF name seeds + team_id + armor stats)
bko_apply_sb2_team:
        movem.l d0-d5/a0-a3,-(sp)
        bsr.s   bko_copy_team_name
        move.w  d1,$418(a0)
        move.w  d2,$41a(a0)
        move.w  d3,$41c(a0)
        move.b  d0,d4                   ; save team_id (0..3)
        move.w  $14(a0),d5
        ble.s   .ast_r
        subq.w  #1,d5
        lea     $16(a0),a3
.ast_lp:moveq   #0,d0
        move.b  $15(a3),d0
        andi.w  #$0f,d0
        bsr.s   bko_shirt_to_idx
        moveq   #0,d1
        move.b  0(a2,d0.w),d1           ; authentic SB2 name index (0..29)
        move.l  #$ff000000,d0
        moveq   #0,d2
        move.b  d4,d2
        swap    d2
        or.l    d2,d0
        or.l    d1,d0
        move.l  d0,(a3)                 ; $FF, team_id, $00, name_idx
        ; Reflect cyborg athletic stats on KO2 team sheet / stats screens
        move.b  #$c0,$0a(a3)            ; pace
        move.b  #$c0,$0b(a3)            ; stamina
        move.b  #$c0,$0c(a3)            ; fitness
        move.b  #$c8,$0e(a3)            ; aggression
        move.b  #$c8,$10(a3)            ; shooting
        move.b  #$c0,$11(a3)            ; passing
        move.b  #$c0,$12(a3)            ; control
        move.b  #$dc,$13(a3)            ; GK skill
        lea     $2a(a3),a3
        dbra    d5,.ast_lp
.ast_r: movem.l (sp)+,d0-d5/a0-a3
        rts

bko_shirt_to_idx:
        cmpi.w  #1,d0
        blt.s   .s2i_0
        cmpi.w  #11,d0
        ble.s   .s2i_sub
        cmpi.w  #12,d0
        beq.s   .s2i_11
        cmpi.w  #14,d0
        beq.s   .s2i_12
.s2i_0: moveq   #0,d0
        rts
.s2i_sub:
        subq.w  #1,d0
        rts
.s2i_11:moveq   #11,d0
        rts
.s2i_12:moveq   #12,d0
        rts

; ---------------------------------------------------------------------------
; bko_practice_menu ($01063c): Choose KICK OFF 2 or SPEEDBALL 2 for Practice!
; ---------------------------------------------------------------------------
bko_practice_menu:
        lea     -$7e06(a4),a2           ; "ko4.men"
        jsr     $01408c.l
        ; Re-label boxes 11/12/21/22 cleanly using KO2's own box-fill + text draw
        moveq   #11,d0
        lea     str_prac_ko2(pc),a3
        bsr.s   .pm_btn
        moveq   #12,d0
        lea     str_prac_sb2(pc),a3
        bsr.s   .pm_btn
        moveq   #21,d0
        lea     str_bko_bri_short(pc),a3
        bsr.s   .pm_btn
        moveq   #22,d0
        lea     str_bko_bd(pc),a3
        bsr.s   .pm_btn
        ; Let player select 11 (KICK OFF 2) or 12 (SPEEDBALL 2)
        moveq   #11,d0
        add.w   BKO_PRAC_SB2(pc),d0
        moveq   #11,d1
        moveq   #1,d2
        moveq   #12,d3
        jsr     $012688.l
        subi.w  #11,d0
        andi.w  #1,d0
        move.w  d0,BKO_PRAC_SB2
        ; Restore normal ko4.men for 1P/2P + Up/Down pitch selection
        lea     -$7e06(a4),a2
        jsr     $01408c.l
        jmp     $010644.l
.pm_btn:jsr     $0142c4.l
        jsr     $01444e.l
        jmp     $013e94.l

; ---------------------------------------------------------------------------
; bko_practice_teams ($0106c2): Swap Team A/B when practicing as Speedball 2
; ---------------------------------------------------------------------------
bko_practice_teams:
        tst.w   BKO_PRAC_SB2
        beq.s   .pt_ko2
        ; Copy selected joystick/tactics from Brighton slot -> Brutal Deluxe slot
        lea     -$4c94+$406(a4),a2
        lea     -$4876+$406(a4),a3
        moveq   #8,d0
.pt_cp: move.w  (a2)+,(a3)+
        dbra    d0,.pt_cp
        lea     -$4876(a4),a0           ; Team A = Brutal Deluxe (SB2!)
        lea     -$4c94(a4),a1           ; Team B = Brighton (lone GK!)
        jmp     $0106ca.l
.pt_ko2:lea     -$4c94(a4),a0           ; Team A = Brighton (KO2!)
        lea     -$4876(a4),a1           ; Team B = Brutal Deluxe (lone GK!)
        jmp     $0106ca.l

; ---------------------------------------------------------------------------
; Mode 0 (KO2 vs KO2): render North Steel Bounce Dome sprite only
; ---------------------------------------------------------------------------
bko_build_spr32_dome_only:
        movem.l d0-d1/a2,-(sp)
        lea     BKO_SPR32_LIST.l,a2
        moveq   #0,d0
        btst.b  #7,(SB2_DOME_N+$22).l
        bne.s   .bdo_wr
        move.w  (SB2_DOME_N+$20).l,d1
        cmpi.w  #147,d1
        bcs.s   .bdo_ok
        move.w  #135,d1
.bdo_ok:move.w  d1,(a2)+
        move.w  (SB2_DOME_N+$14).l,d1
        addi.w  #296,d1
        move.w  d1,(a2)+
        move.w  (SB2_DOME_N+$16).l,d1
        addi.w  #168,d1
        move.w  d1,(a2)+
        clr.w   (a2)+
        moveq   #1,d0
.bdo_wr:move.w  d0,BKO_SPR32_CNT
        movem.l (sp)+,d0-d1/a2
        rts

; ---------------------------------------------------------------------------
; Mode 3 (SB2 vs SB2): Deadball sync for BOTH Blue (Team A) & Red (Team B)
; ---------------------------------------------------------------------------
bko_sync_deadball_spr32_both:
        movem.l d0-d2/a0-a3/a5-a6,-(sp)
        lea     SB2_BLUE0.l,a0
        movea.l -$5012(a4),a1
        lea     BKO_PREV_BX(pc),a2
        lea     BKO_PREV_BY(pc),a3
        lea     BKO_CURR_BX(pc),a5
        lea     BKO_CURR_BY(pc),a6
        bsr.s   .sdb_one
        lea     SB2_RED0.l,a0
        movea.l -$4fbc(a4),a1
        lea     BKO_PREV_RX(pc),a2
        lea     BKO_PREV_RY(pc),a3
        lea     BKO_CURR_RX(pc),a5
        lea     BKO_CURR_RY(pc),a6
        bsr.s   .sdb_one
        movem.l (sp)+,d0-d2/a0-a3/a5-a6
        rts
.sdb_one:
        moveq   #8,d0
.sdbo:  move.w  (a1),d1
        subi.w  #BKO_S_X0,d1
        move.w  d1,$14(a0)
        move.w  d1,(a2)+
        move.w  d1,(a5)+
        move.w  $4(a1),d1
        subi.w  #120,d1
        move.w  d1,$16(a0)
        move.w  d1,(a3)+
        move.w  d1,(a6)+
        move.w  $8(a1),d1
        andi.w  #7,d1
        move.b  d1,$1e(a0)
        tst.w   $a(a1)
        beq.s   .sdbo_st
        lsl.w   #2,d1
        addi.w  #16,d1
        move.w  BKO_OVL_TICK(pc),d2
        add.w   d0,d2
        add.w   d0,d2
        lsr.w   #2,d2
        andi.w  #3,d2
        add.w   d2,d1
.sdbo_st:
        move.w  d1,$20(a0)
        lea     SB2_P_STRIDE(a0),a0
        lea     $186(a1),a1
        dbra    d0,.sdbo
        rts

; ---------------------------------------------------------------------------
; Mode 3 (SB2 vs SB2): 25 Hz native dual-team SB2 sim + 50 Hz interpolation
; ---------------------------------------------------------------------------
bko_open_play_tick_m3:
        lea     KO2_A4.l,a4
        eori.w  #1,BKO_SIM_PHASE
        tst.w   BKO_SIM_PHASE
        beq.w   .m3_odd

        ; 1. Sync camera
        move.w  STE_CUR_WX(pc),d0
        subi.w  #312,d0
        cmpi.w  #-136,d0
        bge.s   .m3_cx0
        move.w  #-136,d0
.m3_cx0:cmpi.w  #456,d0
        ble.s   .m3_cx1
        move.w  #456,d0
.m3_cx1:move.w  d0,(SB2_CAM_X).l
        move.w  STE_CUR_WY(pc),d0
        subi.w  #184,d0
        bge.s   .m3_cy0
        moveq   #0,d0
.m3_cy0:cmpi.w  #1120,d0
        ble.s   .m3_cy1
        move.w  #1120,d0
.m3_cy1:move.w  d0,(SB2_CAM_Y).l

        ; 2. Translate Team A -> sb2_joy1 (bit 0) and Team B -> sb2_joy2 (bit 1)
        move.l  -$5012+$12(a4),d0
        lea     (SB2_SIM_BASE+$24).l,a3
        moveq   #0,d2
        bsr.w   .m3_joy
        move.l  -$4fbc+$12(a4),d0
        lea     (SB2_SIM_BASE+$25).l,a3
        moveq   #1,d2
        bsr.w   .m3_joy

        ; 3. Step REAL Speedball 2 simulation natively for BOTH teams!
        clr.w   BKO_CANCEL_MEDIC
        movem.l d0-d7/a0-a6,-(sp)
        jsr     (SB2_SIM_BASE+$00).l
        movem.l (sp)+,d0-d7/a0-a6
        lea     KO2_A4.l,a4
        addq.l  #1,BKO_DBG_TICKS

        ; Floor-token timer expiry
        tst.b   (SB2_STATE+$2c4c).l
        beq.s   .m3_tok0
        addq.w  #1,BKO_TOK_SUB
        cmpi.w  #25,BKO_TOK_SUB
        blt.s   .m3_tok_ok
        clr.w   BKO_TOK_SUB
        subq.b  #1,(SB2_STATE+$2c4c).l
        bne.s   .m3_tok_ok
        movem.l d0-d7/a0-a6,-(sp)
        jsr     (SB2_SIM_BASE+$28).l
        movem.l (sp)+,d0-d7/a0-a6
        lea     KO2_A4.l,a4
        bra.s   .m3_tok_ok
.m3_tok0:
        clr.w   BKO_TOK_SUB
.m3_tok_ok:

        ; 4. Sync SB2_BALL -> KO2 ball & clear KO2 carrier pointers
        clr.l   -$5012+4(a4)
        clr.l   -$4fbc+4(a4)
        move.w  (SB2_BALL+$14).l,d0
        addi.w  #BKO_S_X0,d0
        move.w  d0,-$16d4(a4)
        clr.w   -$16d2(a4)
        move.w  (SB2_BALL+$16).l,d0
        addi.w  #120,d0
        move.w  d0,-$16d0(a4)
        clr.w   -$16ce(a4)
        move.w  (SB2_BALL+$18).l,d0
        ext.l   d0
        asl.l   #8,d0
        asl.l   #7,d0
        move.l  d0,-$16c8(a4)
        move.w  (SB2_BALL+$1a).l,d0
        ext.l   d0
        asl.l   #8,d0
        asl.l   #7,d0
        move.l  d0,-$16c4(a4)
        move.l  (SB2_CARR).l,d0
        beq.s   .m3_loose
        move.w  #1,BKO_BALL_OWNER
        move.w  #10,-$16cc(a4)
        clr.w   -$16ca(a4)
        clr.l   -$16c0(a4)
        cmpi.l  #SB2_BLUE_END,d0
        bcc.s   .m3_rcarr
        move.l  d0,BKO_LAST_BLUE_CARR
        clr.l   BKO_LAST_RED_CARR
        lea     -$5012(a4),a0
        move.l  a0,-$4f3e(a4)
        bra.s   .m3_mir
.m3_rcarr:
        move.l  d0,BKO_LAST_RED_CARR
        clr.l   BKO_LAST_BLUE_CARR
        lea     -$4fbc(a4),a0
        move.l  a0,-$4f3e(a4)
        bra.s   .m3_mir
.m3_loose:
        clr.w   BKO_BALL_OWNER
.m3_mir:
        ; 5. Mirror Blue -> Team A (-$5012, radar=4) & Red -> Team B (-$4fbc, radar=2)
        move.w  #4,-$ecc(a4)
        lea     SB2_BLUE0.l,a0
        movea.l -$5012(a4),a5
        lea     BKO_PREV_BX(pc),a1
        lea     BKO_PREV_BY(pc),a2
        lea     BKO_CURR_BX(pc),a3
        lea     BKO_CURR_BY(pc),a6
        bsr.w   .m3_mir_one
        move.w  #2,-$ecc(a4)
        lea     SB2_RED0.l,a0
        movea.l -$4fbc(a4),a5
        lea     BKO_PREV_RX(pc),a1
        lea     BKO_PREV_RY(pc),a2
        lea     BKO_CURR_RX(pc),a3
        lea     BKO_CURR_RY(pc),a6
        bsr.w   .m3_mir_one
        bsr.w   bko_build_spr32_list
        bra.w   bko_sync_ovl16

.m3_odd:
        lea     SB2_BLUE0.l,a0
        movea.l -$5012(a4),a6
        lea     BKO_CURR_BX(pc),a3
        lea     BKO_CURR_BY(pc),a5
        bsr.w   .m3_odd_one
        lea     SB2_RED0.l,a0
        movea.l -$4fbc(a4),a6
        lea     BKO_CURR_RX(pc),a3
        lea     BKO_CURR_RY(pc),a5
        bsr.w   .m3_odd_one
        ; Keep KO2 ball synced to active SB2 carrier on odd VBLs so it never jitters!
        tst.w   BKO_BALL_OWNER
        beq.s   .m3o_nb
        move.l  BKO_LAST_BLUE_CARR(pc),d0
        bne.s   .m3o_bsync
        move.l  BKO_LAST_RED_CARR(pc),d0
        beq.s   .m3o_nb
.m3o_bsync:
        movea.l d0,a0
        move.w  $14(a0),d1
        addi.w  #BKO_S_X0,d1
        move.w  d1,-$16d4(a4)
        move.w  $16(a0),d1
        addi.w  #120,d1
        move.w  d1,-$16d0(a4)
        move.w  #10,-$16cc(a4)
.m3o_nb:bsr.w   bko_build_spr32_list
        bra.w   bko_sync_ovl16

.m3_joy:tst.l   d0
        beq.s   .m3_jcpu
        bclr.b  d2,(SB2_MODE).l
        movea.l d0,a2
        moveq   #0,d1
        move.w  (a2),d0
        bmi.s   .m3_jf
        andi.w  #7,d0
        lea     bko_dir_to_joy(pc),a0
        move.b  0(a0,d0.w),d1
.m3_jf: tst.w   2(a2)
        bpl.s   .m3_jw
        ori.b   #$80,d1
.m3_jw: move.b  d1,(a3)
        rts
.m3_jcpu:
        bset.b  d2,(SB2_MODE).l
        clr.b   (a3)
        rts

.m3_mir_one:
        moveq   #8,d7
.m3m_lp:move.w  (a3),d2
        move.w  (a6),d3
        move.w  $14(a0),d0
        move.w  $16(a0),d1
        move.w  d0,(a3)+
        move.w  d1,(a6)+
        move.w  d2,(a1)+
        move.w  d3,(a2)+
        add.w   d0,d2
        asr.w   #1,d2
        add.w   d1,d3
        asr.w   #1,d3
        addi.w  #BKO_S_X0,d2
        addi.w  #120,d3
        move.w  d2,(a5)
        move.w  d3,$4(a5)
        move.b  $1e(a0),d2
        andi.w  #7,d2
        move.w  d2,$8(a5)
        move.w  #1,$c(a5)
        btst.b  #7,$22(a0)
        beq.s   .m3m_rad
        clr.w   $c(a5)
.m3m_rad:
        movem.l d0-d7/a0-a6,-(sp)
        move.w  -$ecc(a4),d6
        jsr     $01fcbe.l
        movem.l (sp)+,d0-d7/a0-a6
        lea     SB2_P_STRIDE(a0),a0
        lea     $186(a5),a5
        dbra    d7,.m3m_lp
        clr.w   $c(a5)
        clr.w   ($186+$c)(a5)
        rts

.m3_odd_one:
        moveq   #8,d7
.m3o_lp:move.w  (a3)+,d0
        move.w  (a5)+,d1
        addi.w  #BKO_S_X0,d0
        addi.w  #120,d1
        move.w  d0,(a6)
        move.w  d1,$4(a6)
        lea     $186(a6),a6
        lea     SB2_P_STRIDE(a0),a0
        dbra    d7,.m3o_lp
        rts

; ===========================================================================
; Live Speedball 2 HUD Indicators stamped directly into STE_HUD_SRC ($07f1c0)
;   Zero extra Blitter passes — rides inside existing 4-box transparent HUD!
;   - Bottom-Left  (cols 0..4,  x=0..79,   y=9..13, Plane 0 gold Color 8):
;       Active floor token (FRZ/REV/SLW/SPD/MAX/SHD/MAG/ZAP + sec) & ELC + sec
;   - Bottom-Right (cols 15..19, x=240..319, y=9..13):
;       Home (x=240..277, Plane 2 Color 12): 5 star pips + 1X/1.5/2X badge
;       Away (x=282..319, Plane 1 Color 10): 5 star pips + 1X/1.5/2X badge
; ===========================================================================
bko_tok_tags:
        dc.b    "FRZ",0         ; $37
        dc.b    "REV",0         ; $38
        dc.b    "SLW",0         ; $39
        dc.b    "SPD",0         ; $3a
        dc.b    "MAX",0         ; $3b
        dc.b    "SHD",0         ; $3c
        dc.b    "TOK",0         ; $3d
        dc.b    "TOK",0         ; $3e
        dc.b    "MAG",0         ; $3f
        dc.b    "ZAP",0         ; $40

; Compact 3x5 micro-font (bits 2..0 = left..right pixel; 5 rows per glyph)
; Indices: 0..9 digits, 10=X, 11=., 12=A, 13=C, 14=D, 15=E, 16=F, 17=G, 18=H,
;          19=K, 20=L, 21=M, 22=O, 23=P, 24=R, 25=S, 26=T, 27=V, 28=W, 29=Z
bko_mfont:
        dc.b    7,5,5,5,7       ; 0
        dc.b    2,6,2,2,7       ; 1
        dc.b    7,1,7,4,7       ; 2
        dc.b    7,1,7,1,7       ; 3
        dc.b    5,5,7,1,1       ; 4
        dc.b    7,4,7,1,7       ; 5
        dc.b    7,4,7,5,7       ; 6
        dc.b    7,1,1,2,2       ; 7
        dc.b    7,5,7,5,7       ; 8
        dc.b    7,5,7,1,7       ; 9
        dc.b    5,5,2,5,5       ; 10: X
        dc.b    0,0,0,0,2       ; 11: .
        dc.b    2,5,7,5,5       ; 12: A
        dc.b    7,4,4,4,7       ; 13: C
        dc.b    6,5,5,5,6       ; 14: D
        dc.b    7,4,6,4,7       ; 15: E
        dc.b    7,4,6,4,4       ; 16: F
        dc.b    7,4,5,5,7       ; 17: G
        dc.b    5,5,7,5,5       ; 18: H
        dc.b    5,5,6,5,5       ; 19: K
        dc.b    4,4,4,4,7       ; 20: L
        dc.b    5,7,5,5,5       ; 21: M
        dc.b    7,5,5,5,7       ; 22: O
        dc.b    7,5,7,4,4       ; 23: P
        dc.b    6,5,6,5,5       ; 24: R
        dc.b    7,4,7,1,7       ; 25: S
        dc.b    7,2,2,2,2       ; 26: T
        dc.b    5,5,5,5,2       ; 27: V
        dc.b    5,5,5,7,5       ; 28: W
        dc.b    7,1,2,4,7       ; 29: Z
        even

bko_hud_char_map:
        dc.b    '0','1','2','3','4','5','6','7','8','9','X','.'
        dc.b    'A','C','D','E','F','G','H','K','L','M','O','P'
        dc.b    'R','S','T','V','W','Z',0
        even

bko_stamp_hud_widgets:
        movem.l d0-d7/a0-a5,-(sp)
        ; Clear bottom-left (cols 0..4, y=9..13) and bottom-right (cols 15..19, y=9..13)
        lea     (STE_HUD_SRC+9*160).l,a0
        moveq   #4,d7
.bhw_cl:moveq   #0,d0
        move.l  d0,(a0)+                ; col 0
        move.l  d0,(a0)+
        move.l  d0,(a0)+                ; col 1
        move.l  d0,(a0)+
        move.l  d0,(a0)+                ; col 2
        move.l  d0,(a0)+
        move.l  d0,(a0)+                ; col 3
        move.l  d0,(a0)+
        move.l  d0,(a0)+                ; col 4
        move.l  d0,(a0)+
        lea     80(a0),a0               ; skip cols 5..14 (center clock/banner!)
        move.l  d0,(a0)+                ; col 15
        move.l  d0,(a0)+
        move.l  d0,(a0)+                ; col 16
        move.l  d0,(a0)+
        move.l  d0,(a0)+                ; col 17
        move.l  d0,(a0)+
        move.l  d0,(a0)+                ; col 18
        move.l  d0,(a0)+
        move.l  d0,(a0)+                ; col 19
        move.l  d0,(a0)+
        dbra    d7,.bhw_cl

        ; Map Home/Away stars & mults by BKO_MATCH_MODE
        cmpi.w  #2,BKO_MATCH_MODE
        bge.s   .bhw_flp
        moveq   #0,d3
        move.b  (SB2_STARS_R).l,d3      ; Home stars
        moveq   #0,d4
        move.b  (SB2_MULT_R).l,d4       ; Home mult
        moveq   #0,d5
        move.b  (SB2_STARS_B).l,d5      ; Away stars
        moveq   #0,d6
        move.b  (SB2_MULT_B).l,d6       ; Away mult
        bra.s   .bhw_tm
.bhw_flp:
        moveq   #0,d3
        move.b  (SB2_STARS_B).l,d3
        moveq   #0,d4
        move.b  (SB2_MULT_B).l,d4
        moveq   #0,d5
        move.b  (SB2_STARS_R).l,d5
        moveq   #0,d6
        move.b  (SB2_MULT_R).l,d6
.bhw_tm:andi.w  #$1f,d3
        andi.w  #3,d4
        andi.w  #$1f,d5
        andi.w  #3,d6
        ; Compute electro-ball remaining seconds (0..3)
        move.w  BKO_ELEC_TMR(pc),d0
        beq.s   .bhw_e0
        add.w   #49,d0
        ext.l   d0
        divu.w  #50,d0
        cmpi.w  #9,d0
        ble.s   .bhw_es
        moveq   #9,d0
        bra.s   .bhw_es
.bhw_e0:moveq   #0,d0
.bhw_es:move.w  d0,d1                   ; d1 = elec_sec
        ; Active SB2 floor token sec & type
        moveq   #0,d2
        move.b  (SB2_STATE+$2c4c).l,d2  ; tok_sec
        moveq   #0,d7
        tst.w   d2
        beq.s   .bhw_sig
        cmpi.w  #9,d2
        ble.s   .bhw_tt
        moveq   #9,d2
.bhw_tt:move.b  (SB2_STATE+$2c4d).l,d7  ; tok_type
.bhw_sig:
        ; Pack all 7 fields into BKO_HUD_SB2_SIG
        move.l  d3,d0
        lsl.l   #2,d0
        or.l    d4,d0
        lsl.l   #5,d0
        or.l    d5,d0
        lsl.l   #2,d0
        or.l    d6,d0
        lsl.l   #4,d0
        or.l    d1,d0
        lsl.l   #4,d0
        or.l    d2,d0
        lsl.l   #8,d0
        or.l    d7,d0
        move.l  d0,BKO_HUD_SB2_SIG

        ; Draw Bottom-Right Home (x=240, Plane 2 = +4) & Away (x=282, Plane 1 = +2)
        move.w  d3,-(sp)                ; save Home stars
        move.w  d4,-(sp)                ; save Home mult
        move.w  d1,-(sp)                ; save elec_sec
        move.w  d2,-(sp)                ; save tok_sec
        move.w  d7,-(sp)                ; save tok_type
        move.w  d5,-(sp)                ; save Away stars
        move.w  d6,-(sp)                ; save Away mult
        move.w  10(sp),d1               ; Home mult
        move.w  12(sp),d2               ; Home stars
        moveq   #4,d3                   ; plane +4
        move.w  #240,d0
        bsr.w   .bhw_team_widget
        move.w  0(sp),d1                ; Away mult
        move.w  2(sp),d2                ; Away stars
        moveq   #2,d3                   ; plane +2
        move.w  #282,d0
        bsr.w   .bhw_team_widget
        addq.l  #4,sp                   ; pop Away mult/stars
        move.w  (sp)+,d7                ; tok_type
        move.w  (sp)+,d2                ; tok_sec
        move.w  (sp)+,d1                ; elec_sec
        addq.l  #4,sp                   ; pop Home mult/stars

        ; Draw Bottom-Left active token & electro-ball timers (Plane 0 = +0 gold)
        moveq   #2,d0                   ; x cursor
        tst.w   d2
        beq.s   .bhw_elc
        subi.w  #$37,d7
        cmpi.w  #10,d7
        bcs.s   .bhw_tok_ok
        moveq   #6,d7                   ; fallback "TOK"
.bhw_tok_ok:
        lsl.w   #2,d7
        lea     bko_tok_tags(pc),a0
        adda.w  d7,a0
        moveq   #0,d3                   ; Plane 0
        moveq   #2,d6
.bhw_tl:move.b  (a0)+,d4
        bsr.w   .bhw_draw_char
        addq.w  #4,d0
        dbra    d6,.bhw_tl
        addq.w  #2,d0
        move.b  d2,d4
        addi.b  #'0',d4
        bsr.w   .bhw_draw_char
        moveq   #24,d0                  ; shift ELC right if token also shown
.bhw_elc:
        tst.w   d1
        beq.s   .bhw_done
        moveq   #0,d3                   ; Plane 0
        move.b  #'E',d4
        bsr.w   .bhw_draw_char
        addq.w  #4,d0
        move.b  #'L',d4
        bsr.w   .bhw_draw_char
        addq.w  #4,d0
        move.b  #'C',d4
        bsr.w   .bhw_draw_char
        addq.w  #6,d0
        move.b  d1,d4
        addi.b  #'0',d4
        bsr.w   .bhw_draw_char
.bhw_done:
        movem.l (sp)+,d0-d7/a0-a5
        rts

; Draw 5 star pips + multiplier badge (d0=x, d1=mult 0..2, d2=stars 0..$1f, d3=plane_off)
.bhw_team_widget:
        movem.l d0-d6/a0,-(sp)
        moveq   #0,d5
.btw_sl:move.w  d0,d4
        addq.w  #1,d4                   ; center x
        moveq   #11,d6                  ; center y
        bsr.s   .bhw_plot               ; center pixel (lit OR unlit pip)
        btst    d5,d2
        beq.s   .btw_sn
        moveq   #10,d6                  ; top
        bsr.s   .bhw_plot
        moveq   #12,d6                  ; bottom
        bsr.s   .bhw_plot
        move.w  d0,d4                   ; left
        moveq   #11,d6
        bsr.s   .bhw_plot
        move.w  d0,d4
        addq.w  #2,d4                   ; right
        bsr.s   .bhw_plot
.btw_sn:addq.w  #5,d0
        addq.w  #1,d5
        cmpi.w  #5,d5
        blt.s   .btw_sl
        addq.w  #1,d0                   ; x = base + 26
        cmpi.w  #1,d1
        beq.s   .btw_15
        cmpi.w  #2,d1
        beq.s   .btw_2x
        move.b  #'1',d4
        bsr.s   .bhw_draw_char
        addq.w  #4,d0
        move.b  #'X',d4
        bsr.s   .bhw_draw_char
        bra.s   .btw_r
.btw_2x:move.b  #'2',d4
        bsr.s   .bhw_draw_char
        addq.w  #4,d0
        move.b  #'X',d4
        bsr.s   .bhw_draw_char
        bra.s   .btw_r
.btw_15:move.b  #'1',d4
        bsr.s   .bhw_draw_char
        addq.w  #4,d0
        move.w  d0,d4
        moveq   #13,d6
        bsr.s   .bhw_plot               ; crisp 1px decimal dot
        addq.w  #2,d0
        move.b  #'5',d4
        bsr.s   .bhw_draw_char
.btw_r: movem.l (sp)+,d0-d6/a0
        rts

; Plot single pixel at (d4=x, d6=y) into STE_HUD_SRC plane d3 (+0/+2/+4)
.bhw_plot:
        movem.l d4-d6/a1,-(sp)
        cmpi.w  #320,d4
        bcc.s   .bp_r
        move.w  d6,d5
        mulu.w  #160,d5
        move.w  d4,d6
        lsr.w   #4,d6
        lsl.w   #3,d6
        add.w   d6,d5
        add.w   d3,d5
        lea     STE_HUD_SRC.l,a1
        adda.w  d5,a1
        andi.w  #15,d4
        move.w  #$8000,d5
        lsr.w   d4,d5
        or.w    d5,(a1)
.bp_r:  movem.l (sp)+,d4-d6/a1
        rts

; Draw 3x5 glyph for ASCII d4.b at (d0=x, y=9) in plane d3
.bhw_draw_char:
        movem.l d0-d6/a0-a1,-(sp)
        lea     bko_hud_char_map(pc),a1
        moveq   #0,d5
.bdc_f: move.b  (a1)+,d6
        beq.s   .bdc_r
        cmp.b   d4,d6
        beq.s   .bdc_ok
        addq.w  #1,d5
        bra.s   .bdc_f
.bdc_ok:mulu.w  #5,d5
        lea     bko_mfont(pc),a1
        adda.w  d5,a1
        moveq   #9,d6                   ; starting row = 9
        moveq   #4,d5                   ; 5 rows
.bdc_ry:move.b  (a1)+,d1
        btst    #2,d1
        beq.s   .bdc_b1
        move.w  d0,d4
        bsr.s   .bhw_plot
.bdc_b1:btst    #1,d1
        beq.s   .bdc_b0
        move.w  d0,d4
        addq.w  #1,d4
        bsr.s   .bhw_plot
.bdc_b0:btst    #0,d1
        beq.s   .bdc_nx
        move.w  d0,d4
        addq.w  #2,d4
        bsr.s   .bhw_plot
.bdc_nx:addq.w  #1,d6
        dbra    d5,.bdc_ry
.bdc_r: movem.l (sp)+,d0-d6/a0-a1
        rts
