; ============================================================================
; Double Dragon Arcade (Native 68k Atari STE) — Enemy AI & Wave Director
; 4 authentic Mission 1 waves (decoded from 21j-2-3.25 Preset 0):
;   Wave 1 (cam 160): Williams (white tank) + Black Roper (blue, bare-handed) + Roper (dark vest)
;   Wave 2 (cam 440): Linda (whip!) out doorway + Williams + Roper (near VW Beetle)
;   Wave 3 (cam 560): WALL BREAK! Bald Tan Abobo bursts out + Williams backup!
;   Wave 4 (cam 960): Courtyard! Black Roper (blue w/ KNIFE!) + Williams (white tank),
;                     then delayed Black Mohawk Abobo boss + Boss Theme Song 3!
; ============================================================================

enemies_clear_all:
        lea     enemies,a0
        move.w  #(MAX_ENEMIES*EN_SIZE/4)-1,d0
.ec:    clr.l   (a0)+
        dbra    d0,.ec
        lea     en_seek_wpn,a0
        moveq   #MAX_ENEMIES-1,d0
.ecs:   move.w  #-1,(a0)+
        dbra    d0,.ecs
        lea     en_target,a0
        moveq   #MAX_ENEMIES-1,d0
.ect:   clr.w   (a0)+
        dbra    d0,.ect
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
        ; Clear en_seek_wpn[slot] = -1 while d4 still holds loop counter (MAX_ENEMIES-1..0)!
        movem.l d1/a1,-(a7)
        moveq   #MAX_ENEMIES-1,d1
        sub.w   d4,d1
        add.w   d1,d1
        lea     en_seek_wpn,a1
        move.w  #-1,(a1,d1.w)
        lea     en_target,a1
        clr.w   (a1,d1.w)
        lea     en_elev,a1
        clr.w   (a1,d1.w)
        lea     en_prev_y,a1
        clr.w   (a1,d1.w)
        movem.l (a7)+,d1/a1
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
        move.w  #24,EN_COOLDOWN(a0)
        clr.w   EN_FLASH(a0)
        move.w  #-1,EN_HIT_ID(a0)
        move.w  d3,EN_AI_PHASE(a0)
        clr.w   EN_WEAPON(a0)
        clr.w   EN_ATK_TYPE(a0)
        clr.w   EN_SUB_X(a0)
        clr.w   EN_SUB_Y(a0)
        move.w  d3,d4
        lsl.w   #5,d4
        addi.w  #90,d4
        move.w  d4,EN_AI_TIMER(a0)
        clr.w   EN_ON_LEDGE(a0)
        ; Give Linda a whip ONLY if no whip is currently held by Billy/Jimmy or on the ground!
        cmpi.w  #ETYPE_LINDA,d0
        bne.s   .es_hp
        tst.w   p1_active
        beq.s   .es_w2p
        cmpi.w  #WPN_WHIP,p1_weapon
        beq.s   .es_hp
.es_w2p:
        tst.w   p2_active
        beq.s   .es_wg
        cmpi.w  #WPN_WHIP,p2_weapon
        beq.s   .es_hp
.es_wg: movem.l d1/a1,-(a7)
        lea     weapons,a1
        moveq   #MAX_WEAPONS-1,d1
.es_wl: tst.w   WP_ACTIVE(a1)
        beq.s   .es_wn
        cmpi.w  #WPN_WHIP,WP_TYPE(a1)
        beq.s   .es_wfd
.es_wn: lea     WP_SIZE(a1),a1
        dbra    d1,.es_wl
        movem.l (a7)+,d1/a1
        move.w  #WPN_WHIP,EN_WEAPON(a0)
        bra.s   .es_hp
.es_wfd:
        movem.l (a7)+,d1/a1
.es_hp:
        ; Per-archetype arcade HP (scaled for real back-and-forth brawls!)
        moveq   #64,d4                  ; Williams
        cmpi.w  #ETYPE_ROPER,d0
        bne.s   .hp1
        moveq   #76,d4                  ; White Roper
.hp1:   cmpi.w  #ETYPE_LINDA,d0
        bne.s   .hp2
        moveq   #56,d4                  ; Linda
.hp2:   cmpi.w  #ETYPE_ABOBO,d0
        bne.s   .hp3
        move.w  #130,d4                 ; Bald Tan Abobo (boss-tier HP & stun-immune!)
        bra.s   .hp_st
.hp3:   cmpi.w  #ETYPE_ROPER_BLK,d0
        bne.s   .hp4
        moveq   #72,d4                  ; Black Roper (blue outfit)
        bra.s   .hp_st
.hp4:   cmpi.w  #ETYPE_ABOBO_BLK,d0
        bne.s   .hp5
        move.w  #135,d4                 ; Black Mohawk Abobo (Mission 1 Courtyard Boss!)
        bra.s   .hp_st
.hp5:   cmpi.w  #ETYPE_JEFF,d0
        bne.s   .hp6
        move.w  #150,d4                 ; Jeff (Mission 2 Industrial Factory Boss!)
        bra.s   .hp_st
.hp6:   cmpi.w  #ETYPE_ABOBO_GRN,d0
        bne.s   .hp_st
        move.w  #140,d4                 ; Green Abobo (Mission 3 Woods & Cave Boss!)
.hp_st: move.w  d4,EN_HP(a0)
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

; Mission-dispatched Wave Director (Mission 1, Mission 2 & Mission 3!)
wave_update:
        cmpi.w  #1,cur_mission
        beq.w   wave_update_m2
        cmpi.w  #2,cur_mission
        beq.w   wave_update_m3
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
        move.w  #ETYPE_ROPER_BLK,d0
        move.w  cam_x(pc),d1
        addi.w  #368,d1
        move.w  #232,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_ROPER,d0
        move.w  cam_x(pc),d1
        subi.w  #24,d1
        move.w  #200,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
        tst.w   p1_active
        beq.s   .w1_r
        tst.w   p2_active
        beq.s   .w1_r
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        subi.w  #36,d1
        move.w  #224,d2
        moveq   #3,d3
        bsr.w   enemy_spawn
.w1_r:  rts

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
        tst.w   p1_active
        beq.s   .w2_r
        tst.w   p2_active
        beq.s   .w2_r
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        subi.w  #36,d1
        move.w  #228,d2
        moveq   #3,d3
        bsr.w   enemy_spawn
.w2_r:  rts

.sp_w3: ; WAVE 3 — ABOBO CRACKS & BURSTS THROUGH THE SCREEN 4 BRICK WALL (x=720..768)!
        move.w  #1,wall_anim_timer
        moveq   #SFX_WALL_BREAK,d0
        bsr.w   audio_play_sfx_idx
        move.w  #ETYPE_ABOBO,d0
        move.w  #744,d1
        move.w  #174,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #EST_WALL_EXIT,enemies+EN_STATE
        clr.w   enemies+EN_TIMER
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        addi.w  #352,d1
        move.w  #228,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        tst.w   p1_active
        beq.s   .w3_r
        tst.w   p2_active
        beq.s   .w3_r
        move.w  #ETYPE_ROPER,d0
        move.w  cam_x(pc),d1
        subi.w  #24,d1
        move.w  #206,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
.w3_r:  rts

.sp_w4: ; WAVE 4 — Authentic Courtyard ($659C + $6592 + delayed $6488 Black Abobo Boss!)
        move.w  #ETYPE_ROPER_BLK,d0
        move.w  #1264,d1                ; spawn inside valid M1 courtyard prism [1024, 1280)!
        move.w  #216,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #WPN_KNIFE,enemies+EN_WEAPON ; Black Roper enters courtyard carrying a throwable knife!
        move.w  #ETYPE_WILLIAMS,d0
        move.w  #1272,d1
        move.w  #196,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        tst.w   p1_active
        beq.s   .w4_r
        tst.w   p2_active
        beq.s   .w4_r
        move.w  #ETYPE_ROPER,d0
        move.w  cam_x(pc),d1
        subi.w  #24,d1
        move.w  #228,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
.w4_r:  move.w  #1,w4_boss_pending      ; spawn Black Mohawk Abobo once 1 grunt is defeated!
        rts

.wu_act:
        ; Delayed Courtyard Boss Entry (exact arcade $6488: Black Abobo arrives after 1 grunt falls!)
        tst.w   w4_boss_pending
        beq.s   .wu_chk_clr
        moveq   #1,d1
        tst.w   p1_active
        beq.s   .wu_bt
        tst.w   p2_active
        beq.s   .wu_bt
        moveq   #2,d1                   ; 2P spawns 3 grunts -> trigger boss after 1 falls (d0<=2)
.wu_bt: cmp.w   d1,d0
        bgt.w   .wu_ret
        clr.w   w4_boss_pending
        moveq   #3,d0                   ; Song 3 = cmd $0e (Boss Theme - Black Abobo!)
        bsr.w   audio_play_song
        moveq   #SFX_BOSS_SHOUT,d0
        bsr.w   audio_play_sfx_idx
        move.w  #ETYPE_ABOBO_BLK,d0
        move.w  #1272,d1                ; spawn inside valid M1 courtyard prism [1024, 1280)!
        move.w  #216,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
        bra.w   .wu_ret
.wu_chk_clr:
        tst.w   d0                      ; all enemies defeated?
        bne.w   .wu_ret
        clr.w   wave_active
        addq.w  #1,wave_idx
        move.b  #$ff,hud_dirty_flag
        cmpi.w  #4,wave_idx
        blt.w   .wu_ret
.wu_clear:
        move.w  #MODE_CLEAR,game_mode
        move.w  #BANNER_CLEAR,banner_type
        clr.w   end_timer
        clr.w   clear_tally_done
        move.b  #$ff,hud_dirty_flag
        moveq   #2,d0                   ; Song 2 = cmd $0c (Mission Complete Fanfare!)
        bsr.w   audio_play_song
.wu_ret:
        rts

wave_cam_locks:    dc.w 160, 440, 560, 960
m2_wave_cam_locks: dc.w 120, 360, 560, 620
m3_wave_cam_locks: dc.w 120, 460, 800, 1640, 2120, 2560

; Mission 2 Industrial Factory Wave Director (ROM-authentic 21j-2-3.25 $65b1 + $653d Boss Jeff!)
wave_update_m2:
        bsr.w   enemies_count_active
        move.w  d0,dbg_enemy_cnt
        tst.w   wave_active
        bne.w   .wm2_act

        move.w  wave_idx(pc),d0
        cmpi.w  #4,d0
        bge.w   .wm2_clr
        move.w  d0,d1
        add.w   d1,d1
        lea     m2_wave_cam_locks(pc),a0
        move.w  (a0,d1.w),d2
        cmp.w   cam_x(pc),d2
        bgt.w   .wm2_ret

        move.w  d2,cam_lock_x
        move.w  #1,wave_active
        cmpi.w  #0,d0
        beq.s   .m2_w0
        cmpi.w  #1,d0
        beq.s   .m2_w1
        cmpi.w  #2,d0
        beq.w   .m2_w2
        bra.w   .m2_w3

.m2_w0: ; Wave 0 (21j-2-3.25 $65b1 — ZERO Lindas in Wave 0!): White Roper (Dynamite!) + Black Roper + Williams (+1 Williams 2P)
        move.w  #ETYPE_ROPER,d0
        move.w  #282,d1
        move.w  #420,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #WPN_DYNAMITE,enemies+EN_WEAPON
        move.w  #ETYPE_ROPER_BLK,d0
        move.w  cam_x(pc),d1
        addi.w  #356,d1
        move.w  #412,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        subi.w  #20,d1
        move.w  #492,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
        tst.w   p1_active
        beq.s   .m2w0r
        tst.w   p2_active
        beq.s   .m2w0r
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        subi.w  #32,d1
        move.w  #516,d2
        moveq   #3,d3
        bsr.w   enemy_spawn
.m2w0r: rts

.m2_w1: ; Wave 1 (Red Steel I-Beam Girders -> Middle Deck): Black Roper (Bat!) + White Roper + Williams (Dynamite!) (+1 Roper 2P)
        move.w  #ETYPE_ROPER_BLK,d0
        move.w  cam_x(pc),d1
        addi.w  #320,d1
        move.w  #314,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #WPN_BAT,enemies+EN_WEAPON
        move.w  #ETYPE_ROPER,d0
        move.w  cam_x(pc),d1
        addi.w  #348,d1
        move.w  #338,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        subi.w  #20,d1
        move.w  #360,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
        move.w  #WPN_DYNAMITE,enemies+(2*EN_SIZE)+EN_WEAPON
        tst.w   p1_active
        beq.s   .m2w1r
        tst.w   p2_active
        beq.s   .m2w1r
        move.w  #ETYPE_ROPER,d0
        move.w  cam_x(pc),d1
        addi.w  #360,d1
        move.w  #300,d2
        moveq   #3,d3
        bsr.w   enemy_spawn
.m2w1r: rts

.m2_w2: ; Wave 2 (Middle Deck Factory Doorway $5c93/$5304!): Linda (Whip!) from door + White Roper + Williams (Dynamite!)
        move.w  #ETYPE_LINDA,d0
        move.w  #M2_DOOR_X,d1
        move.w  #M2_DOOR_Y,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #EST_DOOR_EXIT,enemies+EN_STATE
        move.w  #12,enemies+EN_TIMER    ; open doorway immediately on M2!
        move.w  #ETYPE_ROPER,d0
        move.w  cam_x(pc),d1
        addi.w  #324,d1
        move.w  #318,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        subi.w  #20,d1
        move.w  #332,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
        move.w  #WPN_DYNAMITE,enemies+(2*EN_SIZE)+EN_WEAPON
        tst.w   p1_active
        beq.s   .m2w2r
        tst.w   p2_active
        beq.s   .m2w2r
        move.w  #ETYPE_ROPER_BLK,d0
        move.w  cam_x(pc),d1
        addi.w  #340,d1
        move.w  #338,d2
        moveq   #3,d3
        bsr.w   enemy_spawn
.m2w2r: rts

.m2_w3: ; Wave 3 (BOSS JEFF — Upper Roof / Middle Deck Arena + Boss Theme Song 3!)
        moveq   #3,d0                   ; Song 3 = Boss Theme
        bsr.w   audio_play_song
        moveq   #SFX_BOSS_SHOUT,d0
        bsr.w   audio_play_sfx_idx
        move.w  #ETYPE_JEFF,d0
        move.w  #844,d1
        move.w  #146,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #1,enemies+EN_ON_LEDGE  ; Jeff drops cleanly from above onto Upper Roof!
        move.w  #68,enemies+EN_Z
        move.w  #2,enemies+EN_VZ
        move.w  #-1,enemies+EN_VX
        move.w  #EST_JUMPKICK,enemies+EN_STATE
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        subi.w  #20,d1
        move.w  #320,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        tst.w   p1_active
        beq.s   .m2w3r
        tst.w   p2_active
        beq.s   .m2w3r
        move.w  #ETYPE_ROPER_BLK,d0
        move.w  cam_x(pc),d1
        addi.w  #300,d1
        move.w  #336,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
.m2w3r: rts

.wm2_act:
        tst.w   d0
        bne.s   .wm2_ret
        clr.w   wave_active
        addq.w  #1,wave_idx
        move.b  #$ff,hud_dirty_flag
        cmpi.w  #4,wave_idx
        blt.s   .wm2_ret
.wm2_clr:
        move.w  #MODE_CLEAR,game_mode
        move.w  #BANNER_CLEAR,banner_type
        clr.w   end_timer
        clr.w   clear_tally_done
        move.b  #$ff,hud_dirty_flag
        moveq   #2,d0                   ; Song 2 = Mission Complete Fanfare!
        bsr.w   audio_play_song
.wm2_ret:
        rts

; Mission 3 Woods, Broken Bridge, Steel Bridge & Cave Wave Director (21j-2-3.25 $6564-$669d, $66d2, $560d!)
wave_update_m3:
        bsr.w   enemies_count_active
        move.w  d0,dbg_enemy_cnt
        tst.w   wave_active
        bne.w   .wm3_act

        move.w  wave_idx(pc),d0
        cmpi.w  #6,d0
        bge.w   .wm3_clr
        move.w  d0,d1
        add.w   d1,d1
        lea     m3_wave_cam_locks(pc),a0
        move.w  (a0,d1.w),d2
        cmp.w   cam_x(pc),d2
        bgt.w   .wm3_ret

        move.w  d2,cam_lock_x
        move.w  #1,wave_active
        cmpi.w  #0,d0
        beq.w   .m3_w0
        cmpi.w  #1,d0
        beq.w   .m3_w1
        cmpi.w  #2,d0
        beq.w   .m3_w2
        cmpi.w  #3,d0
        beq.w   .m3_w3
        cmpi.w  #4,d0
        beq.w   .m3_w4
        bra.w   .m3_w5

.m3_w0: ; Wave 0 ($65db, Forest Start): Williams + 2x Black Roper (+1 Williams 2P)
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        addi.w  #332,d1
        move.w  #224,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_ROPER_BLK,d0
        move.w  cam_x(pc),d1
        addi.w  #356,d1
        move.w  #244,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_ROPER_BLK,d0
        move.w  cam_x(pc),d1
        subi.w  #20,d1
        move.w  #232,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
        tst.w   p1_active
        beq.s   .m3w0r
        tst.w   p2_active
        beq.s   .m3w0r
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        subi.w  #32,d1
        move.w  #216,d2
        moveq   #3,d3
        bsr.w   enemy_spawn
.m3w0r: rts

.m3_w1: ; Wave 1 ($65fa, Woods Ridge Ambush): Black Roper + 2x Williams dropping from upper ridge!
        move.w  #ETYPE_ROPER_BLK,d0
        move.w  cam_x(pc),d1
        addi.w  #336,d1
        move.w  #224,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_WILLIAMS,d0
        move.w  #560,d1
        move.w  #204,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        move.w  #76,enemies+EN_SIZE+EN_Z
        move.w  #2,enemies+EN_SIZE+EN_VZ
        move.w  #0,enemies+EN_SIZE+EN_VX
        move.w  #EST_JUMPKICK,enemies+EN_SIZE+EN_STATE
        move.w  #ETYPE_WILLIAMS,d0
        move.w  #651,d1
        move.w  #208,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
        move.w  #84,enemies+(EN_SIZE*2)+EN_Z
        move.w  #2,enemies+(EN_SIZE*2)+EN_VZ
        move.w  #-1,enemies+(EN_SIZE*2)+EN_VX
        move.w  #EST_JUMPKICK,enemies+(EN_SIZE*2)+EN_STATE
        tst.w   p1_active
        beq.s   .m3w1r
        tst.w   p2_active
        beq.s   .m3w1r
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        subi.w  #20,d1
        move.w  #236,d2
        moveq   #3,d3
        bsr.w   enemy_spawn
.m3w1r: rts

.m3_w2: ; Wave 2 ($0ce0 + $6623, Broken Wooden Bridge): Green Abobo + Bald Tan Abobo + Williams (Knife!)
        moveq   #SFX_BOSS_SHOUT,d0
        bsr.w   audio_play_sfx_idx
        move.w  #ETYPE_ABOBO_GRN,d0
        move.w  cam_x(pc),d1
        addi.w  #336,d1
        move.w  #224,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_ABOBO,d0
        move.w  cam_x(pc),d1
        subi.w  #24,d1
        move.w  #232,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        addi.w  #356,d1
        move.w  #214,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
        move.w  #WPN_KNIFE,enemies+(EN_SIZE*2)+EN_WEAPON
        tst.w   p1_active
        beq.s   .m3w2r
        tst.w   p2_active
        beq.s   .m3w2r
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        subi.w  #32,d1
        move.w  #220,d2
        moveq   #3,d3
        bsr.w   enemy_spawn
.m3w2r: rts

.m3_w3: ; Wave 3 ($0fa0 + $664c, Mid-Woods / Pre-Steel Bridge): Twin Bald Tan Abobo + Williams
        move.w  #ETYPE_ABOBO,d0
        move.w  cam_x(pc),d1
        addi.w  #332,d1
        move.w  #224,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_ABOBO,d0
        move.w  cam_x(pc),d1
        addi.w  #358,d1
        move.w  #242,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        subi.w  #20,d1
        move.w  #232,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
        tst.w   p1_active
        beq.s   .m3w3r
        tst.w   p2_active
        beq.s   .m3w3r
        move.w  #ETYPE_ROPER_BLK,d0
        move.w  cam_x(pc),d1
        subi.w  #32,d1
        move.w  #218,d2
        moveq   #3,d3
        bsr.w   enemy_spawn
.m3w3r: rts

.m3_w4: ; Wave 4 ($666b, Steel Suspension Bridge!): 2x Jeff + Williams (+1 Black Roper 2P)
        move.w  #ETYPE_JEFF,d0
        move.w  cam_x(pc),d1
        addi.w  #332,d1
        move.w  #316,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_JEFF,d0
        move.w  cam_x(pc),d1
        subi.w  #20,d1
        move.w  #332,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        addi.w  #356,d1
        move.w  #308,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
        tst.w   p1_active
        beq.s   .m3w4r
        tst.w   p2_active
        beq.s   .m3w4r
        move.w  #ETYPE_ROPER_BLK,d0
        move.w  cam_x(pc),d1
        subi.w  #32,d1
        move.w  #324,d2
        moveq   #3,d3
        bsr.w   enemy_spawn
.m3w4r: rts

.m3_w5: ; Wave 5 ($666b + $560d, CAVE BOSS): Super Green Abobo (HP 128) + Jeff emerging from stone cave doorway!
        moveq   #3,d0                   ; Song 3 = Boss Theme
        bsr.w   audio_play_song
        moveq   #SFX_BOSS_SHOUT,d0
        bsr.w   audio_play_sfx_idx
        move.w  #ETYPE_ABOBO_GRN,d0
        move.w  #2744,d1
        move.w  #74,d2
        moveq   #0,d3
        bsr.w   enemy_spawn
        move.w  #128,enemies+EN_HP
        move.w  #128,enemies+EN_MAX_HP
        move.w  #1,enemies+EN_ON_LEDGE
        move.w  #EST_DOOR_EXIT,enemies+EN_STATE
        move.w  #14,enemies+EN_TIMER
        move.w  #ETYPE_JEFF,d0
        move.w  #2684,d1
        move.w  #74,d2
        moveq   #1,d3
        bsr.w   enemy_spawn
        move.w  #1,enemies+EN_SIZE+EN_ON_LEDGE
        move.w  #EST_DOOR_EXIT,enemies+EN_SIZE+EN_STATE
        move.w  #6,enemies+EN_SIZE+EN_TIMER
        move.w  #ETYPE_WILLIAMS,d0
        move.w  cam_x(pc),d1
        subi.w  #20,d1
        move.w  #320,d2
        moveq   #2,d3
        bsr.w   enemy_spawn
        tst.w   p1_active
        beq.s   .m3w5r
        tst.w   p2_active
        beq.s   .m3w5r
        move.w  #ETYPE_ROPER_BLK,d0
        move.w  cam_x(pc),d1
        subi.w  #32,d1
        move.w  #328,d2
        moveq   #3,d3
        bsr.w   enemy_spawn
.m3w5r: rts

.wm3_act:
        tst.w   d0
        bne.s   .wm3_ret
        clr.w   wave_active
        addq.w  #1,wave_idx
        move.b  #$ff,hud_dirty_flag
        cmpi.w  #6,wave_idx
        blt.s   .wm3_ret
.wm3_clr:
        move.w  #MODE_CLEAR,game_mode
        move.w  #BANNER_CLEAR,banner_type
        clr.w   end_timer
        clr.w   clear_tally_done
        move.b  #$ff,hud_dirty_flag
        moveq   #2,d0                   ; Song 2 = Mission Complete Fanfare!
        bsr.w   audio_play_song
.wm3_ret:
        rts

; Exact 1987 arcade enemy weapon scanner (21j-1.26 $b9c0 + 21j-2-3.25_b1 $519c + $526c allow-list!)
; Runs every 32 sim ticks ((wp_grav_tick & $1f) == 0, locked 50 Hz arcade cadence).
; Allow-lists:
;   Williams (0):                  WPN_BAT (1), WPN_KNIFE (4)
;   White Roper (1)/Black Roper(4): WPN_BARREL (3), WPN_BAT (1), WPN_KNIFE (4)
;   Linda (2):                     WPN_WHIP (2) ONLY
;   Bald Abobo (3)/Black Abobo (5): WPN_BARREL (3) ONLY
enemies_scan_weapons:
        move.b  wp_grav_tick+1(pc),d0
        andi.b  #$1f,d0
        bne.w   .sw_ret
        movem.l d0-d6/a0-a2,-(a7)
        lea     weapons,a1
        moveq   #0,d5                   ; weapon slot w = 0..MAX_WEAPONS-1
.sw_wlp:
        cmpi.w  #1,WP_ACTIVE(a1)        ; ground pickup only!
        bne.w   .sw_wnx
        move.w  WP_X(a1),d0
        cmp.w   cam_x(pc),d0
        blt.w   .sw_wnx
        move.w  cam_x(pc),d1
        addi.w  #PLAY_W,d1
        cmp.w   d1,d0
        bgt.w   .sw_wnx
        ; Already claimed by another active enemy's en_seek_wpn[]?
        lea     en_seek_wpn,a2
        lea     enemies,a0
        moveq   #MAX_ENEMIES-1,d4
.sw_cl: tst.w   EN_ACTIVE(a0)
        beq.s   .sw_cn
        cmp.w   (a2),d5
        beq.w   .sw_wnx
.sw_cn: lea     EN_SIZE(a0),a0
        addq.l  #2,a2
        dbra    d4,.sw_cl
        ; Find first eligible enemy matching $526c allow-list!
        move.w  WP_TYPE(a1),d2          ; weapon type
        lea     enemies,a0
        lea     en_seek_wpn,a2
        moveq   #MAX_ENEMIES-1,d4
.sw_el: tst.w   EN_ACTIVE(a0)
        beq.w   .sw_en
        cmpi.w  #EST_WALK,EN_STATE(a0)
        bne.w   .sw_en
        tst.w   EN_ON_LEDGE(a0)
        bne.w   .sw_en
        tst.w   EN_Z(a0)
        bne.w   .sw_en
        tst.w   EN_WEAPON(a0)
        bne.w   .sw_en
        tst.w   (a2)
        bpl.w   .sw_en
        ; Check exact $526c per-archetype allow-list
        move.w  EN_TYPE(a0),d3
        cmpi.w  #ETYPE_WILLIAMS,d3
        beq.s   .al_wl
        cmpi.w  #ETYPE_ROPER,d3
        beq.s   .al_rp
        cmpi.w  #ETYPE_ROPER_BLK,d3
        beq.s   .al_rp
        cmpi.w  #ETYPE_LINDA,d3
        beq.s   .al_ln
        ; Abobo / Black Abobo / Green Abobo: WPN_BARREL / WPN_CRATE / WPN_BOULDER only
        cmpi.w  #WPN_BARREL,d2
        beq.s   .sw_take
        cmpi.w  #WPN_CRATE,d2
        beq.s   .sw_take
        cmpi.w  #WPN_BOULDER,d2
        beq.s   .sw_take
        bra.s   .sw_en
.al_wl: cmpi.w  #WPN_BAT,d2
        beq.s   .sw_take
        cmpi.w  #WPN_KNIFE,d2
        beq.s   .sw_take
        cmpi.w  #WPN_DYNAMITE,d2
        beq.s   .sw_take
        bra.s   .sw_en
.al_rp: cmpi.w  #WPN_BARREL,d2
        beq.s   .sw_take
        cmpi.w  #WPN_CRATE,d2
        beq.s   .sw_take
        cmpi.w  #WPN_BOULDER,d2
        beq.s   .sw_take
        cmpi.w  #WPN_BAT,d2
        beq.s   .sw_take
        cmpi.w  #WPN_KNIFE,d2
        beq.s   .sw_take
        cmpi.w  #WPN_DYNAMITE,d2
        beq.s   .sw_take
        bra.s   .sw_en
.al_ln: cmpi.w  #WPN_WHIP,d2
        bne.s   .sw_en
.sw_take:
        move.w  d5,(a2)                 ; claim weapon slot d5!
        bra.s   .sw_wnx                 ; move to next ground weapon
.sw_en: lea     EN_SIZE(a0),a0
        addq.l  #2,a2
        dbra    d4,.sw_el
.sw_wnx:
        lea     WP_SIZE(a1),a1
        addq.w  #1,d5
        cmpi.w  #MAX_WEAPONS,d5
        blt.w   .sw_wlp
        movem.l (a7)+,d0-d6/a0-a2
.sw_ret:
        rts

; Update all active enemies
enemies_update:
        bsr.w   enemies_scan_weapons
        movem.l d0-d6/a0-a2,-(a7)
        lea     enemies,a0
        lea     en_seek_wpn,a2
        moveq   #MAX_ENEMIES-1,d6
        clr.w   eu_swapped
eu_lp:  tst.w   EN_ACTIVE(a0)
        beq.w   eu_nxt

        ; --- 2P Target Selection (sets eu_swapped=1 when targeting Jimmy so p1_* == target!) ---
        movem.l d0-d3/a1,-(a7)
        moveq   #MAX_ENEMIES-1,d2
        sub.w   d6,d2                   ; slot i (0..3)
        move.w  d2,d3
        add.w   d3,d3                   ; byte offset into en_target[]
        lea     en_target,a1
        moveq   #0,d0                   ; default target = Billy (0)
        tst.w   p2_active
        beq.w   .et_set
        tst.w   p1_active
        bne.s   .et_both
        moveq   #1,d0                   ; only Jimmy alive
        bra.w   .et_set
.et_both:
        ; Locked in hair-grab? Always point at whichever brother holds this enemy!
        cmpi.w  #EST_HELD,EN_STATE(a0)
        bne.s   .et_free
        cmp.w   p2_grab_slot(pc),d2
        bne.w   .et_set
        moveq   #1,d0
        bra.w   .et_set
.et_free:
        ; Re-evaluate every 32 ticks (staggered per slot) or if current target is lying/knockback
        move.w  (a1,d3.w),d0
        move.w  wp_grav_tick(pc),d1
        lsl.w   #3,d2
        add.w   d2,d1
        andi.w  #$1f,d1
        beq.s   .et_pick
        tst.w   d0
        bne.s   .et_c2
        cmpi.w  #PST_KNOCKBACK,p1_state
        blt.s   .et_set
        cmpi.w  #PST_GETUP,p1_state
        ble.s   .et_pick
        bra.s   .et_set
.et_c2: cmpi.w  #PST_KNOCKBACK,p2_state
        blt.s   .et_set
        cmpi.w  #PST_GETUP,p2_state
        ble.s   .et_pick
        bra.s   .et_set
.et_pick:
        ; Manhattan dist to Billy (d0) vs Jimmy (d1), biased +/-24 by EN_AI_PHASE&1 to split crowds!
        move.w  EN_X(a0),d0
        sub.w   p1_x(pc),d0
        bpl.s   .et_1x
        neg.w   d0
.et_1x: move.w  EN_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .et_1y
        neg.w   d1
.et_1y: add.w   d1,d0                   ; dist1
        move.w  EN_X(a0),d1
        sub.w   p2_x(pc),d1
        bpl.s   .et_2x
        neg.w   d1
.et_2x: move.w  EN_Y(a0),d2
        sub.w   p2_y(pc),d2
        bpl.s   .et_2y
        neg.w   d2
.et_2y: add.w   d2,d1                   ; dist2
        btst    #0,EN_AI_PHASE+1(a0)
        beq.s   .et_nb
        subi.w  #24,d1                  ; odd-phase enemies slightly prefer Jimmy
        bra.s   .et_cmp
.et_nb: subi.w  #24,d0                  ; even-phase enemies slightly prefer Billy
.et_cmp:
        cmp.w   d0,d1
        blt.s   .et_p2
        moveq   #0,d0
        bra.s   .et_set
.et_p2: moveq   #1,d0
.et_set:
        move.w  d0,(a1,d3.w)
        tst.w   d0
        beq.s   .et_done
        bsr.w   player_swap_ctx
        move.w  #1,eu_swapped
.et_done:
        movem.l (a7)+,d0-d3/a1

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
        cmpi.w  #EST_CLIMB,d0
        beq.w   eu_climb
        cmpi.w  #EST_WALL_EXIT,d0
        beq.w   eu_wall_exit
        cmpi.w  #EST_JUMPKICK,d0
        beq.w   eu_jumpkick
        cmpi.w  #EST_PICKUP,d0
        beq.w   eu_pickup
        cmpi.w  #EST_LIFT,d0
        beq.w   eu_lift
        bra.w   eu_nxt

; Bursting straight south out of Wave 3 Screen 4 smashed brick wall (x=744)!
eu_wall_exit:
        addq.w  #1,EN_TIMER(a0)
        cmpi.w  #18,EN_TIMER(a0)        ; wait hidden while wall cracks/explodes (c30 f0..f2)!
        blo.w   eu_nxt
        bne.s   .we_go
        moveq   #SFX_BOSS_SHOUT,d0
        bsr.w   audio_play_sfx_idx
.we_go: addq.w  #1,EN_ANIM(a0)
        addq.w  #1,EN_Y(a0)             ; walk straight south out of the jagged arch
        cmpi.w  #198,EN_Y(a0)
        blt.w   eu_nxt
        move.w  #EST_WALK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt

; Climbing ladder to pursue Billy/Jimmy up/down the concrete roof ledge!
eu_climb:
        addq.w  #1,EN_ANIM(a0)
        tst.w   p1_on_ledge
        beq.s   .ec_dn
        subq.w  #1,EN_Y(a0)
        bsr.w   get_ledge_max_y
        subq.w  #6,d0
        cmp.w   EN_Y(a0),d0
        blt.w   eu_nxt
        move.w  d0,EN_Y(a0)
        lea     en_elev,a3
        clr.w   (a3,d7.w)
        lea     en_prev_y,a3
        clr.w   (a3,d7.w)
        move.w  #1,EN_ON_LEDGE(a0)
        move.w  #EST_WALK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt
.ec_dn: addq.w  #1,EN_Y(a0)
        bsr.w   get_ledge_exit_y
        cmp.w   EN_Y(a0),d0
        bgt.w   eu_nxt
        move.w  d0,EN_Y(a0)
        lea     en_elev,a3
        clr.w   (a3,d7.w)
        lea     en_prev_y,a3
        clr.w   (a3,d7.w)
        clr.w   EN_ON_LEDGE(a0)
        move.w  #EST_WALK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt

; Emerging straight south out of doorway (M1 Screen 4, M2 Middle Deck, or M3 Cave!)
eu_door_exit:
        addq.w  #1,EN_TIMER(a0)
        cmpi.w  #11,EN_TIMER(a0)        ; wait inside dark doorway while doors swing HALF -> OPEN!
        blo.w   eu_nxt
        addq.w  #1,EN_ANIM(a0)
        addq.w  #1,EN_Y(a0)
        move.w  #196,d0
        tst.w   cur_mission
        beq.s   .ede_c
        move.w  #310,d0
        cmpi.w  #1,cur_mission
        beq.s   .ede_c
        move.w  #114,d0                 ; M3 stone cave doorway terrace
.ede_c: cmp.w   EN_Y(a0),d0
        bgt.w   eu_nxt
        lea     en_elev,a3
        clr.w   (a3,d7.w)
        lea     en_prev_y,a3
        clr.w   (a3,d7.w)
        cmpi.w  #2,cur_mission
        bne.s   .ede_w
        move.w  #1,EN_ON_LEDGE(a0)
.ede_w: move.w  #EST_WALK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt

eu_walk:
        ; Check AI Mode 3 (seeking claimed ground weapon, arcade $4621/$5dfc!)
        move.w  (a2),d4
        bmi.s   .ew_nosk
        tst.w   EN_ON_LEDGE(a0)
        bne.s   .ew_sk_cl
        tst.w   EN_WEAPON(a0)
        bne.s   .ew_sk_cl
        lsl.w   #4,d4
        lea     weapons,a1
        adda.w  d4,a1
        cmpi.w  #1,WP_ACTIVE(a1)
        bne.s   .ew_sk_cl
        move.w  WP_X(a1),d0
        move.w  WP_Y(a1),d1
        bra.w   .ew_go_mv
.ew_sk_cl:
        move.w  #-1,(a2)
.ew_nosk:
        ; Periodic pincer flank-side re-roll so enemies actively surround Billy from both sides!
        subq.w  #1,EN_AI_TIMER(a0)
        bgt.s   .ew_flk
        move.w  #120,EN_AI_TIMER(a0)
        eori.w  #1,EN_AI_PHASE(a0)
.ew_flk:
        ; Check elevation mismatch: Williams/Roper/Black Roper climb ladder; Jeff leaps down onto deck!
        move.w  EN_ON_LEDGE(a0),d0
        cmp.w   p1_on_ledge(pc),d0
        beq.w   .ew_same
        move.w  EN_TYPE(a0),d0
        cmpi.w  #ETYPE_ABOBO_GRN,d0
        beq.s   .ew_drop_j
        cmpi.w  #ETYPE_JEFF,d0
        bne.s   .ew_ncj
.ew_drop_j:
        tst.w   EN_ON_LEDGE(a0)
        beq.s   .ew_ncj
        addq.w  #1,EN_TIMER(a0)
        cmpi.w  #20,EN_TIMER(a0)
        blo.w   .ew_same
        clr.w   EN_ON_LEDGE(a0)
        clr.w   EN_TIMER(a0)
        bsr.w   get_ledge_exit_y
        sub.w   EN_Y(a0),d0
        move.w  d0,EN_Z(a0)
        move.w  #M2_LEDGE_EXIT_Y,EN_Y(a0)
        move.w  #-1,EN_VX(a0)
        move.w  #2,EN_VZ(a0)
        move.w  #EST_JUMPKICK,EN_STATE(a0)
        bra.w   eu_nxt
.ew_ncj:
        cmpi.w  #ETYPE_ROPER,d0
        ble.s   .ew_can_cl1
        cmpi.w  #ETYPE_ROPER_BLK,d0
        bne.s   .ew_same
.ew_can_cl1:
        ; Arcade 21j-1.26 $8d9d-$8daa: never climb holding heavy prop (barrel/crate/boulder)!
        cmpi.w  #WPN_BARREL,EN_WEAPON(a0)
        beq.w   .ew_same
        cmpi.w  #WPN_CRATE,EN_WEAPON(a0)
        beq.w   .ew_same
        cmpi.w  #WPN_BOULDER,EN_WEAPON(a0)
        beq.w   .ew_same
        cmpi.w  #1,cur_mission
        beq.s   .ew_m2lad
        cmpi.w  #2,cur_mission
        beq.s   .ew_m3lad
        ; Mission 1: Pick nearest ladder (LAD1_X=523 vs LAD2_X=777, midpoint=650)
        move.w  #LAD1_X,d0
        cmpi.w  #650,EN_X(a0)
        blt.s   .ew_lad_y
        move.w  #LAD2_X,d0
.ew_lad_y:
        move.w  #182,d1                 ; climb UP entry Y from street
        tst.w   EN_ON_LEDGE(a0)
        beq.s   .ew_go_mv
        move.w  #88,d1                  ; climb DOWN entry Y from roof ledge
        bra.s   .ew_go_mv
.ew_m2lad:
        move.w  #M2_LAD_X,d0
        move.w  #290,d1
        tst.w   EN_ON_LEDGE(a0)
        beq.s   .ew_go_mv
        move.w  #172,d1
        bra.s   .ew_go_mv
.ew_m3lad:
        move.w  #M3_LAD_X,d0
        move.w  #302,d1
        tst.w   EN_ON_LEDGE(a0)
        beq.s   .ew_go_mv
        move.w  #150,d1
        bra.s   .ew_go_mv
.ew_same:
        ; Target flanking point (Linda w/ whip holds 44 px spacing to exploit reach!)
        moveq   #30,d3
        cmpi.w  #WPN_WHIP,EN_WEAPON(a0)
        bne.s   .ew_sp
        moveq   #44,d3
.ew_sp: move.w  p1_x(pc),d0
        move.w  EN_AI_PHASE(a0),d2
        btst    #0,d2
        beq.s   .ew_r
        sub.w   d3,d0
        bra.s   .ew_t
.ew_r:  add.w   d3,d0
.ew_t:  move.w  p1_y(pc),d1
.ew_go_mv:
        ; Save pre-move EN_X/EN_Y on stack for 3D prism wall/pit revert!
        move.w  EN_X(a0),-(a7)
        move.w  EN_Y(a0),-(a7)
        ; Per-archetype 8.8 fixed-point arcade walk speed (slower when carrying heavy oil drum!)
        addq.w  #1,EN_ANIM(a0)
        move.w  EN_TYPE(a0),d4
        add.w   d4,d4
        cmpi.w  #WPN_BARREL,EN_WEAPON(a0)
        beq.s   .ew_hsp1
        cmpi.w  #WPN_CRATE,EN_WEAPON(a0)
        beq.s   .ew_hsp1
        cmpi.w  #WPN_BOULDER,EN_WEAPON(a0)
        bne.s   .ew_spx
.ew_hsp1:
        move.w  #$00b0,d5
        bra.s   .ew_sxa
.ew_spx:
        lea     en_spd_x(pc),a1
        move.w  (a1,d4.w),d5
.ew_sxa:
        add.w   d5,EN_SUB_X(a0)
        moveq   #0,d5
        move.b  EN_SUB_X(a0),d5
        beq.s   .ew_my_chk              ; test BEFORE clr.b (clr.b unconditionally sets Z=1!)
        clr.b   EN_SUB_X(a0)
        cmp.w   EN_X(a0),d0
        bgt.s   .ew_px
        blt.s   .ew_nx
        bra.s   .ew_my_chk
.ew_px: add.w   d5,EN_X(a0)
        bra.s   .ew_my_chk
.ew_nx: sub.w   d5,EN_X(a0)
.ew_my_chk:
        cmpi.w  #WPN_BARREL,EN_WEAPON(a0)
        beq.s   .ew_hsp2
        cmpi.w  #WPN_CRATE,EN_WEAPON(a0)
        beq.s   .ew_hsp2
        cmpi.w  #WPN_BOULDER,EN_WEAPON(a0)
        bne.s   .ew_spy
.ew_hsp2:
        move.w  #$0078,d5
        bra.s   .ew_sya
.ew_spy:
        lea     en_spd_y(pc),a1
        move.w  (a1,d4.w),d5
.ew_sya:
        add.w   d5,EN_SUB_Y(a0)
        moveq   #0,d5
        move.b  EN_SUB_Y(a0),d5
        beq.s   .ew_face                ; test BEFORE clr.b!
        clr.b   EN_SUB_Y(a0)
        cmp.w   EN_Y(a0),d1
        bgt.s   .ew_py
        blt.s   .ew_ny
        bra.s   .ew_face
.ew_py: add.w   d5,EN_Y(a0)
        bra.s   .ew_face
.ew_ny: sub.w   d5,EN_Y(a0)
.ew_face:
        move.w  p1_x(pc),d0
        cmp.w   EN_X(a0),d0
        blt.s   .ew_fl
        clr.w   EN_FACING(a0)
        bra.s   .ew_chk
.ew_fl: move.w  #1,EN_FACING(a0)
.ew_chk:
        ; Mission 2 conveyor belt push handled by 3D prism PR_TYPE=9 below!
        ; Clamp via exact arcade 3D prism collision engine (21j-4.23)
        move.w  (a7)+,d5                ; d5 = old_y
        move.w  (a7)+,d4                ; d4 = old_x
        move.w  d6,-(a7)                ; preserve loop counter d6
        moveq   #3,d7
        sub.w   d6,d7
        add.w   d7,d7                   ; d7 = slot*2
        ; Fast-path: completely stationary grounded enemy on non-conveyor mission skips col3d
        cmp.w   EN_X(a0),d4
        bne.s   .ew_col
        cmp.w   EN_Y(a0),d5
        bne.s   .ew_col
        tst.w   EN_Z(a0)
        bne.s   .ew_col
        tst.w   EN_VZ(a0)
        bne.s   .ew_col
        cmpi.w  #1,cur_mission
        beq.s   .ew_col
        lea     en_elev,a3
        tst.w   (a3,d7.w)
        beq.s   .ew_col
        clr.w   col3d_climb_type
        move.w  (a7)+,d6
        bra.w   .ew_lad_chk
.ew_col:
        move.w  EN_X(a0),-(a7)          ; new_x
        move.w  EN_Y(a0),-(a7)          ; new_y
        ; Use old_y for sync when delta is small (walk), keep new_y on teleport!
        move.w  EN_Y(a0),d1
        sub.w   d5,d1
        bpl.s   .ew_sya1
        neg.w   d1
.ew_sya1:
        cmpi.w  #16,d1
        bgt.s   .ew_sye
        move.w  d4,EN_X(a0)
        move.w  d5,EN_Y(a0)
.ew_sye:
        jsr     col3d_sync_enemy        ; d0=oldX, d1=oldY_d, d2=Z_abs, a4=hdr
        move.w  d0,-(a7)                ; save rev_x
        move.w  d1,-(a7)                ; save rev_yd
        move.w  4(a7),d1                ; new_y
        move.w  6(a7),d0                ; new_x
        lea     en_elev,a3
        move.w  10(a4),d3               ; C_proj
        sub.w   d1,d3
        sub.w   (a3,d7.w),d3            ; new Y_depth
        move.w  d3,d1
        ; Apply EN_VZ gravity if airborne
        move.w  EN_VZ(a0),d3
        add.w   d3,d2
        tst.w   EN_Z(a0)
        bgt.s   .ew_grv
        tst.w   d3
        beq.s   .ew_res
.ew_grv:
        btst    #0,wp_grav_tick+1
        beq.s   .ew_res
        subq.w  #1,EN_VZ(a0)
        move.w  EN_VZ(a0),d3
.ew_res:
        jsr     col3d_resolve
        ; Conveyor belt push (+1 px right every other tick on PR_TYPE=9!)
        cmpi.w  #9,col3d_floor_type
        bne.s   .ew_ncv2
        btst    #0,wp_grav_tick+1
        beq.s   .ew_ncv2
        addq.w  #1,d0
.ew_ncv2:
        ; Walking AI stays shy of pits/river (triggers 4/5) unless knocked back!
        cmpi.w  #4,col3d_trig
        beq.s   .ew_rev
        cmpi.w  #5,col3d_trig
        bne.s   .ew_nrv
.ew_rev:
        move.w  (a7),d1
        move.w  2(a7),d0
        bra.s   .ew_wb
.ew_nrv:
        ; Off-screen walk-in guard: skip walk-off gravity & pit KO until enemy enters [0, play_w_px)!
        tst.w   d0
        bmi.s   .ew_gnd
        cmp.w   play_w_px(pc),d0
        bge.s   .ew_gnd
        ; Fell below pit_z_min -> pit KO!
        cmp.w   12(a4),d2
        ble.s   .ew_pko
        tst.w   col3d_grounded
        bne.s   .ew_gnd
        ; Walked off a ledge with EN_Z==0/EN_VZ==0:
        ;   - if a solid floor exists underneath (e.g. block -> street), drop cleanly (no air-walking!)
        ;   - if deadly pit void underneath (no floor > pit_z_min), revert so walking AI never suicides!
        tst.w   EN_VZ(a0)
        bne.s   .ew_wb
        tst.w   EN_Z(a0)
        bne.s   .ew_drop
        move.w  d0,d3
        jsr     col3d_floor_below
        tst.w   d0
        beq.s   .ew_rev
        move.w  d3,d0
.ew_drop:
        move.w  #-1,EN_VZ(a0)
        bra.s   .ew_wb
.ew_gnd:
        clr.w   EN_VZ(a0)
        ; Blocked by a step wall while chasing a higher player -> hop up onto block/girder!
        move.w  col3d_wall(pc),d3
        andi.w  #5,d3
        beq.s   .ew_wb
        lea     en_elev,a3
        move.w  p1_elev(pc),d3
        sub.w   (a3,d7.w),d3
        ble.s   .ew_wb
        cmpi.w  #56,d3
        bgt.s   .ew_wb
        move.w  #7,EN_VZ(a0)
        addq.w  #7,d2
.ew_wb:
        jsr     col3d_writeback_enemy
        addq.l  #8,a7                   ; pop rev_yd, rev_x, new_y, new_x
        move.w  (a7)+,d6                ; restore loop counter
        bra.s   .ew_lad_chk
.ew_pko:
        addq.l  #8,a7
        move.w  (a7)+,d6
        bsr.w   enemy_pit_ko
        bra.w   eu_nxt
.ew_lad_chk:
        ; If Williams/Roper/Black Roper arrived at a ladder to match player elevation, start climbing!
        move.w  EN_ON_LEDGE(a0),d0
        cmp.w   p1_on_ledge(pc),d0
        beq.w   .ew_wpn
        move.w  EN_TYPE(a0),d0
        cmpi.w  #ETYPE_ROPER,d0
        ble.s   .ew_can_cl2
        cmpi.w  #ETYPE_ROPER_BLK,d0
        bne.w   .ew_wpn
.ew_can_cl2:
        cmpi.w  #WPN_BARREL,EN_WEAPON(a0)
        beq.w   .ew_wpn
        cmpi.w  #WPN_CRATE,EN_WEAPON(a0)
        beq.w   .ew_wpn
        cmpi.w  #WPN_BOULDER,EN_WEAPON(a0)
        beq.w   .ew_wpn
        cmpi.w  #1,cur_mission
        beq.s   .ew_lc_m2
        cmpi.w  #2,cur_mission
        beq.s   .ew_lc_m3
        move.w  #LAD1_X,d0
        cmpi.w  #650,EN_X(a0)
        blt.s   .ew_lcx
        move.w  #LAD2_X,d0
        bra.s   .ew_lcx
.ew_lc_m2:
        move.w  #M2_LAD_X,d0
        bra.s   .ew_lcx
.ew_lc_m3:
        move.w  #M3_LAD_X,d0
.ew_lcx:
        move.w  EN_X(a0),d1
        sub.w   d0,d1
        bpl.s   .ew_lca
        neg.w   d1
.ew_lca:
        cmpi.w  #4,d1
        bgt.s   .ew_wpn
        tst.w   EN_ON_LEDGE(a0)
        bne.s   .ew_cl_dn
        tst.w   col3d_climb_type
        bne.s   .ew_cl_go_pre
        bsr.w   get_ledge_exit_y
        addi.w  #12,d0
        cmp.w   EN_Y(a0),d0
        blt.s   .ew_wpn
.ew_cl_go_pre:
        move.w  EN_X(a0),d1
        move.w  #LAD1_X,d0
        cmpi.w  #1,cur_mission
        beq.s   .ew_cl_m2
        cmpi.w  #2,cur_mission
        beq.s   .ew_cl_m3
        bra.s   .ew_cl_m1
.ew_cl_m2:
        move.w  #M2_LAD_X,d0
        bra.s   .ew_cl_go
.ew_cl_m3:
        move.w  #M3_LAD_X,d0
        bra.s   .ew_cl_go
.ew_cl_m1:
        cmpi.w  #650,d1
        blt.s   .ew_cl_go
        move.w  #LAD2_X,d0
.ew_cl_go:
        move.w  d0,EN_X(a0)
        move.w  #EST_CLIMB,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt
.ew_cl_dn:
        move.w  d0,EN_X(a0)
        clr.w   EN_ON_LEDGE(a0)
        move.w  #EST_CLIMB,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt
.ew_wpn:
        ; If actively seeking a ground weapon (AI Mode 3, arcade $4659–$4676): check arrival & skip attacks!
        move.w  (a2),d4
        bmi.w   .ew_at
        lsl.w   #4,d4
        lea     weapons,a1
        adda.w  d4,a1
        cmpi.w  #1,WP_ACTIVE(a1)
        bne.w   .ew_sk_ab
        move.w  WP_X(a1),d0
        cmp.w   EN_X(a0),d0
        blt.s   .ew_skfl
        clr.w   EN_FACING(a0)
        bra.s   .ew_skd
.ew_skfl:
        move.w  #1,EN_FACING(a0)
.ew_skd:
        sub.w   EN_X(a0),d0
        bpl.s   .ew_skax
        neg.w   d0
.ew_skax:
        cmpi.w  #20,d0
        bgt.w   eu_nxt
        move.w  WP_Y(a1),d1
        sub.w   EN_Y(a0),d1
        bpl.s   .ew_skay
        neg.w   d1
.ew_skay:
        cmpi.w  #6,d1
        bgt.w   eu_nxt
        ; Arrived at ground weapon!
        cmpi.w  #WPN_BARREL,WP_TYPE(a1)
        beq.s   .ew_skhv
        cmpi.w  #WPN_CRATE,WP_TYPE(a1)
        beq.s   .ew_skhv
        cmpi.w  #WPN_BOULDER,WP_TYPE(a1)
        bne.s   .ew_sklt
.ew_skhv:
        ; Heavy oil drum / crate: attach immediately + 12-tick EST_LIFT (arcade $a44f!)
        clr.w   WP_ACTIVE(a1)
        move.w  WP_TYPE(a1),EN_WEAPON(a0)
        move.w  #-1,(a2)
        move.w  #EST_LIFT,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        moveq   #SFX_PICKUP,d0
        bsr.w   audio_play_sfx_idx
        bra.w   eu_nxt
.ew_sklt:
        ; Light weapon (Bat/Knife/Whip): kneel crouch EST_PICKUP (8 ticks, arcade $9dec!)
        move.w  #EST_PICKUP,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt
.ew_sk_ab:
        move.w  #-1,(a2)
.ew_at: ; Ready to attack? (Attacks Billy even during grab/punch/kick — real arcade pressure!)
        tst.w   EN_COOLDOWN(a0)
        bne.w   eu_nxt
        move.w  p1_state(pc),d0
        cmpi.w  #PST_KNOCKBACK,d0
        blt.s   .ew_aok
        cmpi.w  #PST_GETUP,d0
        ble.w   eu_nxt
        cmpi.w  #PST_CLIMB,d0
        beq.w   eu_nxt
.ew_aok:
        move.w  EN_ON_LEDGE(a0),d0
        cmp.w   p1_on_ledge(pc),d0      ; must share elevation to attack!
        bne.w   eu_nxt
        ; Ranged barrel/crate throw check (enemy carrying WPN_BARREL or WPN_CRATE at 56..168 px, onscreen!)
        cmpi.w  #WPN_BARREL,EN_WEAPON(a0)
        beq.s   .ew_bgo
        cmpi.w  #WPN_CRATE,EN_WEAPON(a0)
        beq.s   .ew_bgo
        cmpi.w  #WPN_BOULDER,EN_WEAPON(a0)
        bne.s   .ew_dchk
.ew_bgo:
        move.w  EN_X(a0),d0
        cmp.w   cam_x(pc),d0
        blt.w   eu_nxt
        move.w  cam_x(pc),d2
        addi.w  #PLAY_W,d2
        cmp.w   d2,d0
        bgt.w   eu_nxt
        sub.w   p1_x(pc),d0
        bpl.s   .ew_brx
        neg.w   d0
.ew_brx:
        cmpi.w  #56,d0
        blt.w   eu_nxt
        cmpi.w  #168,d0
        bgt.w   eu_nxt
        move.w  EN_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .ew_bry
        neg.w   d1
.ew_bry:
        cmpi.w  #16,d1
        bgt.w   eu_nxt
        move.w  #EATK_BARREL,EN_ATK_TYPE(a0)
        cmpi.w  #WPN_CRATE,EN_WEAPON(a0)
        bne.s   .ew_brb
        move.w  #EATK_CRATE,EN_ATK_TYPE(a0)
        bra.s   .ew_brs
.ew_brb:
        cmpi.w  #WPN_BOULDER,EN_WEAPON(a0)
        bne.s   .ew_brs
        move.w  #EATK_BOULDER,EN_ATK_TYPE(a0)
.ew_brs:
        move.w  #EST_WINDUP,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt
.ew_dchk:
        ; Ranged dynamite throw check (90..190 px, onscreen!)
        cmpi.w  #WPN_DYNAMITE,EN_WEAPON(a0)
        bne.s   .ew_kchk
        move.w  EN_X(a0),d0
        cmp.w   cam_x(pc),d0
        blt.w   .ew_melee
        move.w  cam_x(pc),d2
        addi.w  #PLAY_W,d2
        cmp.w   d2,d0
        bgt.w   .ew_melee
        sub.w   p1_x(pc),d0
        bpl.s   .ew_dyx
        neg.w   d0
.ew_dyx:
        cmpi.w  #70,d0
        blt.w   .ew_melee
        cmpi.w  #190,d0
        bgt.w   .ew_melee
        move.w  EN_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .ew_dyy
        neg.w   d1
.ew_dyy:
        cmpi.w  #18,d1
        bgt.w   .ew_melee
        move.w  #EATK_DYNAMITE,EN_ATK_TYPE(a0)
        move.w  #EST_WINDUP,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt
.ew_kchk:
        ; Ranged knife throw check (any enemy carrying WPN_KNIFE at 44..210 px, onscreen!)
        cmpi.w  #WPN_KNIFE,EN_WEAPON(a0)
        bne.w   .ew_jk_chk
        move.w  EN_X(a0),d0
        cmp.w   cam_x(pc),d0
        blt.w   .ew_melee
        move.w  cam_x(pc),d2
        addi.w  #PLAY_W,d2
        cmp.w   d2,d0
        bgt.w   .ew_melee
        sub.w   p1_x(pc),d0
        bpl.s   .ew_kx
        neg.w   d0
.ew_kx: cmpi.w  #44,d0
        blt.w   .ew_melee
        cmpi.w  #210,d0
        bgt.w   .ew_melee
        move.w  EN_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .ew_ky
        neg.w   d1
.ew_ky: cmpi.w  #14,d1
        bgt.w   .ew_melee
        move.w  #EATK_KNIFE,EN_ATK_TYPE(a0)
        move.w  #EST_WINDUP,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt
.ew_jk_chk:
        ; Mid-range airborne flying jump kick (Williams / Roper / Black Roper / Boss Jeff!)
        tst.w   EN_WEAPON(a0)
        bne.w   .ew_melee
        tst.w   EN_ON_LEDGE(a0)
        bne.w   .ew_melee
        move.w  EN_TYPE(a0),d4
        cmpi.w  #ETYPE_ROPER,d4
        ble.s   .ew_jk_ty
        cmpi.w  #ETYPE_ROPER_BLK,d4
        beq.s   .ew_jk_ty
        cmpi.w  #ETYPE_JEFF,d4
        bne.s   .ew_melee
.ew_jk_ty:
        move.w  EN_X(a0),d0
        cmp.w   cam_x(pc),d0
        blt.s   .ew_melee
        move.w  cam_x(pc),d2
        addi.w  #PLAY_W,d2
        cmp.w   d2,d0
        bgt.s   .ew_melee
        sub.w   p1_x(pc),d0
        bpl.s   .ew_jkx
        neg.w   d0
.ew_jkx:
        cmpi.w  #56,d0
        blt.s   .ew_melee
        cmpi.w  #108,d0
        bgt.s   .ew_melee
        move.w  EN_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .ew_jky
        neg.w   d1
.ew_jky:
        cmpi.w  #12,d1
        bgt.s   .ew_melee
        move.w  EN_ANIM(a0),d5
        add.w   EN_AI_PHASE(a0),d5
        andi.w  #$1f,d5
        bne.s   .ew_melee
        move.w  #EST_JUMPKICK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        clr.w   EN_FLASH(a0)            ; once-per-jump hit flag
        move.w  #1,EN_Z(a0)
        move.w  #6,EN_VZ(a0)            ; ~37 px arc, ~24 ticks airtime
        move.w  #3,EN_VX(a0)            ; ~72 px horizontal leap
        tst.w   EN_FACING(a0)
        beq.w   eu_nxt
        neg.w   EN_VX(a0)
        bra.w   eu_nxt
.ew_melee:
        move.w  EN_X(a0),d0
        sub.w   p1_x(pc),d0
        bpl.s   .ew_ax
        neg.w   d0
.ew_ax: moveq   #40,d2
        cmpi.w  #WPN_WHIP,EN_WEAPON(a0)
        bne.s   .ew_rb
        moveq   #50,d2                  ; Whip reach (only while armed!)
        bra.s   .ew_r2
.ew_rb: cmpi.w  #WPN_BAT,EN_WEAPON(a0)
        bne.s   .ew_r2
        moveq   #48,d2                  ; Baseball bat reach
.ew_r2: cmp.w   d2,d0
        bgt.w   eu_nxt
        move.w  EN_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .ew_ay
        neg.w   d1
.ew_ay: cmpi.w  #13,d1
        bgt.w   eu_nxt
        ; Choose archetype attack move!
        clr.w   EN_ATK_TYPE(a0)
        cmpi.w  #WPN_BAT,EN_WEAPON(a0)
        bne.s   .ew_nbat
        move.w  #EATK_BAT,EN_ATK_TYPE(a0)
        bra.w   .ew_goa
.ew_nbat:
        move.w  EN_TYPE(a0),d4
        cmpi.w  #ETYPE_LINDA,d4
        beq.w   .ew_goa
        move.w  EN_ANIM(a0),d5
        lsr.w   #2,d5
        add.w   EN_AI_PHASE(a0),d5
        cmpi.w  #ETYPE_ABOBO,d4
        beq.s   .ew_aba
        cmpi.w  #ETYPE_ABOBO_BLK,d4
        beq.s   .ew_aba
        cmpi.w  #ETYPE_ABOBO_GRN,d4
        beq.s   .ew_aba
        cmpi.w  #ETYPE_JEFF,d4
        bne.s   .ew_n_jf
        ; Boss Jeff: Punch, Uppercut, Elbow, Headbutt!
        andi.w  #3,d5
        cmpi.w  #1,d5
        bne.s   .ew_j2
        move.w  #EATK_UPPER,EN_ATK_TYPE(a0)
        bra.w   .ew_goa
.ew_j2: cmpi.w  #2,d5
        bne.s   .ew_j3
        move.w  #EATK_ELBOW,EN_ATK_TYPE(a0)
        bra.w   .ew_goa
.ew_j3: cmpi.w  #3,d5
        bne.w   .ew_goa
        move.w  #EATK_HEADBUTT,EN_ATK_TYPE(a0)
        bra.w   .ew_goa
.ew_n_jf:
        ; Williams / Roper / Black Roper: authentic ground punches (NEVER grounded f25 kick!)
        cmpi.w  #ETYPE_WILLIAMS,d4
        bne.s   .ew_rp_atk
        andi.w  #3,d5
        cmpi.w  #1,d5
        bne.s   .ew_w_u
        move.w  #EATK_PUNCH2,EN_ATK_TYPE(a0)
        bra.s   .ew_goa
.ew_w_u:
        cmpi.w  #3,d5
        bne.s   .ew_goa
        move.w  #EATK_UPPER,EN_ATK_TYPE(a0)
        bra.w   .ew_goa
.ew_rp_atk:
        andi.w  #1,d5
        beq.s   .ew_goa
        move.w  #EATK_PUNCH2,EN_ATK_TYPE(a0)
        bra.s   .ew_goa
.ew_aba:
        ; Abobo / Black Abobo: Punch (0), Kick (1), or Two-Handed Shove (2)!
        andi.w  #3,d5
        cmpi.w  #3,d5
        bne.s   .ew_ab2
        moveq   #EATK_SHOVE,d5
.ew_ab2:
        move.w  d5,EN_ATK_TYPE(a0)
.ew_goa:
        move.w  #EST_WINDUP,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt

; Per-archetype 8.8 fixed-point walk speeds: Williams, Roper, Linda, Bald Abobo, Black Roper, Black Abobo, Jeff, Green Abobo
en_spd_x:       dc.w $0100, $00e6, $0120, $00c0, $00f0, $00c0, $0140, $00c8 ; 1.00, 0.90, 1.125, 0.75, 0.94, 0.75, 1.25, 0.78 px/VBL
en_spd_y:       dc.w $00a0, $0090, $00b0, $0080, $0098, $0080, $00b8, $0084 ; 0.625, 0.56, 0.69, 0.50, 0.59, 0.50, 0.72, 0.52 px/VBL

eu_windup:
        addq.w  #1,EN_TIMER(a0)
        moveq   #10,d0                  ; crisp 0.20s arcade telegraph for Williams/Roper/Linda
        cmpi.w  #ETYPE_ABOBO,EN_TYPE(a0)
        beq.s   .ewu_h
        cmpi.w  #ETYPE_ABOBO_BLK,EN_TYPE(a0)
        beq.s   .ewu_h
        cmpi.w  #ETYPE_ABOBO_GRN,EN_TYPE(a0)
        beq.s   .ewu_h
        cmpi.w  #EATK_KNIFE,EN_ATK_TYPE(a0)
        bne.s   .ewu_c
.ewu_h: moveq   #14,d0                  ; heavier 0.28s telegraph for Abobo / knife raise!
.ewu_c: cmp.w   EN_TIMER(a0),d0
        bgt.w   eu_nxt
        move.w  #EST_ATTACK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        ; Throw knife on windup -> attack transition!
        cmpi.w  #EATK_KNIFE,EN_ATK_TYPE(a0)
        bne.s   .ea_nbr
        cmpi.w  #WPN_KNIFE,EN_WEAPON(a0)
        bne.s   .ea_nw
        clr.w   EN_WEAPON(a0)           ; disarm on throw
        bsr.w   weapon_enemy_throw_knife
        bra.w   eu_nxt
.ea_nbr:
        cmpi.w  #EATK_DYNAMITE,EN_ATK_TYPE(a0)
        bne.s   .ea_ndy
        cmpi.w  #WPN_DYNAMITE,EN_WEAPON(a0)
        bne.s   .ea_nw
        clr.w   EN_WEAPON(a0)           ; disarm on throw
        bsr.w   weapon_enemy_throw_dynamite
        bra.w   eu_nxt
.ea_ndy:
        cmpi.w  #EATK_BARREL,EN_ATK_TYPE(a0)
        beq.s   .ea_bhv
        cmpi.w  #EATK_CRATE,EN_ATK_TYPE(a0)
        beq.s   .ea_bhv
        cmpi.w  #EATK_BOULDER,EN_ATK_TYPE(a0)
        bne.s   .ea_nw
.ea_bhv:
        cmpi.w  #WPN_BARREL,EN_WEAPON(a0)
        beq.s   .ea_bth
        cmpi.w  #WPN_CRATE,EN_WEAPON(a0)
        beq.s   .ea_bth
        cmpi.w  #WPN_BOULDER,EN_WEAPON(a0)
        bne.s   .ea_nw
.ea_bth:
        clr.w   EN_WEAPON(a0)           ; disarm on throw
        bsr.w   weapon_enemy_throw_barrel
        bra.w   eu_nxt
.ea_nw: moveq   #SFX_PUNCH,d0
        cmpi.w  #WPN_WHIP,EN_WEAPON(a0)
        bne.s   .ea_sb
        moveq   #SFX_WHIP,d0
        bra.s   .ea_s
.ea_sb: cmpi.w  #EATK_BAT,EN_ATK_TYPE(a0)
        bne.s   .ea_s
        moveq   #SFX_ELBOW,d0
.ea_s:  bsr.w   audio_play_sfx_idx
        bra.w   eu_nxt

eu_attack:
        addq.w  #1,EN_TIMER(a0)
        cmpi.w  #EATK_KNIFE,EN_ATK_TYPE(a0) ; knife projectile handles its own hit!
        beq.w   .ea_end
        cmpi.w  #EATK_DYNAMITE,EN_ATK_TYPE(a0) ; dynamite projectile handles its own blast!
        beq.w   .ea_end
        cmpi.w  #EATK_BARREL,EN_ATK_TYPE(a0) ; barrel projectile handles its own hit!
        beq.w   .ea_end
        cmpi.w  #EATK_CRATE,EN_ATK_TYPE(a0)  ; crate projectile handles its own hit!
        beq.w   .ea_end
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
        move.w  EN_ON_LEDGE(a0),d0
        cmp.w   p1_on_ledge(pc),d0      ; isolate street vs roof-ledge hits!
        bne.w   .ea_end
        cmpi.w  #28,p1_z
        bgt.w   .ea_end
        move.w  EN_X(a0),d0
        sub.w   p1_x(pc),d0
        bpl.s   .ea_ax
        neg.w   d0
.ea_ax: moveq   #40,d2
        cmpi.w  #WPN_WHIP,EN_WEAPON(a0)
        bne.s   .ea_rk
        moveq   #52,d2                  ; whip reach
        bra.s   .ea_r2
.ea_rk: cmpi.w  #EATK_BAT,EN_ATK_TYPE(a0)
        bne.s   .ea_rk2
        moveq   #48,d2                  ; baseball bat reach
        bra.s   .ea_r2
.ea_rk2:
        cmpi.w  #EATK_KICK,EN_ATK_TYPE(a0)
        bne.s   .ea_r2
        moveq   #46,d2                  ; kick reach
.ea_r2: cmp.w   d2,d0
        bgt.w   .ea_end
        move.w  EN_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .ea_ay
        neg.w   d1
.ea_ay: cmpi.w  #14,d1
        bgt.w   .ea_end
        ; Hit Billy! Authentic arcade damage scaling (5 blocks = 100 HP)
        moveq   #12,d0                  ; standard punch / left punch
        cmpi.w  #EATK_KICK,EN_ATK_TYPE(a0)
        beq.s   .ea_d_hi
        cmpi.w  #EATK_UPPER,EN_ATK_TYPE(a0)
        bne.s   .ea_d1
.ea_d_hi:
        moveq   #14,d0                  ; Williams uppercut / Abobo kick
.ea_d1: cmpi.w  #WPN_WHIP,EN_WEAPON(a0)
        bne.s   .ea_d1b
        moveq   #16,d0                  ; Linda whip crack
        bra.s   .ea_d2
.ea_d1b:
        cmpi.w  #EATK_BAT,EN_ATK_TYPE(a0)
        bne.s   .ea_d2
        moveq   #18,d0                  ; Enemy baseball bat smack!
.ea_d2: cmpi.w  #ETYPE_ABOBO,EN_TYPE(a0)
        beq.s   .ea_abd
        cmpi.w  #ETYPE_ABOBO_BLK,EN_TYPE(a0)
        beq.s   .ea_abd
        cmpi.w  #ETYPE_ABOBO_GRN,EN_TYPE(a0)
        bne.s   .ea_dm
.ea_abd:
        moveq   #20,d0                  ; Abobo / Black Abobo punch/kick
        cmpi.w  #EATK_SHOVE,EN_ATK_TYPE(a0)
        bne.s   .ea_dm
        moveq   #22,d0                  ; Abobo two-handed shove!
.ea_dm: sub.w   d0,p1_hp
        bpl.s   .ea_hp
        clr.w   p1_hp
.ea_hp: bset.b  #1,hud_dirty_flag
        bsr.w   release_grabbed
        move.w  #-1,p1_pick_slot
        move.w  #3,hitstop_frames
        moveq   #SFX_HIT,d0
        cmpi.w  #EATK_BAT,EN_ATK_TYPE(a0)
        bne.s   .ea_sh0
        moveq   #SFX_BAT_HIT,d0
        bra.s   .ea_ss
.ea_sh0:
        cmpi.w  #ETYPE_ABOBO,EN_TYPE(a0)
        beq.s   .ea_sh
        cmpi.w  #ETYPE_ABOBO_BLK,EN_TYPE(a0)
        beq.s   .ea_sh
        cmpi.w  #ETYPE_ABOBO_GRN,EN_TYPE(a0)
        beq.s   .ea_sh
        cmpi.w  #WPN_WHIP,EN_WEAPON(a0)
        bne.s   .ea_ss
.ea_sh: moveq   #SFX_HIT_HEAVY,d0
.ea_ss: bsr.w   audio_play_sfx_idx
        ; If hit while climbing ladder, drop cleanly to street/deck level via knockback!
        cmpi.w  #PST_CLIMB,p1_state
        bne.s   .ea_ncl
        clr.w   p1_on_ledge
        bsr.w   get_ledge_exit_y
        move.w  d0,d1
        sub.w   p1_y(pc),d0
        bpl.s   .ea_clz
        moveq   #0,d0
.ea_clz:
        move.w  d0,p1_z
        move.w  d1,p1_y
        bra.w   .ea_kb_air
.ea_ncl:
        ; If hit while airborne (PST_JUMP / PST_JUMPKICK / p1_z > 0), ALWAYS knock down with gravity
        ; so Billy arcs smoothly back to p1_z = 0 (never freezes floating in PST_HURT!)
        tst.w   p1_z
        bgt.w   .ea_kb_air
        tst.w   p1_hp
        beq.w   .ea_kb
        cmpi.w  #ETYPE_ABOBO,EN_TYPE(a0)
        beq.w   .ea_kb
        cmpi.w  #ETYPE_ABOBO_BLK,EN_TYPE(a0)
        beq.w   .ea_kb
        cmpi.w  #ETYPE_ABOBO_GRN,EN_TYPE(a0)
        beq.s   .ea_kb
        cmpi.w  #WPN_WHIP,EN_WEAPON(a0) ; Linda's whip knocks Billy down cleanly like arcade!
        beq.s   .ea_kb
        cmpi.w  #EATK_BAT,EN_ATK_TYPE(a0) ; Enemy baseball bat knocks Billy down cleanly!
        beq.s   .ea_kb
        ; Drop carried oil drum if punched while holding it!
        cmpi.w  #WPN_BARREL,p1_weapon
        bne.s   .ea_hu
        movem.l d0-d3,-(a7)
        moveq   #WPN_BARREL,d0
        move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_weapon_uses(pc),d3
        bsr.w   weapon_spawn
        clr.w   p1_weapon
        clr.w   p1_weapon_uses
        move.b  #$ff,hud_dirty_flag
        movem.l (a7)+,d0-d3
.ea_hu: move.w  #PST_HURT,p1_state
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
        cmpi.w  #EATK_SHOVE,EN_ATK_TYPE(a0)
        bne.s   .ea_vx2
        move.w  #3,p1_vx                ; Abobo shove sends Billy flying farther!
.ea_vx2:
        tst.w   EN_FACING(a0)
        beq.w   .ea_end
        neg.w   p1_vx
.ea_end:
        cmpi.w  #14,EN_TIMER(a0)
        blo.w   eu_nxt
        move.w  #EST_WALK,EN_STATE(a0)
        ; Crisp arcade attack cooldown (22..34 ticks staggered by ai_phase!)
        moveq   #26,d0
        cmpi.w  #ETYPE_ABOBO,EN_TYPE(a0)
        beq.s   .ea_cd_ab
        cmpi.w  #ETYPE_ABOBO_BLK,EN_TYPE(a0)
        beq.s   .ea_cd_ab
        cmpi.w  #ETYPE_ABOBO_GRN,EN_TYPE(a0)
        bne.s   .ea_cd1
.ea_cd_ab:
        moveq   #32,d0
        bra.s   .ea_cd2
.ea_cd1:
        cmpi.w  #ETYPE_LINDA,EN_TYPE(a0)
        bne.s   .ea_cd2
        tst.w   EN_WEAPON(a0)
        bne.s   .ea_cd2
        moveq   #22,d0
.ea_cd2:
        move.w  EN_AI_PHASE(a0),d1
        andi.w  #3,d1
        lsl.w   #2,d1
        add.w   d1,d0
        move.w  d0,EN_COOLDOWN(a0)
        bra.w   eu_nxt

; Airborne mid-range flying jump kick (Williams / White Roper / unarmed Black Roper)
eu_jumpkick:
        move.w  EN_VX(a0),d0
        add.w   d0,EN_X(a0)
        move.w  cam_x(pc),d0
        addi.w  #12,d0
        cmp.w   EN_X(a0),d0
        ble.s   .ej_cr
        move.w  d0,EN_X(a0)
.ej_cr: move.w  cam_x(pc),d0
        addi.w  #PLAY_W-12,d0
        cmp.w   EN_X(a0),d0
        bge.s   .ej_cw
        move.w  d0,EN_X(a0)
.ej_cw: cmpi.w  #WALK_MIN_X,EN_X(a0)
        bge.s   .ej_cw2
        move.w  #WALK_MIN_X,EN_X(a0)
.ej_cw2:
        move.w  walk_max_x(pc),d0
        cmp.w   EN_X(a0),d0
        bge.s   .ej_phy
        move.w  d0,EN_X(a0)
.ej_phy:
        move.w  EN_VZ(a0),d0
        add.w   d0,EN_Z(a0)
        addq.w  #1,EN_TIMER(a0)
        btst    #0,EN_TIMER+1(a0)
        beq.s   .ej_sfx
        subq.w  #1,EN_VZ(a0)
.ej_sfx:
        cmpi.w  #5,EN_TIMER(a0)
        bne.s   .ej_hit
        moveq   #SFX_KICK,d0
        bsr.w   audio_play_sfx_idx
.ej_hit:
        cmpi.w  #5,EN_TIMER(a0)
        blo.w   .ej_lnd
        tst.w   EN_FLASH(a0)
        bne.w   .ej_lnd
        tst.w   EN_Z(a0)
        ble.w   .ej_lnd
        cmpi.w  #38,EN_Z(a0)
        bgt.w   .ej_lnd
        tst.w   p1_invuln
        bne.w   .ej_lnd
        move.w  p1_state(pc),d0
        cmpi.w  #PST_KNOCKBACK,d0
        blt.s   .ej_sok
        cmpi.w  #PST_GETUP,d0
        ble.w   .ej_lnd
.ej_sok:
        move.w  EN_ON_LEDGE(a0),d0
        cmp.w   p1_on_ledge(pc),d0
        bne.w   .ej_lnd
        move.w  EN_X(a0),d0
        sub.w   p1_x(pc),d0
        bpl.s   .ej_ax
        neg.w   d0
.ej_ax: cmpi.w  #34,d0
        bgt.w   .ej_lnd
        move.w  EN_Y(a0),d1
        sub.w   p1_y(pc),d1
        bpl.s   .ej_ay
        neg.w   d1
.ej_ay: cmpi.w  #14,d1
        bgt.w   .ej_lnd
        move.w  EN_Z(a0),d2
        sub.w   p1_z(pc),d2
        bpl.s   .ej_az
        neg.w   d2
.ej_az: cmpi.w  #26,d2
        bgt.w   .ej_lnd
        ; Flying jump kick connects!
        move.w  #1,EN_FLASH(a0)
        subi.w  #16,p1_hp
        bpl.s   .ej_hp
        clr.w   p1_hp
.ej_hp: bset.b  #1,hud_dirty_flag
        bsr.w   release_grabbed
        move.w  #-1,p1_pick_slot
        move.w  #3,hitstop_frames
        moveq   #SFX_HIT_HEAVY,d0
        bsr.w   audio_play_sfx_idx
        cmpi.w  #PST_CLIMB,p1_state
        bne.s   .ej_ncl
        clr.w   p1_on_ledge
        bsr.w   get_ledge_exit_y
        move.w  d0,d1
        sub.w   p1_y(pc),d0
        bpl.s   .ej_clz
        moveq   #0,d0
.ej_clz:
        move.w  d0,p1_z
        move.w  d1,p1_y
        bra.s   .ej_kba
.ej_ncl:
        cmpi.w  #WPN_BARREL,p1_weapon
        bne.s   .ej_nb
        movem.l d0-d3,-(a7)
        moveq   #WPN_BARREL,d0
        move.w  p1_x(pc),d1
        move.w  p1_y(pc),d2
        move.w  p1_weapon_uses(pc),d3
        bsr.w   weapon_spawn
        clr.w   p1_weapon
        clr.w   p1_weapon_uses
        move.b  #$ff,hud_dirty_flag
        movem.l (a7)+,d0-d3
.ej_nb: tst.w   p1_z
        bgt.s   .ej_kba
        move.w  #PST_KNOCKBACK,p1_state
        clr.w   p1_timer
        move.w  #6,p1_vz
        bra.s   .ej_kvx
.ej_kba:
        move.w  #PST_KNOCKBACK,p1_state
        clr.w   p1_timer
        move.w  #4,p1_vz
.ej_kvx:
        move.w  #2,p1_vx
        tst.w   EN_FACING(a0)
        beq.s   .ej_lnd
        neg.w   p1_vx
.ej_lnd:
        tst.w   EN_Z(a0)
        bgt.w   eu_nxt
        clr.w   EN_Z(a0)
        clr.w   EN_VZ(a0)
        clr.w   EN_VX(a0)
        clr.w   EN_FLASH(a0)
        move.w  #EST_WALK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        moveq   #44,d0
        move.w  EN_AI_PHASE(a0),d1
        andi.w  #3,d1
        mulu.w  #6,d1
        add.w   d1,d0
        move.w  d0,EN_COOLDOWN(a0)
        bra.w   eu_nxt

; Enemy 8-tick one-knee crouch pickup (f16, arcade $9dec state $0d!)
eu_pickup:
        move.w  (a2),d0
        bmi.s   .ep_abt
        lsl.w   #4,d0
        lea     weapons,a1
        adda.w  d0,a1
        cmpi.w  #1,WP_ACTIVE(a1)        ; still unclaimed on the ground?
        bne.s   .ep_abt
        addq.w  #1,EN_TIMER(a0)
        cmpi.w  #8,EN_TIMER(a0)
        blo.w   eu_nxt
        clr.w   WP_ACTIVE(a1)
        move.w  WP_TYPE(a1),EN_WEAPON(a0)
        move.w  #-1,(a2)
        move.w  #EST_WALK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        move.w  #16,EN_COOLDOWN(a0)
        moveq   #SFX_PICKUP,d0
        bsr.w   audio_play_sfx_idx
        bra.w   eu_nxt
.ep_abt:
        move.w  #-1,(a2)
        move.w  #EST_WALK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt

; Enemy 12-tick 3-frame heavy oil drum lift (f71->f72->f74, arcade $a418 state $16!)
eu_lift:
        addq.w  #1,EN_TIMER(a0)
        cmpi.w  #12,EN_TIMER(a0)
        blo.w   eu_nxt
        move.w  #EST_WALK,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        move.w  #18,EN_COOLDOWN(a0)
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
        move.w  d6,-(a7)
        moveq   #3,d7
        sub.w   d6,d7
        add.w   d7,d7
        jsr     col3d_sync_enemy
        add.w   EN_VX(a0),d0
        add.w   EN_VZ(a0),d2
        addq.w  #1,EN_TIMER(a0)
        btst    #0,EN_TIMER+1(a0)
        beq.s   .et_z
        subq.w  #1,EN_VZ(a0)
.et_z:  move.w  EN_VZ(a0),d3
        jsr     col3d_resolve
        move.w  d2,d4
        jsr     col3d_writeback_enemy
        move.w  (a7)+,d6
        cmpi.w  #4,col3d_trig
        beq.s   .et_pit
        cmpi.w  #5,col3d_trig
        beq.s   .et_pit
        cmp.w   12(a4),d4
        ble.s   .et_pit
        tst.w   col3d_grounded
        beq.w   eu_nxt
        tst.w   EN_VZ(a0)
        bgt.w   eu_nxt
        clr.w   EN_Z(a0)
        clr.w   EN_VZ(a0)
        move.w  #EST_LYING,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        moveq   #SFX_WALL_BREAK,d0
        bsr.w   audio_play_sfx_idx
        bra.w   eu_nxt
.et_pit:
        bsr.w   enemy_pit_ko
        bra.w   eu_nxt

eu_knockback:
        move.w  d6,-(a7)
        moveq   #3,d7
        sub.w   d6,d7
        add.w   d7,d7
        jsr     col3d_sync_enemy
        add.w   EN_VX(a0),d0
        add.w   EN_VZ(a0),d2
        addq.w  #1,EN_TIMER(a0)
        btst    #0,EN_TIMER+1(a0)
        beq.s   .ek_z
        subq.w  #1,EN_VZ(a0)
.ek_z:  move.w  EN_VZ(a0),d3
        jsr     col3d_resolve
        move.w  d2,d4
        jsr     col3d_writeback_enemy
        move.w  (a7)+,d6
        cmpi.w  #4,col3d_trig
        beq.s   .ek_pit
        cmpi.w  #5,col3d_trig
        beq.s   .ek_pit
        cmp.w   12(a4),d4
        ble.s   .ek_pit
        tst.w   col3d_grounded
        beq.w   eu_nxt
        tst.w   EN_VZ(a0)
        bgt.w   eu_nxt
        clr.w   EN_Z(a0)
        clr.w   EN_VZ(a0)
        move.w  #EST_LYING,EN_STATE(a0)
        clr.w   EN_TIMER(a0)
        bra.w   eu_nxt
.ek_pit:
        bsr.w   enemy_pit_ko
        bra.w   eu_nxt

; Mission 2 enemy pit check (cur_mission == 1, EN_ON_LEDGE == 0).
; Out: d0.w = 1 (Z=0) if in pit, else 0 (Z=1). Clobbers d0.
check_m2_en_pit:
        cmpi.w  #M2_PIT_X,EN_X(a0)
        blt.s   .ce2_st
        cmpi.w  #280,EN_Y(a0)
        blt.s   .ce2_st
        moveq   #1,d0
        rts
.ce2_st:
        cmpi.w  #M2_SPIT_Y,EN_Y(a0)
        ble.s   .ce2_blk
        cmpi.w  #420,EN_X(a0)
        bge.s   .ce2_blk
        move.w  EN_Y(a0),d0
        subi.w  #M2_SPIT_Y,d0
        addi.w  #M2_SPIT_X0,d0
        cmp.w   EN_X(a0),d0
        ble.s   .ce2_yes
.ce2_blk:
        cmpi.w  #450,EN_Y(a0)
        blt.s   .ce2_no
        cmpi.w  #460,EN_Y(a0)
        bge.s   .ce2_no
        cmpi.w  #218,EN_X(a0)
        blt.s   .ce2_no
        cmpi.w  #328,EN_X(a0)
        bge.s   .ce2_no
.ce2_yes:
        moveq   #1,d0
        rts
.ce2_no:
        moveq   #0,d0
        rts

; Mission 3 enemy pit check (broken wooden bridge gap OR knocked off steel bridge south edge!)
; Out: d0=1 if pit KO (Z=0), else d0=0 (Z=1)
check_m3_en_pit:
        cmpi.w  #M3_BR_GAP_X0,EN_X(a0)
        blt.s   .cm3_sbr
        cmpi.w  #M3_BR_GAP_X1,EN_X(a0)
        bgt.s   .cm3_sbr
        moveq   #1,d0
        rts
.cm3_sbr:
        cmpi.w  #M3_SBR_X0,EN_X(a0)
        blt.s   .cm3_no
        cmpi.w  #M3_SBR_X1,EN_X(a0)
        bgt.s   .cm3_no
        cmpi.w  #M3_SBR_Y1,EN_Y(a0)
        blt.s   .cm3_no
        moveq   #1,d0
        rts
.cm3_no:
        moveq   #0,d0
        rts

; Check if enemy (a0) X is inside active mission upper ledge -> Z=0 if inside
get_en_on_ledge_x:
        cmpi.w  #1,cur_mission
        beq.s   .elx_m2
        cmpi.w  #2,cur_mission
        beq.s   .elx_m3
        cmpi.w  #LEDGE_MIN_X,EN_X(a0)
        blt.s   .elx_no
        cmpi.w  #LEDGE_MAX_X,EN_X(a0)
        bgt.s   .elx_no
        moveq   #1,d0
        rts
.elx_m2:
        cmpi.w  #M2_LEDGE_MIN_X,EN_X(a0)
        blt.s   .elx_no
        cmpi.w  #M2_LEDGE_MAX_X,EN_X(a0)
        bgt.s   .elx_no
        moveq   #1,d0
        rts
.elx_m3:
        cmpi.w  #M3_LEDGE_MIN_X,EN_X(a0)
        blt.s   .elx_no
        cmpi.w  #M3_LEDGE_MAX_X,EN_X(a0)
        bgt.s   .elx_no
        moveq   #1,d0
        rts
.elx_no:
        moveq   #0,d0
        rts

; Instant pit KO hazard for enemy (a0) falling off Mission 2 middle deck!
enemy_pit_ko:
        move.w  #-1,(a2)
        clr.w   EN_HP(a0)
        clr.w   EN_ACTIVE(a0)
        addi.l  #500,p1_score
        bset.b  #0,hud_dirty_flag
        moveq   #SFX_DEATH_M,d0
        cmpi.w  #ETYPE_LINDA,EN_TYPE(a0)
        bne.s   .epk_s
        moveq   #SFX_DEATH_F,d0
.epk_s: bsr.w   audio_play_sfx_idx
        rts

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
        move.w  #18,EN_COOLDOWN(a0)
eu_nxt:
        tst.w   eu_swapped
        beq.s   .eun_ns
        bsr.w   player_swap_ctx
        clr.w   eu_swapped
.eun_ns:
        lea     EN_SIZE(a0),a0
        addq.l  #2,a2
        dbra    d6,eu_lp
        movem.l (a7)+,d0-d6/a0-a2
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
        bne.s   .ed_tw
        cmpi.w  #11,EN_TIMER(a0)
        blo.w   ed_nxt
        bra.s   .ed_t
.ed_tw: cmpi.w  #EST_WALL_EXIT,d5
        bne.s   .ed_t
        cmpi.w  #18,EN_TIMER(a0)        ; hidden while Wave 3 wall cracks/explodes!
        blo.w   ed_nxt
.ed_t:  move.w  EN_TYPE(a0),d4
        cmpi.w  #ETYPE_WILLIAMS,d4
        beq.w   .ed_will
        cmpi.w  #ETYPE_ROPER,d4
        beq.w   .ed_roper
        cmpi.w  #ETYPE_LINDA,d4
        beq.w   .ed_linda
        cmpi.w  #ETYPE_ROPER_BLK,d4
        beq.w   .ed_roper               ; unified Roper! White Roper applies SPR_REMAP_WROPER on emit
        cmpi.w  #ETYPE_ABOBO_BLK,d4
        beq.w   .ed_abobo_blk
        cmpi.w  #ETYPE_JEFF,d4
        beq.w   .ed_jeff
        bra.w   .ed_abobo

; Boss Jeff (Mission 2): reuses CORE_SPR.BIN Billy geometry with SPR_REMAP_JEFF (0 B extra sprite RAM!)
.ed_jeff:
        moveq   #SPR_BILLY_IDLE_R,d0
        cmpi.w  #EST_WALK,d5
        bne.s   .jf1
        move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_BILLY_WALK0_R,d0
        bra.s   .jf_em
.jf1:   cmpi.w  #EST_WINDUP,d5
        bne.s   .jf2
        moveq   #SPR_BILLY_PUNCH0_R,d0
        cmpi.w  #EATK_HEADBUTT,EN_ATK_TYPE(a0)
        bne.s   .jf_em
        moveq   #SPR_BILLY_HEADBUTT0_R,d0
        bra.s   .jf_em
.jf2:   cmpi.w  #EST_ATTACK,d5
        bne.s   .jf3
        moveq   #SPR_BILLY_PUNCH2_R,d0
        cmpi.w  #EATK_UPPER,EN_ATK_TYPE(a0)
        bne.s   .jf2e
        moveq   #SPR_BILLY_UPPERCUT_R,d0
        bra.s   .jf_em
.jf2e:  cmpi.w  #EATK_ELBOW,EN_ATK_TYPE(a0)
        bne.s   .jf2h
        moveq   #SPR_BILLY_ELBOW1_R,d0
        bra.s   .jf_em
.jf2h:  cmpi.w  #EATK_HEADBUTT,EN_ATK_TYPE(a0)
        bne.s   .jf_em
        moveq   #SPR_BILLY_HEADBUTT1_R,d0
        bra.s   .jf_em
.jf3:   cmpi.w  #EST_JUMPKICK,d5
        bne.s   .jf4
        moveq   #SPR_BILLY_JUMPKICK_R,d0
        bra.s   .jf_em
.jf4:   cmpi.w  #EST_HURT,d5
        beq.s   .jf_h
        cmpi.w  #EST_STUNNED,d5
        beq.s   .jf_h
        cmpi.w  #EST_HELD,d5
        bne.s   .jf5
.jf_h:  moveq   #SPR_BILLY_HURT_R,d0
        bra.s   .jf_em
.jf5:   cmpi.w  #EST_KNOCKBACK,d5
        beq.s   .jf_kb
        cmpi.w  #EST_THROWN,d5
        bne.s   .jf6
.jf_kb: moveq   #SPR_BILLY_KNOCKBACK_R,d0
        bra.s   .jf_em
.jf6:   cmpi.w  #EST_LYING,d5
        bne.s   .jf_em
        moveq   #SPR_BILLY_LYING_R,d0
.jf_em: add.w   EN_FACING(a0),d0
        ori.w   #SPR_REMAP_JEFF,d0
        move.w  EN_X(a0),d1
        move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        jsr     render_queue_sprite
        bra.w   ed_nxt

.ed_will:
        cmpi.w  #EST_CLIMB,d5
        bne.s   .w0
        move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        addi.w  #SPR_WILL_CLIMB0,d0
        bra.w   ed_emit_nf
.w0:    cmpi.w  #EST_PICKUP,d5
        bne.s   .w0w
        move.w  #SPR_WILL_CROUCH_R,d0
        bra.w   ed_emit
.w0w:   moveq   #SPR_WILL_IDLE_R,d0
        cmpi.w  #EST_WALK,d5
        bne.s   .w1
        move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_WILL_WALK0_R,d0
        bra.w   ed_emit_ewpn
.w1:    cmpi.w  #EST_WINDUP,d5
        bne.s   .w2
        cmpi.w  #EATK_KNIFE,EN_ATK_TYPE(a0)
        bne.s   .w1b
        move.w  #SPR_WILL_THROW0_R,d0
        bra.w   ed_emit
.w1b:   cmpi.w  #EATK_BAT,EN_ATK_TYPE(a0)
        bne.s   .w1p
        move.w  #SPR_WILL_BAT0_R,d0
        bra.w   ed_emit
.w1p:   moveq   #SPR_WILL_PUNCH0_R,d0
        bra.w   ed_emit
.w2:    cmpi.w  #EST_ATTACK,d5
        bne.s   .w2j
        cmpi.w  #EATK_KNIFE,EN_ATK_TYPE(a0)
        bne.s   .w2b
        move.w  #SPR_WILL_THROW1_R,d0
        bra.w   ed_emit
.w2b:   cmpi.w  #EATK_BAT,EN_ATK_TYPE(a0)
        bne.s   .w2p
        move.w  #SPR_WILL_BAT1_R,d0
        bra.w   ed_emit
.w2p:   moveq   #SPR_WILL_PUNCH1_R,d0
        cmpi.w  #EATK_PUNCH2,EN_ATK_TYPE(a0)
        bne.s   .w2u
        move.w  #SPR_WILL_PUNCH2_R,d0
        bra.w   ed_emit
.w2u:   cmpi.w  #EATK_UPPER,EN_ATK_TYPE(a0)
        bne.w   ed_emit
        move.w  #SPR_WILL_UPPER_R,d0
        bra.w   ed_emit
.w2j:   cmpi.w  #EST_JUMPKICK,d5
        bne.s   .w3
        move.w  #SPR_WILL_JUMP_R,d0
        cmpi.w  #5,EN_TIMER(a0)
        blo.w   ed_emit
        move.w  #SPR_WILL_KICK_R,d0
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
        cmpi.w  #EST_CLIMB,d5
        bne.s   .rb0
        move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        addi.w  #SPR_ROPER_CLIMB0,d0
        bra.w   ed_emit_nf
.rb0:   cmpi.w  #EST_PICKUP,d5
        bne.s   .rb0l
        move.w  #SPR_ROPER_CROUCH_R,d0
        bra.w   ed_emit
.rb0l:  cmpi.w  #EST_LIFT,d5
        bne.s   .rb0w
        move.w  EN_TIMER(a0),d0
        cmpi.w  #4,d0
        blo.s   .rbl0
        cmpi.w  #8,d0
        blo.s   .rbl1
        move.w  #SPR_ROPER_CARRY0_R,d0
        moveq   #56,d4
        bra.w   ed_emit_drum
.rbl1:  move.w  #SPR_ROPER_LIFT1_R,d0
        moveq   #24,d4
        bra.w   ed_emit_drum
.rbl0:  move.w  #SPR_ROPER_LIFT0_R,d0
        moveq   #20,d4
        bra.w   ed_emit_stand_drum
.rb0w:  cmpi.w  #EST_WALK,d5
        bne.s   .rb1
        cmpi.w  #WPN_BARREL,EN_WEAPON(a0)
        beq.s   .rb_hv
        cmpi.w  #WPN_CRATE,EN_WEAPON(a0)
        beq.s   .rb_hv
        cmpi.w  #WPN_BOULDER,EN_WEAPON(a0)
        bne.s   .rb_nb
.rb_hv: move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #1,d0
        add.w   d0,d0
        addi.w  #SPR_ROPER_CARRY0_R,d0
        moveq   #68,d4
        bra.w   ed_emit_drum
.rb_nb: move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        cmpi.w  #WPN_KNIFE,EN_WEAPON(a0)
        bne.s   .rb_wk
        addi.w  #SPR_ROPER_KNIFE_WALK0_R,d0
        bra.w   ed_emit
.rb_wk: addi.w  #SPR_ROPER_WALK0_R,d0
        bra.w   ed_emit_ewpn
.rb1:   cmpi.w  #EST_WINDUP,d5
        bne.s   .rb2
        cmpi.w  #EATK_KNIFE,EN_ATK_TYPE(a0)
        bne.s   .rb1b
        move.w  #SPR_ROPER_THROW0_R,d0
        bra.w   ed_emit
.rb1b:  cmpi.w  #EATK_BAT,EN_ATK_TYPE(a0)
        bne.s   .rb1r
        move.w  #SPR_ROPER_BAT0_R,d0
        bra.w   ed_emit
.rb1r:  cmpi.w  #EATK_BARREL,EN_ATK_TYPE(a0)
        beq.s   .rb1h
        cmpi.w  #EATK_CRATE,EN_ATK_TYPE(a0)
        bne.s   .rb1p
.rb1h:  move.w  #SPR_ROPER_CARRY0_R,d0
        moveq   #68,d4
        bra.w   ed_emit_drum
.rb1p:  move.w  #SPR_ROPER_PUNCH0_R,d0
        bra.w   ed_emit
.rb2:   cmpi.w  #EST_ATTACK,d5
        bne.s   .rb2j
        move.w  #SPR_ROPER_THROW1_R,d0
        cmpi.w  #EATK_KNIFE,EN_ATK_TYPE(a0)
        beq.w   ed_emit
        move.w  #SPR_ROPER_BAT1_R,d0
        cmpi.w  #EATK_BAT,EN_ATK_TYPE(a0)
        beq.w   ed_emit
        move.w  #SPR_ROPER_TOSS_R,d0
        cmpi.w  #EATK_BARREL,EN_ATK_TYPE(a0)
        beq.w   ed_emit
        cmpi.w  #EATK_CRATE,EN_ATK_TYPE(a0)
        beq.w   ed_emit
        move.w  #SPR_ROPER_PUNCH2_R,d0
        cmpi.w  #EATK_PUNCH2,EN_ATK_TYPE(a0)
        beq.w   ed_emit
        move.w  #SPR_ROPER_PUNCH1_R,d0
        bra.w   ed_emit
.rb2j:  cmpi.w  #EST_JUMPKICK,d5
        bne.s   .rb3
        move.w  #SPR_ROPER_JUMP_R,d0
        cmpi.w  #5,EN_TIMER(a0)
        blo.w   ed_emit
        move.w  #SPR_ROPER_KICK_R,d0
        bra.w   ed_emit
.rb3:   cmpi.w  #EST_HURT,d5
        bne.s   .rb4
        move.w  #SPR_ROPER_HURT_R,d0
        bra.w   ed_emit
.rb4:   cmpi.w  #EST_STUNNED,d5
        bne.s   .rb4h
        move.w  #SPR_ROPER_STUNNED_R,d0
        bra.w   ed_emit
.rb4h:  cmpi.w  #EST_HELD,d5
        bne.s   .rb5
        move.w  #SPR_ROPER_HELD_R,d0
        bra.w   ed_emit
.rb5:   cmpi.w  #EST_THROWN,d5
        bne.s   .rb6
        move.w  #SPR_ROPER_THROWN_R,d0
        bra.w   ed_emit
.rb6:   cmpi.w  #EST_KNOCKBACK,d5
        bne.s   .rb7
        move.w  #SPR_ROPER_KNOCKBACK_R,d0
        bra.w   ed_emit
.rb7:   cmpi.w  #EST_LYING,d5
        bne.s   .rb_id
        move.w  #SPR_ROPER_LYING_R,d0
        bra.w   ed_emit
.rb_id: move.w  #SPR_ROPER_IDLE_R,d0
        cmpi.w  #WPN_KNIFE,EN_WEAPON(a0)
        bne.w   ed_emit
        move.w  #SPR_ROPER_KNIFE_WALK0_R,d0
        bra.w   ed_emit

.ed_linda:
        cmpi.w  #EST_PICKUP,d5
        bne.s   .ed_ln0
        move.w  #SPR_LINDA_CROUCH_R,d0
        bra.w   ed_emit
.ed_ln0:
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
        jsr     render_queue_sprite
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
        jsr     render_queue_sprite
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
        jsr     render_queue_sprite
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
        jsr     render_queue_sprite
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
        jsr     render_queue_sprite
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
        jsr     render_queue_sprite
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
        cmpi.w  #EST_LIFT,d5
        bne.s   .a0w
        cmpi.w  #2,cur_mission
        bne.s   .a0_lf_d
        move.w  EN_TIMER(a0),d0
        cmpi.w  #4,d0
        blo.s   .a0_l0
        cmpi.w  #8,d0
        blo.s   .a0_l1
        move.w  #SPR_M3_ABOBO_CARRY0_R,d0
        moveq   #70,d4
        bra.w   ed_emit_drum
.a0_l1: move.w  #SPR_M3_ABOBO_LIFT1_R,d0
        moveq   #30,d4
        bra.w   ed_emit_drum
.a0_l0: move.w  #SPR_M3_ABOBO_LIFT0_R,d0
        moveq   #22,d4
        bra.w   ed_emit_stand_drum
.a0_lf_d:
        move.w  #SPR_ABOBO_SHOVE_R,d0
        moveq   #82,d4
        bra.w   ed_emit_drum
.a0w:   move.w  #SPR_ABOBO_IDLE_R,d0
        cmpi.w  #EST_WALK,d5
        beq.s   .a_wk
        cmpi.w  #EST_WALL_EXIT,d5
        bne.s   .a1
.a_wk:  cmpi.w  #WPN_BARREL,EN_WEAPON(a0)
        beq.s   .a_wk_h
        cmpi.w  #WPN_BOULDER,EN_WEAPON(a0)
        bne.s   .a_wk_n
.a_wk_h:
        cmpi.w  #2,cur_mission
        bne.s   .a_wk_h1
        move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #1,d0
        add.w   d0,d0
        addi.w  #SPR_M3_ABOBO_CARRY0_R,d0
        moveq   #82,d4
        bra.w   ed_emit_drum
.a_wk_h1:
        move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_ABOBO_WALK0_R,d0
        moveq   #82,d4
        bra.w   ed_emit_drum
.a_wk_n:
        move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_ABOBO_WALK0_R,d0
        bra.w   ed_emit
.a1:    cmpi.w  #EST_WINDUP,d5
        bne.s   .a2
        cmpi.w  #EATK_BARREL,EN_ATK_TYPE(a0)
        beq.s   .a1_hv
        cmpi.w  #EATK_BOULDER,EN_ATK_TYPE(a0)
        bne.s   .a1p
.a1_hv: move.w  #SPR_ABOBO_SHOVE_R,d0
        cmpi.w  #2,cur_mission
        bne.s   .a1_hq
        move.w  #SPR_M3_ABOBO_CARRY0_R,d0
.a1_hq: moveq   #82,d4
        bra.w   ed_emit_drum
.a1p:   move.w  #SPR_ABOBO_PUNCH0_R,d0
        bra.w   ed_emit
.a2:    cmpi.w  #EST_ATTACK,d5
        bne.s   .a3
        cmpi.w  #EATK_BOULDER,EN_ATK_TYPE(a0)
        bne.s   .a2_nb
        move.w  #SPR_M3_ABOBO_TOSS_R,d0
        bra.w   ed_emit
.a2_nb: move.w  #SPR_ABOBO_PUNCH1_R,d0
        cmpi.w  #EATK_SHOVE,EN_ATK_TYPE(a0)
        bne.s   .a2k
        move.w  #SPR_ABOBO_SHOVE_R,d0
        bra.w   ed_emit
.a2k:   cmpi.w  #EATK_KICK,EN_ATK_TYPE(a0)
        bne.w   ed_emit
        move.w  #SPR_ABOBO_KICK_R,d0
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
        bra.w   ed_emit

.ed_abobo_blk:
        cmpi.w  #EST_LIFT,d5
        bne.s   .ab0w
        move.w  EN_TIMER(a0),d0
        cmpi.w  #4,d0
        blo.s   .abl0
        cmpi.w  #8,d0
        blo.s   .abl1
        move.w  #SPR_ABOBO_BLK_CARRY0_R,d0
        moveq   #70,d4
        bra.w   ed_emit_drum
.abl1:  move.w  #SPR_ABOBO_BLK_LIFT1_R,d0
        moveq   #30,d4
        bra.w   ed_emit_drum
.abl0:  move.w  #SPR_ABOBO_BLK_LIFT0_R,d0
        moveq   #22,d4
        bra.w   ed_emit_stand_drum
.ab0w:  move.w  #SPR_ABOBO_BLK_WALK0_R,d0
        cmpi.w  #EST_WALK,d5
        beq.s   .ab_wk
        cmpi.w  #EST_WALL_EXIT,d5
        bne.s   .ab1
.ab_wk: cmpi.w  #WPN_BARREL,EN_WEAPON(a0)
        bne.s   .ab_nb
        move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #1,d0
        add.w   d0,d0
        addi.w  #SPR_ABOBO_BLK_CARRY0_R,d0
        moveq   #82,d4
        bra.w   ed_emit_drum
.ab_nb: move.w  EN_ANIM(a0),d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_ABOBO_BLK_WALK0_R,d0
        bra.w   ed_emit
.ab1:   cmpi.w  #EST_WINDUP,d5
        bne.s   .ab2
        cmpi.w  #EATK_BARREL,EN_ATK_TYPE(a0)
        bne.s   .ab1p
        move.w  #SPR_ABOBO_BLK_CARRY0_R,d0
        moveq   #82,d4
        bra.w   ed_emit_drum
.ab1p:  move.w  #SPR_ABOBO_BLK_PUNCH0_R,d0
        bra.w   ed_emit
.ab2:   cmpi.w  #EST_ATTACK,d5
        bne.s   .ab3
        cmpi.w  #EATK_BARREL,EN_ATK_TYPE(a0)
        bne.s   .ab2p
        move.w  #SPR_ABOBO_BLK_TOSS_R,d0
        bra.w   ed_emit
.ab2p:  move.w  #SPR_ABOBO_BLK_PUNCH1_R,d0
        cmpi.w  #EATK_SHOVE,EN_ATK_TYPE(a0)
        bne.s   .ab2k
        move.w  #SPR_ABOBO_BLK_SHOVE_R,d0
        bra.w   ed_emit
.ab2k:  cmpi.w  #EATK_KICK,EN_ATK_TYPE(a0)
        bne.w   ed_emit
        move.w  #SPR_ABOBO_BLK_KICK_R,d0
        bra.w   ed_emit
.ab3:   cmpi.w  #EST_HURT,d5
        beq.s   .ab_h
        cmpi.w  #EST_STUNNED,d5
        beq.s   .ab_h
        cmpi.w  #EST_HELD,d5
        bne.s   .ab4
.ab_h:  move.w  #SPR_ABOBO_BLK_HURT_R,d0
        bra.w   ed_emit
.ab4:   cmpi.w  #EST_KNOCKBACK,d5
        bne.s   .ab5
        move.w  #SPR_ABOBO_BLK_KNOCKBACK_R,d0
        bra.w   ed_emit
.ab5:   cmpi.w  #EST_LYING,d5
        bne.w   ed_emit
        move.w  #SPR_ABOBO_BLK_LYING_R,d0

; Emit enemy body (d0.w) + held weapon overlay if carrying Bat/Knife/Barrel while walking!
ed_emit_ewpn:
        add.w   EN_FACING(a0),d0
        cmpi.w  #ETYPE_ROPER,EN_TYPE(a0)
        bne.s   .eew_nr
        ori.w   #SPR_REMAP_WROPER,d0
.eew_nr:
        move.w  EN_X(a0),d1
        move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        jsr     render_queue_sprite
        move.w  EN_WEAPON(a0),d4
        cmpi.w  #WPN_BAT,d4
        bne.s   .ewp_k
        move.w  #SPR_BAT_HOLD_R,d0
        add.w   EN_FACING(a0),d0        ; +1 for SPR_BAT_HOLD_L when facing left!
        move.w  EN_X(a0),d1
        tst.w   EN_FACING(a0)
        bne.s   .ewp_bl
        addi.w  #11,d1
        bra.s   .ewp_by
.ewp_bl:
        subi.w  #11,d1
.ewp_by:
        move.w  EN_Y(a0),d2
        addq.w  #1,d2                   ; sort in front of enemy fist
        move.w  EN_Z(a0),d3
        addi.w  #31,d3                  ; +30 aligns fist gap dead-on enemy fist (-35) + 1 sort bias
        jsr     render_queue_sprite
        bra.w   ed_nxt
.ewp_k: cmpi.w  #WPN_KNIFE,d4
        bne.s   .ewp_r
        move.w  #SPR_KNIFE_FLY_R,d0
        add.w   EN_FACING(a0),d0
        move.w  EN_X(a0),d1
        tst.w   EN_FACING(a0)
        bne.s   .ewp_kl
        addi.w  #12,d1
        bra.s   .ewp_ky
.ewp_kl:
        subi.w  #12,d1
.ewp_ky:
        move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        addi.w  #28,d3
        jsr     render_queue_sprite
        bra.w   ed_nxt
.ewp_r: cmpi.w  #WPN_DYNAMITE,d4
        bne.s   .ewp_cr
        move.w  #SPR_M2_DYN_LIT0,d0
        move.w  EN_X(a0),d1
        tst.w   EN_FACING(a0)
        bne.s   .ewp_dl
        addi.w  #10,d1
        bra.s   .ewp_dy
.ewp_dl:
        subi.w  #10,d1
.ewp_dy:
        move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        addi.w  #28,d3
        jsr     render_queue_sprite
        bra.w   ed_nxt
.ewp_cr:
        cmpi.w  #WPN_CRATE,d4
        bne.s   .ewp_bd
        move.w  #SPR_M2_CRATE_CARRY,d0
        bra.s   .ewp_ov
.ewp_bd:
        cmpi.w  #WPN_BOULDER,d4
        bne.s   .ewp_b2
        move.w  #SPR_M3_BOULDER1,d0
        bra.s   .ewp_ov
.ewp_b2:
        cmpi.w  #WPN_BARREL,d4
        bne.w   ed_nxt
        move.w  #SPR_DRUM_ROLL0,d0
.ewp_ov:
        move.w  EN_X(a0),d1
        move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        addi.w  #68,d3
        jsr     render_queue_sprite
        bra.w   ed_nxt

; Emit enemy body (d0.w) + horizontal oil drum/crate/boulder overlay at EN_Z + d4.w
ed_emit_drum:
        add.w   EN_FACING(a0),d0
        cmpi.w  #ETYPE_ROPER,EN_TYPE(a0)
        bne.s   .eed_ng
        ori.w   #SPR_REMAP_WROPER,d0
        bra.s   .eed_nr
.eed_ng:
        cmpi.w  #ETYPE_ABOBO_GRN,EN_TYPE(a0)
        bne.s   .eed_nr
        ori.w   #SPR_REMAP_GABOBO,d0
.eed_nr:
        move.w  EN_X(a0),d1
        move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        jsr     render_queue_sprite
        move.w  #SPR_DRUM_ROLL0,d0
        cmpi.w  #WPN_CRATE,EN_WEAPON(a0)
        bne.s   .eed_b
        move.w  #SPR_M2_CRATE_CARRY,d0
        bra.s   .eed_d
.eed_b: cmpi.w  #WPN_BOULDER,EN_WEAPON(a0)
        bne.s   .eed_d
        move.w  #SPR_M3_BOULDER1,d0
.eed_d: move.w  EN_X(a0),d1
        move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        add.w   d4,d3
        jsr     render_queue_sprite
        bra.w   ed_nxt

; Emit enemy body (d0.w) + standing red oil drum/crate/boulder overlay in front of hands (EN_X +/- d4.w)
ed_emit_stand_drum:
        add.w   EN_FACING(a0),d0
        cmpi.w  #ETYPE_ROPER,EN_TYPE(a0)
        bne.s   .ees_ng
        ori.w   #SPR_REMAP_WROPER,d0
        bra.s   .ees_nr
.ees_ng:
        cmpi.w  #ETYPE_ABOBO_GRN,EN_TYPE(a0)
        bne.s   .ees_nr
        ori.w   #SPR_REMAP_GABOBO,d0
.ees_nr:
        move.w  EN_X(a0),d1
        move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        jsr     render_queue_sprite
        move.w  #SPR_DRUM_STAND,d0
        cmpi.w  #WPN_CRATE,EN_WEAPON(a0)
        bne.s   .ees_b
        move.w  #SPR_M2_CRATE_STAND,d0
        bra.s   .ees_d
.ees_b: cmpi.w  #WPN_BOULDER,EN_WEAPON(a0)
        bne.s   .ees_d
        move.w  #SPR_M3_BOULDER0,d0
.ees_d: move.w  EN_X(a0),d1
        tst.w   EN_FACING(a0)
        bne.s   .ees_l
        add.w   d4,d1
        bra.s   .ees_q
.ees_l: sub.w   d4,d1
.ees_q: move.w  EN_Y(a0),d2
        subq.w  #1,d2
        move.w  EN_Z(a0),d3
        subq.w  #1,d3
        jsr     render_queue_sprite
        bra.w   ed_nxt

ed_emit:
        add.w   EN_FACING(a0),d0
ed_emit_nf:
        cmpi.w  #ETYPE_ROPER,EN_TYPE(a0)
        bne.s   .eem_ng
        ori.w   #SPR_REMAP_WROPER,d0
        bra.s   .eem_nr
.eem_ng:
        cmpi.w  #ETYPE_ABOBO_GRN,EN_TYPE(a0)
        bne.s   .eem_nr
        ori.w   #SPR_REMAP_GABOBO,d0
.eem_nr:
        move.w  EN_X(a0),d1
        move.w  EN_Y(a0),d2
        move.w  EN_Z(a0),d3
        jsr     render_queue_sprite
ed_nxt:
        lea     EN_SIZE(a0),a0
        dbra    d6,ed_lp
        movem.l (a7)+,d4-d6/a0
        rts
