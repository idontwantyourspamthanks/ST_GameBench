; ===========================================================================
; Damocles (Mercenary II) — Resident QoL Enhancement Overlay ($0c0000)
;   Tab 0 [M]: Live Planet & Island Map (roads, buildings, landmarks, heading)
;   Tab 1 [I]: Inventory (carried items + ON FOOT / IN CRAFT status)
;   Tab 2 [H]: Benson Message Log (last 8 distinct messages)
;   Tab 3 [T]: Numbered Teleports / Transporters 0..9 (planet, city, sector)
; ===========================================================================

    org     $0ba000
    bra.w   dam_enh_init        ; $0ba000: boot init
    bra.w   stamp_title_credit  ; $0ba004: title screen credit

; ---------------------------------------------------------------------------
; Entry Point ($0ba000 -> dam_enh_init): called by patched START.TOS right before jmp $593b6
; ---------------------------------------------------------------------------
dam_enh_init:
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

    ; Zero Quick Save slot headers ($0d0000, $0d2800, $0d5000, $0d7800)
    clr.l   $0d0000
    clr.l   $0d2800
    clr.l   $0d5000
    clr.l   $0d7800

    ; Zero per-island fog-of-war buffer ($0c7000, 64 * 32 = 2048 bytes)
    lea     visited_islands,a0
    move.w  #511,d0
.clr_vi:
    clr.l   (a0)+
    dbra    d0,.clr_vi

    ; 1. Install Hook 1: IKBD ISR ($055528: move.b $5558d.l,d0 = 6 bytes -> jmp hook_ikbd_isr)
    move.w  #$4ef9,$55528.l
    move.l  #hook_ikbd_isr,$5552a.l

    ; 2. Install Hook 2: VBL palette load ($051db0: movea.l $7c14.w,a0; move.l (a0)+,(a1)+ = 6 bytes)
    move.w  #$4eb9,$51db0.l
    move.l  #hook_vbl_pal,$51db2.l

    ; 3. Install Hook 3: Main loop flip ($059978: move.w a0,$7c16.w; move.b $42c01.l,d0 = 10 bytes)
    move.w  #$4eb9,$59978.l
    move.l  #hook_main_flip,$5997a.l
    move.w  #$4e71,$5997e.l
    move.w  #$4e71,$59980.l

    ; 4. Patch outdoor physics minimum clamp ($59552: #4 -> #1 VBLs/frame)
    move.w  #1,$59554.l         ; cmpi.w #1,d0
    move.w  #1,$5955a.l         ; move.w #1,d0

    ; 5. Install Hook 4: VBL world tick & clock ($51e26: tst.w $7a26.w; bne.b $51e7a = 6 bytes)
    move.w  #$4ef9,$51e26.l     ; jmp hook_vbl_tick
    move.l  #hook_vbl_tick,$51e28.l

    ; 6. Install Hook 5: Frame sync ($59992: wait VBL + indoors/space 4-VBL pace = 14 bytes)
    move.w  #$4eb9,$59992.l     ; jsr hook_frame_sync
    move.l  #hook_frame_sync,$59994.l
    move.w  #$4e71,$59998.l
    move.w  #$4e71,$5999a.l
    move.w  #$4e71,$5999c.l
    move.w  #$4e71,$5999e.l

    ; 7. Install Hook 6: Space Autopilot ($0598aa: jsr $51e88.l = 6 bytes)
    move.w  #$4eb9,$598aa.l
    move.l  #hook_space_autopilot,$598ac.l

    ; 8. Install Hook 7: Frame-synced intro Benson script ($051956: 6 bytes)
    move.w  #$4ef9,$51956.l     ; jmp hook_intro_script
    move.l  #hook_intro_script,$51958.l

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

    ; Disable & flush 68030 Instruction Cache (polygon filler uses SMC at $4f9da/$4f9e0)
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
; Hook 1: IKBD ISR ($055528) — Joystick + Relative Mouse + Key Press
; ---------------------------------------------------------------------------
hook_ikbd_isr:
    move.b  $5558d.l,d0
    beq.s   .iki_chk_mouse
    tst.b   ovl_active
    beq.s   .iki_orig_joy
    cmpi.b  #$ff,d0             ; Joystick 1 ($FF) payload?
    bne.s   .iki_orig_joy
    move.b  $fffffc02.w,ovl_joy
    clr.b   $79c2.w             ; isolate overlay joystick from ship/autopilot
    clr.b   $5558d.l
    jmp     $00055540.l
.iki_orig_joy:
    jmp     $0005555c.l         ; existing joy0 ($FE) / joy1 ($FF) payload byte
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
    jmp     $00055540.l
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
    jmp     $00055540.l
.iki_new_byte:
    move.b  $fffffc02.w,d0
    cmpi.b  #$fe,d0
    blo.s   .iki_chk_mhdr
    move.b  d0,$5558d.l         ; joy0/joy1 header
    jmp     $00055540.l
.iki_chk_mhdr:
    cmpi.b  #$f8,d0
    blo.s   .iki_chk_brk
    andi.b  #3,d0               ; bit 1 = LMB, bit 0 = RMB
    move.b  d0,mouse_btn
    or.b    d0,mouse_click_latch
    move.b  #2,mouse_pkt_state
    jmp     $00055540.l
.iki_chk_brk:
    tst.b   d0
    bpl.s   .iki_make
    cmpi.b  #$aa,d0             ; Left Shift break
    bne.s   .iki_brk_rs
    bclr    #0,shift_held
    jmp     $00055540.l
.iki_brk_rs:
    cmpi.b  #$b6,d0             ; Right Shift break
    bne.s   .iki_brk_done
    bclr    #1,shift_held
.iki_brk_done:
    jmp     $00055540.l         ; key break (>= $80)
.iki_make:
    cmpi.b  #$2a,d0             ; Left Shift make
    bne.s   .iki_mk_rs
    bset    #0,shift_held
    jmp     $00055540.l
.iki_mk_rs:
    cmpi.b  #$36,d0             ; Right Shift make
    bne.s   .iki_mk_key
    bset    #1,shift_held
    jmp     $00055540.l
.iki_mk_key:
    bsr.s   hook_ikbd_key
    jmp     $00055540.l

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
    bne.s   .hk_k
    move.b  #4,ovl_open_req
    rts
.hk_k:
    cmpi.b  #$35,d0             ; '/' or '?' -> Controls tab (HELP $62 left native!)
    bne.s   .hk_qs_chk
    move.b  #5,ovl_open_req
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
    move.b  d0,$5558c.l
    rts

; ---------------------------------------------------------------------------
; Hook 2: VBL Palette Load ($051db0)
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
    movea.l $7c14.w,a0
    move.l  (a0)+,(a1)+
    rts

; ---------------------------------------------------------------------------
; Hook 4: VBL World Tick & Clock ($051e26) — 60 Hz TT -> 50 Hz (skip 1 of 6)
; ---------------------------------------------------------------------------
hook_vbl_tick:
    tst.b   tt_fix_pending
    beq.s   .hvt_run
    addq.b  #1,tt_vbl_div
    cmpi.b  #6,tt_vbl_div
    blo.s   .hvt_run
    clr.b   tt_vbl_div
    jmp     $51e7a.l            ; skip 1 of 6 VBLs -> 50.000 Hz tick & clock
.hvt_run:
    tst.w   $7a26.w
    bne.s   .hvt_skip
    jmp     $51e2c.l
.hvt_skip:
    jmp     $51e7a.l

; ---------------------------------------------------------------------------
; Hook 5: Main Loop Frame Sync ($059992)
;   Intro starfield ($7a0c != 0, $7ae8 < $0259): 1 VBL (50 fps, 12.0s exact)
;   Intro 3D flight ($7a0c != 0, $7ae8 >= $0259): >= 4 VBLs (smooth 12.5 fps)
;   Ground/On-Foot/Indoors ($7a8e == 1): 1+ VBL (1..8 VBL physics -> up to 50 fps)
;   Atmospheric/Space Flight ($7a8e != 1): >= 4 VBLs (12.5 fps, per-frame physics)
; ---------------------------------------------------------------------------
hook_frame_sync:
    move.w  $51d98.l,d0
.hfs_w1:
    cmp.w   $51d98.l,d0
    beq.s   .hfs_w1
    tst.w   $7a0c.w             ; intro replay script active?
    beq.s   .hfs_play
    cmpi.w  #$0259,$7ae8.w      ; starfield (frames 0..600) -> 50 fps (1 VBL/fr)
    blo.s   .hfs_done
    bra.s   .hfs_w4             ; 3D intro flight (frames 601..1810) -> 4 VBLs/fr
.hfs_play:
    cmpi.w  #1,$7a8e.w
    beq.s   .hfs_done
.hfs_w4:
    move.w  $51d98.l,d0
    sub.w   $51d20.l,d0
    cmpi.w  #4,d0
    blo.s   .hfs_w4
.hfs_done:
    move.w  $51d98.l,d0
    rts

; ---------------------------------------------------------------------------
; Hook 7: Frame-Synced Intro Benson Script ($051956)
; Locks Benson's 3D-intro messages ($07019a..$0703ce) to the exact flight
; replay frames ($7ae8.w) measured on original 8 MHz Atari ST, bypassing the
; hardcoded VBL CALL waits ($0004) so messages stay synced at any frame rate.
; ---------------------------------------------------------------------------
hook_intro_script:
    movea.l $781e.w,a0
    move.w  a0,d0
    cmpi.w  #$019a,d0           ; starfield ($0110..$0199) runs natively at 50 fps
    blo.s   .his_run
    cmpi.w  #$03d0,d0           ; past YOU ARE DISEMBARKED ($03ce)?
    bhi.s   .his_run
.his_skip_wait:
    cmpi.w  #4,(a0)             ; opcode $0004 = CALL wait subroutine?
    bne.s   .his_chk_gate
    addq.l  #4,a0               ; bypass hardcoded VBL wait during 3D intro
    bra.s   .his_skip_wait
.his_chk_gate:
    move.w  a0,$7820.w
    move.w  a0,d0
    lea     intro_msg_gates(pc),a1
.his_lp:
    move.w  (a1)+,d1
    beq.s   .his_run            ; non-gated op (POKE, PRINT_IDX $32) -> run now
    cmp.w   d1,d0
    beq.s   .his_gate
    addq.l  #2,a1
    bra.s   .his_lp
.his_gate:
    move.w  (a1),d1             ; target $7ae8 frame number
    cmp.w   $7ae8.w,d1
    bhi.s   .his_wait           ; $7ae8 < target -> hold until ship reaches frame
.his_run:
    move.w  (a0)+,d0
    jmp     $05195c.l
.his_wait:
    rts

; (script_pc_lo.w, target_frame_$7ae8.w) pairs from 8 MHz Atari ST ground truth
intro_msg_gates:
    dc.w    $019a,607           ; ENTERING THE GAMMA SYSTEM
    dc.w    $01c2,658           ; ON COURSE FOR GAMMA FIVE - THE PLANET ERIS
    dc.w    $0202,728           ; ECLIPTIC PLANE LOCK ON
    dc.w    $022c,819           ; ENTERING ERIS ATMOSPHERE
    dc.w    $0258,905           ; PROCEEDING UNDER AUTOMATIC PILOT
    dc.w    $0288,1003          ; ARRIVING 1 MIN 20 SECONDS CAPITAL CITY SPACEPORT
    dc.w    $02c8,1214          ; MESSAGE RECEIVED FROM STATE PRESIDENTS OFFICE:
    dc.w    $02fe,1277          ; ON ARRIVAL PLEASE PROCEED BY CAR PROVIDED
    dc.w    $032e,1305          ; THE KEY IS HELD FOR YOU IN SPACEPORT RECEPTION
    dc.w    $036c,1619          ; CAPITAL CITY SPACEPORT AHEAD
    dc.w    $03a6,1773          ; LANDING COMPLETED (touchdown alt=63, sec 07-08)
    dc.w    $03ce,1810          ; YOU ARE DISEMBARKED ($7a0c->0, mode=1 on foot)
    dc.w    0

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

    ; --- Passive Transporter Discovery & Per-Island Fog-of-War ---
.chk_tel_disc:
    tst.w   $7aa8.w             ; negative = in space
    bmi.s   .chk_qs_req
    cmpi.w  #$78,$7aa8.w        ; VOID?
    bhs.s   .chk_qs_req
    tst.l   $7894.w             ; no active island?
    beq.s   .chk_qs_req
    move.w  $794e.w,d1          ; current island_id
    beq.s   .chk_qs_req
    cmpi.w  #63,d1
    bhi.s   .chk_qs_req

    ; Must be on the ground to record visits (on foot/car/indoors $7a8e==1, or landed alt < $40)
    cmpi.w  #1,$7a8e.w
    beq.s   .td_on_ground
    cmpi.l  #$40,$7a30.w
    bhs.s   .chk_qs_req
.td_on_ground:

    ; Mark current sector visited in visited_islands[island_id * 32]
    move.l  $7a2c.w,d0
    swap    d0
    andi.w  #15,d0              ; sx
    move.l  $7a34.w,d2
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

    ; --- Quick Save / Quick Load Dispatch ($0d0000 + slot * $2800) ---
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
    mulu.w  #$2800,d0
    movea.l #$0d0000,a1
    adda.l  d0,a1
    move.l  #$51534156,(a1)+    ; "QSAV" magic
    move.w  known_teleports(pc),(a1)+
    clr.w   (a1)+
    lea     $70100.l,a0
    move.l  (a0)+,(a1)+
    move.l  (a0)+,(a1)+
    move.l  (a0)+,(a1)+
    move.l  (a0)+,(a1)+
    lea     $6140.w,a0
    move.w  #($1cd8/4)-1,d1
.qs_cp1:
    move.l  (a0)+,(a1)+
    dbra    d1,.qs_cp1
    lea     visited_islands,a0
    move.w  #511,d1
.qs_cp2:
    move.l  (a0)+,(a1)+
    dbra    d1,.qs_cp2
    move.b  #1,qs_toast_msg
    move.w  $51d98.l,d0
    addi.w  #125,d0
    move.w  d0,qs_toast_end
    bra.w   .chk_ap_cleanup

.do_qload:
    ; Quick Load: d0 = 5..8 -> slot = d0 - 5
    subq.w  #5,d0
    move.w  d0,d1
    addi.b  #'1',d1
    move.b  d1,qs_toast_slot
    mulu.w  #$2800,d0
    movea.l #$0d0000,a0
    adda.l  d0,a0
    cmpi.l  #$51534156,(a0)+    ; valid "QSAV" magic?
    beq.s   .ql_valid
    move.b  #3,qs_toast_msg
    move.w  $51d98.l,d0
    addi.w  #100,d0
    move.w  d0,qs_toast_end
    bra.s   .chk_ap_cleanup
.ql_valid:
    move.w  (a0)+,known_teleports
    addq.l  #2,a0
    lea     $70100.l,a1
    move.l  (a0)+,(a1)+
    move.l  (a0)+,(a1)+
    move.l  (a0)+,(a1)+
    move.l  (a0)+,(a1)+
    lea     $6140.w,a1
    move.w  #($1cd8/4)-1,d1
.ql_cp1:
    move.l  (a0)+,(a1)+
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
    move.w  $51d98.l,d0
    addi.w  #125,d0
    move.w  d0,qs_toast_end
    movem.l (sp)+,d0-d3/a0-a1
    addq.l  #4,sp               ; drop hook_main_flip return address
    jsr     $00006144.l
    jsr     $00058ec8.l
    jmp     $00058e34.l

    ; --- Autopilot Arrival Cleanup (always active, even with overlay open) ---
.chk_ap_cleanup:
    tst.b   ap_active
    beq.s   .chk_ovl_open
    cmpi.w  #2,$7a8e.w          ; 2 = in space (1 = outdoors, 0 = indoors)
    beq.s   .chk_ovl_open
    clr.b   ap_active
    move.l  #$ff001000,$7bac.w
    clr.w   $7a1c.w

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
    move.w  $51d98.l,d0
    sub.w   qs_toast_end(pc),d0
    bmi.s   .draw_qst
    clr.b   qs_toast_msg
    bra.s   .mf_done
.draw_qst:
    bsr.w   draw_qs_toast
.mf_done:
    movem.l (sp)+,d0-d3/a0-a1
    ; Execute original instructions at $059978..$059981
    move.w  a0,$7c16.w
    move.b  $42c01.l,d0
    rts

; ---------------------------------------------------------------------------
; Non-Blocking Unified 5-Tab Overlay (M=Map, I=Inv, H=Log, T=Tel, ?=Keys)
; Renders into ovl_save_buf ($0c8000, 21760 bytes) and blits to $42c00.l
; each frame so the game continues running live underneath.
; ---------------------------------------------------------------------------
ovl_open:
    movem.l d0-d1,-(sp)
    move.b  #1,ovl_active
    move.l  #ovl_save_buf,ovl_screen
    move.b  #$ff,ovl_key
    clr.b   ovl_joy
    clr.b   $79c2.w             ; clear live joystick while overlay opens
    clr.b   inv_sel

    ; Init map cursor to current player local sector (from $7a2c.l, $7a34.l)
    move.l  $7a2c.w,d0
    swap    d0
    andi.w  #15,d0
    move.w  d0,map_cx
    move.l  $7a34.w,d0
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
    move.w  $51d98.l,d0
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
    move.l  $7a2c.w,d0
    swap    d0
    andi.w  #15,d0
    move.w  d0,map_cx
    move.l  $7a34.w,d0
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
    cmpi.b  #$62,d0             ; HELP
    beq.w   .tab_k
    cmpi.b  #$35,d0             ; '/' or '?'
    beq.w   .tab_k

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
    move.w  $61cc.w,d1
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
    move.w  $61cc.w,d1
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
    move.w  $61cc.w,d2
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
    ; Rotate $61ce[0..d2-1] left d3 times
    subq.w  #1,d3
.ie_rot_outer:
    lea     $61ce.w,a0
    move.b  (a0),d0
    move.w  d2,d1
    subq.w  #2,d1
.ie_rot_inner:
    move.b  1(a0),(a0)+
    dbra    d1,.ie_rot_inner
    move.b  d0,(a0)
    dbra    d3,.ie_rot_outer
    ; Update HUD active inventory pointer ($4ddcc.l) and trigger redraw ($4ddd0.w)
    moveq   #0,d0
    move.b  $61ce.w,d0
    lsl.w   #2,d0
    movea.l $4bd10.l,a0
    adda.l  (a0,d0.w),a0
    lea     -16(a0),a0
    move.l  a0,$4ddcc.l
    jsr     $0004dd60.l
    move.w  #16,$4ddd0.l
    clr.b   inv_sel
    bra.w   .ovl_redraw

.tab_next:
    addq.b  #1,ovl_tab
    cmpi.b  #5,ovl_tab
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
.tab_k:
    cmpi.b  #4,ovl_tab
    beq.w   .ovl_exit
    move.b  #4,ovl_tab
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
    ; System view: click AP status at (184..308, 18..28) -> cancel autopilot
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
    ; System view: click "MOONS" label at (70..210, 78..90) -> zoom into moons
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
    ; Moons view: click "[BACK]" at (250..308, 18..28) -> return to system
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
    move.w  $51d98.l,joy_next_vbl
    bra.w   .os_chk_live
.j_act:
    move.w  $51d98.l,d1
    sub.w   joy_next_vbl(pc),d1
    bmi.w   .os_chk_live
    move.w  $51d98.l,d1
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
    cmpi.w  #2,$7a8e.w          ; only engage autopilot while actually in space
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
    move.b  4(a0),d1            ; first_moon
    add.b   moon_sel(pc),d1
    subq.w  #1,d1
    lsl.w   #3,d1
    lea     sys_moons(pc),a1
    move.b  (a1,d1.w),d0        ; moon planet_id
    bra.s   .spa_set
.spa_parent:
    move.b  5(a0),d0            ; body planet_id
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
    move.w  $794e.w,d0
    cmp.w   ovl_last_island(pc),d0
    bne.s   .ocl_dirty
    move.l  $7a2c.w,d0
    swap    d0
    andi.w  #15,d0
    lsl.w   #8,d0
    move.l  $7a34.w,d1
    swap    d1
    andi.w  #15,d1
    or.w    d1,d0
    cmp.w   ovl_last_sec(pc),d0
    bne.s   .ocl_dirty
    move.w  $7ac2.w,d0
    addi.w  #$80,d0
    lsr.w   #8,d0
    andi.w  #3,d0
    cmp.w   ovl_last_hdg(pc),d0
    bne.s   .ocl_dirty
    bra.s   .os_chk_dirty
.ocl_not_map:
    cmpi.b  #1,d0
    bne.s   .ocl_not_inv
    move.w  $61cc.w,d0
    tst.w   $7ab0.w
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
    move.l  benson_log(pc),d0
    cmp.l   ovl_last_log_ptr(pc),d0
    bne.s   .ocl_dirty
    bra.s   .os_chk_dirty
.ocl_not_log:
    cmpi.b  #3,d0
    bne.s   .os_chk_dirty
    move.w  known_teleports(pc),d0
    cmp.w   ovl_last_tel(pc),d0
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
.rd_snap:
    bsr.w   calc_dead_mask
    move.l  d0,ovl_dead_mask
    move.b  ap_active(pc),ovl_last_ap
    move.w  $794e.w,ovl_last_island
    move.l  $7a2c.w,d0
    swap    d0
    andi.w  #15,d0
    lsl.w   #8,d0
    move.l  $7a34.w,d1
    swap    d1
    andi.w  #15,d1
    or.w    d1,d0
    move.w  d0,ovl_last_sec
    move.w  $7ac2.w,d0
    addi.w  #$80,d0
    lsr.w   #8,d0
    andi.w  #3,d0
    move.w  d0,ovl_last_hdg
    move.w  $61cc.w,d0
    tst.w   $7ab0.w
    bpl.s   .rds_i1
    ori.w   #$8000,d0
.rds_i1:
    move.w  d0,ovl_last_inv
    move.b  benson_log_cnt(pc),ovl_last_log_cnt
    move.l  benson_log(pc),ovl_last_log_ptr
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
; Shared Tab Bar: [M]MAP [I]INV [H]LOG [T]TEL [?]KEY at (d0.w, 4), spacing=35px
; ---------------------------------------------------------------------------
ovl_draw_tabs:
    movem.l d0-d6/a0-a1,-(sp)
    move.w  d0,d5               ; base_x
    lea     tab_ptrs(pc),a1
    moveq   #0,d6               ; idx = 0..4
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
    moveq   #30,d2
    moveq   #1,d3
    moveq   #14,d4
    bsr.w   map_fill_rect
.dt_nx:
    addi.w  #35,d5
    addq.w  #1,d6
    cmpi.w  #5,d6
    blt.s   .dt_lp
    movem.l (sp)+,d0-d6/a0-a1
    rts

; ---------------------------------------------------------------------------
; Tab 0: Planet & Island Map
; ---------------------------------------------------------------------------
draw_map_tab:
    tst.w   $7aa8.w             ; negative = in space
    bmi.w   map_in_space
    cmpi.w  #$78,$7aa8.w        ; VOID (deep space)?
    bhs.w   map_in_space
    tst.l   $7894.w             ; no active island?
    beq.w   map_in_space
    move.w  $794e.w,d0          ; guard against dummy/pocket island (0 or >63)
    beq.w   map_in_space
    cmpi.w  #63,d0
    bhi.w   map_in_space

    ; Outer frame around 128x128 island map: (5,3) .. (134,132)
    moveq   #5,d0
    moveq   #3,d1
    move.w  #130,d2
    moveq   #5,d4
    bsr.w   map_draw_box

    ; Draw 16x16 island grid with per-island Fog-of-War
    move.w  $794e.w,d0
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

    ; Check roads at $1e000 + sid*4 (bytes +1 = ew_end, +3 = ns_end)
    move.w  d7,d4
    lsl.w   #2,d4
    lea     $1e000,a0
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

.next_sx:
    addq.w  #1,d5
    cmpi.w  #16,d5
    blt.w   .sx_lp
    addq.w  #1,d6
    cmpi.w  #16,d6
    blt.w   .sy_lp

    ; Draw visited island landmarks (orange 4x4 squares)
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
    move.w  d0,d2
    lsr.w   #3,d2
    move.w  d0,d3
    andi.w  #7,d3
    btst    d3,(a4,d2.w)
    beq.s   .lmk_skip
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
.lmk_skip:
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

    ; Cursor landmark description (or UNEXPLORED if fogged) + Bearing/Distance
    bsr.w   draw_map_cursor_desc
    bsr.w   draw_map_bearing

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

; Redraw only the old & new cursor cells + sector coords/description (instant!)
; Input: d0.w = dx, d1.w = dy
map_step_cursor:
    movem.l d0-d7/a0-a4,-(sp)
    move.w  d0,d6
    move.w  d1,d7
    move.w  $794e.w,d0
    lsl.w   #5,d0
    lea     visited_islands,a4
    adda.w  d0,a4

    ; Erase old cursor cell by redrawing that single 8x8 cell cleanly
    move.w  map_cx(pc),d5
    move.w  map_cy(pc),d4
    move.w  d6,-(sp)
    move.w  d4,d6
    bsr.w   draw_map_cell
    move.w  (sp)+,d6

    ; Update map_cx, map_cy
    add.w   d6,map_cx
    andi.w  #15,map_cx
    add.w   d7,map_cy
    andi.w  #15,map_cy

    ; Draw new orange 8x8 cursor box
    move.w  map_cx(pc),d0
    lsl.w   #3,d0
    addq.w  #6,d0
    move.w  map_cy(pc),d1
    lsl.w   #3,d1
    addq.w  #4,d1
    moveq   #8,d2
    moveq   #14,d4
    bsr.w   map_draw_box

    ; Fast-clear XX-XX sector digits (192..223, y=42..49 -> x=192 -> +96, 4 longs/row)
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

    ; Fast-clear cursor description (x=144..319 = +72, 22 longs/row, y=68..75)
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
    bsr.w   draw_map_bearing
    movem.l (sp)+,d0-d7/a0-a4
    rts

; Draw cursor description at (144, 68), a4 = visited_islands[island]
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
    move.w  $794e.w,d2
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
    moveq   #68,d1
    bsr.w   map_draw_str
    rts

; Redraw single 8x8 map cell (d5.w=sx, d6.w=sy, a4=visited_bitmap)
draw_map_cell:
    movem.l d0-d7/a0-a3,-(sp)
    move.w  d6,d7
    lsl.w   #4,d7
    or.w    d5,d7               ; sid
    move.w  d5,d0
    lsl.w   #3,d0
    addq.w  #6,d0               ; px
    move.w  d6,d1
    lsl.w   #3,d1
    addq.w  #4,d1               ; py
    movem.w d0-d1,-(sp)

    ; Clear 8x8 cell to black first (removes old cursor border on unvisited cells)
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
    bra.w   .dmc_plr
.dmc_vis:
    movem.w (sp),d0-d1
    moveq   #8,d2
    moveq   #8,d3
    moveq   #10,d4
    bsr.w   map_fill_rect
    move.w  d7,d4
    lsl.w   #2,d4
    lea     $1e000,a0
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
    lea     $1e000,a0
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
    lea     $abdc.l,a0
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
    move.w  $794e.w,d2
    bsr.w   find_island_lmk
    cmpa.w  #0,a0
    beq.s   .dmc_tp
    movem.w (sp),d0-d1
    addq.w  #2,d0
    addq.w  #2,d1
    moveq   #4,d2
    moveq   #4,d3
    moveq   #14,d4
    bsr.w   map_fill_rect
.dmc_tp:
    move.w  $794e.w,d4
    moveq   #0,d3               ; k = 0..9
.dmc_tplp:
    move.w  d3,d2
    addi.w  #64,d2
    lsl.w   #2,d2
    lea     $6fa9.w,a0
    cmp.b   (a0,d2.w),d4
    bne.s   .dmc_tpnx
    move.w  d4,d0
    add.w   d0,d0
    lea     island_x0(pc),a0
    move.w  (a0,d0.w),d1
    lea     $63a8.w,a0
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
    lea     $6ba8.w,a0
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
    move.l  $7a2c.w,d0
    swap    d0
    andi.w  #15,d0
    cmp.w   d5,d0
    bne.s   .dmc_done
    move.l  $7a34.w,d0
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

    ; --- Gamma System Lineup (11 bodies at y=50) ---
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
    lea     $81dc.l,a0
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
    moveq   #0,d6               ; idx = 0..10
.sb_lp:
    moveq   #0,d0
    move.b  (a3),d0             ; x_half -> x = d0*2
    add.w   d0,d0
    moveq   #50,d1              ; cy = 50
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
    move.b  1(a3),d2            ; radius
    moveq   #0,d4
    move.b  2(a3),d4            ; color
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

    ; --- Zoomed Planet + Moons View ---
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
    lea     $81dc.l,a0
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
    adda.w  d0,a3               ; a3 = parent body

    ; Draw parent planet large at (44, 50, r=16) or red X if destroyed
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
    ; Draw its moons at x = 104 + i*44, y = 50
    moveq   #0,d5
    move.b  3(a3),d5            ; n_moons
    moveq   #0,d0
    move.b  4(a3),d0            ; first_moon_idx
    lsl.w   #3,d0               ; * 8 bytes per moon
    lea     sys_moons(pc),a4
    adda.w  d0,a4
    moveq   #0,d6               ; i = 0..n_moons-1
    moveq   #104,d3             ; cur_x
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
    move.b  1(a4),d2            ; r
    moveq   #0,d4
    move.b  2(a4),d4            ; col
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
; space_hit_test() -> d0.w = body/moon index (0..N), or -1 if none
space_hit_test:
    movem.l d1-d6/a3-a4,-(sp)
    move.w  cursor_x(pc),d2
    move.w  cursor_y(pc),d3
    tst.b   space_mode
    bne.s   .sht_moons

    ; System view: 11 bodies at (x_half*2, 50)
    lea     sys_bodies(pc),a3
    moveq   #0,d6
.sht_slp:
    moveq   #0,d0
    move.b  (a3),d0
    add.w   d0,d0               ; cx
    moveq   #0,d1
    move.b  1(a3),d1            ; r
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
    ; Parent planet at (44, 50), hit radius 20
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
    move.b  3(a3),d6            ; n_moons
    beq.s   .sht_none
    moveq   #0,d0
    move.b  4(a3),d0            ; first_moon
    lsl.w   #3,d0
    lea     sys_moons(pc),a4
    adda.w  d0,a4
    moveq   #1,d4               ; moon index 1..n_moons
    moveq   #104,d0             ; cx = 104 + (d4-1)*44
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

; Save 8x8 word-aligned strip under (cursor_x, cursor_y) and draw 7x7 pointer
cursor_show:
    movem.l d0-d6/a0-a2,-(sp)
    tst.b   cursor_drawn
    bne.w   .cs_done
    move.w  cursor_x(pc),d0
    move.w  cursor_y(pc),d1
    move.w  d0,d2
    lsr.w   #4,d2
    lsl.w   #3,d2               ; word-aligned byte offset (0..152)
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
    moveq   #7,d4               ; up to 8 rows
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
    ; Draw 7x7 pointer: black (0) outline then white (8) interior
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
    moveq   #6,d3               ; 7 rows
.cbm_row:
    cmpi.w  #136,d6
    bhs.s   .cbm_done
    move.b  (a2)+,d2
    moveq   #6,d7               ; 7 cols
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
; Hook 6: Space Autopilot Controller ($0598aa, replaces jsr $51e88.l)
; ---------------------------------------------------------------------------
hook_space_autopilot:
    jsr     $00051e88.l         ; call original world/orbit update first
    tst.b   ap_cut_req
    beq.s   .hsa_chk
    clr.b   ap_cut_req
    move.l  #$ff001000,$7bac.w  ; cut throttle to 0
    clr.w   $7a1c.w
.hsa_chk:
    tst.b   ap_active
    beq.w   .hsa_ret
    ; Manual joystick override?
    move.b  $79c2.w,d0
    andi.b  #$8f,d0
    beq.s   .hsa_no_joy
    clr.b   ap_active
    rts
.hsa_no_joy:
    tst.w   $790e.w             ; escape/crash sequence active?
    bne.w   .hsa_ret
    movem.l d0-d7/a0,-(sp)
    moveq   #0,d0
    move.b  ap_target_pid(pc),d0
    lsl.w   #2,d0
    movea.w d0,a0
    tst.l   $626a(a0)           ; target destroyed (Y < 0)?
    bpl.s   .hsa_alive
    clr.b   ap_active
    move.l  #$ff001000,$7bac.w
    clr.w   $7a1c.w
    bra.w   .hsa_done
.hsa_alive:
    move.l  $5f40(a0),d1
    sub.l   $799a.w,d1          ; dx = planet_X - player_X
    move.l  $626a(a0),d2
    sub.l   $799e.w,d2          ; dy = planet_Y - player_Y
    move.l  $5fc0(a0),d3
    sub.l   $79a2.w,d3          ; dz = planet_Z - player_Z

    ; Compute max_abs = max(|dx|, |dy|, |dz|)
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
    ; Dialis (pid == 0) cannot be entered -> stop at safe solar orbit
    tst.b   ap_target_pid
    bne.s   .ha_scale
    cmpi.l  #36000,d4
    bge.s   .ha_scale
    clr.b   ap_active
    move.l  #$ff001000,$7bac.w
    clr.w   $7a1c.w
    bra.w   .hsa_done

    ; Scale dx, dy, dz down until max_abs <= 2047
.ha_scale:
    cmpi.l  #2047,d4
    ble.s   .ha_scaled
    asr.l   #1,d1
    asr.l   #1,d2
    asr.l   #1,d3
    lsr.l   #1,d4
    bra.s   .ha_scale
.ha_scaled:
    ; target_yaw = atan2_1024(-dx, -dz)
    move.w  d1,d0
    neg.w   d0
    move.w  d3,d4
    neg.w   d4
    movem.w d1-d3,-(sp)
    move.w  d4,d1
    bsr.w   atan2_1024
    move.w  d0,d6               ; d6 = target_yaw (0..1023)
    movem.w (sp)+,d1-d3

    ; horiz = max(|dx|, |dz|) + (min(|dx|, |dz|) >> 1)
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
    ; target_pitch = ($200 - signed_atan2_1024(dy, horiz)) clamped [$140..$2c0]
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
    ; Slew yaw ($7ac2.w) toward d6 (max +-12/frame)
    sub.w   $7ac2.w,d6
    andi.w  #$3ff,d6
    cmpi.w  #512,d6
    blt.s   .yw_sg
    subi.w  #1024,d6
.yw_sg:
    move.w  d6,d4               ; save err_yaw
    cmpi.w  #12,d6
    ble.s   .yw_lo
    moveq   #12,d6
    bra.s   .yw_ap
.yw_lo:
    cmpi.w  #-12,d6
    bge.s   .yw_ap
    moveq   #-12,d6
.yw_ap:
    add.w   $7ac2.w,d6
    andi.w  #$3ff,d6
    move.w  d6,$7ac2.w

    ; Slew pitch ($7ac0.w) toward d7 (max +-8/frame)
    sub.w   $7ac0.w,d7
    move.w  d7,d5               ; save err_pitch
    cmpi.w  #8,d7
    ble.s   .pt_lo
    moveq   #8,d7
    bra.s   .pt_ap
.pt_lo:
    cmpi.w  #-8,d7
    bge.s   .pt_ap
    moveq   #-8,d7
.pt_ap:
    add.w   $7ac0.w,d7
    andi.w  #$3ff,d7
    move.w  d7,$7ac0.w

    ; Zero angular velocity rates so $587d8 doesn't drift
    move.l  #$ff001000,$7970.w
    move.l  #$ff001000,$7974.w

    ; Throttle: rotate in place if misaligned, else max power ($000d1000)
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
    move.l  #$000d1000,$7bac.w
    bra.s   .th_done
.th_wait:
    move.l  #$ff001000,$7bac.w
.th_done:
    clr.w   $7a1c.w
.hsa_done:
    movem.l (sp)+,d0-d7/a0
.hsa_ret:
    rts

; atan2_1024(d0.w = dx, d1.w = dy) -> d0.w in 0..1023
atan2_1024:
    movem.l d1-d5/a0,-(sp)
    move.w  d0,d2               ; signed dx
    move.w  d1,d3               ; signed dy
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
    ; ay >= ax: ang = tbl[(ax*16 + ay/2) / ay]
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
    ; ax > ay: ang = 256 - tbl[(ay*16 + ax/2) / ax]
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
    bpl.s   .at_done            ; dx >= 0, dy >= 0 -> ang
    move.w  #512,d1
    sub.w   d0,d1               ; dx >= 0, dy < 0 -> 512 - ang
    move.w  d1,d0
    bra.s   .at_done
.at_w:
    tst.w   d3
    bmi.s   .at_sw
    move.w  #1024,d1
    sub.w   d0,d1               ; dx < 0, dy >= 0 -> (1024 - ang) & $3ff
    andi.w  #$3ff,d1
    move.w  d1,d0
    bra.s   .at_done
.at_sw:
    addi.w  #512,d0             ; dx < 0, dy < 0 -> 512 + ang
.at_done:
    movem.l (sp)+,d1-d5/a0
    rts

atan_1024_tbl:
    dc.b    0,10,20,30,40,49,58,67,75,83,91,98,105,111,117,123,128
    even

; ---------------------------------------------------------------------------
; On-Screen Autopilot Indicator (drawn onto $42c00.l back buffer in space)
; Space viewport palette: 0=black, 13=$432, 14=$411 (red), 15=$777 (white)
; ---------------------------------------------------------------------------
draw_ap_indicator:
    movem.l d0-d4/a0,-(sp)
    move.l  ovl_screen(pc),-(sp)
    move.l  $42c00.l,ovl_screen

    ; Black bar (6, 3, 308, 11) + grey/brown border (color 13)
    moveq   #6,d0
    moveq   #3,d1
    move.w  #308,d2
    moveq   #11,d3
    moveq   #0,d4
    bsr.w   map_fill_rect

    ; Top & bottom 1px border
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

    ; Blinking status square (10, 6, 5, 5): color 15 (white) / 14 (red)
    moveq   #15,d4
    btst    #4,$51d99.l
    beq.s   .dai_sq
    moveq   #14,d4
.dai_sq:
    moveq   #10,d0
    moveq   #6,d1
    moveq   #5,d2
    moveq   #5,d3
    bsr.w   map_fill_rect

    ; "AUTOPILOT: <TARGET>" in bright white (color 15)
    lea     str_ap_hud(pc),a0
    moveq   #19,d0
    moveq   #5,d1
    moveq   #15,d4
    bsr.w   map_draw_str

    moveq   #0,d0
    move.b  ap_target_pid(pc),d0
    lsl.w   #3,d0
    lea     $81dc.l,a0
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

; ---------------------------------------------------------------------------
; Quick Save / Load Toast Banner (drawn onto $42c00.l back buffer)
; ---------------------------------------------------------------------------
draw_qs_toast:
    movem.l d0-d7/a0-a1,-(sp)

    ; Pick brightest (d4) & darkest (d5) color from live 16-entry palette ($7c14.w)
    moveq   #15,d4
    moveq   #0,d5
    movea.l $7c14.w,a0
    cmpa.w  #0,a0
    beq.s   .dqt_pal_ok
    moveq   #-1,d6              ; best bright
    move.w  #$7fff,d7           ; best dark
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

    ; Dark background bar (84, 121, 152, 11)
    move.w  d4,-(sp)
    moveq   #84,d0
    moveq   #121,d1
    move.w  #152,d2
    moveq   #11,d3
    move.w  d5,d4
    bsr.w   map_fill_rect
    move.w  (sp)+,d4

    ; Format message into str_buf with slot digit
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

; Draw or erase (d4.w=color: 8=white, 0=black) selection box in current space_mode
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

; Clear & redraw selected body name, moon count, and description (y=80..105)
draw_space_sel_info:
    movem.l d0-d4/a0-a1/a3-a4,-(sp)
    ; Fast-clear 26 full scanlines (y=80..105, 26*40 longs = 1040 longs)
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
    lea     $81dc.l,a0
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
    lea     $81dc.l,a0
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
    lea     $81dc.l,a0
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

; is_body_dead(d0.b=planet_id) -> d0.w = 1 (NE) if destroyed ($626a+pid*4 < 0), 0 (EQ) if alive
is_body_dead:
    move.l  a0,-(sp)
    andi.w  #$00ff,d0
    lsl.w   #2,d0
    movea.w d0,a0
    tst.w   $626a(a0)
    smi     d0
    andi.w  #1,d0
    movea.l (sp)+,a0
    rts

; calc_dead_mask() -> d0.l = 30-bit mask (bit pid = 1 if body pid is destroyed)
calc_dead_mask:
    movem.l d1/a0,-(sp)
    moveq   #0,d0
    moveq   #29,d1
    lea     $626a+(29*4).w,a0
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

; is_in_space() -> Z=0 (NE) if in space, Z=1 (EQ) if on a valid island
is_in_space:
    tst.w   $7aa8.w
    bmi.s   .iis_yes
    cmpi.w  #$78,$7aa8.w
    bhs.s   .iis_yes
    tst.l   $7894.w
    beq.s   .iis_yes
    tst.w   $794e.w
    beq.s   .iis_yes
    cmpi.w  #63,$794e.w
    bhi.s   .iis_yes
    moveq   #0,d0
    rts
.iis_yes:
    moveq   #1,d0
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
    moveq   #0,d0
    move.b  inv_sel(pc),d0
    cmp.w   d7,d0
    blo.s   .inv_sel_ok
    clr.b   inv_sel
.inv_sel_ok:
    moveq   #0,d6               ; i = 0..count-1
    moveq   #22,d1
.inv_lp:
    moveq   #8,d4
    tst.w   d6
    bne.s   .inv_chk_sel
    moveq   #5,d4               ; active equipped item in slot 1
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
    lea     str_inv_hint(pc),a0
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
; Tab 4: Controls Quick-Reference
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

    lea     dam_key_lines(pc),a1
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
; Map Waypoint Bearing & Distance from Player Local Sector ($7a2c, $7a34)
; ---------------------------------------------------------------------------
draw_map_bearing:
    movem.l d0-d7/a0-a1,-(sp)
    move.w  #144,d0
    moveq   #86,d1
    move.w  #172,d2
    moveq   #10,d3
    moveq   #0,d4
    bsr.w   map_fill_rect

    move.l  $7a2c.w,d0
    swap    d0
    andi.w  #15,d0              ; px
    move.l  $7a34.w,d1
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
    moveq   #86,d1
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
    ; Compute octant angle [0..90] from East-West axis
    cmp.w   d5,d4
    blo.s   .dmb_y_dom
    ; ax >= ay: idx = (ay*16 + ax/2) / ax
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
    ; ay > ax: angle = 90 - atan(ax/ay)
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
    addi.w  #90,d0              ; SE: 90 + angle
    bra.s   .dmb_brg_ok
.dmb_ne:
    move.w  #90,d6
    sub.w   d0,d6               ; NE: 90 - angle
    move.w  d6,d0
    bra.s   .dmb_brg_ok
.dmb_w:
    tst.w   d3
    bmi.s   .dmb_nw
    move.w  #270,d6
    sub.w   d0,d6               ; SW: 270 - angle
    move.w  d6,d0
    bra.s   .dmb_brg_ok
.dmb_nw:
    addi.w  #270,d0             ; NW: 270 + angle
    cmpi.w  #360,d0
    blo.s   .dmb_brg_ok
    subi.w  #360,d0
.dmb_brg_ok:
    move.w  d0,d6               ; save bearing 0..359 in d6

    ; Integer sqrt((dx^2 + dy^2) * 100) for distance in tenths
    mulu.w  d4,d4
    mulu.w  d5,d5
    add.w   d4,d5
    mulu.w  #100,d5             ; d5.l <= 45000
    moveq   #0,d7
.dmb_sq:
    addq.w  #1,d7
    move.w  d7,d0
    mulu.w  d0,d0
    cmp.l   d5,d0
    bls.s   .dmb_sq
    subq.w  #1,d7               ; d7.w = distance in tenths

    ; Draw "BRG:" + 3-digit bearing + 2-char compass
    lea     str_brg(pc),a0
    move.w  #144,d0
    moveq   #86,d1
    moveq   #9,d4
    bsr.w   map_draw_str

    move.w  d6,d2
    move.w  #168,d0
    moveq   #86,d1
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
    moveq   #86,d1
    moveq   #9,d4
    bsr.w   map_draw_str

    ; Draw "DST:" + XX.X
    lea     str_dst(pc),a0
    move.w  #210,d0
    moveq   #86,d1
    moveq   #9,d4
    bsr.w   map_draw_str

    move.w  d7,d0
    ext.l   d0
    divu.w  #10,d0              ; low=int, high=tenths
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
    moveq   #86,d1
    moveq   #9,d4
    bsr.w   map_draw_str

.dmb_done:
    movem.l (sp)+,d0-d7/a0-a1
    rts

; ---------------------------------------------------------------------------
; Title Screen Credit Stamp ($0ba004): draws ENHANCED BY DAD_PRG V1.0 onto $78000
; ---------------------------------------------------------------------------
stamp_title_credit:
    movem.l d0-d7/a0-a2,-(sp)
    move.l  ovl_screen(pc),-(sp)
    move.l  #$78000,ovl_screen

    ; Scan 16-entry palette at $7fd00 for brightest (d4) & darkest (d5) color
    lea     $7fd00.l,a0
    moveq   #0,d4               ; brightest idx
    moveq   #-1,d6              ; best bright score
    moveq   #0,d5               ; darkest idx
    move.w  #$7fff,d7           ; best dark score
    moveq   #0,d3
.stc_pal:
    move.w  (a0)+,d0
    move.w  d0,d1
    andi.w  #7,d1               ; B
    move.w  d0,d2
    lsr.w   #4,d2
    andi.w  #7,d2               ; G
    add.w   d2,d1
    lsr.w   #8,d0
    andi.w  #7,d0               ; R
    add.w   d0,d1               ; luma = R+G+B (0..21)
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

; map_draw_dec3(d0.w=x, d1.w=y, d2.w=val 0..256, d4.w=color)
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

; map_fill_circle(d0.w=cx, d1.w=cy, d2.w=r, d4.w=color)
map_fill_circle:
    movem.l d0-d7,-(sp)
    move.w  d0,d5               ; cx
    move.w  d1,d6               ; cy
    move.w  d2,d7               ; r
    mulu.w  d2,d2               ; r^2 in d2
    move.w  d7,d3
    neg.w   d3                  ; dy = -r..+r
.mfc_y:
    move.w  d3,d0
    muls.w  d3,d0               ; dy^2
    move.w  d2,d1
    sub.w   d0,d1               ; r^2 - dy^2
    bmi.s   .mfc_ny
    ; Find max dx >= 0 with dx^2 <= r^2 - dy^2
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
    addq.w  #1,d2               ; w = 2*dx + 1
    move.w  d5,d4
    sub.w   d0,d4               ; x = cx - dx
    move.w  d6,d1
    add.w   d3,d1               ; y = cy + dy
    move.w  d4,d0
    move.l  24(sp),d4           ; saved d4 (color)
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
    dc.w    $ffff               ; < 0 -> skip Damocles horizon Timer B split!

tab_ptrs:
    dc.l    str_tab_map,str_tab_inv,str_tab_log,str_tab_tel,str_tab_key

str_tab_map:        dc.b    "M:MAP",0
str_tab_inv:        dc.b    "I:INV",0
str_tab_log:        dc.b    "H:LOG",0
str_tab_tel:        dc.b    "T:TEL",0
str_tab_key:        dc.b    "?:KEY",0
str_key_title:      dc.b    "CONTROLS",0
str_pos_here:       dc.b    "POS: HERE (PLAYER)",0
str_brg:            dc.b    "BRG:",0
str_dst:            dc.b    "DST:",0
str_credit:         dc.b    "ENHANCED BY DAD_PRG V1.2",0
compass8_tbl:       dc.b    "N ",0,"NE",0,"E ",0,"SE",0,"S ",0,"SW",0,"W ",0,"NW",0
atan_oct_tbl:       dc.b    0,4,7,11,14,17,21,24,27,29,32,35,37,39,41,43,45
str_dam_k1:         dc.b    "JOY: MOVE / STEER  FIRE: MISSILE",0
str_dam_k2:         dc.b    "1-9,0: SPEED  F1-F10: REV  SPC: STOP",0
str_dam_k3:         dc.b    "B: BOARD  L: LEAVE  R: RUN  ESC: SPACE",0
str_dam_k4:         dc.b    "ARROWS: INV/USE  RET: PAUSE  HELP: MENU",0
str_dam_k5:         dc.b    "SHF+F1-F4: QSAVE  SHF+F5-F8: QLOAD",0
str_dam_k6:         dc.b    "M/I/H/T/?: TABS  TAB: NEXT  A: AP OFF",0
str_dam_k7:         dc.b    "SPACE MAP: CLICK/A:AP  RCLICK:MOONS",0
str_qs_saved:       dc.b    "QUICK SAVED SLOT #",0
str_qs_loaded:      dc.b    "QUICK LOADED SLOT #",0
str_qs_empty:       dc.b    "SLOT # EMPTY",0
    even
dam_key_lines:
    dc.l    str_dam_k1,str_dam_k2,str_dam_k3,str_dam_k4,str_dam_k5,str_dam_k6,str_dam_k7,0
str_sector:         dc.b    "SECTOR:",0
str_dash:           dc.b    "-",0
str_hdg:            dc.b    "HDG:",0
hdg_chars:          dc.b    "NWSE"
str_city_sec:       dc.b    "CITY SECTOR",0
str_open_ter:       dc.b    "OPEN TERRAIN",0
str_explored:       dc.b    "EXPLORED:",0
str_of256:          dc.b    "/256",0
str_unexp:          dc.b    "UNEXPLORED",0
str_arrows:         dc.b    "ARROWS: INSPECT",0
str_close:          dc.b    "TAB:SWITCH ESC:CLOSE",0
str_gamma_hdr:      dc.b    "GAMMA SOLAR SYSTEM",0
str_moons_lbl:      dc.b    "MOONS (UP/RET:ZOOM)",0
str_sp_sys_hint:    dc.b    "CLICK/A:AUTOPILOT RCLICK/UP:MOONS",0
str_sp_moon_hint:   dc.b    "CLICK/A:AUTOPILOT RCLICK/DN:SYS",0
str_ap_short:       dc.b    "AP:",0
str_ap_off:         dc.b    "[OFF]",0
str_back_btn:       dc.b    "[BACK]",0
str_body_destroyed: dc.b    "DESTROYED",0
str_ap_hud:         dc.b    "AUTOPILOT:",0
str_ap_cancel:      dc.b    "[A/SPC:OFF]",0
str_on_foot:        dc.b    "ON FOOT",0
str_in_craft:       dc.b    "IN CRAFT",0
str_top_gt:         dc.b    ">",0
str_inv_empty:      dc.b    "NO ITEMS CARRIED",0
str_inv_hint:       dc.b    "U/D:SEL RET:EQUIP TAB:SWITCH ESC:CLOSE",0
str_log_empty:      dc.b    "NO MESSAGES LOGGED",0
str_carried:        dc.b    "CARRIED IN INVENTORY",0
str_tab_hint:       dc.b    "TAB/M/I/H/T: SWITCH  ESC/SPACE: CLOSE",0
    even

; Gamma System 11 primary bodies: (x_half, r, col, n_moons, first_moon, planet_id, pad, pad), desc_ptr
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

; 19 moons: (planet_id, r, col, pad), desc_ptr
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
inv_sel:            dc.b    0
tt_fix_pending:     dc.b    0
tt_vbl_div:         dc.b    0
has_vbaselow:       dc.b    0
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
island_planet:      ds.b    64
island_x0:          ds.w    64
island_z0:          ds.w    64
visited_islands     equ     $0c7000
ovl_save_buf        equ     $0c8000
