SORT_BUF    .equ    $F1C7E0         ; 1952 bytes in Jerry DSP SRAM (244 x 8-byte sort entries)
MAT_Q14     .equ    $F1CF80         ; 36 bytes in Jerry DSP SRAM (9 x Q14 matrix ints)

; Jerry DSP 3D Vertex Transform Kernel (ported from tom_xform.s)
xform_entry:
    movei   #XFORM_PARAMS, r20
    load    (r20), r21              ; r21 = mode (0 or 1)
    addqt   #4, r20
    load    (r20), r22              ; r22 = src_ptr (a4 or a0)
    addqt   #4, r20
    load    (r20), r23              ; r23 = cam_x
    addqt   #4, r20
    load    (r20), r24              ; r24 = cam_y (float)
    addqt   #4, r20
    load    (r20), r25              ; r25 = cam_z
    addqt   #4, r20
    load    (r20), r26              ; r26 = mat_ptr
    addqt   #4, r20
    load    (r20), r27              ; r27 = fov_scale
    addqt   #4, r20                 ; r20 = &done_flag

    movei   #LOG_TAB, r28
    movei   #ALOG_TAB, r29
    movei   #$280, r10              ; Damocles vertex array stride ($280)
    moveq   #4, r19                 ; mode 0 slot = 4 (or mode 1 end)

    cmpq    #4, r21
    jr      ne, .xf_chk_m5
    nop
    movei   #.xf_mode4, r1
    jump    (r1)
    nop
.xf_chk_m5:
    cmpq    #5, r21
    jr      ne, .xf_chk_m9
    nop
    movei   #.xf_mode5, r1
    jump    (r1)
    nop
.xf_chk_m9:
    cmpq    #9, r21
    jr      ne, .xf_setup_mat
    nop
    movei   #.xf_mode9, r1
    jump    (r1)
    nop
.xf_setup_mat:
    ; Convert 9 matrix Damocles floats at (r26) -> Q14 signed ints in MAT_Q14 ($F1CF80)
    ; Fast-skip if (r26, m0, m2) match cached MAT_Q14 (same camera matrix across ~100 batches/frame!)
    movei   #MAT_Q14+36, r14
    load    (r14), r0               ; cached mat_ptr
    cmp     r26, r0
    jr      eq, .xf_m_c1
    nop
    movei   #.xf_m_do, r1
    jump    (r1)
    nop
.xf_m_c1:
    addqt   #4, r14
    load    (r14), r0               ; cached m0
    load    (r26), r1
    cmp     r1, r0
    jr      ne, .xf_m_do
    nop
    addqt   #4, r14
    load    (r14), r0               ; cached m2
    move    r26, r1
    addqt   #8, r1
    load    (r1), r1
    cmp     r1, r0
    jr      ne, .xf_m_do
    nop
    movei   #.xf_m_cached, r1
    jump    (r1)
    nop
.xf_m_do:
    movei   #MAT_Q14+36, r14
    store   r26, (r14)
    addqt   #4, r14
    load    (r26), r0
    store   r0, (r14)
    addqt   #4, r14
    move    r26, r1
    addqt   #8, r1
    load    (r1), r0
    store   r0, (r14)
    movei   #MAT_Q14, r14
    move    r26, r15
    moveq   #8, r13
.xf_m_lp:
    load    (r15), r0
    addqt   #4, r15
    move    r0, r1
    sharq   #16, r1                 ; exp (signed)
    shlq    #16, r0
    sharq   #16, r0                 ; mant (signed)
    moveq   #0, r2
    subqt   #15, r2                 ; -15
    cmp     r2, r1                  ; exp < -15?
    jr      pl, .xf_m_nz
    nop
    moveq   #0, r0
    jr      .xf_m_st
    nop
.xf_m_nz:
    moveq   #0, r2
    subqt   #2, r2
    sub     r1, r2                  ; shift = -(exp + 2)
    sha     r2, r0
.xf_m_st:
    store   r0, (r14)
    addqt   #4, r14
    subq    #1, r13
    movei   #.xf_m_lp, r1
    jump    pl, (r1)
    nop
.xf_m_cached:

    ; Convert fov_scale (r27) -> integer exponent (r27 = fov_exp)
    sharq   #16, r27

    cmpq    #2, r21
    jr      mi, .xf_m01
    nop
    cmpq    #6, r21
    jr      eq, .xf_m01             ; Mode 6 (terrain) also converts cam_y float -> int32
    nop
    movei   #.xf_chk_m3, r1
    jump    (r1)
    nop
.xf_m01:
    ; Mode 0, 1, or 6: convert cam_y (r24) from Damocles float -> 32-bit signed int
    move    r24, r0
    move    r0, r1
    sharq   #16, r1                 ; exp
    shlq    #16, r0
    sharq   #16, r0                 ; mant
    moveq   #0, r2
    subqt   #15, r2
    cmp     r2, r1
    jr      pl, .xf_cy_nz
    nop
    moveq   #0, r24
    jr      .xf_cy_ok
    nop
.xf_cy_nz:
    moveq   #12, r2
    sub     r1, r2                  ; shift = 12 - exp
    sha     r2, r0
    move    r0, r24
.xf_cy_ok:
    cmpq    #0, r21
    jr      nz, .xf_go_m1i
    nop
    movei   #.xf_loop, r1
    jump    (r1)
    nop
.xf_go_m1i:
    movei   #.xf_m1_init, r1        ; Mode 1 & Mode 6 both start r19 = r22!
    jump    (r1)
    nop
.xf_chk_m3:
    cmpq    #2, r21
    jr      ne, .xf_chk_m3b
    nop
    ; Mode 2: cache rot_mode (XFORM_PARAMS+48) in r28 once per batch (no per-vertex DRAM read!)
    move    r20, r1
    addqt   #20, r1
    load    (r1), r28
    movei   #.xf_loop, r1
    jump    (r1)
    nop
.xf_chk_m3b:
    cmpq    #3, r21
    jr      ne, .xf_chk_m8
    nop
    movei   #$104, r19              ; Mode 3 (roads): start at slot $104
    movei   #.xf_loop, r1
    jump    (r1)
    nop
.xf_chk_m8:
    cmpq    #8, r21
    jr      ne, .xf_go_main
    nop
    movei   #$204, r19              ; Mode 8 (3D signs): start at slot $204
.xf_go_main:
    movei   #.xf_loop, r1
    jump    (r1)
    nop
.xf_m1_init:
    move    r22, r19                ; Mode 1 (down to 4) or Mode 6 (up to $100)

; ---------------------------------------------------------------------------
; Main per-vertex loop
; ---------------------------------------------------------------------------
.xf_loop:
    cmpq    #0, r21
    jr      nz, .xf_chk_1
    nop
    movei   #.xf_m0_go, r1
    jump    (r1)
    nop
.xf_chk_1:
    cmpq    #1, r21
    jr      nz, .xf_chk_2
    nop
    movei   #.xf_mode1, r1
    jump    (r1)
    nop
.xf_chk_2:
    cmpq    #2, r21
    jr      nz, .xf_chk_3
    nop
    movei   #.xf_mode2, r1
    jump    (r1)
    nop
.xf_chk_3:
    cmpq    #3, r21
    jr      nz, .xf_chk_6
    nop
    movei   #.xf_mode3, r1
    jump    (r1)
    nop
.xf_chk_6:
    cmpq    #6, r21
    jr      nz, .xf_chk_7
    nop
    movei   #.xf_mode6, r1
    jump    (r1)
    nop
.xf_chk_7:
    cmpq    #7, r21
    jr      nz, .xf_chk_8
    nop
    movei   #.xf_mode7, r1
    jump    (r1)
    nop
.xf_chk_8:
    movei   #.xf_mode8, r1
    jump    (r1)
    nop
.xf_m0_go:

    ; Mode 0: read (x.w, z.w) from (r22); stop if x == $8000
    loadw   (r22), r0               ; vx (unsigned 16)
    addqt   #2, r22
    moveq   #1, r1
    shlq    #15, r1                 ; $8000
    cmp     r1, r0
    jr      ne, .m0_cont
    nop
    movei   #.xf_done_m0, r1
    jump    (r1)
    nop
.m0_cont:
    shlq    #16, r0                 ; vx << 16
    add     r23, r0                 ; vx_32 + cam_x
    move    r0, r16                 ; save vx
    loadw   (r22), r0               ; vz
    addqt   #2, r22
    shlq    #16, r0
    add     r25, r0                 ; vz_32 + cam_z
    movei   #.xf_conv_xz, r1
    jump    (r1)
    nop

.xf_mode1:
    ; Mode 1: read 32-bit x at $140(r19) and z at $240(r19)
    movei   #$140, r1
    add     r19, r1
    load    (r1), r0
    sub     r23, r0                 ; vx - cam_x
    shlq    #4, r0
    sharq   #4, r0
    move    r0, r16                 ; save vx
    movei   #$240, r1
    add     r19, r1
    load    (r1), r0
    sub     r25, r0                 ; vz - cam_z
    shlq    #4, r0
    sharq   #4, r0

.xf_conv_xz:
    move    r0, r18                 ; vz (int32)
    move    r24, r17                ; vy = cam_y (int32)
    movei   #.xf_mat, r1
    jump    (r1)
    nop

.xf_mode2:
    ; Mode 2: (x.w, y.w, z.w) from (r22); stop if x == $8000
    ; Supports XFORM_PARAMS+48 (rot_mode):
    ;   0 = unrotated, 1 = yaw XZ (all verts), 2/3/4 = door XY/XZ/YZ (y.w < 0), 5 = door closed (not.w y.w)
    loadw   (r22), r0
    addqt   #2, r22
    moveq   #1, r1
    shlq    #15, r1                 ; $8000
    cmp     r1, r0
    jr      ne, .m2_cont
    nop
    movei   #.xf_done_m0, r1
    jump    (r1)
    nop
.m2_cont:
    shlq    #16, r0
    sharq   #16, r0
    move    r0, r16                 ; x (signed 16 in 32)
    loadw   (r22), r0
    addqt   #2, r22
    shlq    #16, r0
    sharq   #16, r0
    move    r0, r17                 ; y (signed 16 in 32)
    loadw   (r22), r0
    addqt   #2, r22
    shlq    #16, r0
    sharq   #16, r0
    move    r0, r18                 ; z (signed 16 in 32)

    ; rot_mode cached in r28 at batch entry (bits 0..2 = mode, bit 7 = skip_floats)
    move    r28, r8
    moveq   #7, r1
    and     r1, r8                  ; r8 = rot_mode (0..5)
    cmpq    #0, r8
    jr      nz, .m2_chk_yaw
    nop
    movei   #.m2_add_cam, r14
    jump    (r14)
    nop
.m2_chk_yaw:
    cmpq    #1, r8
    jr      nz, .m2_chk_door
    nop
    movei   #.m2_yaw, r14
    jump    (r14)
    nop
.m2_chk_door:
    ; Door modes (2..5): only y.w < 0 is hinged; y.w >= 0 is unrotated
    cmpq    #0, r17
    jr      mi, .m2_hinged
    nop
    movei   #.m2_add_cam, r14
    jump    (r14)
    nop
.m2_hinged:
    not     r17
    shlq    #16, r17
    sharq   #16, r17
    cmpq    #5, r8
    jr      ne, .m2_door_rot
    nop
    movei   #.m2_add_cam, r14
    jump    (r14)
    nop
.m2_door_rot:
    ; Load sin (r2), cos (r3), pivot_a (r9), pivot_b (r11)
    move    r20, r1
    addqt   #4, r1
    load    (r1), r2                ; sin
    addqt   #4, r1
    load    (r1), r3                ; cos
    addqt   #4, r1
    load    (r1), r9                ; pivot_a
    addqt   #4, r1
    load    (r1), r11               ; pivot_b
    cmpq    #2, r8
    jr      nz, .m2_chk_dxz
    nop
    movei   #.m2_dxy, r14
    jump    (r14)
    nop
.m2_chk_dxz:
    cmpq    #3, r8
    jr      nz, .m2_dyz
    nop
    movei   #.m2_dxz, r14
    jump    (r14)
    nop
.m2_dyz:
    ; rot_mode == 4: YZ (A=y, B=z)
    move    r17, r0
    sub     r9, r0
    move    r18, r1
    sub     r11, r1
    movei   #.rot2d, r4
    move    pc, r30
    addqt   #6, r30
    jump    (r4)
    nop
    add     r9, r0
    add     r11, r1
    move    r0, r17
    move    r1, r18
    movei   #.m2_add_cam, r14
    jump    (r14)
    nop
.m2_dxy:
    ; rot_mode == 2: XY (A=x, B=y)
    move    r16, r0
    sub     r9, r0
    move    r17, r1
    sub     r11, r1
    movei   #.rot2d, r4
    move    pc, r30
    addqt   #6, r30
    jump    (r4)
    nop
    add     r9, r0
    add     r11, r1
    move    r0, r16
    move    r1, r17
    movei   #.m2_add_cam, r14
    jump    (r14)
    nop
.m2_dxz:
    ; rot_mode == 3: XZ (A=z, B=x)
    move    r18, r0
    sub     r9, r0
    move    r16, r1
    sub     r11, r1
    movei   #.rot2d, r4
    move    pc, r30
    addqt   #6, r30
    jump    (r4)
    nop
    add     r9, r0
    add     r11, r1
    move    r0, r18
    move    r1, r16
    movei   #.m2_add_cam, r14
    jump    (r14)
    nop
.m2_yaw:
    ; rot_mode == 1: yaw XZ (A=z, B=x), pivot = (0, 0)
    move    r20, r1
    addqt   #4, r1
    load    (r1), r2                ; sin
    addqt   #4, r1
    load    (r1), r3                ; cos
    move    r18, r0                 ; A = z
    move    r16, r1                 ; B = x
    movei   #.rot2d, r4
    move    pc, r30
    addqt   #6, r30
    jump    (r4)
    nop
    move    r0, r18                 ; new z
    move    r1, r16                 ; new x

.m2_add_cam:
    add     r23, r16                ; vx + cam_x
    add     r24, r17                ; vy + cam_y
    add     r25, r18                ; vz + cam_z
.xf_m23_i2f:
    movei   #.xf_mat, r1
    jump    (r1)
    nop

.xf_mode3:
    ; Mode 3 (roads): (x.w, y.w, z.w) from (r22), slot r19=$104+; stop if x==$8000/$8001
    loadw   (r22), r16
    addqt   #2, r22
    moveq   #1, r1
    shlq    #15, r1                 ; $8000
    cmp     r1, r16
    jr      eq, .m3_done
    nop
    addqt   #1, r1                  ; $8001
    cmp     r1, r16
    jr      ne, .m3_read_yz
    nop
.m3_done:
    movei   #.xf_done_m0, r1
    jump    (r1)
    nop
.m3_read_yz:
    loadw   (r22), r17
    addqt   #2, r22
    loadw   (r22), r18
    addqt   #2, r22
    movei   #$1242, r1
    add     r19, r1
    loadw   (r1), r0                ; active flag ($1242(a0) == 0 -> active)
    cmpq    #0, r0
    jr      eq, .m3_active
    nop
    movei   #.xf_next, r1
    jump    (r1)
    nop
.m3_active:
    btst    #15, r17                ; y.w < 0 -> animated/hinged vertex
    jr      nz, .m3_hinged
    nop
    movei   #.m3_static, r14
    jump    (r14)
    nop
.m3_hinged:
    ; If door angle ($7888.b at XFORM_PARAMS+48) == 0, just not.w y.w and continue!
    move    r20, r1
    addqt   #20, r1
    load    (r1), r0
    cmpq    #0, r0
    jr      nz, .m3_abort
    nop
    not     r17
    jr      .m3_static
    nop
.m3_abort:
    moveq   #1, r22
    shlq    #31, r22                ; $80000000 abort sentinel
    movei   #.xf_done_m0, r1
    jump    (r1)
    nop
.m3_static:
    shlq    #16, r16
    sharq   #16, r16
    move    r20, r1
    addqt   #4, r1                  ; XFORM_PARAMS+32 = scale_x
    load    (r1), r0
    imult   r0, r16
    add     r23, r16
    shlq    #16, r17
    sharq   #16, r17
    addqt   #4, r1                  ; XFORM_PARAMS+36 = scale_y
    load    (r1), r0
    imult   r0, r17
    add     r24, r17
    shlq    #16, r18
    sharq   #16, r18
    addqt   #4, r1                  ; XFORM_PARAMS+40 = scale_z
    load    (r1), r0
    imult   r0, r18
    add     r25, r18
    movei   #.xf_mat, r1
    jump    (r1)
    nop

; ---------------------------------------------------------------------------
; Native integer 3x3 matrix transform + hardware div projection (zero DRAM LUT reads)
; Inputs: r16=vx, r17=vy, r18=vz (32-bit signed ints), MAT_Q14 ($F1CF80), r27=fov_exp
; ---------------------------------------------------------------------------
.xf_mat:
    ; Compute m = abs(vx) | abs(vy) | abs(vz)
    move    r16, r0
    abs     r0
    move    r17, r1
    abs     r1
    or      r1, r0
    move    r18, r1
    abs     r1
    or      r1, r0
    jr      z, .xm_zero
    nop
    movei   #.xm_nz, r1
    jump    (r1)
    nop
.xm_zero:
    ; All zero -> store 0 floats ($FF001000) & project (160, 68)
    movei   #$FF001000, r0
    movei   #$340, r1
    add     r19, r1
    store   r0, (r1)
    add     r10, r1
    store   r0, (r1)
    add     r10, r1
    store   r0, (r1)
    moveq   #0, r5
    moveq   #0, r6
    moveq   #0, r7
    movei   #.xf_proj_zero, r1
    jump    (r1)
    nop
.xm_nz:
    normi   r0, r8                  ; r8 = msb - 23
    addqt   #10, r8                 ; sh = msb - 13 -> |v_s| <= 16383 (15-bit)
    move    r16, r4
    sha     r8, r4                  ; vx_s
    move    r17, r5
    sha     r8, r5                  ; vy_s
    move    r18, r6
    sha     r8, r6                  ; vz_s

    movei   #MAT_Q14, r14
    ; Row 0 -> z_s (r7)
    load    (r14), r0
    addqt   #4, r14
    imult   r4, r0
    load    (r14), r1
    addqt   #4, r14
    imult   r5, r1
    add     r1, r0
    load    (r14), r1
    addqt   #4, r14
    imult   r6, r1
    add     r1, r0
    sharq   #14, r0
    move    r0, r7                  ; r7 = z_s

    ; Row 1 -> x_s (r12)
    load    (r14), r0
    addqt   #4, r14
    imult   r4, r0
    load    (r14), r1
    addqt   #4, r14
    imult   r5, r1
    add     r1, r0
    load    (r14), r1
    addqt   #4, r14
    imult   r6, r1
    add     r1, r0
    sharq   #14, r0
    move    r0, r12                 ; r12 = x_s

    ; Row 2 -> y_s (r13)
    load    (r14), r0
    addqt   #4, r14
    imult   r4, r0
    load    (r14), r1
    addqt   #4, r14
    imult   r5, r1
    add     r1, r0
    load    (r14), r1
    imult   r6, r1
    add     r1, r0
    sharq   #14, r0
    move    r0, r13                 ; r13 = y_s

    ; Unshift to 32-bit ints; skip 3D float stores ($340/$5c0/$840) for Mode 8 (3D signs)
    ; or far Mode 2 objects (bit 7 of r28) when z_s >= 0!
    cmpq    #0, r7
    jr      mi, .xm_st3d
    nop
    cmpq    #8, r21
    jr      eq, .xm_skip3d
    nop
    cmpq    #2, r21
    jr      ne, .xm_st3d
    nop
    btst    #7, r28
    jr      z, .xm_st3d
    nop
.xm_skip3d:
    movei   #.xf_proj, r1
    jump    (r1)
    nop
.xm_st3d:
    neg     r8
    movei   #.i2f, r11
    cmpq    #7, r21
    jr      ne, .xm_stxy
    nop
    movei   #.xm_stz, r1
    jump    (r1)                    ; Mode 7 only needs $840(r19) z_cam float!
    nop
.xm_stxy:
    move    r12, r0
    sha     r8, r0
    move    pc, r30
    addqt   #6, r30
    jump    (r11)
    nop
    movei   #$340, r1
    add     r19, r1
    store   r0, (r1)                ; x_cam float

    move    r13, r0
    sha     r8, r0
    move    pc, r30
    addqt   #6, r30
    jump    (r11)
    nop
    movei   #$5c0, r1
    add     r19, r1
    store   r0, (r1)                ; y_cam float

.xm_stz:
    move    r7, r0
    sha     r8, r0
    move    r0, r15                 ; r15 = z_cam int32
    move    pc, r30
    addqt   #6, r30
    jump    (r11)
    nop
    movei   #$840, r1
    add     r19, r1
    store   r0, (r1)                ; z_cam float

    ; Near-clip: if z_cam < 0, store $80 at $1240(r19)
    cmpq    #0, r15
    jr      pl, .xf_proj
    nop
    add     r10, r1                 ; $ac0
    add     r10, r1                 ; $d40
    add     r10, r1                 ; $fc0
    add     r10, r1                 ; $1240(r19)
    movei   #$80, r2
    storeb  r2, (r1)
    movei   #.xf_next, r1
    jump    (r1)
    nop

.xf_proj:
    cmpq    #0, r7                  ; z_s == 0?
    jr      nz, .xp_div
    nop
.xf_proj_zero:
    movei   #$7FFF, r12
    cmpq    #0, r12
    move    r12, r13
    movei   #.xp_store, r1
    jump    (r1)
    nop
.xp_div:
    ; 1-div reciprocal projection: z_s in [1..28376] -> z_norm in [8192..16383]
    ; inv_z = (1<<27)/z_norm in [8192..16384] -> (|v_s| * inv_z) >> (26 + sh_z - fov_exp)
    normi   r7, r4                  ; r4 = msb(z_s) - 23
    addqt   #10, r4                 ; sh_z = msb(z_s) - 13
    move    r7, r0
    sha     r4, r0                  ; z_norm in [8192..16383]
    movei   #$08000000, r6          ; 1 << 27
    div     r0, r6                  ; r6 = inv_z in [8192..16384]
    addqt   #26, r4                 ; 26 + sh_z (1 bit less than 27 for rounding!)
    sub     r27, r4                 ; r4 = sh_p_m1 = 26 + sh_z - fov_exp
    movei   #$7FFF, r8

    ; xi = 160 - round((x_s * 2^fov_exp) / z_s)
    move    r12, r0
    abs     r0
    imult   r6, r0                  ; |x_s| * inv_z (<= 464M < 2^31)
    sha     r4, r0
    addqt   #1, r0
    sharq   #1, r0
    cmp     r8, r0
    jr      mi, .xp_x_ok
    nop
    move    r8, r0
.xp_x_ok:
    cmpq    #0, r12
    jr      pl, .xp_x_pos
    nop
    neg     r0
.xp_x_pos:
    movei   #160, r1
    sub     r0, r1
    move    r1, r12                 ; r12 = xi

    ; yi = 68 + round((y_s * 2^fov_exp) / z_s)
    move    r13, r0
    abs     r0
    imult   r6, r0                  ; |y_s| * inv_z (<= 464M < 2^31)
    sha     r4, r0
    addqt   #1, r0
    sharq   #1, r0
    cmp     r8, r0
    jr      mi, .xp_y_ok
    nop
    move    r8, r0
.xp_y_ok:
    cmpq    #0, r13
    jr      pl, .xp_y_pos
    nop
    neg     r0
.xp_y_pos:
    movei   #68, r1
    add     r0, r1
    move    r1, r13                 ; r13 = yi

.xp_store:
    ; Skip $ac0/$d40 float stores for ALL modes! (.jpf_clip / .jlf_slow populate on-demand from $fc0)
    movei   #$fc0, r14
    add     r19, r14
.xp_st_pk:
    move    r12, r2
    shlq    #16, r2
    move    r13, r3
    shlq    #16, r3
    shrq    #16, r3
    or      r3, r2
    store   r2, (r14)

    ; Outcode: +1 if xi<0 or >=320, +4 if xi<0, +2 if yi<0 or >=136, +8 if yi<0
    moveq   #0, r2
    cmpq    #0, r12
    jr      pl, .oc_xp
    nop
    addqt   #5, r2
    jr      .oc_y
    nop
.oc_xp:
    movei   #320, r3
    cmp     r3, r12
    jr      mi, .oc_y
    nop
    addqt   #1, r2
.oc_y:
    cmpq    #0, r13
    jr      pl, .oc_yp
    nop
    addqt   #10, r2
    jr      .oc_st
    nop
.oc_yp:
    movei   #136, r3
    cmp     r3, r13
    jr      mi, .oc_st
    nop
    addqt   #2, r2
.oc_st:
    shlq    #2, r2
    movei   #dsp_oc_tbl, r3
    add     r2, r3
    load    (r3), r2                ; 32-bit load from internal DSP SRAM!
    add     r10, r14                ; r14 was $fc0(r19) -> now $1240(r19)
    storeb  r2, (r14)

.xf_next:
    cmpq    #1, r21
    jr      ne, .xf_next_chk6
    nop
    subq    #4, r19
    jr      nz, .xf_go_loop_1
    nop
    movei   #.xf_done_m1, r1
    jump    (r1)
    nop
.xf_go_loop_1:
    movei   #.xf_loop, r1
    jump    (r1)
    nop
.xf_next_chk6:
    cmpq    #6, r21
    jr      ne, .xf_next_chk7
    nop
    addqt   #4, r19
    movei   #$100, r1
    cmp     r1, r19
    jr      eq, .xf_done_m1
    nop
    jr      .xf_go_loop
    nop
.xf_next_chk7:
    cmpq    #7, r21
    jr      eq, .xf_go_loop
    nop
.xf_next_m0:
    addqt   #4, r19
.xf_go_loop:
    movei   #.xf_loop, r1
    jump    (r1)
    nop

.xf_done_m1:
    moveq   #1, r22
.xf_done_m0:
    store   r22, (r20)              ; done_flag = final a4 (or 1)
    movei   #dsp_idle, r1
    jump    (r1)
    nop

; ---------------------------------------------------------------------------
; Subroutine: .proj_axis — r0 = cam_coord, r1 = center_const, r2 = neg_flag
; Returns r0 = float, r11 = int16
; ---------------------------------------------------------------------------
.proj_axis:
    move    r30, r31
    move    r1, r8                  ; save center_const
    move    r2, r9                  ; save neg_flag
    move    r15, r1
    movei   #.fdiv, r2
    move    pc, r30
    addqt   #6, r30
    jump    (r2)
    nop
    add     r27, r0                 ; + fov_scale
    cmpq    #0, r9
    jr      z, .pa_noneg
    nop
    move    r0, r1
    neg     r1
    shlq    #16, r1
    shrq    #16, r1
    shrq    #16, r0
    shlq    #16, r0
    or      r1, r0
.pa_noneg:
    move    r8, r1
    movei   #.fadd, r2
    move    pc, r30
    addqt   #6, r30
    jump    (r2)
    nop
    move    r0, r8                  ; save float
    movei   #.f2i, r2
    move    pc, r30
    addqt   #6, r30
    jump    (r2)
    nop
    move    r0, r11                 ; int16
    move    r8, r0                  ; float
    jump    (r31)
    nop

; ---------------------------------------------------------------------------
; Subroutine: .dot_row — computes fadd(fadd(fmul(m0,fx), fmul(m1,fy)), fmul(m2,fz))
; Advances r14 by 12. Preserves r12..r19, r20..r29. Uses r31 for return.
; ---------------------------------------------------------------------------
.dot_row:
    move    r30, r31
    movei   #.fmul, r8
    movei   #.fadd, r9

    load    (r14), r0
    addqt   #4, r14
    move    r16, r1
    move    pc, r30
    addqt   #6, r30
    jump    (r8)
    nop
    move    r0, r11                 ; t0

    load    (r14), r0
    addqt   #4, r14
    move    r17, r1
    move    pc, r30
    addqt   #6, r30
    jump    (r8)
    nop
    move    r11, r1
    move    pc, r30
    addqt   #6, r30
    jump    (r9)
    nop
    move    r0, r11                 ; t0 + t1

    load    (r14), r0
    addqt   #4, r14
    move    r18, r1
    move    pc, r30
    addqt   #6, r30
    jump    (r8)
    nop
    move    r11, r1
    move    pc, r30
    addqt   #6, r30
    jump    (r9)
    nop
    jump    (r31)
    nop

; ---------------------------------------------------------------------------
; Subroutine: .rot2d — (A=r0, B=r1, sin=r2, cos=r3) -> (new_A=r0, new_B=r1)
; Matches 68000: ((A*cos - B*sin) >> 16) << 1, ((A*sin + B*cos) >> 16) << 1
; ---------------------------------------------------------------------------
.rot2d:
    move    r0, r4
    imult   r3, r4                  ; A * cos
    move    r1, r5
    imult   r2, r5                  ; B * sin
    sub     r5, r4
    sharq   #16, r4
    shlq    #1, r4
    shlq    #16, r4
    sharq   #16, r4

    move    r0, r6
    imult   r2, r6                  ; A * sin
    move    r1, r7
    imult   r3, r7                  ; B * cos
    add     r7, r6
    sharq   #16, r6
    shlq    #1, r6
    shlq    #16, r6
    sharq   #16, r6

    move    r4, r0
    move    r6, r1
    jump    (r30)
    nop

; ---------------------------------------------------------------------------
; Subroutine: .i2f — r0 (32-bit signed int) -> r0 (Damocles float)
; ---------------------------------------------------------------------------
.i2f:
    moveq   #0, r2                  ; sign = 0
    cmpq    #0, r0
    jr      nz, .i2f_nz
    nop
    movei   #$FF001000, r0
    jump    (r30)
    nop
.i2f_nz:
    jr      pl, .i2f_pos
    nop
    neg     r0
    moveq   #1, r2
.i2f_pos:
    normi   r0, r1                  ; r1 = msb - 23
    sha     r1, r0                  ; bit 23 = 1
    shrq    #11, r0                 ; bit 12 = 1 ($1000..$1FFF)
    movei   #$1FFE, r3
    and     r3, r0
    addqt   #23, r1                 ; exp = r1 + 23
    cmpq    #0, r2
    jr      z, .i2f_pack
    nop
    neg     r0
    shlq    #16, r0
    shrq    #16, r0
.i2f_pack:
    shlq    #16, r1
    or      r1, r0
    jump    (r30)
    nop

; ---------------------------------------------------------------------------
; Subroutine: .fmul / .fdiv — r0 = f0, r1 = f1 -> r0
; ---------------------------------------------------------------------------
.fmul:
    moveq   #0, r4
    jr      .fmd_go
    nop
.fdiv:
    moveq   #1, r4
.fmd_go:
    move    r0, r2
    shlq    #16, r2
    sharq   #16, r2
    add     r28, r2
    loadw   (r2), r2                ; log0
    shrq    #16, r0
    shlq    #16, r0
    or      r2, r0

    move    r1, r3
    shlq    #16, r3
    sharq   #16, r3
    add     r28, r3
    loadw   (r3), r3                ; log1
    shrq    #16, r1
    shlq    #16, r1
    or      r3, r1

    cmpq    #0, r4
    jr      nz, .fmd_sub
    nop
    add     r1, r0
    jr      .fmd_alog
    nop
.fmd_sub:
    sub     r1, r0
.fmd_alog:
    move    r0, r2
    shlq    #16, r2
    shrq    #16, r2                 ; low 16 bits
    move    r2, r3
    shrq    #4, r2
    shlq    #12, r3
    or      r3, r2
    movei   #$1FFE, r3
    and     r3, r2
    add     r29, r2
    loadw   (r2), r2
    shrq    #16, r0
    shlq    #16, r0
    or      r2, r0
    jump    (r30)
    nop

; ---------------------------------------------------------------------------
; Subroutine: .fadd — r0 = a, r1 = b -> r0 (exact match to $04bd34)
; ---------------------------------------------------------------------------
.fadd:
    cmp     r0, r1                  ; r1 - r0
    jr      mi, .fa_ord
    nop
    move    r0, r2
    move    r1, r0
    move    r2, r1                  ; ensure r0 >= r1
.fa_ord:
    move    r0, r2
    sharq   #16, r2                 ; ea
    move    r1, r3
    sharq   #16, r3                 ; eb
    move    r2, r4
    sub     r3, r4                  ; de = ea - eb
    cmpq    #12, r4                 ; de <= 11?
    jr      mi, .fa_ok
    nop
    jump    (r30)
    nop
.fa_ok:
    move    r0, r5
    shlq    #16, r5
    sharq   #16, r5                 ; ma (signed)
    move    r1, r6
    shlq    #16, r6
    sharq   #16, r6                 ; mb (signed)
    move    r5, r7
    xor     r6, r7                  ; sign diff bit 31
    sha     r4, r6                  ; mb >> de
    add     r6, r5                  ; m = ma + (mb >> de)
    shlq    #16, r5
    sharq   #16, r5                 ; 16-bit signed m (matches 68k add.w)
    jr      nz, .fa_nz
    nop
    movei   #$FFF01000, r1
    add     r1, r0
    jump    (r30)
    nop
.fa_nz:
    jr      pl, .fa_pos
    nop
    movei   #.fa_neg, r1
    jump    (r1)
    nop
.fa_pos:
    ; m > 0
    cmpq    #0, r7
    jr      pl, .fa_p_add
    nop
    movei   #.fa_pos_sub, r1
    jump    (r1)
    nop
.fa_p_add:
    btst    #13, r5
    jr      nz, .fa_pshr
    nop
    movei   #.fa_pack, r1
    jump    (r1)
    nop
.fa_pshr:
    sharq   #1, r5
    addqt   #1, r2
    movei   #.fa_pack, r1
    jump    (r1)
    nop
.fa_pos_sub:
    btst    #12, r5
    jr      z, .fa_pshl
    nop
    movei   #.fa_pack, r1
    jump    (r1)
    nop
.fa_pshl:
    shlq    #1, r5
    subqt   #1, r2
    jr      .fa_pos_sub
    nop
.fa_neg:
    ; m < 0
    cmpq    #0, r7
    jr      mi, .fa_neg_sub
    nop
    btst    #13, r5
    jr      nz, .fa_pack
    nop
    sharq   #1, r5
    addqt   #1, r2
    jr      .fa_pack
    nop
.fa_neg_sub:
    btst    #12, r5
    jr      z, .fa_pack
    nop
    shlq    #1, r5
    subqt   #1, r2
    jr      .fa_neg_sub
    nop
.fa_pack:
    movei   #$FFFE, r3
    and     r3, r5
    shlq    #16, r5
    shrq    #16, r5
    shlq    #16, r2
    move    r2, r0
    or      r5, r0
    jump    (r30)
    nop

; ---------------------------------------------------------------------------
; Subroutine: .f2i — r0 = float -> r0 = signed 16-bit int (exact $056986)
; ---------------------------------------------------------------------------
.f2i:
    move    r0, r2
    sharq   #16, r2                 ; exp (signed)
    move    r0, r3
    shlq    #16, r3
    sharq   #16, r3                 ; mant (signed)
    cmpq    #0, r2
    jr      mi, .f2i_neg
    nop
    movei   #.f2i_pos, r1
    jump    (r1)
    nop
.f2i_neg:
    moveq   #0, r0
    cmpq    #0, r3
    jr      pl, .f2i_nchk
    nop
    subq    #1, r0                  ; -1 if mant < 0
.f2i_nchk:
    moveq   #0, r4
    subq    #1, r4                  ; -1
    cmp     r4, r2                  ; exp == -1?
    jr      ne, .f2i_ret
    nop
    moveq   #1, r4
    or      r4, r0
    shlq    #16, r0
    sharq   #16, r0
.f2i_ret:
    jump    (r30)
    nop
.f2i_pos:
    moveq   #14, r4
    sub     r2, r4                  ; sh = 14 - exp
    jr      pl, .f2i_sh
    nop
    movei   #$7FFF, r0
    cmpq    #0, r3
    jr      pl, .f2i_p_ov
    nop
    movei   #$FFFF8000, r0
.f2i_p_ov:
    jump    (r30)
    nop
.f2i_sh:
    shlq    #2, r3
    cmpq    #0, r4
    jr      z, .f2i_done
    nop
    subqt   #1, r4
    sha     r4, r3                  ; arithmetic right shift by (sh - 1)
    move    r3, r0
    sharq   #1, r0
    btst    #0, r3
    jump    z, (r30)
    nop
    addqt   #1, r0
    jump    (r30)
    nop
.f2i_done:
    move    r3, r0
    jump    (r30)
    nop

; ---------------------------------------------------------------------------
; Subroutine: .fsqr — r0 (Damocles float) -> r0 (float^2, matches $053266)
; Uses r0..r3, r28=LOG_TAB, r29=ALOG_TAB
; ---------------------------------------------------------------------------
.fsqr:
    move    r0, r2
    shlq    #16, r2
    sharq   #16, r2
    add     r28, r2
    loadw   (r2), r2
    shrq    #16, r0
    shlq    #16, r0
    or      r2, r0
    add     r0, r0
    move    r0, r1
    shlq    #16, r1
    shrq    #20, r1
    move    r0, r2
    shlq    #28, r2
    shrq    #16, r2
    or      r2, r1
    movei   #$1FFE, r3
    and     r3, r1
    add     r29, r1
    loadw   (r1), r2
    shrq    #16, r0
    shlq    #16, r0
    or      r2, r0
    jump    (r30)
    nop

; ---------------------------------------------------------------------------
; Mode 4: Outdoor object distance calc + Painter's descending sort ($053238)
; Uses SORT_BUF ($F1C000, 8 bytes/entry) in Jerry DSP SRAM, writes 6-byte
; (dist.l, id.w) entries to $8f5a + 0.l terminator, returns end ptr in (r20).
; ---------------------------------------------------------------------------
.xf_mode4:
    move    r20, r1
    addqt   #4, r1
    load    (r1), r18               ; r18 = count_m1 ($7b50.w)
    move    r18, r17                ; r17 = remaining loop counter
    movei   #SORT_BUF, r19          ; r19 = SRAM write ptr
    movei   #.i2f, r11
    movei   #.fsqr, r10
    movei   #.fadd, r9

.m4_dist_lp:
    loadb   (r22), r16              ; r16 = object id (0..255)
    addqt   #1, r22
    move    r16, r15
    shlq    #2, r15                 ; r15 = idx4 = id * 4

    ; dx^2
    movei   #$63a8, r1
    add     r15, r1
    load    (r1), r0
    sub     r23, r0
    shlq    #4, r0
    sharq   #4, r0
    move    pc, r30
    addqt   #6, r30
    jump    (r11)                   ; .i2f
    nop
    move    pc, r30
    addqt   #6, r30
    jump    (r10)                   ; .fsqr
    nop
    move    r0, r12                 ; r12 = dx^2

    ; dy^2
    movei   #$67a8, r1
    add     r15, r1
    load    (r1), r0
    sub     r24, r0
    shlq    #4, r0
    sharq   #4, r0
    move    pc, r30
    addqt   #6, r30
    jump    (r11)                   ; .i2f
    nop
    move    pc, r30
    addqt   #6, r30
    jump    (r10)                   ; .fsqr
    nop
    move    r12, r1
    move    pc, r30
    addqt   #6, r30
    jump    (r9)                    ; .fadd(dy^2, dx^2)
    nop
    move    r0, r12                 ; r12 = dx^2 + dy^2

    ; dz^2
    movei   #$6ba8, r1
    add     r15, r1
    load    (r1), r0
    sub     r25, r0
    shlq    #4, r0
    sharq   #4, r0
    move    pc, r30
    addqt   #6, r30
    jump    (r11)                   ; .i2f
    nop
    move    pc, r30
    addqt   #6, r30
    jump    (r10)                   ; .fsqr
    nop
    move    r12, r1
    move    pc, r30
    addqt   #6, r30
    jump    (r9)                    ; .fadd(dz^2, dx^2 + dy^2)
    nop

    ; dist = sqrt(sum) (matches $0532d2..$0532de)
    move    r0, r2
    shlq    #16, r2
    sharq   #16, r2
    add     r28, r2
    loadw   (r2), r2
    shrq    #16, r0
    shlq    #16, r0
    or      r2, r0
    sharq   #1, r0
    move    r0, r1
    shlq    #16, r1
    shrq    #20, r1
    movei   #$0FFE, r3
    and     r3, r1
    add     r29, r1
    loadw   (r1), r2
    shrq    #16, r0
    shlq    #16, r0
    or      r2, r0                  ; r0 = dist

    ; Priority bias ($0532e2..$053328)
    movei   #$51, r5                ; default table index = $51
    movei   #$73ab, r1
    add     r15, r1
    loadb   (r1), r2                ; r2 = ($73ab + idx4).b
    cmpq    #0, r2
    jr      nz, .m4_chk_b5d
    nop
    movei   #.m4_bias, r14
    jump    (r14)
    nop
.m4_chk_b5d:
    move    r20, r1
    addqt   #8, r1
    load    (r1), r3                ; XFORM_PARAMS+36 = ($7b5d.b << 16) | ($7aaa != 0)
    move    r3, r4
    shrq    #16, r4
    cmp     r4, r2
    jr      eq, .m4_match_b5d
    nop
    movei   #.m4_bias, r14
    jump    (r14)
    nop
.m4_match_b5d:
    movei   #$6fab, r1
    add     r15, r1
    loadb   (r1), r5                ; d5 = ($6fab + idx4).b
    cmpq    #4, r5
    jr      eq, .m4_is4
    nop
    movei   #.m4_add_7a3a, r14
    jump    (r14)
    nop
.m4_is4:
    movei   #$400000, r6
    cmpq    #0, r15
    jr      nz, .m4_4_nz
    nop
    add     r6, r0                  ; idx4 == 0: +$400000
    movei   #.m4_add_7a3a, r14
    jump    (r14)
    nop
.m4_4_nz:
    movei   #$67a8, r1
    add     r15, r1
    load    (r1), r4                ; r4 = obj_y
    btst    #0, r3                  ; $7aaa != 0?
    jr      nz, .m4_cmp_y
    nop
    cmpq    #0, r4                  ; obj_y == 0?
    jr      z, .m4_add_800k
    nop
.m4_cmp_y:
    ; Signed cam_y > obj_y -> skip +$800000 (28-bit coords never overflow 32-bit sub)
    move    r24, r7
    sub     r4, r7
    jr      mi, .m4_add_800k
    nop
    jr      nz, .m4_add_7a3a
    nop
.m4_add_800k:
    add     r6, r0
    add     r6, r0                  ; +$800000
.m4_add_7a3a:
    move    r20, r1
    addqt   #12, r1
    load    (r1), r4                ; XFORM_PARAMS+40 = $7a3a.w
    add     r4, r5
.m4_bias:
    movei   #$05333c, r1
    add     r5, r1
    loadb   (r1), r2                ; bias byte
    shlq    #24, r2
    add     r2, r0                  ; dist += bias << 24

    ; Store (dist, id) in DSP SRAM SORT_BUF
    store   r0, (r19)
    addqt   #4, r19
    store   r16, (r19)
    addqt   #4, r19

    subq    #1, r17
    jr      mi, .m4_sort
    nop
    movei   #.m4_dist_lp, r14
    jump    (r14)
    nop

; Descending unsigned insertion sort in DSP SRAM (SORT_BUF[0..r18])
.m4_sort:
    cmpq    #0, r18
    jr      nz, .m4_sort_go
    nop
    movei   #.m4_emit, r14
    jump    (r14)
    nop
.m4_sort_go:
    movei   #SORT_BUF, r10          ; base
    move    r10, r11
    addqt   #8, r11                 ; i_ptr = &SORT_BUF[1]
    move    r18, r17                ; outer count = count_m1
.m4_s_out:
    load    (r11), r0               ; key = i_ptr->key
    move    r11, r1
    addqt   #4, r1
    load    (r1), r1                ; val = i_ptr->id
    move    r11, r2                 ; j_ptr = i_ptr
.m4_s_in:
    cmp     r10, r2                 ; j_ptr == base?
    jr      ne, .m4_s_chk
    nop
    movei   #.m4_s_ins, r14
    jump    (r14)
    nop
.m4_s_chk:
    move    r2, r3
    subqt   #8, r3                  ; prev = j_ptr - 8
    load    (r3), r4                ; prev->key
    cmp     r0, r4                  ; prev->key - key (unsigned: C=1 if prev < key)
    jr      cs, .m4_s_sh            ; prev->key < key -> shift down
    nop
    movei   #.m4_s_ins, r14
    jump    (r14)
    nop
.m4_s_sh:
    move    r3, r5
    addqt   #4, r5
    load    (r5), r6                ; prev->id
    store   r4, (r2)
    move    r2, r5
    addqt   #4, r5
    store   r6, (r5)
    move    r3, r2                  ; j_ptr = prev
    movei   #.m4_s_in, r14
    jump    (r14)
    nop
.m4_s_ins:
    store   r0, (r2)
    addqt   #4, r2
    store   r1, (r2)
    addqt   #8, r11
    subq    #1, r17
    jr      z, .m4_emit
    nop
    movei   #.m4_s_out, r14
    jump    (r14)
    nop

; Write sorted 6-byte entries to DRAM dst_ptr (XFORM_PARAMS+44) via word stores + 0.l terminator
.m4_emit:
    movei   #SORT_BUF, r11
    move    r20, r1
    addqt   #16, r1
    load    (r1), r14               ; dst_ptr ($8f5a or nested $531be.l)
    move    r18, r17                ; count_m1 + 1 entries
.m4_e_lp:
    load    (r11), r0               ; dist
    addqt   #4, r11
    load    (r11), r1               ; id
    addqt   #4, r11
    move    r0, r2
    shrq    #16, r2
    storew  r2, (r14)               ; dist.hi
    addqt   #2, r14
    storew  r0, (r14)               ; dist.lo
    addqt   #2, r14
    storew  r1, (r14)               ; id.w
    addqt   #2, r14
    subq    #1, r17
    jr      pl, .m4_e_lp
    nop
    moveq   #0, r0
    storew  r0, (r14)
    addqt   #2, r14
    storew  r0, (r14)
    addqt   #2, r14                 ; r14 = final a1 ($531be.l)
    store   r14, (r20)              ; done_flag = final a1
    movei   #dsp_idle, r1
    jump    (r1)
    nop

; ---------------------------------------------------------------------------
; Mode 5: City Building Vertex Transform & 4-Height Projection ($05a7c0 -> $056f52)
; Inputs:
;   r22 = max_slot (($7b2c.w + 1) * 4), r23 = cam_x, r24 = cam_z
;   r25 = cos_f ($42c18.l), r26 = sin_f ($42c1c.l), r27 = fov_scale ($7964.w)
;   XFORM_PARAMS+32..44 (r20+4..16) = h0_i, h1_i, h2_i, h3_i (signed 32-bit ints)
; ---------------------------------------------------------------------------
.xf_mode5:
    ; Convert cos_f (r25) and sin_f (r26) from Damocles float -> Q14 signed ints
    move    r25, r0
    move    r0, r1
    sharq   #16, r1
    shlq    #16, r0
    sharq   #16, r0
    moveq   #0, r2
    subqt   #15, r2
    cmp     r2, r1
    jr      pl, .m5_c_nz
    nop
    moveq   #0, r25
    jr      .m5_c_ok
    nop
.m5_c_nz:
    moveq   #0, r2
    subqt   #2, r2
    sub     r1, r2
    sha     r2, r0
    move    r0, r25
.m5_c_ok:
    move    r26, r0
    move    r0, r1
    sharq   #16, r1
    shlq    #16, r0
    sharq   #16, r0
    moveq   #0, r2
    subqt   #15, r2
    cmp     r2, r1
    jr      pl, .m5_s_nz
    nop
    moveq   #0, r26
    jr      .m5_s_ok
    nop
.m5_s_nz:
    moveq   #0, r2
    subqt   #2, r2
    sub     r1, r2
    sha     r2, r0
    move    r0, r26
.m5_s_ok:
    sharq   #16, r27                ; r27 = fov_exp

    ; Mode 5 uses MAT_Q14 for h0..h3 -> invalidate MAT_Q14 cache (MAT_Q14+36 = 0)
    movei   #MAT_Q14+36, r14
    moveq   #0, r0
    store   r0, (r14)
    ; Copy h0_i..h3_i into MAT_Q14+0..12 (fast DSP SRAM)
    movei   #MAT_Q14, r14
    move    r20, r15
    addqt   #4, r15
    load    (r15), r0
    addqt   #4, r15
    store   r0, (r14)
    addqt   #4, r14
    load    (r15), r0
    addqt   #4, r15
    store   r0, (r14)
    addqt   #4, r14
    load    (r15), r0
    addqt   #4, r15
    store   r0, (r14)
    addqt   #4, r14
    load    (r15), r0
    store   r0, (r14)

    move    r22, r19                ; r19 = slot = ($7b2c + 1) * 4 down to 4
    movei   #.i2f, r11
    movei   #dsp_oc_tbl, r28

.m5_loop:
    movei   #$6fa8, r1
    add     r19, r1
    loadb   (r1), r0
    cmpq    #0, r0
    jr      nz, .m5_active
    nop
    movei   #.m5_next, r1
    jump    (r1)
    nop
.m5_active:
    movei   #$1642, r1
    add     r19, r1
    loadw   (r1), r16
    sub     r23, r16
    shlq    #16, r16
    sharq   #16, r16                ; dx = signext16($1642(a0).w - cam_x)

    movei   #$1a42, r1
    add     r19, r1
    loadw   (r1), r17
    sub     r24, r17
    shlq    #16, r17
    sharq   #16, r17                ; dz = signext16($1a42(a0).w - cam_z)

    ; z_q14 = -(dx*cos + dz*sin), x_q14 = dx*sin - dz*cos
    move    r16, r0
    imult   r25, r0
    move    r17, r1
    imult   r26, r1
    add     r1, r0
    neg     r0
    move    r0, r7                  ; r7 = z_q14

    move    r16, r0
    imult   r26, r0
    move    r17, r1
    imult   r25, r1
    sub     r1, r0
    move    r0, r12                 ; r12 = x_q14

    ; Only store $3a40/$3640 floats when z < 0 or z_cam < 2048 (can participate in near-plane clip)
    cmpq    #0, r7
    jr      mi, .m5_st_f
    nop
    movei   #$02000000, r1          ; 2048 << 14
    cmp     r1, r7                  ; z_cam >= 2048?
    movei   #.m5_proj, r1
    jump    pl, (r1)                ; far -> skip unused $3a40/$3640 floats!
    nop
.m5_st_f:
    move    r7, r0
    sharq   #14, r0
    move    pc, r30
    addqt   #6, r30
    jump    (r11)
    nop
    movei   #$3a40, r1
    add     r19, r1
    store   r0, (r1)
    move    r12, r0
    sharq   #14, r0
    move    pc, r30
    addqt   #6, r30
    jump    (r11)
    nop
    movei   #$3640, r1
    add     r19, r1
    store   r0, (r1)
    cmpq    #0, r7
    jr      pl, .m5_proj
    nop
    movei   #$80808080, r0
    movei   #$5a40, r1
    add     r19, r1
    store   r0, (r1)
    movei   #.m5_next, r1
    jump    (r1)
    nop

.m5_proj:
    ; Keep 4 extra fractional bits: z_s = z_q14 >> 10, x_s = x_q14 >> 10
    sharq   #10, r7                 ; r7 = z_s
    sharq   #10, r12                ; r12 = x_s
    cmpq    #0, r7
    jr      nz, .m5_px
    nop
    movei   #$7FFF, r12             ; z_s == 0 -> clamp xi = $7FFF
    movei   #.m5_px_st, r1
    jump    (r1)
    nop
.m5_px:
    move    r27, r4
    addqt   #1, r4
    neg     r4                      ; -(fov_exp + 1)
    movei   #$7FFF, r8
    move    r12, r0
    abs     r0
    sha     r4, r0
    div     r7, r0
    addqt   #1, r0
    sharq   #1, r0
    cmp     r8, r0
    jr      mi, .m5_px_ok
    nop
    move    r8, r0
.m5_px_ok:
    cmpq    #0, r12
    jr      pl, .m5_px_pos
    nop
    neg     r0
.m5_px_pos:
    movei   #160, r1
    sub     r0, r1
    move    r1, r12                 ; r12 = xi
.m5_px_st:
    ; Store word xi -> $3e40(r19) (skip unused float $4640)
    movei   #$3e40, r1
    add     r19, r1
    storew  r12, (r1)

    ; x_bits in r18: 0 if 0<=xi<320, 1 if xi>=320, 5 if xi<0
    moveq   #0, r18
    movei   #320, r1
    cmp     r1, r12
    jr      cs, .m5_xb_ok
    nop
    addq    #1, r18
    cmpq    #0, r12
    jr      pl, .m5_xb_ok
    nop
    addq    #4, r18
.m5_xb_ok:
    ; Project 4 heights via 1 reciprocal div + 4 single-cycle imults!
    ; Restore z_q14 precision from r7 (= z_q14 >> 10): z_s = z_cam * 16
    ; normi(z_s) -> z_norm in [8192..16383], inv_z = (1<<27)/z_norm in [8192..16384]
    ; h_k * 2^(fov_exp+4) / z_s = (h_k * inv_z) >> (23 + sh_z - fov_exp)
    cmpq    #0, r7
    jr      nz, .m5_inv
    nop
    moveq   #0, r6                  ; r6 = inv_z = 0 (signals z_s == 0 clamp)
    moveq   #0, r4
    movei   #.m5_do_4y, r1
    jump    (r1)
    nop
.m5_inv:
    normi   r7, r4                  ; r4 = msb(z_s) - 23
    addqt   #10, r4                 ; sh_z = msb(z_s) - 13
    move    r7, r0
    sha     r4, r0                  ; z_norm in [8192..16383]
    movei   #$08000000, r6          ; 1 << 27
    div     r0, r6                  ; r6 = inv_z in [8192..16384]
    addqt   #22, r4                 ; 22 + sh_z (1 bit less for rounding!)
    sub     r27, r4                 ; r4 = sh_y_m1 = 22 + sh_z - fov_exp
.m5_do_4y:
    movei   #MAT_Q14, r15
    movei   #.m5_proj_y, r9

    ; k=0 (h0=$7b16): word->$3e42, outcode->$5a40 (skip unused float $4a40)
    load    (r15), r0
    addqt   #4, r15
    move    pc, r29
    addqt   #6, r29
    jump    (r9)
    nop
    movei   #$3e42, r1
    add     r19, r1
    storew  r13, (r1)
    movei   #$5a40, r1
    add     r19, r1
    storeb  r14, (r1)

    ; k=1 (h1=$7b22): word->$4240, outcode->$5a41 (skip unused float $4e40)
    load    (r15), r0
    addqt   #4, r15
    move    pc, r29
    addqt   #6, r29
    jump    (r9)
    nop
    movei   #$4240, r1
    add     r19, r1
    storew  r13, (r1)
    movei   #$5a41, r1
    add     r19, r1
    storeb  r14, (r1)

    ; k=2 (h2=$7b1a): word->$4242, outcode->$5a42 (skip unused float $5240)
    load    (r15), r0
    addqt   #4, r15
    move    pc, r29
    addqt   #6, r29
    jump    (r9)
    nop
    movei   #$4242, r1
    add     r19, r1
    storew  r13, (r1)
    movei   #$5a42, r1
    add     r19, r1
    storeb  r14, (r1)

    ; k=3 (h3=$7b1e): word->$3242, outcode->$5a43 (skip unused float $5640)
    load    (r15), r0
    move    pc, r29
    addqt   #6, r29
    jump    (r9)
    nop
    movei   #$3242, r1
    add     r19, r1
    storew  r13, (r1)
    movei   #$5a43, r1
    add     r19, r1
    storeb  r14, (r1)

.m5_next:
    subq    #4, r19
    jr      z, .m5_done
    nop
    movei   #.m5_loop, r1
    jump    (r1)
    nop
.m5_done:
    moveq   #1, r0
    store   r0, (r20)
    movei   #dsp_idle, r1
    jump    (r1)
    nop

; Helper .m5_proj_y: r0 = h_k (int32), r6 = inv_z (0 if z==0), r4 = sh_y_m1, r18 = x_bits
; Returns: r0 = float yi, r13 = int yi, r14 = outcode byte. Return via jump (r29).
.m5_proj_y:
    cmpq    #0, r6
    jr      nz, .m5py_mul
    nop
    movei   #$7FFF, r13
    movei   #.m5py_oc, r1
    jump    (r1)
    nop
.m5py_mul:
    move    r0, r13                 ; save sign of h_k
    abs     r0
    imult   r6, r0                  ; |h_k| * inv_z (<= 536M < 2^30)
    sha     r4, r0                  ; >> sh_y_m1 (or << if negative)
    addqt   #1, r0
    sharq   #1, r0                  ; rounded |dy|
    movei   #$7FFF, r8
    cmp     r8, r0
    jr      mi, .m5py_ok
    nop
    move    r8, r0
.m5py_ok:
    cmpq    #0, r13
    jr      pl, .m5py_pos
    nop
    neg     r0
.m5py_pos:
    movei   #68, r1
    add     r0, r1
    move    r1, r13                 ; r13 = yi
.m5py_oc:
    move    r18, r14                ; start with x_bits
    movei   #136, r1
    cmp     r1, r13
    jr      cs, .m5py_tb
    nop
    addq    #2, r14
    cmpq    #0, r13
    jr      pl, .m5py_tb
    nop
    addq    #8, r14
.m5py_tb:
    shlq    #2, r14
    add     r28, r14
    load    (r14), r14              ; 32-bit load from internal DSP SRAM!
    jump    (r29)
    nop

; Mode 6: Terrain/Island grid ($054a8a..$054ace)
; r19 = slot ($7b54..$FC by +4), r23 = cam_x, r24 = cam_y (int32), r25 = cam_z
.xf_mode6:
    movei   #$5e40, r1
    add     r19, r1
    loadb   (r1), r0
    cmpq    #0, r0
    jr      nz, .m6_act
    nop
    movei   #.xf_next, r1
    jump    (r1)
    nop
.m6_act:
    move    r0, r1
    moveq   #$0F, r2
    and     r2, r0                  ; x_nibble = b & $0F
    shlq    #16, r0
    movei   #$8000, r3
    or      r3, r0                  ; ((b & $0F) << 16) | $8000
    sub     r23, r0
    move    r0, r16                 ; vx
    shrq    #4, r1                  ; z_nibble = b >> 4
    shlq    #16, r1
    or      r3, r1                  ; ((b >> 4) << 16) | $8000
    sub     r25, r1
    move    r1, r0                  ; vz (for .xf_conv_xz)
    movei   #.xf_conv_xz, r1
    jump    (r1)
    nop

; Mode 7: Sky/Planets/Moons ($0530e8..$05313a)
; r22 = ptr to byte slot list ($7918.l, terminated by byte >= $80)
; r23 = cam_x ($799a), r24 = cam_y ($799e), r25 = cam_z ($79a2)
.xf_mode7:
    loadb   (r22), r0
    addqt   #1, r22
    btst    #7, r0
    jr      z, .m7_chk_y
    nop
    movei   #.xf_done_m1, r1
    jump    (r1)
    nop
.m7_chk_y:
    move    r0, r19                 ; slot offset
    movei   #$626a, r1
    add     r19, r1
    load    (r1), r17               ; obj_y
    cmpq    #0, r17
    jr      pl, .m7_ok
    nop
    movei   #.xf_mode7, r1
    jump    (r1)                    ; obj_y < 0 -> skip
    nop
.m7_ok:
    sub     r24, r17                ; vy = obj_y - cam_y
    movei   #$5f40, r1
    add     r19, r1
    load    (r1), r16
    sub     r23, r16                ; vx = obj_x - cam_x
    movei   #$5fc0, r1
    add     r19, r1
    load    (r1), r18
    sub     r25, r18                ; vz = obj_z - cam_z
    movei   #.xf_mat, r1
    jump    (r1)
    nop

; Mode 8: 3D Building Sign / Letter Vertex Transform ($0540dc..$054132)
; r19 = slot ($204+ by +4), r22 = stroke ptr (a4), r23/r24/r25 = a1/a2/a3
; XFORM_PARAMS+32 = scale_x ($53ee0.w), +36 = scale_y ($53ee2.w), +40 = swap_flags ($540fe.l)
; Stops when dx.b == $80 or $81; returns (dx.b << 24) | final_a4 in done_flag!
.xf_mode8:
    loadb   (r22), r16
    addqt   #1, r22
    shlq    #24, r16
    sharq   #24, r16                ; signed 8-bit dx
    movei   #-127, r1               ; $81
    cmp     r16, r1                 ; -127 >= dx -> dx <= -127 ($80 or $81)
    jr      mi, .m8_cont
    nop
    ; Done! Return (dx & $FF) in bits 24..31 | final_a4 in bits 0..23
    shlq    #24, r16
    or      r16, r22
    movei   #.xf_done_m0, r1
    jump    (r1)
    nop
.m8_cont:
    loadb   (r22), r17
    addqt   #1, r22
    shlq    #24, r17
    sharq   #24, r17                ; signed 8-bit dy
    moveq   #0, r18                 ; dz = 0
    move    r20, r1
    addqt   #4, r1                  ; +32: scale_x
    load    (r1), r0
    imult   r0, r16
    addqt   #4, r1                  ; +36: scale_y
    load    (r1), r0
    imult   r0, r17
    addqt   #4, r1                  ; +40: swap_flags (bit 0 = exg dy/dz, bit 1 = exg dx/dz)
    load    (r1), r0
    btst    #0, r0
    jr      z, .m8_no_s0
    nop
    move    r17, r2
    move    r18, r17
    move    r2, r18
.m8_no_s0:
    btst    #1, r0
    jr      z, .m8_no_s1
    nop
    move    r16, r2
    move    r18, r16
    move    r2, r18
.m8_no_s1:
    add     r23, r16
    add     r24, r17
    add     r25, r18
    movei   #.xf_mat, r1
    jump    (r1)
    nop

; ---------------------------------------------------------------------------
; Mode 9: Batch Polygon Stream Emitter ($05391a Objects, $05663a World, $053e7e Roads)
; Params: r22=a0/a1, r23=poly_ptr, r24=poly_end, r25=pal_ptr, r26=col_tab,
;         r27=flags (0=Obj 1side, 1=World 2side, 2=Roads ptr-table base=$100 1side)
; Returns: updated poly_ptr at (r20-20), done_flag = final a0/a1 (bit 31 set if needs 68k clip)
; ---------------------------------------------------------------------------
.xf_mode9:
    moveq   #0, r28
    subq    #1, r28                 ; last_rgb = -1
    moveq   #0, r29                 ; last_idx = 0
    movei   #$1240, r18             ; outcode table base
    movei   #$0fc0, r19             ; packed (x<<16)|y base
    cmpq    #2, r27
    jr      ne, .m9_lp
    nop
    movei   #$1340, r18             ; Roads: base = $100
    movei   #$10c0, r19
.m9_lp:
    move    r22, r17                ; r17 = poly_start (or table entry ptr for Roads)
    movei   #.m9_seq, r2
    cmpq    #2, r27
    jump    ne, (r2)
    nop
    ; Roads pointer-table mode: r1 = *(r22)
    load    (r22), r1
    movei   #.m9_stop, r2
    cmpq    #0, r1
    jump    eq, (r2)
    nop
    jump    mi, (r2)
    nop
    loadb   (r1), r0
    btst    #6, r0
    jump    nz, (r2)                ; bit 6 set -> line or sign (stop!)
    nop
    addqt   #4, r22                 ; advance table ptr
    move    r1, r2
    addqt   #1, r2
    loadb   (r2), r2
    shlq    #8, r0
    or      r2, r0                  ; r0 = 16-bit color header
    addqt   #2, r1                  ; r1 = v_start
    movei   #.m9_got_poly, r2
    jump    (r2)
    nop
.m9_st_j:
    movei   #.m9_stop, r1
    jump    (r1)
    nop
.m9_seq:
    loadb   (r22), r0
    move    r22, r1
    addqt   #1, r1
    loadb   (r1), r2
    shlq    #8, r0
    or      r2, r0                  ; r0 = 16-bit big-endian header
    cmpq    #0, r0
    jr      eq, .m9_st_j
    nop
    btst    #14, r0
    jr      nz, .m9_st_j
    nop
    addqt   #2, r22
    move    r22, r1                 ; r1 = v_start
.m9_got_poly:
    move    r0, r16                 ; r16 = color header
    move    r1, r15                 ; r15 = v_start
    moveq   #0, r3                  ; or_all
    movei   #$FF, r4                ; and_all
    moveq   #0, r5                  ; N
.m9_oc:
    loadb   (r1), r0
    addqt   #1, r1
    cmpq    #0, r0
    jr      eq, .m9_oc_dn
    nop
    add     r18, r0
    loadb   (r0), r2
    or      r2, r3
    and     r2, r4
    addqt   #1, r5
    jr      .m9_oc
    nop
.m9_oc_dn:
    cmpq    #2, r27
    jr      eq, .m9_oc_r2
    nop
    move    r1, r22                 ; sequential mode: advance r22 past 0 terminator
.m9_oc_r2:
    movei   #.m9_lp, r14
    btst    #7, r4
    jump    nz, (r14)               ; all z < 0
    nop
    moveq   #$18, r1
    shlq    #2, r1                  ; $60 (x < 0 or y < 0)
    and     r4, r1
    jump    nz, (r14)               ; all x < 0 or all y < 0
    nop
    btst    #3, r4
    jr      z, .m9_c_bot
    nop
    btst    #5, r3
    jump    z, (r14)                ; all x >= 320
    nop
.m9_c_bot:
    btst    #4, r4
    jr      z, .m9_c_clp
    nop
    btst    #6, r3
    jump    z, (r14)                ; all y >= 136
    nop
.m9_c_clp:
    btst    #7, r3
    jr      z, .m9_c_n
    nop
    movei   #.m9_clip_stop, r1
    jump    (r1)                    ; any z < 0 -> 68k near-plane clip
    nop
.m9_c_n:
    cmpq    #3, r5
    jump    mi, (r14)
    nop
    movei   #32, r1
    cmp     r5, r1
    jump    mi, (r14)               ; N > 32
    nop
    cmp     r24, r23
    jump    pl, (r14)               ; poly_ptr >= poly_end
    nop

    ; Fast pre-copy backface cull on (v0, v1, v2) for on-screen single-sided polys!
    ; Rejects ~50% of 3D polys with ZERO DRAM writes & ZERO read-backs!
    moveq   #0, r12                 ; r12 = 1 if already proven front-facing
    movei   #.m9_do_cp, r2
    cmpq    #0, r3
    jump    ne, (r2)
    nop
    cmpq    #1, r27
    jump    eq, (r2)                ; double-sided
    nop
    move    r15, r7
    loadb   (r7), r0
    addqt   #1, r7
    add     r19, r0
    load    (r0), r0                ; v0
    loadb   (r7), r1
    addqt   #1, r7
    add     r19, r1
    load    (r1), r1                ; v1
    loadb   (r7), r2
    add     r19, r2
    load    (r2), r2                ; v2
    move    r0, r9
    sharq   #16, r9                 ; x0
    shlq    #16, r0
    sharq   #16, r0                 ; y0
    move    r1, r10
    sharq   #16, r10
    sub     r9, r10                 ; dx1
    shlq    #16, r1
    sharq   #16, r1
    sub     r0, r1                  ; dy1
    move    r2, r11
    sharq   #16, r11
    sub     r9, r11                 ; dx2
    shlq    #16, r2
    sharq   #16, r2
    sub     r0, r2                  ; dy2
    imult   r10, r2                 ; dx1 * dy2
    imult   r11, r1                 ; dx2 * dy1
    sub     r1, r2                  ; cross
    movei   #-32, r1
    cmp     r1, r2                  ; cross < -32?
    jump    mi, (r14)               ; clearly back-facing -> reject immediately!
    nop
    moveq   #31, r1
    cmp     r2, r1                  ; 31 - cross >= 0 -> cross <= 31?
    jr      pl, .m9_do_cp           ; near edge-on -> verify total area in .m9_bf_go
    nop
    moveq   #1, r12                 ; clearly front-facing!
.m9_do_cp:
    ; Pass 2: copy N vertices to r23 + 4 (fast tight loop when r3 == 0!)
    move    r23, r6
    addqt   #4, r6
    move    r15, r7                 ; v_start
    move    r5, r8                  ; N
    cmpq    #0, r3
    jr      ne, .m9_cp_slow_init
    nop
.m9_cp_fast:
    loadb   (r7), r0
    addqt   #1, r7
    add     r19, r0
    load    (r0), r1
    store   r1, (r6)
    addqt   #4, r6
    subq    #1, r8
    jr      nz, .m9_cp_fast
    nop
    movei   #.m9_cp_dn, r2
    jump    (r2)
    nop
.m9_cp_slow_init:
    movei   #$1000, r9
    movei   #$2000, r10
    movei   #$FFFF, r11
.m9_cp:
    loadb   (r7), r0
    addqt   #1, r7
    add     r19, r0
    load    (r0), r1
    store   r1, (r6)
    addqt   #4, r6
    move    r1, r2
    add     r9, r2
    and     r11, r2
    cmp     r10, r2
    jr      mi, .m9_cpx
    nop
    movei   #.m9_clip_stop, r1
    jump    (r1)
    nop
.m9_cpx:
    shrq    #16, r1
    add     r9, r1
    and     r11, r1
    cmp     r10, r1
    jr      mi, .m9_cp_nx
    nop
    movei   #.m9_clip_stop, r1
    jump    (r1)
    nop
.m9_cp_nx:
    subq    #1, r8
    jr      eq, .m9_cp_dn
    nop
    movei   #.m9_cp, r2
    jump    (r2)
    nop
.m9_cp_dn:

    ; Backface cull (1-cycle imult!) if single-sided (r27 != 1) and not already proven (r12 == 0)
    cmpq    #0, r12
    jr      nz, .m9_col_j
    nop
    cmpq    #1, r27
    jr      ne, .m9_bf_go
    nop
.m9_col_j:
    movei   #.m9_col, r1
    jump    (r1)
    nop
.m9_bf_go:
    move    r23, r7
    addqt   #4, r7
    load    (r7), r0
    addqt   #4, r7
    move    r0, r9
    sharq   #16, r9                 ; x0
    shlq    #16, r0
    sharq   #16, r0                 ; y0
    move    r5, r8
    subq    #2, r8                  ; N - 2 triangles
.m9_bf_lp:
    load    (r7), r1
    addqt   #4, r7
    load    (r7), r2
    move    r1, r10
    sharq   #16, r10
    sub     r9, r10                 ; dx1 = x_{k-1} - x0
    shlq    #16, r1
    sharq   #16, r1
    sub     r0, r1                  ; dy1 = y_{k-1} - y0
    move    r2, r11
    sharq   #16, r11
    sub     r9, r11                 ; dx2 = x_k - x0
    shlq    #16, r2
    sharq   #16, r2
    sub     r0, r2                  ; dy2 = y_k - y0
    imult   r10, r2                 ; dx1 * dy2
    imult   r11, r1                 ; dx2 * dy1
    sub     r1, r2                  ; cross = dx1*dy2 - dx2*dy1
    add     r2, r12                 ; accumulate total 2*signed_area
    subq    #1, r8
    jr      eq, .m9_bf_dn
    nop
    movei   #.m9_bf_lp, r1
    jump    (r1)
    nop
.m9_bf_dn:
    cmpq    #0, r12
    jump    mi, (r14)               ; total area < 0 -> truly back-facing!
    nop

.m9_col:
    move    r16, r0
.m9_cl:
    movei   #.m9_cpal, r1
    btst    #15, r0
    jump    z, (r1)
    nop
    btst    #7, r0
    jr      z, .m9_cimm
    nop
    movei   #$7E, r1
    and     r1, r0
    add     r26, r0
    loadw   (r0), r0
    jr      .m9_cl
    nop
.m9_cimm:
    moveq   #$0F, r1
    and     r1, r0
    movei   #.m9_emit, r1
    jump    (r1)
    nop
.m9_cpal:
    cmp     r28, r0
    jr      ne, .m9_cmiss
    nop
    move    r29, r0
    movei   #.m9_emit, r1
    jump    (r1)
    nop
.m9_cmiss:
    move    r0, r28
    move    r25, r1
    addqt   #32, r1
    moveq   #15, r2
.m9_csrch:
    subqt   #2, r1
    loadw   (r1), r3
    btst    #15, r3
    jr      nz, .m9_cadd
    nop
    cmp     r0, r3
    jr      eq, .m9_chit
    nop
    subq    #1, r2
    jr      pl, .m9_csrch
    nop
    moveq   #0, r2
    jr      .m9_chit
    nop
.m9_cadd:
    storew  r0, (r1)
.m9_chit:
    move    r2, r29
    move    r2, r0
.m9_emit:
    shlq    #16, r0
    or      r5, r0
    store   r0, (r23)
    move    r6, r23                 ; advance poly_ptr!
    jump    (r14)
    nop

.m9_clip_stop:
    movei   #$80000000, r0
    or      r0, r17
    move    r17, r22
.m9_stop:
    move    r20, r1
    subqt   #20, r1                 ; PARAMS+8 = poly_ptr
    store   r23, (r1)
    movei   #.xf_done_m0, r1
    jump    (r1)
    nop

    .long
dsp_oc_tbl:
    dc.l    $00, $08, $11, $1d, $20, $2a, $30, $3e
    dc.l    $40, $48, $53, $5c, $60, $68, $70, $7f

    .68000