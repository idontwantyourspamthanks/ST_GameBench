; F-19 Stealth Fighter — Milestone 6 Runtime Module ($0a3980..$0a3fff, max 1,664 B)
; Appended inside FILES/F19CAR right after carrier_kit.bin ($0a2000..$0a396d).
; Loaded & copied automatically on ALL RAM sizes (1 MB - 14 MB) by BOOT_STUB + fn_init_car.
; Features:
;   1. FLIR Night-Vision Mode (Green / Amber 12-bit STE thermal viewport above y=108)
;   2. F-117A Missile Cam / Tactical Threat View (T hotkey)
;   3. Stereo Directional RWR/SAM Flight Audio (6,258 Hz STE / 12,517 Hz Falcon)
;   4. STE JagPad ($ff9200/$ff9202) & Analog Paddle ($ff9211/$ff9213) BERR-guarded controls
; Assembled with: vasmm68k_mot -Fbin -m68000 -spaces -o work/f19_m6.bin patches/f19_m6.s

        org     $0a3980

; ===========================================================================
; Fixed Jump Table ($0a3980..$0a3997) — 4 B/slot
; ===========================================================================
jt_m6_flir_key:   bra.w fn_m6_flir_key          ; $0a3980 (F key in flight)
jt_m6_rebuild_pal: rts                           ; $0a3984 (moved to f19_ste.s)
                   dc.w  0
jt_m6_threat_cam: bra.w fn_m6_threat_cam        ; $0a3988 (T key Missile/Threat Cam)
jt_m6_stereo_mix: bra.w fn_m6_stereo_mix        ; $0a398c (stereo flight DMA slot mixer)
jt_m6_ste_joy_vbl: bra.w fn_m6_ste_joy_vbl      ; $0a3990 (VBL wrapper: $da5e + JagPad/Paddle)
jt_m6_init_joy:   bra.w fn_m6_init_joy          ; $0a3994 (BERR-guarded $ff9202 probe)
jt_m6_pad:        dc.l  0,0                     ; $0a3998..$0a399f

; ===========================================================================
; Fixed Public State Block ($0a39a0..$0a39b7)
; ===========================================================================
m6_magic:         dc.l  'F196'                  ; $0a39a0
m6_flir_mode:     dc.w  0                       ; $0a39a4: 0=OFF, 1=GREEN, 2=AMBER
m6_hw_ste_joy:    dc.w  0                       ; $0a39a6: 1 if $ff9202 present (STE/MSTE/Falcon)
m6_ctrl_mode:     dc.w  0                       ; $0a39a8: 0=STD, 1=JAGPAD, 2=PADDLE
m6_stereo_pan:    dc.w  $0c0c                   ; $0a39aa: (vol_L<<8)|vol_R for last SFX mix
m6_sfx_id:        dc.w  0                       ; $0a39ac: last triggered SFX slot ID (0..11)
m6_jag_prev:      dc.l  0                       ; $0a39ae: prev JagPad button mask
m6_tcam_state:    dc.w  0                       ; $0a39b2: 0=cockpit, 1=fwd, 2=rev
m6_pad:           dc.w  0                       ; $0a39b4

; ===========================================================================
; Fixed f19_ste.s State & Game Addresses (asserted by tools/f19patch.py)
; ===========================================================================
STE_HW_MCH        equ   $0a4008                 ; .l _MCH
STE_HW_VDO        equ   $0a400c                 ; .l _VDO
STE_DMA_ACTIVE    equ   $0a4022                 ; .w
STE_SFX_ACTIVE    equ   $0a4096                 ; .w
STE_SFX_LOOP      equ   $0a4098                 ; .w
STE_ENG_SLOT      equ   $0a409a                 ; .w
STE_ENG_VOL       equ   $0a409c                 ; .w
STE_HW_PAL_OK     equ   $0a40a0                 ; .w
STE_CFG_PAL       equ   $0a40a4                 ; .w
STE_CFG_SPLIT     equ   $0a40a6                 ; .w
STE_PAL_KEY       equ   $0a40b8                 ; .l
STE_CFG_JET       equ   $0a40c4                 ; .w
STE_API_CLICK     equ   $0a40dc                 ; bra.w trigger_ui_click
STE_ENG_START     equ   $0a40fc                 ; .l
STE_ENG_CUR       equ   $0a4100                 ; .l
STE_ENG_END       equ   $0a4104                 ; .l
STE_SFX_START     equ   $0a4108                 ; .l
STE_SFX_CUR       equ   $0a410c                 ; .l
STE_SFX_END       equ   $0a4110                 ; .l

DMA_RING_BASE     equ   $0b4000
VOL_TBL_BASE      equ   $0af000
F19SFX_BASE       equ   $0b5000

F1A_SND_BUSY      equ   $00716c
F1A_SND_LOOP      equ   $00716e
F1A_SND_LVL       equ   $00cd22
F1A_PAUSED        equ   $00cea0
F1A_LAST_KEY      equ   $00d086
F1A_JOY1_RAW      equ   $00d08a
F1A_JOY1_MIR      equ   $00d096
F1A_CUR_X         equ   $00d08e
F1A_CUR_Y         equ   $00d090
F1A_BTN_FIRE      equ   $00d079
F1A_ORIG_JOY      equ   $00da5e

F23_HEAD_SIG      equ   $0215b8
F23_NIGHT_FLG     equ   $005b0c
F23_THROTTLE      equ   $005b3e
F23_COCKPIT_FLG   equ   $005ba2
F23_HDG           equ   $005b2c
F23_CAM_MODE      equ   $002014
F23_CAM_DIRTY     equ   $020472
F23_ORD_ACT       equ   $005b02
F23_AIR_TGT       equ   $005b1a
F23_AIR_CAM       equ   $005b1c
F23_GND_TGT       equ   $0030d6
F23_ENEMY_TBL     equ   $0029ba                 ; 10 x 30 B ($1e), +$1a = active (!=-1)
F23_SAM_BRG       equ   $02d53c                 ; .w active SAM/radar world bearing
F23_STATUS_MSG    equ   $0211fa                 ; a0 = null-term ASCII
F23_CAM_SETUP     equ   $04871e
F23_CAM_COCKPIT   equ   $03ced0                 ; F1
F23_CAM_CHASE     equ   $03cea8                 ; Shift+F2 ($2014 = $04)
F23_CAM_ORD_FWD   equ   $03cf58                 ; Shift+F6 ($2014 = $14)
F23_CAM_ORD_REV   equ   $03cfdc                 ; Shift+F7 ($2014 = $18)

HW_JOY_BTN        equ   $ffff9200               ; .w JagPad fire/pause/option
HW_JOY_PAD        equ   $ffff9202               ; .w JagPad row select/read
HW_PADDLE_X       equ   $ffff9211               ; .b STE Paddle 0 X
HW_PADDLE_Y       equ   $ffff9213               ; .b STE Paddle 0 Y

FLT_SRC           equ   126

; ===========================================================================
; 1. FLIR Night-Vision Mode + 12-bit STE Palette Builder
; ===========================================================================
fn_m6_flir_key:
        clr.b   F1A_LAST_KEY.l
        tst.w   STE_HW_PAL_OK.l
        beq.s   .fk_nohw
        move.w  m6_flir_mode(pc),d0
        addq.w  #1,d0
        cmpi.w  #3,d0
        bcs.s   .fk_ok
        moveq   #0,d0
.fk_ok: move.w  d0,m6_flir_mode
        beq.s   .fk_msg
        move.w  #1,STE_CFG_PAL.l
        move.w  #1,STE_CFG_SPLIT.l
.fk_msg:
        move.l  #-1,STE_PAL_KEY.l
        jsr     STE_API_CLICK.l
        lea     str_flir_off(pc),a0
        move.w  m6_flir_mode(pc),d0
        beq.s   .fk_prt
        lea     str_flir_grn(pc),a0
        subq.w  #1,d0
        beq.s   .fk_prt
        lea     str_flir_amb(pc),a0
.fk_prt:
        bra.w   m6_print_msg
.fk_nohw:
        rts

; ===========================================================================
; 2. F-117A Missile Cam / Tactical Threat View (T hotkey)
; ===========================================================================
fn_m6_threat_cam:
        clr.b   F1A_LAST_KEY.l
        jsr     STE_API_CLICK.l
        tst.w   F23_CAM_MODE.w
        bne.s   .tc_st
        clr.w   m6_tcam_state
.tc_st: move.w  m6_tcam_state(pc),d0
        beq.s   .tc_fwd
        subq.w  #1,d0
        beq.w   .tc_rev
        ; State 2 -> Cockpit
        clr.w   m6_tcam_state
        jsr     F23_CAM_COCKPIT.l
        lea     str_cam_cp(pc),a0
        bra.w   m6_print_msg

.tc_fwd:
        ; 1. Active ordnance -> Shift+F6 Missile Cam ($2014 = $14)
        move.w  F23_ORD_ACT.w,d0
        beq.s   .tc_air
        cmpi.w  #1,d0
        bne.s   .tc_og
        tst.w   F23_AIR_TGT.w
        bmi.s   .tc_air
        bra.s   .tc_ord
.tc_og: tst.w   F23_GND_TGT.w
        bmi.s   .tc_air
.tc_ord:
        jsr     F23_CAM_ORD_FWD.l
        move.w  #1,m6_tcam_state
        lea     str_cam_msl(pc),a0
        bra.w   m6_print_msg
.tc_air:
        ; 2. Designated air target or first active enemy aircraft -> $2014 = $0c
        move.w  F23_AIR_TGT.w,d0
        bpl.s   .tc_lock
        lea     F23_ENEMY_TBL.w,a0
        moveq   #9,d1
        moveq   #0,d0
.tc_sc: tst.w   $1a(a0)
        bpl.s   .tc_lock
        adda.w  #$1e,a0
        addq.w  #1,d0
        dbra    d1,.tc_sc
        ; 3. Ground target designated
        tst.w   F23_GND_TGT.w
        bpl.s   .tc_tview
        ; 4. Safe fallback -> Chase View ($2014 = $04)
        jsr     F23_CAM_CHASE.l
        move.w  #2,m6_tcam_state
        lea     str_cam_ch(pc),a0
        bra.w   m6_print_msg
.tc_lock:
        move.w  d0,F23_AIR_TGT.w
        move.w  d0,F23_AIR_CAM.w
.tc_tview:
        jsr     F23_CAM_SETUP.l
        move.w  #$0c,F23_CAM_MODE.w
        clr.w   F23_COCKPIT_FLG.w
        move.w  #1,F23_CAM_DIRTY.l
        move.w  #1,m6_tcam_state
        lea     str_cam_thr(pc),a0
        bra.w   m6_print_msg

.tc_rev:
        cmpi.w  #$14,F23_CAM_MODE.w
        bne.s   .tc_rinv
        jsr     F23_CAM_ORD_REV.l
        bra.s   .tc_rfin
.tc_rinv:
        jsr     F23_CAM_SETUP.l
        move.w  #$10,F23_CAM_MODE.w
        clr.w   F23_COCKPIT_FLG.w
        move.w  #1,F23_CAM_DIRTY.l
.tc_rfin:
        move.w  #2,m6_tcam_state
        lea     str_cam_rev(pc),a0

m6_print_msg:
        movem.l d0-d7/a0-a6,-(a7)
        jsr     F23_STATUS_MSG.l
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ===========================================================================
; 3. Stereo Directional RWR/SAM Flight Audio Mixer
;    Input: d0.w = ring slot (0..3)
;    STE/Mega STE: 6,258 Hz stereo ($00, 126 frames = 252 B/slot)
;    Falcon 030:  12,517 Hz stereo ($01, 126 doubled = 252 frames = 504 B/slot)
; ===========================================================================
fn_m6_stereo_mix:
        movem.l d0-d7/a0-a6,-(a7)
        cmpi.l  #$00030000,STE_HW_VDO.l
        beq.s   .sm_fal_off
        add.w   d0,d0
        move.w  .ste_off(pc,d0.w),d0
        bra.s   .sm_off_ok
.ste_off: dc.w  0,252,504,756
.fal_off: dc.w  0,504,1008,1512
.sm_fal_off:
        add.w   d0,d0
        move.w  .fal_off(pc,d0.w),d0
.sm_off_ok:
        lea     DMA_RING_BASE.l,a2
        adda.w  d0,a2

        ; Channel A: Jet engine slot & throttle volume (centered)
        moveq   #0,d3
        tst.w   F1A_SND_LVL.l
        beq.s   .sm_eng_done
        tst.w   F1A_PAUSED.l
        bne.s   .sm_eng_done
        tst.w   STE_CFG_JET.l
        beq.s   .sm_eng_done
        move.w  F23_THROTTLE.w,d1
        moveq   #9,d2
        cmpi.w  #85,d1
        bge.s   .sm_burn
        tst.w   F23_COCKPIT_FLG.w
        bne.s   .sm_eslot
.sm_burn: moveq #10,d2
.sm_eslot:
        cmp.w   STE_ENG_SLOT.l,d2
        beq.s   .sm_esync
        move.w  d2,STE_ENG_SLOT.l
        mulu.w  #12,d2
        lea     F19SFX_BASE+8.l,a0
        adda.w  d2,a0
        move.l  (a0)+,d0
        move.l  (a0)+,d2
        move.l  d0,STE_ENG_START.l
        move.l  d0,STE_ENG_CUR.l
        move.l  d2,STE_ENG_END.l
.sm_esync:
        tst.w   d1
        bpl.s   .sm_tp
        moveq   #0,d1
.sm_tp: cmpi.w  #100,d1
        ble.s   .sm_tc
        moveq   #100,d1
.sm_tc: lsr.w   #4,d1
        addq.w  #4,d1
        move.w  d1,d3
        cmpi.w  #85,F23_THROTTLE.w
        blt.s   .sm_eng_done
        addq.w  #3,d3
.sm_eng_done:
        move.w  d3,STE_ENG_VOL.l

        ; Stop looping SFX if F1A_SND_LOOP cleared
        tst.w   STE_SFX_ACTIVE.l
        beq.s   .sm_sfx_chk
        tst.w   STE_SFX_LOOP.l
        beq.s   .sm_sfx_chk
        tst.w   F1A_SND_LOOP.w
        bne.s   .sm_sfx_chk
        clr.w   STE_SFX_ACTIVE.l
        clr.w   STE_DMA_ACTIVE.l
        clr.w   F1A_SND_BUSY.w
.sm_sfx_chk:
        ; Fast silence when both muted
        tst.w   d3
        bne.s   .sm_active
        tst.w   STE_SFX_ACTIVE.l
        bne.s   .sm_active
        moveq   #62,d7                  ; 63 longs = 252 B (STE)
        cmpi.l  #$00030000,STE_HW_VDO.l
        bne.s   .sm_zr
        moveq   #125,d7                 ; 126 longs = 504 B (Falcon)
.sm_zr: clr.l   (a2)+
        dbra    d7,.sm_zr
        bra.w   .sm_ret

.sm_active:
        ; Determine L/R panning gain table (0..15) for RWR/SAM missile alarm slot 3
        move.w  #$0c0c,d5               ; default centered (12, 12)
        move.w  m6_sfx_id(pc),d0
        cmpi.w  #3,d0
        bne.s   .sm_pan_ok
.sm_pan:
        move.w  F23_SAM_BRG.l,d1
        sub.w   F23_HDG.w,d1
        lsr.w   #8,d1
        lsr.w   #4,d1                   ; 0..15 relative bearing sector
        add.w   d1,d1
        lea     pan_lr_tbl(pc),a0
        move.w  0(a0,d1.w),d5
.sm_pan_ok:
        move.w  d5,m6_stereo_pan
        lea     VOL_TBL_BASE.l,a3       ; engine table base
        move.w  d3,d0
        lsl.w   #8,d0
        adda.w  d0,a3
        ; SFX L/R tables (a5=L, a6=R)
        moveq   #0,d0
        move.w  d5,d0
        lsr.w   #8,d0
        lsl.w   #8,d0
        lea     VOL_TBL_BASE.l,a5
        adda.w  d0,a5
        moveq   #0,d0
        move.b  d5,d0
        lsl.w   #8,d0
        lea     VOL_TBL_BASE.l,a6
        adda.w  d0,a6

        movea.l STE_ENG_CUR.l,a0
        movea.l STE_ENG_END.l,a4
        movea.l STE_SFX_CUR.l,a1
        move.l  STE_SFX_END.l,d6        ; save end ptr in d6
        move.w  #FLT_SRC-1,d7
        cmpi.l  #$00030000,STE_HW_VDO.l
        seq     d5                      ; d5.b = $ff if Falcon (double stereo frame)
        tst.w   STE_SFX_ACTIVE.l
        bne.s   .sm_mix_lp
        ; Engine-only fast loop
        tst.w   d3
        beq.w   .sm_ret
.sm_eo_lp:
        cmpa.l  a4,a0
        bcs.s   .sm_eo_ok
        movea.l STE_ENG_START.l,a0
.sm_eo_ok:
        moveq   #0,d0
        move.b  (a0)+,d0
        move.b  0(a3,d0.w),d1
        move.b  d1,(a2)+
        move.b  d1,(a2)+
        tst.b   d5
        beq.s   .sm_eo_n
        move.b  d1,(a2)+
        move.b  d1,(a2)+
.sm_eo_n:
        dbra    d7,.sm_eo_lp
        move.l  a0,STE_ENG_CUR.l
        bra.s   .sm_ret

.sm_mix_lp:
        ; Engine (centered) + SFX (stereo L/R panned via a5/a6)
        moveq   #0,d2                   ; engine sample
        tst.w   d3
        beq.s   .sm_msfx
        cmpa.l  a4,a0
        bcs.s   .sm_meok
        movea.l STE_ENG_START.l,a0
.sm_meok:
        moveq   #0,d0
        move.b  (a0)+,d0
        move.b  0(a3,d0.w),d2
.sm_msfx:
        move.b  d2,d0                   ; L accum
        move.b  d2,d1                   ; R accum
        tst.w   STE_SFX_ACTIVE.l
        beq.s   .sm_mwr
        cmpa.l  d6,a1
        bcs.s   .sm_msok
        tst.w   STE_SFX_LOOP.l
        beq.s   .sm_msend
        movea.l STE_SFX_START.l,a1
.sm_msok:
        moveq   #0,d4
        move.b  (a1)+,d4
        add.b   0(a5,d4.w),d0           ; L += pan_L[sfx]
        add.b   0(a6,d4.w),d1           ; R += pan_R[sfx]
        bra.s   .sm_mwr
.sm_msend:
        clr.w   STE_SFX_ACTIVE.l
        clr.w   STE_DMA_ACTIVE.l
        clr.w   F1A_SND_BUSY.w
        clr.w   F1A_SND_BUSY.w
.sm_mwr:
        move.b  d0,(a2)+
        move.b  d1,(a2)+
        tst.b   d5
        beq.s   .sm_mn
        move.b  d0,(a2)+
        move.b  d1,(a2)+
.sm_mn: dbra    d7,.sm_mix_lp
        move.l  a0,STE_ENG_CUR.l
        move.l  a1,STE_SFX_CUR.l
.sm_ret:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ===========================================================================
; 4. STE JagPad ($ff9200/$ff9202) & Analog Paddle ($ff9211/$ff9213) Controls
; ===========================================================================
fn_m6_init_joy:
        movem.l d0/a0-a1/a6,-(a7)
        clr.w   m6_hw_ste_joy
        clr.w   m6_ctrl_mode
        move.l  STE_HW_MCH.l,d0
        swap    d0
        cmpi.w  #1,d0                   ; STE / Mega STE
        beq.s   .ij_try
        cmpi.w  #3,d0                   ; Falcon 030
        bne.s   .ij_done
.ij_try:
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        movea.l $0008.w,a0
        move.l  a7,a6
        lea     .ij_berr(pc),a1
        move.l  a1,$0008.w
        tst.w   HW_JOY_PAD.w            ; read-only BERR probe
        move.w  #1,m6_hw_ste_joy
        move.w  #1,m6_ctrl_mode         ; default JAGPAD on STE/MSTE/Falcon
.ij_berr:
        movea.l a6,a7
        move.l  a0,$0008.w
        move.w  (a7)+,sr
.ij_done:
        movem.l (a7)+,d0/a0-a1/a6
        rts

fn_m6_ste_joy_vbl:
        jsr     F1A_ORIG_JOY.l          ; run stock menu/flight joystick handler first
        tst.w   m6_hw_ste_joy
        beq.w   .jv_ret
        move.w  m6_ctrl_mode(pc),d0
        beq.w   .jv_ret
        movem.l d0-d3/a0,-(a7)
        cmpi.w  #2,d0
        beq.w   .jv_paddle

        ; Mode 1: JagPad row 0 (D-pad + Fire A/Pause) & row 1..3 keypad/B/C/Option
        move.w  #$fffe,HW_JOY_PAD.w
        move.w  HW_JOY_PAD.w,d0
        move.w  HW_JOY_BTN.w,d1
        not.w   d0
        not.w   d1
        ; Bits 8..11 = Up/Dn/Lt/Rt; skip if all 4 read 1 (floating/no pad)
        lsr.w   #8,d0
        andi.w  #$000f,d0
        cmpi.w  #$000f,d0
        beq.w   .jv_done
        or.b    d0,F1A_JOY1_MIR.l
        or.b    d0,F1A_JOY1_RAW.l
        btst    #1,d1                   ; Fire A
        beq.s   .jv_kp
        bclr    #7,F1A_BTN_FIRE.l
.jv_kp:
        ; Only inject edge-triggered JagPad keypad scancodes during live flight
        cmpi.l  #'HEAD',F23_HEAD_SIG.l
        bne.w   .jv_done
        tst.w   F1A_PAUSED.l
        bne.w   .jv_done
        moveq   #0,d2
        btst    #0,d1                   ; Pause
        beq.s   .kp_r1
        bset    #0,d2
.kp_r1: move.w  #$fffd,HW_JOY_PAD.w
        move.w  HW_JOY_BTN.w,d1
        not.w   d1
        btst    #1,d1                   ; Fire B -> Space
        beq.s   .kp_r2
        bset    #1,d2
.kp_r2: move.w  #$fffb,HW_JOY_PAD.w
        move.w  HW_JOY_BTN.w,d1
        not.w   d1
        btst    #1,d1                   ; Fire C -> Return
        beq.s   .kp_r3
        bset    #2,d2
.kp_r3: move.w  #$fff7,HW_JOY_PAD.w
        move.w  HW_JOY_BTN.w,d1
        not.w   d1
        btst    #1,d1                   ; Option -> F (FLIR)
        beq.s   .kp_edge
        bset    #3,d2
.kp_edge:
        move.l  m6_jag_prev(pc),d3
        move.l  d2,m6_jag_prev
        not.l   d3
        and.l   d3,d2
        beq.s   .jv_done
        lea     jag_sc_tbl(pc),a0
        moveq   #3,d3
.kp_lp: btst    d3,d2
        beq.s   .kp_n
        move.b  0(a0,d3.w),F1A_LAST_KEY.l
        bra.s   .jv_done
.kp_n:  dbra    d3,.kp_lp
        bra.s   .jv_done

.jv_paddle:
        cmpi.l  #'HEAD',F23_HEAD_SIG.l
        bne.w   .jv_done
        tst.w   F1A_PAUSED.l
        bne.w   .jv_done
        moveq   #0,d0
        move.b  HW_PADDLE_X.w,d0
        move.w  d0,F1A_CUR_X.l
        move.b  HW_PADDLE_Y.w,d0
        move.w  d0,F1A_CUR_Y.l
        move.w  HW_JOY_BTN.w,d1
        not.w   d1
        andi.w  #3,d1
        beq.s   .jv_done
        bclr    #7,F1A_BTN_FIRE.l
.jv_done:
        movem.l (a7)+,d0-d3/a0
.jv_ret:
        rts

; ===========================================================================
; Tables & Status Strings
; ===========================================================================
jag_sc_tbl:
        dc.b    $19,$39,$1c,$21         ; Pause->P, FireB->SPC, FireC->RET, Opt->F

; 16-sector RWR/SAM stereo pan gains: (vol_L.b, vol_R.b)
pan_lr_tbl:
        dc.b    10,10, 8,12, 6,13, 4,15, 3,15, 4,15, 6,13, 8,12
        dc.b    10,10, 12,8, 13,6, 15,4, 15,3, 15,4, 13,6, 12,8

str_flir_off:   dc.b    'FLIR NIGHT VISION: OFF',0
str_flir_grn:   dc.b    'FLIR NIGHT VISION: GREEN',0
str_flir_amb:   dc.b    'FLIR NIGHT VISION: AMBER',0
str_cam_msl:    dc.b    'MISSILE CAM',0
str_cam_thr:    dc.b    'TACTICAL THREAT VIEW',0
str_cam_rev:    dc.b    'REVERSE THREAT CAM',0
str_cam_ch:     dc.b    'TACTICAL CHASE VIEW',0
str_cam_cp:     dc.b    'COCKPIT VIEW',0
m6_end:
