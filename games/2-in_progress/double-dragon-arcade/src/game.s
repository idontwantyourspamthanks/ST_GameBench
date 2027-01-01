; ============================================================================
; Double Dragon Arcade (Native 68k Atari STE) — Main Game Loop (50 fps)
; ============================================================================

game_start_intro:
        tst.w   cur_mission
        beq.s   .gsi_m1
        moveq   #0,d0
        jsr     mission_load            ; reload Mission 1 bank & palette on restart!
.gsi_m1:
        move.w  #MODE_INTRO,game_mode
        clr.w   split_active            ; keep split off until BOTH buffers & HUD are ready!
        clr.w   cam_x
        move.w  #CAM_Y_MAX,cam_y        ; show full Screen 1 garage & street during intro!
        clr.w   cam_lock_x
        clr.w   wave_idx
        clr.w   wave_active
        clr.w   w4_boss_pending
        move.w  #99,mission_time
        move.w  #50,time_tick
        clr.w   hitstop_frames
        clr.w   game_paused
        clr.w   sprq_cnt
        clr.w   door_anim_timer
        clr.w   wall_anim_timer
        clr.w   intro_timer
        clr.w   banner_type
        clr.w   banner_timer
        clr.w   end_timer
        clr.w   clear_tally_done
        jsr     render_close_door       ; restore closed door if restarting after Wave 2
        jsr     render_repair_wall      ; restore intact Screen 4 brick wall if restarting after Wave 3
        jsr     render_close_garage     ; close corrugated steel garage shutter for opening cutscene!
        bsr.w   enemies_clear_all
        bsr.w   weapons_clear_all
        ; Spawn ground Baseball Bat near WANTED wall (M1 pickup!)
        moveq   #WPN_BAT,d0
        move.w  #340,d1
        move.w  #216,d2
        moveq   #6,d3
        bsr.w   weapon_spawn
        ; Spawn 2 interactive courtyard Oil Drums in Screen 8!
        moveq   #WPN_BARREL,d0
        move.w  #1044,d1
        move.w  #204,d2
        moveq   #2,d3
        bsr.w   weapon_spawn
        moveq   #WPN_BARREL,d0
        move.w  #1168,d1
        move.w  #186,d2
        moveq   #2,d3
        bsr.w   weapon_spawn
        bsr.w   player_reset_all
        move.w  #64,p1_x
        move.w  #178,p1_y
        jsr     render_init_map
        move.w  #1280,play_w_px         ; M1 gameplay width excludes M2 transition screen 21!
        move.w  #56,play_cam_y_max
        move.w  #1258,walk_max_x
        jsr     hud_refresh
        bsr.w   intro_queue_sprites
        jsr     render_flush_sprites
        jsr     render_draw_hud_overlay
        bsr.w   update_debug_block
        move.w  #1,split_active
        jsr     ste_request_flip
        move.w  #1,sim_ticks
        tst.w   audio_ok
        beq.s   .gsi_ret
        tst.w   cur_song_id             ; keep Main Theme (Song 0) flowing from Title -> Intro!
        beq.s   .gsi_ret
        moveq   #0,d0
        bsr.w   audio_play_song
.gsi_ret:
        rts

; Transition cleanly from Opening Cutscene (or skip) into playable Mission 1!
game_enter_mission1_play:
        jsr     render_open_garage_all
        move.w  #MODE_PLAY,game_mode
        move.w  #88,p1_x
        move.w  #216,p1_y
        clr.w   p1_z
        clr.w   p1_facing
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        clr.w   p1_anim
        tst.w   p2_active
        beq.s   .gmp_n2
        move.w  #116,p2_x
        move.w  #224,p2_y
        clr.w   p2_z
        clr.w   p2_facing
        move.w  #PST_IDLE,p2_state
        clr.w   p2_timer
        clr.w   p2_anim
.gmp_n2:
        clr.w   spark_timer
        move.w  #BANNER_MISSION1,banner_type
        move.w  #75,banner_timer        ; 1.5s "MISSION 1 / GET READY!" banner
        move.b  #$ff,hud_dirty_flag
        tst.w   audio_ok
        beq.s   .gmp_ret
        moveq   #1,d0                   ; Song 1 = cmd $09 (Mission 1 - City Slums!)
        bsr.w   audio_play_song
.gmp_ret:
        rts

; Stream & enter Mission 2: Industrial Factory (frees Mission 1 bank via Mfree!)
game_start_mission2:
        move.w  #3,split_active         ; freeze previous front buffer & palette during disk stream!
        jsr     ste_wait_vbl
        moveq   #1,d0
        jsr     mission_load
        clr.w   cam_x
        move.w  #344,cam_y              ; frame bottom green-fence street cleanly (544 - 200 = 344)!
        clr.w   cam_lock_x
        clr.w   wave_idx
        clr.w   wave_active
        clr.w   w4_boss_pending
        move.w  #99,mission_time
        move.w  #50,time_tick
        clr.w   hitstop_frames
        clr.w   game_paused
        clr.w   sprq_cnt
        clr.w   door_anim_timer
        clr.w   wall_anim_timer
        clr.w   door_opened
        clr.w   wall_broken
        clr.w   garage_closed_rows
        clr.w   spark_timer
        clr.w   end_timer
        clr.w   clear_tally_done
        move.w  #368,m2_lift_y          ; bottom-center elevator parked flush with deck lip (Y=336)!
        clr.w   m2_lift_dir
        bsr.w   enemies_clear_all
        bsr.w   weapons_clear_all
        ; Spawn Mission 2 Factory ground props & dynamite!
        moveq   #WPN_CRATE,d0
        move.w  #248,d1
        move.w  #434,d2
        moveq   #2,d3
        bsr.w   weapon_spawn
        moveq   #WPN_DYNAMITE,d0
        move.w  #576,d1
        move.w  #326,d2
        moveq   #55,d3
        bsr.w   weapon_spawn
        moveq   #WPN_CRATE,d0
        move.w  #824,d1
        move.w  #332,d2
        moveq   #2,d3
        bsr.w   weapon_spawn
        ; Preserve scores, lives, credits & active flags across missions!
        tst.w   p1_active
        beq.s   .gm2_p2
        move.w  #100,p1_hp
        move.w  #64,p1_x
        move.w  #508,p1_y
        clr.w   p1_z
        clr.w   p1_vx
        clr.w   p1_vz
        clr.w   p1_facing
        clr.w   p1_on_ledge
        clr.w   p1_elev
        move.w  p1_y(pc),p1_prev_y
        clr.w   p1_weapon
        clr.w   p1_weapon_uses
        move.w  #-1,p1_grab_slot
        move.w  #-1,p1_pick_slot
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        clr.w   p1_anim
        clr.w   p1_invuln
.gm2_p2:
        tst.w   p2_active
        beq.s   .gm2_init
        move.w  #100,p2_hp
        move.w  #96,p2_x
        move.w  #518,p2_y
        clr.w   p2_z
        clr.w   p2_vx
        clr.w   p2_vz
        clr.w   p2_facing
        clr.w   p2_on_ledge
        clr.w   p2_elev
        move.w  p2_y(pc),p2_prev_y
        clr.w   p2_weapon
        clr.w   p2_weapon_uses
        move.w  #-1,p2_grab_slot
        move.w  #-1,p2_pick_slot
        move.w  #PST_IDLE,p2_state
        clr.w   p2_timer
        clr.w   p2_anim
        clr.w   p2_invuln
.gm2_init:
        move.w  #MODE_PLAY,game_mode
        move.w  #BANNER_MISSION2,banner_type
        move.w  #75,banner_timer
        jsr     render_init_map
        move.w  #1024,play_w_px         ; M2 gameplay limits exclude M3 elevator seam tiles!
        move.w  #344,play_cam_y_max
        move.w  #1002,walk_max_x
        jsr     hud_refresh
        bsr.w   weapons_draw
        bsr.w   player_draw_all
        jsr     render_flush_sprites
        jsr     render_draw_banner
        jsr     render_draw_hud_overlay
        bsr.w   update_debug_block
        jsr     ste_request_flip        ; vbl_handler promotes split_active 3->1 atomically on flip!
        move.w  #1,sim_ticks
        tst.w   audio_ok
        beq.s   .gm2_ret
        moveq   #4,d0                   ; Song 4 = cmd $07 (Mission 2 - Industrial Factory!)
        bsr.w   audio_play_song
.gm2_ret:
        rts

; Stream & enter Mission 3: Woods, Bridge & Cave (frees Mission 2 bank via Mfree!)
game_start_mission3:
        move.w  #3,split_active         ; freeze previous front buffer & palette during disk stream!
        jsr     ste_wait_vbl
        moveq   #2,d0
        jsr     mission_load
        clr.w   cam_x
        move.w  #96,cam_y               ; frame pine canopy + dirt woods trail cleanly!
        clr.w   cam_lock_x
        clr.w   wave_idx
        clr.w   wave_active
        clr.w   w4_boss_pending
        move.w  #99,mission_time
        move.w  #50,time_tick
        clr.w   hitstop_frames
        clr.w   game_paused
        clr.w   sprq_cnt
        clr.w   door_anim_timer
        clr.w   wall_anim_timer
        clr.w   door_opened
        clr.w   wall_broken
        clr.w   garage_closed_rows
        clr.w   spark_timer
        clr.w   end_timer
        clr.w   clear_tally_done
        bsr.w   enemies_clear_all
        bsr.w   weapons_clear_all
        ; Spawn Mission 3 Woods/Bridge/Cave rock boulders & props!
        moveq   #WPN_BOULDER,d0
        move.w  #520,d1
        move.w  #232,d2
        moveq   #2,d3
        bsr.w   weapon_spawn
        moveq   #WPN_BOULDER,d0
        move.w  #1460,d1
        move.w  #234,d2
        moveq   #2,d3
        bsr.w   weapon_spawn
        moveq   #WPN_BOULDER,d0
        move.w  #2240,d1
        move.w  #320,d2
        moveq   #2,d3
        bsr.w   weapon_spawn
        ; Preserve scores, lives, credits & active flags across missions!
        tst.w   p1_active
        beq.s   .gm3_p2
        move.w  #100,p1_hp
        move.w  #80,p1_x
        move.w  #228,p1_y
        clr.w   p1_z
        clr.w   p1_vx
        clr.w   p1_vz
        clr.w   p1_facing
        clr.w   p1_on_ledge
        clr.w   p1_elev
        move.w  p1_y(pc),p1_prev_y
        clr.w   p1_weapon
        clr.w   p1_weapon_uses
        move.w  #-1,p1_grab_slot
        move.w  #-1,p1_pick_slot
        move.w  #PST_IDLE,p1_state
        clr.w   p1_timer
        clr.w   p1_anim
        clr.w   p1_invuln
.gm3_p2:
        tst.w   p2_active
        beq.s   .gm3_init
        move.w  #100,p2_hp
        move.w  #112,p2_x
        move.w  #238,p2_y
        clr.w   p2_z
        clr.w   p2_vx
        clr.w   p2_vz
        clr.w   p2_facing
        clr.w   p2_on_ledge
        clr.w   p2_elev
        move.w  p2_y(pc),p2_prev_y
        clr.w   p2_weapon
        clr.w   p2_weapon_uses
        move.w  #-1,p2_grab_slot
        move.w  #-1,p2_pick_slot
        move.w  #PST_IDLE,p2_state
        clr.w   p2_timer
        clr.w   p2_anim
        clr.w   p2_invuln
.gm3_init:
        move.w  #MODE_PLAY,game_mode
        move.w  #BANNER_MISSION3,banner_type
        move.w  #75,banner_timer
        jsr     render_init_map
        move.w  #3072,play_w_px
        move.w  #168,play_cam_y_max
        move.w  #3050,walk_max_x
        jsr     hud_refresh
        bsr.w   weapons_draw
        bsr.w   player_draw_all
        jsr     render_flush_sprites
        jsr     render_draw_banner
        jsr     render_draw_hud_overlay
        bsr.w   update_debug_block
        jsr     ste_request_flip        ; vbl_handler promotes split_active 3->1 atomically on flip!
        move.w  #1,sim_ticks
        tst.w   audio_ok
        beq.s   .gm3_ret
        moveq   #5,d0                   ; Song 5 = cmd $0a (Mission 3 - Woods & Cave!)
        bsr.w   audio_play_song
.gm3_ret:
        rts

; Queue opening garage/Marian kidnapping cutscene sprites (50 Hz choreographed!)
intro_queue_sprites:
        movem.l d0-d4,-(a7)
        move.w  intro_timer(pc),d4
        cmpi.w  #105,d4
        bge.w   .iq_p4

        ; --- Phases 1-3 (t = 0..104): Marian punched, kneels, hoisted by Williams! ---
        cmpi.w  #56,d4
        bge.s   .iq_m_hit
        move.w  #SPR_MARIAN_STAND,d0
        move.w  #140,d1
        move.w  #214,d2
        moveq   #0,d3
        jsr     render_queue_sprite
        bra.s   .iq_w1
.iq_m_hit:
        cmpi.w  #71,d4
        bge.s   .iq_m_kn
        move.w  #SPR_MARIAN_HIT,d0
        move.w  #140,d1
        move.w  #214,d2
        moveq   #0,d3
        jsr     render_queue_sprite
        bra.s   .iq_w1
.iq_m_kn:
        cmpi.w  #86,d4
        bge.w   .iq_w_hoist
        move.w  #SPR_MARIAN_KNEEL,d0
        move.w  #140,d1
        move.w  #214,d2
        moveq   #0,d3
        jsr     render_queue_sprite
.iq_w1:
        ; Williams approaches left from x=250 to 164, punches Marian, then idles
        cmpi.w  #56,d4
        bge.s   .iq_wp
        move.w  d4,d0
        mulu.w  #3,d0
        lsr.w   #1,d0
        move.w  #250,d1
        sub.w   d0,d1
        cmpi.w  #164,d1
        bge.s   .iq_ww
        move.w  #164,d1
.iq_ww: move.w  d4,d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_WILL_WALK0_R+1,d0  ; _L variant!
        move.w  #214,d2
        moveq   #0,d3
        jsr     render_queue_sprite
        bra.s   .iq_r1
.iq_wp: cmpi.w  #71,d4
        bge.s   .iq_wi
        move.w  #SPR_WILL_PUNCH1_L,d0
        move.w  #164,d1
        move.w  #214,d2
        moveq   #0,d3
        jsr     render_queue_sprite
        bra.s   .iq_r1
.iq_wi: move.w  #SPR_WILL_IDLE_L,d0
        move.w  #160,d1
        move.w  #214,d2
        moveq   #0,d3
        jsr     render_queue_sprite
        bra.s   .iq_r1
.iq_w_hoist:
        move.w  #SPR_MARIAN_HOIST,d0
        move.w  #148,d1
        move.w  #214,d2
        moveq   #0,d3
        jsr     render_queue_sprite
.iq_r1:
        ; Roper walks left from x=286 to 212 and watches kidnapping
        cmpi.w  #56,d4
        bge.s   .iq_ri
        move.w  d4,d0
        lsl.w   #2,d0
        divu.w  #3,d0
        move.w  #286,d1
        sub.w   d0,d1
        cmpi.w  #212,d1
        bge.s   .iq_rw
        move.w  #212,d1
.iq_rw: move.w  d4,d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_ROPER_WALK0_R+1,d0 ; _L variant!
        ori.w   #SPR_REMAP_WROPER,d0
        move.w  #226,d2
        moveq   #0,d3
        jsr     render_queue_sprite
        bra.w   .iq_spk
.iq_ri: move.w  #SPR_ROPER_IDLE_L,d0
        ori.w   #SPR_REMAP_WROPER,d0
        move.w  #212,d1
        move.w  #226,d2
        moveq   #0,d3
        jsr     render_queue_sprite
        bra.w   .iq_spk

.iq_p4: cmpi.w  #196,d4
        bge.s   .iq_p6
        ; --- Phase 4 (t = 105..195): Williams carries Marian right, Roper escorts! ---
        move.w  d4,d1
        subi.w  #105,d1
        add.w   d1,d1
        addi.w  #148,d1
        cmpi.w  #336,d1
        bge.s   .iq_r4
        move.w  d4,d0
        lsr.w   #3,d0
        andi.w  #3,d0
        addi.w  #SPR_MARIAN_CARRY0,d0
        move.w  #214,d2
        moveq   #0,d3
        jsr     render_queue_sprite
.iq_r4: move.w  d4,d1
        subi.w  #105,d1
        add.w   d1,d1
        addi.w  #212,d1
        cmpi.w  #336,d1
        bge.s   .iq_spk
        move.w  d4,d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_ROPER_WALK0_R,d0
        ori.w   #SPR_REMAP_WROPER,d0
        move.w  #226,d2
        moveq   #0,d3
        jsr     render_queue_sprite
        bra.s   .iq_spk

.iq_p6: cmpi.w  #226,d4
        blt.s   .iq_spk
        ; --- Phase 6 (t = 226..255): Billy walks straight south out of open garage! ---
        move.w  d4,d2
        subi.w  #226,d2
        mulu.w  #5,d2
        lsr.w   #2,d2
        addi.w  #178,d2
        cmpi.w  #216,d2
        ble.s   .iq_bw
        move.w  #216,d2
.iq_bw: move.w  d4,d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_BILLY_WALK0_R,d0
        moveq   #64,d1
        moveq   #0,d3
        jsr     render_queue_sprite
        tst.w   p2_active
        beq.s   .iq_spk
        move.w  d4,d0
        lsr.w   #3,d0
        andi.w  #3,d0
        add.w   d0,d0
        addi.w  #SPR_BILLY_WALK0_R,d0
        ori.w   #SPR_REMAP_JIMMY,d0
        moveq   #92,d1
        moveq   #0,d3
        jsr     render_queue_sprite

.iq_spk:
        tst.w   spark_timer
        beq.s   .iq_ret
        move.w  #SPR_HIT_SPARK,d0
        move.w  spark_x(pc),d1
        move.w  spark_y(pc),d2
        moveq   #0,d3
        jsr     render_queue_sprite
.iq_ret:
        movem.l (a7)+,d0-d4
        rts

game_run_loop:
.main_lp:
        jsr     input_update
        addq.l  #1,dbg_frame_cnt

        ; Esc quits cleanly to GEM desktop
        btst    #BTN_QUIT,p1_btn_edge
        bne.w   .exit_game

        move.w  game_mode(pc),d0
        cmpi.w  #MODE_TITLE,d0
        beq.w   .mode_title
        cmpi.w  #MODE_INTRO,d0
        beq.w   .mode_intro
        cmpi.w  #MODE_PLAY,d0
        beq.w   .mode_play

        ; --- MODE_CLEAR (2) / MODE_GAMEOVER (3): live render + bonus tally + restart / auto-title! ---
        move.w  game_mode(pc),d0
.end_sim:
        addq.w  #1,end_timer
        cmpi.w  #MODE_CLEAR,d0
        bne.w   .es_go
        bsr.w   clear_autowalk_all
        tst.w   clear_tally_done
        bne.w   .es_ctd
        ; Live arcade time-bonus tally: every 2 ticks decrement TIME, +50 score to active brother(s)!
        tst.w   mission_time
        ble.s   .es_fin_b
        btst    #0,end_timer+1
        bne.w   .es_nxt
        subq.w  #1,mission_time
        tst.w   p1_active
        beq.s   .es_t2
        addi.l  #50,p1_score
.es_t2: tst.w   p2_active
        beq.s   .es_td
        addi.l  #50,p2_score
.es_td: move.b  #$ff,hud_dirty_flag
        move.w  end_timer(pc),d1
        andi.w  #3,d1
        bne.w   .es_nxt
        moveq   #SFX_PICKUP,d0
        bsr.w   audio_play_sfx_idx
        bra.w   .es_nxt
.es_fin_b:
        ; Authentic arcade mission clear bonus (21j-4.23 $62a6-$62ba: 3000 / 5000 / 8000!)
        move.l  #3000,d1
        cmpi.w  #1,cur_mission
        beq.s   .es_fb2
        cmpi.w  #2,cur_mission
        bne.s   .es_fbgo
        move.l  #8000,d1
        bra.s   .es_fbgo
.es_fb2:
        move.l  #5000,d1
.es_fbgo:
        tst.w   p1_active
        beq.s   .es_b2
        add.l   d1,p1_score
.es_b2: tst.w   p2_active
        beq.s   .es_bd
        add.l   d1,p2_score
.es_bd: move.w  #1,clear_tally_done
        clr.w   end_timer               ; fresh grace delay before restart/auto-title
        move.b  #$ff,hud_dirty_flag
        moveq   #SFX_HIT_HEAVY,d0
        bsr.w   audio_play_sfx_idx
        bra.w   .es_nxt
.es_ctd:
        cmpi.w  #30,end_timer
        blo.w   .es_nxt
        move.b  p1_btn_edge(pc),d1
        or.b    p2_btn_edge(pc),d1
        btst    #BTN_START,d1
        bne.w   .clear_next
        btst    #BTN_PUNCH,d1
        bne.w   .clear_next
        cmpi.w  #0,cur_mission
        beq.s   .cl_m2t
        cmpi.w  #1,cur_mission
        beq.s   .cl_m3t
        cmpi.w  #350,end_timer
        bge.w   .back_to_title
        bra.w   .es_nxt
.cl_m2t:
        cmpi.w  #1216,cam_x             ; wait for seamless horizontal scroll onto M2 green fence!
        bge.w   .go_mission2
        cmpi.w  #180,end_timer
        bge.w   .go_mission2
        bra.w   .es_nxt
.cl_m3t:
        cmpi.w  #240,end_timer          ; safety timeout after clear tally
        bge.w   .go_mission3
        cmpi.w  #608,m2_lift_y          ; wait for bottom-center elevator descent to M3 woods floor!
        blt.w   .es_nxt
        tst.w   p1_active
        beq.s   .cl_m3p2
        cmpi.w  #896,p1_x
        bge.w   .go_mission3
        bra.w   .es_nxt
.cl_m3p2:
        tst.w   p2_active
        beq.w   .go_mission3
        cmpi.w  #912,p2_x
        bge.w   .go_mission3
        bra.w   .es_nxt
.clear_next:
        cmpi.w  #0,cur_mission
        beq.s   .go_mission2
        cmpi.w  #1,cur_mission
        beq.s   .go_mission3
        bra.w   .restart
.go_mission2:
        bsr.w   game_start_mission2
        bra.w   .main_lp
.go_mission3:
        bsr.w   game_start_mission3
        bra.w   .main_lp
.es_go:
        cmpi.w  #25,end_timer
        blo.w   .es_nxt
        move.b  p1_btn_edge(pc),d1
        or.b    p2_btn_edge(pc),d1
        btst    #BTN_START,d1
        bne.w   .restart
        btst    #BTN_PUNCH,d1
        bne.w   .restart
        cmpi.w  #300,end_timer
        bge.w   .back_to_title
.es_nxt:
        clr.b   p1_btn_edge
        clr.b   p2_btn_edge
        subq.w  #1,sim_ticks
        bgt.w   .end_sim

        jsr     render_restore_dirty
        jsr     hud_refresh
        cmpi.w  #1,cur_mission
        bne.s   .es_nlf
        move.w  #SPR_M2_LIFT,d0
        move.w  #836,d1                 ; bottom-center elevator rail (X=828..846, center 837)
        move.w  m2_lift_y(pc),d2
        subi.w  #12,d2                  ; sort strictly behind actors standing at m2_lift_y - 8!
        moveq   #-12,d3                 ; draw_y = (m2_lift_y - 12) - (-12) = m2_lift_y
        jsr     render_queue_sprite
.es_nlf:
        bsr.w   weapons_draw
        bsr.w   player_draw_all
        bsr.w   enemies_draw
        jsr     render_sync_hud_before
        move.w  cam_x(pc),d2
        move.w  cam_y(pc),d3
        jsr     render_update_scroll
        jsr     render_flush_sprites
        jsr     render_draw_banner
        jsr     render_draw_hud_overlay
        bsr.w   update_debug_block
        jsr     ste_request_flip
        bra.w   .main_lp

.restart:
        bsr.w   game_start_intro
        bra.w   .main_lp

.back_to_title:
        move.w  #MODE_TITLE,game_mode
        clr.w   split_active
        clr.w   banner_type
        tst.w   audio_ok
        beq.s   .bt_wt
        moveq   #0,d0
        bsr.w   audio_play_song
.bt_wt: bsr.w   update_debug_block
        jsr     ste_wait_vbl
        bra.w   .main_lp

.mode_title:
        clr.w   split_active
        move.b  p1_btn_edge(pc),d1
        btst    #BTN_START,d1
        bne.s   .go_play
        btst    #BTN_PUNCH,d1
        bne.s   .go_play
        move.b  p2_btn_edge(pc),d1
        btst    #BTN_START,d1
        bne.s   .go_play2p
        btst    #BTN_PUNCH,d1
        bne.s   .go_play2p
        jsr     ste_wait_vbl
        bra.w   .main_lp
.go_play:
        bsr.w   game_start_intro
        jsr     ste_wait_vbl
        bra.w   .main_lp
.go_play2p:
        bsr.w   game_start_intro
        tst.w   credits
        beq.s   .gp2_w
        subq.w  #1,credits
        bsr.w   player_join_p2
.gp2_w: jsr     ste_wait_vbl
        bra.w   .main_lp

.mode_intro:
        ; Allow P2 Start ('2' / JagB) during intro to drop Jimmy into the garage exit!
        tst.w   p2_active
        bne.s   .in_skip_chk
        btst    #BTN_START,p2_btn_edge
        beq.s   .in_skip_chk
        tst.w   credits
        beq.s   .in_skip_chk
        subq.w  #1,credits
        bsr.w   player_join_p2
        moveq   #SFX_PICKUP,d0
        bsr.w   audio_play_sfx_idx
.in_skip_chk:
        ; Allow skipping intro cleanly after 8 ticks via Space / Fire!
        cmpi.w  #8,intro_timer
        blo.s   .in_sim
        move.b  p1_btn_edge(pc),d1
        btst    #BTN_START,d1
        bne.s   .in_skip
        btst    #BTN_PUNCH,d1
        beq.s   .in_sim
.in_skip:
        clr.b   p1_btn_edge
        clr.b   p2_btn_edge
        bsr.w   game_enter_mission1_play
        bra.w   .do_render
.in_sim:
        addq.w  #1,intro_timer
        tst.w   spark_timer
        beq.s   .in_ev
        subq.w  #1,spark_timer
.in_ev: move.w  intro_timer(pc),d0
        cmpi.w  #56,d0
        bne.s   .in_e62
        move.w  #146,spark_x
        move.w  #186,spark_y
        move.w  #10,spark_timer
        moveq   #SFX_HIT_HEAVY,d0
        bsr.w   audio_play_sfx_idx
        bra.s   .in_nxt
.in_e62:
        cmpi.w  #62,d0
        bne.s   .in_e86
        moveq   #SFX_DEATH_F,d0
        bsr.w   audio_play_sfx_idx
        bra.s   .in_nxt
.in_e86:
        cmpi.w  #86,d0
        bne.s   .in_e194
        moveq   #SFX_PICKUP,d0
        bsr.w   audio_play_sfx_idx
        bra.s   .in_nxt
.in_e194:
        cmpi.w  #194,d0
        bne.s   .in_e201
        moveq   #SFX_WALL_BREAK,d0
        bsr.w   audio_play_sfx_idx
        jsr     render_open_garage_step
        bra.s   .in_nxt
.in_e201:
        cmpi.w  #201,d0
        beq.s   .in_open
        cmpi.w  #208,d0
        beq.s   .in_open
        cmpi.w  #215,d0
        beq.s   .in_open
        cmpi.w  #222,d0
        bne.s   .in_end
.in_open:
        jsr     render_open_garage_step
        bra.s   .in_nxt
.in_end:
        cmpi.w  #256,d0
        blo.s   .in_nxt
        clr.b   p1_btn_edge
        clr.b   p2_btn_edge
        bsr.w   game_enter_mission1_play
        bra.w   .do_render
.in_nxt:
        clr.b   p1_btn_edge
        clr.b   p2_btn_edge
        subq.w  #1,sim_ticks
        bgt.w   .in_sim

        ; Render opening cutscene frame at 50 Hz
        jsr     render_restore_dirty
        jsr     hud_refresh
        bsr.w   intro_queue_sprites
        jsr     render_sync_hud_before
        moveq   #0,d2
        move.w  #CAM_Y_MAX,d3
        jsr     render_update_scroll
        jsr     render_flush_sprites
        jsr     render_draw_hud_overlay
        bsr.w   update_debug_block
        jsr     ste_request_flip
        bra.w   .main_lp

.mode_play:
        ; Pause toggle (either P1 or P2 Pause button!)
        move.b  p1_btn_edge(pc),d0
        or.b    p2_btn_edge(pc),d0
        btst    #BTN_PAUSE,d0
        beq.s   .np
        eori.w  #1,game_paused
.np:    tst.w   game_paused
        beq.s   .not_paused
        jsr     ste_wait_vbl
        bra.w   .main_lp
.not_paused:
        ; Live mid-game 2P drop-in ('2' / JagB Option / Joy0 Fire) & 1P rejoin!
        tst.w   p2_active
        bne.s   .chk_p1_join
        move.b  p2_btn_edge(pc),d0
        btst    #BTN_START,d0
        bne.s   .do_p2_join
        btst    #BTN_PUNCH,d0
        beq.s   .chk_p1_join
.do_p2_join:
        tst.w   credits
        beq.s   .chk_p1_join
        subq.w  #1,credits
        bsr.w   player_join_p2
        moveq   #SFX_PICKUP,d0
        bsr.w   audio_play_sfx_idx
.chk_p1_join:
        tst.w   p1_active
        bne.s   .sim_lp
        move.b  p1_btn_edge(pc),d0
        btst    #BTN_START,d0
        bne.s   .do_p1_join
        btst    #BTN_PUNCH,d0
        beq.s   .sim_lp
.do_p1_join:
        tst.w   credits
        beq.s   .sim_lp
        subq.w  #1,credits
        bsr.w   player_join_p1
        moveq   #SFX_PICKUP,d0
        bsr.w   audio_play_sfx_idx
        ; Fixed-timestep 50 Hz VBL simulation loop (runs 1..3 ticks to match elapsed VBLs!)
        ; Guarantees 100% constant walk speed, enemy speed, jump arc, and timer regardless of render FPS!
.sim_lp:
        ; Brief hitstop freeze for juicy arcade impact!
        tst.w   hitstop_frames
        beq.s   .no_hs
        subq.w  #1,hitstop_frames
        bra.w   .sim_nxt
.no_hs:
        ; Mission timer tick (1s = 50 VBLs)
        tst.w   banner_timer
        beq.s   .bt_ok
        subq.w  #1,banner_timer
        bne.s   .bt_ok
        clr.w   banner_type
.bt_ok: subq.w  #1,time_tick
        bgt.s   .t_ok
        move.w  #50,time_tick
        tst.w   mission_time
        beq.s   .t_ok
        subq.w  #1,mission_time
        bset.b  #0,hud_dirty_flag       ; timer tick only dirties Top HUD!
.t_ok:
        bsr.w   player_update_all
        bsr.w   wave_update
        bsr.w   enemies_update
        bsr.w   weapons_update

        ; Advance Screen 4 double-door sequence at locked 50 Hz: CLOSED -> HALF -> OPEN -> HALF -> CLOSED!
        tst.w   door_anim_timer
        beq.s   .no_dat
        addq.w  #1,door_anim_timer
        cmpi.w  #67,door_anim_timer
        blo.s   .no_dat
        clr.w   door_anim_timer
        jsr     render_close_door
.no_dat:

        ; Advance Wave 3 Abobo wall-break sequence at locked 50 Hz (c30 f0..f3 + tile patch @ frame 16!)
        tst.w   wall_anim_timer
        beq.s   .no_wat
        addq.w  #1,wall_anim_timer
        cmpi.w  #16,wall_anim_timer
        bne.s   .wat_end
        jsr     render_break_wall
.wat_end:
        cmpi.w  #32,wall_anim_timer
        blo.s   .no_wat
        clr.w   wall_anim_timer
.no_wat:

        ; Smooth vertical camera tracking on ground player Y (never bounces on jump!)
        ; Mission 2 tracks smoothly across full 0..344 vertical factory range!
        tst.w   cur_mission
        beq.s   .vy_m1_cam
        tst.w   p1_active
        beq.s   .vy2_p2
        move.w  p1_y(pc),d0
        tst.w   p2_active
        beq.s   .vy2_t
        add.w   p2_y(pc),d0
        lsr.w   #1,d0
        bra.s   .vy2_t
.vy2_p2:
        move.w  p2_y(pc),d0
.vy2_t: subi.w  #124,d0
        bpl.s   .vy2_p
        moveq   #0,d0
.vy2_p: cmp.w   play_cam_y_max(pc),d0
        ble.w   .vy_le
        move.w  play_cam_y_max(pc),d0
        bra.w   .vy_le
.vy_m1_cam:
        ; 2P: if either brother is on roof/climbing, frame the higher one; else average both Ys.
        tst.w   p1_active
        beq.s   .vy_p2o
        tst.w   p2_active
        beq.s   .vy_p1o
        ; Both active
        tst.w   p1_on_ledge
        bne.s   .vy_b_rf
        cmpi.w  #PST_CLIMB,p1_state
        beq.s   .vy_b_rf
        tst.w   p2_on_ledge
        bne.s   .vy_p2r
        cmpi.w  #PST_CLIMB,p2_state
        beq.s   .vy_p2r
        move.w  p1_y(pc),d0
        add.w   p2_y(pc),d0
        lsr.w   #1,d0
        bra.s   .vy_st_cam
.vy_b_rf:
        move.w  p1_y(pc),d0
        tst.w   p2_on_ledge
        bne.s   .vy_b_min
        cmpi.w  #PST_CLIMB,p2_state
        bne.s   .vy_roof
.vy_b_min:
        cmp.w   p2_y(pc),d0
        ble.s   .vy_roof
        move.w  p2_y(pc),d0
        bra.s   .vy_roof
.vy_p2r:
        move.w  p2_y(pc),d0
        bra.s   .vy_roof
.vy_p2o:
        move.w  p2_y(pc),d0
        tst.w   p2_on_ledge
        bne.s   .vy_roof
        cmpi.w  #PST_CLIMB,p2_state
        beq.s   .vy_roof
        bra.s   .vy_st_cam
.vy_p1o:
        move.w  p1_y(pc),d0
        tst.w   p1_on_ledge
        bne.s   .vy_roof
        cmpi.w  #PST_CLIMB,p1_state
        bne.s   .vy_st_cam
.vy_roof:
        subi.w  #100,d0
        bpl.s   .vy_ge0
        moveq   #0,d0
        bra.s   .vy_ge0
.vy_st_cam:
        subi.w  #136,d0
        cmpi.w  #20,d0
        bge.s   .vy_ge0
        moveq   #20,d0
.vy_ge0:
        cmp.w   play_cam_y_max(pc),d0
        ble.s   .vy_le
        move.w  play_cam_y_max(pc),d0
.vy_le: move.w  cam_y(pc),d1
        sub.w   d1,d0                   ; diff = target_y - cam_y
        beq.s   .vy_done
        bgt.s   .vy_inc
        cmpi.w  #-16,d0
        bgt.s   .vy_m1
        subq.w  #1,d1
.vy_m1: subq.w  #1,d1
        bra.s   .vy_st
.vy_inc:
        cmpi.w  #16,d0
        blt.s   .vy_p1
        addq.w  #1,d1
.vy_p1: addq.w  #1,d1
.vy_st: move.w  d1,cam_y
.vy_done:

        ; Advance camera smoothly right when unlocked AND an active player moves right!
        ; Exception: during M2 Wave 3 (Boss Jeff), smoothly pan right to 704 so the full
        ; conveyor, upper roof, and right yellow elevator shaft are visible!
        tst.w   wave_active
        beq.s   .cr_free
        cmpi.w  #1,cur_mission
        bne.w   .sim_nxt
        cmpi.w  #3,wave_idx
        bne.w   .sim_nxt
        move.w  play_w_px(pc),d0
        subi.w  #PLAY_W,d0
        sub.w   cam_x(pc),d0
        ble.w   .sim_nxt
        cmpi.w  #2,d0
        ble.s   .cr_w3a
        moveq   #2,d0
.cr_w3a: add.w  d0,cam_x
        bra.w   .sim_nxt
.cr_free:
        move.w  #-1,d2                  ; lead_x (-1 = nobody pushing right)
        tst.w   p1_active
        beq.s   .cr_p2
        btst    #DIR_RIGHT,p1_dir
        bne.s   .cr_1ok
        move.w  p1_state(pc),d0
        cmpi.w  #PST_JUMP,d0
        beq.s   .cr_1jv
        cmpi.w  #PST_JUMPKICK,d0
        beq.s   .cr_1jv
        cmpi.w  #PST_HEADBUTT,d0
        bne.s   .cr_p2
        tst.w   p1_facing
        bne.s   .cr_p2
        bra.s   .cr_1ok
.cr_1jv:
        tst.w   p1_vx
        ble.s   .cr_p2
.cr_1ok:
        move.w  p1_x(pc),d2
.cr_p2: tst.w   p2_active
        beq.s   .cr_chk
        btst    #DIR_RIGHT,p2_dir
        bne.s   .cr_2ok
        move.w  p2_state(pc),d0
        cmpi.w  #PST_JUMP,d0
        beq.s   .cr_2jv
        cmpi.w  #PST_JUMPKICK,d0
        beq.s   .cr_2jv
        cmpi.w  #PST_HEADBUTT,d0
        bne.s   .cr_chk
        tst.w   p2_facing
        bne.s   .cr_chk
        bra.s   .cr_2ok
.cr_2jv:
        tst.w   p2_vx
        ble.s   .cr_chk
.cr_2ok:
        cmp.w   p2_x(pc),d2
        bge.s   .cr_chk
        move.w  p2_x(pc),d2
.cr_chk:
        tst.w   d2
        bmi.w   .sim_nxt
        move.w  d2,d0
        subi.w  #130,d0                 ; desired camera X (lead brother around left-third)
        ; 2P horizontal tether: never scroll past trailing brother's left screen edge!
        tst.w   p1_active
        beq.s   .cam_lim_w
        tst.w   p2_active
        beq.s   .cam_lim_w
        move.w  p1_x(pc),d1
        cmp.w   p2_x(pc),d1
        ble.s   .cam_tm
        move.w  p2_x(pc),d1
.cam_tm:
        subi.w  #16,d1
        cmp.w   d1,d0
        ble.s   .cam_lim_w
        move.w  d1,d0
.cam_lim_w:
        move.w  play_w_px(pc),d1
        subi.w  #PLAY_W,d1
        cmp.w   d1,d0
        ble.s   .cam_lim_lock
        move.w  d1,d0
.cam_lim_lock:
        ; Never overshoot next wave lock in a single frame
        move.w  wave_idx(pc),d1
        cmpi.w  #2,cur_mission
        bne.s   .cl_4
        cmpi.w  #6,d1
        bge.s   .cam_diff
        add.w   d1,d1
        lea     m3_wave_cam_locks(pc),a0
        bra.s   .cam_lt
.cl_4:  cmpi.w  #4,d1
        bge.s   .cam_diff
        add.w   d1,d1
        lea     wave_cam_locks(pc),a0
        tst.w   cur_mission
        beq.s   .cam_lt
        lea     m2_wave_cam_locks(pc),a0
.cam_lt:
        move.w  (a0,d1.w),d1
        cmp.w   d1,d0
        ble.s   .cam_diff
        move.w  d1,d0
.cam_diff:
        sub.w   cam_x(pc),d0            ; diff = target - cam_x
        ble.s   .sim_nxt
        cmpi.w  #3,d0                   ; cap smooth catch-up glide to +3 px/tick (ZERO teleport!)
        ble.s   .cam_add
        moveq   #3,d0
.cam_add:
        add.w   d0,cam_x

.sim_nxt:
        clr.b   p1_btn_edge             ; edge presses fire once per rendered frame (never double-trigger!)
        clr.b   p2_btn_edge
        cmpi.w  #MODE_PLAY,game_mode
        bne.s   .do_render
        subq.w  #1,sim_ticks
        bgt.w   .sim_lp

.do_render:
        ; 1. Restore previous sprites on back buffer (keeps cached HUD intact if unchanged!)
        jsr     render_restore_dirty
        jsr     hud_refresh

        ; 2. Queue all sprites for this frame BEFORE deciding whether HUD needs redraw
        cmpi.w  #1,cur_mission
        bne.s   .dr_nm2
        ; Mission 2 bottom-center elevator lift parked flush at X=836, y=m2_lift_y
.m2l_q: move.w  #SPR_M2_LIFT,d0
        move.w  #836,d1
        move.w  m2_lift_y(pc),d2
        subi.w  #12,d2                  ; sort strictly behind actors standing on platform!
        moveq   #-12,d3                 ; draw_y = (m2_lift_y - 12) - (-12) = m2_lift_y
        jsr     render_queue_sprite
        bra.w   .no_wall
.dr_nm2:
        tst.w   cur_mission
        bne.w   .no_wall                ; Mission 3 has no M1 door/wall or M2 lift!
.dr_m1_props:
        tst.w   door_opened
        beq.s   .no_door
        move.w  door_anim_timer(pc),d1
        beq.s   .no_door
        move.w  #SPR_DOOR_HALF,d0
        cmpi.w  #11,d1
        blo.s   .dr_q
        cmpi.w  #55,d1
        bhs.s   .dr_q
        move.w  #SPR_DOOR_OPEN,d0
.dr_q:  move.w  #568,d1
        move.w  #182,d2                 ; door threshold sort_y=182: hides Linda while inside (y<=182), behind street (y>182)!
        move.w  #-2,d3                  ; draw_y = 182 - (-2) = 184 (exact 112..192 doorway span)
        jsr     render_queue_sprite
.no_door:
        ; Wave 3 Abobo wall-break exploding bricks overlay (c30 f0..f3 @ x=744)
        move.w  wall_anim_timer(pc),d1
        beq.s   .no_wall
        move.w  #SPR_WALL_BRK0,d0
        move.w  #184,d2
        cmpi.w  #8,d1
        blo.s   .wb_q
        move.w  #SPR_WALL_BRK1,d0
        cmpi.w  #16,d1
        blo.s   .wb_q
        move.w  #SPR_WALL_BRK2,d0
        move.w  #176,d2                 ; sort behind emerging Abobo once wall blows open (frames 16..31)!
        cmpi.w  #24,d1
        blo.s   .wb_q
        move.w  #SPR_WALL_BRK3,d0
.wb_q:  move.w  #744,d1
        move.w  d2,d3
        subi.w  #184,d3
        neg.w   d3                      ; draw_y = sort_y - z = 184 (exact brick wall anchor!)
        jsr     render_queue_sprite
.no_wall:
        bsr.w   weapons_draw
        bsr.w   player_draw_all
        bsr.w   enemies_draw
        tst.w   spark_timer
        beq.s   .no_sp
        move.w  #SPR_HIT_SPARK,d0
        move.w  spark_x(pc),d1
        move.w  spark_y(pc),d2
        moveq   #0,d3
        jsr     render_queue_sprite
.no_sp:
        tst.w   wave_active
        bne.s   .no_go
        tst.w   banner_type
        bne.s   .no_go
        cmpi.w  #4,wave_idx
        bge.s   .no_go_c3
        bra.s   .no_go_ok
.no_go_c3:
        cmpi.w  #2,cur_mission
        bne.s   .no_go
        cmpi.w  #6,wave_idx
        bge.s   .no_go
.no_go_ok:
        btst    #4,dbg_frame_cnt+3
        beq.s   .no_go
        move.w  #SPR_GO_ARROW,d0
        move.w  cam_x(pc),d1
        addi.w  #286,d1
        move.w  cam_y(pc),d2
        addi.w  #42,d2
        moveq   #0,d3
        jsr     render_queue_sprite
.no_go:
        ; 3. Restore cached HUD ONLY if camera moved, HUD updated, or sprite overlaps HUD!
        jsr     render_sync_hud_before
        ; 4. Update scrolling tiles on back buffer
        move.w  cam_x(pc),d2
        move.w  cam_y(pc),d3
        jsr     render_update_scroll
        ; 5. Draw sprites, optional centered banner & re-stamp transparent HUD!
        jsr     render_flush_sprites
        jsr     render_draw_banner
        jsr     render_draw_hud_overlay

        ; Mirror state to 'DDARDBG0' debug block for automated inspection
        bsr.w   update_debug_block

        ; Request atomic VBL buffer flip (programs HW_SCR before VBL -> zero tear!)
        jsr     ste_request_flip
        bra.w   .main_lp

.exit_game:
        rts

; Arcade mission-clear exit auto-walk choreography (21j-1.26 $b2bf-$b340)
clear_autowalk_all:
        clr.w   p1_invuln               ; never stay blink-hidden during clear exit choreography!
        clr.w   p2_invuln
        cmpi.w  #1,cur_mission
        beq.s   .caw_m2_ctrl
        tst.w   cur_mission
        bne.s   .caw_p1
        ; M1->M2 seamless horizontal scroll right to cam_x=1216 (map_w_px - PLAY_W)
        cmpi.w  #1216,cam_x
        bge.s   .caw_p1
        addq.w  #2,cam_x
        cmpi.w  #1216,cam_x
        ble.s   .caw_p1
        move.w  #1216,cam_x
.caw_p1:
        tst.w   p1_active
        beq.s   .caw_p2
        bsr.w   .caw_one
.caw_p2:
        tst.w   p2_active
        beq.s   .caw_ret
        bsr.w   player_swap_ctx
        bsr.w   .caw_one
        bsr.w   player_swap_ctx
.caw_ret:
        rts

; M2->M3 bottom-center elevator lift transition (arcade $4ee3-$4f35, video 06:23):
; Phase A: pan cam_x->768, walk to (832,360) [P2 (848,360)]
; Phase B: descend m2_lift_y 368->608 while scrolling cam_y 196->496 to reveal M3 screen 41
; Phase C: step south to Y=628, walk right to X=900 while panning cam_x 768->832
.caw_m2_ctrl:
        cmpi.w  #608,m2_lift_y
        bge.w   .cm2_stepoff
        cmpi.w  #368,m2_lift_y
        bgt.w   .cm2_ride
        ; Phase A: pan cam_x toward 768
        move.w  #768,d0
        sub.w   cam_x(pc),d0
        beq.s   .cm2_pan_ok
        bgt.s   .cm2_pan_r
        cmpi.w  #-2,d0
        bge.s   .cm2_pan_l
        moveq   #-2,d0
.cm2_pan_l:
        add.w   d0,cam_x
        bra.s   .cm2_pan_ok
.cm2_pan_r:
        cmpi.w  #2,d0
        ble.s   .cm2_pan_a
        moveq   #2,d0
.cm2_pan_a:
        add.w   d0,cam_x
.cm2_pan_ok:
        ; Walk active players to boarding marks (P1: 832,360 | P2: 848,360)
        moveq   #1,d2                   ; d2 = all_boarded flag
        tst.w   p1_active
        beq.w   .cm2_bp2
        clr.w   p1_z
        clr.w   p1_vz
        cmpi.w  #210,p1_y
        bge.s   .cm2_p1_ny
        addq.w  #2,p1_y                 ; drop/walk from upper roof down to middle deck
        move.w  #PST_WALK,p1_state
        addq.w  #1,p1_anim
        moveq   #0,d2
        bra.w   .cm2_bp2
.cm2_p1_ny:
        move.w  #832,d0
        sub.w   p1_x(pc),d0
        move.w  #360,d1
        sub.w   p1_y(pc),d1
        tst.w   d0
        bne.s   .cm2_p1_mv
        tst.w   d1
        beq.s   .cm2_p1_ok
.cm2_p1_mv:
        moveq   #0,d2
        tst.w   d0
        beq.s   .cm2_p1_my
        bgt.s   .cm2_p1_mr
        move.w  #1,p1_facing
        cmpi.w  #-2,d0
        bge.s   .cm2_p1_xa
        moveq   #-2,d0
.cm2_p1_xa:
        add.w   d0,p1_x
        bra.s   .cm2_p1_my
.cm2_p1_mr:
        clr.w   p1_facing
        cmpi.w  #2,d0
        ble.s   .cm2_p1_xr
        moveq   #2,d0
.cm2_p1_xr:
        add.w   d0,p1_x
.cm2_p1_my:
        tst.w   d1
        beq.s   .cm2_p1_an
        bgt.s   .cm2_p1_md
        cmpi.w  #-2,d1
        bge.s   .cm2_p1_ya
        moveq   #-2,d1
.cm2_p1_ya:
        add.w   d1,p1_y
        bra.s   .cm2_p1_an
.cm2_p1_md:
        cmpi.w  #2,d1
        ble.s   .cm2_p1_yd
        moveq   #2,d1
.cm2_p1_yd:
        add.w   d1,p1_y
.cm2_p1_an:
        move.w  #PST_WALK,p1_state
        addq.w  #1,p1_anim
        bra.w   .cm2_bp2
.cm2_p1_ok:
        clr.w   p1_facing
        move.w  #PST_IDLE,p1_state
.cm2_bp2:
        tst.w   p2_active
        beq.w   .cm2_bchk
        clr.w   p2_z
        clr.w   p2_vz
        cmpi.w  #210,p2_y
        bge.s   .cm2_p2_ny
        addq.w  #2,p2_y
        move.w  #PST_WALK,p2_state
        addq.w  #1,p2_anim
        moveq   #0,d2
        bra.w   .cm2_bchk
.cm2_p2_ny:
        move.w  #848,d0
        sub.w   p2_x(pc),d0
        move.w  #360,d1
        sub.w   p2_y(pc),d1
        tst.w   d0
        bne.s   .cm2_p2_mv
        tst.w   d1
        beq.s   .cm2_p2_ok
.cm2_p2_mv:
        moveq   #0,d2
        tst.w   d0
        beq.s   .cm2_p2_my
        bgt.s   .cm2_p2_mr
        move.w  #1,p2_facing
        cmpi.w  #-2,d0
        bge.s   .cm2_p2_xa
        moveq   #-2,d0
.cm2_p2_xa:
        add.w   d0,p2_x
        bra.s   .cm2_p2_my
.cm2_p2_mr:
        clr.w   p2_facing
        cmpi.w  #2,d0
        ble.s   .cm2_p2_xr
        moveq   #2,d0
.cm2_p2_xr:
        add.w   d0,p2_x
.cm2_p2_my:
        tst.w   d1
        beq.s   .cm2_p2_an
        bgt.s   .cm2_p2_md
        cmpi.w  #-2,d1
        bge.s   .cm2_p2_ya
        moveq   #-2,d1
.cm2_p2_ya:
        add.w   d1,p2_y
        bra.s   .cm2_p2_an
.cm2_p2_md:
        cmpi.w  #2,d1
        ble.s   .cm2_p2_yd
        moveq   #2,d1
.cm2_p2_yd:
        add.w   d1,p2_y
.cm2_p2_an:
        move.w  #PST_WALK,p2_state
        addq.w  #1,p2_anim
        bra.w   .cm2_bchk
.cm2_p2_ok:
        clr.w   p2_facing
        move.w  #PST_IDLE,p2_state
.cm2_bchk:
        tst.w   d2
        beq.w   .cm2_ret
        ; Everyone boarded! Kick off Phase B descent (m2_lift_y > 368 marks ride active).
.cm2_ride:
        cmpi.w  #608,m2_lift_y
        bge.s   .cm2_r_at
        addq.w  #2,m2_lift_y
        cmpi.w  #608,m2_lift_y
        ble.s   .cm2_r_at
        move.w  #608,m2_lift_y
.cm2_r_at:
        move.w  m2_lift_y(pc),d1
        subq.w  #8,d1
        tst.w   p1_active
        beq.s   .cm2_rp2
        move.w  #832,p1_x
        move.w  d1,p1_y
        clr.w   p1_z
        clr.w   p1_vz
        move.w  #PST_IDLE,p1_state
.cm2_rp2:
        tst.w   p2_active
        beq.s   .cm2_rcam
        move.w  #848,p2_x
        move.w  d1,p2_y
        clr.w   p2_z
        clr.w   p2_vz
        move.w  #PST_IDLE,p2_state
.cm2_rcam:
        ; Scroll cam_y smoothly to follow m2_lift_y - 112 (clamped to [196, 496])
        move.w  m2_lift_y(pc),d0
        subi.w  #112,d0
        cmpi.w  #196,d0
        bge.s   .cm2_cy0
        move.w  #196,d0
.cm2_cy0:
        cmpi.w  #496,d0
        ble.s   .cm2_cy1
        move.w  #496,d0
.cm2_cy1:
        sub.w   cam_y(pc),d0
        beq.s   .cm2_ret
        bgt.s   .cm2_cyi
        subq.w  #2,cam_y
.cm2_ret:
        rts
.cm2_cyi:
        cmpi.w  #3,d0
        ble.s   .cm2_cya
        moveq   #3,d0
.cm2_cya:
        add.w   d0,cam_y
        rts

.cm2_stepoff:
        ; Phase C: step south to M3 woods trail (Y=628), then walk right to X=900 (cam_x -> 832)!
        cmpi.w  #832,cam_x
        bge.s   .cm2_so_p1
        addq.w  #2,cam_x
        cmpi.w  #832,cam_x
        ble.s   .cm2_so_p1
        move.w  #832,cam_x
.cm2_so_p1:
        tst.w   p1_active
        beq.s   .cm2_so_p2
        cmpi.w  #628,p1_y
        bge.s   .cm2_so_1x
        addq.w  #2,p1_y
        move.w  #PST_WALK,p1_state
        addq.w  #1,p1_anim
        bra.s   .cm2_so_p2
.cm2_so_1x:
        cmpi.w  #900,p1_x
        bge.s   .cm2_so_1i
        clr.w   p1_facing
        addq.w  #2,p1_x
        move.w  #PST_WALK,p1_state
        addq.w  #1,p1_anim
        bra.s   .cm2_so_p2
.cm2_so_1i:
        move.w  #PST_IDLE,p1_state
.cm2_so_p2:
        tst.w   p2_active
        beq.s   .cm2_so_r
        cmpi.w  #628,p2_y
        bge.s   .cm2_so_2x
        addq.w  #2,p2_y
        move.w  #PST_WALK,p2_state
        addq.w  #1,p2_anim
        rts
.cm2_so_2x:
        cmpi.w  #916,p2_x
        bge.s   .cm2_so_2i
        clr.w   p2_facing
        addq.w  #2,p2_x
        move.w  #PST_WALK,p2_state
        addq.w  #1,p2_anim
        rts
.cm2_so_2i:
        move.w  #PST_IDLE,p2_state
.cm2_so_r:
        rts

.caw_one:
        clr.w   p1_z
        clr.w   p1_vz
        cmpi.w  #1,cur_mission
        beq.s   .caw_m2
        cmpi.w  #2,cur_mission
        beq.w   .caw_m3
        ; M1: steer toward Y=212 and walk right off courtyard into M2 screen 21 (X->1344)
        move.w  #212,d0
        sub.w   p1_y(pc),d0
        beq.s   .caw_m1x
        bgt.s   .caw_m1d
        subq.w  #2,p1_y
        cmpi.w  #212,p1_y
        bge.s   .caw_m1x
        move.w  #212,p1_y
        bra.s   .caw_m1x
.caw_m1d:
        addq.w  #2,p1_y
        cmpi.w  #212,p1_y
        ble.s   .caw_m1x
        move.w  #212,p1_y
.caw_m1x:
        cmpi.w  #1344,p1_x
        bge.w   .caw_idle
        clr.w   p1_facing
        addq.w  #2,p1_x
        move.w  #PST_WALK,p1_state
        addq.w  #1,p1_anim
        rts
.caw_m2:
        ; M2: walk right on upper roof toward factory exit
        cmpi.w  #870,p1_x
        bge.w   .caw_idle
        clr.w   p1_facing
        addq.w  #1,p1_x
        move.w  #PST_WALK,p1_state
        addq.w  #1,p1_anim
        rts
.caw_m3:
        ; M3: steer to cave doorway X=2740, then walk north into cave (Y<=78)
        move.w  p1_x(pc),d0
        subi.w  #2740,d0
        cmpi.w  #2,d0
        bgt.s   .caw_m3l
        cmpi.w  #-2,d0
        blt.s   .caw_m3r
        cmpi.w  #78,p1_y
        ble.s   .caw_idle
        subq.w  #1,p1_y
        move.w  #PST_WALK,p1_state
        addq.w  #1,p1_anim
        rts
.caw_m3l:
        move.w  #1,p1_facing
        subq.w  #1,p1_x
        move.w  #PST_WALK,p1_state
        addq.w  #1,p1_anim
        rts
.caw_m3r:
        clr.w   p1_facing
        addq.w  #1,p1_x
        move.w  #PST_WALK,p1_state
        addq.w  #1,p1_anim
        rts
.caw_idle:
        move.w  #PST_IDLE,p1_state
        rts

update_debug_block:
        move.w  game_mode(pc),dbg_mode
        move.w  cam_x(pc),dbg_cam_x
        move.w  cam_y(pc),dbg_cam_y
        move.w  wave_idx(pc),dbg_wave
        move.w  wall_broken(pc),dbg_wall_brk
        move.w  p1_x(pc),dbg_p1_x
        move.w  p1_y(pc),dbg_p1_y
        move.w  p1_z(pc),dbg_p1_z
        move.w  p1_hp(pc),dbg_p1_hp
        move.w  p1_state(pc),dbg_p1_st
        move.w  p1_facing(pc),dbg_p1_fac
        move.l  p1_score(pc),dbg_p1_score
        move.w  enemies+EN_X,dbg_e0_x
        move.w  enemies+EN_Y,dbg_e0_y
        move.w  enemies+EN_HP,dbg_e0_hp
        move.w  enemies+EN_STATE,dbg_e0_st
        move.w  dma_running,dbg_dma_run
        move.w  cur_song_id,dbg_dma_song
        move.w  sfx_play_cnt,dbg_sfx_cnt
        rts
