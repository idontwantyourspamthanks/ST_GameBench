; ===========================================================================
; tom_p2c.s — Tom GPU ST 4-bitplane interleaved -> 8bpp chunky converter
; Runs in Tom GPU SRAM ($F03000..$F03FFF) using a 64-byte nibble LUT.
; Reads 24-byte parameter block at P2C_PARAMS ($180000):
;   +$00: src_ptr       (32-bit DRAM address of 320x200 ST 4-bitplane screen)
;   +$04: dst_ptr       (32-bit DRAM address of 320x200 8bpp chunky buffer)
;   +$08: horizon_y     (32-bit: 0..136)
;   +$0C: done_flag     (32-bit: set to 1 when complete)
;   +$10: p2c_start_y   (32-bit: 0 = full 200 lines, 136 = 64-line HUD only)
;   +$14: poly_list_ptr (32-bit: 0 = halt after p2c, else jump to $F03200)
; ===========================================================================

    .include "jaguar.inc"

P2C_PARAMS  .equ    $180000

    .gpu
    .org    $F03000

p2c_entry:
    movei   #P2C_PARAMS, r20
    load    (r20), r1           ; r1 = src_ptr
    addqt   #4, r20
    load    (r20), r2           ; r2 = dst_ptr
    addqt   #4, r20
    load    (r20), r3           ; r3 = horizon_y
    addqt   #4, r20             ; r20 = &done_flag

    movei   #P2C_PARAMS+$10, r0
    load    (r0), r4            ; r4 = p2c_start_y (0 or 136)
    cmpq    #0, r4
    jr      z, .start_ok
    nop
    movei   #21760, r5          ; 136 * 160
    add     r5, r1
    movei   #43520, r5          ; 136 * 320
    add     r5, r2
.start_ok:
    movei   #200, r21           ; r21 = 200 lines
    movei   #136, r22           ; r22 = HUD split Y
    movei   #152, r23           ; r23 = lower HUD split Y

    movei   #p2c_line_loop, r24
    movei   #p2c_grp_loop, r25
    movei   #p2c_pix_loop, r26
    movei   #p2c_nib_lut, r28

p2c_line_loop:
    ; Select palette bank offset r5 for scanline y (r4)
    moveq   #0, r5              ; default bank 0 ($00: sky)
    cmp     r23, r4             ; y >= 152?
    jr      mi, .chk_136
    nop
    movei   #$30, r5
    jr      .bank_ok
    nop
.chk_136:
    cmp     r22, r4             ; y >= 136?
    jr      mi, .chk_hor
    nop
    movei   #$20, r5
    jr      .bank_ok
    nop
.chk_hor:
    cmp     r3, r4              ; y >= horizon_y?
    jr      mi, .bank_ok
    nop
    movei   #$10, r5
.bank_ok:
    ; Duplicate bank byte across all 4 bytes of r5: bank * $01010101
    move    r5, r6
    shlq    #8, r6
    or      r6, r5
    move    r5, r6
    shlq    #16, r6
    or      r6, r5              ; r5 = $BBBBBBBB

    movei   #20, r7             ; 20 groups of 16 pixels = 320 pixels

p2c_grp_loop:
    load    (r1), r10           ; plane0 (31..16) | plane1 (15..0)
    addqt   #4, r1
    load    (r1), r12           ; plane2 (31..16) | plane3 (15..0)
    addqt   #4, r1

    move    r10, r11
    shlq    #16, r11            ; r11[31..16] = plane1
    move    r12, r13
    shlq    #16, r13            ; r13[31..16] = plane3

    moveq   #4, r8              ; 4 quads * 4 pixels = 16 pixels

p2c_pix_loop:
    ; Plane 3
    move    r13, r15
    shrq    #28, r15
    shlq    #2, r15
    add     r28, r15
    load    (r15), r14
    ; Plane 2
    move    r12, r15
    shrq    #28, r15
    shlq    #2, r15
    add     r28, r15
    load    (r15), r16
    shlq    #3, r14
    ; Plane 1
    move    r11, r15
    shrq    #28, r15
    shlq    #2, r15
    add     r28, r15
    shlq    #2, r16
    or      r16, r14
    load    (r15), r16
    ; Plane 0
    move    r10, r15
    shrq    #28, r15
    shlq    #2, r15
    add     r28, r15
    shlq    #1, r16
    or      r16, r14
    load    (r15), r16

    shlq    #4, r10
    shlq    #4, r11
    shlq    #4, r12
    shlq    #4, r13

    or      r16, r14
    or      r5, r14             ; apply 4-byte palette bank offset
    store   r14, (r2)           ; write 4 chunky pixels
    addqt   #4, r2

    subq    #1, r8
    jump    nz, (r26)           ; p2c_pix_loop
    nop

    subq    #1, r7
    jump    nz, (r25)           ; p2c_grp_loop
    nop

    addqt   #1, r4
    cmp     r21, r4
    jump    nz, (r24)           ; p2c_line_loop
    nop

    ; Chain to tom_rast ($F03200) if poly_list_ptr != 0, else signal completion & halt
    movei   #P2C_PARAMS+$14, r0
    load    (r0), r0
    cmpq    #0, r0
    jr      z, .p2c_halt
    nop
    movei   #$F03170, r1
    jump    (r1)
    nop

.p2c_halt:
    ; Signal completion and halt GPU
    moveq   #1, r0
    store   r0, (r20)           ; done_flag = 1
    moveq   #0, r0
    movei   #G_CTRL, r1
    store   r0, (r1)
    nop
    nop

    .long
p2c_nib_lut:
    dc.l    $00000000, $00000001, $00000100, $00000101
    dc.l    $00010000, $00010001, $00010100, $00010101
    dc.l    $01000000, $01000001, $01000100, $01000101
    dc.l    $01010000, $01010001, $01010100, $01010101

    .68000
