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
        clr.w   p1_z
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
        clr.w   p1_invuln
        clr.w   p1_swing_id
        clr.w   p1_turn_grace
        clr.w   p1_tap_timer
        clr.b   p1_tap_dir
        clr.b   p1_prev_dir
        clr.w   p1_on_ledge
        clr.w   p1_weapon
        clr.w   p1_weapon_uses
        move.b  #$ff,hud_dirty_flag
        clr.l   p1_score
        clr.w   spark_timer
        rts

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
        bra.w   pu_done

; --- IDLE / WALK ---
pu_idle_walk:
        move.b  p1_btn_edge(pc),d1
        move.b  p1_btn_held(pc),d3
        move.b  p1_dir(pc),d2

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
        ; Jump? (snappy ~42-px arcade arc, rise immediately on frame 0!)
        btst    #BTN_JUMP,d1
        beq.s   .iw_np
        move.w  #PST_JUMP,p1_state
        move.w  #6,p1_vz
        move.w  #6,p1_z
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
        bne.s   .start_elbow
        bra.s   .el_chk_grace
.el_chk_r:
        btst    #DIR_RIGHT,d2
        bne.s   .start_elbow
.el_chk_grace:
        tst.w   p1_turn_grace
        beq.s   .start_punch
        eori.w  #1,p1_facing            ; restore pre-turn facing so elbow strikes behind!
        clr.w   p1_turn_grace
        bra.s   .start_elbow
.start_punch:
        ; Try picking up a ground weapon before punching!
        tst.w   p1_weapon
        bne.s   .sp_sw
        bsr.w   weapon_try_pickup
        bne.w   pu_done
.sp_sw: move.w  #PST_PUNCH,p1_state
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

.iw_mv: ; Movement
        moveq   #0,d3                   ; moved flag
        btst    #DIR_LEFT,d2
        beq.s   .mv_r
        subq.w  #2,p1_x
        tst.w   p1_facing
        bne.s   .mv_l_ok
        move.w  #6,p1_turn_grace        ; 6-frame grace for Back Elbow Smash
.mv_l_ok:
        move.w  #1,p1_facing
        moveq   #1,d3
        bra.s   .mv_y
.mv_r:  btst    #DIR_RIGHT,d2
        beq.s   .mv_y
        addq.w  #2,p1_x
        tst.w   p1_facing
        beq.s   .mv_r_ok
        move.w  #6,p1_turn_grace        ; 6-frame grace for Back Elbow Smash
.mv_r_ok:
        clr.w   p1_facing
        moveq   #1,d3
.mv_y:  btst    #DIR_UP,d2
        beq.s   .mv_d
        ; Check ladder climb UP from street!
        tst.w   p1_on_ledge
        bne.s   .mv_up_mv
        cmpi.w  #186,p1_y
        bgt.s   .mv_up_mv
        bsr.w   check_near_ladder
        beq.s   .mv_up_mv
        move.w  d0,p1_x
        move.w  #PST_CLIMB,p1_state
        clr.w   p1_timer
        bra.w   pu_done
.mv_up_mv:
        subq.w  #1,p1_y
        moveq   #1,d3
        bra.s   .mv_done
.mv_d:  btst    #DIR_DOWN,d2
        beq.s   .mv_done
        ; Check ladder climb DOWN from upper roof ledge!
        tst.w   p1_on_ledge
        beq.s   .mv_dn_mv
        cmpi.w  #90,p1_y
        blt.s   .mv_dn_mv
        bsr.w   check_near_ladder
        beq.s   .mv_dn_mv
        move.w  d0,p1_x
        clr.w   p1_on_ledge
        move.w  #PST_CLIMB,p1_state
        clr.w   p1_timer
        bra.w   pu_done
.mv_dn_mv:
        addq.w  #1,p1_y
        moveq   #1,d3
.mv_done:
        bsr.w   player_clamp_bounds
        ; Walk off the upper concrete roof ledge -> smooth drop back to street!
        tst.w   p1_on_ledge
        beq.s   .mv_no_drop
        cmpi.w  #LEDGE_MIN_X,p1_x
        blt.s   .mv_drop
        cmpi.w  #LEDGE_MAX_X,p1_x
        bgt.s   .mv_drop
        cmpi.w  #LEDGE_MAX_Y,p1_y
        ble.s   .mv_no_drop
.mv_drop:
        clr.w   p1_on_ledge
        move.w  #LEDGE_EXIT_Y,d0
        sub.w   p1_y(pc),d0
        move.w  d0,p1_z
        move.w  #LEDGE_EXIT_Y,p1_y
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
        bsr.w   player_try_grab
        bra.w   pu_done
.set_idle:
        move.w  #PST_IDLE,p1_state
        clr.w   p1_anim
        bra.w   pu_done

; --- Try to grab nearby STUNNED enemy ---
player_try_grab:
        lea     enemies,a0
        moveq   #MAX_ENEMIES-1,d4
        moveq   #0,d5                   ; slot index
.tg_lp: tst.w   EN_ACTIVE(a0)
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
        ; Face enemy & position held enemy tightly in front of Billy
        move.w  EN_X(a0),d0
        cmp.w   p1_x(pc),d0
        blt.s   .tg_fl
        clr.w   p1_facing
        move.w  p1_x(pc),d0
        addi.w  #18,d0
        move.w  d0,EN_X(a0)
        clr.w   EN_FACING(a0)           ; bent-over facing same direction as Billy
        bra.s   .tg_sfx
.tg_fl: move.w  #1,p1_facing
        move.w  p1_x(pc),d0
        subi.w  #18,d0
        move.w  d0,EN_X(a0)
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
        moveq   #26,d1
        moveq   #1,d2
        bra.s   .pp_wpn_hit
.pp_whip:
        moveq   #64,d0
        moveq   #22,d1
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
        moveq   #12,d1                  ; damage
        moveq   #0,d2                   ; knockdown flag
        cmpi.w  #2,p1_combo
        blt.s   .pp_hit
        moveq   #18,d1                  ; uppercut finisher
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
        cmpi.w  #7,d0
        bne.s   .pk_end
        moveq   #42,d0                  ; longer reach!
        tst.w   p1_kick_combo
        bne.s   .pk_hi
        moveq   #12,d1                  ; front kick damage
        moveq   #0,d2                   ; no knockdown on hit 1
        bra.s   .pk_hit
.pk_hi: moveq   #18,d1                  ; high roundhouse damage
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
.ph_cl: bsr.w   player_clamp_bounds
.ph_nl: cmpi.w  #5,d0
        bne.s   .ph_end
        moveq   #36,d0
        moveq   #20,d1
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
        moveq   #22,d1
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
        moveq   #18,d1
        moveq   #1,d2
        bsr.w   player_check_hit
jp_phys:
        move.w  p1_vx(pc),d0
        add.w   d0,p1_x
        bsr.w   player_clamp_bounds
        move.w  p1_vz(pc),d0
        add.w   d0,p1_z
        addq.w  #1,p1_timer
        ; Gravity every 2nd frame for hangy arcade jump
        btst    #0,p1_timer+1
        beq.s   .jp_chk
        subq.w  #1,p1_vz
.jp_chk:
        tst.w   p1_z
        bgt.w   pu_done
        clr.w   p1_z
        clr.w   p1_vz
        ; If Billy jumped off the sides of the upper ledge, drop cleanly to the street!
        tst.w   p1_on_ledge
        beq.s   .jp_land
        cmpi.w  #LEDGE_MIN_X,p1_x
        blt.s   .jp_drop
        cmpi.w  #LEDGE_MAX_X,p1_x
        ble.s   .jp_land
.jp_drop:
        clr.w   p1_on_ledge
        move.w  #LEDGE_EXIT_Y,d0
        sub.w   p1_y(pc),d0
        move.w  d0,p1_z
        move.w  #LEDGE_EXIT_Y,p1_y
        clr.w   p1_vz
        bra.w   pu_done
.jp_land:
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done

; --- LADDER CLIMB (Screen 4 left ladder x=528 & right ladder x=776) ---
pu_climb:
        move.b  p1_btn_edge(pc),d1
        btst    #BTN_JUMP,d1
        beq.s   .pc_nj
        move.w  #LEDGE_EXIT_Y,d0
        sub.w   p1_y(pc),d0
        move.w  d0,p1_z
        move.w  #LEDGE_EXIT_Y,p1_y
        clr.w   p1_vz
        clr.w   p1_vx
        move.w  #PST_JUMP,p1_state
        clr.w   p1_timer
        bra.w   pu_done
.pc_nj: move.b  p1_dir(pc),d2
        btst    #DIR_UP,d2
        beq.s   .pc_dn
        subq.w  #1,p1_y
        addq.w  #1,p1_anim
        cmpi.w  #90,p1_y
        bgt.w   pu_done
        move.w  #1,p1_on_ledge
        move.w  #88,p1_y
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done
.pc_dn: btst    #DIR_DOWN,d2
        beq.w   pu_done
        addq.w  #1,p1_y
        addq.w  #1,p1_anim
        cmpi.w  #LEDGE_EXIT_Y,p1_y
        blt.w   pu_done
        clr.w   p1_on_ledge
        move.w  #LEDGE_EXIT_Y,p1_y
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        bra.w   pu_done

; Check if Billy is within 12 px of either M1 ladder -> d0.w=ladder_x, Z=0 if yes
check_near_ladder:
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
.nl_no: moveq   #0,d0
        rts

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
        move.w  EN_X(a0),spark_x
        move.w  EN_Y(a0),d0
        subi.w  #26,d0
        move.w  d0,spark_y
        move.w  #6,spark_timer
        move.w  #3,hitstop_frames
        tst.w   EN_HP(a0)
        ble.s   .pg_ko
        bra.w   pu_done
.pg_ko:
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
        move.w  #10,EN_VZ(a0)
        ; Launch OVER Billy's shoulder (opposite Billy's facing!)
        move.w  #-4,EN_VX(a0)
        tst.w   p1_facing
        beq.s   .pg_ts
        move.w  #4,EN_VX(a0)
.pg_ts: moveq   #SFX_HIT_HEAVY,d0
        bsr.w   audio_play_sfx_idx
        subi.w  #24,EN_HP(a0)
        addi.l  #250,p1_score
        move.b  #$ff,hud_dirty_flag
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
        move.w  p1_vx(pc),d0
        add.w   d0,p1_x
        bsr.w   player_clamp_bounds
        move.w  p1_vz(pc),d0
        add.w   d0,p1_z
        addq.w  #1,p1_timer
        btst    #0,p1_timer+1
        beq.s   .kb_chk
        subq.w  #1,p1_vz
.kb_chk:
        tst.w   p1_z
        bgt.w   pu_done
        clr.w   p1_z
        clr.w   p1_vz
        ; If knocked off the side of the upper roof ledge, continue falling cleanly to street!
        tst.w   p1_on_ledge
        beq.s   .kb_lnd
        cmpi.w  #LEDGE_MIN_X,p1_x
        blt.s   .kb_drp
        cmpi.w  #LEDGE_MAX_X,p1_x
        ble.s   .kb_lnd
.kb_drp:
        clr.w   p1_on_ledge
        move.w  #LEDGE_EXIT_Y,d0
        sub.w   p1_y(pc),d0
        move.w  d0,p1_z
        move.w  #LEDGE_EXIT_Y,p1_y
        clr.w   p1_vz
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
        ; Out of HP: spend a spare life if available, else GAME OVER!
        tst.w   p1_lives
        beq.s   .pl_go
        subq.w  #1,p1_lives
        move.w  #100,p1_hp
        move.b  #$ff,hud_dirty_flag
        bra.s   .pl_up
.pl_go: move.w  #MODE_GAMEOVER,game_mode
        move.b  #$ff,hud_dirty_flag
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
        bsr.s   get_grabbed_enemy
        beq.s   .rg_clr
        move.w  #EST_WALK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
.rg_clr:
        move.w  #-1,p1_grab_slot
        rts

; Check Billy attack hitbox against all active enemies
; In: d0.w=reach, d1.w=damage, d2.w=knockdown(0/1)
player_check_hit:
        movem.l d3-d6/a0,-(a7)
        move.w  d0,d3                   ; reach
        move.w  d1,d4                   ; dmg
        move.w  d2,d5                   ; kd
        lea     enemies,a0
        moveq   #MAX_ENEMIES-1,d6
.ch_lp: tst.w   EN_ACTIVE(a0)
        beq.w   .ch_nxt
        move.w  EN_STATE(a0),d0
        cmpi.w  #EST_DOOR_EXIT,d0       ; don't allow punching Linda through the half-open door!
        bne.s   .ch_st1
        cmpi.w  #184,EN_Y(a0)
        blt.w   .ch_nxt
        bra.s   .ch_st_ok
.ch_st1:
        cmpi.w  #EST_KNOCKBACK,d0       ; never interrupt airborne KNOCKBACK/LYING/GETUP (prevents floating enemies!)
        bge.w   .ch_nxt
        cmpi.w  #EST_THROWN,d0
        beq.w   .ch_nxt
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
        sub.w   d4,EN_HP(a0)
        addi.l  #50,p1_score
        move.b  #$ff,hud_dirty_flag
        move.w  EN_X(a0),spark_x
        move.w  EN_Y(a0),d0
        subi.w  #38,d0
        move.w  d0,spark_y
        move.w  #6,spark_timer
        move.w  #3,hitstop_frames

        tst.w   EN_HP(a0)
        ble.s   .ch_ko
        tst.w   d5
        bne.s   .ch_kb
        addq.w  #1,EN_HIT_CNT(a0)
        cmpi.w  #2,EN_HIT_CNT(a0)
        blt.s   .ch_hurt
        ; 2 light hits -> STUNNED (ready to hair-grab!)
        clr.w   EN_HIT_CNT(a0)
        move.w  #EST_STUNNED,EN_STATE(a0)
        move.w  #110,EN_TIMER(a0)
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
.ch_ko: addi.l  #200,p1_score
        move.b  #$ff,hud_dirty_flag
        moveq   #SFX_DEATH_M,d0
        cmpi.w  #ETYPE_LINDA,EN_TYPE(a0)
        bne.s   .ch_kds
        moveq   #SFX_DEATH_F,d0
.ch_kds:
        bsr.w   audio_play_sfx_idx
        bra.s   .ch_kb2
.ch_kb: moveq   #SFX_HIT_HEAVY,d0
        cmpi.w  #WPN_BAT,p1_weapon
        bne.s   .ch_kbs
        moveq   #SFX_BAT_HIT,d0         ; cmd $8d baseball bat SMACK!
.ch_kbs:
        bsr.w   audio_play_sfx_idx
.ch_kb2:
        bsr.w   enemy_drop_weapon
.ch_nwp:
        move.w  #EST_KNOCKBACK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        move.w  #7,EN_VZ(a0)
        move.w  #3,EN_VX(a0)
        tst.w   p1_facing
        beq.w   .ch_nxt
        neg.w   EN_VX(a0)
.ch_nxt:
        lea     EN_SIZE(a0),a0
        dbra    d6,.ch_lp
        movem.l (a7)+,d3-d6/a0
        rts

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
        cmpi.w  #LEDGE_MIN_Y,p1_y
        bge.s   .pc_ok
        move.w  #LEDGE_MIN_Y,p1_y
        bra.s   .pc_ok
.pc_u_st:
        cmpi.w  #WALK_MIN_Y,p1_y
        bge.s   .pc_d
        move.w  #WALK_MIN_Y,p1_y
.pc_d:  cmpi.w  #WALK_MAX_Y,p1_y
        ble.s   .pc_ok
        move.w  #WALK_MAX_Y,p1_y
.pc_ok: rts

; ============================================================================
; Ground Weapon Helpers (2 slots: Baseball Bat & Whip!)
; ============================================================================
weapons_clear_all:
        lea     weapons,a0
        moveq   #MAX_WEAPONS-1,d0
.wc_lp: clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        dbra    d0,.wc_lp
        rts

; Spawn ground weapon: d0.w=type, d1.w=x, d2.w=y, d3.w=uses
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
.ws_ret:
        movem.l (a7)+,d4/a0
        rts

; Try picking up ground weapon within (|dx|<=24, |dy|<=14); returns d0.w=1 (Z=0) if picked up
weapon_try_pickup:
        movem.l d1-d2/a0,-(a7)
        lea     weapons,a0
        moveq   #MAX_WEAPONS-1,d2
.wp_lp: tst.w   WP_ACTIVE(a0)
        beq.s   .wp_nx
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
        ; Pick it up!
        clr.w   WP_ACTIVE(a0)
        move.w  WP_TYPE(a0),p1_weapon
        move.w  WP_USES(a0),p1_weapon_uses
        move.b  #$ff,hud_dirty_flag
        moveq   #SFX_PICKUP,d0
        bsr.w   audio_play_sfx_idx
        movem.l (a7)+,d1-d2/a0
        moveq   #1,d0
        rts
.wp_nx: lea     WP_SIZE(a0),a0
        dbra    d2,.wp_lp
        movem.l (a7)+,d1-d2/a0
        moveq   #0,d0
        rts

weapons_draw:
        movem.l d0-d4/a0,-(a7)
        lea     weapons,a0
        moveq   #MAX_WEAPONS-1,d4
.wd_lp: tst.w   WP_ACTIVE(a0)
        beq.s   .wd_nx
        move.w  #SPR_BAT_GROUND,d0
        cmpi.w  #WPN_WHIP,WP_TYPE(a0)
        bne.s   .wd_q
        move.w  #SPR_WHIP_COIL,d0
.wd_q:  move.w  WP_X(a0),d1
        move.w  WP_Y(a0),d2
        moveq   #0,d3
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
        bne.s   .pd_w
        move.w  p1_anim(pc),d1
        lsr.w   #3,d1
        andi.w  #3,d1
        add.w   d1,d1
        addi.w  #SPR_BILLY_CLIMB0_R,d1
        move.w  d1,d0
        move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        bsr.w   render_queue_sprite
        bra.w   .pd_ret
.pd_w:  cmpi.w  #PST_WALK,d0
        bne.s   .pd_p
        move.w  p1_anim(pc),d1
        lsr.w   #3,d1
        andi.w  #3,d1
        add.w   d1,d1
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
        bra.s   .pd_emit
.pd_idw:
        cmpi.w  #WPN_WHIP,p1_weapon
        bne.s   .pd_emit
        move.w  #SPR_BILLY_WHIP_WALK0_R,d1
.pd_emit:
        add.w   p1_facing(pc),d1        ; +1 for _L variant!
        move.w  d1,d0
        move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_z(pc),d3
        bsr.w   render_queue_sprite
.pd_ret:
        rts
