; ===========================================================================
; tom_xform.s — Tom GPU 3D Vertex Transform, Projection & Outcode Kernel
; Resident at $F03C20..$F03EFF (below gSetOLP at $F03F00).
; Parameter block XFORM_PARAMS ($180020):
;   +$00: mode      (0 = $05655e (x.w,z.w) list, 1 = $0565e4 $140/$240 slots)
;   +$04: src_ptr   (mode 0: a4 list ptr; mode 1: initial a0 slot offset)
;   +$08: cam_x     (32-bit signed int)
;   +$0C: cam_y     (32-bit Damocles float $79ba.w)
;   +$10: cam_z     (32-bit signed int)
;   +$14: mat_ptr   (ptr to 9-long 3x3 Damocles float matrix)
;   +$18: fov_scale (32-bit $7964.w)
;   +$1C: done_flag (written with final a4 in mode 0, or 1 in mode 1)
; ===========================================================================

    .include "jaguar.inc"

XFORM_PARAMS    .equ    $180020
LOG_TAB         .equ    $064000
ALOG_TAB        .equ    $060000
OUTCODE_TAB     .equ    $00804C

    .gpu
    .org    $F03B60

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

    cmpq    #0, r21
    jr      nz, .xf_m1_init
    nop
    movei   #.xf_loop, r1
    jump    (r1)
    nop
.xf_m1_init:
    move    r22, r19                ; Mode 1: a0 = src_ptr, loop down to 4

; ---------------------------------------------------------------------------
; Main per-vertex loop
; ---------------------------------------------------------------------------
.xf_loop:
    cmpq    #0, r21
    jr      z, .xf_m0_go
    nop
    movei   #.xf_mode1, r1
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
    move    r0, r18                 ; save vz
    move    r16, r0
    movei   #.i2f, r11
    move    pc, r30
    addqt   #6, r30
    jump    (r11)
    nop
    move    r0, r16                 ; fx
    move    r18, r0
    move    pc, r30
    addqt   #6, r30
    jump    (r11)
    nop
    move    r0, r18                 ; fz
    move    r24, r17                ; fy = cam_y

; ---------------------------------------------------------------------------
; 3x3 matrix transform: z_cam ($840), x_cam ($340), y_cam ($5c0)
; ---------------------------------------------------------------------------
.xf_mat:
    move    r26, r14                ; matrix ptr

    ; Row 0 -> z_cam -> $840(r19)
    movei   #.dot_row, r2
    move    pc, r30
    addqt   #6, r30
    jump    (r2)
    nop
    move    r0, r15                 ; r15 = z_cam

    ; Row 1 -> x_cam -> $340(r19)
    movei   #.dot_row, r2
    move    pc, r30
    addqt   #6, r30
    jump    (r2)
    nop
    move    r0, r12                 ; r12 = x_cam

    ; Row 2 -> y_cam -> $5c0(r19)
    movei   #.dot_row, r2
    move    pc, r30
    addqt   #6, r30
    jump    (r2)
    nop
    move    r0, r13                 ; r13 = y_cam

    ; Store $340(r19)=x_cam, $5c0(r19)=y_cam, $840(r19)=z_cam using $280 stride
    movei   #$340, r1
    add     r19, r1
    store   r12, (r1)
    add     r10, r1                 ; $5c0(r19)
    store   r13, (r1)
    add     r10, r1                 ; $840(r19)
    store   r15, (r1)

    ; Near-clip: if z_cam.w < 0 (bit 15 set), store $80 at $1240(r19)
    btst    #15, r15
    jr      z, .xf_proj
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
    ; xp -> $ac0, r12 = xi
    move    r12, r0
    movei   #$71400, r1
    moveq   #1, r2                  ; negate mantissa flag
    movei   #.proj_axis, r3
    move    pc, r30
    addqt   #6, r30
    jump    (r3)
    nop
    movei   #$ac0, r14
    add     r19, r14
    store   r0, (r14)
    move    r11, r12                ; r12 = xi (signed)

    ; yp -> $d40, r13 = yi
    move    r13, r0
    movei   #$61100, r1
    moveq   #0, r2                  ; do not negate
    movei   #.proj_axis, r3
    move    pc, r30
    addqt   #6, r30
    jump    (r3)
    nop
    add     r10, r14                ; $d40(r19)
    store   r0, (r14)
    move    r11, r13                ; r13 = yi (signed)

    ; Store packed (xi << 16) | (yi & $FFFF) at $fc0(r19)
    add     r10, r14                ; $fc0(r19)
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
    movei   #OUTCODE_TAB, r3
    add     r2, r3
    loadb   (r3), r2
    add     r10, r14                ; r14 was $fc0(r19) -> now $1240(r19)
    storeb  r2, (r14)

.xf_next:
    cmpq    #0, r21
    jr      z, .xf_next_m0
    nop
    subq    #4, r19
    jr      z, .xf_done_m1
    nop
    jr      .xf_go_loop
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
    moveq   #0, r0
    movei   #G_CTRL, r1
    store   r0, (r1)
    nop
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

    .68000