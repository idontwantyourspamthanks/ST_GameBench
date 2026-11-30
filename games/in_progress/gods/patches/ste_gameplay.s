; Gods Enhanced v1.1 — Gameplay Overhaul Module (STE / Mega STE / ST)
; 1. Directional Look-Ahead Camera + Vertical Peek (Up/Down)
; 2. 25 fps Sprite Position Interpolation (Phase 0 -> Phase 1 -> Phase 2)
; (Control polish & enemy hit-flash/AI hooks added below!)

; ---------------------------------------------------------------------------
; 1. Directional Look-Ahead + Vertical Peek Camera (hooks $12d82)
; Entered from $12d82 when $4fa.w == 0 (normal gameplay; cutscenes untouched!).
; On entry: $35e.w = hero_x, $360.w = hero_y, $4d6.w = cam_x, $4d8.w = cam_y.
; Exits to $12dfc (restores all regs except d0/d1/d3 which $12dfc ignores).
; ---------------------------------------------------------------------------
cam_face_dir:   dc.w    1               ; +1 = right, -1 = left
cam_look_x:     dc.w    0               ; smoothed horizontal look-ahead (-44..+44)
cam_peek_y:     dc.w    0               ; smoothed vertical peek (-40..+44)
cam_peek_hold:  dc.w    0               ; hold counter for vertical peek
cam_prev_hy:    dc.w    0               ; previous hero_y (detect climbing/falling)

; Coyote time & jump input buffer state
coyote_cnt:     dc.w    0               ; ticks remaining after walking off a ledge
jump_buf:       dc.w    0               ; buffered jump ticks when Up pressed near landing
prev_up:        dc.w    0               ; previous tick Up bit for rising-edge detect

; Enemy hit-flash & micro-recoil state
hit_wx:         dc.w    0               ; world X of last hit monster
hit_wy:         dc.w    0               ; world Y of last hit monster
hit_timer:      dc.w    0               ; frames remaining (3..1; >=2 = white flash, >=1 = recoil)
hit_dir:        dc.w    0               ; recoil offset (+3 or -3 px away from hero)
spr_is_flash:   dc.w    0               ; per-sprite flag set inside ste_spr32_mask
furn_last_tx:   dc.w    -1              ; last ($4d6.w & $ffe0) for reliable furniture activation

; Hook at $043ca (replaces 8 bytes: move.w $4d6.w,d0; andi.w #$1f,d0)
; Stock Gods only re-activated switches & spikes when ($4d6 & 31) == 0, which missed
; boundaries whenever smooth look-ahead stepped by non-multiples of 4!
; Now triggers $043da whenever ($4d6 & $ffe0) changes (or vertical |$4d8 - $428| >= 32).
ste_furn_check:
        move.w  $4d6.w,d0
        andi.w  #$ffe0,d0
        cmp.w   furn_last_tx(pc),d0
        beq.s   .fc_same_x
        move.w  d0,furn_last_tx
        jmp     $0043da                 ; column changed -> activate all switches & spikes!
.fc_same_x:
        jmp     $0043b6                 ; check vertical delta |$4d8 - $428| >= 32!

; Hook at $12470 (replaces move.w #$c,$31a.w): hero just walked off a ledge -> start coyote window!
ste_coyote_start:
        move.w  #$c,$31a.w
        move.w  #4,coyote_cnt           ; 4 sim ticks (~0.24s) of coyote jump forgiveness!
        rts

; Hook at $00d906 (replaces 8 bytes: movem.l (a7)+,a0-a2; movem.w (a7),d2-d3)
; Entered when a monster survives a weapon hit; (d2, d3) = monster world (X, Y)!
ste_enemy_hit:
        movem.l (a7)+,a0-a2
        movem.w (a7),d2-d3
        move.w  d2,hit_wx
        move.w  d3,hit_wy
        move.w  #3,hit_timer            ; 3 rendered frames of arcade hit-flash + recoil!
        cmp.w   $35e.w,d2               ; monster right of hero?
        bge.s   .eh_r
        move.w  #-3,hit_dir             ; recoil left
        jmp     $00d90e
.eh_r:
        move.w  #3,hit_dir              ; recoil right
        jmp     $00d90e

ste_cam_update:
        movem.l d2/d4-d5,-(a7)

        ; --- Update facing direction from joystick Left/Right ($3a4.b) ---
        move.b  $3a4.w,d4
        btst    #3,d4                   ; Right pressed?
        beq.s   .chk_left
        move.w  #1,cam_face_dir
        bra.s   .dir_ok
.chk_left:
        btst    #2,d4                   ; Left pressed?
        beq.s   .dir_ok
        move.w  #-1,cam_face_dir
.dir_ok:
        ; --- Jump input buffer (3 ticks) + Coyote time (4 ticks) ---
        moveq   #0,d2
        btst    #0,d4                   ; Up (Jump) pressed?
        beq.s   .up_rel
        moveq   #1,d2
        tst.w   prev_up
        bne.s   .up_held
        move.w  #3,jump_buf             ; rising edge of Up -> buffer jump for 3 ticks!
        bra.s   .up_done
.up_rel:
        tst.w   jump_buf
        beq.s   .up_done
        subq.w  #1,jump_buf
        bra.s   .up_done
.up_held:
        tst.w   jump_buf
        beq.s   .up_done
        subq.w  #1,jump_buf
.up_done:
        move.w  d2,prev_up

        ; Coyote jump: if walking off a ledge ($31a == $c) with coyote_cnt > 0 and Up/jump_buf!
        tst.w   coyote_cnt
        beq.s   .coy_done
        cmpi.w  #$c,$31a.w
        bne.s   .coy_clr
        subq.w  #1,coyote_cnt
        tst.w   jump_buf
        bne.s   .do_coy_jump
        tst.w   d2
        beq.s   .coy_done
.do_coy_jump:
        ; Trigger authentic Gods jump state ($126b2/$126c8)
        move.w  $35e.w,$396.w
        clr.w   $4ea.w
        clr.w   coyote_cnt
        clr.w   jump_buf
        tst.w   cam_face_dir
        bmi.s   .cj_left
        move.w  #$8,$31a.w              ; jump right
        move.w  #$d,$318.w
        bra.s   .coy_done
.cj_left:
        move.w  #$9,$31a.w              ; jump left
        move.w  #$c,$318.w
        bra.s   .coy_done
.coy_clr:
        clr.w   coyote_cnt
.coy_done:
        ; Smoothly ease cam_look_x toward +/-44 px by +/-3 px/tick
        move.w  #44,d5
        tst.w   cam_face_dir
        bpl.s   .lx_tgt
        neg.w   d5                      ; -44 when facing left
.lx_tgt:
        move.w  cam_look_x(pc),d2
        cmp.w   d5,d2
        beq.s   .lx_done
        blt.s   .lx_inc
        subq.w  #3,d2
        cmp.w   d5,d2
        bge.s   .lx_set
        move.w  d5,d2
        bra.s   .lx_set
.lx_inc:
        addq.w  #3,d2
        cmp.w   d5,d2
        ble.s   .lx_set
        move.w  d5,d2
.lx_set:
        move.w  d2,cam_look_x
.lx_done:

        ; --- Horizontal camera follow: target_x = clamp(hero_x - 144 + cam_look_x, 0, $ec0) ---
        move.w  $35e.w,d3
        subi.w  #144,d3
        add.w   cam_look_x(pc),d3
        bpl.s   .tx_min_ok
        moveq   #0,d3
.tx_min_ok:
        cmpi.w  #$0ec0,d3
        ble.s   .tx_max_ok
        move.w  #$0ec0,d3
.tx_max_ok:
        ; Move $4d6.w toward target_x by up to +/-4 px/tick (smooth & HW-scroll safe!)
        move.w  $4d6.w,d2
        sub.w   d2,d3                   ; d3 = delta = target_x - cam_x
        beq.s   .hx_done
        cmpi.w  #4,d3
        ble.s   .hx_chk_neg
        moveq   #4,d3
        bra.s   .hx_apply
.hx_chk_neg:
        cmpi.w  #-4,d3
        bge.s   .hx_apply
        moveq   #-4,d3
.hx_apply:
        add.w   d3,$4d6.w
.hx_done:

        ; --- Vertical peek (hold Up or Down while standing still & not climbing) ---
        move.w  $360.w,d2
        cmp.w   cam_prev_hy(pc),d2
        bne.s   .peek_cancel            ; climbing/jumping/falling -> cancel peek
        move.b  d4,d5
        andi.b  #$0c,d5                 ; moving left/right?
        bne.s   .peek_cancel
        move.b  d4,d5
        andi.b  #$03,d5                 ; Up (1) or Down (2)?
        beq.s   .peek_cancel
        cmpi.b  #$03,d5
        beq.s   .peek_cancel
        ; Holding pure Up or pure Down while still
        move.w  cam_peek_hold(pc),d3
        cmpi.w  #20,d3
        bge.s   .peek_active
        addq.w  #1,d3
        move.w  d3,cam_peek_hold
.peek_active:
        cmpi.w  #8,d3                   ; ~0.5s hold before panning
        blt.s   .peek_ease_zero
        moveq   #44,d5                  ; Down -> peek +44 px below
        btst    #1,d4
        bne.s   .peek_ease
        moveq   #-40,d5                 ; Up -> peek -40 px above
        bra.s   .peek_ease

.peek_cancel:
        clr.w   cam_peek_hold
.peek_ease_zero:
        moveq   #0,d5
.peek_ease:
        move.w  cam_peek_y(pc),d3
        cmp.w   d5,d3
        beq.s   .peek_done
        blt.s   .pk_inc
        subq.w  #4,d3
        cmp.w   d5,d3
        bge.s   .pk_set
        move.w  d5,d3
        bra.s   .pk_set
.pk_inc:
        addq.w  #4,d3
        cmp.w   d5,d3
        ble.s   .pk_set
        move.w  d5,d3
.pk_set:
        move.w  d3,cam_peek_y
.peek_done:
        move.w  d2,cam_prev_hy

        ; --- Vertical camera follow: target_y = clamp(hero_y - 72 + cam_peek_y, 0, $340) ---
        move.w  $360.w,d3
        subi.w  #72,d3
        add.w   cam_peek_y(pc),d3
        bpl.s   .ty_min_ok
        moveq   #0,d3
.ty_min_ok:
        cmpi.w  #$0340,d3
        ble.s   .ty_max_ok
        move.w  #$0340,d3
.ty_max_ok:
        ; Smooth exponential follow (same feel as stock Gods: delta/2, min +/-1)
        sub.w   $4d8.w,d3               ; delta = target_y - cam_y
        beq.s   .vy_done
        bgt.s   .vy_pos
        asr.w   #1,d3
        bne.s   .vy_add
        moveq   #-1,d3
        bra.s   .vy_add
.vy_pos:
        asr.w   #1,d3
        bne.s   .vy_add
        moveq   #1,d3
.vy_add:
        add.w   d3,$4d8.w
.vy_done:
        movem.l (a7)+,d2/d4-d5
        jmp     $012dfc
