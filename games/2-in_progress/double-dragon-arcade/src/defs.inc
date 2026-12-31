; ============================================================================
; Double Dragon Arcade (Native 68k Atari STE) — Shared Constants & Structs
; ============================================================================

; --- Atari STE Hardware Registers ---
HW_JAG_BTN      equ     $ffff9200       ; word read only on STE
HW_JAG_DIR      equ     $ffff9202       ; word read/write only
HW_PAL          equ     $ffff8240
HW_SCR_HI       equ     $ffff8201
HW_SCR_MID      equ     $ffff8203
HW_SCR_LO       equ     $ffff820d
HW_VCNT_HI      equ     $ffff8205
HW_VCNT_MID     equ     $ffff8207
HW_VCNT_LO      equ     $ffff8209
HW_LINEWID      equ     $ffff820f
HW_HSCROLL      equ     $ffff8265
HW_SHIFTMD      equ     $ffff8260
HW_SYNCMODE     equ     $ffff820a

BLT_SXINC       equ     $ffff8a20
BLT_SYINC       equ     $ffff8a22
BLT_SADDR       equ     $ffff8a24
BLT_EM1         equ     $ffff8a28
BLT_EM2         equ     $ffff8a2a
BLT_EM3         equ     $ffff8a2c
BLT_DXINC       equ     $ffff8a2e
BLT_DYINC       equ     $ffff8a30
BLT_DADDR       equ     $ffff8a32
BLT_XCNT        equ     $ffff8a36
BLT_YCNT        equ     $ffff8a38
BLT_HOP         equ     $ffff8a3a
BLT_OP          equ     $ffff8a3b
BLT_CTRL        equ     $ffff8a3c
BLT_SKEW        equ     $ffff8a3d

MFP_IERA        equ     $fffffa07
MFP_IERB        equ     $fffffa09
MFP_IPRA        equ     $fffffa0b
MFP_IPRB        equ     $fffffa0d
MFP_ISRA        equ     $fffffa0f
MFP_ISRB        equ     $fffffa11
MFP_IMRA        equ     $fffffa13
MFP_IMRB        equ     $fffffa15
MFP_TBCR        equ     $fffffa1b
MFP_TBDR        equ     $fffffa21

; --- Screen / Torus-Linear Buffer Geometry ---
HUD_H           equ     16              ; Transparent Top HUD (0..15) & Bottom HUD (184..199)
HUD_BYTES       equ     HUD_H*160       ; 2,560 B (4-plane)
HUD_MASK_BYTES  equ     HUD_H*40        ; 640 B (1-plane opaque mask)
PLAY_W          equ     320
PLAY_H          equ     200             ; Full 320x200 playfield — ZERO black bars!
HW_STRIDE       equ     176             ; 22 words/plane = 352 px
HW_LINES        equ     272             ; 8 top slack + 256 full map + 8 bot slack
HW_TOP_SLACK    equ     8
HW_TOP_OFF      equ     HW_TOP_SLACK*HW_STRIDE ; 1,408 B
HW_BUF_BYTES    equ     HW_STRIDE*HW_LINES     ; 47,872 B
SAVE_SIZE       equ     24576           ; 24 KB dirty-rect save pool / buffer (sprites + 2 HUD strips)
DIRTY_MAX       equ     48              ; max sprites saved per frame
SPRQ_MAX        equ     24              ; max queued sprites per frame

; --- Gameplay Mode ---
MODE_TITLE      equ     0
MODE_PLAY       equ     1
MODE_CLEAR      equ     2
MODE_GAMEOVER   equ     3
MODE_INTRO      equ     4

; --- Framed Arcade Center Banner (160x32 opaque, <=352 words skewed = <=0.352 ms!) ---
BANNER_W_WORDS  equ     10
BANNER_H        equ     32
BANNER_BYTES    equ     BANNER_W_WORDS*8*BANNER_H
BANNER_NONE     equ     0
BANNER_MISSION1 equ     1
BANNER_CLEAR    equ     2
BANNER_GAMEOVER equ     3
BANNER_MISSION2 equ     4
BANNER_MISSION3 equ     5

; --- Input Bits ---
DIR_UP          equ     0
DIR_DOWN        equ     1
DIR_LEFT        equ     2
DIR_RIGHT       equ     3

BTN_PUNCH       equ     0               ; Z / Jag C / ST Fire
BTN_JUMP        equ     1               ; X / Jag B
BTN_KICK        equ     2               ; C / Jag A
BTN_START       equ     3               ; Space / 1 / Jag Option
BTN_PAUSE       equ     4               ; P / Jag Pause
BTN_QUIT        equ     5               ; Esc
BTN_COIN        equ     6               ; 5 = Insert Coin
BTN_CHEAT_P1    equ     7               ; F1 = Temp playtest cheat (+1 P1 life & full HP)

PL_BLOCK_LONGS  equ     19              ; 76 bytes per player context block (p1_* / p2_*)

; --- Arcade 3D Collision Prism Struct (16 bytes, 21j-4.23 $4780-$77FF) ---
PR_X0S          equ     0               ; .w (pre-sheared x0)
PR_X1S          equ     2               ; .w (pre-sheared x0 + dx)
PR_Y0           equ     4               ; .w (depth min, north/back = +Y)
PR_Y1           equ     6               ; .w (depth max)
PR_Z0           equ     8               ; .w (elevation min, up = +Z)
PR_Z1           equ     10              ; .w (elevation max = walkable top)
PR_SH           equ     12              ; .b (0: x-y, 1: x+y, 2: x)
PR_TYPE         equ     13              ; .b (0=solid,1=lad,2=fence,3=cliff,4=pit,5=river,9=conv,10=box,15=top)
PR_FACES        equ     14              ; .b (bit0=top,1=left,2=back,3=right,4=front,5=bot)
PR_SIZE         equ     16

; --- Playable Street Bounds (Mission 1 arcade coordinates) ---
MAP_W_PX        equ     1280            ; 80 tiles x 16
CAM_Y_FIXED     equ     48              ; initial Y showing MATIN sign + full street
CAM_Y_MAX       equ     56              ; 256 - 200 = 56 px vertical scroll range!
WALK_MIN_X      equ     20
WALK_MAX_X      equ     1258
WALK_MIN_Y      equ     180
WALK_MAX_Y      equ     248

; --- Billy Lee States ---
PST_IDLE        equ     0
PST_WALK        equ     1
PST_PUNCH       equ     2
PST_KICK        equ     3
PST_ELBOW       equ     4
PST_JUMP        equ     5
PST_JUMPKICK    equ     6
PST_GRAB        equ     7               ; Hair-grab lock hold!
PST_KNEE        equ     8               ; Knee bash in lock
PST_THROW       equ     9               ; Shoulder throw
PST_HURT        equ     10
PST_KNOCKBACK   equ     11
PST_LYING       equ     12
PST_GETUP       equ     13
PST_HEADBUTT    equ     14
PST_CLIMB       equ     15
PST_LIFT        equ     16
PST_TOSS        equ     17
PST_PICKUP      equ     18              ; 8-tick kneel crouch pickup (f16) for Bat/Whip/Knife

; --- Weapons ---
WPN_NONE        equ     0
WPN_BAT         equ     1
WPN_WHIP        equ     2
WPN_BARREL      equ     3
WPN_KNIFE       equ     4
WPN_CRATE       equ     5
WPN_DYNAMITE    equ     6
WPN_BOULDER     equ     7

; --- Mission 1 Ladders & Upper Concrete Roof Ledge ---
LAD1_X          equ     523
LAD2_X          equ     777
LEDGE_MIN_X     equ     512
LEDGE_MAX_X     equ     832
LEDGE_MIN_Y     equ     76
LEDGE_MAX_Y     equ     94
LEDGE_EXIT_Y    equ     184

; --- Mission 2 Factory Ladders, Upper Roof, Conveyor Belt & Pit (64x34 cropped space) ---
M2_LAD_X        equ     684
M2_LEDGE_MIN_X  equ     616
M2_LEDGE_MAX_X  equ     864
M2_LEDGE_MIN_Y  equ     152
M2_LEDGE_MAX_Y  equ     178
M2_LEDGE_EXIT_Y equ     292
M2_CONV_X0      equ     792
M2_CONV_X1      equ     912
M2_CONV_Y0      equ     284
M2_CONV_Y1      equ     324
M2_PIT_X        equ     956
M2_DOOR_X       equ     740
M2_DOOR_Y       equ     288
M2_ST_MIN_Y     equ     464
M2_ST_MAX_Y     equ     536
M2_BLK_MIN_Y    equ     416
M2_BLK_MAX_Y    equ     448
M2_BLK_WALL_X0  equ     186
M2_SPIT_Y       equ     496
M2_SPIT_X0      equ     224

; --- Mission 3 Woods, Broken Bridge, Steel Bridge & Cave (192x23 cropped, y_crop=112) ---
M3_BR_GAP_X0    equ     1018
M3_BR_GAP_X1    equ     1046
M3_RIVER_X0     equ     832
M3_RIVER_X1     equ     1152
M3_RIVER_Y      equ     228
M3_SBR_X0       equ     2058
M3_SBR_X1       equ     2556
M3_SBR_Y0       equ     296
M3_SBR_Y1       equ     344
M3_LAD_X        equ     2504
M3_LEDGE_MIN_X  equ     2460
M3_LEDGE_MAX_X  equ     2880
M3_LEDGE_MIN_Y  equ     124
M3_LEDGE_MAX_Y  equ     156
M3_LEDGE_EXIT_Y equ     304

; --- Ground Weapon / Prop Struct (16 bytes x 4 slots) ---
WP_ACTIVE       equ     0               ; .w (0=free, 1=pickup, 2=player-thrown, 3=enemy-thrown)
WP_TYPE         equ     2               ; .w (WPN_*)
WP_X            equ     4               ; .w
WP_Y            equ     6               ; .w
WP_USES         equ     8               ; .w
WP_Z            equ     10              ; .w
WP_VX           equ     12              ; .w
WP_VZ           equ     14              ; .w
WP_SIZE         equ     16
MAX_WEAPONS     equ     4

; --- Enemy Types ---
ETYPE_WILLIAMS  equ     0
ETYPE_ROPER     equ     1
ETYPE_LINDA     equ     2
ETYPE_ABOBO     equ     3
ETYPE_ROPER_BLK equ     4
ETYPE_ABOBO_BLK equ     5
ETYPE_JEFF      equ     6
ETYPE_ABOBO_GRN equ     7

; --- Enemy States ---
EST_IDLE        equ     0
EST_WALK        equ     1
EST_WINDUP      equ     2
EST_ATTACK      equ     3
EST_HURT        equ     4
EST_STUNNED     equ     5               ; Hunched, grabbable!
EST_HELD        equ     6               ; Locked in Billy's hair-grab
EST_THROWN      equ     7               ; Flying arc from shoulder throw
EST_KNOCKBACK   equ     8
EST_LYING       equ     9
EST_GETUP       equ     10
EST_DEAD        equ     11
EST_DOOR_EXIT   equ     12              ; Stepping straight out of open Screen 4 doorway!
EST_CLIMB       equ     13              ; Climbing Screen 4 ladders to pursue Billy on roof!
EST_WALL_EXIT   equ     14              ; Bursting straight south out of Wave 3 broken wall!
EST_JUMPKICK    equ     15              ; Mid-range airborne flying jump kick (Williams/Roper)!
EST_PICKUP      equ     16              ; 8-tick kneel crouch pickup (f16) for Bat/Knife/Whip
EST_LIFT        equ     17              ; 12-tick 3-frame heavy lift (f71->f72->f74) for Oil Drum

; --- Enemy Struct (48 bytes x 4 slots) ---
EN_ACTIVE       equ     0               ; .w (0=free, 1=active)
EN_TYPE         equ     2               ; .w (ETYPE_*)
EN_X            equ     4               ; .w
EN_Y            equ     6               ; .w
EN_Z            equ     8               ; .w
EN_VX           equ     10              ; .w
EN_VZ           equ     12              ; .w
EN_HP           equ     14              ; .w
EN_MAX_HP       equ     16              ; .w
EN_STATE        equ     18              ; .w (EST_*)
EN_FACING       equ     20              ; .w (0=right, 1=left)
EN_TIMER        equ     22              ; .w
EN_ANIM         equ     24              ; .w
EN_HIT_CNT      equ     26              ; .w (hits toward stun)
EN_COOLDOWN     equ     28              ; .w (attack cooldown)
EN_FLASH        equ     30              ; .w (blink timer on lying/death)
EN_HIT_ID       equ     32              ; .w (prevents multi-hit same swing)
EN_AI_PHASE     equ     34              ; .w (flanking offset seed)
EN_WEAPON       equ     36              ; .w (WPN_NONE / WPN_WHIP — cleared on drop!)
EN_ATK_TYPE     equ     38              ; .w (EATK_PUNCH / EATK_KICK / EATK_SHOVE)
EN_SUB_X        equ     40              ; .w (8.8 fixed-point X subpixel accumulator)
EN_SUB_Y        equ     42              ; .w (8.8 fixed-point Y subpixel accumulator)
EN_AI_TIMER     equ     44              ; .w (flank-switch countdown timer)
EN_ON_LEDGE     equ     46              ; .w (0=street, 1=upper concrete roof ledge)
EN_SIZE         equ     48
MAX_ENEMIES     equ     4

EATK_PUNCH      equ     0
EATK_KICK       equ     1
EATK_SHOVE      equ     2
EATK_KNIFE      equ     3
EATK_PUNCH2     equ     4
EATK_UPPER      equ     5
EATK_BAT        equ     6
EATK_BARREL     equ     7
EATK_DYNAMITE   equ     8
EATK_CRATE      equ     9
EATK_ELBOW      equ     10
EATK_HEADBUTT   equ     11
EATK_BOULDER    equ     12

; --- SFX Indices in ARC_SFX.BIN ('DDSX', 0..12 — exact 21j-0-1 $8966 arcade commands!) ---
SFX_DEATH_M     equ     0               ; cmd $98 (ADP #24): Male death scream ("AARGH!") [prio 1]
SFX_DEATH_F     equ     1               ; cmd $91 (ADP #17): Linda death scream ("KYAA!") [prio 1]
SFX_BOSS_SHOUT  equ     2               ; cmd $88 (ADP #8):  Abobo/boss shout
SFX_HIT_GRUNT   equ     3               ; cmd $86 (ADP #6):  Body thud / grunt
SFX_IMPACT_ALT  equ     4               ; cmd $81 (ADP #1):  Crisp punch/kick crack
SFX_EXPLODE     equ     5               ; cmd $83 (ADP #3):  Dynamite explosion [prio 1]
SFX_PUNCH       equ     6               ; cmd $90 (ADP #16): Short air swing / whoosh
SFX_KICK        equ     6               ; cmd $90 (ADP #16): Short air swing / whoosh
SFX_ELBOW       equ     6               ; cmd $90 (ADP #16): Short air swing / whoosh
SFX_PICKUP      equ     7               ; cmd $9a (ADP #26): Weapon pickup tap
SFX_HIT         equ     8               ; cmd $82 (ADP #2):  0ms-onset punch/kick contact SMACK!
SFX_BAT_HIT     equ     9               ; cmd $8d (ADP #13): 0ms-onset baseball bat SMACK!
SFX_HIT_HEAVY   equ     10              ; cmd $8f (ADP #15): 0ms-onset heavy knockdown SMACK!
SFX_WALL_BREAK  equ     11              ; cmd $84 (ADP #4):  Wall smash / boulder [prio 1]
SFX_WHIP        equ     12              ; cmd $8c (ADP #12): Real arcade whip crack!
