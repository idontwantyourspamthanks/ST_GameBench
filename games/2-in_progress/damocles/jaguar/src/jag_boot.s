; ===========================================================================
; jag_boot.s — Damocles Atari Jaguar Stage 1 Runtime & Boot Stub
; Linked at $802000 (ROM), BSS at $180010 (DRAM).
; ===========================================================================

    .include "jaguar.inc"

P2C_PARAMS      .equ    $180000
XFORM_PARAMS    .equ    $180020
POLY_LIST_0     .equ    $140000
POLY_LIST_0_END .equ    $14F000
POLY_LIST_1     .equ    $150000
POLY_LIST_1_END .equ    $15F000
CHUNKY_FB0      .equ    $100000
CHUNKY_FB1      .equ    $110000
G_RAST_ADDR     .equ    $F03170
G_XFORM_ADDR    .equ    $F03B60
G_OLP_ADDR      .equ    $F03F00

    .text
    .globl  _start

_start:
    move.w  #$2700, sr
    move.l  #$70007, G_END          ; Big-endian GPU & DSP
    move.l  #$70007, D_END
    move.w  #$FFFF, VI              ; Disable VI during setup
    move.l  #INITSTACK, a7

    ; Clear chunky framebuffers ($100000..$11FFFF)
    lea     CHUNKY_FB0, a0
    move.w  #(65536/4)-1, d0
.clr_fb0:
    clr.l   (a0)+
    dbra    d0, .clr_fb0
    lea     CHUNKY_FB1, a0
    move.w  #(65536/4)-1, d0
.clr_fb1:
    clr.l   (a0)+
    dbra    d0, .clr_fb1

    ; Copy tom_p2c.bin to Tom GPU SRAM ($F03000)
    lea     tom_p2c_data, a0
    lea     G_RAM, a1
    move.w  #(tom_p2c_end-tom_p2c_data)/4-1, d0
.cpy_gpu:
    move.l  (a0)+, (a1)+
    dbra    d0, .cpy_gpu

    ; Copy tom_rast.bin to Tom GPU SRAM ($F03200)
    lea     tom_rast_data, a0
    lea     G_RAST_ADDR, a1
    move.w  #(tom_rast_end-tom_rast_data+3)/4-1, d0
.cpy_rast:
    move.l  (a0)+, (a1)+
    dbra    d0, .cpy_rast

    ; Copy gSetOLP to GPU SRAM ($F03F00)
    lea     gSetOLP_src, a0
    lea     G_OLP_ADDR, a1
    move.w  #(gSetOLP_end-gSetOLP_src)/4-1, d0
.cpy_olp:
    move.l  (a0)+, (a1)+
    dbra    d0, .cpy_olp

    ; Initialize YM2149 shadow registers ($0380..$038F, muted) & start Jerry DSP synth
    clr.l   $000380.w
    clr.l   $000384.w
    clr.l   $000388.w
    clr.l   $00038c.w
    move.b  #$38, $000387.w
    lea     jerry_ym_data, a0
    lea     D_RAM, a1
    move.w  #(jerry_ym_end-jerry_ym_data+3)/4-1, d0
.cpy_dsp:
    move.l  (a0)+, (a1)+
    dbra    d0, .cpy_dsp
    move.l  #19, SCLK               ; ~20.774 kHz I2S sample rate
    move.l  #$15, SMODE             ; Master I2S output
    move.l  #D_RAM, D_PC
    move.l  #RISCGO, D_CTRL

    ; Copy virgin Damocles RAM ($000400..$0b81ff, 753,152 bytes) to DRAM $000400
    lea     dam_ram_data, a0
    lea     $000400.l, a1
    move.l  #(dam_ram_end-dam_ram_data)/4-1, d0
.cpy_ram:
    move.l  (a0)+, (a1)+
    subq.l  #1, d0
    bpl.s   .cpy_ram

    ; Seed YM2149 shadow registers ($0380..$038C) from Damocles's $0508f8 init table
    lea     $0508f8.l, a0
    lea     $000380.w, a1
    moveq   #12, d0
.cpy_ym_init:
    move.b  (a0)+, (a1)+
    dbra    d0, .cpy_ym_init

    ; Copy dam_enh_jag.bin to DRAM $0ba000
    lea     dam_enh_data, a0
    lea     $0ba000.l, a1
    move.l  #(dam_enh_end-dam_enh_data+3)/4-1, d0
.cpy_enh:
    move.l  (a0)+, (a1)+
    dbra    d0, .cpy_enh

    ; Initialize dam_enh_jag ($0ba000); keep tt_fix_pending=0 (jag_vbl_isr handles 60->50 Hz)
    jsr     $0ba000.l
    clr.b   jag_is_ntsc
    clr.b   jag_vbl_div
    move.w  CONFIG, d0
    andi.w  #VIDTYPE, d0
    beq.s   .is_pal
    move.b  #1, jag_is_ntsc
.is_pal:

    ; Apply ST-to-Jaguar runtime patches in DRAM
    ; 1. Startup ($0593c6..$0593da): skip vector wipe & EOR loop
    move.w  #$6014, $0593c6.l       ; bra.s $0593dc
    lea     $0593c8.l, a0
    moveq   #8, d0
.p_nop1:
    move.w  #$4e71, (a0)+
    dbra    d0, .p_nop1

    ; 2. $0508e6..$0508ed: skip YM2149 init writes ($8800.w/$8802.w)
    move.l  #$4e714e71, $0508e6.l
    move.l  #$4e714e71, $0508ea.l

    ; 3. $050846: skip ST VBL/TimerB/Shifter init
    move.w  #$4e75, $050846.l       ; rts

    ; 4. $0554cc: skip ST IKBD init
    move.w  #$13fc, $0554cc.l       ; move.b #$ff, $5558c.l
    move.w  #$00ff, $0554ce.l
    move.l  #$0005558c, $0554d0.l
    move.w  #$4e75, $0554d4.l       ; rts

    ; 5. $05558e: skip ST IKBD disable mouse
    move.w  #$4238, $05558e.l       ; clr.b $79c2.w
    move.w  #$79c2, $055590.l
    move.w  #$4e75, $055592.l       ; rts

    ; 6. $050906: skip ST palette read ($8240.w)
    move.w  #$4e75, $050906.l       ; rts

    ; 7. $050ee6..$050f05: skip $8242..$825e palette fade writes (16 words)
    lea     $050ee6.l, a0
    moveq   #15, d0
.p_nop2:
    move.w  #$4e71, (a0)+
    dbra    d0, .p_nop2

    ; 8. $051e7a & $05221e: route VBL exits to jag_vbl_exit (clears BG + pops + rte)
    move.w  #$4ef9, $051e7a.l
    move.l  #jag_vbl_exit, $051e7c.l
    move.w  #$4ef9, $05221e.l
    move.l  #jag_vbl_exit, $052220.l

    ; 9. $059982: replace move.b d0, $ff8201.l (6 bytes) with jsr jag_screen_flip
    move.w  #$4eb9, $059982.l
    move.l  #jag_screen_flip, $059984.l

    ; 10. $04f9ce: offload 2D clipped polygons to Tom GPU+Blitter display list
    move.w  #$4ef9, $04f9ce.l
    move.l  #jag_emit_poly, $04f9d0.l

    ; 11. $057c28, $057c7e, $057cbc: offload 2D Bresenham lines to Tom display list (exact Painter's Order)
    move.w  #$4ef9, $057c28.l
    move.l  #jag_emit_line, $057c2a.l
    move.w  #$4ef9, $057c7e.l
    move.l  #jag_emit_line, $057c80.l
    move.w  #$4ef9, $057cbc.l
    move.l  #jag_emit_line, $057cbe.l

    ; 12. Stage 2a-2: offload clear, tilted horizon, stars, single pixels, planet circles
    move.w  #$4ef9, $059ce2.l
    move.l  #jag_emit_clear, $059ce4.l
    move.w  #$4ef9, $059c30.l
    move.l  #jag_emit_hor_full, $059c32.l
    move.w  #$4ef9, $059bbc.l
    move.l  #jag_emit_horizon, $059bbe.l
    move.w  #$4ef9, $0516ca.l
    move.l  #jag_emit_stars, $0516cc.l
    move.w  #$4ef9, $051256.l
    move.l  #jag_emit_clear, $051258.l
    move.w  #$4ef9, $0511da.l
    move.l  #jag_emit_eris_dot, $0511dc.l
    move.w  #$4ef9, $04ff98.l
    move.l  #jag_emit_pixel, $04ff9a.l
    move.w  #$4ef9, $0575ba.l
    move.l  #jag_emit_vwall, $0575bc.l
    move.w  #$4ef9, $0459c8.l
    move.l  #jag_circ_setup, $0459ca.l
    move.w  #$4ef9, $045a64.l
    move.l  #jag_emit_circle_spans, $045a66.l

    ; 13. Stage 2b: offload 3D vertex transform & projection batches to Tom GPU ($F03B80)
    move.w  #$4ef9, $05655e.l
    move.l  #jag_xform_ground_obj, $056560.l
    move.w  #$4ef9, $0565fa.l
    move.l  #jag_xform_world, $0565fc.l

    ; Initialize Jaguar runtime state
    move.l  #CHUNKY_FB0, jag_front_fb
    clr.l   jag_front_pal
    clr.l   jag_pending_pal
    move.l  #POLY_LIST_0, jag_poly_base
    move.l  #POLY_LIST_0_END, jag_poly_end
    move.l  #POLY_LIST_0, jag_poly_ptr
    clr.w   jag_poly_buf_idx
    clr.w   jag_has_3d
    clr.w   jag_tom_busy
    move.w  #1, jag_back_idx
    clr.l   jag_joy_prev
    clr.w   jag_wdog_cnt

    ; Initialize Video & Object Processor
    bsr     InitVideo
    bsr     BuildObjList

    move.l  #obj_list_buf, d0
    swap    d0
    move.l  d0, olp2set
    move.l  #G_OLP_ADDR, G_PC
    move.l  #RISCGO, G_CTRL
.wait_olp:
    move.l  G_CTRL, d0
    andi.l  #1, d0
    bne.s   .wait_olp

    ; Copy tom_xform.bin to Tom GPU SRAM ($F03B80..$F03FFF, overwriting one-shot gSetOLP)
    lea     tom_xform_data, a0
    lea     G_XFORM_ADDR, a1
    move.w  #(tom_xform_end-tom_xform_data+3)/4-1, d0
.cpy_xform:
    move.l  (a0)+, (a1)+
    dbra    d0, .cpy_xform

    ; Fill 68000 exception vectors $000008..$00013F with exc_other, except $14 (div-by-zero -> $059394 rte)
    lea     $000008.w, a0
    move.l  #exc_other, d0
.fill_vecs:
    move.l  d0, (a0)+
    cmpa.w  #$0140, a0
    bne.s   .fill_vecs
    move.l  #$00059394, $000014.w   ; 3D divide-by-zero rte

    ; Install diagnostic crash handlers
    move.l  #exc_bus_err, $000008.w
    move.l  #exc_addr_err, $00000c.w
    move.l  #exc_illegal, $000010.w
    move.l  #exc_chk, $000018.w
    move.l  #exc_trapv, $00001c.w
    move.l  #exc_priv, $000020.w
    move.l  #exc_linea, $000028.w
    move.l  #exc_linef, $00002c.w

    ; Install VI handler at $100 (LEVEL0) and enable interrupts
    move.l  #jag_vbl_isr, LEVEL0
    move.w  a_vde, d0
    ori.w   #1, d0
    move.w  d0, VI
    move.w  #C_VIDENA, INT1
    move.w  #$06C7, VMODE           ; 320px wide, 16-bit RGB CLUT, VIDEN

    move.w  sr, d0
    andi.w  #$F8FF, d0
    move.w  d0, sr

    ; Launch Damocles!
    jmp     $0593b6.l

; ---------------------------------------------------------------------------
; jag_screen_flip — called from $059982 with d0.b = ST screen high byte ($06/$07)
; Must preserve all registers!
; ---------------------------------------------------------------------------
jag_screen_flip:
    movem.l d0-d4/a0, -(sp)
    clr.w   jag_wdog_cnt

    ; 1. Wait for previous async Tom frame (if any) and publish its buffer
    bsr     jag_wait_tom_idle

    ; 2. Snapshot & finalize current frame's display list, then swap to other buffer
    move.l  jag_poly_base, d3       ; d3 = this frame's display list
    move.w  jag_has_3d, d4          ; d4 = 1 if 3D viewport clear was emitted
    movea.l jag_poly_ptr, a0
    move.l  #$FFFFFFFF, (a0)        ; end-of-list sentinel
    clr.w   jag_has_3d

    eori.w  #1, jag_poly_buf_idx
    beq.s   .use_buf0
    move.l  #POLY_LIST_1, jag_poly_base
    move.l  #POLY_LIST_1_END, jag_poly_end
    move.l  #POLY_LIST_1, jag_poly_ptr
    bra.s   .buf_swapped
.use_buf0:
    move.l  #POLY_LIST_0, jag_poly_base
    move.l  #POLY_LIST_0_END, jag_poly_end
    move.l  #POLY_LIST_0, jag_poly_ptr
.buf_swapped:

    ; 3. Determine ST source buffer ($068000 or $078000)
    move.l  #$068000, d1
    cmpi.b  #$06, d0
    beq.s   .src_ok
    move.l  #$078000, d1
.src_ok:

    ; 4. Determine horizon split Y (0..136) and overlay state
    move.l  #136, d2
    jsr     $0ba00c.l               ; d0.b = ovl_active
    tst.b   d0
    bne.s   .hor_ok                 ; overlay active -> full 136 lines bank 0
    movea.l $7c14.w, a0
    cmpa.w  #0, a0
    beq.s   .hor_ok
    tst.w   32(a0)
    bmi.s   .hor_ok
    moveq   #0, d0
    move.w  $7bfc.w, d0
    beq.s   .hor_ok
    cmpi.w  #136, d0
    bhi.s   .hor_ok
    move.l  d0, d2
.hor_ok:

    ; 5. Pick back chunky buffer
    move.l  #CHUNKY_FB0, d0
    tst.w   jag_back_idx
    beq.s   .dst_ok
    move.l  #CHUNKY_FB1, d0
.dst_ok:

    ; 6. Fill P2C_PARAMS and snapshot palette ($7c14.w -> jag_pal_0 / jag_pal_1)
    lea     P2C_PARAMS, a0
    move.l  d1, (a0)+               ; +$00: src_ptr
    move.l  d0, (a0)+               ; +$04: dst_ptr
    move.l  d2, (a0)+               ; +$08: horizon_y
    clr.l   (a0)+                   ; +$0C: done_flag = 0

    moveq   #0, d2                  ; d2 = snapped palette ptr (or 0)
    movea.l $7c14.w, a1
    cmpa.w  #0, a1
    beq.s   .pal_snap_done
    lea     jag_pal_0, a0
    tst.w   jag_back_idx
    beq.s   .pal_dst_ok
    lea     jag_pal_1, a0
.pal_dst_ok:
    move.l  a0, d2
    moveq   #16, d1                 ; 17 words (0..15 + ground 32(a1))
.pal_cp:
    move.w  (a1)+, (a0)+
    dbra    d1, .pal_cp
.pal_snap_done:

    ; Check if 3D frame (d4 != 0) and overlay is closed
    tst.w   d4
    beq.s   .sync_200
    move.l  d0, -(sp)
    jsr     $0ba00c.l
    move.b  d0, d1
    move.l  (sp)+, d0
    tst.b   d1
    bne.s   .sync_200

    ; Async 3D frame: 64-line HUD p2c -> chain into tom_rast -> return immediately
    move.l  #136, P2C_PARAMS+16     ; +$10: p2c_start_y = 136 (64-line HUD only)
    move.l  d3, P2C_PARAMS+20       ; +$14: poly_list_ptr
    move.l  d0, jag_pending_fb
    move.l  d2, jag_pending_pal
    move.w  #1, jag_tom_busy
    eori.w  #1, jag_back_idx
    move.l  #G_RAM, G_PC
    move.l  #RISCGO, G_CTRL
    movem.l (sp)+, d0-d4/a0
    rts

.sync_200:
    ; Sync 200-line frame (title/overlay/non-3D)
    clr.l   P2C_PARAMS+16           ; +$10: p2c_start_y = 0 (full 200 lines)
    clr.l   P2C_PARAMS+20           ; +$14: poly_list_ptr = 0 (halt after p2c)
    move.l  #G_RAM, G_PC
    move.l  #RISCGO, G_CTRL
.wait_p2c:
    tst.l   P2C_PARAMS+12
    beq.s   .wait_p2c
.wait_gpu_halt:
    move.l  G_CTRL, d1
    andi.l  #1, d1
    bne.s   .wait_gpu_halt

    move.l  d0, jag_front_fb
    move.l  d2, jag_front_pal
    eori.w  #1, jag_back_idx
    movem.l (sp)+, d0-d4/a0
    rts

; ---------------------------------------------------------------------------
; jag_emit_poly — hooked at $04f9ce (after clip & palette index resolve)
; Inputs: d0.w = color (0..15), $4f87a.w = N (>=3), $c988.l = N*(x.w,y.w)
; Stack:  (sp) = saved a0 (from $04f96e: move.l a0, -(a7))
; ---------------------------------------------------------------------------
jag_emit_poly:
    move.w  $04f87a.l, d1           ; N (vertex count)
    cmpi.w  #3, d1
    blt.s   .ep_done
    cmpi.w  #32, d1
    bgt.s   .ep_done
    movea.l jag_poly_ptr, a2
    cmpa.l  jag_poly_end, a2
    bhs.s   .ep_done
    andi.w  #$0F, d0
    move.w  d0, (a2)+               ; color
    move.w  d1, (a2)+               ; N
    lea     $00c988.l, a1
    subq.w  #1, d1
.ep_cpy:
    move.l  (a1)+, (a2)+            ; (x.w << 16) | y.w
    dbra    d1, .ep_cpy
    move.l  a2, jag_poly_ptr
.ep_done:
    movea.l (sp)+, a0               ; match $04fb6e exit
    rts

; ---------------------------------------------------------------------------
; jag_emit_line — hooked at $057c28, $057c7e, $057cbc (replaces move.w #$a0,d0; jmp (a4))
; Inputs: a3.w = (color<<5)|(octant<<2), d1.w = $2f3f-x0, d2.w = $8000+y0*160,
;         d3.w = 16-bit slope, d5.w = $2f3f-x1, d6.w = $8000+y1*160
; Emits 3-long CMD_LINE into POLY_LIST_BUF for Tom GPU in exact Painter's Order.
; ---------------------------------------------------------------------------
jag_emit_line:
    movem.l d0-d4/a1, -(sp)
    movea.l jag_poly_ptr, a1
    cmpa.l  jag_poly_end, a1
    bhs.s   .el_done

    move.w  a3, d0
    lsr.w   #2, d0                  ; (color << 3) | octant
    move.w  d0, d4
    andi.w  #7, d4                  ; d4 = octant (0..7)
    lsr.w   #3, d0
    andi.w  #$0F, d0                ; d0 = color (0..15)
    lsl.w   #8, d0
    or.w    d4, d0
    move.w  #$FFFE, (a1)+           ; CMD_LINE tag
    move.w  d0, (a1)+               ; (color << 8) | octant

    move.w  #$2f3f, d0
    sub.w   d1, d0                  ; x0
    move.w  d0, (a1)+

    subi.w  #$8000, d2              ; y0 * 160
    andi.l  #$FFFF, d2
    divu.w  #160, d2                ; y0
    move.w  d2, (a1)+

    addq.w  #1, d4
    btst    #1, d4                  ; Y-major if octant in {1,2,5,6}
    bne.s   .el_ymaj
    move.w  #$2f3f, d0
    sub.w   d5, d0                  ; x1 stop
    bra.s   .el_stop
.el_ymaj:
    move.w  d6, d0
    subi.w  #$8000, d0
    andi.l  #$FFFF, d0
    divu.w  #160, d0                ; y1 stop
.el_stop:
    move.w  d0, (a1)+               ; stop
    move.w  d3, (a1)+               ; slope
    move.l  a1, jag_poly_ptr
.el_done:
    movem.l (sp)+, d0-d4/a1
    rts

; ---------------------------------------------------------------------------
; jag_emit_clear — hooked at $059ce2 (replaces 320x136 planar viewport clear)
; ---------------------------------------------------------------------------
jag_emit_clear:
    move.l  a0, -(sp)
    movea.l jag_poly_ptr, a0
    cmpa.l  jag_poly_end, a0
    bhs.s   .ec_done
    move.l  #$FFFD0008, (a0)+       ; CMD_CLEAR, color 8
    move.l  a0, jag_poly_ptr
.ec_done:
    move.w  #1, jag_has_3d
    movea.l (sp)+, a0
    rts

; ---------------------------------------------------------------------------
; jag_emit_hor_full — hooked at $059c30 (full-viewport ground fill, color 15)
; ---------------------------------------------------------------------------
jag_emit_hor_full:
    move.l  a0, -(sp)
    movea.l jag_poly_ptr, a0
    cmpa.l  jag_poly_end, a0
    bhs.s   .ehf_done
    move.l  #$FFFD000F, (a0)+       ; CMD_CLEAR, color 15
    move.l  a0, jag_poly_ptr
.ehf_done:
    movea.l (sp)+, a0
    rts

; ---------------------------------------------------------------------------
; jag_emit_horizon — hooked at $059bbc (tilted horizon fill, color 15)
; Inputs: d0.w = y_start (0..135), d1.w != 0 -> fill_left, d4.l >= 0 -> fill_top,
;         d7.l = x_fp (16.16), a3.l = dx_dy (16.16)
; ---------------------------------------------------------------------------
jag_emit_horizon:
    movem.l d0-d2/a0, -(sp)
    movea.l jag_poly_ptr, a0
    cmpa.l  jag_poly_end, a0
    bhs.s   .eh_done
    moveq   #0, d2
    tst.w   d1
    beq.s   .eh_nl
    ori.w   #$0100, d2              ; bit 0: fill_left
.eh_nl:
    tst.l   d4
    bmi.s   .eh_nt
    ori.w   #$0200, d2              ; bit 1: fill_top
.eh_nt:
    andi.w  #$00FF, d0
    or.w    d2, d0
    move.w  #$FFF9, (a0)+           ; CMD_HORIZON
    move.w  d0, (a0)+               ; (flags << 8) | y_start
    move.l  d7, (a0)+               ; x_fp
    move.l  a3, (a0)+               ; dx_dy
    move.l  a0, jag_poly_ptr
.eh_done:
    movem.l (sp)+, d0-d2/a0
    rts

; ---------------------------------------------------------------------------
; jag_emit_stars — hooked at $0516ca (80-star starfield)
; Input: a1 = star color table
; ---------------------------------------------------------------------------
jag_emit_stars:
    movem.l d0-d3/d5/a0/a2, -(sp)
    lea     $003640.l, a0
    movea.l jag_poly_ptr, a2
    moveq   #79, d5
.es_lp:
    adda.w  #12, a0
    move.w  (a0)+, d2               ; color table offset
    move.w  (a0)+, d0               ; x_rev
    move.w  (a0)+, d1               ; y
    cmpa.l  jag_poly_end, a2
    bhs.s   .es_next
    move.w  (a1, d2.w), d2
    lsr.w   #5, d2
    andi.w  #$0F, d2                ; color (0..15)
    move.w  #$FFFC, (a2)+           ; CMD_PIXEL
    move.w  d2, (a2)+
    move.w  #319, d3
    sub.w   d0, d3                  ; x = 319 - x_rev
    move.w  d3, (a2)+
    move.w  d1, (a2)+
.es_next:
    dbra    d5, .es_lp
    move.l  a2, jag_poly_ptr
    movem.l (sp)+, d0-d3/d5/a0/a2
    rts

; ---------------------------------------------------------------------------
; jag_emit_eris_dot — hooked at $0511da (interstellar approaching Eris dot)
; Replaces planar pixel at (159, 67) color 12, then resumes at $051206
; ---------------------------------------------------------------------------
jag_emit_eris_dot:
    move.l  a0, -(sp)
    movea.l jag_poly_ptr, a0
    cmpa.l  jag_poly_end, a0
    bhs.s   .eed_done
    move.l  #$FFFC000C, (a0)+       ; CMD_PIXEL, color 12 (white)
    move.l  #$009F0043, (a0)+       ; x = 319 - $a0 = 159, y = $43 = 67
    move.l  a0, jag_poly_ptr
.eed_done:
    movea.l (sp)+, a0
    jmp     $051206.l

; ---------------------------------------------------------------------------
; jag_emit_pixel — hooked at $04ff98 (space/night stars + single pixel plot)
; Inputs: d0.w = x_rev (319 - x), d1.w = y, d2.w = color * 4
; ---------------------------------------------------------------------------
jag_emit_pixel:
    movem.l d0-d2/a0, -(sp)
    movea.l jag_poly_ptr, a0
    cmpa.l  jag_poly_end, a0
    bhs.s   .epx_done
    lsr.w   #2, d2
    andi.w  #$0F, d2
    neg.w   d0
    addi.w  #319, d0
    move.w  #$FFFC, (a0)+           ; CMD_PIXEL
    move.w  d2, (a0)+
    move.w  d0, (a0)+
    move.w  d1, (a0)+
    move.l  a0, jag_poly_ptr
.epx_done:
    movem.l (sp)+, d0-d2/a0
    rts

; ---------------------------------------------------------------------------
; jag_emit_vwall — hooked at $0575ba (vertical walls & opening/closing doors)
; Inputs: d0.w = color (0..15), (d1.w,d2.w)=TL, (d3.w,d4.w)=TR, (d3.w,d6.w)=BR, (d1.w,d5.w)=BL
; Emits standard 4-vertex CMD_POLY into POLY_LIST_BUF.
; ---------------------------------------------------------------------------
jag_emit_vwall:
    movem.l d0/a0, -(sp)
    movea.l jag_poly_ptr, a0
    cmpa.l  jag_poly_end, a0
    bhs.s   .evw_done
    andi.w  #$0F, d0
    move.w  d0, (a0)+               ; color
    move.w  #4, (a0)+               ; N = 4
    move.w  d1, (a0)+               ; v0: top-left
    move.w  d2, (a0)+
    move.w  d3, (a0)+               ; v1: top-right
    move.w  d4, (a0)+
    move.w  d3, (a0)+               ; v2: bottom-right
    move.w  d6, (a0)+
    move.w  d1, (a0)+               ; v3: bottom-left
    move.w  d5, (a0)+
    move.l  a0, jag_poly_ptr
.evw_done:
    movem.l (sp)+, d0/a0
    rts

; ---------------------------------------------------------------------------
; jag_circ_setup — hooked at $0459c8 (planet/moon circle setup)
; Inputs: d6.w = y_start*2, d0.l = (cR*4 << 16) | (cL*4), $42c06.l sign swaps
; ---------------------------------------------------------------------------
jag_circ_setup:
    move.w  d6, d7
    lsr.w   #1, d7
    move.w  d7, jag_circ_y
    tst.w   $042c06.l
    bpl.s   .jcs_ord
    swap    d0
.jcs_ord:
    move.w  d0, d7
    lsr.w   #2, d7
    andi.w  #$0F, d7
    move.w  d7, jag_circ_cl
    swap    d0
    move.w  d0, d7
    lsr.w   #2, d7
    andi.w  #$0F, d7
    move.w  d7, jag_circ_cr
    jmp     $0459ea.l

; ---------------------------------------------------------------------------
; jag_emit_circle_spans — hooked at $045a64 (planet/moon left & right half-spans)
; Inputs: d1.w = xl, d2.w = xmid, d3.w = cx, d0.w = half_width (xr = d3+d0)
; ---------------------------------------------------------------------------
jag_emit_circle_spans:
    movea.l jag_poly_ptr, a0
    cmpa.l  jag_poly_end, a0
    bhs.s   .ecs_done
    move.w  jag_circ_y, d7
    andi.w  #$00FF, d7

    ; Left span: xl (d1) .. xmid (d2) in jag_circ_cl
    move.w  jag_circ_cl, d6
    lsl.w   #8, d6
    or.w    d7, d6
    move.w  #$FFFA, (a0)+           ; CMD_SPAN
    move.w  d6, (a0)+
    move.w  d1, (a0)+
    move.w  d2, (a0)+

    ; Right span: xmid (d2) .. xr (d3+d0) in jag_circ_cr
    move.w  jag_circ_cr, d6
    lsl.w   #8, d6
    or.w    d7, d6
    move.w  #$FFFA, (a0)+           ; CMD_SPAN
    move.w  d6, (a0)+
    move.w  d2, (a0)+
    move.w  d3, d6
    add.w   d0, d6
    move.w  d6, (a0)+
    move.l  a0, jag_poly_ptr
.ecs_done:
    addq.w  #1, jag_circ_y
    jmp     $045a7c.l

; ---------------------------------------------------------------------------
; jag_wait_tom_idle — waits for any async tom_p2c+tom_rast job and publishes FB
; ---------------------------------------------------------------------------
jag_wait_tom_idle:
    tst.w   jag_tom_busy
    beq.s   .wti_done
    move.l  d0, -(sp)
.wti_wait_flag:
    tst.l   P2C_PARAMS+12
    beq.s   .wti_wait_flag
.wti_wait_halt:
    move.l  G_CTRL, d0
    andi.l  #1, d0
    bne.s   .wti_wait_halt
    move.l  jag_pending_fb, jag_front_fb
    move.l  jag_pending_pal, jag_front_pal
    clr.w   jag_tom_busy
    move.l  (sp)+, d0
.wti_done:
    rts

; ---------------------------------------------------------------------------
; jag_xform_run — shared helper to run tom_xform ($F03B80) on Tom GPU
; Inputs: d0=mode(0/1), d1=src_ptr(a4/a0), a1=cam_x, a2=cam_y, a3=cam_z
; Output: d0 = XFORM_PARAMS+$1C (final a4 for mode 0)
; ---------------------------------------------------------------------------
jag_xform_run:
    movem.l d1-d3/a0-a1, -(sp)
    move.l  d0, -(sp)
    bsr     jag_wait_tom_idle
    move.l  (sp)+, d0

    lea     XFORM_PARAMS, a0
    move.l  d0, (a0)+               ; +$00: mode
    move.l  d1, (a0)+               ; +$04: src_ptr
    move.l  a1, (a0)+               ; +$08: cam_x
    move.l  a2, (a0)+               ; +$0C: cam_y
    move.l  a3, (a0)+               ; +$10: cam_z

    ; Select full 3x3 matrix ($42c20) or yaw-only matrix (jag_yaw_mat)
    cmpi.w  #1, $7a8e.w
    beq.s   .xf_yaw
    tst.w   $7a90.w
    bmi.s   .xf_yaw
    move.l  #$042c20, (a0)+         ; +$14: mat_ptr
    bra.s   .xf_fov
.xf_yaw:
    lea     jag_yaw_mat, a1
    move.l  a1, (a0)+               ; +$14: mat_ptr
    move.l  $042c18.l, d1           ; cos
    move.l  $042c1c.l, d2           ; sin
    move.l  d1, d3
    neg.w   d3                      ; -cos
    move.l  d2, d0
    neg.w   d0                      ; -sin
    move.l  d3, (a1)+               ; m00 = -c
    move.l  #$FF001000, (a1)+       ; m01 = 0
    move.l  d0, (a1)+               ; m02 = -s
    move.l  d2, (a1)+               ; m10 = s
    move.l  #$FF001000, (a1)+       ; m11 = 0
    move.l  d3, (a1)+               ; m12 = -c
    move.l  #$FF001000, (a1)+       ; m20 = 0
    move.l  #$00001000, (a1)+       ; m21 = 1.0
    move.l  #$FF001000, (a1)+       ; m22 = 0
.xf_fov:
    move.l  $7964.w, (a0)+          ; +$18: fov_scale
    clr.l   (a0)                    ; +$1C: done_flag = 0

    move.l  #G_XFORM_ADDR, G_PC
    move.l  #RISCGO, G_CTRL
.xf_wait_flag:
    tst.l   XFORM_PARAMS+28
    beq.s   .xf_wait_flag
.xf_wait_halt:
    move.l  G_CTRL, d0
    andi.l  #1, d0
    bne.s   .xf_wait_halt

    move.l  XFORM_PARAMS+28, d0
    movem.l (sp)+, d1-d3/a0-a1
    rts

; ---------------------------------------------------------------------------
; jag_xform_ground_obj — hooked at $05655e (mode 0)
; ---------------------------------------------------------------------------
jag_xform_ground_obj:
    movea.l $79ba.w, a2
    moveq   #0, d0
    move.l  a4, d1
    bsr     jag_xform_run
    movea.l d0, a4                  ; final a4 past $8000 sentinel
    movea.l #$064000, a5
    movea.l #$060000, a6
    jmp     $0565ae.l

; ---------------------------------------------------------------------------
; jag_xform_world — hooked at $0565fa (mode 1)
; ---------------------------------------------------------------------------
jag_xform_world:
    moveq   #1, d0
    move.l  a0, d1
    bsr     jag_xform_run
    movea.l #$064000, a5
    movea.l #$060000, a6
    jmp     $056634.l

; ---------------------------------------------------------------------------
; jag_vbl_isr — Jaguar Level 0 (VI) Interrupt Service Routine ($100)
; ---------------------------------------------------------------------------
jag_vbl_isr:
    ori.w   #$0700, sr              ; non-reentrant VBL
    movem.l d0-d7/a0-a6, -(sp)

    bsr     BuildObjList

    bsr     jag_update_clut
    bsr     jag_poll_input

    ; 3-second freeze watchdog: if no jag_screen_flip for 180 VBLs (while unpaused & overlay closed),
    ; display interrupted PC, SR, and ($7a8e<<16)|$51d98 on jag_crash_screen
    tst.w   $7a26.w
    bne.s   .wdog_clr
    jsr     $0ba00c.l
    tst.b   d0
    beq.s   .wdog_tick
.wdog_clr:
    clr.w   jag_wdog_cnt
    bra.s   .wdog_ok
.wdog_tick:
    addq.w  #1, jag_wdog_cnt
    cmpi.w  #180, jag_wdog_cnt
    blo.s   .wdog_ok
    move.w  #$2700, sr
    moveq   #0, d0
    move.b  #$FF, d0                ; VEC = FF (watchdog)
    move.w  60(sp), d2              ; interrupted SR
    move.l  62(sp), d1              ; interrupted PC
    move.w  $7a8e.w, d3
    swap    d3
    move.w  $51d98.l, d3            ; FA = ($7a8e<<16) | $51d98
    bra     jag_crash_screen
.wdog_ok:

    ; Unified 60->50 Hz NTSC divider (skip 1 of every 6 VBLs before game/text/clock ticks)
    tst.b   jag_is_ntsc
    beq.s   .vbl_run_50hz
    addq.b  #1, jag_vbl_div
    cmpi.b  #6, jag_vbl_div
    blo.s   .vbl_run_50hz
    clr.b   jag_vbl_div
    move.w  #$101, INT1
    move.w  #$0, INT2
    movem.l (sp)+, d0-d7/a0-a6
    rte

.vbl_run_50hz:
    ; Run Damocles VBL game logic ($051d26 x2, $4bf54/$4bf58 audio, $052402, $05293e, $051e26)
    jsr     $051d26.l
    jsr     $051d26.l
    movea.l $4bf54.l, a0
    cmpa.w  #0, a0
    beq.s   .no_aud1
    jsr     (a0)
.no_aud1:
    movea.l $4bf58.l, a0
    cmpa.w  #0, a0
    beq.s   .no_aud2
    jsr     (a0)
.no_aud2:
    jsr     $052402.l
    jsr     $05293e.l
    jmp     $051e26.l

jag_vbl_exit:
    move.w  #$101, INT1
    move.w  #$0, INT2
    movem.l (sp)+, d0-d7/a0-a6
    rte

; ---------------------------------------------------------------------------
; jag_update_clut — Convert ST palettes to 4-bank Jaguar CLUT ($F00400)
; ---------------------------------------------------------------------------
jag_update_clut:
    ; Check overlay active first
    jsr     $0ba00c.l               ; d0.b = ovl_active, a0 = #ovl_pal
    tst.b   d0
    beq.s   .not_ovl
    ; Fill Bank 0 (0..15) with ovl_pal
    lea     CLUT, a1
    moveq   #15, d7
.ovl_c:
    move.w  (a0)+, d0
    bsr     st_to_jag_color
    move.w  d1, (a1)+
    dbra    d7, .ovl_c
    rts

.not_ovl:
    movea.l jag_front_pal, a2
    cmpa.w  #0, a2
    bne.s   .got_pal
    movea.l $7c14.w, a2
    cmpa.w  #0, a2
    beq     .clut_done
.got_pal:

    ; Check hit-flash ($51d24.l)
    tst.w   $51d24.l
    beq.s   .norm_pal
    lsl.w   $51d24.l
    bcc.s   .norm_pal
    ; White flash across Bank 0 & 1
    lea     CLUT, a1
    clr.w   (a1)+
    moveq   #30, d7
.w_lp:
    move.w  #$FFFF, (a1)+
    dbra    d7, .w_lp
    bra.s   .do_hud

.norm_pal:
    ; Bank 0 (0..15): from ($7c14.w)
    movea.l a2, a0
    lea     CLUT, a1
    moveq   #15, d7
.b0_lp:
    move.w  (a0)+, d0
    bsr     st_to_jag_color
    move.w  d1, (a1)+
    dbra    d7, .b0_lp

    ; Bank 1 (16..31): copy Bank 0, update $7c8a.w from 32(a2) if >= 0, replace index 8 (CLUT[24])
    move.w  32(a2), d0
    bmi.s   .no_gnd_upd
    move.w  d0, $7c8a.w
.no_gnd_upd:
    lea     CLUT, a0
    lea     CLUT+32, a1
    moveq   #15, d7
.b1_lp:
    move.w  (a0)+, (a1)+
    dbra    d7, .b1_lp
    move.w  $7c8a.w, d0
    bsr     st_to_jag_color
    move.w  d1, CLUT+48             ; (16+8)*2 = 48

.do_hud:
    ; Bank 2 (32..47): entry 0 = ($7c14)[0], entries 1..15 = $6fd02
    lea     CLUT+64, a1
    move.w  (a2), d0
    bsr     st_to_jag_color
    move.w  d1, (a1)+
    lea     $6fd02.l, a0
    moveq   #14, d7
.b2_lp:
    move.w  (a0)+, d0
    bsr     st_to_jag_color
    move.w  d1, (a1)+
    dbra    d7, .b2_lp

    ; Bank 3 (48..63): copy Bank 2, replace entry 1 (CLUT[49]) with $6fd20.l
    lea     CLUT+64, a0
    lea     CLUT+96, a1
    moveq   #15, d7
.b3_lp:
    move.w  (a0)+, (a1)+
    dbra    d7, .b3_lp
    move.w  $6fd20.l, d0
    bsr     st_to_jag_color
    move.w  d1, CLUT+98             ; (48+1)*2 = 98

.clut_done:
    rts

; Convert ST RGB333 ($0RGB) in d0.w -> Jaguar R5B5G6 in d1.w
; Clobbers d2, d3
st_to_jag_color:
    ; R3 in bits 10..8 -> R5 in bits 15..11
    move.w  d0, d1
    andi.w  #$0700, d1
    lsl.w   #5, d1                  ; R3 in 15..13
    move.w  d0, d2
    andi.w  #$0600, d2
    lsl.w   #2, d2                  ; R3>>1 in 12..11
    or.w    d2, d1
    ; B3 in bits 2..0 -> B5 in bits 10..6
    move.w  d0, d2
    andi.w  #$0007, d2
    lsl.w   #8, d2                  ; B3 in 10..8
    or.w    d2, d1
    move.w  d0, d2
    andi.w  #$0006, d2
    lsl.w   #5, d2                  ; B3>>1 in 7..6
    or.w    d2, d1
    ; G3 in bits 6..4 -> G6 in bits 5..0
    move.w  d0, d2
    andi.w  #$0070, d2
    move.w  d2, d3
    lsr.w   #1, d2                  ; G3 in 5..3
    lsr.w   #4, d3                  ; G3 in 2..0
    or.w    d2, d1
    or.w    d3, d1
    rts

; ---------------------------------------------------------------------------
; InitVideo — standard NTSC/PAL setup
; ---------------------------------------------------------------------------
InitVideo:
    movem.l d0-d6, -(sp)
    move.w  CONFIG, d0
    andi.w  #VIDTYPE, d0
    beq.s   .pal
    move.w  #NTSC_HMID, d2
    move.w  #NTSC_WIDTH, d0
    move.w  #NTSC_VMID, d6
    move.w  #NTSC_HEIGHT, d4
    bra.s   .calc
.pal:
    move.w  #PAL_HMID, d2
    move.w  #PAL_WIDTH, d0
    move.w  #PAL_VMID, d6
    move.w  #PAL_HEIGHT, d4
.calc:
    move.w  d0, d1
    asr.w   #1, d1
    sub.w   d1, d2
    add.w   #4, d2
    sub.w   #1, d1
    ori.w   #$400, d1
    move.w  d1, HDE
    move.w  d2, HDB1
    move.w  d2, HDB2
    move.w  d6, d5
    sub.w   d4, d5
    move.w  d5, a_vdb
    add.w   d4, d6
    move.w  d6, a_vde
    move.w  a_vdb, VDB
    move.w  #$FFFF, VDE
    move.l  #0, BORD1
    move.w  #0, BG
    movem.l (sp)+, d0-d6
    rts

; ---------------------------------------------------------------------------
; BuildObjList — 320x200 8bpp CLUT BITMAP (jag_front_fb) + STOP
; ---------------------------------------------------------------------------
BuildObjList:
    movem.l d0-d4/a0, -(sp)
    lea     obj_list_buf, a0
    move.l  #obj_list_buf+16, d2
    move.l  d2, d3
    lsr.l   #8, d2
    lsr.l   #3, d2
    swap    d3
    clr.w   d3
    lsl.l   #5, d3

    move.l  jag_front_fb, d0
    lsl.l   #8, d0
    andi.l  #$FFFFF800, d0
    or.l    d2, d0
    move.l  d0, (a0)+

    move.w  a_vdb, d4
    add.w   #40, d4
    lsl.w   #3, d4
    move.l  #200, d1
    lsl.l   #8, d1
    lsl.l   #6, d1
    or.w    d4, d1
    or.l    d3, d1
    move.l  d1, (a0)+

    move.l  #(40>>4), (a0)+
    move.l  #((40&$F)<<28)|(40<<18)|(1<<15)|O_DEPTH8|0, (a0)+

    clr.l   (a0)+
    move.l  #STOPOBJ, (a0)+
    movem.l (sp)+, d0-d4/a0
    rts

; ---------------------------------------------------------------------------
; 68000 Exception Diagnostic Screen
; Displays: VV PPPPPPPP SSSS FFFFFFFF (Vector, PC, SR, FaultAddr) at top
; ---------------------------------------------------------------------------
exc_bus_err:
    move.w  #$2700, sr
    moveq   #2, d0
    bra.s   exc_grp0
exc_addr_err:
    move.w  #$2700, sr
    moveq   #3, d0
exc_grp0:
    move.l  2(sp), d3               ; fault address
    move.w  8(sp), d2               ; SR
    move.l  10(sp), d1              ; PC
    bra.s   jag_crash_screen

exc_illegal:
    move.w  #$2700, sr
    moveq   #4, d0
    bra.s   exc_grp1
exc_chk:
    move.w  #$2700, sr
    moveq   #6, d0
    bra.s   exc_grp1
exc_trapv:
    move.w  #$2700, sr
    moveq   #7, d0
    bra.s   exc_grp1
exc_priv:
    move.w  #$2700, sr
    moveq   #8, d0
    bra.s   exc_grp1
exc_linea:
    move.w  #$2700, sr
    moveq   #10, d0
    bra.s   exc_grp1
exc_linef:
    move.w  #$2700, sr
    moveq   #11, d0
    bra.s   exc_grp1
exc_other:
    move.w  #$2700, sr
    moveq   #0, d0
    move.b  #$EE, d0
exc_grp1:
    moveq   #0, d3
    move.w  (sp), d2                ; SR
    move.l  2(sp), d1               ; PC

; d0.b = vec, d1.l = PC, d2.w = SR, d3.l = fault_addr
jag_crash_screen:
    move.w  #$F800, BG              ; Bright red background
    move.w  #$0000, CLUT+128        ; Color 64 = black
    move.w  #$FFFF, CLUT+130        ; Color 65 = white
    movea.l jag_front_fb, a0
    cmpa.w  #0, a0
    bne.s   .fb_ok
    movea.l #CHUNKY_FB0, a0
    move.l  a0, jag_front_fb
.fb_ok:
    ; Clear top 24 lines to color 64 ($40404040)
    movea.l a0, a1
    move.l  #$40404040, d4
    move.w  #(24*320/4)-1, d5
.clr_bar:
    move.l  d4, (a1)+
    dbra    d5, .clr_bar

    ; Draw 4 hex fields on y=8: VV (x=8), PC (x=32), SR (x=104), FA (x=144)
    move.l  d0, d6
    moveq   #2, d7
    lea     8*320+8(a0), a2
    bsr.s   jag_draw_hex

    move.l  d1, d6
    moveq   #8, d7
    lea     8*320+32(a0), a2
    bsr.s   jag_draw_hex

    moveq   #0, d6
    move.w  d2, d6
    moveq   #4, d7
    lea     8*320+104(a0), a2
    bsr.s   jag_draw_hex

    move.l  d3, d6
    moveq   #8, d7
    lea     8*320+144(a0), a2
    bsr.s   jag_draw_hex

.crash_halt:
    bsr     BuildObjList
    move.w  #20000, d0
.ch_wait:
    dbra    d0, .ch_wait
    bra.s   .crash_halt

; Draw d7 hex digits of d6.l (LSB-aligned, e.g. 2, 4, or 8 nibbles) at a2
jag_draw_hex:
    move.w  d7, d4
    lsl.w   #2, d4
    moveq   #32, d5
    sub.w   d4, d5
    lsl.l   d5, d6                  ; left-align top d7 nibbles into bits 31..28
    subq.w  #1, d7
.dh_dig:
    rol.l   #4, d6
    move.w  d6, d4
    andi.w  #$0F, d4
    lsl.w   #3, d4
    lea     crash_hex_font(pc), a3
    adda.w  d4, a3
    movea.l a2, a4
    moveq   #7, d5
.dh_row:
    move.b  (a3)+, d0
    moveq   #7, d4
.dh_col:
    btst    d4, d0
    beq.s   .dh_bg
    move.b  #65, (a4)+
    bra.s   .dh_nx
.dh_bg:
    move.b  #64, (a4)+
.dh_nx:
    dbra    d4, .dh_col
    lea     320-8(a4), a4
    dbra    d5, .dh_row
    addq.l  #8, a2
    dbra    d7, .dh_dig
    rts

crash_hex_font:
    dc.b    $3C,$66,$6E,$76,$66,$66,$3C,$00 ; 0
    dc.b    $18,$38,$18,$18,$18,$18,$7E,$00 ; 1
    dc.b    $3C,$66,$06,$1C,$30,$60,$7E,$00 ; 2
    dc.b    $3C,$66,$06,$1C,$06,$66,$3C,$00 ; 3
    dc.b    $0C,$1C,$3C,$6C,$7E,$0C,$0C,$00 ; 4
    dc.b    $7E,$60,$7C,$06,$06,$66,$3C,$00 ; 5
    dc.b    $3C,$60,$7C,$66,$66,$66,$3C,$00 ; 6
    dc.b    $7E,$06,$0C,$18,$30,$30,$30,$00 ; 7
    dc.b    $3C,$66,$66,$3C,$66,$66,$3C,$00 ; 8
    dc.b    $3C,$66,$66,$3E,$06,$06,$3C,$00 ; 9
    dc.b    $18,$3C,$66,$66,$7E,$66,$66,$00 ; A
    dc.b    $7C,$66,$66,$7C,$66,$66,$7C,$00 ; B
    dc.b    $3C,$66,$60,$60,$60,$66,$3C,$00 ; C
    dc.b    $78,$6C,$66,$66,$66,$6C,$78,$00 ; D
    dc.b    $7E,$60,$60,$7C,$60,$60,$7E,$00 ; E
    dc.b    $7E,$60,$60,$7C,$60,$60,$60,$00 ; F

; ---------------------------------------------------------------------------
; Include JagPad input handler
; ---------------------------------------------------------------------------
    .include "jag_input.s"

; ---------------------------------------------------------------------------
; gSetOLP — tiny GPU helper copied to $F03F00
; ---------------------------------------------------------------------------
    .long
gSetOLP_src:
    .gpu
    .org    G_OLP_ADDR
    movei   #olp2set, r0
    load    (r0), r1
    movei   #OLP, r0
    store   r1, (r0)
    moveq   #0, r0
    movei   #G_CTRL, r1
    store   r0, (r1)
    nop
    nop
    .68000
gSetOLP_end:

    .data
    .long
tom_p2c_data:
    .incbin "work/tom_p2c.bin"
tom_p2c_end:

    .long
tom_rast_data:
    .incbin "work/tom_rast.bin"
tom_rast_end:

    .long
tom_xform_data:
    .incbin "work/tom_xform.bin"
tom_xform_end:

    .long
jerry_ym_data:
    .incbin "work/jerry_ym.bin"
jerry_ym_end:

    .long
dam_enh_data:
    .incbin "work/dam_enh_jag.bin"
dam_enh_end:

    .long
dam_ram_data:
    .incbin "work/damocles_ram_ym.bin"
dam_ram_end:

    .bss
    .phrase
obj_list_buf:   .ds.l   8
olp2set:        .ds.l   1
jag_front_fb:   .ds.l   1
jag_pending_fb: .ds.l   1
jag_front_pal:  .ds.l   1
jag_pending_pal: .ds.l  1
jag_pal_0:      .ds.w   17
jag_pal_1:      .ds.w   17
jag_yaw_mat:    .ds.l   9
jag_poly_base:  .ds.l   1
jag_poly_end:   .ds.l   1
jag_poly_ptr:   .ds.l   1
jag_joy_prev:   .ds.l   1
jag_back_idx:   .ds.w   1
jag_poly_buf_idx: .ds.w 1
jag_has_3d:     .ds.w   1
jag_tom_busy:   .ds.w   1
jag_circ_y:     .ds.w   1
jag_circ_cl:    .ds.w   1
jag_circ_cr:    .ds.w   1
jag_wdog_cnt:   .ds.w   1
a_vdb:          .ds.w   1
a_vde:          .ds.w   1
jag_is_ntsc:    .ds.b   1
jag_vbl_div:    .ds.b   1
    .even
