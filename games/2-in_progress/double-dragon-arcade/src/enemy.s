; ============================================================================
; Double Dragon Arcade (Native 68k Atari STE) — Enemy AI & Wave Director
; 4 authentic Mission 1 waves:
;   Wave 1 (cam 160): 2x Williams + 1x Roper
;   Wave 2 (cam 460): Linda (whip!) + Williams + Roper (near VW Beetle)
;   Wave 3 (cam 600): WALL BREAK! Abobo bursts out + Williams backup!
;   Wave 4 (cam 960): Courtyard showdown (Abobo + Roper + Linda) -> CLEAR!
; ============================================================================

enemies_clear_all:
        lea     enemies,a0
        move.w  #(MAX_ENEMIES*EN_SIZE/4)-1,d0
.ec:    clr.l   (a0)+
        dbra    d0,.ec
        rts

; Spawn enemy: d0.w=type, d1.w=x, d2.w=y, d3.w=ai_phase
enemy_spawn:
        movem.l d4/a0,-(a7)
        lea     enemies,a0
        moveq   #MAX_ENEMIES-1,d4
.es_lp: tst.w   EN_ACTIVE(a0)
        beq.s   .es_ok
        lea     EN_SIZE(a0),a0
        dbra    d4,.es_lp
        bra.w   .es_ret
.es_ok: move.w  #1,EN_ACTIVE(a0)
        move.w  d0,EN_TYPE(a0)
        move.w  d1,EN_X(a0)
        move.w  d2,EN_Y(a0)
        clr.w   EN_Z(a0)
        clr.w   EN_VX(a0)
        clr.w   EN_VZ(a0)
        move.w  #EST_WALK,EN_STATE(a0)
        clr.w   EN_FACING(a0)
        clr.w   EN_TIMER(a0)
        clr.w   EN_ANIM(a0)
        clr.w   EN_HIT_CNT(a0)
        move.w  #35,EN_COOLDOWN(a0)
        clr.w   EN_FLASH(a0)
        move.w  #-1,EN_HIT_ID(a0)
        move.w  d3,EN_AI_PHASE(a0)
        clr.w   EN_WEAPON(a0)
        ; Give Linda a whip ONLY if no whip is currently held by Billy or on the ground!
        cmpi.w  #ETYPE_LINDA,d0
        bne.s   .es_hp
        cmpi.w  #WPN_WHIP,p1_weapon
        beq.s   .es_hp
        tst.w   weapons+WP_ACTIVE
        beq.s   .es_w2
        cmpi.w  #WPN_WHIP,weapons+WP_TYPE
        beq.s   .es_hp
.es_w2: tst.w   weapons+WP_SIZE+WP_ACTIVE
        beq.s   .es_gw
        cmpi.w  #WPN_WHIP,weapons+WP_SIZE+WP_TYPE
        beq.s   .es_hp
.es_gw: move.w  #WPN_WHIP,EN_WEAPON(a0)
.es_hp:
        ; Per-archetype HP
        moveq   #48,d4                  ; Williams
        cmpi.w  #ETYPE_ROPER,d0
        bne.s   .hp1
        moveq   #56,d4
.hp1:   cmpi.w  #ETYPE_LINDA,d0
        bne.s   .hp2
        moveq   #44,d4
.hp2:   cmpi.w  #ETYPE_ABOBO,d0
        bne.s   .hp3
        moveq   #110,d4
.hp3:   move.w  d4,EN_HP(a0)
        move.w  d4,EN_MAX_HP(a0)
.es_ret:
        movem.l (a7)+,d4/a0
        rts

; Count active living enemies -> d0.w
enemies_count_active:
        movem.l d1/a0,-(a7)
        moveq   #0,d0
        lea     enemies,a0
        moveq   #MAX_ENEMIES-1,d1
.ca_lp: tst.w   EN_ACTIVE(a0)
        beq.s   .ca_nxt
        addq.w  #1,d0
.ca_nxt:
        lea     EN_SIZE(a0),a0
        dbra    d1,.ca_lp
        movem.l (a7)+,d1/a0
        rts

; Mission 1 Wave Director
wave_update:
        bsr.s   enemies_count_active
        move.w  d0,dbg_enemy_cnt
        tst.w   wave_active
        bne.w   .wu_act

        ; Unlocked: check if camera reached next wave trigger!
        move.w  wave_idx(pc),d0
        cmpi.w  #4,d0
        bge.w   .wu_clear
        move.w  d0,d1
        add.w   d1,d1
        lea     wave_cam_locks(pc),a0
        move.w  (a0,d1.w),d2
        cmp.w   cam_x(pc),d2
        bgt.w   .wu_ret

        ; Lock camera & spawn this wave!
        move.w  d2,cam_lock_x
        move.w  #1,wave_active
        cmpi.w  #0,d0
        beq.s   .sp_w1
        cmpi.w  #1,d0
        beq.s   .sp_w2
        cmpi.w  #2,d0
        beq.w   .sp_w3
        bra.w   .sp_w4

.sp_w1: move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        addi.w  #340,d1
        move.w  #212,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_ROPER,d0
        move.w  cam_x(pc),d1
        addi.w  #364,d1
        move.w  #232,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        subi.w  #24,d1
        move.w  #200,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
        rts

.sp_w2: ; WAVE 2 — Swing open the FULL green double doorway, THEN walk Linda straight south out of it!
        bsr.w   render_open_door
        move.w  #1,door_anim_timer
        move.w  #ETYPE_LINDA,d0
        move.w  #568,d1
        move.w  #176,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        ; Put Linda (slot 0) in EST_DOOR_EXIT: wait inside while door swings HALF -> OPEN,
        ; then walk straight south (x=568 locked) until cleanly out on the street (y=196)!
        move.w  #EST_DOOR_EXIT,enemies+EN_STATE
        clr.w   enemies+EN_TIMER
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        addi.w  #368,d1
        move.w  #234,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_ROPER,d0
        move.w  cam_x(pc),d1
        subi.w  #20,d1
        move.w  #204,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
        rts

.sp_w3: ; WAVE 3 — ABOBO BREAKS THROUGH THE BRICK WALL (x=720..768)!
        bsr.w   render_break_wall
        moveq   #SFX_WALL_BREAK,d0
        bsr.w   audio_play_sfx_idx
        move.w  #ETYPE_ABOBO,d0
        move.w  #736,d1
        move.w  #194,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        addi.w  #352,d1
        move.w  #228,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        rts

.sp_w4: moveq   #3,d0                   ; Song 3 = cmd $0e (Boss Theme - Abobo!)
        bsr.w   audio_play_song
        move.w  #ETYPE_ABOBO,d0
        move.w  cam_x(pc),d1
        addi.w  #340,d1
        move.w  #210,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_LINDA,d0
        move.w  cam_x(pc),d1
        addi.w  #364,d1
        move.w  #234,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_ROPER,d0
        move.w  cam_x(pc),d1
        subi.w  #20,d1
        move.w  #220,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
        rts

.wu_act:
        tst.w   d0                      ; all enemies defeated?
        bne.w   .wu_ret
        clr.w   wave_active
        addq.w  #1,wave_idx
        move.b  #$ff,hud_dirty_flag
        cmpi.w  #4,wave_idx
        blt.w   .wu_ret
.wu_clear:
        move.w  #MODE_CLEAR,game_mode
        move.b  #$ff,hud_dirty_flag
        moveq   #2,d0                   ; Song 2 = cmd $0c (Mission Complete Fanfare!)
        bsr.w   audio_play_song
.wu_ret:
        rts

wave_cam_locks: dc.w 160, 440, 560, 960

; Update all active enemies
enemies_update:
        movem.l d0-d6/a0-a1,-(a7)
        lea     enemies,a0
        moveq   #MAX_ENEMIES-1,d6
eu_lp:  tst.w   EN_ACTIVE(a0)
        beq.w   eu_nxt

        tst.w   EN_COOLDOWN(a0)
        beq.s   .eu_ncd
        subq.w  #1,EN_COOLDOWN(a0)
.eu_ncd:
        move.w  EN_STATE(a0),d0
        cmpi.w  #EST_WALK,d0
        beq.w   eu_walk
        cmpi.w  #EST_WINDUP,d0
        beq.w   eu_windup
        cmpi.w  #EST_ATTACK,d0
        beq.w   eu_attack
        cmpi.w  #EST_HURT,d0
        beq.w   eu_hurt
        cmpi.w  #EST_STUNNED,d0
        beq.w   eu_stunned
        cmpi.w  #EST_HELD,d0
        beq.w   eu_held
        cmpi.w  #EST_THROWN,d0
        beq.w   eu_thrown
        cmpi.w  #EST_KNOCKBACK,d0
        beq.w   eu_knockback
        cmpi.w  #EST_LYING,d0
        beq.w   eu_lying
        cmpi.w  #EST_GETUP,d0
        beq.w   eu_getup
        cmpi.w  #EST_DOOR_EXIT,d0
        beq.w   eu_door_exit
        bra.w   eu_nxt

; Emerging straight south out of Screen 4 doorway (obeys physical door Z-order & jambs!)
eu_door_exit:
        addq.w  #1,EN_TIMER(a0)
        cmpi.w  #11,EN_TIMER(a0)        ; wait inside dark doorway while doors swing HALF -> OPEN!
        blo.w   eu_nxt
        addq.w  #1,EN_ANIM(a0)
        addq.w  #1,EN_Y(a0)             ; walk straight south (x=568 locked, never clips wall/door!)
        cmpi.w  #196,EN_Y(a0)
        blt.w   eu_nxt
        move.w  #EST_WALK,EN_STATE(a0)  ; cleanly on the cobblestone street -> enter combat!
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt

eu_walk:
        ; Target point flanking Billy
        move.w  p1_x(pc),d0
        move.w  EN_AI_PHASE(a0),d2
        btst    #0,d2
        beq.s   .ew_r
        subi.w  #30,d0
        bra.s   .ew_t
.ew_r:  addi.w  #30,d0
.ew_t:  move.w  p1_y(pc),d1
        ; Move toward target X/Y every other tick for fair arcade speed
        addq.w  #1,EN_ANIM(a0)
        btst    #0,EN_ANIM+1(a0)
        beq.s   .ew_face
        cmp.w   EN_X(a0),d0
        bgt.s   .ew_px
        blt.s   .ew_nx
        bra.s   .ew_my
.ew_px: addq.w  #1,EN_X(a0)
        bra.s   .ew_my
.ew_nx: subq.w  #1,EN_X(a0)
.ew_my: cmp.w   EN_Y(a0),d1
        bgt.s   .ew_py
        blt.s   .ew_ny
        bra.s   .ew_face
.ew_py: addq.w  #1,EN_Y(a0)
        bra.s   .ew_face
.ew_ny: subq.w  #1,EN_Y(a0)
.ew_face:
        move.w  p1_x(pc),d0
        cmp.w   EN_X(a0),d0
        blt.s   .ew_fl
        clr.w   EN_FACING(a0)
        bra.s   .ew_chk
.ew_fl: move.w  #1,EN_FACING(a0)
.ew_chk:
        ; Clamp Y
        cmpi.w  #WALK_MIN_Y,EN_Y(a0)
        bge.s   .ew_cy
        move.w  #WALK_MIN_Y,EN_Y(a0)
.ew_cy: cmpi.w  #WALK_MAX_Y,EN_Y(a0)
        ble.s   .ew_at
        move.w  #WALK_MAX_Y,EN_Y(a0)
.ew_at: ; Ready to attack?
        tst.w   EN_COOLDOWN(a0)
        bne.w   eu_nxt
        move.w  p1_state(pc),d0
        cmpi.w  #PST_KNOCKBACK,d0
        bge.w   eu_nxt
        move.w  EN_X(a0),d0
        sub.w   p1_x(pc),d0
        bpl.s   .ew_ax
        neg.w   d0
.ew_ax: moveq   #36,d2
        cmpi.w  #WPN_WHIP,EN_WEAPON(a0)
        bne.s   .ew_r2
        moveq   #46,d2                  ; Whip reach (only while armed!)
.ew_r2: cmp.w   d2,d0
        bgt.w   eu_nxt
        move.w  EN_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .ew_ay
        neg.w   d1
.ew_ay: cmpi.w  #12,d1
        bgt.w   eu_nxt
        move.w  #EST_WINDUP,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt

eu_windup:
        addq.w  #1,EN_TIMER(a0)
        cmpi.w  #18,EN_TIMER(a0)
        blo.w   eu_nxt
        move.w  #EST_ATTACK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        moveq   #SFX_PUNCH,d0
        cmpi.w  #WPN_WHIP,EN_WEAPON(a0)
        bne.s   .ea_s
        moveq   #SFX_WHIP,d0
.ea_s:  bsr.w   audio_play_sfx_idx
        bra.w   eu_nxt

eu_attack:
        addq.w  #1,EN_TIMER(a0)
        cmpi.w  #4,EN_TIMER(a0)
        bne.w   .ea_end
        ; Check hit on Billy (immune during KNOCKBACK..GETUP, or at peak jump p1_z > 28)
        tst.w   p1_invuln
        bne.w   .ea_end
        move.w  p1_state(pc),d0
        cmpi.w  #PST_KNOCKBACK,d0
        blt.s   .ea_st_ok
        cmpi.w  #PST_GETUP,d0
        ble.w   .ea_end
.ea_st_ok:
        cmpi.w  #28,p1_z
        bgt.w   .ea_end
        move.w  EN_X(a0),d0
        sub.w   p1_x(pc),d0
        bpl.s   .ea_ax
        neg.w   d0
.ea_ax: moveq   #40,d2
        cmpi.w  #WPN_WHIP,EN_WEAPON(a0)
        bne.s   .ea_r2
        moveq   #50,d2
.ea_r2: cmp.w   d2,d0
        bgt.w   .ea_end
        move.w  EN_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .ea_ay
        neg.w   d1
.ea_ay: cmpi.w  #13,d1
        bgt.w   .ea_end
        ; Hit Billy!
        moveq   #8,d0
        cmpi.w  #ETYPE_ABOBO,EN_TYPE(a0)
        bne.s   .ea_dm
        moveq   #16,d0
.ea_dm: sub.w   d0,p1_hp
        bpl.s   .ea_hp
        clr.w   p1_hp
.ea_hp: move.b  #$ff,hud_dirty_flag
        bsr.w   release_grabbed
        move.w  #3,hitstop_frames
        moveq   #SFX_HIT,d0
        cmpi.w  #ETYPE_ABOBO,EN_TYPE(a0)
        beq.s   .ea_sh
        cmpi.w  #WPN_WHIP,EN_WEAPON(a0)
        bne.s   .ea_ss
.ea_sh: moveq   #SFX_HIT_HEAVY,d0
.ea_ss: bsr.w   audio_play_sfx_idx
        ; If hit while climbing ladder, drop cleanly to street level via knockback!
        cmpi.w  #PST_CLIMB,p1_state
        bne.s   .ea_ncl
        clr.w   p1_on_ledge
        move.w  #LEDGE_EXIT_Y,d0
        sub.w   p1_y(pc),d0
        bpl.s   .ea_clz
        moveq   #0,d0
.ea_clz:
        move.w  d0,p1_z
        move.w  #LEDGE_EXIT_Y,p1_y
        bra.s   .ea_kb_air
.ea_ncl:
        ; If hit while airborne (PST_JUMP / PST_JUMPKICK / p1_z > 0), ALWAYS knock down with gravity
        ; so Billy arcs smoothly back to p1_z = 0 (never freezes floating in PST_HURT!)
        tst.w   p1_z
        bgt.s   .ea_kb_air
        tst.w   p1_hp
        beq.s   .ea_kb
        cmpi.w  #ETYPE_ABOBO,EN_TYPE(a0)
        beq.s   .ea_kb
        move.w  #PST_HURT,p1_state
        clr.w   p1_timer
        bra.w   .ea_end
.ea_kb_air:
        move.w  #PST_KNOCKBACK,p1_state
        clr.w   p1_timer
        move.w  #4,p1_vz                ; modest air pop so gravity lands Billy cleanly at p1_z = 0
        bra.s   .ea_kb_vx
.ea_kb: move.w  #PST_KNOCKBACK,p1_state
        clr.w   p1_timer
        move.w  #7,p1_vz
.ea_kb_vx:
        move.w  #2,p1_vx
        tst.w   EN_FACING(a0)
        beq.w   .ea_end
        neg.w   p1_vx
.ea_end:
        cmpi.w  #16,EN_TIMER(a0)
        blo.w   eu_nxt
        move.w  #EST_WALK,EN_STATE(a0)
        move.w  #55,EN_COOLDOWN(a0)
        bra.w   eu_nxt

eu_hurt:
        addq.w  #1,EN_TIMER(a0)
        cmpi.w  #16,EN_TIMER(a0)
        blo.w   eu_nxt
        move.w  #EST_WALK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt

eu_stunned:
        subq.w  #1,EN_TIMER(a0)
        bgt.w   eu_nxt
        move.w  #EST_WALK,EN_STATE(a0)
        clr.w   EN_HIT_CNT(a0)
        bra.w   eu_nxt

eu_held:
        subq.w  #1,EN_TIMER(a0)
        bgt.w   eu_nxt
        move.w  #EST_WALK,EN_STATE(a0)
        bra.w   eu_nxt

eu_thrown:
        move.w  EN_VX(a0),d0
        add.w   d0,EN_X(a0)
        move.w  EN_VZ(a0),d0
        add.w   d0,EN_Z(a0)
        addq.w  #1,EN_TIMER(a0)
        btst    #0,EN_TIMER+1(a0)
        beq.s   .et_z
        subq.w  #1,EN_VZ(a0)
.et_z:  tst.w   EN_Z(a0)
        bgt.w   eu_nxt
        clr.w   EN_Z(a0)
        clr.w   EN_VZ(a0)
        move.w  #EST_LYING,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        moveq   #SFX_WALL_BREAK,d0
        bsr.w   audio_play_sfx_idx
        bra.w   eu_nxt

eu_knockback:
        move.w  EN_VX(a0),d0
        add.w   d0,EN_X(a0)
        move.w  EN_VZ(a0),d0
        add.w   d0,EN_Z(a0)
        addq.w  #1,EN_TIMER(a0)
        btst    #0,EN_TIMER+1(a0)
        beq.s   .ek_z
        subq.w  #1,EN_VZ(a0)
.ek_z:  tst.w   EN_Z(a0)
        bgt.w   eu_nxt
        clr.w   EN_Z(a0)
        clr.w   EN_VZ(a0)
        move.w  #EST_LYING,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt

eu_lying:
        addq.w  #1,EN_TIMER(a0)
        tst.w   EN_HP(a0)
        bgt.s   .el_alv
        cmpi.w  #42,EN_TIMER(a0)
        blo.w   eu_nxt
        clr.w   EN_ACTIVE(a0)           ; defeated & despawned!
        bra.w   eu_nxt
.el_alv:
        cmpi.w  #45,EN_TIMER(a0)
        blo.w   eu_nxt
        move.w  #EST_GETUP,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt

eu_getup:
        addq.w  #1,EN_TIMER(a0)
        cmpi.w  #10,EN_TIMER(a0)
        blo.w   eu_nxt
        move.w  #EST_WALK,EN_STATE(a0)
        clr.w   EN_HIT_CNT(a0)
        move.w  #40,EN_COOLDOWN(a0)
eu_nxt:
        lea     EN_SIZE(a0),a0
        dbra    d6,eu_lp
        movem.l (a7)+,d0-d6/a0-a1
        rts

; Queue all active enemy 1:1 sprites into render queue
enemies_draw:
        movem.l d4-d6/a0,-(a7)
        lea     enemies,a0
        moveq   #MAX_ENEMIES-1,d6
ed_lp:  tst.w   EN_ACTIVE(a0)
        beq.w   ed_nxt
        ; Blink defeated lying enemy
        cmpi.w  #EST_LYING,EN_STATE(a0)
        bne.s   .ed_vis
        tst.w   EN_HP(a0)
        bgt.s   .ed_vis
        btst    #1,EN_TIMER+1(a0)
        bne.w   ed_nxt
.ed_vis:
        ; While waiting inside the half-open doorway (EST_DOOR_EXIT, timer < 11), keep hidden behind doors!
        move.w  EN_STATE(a0),d5
        cmpi.w  #EST_DOOR_EXIT,d5
        bne.s   .ed_t
        cmpi.w  #11,EN_TIMER(a0)
        blo.w   ed_nxt
.ed_t:  move.w  EN_TYPE(a0),d4
        cmpi.w  #ETYPE_WILLIAMS,d4
        beq.s   .ed_will
        cmpi.w  #ETYPE_ROPER,d4
        beq.w   .ed_roper
        cmpi.w  #ETYPE_LINDA,d4
        beq.w   .ed_linda
        bra.w   .ed_abobo

.ed_will:
        moveq   #SPR_WILL_IDLE_R,d0
        cmpi.w  #EST_WALK,d5
        bne.s   .w1
        move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_WILL_WALK0_R,d0
        bra.w   ed_emit
.w1:    cmpi.w  #EST_WINDUP,d5
        bne.s   .w2
        moveq   #SPR_WILL_PUNCH0_R,d0
        bra.w   ed_emit
.w2:    cmpi.w  #EST_ATTACK,d5
        bne.s   .w3
        moveq   #SPR_WILL_PUNCH1_R,d0
        bra.w   ed_emit
.w3:    cmpi.w  #EST_HURT,d5
        bne.s   .w4
        moveq   #SPR_WILL_HURT_R,d0
        bra.w   ed_emit
.w4:    cmpi.w  #EST_STUNNED,d5
        bne.s   .w5
        moveq   #SPR_WILL_STUNNED_R,d0
        bra.w   ed_emit
.w5:    cmpi.w  #EST_HELD,d5
        bne.s   .w6
        moveq   #SPR_WILL_HELD_R,d0
        bra.w   ed_emit
.w6:    cmpi.w  #EST_THROWN,d5
        bne.s   .w7
        moveq   #SPR_WILL_THROWN_R,d0
        bra.w   ed_emit
.w7:    cmpi.w  #EST_KNOCKBACK,d5
        bne.s   .w8
        moveq   #SPR_WILL_KNOCKBACK_R,d0
        bra.w   ed_emit
.w8:    cmpi.w  #EST_LYING,d5
        bne.w   ed_emit
        moveq   #SPR_WILL_LYING_R,d0
        bra.w   ed_emit

.ed_roper:
        move.w  #SPR_ROPER_IDLE_R,d0
        cmpi.w  #EST_WALK,d5
        bne.s   .r1
        move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_ROPER_WALK0_R,d0
        bra.w   ed_emit
.r1:    cmpi.w  #EST_WINDUP,d5
        bne.s   .r2
        move.w  #SPR_ROPER_PUNCH0_R,d0
        bra.w   ed_emit
.r2:    cmpi.w  #EST_ATTACK,d5
        bne.s   .r3
        move.w  #SPR_ROPER_PUNCH1_R,d0
        bra.w   ed_emit
.r3:    cmpi.w  #EST_HURT,d5
        bne.s   .r4
        move.w  #SPR_ROPER_HURT_R,d0
        bra.w   ed_emit
.r4:    cmpi.w  #EST_STUNNED,d5
        bne.s   .r5
        move.w  #SPR_ROPER_STUNNED_R,d0
        bra.w   ed_emit
.r5:    cmpi.w  #EST_HELD,d5
        bne.s   .r6
        move.w  #SPR_ROPER_HELD_R,d0
        bra.w   ed_emit
.r6:    cmpi.w  #EST_THROWN,d5
        bne.s   .r7
        move.w  #SPR_ROPER_THROWN_R,d0
        bra.w   ed_emit
.r7:    cmpi.w  #EST_KNOCKBACK,d5
        bne.s   .r8
        move.w  #SPR_ROPER_KNOCKBACK_R,d0
        bra.w   ed_emit
.r8:    cmpi.w  #EST_LYING,d5
        bne.w   ed_emit
        move.w  #SPR_ROPER_LYING_R,d0
        bra.w   ed_emit

.ed_linda:
        cmpi.w  #WPN_WHIP,EN_WEAPON(a0)
        beq.s   .lw_has
        ; Disarmed bare-handed Linda!
        move.w  #SPR_LINDA_IDLE_R,d0
        cmpi.w  #EST_WALK,d5
        beq.s   .lb_wk
        cmpi.w  #EST_DOOR_EXIT,d5
        bne.s   .l1
.lb_wk: move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_LINDA_WALK0_R,d0
        bra.w   ed_emit
.lw_has:
        move.w  #SPR_LINDA_WHIP_WALK0_R,d0
        cmpi.w  #EST_WALK,d5
        beq.s   .lw_wk
        cmpi.w  #EST_DOOR_EXIT,d5
        bne.s   .l1
.lw_wk: move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_LINDA_WHIP_WALK0_R,d0
        bra.w   ed_emit
.l1:    cmpi.w  #EST_WINDUP,d5
        bne.s   .l2
        cmpi.w  #WPN_WHIP,EN_WEAPON(a0)
        bne.s   .lw_wu
        move.w  #SPR_LINDA_WHIP0_R,d0
        add.w   EN_FACING(a0),d0
        move.w  EN_X(a0),d1
        move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        bsr.w   render_queue_sprite
        move.w  #SPR_WHIP_WIND_R,d0
        add.w   EN_FACING(a0),d0
        move.w  EN_X(a0),d1
        tst.w   EN_FACING(a0)
        bne.s   .lww_l
        subq.w  #2,d1
        bra.s   .lww_q
.lww_l: addq.w  #2,d1
.lww_q: move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        addi.w  #26,d3
        bsr.w   render_queue_sprite
        bra.w   ed_nxt
.lw_wu: move.w  #SPR_LINDA_WHIP0_R,d0
        bra.w   ed_emit
.l2:    cmpi.w  #EST_ATTACK,d5
        bne.w   .l3
        cmpi.w  #WPN_WHIP,EN_WEAPON(a0)
        bne.w   .lw_bare_atk
        ; 3-phase shaded silver-grey + brown-handle arcade whip crack (ARC f19 -> SNAP f18)!
        move.w  EN_TIMER(a0),d4
        cmpi.w  #5,d4
        blo.w   .lw_arc
        move.w  #SPR_LINDA_WHIP1_R,d0
        add.w   EN_FACING(a0),d0
        move.w  EN_X(a0),d1
        move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        bsr.w   render_queue_sprite
        move.w  #SPR_WHIP_SNAP_R,d0
        add.w   EN_FACING(a0),d0
        move.w  EN_X(a0),d1
        tst.w   EN_FACING(a0)
        bne.s   .lwf_l
        addi.w  #38,d1
        bra.s   .lwf_q
.lwf_l: subi.w  #38,d1
.lwf_q: move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        addi.w  #35,d3
        bsr.w   render_queue_sprite
        bra.w   ed_nxt
.lw_bare_atk:
        move.w  #SPR_LINDA_WHIP1_R,d0
        bra.w   ed_emit
.lw_arc:
        move.w  #SPR_LINDA_WHIP0_R,d0
        add.w   EN_FACING(a0),d0
        move.w  EN_X(a0),d1
        move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        bsr.w   render_queue_sprite
        move.w  #SPR_WHIP_ARC_R,d0
        add.w   EN_FACING(a0),d0
        move.w  EN_X(a0),d1
        tst.w   EN_FACING(a0)
        bne.s   .lwa_l
        subi.w  #14,d1
        bra.s   .lwa_q
.lwa_l: addi.w  #14,d1
.lwa_q: move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        addi.w  #29,d3
        bsr.w   render_queue_sprite
        bra.w   ed_nxt
.l3:    cmpi.w  #EST_HURT,d5
        beq.s   .l_h
        cmpi.w  #EST_STUNNED,d5
        beq.s   .l_h
        cmpi.w  #EST_HELD,d5
        bne.s   .l4
.l_h:   move.w  #SPR_LINDA_HURT_R,d0
        bra.w   ed_emit
.l4:    cmpi.w  #EST_KNOCKBACK,d5
        bne.s   .l5
        move.w  #SPR_LINDA_KNOCKBACK_R,d0
        bra.w   ed_emit
.l5:    cmpi.w  #EST_LYING,d5
        bne.w   ed_emit
        move.w  #SPR_LINDA_LYING_R,d0
        bra.w   ed_emit

.ed_abobo:
        move.w  #SPR_ABOBO_IDLE_R,d0
        cmpi.w  #EST_WALK,d5
        bne.s   .a1
        move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_ABOBO_WALK0_R,d0
        bra.w   ed_emit
.a1:    cmpi.w  #EST_WINDUP,d5
        bne.s   .a2
        move.w  #SPR_ABOBO_PUNCH0_R,d0
        bra.w   ed_emit
.a2:    cmpi.w  #EST_ATTACK,d5
        bne.s   .a3
        move.w  #SPR_ABOBO_PUNCH1_R,d0
        bra.w   ed_emit
.a3:    cmpi.w  #EST_HURT,d5
        beq.s   .a_h
        cmpi.w  #EST_STUNNED,d5
        beq.s   .a_h
        cmpi.w  #EST_HELD,d5
        bne.s   .a4
.a_h:   move.w  #SPR_ABOBO_HURT_R,d0
        bra.w   ed_emit
.a4:    cmpi.w  #EST_KNOCKBACK,d5
        bne.s   .a5
        move.w  #SPR_ABOBO_KNOCKBACK_R,d0
        bra.w   ed_emit
.a5:    cmpi.w  #EST_LYING,d5
        bne.w   ed_emit
        move.w  #SPR_ABOBO_LYING_R,d0

ed_emit:
        add.w   EN_FACING(a0),d0
        move.w  EN_X(a0),d1
        move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        bsr.w   render_queue_sprite
ed_nxt:
        lea     EN_SIZE(a0),a0
        dbra    d6,ed_lp
        movem.l (a7)+,d4-d6/a0
        rts
