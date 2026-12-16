; ===========================================================================
; jag_input.s — Jaguar Joypad 1 -> Damocles ST Joystick ($79c2) + Key ($0ba008)
; Called once per VI from jag_vbl_isr.
; Shared state at $1C0000 (Jaguar-only DRAM; ST low RAM $0390 is clobbered):
;   $0390.b = jag_ctrl_mode (0=Move, 1=Power/Lift, 2=Inv, 3=ItemPanel)
;   $0391.b = jag_pwr_lvl   (signed -10..+10, 0=Stop)
;   $0392.b = jag_floor_sel (0..11 lift G,1..10,B or 0..9 transporter)
;   $0393.b = jag_mode_sub  (0=Power, 1=Lift, 2=Transporter)
; Uses BSS: jag_joy_prev (long), jag_key2_hold (word), jag_key2_held (word)
; ===========================================================================

JAG_CTRL_MODE   .equ    $1C0000
JAG_PWR_LVL     .equ    $1C0001
JAG_FLOOR_SEL   .equ    $1C0002
JAG_MODE_SUB    .equ    $1C0003
JAG_K2_COOL     .equ    $1C0004

jag_poll_input:
    movem.l d0-d4/a0, -(sp)
    moveq   #0, d0
    moveq   #0, d3                  ; d3.l = 21-bit packed button state (active high)

    ; Row 0 ($81FE): D-pad + Pause + A -> bits 0..5
    move.w  #$81FE, JOYSTICK
    nop
    nop
    nop
    nop
    move.w  JOYSTICK, d0
    not.w   d0
    lsr.w   #8, d0
    andi.w  #$0F, d0                ; bits 0..3 = U, D, L, R
    move.w  d0, d3
    move.w  JOYBUTS, d2
    not.w   d2
    btst    #1, d2                  ; A -> bit 4
    beq.s   .no_a
    bset    #4, d3
.no_a:
    btst    #0, d2                  ; Pause -> bit 5
    beq.s   .row1
    bset    #5, d3

.row1:
    ; Row 1 ($81FD): *, 7, 4, 1 + B -> bits 6..10
    move.w  #$81FD, JOYSTICK
    nop
    nop
    nop
    nop
    move.w  JOYSTICK, d0
    not.w   d0
    lsr.w   #8, d0
    andi.w  #$0F, d0
    lsl.w   #6, d0                  ; bits 6..9 = *, 7, 4, 1
    or.w    d0, d3
    move.w  JOYBUTS, d2
    not.w   d2
    btst    #1, d2                  ; B -> bit 10
    beq.s   .row2
    bset    #10, d3

.row2:
    ; Row 2 ($81FB): 0, 8, 5, 2 + C -> bits 11..15
    move.w  #$81FB, JOYSTICK
    nop
    nop
    nop
    nop
    move.w  JOYSTICK, d0
    not.w   d0
    lsr.w   #8, d0
    andi.w  #$0F, d0
    lsl.w   #8, d0
    lsl.w   #3, d0                  ; bits 11..14 = 0, 8, 5, 2
    or.w    d0, d3
    move.w  JOYBUTS, d2
    not.w   d2
    btst    #1, d2                  ; C -> bit 15
    beq.s   .row3
    bset    #15, d3

.row3:
    ; Row 3 ($81F7): #, 9, 6, 3 + Option -> bits 16..20
    move.w  #$81F7, JOYSTICK
    nop
    nop
    nop
    nop
    move.w  JOYSTICK, d0
    not.w   d0
    lsr.w   #8, d0
    andi.l  #$0F, d0
    swap    d0                      ; bits 16..19 = #, 9, 6, 3
    or.l    d0, d3
    move.w  JOYBUTS, d2
    not.w   d2
    btst    #1, d2                  ; Option -> bit 20
    beq.s   .edges
    bset    #20, d3

.edges:
    move.l  jag_joy_prev, d4
    move.l  d3, jag_joy_prev
    not.l   d4
    and.l   d3, d4                  ; d4.l = newly pressed bits (0..20)

    jsr     $0ba00c.l               ; d0.b = ovl_active
    tst.b   d0
    beq.w   .in_game

    ; --- Overlay Open: explicit navigation, B/A tabs, C=act, OPT=close ---
    clr.b   $79c2.w
    tst.l   d4
    beq.w   .inp_done
    btst    #0, d4
    beq.s   .ov_d
    move.b  #$48, d0                ; Up
    jsr     $0ba008.l
.ov_d:
    btst    #1, d4
    beq.s   .ov_l
    move.b  #$50, d0                ; Down
    jsr     $0ba008.l
.ov_l:
    btst    #2, d4
    beq.s   .ov_r
    move.b  #$4B, d0                ; Left
    jsr     $0ba008.l
.ov_r:
    btst    #3, d4
    beq.s   .ov_c
    move.b  #$4D, d0                ; Right
    jsr     $0ba008.l
.ov_c:
    btst    #15, d4                 ; C -> Return (Act / Equip / AP / Save-Load)
    beq.s   .ov_b
    move.b  #$1C, d0
    jsr     $0ba008.l
.ov_b:
    btst    #10, d4                 ; B -> Tab Left
    beq.s   .ov_a
    move.b  #$4A, d0
    jsr     $0ba008.l
.ov_a:
    btst    #4, d4                  ; A -> Tab Right
    bne.s   .ov_tab_r
    btst    #16, d4                 ; # -> Tab Right
    beq.s   .ov_opt
.ov_tab_r:
    move.b  #$0F, d0
    jsr     $0ba008.l
.ov_opt:
    btst    #20, d4                 ; Option -> Esc (Close overlay)
    beq.w   .inp_done
    move.b  #$01, d0
    jsr     $0ba008.l
    bra.w   .inp_done

    ; --- In-Game ---
.in_game:
    ; 1. Key '1' (bit 9): tap = enter/confirm Mode 1; hold >=18 VBLs = stop ship
    btst    #9, d3
    beq.s   .k1_rel
    addq.w  #1, jag_key2_hold
    cmpi.w  #18, jag_key2_hold
    bne.s   .k2_chk
    move.b  #$39, d0                ; Space = Stop
    jsr     $0ba008.l
    clr.b   JAG_PWR_LVL
    clr.b   JAG_CTRL_MODE
    move.w  #1, jag_key2_held
    bra.s   .k2_chk
.k1_rel:
    tst.w   jag_key2_hold
    beq.s   .k1_clr
    tst.w   jag_key2_held
    bne.s   .k1_clr
    bsr.w   jag_k1_tap
.k1_clr:
    clr.w   jag_key2_hold
    clr.w   jag_key2_held

    ; 2. Key '2' (bit 14 rising): toggle Mode 2 (Inventory)
.k2_chk:
    tst.w   JAG_K2_COOL               ; debounce cooldown
    beq.s   .k2_go
    subq.w  #1, JAG_K2_COOL
    bra.w   .k3_chk
.k2_go:
    btst    #14, d4
    beq.w   .k3_chk
    move.w  #20, JAG_K2_COOL
    cmpi.b  #2, JAG_CTRL_MODE
    beq.s   .k2_m0
    move.b  #2, JAG_CTRL_MODE
    bra.w   .k3_chk
.k2_m0:
    clr.b   JAG_CTRL_MODE


    ; 3. Key '3' (bit 19 rising): Numpad Enter ($72) + toggle Mode 3 (Item Panel)
.k3_chk:
    btst    #19, d4
    beq.s   .misc_btns
    move.b  #$72, d0
    jsr     $0ba008.l
    cmpi.b  #3, JAG_CTRL_MODE
    beq.s   .k3_m0
    move.b  #3, JAG_CTRL_MODE
    bra.s   .misc_btns
.k3_m0:
    clr.b   JAG_CTRL_MODE

.misc_btns:
    btst    #20, d4                 ; Option -> 'M' (open overlay)
    beq.s   .mb_pause
    move.b  #$32, d0
    jsr     $0ba008.l
.mb_pause:
    btst    #5, d4                  ; Pause -> Return (Pause)
    beq.s   .mb_star
    move.b  #$1C, d0
    jsr     $0ba008.l
.mb_star:
    btst    #6, d4                  ; * -> 'A' (cancel autopilot)
    beq.s   .mode_disp
    move.b  #$1E, d0
    jsr     $0ba008.l

    ; 4. Mode-specific D-pad + ST Joystick byte d1 + Smart C
.mode_disp:
    moveq   #0, d1
    move.b  JAG_CTRL_MODE, d0
    beq.s   .m_move
    cmpi.b  #1, d0
    beq.s   .m_pwr
    cmpi.b  #2, d0
    beq.w   .m_inv
    bra.w   .m_panel

.m_move:
    move.w  d3, d1
    andi.w  #$0F, d1                ; D-pad U/D/L/R
    bra.w   .smart_c

.m_pwr:
    tst.b   JAG_MODE_SUB
    bne.s   .m_floor
    move.w  d3, d1
    andi.w  #$0C, d1                ; keep Left/Right steering
    btst    #0, d4                  ; Up -> increase power
    beq.s   .mp_dn
    move.b  JAG_PWR_LVL, d0
    cmpi.b  #10, d0
    bge.s   .mp_dn
    addq.b  #1, d0
    move.b  d0, JAG_PWR_LVL
    ext.w   d0
    addi.w  #10, d0
    lea     pwr_scancodes(pc), a0
    move.b  (a0, d0.w), d0
    jsr     $0ba008.l
.mp_dn:
    btst    #1, d4                  ; Down -> decrease power
    beq.w   .smart_c
    move.b  JAG_PWR_LVL, d0
    cmpi.b  #-10, d0
    ble.w   .smart_c
    subq.b  #1, d0
    move.b  d0, JAG_PWR_LVL
    ext.w   d0
    addi.w  #10, d0
    lea     pwr_scancodes(pc), a0
    move.b  (a0, d0.w), d0
    jsr     $0ba008.l
    bra.w   .smart_c

.m_floor:
    moveq   #11, d2                 ; max index for Lift (0..11)
    cmpi.b  #2, JAG_MODE_SUB
    bne.s   .mf_up
    moveq   #9, d2                  ; max index for Transporter (0..9)
.mf_up:
    btst    #0, d4
    beq.s   .mf_dn
    move.b  JAG_FLOOR_SEL, d0
    addq.b  #1, d0
    cmp.b   d2, d0
    bls.s   .mf_ust
    moveq   #0, d0
.mf_ust:
    move.b  d0, JAG_FLOOR_SEL
.mf_dn:
    btst    #1, d4
    beq.w   .smart_c
    move.b  JAG_FLOOR_SEL, d0
    subq.b  #1, d0
    bpl.s   .mf_dst
    move.b  d2, d0
.mf_dst:
    move.b  d0, JAG_FLOOR_SEL
    bra.s   .smart_c

.m_inv:
    btst    #0, d4
    beq.s   .mi_d
    move.b  #$48, d0
    jsr     $0ba008.l
.mi_d:
    btst    #1, d4
    beq.s   .mi_l
    move.b  #$50, d0
    jsr     $0ba008.l
.mi_l:
    btst    #2, d4
    beq.s   .mi_r
    move.b  #$4B, d0
    jsr     $0ba008.l
.mi_r:
    btst    #3, d4
    beq.s   .smart_c
    move.b  #$4D, d0
    jsr     $0ba008.l
    bra.s   .smart_c

.m_panel:
    btst    #2, d4                  ; Left -> Numpad '-' ($4A)
    beq.s   .mpn_r
    move.b  #$4A, d0
    jsr     $0ba008.l
.mpn_r:
    btst    #3, d4                  ; Right -> Numpad '+' ($4E)
    beq.s   .mpn_c
    move.b  #$4E, d0
    jsr     $0ba008.l
.mpn_c:
    btst    #15, d4                 ; C -> Numpad '*' ($66)
    beq.s   .store_joy
    move.b  #$66, d0
    jsr     $0ba008.l
    bra.s   .store_joy

    ; --- Smart C (Modes 0..2) ---
.smart_c:
    tst.w   $7ab0.w                 ; < 0 = on foot
    bpl.s   .sc_craft
    btst    #15, d3                 ; C held on foot -> Fire (OK / Yes)
    beq.s   .sc_brd
    bset    #7, d1
.sc_brd:
    btst    #15, d4                 ; C edge on foot -> 'B' (Board)
    beq.s   .store_joy
    move.b  #$30, d0
    jsr     $0ba008.l
    bra.s   .store_joy
.sc_craft:
    cmpi.l  #$ff001000, $7bac.w     ; stopped?
    bne.s   .sc_fire
    btst    #15, d4                 ; C edge when stopped -> 'L' (Leave)
    beq.s   .store_joy
    move.b  #$26, d0
    jsr     $0ba008.l
    bra.s   .store_joy
.sc_fire:
    btst    #15, d3                 ; C held when moving -> Fire missile
    beq.s   .store_joy
    bset    #7, d1

.store_joy:
    move.b  d1, $79c2.w

.inp_done:
    movem.l (sp)+, d0-d4/a0
    rts

; Key '1' short tap: enter Mode 1, or confirm lift/transporter floor
jag_k1_tap:
    cmpi.b  #1, JAG_CTRL_MODE
    bne.s   .kt_enter
    move.b  JAG_MODE_SUB, d0
    cmpi.b  #1, d0
    beq.s   .kt_lift
    cmpi.b  #2, d0
    bne.s   .kt_exit
    moveq   #0, d0
    move.b  JAG_FLOOR_SEL, d0
    lea     trn_scancodes(pc), a0
    move.b  (a0, d0.w), d0
    jsr     $0ba008.l
    bra.s   .kt_exit
.kt_lift:
    moveq   #0, d0
    move.b  JAG_FLOOR_SEL, d0
    lea     lift_scancodes(pc), a0
    move.b  (a0, d0.w), d0
    jsr     $0ba008.l
.kt_exit:
    clr.b   JAG_CTRL_MODE
    rts
.kt_enter:
    move.b  #1, JAG_CTRL_MODE
    cmpi.w  #1, $7aae.w
    bne.s   .kt_pwr
    tst.w   $7882.w
    beq.s   .kt_chk_lift
    move.b  #2, JAG_MODE_SUB
    clr.b   JAG_FLOOR_SEL
    rts
.kt_chk_lift:
    btst    #5, $7b34.w
    beq.s   .kt_pwr
    move.b  #1, JAG_MODE_SUB
    clr.b   JAG_FLOOR_SEL
    rts
.kt_pwr:
    clr.b   JAG_MODE_SUB
    cmpi.l  #$ff001000, $7bac.w
    bne.s   .kt_done
    clr.b   JAG_PWR_LVL
.kt_done:
    rts

; Power level -10..+10 -> ST scancodes: F10..F1, Space, 1..9, 0
pwr_scancodes:
    dc.b    $44, $43, $42, $41, $40, $3F, $3E, $3D, $3C, $3B
    dc.b    $39
    dc.b    $02, $03, $04, $05, $06, $07, $08, $09, $0A, $0B

; Lift floor 0..11 -> ST scancodes: G($22), 1..9($02..$0A), 0($0B), B($30)
lift_scancodes:
    dc.b    $22, $02, $03, $04, $05, $06, $07, $08, $09, $0A, $0B, $30

; Transporter 0..9 -> ST scancodes: 0($0B), 1..9($02..$0A)
trn_scancodes:
    dc.b    $0B, $02, $03, $04, $05, $06, $07, $08, $09, $0A
    .even
