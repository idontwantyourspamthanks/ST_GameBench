; ============================================================================
; Double Dragon Arcade — Native 68000 Atari STE (Mission 1 Vertical Slice)
; Assembled with: vasmm68k_mot -Ftos -m68000 -spaces -Isrc -o DDARCADE.PRG src/main.s
;
; Loads all pre-baked 1:1 arcade assets from DATA\ via GEMDOS into Malloc'd
; RAM inside a 1 MB STE (~480 KB total footprint, >400 KB headroom!).
; ============================================================================

        include "defs.inc"
        include "sprite_ids.inc"

start:
        ; Standard GEMDOS Mshrink TPA
        movea.l 4(a7),a5                ; basepage
        move.l  $0c(a5),d0              ; text
        add.l   $14(a5),d0              ; data
        add.l   $1c(a5),d0              ; bss
        add.l   #$1000,d0               ; basepage + 4 KB stack
        lea     (a5,d0.l),a7
        move.l  d0,-(a7)
        move.l  a5,-(a7)
        clr.w   -(a7)
        move.w  #$4a,-(a7)              ; Mshrink
        trap    #1
        lea     12(a7),a7

        ; Allocate screen & work buffers (even/256-byte aligned!)
        move.l  #HW_BUF_BYTES+256,d0
        bsr.w   alloc_256
        move.l  d0,buf0_ptr
        move.l  #HW_BUF_BYTES+256,d0
        bsr.w   alloc_256
        move.l  d0,buf1_ptr
        move.l  #HUD_BYTES,d0
        bsr.w   alloc_mem
        move.l  d0,hud_buf_ptr
        move.l  #HUD_MASK_BYTES,d0
        bsr.w   alloc_mem
        move.l  d0,hud_top_mask_ptr
        move.l  #HUD_BYTES,d0
        bsr.w   alloc_mem
        move.l  d0,hud_bot_ptr
        move.l  #HUD_MASK_BYTES,d0
        bsr.w   alloc_mem
        move.l  d0,hud_bot_mask_ptr
        move.l  #BANNER_BYTES,d0
        bsr.w   alloc_mem
        move.l  d0,banner_buf_ptr
        move.l  #SAVE_SIZE,d0
        bsr.w   alloc_mem
        move.l  d0,save0_ptr
        move.l  #SAVE_SIZE,d0
        bsr.w   alloc_mem
        move.l  d0,save1_ptr
        move.l  #4096,d0                ; 4 KB dedicated HUD bg save pool / buffer
        bsr.w   alloc_mem
        move.l  d0,hud_save0_ptr
        move.l  #4096,d0
        bsr.w   alloc_mem
        move.l  d0,hud_save1_ptr
        move.l  #4096,d0                ; 16x256 signed vol table
        bsr.w   alloc_mem
        move.l  d0,aud_vol_ptr
        move.l  #2048,d0                ; 2000 B DMA ring
        bsr.w   alloc_mem
        move.l  d0,aud_ring_ptr
        move.l  #3072,d0                ; 68k palette-remap cache slot 0 (Jimmy)
        bsr.w   alloc_mem
        move.l  d0,spr_remap_ptr
        move.l  #3072,d0                ; 68k palette-remap cache slot 1 (White Roper)
        bsr.w   alloc_mem
        move.l  d0,spr_remap2_ptr

        ; Store table pointers for render.s
        move.l  buf0_ptr(pc),buf_ptrs
        move.l  buf1_ptr(pc),buf_ptrs+4
        move.l  save0_ptr(pc),sbuf_ptrs
        move.l  save1_ptr(pc),sbuf_ptrs+4
        move.l  hud_save0_ptr(pc),hud_sbuf_ptrs
        move.l  hud_save1_ptr(pc),hud_sbuf_ptrs+4

        ; Load resident core DATA\*.BIN files from disk into Malloc'd buffers
        lea     fn_core_spr(pc),a0
        bsr.w   load_file
        beq.w   err_exit
        move.l  d0,core_spr_ptr

        lea     fn_font(pc),a0
        bsr.w   load_file
        beq.w   err_exit
        move.l  d0,hud_font_ptr

        lea     fn_title(pc),a0
        bsr.w   load_file
        beq.w   err_exit
        move.l  d0,-(a7)                ; save temp TITLE.BIN ptr for Mfree
        movea.l d0,a0
        lea     title_pal(pc),a1
        moveq   #7,d1
.cp_tp: move.l  (a0)+,(a1)+             ; copy dedicated 32-byte Technos TITLE_PAL!
        dbra    d1,.cp_tp
        move.l  a0,-(a7)                ; preserve screen data ptr across GEMDOS Malloc!
        move.l  #32000+256,d0
        bsr.w   alloc_256
        move.l  d0,title_scr_ptr
        movea.l d0,a1
        movea.l (a7)+,a0
        move.w  #7999,d1
.cp_t:  move.l  (a0)+,(a1)+
        dbra    d1,.cp_t
        move.l  (a7)+,d0                ; reclaim 32,032 B temp TITLE.BIN before loading audio!
        bsr.w   free_mem

        lea     fn_mus(pc),a0
        bsr.w   load_file
        beq.w   err_exit
        move.l  d0,aud_mus_ptr

        lea     fn_sfx(pc),a0
        bsr.w   load_file
        beq.w   err_exit
        move.l  d0,aud_sfx_ptr

        ; Stream Mission 1 bank (tiles, map, M1 sprites, palette) via mission_load
        moveq   #0,d0
        bsr.w   mission_load
        beq.w   err_exit

        ; Enter Supervisor mode
        clr.l   -(a7)
        move.w  #$20,-(a7)
        trap    #1
        addq.l  #6,a7
        move.l  d0,save_ssp

        bsr.w   ste_detect_hw
        bsr.w   ste_install_hw

        ; Initialize STE DMA arcade audio (if STE/Falcon!)
        clr.w   audio_ok
        tst.w   is_ste
        beq.s   .no_aud
        move.w  is_falcon(pc),d0
        bsr.w   dma_init
        move.w  #1,audio_ok
        moveq   #0,d0                   ; Song 0 = cmd $01 (Title / Opening Double Dragon Main Theme!)
        bsr.w   audio_play_song
.no_aud:
        ; Drain initial IKBD $14 power-on joystick report (Hatari dumps idle USB stick state)
        jsr     ste_wait_vbl
        jsr     ste_wait_vbl
        clr.b   joy0_raw
        clr.b   joy1_raw
        move.w  #MODE_TITLE,game_mode
        clr.w   split_active
        jsr     update_debug_block
        jsr     game_run_loop

        ; Clean exit back to TOS
        tst.w   audio_ok
        beq.s   .ex_na
        bsr.w   dma_pause
.ex_na: bsr.w   ste_restore_hw
        bsr.w   ym_silence

        move.l  save_ssp(pc),-(a7)
        move.w  #$20,-(a7)
        trap    #1
        addq.l  #6,a7
err_exit:
        clr.w   -(a7)
        trap    #1

; Allocate d0.l bytes via GEMDOS Malloc (returns d0.l, 0 on error)
alloc_mem:
        move.l  d0,-(a7)
        move.w  #$48,-(a7)
        trap    #1
        addq.l  #6,a7
        rts

; Free block d0.l via GEMDOS Mfree (preserves non-scratch regs)
free_mem:
        tst.l   d0
        beq.s   .fm_r
        move.l  d0,-(a7)
        move.w  #$49,-(a7)
        trap    #1
        addq.l  #6,a7
.fm_r:  rts

; Allocate 256-byte aligned buffer (for Atari ST video address!)
alloc_256:
        bsr.s   alloc_mem
        tst.l   d0
        beq.s   .a2_r
        addi.l  #255,d0
        andi.l  #$ffffff00,d0
.a2_r:  rts

; Load file a0 (0-terminated) into Malloc'd buffer -> d0.l=ptr (Z=1 on error)
load_file:
        movem.l d1-d3/a1-a2,-(a7)
        ; Fopen(a0, 0)
        clr.w   -(a7)
        move.l  a0,-(a7)
        move.w  #$3d,-(a7)
        trap    #1
        addq.l  #8,a7
        tst.w   d0
        bmi.s   .lf_err
        move.w  d0,d3                   ; handle
        ; Fseek(0, handle, 2) -> file size
        move.w  #2,-(a7)
        move.w  d3,-(a7)
        clr.l   -(a7)
        move.w  #$42,-(a7)
        trap    #1
        lea     10(a7),a7
        move.l  d0,d2                   ; size
        ble.s   .lf_cl
        ; Fseek(0, handle, 0) -> rewind
        clr.w   -(a7)
        move.w  d3,-(a7)
        clr.l   -(a7)
        move.w  #$42,-(a7)
        trap    #1
        lea     10(a7),a7
        ; Malloc(size)
        move.l  d2,d0
        bsr.s   alloc_mem
        tst.l   d0
        beq.s   .lf_cl
        move.l  d0,a2                   ; ptr
        ; Fread(handle, size, ptr)
        move.l  a2,-(a7)
        move.l  d2,-(a7)
        move.w  d3,-(a7)
        move.w  #$3f,-(a7)
        trap    #1
        lea     12(a7),a7
        ; Fclose(handle)
        move.w  d3,-(a7)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
        move.l  a2,d0
        movem.l (a7)+,d1-d3/a1-a2
        rts
.lf_cl: move.w  d3,-(a7)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
.lf_err:
        moveq   #0,d0
        movem.l (a7)+,d1-d3/a1-a2
        rts

; Free currently loaded mission bank buffers (tiles, map, mission sprites)
mission_unload:
        move.l  m1_tiles_ptr(pc),d0
        bsr.w   free_mem
        clr.l   m1_tiles_ptr
        move.l  m1_map_ptr(pc),d0
        bsr.w   free_mem
        clr.l   m1_map_ptr
        move.l  m1_spr_ptr(pc),d0
        bsr.w   free_mem
        clr.l   m1_spr_ptr
        move.w  #-1,cur_mission
        rts

; Load mission bank d0.w (0 = Mission 1, ...) -> d0.l=1 ok, 0 err (Z set on error)
mission_load:
        movem.l d1/a0-a2,-(a7)
        move.w  d0,d1
        bsr.s   mission_unload
        lea     mission_tbl(pc),a2
        move.w  d1,d0
        lsl.w   #4,d0                   ; 16 B per mission entry (4 filename ptrs)
        adda.w  d0,a2

        movea.l (a2)+,a0                ; tiles
        bsr.w   load_file
        beq.s   .ml_err
        move.l  d0,m1_tiles_ptr

        movea.l (a2)+,a0                ; map
        bsr.w   load_file
        beq.s   .ml_err
        move.l  d0,m1_map_ptr

        movea.l (a2)+,a0                ; mission sprites
        bsr.w   load_file
        beq.s   .ml_err
        move.l  d0,m1_spr_ptr

        movea.l (a2)+,a0                ; palette (copied then freed)
        bsr.w   load_file
        beq.s   .ml_err
        move.l  d0,-(a7)
        movea.l d0,a0
        lea     hud_pal(pc),a1
        moveq   #15,d0
.ml_cp: move.l  (a0)+,(a1)+             ; copies both hud_pal (32B) & m1_pal (32B)
        dbra    d0,.ml_cp
        move.l  (a7)+,d0
        bsr.w   free_mem

        move.w  d1,cur_mission
        moveq   #1,d0
        movem.l (a7)+,d1/a0-a2
        rts
.ml_err:
        bsr.w   mission_unload
        moveq   #0,d0
        movem.l (a7)+,d1/a0-a2
        rts

; ============================================================================
; Engine Modules
; ============================================================================
        include "ste_hw.s"
        include "input.s"
        include "render.s"
        include "audio.s"
; ============================================================================
; Data & Debug State Block ('DDARDBG0' signature for automated tests!)
; Placed after modules -> wait, moved above combat.s so ALL (pc) stay < 32 KB!
; ============================================================================
; Data stays in same section so (pc) relative loads resolve cleanly across modules
; (BSS follows below)
fn_core_spr: dc.b "DATA\CORE_SPR.BIN",0
fn_tiles:    dc.b "DATA\M1_TILES.BIN",0
fn_map:      dc.b "DATA\M1_MAP.BIN",0
fn_spr:      dc.b "DATA\M1_SPR.BIN",0
fn_font:     dc.b "DATA\HUD_FONT.BIN",0
fn_pal:      dc.b "DATA\M1_PAL.BIN",0
fn_m2_tiles: dc.b "DATA\M2_TILES.BIN",0
fn_m2_map:   dc.b "DATA\M2_MAP.BIN",0
fn_m2_spr:   dc.b "DATA\M2_SPR.BIN",0
fn_m2_pal:   dc.b "DATA\M2_PAL.BIN",0
fn_m3_tiles: dc.b "DATA\M3_TILES.BIN",0
fn_m3_map:   dc.b "DATA\M3_MAP.BIN",0
fn_m3_spr:   dc.b "DATA\M3_SPR.BIN",0
fn_m3_pal:   dc.b "DATA\M3_PAL.BIN",0
fn_title:    dc.b "DATA\TITLE.BIN",0
fn_mus:      dc.b "DATA\ARC_MUS.BIN",0
fn_sfx:      dc.b "DATA\ARC_SFX.BIN",0
             even
mission_tbl:
        dc.l    fn_tiles,fn_map,fn_spr,fn_pal               ; Mission 0 = Mission 1
        dc.l    fn_m2_tiles,fn_m2_map,fn_m2_spr,fn_m2_pal   ; Mission 1 = Mission 2
        dc.l    fn_m3_tiles,fn_m3_map,fn_m3_spr,fn_m3_pal   ; Mission 2 = Mission 3

; Fixed debug block (scanned by tests/m1_slice.py via 'DDARDBG0')
dbg_block:
            dc.b "DDARDBG0"             ; +0 (8 B)
dbg_frame_cnt: dc.l 0                   ; +8
dbg_vbl_cnt:   dc.l 0                   ; +12
dbg_mode:      dc.w 0                   ; +16
dbg_cam_x:     dc.w 0                   ; +18
dbg_cam_y:     dc.w 0                   ; +20
dbg_wave:      dc.w 0                   ; +22
dbg_wall_brk:  dc.w 0                   ; +24
dbg_p1_x:      dc.w 0                   ; +26
dbg_p1_y:      dc.w 0                   ; +28
dbg_p1_z:      dc.w 0                   ; +30
dbg_p1_hp:     dc.w 0                   ; +32
dbg_p1_st:     dc.w 0                   ; +34
dbg_p1_fac:    dc.w 0                   ; +36
dbg_p1_score:  dc.l 0                   ; +38
dbg_enemy_cnt: dc.w 0                   ; +42
dbg_e0_x:      dc.w 0                   ; +44
dbg_e0_y:      dc.w 0                   ; +46
dbg_e0_hp:     dc.w 0                   ; +48
dbg_e0_st:     dc.w 0                   ; +50
dbg_dma_run:   dc.w 0                   ; +52
dbg_dma_song:  dc.w 0                   ; +54
dbg_sfx_cnt:   dc.w 0                   ; +56

hud_pal:        dcb.w 16,0
m1_pal:         dcb.w 16,0
title_pal:      dcb.w 16,0
buf_ptrs:       dc.l 0,0
sbuf_ptrs:      dc.l 0,0
dstack_ptrs:    dc.l dstack0,dstack1
hud_sbuf_ptrs:  dc.l 0,0
hud_dstack_ptrs: dc.l hud_dstack0,hud_dstack1

save_ssp:       dc.l 0
save_vbl:       dc.l 0
save_tb:        dc.l 0
save_ikbd:      dc.l 0
save_pal:       dcb.w 16,0
save_iera:      dc.b 0
save_ierb:      dc.b 0
save_imra:      dc.b 0
save_imrb:      dc.b 0
save_tbcr:      dc.b 0
save_tbdr:      dc.b 0
save_shiftmd:   dc.b 0
save_syncmd:    dc.b 0
save_scr_hi:    dc.b 0
save_scr_mid:   dc.b 0
save_scr_lo:    dc.b 0
                even

is_ste:         dc.w 0
is_falcon:      dc.w 0
audio_ok:       dc.w 0
split_active:   dc.w 0
split_latched:  dc.w 0
vbl_tick_cnt:   dc.w 0
sim_ticks:      dc.w 1
flip_pend:      dc.w 0
flip_req:       dc.w 0
flip_armed:     dc.w 0
flip_win_closed: dc.w 0
wall_dirty_mask: dc.w 0
door_dirty_mask: dc.w 0
garage_dirty_mask: dc.w 0
garage_closed_rows: dc.w 0
back_buf_idx:   dc.w 0
back_disp_addr: dc.l 0
front_disp_addr: dc.l 0
back_fine_x:    dc.b 0
front_fine_x:   dc.b 0
back_linewid:   dc.b 8
front_linewid:  dc.b 8
front_disp_hmd: dc.w 0
front_disp_lo:  dc.b 0
top_wait_mid:   dc.b 0
hud_bot_hmd:    dc.w 0
hud_bot_lo:     dc.b 0
tb_bot_blt_busy: dc.b 0
hud_dirty_flag: dc.b $ff
                even

buf0_ptr:       dc.l 0
buf1_ptr:       dc.l 0
hud_buf_ptr:      dc.l 0
hud_top_mask_ptr: dc.l 0
hud_bot_ptr:      dc.l 0
hud_bot_mask_ptr: dc.l 0
banner_buf_ptr: dc.l 0
hud_row_stride: dc.w 160
hud_cur_ptr:      dc.l 0
save0_ptr:      dc.l 0
save1_ptr:      dc.l 0
hud_save0_ptr:  dc.l 0
hud_save1_ptr:  dc.l 0
core_spr_ptr:   dc.l 0
spr_remap_ptr:  dc.l 0
spr_remap2_ptr: dc.l 0
remap_jimmy_id: dc.w -1
remap_wroper_id: dc.w -1
m1_tiles_ptr:   dc.l 0
m1_map_ptr:     dc.l 0
m1_spr_ptr:     dc.l 0
cur_mission:    dc.w -1
hud_font_ptr:   dc.l 0
title_scr_ptr:  dc.l 0

map_w_tiles:    dc.w 0
map_h_tiles:    dc.w 0
map_w_px:       dc.w 1280
map_h_px:       dc.w 256
cam_y_max:      dc.w 56
play_w_px:      dc.w 1280
play_cam_y_max: dc.w 56
walk_max_x:     dc.w 1258
m2_lift_y:      dc.w 340
m2_lift_dir:    dc.w -1
map_tile_cnt:   dc.w 0
wall_patch_cnt: dc.w 0
door_patch_cnt: dc.w 0
garage_patch_cnt: dc.w 0
map_data_ptr:   dc.l 0
wall_patch_ptr: dc.l 0
door_patch_ptr: dc.l 0
garage_patch_ptr: dc.l 0
wall_broken:    dc.w 0
door_opened:    dc.w 0
cur_view_x:     dc.w 0
cur_view_y:     dc.w 0
cur_org_tx:     dc.w 0
cur_org_y:      dc.w 0
buf_valid:      dc.w 0,0
buf_org_tx:     dc.w 0,0
buf_org_y:      dc.w 0,0
buf_tx:         dc.w 0,0
buf_ty:         dc.w 0,0
dirty_cnt:      dc.w 0,0
save_ptr:       dc.l 0,0
hud_dirty_cnt:  dc.w 0,0
hud_save_ptr:   dc.l 0,0
buf_hud_drawn:  dc.w 0,0
buf_hud_ic:     dc.w 0,0                ; 1 if "INSERT COIN" was drawn on BUF0/BUF1
buf_hud_x:      dc.w -1,-1
buf_hud_y:      dc.w -1,-1
hud_dirty_mask: dc.w 3
cur_use_hud:    dc.w 0
sprq_cnt:       dc.w 0

spr_buf_x:      dc.w 0
spr_sy:         dc.w 0
spr_w_words:    dc.w 0
spr_stride_w:   dc.w 0
spr_plane_mask: dc.w $000f
spr_h:          dc.w 0
spr_clip_l:     dc.w 0
spr_clip_r:     dc.w 0
spr_xcnt:       dc.w 0
spr_s_start:    dc.w 0
spr_n_reads:    dc.w 0
spr_skew_byte:  dc.b 0
                even
spr_src_ptr:    dc.l 0
spr_mask_ptr:   dc.l 0
spr_dst_addr:   dc.l 0

kbd_dir:        dc.b 0
kbd_btn:        dc.b 0
jag_dir:        dc.b 0
jag_btn:        dc.b 0
joy1_raw:       dc.b 0
kbd2_dir:       dc.b 0
kbd2_btn:       dc.b 0
jag2_dir:       dc.b 0
jag2_btn:       dc.b 0
joy0_raw:       dc.b 0
sys_btn:        dc.b 0
sys_btn_held:   dc.b 0
sys_btn_edge:   dc.b 0
ikbd_rem:       dc.b 0
ikbd_joy_pkt:   dc.b 0
                even

game_mode:      dc.w 0
game_paused:    dc.w 0
cam_x:          dc.w 0
cam_y:          dc.w 0
cam_lock_x:     dc.w 0
wave_idx:       dc.w 0
wave_active:    dc.w 0
w4_boss_pending: dc.w 0
mission_time:   dc.w 99
time_tick:      dc.w 50
hitstop_frames: dc.w 0
eu_swapped:     dc.w 0

; --- Contiguous 68-byte (17-long) Dual-Player Context Blocks (p1_* / p2_*) ---
; Outside player_update_all/player_draw_all/enemies_update/weapons_update:
;   p1_* = Billy Lee (P1), p2_* = Jimmy Lee (P2).
; Swap via player_swap_ctx to run identical combat/render/weapon code on either brother!
                even
p1_block_start:
p1_dir:         dc.b 0                  ; +0
p1_btn_held:    dc.b 0                  ; +1
p1_btn_edge:    dc.b 0                  ; +2
p1_tap_dir:     dc.b 0                  ; +3
p1_prev_dir:    dc.b 0                  ; +4
p1_pad0:        dc.b 0                  ; +5
p1_active:      dc.w 1                  ; +6
p1_id:          dc.w 0                  ; +8  (0=Billy, 1=Jimmy)
p1_remap:       dc.w 0                  ; +10 (0=Billy, SPR_REMAP_JIMMY=Jimmy)
p1_x:           dc.w 0                  ; +12
p1_y:           dc.w 0                  ; +14
p1_sub_x:       dc.w 0                  ; +16
p1_sub_y:       dc.w 0                  ; +18
p1_z:           dc.w 0                  ; +20
p1_vx:          dc.w 0                  ; +22
p1_vz:          dc.w 0                  ; +24
p1_hp:          dc.w 100                ; +26
p1_state:       dc.w 0                  ; +28
p1_facing:      dc.w 0                  ; +30
p1_timer:       dc.w 0                  ; +32
p1_anim:        dc.w 0                  ; +34
p1_combo:       dc.w 0                  ; +36
p1_kick_combo:  dc.w 0                  ; +38
p1_knee_cnt:    dc.w 0                  ; +40
p1_grab_slot:   dc.w -1                 ; +42
p1_pick_slot:   dc.w -1                 ; +44
p1_invuln:      dc.w 0                  ; +46
p1_swing_id:    dc.w 0                  ; +48
p1_turn_grace:  dc.w 0                  ; +50
p1_tap_timer:   dc.w 0                  ; +52
p1_on_ledge:    dc.w 0                  ; +54
p1_weapon:      dc.w 0                  ; +56
p1_weapon_uses: dc.w 0                  ; +58
p1_lives:       dc.w 2                  ; +60
p1_hit_id:      dc.w -1                 ; +62
p1_score:       dc.l 0                  ; +64
p1_elev:        dc.w 0                  ; +68 (3D ground elevation Z)
p1_prev_y:      dc.w 0                  ; +70 (last synced p1_y for auto-infer)
p1_climb_top:   dc.w 0                  ; +72 (target top Z while climbing)
p1_climb_type:  dc.w 0                  ; +74 (1=ladder, 2=fence, 3=cliff)
p1_block_end:

p2_block_start:
p2_dir:         dc.b 0                  ; +0
p2_btn_held:    dc.b 0                  ; +1
p2_btn_edge:    dc.b 0                  ; +2
p2_tap_dir:     dc.b 0                  ; +3
p2_prev_dir:    dc.b 0                  ; +4
p2_pad0:        dc.b 0                  ; +5
p2_active:      dc.w 0                  ; +6
p2_id:          dc.w 1                  ; +8  (1=Jimmy)
p2_remap:       dc.w SPR_REMAP_JIMMY    ; +10
p2_x:           dc.w 0                  ; +12
p2_y:           dc.w 0                  ; +14
p2_sub_x:       dc.w 0                  ; +16
p2_sub_y:       dc.w 0                  ; +18
p2_z:           dc.w 0                  ; +20
p2_vx:          dc.w 0                  ; +22
p2_vz:          dc.w 0                  ; +24
p2_hp:          dc.w 0                  ; +26
p2_state:       dc.w 0                  ; +28
p2_facing:      dc.w 0                  ; +30
p2_timer:       dc.w 0                  ; +32
p2_anim:        dc.w 0                  ; +34
p2_combo:       dc.w 0                  ; +36
p2_kick_combo:  dc.w 0                  ; +38
p2_knee_cnt:    dc.w 0                  ; +40
p2_grab_slot:   dc.w -1                 ; +42
p2_pick_slot:   dc.w -1                 ; +44
p2_invuln:      dc.w 0                  ; +46
p2_swing_id:    dc.w 0                  ; +48
p2_turn_grace:  dc.w 0                  ; +50
p2_tap_timer:   dc.w 0                  ; +52
p2_on_ledge:    dc.w 0                  ; +54
p2_weapon:      dc.w 0                  ; +56
p2_weapon_uses: dc.w 0                  ; +58
p2_lives:       dc.w 0                  ; +60
p2_hit_id:      dc.w -1                 ; +62
p2_score:       dc.l 0                  ; +64
p2_elev:        dc.w 0                  ; +68
p2_prev_y:      dc.w 0                  ; +70
p2_climb_top:   dc.w 0                  ; +72
p2_climb_type:  dc.w 0                  ; +74
p2_block_end:

door_anim_timer: dc.w 0
wall_anim_timer: dc.w 0
intro_timer:    dc.w 0
banner_type:    dc.w 0
banner_timer:   dc.w 0
end_timer:      dc.w 0
clear_tally_done: dc.w 0
wp_grav_tick:   dc.w 0
hi_score:       dc.l 20000
credits:        dc.w 2                  ; start with 2 credits so P2 can drop in immediately!
spark_x:        dc.w 0
spark_y:        dc.w 0
spark_timer:    dc.w 0


        include "combat.s"
        include "enemy.s"
        include "game.s"
        include "col3d.s"
        include "col3d_data.inc"

                bss
dstack0:        ds.b DIRTY_MAX*12
dstack1:        ds.b DIRTY_MAX*12
hud_dstack0:    ds.b 16*12
hud_dstack1:    ds.b 16*12
sprq_buf:       ds.b SPRQ_MAX*8
enemies:        ds.b MAX_ENEMIES*EN_SIZE
en_elev:        ds.w MAX_ENEMIES        ; 3D ground elevation Z per enemy slot
en_prev_y:      ds.w MAX_ENEMIES        ; last synced EN_Y per enemy slot
en_seek_wpn:    ds.w MAX_ENEMIES        ; target weapons[] slot during AI Mode 3 (-1=none)
en_target:      ds.w MAX_ENEMIES        ; target player id (0=Billy, 1=Jimmy)
weapons:        ds.b MAX_WEAPONS*WP_SIZE
door_saved_tiles: ds.w 16
wall_saved_tiles: ds.w 24
garage_saved_tiles: ds.w 30
banner_mask_buf: ds.b 640               ; 1-plane transparent mask for 160x32 arcade text overlay
