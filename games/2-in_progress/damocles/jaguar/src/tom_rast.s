; ===========================================================================
; tom_rast.s — Tom GPU + Blitter 2D Clipped Polygon Rasterizer ($F03200)
; Reads P2C_PARAMS ($180000):
;   +$04: dst_ptr   (320x200 8bpp chunky framebuffer)
;   +$08: horizon_y (0..136)
;   +$0C: done_flag (set to 1 when complete)
; Reads polygon command list at POLY_LIST_BUF ($140000):
;   Each polygon:
;     long 0: (color.w << 16) | count.w   ($FFFFxxxx = end of list)
;     long 1..count: (x.w << 16) | y.w    (signed 16-bit, clipped to 0..319, 0..135)
; Uses Tom Blitter in 8bpp PIXEL8 mode for horizontal span fills.
; ===========================================================================

    .include "jaguar.inc"

P2C_PARAMS      .equ    $180000
POLY_LIST_BUF   .equ    $140000

    .gpu
    .org    $F03170

rast_entry:
    movei   #P2C_PARAMS+4, r20
    load    (r20), r21              ; r21 = dst_ptr
    addqt   #4, r20
    load    (r20), r22              ; r22 = horizon_y
    addqt   #4, r20                 ; r20 = &done_flag

    ; One-time Blitter setup for 320x200 8bpp destination
    movei   #B_CMD, r23             ; r23 = &B_CMD
.wb_init:
    load    (r23), r0
    btst    #0, r0
    jr      z, .wb_init
    nop

    movei   #A1_BASE, r0
    store   r21, (r0)
    movei   #A1_FLAGS, r0
    movei   #(PITCH1|PIXEL8|WID320|XADDPIX), r1
    store   r1, (r0)
    movei   #A1_CLIP, r0
    moveq   #0, r1
    store   r1, (r0)
    movei   #A1_INC, r0
    store   r1, (r0)
    movei   #A1_FINC, r0
    store   r1, (r0)
    movei   #A1_STEP, r0
    store   r1, (r0)
    movei   #A1_FSTEP, r0
    store   r1, (r0)

    ; Set GPU divider to integer mode (G_DIVCTRL = 0)
    movei   #G_DIVCTRL, r0
    store   r1, (r0)

    movei   #P2C_PARAMS+$14, r0
    load    (r0), r24               ; r24 = command list read pointer
    movei   #span_buf, r25          ; r25 = &span_buf[0]
    movei   #$FFFF, r27             ; r27 = $FFFF mask
    movei   #rast_poly_loop, r28    ; r28 = outer polygon loop

; ---------------------------------------------------------------------------
; Outer polygon loop
; ---------------------------------------------------------------------------
rast_poly_loop:
    load    (r24), r0               ; (color << 16) | count  OR  ($FFFE<<16)|(color<<8)|oct  OR  $FFFFFFFF
    addqt   #4, r24
    move    r0, r1
    shrq    #16, r1                 ; r1 = tag/color (0..15, $FFFE, or $FFFF)
    cmp     r27, r1                 ; end of list ($FFFF)?
    jr      ne, .chk_line
    nop
    movei   #rast_done, r0
    jump    (r0)
    nop
.chk_line:
    movei   #$FFFE, r2
    cmp     r2, r1                  ; CMD_LINE ($FFFE)?
    jr      ne, .chk_clear
    nop
    movei   #rast_line, r2
    jump    (r2)
    nop
.chk_clear:
    movei   #$FFFD, r2
    cmp     r2, r1                  ; CMD_CLEAR ($FFFD)?
    jr      ne, .chk_pixel
    nop
    movei   #rast_clear, r2
    jump    (r2)
    nop
.chk_pixel:
    movei   #$FFFC, r2
    cmp     r2, r1                  ; CMD_PIXEL ($FFFC)?
    jr      ne, .chk_span
    nop
    movei   #rast_pixel, r2
    jump    (r2)
    nop
.chk_span:
    movei   #$FFFA, r2
    cmp     r2, r1                  ; CMD_SPAN ($FFFA)?
    jr      ne, .chk_hor
    nop
    movei   #rast_span, r2
    jump    (r2)
    nop
.chk_hor:
    movei   #$FFF9, r2
    cmp     r2, r1                  ; CMD_HORIZON ($FFF9)?
    jr      ne, .have_poly
    nop
    movei   #rast_horizon, r2
    jump    (r2)
    nop

.have_poly:
    and     r27, r0                 ; r0 = N (vertex count)
    move    r24, r2                 ; r2 = &verts[0]
    move    r0, r3
    shlq    #2, r3
    add     r3, r24                 ; advance r24 past this polygon's vertices

    ; --- Pass 1: find ymin (r4) and ymax (r5) ---
    movei   #135, r4                ; ymin = 135
    moveq   #0, r5                  ; ymax = 0
    move    r2, r6                  ; vptr
    move    r0, r7                  ; cnt
.mm_lp:
    load    (r6), r8                ; (x<<16) | y
    addqt   #4, r6
    shlq    #16, r8
    sharq   #16, r8                 ; sign-extended y
    cmp     r4, r8                  ; y < ymin?
    jr      pl, .mm_no_min
    nop
    move    r8, r4
.mm_no_min:
    cmp     r5, r8                  ; y > ymax?
    jr      mi, .mm_no_max
    nop
    move    r8, r5
.mm_no_max:
    subq    #1, r7
    jr      nz, .mm_lp
    nop

    ; Clamp ymin >= 0, ymax <= 135; skip if ymin > ymax
    cmpq    #0, r4
    jr      pl, .ymn_ok
    nop
    moveq   #0, r4
.ymn_ok:
    movei   #135, r6
    cmp     r6, r5
    jr      mi, .ymx_ok
    nop
    move    r6, r5
.ymx_ok:
    cmp     r4, r5                  ; ymax < ymin?
    jump    mi, (r28)               ; next poly
    nop

    ; --- Clear span_buf[ymin..ymax] = (320 << 16) | (-1 & $FFFF) ---
    move    r4, r6
    shlq    #2, r6
    move    r25, r7
    add     r6, r7                  ; &span_buf[ymin]
    move    r5, r9
    sub     r4, r9
    addqt   #1, r9                  ; count = ymax - ymin + 1
    movei   #$0140FFFF, r10         ; (320 << 16) | $FFFF (-1)
.clr_sp:
    store   r10, (r7)
    addqt   #4, r7
    subq    #1, r9
    jr      nz, .clr_sp
    nop

    ; --- Pass 2: scan-convert all N edges ---
    ; r0 = N, r1 = color, r2 = &verts[0], r4 = ymin, r5 = ymax
    move    r0, r18                 ; edge counter i = N
    move    r2, r19                 ; ptr to v0
    ; Last vertex pointer for wraparound
    move    r0, r3
    subq    #1, r3
    shlq    #2, r3
    add     r2, r3                  ; r3 = &verts[N-1]

    movei   #edge_loop, r29
edge_loop:
    load    (r19), r6               ; v0 = (x0<<16)|y0
    cmp     r3, r19                 ; last vertex?
    jr      ne, .e_not_last
    nop
    load    (r2), r7                ; v1 = verts[0]
    jr      .e_got_v1
    nop
.e_not_last:
    move    r19, r8
    addqt   #4, r8
    load    (r8), r7                ; v1 = verts[i+1]
.e_got_v1:
    addqt   #4, r19

    ; Unpack signed x0(r8), y0(r9), x1(r10), y1(r11)
    move    r6, r8
    sharq   #16, r8                 ; x0
    move    r6, r9
    shlq    #16, r9
    sharq   #16, r9                 ; y0
    move    r7, r10
    sharq   #16, r10                ; x1
    move    r7, r11
    shlq    #16, r11
    sharq   #16, r11                ; y1

    ; Ensure y0 <= y1
    cmp     r9, r11                 ; y1 - y0
    jr      pl, .e_ord
    nop
    move    r8, r12
    move    r10, r8
    move    r12, r10
    move    r9, r12
    move    r11, r9
    move    r12, r11
.e_ord:
    ; Horizontal edge? (y0 == y1)
    move    r11, r12
    sub     r9, r12                 ; dy = y1 - y0
    jr      z, .e_horiz
    nop
    movei   #.e_sloped, r13
    jump    (r13)
    nop
.e_horiz:
    ; Horizontal edge at y0: update span_min/max with x0 and x1
    movei   #edge_next, r12
    cmpq    #0, r9
    jump    mi, (r12)
    nop
    movei   #135, r13
    cmp     r13, r9
    jr      mi, .e_h_ok
    nop
    cmp     r13, r9
    jump    ne, (r12)
    nop
.e_h_ok:
    move    r9, r13
    shlq    #2, r13
    move    r25, r14
    add     r13, r14                ; &span_buf[y0]
    ; Ensure x0 <= x1
    cmp     r8, r10
    jr      pl, .eh_ord
    nop
    move    r8, r13
    move    r10, r8
    move    r13, r10
.eh_ord:
    load    (r14), r13              ; (xmin << 16) | (xmax & $FFFF)
    move    r13, r15
    sharq   #16, r15                ; xmin
    cmp     r15, r8
    jr      pl, .eh_nmn
    nop
    move    r8, r15
.eh_nmn:
    shlq    #16, r13
    sharq   #16, r13                ; xmax
    cmp     r13, r10
    jr      mi, .eh_nmx
    nop
    move    r10, r13
.eh_nmx:
    shlq    #16, r15
    and     r27, r13
    or      r15, r13
    store   r13, (r14)
    jump    (r12)
    nop

.e_sloped:
    ; Skip edge if entirely offscreen vertically (y1 < 0 or y0 > 135)
    movei   #edge_next, r14
    cmpq    #0, r11
    jump    mi, (r14)
    nop
    movei   #135, r16               ; max Y = 135
    cmp     r16, r9
    jr      mi, .e_y0ok
    nop
    cmp     r16, r9
    jump    ne, (r14)
    nop
.e_y0ok:

    ; Compute 16.16 fixed-point slope dx_dy (r13) = ((x1 - x0) << 16) / dy
    move    r10, r13
    sub     r8, r13                 ; dx = x1 - x0
    moveq   #0, r14                 ; sign flag = 0
    cmpq    #0, r13
    jr      pl, .dx_pos
    nop
    neg     r13
    moveq   #1, r14                 ; negative
.dx_pos:
    shlq    #16, r13                ; |dx| << 16
    div     r12, r13                ; r13 = (|dx| << 16) / dy
    cmpq    #0, r14
    jr      z, .slope_ok
    nop
    neg     r13
.slope_ok:
    ; Walk y from r9 (y0) to min(y1, 135) inclusive
    cmp     r16, r11
    jr      mi, .e_y1ok
    nop
    move    r16, r11                ; clamp y1 = 135
.e_y1ok:
    cmpq    #0, r13                 ; vertical edge (dx == 0)?
    jr      ne, .e_notv
    nop
    cmpq    #0, r9
    jr      pl, .e_notv
    nop
    moveq   #0, r9                  ; clamp vertical y0 = 0
.e_notv:
    move    r8, r14
    shlq    #16, r14
    movei   #$8000, r15
    add     r15, r14                ; r14 = x_fp = (x0 << 16) + 0.5
    movei   #edge_walk, r17

edge_walk:
    movei   #.ew_step, r12
    cmpq    #0, r9
    jump    mi, (r12)
    nop
    cmp     r16, r9                 ; y > 135?
    jr      mi, .ew_in
    nop
    cmp     r16, r9
    jump    ne, (r12)
    nop
.ew_in:
    move    r14, r8
    sharq   #16, r8                 ; xi = x_fp >> 16
    move    r9, r10
    shlq    #2, r10
    move    r25, r15
    add     r10, r15                ; &span_buf[y]
    load    (r15), r10              ; (xmin << 16) | (xmax & $FFFF)
    move    r10, r26
    sharq   #16, r26                ; xmin
    cmp     r26, r8
    jr      pl, .ew_nmn
    nop
    move    r8, r26
.ew_nmn:
    shlq    #16, r10
    sharq   #16, r10                ; xmax
    cmp     r10, r8
    jr      mi, .ew_nmx
    nop
    move    r8, r10
.ew_nmx:
    shlq    #16, r26
    and     r27, r10
    or      r26, r10
    store   r10, (r15)
.ew_step:
    add     r13, r14                ; x_fp += dx_dy
    addqt   #1, r9
    cmp     r11, r9                 ; y <= y1?
    jump    mi, (r17)
    nop
    cmp     r11, r9
    jump    eq, (r17)
    nop

edge_next:
    subq    #1, r18
    jump    nz, (r29)               ; edge_loop
    nop

    ; --- Pass 3: Blit horizontal spans y = ymin (r4) .. ymax (r5) ---
    ; r1 = color (0..15), r4 = ymin, r5 = ymax, r22 = horizon_y, r23 = &B_CMD
    movei   #A1_PIXEL, r16
    movei   #B_COUNT, r17
    movei   #B_PATD, r18
    movei   #PATDSEL, r19
    movei   #319, r12
    movei   #span_loop, r29

span_loop:
    move    r4, r6
    shlq    #2, r6
    move    r25, r7
    add     r6, r7
    load    (r7), r9                ; (xl << 16) | (xr & $FFFF)
    move    r9, r8
    sharq   #16, r8                 ; xl
    shlq    #16, r9
    sharq   #16, r9                 ; xr

    ; Clamp xl >= 0, xr <= 319
    cmpq    #0, r8
    jr      pl, .xl_ok
    nop
    moveq   #0, r8
.xl_ok:
    cmp     r12, r9                 ; xr <= 319?
    jr      mi, .xr_ok
    nop
    move    r12, r9
.xr_ok:
    sub     r8, r9                  ; width - 1 = xr - xl
    jr      pl, .sp_draw
    nop
    movei   #.sp_next, r11
    jump    (r11)
    nop
.sp_draw:
    addqt   #1, r9                  ; width = xr - xl + 1

    ; Compute 8bpp pixel color with horizon bank (0 or $10)
    move    r1, r10
    cmp     r22, r4                 ; y >= horizon_y?
    jr      mi, .c_bank_ok
    nop
    moveq   #$10, r11
    or      r11, r10
.c_bank_ok:
    ; Replicate byte across 32-bit word: c * $01010101
    move    r10, r11
    shlq    #8, r11
    or      r11, r10
    move    r10, r11
    shlq    #16, r11
    or      r11, r10

    ; Wait for Blitter idle
.wb_span:
    load    (r23), r11
    btst    #0, r11
    jr      z, .wb_span
    nop

    ; Program B_PATD (64-bit), A1_PIXEL, B_COUNT, B_CMD
    store   r10, (r18)
    move    r18, r11
    addqt   #4, r11
    store   r10, (r11)

    move    r4, r11
    shlq    #16, r11
    or      r8, r11                 ; (y << 16) | xl
    store   r11, (r16)              ; A1_PIXEL

    moveq   #1, r11
    shlq    #16, r11
    or      r9, r11                 ; (1 << 16) | width
    store   r11, (r17)              ; B_COUNT

    store   r19, (r23)              ; B_CMD = PATDSEL

.sp_next:
    addqt   #1, r4
    cmp     r5, r4
    jump    mi, (r29)               ; y < ymax
    nop
    cmp     r5, r4
    jump    eq, (r29)               ; y == ymax
    nop

    jump    (r28)                   ; next polygon
    nop

; ---------------------------------------------------------------------------
; CMD_LINE ($FFFE): Bresenham 2D line directly into CHUNKY_FB (exact Painter's Order)
;   r0 = ($FFFE << 16) | (color << 8) | octant
;   (r24)+0 = (x0 << 16) | y0
;   (r24)+4 = (stop << 16) | slope
; ---------------------------------------------------------------------------
rast_line:
    ; Wait for any in-flight Blitter polygon span to finish before CPU/GPU pixel writes
.rl_wb:
    load    (r23), r1
    btst    #0, r1
    jr      z, .rl_wb
    nop

    move    r0, r1
    shrq    #8, r1
    moveq   #$0F, r2
    and     r2, r1                  ; r1 = color (0..15)
    moveq   #7, r2
    and     r0, r2                  ; r2 = octant (0..7)

    load    (r24), r3
    addqt   #4, r24
    move    r3, r4
    shrq    #16, r3                 ; r3 = x0
    and     r27, r4                 ; r4 = y0

    load    (r24), r5
    addqt   #4, r24
    move    r5, r6
    shrq    #16, r5                 ; r5 = stop (x1 or y1)
    and     r27, r6                 ; r6 = 16-bit slope

    ; dx (r7): +1 if octant in {2,3,4,5}, else -1
    move    r2, r7
    addqt   #2, r7
    btst    #2, r7
    jr      nz, .rl_dxp
    nop
    moveq   #0, r7
    subq    #1, r7                  ; -1
    jr      .rl_dxok
    nop
.rl_dxp:
    moveq   #1, r7                  ; +1
.rl_dxok:

    ; dy (r8): +1 if octant in {0..3}, else -1
    btst    #2, r2
    jr      z, .rl_dyp
    nop
    moveq   #0, r8
    subq    #1, r8                  ; -1
    jr      .rl_dyok
    nop
.rl_dyp:
    moveq   #1, r8                  ; +1
.rl_dyok:

    ; is_ymajor (r9): non-zero if octant in {1,2,5,6}
    move    r2, r9
    addqt   #1, r9
    moveq   #2, r10
    and     r10, r9                 ; r9 = 0 (X-major) or 2 (Y-major)

    movei   #$8000, r10             ; r10 = Bresenham accumulator
    movei   #$10000, r11            ; r11 = carry threshold
    movei   #320, r12               ; r12 = stride / max X
    movei   #136, r16               ; r16 = max Y
    movei   #rl_loop, r17

rl_loop:
    ; Bounds check: 0 <= x < 320 and 0 <= y < 136
    cmpq    #0, r3
    jump    mi, (r28)
    nop
    cmp     r12, r3
    jump    pl, (r28)
    nop
    cmpq    #0, r4
    jump    mi, (r28)
    nop
    cmp     r16, r4
    jump    pl, (r28)
    nop

    ; Plot pixel at r21 + y*320 + x with horizon palette bank
    move    r4, r13
    mult    r12, r13
    add     r3, r13
    add     r21, r13                ; dst pixel address
    move    r1, r14
    cmp     r22, r4                 ; y >= horizon_y?
    jr      mi, .rl_cbok
    nop
    moveq   #$10, r15
    or      r15, r14
.rl_cbok:
    storeb  r14, (r13)

    cmpq    #0, r9                  ; X-major or Y-major?
    jr      nz, .rl_ymaj
    nop

    ; X-major
    cmp     r5, r3                  ; x == stop?
    jump    eq, (r28)
    nop
    add     r7, r3                  ; x += dx
    add     r6, r10                 ; acc += slope
    cmp     r11, r10                ; acc >= $10000?
    jump    mi, (r17)
    nop
    sub     r11, r10
    add     r8, r4                  ; y += dy
    jump    (r17)
    nop

.rl_ymaj:
    ; Y-major
    cmp     r5, r4                  ; y == stop?
    jump    eq, (r28)
    nop
    add     r8, r4                  ; y += dy
    add     r6, r10                 ; acc += slope
    cmp     r11, r10                ; acc >= $10000?
    jump    mi, (r17)
    nop
    sub     r11, r10
    add     r7, r3                  ; x += dx
    jump    (r17)
    nop

; ---------------------------------------------------------------------------
; CMD_CLEAR ($FFFD): Fill viewport y=0..135 using Tom Blitter 2D UPDA1
;   r0 = ($FFFD << 16) | color
; ---------------------------------------------------------------------------
rast_clear:
    moveq   #$0F, r1
    and     r0, r1                  ; r1 = color (0..15)

    ; Clamp horizon_y (r22) to 0..136 -> r2
    move    r22, r2
    cmpq    #0, r2
    jr      pl, .rc_h0
    nop
    moveq   #0, r2
.rc_h0:
    movei   #136, r3
    cmp     r3, r2
    jr      mi, .rc_h1
    nop
    move    r3, r2
.rc_h1:

    ; Wait Blitter idle and set A1_STEP = (1 << 16) | (-320 & $FFFF) = $0001FEC0
.rc_wb0:
    load    (r23), r4
    btst    #0, r4
    jr      z, .rc_wb0
    nop
    movei   #A1_STEP, r16
    movei   #$0001FEC0, r4
    store   r4, (r16)

    movei   #B_PATD, r18
    movei   #A1_PIXEL, r17
    movei   #B_COUNT, r19
    movei   #(PATDSEL|UPDA1), r15
    movei   #320, r12

    ; Top region: y0=0, lines=r2, color=r1
    cmpq    #0, r2
    jr      z, .rc_bot
    nop
    moveq   #0, r5                  ; y0 = 0
    move    r2, r6                  ; lines = r2
    move    r1, r10                 ; color
    movei   #.rc_bot, r14
    movei   #.rc_kick, r13
    jump    (r13)
    nop

.rc_bot:
    ; Bottom region: y0=r2, lines=136-r2, color=r1|$10
    movei   #136, r6
    sub     r2, r6
    movei   #.rc_done, r14
    cmpq    #0, r6
    jump    z, (r14)
    nop
    move    r2, r5
    move    r1, r10
    moveq   #$10, r11
    or      r11, r10
    movei   #.rc_done, r14

.rc_kick:
    move    r10, r11
    shlq    #8, r11
    or      r11, r10
    move    r10, r11
    shlq    #16, r11
    or      r11, r10
    store   r10, (r18)
    move    r18, r11
    addqt   #4, r11
    store   r10, (r11)
    shlq    #16, r5
    store   r5, (r17)               ; A1_PIXEL = (y0 << 16) | 0
    shlq    #16, r6
    or      r12, r6
    store   r6, (r19)               ; B_COUNT = (lines << 16) | 320
    store   r15, (r23)
.rc_wb:
    load    (r23), r4
    btst    #0, r4
    jr      z, .rc_wb
    nop
    jump    (r14)
    nop

.rc_done:
    moveq   #0, r4
    store   r4, (r16)               ; restore A1_STEP = 0
    jump    (r28)
    nop

; ---------------------------------------------------------------------------
; CMD_PIXEL ($FFFC): Plot single pixel (stars, distant objects)
;   r0 = ($FFFC << 16) | color
;   (r24)+0 = (x.w << 16) | y.w
; ---------------------------------------------------------------------------
rast_pixel:
.rp_wb:
    load    (r23), r1
    btst    #0, r1
    jr      z, .rp_wb
    nop

    moveq   #$0F, r1
    and     r0, r1                  ; r1 = color
    load    (r24), r2
    addqt   #4, r24
    move    r2, r3
    sharq   #16, r3                 ; x (signed)
    move    r2, r4
    shlq    #16, r4
    sharq   #16, r4                 ; y (signed)

    cmpq    #0, r3
    jump    mi, (r28)
    nop
    movei   #320, r5
    cmp     r5, r3
    jump    pl, (r28)
    nop
    cmpq    #0, r4
    jump    mi, (r28)
    nop
    movei   #136, r5
    cmp     r5, r4
    jump    pl, (r28)
    nop

    cmp     r22, r4                 ; y >= horizon_y?
    jr      mi, .rp_cbok
    nop
    moveq   #$10, r6
    or      r6, r1
.rp_cbok:
    movei   #320, r5
    mult    r5, r4
    add     r3, r4
    add     r21, r4
    storeb  r1, (r4)
    jump    (r28)
    nop

; ---------------------------------------------------------------------------
; CMD_SPAN ($FFFA): Single horizontal Blitter span (planet/moon circles)
;   r0 = ($FFFA << 16) | (color << 8) | y
;   (r24)+0 = (xl.w << 16) | xr.w
; ---------------------------------------------------------------------------
rast_span:
    load    (r24), r2
    addqt   #4, r24

    move    r0, r4
    movei   #$FF, r5
    and     r5, r4                  ; y
    movei   #136, r5
    cmp     r5, r4
    jump    pl, (r28)
    nop

    move    r0, r1
    shrq    #8, r1
    moveq   #$0F, r5
    and     r5, r1                  ; color (0..15)

    move    r2, r8
    sharq   #16, r8                 ; xl (signed)
    move    r2, r9
    shlq    #16, r9
    sharq   #16, r9                 ; xr (signed)

    cmpq    #0, r8
    jr      pl, .rs_xlok
    nop
    moveq   #0, r8
.rs_xlok:
    movei   #319, r5
    cmp     r5, r9
    jr      mi, .rs_xrok
    nop
    move    r5, r9
.rs_xrok:
    sub     r8, r9                  ; xr - xl
    jump    mi, (r28)
    nop
    addqt   #1, r9                  ; width

    cmp     r22, r4                 ; y >= horizon_y?
    jr      mi, .rs_cbok
    nop
    moveq   #$10, r5
    or      r5, r1
.rs_cbok:
    move    r1, r10
    move    r10, r11
    shlq    #8, r11
    or      r11, r10
    move    r10, r11
    shlq    #16, r11
    or      r11, r10

.rs_wb:
    load    (r23), r11
    btst    #0, r11
    jr      z, .rs_wb
    nop
    movei   #B_PATD, r18
    store   r10, (r18)
    addqt   #4, r18
    store   r10, (r18)
    move    r4, r11
    shlq    #16, r11
    or      r8, r11
    movei   #A1_PIXEL, r16
    store   r11, (r16)
    moveq   #1, r11
    shlq    #16, r11
    or      r9, r11
    movei   #B_COUNT, r17
    store   r11, (r17)
    movei   #PATDSEL, r19
    store   r19, (r23)
    jump    (r28)
    nop

; ---------------------------------------------------------------------------
; CMD_HORIZON ($FFF9): Tilted horizon fill (color 15)
;   r0 = ($FFF9 << 16) | (flags << 8) | y_start
;        flags bit 0 = fill_left (0..x), else fill_right (x..319)
;        flags bit 1 = fill_top (full 320px lines 0..y_start-1)
;   (r24)+0 = x_fp (16.16)
;   (r24)+4 = dx_dy (16.16)
; ---------------------------------------------------------------------------
rast_horizon:
    load    (r24), r2               ; x_fp
    addqt   #4, r24
    load    (r24), r3               ; dx_dy
    addqt   #4, r24

    move    r0, r4
    movei   #$FF, r5
    and     r5, r4                  ; y_start
    move    r0, r5
    shrq    #8, r5                  ; flags (bit 0 = fill_left, bit 1 = fill_top)

    movei   #B_PATD, r18
    movei   #A1_PIXEL, r16
    movei   #B_COUNT, r17
    movei   #PATDSEL, r19

    ; Fill top lines y = 0 .. y_start-1 if fill_top (bit 1) is set
    movei   #.rh_slope_init, r14
    btst    #1, r5
    jump    z, (r14)
    nop
    moveq   #0, r6                  ; y = 0
    cmp     r4, r6
    jump    pl, (r14)
    nop
    movei   #.rh_top_loop, r15
.rh_top_loop:
    moveq   #15, r10
    cmp     r22, r6
    jr      mi, .rh_tc_ok
    nop
    moveq   #$1F, r10
.rh_tc_ok:
    move    r10, r11
    shlq    #8, r11
    or      r11, r10
    move    r10, r11
    shlq    #16, r11
    or      r11, r10
.rh_twb:
    load    (r23), r11
    btst    #0, r11
    jr      z, .rh_twb
    nop
    store   r10, (r18)
    move    r18, r11
    addqt   #4, r11
    store   r10, (r11)
    move    r6, r11
    shlq    #16, r11
    store   r11, (r16)
    movei   #((1<<16)|320), r11
    store   r11, (r17)
    store   r19, (r23)
    addqt   #1, r6
    cmp     r4, r6
    jump    mi, (r15)
    nop

.rh_slope_init:
    movei   #136, r12
    cmp     r12, r4
    jump    pl, (r28)
    nop
    movei   #319, r13
    movei   #.rh_loop, r15

.rh_loop:
    add     r3, r2                  ; x_fp += dx_dy (Damocles adds before lookup)
    move    r2, r7
    sharq   #16, r7                 ; x = x_fp >> 16

    btst    #0, r5                  ; fill_left?
    jr      nz, .rh_left
    nop
    movei   #.rh_right, r14
    jump    (r14)
    nop
.rh_left:
    ; fill_left: 0..x (exit immediately if x < 0; fill rest full-width if x > 319)
    cmpq    #0, r7
    jump    mi, (r28)               ; x < 0 -> remaining lines empty
    nop
    cmp     r13, r7                 ; x < 319?
    jr      mi, .rh_l_ok
    nop
    cmp     r13, r7
    jr      eq, .rh_l_ok
    nop
    movei   #.rh_fill_rest, r14     ; x > 319 -> remaining lines full-width
    jump    (r14)
    nop
.rh_l_ok:
    moveq   #0, r8                  ; xl = 0
    move    r7, r9                  ; xr = x
    movei   #.rh_blit, r14
    jump    (r14)
    nop

.rh_right:
    ; fill_right: x..319 (exit immediately if x > 319; fill rest full-width if x < 0)
    cmp     r13, r7                 ; x < 319?
    jr      mi, .rh_rok
    nop
    cmp     r13, r7
    jump    ne, (r28)               ; x > 319 -> remaining lines empty
    nop
.rh_rok:
    cmpq    #0, r7
    jr      pl, .rh_r_ok
    nop
    movei   #.rh_fill_rest, r14     ; x < 0 -> remaining lines full-width
    jump    (r14)
    nop
.rh_r_ok:
    move    r7, r8                  ; xl = x
    move    r13, r9                 ; xr = 319

.rh_blit:
    movei   #.rh_next, r14
    sub     r8, r9
    jump    mi, (r14)
    nop
    addqt   #1, r9                  ; width

    moveq   #15, r10
    cmp     r22, r4
    jr      mi, .rh_c_ok
    nop
    moveq   #$1F, r10
.rh_c_ok:
    move    r10, r11
    shlq    #8, r11
    or      r11, r10
    move    r10, r11
    shlq    #16, r11
    or      r11, r10
.rh_wb:
    load    (r23), r11
    btst    #0, r11
    jr      z, .rh_wb
    nop
    store   r10, (r18)
    move    r18, r11
    addqt   #4, r11
    store   r10, (r11)
    move    r4, r11
    shlq    #16, r11
    or      r8, r11
    store   r11, (r16)
    moveq   #1, r11
    shlq    #16, r11
    or      r9, r11
    store   r11, (r17)
    store   r19, (r23)

.rh_next:
    addqt   #1, r4
    cmp     r12, r4
    jump    mi, (r15)
    nop
    jump    (r28)
    nop

.rh_fill_rest:
    ; Fill remaining scanlines r4..135 full-width (320px) with color 15 / $1F
    movei   #.rh_fill_rest, r15
.rh_fr_loop:
    moveq   #15, r10
    cmp     r22, r4
    jr      mi, .rh_frc_ok
    nop
    moveq   #$1F, r10
.rh_frc_ok:
    move    r10, r11
    shlq    #8, r11
    or      r11, r10
    move    r10, r11
    shlq    #16, r11
    or      r11, r10
.rh_fr_wb:
    load    (r23), r11
    btst    #0, r11
    jr      z, .rh_fr_wb
    nop
    store   r10, (r18)
    move    r18, r11
    addqt   #4, r11
    store   r10, (r11)
    move    r4, r11
    shlq    #16, r11
    store   r11, (r16)
    movei   #((1<<16)|320), r11
    store   r11, (r17)
    store   r19, (r23)
    addqt   #1, r4
    cmp     r12, r4
    jump    mi, (r15)
    nop
    jump    (r28)
    nop

; ---------------------------------------------------------------------------
; Done — wait for final Blitter op, signal 68000, halt GPU
; ---------------------------------------------------------------------------
rast_done:
    load    (r23), r0
    btst    #0, r0
    jr      z, rast_done
    nop

    moveq   #1, r0
    store   r0, (r20)               ; done_flag = 1
    moveq   #0, r0
    movei   #G_CTRL, r1
    store   r0, (r1)
    nop
    nop

    .long
span_buf:
    .ds.l   136

    .68000
