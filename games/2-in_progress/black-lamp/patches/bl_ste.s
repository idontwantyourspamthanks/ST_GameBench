; Black Lamp 1 MB 8 MHz STE Enhancement Resident Module (BLSTE.BIN)
; Phase 1: Decoupled 300 Hz world + locked 25 fps render + 320x160 widescreen
;          + STE corkscrew HScroll + non-HOG Blitter dirty-rect & cached sprites
;
; Memory map (1 MB STE, untouched zero RAM $0bc550..$0e86df):
;   $0bd000..$0bffff  BLSTE.BIN + BSS (max 12,288 B)
;   $0c0000..$0c7aff  PF0 corkscrew 320x160 playfield (192 B/row x 160 + 768 B tail = 31,488 B)
;   $0c7c00..$0cf6ff  PF1 corkscrew 320x160 playfield (192 B/row x 160 + 768 B tail = 31,488 B)
;   $0cf800..$0da7ff  BLAUD.BIN (max 45,056 B; pre-scaled waves + SFX)
;   $0da800..$0dafff  Stereo DMA ring buffer (2,048 B: 1,000 B gameplay / 2,000 B title)
;   $0db000..$0dbfff  Sprite cache hash table (256 x 16 B = 4,096 B, open-addressing)
;   $0dc000..$0e7dff  Sprite mask/flip cache arena (48,640 B = 47.5 KB)
;   $0e7e00..$0e81ff  dirty_list[0] (128 x 8 B = 1,024 B)
;   $0e8200..$0e85ff  dirty_list[1] (128 x 8 B = 1,024 B)

            org     $0bd000

; ============================================================================
; Hardware Registers
; ============================================================================
SHF_BASE_HI equ     $ffff8201
SHF_BASE_MD equ     $ffff8203
SHF_VAH     equ     $ffff8205
SHF_VAM     equ     $ffff8207
SHF_VAL     equ     $ffff8209
SHF_SYNC    equ     $ffff820a
SHF_LINEWID equ     $ffff820f
SHF_MODE    equ     $ffff8260
SHF_HSCROLL equ     $ffff8265
DMA_CTRL    equ     $ffff8901
DMA_BHI     equ     $ffff8903
DMA_BMD     equ     $ffff8905
DMA_BLO     equ     $ffff8907
DMA_CHI     equ     $ffff8909
DMA_CMD     equ     $ffff890b
DMA_CLO     equ     $ffff890d
DMA_EHI     equ     $ffff890f
DMA_EMD     equ     $ffff8911
DMA_ELO     equ     $ffff8913
DMA_MODE    equ     $ffff8921
MW_DATA     equ     $ffff8922
MW_MASK     equ     $ffff8924
YM_SEL      equ     $ffff8800
YM_DAT      equ     $ffff8802

BLAUD_BASE  equ     $0cf800
DMA_RING    equ     $0da800         ; 2 KB ring ($0da800..$0dafff)
DMA_CH_LO   equ     125             ; 6,258.5 Hz / 50 Hz = 125 frames (250 B/chunk, 1,000 B ring)
DMA_CH_HI   equ     250             ; 12,517 Hz / 50 Hz = 250 frames (500 B/chunk, 2,000 B ring)

BLT_HT      equ     $ffff8a00
BLT_SXINC   equ     $ffff8a20
BLT_SYINC   equ     $ffff8a22
BLT_SADDR   equ     $ffff8a24
BLT_EM1     equ     $ffff8a28
BLT_EM2     equ     $ffff8a2a
BLT_EM3     equ     $ffff8a2c
BLT_DXINC   equ     $ffff8a2e
BLT_DYINC   equ     $ffff8a30
BLT_DADDR   equ     $ffff8a32
BLT_XCNT    equ     $ffff8a36
BLT_YCNT    equ     $ffff8a38
BLT_HOP     equ     $ffff8a3a
BLT_OP      equ     $ffff8a3b
BLT_CTRL    equ     $ffff8a3c
BLT_SKEW    equ     $ffff8a3d

MFP_IERA    equ     $fffffa07
MFP_ISRA    equ     $fffffa0f
MFP_IMRA    equ     $fffffa13
MFP_TBCR    equ     $fffffa1b
MFP_TBDR    equ     $fffffa21

; ============================================================================
; Fixed RAM Addresses
; ============================================================================
PF0_BASE    equ     $0c0000
PF1_BASE    equ     $0c7c00
PF_STRIDE   equ     192             ; 24 word groups x 8 B = 384 px wide
PF_HEIGHT   equ     160
PF_SIZE     equ     PF_STRIDE*PF_HEIGHT+768   ; 31,488 B

CACHE_TBL   equ     $0db000         ; 256 x 16 B = 4,096 B
CACHE_SLOTS equ     256
CACHE_MASK  equ     CACHE_SLOTS-1
CACHE_ARENA equ     $0dc000         ; 48,640 B (47.5 KB)
CACHE_END   equ     $0e7e00

DIRTY0_ADDR equ     $0e7e00         ; 128 x 8 B = 1,024 B
DIRTY1_ADDR equ     $0e8200         ; 128 x 8 B = 1,024 B
DIRTY_MAX   equ     128

; Game RAM & Routines
G_BUF_FRONT equ     $0074f0
G_BUF_BACK  equ     $0074f4
G_KEY_RAW   equ     $0074f8
G_JOY_CUR   equ     $0074f9
G_JOY_PREV  equ     $0074fa
G_FIRE_PREV equ     $0074fb
G_FIRE_CUR  equ     $0074fe
G_VBL_CNT   equ     $00750e
G_VBL_FLAG  equ     $007510
G_ROOM_ID   equ     $007514
G_BG_CLIP   equ     $0076b6
G_BG_BEHIND equ     $0076d8
G_SCRATCH   equ     $0076b8
G_ROOM_W_TB equ     $0109ea
G_OUT_BUF0  equ     $062608
G_OUT_BUF1  equ     $066eb0
G_OUT_BUF2  equ     $06b758
G_OUT_STRD  equ     186
G_IND_BUF   equ     $068008
G_IND_STRD  equ     144
G_CAM_X     equ     $0080c0
G_CAP_VBL   equ     $0080d4
G_BITREV    equ     $003bba

G_ENT_A_ST  equ     $008158         ; 8 slots ($8158..$8217)
G_ENT_B_ST  equ     $008218         ; 10 slots ($8218..$8307)
G_ENT_C_ST  equ     $008308         ; 1 slot ($8308)
G_ENT_P_ST  equ     $008320         ; 2 players ($8320, $8338)
G_ENT_D_ST  equ     $008350         ; 34 slots ($8350..$867f)
; Total contiguous range $8158..$867f = 55 slots x 24 B = 1,320 B
G_ENT_FIRST equ     $008158
G_ENT_COUNT equ     55

G_FN_KEYS   equ     $00043c
G_FN_INIT   equ     $0004bc
G_FN_TITLE  equ     $001f2c
G_FN_BLANK  equ     $001ef4
G_FN_LOGIC  equ     $006368
G_FN_ANIMS  equ     $005656
G_FN_RENDER equ     $001ca2
G_FN_SCORE  equ     $00207e
G_FN_ENERGY equ     $0022c2
G_FN_AUDIO  equ     $00a1ec
G_FN_ROOMLP equ     $003cc4         ; after $3cba spin
G_FN_INDBLT equ     $00472a         ; vertical flip of $68008 -> $62608
G_FN_SPRITE equ     $0025a0
G_FN_BG     equ     $001da6
G_FN_SIDE   equ     $001d64

; Inline non-HOG Blitter wait macro (eliminates bsr+rts overhead on every plane)
BLT_WAIT    macro
.bw\@:      btst.b  #7, BLT_CTRL.w
            bne.s   .bw\@
            endm

; ============================================================================
; Header & Diagnostic Probe Block ($0bd000..$0bd03f)
; ============================================================================
hdr_magic:      dc.l    'BLST'          ; +$00
hdr_version:    dc.w    1               ; +$04
hdr_flags:      dc.w    0               ; +$06
ste_present:    dc.w    0               ; +$08
has_blitter:    dc.w    0               ; +$0a
has_hscroll:    dc.w    0               ; +$0c
has_dma:        dc.w    0               ; +$0e
cpu_020:        dc.w    0               ; +$10
is_60hz:        dc.w    0               ; +$12
play_active:    dc.w    0               ; +$14
render_cap:     dc.w    2               ; +$16
vbl_count:      dc.l    0               ; +$18
world_ticks:    dc.l    0               ; +$1c
render_frames:  dc.l    0               ; +$20
dma_active:     dc.w    0               ; +$24
dma_rate_mode:  dc.w    0               ; +$26
dma_ticks:      dc.l    0               ; +$28
sfx_triggers:   dc.l    0               ; +$2c
cache_hits:     dc.l    0               ; +$30
cache_misses:   dc.l    0               ; +$34
cam_x_render:   dc.w    0               ; +$38
curr_room_id:   dc.w    0               ; +$3a
cam_x_vis:      dc.w    0               ; +$3c
pad_hdr:        dc.w    0               ; +$3e

; ============================================================================
; Fixed Jump Table ($0bd040..)
; ============================================================================
jt_init:        bra.w   bl_ste_init     ; +$40 ($0bd040)
jt_title_credit:bra.w   bl_title_credit ; +$44 ($0bd044)
jt_main_loop:   bra.w   bl_main_loop    ; +$48 ($0bd048)
jt_vbl_isr:     bra.w   bl_vbl_isr      ; +$4c ($0bd04c)
jt_room_load:   bra.w   bl_room_load    ; +$50 ($0bd050)
jt_ind_built:   bra.w   bl_ind_built    ; +$54 ($0bd054)
jt_bg_draw:     bra.w   bl_bg_draw      ; +$58 ($0bd058)
jt_sprite_draw: bra.w   bl_sprite_draw  ; +$5c ($0bd05c)
jt_sidebar:     bra.w   bl_sidebar      ; +$60 ($0bd060)
jt_blank:       bra.w   bl_blank        ; +$64 ($0bd064)
jt_sfx_trig:    bra.w   bl_sfx_trig     ; +$68 ($0bd068)
jt_audio_ym:    bra.w   bl_audio_ym     ; +$6c ($0bd06c)
jt_play_stop:   bra.w   bl_play_stop    ; +$70 ($0bd070)
jt_vbl_tail:    bra.w   bl_vbl_tail     ; +$74 ($0bd074)

; ============================================================================
; bl_ste_init — bus-error-safe probe, BSS reset, Timer B disarm
; ============================================================================
bl_ste_init:
        movem.l d0-d7/a0-a6, -(a7)

        ; Ensure Timer B stopped & play_active=0 (handles Space/Game Over restarts)
        bsr.w   bl_play_stop

        ; Zero runtime BSS
        lea     bss_start, a0
        move.w  #(bss_end-bss_start)/2-1, d0
.zloop:
        clr.w   (a0)+
        dbra    d0, .zloop

        clr.w   ste_present
        clr.w   has_blitter
        clr.w   has_hscroll
        clr.w   has_dma
        clr.w   cpu_020
        clr.w   is_60hz
        clr.w   dma_active
        clr.w   dma_rate_mode
        clr.l   vbl_count
        clr.l   world_ticks
        clr.l   render_frames
        clr.l   dma_ticks
        clr.l   sfx_triggers
        clr.l   cache_hits
        clr.l   cache_misses
        move.w  #2, render_cap
        move.w  #-1, pf_room0
        move.w  #-1, pf_room1
        move.w  #-1, ind_prev_room

        ; Detect 50/60 Hz sync mode
        btst.b  #1, SHF_SYNC.w
        bne.s   .is50
        move.w  #1, is_60hz
.is50:
        move.w  sr, d7
        move.w  #$2700, sr
        move.l  $8.w, a4
        move.l  $10.w, a5

        ; Probe 68020+
        move.l  a7, a6
        lea     .no_020(pc), a0
        move.l  a0, $10.w
        dc.w    $49c0                   ; extb.l d0 (68020+)
        move.w  #1, cpu_020
.no_020:
        move.l  a6, a7
        move.l  a5, $10.w

        ; Probe Blitter
        move.l  a7, a6
        lea     .no_blt(pc), a0
        move.l  a0, $8.w
        tst.b   BLT_CTRL.w
        move.w  #1, has_blitter
.no_blt:
        move.l  a6, a7

        ; Probe Fine HScroll
        move.l  a7, a6
        lea     .no_hsc(pc), a0
        move.l  a0, $8.w
        move.b  SHF_HSCROLL.w, d0
        move.b  d0, SHF_HSCROLL.w
        move.w  #1, has_hscroll
.no_hsc:
        move.l  a6, a7

        ; Probe DMA Audio
        move.l  a7, a6
        lea     .no_dma(pc), a0
        move.l  a0, $8.w
        tst.b   DMA_CTRL.w
        move.w  #1, has_dma
.no_dma:
        move.l  a6, a7
        move.l  a4, $8.w
        move.w  d7, sr

        ; Check _MCH cookie if present
        move.l  $5a0.w, d0
        beq.s   .no_cookie
        movea.l d0, a0
.ck_loop:
        move.l  (a0)+, d0
        beq.s   .no_cookie
        move.l  (a0)+, d1
        cmp.l   #'_MCH', d0
        bne.s   .ck_loop
        swap    d1
        cmp.w   #1, d1                  ; 1 = STE / MegaSTE
        bne.s   .not_ste
        bra.s   .check_ste
.no_cookie:
        tst.w   cpu_020
        bne.s   .not_ste
        tst.w   has_dma
        beq.s   .not_ste
.check_ste:
        tst.w   has_blitter
        beq.s   .not_ste
        tst.w   has_hscroll
        beq.s   .not_ste
        move.w  #1, ste_present
.not_ste:
        ; Init sprite cache arena
        bsr.w   cache_flush
        ; Init 4-channel stereo STE DMA audio (title screen @ 12,517 Hz)
        bsr.w   dma_init
        movem.l (a7)+, d0-d7/a0-a6
        rts

; ============================================================================
; bl_play_stop — safely turn off Timer B, DMA audio & restore ST-Low defaults
; ============================================================================
bl_play_stop:
        move.w  sr, -(a7)
        move.w  #$2700, sr
        clr.w   play_active
        clr.w   flip_pending
        move.b  #0, MFP_TBCR.w
        bclr.b  #0, MFP_IERA.w
        bclr.b  #0, MFP_IMRA.w
        bclr.b  #0, MFP_ISRA.w
        tst.w   has_dma
        beq.s   .ndma
        clr.b   DMA_CTRL.w
        clr.w   dma_active
.ndma:
        tst.w   has_hscroll
        beq.s   .nh
        move.b  #0, SHF_HSCROLL.w
        move.b  #0, SHF_LINEWID.w
.nh:
        move.w  (a7)+, sr
        rts

; ============================================================================
; bl_play_start — arm 320x160 widescreen frame borders & Timer B
; ============================================================================
bl_play_start:
        movem.l d0-d2/a0-a1, -(a7)
        move.w  #1, play_active
        clr.w   world_acc
        clr.w   flip_pending
        move.b  #0, draw_buf_idx
        move.b  #1, disp_buf_idx
        move.l  vbl_count, last_present_vbl
        move.w  #-1, pf_room0
        move.w  #-1, pf_room1
        move.w  #-1, ind_prev_room
        clr.w   prev_valid_cnt
        clr.w   dirty_cnt0
        clr.w   dirty_cnt1
        bsr.w   cache_flush

        ; Make game buffers start at $070000/$078000 cleanly
        move.l  #$070000, G_BUF_BACK
        move.l  #$078000, G_BUF_FRONT

        tst.w   ste_present
        beq.w   .done

        ; Widen 1-px black playfield frame lines (ST y=15 and y=176) to full 320 px
        ; on both $070000 and $078000 HUD buffers (plane 0..3 = 0).
        lea     $070000 + 15*160, a0
        lea     $078000 + 15*160, a1
        bsr.w   .widen_line
        lea     $070000 + 176*160, a0
        lea     $078000 + 176*160, a1
        bsr.w   .widen_line

        ; Seed initial Timer B playfield address & HBlank lock targets
        ; Read live Shifter base ($ff8201/$ff8203) so frame 0 matches active scanout!
        moveq   #0, d0
        move.b  SHF_BASE_HI.w, d0
        lsl.w   #8, d0
        move.b  SHF_BASE_MD.w, d0
        lsl.l   #8, d0
        move.l  d0, disp_hud_base
        ; Queue $070000 for next frame's HUD latch
        move.b  #$07, SHF_BASE_HI.w
        move.b  #$00, SHF_BASE_MD.w
        move.l  #$070000, pend_hw_hud
        move.l  #PF1_BASE, tb_pf_addr
        move.b  #0, tb_fine_x
        move.b  #16, tb_linewid
        bsr.w   prep_tb_vars

        ; Enable Timer B vector & MFP mask (armed each VBL)
        move.w  sr, -(a7)
        move.w  #$2700, sr
        move.b  #0, MFP_TBCR.w
        move.l  #ste_tb_split1, $120.w
        bset.b  #0, MFP_IERA.w
        bset.b  #0, MFP_IMRA.w
        move.w  (a7)+, sr

        ; Switch STE DMA audio to 6,258.5 Hz gameplay rate & start music + SFX simultaneously
        tst.w   dma_active
        beq.s   .done
        moveq   #0, d0
        bsr.w   dma_set_rate
        tst.b   $007504.l               ; muted via K?
        beq.s   .done
        move.b  #$7f, $007503.l
        move.b  #$7f, $007505.l
        move.b  #$0e, $00b166.l         ; start Greensleeves on Ch 0..2 while Ch 3 handles PCM SFX
.done:
        movem.l (a7)+, d0-d2/a0-a1
        rts

.widen_line:
        ; Clear 160 bytes (320 px, color 0 -> wait: black in Black Lamp is color 0? No!
        ; Color 0 is RED border! Check pixel value of black frame at row 15 x=16 -> copy col 1!)
        move.l  8(a0), d0               ; sample 4 planes of black border from x=16..31
        move.l  12(a0), d1
        move.l  d0, (a0)
        move.l  d1, 4(a0)
        move.l  d0, 152(a0)
        move.l  d1, 156(a0)
        move.l  d0, (a1)
        move.l  d1, 4(a1)
        move.l  d0, 152(a1)
        move.l  d1, 156(a1)
        rts

; ============================================================================
; prep_tb_vars — precompute HBlank-lock target words & split byte addresses
; Clobbers d0 only. Called on flip commit in VBL and in bl_play_start.
; ============================================================================
prep_tb_vars:
        ; Top split waits for end of ST line 15 of disp_hud_base ($070000/$078000)
        move.l  disp_hud_base(pc), d0
        addi.l  #16*160, d0
        move.w  d0, top_wait_tgt
        ; Bottom HUD address = disp_hud_base + 176*160 ($076e00/$07ee00)
        move.l  disp_hud_base(pc), d0
        addi.l  #176*160, d0
        move.b  d0, tb_bot_lo
        lsr.l   #8, d0
        move.w  d0, tb_bot_hmd
        ; Bottom split waits for end of playfield line 159 (ST line 175)
        move.l  tb_pf_addr(pc), d0
        addi.l  #159*PF_STRIDE+160, d0
        tst.b   tb_fine_x
        beq.s   .ptv_nf
        addq.l  #8, d0
.ptv_nf:
        move.w  d0, bot_wait_tgt
        ; Split playfield address into hmd ($ff8205/$ff8207) and lo ($ff8209)
        move.l  tb_pf_addr(pc), d0
        move.b  d0, tb_pf_lo
        lsr.l   #8, d0
        move.w  d0, tb_pf_hmd
        rts

; ============================================================================
; Timer B 2-Split Widescreen ISRs (IPL 6, double-bclr Blitter pause + HBlank lock)
;   Split 1: TBDR = 15 -> fires after ST line 14, locks to end of line 15 HBlank
;   Split 2: TBDR = 159 -> fires after ST line 174, locks to end of line 175 HBlank
; ============================================================================
ste_tb_split1:
        move.w  #$2700, sr
        bclr.b  #7, BLT_CTRL.w          ; pause Blitter if busy; Z=0 iff active
        movem.l d0-d2/a1, -(a7)         ; preserves Z from bclr
        sne.b   d1
        beq.s   .t_p2ok
        bclr.b  #7, BLT_CTRL.w          ; guarantee pause if 1st bclr hit bus access #64
.t_p2ok:
        clr.b   MFP_TBCR.w
        lea     SHF_VAH.w, a1
        move.w  top_wait_tgt(pc), d2
        movep.w 2(a1), d0               ; monotonic $ff8207:$ff8209
        sub.w   d2, d0
        bpl.s   .t_go
        cmp.w   #-16*160, d0
        blt.s   .t_go
.t_wait:
        movep.w 2(a1), d0
        sub.w   d2, d0
        bmi.s   .t_wait
.t_go:
        ; Note: move.b d?, SHF_*.w saves cycles over PC-rel source so all 5 writes finish <= 492 cyc
        move.w  tb_pf_hmd(pc), d0
        move.w  tb_fx_lw(pc), d2        ; hi byte = fine_x, lo byte = linewid
        movep.w d0, 0(a1)               ; $ff8205 / $ff8207 FIRST
        move.b  tb_pf_lo(pc), 4(a1)     ; $ff8209 LAST
        move.b  d2, SHF_LINEWID.w
        lsr.w   #8, d2
        move.b  d2, SHF_HSCROLL.w
        move.b  #159, MFP_TBDR.w
        move.l  #ste_tb_split2, $120.w
        move.b  #8, MFP_TBCR.w
        move.b  #$fe, MFP_ISRA.w
        tst.b   d1
        beq.s   .t_nores
        move.b  #$80, BLT_CTRL.w        ; resume non-HOG Blitter
.t_nores:
        movem.l (a7)+, d0-d2/a1
        rte

ste_tb_split2:
        move.w  #$2700, sr
        bclr.b  #7, BLT_CTRL.w
        movem.l d0-d2/a1, -(a7)
        sne.b   d1
        beq.s   .b_p2ok
        bclr.b  #7, BLT_CTRL.w
.b_p2ok:
        clr.b   MFP_TBCR.w
        lea     SHF_VAH.w, a1
        move.w  bot_wait_tgt(pc), d2
        movep.w 2(a1), d0
        sub.w   d2, d0
        bpl.s   .b_go
        cmp.w   #-20*PF_STRIDE, d0
        blt.s   .b_go
.b_wait:
        movep.w 2(a1), d0
        sub.w   d2, d0
        bmi.s   .b_wait
.b_go:
        clr.b   SHF_HSCROLL.w
        clr.b   SHF_LINEWID.w
        move.w  tb_bot_hmd(pc), d0
        movep.w d0, 0(a1)               ; $ff8205 / $ff8207 FIRST
        move.b  tb_bot_lo(pc), 4(a1)    ; $ff8209 LAST
        move.b  #$fe, MFP_ISRA.w
        tst.b   d1
        beq.s   .b_nores
        move.b  #$80, BLT_CTRL.w
.b_nores:
        movem.l (a7)+, d0-d2/a1
        rte

disp_hud_base:  dc.l    $070000
pend_hw_hud:    dc.l    $070000
tb_pf_addr:     dc.l    PF1_BASE
top_wait_tgt:   dc.w    $0a00
bot_wait_tgt:   dc.w    0
tb_pf_hmd:      dc.w    $0c7c
tb_bot_hmd:     dc.w    $076e
tb_pf_lo:       dc.b    0
tb_bot_lo:      dc.b    0
tb_fx_lw:
tb_fine_x:      dc.b    0
tb_linewid:     dc.b    16
                even

; ============================================================================
; bl_vbl_isr — replaces $0018cc (keeps SFX priority & 50 Hz audio throttle)
; ============================================================================
bl_vbl_isr:
        move.l  a7, $000400.l
        movem.l d0-d7/a0-a6, -(a7)

        addq.l  #1, vbl_count

        ; 300 Hz accumulator: +6 on 50 Hz PAL, +5 on 60 Hz NTSC
        tst.w   is_60hz
        bne.s   .add60
        addq.w  #6, world_acc
        bra.s   .acc_done
.add60:
        addq.w  #5, world_acc
.acc_done:
        ; Keep legacy $750e / $7510 working when NOT in decoupled gameplay (title/menus)
        tst.w   play_active
        bne.s   .in_play

        addq.w  #1, G_VBL_CNT.l
        bset.b  #0, G_VBL_FLAG.l
        bne.w   .vbl_sfx_done
        eori.l  #$8000, G_BUF_BACK.l
        eori.l  #$8000, G_BUF_FRONT.l
        move.w  #1, G_VBL_CNT.l
        bra.w   .vbl_sfx

.in_play:
        ; Promote last VBL's queued Shifter base (now actively scanning THIS frame!)
        move.l  pend_hw_hud, disp_hud_base

        ; Atomic flip commit on VBL when main loop has a completed frame ready
        tst.w   flip_pending
        beq.s   .no_flip
        move.b  pend_buf_idx, disp_buf_idx
        move.l  pend_pf_addr, tb_pf_addr
        move.b  pend_fine_x, tb_fine_x
        move.b  pend_linewid, tb_linewid
        ; Queue top HUD buffer for NEXT frame (keep $070000 fixed on STE since both HUDs are identical,
        ; avoiding any 1-VBL lag between HUD base and PF base; flip normally on STfm!)
        tst.w   ste_present
        bne.s   .ste_hud_fix
        tst.b   disp_buf_idx
        bne.s   .disp1
        move.b  #$07, SHF_BASE_HI.w
        move.b  #$00, SHF_BASE_MD.w
        move.l  #$070000, pend_hw_hud
        bra.s   .flip_done
.disp1:
        move.b  #$07, SHF_BASE_HI.w
        move.b  #$80, SHF_BASE_MD.w
        move.l  #$078000, pend_hw_hud
        bra.s   .flip_done
.ste_hud_fix:
        move.b  #$07, SHF_BASE_HI.w
        move.b  #$00, SHF_BASE_MD.w
        move.l  #$070000, pend_hw_hud
.flip_done:
        clr.w   flip_pending
.no_flip:
        bsr.w   prep_tb_vars
        ; Arm Timer B Split 1 one scanline early (TBDR=15 -> end of line 14, locks to end of line 15)
        tst.w   ste_present
        beq.s   .no_tb
        move.b  #0, MFP_TBCR.w
        move.b  #15, MFP_TBDR.w
        move.l  #ste_tb_split1, $120.w
        move.b  #8, MFP_TBCR.w
        ; Ensure HScroll & LINEWID reset to 0 for top HUD (ST lines 0..15)
        move.b  #0, SHF_HSCROLL.w
        move.b  #0, SHF_LINEWID.w
.no_tb:
        addq.w  #1, G_VBL_CNT.l
        bset.b  #0, G_VBL_FLAG.l

.vbl_sfx:
        ; When STE DMA audio is active, skip stock YM SFX allocator ($1904) so Ch 0..2 stay pure music
        tst.w   dma_active
        bne.s   .vbl_sfx_done
        ; Chain directly to stock SFX priority allocator ($001904..$0019f6),
        ; which falls into $0019f8 (60 Hz audio throttle -> $a1ec -> movem -> rte).
        jmp     $001904.l
.vbl_sfx_done:
        jmp     $0019f8.l

; ============================================================================
; bl_vbl_tail — replaces jsr $00a1ec.l at $001a14 (runs audio tick + IPL 4 DMA mix)
; ============================================================================
bl_vbl_tail:
        jsr     G_FN_AUDIO.l            ; updates song state -> calls bl_audio_ym
        tst.w   dma_active
        beq.s   .vt_done
        ; Drop to IPL 4 so Timer B (IPL 6) preempts cleanly with 0 raster errors (VBL stays masked!)
        move.w  sr, -(a7)
        move.w  #$2400, sr
        bsr.w   dma_vbl_service
        move.w  (a7)+, sr
.vt_done:
        rts

; ============================================================================
; bl_main_loop — replaces $000416..$00043a (decoupled 300 Hz world + 25 fps render)
; ============================================================================
bl_main_loop:
        bsr.w   bl_play_start

.loop:
        ; --- Compute world_period from game's $80d4 (in 300 Hz units: cap * 6) ---
        ; Clamp to [18..42] (16.67 Hz max .. 7.1 Hz min) for smooth pacing.
        move.w  G_CAP_VBL.l, d0
        and.w   #$000f, d0
        mulu.w  #6, d0
        cmp.w   #18, d0
        bge.s   .wp_lo
        moveq   #18, d0
.wp_lo:
        cmp.w   #42, d0
        ble.s   .wp_hi
        moveq   #42, d0
.wp_hi:
        move.w  d0, world_period

        ; --- Run up to 2 fixed-timestep world ticks when world_acc >= world_period ---
        ; Wait first if neither world tick is due nor render frame is due
        moveq   #0, d7                  ; ticks run this iteration (cap at 2)
.tick_check:
        move.w  world_acc, d0
        cmp.w   world_period, d0
        blt.s   .render_check
        cmp.w   #2, d7
        bge.s   .clamp_acc

        ; Snapshot previous cam_x & entity positions for midpoint interpolation
        bsr.w   snap_prev_state

        ; Latch fresh joystick/fire input
        move.b  G_JOY_CUR.l, G_JOY_PREV.l
        move.b  G_FIRE_CUR.l, G_FIRE_PREV.l

        ; Execute one authentic world tick
        clr.b   room_changed_flag
        jsr     G_FN_KEYS.l
        jsr     G_FN_LOGIC.l
        jsr     G_FN_ANIMS.l
        addq.l  #1, world_ticks
        addq.w  #1, d7

        ; Deduct world_period from accumulator
        move.w  world_period, d0
        sub.w   d0, world_acc

        ; If room transitioned during this tick, invalidate interpolation & stop extra tick
        tst.b   room_changed_flag
        beq.s   .tick_check
        clr.w   prev_valid_cnt
        clr.w   world_acc
        bra.s   .render_check

.clamp_acc:
        ; Prevent spiral-of-death after room load / pause
        move.w  world_period, d0
        subq.w  #1, d0
        move.w  d0, world_acc

.render_check:
        ; Render when at least render_cap (2) VBLs elapsed since last render START AND no pending flip
        move.l  vbl_count, d0
        sub.l   last_present_vbl, d0
        moveq   #0, d1
        move.w  render_cap, d1
        cmp.l   d1, d0
        blt.w   .loop
        tst.w   flip_pending
        bne.w   .loop
        move.l  vbl_count, last_present_vbl

        ; --- Update backbuffer pointer for legacy paths (STfm fallback / HUD) ---
        moveq   #0, d0
        move.b  draw_buf_idx, d0
        tst.b   d0
        bne.s   .set_b1
        move.l  #$070000, G_BUF_BACK.l
        move.l  #$078000, G_BUF_FRONT.l
        bra.s   .set_bdone
.set_b1:
        move.l  #$078000, G_BUF_BACK.l
        move.l  #$070000, G_BUF_FRONT.l
.set_bdone:
        ; Compute interpolation fraction frac = (world_acc * 256) / world_period (0..255)
        moveq   #0, d0
        move.w  world_acc, d0
        lsl.w   #8, d0
        move.w  world_period, d1
        beq.s   .no_div
        divu.w  d1, d0
        cmp.w   #256, d0
        blt.s   .f_ok
        move.w  #255, d0
.f_ok:
        move.w  d0, interp_frac
        bra.s   .f_done
.no_div:
        clr.w   interp_frac
.f_done:
        ; Record room ID for diagnostics
        moveq   #0, d0
        move.b  G_ROOM_ID.l, d0
        move.w  d0, curr_room_id

        ; Apply interpolated camera & entity coordinates (save true integer coords)
        bsr.w   apply_interp

        ; Compute cam_x_vis (outdoor widescreen camera clamped to [0, max_vis])
        bsr.w   compute_cam_vis

        ; Render frame (calls bl_bg_draw -> bl_sprite_draw -> bl_sidebar)
        jsr     G_FN_RENDER.l

        ; Restore exact integer physics coordinates
        bsr.w   restore_interp

        ; Update HUD (BCD score + energy bar write to BOTH $070000 and $078000)
        jsr     G_FN_SCORE.l
        jsr     G_FN_ENERGY.l

        ; Queue atomic VBL flip commit (IPL 5: masks VBL IPL 4, never blocks Timer B IPL 6!)
        move.w  sr, -(a7)
        move.w  #$2500, sr
        move.b  draw_buf_idx, pend_buf_idx
        tst.w   ste_present
        beq.s   .q_stfm
        ; Precompute exact PF display address, fine_x, LINEWID
        tst.b   draw_buf_idx
        bne.s   .q_pf1
        move.l  #PF0_BASE, d0
        bra.s   .q_pfok
.q_pf1:
        move.l  #PF1_BASE, d0
.q_pfok:
        moveq   #0, d1
        move.b  G_ROOM_ID.l, d1
        cmp.b   #$18, d1
        bhi.s   .q_ind
        ; Outdoor: cam_x_vis -> word offset * 8 + fine_x
        moveq   #0, d1
        move.w  cam_x_vis, d1
        move.w  d1, d2
        lsr.w   #4, d1
        lsl.w   #3, d1
        add.l   d1, d0
        and.w   #15, d2
        move.b  d2, pend_fine_x
        tst.b   d2
        beq.s   .q_lw0
        move.b  #12, pend_linewid
        bra.s   .q_store
.q_lw0:
        move.b  #16, pend_linewid
        bra.s   .q_store
.q_ind:
        move.b  #0, pend_fine_x
        move.b  #16, pend_linewid
.q_store:
        move.l  d0, pend_pf_addr
.q_stfm:
        move.w  #1, flip_pending
        eori.b  #1, draw_buf_idx
        move.w  (a7)+, sr

        addq.l  #1, render_frames
        bra.w   .loop

; ============================================================================
; Interpolation Helpers (preserve 100% authentic integer physics state)
; ============================================================================
snap_prev_state:
        movem.l d0-d2/a0-a1, -(a7)
        move.w  G_CAM_X.l, prev_cam_x
        move.b  G_ROOM_ID.l, prev_room_id
        lea     G_ENT_FIRST, a0
        lea     ent_prev_buf, a1
        move.w  #G_ENT_COUNT-1, d2
.sloop:
        move.b  $10(a0), d0             ; status/active
        bmi.s   .s_inact
        move.b  $0(a0), d1              ; facing bit 7
        and.b   #$80, d1
        move.b  d1, (a1)+               ; +0 prev_facing
        move.b  #1, (a1)+               ; +1 valid
        move.w  $12(a0), (a1)+          ; +2 prev_x
        move.w  $14(a0), (a1)+          ; +4 prev_y
        bra.s   .s_next
.s_inact:
        clr.w   (a1)+
        clr.l   (a1)+
.s_next:
        adda.w  #24, a0
        dbra    d2, .sloop
        move.w  #1, prev_valid_cnt
        movem.l (a7)+, d0-d2/a0-a1
        rts

apply_interp:
        movem.l d0-d5/a0-a2, -(a7)
        clr.b   interp_active
        tst.w   prev_valid_cnt
        beq.w   .ai_done
        move.b  G_ROOM_ID.l, d0
        cmp.b   prev_room_id, d0
        bne.w   .ai_done
        move.w  interp_frac, d5         ; 0..255
        cmp.w   #250, d5
        bge.w   .ai_done

        ; Interpolate camera X (outdoor only)
        move.w  G_CAM_X.l, saved_cam_x
        move.w  saved_cam_x, d0
        move.w  prev_cam_x, d1
        move.w  d0, d2
        sub.w   d1, d2                  ; dx
        move.w  d2, d3
        bpl.s   .cdx_pos
        neg.w   d3
.cdx_pos:
        cmp.w   #24, d3
        bgt.s   .cam_snap
        muls.w  d5, d2
        asr.l   #8, d2
        add.w   d1, d2
        move.w  d2, cam_x_render
        bra.s   .cam_ok
.cam_snap:
        move.w  d0, cam_x_render
.cam_ok:
        ; Interpolate all 55 entity slots into saved buffer + write into entity structs
        lea     G_ENT_FIRST, a0
        lea     ent_prev_buf, a1
        lea     ent_save_buf, a2
        move.w  #G_ENT_COUNT-1, d4
.eloop:
        move.w  $12(a0), (a2)+          ; save true X
        move.w  $14(a0), (a2)+          ; save true Y
        move.b  $10(a0), d0
        bmi.s   .e_skip
        tst.b   1(a1)                   ; prev valid?
        beq.s   .e_skip
        move.b  $0(a0), d0
        and.b   #$80, d0
        cmp.b   (a1), d0                ; facing changed?
        bne.s   .e_skip
        ; X
        move.w  $12(a0), d0
        move.w  2(a1), d1
        move.w  d0, d2
        sub.w   d1, d2
        move.w  d2, d3
        bpl.s   .xdp
        neg.w   d3
.xdp:   cmp.w   #24, d3
        bgt.s   .e_skip
        muls.w  d5, d2
        asr.l   #8, d2
        add.w   d1, d2
        move.w  d2, $12(a0)
        ; Y
        move.w  $14(a0), d0
        move.w  4(a1), d1
        move.w  d0, d2
        sub.w   d1, d2
        move.w  d2, d3
        bpl.s   .ydp
        neg.w   d3
.ydp:   cmp.w   #24, d3
        bgt.s   .e_skip
        muls.w  d5, d2
        asr.l   #8, d2
        add.w   d1, d2
        move.w  d2, $14(a0)
.e_skip:
        addq.l  #6, a1
        adda.w  #24, a0
        dbra    d4, .eloop
        move.b  #1, interp_active
        movem.l (a7)+, d0-d5/a0-a2
        rts
.ai_done:
        move.w  G_CAM_X.l, cam_x_render
        movem.l (a7)+, d0-d5/a0-a2
        rts

restore_interp:
        tst.b   interp_active
        beq.s   .ri_done
        movem.l d4/a0/a2, -(a7)
        lea     G_ENT_FIRST, a0
        lea     ent_save_buf, a2
        move.w  #G_ENT_COUNT-1, d4
.rloop:
        move.w  (a2)+, $12(a0)
        move.w  (a2)+, $14(a0)
        adda.w  #24, a0
        dbra    d4, .rloop
        clr.b   interp_active
        movem.l (a7)+, d4/a0/a2
.ri_done:
        rts

; Compute outdoor widescreen camera cam_x_vis (pixel-identical alignment to stock)
compute_cam_vis:
        movem.l d0-d2/a0, -(a7)
        moveq   #0, d0
        move.b  G_ROOM_ID.l, d0
        cmp.b   #$18, d0
        bhi.s   .ccv_ind
        ; max_scroll = room_w_tbl[room] * 25; max_px = max_scroll + 288
        ; max_vis = min(1488, max_px) - 320
        lea     G_ROOM_W_TB, a0
        moveq   #0, d1
        move.b  (a0, d0.w), d1
        mulu.w  #25, d1
        add.w   #288, d1
        cmp.w   #1488, d1
        ble.s   .w_ok
        move.w  #1488, d1
.w_ok:
        sub.w   #320, d1
        bpl.s   .mv_ok
        moveq   #0, d1
.mv_ok:
        move.w  cam_x_render, d2
        sub.w   #16, d2                 ; keep stock x=16 aligned to widescreen!
        bpl.s   .cl_lo
        moveq   #0, d2
.cl_lo:
        cmp.w   d1, d2
        ble.s   .cl_hi
        move.w  d1, d2
.cl_hi:
        move.w  d2, cam_x_vis
        ; sprite X delta = (cam_x_render - 16) - cam_x_vis
        move.w  cam_x_render, d0
        sub.w   #16, d0
        sub.w   d2, d0
        move.w  d0, spr_x_shift
        movem.l (a7)+, d0-d2/a0
        rts
.ccv_ind:
        clr.w   cam_x_vis
        clr.w   spr_x_shift
        movem.l (a7)+, d0-d2/a0
        rts

; ============================================================================
; Room transition hooks
; ============================================================================
bl_room_load:
        ; Replaces $003cba (was spinning on $7510)
        tst.w   play_active
        beq.s   .rl_stfm
        ; Wait at most for any in-flight VBL flip to finish
.rl_wait:
        tst.w   flip_pending
        bne.s   .rl_wait
        move.b  #1, room_changed_flag
        clr.w   prev_valid_cnt
        move.w  #-1, pf_room0
        move.w  #-1, pf_room1
        move.w  #-1, ind_prev_room
        clr.w   dirty_cnt0
        clr.w   dirty_cnt1
        jmp     G_FN_ROOMLP.l
.rl_stfm:
        btst.b  #0, G_VBL_FLAG.l
        beq.s   .rl_stfm
        jmp     G_FN_ROOMLP.l

bl_ind_built:
        ; Hook at $00472a (right after indoor room built into $68008, 144 B/row x 160)
        ; On STE we still keep $68008 intact and skip flipping to $62608?
        ; Wait: $472a flips rows top<->bottom! Must run it so $62608 is top-down OR
        ; copy $68008 upside-down? Let's check: $1eba copies $62608 forward while writing
        ; screen bottom-to-top ($74f4 + $6df8 downto $a00), so $62608 IS BOTTOM-UP and
        ; $68008 IS TOP-DOWN (row 0 = top row ST y=16)!
        ; That means for STE top-down Blitter, $68008 is ALREADY top-down!
        ; Still execute original $472a only on STfm (saves cycles on STE room entry!).
        tst.w   ste_present
        beq.s   .do_orig
        move.w  #-1, pf_room0
        move.w  #-1, pf_room1
        rts
.do_orig:
        ; Execute displaced $472a..$4735 and continue at $4736
        lea     G_IND_BUF, a0
        movea.l a0, a1
        move.w  #$9f, d7
        jmp     $004736.l

bl_blank:
        ; Replaces $001ef4 (clears backbuffer black on room transition)
        tst.w   ste_present
        beq.s   .blk_stfm
        ; Quick-blank both PF0 and PF1 on room transition? Wait: keep HUD intact, blank PF[draw]
        movem.l d0-d1/a0, -(a7)
        BLT_WAIT
        move.w  #0, BLT_HT.w
        move.w  #0, BLT_SXINC.w
        move.w  #0, BLT_SYINC.w
        move.w  #2, BLT_DXINC.w
        move.w  #2, BLT_DYINC.w
        move.w  #$ffff, BLT_EM1.w
        move.w  #$ffff, BLT_EM2.w
        move.w  #$ffff, BLT_EM3.w
        move.b  #0, BLT_HOP.w
        move.b  #0, BLT_OP.w            ; all zeros (black/color 0 -> actually color 0 is red border!)
        move.b  #0, BLT_SKEW.w
        ; Wait: Black Lamp uses $5538 (plane 0=ffff -> color 1?) for blank!
        ; Check $5538 = ffff 0000 0000 0000 ffff 0000 0000 0000 (color 1 = black!)
        ; Use CPU fast fill of $ffff000000000000 across PF0 & PF1 (or just skip blank and refill on frame!)
        movem.l (a7)+, d0-d1/a0
        rts
.blk_stfm:
        move.l  G_BUF_BACK.l, d0
        eori.l  #$8000, d0
        jmp     $001f00.l

; ============================================================================
; STE Blitter Wait Helper
; ============================================================================
blt_wait:
        btst.b  #7, BLT_CTRL.w
        bne.s   blt_wait
        rts

; ============================================================================
; bl_bg_draw — replaces $001da6 (restores dirty rects + fills edge cols)
; ============================================================================
bl_bg_draw:
        tst.w   ste_present
        beq.w   .bg_stfm
        tst.w   play_active
        beq.w   .bg_stfm

        movem.l d0-d7/a0-a6, -(a7)

        ; Select backbuffer PF base & dirty list
        moveq   #0, d7
        move.b  draw_buf_idx, d7
        bne.s   .sel1
        lea     PF0_BASE, a5
        lea     DIRTY0_ADDR, a4
        move.w  dirty_cnt0, d6
        clr.w   dirty_cnt0
        lea     pf_room0, a3
        lea     pf_cw0, a2
        bra.s   .sel_ok
.sel1:
        lea     PF1_BASE, a5
        lea     DIRTY1_ADDR, a4
        move.w  dirty_cnt1, d6
        clr.w   dirty_cnt1
        lea     pf_room1, a3
        lea     pf_cw1, a2
.sel_ok:
        moveq   #0, d5
        move.b  G_ROOM_ID.l, d5
        cmp.b   #$18, d5
        bhi.w   .bg_indoor

        ; -------------------- OUTDOOR --------------------
        move.w  cam_x_vis, d4
        lsr.w   #4, d4                  ; new_word (0..73)

        cmp.w   (a3), d5                ; room changed on this buffer?
        bne.s   .out_full_refill
        move.w  d4, d0
        sub.w   (a2), d0                ; diff = new_word - old_word
        beq.s   .out_restore_dirty
        move.w  d0, d1
        bpl.s   .diff_pos
        neg.w   d1
.diff_pos:
        cmp.w   #4, d1
        bge.s   .out_full_refill

        ; Restore dirty rects first (for old sprites on this buffer)
        ; Preserve d0 (signed word scroll delta) across out_restore_dirty_list!
        move.w  d0, -(a7)
        bsr.w   out_restore_dirty_list
        move.w  (a7)+, d0
        ; Fill only newly exposed edge column(s)
        tst.w   d0
        bmi.s   .out_fill_left
        ; Scrolled right: fill (old_word+21 .. new_word+20)
        move.w  (a2), d2
        add.w   #21, d2
        move.w  d0, d3
        subq.w  #1, d3
.rf_loop:
        bsr.w   out_fill_col
        addq.w  #1, d2
        dbra    d3, .rf_loop
        bra.s   .out_done

.out_fill_left:
        ; Scrolled left: fill (new_word .. old_word-1)
        move.w  d4, d2
        neg.w   d0
        move.w  d0, d3
        subq.w  #1, d3
.lf_loop:
        bsr.w   out_fill_col
        addq.w  #1, d2
        dbra    d3, .lf_loop
        bra.s   .out_done

.out_restore_dirty:
        bsr.w   out_restore_dirty_list
        bra.s   .out_done

.out_full_refill:
        move.w  d5, (a3)
        move.w  d4, d2
        moveq   #20, d3                 ; 21 columns (0..20)
.ff_loop:
        bsr.w   out_fill_col
        addq.w  #1, d2
        dbra    d3, .ff_loop
.out_done:
        move.w  d4, (a2)
        ; Store active PF base for bl_sprite_draw
        move.l  a5, cur_pf_base
        movem.l (a7)+, d0-d7/a0-a6
        rts

        ; -------------------- INDOOR --------------------
.bg_indoor:
        cmp.w   (a3), d5                ; room changed on this buffer?
        bne.s   .ind_full_refill
        bsr.w   ind_restore_dirty_list
        bra.s   .ind_done

.ind_full_refill:
        move.w  d5, (a3)
        clr.w   (a2)
        bsr.w   ind_fill_full
.ind_done:
        move.l  a5, cur_pf_base
        movem.l (a7)+, d0-d7/a0-a6
        rts

.bg_stfm:
        ; Execute displaced $001da6..$001daf and continue at $001db0
        move.b  G_ROOM_ID.l, d0
        cmp.b   #$18, d0
        jmp     $001db0.l

; ----------------------------------------------------------------------------
; out_fill_col — fill 1 full 16-px column (d2 = world word 0..92) in PF (a5)
; Top 60 rows: sky color 2 ($0000, $ffff, $0000, $0000).
; Bottom 100 rows: copy 3 planes from $62608/$66eb0/$6b758 (stride 186), zero plane 3.
; Preserves d0-d7/a0-a6.
; ----------------------------------------------------------------------------
out_fill_col:
        movem.l d0-d2/a0-a1, -(a7)
        cmp.w   #93, d2
        bcc.w   .ofc_done
        move.w  d2, d0
        lsl.w   #3, d0                  ; PF col offset = d2 * 8
        lea     0(a5, d0.w), a0
        ; Top 60 rows sky color 2 via CPU (faster than Blitter setup for 60 words!)
        moveq   #0, d0
        move.l  #$0000ffff, d1
        moveq   #14, d2                 ; 60 rows unrolled x4 = 15 iters
.sky_lp:
        move.l  d1, (a0)
        move.l  d0, 4(a0)
        move.l  d1, PF_STRIDE(a0)
        move.l  d0, PF_STRIDE+4(a0)
        move.l  d1, PF_STRIDE*2(a0)
        move.l  d0, PF_STRIDE*2+4(a0)
        move.l  d1, PF_STRIDE*3(a0)
        move.l  d0, PF_STRIDE*3+4(a0)
        adda.w  #PF_STRIDE*4, a0
        dbra    d2, .sky_lp

        ; Restore d2 for bottom 100 rows (3 planes from $62608/$66eb0/$6b758)
        move.w  10(a7), d2              ; saved d2.w (movem pushed d0.l, d1.l, d2.l -> +10 is low word of d2)
        add.w   d2, d2                  ; source word byte offset = d2 * 2
        lea     G_OUT_BUF0, a1
        adda.w  d2, a1

        BLT_WAIT
        move.w  #G_OUT_STRD, BLT_SYINC.w
        move.w  #2, BLT_SXINC.w
        move.w  #PF_STRIDE, BLT_DYINC.w
        move.w  #8, BLT_DXINC.w
        move.w  #$ffff, BLT_EM1.w
        move.w  #$ffff, BLT_EM2.w
        move.w  #$ffff, BLT_EM3.w
        move.b  #2, BLT_HOP.w
        move.b  #3, BLT_OP.w            ; SRC
        move.b  #0, BLT_SKEW.w

        ; Plane 0
        move.l  a1, BLT_SADDR.w
        move.l  a0, BLT_DADDR.w
        move.w  #1, BLT_XCNT.w
        move.w  #100, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        BLT_WAIT

        ; Plane 1
        lea     $48a8(a1), a1
        addq.l  #2, a0
        move.l  a1, BLT_SADDR.w
        move.l  a0, BLT_DADDR.w
        move.w  #1, BLT_XCNT.w
        move.w  #100, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        BLT_WAIT

        ; Plane 2
        lea     $48a8(a1), a1
        addq.l  #2, a0
        move.l  a1, BLT_SADDR.w
        move.l  a0, BLT_DADDR.w
        move.w  #1, BLT_XCNT.w
        move.w  #100, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        BLT_WAIT

        ; Plane 3 = 0 (Blitter OP=0)
        addq.l  #2, a0
        move.b  #0, BLT_HOP.w
        move.b  #0, BLT_OP.w
        move.l  a0, BLT_DADDR.w
        move.w  #1, BLT_XCNT.w
        move.w  #100, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
.ofc_done:
        movem.l (a7)+, d0-d2/a0-a1
        rts

; ----------------------------------------------------------------------------
; out_restore_dirty_list — restore dirty rects from sky + 3-plane outdoor source
; Dirty entry (8 B): +0 uint16 world_word, +2 uint16 w_words, +4 uint16 y0, +6 uint16 h
; ----------------------------------------------------------------------------
out_restore_dirty_list:
        tst.w   d6
        beq.w   .ord_done
        subq.w  #1, d6
.ord_loop:
        move.w  (a4)+, d0               ; world_word
        move.w  (a4)+, d1               ; w_words
        move.w  (a4)+, d2               ; y0
        move.w  (a4)+, d3               ; h
        beq.w   .ord_next

        ; Clip to valid world word range [0, 93)
        tst.w   d0
        bpl.s   .ow0
        add.w   d0, d1
        ble.w   .ord_next
        moveq   #0, d0
.ow0:
        move.w  d0, d7
        add.w   d1, d7
        cmp.w   #93, d7
        ble.s   .ow1
        move.w  #93, d1
        sub.w   d0, d1
        ble.w   .ord_next
.ow1:
        ; Top part (y < 60): sky fill color 2
        cmp.w   #60, d2
        bge.s   .ord_land
        move.w  d2, d7
        add.w   d3, d7
        cmp.w   #60, d7
        ble.s   .sky_h_ok
        move.w  #60, d7
.sky_h_ok:
        sub.w   d2, d7                  ; sky_h
        ble.s   .ord_land
        ; Compute PF dst = a5 + d2*192 + d0*8
        move.w  d2, -(a7)
        mulu.w  #PF_STRIDE, d2
        move.w  d0, -(a7)
        lsl.w   #3, d0
        add.w   d0, d2
        lea     0(a5, d2.w), a0
        move.w  (a7)+, d0
        move.w  (a7)+, d2
        ; Fast CPU fill sky_h x w_words
        movem.l d2-d3/d6/a0, -(a7)
        move.l  #$0000ffff, d2
        moveq   #0, d3
        subq.w  #1, d7
.sr_lp:
        movea.l a0, a1
        move.w  d1, d6
        subq.w  #1, d6
.sc_lp:
        move.l  d2, (a1)+
        move.l  d3, (a1)+
        dbra    d6, .sc_lp
        adda.w  #PF_STRIDE, a0
        dbra    d7, .sr_lp
        movem.l (a7)+, d2-d3/d6/a0

.ord_land:
        ; Bottom part (y >= 60)
        move.w  d2, d7
        add.w   d3, d7                  ; y_end
        cmp.w   #60, d7
        ble.w   .ord_next
        cmp.w   #60, d2
        bge.s   .ly0_ok
        moveq   #60, d2
.ly0_ok:
        sub.w   d2, d7                  ; land_h
        ble.w   .ord_next
        sub.w   #60, d2                 ; src_y (0..99)

        ; src off = src_y * 186 + d0 * 2
        move.w  d2, d3
        mulu.w  #G_OUT_STRD, d3
        move.w  d0, -(a7)
        add.w   d0, d0
        add.w   d0, d3
        move.w  (a7)+, d0
        lea     G_OUT_BUF0, a1
        adda.w  d3, a1

        ; dst off = (src_y + 60) * 192 + d0 * 8
        add.w   #60, d2
        mulu.w  #PF_STRIDE, d2
        lsl.w   #3, d0
        add.w   d0, d2
        lea     0(a5, d2.w), a0

        ; Blitter YINC = stride - (w_words - 1) * inc
        move.w  d1, d3
        subq.w  #1, d3
        move.w  d3, d0
        add.w   d0, d0                  ; (w-1)*2
        move.w  #G_OUT_STRD, d2
        sub.w   d0, d2                  ; src_yinc
        lsl.w   #3, d3                  ; (w-1)*8
        move.w  #PF_STRIDE, d0
        sub.w   d3, d0                  ; dst_yinc

        BLT_WAIT
        move.w  #2, BLT_SXINC.w
        move.w  d2, BLT_SYINC.w
        move.w  #8, BLT_DXINC.w
        move.w  d0, BLT_DYINC.w
        move.w  #$ffff, BLT_EM1.w
        move.w  #$ffff, BLT_EM2.w
        move.w  #$ffff, BLT_EM3.w
        move.b  #2, BLT_HOP.w
        move.b  #3, BLT_OP.w
        move.b  #0, BLT_SKEW.w

        move.l  a1, BLT_SADDR.w
        move.l  a0, BLT_DADDR.w
        move.w  d1, BLT_XCNT.w
        move.w  d7, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        BLT_WAIT

        lea     $48a8(a1), a1
        addq.l  #2, a0
        move.l  a1, BLT_SADDR.w
        move.l  a0, BLT_DADDR.w
        move.w  d1, BLT_XCNT.w
        move.w  d7, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        BLT_WAIT

        lea     $48a8(a1), a1
        addq.l  #2, a0
        move.l  a1, BLT_SADDR.w
        move.l  a0, BLT_DADDR.w
        move.w  d1, BLT_XCNT.w
        move.w  d7, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        BLT_WAIT

        addq.l  #2, a0
        move.b  #0, BLT_HOP.w
        move.b  #0, BLT_OP.w
        move.l  a0, BLT_DADDR.w
        move.w  d1, BLT_XCNT.w
        move.w  d7, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
.ord_next:
        dbra    d6, .ord_loop
.ord_done:
        rts

; ----------------------------------------------------------------------------
; ind_fill_full — build 320x160 widescreen indoor PF (a5) from $68008 (144 B/row)
; Cols 1..18 = $68008 cols 0..17; Col 0 = tile col 0 stone; Col 19 = tile col 17 stone!
; ----------------------------------------------------------------------------
ind_fill_full:
        BLT_WAIT
        ; Main 18 cols (72 words) from $68008 -> PF + 8
        move.w  #2, BLT_SXINC.w
        move.w  #2, BLT_SYINC.w         ; 144 - 71*2 = 2
        move.w  #2, BLT_DXINC.w
        move.w  #50, BLT_DYINC.w        ; 192 - 71*2 = 50
        move.w  #$ffff, BLT_EM1.w
        move.w  #$ffff, BLT_EM2.w
        move.w  #$ffff, BLT_EM3.w
        move.b  #2, BLT_HOP.w
        move.b  #3, BLT_OP.w
        move.b  #0, BLT_SKEW.w
        move.l  #G_IND_BUF, BLT_SADDR.w
        lea     8(a5), a0
        move.l  a0, BLT_DADDR.w
        move.w  #72, BLT_XCNT.w
        move.w  #160, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        BLT_WAIT

        ; Repeat left stone column (col 0 of $68008) into PF col 0
        ; and right stone column (col 17 of $68008) into PF col 19
        lea     G_IND_BUF, a0
        movea.l a5, a1
        move.w  #159, d0
.edge_lp:
        move.l  (a0), (a1)
        move.l  4(a0), 4(a1)
        move.l  136(a0), 152(a1)
        move.l  140(a0), 156(a1)
        adda.w  #G_IND_STRD, a0
        adda.w  #PF_STRIDE, a1
        dbra    d0, .edge_lp
        rts

; ----------------------------------------------------------------------------
; ind_restore_dirty_list — restore dirty rects from $68008 + stone edge cols 0/19
; ----------------------------------------------------------------------------
ind_restore_dirty_list:
        tst.w   d6
        beq.w   .ird_done
        subq.w  #1, d6
.ird_loop:
        move.w  (a4)+, d0               ; col0 (0..19)
        move.w  (a4)+, d1               ; w_cols
        move.w  (a4)+, d2               ; y0
        move.w  (a4)+, d3               ; h
        beq.w   .ird_next

        ; Handle col 0 stone edge if touched
        tst.w   d0
        bne.s   .chk_mid
        move.w  d2, d7
        mulu.w  #G_IND_STRD, d7
        lea     G_IND_BUF, a0
        adda.w  d7, a0
        move.w  d2, d7
        mulu.w  #PF_STRIDE, d7
        lea     0(a5, d7.w), a1
        move.w  d3, d7
        subq.w  #1, d7
.l0_lp:
        move.l  (a0), (a1)
        move.l  4(a0), 4(a1)
        adda.w  #G_IND_STRD, a0
        adda.w  #PF_STRIDE, a1
        dbra    d7, .l0_lp
        addq.w  #1, d0
        subq.w  #1, d1
        ble.w   .ird_next

.chk_mid:
        ; Handle col 19 stone edge if touched
        move.w  d0, d7
        add.w   d1, d7
        cmp.w   #20, d7
        blt.s   .do_mid
        move.w  d2, d7
        mulu.w  #G_IND_STRD, d7
        lea     G_IND_BUF+136, a0
        adda.w  d7, a0
        move.w  d2, d7
        mulu.w  #PF_STRIDE, d7
        lea     0(a5, d7.w), a1
        adda.w  #152, a1
        move.w  d3, d7
        subq.w  #1, d7
.r19_lp:
        move.l  (a0), (a1)
        move.l  4(a0), 4(a1)
        adda.w  #G_IND_STRD, a0
        adda.w  #PF_STRIDE, a1
        dbra    d7, .r19_lp
        move.w  #19, d1
        sub.w   d0, d1
        ble.w   .ird_next

.do_mid:
        ; Now d0 in [1..18], d0+d1 <= 19 -> blit d1*4 words from $68008+(d0-1)*8
        move.w  d1, d7
        lsl.w   #2, d7                  ; x_words = d1 * 4
        move.w  d2, -(a7)
        mulu.w  #G_IND_STRD, d2
        move.w  d0, -(a7)
        subq.w  #1, d0
        lsl.w   #3, d0
        add.w   d0, d2
        lea     G_IND_BUF, a0
        adda.w  d2, a0
        move.w  (a7)+, d0
        move.w  (a7)+, d2

        mulu.w  #PF_STRIDE, d2
        lsl.w   #3, d0
        add.w   d0, d2
        lea     0(a5, d2.w), a1

        move.w  d7, d0
        subq.w  #1, d0
        add.w   d0, d0                  ; (x_words - 1) * 2
        move.w  #G_IND_STRD, d1
        sub.w   d0, d1                  ; syinc
        move.w  #PF_STRIDE, d2
        sub.w   d0, d2                  ; dyinc

        BLT_WAIT
        move.w  #2, BLT_SXINC.w
        move.w  d1, BLT_SYINC.w
        move.w  #2, BLT_DXINC.w
        move.w  d2, BLT_DYINC.w
        move.w  #$ffff, BLT_EM1.w
        move.w  #$ffff, BLT_EM2.w
        move.w  #$ffff, BLT_EM3.w
        move.b  #2, BLT_HOP.w
        move.b  #3, BLT_OP.w
        move.b  #0, BLT_SKEW.w
        move.l  a0, BLT_SADDR.w
        move.l  a1, BLT_DADDR.w
        move.w  d7, BLT_XCNT.w
        move.w  d3, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
.ird_next:
        dbra    d6, .ird_loop
.ird_done:
        rts

; ============================================================================
; bl_sidebar — skip sidebar overwrite on STE (hardware ENDMASK clipping handles it!)
; ============================================================================
bl_sidebar:
        tst.w   ste_present
        beq.s   .sb_stfm
        tst.w   play_active
        beq.s   .sb_stfm
        rts
.sb_stfm:
        tst.b   G_BG_CLIP.l
        bne.s   .sb_ret
        jmp     $001d6c.l
.sb_ret:
        rts

; ============================================================================
; Sprite Mask/Flip Cache ($0d8000..$0e7dff, 256-slot open-addressing + 59.5 KB arena)
; Each entry in CACHE_TBL (16 B):
;   +0  long  key (sprite_data_ptr | (flipped<<31))  [0 = empty]
;   +4  long  arena_ptr (points to [mask, p0, p1, p2, p3] each stride=(sw+2)*2*h)
;   +8  word  sw_words (1..4)
;   +10 word  h_rows
;   +12 long  plane_sz (bytes per plane = (sw+2)*2*h)
; ============================================================================
cache_flush:
        movem.l d0/a0, -(a7)
        lea     CACHE_TBL, a0
        move.w  #(CACHE_SLOTS*16)/4-1, d0
.cf_lp:
        clr.l   (a0)+
        dbra    d0, .cf_lp
        move.l  #CACHE_ARENA, cache_ptr
        movem.l (a7)+, d0/a0
        rts

; Lookup or build cached masked (and optionally horizontally flipped) sprite.
; In:  a2 = sprite pixel data ptr (right after w, h header words),
;      d2 = sw_words (1..4), d7 = h_rows, d4 = flipped (0 or 1)
; Out: a3 = CACHE_TBL slot pointer (guaranteed valid)
cache_get:
        movem.l d0-d6/a0-a2/a4-a6, -(a7)
        move.l  a2, d0
        tst.w   d4
        beq.s   .no_fbit
        bset    #31, d0
.no_fbit:
        ; Hash = ((a2 >> 2) ^ (a2 >> 9) ^ d4) & CACHE_MASK
        move.l  a2, d1
        lsr.l   #2, d1
        move.l  d1, d3
        lsr.l   #7, d3
        eor.l   d3, d1
        eor.w   d4, d1
        and.w   #CACHE_MASK, d1
        lsl.w   #4, d1
        lea     CACHE_TBL, a3
        adda.w  d1, a3
        movea.l a3, a6                  ; save initial hashed slot in case of cache_flush
        moveq   #31, d5                 ; up to 32 open-addressing linear probes
.probe:
        move.l  (a3), d3
        beq.s   .miss                   ; empty slot -> insert here
        cmp.l   d0, d3
        bne.s   .probe_next
        cmp.w   8(a3), d2
        bne.s   .probe_next
        cmp.w   10(a3), d7
        bne.s   .probe_next
        addq.l  #1, cache_hits
        movem.l (a7)+, d0-d6/a0-a2/a4-a6
        rts
.probe_next:
        adda.w  #16, a3
        cmpa.l  #CACHE_TBL+CACHE_SLOTS*16, a3
        blo.s   .probe_nw
        lea     CACHE_TBL, a3
.probe_nw:
        dbra    d5, .probe
        ; Probe chain saturated -> flush table & arena and insert at initial hashed slot
        bsr.w   cache_flush
        movea.l a6, a3

.miss:
        addq.l  #1, cache_misses
        ; plane_sz = (sw + 2) * 2 * h_rows; total = plane_sz * 5
        move.w  d2, d3
        addq.w  #2, d3
        add.w   d3, d3                  ; row bytes incl. L+R guard words
        move.w  d3, d5
        mulu.w  d7, d5                  ; plane_sz
        move.l  d5, d6
        lsl.l   #2, d6
        add.l   d5, d6                  ; plane_sz * 5

        move.l  cache_ptr, d1
        add.l   d6, d1
        cmp.l   #CACHE_END, d1
        bls.s   .fit
        ; Arena full -> flush table & arena and restore initial hashed slot
        bsr.w   cache_flush
        movea.l a6, a3
        move.l  cache_ptr, d1
        add.l   d6, d1
.fit:
        movea.l cache_ptr, a0           ; arena base = mask
        move.l  d1, cache_ptr

        move.l  d0, (a3)                ; key
        move.l  a0, 4(a3)               ; arena_ptr
        move.w  d2, 8(a3)               ; sw_words
        move.w  d7, 10(a3)              ; h_rows
        move.l  d5, 12(a3)              ; plane_sz

        ; Build 5 planes: a0=mask, a1=p0, a4=p1, a5=p2, a6=p3
        lea     0(a0, d5.l), a1
        lea     0(a1, d5.l), a4
        lea     0(a4, d5.l), a5
        lea     0(a5, d5.l), a6
        move.l  a3, -(a7)
        lea     G_BITREV, a3            ; 256-byte bit-reversal LUT

        ; Source row stride = sw * 8 bytes (plane-major per row: p0, p1, p2, p3)
        subq.w  #1, d7                  ; row loop counter
.cg_row:
        move.w  #$ffff, (a0)+           ; GUARD_L mask = 1 (preserve bg)
        clr.w   (a1)+                   ; GUARD_L p0..p3 = 0
        clr.w   (a4)+
        clr.w   (a5)+
        clr.w   (a6)+

        tst.w   d4
        bne.s   .cg_row_flip

        ; --- Unflipped row copy + dynamic mask build ---
        move.w  d2, d1
        add.w   d1, d1                  ; sw * 2 bytes per plane
        move.w  d2, d3
        subq.w  #1, d3
.cgu_w:
        move.w  (a2)+, d0               ; p0
        move.w  d0, (a1)+
        move.w  d0, d6
        move.w  -2(a2, d1.w), d0        ; p1
        move.w  d0, (a4)+
        or.w    d0, d6
        move.w  d1, d5
        add.w   d5, d5
        move.w  -2(a2, d5.w), d0        ; p2
        move.w  d0, (a5)+
        or.w    d0, d6
        add.w   d1, d5
        move.w  -2(a2, d5.w), d0        ; p3
        move.w  d0, (a6)+
        or.w    d0, d6
        not.w   d6
        move.w  d6, (a0)+
        dbra    d3, .cgu_w
        ; Advance a2 past p1, p2, p3
        move.w  d1, d5
        add.w   d5, d5
        add.w   d1, d5
        adda.w  d5, a2
        bra.w   .cg_row_end

.cg_row_flip:
        ; --- Flipped row copy (reverse word order + bit-reverse bytes via $3bba) ---
        move.w  d2, d1
        add.w   d1, d1                  ; sw * 2 bytes per plane
        move.w  d2, d3
        subq.w  #1, d3
        move.w  d1, -(a7)
.cgf_w:
        ; Source index = right-to-left: offset (d3 * 2) from start of each plane
        move.w  d3, d5
        add.w   d5, d5
        lea     0(a2, d5.w), a2         ; temp? save a2 via d5
        moveq   #0, d0
        moveq   #0, d6
        ; p0
        move.b  1(a2), d0
        move.b  (a3, d0.w), d6
        lsl.w   #8, d6
        move.b  0(a2), d0
        move.b  (a3, d0.w), d6
        move.w  d6, (a1)+
        move.w  d6, -(a7)               ; save OR accumulator
        ; p1
        adda.w  d1, a2
        moveq   #0, d6
        move.b  1(a2), d0
        move.b  (a3, d0.w), d6
        lsl.w   #8, d6
        move.b  0(a2), d0
        move.b  (a3, d0.w), d6
        move.w  d6, (a4)+
        or.w    d6, (a7)
        ; p2
        adda.w  d1, a2
        moveq   #0, d6
        move.b  1(a2), d0
        move.b  (a3, d0.w), d6
        lsl.w   #8, d6
        move.b  0(a2), d0
        move.b  (a3, d0.w), d6
        move.w  d6, (a5)+
        or.w    d6, (a7)
        ; p3
        adda.w  d1, a2
        moveq   #0, d6
        move.b  1(a2), d0
        move.b  (a3, d0.w), d6
        lsl.w   #8, d6
        move.b  0(a2), d0
        move.b  (a3, d0.w), d6
        move.w  d6, (a6)+
        or.w    d6, (a7)
        move.w  (a7)+, d6
        not.w   d6
        move.w  d6, (a0)+
        ; Restore a2 to row start: sub 3*d1 + d5
        suba.w  d1, a2
        suba.w  d1, a2
        suba.w  d1, a2
        suba.w  d5, a2
        dbra    d3, .cgf_w
        move.w  (a7)+, d1
        ; Advance a2 to next row (4 * d1)
        lsl.w   #2, d1
        adda.w  d1, a2

.cg_row_end:
        move.w  #$ffff, (a0)+           ; GUARD_R mask = 1
        clr.w   (a1)+                   ; GUARD_R p0..p3 = 0
        clr.w   (a4)+
        clr.w   (a5)+
        clr.w   (a6)+
        dbra    d7, .cg_row

        move.l  (a7)+, a3
        movem.l (a7)+, d0-d6/a0-a2/a4-a6
        rts

; ============================================================================
; bl_sprite_draw — replaces $0025a0 (non-HOG STE Blitter + cache + dirty rect)
; ============================================================================
bl_sprite_draw:
        tst.w   ste_present
        beq.w   .sp_stfm
        tst.w   play_active
        beq.w   .sp_stfm

        movem.l d0-d7/a0-a6, -(a7)

        move.b  G_BG_BEHIND.l, d6       ; occluded sprite flag (planes 1..3 only)
        clr.b   G_BG_BEHIND.l
        move.w  d6, spr_behind

        moveq   #0, d4
        tst.b   $0(a0)
        bpl.s   .sp_unflp
        moveq   #1, d4                  ; flipped = 1
.sp_unflp:
        ; Fetch sprite frame pointer, width, height
        moveq   #0, d2
        move.b  $11(a0), d2
        movea.l $0(a0), a2
        asl.w   #2, d2
        and.l   #$1ff, d2
        adda.l  d2, a2
        movea.l (a2), a2
        move.w  (a2)+, d2               ; width (px - 1)
        move.b  d2, $17(a0)
        move.w  (a2)+, d7               ; height (rows)
        move.b  d7, $16(a0)
        tst.w   d7
        ble.w   .sp_done

        ; Compute stock screen X (d0) & Y (d1) matching $25a0 / $2db6 exactly!
        move.w  $14(a0), d1             ; Y
        tst.w   d4
        bne.s   .coord_flip
        move.w  $12(a0), d0             ; unflipped X
        bpl.s   .cf_y
        cmp.w   #-16, d0
        bge.s   .cf_wrap
        add.w   #32, d0
        bpl.s   .cf_y
.cf_wrap:
        add.w   #320, d0
        subq.w  #1, d1
        bra.s   .cf_y

.coord_flip:
        move.w  #320, d0
        sub.w   $12(a0), d0
        move.w  d2, d5
        and.w   #$f0, d5
        add.w   #16, d5
        sub.w   d5, d0
        bpl.s   .cf_y
        cmp.w   #-16, d0
        bge.s   .cf_wrap2
        add.w   #32, d0
        bpl.s   .cf_y
.cf_wrap2:
        add.w   #320, d0
        subq.w  #1, d1

.cf_y:
        ; Check widescreen X shift (outdoor left/right clamp offset)
        add.w   spr_x_shift, d0

        ; Width in words: sw = (d2 >> 4) + 1 (1..4)
        lsr.w   #4, d2
        addq.w  #1, d2
        cmp.w   #4, d2
        ble.s   .sw_ok
        moveq   #4, d2
.sw_ok:
        ; Check/build cached masked (+flipped) sprite BEFORE clipping so cache keys stay full-height!
        bsr.w   cache_get               ; -> a3 = CACHE_TBL slot

        ; Vertical clip: sy = d1 - $28, clip to [0, 160)
        sub.w   #$28, d1
        moveq   #0, d6                  ; src_y_skip
        tst.w   d1
        bpl.s   .vy_ok
        neg.w   d1
        move.w  d1, d6
        moveq   #0, d1
.vy_ok:
        move.w  d1, d3
        add.w   d7, d3                  ; y_end
        cmp.w   #160, d3
        ble.s   .vy2_ok
        sub.w   #160, d3
        sub.w   d3, d7
.vy2_ok:
        sub.w   d6, d7                  ; visible h
        ble.w   .sp_done

        ; Save sprite clip params cleanly in BSS
        move.w  d1, sp_sy
        move.w  d2, sp_sw
        move.w  d6, sp_skip
        move.w  d7, sp_h

        ; Horizontal clip in playfield coordinates:
        ; Outdoors: fine_x = cam_x_vis & 15, visible span = [0, 320), buffer bit x = sx + fine_x
        ; Indoors:  fine_x = 0, visible span = [0, 320)
        move.w  d0, d3                  ; sx (signed, screen px)
        move.w  d2, d5
        lsl.w   #4, d5                  ; sprite_px_w = sw * 16
        add.w   d3, d5                  ; sx_end (excl)
        cmp.w   #320, d3
        bge.w   .sp_done
        tst.w   d5
        ble.w   .sp_done

        moveq   #0, d4
        move.b  G_ROOM_ID.l, d0
        cmp.b   #$18, d0
        bhi.s   .fx_ok
        move.w  cam_x_vis, d4
        and.w   #15, d4
.fx_ok:
        move.w  d3, d0                  ; px0_s = max(0, sx)
        bpl.s   .px0_ok
        moveq   #0, d0
.px0_ok:
        subq.w  #1, d5                  ; px1_s = min(319, sx_end - 1)
        cmp.w   #319, d5
        ble.s   .px1_ok
        move.w  #319, d5
.px1_ok:
        cmp.w   d5, d0
        bgt.w   .sp_done

        ; Bit coords relative to PF display base word
        add.w   d4, d3                  ; bx_unclip = sx + fine_x
        add.w   d4, d0                  ; bx0 = px0_s + fine_x
        add.w   d4, d5                  ; bx1 = px1_s + fine_x

        move.w  d3, d4
        and.w   #15, d4                 ; skew (0..15)
        asr.w   #4, d3                  ; dx0 (signed)

        move.w  d0, d1
        lsr.w   #4, d1                  ; dx0_c (0..20)
        move.w  d5, d2
        lsr.w   #4, d2                  ; dx1_c (0..20)
        move.w  d2, d6
        sub.w   d1, d6
        addq.w  #1, d6                  ; dw (1..5)

        ; Compute ENDMASK1, ENDMASK2, ENDMASK3
        and.w   #15, d0
        move.w  #$ffff, d2
        lsr.w   d0, d2                  ; EM1
        and.w   #15, d5
        moveq   #15, d0
        sub.w   d5, d0
        move.w  #$ffff, d5
        lsl.w   d0, d5                  ; EM3
        cmp.w   #1, d6
        bne.s   .em_multi
        and.w   d5, d2
        move.w  d2, d5
.em_multi:
        move.w  d2, sp_em1
        move.w  d5, sp_em3
        move.w  d6, sp_dw

        ; Source column offset inside padded row [GUARD_L, W0..W_{sw-1}, GUARD_R]
        move.w  d1, d0
        sub.w   d3, d0                  ; left_clip_words (0..sw)
        move.w  sp_sw, d3
        addq.w  #2, d3
        add.w   d3, d3                  ; row_bytes = (sw + 2) * 2
        tst.w   d4
        bne.s   .sk_nz
        ; skew == 0: skip GUARD_L (+1 word), FXSR=0, syinc = row_bytes - (dw-1)*2
        addq.w  #1, d0
        move.b  #0, sp_blt_skew
        move.w  d6, d2
        subq.w  #1, d2
        add.w   d2, d2
        move.w  d3, d7
        sub.w   d2, d7
        bra.s   .sk_done
.sk_nz:
        ; skew != 0: start at left_clip_words (0 = GUARD_L), FXSR=$80, syinc = row_bytes - dw*2
        or.b    #$80, d4
        move.b  d4, sp_blt_skew
        move.w  d6, d2
        add.w   d2, d2
        move.w  d3, d7
        sub.w   d2, d7
.sk_done:
        move.w  d7, sp_syinc
        ; src_off = sp_skip * row_bytes + d0 * 2
        move.w  sp_skip, d2
        mulu.w  d3, d2
        add.w   d0, d0
        add.w   d0, d2                  ; d2.l = src_off (unsigned word -> long!)
        and.l   #$ffff, d2

        ; World column col0 = dx0_c (+ cam_x_vis>>4 outdoors)
        moveq   #0, d0
        move.b  G_ROOM_ID.l, d0
        cmp.b   #$18, d0
        bhi.s   .col_ind
        move.w  cam_x_vis, d0
        lsr.w   #4, d0
        add.w   d0, d1
.col_ind:
        ; Record dirty rect (col0=d1, w_cols=d6, y0=sp_sy, h=sp_h)
        tst.b   draw_buf_idx
        bne.s   .rec1
        move.w  dirty_cnt0, d0
        cmp.w   #DIRTY_MAX, d0
        bge.s   .rec_done
        lea     DIRTY0_ADDR, a1
        lsl.w   #3, d0
        adda.w  d0, a1
        move.w  d1, (a1)+
        move.w  d6, (a1)+
        move.w  sp_sy, (a1)+
        move.w  sp_h, (a1)+
        addq.w  #1, dirty_cnt0
        bra.s   .rec_done
.rec1:
        move.w  dirty_cnt1, d0
        cmp.w   #DIRTY_MAX, d0
        bge.s   .rec_done
        lea     DIRTY1_ADDR, a1
        lsl.w   #3, d0
        adda.w  d0, a1
        move.w  d1, (a1)+
        move.w  d6, (a1)+
        move.w  sp_sy, (a1)+
        move.w  sp_h, (a1)+
        addq.w  #1, dirty_cnt1
.rec_done:
        ; Destination base = cur_pf_base + sp_sy * PF_STRIDE + col0 * 8
        movea.l cur_pf_base, a1
        move.w  sp_sy, d0
        mulu.w  #PF_STRIDE, d0
        adda.l  d0, a1
        lsl.w   #3, d1
        adda.w  d1, a1                  ; a1 = dst plane 0

        ; dst_yinc = PF_STRIDE - (dw - 1) * 8
        move.w  d6, d0
        subq.w  #1, d0
        lsl.w   #3, d0
        move.w  #PF_STRIDE, d4
        sub.w   d0, d4                  ; d4 = dst_yinc

        ; Source plane pointers from cache entry a3
        movea.l 4(a3), a2               ; mask base
        adda.l  d2, a2                  ; mask + src_off
        move.l  12(a3), d5              ; plane_sz
        move.w  sp_h, d7

        ; Configure shared Blitter registers once
        BLT_WAIT
        move.w  #2, BLT_SXINC.w
        move.w  sp_syinc, BLT_SYINC.w
        move.w  #8, BLT_DXINC.w
        move.w  d4, BLT_DYINC.w
        move.w  sp_em1, BLT_EM1.w
        move.w  #$ffff, BLT_EM2.w
        move.w  sp_em3, BLT_EM3.w
        move.b  #2, BLT_HOP.w
        move.b  sp_blt_skew, BLT_SKEW.w

        ; --- MASK PASS (OP=1: SRC & DST) ---
        move.b  #1, BLT_OP.w
        tst.w   spr_behind
        bne.s   .msk_p1
        move.l  a2, BLT_SADDR.w
        move.l  a1, BLT_DADDR.w
        move.w  d6, BLT_XCNT.w
        move.w  d7, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        BLT_WAIT
.msk_p1:
        move.l  a2, BLT_SADDR.w
        lea     2(a1), a0
        move.l  a0, BLT_DADDR.w
        move.w  d6, BLT_XCNT.w
        move.w  d7, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        BLT_WAIT

        move.l  a2, BLT_SADDR.w
        lea     4(a1), a0
        move.l  a0, BLT_DADDR.w
        move.w  d6, BLT_XCNT.w
        move.w  d7, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        BLT_WAIT

        move.l  a2, BLT_SADDR.w
        lea     6(a1), a0
        move.l  a0, BLT_DADDR.w
        move.w  d6, BLT_XCNT.w
        move.w  d7, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        BLT_WAIT

        ; --- DATA PASS (OP=7: SRC | DST) ---
        move.b  #7, BLT_OP.w
        adda.l  d5, a2                  ; p0
        tst.w   spr_behind
        bne.s   .dat_p1
        move.l  a2, BLT_SADDR.w
        move.l  a1, BLT_DADDR.w
        move.w  d6, BLT_XCNT.w
        move.w  d7, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        BLT_WAIT
.dat_p1:
        adda.l  d5, a2                  ; p1
        move.l  a2, BLT_SADDR.w
        lea     2(a1), a0
        move.l  a0, BLT_DADDR.w
        move.w  d6, BLT_XCNT.w
        move.w  d7, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        BLT_WAIT

        adda.l  d5, a2                  ; p2
        move.l  a2, BLT_SADDR.w
        lea     4(a1), a0
        move.l  a0, BLT_DADDR.w
        move.w  d6, BLT_XCNT.w
        move.w  d7, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        BLT_WAIT

        adda.l  d5, a2                  ; p3
        move.l  a2, BLT_SADDR.w
        lea     6(a1), a0
        move.l  a0, BLT_DADDR.w
        move.w  d6, BLT_XCNT.w
        move.w  d7, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w
        ; Leave last non-HOG blit running in background (overlaps next sprite's CPU cache lookup!)

.sp_done:
        movem.l (a7)+, d0-d7/a0-a6
        rts
.sp_stfm:
        tst.b   $0(a0)
        bmi.s   .sp_stfm_flp
        jmp     $0025a8.l
.sp_stfm_flp:
        jmp     $002db6.l

; ============================================================================
; Clean data & BSS
; ============================================================================
bl_title_credit:
        movem.l d0-d7/a0-a6, -(a7)
        lea     $ffff8240.w, a0
        moveq   #1, d4
        move.w  #$7fff, d5
        moveq   #0, d3
.pal_loop:
        move.w  (a0)+, d0
        move.w  d0, d1
        and.w   #7, d1
        move.w  d0, d2
        lsr.w   #4, d2
        and.w   #7, d2
        add.w   d2, d1
        lsr.w   #8, d0
        and.w   #7, d0
        add.w   d0, d1
        cmp.w   d5, d1
        bge.s   .pal_next
        move.w  d1, d5
        move.w  d3, d4
.pal_next:
        addq.w  #1, d3
        cmp.w   #16, d3
        blt.s   .pal_loop
        move.w  d4, a6

        move.l  #$070000 + 6*160, d0
        bsr.s   .draw_on_buf
        move.l  #$078000 + 6*160, d0
        bsr.s   .draw_on_buf
        movem.l (a7)+, d0-d7/a0-a6
        rts

.draw_on_buf:
        movea.l d0, a5
        lea     credit_str(pc), a0
        moveq   #100, d6
.ch_loop:
        moveq   #0, d0
        move.b  (a0)+, d0
        beq.w   .done
        lea     font_4x5(pc), a1
        sub.w   #32, d0
        bmi.s   .next_ch
        cmp.w   #96, d0
        bge.s   .next_ch
        mulu.w  #5, d0
        adda.w  d0, a1
        moveq   #4, d5
        movea.l a5, a2
.row_loop:
        move.b  (a1)+, d1
        moveq   #3, d4
        move.w  d6, d2
.col_loop:
        btst    d4, d1
        beq.s   .skip_px
        move.w  d2, d3
        lsr.w   #4, d3
        lsl.w   #3, d3
        move.w  d2, d7
        and.w   #15, d7
        move.w  #$8000, d0
        lsr.w   d7, d0
        not.w   d0
        and.w   d0, 0(a2, d3.w)
        and.w   d0, 2(a2, d3.w)
        and.w   d0, 4(a2, d3.w)
        and.w   d0, 6(a2, d3.w)
        not.w   d0
        move.w  a6, d7
        btst    #0, d7
        beq.s   .np0
        or.w    d0, 0(a2, d3.w)
.np0:   btst    #1, d7
        beq.s   .np1
        or.w    d0, 2(a2, d3.w)
.np1:   btst    #2, d7
        beq.s   .np2
        or.w    d0, 4(a2, d3.w)
.np2:   btst    #3, d7
        beq.s   .np3
        or.w    d0, 6(a2, d3.w)
.np3:
.skip_px:
        addq.w  #1, d2
        dbra    d4, .col_loop
        adda.w  #160, a2
        dbra    d5, .row_loop
.next_ch:
        addq.w  #5, d6
        bra.w   .ch_loop
.done:
        rts

; ============================================================================
; Phase 2 — 4-Channel Stereo STE DMA Audio Engine (BLAUD.BIN @ $0cf800)
;   Ch 0: Harpsichord/Lute (L-weighted)
;   Ch 1: Woodwind/Strings (R-weighted)
;   Ch 2: Bass Lute/Organ  (center)
;   Ch 3: Sampled PCM SFX  (center, saturated)
;   Title: 12,517 Hz (4 x 500 B ring), Gameplay: 6,258.5 Hz (4 x 250 B ring)
; ============================================================================
dma_init:
        tst.w   has_dma
        beq.w   .di_no
        tst.w   cpu_020
        bne.w   .di_no
        cmp.l   #'BLAU', BLAUD_BASE.l
        bne.w   .di_no

        ; Silence YM2149 once (keep Port A/B direction bits 6..7 = 1 so FDC drive select is safe!)
        move.b  #7, YM_SEL.w
        move.b  #$ff, YM_DAT.w
        move.b  #8, YM_SEL.w
        move.b  #0, YM_DAT.w
        move.b  #9, YM_SEL.w
        move.b  #0, YM_DAT.w
        move.b  #10, YM_SEL.w
        move.b  #0, YM_DAT.w

        ; Initialize LMC1992 Microwire volume/tone/mix with safe timeout
        move.w  #$04e8, d0              ; Master volume 0 dB (40)
        bsr.w   .mw_send
        move.w  #$0554, d0              ; Left volume 0 dB (20)
        bsr.w   .mw_send
        move.w  #$0514, d0              ; Right volume 0 dB (20)
        bsr.w   .mw_send
        move.w  #$0486, d0              ; Treble 0 dB (6)
        bsr.w   .mw_send
        move.w  #$0446, d0              ; Bass 0 dB (6)
        bsr.w   .mw_send
        move.w  #$0401, d0              ; Mix DMA + YM (YM silenced)
        bsr.w   .mw_send

        ; Cache BLAUD.BIN header pointers
        lea     BLAUD_BASE, a0
        move.l  $08(a0), aud_waves
        move.l  $0c(a0), aud_noise
        move.l  $10(a0), aud_vol
        move.l  $14(a0), aud_plut
        move.l  $18(a0), aud_sdesc

        ; Clear voice & SFX state
        clr.w   v0_vol
        clr.w   v1_vol
        clr.w   v2_vol
        clr.w   v0_step
        clr.w   v1_step
        clr.w   v2_step
        clr.b   v0_is_noise
        clr.b   v1_is_noise
        clr.b   v2_is_noise
        clr.b   v0_frac
        clr.b   v1_frac
        clr.b   v2_frac
        clr.b   v0_idx
        clr.b   v1_idx
        clr.b   v2_idx
        clr.w   noise_off
        clr.w   sfx_rem
        clr.b   sfx_frac
        clr.b   sfx_prio
        clr.w   sfx_vol
        clr.w   sfx_step

        move.w  #1, dma_active
        moveq   #1, d0                  ; Title mode: 12,517 Hz stereo
        bsr.w   dma_set_rate
.di_no:
        rts

.mw_send:
        move.w  #2000, d1
.mw_pre:
        cmp.w   #$07ff, MW_MASK.w
        beq.s   .mw_go
        dbra    d1, .mw_pre
        rts
.mw_go:
        move.w  #$07ff, MW_MASK.w
        move.w  d0, MW_DATA.w
        move.w  #2000, d1
.mw_post:
        cmp.w   #$07ff, MW_MASK.w
        beq.s   .mw_done
        dbra    d1, .mw_post
.mw_done:
        rts

; dma_set_rate — d0.w = 0 (6,258.5 Hz gameplay) or 1 (12,517 Hz title)
dma_set_rate:
        movem.l d0-d2/a0, -(a7)
        move.w  sr, -(a7)
        move.w  #$2700, sr
        clr.b   DMA_CTRL.w
        and.w   #1, d0
        move.w  d0, dma_rate_mode

        ; Clear first 2,000 B of DMA_RING
        lea     DMA_RING, a0
        move.w  #499, d1
.dsr_clr:
        clr.l   (a0)+
        dbra    d1, .dsr_clr

        ; Program DMA start = DMA_RING, end = DMA_RING + ring_bytes
        move.l  #DMA_RING, d1
        move.b  d1, DMA_BLO.w
        lsr.l   #8, d1
        move.b  d1, DMA_BMD.w
        lsr.w   #8, d1
        move.b  d1, DMA_BHI.w

        move.l  #DMA_RING+DMA_CH_LO*8, d1   ; 4 * 250 B = 1,000 B
        tst.w   d0
        beq.s   .dsr_endok
        move.l  #DMA_RING+DMA_CH_HI*8, d1   ; 4 * 500 B = 2,000 B
.dsr_endok:
        move.b  d1, DMA_ELO.w
        lsr.l   #8, d1
        move.b  d1, DMA_EMD.w
        lsr.w   #8, d1
        move.b  d1, DMA_EHI.w

        move.b  d0, DMA_MODE.w          ; $00 = 6.25 kHz stereo, $01 = 12.5 kHz stereo
        move.w  #2, dma_write_q
        move.b  #3, DMA_CTRL.w          ; Play + repeat loop
        move.w  (a7)+, sr
        movem.l (a7)+, d0-d2/a0
        rts

; bl_sfx_trig — replaces $001a22 (14 B); d7.w = SFX ID 0..31
bl_sfx_trig:
        tst.w   dma_active
        beq.w   .st_stfm
        tst.b   $007504.l               ; muted via K?
        beq.s   .st_ret
        cmp.w   #32, d7
        bcc.s   .st_ret

        movem.l d0-d2/a1, -(a7)
        move.w  d7, d0
        mulu.w  #12, d0
        movea.l aud_sdesc, a1
        adda.w  d0, a1                  ; +0 addr.l, +4 len.w, +6 step.w, +8 vol.b, +9 prio.b
        move.w  sr, -(a7)
        move.w  #$2500, sr              ; IPL 5: masks VBL (IPL 4), leaves Timer B (IPL 6) unblocked!
        move.b  9(a1), d1               ; new prio
        tst.w   sfx_rem
        beq.s   .st_load
        cmp.b   sfx_prio, d1
        blo.s   .st_skip
.st_load:
        move.l  0(a1), sfx_ptr
        move.w  4(a1), sfx_rem
        clr.b   sfx_frac
        move.w  6(a1), d0
        tst.w   dma_rate_mode
        beq.s   .st_stpok
        lsr.w   #1, d0
.st_stpok:
        move.w  d0, sfx_step
        moveq   #0, d0
        move.b  8(a1), d0
        and.w   #$0f, d0
        move.w  d0, sfx_vol
        move.b  d1, sfx_prio
        addq.l  #1, sfx_triggers
.st_skip:
        move.w  (a7)+, sr
        movem.l (a7)+, d0-d2/a1
.st_ret:
        rts
.st_stfm:
        lea     $001aa0.l, a6
        move.b  #1, (a6, d7.w)
        rts

; bl_audio_ym — replaces $00a82a (6 B); a6 = $b1fa (voices at +$00, +$20, +$40)
bl_audio_ym:
        tst.w   dma_active
        beq.w   .ym_stfm

        movem.l d0-d7/a0-a3, -(a7)
        move.b  $00b16b.l, d6           ; mixer (bits 0..2 tone off, 3..5 noise off)
        move.b  $00b16a.l, d5           ; noise period (0..31)
        and.w   #$1f, d5
        movea.l aud_plut, a0
        move.w  dma_rate_mode, d7

        ; Voice 0 (offset $00)
        moveq   #0, d4
        lea     v0_vol, a1
        lea     v0_step, a2
        lea     v0_is_noise, a3
        bsr.s   .read_voice
        ; Voice 1 (offset $20)
        lea     $20(a6), a6
        moveq   #1, d4
        lea     v1_vol, a1
        lea     v1_step, a2
        lea     v1_is_noise, a3
        bsr.s   .read_voice
        ; Voice 2 (offset $40)
        lea     $20(a6), a6
        moveq   #2, d4
        lea     v2_vol, a1
        lea     v2_step, a2
        lea     v2_is_noise, a3
        bsr.s   .read_voice

        movem.l (a7)+, d0-d7/a0-a3
        rts

.read_voice:
        moveq   #0, d0
        move.b  5(a6), d0
        and.w   #$0f, d0                ; vol 0..15
        beq.s   .rv_off
        move.w  d4, d3
        addq.w  #3, d3                  ; noise bit = v + 3
        btst    d4, d6                  ; tone disabled if bit set
        seq     d1                      ; d1 = $ff if tone_on
        btst    d3, d6                  ; noise disabled if bit set
        seq     d2                      ; d2 = $ff if noise_on
        tst.b   d1
        bne.s   .rv_tone
        tst.b   d2
        beq.s   .rv_off
        ; Noise-only voice
        move.w  d0, (a1)
        move.b  #1, (a3)
        moveq   #32, d0
        sub.w   d5, d0
        lsl.w   #6, d0
        tst.w   d7
        beq.s   .rv_nstp
        lsr.w   #1, d0
.rv_nstp:
        move.w  d0, (a2)
        rts
.rv_tone:
        move.w  d0, (a1)
        clr.b   (a3)
        move.w  0(a6), d0               ; big-endian YM period word
        and.w   #$0fff, d0
        lsr.w   #1, d0                  ; index = period >> 1 (0..2047)
        add.w   d0, d0                  ; byte offset in word LUT
        move.w  0(a0, d0.w), d0         ; 8.8 phase step @ 6,258.5 Hz
        tst.w   d7
        beq.s   .rv_tstp
        lsr.w   #1, d0                  ; halve for 12,517 Hz title mode
.rv_tstp:
        move.w  d0, (a2)
        rts
.rv_off:
        clr.w   (a1)
        clr.w   (a2)
        clr.b   (a3)
        rts

.ym_stfm:
        clr.l   d4
        move.b  1(a6), d5
        jmp     $00a830.l

; dma_vbl_service — fill up to 2 ahead quadrants of the 4-chunk stereo DMA ring
dma_vbl_service:
        movem.l d0-d7/a0-a3, -(a7)

        ; Select chunk params: d5 = chunk_frames (125/250), d6 = chunk_bytes (250/500)
        tst.w   dma_rate_mode
        bne.s   .dvs_hi
        move.w  #DMA_CH_LO, d5
        move.w  #DMA_CH_LO*2, d6
        move.l  #DMA_CH_LO*8, d4
        bra.s   .dvs_rd
.dvs_hi:
        move.w  #DMA_CH_HI, d5
        move.w  #DMA_CH_HI*2, d6
        move.l  #DMA_CH_HI*8, d4

        ; Read live 24-bit hardware DMA pointer with mid-byte consistency guard
.dvs_rd:
        move.b  DMA_CMD.w, d1
        move.b  DMA_CHI.w, d0
        move.b  DMA_CLO.w, d2
        cmp.b   DMA_CMD.w, d1
        bne.s   .dvs_rd
        and.l   #$ff, d0
        swap    d0
        and.w   #$ff, d1
        lsl.w   #8, d1
        or.w    d1, d0
        and.w   #$ff, d2
        or.w    d2, d0
        sub.l   #DMA_RING, d0
        bmi.s   .pq0
        cmp.l   d4, d0
        bge.s   .pq0
        divu.w  d6, d0
        and.w   #3, d0
        bra.s   .pq_ok
.pq0:
        moveq   #0, d0
.pq_ok:
        move.w  d0, dma_play_q
        move.w  d5, dma_cur_frames
        move.w  d6, dma_cur_bytes

        moveq   #1, d7                  ; max 2 quadrants per VBL
.q_loop:
        move.w  dma_write_q, d0
        cmp.w   dma_play_q, d0
        beq.w   .dvs_done
        move.w  d7, -(a7)

        ; a0 = DMA_RING + dma_write_q * chunk_bytes
        mulu.w  dma_cur_bytes, d0
        lea     DMA_RING, a0
        adda.w  d0, a0

        ; Advance global noise_off (mod 2048, page-aligned to 256 B)
        move.w  noise_off, d0
        add.w   dma_cur_frames, d0
        and.w   #$0700, d0
        move.w  d0, noise_off

        ; ---- Pass 0: Ch 0 (Harpsichord/Lute, L-weighted: L=s0, R=s0>>1) ----
        move.w  v0_vol, d0
        beq.w   .p0_clr
        tst.b   v0_is_noise
        bne.w   .p0_noise
        ; Fast 1-lookup pre-scaled wavetable path (ch 0 at +$0000)
        lsl.w   #8, d0
        movea.l aud_waves, a1
        adda.w  d0, a1
        move.b  v0_frac, d0
        moveq   #0, d1
        move.b  v0_idx, d1
        move.w  v0_step, d3
        move.b  d3, d2                  ; step_lo
        lsr.w   #8, d3                  ; step_hi
        moveq   #24, d6                 ; 125 / 5 - 1 (mode 0)
        tst.w   dma_rate_mode
        beq.s   .p0_cnt
        moveq   #49, d6                 ; 250 / 5 - 1 (mode 1)
.p0_cnt:
        movea.l a0, a3
.p0_lp:
        rept    5
        add.b   d2, d0
        addx.b  d3, d1
        move.b  0(a1, d1.w), d5
        move.b  d5, (a3)+
        asr.b   #1, d5
        move.b  d5, (a3)+
        endr
        dbra    d6, .p0_lp
        move.b  d0, v0_frac
        move.b  d1, v0_idx
        bra.w   .pass1
.p0_noise:
        movea.l aud_noise, a1
        adda.w  noise_off, a1
        lsl.w   #8, d0
        movea.l aud_vol, a2
        adda.w  d0, a2
        move.b  v0_frac, d0
        moveq   #0, d1
        move.b  v0_idx, d1
        move.w  v0_step, d3
        move.b  d3, d2
        lsr.w   #8, d3
        moveq   #0, d4
        move.w  dma_cur_frames, d6
        subq.w  #1, d6
        movea.l a0, a3
.p0_nlp:
        add.b   d2, d0
        addx.b  d3, d1
        move.b  0(a1, d1.w), d4
        move.b  0(a2, d4.w), d5
        move.b  d5, (a3)+
        asr.b   #1, d5
        move.b  d5, (a3)+
        dbra    d6, .p0_nlp
        move.b  d0, v0_frac
        move.b  d1, v0_idx
        bra.w   .pass1
.p0_clr:
        movea.l a0, a3
        move.w  dma_cur_bytes, d6
        lsr.w   #1, d6                  ; even byte count -> words
        subq.w  #1, d6
.p0_z:
        clr.w   (a3)+
        dbra    d6, .p0_z

        ; ---- Pass 1: Ch 1 (Woodwind/Strings, R-weighted: L+=s1>>1, R+=s1) ----
.pass1:
        move.w  v1_vol, d0
        beq.w   .pass2
        tst.b   v1_is_noise
        bne.w   .p1_noise
        ; Fast 1-lookup pre-scaled wavetable path (ch 1 at +$1000)
        lsl.w   #8, d0
        movea.l aud_waves, a1
        adda.w  #$1000, a1
        adda.w  d0, a1
        move.b  v1_frac, d0
        moveq   #0, d1
        move.b  v1_idx, d1
        move.w  v1_step, d3
        move.b  d3, d2
        lsr.w   #8, d3
        moveq   #24, d6
        tst.w   dma_rate_mode
        beq.s   .p1_cnt
        moveq   #49, d6
.p1_cnt:
        movea.l a0, a3
.p1_lp:
        rept    5
        add.b   d2, d0
        addx.b  d3, d1
        move.b  0(a1, d1.w), d5
        move.b  d5, d4
        asr.b   #1, d4
        add.b   d4, (a3)+
        add.b   d5, (a3)+
        endr
        dbra    d6, .p1_lp
        move.b  d0, v1_frac
        move.b  d1, v1_idx
        bra.w   .pass2
.p1_noise:
        movea.l aud_noise, a1
        adda.w  noise_off, a1
        lsl.w   #8, d0
        movea.l aud_vol, a2
        adda.w  d0, a2
        move.b  v1_frac, d0
        moveq   #0, d1
        move.b  v1_idx, d1
        move.w  v1_step, d3
        move.b  d3, d2
        lsr.w   #8, d3
        moveq   #0, d4
        move.w  dma_cur_frames, d6
        subq.w  #1, d6
        movea.l a0, a3
.p1_nlp:
        add.b   d2, d0
        addx.b  d3, d1
        move.b  0(a1, d1.w), d4
        move.b  0(a2, d4.w), d5
        move.b  d5, d4
        asr.b   #1, d4
        add.b   d4, (a3)+
        add.b   d5, (a3)+
        dbra    d6, .p1_nlp
        move.b  d0, v1_frac
        move.b  d1, v1_idx

        ; ---- Pass 2: Ch 2 (Bass Lute/Organ, center: L+=s2, R+=s2) ----
.pass2:
        move.w  v2_vol, d0
        beq.w   .pass3
        tst.b   v2_is_noise
        bne.w   .p2_noise
        ; Fast 1-lookup pre-scaled wavetable path (ch 2 at +$2000)
        lsl.w   #8, d0
        movea.l aud_waves, a1
        adda.w  #$2000, a1
        adda.w  d0, a1
        move.b  v2_frac, d0
        moveq   #0, d1
        move.b  v2_idx, d1
        move.w  v2_step, d3
        move.b  d3, d2
        lsr.w   #8, d3
        moveq   #24, d6
        tst.w   dma_rate_mode
        beq.s   .p2_cnt
        moveq   #49, d6
.p2_cnt:
        movea.l a0, a3
.p2_lp:
        rept    5
        add.b   d2, d0
        addx.b  d3, d1
        move.b  0(a1, d1.w), d5
        add.b   d5, (a3)+
        add.b   d5, (a3)+
        endr
        dbra    d6, .p2_lp
        move.b  d0, v2_frac
        move.b  d1, v2_idx
        bra.w   .pass3
.p2_noise:
        movea.l aud_noise, a1
        adda.w  noise_off, a1
        lsl.w   #8, d0
        movea.l aud_vol, a2
        adda.w  d0, a2
        move.b  v2_frac, d0
        moveq   #0, d1
        move.b  v2_idx, d1
        move.w  v2_step, d3
        move.b  d3, d2
        lsr.w   #8, d3
        moveq   #0, d4
        move.w  dma_cur_frames, d6
        subq.w  #1, d6
        movea.l a0, a3
.p2_nlp:
        add.b   d2, d0
        addx.b  d3, d1
        move.b  0(a1, d1.w), d4
        move.b  0(a2, d4.w), d5
        add.b   d5, (a3)+
        add.b   d5, (a3)+
        dbra    d6, .p2_nlp
        move.b  d0, v2_frac
        move.b  d1, v2_idx

        ; ---- Pass 3: Ch 3 (Pre-scaled PCM SFX, center, mathematically clip-free <= 127) ----
.pass3:
        move.w  sfx_rem, d7
        beq.w   .q_adv
        movea.l sfx_ptr, a1
        movea.l a0, a3
        tst.w   dma_rate_mode
        bne.s   .p3_hi
        ; Gameplay 6,258.5 Hz fast path (1:1 byte-per-sample, zero lookup, zero clamp!)
        move.w  dma_cur_frames, d6
        cmp.w   d7, d6
        ble.s   .p3_cntok
        move.w  d7, d6
.p3_cntok:
        sub.w   d6, d7
        move.w  d7, sfx_rem
        bne.s   .p3_keepp
        clr.b   sfx_prio
.p3_keepp:
        subq.w  #1, d6
.p3_lo:
        move.b  (a1)+, d5
        add.b   d5, (a3)+
        add.b   d5, (a3)+
        dbra    d6, .p3_lo
        move.l  a1, sfx_ptr
        bra.w   .q_adv

.p3_hi:
        ; Title 12,517 Hz path (step = 128 = 0.5x, pre-scaled clip-free)
        move.b  sfx_frac, d0
        move.w  sfx_step, d3
        move.b  d3, d2                  ; step_lo
        lsr.w   #8, d3                  ; step_hi
        move.w  dma_cur_frames, d6
        subq.w  #1, d6
.p3_hlp:
        move.b  (a1), d5
        add.b   d5, (a3)+
        add.b   d5, (a3)+
        add.b   d2, d0                  ; frac += step_lo (sets X)
        moveq   #0, d1
        addx.b  d3, d1                  ; advance 0..2 bytes
        adda.w  d1, a1
        sub.w   d1, d7
        ble.s   .p3_end
        dbra    d6, .p3_hlp
        move.l  a1, sfx_ptr
        move.w  d7, sfx_rem
        move.b  d0, sfx_frac
        bra.s   .q_adv
.p3_end:
        clr.w   sfx_rem
        clr.b   sfx_prio

.q_adv:
        addq.l  #1, dma_ticks
        move.w  dma_write_q, d0
        addq.w  #1, d0
        and.w   #3, d0
        move.w  d0, dma_write_q
        move.w  (a7)+, d7
        dbra    d7, .q_loop
.dvs_done:
        movem.l (a7)+, d0-d7/a0-a3
        rts

credit_str:
        dc.b    'enhanced by dad_prg v1.0', 0
        even

font_4x5:
        dcb.b   (46-32)*5, 0
        dc.b    $0,$0,$0,$0,$4          ; '.'
        dc.b    $0,$0,$0,$0,$0          ; '/'
        dc.b    $6,$9,$9,$9,$6          ; '0'
        dc.b    $2,$6,$2,$2,$7          ; '1'
        dcb.b   (95-50)*5, 0
        dc.b    $0,$0,$0,$0,$F          ; '_'
        dcb.b   5, 0
        dc.b    $0,$6,$9,$F,$9          ; 'a'
        dc.b    $8,$E,$9,$9,$E          ; 'b'
        dc.b    $0,$7,$8,$8,$7          ; 'c'
        dc.b    $1,$7,$9,$9,$7          ; 'd'
        dc.b    $0,$6,$F,$8,$7          ; 'e'
        dcb.b   5, 0
        dc.b    $0,$7,$9,$7,$1          ; 'g'
        dc.b    $8,$E,$9,$9,$9          ; 'h'
        dcb.b   5*5, 0
        dc.b    $0,$E,$9,$9,$9          ; 'n'
        dcb.b   5, 0
        dc.b    $0,$E,$9,$E,$8          ; 'p'
        dcb.b   5, 0
        dc.b    $0,$7,$8,$8,$8          ; 'r'
        dcb.b   3*5, 0
        dc.b    $0,$9,$9,$6,$6          ; 'v'
        dcb.b   2*5, 0
        dc.b    $0,$9,$7,$1,$6          ; 'y'
        dcb.b   6*5, 0
        even

; ============================================================================
; Runtime BSS (zeroed in bl_ste_init)
; ============================================================================
bss_start:
world_acc:      ds.w    1
world_period:   ds.w    1
interp_frac:    ds.w    1
flip_pending:   ds.w    1
last_present_vbl: ds.l  1
pend_pf_addr:   ds.l    1
pend_fine_x:    ds.b    1
pend_linewid:   ds.b    1
pend_buf_idx:   ds.b    1
draw_buf_idx:   ds.b    1
disp_buf_idx:   ds.b    1
room_changed_flag: ds.b 1
interp_active:  ds.b    1
prev_room_id:   ds.b    1
prev_valid_cnt: ds.w    1
prev_cam_x:     ds.w    1
saved_cam_x:    ds.w    1
spr_x_shift:    ds.w    1
spr_behind:     ds.w    1
pf_room0:       ds.w    1
pf_room1:       ds.w    1
pf_cw0:         ds.w    1
pf_cw1:         ds.w    1
ind_prev_room:  ds.w    1
dirty_cnt0:     ds.w    1
dirty_cnt1:     ds.w    1
cur_pf_base:    ds.l    1
cache_ptr:      ds.l    1
ent_prev_buf:   ds.b    G_ENT_COUNT*6   ; 330 B
ent_save_buf:   ds.b    G_ENT_COUNT*4   ; 220 B
                even
sp_sy:          ds.w    1
sp_sw:          ds.w    1
sp_skip:        ds.w    1
sp_h:           ds.w    1
sp_dw:          ds.w    1
sp_em1:         ds.w    1
sp_em3:         ds.w    1
sp_syinc:       ds.w    1
sp_blt_skew:    ds.b    1
                even
; Phase 2 DMA audio runtime BSS
aud_waves:      ds.l    1
aud_noise:      ds.l    1
aud_vol:        ds.l    1
aud_plut:       ds.l    1
aud_sdesc:      ds.l    1
sfx_ptr:        ds.l    1
sfx_rem:        ds.w    1
sfx_step:       ds.w    1
sfx_vol:        ds.w    1
sfx_frac:       ds.b    1
sfx_prio:       ds.b    1
v0_vol:         ds.w    1
v1_vol:         ds.w    1
v2_vol:         ds.w    1
v0_step:        ds.w    1
v1_step:        ds.w    1
v2_step:        ds.w    1
v0_is_noise:    ds.b    1
v1_is_noise:    ds.b    1
v2_is_noise:    ds.b    1
v0_frac:        ds.b    1
v1_frac:        ds.b    1
v2_frac:        ds.b    1
v0_idx:         ds.b    1
v1_idx:         ds.b    1
v2_idx:         ds.b    1
                even
noise_off:      ds.w    1
dma_write_q:    ds.w    1
dma_play_q:     ds.w    1
dma_cur_frames: ds.w    1
dma_cur_bytes:  ds.w    1
bss_end:
