; ============================================================================
; Double Dragon Arcade (Native 68k Atari STE) — Billy Lee Combat & Hair-Grab
; Moveset (50 Hz tuned):
;   - 4-way walk (2 px/frame X, 1 px/frame Y)
;   - Z: 3-hit Punch combo (jab -> cross -> uppercut knockdown!)
;   - C: 2-hit Kick combo (front kick -> high roundhouse knockdown!)
;   - Opp dir + Z: Back Elbow Smash (high damage, instant knockdown!)
;   - X: Jump + mid-air Jump Kick (Z or C)
;   - Walk into STUNNED enemy: TRUE ARCADE HAIR-GRAB LOCK!
;       Z/C in lock -> Knee Bash (up to 3 hits!)
;       Opp dir + Z/C (or 3rd knee) -> Shoulder Throw (launches enemy into arc!)
; ============================================================================

player_reset:
        move.w  #88,p1_x
        move.w  #216,p1_y
        clr.w   p1_sub_x
        clr.w   p1_sub_y
        clr.w   p1_z
        clr.w   p1_vx
        clr.w   p1_vz
        move.w  #100,p1_hp
        move.w  #2,p1_lives
        move.w  #PST_IDLE,p1_state
        clr.w   p1_facing               ; 0 = right
        clr.w   p1_timer
        clr.w   p1_anim
        clr.w   p1_combo
        clr.w   p1_kick_combo
        clr.w   p1_knee_cnt
        move.w  #-1,p1_grab_slot
        move.w  #-1,p1_pick_slot
        move.w  #-1,p1_hit_id
        clr.w   p1_invuln
        clr.w   p1_swing_id
        clr.w   p1_turn_grace
        clr.w   p1_tap_timer
        clr.b   p1_tap_dir
        clr.b   p1_prev_dir
        clr.w   p1_on_ledge
        clr.w   p1_elev
        clr.w   p1_prev_y
        clr.w   p1_climb_top
        clr.w   p1_climb_type
        clr.w   p1_weapon
        clr.w   p1_weapon_uses
        move.b  #$ff,hud_dirty_flag
        clr.l   p1_score
        clr.w   spark_timer
        rts

; Swap the 68-byte (17-long) p1_* <-> p2_* player context blocks (preserves ALL regs!)
player_swap_ctx:
        movem.l d0-d1/a0-a1,-(a7)
        lea     p1_block_start,a0
        lea     p2_block_start,a1
        moveq   #PL_BLOCK_LONGS-1,d1
.psc_lp:
        move.l  (a0),d0
        move.l  (a1),(a0)+
        move.l  d0,(a1)+
        dbra    d1,.psc_lp
        movem.l (a7)+,d0-d1/a0-a1
        rts

; Reset both players at mission start (P1 active Billy, P2 inactive Jimmy)
player_reset_all:
        bsr.w   player_reset
        move.w  #1,p1_active
        clr.w   p1_id
        clr.w   p1_remap
        bsr.w   player_swap_ctx
        bsr.w   player_reset
        clr.w   p1_active               ; Jimmy inactive until Title 2P or mid-game drop-in
        move.w  #1,p1_id
        move.w  #SPR_REMAP_JIMMY,p1_remap
        clr.w   p1_hp
        clr.w   p1_lives
        bsr.w   player_swap_ctx
        clr.w   eu_swapped
        move.b  #$ff,hud_dirty_flag
        rts

; Join Player 2 (Jimmy Lee) live on Title 2P start or mid-game drop-in!
player_join_p2:
        move.w  p1_y(pc),d0             ; preserve active mission street/deck Y!
        move.w  p1_on_ledge(pc),d1
        bsr.w   player_swap_ctx
        bsr.w   player_reset
        move.w  #1,p1_active
        move.w  #1,p1_id
        move.w  #SPR_REMAP_JIMMY,p1_remap
        move.w  #100,p1_hp
        move.w  #2,p1_lives
        move.w  #75,p1_invuln           ; brief spawn protection
        move.w  cam_x(pc),d2
        addi.w  #64,d2
        move.w  d2,p1_x
        move.w  d0,p1_y
        move.w  d1,p1_on_ledge
        bsr.w   player_swap_ctx
        move.b  #$ff,hud_dirty_flag
        rts

; Rejoin Player 1 (Billy Lee) mid-game if Billy KO'd while Jimmy is fighting!
player_join_p1:
        move.w  p2_y(pc),d0             ; preserve active mission street/deck Y!
        move.w  p2_on_ledge(pc),d1
        bsr.w   player_reset
        move.w  #1,p1_active
        clr.w   p1_id
        clr.w   p1_remap
        move.w  #100,p1_hp
        move.w  #2,p1_lives
        move.w  #75,p1_invuln
        move.w  cam_x(pc),d2
        addi.w  #64,d2
        move.w  d2,p1_x
        move.w  d0,p1_y
        move.w  d1,p1_on_ledge
        move.b  #$ff,hud_dirty_flag
        rts

; Update all active players (keeps p1_* = Billy, p2_* = Jimmy on return)
player_update_all:
        tst.w   p1_active
        beq.s   .pua_2
        bsr.w   player_update
.pua_2: tst.w   p2_active
        beq.s   .pua_r
        bsr.w   player_swap_ctx
        bsr.w   player_update
        bsr.w   player_swap_ctx
.pua_r: rts

; Queue sprites for all active players (keeps p1_* = Billy, p2_* = Jimmy on return)
player_draw_all:
        tst.w   p1_active
        beq.s   .pda_2
        bsr.w   player_draw
.pda_2: tst.w   p2_active
        beq.s   .pda_r
        bsr.w   player_swap_ctx
        bsr.w   player_draw
        bsr.w   player_swap_ctx
.pda_r: rts

player_update:
        movem.l d0-d5/a0-a1,-(a7)
        tst.w   p1_invuln
        beq.s   .pu_ninv
        subq.w  #1,p1_invuln
.pu_ninv:
        tst.w   spark_timer
        beq.s   .pu_nspk
        subq.w  #1,spark_timer
.pu_nspk:
        tst.w   p1_turn_grace
        beq.s   .pu_ntg
        subq.w  #1,p1_turn_grace
.pu_ntg:
        tst.w   p1_tap_timer
        beq.s   .pu_ntt
        subq.w  #1,p1_tap_timer
.pu_ntt:
        move.w  p1_state(pc),d0
        cmpi.w  #PST_IDLE,d0
        beq.w   pu_idle_walk
        cmpi.w  #PST_WALK,d0
        beq.w   pu_idle_walk
        cmpi.w  #PST_PUNCH,d0
        beq.w   pu_punch
        cmpi.w  #PST_KICK,d0
        beq.w   pu_kick
        cmpi.w  #PST_ELBOW,d0
        beq.w   pu_elbow
        cmpi.w  #PST_JUMP,d0
        beq.w   pu_jump
        cmpi.w  #PST_JUMPKICK,d0
        beq.w   pu_jumpkick
        cmpi.w  #PST_GRAB,d0
        beq.w   pu_grab
        cmpi.w  #PST_KNEE,d0
        beq.w   pu_knee
        cmpi.w  #PST_THROW,d0
        beq.w   pu_throw
        cmpi.w  #PST_HURT,d0
        beq.w   pu_hurt
        cmpi.w  #PST_KNOCKBACK,d0
        beq.w   pu_knockback
        cmpi.w  #PST_LYING,d0
        beq.w   pu_lying
        cmpi.w  #PST_GETUP,d0
        beq.w   pu_getup
        cmpi.w  #PST_HEADBUTT,d0
        beq.w   pu_headbutt
        cmpi.w  #PST_CLIMB,d0
        beq.w   pu_climb
        cmpi.w  #PST_LIFT,d0
        beq.w   pu_lift
        cmpi.w  #PST_TOSS,d0
        beq.w   pu_toss
        cmpi.w  #PST_PICKUP,d0
        beq.w   pu_pickup
        bra.w   pu_done

; --- IDLE / WALK ---
pu_idle_walk:
        move.b  p1_btn_edge(pc),d1
        move.b  p1_btn_held(pc),d3
        move.b  p1_dir(pc),d2

        ; Carrying heavy oil drum, crate or boulder? Punch/Kick throws it, no jump/climb/chord/headbutt!
        cmpi.w  #WPN_BARREL,p1_weapon
        beq.s   .iw_hvy
        cmpi.w  #WPN_CRATE,p1_weapon
        beq.s   .iw_hvy
        cmpi.w  #WPN_BOULDER,p1_weapon
        bne.s   .iw_norm
.iw_hvy:
        btst    #BTN_PUNCH,d1
        bne.s   .start_toss
        btst    #BTN_KICK,d1
        beq.w   .iw_mv
.start_toss:
        move.w  #PST_TOSS,p1_state
        clr.w   p1_timer
        bra.w   pu_done
.iw_norm:
        ; Arcade Back Elbow chord: Punch (Z) + Jump (X) pressed together!
        btst    #BTN_PUNCH,d3
        beq.s   .iw_no_chord
        btst    #BTN_JUMP,d3
        beq.s   .iw_no_chord
        btst    #BTN_PUNCH,d1
        bne.w   .start_elbow
        btst    #BTN_JUMP,d1
        bne.w   .start_elbow
.iw_no_chord:
        ; Double-tap Left/Right rising edge -> Arcade HEADBUTT!
        move.b  p1_prev_dir(pc),d4
        move.b  d2,p1_prev_dir
        not.b   d4
        and.b   d2,d4                   ; new rising-edge direction bits
        andi.b  #(1<<DIR_LEFT)|(1<<DIR_RIGHT),d4
        beq.s   .iw_no_dt
        tst.w   p1_tap_timer
        beq.s   .iw_set_dt
        cmp.b   p1_tap_dir(pc),d4
        bne.s   .iw_set_dt
        ; Double-tap confirmed -> HEADBUTT!
        clr.w   p1_tap_timer
        clr.b   p1_tap_dir
        move.w  #PST_HEADBUTT,p1_state
        clr.w   p1_timer
        addq.w  #1,p1_swing_id
        btst    #DIR_LEFT,d4
        beq.s   .hb_r
        move.w  #1,p1_facing
        bra.s   .hb_sfx
.hb_r:  clr.w   p1_facing
.hb_sfx:
        moveq   #SFX_ELBOW,d0
        bsr.w   audio_play_sfx_idx
        bra.w   pu_done
.iw_set_dt:
        move.b  d4,p1_tap_dir
        move.w  #18,p1_tap_timer
.iw_no_dt:
        ; Jump? (snappy 56-px arcade arc — clears all +48 px M2 block/girder/box steps!)
        btst    #BTN_JUMP,d1
        beq.s   .iw_np
        move.w  #PST_JUMP,p1_state
        move.w  #7,p1_vz
        move.w  #7,p1_z
        clr.w   p1_timer
        move.w  #0,p1_vx
        btst    #DIR_RIGHT,d2
        beq.s   .jw_l
        move.w  #2,p1_vx
        clr.w   p1_facing
        bra.w   pu_done
.jw_l:  btst    #DIR_LEFT,d2
        beq.w   pu_done
        move.w  #-2,p1_vx
        move.w  #1,p1_facing
        bra.w   pu_done

.iw_np: ; Punch? (opposite direction + Punch = Back Elbow Smash!)
        btst    #BTN_PUNCH,d1
        beq.w   .iw_nk
        tst.w   p1_facing
        bne.s   .el_chk_r
        btst    #DIR_LEFT,d2
        bne.w   .start_elbow
        bra.s   .el_chk_grace
.el_chk_r:
        btst    #DIR_RIGHT,d2
        bne.w   .start_elbow
.el_chk_grace:
        tst.w   p1_turn_grace
        beq.s   .start_punch
        eori.w  #1,p1_facing            ; restore pre-turn facing so elbow strikes behind!
        clr.w   p1_turn_grace
        bra.w   .start_elbow
.start_punch:
        ; Try picking up a ground weapon before punching!
        tst.w   p1_weapon
        bne.s   .sp_sw
        bsr.w   weapon_try_pickup
        bne.w   pu_done
.sp_sw: cmpi.w  #WPN_KNIFE,p1_weapon
        beq.s   .sp_tr
        cmpi.w  #WPN_DYNAMITE,p1_weapon
        bne.s   .sp_nk
.sp_tr: move.w  #PST_TOSS,p1_state      ; clean throw animation (no melee punch hitbox!)
        clr.w   p1_timer
        bra.w   pu_done
.sp_nk: move.w  #PST_PUNCH,p1_state
        clr.w   p1_timer
        addq.w  #1,p1_swing_id
        moveq   #SFX_PUNCH,d0
        cmpi.w  #WPN_BAT,p1_weapon
        bne.s   .sp_wh
        moveq   #SFX_ELBOW,d0
        bra.s   .sp_sfx
.sp_wh: cmpi.w  #WPN_WHIP,p1_weapon
        bne.s   .sp_sfx
        moveq   #SFX_WHIP,d0
.sp_sfx:
        bsr.w   audio_play_sfx_idx
        bra.w   pu_done
.start_elbow:
        move.w  #PST_ELBOW,p1_state
        clr.w   p1_timer
        addq.w  #1,p1_swing_id
        moveq   #SFX_ELBOW,d0
        bsr.w   audio_play_sfx_idx
        bra.w   pu_done

.iw_nk: ; Kick?
        btst    #BTN_KICK,d1
        beq.s   .iw_mv
        move.w  #PST_KICK,p1_state
        clr.w   p1_timer
        addq.w  #1,p1_swing_id
        moveq   #SFX_KICK,d0
        bsr.w   audio_play_sfx_idx
        bra.w   pu_done

.iw_mv: ; Authentic 1987 arcade walk speed: 1.50 px/VBL X (75 px/s), 0.75 px/VBL Y (37.5 px/s)
        ; (Carrying heavy oil drum slows Billy to 1.00 px/VBL X, 0.50 px/VBL Y!)
        move.w  #$0180,d4               ; X speed (8.8)
        move.w  #$00c0,d5               ; Y speed (8.8)
        cmpi.w  #WPN_BARREL,p1_weapon
        beq.s   .mv_hsp
        cmpi.w  #WPN_CRATE,p1_weapon
        beq.s   .mv_hsp
        cmpi.w  #WPN_BOULDER,p1_weapon
        bne.s   .mv_spok
.mv_hsp:
        move.w  #$0100,d4
        move.w  #$0080,d5
.mv_spok:
        moveq   #0,d3                   ; moved flag
        btst    #DIR_LEFT,d2
        beq.s   .mv_r
        add.w   d4,p1_sub_x             ; smooth fixed-point accumulator
        moveq   #0,d0
        move.b  p1_sub_x(pc),d0
        clr.b   p1_sub_x
        sub.w   d0,p1_x
        tst.w   p1_facing
        bne.s   .mv_l_ok
        move.w  #6,p1_turn_grace        ; 6-frame grace for Back Elbow Smash
.mv_l_ok:
        move.w  #1,p1_facing
        moveq   #1,d3
        bra.s   .mv_y
.mv_r:  btst    #DIR_RIGHT,d2
        beq.s   .mv_y
        add.w   d4,p1_sub_x
        moveq   #0,d0
        move.b  p1_sub_x(pc),d0
        clr.b   p1_sub_x
        add.w   d0,p1_x
        tst.w   p1_facing
        beq.s   .mv_r_ok
        move.w  #6,p1_turn_grace        ; 6-frame grace for Back Elbow Smash
.mv_r_ok:
        clr.w   p1_facing
        moveq   #1,d3
.mv_y:  btst    #DIR_UP,d2
        beq.s   .mv_d
        add.w   d5,p1_sub_y             ; 2:1 isometric street ratio
        moveq   #0,d0
        move.b  p1_sub_y(pc),d0
        clr.b   p1_sub_y
        sub.w   d0,p1_y
        moveq   #1,d3
        bra.s   .mv_done
.mv_d:  btst    #DIR_DOWN,d2
        beq.s   .mv_done
        add.w   d5,p1_sub_y
        moveq   #0,d0
        move.b  p1_sub_y(pc),d0
        clr.b   p1_sub_y
        add.w   d0,p1_y
        moveq   #1,d3
.mv_done:
        ; Fast-path: completely idle grounded player on non-conveyor mission skips col3d
        tst.w   d3
        bne.s   .mv_col
        tst.w   p1_z
        bne.s   .mv_col
        tst.w   p1_elev
        beq.s   .mv_col
        move.w  p1_y(pc),d0
        cmp.w   p1_prev_y(pc),d0
        bne.s   .mv_col
        cmpi.w  #1,cur_mission
        bne.w   .set_idle
.mv_col:
        ; Exact arcade 3D prism collision (21j-4.23 $41a7-$449a)
        ; Apply player delta in 3D space (sync using p1_prev_y, then add delta from old p1_y!)
        move.w  d3,-(a7)
        move.w  p1_x(pc),d4             ; save desired new p1_x
        move.w  p1_y(pc),d5             ; save desired new p1_y
        move.w  p1_prev_y(pc),d0
        beq.s   .mv_sy0
        move.w  d5,d1
        sub.w   d0,d1
        bpl.s   .mv_sya
        neg.w   d1
.mv_sya:
        cmpi.w  #16,d1                  ; only treat small delta as walking (not teleport/respawn!)
        bgt.s   .mv_sy0
        move.w  d0,p1_y
.mv_sy0:
        jsr     col3d_sync_player       ; d0=oldX, d1=oldY_depth, d2=Z_abs, a4=hdr
        move.w  d4,d0                   ; apply new X
        move.w  10(a4),d1               ; C_proj
        sub.w   d5,d1
        sub.w   p1_elev(pc),d1          ; new Y_depth
        moveq   #0,d3                   ; vz = 0 (walking)
        jsr     col3d_resolve
        jsr     col3d_writeback_player
        move.w  (a7)+,d3

        ; Conveyor belt push (+1 px right every other tick on PR_TYPE=9!)
        cmpi.w  #9,col3d_floor_type
        bne.s   .mv_ncv
        btst    #0,wp_grav_tick+1
        beq.s   .mv_ncv
        addq.w  #1,p1_x
.mv_ncv:
        ; Pit / river trigger (PR_TYPE=4/5)
        cmpi.w  #4,col3d_trig
        beq.s   .mv_pit
        cmpi.w  #5,col3d_trig
        bne.s   .mv_clchk
.mv_pit:
        bsr.w   player_pit_fall
        bra.w   pu_done
.mv_clchk:
        ; Climb UP trigger (ladders=1, M2 fence=2, M3 cliff=3)
        move.b  p1_dir(pc),d2
        btst    #DIR_UP,d2
        beq.s   .mv_cldn
        tst.w   col3d_climb_type
        beq.s   .mv_cldn
        cmpi.w  #WPN_BARREL,p1_weapon
        beq.s   .mv_cldn
        cmpi.w  #WPN_CRATE,p1_weapon
        beq.s   .mv_cldn
        cmpi.w  #WPN_BOULDER,p1_weapon
        beq.s   .mv_cldn
        cmpi.w  #1,col3d_climb_type
        bne.s   .mv_clns
        move.w  col3d_climb_x(pc),p1_x
.mv_clns:
        move.w  col3d_climb_top(pc),p1_climb_top
        move.w  col3d_climb_type(pc),p1_climb_type
        move.w  #PST_CLIMB,p1_state
        clr.w   p1_timer
        bra.w   pu_done
.mv_cldn:
        ; Climb DOWN trigger (PR_TYPE=15 top-of-ladder strip)
        btst    #DIR_DOWN,d2
        beq.w   .mv_gnd
        tst.w   col3d_top_climb
        beq.w   .mv_gnd
        cmpi.w  #WPN_BARREL,p1_weapon
        beq.w   .mv_gnd
        cmpi.w  #WPN_CRATE,p1_weapon
        beq.w   .mv_gnd
        cmpi.w  #WPN_BOULDER,p1_weapon
        beq.w   .mv_gnd
        move.w  p1_elev(pc),p1_climb_top
        moveq   #1,d0                   ; default = ladder
        cmpi.w  #1,cur_mission
        bne.s   .mvd_m3
        cmpi.w  #220,p1_x
        bge.s   .mvd_t
        moveq   #2,d0                   ; M2 green chain-link fence (PR_TYPE=2)
        bra.s   .mvd_t
.mvd_m3:
        cmpi.w  #2,cur_mission
        bne.s   .mvd_t
        moveq   #3,d0                   ; M3 cliff (PR_TYPE=3)
.mvd_t: move.w  d0,p1_climb_type
        subq.w  #4,p1_elev
        addq.w  #4,p1_y
        move.w  p1_y(pc),p1_prev_y
        move.w  #PST_CLIMB,p1_state
        clr.w   p1_timer
        bra.w   pu_done
.mv_gnd:
        ; Walked off ANY ledge or pit edge -> smooth gravity fall!
        tst.w   col3d_grounded
        bne.s   .mv_no_drop
        clr.w   p1_vz
        clr.w   p1_vx
        move.w  #PST_JUMP,p1_state
        clr.w   p1_timer
        bra.w   pu_done
.mv_no_drop:
        tst.w   d3
        beq.s   .set_idle
        move.w  #PST_WALK,p1_state
        addq.w  #1,p1_anim
        ; Check proximity to any STUNNED enemy -> snap into TRUE HAIR-GRAB LOCK!
        cmpi.w  #WPN_BARREL,p1_weapon
        beq.w   pu_done
        cmpi.w  #WPN_CRATE,p1_weapon
        beq.w   pu_done
        cmpi.w  #WPN_BOULDER,p1_weapon
        beq.w   pu_done
        bsr.w   player_try_grab
        bra.w   pu_done
.set_idle:
        move.w  #PST_IDLE,p1_state
        clr.w   p1_anim
        bra.w   pu_done

; --- LIFT HEAVY OIL DRUM OVERHEAD (exact arcade 3-frame 12-tick sequence: f71->f72->f73!) ---
pu_lift:
        addq.w  #1,p1_timer
        cmpi.w  #12,p1_timer
        blo.w   pu_done
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done

; --- ONE-KNEE CROUCH PICKUP (exact arcade 8-tick f16 state $0d for Bat/Whip/Knife!) ---
pu_pickup:
        move.w  p1_pick_slot(pc),d0
        bmi.s   .pk_abt
        lsl.w   #4,d0                   ; * WP_SIZE (16)
        lea     weapons,a0
        adda.w  d0,a0
        cmpi.w  #1,WP_ACTIVE(a0)        ; still unclaimed on the ground?
        bne.s   .pk_abt
        addq.w  #1,p1_timer
        cmpi.w  #8,p1_timer
        blo.w   pu_done
        ; Tick 8: attach weapon cleanly!
        clr.w   WP_ACTIVE(a0)
        move.w  WP_TYPE(a0),p1_weapon
        move.w  WP_USES(a0),p1_weapon_uses
        move.w  #-1,p1_pick_slot
        move.b  #$ff,hud_dirty_flag
        moveq   #SFX_PICKUP,d0
        bsr.w   audio_play_sfx_idx
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done
.pk_abt:
        move.w  #-1,p1_pick_slot
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done

; --- TOSS HEAVY OIL DRUM OR THROW KNIFE ---
pu_toss:
        addq.w  #1,p1_timer
        move.w  p1_timer(pc),d0
        cmpi.w  #4,d0
        bne.s   .pt_end
        cmpi.w  #WPN_KNIFE,p1_weapon
        bne.s   .pt_dy
        bsr.w   weapon_player_throw_knife
        bra.w   pu_done
.pt_dy: cmpi.w  #WPN_DYNAMITE,p1_weapon
        bne.s   .pt_br
        bsr.w   weapon_player_throw_dynamite
        bra.w   pu_done
.pt_br: bsr.w   weapon_throw_barrel
        bra.w   pu_done
.pt_end:
        cmpi.w  #14,d0
        blo.w   pu_done
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done

; --- Try to grab nearby STUNNED enemy ---
player_try_grab:
        lea     enemies,a0
        moveq   #MAX_ENEMIES-1,d4
        moveq   #0,d5                   ; slot index
.tg_lp: tst.w   EN_ACTIVE(a0)
        beq.w   .tg_nxt
        move.w  EN_ON_LEDGE(a0),d0
        cmp.w   p1_on_ledge(pc),d0      ; must be on same elevation plane!
        bne.w   .tg_nxt
        cmpi.w  #ETYPE_ABOBO,EN_TYPE(a0) ; Abobo / Black Abobo / Green Abobo / Linda cannot be hair-grabbed!
        beq.w   .tg_nxt
        cmpi.w  #ETYPE_ABOBO_BLK,EN_TYPE(a0)
        beq.w   .tg_nxt
        cmpi.w  #ETYPE_ABOBO_GRN,EN_TYPE(a0)
        beq.w   .tg_nxt
        cmpi.w  #ETYPE_LINDA,EN_TYPE(a0)
        beq.w   .tg_nxt
        cmpi.w  #EST_STUNNED,EN_STATE(a0)
        bne.w   .tg_nxt
        move.w  EN_X(a0),d0
        sub.w   p1_x(pc),d0
        bpl.s   .tg_ax
        neg.w   d0
.tg_ax: cmpi.w  #26,d0
        bgt.w   .tg_nxt
        move.w  EN_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .tg_ay
        neg.w   d1
.tg_ay: cmpi.w  #14,d1
        bgt.w   .tg_nxt
        ; SNAP INTO HAIR-GRAB LOCK!
        move.w  #PST_GRAB,p1_state
        clr.w   p1_timer
        clr.w   p1_knee_cnt
        move.w  d5,p1_grab_slot
        move.w  #EST_HELD,EN_STATE(a0)
        move.w  #160,EN_TIMER(a0)
        move.w  p1_y(pc),EN_Y(a0)
        clr.w   EN_Z(a0)
        ; Face enemy & lock both fighters on the EXACT shared arcade MCU origin!
        move.w  EN_X(a0),d0
        cmp.w   p1_x(pc),d0
        blt.s   .tg_fl
        clr.w   p1_facing
        move.w  p1_x(pc),EN_X(a0)
        clr.w   EN_FACING(a0)
        bra.s   .tg_sfx
.tg_fl: move.w  #1,p1_facing
        move.w  p1_x(pc),EN_X(a0)
        move.w  #1,EN_FACING(a0)
.tg_sfx:
        moveq   #SFX_HIT,d0
        bsr.w   audio_play_sfx_idx
        rts
.tg_nxt:
        lea     EN_SIZE(a0),a0
        addq.w  #1,d5
        dbra    d4,.tg_lp
        rts

; --- PUNCH (3-hit combo: jab -> cross -> uppercut knockdown!) ---
pu_punch:
        addq.w  #1,p1_timer
        move.w  p1_timer(pc),d0
        ; 4-frame Z+X chord forgiveness: Jump pressed right after Punch -> Back Elbow!
        cmpi.w  #4,d0
        bhi.s   .pp_no_el
        btst    #BTN_JUMP,p1_btn_edge
        beq.s   .pp_no_el
        move.w  #PST_ELBOW,p1_state
        clr.w   p1_timer
        addq.w  #1,p1_swing_id
        moveq   #SFX_ELBOW,d0
        bsr.w   audio_play_sfx_idx
        bra.w   pu_done
.pp_no_el:
        cmpi.w  #6,d0
        bne.s   .pp_end
        ; Hit frame! (Check held weapon first: Bat / Whip)
        tst.w   p1_weapon
        beq.s   .pp_bare
        cmpi.w  #WPN_BAT,p1_weapon
        bne.s   .pp_whip
        moveq   #52,d0
        moveq   #22,d1
        moveq   #1,d2
        bra.s   .pp_wpn_hit
.pp_whip:
        moveq   #64,d0
        moveq   #20,d1
        moveq   #1,d2
.pp_wpn_hit:
        bsr.w   player_check_hit
        subq.w  #1,p1_weapon_uses
        bgt.w   pu_done
        clr.w   p1_weapon
        move.b  #$ff,hud_dirty_flag
        bra.w   pu_done
.pp_bare:
        moveq   #36,d0                  ; reach
        moveq   #10,d1                  ; jab/cross damage
        moveq   #0,d2                   ; knockdown flag
        cmpi.w  #2,p1_combo
        blt.s   .pp_hit
        moveq   #16,d1                  ; uppercut finisher
        moveq   #1,d2                   ; knockdown!
.pp_hit:
        bsr.w   player_check_hit
        bra.w   pu_done
.pp_end:
        cmpi.w  #15,d0
        blo.w   pu_done
        addq.w  #1,p1_combo
        cmpi.w  #3,p1_combo
        blo.s   .pp_idle
        clr.w   p1_combo
.pp_idle:
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done

; --- KICK (2-hit combo: front kick -> high roundhouse knockdown!) ---
pu_kick:
        addq.w  #1,p1_timer
        move.w  p1_timer(pc),d0
        cmpi.w  #6,d0
        bne.s   .pk_h7
        bsr.w   weapon_try_kick         ; arcade $977e: kick resting crate/drum/boulder sliding forward!
        bra.w   pu_done
.pk_h7: cmpi.w  #7,d0
        bne.s   .pk_end
        moveq   #42,d0                  ; longer reach!
        tst.w   p1_kick_combo
        bne.s   .pk_hi
        moveq   #10,d1                  ; front kick damage
        moveq   #0,d2                   ; no knockdown on hit 1
        bra.s   .pk_hit
.pk_hi: moveq   #16,d1                  ; high roundhouse damage
        moveq   #1,d2                   ; knockdown finisher!
.pk_hit:
        bsr.w   player_check_hit
        bra.w   pu_done
.pk_end:
        cmpi.w  #18,d0
        blo.w   pu_done
        eori.w  #1,p1_kick_combo
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        clr.w   p1_combo
        bra.w   pu_done

; --- HEADBUTT (double-tap Left/Right: lunging knockback!) ---
pu_headbutt:
        addq.w  #1,p1_timer
        move.w  p1_timer(pc),d0
        cmpi.w  #10,d0
        bhi.s   .ph_nl
        tst.w   p1_facing
        bne.s   .ph_l
        addq.w  #3,p1_x
        bra.s   .ph_cl
.ph_l:  subq.w  #3,p1_x
.ph_cl: move.w  d0,-(a7)
        jsr     col3d_sync_player
        move.w  p1_x(pc),d0
        moveq   #0,d3
        jsr     col3d_resolve
        jsr     col3d_writeback_player
        move.w  (a7)+,d0
        cmpi.w  #4,col3d_trig
        beq.s   .ph_pit
        cmpi.w  #5,col3d_trig
        bne.s   .ph_nl
.ph_pit:
        bsr.w   player_pit_fall
        bra.w   pu_done
.ph_nl: cmpi.w  #5,d0
        bne.s   .ph_end
        moveq   #36,d0
        moveq   #16,d1
        moveq   #1,d2
        bsr.w   player_check_hit
        bra.w   pu_done
.ph_end:
        cmpi.w  #15,d0
        blo.w   pu_done
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done

; --- ELBOW SMASH (rear attack, high damage + instant knockdown!) ---
pu_elbow:
        addq.w  #1,p1_timer
        move.w  p1_timer(pc),d0
        cmpi.w  #6,d0
        bne.s   .pe_end
        ; Elbow strikes behind Billy!
        eori.w  #1,p1_facing
        moveq   #36,d0
        moveq   #18,d1
        moveq   #1,d2
        bsr.w   player_check_hit
        eori.w  #1,p1_facing
        bra.w   pu_done
.pe_end:
        cmpi.w  #16,d0
        blo.w   pu_done
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done

; --- JUMP / JUMPKICK ---
pu_jump:
        move.b  p1_btn_edge(pc),d1
        ; 4-frame Z+X chord forgiveness: Punch pressed right after Jump -> grounded Back Elbow!
        cmpi.w  #4,p1_timer
        bhi.s   .pj_no_el
        btst    #BTN_PUNCH,d1
        beq.s   .pj_no_el
        clr.w   p1_z
        clr.w   p1_vz
        move.w  #PST_ELBOW,p1_state
        clr.w   p1_timer
        addq.w  #1,p1_swing_id
        moveq   #SFX_ELBOW,d0
        bsr.w   audio_play_sfx_idx
        bra.w   pu_done
.pj_no_el:
        btst    #BTN_KICK,d1
        bne.s   .start_jk
        btst    #BTN_PUNCH,d1
        beq.s   jp_phys
.start_jk:
        move.w  #PST_JUMPKICK,p1_state
        addq.w  #1,p1_swing_id
        moveq   #SFX_KICK,d0
        bsr.w   audio_play_sfx_idx
        bra.s   jp_phys
pu_jumpkick:
        moveq   #38,d0
        moveq   #16,d1
        moveq   #1,d2
        bsr.w   player_check_hit
jp_phys:
        jsr     col3d_sync_player       ; d0=X, d1=Y_depth, d2=Z_abs, a4=hdr
        add.w   p1_vx(pc),d0
        add.w   p1_vz(pc),d2
        addq.w  #1,p1_timer
        btst    #0,p1_timer+1
        beq.s   .jp_chk
        subq.w  #1,p1_vz
.jp_chk:
        move.w  p1_vz(pc),d3
        jsr     col3d_resolve
        move.w  d2,d4                   ; save Z_abs for pit_z_min test
        jsr     col3d_writeback_player
        cmpi.w  #4,col3d_trig
        beq.s   .jp_pit
        cmpi.w  #5,col3d_trig
        beq.s   .jp_pit
        cmp.w   12(a4),d4               ; Z_abs <= pit_z_min?
        ble.s   .jp_pit
        tst.w   col3d_grounded
        beq.w   pu_done
        tst.w   p1_vz
        bgt.w   pu_done
        clr.w   p1_z
        clr.w   p1_vz
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done
.jp_pit:
        bsr.w   player_pit_fall
        bra.w   pu_done

; --- CLIMB (3D arcade ladders, M2 chain-link fence & M3 cliff!) ---
pu_climb:
        move.b  p1_btn_edge(pc),d1
        btst    #BTN_JUMP,d1
        beq.s   .pc_nj
        clr.w   p1_vz
        clr.w   p1_vx
        move.w  #PST_JUMP,p1_state
        clr.w   p1_timer
        bra.w   pu_done
.pc_nj: move.b  p1_dir(pc),d2
        ; Authentic arcade horizontal scoot on M2 fence (type 2) & M3 cliff (type 3)
        ; (21j-1.26 $8dbb-$8dd0: ladders type 1 lock X; fence/cliff allow L/R!)
        move.w  p1_climb_type(pc),d0
        cmpi.w  #2,d0
        beq.s   .pc_sc_f
        cmpi.w  #3,d0
        bne.s   .pc_up
        move.w  #2484,d3                ; M3 cliff prism $6b82 [2480, 2528)
        move.w  #2524,d4
        bra.s   .pc_sc
.pc_sc_f:
        move.w  #68,d3                  ; M2 fence prism $5726 [64, 192)
        move.w  #188,d4
.pc_sc: btst    #DIR_LEFT,d2
        beq.s   .pc_scr
        cmp.w   p1_x(pc),d3
        bge.s   .pc_up
        subq.w  #1,p1_x
        addq.w  #1,p1_anim
        bra.s   .pc_up
.pc_scr:
        btst    #DIR_RIGHT,d2
        beq.s   .pc_up
        cmp.w   p1_x(pc),d4
        ble.s   .pc_up
        addq.w  #1,p1_x
        addq.w  #1,p1_anim
.pc_up: btst    #DIR_UP,d2
        beq.s   .pc_dn
        addq.w  #1,p1_elev
        subq.w  #1,p1_y
        move.w  p1_y(pc),p1_prev_y
        addq.w  #1,p1_anim
        move.w  p1_climb_top(pc),d0
        cmp.w   p1_elev(pc),d0
        bgt.w   pu_done
        move.w  d0,p1_elev
        subq.w  #6,p1_y                 ; step +6 Y_depth onto top ledge/catwalk
        move.w  p1_y(pc),p1_prev_y
        jsr     col3d_get_hdr
        move.w  p1_elev(pc),d0
        cmp.w   14(a4),d0
        blt.s   .pc_nl
        move.w  #1,p1_on_ledge
        bra.s   .pc_fin
.pc_nl: clr.w   p1_on_ledge
.pc_fin:
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done
.pc_dn: btst    #DIR_DOWN,d2
        beq.w   pu_done
        subq.w  #1,p1_elev
        addq.w  #1,p1_y
        move.w  p1_y(pc),p1_prev_y
        addq.w  #1,p1_anim
        jsr     col3d_sync_player
        moveq   #0,d3
        jsr     col3d_resolve
        cmp.w   12(a4),d2
        ble.s   .pc_pit
        tst.w   col3d_grounded
        beq.w   pu_done
        jsr     col3d_writeback_player
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done
.pc_pit:
        bsr.w   player_pit_fall
        bra.w   pu_done

; Mission-aware ledge helpers (preserve d2-d5/a0-a2)
get_ledge_exit_y:
        move.w  #LEDGE_EXIT_Y,d0
        cmpi.w  #1,cur_mission
        beq.s   .gle_m2
        cmpi.w  #2,cur_mission
        beq.s   .gle_m3
        rts
.gle_m2:
        move.w  #M2_LEDGE_EXIT_Y,d0
        rts
.gle_m3:
        move.w  #M3_LEDGE_EXIT_Y,d0
        rts

get_ledge_max_y:
        move.w  #LEDGE_MAX_Y,d0
        cmpi.w  #1,cur_mission
        beq.s   .glm_m2
        cmpi.w  #2,cur_mission
        beq.s   .glm_m3
        rts
.glm_m2:
        move.w  #M2_LEDGE_MAX_Y,d0
        rts
.glm_m3:
        move.w  #M3_LEDGE_MAX_Y,d0
        rts

get_ledge_min_y:
        move.w  #LEDGE_MIN_Y,d0
        cmpi.w  #1,cur_mission
        beq.s   .gln_m2
        cmpi.w  #2,cur_mission
        beq.s   .gln_m3
        rts
.gln_m2:
        move.w  #M2_LEDGE_MIN_Y,d0
        rts
.gln_m3:
        move.w  #M3_LEDGE_MIN_Y,d0
        rts

; Check if p1_x is within active mission upper ledge X span -> Z=0 if inside
check_on_ledge_x:
        cmpi.w  #1,cur_mission
        beq.s   .col_m2
        cmpi.w  #2,cur_mission
        beq.s   .col_m3
        cmpi.w  #LEDGE_MIN_X,p1_x
        blt.s   .col_no
        cmpi.w  #LEDGE_MAX_X,p1_x
        bgt.s   .col_no
        moveq   #1,d0
        rts
.col_m2:
        cmpi.w  #M2_LEDGE_MIN_X,p1_x
        blt.s   .col_no
        cmpi.w  #M2_LEDGE_MAX_X,p1_x
        bgt.s   .col_no
        moveq   #1,d0
        rts
.col_m3:
        cmpi.w  #M3_LEDGE_MIN_X,p1_x
        blt.s   .col_no
        cmpi.w  #M3_LEDGE_MAX_X,p1_x
        bgt.s   .col_no
        moveq   #1,d0
        rts
.col_no:
        moveq   #0,d0
        rts

; Check if p1_x is within 12..16 px of an active mission ladder -> d0.w=ladder_x, Z=0 if yes
check_near_ladder:
        cmpi.w  #1,cur_mission
        beq.s   .nl_m2
        cmpi.w  #2,cur_mission
        beq.s   .nl_m3
        move.w  p1_x(pc),d0
        subi.w  #LAD1_X,d0
        bpl.s   .nl1
        neg.w   d0
.nl1:   cmpi.w  #12,d0
        bgt.s   .nl_2
        move.w  #LAD1_X,d0
        rts
.nl_2:  move.w  p1_x(pc),d0
        subi.w  #LAD2_X,d0
        bpl.s   .nl2
        neg.w   d0
.nl2:   cmpi.w  #12,d0
        bgt.s   .nl_no
        move.w  #LAD2_X,d0
        rts
.nl_m2: move.w  p1_x(pc),d0
        subi.w  #M2_LAD_X,d0
        bpl.s   .nl3
        neg.w   d0
.nl3:   cmpi.w  #14,d0
        bgt.s   .nl_no
        move.w  #M2_LAD_X,d0
        rts
.nl_m3: move.w  p1_x(pc),d0
        subi.w  #M3_LAD_X,d0
        bpl.s   .nl4
        neg.w   d0
.nl4:   cmpi.w  #16,d0
        bgt.s   .nl_no
        move.w  #M3_LAD_X,d0
        rts
.nl_no: moveq   #0,d0
        rts

; Instant pit fall hazard for player (M2 middle deck drop-off, M3 broken bridge/steel bridge!)
player_pit_fall:
        bsr.w   release_grabbed
        move.w  #-1,p1_pick_slot
        moveq   #SFX_DEATH_M,d0
        bsr.w   audio_play_sfx_idx
        tst.w   p1_lives
        beq.w   .ppf_go
        subq.w  #1,p1_lives
        move.w  #100,p1_hp
        clr.w   p1_weapon
        clr.w   p1_weapon_uses
        cmpi.w  #2,cur_mission
        bne.s   .ppf_m2
        move.w  p1_x(pc),d0
        subi.w  #48,d0
        move.w  cam_x(pc),d1
        addi.w  #32,d1
        cmp.w   d1,d0
        bge.s   .ppf_m3x
        move.w  d1,d0
.ppf_m3x:
        ; Keep M3 broken bridge gap respawns (960..1080) safely on the left wooden bridge!
        cmpi.w  #960,d0
        blt.s   .ppf_m3s
        cmpi.w  #1080,d0
        bgt.s   .ppf_m3s
        move.w  #970,d0
.ppf_m3s:
        move.w  d0,p1_x
        move.w  #212,p1_y
        cmpi.w  #1800,d0
        blt.s   .ppf_st
        move.w  #316,p1_y
        bra.s   .ppf_st
.ppf_m2:
        cmpi.w  #480,p1_x
        bge.s   .ppf_m2d
        move.w  cam_x(pc),d0
        addi.w  #80,d0
        cmpi.w  #80,d0
        bge.s   .ppf_m2x
        move.w  #80,d0
.ppf_m2x:
        cmpi.w  #160,d0
        ble.s   .ppf_m2s
        move.w  #160,d0
.ppf_m2s:
        move.w  d0,p1_x
        move.w  #504,p1_y
        bra.s   .ppf_st
.ppf_m2d:
        move.w  #740,p1_x
        move.w  #320,p1_y
.ppf_st:
        clr.w   p1_z
        clr.w   p1_vx
        clr.w   p1_vz
        clr.w   p1_on_ledge
        clr.w   p1_elev
        move.w  p1_y(pc),p1_prev_y
        clr.w   p1_climb_top
        clr.w   p1_climb_type
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        move.w  #60,p1_invuln
        move.b  #$ff,hud_dirty_flag
        rts
.ppf_go:
        clr.w   p1_active
        clr.w   p1_hp
        move.w  #PST_IDLE,p1_state
        move.b  #$ff,hud_dirty_flag
        tst.w   p2_active
        bne.s   .ppf_r
        move.w  #MODE_GAMEOVER,game_mode
        move.w  #BANNER_GAMEOVER,banner_type
        clr.w   end_timer
.ppf_r: rts

; --- HAIR-GRAB LOCK (hold enemy, Z/C=Knee Bash, Opp+Z/C or 3rd Knee=Throw!) ---
pu_grab:
        ; Verify held enemy is still valid
        bsr.w   get_grabbed_enemy       ; returns a0 or 0
        beq.w   .pg_rel
        addq.w  #1,p1_timer
        cmpi.w  #140,p1_timer
        bge.w   .pg_rel
        move.b  p1_btn_edge(pc),d1
        btst    #BTN_PUNCH,d1
        bne.s   .pg_act
        btst    #BTN_KICK,d1
        beq.w   pu_done
.pg_act:
        ; Opposite dir held or already kneed twice -> SHOULDER THROW!
        cmpi.w  #2,p1_knee_cnt
        bge.w   .pg_throw
        move.b  p1_dir(pc),d2
        tst.w   p1_facing
        bne.s   .pg_chk_r
        btst    #DIR_LEFT,d2
        bne.w   .pg_throw
        bra.s   .pg_knee
.pg_chk_r:
        btst    #DIR_RIGHT,d2
        bne.w   .pg_throw
.pg_knee:
        move.w  #PST_KNEE,p1_state
        clr.w   p1_timer
        addq.w  #1,p1_knee_cnt
        moveq   #SFX_HIT_HEAVY,d0
        bsr.w   audio_play_sfx_idx
        ; Deal knee bash damage immediately
        subi.w  #14,EN_HP(a0)
        addi.l  #100,p1_score
        move.b  #$ff,hud_dirty_flag
        move.w  p1_x(pc),d0
        tst.w   p1_facing
        beq.s   .pg_spxr
        subi.w  #22,d0
        bra.s   .pg_spx
.pg_spxr:
        addi.w  #22,d0
.pg_spx:
        move.w  d0,spark_x
        move.w  EN_Y(a0),d0
        subi.w  #32,d0
        move.w  d0,spark_y
        move.w  #6,spark_timer
        move.w  #3,hitstop_frames
        tst.w   EN_HP(a0)
        ble.s   .pg_ko
        bra.w   pu_done
.pg_ko:
        ; Separate from shared MCU origin before knockback launch
        tst.w   p1_facing
        beq.s   .pg_kor
        subi.w  #26,EN_X(a0)
        bra.s   .pg_kod
.pg_kor:
        addi.w  #26,EN_X(a0)
.pg_kod:
        move.w  #EST_KNOCKBACK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        move.w  #7,EN_VZ(a0)
        move.w  #3,EN_VX(a0)
        tst.w   p1_facing
        beq.s   .pg_kof
        neg.w   EN_VX(a0)
.pg_kof:
        move.w  #PST_IDLE,p1_state
        move.w  #-1,p1_grab_slot
        move.w  #-1,p1_pick_slot
        moveq   #SFX_DEATH_M,d0
        cmpi.w  #ETYPE_LINDA,EN_TYPE(a0)
        bne.s   .pg_kos
        moveq   #SFX_DEATH_F,d0
.pg_kos:
        bsr.w   audio_play_sfx_idx
        bra.w   pu_done
.pg_throw:
        move.w  #PST_THROW,p1_state
        clr.w   p1_timer
        move.w  #EST_THROWN,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        ; Launch from grabbed position cleanly up and over Billy's shoulder!
        tst.w   p1_facing
        beq.s   .pg_tor
        subi.w  #16,EN_X(a0)
        bra.s   .pg_toz
.pg_tor:
        addi.w  #16,EN_X(a0)
.pg_toz:
        move.w  #24,EN_Z(a0)
        move.w  #10,EN_VZ(a0)
        ; Launch OVER Billy's shoulder (opposite Billy's facing!)
        move.w  #-4,EN_VX(a0)
        tst.w   p1_facing
        beq.s   .pg_ts
        move.w  #4,EN_VX(a0)
.pg_ts: moveq   #SFX_HIT_HEAVY,d0
        bsr.w   audio_play_sfx_idx
        subi.w  #20,EN_HP(a0)
        addi.l  #250,p1_score
        bset.b  #0,hud_dirty_flag
        bra.w   pu_done
.pg_rel:
        bsr.w   release_grabbed
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done

pu_knee:
        addq.w  #1,p1_timer
        cmpi.w  #12,p1_timer
        blo.w   pu_done
        move.w  #PST_GRAB,p1_state
        clr.w   p1_timer
        bra.w   pu_done

pu_throw:
        addq.w  #1,p1_timer
        cmpi.w  #22,p1_timer
        blo.w   pu_done
        move.w  #-1,p1_grab_slot
        move.w  #-1,p1_pick_slot
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done

; --- HURT / KNOCKBACK / LYING / GETUP ---
pu_hurt:
        ; Belt-and-suspenders gravity: Billy can never remain floating in PST_HURT
        tst.w   p1_z
        ble.s   .ph_z0
        subq.w  #2,p1_z
        bpl.s   .ph_z0
        clr.w   p1_z
.ph_z0: addq.w  #1,p1_timer
        cmpi.w  #14,p1_timer
        blo.w   pu_done
        clr.w   p1_z
        clr.w   p1_vz
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done

pu_knockback:
        jsr     col3d_sync_player       ; d0=X, d1=Y_depth, d2=Z_abs, a4=hdr
        add.w   p1_vx(pc),d0
        add.w   p1_vz(pc),d2
        addq.w  #1,p1_timer
        btst    #0,p1_timer+1
        beq.s   .kb_chk
        subq.w  #1,p1_vz
.kb_chk:
        move.w  p1_vz(pc),d3
        jsr     col3d_resolve
        move.w  d2,d4
        jsr     col3d_writeback_player
        cmpi.w  #4,col3d_trig
        beq.s   .kb_pit
        cmpi.w  #5,col3d_trig
        beq.s   .kb_pit
        cmp.w   12(a4),d4
        ble.s   .kb_pit
        tst.w   col3d_grounded
        beq.w   pu_done
        tst.w   p1_vz
        bgt.w   pu_done
        clr.w   p1_z
        clr.w   p1_vz
        bra.s   .kb_lnd
.kb_pit:
        bsr.w   player_pit_fall
        bra.w   pu_done
.kb_lnd:
        ; Drop held weapon when knocked down!
        tst.w   p1_weapon
        beq.s   .pl_nwp
        move.w  p1_weapon(pc),d0
        move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_weapon_uses(pc),d3
        bsr.w   weapon_spawn
        clr.w   p1_weapon
        clr.w   p1_weapon_uses
        move.b  #$ff,hud_dirty_flag
.pl_nwp:
        move.w  #PST_LYING,p1_state
        clr.w   p1_timer
        bra.w   pu_done

pu_lying:
        addq.w  #1,p1_timer
        cmpi.w  #36,p1_timer
        blo.w   pu_done
        tst.w   p1_hp
        bgt.s   .pl_up
        ; Out of HP: spend a spare life if available, else deactivate brother (or GAME OVER if both out!)
        tst.w   p1_lives
        beq.s   .pl_go
        subq.w  #1,p1_lives
        move.w  #100,p1_hp
        move.b  #$ff,hud_dirty_flag
        bra.s   .pl_up
.pl_go: bsr.w   release_grabbed
        clr.w   p1_active
        clr.w   p1_hp
        move.w  #PST_IDLE,p1_state
        move.b  #$ff,hud_dirty_flag
        tst.w   p2_active               ; surviving brother keeps the mission alive!
        bne.w   pu_done
        move.w  #MODE_GAMEOVER,game_mode
        move.w  #BANNER_GAMEOVER,banner_type
        clr.w   end_timer
        bra.w   pu_done
.pl_up: move.w  #PST_GETUP,p1_state
        clr.w   p1_timer
        move.w  #50,p1_invuln           ; brief i-frames on wake-up
        bra.w   pu_done

pu_getup:
        addq.w  #1,p1_timer
        cmpi.w  #12,p1_timer
        blo.w   pu_done
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
pu_done:
        movem.l (a7)+,d0-d5/a0-a1
        rts

; Helper: returns grabbed enemy ptr in a0 (Z=1 if invalid/none)
get_grabbed_enemy:
        move.w  p1_grab_slot(pc),d0
        bmi.s   .gg_no
        cmpi.w  #MAX_ENEMIES,d0
        bge.s   .gg_no
        mulu.w  #EN_SIZE,d0
        lea     enemies,a0
        adda.w  d0,a0
        tst.w   EN_ACTIVE(a0)
        beq.s   .gg_no
        cmpi.w  #EST_HELD,EN_STATE(a0)
        bne.s   .gg_no
        moveq   #1,d0                   ; Z=0
        rts
.gg_no: suba.l  a0,a0
        moveq   #0,d0                   ; Z=1
        rts

release_grabbed:
        movem.l d0/a0,-(a7)
        bsr.s   get_grabbed_enemy
        beq.s   .rg_clr
        move.w  #EST_WALK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        tst.w   EN_FACING(a0)
        beq.s   .rg_sr
        subi.w  #26,EN_X(a0)
        bra.s   .rg_clr
.rg_sr: addi.w  #26,EN_X(a0)
.rg_clr:
        move.w  #-1,p1_grab_slot
        move.w  #-1,p1_pick_slot
        movem.l (a7)+,d0/a0
        rts

; Check Billy attack hitbox against all active enemies
; In: d0.w=reach, d1.w=damage, d2.w=knockdown(0/1)
player_check_hit:
        movem.l d3-d6/a0/a2,-(a7)
        move.w  d0,d3                   ; reach
        move.w  d1,d4                   ; dmg
        move.w  d2,d5                   ; kd
        lea     enemies,a0
        lea     en_seek_wpn,a2
        moveq   #MAX_ENEMIES-1,d6
.ch_lp: tst.w   EN_ACTIVE(a0)
        beq.w   .ch_nxt
        move.w  EN_STATE(a0),d0
        cmpi.w  #EST_DOOR_EXIT,d0       ; don't allow punching Linda through the half-open door!
        bne.s   .ch_st0
        cmpi.w  #184,EN_Y(a0)
        blt.w   .ch_nxt
        bra.s   .ch_st_elev
.ch_st0:
        cmpi.w  #EST_WALL_EXIT,d0       ; don't allow punching Abobo behind the intact/exploding wall!
        bne.s   .ch_st1
        cmpi.w  #184,EN_Y(a0)
        blt.w   .ch_nxt
        bra.s   .ch_st_elev
.ch_st1:
        cmpi.w  #EST_CLIMB,d0           ; allow knocking climbing enemies off the ladder!
        beq.s   .ch_st_ok
        cmpi.w  #EST_JUMPKICK,d0        ; allow anti-air hits on jump-kicking enemies!
        beq.s   .ch_st_elev
        cmpi.w  #EST_PICKUP,d0          ; allow interrupting enemy crouch pickup!
        beq.s   .ch_st_elev
        cmpi.w  #EST_LIFT,d0            ; allow interrupting enemy barrel lift!
        beq.s   .ch_st_elev
        cmpi.w  #EST_KNOCKBACK,d0       ; never interrupt airborne KNOCKBACK/LYING/GETUP (prevents floating enemies!)
        bge.w   .ch_nxt
        cmpi.w  #EST_THROWN,d0
        beq.w   .ch_nxt
.ch_st_elev:
        move.w  EN_ON_LEDGE(a0),d0
        cmp.w   p1_on_ledge(pc),d0      ; isolate street vs roof-ledge combat!
        bne.w   .ch_nxt
.ch_st_ok:
        move.w  p1_swing_id(pc),d0
        cmp.w   EN_HIT_ID(a0),d0
        beq.w   .ch_nxt

        ; Check X in front of Billy
        move.w  EN_X(a0),d0
        sub.w   p1_x(pc),d0
        tst.w   p1_facing
        beq.s   .ch_r
        neg.w   d0
.ch_r:  cmpi.w  #-6,d0
        blt.w   .ch_nxt
        cmp.w   d3,d0
        bgt.w   .ch_nxt
        ; Check Y lane depth
        move.w  EN_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .ch_ay
        neg.w   d1
.ch_ay: cmpi.w  #15,d1
        bgt.w   .ch_nxt

        ; SOLID HIT!
        move.w  p1_swing_id(pc),EN_HIT_ID(a0)
        move.w  #-1,(a2)                ; cancel any active AI Mode 3 weapon seek!
        ; If hit while climbing a ladder, knock enemy cleanly down to street/deck level!
        cmpi.w  #EST_CLIMB,EN_STATE(a0)
        bne.s   .ch_ncl
        clr.w   EN_ON_LEDGE(a0)
        bsr.w   get_ledge_exit_y
        move.w  d0,d1
        sub.w   EN_Y(a0),d0
        bpl.s   .ch_clz
        moveq   #0,d0
.ch_clz:
        move.w  d0,EN_Z(a0)
        move.w  d1,EN_Y(a0)
        moveq   #1,d5                   ; force knockdown drop!
.ch_ncl:
        sub.w   d4,EN_HP(a0)
        addi.l  #50,p1_score
        bset.b  #0,hud_dirty_flag
        move.w  EN_X(a0),spark_x
        move.w  EN_Y(a0),d0
        subi.w  #38,d0
        move.w  d0,spark_y
        move.w  #6,spark_timer
        move.w  #3,hitstop_frames

        tst.w   EN_HP(a0)
        ble.w   .ch_ko
        ; Co-op hair-grab assist: light hit on partner-held enemy keeps them locked!
        cmpi.w  #EST_HELD,EN_STATE(a0)
        bne.s   .ch_nh
        tst.w   d5
        bne.w   .ch_relp2
        moveq   #SFX_HIT,d0
        bsr.w   audio_play_sfx_idx
        bra.w   .ch_nxt
.ch_nh:
        tst.w   EN_Z(a0)                ; anti-air: NEVER leave airborne enemy frozen in EST_HURT/STUNNED!
        bgt.w   .ch_kb
        tst.w   d5
        bne.w   .ch_kb
        addq.w  #1,EN_HIT_CNT(a0)
        cmpi.w  #2,EN_HIT_CNT(a0)
        blt.s   .ch_hurt
        ; Abobo / Black Abobo / Green Abobo / Jeff (>50% HP) resists light-hit stun & hair-grab!
        cmpi.w  #ETYPE_ABOBO,EN_TYPE(a0)
        beq.s   .ch_hurt
        cmpi.w  #ETYPE_ABOBO_BLK,EN_TYPE(a0)
        beq.s   .ch_hurt
        cmpi.w  #ETYPE_ABOBO_GRN,EN_TYPE(a0)
        beq.s   .ch_hurt
        cmpi.w  #ETYPE_JEFF,EN_TYPE(a0)
        bne.s   .ch_jf_ok
        cmpi.w  #75,EN_HP(a0)
        bgt.s   .ch_hurt
.ch_jf_ok:
        ; 2 light hits -> STUNNED (65-tick window for arcade hair-grab!)
        clr.w   EN_HIT_CNT(a0)
        move.w  #EST_STUNNED,EN_STATE(a0)
        move.w  #65,EN_TIMER(a0)
        bsr.w   enemy_drop_weapon
        moveq   #SFX_HIT,d0
        bsr.w   audio_play_sfx_idx
        bra.w   .ch_nxt
.ch_hurt:
        move.w  #EST_HURT,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        moveq   #SFX_HIT,d0
        bsr.w   audio_play_sfx_idx
        bra.w   .ch_nxt
.ch_ko: ; If partner was hair-grabbing this enemy, release partner cleanly!
        bsr.w   .ch_free_partner
        addi.l  #200,p1_score
        bset.b  #0,hud_dirty_flag
        moveq   #SFX_DEATH_M,d0
        cmpi.w  #ETYPE_LINDA,EN_TYPE(a0)
        bne.s   .ch_kds
        moveq   #SFX_DEATH_F,d0
.ch_kds:
        bsr.w   audio_play_sfx_idx
        bra.s   .ch_kb2
.ch_relp2:
        bsr.s   .ch_free_partner
.ch_kb: moveq   #SFX_HIT_HEAVY,d0
        cmpi.w  #WPN_BAT,p1_weapon
        bne.s   .ch_kbs
        moveq   #SFX_BAT_HIT,d0         ; cmd $8d baseball bat SMACK!
.ch_kbs:
        bsr.w   audio_play_sfx_idx
.ch_kb2:
        bsr.s   .ch_free_partner
        bsr.w   enemy_drop_weapon
.ch_nwp:
        move.w  #EST_KNOCKBACK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        clr.w   EN_FLASH(a0)
        move.w  #7,EN_VZ(a0)
        tst.w   EN_Z(a0)
        beq.s   .ch_kvx
        move.w  #4,EN_VZ(a0)            ; modest anti-air pop so enemy arcs down cleanly
.ch_kvx:
        move.w  #3,EN_VX(a0)
        tst.w   p1_facing
        beq.w   .ch_nxt
        neg.w   EN_VX(a0)
.ch_nxt:
        lea     EN_SIZE(a0),a0
        addq.l  #2,a2
        dbra    d6,.ch_lp
        ; Mandatory Arcade Friendly Fire: check active player's swing vs other brother (p2_*)!
        bsr.s   player_check_friendly_fire
        movem.l (a7)+,d3-d6/a0/a2
        rts

; Helper: release other brother (p2_*) if they were hair-grabbing enemy slot (MAX_ENEMIES-1-d6)
.ch_free_partner:
        tst.w   p2_active
        beq.s   .cfp_r
        moveq   #MAX_ENEMIES-1,d0
        sub.w   d6,d0
        cmp.w   p2_grab_slot(pc),d0
        bne.s   .cfp_r
        move.w  #-1,p2_grab_slot
        move.w  #PST_IDLE,p2_state
        clr.w   p2_timer
.cfp_r: rts

; Symmetric Arcade Friendly Fire: attacker = p1_*, victim = p2_*
; In: d3.w=reach, d4.w=damage, d5.w=knockdown(0/1) — ZERO score awarded!
player_check_friendly_fire:
        tst.w   p2_active
        beq.w   .ff_r
        tst.w   p2_invuln
        bne.w   .ff_r
        move.w  p2_state(pc),d0
        cmpi.w  #PST_KNOCKBACK,d0
        blt.s   .ff_st
        cmpi.w  #PST_GETUP,d0
        ble.w   .ff_r
.ff_st: cmpi.w  #PST_CLIMB,d0
        beq.s   .ff_id
        move.w  p2_on_ledge(pc),d0
        cmp.w   p1_on_ledge(pc),d0
        bne.w   .ff_r
.ff_id: move.w  p1_swing_id(pc),d0
        cmp.w   p2_hit_id(pc),d0
        beq.w   .ff_r
        ; Hitbox check (attacker facing)
        move.w  p2_x(pc),d0
        sub.w   p1_x(pc),d0
        tst.w   p1_facing
        beq.s   .ff_rx
        neg.w   d0
.ff_rx: cmpi.w  #-6,d0
        blt.w   .ff_r
        cmp.w   d3,d0
        bgt.w   .ff_r
        move.w  p2_y(pc),d1
        sub.w   p1_y(pc),d1
        bpl.s   .ff_ay
        neg.w   d1
.ff_ay: cmpi.w  #15,d1
        bgt.w   .ff_r

        ; FRIENDLY FIRE HIT! (no score awarded, full arcade hurt/knockdown & weapon drop!)
        move.w  p1_swing_id(pc),p2_hit_id
        sub.w   d4,p2_hp
        bpl.s   .ff_hp
        clr.w   p2_hp
.ff_hp: bset.b  #1,hud_dirty_flag
        move.w  p2_x(pc),spark_x
        move.w  p2_y(pc),d0
        subi.w  #38,d0
        move.w  d0,spark_y
        move.w  #6,spark_timer
        move.w  #3,hitstop_frames
        ; Release partner's grabbed enemy if any
        tst.w   p2_grab_slot
        bmi.s   .ff_ng
        bsr.w   player_swap_ctx
        bsr.w   release_grabbed
        bsr.w   player_swap_ctx
.ff_ng: move.w  #-1,p2_pick_slot
        ; Knock climber off ladder to street/deck level
        cmpi.w  #PST_CLIMB,p2_state
        bne.s   .ff_ncl
        clr.w   p2_on_ledge
        bsr.w   get_ledge_exit_y
        move.w  d0,d1
        sub.w   p2_y(pc),d0
        bpl.s   .ff_clz
        moveq   #0,d0
.ff_clz:
        move.w  d0,p2_z
        move.w  d1,p2_y
        moveq   #1,d5
.ff_ncl:
        tst.w   p2_hp
        ble.s   .ff_kb
        tst.w   p2_z
        bgt.s   .ff_kb
        tst.w   d5
        bne.s   .ff_kb
        ; Light friendly hit -> PST_HURT + short i-frames
        move.w  #PST_HURT,p2_state
        clr.w   p2_timer
        move.w  #12,p2_invuln
        moveq   #SFX_HIT,d0
        bsr.w   audio_play_sfx_idx
        rts
.ff_kb: move.w  #PST_KNOCKBACK,p2_state
        clr.w   p2_timer
        move.w  #7,p2_vz
        tst.w   p2_z
        beq.s   .ff_kvx
        move.w  #4,p2_vz
.ff_kvx:
        move.w  #3,p2_vx
        tst.w   p1_facing
        beq.s   .ff_sfx
        neg.w   p2_vx
.ff_sfx:
        moveq   #SFX_HIT_HEAVY,d0
        cmpi.w  #WPN_BAT,p1_weapon
        bne.s   .ff_sf2
        moveq   #SFX_BAT_HIT,d0
.ff_sf2:
        bsr.w   audio_play_sfx_idx
.ff_r:  rts

; Drop enemy's held weapon onto the ground & permanently disarm EN_WEAPON!
; Guarantees only ONE whip ever exists!
enemy_drop_weapon:
        tst.w   EN_WEAPON(a0)
        beq.s   .edw_ret
        movem.l d0-d3,-(a7)
        move.w  EN_WEAPON(a0),d0
        clr.w   EN_WEAPON(a0)
        move.w  EN_X(a0),d1
        move.w  EN_Y(a0),d2
        moveq   #6,d3
        cmpi.w  #WPN_KNIFE,d0
        beq.s   .edw_k
        cmpi.w  #WPN_DYNAMITE,d0
        bne.s   .edw_br
        moveq   #55,d3                  ; unlit dynamite pickup
        bra.s   .edw_sp
.edw_k: moveq   #1,d3                   ; single-throw knife
        bra.s   .edw_sp
.edw_br:
        cmpi.w  #WPN_BARREL,d0
        beq.s   .edw_h2
        cmpi.w  #WPN_CRATE,d0
        beq.s   .edw_h2
        cmpi.w  #WPN_BOULDER,d0
        bne.s   .edw_sp
.edw_h2:
        moveq   #2,d3                   ; oil drum / crate / boulder
.edw_sp:
        bsr.w   weapon_spawn
        movem.l (a7)+,d0-d3
.edw_ret:
        rts

; Clamp Billy within street bounds & active camera lock
player_clamp_bounds:
        move.w  cam_x(pc),d0
        addi.w  #16,d0
        cmp.w   p1_x(pc),d0
        ble.s   .pc_r
        move.w  d0,p1_x
.pc_r:  move.w  cam_x(pc),d0
        addi.w  #PLAY_W-16,d0
        cmp.w   p1_x(pc),d0
        bge.s   .pc_u
        move.w  d0,p1_x
.pc_u:  tst.w   p1_on_ledge
        beq.s   .pc_u_st
        bsr.w   get_ledge_min_y
        cmp.w   p1_y(pc),d0
        ble.w   .pc_ok
        move.w  d0,p1_y
        bra.w   .pc_ok
.pc_u_st:
        ; Mission 2 lower street explicit bounds + solid concrete block diagonal wall
        ; (returns early so get_walk_min_y/max_y NEVER teleport Billy vertically!)
        cmpi.w  #1,cur_mission
        bne.s   .pc_poly
        cmpi.w  #460,p1_y
        blt.s   .pc_poly
        cmpi.w  #340,p1_x
        bge.s   .pc_poly
        cmpi.w  #M2_ST_MIN_Y,p1_y
        bge.s   .pc_m2y
        move.w  #M2_ST_MIN_Y,p1_y
.pc_m2y:
        cmpi.w  #M2_ST_MAX_Y,p1_y
        ble.s   .pc_m2w
        move.w  #M2_ST_MAX_Y,p1_y
.pc_m2w:
        cmpi.w  #M2_SPIT_Y,p1_y
        bgt.s   .pc_ok
        cmpi.w  #24,p1_z
        bge.s   .pc_ok
        move.w  p1_y(pc),d0
        subi.w  #M2_ST_MIN_Y,d0
        addi.w  #M2_BLK_WALL_X0,d0
        cmp.w   p1_x(pc),d0
        bge.s   .pc_ok
        move.w  d0,p1_x
        bra.s   .pc_ok
.pc_poly:
        move.w  p1_x(pc),d0
        bsr.w   get_walk_min_y
        cmp.w   p1_y(pc),d0
        ble.s   .pc_d
        move.w  d0,p1_y
.pc_d:  move.w  p1_x(pc),d0
        bsr.w   get_walk_max_y
        cmp.w   p1_y(pc),d0
        bge.s   .pc_ok
        move.w  d0,p1_y
.pc_ok: rts

; Mission 2 player pit check (cur_mission == 1, p1_on_ledge == 0).
; Out: d0.w = 1 (Z=0) if in pit, else 0 (Z=1). Clobbers d0.
check_m2_pl_pit:
        cmpi.w  #M2_PIT_X,p1_x
        blt.s   .cp2_st
        cmpi.w  #280,p1_y
        blt.s   .cp2_st
        moveq   #1,d0
        rts
.cp2_st:
        cmpi.w  #M2_SPIT_Y,p1_y
        ble.s   .cp2_blk
        cmpi.w  #420,p1_x
        bge.s   .cp2_blk
        move.w  p1_y(pc),d0
        subi.w  #M2_SPIT_Y,d0
        addi.w  #M2_SPIT_X0,d0
        cmp.w   p1_x(pc),d0
        ble.s   .cp2_yes
.cp2_blk:
        cmpi.w  #450,p1_y
        blt.s   .cp2_no
        cmpi.w  #460,p1_y
        bge.s   .cp2_no
        cmpi.w  #218,p1_x
        blt.s   .cp2_no
        cmpi.w  #328,p1_x
        bge.s   .cp2_no
.cp2_yes:
        moveq   #1,d0
        rts
.cp2_no:
        moveq   #0,d0
        rts

; Piecewise-linear walk polygon lower boundary (world X -> max Y).
get_walk_max_y:
        cmpi.w  #1,cur_mission
        beq.s   .wx_m2
        cmpi.w  #2,cur_mission
        beq.s   .wx_m3
        move.w  #WALK_MAX_Y,d0
        rts
.wx_m2: cmpi.w  #300,d0
        bge.s   .wx_m2b
        move.w  #450,d0                 ; concrete block top deck (+2 px front cliff trigger)
        rts
.wx_m2b:
        cmpi.w  #512,d0
        bge.s   .wx_m2c
        subi.w  #300,d0
        mulu.w  #100,d0
        divu.w  #212,d0
        neg.w   d0
        addi.w  #448,d0                 ; 448 -> 348 climbing red I-beam girders!
        rts
.wx_m2c:
        move.w  #348,d0                 ; middle concrete factory deck
        rts
; Mission 3: Woods trail -> Broken wooden bridge -> Forest -> Canyon ramp -> Steel bridge
.wx_m3: cmpi.w  #832,d0
        bge.s   .wx_m3a
        move.w  #260,d0
        rts
.wx_m3a:
        cmpi.w  #1152,d0
        bge.s   .wx_m3b
        move.w  #226,d0                 ; broken wooden bridge over blue river
        rts
.wx_m3b:
        cmpi.w  #1820,d0
        bge.s   .wx_m3c
        move.w  #260,d0
        rts
.wx_m3c:
        cmpi.w  #2058,d0
        bge.s   .wx_m3d
        subi.w  #1820,d0
        mulu.w  #84,d0
        divu.w  #238,d0
        addi.w  #260,d0                 ; 260 -> 344 descending rocky canyon ramp!
        rts
.wx_m3d:
        move.w  #344,d0                 ; steel suspension bridge & right cliff base
        rts

; Piecewise-linear walk polygon upper boundary (world X -> min Y).
; In: d0.w = world_x | Out: d0.w = min_y (preserves all other registers)
get_walk_min_y:
        cmpi.w  #1,cur_mission
        beq.s   .wm_m2
        cmpi.w  #2,cur_mission
        beq.w   .wm_m3
        cmpi.w  #476,d0
        bge.s   .wm0
        move.w  #192,d0
        rts
.wm0:   cmpi.w  #864,d0
        bge.s   .wm1
        move.w  #184,d0
        rts
.wm1:   cmpi.w  #944,d0
        bge.s   .wm2
        move.w  #172,d0
        rts
.wm2:   cmpi.w  #972,d0
        bge.s   .wm3
        subi.w  #944,d0
        neg.w   d0
        addi.w  #172,d0                 ; 172 -> 144 along 45 deg brick alley wall
        rts
.wm3:   cmpi.w  #1016,d0
        bge.s   .wm4
        move.w  #148,d0                 ; clear of Screen 6 cat/trash can
        rts
.wm4:   cmpi.w  #1136,d0
        bge.s   .wm5
        move.w  #146,d0                 ; clear of Screen 8 left 4-barrel stack
        rts
.wm5:   cmpi.w  #1208,d0
        bge.s   .wm6
        move.w  #138,d0                 ; open courtyard pocket before storm grate
        rts
.wm6:   subi.w  #1208,d0
        addi.w  #138,d0                 ; far-right diagonal ruined brick wall & lamp post
        cmpi.w  #180,d0
        ble.s   .wm7
        move.w  #180,d0
.wm7:   rts
; Mission 2 Industrial Factory upper walk edge (concrete block top -> red I-beam ramp -> middle deck)
.wm_m2: cmpi.w  #300,d0
        bge.s   .w2_b
        move.w  #416,d0
        rts
.w2_b:  cmpi.w  #512,d0
        bge.s   .w2_c
        subi.w  #300,d0
        mulu.w  #128,d0
        divu.w  #212,d0
        neg.w   d0
        addi.w  #416,d0                 ; 416 -> 288 along red I-beam girders!
        rts
.w2_c:  move.w  #288,d0                 ; middle concrete factory deck
        rts
; Mission 3: Woods trail -> Canyon ramp -> Steel suspension bridge deck
.wm_m3: cmpi.w  #1820,d0
        bge.s   .w3_a
        move.w  #196,d0
        rts
.w3_a:  cmpi.w  #2058,d0
        bge.s   .w3_b
        subi.w  #1820,d0
        mulu.w  #100,d0
        divu.w  #238,d0
        addi.w  #196,d0                 ; 196 -> 296 descending rocky canyon ramp!
        rts
.w3_b:  move.w  #296,d0                 ; steel suspension bridge & right cliff base
        rts

; ============================================================================
; Ground Weapon & Interactive Prop Helpers (4 slots x 16 B: Bat, Whip, Oil Drum!)
; ============================================================================
weapons_clear_all:
        lea     weapons,a0
        move.w  #(MAX_WEAPONS*WP_SIZE/4)-1,d0
.wc_lp: clr.l   (a0)+
        dbra    d0,.wc_lp
        clr.w   wp_grav_tick
        rts

; Spawn ground weapon/prop: d0.w=type, d1.w=x, d2.w=y, d3.w=uses
weapon_spawn:
        movem.l d4/a0,-(a7)
        lea     weapons,a0
        moveq   #MAX_WEAPONS-1,d4
.ws_lp: tst.w   WP_ACTIVE(a0)
        beq.s   .ws_ok
        lea     WP_SIZE(a0),a0
        dbra    d4,.ws_lp
        bra.s   .ws_ret
.ws_ok: move.w  #1,WP_ACTIVE(a0)
        move.w  d0,WP_TYPE(a0)
        move.w  d1,WP_X(a0)
        move.w  d2,WP_Y(a0)
        move.w  d3,WP_USES(a0)
        clr.w   WP_Z(a0)
        clr.w   WP_VX(a0)
        clr.w   WP_VZ(a0)
.ws_ret:
        movem.l (a7)+,d4/a0
        rts

; Hurl Billy's carried oil drum or wooden crate (WP_ACTIVE = 2, parabolic arc + bounce + bowling knockdowns!)
weapon_throw_barrel:
        movem.l d0-d4/a0,-(a7)
        move.w  p1_weapon(pc),d4        ; WPN_BARREL or WPN_CRATE
        move.w  p1_weapon_uses(pc),d3
        clr.w   p1_weapon
        clr.w   p1_weapon_uses
        move.b  #$ff,hud_dirty_flag
        moveq   #SFX_ELBOW,d0
        bsr.w   audio_play_sfx_idx
        lea     weapons,a0
        move.w  d4,-(a7)
        moveq   #MAX_WEAPONS-1,d4
.wt_lp: tst.w   WP_ACTIVE(a0)
        beq.s   .wt_ok
        lea     WP_SIZE(a0),a0
        dbra    d4,.wt_lp
        addq.l  #2,a7
        bra.s   .wt_ret
.wt_ok: move.w  (a7)+,d4
        move.w  #2,d0
        tst.w   p1_id
        beq.s   .wt_st0
        move.w  #4,d0                   ; WP_ACTIVE=4 = Jimmy-thrown heavy prop!
.wt_st0:
        move.w  d0,WP_ACTIVE(a0)
        move.w  d4,WP_TYPE(a0)
        move.w  p1_x(pc),d1
        moveq   #4,d2                   ; WP_VX
        tst.w   p1_facing
        beq.s   .wt_r
        subi.w  #14,d1
        neg.w   d2
        bra.s   .wt_st
.wt_r:  addi.w  #14,d1
.wt_st: move.w  d1,WP_X(a0)
        move.w  p1_y(pc),WP_Y(a0)
        move.w  d3,WP_USES(a0)
        move.w  #44,WP_Z(a0)
        move.w  d2,WP_VX(a0)
        move.w  #3,WP_VZ(a0)
.wt_ret:
        movem.l (a7)+,d0-d4/a0
        rts

; Player throws picked-up dynamite stick (parabolic arc, fuse ticks down to 5-frame explosion!)
weapon_player_throw_dynamite:
        movem.l d0-d4/a0,-(a7)
        clr.w   p1_weapon
        clr.w   p1_weapon_uses
        move.b  #$ff,hud_dirty_flag
        moveq   #SFX_ELBOW,d0
        bsr.w   audio_play_sfx_idx
        lea     weapons,a0
        moveq   #MAX_WEAPONS-1,d4
.wpd_l: tst.w   WP_ACTIVE(a0)
        beq.s   .wpd_o
        lea     WP_SIZE(a0),a0
        dbra    d4,.wpd_l
        bra.s   .wpd_r
.wpd_o: move.w  #2,d0
        tst.w   p1_id
        beq.s   .wpd_s0
        move.w  #4,d0
.wpd_s0:
        move.w  d0,WP_ACTIVE(a0)
        move.w  #WPN_DYNAMITE,WP_TYPE(a0)
        move.w  p1_x(pc),d1
        moveq   #3,d2
        tst.w   p1_facing
        beq.s   .wpd_f
        subi.w  #12,d1
        neg.w   d2
        bra.s   .wpd_s
.wpd_f: addi.w  #12,d1
.wpd_s: move.w  d1,WP_X(a0)
        move.w  p1_y(pc),WP_Y(a0)
        move.w  #55,WP_USES(a0)         ; ~1.1s fuse!
        move.w  #24,WP_Z(a0)
        move.w  d2,WP_VX(a0)
        move.w  #3,WP_VZ(a0)
.wpd_r: movem.l (a7)+,d0-d4/a0
        rts

; Enemy (a0) throws lit dynamite stick!
weapon_enemy_throw_dynamite:
        movem.l d0-d4/a1,-(a7)
        moveq   #SFX_ELBOW,d0
        bsr.w   audio_play_sfx_idx
        lea     weapons,a1
        moveq   #MAX_WEAPONS-1,d4
.wed_l: tst.w   WP_ACTIVE(a1)
        beq.s   .wed_o
        lea     WP_SIZE(a1),a1
        dbra    d4,.wed_l
        bra.s   .wed_r
.wed_o: move.w  #3,WP_ACTIVE(a1)
        move.w  #WPN_DYNAMITE,WP_TYPE(a1)
        move.w  EN_X(a0),d1
        moveq   #3,d2
        tst.w   EN_FACING(a0)
        beq.s   .wed_f
        subi.w  #12,d1
        neg.w   d2
        bra.s   .wed_s
.wed_f: addi.w  #12,d1
.wed_s: move.w  d1,WP_X(a1)
        move.w  EN_Y(a0),WP_Y(a1)
        move.w  #55,WP_USES(a1)         ; ~1.1s fuse!
        move.w  #24,WP_Z(a1)
        move.w  d2,WP_VX(a1)
        move.w  #3,WP_VZ(a1)
.wed_r: movem.l (a7)+,d0-d4/a1
        rts

; Player throws picked-up knife horizontally (WP_ACTIVE = 2, WP_TYPE = WPN_KNIFE)
weapon_player_throw_knife:
        movem.l d0-d4/a0,-(a7)
        clr.w   p1_weapon
        clr.w   p1_weapon_uses
        move.b  #$ff,hud_dirty_flag
        moveq   #SFX_ELBOW,d0
        bsr.w   audio_play_sfx_idx
        lea     weapons,a0
        moveq   #MAX_WEAPONS-1,d4
.wpk_l: tst.w   WP_ACTIVE(a0)
        beq.s   .wpk_o
        lea     WP_SIZE(a0),a0
        dbra    d4,.wpk_l
        bra.s   .wpk_r
.wpk_o: move.w  #2,d0
        tst.w   p1_id
        beq.s   .wpk_s0
        move.w  #4,d0                   ; WP_ACTIVE=4 = Jimmy-thrown knife!
.wpk_s0:
        move.w  d0,WP_ACTIVE(a0)
        move.w  #WPN_KNIFE,WP_TYPE(a0)
        move.w  p1_x(pc),d1
        moveq   #5,d2
        tst.w   p1_facing
        beq.s   .wpk_f
        subi.w  #14,d1
        neg.w   d2
        bra.s   .wpk_s
.wpk_f: addi.w  #14,d1
.wpk_s: move.w  d1,WP_X(a0)
        move.w  p1_y(pc),WP_Y(a0)
        move.w  #1,WP_USES(a0)
        move.w  #34,WP_Z(a0)
        move.w  d2,WP_VX(a0)
        clr.w   WP_VZ(a0)
.wpk_r: movem.l (a7)+,d0-d4/a0
        rts

; Enemy (a0) throws knife horizontally at Billy (WP_ACTIVE = 3, WP_TYPE = WPN_KNIFE)
weapon_enemy_throw_knife:
        movem.l d0-d4/a1,-(a7)
        moveq   #SFX_PUNCH,d0
        bsr.w   audio_play_sfx_idx
        lea     weapons,a1
        moveq   #MAX_WEAPONS-1,d4
.wek_l: tst.w   WP_ACTIVE(a1)
        beq.s   .wek_o
        lea     WP_SIZE(a1),a1
        dbra    d4,.wek_l
        bra.s   .wek_r
.wek_o: move.w  #3,WP_ACTIVE(a1)
        move.w  #WPN_KNIFE,WP_TYPE(a1)
        move.w  EN_X(a0),d1
        moveq   #5,d2
        tst.w   EN_FACING(a0)
        beq.s   .wek_f
        subi.w  #14,d1
        neg.w   d2
        bra.s   .wek_s
.wek_f: addi.w  #14,d1
.wek_s: move.w  d1,WP_X(a1)
        move.w  EN_Y(a0),WP_Y(a1)
        move.w  #1,WP_USES(a1)
        move.w  #34,WP_Z(a1)
        move.w  d2,WP_VX(a1)
        clr.w   WP_VZ(a1)
.wek_r: movem.l (a7)+,d0-d4/a1
        rts

; Enemy (a0) hurls overhead Oil Drum at Billy (WP_ACTIVE = 3, WP_TYPE = WPN_BARREL)
weapon_enemy_throw_barrel:
        movem.l d0-d4/a1,-(a7)
        moveq   #SFX_ELBOW,d0
        bsr.w   audio_play_sfx_idx
        lea     weapons,a1
        moveq   #MAX_WEAPONS-1,d4
.web_l: tst.w   WP_ACTIVE(a1)
        beq.s   .web_o
        lea     WP_SIZE(a1),a1
        dbra    d4,.web_l
        bra.s   .web_r
.web_o: move.w  #3,WP_ACTIVE(a1)
        move.w  #WPN_BARREL,WP_TYPE(a1)
        cmpi.w  #EATK_CRATE,EN_ATK_TYPE(a0)
        bne.s   .web_t0
        move.w  #WPN_CRATE,WP_TYPE(a1)
        bra.s   .web_t1
.web_t0:
        cmpi.w  #EATK_BOULDER,EN_ATK_TYPE(a0)
        bne.s   .web_t1
        move.w  #WPN_BOULDER,WP_TYPE(a1)
.web_t1:
        move.w  EN_X(a0),d1
        moveq   #4,d2
        tst.w   EN_FACING(a0)
        beq.s   .web_f
        subi.w  #14,d1
        neg.w   d2
        bra.s   .web_s
.web_f: addi.w  #14,d1
.web_s: move.w  d1,WP_X(a1)
        move.w  EN_Y(a0),WP_Y(a1)
        move.w  #1,WP_USES(a1)
        move.w  #44,WP_Z(a1)
        move.w  d2,WP_VX(a1)
        move.w  #3,WP_VZ(a1)
.web_r: movem.l (a7)+,d0-d4/a1
        rts

; Update thrown/rolling barrels (WP_ACTIVE=2 P1, 4 P2, 3 enemy) & flying knives
weapons_update:
        movem.l d0-d6/a0-a2,-(a7)
        addq.w  #1,wp_grav_tick
        lea     weapons,a0
        moveq   #MAX_WEAPONS-1,d6
        clr.w   eu_swapped
.wu_lp: move.w  WP_ACTIVE(a0),d0
        cmpi.w  #5,d0
        beq.w   .wu_expl                ; active 5-frame dynamite explosion animation!
        cmpi.w  #6,d0
        beq.w   .wu_k1                  ; P1-kicked sliding crate/drum/boulder!
        cmpi.w  #7,d0
        bne.s   .wu_c2
        bsr.w   player_swap_ctx         ; P2-kicked sliding prop: p1_* = Jimmy, p2_* = Billy!
        move.w  #1,eu_swapped
        bra.w   .wu_k1
.wu_c2: cmpi.w  #2,d0
        beq.s   .wu_p2
        cmpi.w  #4,d0
        bne.s   .wu_c3
        bsr.w   player_swap_ctx         ; Jimmy's thrown weapon: p1_* = Jimmy, p2_* = Billy!
        move.w  #1,eu_swapped
        bra.s   .wu_p2
.wu_c3: cmpi.w  #3,d0
        bne.w   .wu_nx
        cmpi.w  #WPN_DYNAMITE,WP_TYPE(a0)
        beq.w   .wu_dyn
        cmpi.w  #WPN_BARREL,WP_TYPE(a0)
        beq.w   .wu_ebr
        cmpi.w  #WPN_CRATE,WP_TYPE(a0)
        beq.w   .wu_ebr
        cmpi.w  #WPN_BOULDER,WP_TYPE(a0)
        beq.w   .wu_ebr
        bra.w   .wu_ekn
.wu_p2: cmpi.w  #WPN_DYNAMITE,WP_TYPE(a0)
        beq.w   .wu_dyn
        cmpi.w  #WPN_KNIFE,WP_TYPE(a0)
        beq.w   .wu_pkn
        ; --- Player-thrown Barrel (parabolic arc + bounce + bowling knockdowns) ---
        move.w  WP_VX(a0),d0
        add.w   d0,WP_X(a0)
        move.w  WP_Z(a0),d0
        add.w   WP_VZ(a0),d0
        move.w  d0,WP_Z(a0)
        tst.w   d0
        bgt.s   .wu_gr
        tst.w   WP_VZ(a0)
        beq.s   .wu_hit
        bra.s   .wu_gnd
.wu_gr: btst    #0,wp_grav_tick+1
        beq.s   .wu_hit
        subq.w  #1,WP_VZ(a0)
        bra.s   .wu_hit
.wu_gnd:
        clr.w   WP_Z(a0)
        cmpi.w  #-2,WP_VZ(a0)
        bge.s   .wu_flt
        ; Bounce once off cobblestones/dirt!
        move.w  #3,WP_VZ(a0)
        tst.w   WP_VX(a0)
        bmi.s   .wu_bnl
        move.w  #3,WP_VX(a0)
        bra.s   .wu_bsfx
.wu_bnl:
        move.w  #-3,WP_VX(a0)
.wu_bsfx:
        moveq   #SFX_HIT_HEAVY,d0
        bsr.w   audio_play_sfx_idx
        bra.s   .wu_hit
.wu_flt:
        clr.w   WP_VZ(a0)
.wu_hit:
        ; Check barrel vs active street enemies!
        lea     enemies,a1
        lea     en_seek_wpn,a2
        moveq   #MAX_ENEMIES-1,d5
.wh_lp: tst.w   EN_ACTIVE(a1)
        beq.w   .wh_nx
        tst.w   EN_ON_LEDGE(a1)
        bne.w   .wh_nx
        move.w  EN_STATE(a1),d0
        cmpi.w  #EST_WALL_EXIT,d0
        bne.s   .wh_s1
        cmpi.w  #184,EN_Y(a1)
        blt.w   .wh_nx
        bra.s   .wh_box
.wh_s1: cmpi.w  #EST_JUMPKICK,d0
        beq.s   .wh_box
        cmpi.w  #EST_PICKUP,d0
        beq.s   .wh_box
        cmpi.w  #EST_LIFT,d0
        beq.s   .wh_box
        cmpi.w  #EST_THROWN,d0
        beq.w   .wh_nx
        cmpi.w  #EST_KNOCKBACK,d0
        bge.w   .wh_nx
        cmpi.w  #EST_DOOR_EXIT,d0
        bne.s   .wh_box
        cmpi.w  #184,EN_Y(a1)
        blt.w   .wh_nx
.wh_box:
        move.w  EN_X(a1),d0
        sub.w   WP_X(a0),d0
        bpl.s   .wh_ax
        neg.w   d0
.wh_ax: cmpi.w  #24,d0
        bgt.w   .wh_nx
        move.w  EN_Y(a1),d1
        sub.w   WP_Y(a0),d1
        bpl.s   .wh_ay
        neg.w   d1
.wh_ay: cmpi.w  #16,d1
        bgt.w   .wh_nx
        ; BOWLING KNOCKDOWN! (32 dmg + 250 pts + pop bounce)
        move.w  #-1,(a2)
        subi.w  #32,EN_HP(a1)
        addi.l  #250,p1_score
        bset.b  #0,hud_dirty_flag
        move.w  EN_X(a1),spark_x
        move.w  EN_Y(a1),d0
        subi.w  #32,d0
        move.w  d0,spark_y
        move.w  #6,spark_timer
        move.w  #3,hitstop_frames
        ; Drop enemy weapon cleanly (swap a0 = enemy ptr)
        move.l  a0,-(a7)
        movea.l a1,a0
        bsr.w   enemy_drop_weapon
        movea.l (a7)+,a0
        moveq   #SFX_WALL_BREAK,d0
        tst.w   EN_HP(a1)
        bgt.s   .wh_sfx
        moveq   #SFX_DEATH_M,d0
        cmpi.w  #ETYPE_LINDA,EN_TYPE(a1)
        bne.s   .wh_sfx
        moveq   #SFX_DEATH_F,d0
.wh_sfx:
        bsr.w   audio_play_sfx_idx
        move.w  #EST_KNOCKBACK,EN_STATE(a1)
        clr.w   EN_TIMER(a1)
        move.w  #8,EN_VZ(a1)
        move.w  #3,EN_VX(a1)
        tst.w   WP_VX(a0)
        bpl.s   .wh_pop
        neg.w   EN_VX(a1)
.wh_pop:
        tst.w   WP_Z(a0)
        bne.s   .wh_nx
        move.w  #3,WP_VZ(a0)
.wh_nx: lea     EN_SIZE(a1),a1
        addq.l  #2,a2
        dbra    d5,.wh_lp

        ; Friendly fire: player-thrown barrel bowls down the OTHER brother (p2_*)!
        bsr.w   weapon_barrel_hit_p2

        ; Despawn barrel/crate once it rolls offscreen or reaches world edge
        move.w  WP_X(a0),d0
        cmpi.w  #WALK_MIN_X,d0
        ble.s   .wu_del
        cmp.w   walk_max_x(pc),d0
        bge.s   .wu_del
        move.w  cam_x(pc),d1
        subi.w  #24,d1
        cmp.w   d1,d0
        blt.s   .wu_del
        addi.w  #PLAY_W+48,d1
        cmp.w   d1,d0
        ble.w   .wu_nx
.wu_del:
        clr.w   WP_ACTIVE(a0)
        bra.w   .wu_nx

.wu_k1: ; --- Kicked heavy prop (arcade $c085-$c14c: slide 3->2->1 px/tick, hit -> knockdown + rest) ---
        move.w  WP_USES(a0),d1
        beq.w   .wk_rst
        moveq   #3,d0
        cmpi.w  #11,d1
        bge.s   .wk_sp
        moveq   #2,d0
        cmpi.w  #5,d1
        bge.s   .wk_sp
        moveq   #1,d0
.wk_sp: tst.w   WP_VX(a0)
        bpl.s   .wk_mv
        neg.w   d0
.wk_mv: add.w   d0,WP_X(a0)
        clr.w   WP_Z(a0)
        subq.w  #1,WP_USES(a0)
        ; Check kicked prop vs active street enemies!
        lea     enemies,a1
        lea     en_seek_wpn,a2
        moveq   #MAX_ENEMIES-1,d5
.wk_lp: tst.w   EN_ACTIVE(a1)
        beq.w   .wk_nx
        tst.w   EN_ON_LEDGE(a1)
        bne.w   .wk_nx
        move.w  EN_STATE(a1),d0
        cmpi.w  #EST_WALL_EXIT,d0
        bne.s   .wk_s1
        cmpi.w  #184,EN_Y(a1)
        blt.w   .wk_nx
        bra.s   .wk_bx
.wk_s1: cmpi.w  #EST_JUMPKICK,d0
        beq.s   .wk_bx
        cmpi.w  #EST_PICKUP,d0
        beq.s   .wk_bx
        cmpi.w  #EST_LIFT,d0
        beq.s   .wk_bx
        cmpi.w  #EST_THROWN,d0
        beq.w   .wk_nx
        cmpi.w  #EST_KNOCKBACK,d0
        bge.w   .wk_nx
        cmpi.w  #EST_DOOR_EXIT,d0
        bne.s   .wk_bx
        cmpi.w  #184,EN_Y(a1)
        blt.w   .wk_nx
.wk_bx: move.w  EN_X(a1),d0
        sub.w   WP_X(a0),d0
        bpl.s   .wk_ax
        neg.w   d0
.wk_ax: cmpi.w  #24,d0
        bgt.w   .wk_nx
        move.w  EN_Y(a1),d1
        sub.w   WP_Y(a0),d1
        bpl.s   .wk_ay
        neg.w   d1
.wk_ay: cmpi.w  #16,d1
        bgt.w   .wk_nx
        ; Kicked prop impact: 20 dmg, +150 pts, knockdown, settle prop back to rest!
        move.w  #-1,(a2)
        subi.w  #20,EN_HP(a1)
        addi.l  #150,p1_score
        bset.b  #0,hud_dirty_flag
        move.w  EN_X(a1),spark_x
        move.w  EN_Y(a1),d0
        subi.w  #32,d0
        move.w  d0,spark_y
        move.w  #6,spark_timer
        move.w  #3,hitstop_frames
        move.l  a0,-(a7)
        movea.l a1,a0
        bsr.w   enemy_drop_weapon
        movea.l (a7)+,a0
        moveq   #SFX_WALL_BREAK,d0
        tst.w   EN_HP(a1)
        bgt.s   .wk_sfx
        moveq   #SFX_DEATH_M,d0
        cmpi.w  #ETYPE_LINDA,EN_TYPE(a1)
        bne.s   .wk_sfx
        moveq   #SFX_DEATH_F,d0
.wk_sfx:
        bsr.w   audio_play_sfx_idx
        move.w  #EST_KNOCKBACK,EN_STATE(a1)
        clr.w   EN_TIMER(a1)
        move.w  #6,EN_VZ(a1)
        move.w  #3,EN_VX(a1)
        tst.w   WP_VX(a0)
        bpl.s   .wk_rst
        neg.w   EN_VX(a1)
        bra.s   .wk_rst
.wk_nx: lea     EN_SIZE(a1),a1
        addq.l  #2,a2
        dbra    d5,.wk_lp
        ; Friendly fire vs other brother
        bsr.w   weapon_barrel_hit_p2
        ; Despawn at world/screen edge, else settle when WP_USES hits 0
        move.w  WP_X(a0),d0
        cmpi.w  #WALK_MIN_X,d0
        ble.w   .wu_del
        cmp.w   walk_max_x(pc),d0
        bge.w   .wu_del
        move.w  cam_x(pc),d1
        subi.w  #24,d1
        cmp.w   d1,d0
        blt.w   .wu_del
        addi.w  #PLAY_W+48,d1
        cmp.w   d1,d0
        bgt.w   .wu_del
        tst.w   WP_USES(a0)
        bne.w   .wu_nx
.wk_rst:
        move.w  #1,WP_ACTIVE(a0)
        move.w  #2,WP_USES(a0)
        clr.w   WP_VX(a0)
        clr.w   WP_VZ(a0)
        bra.w   .wu_nx

.wu_pkn:
        ; --- Player-thrown Knife (straight flight -> 28 dmg + knockdown on enemies!) ---
        move.w  WP_VX(a0),d0
        add.w   d0,WP_X(a0)
        lea     enemies,a1
        lea     en_seek_wpn,a2
        moveq   #MAX_ENEMIES-1,d5
.pk_lp: tst.w   EN_ACTIVE(a1)
        beq.w   .pk_nx
        tst.w   EN_ON_LEDGE(a1)
        bne.w   .pk_nx
        move.w  EN_STATE(a1),d0
        cmpi.w  #EST_WALL_EXIT,d0
        bne.s   .pk_s1
        cmpi.w  #184,EN_Y(a1)
        blt.w   .pk_nx
        bra.s   .pk_bx
.pk_s1: cmpi.w  #EST_JUMPKICK,d0
        beq.s   .pk_bx
        cmpi.w  #EST_PICKUP,d0
        beq.s   .pk_bx
        cmpi.w  #EST_LIFT,d0
        beq.s   .pk_bx
        cmpi.w  #EST_THROWN,d0
        beq.w   .pk_nx
        cmpi.w  #EST_KNOCKBACK,d0
        bge.w   .pk_nx
        cmpi.w  #EST_DOOR_EXIT,d0
        bne.s   .pk_bx
        cmpi.w  #184,EN_Y(a1)
        blt.w   .pk_nx
.pk_bx: move.w  EN_X(a1),d0
        sub.w   WP_X(a0),d0
        bpl.s   .pk_ax
        neg.w   d0
.pk_ax: cmpi.w  #18,d0
        bgt.w   .pk_nx
        move.w  EN_Y(a1),d1
        sub.w   WP_Y(a0),d1
        bpl.s   .pk_ay
        neg.w   d1
.pk_ay: cmpi.w  #14,d1
        bgt.w   .pk_nx
        ; HIT ENEMY WITH KNIFE!
        move.w  #-1,(a2)
        subi.w  #28,EN_HP(a1)
        addi.l  #150,p1_score
        bset.b  #0,hud_dirty_flag
        move.w  EN_X(a1),spark_x
        move.w  EN_Y(a1),d0
        subi.w  #34,d0
        move.w  d0,spark_y
        move.w  #6,spark_timer
        move.w  #3,hitstop_frames
        move.l  a0,-(a7)
        movea.l a1,a0
        bsr.w   enemy_drop_weapon
        movea.l (a7)+,a0
        moveq   #SFX_HIT_HEAVY,d0
        tst.w   EN_HP(a1)
        bgt.s   .pk_sf
        moveq   #SFX_DEATH_M,d0
        cmpi.w  #ETYPE_LINDA,EN_TYPE(a1)
        bne.s   .pk_sf
        moveq   #SFX_DEATH_F,d0
.pk_sf: bsr.w   audio_play_sfx_idx
        move.w  #EST_KNOCKBACK,EN_STATE(a1)
        clr.w   EN_TIMER(a1)
        move.w  #7,EN_VZ(a1)
        move.w  #3,EN_VX(a1)
        tst.w   WP_VX(a0)
        bpl.s   .pk_cl
        neg.w   EN_VX(a1)
.pk_cl: clr.w   WP_ACTIVE(a0)           ; despawn knife on hit!
        bra.w   .wu_nx
.pk_nx: lea     EN_SIZE(a1),a1
        addq.l  #2,a2
        dbra    d5,.pk_lp
        ; Friendly fire: player-thrown knife hits the OTHER brother (p2_*)!
        bsr.w   weapon_knife_hit_p2
        beq.w   .wu_nx                  ; Z=1 -> hit partner & despawned knife!
        bra.w   .wk_bnd

.wu_ebr:
        ; --- Enemy-thrown Barrel (parabolic arc + 1 bounce + 22 dmg knockdown on Billy!) ---
        move.w  WP_VX(a0),d0
        add.w   d0,WP_X(a0)
        move.w  WP_Z(a0),d0
        add.w   WP_VZ(a0),d0
        move.w  d0,WP_Z(a0)
        tst.w   d0
        bgt.s   .ebr_gr
        tst.w   WP_VZ(a0)
        beq.s   .ebr_ht
        bra.s   .ebr_gn
.ebr_gr:
        btst    #0,wp_grav_tick+1
        beq.s   .ebr_ht
        subq.w  #1,WP_VZ(a0)
        bra.s   .ebr_ht
.ebr_gn:
        clr.w   WP_Z(a0)
        cmpi.w  #-2,WP_VZ(a0)
        bge.s   .ebr_fl
        move.w  #3,WP_VZ(a0)
        tst.w   WP_VX(a0)
        bmi.s   .ebr_bl
        move.w  #3,WP_VX(a0)
        bra.s   .ebr_bs
.ebr_bl:
        move.w  #-3,WP_VX(a0)
.ebr_bs:
        moveq   #SFX_HIT_HEAVY,d0
        bsr.w   audio_play_sfx_idx
        bra.s   .ebr_ht
.ebr_fl:
        clr.w   WP_VZ(a0)
.ebr_ht:
        tst.w   p1_active
        beq.w   .ebr_p2
        tst.w   p1_invuln
        bne.w   .ebr_p2
        tst.w   p1_on_ledge
        bne.w   .ebr_p2
        cmpi.w  #28,p1_z
        bgt.w   .ebr_p2
        move.w  p1_state(pc),d0
        cmpi.w  #PST_KNOCKBACK,d0
        blt.s   .ebr_ok
        cmpi.w  #PST_GETUP,d0
        ble.w   .ebr_p2
.ebr_ok:
        move.w  WP_X(a0),d0
        sub.w   p1_x(pc),d0
        bpl.s   .ebr_ax
        neg.w   d0
.ebr_ax:
        cmpi.w  #22,d0
        bgt.s   .ebr_p2
        move.w  WP_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .ebr_ay
        neg.w   d1
.ebr_ay:
        cmpi.w  #15,d1
        bgt.s   .ebr_p2
        ; HIT ACTIVE PLAYER WITH BARREL!
        subi.w  #22,p1_hp
        bpl.s   .ebr_hp
        clr.w   p1_hp
.ebr_hp:
        move.b  #$ff,hud_dirty_flag
        bsr.w   release_grabbed
        move.w  #-1,p1_pick_slot
        move.w  #3,hitstop_frames
        moveq   #SFX_WALL_BREAK,d0
        bsr.w   audio_play_sfx_idx
        move.w  #PST_KNOCKBACK,p1_state
        clr.w   p1_timer
        move.w  #7,p1_vz
        move.w  #3,p1_vx
        tst.w   WP_VX(a0)
        bpl.s   .ebr_p
        neg.w   p1_vx
.ebr_p: move.w  #3,WP_VZ(a0)
        bra.w   .wu_nx
.ebr_p2:
        tst.w   eu_swapped
        bne.w   .wk_bnd
        tst.w   p2_active
        beq.w   .wk_bnd
        bsr.w   player_swap_ctx
        move.w  #1,eu_swapped
        bra.w   .ebr_ht

.wu_ekn:
        ; --- Enemy-thrown Knife (straight flight -> 22 dmg + knockback on Billy/Jimmy!) ---
        move.w  WP_VX(a0),d0
        add.w   d0,WP_X(a0)
.ek_ht: tst.w   p1_active
        beq.w   .ek_p2
        tst.w   p1_invuln
        bne.w   .ek_p2
        tst.w   p1_on_ledge
        bne.w   .ek_p2
        cmpi.w  #28,p1_z
        bgt.w   .ek_p2
        move.w  p1_state(pc),d0
        cmpi.w  #PST_KNOCKBACK,d0
        blt.s   .ek_ok
        cmpi.w  #PST_GETUP,d0
        ble.w   .ek_p2
.ek_ok: move.w  WP_X(a0),d0
        sub.w   p1_x(pc),d0
        bpl.s   .ek_ax
        neg.w   d0
.ek_ax: cmpi.w  #16,d0
        bgt.s   .ek_p2
        move.w  WP_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .ek_ay
        neg.w   d1
.ek_ay: cmpi.w  #13,d1
        bgt.s   .ek_p2
        ; HIT ACTIVE PLAYER WITH KNIFE!
        subi.w  #22,p1_hp
        bpl.s   .ek_hp
        clr.w   p1_hp
.ek_hp: bset.b  #1,hud_dirty_flag
        bsr.w   release_grabbed
        move.w  #-1,p1_pick_slot
        move.w  #3,hitstop_frames
        moveq   #SFX_HIT_HEAVY,d0
        bsr.w   audio_play_sfx_idx
        move.w  #PST_KNOCKBACK,p1_state
        clr.w   p1_timer
        move.w  #6,p1_vz
        move.w  #2,p1_vx
        tst.w   WP_VX(a0)
        bpl.s   .ek_cl
        neg.w   p1_vx
.ek_cl: clr.w   WP_ACTIVE(a0)           ; despawn knife on hit!
        bra.w   .wu_nx
.ek_p2: tst.w   eu_swapped
        bne.w   .wk_bnd
        tst.w   p2_active
        beq.w   .wk_bnd
        bsr.w   player_swap_ctx
        move.w  #1,eu_swapped
        bra.w   .ek_ht

.wu_expl:
        ; Active 5-frame dynamite explosion (25 ticks total, 5 ticks/frame -> despawn!)
        subq.w  #1,WP_USES(a0)
        bgt.w   .wu_nx
        clr.w   WP_ACTIVE(a0)
        bra.w   .wu_nx

.wu_dyn:
        ; --- Lit Dynamite Stick (arc -> ground fuse -> AoE BLAST w/ friendly fire!) ---
        move.w  WP_VX(a0),d0
        add.w   d0,WP_X(a0)
        tst.w   WP_Z(a0)
        bgt.s   .dy_air
        tst.w   WP_VZ(a0)
        bgt.s   .dy_air
        clr.w   WP_VX(a0)               ; landed -> stop rolling & burn fuse!
        clr.w   WP_Z(a0)
        clr.w   WP_VZ(a0)
        bra.s   .dy_fuse
.dy_air:
        move.w  WP_Z(a0),d0
        add.w   WP_VZ(a0),d0
        move.w  d0,WP_Z(a0)
        btst    #0,wp_grav_tick+1
        beq.s   .dy_fuse
        subq.w  #1,WP_VZ(a0)
.dy_fuse:
        subq.w  #1,WP_USES(a0)
        bgt.w   .wu_nx
        ; KABOOM!! Trigger 5-frame explosion + SFX_EXPLODE + 36 dmg AoE (enemies AND both players!)
        move.w  #5,WP_ACTIVE(a0)
        move.w  #25,WP_USES(a0)
        clr.w   WP_Z(a0)
        move.w  #3,hitstop_frames
        moveq   #SFX_EXPLODE,d0
        bsr.w   audio_play_sfx_idx
        ; Hit all enemies within |dx|<=48, |dy|<=26
        lea     enemies,a1
        lea     en_seek_wpn,a2
        moveq   #MAX_ENEMIES-1,d5
.de_lp: tst.w   EN_ACTIVE(a1)
        beq.s   .de_nx
        move.w  EN_X(a1),d0
        sub.w   WP_X(a0),d0
        bpl.s   .de_ax
        neg.w   d0
.de_ax: cmpi.w  #48,d0
        bgt.s   .de_nx
        move.w  EN_Y(a1),d1
        sub.w   WP_Y(a0),d1
        bpl.s   .de_ay
        neg.w   d1
.de_ay: cmpi.w  #26,d1
        bgt.s   .de_nx
        move.w  #-1,(a2)
        subi.w  #36,EN_HP(a1)
        addi.l  #250,p1_score
        bset.b  #0,hud_dirty_flag
        move.l  a0,-(a7)
        movea.l a1,a0
        bsr.w   enemy_drop_weapon
        movea.l (a7)+,a0
        move.w  #EST_KNOCKBACK,EN_STATE(a1)
        clr.w   EN_TIMER(a1)
        move.w  #8,EN_VZ(a1)
        move.w  #3,EN_VX(a1)
        move.w  EN_X(a1),d0
        cmp.w   WP_X(a0),d0
        bge.s   .de_nx
        neg.w   EN_VX(a1)
.de_nx: lea     EN_SIZE(a1),a1
        addq.l  #2,a2
        dbra    d5,.de_lp
        ; Blast friendly-fire on P1 (and P2 via weapon_blast_p1)
        bsr.w   weapon_blast_p1
        tst.w   p2_active
        beq.w   .wu_nx
        bsr.w   player_swap_ctx
        bsr.w   weapon_blast_p1
        bsr.w   player_swap_ctx
        bra.w   .wu_nx

.wk_bnd:
        move.w  WP_X(a0),d0
        cmpi.w  #WALK_MIN_X,d0
        ble.s   .wk_del
        cmp.w   walk_max_x(pc),d0
        bge.s   .wk_del
        move.w  cam_x(pc),d1
        subi.w  #24,d1
        cmp.w   d1,d0
        blt.s   .wk_del
        addi.w  #PLAY_W+48,d1
        cmp.w   d1,d0
        ble.w   .wu_nx
.wk_del:
        clr.w   WP_ACTIVE(a0)
.wu_nx: tst.w   eu_swapped
        beq.s   .wu_ns
        bsr.w   player_swap_ctx
        clr.w   eu_swapped
.wu_ns: lea     WP_SIZE(a0),a0
        dbra    d6,.wu_lp
        movem.l (a7)+,d0-d6/a0-a2
        rts

; Dynamite AoE blast helper (a0 = exploding weapon) vs active p1_*
weapon_blast_p1:
        tst.w   p1_active
        beq.w   .wb1_r
        tst.w   p1_invuln
        bne.w   .wb1_r
        move.w  p1_state(pc),d0
        cmpi.w  #PST_KNOCKBACK,d0
        blt.s   .wb1_b
        cmpi.w  #PST_GETUP,d0
        ble.w   .wb1_r
.wb1_b: move.w  WP_X(a0),d0
        sub.w   p1_x(pc),d0
        bpl.s   .wb1_x
        neg.w   d0
.wb1_x: cmpi.w  #48,d0
        bgt.w   .wb1_r
        move.w  WP_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .wb1_y
        neg.w   d1
.wb1_y: cmpi.w  #26,d1
        bgt.w   .wb1_r
        subi.w  #28,p1_hp
        bpl.s   .wb1_h
        clr.w   p1_hp
.wb1_h: bset.b  #1,hud_dirty_flag
        bsr.w   release_grabbed
        move.w  #-1,p1_pick_slot
        move.w  #PST_KNOCKBACK,p1_state
        clr.w   p1_timer
        move.w  #7,p1_vz
        move.w  #3,p1_vx
        move.w  p1_x(pc),d0
        cmp.w   WP_X(a0),d0
        bge.s   .wb1_r
        neg.w   p1_vx
.wb1_r: rts

; Friendly-fire helper: player-thrown barrel (a0) vs other brother (p2_*)
weapon_barrel_hit_p2:
        tst.w   p2_active
        beq.w   .wbp_r
        tst.w   p2_invuln
        bne.w   .wbp_r
        tst.w   p2_on_ledge
        bne.w   .wbp_r
        cmpi.w  #28,p2_z
        bgt.w   .wbp_r
        move.w  p2_state(pc),d0
        cmpi.w  #PST_KNOCKBACK,d0
        blt.s   .wbp_b
        cmpi.w  #PST_GETUP,d0
        ble.w   .wbp_r
.wbp_b: move.w  WP_X(a0),d0
        sub.w   p2_x(pc),d0
        bpl.s   .wbp_x
        neg.w   d0
.wbp_x: cmpi.w  #20,d0
        bgt.w   .wbp_r
        move.w  WP_Y(a0),d1
        sub.w   p2_y(pc),d1
        bpl.s   .wbp_y
        neg.w   d1
.wbp_y: cmpi.w  #16,d1
        bgt.w   .wbp_r
        subi.w  #22,p2_hp
        bpl.s   .wbp_h
        clr.w   p2_hp
.wbp_h: bset.b  #1,hud_dirty_flag
        tst.w   p2_grab_slot
        bmi.s   .wbp_g
        bsr.w   player_swap_ctx
        bsr.w   release_grabbed
        bsr.w   player_swap_ctx
.wbp_g: move.w  #-1,p2_pick_slot
        move.w  #3,hitstop_frames
        move.w  p2_x(pc),spark_x
        move.w  p2_y(pc),d0
        subi.w  #34,d0
        move.w  d0,spark_y
        move.w  #6,spark_timer
        moveq   #SFX_WALL_BREAK,d0
        bsr.w   audio_play_sfx_idx
        move.w  #PST_KNOCKBACK,p2_state
        clr.w   p2_timer
        move.w  #7,p2_vz
        move.w  #3,p2_vx
        tst.w   WP_VX(a0)
        bpl.s   .wbp_p
        neg.w   p2_vx
.wbp_p: move.w  #3,WP_VZ(a0)
.wbp_r: rts

; Friendly-fire helper: player-thrown knife (a0) vs other brother (p2_*)
; Returns Z=1 if hit (knife despawned), Z=0 if missed
weapon_knife_hit_p2:
        tst.w   p2_active
        beq.w   .wkp_n
        tst.w   p2_invuln
        bne.w   .wkp_n
        tst.w   p2_on_ledge
        bne.w   .wkp_n
        cmpi.w  #28,p2_z
        bgt.w   .wkp_n
        move.w  p2_state(pc),d0
        cmpi.w  #PST_KNOCKBACK,d0
        blt.s   .wkp_b
        cmpi.w  #PST_GETUP,d0
        ble.w   .wkp_n
.wkp_b: move.w  WP_X(a0),d0
        sub.w   p2_x(pc),d0
        bpl.s   .wkp_x
        neg.w   d0
.wkp_x: cmpi.w  #18,d0
        bgt.w   .wkp_n
        move.w  WP_Y(a0),d1
        sub.w   p2_y(pc),d1
        bpl.s   .wkp_y
        neg.w   d1
.wkp_y: cmpi.w  #14,d1
        bgt.w   .wkp_n
        subi.w  #20,p2_hp
        bpl.s   .wkp_h
        clr.w   p2_hp
.wkp_h: bset.b  #1,hud_dirty_flag
        tst.w   p2_grab_slot
        bmi.s   .wkp_g
        bsr.w   player_swap_ctx
        bsr.w   release_grabbed
        bsr.w   player_swap_ctx
.wkp_g: move.w  #-1,p2_pick_slot
        move.w  #3,hitstop_frames
        move.w  p2_x(pc),spark_x
        move.w  p2_y(pc),d0
        subi.w  #34,d0
        move.w  d0,spark_y
        move.w  #6,spark_timer
        moveq   #SFX_HIT_HEAVY,d0
        bsr.w   audio_play_sfx_idx
        move.w  #PST_KNOCKBACK,p2_state
        clr.w   p2_timer
        move.w  #6,p2_vz
        move.w  #2,p2_vx
        tst.w   WP_VX(a0)
        bpl.s   .wkp_c
        neg.w   p2_vx
.wkp_c: clr.w   WP_ACTIVE(a0)
        moveq   #0,d0                   ; Z=1 (hit)
        rts
.wkp_n: moveq   #1,d0                   ; Z=0 (miss)
        rts

; Try picking up ground weapon/prop within (|dx|<=24, |dy|<=14); returns d0.w=1 (Z=0) if picked up
; Matches 1987 arcade 21j-2-3.25_b1 $675f/$6883:
;   - Oil Drum: immediate attach + 12-tick 3-frame PST_LIFT (f71->f72->f73)
;   - Bat/Whip/Knife: 8-tick kneel PST_PICKUP (f16), attaches at tick 8 ONLY if still unclaimed!
weapon_try_pickup:
        tst.w   p1_on_ledge
        beq.s   .wp_st
        moveq   #0,d0
        rts
.wp_st: movem.l d1-d3/a0,-(a7)
        lea     weapons,a0
        moveq   #MAX_WEAPONS-1,d2
        moveq   #0,d3                   ; slot index
.wp_lp: cmpi.w  #1,WP_ACTIVE(a0)        ; only standing/ground pickups (ignore thrown barrels!)
        bne.w   .wp_nx
        move.w  WP_X(a0),d0
        sub.w   p1_x(pc),d0
        bpl.s   .wp_ax
        neg.w   d0
.wp_ax: cmpi.w  #24,d0
        bgt.s   .wp_nx
        move.w  WP_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .wp_ay
        neg.w   d1
.wp_ay: cmpi.w  #14,d1
        bgt.s   .wp_nx
        cmpi.w  #WPN_BARREL,WP_TYPE(a0)
        beq.s   .wp_hv
        cmpi.w  #WPN_CRATE,WP_TYPE(a0)
        beq.s   .wp_hv
        cmpi.w  #WPN_BOULDER,WP_TYPE(a0)
        bne.s   .wp_lt
.wp_hv: ; Heavy oil drum / wooden crate: immediate attach + 3-frame PST_LIFT (arcade $a44f!)
        clr.w   WP_ACTIVE(a0)
        move.w  WP_TYPE(a0),p1_weapon
        move.w  WP_USES(a0),p1_weapon_uses
        move.w  #-1,p1_pick_slot
        move.w  #PST_LIFT,p1_state
        clr.w   p1_timer
        move.b  #$ff,hud_dirty_flag
        moveq   #SFX_PICKUP,d0
        bsr.w   audio_play_sfx_idx
        bra.s   .wp_ok
.wp_lt: ; Light weapon (Bat/Whip/Knife): kneel crouch PST_PICKUP (8 ticks, arcade $9dec!)
        move.w  d3,p1_pick_slot
        move.w  #PST_PICKUP,p1_state
        clr.w   p1_timer
.wp_ok: movem.l (a7)+,d1-d3/a0
        moveq   #1,d0
        rts
.wp_nx: lea     WP_SIZE(a0),a0
        addq.w  #1,d3
        dbra    d2,.wp_lp
        movem.l (a7)+,d1-d3/a0
        moveq   #0,d0
        rts

; Standing kick checks resting heavy props (crate/drum/boulder -> WP_ACTIVE=6 P1 / 7 P2)
weapon_try_kick:
        movem.l d0-d3/a0,-(a7)
        lea     weapons,a0
        moveq   #MAX_WEAPONS-1,d2
.wtk_lp:
        cmpi.w  #1,WP_ACTIVE(a0)
        bne.w   .wtk_nx
        move.w  WP_TYPE(a0),d0
        cmpi.w  #WPN_BARREL,d0
        beq.s   .wtk_rng
        cmpi.w  #WPN_CRATE,d0
        beq.s   .wtk_rng
        cmpi.w  #WPN_BOULDER,d0
        bne.w   .wtk_nx
.wtk_rng:
        move.w  WP_X(a0),d0
        sub.w   p1_x(pc),d0
        tst.w   p1_facing
        beq.s   .wtk_dx
        neg.w   d0
.wtk_dx:
        cmpi.w  #-8,d0
        blt.w   .wtk_nx
        cmpi.w  #36,d0
        bgt.w   .wtk_nx
        move.w  WP_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .wtk_ay
        neg.w   d1
.wtk_ay:
        cmpi.w  #16,d1
        bgt.w   .wtk_nx
        ; Launch sliding prop forward!
        move.w  #6,d0
        tst.w   p1_id
        beq.s   .wtk_a
        move.w  #7,d0
.wtk_a: move.w  d0,WP_ACTIVE(a0)
        moveq   #3,d0
        tst.w   p1_facing
        beq.s   .wtk_vx
        neg.w   d0
.wtk_vx:
        move.w  d0,WP_VX(a0)
        clr.w   WP_VZ(a0)
        clr.w   WP_Z(a0)
        move.w  #18,WP_USES(a0)
        move.w  WP_X(a0),spark_x
        move.w  WP_Y(a0),d0
        subi.w  #16,d0
        move.w  d0,spark_y
        move.w  #5,spark_timer
        moveq   #SFX_HIT_HEAVY,d0
        bsr.w   audio_play_sfx_idx
        bra.s   .wtk_done
.wtk_nx:
        lea     WP_SIZE(a0),a0
        dbra    d2,.wtk_lp
.wtk_done:
        movem.l (a7)+,d0-d3/a0
        rts

weapons_draw:
        movem.l d0-d4/a0,-(a7)
        lea     weapons,a0
        moveq   #MAX_WEAPONS-1,d4
.wd_lp: tst.w   WP_ACTIVE(a0)
        beq.w   .wd_nx
        cmpi.w  #5,WP_ACTIVE(a0)
        bne.s   .wd_nexp
        ; 5-frame dynamite explosion (WP_USES = 25..1 -> frame 0..4)
        moveq   #25,d0
        sub.w   WP_USES(a0),d0
        divu.w  #5,d0
        andi.w  #7,d0
        cmpi.w  #4,d0
        ble.s   .wd_exok
        moveq   #4,d0
.wd_exok:
        addi.w  #SPR_M2_EXPL0,d0
        moveq   #0,d3
        bra.w   .wd_xy
.wd_nexp:
        cmpi.w  #WPN_CRATE,WP_TYPE(a0)
        bne.s   .wd_ncr
        cmpi.w  #6,WP_ACTIVE(a0)
        bge.s   .wd_crs                 ; kicked crate slides upright at Z=0!
        cmpi.w  #2,WP_ACTIVE(a0)
        bge.s   .wd_crt
.wd_crs:
        move.w  #SPR_M2_CRATE_STAND,d0
        moveq   #0,d3
        bra.w   .wd_xy
.wd_crt:
        move.w  #SPR_M2_CRATE_TUMBLE0,d0
        btst    #3,WP_X+1(a0)
        beq.s   .wd_crz
        move.w  #SPR_M2_CRATE_TUMBLE1,d0
.wd_crz:
        move.w  WP_Z(a0),d3
        bra.w   .wd_xy
.wd_ncr:
        cmpi.w  #WPN_BOULDER,WP_TYPE(a0)
        bne.s   .wd_nbd
        cmpi.w  #2,WP_ACTIVE(a0)
        bge.s   .wd_blt
        move.w  #SPR_M3_BOULDER0,d0
        moveq   #0,d3
        bra.w   .wd_xy
.wd_blt:
        move.w  WP_X(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        addi.w  #SPR_M3_BOULDER0,d0
        move.w  WP_Z(a0),d3
        bra.w   .wd_xy
.wd_nbd:
        cmpi.w  #WPN_DYNAMITE,WP_TYPE(a0)
        bne.s   .wd_ndy
        cmpi.w  #2,WP_ACTIVE(a0)
        bge.s   .wd_dyf
        move.w  #SPR_M2_DYN_GRND,d0
        moveq   #0,d3
        bra.w   .wd_xy
.wd_dyf:
        move.w  #SPR_M2_DYN_LIT0,d0
        tst.w   WP_Z(a0)
        beq.s   .wd_dyb
        move.w  #SPR_M2_DYN_FLY,d0
        bra.s   .wd_dyz
.wd_dyb:
        btst    #2,WP_USES+1(a0)
        beq.s   .wd_dyz
        move.w  #SPR_M2_DYN_LIT1,d0
.wd_dyz:
        move.w  WP_Z(a0),d3
        bra.w   .wd_xy
.wd_ndy:
        cmpi.w  #WPN_BARREL,WP_TYPE(a0)
        bne.s   .wd_nb
        cmpi.w  #2,WP_ACTIVE(a0)
        bge.s   .wd_br
        move.w  #SPR_DRUM_STAND,d0
        moveq   #0,d3
        bra.s   .wd_xy
.wd_br: move.w  WP_X(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        cmpi.w  #1,d0
        bne.s   .wd_r2
        move.w  #SPR_DRUM_ROLL1,d0
        bra.s   .wd_rz
.wd_r2: cmpi.w  #3,d0
        bne.s   .wd_r0
        move.w  #SPR_DRUM_ROLL2,d0
        bra.s   .wd_rz
.wd_r0: move.w  #SPR_DRUM_ROLL0,d0
.wd_rz: move.w  WP_Z(a0),d3
        bra.s   .wd_xy
.wd_nb: cmpi.w  #WPN_KNIFE,WP_TYPE(a0)
        bne.s   .wd_nk
        cmpi.w  #2,WP_ACTIVE(a0)
        bge.s   .wd_kf
        move.w  #SPR_KNIFE_GROUND,d0
        moveq   #0,d3
        bra.s   .wd_xy
.wd_kf: move.w  #SPR_KNIFE_FLY_R,d0
        tst.w   WP_VX(a0)
        bpl.s   .wd_kz
        move.w  #SPR_KNIFE_FLY_L,d0
.wd_kz: move.w  WP_Z(a0),d3
        bra.s   .wd_xy
.wd_nk: move.w  #SPR_BAT_GROUND,d0
        cmpi.w  #WPN_WHIP,WP_TYPE(a0)
        bne.s   .wd_q
        move.w  #SPR_WHIP_COIL,d0
.wd_q:  moveq   #0,d3
.wd_xy: move.w  WP_X(a0),d1
        move.w  WP_Y(a0),d2
        bsr.w   render_queue_sprite
.wd_nx: lea     WP_SIZE(a0),a0
        dbra    d4,.wd_lp
        movem.l (a7)+,d0-d4/a0
        rts

; Queue Billy's current 1:1 sprite ID into render queue
player_draw:
        move.w  p1_invuln(pc),d0
        beq.s   .pd_vis
        btst    #1,d0
        bne.w   .pd_ret                 ; blink during wake-up i-frames
.pd_vis:
        move.w  p1_state(pc),d0
        cmpi.w  #PST_CLIMB,d0
        bne.s   .pd_lf
        move.w  p1_anim(pc),d1
        lsr.w   #3,d1
        andi.w  #3,d1
        add.w   d1,d1
        addi.w  #SPR_BILLY_CLIMB0_R,d1
        move.w  d1,d0
        or.w    p1_remap(pc),d0
        move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        bsr.w   render_queue_sprite
        bra.w   .pd_ret
.pd_lf: cmpi.w  #PST_LIFT,d0
        bne.w   .pd_pk
        move.w  p1_timer(pc),d1
        cmpi.w  #4,d1
        blo.w   .pd_lf0
        cmpi.w  #8,d1
        blo.s   .pd_lf1
        move.w  #SPR_BILLY_LIFT2_R,d0
        add.w   p1_facing(pc),d0
        or.w    p1_remap(pc),d0
        move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        bsr.w   render_queue_sprite
        move.w  #SPR_DRUM_ROLL0,d0
        cmpi.w  #WPN_CRATE,p1_weapon
        bne.s   .pl_c1b
        move.w  #SPR_M2_CRATE_CARRY,d0
        bra.s   .pl_c1
.pl_c1b:
        cmpi.w  #WPN_BOULDER,p1_weapon
        bne.s   .pl_c1
        move.w  #SPR_M3_BOULDER1,d0
.pl_c1: move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        addi.w  #56,d3
        bsr.w   render_queue_sprite
        bra.w   .pd_ret
.pd_lf1:
        move.w  #SPR_BILLY_LIFT_R,d0
        add.w   p1_facing(pc),d0
        or.w    p1_remap(pc),d0
        move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        bsr.w   render_queue_sprite
        move.w  #SPR_DRUM_ROLL0,d0
        cmpi.w  #WPN_CRATE,p1_weapon
        bne.s   .pl_c2b
        move.w  #SPR_M2_CRATE_CARRY,d0
        bra.s   .pl_c2
.pl_c2b:
        cmpi.w  #WPN_BOULDER,p1_weapon
        bne.s   .pl_c2
        move.w  #SPR_M3_BOULDER1,d0
.pl_c2: move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        addi.w  #24,d3
        bsr.w   render_queue_sprite
        bra.w   .pd_ret
.pd_lf0:
        move.w  #SPR_BILLY_LIFT0_R,d0
        add.w   p1_facing(pc),d0
        or.w    p1_remap(pc),d0
        move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        bsr.w   render_queue_sprite
        move.w  #SPR_DRUM_STAND,d0
        cmpi.w  #WPN_CRATE,p1_weapon
        bne.s   .pl_c3b
        move.w  #SPR_M2_CRATE_STAND,d0
        bra.s   .pl_c3
.pl_c3b:
        cmpi.w  #WPN_BOULDER,p1_weapon
        bne.s   .pl_c3
        move.w  #SPR_M3_BOULDER0,d0
.pl_c3: move.w  p1_x(pc),d1
        tst.w   p1_facing
        bne.s   .pd_lf0l
        addi.w  #20,d1
        bra.s   .pd_lf0q
.pd_lf0l:
        subi.w  #20,d1
.pd_lf0q:
        move.w  p1_y(pc),d2
        subq.w  #1,d2                   ; sort behind Billy's gripping arms & hands
        move.w  p1_z(pc),d3
        subq.w  #1,d3                   ; keep exact ground draw_y = p1_y - p1_z
        bsr.w   render_queue_sprite
        bra.w   .pd_ret
.pd_pk: cmpi.w  #PST_PICKUP,d0
        bne.s   .pd_ts
        move.w  #SPR_BILLY_CROUCH_R,d1
        bra.w   .pd_emit
.pd_ts: cmpi.w  #PST_TOSS,d0
        bne.s   .pd_w
        move.w  #SPR_BILLY_TOSS_R,d1
        bra.w   .pd_emit
.pd_w:  cmpi.w  #PST_WALK,d0
        bne.s   .pd_p
        move.w  p1_anim(pc),d1
        lsr.w   #3,d1
        andi.w  #3,d1
        add.w   d1,d1
        cmpi.w  #WPN_BARREL,p1_weapon
        beq.s   .pd_wcr
        cmpi.w  #WPN_CRATE,p1_weapon
        beq.s   .pd_wcr
        cmpi.w  #WPN_BOULDER,p1_weapon
        bne.s   .pd_wbt
.pd_wcr:
        addi.w  #SPR_BILLY_CARRY0_R,d1
        bra.w   .pd_emit_barrel
.pd_wbt:
        cmpi.w  #WPN_BAT,p1_weapon
        bne.s   .pd_wwh
        addi.w  #SPR_BILLY_BAT_WALK0_R,d1
        bra.w   .pd_emit
.pd_wwh:
        cmpi.w  #WPN_WHIP,p1_weapon
        bne.s   .pd_wn
        addi.w  #SPR_BILLY_WHIP_WALK0_R,d1
        bra.w   .pd_emit
.pd_wn: addi.w  #SPR_BILLY_WALK0_R,d1
        bra.w   .pd_emit
.pd_p:  cmpi.w  #PST_PUNCH,d0
        bne.w   .pd_k
        cmpi.w  #WPN_BAT,p1_weapon
        bne.s   .pd_pwh
        move.w  p1_timer(pc),d1
        cmpi.w  #5,d1
        blo.s   .pd_bs0
        cmpi.w  #11,d1
        blo.s   .pd_bs1
        move.w  #SPR_BILLY_BAT_SWING2_R,d1
        bra.w   .pd_emit
.pd_bs1:
        move.w  #SPR_BILLY_BAT_SWING1_R,d1
        bra.w   .pd_emit
.pd_bs0:
        move.w  #SPR_BILLY_BAT_SWING0_R,d1
        bra.w   .pd_emit
.pd_pwh:
        cmpi.w  #WPN_WHIP,p1_weapon
        bne.w   .pd_p0
        ; 3-phase shaded silver-grey + brown-handle arcade whip crack (WIND f17 -> ARC f19 -> SNAP f18)!
        ; Queue Billy FIRST, then whip AFTER at same sort_y so built-in fist cutout grips the brown handle!
        move.w  p1_timer(pc),d1
        cmpi.w  #4,d1
        blo.w   .pwh_wind
        cmpi.w  #7,d1
        blo.w   .pwh_arc
        moveq   #SPR_BILLY_PUNCH2_R,d0
        add.w   p1_facing(pc),d0
        or.w    p1_remap(pc),d0
        move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        bsr.w   render_queue_sprite
        move.w  #SPR_WHIP_SNAP_R,d0
        add.w   p1_facing(pc),d0
        move.w  p1_x(pc),d1
        tst.w   p1_facing
        bne.s   .pwh_fl
        addi.w  #38,d1
        bra.s   .pwh_fq
.pwh_fl:
        subi.w  #38,d1
.pwh_fq:
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        addi.w  #35,d3
        bsr.w   render_queue_sprite
        bra.w   .pd_ret
.pwh_wind:
        moveq   #SPR_BILLY_PUNCH1_R,d0
        add.w   p1_facing(pc),d0
        or.w    p1_remap(pc),d0
        move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        bsr.w   render_queue_sprite
        move.w  #SPR_WHIP_WIND_R,d0
        add.w   p1_facing(pc),d0
        move.w  p1_x(pc),d1
        tst.w   p1_facing
        bne.s   .pwh_wl
        subq.w  #2,d1
        bra.s   .pwh_wq
.pwh_wl:
        addq.w  #2,d1
.pwh_wq:
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        addi.w  #26,d3
        bsr.w   render_queue_sprite
        bra.w   .pd_ret
.pwh_arc:
        moveq   #SPR_BILLY_PUNCH1_R,d0
        add.w   p1_facing(pc),d0
        or.w    p1_remap(pc),d0
        move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        bsr.w   render_queue_sprite
        move.w  #SPR_WHIP_ARC_R,d0
        add.w   p1_facing(pc),d0
        move.w  p1_x(pc),d1
        tst.w   p1_facing
        bne.s   .pwh_al
        subi.w  #14,d1
        bra.s   .pwh_aq
.pwh_al:
        addi.w  #14,d1
.pwh_aq:
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        addi.w  #29,d3
        bsr.w   render_queue_sprite
        bra.w   .pd_ret
.pd_p0: cmpi.w  #2,p1_combo
        blt.s   .pd_p1
        moveq   #SPR_BILLY_UPPERCUT_R,d1
        bra.w   .pd_emit
.pd_p1: move.w  p1_timer(pc),d1
        cmpi.w  #4,d1
        blo.s   .pd_pa
        cmpi.w  #11,d1
        bhi.s   .pd_pa
        moveq   #SPR_BILLY_PUNCH2_R,d1
        bra.w   .pd_emit
.pd_pa: moveq   #SPR_BILLY_PUNCH0_R,d1
        bra.w   .pd_emit
.pd_k:  cmpi.w  #PST_KICK,d0
        bne.s   .pd_hb
        move.w  p1_timer(pc),d1
        cmpi.w  #5,d1
        blo.s   .pd_k0
        cmpi.w  #13,d1
        bhi.s   .pd_k0
        tst.w   p1_kick_combo
        bne.w   .pd_kh
        moveq   #SPR_BILLY_KICK1_R,d1
        bra.w   .pd_emit
.pd_kh: moveq   #SPR_BILLY_HIGHKICK_R,d1
        bra.w   .pd_emit
.pd_k0: moveq   #SPR_BILLY_KICK0_R,d1
        bra.w   .pd_emit
.pd_hb: cmpi.w  #PST_HEADBUTT,d0
        bne.s   .pd_el
        moveq   #SPR_BILLY_HEADBUTT1_R,d1
        cmpi.w  #4,p1_timer
        bge.w   .pd_emit
        moveq   #SPR_BILLY_HEADBUTT0_R,d1
        bra.w   .pd_emit
.pd_el: cmpi.w  #PST_ELBOW,d0
        bne.s   .pd_j
        moveq   #SPR_BILLY_ELBOW1_R,d1
        cmpi.w  #5,p1_timer
        bge.w   .pd_emit
        moveq   #SPR_BILLY_ELBOW0_R,d1
        bra.w   .pd_emit
.pd_j:  cmpi.w  #PST_JUMP,d0
        bne.s   .pd_jk
        moveq   #SPR_BILLY_JUMP_R,d1
        bra.w   .pd_emit
.pd_jk: cmpi.w  #PST_JUMPKICK,d0
        bne.s   .pd_gr
        moveq   #SPR_BILLY_JUMPKICK_R,d1
        bra.w   .pd_emit
.pd_gr: cmpi.w  #PST_GRAB,d0
        bne.w   .pd_kn
        moveq   #SPR_BILLY_GRAB_HOLD_R,d1
        bra.w   .pd_emit
.pd_kn: cmpi.w  #PST_KNEE,d0
        bne.s   .pd_th
        moveq   #SPR_BILLY_GRAB_KNEE_R,d1
        bra.w   .pd_emit
.pd_th: cmpi.w  #PST_THROW,d0
        bne.s   .pd_hu
        moveq   #SPR_BILLY_THROW0_R,d1
        cmpi.w  #11,p1_timer
        blo.w   .pd_emit
        moveq   #SPR_BILLY_THROW1_R,d1
        bra.w   .pd_emit
.pd_hu: cmpi.w  #PST_HURT,d0
        bne.w   .pd_kb
        moveq   #SPR_BILLY_HURT_R,d1
        bra.w   .pd_emit
.pd_kb: cmpi.w  #PST_KNOCKBACK,d0
        bne.s   .pd_ly
        moveq   #SPR_BILLY_KNOCKBACK_R,d1
        bra.w   .pd_emit
.pd_ly: cmpi.w  #PST_LYING,d0
        bne.s   .pd_id
        moveq   #SPR_BILLY_LYING_R,d1
        bra.w   .pd_emit
.pd_id: move.w  #SPR_BILLY_IDLE_R,d1
        cmpi.w  #WPN_BAT,p1_weapon
        bne.s   .pd_idw
        move.w  #SPR_BILLY_BAT_WALK0_R,d1
        bra.w   .pd_emit
.pd_idw:
        cmpi.w  #WPN_WHIP,p1_weapon
        bne.s   .pd_idb
        move.w  #SPR_BILLY_WHIP_WALK0_R,d1
        bra.w   .pd_emit
.pd_idb:
        cmpi.w  #WPN_BARREL,p1_weapon
        beq.s   .pd_icr
        cmpi.w  #WPN_CRATE,p1_weapon
        beq.s   .pd_icr
        cmpi.w  #WPN_BOULDER,p1_weapon
        bne.s   .pd_emit
.pd_icr:
        move.w  #SPR_BILLY_CARRY0_R,d1
.pd_emit_barrel:
        add.w   p1_facing(pc),d1        ; +1 for _L variant!
        move.w  d1,d0
        or.w    p1_remap(pc),d0
        move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        bsr.w   render_queue_sprite
        ; Queue horizontal oil drum / wooden crate / rock boulder on Billy's raised hands!
        move.w  #SPR_DRUM_ROLL0,d0
        cmpi.w  #WPN_CRATE,p1_weapon
        bne.s   .peb_b
        move.w  #SPR_M2_CRATE_CARRY,d0
        bra.s   .peb_d
.peb_b: cmpi.w  #WPN_BOULDER,p1_weapon
        bne.s   .peb_d
        move.w  #SPR_M3_BOULDER1,d0
.peb_d: move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        addi.w  #68,d3
        bsr.w   render_queue_sprite
        bra.s   .pd_ret
.pd_emit:
        add.w   p1_facing(pc),d1        ; +1 for _L variant!
        move.w  d1,d0
        or.w    p1_remap(pc),d0
        move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        bsr.w   render_queue_sprite
        ; If Billy holds a knife or dynamite while walking/idle, render it visibly in his front hand!
        cmpi.w  #WPN_KNIFE,p1_weapon
        beq.s   .pdk_ok
        cmpi.w  #WPN_DYNAMITE,p1_weapon
        bne.s   .pd_ret
.pdk_ok:
        move.w  p1_state(pc),d0
        cmpi.w  #PST_WALK,d0
        bgt.s   .pd_ret
        move.w  #SPR_KNIFE_FLY_R,d0
        cmpi.w  #WPN_DYNAMITE,p1_weapon
        bne.s   .pdk_d
        move.w  #SPR_M2_DYN_LIT0,d0
        bra.s   .pdk_x
.pdk_d: add.w   p1_facing(pc),d0
.pdk_x: move.w  p1_x(pc),d1
        tst.w   p1_facing
        bne.s   .pdk_l
        addi.w  #12,d1
        bra.s   .pdk_q
.pdk_l: subi.w  #12,d1
.pdk_q: move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        addi.w  #28,d3
        bsr.w   render_queue_sprite
.pd_ret:
        rts
