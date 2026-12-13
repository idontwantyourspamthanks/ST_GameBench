; ===========================================================================
; jag_boot.s — Damocles Atari Jaguar Stage 1 Runtime & Boot Stub
; Linked at $802000 (ROM), BSS at $180010 (DRAM).
; ===========================================================================

    .include "jaguar.inc"

P2C_PARAMS      .equ    $180000
XFORM_PARAMS    .equ    $180020
TOM_XF_PARAMS   .equ    $180060
DSP_WAKE_FLAG   .equ    $F1CFC0
DRAM_TOM_RAST   .equ    $190000
DRAM_TOM_XF     .equ    $191000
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
    ; Relocate jag_boot runtime code (_start..jag_code_end, ~12 KB) from slow ROM ($802000)
    ; into zero-wait-state DRAM ($1A0000) so all hot 68000 hooks run 2-3x faster!
    lea     _start(pc), a0
    lea     $1A0000.l, a1
    move.w  #(jag_code_end-_start+3)/4-1, d0
.reloc_dram:
    move.l  (a0)+, (a1)+
    dbra    d0, .reloc_dram
    jmp     jag_dram_start.l

jag_dram_start:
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
    lea     tom_p2c_data+$662000, a0
    lea     G_RAM, a1
    move.w  #(tom_p2c_end-tom_p2c_data)/4-1, d0
.cpy_gpu:
    move.l  (a0)+, (a1)+
    dbra    d0, .cpy_gpu

    ; Copy tom_rast.bin to Tom GPU SRAM ($F03170) and DRAM ($190000) for fast Blitter swap
    lea     tom_rast_data+$662000, a0
    lea     G_RAST_ADDR, a1
    lea     DRAM_TOM_RAST, a2
    move.w  #(tom_rast_end-tom_rast_data+3)/4-1, d0
.cpy_rast:
    move.l  (a0)+, d1
    move.l  d1, (a1)+
    move.l  d1, (a2)+
    dbra    d0, .cpy_rast

    ; Copy tom_xform_fast.bin to DRAM ($191000) for fast Blitter swap into Tom GPU SRAM
    lea     tom_xform_data+$662000, a0
    lea     DRAM_TOM_XF, a1
    move.w  #(tom_xform_end-tom_xform_data+3)/4-1, d0
.cpy_txf:
    move.l  (a0)+, (a1)+
    dbra    d0, .cpy_txf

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
    lea     jerry_ym_data+$662000, a0
    lea     D_RAM, a1
    move.w  #(jerry_ym_end-jerry_ym_data+3)/4-1, d0
.cpy_dsp:
    move.l  (a0)+, (a1)+
    dbra    d0, .cpy_dsp
    move.l  #-1, XFORM_PARAMS+28    ; Jerry DSP xform done_flag idle sentinel
    move.l  #1, DSP_WAKE_FLAG       ; Jerry DSP internal SRAM wake flag (0 DRAM polls!)
    move.l  #19, SCLK               ; ~20.774 kHz I2S sample rate
    move.l  #$15, SMODE             ; Master I2S output
    move.l  #D_RAM, D_PC
    move.l  #RISCGO, D_CTRL

    ; Copy virgin Damocles RAM ($000400..$0b81ff, 753,152 bytes) to DRAM $000400
    lea     dam_ram_data+$662000, a0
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
    lea     dam_enh_data+$662000, a0
    lea     $0ba000.l, a1
    move.l  #(dam_enh_end-dam_enh_data+3)/4-1, d0
.cpy_enh:
    move.l  (a0)+, (a1)+
    dbra    d0, .cpy_enh

    ; Initialize dam_enh_jag ($0ba000); keep tt_fix_pending=0 (jag_vbl_isr handles 60->50 Hz)
    jsr     $0ba000.l
    lea     jag_present_overlay, a0
    jsr     $0ba014.l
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
    ; 10b. $04f8d2/$04f8e2/$04f8f2/$04f8fe: fast-path polys
    move.w  #$4ef9, $04f8d2.l
    move.l  #jag_poly_fast_200, $04f8d4.l
    move.w  #$4ef9, $04f8e2.l
    move.l  #jag_poly_fast_100, $04f8e4.l
    move.w  #$4ef9, $04f8f2.l
    move.l  #jag_poly_fast, $04f8f4.l
    move.w  #$4ef9, $04f8fe.l
    move.l  #jag_poly_fast_000, $04f900.l
    move.w  #$4e71, $04f8f8.l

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
    ; Stage 2b: offload 3D vertex transform & projection batches to Jerry DSP
    move.w  #$4ef9, $0536e0.l
    move.l  #jag_xform_obj3d, $0536e2.l
    move.w  #$4ef9, $053d28.l
    move.l  #jag_xform_roads, $053d2a.l
    move.w  #$4ef9, $053238.l
    move.l  #jag_sort_objs, $05323a.l
    move.w  #$4ef9, $05a7c0.l
    move.l  #jag_xform_city, $05a7c2.l
    move.w  #$4ef9, $05b0f2.l
    move.l  #jag_vwall_entry, $05b0f4.l
    move.w  #$4ef9, $05b1b0.l
    move.l  #jag_vwall_xclip, $05b1b2.l
    move.w  #$4ef9, $05b192.l
    move.l  #jag_vwall_fast, $05b194.l
    move.w  #$4ef9, $054a8a.l
    move.l  #jag_xform_terrain, $054a8c.l
    move.w  #$4ef9, $0530e8.l
    move.l  #jag_xform_planets, $0530ea.l
    move.w  #$4ef9, $0576c4.l
    move.l  #jag_line_fast, $0576c6.l
    move.w  #$4ef9, $053674.l
    move.l  #jag_obj_cull, $053676.l
    move.w  #$4ef9, $05aea0.l
    move.l  #jag_roof_cull_1, $05aea2.l
    move.w  #$4ef9, $05af14.l
    move.l  #jag_roof_cull_2, $05af16.l
    move.w  #$4ef9, $053fec.l
    move.l  #jag_sign_cull, $053fee.l
    move.w  #$4ef9, $0540dc.l
    move.l  #jag_xform_sign, $0540de.l
    move.w  #$4ef9, $05391a.l
    move.l  #jag_obj_polys, $05391c.l
    move.w  #$4ef9, $05663a.l
    move.l  #jag_world_polys, $05663c.l
    move.w  #$4ef9, $053e78.l
    move.l  #jag_road_polys, $053e7a.l

    ; Mirror Benson's scrolling text panel to both ST buffers every VBL (eliminates flicker)
    move.w  #$4e71, $052636.l

    ; 14. Patch remaining unpatched YM2149 writes ($0508d8 13-reg loader/silencer & $04c470)
    move.w  #$4ef9, $0508d8.l
    move.l  #jag_ym_load13, $0508da.l
    move.l  #$4e714e71, $04c470.l
    move.w  #$4e71, $04c474.l
    move.w  #$0382, $04c47a.l       ; redirect move.b #0, $8802.w -> $0382.w

    .if ^^defined PROFILE
    move.l  $059994.l, prof_orig_sync
    move.l  #prof_sync_wrap, $059994.l
    move.w  #$4ef9, $0533ca.l
    move.l  #prof_o_wrap, $0533cc.l
    move.w  #$4ef9, $053cc2.l
    move.l  #prof_r_wrap, $053cc4.l
    move.w  #$4ef9, $05a744.l
    move.l  #prof_city_wrap, $05a746.l
    .endif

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
    clr.w   jag_tom_mode
    move.w  #1, jag_back_idx
    clr.l   jag_joy_prev
    clr.w   jag_wdog_cnt
    clr.l   $1C0000
    clr.l   $1C0004
    clr.w   jag_key2_hold
    clr.w   jag_key2_held

    ; Initialize Video & Object Processor
    bsr     InitVideo
    .if ^^defined PROFILE
    clr.w   prof_land_vbl
    clr.w   prof_tp_stage
    clr.w   prof_hw_vbl
    move.w  a_vde, d0
    ori.w   #1, d0
    move.w  d0, prof_vi_line
    move.w  #625, prof_vc_max
    move.w  #4, prof_pct_mul
    move.w  #25, prof_pct_div
    tst.b   jag_is_ntsc
    beq.s   .pf_pal_vc
    move.w  #525, prof_vc_max
    move.w  #10, prof_pct_mul
    move.w  #63, prof_pct_div
.pf_pal_vc:
    .endif
    move.w  #$0000, CLUT+128        ; Color 64 = pure black (OSD bg)
    move.w  #$FFFF, CLUT+130        ; Color 65 = pure white (OSD text)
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
    clr.l   jag_last_pal_ptr        ; invalidate per-frame palette cache

    .if ^^defined PROFILE
    bsr     prof_read_ts
    sub.l   prof_fr_ts0, d0
    move.l  d0, prof_cpu_hl
    move.l  prof_o_hl, prof_osd_o
    move.l  prof_r_hl, prof_osd_r
    move.l  prof_x_hl, prof_osd_x
    move.l  prof_p_hl, prof_osd_p
    .endif

    ; 1. Swap Tom back to tom_rast (if work-stealing used Tom), wait idle, publish FB
    bsr     jag_ensure_tom_rast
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

    move.l  d0, -(sp)
    jsr     $0ba00c.l
    tst.b   d0
    move.l  (sp)+, d0
    bne.s   .sync_pub
    movea.l d0, a0
    bsr     jag_draw_osd
.sync_pub:
    move.l  d0, jag_front_fb
    move.l  d2, jag_front_pal
    eori.w  #1, jag_back_idx
    movem.l (sp)+, d0-d4/a0
    rts

; ---------------------------------------------------------------------------
; jag_poly_fast — hooked at $04f8f2 (before $04edd4 edge clipper)
; Fast-accepts polygons with all vertices on-screen (or_all == 0) and
; fast-rejects polygons wholly behind camera (and_all & $80).
; ---------------------------------------------------------------------------
; ---------------------------------------------------------------------------
; jag_poly_fast_100 / jag_poly_fast / jag_poly_fast_000
; Hooked at $04f8e2 (roads), $04f8f2 (double-sided), $04f8fe (objects).
; Rejects off-screen/behind-camera polygons via outcodes, and fast-accepts
; all z>=0 polygons within [-4096..+4095] directly to $04f992 (tom_rast clips 2D).
; ---------------------------------------------------------------------------
jag_poly_fast_200:
    move.l  #$00000200, d5
    move.w  #$00ff, $04f888.l
    movea.l a0, a1                  ; a1 = start of vertex index stream (no 2 color bytes)
    bra.s   jpf_scan
jag_poly_fast_100:
    move.l  #$00000100, d0
    move.w  #$00ff, $04f888.l
    bra.s   jpf_common
jag_poly_fast:
    moveq   #0, d0
    move.w  #$ffff, $04f888.l
    bra.s   jpf_common
jag_poly_fast_000:
    moveq   #0, d0
    move.w  #$00ff, $04f888.l
jpf_common:
    move.l  d0, d5                  ; vertex base offset ($0 or $100)
    move.b  (a0)+, $7b06.w
    move.b  (a0)+, $7b07.w
    movea.l a0, a1                  ; a1 = start of vertex index stream
jpf_scan:
    lea     $001240.w, a2
    adda.w  d5, a2                  ; pre-add base offset ($0/$100/$200) once!
    moveq   #0, d0                  ; high byte stays 0 across loop!
    ; Vertex 0 may legitimately be $00 (e.g., City floors/ceilings/roofs at $05b0ac)
    move.b  (a0)+, d0
    move.b  (a2, d0.w), d1          ; or_all = oc(v0)
    move.b  d1, d2                  ; and_all = oc(v0)
    ; Pass 1: 5-instruction outcode-only scan (2x faster!)
.jpf_oc_lp:
    move.b  (a0)+, d0
    beq.s   .jpf_oc_end
    move.b  (a2, d0.w), d4
    or.b    d4, d1
    and.b   d4, d2
    bra.s   .jpf_oc_lp
.jpf_oc_end:
    tst.b   d2
    bmi.w   .jpf_ret                ; all z < 0 -> behind camera
    move.b  d2, d4
    andi.b  #$60, d4
    bne.w   .jpf_ret                ; all xi < 0 ($20) OR all yi < 0 ($40)
    btst    #3, d2
    beq.s   .jpf_chk_bot
    btst    #5, d1
    beq.w   .jpf_ret                ; all xi >= 320
.jpf_chk_bot:
    btst    #4, d2
    beq.s   .jpf_chk_clip
    btst    #6, d1
    beq.w   .jpf_ret                ; all yi >= 136
.jpf_chk_clip:
    tst.b   d1
    bmi.w   .jpf_clip               ; any z < 0 -> 68k near-plane clipper
    move.l  a0, d3
    sub.l   a1, d3
    subq.w  #1, d3                  ; d3 = vertex count N
    cmpi.w  #3, d3
    blt.w   .jpf_ret
    cmpi.w  #32, d3
    bgt.w   .jpf_ret

    lea     $000fc0.w, a4
    adda.w  d5, a4                  ; pre-add base offset ($0/$100/$200) once!

    ; Fast pre-Pass-2 backface cull on (v0, v1, v2) for on-screen single-sided polys!
    ; Rejects ~50% of 3D object polygons BEFORE copying any vertices to POLY_LIST!
    moveq   #0, d7                  ; d7 = 0 -> need .jpf_bf, 1 -> already front-facing
    tst.b   d1
    bne.s   .jpf_pre_ok             ; off-screen vertex -> check |x|,|y|<=4095 first
    tst.w   $04f888.l
    bmi.s   .jpf_pre_ok             ; $FFFF = double-sided
    moveq   #0, d0
    move.b  (a1), d0
    move.l  (a4, d0.w), d2          ; v0 = (x0<<16)|y0
    move.b  1(a1), d0
    move.l  (a4, d0.w), d4          ; v1 = (x1<<16)|y1
    move.b  2(a1), d0
    move.l  (a4, d0.w), d6          ; v2 = (x2<<16)|y2
    sub.w   d2, d4                  ; dy1 = y1 - y0
    sub.w   d2, d6                  ; dy2 = y2 - y0
    swap    d2                      ; x0
    swap    d4                      ; x1
    swap    d6                      ; x2
    sub.w   d2, d4                  ; dx1 = x1 - x0
    sub.w   d2, d6                  ; dx2 = x2 - x0
    move.w  d4, d0                  ; dx1
    swap    d4                      ; dy1
    muls.w  d6, d4                  ; dx2 * dy1
    swap    d6                      ; dy2
    muls.w  d0, d6                  ; dx1 * dy2
    sub.l   d4, d6                  ; cross = dx1*dy2 - dy1*dx2
    cmpi.l  #-32, d6
    blt.w   .jpf_ret                ; clearly back-facing -> reject immediately!
    cmpi.l  #32, d6
    ble.s   .jpf_pre_ok             ; near edge-on -> verify total area in .jpf_bf
    moveq   #1, d7                  ; clearly front-facing -> skip .jpf_bf!
.jpf_pre_ok:
    ; Pass 2: single-copy vertices directly into jag_poly_ptr + 4
    movea.l jag_poly_ptr, a3
    cmpa.l  jag_poly_end, a3
    bhs.w   .jpf_ret
    addq.l  #4, a3                  ; reserve (color.w, N.w) header
    movea.l a1, a2                  ; vertex index stream
    move.w  d7, -(sp)               ; save front-facing flag
    move.w  d3, d7
    subq.w  #1, d7
    moveq   #0, d0                  ; high byte stays 0 across loop!
    tst.b   d1
    bne.s   .jpf_cpy_chk            ; off-screen vertex present -> guard |x|,|y| <= 4095
.jpf_cpy_fast:
    move.b  (a2)+, d0
    move.l  (a4, d0.w), (a3)+
    dbra    d7, .jpf_cpy_fast
    bra.s   .jpf_bf_chk
.jpf_cpy_chk:
    move.b  (a2)+, d0
    move.l  (a4, d0.w), d6
    move.l  d6, (a3)+
    addi.w  #$1000, d6
    cmpi.w  #$2000, d6
    bhi.s   .jpf_clip_pop
    swap    d6
    addi.w  #$1000, d6
    cmpi.w  #$2000, d6
    bhi.s   .jpf_clip_pop
    dbra    d7, .jpf_cpy_chk
.jpf_bf_chk:
    tst.w   (sp)+
    bne.s   .jpf_color              ; already proven front-facing!
    bra.s   .jpf_bf
.jpf_clip_pop:
    addq.l  #2, sp
    bra.w   .jpf_clip

.jpf_bf:
    tst.w   $04f888.l
    bmi.s   .jpf_color              ; $FFFF = double-sided (no backface cull)
    ; Backface cull directly on emitted vertices at jag_poly_ptr + 4
    movea.l jag_poly_ptr, a2
    addq.l  #4, a2
    move.w  (a2)+, d0               ; x0
    move.w  (a2)+, d1               ; y0
    moveq   #0, d5                  ; total 2*signed_area
    move.w  d3, d7
    subq.w  #3, d7
.jpf_bf_lp:
    move.w  (a2)+, d2               ; x_{k-1}
    move.w  (a2)+, d4               ; y_{k-1}
    move.w  (a2), d6                ; x_k
    sub.w   d0, d2
    sub.w   d1, d4
    sub.w   d0, d6
    muls.w  d6, d4
    move.w  2(a2), d6               ; y_k
    sub.w   d1, d6
    muls.w  d6, d2
    sub.l   d4, d2
    add.l   d2, d5
    dbra    d7, .jpf_bf_lp
    tst.l   d5
    bmi.w   .jpf_ret                ; total area < 0 -> truly back-facing!

.jpf_color:
    ; Inline color resolve (exact match to $04f992..$04f9cc)
    move.w  $7b06.w, d0
.jpf_c_lp:
    tst.w   d0
    bpl.s   .jpf_c_pal
    tst.b   d0
    bpl.s   .jpf_c_imm
    movea.l $7a0e.w, a2
    andi.w  #$7e, d0
    move.w  (a2, d0.w), d0
    bra.s   .jpf_c_lp
.jpf_c_pal:
    movea.l $7c18.w, a2
    cmpa.l  jag_last_pal_ptr, a2
    bne.s   .jpf_c_miss
    cmp.w   jag_last_rgb, d0
    bne.s   .jpf_c_miss
    move.w  jag_last_idx, d0
    bra.s   .jpf_c_done
.jpf_c_miss:
    move.w  d0, d6
    move.l  a2, jag_last_pal_ptr
    move.w  d6, jag_last_rgb
    lea     $20(a2), a2
    moveq   #$f, d0
.jpf_c_srch:
    tst.w   -(a2)
    bmi.s   .jpf_c_add
    cmp.w   (a2), d6
    beq.s   .jpf_c_hit
    dbra    d0, .jpf_c_srch
    moveq   #0, d0
    bra.s   .jpf_c_hit
.jpf_c_add:
    move.w  d6, (a2)
.jpf_c_hit:
    andi.w  #$0f, d0
    move.w  d0, jag_last_idx
    bra.s   .jpf_c_done
.jpf_c_imm:
    andi.w  #$0f, d0
.jpf_c_done:
    andi.w  #$0f, d0
    movea.l jag_poly_ptr, a2
    move.w  d0, (a2)+               ; color
    move.w  d3, (a2)                ; N
    move.l  a3, jag_poly_ptr        ; commit single-copy polygon!
    rts
.jpf_clip:
    ; Populate $0ac0/$0d40 floats on-demand from $0fc0(slot) for clipped polygon vertices
    movem.l d0-d1/d6-d7/a0/a2, -(sp)
    movea.l a1, a0
    moveq   #0, d0
    move.b  (a0)+, d0               ; vertex 0 may legitimately be $00
    bra.s   .jpf_fc_do
.jpf_fc_lp:
    move.b  (a0)+, d0
    beq.s   .jpf_fc_dn
.jpf_fc_do:
    add.w   d5, d0
    movea.w d0, a2
    tst.b   $1240(a2)
    bmi.s   .jpf_fc_nx
    move.w  $0fc0(a2), d1
    jsr     $04bdc6.l
    move.l  d1, $0ac0(a2)
    move.w  $0fc2(a2), d1
    jsr     $04bdc6.l
    move.l  d1, $0d40(a2)
.jpf_fc_nx:
    moveq   #0, d0
    bra.s   .jpf_fc_lp
.jpf_fc_dn:
    movem.l (sp)+, d0-d1/d6-d7/a0/a2
    movea.l a1, a0
    move.l  d5, d0
    jmp     $04f914.l               ; $7b06.w already set, a0 points to first vertex index!
.jpf_ret:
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
    beq.w   .wti_done
    move.l  d0, -(sp)
    .if ^^defined PROFILE
    move.w  $F00006.l, d0
    andi.w  #$07ff, d0
    move.w  d0, prof_tom_vc0
    .endif
.wti_wait_flag:
    tst.l   P2C_PARAMS+12
    beq.s   .wti_wait_flag
.wti_wait_halt:
    move.l  G_CTRL, d0
    andi.l  #1, d0
    bne.s   .wti_wait_halt
    .if ^^defined PROFILE
    move.w  $F00006.l, d0
    andi.w  #$07ff, d0
    sub.w   prof_tom_vc0, d0
    bpl.s   .pf_t_ok
    addi.w  #625, d0
.pf_t_ok:
    ext.l   d0
    move.l  d0, prof_tom_hl
    .endif
    move.l  a0, -(sp)
    movea.l jag_pending_fb, a0
    bsr     jag_draw_osd
    movea.l (sp)+, a0
    move.l  jag_pending_fb, jag_front_fb
    move.l  jag_pending_pal, jag_front_pal
    clr.w   jag_tom_busy
    move.l  (sp)+, d0
.wti_done:
    rts

; ---------------------------------------------------------------------------
; jag_draw_osd — Draw centered black OSD box + white text at y=5..15 of 3D view
; Input: a0 = 320x200 8bpp chunky FB pointer. Preserves all registers.
; Uses CLUT[64] = black ($40), CLUT[65] = white ($41).
; ---------------------------------------------------------------------------
jag_draw_osd:
    movem.l d0-d7/a0-a4, -(sp)
    lea     jag_osd_buf, a1

    .if ^^defined PROFILE
    ; Fixed-format machine-readable profiler OSD: "C:XXX O:XXX R:XXX X:XXX P:XXX"
    move.b  #'C', (a1)+
    move.b  #':', (a1)+
    move.l  prof_cpu_hl, d0
    bsr.s   .pf_pct3
    move.b  #' ', (a1)+
    move.b  #'O', (a1)+
    move.b  #':', (a1)+
    move.l  prof_osd_o, d0
    bsr.s   .pf_pct3
    move.b  #' ', (a1)+
    move.b  #'R', (a1)+
    move.b  #':', (a1)+
    move.l  prof_osd_r, d0
    bsr.s   .pf_pct3
    move.b  #' ', (a1)+
    move.b  #'X', (a1)+
    move.b  #':', (a1)+
    move.l  prof_osd_x, d0
    bsr.s   .pf_pct3
    move.b  #' ', (a1)+
    move.b  #'P', (a1)+
    move.b  #':', (a1)+
    move.l  prof_osd_p, d0
    bsr.s   .pf_pct3
    bra.w   .osd_str_ok
.pf_pct3:
    ; Convert half-lines -> % of 1 50Hz VBL (20ms): (hl * prof_pct_mul) / prof_pct_div
    tst.l   d0
    bpl.s   .pf_p3_pos
    moveq   #0, d0
.pf_p3_pos:
    cmpi.l  #6000, d0
    bls.s   .pf_p3_mul
    move.l  #6000, d0
.pf_p3_mul:
    mulu.w  prof_pct_mul, d0
    divu.w  prof_pct_div, d0
    andi.l  #$ffff, d0
    cmpi.w  #999, d0
    bls.s   .pf_p3_ok
    move.w  #999, d0
.pf_p3_ok:
    divu.w  #100, d0
    addi.b  #'0', d0
    move.b  d0, (a1)+
    clr.w   d0
    swap    d0
.pf_2d:
    andi.l  #$ffff, d0
    cmpi.w  #99, d0
    bls.s   .pf_2d_ok
    moveq   #99, d0
.pf_2d_ok:
    divu.w  #10, d0
    addi.b  #'0', d0
    move.b  d0, (a1)+
    swap    d0
    addi.b  #'0', d0
    move.b  d0, (a1)+
    rts
    .endif

    ; 1. Save/Load toast ($1C0006 = msg 1..3, $1C0007 = slot '1'..'4')
    move.b  $1C0006, d0
    beq.s   .osd_chk_m1
    cmpi.b  #1, d0
    beq.s   .osd_t1
    cmpi.b  #2, d0
    beq.s   .osd_t2
    ; 3: "SLOT X EMPTY"
    lea     osd_str_slot(pc), a2
    bsr.s   .osd_cp
    move.b  $1C0007, (a1)+
    lea     osd_str_empty(pc), a2
    bsr.s   .osd_cp
    bra.w   .osd_str_ok
.osd_t1:
    lea     osd_str_saved(pc), a2
    bsr.s   .osd_cp
    move.b  $1C0007, (a1)+
    bra.w   .osd_str_ok
.osd_t2:
    lea     osd_str_loaded(pc), a2
    bsr.s   .osd_cp
    move.b  $1C0007, (a1)+
    bra.w   .osd_str_ok

.osd_cp:
    move.b  (a2)+, d1
    beq.s   .osd_cp_done
    move.b  d1, (a1)+
    bra.s   .osd_cp
.osd_cp_done:
    rts

    ; 2. Mode 1 ($1C0000 == 1): Power / Lift / Transporter
.osd_chk_m1:
    cmpi.b  #1, $1C0000
    bne.w   .osd_done
    move.b  $1C0003, d0
    beq.s   .osd_pwr
    cmpi.b  #1, d0
    beq.s   .osd_lift

    ; Transporter: "TRANS: X (1:GO)"
    lea     osd_str_trans(pc), a2
    bsr.s   .osd_cp
    move.b  $1C0002, d0
    addi.b  #'0', d0
    move.b  d0, (a1)+
    lea     osd_str_go(pc), a2
    bsr.s   .osd_cp
    bra.w   .osd_str_ok

.osd_lift:
    ; Lift: "FLOOR: <G|1..10|B> (1:GO)"
    lea     osd_str_floor(pc), a2
    bsr.s   .osd_cp
    moveq   #0, d0
    move.b  $1C0002, d0
    beq.s   .osd_flr_g
    cmpi.b  #11, d0
    beq.s   .osd_flr_b
    cmpi.b  #10, d0
    beq.s   .osd_flr_10
    addi.b  #'0', d0
    move.b  d0, (a1)+
    bra.s   .osd_flr_end
.osd_flr_g:
    move.b  #'G', (a1)+
    bra.s   .osd_flr_end
.osd_flr_b:
    move.b  #'B', (a1)+
    bra.s   .osd_flr_end
.osd_flr_10:
    move.b  #'1', (a1)+
    move.b  #'0', (a1)+
.osd_flr_end:
    lea     osd_str_go(pc), a2
    bsr.s   .osd_cp
    bra.s   .osd_str_ok

.osd_pwr:
    lea     osd_str_pwr(pc), a2
    bsr.w   .osd_cp
    move.b  $1C0001, d0
    ext.w   d0
    bne.s   .osd_pwr_nz
    lea     osd_str_stop(pc), a2
    bsr.w   .osd_cp
    bra.s   .osd_str_ok
.osd_pwr_nz:
    bpl.s   .osd_pwr_pos
    neg.w   d0
    lea     osd_str_rev(pc), a2
    bsr.w   .osd_cp
    bra.s   .osd_pwr_num
.osd_pwr_pos:
    move.b  #'+', (a1)+
.osd_pwr_num:
    cmpi.w  #10, d0
    blo.s   .osd_pwr_1d
    move.b  #'1', (a1)+
    move.b  #'0', (a1)+
    bra.s   .osd_str_ok
.osd_pwr_1d:
    addi.b  #'0', d0
    move.b  d0, (a1)+

.osd_str_ok:
    clr.b   (a1)

    ; Compute length L = a1 - jag_osd_buf
    lea     jag_osd_buf, a2
    move.l  a1, d2
    sub.l   a2, d2                  ; d2 = L
    beq.w   .osd_done
    move.w  d2, d3
    mulu.w  #6, d3
    addq.w  #7, d3                  ; box_w = L * 6 + 7
    move.w  #320, d4
    sub.w   d3, d4
    lsr.w   #1, d4                  ; x0 = (320 - box_w) >> 1

    ; Fill black box (color $40) at (x0, y=5, w=box_w, h=11)
    lea     5*320(a0), a1
    adda.w  d4, a1
    moveq   #10, d7                 ; 11 rows
.osd_box_y:
    movea.l a1, a3
    move.w  d3, d6
    subq.w  #1, d6
.osd_box_x:
    move.b  #$40, (a3)+
    dbra    d6, .osd_box_x
    adda.w  #320, a1
    dbra    d7, .osd_box_y

    ; Draw white text (color $41) at (x0 + 4, y=7)
    lea     7*320+4(a0), a1
    adda.w  d4, a1
.osd_ch_lp:
    moveq   #0, d0
    move.b  (a2)+, d0
    beq.s   .osd_done
    cmpi.b  #$20, d0
    blo.s   .osd_sp
    cmpi.b  #$5d, d0
    bls.s   .osd_ch_ok
.osd_sp:
    moveq   #$20, d0
.osd_ch_ok:
    subi.w  #$20, d0
    mulu.w  #7, d0
    lea     map_font, a3
    adda.w  d0, a3
    movea.l a1, a4
    moveq   #6, d7                  ; 7 rows
.osd_row:
    move.b  (a3)+, d1
    moveq   #4, d6                  ; 5 cols
.osd_col:
    add.b   d1, d1
    bcc.s   .osd_px_nx
    move.b  #$41, (a4)
.osd_px_nx:
    addq.l  #1, a4
    dbra    d6, .osd_col
    adda.w  #320-5, a4
    dbra    d7, .osd_row
    addq.l  #6, a1
    bra.s   .osd_ch_lp

.osd_done:
    movem.l (sp)+, d0-d7/a0-a4
    rts

osd_str_saved:  dc.b    "SAVED SLOT ",0
osd_str_loaded: dc.b    "LOADED SLOT ",0
osd_str_slot:   dc.b    "SLOT ",0
osd_str_empty:  dc.b    " EMPTY",0
osd_str_pwr:    dc.b    "PWR: ",0
osd_str_stop:   dc.b    "STOP",0
osd_str_rev:    dc.b    "REV ",0
osd_str_floor:  dc.b    "FLOOR: ",0
osd_str_trans:  dc.b    "TRANS: ",0
osd_str_go:     dc.b    " (1:GO)",0
    .even

; ---------------------------------------------------------------------------
; jag_present_overlay — called by dam_enh_jag.s (.ovl_poll) with d0.l = ovl_screen
; Runs tom_p2c (full 200 lines, horizon_y=136, no 3D rast) into jag_front_fb.
; ---------------------------------------------------------------------------
jag_present_overlay:
    movem.l d0/a0, -(sp)
    bsr     jag_ensure_tom_rast
    bsr     jag_wait_tom_idle
    lea     P2C_PARAMS, a0
    move.l  d0, (a0)+               ; +$00: src_ptr = ovl_screen
    move.l  jag_front_fb, (a0)+     ; +$04: dst_ptr = visible chunky FB
    move.l  #136, (a0)+             ; +$08: horizon_y = 136 (Bank 0 = ovl_pal)
    clr.l   (a0)+                   ; +$0C: done_flag = 0
    clr.l   (a0)+                   ; +$10: p2c_start_y = 0 (full 200 lines)
    clr.l   (a0)                    ; +$14: poly_list_ptr = 0 (no 3D rast)
    move.l  #G_RAM, G_PC
    move.l  #RISCGO, G_CTRL
.jpo_wait_flag:
    tst.l   P2C_PARAMS+12
    beq.s   .jpo_wait_flag
.jpo_wait_halt:
    move.l  G_CTRL, d0
    andi.l  #1, d0
    bne.s   .jpo_wait_halt
    movem.l (sp)+, d0/a0
    rts

; ---------------------------------------------------------------------------
; jag_blit_tom / jag_ensure_tom_xform / jag_ensure_tom_rast
; Fast 64-bit Blitter swap (~13 us) between tom_rast and tom_xform_fast at $F03170.
; ---------------------------------------------------------------------------
jag_blit_tom:
    movem.l d0-d1, -(sp)
.jbt_w0:
    move.l  B_CMD, d1
    btst    #0, d1
    beq.s   .jbt_w0
    move.l  #G_RAST_ADDR, A1_BASE
    move.l  a0, A2_BASE
    move.l  #(PITCH1|PIXEL32|WID320|XADDPHR), d1
    move.l  d1, A1_FLAGS
    move.l  d1, A2_FLAGS
    clr.l   A1_PIXEL
    clr.l   A2_PIXEL
    clr.l   A1_FPIXEL
    clr.l   A1_STEP
    clr.l   A2_STEP
    ori.l   #$00010000, d0
    move.l  d0, B_COUNT
    move.l  #(SRCEN|LFU_S), B_CMD
.jbt_w1:
    move.l  B_CMD, d1
    btst    #0, d1
    beq.s   .jbt_w1
    movem.l (sp)+, d0-d1
    rts

; jag_try_tom_xform — returns d0 != 0 (Z=0) if Tom GPU is idle & loaded with
; tom_xform_fast, or d0 == 0 (Z=1) if Tom is still busy rasterizing Frame N-1.
jag_try_tom_xform:
    tst.w   jag_tom_mode
    bne.s   .jtt_yes
    tst.w   jag_tom_busy
    beq.s   .jtt_load
    tst.l   P2C_PARAMS+12
    beq.s   .jtt_no
    move.l  G_CTRL, d0
    andi.l  #1, d0
    bne.s   .jtt_no
    ; Tom finished tom_p2c+tom_rast! Leave FB publish + profiler OSD for jag_screen_flip.
.jtt_load:
    movem.l d0/a0, -(sp)
    lea     DRAM_TOM_XF, a0
    move.l  #((tom_xform_end-tom_xform_data+7)&$FFF8)/4, d0
    bsr     jag_blit_tom
    move.w  #1, jag_tom_mode
    movem.l (sp)+, d0/a0
.jtt_yes:
    moveq   #1, d0
    rts
.jtt_no:
    moveq   #0, d0
    rts

jag_ensure_tom_xform:
    tst.w   jag_tom_mode
    bne.s   .jetx_ok
    movem.l d0/a0, -(sp)
    bsr     jag_wait_tom_idle
    lea     DRAM_TOM_XF, a0
    move.l  #((tom_xform_end-tom_xform_data+7)&$FFF8)/4, d0
    bsr     jag_blit_tom
    move.w  #1, jag_tom_mode
    movem.l (sp)+, d0/a0
.jetx_ok:
    rts

jag_ensure_tom_rast:
    tst.w   jag_tom_mode
    beq.s   .jetr_ok
    movem.l d0/a0, -(sp)
.jetr_wh:
    move.l  G_CTRL, d0
    andi.l  #1, d0
    bne.s   .jetr_wh
    lea     DRAM_TOM_RAST, a0
    move.l  #((tom_rast_end-tom_rast_data+7)&$FFF8)/4, d0
    bsr     jag_blit_tom
    clr.w   jag_tom_mode
    movem.l (sp)+, d0/a0
.jetr_ok:
    rts

; ---------------------------------------------------------------------------
; jag_xform_run — shared helper to run 3D xform on Tom GPU (Modes 0,1,2,3,6,8)
; or Jerry DSP (Mode 4 sort).
; Inputs: d0=mode, d1=src_ptr(a4/a0), a1=cam_x, a2=cam_y, a3=cam_z
; Output: d0 = done_flag (final a4 for mode 0/2/3/8, or 1)
; ---------------------------------------------------------------------------
jag_xform_run:
    movem.l d1-d3/a0-a1, -(sp)
    ; Hybrid Tom+Jerry work-stealing: Mode 4 always stays on Jerry (SORT_BUF);
    ; all other modes steal Tom GPU (64-bit bus, 0 audio IRQs) as soon as tom_rast finishes!
    cmpi.w  #4, d0
    beq.s   .xf_use_jerry
    move.l  d0, -(sp)
    bsr.w   jag_try_tom_xform
    tst.l   d0
    beq.s   .xf_j_pop
    move.l  (sp)+, d0
    ; Copy optional extra params (+32..+48) from XFORM_PARAMS -> TOM_XF_PARAMS
    move.l  XFORM_PARAMS+32, TOM_XF_PARAMS+32
    move.l  XFORM_PARAMS+36, TOM_XF_PARAMS+36
    move.l  XFORM_PARAMS+40, TOM_XF_PARAMS+40
    move.l  XFORM_PARAMS+44, TOM_XF_PARAMS+44
    move.l  XFORM_PARAMS+48, TOM_XF_PARAMS+48
    lea     TOM_XF_PARAMS, a0
    bra.s   .xf_fill
.xf_j_pop:
    move.l  (sp)+, d0
.xf_use_jerry:
    lea     XFORM_PARAMS, a0
.xf_fill:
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
    move.l  $042c18.l, d3           ; cos
    neg.w   d3                      ; -cos
    move.l  $042c1c.l, d2           ; sin
    cmp.l   (a1), d3
    bne.s   .xf_yaw_upd
    cmp.l   12(a1), d2
    beq.s   .xf_fov                 ; jag_yaw_mat already up-to-date!
.xf_yaw_upd:
    move.l  d2, d0
    neg.w   d0                      ; -sin
    move.l  d3, (a1)+               ; m00 = -c
    move.l  #$FF001000, (a1)+       ; m01 = 0
    move.l  d0, (a1)+               ; m02 = -s
    move.l  d2, (a1)+               ; m10 = s
    move.l  #$FF001000, (a1)+       ; m11 = 0
    move.l  d3, (a1)+               ; m12 = -c
    move.l  #$FF001000, (a1)+       ; m20 = 0
    move.l  #$0000F000, (a1)+       ; m21 = -1.0 (matches $056e4e neg.w d4)
    move.l  #$FF001000, (a1)+       ; m22 = 0
.xf_fov:
    move.l  $7964.w, (a0)+          ; +$18: fov_scale
    .if ^^defined PROFILE
    bsr     prof_read_ts
    move.l  d0, prof_x_ts0
    .endif
    clr.l   (a0)                    ; +$1C: done_flag = 0
    cmpa.l  #TOM_XF_PARAMS+28, a0
    beq.s   .xf_go_tom
    clr.l   DSP_WAKE_FLAG           ; wake Jerry DSP via internal SRAM (0 DRAM polls!)
.xf_wait_flag:
    tst.l   (a0)
    beq.s   .xf_wait_flag
    bra.s   .xf_wait_dn
.xf_go_tom:
    move.l  #G_RAST_ADDR, G_PC      ; launch Tom GPU (halts on completion, 0 DRAM polls!)
    move.l  #RISCGO, G_CTRL
.xf_wait_tom:
    move.l  G_CTRL, d0
    andi.l  #1, d0
    bne.s   .xf_wait_tom
.xf_wait_dn:
    .if ^^defined PROFILE
    bsr     prof_read_ts
    sub.l   prof_x_ts0, d0
    add.l   d0, prof_x_hl
    .endif

    move.l  (a0), d0
    movem.l (sp)+, d1-d3/a0-a1
    rts

; ---------------------------------------------------------------------------
; jag_run_mode9 / jag_obj_polys ($05391a) / jag_world_polys ($05663a)
; Offloads consecutive polygon stream emission onto Tom GPU (or Jerry DSP).
; ---------------------------------------------------------------------------
jag_run_mode9:
    movem.l d1/a1, -(sp)
    move.l  d0, d1                  ; save flags (0=1side, 1=2side)
    bsr     jag_try_tom_xform
    tst.l   d0
    beq.s   .jrm9_jerry
    lea     TOM_XF_PARAMS, a1
    bra.s   .jrm9_fill
.jrm9_jerry:
    lea     XFORM_PARAMS, a1
.jrm9_fill:
    move.l  #9, (a1)+               ; +$00: mode = 9
    move.l  a0, (a1)+               ; +$04: stream ptr a0
    move.l  jag_poly_ptr, (a1)+     ; +$08: poly_ptr
    move.l  jag_poly_end, (a1)+     ; +$0C: poly_end
    move.l  $7c18.w, (a1)+          ; +$10: pal_ptr
    move.l  $7a0e.w, (a1)+          ; +$14: col_tab
    move.l  d1, (a1)+               ; +$18: flags (0=1side, 1=2side)
    .if ^^defined PROFILE
    bsr     prof_read_ts
    move.l  d0, prof_x_ts0
    .endif
    clr.l   (a1)                    ; +$1C: done_flag = 0
    cmpa.l  #TOM_XF_PARAMS+28, a1
    beq.s   .jrm9_go_tom
    clr.l   DSP_WAKE_FLAG
.jrm9_wj:
    tst.l   (a1)
    beq.s   .jrm9_wj
    bra.s   .jrm9_dn
.jrm9_go_tom:
    move.l  #G_RAST_ADDR, G_PC
    move.l  #RISCGO, G_CTRL
.jrm9_wt:
    move.l  G_CTRL, d0
    andi.l  #1, d0
    bne.s   .jrm9_wt
.jrm9_dn:
    .if ^^defined PROFILE
    bsr     prof_read_ts
    sub.l   prof_x_ts0, d0
    add.l   d0, prof_x_hl
    .endif
    move.l  -20(a1), jag_poly_ptr   ; updated poly_ptr from PARAMS+8
    move.l  (a1), d0                ; final a0 (bit 31 set if needs 68k clip)
    movem.l (sp)+, d1/a1
    rts

jag_obj_polys:
    ; Pre-check header before launching RISC (eliminates 0-polygon handshakes!)
    move.b  (a0), d0
    asl.w   #8, d0
    move.b  1(a0), d0
    beq.s   .jop_ret
    btst    #14, d0
    bne.s   .jop_tag_d0
    moveq   #0, d0                  ; single-sided ($00ff)
    bsr.w   jag_run_mode9
    tst.l   d0
    bpl.s   .jop_tag
    andi.l  #$00ffffff, d0
    movea.l d0, a0
    bsr     jag_poly_fast_000       ; 1 near-plane clipped poly on 68k
    bra.s   jag_obj_polys
.jop_tag:
    movea.l d0, a0
    move.b  (a0), d0
    asl.w   #8, d0
    move.b  1(a0), d0
    tst.w   d0
    beq.s   .jop_ret
.jop_tag_d0:
    bclr    #14, d0
    beq.s   .jop_poly_fb
    addq.l  #2, a0
    bclr    #13, d0
    beq.s   .jop_line
    bclr    #12, d0
    bne.s   .jop_end
    jsr     $053f96.l               ; 3D sign
    bra.s   jag_obj_polys
.jop_line:
    jsr     $057676.l               ; 3D line
    bra.s   jag_obj_polys
.jop_poly_fb:
    bsr     jag_poly_fast_000
    bra.s   jag_obj_polys
.jop_end:
    tst.w   d0
    bmi.s   .jop_ret
    move.w  $7b40.w, $7882.w
.jop_ret:
    rts

jag_world_polys:
    move.b  (a0), d0
    asl.w   #8, d0
    move.b  1(a0), d0
    beq.s   .jwp_ret
    btst    #14, d0
    bne.s   .jwp_tag_d0
    moveq   #1, d0                  ; double-sided ($ffff)
    bsr.w   jag_run_mode9
    tst.l   d0
    bpl.s   .jwp_tag
    andi.l  #$00ffffff, d0
    movea.l d0, a0
    bsr     jag_poly_fast           ; 1 near-plane clipped poly on 68k
    bra.s   jag_world_polys
.jwp_tag:
    movea.l d0, a0
    move.b  (a0), d0
    asl.w   #8, d0
    move.b  1(a0), d0
    tst.w   d0
    beq.s   .jwp_ret
.jwp_tag_d0:
    bclr    #14, d0
    beq.s   .jwp_poly_fb
    addq.l  #2, a0
    bclr    #13, d0
    beq.s   .jwp_line
    jsr     $053f76.l
    bra.s   jag_world_polys
.jwp_line:
    jsr     $057676.l
    bra.s   jag_world_polys
.jwp_poly_fb:
    bsr     jag_poly_fast
    bra.s   jag_world_polys
.jwp_ret:
    rts

jag_road_polys:
    lea     $c4c0.l, a0
.jrp_lp:
    ; Pre-check table entry before launching RISC (eliminates 0-polygon handshakes!)
    move.l  (a0), d0
    ble.s   .jrp_tag_a0             ; 0 terminator or < 0 nested obj
    movea.l d0, a1
    btst    #6, (a1)
    bne.s   .jrp_tag_a0             ; line or sign
    moveq   #2, d0                  ; Roads pointer-table mode (base=$100, single-sided)
    bsr.w   jag_run_mode9
    tst.l   d0
    bpl.s   .jrp_tag
    andi.l  #$00ffffff, d0
    movea.l d0, a1
    movea.l (a1)+, a0
    move.l  a1, -(sp)
    bsr     jag_poly_fast_100       ; 1 near-plane clipped road poly on 68k
    movea.l (sp)+, a0
    bra.s   .jrp_lp
.jrp_tag:
    movea.l d0, a0
.jrp_tag_a0:
    movea.l a0, a1
    move.l  (a1)+, d0
    bmi.s   .jrp_obj
    beq.s   .jrp_ret
    move.l  a1, -(sp)
    movea.l d0, a0
    move.b  (a0), d0
    bclr    #6, d0
    beq.s   .jrp_pfb
    addq.l  #1, a0
    asl.w   #8, d0
    move.b  (a0)+, d0
    bclr    #13, d0
    beq.s   .jrp_line
    jsr     $053ee8.l               ; 3D sign
    movea.l (sp)+, a0
    bra.s   .jrp_lp
.jrp_line:
    jsr     $057668.l               ; 3D line
    movea.l (sp)+, a0
    bra.s   .jrp_lp
.jrp_pfb:
    bsr     jag_poly_fast_100
    movea.l (sp)+, a0
    bra.s   .jrp_lp
.jrp_obj:
    jsr     $0531c2.l               ; nested object (expects d0, preserves a1)
    movea.l a1, a0
    bra.s   .jrp_lp
.jrp_ret:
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
; jag_xform_obj3d — hooked at $0536e0 (mode 2: 3D (x.w, y.w, z.w) objects/buildings)
; Offloads unrotated ($5342a == 0), door buildings ($5342a < 0), and yaw-rotated
; objects ($5342a bit 6, e.g. cars/VIP limo/parked ships) onto Jerry DSP.
; Full 3-axis pitch/roll/yaw objects fall back to 68000.
; ---------------------------------------------------------------------------
jag_xform_obj3d:
    move.b  $05342a.l, d0
    beq.w   .jxo_m0
    bmi.s   .jxo_door
    add.b   d0, d0
    bpl.w   .jxo_fallback
    ; Bit 6: yaw-only rotated object (cars, ships)
    moveq   #0, d0
    move.b  $053420.l, d0
    beq.w   .jxo_m0
    add.w   d0, d0
    lea     $00925a.l, a0
    adda.w  d0, a0
    move.w  (a0), d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+32
    move.w  $80(a0), d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+36
    clr.l   XFORM_PARAMS+40
    clr.l   XFORM_PARAMS+44
    move.l  #1, XFORM_PARAMS+48
    bra.w   .jxo_go
.jxo_door:
    ; Bit 7: building with hinged door (y.w >= 0 unrotated, y.w < 0 door)
    moveq   #0, d0
    move.b  $053420.l, d0
    beq.w   .jxo_dclosed
    add.w   d0, d0
    lea     $00925a.l, a0
    adda.w  d0, a0
    move.w  (a0), d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+32
    move.w  $80(a0), d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+36
    move.b  $053422.l, d0
    bmi.s   .jxo_dyz
    beq.s   .jxo_dxz
    ; rot_mode = 2 (XY): A=x ($53424), B=y ($53426)
    move.w  $053424.l, d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+40
    move.w  $053426.l, d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+44
    move.l  #2, XFORM_PARAMS+48
    bra.s   .jxo_go
.jxo_dxz:
    ; rot_mode = 3 (XZ): A=z ($53428), B=x ($53424)
    move.w  $053428.l, d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+40
    move.w  $053424.l, d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+44
    move.l  #3, XFORM_PARAMS+48
    bra.s   .jxo_go
.jxo_dyz:
    ; rot_mode = 4 (YZ): A=y ($53426), B=z ($53428)
    move.w  $053426.l, d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+40
    move.w  $053428.l, d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+44
    move.l  #4, XFORM_PARAMS+48
    bra.s   .jxo_go
.jxo_dclosed:
    move.l  #5, XFORM_PARAMS+48
    bra.s   .jxo_go
.jxo_m0:
    clr.l   XFORM_PARAMS+48
.jxo_go:
    tst.b   jag_obj_far_z
    beq.s   .jxo_go2
    ori.l   #$80, XFORM_PARAMS+48   ; far object (z > 1024): skip 5 unused float stores!
.jxo_go2:
    moveq   #2, d0
    move.l  a4, d1
    bsr     jag_xform_run
    movea.l d0, a4
    movea.l #$064000, a5
    movea.l #$060000, a6
    jmp     $0538f4.l
.jxo_fallback:
    movea.l #$000004, a0
    jmp     $0536e6.l

; ---------------------------------------------------------------------------
; jag_xform_roads — hooked at $053d28 (mode 3: road/city grid vertices)
; Handles static & closed-door vertices on Jerry DSP; aborts to 68000 only if
; an active hinged vertex (y.w < 0) has a non-zero door angle ($7888.b != 0).
; ---------------------------------------------------------------------------
jag_xform_roads:
    movea.l $053a88.l, a4
    move.w  $0539ce.l, d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+32
    move.w  $0539d0.l, d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+36
    move.w  $0539d2.l, d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+40
    moveq   #0, d0
    move.b  $7888.w, d0
    move.l  d0, XFORM_PARAMS+48
    moveq   #3, d0
    move.l  a4, d1
    bsr     jag_xform_run
    tst.l   d0
    bmi.s   .jxr_fallback
    movea.l #$064000, a5
    movea.l #$060000, a6
    jmp     $053e78.l
.jxr_fallback:
    movea.l #$000100, a0
    jmp     $053d2e.l

; ---------------------------------------------------------------------------
; jag_sort_objs — hooked at $053238 (mode 4: outdoor object distance + sort)
; Offloads $053238..$0533bc onto Jerry DSP (sorts in DSP SRAM $F1C000, writes
; 6-byte (dist.l, id.w) entries to $8f5a + 0.l terminator).
; ---------------------------------------------------------------------------
jag_sort_objs:
    ; Precompute Q14 yaw cos/sin once per frame for jag_obj_cull
    movem.l d0-d1, -(sp)
    move.l  $042c18.l, d0
    bsr.w   jag_f2q14
    move.w  d0, jag_cos_q14
    move.l  $042c1c.l, d0
    bsr.w   jag_f2q14
    move.w  d0, jag_sin_q14
    movem.l (sp)+, d0-d1
    .if ^^defined PROFILE
    move.w  $F00006.l, d1
    andi.w  #$07ff, d1
    move.w  d1, prof_sort_vc0
    .endif
    movea.l $7a92.w, a1             ; cam_x
    movea.l $7a30.w, a2             ; cam_y
    movea.l $7a9a.w, a3             ; cam_z
    andi.l  #$ffff, d0
    move.l  d0, XFORM_PARAMS+32     ; count_m1 ($7b50.w)
    moveq   #0, d1
    move.b  $7b5d.w, d1
    swap    d1
    tst.w   $7aaa.w
    beq.s   .jso_aaa0
    ori.w   #1, d1
.jso_aaa0:
    move.l  d1, XFORM_PARAMS+36     ; ($7b5d.b << 16) | ($7aaa != 0)
    move.w  $7a3a.w, d1
    ext.l   d1
    move.l  d1, XFORM_PARAMS+40     ; $7a3a.w
    move.l  (sp), XFORM_PARAMS+44   ; dst_ptr ($8f5a or nested $531be.l from $0531c2)
    moveq   #4, d0
    move.l  a0, d1
    bsr     jag_xform_run
    move.l  d0, $0531be.l           ; end pointer
    .if ^^defined PROFILE
    move.w  $F00006.l, d0
    andi.w  #$07ff, d0
    sub.w   prof_sort_vc0, d0
    bpl.s   .pf_s_ok
    addi.w  #625, d0
.pf_s_ok:
    ext.l   d0
    move.l  d0, prof_sort_hl
    .endif
    movea.l (sp)+, a2               ; pop $8f5a (matches $05338e)
    movea.l #$064000, a5
    movea.l #$060000, a6
    jmp     $0533c0.l

; ---------------------------------------------------------------------------
; jag_xform_city — hooked at $05a7c0 (City building vertex loop -> Jerry DSP Mode 5)
; Inputs: a0 = ($7b2c.w + 1)*4, a2.w = $79a8.w, a3.w = $79b0.w
; Exits to $05a7d6.l with a4 = $00804c.
; ---------------------------------------------------------------------------
jag_xform_city:
    movem.l d0-d3/a1, -(sp)
    bsr     jag_try_tom_xform
    tst.l   d0
    beq.s   .jxc_jerry
    lea     TOM_XF_PARAMS, a1
    bra.s   .jxc_fill
.jxc_jerry:
    lea     XFORM_PARAMS, a1
.jxc_fill:
    move.l  #5, (a1)+               ; +$00: mode = 5 (City vertices)
    move.l  a0, (a1)+               ; +$04: max_slot (($7b2c + 1) * 4)
    move.w  a2, d0
    ext.l   d0
    move.l  d0, (a1)+               ; +$08: cam_x ($79a8.w)
    move.w  a3, d0
    ext.l   d0
    move.l  d0, (a1)+               ; +$0C: cam_z ($79b0.w)
    move.l  $042c18.l, (a1)+        ; +$10: cos_f
    move.l  $042c1c.l, (a1)+        ; +$14: sin_f
    move.l  $7964.w, (a1)+          ; +$18: fov_scale
    move.l  a1, d2                  ; save &done_flag
    addq.l  #4, a1                  ; skip +$1C (done_flag)
    ; +$20..+$2C: h0..h3 (signed 32-bit ints matching $05a756..$05a770)
    move.w  $79ac.w, d0
    move.w  d0, d1
    sub.w   $7b26.w, d1
    ext.l   d1
    move.l  d1, (a1)+               ; +$20: h0 = $79ac - $7b26 ($7b16)
    move.w  d0, d1
    ext.l   d1
    move.l  d1, (a1)+               ; +$24: h1 = $79ac ($7b22)
    move.w  d0, d1
    sub.w   $7b28.w, d1
    ext.l   d1
    move.l  d1, (a1)+               ; +$28: h2 = $79ac - $7b28 ($7b1a)
    move.w  d0, d1
    sub.w   $7b2a.w, d1
    ext.l   d1
    move.l  d1, (a1)+               ; +$2C: h3 = $79ac - $7b2a ($7b1e)
    .if ^^defined PROFILE
    bsr     prof_read_ts
    move.l  d0, prof_x_ts0
    .endif
    movea.l d2, a1                  ; a1 = &done_flag
    clr.l   (a1)
    cmpa.l  #TOM_XF_PARAMS+28, a1
    beq.s   .jxc_go_tom
    clr.l   DSP_WAKE_FLAG           ; wake Jerry DSP via internal SRAM (0 DRAM polls!)
.jxc_wait:
    tst.l   (a1)
    beq.s   .jxc_wait
    bra.s   .jxc_done
.jxc_go_tom:
    move.l  #G_RAST_ADDR, G_PC      ; launch Tom GPU (halts on completion)
    move.l  #RISCGO, G_CTRL
.jxc_wait_tom:
    move.l  G_CTRL, d0
    andi.l  #1, d0
    bne.s   .jxc_wait_tom
.jxc_done:
    .if ^^defined PROFILE
    bsr     prof_read_ts
    sub.l   prof_x_ts0, d0
    add.l   d0, prof_x_hl
    .endif
    movem.l (sp)+, d0-d3/a1
    lea     $00804c.l, a4
    jmp     $05a7d6.l

; ---------------------------------------------------------------------------
; jag_vwall_entry — hooked at $05b0f2 (City vertical wall fast-reject & direct emit)
; Rejects both z<0, both xi<0, and both xi>=320 immediately; for z>=0 walls skips
; all 5 DRAM writes to $5b0b4..$5b0c0 and emits directly to jag_poly_ptr!
; Inputs: a0 = wall entry, d3.w = color | (height_sel << 12)
; ---------------------------------------------------------------------------
jag_vwall_entry:
    movea.l $2240(a0), a1
    movea.l $2640(a0), a2
    move.b  $5a40(a1), d1
    move.b  $5a40(a2), d2
    move.b  d1, d0
    and.b   d2, d0
    bmi.w   .jve_ret                ; both z < 0 -> behind camera
    move.b  d1, d4
    or.b    d2, d4
    bmi.w   .jve_near_clip          ; one z < 0 -> original 68k near-plane clipper
    ; Both z >= 0! Reject if both xi < 0 (bit 5) or both xi >= 320 (bit 3 set, bit 5 clear)
    btst    #5, d0
    bne.w   .jve_ret                ; both xi < 0
    btst    #3, d0
    beq.s   .jve_vis
    btst    #5, d4
    beq.w   .jve_ret                ; both xi >= 320
.jve_vis:
    tst.b   d4
    beq.w   .jve_rng_ok             ; both endpoints strictly on-screen!
    move.w  $3e40(a1), d0
    addi.w  #$1000, d0
    cmpi.w  #$2000, d0
    bhi.w   .jve_near_clip
    move.w  $3e40(a2), d0
    addi.w  #$1000, d0
    cmpi.w  #$2000, d0
    bhi.w   .jve_near_clip
    move.w  $4240(a1), d0
    addi.w  #$1000, d0
    cmpi.w  #$2000, d0
    bhi.w   .jve_near_clip
    move.w  $4240(a2), d0
    addi.w  #$1000, d0
    cmpi.w  #$2000, d0
    bhi.w   .jve_near_clip
    btst    #12, d3
    beq.s   .jve_rng_h0
    move.w  $4242(a1), d0
    addi.w  #$1000, d0
    cmpi.w  #$2000, d0
    bhi.w   .jve_near_clip
    move.w  $4242(a2), d0
    addi.w  #$1000, d0
    cmpi.w  #$2000, d0
    bhi.w   .jve_near_clip
    bra.s   .jve_rng_ok
.jve_rng_h0:
    move.w  $3e42(a1), d0
    addi.w  #$1000, d0
    cmpi.w  #$2000, d0
    bhi.w   .jve_near_clip
    move.w  $3e42(a2), d0
    addi.w  #$1000, d0
    cmpi.w  #$2000, d0
    bhi.w   .jve_near_clip
.jve_rng_ok:
    movea.l jag_poly_ptr, a0
    cmpa.l  jag_poly_end, a0
    bhs.w   .jve_ret
    bclr    #12, d3
    beq.s   .jve_h0
    move.w  $4242(a1), d2           ; top_y1 (tall)
    move.w  $4242(a2), d4           ; top_y2 (tall)
    bra.s   .jve_col
.jve_h0:
    move.w  $3e42(a1), d2           ; top_y1 (short)
    move.w  $3e42(a2), d4           ; top_y2 (short)
.jve_col:
    move.w  d3, d0
.jve_c_lp:
    tst.w   d0
    bpl.s   .jve_c_pal
    tst.b   d0
    bpl.s   .jve_c_imm
    movea.l $7a0e.w, a3
    andi.w  #$7e, d0
    move.w  (a3, d0.w), d0
    bra.s   .jve_c_lp
.jve_c_pal:
    movea.l $7c18.w, a3
    cmpa.l  jag_last_pal_ptr, a3
    bne.s   .jve_c_miss
    cmp.w   jag_last_rgb, d0
    bne.s   .jve_c_miss
    move.w  jag_last_idx, d0
    bra.s   .jve_emit
.jve_c_miss:
    move.w  d0, d7
    move.l  a3, jag_last_pal_ptr
    move.w  d7, jag_last_rgb
    lea     $20(a3), a3
    moveq   #$f, d0
.jve_c_srch:
    tst.w   -(a3)
    bmi.s   .jve_c_add
    cmp.w   (a3), d7
    beq.s   .jve_c_hit
    dbra    d0, .jve_c_srch
    moveq   #0, d0
    bra.s   .jve_c_hit
.jve_c_add:
    move.w  d7, (a3)
.jve_c_hit:
    andi.w  #$0f, d0
    move.w  d0, jag_last_idx
    bra.s   .jve_emit
.jve_c_imm:
    andi.w  #$0f, d0
.jve_emit:
    move.w  d0, (a0)+               ; color
    move.w  #4, (a0)+               ; N = 4
    move.w  $3e40(a1), d1           ; x1
    move.w  $3e40(a2), d3           ; x2
    move.w  d1, (a0)+               ; v0: (x1, top_y1)
    move.w  d2, (a0)+
    move.w  d3, (a0)+               ; v1: (x2, top_y2)
    move.w  d4, (a0)+
    move.w  d3, (a0)+               ; v2: (x2, bot_y2)
    move.w  $4240(a2), (a0)+
    move.w  d1, (a0)+               ; v3: (x1, bot_y1)
    move.w  $4240(a1), (a0)+
    move.l  a0, jag_poly_ptr
.jve_ret:
    rts
.jve_near_clip:
    movem.l d0-d7/a0-a6, -(sp)
    tst.b   $5a40(a1)
    bmi.s   .jnc_chk_a2
    move.l  a2, -(sp)
    movea.l a1, a2
    bsr.s   .jnc_fill
    movea.l (sp)+, a2
.jnc_chk_a2:
    tst.b   $5a40(a2)
    bmi.s   .jnc_done
    bsr.s   .jnc_fill
.jnc_done:
    movem.l (sp)+, d0-d7/a0-a6
    jmp     $05b0fa.l               ; original 68k near-plane wall clipper
.jnc_fill:
    move.w  $3e40(a2), d1
    jsr     $04bdc6.l
    move.l  d1, $4640(a2)
    move.w  $3e42(a2), d1
    jsr     $04bdc6.l
    move.l  d1, $4a40(a2)
    move.w  $4240(a2), d1
    jsr     $04bdc6.l
    move.l  d1, $4e40(a2)
    move.w  $4242(a2), d1
    jsr     $04bdc6.l
    move.l  d1, $5240(a2)
    rts

; ---------------------------------------------------------------------------
; jag_vwall_xclip — hooked at $05b1b0 (skip 68k 2D X-clip for z>=0 City walls)
; Inputs: d1.b = a1 outcode, d2.b = a2 outcode (!=0), a1/a2 = vert ptrs, a4 = color
; ---------------------------------------------------------------------------
jag_vwall_xclip:
    tst.b   d2
    bpl.s   .jvx_posz               ; d2 > 0 -> both z >= 0 (2D X-clip only!)
    tst.b   d1
    jmp     $05b1b6.l               ; near-plane z < 0 -> original 68k clipper
.jvx_posz:
    move.w  $3e40(a1), d0           ; x1
    move.w  $3e40(a2), d3           ; x2
    tst.w   d0
    bpl.s   .jvx_chk_r
    tst.w   d3
    bmi.s   .jvx_cull               ; both x < 0 -> off-screen left
    bra.s   .jvx_rng
.jvx_chk_r:
    cmpi.w  #320, d0
    blt.s   .jvx_rng
    cmpi.w  #320, d3
    bge.s   .jvx_cull               ; both x >= 320 -> off-screen right
.jvx_rng:
    ; Guard 16-bit edge math in tom_rast: |x1|,|x2|,|y1..y4| <= 4095
    addi.w  #$1000, d0
    cmpi.w  #$2000, d0
    bhi.s   .jvx_slow
    addi.w  #$1000, d3
    cmpi.w  #$2000, d3
    bhi.s   .jvx_slow
    move.w  $05b0b4.l, d0
    addi.w  #$1000, d0
    cmpi.w  #$2000, d0
    bhi.s   .jvx_slow
    move.w  $05b0b6.l, d0
    addi.w  #$1000, d0
    cmpi.w  #$2000, d0
    bhi.s   .jvx_slow
    move.w  $4240(a1), d0
    addi.w  #$1000, d0
    cmpi.w  #$2000, d0
    bhi.s   .jvx_slow
    move.w  $4240(a2), d0
    addi.w  #$1000, d0
    cmpi.w  #$2000, d0
    bhi.s   .jvx_slow
    jmp     $05b192.l               ; emit directly to $057582 -> jag_emit_vwall (Tom clips 2D!)
.jvx_slow:
    jmp     $05bbd4.l
.jvx_cull:
    rts

; ---------------------------------------------------------------------------
; jag_vwall_fast — hooked at $05b192 (direct City vertical wall emit + color cache)
; Inputs: a1/a2 = vertex ptrs, a4.w = color, $5b0b4/$5b0b6 = top Y1/Y2
; ---------------------------------------------------------------------------
jag_vwall_fast:
    movea.l jag_poly_ptr, a0
    cmpa.l  jag_poly_end, a0
    bhs.w   .jvf_ret
    move.w  a4, d0
.jvf_c_lp:
    tst.w   d0
    bpl.s   .jvf_c_pal
    tst.b   d0
    bpl.s   .jvf_c_imm
    movea.l $7a0e.w, a3
    andi.w  #$7e, d0
    move.w  (a3, d0.w), d0
    bra.s   .jvf_c_lp
.jvf_c_pal:
    movea.l $7c18.w, a3
    cmpa.l  jag_last_pal_ptr, a3
    bne.s   .jvf_c_miss
    cmp.w   jag_last_rgb, d0
    bne.s   .jvf_c_miss
    move.w  jag_last_idx, d0
    bra.s   .jvf_emit
.jvf_c_miss:
    move.w  d0, d7
    move.l  a3, jag_last_pal_ptr
    move.w  d7, jag_last_rgb
    lea     $20(a3), a3
    moveq   #$f, d0
.jvf_c_srch:
    tst.w   -(a3)
    bmi.s   .jvf_c_add
    cmp.w   (a3), d7
    beq.s   .jvf_c_hit
    dbra    d0, .jvf_c_srch
    moveq   #0, d0
    bra.s   .jvf_c_hit
.jvf_c_add:
    move.w  d7, (a3)
.jvf_c_hit:
    andi.w  #$0f, d0
    move.w  d0, jag_last_idx
    bra.s   .jvf_emit
.jvf_c_imm:
    andi.w  #$0f, d0
.jvf_emit:
    move.w  d0, (a0)+               ; color
    move.w  #4, (a0)+               ; N = 4
    move.w  $3e40(a1), d1           ; x1
    move.w  $3e40(a2), d3           ; x2
    move.w  d1, (a0)+               ; v0: (x1, top_y1)
    move.w  $05b0b4.l, (a0)+
    move.w  d3, (a0)+               ; v1: (x2, top_y2)
    move.w  $05b0b6.l, (a0)+
    move.w  d3, (a0)+               ; v2: (x2, bot_y2)
    move.w  $4240(a2), (a0)+
    move.w  d1, (a0)+               ; v3: (x1, bot_y1)
    move.w  $4240(a1), (a0)+
    move.l  a0, jag_poly_ptr
.jvf_ret:
    rts

; ---------------------------------------------------------------------------
; jag_xform_terrain — hooked at $054a8a (Terrain/Island grid -> Jerry DSP Mode 6)
; Inputs: a1 = $7a2c.l, a2 = $79ba.l (float), a3 = $7a34.l. Exits to $054ad2.l.
; ---------------------------------------------------------------------------
jag_xform_terrain:
    move.l  $7b54.w, d1
    cmpi.l  #$00000100, d1
    bhs.s   .jxt_done
    moveq   #6, d0
    bsr     jag_xform_run
.jxt_done:
    movea.l #$00064000, a5
    movea.l #$00060000, a6
    jmp     $054ad2.l

; ---------------------------------------------------------------------------
; jag_xform_planets — hooked at $0530e8 (Sky/Planets/Moons -> Jerry DSP Mode 7)
; Inputs: a1 = $799a.l, a2 = $799e.l, a3 = $79a2.l, a4 = $7918.l. Exits to $05313a.l.
; ---------------------------------------------------------------------------
jag_xform_planets:
    movem.l d0/a0, -(sp)
    lea     XFORM_PARAMS, a0
    move.l  #7, (a0)+               ; +$00: mode = 7 (planets/moons)
    move.l  a4, (a0)+               ; +$04: src_ptr ($7918.l)
    move.l  a1, (a0)+               ; +$08: cam_x
    move.l  a2, (a0)+               ; +$0C: cam_y (int32)
    move.l  a3, (a0)+               ; +$10: cam_z
    move.l  #$00042c44, (a0)+       ; +$14: mat_ptr ($42c44 always)
    move.l  $7964.w, (a0)+          ; +$18: fov_scale
    .if ^^defined PROFILE
    bsr     prof_read_ts
    move.l  d0, prof_x_ts0
    .endif
    clr.l   (a0)
    clr.l   DSP_WAKE_FLAG           ; wake Jerry DSP via internal SRAM (0 DRAM polls!)
.jxp_wait:
    tst.l   XFORM_PARAMS+28
    beq.s   .jxp_wait
    .if ^^defined PROFILE
    bsr     prof_read_ts
    sub.l   prof_x_ts0, d0
    add.l   d0, prof_x_hl
    .endif
    movem.l (sp)+, d0/a0
    movea.l #$00064000, a5
    movea.l #$00060000, a6
    jmp     $05313a.l

; ---------------------------------------------------------------------------
; jag_line_fast — hooked at $0576c4 (fast off-screen reject + direct on-screen emit)
; Inputs: a1, a2 = vertex slot offsets, $7be2.w = color << 5.
; ---------------------------------------------------------------------------
jag_line_fast:
    move.b  $1240(a1), d1
    move.b  $1240(a2), d2
    move.b  d1, d3
    or.b    d2, d3
    beq.w   .jlf_onscreen           ; BOTH endpoints strictly inside [0..319]x[0..135]!
    move.b  d1, d0
    and.b   d2, d0
    bmi.w   .jlf_ret                ; both z < 0
    btst    #5, d0
    bne.w   .jlf_ret                ; both x < 0
    btst    #6, d0
    bne.w   .jlf_ret                ; both y < 0
    btst    #3, d0
    beq.s   .jlf_chk_bot
    btst    #5, d3
    beq.w   .jlf_ret                ; both x >= 320
.jlf_chk_bot:
    btst    #4, d0
    beq.s   .jlf_slow
    btst    #6, d3
    beq.w   .jlf_ret                ; both y >= 136
.jlf_slow:
    tst.b   d3
    bmi.w   .jlf_near               ; either endpoint z < 0 -> 68k 3D near-plane clipper
    ; Both z >= 0: fast integer 2D Cohen-Sutherland clip against [0..319]x[0..135]!
    move.w  $0fc0(a1), d0           ; x0
    move.w  $0fc2(a1), d1           ; y0
    move.w  $0fc0(a2), d2           ; x1
    move.w  $0fc2(a2), d3           ; y1
    move.w  d0, d4
    addi.w  #$1000, d4
    cmpi.w  #$2000, d4
    bhi.w   .jlf_near
    move.w  d1, d4
    addi.w  #$1000, d4
    cmpi.w  #$2000, d4
    bhi.w   .jlf_near
    move.w  d2, d4
    addi.w  #$1000, d4
    cmpi.w  #$2000, d4
    bhi.w   .jlf_near
    move.w  d3, d4
    addi.w  #$1000, d4
    cmpi.w  #$2000, d4
    bhi.w   .jlf_near
    moveq   #3, d7                  ; max 4 clip steps
.jlf_cs_lp:
    ; Compute 4-bit outcode for (d0,d1) in d4 and (d2,d3) in d5
    moveq   #0, d4
    tst.w   d0
    bpl.s   .jcs_0r
    ori.w   #1, d4
    bra.s   .jcs_0y
.jcs_0r:
    cmpi.w  #319, d0
    ble.s   .jcs_0y
    ori.w   #2, d4
.jcs_0y:
    tst.w   d1
    bpl.s   .jcs_0b
    ori.w   #4, d4
    bra.s   .jcs_1
.jcs_0b:
    cmpi.w  #135, d1
    ble.s   .jcs_1
    ori.w   #8, d4
.jcs_1:
    moveq   #0, d5
    tst.w   d2
    bpl.s   .jcs_1r
    ori.w   #1, d5
    bra.s   .jcs_1y
.jcs_1r:
    cmpi.w  #319, d2
    ble.s   .jcs_1y
    ori.w   #2, d5
.jcs_1y:
    tst.w   d3
    bpl.s   .jcs_1b
    ori.w   #4, d5
    bra.s   .jcs_chk
.jcs_1b:
    cmpi.w  #135, d3
    ble.s   .jcs_chk
    ori.w   #8, d5
.jcs_chk:
    move.w  d4, d6
    or.w    d5, d6
    beq.w   .jlf_have_xy            ; both endpoints inside [0..319]x[0..135]!
    move.w  d4, d6
    and.w   d5, d6
    bne.w   .jlf_ret                ; trivially outside!
    tst.w   d4
    bne.s   .jcs_clip0
    ; Swap endpoints so (d0,d1) is always the outside point
    exg     d0, d2
    exg     d1, d3
    move.w  d5, d4
.jcs_clip0:
    move.w  d2, d5
    sub.w   d0, d5                  ; dx = x1 - x0
    move.w  d3, d6
    sub.w   d1, d6                  ; dy = y1 - y0
    btst    #2, d4                  ; y0 < 0?
    beq.s   .jcs_c_bot
    tst.w   d6
    beq.w   .jlf_ret
    neg.w   d1                      ; 0 - y0
    muls.w  d5, d1
    divs.w  d6, d1
    add.w   d1, d0
    moveq   #0, d1
    dbra    d7, .jlf_cs_lp
    bra.w   .jlf_ret
.jcs_c_bot:
    btst    #3, d4                  ; y0 > 135?
    beq.s   .jcs_c_l
    tst.w   d6
    beq.w   .jlf_ret
    subi.w  #135, d1
    neg.w   d1                      ; 135 - y0
    muls.w  d5, d1
    divs.w  d6, d1
    add.w   d1, d0
    move.w  #135, d1
    dbra    d7, .jlf_cs_lp
    bra.w   .jlf_ret
.jcs_c_l:
    btst    #0, d4                  ; x0 < 0?
    beq.s   .jcs_c_r
    tst.w   d5
    beq.w   .jlf_ret
    neg.w   d0                      ; 0 - x0
    muls.w  d6, d0
    divs.w  d5, d0
    add.w   d0, d1
    moveq   #0, d0
    dbra    d7, .jlf_cs_lp
    bra.w   .jlf_ret
.jcs_c_r:                           ; x0 > 319
    tst.w   d5
    beq.w   .jlf_ret
    subi.w  #319, d0
    neg.w   d0                      ; 319 - x0
    muls.w  d6, d0
    divs.w  d5, d0
    add.w   d0, d1
    move.w  #319, d0
    dbra    d7, .jlf_cs_lp
    bra.w   .jlf_ret

.jlf_near:
    ; Populate $0ac0/$0d40 floats on-demand for near-plane clipped line endpoints (z >= 0)
    movem.l d1/d6-d7, -(sp)
    tst.b   $1240(a1)
    bmi.s   .jlf_s2
    move.w  $0fc0(a1), d1
    jsr     $04bdc6.l
    move.l  d1, $0ac0(a1)
    move.w  $0fc2(a1), d1
    jsr     $04bdc6.l
    move.l  d1, $0d40(a1)
.jlf_s2:
    tst.b   $1240(a2)
    bmi.s   .jlf_sdn
    move.w  $0fc0(a2), d1
    jsr     $04bdc6.l
    move.l  d1, $0ac0(a2)
    move.w  $0fc2(a2), d1
    jsr     $04bdc6.l
    move.l  d1, $0d40(a2)
.jlf_sdn:
    movem.l (sp)+, d1/d6-d7
    movea.l #$00064000, a5
    jmp     $0576ca.l
.jlf_ret:
    rts

.jlf_onscreen:
    ; Direct CMD_LINE emit to Tom GPU (zero 68k LOG/ALOG clipping!)
    move.w  $0fc0(a1), d0           ; x0
    move.w  $0fc2(a1), d1           ; y0
    move.w  $0fc0(a2), d2           ; x1
    move.w  $0fc2(a2), d3           ; y1
.jlf_have_xy:
    movea.l jag_poly_ptr, a3
    cmpa.l  jag_poly_end, a3
    bhs.s   .jlf_ret
    move.w  d2, d4
    sub.w   d0, d4                  ; dx = x1 - x0
    move.w  d3, d5
    sub.w   d1, d5                  ; dy = y1 - y0
    ; Compute octant (0..7), abs(dx), abs(dy)
    ; dx>=0, dy>=0: X-maj=3, Y-maj=2 | dx>=0, dy<0: X-maj=4, Y-maj=5
    ; dx<0,  dy>=0: X-maj=0, Y-maj=1 | dx<0,  dy<0: X-maj=7, Y-maj=6
    moveq   #0, d6                  ; quad index: bit1=(dx<0), bit0=(dy<0)
    tst.w   d4
    bpl.s   .jlf_dxp
    neg.w   d4
    bset    #1, d6
.jlf_dxp:
    tst.w   d5
    bpl.s   .jlf_dyp
    neg.w   d5
    bset    #0, d6
.jlf_dyp:
    cmp.w   d4, d5
    bgt.s   .jlf_ymaj
    ; X-major (|dx| >= |dy|): quad 0->3, 1->4, 2->0, 3->7; stop = x1 (d2)
    move.b  .jlf_oct_x(pc, d6.w), d6
    move.w  d4, d7                  ; major = |dx|
    beq.s   .jlf_pt                 ; single point (dx==0 && dy==0)
    cmp.w   d5, d7
    beq.s   .jlf_diag
    swap    d5
    clr.w   d5                      ; minor << 16
    divu.w  d7, d5                  ; slope = (minor << 16) / major
    bra.s   .jlf_emit
.jlf_ymaj:
    ; Y-major (|dy| > |dx|): quad 0->2, 1->5, 2->1, 3->6; stop = y1 (d3)
    move.b  .jlf_oct_y(pc, d6.w), d6
    move.w  d3, d2                  ; stop = y1
    swap    d4
    clr.w   d4                      ; minor << 16
    divu.w  d5, d4
    move.w  d4, d5                  ; slope
    bra.s   .jlf_emit
.jlf_diag:
    move.w  #$ffff, d5
    bra.s   .jlf_emit
.jlf_pt:
    moveq   #0, d5
.jlf_emit:
    move.w  $7be2.w, d4
    lsr.w   #5, d4
    andi.w  #$0f, d4
    lsl.w   #8, d4
    andi.w  #7, d6
    or.w    d6, d4
    move.w  #$fffe, (a3)+           ; CMD_LINE tag
    move.w  d4, (a3)+               ; (color << 8) | octant
    move.w  d0, (a3)+               ; x0
    move.w  d1, (a3)+               ; y0
    move.w  d2, (a3)+               ; stop
    move.w  d5, (a3)+               ; slope
    move.l  a3, jag_poly_ptr
    rts
.jlf_oct_x: dc.b 3, 4, 0, 7
.jlf_oct_y: dc.b 2, 5, 1, 6
    .even

; Convert Damocles float (d0.l) -> Q14 signed int (d0.w). Clobbers d1.w.
jag_f2q14:
    move.l  d0, d1
    swap    d1
    cmpi.w  #-15, d1
    blt.s   .fq_z
    neg.w   d1
    subq.w  #2, d1
    bpl.s   .fq_r
    neg.w   d1
    asl.w   d1, d0
    rts
.fq_r:
    asr.w   d1, d0
    rts
.fq_z:
    moveq   #0, d0
    rts

; ---------------------------------------------------------------------------
; jag_obj_cull — hooked at $053674 (replaces bsr.w $541ba; bcc.w $536da)
; Fast behind-camera & frustum cull on planet surface ($7a8e.w == 1) before
; Jerry DSP Mode 2 transform (near objects) or 68k dot projection (far objects).
; Inputs: a1=dx, a2=dy, a3=dz, d1=$5342c.l (draw_dist)
; ---------------------------------------------------------------------------
jag_obj_cull:
    ; Double standalone 3D building/object pop-in distance in flight/vehicle mode ($7a8e==1 && $7a0c!=0)
    cmpi.w  #1, $7a8e.w
    bne.s   .joc_dist_ok
    tst.w   $7a0c.w
    beq.s   .joc_dist_ok
    cmpi.l  #$04000000, d1
    bhs.s   .joc_dist_ok
    add.l   d1, d1
.joc_dist_ok:
    jsr     $0541ba.l               ; original distance box test (C=0 -> near, C=1 -> far)
    bcs.s   .joc_far
    ; Near 3D object: if on planet ($7a8e==1), outdoor ($7b34.w < 0), and static ($05342a == 0),
    ; cull if strictly behind camera or far off-screen; never cull/skip floats on door/rotated objects or indoors!
    clr.b   jag_obj_far_z
    cmpi.w  #1, $7a8e.w
    bne.s   .joc_near_ok
    tst.w   $7b34.w
    bpl.s   .joc_near_ok            ; indoors ($7b34.w >= 0) -> never cull!
    tst.b   $05342a.l
    bne.s   .joc_near_ok            ; hinged-door / rotated building -> never cull or skip floats!
    move.l  a1, d2
    move.l  a3, d3
    asr.l   #4, d2                  ; dx >> 4 (fits in 16-bit for |dx| < 524K)
    asr.l   #4, d3                  ; dz >> 4
    move.w  d2, d4
    move.w  d3, d5
    muls.w  jag_cos_q14, d2
    muls.w  jag_sin_q14, d3
    add.l   d3, d2
    neg.l   d2                      ; z_cam * 1024
    cmpi.l  #-$00400000, d2         ; z_cam < -4096?
    blt.w   .joc_skip
    tst.l   d2
    ble.s   .joc_near_ok            ; only frustum-cull x when z_cam > 0
    muls.w  jag_sin_q14, d4
    muls.w  jag_cos_q14, d5
    sub.l   d5, d4                  ; x_cam * 1024
    bpl.s   .joc_nxabs
    neg.l   d4
.joc_nxabs:
    move.l  d2, d5
    addi.l  #$00400000, d5          ; z_cam + 4096 conservative margin for large buildings
    cmp.l   d5, d4                  ; |x_cam| > z_cam + 4096?
    bgt.w   .joc_skip
    cmpi.l  #$00400000, d2          ; z_cam > +4096 -> far enough to never near-plane clip!
    ble.s   .joc_near_ok
    move.b  #1, jag_obj_far_z
.joc_near_ok:
    jmp     $0536da.l
.joc_far:
    ; Far dot object: if on planet ($7a8e==1), cull if behind camera or |x| > z!
    cmpi.w  #1, $7a8e.w
    bne.s   .joc_far_ok
    move.l  a1, d2
    move.l  a3, d3
    asr.l   #8, d2
    asr.l   #8, d3
    ; Guard 16-bit overflow for huge distances (> 8M)
    move.l  d2, d4
    addi.l  #$7000, d4
    cmpi.l  #$e000, d4
    bhi.s   .joc_far_ok
    move.l  d3, d4
    addi.l  #$7000, d4
    cmpi.l  #$e000, d4
    bhi.s   .joc_far_ok
    move.w  d2, d4
    move.w  d3, d5
    muls.w  jag_cos_q14, d2
    muls.w  jag_sin_q14, d3
    add.l   d3, d2
    neg.l   d2                      ; z_s = (z >> 8) * 16384
    cmpi.l  #-$00010000, d2         ; strictly behind camera?
    blt.s   .joc_skip
    muls.w  jag_sin_q14, d4
    muls.w  jag_cos_q14, d5
    sub.l   d5, d4                  ; x_s = (x >> 8) * 16384
    bpl.s   .joc_xabs
    neg.l   d4
.joc_xabs:
    addi.l  #$00020000, d2          ; conservative margin
    cmp.l   d2, d4                  ; |x| > z (FOV is 160/256 = 0.625*z)?
    bgt.s   .joc_skip
.joc_far_ok:
    jmp     $05367c.l
.joc_skip:
    rts

; ---------------------------------------------------------------------------
; jag_roof_cull_1 / jag_roof_cull_2 — hooked at $05aea0 and $05af14
; Reject off-screen / behind-camera City roof quads BEFORE copying 20 longs.
; ---------------------------------------------------------------------------
jag_roof_cull_1:
    movea.l $2a40(a0), a4
    movea.l $2e40(a0), a5
    move.b  $5a43(a2), d0
    move.b  d0, d1
    move.b  $5a43(a3), d2
    and.b   d2, d0
    or.b    d2, d1
    move.b  $5a43(a4), d2
    and.b   d2, d0
    or.b    d2, d1
    move.b  $5a43(a5), d2
    and.b   d2, d0
    or.b    d2, d1
    bmi.s   .jrc_skip
    move.b  d0, d2
    andi.b  #$60, d2
    bne.s   .jrc_skip
    btst    #3, d0
    beq.s   .jrc_bot
    btst    #5, d1
    beq.s   .jrc_skip
.jrc_bot:
    btst    #4, d0
    beq.s   .jrc_go
    btst    #6, d1
    beq.s   .jrc_skip
.jrc_go:
    jmp     $05aea8.l
.jrc_skip:
    rts

jag_roof_cull_2:
    movea.l $2a40(a0), a4
    movea.l $2e40(a0), a5
    move.b  $5a42(a2), d0
    move.b  d0, d1
    move.b  $5a42(a3), d2
    and.b   d2, d0
    or.b    d2, d1
    move.b  $5a42(a4), d2
    and.b   d2, d0
    or.b    d2, d1
    move.b  $5a42(a5), d2
    and.b   d2, d0
    or.b    d2, d1
    bmi.s   .jrc2_skip
    move.b  d0, d2
    andi.b  #$60, d2
    bne.s   .jrc2_skip
    btst    #3, d0
    beq.s   .jrc2_bot
    btst    #5, d1
    beq.s   .jrc2_skip
.jrc2_bot:
    btst    #4, d0
    beq.s   .jrc2_go
    btst    #6, d1
    beq.s   .jrc2_skip
.jrc2_go:
    jmp     $05af1c.l
.jrc2_skip:
    rts

jag_ym_load13:
    move.b  7(a0), $7c04.w
    tst.w   $33f68.l
    bne.s   .jyl_skip
    move.l  a1, -(sp)
    lea     $000380.w, a1
    moveq   #12, d0
.jyl_lp:
    move.b  (a0)+, (a1)+
    dbra    d0, .jyl_lp
    movea.l (sp)+, a1
.jyl_skip:
    moveq   #13, d0
    rts

; ---------------------------------------------------------------------------
; jag_sign_cull — hooked at $053fec (3D building signs/text)
; Culls entire sign before 68000 per-letter 3D transform if behind camera or off-screen.
; Inputs: a1=dx, a2=dy, a3=dz (camera-relative sign origin), d0 = flags
; ---------------------------------------------------------------------------
jag_sign_cull:
    cmpi.w  #1, $7a8e.w
    bne.s   .jsc_draw
    movem.l d2-d5, -(sp)
    move.l  a1, d2
    move.l  a3, d3
    asr.l   #4, d2
    asr.l   #4, d3
    move.l  d2, d4
    addi.l  #$7000, d4
    cmpi.l  #$e000, d4
    bhi.s   .jsc_pop_draw
    move.l  d3, d4
    addi.l  #$7000, d4
    cmpi.l  #$e000, d4
    bhi.s   .jsc_pop_draw
    move.w  d2, d4
    move.w  d3, d5
    muls.w  jag_cos_q14, d2
    muls.w  jag_sin_q14, d3
    add.l   d3, d2
    neg.l   d2                      ; z_cam * 1024
    cmpi.l  #-$00200000, d2         ; z_cam < -2048 -> strictly behind camera!
    blt.s   .jsc_pop_skip
    muls.w  jag_sin_q14, d4
    muls.w  jag_cos_q14, d5
    sub.l   d5, d4                  ; x_cam * 1024
    bpl.s   .jsc_xabs
    neg.l   d4
.jsc_xabs:
    addi.l  #$00200000, d2          ; +2048 margin for sign width
    cmp.l   d2, d4                  ; |x_cam| > z_cam + 2048 -> off-screen left/right!
    bgt.s   .jsc_pop_skip
.jsc_pop_draw:
    movem.l (sp)+, d2-d5
.jsc_draw:
    move.l  #$4e714e71, d1
    jmp     $053ff2.l
.jsc_pop_skip:
    movem.l (sp)+, d2-d5
    rts

; ---------------------------------------------------------------------------
; jag_xform_sign — hooked at $0540dc (3D sign letter vertices -> Jerry DSP Mode 8)
; Inputs: a4 = stroke vertex ptr, a1/a2/a3 = sign origin, $53ee0/$53ee2 = scales,
;         $540fe.w/$54100.w = exg flags. Exits to $054132.l with a4 & d3.b set.
; ---------------------------------------------------------------------------
jag_xform_sign:
    move.w  $053ee0.l, d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+32     ; scale_x
    move.w  $053ee2.l, d0
    ext.l   d0
    move.l  d0, XFORM_PARAMS+36     ; scale_y
    moveq   #0, d0
    cmpi.w  #$c945, $0540fe.l
    bne.s   .jxs_s1
    ori.w   #1, d0                  ; bit 0: swap dy/dz
.jxs_s1:
    cmpi.w  #$c745, $054100.l
    bne.s   .jxs_go
    ori.w   #2, d0                  ; bit 1: swap dx/dz
.jxs_go:
    move.l  d0, XFORM_PARAMS+40     ; swap_flags
    moveq   #8, d0
    move.l  a4, d1
    bsr     jag_xform_run           ; returns d0 = (term_byte << 24) | final_a4
    move.l  d0, d3
    rol.l   #8, d3                  ; d3.b = term_byte ($80 or $81)
    andi.l  #$00ffffff, d0
    movea.l d0, a4
    movea.l #$00064000, a5
    movea.l #$00060000, a6
    jmp     $054132.l

    .if ^^defined PROFILE
prof_sync_wrap:
    movea.l prof_orig_sync, a0
    jsr     (a0)
    move.w  d0, -(sp)
    ; Automated profiler on-foot walk-up sequence after intro landing ($7ae8>=1800 && $7a0c==0)
    ; Stays 100% on foot and uses Damocles's own $058d80 walk routine for exact state sync.
    cmpi.w  #1800, $7ae8.w
    blo.w   .ps_no_tp
    tst.w   $7a0c.w
    bne.w   .ps_no_tp
    ; Use wall-clock 60 Hz hw VBLs so Stage 1/2/3 fire at exact t=122.5s / 123.5s / 129.0s
    ; regardless of how fast the intro flight ran!
    move.w  prof_hw_vbl, d0
    cmpi.w  #7350, d0
    blo.w   .ps_no_tp               ; < 122.5s: untouched spaceport_landed (t=121s)
    tst.w   prof_tp_stage
    bne.s   .ps_chk_s1
    ; Stage 1: turn +85 (~30 deg right) to face Capital Spaceport head-on
    addi.w  #85, $7ac2.w
    andi.w  #$03ff, $7ac2.w
    move.w  #1, prof_tp_stage
    bra.w   .ps_no_tp
.ps_chk_s1:
    cmpi.w  #1, prof_tp_stage
    bne.s   .ps_chk_s2
    cmpi.w  #7410, d0
    blo.w   .ps_no_tp               ; wait until 123.5s so sin/cos update from new $7ac2
    ; Stage 2: walk forward 1920 units toward Spaceport -> spaceport_overview (t=127s)
    movem.l d1-d7/a0-a6, -(sp)
    movea.l #$00064000, a5
    movea.l #$00060000, a6
    moveq   #14, d5                 ; 15 steps * 128 units = 1920 units
.ps_w1:
    move.l  #$00071000, d1
    jsr     $058d7e.l               ; $058d7e = neg.w d1 then $058d80 (walk FORWARD)
    dbra    d5, .ps_w1
    movem.l (sp)+, d1-d7/a0-a6
    move.w  #2, prof_tp_stage
    bra.w   .ps_no_tp
.ps_chk_s2:
    cmpi.w  #2, prof_tp_stage
    bne.w   .ps_no_tp
    cmpi.w  #7740, d0
    blo.w   .ps_no_tp               ; wait until ~t=129.0s
    ; Stage 3: walk forward another 1280 units -> spaceport_closeup (t=132s)
    movem.l d1-d7/a0-a6, -(sp)
    movea.l #$00064000, a5
    movea.l #$00060000, a6
    moveq   #9, d5                  ; 10 steps * 128 units = 1280 units (3200 total)
.ps_w2:
    move.l  #$00071000, d1
    jsr     $058d7e.l               ; walk FORWARD
    dbra    d5, .ps_w2
    movem.l (sp)+, d1-d7/a0-a6
    move.w  #3, prof_tp_stage
.ps_no_tp:
    clr.l   prof_o_hl
    clr.l   prof_r_hl
    clr.l   prof_x_hl
    clr.l   prof_p_hl
    bsr.s   prof_read_ts
    move.l  d0, prof_fr_ts0
    move.w  (sp)+, d0
    rts

; Lock-free monotonic hardware timestamp in half-lines:
; ts = prof_hw_vbl * prof_vc_max + ((VC - prof_vi_line) mod prof_vc_max)
; Clobbers d0.l; preserves all other registers.
prof_read_ts:
    move.l  d1, -(sp)
.pts_retry:
    move.w  prof_hw_vbl, d1
    move.w  $F00006.l, d0
    andi.w  #$07ff, d0
    cmp.w   prof_hw_vbl, d1
    bne.s   .pts_retry
    sub.w   prof_vi_line, d0
    bpl.s   .pts_ok
    add.w   prof_vc_max, d0
.pts_ok:
    ext.l   d0
    mulu.w  prof_vc_max, d1
    add.l   d1, d0
    move.l  (sp)+, d1
    rts

prof_diag_tail:
    move.l  d0, -(sp)
    bsr.s   prof_read_ts
    move.l  d0, prof_r_ts0
    sub.l   prof_fr_ts0, d0
    move.l  d0, prof_o_hl           ; O = $0595ec..$0596e0 (clear, sky/planets, $54b3e)
    move.l  (sp)+, d0
    jsr     $054a64.l
    jsr     $0565e4.l
    move.l  d0, -(sp)
    bsr.s   prof_read_ts
    move.l  d0, prof_x_ts0
    sub.l   prof_r_ts0, d0
    move.l  d0, prof_r_hl           ; R = $054a64 + $0565e4 (terrain + world/islands)
    move.l  (sp)+, d0
    jsr     $0531f8.l
    move.l  d0, -(sp)
    bsr.s   prof_read_ts
    move.l  d0, prof_p_ts0
    sub.l   prof_x_ts0, d0
    move.l  d0, prof_x_hl           ; X = $0531f8 (outdoor objs + roads + city)
    move.l  (sp)+, d0
    jmp     $05948c.l

prof_o_wrap:
    move.l  d0, -(sp)
    bsr.w   prof_read_ts
    move.l  d0, prof_o_ts0
    move.l  (sp)+, d0
    jsr     $0535a2.l
    move.l  d0, -(sp)
    bsr.w   prof_read_ts
    sub.l   prof_o_ts0, d0
    add.l   d0, prof_o_hl
    move.l  (sp)+, d0
    movea.l (sp)+, a2
    jmp     $0533d0.l

prof_r_wrap:
    move.l  (sp)+, prof_r_ret
    move.l  d0, -(sp)
    bsr.w   prof_read_ts
    move.l  d0, prof_r_ts0
    move.l  (sp)+, d0
    bsr.s   .prw_orig
    move.l  d0, -(sp)
    bsr.w   prof_read_ts
    sub.l   prof_r_ts0, d0
    add.l   d0, prof_r_hl
    move.l  (sp)+, d0
    move.l  prof_r_ret, -(sp)
    rts
.prw_orig:
    cmpi.w  #$1, $7a8e.w
    jmp     $053cc8.l

prof_city_wrap:
    move.l  (sp)+, prof_c_ret
    move.l  d0, -(sp)
    bsr.w   prof_read_ts
    move.l  d0, prof_p_ts0
    move.l  (sp)+, d0
    bsr.s   .pcw_orig
    move.l  d0, -(sp)
    bsr.w   prof_read_ts
    sub.l   prof_p_ts0, d0
    add.l   d0, prof_p_hl
    move.l  (sp)+, d0
    move.l  prof_c_ret, -(sp)
    rts
.pcw_orig:
    tst.w   $7b02.w
    bmi.s   .pcw_ret
    jmp     $05a74a.l
.pcw_ret:
    jmp     $05a72e.l

prof_sign_wrap:
    move.l  (sp)+, prof_c_ret
    move.l  d0, -(sp)
    bsr.w   prof_read_ts
    move.l  d0, prof_p_ts0
    move.l  (sp)+, d0
    bsr.s   .psw_orig
    move.l  d0, -(sp)
    bsr.w   prof_read_ts
    sub.l   prof_p_ts0, d0
    add.l   d0, prof_p_hl
    move.l  (sp)+, d0
    move.l  prof_c_ret, -(sp)
    rts
.psw_orig:
    move.l  #$4e714e71, d1
    jmp     $053ff2.l

prof_p_start:
    move.l  d0, -(sp)
    bsr.w   prof_read_ts
    move.l  d0, prof_p_ts0
    move.l  (sp)+, d0
    move.w  $51d22.l, d0
    jmp     $059548.l

prof_p_end:
    move.l  d0, -(sp)
    bsr.w   prof_read_ts
    sub.l   prof_p_ts0, d0
    add.l   d0, prof_p_hl
    move.l  (sp)+, d0
    cmpi.w  #$100, $5a646.l
    jmp     $059592.l
    .endif

; ---------------------------------------------------------------------------
; jag_vbl_isr — Jaguar Level 0 (VI) Interrupt Service Routine ($100)
; ---------------------------------------------------------------------------
jag_vbl_isr:
    ori.w   #$0700, sr              ; non-reentrant VBL
    .if ^^defined PROFILE
    addq.w  #1, prof_hw_vbl
    .endif
    movem.l d0-d7/a0-a6, -(sp)

    bsr     BuildObjList

    ; Unified 60->50 Hz NTSC divider (skip 1 of every 6 VBLs before CLUT/input/game ticks)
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
    add.w   #64, d4
    lsl.w   #3, d4
    move.l  #200, d1
    lsl.l   #8, d1
    lsl.l   #6, d1
    or.w    d4, d1
    or.l    d3, d1
    move.l  d1, (a0)+

    move.l  #(40>>4), (a0)+
    move.l  #((40&$F)<<28)|(40<<18)|(1<<15)|O_DEPTH8|16, (a0)+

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

    .include "dam_font_jag.inc"
    .long
jag_code_end:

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
    .incbin "work/tom_xform_fast.bin"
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
jag_tom_mode:   .ds.w   1
jag_circ_y:     .ds.w   1
jag_circ_cl:    .ds.w   1
jag_circ_cr:    .ds.w   1
jag_wdog_cnt:   .ds.w   1
jag_key2_hold:  .ds.w   1
jag_key2_held:  .ds.w   1
jag_cos_q14:    .ds.w   1
jag_sin_q14:    .ds.w   1
jag_last_pal_ptr: .ds.l 1
jag_last_rgb:   .ds.w   1
jag_last_idx:   .ds.w   1
jag_obj_far_z:  .ds.b   1
    .even
a_vdb:          .ds.w   1
a_vde:          .ds.w   1
jag_is_ntsc:    .ds.b   1
jag_vbl_div:    .ds.b   1
jag_osd_buf:    .ds.b   32
    .if ^^defined PROFILE
    .even
prof_orig_sync: .ds.l   1
prof_cpu_hl:    .ds.l   1
prof_sort_hl:   .ds.l   1
prof_tom_hl:    .ds.l   1
prof_o_hl:      .ds.l   1
prof_r_hl:      .ds.l   1
prof_x_hl:      .ds.l   1
prof_p_hl:      .ds.l   1
prof_osd_o:     .ds.l   1
prof_osd_r:     .ds.l   1
prof_osd_x:     .ds.l   1
prof_osd_p:     .ds.l   1
prof_r_ret:     .ds.l   1
prof_o_ret:     .ds.l   1
prof_x_ret:     .ds.l   1
prof_c_ret:     .ds.l   1
prof_last_vbl:  .ds.w   1
prof_vbls:      .ds.w   1
prof_fr_vc:     .ds.w   1
prof_fr_vbl:    .ds.w   1
prof_sort_vc0:  .ds.w   1
prof_tom_vc0:   .ds.w   1
prof_o_vc0:     .ds.w   1
prof_o_vbl0:    .ds.w   1
prof_r_vc0:     .ds.w   1
prof_r_vbl0:    .ds.w   1
prof_x_vc0:     .ds.w   1
prof_p_vc0:     .ds.w   1
prof_p_vbl0:    .ds.w   1
prof_fr_ts0:    .ds.l   1
prof_o_ts0:     .ds.l   1
prof_r_ts0:     .ds.l   1
prof_x_ts0:     .ds.l   1
prof_p_ts0:     .ds.l   1
prof_hw_vbl:    .ds.w   1
prof_vi_line:   .ds.w   1
prof_vc_max:    .ds.w   1
prof_pct_mul:   .ds.w   1
prof_pct_div:   .ds.w   1
prof_land_vbl:  .ds.w   1
prof_tp_stage:  .ds.w   1
    .endif
    .even
