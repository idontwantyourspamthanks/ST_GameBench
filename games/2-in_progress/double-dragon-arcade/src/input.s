; ============================================================================
; Double Dragon Arcade (Native 68k Atari STE) — Dual 2P IKBD / Joystick / JagPad Input
; Player 1 (Billy Lee):
;   - Keyboard: Arrows move, Z=Punch, X=Jump, C=Kick, Space/1=Start, P=Pause, Esc=Quit
;   - ST Joystick Port 1: 4-way + Fire=Punch
;   - STE JagPad Port A: D-pad, C=Punch, B=Jump, A=Kick, Option=Start, Pause=Pause
; Player 2 (Jimmy Lee):
;   - Keyboard: WASD move, F=Punch, G=Jump, H=Kick, 2=Start/Drop-In
;   - ST Joystick Port 0: 4-way + Fire=Punch/Drop-In
;   - STE JagPad Port B: D-pad, C=Punch, B=Jump, A=Kick, Option=Start/Drop-In, Pause=Pause
; System:
;   - Key '5': Insert Coin (increments credits up to 9)
;   - Key 'F1': Temp playtest cheat (+1 P1 life up to 9 & full HP)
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
        cmpi.b  #1,d1                   ; joystick data byte (remaining==1)?
        bne.s   .ik_skip
        cmpi.b  #2,ikbd_joy_pkt
        bne.s   .ik_jp0
        move.b  d0,joy1_raw
        clr.b   ikbd_joy_pkt
        bra.s   .ik_skip
.ik_jp0:
        cmpi.b  #1,ikbd_joy_pkt
        bne.s   .ik_skip
        move.b  d0,joy0_raw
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
        bne.s   .m10
        bset.b  #BTN_QUIT,kbd_btn
        bra.w   .ik_rd
.m10:   cmpi.b  #$11,d0                 ; W = P2 Up
        bne.s   .m11
        bset.b  #DIR_UP,kbd2_dir
        bra.w   .ik_rd
.m11:   cmpi.b  #$1f,d0                 ; S = P2 Down
        bne.s   .m12
        bset.b  #DIR_DOWN,kbd2_dir
        bra.w   .ik_rd
.m12:   cmpi.b  #$1e,d0                 ; A = P2 Left
        bne.s   .m13
        bset.b  #DIR_LEFT,kbd2_dir
        bra.w   .ik_rd
.m13:   cmpi.b  #$20,d0                 ; D = P2 Right
        bne.s   .m14
        bset.b  #DIR_RIGHT,kbd2_dir
        bra.w   .ik_rd
.m14:   cmpi.b  #$21,d0                 ; F = P2 Punch
        bne.s   .m15
        bset.b  #BTN_PUNCH,kbd2_btn
        bra.w   .ik_rd
.m15:   cmpi.b  #$22,d0                 ; G = P2 Jump
        bne.s   .m16
        bset.b  #BTN_JUMP,kbd2_btn
        bra.w   .ik_rd
.m16:   cmpi.b  #$23,d0                 ; H = P2 Kick
        bne.s   .m17
        bset.b  #BTN_KICK,kbd2_btn
        bra.w   .ik_rd
.m17:   cmpi.b  #$03,d0                 ; '2' = P2 Start / Drop-In
        bne.s   .m18
        bset.b  #BTN_START,kbd2_btn
        bra.w   .ik_rd
.m18:   cmpi.b  #$06,d0                 ; '5' = Insert Coin
        bne.s   .m19
        bset.b  #BTN_COIN,sys_btn
        bra.w   .ik_rd
.m19:   cmpi.b  #$3b,d0                 ; 'F1' = Temp P1 cheat (+1 life & full HP)
        bne.w   .ik_rd
        bset.b  #BTN_CHEAT_P1,sys_btn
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
        bne.s   .r10
        bclr.b  #BTN_QUIT,kbd_btn
        bra.w   .ik_rd
.r10:   cmpi.b  #$11,d0                 ; W
        bne.s   .r11
        bclr.b  #DIR_UP,kbd2_dir
        bra.w   .ik_rd
.r11:   cmpi.b  #$1f,d0                 ; S
        bne.s   .r12
        bclr.b  #DIR_DOWN,kbd2_dir
        bra.w   .ik_rd
.r12:   cmpi.b  #$1e,d0                 ; A
        bne.s   .r13
        bclr.b  #DIR_LEFT,kbd2_dir
        bra.w   .ik_rd
.r13:   cmpi.b  #$20,d0                 ; D
        bne.s   .r14
        bclr.b  #DIR_RIGHT,kbd2_dir
        bra.w   .ik_rd
.r14:   cmpi.b  #$21,d0                 ; F
        bne.s   .r15
        bclr.b  #BTN_PUNCH,kbd2_btn
        bra.w   .ik_rd
.r15:   cmpi.b  #$22,d0                 ; G
        bne.s   .r16
        bclr.b  #BTN_JUMP,kbd2_btn
        bra.w   .ik_rd
.r16:   cmpi.b  #$23,d0                 ; H
        bne.s   .r17
        bclr.b  #BTN_KICK,kbd2_btn
        bra.w   .ik_rd
.r17:   cmpi.b  #$03,d0                 ; '2'
        bne.s   .r18
        bclr.b  #BTN_START,kbd2_btn
        bra.w   .ik_rd
.r18:   cmpi.b  #$06,d0                 ; '5'
        bne.s   .r19
        bclr.b  #BTN_COIN,sys_btn
        bra.w   .ik_rd
.r19:   cmpi.b  #$3b,d0                 ; 'F1'
        bne.w   .ik_rd
        bclr.b  #BTN_CHEAT_P1,sys_btn
        bra.w   .ik_rd

.ik_done:
        bclr.b  #6,MFP_ISRB.w
        movem.l (a7)+,d0-d1
        rte

; Poll JagPad Port A (P1) & Port B (P2) safely on STE (word accesses only!)
input_poll_jagpad:
        clr.b   jag_dir
        clr.b   jag_btn
        clr.b   jag2_dir
        clr.b   jag2_btn
        tst.w   is_ste
        beq.w   .jp_done
        tst.w   is_falcon
        bne.w   .jp_done

        ; Row 0: $ffee -> Port A + Port B U/D/L/R + Pause + A (active LOW)
        move.w  #$ffee,HW_JAG_DIR.w
        nop
        nop
        move.w  HW_JAG_DIR.w,d0
        move.w  HW_JAG_BTN.w,d1
        ; Port A directions (bits 8..11) & buttons (0=Pause, 1=A/Kick)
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
.j6:    ; Port B directions (bits 12..15) & buttons (2=Pause, 3=A/Kick)
        btst    #12,d0
        bne.s   .jb1
        bset.b  #DIR_UP,jag2_dir
.jb1:   btst    #13,d0
        bne.s   .jb2
        bset.b  #DIR_DOWN,jag2_dir
.jb2:   btst    #14,d0
        bne.s   .jb3
        bset.b  #DIR_LEFT,jag2_dir
.jb3:   btst    #15,d0
        bne.s   .jb4
        bset.b  #DIR_RIGHT,jag2_dir
.jb4:   btst    #2,d1
        bne.s   .jb5
        bset.b  #BTN_PAUSE,jag2_btn
.jb5:   btst    #3,d1
        bne.s   .jb6
        bset.b  #BTN_KICK,jag2_btn
.jb6:
        ; Row 1: $ffdd -> B (Jump) for Port A (bit 1) & Port B (bit 3)
        move.w  #$ffdd,HW_JAG_DIR.w
        nop
        nop
        move.w  HW_JAG_BTN.w,d1
        btst    #1,d1
        bne.s   .j7
        bset.b  #BTN_JUMP,jag_btn
.j7:    btst    #3,d1
        bne.s   .j8
        bset.b  #BTN_JUMP,jag2_btn
.j8:
        ; Row 2: $ffbb -> C (Punch) for Port A (bit 1) & Port B (bit 3)
        move.w  #$ffbb,HW_JAG_DIR.w
        nop
        nop
        move.w  HW_JAG_BTN.w,d1
        btst    #1,d1
        bne.s   .j9
        bset.b  #BTN_PUNCH,jag_btn
.j9:    btst    #3,d1
        bne.s   .j10
        bset.b  #BTN_PUNCH,jag2_btn
.j10:
        ; Row 3: $ff77 -> Option (Start) for Port A (bit 1) & Port B (bit 3)
        move.w  #$ff77,HW_JAG_DIR.w
        nop
        nop
        move.w  HW_JAG_BTN.w,d1
        btst    #1,d1
        bne.s   .j11
        bset.b  #BTN_START,jag_btn
.j11:   btst    #3,d1
        bne.s   .jp_done
        bset.b  #BTN_START,jag2_btn
.jp_done:
        rts

; Call once per game tick to latch merged p1_*, p2_*, and sys_btn_* (Insert Coin!)
input_update:
        ; --- Player 1: kbd + JagPad A + Joy 1 ---
        move.b  kbd_dir(pc),d0
        or.b    jag_dir(pc),d0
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

        ; --- Player 2: kbd2 (WASD/FGH/2) + JagPad B + Joy 0 ---
        move.b  kbd2_dir(pc),d0
        or.b    jag2_dir(pc),d0
        move.b  joy0_raw(pc),d1
        or.b    d1,d0
        andi.b  #$0f,d0
        move.b  d0,p2_dir

        move.b  kbd2_btn(pc),d0
        or.b    jag2_btn(pc),d0
        btst    #7,d1
        beq.s   .iu_nf2
        bset    #BTN_PUNCH,d0
.iu_nf2:
        move.b  p2_btn_held(pc),d1
        move.b  d0,p2_btn_held
        not.b   d1
        and.b   d0,d1
        move.b  d1,p2_btn_edge

        ; --- System: Insert Coin ('5' key) ---
        move.b  sys_btn(pc),d0
        move.b  sys_btn_held(pc),d1
        move.b  d0,sys_btn_held
        not.b   d1
        and.b   d0,d1
        move.b  d1,sys_btn_edge
        btst    #BTN_COIN,d1
        beq.s   .iu_nc
        cmpi.w  #9,credits
        bge.s   .iu_nc
        addq.w  #1,credits
        move.b  #$ff,hud_dirty_flag
        tst.w   audio_ok
        beq.s   .iu_nc
        moveq   #SFX_PICKUP,d0
        bsr.w   audio_play_sfx_idx
.iu_nc: btst.b  #BTN_CHEAT_P1,sys_btn_edge
        beq.s   .iu_nch
        cmpi.w  #9,p1_lives
        bge.s   .iu_ch1
        addq.w  #1,p1_lives
.iu_ch1:
        tst.w   p1_active
        beq.s   .iu_ch2
        move.w  #100,p1_hp
.iu_ch2:
        move.b  #$ff,hud_dirty_flag
        tst.w   audio_ok
        beq.s   .iu_nch
        moveq   #SFX_PICKUP,d0
        bsr.w   audio_play_sfx_idx
.iu_nch:
        rts
