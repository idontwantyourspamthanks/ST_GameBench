; ============================================================================
; Double Dragon Arcade (Native 68k Atari STE) — 3D Prism Collision Engine
; Exact 68000 port of Technos Japan 1987 collision solver (21j-4.23 $41a7-$449a)
; operating on all 179 extracted arcade 3D prisms (src/col3d_data.inc).
;
; Coordinates:
;   X       = horizontal world pixel (0..map_w_px)
;   Y_depth = depth into screen (+Y = north/back, -Y = south/front)
;   Z_abs   = vertical elevation (+Z = up)
;   screen_y = C_proj - Y_depth - Z_abs
; ============================================================================

col3d_grounded:   dc.w 0                ; 1 if standing on walkable top surface
col3d_floor_z:    dc.w 0                ; PR_Z1 of highest grounded floor
col3d_floor_type: dc.w 0                ; PR_TYPE of highest grounded floor (9=conveyor)
col3d_wall:       dc.w 0                ; bit0=left, bit1=back, bit2=right, bit3=front
col3d_trig:       dc.w 0                ; 4=pit, 5=river, 6/7=M4 trap/door, else 0
col3d_climb_type: dc.w 0                ; 1=ladder, 2=fence, 3=cliff (on back-wall hit)
col3d_climb_top:  dc.w 0                ; PR_Z1 top elevation of climbable prism
col3d_climb_x:    dc.w 0                ; snap X center of climbable prism
col3d_top_climb:  dc.w 0                ; 1 if touching PR_TYPE=15 top-of-ladder strip
col3d_top_x:      dc.w 0                ; snap X center of top-of-ladder strip
col3d_pass_push:  dc.w 0                ; internal: wall pushed in current pass
col3d_pass_cnt:   dc.w 0                ; internal: pass counter (0..1)
col3d_best_d:     dc.w 0                ; internal: smallest wall penetration
col3d_best_f:     dc.w 0                ; internal: winning wall face (0=L,1=B,2=R,3=F)
col3d_tmp_z:      dc.w 0                ; internal: saved Z_abs for rise-lip check

; Header fields (col3d_m_hdr + offset, 16 bytes per mission):
;   +0  .l prism_base
;   +4  .l bucket_tbl
;   +8  .w num_buckets
;   +10 .w C_proj
;   +12 .w pit_z_min
;   +14 .w roof_z

; Return a4 = &col3d_m_hdr[cur_mission] (preserves all registers except a4)
col3d_get_hdr:
        move.w  d0,-(a7)
        move.w  cur_mission(pc),d0
        cmpi.w  #3,d0
        ble.s   .ch_ok
        moveq   #0,d0
.ch_ok: lsl.w   #4,d0
        lea     col3d_m_hdr(pc),a4
        adda.w  d0,a4
        move.w  (a7)+,d0
        rts

; Infer 3D ground elevation Z_top from (X, screen_y) using active mission prisms.
; In:  d0.w = world X, d1.w = downward screen Y
; Out: d0.w = inferred Z_top
col3d_infer_elev:
        movem.l d1-d7/a0-a4,-(a7)
        bsr.w   col3d_get_hdr           ; a4 = hdr
        move.w  d0,d4                   ; d4 = X
        move.w  d1,d5                   ; d5 = screen_y
        move.w  d4,d2
        asr.w   #7,d2                   ; bucket = X >> 7
        bpl.s   .ci_b0
        moveq   #0,d2
.ci_b0: move.w  8(a4),d3                ; num_buckets
        subq.w  #1,d3
        cmp.w   d3,d2
        ble.s   .ci_b1
        move.w  d3,d2
.ci_b1: lsl.w   #2,d2
        movea.l 4(a4),a1                ; bucket_tbl
        movea.l (a1,d2.w),a1            ; bucket word list
        movea.l 0(a4),a0                ; prism_base
        move.w  #-32768,d6              ; best_z (exact match)
        move.w  #32767,d7               ; fallback best_dist
        move.w  #256,a3                 ; fallback best_z_fb (in a3!)

.ci_lp: move.w  (a1)+,d0
        bmi.w   .ci_end
        lea     (a0,d0.w),a2
        btst.b  #0,PR_FACES(a2)         ; walkable top face?
        beq.s   .ci_lp
        cmpi.b  #15,PR_TYPE(a2)
        beq.s   .ci_lp
        move.w  PR_Z1(a2),d1            ; d1 = Z_top
        move.w  10(a4),d2               ; C_proj
        sub.w   d5,d2
        sub.w   d1,d2                   ; d2 = Y_cand = C_proj - screen_y - Z_top
        ; Compute sheared X at Y_cand
        move.w  d4,d3
        move.b  PR_SH(a2),d0
        beq.s   .ci_sh0
        cmpi.b  #1,d0
        bne.s   .ci_sh2
        add.w   d2,d3                   ; sh=1: X + Y_cand
        bra.s   .ci_sh2
.ci_sh0:
        sub.w   d2,d3                   ; sh=0: X - Y_cand
.ci_sh2:
        ; Exact containment check?
        cmp.w   PR_X0S(a2),d3
        blt.s   .ci_fb
        cmp.w   PR_X1S(a2),d3
        bge.s   .ci_fb
        cmp.w   PR_Y0(a2),d2
        blt.s   .ci_fb
        cmp.w   PR_Y1(a2),d2
        bge.s   .ci_fb
        cmp.w   d6,d1
        ble.s   .ci_lp
        move.w  d1,d6                   ; keep highest matching Z_top
        bra.s   .ci_lp
.ci_fb:
        ; Track nearest walkable prism as fallback (for test teleports / edge respawns)
        moveq   #0,d0
        cmp.w   PR_Y0(a2),d2
        bge.s   .ci_fy1
        move.w  PR_Y0(a2),d0
        sub.w   d2,d0
        bra.s   .ci_fx
.ci_fy1:
        cmp.w   PR_Y1(a2),d2
        blt.s   .ci_fx
        move.w  d2,d0
        sub.w   PR_Y1(a2),d0
        addq.w  #1,d0
.ci_fx: cmp.w   PR_X0S(a2),d3
        bge.s   .ci_fx1
        add.w   PR_X0S(a2),d0
        sub.w   d3,d0
        bra.s   .ci_fd
.ci_fx1:
        cmp.w   PR_X1S(a2),d3
        blt.s   .ci_fd
        add.w   d3,d0
        sub.w   PR_X1S(a2),d0
        addq.w  #1,d0
.ci_fd: cmp.w   d7,d0
        bge.w   .ci_lp
        move.w  d0,d7
        move.w  d1,a3
        bra.w   .ci_lp
.ci_end:
        cmpi.w  #-32768,d6
        bne.s   .ci_ok
        move.w  a3,d6
.ci_ok: move.w  d6,d0
        movem.l (a7)+,d1-d7/a0-a4
        rts

; Compute snap X center for climbable prism (a2) -> d0.w (uses arcade $43eb ladder X!)
; In: a2 = prism ptr, d4.w = current actor X, d1.w = current Y_depth
col3d_calc_climb_x:
        cmpi.b  #1,PR_TYPE(a2)
        bne.s   .ccx_ctr
        tst.w   cur_mission
        bne.s   .ccx_m2
        move.w  #522,d0
        cmpi.w  #650,d4
        blt.s   .ccx_r
        move.w  #778,d0
        rts
.ccx_m2:
        cmpi.w  #1,cur_mission
        bne.s   .ccx_ctr
        move.w  #280,d0
        cmpi.w  #480,d4
        blt.s   .ccx_r
        move.w  #686,d0
        rts
.ccx_ctr:
        move.w  PR_X0S(a2),d0
        add.w   PR_X1S(a2),d0
        asr.w   #1,d0
        cmpi.b  #1,PR_SH(a2)
        bne.s   .ccx_s0
        sub.w   d1,d0
        rts
.ccx_s0:
        tst.b   PR_SH(a2)
        bne.s   .ccx_r
        add.w   d1,d0
.ccx_r: rts

; Exact 68000 port of Technos 21j-4.23 $41a7-$449a 3D prism collision solver.
; In:  d0.w = X, d1.w = Y_depth, d2.w = Z_abs, d3.w = vz (signed)
; Out: d0.w = X, d1.w = Y_depth, d2.w = Z_abs, plus col3d_* result words.
col3d_resolve:
        movem.l d3-d7/a0-a4,-(a7)
        bsr.w   col3d_get_hdr           ; a4 = hdr
        move.w  d0,d4                   ; d4 = X
        move.w  d1,d5                   ; d5 = Y_depth
        move.w  d2,d6                   ; d6 = Z_abs
        move.w  d3,d7                   ; d7 = vz
        lea     col3d_grounded(pc),a0
        clr.l   (a0)+                   ; grounded + floor_z
        clr.l   (a0)+                   ; floor_type + wall
        clr.l   (a0)+                   ; trig + climb_type
        clr.l   (a0)+                   ; climb_top + climb_x
        clr.l   (a0)+                   ; top_climb + top_x
        clr.l   (a0)+                   ; pass_push + pass_cnt
        move.w  #-32768,col3d_floor_z

.cr_pass:
        clr.w   col3d_pass_push
        move.w  d4,d0
        asr.w   #7,d0                   ; bucket = X >> 7
        bpl.s   .cr_b0
        moveq   #0,d0
.cr_b0: move.w  8(a4),d1
        subq.w  #1,d1
        cmp.w   d1,d0
        ble.s   .cr_b1
        move.w  d1,d0
.cr_b1: lsl.w   #2,d0
        movea.l 4(a4),a1
        movea.l (a1,d0.w),a1
        movea.l 0(a4),a0

.cr_lp: move.w  (a1)+,d0
        bmi.w   .cr_pdone
        lea     (a0,d0.w),a2
        ; Fast reject Y and Z_probe BEFORE computing sheared X_s
        cmp.w   PR_Y0(a2),d5
        blt.s   .cr_lp
        cmp.w   PR_Y1(a2),d5
        bge.s   .cr_lp
        move.w  d6,d1
        subq.w  #1,d1                   ; Z_probe = Z_abs - 1 ($410f!)
        cmp.w   PR_Z0(a2),d1
        blt.s   .cr_lp
        cmp.w   PR_Z1(a2),d1
        bge.s   .cr_lp
        ; Compute sheared X_s in d0
        move.w  d4,d0
        move.b  PR_SH(a2),d2
        beq.s   .cr_sh0
        cmpi.b  #1,d2
        bne.s   .cr_sh2
        add.w   d5,d0                   ; sh=1: X + Y_depth
        bra.s   .cr_sh2
.cr_sh0:
        sub.w   d5,d0                   ; sh=0: X - Y_depth
.cr_sh2:
        ; X containment test: X0S <= X_s < X1S
        cmp.w   PR_X0S(a2),d0
        blt.s   .cr_lp
        cmp.w   PR_X1S(a2),d0
        bge.s   .cr_lp

        ; Check special trigger types first (4,5,6,7,15)
        moveq   #0,d2
        move.b  PR_TYPE(a2),d2
        cmpi.w  #4,d2
        blt.s   .cr_solid
        cmpi.w  #7,d2
        bgt.s   .cr_t15
        move.w  d2,col3d_trig
        bra.s   .cr_lp
.cr_t15:
        cmpi.w  #15,d2
        bne.s   .cr_solid
        move.w  #1,col3d_top_climb
        move.w  d0,-(a7)
        move.w  d5,d1
        bsr.w   col3d_calc_climb_x
        move.w  d0,col3d_top_x
        move.w  (a7)+,d0
        bra.s   .cr_lp

.cr_solid:
        ; Compute 6 face penetrations (masked to 255 if face bit == 0):
        ; d0 = X_s, d1 = Z_probe, d2 = PR_TYPE
        move.b  PR_FACES(a2),d3         ; face mask
        move.w  PR_Z1(a2),d2
        sub.w   d6,d2                   ; d_top = PR_Z1 - Z_abs (0..254)
        ; Pure-floor fast path (top face only — handles flat street/floors with zero side checks!)
        cmpi.b  #1,d3
        beq.w   .cr_top_win
        btst    #0,d3
        bne.s   .cr_f0
        move.w  #255,d2
.cr_f0: move.w  d2,col3d_tmp_z          ; save d_top

        ; d_min_other = min(d_left, d_back, d_right, d_front, d_bot)
        ; Track best wall face (0=L,1=B,2=R,3=F) and best wall depth
        move.w  #255,col3d_best_d
        move.w  #-1,col3d_best_f

        ; Left (bit 1): d_left = X_s - PR_X0S
        btst    #1,d3
        beq.s   .cr_f2
        move.w  d0,d2
        sub.w   PR_X0S(a2),d2
        cmp.w   col3d_best_d(pc),d2
        bge.s   .cr_f2
        move.w  d2,col3d_best_d
        move.w  #0,col3d_best_f
.cr_f2:
        ; Back/North (bit 2): d_back = Y_depth - PR_Y0
        btst    #2,d3
        beq.s   .cr_f3
        move.w  d5,d2
        sub.w   PR_Y0(a2),d2
        cmp.w   col3d_best_d(pc),d2
        bge.s   .cr_f3
        move.w  d2,col3d_best_d
        move.w  #1,col3d_best_f
.cr_f3:
        ; Right (bit 3): d_right = PR_X1S - 1 - X_s
        btst    #3,d3
        beq.s   .cr_f4
        move.w  PR_X1S(a2),d2
        subq.w  #1,d2
        sub.w   d0,d2
        cmp.w   col3d_best_d(pc),d2
        bge.s   .cr_f4
        move.w  d2,col3d_best_d
        move.w  #2,col3d_best_f
.cr_f4:
        ; Front/South (bit 4): d_front = PR_Y1 - 1 - Y_depth
        btst    #4,d3
        beq.s   .cr_f5
        move.w  PR_Y1(a2),d2
        subq.w  #1,d2
        sub.w   d5,d2
        cmp.w   col3d_best_d(pc),d2
        bge.s   .cr_f5
        move.w  d2,col3d_best_d
        move.w  #3,col3d_best_f
.cr_f5:
        ; Bottom (bit 5): d_bot = Z_probe - PR_Z0 (blocks floor snap if coming from underneath)
        move.w  col3d_best_d(pc),d0     ; d0 = min(walls)
        btst    #5,d3
        beq.s   .cr_cmp
        move.w  d1,d2
        sub.w   PR_Z0(a2),d2
        cmp.w   d0,d2
        bge.s   .cr_cmp
        move.w  d2,d0                   ; d0 = min(walls, bot)

.cr_cmp:
        ; $4282 rule: if d_top < 255 AND d_top <= min(other faces) -> FLOOR!
        move.w  col3d_tmp_z(pc),d2      ; d2 = d_top
        cmpi.w  #255,d2
        bge.s   .cr_wall
        cmp.w   d0,d2
        bgt.s   .cr_wall
        ; Top surface wins!
.cr_top_win:
        tst.w   d7                      ; vz <= 0?
        bgt.s   .cr_rise
        move.w  PR_Z1(a2),d1            ; snap Z_abs = PR_Z1
        cmp.w   col3d_floor_z(pc),d1
        blt.w   .cr_lp
        move.w  d1,d6
        move.w  d1,col3d_floor_z
        moveq   #0,d2
        move.b  PR_TYPE(a2),d2
        move.w  d2,col3d_floor_type
        move.w  #1,col3d_grounded
        bra.w   .cr_lp
.cr_rise:
        ; Actively rising (vz > 0): gently lift over lip if d_top <= 2 without killing jump
        cmpi.w  #2,d2
        bgt.w   .cr_lp
        move.w  PR_Z1(a2),d6
        bra.w   .cr_lp

.cr_wall:
        ; Solid side wall push ($4343)!
        move.w  col3d_best_f(pc),d1
        bmi.w   .cr_lp
        move.w  col3d_best_d(pc),d2
        addq.w  #1,d2
        move.w  #1,col3d_pass_push
        tst.w   d1
        bne.s   .cw_b
        sub.w   d2,d4                   ; LEFT: X -= d_left + 1
        ori.w   #1,col3d_wall
        bra.w   .cr_lp
.cw_b:  cmpi.w  #1,d1
        bne.s   .cw_r
        ; BACK: check if climbable (type 1=ladder, 2=fence, 3=cliff)!
        moveq   #0,d0
        move.b  PR_TYPE(a2),d0
        cmpi.w  #1,d0
        blt.s   .cw_bp
        cmpi.w  #3,d0
        bgt.s   .cw_bp
        move.w  d0,col3d_climb_type
        move.w  PR_Z1(a2),col3d_climb_top
        move.w  d5,d1
        bsr.w   col3d_calc_climb_x
        move.w  d0,col3d_climb_x
.cw_bp: sub.w   d2,d5                   ; BACK: Y_depth -= d_back + 1
        ori.w   #2,col3d_wall
        bra.w   .cr_lp
.cw_r:  cmpi.w  #2,d1
        bne.s   .cw_f
        add.w   d2,d4                   ; RIGHT: X += d_right + 1
        ori.w   #4,col3d_wall
        bra.w   .cr_lp
.cw_f:  add.w   d2,d5                   ; FRONT: Y_depth += d_front + 1
        ori.w   #8,col3d_wall
        bra.w   .cr_lp

.cr_pdone:
        tst.w   col3d_pass_push
        beq.s   .cr_exit
        tst.w   col3d_pass_cnt
        bne.s   .cr_exit
        move.w  #1,col3d_pass_cnt
        bra.w   .cr_pass

.cr_exit:
        move.w  d4,d0
        move.w  d5,d1
        move.w  d6,d2
        movem.l (a7)+,d3-d7/a0-a4
        rts

; Sync active player (p1_*) into 3D coords (auto-infers p1_elev if 0 or |dy| > 24).
; Out: d0.w = X, d1.w = Y_depth, d2.w = Z_abs
col3d_sync_player:
        bsr.w   col3d_get_hdr           ; a4 = hdr
        move.w  p1_x(pc),d0
        move.w  p1_y(pc),d1
        move.w  p1_elev(pc),d2
        beq.s   .csp_inf
        sub.w   p1_prev_y(pc),d1
        bpl.s   .csp_ay
        neg.w   d1
.csp_ay:
        cmpi.w  #24,d1
        ble.s   .csp_ok
.csp_inf:
        move.w  p1_y(pc),d1
        bsr.w   col3d_infer_elev
        move.w  d0,p1_elev
        move.w  p1_y(pc),p1_prev_y
        move.w  p1_x(pc),d0
.csp_ok:
        move.w  10(a4),d1               ; C_proj
        sub.w   p1_y(pc),d1
        sub.w   p1_elev(pc),d1          ; Y_depth = C_proj - p1_y - p1_elev
        move.w  p1_elev(pc),d2
        add.w   p1_z(pc),d2             ; Z_abs = p1_elev + p1_z
        rts

; Write 3D coords back to active player (p1_*), clamping X to camera viewport.
; In: d0.w = X, d1.w = Y_depth, d2.w = Z_abs
col3d_writeback_player:
        bsr.w   col3d_get_hdr           ; a4 = hdr
        move.w  cam_x(pc),d3
        addi.w  #16,d3
        cmp.w   d3,d0
        bge.s   .cwp_xr
        move.w  d3,d0
.cwp_xr:
        move.w  cam_x(pc),d3
        addi.w  #PLAY_W-16,d3
        cmp.w   d3,d0
        ble.s   .cwp_xs
        move.w  d3,d0
.cwp_xs:
        move.w  d0,p1_x
        tst.w   col3d_grounded
        beq.s   .cwp_air
        move.w  d2,p1_elev
        clr.w   p1_z
        bra.s   .cwp_y
.cwp_air:
        cmp.w   p1_elev(pc),d2
        bge.s   .cwp_abv
        move.w  d2,p1_elev              ; falling below floor -> drop screen Y smoothly!
        clr.w   p1_z
        bra.s   .cwp_y
.cwp_abv:
        sub.w   p1_elev(pc),d2
        move.w  d2,p1_z
.cwp_y:
        move.w  10(a4),d3               ; C_proj
        sub.w   d1,d3
        sub.w   p1_elev(pc),d3          ; p1_y = C_proj - Y_depth - p1_elev
        move.w  d3,p1_y
        move.w  d3,p1_prev_y
        move.w  p1_elev(pc),d3
        cmp.w   14(a4),d3               ; >= roof_z?
        blt.s   .cwp_nl
        move.w  #1,p1_on_ledge
        rts
.cwp_nl:
        clr.w   p1_on_ledge
        rts

; Sync enemy (a0, slot offset d7.w = slot*2) into 3D coords.
; Out: d0.w = X, d1.w = Y_depth, d2.w = Z_abs
col3d_sync_enemy:
        bsr.w   col3d_get_hdr           ; a4 = hdr
        lea     en_elev,a3
        move.w  (a3,d7.w),d2
        beq.s   .cse_inf
        lea     en_prev_y,a3
        move.w  EN_Y(a0),d1
        sub.w   (a3,d7.w),d1
        bpl.s   .cse_ay
        neg.w   d1
.cse_ay:
        cmpi.w  #24,d1
        ble.s   .cse_ok
.cse_inf:
        move.w  EN_X(a0),d0
        move.w  EN_Y(a0),d1
        bsr.w   col3d_infer_elev
        lea     en_elev,a3
        move.w  d0,(a3,d7.w)
        lea     en_prev_y,a3
        move.w  EN_Y(a0),(a3,d7.w)
.cse_ok:
        lea     en_elev,a3
        move.w  (a3,d7.w),d2            ; d2 = en_elev
        move.w  10(a4),d1               ; C_proj
        sub.w   EN_Y(a0),d1
        sub.w   d2,d1                   ; Y_depth = C_proj - EN_Y - en_elev
        add.w   EN_Z(a0),d2             ; Z_abs = en_elev + EN_Z
        move.w  EN_X(a0),d0
        rts

; Write 3D coords back to enemy (a0, slot offset d7.w = slot*2).
; In: d0.w = X, d1.w = Y_depth, d2.w = Z_abs
col3d_writeback_enemy:
        bsr.w   col3d_get_hdr           ; a4 = hdr
        move.w  d0,EN_X(a0)
        lea     en_elev,a3
        tst.w   col3d_grounded
        beq.s   .cwe_air
        move.w  d2,(a3,d7.w)
        clr.w   EN_Z(a0)
        bra.s   .cwe_y
.cwe_air:
        move.w  (a3,d7.w),d3
        cmp.w   d3,d2
        bge.s   .cwe_abv
        move.w  d2,(a3,d7.w)            ; falling below floor!
        clr.w   EN_Z(a0)
        bra.s   .cwe_y
.cwe_abv:
        sub.w   d3,d2
        move.w  d2,EN_Z(a0)
.cwe_y:
        move.w  (a3,d7.w),d2
        move.w  10(a4),d3               ; C_proj
        sub.w   d1,d3
        sub.w   d2,d3
        move.w  d3,EN_Y(a0)
        lea     en_prev_y,a3
        move.w  d3,(a3,d7.w)
        cmp.w   14(a4),d2               ; >= roof_z?
        blt.s   .cwe_nl
        move.w  #1,EN_ON_LEDGE(a0)
        rts
.cwe_nl:
        clr.w   EN_ON_LEDGE(a0)
        rts

; Check if any solid walkable floor exists underneath (X, Y_depth) with
; pit_z_min < PR_Z1 <= Z_abs (lets walking AI avoid deadly pit voids while
; still stepping off elevated blocks/girders onto lower solid decks).
; In:  d0.w = X, d1.w = Y_depth, d2.w = Z_abs, a4 = hdr
; Out: d0.w = 1 if safe floor underneath, 0 if deadly pit void
; Preserves: d1-d7/a0-a4
col3d_floor_below:
        movem.l d1-d4/a0-a2,-(a7)
        move.w  d0,d3                   ; d3 = X
        asr.w   #7,d0                   ; bucket = X >> 7
        bpl.s   .cfb_b0
        moveq   #0,d0
.cfb_b0:
        move.w  8(a4),d4                ; num_buckets
        subq.w  #1,d4
        cmp.w   d4,d0
        ble.s   .cfb_b1
        move.w  d4,d0
.cfb_b1:
        lsl.w   #2,d0
        movea.l 4(a4),a1                ; bucket_tbl
        movea.l (a1,d0.w),a1            ; bucket word list
        movea.l 0(a4),a0                ; prism_base
.cfb_lp:
        move.w  (a1)+,d0
        bmi.s   .cfb_no
        lea     (a0,d0.w),a2
        btst.b  #0,PR_FACES(a2)         ; walkable top face?
        beq.s   .cfb_lp
        cmpi.b  #15,PR_TYPE(a2)         ; ignore top-of-ladder strip
        beq.s   .cfb_lp
        move.w  PR_Z1(a2),d4
        cmp.w   12(a4),d4               ; PR_Z1 > pit_z_min?
        ble.s   .cfb_lp
        cmp.w   d2,d4                   ; PR_Z1 <= Z_abs?
        bgt.s   .cfb_lp
        cmp.w   PR_Y0(a2),d1            ; Y_depth in [Y0, Y1)?
        blt.s   .cfb_lp
        cmp.w   PR_Y1(a2),d1
        bge.s   .cfb_lp
        move.w  d3,d0                   ; compute sheared X_s at Y_depth
        move.b  PR_SH(a2),d4
        beq.s   .cfb_sh0
        cmpi.b  #1,d4
        bne.s   .cfb_sh2
        add.w   d1,d0                   ; sh=1: X + Y_depth
        bra.s   .cfb_sh2
.cfb_sh0:
        sub.w   d1,d0                   ; sh=0: X - Y_depth
.cfb_sh2:
        cmp.w   PR_X0S(a2),d0
        blt.s   .cfb_lp
        cmp.w   PR_X1S(a2),d0
        bge.s   .cfb_lp
        moveq   #1,d0
        bra.s   .cfb_ret
.cfb_no:
        moveq   #0,d0
.cfb_ret:
        movem.l (a7)+,d1-d4/a0-a2
        rts
