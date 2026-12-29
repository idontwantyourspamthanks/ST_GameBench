; ============================================================================
; Double Dragon Arcade (Native 68k Atari STE) — IKBD / Joystick / JagPad Input
; Supports simultaneously:
;   - Keyboard: Arrows move, Z=Punch, X=Jump, C=Kick, Space/1=Start, P=Pause, Esc=Quit
;   - ST Joystick Port 1: 4-way + Fire=Punch
;   - STE JagPad Port A: D-pad, C=Punch, B=Jump, A=Kick, Option=Start, Pause=Pause
; ============================================================================

ikbd_handler:
        movem.l d0-d1,-(a7)
.ik_rd:
        btst.b  #0,$fffffc00.w          ; ACIA RDRF?
        beq.w   .ik_done
        moveq   #0,d0
        move.b  $fffffc02.w,d0

        ; Multi-byte packet state machine?
        move.b  ikbd_rem(pc),d1
        beq.s   .ik_hdr
        cmpi.b  #2,ikbd_joy_pkt
        bne.s   .ik_skip
        cmpi.b  #1,d1                   ; joystick 1 data byte
        bne.s   .ik_skip
        move.b  d0,joy1_raw
        clr.b   ikbd_joy_pkt
.ik_skip:
        subq.b  #1,ikbd_rem
        bra.w   .ik_rd

.ik_hdr:
        cmpi.b  #$f6,d0
        blo.s   .ik_key
        cmpi.b  #$fe,d0
        beq.s   .ik_j0
        cmpi.b  #$ff,d0
        beq.s   .ik_j1
        cmpi.b  #$f8,d0
        blo.s   .ik_rd
        cmpi.b  #$fb,d0
        bls.s   .ik_m2
        move.b  #6,ikbd_rem
        bra.w   .ik_rd
.ik_m2: move.b  #2,ikbd_rem
        bra.w   .ik_rd
.ik_j0: move.b  #1,ikbd_rem
        move.b  #1,ikbd_joy_pkt
        bra.w   .ik_rd
.ik_j1: move.b  #1,ikbd_rem
        move.b  #2,ikbd_joy_pkt
        bra.w   .ik_rd

.ik_key:
        move.w  d0,d1
        andi.w  #$7f,d0                 ; scancode
        btst    #7,d1
        bne.w   .ik_rel

        ; Make (key pressed)
        cmpi.b  #$48,d0                 ; Up
        bne.s   .m1
        bset.b  #DIR_UP,kbd_dir
        bra.w   .ik_rd
.m1:    cmpi.b  #$50,d0                 ; Down
        bne.s   .m2
        bset.b  #DIR_DOWN,kbd_dir
        bra.w   .ik_rd
.m2:    cmpi.b  #$4b,d0                 ; Left
        bne.s   .m3
        bset.b  #DIR_LEFT,kbd_dir
        bra.w   .ik_rd
.m3:    cmpi.b  #$4d,d0                 ; Right
        bne.s   .m4
        bset.b  #DIR_RIGHT,kbd_dir
        bra.w   .ik_rd
.m4:    cmpi.b  #$2c,d0                 ; Z = Punch
        bne.s   .m5
        bset.b  #BTN_PUNCH,kbd_btn
        bra.w   .ik_rd
.m5:    cmpi.b  #$2d,d0                 ; X = Jump
        bne.s   .m6
        bset.b  #BTN_JUMP,kbd_btn
        bra.w   .ik_rd
.m6:    cmpi.b  #$2e,d0                 ; C = Kick
        bne.s   .m7
        bset.b  #BTN_KICK,kbd_btn
        bra.w   .ik_rd
.m7:    cmpi.b  #$39,d0                 ; Space = Start
        beq.s   .m_st
        cmpi.b  #$02,d0                 ; '1' = Start
        bne.s   .m8
.m_st:  bset.b  #BTN_START,kbd_btn
        bra.w   .ik_rd
.m8:    cmpi.b  #$19,d0                 ; P = Pause
        bne.s   .m9
        bset.b  #BTN_PAUSE,kbd_btn
        bra.w   .ik_rd
.m9:    cmpi.b  #$01,d0                 ; Esc = Quit
        bne.w   .ik_rd
        bset.b  #BTN_QUIT,kbd_btn
        bra.w   .ik_rd

.ik_rel:
        cmpi.b  #$48,d0
        bne.s   .r1
        bclr.b  #DIR_UP,kbd_dir
        bra.w   .ik_rd
.r1:    cmpi.b  #$50,d0
        bne.s   .r2
        bclr.b  #DIR_DOWN,kbd_dir
        bra.w   .ik_rd
.r2:    cmpi.b  #$4b,d0
        bne.s   .r3
        bclr.b  #DIR_LEFT,kbd_dir
        bra.w   .ik_rd
.r3:    cmpi.b  #$4d,d0
        bne.s   .r4
        bclr.b  #DIR_RIGHT,kbd_dir
        bra.w   .ik_rd
.r4:    cmpi.b  #$2c,d0
        bne.s   .r5
        bclr.b  #BTN_PUNCH,kbd_btn
        bra.w   .ik_rd
.r5:    cmpi.b  #$2d,d0
        bne.s   .r6
        bclr.b  #BTN_JUMP,kbd_btn
        bra.w   .ik_rd
.r6:    cmpi.b  #$2e,d0
        bne.s   .r7
        bclr.b  #BTN_KICK,kbd_btn
        bra.w   .ik_rd
.r7:    cmpi.b  #$39,d0
        beq.s   .r_st
        cmpi.b  #$02,d0
        bne.s   .r8
.r_st:  bclr.b  #BTN_START,kbd_btn
        bra.w   .ik_rd
.r8:    cmpi.b  #$19,d0
        bne.s   .r9
        bclr.b  #BTN_PAUSE,kbd_btn
        bra.w   .ik_rd
.r9:    cmpi.b  #$01,d0
        bne.w   .ik_rd
        bclr.b  #BTN_QUIT,kbd_btn
        bra.w   .ik_rd

.ik_done:
        bclr.b  #6,MFP_ISRB.w
        movem.l (a7)+,d0-d1
        rte

; Poll JagPad Port A safely on STE (word accesses only!)
input_poll_jagpad:
        clr.b   jag_dir
        clr.b   jag_btn
        tst.w   is_ste
        beq.w   .jp_done
        tst.w   is_falcon
        bne.w   .jp_done

        ; Row 0: $fffe -> U/D/L/R + Pause + A (active LOW)
        move.w  #$fffe,HW_JAG_DIR.w
        nop
        nop
        move.w  HW_JAG_DIR.w,d0
        move.w  HW_JAG_BTN.w,d1
        btst    #8,d0
        bne.s   .j1
        bset.b  #DIR_UP,jag_dir
.j1:    btst    #9,d0
        bne.s   .j2
        bset.b  #DIR_DOWN,jag_dir
.j2:    btst    #10,d0
        bne.s   .j3
        bset.b  #DIR_LEFT,jag_dir
.j3:    btst    #11,d0
        bne.s   .j4
        bset.b  #DIR_RIGHT,jag_dir
.j4:    btst    #0,d1
        bne.s   .j5
        bset.b  #BTN_PAUSE,jag_btn
.j5:    btst    #1,d1
        bne.s   .j6
        bset.b  #BTN_KICK,jag_btn
.j6:
        ; Row 1: $fffd -> B
        move.w  #$fffd,HW_JAG_DIR.w
        nop
        nop
        move.w  HW_JAG_BTN.w,d1
        btst    #1,d1
        bne.s   .j7
        bset.b  #BTN_JUMP,jag_btn
.j7:
        ; Row 2: $fffb -> C
        move.w  #$fffb,HW_JAG_DIR.w
        nop
        nop
        move.w  HW_JAG_BTN.w,d1
        btst    #1,d1
        bne.s   .j8
        bset.b  #BTN_PUNCH,jag_btn
.j8:
        ; Row 3: $fff7 -> Option = Start
        move.w  #$fff7,HW_JAG_DIR.w
        nop
        nop
        move.w  HW_JAG_BTN.w,d1
        btst    #1,d1
        bne.s   .jp_done
        bset.b  #BTN_START,jag_btn
.jp_done:
        rts

; Call once per game tick to latch merged p1_dir, p1_btn_held, p1_btn_edge
input_update:
        move.b  kbd_dir(pc),d0
        or.b    jag_dir(pc),d0
        ; Merge ST joystick port 1 (bits 0..3 = U,D,L,R, bit 7 = Fire)
        move.b  joy1_raw(pc),d1
        or.b    d1,d0
        andi.b  #$0f,d0
        move.b  d0,p1_dir

        move.b  kbd_btn(pc),d0
        or.b    jag_btn(pc),d0
        btst    #7,d1
        beq.s   .iu_nf
        bset    #BTN_PUNCH,d0
.iu_nf: move.b  p1_btn_held(pc),d1
        move.b  d0,p1_btn_held
        not.b   d1
        and.b   d0,d1
        move.b  d1,p1_btn_edge
        rts
