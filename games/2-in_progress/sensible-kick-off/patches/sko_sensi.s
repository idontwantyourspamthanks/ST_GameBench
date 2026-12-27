; ---------------------------------------------------------------------------
; sko_sensi.s — Cursed Asymmetric Pitch Rules, Sensible Soccer Team B
; Controls, Sticky-Ball Physics, Banana-Curl Aftertouch, & Sensi-Style AI
; Included at the end of patches/sko_ste.s (assembled at $080000..$08FFFF).
; ---------------------------------------------------------------------------

; --- Canonical Cursed Pitch Constants (world coordinates) ---
SKO_K_X0        equ     0               ; KO2 South playable X min
SKO_K_X1        equ     912             ; KO2 South playable X max ($0390)
SKO_K_Y1        equ     1392            ; KO2 South goal line ($0570)
SKO_HALF_Y      equ     696             ; Halfway line / cursed step-in Y ($02b8)
SKO_HALF_MAP_Y  equ     760             ; Halfway line map Y (696 + 64)

SKO_S_X0        equ     192             ; Sensi North playable X min ($00c0)
SKO_S_X1        equ     720             ; Sensi North playable X max ($02d0)
SKO_S_Y0        equ     368             ; Sensi North goal line ($0170)
SKO_S_GOAL_X0   equ     424             ; Sensi North 64px goal left post ($01a8)
SKO_S_GOAL_X1   equ     488             ; Sensi North 64px goal right post ($01e8)
SKO_S_GOAL_TOP  equ     340             ; Sensi North 3D net back stop ($0154)
SKO_S_GOAL_BAR  equ     22              ; Sensi North crossbar height ($16)
SKO_S_PEN_X0    equ     312             ; Sensi North penalty box L ($0138)
SKO_S_PEN_X1    equ     600             ; Sensi North penalty box R ($0258)
SKO_S_PEN_Y1    equ     456             ; Sensi North penalty box bottom ($01c8)
SKO_S_SPOT_Y    equ     424             ; Sensi North penalty spot ($01a8)
SKO_CX          equ     456             ; Centre X ($01c8)

; Sensible Soccer Sprite Base & Slot Offsets inside SKOSPR.SPR ($18A000)
SKO_SPR_BASE    equ     $18a000
SKO_SPR_RUN     equ     0               ; 8 dirs x 3 frames = 24 slots (0..23)
SKO_SPR_SLIDE   equ     24              ; 8 dirs = 8 slots (24..31)
SKO_SPR_HEADER  equ     32              ; 8 dirs = 8 slots (32..39)
SKO_SPR_THROW   equ     40              ; 8 dirs = 8 slots (40..47)
SKO_SPR_CELEB   equ     48              ; 2 frames (48..49)
SKO_SPR_GKRUN   equ     50              ; 8 dirs x 3 frames = 24 slots (50..73)
SKO_SPR_GKDIVE  equ     74              ; 8 frames (74..81: 0..3 R, 4..7 L)
SKO_SPR_GOAL    equ     82              ; 4 x 16px crossbar overlay tiles (82..85)

; Dedicated Goal Crossbar Save-Under Buffers (in free $1AB000..$1ABBFF arena)
SKO_GSAV_A      equ     $1ab000         ; 4 x 256B = 1024B
SKO_GSAV_B      equ     $1ab400
SKO_GSAV_C      equ     $1ab800

; Sensible Soccer Hybrid DMA Sample IDs inside SKOSND.BIN ($090000)
SKO_SFX_GOAL    equ     17
SKO_SFX_MISS    equ     18
SKO_SFX_SAVE    equ     19
SKO_SFX_WOOD    equ     20
SKO_SFX_WHIS_S  equ     21
SKO_SFX_WHIS_L  equ     22
SKO_SFX_KICK    equ     23
SKO_SFX_BOUNCE  equ     24

; Sensi Skin Color (hardware index 8, $FF8250, STE 12-bit for #E95)
SKO_SKIN_STE    equ     $07ca

; --- Sensi Runtime State ---
SKO_SPIN_X:       dc.l  0               ; perpendicular X curve spin (companion to KO2 -$16bc Y spin!)
SKO_SENSI_CARR:   dc.l  0               ; active Team B Sensi sticky-ball carrier (0 = none)
SKO_STEAL_CD:     dc.w  0               ; VBL cooldown after steal/kick to prevent ping-pong
SKO_FIRE_HOLD:    dc.w  0               ; Team B human fire hold frames (0=released, 1..28)
SKO_FIRE_DIR:     dc.w  0               ; Team B stick direction when fire pressed
SKO_AT_TIMER:     dc.w  0               ; Sensi banana-curl aftertouch VBL timer (0..18)
SKO_AT_DIR:       dc.w  0               ; shot compass dir (0..7) for aftertouch perp math
SKO_AT_UX:        dc.l  0               ; shot unit X (16.16)
SKO_AT_UY:        dc.l  0               ; shot unit Y (16.16)
SKO_SLIDE_PTR:    dc.l  0               ; Team B player currently slide-tackling/diving (0=none)
SKO_SLIDE_TMR:    dc.w  0               ; remaining slide/header frames
SKO_SLIDE_DIR:    dc.w  0               ; slide/header compass dir
SKO_SLIDE_KIND:   dc.w  0               ; 0=slide, 1=diving header, 2=GK dive R, 3=GK dive L
SKO_SLIDE_CD:     dc.w  0               ; cooldown between AI slide tackles
SKO_AI_KICK_CD:   dc.w  0               ; cooldown after Sensi kick/pass
SKO_ANIM_TICK:    dc.w  0               ; global 50 Hz frame counter for run stride
SKO_LAST_FIRE:    dc.w  0               ; edge detector for human Team B fire button
SKO_GOAL_SAVED:   dc.b  0,0,0,0         ; per-DB flag: North goal crossbar saved count
SKO_GOAL_PTRS:    ds.l  3*4             ; per-DB saved dst ptrs (4 tiles x 3 rings)
SKO_GOAL_HS:      ds.b  3*4             ; per-DB saved clipped h
SKO_GOAL_SKIP:    ds.b  3*4             ; per-DB saved y_skip bytes
                  even
SKO_SFX_SCRIPT:   dc.w  0,0             ; tiny 2-word DMA script [sample_id+1, 0]

; Cursed T-Shaped Vector Radar Table (replaces KO2 -$4d78(a4)!)
; Format: Horizontal (x1, y, x2)..., -1, Vertical (x, y1, y2)..., -1
sko_rad_tbl:
        ; Horizontal lines
        dc.w    192, 368, 720           ; Sensi North goal line
        dc.w    312, 456, 600           ; Sensi North penalty box bottom
        dc.w    0,   696, 912           ; Full halfway line + cursed step-in ledges!
        dc.w    192, 1176, 720          ; KO2 South penalty box top
        dc.w    336, 1320, 576          ; KO2 South 6-yard box top
        dc.w    0,   1392, 912          ; KO2 South goal line
        dc.w    -1
        ; Vertical lines
        dc.w    192, 368, 696           ; Sensi North left touchline
        dc.w    720, 368, 696           ; Sensi North right touchline
        dc.w    312, 368, 456           ; Sensi North box L
        dc.w    600, 368, 456           ; Sensi North box R
        dc.w    0,   696, 1392          ; KO2 South left touchline
        dc.w    912, 696, 1392          ; KO2 South right touchline
        dc.w    192, 1176, 1392         ; KO2 South box L
        dc.w    720, 1176, 1392         ; KO2 South box R
        dc.w    336, 1320, 1392         ; KO2 South 6-yd L
        dc.w    576, 1320, 1392         ; KO2 South 6-yd R
        dc.w    -1

; 8-direction unit vectors (dx, dy) scaled by 1000 (0=N, 1=NE, 2=E, 3=SE, 4=S, 5=SW, 6=W, 7=NW)
sko_dir_vec:
        dc.w       0,-1000
        dc.w     707, -707
        dc.w    1000,    0
        dc.w     707,  707
        dc.w       0, 1000
        dc.w    -707,  707
        dc.w   -1000,    0
        dc.w    -707, -707

; Sensi sliding 4-4-2 base anchors in KO2 coords (slots 1..10: RB,RCB,LCB,LB,RM,RCM,LCM,LM,RS,LS)
; Designed around North=368..696 / South=696..1392; flipped dynamically when Team B attacks South vs North!
sko_form_anchors:
        dc.w    630, 520                ; 1 RB
        dc.w    520, 505                ; 2 RCB
        dc.w    392, 505                ; 3 LCB
        dc.w    280, 520                ; 4 LB
        dc.w    660, 650                ; 5 RM
        dc.w    525, 635                ; 6 RCM
        dc.w    385, 635                ; 7 LCM
        dc.w    250, 650                ; 8 LM
        dc.w    530, 810                ; 9 RS
        dc.w    382, 810                ; 10 LS

; ---------------------------------------------------------------------------
; sko_install_extra_hooks: Patch KO2 cursed-pitch geometry & Team B loop
; Called at end of ste_install_hooks (Supervisor mode, caches flushed after).
; ---------------------------------------------------------------------------
sko_install_extra_hooks:
        ; Reset Sensi state
        clr.l   SKO_SPIN_X
        clr.l   SKO_SENSI_CARR
        clr.w   SKO_STEAL_CD
        clr.w   SKO_FIRE_HOLD
        clr.w   SKO_AT_TIMER
        clr.l   SKO_SLIDE_PTR
        clr.w   SKO_SLIDE_TMR
        clr.w   SKO_SLIDE_CD
        clr.w   SKO_AI_KICK_CD
        clr.w   SKO_LAST_FIRE
        clr.l   SKO_GOAL_SAVED

        ; Apply jmp/nop hook table
        lea     sko_patch_tbl(pc),a0
.sp_lp: move.l  (a0)+,d0
        beq.s   .sp_done
        movea.l d0,a1
        move.w  (a0)+,d1                ; byte count to patch (6, 8, 10, ...)
        movea.l (a0)+,a2                ; target routine
        move.w  #$4ef9,(a1)+
        move.l  a2,(a1)+
        subq.w  #6,d1
        bls.s   .sp_lp
        lsr.w   #1,d1
        subq.w  #1,d1
.sp_nop:move.w  #$4e71,(a1)+
        dbra    d1,.sp_nop
        bra.s   .sp_lp
.sp_done:
        ; Inline immediate word edits for North goal Y = 368 ($0170) & Sensi GK posts ($01a8..$01e8)
        move.w  #SKO_S_GOAL_X0,$01eb6a+2.l
        move.w  #SKO_S_GOAL_X1,$01eb70+2.l
        move.w  #SKO_S_GOAL_X0-8,$01ebd0+2.l
        move.w  #SKO_S_GOAL_X1+8,$01ebd6+2.l
        move.w  #SKO_S_GOAL_X0+12,$01eb88+2.l
        move.w  #SKO_S_GOAL_X0+12,$01eb8e+2.l
        move.w  #SKO_S_GOAL_X1-12,$01eb92+2.l
        move.w  #SKO_S_GOAL_X1-12,$01eb98+2.l
        move.w  #SKO_S_PEN_X0,$01eb7c+2.l
        move.w  #SKO_S_PEN_X1,$01eb82+2.l
        move.w  #SKO_S_PEN_Y1,$01ecb6+2.l
        move.w  #SKO_S_PEN_X0,$01ecc8+2.l
        move.w  #SKO_S_PEN_X1,$01ecd2+2.l
        ; Camera focus North Y = 432 ($01b0_0000) instead of $50_0000
        move.l  #$01b00000,$01ce64+2.l
        move.l  #$01b00000,$01dcc2+2.l
        ; Penalty spot North Y = 424 ($01a8) instead of $0088
        move.w  #SKO_S_SPOT_Y,$01dd7a+2.l
        ; Corner ball placement North Y = 376 ($0178) instead of $0008
        move.w  #SKO_S_Y0+8,$01d660+2.l
        ; Throw-in North Y min = 384 ($0180) instead of $0010
        move.w  #SKO_S_Y0+16,$01d1e6+2.l
        move.w  #SKO_S_Y0+16,$01d252+2.l
        ; Human player clamp min Y = 340 ($0154), min X = -40 handled by sko_human_clamp
        rts

sko_patch_tbl:
        dc.l    $016312
        dc.w    6
        dc.l    sko_ball_spin_hook
        dc.l    $0163b8
        dc.w    6
        dc.l    sko_ball_x_bounds
        dc.l    $0163ea
        dc.w    10
        dc.l    sko_ball_y_bounds
        dc.l    $01cf72
        dc.w    22
        dc.l    sko_corner_vs_gk
        dc.l    $01d65a
        dc.w    6
        dc.l    sko_corner_ball_y
        dc.l    $01d644
        dc.w    6
        dc.l    sko_corner_ball_x
        dc.l    $01dee6
        dc.w    32
        dc.l    sko_pen_box_check
        dc.l    $01df2e
        dc.w    18
        dc.l    sko_fk_dist_north
        dc.l    $01e0c8
        dc.w    8
        dc.l    sko_fk_wall_north
        dc.l    $0175fe
        dc.w    10
        dc.l    sko_ai_target_north
        dc.l    $017ebe
        dc.w    10
        dc.l    sko_ai_shoot_north
        dc.l    $01eb58
        dc.w    14
        dc.l    sko_gk_north_y1
        dc.l    $01eba6
        dc.w    12
        dc.l    sko_gk_north_y2
        dc.l    $01ebc4
        dc.w    12
        dc.l    sko_gk_save_north
        dc.l    $01ecc0
        dc.w    8
        dc.l    sko_gk_box_north_y
        dc.l    $01edc2
        dc.w    12
        dc.l    sko_gk_gkick_run
        dc.l    $01edee
        dc.w    12
        dc.l    sko_gk_gkick_ball
        dc.l    $01f74c
        dc.w    6
        dc.l    sko_walkout_pos
        dc.l    $01f776
        dc.w    6
        dc.l    sko_halftime_flip
        dc.l    $01f8ba
        dc.w    10
        dc.l    sko_tactic_postload
        dc.l    $01f8e8
        dc.w    8
        dc.l    sko_team_b_loop
        dc.l    $01bfa2
        dc.w    46
        dc.l    sko_human_clamp
        dc.l    0

; ---------------------------------------------------------------------------
; Play a Sensible Soccer DMA SFX slot (d0.w = 17..25) without clobbering regs
; ---------------------------------------------------------------------------
sko_play_sensi_sfx:
        movem.l d0/a2,-(sp)
        tst.l   STE_SND_BASE
        beq.s   .sps_ret
        lea     SKO_SFX_SCRIPT(pc),a2
        addq.w  #1,d0
        move.w  d0,(a2)
        clr.w   2(a2)
        clr.b   STE_SND_PEND
        clr.l   STE_SCRIPT_PTR
        move.l  a2,STE_SCRIPT_ST
        clr.w   STE_REPEAT_CNT
        move.w  #1,-$142a(a4)
        clr.b   STE_SND_STOP
        move.l  a2,STE_SCRIPT_PTR
        move.b  #1,STE_SND_PEND
.sps_ret:
        movem.l (sp)+,d0/a2
        rts

; ---------------------------------------------------------------------------
; Cursed Ball Physics Hooks ($016312, $0163b8, $0163ea)
; ---------------------------------------------------------------------------
sko_ball_spin_hook:
        ; Apply our extra X-axis Sensi banana-curl spin before KO2's Y-axis spin
        tst.l   SKO_SPIN_X
        beq.s   .bsh_y
        move.l  SKO_SPIN_X(pc),d0
        add.l   d0,-$16c8(a4)
        asr.l   #4,d0
        sub.l   d0,SKO_SPIN_X
        subq.l  #1,SKO_SPIN_X
.bsh_y:
        ; Displaced instruction from $016312
        tst.l   -$16bc(a4)
        beq.s   .bsh_no_y
        jmp     $016318.l
.bsh_no_y:
        jmp     $01632a.l

sko_ball_x_bounds:
        ; Check cursed touchlines: wide [0..912) on South half (Y>=696), narrow [192..720) on North half!
        movem.l d2-d3,-(sp)
        move.w  -$16d4(a4),d2           ; ball_x
        move.w  -$16d0(a4),d3           ; ball_y
        cmpi.w  #SKO_HALF_Y,d3
        bge.s   .bx_south
        ; North (Sensible) narrow touchlines: [192..720)
        cmpi.w  #SKO_S_X0,d2
        blt.s   .bx_out_n
        cmpi.w  #SKO_S_X1,d2
        bge.s   .bx_out_n
        bra.s   .bx_in
.bx_out_n:
        ; Don't flag touchline throw-in if already past North goal line (let Y bounds judge goal/corner!)
        cmpi.w  #SKO_S_Y0,d3
        blt.s   .bx_in
        tst.w   -$16ac(a4)
        bne.s   .bx_done
        move.w  #1,-$16ac(a4)
        cmpi.w  #SKO_CX,d2
        bge.s   .bx_nr
        move.w  #SKO_S_X0,-$16b0(a4)
        bra.s   .bx_ny
.bx_nr: move.w  #SKO_S_X1,-$16b0(a4)
.bx_ny: move.w  d3,-$16ae(a4)
        bra.s   .bx_done
.bx_south:
        cmpi.w  #SKO_K_X1,d2
        bcc.s   .bx_out_s
.bx_in:
        cmpi.w  #1,-$16ac(a4)
        bne.s   .bx_done
        clr.w   -$16ac(a4)
        bra.s   .bx_done
.bx_out_s:
        tst.w   -$16ac(a4)
        bne.s   .bx_done
        move.w  #1,-$16ac(a4)
        move.w  d2,-$16b0(a4)
        move.w  d3,-$16ae(a4)
.bx_done:
        movem.l (sp)+,d2-d3
        jmp     $0163e6.l

sko_ball_y_bounds:
        ; Displaced $0163ea..$0163f3: d0=vx, d1=vy, d2=vz
        move.w  -$16d0(a4),d3
        cmpi.w  #SKO_K_Y1,d3
        bge.w   .by_south_out
        cmpi.w  #SKO_S_Y0,d3
        bge.w   .by_in_play

        ; === NORTH (SENSIBLE SOCCER) GOAL LINE CROSSED (ball_y < 368)! ===
        ; Stop well behind net / adboards (Y <= 336)
        cmpi.w  #SKO_S_GOAL_TOP-4,d3
        bgt.s   .by_n_chk
        clr.l   d0
        clr.l   d1
        jmp     $0166d2.l
.by_n_chk:
        cmpi.w  #3,-$16ac(a4)           ; already scored?
        beq.w   .by_n_net
        cmpi.w  #4,-$16ac(a4)
        beq.w   .by_n_net
        cmpi.w  #2,-$16ac(a4)           ; already behind goal line?
        beq.w   .by_n_behind

        move.w  -$16d4(a4),d4           ; ball_x
        move.w  -$16cc(a4),d5           ; ball_z
        ; Narrow 64px goal mouth: posts at [420..426] and [486..492], crossbar at Z=22
        cmpi.w  #(SKO_S_GOAL_X0-4),d4
        blt.w   .by_n_miss
        cmpi.w  #(SKO_S_GOAL_X1+4),d4
        bgt.w   .by_n_miss
        cmpi.w  #(SKO_S_GOAL_BAR+6),d5
        bgt.w   .by_n_miss
        ; Inside posts X = 426..486 and under crossbar Z < 22 -> SENSIBLE GOAL!!
        cmpi.w  #(SKO_S_GOAL_X0+2),d4
        ble.s   .by_n_post
        cmpi.w  #(SKO_S_GOAL_X1-2),d4
        bge.s   .by_n_post
        cmpi.w  #SKO_S_GOAL_BAR,d5
        blt.s   .by_n_goal
        ; Crossbar clang!
        neg.l   d1
        asr.l   #1,d1
        neg.l   d2
        asr.l   #1,d2
        move.w  #SKO_S_Y0+2,-$16d0(a4)
        movem.l d0,-(sp)
        moveq   #SKO_SFX_WOOD,d0
        bsr.w   sko_play_sensi_sfx
        movem.l (sp)+,d0
        jmp     $0166d2.l
.by_n_post:
        ; Goalpost clang!
        neg.l   d0
        asr.l   #1,d0
        neg.l   d1
        asr.l   #1,d1
        move.w  #SKO_S_Y0+2,-$16d0(a4)
        movem.l d0,-(sp)
        moveq   #SKO_SFX_WOOD,d0
        bsr.w   sko_play_sensi_sfx
        movem.l (sp)+,d0
        jmp     $0166d2.l
.by_n_goal:
        move.w  #3,-$16ac(a4)           ; North goal scored!
        tst.w   -$4f52(a4)
        beq.s   .by_ng_snd
        eori.w  #7,-$16ac(a4)
.by_ng_snd:
        clr.l   SKO_SENSI_CARR
        clr.w   SKO_AT_TIMER
        movem.l d0,-(sp)
        moveq   #SKO_SFX_GOAL,d0
        bsr.w   sko_play_sensi_sfx
        movem.l (sp)+,d0
        jmp     $0166d2.l
.by_n_miss:
        tst.w   -$16ac(a4)
        bne.s   .by_n_done
        move.w  #2,-$16ac(a4)
        move.w  -$16d4(a4),-$16b0(a4)
        move.w  #SKO_S_Y0,-$16ae(a4)
        movem.l d0,-(sp)
        moveq   #SKO_SFX_MISS,d0
        bsr.w   sko_play_sensi_sfx
        movem.l (sp)+,d0
.by_n_done:
        jmp     $0166d2.l
.by_n_net:
        ; Trap ball inside Sensi 3D angled net (Y >= 344, X in 426..486)
        cmpi.w  #SKO_S_GOAL_TOP+4,d3
        bgt.s   .by_nn_x
        asr.l   #1,d0
        clr.l   d1
        move.w  #SKO_S_GOAL_TOP+4,-$16d0(a4)
.by_nn_x:
        move.w  -$16d4(a4),d4
        cmpi.w  #(SKO_S_GOAL_X0+2),d4
        blt.s   .by_nn_stop
        cmpi.w  #(SKO_S_GOAL_X1-2),d4
        ble.s   .by_nn_ok
.by_nn_stop:
        clr.l   d0
.by_nn_ok:
        jmp     $0166d2.l
.by_n_behind:
        ; Keep missed ball from re-entering goal through back of net
        cmpi.w  #SKO_S_GOAL_TOP+4,d3
        blt.s   .by_n_done
        move.w  -$16d4(a4),d4
        cmpi.w  #(SKO_S_GOAL_X0-4),d4
        blt.s   .by_n_done
        cmpi.w  #(SKO_S_GOAL_X1+4),d4
        bgt.s   .by_n_done
        cmpi.w  #(SKO_S_GOAL_BAR+6),-$16cc(a4)
        bgt.s   .by_n_done
        neg.l   d1
        asr.l   #2,d1
        jmp     $0166d2.l
.by_in_play:
        jmp     $01664a.l
.by_south_out:
        ; Let KO2 handle its native wide 96px South goal (Y >= 1392) verbatim!
        jmp     $016404.l

; ---------------------------------------------------------------------------
; Cursed North-vs-South Polarity & Set-Piece Fixes
; ---------------------------------------------------------------------------
sko_corner_vs_gk:
        ; Replaces $01cf78..$01cf87: compare -$16ae(a4) against HALF_Y (696) instead of 0!
        tst.w   $8(a0)
        beq.s   .cvg_a0
        cmpi.w  #SKO_HALF_Y,-$16ae(a4)
        blt.s   .cvg_cor
        bra.s   .cvg_gk
.cvg_a0:
        cmpi.w  #SKO_HALF_Y,-$16ae(a4)
        bge.s   .cvg_cor
.cvg_gk:
        jmp     $01cf98.l               ; goal kick ($19)
.cvg_cor:
        jmp     $01cf8a.l               ; corner kick ($18)

sko_corner_ball_x:
        ; Replaces $01d644 (6 bytes): corner X = 200/712 in North Sensi half, 8/904 in South!
        cmpi.w  #SKO_HALF_Y,-$16ae(a4)
        blt.s   .cbx_n
        cmpi.w  #SKO_CX,-$16b0(a4)
        bge.s   .cbx_sr
        move.w  #8,-$16d4(a4)
        jmp     $01d65a.l
.cbx_sr:move.w  #904,-$16d4(a4)
        jmp     $01d65a.l
.cbx_n: cmpi.w  #SKO_CX,-$16b0(a4)
        bge.s   .cbx_nr
        move.w  #(SKO_S_X0+8),-$16d4(a4)
        jmp     $01d65a.l
.cbx_nr:move.w  #(SKO_S_X1-8),-$16d4(a4)
        jmp     $01d65a.l

sko_corner_ball_y:
        ; Replaces $01d65a (6 bytes): compare -$16ae against HALF_Y (696)!
        cmpi.w  #SKO_HALF_Y,-$16ae(a4)
        bge.s   .cby_s
        jmp     $01d660.l               ; patched immediate = SKO_S_Y0+8 (376)
.cby_s: jmp     $01d668.l               ; 1384

sko_pen_box_check:
        ; Replaces $01dee6..$01df05 (32 bytes): check Sensi North box vs KO2 South box!
        move.w  -$4f2e(a4),d0           ; foul Y
        cmpi.w  #SKO_HALF_Y,d0
        bge.s   .pbc_s
        ; North Sensi penalty box: X in [312..600], Y in [368..456]
        cmpi.w  #SKO_S_PEN_Y1,d0
        bgt.s   .pbc_no
        move.w  -$4f30(a4),d0
        cmpi.w  #SKO_S_PEN_X0,d0
        blt.s   .pbc_no
        cmpi.w  #SKO_S_PEN_X1,d0
        bgt.s   .pbc_no
        jmp     $01df06.l               ; inside North box!
.pbc_s:
        cmpi.w  #$498,d0
        blt.s   .pbc_no
        move.w  -$4f30(a4),d0
        cmpi.w  #$c0,d0
        blt.s   .pbc_no
        cmpi.w  #$2d0,d0
        bgt.s   .pbc_no
        jmp     $01df06.l               ; inside South box!
.pbc_no:
        jmp     $01df26.l               ; outside box

sko_fk_dist_north:
        move.w  #SKO_S_Y0,d2
        tst.w   $8(a2)
        bne.s   .fdn_sub
        move.w  #SKO_K_Y1,d2
.fdn_sub:
        sub.w   -$4f2e(a4),d2
        jmp     $01df40.l

sko_fk_wall_north:
        ; Replaces $01e0c8 (8 bytes): clr.w d3; cmpi.w #$2b8,-$4f2e(a4)
        move.w  #SKO_S_Y0,d3
        cmpi.w  #SKO_HALF_Y,-$4f2e(a4)
        jmp     $01e0d0.l

sko_ai_target_north:
        ; Replaces $0175fe (10 bytes): beq $17608; moveq #0,d1; bra $17610
        bne.s   .atn_n
        jmp     $017608.l               ; South goal (456, 1392)
.atn_n: move.w  #SKO_CX,d0
        move.w  #SKO_S_Y0,d1            ; North Sensi goal (456, 368)!
        jmp     $017610.l

sko_ai_shoot_north:
        ; Replaces $017ebe (10 bytes)
        move.w  #SKO_S_Y0,d2
        tst.w   $8(a0)
        bne.s   .asn_go
        move.w  #SKO_K_Y1,d2
.asn_go:jmp     $017eca.l

sko_gk_north_y1:
        tst.w   $8(a0)
        bne.s   .gky1_go
        move.w  #SKO_S_Y0+6,d2
.gky1_go:
        move.w  d2,d0
        jsr     $01e87c.l
        jmp     $01eb66.l

sko_gk_north_y2:
        tst.w   $8(a0)
        bne.s   .gky2_go
        move.w  #SKO_S_Y0+6,d1
.gky2_go:
        jsr     $018304.l
        jmp     $01ebb2.l

sko_gk_save_north:
        tst.w   $8(a0)
        bne.s   .gksn_go
        move.w  #SKO_S_Y0,d0
.gksn_go:
        jsr     $01e87c.l
        jmp     $01ebd0.l

sko_gk_box_north_y:
        cmpi.w  #SKO_S_Y0,-$16d0(a4)
        blt.s   .gbn_out
        jmp     $01ecc8.l
.gbn_out:
        jmp     $01eb78.l

sko_gk_gkick_run:
        ; Replaces $01edc2..$01edcd (12 bytes): GK goal-kick run-up Y
        move.w  #SKO_S_Y0+12,d1         ; North Sensi goal line + 12 (380)
        tst.w   $8(a0)
        beq.s   .gkr_go
        move.w  #$564,d1                ; South KO2 goal line - 12 (1380)
.gkr_go:jmp     $01edce.l

sko_gk_gkick_ball:
        ; Replaces $01edee..$01edf9 (12 bytes): GK goal-kick ball placement Y
        move.w  #SKO_S_Y0+36,d1         ; North Sensi 6-yard box (404)
        tst.w   $8(a0)
        beq.s   .gkb_go
        move.w  #$52e,d1                ; South KO2 6-yard box (1326)
.gkb_go:jmp     $01edfa.l

sko_walkout_pos:
        ; Shift KO2 walk-out players horizontally so they enter inside the narrow North half!
        move.w  #4,$c(a5)
        move.w  (a3)+,d1
        addi.w  #200,d1                 ; shift 80..240 -> 280..440 (centered!)
        move.w  (a3)+,d2
        jmp     $01f756.l

sko_tactic_postload:
        ; Replaces $01f8ba..$01f8c3 (10 bytes, followed by rts at $01f8c4):
        ; Flip raw KO2 zones when $8(a1)!=0, then ALWAYS compress North-half zones!
        tst.w   $8(a1)
        beq.s   .tp_comp
        bsr.w   sko_flip_raw_zones
.tp_comp:
        bsr.w   sko_compress_north_zones
        rts

sko_halftime_flip:
        ; Expand previously compressed North-half zones back to full KO2 scale,
        ; flip both halves, then re-compress the new North-half zones!
        movem.l d0-d7/a0-a6,-(sp)
        movea.l (a1),a5
        moveq   #10,d7
.hf_ep: moveq   #0,d6
.hf_ez: move.w  $48(a5,d6.w),d0
        cmpi.w  #SKO_HALF_Y,d0
        bge.s   .hf_enx
        subi.w  #SKO_S_Y0,d0
        bge.s   .hf_ey0
        moveq   #0,d0
.hf_ey0:mulu.w  #542,d0
        lsr.l   #8,d0
        cmpi.w  #SKO_HALF_Y,d0
        ble.s   .hf_ey1
        move.w  #SKO_HALF_Y,d0
.hf_ey1:move.w  d0,$48(a5,d6.w)
        move.w  $46(a5,d6.w),d1
        subi.w  #SKO_S_X0,d1
        bge.s   .hf_ex0
        moveq   #0,d1
.hf_ex0:mulu.w  #442,d1
        lsr.l   #8,d1
        cmpi.w  #SKO_K_X1,d1
        ble.s   .hf_ex1
        move.w  #SKO_K_X1,d1
.hf_ex1:move.w  d1,$46(a5,d6.w)
.hf_enx:addq.w  #4,d6
        cmpi.w  #$50,d6
        bne.s   .hf_ez
        lea     $186(a5),a5
        dbra    d7,.hf_ep
        movem.l (sp)+,d0-d7/a0-a6
        bsr.s   sko_flip_raw_zones
        bsr.s   sko_compress_north_zones
        rts

sko_flip_raw_zones:
        ; Pure KO2 tactic/set-piece zone flip (matching original $01f776..$01f7b2)
        movem.l d0-d7/a0-a6,-(sp)
        movea.l (a1),a5
        moveq   #10,d7
.frz_p: moveq   #0,d6
.frz_z: move.w  #SKO_K_Y1,d0
        sub.w   $48(a5,d6.w),d0
        move.w  d0,$48(a5,d6.w)
        cmpi.w  #$40,d6
        bge.s   .frz_nx
        move.w  #SKO_K_X1,d1
        sub.w   $46(a5,d6.w),d1
        move.w  d1,$46(a5,d6.w)
.frz_nx:addq.w  #4,d6
        cmpi.w  #$50,d6
        bne.s   .frz_z
        lea     $186(a5),a5
        dbra    d7,.frz_p
        movem.l (sp)+,d0-d7/a0-a6
        rts

sko_compress_north_zones:
        ; Compress any North-half zone target (Y < 696) into [192..719] x [368..696]
        movem.l d0-d7/a0-a6,-(sp)
        movea.l (a1),a5
        moveq   #10,d7
.cnz_p: moveq   #0,d6
.cnz_z: move.w  $48(a5,d6.w),d0
        cmpi.w  #SKO_HALF_Y,d0
        bge.s   .cnz_nx
        tst.w   d0
        bge.s   .cnz_y0
        moveq   #0,d0
.cnz_y0:mulu.w  #121,d0
        lsr.l   #8,d0
        addi.w  #SKO_S_Y0,d0
        move.w  d0,$48(a5,d6.w)
        move.w  $46(a5,d6.w),d1
        tst.w   d1
        bge.s   .cnz_x0
        moveq   #0,d1
        bra.s   .cnz_xm
.cnz_x0:cmpi.w  #SKO_K_X1,d1
        ble.s   .cnz_xm
        move.w  #SKO_K_X1,d1
.cnz_xm:mulu.w  #148,d1
        lsr.l   #8,d1
        addi.w  #SKO_S_X0,d1
        move.w  d1,$46(a5,d6.w)
.cnz_nx:addq.w  #4,d6
        cmpi.w  #$50,d6
        bne.s   .cnz_z
        lea     $186(a5),a5
        dbra    d7,.cnz_p
        movem.l (sp)+,d0-d7/a0-a6
        rts

sko_human_clamp:
        ; Clamp any player to cursed T-shaped bounds + margin!
        move.w  $4(a5),d0
        cmpi.w  #(SKO_S_Y0-16),d0
        bge.s   .hc_ylo
        move.w  #(SKO_S_Y0-16),$4(a5)
        move.w  #(SKO_S_Y0-16),d0
        bra.s   .hc_x
.hc_ylo:cmpi.w  #$598,d0
        ble.s   .hc_x
        move.w  #$598,$4(a5)
        move.w  #$598,d0
.hc_x:  cmpi.w  #SKO_HALF_Y,d0
        bge.s   .hc_xs
        cmpi.w  #(SKO_S_X0-8),(a5)
        bge.s   .hc_xnr
        move.w  #(SKO_S_X0-8),(a5)
        rts
.hc_xnr:cmpi.w  #(SKO_S_X1+8),(a5)
        ble.s   .hc_ret
        move.w  #(SKO_S_X1+8),(a5)
        rts
.hc_xs: cmpi.w  #-40,(a5)
        bge.s   .hc_xsr
        move.w  #-40,(a5)
        rts
.hc_xsr:cmpi.w  #$3b8,(a5)
        ble.s   .hc_ret
        move.w  #$3b8,(a5)
.hc_ret:rts

; ---------------------------------------------------------------------------
; Team B Sensible Soccer Sprite Lookup (called from ste_draw_id when a3 in Team B)
; Input: a5 = Team B player struct (a3 - $b8), d3.w = KO2 spr_id (unused for Sensi)
; Output: a1 = ptr to 256B pre-baked Sensible sprite slot in SKOSPR.BIN ($0A8000)
; ---------------------------------------------------------------------------
sko_pick_sensi_spr:
        movem.l d0-d2,-(sp)
        move.w  $8(a5),d0               ; facing direction 0..7
        andi.w  #7,d0
        tst.w   $14(a5)                 ; shirt #0 == GK!
        bne.s   .pss_outfield

        ; === Sensible Goalkeeper ===
        cmpa.l  SKO_SLIDE_PTR(pc),a5
        bne.s   .pss_gkr
        tst.w   SKO_SLIDE_TMR
        beq.s   .pss_gkr
        move.w  SKO_SLIDE_KIND(pc),d1
        cmpi.w  #2,d1
        beq.s   .pss_gdr
        cmpi.w  #3,d1
        beq.s   .pss_gdl
.pss_gkr:
        ; Check KO2 native GK dive state ($a6(a5) >= 2)
        move.w  $a6(a5),d1
        cmpi.w  #2,d1
        bcs.s   .pss_gkrun
        cmpi.w  #4,d0
        bge.s   .pss_gdl
.pss_gdr:
        moveq   #SKO_SPR_GKDIVE+2,d0
        bra.s   .pss_done
.pss_gdl:
        moveq   #SKO_SPR_GKDIVE+6,d0
        bra.s   .pss_done
.pss_gkrun:
        bsr.w   .pss_run_frame          ; d1 = 0,1,2
        mulu.w  #3,d0
        add.w   d1,d0
        addi.w  #SKO_SPR_GKRUN,d0
        bra.s   .pss_done

.pss_outfield:
        ; Check active Sensi slide tackle / diving header
        cmpa.l  SKO_SLIDE_PTR(pc),a5
        bne.s   .pss_ko_st
        tst.w   SKO_SLIDE_TMR
        beq.s   .pss_ko_st
        move.w  SKO_SLIDE_KIND(pc),d1
        beq.s   .pss_sl
        addi.w  #SKO_SPR_HEADER,d0
        bra.s   .pss_done
.pss_sl:addi.w  #SKO_SPR_SLIDE,d0
        bra.s   .pss_done

.pss_ko_st:
        ; Check KO2 action states (throw-in $9/$2c, dive/slide $b/$c/$d, celebrate $23)
        move.w  $c(a5),d1
        cmpi.w  #$09,d1
        beq.s   .pss_throw
        cmpi.w  #$2c,d1
        beq.s   .pss_slide
        cmpi.w  #$23,d1
        beq.s   .pss_celeb
        cmpi.w  #$0d,d1
        beq.s   .pss_head
        bsr.s   .pss_run_frame
        mulu.w  #3,d0
        add.w   d1,d0
        addi.w  #SKO_SPR_RUN,d0
        bra.s   .pss_done
.pss_throw:
        addi.w  #SKO_SPR_THROW,d0
        bra.s   .pss_done
.pss_slide:
        addi.w  #SKO_SPR_SLIDE,d0
        bra.s   .pss_done
.pss_head:
        addi.w  #SKO_SPR_HEADER,d0
        bra.s   .pss_done
.pss_celeb:
        moveq   #SKO_SPR_CELEB,d0
        btst    #3,SKO_ANIM_TICK+1(pc)
        beq.s   .pss_done
        addq.w  #1,d0

.pss_done:
        lsl.w   #8,d0                   ; * 256 bytes per slot
        ext.l   d0
        lea     SKO_SPR_BASE.l,a1
        adda.l  d0,a1
        movem.l (sp)+,d0-d2
        rts

.pss_run_frame:
        ; Returns d1 = 0 (stand) or 1/2 (stride) based on speed $a(a5) + anim phase
        moveq   #0,d1
        tst.w   $a(a5)
        beq.s   .prf_ret
        move.w  $10(a5),d1
        lsr.w   #4,d1
        add.w   SKO_ANIM_TICK(pc),d1
        lsr.w   #2,d1
        andi.w  #1,d1
        addq.w  #1,d1                   ; 1 or 2
.prf_ret:
        rts

; ---------------------------------------------------------------------------
; North 3D Sensi Goal Crossbar/Top-Net Overlay Save/Erase/Draw (in Supervisor)
; Drawn right AFTER players/ball so ball visibly enters under crossbar!
; ---------------------------------------------------------------------------
sko_erase_goal_overlay:
        movem.l d0-d3/a0-a3,-(sp)
        move.w  STE_BK_IDX(pc),d3
        lea     SKO_GOAL_SAVED(pc),a0
        move.b  0(a0,d3.w),d2
        beq.w   .ego_ret
        clr.b   0(a0,d3.w)
        lea     SKO_GSAV_A.l,a1
        move.w  d3,d0
        lsl.w   #8,d0
        lsl.w   #2,d0                   ; * 1024
        adda.w  d0,a1
        lea     1024(a1),a1             ; end of 4 x 256B save slots
        lea     SKO_GOAL_PTRS(pc),a2
        lsl.w   #4,d3                   ; 4 longs = 16 bytes
        adda.w  d3,a2
        lea     16(a2),a2               ; end of 4 x 4B ptr slots
        lea     SKO_GOAL_HS(pc),a3
        move.w  STE_BK_IDX(pc),d0
        lsl.w   #2,d0
        adda.w  d0,a3
        addq.l  #4,a3                   ; end of 4 x 1B height slots
        lea     BLT_SRC_ADDR.w,a0
        moveq   #-1,d0
        move.l  d0,4(a0)
        move.w  d0,8(a0)
        clr.b   25(a0)
        move.w  #2,-4(a0)
        move.w  #2,-2(a0)
        move.w  #2,10(a0)
        move.w  #(RING_STRIDE-14),12(a0)
        move.w  #$0203,22(a0)
        move.w  #8,18(a0)
        moveq   #3,d1
.ego_lp:
        lea     -256(a1),a1
        moveq   #0,d0
        move.b  -(a3),d0
        move.l  -(a2),d2
        beq.s   .ego_nx
        move.l  a1,(a0)
        move.l  d2,14(a0)
        move.w  d0,20(a0)
        move.b  #$c0,24(a0)
.ego_nx:
        dbra    d1,.ego_lp
.ego_ret:
        movem.l (sp)+,d0-d3/a0-a3
        rts

sko_draw_goal_overlay:
        ; Goal overlay world coords: X=424..488 -> map_x=600..664, Y=340 -> map_y=404
        movem.l d0-d7/a0-a6,-(sp)
        move.w  #404,d1
        sub.w   STE_CUR_WY(pc),d1       ; scr_y of crossbar top
        cmpi.w  #-15,d1
        blt.w   .dgo_ret
        cmpi.w  #PITCH_VIS_H,d1
        bge.w   .dgo_ret
        moveq   #16,d4                  ; h
        moveq   #0,d5                   ; top_off bytes
        tst.w   d1
        bge.s   .dgo_yt
        add.w   d1,d4
        ble.w   .dgo_ret
        move.w  d1,d5
        neg.w   d5
        lsl.w   #3,d5
        moveq   #0,d1
.dgo_yt:move.w  #PITCH_VIS_H,d0
        sub.w   d1,d0
        cmp.w   d4,d0
        bge.s   .dgo_hok
        move.w  d0,d4
.dgo_hok:
        move.w  STE_BK_IDX(pc),d3
        lea     SKO_GOAL_SAVED(pc),a0
        move.b  #1,0(a0,d3.w)
        lea     SKO_GSAV_A.l,a5
        move.w  d3,d0
        lsl.w   #8,d0
        lsl.w   #2,d0
        adda.w  d0,a5
        lea     SKO_GOAL_PTRS(pc),a2
        lsl.w   #4,d3
        adda.w  d3,a2
        lea     SKO_GOAL_HS(pc),a3
        move.w  STE_BK_IDX(pc),d0
        lsl.w   #2,d0
        adda.w  d0,a3
        lea     SKO_SPR_BASE+(SKO_SPR_GOAL*256).l,a1
        lea     STE_Y168_TBL.l,a4
        move.w  #600,d6                 ; map_x of tile 0 (424 + 176)
        moveq   #3,d7
.dgo_lp:
        move.w  d6,d0
        move.w  d0,d2
        andi.w  #15,d2                  ; skew (0..15)
        lsr.w   #4,d0                   ; map_col
        sub.w   DB_TX(a6),d0            ; rel_col
        blt.w   .dgo_skip
        cmpi.w  #20,d0
        bge.w   .dgo_skip
        lsl.w   #3,d0
        move.w  d1,d3
        add.w   d3,d3
        add.w   0(a4,d3.w),d0
        andi.l  #$ffff,d0
        movea.l DB_START(a6),a0
        adda.l  d0,a0                   ; dst_top
        move.l  a0,(a2)+
        move.b  d4,(a3)+
        ; Blit save-under (8w) + masked 2-col NFSR sprite (simplified using a0/a1/a5)
        movem.l a0-a4/d6-d7,-(sp)
        movea.l a0,a4                   ; dst
        lea     8(a1,d5.w),a1           ; src [P0,P1,P2,MASK]
        lea     6(a1),a3                ; MASK
        lea     BLT_SRC_ADDR.w,a0
        moveq   #-1,d0
        move.l  d0,4(a0)
        move.w  d0,8(a0)
        clr.b   25(a0)
        move.w  #2,-4(a0)
        move.w  #(RING_STRIDE-14),-2(a0)
        move.w  #2,10(a0)
        move.w  #2,12(a0)
        move.w  #$0203,22(a0)
        move.l  a4,(a0)
        move.l  a5,14(a0)
        move.w  #8,18(a0)
        move.w  d4,20(a0)
        move.b  #$c0,24(a0)
        ; Draw tile (skew = d2: handle 0 vs >0 cleanly)
        tst.w   d2
        bne.s   .dgo_sk
        clr.w   -4(a0)
        move.w  #8,-2(a0)
        move.w  #3,18(a0)
        move.w  #(RING_STRIDE-4),12(a0)
        move.w  #$0204,22(a0)
        move.l  a3,(a0)
        move.l  a4,14(a0)
        move.w  d4,20(a0)
        move.b  #$c0,24(a0)
        move.w  #2,-4(a0)
        move.w  #2,-2(a0)
        move.w  #4,18(a0)
        move.w  #(RING_STRIDE-6),12(a0)
        move.w  #$0207,22(a0)
        move.l  a1,(a0)
        move.l  a4,14(a0)
        move.w  d4,20(a0)
        move.b  #$c0,24(a0)
        bra.w   .dgo_td
.dgo_sk:
        lsr.w   d2,d0
        move.w  d0,4(a0)
        not.w   d0
        move.w  d0,8(a0)
        clr.w   -4(a0)
        move.w  #8,-2(a0)
        move.w  #2,18(a0)
        move.w  #8,10(a0)
        move.w  #(RING_STRIDE-8),12(a0)
        ori.b   #$40,d2
        move.b  d2,25(a0)
        move.w  #$0204,22(a0)
        move.l  a3,(a0)
        move.l  a4,14(a0)
        move.w  d4,20(a0)
        move.b  #$c0,24(a0)
        move.l  a3,(a0)
        lea     2(a4),a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  #$c0,24(a0)
        move.l  a3,(a0)
        addq.l  #2,a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  #$c0,24(a0)
        move.w  #$0207,22(a0)
        move.l  a3,(a0)
        addq.l  #2,a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  #$c0,24(a0)
        move.l  a1,(a0)
        move.l  a4,14(a0)
        move.w  d4,20(a0)
        move.b  #$c0,24(a0)
        lea     2(a1),a2
        move.l  a2,(a0)
        lea     2(a4),a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  #$c0,24(a0)
        lea     4(a1),a2
        move.l  a2,(a0)
        lea     4(a4),a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  #$c0,24(a0)
.dgo_td:movem.l (sp)+,a0-a4/d6-d7
        bra.s   .dgo_nx
.dgo_skip:
        clr.l   (a2)+
        clr.b   (a3)+
.dgo_nx:adda.w  #256,a1
        adda.w  #256,a5
        addi.w  #16,d6
        dbra    d7,.dgo_lp
.dgo_ret:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; Team B Sensible Soccer Match Loop Hook (replaces $01f8e8..$01f8ef)
; Team A (Kick Off 2) just finished running unmodified!
; Now decide: dead-ball / set-piece -> KO2 native loop, OR open play -> Sensi!
; ---------------------------------------------------------------------------
sko_team_b_loop:
        ; Displaced setup: a0 = TeamB (-$4fbc), a1 = TeamA (-$5012)
        lea     -$4fbc(a4),a0
        lea     -$5012(a4),a1
        move.w  #2,-$ecc(a4)
        move.w  #$64,-$14f4(a4)

        addq.w  #1,SKO_ANIM_TICK
        tst.w   SKO_STEAL_CD
        beq.s   .tb_cd1
        subq.w  #1,SKO_STEAL_CD
.tb_cd1:tst.w   SKO_SLIDE_CD
        beq.s   .tb_cd2
        subq.w  #1,SKO_SLIDE_CD
.tb_cd2:tst.w   SKO_AI_KICK_CD
        beq.s   .tb_cd3
        subq.w  #1,SKO_AI_KICK_CD
.tb_cd3:
        ; Active aftertouch banana-curl window for human Team B shots?
        bsr.w   sko_update_aftertouch

        ; Dead-ball / referee state active -> let KO2 handle positioning cleanly!
        tst.w   -$f82(a4)
        beq.s   .tb_open_play
        clr.l   SKO_SENSI_CARR
        clr.l   SKO_SLIDE_PTR
        clr.w   SKO_SLIDE_TMR
        clr.w   SKO_FIRE_HOLD
        jmp     $01f8fc.l

.tb_open_play:
        ; === LIVE OPEN PLAY: Run Team B Sensible Soccer engine! ===
        movem.l d0-d7/a0-a6,-(sp)
        bsr.w   sko_sensi_tick
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; sko_update_aftertouch: Apply lateral Sensi banana-curl spin during 18 VBLs
; after a human Team B shot!
; ---------------------------------------------------------------------------
sko_update_aftertouch:
        tst.w   SKO_AT_TIMER
        beq.s   .ua_ret
        subq.w  #1,SKO_AT_TIMER
        movem.l d0-d4/a0/a2,-(sp)
        lea     -$4fbc(a4),a0
        move.l  $12(a0),d0
        beq.s   .ua_done
        movea.l d0,a2
        move.w  (a2),d0                 ; current joystick dir 0..7, or -1
        bmi.s   .ua_done
        ; Compare against shot dir (SKO_AT_DIR): delta = (joy - shot) & 7
        sub.w   SKO_AT_DIR(pc),d0
        andi.w  #7,d0
        beq.s   .ua_done                ; straight forward -> dip/pace only
        cmpi.w  #4,d0
        beq.s   .ua_chip                ; pulled back -> extra loft (Sensi chip!)
        ; Compute perp vector (-uy, ux) for right curl (d0 in 1..3), (+uy, -ux) for left (5..7)
        move.l  SKO_AT_UX(pc),d1
        move.l  SKO_AT_UY(pc),d2
        move.l  d2,d3
        neg.l   d3                      ; perp_x = -uy
        move.l  d1,d4                   ; perp_y = +ux
        cmpi.w  #4,d0
        blt.s   .ua_apply
        neg.l   d3
        neg.l   d4
.ua_apply:
        asr.l   #5,d3
        asr.l   #5,d4
        add.l   d3,SKO_SPIN_X
        add.l   d4,-$16bc(a4)
        bra.s   .ua_done
.ua_chip:
        addi.l  #$0480,-$16c0(a4)
.ua_done:
        movem.l (sp)+,d0-d4/a0/a2
.ua_ret:rts

; ---------------------------------------------------------------------------
; sko_sensi_tick: Team B Sensible Soccer possession, controls, AI, & GK!
; Inputs: a0 = TeamB (-$4fbc), a1 = TeamA (-$5012), a4 = KO2_A4
; ---------------------------------------------------------------------------
sko_sensi_tick:
        ; 1. Find nearest Team B outfield player to ball (a3) + distance² (d6)
        movea.l (a0),a5                 ; slot 0 = GK
        move.l  a5,-(sp)                ; remember GK ptr
        lea     $186(a5),a5             ; slot 1..10
        moveq   #9,d7
        moveq   #0,d6
        move.l  #$7fffffff,d6           ; best dist²
        movea.l #0,a3                   ; best outfield ptr
.st_near:
        tst.w   $c(a5)                  ; active/on-pitch?
        beq.s   .st_nnx
        cmpi.w  #1,$c(a5)               ; wait: allow state 1 only for chase
        bne.s   .st_nnx
        move.w  -$16d4(a4),d0
        sub.w   (a5),d0
        muls.w  d0,d0
        move.w  -$16d0(a4),d1
        sub.w   $4(a5),d1
        muls.w  d1,d1
        add.l   d1,d0
        cmp.l   d6,d0
        bge.s   .st_nnx
        move.l  d0,d6
        movea.l a5,a3
.st_nnx:lea     $186(a5),a5
        dbra    d7,.st_near

        ; Check second-nearest Team B player (no-op if none)
        ; 2. Update Sensible possession & 50/50 steal arbitration
        move.l  SKO_SENSI_CARR(pc),d0
        beq.s   .st_chk_claim
        movea.l d0,a6
        ; If Team A (KO2) took ball OR ball kicked far away OR height > 14 -> drop sticky!
        tst.l   $4(a1)
        bne.s   .st_drop_carr
        cmpi.w  #14,-$16cc(a4)
        bgt.s   .st_drop_carr
        move.w  -$16d4(a4),d0
        sub.w   (a6),d0
        muls.w  d0,d0
        move.w  -$16d0(a4),d1
        sub.w   $4(a6),d1
        muls.w  d1,d1
        add.l   d1,d0
        cmpi.l  #576,d0                 ; > 24 px away -> lost control
        bgt.s   .st_drop_carr
        ; Check if any KO2 opponent tackles within 10 px (dist² < 100)
        movea.l (a1),a2
        moveq   #10,d7
.st_opp:tst.w   $c(a2)
        beq.s   .st_onx
        move.w  (a2),d0
        sub.w   (a6),d0
        muls.w  d0,d0
        move.w  $4(a2),d1
        sub.w   $4(a6),d1
        muls.w  d1,d1
        add.l   d1,d0
        cmpi.l  #110,d0                 ; Team A stole ball from Sensi carrier!
        bge.s   .st_onx
        clr.l   SKO_SENSI_CARR
        clr.l   $4(a0)
        move.w  #10,SKO_STEAL_CD
        bra.s   .st_chk_claim
.st_onx:lea     $186(a2),a2
        dbra    d7,.st_opp
        bra.s   .st_have_carr
.st_drop_carr:
        clr.l   SKO_SENSI_CARR
        clr.l   $4(a0)
.st_chk_claim:
        tst.w   SKO_STEAL_CD
        bne.s   .st_have_carr
        cmpi.w  #14,-$16cc(a4)
        bgt.s   .st_have_carr
        move.l  a3,d0
        beq.s   .st_have_carr
        cmpi.l  #196,d6                 ; within 14 px -> Sensi sticky capture!
        bgt.s   .st_have_carr
        move.l  a3,SKO_SENSI_CARR
        clr.l   $4(a1)                  ; strip Team A carrier!
        move.l  a3,$4(a0)
        move.l  a3,-$4ef4(a4)
        movea.l a3,a5
        jsr     $01e6e6.l               ; KO2 record_ball_touch: -$4f3e=a0(TeamB), -$4f3a=a1(TeamA), -$4f36=a5
        clr.l   SKO_SPIN_X
        clr.l   -$16bc(a4)
.st_have_carr:

        ; 3. Decrement active slide/header timer
        tst.w   SKO_SLIDE_TMR
        beq.s   .st_no_sl
        subq.w  #1,SKO_SLIDE_TMR
        bne.s   .st_no_sl
        clr.l   SKO_SLIDE_PTR
.st_no_sl:

        ; 4. Auto-switch active human player pointer $16(a0) when Team B is human
        tst.l   $12(a0)
        beq.s   .st_no_sw
        move.l  SKO_SENSI_CARR(pc),d0
        beq.s   .st_sw_near
        move.l  d0,$16(a0)
        bra.s   .st_no_sw
.st_sw_near:
        move.l  a3,d0
        beq.s   .st_no_sw
        move.l  d0,$16(a0)
.st_no_sw:

        ; 5. Update Team B Goalkeeper (slot 0, saved on stack)
        movea.l (sp)+,a5
        tst.w   $c(a5)
        beq.s   .st_gk_done
        movem.l d5-d6/a0-a1/a3,-(sp)
        cmpi.w  #1,$c(a5)
        bne.s   .st_gk_ko2
        bsr.w   sko_sensi_gk
        bra.s   .st_gk_rst
.st_gk_ko2:
        jsr     $01902c.l
        jsr     $01fcbe.l
.st_gk_rst:
        movem.l (sp)+,d5-d6/a0-a1/a3
.st_gk_done:

        ; 6. Update all 10 Team B outfield players (slots 1..10)
        movea.l (a0),a5
        lea     $186(a5),a5
        moveq   #1,d5                   ; slot index 1..10
.st_plp:
        tst.w   $c(a5)
        beq.w   .st_pnx
        cmpi.w  #1,$c(a5)
        beq.s   .st_live
        ; Non-open-play state (e.g. injured/sent-off/celebrating) -> run KO2 motion + radar dot
        movem.l d5-d6/a0-a1/a3/a5,-(sp)
        jsr     $01902c.l
        jsr     $01fcbe.l
        movem.l (sp)+,d5-d6/a0-a1/a3/a5
        bra.w   .st_pnx
.st_live:
        ; Slide tackle / diving header override
        cmpa.l  SKO_SLIDE_PTR(pc),a5
        bne.w   .st_chk_ctrl
        tst.w   SKO_SLIDE_TMR
        beq.w   .st_chk_ctrl
        move.w  SKO_SLIDE_DIR(pc),$8(a5)
        move.w  $24(a5),d0
        move.w  d0,d1
        lsr.w   #1,d1
        add.w   d1,d0                   ; 1.5x Sensi slide speed!
        move.w  d0,$a(a5)
        ; Check steal during slide!
        move.w  -$16d4(a4),d0
        sub.w   (a5),d0
        muls.w  d0,d0
        move.w  -$16d0(a4),d1
        sub.w   $4(a5),d1
        muls.w  d1,d1
        add.l   d1,d0
        cmpi.l  #256,d0                 ; 16 px tackle reach!
        bgt.s   .st_go_move
        tst.w   SKO_SLIDE_KIND
        beq.s   .st_sl_steal
        ; Diving header contact!
        move.w  SKO_SLIDE_DIR(pc),d0
        move.w  #560,d1                 ; header speed
        move.w  #80,d2
        bsr.w   sko_launch_ball
        clr.w   SKO_SLIDE_TMR
        clr.l   SKO_SLIDE_PTR
        bra.s   .st_go_move
.st_sl_steal:
        cmpi.w  #12,-$16cc(a4)
        bgt.s   .st_go_move
        move.w  SKO_SLIDE_DIR(pc),d0
        move.w  #260,d1                 ; poke ball ahead & claim!
        moveq   #0,d2
        bsr.w   sko_launch_ball
        move.l  a5,SKO_SENSI_CARR
        clr.l   $4(a1)
        move.l  a5,$4(a0)
        move.l  a5,-$4f36(a4)
        move.w  #10,SKO_STEAL_CD
        bra.s   .st_go_move

.st_chk_ctrl:
        ; Human-controlled player?
        tst.l   $12(a0)
        beq.s   .st_do_ai
        cmpa.l  $16(a0),a5
        bne.s   .st_do_ai
        bsr.w   sko_sensi_human
        bra.s   .st_go_move
.st_do_ai:
        bsr.w   sko_sensi_ai
.st_go_move:
        ; Keep player inside cursed T-shaped pitch + move + draw + radar dot!
        movem.l d5-d6/a0-a1/a3/a5,-(sp)
        jsr     $016954.l               ; KO2 position integration + anim + ste_draw_id!
        bsr.w   sko_human_clamp
        jsr     $01fcbe.l               ; update KO2 radar dot coords!
        movem.l (sp)+,d5-d6/a0-a1/a3/a5
.st_pnx:lea     $186(a5),a5
        addq.w  #1,d5
        cmpi.w  #11,d5
        blt.w   .st_plp

        ; 7. Enforce Sensible sticky-ball pocket AFTER player movement!
        move.l  SKO_SENSI_CARR(pc),d0
        beq.s   .st_done
        movea.l d0,a6
        move.w  $8(a6),d0
        andi.w  #7,d0
        lsl.w   #2,d0
        lea     sko_dir_vec(pc),a2
        move.w  (a2,d0.w),d1            ; dx (-1000..1000)
        move.w  2(a2,d0.w),d2           ; dy
        muls.w  #7,d1
        divs.w  #1000,d1
        muls.w  #7,d2
        divs.w  #1000,d2
        add.w   (a6),d1
        add.w   $4(a6),d2
        move.w  d1,-$16d4(a4)
        move.w  d2,-$16d0(a4)
        clr.w   -$16d2(a4)
        clr.w   -$16ce(a4)
        clr.l   -$16cc(a4)              ; Z = 0
        clr.l   -$16c8(a4)
        clr.l   -$16c4(a4)
        clr.l   -$16c0(a4)
.st_done:
        rts

; ---------------------------------------------------------------------------
; sko_sensi_human: Sticky-ball dribble, tap-pass, hold-shot+curl, slide/header
; ---------------------------------------------------------------------------
sko_sensi_human:
        movea.l $12(a0),a2              ; KO2 joystick struct: (a2)=dir 0..7 or -1, 2(a2)=fire (<0 held)
        move.w  (a2),d6                 ; stick dir
        bpl.s   .sh_move
        clr.w   $a(a5)
        bra.s   .sh_fire
.sh_move:
        move.w  d6,$8(a5)
        move.w  $24(a5),$a(a5)
        addi.w  #18,$a(a5)              ; snappy Sensi responsiveness!
.sh_fire:
        move.w  2(a2),d4                ; fire (<0 = held)
        bmi.s   .sh_held
        ; Fire released: check if we were charging a shot/pass!
        move.w  SKO_FIRE_HOLD(pc),d3
        beq.s   .sh_no_rel
        clr.w   SKO_FIRE_HOLD
        clr.w   SKO_LAST_FIRE
        cmpa.l  SKO_SENSI_CARR(pc),a5
        bne.s   .sh_no_rel
        ; Launch! Short tap (1..7 VBLs) = crisp pass, hold (8+) = powered shot + banana curl!
        move.w  SKO_FIRE_DIR(pc),d0
        bpl.s   .sh_dir_ok
        move.w  $8(a5),d0
.sh_dir_ok:
        cmpi.w  #8,d3
        bge.s   .sh_shot
        ; Pass toward nearest teammate in forward cone (if any)
        bsr.w   sko_find_pass_target
        move.w  #490,d1                 ; crisp low Sensi pass speed
        moveq   #16,d2
        bsr.w   sko_launch_ball
        bra.s   .sh_kick_end
.sh_shot:
        cmpi.w  #28,d3
        ble.s   .sh_sc
        moveq   #28,d3
.sh_sc: move.w  d3,d1
        mulu.w  #20,d1
        addi.w  #480,d1                 ; 640..1040 (up to ~1.7x KO2 shot!)
        move.w  d3,d2
        lsl.w   #2,d2                   ; modest loft
        addi.w  #28,d2
        bsr.w   sko_launch_ball
        ; Arm 18-VBL Sensi banana-curl aftertouch window!
        move.w  #18,SKO_AT_TIMER
        move.w  d0,SKO_AT_DIR
.sh_kick_end:
        clr.l   SKO_SENSI_CARR
        clr.l   $4(a0)
        move.w  #10,SKO_STEAL_CD
.sh_no_rel:
        clr.w   SKO_LAST_FIRE
        rts

.sh_held:
        cmpa.l  SKO_SENSI_CARR(pc),a5
        bne.s   .sh_no_ball_fire
        ; Holding ball: charge shot/pass!
        tst.w   SKO_FIRE_HOLD
        bne.s   .sh_inc
        move.w  $8(a5),SKO_FIRE_DIR
.sh_inc:addq.w  #1,SKO_FIRE_HOLD
        move.w  #1,SKO_LAST_FIRE
        rts
.sh_no_ball_fire:
        ; Edge-triggered slide tackle (ground ball) or diving header (aerial ball)!
        tst.w   SKO_LAST_FIRE
        bne.s   .sh_ret
        move.w  #1,SKO_LAST_FIRE
        tst.l   SKO_SLIDE_PTR
        bne.s   .sh_ret
        move.l  a5,SKO_SLIDE_PTR
        move.w  $8(a5),SKO_SLIDE_DIR
        cmpi.w  #10,-$16cc(a4)
        bge.s   .sh_hdr
        clr.w   SKO_SLIDE_KIND
        move.w  #14,SKO_SLIDE_TMR
        rts
.sh_hdr:move.w  #1,SKO_SLIDE_KIND
        move.w  #10,SKO_SLIDE_TMR
.sh_ret:rts

; ---------------------------------------------------------------------------
; sko_sensi_ai: Sensible-style sliding 4-4-2 formation, pressing, passing,
; and banana-curled shooting AI!
; Inputs: a5 = player, d5 = slot (1..10), a3 = nearest Team B outfield ptr
; ---------------------------------------------------------------------------
sko_sensi_ai:
        cmpa.l  SKO_SENSI_CARR(pc),a5
        bne.w   .ai_off_ball

        ; === AI HAS STICKY BALL ===
        tst.w   SKO_AI_KICK_CD
        bne.w   .ai_dribble
        ; Target goal coords: if $8(a0)==0 attack South (456, 1392), else North (456, 368)
        move.w  #SKO_CX,d0
        move.w  #SKO_S_Y0,d1
        move.l  #30625,d4               ; 175^2 Sensi North shooting range
        tst.w   $8(a0)
        bne.s   .ai_g_ok
        move.w  #SKO_K_Y1,d1
        move.l  #57600,d4               ; 240^2 KO2 South shooting range
.ai_g_ok:
        sub.w   (a5),d0
        sub.w   $4(a5),d1
        move.w  d0,d2
        move.w  d1,d3
        muls.w  d2,d2
        muls.w  d3,d3
        add.l   d3,d2
        cmp.l   d4,d2
        bgt.s   .ai_chk_press
        ; Shoot with slight Sensi banana curl toward far corner!
        move.w  #SKO_CX-24,d0
        tst.w   (a5)
        bge.s   .ai_sc1
        move.w  #SKO_CX+24,d0
.ai_sc1:cmpi.w  #SKO_CX,(a5)
        bge.s   .ai_sc2
        move.w  #SKO_CX+24,d0
.ai_sc2:move.w  #SKO_S_Y0,d1
        tst.w   $8(a0)
        bne.s   .ai_sc3
        move.w  #SKO_K_Y1,d1
.ai_sc3:bsr.w   sko_aim_dir             ; -> d0 = 0..7
        move.w  #740,d1
        moveq   #48,d2
        bsr.w   sko_launch_ball
        ; Add mild iconic Sensi curl!
        move.l  #$3000,SKO_SPIN_X
        cmpi.w  #SKO_CX,(a5)
        blt.s   .ai_sp_ok
        neg.l   SKO_SPIN_X
.ai_sp_ok:
        clr.l   SKO_SENSI_CARR
        clr.l   $4(a0)
        move.w  #12,SKO_STEAL_CD
        move.w  #18,SKO_AI_KICK_CD
        rts

.ai_chk_press:
        ; Nearest KO2 defender within 42 px? -> crisp Sensi pass!
        movea.l (a1),a2
        moveq   #10,d7
.ai_pr: tst.w   $c(a2)
        beq.s   .ai_pnx
        move.w  (a2),d0
        sub.w   (a5),d0
        muls.w  d0,d0
        move.w  $4(a2),d1
        sub.w   $4(a5),d1
        muls.w  d1,d1
        add.l   d1,d0
        cmpi.l  #1764,d0                ; 42^2
        bgt.s   .ai_pnx
        ; Pressed -> pass to open teammate!
        move.w  $8(a5),d0
        bsr.w   sko_find_pass_target
        move.w  #490,d1
        moveq   #12,d2
        bsr.w   sko_launch_ball
        clr.l   SKO_SENSI_CARR
        clr.l   $4(a0)
        move.w  #10,SKO_STEAL_CD
        move.w  #14,SKO_AI_KICK_CD
        rts
.ai_pnx:lea     $186(a2),a2
        dbra    d7,.ai_pr

.ai_dribble:
        ; Diagonal Sensi dribble cut-in toward opponent goal!
        move.w  #SKO_CX,d0
        move.w  #SKO_S_Y0+40,d1
        tst.w   $8(a0)
        bne.s   .ai_drg
        move.w  #SKO_K_Y1-60,d1
.ai_drg:bsr.w   sko_aim_dir
        move.w  d0,$8(a5)
        move.w  $24(a5),$a(a5)
        rts

.ai_off_ball:
        ; Nearest Team B player aggressively presses the ball (and slides when close!)
        cmpa.l  a3,a5
        bne.s   .ai_form
        move.w  -$16d4(a4),d0
        move.w  -$16d0(a4),d1
        bsr.w   sko_aim_dir
        move.w  d0,$8(a5)
        move.w  $24(a5),$a(a5)
        addi.w  #8,$a(a5)
        ; AI slide tackle when KO2 carries ball within 28 px!
        tst.l   $4(a1)
        beq.w   .ai_ret
        tst.l   SKO_SLIDE_PTR
        bne.w   .ai_ret
        tst.w   SKO_SLIDE_CD
        bne.w   .ai_ret
        cmpi.l  #784,d6                 ; 28^2
        bgt.w   .ai_ret
        move.l  a5,SKO_SLIDE_PTR
        move.w  d0,SKO_SLIDE_DIR
        clr.w   SKO_SLIDE_KIND
        move.w  #12,SKO_SLIDE_TMR
        move.w  #75,SKO_SLIDE_CD
        rts

.ai_form:
        ; Sliding 4-4-2 formation anchor shifted toward ball!
        move.w  d5,d0
        subq.w  #1,d0
        lsl.w   #2,d0
        lea     sko_form_anchors(pc),a2
        move.w  (a2,d0.w),d2            ; anchor X
        move.w  2(a2,d0.w),d3           ; anchor Y (authored for defending North / attacking South)
        tst.w   $8(a0)
        beq.s   .ai_f_sh
        ; Flip Y around halfway line when defending South / attacking North!
        move.w  #SKO_K_Y1,d4
        sub.w   d3,d4
        move.w  d4,d3
        cmpi.w  #SKO_HALF_Y,d3
        bge.s   .ai_f_sh
        mulu.w  #121,d3
        lsr.l   #8,d3
        addi.w  #SKO_S_Y0,d3
.ai_f_sh:
        ; Shift by 0.45 * (ball - center)
        move.w  -$16d4(a4),d0
        subi.w  #SKO_CX,d0
        muls.w  #115,d0
        asr.l   #8,d0
        add.w   d0,d2
        move.w  -$16d0(a4),d1
        subi.w  #SKO_HALF_Y,d1
        muls.w  #115,d1
        asr.l   #8,d1
        add.w   d1,d3
        ; Clamp target inside cursed T-shaped pitch!
        cmpi.w  #SKO_S_Y0+16,d3
        bge.s   .ai_c1
        move.w  #SKO_S_Y0+16,d3
.ai_c1: cmpi.w  #SKO_K_Y1-24,d3
        ble.s   .ai_c2
        move.w  #SKO_K_Y1-24,d3
.ai_c2: cmpi.w  #SKO_HALF_Y,d3
        bge.s   .ai_cs
        cmpi.w  #SKO_S_X0+16,d2
        bge.s   .ai_cnr
        move.w  #SKO_S_X0+16,d2
.ai_cnr:cmpi.w  #SKO_S_X1-16,d2
        ble.s   .ai_go
        move.w  #SKO_S_X1-16,d2
        bra.s   .ai_go
.ai_cs: cmpi.w  #24,d2
        bge.s   .ai_csr
        move.w  #24,d2
.ai_csr:cmpi.w  #SKO_K_X1-24,d2
        ble.s   .ai_go
        move.w  #SKO_K_X1-24,d2
.ai_go:
        move.w  d2,d0
        sub.w   (a5),d0
        move.w  d3,d1
        sub.w   $4(a5),d1
        move.w  d0,d4
        bpl.s   .ai_ax
        neg.w   d4
.ai_ax: move.w  d1,d7
        bpl.s   .ai_ay
        neg.w   d7
.ai_ay: add.w   d7,d4
        cmpi.w  #12,d4
        bgt.s   .ai_run
        clr.w   $a(a5)                  ; reached anchor -> face ball!
        move.w  -$16d4(a4),d0
        move.w  -$16d0(a4),d1
        bsr.w   sko_aim_dir
        move.w  d0,$8(a5)
        rts
.ai_run:
        move.w  d2,d0
        move.w  d3,d1
        bsr.w   sko_aim_dir
        move.w  d0,$8(a5)
        move.w  $24(a5),$a(a5)
.ai_ret:rts

; ---------------------------------------------------------------------------
; sko_sensi_gk: Sensible GK guarding narrow North (424..488) or wide South (408..504)!
; ---------------------------------------------------------------------------
sko_sensi_gk:
        ; Determine defended goal line & post bounds
        tst.w   $8(a0)
        bne.s   .gk_south
        ; Defending North Sensi 64px goal!
        move.w  #SKO_S_Y0+10,d3
        move.w  #SKO_S_GOAL_X0+4,d4
        move.w  #SKO_S_GOAL_X1-4,d7
        bra.s   .gk_pos
.gk_south:
        ; Defending South KO2 96px goal!
        move.w  #SKO_K_Y1-10,d3
        move.w  #414,d4
        move.w  #498,d7
.gk_pos:
        move.w  -$16d4(a4),d2
        cmp.w   d4,d2
        bge.s   .gk_c1
        move.w  d4,d2
.gk_c1: cmp.w   d7,d2
        ble.s   .gk_c2
        move.w  d7,d2
.gk_c2:
        ; Check save/intercept when ball is close (< 18 px, Z < 24)
        move.w  -$16d4(a4),d0
        sub.w   (a5),d0
        muls.w  d0,d0
        move.w  -$16d0(a4),d1
        sub.w   $4(a5),d1
        muls.w  d1,d1
        add.l   d1,d0
        cmpi.l  #324,d0                 ; 18^2
        bgt.s   .gk_move
        cmpi.w  #24,-$16cc(a4)
        bgt.s   .gk_move
        tst.w   SKO_AI_KICK_CD
        bne.s   .gk_move
        ; Sensible diving save & clear!
        move.w  #0,d0                   ; punt North if defending South
        tst.w   $8(a0)
        bne.s   .gk_clr
        move.w  #4,d0                   ; punt South if defending North
.gk_clr:move.w  #720,d1
        moveq   #56,d2
        bsr.w   sko_launch_ball
        moveq   #SKO_SFX_SAVE,d0
        bsr.w   sko_play_sensi_sfx
        move.l  a5,SKO_SLIDE_PTR
        move.w  #14,SKO_SLIDE_TMR
        move.w  #2,SKO_SLIDE_KIND       ; dive right pose
        move.w  -$16d4(a4),d0
        cmp.w   (a5),d0
        bge.s   .gk_dset
        move.w  #3,SKO_SLIDE_KIND       ; dive left pose
.gk_dset:
        move.w  #24,SKO_AI_KICK_CD
        bra.s   .gk_draw

.gk_move:
        move.w  d2,d0
        sub.w   (a5),d0
        move.w  d3,d1
        sub.w   $4(a5),d1
        move.w  d0,d4
        bpl.s   .gk_ax
        neg.w   d4
.gk_ax: move.w  d1,d7
        bpl.s   .gk_ay
        neg.w   d7
.gk_ay: add.w   d7,d4
        cmpi.w  #5,d4
        bgt.s   .gk_run
        clr.w   $a(a5)
        move.w  #4,$8(a5)               ; face South
        tst.w   $8(a0)
        beq.s   .gk_draw
        clr.w   $8(a5)                  ; face North
        bra.s   .gk_draw
.gk_run:
        move.w  d2,d0
        move.w  d3,d1
        bsr.w   sko_aim_dir
        move.w  d0,$8(a5)
        move.w  $24(a5),$a(a5)
.gk_draw:
        movem.l a0-a1/a5,-(sp)
        jsr     $016954.l
        bsr.w   sko_human_clamp
        jsr     $01fcbe.l
        movem.l (sp)+,a0-a1/a5
        rts

; ---------------------------------------------------------------------------
; Utility Helpers: sko_aim_dir, sko_find_pass_target, sko_launch_ball
; ---------------------------------------------------------------------------
; Input: a5 = player, d0.w = target X, d1.w = target Y -> Output: d0.w = dir (0..7)
sko_aim_dir:
        sub.w   (a5),d0
        sub.w   $4(a5),d1
        movem.l d2-d3,-(sp)
        move.w  d0,d2
        bpl.s   .ad_px
        neg.w   d2
.ad_px: move.w  d1,d3
        bpl.s   .ad_py
        neg.w   d3
.ad_py: asl.w   #1,d2
        cmp.w   d3,d2
        bge.s   .ad_notns
        moveq   #0,d0                   ; N
        tst.w   d1
        ble.s   .ad_done
        moveq   #4,d0                   ; S
        bra.s   .ad_done
.ad_notns:
        asr.w   #1,d2
        asl.w   #1,d3
        cmp.w   d2,d3
        bge.s   .ad_diag
        ; Check nearest E/W vs diagonal without clobbering dx in d0
        tst.w   d0
        blt.s   .ad_wl_ew
        moveq   #2,d0                   ; E
        bra.s   .ad_done
.ad_wl_ew:
        moveq   #6,d0                   ; W
        bra.s   .ad_done
.ad_diag:
        tst.w   d0
        blt.s   .ad_wl
        moveq   #1,d0                   ; NE
        tst.w   d1
        ble.s   .ad_done
        moveq   #3,d0                   ; SE
        bra.s   .ad_done
.ad_wl: moveq   #7,d0                   ; NW
        tst.w   d1
        ble.s   .ad_done
        moveq   #5,d0                   ; SW
.ad_done:
        movem.l (sp)+,d2-d3
        rts

; Input: a0 = TeamB, a5 = passer, d0.w = stick dir 0..7 -> Output: d0.w = snapped pass dir
sko_find_pass_target:
        movem.l d1-d7/a2,-(sp)
        move.w  d0,d6                   ; preferred dir
        move.l  #$7fffffff,d5           ; best dist²
        movea.l (a0),a2
        lea     $186(a2),a2
        moveq   #9,d7
.fp_lp: cmpa.l  a2,a5
        beq.s   .fp_nx
        tst.w   $c(a2)
        beq.s   .fp_nx
        move.w  (a2),d0
        move.w  $4(a2),d1
        bsr.w   sko_aim_dir
        move.w  d0,d4
        sub.w   d6,d0
        andi.w  #7,d0
        cmpi.w  #1,d0
        ble.s   .fp_ok
        cmpi.w  #7,d0
        bne.s   .fp_nx
.fp_ok: move.w  (a2),d0
        sub.w   (a5),d0
        muls.w  d0,d0
        move.w  $4(a2),d1
        sub.w   $4(a5),d1
        muls.w  d1,d1
        add.l   d1,d0
        cmpi.l  #1600,d0                ; ignore < 40 px
        blt.s   .fp_nx
        cmp.l   d5,d0
        bge.s   .fp_nx
        move.l  d0,d5
        move.w  d4,d6
.fp_nx: lea     $186(a2),a2
        dbra    d7,.fp_lp
        move.w  d6,d0
        movem.l (sp)+,d1-d7/a2
        rts

; Input: d0.w = compass dir (0..7), d1.w = planar speed, d2.w = loft VZ (scaled * $400)
sko_launch_ball:
        movem.l d0-d3/a2,-(sp)
        andi.w  #7,d0
        lsl.w   #2,d0
        lea     sko_dir_vec(pc),a2
        move.w  (a2,d0.w),d3            ; dx (-1000..1000)
        muls.w  d1,d3
        asr.l   #1,d3                   ; ~5.3 px/VBL at speed=700
        move.l  d3,-$16c8(a4)
        move.l  d3,SKO_AT_UX
        move.w  2(a2,d0.w),d3
        muls.w  d1,d3
        asr.l   #1,d3
        move.l  d3,-$16c4(a4)
        move.l  d3,SKO_AT_UY
        ext.l   d2
        lsl.l   #8,d2
        lsl.l   #2,d2                   ; * 1024
        move.l  d2,-$16c0(a4)
        clr.l   SKO_SPIN_X
        clr.l   -$16bc(a4)
        move.l  a5,-$4ef4(a4)
        jsr     $01e6e6.l               ; KO2 record_ball_touch: -$4f3e=a0(TeamB), -$4f3a=a1(TeamA), -$4f36=a5
        moveq   #SKO_SFX_KICK,d0
        bsr.w   sko_play_sensi_sfx
        movem.l (sp)+,d0-d3/a2
        rts
