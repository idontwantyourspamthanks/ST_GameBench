; ===========================================================================
; jag_input.s — Jaguar Joypad 1 -> Damocles ST Joystick ($79c2) + Key ($0ba008)
; Called once per VI from jag_vbl_isr.
; Uses BSS: jag_joy_prev (long)
; ===========================================================================

jag_poll_input:
    movem.l d0-d4/a0, -(sp)
    moveq   #0, d3                  ; d3.l = 16-bit packed button state (active high)

    ; Row 0 ($81FE): D-pad + Pause + A
    move.w  #$81FE, JOYSTICK
    nop
    nop
    nop
    nop
    move.w  JOYSTICK, d0
    not.w   d0
    move.w  d0, d1
    lsr.w   #8, d1
    andi.w  #$0F, d1                ; bits 0..3 = U, D, L, R
    move.w  JOYBUTS, d2
    not.w   d2
    btst    #1, d2                  ; A
    beq.s   .no_a
    bset    #7, d1                  ; ST Joy bit 7 = Fire
.no_a:
    ; Check ovl_active via $0ba00c: if overlay closed, update ST joy $79c2.w
    jsr     $0ba00c.l               ; d0.b = ovl_active
    tst.b   d0
    bne.s   .ovl_open_joy
    move.b  d1, $79c2.w
    bra.s   .joy_done
.ovl_open_joy:
    clr.b   $79c2.w
.joy_done:
    ; Pack Row 0 into d3 bits 0..5: U,D,L,R, A(4), Pause(5)
    move.w  d1, d3
    andi.w  #$0F, d3
    btst    #7, d1
    beq.s   .no_a2
    bset    #4, d3
.no_a2:
    btst    #0, d2                  ; Pause
    beq.s   .row1
    bset    #5, d3

.row1:
    ; Row 1 ($81FD): *, 7, 4, 1 + B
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
    btst    #1, d2                  ; B
    beq.s   .row2
    bset    #10, d3

.row2:
    ; Row 2 ($81FB): 0, 8, 5, 2 + C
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
    btst    #1, d2                  ; C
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
    andi.w  #$0F, d0
    swap    d0                      ; bits 16..19 = #, 9, 6, 3
    or.l    d0, d3
    move.w  JOYBUTS, d2
    not.w   d2
    btst    #1, d2                  ; Option
    beq.s   .edges
    bset    #20, d3

.edges:
    move.l  jag_joy_prev, d4
    move.l  d3, jag_joy_prev
    not.l   d4
    and.l   d3, d4                  ; d4.l = newly pressed bits (0..20)
    beq.s   .inp_done

    ; Check if overlay is open: D-pad + A also send nav scancodes
    jsr     $0ba00c.l               ; d0.b = ovl_active
    tst.b   d0
    beq.s   .scan_btns
    btst    #0, d4
    beq.s   .on_d
    move.b  #$48, d0                ; Up
    jsr     $0ba008.l
.on_d:
    btst    #1, d4
    beq.s   .on_l
    move.b  #$50, d0                ; Down
    jsr     $0ba008.l
.on_l:
    btst    #2, d4
    beq.s   .on_r
    move.b  #$4B, d0                ; Left
    jsr     $0ba008.l
.on_r:
    btst    #3, d4
    beq.s   .on_a
    move.b  #$4D, d0                ; Right
    jsr     $0ba008.l
.on_a:
    btst    #4, d4
    beq.s   .scan_btns
    move.b  #$1C, d0                ; Enter
    jsr     $0ba008.l

.scan_btns:
    ; Scan bits 5..20 via 16-entry scancode table
    lea     jag_btn_scancodes(pc), a0
    moveq   #5, d1
.btn_lp:
    move.b  (a0)+, d0
    beq.s   .btn_nxt
    btst    d1, d4
    beq.s   .btn_nxt
    movem.l d1/d4/a0, -(sp)
    jsr     $0ba008.l
    movem.l (sp)+, d1/d4/a0
.btn_nxt:
    addq.w  #1, d1
    cmpi.w  #21, d1
    blt.s   .btn_lp

.inp_done:
    movem.l (sp)+, d0-d4/a0
    rts

; Bits 5..20 -> ST scancodes:
;  5: Pause -> $1C (Return = Pause)
;  6: *     -> $1E ('A' Autopilot)
;  7: 7     -> $08 ('7')
;  8: 4     -> $05 ('4')
;  9: 1     -> $02 ('1')
; 10: B     -> $30 ('B' Board / Enter)
; 11: 0     -> $0B ('0')
; 12: 8     -> $09 ('8')
; 13: 5     -> $06 ('5')
; 14: 2     -> $03 ('2')
; 15: C     -> $39 (Space)
; 16: #     -> $0F (Tab)
; 17: 9     -> $0A ('9')
; 18: 6     -> $07 ('6')
; 19: 3     -> $04 ('3')
; 20: Option-> $32 ('M' Map/Overlay toggle)
jag_btn_scancodes:
    dc.b    $00, $1E, $08, $05, $02, $30, $0B, $09
    dc.b    $06, $03, $39, $0F, $0A, $07, $04, $32
    .even
