; =============================================================================
; Powerdrome (Atari ST) — Amiga Controls & Decoupled Physics Payload
; Assembled with: vasmm68k_mot -m68000 -Fbin -opt-allbra -L pd_payload.lst
; Appended to ACTARUS.PRG TEXT segment at TEXT+$1eb84 (4-byte aligned).
;
; Position-independent PC-relative code (zero internal relocations!).
; Calls original game routines via `bsr.w get_text_base` -> a0 = TEXT base.
; =============================================================================

PAYLOAD_ORG     equ $1eb84
STEP_TICKS      equ 16          ; _hz_200 ticks per physics step (12.50 Hz = 8 MHz ST baseline)
MAX_DT_TICKS    equ 48          ; Clamp frame dt to 3 steps max (no spiral of death)
AB_MIN_SPEED    equ 56          ; ~4th mark on speed bar ($7d..$a0 max)

                org PAYLOAD_ORG

pd_payload_start:

; =============================================================================
; State variables (PC-relative RW data inside payload)
; =============================================================================
pd_ff_level:    dc.w 0          ; Force Field level: 0 (off) .. 9 (max)
pd_ff_saved:    dc.w 5          ; Saved level for Z toggle
pd_ap_active:   dc.w 0          ; 1 if Autopilot active this step
pd_ap_prev:     dc.w 0          ; previous Autopilot state for HUD edge msg
pd_msg_dirty:   dc.w 0          ; 1 while our HUD message is displayed
pd_mode:        dc.w 0          ; 0=normal (full $7ffc), 1=physics only, 2=render only
pd_valid:       dc.w 0          ; 1 if prev/curr interpolation snapshots are valid
pd_accum:       dc.l 0          ; _hz_200 accumulator (0..STEP_TICKS-1 after stepping)
pd_last_hz:     dc.l 0          ; last observed _hz_200 ($4ba)
pd_render_frames: dc.l 0        ; render frame counter for FPS verification
pd_menu_hover:  dc.w -2         ; last hovered Race Control button (-2=force redraw, -1=none, 0..8)
pd_tune_hover:  dc.w -2         ; last hovered Tune-Up button (-2=force redraw, -1=none, 0..10)
pd_pit_shown:   dc.w 0          ; 1 once pit launch hint has been drawn for this pit visit
pd_mouse_sens:  dc.w 3          ; Mouse sensitivity: 1=0.25x, 2=0.5x, 3=1.0x (default), 4=1.5x, 5=2.0x
ms_mult_tbl:    dc.w 2,4,8,12,16 ; fixed-point /8 multipliers for levels 1..5
pd_vdo_cookie:  dc.l 0          ; _VDO cookie (0=ST, $10000=STE, $20000=TT, $30000=Falcon)
pd_snd_cookie:  dc.l 0          ; _SND cookie (bit 1 = STE/TT/Falcon DMA sound)
pd_ste_buf:     dc.l 0          ; pointer to loaded AWK\STE.DAT buffer (0 if unavailable)
pd_has_dma:     dc.w 0          ; 1 if STE DMA bank loaded & ready
pd_dma_start:   dc.l 0          ; temp start address for Supexec DMA trigger
pd_dma_end:     dc.l 0          ; temp end address for Supexec DMA trigger
pd_use_p1_raster: dc.w 0        ; 1 on STE/MegaSTE/Falcon (loads PS.PCC + 3-band Timer-B)
pd_raster_on:   dc.w 0          ; 1 while title-screen Timer-B raster split is installed
pd_old_vbl:     dc.l 0          ; saved $70 VBL vector
pd_old_tb:      dc.l 0          ; saved $120 Timer-B vector
pd_old_iera:    dc.b 0
pd_old_imra:    dc.b 0
pd_old_tbcr:    dc.b 0
pd_old_tbdr:    dc.b 0
str_ps_name:    dc.b "PS",0
                even

; Interpolation snapshots
pos_prev:       dc.w 0,0,0      ; world X, Y, Z
pos_curr:       dc.w 0,0,0
rot_prev:       dcb.w 9,0       ; 3x3 matrix ($36e..$37e)
rot_curr:       dcb.w 9,0
bank_prev:      dc.w 0          ; bank angle $f6
bank_curr:      dc.w 0
; Save original $342/$344/$346 and $36e/$f6 during render
pos_save_cam:   dc.w 0,0,0
rot_save:       dcb.w 9,0
bank_save:      dc.w 0

; HUD message strings (Powerdrome terminator is ETX = $03)
msg_ff_off:     dc.b "FORCE FIELD OFF",3
msg_ff_buf:     dc.b "FORCE FIELD: 0",3
msg_ap_on:      dc.b "AUTOPILOT ON",3
msg_ap_off:     dc.b "AUTOPILOT OFF",3
msg_ms_buf:     dc.b "M.SENS: 3",3
                even

; =============================================================================
; Helper: compute TEXT base in a0 (preserves all other regs)
; =============================================================================
get_text_base:
                lea     pd_payload_start(pc), a0
                suba.l  #PAYLOAD_ORG, a0
                rts

; =============================================================================
; Helper: print HUD message (a3 = string ptr) using original $e0b4
; Draws directly into BOTH double buffers ($1ea92 and $1ea96) so the message
; appears immediately on the cockpit MFD without waiting for a backup refresh.
; Preserves d0-d7/a0-a5
; =============================================================================
pd_print_msg:
                movem.l d0-d7/a0-a5, -(a7)
                move.l  $34c(a6), -(a7)
                move.w  $a8(a6), -(a7)
                clr.w   $a8(a6)             ; skip Vsync inside $e0b4
                move.l  a3, -(a7)           ; save string ptr

                ; Draw to buffer 1 ($1ea92)
                bsr.w   get_text_base
                movea.l a0, a1
                adda.l  #$e0b4, a1
                adda.l  #$1ea92, a0
                move.l  (a0), $34c(a6)
                move.l  (a7), a3
                jsr     (a1)

                ; Draw to buffer 2 ($1ea96)
                bsr.w   get_text_base
                movea.l a0, a1
                adda.l  #$e0b4, a1
                adda.l  #$1ea96, a0
                move.l  (a0), $34c(a6)
                move.l  (a7)+, a3
                jsr     (a1)

                move.w  (a7)+, $a8(a6)
                move.l  (a7)+, $34c(a6)
                lea     pd_msg_dirty(pc), a0
                move.w  #1, (a0)
                movem.l (a7)+, d0-d7/a0-a5
                rts

; Clear cockpit MFD message box on both double buffers when $58 >= $5e
pd_clear_msg_if_expired:
                lea     pd_msg_dirty(pc), a0
                tst.w   (a0)
                beq.b   .cme_done
                move.l  $58(a6), d0
                cmp.l   $5e(a6), d0
                blt.b   .cme_done
                clr.w   (a0)
                movem.l d0-d7/a0-a5, -(a7)
                move.l  $34c(a6), -(a7)
                move.w  #$000c, $3e2(a6)
                move.w  #$00a1, $3e4(a6)
                move.w  #$000e, $3e6(a6)
                move.w  #$00be, $3e8(a6)
                bsr.w   get_text_base
                movea.l a0, a1
                adda.l  #$fe6c, a1
                adda.l  #$1ea92, a0
                move.l  (a0), $34c(a6)
                jsr     (a1)
                bsr.w   get_text_base
                movea.l a0, a1
                adda.l  #$fe6c, a1
                adda.l  #$1ea96, a0
                move.l  (a0), $34c(a6)
                jsr     (a1)
                move.l  (a7)+, $34c(a6)
                movem.l (a7)+, d0-d7/a0-a5
.cme_done:      rts

; =============================================================================
; Helper: Kbshift(-1) -> d0.b (bit0=Right Shift, bit1=Left Shift)
; Preserves d1-d2/a0-a2
; =============================================================================
pd_kbshift:
                movem.l d1-d2/a0-a2, -(a7)
                move.w  #$ffff, -(a7)
                move.w  #$000b, -(a7)
                trap    #13
                addq.l  #4, a7
                movem.l (a7)+, d1-d2/a0-a2
                rts

; =============================================================================
; Helper: snapshot current physics state -> pos_curr, rot_curr, bank_curr
; =============================================================================
snap_curr:
                lea     pos_curr(pc), a1
                move.w  $108(a6), (a1)+
                move.w  $10a(a6), (a1)+
                move.w  $10c(a6), (a1)+
                lea     rot_curr(pc), a1
                lea     $36e(a6), a2
                moveq   #8, d0
.rc:            move.w  (a2)+, (a1)+
                dbra    d0, .rc
                lea     bank_curr(pc), a1
                move.w  $f6(a6), (a1)
                rts

; Helper: copy curr -> prev
copy_curr_to_prev:
                lea     pos_curr(pc), a1
                lea     pos_prev(pc), a2
                move.l  (a1)+, (a2)+
                move.w  (a1)+, (a2)+
                lea     rot_curr(pc), a1
                lea     rot_prev(pc), a2
                moveq   #8, d0
.cp:            move.w  (a1)+, (a2)+
                dbra    d0, .cp
                lea     bank_curr(pc), a1
                lea     bank_prev(pc), a2
                move.w  (a1), (a2)
                rts

; Helper: apply interpolated camera pos, 3x3 matrix, and bank angle
; d6 = alpha in 0..15 (STEP_TICKS = 16)
apply_interp:
                movem.l d0-d7/a0-a3, -(a7)
                ; Save original render state
                lea     pos_save_cam(pc), a3
                move.w  $342(a6), (a3)+
                move.w  $344(a6), (a3)+
                move.w  $346(a6), (a3)+
                lea     rot_save(pc), a3
                lea     $36e(a6), a1
                moveq   #8, d0
.sr:            move.w  (a1)+, (a3)+
                dbra    d0, .sr
                lea     bank_save(pc), a3
                move.w  $f6(a6), (a3)

                ; Lerp world pos and negate into $342/$344/$346(a6)
                lea     pos_prev(pc), a1
                lea     pos_curr(pc), a2
                ; X
                move.w  (a1)+, d0
                move.w  (a2)+, d1
                sub.w   d0, d1
                muls.w  d6, d1
                asr.l   #4, d1
                add.w   d1, d0
                neg.w   d0
                move.w  d0, $342(a6)
                ; Y
                move.w  (a1)+, d0
                move.w  (a2)+, d1
                sub.w   d0, d1
                muls.w  d6, d1
                asr.l   #4, d1
                add.w   d1, d0
                neg.w   d0
                move.w  d0, $344(a6)
                ; Z
                move.w  (a1)+, d0
                move.w  (a2)+, d1
                sub.w   d0, d1
                muls.w  d6, d1
                asr.l   #4, d1
                add.w   d1, d0
                neg.w   d0
                move.w  d0, $346(a6)

                ; Lerp 9 words of 3x3 matrix into $36e(a6)
                lea     rot_prev(pc), a1
                lea     rot_curr(pc), a2
                lea     $36e(a6), a3
                moveq   #8, d7
.lr:            move.w  (a1)+, d0
                move.w  (a2)+, d1
                sub.w   d0, d1
                muls.w  d6, d1
                asr.l   #4, d1
                add.w   d1, d0
                move.w  d0, (a3)+
                dbra    d7, .lr

                ; Lerp bank angle $f6(a6) along shortest arc mod 360
                lea     bank_prev(pc), a1
                move.w  (a1), d0
                lea     bank_curr(pc), a2
                move.w  (a2), d1
                sub.w   d0, d1
                cmp.w   #180, d1
                ble.b   .b1
                sub.w   #360, d1
.b1:            cmp.w   #-180, d1
                bge.b   .b2
                add.w   #360, d1
.b2:            muls.w  d6, d1
                asr.l   #4, d1
                add.w   d1, d0
                cmp.w   #360, d0
                blt.b   .b3
                sub.w   #360, d0
.b3:            cmp.w   #-360, d0
                bgt.b   .b4
                add.w   #360, d0
.b4:            move.w  d0, $f6(a6)

                movem.l (a7)+, d0-d7/a0-a3
                rts

restore_interp:
                movem.l d0/a1-a3, -(a7)
                lea     pos_save_cam(pc), a3
                move.w  (a3)+, $342(a6)
                move.w  (a3)+, $344(a6)
                move.w  (a3)+, $346(a6)
                lea     rot_save(pc), a3
                lea     $36e(a6), a1
                moveq   #8, d0
.rr:            move.w  (a3)+, (a1)+
                dbra    d0, .rr
                lea     bank_save(pc), a3
                move.w  (a3), $f6(a6)
                movem.l (a7)+, d0/a1-a3
                rts

; =============================================================================
; HOOK 4a: pd_race_tick (called from TEXT+$75da in main race loop)
; Runs fixed-timestep physics at 12.50 Hz (STEP_TICKS=16 of _hz_200)
; and renders every iteration at full native FPS with smooth interpolation!
; =============================================================================
pd_race_tick:
                movem.l d0-d7/a0-a5, -(a7)
                ; Original check at $75da: if $a8(a6) != 0, call $4d2e
                tst.w   $a8(a6)
                beq.b   .no_4d2e
                bsr.w   get_text_base
                lea     $4d2e(a0), a1
                jsr     (a1)
.no_4d2e:
                move.l  $4ba.l, d0          ; current _hz_200

                ; Check if first frame or coming back from pause/pit/menu
                lea     pd_valid(pc), a2
                tst.w   (a2)
                beq.b   .reset_ts

                lea     pd_last_hz(pc), a3
                move.l  d0, d1
                sub.l   (a3), d1            ; dt = now - last_hz
                move.l  d0, (a3)
                tst.l   d1
                bmi.b   .reset_ts
                cmp.l   #100, d1            ; > 0.5s gap => reset
                bgt.b   .reset_ts
                cmp.l   #MAX_DT_TICKS, d1
                ble.b   .dt_ok
                moveq   #MAX_DT_TICKS, d1
.dt_ok:
                lea     pd_accum(pc), a4
                add.l   d1, (a4)
                bra.b   .step_loop

.reset_ts:
                lea     pd_pit_shown(pc), a3
                clr.w   (a3)
                move.w  #1, (a2)            ; pd_valid = 1
                lea     pd_last_hz(pc), a3
                move.l  d0, (a3)
                lea     pd_accum(pc), a4
                move.l  #STEP_TICKS, (a4)   ; run 1 immediate step
                bsr.w   snap_curr
                bsr.w   copy_curr_to_prev

.step_loop:
                lea     pd_accum(pc), a4
                cmp.l   #STEP_TICKS, (a4)
                blt.b   .do_render
                sub.l   #STEP_TICKS, (a4)

                ; Previous = current before stepping
                bsr.w   snap_curr
                bsr.w   copy_curr_to_prev

                ; Run ONE pure-physics step
                lea     pd_mode(pc), a5
                move.w  #1, (a5)
                bsr.w   get_text_base
                lea     $7ffc(a0), a1
                jsr     (a1)
                lea     pd_mode(pc), a5
                clr.w   (a5)

                ; Snapshot new physics state & tick $58(a6) once per physics step
                bsr.w   snap_curr
                addq.l  #1, $58(a6)

                bra.b   .step_loop

.do_render:
                ; Check if we should render interpolated frame
                lea     pd_accum(pc), a4
                move.l  (a4), d6            ; alpha = 0..STEP_TICKS-1 (0..15)
                cmp.l   #STEP_TICKS, d6
                blo.b   .a_ok
                moveq   #STEP_TICKS-1, d6
.a_ok:
                ; On slow 8 MHz ST where every frame runs 1 physics step, alpha is small.
                ; On 16/32 MHz machines, alpha steps smoothly across 0..15!
                bsr.w   apply_interp

                ; Run pure-render pass
                lea     pd_mode(pc), a5
                move.w  #2, (a5)
                bsr.w   get_text_base
                lea     $7ffc(a0), a1
                jsr     (a1)
                lea     pd_mode(pc), a5
                clr.w   (a5)

                bsr.w   restore_interp
                bsr.w   pd_clear_msg_if_expired
                lea     pd_render_frames(pc), a4
                addq.l  #1, (a4)

                movem.l (a7)+, d0-d7/a0-a5
                rts

; =============================================================================
; HOOK 4c: pd_7ffc_entry (TEXT+$7ffc)
; Original: lea.l $1b4.l, a6 (6 bytes)
; In RENDER_ONLY mode (pd_mode==2), jump straight to $84a8 (render)!
; =============================================================================
pd_7ffc_entry:
                bsr.w   get_text_base
                lea     $1b4(a0), a6        ; equivalent to lea.l $1b4.l, a6 (relocated)
                move.w  pd_mode(pc), d0
                cmp.w   #2, d0
                beq.b   .render_only
                lea     $8002(a0), a1
                jmp     (a1)
.render_only:
                bsr.w   do_render_block
                ; Return from $7ffc
                rts

; Helper: run original $84a8..$84c6 and $8548..$8550 render calls
do_render_block:
                bsr.w   get_text_base
                lea     $bd6a(a0), a1
                jsr     (a1)                ; 3D track & objects
                bsr.w   get_text_base
                lea     $c5e4(a0), a1
                jsr     (a1)                ; speed bar HUD
                bsr.w   get_text_base
                lea     $fc02(a0), a1
                jsr     (a1)                ; horizon / sky strip
                bsr.w   get_text_base
                lea     $fcee(a0), a1
                jsr     (a1)                ; engine glow
                btst.b  #5, $115(a6)
                beq.b   .no_fx
                bsr.w   get_text_base
                lea     $10368(a0), a1
                jsr     (a1)
.no_fx:
                bsr.w   get_text_base
                lea     $a3e6(a0), a1
                jsr     (a1)                ; timer HUD
                bsr.w   get_text_base
                lea     $4a16(a0), a1
                jsr     (a1)                ; cockpit stick HUD
                rts
pd_84a8_orig:   rts                         ; unused label anchor

; =============================================================================
; HOOK 4d: pd_render_gate (TEXT+$84a8)
; Original: bsr.w $bd6a; bsr.w $c5e4 (8 bytes)
; In PHYSICS_ONLY mode (pd_mode==1), skip render block and jump to $84c6!
; =============================================================================
pd_render_gate:
                move.w  pd_mode(pc), d0
                cmp.w   #1, d0
                beq.b   .skip_render
                bsr.w   get_text_base
                lea     $bd6a(a0), a1
                jsr     (a1)
                bsr.w   get_text_base
                lea     $c5e4(a0), a1
                jsr     (a1)
                bsr.w   get_text_base
                lea     $84b0(a0), a1
                jmp     (a1)
.skip_render:
                bsr.w   get_text_base
                lea     $84c6(a0), a1
                jmp     (a1)

; =============================================================================
; HOOK 4e: pd_hud_gate (TEXT+$8548)
; Original: bsr.w $a3e6; bsr.w $4a16 (8 bytes)
; In PHYSICS_ONLY mode (pd_mode==1), skip HUD draw and jump to $8550!
; =============================================================================
pd_hud_gate:
                move.w  pd_mode(pc), d0
                cmp.w   #1, d0
                beq.b   .skip_hud
                bsr.w   get_text_base
                lea     $a3e6(a0), a1
                jsr     (a1)
                bsr.w   get_text_base
                lea     $4a16(a0), a1
                jsr     (a1)
.skip_hud:
                bsr.w   get_text_base
                lea     $8550(a0), a1
                jmp     (a1)

; =============================================================================
; HOOK 3a: pd_joystick (TEXT+$8970)
; Fixes ST joystick bugs:
;   1. Actually writes clamped X (-150..+150) back to $3b0(a6)
;   2. Actually writes clamped Y (-100..+100) back to $3b2(a6)
;   3. Smooth X self-centering decay (1/8 per step) when L/R released
;   4. Amiga throttle/afterburner mapping:
;        Fire + Up   = accelerate ($3b4 = 1)
;        Fire + Down = brake ($3b4 = 2)
;        Fire alone (no U/D) while speed >= AB_MIN_SPEED = afterburner ($3b4 = 3)
; =============================================================================
pd_joystick:
                move.w  #0, $3b4(a6)
                move.w  #0, $3ae(a6)
                moveq   #0, d0
                move.b  $3ad(a6), d0        ; raw IKBD joystick packet
                btst    #7, d0              ; Fire button pressed?
                bne.w   .fire_pressed

                ; --- X axis (Left=bit2, Right=bit3) ---
                move.w  $3b0(a6), d1
                bpl.b   .xabs
                neg.w   d1
.xabs:          move.w  #$00af, d2          ; 175
                sub.w   d1, d2
                muls.w  #$0028, d2          ; 40
                asr.l   #8, d2

                btst    #2, d0              ; Left?
                beq.b   .chk_right
                move.w  $3b0(a6), d1
                bmi.b   .l_sub
                asr.w   #2, d1
                add.w   d1, d2
.l_sub:         sub.w   d2, $3b0(a6)
                move.w  $3b0(a6), d1
                cmp.w   #$ff6a, d1          ; -150
                bge.b   .l_ok
                move.w  #$ff6a, d1
                move.w  d1, $3b0(a6)        ; FIX: write back clamp!
.l_ok:          move.w  #1, $3ae(a6)
                bra.b   .do_y

.chk_right:     btst    #3, d0              ; Right?
                beq.b   .x_center
                move.w  $3b0(a6), d1
                bpl.b   .r_add
                neg.w   d1
                asr.w   #2, d1
                add.w   d1, d2
.r_add:         add.w   d2, $3b0(a6)
                move.w  $3b0(a6), d1
                cmp.w   #$0096, d1          ; +150
                ble.b   .r_ok
                move.w  #$0096, d1
                move.w  d1, $3b0(a6)        ; FIX: write back clamp!
.r_ok:          move.w  #1, $3ae(a6)
                bra.b   .do_y

.x_center:      ; FIX: smooth X-axis self-centering decay on release!
                move.w  $3b0(a6), d1
                beq.b   .do_y
                asr.w   #3, d1
                bne.b   .xd_sub
                ; Ensure tail reaches exact zero (no stuck +-1..7)
                tst.w   $3b0(a6)
                bpl.b   .xd_pos
                addq.w  #1, $3b0(a6)
                bra.b   .do_y
.xd_pos:        subq.w  #1, $3b0(a6)
                bra.b   .do_y
.xd_sub:        sub.w   d1, $3b0(a6)

                ; --- Y axis (Up=bit0, Down=bit1) ---
.do_y:          move.w  $3b2(a6), d1
                bpl.b   .yabs
                neg.w   d1
.yabs:          move.w  #$007d, d2          ; 125
                sub.w   d1, d2
                muls.w  #$0040, d2          ; 64
                asr.l   #8, d2

                btst    #0, d0              ; Up?
                beq.b   .chk_down
                move.w  $3b2(a6), d1
                bmi.b   .u_sub
                asr.w   #1, d1
                add.w   d1, d2
.u_sub:         sub.w   d2, $3b2(a6)
                move.w  $3b2(a6), d1
                cmp.w   #$ff9c, d1          ; -100
                bge.b   .u_ok
                move.w  #$ff9c, d1
                move.w  d1, $3b2(a6)        ; FIX: write back clamp!
.u_ok:          move.w  #2, $3ae(a6)
                rts

.chk_down:      btst    #1, d0              ; Down?
                beq.b   .y_center
                move.w  $3b2(a6), d1
                bpl.b   .d_add
                neg.w   d1
                asr.w   #1, d1
                add.w   d1, d2
.d_add:         add.w   d2, $3b2(a6)
                move.w  $3b2(a6), d1
                cmp.w   #$0064, d1          ; +100
                ble.b   .d_ok
                move.w  #$0064, d1
                move.w  d1, $3b2(a6)        ; FIX: write back clamp!
.d_ok:          move.w  #2, $3ae(a6)
                rts

.y_center:      move.w  $3b2(a6), d1
                beq.b   .y_done
                asr.w   #3, d1
                bne.b   .yd_sub
                tst.w   $3b2(a6)
                bpl.b   .yd_pos
                addq.w  #1, $3b2(a6)
                rts
.yd_pos:        subq.w  #1, $3b2(a6)
                rts
.yd_sub:        sub.w   d1, $3b2(a6)
.y_done:        rts

.fire_pressed:
                btst    #0, d0              ; Fire + Up -> accelerate
                beq.b   .fp_chk_down
                move.w  #1, $3b4(a6)
                rts
.fp_chk_down:   btst    #1, d0              ; Fire + Down -> brake
                beq.b   .fp_alone
                move.w  #2, $3b4(a6)
                rts
.fp_alone:      ; Amiga afterburner: Fire alone while at/above mark 4
                cmp.w   #AB_MIN_SPEED, $170(a6)
                blt.b   .fp_ret
                move.w  #3, $3b4(a6)        ; signal accel + afterburner!
.fp_ret:        rts

; =============================================================================
; HOOK 3b: pd_accel_check (TEXT+$8624)
; Replaces ST's `Kbshift & 3` afterburner check with Amiga behavior:
;   - Mouse: Right button (bit0) = accel; BOTH buttons (bit0+bit1) & spd>=mark4 = afterburner
;   - Joystick: $3b4=1 = accel; $3b4=3 (Fire alone >= mark4) = afterburner
;   - Fallback: Left Shift (Kbshift bit1) = afterburner. Right Shift NEVER triggers AB!
; Jumps back to $86fc (no accel), $864a (normal accel), or $865c (afterburner).
; =============================================================================
pd_accel_check:
                move.w  $3b4(a6), d7
                btst    #0, d7              ; bit0 set? (accel or both buttons)
                beq.b   .no_accel

                ; Check both buttons ($3b4 & 3 == 3) + speed >= AB_MIN_SPEED
                move.w  d7, d0
                and.w   #3, d0
                cmp.w   #3, d0
                bne.b   .chk_lshift
                cmp.w   #AB_MIN_SPEED, $170(a6)
                bge.b   .do_ab
                bra.b   .normal_accel

.chk_lshift:
                bsr.w   pd_kbshift
                btst    #1, d0              ; Left Shift ONLY (bit 0 = Right Shift reserved for Autopilot!)
                bne.b   .do_ab

.normal_accel:
                bsr.w   get_text_base
                lea     $864a(a0), a1
                jmp     (a1)
.do_ab:
                bsr.w   get_text_base
                lea     $865c(a0), a1
                jmp     (a1)
.no_accel:
                bsr.w   get_text_base
                lea     $86fc(a0), a1
                jmp     (a1)

; =============================================================================
; HOOK 3c: pd_force_field_pos (TEXT+$8376)
; Original: add.w d1,d5; add.w d2,d6; add.w d3,d7 (6 bytes)
; Applies proportional pull toward current track segment centerline when FF > 0.
; =============================================================================
pd_force_field_pos:
                add.w   d1, d5
                add.w   d2, d6
                add.w   d3, d7

                move.w  pd_ff_level(pc), d0
                beq.b   .ffp_done
                tst.w   $d4(a6)             ; only when engines are running
                beq.b   .ffp_done
                tst.w   $210(a6)            ; not while crashed/stopped
                bne.b   .ffp_done

                movem.l d0-d4/a0-a3, -(a7)
                move.w  d5, -(a7)           ; save new world X ($9ff6 clobbers d5!)
                move.w  d0, -(a7)           ; save FF level

                ; Query centerline of current segment $fa(a6) -> (d1,d2,d3)
                move.w  $fa(a6), d0
                bsr.w   get_text_base
                lea     $9ff6(a0), a3
                jsr     (a3)                ; returns d1=cx, d2=cy, d3=cz

                move.w  (a7)+, d4           ; d4 = FF level (1..9)
                move.w  (a7)+, d5           ; restore new world X
                ; If Autopilot active, boost centering pull slightly (min 6)
                lea     pd_ap_active(pc), a1
                tst.w   (a1)
                beq.b   .no_ap_boost
                cmp.w   #6, d4
                bge.b   .no_ap_boost
                moveq   #6, d4
.no_ap_boost:
                ; Pull X, Y, Z toward centerline: delta = ((c - p) * d4) >> 6
                ; (At FF=9, ~14% per step; clamped to +-160 units/step)
                sub.w   d5, d1
                muls.w  d4, d1
                asr.l   #6, d1
                bsr.w   clamp_pull
                add.w   d1, d5

                sub.w   d6, d2
                muls.w  d4, d2
                asr.l   #6, d2
                bsr.w   clamp_pull
                add.w   d2, d6

                sub.w   d7, d3
                muls.w  d4, d3
                asr.l   #6, d3
                bsr.w   clamp_pull
                add.w   d3, d7

                movem.l (a7)+, d0-d4/a0-a3
.ffp_done:      rts

clamp_pull:
                cmp.w   #160, d1
                ble.b   .cp1
                move.w  #160, d1
.cp1:           cmp.w   #-160, d1
                bge.b   .cp2
                move.w  #-160, d1
.cp2:           rts

; =============================================================================
; HOOK 3d: pd_force_field_steer (TEXT+$8298)
; Original: bsr $66c0; bsr $660c; bsr $677a (12 bytes)
; When Force Field > 0:
;   - Dampens roll delta ($33c) and nudges roll gently level
;   - If Right Shift held (Autopilot!): steers yaw ($33e) and pitch ($340? no $33c!)
;     toward centerline 2 segments ahead using ship's 3x3 basis ($380(a6)).
; =============================================================================
pd_force_field_steer:
                movem.l d0-d7/a0-a5, -(a7)
                lea     pd_ap_active(pc), a4
                clr.w   (a4)

                move.w  pd_ff_level(pc), d4
                beq.w   .do_rot             ; FF off -> normal steering

                ; Check Right Shift (Kbshift bit 0) for Autopilot
                bsr.w   pd_kbshift
                btst    #0, d0
                beq.b   .ff_damp_only

                ; Autopilot ENGAGED!
                move.w  #1, (a4)
                ; Look ahead 2 segments: seg = ($fa + 2) mod $76
                move.w  $fa(a6), d0
                addq.w  #2, d0
                move.w  $76(a6), d1
                cmp.w   d1, d0
                blt.b   .seg_ok
                sub.w   d1, d0
.seg_ok:
                bsr.w   get_text_base
                lea     $9ff6(a0), a3
                jsr     (a3)                ; target (d1=tx, d2=ty, d3=tz)

                ; Vector d = target - ship_pos
                sub.w   $108(a6), d1
                sub.w   $10a(a6), d2
                sub.w   $10c(a6), d3
                ; Scale down slightly to avoid muls overflow (>> 2)
                asr.w   #2, d1
                asr.w   #2, d2
                asr.w   #2, d3

                ; Dot with ship basis at $380(a6):
                ; col0 (Right)   = ($380, $386, $38c)
                ; col1 (Up)      = ($382, $388, $38e)
                ; col2 (Forward) = ($384, $38a, $390)
                ; dot_right -> d5
                move.w  d1, d5
                muls.w  $380(a6), d5
                move.w  d2, d6
                muls.w  $386(a6), d6
                add.l   d6, d5
                move.w  d3, d6
                muls.w  $38c(a6), d6
                add.l   d6, d5
                asr.l   #8, d5              ; normalize roughly

                ; dot_up -> d7
                move.w  d1, d7
                muls.w  $382(a6), d7
                move.w  d2, d6
                muls.w  $388(a6), d6
                add.l   d6, d7
                move.w  d3, d6
                muls.w  $38e(a6), d6
                add.l   d6, d7
                asr.l   #8, d7

                ; Compute proportional yaw ($33e) and pitch ($33c) deltas (clamped +-6 deg/step)
                ; Positive $33e turns LEFT (-col0), so yaw = -dot_right >> 6
                neg.l   d5
                asr.l   #6, d5
                cmp.l   #6, d5
                ble.b   .y1
                moveq   #6, d5
.y1:            cmp.l   #-6, d5
                bge.b   .y2
                moveq   #-6, d5
.y2:            move.w  d5, $33e(a6)

                ; Positive $33c pitches UP (+col1), so pitch = +dot_up >> 6
                asr.l   #6, d7
                cmp.l   #5, d7
                ble.b   .p1
                moveq   #5, d7
.p1:            cmp.l   #-5, d7
                bge.b   .p2
                moveq   #-5, d7
.p2:            move.w  d7, $33c(a6)

                ; Keep roll damped/level during Autopilot
                move.w  $f6(a6), d0
                asr.w   #3, d0
                neg.w   d0
                move.w  d0, $340(a6)
                bra.b   .do_rot

.ff_damp_only:
                ; Subtle bank/roll stability scaled by FF level (stronger at higher FF)
                ; At FF >= 5, dampen extreme roll jitter gently
                cmp.w   #5, d4
                blt.b   .do_rot
                move.w  $340(a6), d0
                asr.w   #1, d0
                move.w  d0, $340(a6)

.do_rot:
                ; Edge-triggered HUD message for Autopilot ON/OFF
                lea     pd_ap_active(pc), a4
                lea     pd_ap_prev(pc), a5
                move.w  (a4), d0
                cmp.w   (a5), d0
                beq.b   .ap_no_msg
                move.w  d0, (a5)
                tst.w   d0
                beq.b   .ap_msg_off
                lea     msg_ap_on(pc), a3
                bsr.w   pd_print_msg
                bra.b   .ap_no_msg
.ap_msg_off:    lea     msg_ap_off(pc), a3
                bsr.w   pd_print_msg
.ap_no_msg:
                movem.l (a7)+, d0-d7/a0-a5
                ; Call original matrix rotation calls: $66c0, $660c, $677a
                movem.l a0-a1, -(a7)
                bsr.w   get_text_base
                lea     $66c0(a0), a1
                jsr     (a1)
                bsr.w   get_text_base
                lea     $660c(a0), a1
                jsr     (a1)
                bsr.w   get_text_base
                lea     $677a(a0), a1
                jsr     (a1)
                movem.l (a7)+, a0-a1
                rts

; =============================================================================
; HOOK 3e: pd_speed_cap (TEXT+$873e)
; Original: clamps $170(a6) softly toward $3d4(a6).
; When Force Field >= 7, applies Amiga-style top-speed trade-off:
;   FF 7 -> 90%, FF 8 -> 82%, FF 9 -> 75% of $3d4(a6).
; =============================================================================
pd_speed_cap:
                move.w  $3d4(a6), d6        ; effective max speed
                move.w  pd_ff_level(pc), d7
                cmp.w   #7, d7
                blt.b   .cap_ok
                beq.b   .ff7
                cmp.w   #8, d7
                beq.b   .ff8
                ; FF 9 -> 75%
                muls.w  #3, d6
                asr.l   #2, d6
                bra.b   .cap_ok
.ff7:           ; FF 7 -> 90%
                muls.w  #9, d6
                divs.w  #10, d6
                bra.b   .cap_ok
.ff8:           ; FF 8 -> 82%
                muls.w  #82, d6
                divs.w  #100, d6
.cap_ok:
                move.w  $170(a6), d7
                cmp.w   d6, d7
                ble.b   .sc_done
                sub.w   d6, d7
                asr.w   #1, d7
                sub.w   d7, $170(a6)
.sc_done:       rts

; =============================================================================
; HOOK 3f: pd_race_key (TEXT+$7738)
; Intercepts C/c (Force Field +), X/x (Force Field -), Z/z (Force Field toggle)
; during racing. Falls through to original $7738 check (`cmp.b #$9, d0`).
; =============================================================================
pd_race_key:
                cmp.b   #'c', d0
                beq.b   .ff_inc
                cmp.b   #'C', d0
                beq.b   .ff_inc
                cmp.b   #'x', d0
                beq.b   .ff_dec
                cmp.b   #'X', d0
                beq.b   .ff_dec
                cmp.b   #'-', d0
                beq.b   .ms_dec
                cmp.b   #'[', d0
                beq.b   .ms_dec
                cmp.b   #'+', d0
                beq.b   .ms_inc
                cmp.b   #'=', d0
                beq.b   .ms_inc
                cmp.b   #']', d0
                beq.b   .ms_inc
                ; Z/z only when debug flag $1fc(a6) == 0
                tst.w   $1fc(a6)
                bne.b   .not_ours
                cmp.b   #'z', d0
                beq.b   .ff_tog
                cmp.b   #'Z', d0
                beq.b   .ff_tog
                bra.b   .not_ours

.ff_inc:        lea     pd_ff_level(pc), a2
                move.w  (a2), d2
                cmp.w   #9, d2
                bge.b   .ff_show
                addq.w  #1, d2
                move.w  d2, (a2)
                bsr.w   disengage_pitch_lock
                bra.b   .ff_show

.ff_dec:        lea     pd_ff_level(pc), a2
                move.w  (a2), d2
                ble.b   .ff_show
                subq.w  #1, d2
                move.w  d2, (a2)
                bra.b   .ff_show

.ff_tog:        lea     pd_ff_level(pc), a2
                lea     pd_ff_saved(pc), a3
                move.w  (a2), d2
                beq.b   .ff_restore
                move.w  d2, (a3)
                clr.w   (a2)
                moveq   #0, d2
                bra.b   .ff_show
.ff_restore:    move.w  (a3), d2
                bne.b   .r_ok
                moveq   #5, d2
.r_ok:          move.w  d2, (a2)
                bsr.w   disengage_pitch_lock

.ff_show:       tst.w   d2
                beq.b   .show_off
                lea     msg_ff_buf(pc), a3
                add.b   #'0', d2
                move.b  d2, 13(a3)          ; "FORCE FIELD: X"
                bsr.w   pd_print_msg
                bra.b   .ret_loop
.show_off:      lea     msg_ff_off(pc), a3
                bsr.w   pd_print_msg
.ret_loop:      bsr.w   get_text_base
                lea     $75d4(a0), a1
                jmp     (a1)

.ms_dec:        lea     pd_mouse_sens(pc), a2
                move.w  (a2), d2
                cmp.w   #1, d2
                ble.b   .ms_show
                subq.w  #1, d2
                move.w  d2, (a2)
                bra.b   .ms_show
.ms_inc:        lea     pd_mouse_sens(pc), a2
                move.w  (a2), d2
                cmp.w   #5, d2
                bge.b   .ms_show
                addq.w  #1, d2
                move.w  d2, (a2)
.ms_show:       lea     msg_ms_buf(pc), a3
                add.b   #'0', d2
                move.b  d2, 8(a3)           ; "M.SENS: X" (single line in cockpit MFD)
                bsr.w   pd_print_msg
                bra.b   .ret_loop

.not_ours:      cmp.b   #$1b, d0            ; Esc -> Pause + Controls overlay
                beq.b   .do_pause
                cmp.b   #$09, d0
                beq.b   .is_tab
                bsr.w   get_text_base
                lea     $7740(a0), a1
                jmp     (a1)
.do_pause:      bsr.w   get_text_base
                lea     $77ae(a0), a1
                jmp     (a1)
.is_tab:        bsr.w   get_text_base
                lea     $7da2(a0), a1
                jmp     (a1)

; Helper: disengage Pitch Lock ($204) if active so it never conflicts with Force Field
disengage_pitch_lock:
                tst.w   $204(a6)
                beq.b   .dpl_ok
                clr.w   $204(a6)
                move.w  $3d4(a6), d3
                asl.w   #1, d3
                move.w  d3, $3d4(a6)
                move.w  d3, $3d6(a6)
.dpl_ok:        rts

; =============================================================================
; HOOK 3g: pd_pitch_lock_hook (TEXT+$eac8)
; Ensures toggling Y (Pitch Lock) turns off Force Field so they never conflict.
; =============================================================================
pd_pitch_lock_hook:
                lea     pd_ff_level(pc), a2
                clr.w   (a2)
                tst.w   $f4(a6)
                bne.b   .pl_off
                bsr.w   get_text_base
                lea     $ead0(a0), a1
                jmp     (a1)
.pl_off:        bsr.w   get_text_base
                lea     $eb1a(a0), a1
                jmp     (a1)

; =============================================================================
; HOOK 5: pd_init_video (TEXT+$000188, replacing relocated `jsr $1c2f4`)
; Ensures ST-Low display on TT030 (Setscreen) and Falcon 030 (VIDEL VsetScreen),
; reads _VDO and _SND cookies, routes Falcon DMA->DAC if Falcon, and loads
; \AWK\STE.DAT into Malloc'd RAM when DMA audio hardware is present.
; =============================================================================
pd_init_video:
                movem.l d0-d7/a0-a6, -(a7)
                ; Read _VDO and _SND cookies via Supexec (safe at startup while TOS owns RAM)
                pea     .read_cookies(pc)
                move.w  #38, -(a7)          ; Supexec
                trap    #14
                addq.l  #6, a7
                lea     pd_vdo_cookie(pc), a0
                move.l  (a0), d0            ; d0 = _VDO value (0=ST, $10000=STE, $20000=TT, $30000=Falcon)
                ; Enable 3-band Timer-B LoadScrn32 (PS.PCC) on STE / Mega STE (verified pixel-perfect!)
                ; Plain ST, TT030, and Falcon 030 use crisp 16-col 12-bit P1.PCC (zero VIDEL/HBL risk).
                cmp.l   #$00010000, d0
                bne.b   .chk_vid_mode
                lea     pd_use_p1_raster(pc), a1
                move.w  #1, (a1)
.chk_vid_mode:
                cmp.l   #$00030000, d0
                beq.b   .falcon_stlow

                ; ST/STE/Mega STE/TT: switch to ST-Low (0) if currently not in ST-Low
                move.w  #4, -(a7)           ; Getrez
                trap    #14
                addq.l  #2, a7
                tst.w   d0
                beq.b   .vid_check_dma
                clr.w   -(a7)               ; rez = 0 (ST-Low)
                move.l  #-1, -(a7)          ; phys = unchanged
                move.l  #-1, -(a7)          ; log  = unchanged
                move.w  #5, -(a7)           ; Setscreen
                trap    #14
                lea     12(a7), a7
                bra.b   .vid_check_dma

.falcon_stlow:
                ; Falcon 030: compute ST-Low compat VIDEL mode preserving PAL/NTSC/VGA
                move.w  #-1, -(a7)
                move.w  #88, -(a7)          ; VsetMode(-1)
                trap    #14
                addq.l  #4, a7
                move.w  d0, d1
                and.w   #$0030, d1          ; preserve PAL ($20) / VGA ($10)
                move.w  d1, d2
                or.w    #$0082, d2          ; ST-Low compat (320x200 16-col)
                cmp.w   #$0010, d1          ; VGA monitor?
                bne.b   .fal_not_vga
                or.w    #$0100, d2          ; line-double on VGA
.fal_not_vga:
                move.w  d2, -(a7)           ; modecode
                move.w  #3, -(a7)           ; rez = 3 (Falcon VsetScreen)
                move.l  #-1, -(a7)          ; phys = unchanged
                move.l  #-1, -(a7)          ; log  = unchanged
                move.w  #5, -(a7)           ; VsetScreen
                trap    #14
                lea     14(a7), a7

                ; Falcon 030: route DMAPLAY (0) -> DAC (8), internal 25.175MHz (0), prescale 7 (~12.29 kHz), no handshaking (1)
                move.w  #1, -(a7)           ; protocol = 1 (no handshake)
                move.w  #7, -(a7)           ; prescale = 7 (12,292 Hz compat)
                move.w  #0, -(a7)           ; srcclk   = 0 (25.175 MHz internal)
                move.w  #8, -(a7)           ; dst      = 8 (DAC)
                move.w  #0, -(a7)           ; src      = 0 (DMAPLAY)
                move.w  #139, -(a7)         ; Devconnect
                trap    #14
                lea     12(a7), a7

.vid_check_dma:
                ; Only attempt to load STE.DAT if _SND bit 1 (DMA sound) is set
                lea     pd_snd_cookie(pc), a0
                move.l  (a0), d0
                btst    #1, d0
                beq.w   .vid_done

                ; Fopen("\AWK\STE.DAT", 0)
                clr.w   -(a7)
                pea     ste_dat_path(pc)
                move.w  #$3d, -(a7)         ; Fopen
                trap    #1
                addq.l  #8, a7
                tst.l   d0
                bmi.w   .vid_done
                move.w  d0, d6              ; d6 = file handle

                ; Fseek(0, handle, 2) -> file size in d7
                move.w  #2, -(a7)
                move.w  d6, -(a7)
                clr.l   -(a7)
                move.w  #$42, -(a7)         ; Fseek
                trap    #1
                lea     10(a7), a7
                move.l  d0, d7
                ble.w   .ste_close
                cmp.l   #163840, d7         ; sanity limit 160 KB
                bgt.w   .ste_close

                ; Fseek(0, handle, 0)
                clr.w   -(a7)
                move.w  d6, -(a7)
                clr.l   -(a7)
                move.w  #$42, -(a7)
                trap    #1
                lea     10(a7), a7

                ; Malloc(size)
                move.l  d7, -(a7)
                move.w  #$48, -(a7)         ; Malloc
                trap    #1
                addq.l  #6, a7
                tst.l   d0
                beq.w   .ste_close
                movea.l d0, a5              ; a5 = allocated buffer

                ; Fread(handle, size, buf)
                move.l  a5, -(a7)
                move.l  d7, -(a7)
                move.w  d6, -(a7)
                move.w  #$3f, -(a7)         ; Fread
                trap    #1
                lea     12(a7), a7
                cmp.l   d7, d0
                bne.b   .ste_free

                ; Verify "PSTE" magic
                cmp.l   #'PSTE', (a5)
                bne.b   .ste_free

                ; Store buffer ptr and enable STE DMA audio
                lea     pd_ste_buf(pc), a0
                move.l  a5, (a0)
                lea     pd_has_dma(pc), a0
                move.w  #1, (a0)
                bra.b   .ste_close

.ste_free:      move.l  a5, -(a7)
                move.w  #$49, -(a7)         ; Mfree
                trap    #1
                addq.l  #6, a7

.ste_close:     move.w  d6, -(a7)
                move.w  #$3e, -(a7)         ; Fclose
                trap    #1
                addq.l  #4, a7

.vid_done:
                movem.l (a7)+, d0-d7/a0-a6
                ; Jump to original startup target $1c2f4
                bsr.w   get_text_base
                adda.l  #$1c2f4, a0
                jmp     (a0)

.read_cookies:
                lea     pd_vdo_cookie(pc), a1
                clr.l   (a1)
                lea     pd_snd_cookie(pc), a2
                clr.l   (a2)
                move.l  $5a0.w, d1          ; _p_cookies
                beq.b   .rc_done
                movea.l d1, a0
.rc_loop:       move.l  (a0)+, d1
                beq.b   .rc_done
                cmp.l   #'_VDO', d1
                bne.b   .rc_chk_snd
                move.l  (a0)+, (a1)
                bra.b   .rc_loop
.rc_chk_snd:    cmp.l   #'_SND', d1
                bne.b   .rc_skip
                move.l  (a0)+, (a2)
                bra.b   .rc_loop
.rc_skip:       addq.l  #4, a0
                bra.b   .rc_loop
.rc_done:       rts

ste_dat_path:   dc.b "\AWK\STE.DAT",0
                even

; =============================================================================
; UX HOOKS: Race Control Tooltips, Tune-Up Tooltips, Pit Hint & Pause Controls
; =============================================================================

; --- Tooltip strings (Race Control, max 21 cols x 4 lines, ETX=$03) ---
tt_m_idle:      dc.b "HOVER ICON: HELP",$d,"C/X/Z: FORCE FIELD",$d,"R-SHIFT: AUTOPILOT",$d,"S/ESC: PAUSE",3
tt_m_0:         dc.b "TRACKS",$d,"CYCLE TRACK 0-6",$d,"CLICK FOR NEXT",3
tt_m_1:         dc.b "PILOTS",$d,"VIEW COMPETITORS",$d,"AND CRAFT SPECS",3
tt_m_2:         dc.b "STANDINGS",$d,"CHAMPIONSHIP",$d,"POINTS TABLE",3
tt_m_3:         dc.b "PRACTICE",$d,"SOLO LAP ON TRACK",$d,"SPACE LEAVES PIT",3
tt_m_4:         dc.b "START RACE",$d,"CHAMPIONSHIP RACE",$d,"SPACE LEAVES PIT",3
tt_m_5:         dc.b "TUNE-UP CRAFT",$d,"FLAPS, FUEL,",$d,"FILTERS AND BIAS",3
tt_m_6:         dc.b "MOUSE SENS: 3 NORM",$d,"CLICK TO CYCLE 1-5",$d,"RMB GAS / LMB BRAKE",$d,"BOTH = AFTERBURNER",3
tt_ms_1:        dc.b "MOUSE SENS: 1 V.LOW",$d,"CLICK TO CYCLE 1-5",$d,"RMB GAS / LMB BRAKE",$d,"BOTH = AFTERBURNER",3
tt_ms_2:        dc.b "MOUSE SENS: 2 LOW",$d,"CLICK TO CYCLE 1-5",$d,"RMB GAS / LMB BRAKE",$d,"BOTH = AFTERBURNER",3
tt_ms_3:        dc.b "MOUSE SENS: 3 NORM",$d,"CLICK TO CYCLE 1-5",$d,"RMB GAS / LMB BRAKE",$d,"BOTH = AFTERBURNER",3
tt_ms_4:        dc.b "MOUSE SENS: 4 HIGH",$d,"CLICK TO CYCLE 1-5",$d,"RMB GAS / LMB BRAKE",$d,"BOTH = AFTERBURNER",3
tt_ms_5:        dc.b "MOUSE SENS: 5 V.HIGH",$d,"CLICK TO CYCLE 1-5",$d,"RMB GAS / LMB BRAKE",$d,"BOTH = AFTERBURNER",3
tt_m_7:         dc.b "JOYSTICK CONTROL",$d,"FIRE+UP GAS/DN BRK",$d,"FIRE ALONE = BOOST",3
tt_m_8:         dc.b "DATALINK",$d,"2-PLAYER SERIAL",$d,"CABLE LINK",3

; --- Tooltip strings (Tune-Up, max 12 cols x 3 lines in panel under OK, ETX=$03) ---
tt_t_idle:      dc.b "HOVER ICON",$d,"FOR HELP",3
tt_t_0:         dc.b "EXIT TUNE-UP",$d,"BACK TO MENU",3
tt_t_1:         dc.b "FLAP SIZE",$d,"SMALL / MED",$d,"OR BIG",3
tt_t_2:         dc.b "STABILIZERS",$d,"SMALL / MED",$d,"OR BIG",3
tt_t_3:         dc.b "NEXT FUEL",$d,"PREM / STD",$d,"OR ECON",3
tt_t_4:         dc.b "PREV FUEL",$d,"PREM / STD",$d,"OR ECON",3
tt_t_5:         dc.b "NEXT FILTER",$d,"MATCH PLANET",$d,"ATMOSPHERE",3
tt_t_6:         dc.b "PREV FILTER",$d,"MATCH PLANET",$d,"ATMOSPHERE",3
tt_t_7:         dc.b "MORE LAPS",$d,"ADD 5 LAPS",3
tt_t_8:         dc.b "FEWER LAPS",$d,"SUB 5 LAPS",3
tt_t_9:         dc.b "BIAS: MORE",$d,"PITCH CTRL",3
tt_t_10:        dc.b "BIAS: MORE",$d,"ROLL CTRL",3

; --- Pit Garage launch hint (ETX=$03) ---
msg_pit_launch: dc.b "PRESS SPACE",$d,"TO LAUNCH",3

; --- In-game Pause + Controls card (ETX=$03) ---
msg_pause_ctl:  dc.b "PAUSED - CONTROLS",$d,$d
                dc.b "MOUSE: PITCH / ROLL",$d
                dc.b " RMB=GAS LMB=BRK",$d
                dc.b " BOTH=AFTERBURNER",$d,$d
                dc.b "JOY: PITCH / ROLL",$d
                dc.b " FIRE+UP/DN=GAS/BRK",$d
                dc.b " FIRE ALONE=BOOST",$d,$d
                dc.b "C/X/Z: FORCE FIELD",$d
                dc.b "R-SHIFT: AUTOPILOT",$d
                dc.b "Y: PITCH LOCK",$d
                dc.b "E: START ENGINES",$d
                dc.b "-/+: MOUSE SENS ("
msg_pause_sens_digit:
                dc.b "3)",$d
                dc.b "S/ESC: RESUME",$d
                dc.b "SHIFT+Q: QUIT",3
                even

; Pointer tables (PC-relative word offsets from table base — zero relocs!)
tt_m_tbl:       dc.w tt_m_0-tt_m_tbl, tt_m_1-tt_m_tbl, tt_m_2-tt_m_tbl
                dc.w tt_m_3-tt_m_tbl, tt_m_4-tt_m_tbl, tt_m_5-tt_m_tbl
                dc.w tt_m_6-tt_m_tbl, tt_m_7-tt_m_tbl, tt_m_8-tt_m_tbl

tt_ms_tbl:      dc.w tt_ms_1-tt_ms_tbl, tt_ms_2-tt_ms_tbl, tt_ms_3-tt_ms_tbl
                dc.w tt_ms_4-tt_ms_tbl, tt_ms_5-tt_ms_tbl

tt_t_tbl:       dc.w tt_t_0-tt_t_tbl, tt_t_1-tt_t_tbl, tt_t_2-tt_t_tbl
                dc.w tt_t_3-tt_t_tbl, tt_t_4-tt_t_tbl, tt_t_5-tt_t_tbl
                dc.w tt_t_6-tt_t_tbl, tt_t_7-tt_t_tbl, tt_t_8-tt_t_tbl
                dc.w tt_t_9-tt_t_tbl, tt_t_10-tt_t_tbl

; =============================================================================
; Helper: hit-test ($3b0(a6), $3b2(a6)) against hitbox table
;   in:  a0 = table ptr (array of 4x word: x1, y1, x2, y2), d7 = count
;   out: d0.w = index 0..count-1 or -1 if none
; =============================================================================
pd_hittest:
                move.w  $3b0(a6), d3        ; cursor x
                move.w  $3b2(a6), d4        ; cursor y
                moveq   #0, d0
.ht_loop:       cmp.w   (a0), d3
                blt.b   .ht_next
                cmp.w   4(a0), d3
                bgt.b   .ht_next
                cmp.w   2(a0), d4
                blt.b   .ht_next
                cmp.w   6(a0), d4
                bgt.b   .ht_next
                rts
.ht_next:       addq.l  #8, a0
                addq.w  #1, d0
                cmp.w   d7, d0
                blt.b   .ht_loop
                moveq   #-1, d0
                rts

; =============================================================================
; Helper: draw text box using native $e126 (clears via $fe6c then prints)
;   in: a3 = string ptr, d0 = y1 ($25e), d1 = y2 ($260), d2 = x1 ($262), d3 = x2 ($264)
;       a4 = target screen address
; =============================================================================
pd_draw_textbox:
                movem.l d0-d7/a0-a5, -(a7)
                move.w  $25e(a6), -(a7)
                move.w  $260(a6), -(a7)
                move.w  $262(a6), -(a7)
                move.w  $264(a6), -(a7)
                move.l  $34c(a6), -(a7)
                move.w  d0, $25e(a6)
                move.w  d1, $260(a6)
                move.w  d2, $262(a6)
                move.w  d3, $264(a6)
                move.l  a4, $34c(a6)
                bsr.w   get_text_base
                adda.l  #$e126, a0
                jsr     (a0)
                move.l  (a7)+, $34c(a6)
                move.w  (a7)+, $264(a6)
                move.w  (a7)+, $262(a6)
                move.w  (a7)+, $260(a6)
                move.w  (a7)+, $25e(a6)
                movem.l (a7)+, d0-d7/a0-a5
                rts

; =============================================================================
; HOOK: pd_menu_refresh (TEXT+$00cac2, replaces `movea.l $25a(a6),a3; bsr $e126`)
; Forces tooltip redraw on the next cursor loop iteration after menu text updates.
; =============================================================================
pd_menu_refresh:
                movea.l $25a(a6), a3
                bsr.w   get_text_base
                adda.l  #$e126, a0
                jsr     (a0)
                lea     pd_menu_hover(pc), a0
                move.w  #-2, (a0)
                lea     pd_pit_shown(pc), a0
                clr.w   (a0)
                rts

; =============================================================================
; HOOK: pd_menu_tooltip (TEXT+$00daf2, replaces crosshair draw $daf2..$db02)
; Draws hover tooltips in the bottom-right terminal area on Race Control.
; =============================================================================
pd_menu_tooltip:
                ; Original crosshair draw: movea.l $1eb12.l,a1; movea.l $74(a1),a0; moveq #1,d7; bsr $11450
                bsr.w   get_text_base
                movea.l a0, a2
                adda.l  #$1eb12, a0
                movea.l (a0), a1
                movea.l $74(a1), a0
                moveq   #1, d7
                adda.l  #$11450, a2
                jsr     (a2)

                movem.l d0-d7/a0-a5, -(a7)
                bsr.w   get_text_base
                adda.l  #$354a, a0          ; Race Control 9 button hitboxes
                moveq   #9, d7
                bsr.w   pd_hittest          ; d0 = -1 or 0..8

                lea     pd_menu_hover(pc), a1
                cmp.w   (a1), d0
                beq.b   .mt_done
                move.w  d0, (a1)
                ; Pick string pointer
                tst.w   d0
                bmi.b   .mt_idle
                cmp.w   #6, d0              ; Mouse icon shows live sensitivity level
                beq.b   .mt_mouse
                lea     tt_m_tbl(pc), a2
                add.w   d0, d0
                move.w  (a2, d0.w), d0
                lea     (a2, d0.w), a3
                bra.b   .mt_draw
.mt_mouse:      lea     pd_mouse_sens(pc), a2
                move.w  (a2), d0
                subq.w  #1, d0
                cmp.w   #4, d0
                bls.b   .mt_ms_ok
                moveq   #2, d0              ; fallback to 3 NORM if out of range
.mt_ms_ok:      lea     tt_ms_tbl(pc), a2
                add.w   d0, d0
                move.w  (a2, d0.w), d0
                lea     (a2, d0.w), a3
                bra.b   .mt_draw
.mt_idle:       lea     tt_m_idle(pc), a3
.mt_draw:
                ; Target visible menu buffer $1ea92
                bsr.w   get_text_base
                adda.l  #$1ea92, a0
                movea.l (a0), a4
                ; Bottom-right black terminal area: y=144..176, char cols 53..74
                move.w  #$0090, d0          ; y1 = 144 (clear box starts y1-6 = 138)
                move.w  #$00b0, d1          ; y2 = 176
                move.w  #$0035, d2          ; col 53
                move.w  #$004a, d3          ; col 74
                bsr.w   pd_draw_textbox
.mt_done:       movem.l (a7)+, d0-d7/a0-a5
                rts

; =============================================================================
; HOOK: pd_tune_tooltip (TEXT+$00dd70, replaces crosshair draw $dd70..$dd80)
; Draws 1-line hover tooltip in the black bottom margin (y=189..199) on Tune-Up.
; =============================================================================
pd_tune_tooltip:
                bsr.w   get_text_base
                movea.l a0, a2
                adda.l  #$1eb12, a0
                movea.l (a0), a1
                movea.l $74(a1), a0
                moveq   #1, d7
                adda.l  #$11450, a2
                jsr     (a2)

                movem.l d0-d7/a0-a5, -(a7)
                bsr.w   get_text_base
                adda.l  #$35ec, a0          ; Tune-Up 11 button hitboxes
                moveq   #11, d7
                bsr.w   pd_hittest          ; d0 = -1 or 0..10

                lea     pd_tune_hover(pc), a1
                cmp.w   (a1), d0
                beq.b   .tt_done
                move.w  d0, (a1)
                tst.w   d0
                bmi.b   .tt_idle
                lea     tt_t_tbl(pc), a2
                add.w   d0, d0
                move.w  (a2, d0.w), d0
                lea     (a2, d0.w), a3
                bra.b   .tt_draw
.tt_idle:       lea     tt_t_idle(pc), a3
.tt_draw:
                bsr.w   get_text_base
                adda.l  #$1ea92, a0
                movea.l (a0), a4
                ; Empty grey panel directly below OK button (x=4..85, y=38..81)
                ; Box clears x=16..79, y=48..74; text starts at x=24, y=50 (3 lines x 12 cols)
                move.w  #$0036, d0          ; y1 = 54 (clear starts y1-6 = 48)
                move.w  #$004a, d1          ; y2 = 74
                move.w  #$0006, d2          ; col 6
                move.w  #$0014, d3          ; col 20
                bsr.w   pd_draw_textbox
.tt_done:       movem.l (a7)+, d0-d7/a0-a5
                rts

; =============================================================================
; HOOK: pd_pit_hint (TEXT+$00e5f4, replaces `addq.l #1,$58(a6); tst.w $29c(a6)`)
; Shows "PRESS SPACE TO LAUNCH" in the pit MFD once per pit entry.
; NOTE: 17 pit-loop branches jump to $e5f4, so hooking $e5f0 (4 B before $e5f4)
; crashed with Line-F on Falcon! Keeping $e5f0 untouched fixes all machines.
; =============================================================================
pd_pit_hint:
                addq.l  #1, $58(a6)
                move.l  a0, -(a7)
                lea     pd_pit_shown(pc), a0
                move.w  (a0), d0
                beq.b   .ph_draw
                cmp.w   #1, d0
                bne.b   .ph_skip
                cmp.l   #6, $58(a6)         ; re-draw once after intro message settles on 8 MHz STE
                blt.b   .ph_skip
                move.w  #2, (a0)
                bra.b   .ph_do_draw
.ph_draw:       move.w  #1, (a0)
.ph_do_draw:
                ; Write hint to backup screen $1ea9a so pit MFD inset displays it cleanly
                movem.l d0-d7/a1-a5, -(a7)
                move.l  $34c(a6), -(a7)
                move.w  $a8(a6), -(a7)
                clr.w   $a8(a6)
                bsr.w   get_text_base
                movea.l a0, a1
                adda.l  #$e0b4, a1
                adda.l  #$1ea9a, a0
                move.l  (a0), $34c(a6)
                lea     msg_pit_launch(pc), a3
                jsr     (a1)
                move.w  (a7)+, $a8(a6)
                move.l  (a7)+, $34c(a6)
                ; Keep hint visible longer inside pit (120 frames)
                move.l  $58(a6), d0
                add.l   #120, d0
                move.l  d0, $5e(a6)
                movem.l (a7)+, d0-d7/a1-a5
                ; Reset menu/tune hover caches on pit entry
                lea     pd_menu_hover(pc), a0
                move.w  #-2, (a0)
                lea     pd_tune_hover(pc), a0
                move.w  #-2, (a0)
.ph_skip:
                movea.l (a7)+, a0
                tst.w   $29c(a6)            ; restore CCR for following bne.w $e8a6
                rts

; =============================================================================
; HOOK: pd_pause_overlay (TEXT+$0077c2, replaces 24-byte Bconin wait loop)
; Shows full in-game controls overlay on visible screen $348(a6) while paused.
; Resumes on S, s, or Esc ($1b). Resets pd_valid for clean timestep resume.
; =============================================================================
pd_pause_overlay:
                movem.l d0-d7/a0-a5, -(a7)
                bsr.w   pd_stop_dma
.po_redraw:
                lea     pd_mouse_sens(pc), a0
                move.w  (a0), d0
                add.b   #'0', d0
                lea     msg_pause_sens_digit(pc), a0
                move.b  d0, (a0)
                lea     msg_pause_ctl(pc), a3
                movea.l $348(a6), a4        ; currently displayed screen
                ; Centered card in 3D viewport (x=112..207, y=26..136; center x=159.5)
                move.w  #$0020, d0          ; y1 = 32 (clear starts y=26, glyph 28..128)
                move.w  #$0088, d1          ; y2 = 136
                move.w  #$001e, d2          ; col 30 (text x=120)
                move.w  #$0034, d3          ; col 52 (clear ends x=207)
                bsr.w   pd_draw_textbox
.po_wait:
                move.w  #2, -(a7)           ; CON
                move.w  #2, -(a7)           ; Bconin
                trap    #13
                addq.l  #4, a7
                cmp.b   #'s', d0
                beq.b   .po_resume
                cmp.b   #'S', d0
                beq.b   .po_resume
                cmp.b   #$1b, d0            ; Esc
                beq.b   .po_resume
                cmp.b   #'-', d0
                beq.b   .po_ms_dec
                cmp.b   #'[', d0
                beq.b   .po_ms_dec
                cmp.b   #'+', d0
                beq.b   .po_ms_inc
                cmp.b   #'=', d0
                beq.b   .po_ms_inc
                cmp.b   #']', d0
                beq.b   .po_ms_inc
                bra.b   .po_wait
.po_ms_dec:
                lea     pd_mouse_sens(pc), a0
                cmp.w   #1, (a0)
                ble.b   .po_wait
                subq.w  #1, (a0)
                bra.b   .po_redraw
.po_ms_inc:
                lea     pd_mouse_sens(pc), a0
                cmp.w   #5, (a0)
                bge.b   .po_wait
                addq.w  #1, (a0)
                bra.b   .po_redraw
.po_resume:
                lea     pd_valid(pc), a0
                clr.w   (a0)                ; reset fixed-timestep accumulator on resume
                movem.l (a7)+, d0-d7/a0-a5
                rts

; =============================================================================
; STE DMA AUDIO HOOKS: pd_dosound (replaces all 51 Dosound trap #14 sites)
;   in: a0 = ST Dosound table pointer
; Plays Amiga PCM sample from STE.DAT if DMA present & offset mapped.
; Falls through to original Dosound(a0) when no DMA, unmapped, or pass_ym=1.
; =============================================================================
pd_dosound:
                movem.l d0-d3/a0-a3, -(a7)
                lea     pd_has_dma(pc), a1
                tst.w   (a1)
                beq.b   .ds_ym_only

                ; Compute d0.l = a0 - text_base
                movea.l a0, a2
                bsr.w   get_text_base
                move.l  a2, d0
                sub.l   a0, d0
                cmp.l   #$00010000, d0
                bhs.b   .ds_ym_only

                ; Scan mapping table: (st_off.w, sfx_id.w, pass_ym.w), terminated by 0
                lea     ds_map_tbl(pc), a1
.ds_scan:       move.w  (a1)+, d1
                beq.b   .ds_ym_only
                move.w  (a1)+, d2           ; sfx_id
                move.w  (a1)+, d3           ; pass_ym
                cmp.w   d1, d0
                bne.b   .ds_scan

                move.w  d2, d0
                bsr.w   pd_play_dma
                tst.w   d3
                beq.b   .ds_ret             ; DMA replaced YM completely

.ds_ym_only:
                movem.l (a7)+, d0-d3/a0-a3
                move.l  a0, -(a7)
                move.w  #$20, -(a7)         ; Dosound
                trap    #14
                addq.l  #6, a7
                rts
.ds_ret:
                movem.l (a7)+, d0-d3/a0-a3
                rts

; Table: (ST Dosound table offset, STE.DAT sfx_id, pass_through_to_YM)
ds_map_tbl:     dc.w $2e90,  0, 0           ; UI click
                dc.w $2d94,  1, 0           ; Afterburner ignite
                dc.w $2daa,  2, 0           ; Explosion / crash
                dc.w $2dbc,  3, 0           ; Wall bump / impact
                dc.w $2d78,  4, 1           ; Engine start spool (+ YM engine!)
                dc.w $2f8e,  5, 0           ; Countdown beep
                dc.w $2fa0,  6, 0           ; Starter GO tone
                dc.w $2fb2,  7, 0           ; Crowd cheer
                dc.w $2ede,  8, 0           ; Thunder / heavy crash
                dc.w $2ea0,  9, 0           ; Pit / warning chime
                dc.w $2eb0, 10, 0           ; Pit / docking tone
                dc.w $2dca, 12, 0           ; Scrape / metallic hit (Sounds2[9] 14.3 kHz, 7 sites!)
                dc.w $2d88, 13, 0           ; Heavy thump (Sounds2[7] 14.3 kHz)
                dc.w $34d4, 14, 0           ; Synth burst (Sounds3[2] 14.3 kHz)
                dc.w 0

; Trigger one-shot STE DMA playback for sfx_id in d0.w (12,517 Hz signed 8-bit mono)
pd_play_dma:
                movem.l d0-d3/a0-a2, -(a7)
                lea     pd_ste_buf(pc), a0
                move.l  (a0), d1
                beq.b   .pd_done
                movea.l d1, a0
                cmp.w   4(a0), d0           ; d0 < count?
                bhs.b   .pd_done
                lsl.w   #3, d0              ; d0 * 8
                move.l  8(a0, d0.w), d2     ; sample offset
                move.l  12(a0, d0.w), d3    ; sample length
                beq.b   .pd_done
                add.l   d1, d2              ; d2 = start addr (even)
                add.l   d2, d3              ; d3 = end addr (exclusive, even)
                lea     pd_dma_start(pc), a1
                move.l  d2, (a1)
                lea     pd_dma_end(pc), a1
                move.l  d3, (a1)
                pea     .dma_hw_start(pc)
                move.w  #38, -(a7)          ; Supexec
                trap    #14
                addq.l  #6, a7
.pd_done:       movem.l (a7)+, d0-d3/a0-a2
                rts

.dma_hw_start:
                clr.b   $ffff8901.w         ; stop DMA before reprogramming
                lea     pd_dma_start(pc), a0
                move.l  (a0), d0
                move.b  d0, $ffff8907.w     ; start low
                lsr.l   #8, d0
                move.b  d0, $ffff8905.w     ; start mid
                lsr.l   #8, d0
                move.b  d0, $ffff8903.w     ; start high
                lea     pd_dma_end(pc), a0
                move.l  (a0), d0
                move.b  d0, $ffff8913.w     ; end low
                lsr.l   #8, d0
                move.b  d0, $ffff8911.w     ; end mid
                lsr.l   #8, d0
                move.b  d0, $ffff890f.w     ; end high
                move.b  #$81, $ffff8921.w   ; mono, 12,517 Hz
                move.b  #1, $ffff8901.w     ; play once
                rts

; Stop STE DMA playback cleanly (used on pause entry)
pd_stop_dma:
                lea     pd_has_dma(pc), a0
                tst.w   (a0)
                beq.b   .sd_done
                movem.l d0-d2/a0-a2, -(a7)
                pea     .dma_hw_stop(pc)
                move.w  #38, -(a7)          ; Supexec
                trap    #14
                addq.l  #6, a7
                movem.l (a7)+, d0-d2/a0-a2
.sd_done:       rts

.dma_hw_stop:
                clr.b   $ffff8901.w
                rts

; =============================================================================
; BONUS TRACK 6 (ESTORICA — AWK\C6.TRK) HOOKS
; =============================================================================

; HOOK: pd_c6_seek_fix (TEXT+$01b93e, replaces `jsr $1de0a.l`, 6 B)
; Only runs when $8(a6)==6 (C6.TRK). Leaves $1b944 (`lea $14(a7),a7`) and
; branch target $1b948 (`clr.l -(a7)`) 100% untouched!
; Caller's a6 is the C loader frame pointer — do NOT touch a6!
pd_c6_seek_fix:
                clr.l   -$48(a6)            ; seek C6.TRK from byte 0!
                bsr.w   get_text_base
                adda.l  #$1de0a, a0
                jmp     (a0)                ; tail-call sprintf -> returns to $1b944

; HOOK: pd_track_map (TEXT+$00cdbc, replaces `move.w $f4(a6),d5; asl.w #2,d5; movea.l (a0,d5.w),a0`, 8 B)
; Returns native $11450-compatible Track 6 (ESTORICA) mini-map sprite when $f4(a6)==6.
pd_track_map:
                move.w  $f4(a6), d5
                cmp.w   #6, d5
                beq.b   .tm_estorica
                blt.b   .tm_ok
                moveq   #0, d5
.tm_ok:         asl.w   #2, d5
                movea.l (a0, d5.w), a0
                rts
.tm_estorica:
                move.l  a1, -(a7)
                lea     t6_map_desc(pc), a0
                lea     t6_map_data(pc), a1
                move.l  a1, (a0)
                lea     t6_map_mask(pc), a1
                move.l  a1, $14(a0)
                movea.l (a7)+, a1
                rts

; HOOK: pd_track_record (TEXT+$00cdd8, replaces `move.w $f4(a6),d0; bsr.w $a0b8`, 8 B)
; Skips $a0b8 lap-record lookup for Track 6 since H.DAT/$1c06 only hold tracks 0..5.
pd_track_record:
                move.w  $f4(a6), d0
                cmp.w   #6, d0
                bge.b   .tr_skip
                bsr.w   get_text_base
                adda.l  #$a0b8, a0
                jmp     (a0)
.tr_skip:       rts

; HOOK: pd_track_desc (TEXT+$00cde2, replaces `move.w $f4(a6),d5; asl.w #2,d5; tst.w $2de(a6)`, 10 B)
; Prints Estorica description when $f4(a6)==6; otherwise resumes original $cdec flow.
pd_track_desc:
                move.w  $f4(a6), d5
                cmp.w   #6, d5
                beq.b   .td_estorica
                asl.w   #2, d5
                tst.w   $2de(a6)
                bne.b   .td_champ
                bsr.w   get_text_base
                adda.l  #$cdee, a0
                jmp     (a0)
.td_champ:      bsr.w   get_text_base
                adda.l  #$ce00, a0
                jmp     (a0)
.td_estorica:
                lea     msg_track6_desc(pc), a3
                bsr.w   get_text_base
                adda.l  #$e126, a0
                jsr     (a0)
                rts

msg_track6_desc:
                dc.b "TRACK 6 -",$d
                dc.b "ESTORICA",$d,$d
                dc.b "LOCATION - VANDERBILT",$d,$d
                dc.b "ATMOSPHERE - OXYGEN",$d,$d
                dc.b "LENGTH - 1.95 KM",$d,$d
                dc.b "BONUS AMIGA TRACK",$d,$d
                dc.b "LAP RECORD - ",$d
                dc.b "  :  .   ",3
                even

; =============================================================================
; HOOK: pd_track_pal (TEXT+$00708c, replaces `asl.w #2,d0; movea.l (a0,d0.w),a2`, 6 B)
; Uses palette 0 (Terra/Oxygen blue sky) for Track 6 (ESTORICA) so table[6] isn't OOB.
pd_track_pal:
                cmp.w   #6, d0
                blt.b   .tp_ok
                moveq   #0, d0
.tp_ok:         asl.w   #2, d0
                movea.l (a0, d0.w), a2
                rts

; HOOK: pd_mshrink_reserve (TEXT+$00118, replaces `subi.l #$1000, d3`, 6 B)
; Leaves 144 KB ($24000) free to TOS Malloc on machines with >= 512 KB free
; so \AWK\STE.DAT (~89 KB, limit 140 KB) loads cleanly. Plain 512 KB ST keeps $1000.
; =============================================================================
pd_mshrink_reserve:
                cmp.l   #$00080000, d0
                blt.b   .msr_small
                subi.l  #$00024000, d3
                rts
.msr_small:     subi.l  #$00001000, d3
                rts

; =============================================================================
; HOOKS: pd_fade_out (TEXT+$0f8ae) & pd_fade_in (TEXT+$0f924)
; Smooth 12-bit STE brightness-ordered palette fades (1 VBL/step, max 15 VBLs).
; Fixes native linear +1/-1 nibble stepping that flickered on STE bit 3 ($888).
; =============================================================================
ste_to_lin:     dc.b 0,2,4,6,8,10,12,14,1,3,5,7,9,11,13,15
lin_to_ste:     dc.b 0,8,1,9,2,10,3,11,4,12,5,13,6,14,7,15

pd_fade_out:
                lea     pd_raster_on(pc), a0
                tst.w   (a0)
                bne.w   pd_raster_fade_out
                movem.l d0-d7/a0-a4, -(a7)
                bsr.w   get_text_base
                movea.l a0, a4              ; a4 = TEXT base
                lea     $36d4(a4), a2       ; a2 = palette work buffer
                lea     $f87e(a4), a0
                jsr     (a0)                ; copy $ff8240 -> $36d4
                lea     ste_to_lin(pc), a3
                lea     lin_to_ste(pc), a0
.fo_start:
                moveq   #15, d7
                moveq   #0, d6
                movea.l a2, a1
.fo_word:
                move.w  (a1), d0
                moveq   #0, d5              ; new word
                ; Blue nibble (bits 0..3)
                move.w  d0, d1
                and.w   #$f, d1
                move.b  (a3, d1.w), d1
                beq.b   .fo_b_ok
                subq.b  #1, d1
                moveq   #1, d6
.fo_b_ok:       move.b  (a0, d1.w), d5
                ; Green nibble (bits 4..7)
                move.w  d0, d1
                lsr.w   #4, d1
                and.w   #$f, d1
                move.b  (a3, d1.w), d1
                beq.b   .fo_g_ok
                subq.b  #1, d1
                moveq   #1, d6
.fo_g_ok:       moveq   #0, d2
                move.b  (a0, d1.w), d2
                lsl.w   #4, d2
                or.w    d2, d5
                ; Red nibble (bits 8..11)
                move.w  d0, d1
                lsr.w   #8, d1
                and.w   #$f, d1
                move.b  (a3, d1.w), d1
                beq.b   .fo_r_ok
                subq.b  #1, d1
                moveq   #1, d6
.fo_r_ok:       moveq   #0, d2
                move.b  (a0, d1.w), d2
                lsl.w   #8, d2
                or.w    d2, d5
                move.w  d5, (a1)+
                dbra    d7, .fo_word

                ; 1x Vsync + upload palette ($f83a expects a2 = $36d4)
                movem.l d0-d2/a0-a2, -(a7)
                move.w  #37, -(a7)
                trap    #14
                addq.l  #2, a7
                movem.l (a7)+, d0-d2/a0-a2
                movem.l d6/a0/a2-a4, -(a7)
                lea     $f83a(a4), a1
                jsr     (a1)
                movem.l (a7)+, d6/a0/a2-a4
                tst.w   d6
                bne.b   .fo_start
                movem.l (a7)+, d0-d7/a0-a4
                rts

pd_fade_in:
                movem.l d0-d7/a0-a5, -(a7)   ; a1 = target palette (set by $0f924 or caller of $0f928)
                movea.l a1, a5              ; a5 = target palette (16 words)
                bsr.w   get_text_base
                movea.l a0, a4              ; a4 = TEXT base
                lea     $36d4(a4), a2       ; a2 = palette work buffer
                lea     $f87e(a4), a0
                jsr     (a0)                ; copy $ff8240 -> $36d4
                lea     ste_to_lin(pc), a3
                lea     lin_to_ste(pc), a0
.fi_start:
                moveq   #15, d7
                moveq   #0, d6
                movea.l a2, a1              ; cur ptr
                move.l  a5, -(a7)
.fi_word:
                move.w  (a1), d0            ; cur word
                move.w  (a5)+, d3           ; target word
                moveq   #0, d5              ; new word
                ; Blue
                move.w  d0, d1
                and.w   #$f, d1
                move.b  (a3, d1.w), d1
                move.w  d3, d4
                and.w   #$f, d4
                move.b  (a3, d4.w), d4
                cmp.b   d4, d1
                beq.b   .fi_b_ok
                bhi.b   .fi_b_dn
                addq.b  #1, d1
                bra.b   .fi_b_set
.fi_b_dn:       subq.b  #1, d1
.fi_b_set:      moveq   #1, d6
.fi_b_ok:       move.b  (a0, d1.w), d5
                ; Green
                move.w  d0, d1
                lsr.w   #4, d1
                and.w   #$f, d1
                move.b  (a3, d1.w), d1
                move.w  d3, d4
                lsr.w   #4, d4
                and.w   #$f, d4
                move.b  (a3, d4.w), d4
                cmp.b   d4, d1
                beq.b   .fi_g_ok
                bhi.b   .fi_g_dn
                addq.b  #1, d1
                bra.b   .fi_g_set
.fi_g_dn:       subq.b  #1, d1
.fi_g_set:      moveq   #1, d6
.fi_g_ok:       moveq   #0, d2
                move.b  (a0, d1.w), d2
                lsl.w   #4, d2
                or.w    d2, d5
                ; Red
                move.w  d0, d1
                lsr.w   #8, d1
                and.w   #$f, d1
                move.b  (a3, d1.w), d1
                move.w  d3, d4
                lsr.w   #8, d4
                and.w   #$f, d4
                move.b  (a3, d4.w), d4
                cmp.b   d4, d1
                beq.b   .fi_r_ok
                bhi.b   .fi_r_dn
                addq.b  #1, d1
                bra.b   .fi_r_set
.fi_r_dn:       subq.b  #1, d1
.fi_r_set:      moveq   #1, d6
.fi_r_ok:       moveq   #0, d2
                move.b  (a0, d1.w), d2
                lsl.w   #8, d2
                or.w    d2, d5
                move.w  d5, (a1)+
                dbra    d7, .fi_word
                movea.l (a7)+, a5

                ; 1x Vsync + upload palette ($f83a expects a2 = $36d4)
                movem.l d0-d2/a0-a2, -(a7)
                move.w  #37, -(a7)
                trap    #14
                addq.l  #2, a7
                movem.l (a7)+, d0-d2/a0-a2
                movem.l d6/a0/a2-a5, -(a7)
                lea     $f83a(a4), a1
                jsr     (a1)
                movem.l (a7)+, d6/a0/a2-a5
                tst.w   d6
                bne.w   .fi_start
                movem.l (a7)+, d0-d7/a0-a5
                rts

                include "track6_map.s"
                include "p1_raster_pals.s"

; =============================================================================
; TITLE SCREEN 3-BAND TIMER-B RASTER SPLIT (STE / Mega STE / Falcon 030)
; Displays near-lossless 32-color-class LoadScrn32 (AWK\PS.PCC) with splits at
; scanlines y=40 (below logo) and y=140 (above foreground blue racer).
; Zero overhead outside the title screen — completely uninstalled on fade-out.
; =============================================================================

; HOOK: pd_p1_name_hook (TEXT+$1abea, replaces `pea $0001e54a.l`, 6 B)
pd_p1_name_hook:
                move.l  (a7)+, a1           ; pop return address (safe: caller just pushes arg)
                lea     pd_use_p1_raster(pc), a0
                tst.w   (a0)
                beq.b   .p1_orig
                lea     str_ps_name(pc), a0
                move.l  a0, -(a7)
                jmp     (a1)
.p1_orig:       bsr.w   get_text_base
                adda.l  #$1e54a, a0
                move.l  a0, -(a7)
                jmp     (a1)

; HOOK: pd_title_fade_in (TEXT+$1ac1a, replaces `jsr $0000f924.l`, 6 B)
pd_title_fade_in:
                lea     pd_use_p1_raster(pc), a0
                tst.w   (a0)
                bne.b   .tfi_raster
                bsr.w   get_text_base
                adda.l  #$f924, a0
                jmp     (a0)
.tfi_raster:
                movem.l d0-d7/a0-a5, -(a7)
                ; Zero all 3 work palettes (48 words = 24 longs)
                lea     p1_work_b0(pc), a0
                moveq   #23, d0
.tfi_clr:       clr.l   (a0)+
                dbra    d0, .tfi_clr

                ; Install VBL + Timer-B raster handler via Supexec
                pea     pd_raster_install(pc)
                move.w  #38, -(a7)
                trap    #14
                addq.l  #6, a7

                ; Smooth 15-VBL simultaneous 3-band STE fade-in from black
                lea     ste_to_lin(pc), a3
                lea     lin_to_ste(pc), a4
.tfi_step:
                moveq   #0, d6              ; changed flag
                lea     p1_work_b0(pc), a1
                lea     p1_pal_b0(pc), a2
                moveq   #47, d7             ; 3 * 16 = 48 words
.tfi_w:         move.w  (a1), d0            ; current word
                move.w  (a2)+, d3           ; target word
                moveq   #0, d5
                ; Blue
                move.w  d0, d1
                and.w   #$f, d1
                move.b  (a3, d1.w), d1
                move.w  d3, d4
                and.w   #$f, d4
                move.b  (a3, d4.w), d4
                cmp.b   d4, d1
                beq.b   .tf_b
                bhi.b   .tf_bd
                addq.b  #1, d1
                bra.b   .tf_bs
.tf_bd:         subq.b  #1, d1
.tf_bs:         moveq   #1, d6
.tf_b:          move.b  (a4, d1.w), d5
                ; Green
                move.w  d0, d1
                lsr.w   #4, d1
                and.w   #$f, d1
                move.b  (a3, d1.w), d1
                move.w  d3, d4
                lsr.w   #4, d4
                and.w   #$f, d4
                move.b  (a3, d4.w), d4
                cmp.b   d4, d1
                beq.b   .tf_g
                bhi.b   .tf_gd
                addq.b  #1, d1
                bra.b   .tf_gs
.tf_gd:         subq.b  #1, d1
.tf_gs:         moveq   #1, d6
.tf_g:          moveq   #0, d2
                move.b  (a4, d1.w), d2
                lsl.w   #4, d2
                or.w    d2, d5
                ; Red
                move.w  d0, d1
                lsr.w   #8, d1
                and.w   #$f, d1
                move.b  (a3, d1.w), d1
                move.w  d3, d4
                lsr.w   #8, d4
                and.w   #$f, d4
                move.b  (a3, d4.w), d4
                cmp.b   d4, d1
                beq.b   .tf_r
                bhi.b   .tf_rd
                addq.b  #1, d1
                bra.b   .tf_rs
.tf_rd:         subq.b  #1, d1
.tf_rs:         moveq   #1, d6
.tf_r:          moveq   #0, d2
                move.b  (a4, d1.w), d2
                lsl.w   #8, d2
                or.w    d2, d5
                move.w  d5, (a1)+
                dbra    d7, .tfi_w

                ; Wait 1 VBL so updated 3-band palette shows cleanly
                move.w  #37, -(a7)
                trap    #14
                addq.l  #2, a7
                tst.w   d6
                bne.w   .tfi_step

                movem.l (a7)+, d0-d7/a0-a5
                rts

; Smooth 3-band fade-out and clean Timer-B / VBL teardown
pd_raster_fade_out:
                movem.l d0-d7/a0-a5, -(a7)
                lea     ste_to_lin(pc), a3
                lea     lin_to_ste(pc), a4
.tfo_step:
                moveq   #0, d6
                lea     p1_work_b0(pc), a1
                moveq   #47, d7
.tfo_w:         move.w  (a1), d0
                moveq   #0, d5
                ; Blue
                move.w  d0, d1
                and.w   #$f, d1
                move.b  (a3, d1.w), d1
                beq.b   .to_b
                subq.b  #1, d1
                moveq   #1, d6
.to_b:          move.b  (a4, d1.w), d5
                ; Green
                move.w  d0, d1
                lsr.w   #4, d1
                and.w   #$f, d1
                move.b  (a3, d1.w), d1
                beq.b   .to_g
                subq.b  #1, d1
                moveq   #1, d6
.to_g:          moveq   #0, d2
                move.b  (a4, d1.w), d2
                lsl.w   #4, d2
                or.w    d2, d5
                ; Red
                move.w  d0, d1
                lsr.w   #8, d1
                and.w   #$f, d1
                move.b  (a3, d1.w), d1
                beq.b   .to_r
                subq.b  #1, d1
                moveq   #1, d6
.to_r:          moveq   #0, d2
                move.b  (a4, d1.w), d2
                lsl.w   #8, d2
                or.w    d2, d5
                move.w  d5, (a1)+
                dbra    d7, .tfo_w

                move.w  #37, -(a7)
                trap    #14
                addq.l  #2, a7
                tst.w   d6
                bne.w   .tfo_step

                pea     pd_raster_remove(pc)
                move.w  #38, -(a7)
                trap    #14
                addq.l  #6, a7
                movem.l (a7)+, d0-d7/a0-a5
                rts

; Supervisor: save MFP/VBL/Timer-B state and enable 3-band raster
pd_raster_install:
                move.w  sr, -(a7)
                ori.w   #$0700, sr
                lea     pd_old_vbl(pc), a0
                move.l  $70.w, (a0)
                lea     pd_old_tb(pc), a0
                move.l  $120.w, (a0)
                lea     pd_old_iera(pc), a0
                move.b  $fffffa07.w, (a0)
                lea     pd_old_imra(pc), a0
                move.b  $fffffa13.w, (a0)
                lea     pd_old_tbcr(pc), a0
                move.b  $fffffa1b.w, (a0)
                lea     pd_old_tbdr(pc), a0
                move.b  $fffffa21.w, (a0)

                clr.b   $fffffa1b.w
                lea     pd_raster_vbl(pc), a0
                move.l  a0, $70.w
                lea     pd_raster_on(pc), a0
                move.w  #1, (a0)
                bset    #0, $fffffa07.w     ; enable Timer-B in IERA
                bset    #0, $fffffa13.w     ; unmask Timer-B in IMRA
                move.w  (a7)+, sr
                rts

; Supervisor: cleanly restore original MFP/VBL/Timer-B state
pd_raster_remove:
                move.w  sr, -(a7)
                ori.w   #$0700, sr
                lea     pd_raster_on(pc), a0
                clr.w   (a0)
                clr.b   $fffffa1b.w
                lea     pd_old_tb(pc), a0
                move.l  (a0), $120.w
                lea     pd_old_vbl(pc), a0
                move.l  (a0), $70.w
                lea     pd_old_iera(pc), a0
                move.b  (a0), $fffffa07.w
                lea     pd_old_imra(pc), a0
                move.b  (a0), $fffffa13.w
                lea     pd_old_tbcr(pc), a0
                move.b  (a0), $fffffa1b.w
                lea     pd_old_tbdr(pc), a0
                move.b  (a0), $fffffa21.w
                bclr    #0, $fffffa0f.w
                move.w  (a7)+, sr
                rts

; VBL wrapper: load Band 0, arm Timer-B for scanline 40, chain to old VBL
pd_raster_vbl:
                movem.l a0-a1, -(a7)
                clr.b   $fffffa1b.w
                lea     p1_work_b0(pc), a0
                lea     $ffff8240.w, a1
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                lea     pd_tb_band1(pc), a0
                move.l  a0, $120.w
                move.b  #40, $fffffa21.w    ; fire after scanline 40
                move.b  #8, $fffffa1b.w     ; event count mode
                movem.l (a7)+, a0-a1
                move.l  pd_old_vbl(pc), -(a7)
                rts                         ; tail-jump preserving rte frame & regs!

; Timer-B HBL @ y=40: load Band 1, re-arm for scanline 140 (+100 lines)
pd_tb_band1:
                movem.l a0-a1, -(a7)
                clr.b   $fffffa1b.w
                lea     p1_work_b1(pc), a0
                lea     $ffff8240.w, a1
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                lea     pd_tb_band2(pc), a0
                move.l  a0, $120.w
                move.b  #100, $fffffa21.w   ; fire at y=140
                move.b  #8, $fffffa1b.w
                bclr    #0, $fffffa0f.w     ; EOI Timer-B (32-bit safe)
                movem.l (a7)+, a0-a1
                rte

; Timer-B HBL @ y=140: load Band 2, stop Timer-B until next VBL
pd_tb_band2:
                movem.l a0-a1, -(a7)
                clr.b   $fffffa1b.w
                lea     p1_work_b2(pc), a0
                lea     $ffff8240.w, a1
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                move.l  (a0)+, (a1)+
                bclr    #0, $fffffa0f.w     ; EOI Timer-B (32-bit safe)
                movem.l (a7)+, a0-a1
                rte

; =============================================================================
; MOUSE SENSITIVITY HOOKS
; =============================================================================

; HOOK: pd_mouse_scale (TEXT+$08794, replaces `move.w d2,$3b6(a6); move.w d3,$3b8(a6); neg.w d2`, 10 B)
; Stores unscaled $3b6/$3b8 for wall-reset decay, then scales d2/d3 in Mouse mode ($3a8==0).
pd_mouse_scale:
                move.w  d2, $3b6(a6)
                move.w  d3, $3b8(a6)
                tst.w   $3a8(a6)            ; Joystick mode? Leave unscaled.
                bne.b   .ms_done
                movem.l d0/a0, -(a7)
                lea     pd_mouse_sens(pc), a0
                move.w  (a0), d0
                subq.w  #1, d0
                cmp.w   #4, d0
                bls.b   .ms_idx_ok
                moveq   #2, d0              ; fallback to 3 (1.00x)
.ms_idx_ok:     lea     ms_mult_tbl(pc), a0
                add.w   d0, d0
                move.w  (a0, d0.w), d0      ; d0 = 2, 4, 8, 12, or 16 (/8 scale)
                ; Scale X (d2), clamp -160..+160
                muls.w  d0, d2
                asr.l   #3, d2
                cmp.w   #160, d2
                ble.b   .mx_hi
                move.w  #160, d2
.mx_hi:         cmp.w   #-160, d2
                bge.b   .mx_ok
                move.w  #-160, d2
.mx_ok:         ; Scale Y (d3), clamp -120..+120
                muls.w  d0, d3
                asr.l   #3, d3
                cmp.w   #120, d3
                ble.b   .my_hi
                move.w  #120, d3
.my_hi:         cmp.w   #-120, d3
                bge.b   .my_ok
                move.w  #-120, d3
.my_ok:         movem.l (a7)+, d0/a0
.ms_done:       neg.w   d2
                rts

; HOOK: pd_mouse_btn (TEXT+$0cc26 -> $cbe8) & pd_mouse_btn2 (TEXT+$0ccba -> $cc84)
; Clicking Mouse while in Joystick mode selects Mouse via $dc7c; clicking while
; already in Mouse mode cycles sensitivity 1 -> 2 -> 3 -> 4 -> 5 -> 1 and refreshes
; the hover tooltip. Startup init ($0c9a0) calls $dc7c directly, leaving default=3.
pd_mouse_btn:
                bsr.w   pd_mouse_toggle
                bsr.w   get_text_base
                lea     $cbe8(a0), a1
                jmp     (a1)

pd_mouse_btn2:
                bsr.w   pd_mouse_toggle
                bsr.w   get_text_base
                lea     $cc84(a0), a1
                jmp     (a1)

pd_mouse_toggle:
                movem.l d0/a0-a1, -(a7)
                tst.w   $3a8(a6)
                bne.b   .mb_select
                lea     pd_mouse_sens(pc), a0
                move.w  (a0), d0
                addq.w  #1, d0
                cmp.w   #5, d0
                ble.b   .mb_store
                moveq   #1, d0
.mb_store:      move.w  d0, (a0)
                bra.b   .mb_refresh
.mb_select:     bsr.w   get_text_base
                adda.l  #$dc7c, a0
                jsr     (a0)
.mb_refresh:    lea     pd_menu_hover(pc), a0
                move.w  #-2, (a0)           ; force tooltip redraw with updated level
                movem.l (a7)+, d0/a0-a1
                rts

pd_payload_end:
