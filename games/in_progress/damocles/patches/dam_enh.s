; ===========================================================================
; Damocles (Mercenary II) — Resident QoL Enhancement Overlay ($0c0000)
;   Tab 0 [M]: Live Planet & Island Map (roads, buildings, landmarks, heading)
;   Tab 1 [I]: Inventory (carried items + ON FOOT / IN CRAFT status)
;   Tab 2 [H]: Benson Message Log (last 8 distinct messages)
;   Tab 3 [T]: Numbered Teleports / Transporters 0..9 (planet, city, sector)
; ===========================================================================

    org     $0ba000

; ---------------------------------------------------------------------------
; Entry Point ($0c0000): called by patched START.TOS right before jmp $593b6
; ---------------------------------------------------------------------------
dam_enh_init:
    movem.l d0-d7/a0-a6,-(sp)
    clr.b   tables_ready

    ; 1. Install Hook 1: IKBD key store ($055580: move.b d0,$5558c.l = 6 bytes)
    move.w  #$4eb9,$55580.l
    move.l  #hook_ikbd_key,$55582.l

    ; 2. Install Hook 2: VBL palette load ($051db0: movea.l $7c14.w,a0; move.l (a0)+,(a1)+ = 6 bytes)
    move.w  #$4eb9,$51db0.l
    move.l  #hook_vbl_pal,$51db2.l

    ; 3. Install Hook 3: Main loop flip ($059978: move.w a0,$7c16.w; move.b $42c01.l,d0 = 10 bytes)
    move.w  #$4eb9,$59978.l
    move.l  #hook_main_flip,$5997a.l
    move.w  #$4e71,$5997e.l
    move.w  #$4e71,$59980.l

    movem.l (sp)+,d0-d7/a0-a6
    moveq   #0,d0
    jmp     $000593b6.l

build_island_tables:
    movem.l d0-d7/a0-a4,-(sp)
    move.b  #1,tables_ready
    lea     island_planet(pc),a0
    moveq   #63,d0
.clr_ip:
    move.b  #$ff,(a0)+
    dbra    d0,.clr_ip

    movea.l $4bd1e.l,a2         ; Planet -> Islands table base
    cmpa.w  #0,a2
    beq.s   .bi_done
    moveq   #0,d7               ; planet_idx = 0..29
.pi_lp:
    move.w  d7,d0
    add.w   d0,d0
    movea.l a2,a4
    adda.w  (a2,d0.w),a4        ; 10-byte island records, terminated by $8000
.is_lp:
    move.w  (a4),d1             ; x0
    cmpi.w  #$8000,d1
    beq.s   .pi_next
    move.w  2(a4),d2            ; z0
    move.w  6(a4),d3            ; island_id (0..63)
    cmpi.w  #63,d3
    bhi.s   .is_skip
    lea     island_planet(pc),a0
    move.b  d7,(a0,d3.w)
    add.w   d3,d3
    lea     island_x0(pc),a0
    move.w  d1,(a0,d3.w)
    lea     island_z0(pc),a0
    move.w  d2,(a0,d3.w)
.is_skip:
    lea     10(a4),a4
    bra.s   .is_lp
.pi_next:
    addq.w  #1,d7
    cmpi.w  #30,d7
    blt.s   .pi_lp
.bi_done:
    movem.l (sp)+,d0-d7/a0-a4
    rts

; ---------------------------------------------------------------------------
; Hook 1: IKBD Key Press ($055580) — d0.b = make scancode (< $80)
; ---------------------------------------------------------------------------
hook_ikbd_key:
    tst.b   ovl_active
    bne.s   .store_key          ; when overlay open, let overlay read $5558c directly
    cmpi.b  #$32,d0             ; M -> Map tab
    bne.s   .hk_i
    move.b  #1,ovl_open_req
    rts
.hk_i:
    cmpi.b  #$17,d0             ; I -> Inventory tab
    bne.s   .hk_h
    move.b  #2,ovl_open_req
    rts
.hk_h:
    cmpi.b  #$23,d0             ; H -> Benson Log tab
    bne.s   .hk_t
    move.b  #3,ovl_open_req
    rts
.hk_t:
    cmpi.b  #$14,d0             ; T -> Teleports tab
    bne.s   .store_key
    move.b  #4,ovl_open_req
    rts
.store_key:
    move.b  d0,$5558c.l
    rts

; ---------------------------------------------------------------------------
; Hook 2: VBL Palette Load ($051db0)
; ---------------------------------------------------------------------------
hook_vbl_pal:
    tst.b   ovl_active
    beq.s   .vp_orig
    lea     ovl_pal(pc),a0
    move.l  (a0)+,(a1)+
    rts
.vp_orig:
    movea.l $7c14.w,a0
    move.l  (a0)+,(a1)+
    rts

; ---------------------------------------------------------------------------
; Hook 3: Main Loop Screen Flip ($059978)
; ---------------------------------------------------------------------------
hook_main_flip:
    movem.l d0-d3/a0-a1,-(sp)
    tst.b   tables_ready
    bne.s   .tbl_ok
    bsr.w   build_island_tables
.tbl_ok:

    ; --- Passive Benson Message Logger ($7b98.l in $70000..$77fff) ---
    move.l  $7b98.w,d0
    cmpi.l  #$70100,d0
    blo.w   .chk_tel_disc
    cmpi.l  #$77ff0,d0
    bhs.w   .chk_tel_disc
    move.l  benson_last_ptr(pc),d2
    cmp.l   d2,d0
    beq.w   .chk_tel_disc
    move.l  d0,benson_last_ptr
    ; Filter horizontal scroll ticks of the same message
    tst.l   d2
    beq.s   .bl_new
    cmp.l   d2,d0
    bls.s   .bl_new
    move.l  d0,d1
    sub.l   d2,d1
    cmpi.l  #80,d1
    bhs.s   .bl_new
    movea.l d2,a0
    subq.w  #1,d1
.bl_sc:
    move.b  (a0)+,d3
    beq.s   .bl_new
    cmpi.b  #$ff,d3
    beq.s   .bl_new
    dbra    d1,.bl_sc
    bra.s   .chk_tel_disc
.bl_new:
    ; Verify at least one non-space printable ASCII char before 0/$ff
    movea.l d0,a0
    moveq   #47,d1
.bl_chk:
    move.b  (a0)+,d3
    beq.s   .chk_tel_disc
    cmpi.b  #$ff,d3
    beq.s   .chk_tel_disc
    cmpi.b  #$21,d3
    blo.s   .bl_nxt
    cmpi.b  #$7e,d3
    bls.s   .bl_ok
.bl_nxt:
    dbra    d1,.bl_chk
    bra.s   .chk_tel_disc
.bl_ok:
    ; Shift benson_log[0..6] -> [1..7], store newest at [0]
    lea     benson_log+28(pc),a0
    moveq   #6,d1
.bl_sh:
    move.l  -(a0),4(a0)
    dbra    d1,.bl_sh
    move.l  d0,benson_log
    cmpi.b  #8,benson_log_cnt
    bhs.s   .chk_tel_disc
    addq.b  #1,benson_log_cnt

    ; --- Passive Transporter Discovery (when on same island as Transporter 0..9) ---
.chk_tel_disc:
    tst.w   $7aa8.w             ; negative = in space
    bmi.s   .chk_ovl_open
    cmpi.w  #$78,$7aa8.w        ; VOID?
    bhs.s   .chk_ovl_open
    tst.l   $7894.w             ; no active island?
    beq.s   .chk_ovl_open
    move.w  $794e.w,d1          ; current island_id
    moveq   #0,d2               ; k = 0..9
    lea     $6fa9+$100.w,a0     ; $6fa9(oid=64*4=$100)
.td_lp:
    cmp.b   (a0),d1
    bne.s   .td_nx
    move.w  known_teleports(pc),d0
    bset    d2,d0
    move.w  d0,known_teleports
.td_nx:
    addq.l  #4,a0
    addq.w  #1,d2
    cmpi.w  #10,d2
    blt.s   .td_lp

    ; --- Dispatch Tabbed Overlay if requested ---
.chk_ovl_open:
    moveq   #0,d0
    move.b  ovl_open_req(pc),d0
    beq.s   .mf_done
    clr.b   ovl_open_req
    subq.b  #1,d0
    move.b  d0,ovl_tab
    bsr.w   run_tabbed_overlay
.mf_done:
    movem.l (sp)+,d0-d3/a0-a1
    ; Execute original instructions at $059978..$059981
    move.w  a0,$7c16.w
    move.b  $42c01.l,d0
    rts

; ---------------------------------------------------------------------------
; Unified 4-Tab Overlay (M = Map, I = Inventory, H = Log, T = Teleports)
; ---------------------------------------------------------------------------
run_tabbed_overlay:
    movem.l d0-d7/a0-a6,-(sp)
    move.b  #1,ovl_active
    move.b  #$ff,$5558c.l       ; clear any pending key

    ; Currently visible front buffer = $42c00.l ^ $10000
    move.l  $42c00.l,d0
    eori.l  #$10000,d0
    move.l  d0,ovl_screen

    ; Save 320x136 viewport (136 * 40 longs = 21,760 bytes)
    movea.l d0,a0
    lea     ovl_save_buf,a1
    move.w  #(136*40)-1,d0
.ov_save:
    move.l  (a0)+,(a1)+
    dbra    d0,.ov_save

    ; Init map cursor to current player local sector (from $7a2c.l, $7a34.l)
    move.l  $7a2c.w,d0
    swap    d0
    andi.w  #15,d0
    move.w  d0,map_cx
    move.l  $7a34.w,d0
    swap    d0
    andi.w  #15,d0
    move.w  d0,map_cy
    move.b  #8,joy_hold_cnt

.ovl_redraw:
    ; Clear 320x136 viewport to black (color 0)
    movea.l ovl_screen(pc),a0
    move.w  #(136*40)-1,d0
    moveq   #0,d1
.ov_cls:
    move.l  d1,(a0)+
    dbra    d0,.ov_cls

    moveq   #0,d0
    move.b  ovl_tab(pc),d0
    beq.s   .rd_map
    cmpi.b  #1,d0
    beq.s   .rd_inv
    cmpi.b  #2,d0
    beq.s   .rd_log
    bsr.w   draw_tel_tab
    bra.s   .ovl_poll
.rd_map:
    bsr.w   draw_map_tab
    bra.s   .ovl_poll
.rd_inv:
    bsr.w   draw_inv_tab
    bra.s   .ovl_poll
.rd_log:
    bsr.w   draw_log_tab

; --- VBL-paced non-blocking poll via Damocles IKBD ($5558c.b & $79c2.b) ---
.ovl_poll:
    move.w  $51d98.l,d0
.ov_vbl:
    cmp.w   $51d98.l,d0
    beq.s   .ov_vbl

    move.b  $5558c.l,d0
    cmpi.b  #$ff,d0
    beq.w   .ov_joy
    move.b  #$ff,$5558c.l       ; consume key

    cmpi.b  #$01,d0             ; Esc
    beq.w   .ovl_exit
    cmpi.b  #$39,d0             ; Space
    beq.w   .ovl_exit
    cmpi.b  #$0f,d0             ; Tab -> cycle tab
    beq.w   .tab_next
    cmpi.b  #$32,d0             ; M
    beq.w   .tab_m
    cmpi.b  #$17,d0             ; I
    beq.w   .tab_i
    cmpi.b  #$23,d0             ; H
    beq.w   .tab_h
    cmpi.b  #$14,d0             ; T
    beq.w   .tab_t

    tst.b   ovl_tab             ; Arrows/WASD only on Map tab
    bne.w   .ov_joy
    cmpi.b  #$48,d0             ; Up
    beq.w   .mv_up
    cmpi.b  #$11,d0             ; W
    beq.w   .mv_up
    cmpi.b  #$50,d0             ; Down
    beq.w   .mv_dn
    cmpi.b  #$1f,d0             ; S
    beq.w   .mv_dn
    cmpi.b  #$4b,d0             ; Left
    beq.w   .mv_lt
    cmpi.b  #$1e,d0             ; A
    beq.w   .mv_lt
    cmpi.b  #$4d,d0             ; Right
    beq.w   .mv_rt
    cmpi.b  #$20,d0             ; D
    beq.w   .mv_rt
    bra.w   .ov_joy

.tab_next:
    addq.b  #1,ovl_tab
    cmpi.b  #4,ovl_tab
    blo.w   .ovl_redraw
    clr.b   ovl_tab
    bra.w   .ovl_redraw
.tab_m:
    tst.b   ovl_tab
    beq.w   .ovl_exit
    clr.b   ovl_tab
    bra.w   .ovl_redraw
.tab_i:
    cmpi.b  #1,ovl_tab
    beq.w   .ovl_exit
    move.b  #1,ovl_tab
    bra.w   .ovl_redraw
.tab_h:
    cmpi.b  #2,ovl_tab
    beq.w   .ovl_exit
    move.b  #2,ovl_tab
    bra.w   .ovl_redraw
.tab_t:
    cmpi.b  #3,ovl_tab
    beq.w   .ovl_exit
    move.b  #3,ovl_tab
    bra.w   .ovl_redraw

.ov_joy:
    move.b  $79c2.w,d0          ; Damocles IKBD Joystick 1
    bne.s   .j_act
    clr.b   joy_hold_cnt
    bra.w   .ovl_poll
.j_act:
    tst.b   joy_hold_cnt
    beq.s   .j_fire
    subq.b  #1,joy_hold_cnt
    bra.w   .ovl_poll
.j_fire:
    move.b  #6,joy_hold_cnt
    btst    #7,d0
    bne.s   .ovl_exit
    tst.b   ovl_tab
    bne.w   .ovl_poll
    btst    #0,d0
    bne.s   .mv_up
    btst    #1,d0
    bne.s   .mv_dn
    btst    #2,d0
    bne.s   .mv_lt
    btst    #3,d0
    bne.s   .mv_rt
    bra.w   .ovl_poll

.mv_up:
    subq.w  #1,map_cy
    andi.w  #15,map_cy
    bra.w   .ovl_redraw
.mv_dn:
    addq.w  #1,map_cy
    andi.w  #15,map_cy
    bra.w   .ovl_redraw
.mv_lt:
    subq.w  #1,map_cx
    andi.w  #15,map_cx
    bra.w   .ovl_redraw
.mv_rt:
    addq.w  #1,map_cx
    andi.w  #15,map_cx
    bra.w   .ovl_redraw

.ovl_exit:
    lea     ovl_save_buf,a0
    movea.l ovl_screen(pc),a1
    move.w  #(136*40)-1,d0
.ov_rest:
    move.l  (a0)+,(a1)+
    dbra    d0,.ov_rest

    move.b  #$ff,$5558c.l
    clr.b   ovl_active
    movem.l (sp)+,d0-d7/a0-a6
    rts

; ---------------------------------------------------------------------------
; Shared Tab Bar: [M]MAP [I]INV [H]LOG [T]TEL at (d0.w, 4), spacing=42px
; ---------------------------------------------------------------------------
ovl_draw_tabs:
    movem.l d0-d6/a0-a1,-(sp)
    move.w  d0,d5               ; base_x
    lea     tab_ptrs(pc),a1
    moveq   #0,d6               ; idx = 0..3
.dt_lp:
    moveq   #6,d4               ; inactive blue
    cmp.b   ovl_tab(pc),d6
    bne.s   .dt_drw
    moveq   #14,d4              ; active orange
.dt_drw:
    movea.l (a1)+,a0
    move.w  d5,d0
    moveq   #4,d1
    bsr.w   map_draw_str
    cmp.b   ovl_tab(pc),d6
    bne.s   .dt_nx
    move.w  d5,d0
    moveq   #12,d1
    moveq   #36,d2
    moveq   #1,d3
    moveq   #14,d4
    bsr.w   map_fill_rect
.dt_nx:
    addi.w  #42,d5
    addq.w  #1,d6
    cmpi.w  #4,d6
    blt.s   .dt_lp
    movem.l (sp)+,d0-d6/a0-a1
    rts

; ---------------------------------------------------------------------------
; Tab 0: Planet & Island Map
; ---------------------------------------------------------------------------
draw_map_tab:
    tst.w   $7aa8.w             ; negative = in space
    bmi.w   .map_in_space
    cmpi.w  #$78,$7aa8.w        ; VOID (deep space)?
    bhs.w   .map_in_space
    tst.l   $7894.w             ; no active island?
    beq.w   .map_in_space
    move.w  $794e.w,d0          ; guard against dummy/pocket island (0 or >63)
    beq.w   .map_in_space
    cmpi.w  #63,d0
    bhi.w   .map_in_space

    ; Outer frame around 128x128 island map: (5,3) .. (134,132)
    moveq   #5,d0
    moveq   #3,d1
    move.w  #130,d2
    moveq   #5,d4
    bsr.w   map_draw_box

    ; Fill 128x128 green terrain in ONE fast pass (instead of 256 separate 8x8 fills)
    moveq   #6,d0
    moveq   #4,d1
    move.w  #128,d2
    move.w  #128,d3
    moveq   #10,d4
    bsr.w   map_fill_rect

    ; Draw 16x16 roads ($1e000) & buildings ($abdc)
    moveq   #0,d6               ; sy = 0..15
.sy_lp:
    moveq   #0,d5               ; sx = 0..15
.sx_lp:
    move.w  d6,d7
    lsl.w   #4,d7
    or.w    d5,d7               ; sid = (sy<<4)|sx
    move.w  d5,d0
    lsl.w   #3,d0
    addq.w  #6,d0               ; px = 6 + sx*8
    move.w  d6,d1
    lsl.w   #3,d1
    addq.w  #4,d1               ; py = 4 + sy*8

    movem.w d0-d1,-(sp)
    ; Check roads at $1e000 + sid*4 (bytes +1 = ew_end, +3 = ns_end)
    move.w  d7,d4
    lsl.w   #2,d4
    lea     $1e000,a0
    tst.b   1(a0,d4.w)
    beq.s   .no_ew
    addq.w  #3,d1
    moveq   #8,d2
    moveq   #2,d3
    moveq   #1,d4
    bsr.w   map_fill_rect
.no_ew:
    move.w  d7,d4
    lsl.w   #2,d4
    lea     $1e000,a0
    tst.b   3(a0,d4.w)
    beq.s   .no_ns
    movem.w (sp),d0-d1
    addq.w  #3,d0
    moveq   #2,d2
    moveq   #8,d3
    moveq   #1,d4
    bsr.w   map_fill_rect
.no_ns:
    ; Check building at $abdc + sid*4
    move.w  d7,d4
    lsl.w   #2,d4
    lea     $abdc.l,a0
    tst.l   (a0,d4.w)
    beq.s   .no_bld
    movem.w (sp),d0-d1
    addq.w  #2,d0
    addq.w  #2,d1
    moveq   #4,d2
    moveq   #4,d3
    moveq   #2,d4
    bsr.w   map_fill_rect
.no_bld:
    movem.w (sp)+,d0-d1

    addq.w  #1,d5
    cmpi.w  #16,d5
    blt.w   .sx_lp
    addq.w  #1,d6
    cmpi.w  #16,d6
    blt.w   .sy_lp

    ; Draw island landmarks in ONE pass (orange 4x4 squares)
    move.w  $794e.w,d2
    bsr.w   get_island_name_ptr
    cmpa.w  #0,a0
    beq.s   .lmks_done
    lea     20(a0),a3
    moveq   #31,d6
.lmk_lp:
    moveq   #0,d0
    move.b  (a3)+,d0
    beq.s   .lmks_done
    cmpi.b  #$ff,d0
    beq.s   .lmks_done
    cmpi.b  #$20,(a3)
    blo.s   .lmks_done
    move.w  d0,d1
    andi.w  #15,d0
    lsl.w   #3,d0
    addq.w  #8,d0               ; 6 + sx*8 + 2
    lsr.w   #4,d1
    andi.w  #15,d1
    lsl.w   #3,d1
    addq.w  #6,d1               ; 4 + sy*8 + 2
    moveq   #4,d2
    moveq   #4,d3
    moveq   #14,d4
    bsr.w   map_fill_rect
    lea     20(a3),a3
    dbra    d6,.lmk_lp
.lmks_done:

    ; Player sector (white inner 6x6 box)
    move.l  $7a2c.w,d0
    swap    d0
    andi.w  #15,d0
    lsl.w   #3,d0
    addq.w  #7,d0
    move.l  $7a34.w,d1
    swap    d1
    andi.w  #15,d1
    lsl.w   #3,d1
    addq.w  #5,d1
    moveq   #6,d2
    moveq   #8,d4
    bsr.w   map_draw_box

    ; Cursor sector (orange outer 8x8 box)
    move.w  map_cx(pc),d0
    lsl.w   #3,d0
    addq.w  #6,d0
    move.w  map_cy(pc),d1
    lsl.w   #3,d1
    addq.w  #4,d1
    moveq   #8,d2
    moveq   #14,d4
    bsr.w   map_draw_box

    ; Overlay sky-blue 2x2 dots for any Transporter 0..9 on this island
    move.w  $794e.w,d6          ; current island_id
    moveq   #0,d5               ; k = 0..9
.tp_pin_lp:
    move.w  d5,d4
    addi.w  #64,d4
    lsl.w   #2,d4               ; a0_off = (64+k)*4
    lea     $6fa9.w,a0
    cmp.b   (a0,d4.w),d6
    bne.s   .tp_pin_nx
    ; Compute local (lx, lz)
    move.w  d6,d3
    add.w   d3,d3
    lea     island_x0(pc),a0
    move.w  (a0,d3.w),d0
    lea     $63a8.w,a0
    move.l  (a0,d4.w),d1
    swap    d1
    sub.w   d0,d1
    andi.w  #15,d1              ; lx
    lea     island_z0(pc),a0
    move.w  (a0,d3.w),d0
    lea     $6ba8.w,a0
    move.l  (a0,d4.w),d2
    swap    d2
    sub.w   d0,d2
    andi.w  #15,d2              ; lz
    lsl.w   #3,d1
    addi.w  #9,d1               ; 6 + lx*8 + 3
    lsl.w   #3,d2
    addq.w  #7,d2               ; 4 + lz*8 + 3
    move.w  d1,d0
    move.w  d2,d1
    moveq   #2,d2
    moveq   #2,d3
    moveq   #9,d4
    bsr.w   map_fill_rect
.tp_pin_nx:
    addq.w  #1,d5
    cmpi.w  #10,d5
    blt.s   .tp_pin_lp

    ; --- Right Info Panel (x=144) ---
    move.w  #144,d0
    bsr.w   ovl_draw_tabs

    ; Planet name from $0081dc + ($7aa8.w * 2)
    move.w  $7aa8.w,d0
    add.w   d0,d0
    lea     $81dc.l,a0
    adda.w  d0,a0
    moveq   #8,d2
    move.w  #144,d0
    moveq   #18,d1
    moveq   #5,d4
    bsr.w   map_draw_fixed

    ; Island name
    move.w  $794e.w,d2
    bsr.w   get_island_name_ptr ; a0 = 20-char island name
    cmpa.w  #0,a0
    beq.s   .no_iname
    moveq   #20,d2
    move.w  #144,d0
    moveq   #29,d1
    moveq   #15,d4
    bsr.w   map_draw_fixed
.no_iname:

    ; Sector XX-XX + HDG:N/E/S/W
    lea     str_sector(pc),a0
    move.w  #144,d0
    moveq   #42,d1
    moveq   #8,d4
    bsr.w   map_draw_str
    move.w  map_cx(pc),d2
    move.w  #192,d0
    moveq   #42,d1
    moveq   #8,d4
    bsr.w   map_draw_dec2
    lea     str_dash(pc),a0
    move.w  #204,d0
    moveq   #42,d1
    moveq   #8,d4
    bsr.w   map_draw_str
    move.w  map_cy(pc),d2
    move.w  #210,d0
    moveq   #42,d1
    moveq   #8,d4
    bsr.w   map_draw_dec2
    move.w  #240,d0
    moveq   #42,d1
    bsr.w   map_draw_hdg

    ; Cursor landmark description
    move.w  map_cy(pc),d7
    lsl.w   #4,d7
    or.w    map_cx(pc),d7
    move.w  $794e.w,d2
    bsr.w   find_island_lmk
    cmpa.w  #0,a0
    beq.s   .cur_no_lmk
    moveq   #20,d2
    move.w  #144,d0
    moveq   #58,d1
    moveq   #14,d4
    bsr.w   map_draw_fixed
    bra.s   .map_hints
.cur_no_lmk:
    move.w  d7,d4
    lsl.w   #2,d4
    lea     $abdc.l,a0
    tst.l   (a0,d4.w)
    beq.s   .cur_open
    lea     str_city_sec(pc),a0
    moveq   #5,d4
    bra.s   .cur_lbl
.cur_open:
    lea     str_open_ter(pc),a0
    moveq   #15,d4
.cur_lbl:
    move.w  #144,d0
    moveq   #58,d1
    bsr.w   map_draw_str

.map_hints:
    lea     str_arrows(pc),a0
    move.w  #144,d0
    moveq   #102,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    lea     str_close(pc),a0
    move.w  #144,d0
    moveq   #114,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    rts

.map_in_space:
    moveq   #12,d0
    bsr.w   ovl_draw_tabs
    moveq   #12,d0
    moveq   #15,d1
    move.w  #296,d2
    moveq   #1,d3
    moveq   #6,d4
    bsr.w   map_fill_rect

    lea     str_in_space(pc),a0
    moveq   #12,d0
    moveq   #28,d1
    moveq   #5,d4
    bsr.w   map_draw_str

    lea     str_space_sub(pc),a0
    moveq   #12,d0
    moveq   #44,d1
    moveq   #8,d4
    bsr.w   map_draw_str

    lea     str_tab_hint(pc),a0
    moveq   #12,d0
    moveq   #120,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    rts

; ---------------------------------------------------------------------------
; Tab 1: Inventory ($61cc.w count, $61ce[0..N-1] IDs, $4bd10 object table)
; ---------------------------------------------------------------------------
draw_inv_tab:
    moveq   #12,d0
    bsr.w   ovl_draw_tabs

    ; Status: ON FOOT ($7ab0.w < 0) or IN CRAFT
    lea     str_on_foot(pc),a0
    moveq   #14,d4
    tst.w   $7ab0.w
    bmi.s   .inv_st
    lea     str_in_craft(pc),a0
    moveq   #9,d4
.inv_st:
    move.w  #244,d0
    moveq   #4,d1
    bsr.w   map_draw_str

    moveq   #12,d0
    moveq   #15,d1
    move.w  #296,d2
    moveq   #1,d3
    moveq   #6,d4
    bsr.w   map_fill_rect

    move.w  $61cc.w,d7          ; carried count (0..10)
    ble.w   .inv_empty
    cmpi.w  #10,d7
    ble.s   .inv_ok
    moveq   #10,d7
.inv_ok:
    moveq   #0,d6               ; i = 0..count-1
    moveq   #22,d1
.inv_lp:
    moveq   #8,d4
    tst.w   d6
    bne.s   .inv_nt
    moveq   #12,d0
    lea     str_top_gt(pc),a0
    moveq   #14,d4
    bsr.w   map_draw_str
.inv_nt:
    move.w  d6,d2
    addq.w  #1,d2
    moveq   #20,d0
    bsr.w   map_draw_dec2

    lea     $61ce.w,a0
    moveq   #0,d2
    move.b  (a0,d6.w),d2        ; oid
    move.w  d2,d5
    lsl.w   #2,d2               ; oid * 4
    movea.l $4bd10.l,a0
    adda.l  (a0,d2.w),a0
    lea     -16(a0),a0          ; 16-byte object name

    ; Copy 16 bytes into str_buf and patch Transporter '0'..'9' / Door Key 'A'..'J'
    lea     str_buf(pc),a1
    moveq   #15,d3
.cp_nm:
    move.b  (a0)+,(a1)+
    dbra    d3,.cp_nm
    clr.b   (a1)
    lea     str_buf(pc),a0
    cmpi.w  #64,d5
    blo.s   .chk_dk
    cmpi.w  #73,d5
    bhi.s   .drw_nm
    subi.w  #64,d5
    addi.b  #'0',d5
    move.b  d5,13(a0)
    bra.s   .drw_nm
.chk_dk:
    cmpi.w  #30,d5
    blo.s   .drw_nm
    cmpi.w  #39,d5
    bhi.s   .drw_nm
    subi.w  #30,d5
    addi.b  #'A',d5
    move.b  d5,12(a0)
.drw_nm:
    moveq   #38,d0
    bsr.w   map_draw_trimmed

    addi.w  #9,d1
    addq.w  #1,d6
    cmp.w   d7,d6
    blt.w   .inv_lp
    bra.s   .inv_hint

.inv_empty:
    lea     str_inv_empty(pc),a0
    moveq   #16,d0
    moveq   #30,d1
    moveq   #6,d4
    bsr.w   map_draw_str
.inv_hint:
    lea     str_tab_hint(pc),a0
    moveq   #12,d0
    moveq   #120,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    rts

; ---------------------------------------------------------------------------
; Tab 2: Benson Message Log (last 8 distinct messages)
; ---------------------------------------------------------------------------
draw_log_tab:
    moveq   #12,d0
    bsr.w   ovl_draw_tabs
    moveq   #12,d0
    moveq   #15,d1
    move.w  #296,d2
    moveq   #1,d3
    moveq   #6,d4
    bsr.w   map_fill_rect

    moveq   #0,d7
    move.b  benson_log_cnt(pc),d7
    beq.s   .lg_emp
    moveq   #0,d6
    moveq   #22,d1
.lg_lp:
    moveq   #8,d4
    tst.w   d6
    bne.s   .lg_c
    moveq   #14,d4
.lg_c:
    move.w  d6,d2
    lsl.w   #2,d2
    lea     benson_log(pc),a0
    movea.l (a0,d2.w),a0
    moveq   #12,d0
    bsr.w   map_draw_e4_str
    addi.w  #11,d1
    addq.w  #1,d6
    cmp.w   d7,d6
    blt.s   .lg_lp
    bra.s   .lg_hint
.lg_emp:
    lea     str_log_empty(pc),a0
    moveq   #16,d0
    moveq   #30,d1
    moveq   #6,d4
    bsr.w   map_draw_str
.lg_hint:
    lea     str_tab_hint(pc),a0
    moveq   #12,d0
    moveq   #120,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    rts

; ---------------------------------------------------------------------------
; Tab 3: Numbered Teleports / Transporters 0..9 (Planet, City/Island, Sector)
; ---------------------------------------------------------------------------
draw_tel_tab:
    moveq   #12,d0
    bsr.w   ovl_draw_tabs
    moveq   #12,d0
    moveq   #15,d1
    move.w  #296,d2
    moveq   #1,d3
    moveq   #6,d4
    bsr.w   map_fill_rect

    moveq   #0,d6               ; k = 0..9
    moveq   #21,d1              ; y (10 rows * 9px = 21..111)
.tel_lp:
    ; Highlight in orange (14) if discovered/visited, else white (8)
    moveq   #8,d4
    move.w  known_teleports(pc),d0
    btst    d6,d0
    beq.s   .tel_col
    moveq   #14,d4
.tel_col:
    ; Draw Transporter number ('0'..'9') at x=12
    move.w  d6,d0
    addi.b  #'0',d0
    move.b  d0,dec_buf
    clr.b   dec_buf+1
    lea     dec_buf(pc),a0
    moveq   #12,d0
    bsr.w   map_draw_str

    ; Live Transporter island_id = $6fa9 + (64+k)*4
    move.w  d6,d5
    addi.w  #64,d5
    lsl.w   #2,d5
    lea     $6fa9.w,a0
    moveq   #0,d7
    move.b  (a0,d5.w),d7        ; island_id (0 = carried/inactive)
    beq.w   .tel_carried
    cmpi.w  #63,d7
    bhi.w   .tel_carried

    ; Planet name from island_planet[d7] -> $0081dc + p*8 at x=26
    lea     island_planet(pc),a0
    moveq   #0,d0
    move.b  (a0,d7.w),d0
    cmpi.b  #30,d0
    bhs.s   .tel_unk_p
    lsl.w   #3,d0
    lea     $81dc.l,a0
    adda.w  d0,a0
    moveq   #8,d2
    moveq   #26,d0
    bsr.w   map_draw_fixed
.tel_unk_p:
    ; City / Island name at x=80 (20 chars)
    move.w  d7,d2
    bsr.w   get_island_name_ptr
    cmpa.w  #0,a0
    beq.s   .tel_coords
    moveq   #20,d2
    moveq   #80,d0
    bsr.w   map_draw_fixed

.tel_coords:
    ; Local sector XX-XX at x=212
    move.w  d7,d3
    add.w   d3,d3
    lea     island_x0(pc),a0
    move.w  (a0,d3.w),d0
    lea     $63a8.w,a0
    move.l  (a0,d5.w),d2
    swap    d2
    sub.w   d0,d2
    andi.w  #15,d2
    move.w  #212,d0
    bsr.w   map_draw_dec2
    lea     str_dash(pc),a0
    move.w  #224,d0
    bsr.w   map_draw_str
    lea     island_z0(pc),a0
    move.w  (a0,d3.w),d0
    lea     $6ba8.w,a0
    move.l  (a0,d5.w),d2
    swap    d2
    sub.w   d0,d2
    andi.w  #15,d2
    move.w  #230,d0
    bsr.w   map_draw_dec2
    bra.s   .tel_nx

.tel_carried:
    lea     str_carried(pc),a0
    moveq   #26,d0
    moveq   #9,d4
    bsr.w   map_draw_str

.tel_nx:
    addi.w  #9,d1
    addq.w  #1,d6
    cmpi.w  #10,d6
    blt.w   .tel_lp

    lea     str_tab_hint(pc),a0
    moveq   #12,d0
    moveq   #120,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    rts

; ---------------------------------------------------------------------------
; Helpers: Island Name & Landmark Lookup (from live $1e000 + $1e64c)
; ---------------------------------------------------------------------------
; get_island_name_ptr(d2.w = island_id) -> a0 = ptr to 20-char name (or 0)
get_island_name_ptr:
    movem.l d0-d2,-(sp)
    cmpi.w  #63,d2
    bhi.s   .gin_none
    lea     $1e000,a0
    adda.w  $1e64c.l,a0         ; island offset table base
    add.w   d2,d2
    move.w  (a0,d2.w),d0
    beq.s   .gin_none
    adda.w  d0,a0               ; start of island record
    addq.l  #2,a0               ; skip 2-byte header
.gin_rd:
    tst.b   (a0)+               ; skip road segments (3 bytes each) until 0
    beq.s   .gin_aft_rd
    addq.l  #2,a0
    bra.s   .gin_rd
.gin_aft_rd:
    addq.l  #8,a0               ; skip $7aee, $7aef, 6 palette bytes
    move.w  #1023,d1
.gin_sc:
    cmpi.b  #$ff,(a0)+
    bne.s   .gin_nx
    ; Verify next byte is printable ASCII (island name starts with letter)
    cmpi.b  #$41,(a0)
    blo.s   .gin_nx
    cmpi.b  #$5a,(a0)
    bls.s   .gin_ok
.gin_nx:
    dbra    d1,.gin_sc
.gin_none:
    suba.l  a0,a0
.gin_ok:
    movem.l (sp)+,d0-d2
    rts

; find_island_lmk(d2.w = island_id, d7.w = sid) -> a0 = ptr to 20-char lmk name (or 0)
find_island_lmk:
    movem.l d0-d1,-(sp)
    bsr.s   get_island_name_ptr
    cmpa.w  #0,a0
    beq.s   .fl_done
    lea     20(a0),a0           ; advance past 20-char island name to landmarks
    moveq   #31,d1
.fl_lp:
    move.b  (a0)+,d0
    beq.s   .fl_none
    cmpi.b  #$ff,d0
    beq.s   .fl_none
    ; Check valid ASCII landmark
    cmpi.b  #$20,(a0)
    blo.s   .fl_none
    cmp.b   d7,d0
    beq.s   .fl_done
    lea     20(a0),a0
    dbra    d1,.fl_lp
.fl_none:
    suba.l  a0,a0
.fl_done:
    movem.l (sp)+,d0-d1
    rts

; ---------------------------------------------------------------------------
; Graphics & Text Primitives (ST Low 4-plane interleaved on ovl_screen)
; ---------------------------------------------------------------------------
map_draw_hdg:
    movem.l d0-d4/a0,-(sp)
    move.w  d0,d3
    lea     str_hdg(pc),a0
    moveq   #8,d4
    bsr.w   map_draw_str
    move.w  $7ac2.w,d2
    addi.w  #$80,d2
    lsr.w   #8,d2
    andi.w  #3,d2
    lea     hdg_chars(pc),a0
    move.b  (a0,d2.w),dec_buf
    clr.b   dec_buf+1
    move.w  d3,d0
    addi.w  #24,d0
    lea     dec_buf(pc),a0
    moveq   #14,d4
    bsr.w   map_draw_str
    movem.l (sp)+,d0-d4/a0
    rts

; map_draw_fixed(d0.w=x, d1.w=y, a0=ptr, d2.w=len, d4.w=color)
map_draw_fixed:
    movem.l d2/a0-a1,-(sp)
    lea     e4_str_buf(pc),a1
    subq.w  #1,d2
.mdf_lp:
    move.b  (a0)+,(a1)+
    dbra    d2,.mdf_lp
    clr.b   (a1)
    lea     e4_str_buf(pc),a0
    bsr.w   map_draw_str
    movem.l (sp)+,d2/a0-a1
    rts

; map_draw_trimmed(d0.w=x, d1.w=y, a0=null-term str, d4.w=color)
map_draw_trimmed:
    movem.l a0,-(sp)
.mdt_sp:
    cmpi.b  #' ',(a0)
    bne.s   .mdt_go
    addq.l  #1,a0
    bra.s   .mdt_sp
.mdt_go:
    bsr.w   map_draw_str
    movem.l (sp)+,a0
    rts

; map_draw_e4_str(d0.w=x, d1.w=y, a0=benson msg ptr, d4.w=color)
map_draw_e4_str:
    movem.l d2-d3/d5/a0-a1,-(sp)
    lea     e4_str_buf(pc),a1
    moveq   #47,d2
    moveq   #0,d3
.e4_lp:
    move.b  (a0)+,d5
    beq.s   .e4_end
    cmpi.b  #$ff,d5
    beq.s   .e4_end
    cmpi.b  #$20,d5
    blo.s   .e4_lp
    cmpi.b  #$7e,d5
    bhi.s   .e4_lp
    cmpi.b  #' ',d5
    bne.s   .e4_ns
    tst.w   d3
    beq.s   .e4_lp
    bra.s   .e4_st
.e4_ns:
    moveq   #1,d3
    cmpi.b  #'a',d5
    blo.s   .e4_st
    cmpi.b  #'z',d5
    bhi.s   .e4_st
    subi.b  #$20,d5
.e4_st:
    move.b  d5,(a1)+
    dbra    d2,.e4_lp
.e4_end:
    clr.b   (a1)
    lea     e4_str_buf(pc),a0
    bsr.w   map_draw_str
    movem.l (sp)+,d2-d3/d5/a0-a1
    rts

; map_fill_rect(d0.w=x, d1.w=y, d2.w=w, d3.w=h, d4.w=color)
map_fill_rect:
    movem.l d0-d7/a0-a1,-(sp)
    subq.w  #1,d3
    bmi.s   .mfr_done
    mulu.w  #160,d1
    movea.l ovl_screen(pc),a0
    adda.l  d1,a0
.mfr_y:
    move.w  d0,d5
    move.w  d2,d6
    subq.w  #1,d6
.mfr_x:
    move.w  d5,d7
    lsr.w   #4,d7
    lsl.w   #3,d7
    lea     (a0,d7.w),a1
    move.w  d5,d7
    andi.w  #15,d7
    eori.w  #15,d7
    moveq   #1,d1
    lsl.w   d7,d1
    move.w  d1,d7
    not.w   d7
    btst    #0,d4
    beq.s   .p0c
    or.w    d1,(a1)
    bra.s   .p1
.p0c:
    and.w   d7,(a1)
.p1:
    btst    #1,d4
    beq.s   .p1c
    or.w    d1,2(a1)
    bra.s   .p2
.p1c:
    and.w   d7,2(a1)
.p2:
    btst    #2,d4
    beq.s   .p2c
    or.w    d1,4(a1)
    bra.s   .p3
.p2c:
    and.w   d7,4(a1)
.p3:
    btst    #3,d4
    beq.s   .p3c
    or.w    d1,6(a1)
    bra.s   .p3d
.p3c:
    and.w   d7,6(a1)
.p3d:
    addq.w  #1,d5
    dbra    d6,.mfr_x
    lea     160(a0),a0
    dbra    d3,.mfr_y
.mfr_done:
    movem.l (sp)+,d0-d7/a0-a1
    rts

; map_draw_box(d0.w=x, d1.w=y, d2.w=size, d4.w=color)
map_draw_box:
    movem.l d0-d3,-(sp)
    moveq   #1,d3
    bsr.w   map_fill_rect
    movem.l (sp),d0-d3
    add.w   d2,d1
    subq.w  #1,d1
    moveq   #1,d3
    bsr.w   map_fill_rect
    movem.l (sp),d0-d3
    move.w  d2,d3
    moveq   #1,d2
    bsr.w   map_fill_rect
    movem.l (sp),d0-d3
    add.w   d2,d0
    subq.w  #1,d0
    move.w  d2,d3
    moveq   #1,d2
    bsr.w   map_fill_rect
    movem.l (sp)+,d0-d3
    rts

; map_draw_str(d0.w=x, d1.w=y, a0=str, d4.w=color)
map_draw_str:
    movem.l d0-d7/a0-a3,-(sp)
.mds_ch:
    moveq   #0,d5
    move.b  (a0)+,d5
    beq.s   .mds_done
    cmpi.b  #$20,d5
    blo.s   .mds_sp
    cmpi.b  #$5d,d5
    bls.s   .mds_ok
.mds_sp:
    moveq   #$20,d5
.mds_ok:
    subi.w  #$20,d5
    mulu.w  #7,d5
    lea     map_font(pc),a2
    adda.w  d5,a2
    moveq   #6,d6
    move.w  d1,d7
.mds_rlp:
    move.b  (a2)+,d5
    moveq   #4,d3
    move.w  d0,-(sp)
.mds_clp:
    add.b   d5,d5
    bcc.s   .mds_nx
    movem.w d0-d3,-(sp)
    move.w  d7,d1
    moveq   #1,d2
    moveq   #1,d3
    bsr.w   map_fill_rect
    movem.w (sp)+,d0-d3
.mds_nx:
    addq.w  #1,d0
    dbra    d3,.mds_clp
    move.w  (sp)+,d0
    addq.w  #1,d7
    dbra    d6,.mds_rlp
    addq.w  #6,d0
    bra.s   .mds_ch
.mds_done:
    movem.l (sp)+,d0-d7/a0-a3
    rts

; map_draw_dec2(d0.w=x, d1.w=y, d2.w=val 0..99, d4.w=color)
map_draw_dec2:
    movem.l d2/a0,-(sp)
    andi.l  #$ffff,d2
    divu.w  #10,d2
    addi.b  #'0',d2
    move.b  d2,dec_buf
    swap    d2
    addi.b  #'0',d2
    move.b  d2,dec_buf+1
    clr.b   dec_buf+2
    lea     dec_buf(pc),a0
    bsr.w   map_draw_str
    movem.l (sp)+,d2/a0
    rts

; ---------------------------------------------------------------------------
; Palette, Strings & Font
; ---------------------------------------------------------------------------
    even
ovl_pal:
    dc.w    $0000,$0222,$0653,$0432,$0321,$0567,$0346,$0235
    dc.w    $0777,$0357,$0040,$0000,$0621,$0410,$0740,$0151
    dc.w    $ffff               ; < 0 -> skip Damocles horizon Timer B split!

tab_ptrs:
    dc.l    str_tab_map,str_tab_inv,str_tab_log,str_tab_tel

str_tab_map:        dc.b    "[M]MAP",0
str_tab_inv:        dc.b    "[I]INV",0
str_tab_log:        dc.b    "[H]LOG",0
str_tab_tel:        dc.b    "[T]TEL",0
str_sector:         dc.b    "SECTOR:",0
str_dash:           dc.b    "-",0
str_hdg:            dc.b    "HDG:",0
hdg_chars:          dc.b    "NWSE"
str_city_sec:       dc.b    "CITY SECTOR",0
str_open_ter:       dc.b    "OPEN TERRAIN",0
str_arrows:         dc.b    "ARROWS: INSPECT",0
str_close:          dc.b    "TAB:SWITCH ESC:CLOSE",0
str_in_space:       dc.b    "IN SPACE - GAMMA SYSTEM",0
str_space_sub:      dc.b    "LAND ON A PLANET FOR SURFACE MAP",0
str_on_foot:        dc.b    "ON FOOT",0
str_in_craft:       dc.b    "IN CRAFT",0
str_top_gt:         dc.b    ">",0
str_inv_empty:      dc.b    "NO ITEMS CARRIED",0
str_log_empty:      dc.b    "NO MESSAGES LOGGED",0
str_carried:        dc.b    "CARRIED IN INVENTORY",0
str_tab_hint:       dc.b    "TAB/M/I/H/T: SWITCH  ESC/SPACE: CLOSE",0
    even

    include "dam_font.inc"

; ---------------------------------------------------------------------------
; Mutable State & Viewport Save Buffer ($0c0000+)
; ---------------------------------------------------------------------------
    even
ovl_screen:         dc.l    0
benson_last_ptr:    dc.l    0
benson_log:         ds.l    8
map_cx:             dc.w    0
map_cy:             dc.w    0
known_teleports:    dc.w    0
ovl_open_req:       dc.b    0
ovl_tab:            dc.b    0
ovl_active:         dc.b    0
joy_hold_cnt:       dc.b    0
benson_log_cnt:     dc.b    0
tables_ready:       dc.b    0
    even
dec_buf:            ds.b    4
str_buf:            ds.b    20
e4_str_buf:         ds.b    52
island_planet:      ds.b    64
island_x0:          ds.w    64
island_z0:          ds.w    64
ovl_save_buf        equ     $0c8000
