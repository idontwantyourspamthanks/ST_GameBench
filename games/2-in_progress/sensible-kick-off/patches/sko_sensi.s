; ---------------------------------------------------------------------------
; sko_sensi.s — Sensible Kick Off: Cursed Asymmetric Pitch Rules,
; 4-Mode Dual-Engine Dispatcher, 4 KO2 + 4 Sensi Classics Meta-Game,
; Dynamic Formations (4-4-2/4-3-3/5-3-2), & 12.5 kHz Sensi Crowd SFX
; Included at the end of patches/sko_ste.s (assembled at $16A000..$179FFF).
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

; Dual-Bank Sensible Soccer Sprite Base ($18A000..$1947FF = 43,008 B)
SKO_SPR_BASE    equ     $18a000
SKO_SPR_BANK_A  equ     (86*256)        ; $5600: Bank A (Team A hw 14/12, slots 86..167)
SKO_SPR_RUN     equ     0               ; 8 dirs x 3 frames = 24 slots (0..23)
SKO_SPR_SLIDE   equ     24              ; 8 dirs = 8 slots (24..31)
SKO_SPR_HEADER  equ     32              ; 8 dirs = 8 slots (32..39)
SKO_SPR_THROW   equ     40              ; 8 dirs = 8 slots (40..47)
SKO_SPR_CELEB   equ     48              ; 2 frames (48..49)
SKO_SPR_GKRUN   equ     50              ; 8 dirs x 3 frames = 24 slots (50..73)
SKO_SPR_GKDIVE  equ     74              ; 8 frames (74..81: 0..3 R, 4..7 L)
SKO_SPR_GOAL    equ     82              ; 4 x 16px crossbar overlay tiles (82..85, Bank B)

; Dedicated Goal Crossbar Save-Under Buffers (in $1AF000..$1AFBFF, strictly < $1B0000!)
SKO_GSAV_A      equ     $1af000         ; 4 x 256B = 1024B
SKO_GSAV_B      equ     $1af400
SKO_GSAV_C      equ     $1af800

; Sensible Soccer 12.5 kHz Hybrid DMA Sample IDs inside SKOSND.SND ($194800)
SKO_SFX_GOAL    equ     17              ; goal1e
SKO_SFX_MISS    equ     18              ; miss3c
SKO_SFX_SAVE    equ     19              ; cjcgoodsave
SKO_SFX_WOOD    equ     20              ; hitwoodwork
SKO_SFX_WHIS_S  equ     21              ; cjywhis
SKO_SFX_WHIS_L  equ     22              ; endwhistles
SKO_SFX_KICK    equ     23              ; bassdrumsound
SKO_SFX_BOUNCE  equ     24              ; BOUNCE.ST
SKO_SFX_BRILL   equ     25              ; brilliant
SKO_SFX_CHANT   equ     26              ; chantx
SKO_SFX_COMEON  equ     27              ; comeonreds3b
SKO_SFX_BOO     equ     28              ; booo2
SKO_SFX_HORN    equ     29              ; airhorn2c
SKO_SFX_DRUMS   equ     30              ; drums1c2
SKO_SFX_CROWD   equ     31              ; longcrowd1c

; Sensi Skin Color (hardware index 8, $FF8250, STE 12-bit for #E95)
SKO_SKIN_STE    equ     $07ca

; --- Per-Team Sensi State Struct (64 bytes, pointed to by a6) ---
ST_CARR         equ     0               ; .l active sticky-ball carrier (0 = none)
ST_OTHER        equ     4               ; .l pointer to opposing team state block
ST_AT_UX        equ     8               ; .l shot unit X (16.16)
ST_AT_UY        equ     12              ; .l shot unit Y (16.16)
ST_SLIDE_PTR    equ     16              ; .l player currently slide-tackling/diving (0 = none)
ST_STEAL_CD     equ     20              ; .w VBL cooldown after steal/kick
ST_FIRE_HOLD    equ     22              ; .w human fire hold frames (0..28)
ST_FIRE_DIR     equ     24              ; .w stick dir when fire pressed
ST_LAST_FIRE    equ     26              ; .w edge detector for fire button
ST_AT_TIMER     equ     28              ; .w banana-curl aftertouch VBL timer (0..18)
ST_AT_DIR       equ     30              ; .w shot compass dir (0..7)
ST_SLIDE_TMR    equ     32              ; .w remaining slide/header frames
ST_SLIDE_DIR    equ     34              ; .w slide/header compass dir
ST_SLIDE_KIND   equ     36              ; .w 0=slide, 1=diving header, 2=GK dive R, 3=GK dive L
ST_SLIDE_CD     equ     38              ; .w cooldown between AI slide tackles
ST_AI_KICK_CD   equ     40              ; .w cooldown after Sensi kick/pass
ST_FORM_IDX     equ     42              ; .w formation preset (0=4-4-2, 1=4-3-3, 2=5-3-2)
ST_SIZE         equ     64

; --- Global Runtime State ---
SKO_SPIN_X:       dc.l  0               ; perpendicular X curve spin (companion to KO2 -$16bc Y spin!)
SKO_MATCH_INIT:   dc.w  0               ; 1 = match mode/teams initialized for current match
SKO_MATCH_MODE:   dc.w  0               ; 0=KO2vKO2, 1=KO2vSensi, 2=SensivKO2, 3=SensivSensi
SKO_SENSI_A:      dc.l  0               ; Team A player0 base addr if Team A is Sensi, else 0
SKO_SENSI_B:      dc.l  0               ; Team B player0 base addr if Team B is Sensi, else 0
SKO_PRAC_SENSI:   dc.w  0               ; 0=KO2 Practice, 1=Sensible Soccer Practice
SKO_ANIM_TICK:    dc.w  0               ; global 50 Hz frame counter for run stride
SKO_CROWD_TMR:    dc.w  500             ; ambient crowd chant countdown (VBLs)
SKO_CROWD_IDX:    dc.w  0               ; round-robin index for crowd/goal/miss variety
SKO_GOAL_SAVED:   dc.b  0,0,0,0         ; per-DB flag: North goal crossbar saved count
SKO_GOAL_PTRS:    ds.l  3*4             ; per-DB saved dst ptrs (4 tiles x 3 rings)
SKO_GOAL_HS:      ds.b  3*4             ; per-DB saved clipped h
SKO_GOAL_SKIP:    ds.b  3*4             ; per-DB saved y_skip bytes
                  even
SKO_SFX_SCRIPT:   dc.w  0,0             ; tiny 2-word DMA script [sample_id+1, 0]

; Two independent 64-byte per-team Sensi state blocks (enables true Mode 3 Sensi vs Sensi!)
SKO_ST_A:         ds.b  ST_SIZE
SKO_ST_B:         ds.b  ST_SIZE

; Formation HUD banners
str_form_442:     dc.b  "SENSI 4-4-2",0
str_form_433:     dc.b  "SENSI 4-3-3",0
str_form_532:     dc.b  "SENSI 5-3-2",0
                  even

; Cursed T-Shaped Vector Radar Table (replaces KO2 -$4d78(a4)!)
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

; Dynamic Sensi Formation Anchor Tables (authored defending North / attacking South; flipped automatically!)
sko_form_tbls:
        dc.l    sko_form_442, sko_form_433, sko_form_532

; Preset 0: Balanced 4-4-2 (RB, RCB, LCB, LB, RM, RCM, LCM, LM, RS, LS)
sko_form_442:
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

; Preset 1: Attacking 4-3-3 (4 defenders, 3 mids, 3 forwards incl. wide wingers!)
sko_form_433:
        dc.w    630, 540                ; 1 RB
        dc.w    516, 520                ; 2 RCB
        dc.w    396, 520                ; 3 LCB
        dc.w    280, 540                ; 4 LB
        dc.w    590, 665                ; 5 RCM
        dc.w    456, 650                ; 6 CM
        dc.w    322, 665                ; 7 LCM
        dc.w    720, 855                ; 8 RW
        dc.w    456, 900                ; 9 CF
        dc.w    192, 855                ; 10 LW

; Preset 2: Defensive 5-3-2 (sweeper + 4 defenders/wingbacks, 3 CMs, 2 strikers)
sko_form_532:
        dc.w    456, 452                ; 1 SW (sweeper behind line!)
        dc.w    650, 515                ; 2 RWB
        dc.w    530, 495                ; 3 RCB
        dc.w    382, 495                ; 4 LCB
        dc.w    262, 515                ; 5 LWB
        dc.w    590, 625                ; 6 RCM
        dc.w    456, 610                ; 7 CM
        dc.w    322, 625                ; 8 LCM
        dc.w    530, 770                ; 9 RS
        dc.w    382, 770                ; 10 LS

; ---------------------------------------------------------------------------
; sko_clear_state_blk: Zero a 64B per-team state block at a0 & link other at a1
; ---------------------------------------------------------------------------
sko_clear_state_blk:
        movem.l d0/a0,-(sp)
        moveq   #(ST_SIZE/4-1),d0
.csb:   clr.l   (a0)+
        dbra    d0,.csb
        movem.l (sp)+,d0/a0
        move.l  a1,ST_OTHER(a0)
        rts

; ---------------------------------------------------------------------------
; sko_install_extra_hooks: Patch KO2 cursed-pitch geometry, 4-mode & meta-game
; ---------------------------------------------------------------------------
sko_install_extra_hooks:
        clr.l   SKO_SPIN_X
        clr.w   SKO_MATCH_INIT
        clr.w   SKO_MATCH_MODE
        clr.l   SKO_SENSI_A
        clr.l   SKO_SENSI_B
        clr.w   SKO_PRAC_SENSI
        clr.w   SKO_ANIM_TICK
        move.w  #500,SKO_CROWD_TMR
        clr.w   SKO_CROWD_IDX
        clr.l   SKO_GOAL_SAVED

        lea     SKO_ST_A(pc),a0
        lea     SKO_ST_B(pc),a1
        bsr.s   sko_clear_state_blk
        lea     SKO_ST_B(pc),a0
        lea     SKO_ST_A(pc),a1
        bsr.s   sko_clear_state_blk

        ; Apply jmp/nop hook table
        lea     sko_patch_tbl(pc),a0
.sp_lp: move.l  (a0)+,d0
        beq.s   .sp_done
        movea.l d0,a1
        move.w  (a0)+,d1
        movea.l (a0)+,a2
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
        move.l  #$01b00000,$01ce64+2.l
        move.l  #$01b00000,$01dcc2+2.l
        move.w  #SKO_S_SPOT_Y,$01dd7a+2.l
        move.w  #SKO_S_Y0+8,$01d660+2.l
        move.w  #SKO_S_Y0+16,$01d1e6+2.l
        move.w  #SKO_S_Y0+16,$01d252+2.l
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
        dc.l    $010114
        dc.w    6
        dc.l    sko_init_all_teams
        dc.l    $0105f0
        dc.w    12
        dc.l    sko_protect_options_team
        dc.l    $01063c
        dc.w    8
        dc.l    sko_practice_menu
        dc.l    $0106c2
        dc.w    8
        dc.l    sko_practice_teams
        dc.l    $014b80
        dc.w    6
        dc.l    sko_get_player_name
        dc.l    $0160c8
        dc.w    8
        dc.l    sko_on_match_start
        dc.l    $01f8d2
        dc.w    42
        dc.l    sko_teams_loop
        dc.l    $01bfa2
        dc.w    46
        dc.l    sko_human_clamp
        dc.l    0

; ---------------------------------------------------------------------------
; Play a Sensible Soccer 12.5 kHz DMA SFX slot (d0.w = 17..31)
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

; Play ambient crowd chant ONLY when DMA channel is completely idle!
sko_play_crowd_idle:
        tst.l   STE_SCRIPT_PTR
        bne.s   .pci_r
        btst    #0,$ffff8901.w
        bne.s   .pci_r
        move.w  SKO_CROWD_IDX(pc),d0
        addq.w  #1,d0
        andi.w  #3,d0
        move.w  d0,SKO_CROWD_IDX
        beq.s   .pci_c0
        cmpi.w  #1,d0
        beq.s   .pci_c1
        cmpi.w  #2,d0
        beq.s   .pci_c2
        moveq   #SKO_SFX_CROWD,d0
        bra.s   .pci_go
.pci_c0:moveq   #SKO_SFX_CHANT,d0
        bra.s   .pci_go
.pci_c1:moveq   #SKO_SFX_COMEON,d0
        bra.s   .pci_go
.pci_c2:moveq   #SKO_SFX_DRUMS,d0
.pci_go:bra.w   sko_play_sensi_sfx
.pci_r: rts

; Crowd boo on foul (intercepts $01ca9c without altering KO2 foul logic!)
sko_foul_crowd_hook:
        tst.w   -$4f32(a4)
        bne.s   .fch_r
        move.l  d0,-(sp)
        moveq   #SKO_SFX_BOO,d0
        bsr.w   sko_play_sensi_sfx
        move.l  (sp)+,d0
        jmp     $01caa2.l
.fch_r: rts

; ---------------------------------------------------------------------------
; Cycle Sensible Formation (called from 'F' key in ste_key_hook)
; Returns a3 = HUD string ptr (or 0 if neither team is Sensible Soccer)
; ---------------------------------------------------------------------------
sko_cycle_formation:
        tst.l   SKO_SENSI_A
        bne.s   .cf_has
        tst.l   SKO_SENSI_B
        bne.s   .cf_has
        suba.l  a3,a3
        rts
.cf_has:
        ; Cycle Team A if Sensi, Team B if Sensi (keep human team primary)
        move.w  SKO_ST_B+ST_FORM_IDX(pc),d0
        tst.l   SKO_SENSI_A
        beq.s   .cf_nxt
        tst.l   SKO_SENSI_B
        beq.s   .cf_a
        tst.l   -$5012+$12(a4)          ; both Sensi: prefer human Team A if J1
        beq.s   .cf_nxt
.cf_a:  move.w  SKO_ST_A+ST_FORM_IDX(pc),d0
.cf_nxt:
        addq.w  #1,d0
        cmpi.w  #3,d0
        blt.s   .cf_ok
        moveq   #0,d0
.cf_ok:
        tst.l   SKO_SENSI_A
        beq.s   .cf_sb
        move.w  d0,SKO_ST_A+ST_FORM_IDX
.cf_sb: tst.l   SKO_SENSI_B
        beq.s   .cf_str
        move.w  d0,SKO_ST_B+ST_FORM_IDX
.cf_str:
        beq.s   .cf_s0
        cmpi.w  #1,d0
        beq.s   .cf_s1
        lea     str_form_532(pc),a3
        rts
.cf_s0: lea     str_form_442(pc),a3
        rts
.cf_s1: lea     str_form_433(pc),a3
        rts

; ---------------------------------------------------------------------------
; Cursed Ball Physics Hooks ($016312, $0163b8, $0163ea)
; ---------------------------------------------------------------------------
sko_ball_spin_hook:
        tst.l   SKO_SPIN_X
        beq.s   .bsh_y
        move.l  SKO_SPIN_X(pc),d0
        add.l   d0,-$16c8(a4)
        asr.l   #4,d0
        sub.l   d0,SKO_SPIN_X
        subq.l  #1,SKO_SPIN_X
.bsh_y:
        tst.l   -$16bc(a4)
        beq.s   .bsh_no_y
        jmp     $016318.l
.bsh_no_y:
        jmp     $01632a.l

sko_ball_x_bounds:
        movem.l d2-d3,-(sp)
        move.w  -$16d4(a4),d2
        move.w  -$16d0(a4),d3
        cmpi.w  #SKO_HALF_Y,d3
        bge.s   .bx_south
        cmpi.w  #SKO_S_X0,d2
        blt.s   .bx_out_n
        cmpi.w  #SKO_S_X1,d2
        bge.s   .bx_out_n
        bra.s   .bx_in
.bx_out_n:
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
        move.w  -$16d0(a4),d3
        cmpi.w  #SKO_K_Y1,d3
        bge.w   .by_south_out
        cmpi.w  #SKO_S_Y0,d3
        bge.w   .by_in_play

        ; === NORTH (SENSIBLE SOCCER) GOAL LINE CROSSED (ball_y < 368)! ===
        cmpi.w  #SKO_S_GOAL_TOP-4,d3
        bgt.s   .by_n_chk
        clr.l   d0
        clr.l   d1
        jmp     $0166d2.l
.by_n_chk:
        cmpi.w  #3,-$16ac(a4)
        beq.w   .by_n_net
        cmpi.w  #4,-$16ac(a4)
        beq.w   .by_n_net
        cmpi.w  #2,-$16ac(a4)
        beq.w   .by_n_behind

        move.w  -$16d4(a4),d4
        move.w  -$16cc(a4),d5
        cmpi.w  #(SKO_S_GOAL_X0-4),d4
        blt.w   .by_n_miss
        cmpi.w  #(SKO_S_GOAL_X1+4),d4
        bgt.w   .by_n_miss
        cmpi.w  #(SKO_S_GOAL_BAR+6),d5
        bgt.w   .by_n_miss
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
        move.w  #3,-$16ac(a4)
        tst.w   -$4f52(a4)
        beq.s   .by_ng_snd
        eori.w  #7,-$16ac(a4)
.by_ng_snd:
        clr.l   SKO_ST_A+ST_CARR
        clr.l   SKO_ST_B+ST_CARR
        clr.w   SKO_ST_A+ST_AT_TIMER
        clr.w   SKO_ST_B+ST_AT_TIMER
        movem.l d0,-(sp)
        ; Alternate goal roar / brilliant / airhorn!
        move.w  SKO_CROWD_IDX(pc),d0
        addq.w  #1,d0
        move.w  d0,SKO_CROWD_IDX
        andi.w  #3,d0
        cmpi.w  #1,d0
        beq.s   .by_ng_br
        cmpi.w  #2,d0
        beq.s   .by_ng_hn
        moveq   #SKO_SFX_GOAL,d0
        bra.s   .by_ng_pl
.by_ng_br:
        moveq   #SKO_SFX_BRILL,d0
        bra.s   .by_ng_pl
.by_ng_hn:
        moveq   #SKO_SFX_HORN,d0
.by_ng_pl:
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
        jmp     $016404.l

; ---------------------------------------------------------------------------
; Cursed North-vs-South Polarity & Set-Piece Fixes
; ---------------------------------------------------------------------------
sko_corner_vs_gk:
        tst.w   $8(a0)
        beq.s   .cvg_a0
        cmpi.w  #SKO_HALF_Y,-$16ae(a4)
        blt.s   .cvg_cor
        bra.s   .cvg_gk
.cvg_a0:
        cmpi.w  #SKO_HALF_Y,-$16ae(a4)
        bge.s   .cvg_cor
.cvg_gk:
        jmp     $01cf98.l
.cvg_cor:
        jmp     $01cf8a.l

sko_corner_ball_x:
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
        cmpi.w  #SKO_HALF_Y,-$16ae(a4)
        bge.s   .cby_s
        jmp     $01d660.l
.cby_s: jmp     $01d668.l

sko_pen_box_check:
        move.w  -$4f2e(a4),d0
        cmpi.w  #SKO_HALF_Y,d0
        bge.s   .pbc_s
        cmpi.w  #SKO_S_PEN_Y1,d0
        bgt.s   .pbc_no
        move.w  -$4f30(a4),d0
        cmpi.w  #SKO_S_PEN_X0,d0
        blt.s   .pbc_no
        cmpi.w  #SKO_S_PEN_X1,d0
        bgt.s   .pbc_no
        jmp     $01df06.l
.pbc_s:
        cmpi.w  #$498,d0
        blt.s   .pbc_no
        move.w  -$4f30(a4),d0
        cmpi.w  #$c0,d0
        blt.s   .pbc_no
        cmpi.w  #$2d0,d0
        bgt.s   .pbc_no
        jmp     $01df06.l
.pbc_no:
        jmp     $01df26.l

sko_fk_dist_north:
        move.w  #SKO_S_Y0,d2
        tst.w   $8(a2)
        bne.s   .fdn_sub
        move.w  #SKO_K_Y1,d2
.fdn_sub:
        sub.w   -$4f2e(a4),d2
        jmp     $01df40.l

sko_fk_wall_north:
        move.w  #SKO_S_Y0,d3
        cmpi.w  #SKO_HALF_Y,-$4f2e(a4)
        jmp     $01e0d0.l

sko_ai_target_north:
        bne.s   .atn_n
        jmp     $017608.l
.atn_n: move.w  #SKO_CX,d0
        move.w  #SKO_S_Y0,d1
        jmp     $017610.l

sko_ai_shoot_north:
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
        move.w  #SKO_S_Y0+12,d1
        tst.w   $8(a0)
        beq.s   .gkr_go
        move.w  #$564,d1
.gkr_go:jmp     $01edce.l

sko_gk_gkick_ball:
        move.w  #SKO_S_Y0+36,d1
        tst.w   $8(a0)
        beq.s   .gkb_go
        move.w  #$52e,d1
.gkb_go:jmp     $01edfa.l

sko_walkout_pos:
        move.w  #4,$c(a5)
        move.w  (a3)+,d1
        addi.w  #200,d1
        move.w  (a3)+,d2
        jmp     $01f756.l

; ---------------------------------------------------------------------------
; sko_tactic_postload ($01f8ba): Flip raw zones + auto-pick Sensi formation!
; ---------------------------------------------------------------------------
sko_tactic_postload:
        ; Auto-pick Sensi formation preset (0=4-4-2, 1=4-3-3, 2=5-3-2) from raw KO2 tactic Y average!
        bsr.s   sko_detect_formation
        tst.w   $8(a1)
        beq.s   .tp_comp
        bsr.w   sko_flip_raw_zones
.tp_comp:
        bsr.w   sko_compress_north_zones
        rts

sko_detect_formation:
        movem.l d0-d4/a2/a5,-(sp)
        movea.l (a1),a5
        lea     $186(a5),a5             ; slots 1..10
        moveq   #0,d1                   ; sum of home Y (relative to own goal!)
        moveq   #9,d2
.df_lp: move.w  $48(a5),d0
        add.w   d0,d1
        lea     $186(a5),a5
        dbra    d2,.df_lp
        ; Average Y across 10 outfield players (raw KO2 scale 0..1392, mid=696):
        ; > 735 => attacking 4-3-3, < 645 => defensive 5-3-2, else balanced 4-4-2
        moveq   #0,d3                   ; default 4-4-2
        cmpi.w  #7350,d1
        bgt.s   .df_433
        cmpi.w  #6450,d1
        blt.s   .df_532
        bra.s   .df_set
.df_433:moveq   #1,d3
        bra.s   .df_set
.df_532:moveq   #2,d3
.df_set:
        lea     -$5012(a4),a2
        cmpa.l  a2,a1
        beq.s   .df_a
        move.w  d3,SKO_ST_B+ST_FORM_IDX
        bra.s   .df_ret
.df_a:  move.w  d3,SKO_ST_A+ST_FORM_IDX
.df_ret:movem.l (sp)+,d0-d4/a2/a5
        rts

sko_halftime_flip:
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
; Dual-Bank Sensible Soccer Sprite Lookup (called from ste_draw_id)
; Input: a5 = player struct, a6 = team state block (SKO_ST_A / SKO_ST_B),
;        d2.w = bank byte offset (0 = Bank B, SKO_SPR_BANK_A = Bank A)
; Output: a1 = ptr to 256B Sensible sprite slot in SKOSPR.SPR ($18A000)
; ---------------------------------------------------------------------------
sko_pick_sensi_spr:
        movem.l d0-d2,-(sp)
        move.w  $8(a5),d0
        andi.w  #7,d0
        tst.w   $14(a5)                 ; shirt #0 == GK!
        bne.s   .pss_outfield

        ; === Sensible Goalkeeper ===
        cmpa.l  ST_SLIDE_PTR(a6),a5
        bne.s   .pss_gkr
        tst.w   ST_SLIDE_TMR(a6)
        beq.s   .pss_gkr
        move.w  ST_SLIDE_KIND(a6),d1
        cmpi.w  #2,d1
        beq.s   .pss_gdr
        cmpi.w  #3,d1
        beq.s   .pss_gdl
.pss_gkr:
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
        bsr.w   .pss_run_frame
        mulu.w  #3,d0
        add.w   d1,d0
        addi.w  #SKO_SPR_GKRUN,d0
        bra.s   .pss_done

.pss_outfield:
        cmpa.l  ST_SLIDE_PTR(a6),a5
        bne.s   .pss_ko_st
        tst.w   ST_SLIDE_TMR(a6)
        beq.s   .pss_ko_st
        move.w  ST_SLIDE_KIND(a6),d1
        beq.s   .pss_sl
        addi.w  #SKO_SPR_HEADER,d0
        bra.s   .pss_done
.pss_sl:addi.w  #SKO_SPR_SLIDE,d0
        bra.s   .pss_done

.pss_ko_st:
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
        andi.l  #$ffff,d2
        add.l   d2,d0                   ; + bank offset (0 or SKO_SPR_BANK_A)
        lea     SKO_SPR_BASE.l,a1
        adda.l  d0,a1
        movem.l (sp)+,d0-d2
        rts

.pss_run_frame:
        moveq   #0,d1
        tst.w   $a(a5)
        beq.s   .prf_ret
        move.w  $10(a5),d1
        lsr.w   #4,d1
        add.w   SKO_ANIM_TICK(pc),d1
        lsr.w   #2,d1
        andi.w  #1,d1
        addq.w  #1,d1
.prf_ret:
        rts

; ---------------------------------------------------------------------------
; North 3D Sensi Goal Crossbar/Top-Net Overlay Save/Erase/Draw
; Always reads from Bank B slots 82..85 at SKO_SPR_BASE ($18A000)!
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
        lsl.w   #2,d0
        adda.w  d0,a1
        lea     1024(a1),a1
        lea     SKO_GOAL_PTRS(pc),a2
        lsl.w   #4,d3
        adda.w  d3,a2
        lea     16(a2),a2
        lea     SKO_GOAL_HS(pc),a3
        move.w  STE_BK_IDX(pc),d0
        lsl.w   #2,d0
        adda.w  d0,a3
        addq.l  #4,a3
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
        movem.l d0-d7/a0-a6,-(sp)
        move.w  #404,d1
        sub.w   STE_CUR_WY(pc),d1
        cmpi.w  #-15,d1
        blt.w   .dgo_ret
        cmpi.w  #PITCH_VIS_H,d1
        bge.w   .dgo_ret
        moveq   #16,d4
        moveq   #0,d5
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
        move.w  #600,d6
        moveq   #3,d7
.dgo_lp:
        move.w  d6,d0
        move.w  d0,d2
        andi.w  #15,d2
        lsr.w   #4,d0
        sub.w   DB_TX(a6),d0
        blt.w   .dgo_skip
        cmpi.w  #20,d0
        bge.w   .dgo_skip
        lsl.w   #3,d0
        move.w  d1,d3
        add.w   d3,d3
        add.w   0(a4,d3.w),d0
        andi.l  #$ffff,d0
        movea.l DB_START(a6),a0
        adda.l  d0,a0
        move.l  a0,(a2)+
        move.b  d4,(a3)+
        movem.l a0-a4/d6-d7,-(sp)
        movea.l a0,a4
        lea     8(a1,d5.w),a1
        lea     6(a1),a3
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
; sko_match_init: Detect 4-Mode (KO2vKO2, KO2vSensi, SensivKO2, SensivSensi)
; from $FF team tag on player 0 of Team A (-$16fa) & Team B (-$16f6)
; ---------------------------------------------------------------------------
sko_match_init:
        movem.l d0/d5-d6/a0-a1,-(sp)
        lea     SKO_ST_A(pc),a0
        lea     SKO_ST_B(pc),a1
        move.w  ST_FORM_IDX(a0),-(sp)
        bsr.w   sko_clear_state_blk
        move.w  (sp)+,ST_FORM_IDX(a0)
        lea     SKO_ST_B(pc),a0
        lea     SKO_ST_A(pc),a1
        move.w  ST_FORM_IDX(a0),-(sp)
        bsr.w   sko_clear_state_blk
        move.w  (sp)+,ST_FORM_IDX(a0)
        clr.l   SKO_SPIN_X
        move.w  #650,SKO_CROWD_TMR

        moveq   #0,d5                   ; Team A is Sensi?
        moveq   #0,d6                   ; Team B is Sensi?
        movea.l -$16fa(a4),a0
        cmpa.l  #0,a0
        beq.s   .mi_ta_ok
        cmpi.b  #$ff,$16(a0)
        bne.s   .mi_ta_ok
        moveq   #1,d5
.mi_ta_ok:
        tst.w   -$5014(a4)              ; Practice mode: Team B is always lone KO2 GK!
        bne.s   .mi_tb_ok
        movea.l -$16f6(a4),a1
        cmpa.l  #0,a1
        beq.s   .mi_tb_ok
        cmpi.b  #$ff,$16(a1)
        bne.s   .mi_tb_ok
        moveq   #1,d6
.mi_tb_ok:
        move.w  d5,d0
        add.w   d0,d0
        or.w    d6,d0
        move.w  d0,SKO_MATCH_MODE
        clr.l   SKO_SENSI_A
        clr.l   SKO_SENSI_B
        tst.w   d5
        beq.s   .mi_set_b
        move.l  -$5012(a4),SKO_SENSI_A
.mi_set_b:
        tst.w   d6
        beq.s   .mi_done
        move.l  -$4fbc(a4),SKO_SENSI_B
.mi_done:
        move.w  #1,SKO_MATCH_INIT
        movem.l (sp)+,d0/d5-d6/a0-a1
        rts

; ---------------------------------------------------------------------------
; Unified 4-Mode Team Loop Hook ($01f8d2..$01f8fb, replaces KO2 A+B loop!)
; ---------------------------------------------------------------------------
sko_teams_loop:
        tst.w   SKO_MATCH_INIT
        bne.s   .tl_init_ok
        bsr.w   sko_match_init
.tl_init_ok:
        addq.w  #1,SKO_ANIM_TICK

        ; --- Run Team A (-$5012, opp -$4fbc, radar=4, kick_off=$0) ---
        lea     -$5012(a4),a0
        lea     -$4fbc(a4),a1
        clr.w   -$14f4(a4)
        move.w  #4,-$ecc(a4)
        tst.l   SKO_SENSI_A
        beq.s   .tl_a_ko2
        lea     SKO_ST_A(pc),a6
        bsr.s   sko_run_sensi_team
        bra.s   .tl_do_b
.tl_a_ko2:
        jsr     $01f8fc.l

.tl_do_b:
        ; --- Run Team B (-$4fbc, opp -$5012, radar=2, kick_off=$64) ---
        lea     -$4fbc(a4),a0
        lea     -$5012(a4),a1
        move.w  #2,-$ecc(a4)
        move.w  #$64,-$14f4(a4)
        tst.l   SKO_SENSI_B
        beq.s   .tl_b_ko2
        lea     SKO_ST_B(pc),a6
        bra.s   sko_run_sensi_team
.tl_b_ko2:
        jmp     $01f8fc.l

sko_run_sensi_team:
        tst.w   ST_STEAL_CD(a6)
        beq.s   .rst_1
        subq.w  #1,ST_STEAL_CD(a6)
.rst_1: tst.w   ST_SLIDE_CD(a6)
        beq.s   .rst_2
        subq.w  #1,ST_SLIDE_CD(a6)
.rst_2: tst.w   ST_AI_KICK_CD(a6)
        beq.s   .rst_3
        subq.w  #1,ST_AI_KICK_CD(a6)
.rst_3:
        bsr.w   sko_update_aftertouch

        tst.w   -$f82(a4)               ; dead-ball / referee state?
        beq.s   .rst_open
        clr.l   ST_CARR(a6)
        clr.l   ST_SLIDE_PTR(a6)
        clr.w   ST_SLIDE_TMR(a6)
        clr.w   ST_FIRE_HOLD(a6)
        jmp     $01f8fc.l
.rst_open:
        movem.l d0-d7/a0-a6,-(sp)
        bsr.w   sko_sensi_tick
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; sko_update_aftertouch: Lateral Sensi banana-curl spin during 18 VBLs
; Inputs: a0 = team header, a6 = team state block
; ---------------------------------------------------------------------------
sko_update_aftertouch:
        tst.w   ST_AT_TIMER(a6)
        beq.s   .ua_ret
        subq.w  #1,ST_AT_TIMER(a6)
        movem.l d0-d4/a2,-(sp)
        move.l  $12(a0),d0
        beq.s   .ua_done
        movea.l d0,a2
        move.w  (a2),d0
        bmi.s   .ua_done
        sub.w   ST_AT_DIR(a6),d0
        andi.w  #7,d0
        beq.s   .ua_done
        cmpi.w  #4,d0
        beq.s   .ua_chip
        move.l  ST_AT_UX(a6),d1
        move.l  ST_AT_UY(a6),d2
        move.l  d2,d3
        neg.l   d3
        move.l  d1,d4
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
        movem.l (sp)+,d0-d4/a2
.ua_ret:rts

; ---------------------------------------------------------------------------
; sko_sensi_tick: Team possession, controls, AI, & GK (a0=team, a1=opp, a6=state)
; ---------------------------------------------------------------------------
sko_sensi_tick:
        ; 1. Find nearest outfield player (a3) + distance^2 (d6)
        movea.l (a0),a5
        move.l  a5,-(sp)                ; save GK ptr
        lea     $186(a5),a5
        moveq   #9,d7
        move.l  #$7fffffff,d6
        movea.l #0,a3
.st_near:
        cmpi.w  #1,$c(a5)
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

        ; 2. Update sticky possession & mutual 50/50 steal arbitration
        move.l  ST_CARR(a6),d0
        beq.s   .st_chk_claim
        movea.l d0,a2                   ; carrier ptr (preserve a6 state block!)
        tst.l   $4(a1)
        bne.s   .st_drop_carr
        cmpi.w  #14,-$16cc(a4)
        bgt.s   .st_drop_carr
        move.w  -$16d4(a4),d0
        sub.w   (a2),d0
        muls.w  d0,d0
        move.w  -$16d0(a4),d1
        sub.w   $4(a2),d1
        muls.w  d1,d1
        add.l   d1,d0
        cmpi.l  #576,d0
        bgt.s   .st_drop_carr
        move.l  a2,-(sp)
        movea.l (a1),a2
        move.l  (sp),d2                 ; carrier ptr
        moveq   #10,d7
.st_opp:tst.w   $c(a2)
        beq.s   .st_onx
        movea.l d2,a5
        move.w  (a2),d0
        sub.w   (a5),d0
        muls.w  d0,d0
        move.w  $4(a2),d1
        sub.w   $4(a5),d1
        muls.w  d1,d1
        add.l   d1,d0
        cmpi.l  #169,d0
        bge.s   .st_onx
        addq.l  #4,sp
        clr.l   ST_CARR(a6)
        clr.l   $4(a0)
        move.w  #18,ST_STEAL_CD(a6)
        bra.s   .st_chk_claim
.st_onx:lea     $186(a2),a2
        dbra    d7,.st_opp
        addq.l  #4,sp
        bra.s   .st_have_carr
.st_drop_carr:
        clr.l   ST_CARR(a6)
        clr.l   $4(a0)
.st_chk_claim:
        tst.w   ST_STEAL_CD(a6)
        bne.s   .st_have_carr
        cmpi.w  #14,-$16cc(a4)
        bgt.s   .st_have_carr
        move.l  a3,d0
        beq.s   .st_have_carr
        cmpi.l  #144,d6
        bgt.s   .st_have_carr
        move.l  a3,ST_CARR(a6)
        clr.l   $4(a1)
        movea.l ST_OTHER(a6),a2
        clr.l   ST_CARR(a2)             ; clear opposing Sensi carrier in Mode 3!
        move.l  a3,$4(a0)
        move.l  a3,-$4ef4(a4)
        movea.l a3,a5
        jsr     $01e6e6.l
        clr.l   SKO_SPIN_X
        clr.l   -$16bc(a4)
.st_have_carr:

        ; 3. Decrement slide/header timer
        tst.w   ST_SLIDE_TMR(a6)
        beq.s   .st_no_sl
        subq.w  #1,ST_SLIDE_TMR(a6)
        bne.s   .st_no_sl
        clr.l   ST_SLIDE_PTR(a6)
.st_no_sl:

        ; 4. Auto-switch active human player pointer
        tst.l   $12(a0)
        beq.s   .st_no_sw
        move.l  ST_CARR(a6),d0
        beq.s   .st_sw_near
        move.l  d0,$16(a0)
        bra.s   .st_no_sw
.st_sw_near:
        move.l  a3,d0
        beq.s   .st_no_sw
        move.l  d0,$16(a0)
.st_no_sw:

        ; 5. Update Goalkeeper (slot 0)
        movea.l (sp)+,a5
        tst.w   $c(a5)
        beq.s   .st_gk_done
        movem.l d5-d6/a0-a1/a3/a6,-(sp)
        cmpi.w  #1,$c(a5)
        bne.s   .st_gk_ko2
        bsr.w   sko_sensi_gk
        bra.s   .st_gk_rst
.st_gk_ko2:
        jsr     $01902c.l
        jsr     $01fcbe.l
.st_gk_rst:
        movem.l (sp)+,d5-d6/a0-a1/a3/a6
.st_gk_done:

        ; 6. Update all 10 outfield players (slots 1..10)
        movea.l (a0),a5
        lea     $186(a5),a5
        moveq   #1,d5
.st_plp:
        tst.w   $c(a5)
        beq.w   .st_pnx
        cmpi.w  #1,$c(a5)
        beq.s   .st_live
        movem.l d5-d6/a0-a1/a3/a5/a6,-(sp)
        jsr     $01902c.l
        jsr     $01fcbe.l
        movem.l (sp)+,d5-d6/a0-a1/a3/a5/a6
        bra.w   .st_pnx
.st_live:
        cmpa.l  ST_SLIDE_PTR(a6),a5
        bne.w   .st_chk_ctrl
        tst.w   ST_SLIDE_TMR(a6)
        beq.w   .st_chk_ctrl
        move.w  ST_SLIDE_DIR(a6),$8(a5)
        move.w  $24(a5),d0
        move.w  d0,d1
        lsr.w   #3,d1
        add.w   d1,d0
        move.w  d0,$a(a5)
        move.w  -$16d4(a4),d0
        sub.w   (a5),d0
        muls.w  d0,d0
        move.w  -$16d0(a4),d1
        sub.w   $4(a5),d1
        muls.w  d1,d1
        add.l   d1,d0
        cmpi.l  #256,d0
        bgt.s   .st_go_move
        tst.w   ST_SLIDE_KIND(a6)
        beq.s   .st_sl_steal
        move.w  ST_SLIDE_DIR(a6),d0
        move.w  #560,d1
        move.w  #80,d2
        bsr.w   sko_launch_ball
        clr.w   ST_SLIDE_TMR(a6)
        clr.l   ST_SLIDE_PTR(a6)
        bra.s   .st_go_move
.st_sl_steal:
        cmpi.w  #12,-$16cc(a4)
        bgt.s   .st_go_move
        move.w  ST_SLIDE_DIR(a6),d0
        move.w  #260,d1
        moveq   #0,d2
        bsr.w   sko_launch_ball
        move.l  a5,ST_CARR(a6)
        clr.l   $4(a1)
        movea.l ST_OTHER(a6),a2
        clr.l   ST_CARR(a2)
        move.l  a5,$4(a0)
        move.l  a5,-$4f36(a4)
        move.w  #10,ST_STEAL_CD(a6)
        bra.s   .st_go_move

.st_chk_ctrl:
        tst.l   $12(a0)
        beq.s   .st_do_ai
        cmpa.l  $16(a0),a5
        bne.s   .st_do_ai
        bsr.w   sko_sensi_human
        bra.s   .st_go_move
.st_do_ai:
        bsr.w   sko_sensi_ai
.st_go_move:
        movem.l d5-d6/a0-a1/a3/a5/a6,-(sp)
        jsr     $016954.l
        bsr.w   sko_human_clamp
        jsr     $01fcbe.l
        movem.l (sp)+,d5-d6/a0-a1/a3/a5/a6
.st_pnx:lea     $186(a5),a5
        addq.w  #1,d5
        cmpi.w  #11,d5
        blt.w   .st_plp

        ; 7. Enforce sticky-ball pocket AFTER player movement!
        move.l  ST_CARR(a6),d0
        beq.s   .st_done
        movea.l d0,a5
        move.w  $8(a5),d0
        andi.w  #7,d0
        lsl.w   #2,d0
        lea     sko_dir_vec(pc),a2
        move.w  (a2,d0.w),d1
        move.w  2(a2,d0.w),d2
        muls.w  #7,d1
        divs.w  #1000,d1
        muls.w  #7,d2
        divs.w  #1000,d2
        add.w   (a5),d1
        add.w   $4(a5),d2
        move.w  d1,-$16d4(a4)
        move.w  d2,-$16d0(a4)
        clr.w   -$16d2(a4)
        clr.w   -$16ce(a4)
        clr.l   -$16cc(a4)
        clr.l   -$16c8(a4)
        clr.l   -$16c4(a4)
        clr.l   -$16c0(a4)
.st_done:
        rts

; ---------------------------------------------------------------------------
; sko_ramp_speed: Ramp player a5 speed $a(a5) toward d0.w (max +18/VBL)
; ---------------------------------------------------------------------------
sko_ramp_speed:
        move.w  $a(a5),d1
        cmp.w   d0,d1
        bge.s   .srs_set
        addi.w  #18,d1
        cmp.w   d0,d1
        ble.s   .srs_put
.srs_set:
        move.w  d0,d1
.srs_put:
        move.w  d1,$a(a5)
        rts

; ---------------------------------------------------------------------------
; sko_sensi_human: Sticky dribble, tap-pass, hold-shot+curl, slide/header
; ---------------------------------------------------------------------------
sko_sensi_human:
        movea.l $12(a0),a2
        move.w  (a2),d6
        bpl.s   .sh_move
        clr.w   $a(a5)
        bra.s   .sh_fire
.sh_move:
        move.w  d6,$8(a5)
        move.w  $24(a5),d0
        cmpa.l  ST_CARR(a6),a5
        bne.s   .sh_spd
        move.w  d0,d1
        lsr.w   #2,d1
        sub.w   d1,d0                   ; 75% speed while carrying ball
.sh_spd:bsr.s   sko_ramp_speed
.sh_fire:
        move.w  2(a2),d4
        bmi.s   .sh_held
        move.w  ST_FIRE_HOLD(a6),d3
        beq.s   .sh_no_rel
        clr.w   ST_FIRE_HOLD(a6)
        clr.w   ST_LAST_FIRE(a6)
        cmpa.l  ST_CARR(a6),a5
        bne.s   .sh_no_rel
        move.w  ST_FIRE_DIR(a6),d0
        bpl.s   .sh_dir_ok
        move.w  $8(a5),d0
.sh_dir_ok:
        cmpi.w  #8,d3
        bge.s   .sh_shot
        bsr.w   sko_find_pass_target
        move.w  #490,d1
        moveq   #16,d2
        bsr.w   sko_launch_ball
        bra.s   .sh_kick_end
.sh_shot:
        cmpi.w  #28,d3
        ble.s   .sh_sc
        moveq   #28,d3
.sh_sc: move.w  d3,d1
        mulu.w  #20,d1
        addi.w  #480,d1
        move.w  d3,d2
        lsl.w   #2,d2
        addi.w  #28,d2
        bsr.w   sko_launch_ball
        move.w  #18,ST_AT_TIMER(a6)
        move.w  d0,ST_AT_DIR(a6)
.sh_kick_end:
        clr.l   ST_CARR(a6)
        clr.l   $4(a0)
        move.w  #10,ST_STEAL_CD(a6)
.sh_no_rel:
        clr.w   ST_LAST_FIRE(a6)
        rts
.sh_held:
        cmpa.l  ST_CARR(a6),a5
        bne.s   .sh_no_ball_fire
        tst.w   ST_FIRE_HOLD(a6)
        bne.s   .sh_inc
        move.w  $8(a5),ST_FIRE_DIR(a6)
.sh_inc:addq.w  #1,ST_FIRE_HOLD(a6)
        move.w  #1,ST_LAST_FIRE(a6)
        rts
.sh_no_ball_fire:
        tst.w   ST_LAST_FIRE(a6)
        bne.s   .sh_ret
        move.w  #1,ST_LAST_FIRE(a6)
        tst.l   ST_SLIDE_PTR(a6)
        bne.s   .sh_ret
        move.l  a5,ST_SLIDE_PTR(a6)
        move.w  $8(a5),ST_SLIDE_DIR(a6)
        cmpi.w  #10,-$16cc(a4)
        bge.s   .sh_hdr
        clr.w   ST_SLIDE_KIND(a6)
        move.w  #14,ST_SLIDE_TMR(a6)
        rts
.sh_hdr:move.w  #1,ST_SLIDE_KIND(a6)
        move.w  #10,ST_SLIDE_TMR(a6)
.sh_ret:rts

; ---------------------------------------------------------------------------
; sko_sensi_ai: Dynamic 4-4-2 / 4-3-3 / 5-3-2 formation, pressing & curl AI
; ---------------------------------------------------------------------------
sko_sensi_ai:
        cmpa.l  ST_CARR(a6),a5
        bne.w   .ai_off_ball

        tst.w   ST_AI_KICK_CD(a6)
        bne.w   .ai_dribble
        move.w  #SKO_CX,d0
        move.w  #SKO_S_Y0,d1
        move.l  #30625,d4
        tst.w   $8(a0)
        bne.s   .ai_g_ok
        move.w  #SKO_K_Y1,d1
        move.l  #57600,d4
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
        move.w  #SKO_CX-24,d0
        cmpi.w  #SKO_CX,(a5)
        bge.s   .ai_sc2
        move.w  #SKO_CX+24,d0
.ai_sc2:move.w  #SKO_S_Y0,d1
        tst.w   $8(a0)
        bne.s   .ai_sc3
        move.w  #SKO_K_Y1,d1
.ai_sc3:bsr.w   sko_aim_dir
        move.w  #740,d1
        moveq   #48,d2
        bsr.w   sko_launch_ball
        move.l  #$3000,SKO_SPIN_X
        cmpi.w  #SKO_CX,(a5)
        blt.s   .ai_sp_ok
        neg.l   SKO_SPIN_X
.ai_sp_ok:
        clr.l   ST_CARR(a6)
        clr.l   $4(a0)
        move.w  #12,ST_STEAL_CD(a6)
        move.w  #18,ST_AI_KICK_CD(a6)
        rts

.ai_chk_press:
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
        cmpi.l  #1764,d0
        bgt.s   .ai_pnx
        move.w  $8(a5),d0
        bsr.w   sko_find_pass_target
        move.w  #490,d1
        moveq   #12,d2
        bsr.w   sko_launch_ball
        clr.l   ST_CARR(a6)
        clr.l   $4(a0)
        move.w  #10,ST_STEAL_CD(a6)
        move.w  #14,ST_AI_KICK_CD(a6)
        rts
.ai_pnx:lea     $186(a2),a2
        dbra    d7,.ai_pr

.ai_dribble:
        move.w  #SKO_CX,d0
        move.w  #SKO_S_Y0+40,d1
        tst.w   $8(a0)
        bne.s   .ai_drg
        move.w  #SKO_K_Y1-60,d1
.ai_drg:bsr.w   sko_aim_dir
        move.w  d0,$8(a5)
        move.w  $24(a5),d0
        move.w  d0,d1
        lsr.w   #2,d1
        sub.w   d1,d0                   ; 75% speed while dribbling
        bra.w   sko_ramp_speed

.ai_off_ball:
        cmpa.l  a3,a5
        bne.s   .ai_form
        move.w  -$16d4(a4),d0
        move.w  -$16d0(a4),d1
        bsr.w   sko_aim_dir
        move.w  d0,$8(a5)
        move.w  $24(a5),d0
        move.w  d0,d1
        lsr.w   #3,d1
        sub.w   d1,d0                   ; 87.5% speed while pressing ball
        bsr.w   sko_ramp_speed
        tst.l   $4(a1)
        beq.w   .ai_ret
        tst.l   ST_SLIDE_PTR(a6)
        bne.w   .ai_ret
        tst.w   ST_SLIDE_CD(a6)
        bne.w   .ai_ret
        cmpi.l  #484,d6                 ; 22 px slide trigger
        bgt.w   .ai_ret
        move.l  a5,ST_SLIDE_PTR(a6)
        move.w  $8(a5),ST_SLIDE_DIR(a6)
        clr.w   ST_SLIDE_KIND(a6)
        move.w  #12,ST_SLIDE_TMR(a6)
        move.w  #130,ST_SLIDE_CD(a6)    ; ~2.6s cooldown
        rts

.ai_form:
        ; Select dynamic formation table (0=4-4-2, 1=4-3-3, 2=5-3-2)
        move.w  ST_FORM_IDX(a6),d0
        cmpi.w  #3,d0
        bcs.s   .ai_fidx_ok
        moveq   #0,d0
.ai_fidx_ok:
        lsl.w   #2,d0
        lea     sko_form_tbls(pc),a2
        movea.l 0(a2,d0.w),a2
        move.w  d5,d0
        subq.w  #1,d0
        lsl.w   #2,d0
        move.w  (a2,d0.w),d2
        move.w  2(a2,d0.w),d3
        tst.w   $8(a0)
        beq.s   .ai_f_sh
        move.w  #SKO_K_Y1,d4
        sub.w   d3,d4
        move.w  d4,d3
        cmpi.w  #SKO_HALF_Y,d3
        bge.s   .ai_f_sh
        mulu.w  #121,d3
        lsr.l   #8,d3
        addi.w  #SKO_S_Y0,d3
.ai_f_sh:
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
        clr.w   $a(a5)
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
        move.w  $24(a5),d0
        move.w  d0,d1
        lsr.w   #2,d1
        sub.w   d1,d0                   ; 75% jogging speed for formation shape
        bsr.w   sko_ramp_speed
.ai_ret:rts

; ---------------------------------------------------------------------------
; sko_sensi_gk: Sensible GK guarding narrow North (424..488) or wide South (408..504)!
; ---------------------------------------------------------------------------
sko_sensi_gk:
        tst.w   $8(a0)
        bne.s   .gk_south
        move.w  #SKO_S_Y0+10,d3
        move.w  #SKO_S_GOAL_X0+4,d4
        move.w  #SKO_S_GOAL_X1-4,d7
        bra.s   .gk_pos
.gk_south:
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
        move.w  -$16d4(a4),d0
        sub.w   (a5),d0
        muls.w  d0,d0
        move.w  -$16d0(a4),d1
        sub.w   $4(a5),d1
        muls.w  d1,d1
        add.l   d1,d0
        cmpi.l  #324,d0
        bgt.s   .gk_move
        cmpi.w  #24,-$16cc(a4)
        bgt.s   .gk_move
        tst.w   ST_AI_KICK_CD(a6)
        bne.s   .gk_move
        move.w  #0,d0
        tst.w   $8(a0)
        bne.s   .gk_clr
        move.w  #4,d0
.gk_clr:move.w  #720,d1
        moveq   #56,d2
        bsr.w   sko_launch_ball
        moveq   #SKO_SFX_SAVE,d0
        bsr.w   sko_play_sensi_sfx
        move.l  a5,ST_SLIDE_PTR(a6)
        move.w  #14,ST_SLIDE_TMR(a6)
        move.w  #2,ST_SLIDE_KIND(a6)
        move.w  -$16d4(a4),d0
        cmp.w   (a5),d0
        bge.s   .gk_dset
        move.w  #3,ST_SLIDE_KIND(a6)
.gk_dset:
        move.w  #24,ST_AI_KICK_CD(a6)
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
        move.w  #4,$8(a5)
        tst.w   $8(a0)
        beq.s   .gk_draw
        clr.w   $8(a5)
        bra.s   .gk_draw
.gk_run:
        move.w  d2,d0
        move.w  d3,d1
        bsr.w   sko_aim_dir
        move.w  d0,$8(a5)
        move.w  $24(a5),$a(a5)
.gk_draw:
        movem.l a0-a1/a5/a6,-(sp)
        jsr     $016954.l
        bsr.w   sko_human_clamp
        jsr     $01fcbe.l
        movem.l (sp)+,a0-a1/a5/a6
        rts

; ---------------------------------------------------------------------------
; Utility Helpers: sko_aim_dir, sko_find_pass_target, sko_launch_ball
; ---------------------------------------------------------------------------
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
        moveq   #0,d0
        tst.w   d1
        ble.s   .ad_done
        moveq   #4,d0
        bra.s   .ad_done
.ad_notns:
        asr.w   #1,d2
        asl.w   #1,d3
        cmp.w   d2,d3
        bge.s   .ad_diag
        tst.w   d0
        blt.s   .ad_wl_ew
        moveq   #2,d0
        bra.s   .ad_done
.ad_wl_ew:
        moveq   #6,d0
        bra.s   .ad_done
.ad_diag:
        tst.w   d0
        blt.s   .ad_wl
        moveq   #1,d0
        tst.w   d1
        ble.s   .ad_done
        moveq   #3,d0
        bra.s   .ad_done
.ad_wl: moveq   #7,d0
        tst.w   d1
        ble.s   .ad_done
        moveq   #5,d0
.ad_done:
        movem.l (sp)+,d2-d3
        rts

sko_find_pass_target:
        movem.l d1-d7/a2,-(sp)
        move.w  d0,d6
        move.l  #$7fffffff,d5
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
        cmpi.l  #1600,d0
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

sko_launch_ball:
        movem.l d0-d3/a2,-(sp)
        andi.w  #7,d0
        lsl.w   #2,d0
        lea     sko_dir_vec(pc),a2
        move.w  (a2,d0.w),d3
        muls.w  d1,d3
        asr.l   #1,d3
        move.l  d3,-$16c8(a4)
        move.l  d3,ST_AT_UX(a6)
        move.w  2(a2,d0.w),d3
        muls.w  d1,d3
        asr.l   #1,d3
        move.l  d3,-$16c4(a4)
        move.l  d3,ST_AT_UY(a6)
        ext.l   d2
        lsl.l   #8,d2
        lsl.l   #2,d2
        move.l  d2,-$16c0(a4)
        clr.l   SKO_SPIN_X
        clr.l   -$16bc(a4)
        move.l  a5,-$4ef4(a4)
        jsr     $01e6e6.l
        moveq   #SKO_SFX_KICK,d0
        bsr.w   sko_play_sensi_sfx
        movem.l (sp)+,d0-d3/a2
        rts

; ===========================================================================
; Sensible Kick Off Meta-Game Overhaul (Ported from Brutal Kick Off)
;   - Single Game: BRIGHTON & HOVE (KO2) vs SENSIBLE XI (Sensi)
;   - League / Cup / Int. Friendly (4 KO2 + 4 Sensi Classics):
;       0: BRIGHTON       (KO2, Blue & White stripes)
;       1: ENGLAND        (KO2, int1.sqd)
;       2: ITALY          (KO2, int5.sqd)
;       3: GERMANY        (KO2, int4.sqd)
;       4: SENSIBLE XI    (Sensi id=0, Yellow / Blue)
;       5: AC MILAN 92    (Sensi id=1, Red / Black stripes)
;       6: BARCELONA 92   (Sensi id=2, Blue / Red stripes)
;       7: MAN UTD 92     (Sensi id=3, Red / White)
;   - Authentic Sensi & Brighton player names via $014b80 hook
;   - Practice team selector (KICK OFF 2 vs SENSIBLE SOCCER)
; ===========================================================================

str_sko_bri_full:       dc.b    "BRIGHTON & HOVE",0
str_sko_bri_short:      dc.b    "BRIGHTON",0
str_sko_sxi:            dc.b    "SENSIBLE XI",0
str_sko_mil:            dc.b    "AC MILAN 92",0
str_sko_bar:            dc.b    "BARCELONA 92",0
str_sko_mun:            dc.b    "MAN UTD 92",0
str_prac_ko2:           dc.b    "KICK OFF 2",0
str_prac_sensi:         dc.b    "SENSIBLE SOCCER",0
                        even

; Name index rosters (13 entries: 11 starters + 2 subs)
sko_roster_sxi: dc.b    0,1,2,3,4,5,6,7,8,9,10,11,12,0
sko_roster_mil: dc.b    13,14,15,16,17,18,19,20,21,22,23,24,25,0
sko_roster_bar: dc.b    26,27,28,29,30,31,32,33,34,35,36,37,38,0
sko_roster_mun: dc.b    39,40,41,42,43,44,45,46,47,48,49,50,51,0
                even

sko_sensi_names:
        dc.l    ssn_0,ssn_1,ssn_2,ssn_3,ssn_4,ssn_5,ssn_6,ssn_7,ssn_8,ssn_9,ssn_10,ssn_11,ssn_12
        dc.l    ssn_13,ssn_14,ssn_15,ssn_16,ssn_17,ssn_18,ssn_19,ssn_20,ssn_21,ssn_22,ssn_23,ssn_24,ssn_25
        dc.l    ssn_26,ssn_27,ssn_28,ssn_29,ssn_30,ssn_31,ssn_32,ssn_33,ssn_34,ssn_35,ssn_36,ssn_37,ssn_38
        dc.l    ssn_39,ssn_40,ssn_41,ssn_42,ssn_43,ssn_44,ssn_45,ssn_46,ssn_47,ssn_48,ssn_49,ssn_50,ssn_51
ssn_0:  dc.b    "J.Hare",0
ssn_1:  dc.b    "C.Yates",0
ssn_2:  dc.b    "S.Stooke",0
ssn_3:  dc.b    "R.Joseph",0
ssn_4:  dc.b    "J.Kemp",0
ssn_5:  dc.b    "C.Chapman",0
ssn_6:  dc.b    "D.Korn",0
ssn_7:  dc.b    "M.Stokes",0
ssn_8:  dc.b    "S.Mills",0
ssn_9:  dc.b    "T.Samson",0
ssn_10: dc.b    "M.Wright",0
ssn_11: dc.b    "P.Jones",0
ssn_12: dc.b    "A.Clark",0
ssn_13: dc.b    "S.Rossi",0
ssn_14: dc.b    "M.Tassotti",0
ssn_15: dc.b    "F.Baresi",0
ssn_16: dc.b    "A.Costacurta",0
ssn_17: dc.b    "P.Maldini",0
ssn_18: dc.b    "R.Donadoni",0
ssn_19: dc.b    "D.Albertini",0
ssn_20: dc.b    "F.Rijkaard",0
ssn_21: dc.b    "R.Gullit",0
ssn_22: dc.b    "M.van Basten",0
ssn_23: dc.b    "J.P.Papin",0
ssn_24: dc.b    "A.Evani",0
ssn_25: dc.b    "D.Massaro",0
ssn_26: dc.b    "A.Zubizarreta",0
ssn_27: dc.b    "A.Ferrer",0
ssn_28: dc.b    "R.Koeman",0
ssn_29: dc.b    "Nando",0
ssn_30: dc.b    "J.Rodriguez",0
ssn_31: dc.b    "J.M.Bakero",0
ssn_32: dc.b    "P.Guardiola",0
ssn_33: dc.b    "E.Sacristan",0
ssn_34: dc.b    "M.Laudrup",0
ssn_35: dc.b    "H.Stoichkov",0
ssn_36: dc.b    "J.Salinas",0
ssn_37: dc.b    "T.Begiristain",0
ssn_38: dc.b    "J.Goikoetxea",0
ssn_39: dc.b    "P.Schmeichel",0
ssn_40: dc.b    "P.Parker",0
ssn_41: dc.b    "S.Bruce",0
ssn_42: dc.b    "G.Pallister",0
ssn_43: dc.b    "D.Irwin",0
ssn_44: dc.b    "A.Kanchelskis",0
ssn_45: dc.b    "P.Ince",0
ssn_46: dc.b    "B.Robson",0
ssn_47: dc.b    "R.Giggs",0
ssn_48: dc.b    "M.Hughes",0
ssn_49: dc.b    "B.McClair",0
ssn_50: dc.b    "L.Sharpe",0
ssn_51: dc.b    "E.Cantona",0
        even

sko_ko2_names:
        dc.l    skn_0,skn_1,skn_2,skn_3,skn_4,skn_5,skn_6,skn_7,skn_8,skn_9,skn_10,skn_11,skn_12
skn_0:  dc.b    "P.Keeley",0
skn_1:  dc.b    "G.Chivers",0
skn_2:  dc.b    "I.Chapman",0
skn_3:  dc.b    "S.Gatting",0
skn_4:  dc.b    "N.Bissett",0
skn_5:  dc.b    "M.Barham",0
skn_6:  dc.b    "R.Wilkins",0
skn_7:  dc.b    "J.Byrne",0
skn_8:  dc.b    "G.Nelson",0
skn_9:  dc.b    "K.Bremner",0
skn_10: dc.b    "M.Small",0
skn_11: dc.b    "R.Codner",0
skn_12: dc.b    "D.Dublin",0
        even

; ---------------------------------------------------------------------------
; sko_on_match_start ($0160c8): Reset active match-mode state on match entry
; ---------------------------------------------------------------------------
sko_on_match_start:
        clr.w   SKO_MATCH_INIT
        clr.w   SKO_MATCH_MODE
        clr.l   SKO_SENSI_A
        clr.l   SKO_SENSI_B
        movem.l d2-d7/a0-a6,-(sp)
        move.l  a0,-$16fa(a4)
        jmp     $0160d0.l

; ---------------------------------------------------------------------------
; sko_get_player_name ($014b80): Custom Sensi ($FF) & Brighton ($FE) names
; ---------------------------------------------------------------------------
sko_get_player_name:
        movem.l d0-d7/a0-a2,-(sp)
        move.b  (a5),d1
        cmpi.b  #$ff,d1
        beq.s   .gpn_sensi
        cmpi.b  #$fe,d1
        beq.s   .gpn_ko2
        move.l  (a5),d0
        jmp     $014b86.l
.gpn_sensi:
        moveq   #0,d0
        move.b  3(a5),d0
        cmpi.w  #52,d0
        bcs.s   .gpn_s_ok
        moveq   #0,d0
.gpn_s_ok:
        lsl.w   #2,d0
        lea     sko_sensi_names(pc),a0
        movea.l 0(a0,d0.w),a0
        bra.s   .gpn_cp
.gpn_ko2:
        moveq   #0,d0
        move.b  3(a5),d0
        cmpi.w  #13,d0
        bcs.s   .gpn_k_ok
        moveq   #0,d0
.gpn_k_ok:
        lsl.w   #2,d0
        lea     sko_ko2_names(pc),a0
        movea.l 0(a0,d0.w),a0
.gpn_cp:lea     -$32b4(a4),a3
        movea.l a3,a1
.gpn_cl:move.b  (a0)+,(a1)+
        bne.s   .gpn_cl
        movem.l (sp)+,d0-d7/a0-a2
        rts

; ---------------------------------------------------------------------------
; sko_init_all_teams ($010114): Single Game + 4 KO2 / 4 Sensi Classics roster
; ---------------------------------------------------------------------------
sko_init_all_teams:
        jsr     $010a2e.l
        movem.l d0-d7/a0-a6,-(sp)

        ; 1. Single Game defaults: Team A = BRIGHTON & HOVE (KO2), Team B = SENSIBLE XI (Sensi)
        lea     -$4c94(a4),a0
        lea     str_sko_bri_full(pc),a1
        bsr.w   sko_apply_ko2_brighton

        lea     -$4876(a4),a0
        lea     str_sko_sxi(pc),a1
        lea     sko_roster_sxi(pc),a2
        moveq   #0,d0                   ; team_id 0
        moveq   #0,d1                   ; solid shirt
        moveq   #5,d2                   ; yellow primary
        moveq   #1,d3                   ; blue secondary
        bsr.w   sko_apply_sensi_team

        ; 2. League / Cup / Int. Friendly 8-team array at -$4450(a4), stride $41e
        movea.l -$4450(a4),a6
        cmpa.l  #0,a6
        beq.w   .iat_done

        ; Preserve ENGLAND (0->1) and ITALY (4->2); Slot 3 = GERMANY untouched!
        movea.l a6,a0
        lea     (1*$41e)(a6),a1
        move.w  #($41e/2-1),d0
.iat_en:move.w  (a0)+,(a1)+
        dbra    d0,.iat_en

        lea     (4*$41e)(a6),a0
        lea     (2*$41e)(a6),a1
        move.w  #($41e/2-1),d0
.iat_it:move.w  (a0)+,(a1)+
        dbra    d0,.iat_it

        ; Slot 0: BRIGHTON (KO2)
        movea.l a6,a0
        lea     str_sko_bri_short(pc),a1
        bsr.w   sko_apply_ko2_brighton

        ; Slot 4: SENSIBLE XI (Sensi id=0, Yellow/Blue)
        lea     (4*$41e)(a6),a0
        lea     str_sko_sxi(pc),a1
        lea     sko_roster_sxi(pc),a2
        moveq   #0,d0
        moveq   #0,d1
        moveq   #5,d2
        moveq   #1,d3
        bsr.w   sko_apply_sensi_team

        ; Slot 5: AC MILAN 92 (Sensi id=1, Red/Black vertical stripes)
        lea     (5*$41e)(a6),a0
        lea     str_sko_mil(pc),a1
        lea     sko_roster_mil(pc),a2
        moveq   #1,d0
        moveq   #1,d1
        moveq   #10,d2
        moveq   #0,d3
        bsr.w   sko_apply_sensi_team

        ; Slot 6: BARCELONA 92 (Sensi id=2, Blue/Red vertical stripes)
        lea     (6*$41e)(a6),a0
        lea     str_sko_bar(pc),a1
        lea     sko_roster_bar(pc),a2
        moveq   #2,d0
        moveq   #1,d1
        moveq   #1,d2
        moveq   #10,d3
        bsr.w   sko_apply_sensi_team

        ; Slot 7: MAN UTD 92 (Sensi id=3, Red/White)
        lea     (7*$41e)(a6),a0
        lea     str_sko_mun(pc),a1
        lea     sko_roster_mun(pc),a2
        moveq   #3,d0
        moveq   #0,d1
        moveq   #10,d2
        moveq   #4,d3
        bsr.w   sko_apply_sensi_team

.iat_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; sko_protect_options_team ($0105f0): Preserve Brighton/Sensible XI on reload
; ---------------------------------------------------------------------------
sko_protect_options_team:
        movea.l a2,a3
        move.w  d7,d0
        jsr     $014ebe.l
        jsr     -$7ff2(a4)
        movem.l d0-d3/a0-a2,-(sp)
        lea     -$4c94(a4),a0
        cmpa.l  a0,a2
        bne.s   .pot_b
        lea     str_sko_bri_full(pc),a1
        bsr.w   sko_apply_ko2_brighton
        bra.s   .pot_r
.pot_b: lea     -$4876(a4),a0
        cmpa.l  a0,a2
        bne.s   .pot_r
        lea     str_sko_sxi(pc),a1
        lea     sko_roster_sxi(pc),a2
        moveq   #0,d0
        moveq   #0,d1
        moveq   #5,d2
        moveq   #1,d3
        bsr.w   sko_apply_sensi_team
.pot_r: movem.l (sp)+,d0-d3/a0-a2
        jmp     $0105fc.l

sko_copy_team_name:
        movem.l d0/a0-a1,-(sp)
        moveq   #19,d0
.ctn_z: clr.b   0(a0,d0.w)
        dbra    d0,.ctn_z
        moveq   #18,d0
.ctn_c: move.b  (a1)+,d1
        beq.s   .ctn_r
        move.b  d1,(a0)+
        dbra    d0,.ctn_c
.ctn_r: movem.l (sp)+,d0/a0-a1
        rts

sko_apply_ko2_brighton:
        movem.l d0-d3/a0-a3,-(sp)
        bsr.s   sko_copy_team_name
        move.w  #1,$418(a0)
        move.w  #1,$41a(a0)
        move.w  #4,$41c(a0)
        move.w  $14(a0),d2
        ble.s   .akb_r
        subq.w  #1,d2
        lea     $16(a0),a3
.akb_lp:moveq   #0,d0
        move.b  $15(a3),d0
        andi.w  #$0f,d0
        bsr.w   sko_shirt_to_idx
        ori.l   #$fe000000,d0
        move.l  d0,(a3)
        lea     $2a(a3),a3
        dbra    d2,.akb_lp
.akb_r: movem.l (sp)+,d0-d3/a0-a3
        rts

sko_apply_sensi_team:
        movem.l d0-d5/a0-a3,-(sp)
        bsr.s   sko_copy_team_name
        move.w  d1,$418(a0)
        move.w  d2,$41a(a0)
        move.w  d3,$41c(a0)
        move.b  d0,d4
        move.w  $14(a0),d5
        ble.s   .ast_r
        subq.w  #1,d5
        lea     $16(a0),a3
.ast_lp:moveq   #0,d0
        move.b  $15(a3),d0
        andi.w  #$0f,d0
        bsr.s   sko_shirt_to_idx
        moveq   #0,d1
        move.b  0(a2,d0.w),d1
        move.l  #$ff000000,d0
        moveq   #0,d2
        move.b  d4,d2
        swap    d2
        or.l    d2,d0
        or.l    d1,d0
        move.l  d0,(a3)
        lea     $2a(a3),a3
        dbra    d5,.ast_lp
.ast_r: movem.l (sp)+,d0-d5/a0-a3
        rts

sko_shirt_to_idx:
        cmpi.w  #1,d0
        blt.s   .s2i_0
        cmpi.w  #11,d0
        ble.s   .s2i_sub
        cmpi.w  #12,d0
        beq.s   .s2i_11
        cmpi.w  #14,d0
        beq.s   .s2i_12
.s2i_0: moveq   #0,d0
        rts
.s2i_sub:
        subq.w  #1,d0
        rts
.s2i_11:moveq   #11,d0
        rts
.s2i_12:moveq   #12,d0
        rts

; ---------------------------------------------------------------------------
; sko_practice_menu ($01063c): Choose KICK OFF 2 or SENSIBLE SOCCER Practice!
; ---------------------------------------------------------------------------
sko_practice_menu:
        lea     -$7e06(a4),a2
        jsr     $01408c.l
        moveq   #11,d0
        lea     str_prac_ko2(pc),a3
        bsr.s   .pm_btn
        moveq   #12,d0
        lea     str_prac_sensi(pc),a3
        bsr.s   .pm_btn
        moveq   #21,d0
        lea     str_sko_bri_short(pc),a3
        bsr.s   .pm_btn
        moveq   #22,d0
        lea     str_sko_sxi(pc),a3
        bsr.s   .pm_btn
        moveq   #11,d0
        add.w   SKO_PRAC_SENSI(pc),d0
        moveq   #11,d1
        moveq   #1,d2
        moveq   #12,d3
        jsr     $012688.l
        subi.w  #11,d0
        andi.w  #1,d0
        move.w  d0,SKO_PRAC_SENSI
        lea     -$7e06(a4),a2
        jsr     $01408c.l
        jmp     $010644.l
.pm_btn:jsr     $0142c4.l
        jsr     $01444e.l
        jmp     $013e94.l

; ---------------------------------------------------------------------------
; sko_practice_teams ($0106c2): Swap Team A/B when practicing as Sensi!
; ---------------------------------------------------------------------------
sko_practice_teams:
        tst.w   SKO_PRAC_SENSI
        beq.s   .pt_ko2
        lea     -$4c94+$406(a4),a2
        lea     -$4876+$406(a4),a3
        moveq   #8,d0
.pt_cp: move.w  (a2)+,(a3)+
        dbra    d0,.pt_cp
        lea     -$4876(a4),a0           ; Team A = SENSIBLE XI (Mode 2!)
        lea     -$4c94(a4),a1           ; Team B = BRIGHTON (lone GK!)
        jmp     $0106ca.l
.pt_ko2:lea     -$4c94(a4),a0
        lea     -$4876(a4),a1
        jmp     $0106ca.l
