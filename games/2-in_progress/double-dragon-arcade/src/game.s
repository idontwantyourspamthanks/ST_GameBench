; ============================================================================
; Double Dragon Arcade (Native 68k Atari STE) — Main Game Loop (50 fps)
; ============================================================================

game_start_mission1:
        move.w  #MODE_PLAY,game_mode
        clr.w   split_active            ; keep split off until BOTH buffers & HUD are ready!
        clr.w   cam_x
        move.w  #CAM_Y_FIXED,cam_y
        clr.w   cam_lock_x
        clr.w   wave_idx
        clr.w   wave_active
        move.w  #99,mission_time
        move.w  #50,time_tick
        clr.w   hitstop_frames
        clr.w   game_paused
        clr.w   sprq_cnt
        clr.w   door_anim_timer
        bsr.w   render_close_door       ; restore closed door if restarting after Wave 2
        bsr.w   enemies_clear_all
        bsr.w   weapons_clear_all
        ; Spawn ground Baseball Bat near WANTED wall (M1 pickup!)
        moveq   #WPN_BAT,d0
        move.w  #340,d1
        move.w  #216,d2
        moveq   #6,d3
        bsr.w   weapon_spawn
        bsr.w   player_reset
        bsr.w   render_init_map
        bsr.w   hud_refresh
        bsr.w   player_draw
        bsr.w   render_flush_sprites
        bsr.w   render_draw_hud_overlay
        bsr.w   update_debug_block
        move.w  #1,split_active
        bsr.w   ste_request_flip
        move.w  #1,sim_ticks            ; start Mission 1 on a clean single tick
        tst.w   audio_ok
        beq.s   .gs_ret
        moveq   #1,d0                   ; Song 1 = cmd $09 (Mission 1 - City Slums, exact arcade $835e[0]!)
        bsr.w   audio_play_song
.gs_ret:
        rts

game_run_loop:
.main_lp:
        bsr.w   input_update
        addq.l  #1,dbg_frame_cnt

        ; Esc quits cleanly to GEM desktop
        btst    #BTN_QUIT,p1_btn_edge
        bne.w   .exit_game

        move.w  game_mode(pc),d0
        cmpi.w  #MODE_TITLE,d0
        beq.s   .mode_title
        cmpi.w  #MODE_PLAY,d0
        beq.s   .mode_play
        ; CLEAR or GAMEOVER: press Start or Punch to restart!
        move.b  p1_btn_edge(pc),d1
        btst    #BTN_START,d1
        bne.s   .restart
        btst    #BTN_PUNCH,d1
        beq.s   .end_draw
.restart:
        bsr.w   game_start_mission1
        bra.w   .main_lp
.end_draw:
        bsr.w   hud_refresh
        bsr.w   ste_wait_vbl
        bra.w   .main_lp

.mode_title:
        clr.w   split_active
        move.b  p1_btn_edge(pc),d1
        btst    #BTN_START,d1
        bne.s   .go_play
        btst    #BTN_PUNCH,d1
        bne.s   .go_play
        bsr.w   ste_wait_vbl
        bra.w   .main_lp
.go_play:
        bsr.w   game_start_mission1
        bsr.w   ste_wait_vbl
        bra.w   .main_lp

.mode_play:
        ; Pause toggle
        btst    #BTN_PAUSE,p1_btn_edge
        beq.s   .np
        eori.w  #1,game_paused
.np:    tst.w   game_paused
        beq.s   .not_paused
        bsr.w   ste_wait_vbl
        bra.w   .main_lp
.not_paused:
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
        subq.w  #1,time_tick
        bgt.s   .t_ok
        move.w  #50,time_tick
        tst.w   mission_time
        beq.s   .t_ok
        subq.w  #1,mission_time
        move.b  #$ff,hud_dirty_flag
.t_ok:
        bsr.w   player_update
        bsr.w   wave_update
        bsr.w   enemies_update

        ; Advance Screen 4 double-door sequence at locked 50 Hz: CLOSED -> HALF -> OPEN -> HALF -> CLOSED!
        tst.w   door_anim_timer
        beq.s   .no_dat
        addq.w  #1,door_anim_timer
        cmpi.w  #67,door_anim_timer
        blo.s   .no_dat
        clr.w   door_anim_timer
        bsr.w   render_close_door
.no_dat:

        ; Smooth vertical camera tracking on ground p1_y ONLY (never bounces on jump!)
        move.w  p1_y(pc),d0
        subi.w  #160,d0
        bpl.s   .vy_ge0
        moveq   #0,d0
.vy_ge0:
        cmpi.w  #CAM_Y_MAX,d0
        ble.s   .vy_le
        move.w  #CAM_Y_MAX,d0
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

        ; Advance camera smoothly right ONLY when unlocked AND player moves right!
        ; Never teleports when finishing a wave (standing still or moving left keeps cam_x rock-solid,
        ; and moving right glides smoothly at max +3 px/frame without overshooting the next wave lock!).
        tst.w   wave_active
        bne.w   .sim_nxt
        btst    #DIR_RIGHT,p1_dir
        bne.s   .cam_chk
        move.w  p1_state(pc),d0
        cmpi.w  #PST_JUMP,d0
        beq.s   .cam_jv
        cmpi.w  #PST_JUMPKICK,d0
        beq.s   .cam_jv
        cmpi.w  #PST_HEADBUTT,d0
        bne.w   .sim_nxt
        tst.w   p1_facing
        bne.w   .sim_nxt
        bra.s   .cam_chk
.cam_jv:
        tst.w   p1_vx
        ble.w   .sim_nxt
.cam_chk:
        move.w  p1_x(pc),d0
        subi.w  #130,d0                 ; desired camera X (Billy around left-third of screen)
        cmpi.w  #MAP_W_PX-PLAY_W,d0
        ble.s   .cam_lim_w
        move.w  #MAP_W_PX-PLAY_W,d0
.cam_lim_w:
        ; Never overshoot next wave lock in a single frame
        move.w  wave_idx(pc),d1
        cmpi.w  #4,d1
        bge.s   .cam_diff
        add.w   d1,d1
        lea     wave_cam_locks(pc),a0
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
        cmpi.w  #MODE_PLAY,game_mode
        bne.s   .do_render
        subq.w  #1,sim_ticks
        bgt.w   .sim_lp

.do_render:
        ; 1. Restore previous sprites on back buffer (keeps cached HUD intact if unchanged!)
        bsr.w   render_restore_dirty
        bsr.w   hud_refresh

        ; 2. Queue all sprites for this frame BEFORE deciding whether HUD needs redraw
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
        bsr.w   render_queue_sprite
.no_door:
        bsr.w   weapons_draw
        bsr.w   player_draw
        bsr.w   enemies_draw
        tst.w   spark_timer
        beq.s   .no_sp
        move.w  #SPR_HIT_SPARK,d0
        move.w  spark_x(pc),d1
        move.w  spark_y(pc),d2
        moveq   #0,d3
        bsr.w   render_queue_sprite
.no_sp:
        tst.w   wave_active
        bne.s   .no_go
        cmpi.w  #4,wave_idx
        bge.s   .no_go
        btst    #4,dbg_frame_cnt+3
        beq.s   .no_go
        move.w  #SPR_GO_ARROW,d0
        move.w  cam_x(pc),d1
        addi.w  #286,d1
        move.w  cam_y(pc),d2
        addi.w  #42,d2
        moveq   #0,d3
        bsr.w   render_queue_sprite
.no_go:
        ; 3. Restore cached HUD ONLY if camera moved, HUD updated, or sprite overlaps HUD!
        bsr.w   render_sync_hud_before
        ; 4. Update scrolling tiles on back buffer
        move.w  cam_x(pc),d2
        move.w  cam_y(pc),d3
        bsr.w   render_update_scroll
        ; 5. Draw sprites & re-stamp transparent HUD only if needed!
        bsr.w   render_flush_sprites
        bsr.w   render_draw_hud_overlay

        ; Mirror state to 'DDARDBG0' debug block for automated inspection
        bsr.s   update_debug_block

        ; Request atomic VBL buffer flip (programs HW_SCR before VBL -> zero tear!)
        bsr.w   ste_request_flip
        bra.w   .main_lp

.exit_game:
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
