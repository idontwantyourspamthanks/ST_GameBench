; ============================================================================
; Double Dragon Arcade (Native 68k Atari STE) — Torus-Linear Blitter Engine
;   - 320x184 pixel-smooth HSCROLL tilemap (incremental column updates!)
;   - Pre-baked 1-plane masked 1:1 sprite renderer (zero runtime masking/remap!)
;   - Reverse dirty-rect background restore (strict non-HOG blt_go_nh)
;   - Crisp dirty-checked 16-line arcade top HUD (HUD_BUF)
; ============================================================================

; Parse m1_map.bin 6-word header & populate map_data_ptr, dynamic dimensions, ty_mul_w & patch pointers
render_parse_map_hdr:
        movea.l m1_map_ptr(pc),a0
        move.w  (a0)+,d0                ; map_w_tiles
        move.w  d0,map_w_tiles
        move.w  (a0)+,d1                ; map_h_tiles
        move.w  d1,map_h_tiles
        move.w  (a0)+,map_tile_cnt
        move.w  (a0)+,wall_patch_cnt
        move.w  (a0)+,door_patch_cnt
        move.w  (a0)+,garage_patch_cnt
        move.l  a0,map_data_ptr

        ; Dynamic pixel dimensions & camera/walk limits
        move.w  d0,d2
        lsl.w   #4,d2
        move.w  d2,map_w_px
        subi.w  #22,d2
        move.w  d2,walk_max_x
        move.w  d1,d2
        lsl.w   #4,d2
        move.w  d2,map_h_px
        subi.w  #PLAY_H,d2
        bpl.s   .rpm_cy
        moveq   #0,d2
.rpm_cy:
        move.w  d2,cam_y_max

        ; Populate dynamic ty_mul_w[0..39] (zero mulu in blit_tile_xy & cleanse_hud_rect!)
        lea     ty_mul_w,a1
        moveq   #0,d2
        moveq   #39,d3
.rpm_mw:
        move.w  d2,(a1)+
        add.w   d0,d2
        dbra    d3,.rpm_mw

        mulu.w  d1,d0
        add.l   d0,d0
        adda.l  d0,a0
        move.l  a0,wall_patch_ptr
        move.w  wall_patch_cnt(pc),d0
        mulu.w  #6,d0
        adda.l  d0,a0
        move.l  a0,door_patch_ptr
        move.w  door_patch_cnt(pc),d0
        mulu.w  #6,d0
        adda.l  d0,a0
        move.l  a0,garage_patch_ptr
        rts

; Initialize tilemap pointers & draw full visible grid into BUF0 and BUF1
render_init_map:
        movem.l d0-d7/a0-a6,-(a7)
        bsr.w   render_parse_map_hdr

        ; Clear dirty stacks & buffer flags
        clr.w   dirty_cnt
        clr.w   dirty_cnt+2
        clr.w   hud_dirty_cnt
        clr.w   hud_dirty_cnt+2
        clr.w   buf_hud_drawn
        clr.w   buf_hud_drawn+2
        clr.w   buf_hud_ic
        clr.w   buf_hud_ic+2
        move.w  #-1,remap_jimmy_id
        move.w  #-1,remap_wroper_id
        move.w  #3,hud_dirty_mask
        clr.w   cur_use_hud
        clr.w   buf_valid
        clr.w   buf_valid+2
        move.l  save0_ptr(pc),save_ptr
        move.l  save1_ptr(pc),save_ptr+4
        move.l  hud_save0_ptr(pc),hud_save_ptr
        move.l  hud_save1_ptr(pc),hud_save_ptr+4
        clr.w   back_buf_idx
        clr.w   flip_pend
        clr.w   flip_req
        clr.w   flip_armed
        clr.w   wall_dirty_mask
        clr.w   door_dirty_mask
        clr.w   wall_broken
        clr.w   door_opened
        move.b  #$ff,hud_dirty_flag

        ; Draw initial view (cam_x, cam_y) into BUF1 then BUF0
        ; so back_buf_idx=0 and back_disp_addr points to BUF0 for initial frame!
        move.w  cam_x(pc),d2
        move.w  cam_y(pc),d3
        move.w  #1,back_buf_idx
        bsr.w   render_update_scroll
        move.w  cam_x(pc),d2
        move.w  cam_y(pc),d3
        move.w  #0,back_buf_idx
        bsr.w   render_update_scroll
        move.l  back_disp_addr(pc),front_disp_addr
        move.b  back_fine_x(pc),front_fine_x
        move.b  back_linewid(pc),front_linewid
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Blit single 16x16 4-plane tile (d5=tx, d6=ty) into a6=BUF_BASE[b]
blit_tile_xy:
        tst.w   d5
        bmi.s   .bt_ret
        cmp.w   map_w_tiles(pc),d5
        bge.s   .bt_ret
        tst.w   d6
        bmi.s   .bt_ret
        cmp.w   map_h_tiles(pc),d6
        bge.s   .bt_ret

        moveq   #0,d0                   ; clear upper word BEFORE add.l d0,d0!
        move.w  d6,d0
        add.w   d0,d0
        lea     ty_mul_w(pc),a0
        move.w  (a0,d0.w),d0            ; ty * map_w_tiles (zero mulu!)
        add.w   d5,d0
        add.l   d0,d0
        movea.l map_data_ptr(pc),a0
        moveq   #0,d2
        move.w  (a0,d0.l),d2
        lsl.l   #7,d2                   ; * 128 B/tile
        movea.l m1_tiles_ptr(pc),a1
        adda.l  d2,a1

        ; dst = a6 + HW_TOP_OFF + (tx - org_tx)*8 + (ty - org_ty)*2816
        move.w  cur_org_y(pc),d1
        asr.w   #4,d1
        move.w  d6,d2
        sub.w   d1,d2                   ; rel_ty (0..15)
        bmi.s   .bt_ret
        cmpi.w  #16,d2
        bge.s   .bt_ret
        move.w  d5,d0
        sub.w   cur_org_tx(pc),d0
        ext.l   d0
        asl.l   #3,d0
        lsl.w   #2,d2
        lea     ty_mul_2816(pc),a2
        add.l   (a2,d2.w),d0
        addi.l  #HW_TOP_OFF,d0
        lea     (a6,d0.l),a2

        move.l  a1,BLT_SADDR.w
        move.l  a2,BLT_DADDR.w
        move.w  #4,BLT_XCNT.w
        move.w  #16,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w         ; inline 64-word HOG (0.064 ms!)
.bt_ret:
        rts

; Apply broken-wall tile patches (Wave 3 Abobo wall break!) into map + both buffers
render_break_wall:
        movem.l d0-d7/a0-a6,-(a7)
        tst.w   wall_broken
        bne.w   .rbw_done
        move.w  #1,wall_broken

        move.w  wall_patch_cnt(pc),d4
        beq.w   .rbw_done
        subq.w  #1,d4
        movea.l wall_patch_ptr(pc),a3
        movea.l map_data_ptr(pc),a4
        lea     wall_saved_tiles,a2
.rbw_lp:
        move.w  (a3)+,d5                ; tx
        move.w  (a3)+,d6                ; ty
        move.w  (a3)+,d7                ; new tile_id
        move.w  d6,d0
        mulu.w  map_w_tiles(pc),d0
        add.w   d5,d0
        add.l   d0,d0
        move.w  (a4,d0.l),(a2)+         ; save original intact-wall tile!
        move.w  d7,(a4,d0.l)            ; patch live map!
        dbra    d4,.rbw_lp

        ; Incremental patch on both BUF0 & BUF1 next render (<=18 tiles -> ZERO hitch!)
        move.w  #3,wall_dirty_mask
.rbw_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Restore original intact Screen 4 brick wall tiles on Mission 1 restart
render_repair_wall:
        movem.l d0-d7/a0-a6,-(a7)
        tst.w   wall_broken
        beq.w   .rrw_done
        clr.w   wall_broken

        move.w  wall_patch_cnt(pc),d4
        beq.w   .rrw_done
        subq.w  #1,d4
        movea.l wall_patch_ptr(pc),a3
        movea.l map_data_ptr(pc),a4
        lea     wall_saved_tiles,a2
.rrw_lp:
        move.w  (a3)+,d5                ; tx
        move.w  (a3)+,d6                ; ty
        addq.l  #2,a3                   ; skip broken tile_id
        move.w  d6,d0
        mulu.w  map_w_tiles(pc),d0
        add.w   d5,d0
        add.l   d0,d0
        move.w  (a2)+,(a4,d0.l)         ; restore intact-wall tile!
        dbra    d4,.rrw_lp

        move.w  #3,wall_dirty_mask
.rrw_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Close Screen 1 corrugated steel garage shutter (pixel-masked tx=1..6, ty=7..11 = 30 tiles)
render_close_garage:
        movem.l d0-d7/a0-a6,-(a7)
        tst.w   garage_closed_rows
        bne.w   .rcg_done
        tst.l   garage_patch_ptr
        bne.s   .rcg_mp
        bsr.w   render_parse_map_hdr
.rcg_mp:
        move.w  garage_patch_cnt(pc),d4
        beq.w   .rcg_done
        subq.w  #1,d4
        movea.l garage_patch_ptr(pc),a3
        movea.l map_data_ptr(pc),a4
        lea     garage_saved_tiles,a2
.rcg_lp:
        move.w  (a3)+,d5                ; tx
        move.w  (a3)+,d6                ; ty
        move.w  (a3)+,d7                ; pixel-masked shutter tile_id
        move.w  d6,d0
        mulu.w  map_w_tiles(pc),d0
        add.w   d5,d0
        add.l   d0,d0
        move.w  (a4,d0.l),(a2)+         ; save original open-garage tile!
        move.w  d7,(a4,d0.l)
        dbra    d4,.rcg_lp
        move.w  #5,garage_closed_rows   ; 5 rows: ty = 7..11
        move.w  #3,garage_dirty_mask
.rcg_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Roll the Screen 1 garage shutter UP by 1 tile row (ty=11 -> 10 -> 9 -> 8 -> 7)
render_open_garage_step:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  garage_closed_rows(pc),d3
        beq.s   .ogs_done
        subq.w  #1,d3
        move.w  d3,garage_closed_rows
        move.w  d3,d6
        addi.w  #7,d6                   ; ty = 7 + row_idx
        lea     garage_saved_tiles,a2
        move.w  d3,d0
        mulu.w  #12,d0                  ; 6 words/row = 12 B/row
        adda.w  d0,a2
        movea.l map_data_ptr(pc),a4
        moveq   #1,d5                   ; tx = 1..6
        moveq   #5,d4
.ogs_c: move.w  d6,d0
        mulu.w  map_w_tiles(pc),d0
        add.w   d5,d0
        add.l   d0,d0
        move.w  (a2)+,(a4,d0.l)
        addq.w  #1,d5
        dbra    d4,.ogs_c
        move.w  #3,garage_dirty_mask
.ogs_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Immediately finish opening the garage shutter (used when skipping intro!)
render_open_garage_all:
.oga:   tst.w   garage_closed_rows
        beq.s   .oga_dn
        bsr.s   render_open_garage_step
        bra.s   .oga
.oga_dn:
        rts

; Apply open-door tile patches (Wave 2 Linda doorway exit!) into map + both buffers
render_open_door:
        movem.l d0-d7/a0-a6,-(a7)
        tst.w   door_opened
        bne.w   .rod_done
        move.w  #1,door_opened

        move.w  door_patch_cnt(pc),d4
        beq.w   .rod_done
        subq.w  #1,d4
        movea.l door_patch_ptr(pc),a3
        movea.l map_data_ptr(pc),a4
        lea     door_saved_tiles,a2
.rod_lp:
        move.w  (a3)+,d5                ; tx
        move.w  (a3)+,d6                ; ty
        move.w  (a3)+,d7                ; new tile_id
        move.w  d6,d0
        mulu.w  map_w_tiles(pc),d0
        add.w   d5,d0
        add.l   d0,d0
        move.w  (a4,d0.l),(a2)+         ; save original closed-door tile!
        move.w  d7,(a4,d0.l)            ; patch live map!
        dbra    d4,.rod_lp

        move.w  #3,door_dirty_mask
.rod_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Restore original closed-door tiles after Linda finishes exiting Wave 2 doorway
render_close_door:
        movem.l d0-d7/a0-a6,-(a7)
        tst.w   door_opened
        beq.w   .rcd_done
        clr.w   door_opened

        move.w  door_patch_cnt(pc),d4
        beq.w   .rcd_done
        subq.w  #1,d4
        movea.l door_patch_ptr(pc),a3
        movea.l map_data_ptr(pc),a4
        lea     door_saved_tiles,a2
.rcd_lp:
        move.w  (a3)+,d5                ; tx
        move.w  (a3)+,d6                ; ty
        addq.l  #2,a3                   ; skip black tile_id
        move.w  d6,d0
        mulu.w  map_w_tiles(pc),d0
        add.w   d5,d0
        add.l   d0,d0
        move.w  (a2)+,(a4,d0.l)         ; restore closed-door tile!
        dbra    d4,.rcd_lp

        move.w  #3,door_dirty_mask
.rcd_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Update torus-linear scroll buffer for back_buf_idx given d2.w=cam_x, d3.w=cam_y
render_update_scroll:
        movem.l d0-d7/a0-a6,-(a7)
        ; Clamp cam_x to [0, MAP_W_PX - PLAY_W]
        tst.w   d2
        bpl.s   .vx_pos
        moveq   #0,d2
.vx_pos:
        move.w  map_w_tiles(pc),d4
        lsl.w   #4,d4
        subi.w  #PLAY_W,d4
        cmp.w   d4,d2
        ble.s   .vx_ok
        move.w  d4,d2
.vx_ok:
        ; Clamp cam_y to [0, cam_y_max]
        tst.w   d3
        bpl.s   .vy_pos
        moveq   #0,d3
.vy_pos:
        cmp.w   cam_y_max(pc),d3
        ble.s   .vy_ok
        move.w  cam_y_max(pc),d3
.vy_ok:
        move.w  d2,cur_view_x
        move.w  d3,cur_view_y

        move.w  d2,d4
        asr.w   #4,d4                   ; view_tx
        andi.w  #15,d2                  ; fine_x (0..15)
        move.b  d2,back_fine_x
        tst.w   d2
        beq.s   .lw8
        move.b  #4,back_linewid
        bra.s   .lw_ok
.lw8:   move.b  #8,back_linewid
.lw_ok:
        move.w  d3,d5
        asr.w   #4,d5                   ; view_ty

        ; Buffer base pointer
        move.w  back_buf_idx(pc),d0
        move.w  d0,d1
        add.w   d1,d1                   ; b*2
        move.w  d1,d2
        add.w   d2,d2                   ; b*4
        lea     buf_ptrs(pc),a0
        movea.l (a0,d2.w),a6

        ; Constant Blitter regs for 16x16 4-plane tile copies
        move.w  #2,BLT_SXINC.w
        move.w  #2,BLT_SYINC.w
        move.w  #2,BLT_DXINC.w
        move.w  #HW_STRIDE-8+2,BLT_DYINC.w
        move.w  #$ffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  #$ffff,BLT_EM3.w
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w
        move.b  #0,BLT_SKEW.w

        ; Check if recenter needed
        lea     buf_valid(pc),a0
        tst.w   (a0,d1.w)
        beq.w   .rc
        lea     buf_org_tx(pc),a0
        move.w  (a0,d1.w),d7
        move.w  d4,d6
        sub.w   d7,d6
        cmpi.w  #120,d6
        bgt.w   .rc
        cmpi.w  #-120,d6
        blt.w   .rc
        lea     buf_tx(pc),a0
        move.w  d4,d6
        sub.w   (a0,d1.w),d6
        cmpi.w  #1,d6
        bgt.w   .rc
        cmpi.w  #-1,d6
        blt.w   .rc

        ; Vertical slack check for 2D torus-linear buffer (window holds 256 px = 56 px Y slack!)
        lea     buf_org_y(pc),a0
        move.w  (a0,d1.w),d6            ; org_y
        move.w  cur_view_y(pc),d0
        sub.w   d6,d0                   ; dy = cur_view_y - org_y
        bmi.w   .rc
        cmpi.w  #56,d0
        bgt.w   .rc

        ; Incremental column update!
        move.w  d7,cur_org_tx
        move.w  d6,cur_org_y
        lea     buf_tx(pc),a0
        move.w  (a0,d1.w),d7            ; old_tx
        cmp.w   d4,d7
        beq.w   .fin
        blt.s   .inc_r
.inc_l: move.w  d4,d7
.il_c:  tst.w   d7
        bmi.w   .fin
        cmp.w   map_w_tiles(pc),d7
        bge.w   .fin
        move.w  cur_org_y(pc),d0
        asr.w   #4,d0                   ; ty_base = org_y >> 4
        add.w   d0,d0
        lea     ty_mul_w(pc),a0
        move.w  (a0,d0.w),d0            ; ty_base * map_w_tiles
        add.w   d7,d0
        add.l   d0,d0
        movea.l map_data_ptr(pc),a0
        adda.l  d0,a0                   ; a0 = &map_data[ty_base][d7]
        move.w  d7,d0
        sub.w   cur_org_tx(pc),d0
        ext.l   d0
        asl.l   #3,d0
        addi.l  #HW_TOP_OFF,d0
        lea     (a6,d0.l),a2            ; a2 = dst col in BUF_BASE[b] at rel_ty=0
        movea.l m1_tiles_ptr(pc),a3
        move.w  map_w_tiles(pc),d5
        add.w   d5,d5                   ; row stride in map_data (bytes)
        move.w  #4,BLT_XCNT.w           ; hoist constant XCNT outside loop
        moveq   #15,d3                  ; full 16 rows (256 px window)
.il_r:  moveq   #0,d0
        move.w  (a0),d0
        lsl.l   #7,d0                   ; * 128 B/tile
        lea     (a3,d0.l),a1
        move.l  a1,BLT_SADDR.w
        move.l  a2,BLT_DADDR.w
        move.w  #16,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w         ; inline 64-word HOG (0.064 ms!)
        adda.w  d5,a0
        lea     2816(a2),a2
        dbra    d3,.il_r
        bra.w   .fin
.inc_r: move.w  d4,d7
        addi.w  #20,d7                  ; rightmost entering column
        bra.w   .il_c

.rc:    lea     buf_valid(pc),a0
        move.w  #1,(a0,d1.w)
        move.w  back_buf_idx(pc),d7
        move.w  wall_dirty_mask(pc),d6
        bclr    d7,d6
        move.w  d6,wall_dirty_mask
        move.w  door_dirty_mask(pc),d6
        bclr    d7,d6
        move.w  d6,door_dirty_mask
        move.w  garage_dirty_mask(pc),d6
        bclr    d7,d6
        move.w  d6,garage_dirty_mask
        lea     buf_hud_drawn(pc),a0
        clr.w   (a0,d1.w)
        lea     buf_hud_ic(pc),a0
        clr.w   (a0,d1.w)
        lea     hud_dirty_cnt(pc),a0
        clr.w   (a0,d1.w)
        lea     hud_sbuf_ptrs(pc),a0
        lea     hud_save_ptr(pc),a1
        move.l  (a0,d2.w),(a1,d2.w)
        lea     buf_org_tx(pc),a0
        move.w  d4,(a0,d1.w)
        move.w  d4,cur_org_tx
        ; Center 256px window around cur_view_y with ~24px slack above & below!
        move.w  cur_view_y(pc),d6
        subi.w  #24,d6
        bpl.s   .rc_yp
        moveq   #0,d6
.rc_yp: asr.w   #4,d6                   ; new_org_ty
        move.w  map_h_tiles(pc),d0
        subi.w  #16,d0
        bpl.s   .rc_ym
        moveq   #0,d0
.rc_ym: cmp.w   d0,d6
        ble.s   .rc_yk
        move.w  d0,d6
.rc_yk: move.w  d6,d0
        lsl.w   #4,d0                   ; new_org_y = new_org_ty * 16
        lea     buf_org_y(pc),a0
        move.w  d0,(a0,d1.w)
        move.w  d0,cur_org_y

        move.w  #15,d3                  ; 16 tile rows: d6 = new_org_ty .. new_org_ty + 15
.rc_r:  move.w  d4,d7
        move.w  #20,d0                  ; 21 cols (336 px >= 320 + fine_x)
.rc_c:  movem.w d0/d3-d7,-(a7)
        move.w  d7,d5
        bsr.w   blit_tile_xy
        movem.w (a7)+,d0/d3-d7
        addq.w  #1,d7
        dbra    d0,.rc_c
        addq.w  #1,d6
        dbra    d3,.rc_r

.fin:   ; Apply any pending incremental door/wall tile patches on back_buf_idx (12..15 tiles -> 0 hitch!)
        move.w  back_buf_idx(pc),d0
        move.w  door_dirty_mask(pc),d1
        btst    d0,d1
        beq.s   .fin_w
        bclr    d0,d1
        move.w  d1,door_dirty_mask
        move.w  door_patch_cnt(pc),d3
        beq.s   .fin_w
        subq.w  #1,d3
        movea.l door_patch_ptr(pc),a3
.fin_dl:
        move.w  (a3)+,d5                ; tx
        move.w  (a3)+,d6                ; ty
        addq.l  #2,a3                   ; skip tile_id (read live from map_data_ptr!)
        move.w  d5,d7
        sub.w   d4,d7
        bmi.s   .fin_dn
        cmpi.w  #20,d7
        bgt.s   .fin_dn
        movem.w d0/d3-d4,-(a7)
        bsr.w   blit_tile_xy
        movem.w (a7)+,d0/d3-d4
.fin_dn:
        dbra    d3,.fin_dl
.fin_w:
        move.w  wall_dirty_mask(pc),d1
        btst    d0,d1
        beq.s   .fin_g
        bclr    d0,d1
        move.w  d1,wall_dirty_mask
        move.w  wall_patch_cnt(pc),d3
        beq.s   .fin_g
        subq.w  #1,d3
        movea.l wall_patch_ptr(pc),a3
.fin_wl:
        move.w  (a3)+,d5                ; tx
        move.w  (a3)+,d6                ; ty
        addq.l  #2,a3
        move.w  d5,d7
        sub.w   d4,d7
        bmi.s   .fin_wn
        cmpi.w  #20,d7
        bgt.s   .fin_wn
        movem.w d0/d3-d4,-(a7)
        bsr.w   blit_tile_xy
        movem.w (a7)+,d0/d3-d4
.fin_wn:
        dbra    d3,.fin_wl
.fin_g:
        move.w  garage_dirty_mask(pc),d1
        btst    d0,d1
        beq.s   .fin_st
        bclr    d0,d1
        move.w  d1,garage_dirty_mask
        cmpi.w  #6,d4                   ; only blit if Screen 1 garage is on screen!
        bgt.s   .fin_st
        moveq   #7,d6
        moveq   #4,d3                   ; 5 rows: ty = 7..11
.fin_gr:
        moveq   #1,d5
        moveq   #5,d7                   ; 6 cols: tx = 1..6
.fin_gc:
        movem.w d0/d3-d7,-(a7)
        bsr.w   blit_tile_xy
        movem.w (a7)+,d0/d3-d7
        addq.w  #1,d5
        dbra    d7,.fin_gc
        addq.w  #1,d6
        dbra    d3,.fin_gr
.fin_st:
        move.w  back_buf_idx(pc),d1
        add.w   d1,d1
        lea     buf_tx(pc),a0
        move.w  d4,(a0,d1.w)
        lea     buf_ty(pc),a0
        move.w  cur_view_y(pc),d5
        asr.w   #4,d5
        move.w  d5,(a0,d1.w)

        ; Compute back_disp_addr = BUF_BASE + HW_TOP_OFF + (view_tx - org_tx)*8 + (view_y - org_y)*HW_STRIDE
        move.w  d4,d0
        sub.w   cur_org_tx(pc),d0
        ext.l   d0
        asl.l   #3,d0
        move.w  cur_view_y(pc),d2
        sub.w   cur_org_y(pc),d2
        muls.w  #HW_STRIDE,d2
        add.l   d2,d0
        addi.l  #HW_TOP_OFF,d0
        lea     (a6,d0.l),a5
        move.l  a5,back_disp_addr
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Restore saved background strips in reverse order on back_buf_idx
render_restore_dirty:
        movem.l d0-d5/a0-a3,-(a7)
        move.w  back_buf_idx(pc),d0
        move.w  d0,d1
        add.w   d1,d1
        lea     dirty_cnt(pc),a0
        move.w  (a0,d1.w),d2
        beq.w   .rd_rst
        clr.w   (a0,d1.w)

        add.w   d1,d1
        lea     dstack_ptrs(pc),a3
        movea.l (a3,d1.w),a3
        move.w  d2,d3
        mulu.w  #12,d3
        adda.w  d3,a3

        move.w  #$ffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  #$ffff,BLT_EM3.w
        move.w  #2,BLT_SXINC.w
        move.w  #2,BLT_SYINC.w
        move.w  #2,BLT_DXINC.w
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w
        move.b  #0,BLT_SKEW.w

        subq.w  #1,d2
.rd_lp: lea     -12(a3),a3
        move.l  (a3),BLT_DADDR.w
        move.l  4(a3),BLT_SADDR.w
        move.w  8(a3),d4                ; x_words
        move.w  10(a3),d5               ; y_lines
        move.w  #HW_STRIDE+2,d3
        sub.w   d4,d3
        sub.w   d4,d3
        move.w  d3,BLT_DYINC.w
        move.w  d4,BLT_XCNT.w
        bsr.w   blt_go_safe_y           ; <=16-line HOG bursts (<=0.256 ms IKBD safe, 2x faster!)
        dbra    d2,.rd_lp

.rd_rst:
        move.w  back_buf_idx(pc),d0
        lsl.w   #2,d0
        lea     sbuf_ptrs(pc),a0
        lea     save_ptr(pc),a1
        move.l  (a0,d0.w),(a1,d0.w)
        movem.l (a7)+,d0-d5/a0-a3
        rts

; Queue a sprite for Y-sorted drawing this frame
; In: d0.w=spr_id, d1.w=world_x, d2.w=world_y, d3.w=world_z
render_queue_sprite:
        movem.l d4/a0,-(a7)
        move.w  sprq_cnt(pc),d4
        cmpi.w  #SPRQ_MAX,d4
        bge.s   .rq_ret
        addq.w  #1,sprq_cnt
        lsl.w   #3,d4
        lea     sprq_buf,a0
        adda.w  d4,a0
        move.w  d2,(a0)+                ; sort_y (world ground Y)
        move.w  d0,(a0)+                ; spr_id
        move.w  d1,(a0)+                ; world_x
        sub.w   d3,d2                   ; screen_world_y = world_y - z
        move.w  d2,(a0)+                ; draw_y
.rq_ret:
        movem.l (a7)+,d4/a0
        rts

; Insertion-sort queued sprites by sort_y ascending and draw via Blitter
render_flush_sprites:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  sprq_cnt(pc),d7
        beq.w   .rf_done
        clr.w   sprq_cnt

        ; Insertion sort 8-byte entries by word 0 (sort_y)
        cmpi.w  #1,d7
        bls.s   .rf_draw
        moveq   #1,d1
.rs_out:
        cmp.w   d7,d1
        bge.s   .rf_draw
        lea     sprq_buf,a0
        move.w  d1,d2
        lsl.w   #3,d2
        adda.w  d2,a0
        move.l  (a0),d4
        move.l  4(a0),d5
        move.w  d1,d3
.rs_in: tst.w   d3
        ble.s   .rs_put
        swap    d4                      ; compare high word (sort_y), not low word (spr_id)!
        cmp.w   -8(a0),d4
        bge.s   .rs_put_sw
        swap    d4
        move.l  -8(a0),(a0)
        move.l  -4(a0),4(a0)
        subq.l  #8,a0
        subq.w  #1,d3
        bra.s   .rs_in
.rs_put_sw:
        swap    d4
.rs_put:
        move.l  d4,(a0)
        move.l  d5,4(a0)
        addq.w  #1,d1
        bra.s   .rs_out

.rf_draw:
        lea     sprq_buf,a5
        subq.w  #1,d7
.rf_lp: move.w  2(a5),d0                ; spr_id
        move.w  4(a5),d1                ; world_x
        move.w  6(a5),d2                ; draw_y
        addq.l  #8,a5
        move.w  d7,-(a7)
        move.l  a5,-(a7)
        bsr.w   draw_sprite_1to1
        movea.l (a7)+,a5
        move.w  (a7)+,d7
        dbra    d7,.rf_lp
.rf_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Draw single pre-baked, pre-masked 1:1 sprite via STE Blitter
; Supports dual sprite banks (bit 15 = 0: CORE_SPR, bit 15 = 1: M1_SPR)
; and optional lossless 68k bitplane palette remapping (bits 14..12 = SPR_REMAP_*)
; In: d0.w=spr_id (bank | remap | local_idx), d1.w=world_x, d2.w=draw_y
draw_sprite_1to1:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  d0,d4                   ; save raw spr_id (bank + remap + local_idx)
        movea.l core_spr_ptr(pc),a0
        tst.w   d4                      ; bit 15 = SPR_BANK_M1?
        bpl.s   .ds_b0
        movea.l m1_spr_ptr(pc),a0
.ds_b0: andi.w  #SPR_ID_MASK,d0
        cmp.w   (a0),d0                 ; bounds check vs bank count
        bhs.s   .ds_oob
        lsl.w   #4,d0                   ; 16 B descriptor
        lea     4(a0,d0.w),a1
        move.w  (a1)+,d5                ; w_words (1..4)
        move.w  (a1)+,d3                ; h_lines
        move.w  (a1)+,d6                ; x_off (signed)
        move.w  (a1)+,d7                ; y_off (signed)
        move.l  (a1)+,d0                ; mask_off
        lea     (a0,d0.l),a4            ; a4 = mask_ptr
        move.l  (a1)+,d0                ; data_off
        lea     (a0,d0.l),a0            ; a0 = data_ptr

        ; Optional 68k bitplane palette remap into 2-slot cache (0 overhead when remap=0!)
        move.w  d4,-(a7)                ; preserve raw spr_id for GO arrow check
        move.w  d4,d0                   ; pass full raw spr_id as cache tag
        andi.w  #SPR_REMAP_MASK,d4
        beq.s   .ds_nr
        bsr.s   remap_sprite_planes     ; a0=src -> a0=cached remap buf (preserves d1-d3,d5-d7,a4)
.ds_nr: move.w  (a7)+,d4

        ; Screen coords relative to camera
        add.w   d6,d1
        sub.w   cur_view_x(pc),d1       ; sx
        add.w   d7,d2
        sub.w   cur_view_y(pc),d2       ; sy
        move.w  d1,d0
        move.w  d2,d1
        move.w  d5,d2                   ; d0=sx, d1=sy, d2=w_words, d3=h_lines
        move.w  d5,spr_stride_w
        moveq   #$000f,d5
        cmpi.w  #SPR_GO_ARROW,d4
        bne.s   .ds_pm
        moveq   #$0009,d5               ; GO arrow uses only colors 1 & 8 (planes 0 & 3 -> 2x faster!)
.ds_pm: move.w  d5,spr_plane_mask
        bra.w   draw_raw_masked_inner
.ds_oob:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Lossless 68000 bitplane palette remapper with 2-slot cache (Jimmy & White Roper, 3,072 B each)
; In:  a0=src planar data, d0.w=raw spr_id (cache tag), d4.w=SPR_REMAP_*, d5.w=w_words, d3.w=h_lines
; Out: a0=cached remap buffer (preserves d1-d3, d5-d7, a4)
remap_sprite_planes:
        movem.l d0-d7/a1,-(a7)
        cmpi.w  #SPR_REMAP_JIMMY,d4
        bne.s   .rm_chk_r
        cmp.w   remap_jimmy_id(pc),d0
        beq.w   .rmj_hit                ; cache hit -> ZERO CPU remap work!
        move.w  d5,d7
        mulu.w  d3,d7                   ; total 4-plane word-groups (max 300 in M1)
        beq.w   .rmj_hit
        cmpi.w  #384,d7                 ; guard 3,072 B cache buffer (384 * 8 B)
        bls.s   .rmj_sz
        move.w  #384,d7
.rmj_sz:
        move.w  d0,remap_jimmy_id
        subq.w  #1,d7
        movea.l spr_remap_ptr(pc),a1
        bra.w   .rmj_lp
.rm_chk_r:
        cmpi.w  #SPR_REMAP_WROPER,d4
        bne.s   .rm_chk_f
        cmp.w   remap_wroper_id(pc),d0
        beq.w   .rmr_hit                ; cache hit -> ZERO CPU remap work!
        move.w  d5,d7
        mulu.w  d3,d7
        beq.w   .rmr_hit
        cmpi.w  #384,d7
        bls.s   .rmr_sz
        move.w  #384,d7
.rmr_sz:
        move.w  d0,remap_wroper_id
        subq.w  #1,d7
        movea.l spr_remap2_ptr(pc),a1
        bra.w   .rmr_lp
.rm_chk_f:
        cmpi.w  #SPR_REMAP_JEFF,d4
        bne.s   .rm_chk_g
        cmp.w   remap_wroper_id(pc),d0
        beq.w   .rmr_hit                ; shares slot 2 cache (tag includes SPR_REMAP_JEFF!)
        move.w  d5,d7
        mulu.w  d3,d7
        beq.w   .rmr_hit
        cmpi.w  #384,d7
        bls.s   .rmf_sz
        move.w  #384,d7
.rmf_sz:
        move.w  d0,remap_wroper_id
        subq.w  #1,d7
        movea.l spr_remap2_ptr(pc),a1
        bra.w   .rmf_lp
.rm_chk_g:
        cmpi.w  #SPR_REMAP_GABOBO,d4
        bne.w   .rm_pass
        cmp.w   remap_wroper_id(pc),d0
        beq.w   .rmr_hit                ; shares slot 2 cache (tag includes SPR_REMAP_GABOBO!)
        move.w  d5,d7
        mulu.w  d3,d7
        beq.w   .rmr_hit
        cmpi.w  #384,d7
        bls.s   .rmg_sz
        move.w  #384,d7
.rmg_sz:
        move.w  d0,remap_wroper_id
        subq.w  #1,d7
        movea.l spr_remap2_ptr(pc),a1

; REMAP_GABOBO: {5: 14, 6: 15, 7: 15} (iconic arcade emerald-green Abobo on Bald Tan base!)
.rmg_lp:
        movem.w (a0)+,d0-d3
        move.w  d0,d4
        or.w    d1,d4
        or.w    d2,d4
        or.w    d3,d4
        beq.s   .rmg_z
        ; d6 = m_base = ~d3 & d2
        move.w  d3,d6
        not.w   d6
        and.w   d2,d6
        ; d4 = m_5 = m_base & ~d1 & d0
        move.w  d1,d4
        not.w   d4
        and.w   d6,d4
        and.w   d0,d4
        ; d5 = m_6 = m_base & d1 & ~d0
        move.w  d0,d5
        not.w   d5
        and.w   d6,d5
        and.w   d1,d5
        ; d6 = m_skin = m_base & (d1 | d0) (preserve d7 loop counter!)
        move.w  d7,-(a7)
        move.w  d0,d7
        or.w    d1,d7
        and.w   d7,d6
        move.w  (a7)+,d7
        eor.w   d6,d3                   ; d3 ^= m_skin (5/6/7 -> 13/14/15 base)
        eor.w   d4,d1                   ; d1 ^= m_5
        eor.w   d4,d0                   ; d0 ^= m_5
        eor.w   d5,d0                   ; d0 ^= m_6
        movem.w d0-d3,(a1)
        addq.l  #8,a1
        dbra    d7,.rmg_lp
        bra.w   .rmr_hit
.rmg_z: clr.l   (a1)+
        clr.l   (a1)+
        dbra    d7,.rmg_lp
        bra.w   .rmr_hit

; REMAP_JEFF: {8: 7, 12: 15, 13: 14} (brown hair, emerald-green vest/pants on Billy base!)
.rmf_lp:
        movem.w (a0)+,d0-d3
        move.w  d0,d4
        or.w    d1,d4
        or.w    d2,d4
        or.w    d3,d4
        beq.s   .rmf_z
        ; d6 = m8 = d3 & ~(d2 | d1 | d0)
        move.w  d2,d6
        or.w    d1,d6
        or.w    d0,d6
        not.w   d6
        and.w   d3,d6
        ; d4 = m12_13 = d3 & d2 & ~d1
        move.w  d1,d4
        not.w   d4
        and.w   d2,d4
        and.w   d3,d4
        ; Disjoint flips: 8->7 (d3,d2,d1,d0), 12->15 (d1,d0), 13->14 (d1,d0)
        eor.w   d6,d0
        eor.w   d4,d0
        eor.w   d6,d1
        eor.w   d4,d1
        eor.w   d6,d2
        eor.w   d6,d3
        movem.w d0-d3,(a1)
        addq.l  #8,a1
        dbra    d7,.rmf_lp
        bra.w   .rmr_hit
.rmf_z: clr.l   (a1)+
        clr.l   (a1)+
        dbra    d7,.rmf_lp
        bra.w   .rmr_hit

; REMAP_JIMMY: {8: 7, 12: 10, 13: 9} (exact 16-color bijection verified!)
.rmj_lp:
        movem.w (a0)+,d0-d3
        move.w  d0,d4
        or.w    d1,d4
        or.w    d2,d4
        or.w    d3,d4
        beq.s   .rmj_z
        ; d6 = m8 = d3 & ~(d2 | d1 | d0)
        move.w  d2,d6
        or.w    d1,d6
        or.w    d0,d6
        not.w   d6
        and.w   d3,d6
        ; d4 = m12_13 = d3 & d2 & ~d1
        move.w  d1,d4
        not.w   d4
        and.w   d2,d4
        and.w   d3,d4
        ; d5 = m12 = m12_13 & ~d0
        move.w  d0,d5
        not.w   d5
        and.w   d4,d5
        ; Apply disjoint flips: 8->7 (all 4), 12->10 (d2,d1), 13->9 (d2)
        eor.w   d6,d0
        eor.w   d6,d1
        eor.w   d5,d1
        eor.w   d6,d2
        eor.w   d4,d2
        eor.w   d6,d3
        movem.w d0-d3,(a1)
        addq.l  #8,a1
        dbra    d7,.rmj_lp
        bra.s   .rmj_hit
.rmj_z: clr.l   (a1)+
        clr.l   (a1)+
        dbra    d7,.rmj_lp
.rmj_hit:
        movea.l spr_remap_ptr(pc),a0
        movem.l (a7)+,d0-d7/a1
        rts

; REMAP_WROPER: {6: 5, 7: 6, 10: 7, 12: 4, 13: 4} (exact 16-color staged map verified!)
.rmr_lp:
        movem.w (a0)+,d0-d3
        move.w  d0,d4
        or.w    d1,d4
        or.w    d2,d4
        or.w    d3,d4
        beq.s   .rmr_z
        ; Step 1: {12,13} -> 4 (no collision with {6,7,10})
        move.w  d1,d4
        not.w   d4
        and.w   d2,d4
        and.w   d3,d4                   ; d4 = m12_13
        move.w  d4,d5
        and.w   d0,d5                   ; d5 = m13
        eor.w   d4,d3
        eor.w   d5,d0
        ; Step 2: 6->5, 7->6 (no collision with 10)
        move.w  d3,d4
        not.w   d4
        and.w   d2,d4
        and.w   d1,d4                   ; d4 = m6_7
        move.w  d0,d5
        not.w   d5
        and.w   d4,d5                   ; d5 = m6
        eor.w   d4,d0
        eor.w   d5,d1
        ; Step 3: 10 -> 7
        move.w  d2,d4
        or.w    d0,d4
        not.w   d4
        and.w   d1,d4
        and.w   d3,d4                   ; d4 = m10
        eor.w   d4,d0
        eor.w   d4,d2
        eor.w   d4,d3
        movem.w d0-d3,(a1)
        addq.l  #8,a1
        dbra    d7,.rmr_lp
        bra.s   .rmr_hit
.rmr_z: clr.l   (a1)+
        clr.l   (a1)+
        dbra    d7,.rmr_lp
.rmr_hit:
        movea.l spr_remap2_ptr(pc),a0
.rm_pass:
        movem.l (a7)+,d0-d7/a1
        rts

; Blit arbitrary pre-masked 4-plane sub-rect onto back buffer with automatic dirty-rect save!
; In: d0.w=sx, d1.w=sy, d2.w=w_words, d3.w=h_lines, d4.w=src_stride_w, d5.w=plane_mask, a0=data_ptr, a4=mask_ptr
draw_raw_masked:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  d4,spr_stride_w
        move.w  d5,spr_plane_mask
draw_raw_masked_inner:

        ; Vertical clip to [0, PLAY_H)
        tst.w   d1
        bpl.s   .dy_ok
        add.w   d1,d3
        ble.w   .ds_done
        neg.w   d1                      ; skip_rows
        move.w  spr_stride_w(pc),d4
        add.w   d4,d4                   ; mask_row_b = stride_w * 2
        move.w  d1,d5
        mulu.w  d4,d5
        adda.l  d5,a4                   ; advance mask_ptr
        lsl.w   #2,d4                   ; data_row_b = stride_w * 8
        mulu.w  d4,d1
        adda.l  d1,a0                   ; advance data_ptr
        moveq   #0,d1
        bra.s   .dy_bot
.dy_ok: cmpi.w  #PLAY_H,d1
        bge.w   .ds_done
.dy_bot:
        move.w  d1,d4
        add.w   d3,d4
        cmpi.w  #PLAY_H,d4
        ble.s   .dy_fin
        move.w  #PLAY_H,d3
        sub.w   d1,d3
        ble.w   .ds_done
.dy_fin:
        ; Horizontal clip in buffer coords [vis_L, vis_R)
        moveq   #0,d4
        move.b  back_fine_x(pc),d4      ; vis_L
        add.w   d4,d0                   ; buf_x = sx + fine_x
        move.w  d4,d5
        addi.w  #PLAY_W,d5              ; vis_R = vis_L + 320
        move.w  d2,d7
        lsl.w   #4,d7
        add.w   d0,d7                   ; spr_R
        move.w  d0,spr_clip_l
        cmp.w   d4,d0
        bge.s   .dc_l
        move.w  d4,spr_clip_l
.dc_l:  move.w  d7,spr_clip_r
        cmp.w   d5,d7
        ble.s   .dc_r
        move.w  d5,spr_clip_r
.dc_r:  move.w  spr_clip_r(pc),d4
        sub.w   spr_clip_l(pc),d4
        ble.w   .ds_done

        move.w  d0,spr_buf_x
        move.w  d1,spr_sy
        move.w  d2,spr_w_words
        move.w  d3,spr_h
        move.l  a0,spr_src_ptr
        move.l  a4,spr_mask_ptr

        ; Destination word span [d_first .. d_last]
        move.w  spr_clip_l(pc),d4
        asr.w   #4,d4
        move.w  spr_clip_r(pc),d5
        subq.w  #1,d5
        asr.w   #4,d5
        move.w  d5,d7
        sub.w   d4,d7
        addq.w  #1,d7                   ; xcnt
        move.w  d7,spr_xcnt

        ; Endmasks
        move.w  spr_clip_l(pc),d0
        andi.w  #15,d0
        move.l  #$0000ffff,d1
        lsr.w   d0,d1
        move.w  spr_clip_r(pc),d0
        subq.w  #1,d0
        andi.w  #15,d0
        moveq   #15,d2
        sub.w   d0,d2
        move.w  #$ffff,d0
        lsl.w   d2,d0
        cmpi.w  #1,d7
        bne.s   .dem_m
        and.w   d0,d1
        move.w  d1,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  #$ffff,BLT_EM3.w
        bra.s   .dem_d
.dem_m: move.w  d1,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  d0,BLT_EM3.w
.dem_d:
        ; Skew + FXSR/NFSR
        move.w  spr_buf_x(pc),d0
        move.w  d0,d6
        andi.w  #15,d6                  ; skew = buf_x & 15
        asr.w   #4,d0                   ; spr_col0 = floor(buf_x / 16)
        move.w  d4,d2
        sub.w   d0,d2                   ; s_col0
        move.w  d2,d0                   ; s_start
        move.w  d5,d3
        move.w  spr_buf_x(pc),d1
        asr.w   #4,d1
        sub.w   d1,d3                   ; s_col_last
        move.w  d7,d5                   ; n_reads = xcnt
        tst.w   d6
        beq.s   .dsk_ok
        tst.w   d2
        ble.s   .dsk_chk
        subq.w  #1,d0
        addq.w  #1,d5                   ; FXSR pre-read adds 1 source read
        ori.w   #$80,d6                 ; FXSR
.dsk_chk:
        cmpi.w  #1,d7                   ; real STE Blitter ignores NFSR at XCNT==1
        beq.s   .dsk_ok
        cmp.w   spr_w_words(pc),d3
        blt.s   .dsk_ok
        subq.w  #1,d5                   ; NFSR skips final source read
        ori.w   #$40,d6                 ; NFSR
.dsk_ok:
        move.b  d6,spr_skew_byte
        move.w  d0,spr_s_start
        move.w  d5,spr_n_reads

        ; dst_addr = back_disp_addr + sy * HW_STRIDE + d_first * 8 (zero-mulu LUT!)
        movea.l back_disp_addr(pc),a3
        moveq   #0,d0
        move.w  spr_sy(pc),d0
        add.w   d0,d0
        lea     y_mul_176(pc),a1
        move.w  (a1,d0.w),d0
        adda.l  d0,a3
        move.w  d4,d0
        lsl.w   #3,d0
        adda.w  d0,a3
        move.l  a3,spr_dst_addr

        ; Step 1: Save bg strip (OP=3, 4 planes) into sprite pool or dedicated HUD pool
        move.w  back_buf_idx(pc),d0
        move.w  d0,d1
        add.w   d1,d1
        tst.w   cur_use_hud
        bne.s   .ds_hp
        lea     dirty_cnt(pc),a0
        move.w  (a0,d1.w),d2
        cmpi.w  #DIRTY_MAX,d2
        bge.w   .ds_done
        add.w   d1,d1
        lea     save_ptr(pc),a1
        move.l  (a1,d1.w),d3
        move.w  d7,d4
        lsl.w   #2,d4                   ; x_words = xcnt * 4
        move.w  d4,d5
        add.w   d5,d5                   ; bytes/row
        mulu.w  spr_h(pc),d5
        move.l  d3,d0
        add.l   d5,d0
        lea     sbuf_ptrs(pc),a2
        move.l  (a2,d1.w),d6
        addi.l  #SAVE_SIZE,d6
        cmp.l   d6,d0
        bhi.w   .ds_done
        move.l  d0,(a1,d1.w)
        move.w  back_buf_idx(pc),d6
        add.w   d6,d6
        addq.w  #1,(a0,d6.w)
        lea     dstack_ptrs(pc),a2
        bra.s   .ds_push
.ds_hp: lea     hud_dirty_cnt(pc),a0
        move.w  (a0,d1.w),d2
        cmpi.w  #16,d2
        bge.w   .ds_done
        add.w   d1,d1
        lea     hud_save_ptr(pc),a1
        move.l  (a1,d1.w),d3
        move.w  d7,d4
        lsl.w   #2,d4                   ; x_words = xcnt * 4
        move.w  d4,d5
        add.w   d5,d5                   ; bytes/row
        mulu.w  spr_h(pc),d5
        move.l  d3,d0
        add.l   d5,d0
        lea     hud_sbuf_ptrs(pc),a2
        move.l  (a2,d1.w),d6
        addi.l  #4096,d6
        cmp.l   d6,d0
        bhi.w   .ds_done
        move.l  d0,(a1,d1.w)
        move.w  back_buf_idx(pc),d6
        add.w   d6,d6
        addq.w  #1,(a0,d6.w)
        lea     hud_dstack_ptrs(pc),a2
.ds_push:
        movea.l (a2,d1.w),a2
        mulu.w  #12,d2
        adda.w  d2,a2
        move.l  a3,(a2)+
        move.l  d3,(a2)+
        move.w  d4,(a2)+
        move.w  spr_h(pc),(a2)+

        move.w  BLT_EM1.w,-(a7)
        move.w  BLT_EM2.w,-(a7)
        move.w  BLT_EM3.w,-(a7)
        move.w  #$ffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  #$ffff,BLT_EM3.w
        move.w  #2,BLT_SXINC.w
        move.w  #HW_STRIDE+2,d0
        sub.w   d4,d0
        sub.w   d4,d0
        move.w  d0,BLT_SYINC.w
        move.l  a3,BLT_SADDR.w
        move.w  #2,BLT_DXINC.w
        move.w  #2,BLT_DYINC.w
        move.l  d3,BLT_DADDR.w
        move.w  d4,BLT_XCNT.w
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w
        move.b  #0,BLT_SKEW.w
        move.w  spr_h(pc),d5
        bsr.w   blt_go_safe_y           ; <=16-line HOG bursts (<=0.256 ms IKBD safe, 2x faster!)
        move.w  (a7)+,BLT_EM3.w
        move.w  (a7)+,BLT_EM2.w
        move.w  (a7)+,BLT_EM1.w

        ; Step 2: Punch 1-plane mask (OP=4: ~S & D across all 4 planes)
        ; If spr_mask_ptr == 0 (opaque rect like framed HP bar), skip mask & use OP=3 direct copy!
        move.w  spr_xcnt(pc),d7
        move.w  #8,BLT_DXINC.w
        move.w  #HW_STRIDE+8,d0
        move.w  d7,d1
        lsl.w   #3,d1
        sub.w   d1,d0
        move.w  d0,BLT_DYINC.w
        move.b  #2,BLT_HOP.w
        move.b  spr_skew_byte(pc),BLT_SKEW.w
        movea.l spr_mask_ptr(pc),a4
        move.l  a4,d0
        beq.w   .ds_opq
        move.w  spr_stride_w(pc),d2
        move.w  d2,d0
        add.w   d0,d0
        move.w  spr_n_reads(pc),d1
        subq.w  #1,d1
        add.w   d1,d1
        sub.w   d1,d0
        move.w  #2,BLT_SXINC.w
        move.w  d0,BLT_SYINC.w
        move.w  spr_s_start(pc),d0
        add.w   d0,d0
        adda.w  d0,a4
        movea.l spr_dst_addr(pc),a3
        move.b  #4,BLT_OP.w
        move.w  d7,BLT_XCNT.w           ; preserved across all 4 planes!
        move.w  spr_h(pc),d6            ; load height ONCE across all 4 planes
        move.l  a4,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d6,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w         ; inline single-plane HOG (<=0.25 ms!)
        addq.l  #2,a3
        move.l  a4,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d6,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a4,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d6,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a4,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d6,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        move.b  #7,BLT_OP.w             ; OP=7 (S | D) after mask punch
        bra.s   .ds_col
.ds_opq:
        move.b  #3,BLT_OP.w             ; OP=3 (S) direct opaque replace -> ZERO mask passes!
        tst.b   spr_skew_byte           ; aligned? do 1 single 4-plane Blitter copy!
        bne.s   .ds_col
        move.w  d7,d4
        lsl.w   #2,d4                   ; x_words = xcnt * 4
        move.w  #2,BLT_SXINC.w
        move.w  spr_stride_w(pc),d0
        lsl.w   #3,d0
        addq.w  #2,d0
        sub.w   d4,d0
        sub.w   d4,d0
        move.w  d0,BLT_SYINC.w
        move.w  #2,BLT_DXINC.w
        move.w  #HW_STRIDE+2,d0
        sub.w   d4,d0
        sub.w   d4,d0
        move.w  d0,BLT_DYINC.w
        movea.l spr_src_ptr(pc),a4
        move.w  spr_s_start(pc),d0
        lsl.w   #3,d0
        adda.w  d0,a4
        move.l  a4,BLT_SADDR.w
        move.l  spr_dst_addr(pc),BLT_DADDR.w
        move.w  d4,BLT_XCNT.w
        move.w  spr_h(pc),BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w         ; inline 160-word HOG (0.16 ms!)
        bra.w   .ds_done
.ds_col:
        ; Step 3: Blit active color planes (OP=7 OR or OP=3 replace, skipping empty planes!)
        move.w  spr_stride_w(pc),d2
        lsl.w   #3,d2
        move.w  spr_n_reads(pc),d1
        subq.w  #1,d1
        lsl.w   #3,d1
        sub.w   d1,d2
        move.w  #8,BLT_SXINC.w
        move.w  d2,BLT_SYINC.w
        movea.l spr_src_ptr(pc),a4
        move.w  spr_s_start(pc),d0
        lsl.w   #3,d0
        adda.w  d0,a4
        movea.l spr_dst_addr(pc),a3
        move.w  d7,BLT_XCNT.w
        move.w  spr_h(pc),d6
        move.w  spr_plane_mask(pc),d5
        cmpi.w  #$000f,d5
        bne.s   .dc_lp_init
        move.l  a4,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d6,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w         ; inline single-plane HOG (<=0.25 ms!)
        addq.l  #2,a4
        addq.l  #2,a3
        move.l  a4,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d6,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a4
        addq.l  #2,a3
        move.l  a4,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d6,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a4
        addq.l  #2,a3
        move.l  a4,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d6,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        bra.s   .ds_done
.dc_lp_init:
        moveq   #3,d4
.dc_pl: lsr.w   #1,d5
        bcc.s   .dc_sk
        move.l  a4,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d6,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w         ; inline single-plane HOG (<=0.25 ms!)
.dc_sk: addq.l  #2,a4
        addq.l  #2,a3
        dbra    d4,.dc_pl
.ds_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ============================================================================
; Crisp 16-Line Top HUD Renderer (HUD_BUF = 320x16, 4-plane)
; ============================================================================
; Build 1-plane opaque mask (a1, 640 B) from 4-plane 320x16 HUD strip (a0, 2560 B)
; Also adds crisp 1-px right+down black shadow (color 1) only via caller; mask = p0|p1|p2|p3!
hud_build_strip_mask:
        movem.l d0-d1/a0-a1,-(a7)
        move.w  #319,d0                 ; 20 words * 16 lines = 320 word groups
.hbm_l: move.w  (a0)+,d1
        or.w    (a0)+,d1
        or.w    (a0)+,d1
        or.w    (a0)+,d1
        move.w  d1,(a1)+
        dbra    d0,.hbm_l
        movem.l (a7)+,d0-d1/a0-a1
        rts

; Check whether back_buf_idx's cached HUD must be restored before scroll/sprites.
; Skips completely (0 Blitter cycles!) when camera & HUD text are unchanged and no sprite
; overlaps the top 16 or bottom 16 scanlines -> locked 50 fps on 8 MHz STE!
render_sync_hud_before:
        movem.l d0-d5/a0-a3,-(a7)
        move.w  back_buf_idx(pc),d0
        move.w  d0,d1
        add.w   d1,d1                   ; d1 = b*2
        lea     buf_hud_drawn(pc),a0
        tst.w   (a0,d1.w)
        beq.w   .rsh_ret                ; HUD not drawn on this buffer -> nothing to restore!

        ; If buffer was invalidated (wall/door patch), recenter will repaint all tiles cleanly
        lea     buf_valid(pc),a1
        tst.w   (a1,d1.w)
        bne.s   .rsh_c1
        clr.w   (a0,d1.w)
        lea     hud_dirty_cnt(pc),a1
        clr.w   (a1,d1.w)
        add.w   d1,d1
        lea     hud_sbuf_ptrs(pc),a1
        lea     hud_save_ptr(pc),a2
        move.l  (a1,d1.w),(a2,d1.w)
        bra.w   .rsh_ret

.rsh_c1:
        ; Check camera move or HUD text dirty bit
        move.w  hud_dirty_mask(pc),d2
        btst    d0,d2
        bne.s   .rsh_do
        lea     buf_hud_x(pc),a1
        move.w  cam_x(pc),d2
        cmp.w   (a1,d1.w),d2
        bne.s   .rsh_do
        lea     buf_hud_y(pc),a1
        move.w  cam_y(pc),d2
        cmp.w   (a1,d1.w),d2
        bne.s   .rsh_do

        ; Check if any queued sprite actually overlaps Top HUD (y < 16) or Bottom HUD (y >= 184)
        ; using exact descriptor y_off (+6) and h_lines (+2) from CORE_SPR/M1_SPR bank!
        move.w  sprq_cnt(pc),d3
        beq.w   .rsh_ret
        subq.w  #1,d3
        lea     sprq_buf,a1
        move.w  cam_y(pc),d4
.rsh_sp:
        move.w  2(a1),d5                ; raw spr_id (bank + remap + local idx)
        move.w  6(a1),d2                ; draw_y
        addq.l  #8,a1
        movea.l core_spr_ptr(pc),a2
        tst.w   d5                      ; bit 15 = SPR_BANK_M1?
        bpl.s   .rsh_b0
        movea.l m1_spr_ptr(pc),a2
.rsh_b0:
        andi.w  #SPR_ID_MASK,d5
        cmp.w   (a2),d5
        bhs.s   .rsh_sn
        lsl.w   #4,d5                   ; * 16 B descriptor
        sub.w   d4,d2                   ; sy = draw_y - cam_y
        add.w   10(a2,d5.w),d2          ; top_y = sy + y_off (hdr 4 + 6)
        cmpi.w  #16,d2
        blt.s   .rsh_do
        add.w   6(a2,d5.w),d2           ; bot_y = top_y + h_lines (hdr 4 + 2)
        cmpi.w  #184,d2
        bgt.s   .rsh_do
.rsh_sn:
        dbra    d3,.rsh_sp
        bra.w   .rsh_ret                ; Cached HUD is 100% valid -> 0 Blitter cycles!

.rsh_do:
        clr.w   (a0,d1.w)               ; mark buf_hud_drawn[b] = 0
        lea     buf_hud_ic(pc),a1
        move.w  (a1,d1.w),cln_has_ic
        ; Cleanse old HUD regions directly from M1_MAP + M1_TILES (ZERO save buffer, 2x faster!)
        movem.l d6-d7/a4-a6,-(a7)
        lea     buf_hud_x(pc),a1
        move.w  (a1,d1.w),d6            ; old_cam_x
        ; Check if fast horizontal-scroll HP cleanse applies (same cam_y and 0 <= cam_x - old_cam_x <= 16):
        ; Both HP bars are 100% opaque 64x10 boxes, so the new bar completely overwrites cols +1..+3!
        clr.w   cln_hp_fast
        move.w  cam_x(pc),d7
        sub.w   d6,d7
        bmi.s   .cl_hpd
        cmpi.w  #16,d7
        bgt.s   .cl_hpd
        lea     buf_hud_y(pc),a1
        move.w  cam_y(pc),d7
        cmp.w   (a1,d1.w),d7
        bne.s   .cl_hpd
        move.w  #1,cln_hp_fast
.cl_hpd:
        move.w  d6,d7
        andi.w  #15,d7
        sne     d7
        andi.w  #1,d7
        move.w  d7,cln_xadd             ; 1 if old_fine_x > 0 else 0
        move.w  d6,d7
        andi.w  #15,d7
        cmpi.w  #8,d7
        shs     d7
        andi.w  #1,d7
        move.w  d7,cln_xadd_h           ; 1 if old_fine_x >= 8 else 0 (half-word tail!)
        asr.w   #4,d6                   ; d6 = old_tx
        move.w  d6,cln_old_tx
        lea     buf_hud_y(pc),a1
        move.w  (a1,d1.w),d7            ; d7 = old_cam_y
        move.w  d7,cln_old_y

        ; Compute a5 = BUF_BASE[b] + HW_TOP_OFF + (old_tx - buf_org_tx[b])*8 + (old_cam_y - buf_org_y[b])*HW_STRIDE
        lea     buf_org_tx(pc),a1
        sub.w   (a1,d1.w),d6            ; old_tx - org_tx
        ext.l   d6
        asl.l   #3,d6
        lea     buf_org_y(pc),a1
        sub.w   (a1,d1.w),d7            ; old_cam_y - org_y
        muls.w  #HW_STRIDE,d7
        add.l   d7,d6
        addi.l  #HW_TOP_OFF,d6
        add.w   d1,d1                   ; b*4
        lea     buf_ptrs(pc),a1
        movea.l (a1,d1.w),a5
        adda.l  d6,a5                   ; a5 = exact old disp_addr

        ; Constant Blitter regs for 4-plane tile-slice copies (<=64 words = <=0.064 ms!)
        move.w  #$ffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  #$ffff,BLT_EM3.w
        move.w  #2,BLT_SXINC.w
        move.w  #2,BLT_SYINC.w
        move.w  #2,BLT_DXINC.w
        move.w  #HW_STRIDE-8+2,BLT_DYINC.w
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w
        move.b  #0,BLT_SKEW.w
        movea.l map_data_ptr(pc),a4
        movea.l m1_tiles_ptr(pc),a6

        ; Cleanse the exact non-empty HUD sub-rects (skipping blank cols 14..17 on Row 0!)
        move.w  #4,BLT_XCNT.w           ; preserved across Blitter launches -> hoist outside loop!
        moveq   #0,d0
        moveq   #0,d1
        moveq   #5,d2
        moveq   #8,d3
        bsr.w   cleanse_hud_rect        ; Top-Left ("1P  000000")
        moveq   #7,d0
        moveq   #0,d1
        moveq   #4,d2
        moveq   #8,d3
        bsr.w   cleanse_hud_rect        ; Top-Mid Row 0 ("HI 20000")
        moveq   #7,d0
        moveq   #8,d1
        moveq   #4,d2
        moveq   #8,d3
        bsr.w   cleanse_hud_rect_h      ; Top-Mid Row 1 ("TIME 99", half-word tail!)
        moveq   #13,d0
        moveq   #0,d1
        moveq   #1,d2
        moveq   #8,d3
        bsr.w   cleanse_hud_rect        ; Top-Right Row 0 ("2P")
        moveq   #18,d0
        moveq   #0,d1
        moveq   #1,d2
        moveq   #8,d3
        tst.w   p2_active
        bne.s   .cl_p2w
        tst.l   p2_score
        bne.s   .cl_p2w
        bsr.w   cleanse_hud_rect_h      ; Top-Right Row 0 ("0" in 1P, half-word tail!)
        bra.s   .cl_p2d
.cl_p2w:
        moveq   #16,d0
        moveq   #3,d2
        bsr.w   cleanse_hud_rect        ; Top-Right Row 0 (6-digit 2P score, full 3 words!)
.cl_p2d:
        tst.w   cln_has_ic
        beq.s   .cl_bl_face
        moveq   #13,d0
        moveq   #8,d1
        moveq   #6,d2
        moveq   #8,d3
        bsr.w   cleanse_hud_rect_h      ; Top-Right Row 1 ("INSERT COIN", half-word tail!)
.cl_bl_face:
        moveq   #0,d0
        move.w  #184,d1
        moveq   #2,d2
        moveq   #16,d3
        bsr.w   cleanse_hud_rect_h      ; Bot-Left Face+Lives (covers col 2 ONLY when cln_xadd_h=1!)
        tst.w   cln_hp_fast
        beq.s   .cl_bl_f
        tst.w   cln_xadd_h
        bne.s   .cl_bm                  ; col 2 already cleansed by Face+xadd_h, cols 3..5 overwritten by opaque HP bar!
        moveq   #2,d0
        move.w  #188,d1
        moveq   #1,d2
        moveq   #10,d3
        bsr.w   cleanse_hud_rect        ; Only uncovered left col 2!
        bra.s   .cl_bm
.cl_bl_f:
        moveq   #2,d0
        move.w  #188,d1
        moveq   #4,d2
        moveq   #10,d3
        tst.w   cln_xadd_h
        beq.s   .cl_blh
        addq.w  #1,d0                   ; col 2 already cleansed by Face+xadd_h!
        subq.w  #1,d2
.cl_blh:
        bsr.w   cleanse_hud_rect        ; Bot-Left HP
.cl_bm: moveq   #7,d0
        move.w  #190,d1
        moveq   #4,d2
        moveq   #8,d3
        bsr.w   cleanse_hud_rect        ; Bot-Mid ("CREDIT 1")
        moveq   #13,d0
        move.w  #184,d1
        moveq   #2,d2
        moveq   #16,d3
        bsr.w   cleanse_hud_rect_h      ; Bot-Right Face+Lives (covers col 15 ONLY when cln_xadd_h=1!)
        tst.w   cln_hp_fast
        beq.s   .cl_br_f
        tst.w   cln_xadd_h
        bne.s   .cl_end                 ; col 15 already cleansed by Face+xadd_h, cols 16..18 overwritten by opaque HP bar!
        moveq   #15,d0
        move.w  #188,d1
        moveq   #1,d2
        moveq   #10,d3
        bsr.w   cleanse_hud_rect        ; Only uncovered left col 15!
        bra.s   .cl_end
.cl_br_f:
        moveq   #15,d0
        move.w  #188,d1
        moveq   #4,d2
        moveq   #10,d3
        tst.w   cln_xadd_h
        beq.s   .cl_brh
        addq.w  #1,d0                   ; col 15 already cleansed by Face+xadd_h!
        subq.w  #1,d2
.cl_brh:
        bsr.w   cleanse_hud_rect        ; Bot-Right HP
.cl_end:

        movem.l (a7)+,d6-d7/a4-a6
.rsh_ret:
        movem.l (a7)+,d0-d5/a0-a3
        rts

; Cleanse w_cols+cln_xadd (or cln_xadd_h for odd-col half-word tails) from M1_MAP+M1_TILES into a5
cleanse_hud_rect_h:
        add.w   cln_xadd_h(pc),d2       ; include extra word ONLY when old_fine_x >= 8
        bra.s   chr_body
cleanse_hud_rect:
        add.w   cln_xadd(pc),d2         ; include extra shifted word when old_fine_x > 0
chr_body:
        moveq   #0,d4
        move.w  cln_old_y(pc),d4
        add.w   d1,d4                   ; world_y = old_cam_y + sy
        move.w  d4,d5
        asr.w   #4,d5                   ; ty = world_y >> 4
        andi.l  #15,d4                  ; sub_y = world_y & 15 (32-bit clean!)
        moveq   #16,d6
        sub.w   d4,d6                   ; avail = 16 - sub_y
        cmp.w   d3,d6
        blt.s   .chr_2s                 ; spans 2 tile rows
        move.w  d3,d6                   ; 1 slice only -> tail fallthrough, zero movem/bsr!
        bra.s   .chr_slice
.chr_2s:
        movem.w d0-d3/d5-d6,-(a7)
        bsr.s   .chr_slice
        movem.w (a7)+,d0-d3/d5-d6
        sub.w   d6,d3                   ; h2 = h_lines - h1
        add.w   d6,d1                   ; sy2 = sy + h1
        addq.w  #1,d5                   ; ty2 = ty + 1
        moveq   #0,d4                   ; sub_y2 = 0
        move.w  d3,d6                   ; h = h2
.chr_slice:
        tst.w   d5
        bmi.s   .chr_done
        cmp.w   map_h_tiles(pc),d5
        bge.s   .chr_done
        ; a3 = dst = a5 + sy * HW_STRIDE + col * 8 (fast LUT/shift, zero mulu!)
        movea.l a5,a3
        tst.w   d1
        beq.s   .chr_y0
        moveq   #0,d7
        move.w  d1,d7
        add.w   d7,d7
        lea     y_mul_176(pc),a1
        move.w  (a1,d7.w),d7            ; unsigned 16-bit offset (high word already 0!)
        adda.l  d7,a3
.chr_y0:
        move.w  d0,d7
        lsl.w   #3,d7
        adda.w  d7,a3
        ; d7 = ty * map_w_tiles + old_tx + col (zero mulu!)
        move.w  d5,d7
        add.w   d7,d7
        move.w  ty_mul_w(pc,d7.w),d7
        add.w   cln_old_tx(pc),d7
        add.w   d0,d7                   ; first tile index in map_data
        add.l   d7,d7                   ; byte offset into map_data_ptr
        lea     (a4,d7.l),a2            ; a2 = &map_data[ty][old_tx + col]
        lsl.w   #3,d4                   ; d4 = sub_y * 8
        lea     (a6,d4.w),a0            ; pre-offset tile base by sub_y * 8 outside loop!
        subq.w  #1,d2
.chr_lp:
        moveq   #0,d7
        move.w  (a2)+,d7                ; tile_id
        lsl.l   #7,d7                   ; * 128 B
        lea     (a0,d7.l),a1
        move.l  a1,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d6,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w         ; inline fast HOG (<=64 words = <=0.064 ms!)
        addq.l  #8,a3
        dbra    d2,.chr_lp
.chr_done:
        rts

ty_mul_w:
        dcb.w 40,0                      ; dynamic ty * map_w_tiles (populated in render_parse_map_hdr)
ty_mul_2816:
        dc.l 0,2816,5632,8448,11264,14080,16896,19712,22528,25344,28160,30976,33792,36608,39424,42240
y_mul_176:
        dc.w 0,176,352,528,704,880,1056,1232,1408,1584,1760,1936,2112,2288,2464,2640
        dc.w 2816,2992,3168,3344,3520,3696,3872,4048,4224,4400,4576,4752,4928,5104,5280,5456
        dc.w 5632,5808,5984,6160,6336,6512,6688,6864,7040,7216,7392,7568,7744,7920,8096,8272
        dc.w 8448,8624,8800,8976,9152,9328,9504,9680,9856,10032,10208,10384,10560,10736,10912,11088
        dc.w 11264,11440,11616,11792,11968,12144,12320,12496,12672,12848,13024,13200,13376,13552,13728,13904
        dc.w 14080,14256,14432,14608,14784,14960,15136,15312,15488,15664,15840,16016,16192,16368,16544,16720
        dc.w 16896,17072,17248,17424,17600,17776,17952,18128,18304,18480,18656,18832,19008,19184,19360,19536
        dc.w 19712,19888,20064,20240,20416,20592,20768,20944,21120,21296,21472,21648,21824,22000,22176,22352
        dc.w 22528,22704,22880,23056,23232,23408,23584,23760,23936,24112,24288,24464,24640,24816,24992,25168
        dc.w 25344,25520,25696,25872,26048,26224,26400,26576,26752,26928,27104,27280,27456,27632,27808,27984
        dc.w 28160,28336,28512,28688,28864,29040,29216,29392,29568,29744,29920,30096,30272,30448,30624,30800
        dc.w 30976,31152,31328,31504,31680,31856,32032,32208,32384,32560,32736,32912,33088,33264,33440,33616
        dc.w 33792,33968,34144,34320,34496,34672,34848,35024

cln_old_tx: dc.w 0
cln_old_y:  dc.w 0
cln_xadd:   dc.w 0
cln_xadd_h: dc.w 0
cln_hp_fast: dc.w 0
cln_has_ic:  dc.w 0

; Composite transparent Top (0..15) & Bottom (184..199) arcade HUD directly over playfield!
; Skips completely (0 cycles!) if back_buf_idx already has the exact up-to-date HUD stamped.
; Zero save pass (restored via cleanse_hud_rect from M1_TILES) + 1-plane white text ($02)!
render_draw_hud_overlay:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  back_buf_idx(pc),d0
        move.w  d0,d1
        add.w   d1,d1
        lea     buf_hud_drawn(pc),a0
        tst.w   (a0,d1.w)
        bne.w   .ho_ret                 ; already stamped & valid -> 0 Blitter cycles!

        ; Pre-compute fine_x shift parameters ONCE (full-word & odd-col half-word tails!)
        moveq   #0,d0
        move.b  back_fine_x(pc),d0
        beq.s   .ho_al
        move.l  #$0000ffff,d1
        lsr.w   d0,d1
        move.w  d1,BLT_EM1.w
        moveq   #16,d2
        sub.w   d0,d2
        move.w  #$ffff,d1
        lsl.w   d2,d1
        move.w  d1,BLT_EM3.w
        move.w  d1,hud_em3
        move.b  d0,d2
        ori.w   #$40,d0                 ; NFSR (xcnt = w + 1, n_reads = w)
        move.b  d0,BLT_SKEW.w
        move.b  d0,hud_skew
        move.w  #1,hud_xadd
        move.w  #1,hud_xadd_f
        cmpi.b  #8,d2
        bhs.s   .ho_hh
        ; 1 <= fine_x <= 7: odd-column tails (8 trailing zero bits) do NOT spill!
        move.w  #$ffff,hud_em3_h
        move.b  d2,hud_skew_h           ; no NFSR!
        clr.w   hud_xadd_h
        bra.s   .ho_go
.ho_hh: move.w  d1,hud_em3_h
        move.b  d0,hud_skew_h
        move.w  #1,hud_xadd_h
        bra.s   .ho_go
.ho_al: move.w  #$ffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM3.w
        move.w  #$ffff,hud_em3
        move.w  #$ffff,hud_em3_h
        clr.b   BLT_SKEW.w
        clr.b   hud_skew
        clr.b   hud_skew_h
        clr.w   hud_xadd
        clr.w   hud_xadd_f
        clr.w   hud_xadd_h

.ho_go:
        move.w  #$ffff,BLT_EM2.w
        move.b  #2,BLT_HOP.w
        move.w  #8,BLT_DXINC.w          ; hoisted invariant across all HUD chunks!
        movea.l back_disp_addr(pc),a6   ; keep back_disp_addr in a6 across all chunks!

        ; === Group A: Full-word chunks (hud_xadd_f / hud_em3 / hud_skew already loaded) ===
        ; 1. Top-Left: "1P  000000" (word 0, y=0, 5x8, plane 1 ONLY!)
        moveq   #0,d0
        moveq   #0,d1
        moveq   #5,d2
        movea.l hud_buf_ptr(pc),a0
        movea.l hud_top_mask_ptr(pc),a4
        bsr.w   hud_blit_white8

        ; 2. Top-Mid0: "HI 20000" (word 7, y=0, 4x8, plane 1 ONLY!)
        moveq   #7,d0
        moveq   #0,d1
        moveq   #4,d2
        movea.l hud_buf_ptr(pc),a0
        lea     7*8(a0),a0
        movea.l hud_top_mask_ptr(pc),a4
        lea     7*2(a4),a4
        bsr.w   hud_blit_white8

        ; 4a. Top-Right Row 0a: "2P" (word 13, y=0, 1x8, plane 1 ONLY!)
        moveq   #13,d0
        moveq   #0,d1
        moveq   #1,d2
        movea.l hud_buf_ptr(pc),a0
        lea     13*8(a0),a0
        movea.l hud_top_mask_ptr(pc),a4
        lea     13*2(a4),a4
        bsr.w   hud_blit_white8

        ; 4b-2P. Top-Right Row 0b: 6-digit 2P score (word 16, 3x8, full-word!)
        tst.w   p2_active
        bne.s   .ho_p2w
        tst.l   p2_score
        beq.s   .ho_blhp
.ho_p2w:
        moveq   #16,d0
        moveq   #0,d1
        moveq   #3,d2
        movea.l hud_buf_ptr(pc),a0
        lea     16*8(a0),a0
        movea.l hud_top_mask_ptr(pc),a4
        lea     16*2(a4),a4
        bsr.w   hud_blit_white8

        ; 6. Bot-Left HP Bar: 64x10 100%-opaque framed blocks (word 2, y=188, 4x10, mask=0!)
.ho_blhp:
        moveq   #2,d0
        move.w  #188,d1
        moveq   #4,d2
        moveq   #10,d3
        moveq   #$0f,d5
        movea.l hud_bot_ptr(pc),a0
        lea     4*160+2*8(a0),a0
        suba.l  a4,a4
        bsr.w   hud_blit_chunk

        ; 7. Bot-Mid: "CREDIT 1" (word 7, y=190, 4x8, plane 1 ONLY!)
        moveq   #7,d0
        move.w  #190,d1
        moveq   #4,d2
        movea.l hud_bot_ptr(pc),a0
        lea     6*160+7*8(a0),a0
        movea.l hud_bot_mask_ptr(pc),a4
        lea     6*40+7*2(a4),a4
        bsr.w   hud_blit_white8

        ; 9. Bot-Right HP Bar: 64x10 100%-opaque framed blocks (word 15, y=188, 4x10, mask=0!)
        moveq   #15,d0
        move.w  #188,d1
        moveq   #4,d2
        moveq   #10,d3
        moveq   #$03,d5
        tst.w   p2_active
        beq.s   .ho_2p_hp
        moveq   #$0f,d5
.ho_2p_hp:
        movea.l hud_bot_ptr(pc),a0
        lea     4*160+15*8(a0),a0
        suba.l  a4,a4
        bsr.w   hud_blit_chunk

        ; === Group B: Odd-col half-word chunks (skip +1 spill word when 1 <= fine_x <= 7!) ===
        move.w  hud_em3_h(pc),BLT_EM3.w
        move.b  hud_skew_h(pc),BLT_SKEW.w
        move.w  hud_xadd_h(pc),hud_xadd

        ; 3. Top-Mid1: "TIME 99" (word 7, y=8, 4x8, planes 0,2,3 only -> gold 8 + cyan 13!)
        moveq   #7,d0
        moveq   #8,d1
        moveq   #4,d2
        moveq   #8,d3
        moveq   #$0d,d5
        movea.l hud_buf_ptr(pc),a0
        lea     8*160+7*8(a0),a0
        movea.l hud_top_mask_ptr(pc),a4
        lea     8*40+7*2(a4),a4
        bsr.w   hud_blit_chunk

        ; 4b-1P. Top-Right Row 0b: "0" (word 18, 1x8, half-word tail!)
        tst.w   p2_active
        bne.s   .ho_ic_chk
        tst.l   p2_score
        bne.s   .ho_ic_chk
        moveq   #18,d0
        moveq   #0,d1
        moveq   #1,d2
        movea.l hud_buf_ptr(pc),a0
        lea     18*8(a0),a0
        movea.l hud_top_mask_ptr(pc),a4
        lea     18*2(a4),a4
        bsr.w   hud_blit_white8

        ; 4c. Top-Right Row 1: "INSERT COIN" (skip during play when 2P is active!)
.ho_ic_chk:
        move.w  back_buf_idx(pc),d0
        add.w   d0,d0
        lea     buf_hud_ic(pc),a0
        cmpi.w  #MODE_PLAY,game_mode
        bne.s   .ho_ic_tr
        tst.w   p2_active
        beq.s   .ho_ic_pl
        clr.w   (a0,d0.w)
        bra.s   .ho_ic_skip
.ho_ic_pl:
        move.w  #1,(a0,d0.w)
        moveq   #13,d0
        moveq   #8,d1
        moveq   #6,d2
        movea.l hud_buf_ptr(pc),a0
        lea     8*160+13*8(a0),a0
        movea.l hud_top_mask_ptr(pc),a4
        lea     8*40+13*2(a4),a4
        bsr.w   hud_blit_white8
        bra.s   .ho_ic_skip
.ho_ic_tr:
        move.w  #1,(a0,d0.w)
        moveq   #13,d0
        moveq   #8,d1
        moveq   #6,d2
        moveq   #8,d3
        moveq   #$0f,d5
        movea.l hud_buf_ptr(pc),a0
        lea     8*160+13*8(a0),a0
        movea.l hud_top_mask_ptr(pc),a4
        lea     8*40+13*2(a4),a4
        bsr.w   hud_blit_chunk
.ho_ic_skip:

        ; 5. Bot-Left Face+Lives: [Billy 16x16] [Lives] (word 0, y=184, 2x16, 4 planes)
        moveq   #0,d0
        move.w  #184,d1
        moveq   #2,d2
        moveq   #16,d3
        moveq   #$0f,d5
        movea.l hud_bot_ptr(pc),a0
        movea.l hud_bot_mask_ptr(pc),a4
        bsr.w   hud_blit_chunk

        ; 8. Bot-Right Face+Lives: [Jimmy 16x16] [0] (word 13, y=184, 2x16, 4 planes)
        moveq   #13,d0
        move.w  #184,d1
        moveq   #2,d2
        moveq   #16,d3
        moveq   #$0f,d5
        movea.l hud_bot_ptr(pc),a0
        lea     13*8(a0),a0
        movea.l hud_bot_mask_ptr(pc),a4
        lea     13*2(a4),a4
        bsr.w   hud_blit_chunk

        move.w  back_buf_idx(pc),d0
        move.w  d0,d1
        add.w   d1,d1
        lea     buf_hud_drawn(pc),a0
        move.w  #1,(a0,d1.w)
        lea     buf_hud_x(pc),a0
        move.w  cam_x(pc),(a0,d1.w)
        lea     buf_hud_y(pc),a0
        move.w  cam_y(pc),(a0,d1.w)
        move.w  hud_dirty_mask(pc),d2
        bclr    d0,d2
        move.w  d2,hud_dirty_mask
.ho_ret:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Specialized 8-line plane-1-only white HUD text blitter (BLT_EM1/2/3/SKEW/HOP/DXINC=8 pre-loaded!)
; In: d0.w=word_col, d1.w=sy, d2.w=w_words, a0=src_data, a4=src_mask, a6=back_disp_addr
hud_blit_white8:
        movea.l a6,a3
        tst.w   d1
        beq.s   .hbw_y0
        moveq   #0,d4
        move.w  d1,d4
        add.w   d4,d4
        lea     y_mul_176(pc),a1
        move.w  (a1,d4.w),d4
        adda.l  d4,a3
.hbw_y0:
        lsl.w   #3,d0
        adda.w  d0,a3
        move.w  d2,d7
        add.w   hud_xadd(pc),d7
        move.w  #HW_STRIDE+8,d0
        move.w  d7,d1
        lsl.w   #3,d1
        sub.w   d1,d0
        move.w  d0,BLT_DYINC.w
        move.w  #42,d0                  ; 40B + 2 - w_words*2
        sub.w   d2,d0
        sub.w   d2,d0
        move.w  #2,BLT_SXINC.w
        move.w  d0,BLT_SYINC.w
        move.b  #4,BLT_OP.w
        move.w  d7,BLT_XCNT.w
        movea.l a3,a1
        move.l  a4,BLT_SADDR.w
        move.l  a1,BLT_DADDR.w
        move.w  #8,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a1
        move.l  a4,BLT_SADDR.w
        move.l  a1,BLT_DADDR.w
        move.w  #8,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a1
        move.l  a4,BLT_SADDR.w
        move.l  a1,BLT_DADDR.w
        move.w  #8,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a1
        move.l  a4,BLT_SADDR.w
        move.l  a1,BLT_DADDR.w
        move.w  #8,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        move.b  #7,BLT_OP.w
        move.w  #168,d0                 ; 20*8 + 8 - w_words*8
        move.w  d2,d1
        lsl.w   #3,d1
        sub.w   d1,d0
        move.w  #8,BLT_SXINC.w
        move.w  d0,BLT_SYINC.w
        addq.l  #2,a0                   ; Plane 1 ONLY (crisp white + black shadow!)
        addq.l  #2,a3
        move.l  a0,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  #8,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        rts

; Ultra-fast word-aligned HUD sub-rect blitter (ZERO save pass, BLT_EM1/2/3/SKEW/HOP/DXINC=8 pre-loaded!)
; In: d0.w=word_col, d1.w=sy, d2.w=w_words, d3.w=h_lines, d5.w=plane_mask
;     a0=src_data, a4=src_mask (0=opaque), a6=back_disp_addr
hud_blit_chunk:
        movea.l a6,a3
        tst.w   d1
        beq.s   .hbc_y0
        moveq   #0,d4
        move.w  d1,d4
        add.w   d4,d4
        lea     y_mul_176(pc),a1
        move.w  (a1,d4.w),d4            ; zero-mulu unsigned y*176!
        adda.l  d4,a3
.hbc_y0:
        lsl.w   #3,d0
        adda.w  d0,a3                   ; a3 = dst_addr
        move.w  d2,d7
        add.w   hud_xadd(pc),d7         ; d7 = xcnt = w_words + (fine_x != 0)
        move.w  d7,d4
        lsl.w   #2,d4                   ; d4 = xcnt * 4

        ; Check opaque fast path (a4 == 0)
        move.l  a4,d0
        bne.s   .hbc_m
        move.b  #3,BLT_OP.w
        tst.w   hud_xadd
        bne.w   .hbc_col_s
        ; Aligned opaque: 1 single 4-plane Blitter copy (160 words = 0.16 ms!)
        move.w  #2,BLT_SXINC.w
        move.w  #162,d0                 ; 20*8 + 2 - d4*2
        sub.w   d4,d0
        sub.w   d4,d0
        move.w  d0,BLT_SYINC.w
        move.w  #2,BLT_DXINC.w
        move.w  #HW_STRIDE+2,d0
        sub.w   d4,d0
        sub.w   d4,d0
        move.w  d0,BLT_DYINC.w
        move.l  a0,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d4,BLT_XCNT.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w         ; inline fast HOG
        move.w  #8,BLT_DXINC.w          ; restore hoisted DXINC=8 invariant!
        rts

.hbc_m: ; Mask pass (4 planes, OP=4: ~S & D; BLT_DXINC=8 pre-loaded!)
        move.w  #HW_STRIDE+8,d0
        move.w  d7,d1
        lsl.w   #3,d1
        sub.w   d1,d0
        move.w  d0,BLT_DYINC.w
        move.w  #42,d0                  ; stride=20w -> 40B + 2 - w_words*2
        sub.w   d2,d0
        sub.w   d2,d0
        move.w  #2,BLT_SXINC.w
        move.w  d0,BLT_SYINC.w
        move.b  #4,BLT_OP.w
        move.w  d7,BLT_XCNT.w           ; preserved across all 4 planes!
        movea.l a3,a1
        move.l  a4,BLT_SADDR.w
        move.l  a1,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a1
        move.l  a4,BLT_SADDR.w
        move.l  a1,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a1
        move.l  a4,BLT_SADDR.w
        move.l  a1,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a1
        move.l  a4,BLT_SADDR.w
        move.l  a1,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        move.b  #7,BLT_OP.w
        bra.s   .hbc_col

.hbc_col_s:
        move.w  #HW_STRIDE+8,d0
        move.w  d7,d1
        lsl.w   #3,d1
        sub.w   d1,d0
        move.w  d0,BLT_DYINC.w
        move.w  d7,BLT_XCNT.w
.hbc_col:
        ; Color pass (OP=7 OR or OP=3 replace, fast exits for $02, $0f, opaque $03!)
        move.w  #168,d0                 ; 20*8 + 8 - w_words*8
        move.w  d2,d1
        lsl.w   #3,d1
        sub.w   d1,d0
        move.w  #8,BLT_SXINC.w
        move.w  d0,BLT_SYINC.w
        cmpi.w  #2,d5
        bne.s   .hbc_c4
        addq.l  #2,a0                   ; Plane 1 ONLY (crisp white + pure black shadow!)
        addq.l  #2,a3
        move.l  a0,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        rts
.hbc_c4:
        cmpi.w  #$0f,d5
        bne.s   .hbc_c4_chk3
        move.l  a0,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a0
        addq.l  #2,a3
        move.l  a0,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a0
        addq.l  #2,a3
        move.l  a0,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a0
        addq.l  #2,a3
        move.l  a0,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        rts
.hbc_c4_chk3:
        cmpi.w  #3,d5
        bne.s   .hbc_c4_lp
        move.l  a4,d0
        bne.s   .hbc_c4_lp
        move.l  a0,BLT_SADDR.w          ; opaque $03: Planes 0 & 1 OP=3, Planes 2 & 3 OP=0!
        move.l  a3,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a0
        addq.l  #2,a3
        move.l  a0,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        move.b  #0,BLT_OP.w
        addq.l  #2,a3
        move.l  a3,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a3,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        rts
.hbc_c4_lp:
        moveq   #3,d6
.hbc_cp:
        lsr.w   #1,d5
        bcc.s   .hbc_cz
        move.l  a0,BLT_SADDR.w
        move.l  a3,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w         ; inline fast HOG (<=96 words = <=0.096 ms!)
        bra.s   .hbc_cs
.hbc_cz:
        move.l  a4,d0                   ; opaque (a4 == 0) with zero plane? fast OP=0 clear!
        bne.s   .hbc_cs
        move.b  #0,BLT_OP.w             ; OP=0 zero-fill -> ZERO source reads!
        move.l  a3,BLT_DADDR.w
        move.w  d3,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        move.b  #3,BLT_OP.w
.hbc_cs:
        addq.l  #2,a0
        addq.l  #2,a3
        dbra    d6,.hbc_cp
        rts

hud_em1:    dc.w $ffff
hud_em3:    dc.w $ffff
hud_em3_h:  dc.w $ffff
hud_xadd:   dc.w 0
hud_xadd_f: dc.w 0
hud_xadd_h: dc.w 0
hud_skew:   dc.b 0
hud_skew_h: dc.b 0
hr_dirty_bits: dc.b 0
            even

; Draw single 8x8 glyph d0.b at cell (d1.w=col 0..39, d2.w=y 0..8), color d3.w (1..15)
; Renders crisp 1-px black drop-shadow (color 1) shifted +1px right/+1px down first so
; transparent overlaid text pops sharply over bright blue sky, bricks, and cobblestones!
hud_draw_char:
        movem.l d0-d6/a0-a2,-(a7)
        cmpi.b  #32,d0
        blo.w   .hc_ret
        cmpi.b  #95,d0
        bhi.w   .hc_ret
        subi.b  #32,d0
        ext.w   d0
        lsl.w   #3,d0
        movea.l hud_font_ptr(pc),a0
        adda.w  d0,a0

        movea.l hud_cur_ptr(pc),a1
        mulu.w  hud_row_stride(pc),d2
        adda.w  d2,a1
        move.w  d1,d4
        lsr.w   #1,d4
        lsl.w   #3,d4
        adda.w  d4,a1
        btst    #0,d1
        beq.s   .hc_ev
        addq.l  #1,a1
.hc_ev: moveq   #7,d4
        moveq   #0,d6                   ; prev row mask (for crisp +1y drop-shadow!)
.hc_lp: move.b  (a0)+,d0
        ; Shadow mask = (prev_row | (d0 >> 1)) & ~d0 -> crisp 1-px black outline/drop-shadow!
        move.b  d0,d5
        lsr.b   #1,d5
        or.b    d6,d5
        move.b  d0,d6
        move.b  d0,d2
        not.b   d2
        and.b   d2,d5                   ; d5 = shadow bits (color 1 -> plane 0 set, planes 1..3 clear!)
        ; Clear both fg (d0) and shadow (d5) bits first
        move.b  d0,d2
        or.b    d5,d2
        not.b   d2                      ; d2 = keep mask
        and.b   d2,0(a1)
        or.b    d5,0(a1)                ; shadow always sets plane 0 (color 1 = black!)
        btst    #0,d3
        beq.s   .p1
        or.b    d0,0(a1)
.p1:    and.b   d2,2(a1)
        btst    #1,d3
        beq.s   .p2
        or.b    d0,2(a1)
.p2:    and.b   d2,4(a1)
        btst    #2,d3
        beq.s   .p3
        or.b    d0,4(a1)
.p3:    and.b   d2,6(a1)
        btst    #3,d3
        beq.s   .pn
        or.b    d0,6(a1)
.pn:    adda.w  hud_row_stride(pc),a1
        dbra    d4,.hc_lp
.hc_ret:
        movem.l (a7)+,d0-d6/a0-a2
        rts

; Draw 0-terminated string a0 at (d1.w=col, d2.w=y, d3.w=color)
hud_draw_str:
        movem.l d0-d1/a0,-(a7)
.hs_lp: move.b  (a0)+,d0
        beq.s   .hs_dn
        bsr.w   hud_draw_char
        addq.w  #1,d1
        bra.s   .hs_lp
.hs_dn: movem.l (a7)+,d0-d1/a0
        rts

; Draw decimal u16/u32 value d0.l right-aligned (d4.w digits) at (d1.w=col, d2.w=y, d3.w=color)
hud_draw_num:
        movem.l d0-d5/a0,-(a7)
        add.w   d4,d1
        subq.w  #1,d1
        subq.w  #1,d4
.hn_lp: divu.w  #10,d0
        swap    d0
        move.b  d0,d5
        addi.b  #'0',d5
        clr.w   d0
        swap    d0
        move.w  d0,-(a7)
        move.b  d5,d0
        bsr.w   hud_draw_char
        move.w  (a7)+,d0
        subq.w  #1,d1
        dbra    d4,.hn_lp
        movem.l (a7)+,d0-d5/a0
        rts

; Draw single 8x16 vertically doubled bold digit d0.b ('0'..'9') at (d1.w=col, d3.w=color)
; Includes crisp 1-px black drop-shadow (color 1) so tall cyan lives digits pop over cobblestones!
hud_draw_tall_char:
        movem.l d0-d6/a0-a1,-(a7)
        cmpi.b  #32,d0
        blo.w   .ht_ret
        cmpi.b  #95,d0
        bhi.w   .ht_ret
        subi.b  #32,d0
        ext.w   d0
        lsl.w   #3,d0
        movea.l hud_font_ptr(pc),a0
        adda.w  d0,a0

        movea.l hud_cur_ptr(pc),a1
        move.w  d1,d4
        lsr.w   #1,d4
        lsl.w   #3,d4
        adda.w  d4,a1
        btst    #0,d1
        beq.s   .ht_ev
        addq.l  #1,a1
.ht_ev: moveq   #7,d4
        moveq   #0,d6                   ; prev row for shadow
.ht_lp: move.b  (a0)+,d0
        move.b  d0,d5
        lsr.b   #1,d5
        or.b    d6,d5
        move.b  d0,d6
        move.b  d0,d1
        not.b   d1
        and.b   d1,d5                   ; d5 = shadow bits (color 1)
        move.b  d0,d1
        or.b    d5,d1
        not.b   d1                      ; d1 = keep mask
        moveq   #1,d2
.ht_r2: and.b   d1,0(a1)
        or.b    d5,0(a1)
        btst    #0,d3
        beq.s   .hp1
        or.b    d0,0(a1)
.hp1:   and.b   d1,2(a1)
        btst    #1,d3
        beq.s   .hp2
        or.b    d0,2(a1)
.hp2:   and.b   d1,4(a1)
        btst    #2,d3
        beq.s   .hp3
        or.b    d0,4(a1)
.hp3:   and.b   d1,6(a1)
        btst    #3,d3
        beq.s   .hpn
        or.b    d0,6(a1)
.hpn:   lea     160(a1),a1
        dbra    d2,.ht_r2
        dbra    d4,.ht_lp
.ht_ret:
        movem.l (a7)+,d0-d6/a0-a1
        rts

; Blit 16x16 4-plane face portrait from a0 into hud_bot_ptr + d1.w (word_col*8)
hud_blit_face:
        movem.l d0/a0-a1,-(a7)
        movea.l hud_bot_ptr(pc),a1
        adda.w  d1,a1
        moveq   #15,d0
.hbf_l: move.l  (a0)+,(a1)
        move.l  (a0)+,4(a1)
        lea     160(a1),a1
        dbra    d0,.hbf_l
        movem.l (a7)+,d0/a0-a1
        rts

; Blit 64x10 4-plane framed 5-block arcade HP meter from a0 into hud_bot_ptr + 4*160 + d1.w
hud_blit_hpbar:
        movem.l d0/a0-a1,-(a7)
        movea.l hud_bot_ptr(pc),a1
        adda.w  #4*160,a1
        adda.w  d1,a1
        moveq   #9,d0
.hbh_l: move.l  (a0)+,0(a1)
        move.l  (a0)+,4(a1)
        move.l  (a0)+,8(a1)
        move.l  (a0)+,12(a1)
        move.l  (a0)+,16(a1)
        move.l  (a0)+,20(a1)
        move.l  (a0)+,24(a1)
        move.l  (a0)+,28(a1)
        lea     160(a1),a1
        dbra    d0,.hbh_l
        movem.l (a7)+,d0/a0-a1
        rts

; Draw decimal u32 value d0.l right-aligned, space-padded (leading zeros suppressed except last digit)
; In: d0.l=val, d1.w=col, d2.w=y, d3.w=color, d4.w=width (1..6)
hud_draw_num_sp:
        movem.l d0-d5/a0,-(a7)
        add.w   d4,d1
        subq.w  #1,d1
        subq.w  #1,d4
        moveq   #0,d5                   ; bit 8 = emitted first digit
.hns_l: divu.w  #10,d0
        swap    d0
        move.b  d0,d5
        clr.w   d0
        swap    d0
        tst.b   d5
        bne.s   .hns_d
        tst.w   d0
        bne.s   .hns_d
        ; Leading zero? Emit space unless this is the rightmost digit (not yet emitted)
        tst.w   d4
        beq.s   .hns_d
        btst    #8,d5
        beq.s   .hns_d
        move.w  d0,-(a7)
        move.b  #' ',d0
        bsr.w   hud_draw_char
        move.w  (a7)+,d0
        bra.s   .hns_n
.hns_d: bset    #8,d5
        addi.b  #'0',d5
        move.w  d0,-(a7)
        move.b  d5,d0
        bsr.w   hud_draw_char
        move.w  (a7)+,d0
.hns_n: subq.w  #1,d1
        dbra    d4,.hns_l
        movem.l (a7)+,d0-d5/a0
        rts

; Fast IKBD-safe Blitter OP=0 zero-fill for 2,560-byte (320x16 4-plane) HUD strip a0
; Two 8-line bursts of 640 write-only words = ~0.32 ms/burst (< 0.50 ms IKBD ACIA!)
hud_blt_clear_strip:
        move.w  #$ffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  #$ffff,BLT_EM3.w
        move.w  #2,BLT_DXINC.w
        move.w  #2,BLT_DYINC.w
        move.b  #2,BLT_HOP.w
        move.b  #0,BLT_OP.w
        move.b  #0,BLT_SKEW.w
        move.l  a0,BLT_DADDR.w
        move.w  #80,BLT_XCNT.w
        move.w  #8,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        move.w  #8,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        rts

; Refresh exact 1987 Arcade Top Score/Timer HUD (0..15) & Bottom Faces/Lives/HP/Credit HUD (184..199)
; Split dirty flags: bit 0 = Top HUD, bit 1 = Bottom HUD ($ff rebuilds both!)
hud_refresh:
        move.b  hud_dirty_flag(pc),d0
        beq.w   .hr_done
        clr.b   hud_dirty_flag
        move.b  d0,hr_dirty_bits
        movem.l d0-d5/a0-a1,-(a7)
        move.w  #160,hud_row_stride

        ; Keep HI updated live (starts at 20000 like exact 1987 arcade!)
        move.l  p1_score(pc),d0
        cmp.l   hi_score(pc),d0
        ble.s   .hr_hi1
        move.l  d0,hi_score
.hr_hi1:
        move.l  p2_score(pc),d0
        cmp.l   hi_score(pc),d0
        ble.s   .hr_hiok
        move.l  d0,hi_score
.hr_hiok:

        btst.b  #0,hr_dirty_bits
        beq.w   .hr_bot

        ; === 1. TOP HUD (lines 0..15): exact 1987 arcade layout ===
        ;   Row 0 (y=0): "1P    3630  HI  20000  2P      0"
        ;   Row 1 (y=8): "            TIME 61  INSERT COIN"
        movea.l hud_buf_ptr(pc),a0
        move.l  a0,hud_cur_ptr
        bsr.w   hud_blt_clear_strip

        ; Row 0: 1P + score, HI + hi_score, 2P + 0 (all crisp white!)
        lea     str_1p(pc),a0
        moveq   #0,d1
        moveq   #0,d2
        moveq   #2,d3
        bsr.w   hud_draw_str
        move.l  p1_score(pc),d0
        moveq   #4,d1
        moveq   #0,d2
        moveq   #2,d3
        moveq   #6,d4
        bsr.w   hud_draw_num

        lea     str_hi(pc),a0
        moveq   #14,d1
        moveq   #0,d2
        moveq   #2,d3
        bsr.w   hud_draw_str
        move.l  hi_score(pc),d0
        moveq   #17,d1
        moveq   #0,d2
        moveq   #2,d3
        moveq   #5,d4                   ; exact 5-digit arcade "HI 20000" (fits 4 words!)
        bsr.w   hud_draw_num

        lea     str_2p(pc),a0
        moveq   #26,d1
        moveq   #0,d2
        moveq   #2,d3
        bsr.w   hud_draw_str
        move.l  p2_score(pc),d0
        bne.s   .hr_p2s
        tst.w   p2_active
        bne.s   .hr_p2s
        moveq   #36,d1
        moveq   #0,d2
        moveq   #2,d3
        moveq   #1,d4
        bsr.w   hud_draw_num
        bra.s   .hr_r1
.hr_p2s:
        moveq   #32,d1                  ; 6-digit symmetric 2P score (words 16..18, x=256..303)
        moveq   #0,d2
        moveq   #2,d3
        moveq   #6,d4
        bsr.w   hud_draw_num
.hr_r1:

        ; Row 1: TIME (gold) + 99 (bright cyan) centered + INSERT COIN (white, right, only when 2P inactive!)
        lea     str_time(pc),a0
        moveq   #14,d1
        moveq   #8,d2
        moveq   #8,d3                   ; arcade gold TIME
        bsr.w   hud_draw_str
        moveq   #0,d0
        move.w  mission_time(pc),d0
        moveq   #19,d1
        moveq   #8,d2
        moveq   #13,d3                  ; bright cyan timer digits!
        moveq   #2,d4
        bsr.w   hud_draw_num

        cmpi.w  #MODE_CLEAR,game_mode
        beq.s   .hr_top_m               ; banner displays MISSION 1 CLEAR! cleanly centered
        cmpi.w  #MODE_GAMEOVER,game_mode
        beq.s   .hr_top_m               ; banner displays GAME OVER cleanly centered
        tst.w   p2_active
        bne.s   .hr_top_m               ; hide INSERT COIN once Jimmy joins!
        lea     str_insert(pc),a0
        moveq   #26,d1
        moveq   #8,d2
        moveq   #2,d3
        bsr.w   hud_draw_str
.hr_top_m:
        movea.l hud_buf_ptr(pc),a0
        movea.l hud_top_mask_ptr(pc),a1
        bsr.w   hud_build_strip_mask

        ; === 2. BOTTOM HUD (lines 184..199): exact 1987 arcade layout ===
        ;   [Billy 16x16] [1P Lives] [5 framed blocks]  CREDIT  1  [Jimmy 16x16] [0] [5 empty blocks]
.hr_bot:
        btst.b  #1,hr_dirty_bits
        beq.w   .hr_mark

        movea.l hud_bot_ptr(pc),a0
        move.l  a0,hud_cur_ptr
        bsr.w   hud_blt_clear_strip

        ; Left: Billy 16x16 arcade portrait (x=0..15 -> byte offset 0)
        movea.l hud_font_ptr(pc),a0
        adda.w  #512,a0
        moveq   #0,d1
        bsr.w   hud_blit_face

        ; 1P tall cyan lives digit (col 2 -> x=16..23)
        move.w  p1_lives(pc),d0
        cmpi.w  #9,d0
        ble.s   .hr_lvok
        moveq   #9,d0
.hr_lvok:
        addi.b  #'0',d0
        moveq   #2,d1
        moveq   #13,d3                  ; bright cyan tall digit!
        bsr.w   hud_draw_tall_char

        ; 1P 5-block framed blue/black energy bar (x=32..95 -> byte offset 16)
        ; Map p1_hp (0..100) -> 0..5 blocks: (hp + 19) / 20
        moveq   #0,d0
        move.w  p1_hp(pc),d0
        ble.s   .hr_hp0
        addi.w  #19,d0
        divu.w  #20,d0
        cmpi.w  #5,d0
        ble.s   .hr_hp_ok
        moveq   #5,d0
        bra.s   .hr_hp_ok
.hr_hp0:
        moveq   #0,d0
.hr_hp_ok:
        mulu.w  #320,d0
        movea.l hud_font_ptr(pc),a0
        adda.w  #768,a0
        adda.w  d0,a0
        moveq   #16,d1                  ; word 2 = x=32
        bsr.w   hud_blit_hpbar

        ; Center: "CREDIT 1" (white, col 14..21 -> 4 words!)
        lea     str_credit(pc),a0
        moveq   #14,d1
        moveq   #6,d2
        moveq   #2,d3
        bsr.w   hud_draw_str
        moveq   #0,d0
        move.w  credits(pc),d0
        moveq   #21,d1
        moveq   #6,d2
        moveq   #2,d3
        moveq   #1,d4
        bsr.w   hud_draw_num

        ; Right: Jimmy 16x16 arcade portrait (x=208..223 -> word 13 = byte offset 104)
        movea.l hud_font_ptr(pc),a0
        adda.w  #640,a0
        move.w  #104,d1
        bsr.w   hud_blit_face

        ; 2P tall cyan lives digit (col 28 -> x=224..231)
        moveq   #0,d0
        tst.w   p2_active
        beq.s   .hr_l2ok
        move.w  p2_lives(pc),d0
        cmpi.w  #9,d0
        ble.s   .hr_l2ok
        moveq   #9,d0
.hr_l2ok:
        addi.b  #'0',d0
        moveq   #28,d1
        moveq   #13,d3
        bsr.w   hud_draw_tall_char

        ; 2P 5-block framed energy bar (x=240..303 -> word 15 = byte offset 120)
        moveq   #0,d0
        tst.w   p2_active
        beq.s   .hr_hp2_ok
        move.w  p2_hp(pc),d0
        ble.s   .hr_hp2_0
        addi.w  #19,d0
        divu.w  #20,d0
        cmpi.w  #5,d0
        ble.s   .hr_hp2_ok
        moveq   #5,d0
        bra.s   .hr_hp2_ok
.hr_hp2_0:
        moveq   #0,d0
.hr_hp2_ok:
        mulu.w  #320,d0
        movea.l hud_font_ptr(pc),a0
        adda.w  #768,a0
        adda.w  d0,a0
        move.w  #120,d1
        bsr.w   hud_blit_hpbar

        movea.l hud_bot_ptr(pc),a0
        movea.l hud_bot_mask_ptr(pc),a1
        bsr.w   hud_build_strip_mask

.hr_mark:
        move.w  #3,hud_dirty_mask       ; mark both BUF0 & BUF1 for cached HUD refresh!

        movem.l (a7)+,d0-d5/a0-a1
.hr_done:
        rts

str_1p:      dc.b    "1P",0
str_2p:      dc.b    "2P",0
str_hi:      dc.b    "HI",0
str_time:    dc.b    "TIME",0
str_insert:  dc.b    "INSERT COIN",0
str_credit:  dc.b    "CREDIT",0
str_clear:   dc.b    "MISSION 1 CLEAR!",0
str_clear2:  dc.b    "MISSION 2 CLEAR!",0
str_clear3:  dc.b    "MISSION 3 CLEAR!",0
str_over:    dc.b    "GAME OVER - FIRE",0
str_bn_m1:   dc.b    "MISSION  1",0
str_bn_m2:   dc.b    "MISSION  2",0
str_bn_m3:   dc.b    "MISSION  3",0
str_bn_rdy:  dc.b    "GET READY!",0
str_bn_bon:  dc.b    "BONUS POINT 3000",0
str_bn_tbon: dc.b    "TIME BONUS",0
str_bn_go:   dc.b    "GAME  OVER",0
str_bn_sc:   dc.b    "SCORE",0
str_bn_prs:  dc.b    "PRESS START/FIRE",0
             even

; Render centered 160x32 opaque framed arcade banner (BANNER_MISSION1 / CLEAR / GAMEOVER)
; Automatically saves bg onto dstack0/1 so render_restore_dirty restores cleanly next frame!
render_draw_banner:
        move.w  banner_type(pc),d0
        beq.w   .rdb_ret
        movem.l d0-d5/a0-a1/a4,-(a7)

        ; 1. Clear 2,560 B banner buffer (solid black interior, color 0)
        movea.l banner_buf_ptr(pc),a0
        move.w  #(BANNER_BYTES/4)-1,d1
.rdb_c: clr.l   (a0)+
        dbra    d1,.rdb_c

        ; 2. Crisp 1-px white border (color 2 -> plane 1 = byte offset +2 in each 8B word group)
        movea.l banner_buf_ptr(pc),a0
        moveq   #9,d1
.rdb_t: move.w  #$ffff,2(a0)            ; top border (y=0)
        addq.l  #8,a0
        dbra    d1,.rdb_t
        movea.l banner_buf_ptr(pc),a0
        adda.w  #31*80,a0
        moveq   #9,d1
.rdb_b: move.w  #$ffff,2(a0)            ; bottom border (y=31)
        addq.l  #8,a0
        dbra    d1,.rdb_b
        movea.l banner_buf_ptr(pc),a0
        adda.w  #80,a0
        moveq   #29,d1
.rdb_s: move.w  #$8000,2(a0)            ; left border
        move.w  #$0001,74(a0)           ; right border (9*8+2)
        lea     80(a0),a0
        dbra    d1,.rdb_s

        ; 3. Draw text using shared 8x8 arcade font with row_stride=80!
        move.l  banner_buf_ptr(pc),hud_cur_ptr
        move.w  #80,hud_row_stride

        cmpi.w  #BANNER_MISSION1,d0
        beq.s   .rdb_m1
        cmpi.w  #BANNER_MISSION2,d0
        beq.s   .rdb_m2
        cmpi.w  #BANNER_MISSION3,d0
        bne.s   .rdb_cl
        lea     str_bn_m3(pc),a0
        bra.s   .rdb_mgo
.rdb_m2:
        lea     str_bn_m2(pc),a0
        bra.s   .rdb_mgo
.rdb_m1:
        lea     str_bn_m1(pc),a0
.rdb_mgo:
        moveq   #5,d1
        moveq   #6,d2
        moveq   #8,d3                   ; gold
        bsr.w   hud_draw_str
        lea     str_bn_rdy(pc),a0
        moveq   #5,d1
        moveq   #18,d2
        moveq   #2,d3                   ; white
        bsr.w   hud_draw_str
        bra.w   .rdb_blit

.rdb_cl:
        cmpi.w  #BANNER_CLEAR,d0
        bne.s   .rdb_go
        lea     str_clear(pc),a0
        cmpi.w  #1,cur_mission
        beq.s   .rdb_c2
        cmpi.w  #2,cur_mission
        bne.s   .rdb_ct
        lea     str_clear3(pc),a0
        bra.s   .rdb_ct
.rdb_c2:
        lea     str_clear2(pc),a0
.rdb_ct:
        moveq   #2,d1
        moveq   #3,d2
        moveq   #14,d3                  ; green
        bsr.w   hud_draw_str
        lea     str_bn_bon(pc),a0
        moveq   #2,d1
        moveq   #12,d2
        moveq   #8,d3                   ; gold
        bsr.w   hud_draw_str
        tst.w   clear_tally_done
        bne.s   .rdb_cp
        lea     str_bn_tbon(pc),a0
        moveq   #3,d1
        moveq   #21,d2
        moveq   #2,d3
        bsr.w   hud_draw_str
        moveq   #0,d0
        move.w  mission_time(pc),d0
        moveq   #14,d1
        moveq   #21,d2
        moveq   #13,d3                  ; cyan time remaining
        moveq   #2,d4
        bsr.w   hud_draw_num
        bra.s   .rdb_blit
.rdb_cp:
        lea     str_bn_prs(pc),a0
        moveq   #2,d1
        moveq   #21,d2
        moveq   #13,d3
        bsr.w   hud_draw_str
        bra.s   .rdb_blit

.rdb_go:
        lea     str_bn_go(pc),a0
        moveq   #5,d1
        moveq   #3,d2
        moveq   #9,d3                   ; crimson
        bsr.w   hud_draw_str
        lea     str_bn_sc(pc),a0
        moveq   #4,d1
        moveq   #12,d2
        moveq   #2,d3
        bsr.w   hud_draw_str
        move.l  p1_score(pc),d0
        moveq   #10,d1
        moveq   #12,d2
        moveq   #2,d3
        moveq   #6,d4
        bsr.w   hud_draw_num
        lea     str_bn_prs(pc),a0
        moveq   #2,d1
        moveq   #21,d2
        moveq   #8,d3
        bsr.w   hud_draw_str

.rdb_blit:
        move.w  #160,hud_row_stride
        moveq   #80,d0                  ; centered X on 320px playfield
        moveq   #76,d1                  ; centered Y on 200px playfield
        moveq   #BANNER_W_WORDS,d2
        moveq   #BANNER_H,d3
        moveq   #BANNER_W_WORDS,d4
        moveq   #$000f,d5
        movea.l banner_buf_ptr(pc),a0
        suba.l  a4,a4                   ; opaque (ZERO mask pass, <=176 words/slice!)
        bsr.w   draw_raw_masked
        movem.l (a7)+,d0-d5/a0-a1/a4
.rdb_ret:
        rts
