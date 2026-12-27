; ===========================================================================
; Mercenary III: The Dion Crisis — Resident QoL Enhancement Overlay ($0c8000)
;   Tab 0 [M]: Live Planet & Island Map (roads, buildings, landmarks, route HL)
;   Tab 1 [I]: Inventory (carried items + ON FOOT / IN CRAFT status)
;   Tab 2 [H]: Benson Message Log (last 8 distinct messages)
;   Tab 3 [T]: Numbered Teleports / Transporters 0..9 (planet, city, sector)
;   Tab 4 [P]: Public Transport (Bus/Taxi routes + Airport/Spaceport routes)
; ===========================================================================

    org     $0c8000
    bra.w   m3_enh_init         ; $0c8000: boot init
    bra.w   stamp_title_credit  ; $0c8004: title screen credit

; ---------------------------------------------------------------------------
; Initialization ($0c8000 -> m3_enh_init): installs engine hooks and resumes at $05a306
; ---------------------------------------------------------------------------
m3_enh_init:
    movem.l d0-d7/a0-a6,-(sp)
    clr.w   $03fe.w             ; TOS 1.62 leaves <$0400 uninitialized; guard PP $0200 IKBD hook
    clr.b   tables_ready
    clr.b   ovl_active
    clr.b   ovl_open_req
    move.b  #$ff,ovl_key
    clr.b   ovl_joy
    clr.b   ovl_dirty
    clr.b   ovl_in_space
    clr.b   mouse_enabled
    clr.b   mouse_click_latch
    clr.b   benson_log_cnt
    clr.l   benson_last_ptr
    clr.w   known_teleports
    clr.l   trn_hl_ptr
    clr.w   trn_hl_iid
    clr.b   ap_active
    clr.b   ap_target_pid
    clr.b   ap_cut_req
    clr.b   mouse_pkt_state
    clr.b   mouse_btn
    clr.b   mouse_prev_btn
    clr.b   cursor_drawn
    clr.b   shift_held
    clr.b   qs_req
    clr.w   qs_toast_end
    clr.b   qs_toast_msg
    clr.b   qs_toast_slot

    ; Zero Quick Save slot headers ($0e0000, $0e2c00, $0e5800, $0e8400)
    clr.l   $0e0000
    clr.l   $0e2c00
    clr.l   $0e5800
    clr.l   $0e8400

    ; Zero per-island fog-of-war buffer ($0d6000, 64 * 32 = 2048 bytes)
    lea     visited_islands,a0
    move.w  #511,d0
.clr_vi:
    clr.l   (a0)+
    dbra    d0,.clr_vi

    ; 1. Install Hook 1: IKBD ISR ($0566c2: move.b $56727.l,d0 = 6 bytes -> jmp hook_ikbd_isr)
    move.w  #$4ef9,$566c2.l
    move.l  #hook_ikbd_isr,$566c4.l

    ; 2. Install Hook 2: VBL palette load ($0530ae: movea.l $72b0.w,a0; move.l (a0)+,(a1)+ = 6 bytes)
    move.w  #$4eb9,$530ae.l
    move.l  #hook_vbl_pal,$530b0.l

    ; 3. Install Hook 3: Main loop flip ($05a938: move.w a0,$72b2.w; move.b $42c01.l,d0 = 10 bytes)
    move.w  #$4eb9,$5a938.l
    move.l  #hook_main_flip,$5a93a.l
    move.w  #$4e71,$5a93e.l
    move.w  #$4e71,$5a940.l

    ; 4. Patch outdoor physics minimum clamp ($5a4d2: #4 -> #1 VBLs/frame)
    move.w  #1,$5a4d4.l         ; cmpi.w #1,d0
    move.w  #1,$5a4da.l         ; move.w #1,d0

    ; 5. Install Hook 4: VBL world tick & clock ($53114: tst.w $70bc.w; bne.b $53170 = 6 bytes)
    move.w  #$4ef9,$53114.l     ; jmp hook_vbl_tick
    move.l  #hook_vbl_tick,$53116.l

    ; 6. Install Hook 5: Frame sync ($5a952: wait VBL + indoors/space 4-VBL pace = 14 bytes)
    move.w  #$4eb9,$5a952.l     ; jsr hook_frame_sync
    move.l  #hook_frame_sync,$5a954.l
    move.w  #$4e71,$5a958.l
    move.w  #$4e71,$5a95a.l
    move.w  #$4e71,$5a95c.l
    move.w  #$4e71,$5a95e.l

    ; 7. Install Hook 6: Public transport tick ($5a506: jsr $518f0.l = 6 bytes)
    clr.w   trn_vbl_acc
    move.w  #$4eb9,$5a506.l     ; jsr hook_transport_tick
    move.l  #hook_transport_tick,$5a508.l

    ; 8. Install Hook 7: Space Autopilot ($5a864: bsr.w $58d86; bsr.w $59cf0 = 8 bytes)
    move.w  #$4eb9,$5a864.l
    move.l  #hook_space_autopilot,$5a866.l
    move.w  #$4e71,$5a86a.l

    ; Hardware-probe $ffff820d (STE/MegaSTE/TT/Falcon) and $ffff8400 (TT palette RAM)
    clr.b   tt_vbl_div
    clr.b   tt_fix_pending
    clr.b   has_vbaselow
    move.w  sr,d0
    ori.w   #$0700,sr
    move.l  $8.w,a0
    lea     .ptv_nvl(pc),a1
    move.l  a1,$8.w
    move.l  sp,a1
    tst.b   $ffff820d.w
    move.b  #1,has_vbaselow
.ptv_nvl:
    move.l  a1,sp
    lea     .ptv_ntt(pc),a1
    move.l  a1,$8.w
    move.l  sp,a1
    tst.w   $ffff8400.w
    move.b  #1,tt_fix_pending
.ptv_ntt:
    move.l  a1,sp
    move.l  a0,$8.w
    move.w  d0,sr

    ; Disable & flush 68030 Instruction Cache (polygon filler uses SMC at $500d0/$50118)
    ; Caught cleanly via Illegal Instruction ($10.w) on 68000 (ST/STE/Mega STE).
    move.w  sr,d0
    ori.w   #$0700,sr
    move.l  $10.w,a0
    lea     .no_030(pc),a1
    move.l  a1,$10.w
    move.l  sp,a1
    dc.w    $4e7a,$1002         ; movec cacr,d1
    andi.l  #$fffffffe,d1       ; clear EI (bit 0: disable I-cache, keep D-cache)
    ori.l   #$00000008,d1       ; set CI (bit 3: flush I-cache)
    dc.w    $4e7b,$1002         ; movec d1,cacr
.no_030:
    move.l  a1,sp
    move.l  a0,$10.w
    move.w  d0,sr

    movem.l (sp)+,d0-d7/a0-a6
    jmp     $0005a306.l

build_island_tables:
    movem.l d0-d7/a0-a4,-(sp)
    move.b  #1,tables_ready
    lea     island_planet(pc),a0
    moveq   #63,d0
.clr_ip:
    move.b  #$ff,(a0)+
    dbra    d0,.clr_ip

    movea.l $4bd1e.l,a2         ; Planet -> Islands table base ($063002)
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
; Hook 1: IKBD ISR ($0566c2) — Joystick + Relative Mouse + Shift + Key Press
; ---------------------------------------------------------------------------
hook_ikbd_isr:
    move.b  $56727.l,d0
    beq.s   .iki_chk_mouse
    tst.b   ovl_active
    beq.s   .iki_orig_joy
    cmpi.b  #$ff,d0             ; Joystick 1 ($FF) payload?
    bne.s   .iki_orig_joy
    move.b  $fffffc02.w,ovl_joy
    clr.b   $7056.w             ; isolate overlay joystick from ship/autopilot
    clr.b   $56727.l
    jmp     $000566da.l
.iki_orig_joy:
    jmp     $000566f6.l         ; existing joy0 ($FE) / joy1 ($FF) payload byte
.iki_chk_mouse:
    tst.b   mouse_pkt_state
    beq.s   .iki_new_byte
    cmpi.b  #2,mouse_pkt_state
    bne.s   .iki_mouse_dy
    move.b  $fffffc02.w,d0      ; relative dx.b
    ext.w   d0
    add.w   mouse_x(pc),d0
    bpl.s   .iki_x_hi
    moveq   #0,d0
    bra.s   .iki_x_ok
.iki_x_hi:
    cmpi.w  #319,d0
    ble.s   .iki_x_ok
    move.w  #319,d0
.iki_x_ok:
    move.w  d0,mouse_x
    move.b  #1,mouse_pkt_state
    jmp     $000566da.l
.iki_mouse_dy:
    move.b  $fffffc02.w,d0      ; relative dy.b
    ext.w   d0
    add.w   mouse_y(pc),d0
    bpl.s   .iki_y_hi
    moveq   #0,d0
    bra.s   .iki_y_ok
.iki_y_hi:
    cmpi.w  #135,d0
    ble.s   .iki_y_ok
    move.w  #135,d0
.iki_y_ok:
    move.w  d0,mouse_y
    clr.b   mouse_pkt_state
    jmp     $000566da.l
.iki_new_byte:
    move.b  $fffffc02.w,d0
    cmpi.b  #$fe,d0
    blo.s   .iki_chk_mhdr
    move.b  d0,$56727.l         ; joy0/joy1 header
    jmp     $000566da.l
.iki_chk_mhdr:
    cmpi.b  #$f8,d0
    blo.s   .iki_chk_brk
    andi.b  #3,d0               ; bit 1 = LMB, bit 0 = RMB
    move.b  d0,mouse_btn
    or.b    d0,mouse_click_latch
    move.b  #2,mouse_pkt_state
    jmp     $000566da.l
.iki_chk_brk:
    tst.b   d0
    bpl.s   .iki_make
    cmpi.b  #$aa,d0             ; Left Shift break
    bne.s   .iki_brk_rs
    bclr    #0,shift_held
    jmp     $000566da.l
.iki_brk_rs:
    cmpi.b  #$b6,d0             ; Right Shift break
    bne.s   .iki_brk_done
    bclr    #1,shift_held
.iki_brk_done:
    jmp     $000566da.l         ; key break (>= $80)
.iki_make:
    cmpi.b  #$2a,d0             ; Left Shift make
    bne.s   .iki_mk_rs
    bset    #0,shift_held
    jmp     $000566da.l
.iki_mk_rs:
    cmpi.b  #$36,d0             ; Right Shift make
    bne.s   .iki_mk_key
    bset    #1,shift_held
    jmp     $000566da.l
.iki_mk_key:
    bsr.s   hook_ikbd_key
    jmp     $000566da.l

; Send command byte d0.b to IKBD ACIA ($fffffc00/$fffffc02)
ikbd_send:
    btst.b  #1,$fffffc00.w
    beq.s   ikbd_send
    move.b  d0,$fffffc02.w
    rts

; d0.b = make scancode (< $80)
hook_ikbd_key:
    tst.b   ovl_active
    beq.s   .hk_closed
    move.b  d0,ovl_key          ; route key to live overlay without leaking to game
    rts
.hk_closed:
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
    bne.s   .hk_p
    move.b  #4,ovl_open_req
    rts
.hk_p:
    cmpi.b  #$19,d0             ; P -> Public Transport tab
    bne.s   .hk_k
    move.b  #5,ovl_open_req
    rts
.hk_k:
    cmpi.b  #$35,d0             ; '/' or '?' -> Controls tab (HELP $62 left native!)
    bne.s   .hk_qs_chk
    move.b  #6,ovl_open_req
    rts
.hk_qs_chk:
    tst.b   shift_held
    beq.s   .hk_ap_chk
    cmpi.b  #$3b,d0
    blo.s   .hk_ap_chk
    cmpi.b  #$42,d0             ; Shift+F1..F4 (save) / Shift+F5..F8 (load)
    bhi.s   .hk_ap_chk
    subi.b  #$3a,d0             ; 1..4 = save slot 0..3, 5..8 = load slot 0..3
    move.b  d0,qs_req
    rts
.hk_ap_chk:
    tst.b   ap_active
    beq.s   .store_key
    cmpi.b  #$1e,d0             ; A -> cancel autopilot & cut throttle
    bne.s   .hk_ap_spd
    clr.b   ap_active
    move.b  #1,ap_cut_req
    rts
.hk_ap_spd:
    cmpi.b  #$39,d0             ; Space -> cancel autopilot & pass through
    beq.s   .hk_ap_off
    cmpi.b  #$02,d0
    blo.s   .store_key
    cmpi.b  #$0b,d0             ; 1..9, 0 -> cancel autopilot & pass through
    bls.s   .hk_ap_off
    cmpi.b  #$3b,d0
    blo.s   .store_key
    cmpi.b  #$44,d0             ; F1..F10 -> cancel autopilot & pass through
    bhi.s   .store_key
.hk_ap_off:
    clr.b   ap_active
.store_key:
    move.b  d0,$56726.l
    rts

; ---------------------------------------------------------------------------
; Hook 2: VBL Palette Load ($0530ae)
; ---------------------------------------------------------------------------
hook_vbl_pal:
    clr.b   $fffffa1b.w         ; stop Timer B before VBL reloads TBDR
    tst.b   has_vbaselow
    beq.s   .vp_nvl
    clr.b   $ffff820d.w         ; keep vbaselow=0 ($068000/$078000)
.vp_nvl:
    tst.b   tt_fix_pending
    beq.s   .vp_ntt
    move.b  $ffff8262.w,d0
    andi.b  #7,d0
    beq.s   .vp_ntt
    clr.w   $ffff8262.w         ; keep TT Shifter in ST Low (320x200)
.vp_ntt:
    tst.b   ovl_active
    beq.s   .vp_orig
    lea     ovl_pal(pc),a0
    move.l  (a0)+,(a1)+
    rts
.vp_orig:
    movea.l $72b0.w,a0
    move.l  (a0)+,(a1)+
    rts

; ---------------------------------------------------------------------------
; Hook 4: VBL World Tick & Clock ($053114) — 60 Hz TT -> 50 Hz (skip 1 of 6)
; ---------------------------------------------------------------------------
hook_vbl_tick:
    tst.b   tt_fix_pending
    beq.s   .hvt_run
    addq.b  #1,tt_vbl_div
    cmpi.b  #6,tt_vbl_div
    blo.s   .hvt_run
    clr.b   tt_vbl_div
    jmp     $53170.l            ; skip 1 of 6 VBLs -> 50.000 Hz tick & clock
.hvt_run:
    tst.w   $70bc.w
    bne.s   .hvt_skip
    jmp     $5311a.l
.hvt_skip:
    jmp     $53170.l

; ---------------------------------------------------------------------------
; Hook 5: Main Loop Frame Sync ($05a952)
;   Outdoors ($7122 == 1): 1+ VBL (variable 1..8 VBL physics -> full 50 fps)
;   Indoors/Space: >= 4 VBLs (~12.5 fps) so movement isn't 4x fast
; ---------------------------------------------------------------------------
hook_frame_sync:
    move.w  $53096.l,d0
.hfs_w1:
    cmp.w   $53096.l,d0
    beq.s   .hfs_w1
    cmpi.w  #1,$7122.w
    beq.s   .hfs_done
.hfs_w4:
    move.w  $53096.l,d0
    sub.w   $5301c.l,d0
    cmpi.w  #4,d0
    blo.s   .hfs_w4
    move.w  $53096.l,d0
.hfs_done:
    rts

; ---------------------------------------------------------------------------
; Hook 6: Public Transport Tick ($05a506 -> $0518f0)
;   Paces taxis/buses/planes to 12.5 Hz (every 4 game-VBLs) on fast CPUs
;   while running every frame unchanged on 8 MHz ST (>= 4 VBLs/frame).
; ---------------------------------------------------------------------------
hook_transport_tick:
    move.w  $5301e.l,d0         ; elapsed game-VBLs since last frame
    cmpi.w  #1,d0
    bge.s   .htt_pos
    moveq   #1,d0
.htt_pos:
    cmpi.w  #8,d0
    ble.s   .htt_add
    moveq   #8,d0
.htt_add:
    add.w   trn_vbl_acc(pc),d0
    cmpi.w  #4,d0
    blo.s   .htt_skip
    subq.w  #4,d0
    cmpi.w  #4,d0
    blo.s   .htt_store
    moveq   #0,d0               ; cap backlog on slow ST frames
.htt_store:
    move.w  d0,trn_vbl_acc
    jmp     $518f0.l
.htt_skip:
    move.w  d0,trn_vbl_acc
    rts

; ---------------------------------------------------------------------------
; Hook 3: Main Loop Screen Flip ($05a938)
; ---------------------------------------------------------------------------
hook_main_flip:
    movem.l d0-d3/a0-a1,-(sp)
    tst.b   tables_ready
    bne.s   .tbl_ok
    bsr.w   build_island_tables
.tbl_ok:

    ; --- Passive Benson Message Logger (decoded ASCII at $05292c when $723a.w != 0) ---
    tst.w   $723a.w
    beq.w   .chk_tel_disc
    move.l  $7232.w,d0
    cmp.l   benson_last_ptr(pc),d0
    beq.w   .chk_tel_disc
    lea     $5292c.l,a0
    moveq   #47,d1
.bl_chk:
    move.b  (a0)+,d2
    beq.s   .chk_tel_disc
    cmpi.b  #$21,d2
    blo.s   .bl_nxt
    cmpi.b  #$7e,d2
    bls.s   .bl_ok
.bl_nxt:
    dbra    d1,.bl_chk
    bra.s   .chk_tel_disc
.bl_ok:
    move.l  d0,benson_last_ptr
    ; Compare with newest slot benson_log_bufs[0] to avoid duplicates
    lea     $5292c.l,a0
    lea     benson_log_bufs(pc),a1
    tst.b   benson_log_cnt
    beq.s   .bl_store
    moveq   #47,d1
.bl_cmp:
    move.b  (a0)+,d2
    cmp.b   (a1)+,d2
    bne.s   .bl_store
    tst.b   d2
    beq.s   .chk_tel_disc
    dbra    d1,.bl_cmp
    bra.s   .chk_tel_disc
.bl_store:
    ; Shift slots [0..6] -> [1..7] (52 bytes each = 13 longs)
    lea     benson_log_bufs+7*52(pc),a0
    lea     benson_log_bufs+8*52(pc),a1
    move.w  #(7*13)-1,d1
.bl_sh:
    move.l  -(a0),-(a1)
    dbra    d1,.bl_sh
    ; Copy up to 48 chars from $05292c into slot 0
    lea     $5292c.l,a0
    lea     benson_log_bufs(pc),a1
    moveq   #47,d1
.bl_cp:
    move.b  (a0)+,d2
    move.b  d2,(a1)+
    beq.s   .bl_cnt
    dbra    d1,.bl_cp
    clr.b   (a1)
.bl_cnt:
    cmpi.b  #8,benson_log_cnt
    bhs.s   .chk_tel_disc
    addq.b  #1,benson_log_cnt

    ; --- Passive Transporter Discovery & Per-Island Fog-of-War ---
.chk_tel_disc:
    tst.w   $713c.w             ; negative = in space
    bmi.s   .chk_qs_req
    cmpi.w  #$78,$713c.w        ; VOID?
    bhs.s   .chk_qs_req
    tst.l   $6f44.w             ; no active island?
    beq.s   .chk_qs_req
    move.w  $6fde.w,d1          ; current island_id
    beq.s   .chk_qs_req
    cmpi.w  #63,d1
    bhi.s   .chk_qs_req

    ; Must be on the ground to record visits (on foot/car/indoors $7122==1, or landed alt < $40)
    cmpi.w  #1,$7122.w
    beq.s   .td_on_ground
    cmpi.l  #$40,$70c6.w
    bhs.s   .chk_qs_req
.td_on_ground:

    ; Mark current sector visited in visited_islands[island_id * 32]
    move.l  $70c2.w,d0
    swap    d0
    andi.w  #15,d0              ; sx
    move.l  $70ca.w,d2
    swap    d2
    andi.w  #15,d2              ; sy
    lsl.w   #4,d2
    or.w    d2,d0               ; sid (0..255)
    move.w  d0,d2
    lsr.w   #3,d2
    andi.w  #7,d0
    move.w  d1,d3
    lsl.w   #5,d3               ; island_id * 32
    add.w   d3,d2
    lea     visited_islands,a0
    bset    d0,(a0,d2.w)

    moveq   #0,d2               ; k = 0..9
    lea     $641d+$100.w,a0     ; $641d(oid=64*4=$100)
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

    ; --- Quick Save / Quick Load Dispatch ($0e0000 + slot * $2c00) ---
.chk_qs_req:
    tst.b   ovl_active
    bne.w   .chk_ap_cleanup
    moveq   #0,d0
    move.b  qs_req(pc),d0
    beq.w   .chk_ap_cleanup
    clr.b   qs_req
    cmpi.b  #4,d0
    bhi.s   .do_qload

    ; Quick Save: d0 = 1..4 -> slot = d0 - 1
    subq.w  #1,d0
    move.w  d0,d1
    addi.b  #'1',d1
    move.b  d1,qs_toast_slot
    mulu.w  #$2c00,d0
    movea.l #$0e0000,a1
    adda.l  d0,a1
    move.l  #$51534156,(a1)+    ; "QSAV" magic
    move.w  known_teleports(pc),(a1)+
    clr.w   (a1)+
    lea     $6ff44.l,a0
    move.l  (a0)+,(a1)+
    move.l  (a0)+,(a1)+
    move.l  (a0)+,(a1)+
    move.l  (a0)+,(a1)+
    lea     $5550.w,a0          ; $2056 bytes = 4139 words
    move.w  #4138,d1
.qs_cp1:
    move.w  (a0)+,(a1)+
    dbra    d1,.qs_cp1
    lea     visited_islands,a0
    move.w  #511,d1
.qs_cp2:
    move.l  (a0)+,(a1)+
    dbra    d1,.qs_cp2
    move.b  #1,qs_toast_msg
    move.w  $53096.l,d0
    addi.w  #125,d0
    move.w  d0,qs_toast_end
    bra.w   .chk_ap_cleanup

.do_qload:
    ; Quick Load: d0 = 5..8 -> slot = d0 - 5
    subq.w  #5,d0
    move.w  d0,d1
    addi.b  #'1',d1
    move.b  d1,qs_toast_slot
    mulu.w  #$2c00,d0
    movea.l #$0e0000,a0
    adda.l  d0,a0
    cmpi.l  #$51534156,(a0)+    ; valid "QSAV" magic?
    beq.s   .ql_valid
    move.b  #3,qs_toast_msg
    move.w  $53096.l,d0
    addi.w  #100,d0
    move.w  d0,qs_toast_end
    bra.s   .chk_ap_cleanup
.ql_valid:
    move.w  (a0)+,known_teleports
    addq.l  #2,a0
    lea     $6ff44.l,a1
    move.l  (a0)+,(a1)+
    move.l  (a0)+,(a1)+
    move.l  (a0)+,(a1)+
    move.l  (a0)+,(a1)+
    lea     $5550.w,a1
    move.w  #4138,d1
.ql_cp1:
    move.w  (a0)+,(a1)+
    dbra    d1,.ql_cp1
    lea     visited_islands,a1
    move.w  #511,d1
.ql_cp2:
    move.l  (a0)+,(a1)+
    dbra    d1,.ql_cp2
    clr.b   ap_active
    clr.b   ap_cut_req
    clr.b   ovl_open_req
    clr.b   ovl_active
    move.b  #2,qs_toast_msg
    move.w  $53096.l,d0
    addi.w  #125,d0
    move.w  d0,qs_toast_end
    movem.l (sp)+,d0-d3/a0-a1
    addq.l  #4,sp               ; drop hook_main_flip return address
    jsr     $00005554.l
    jsr     $00059c2c.l
    jmp     $00059b6e.l

    ; --- Autopilot Arrival Cleanup (always active, even with overlay open) ---
.chk_ap_cleanup:
    tst.b   ap_active
    beq.s   .chk_ovl_open
    cmpi.w  #2,$7122.w          ; 2 = in space
    beq.s   .chk_ovl_open
    clr.b   ap_active
    move.l  #$ff001000,$7248.w

    ; --- Non-Blocking Tabbed Overlay Open / Step / Blit ---
.chk_ovl_open:
    tst.b   ovl_active
    bne.s   .run_ovl
    moveq   #0,d0
    move.b  ovl_open_req(pc),d0
    beq.s   .chk_ap_hud
    clr.b   ovl_open_req
    subq.b  #1,d0
    move.b  d0,ovl_tab
    bsr.w   ovl_open
.run_ovl:
    tst.b   ovl_active
    beq.s   .chk_ap_hud
    bsr.w   ovl_step
    tst.b   ovl_active
    beq.s   .chk_ap_hud
    bsr.w   ovl_blit_to_back
    bra.s   .mf_done

    ; --- Autopilot On-Screen Indicator ($42c00.l back buffer) ---
.chk_ap_hud:
    tst.b   ap_active
    beq.s   .chk_qs_toast
    bsr.w   draw_ap_indicator
.chk_qs_toast:
    tst.b   qs_toast_msg
    beq.s   .mf_done
    move.w  $53096.l,d0
    sub.w   qs_toast_end(pc),d0
    bmi.s   .draw_qst
    clr.b   qs_toast_msg
    bra.s   .mf_done
.draw_qst:
    bsr.w   draw_qs_toast
.mf_done:
    movem.l (sp)+,d0-d3/a0-a1
    ; Execute original instructions at $05a938..$05a941
    move.w  a0,$72b2.w
    move.b  $42c01.l,d0
    rts

; ---------------------------------------------------------------------------
; Non-Blocking Unified 6-Tab Overlay (M=Map, I=Inv, H=Log, T=Tel, P=Trans, ?=Keys)
; Renders into ovl_save_buf ($0d8000, 21760 bytes) and blits to $42c00.l
; each frame so the game continues running live underneath.
; ---------------------------------------------------------------------------
ovl_open:
    movem.l d0-d1,-(sp)
    move.b  #1,ovl_active
    move.l  #ovl_save_buf,ovl_screen
    move.b  #$ff,ovl_key
    clr.b   ovl_joy
    clr.b   $7056.w             ; clear live joystick while overlay opens
    clr.b   trn_sel
    clr.b   trn_col
    clr.b   trn_port_sel
    clr.b   inv_sel

    ; Init map cursor to current player local sector (from $70c2.l, $70ca.l)
    move.l  $70c2.w,d0
    swap    d0
    andi.w  #15,d0
    move.w  d0,map_cx
    move.l  $70ca.w,d0
    swap    d0
    andi.w  #15,d0
    move.w  d0,map_cy

    move.w  #160,mouse_x
    move.w  #50,mouse_y
    move.w  #160,cursor_x
    move.w  #50,cursor_y
    clr.b   mouse_btn
    clr.b   mouse_prev_btn
    clr.b   mouse_click_latch
    clr.b   cursor_drawn
    clr.b   mouse_pkt_state
    clr.b   mouse_enabled
    move.w  $53096.l,d0
    addq.w  #8,d0
    move.w  d0,joy_next_vbl

    bsr.w   is_in_space
    sne     d0
    andi.b  #1,d0
    move.b  d0,ovl_in_space
    beq.s   .oo_done
    moveq   #$08,d0             ; enable IKBD relative mouse reporting in space
    bsr.w   ikbd_send
    move.b  #1,mouse_enabled
.oo_done:
    move.b  #1,ovl_dirty
    movem.l (sp)+,d0-d1
    rts

ovl_close:
    movem.l d0,-(sp)
    bsr.w   cursor_hide
    tst.b   mouse_enabled
    beq.s   .oc_no_m
    moveq   #$12,d0             ; disable IKBD mouse reporting
    bsr.w   ikbd_send
    clr.b   mouse_enabled
.oc_no_m:
    clr.b   mouse_btn
    clr.b   mouse_prev_btn
    clr.b   mouse_click_latch
    clr.b   ovl_joy
    move.b  #$ff,ovl_key
    clr.b   ovl_active
    movem.l (sp)+,d0
    rts

ovl_step:
    movem.l d0-d7/a0-a6,-(sp)

    ; Detect live space <-> island transitions while overlay is open
    bsr.w   is_in_space
    sne     d0
    andi.b  #1,d0
    cmp.b   ovl_in_space(pc),d0
    beq.s   .os_chk_key
    move.b  d0,ovl_in_space
    beq.s   .os_to_isl
    tst.b   mouse_enabled
    bne.s   .os_sp_dirt
    moveq   #$08,d0
    bsr.w   ikbd_send
    move.b  #1,mouse_enabled
.os_sp_dirt:
    move.b  #1,ovl_dirty
    bra.s   .os_chk_key
.os_to_isl:
    bsr.w   cursor_hide
    tst.b   mouse_enabled
    beq.s   .os_isl_pos
    moveq   #$12,d0
    bsr.w   ikbd_send
    clr.b   mouse_enabled
.os_isl_pos:
    move.l  $70c2.w,d0
    swap    d0
    andi.w  #15,d0
    move.w  d0,map_cx
    move.l  $70ca.w,d0
    swap    d0
    andi.w  #15,d0
    move.w  d0,map_cy
    move.b  #1,ovl_dirty

.os_chk_key:
    move.b  ovl_key(pc),d0
    cmpi.b  #$ff,d0
    beq.w   .ov_mouse
    move.b  #$ff,ovl_key        ; consume key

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
    cmpi.b  #$19,d0             ; P
    beq.w   .tab_p
    cmpi.b  #$62,d0             ; HELP
    beq.w   .tab_k
    cmpi.b  #$35,d0             ; '/' or '?'
    beq.w   .tab_k

    cmpi.b  #4,ovl_tab          ; Transport tab keys
    beq.w   .trn_keys
    cmpi.b  #1,ovl_tab          ; Inventory tab keys
    beq.w   .inv_keys

    tst.b   ovl_tab             ; Arrows/WASD only on Map tab
    bne.w   .ov_joy
    cmpi.b  #$48,d0             ; Up
    beq.w   .mv_up
    cmpi.b  #$11,d0             ; W
    beq.w   .mv_up
    cmpi.b  #$1c,d0             ; Return (enter moons in space)
    beq.w   .sp_enter
    cmpi.b  #$0e,d0             ; Backspace (back to system in space)
    beq.w   .sp_back
    cmpi.b  #$50,d0             ; Down
    beq.w   .mv_dn
    cmpi.b  #$1f,d0             ; S
    beq.w   .mv_dn
    cmpi.b  #$4b,d0             ; Left
    beq.w   .mv_lt
    cmpi.b  #$1e,d0             ; A -> Autopilot in space, Left on island map
    beq.w   .key_a
    cmpi.b  #$22,d0             ; G -> Autopilot in space
    beq.w   .key_g
    cmpi.b  #$4d,d0             ; Right
    beq.w   .mv_rt
    cmpi.b  #$20,d0             ; D
    beq.w   .mv_rt
    bra.w   .ov_mouse

.key_a:
    bsr.w   is_in_space
    bne.w   .sp_autopilot
    bra.w   .mv_lt
.key_g:
    bsr.w   is_in_space
    bne.w   .sp_autopilot
    bra.w   .ov_mouse

.trn_keys:
    cmpi.b  #$48,d0             ; Up
    beq.s   .trn_up
    cmpi.b  #$11,d0             ; W
    beq.s   .trn_up
    cmpi.b  #$50,d0             ; Down
    beq.w   .trn_dn
    cmpi.b  #$1f,d0             ; S
    beq.w   .trn_dn
    cmpi.b  #$4b,d0             ; Left
    beq.s   .trn_lt
    cmpi.b  #$1e,d0             ; A
    beq.s   .trn_lt
    cmpi.b  #$4d,d0             ; Right
    beq.s   .trn_rt
    cmpi.b  #$20,d0             ; D
    beq.s   .trn_rt
    cmpi.b  #$1c,d0             ; Return -> highlight route or jump to port on Map
    beq.w   .trn_sel_ret
    cmpi.b  #$2e,d0             ; C -> clear route highlight
    beq.w   .trn_clr
    bra.w   .ov_joy
.trn_lt:
    tst.b   trn_cnt
    beq.w   .ovl_poll
    clr.b   trn_col
    bra.w   .ovl_redraw
.trn_rt:
    tst.b   trn_port_cnt
    beq.w   .ovl_poll
    move.b  #1,trn_col
    bra.w   .ovl_redraw
.trn_up:
    tst.b   trn_col
    bne.s   .trn_pup
    tst.b   trn_cnt
    beq.w   .ovl_poll
    tst.b   trn_sel
    bne.s   .tu_1
    move.b  trn_cnt(pc),trn_sel
.tu_1:
    subq.b  #1,trn_sel
    bra.w   .ovl_redraw
.trn_pup:
    tst.b   trn_port_cnt
    beq.w   .ovl_poll
    tst.b   trn_port_sel
    bne.s   .tpu_1
    move.b  trn_port_cnt(pc),trn_port_sel
.tpu_1:
    subq.b  #1,trn_port_sel
    bra.w   .ovl_redraw
.trn_dn:
    tst.b   trn_col
    bne.s   .trn_pdn
    tst.b   trn_cnt
    beq.w   .ovl_poll
    addq.b  #1,trn_sel
    move.b  trn_cnt(pc),d1
    cmp.b   trn_sel(pc),d1
    bhi.w   .ovl_redraw
    clr.b   trn_sel
    bra.w   .ovl_redraw
.trn_pdn:
    tst.b   trn_port_cnt
    beq.w   .ovl_poll
    addq.b  #1,trn_port_sel
    move.b  trn_port_cnt(pc),d1
    cmp.b   trn_port_sel(pc),d1
    bhi.w   .ovl_redraw
    clr.b   trn_port_sel
    bra.w   .ovl_redraw
.trn_sel_ret:
    tst.b   trn_col
    bne.s   .trn_port_ret
    tst.b   trn_cnt
    beq.w   .ovl_poll
    moveq   #0,d0
    move.b  trn_sel(pc),d0
    mulu.w  #12,d0
    lea     trn_routes(pc),a0
    adda.w  d0,a0
    move.l  (a0),trn_hl_ptr
    move.w  $6fde.w,trn_hl_iid
    move.b  4(a0),trn_hl_type
    move.b  5(a0),trn_hl_n0
    move.b  6(a0),trn_hl_n1
    clr.b   ovl_tab             ; switch to Map tab with route highlighted!
    bra.w   .ovl_redraw
.trn_port_ret:
    tst.b   trn_port_cnt
    beq.w   .ovl_poll
    moveq   #0,d0
    move.b  trn_port_sel(pc),d0
    lea     trn_port_sids(pc),a0
    moveq   #0,d1
    move.b  (a0,d0.w),d1
    cmpi.b  #$ff,d1
    beq.w   .ovl_poll
    move.w  d1,d0
    andi.w  #15,d0
    move.w  d0,map_cx
    lsr.w   #4,d1
    andi.w  #15,d1
    move.w  d1,map_cy
    clr.b   ovl_tab             ; switch to Map tab with cursor on port!
    bra.w   .ovl_redraw
.trn_clr:
    clr.l   trn_hl_ptr
    clr.w   trn_hl_iid
    bra.w   .ovl_redraw

.inv_keys:
    cmpi.b  #$48,d0             ; Up
    beq.s   .inv_up
    cmpi.b  #$11,d0             ; W
    beq.s   .inv_up
    cmpi.b  #$50,d0             ; Down
    beq.s   .inv_dn
    cmpi.b  #$1f,d0             ; S
    beq.s   .inv_dn
    cmpi.b  #$1c,d0             ; Return -> equip selected item (rotate to slot 0)
    beq.s   .inv_equip
    bra.w   .ov_joy
.inv_up:
    move.w  $563c.w,d1
    ble.w   .ovl_poll
    cmpi.w  #10,d1
    ble.s   .iu_ok
    moveq   #10,d1
.iu_ok:
    tst.b   inv_sel
    bne.s   .iu_1
    move.b  d1,inv_sel
.iu_1:
    subq.b  #1,inv_sel
    bra.w   .ovl_redraw
.inv_dn:
    move.w  $563c.w,d1
    ble.w   .ovl_poll
    cmpi.w  #10,d1
    ble.s   .id_ok
    moveq   #10,d1
.id_ok:
    addq.b  #1,inv_sel
    cmp.b   inv_sel(pc),d1
    bhi.w   .ovl_redraw
    clr.b   inv_sel
    bra.w   .ovl_redraw
.inv_equip:
    move.w  $563c.w,d2
    cmpi.w  #2,d2
    blt.w   .ovl_poll
    cmpi.w  #10,d2
    ble.s   .ie_cnt_ok
    moveq   #10,d2
.ie_cnt_ok:
    moveq   #0,d3
    move.b  inv_sel(pc),d3
    beq.w   .ovl_poll
    cmp.w   d2,d3
    bhs.w   .ovl_poll
    ; Rotate $563e[0..d2-1] left d3 times
    subq.w  #1,d3
.ie_rot_outer:
    lea     $563e.w,a0
    move.b  (a0),d0             ; save first item
    move.w  d2,d1
    subq.w  #2,d1               ; copy d2-1 bytes
.ie_rot_inner:
    move.b  1(a0),(a0)+
    dbra    d1,.ie_rot_inner
    move.b  d0,(a0)
    dbra    d3,.ie_rot_outer
    ; Update game HUD active inventory pointer ($4e390.l) and refresh counter ($4e394.w)
    moveq   #0,d0
    move.b  $563e.w,d0
    move.w  d0,d1
    add.w   d1,d1
    movea.l $4bd10.l,a0
    moveq   #0,d2
    move.w  (a0,d1.w),d2
    adda.l  d2,a0
    lea     -16(a0),a0
    move.l  a0,$4e390.l
    jsr     $0004e326.l         ; patch Transporter 0..9 / Door Key A..J char
    move.w  #16,$4e394.l        ; trigger HUD inventory box redraw
    clr.b   inv_sel
    bra.w   .ovl_redraw

.tab_next:
    addq.b  #1,ovl_tab
    cmpi.b  #6,ovl_tab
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
.tab_p:
    cmpi.b  #4,ovl_tab
    beq.w   .ovl_exit
    move.b  #4,ovl_tab
    bra.w   .ovl_redraw
.tab_k:
    cmpi.b  #5,ovl_tab
    beq.w   .ovl_exit
    move.b  #5,ovl_tab
    bra.w   .ovl_redraw

.ov_mouse:
    tst.b   ovl_tab
    bne.w   .ov_joy
    bsr.w   is_in_space
    beq.w   .ov_joy
    tst.b   cursor_drawn
    bne.s   .om_chk_mv
    bsr.w   cursor_show
.om_chk_mv:
    move.w  mouse_x(pc),d2
    move.w  mouse_y(pc),d3
    cmp.w   cursor_x(pc),d2
    bne.s   .om_moved
    cmp.w   cursor_y(pc),d3
    beq.s   .om_btn
.om_moved:
    bsr.w   cursor_hide
    move.w  d2,cursor_x
    move.w  d3,cursor_y
    bsr.w   space_hit_test
    tst.w   d0
    bmi.s   .om_show
    tst.b   space_mode
    bne.s   .om_hm
    cmp.b   space_sel(pc),d0
    beq.s   .om_show
    move.w  d0,-(sp)
    moveq   #0,d4
    bsr.w   draw_space_sel_box
    move.w  (sp)+,d0
    move.b  d0,space_sel
    moveq   #8,d4
    bsr.w   draw_space_sel_box
    bsr.w   draw_space_sel_info
    bra.s   .om_show
.om_hm:
    cmp.b   moon_sel(pc),d0
    beq.s   .om_show
    move.w  d0,-(sp)
    moveq   #0,d4
    bsr.w   draw_space_sel_box
    move.w  (sp)+,d0
    move.b  d0,moon_sel
    moveq   #8,d4
    bsr.w   draw_space_sel_box
    bsr.w   draw_space_sel_info
.om_show:
    bsr.w   cursor_show
.om_btn:
    move.b  mouse_btn(pc),d0
    or.b    mouse_click_latch(pc),d0
    clr.b   mouse_click_latch
    move.b  mouse_prev_btn(pc),d1
    move.b  mouse_btn(pc),mouse_prev_btn
    eor.b   d0,d1
    and.b   d0,d1               ; rising edges: bit 1 = LMB, bit 0 = RMB
    beq.w   .ov_joy
    btst    #1,d1               ; LMB click?
    beq.w   .om_rmb
    bsr.w   space_hit_test
    tst.w   d0
    bmi.s   .om_ui_click
    tst.b   space_mode
    bne.s   .om_clk_m
    move.b  d0,space_sel
    bra.w   .sp_autopilot
.om_clk_m:
    move.b  d0,moon_sel
    bra.w   .sp_autopilot
.om_ui_click:
    move.w  cursor_x(pc),d2
    move.w  cursor_y(pc),d3
    tst.b   space_mode
    bne.s   .om_ui_moons
    tst.b   ap_active
    beq.s   .om_ui_zoom
    cmpi.w  #184,d2
    blo.s   .om_ui_zoom
    cmpi.w  #308,d2
    bhi.s   .om_ui_zoom
    cmpi.w  #18,d3
    blo.s   .om_ui_zoom
    cmpi.w  #28,d3
    bhi.s   .om_ui_zoom
    clr.b   ap_active
    move.b  #1,ap_cut_req
    bra.w   .ovl_redraw
.om_ui_zoom:
    cmpi.w  #70,d2
    blo.s   .om_rmb_chk
    cmpi.w  #210,d2
    bhi.s   .om_rmb_chk
    cmpi.w  #78,d3
    blo.s   .om_rmb_chk
    cmpi.w  #90,d3
    bhi.s   .om_rmb_chk
    bra.w   .sp_enter
.om_ui_moons:
    cmpi.w  #250,d2
    blo.s   .om_ui_map_off
    cmpi.w  #308,d2
    bhi.s   .om_ui_map_off
    cmpi.w  #18,d3
    blo.s   .om_ui_map_off
    cmpi.w  #28,d3
    bhi.s   .om_ui_map_off
    bra.w   .sp_back
.om_ui_map_off:
    tst.b   ap_active
    beq.s   .om_rmb_chk
    cmpi.w  #140,d2
    blo.s   .om_rmb_chk
    cmpi.w  #248,d2
    bhi.s   .om_rmb_chk
    cmpi.w  #18,d3
    blo.s   .om_rmb_chk
    cmpi.w  #28,d3
    bhi.s   .om_rmb_chk
    clr.b   ap_active
    move.b  #1,ap_cut_req
    bra.w   .ovl_redraw
.om_rmb_chk:
    btst    #0,d1
    beq.s   .ov_joy
.om_rmb:
    tst.b   space_mode
    beq.w   .sp_enter
    bra.w   .sp_back

.ov_joy:
    move.b  ovl_joy(pc),d0
    bne.s   .j_act
    move.w  $53096.l,joy_next_vbl
    bra.w   .os_chk_live
.j_act:
    move.w  $53096.l,d1
    sub.w   joy_next_vbl(pc),d1
    bmi.w   .os_chk_live
    move.w  $53096.l,d1
    addq.w  #6,d1
    move.w  d1,joy_next_vbl
    btst    #7,d0
    bne.w   .ovl_exit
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
    bsr.w   is_in_space
    bne.w   .sp_enter
    moveq   #0,d0
    moveq   #-1,d1
    bsr.w   map_step_cursor
    bra.w   .ovl_poll
.mv_dn:
    bsr.w   is_in_space
    bne.w   .sp_back
    moveq   #0,d0
    moveq   #1,d1
    bsr.w   map_step_cursor
    bra.w   .ovl_poll
.mv_lt:
    bsr.w   is_in_space
    bne.w   .sp_lt
    moveq   #-1,d0
    moveq   #0,d1
    bsr.w   map_step_cursor
    bra.w   .ovl_poll
.mv_rt:
    bsr.w   is_in_space
    bne.w   .sp_rt
    moveq   #1,d0
    moveq   #0,d1
    bsr.w   map_step_cursor
    bra.w   .ovl_poll

.sp_enter:
    bsr.w   is_in_space
    beq.w   .ovl_poll
    tst.b   space_mode
    bne.s   .sp_autopilot
    moveq   #0,d0
    move.b  space_sel(pc),d0
    mulu.w  #12,d0
    lea     sys_bodies(pc),a0
    tst.b   3(a0,d0.w)          ; n_moons > 0?
    beq.s   .sp_autopilot
    move.b  #1,space_mode
    clr.b   moon_sel
    bra.w   .ovl_redraw
.sp_autopilot:
    cmpi.w  #2,$7122.w          ; only engage autopilot while actually in space
    bne.w   .ovl_poll
    moveq   #0,d0
    move.b  space_sel(pc),d0
    mulu.w  #12,d0
    lea     sys_bodies(pc),a0
    adda.w  d0,a0
    tst.b   space_mode
    beq.s   .spa_parent
    tst.b   moon_sel
    beq.s   .spa_parent
    moveq   #0,d1
    move.b  4(a0),d1
    add.b   moon_sel(pc),d1
    subq.w  #1,d1
    lsl.w   #3,d1
    lea     sys_moons(pc),a1
    move.b  (a1,d1.w),d0
    bra.s   .spa_set
.spa_parent:
    move.b  5(a0),d0
.spa_set:
    move.b  d0,d1
    bsr.w   is_body_dead
    beq.s   .spa_ok
    tst.b   space_mode
    bne.w   .ovl_poll
    tst.b   3(a0)               ; n_moons > 0 on destroyed parent?
    beq.w   .ovl_poll
    move.b  #1,space_mode
    clr.b   moon_sel
    bra.w   .ovl_redraw
.spa_ok:
    move.b  d1,ap_target_pid
    move.b  #1,ap_active
    clr.b   ap_cut_req
    bra.w   .ovl_exit
.sp_back:
    bsr.w   is_in_space
    beq.w   .ovl_poll
    tst.b   space_mode
    beq.w   .ovl_poll
    clr.b   space_mode
    bra.w   .ovl_redraw
.sp_lt:
    bsr.w   cursor_hide
    moveq   #0,d4
    bsr.w   draw_space_sel_box
    tst.b   space_mode
    bne.s   .sp_mlt
    tst.b   space_sel
    bne.s   .sp_l1
    move.b  #11,space_sel
.sp_l1:
    subq.b  #1,space_sel
    bra.s   .sp_upd
.sp_mlt:
    moveq   #0,d0
    move.b  space_sel(pc),d0
    mulu.w  #12,d0
    lea     sys_bodies(pc),a0
    move.b  3(a0,d0.w),d1       ; n_moons
    tst.b   moon_sel
    bne.s   .sp_ml1
    move.b  d1,moon_sel
    bra.s   .sp_upd
.sp_ml1:
    subq.b  #1,moon_sel
    bra.s   .sp_upd
.sp_rt:
    bsr.w   cursor_hide
    moveq   #0,d4
    bsr.w   draw_space_sel_box
    tst.b   space_mode
    bne.s   .sp_mrt
    addq.b  #1,space_sel
    cmpi.b  #11,space_sel
    blo.s   .sp_upd
    clr.b   space_sel
    bra.s   .sp_upd
.sp_mrt:
    moveq   #0,d0
    move.b  space_sel(pc),d0
    mulu.w  #12,d0
    lea     sys_bodies(pc),a0
    move.b  3(a0,d0.w),d1       ; n_moons
    addq.b  #1,moon_sel
    cmp.b   moon_sel(pc),d1
    bhs.s   .sp_upd
    clr.b   moon_sel
.sp_upd:
    moveq   #8,d4
    bsr.w   draw_space_sel_box
    bsr.w   draw_space_sel_info
    bsr.w   cursor_show
    bra.w   .ovl_poll

.ovl_redraw:
    move.b  #1,ovl_dirty
    bra.w   .os_chk_dirty

.ovl_poll:
.os_chk_live:
    tst.b   ovl_dirty
    bne.w   .os_chk_dirty
    moveq   #0,d0
    move.b  ovl_tab(pc),d0
    bne.s   .ocl_not_map
    tst.b   ovl_in_space
    beq.s   .ocl_isl
    bsr.w   calc_dead_mask
    cmp.l   ovl_dead_mask(pc),d0
    bne.w   .ocl_dirty
    move.b  ap_active(pc),d0
    cmp.b   ovl_last_ap(pc),d0
    bne.w   .ocl_dirty
    bra.w   .os_chk_dirty
.ocl_isl:
    move.w  $6fde.w,d0
    cmp.w   ovl_last_island(pc),d0
    bne.w   .ocl_dirty
    move.l  $70c2.w,d0
    swap    d0
    andi.w  #15,d0
    lsl.w   #8,d0
    move.l  $70ca.w,d1
    swap    d1
    andi.w  #15,d1
    or.w    d1,d0
    cmp.w   ovl_last_sec(pc),d0
    bne.s   .ocl_dirty
    move.w  $7156.w,d0
    addi.w  #$80,d0
    lsr.w   #8,d0
    andi.w  #3,d0
    cmp.w   ovl_last_hdg(pc),d0
    bne.s   .ocl_dirty
    bra.s   .os_chk_dirty
.ocl_not_map:
    cmpi.b  #1,d0
    bne.s   .ocl_not_inv
    move.w  $563c.w,d0
    tst.w   $7144.w
    bpl.s   .ocl_i1
    ori.w   #$8000,d0
.ocl_i1:
    cmp.w   ovl_last_inv(pc),d0
    bne.s   .ocl_dirty
    bra.s   .os_chk_dirty
.ocl_not_inv:
    cmpi.b  #2,d0
    bne.s   .ocl_not_log
    move.b  benson_log_cnt(pc),d0
    cmp.b   ovl_last_log_cnt(pc),d0
    bne.s   .ocl_dirty
    move.l  benson_last_ptr(pc),d0
    cmp.l   ovl_last_log_ptr(pc),d0
    bne.s   .ocl_dirty
    bra.s   .os_chk_dirty
.ocl_not_log:
    cmpi.b  #3,d0
    bne.s   .ocl_not_tel
    move.w  known_teleports(pc),d0
    cmp.w   ovl_last_tel(pc),d0
    bne.s   .ocl_dirty
    bra.s   .os_chk_dirty
.ocl_not_tel:
    cmpi.b  #4,d0
    bne.s   .os_chk_dirty
    move.w  $6fde.w,d0
    cmp.w   ovl_last_island(pc),d0
    beq.s   .os_chk_dirty
.ocl_dirty:
    move.b  #1,ovl_dirty

.os_chk_dirty:
    tst.b   ovl_dirty
    beq.s   .os_done
    bsr.s   ovl_redraw_buf
    bra.s   .os_done

.ovl_exit:
    bsr.w   ovl_close
.os_done:
    movem.l (sp)+,d0-d7/a0-a6
    rts

ovl_redraw_buf:
    bsr.w   cursor_hide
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
    cmpi.b  #3,d0
    beq.s   .rd_tel
    cmpi.b  #4,d0
    beq.s   .rd_trn
    bsr.w   draw_keys_tab
    bra.s   .rd_snap
.rd_map:
    bsr.w   draw_map_tab
    tst.b   ovl_in_space
    beq.s   .rd_snap
    bsr.w   cursor_show
    bra.s   .rd_snap
.rd_inv:
    bsr.w   draw_inv_tab
    bra.s   .rd_snap
.rd_log:
    bsr.w   draw_log_tab
    bra.s   .rd_snap
.rd_tel:
    bsr.w   draw_tel_tab
    bra.s   .rd_snap
.rd_trn:
    bsr.w   draw_trn_tab
.rd_snap:
    bsr.w   calc_dead_mask
    move.l  d0,ovl_dead_mask
    move.b  ap_active(pc),ovl_last_ap
    move.w  $6fde.w,ovl_last_island
    move.l  $70c2.w,d0
    swap    d0
    andi.w  #15,d0
    lsl.w   #8,d0
    move.l  $70ca.w,d1
    swap    d1
    andi.w  #15,d1
    or.w    d1,d0
    move.w  d0,ovl_last_sec
    move.w  $7156.w,d0
    addi.w  #$80,d0
    lsr.w   #8,d0
    andi.w  #3,d0
    move.w  d0,ovl_last_hdg
    move.w  $563c.w,d0
    tst.w   $7144.w
    bpl.s   .rds_i1
    ori.w   #$8000,d0
.rds_i1:
    move.w  d0,ovl_last_inv
    move.b  benson_log_cnt(pc),ovl_last_log_cnt
    move.l  benson_last_ptr(pc),ovl_last_log_ptr
    move.w  known_teleports(pc),ovl_last_tel
    clr.b   ovl_dirty
    rts

ovl_blit_to_back:
    movem.l d0-d7/a0-a6,-(sp)
    lea     ovl_save_buf,a0
    movea.l $42c00.l,a1
    move.w  #452,d7             ; 453 * 48 = 21744 bytes
.obb_lp:
    movem.l (a0)+,d0-d6/a2-a6
    movem.l d0-d6/a2-a6,(a1)
    lea     48(a1),a1
    dbra    d7,.obb_lp
    move.l  (a0)+,(a1)+         ; + 16 = 21760 bytes (320x136)
    move.l  (a0)+,(a1)+
    move.l  (a0)+,(a1)+
    move.l  (a0)+,(a1)+
    movem.l (sp)+,d0-d7/a0-a6
    rts

; ---------------------------------------------------------------------------
; Shared Tab Bar: MAP INV LOG TEL TRN KEY at (d0.w, 4), spacing=29px
; ---------------------------------------------------------------------------
ovl_draw_tabs:
    movem.l d0-d6/a0-a1,-(sp)
    move.w  d0,d5               ; base_x
    lea     tab_ptrs(pc),a1
    moveq   #0,d6               ; idx = 0..5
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
    moveq   #18,d2
    moveq   #1,d3
    moveq   #14,d4
    bsr.w   map_fill_rect
.dt_nx:
    addi.w  #29,d5
    addq.w  #1,d6
    cmpi.w  #6,d6
    blt.s   .dt_lp
    movem.l (sp)+,d0-d6/a0-a1
    rts

; ---------------------------------------------------------------------------
; Tab 0: Planet & Island Map
; ---------------------------------------------------------------------------
draw_map_tab:
    bsr.w   is_in_space
    bne.w   map_in_space

    ; Outer frame around 128x128 island map: (5,3) .. (134,132)
    moveq   #5,d0
    moveq   #3,d1
    move.w  #130,d2
    moveq   #5,d4
    bsr.w   map_draw_box

    ; Draw 16x16 island grid with per-island Fog-of-War
    move.w  $6fde.w,d0
    lsl.w   #5,d0
    lea     visited_islands,a4
    adda.w  d0,a4               ; a4 = 32-byte visited bitmap for current island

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

    ; Check visited bit in a4
    move.w  d7,d2
    lsr.w   #3,d2
    move.w  d7,d3
    andi.w  #7,d3
    btst    d3,(a4,d2.w)
    bne.s   .cell_vis

    ; Unvisited: subtle grey center pixel
    addq.w  #3,d0
    addq.w  #3,d1
    moveq   #1,d2
    moveq   #1,d3
    moveq   #1,d4
    bsr.w   map_fill_rect
    bra.s   .next_sx

.cell_vis:
    movem.w d0-d1,-(sp)
    moveq   #8,d2
    moveq   #8,d3
    moveq   #10,d4
    bsr.w   map_fill_rect

    ; Check roads at $1aac0 + sid*4 (bytes +1 = ew_end, +3 = ns_end)
    move.w  d7,d4
    lsl.w   #2,d4
    lea     $1aac0.l,a0
    tst.b   1(a0,d4.w)
    beq.s   .no_ew
    movem.w (sp),d0-d1
    addq.w  #3,d1
    moveq   #8,d2
    moveq   #2,d3
    moveq   #1,d4
    bsr.w   map_fill_rect
.no_ew:
    move.w  d7,d4
    lsl.w   #2,d4
    lea     $1aac0.l,a0
    tst.b   3(a0,d4.w)
    beq.s   .no_ns
    movem.w (sp),d0-d1
    addq.w  #3,d0
    moveq   #2,d2
    moveq   #8,d3
    moveq   #1,d4
    bsr.w   map_fill_rect
.no_ns:
    ; Check building at $4cf0 + sid*4
    move.w  d7,d4
    lsl.w   #2,d4
    lea     $4cf0.w,a0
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

.next_sx:
    addq.w  #1,d5
    cmpi.w  #16,d5
    blt.w   .sx_lp
    addq.w  #1,d6
    cmpi.w  #16,d6
    blt.w   .sy_lp

    ; Draw visited island landmarks (orange 4x4 squares)
    move.w  $6fde.w,d2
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
    move.w  d0,d2
    lsr.w   #3,d2
    move.w  d0,d3
    andi.w  #7,d3
    btst    d3,(a4,d2.w)
    beq.s   .lmk_skip
    move.w  d0,d1
    andi.w  #15,d0
    lsl.w   #3,d0
    addq.w  #8,d0
    lsr.w   #4,d1
    andi.w  #15,d1
    lsl.w   #3,d1
    addq.w  #6,d1
    moveq   #4,d2
    moveq   #4,d3
    moveq   #14,d4
    bsr.w   map_fill_rect
.lmk_skip:
    lea     20(a3),a3
    dbra    d6,.lmk_lp
.lmks_done:

    ; Highlight selected Bus/Taxi route if active on this island
    bsr.w   draw_map_route_hl

    ; Player sector (white inner 6x6 box)
    move.l  $70c2.w,d0
    swap    d0
    andi.w  #15,d0
    lsl.w   #3,d0
    addq.w  #7,d0
    move.l  $70ca.w,d1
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
    move.w  $6fde.w,d6          ; current island_id
    moveq   #0,d5               ; k = 0..9
.tp_pin_lp:
    move.w  d5,d4
    addi.w  #64,d4
    lsl.w   #2,d4               ; a0_off = (64+k)*4
    lea     $641d.w,a0
    cmp.b   (a0,d4.w),d6
    bne.s   .tp_pin_nx
    move.w  d6,d3
    add.w   d3,d3
    lea     island_x0(pc),a0
    move.w  (a0,d3.w),d0
    lea     $581c.w,a0
    move.l  (a0,d4.w),d1
    swap    d1
    sub.w   d0,d1
    andi.w  #15,d1
    lea     island_z0(pc),a0
    move.w  (a0,d3.w),d0
    lea     $601c.w,a0
    move.l  (a0,d4.w),d2
    swap    d2
    sub.w   d0,d2
    andi.w  #15,d2
    lsl.w   #3,d1
    addi.w  #9,d1
    lsl.w   #3,d2
    addq.w  #7,d2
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

    ; Planet name from $00796a + ($713c.w * 2)
    move.w  $713c.w,d0
    add.w   d0,d0
    lea     $796a.w,a0
    adda.w  d0,a0
    moveq   #8,d2
    move.w  #144,d0
    moveq   #18,d1
    moveq   #5,d4
    bsr.w   map_draw_fixed

    ; Island name
    move.w  $6fde.w,d2
    bsr.w   get_island_name_ptr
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

    ; Count explored sectors on current island
    movea.l a4,a0
    moveq   #0,d2
    moveq   #31,d3
.cnt_lp:
    move.b  (a0)+,d0
    moveq   #7,d1
.bit_lp:
    lsr.b   #1,d0
    bcc.s   .bit_0
    addq.w  #1,d2
.bit_0:
    dbra    d1,.bit_lp
    dbra    d3,.cnt_lp

    lea     str_explored(pc),a0
    move.w  #144,d0
    moveq   #54,d1
    moveq   #15,d4
    bsr.w   map_draw_str
    move.w  #204,d0
    moveq   #54,d1
    moveq   #15,d4
    bsr.w   map_draw_dec3
    lea     str_of256(pc),a0
    move.w  #222,d0
    moveq   #54,d1
    moveq   #15,d4
    bsr.w   map_draw_str

    ; Cursor landmark description (or UNEXPLORED if fogged) + route status + bearing
    bsr.w   draw_map_cursor_desc
    bsr.w   draw_map_route_status
    bsr.w   draw_map_bearing

    lea     str_arrows(pc),a0
    move.w  #144,d0
    moveq   #100,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    lea     str_close(pc),a0
    move.w  #144,d0
    moveq   #112,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    lea     str_credit(pc),a0
    move.w  #144,d0
    moveq   #124,d1
    moveq   #1,d4
    bsr.w   map_draw_str
    rts

; Draw selected Bus/Taxi route waypoints on the 16x16 map:
;   - bit 7 set ($80) on byte 1 = STOP (4x4 bright white square, color 8)
;   - bit 7 clear              = path (2x2 cyan dot, color 9)
draw_map_route_hl:
    movem.l d0-d7/a0,-(sp)
    move.l  trn_hl_ptr(pc),d0
    beq.s   .dmrh_done
    move.w  $6fde.w,d1
    cmp.w   trn_hl_iid(pc),d1
    bne.s   .dmrh_done
    movea.l d0,a0
    moveq   #79,d7              ; max 80 waypoints guard
.dmrh_lp:
    tst.w   (a0)
    bmi.s   .dmrh_done
    moveq   #0,d0
    move.b  (a0)+,d0
    andi.w  #15,d0              ; sx
    move.b  (a0)+,d5            ; raw y byte (bit 7 = stop flag)
    moveq   #0,d1
    move.b  d5,d1
    andi.w  #15,d1              ; sy
    lsl.w   #3,d0
    lsl.w   #3,d1
    btst    #7,d5
    bne.s   .dmrh_stop
    addq.w  #7,d0               ; 6 + sx*8 + 1? wait: center is 6 + sx*8 + 3 = +9
    addq.w  #2,d0               ; +9
    addq.w  #7,d1               ; 4 + sy*8 + 3 = +7
    moveq   #2,d2
    moveq   #2,d3
    moveq   #9,d4               ; cyan dot for path
    bra.s   .dmrh_drw
.dmrh_stop:
    addq.w  #8,d0               ; 6 + sx*8 + 2
    addq.w  #6,d1               ; 4 + sy*8 + 2
    moveq   #4,d2
    moveq   #4,d3
    moveq   #8,d4               ; bright white square for stop
.dmrh_drw:
    bsr.w   map_fill_rect
    dbra    d7,.dmrh_lp
.dmrh_done:
    movem.l (sp)+,d0-d7/a0
    rts

; Context-aware route status at (144, 80):
;   - Cursor on STOP:  "BUS XX STOP" / "TAXI STOP" (white 8)
;   - Cursor on PATH:  "BUS XX ROUTE" / "TAXI ROUTE" (cyan 9)
;   - Off route:       "SHOW:BUS XX" / "SHOW:TAXI" (dim blue 6)
draw_map_route_status:
    movem.l d0-d7/a0,-(sp)
    move.w  #144,d0
    moveq   #80,d1
    move.w  #172,d2
    moveq   #10,d3
    moveq   #0,d4
    bsr.w   map_fill_rect

    move.l  trn_hl_ptr(pc),d0
    beq.w   .dmrs_done
    move.w  $6fde.w,d1
    cmp.w   trn_hl_iid(pc),d1
    bne.w   .dmrs_done

    ; Scan waypoints for (map_cx, map_cy); d5 = -1 (none), 0 (path), 1 (stop)
    movea.l d0,a0
    moveq   #-1,d5
    move.w  map_cx(pc),d2
    move.w  map_cy(pc),d3
    moveq   #79,d7
.dmrs_sc:
    tst.w   (a0)
    bmi.s   .dmrs_got
    move.b  (a0)+,d0
    andi.w  #15,d0
    move.b  (a0)+,d6
    move.b  d6,d1
    andi.w  #15,d1
    cmp.w   d2,d0
    bne.s   .dmrs_nx
    cmp.w   d3,d1
    bne.s   .dmrs_nx
    btst    #7,d6
    bne.s   .dmrs_is_stop
    tst.w   d5
    bpl.s   .dmrs_nx
    moveq   #0,d5
    bra.s   .dmrs_nx
.dmrs_is_stop:
    moveq   #1,d5
    bra.s   .dmrs_got
.dmrs_nx:
    dbra    d7,.dmrs_sc

.dmrs_got:
    ; Pick color d4: 8 (stop), 9 (path), 6 (off-route legend)
    moveq   #6,d4
    tst.w   d5
    bmi.s   .dmrs_off
    beq.s   .dmrs_pcol
    moveq   #8,d4
    bra.s   .dmrs_on
.dmrs_pcol:
    moveq   #9,d4
.dmrs_on:
    move.w  #144,d0
    bra.s   .dmrs_name
.dmrs_off:
    lea     str_show_pfx(pc),a0
    move.w  #144,d0
    moveq   #80,d1
    bsr.w   map_draw_str
    move.w  #174,d0

.dmrs_name:
    cmpi.b  #1,trn_hl_type
    bne.s   .dmrs_taxi
    lea     str_bus_pfx(pc),a0
    moveq   #80,d1
    bsr.w   map_draw_str
    addi.w  #24,d0
    move.b  trn_hl_n0(pc),dec_buf
    move.b  trn_hl_n1(pc),dec_buf+1
    clr.b   dec_buf+2
    lea     dec_buf(pc),a0
    bsr.w   map_draw_str
    addi.w  #18,d0
    bra.s   .dmrs_sfx
.dmrs_taxi:
    lea     str_taxi_lbl(pc),a0
    moveq   #80,d1
    bsr.w   map_draw_str
    addi.w  #30,d0
.dmrs_sfx:
    tst.w   d5
    bmi.s   .dmrs_done
    beq.s   .dmrs_rte
    lea     str_stop_sfx(pc),a0
    bra.s   .dmrs_ps
.dmrs_rte:
    lea     str_rte_sfx(pc),a0
.dmrs_ps:
    moveq   #80,d1
    bsr.w   map_draw_str
.dmrs_done:
    movem.l (sp)+,d0-d7/a0
    rts

; Redraw only the old & new cursor cells + sector coords/description (instant!)
map_step_cursor:
    movem.l d0-d7/a0-a4,-(sp)
    move.w  d0,d6
    move.w  d1,d7
    move.w  $6fde.w,d0
    lsl.w   #5,d0
    lea     visited_islands,a4
    adda.w  d0,a4

    move.w  map_cx(pc),d5
    move.w  map_cy(pc),d4
    move.w  d6,-(sp)
    move.w  d4,d6
    bsr.w   draw_map_cell
    move.w  (sp)+,d6
    bsr.w   draw_map_route_hl

    add.w   d6,map_cx
    andi.w  #15,map_cx
    add.w   d7,map_cy
    andi.w  #15,map_cy

    move.w  map_cx(pc),d0
    lsl.w   #3,d0
    addq.w  #6,d0
    move.w  map_cy(pc),d1
    lsl.w   #3,d1
    addq.w  #4,d1
    moveq   #8,d2
    moveq   #14,d4
    bsr.w   map_draw_box

    movea.l ovl_screen(pc),a0
    adda.w  #42*160+96,a0
    moveq   #7,d0
.clr_sec:
    clr.l   (a0)
    clr.l   4(a0)
    clr.l   8(a0)
    clr.l   12(a0)
    lea     160(a0),a0
    dbra    d0,.clr_sec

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

    movea.l ovl_screen(pc),a0
    adda.w  #68*160+72,a0
    moveq   #7,d1
.clr_desc:
    moveq   #21,d0
    movea.l a0,a1
.clr_d1:
    clr.l   (a1)+
    dbra    d0,.clr_d1
    lea     160(a0),a0
    dbra    d1,.clr_desc

    bsr.w   draw_map_cursor_desc
    bsr.w   draw_map_route_status
    bsr.w   draw_map_bearing
    movem.l (sp)+,d0-d7/a0-a4
    rts

draw_map_cursor_desc:
    move.w  map_cy(pc),d7
    lsl.w   #4,d7
    or.w    map_cx(pc),d7
    move.w  d7,d2
    lsr.w   #3,d2
    move.w  d7,d3
    andi.w  #7,d3
    btst    d3,(a4,d2.w)
    bne.s   .cur_vis
    lea     str_unexp(pc),a0
    moveq   #6,d4
    bra.s   .cur_lbl
.cur_vis:
    move.w  $6fde.w,d2
    bsr.w   find_island_lmk
    cmpa.w  #0,a0
    beq.s   .cur_no_lmk
    moveq   #20,d2
    move.w  #144,d0
    moveq   #68,d1
    moveq   #14,d4
    bsr.w   map_draw_fixed
    rts
.cur_no_lmk:
    move.w  d7,d4
    lsl.w   #2,d4
    lea     $4cf0.w,a0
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
    moveq   #68,d1
    bsr.w   map_draw_str
    rts

draw_map_cell:
    movem.l d0-d7/a0-a3,-(sp)
    move.w  d6,d7
    lsl.w   #4,d7
    or.w    d5,d7
    move.w  d5,d0
    lsl.w   #3,d0
    addq.w  #6,d0
    move.w  d6,d1
    lsl.w   #3,d1
    addq.w  #4,d1
    movem.w d0-d1,-(sp)

    moveq   #8,d2
    moveq   #8,d3
    moveq   #0,d4
    bsr.w   map_fill_rect

    move.w  d7,d2
    lsr.w   #3,d2
    move.w  d7,d3
    andi.w  #7,d3
    btst    d3,(a4,d2.w)
    bne.s   .dmc_vis
    movem.w (sp),d0-d1
    addq.w  #3,d0
    addq.w  #3,d1
    moveq   #1,d2
    moveq   #1,d3
    moveq   #1,d4
    bsr.w   map_fill_rect
    bra.w   .dmc_hl
.dmc_vis:
    movem.w (sp),d0-d1
    moveq   #8,d2
    moveq   #8,d3
    moveq   #10,d4
    bsr.w   map_fill_rect
    move.w  d7,d4
    lsl.w   #2,d4
    lea     $1aac0.l,a0
    tst.b   1(a0,d4.w)
    beq.s   .dmc_ns
    movem.w (sp),d0-d1
    addq.w  #3,d1
    moveq   #8,d2
    moveq   #2,d3
    moveq   #1,d4
    bsr.w   map_fill_rect
.dmc_ns:
    move.w  d7,d4
    lsl.w   #2,d4
    lea     $1aac0.l,a0
    tst.b   3(a0,d4.w)
    beq.s   .dmc_bld
    movem.w (sp),d0-d1
    addq.w  #3,d0
    moveq   #2,d2
    moveq   #8,d3
    moveq   #1,d4
    bsr.w   map_fill_rect
.dmc_bld:
    move.w  d7,d4
    lsl.w   #2,d4
    lea     $4cf0.w,a0
    tst.l   (a0,d4.w)
    beq.s   .dmc_lmk
    movem.w (sp),d0-d1
    addq.w  #2,d0
    addq.w  #2,d1
    moveq   #4,d2
    moveq   #4,d3
    moveq   #2,d4
    bsr.w   map_fill_rect
.dmc_lmk:
    move.w  $6fde.w,d2
    bsr.w   find_island_lmk
    cmpa.w  #0,a0
    beq.s   .dmc_hl
    movem.w (sp),d0-d1
    addq.w  #2,d0
    addq.w  #2,d1
    moveq   #4,d2
    moveq   #4,d3
    moveq   #14,d4
    bsr.w   map_fill_rect
.dmc_hl:
    ; Check if this cell (d5, d6) is on the active route highlight
    move.l  trn_hl_ptr(pc),d0
    beq.s   .dmc_tp
    move.w  $6fde.w,d1
    cmp.w   trn_hl_iid(pc),d1
    bne.s   .dmc_tp
    movea.l d0,a0
    moveq   #79,d3
.dmc_hl_lp:
    tst.w   (a0)
    bmi.s   .dmc_tp
    move.b  (a0)+,d0
    andi.w  #15,d0
    move.b  (a0)+,d1
    andi.w  #15,d1
    cmp.w   d5,d0
    bne.s   .dmc_hl_nx
    cmp.w   d6,d1
    bne.s   .dmc_hl_nx
    movem.w (sp),d0-d1
    addq.w  #2,d0
    addq.w  #2,d1
    moveq   #4,d2
    moveq   #4,d3
    moveq   #9,d4
    bsr.w   map_fill_rect
    bra.s   .dmc_tp
.dmc_hl_nx:
    dbra    d3,.dmc_hl_lp
.dmc_tp:
    move.w  $6fde.w,d4
    moveq   #0,d3
.dmc_tplp:
    move.w  d3,d2
    addi.w  #64,d2
    lsl.w   #2,d2
    lea     $641d.w,a0
    cmp.b   (a0,d2.w),d4
    bne.s   .dmc_tpnx
    move.w  d4,d0
    add.w   d0,d0
    lea     island_x0(pc),a0
    move.w  (a0,d0.w),d1
    lea     $581c.w,a0
    move.l  (a0,d2.w),d0
    swap    d0
    sub.w   d1,d0
    andi.w  #15,d0
    cmp.w   d5,d0
    bne.s   .dmc_tpnx
    move.w  d4,d0
    add.w   d0,d0
    lea     island_z0(pc),a0
    move.w  (a0,d0.w),d1
    lea     $601c.w,a0
    move.l  (a0,d2.w),d0
    swap    d0
    sub.w   d1,d0
    andi.w  #15,d0
    cmp.w   d6,d0
    bne.s   .dmc_tpnx
    movem.w (sp),d0-d1
    addq.w  #3,d0
    addq.w  #3,d1
    moveq   #2,d2
    moveq   #2,d3
    moveq   #9,d4
    bsr.w   map_fill_rect
    bra.w   .dmc_plr
.dmc_tpnx:
    addq.w  #1,d3
    cmpi.w  #10,d3
    blt.s   .dmc_tplp
.dmc_plr:
    move.l  $70c2.w,d0
    swap    d0
    andi.w  #15,d0
    cmp.w   d5,d0
    bne.s   .dmc_done
    move.l  $70ca.w,d0
    swap    d0
    andi.w  #15,d0
    cmp.w   d6,d0
    bne.s   .dmc_done
    movem.w (sp),d0-d1
    addq.w  #1,d0
    addq.w  #1,d1
    moveq   #6,d2
    moveq   #8,d4
    bsr.w   map_draw_box
.dmc_done:
    addq.l  #4,sp
    movem.l (sp)+,d0-d7/a0-a3
    rts

map_in_space:
    moveq   #12,d0
    bsr.w   ovl_draw_tabs
    moveq   #12,d0
    moveq   #15,d1
    move.w  #296,d2
    moveq   #1,d3
    moveq   #6,d4
    bsr.w   map_fill_rect

    tst.b   space_mode
    bne.w   .sp_moons_view

    lea     str_gamma_hdr(pc),a0
    moveq   #12,d0
    moveq   #20,d1
    moveq   #5,d4
    bsr.w   map_draw_str

    tst.b   ap_active
    beq.s   .sb_no_ap
    lea     str_ap_short(pc),a0
    move.w  #186,d0
    moveq   #20,d1
    moveq   #15,d4
    bsr.w   map_draw_str
    moveq   #0,d0
    move.b  ap_target_pid(pc),d0
    lsl.w   #3,d0
    lea     $796a.w,a0
    adda.w  d0,a0
    moveq   #8,d2
    move.w  #204,d0
    moveq   #20,d1
    moveq   #14,d4
    bsr.w   map_draw_fixed
    lea     str_ap_off(pc),a0
    move.w  #258,d0
    moveq   #20,d1
    moveq   #12,d4
    bsr.w   map_draw_str
.sb_no_ap:

    lea     sys_bodies(pc),a3
    moveq   #0,d6
.sb_lp:
    moveq   #0,d0
    move.b  (a3),d0
    add.w   d0,d0
    moveq   #50,d1
    move.w  d0,d5
    move.b  5(a3),d0            ; planet_id
    bsr.w   is_body_dead
    beq.s   .sb_alive
    move.w  d5,d0
    bsr.w   draw_destroyed_mark
    bra.s   .sb_nx
.sb_alive:
    move.w  d5,d0
    moveq   #0,d2
    move.b  1(a3),d2
    moveq   #0,d4
    move.b  2(a3),d4
    bsr.w   map_fill_circle
.sb_nx:
    lea     12(a3),a3
    addq.w  #1,d6
    cmpi.w  #11,d6
    blt.s   .sb_lp
    moveq   #8,d4
    bsr.w   draw_space_sel_box
    bsr.w   draw_space_sel_info

    lea     str_sp_sys_hint(pc),a0
    moveq   #12,d0
    moveq   #120,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    rts

.sp_moons_view:
    tst.b   ap_active
    beq.s   .sm_no_ap
    lea     str_ap_short(pc),a0
    move.w  #140,d0
    moveq   #20,d1
    moveq   #15,d4
    bsr.w   map_draw_str
    moveq   #0,d0
    move.b  ap_target_pid(pc),d0
    lsl.w   #3,d0
    lea     $796a.w,a0
    adda.w  d0,a0
    moveq   #8,d2
    move.w  #158,d0
    moveq   #20,d1
    moveq   #14,d4
    bsr.w   map_draw_fixed
    lea     str_ap_off(pc),a0
    move.w  #210,d0
    moveq   #20,d1
    moveq   #12,d4
    bsr.w   map_draw_str
.sm_no_ap:
    lea     str_back_btn(pc),a0
    move.w  #264,d0
    moveq   #20,d1
    moveq   #6,d4
    bsr.w   map_draw_str

    moveq   #0,d0
    move.b  space_sel(pc),d0
    mulu.w  #12,d0
    lea     sys_bodies(pc),a3
    adda.w  d0,a3

    move.b  5(a3),d0
    bsr.w   is_body_dead
    beq.s   .sm_p_alive
    moveq   #44,d0
    moveq   #50,d1
    bsr.w   draw_destroyed_mark
    bra.s   .sm_moons
.sm_p_alive:
    moveq   #44,d0
    moveq   #50,d1
    moveq   #16,d2
    moveq   #0,d4
    move.b  2(a3),d4
    bsr.w   map_fill_circle

.sm_moons:
    moveq   #0,d5
    move.b  3(a3),d5
    moveq   #0,d0
    move.b  4(a3),d0
    lsl.w   #3,d0
    lea     sys_moons(pc),a4
    adda.w  d0,a4
    moveq   #0,d6
    moveq   #104,d3
.sm_lp:
    move.b  (a4),d0             ; moon planet_id
    bsr.w   is_body_dead
    beq.s   .sm_m_alive
    move.w  d3,d0
    moveq   #50,d1
    bsr.w   draw_destroyed_mark
    bra.s   .sm_m_nx
.sm_m_alive:
    move.w  d3,d0
    moveq   #50,d1
    moveq   #0,d2
    move.b  1(a4),d2
    moveq   #0,d4
    move.b  2(a4),d4
    bsr.w   map_fill_circle
.sm_m_nx:
    addi.w  #44,d3
    addq.l  #8,a4
    addq.w  #1,d6
    cmp.w   d5,d6
    blt.s   .sm_lp

    moveq   #8,d4
    bsr.w   draw_space_sel_box
    bsr.w   draw_space_sel_info

    lea     str_sp_moon_hint(pc),a0
    moveq   #12,d0
    moveq   #120,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    rts

; ---------------------------------------------------------------------------
; Space Map Mouse Hit-Testing & Software Cursor
; ---------------------------------------------------------------------------
space_hit_test:
    movem.l d1-d6/a3-a4,-(sp)
    move.w  cursor_x(pc),d2
    move.w  cursor_y(pc),d3
    tst.b   space_mode
    bne.s   .sht_moons

    lea     sys_bodies(pc),a3
    moveq   #0,d6
.sht_slp:
    moveq   #0,d0
    move.b  (a3),d0
    add.w   d0,d0
    moveq   #0,d1
    move.b  1(a3),d1
    move.w  d1,d4
    addq.w  #3,d4
    cmpi.w  #9,d4
    bge.s   .sht_rx
    moveq   #9,d4
.sht_rx:
    move.w  d2,d5
    sub.w   d0,d5
    bpl.s   .sht_ax
    neg.w   d5
.sht_ax:
    cmp.w   d4,d5
    bgt.s   .sht_snx
    move.w  d1,d4
    addq.w  #4,d4
    cmpi.w  #12,d4
    bge.s   .sht_ry
    moveq   #12,d4
.sht_ry:
    move.w  d3,d5
    subi.w  #50,d5
    bpl.s   .sht_ay
    neg.w   d5
.sht_ay:
    cmp.w   d4,d5
    bgt.s   .sht_snx
    move.w  d6,d0
    bra.w   .sht_done
.sht_snx:
    lea     12(a3),a3
    addq.w  #1,d6
    cmpi.w  #11,d6
    blt.s   .sht_slp
    moveq   #-1,d0
    bra.w   .sht_done

.sht_moons:
    move.w  d2,d5
    subi.w  #44,d5
    bpl.s   .sht_pax
    neg.w   d5
.sht_pax:
    cmpi.w  #20,d5
    bgt.s   .sht_m_chk
    move.w  d3,d5
    subi.w  #50,d5
    bpl.s   .sht_pay
    neg.w   d5
.sht_pay:
    cmpi.w  #20,d5
    bgt.s   .sht_m_chk
    moveq   #0,d0
    bra.w   .sht_done
.sht_m_chk:
    moveq   #0,d0
    move.b  space_sel(pc),d0
    mulu.w  #12,d0
    lea     sys_bodies(pc),a3
    adda.w  d0,a3
    moveq   #0,d6
    move.b  3(a3),d6
    beq.s   .sht_none
    moveq   #0,d0
    move.b  4(a3),d0
    lsl.w   #3,d0
    lea     sys_moons(pc),a4
    adda.w  d0,a4
    moveq   #1,d4
    moveq   #104,d0
.sht_mlp:
    moveq   #0,d1
    move.b  1(a4),d1
    addq.w  #4,d1
    cmpi.w  #14,d1
    bge.s   .sht_mr
    moveq   #14,d1
.sht_mr:
    move.w  d2,d5
    sub.w   d0,d5
    bpl.s   .sht_max
    neg.w   d5
.sht_max:
    cmp.w   d1,d5
    bgt.s   .sht_mnx
    move.w  d3,d5
    subi.w  #50,d5
    bpl.s   .sht_may
    neg.w   d5
.sht_may:
    cmp.w   d1,d5
    bgt.s   .sht_mnx
    move.w  d4,d0
    bra.s   .sht_done
.sht_mnx:
    addi.w  #44,d0
    addq.l  #8,a4
    addq.w  #1,d4
    cmp.w   d6,d4
    ble.s   .sht_mlp
.sht_none:
    moveq   #-1,d0
.sht_done:
    movem.l (sp)+,d1-d6/a3-a4
    rts

cursor_show:
    movem.l d0-d6/a0-a2,-(sp)
    tst.b   cursor_drawn
    bne.w   .cs_done
    move.w  cursor_x(pc),d0
    move.w  cursor_y(pc),d1
    move.w  d0,d2
    lsr.w   #4,d2
    lsl.w   #3,d2
    cmpi.w  #152,d2
    bls.s   .cs_xok
    move.w  #152,d2
.cs_xok:
    move.w  d1,d3
    mulu.w  #160,d3
    add.w   d2,d3
    movea.l ovl_screen(pc),a0
    adda.w  d3,a0
    lea     cursor_bg_buf(pc),a1
    moveq   #7,d4
    move.w  d1,d5
.cs_save:
    cmpi.w  #136,d5
    bhs.s   .cs_draw
    move.l  (a0),(a1)+
    move.l  4(a0),(a1)+
    move.l  8(a0),(a1)+
    move.l  12(a0),(a1)+
    lea     160(a0),a0
    addq.w  #1,d5
    dbra    d4,.cs_save
.cs_draw:
    lea     cursor_mask_bg(pc),a2
    moveq   #0,d4
    bsr.s   .cs_blit_mask
    lea     cursor_mask_fg(pc),a2
    moveq   #8,d4
    bsr.s   .cs_blit_mask
    move.b  #1,cursor_drawn
.cs_done:
    movem.l (sp)+,d0-d6/a0-a2
    rts

.cs_blit_mask:
    move.w  cursor_x(pc),d5
    move.w  cursor_y(pc),d6
    moveq   #6,d3
.cbm_row:
    cmpi.w  #136,d6
    bhs.s   .cbm_done
    move.b  (a2)+,d2
    moveq   #6,d7
    move.w  d5,d0
.cbm_col:
    add.b   d2,d2
    bcc.s   .cbm_nx
    cmpi.w  #320,d0
    bhs.s   .cbm_nx
    movem.w d2-d3,-(sp)
    move.w  d6,d1
    moveq   #1,d2
    moveq   #1,d3
    bsr.w   map_fill_rect
    movem.w (sp)+,d2-d3
.cbm_nx:
    addq.w  #1,d0
    dbra    d7,.cbm_col
    addq.w  #1,d6
    dbra    d3,.cbm_row
.cbm_done:
    rts

cursor_hide:
    movem.l d0-d5/a0-a1,-(sp)
    tst.b   cursor_drawn
    beq.s   .ch_done
    move.w  cursor_x(pc),d0
    move.w  cursor_y(pc),d1
    move.w  d0,d2
    lsr.w   #4,d2
    lsl.w   #3,d2
    cmpi.w  #152,d2
    bls.s   .ch_xok
    move.w  #152,d2
.ch_xok:
    move.w  d1,d3
    mulu.w  #160,d3
    add.w   d2,d3
    movea.l ovl_screen(pc),a0
    adda.w  d3,a0
    lea     cursor_bg_buf(pc),a1
    moveq   #7,d4
    move.w  d1,d5
.ch_rest:
    cmpi.w  #136,d5
    bhs.s   .ch_clr
    move.l  (a1)+,(a0)
    move.l  (a1)+,4(a0)
    move.l  (a1)+,8(a0)
    move.l  (a1)+,12(a0)
    lea     160(a0),a0
    addq.w  #1,d5
    dbra    d4,.ch_rest
.ch_clr:
    clr.b   cursor_drawn
.ch_done:
    movem.l (sp)+,d0-d5/a0-a1
    rts

cursor_mask_bg:
    dc.b    %11000000
    dc.b    %11100000
    dc.b    %11110000
    dc.b    %11111000
    dc.b    %11111100
    dc.b    %11110000
    dc.b    %10110000
cursor_mask_fg:
    dc.b    %10000000
    dc.b    %11000000
    dc.b    %11100000
    dc.b    %11110000
    dc.b    %11111000
    dc.b    %11000000
    dc.b    %00000000
    even

; ---------------------------------------------------------------------------
; Hook 7: Space Autopilot Controller ($05a864, replaces bsr $58d86; bsr $59cf0)
; ---------------------------------------------------------------------------
hook_space_autopilot:
    jsr     $00058d86.l         ; original space flight physics
    tst.b   ap_cut_req
    beq.s   .hsa_chk
    clr.b   ap_cut_req
    move.l  #$ff001000,$7248.w
.hsa_chk:
    tst.b   ap_active
    beq.w   .hsa_ret
    move.b  $7056.w,d0
    andi.b  #$8f,d0
    beq.s   .hsa_no_joy
    clr.b   ap_active
    bra.w   .hsa_ret
.hsa_no_joy:
    tst.w   $70a2.w             ; escape/crash sequence?
    bne.w   .hsa_ret
    movem.l d0-d7/a0,-(sp)
    moveq   #0,d0
    move.b  ap_target_pid(pc),d0
    lsl.w   #2,d0
    movea.w d0,a0
    tst.l   $56da(a0)           ; target destroyed (Y < 0)?
    bpl.s   .hsa_alive
    clr.b   ap_active
    move.l  #$ff001000,$7248.w
    bra.w   .hsa_done
.hsa_alive:
    move.l  $5350(a0),d1
    sub.l   $702a.w,d1          ; dx = planet_X - player_X
    move.l  $56da(a0),d2
    sub.l   $702e.w,d2          ; dy = planet_Y - player_Y
    move.l  $53d0(a0),d3
    sub.l   $7032.w,d3          ; dz = planet_Z - player_Z

    move.l  d1,d4
    bpl.s   .ha_x
    neg.l   d4
.ha_x:
    move.l  d2,d5
    bpl.s   .ha_y
    neg.l   d5
.ha_y:
    cmp.l   d4,d5
    ble.s   .ha_xy
    move.l  d5,d4
.ha_xy:
    move.l  d3,d5
    bpl.s   .ha_z
    neg.l   d5
.ha_z:
    cmp.l   d4,d5
    ble.s   .ha_max
    move.l  d5,d4
.ha_max:
    tst.b   ap_target_pid
    bne.s   .ha_scale
    cmpi.l  #36000,d4
    bge.s   .ha_scale
    clr.b   ap_active
    move.l  #$ff001000,$7248.w
    bra.w   .hsa_done

.ha_scale:
    cmpi.l  #2047,d4
    ble.s   .ha_scaled
    asr.l   #1,d1
    asr.l   #1,d2
    asr.l   #1,d3
    lsr.l   #1,d4
    bra.s   .ha_scale
.ha_scaled:
    move.w  d1,d0
    neg.w   d0
    move.w  d3,d4
    neg.w   d4
    movem.w d1-d3,-(sp)
    move.w  d4,d1
    bsr.w   atan2_1024
    move.w  d0,d6               ; target_yaw (0..1023)
    movem.w (sp)+,d1-d3

    move.w  d1,d4
    bpl.s   .hz_ax
    neg.w   d4
.hz_ax:
    move.w  d3,d5
    bpl.s   .hz_az
    neg.w   d5
.hz_az:
    cmp.w   d5,d4
    bge.s   .hz_ord
    exg     d4,d5
.hz_ord:
    lsr.w   #1,d5
    add.w   d5,d4
    bne.s   .hz_ok
    moveq   #1,d4
.hz_ok:
    move.w  d2,d0
    move.w  d4,d1
    bsr.w   atan2_1024
    cmpi.w  #512,d0
    blt.s   .hp_pos
    subi.w  #1024,d0
.hp_pos:
    move.w  #$200,d7
    sub.w   d0,d7
    cmpi.w  #$140,d7
    bge.s   .hp_hi
    move.w  #$140,d7
    bra.s   .hp_ok
.hp_hi:
    cmpi.w  #$2c0,d7
    ble.s   .hp_ok
    move.w  #$2c0,d7
.hp_ok:
    sub.w   $7156.w,d6          ; err_yaw
    andi.w  #$3ff,d6
    cmpi.w  #512,d6
    blt.s   .yw_sg
    subi.w  #1024,d6
.yw_sg:
    move.w  d6,d4
    cmpi.w  #12,d6
    ble.s   .yw_lo
    moveq   #12,d6
    bra.s   .yw_ap
.yw_lo:
    cmpi.w  #-12,d6
    bge.s   .yw_ap
    moveq   #-12,d6
.yw_ap:
    add.w   $7156.w,d6
    andi.w  #$3ff,d6
    move.w  d6,$7156.w

    sub.w   $7154.w,d7          ; err_pitch
    move.w  d7,d5
    cmpi.w  #8,d7
    ble.s   .pt_lo
    moveq   #8,d7
    bra.s   .pt_ap
.pt_lo:
    cmpi.w  #-8,d7
    bge.s   .pt_ap
    moveq   #-8,d7
.pt_ap:
    add.w   $7154.w,d7
    andi.w  #$3ff,d7
    move.w  d7,$7154.w

    move.l  #$ff001000,$7000.w
    move.l  #$ff001000,$7004.w

    tst.w   d4
    bpl.s   .th_ay
    neg.w   d4
.th_ay:
    cmpi.w  #64,d4
    bgt.s   .th_wait
    tst.w   d5
    bpl.s   .th_ap
    neg.w   d5
.th_ap:
    cmpi.w  #48,d5
    bgt.s   .th_wait
    move.l  #$000d1000,$7248.w
    bra.s   .hsa_done
.th_wait:
    move.l  #$ff001000,$7248.w
.hsa_done:
    movem.l (sp)+,d0-d7/a0
.hsa_ret:
    jmp     $00059cf0.l         ; copy ship angles/pos to camera

atan2_1024:
    movem.l d1-d5/a0,-(sp)
    move.w  d0,d2
    move.w  d1,d3
    move.w  d2,d4
    bpl.s   .at_ax
    neg.w   d4
.at_ax:
    move.w  d3,d5
    bpl.s   .at_ay
    neg.w   d5
.at_ay:
    move.w  d4,d0
    or.w    d5,d0
    beq.s   .at_done
    cmp.w   d4,d5
    blo.s   .at_xdom
    move.w  d4,d0
    lsl.w   #4,d0
    move.w  d5,d1
    lsr.w   #1,d1
    add.w   d1,d0
    ext.l   d0
    divu.w  d5,d0
    cmpi.w  #16,d0
    bls.s   .at_lk1
    moveq   #16,d0
.at_lk1:
    lea     atan_1024_tbl(pc),a0
    move.b  (a0,d0.w),d0
    andi.w  #$ff,d0
    bra.s   .at_quad
.at_xdom:
    move.w  d5,d0
    lsl.w   #4,d0
    move.w  d4,d1
    lsr.w   #1,d1
    add.w   d1,d0
    ext.l   d0
    divu.w  d4,d0
    cmpi.w  #16,d0
    bls.s   .at_lk2
    moveq   #16,d0
.at_lk2:
    lea     atan_1024_tbl(pc),a0
    move.b  (a0,d0.w),d0
    andi.w  #$ff,d0
    move.w  #256,d1
    sub.w   d0,d1
    move.w  d1,d0
.at_quad:
    tst.w   d2
    bmi.s   .at_w
    tst.w   d3
    bpl.s   .at_done
    move.w  #512,d1
    sub.w   d0,d1
    move.w  d1,d0
    bra.s   .at_done
.at_w:
    tst.w   d3
    bmi.s   .at_sw
    move.w  #1024,d1
    sub.w   d0,d1
    andi.w  #$3ff,d1
    move.w  d1,d0
    bra.s   .at_done
.at_sw:
    addi.w  #512,d0
.at_done:
    movem.l (sp)+,d1-d5/a0
    rts

atan_1024_tbl:
    dc.b    0,10,20,30,40,49,58,67,75,83,91,98,105,111,117,123,128
    even

; ---------------------------------------------------------------------------
; On-Screen Autopilot Indicator & Quick Save/Load Toast ($42c00.l back buffer)
; ---------------------------------------------------------------------------
draw_ap_indicator:
    movem.l d0-d4/a0,-(sp)
    move.l  ovl_screen(pc),-(sp)
    move.l  $42c00.l,ovl_screen

    moveq   #6,d0
    moveq   #3,d1
    move.w  #308,d2
    moveq   #11,d3
    moveq   #0,d4
    bsr.w   map_fill_rect

    moveq   #6,d0
    moveq   #3,d1
    move.w  #308,d2
    moveq   #1,d3
    moveq   #13,d4
    bsr.w   map_fill_rect
    moveq   #6,d0
    moveq   #13,d1
    move.w  #308,d2
    moveq   #1,d3
    moveq   #13,d4
    bsr.w   map_fill_rect

    moveq   #15,d4
    btst    #4,$53097.l
    beq.s   .dai_sq
    moveq   #14,d4
.dai_sq:
    moveq   #10,d0
    moveq   #6,d1
    moveq   #5,d2
    moveq   #5,d3
    bsr.w   map_fill_rect

    lea     str_ap_hud(pc),a0
    moveq   #19,d0
    moveq   #5,d1
    moveq   #15,d4
    bsr.w   map_draw_str

    moveq   #0,d0
    move.b  ap_target_pid(pc),d0
    lsl.w   #3,d0
    lea     $796a.w,a0
    adda.w  d0,a0
    moveq   #8,d2
    moveq   #85,d0
    moveq   #5,d1
    moveq   #15,d4
    bsr.w   map_draw_fixed

    lea     str_ap_cancel(pc),a0
    move.w  #244,d0
    moveq   #5,d1
    moveq   #13,d4
    bsr.w   map_draw_str

    move.l  (sp)+,ovl_screen
    movem.l (sp)+,d0-d4/a0
    rts

draw_qs_toast:
    movem.l d0-d7/a0-a1,-(sp)
    moveq   #15,d4
    moveq   #0,d5
    movea.l $72b0.w,a0
    cmpa.w  #0,a0
    beq.s   .dqt_pal_ok
    moveq   #-1,d6
    move.w  #$7fff,d7
    moveq   #0,d3
.dqt_pal:
    move.w  (a0)+,d0
    move.w  d0,d1
    andi.w  #7,d1
    move.w  d0,d2
    lsr.w   #4,d2
    andi.w  #7,d2
    add.w   d2,d1
    lsr.w   #8,d0
    andi.w  #7,d0
    add.w   d0,d1
    cmp.w   d6,d1
    ble.s   .dqt_nb
    move.w  d1,d6
    move.w  d3,d4
.dqt_nb:
    cmp.w   d7,d1
    bge.s   .dqt_nd
    move.w  d1,d7
    move.w  d3,d5
.dqt_nd:
    addq.w  #1,d3
    cmpi.w  #16,d3
    blt.s   .dqt_pal

.dqt_pal_ok:
    move.l  ovl_screen(pc),-(sp)
    move.l  $42c00.l,ovl_screen

    move.w  d4,-(sp)
    moveq   #84,d0
    moveq   #121,d1
    move.w  #152,d2
    moveq   #11,d3
    move.w  d5,d4
    bsr.w   map_fill_rect
    move.w  (sp)+,d4

    lea     str_qs_saved(pc),a0
    move.w  #106,d0
    cmpi.b  #1,qs_toast_msg
    beq.s   .dqt_cp
    lea     str_qs_loaded(pc),a0
    move.w  #103,d0
    cmpi.b  #2,qs_toast_msg
    beq.s   .dqt_cp
    lea     str_qs_empty(pc),a0
    move.w  #124,d0
.dqt_cp:
    lea     str_buf(pc),a1
.dqt_lp:
    move.b  (a0)+,d1
    cmpi.b  #'#',d1
    bne.s   .dqt_st
    move.b  qs_toast_slot(pc),d1
.dqt_st:
    move.b  d1,(a1)+
    bne.s   .dqt_lp

    lea     str_buf(pc),a0
    moveq   #123,d1
    bsr.w   map_draw_str

    move.l  (sp)+,ovl_screen
    movem.l (sp)+,d0-d7/a0-a1
    rts

draw_space_sel_box:
    movem.l d0-d4/a3-a4,-(sp)
    moveq   #0,d0
    move.b  space_sel(pc),d0
    mulu.w  #12,d0
    lea     sys_bodies(pc),a3
    adda.w  d0,a3
    tst.b   space_mode
    bne.s   .dsb_moon
    moveq   #0,d0
    move.b  (a3),d0
    add.w   d0,d0
    moveq   #50,d1
    moveq   #0,d2
    move.b  1(a3),d2
    bra.s   .dsb_box
.dsb_moon:
    tst.b   moon_sel
    bne.s   .dsb_m1
    moveq   #44,d0
    moveq   #50,d1
    moveq   #16,d2
    bra.s   .dsb_box
.dsb_m1:
    moveq   #0,d3
    move.b  moon_sel(pc),d3
    subq.w  #1,d3
    moveq   #0,d0
    move.b  4(a3),d0
    add.w   d3,d0
    lsl.w   #3,d0
    lea     sys_moons(pc),a4
    adda.w  d0,a4
    mulu.w  #44,d3
    addi.w  #104,d3
    move.w  d3,d0
    moveq   #50,d1
    moveq   #0,d2
    move.b  1(a4),d2
.dsb_box:
    move.w  d2,d3
    addq.w  #3,d3
    sub.w   d3,d0
    sub.w   d3,d1
    add.w   d3,d3
    move.w  d3,d2
    bsr.w   map_draw_box
    movem.l (sp)+,d0-d4/a3-a4
    rts

draw_space_sel_info:
    movem.l d0-d4/a0-a1/a3-a4,-(sp)
    movea.l ovl_screen(pc),a0
    adda.w  #80*160,a0
    move.w  #(26*40)-1,d0
    moveq   #0,d1
.clr_sp_inf:
    move.l  d1,(a0)+
    dbra    d0,.clr_sp_inf

    moveq   #0,d0
    move.b  space_sel(pc),d0
    mulu.w  #12,d0
    lea     sys_bodies(pc),a3
    adda.w  d0,a3
    tst.b   space_mode
    bne.s   .dsi_moon

    moveq   #0,d0
    move.b  5(a3),d0
    bsr.w   is_body_dead
    move.w  d0,d5               ; d5 = 1 if destroyed, 0 if alive
    moveq   #14,d4
    tst.w   d5
    beq.s   .dsi_sncol
    moveq   #12,d4              ; red name if destroyed
.dsi_sncol:
    moveq   #0,d0
    move.b  5(a3),d0
    lsl.w   #3,d0
    lea     $796a.w,a0
    adda.w  d0,a0
    moveq   #8,d2
    moveq   #12,d0
    moveq   #82,d1
    bsr.w   map_draw_fixed

    moveq   #0,d2
    move.b  3(a3),d2
    beq.s   .dsi_sdesc
    moveq   #72,d0
    moveq   #82,d1
    moveq   #5,d4
    bsr.w   map_draw_dec2
    lea     str_moons_lbl(pc),a0
    moveq   #86,d0
    moveq   #82,d1
    moveq   #5,d4
    bsr.w   map_draw_str
.dsi_sdesc:
    movea.l 8(a3),a0
    bra.s   .dsi_desc

.dsi_moon:
    tst.b   moon_sel
    bne.s   .dsi_m1
    moveq   #0,d0
    move.b  5(a3),d0
    bsr.w   is_body_dead
    move.w  d0,d5
    moveq   #14,d4
    tst.w   d5
    beq.s   .dsi_pncol
    moveq   #12,d4
.dsi_pncol:
    moveq   #0,d0
    move.b  5(a3),d0
    lsl.w   #3,d0
    lea     $796a.w,a0
    adda.w  d0,a0
    moveq   #8,d2
    moveq   #12,d0
    moveq   #82,d1
    bsr.w   map_draw_fixed
    movea.l 8(a3),a0
    bra.s   .dsi_desc
.dsi_m1:
    moveq   #0,d0
    move.b  4(a3),d0
    add.b   moon_sel(pc),d0
    subq.w  #1,d0
    lsl.w   #3,d0
    lea     sys_moons(pc),a4
    adda.w  d0,a4
    moveq   #0,d0
    move.b  (a4),d0
    bsr.w   is_body_dead
    move.w  d0,d5
    moveq   #14,d4
    tst.w   d5
    beq.s   .dsi_mncol
    moveq   #12,d4
.dsi_mncol:
    moveq   #0,d0
    move.b  (a4),d0
    lsl.w   #3,d0
    lea     $796a.w,a0
    adda.w  d0,a0
    moveq   #8,d2
    moveq   #12,d0
    moveq   #82,d1
    bsr.w   map_draw_fixed
    movea.l 4(a4),a0
.dsi_desc:
    moveq   #8,d4
    tst.w   d5
    beq.s   .dsi_dcol
    lea     str_body_destroyed(pc),a0
    moveq   #12,d4
.dsi_dcol:
    moveq   #12,d0
    moveq   #96,d1
    bsr.w   map_draw_str
    movem.l (sp)+,d0-d4/a0-a1/a3-a4
    rts

; is_body_dead(d0.b=planet_id) -> d0.w = 1 (NE) if destroyed ($56da+pid*4 < 0), 0 (EQ) if alive
is_body_dead:
    move.l  a0,-(sp)
    andi.w  #$00ff,d0
    lsl.w   #2,d0
    movea.w d0,a0
    tst.w   $56da(a0)
    smi     d0
    andi.w  #1,d0
    movea.l (sp)+,a0
    rts

; calc_dead_mask() -> d0.l = 30-bit mask (bit pid = 1 if body pid is destroyed)
calc_dead_mask:
    movem.l d1/a0,-(sp)
    moveq   #0,d0
    moveq   #29,d1
    lea     $56da+(29*4).w,a0
.cdm_lp:
    add.l   d0,d0
    tst.w   (a0)
    bpl.s   .cdm_nx
    addq.l  #1,d0
.cdm_nx:
    subq.l  #4,a0
    dbra    d1,.cdm_lp
    movem.l (sp)+,d1/a0
    rts

; draw_destroyed_mark(d0.w=cx, d1.w=cy) -> 7x7 red X (color 12)
draw_destroyed_mark:
    movem.l d0-d7,-(sp)
    move.w  d0,d5
    move.w  d1,d6
    moveq   #-3,d7
.ddm_lp:
    move.w  d5,d0
    add.w   d7,d0
    move.w  d6,d1
    add.w   d7,d1
    moveq   #1,d2
    moveq   #1,d3
    moveq   #12,d4
    bsr.w   map_fill_rect
    move.w  d5,d0
    add.w   d7,d0
    move.w  d6,d1
    sub.w   d7,d1
    moveq   #1,d2
    moveq   #1,d3
    moveq   #12,d4
    bsr.w   map_fill_rect
    addq.w  #1,d7
    cmpi.w  #3,d7
    ble.s   .ddm_lp
    movem.l (sp)+,d0-d7
    rts

is_in_space:
    tst.w   $713c.w
    bmi.s   .iis_yes
    cmpi.w  #$78,$713c.w
    bhs.s   .iis_yes
    tst.l   $6f44.w
    beq.s   .iis_yes
    tst.w   $6fde.w
    beq.s   .iis_yes
    cmpi.w  #63,$6fde.w
    bhi.s   .iis_yes
    moveq   #0,d0
    rts
.iis_yes:
    moveq   #1,d0
    rts

; ---------------------------------------------------------------------------
; Tab 1: Inventory ($563c.w count, $563e[0..N-1] IDs, 16-bit $4bd10 table)
; ---------------------------------------------------------------------------
draw_inv_tab:
    moveq   #12,d0
    bsr.w   ovl_draw_tabs

    lea     str_on_foot(pc),a0
    moveq   #14,d4
    tst.w   $7144.w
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

    move.w  $563c.w,d7
    ble.w   .inv_empty
    cmpi.w  #10,d7
    ble.s   .inv_ok
    moveq   #10,d7
.inv_ok:
    moveq   #0,d0
    move.b  inv_sel(pc),d0
    cmp.w   d7,d0
    blo.s   .inv_sel_ok
    clr.b   inv_sel
.inv_sel_ok:
    moveq   #0,d6
    moveq   #22,d1
.inv_lp:
    moveq   #8,d4
    tst.w   d6
    bne.s   .inv_chk_sel
    moveq   #5,d4               ; active equipped item in slot 1 (green/cyan)
.inv_chk_sel:
    cmp.b   inv_sel(pc),d6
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

    lea     $563e.w,a0
    moveq   #0,d2
    move.b  (a0,d6.w),d2
    move.w  d2,d5
    add.w   d2,d2               ; M3 uses 16-bit unsigned offset table!
    movea.l $4bd10.l,a0
    moveq   #0,d0
    move.w  (a0,d2.w),d0
    adda.l  d0,a0
    lea     -16(a0),a0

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
    lea     str_inv_hint(pc),a0
    moveq   #12,d0
    moveq   #120,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    rts

; ---------------------------------------------------------------------------
; Tab 2: Benson Message Log (last 8 distinct messages from benson_log_bufs)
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
    mulu.w  #52,d2
    lea     benson_log_bufs(pc),a0
    adda.w  d2,a0
    moveq   #12,d0
    bsr.w   map_draw_trimmed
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

    moveq   #0,d6
    moveq   #21,d1
.tel_lp:
    moveq   #8,d4
    move.w  known_teleports(pc),d0
    btst    d6,d0
    beq.s   .tel_col
    moveq   #14,d4
.tel_col:
    move.w  d6,d0
    addi.b  #'0',d0
    move.b  d0,dec_buf
    clr.b   dec_buf+1
    lea     dec_buf(pc),a0
    moveq   #12,d0
    bsr.w   map_draw_str

    move.w  d6,d5
    addi.w  #64,d5
    lsl.w   #2,d5
    lea     $641d.w,a0
    moveq   #0,d7
    move.b  (a0,d5.w),d7
    beq.w   .tel_carried
    cmpi.w  #63,d7
    bhi.w   .tel_carried

    lea     island_planet(pc),a0
    moveq   #0,d0
    move.b  (a0,d7.w),d0
    cmpi.b  #30,d0
    bhs.s   .tel_unk_p
    lsl.w   #3,d0
    lea     $796a.w,a0
    adda.w  d0,a0
    moveq   #8,d2
    moveq   #26,d0
    bsr.w   map_draw_fixed
.tel_unk_p:
    move.w  d7,d2
    bsr.w   get_island_name_ptr
    cmpa.w  #0,a0
    beq.s   .tel_coords
    moveq   #20,d2
    moveq   #80,d0
    bsr.w   map_draw_fixed

.tel_coords:
    move.w  d7,d3
    add.w   d3,d3
    lea     island_x0(pc),a0
    move.w  (a0,d3.w),d0
    lea     $581c.w,a0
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
    lea     $601c.w,a0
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
; Tab 4: Public Transport (Bus/Taxi Routes + Airport/Spaceport Routes)
; ---------------------------------------------------------------------------
draw_trn_tab:
    moveq   #12,d0
    bsr.w   ovl_draw_tabs
    moveq   #12,d0
    moveq   #15,d1
    move.w  #296,d2
    moveq   #1,d3
    moveq   #6,d4
    bsr.w   map_fill_rect

    clr.b   trn_cnt
    clr.b   trn_port_cnt
    bsr.w   is_in_space
    beq.s   .trn_landed
    lea     str_trn_space(pc),a0
    moveq   #16,d0
    moveq   #30,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    bra.w   .trn_hint

.trn_landed:
    bsr.w   collect_island_routes

    ; Pre-scan $051a4e for trn_port_cnt & trn_port_sids
    move.w  $6fde.w,d5
    lea     $51a4e.l,a3
    lea     trn_port_sids(pc),a4
.ps_lp:
    move.w  (a3),d0
    beq.s   .ps_done
    cmp.w   d5,d0
    bne.s   .ps_nx
    cmpi.b  #4,trn_port_cnt
    bhs.s   .ps_done
    move.w  2(a3),d2
    bsr.w   find_port_lmk_sid
    tst.w   d0
    bpl.s   .ps_sv
    moveq   #-1,d0
.ps_sv:
    move.b  d0,(a4)+
    addq.b  #1,trn_port_cnt
.ps_nx:
    lea     16(a3),a3
    bra.s   .ps_lp
.ps_done:

    ; Auto-clamp active column & selection indices
    tst.b   trn_col
    bne.s   .chk_c1
    tst.b   trn_cnt
    bne.s   .cols_ok
    tst.b   trn_port_cnt
    beq.s   .cols_ok
    move.b  #1,trn_col
    bra.s   .cols_ok
.chk_c1:
    tst.b   trn_port_cnt
    bne.s   .cols_ok
    clr.b   trn_col
.cols_ok:
    move.b  trn_cnt(pc),d0
    cmp.b   trn_sel(pc),d0
    bhi.s   .psel_ok
    clr.b   trn_sel
.psel_ok:
    move.b  trn_port_cnt(pc),d0
    cmp.b   trn_port_sel(pc),d0
    bhi.s   .sel_ok
    clr.b   trn_port_sel
.sel_ok:

    ; Vertical divider between LOCAL ROUTES (x=12..106) and FLIGHTS (x=120..308)
    moveq   #112,d0
    moveq   #18,d1
    moveq   #1,d2
    moveq   #96,d3
    moveq   #6,d4
    bsr.w   map_fill_rect

    ; --- Left column (x=12): LOCAL ROUTES ---
    lea     str_trn_bus_hdr(pc),a0
    moveq   #12,d0
    moveq   #21,d1
    moveq   #5,d4
    bsr.w   map_draw_str

    tst.b   trn_cnt
    bne.s   .trn_has_r
    lea     str_trn_none(pc),a0
    moveq   #12,d0
    moveq   #33,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    bra.w   .trn_ports

.trn_has_r:
    moveq   #0,d6
    moveq   #33,d1
.trn_rlp:
    moveq   #8,d4
    tst.b   trn_col
    bne.s   .trn_nsel
    cmp.b   trn_sel(pc),d6
    bne.s   .trn_nsel
    moveq   #12,d0
    lea     str_top_gt(pc),a0
    moveq   #14,d4
    bsr.w   map_draw_str
.trn_nsel:
    move.w  d6,d0
    mulu.w  #12,d0
    lea     trn_routes(pc),a3
    adda.w  d0,a3
    cmpi.b  #1,4(a3)
    bne.s   .trn_taxi
    lea     str_bus_pfx(pc),a0
    moveq   #20,d0
    bsr.w   map_draw_str
    move.b  5(a3),dec_buf
    move.b  6(a3),dec_buf+1
    clr.b   dec_buf+2
    lea     dec_buf(pc),a0
    moveq   #44,d0
    bsr.w   map_draw_str
    bra.s   .trn_chk_map
.trn_taxi:
    lea     str_taxi_lbl(pc),a0
    moveq   #20,d0
    bsr.w   map_draw_str
.trn_chk_map:
    move.l  trn_hl_ptr(pc),d0
    cmp.l   (a3),d0
    bne.s   .trn_rnx
    move.w  $6fde.w,d0
    cmp.w   trn_hl_iid(pc),d0
    bne.s   .trn_rnx
    lea     str_on_map(pc),a0
    moveq   #68,d0
    moveq   #9,d4
    bsr.w   map_draw_str
.trn_rnx:
    addi.w  #10,d1
    addq.w  #1,d6
    cmp.b   trn_cnt(pc),d6
    blo.w   .trn_rlp

.trn_ports:
    ; --- Right column (x=120): FLIGHTS ---
    lea     str_trn_prt_hdr(pc),a0
    moveq   #120,d0
    moveq   #21,d1
    moveq   #5,d4
    bsr.w   map_draw_str

    move.w  $6fde.w,d5          ; current island_id
    lea     $51a4e.l,a3
    moveq   #33,d1              ; cur_y
    moveq   #0,d7               ; port index 0..trn_port_cnt-1
.prt_lp:
    move.w  (a3),d0             ; iid
    beq.w   .prt_done
    cmp.w   d5,d0
    bne.w   .prt_nx

    ; Highlight port row in orange (14) ONLY if trn_col==1 and d7==trn_port_sel
    moveq   #8,d4               ; default white (not selected)
    cmpi.b  #1,trn_col
    bne.s   .prt_nsel
    cmp.b   trn_port_sel(pc),d7
    bne.s   .prt_nsel
    moveq   #120,d0
    lea     str_top_gt(pc),a0
    moveq   #14,d4
    bsr.w   map_draw_str
.prt_nsel:
    move.w  2(a3),d2            ; oid*4
    cmpi.w  #$30,d2             ; $30 = INTERCITY (Airport)
    bne.s   .prt_sp
    lea     str_airport(pc),a0
    bra.s   .prt_lbl
.prt_sp:
    lea     str_spaceport(pc),a0
.prt_lbl:
    move.w  #128,d0
    bsr.w   map_draw_str

    ; Print XX-XX sector from trn_port_sids[d7] in light blue (5) or orange (14)
    lea     trn_port_sids(pc),a0
    moveq   #0,d3
    move.b  (a0,d7.w),d3
    cmpi.b  #$ff,d3
    beq.s   .no_psid
    cmpi.w  #14,d4
    beq.s   .psid_col_ok
    moveq   #5,d4
.psid_col_ok:
    move.w  d3,d2
    andi.w  #15,d2
    move.w  #194,d0
    bsr.w   map_draw_dec2
    lea     str_dash(pc),a0
    move.w  #206,d0
    bsr.w   map_draw_str
    move.w  d3,d2
    lsr.w   #4,d2
    andi.w  #15,d2
    move.w  #212,d0
    bsr.w   map_draw_dec2
.no_psid:
    addq.w  #1,d7
    addi.w  #10,d1

    ; List all other islands sharing 14(a3).w (route_group_id)
    move.w  14(a3),d6           ; group id
    lea     $51a4e.l,a4
.dst_lp:
    move.w  (a4),d3             ; dest iid
    beq.s   .prt_nx
    cmp.w   d5,d3
    beq.s   .dst_nx
    cmp.w   14(a4),d6
    bne.s   .dst_nx
    cmpi.w  #63,d3
    bhi.s   .dst_nx
    cmpi.w  #110,d1
    bhs.s   .dst_nx
    lea     str_arrow_to(pc),a0
    move.w  #128,d0
    moveq   #6,d4
    bsr.w   map_draw_str
    lea     island_planet(pc),a0
    moveq   #0,d0
    move.b  (a0,d3.w),d0
    cmpi.b  #30,d0
    bhs.s   .dst_inm
    lsl.w   #3,d0
    lea     $796a.w,a0
    adda.w  d0,a0
    moveq   #8,d2
    move.w  #146,d0
    moveq   #15,d4
    bsr.w   map_draw_fixed
.dst_inm:
    move.w  d3,d2
    bsr.w   get_island_name_ptr
    cmpa.w  #0,a0
    beq.s   .dst_y
    moveq   #16,d2
    move.w  #200,d0
    moveq   #8,d4
    bsr.w   map_draw_fixed
.dst_y:
    addi.w  #9,d1
.dst_nx:
    lea     16(a4),a4
    bra.s   .dst_lp

.prt_nx:
    lea     16(a3),a3
    bra.w   .prt_lp

.prt_done:
    tst.w   d7
    bne.s   .trn_hint
    lea     str_trn_none(pc),a0
    moveq   #120,d0
    moveq   #33,d1
    moveq   #6,d4
    bsr.w   map_draw_str

.trn_hint:
    lea     str_trn_hint(pc),a0
    moveq   #12,d0
    moveq   #120,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    rts

; ---------------------------------------------------------------------------
; Tab 5: Controls Quick-Reference
; ---------------------------------------------------------------------------
draw_keys_tab:
    moveq   #12,d0
    bsr.w   ovl_draw_tabs

    lea     str_key_title(pc),a0
    move.w  #200,d0
    moveq   #4,d1
    moveq   #14,d4
    bsr.w   map_draw_str

    moveq   #12,d0
    moveq   #15,d1
    move.w  #296,d2
    moveq   #1,d3
    moveq   #6,d4
    bsr.w   map_fill_rect

    lea     m3_key_lines(pc),a1
    moveq   #22,d1
.dkt_lp:
    movea.l (a1)+,a0
    cmpa.w  #0,a0
    beq.s   .dkt_hint
    moveq   #12,d0
    moveq   #8,d4
    bsr.w   map_draw_str
    addi.w  #12,d1
    bra.s   .dkt_lp
.dkt_hint:
    lea     str_tab_hint(pc),a0
    moveq   #12,d0
    moveq   #120,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    rts

; ---------------------------------------------------------------------------
; Map Waypoint Bearing & Distance from Player Local Sector ($70c2, $70ca)
; ---------------------------------------------------------------------------
draw_map_bearing:
    movem.l d0-d7/a0-a1,-(sp)
    move.w  #144,d0
    moveq   #91,d1
    move.w  #172,d2
    moveq   #9,d3
    moveq   #0,d4
    bsr.w   map_fill_rect

    move.l  $70c2.w,d0
    swap    d0
    andi.w  #15,d0              ; px
    move.l  $70ca.w,d1
    swap    d1
    andi.w  #15,d1              ; py

    move.w  map_cx(pc),d2
    sub.w   d0,d2               ; dx = map_cx - px
    move.w  map_cy(pc),d3
    sub.w   d1,d3               ; dy = map_cy - py
    move.w  d2,d0
    or.w    d3,d0
    bne.s   .dmb_calc

    lea     str_pos_here(pc),a0
    move.w  #144,d0
    moveq   #91,d1
    moveq   #15,d4
    bsr.w   map_draw_str
    bra.w   .dmb_done

.dmb_calc:
    move.w  d2,d4               ; ax = |dx|
    bpl.s   .dmb_ax
    neg.w   d4
.dmb_ax:
    move.w  d3,d5               ; ay = |dy|
    bpl.s   .dmb_ay
    neg.w   d5
.dmb_ay:
    cmp.w   d5,d4
    blo.s   .dmb_y_dom
    move.w  d5,d6
    lsl.w   #4,d6
    move.w  d4,d0
    lsr.w   #1,d0
    add.w   d0,d6
    ext.l   d6
    divu.w  d4,d6
    cmpi.w  #16,d6
    bls.s   .dmb_lk1
    moveq   #16,d6
.dmb_lk1:
    lea     atan_oct_tbl(pc),a0
    moveq   #0,d0
    move.b  (a0,d6.w),d0
    bra.s   .dmb_quad
.dmb_y_dom:
    move.w  d4,d6
    lsl.w   #4,d6
    move.w  d5,d0
    lsr.w   #1,d0
    add.w   d0,d6
    ext.l   d6
    divu.w  d5,d6
    cmpi.w  #16,d6
    bls.s   .dmb_lk2
    moveq   #16,d6
.dmb_lk2:
    lea     atan_oct_tbl(pc),a0
    moveq   #90,d0
    sub.b   (a0,d6.w),d0
.dmb_quad:
    tst.w   d2
    bmi.s   .dmb_w
    tst.w   d3
    bmi.s   .dmb_ne
    addi.w  #90,d0
    bra.s   .dmb_brg_ok
.dmb_ne:
    move.w  #90,d6
    sub.w   d0,d6
    move.w  d6,d0
    bra.s   .dmb_brg_ok
.dmb_w:
    tst.w   d3
    bmi.s   .dmb_nw
    move.w  #270,d6
    sub.w   d0,d6
    move.w  d6,d0
    bra.s   .dmb_brg_ok
.dmb_nw:
    addi.w  #270,d0
    cmpi.w  #360,d0
    blo.s   .dmb_brg_ok
    subi.w  #360,d0
.dmb_brg_ok:
    move.w  d0,d6

    mulu.w  d4,d4
    mulu.w  d5,d5
    add.w   d4,d5
    mulu.w  #100,d5
    moveq   #0,d7
.dmb_sq:
    addq.w  #1,d7
    move.w  d7,d0
    mulu.w  d0,d0
    cmp.l   d5,d0
    bls.s   .dmb_sq
    subq.w  #1,d7

    lea     str_brg(pc),a0
    move.w  #144,d0
    moveq   #91,d1
    moveq   #9,d4
    bsr.w   map_draw_str

    move.w  d6,d2
    move.w  #168,d0
    moveq   #91,d1
    moveq   #9,d4
    bsr.w   map_draw_dec3

    move.w  d6,d0
    addi.w  #22,d0
    ext.l   d0
    divu.w  #45,d0
    andi.w  #7,d0
    mulu.w  #3,d0
    lea     compass8_tbl(pc),a0
    adda.w  d0,a0
    move.w  #192,d0
    moveq   #91,d1
    moveq   #9,d4
    bsr.w   map_draw_str

    lea     str_dst(pc),a0
    move.w  #210,d0
    moveq   #91,d1
    moveq   #9,d4
    bsr.w   map_draw_str

    move.w  d7,d0
    ext.l   d0
    divu.w  #10,d0
    move.l  d0,d5
    lea     dec_buf(pc),a0
    cmpi.w  #10,d0
    blo.s   .dmb_1d
    divu.w  #10,d0
    addi.b  #'0',d0
    move.b  d0,(a0)+
    swap    d0
.dmb_1d:
    addi.b  #'0',d0
    move.b  d0,(a0)+
    move.b  #'.',(a0)+
    swap    d5
    addi.b  #'0',d5
    move.b  d5,(a0)+
    clr.b   (a0)
    lea     dec_buf(pc),a0
    move.w  #234,d0
    moveq   #91,d1
    moveq   #9,d4
    bsr.w   map_draw_str

.dmb_done:
    movem.l (sp)+,d0-d7/a0-a1
    rts

; ---------------------------------------------------------------------------
; Title Screen Credit Stamp ($0c8004): draws ENHANCED BY DAD_PRG V1.0 onto $78000
; ---------------------------------------------------------------------------
stamp_title_credit:
    movem.l d0-d7/a0-a2,-(sp)
    move.l  ovl_screen(pc),-(sp)
    move.l  #$78000,ovl_screen

    lea     $7fd00.l,a0
    moveq   #0,d4
    moveq   #-1,d6
    moveq   #0,d5
    move.w  #$7fff,d7
    moveq   #0,d3
.stc_pal:
    move.w  (a0)+,d0
    move.w  d0,d1
    andi.w  #7,d1
    move.w  d0,d2
    lsr.w   #4,d2
    andi.w  #7,d2
    add.w   d2,d1
    lsr.w   #8,d0
    andi.w  #7,d0
    add.w   d0,d1
    cmp.w   d6,d1
    ble.s   .stc_nb
    move.w  d1,d6
    move.w  d3,d4
.stc_nb:
    cmp.w   d7,d1
    bge.s   .stc_nd
    move.w  d1,d7
    move.w  d3,d5
.stc_nd:
    addq.w  #1,d3
    cmpi.w  #16,d3
    blt.s   .stc_pal

    move.w  d4,-(sp)
    move.w  #82,d0
    move.w  #188,d1
    move.w  #156,d2
    moveq   #11,d3
    move.w  d5,d4
    bsr.w   map_fill_rect
    move.w  (sp)+,d4

    lea     str_credit(pc),a0
    move.w  #88,d0
    move.w  #190,d1
    bsr.w   map_draw_str

    move.l  (sp)+,ovl_screen
    movem.l (sp)+,d0-d7/a0-a2
    rts

; Parse unique Bus/Taxi routes for current island ($6fde.w) from $041800
collect_island_routes:
    movem.l d0-d7/a0-a3,-(sp)
    clr.b   trn_cnt
    move.w  $6fde.w,d0
    cmpi.w  #63,d0
    bhi.w   .cir_done
    lea     $41800.l,a2
    add.w   d0,d0
    move.w  2(a2,d0.w),d1       ; signed offset from $41800
    beq.w   .cir_done
    adda.w  d1,a2
    moveq   #15,d7              ; max 16 raw entries guard
.cir_lp:
    move.w  (a2)+,d0
    beq.w   .cir_done
    bmi.s   .cir_taxi
    ; BUS: next 2 bytes = ASCII route number, then waypoints immediately
    move.b  (a2)+,d4            ; num0
    move.b  (a2)+,d5            ; num1
    moveq   #1,d3               ; type = BUS
    bra.s   .cir_chk_dup
.cir_taxi:
    ; TAXI: skip 2-byte header, then waypoints
    addq.l  #2,a2               ; a2 -> waypoints
    moveq   #2,d3               ; type = TAXI
    moveq   #0,d4
    moveq   #0,d5
.cir_chk_dup:
    movea.l a2,a1               ; save wp_ptr
    ; Advance a2 past waypoints until negative word
    moveq   #79,d6
.cir_skp:
    tst.w   (a2)+
    bmi.s   .cir_dedup
    dbra    d6,.cir_skp
.cir_dedup:
    ; If BUS, verify route number is 2 ASCII digits ('0'..'9')
    cmpi.b  #1,d3
    bne.s   .cir_dd_go
    cmpi.b  #'0',d4
    blo.s   .cir_next
    cmpi.b  #'9',d4
    bhi.s   .cir_next
    cmpi.b  #'0',d5
    blo.s   .cir_next
    cmpi.b  #'9',d5
    bhi.s   .cir_next
.cir_dd_go:
    ; Check if (d3, d4, d5) already in trn_routes
    moveq   #0,d2
    move.b  trn_cnt(pc),d2
    beq.s   .cir_add
    lea     trn_routes(pc),a0
    subq.w  #1,d2
.cir_dl:
    cmp.b   4(a0),d3
    bne.s   .cir_dn
    cmp.b   5(a0),d4
    bne.s   .cir_dn
    cmp.b   6(a0),d5
    beq.s   .cir_next
.cir_dn:
    lea     12(a0),a0
    dbra    d2,.cir_dl
.cir_add:
    moveq   #0,d2
    move.b  trn_cnt(pc),d2
    cmpi.b  #8,d2
    bhs.s   .cir_next
    mulu.w  #12,d2
    lea     trn_routes(pc),a0
    adda.w  d2,a0
    move.l  a1,(a0)             ; wp_ptr
    move.b  d3,4(a0)
    move.b  d4,5(a0)
    move.b  d5,6(a0)
    clr.b   7(a0)
    addq.b  #1,trn_cnt
.cir_next:
    dbra    d7,.cir_lp
.cir_done:
    movem.l (sp)+,d0-d7/a0-a3
    rts

; Find sector ID (0..255, or -1 if none) of AIRPORT/SPACEPORT landmark on current island
; Uses d2.w = oid*4 ($30 = AIRPORT, else SPACEPORT)
find_port_lmk_sid:
    movem.l d1-d4/a0-a2,-(sp)
    move.w  d2,d4               ; $30 = AIRPORT, else SPACEPORT
    move.w  $6fde.w,d2
    bsr.w   get_island_name_ptr
    cmpa.w  #0,a0
    beq.s   .fps_none
    lea     20(a0),a1
    moveq   #31,d3
.fps_lp:
    moveq   #0,d0
    move.b  (a1)+,d0
    beq.s   .fps_none
    cmpi.b  #$ff,d0
    beq.s   .fps_none
    cmpi.b  #$20,(a1)
    blo.s   .fps_none
    ; Check 20-byte landmark name for "PORT" (matches both AIRPORT and SPACEPORT)
    movea.l a1,a2
    moveq   #16,d1
.fps_sc:
    cmpi.b  #'P',(a2)
    bne.s   .fps_sn
    cmpi.b  #'O',1(a2)
    bne.s   .fps_sn
    cmpi.b  #'R',2(a2)
    bne.s   .fps_sn
    cmpi.b  #'T',3(a2)
    beq.s   .fps_done
.fps_sn:
    addq.l  #1,a2
    dbra    d1,.fps_sc
    lea     20(a1),a1
    dbra    d3,.fps_lp
.fps_none:
    moveq   #-1,d0
.fps_done:
    movem.l (sp)+,d1-d4/a0-a2
    rts

; ---------------------------------------------------------------------------
; Helpers: Island Name & Landmark Lookup (from live $1aac0 + $1b10c)
; ---------------------------------------------------------------------------
get_island_name_ptr:
    movem.l d0-d2,-(sp)
    cmpi.w  #63,d2
    bhi.s   .gin_none
    lea     $1aac0.l,a0
    adda.w  $1b10c.l,a0
    add.w   d2,d2
    move.w  (a0,d2.w),d0
    beq.s   .gin_none
    adda.w  d0,a0
    addq.l  #2,a0
.gin_rd:
    tst.b   (a0)+
    beq.s   .gin_aft_rd
    addq.l  #2,a0
    bra.s   .gin_rd
.gin_aft_rd:
    addq.l  #8,a0
    move.w  #1023,d1
.gin_sc:
    cmpi.b  #$ff,(a0)+
    bne.s   .gin_nx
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

find_island_lmk:
    movem.l d0-d1,-(sp)
    bsr.s   get_island_name_ptr
    cmpa.w  #0,a0
    beq.s   .fl_done
    lea     20(a0),a0
    moveq   #31,d1
.fl_lp:
    move.b  (a0)+,d0
    beq.s   .fl_none
    cmpi.b  #$ff,d0
    beq.s   .fl_none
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
    move.w  $7156.w,d2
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
    move.w  #$8000,d1
    lsr.w   d7,d1
    move.w  d1,d7
    not.w   d7

    btst    #0,d4
    beq.s   .p0_0
    or.w    d1,(a1)
    bra.s   .p1
.p0_0:
    and.w   d7,(a1)
.p1:
    btst    #1,d4
    beq.s   .p1_0
    or.w    d1,2(a1)
    bra.s   .p2
.p1_0:
    and.w   d7,2(a1)
.p2:
    btst    #2,d4
    beq.s   .p2_0
    or.w    d1,4(a1)
    bra.s   .p3
.p2_0:
    and.w   d7,4(a1)
.p3:
    btst    #3,d4
    beq.s   .p3_0
    or.w    d1,6(a1)
    bra.s   .p_nx
.p3_0:
    and.w   d7,6(a1)
.p_nx:
    addq.w  #1,d5
    dbra    d6,.mfr_x
    lea     160(a0),a0
    dbra    d3,.mfr_y
.mfr_done:
    movem.l (sp)+,d0-d7/a0-a1
    rts

map_draw_box:
    movem.l d0-d4,-(sp)
    move.w  d2,d3
    subq.w  #1,d3
    movem.w d0-d3,-(sp)
    moveq   #1,d3
    bsr.w   map_fill_rect
    movem.w (sp),d0-d3
    add.w   d3,d1
    moveq   #1,d3
    bsr.w   map_fill_rect
    movem.w (sp),d0-d3
    move.w  d2,d3
    moveq   #1,d2
    bsr.w   map_fill_rect
    movem.w (sp)+,d0-d3
    add.w   d3,d0
    move.w  d2,d3
    moveq   #1,d2
    bsr.w   map_fill_rect
    movem.l (sp)+,d0-d4
    rts

map_draw_str:
    movem.l d0-d7/a0-a3,-(sp)
    movea.l a0,a2
    lea     map_font(pc),a3
.mds_ch:
    moveq   #0,d5
    move.b  (a2)+,d5
    beq.s   .mds_done
    cmpi.b  #$61,d5
    blo.s   .mds_uc
    cmpi.b  #$7a,d5
    bhi.s   .mds_uc
    subi.b  #$20,d5
.mds_uc:
    cmpi.b  #$20,d5
    blo.s   .mds_sp
    cmpi.b  #$5d,d5
    bls.s   .mds_ok
.mds_sp:
    moveq   #$20,d5
.mds_ok:
    subi.w  #$20,d5
    mulu.w  #7,d5
    move.w  d1,d7
    moveq   #6,d6
.mds_rlp:
    move.b  (a3,d5.w),d2
    addq.w  #1,d5
    move.w  d0,-(sp)
    moveq   #4,d3
.mds_clp:
    add.b   d2,d2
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

map_draw_dec3:
    movem.l d2/a0,-(sp)
    andi.l  #$ffff,d2
    divu.w  #100,d2
    addi.b  #'0',d2
    move.b  d2,dec_buf
    swap    d2
    andi.l  #$ffff,d2
    divu.w  #10,d2
    addi.b  #'0',d2
    move.b  d2,dec_buf+1
    swap    d2
    addi.b  #'0',d2
    move.b  d2,dec_buf+2
    clr.b   dec_buf+3
    lea     dec_buf(pc),a0
    bsr.w   map_draw_str
    movem.l (sp)+,d2/a0
    rts

map_fill_circle:
    movem.l d0-d7,-(sp)
    move.w  d0,d5
    move.w  d1,d6
    move.w  d2,d7
    mulu.w  d2,d2
    move.w  d7,d3
    neg.w   d3
.mfc_y:
    move.w  d3,d0
    muls.w  d3,d0
    move.w  d2,d1
    sub.w   d0,d1
    bmi.s   .mfc_ny
    moveq   #0,d0
.mfc_x:
    move.w  d0,d4
    addq.w  #1,d4
    mulu.w  d4,d4
    cmp.w   d1,d4
    bhi.s   .mfc_span
    addq.w  #1,d0
    bra.s   .mfc_x
.mfc_span:
    movem.l d2-d3,-(sp)
    move.w  d0,d2
    add.w   d2,d2
    addq.w  #1,d2
    move.w  d5,d4
    sub.w   d0,d4
    move.w  d6,d1
    add.w   d3,d1
    move.w  d4,d0
    move.l  24(sp),d4
    moveq   #1,d3
    bsr.w   map_fill_rect
    movem.l (sp)+,d2-d3
.mfc_ny:
    addq.w  #1,d3
    cmp.w   d7,d3
    ble.s   .mfc_y
    movem.l (sp)+,d0-d7
    rts

; ---------------------------------------------------------------------------
; Palette, Strings & Gamma System Tables
; ---------------------------------------------------------------------------
    even
ovl_pal:
    dc.w    $0000,$0222,$0653,$0432,$0321,$0567,$0346,$0235
    dc.w    $0777,$0357,$0040,$0000,$0621,$0410,$0740,$0151
    dc.w    $ffff               ; < 0 -> skip horizon Timer B split!

tab_ptrs:
    dc.l    str_tab_map,str_tab_inv,str_tab_log,str_tab_tel,str_tab_trn,str_tab_key

str_tab_map:        dc.b    "MAP",0
str_tab_inv:        dc.b    "INV",0
str_tab_log:        dc.b    "LOG",0
str_tab_tel:        dc.b    "TEL",0
str_tab_trn:        dc.b    "TRN",0
str_tab_key:        dc.b    "KEY",0
str_key_title:      dc.b    "CONTROLS",0
str_pos_here:       dc.b    "POS: HERE (PLAYER)",0
str_brg:            dc.b    "BRG:",0
str_dst:            dc.b    "DST:",0
compass8_tbl:       dc.b    "N ",0,"NE",0,"E ",0,"SE",0,"S ",0,"SW",0,"W ",0,"NW",0
atan_oct_tbl:       dc.b    0,4,7,11,14,17,21,24,27,29,32,35,37,39,41,43,45
str_m3_k1:          dc.b    "JOY: MOVE / STEER  FIRE: MISSILE",0
str_m3_k2:          dc.b    "1-9,0: SPEED  F1-F10: REV  SPC: STOP",0
str_m3_k3:          dc.b    "B: BOARD  L: LEAVE  R: RUN  ESC: SPACE",0
str_m3_k4:          dc.b    "ARROWS: INV/USE  RET: PAUSE  HELP: MENU",0
str_m3_k5:          dc.b    "SHF+F1-F4: QSAVE  SHF+F5-F8: QLOAD",0
str_m3_k6:          dc.b    "M/I/H/T/P/?: TABS  TAB: NEXT  A: AP OFF",0
str_m3_k7:          dc.b    "SPACE MAP: CLICK/A:AP  RCLICK:MOONS",0
str_qs_saved:       dc.b    "QUICK SAVED SLOT #",0
str_qs_loaded:      dc.b    "QUICK LOADED SLOT #",0
str_qs_empty:       dc.b    "SLOT # EMPTY",0
str_ap_short:       dc.b    "AP:",0
str_ap_off:         dc.b    "[OFF]",0
str_back_btn:       dc.b    "[BACK]",0
str_body_destroyed: dc.b    "DESTROYED",0
str_ap_hud:         dc.b    "AUTOPILOT:",0
str_ap_cancel:      dc.b    "[A/SPC:OFF]",0
    even
m3_key_lines:
    dc.l    str_m3_k1,str_m3_k2,str_m3_k3,str_m3_k4,str_m3_k5,str_m3_k6,str_m3_k7,0
str_sector:         dc.b    "SECTOR:",0
str_dash:           dc.b    "-",0
str_hdg:            dc.b    "HDG:",0
hdg_chars:          dc.b    "NWSE"
str_city_sec:       dc.b    "CITY SECTOR",0
str_open_ter:       dc.b    "OPEN TERRAIN",0
str_explored:       dc.b    "EXPLORED:",0
str_of256:          dc.b    "/256",0
str_unexp:          dc.b    "UNEXPLORED",0
str_rte_lbl:        dc.b    "RTE:",0
str_show_pfx:       dc.b    "SHOW:",0
str_stop_sfx:       dc.b    "STOP",0
str_rte_sfx:        dc.b    "ROUTE",0
str_arrows:         dc.b    "ARROWS: INSPECT",0
str_close:          dc.b    "TAB:SWITCH ESC:CLOSE",0
str_credit:         dc.b    "ENHANCED BY DAD_PRG V1.2",0
str_gamma_hdr:      dc.b    "GAMMA SOLAR SYSTEM",0
str_moons_lbl:      dc.b    "MOONS (UP/RET:ZOOM)",0
str_sp_sys_hint:    dc.b    "CLICK/A:AUTOPILOT RCLICK/UP:MOONS",0
str_sp_moon_hint:   dc.b    "CLICK/A:AUTOPILOT RCLICK/DN:SYS",0
str_on_foot:        dc.b    "ON FOOT",0
str_in_craft:       dc.b    "IN CRAFT",0
str_top_gt:         dc.b    ">",0
str_inv_empty:      dc.b    "NO ITEMS CARRIED",0
str_inv_hint:       dc.b    "U/D:SEL RET:EQUIP TAB:SWITCH ESC:CLOSE",0
str_log_empty:      dc.b    "NO MESSAGES LOGGED",0
str_carried:        dc.b    "CARRIED IN INVENTORY",0
str_tab_hint:       dc.b    "TAB/M/I/H/T/P: SWITCH  ESC: CLOSE",0
str_trn_bus_hdr:    dc.b    "LOCAL ROUTES",0
str_trn_prt_hdr:    dc.b    "FLIGHTS",0
str_trn_space:      dc.b    "IN SPACE - LAND FOR LOCAL TRANSIT",0
str_trn_none:       dc.b    "NONE",0
str_bus_pfx:        dc.b    "BUS ",0
str_taxi_lbl:       dc.b    "TAXI",0
str_on_map:         dc.b    "[MAP]",0
str_airport:        dc.b    "AIRPORT",0
str_spaceport:      dc.b    "SPACEPORT",0
str_arrow_to:       dc.b    "TO ",0
str_trn_hint:       dc.b    "ARROWS:SEL RET:SHOW MAP C:CLR ESC",0
    even

sys_bodies:
    dc.b    11,15,14,0,0,0,0,0
    dc.l    sd_dialis
    dc.b    26,10,12,0,0,1,0,0
    dc.l    sd_icarus
    dc.b    38,5,2,1,0,2,0,0
    dc.l    sd_midas
    dc.b    50,7,3,3,1,4,0,0
    dc.l    sd_dion
    dc.b    63,6,9,2,4,8,0,0
    dc.l    sd_gaea
    dc.b    76,6,15,5,6,11,0,0
    dc.l    sd_eris
    dc.b    88,4,5,1,11,17,0,0
    dc.l    sd_logos
    dc.b    100,5,9,2,12,19,0,0
    dc.l    sd_triton
    dc.b    113,6,2,4,14,22,0,0
    dc.l    sd_juno
    dc.b    128,6,6,1,18,27,0,0
    dc.l    sd_mentor
    dc.b    145,4,8,0,0,29,0,0
    dc.l    sd_damocles

sys_moons:
    dc.b    3,9,3,0
    dc.l    sd_acheron
    dc.b    5,10,12,0
    dc.l    sd_atropos
    dc.b    6,7,9,0
    dc.l    sd_clotho
    dc.b    7,5,5,0
    dc.l    sd_lachesis
    dc.b    9,5,2,0
    dc.l    sd_cronus
    dc.b    10,8,3,0
    dc.l    sd_cyclopes
    dc.b    12,5,5,0
    dc.l    sd_solon
    dc.b    13,12,12,0
    dc.l    sd_theon
    dc.b    14,9,2,0
    dc.l    sd_vesta
    dc.b    15,6,8,0
    dc.l    sd_metis
    dc.b    16,7,9,0
    dc.l    sd_lucan
    dc.b    18,12,14,0
    dc.l    sd_aurora
    dc.b    20,7,3,0
    dc.l    sd_pan
    dc.b    21,9,12,0
    dc.l    sd_thalia
    dc.b    23,11,14,0
    dc.l    sd_bacchus
    dc.b    24,7,9,0
    dc.l    sd_jason
    dc.b    25,8,5,0
    dc.l    sd_tolosa
    dc.b    26,6,2,0
    dc.l    sd_perseus
    dc.b    28,10,9,0
    dc.l    sd_sapphire

sd_dialis:      dc.b    "CENTRAL STAR - UNLANDABLE",0
sd_icarus:      dc.b    "TAKOUSHI BASE - GAS GIANT",0
sd_midas:       dc.b    "THE MIDAS PROJECT",0
sd_dion:        dc.b    "DION NORTH, DION EAST, BIRMINGHAM",0
sd_gaea:        dc.b    "UR CITY, CHALDEA, VULCAN ISLAND",0
sd_eris:        dc.b    "CAPITAL CITY, VELOS, SNOW, BARE, KEY W",0
sd_logos:       dc.b    "LOGOS CITY",0
sd_triton:      dc.b    "OCEAN PLANET",0
sd_juno:        dc.b    "BARREN PLANET",0
sd_mentor:      dc.b    "MENTOR WAYSTATION",0
sd_damocles:    dc.b    "COMET ON COLLISION COURSE WITH ERIS",0
sd_acheron:     dc.b    "ACHERON RETREAT - SPHYNXES & TOMBS",0
sd_atropos:     dc.b    "ATROPOS WAYSTATION",0
sd_clotho:      dc.b    "CLOTHO NEW TOWN",0
sd_lachesis:    dc.b    "PULVIN MINES",0
sd_cronus:      dc.b    "CRONUS MUSEUM",0
sd_cyclopes:    dc.b    "IDI CENTRE",0
sd_solon:       dc.b    "SOLON BASE - PENN COLLEGE",0
sd_theon:       dc.b    "THEON BASE - MEDIA LINKS",0
sd_vesta:       dc.b    "POLITBURO CITY - GLENN SPACEPORT",0
sd_metis:       dc.b    "METIS MOONBASE - TIMEWARP PRISON",0
sd_lucan:       dc.b    "12 CLOTHO NEW TOWNS",0
sd_aurora:      dc.b    "GAS GIANT - UNLANDABLE",0
sd_pan:         dc.b    "PAN HADES LABOUR CAMP",0
sd_thalia:      dc.b    "THALIA BASE CAMP",0
sd_bacchus:     dc.b    "BACCHUS WAYSTATION - CASINOS & BARS",0
sd_jason:       dc.b    "BARREN MOON",0
sd_tolosa:      dc.b    "ERIS BANK REPOSITORY",0
sd_perseus:     dc.b    "ALKANE BASE - RESEARCH LAB",0
sd_sapphire:    dc.b    "BARREN MOON",0
    even

    include "m3_font.inc"

; ---------------------------------------------------------------------------
; Mutable State & Viewport Save Buffer ($0c8000+)
; ---------------------------------------------------------------------------
    even
ovl_screen:         dc.l    0
benson_last_ptr:    dc.l    0
trn_hl_ptr:         dc.l    0
trn_hl_iid:         dc.w    0
map_cx:             dc.w    0
map_cy:             dc.w    0
known_teleports:    dc.w    0
trn_vbl_acc:        dc.w    0
ovl_open_req:       dc.b    0
ovl_tab:            dc.b    0
ovl_active:         dc.b    0
ovl_key:            dc.b    $ff
ovl_joy:            dc.b    0
ovl_dirty:          dc.b    0
ovl_in_space:       dc.b    0
mouse_enabled:      dc.b    0
mouse_click_latch:  dc.b    0
ovl_last_ap:        dc.b    0
ovl_last_log_cnt:   dc.b    0
joy_hold_cnt:       dc.b    0
benson_log_cnt:     dc.b    0
tables_ready:       dc.b    0
space_mode:         dc.b    0
space_sel:          dc.b    5           ; default select ERIS
moon_sel:           dc.b    0
trn_cnt:            dc.b    0
trn_sel:            dc.b    0
trn_col:            dc.b    0
trn_port_cnt:       dc.b    0
trn_port_sel:       dc.b    0
inv_sel:            dc.b    0
tt_fix_pending:     dc.b    0
tt_vbl_div:         dc.b    0
has_vbaselow:       dc.b    0
trn_hl_type:        dc.b    0
trn_hl_n0:          dc.b    0
trn_hl_n1:          dc.b    0
trn_port_sids:      ds.b    4
ap_active:          dc.b    0
ap_target_pid:      dc.b    0
ap_cut_req:         dc.b    0
mouse_pkt_state:    dc.b    0
mouse_btn:          dc.b    0
mouse_prev_btn:     dc.b    0
cursor_drawn:       dc.b    0
shift_held:         dc.b    0
qs_req:             dc.b    0
qs_toast_msg:       dc.b    0
qs_toast_slot:      dc.b    0
    even
qs_toast_end:       dc.w    0
ovl_last_island:    dc.w    0
ovl_last_sec:       dc.w    0
ovl_last_hdg:       dc.w    0
ovl_last_inv:       dc.w    0
ovl_last_tel:       dc.w    0
joy_next_vbl:       dc.w    0
ovl_dead_mask:      dc.l    0
ovl_last_log_ptr:   dc.l    0
mouse_x:            dc.w    160
mouse_y:            dc.w    50
cursor_x:           dc.w    160
cursor_y:           dc.w    50
cursor_bg_buf:      ds.l    32
dec_buf:            ds.b    4
str_buf:            ds.b    20
e4_str_buf:         ds.b    52
benson_log_bufs:    ds.b    8*52
trn_routes:         ds.b    8*12
island_planet:      ds.b    64
island_x0:          ds.w    64
island_z0:          ds.w    64
m3_enh_end:

visited_islands     equ     $0d6000
ovl_save_buf        equ     $0d8000
