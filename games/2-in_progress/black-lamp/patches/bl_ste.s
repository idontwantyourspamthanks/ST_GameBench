; Black Lamp 1 MB 8 MHz STE Enhancement Resident Module (BLSTE.BIN) v2.0
;   - Decoupled 300 Hz world + locked 25 fps (50 fps auto on Mega STE 16 MHz / Falcon 030, toggleable [V])
;   - 320x160 widescreen + STE corkscrew HScroll + non-HOG Blitter dirty-rect & cached sprites
;   - Non-HOG Blitter room tile-stamp ($b43a) killing the 34-VBL doorway hitch
;   - Authentic Amiga 12-bit STE palette + 6-band Timer B outdoor sky copper gradient
;   - Dual stereo STE/Falcon DMA soundtrack: Fred Gray (16-bit) & Tim Follin (C64 BLC64.BIN, toggle [M])
;   - JagPad enhanced joystick port support (separate Jump vs Throw, Pause, Option)
;   - Pause castle minimap overlay ([P] / [;]) showing visited rooms, exits, and 9-lamp rack
;
; Memory map (1 MB STE, untouched zero RAM $0bc550..$0e86df):
;   $0bc600..$0bcfff  Runtime BSS + 1 KB Blitter tile-mask scratch (2,560 B, zeroed on init)
;   $0bd000..$0bffff  BLSTE.BIN code + RODATA (max 12,288 B)
;   $0c0000..$0c7aff  PF0 corkscrew 320x160 playfield (192 B/row x 160 + 768 B tail = 31,488 B)
;   $0c7c00..$0cf6ff  PF1 corkscrew 320x160 playfield (192 B/row x 160 + 768 B tail = 31,488 B)
;   $0cf800..$0da0ff  BLAUD.BIN (max 43,264 B; pre-scaled waves + SFX)
;   $0da100..$0da8ff  Stereo DMA ring buffer (2,048 B: 1,000 B gameplay / 2,000 B title)
;   $0da900..$0db0ff  Sprite cache hash table (128 x 16 B = 2,048 B, open-addressing)
;   $0db100..$0e53ff  Sprite mask/flip cache arena (41,728 B = 40.75 KB)
;   $0e5400..$0e81ff  BLC64.BIN (max 11,776 B; Tim Follin C64 soundtrack + SID pulse wave)
;   $0e8200..$0e83ff  dirty_list[0] (64 x 8 B = 512 B)
;   $0e8400..$0e85ff  dirty_list[1] (64 x 8 B = 512 B)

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
XB_MODE     equ     $ffff8930
XB_SRC      equ     $ffff8932
XB_DST      equ     $ffff8934
XB_GAIN     equ     $ffff8936
XB_MIX      equ     $ffff8937
XB_DATA     equ     $ffff893a
DMA_TRACK   equ     $ffff8920
MSTE_CTL    equ     $ffff8e21
JAG_BTN     equ     $ffff9200
JAG_DIR     equ     $ffff9202
YM_SEL      equ     $ffff8800
YM_DAT      equ     $ffff8802

BLAUD_BASE  equ     $0cf800
BLC64_BASE  equ     $0e5400
DMA_RING    equ     $0da100         ; 2 KB ring ($0da100..$0da8ff)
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
MFP_IPRA    equ     $fffffa0b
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

CACHE_TBL   equ     $0da900         ; 128 x 16 B = 2,048 B
CACHE_SLOTS equ     128
CACHE_MASK  equ     CACHE_SLOTS-1
CACHE_ARENA equ     $0db100         ; 41,728 B (40.75 KB)
CACHE_END   equ     $0e5400

DIRTY0_ADDR equ     $0e8200         ; 64 x 8 B = 512 B
DIRTY1_ADDR equ     $0e8400         ; 64 x 8 B = 512 B
DIRTY_MAX   equ     64

BSS_FIXED   equ     $0bc600         ; 2,560 B zeroed RAM ($0bc600..$0bcfff)
TILE_MASK   equ     $0bcc00         ; 1,024 B Blitter tile-mask scratch ($0bcc00..$0bcfff)
IKBD_KEY    equ     $fffffc02
IKBD_CTL    equ     $fffffc00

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
G_CAP_XOR   equ     $0080d6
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
hdr_version:    dc.w    2               ; +$04 (v2.0)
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
music_mode:     dc.w    0               ; +$3e (0=Fred Gray, 1=Tim Follin C64)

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
jt_tile_blit:   bra.w   bl_tile_blit    ; +$78 ($0bd078)
jt_palette:     bra.w   bl_palette_load ; +$7c ($0bd07c)
jt_pause:       bra.w   bl_pause_overlay ; +$80 ($0bd080)
jt_title_poll:  bra.w   bl_title_poll   ; +$84 ($0bd084)

; ============================================================================
; bl_ste_init — bus-error-safe probe, BSS reset, Timer B disarm
; ============================================================================
bl_ste_init:
        movem.l d0-d7/a0-a6, -(a7)

        ; Ensure Timer B stopped & play_active=0 (handles Space/Game Over restarts)
        bsr.w   bl_play_stop

; Zero runtime BSS (at fixed $0bc600..$0bcfff -> keeps BLSTE.BIN <= 12 KB!)
        lea     BSS_FIXED, a0
        move.w  #(bss_end-bss_start)/2-1, d0
.zloop:
        clr.w   (a0)+
        dbra    d0, .zloop

        lea     ste_present(pc), a0
        moveq   #11, d0
.hcl:   clr.l   (a0)+
        dbra    d0, .hcl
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

        ; Read machine code saved in hdr_flags ($0bd006) by RUNME.TOS before BLAL.FIC wiped $5a0.w
        ;   0=ST/unknown, 1=STE, 2=Mega STE, 3=Falcon 030, 4=TT030
        ; (Never clear hdr_flags so Space/Game Over restarts preserve it!)
        clr.w   has_ste_pal
        clr.w   is_megaste
        clr.w   is_falcon
        clr.w   is_fast_cpu
        clr.w   has_jagpad
        move.w  hdr_flags, d0
        cmp.w   #3, d0                  ; 3 = Falcon 030
        beq.s   .is_falc
        cmp.w   #4, d0                  ; 4 = TT030 -> clean STfm fallback
        beq.w   .not_ste
        cmp.w   #2, d0                  ; 2 = Mega STE
        beq.s   .is_mste
        cmp.w   #1, d0                  ; 1 = STE
        beq.w   .check_ste
        ; Fallback (hdr_flags == 0): trust hardware probe on 68000 only
        tst.w   cpu_020
        bne.w   .not_ste
        tst.w   has_dma
        bne.w   .check_ste
        bra.w   .not_ste
.is_falc:
        ; Falcon 030: VIDEL does NOT support mid-frame STE Shifter corkscrew splits -> keep ste_present=0!
        move.w  #1, is_falcon
        move.w  #1, has_ste_pal
        move.w  #1, is_fast_cpu
        move.w  #1, render_cap          ; Falcon 030 defaults to 50 fps!
        ; Restore Falcon 16 MHz CPU + 16 MHz Blitter after TOS 4.02 VsetScreen ST-Low compat mode
        move.w  sr, d7
        move.w  #$2700, sr
        move.l  $8.w, a4
        move.l  a7, a6
        lea     .no_fctl(pc), a0
        move.l  a0, $8.w
        ori.b   #$05, $ffff8007.w
.no_fctl:
        move.l  a6, a7
        move.l  a4, $8.w
        move.w  d7, sr
        bra.s   .probe_jag
.is_mste:
        move.w  #1, is_megaste
        ; Enable Mega STE 16 MHz CPU + 16 KB hardware-coherent cache ($ff8e21 = $03)
        move.w  sr, d7
        move.w  #$2700, sr
        move.l  $8.w, a4
        move.l  a7, a6
        lea     .no_mste_r(pc), a0
        move.l  a0, $8.w
        move.b  #$03, MSTE_CTL.w
        move.w  #1, is_fast_cpu
        move.w  #1, render_cap          ; Mega STE 16 MHz defaults to 50 fps!
.no_mste_r:
        move.l  a6, a7
        move.l  a4, $8.w
        move.w  d7, sr
.check_ste:
        tst.w   has_blitter
        beq.s   .not_ste
        tst.w   has_hscroll
        beq.s   .not_ste
        move.w  #1, ste_present
        move.w  #1, has_ste_pal
.probe_jag:
        ; Bus-error-safe JagPad port probe ($ffff9200/$ffff9202)
        move.w  sr, d7
        move.w  #$2700, sr
        move.l  $8.w, a4
        move.l  a7, a6
        lea     .no_jag(pc), a0
        move.l  a0, $8.w
        tst.w   JAG_BTN.w
        tst.w   JAG_DIR.w
        move.w  #1, has_jagpad
.no_jag:
        move.l  a6, a7
        move.l  a4, $8.w
        move.w  d7, sr
.not_ste:
        ; Flush 68020/030 I+D caches (cookie-free) after loader setup
        tst.w   cpu_020
        beq.s   .no_cf0
        bsr.w   cflush_030
.no_cf0:
        ; Init sprite cache arena (256 KB in untouched RAM on >= 2 MB ST/STE/Mega STE)
        move.l  #CACHE_ARENA, cache_base
        move.l  #CACHE_END, cache_end
        cmp.l   #$180000, $0bc5fc.l
        blo.s   .ca_1mb
        move.l  #$100000, cache_base
        move.l  #$140000, cache_end
.ca_1mb:
        bsr.w   cache_flush
        ; Init 4-channel stereo STE/Falcon DMA audio (title screen @ 12,517 Hz)
        bsr.w   dma_init
        movem.l (a7)+, d0-d7/a0-a6
        rts

; Cookie-free 68020/030 I+D cache flush (safe under temporary $10/$2c traps)
cflush_030:
        movem.l d0-d1/a0-a2, -(a7)
        move.w  sr, d1
        move.w  #$2700, sr
        move.l  $10.w, a0
        move.l  $2c.w, a1
        move.l  a7, a2
        lea     .cf_done(pc), a0
        ; save $10 properly before overwriting
        move.l  a0, -(a7)
        move.l  $10.w, a0
        move.l  (a7)+, $10.w
        move.l  $10.w, $2c.w
        dc.w    $4e7a, $0002            ; movec cacr, d0
        ori.w   #$0808, d0              ; CI | CD clear I+D cache
        dc.w    $4e7b, $0002            ; movec d0, cacr
.cf_done:
        move.l  a2, a7
        move.l  a0, $10.w
        move.l  a1, $2c.w
        move.w  d1, sr
        movem.l (a7)+, d0-d1/a0-a2
        rts

; Quick VBL-gated speed probe: waits for vbl_count tick, counts loops until next tick
probe_fast_cpu:
        movem.l d0-d2, -(a7)
        move.w  sr, d2
        move.w  #$2300, sr              ; allow VBL (IPL 4) briefly
        move.l  vbl_count, d0
        move.l  #100000, d1             ; guard timeout in case VBL stopped
.pw0:   cmp.l   vbl_count, d0
        bne.s   .pstart
        subq.l  #1, d1
        bne.s   .pw0
        bra.s   .pdone                  ; VBL didn't fire (skip safely)
.pstart:
        move.l  vbl_count, d0
        moveq   #0, d1
.plp:   addq.l  #1, d1                  ; ~8 cyc
        cmp.l   vbl_count, d0           ; ~20 cyc (~40 cyc/iter -> ~4k @ 8MHz, ~8k @ 16MHz)
        beq.s   .plp
        cmp.l   #6000, d1
        blt.s   .pdone
        move.w  #1, is_fast_cpu
        move.w  #1, render_cap          ; auto 50 fps on 16+ MHz CPU!
.pdone:
        move.w  d2, sr
        movem.l (a7)+, d0-d2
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
        clr.b   jag_prev_p
        clr.b   jag_prev_o
        clr.b   jag_pause_req
        clr.b   title_dirty
        clr.b   prev_m_key
        clr.b   prev_v_key
        clr.b   prev_p_key
        st.b    hud_dirty
        ; Clear 256-bit visited_rooms map and mark initial room
        lea     visited_rooms, a0
        moveq   #7, d0
.vr_clr:
        clr.l   (a0)+
        dbra    d0, .vr_clr
        bsr.w   mark_room_visited
        bsr.w   cache_flush

        ; Make game buffers start at $070000/$078000 cleanly
        move.l  #$070000, G_BUF_BACK
        move.l  #$078000, G_BUF_FRONT

        tst.w   ste_present
        beq.w   .ps_dma

        ; Probe 16 MHz STE CPU speed now that bl_vbl_isr ($70.w) is live and ticking vbl_count!
        tst.w   is_fast_cpu
        bne.s   .ps_spd_ok
        bsr.w   probe_fast_cpu
.ps_spd_ok:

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

        ; Switch STE/Falcon DMA audio to 6,258.5 Hz gameplay rate & start music + SFX simultaneously
.ps_dma:
        tst.w   dma_active
        beq.s   .done
        moveq   #0, d0
        bsr.w   dma_set_rate
        ; Reset C64 Tim Follin stream cleanly for gameplay tune
        clr.w   c64_active_song
        st.b    c64_need_reset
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
        ; Bottom HUD address = disp_hud_base + 176*160 ($076e00/$07ee00)
        move.l  disp_hud_base(pc), d0
        addi.l  #176*160, d0
        move.b  d0, tb_bot_lo
        lsr.l   #8, d0
        move.w  d0, tb_bot_hmd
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
        bclr.b  #7, BLT_CTRL.w          ; pause Blitter immediately (already IPL 6); Z=0 iff active
        movem.l d0-d2/a1, -(a7)         ; preserves Z from bclr
        sne.b   d1
        beq.s   .t_p2ok
        bclr.b  #7, BLT_CTRL.w          ; guarantee pause if 1st bclr hit bus access #64
.t_p2ok:
        lea     SHF_VAH.w, a1
        move.w  tb_pf_hmd(pc), d0
        move.w  tb_fx_lw(pc), d2        ; hi byte = fine_x, lo byte = linewid
.t_wait:
        cmpi.b  #15, MFP_TBDR.w         ; stays 15 until EXACT DE falling edge of ST line 15!
        beq.s   .t_wait                 ; becomes 14 at HBL=78, cyc=376 (exits immediately if past!)
.t_go:
        movep.w d0, 0(a1)               ; $ff8205 / $ff8207 FIRST
        move.b  tb_pf_lo(pc), 4(a1)     ; $ff8209 LAST
        move.b  tb_fine_x(pc), SHF_HSCROLL.w
        move.b  d2, SHF_LINEWID.w       ; strictly in HBlank (~466 <= 508)!
        ; Set up 6-band outdoor sky copper gradient on color 2 ($ffff8244.w)
        tst.b   tb_is_outdoor
        beq.s   .t_indoor_tb
        move.w  sky_grad_tbl(pc), $ffff8244.w
        clr.b   MFP_TBCR.w
        move.b  #$fe, MFP_IPRA.w
        lea     sky_grad_tbl+2(pc), a1
        move.l  a1, sky_ptr
        move.w  #5, sky_rem             ; 5 more sky bands (lines 26,36,46,56,66) + restore @ 76
        move.b  #10, MFP_TBDR.w
        move.l  #ste_tb_sky, $120.w
        bra.s   .t_arm_tb
.t_indoor_tb:
        move.w  #$0bbc, $ffff8244.w     ; Amiga 12-bit stone $779
        clr.b   MFP_TBCR.w
        move.b  #$fe, MFP_IPRA.w
        move.b  #159, MFP_TBDR.w
        move.b  #159, tb2_reload
        move.l  #ste_tb_split2, $120.w
.t_arm_tb:
        move.b  #8, MFP_TBCR.w
        move.b  #$fe, MFP_ISRA.w
        tst.b   d1
        beq.s   .t_nores
        move.b  #$80, BLT_CTRL.w        ; resume non-HOG Blitter
.t_nores:
        movem.l (a7)+, d0-d2/a1
        rte

; Outdoor sky copper gradient ISR (IPL 6, double-bclr Blitter pause + color 2 write!)
ste_tb_sky:
        bclr.b  #7, BLT_CTRL.w          ; pause Blitter immediately (already IPL 6); Z=0 iff active
        movem.l d0/a0, -(a7)            ; preserves Z from bclr
        sne.b   d0
        beq.s   .sky_p2ok
        bclr.b  #7, BLT_CTRL.w
.sky_p2ok:
        movea.l sky_ptr(pc), a0
        move.w  (a0)+, $ffff8244.w
        move.l  a0, sky_ptr
        subq.w  #1, sky_rem
        bpl.s   .sky_more               ; 5,4,3,2,1,0 -> 6th hit writes restore $bbc and arms split2
.sky_sync:
        cmpi.b  #10, MFP_TBDR.w         ; wait until HBL=139 DE edge has fired (10 -> 9)
        beq.s   .sky_sync
        clr.b   MFP_TBCR.w
        move.b  #$fe, MFP_IPRA.w
        move.b  #98, MFP_TBDR.w         ; 139 + 98 = 237 ALWAYS -> split2 locks HBL=238!
        move.b  #98, tb2_reload
        move.l  #ste_tb_split2, $120.w
        move.b  #8, MFP_TBCR.w
.sky_more:
        move.b  #$fe, MFP_ISRA.w
        tst.b   d0
        beq.s   .sky_nores
        move.b  #$80, BLT_CTRL.w
.sky_nores:
        movem.l (a7)+, d0/a0
        rte

ste_tb_split2:
        bclr.b  #7, BLT_CTRL.w
        movem.l d0-d2/a1, -(a7)
        sne.b   d1
        beq.s   .b_p2ok
        bclr.b  #7, BLT_CTRL.w
.b_p2ok:
        lea     SHF_VAH.w, a1
        move.w  tb_bot_hmd(pc), d0
        move.b  tb2_reload(pc), d2      ; 159 indoors, 99 outdoors
.b_wait:
        cmp.b   MFP_TBDR.w, d2          ; stays == reload until EXACT DE falling edge of ST line 175!
        beq.s   .b_wait                 ; becomes reload-1 at HBL=238, cyc=376 (exits immediately if past!)
.b_go:
        movep.w d0, 0(a1)               ; $ff8205 / $ff8207 FIRST
        move.b  tb_bot_lo(pc), 4(a1)    ; $ff8209 LAST (~440 <= 508!)
        moveq   #0, d2
        move.b  d2, SHF_HSCROLL.w
        move.b  d2, SHF_LINEWID.w
        clr.b   MFP_TBCR.w
        move.b  #$fe, MFP_IPRA.w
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
tb_pf_hmd:      dc.w    $0c7c
tb_bot_hmd:     dc.w    $076e
tb_pf_lo:       dc.b    0
tb_bot_lo:      dc.b    0
tb_fx_lw:
tb_fine_x:      dc.b    0
tb_linewid:     dc.b    16
tb_is_outdoor:  dc.b    0
tb2_reload:     dc.b    159
                even
sky_ptr:        dc.l    sky_grad_tbl+2
sky_rem:        dc.w    0
sky_grad_tbl:   dc.w    $882, $113, $99b, $224, $aa4, $33c, $bbc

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
        ; Ensure HScroll, LINEWID & top-HUD color 2 reset cleanly for ST lines 0..15
        move.b  #0, SHF_HSCROLL.w
        move.b  #0, SHF_LINEWID.w
        move.w  #$0bbc, $ffff8244.w     ; Amiga 12-bit $779 for crisp HUD
        cmp.b   #$18, G_ROOM_ID.l
        sls     tb_is_outdoor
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
        ; --- Compute world_period from stock XOR-alternating VBL pair (avg = (cap + (cap^xor)) * 3) ---
        ; Clamp to [18..42] (16.67 Hz max .. 7.1 Hz min) for smooth pacing.
        lea     G_CAP_VBL.l, a0
        move.w  (a0)+, d0
        and.w   #$000f, d0
        move.w  (a0), d1
        and.w   #$000f, d1
        eor.w   d0, d1
        add.w   d1, d0
        mulu.w  #3, d0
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
        blt.w   .render_check
        cmp.w   #2, d7
        bge.s   .clamp_acc

        ; Snapshot previous cam_x & entity positions for midpoint interpolation
        bsr.w   snap_prev_state

        ; --- Check hotkeys (M=music toggle, V=25/50 fps toggle, P=pause minimap) & JagPad ---
        bsr.w   poll_hotkeys
        tst.b   jag_pause_req
        beq.s   .no_jp
        clr.b   jag_pause_req
        bsr.w   bl_pause_overlay
.no_jp:
        ; Latch fresh joystick/fire input
        move.b  G_JOY_CUR.l, G_JOY_PREV.l
        move.b  G_FIRE_CUR.l, G_FIRE_PREV.l
        bsr.w   read_jagpad

        ; Execute one authentic world tick
        clr.b   room_changed_flag
        jsr     G_FN_KEYS.l
        jsr     G_FN_LOGIC.l
        jsr     G_FN_ANIMS.l
        st.b    hud_dirty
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

        ; Update HUD only after a world tick (score + energy write to BOTH $070000 and $078000)
        tst.b   hud_dirty
        beq.s   .no_hud
        clr.b   hud_dirty
        jsr     G_FN_SCORE.l
        jsr     G_FN_ENERGY.l
.no_hud:

        ; Ensure last sprite's async plane-3 blit finishes BEFORE VBL can flip buffer!
        tst.w   ste_present
        beq.s   .no_bw
        BLT_WAIT
.no_bw:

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
        tst.b   $16(a0)                 ; height == 0?
        beq.s   .s_inact
        move.b  $0(a0), d1              ; facing bit 7
        and.b   #$80, d1
        move.b  d1, (a1)+               ; +0 prev_facing
        move.b  #1, (a1)+               ; +1 valid
        moveq   #0, d0
        move.b  $17(a0), d0
        lsr.w   #1, d0
        add.w   $12(a0), d0
        move.w  d0, (a1)+               ; +2 prev_cx
        moveq   #0, d0
        move.b  $16(a0), d0
        add.w   $14(a0), d0
        move.w  d0, (a1)+               ; +4 prev_by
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
        movem.l d0-d6/a0-a2, -(a7)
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
        addi.l  #128, d2
        asr.l   #8, d2
        add.w   d1, d2
        move.w  d2, cam_x_render
        bra.s   .cam_ok
.cam_snap:
        move.w  d0, cam_x_render
.cam_ok:
        ; Interpolate all 55 entity slots by bottom-center (cx, by) into saved buffer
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
        tst.b   $16(a0)                 ; curr height == 0?
        beq.s   .e_skip
        move.b  $0(a0), d0
        and.b   #$80, d0
        cmp.b   (a1), d0                ; facing changed?
        bne.s   .e_skip
        moveq   #0, d1
        move.b  $17(a0), d1
        lsr.w   #1, d1                  ; curr_half_w
        moveq   #0, d6
        move.b  $16(a0), d6             ; curr_h
        ; X (bottom-center)
        move.w  $12(a0), d2
        add.w   d1, d2
        sub.w   2(a1), d2
        move.w  d2, d3
        bpl.s   .xdp
        neg.w   d3
.xdp:   cmp.w   #24, d3
        bgt.s   .e_skip
        muls.w  d5, d2
        addi.l  #128, d2
        asr.l   #8, d2
        add.w   2(a1), d2
        sub.w   d1, d2
        move.w  d2, $12(a0)
        ; Y (bottom-center)
        move.w  $14(a0), d2
        add.w   d6, d2
        sub.w   4(a1), d2
        move.w  d2, d3
        bpl.s   .ydp
        neg.w   d3
.ydp:   cmp.w   #24, d3
        bgt.s   .e_skip
        muls.w  d5, d2
        addi.l  #128, d2
        asr.l   #8, d2
        add.w   4(a1), d2
        sub.w   d6, d2
        move.w  d2, $14(a0)
.e_skip:
        addq.l  #6, a1
        adda.w  #24, a0
        dbra    d4, .eloop
        move.b  #1, interp_active
        movem.l (a7)+, d0-d6/a0-a2
        rts
.ai_done:
        move.w  G_CAM_X.l, cam_x_render
        movem.l (a7)+, d0-d6/a0-a2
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
        bsr.w   mark_room_visited
        move.l  vbl_count, room_load_start_vbl
        jsr     G_FN_ROOMLP.l
        move.l  vbl_count, d0
        sub.l   room_load_start_vbl, d0
        move.w  d0, room_load_vbls
        tst.w   cpu_020
        beq.s   .rl_ret
        bsr.w   cflush_030
.rl_ret:
        rts
.rl_stfm:
        btst.b  #0, G_VBL_FLAG.l
        beq.s   .rl_stfm
        jmp     G_FN_ROOMLP.l

mark_room_visited:
        movem.l d0-d1/a0, -(a7)
        moveq   #0, d0
        move.b  G_ROOM_ID.l, d0
        move.w  d0, d1
        lsr.w   #3, d1                  ; byte index 0..31
        and.w   #7, d0                  ; bit 0..7
        lea     visited_rooms, a0
        bset.b  d0, (a0, d1.w)
        movem.l (a7)+, d0-d1/a0
        rts

; ============================================================================
; bl_tile_blit — Non-HOG STE Blitter replacement for $00b43a (kills 34-VBL hitch!)
;   Replaces $00b43a..$00b43f (6 B). On !has_blitter or rare 4-plane/oversize
;   falls back cleanly to stock $00b440.
;   Matches $b43a bit-for-bit:
;     - Outdoor (room <= $18): 3 planar targets $62608/$66eb0/$6b758, stride 186
;     - Indoor  (room >  $18): 3 interleaved planes in $68008 (+0/+2/+4), stride 144
; ============================================================================
bl_tile_blit:
        tst.w   has_blitter
        beq.w   .tb_stock
        movem.l d0-d7/a0-a6, -(a7)

        ; Select source descriptor table based on $76e8.l vs $56a88
        lea     $00b912.l, a5
        move.l  $0076e8.l, d7
        cmp.l   #$056a88, d7
        beq.s   .tb_tbl_ok
        bcs.w   .tb_fallback            ; rare 4-plane branch (< $56a88) -> stock
        lea     $00bdea.l, a5
.tb_tbl_ok:
        ; Save original packed d0: byte3=tile_id, byte2=dst_y, word0=dst_x
        move.l  d0, tb_d0_save
        rol.l   #8, d0
        and.w   #$ff, d0
        lsl.w   #3, d0                  ; descriptor offset = tile_id * 8
        move.w  0(a5, d0.w), d1         ; src_y
        mulu.w  #40, d1
        move.w  2(a5, d0.w), d5         ; src_x
        move.w  d5, d2
        lsr.w   #4, d2
        add.w   d2, d2
        add.w   d2, d1                  ; d1 = src_byte_off
        and.w   #15, d5                 ; d5 = src_bit (0..15)
        move.w  4(a5, d0.w), d2         ; d2 = w_m1 (w_px = w_m1 + 1)
        move.w  6(a5, d0.w), d3         ; d3 = h_m1
        addq.w  #1, d3                  ; d3 = h (rows)

        ; Unpack dst_y (0..255) & dst_x (px)
        move.w  tb_d0_save+2, d4        ; dst_x
        moveq   #0, d0
        move.b  tb_d0_save+1, d0        ; dst_y
        move.w  d0, tb_dst_y
        move.w  d4, d6
        and.w   #15, d6                 ; d6 = dst_bit (0..15)
        lsr.w   #4, d4                  ; d4 = dst_word
        move.w  d4, tb_dst_w

        ; sw = ((src_bit + w_m1) >> 4) + 1
        move.w  d5, d7
        add.w   d2, d7
        lsr.w   #4, d7
        addq.w  #1, d7                  ; d7 = sw

        ; dst_last = dst_bit + w_m1; dw = (dst_last >> 4) + 1
        move.w  d6, d4
        add.w   d2, d4                  ; d4 = dst_last
        move.w  d4, d2
        lsr.w   #4, d2
        addq.w  #1, d2                  ; d2 = dw

        ; Guard TILE_MASK scratch limit: dw * h <= 512 words (1,024 B)
        move.w  d2, d0
        mulu.w  d3, d0
        cmp.w   #512, d0
        bhi.w   .tb_fallback
        move.w  d0, tb_mwords

        ; Save key dimensions
        move.w  d1, tb_src_off
        move.w  d2, tb_dw
        move.w  d3, tb_h

        ; Compute ENDMASK1 = $ffff >> dst_bit, ENDMASK3 = $ffff << (15 - (dst_last & 15))
        move.w  #$ffff, d0
        lsr.w   d6, d0                  ; EM1
        and.w   #15, d4
        moveq   #15, d1
        sub.w   d4, d1
        move.w  #$ffff, d4
        lsl.w   d1, d4                  ; EM3
        cmp.w   #1, d2
        bne.s   .tb_em_multi
        and.w   d4, d0
        move.w  d0, d4
.tb_em_multi:
        move.w  d0, tb_em1
        move.w  d4, tb_em3

        ; Compute BLT_SKEW = (dst_bit - src_bit) & 15, FXSR, NFSR, and src_reads
        ;   dst_bit == src_bit: skew=0, FXSR=0, NFSR=0, src_reads = dw
        ;   dst_bit >  src_bit: skew=d6-d5, FXSR=0, NFSR=(dw>1 && dw==sw+1), src_reads = dw - NFSR
        ;   dst_bit <  src_bit: skew=d6-d5+16, FXSR=$80, NFSR=(dw>1 && dw==sw), src_reads = dw + 1 - NFSR
        moveq   #0, d0                  ; ctrl = skew | FXSR | NFSR
        move.w  d2, d1                  ; src_reads = dw
        move.w  d6, d4
        sub.w   d5, d4                  ; dst_bit - src_bit
        beq.s   .tb_sk_done
        bmi.s   .tb_sk_neg
        ; dst_bit > src_bit
        move.b  d4, d0
        cmp.w   #1, d2
        ble.s   .tb_sk_done
        move.w  d7, d4
        addq.w  #1, d4                  ; sw + 1
        cmp.w   d4, d2
        bne.s   .tb_sk_done
        or.b    #$40, d0                ; NFSR
        subq.w  #1, d1                  ; src_reads = dw - 1
        bra.s   .tb_sk_done
.tb_sk_neg:
        ; dst_bit < src_bit
        add.w   #16, d4
        move.b  d4, d0
        or.b    #$80, d0                ; FXSR
        addq.w  #1, d1                  ; src_reads = dw + 1
        cmp.w   #1, d2
        ble.s   .tb_sk_done
        cmp.w   d7, d2                  ; dw == sw?
        bne.s   .tb_sk_done
        or.b    #$40, d0                ; NFSR
        subq.w  #1, d1                  ; src_reads = dw
.tb_sk_done:
        move.b  d0, tb_skew
        ; src_yinc = 40 - (src_reads - 1) * 2
        subq.w  #1, d1
        add.w   d1, d1
        moveq   #40, d0
        sub.w   d1, d0
        move.w  d0, tb_src_yinc

        ; Source plane pointers: a1 = $76e8 + src_off, a2 = a1 + $1f40, a3 = a1 + $3e80
        movea.l $0076e8.l, a1
        adda.w  tb_src_off, a1
        lea     $1f40(a1), a2
        lea     $3e80(a1), a3

        ; Destination plane pointers & increments
        ;   Outdoor (room <= $18): $62608/$66eb0/$6b758, DXINC=2, DYINC=186-(dw-1)*2
        ;   Indoor  (room >  $18): $68008 +0/+2/+4,    DXINC=8, DYINC=144-(dw-1)*8
        move.w  tb_dw, d2               ; dw
        move.w  tb_h, d3                ; h
        move.w  tb_dst_y, d0
        cmp.b   #$18, G_ROOM_ID.l
        bhi.s   .tb_dst_ind
        ; Outdoor
        mulu.w  #G_OUT_STRD, d0
        move.w  tb_dst_w, d4
        add.w   d4, d4
        add.w   d4, d0
        lea     G_OUT_BUF0, a4
        adda.w  d0, a4
        lea     $48a8(a4), a5
        lea     $48a8(a5), a6
        moveq   #2, d4                  ; dst_xinc = 2
        move.w  d2, d5
        subq.w  #1, d5
        add.w   d5, d5
        move.w  #G_OUT_STRD, d6
        sub.w   d5, d6                  ; dst_yinc = 186 - (dw-1)*2
        bra.s   .tb_run_blit
.tb_dst_ind:
        ; Indoor
        mulu.w  #G_IND_STRD, d0
        move.w  tb_dst_w, d4
        lsl.w   #3, d4
        add.w   d4, d0
        lea     G_IND_BUF, a4
        adda.w  d0, a4
        lea     2(a4), a5
        lea     4(a4), a6
        moveq   #8, d4                  ; dst_xinc = 8
        move.w  d2, d5
        subq.w  #1, d5
        lsl.w   #3, d5
        move.w  #G_IND_STRD, d6
        sub.w   d5, d6                  ; dst_yinc = 144 - (dw-1)*8

.tb_run_blit:
        ; 1. Build OR mask into TILE_MASK: p0 via OP=3 (pure copy, overwrites stale bits!),
        ;    then p1 & p2 via OP=7 (OR), all with EM1=EM2=EM3=$ffff (edge bits masked in Step 2!)
        BLT_WAIT
        move.w  d2, BLT_XCNT.w
        move.w  #2, BLT_SXINC.w
        move.w  tb_src_yinc, BLT_SYINC.w
        move.w  #2, BLT_DXINC.w
        move.w  #2, BLT_DYINC.w
        moveq   #-1, d0
        move.w  d0, BLT_EM1.w
        move.w  d0, BLT_EM2.w
        move.w  d0, BLT_EM3.w
        move.b  #2, BLT_HOP.w
        move.b  #3, BLT_OP.w            ; pure COPY for plane 0 -> no RMW, replaces clear pass!
        move.b  tb_skew, BLT_SKEW.w
        move.l  #TILE_MASK, d1
        move.l  a1, d0
        bsr.s   .tb_blit1
        move.b  #7, BLT_OP.w            ; OR plane 1 & plane 2 into TILE_MASK
        move.l  a2, d0
        bsr.s   .tb_blit1
        move.l  a3, d0
        bsr.s   .tb_blit1

        ; 2. Clear destination under mask: dst &= ~TILE_MASK (OP=4: ~SRC & DST)
        ;    Apply tb_em1 / $ffff / tb_em3 here so any bits outside [em1..em3] in TILE_MASK are ignored!
        move.w  #2, BLT_SYINC.w
        move.w  d4, BLT_DXINC.w
        move.w  d6, BLT_DYINC.w
        move.w  tb_em1, BLT_EM1.w
        move.w  #$ffff, BLT_EM2.w
        move.w  tb_em3, BLT_EM3.w
        move.b  #4, BLT_OP.w
        clr.b   BLT_SKEW.w
        move.l  a4, d1
        bsr.s   .tb_do_clr
        move.l  a5, d1
        bsr.s   .tb_do_clr
        move.l  a6, d1
        bsr.s   .tb_do_clr

        ; 3. OR shifted tile planes into destination: dst |= shifted p0/p1/p2 (OP=7)
        ;    (SXINC=2, DXINC=d4, DYINC=d6, EM1/EM2/EM3, HOP=2, XCNT=d2 all still set!)
        move.w  tb_src_yinc, BLT_SYINC.w
        move.b  #7, BLT_OP.w
        move.b  tb_skew, BLT_SKEW.w
        move.l  a1, d0
        move.l  a4, d1
        bsr.s   .tb_blit1
        move.l  a2, d0
        move.l  a5, d1
        bsr.s   .tb_blit1
        move.l  a3, d0
        move.l  a6, d1
        bsr.s   .tb_blit1

        movem.l (a7)+, d0-d7/a0-a6
        rts

.tb_do_clr:
        move.l  #TILE_MASK, d0
.tb_blit1:
        move.l  d0, BLT_SADDR.w
        move.l  d1, BLT_DADDR.w
        move.w  d3, BLT_YCNT.w
        move.b  #$80, BLT_CTRL.w        ; non-HOG: 0 Timer B midline/late hits & IKBD-safe
        BLT_WAIT
        rts

.tb_fallback:
        movem.l (a7)+, d0-d7/a0-a6
.tb_stock:
        movem.l d0-d7/a0-a1, -(a7)
        move.l  d0, -(a7)
        jmp     $00b440.l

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
        rts
.blk_stfm:
        move.l  G_BUF_BACK.l, d0
        eori.l  #$8000, d0
        jmp     $001f00.l

; ============================================================================
; blt_start_8 — start Blitter in HOG ($c0, 2x bus speed) when Timer B is stopped
;   or >= 9 scanlines away (max burst <= 7.5 lines / 0.48 ms -> 0 midline/late,
;   IKBD-safe); otherwise drop to non-HOG ($80). Preserves all registers.
; ============================================================================
blt_start_8:
        tst.b   MFP_TBCR.w
        beq.s   .bs_hog
        cmpi.b  #10, MFP_TBDR.w
        blo.s   .bs_nhog
.bs_hog:
        move.b  #$c0, BLT_CTRL.w
        rts
.bs_nhog:
        move.b  #$80, BLT_CTRL.w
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
        movem.l d0-d3/a0-a1, -(a7)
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
        move.w  10(a7), d2              ; saved d2.w
        add.w   d2, d2
        lea     G_OUT_BUF0, a1
        adda.w  d2, a1
        moveq   #1, d0                  ; xcnt = 1
        moveq   #100, d1                ; ycnt = 100
        move.w  #G_OUT_STRD, d2
        move.w  #PF_STRIDE, d3
        bsr.w   blit_out_3p_z
.ofc_done:
        movem.l (a7)+, d0-d3/a0-a1
        rts

; Shared helper: blit 3 outdoor planes (a1, +$48a8, +$9150) + zero plane 3
; In: a1=src p0, a0=dst p0, d0=xcnt, d1=ycnt, d2=src_yinc, d3=dst_yinc
blit_out_3p_z:
        BLT_WAIT
        move.w  #2, BLT_SXINC.w
        move.w  d2, BLT_SYINC.w
        move.w  #8, BLT_DXINC.w
        move.w  d3, BLT_DYINC.w
        moveq   #-1, d2
        move.w  d2, BLT_EM1.w
        move.w  d2, BLT_EM2.w
        move.w  d2, BLT_EM3.w
        move.b  #2, BLT_HOP.w
        move.b  #3, BLT_OP.w
        clr.b   BLT_SKEW.w
        moveq   #2, d2
.bo3_lp:
        move.l  a1, BLT_SADDR.w
        move.l  a0, BLT_DADDR.w
        move.w  d0, BLT_XCNT.w
        move.w  d1, BLT_YCNT.w
        bsr.w   blt_start_8
        lea     $48a8(a1), a1
        addq.l  #2, a0
        BLT_WAIT
        dbra    d2, .bo3_lp
        clr.b   BLT_HOP.w
        clr.b   BLT_OP.w
        move.l  a0, BLT_DADDR.w
        move.w  d0, BLT_XCNT.w
        move.w  d1, BLT_YCNT.w
        bsr.w   blt_start_8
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

        movem.l d0-d3, -(a7)
        move.w  d0, d3                  ; dst_yinc
        move.w  d1, d0                  ; xcnt = w_words
        move.w  d7, d1                  ; ycnt = land_h
        ; d2 = src_yinc, d3 = dst_yinc
        bsr.w   blit_out_3p_z
        movem.l (a7)+, d0-d3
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
        cmp.w   #12, d7
        bhi.s   .ird_nhog
        bsr.w   blt_start_8
        bra.s   .ird_next
.ird_nhog:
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
        tst.w   has_blitter
        beq.s   .cf_nb
        BLT_WAIT
.cf_nb:
        lea     CACHE_TBL, a0
        move.w  #(CACHE_SLOTS*16)/4-1, d0
.cf_lp:
        clr.l   (a0)+
        dbra    d0, .cf_lp
        move.l  cache_base, cache_ptr
        movem.l (a7)+, d0/a0
        rts

; Lookup or build cached masked (and optionally horizontally flipped) sprite.
; In:  a2 = sprite pixel data ptr (right after w, h header words),
;      d2 = sw_words (1..4), d7 = h_rows, d4 = flipped (0 or 1)
; Out: a3 = CACHE_TBL slot pointer (guaranteed valid)
cache_get:
        movem.l d0-d7/a0-a2/a4-a6, -(a7)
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
        movem.l (a7)+, d0-d7/a0-a2/a4-a6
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
        cmp.l   cache_end, d1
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
        movem.l (a7)+, d0-d7/a0-a2/a4-a6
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

        moveq   #0, d6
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
        movea.l a1, a0
        moveq   #3, d0
        tst.w   spr_behind
        beq.s   .sp_mlp
        addq.l  #2, a0
        moveq   #2, d0
.sp_mlp:
        move.l  a2, BLT_SADDR.w
        move.l  a0, BLT_DADDR.w
        move.w  d6, BLT_XCNT.w
        move.w  d7, BLT_YCNT.w
        bsr.w   blt_start_8
        addq.l  #2, a0
        BLT_WAIT
        dbra    d0, .sp_mlp

        ; --- DATA PASS (OP=7: SRC | DST) ---
        move.b  #7, BLT_OP.w
        adda.l  d5, a2                  ; p0
        movea.l a1, a0
        moveq   #3, d0
        tst.w   spr_behind
        beq.s   .sp_dlp
        adda.l  d5, a2                  ; skip p0 -> p1
        addq.l  #2, a0
        moveq   #2, d0
.sp_dlp:
        move.l  a2, BLT_SADDR.w
        move.l  a0, BLT_DADDR.w
        move.w  d6, BLT_XCNT.w
        move.w  d7, BLT_YCNT.w
        bsr.w   blt_start_8
        adda.l  d5, a2
        addq.l  #2, a0
        tst.w   d0
        beq.s   .sp_done
        BLT_WAIT
        dbra    d0, .sp_dlp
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
        move.w  d4, title_ink

        bsr.s   draw_title_overlay
        movem.l (a7)+, d0-d7/a0-a6
        rts

draw_title_overlay:
        movem.l d0-d7/a0-a6, -(a7)
        move.w  title_ink, d4
        move.l  #$070000 + 6*160, d0
        moveq   #100, d6
        lea     credit_str(pc), a0
        bsr.w   draw_str_stlow
        move.l  #$078000 + 6*160, d0
        moveq   #100, d6
        lea     credit_str(pc), a0
        bsr.w   draw_str_stlow

        ; Draw soundtrack toggle indicator in clean margin (y=160..165, only when BLC64 loaded)
        cmp.l   #'BLC6', BLC64_BASE.l
        bne.s   .dto_done
        lea     $070000 + 160*160 + 40, a1
        lea     $078000 + 160*160 + 40, a2
        moveq   #5, d7
.clr_t:
        moveq   #19, d6
        movea.l a1, a3
        movea.l a2, a4
.clr_tc:
        clr.l   (a3)+
        clr.l   (a4)+
        dbra    d6, .clr_tc
        adda.w  #160, a1
        adda.w  #160, a2
        dbra    d7, .clr_t

        lea     mus_fg_str(pc), a0
        tst.w   music_mode
        beq.s   .dto_s
        lea     mus_tf_str(pc), a0
.dto_s:
        move.w  title_ink, d4
        move.l  #$070000 + 160*160, d0
        moveq   #105, d6
        bsr.w   draw_str_stlow
        move.l  #$078000 + 160*160, d0
        moveq   #105, d6
        bsr.w   draw_str_stlow
.dto_done:
        movem.l (a7)+, d0-d7/a0-a6
        rts

; draw_str_stlow — In: d0=screen line0 base, d6=start x (px), d4=color (0..15), a0=cstr
draw_str_stlow:
        movem.l d0-d7/a0-a6, -(a7)
        movea.l d0, a5
        move.w  d4, a6
        move.w  #160, d7                ; row stride = 160 B (ST-Low)
        bsr.s   draw_str_common
        movem.l (a7)+, d0-d7/a0-a6
        rts

; draw_str_pf — In: a5=PF line0 base, d6=start x (px), d4=color (0..15), a0=cstr (stride PF_STRIDE)
draw_str_pf:
        movem.l d0-d7/a0-a6, -(a7)
        move.w  d4, a6
        move.w  #PF_STRIDE, d7
        bsr.s   draw_str_common
        movem.l (a7)+, d0-d7/a0-a6
        rts

draw_str_common:
        move.w  d7, str_stride
.ch_loop:
        moveq   #0, d0
        move.b  (a0)+, d0
        beq.w   .done
        ; Convert lowercase 'a'..'z' ($61..$7a) -> uppercase 'A'..'Z' ($41..$5a)
        cmp.b   #'a', d0
        blo.s   .dsc_up
        cmp.b   #'z', d0
        bhi.s   .dsc_up
        sub.b   #32, d0
.dsc_up:
        lea     font_4x5(pc), a1
        sub.w   #32, d0
        bmi.s   .next_ch
        cmp.w   #64, d0                 ; codes 32..95 (uppercase + digits + punct!)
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
        adda.w  str_stride, a2
        dbra    d5, .row_loop
.next_ch:
        addq.w  #5, d6
        bra.w   .ch_loop
.done:
        rts

; ============================================================================
; bl_palette_load — replaces $000ad4 (16 B); maps 3 stock palettes -> Amiga 12-bit STE
; ============================================================================
bl_palette_load:
        tst.w   has_ste_pal
        beq.s   .pl_copy
        cmpa.l  #$04db08, a0
        bne.s   .chk_t
        lea     pal_ste_splash(pc), a1
        bra.s   .pl_use_a1
.chk_t:
        cmpa.l  #$04b390, a0
        bne.s   .chk_g
        lea     pal_ste_title(pc), a1
        bra.s   .pl_use_a1
.chk_g:
        cmpa.l  #$001232, a0
        bne.s   .pl_copy
        lea     pal_ste_ingame(pc), a1
.pl_use_a1:
        lea     $ffff8240.w, a2
        moveq   #7, d0
.pl_lp1:
        move.l  (a1)+, (a2)+
        dbra    d0, .pl_lp1
        lea     32(a0), a0              ; keep caller's post-increment contract
        rts
.pl_copy:
        lea     $ffff8240.w, a1
        moveq   #7, d0
.pl_lp2:
        move.l  (a0)+, (a1)+
        dbra    d0, .pl_lp2
        rts

; ============================================================================
; bl_title_poll — called inside title screen wait loop ($000ae4)
;   Handles [M] music toggle and JagPad Option on title screen!
; ============================================================================
bl_title_poll:
        movem.l d0-d1/a0, -(a7)
        bsr.w   poll_hotkeys
        tst.b   title_dirty
        beq.s   .btp_done
        clr.b   title_dirty
        bsr.w   draw_title_overlay
.btp_done:
        movem.l (a7)+, d0-d1/a0
        rts

; ============================================================================
; poll_hotkeys — edge-triggered M (music toggle), V (25/50 fps), P (pause)
;   Reads translated make code $7502 (M=$0d, P=$10, V=$16) cleared on key break!
;   Wait: stock $162e writes $7502 ONLY on key make, never clears on break!
;   So track key state cleanly via $7502 changes + $74f8 (Esc/Help/Undo)!
;   Even cleaner: poll IKBD raw code? No, $160e consumes $fffc02 in IRQ.
;   Instead detect edge when $7502 == keycode AND $74f8 != 0 (key held), cleared when $74f8 == 0!
; ============================================================================
poll_hotkeys:
        movem.l d0-d2, -(a7)
        move.b  $007502.l, d0           ; last key make ($1686[sc]: M=$0d, P=$10, V=$16, L=$0c)
        move.b  G_KEY_RAW.l, d1         ; $74f8 (0 or bit 4 set on key break!)
        tst.b   d1
        beq.s   .pk_rel
        btst    #4, d1                  ; Black Lamp's $1686 break table sets bit 4!
        bne.s   .pk_rel

        ; M ($0d): toggle Fred Gray <-> Tim Follin C64 soundtrack
        cmp.b   #$0d, d0
        bne.s   .chk_v
        tst.b   prev_m_key
        bne.s   .pk_done
        st.b    prev_m_key
        bsr.w   toggle_music_mode
        bra.s   .pk_done

.chk_v:
        ; V ($16): toggle 25 fps <-> 50 fps (render_cap 2 <-> 1)
        cmp.b   #$16, d0
        bne.s   .chk_p
        tst.b   prev_v_key
        bne.s   .pk_done
        st.b    prev_v_key
        st.b    title_dirty
        cmp.w   #1, render_cap
        beq.s   .set_25
        move.w  #1, render_cap
        bra.s   .pk_done
.set_25:
        move.w  #2, render_cap
        bra.s   .pk_done

.chk_p:
        ; P ($10): request pause castle minimap during gameplay
        cmp.b   #$10, d0
        bne.s   .pk_done
        tst.w   play_active
        beq.s   .pk_done
        tst.b   prev_p_key
        bne.s   .pk_done
        st.b    prev_p_key
        st.b    jag_pause_req
        bra.s   .pk_done

.pk_rel:
        clr.b   prev_m_key
        clr.b   prev_v_key
        clr.b   prev_p_key
.pk_done:
        movem.l (a7)+, d0-d2
        rts

toggle_music_mode:
        cmp.l   #'BLC6', BLC64_BASE.l
        bne.s   .tmm_done
        eori.w  #1, music_mode
        st.b    c64_need_reset
        st.b    title_dirty
        ; Reset Fred Gray wave bases immediately when switching back
        tst.w   music_mode
        bne.s   .tmm_done
        move.l  aud_waves, d0
        beq.s   .tmm_done
        move.l  d0, v0_wave_base
        add.l   #$1000, d0
        move.l  d0, v1_wave_base
        add.l   #$1000, d0
        move.l  d0, v2_wave_base
.tmm_done:
        rts

; ============================================================================
; read_jagpad — Atari JagPad ($ffff9200/$ffff9202) enhanced controller support
;   Separate Jump (B/C) vs Throw (A), plus Pause & Option (music toggle)!
; ============================================================================
read_jagpad:
        tst.w   has_jagpad
        beq.w   .rj_done
        movem.l d0-d3, -(a7)

        ; Row 0: $fffe -> Pause (btn bit 0), Fire A (btn bit 1), D-Pad U/D/L/R (dir bits 8..11)
        move.w  #$fffe, JAG_DIR.w
        move.w  JAG_DIR.w, d0
        not.w   d0                      ; active-high
        move.w  JAG_BTN.w, d1
        not.w   d1
        ; Only treat as connected if not all-bits-set junk
        move.b  d0, d2
        lsr.w   #8, d0                  ; D-Pad: bit0=U, bit1=D, bit2=L, bit3=R
        and.w   #$000f, d0
        beq.s   .no_dp
        ; Preserve existing IKBD joy direction ORed with JagPad D-Pad
        or.b    d0, G_JOY_PREV.l
.no_dp:
        ; Fire A (btn bit 1) = Throw dagger
        btst    #1, d1
        beq.s   .no_fa
        move.b  #$0f, G_FIRE_PREV.l
.no_fa:
        ; Pause edge (btn bit 0)
        btst    #0, d1
        sne     d2
        tst.b   d2
        beq.s   .p_clr
        tst.b   jag_prev_p
        bne.s   .p_clr
        st.b    jag_pause_req
.p_clr:
        move.b  d2, jag_prev_p

        ; Row 1: $fffd -> Fire B (btn bit 1) = dedicated Jump!
        move.w  #$fffd, JAG_DIR.w
        move.w  JAG_BTN.w, d1
        not.w   d1
        btst    #1, d1
        beq.s   .no_fb
        btst.b  #1, G_JOY_PREV.l        ; don't cancel Down
        bne.s   .no_fb
        bset.b  #0, G_JOY_PREV.l        ; Up = Jump!
.no_fb:
        ; Row 2: $fffb -> Fire C (btn bit 1) = Jump (alternate button)!
        move.w  #$fffb, JAG_DIR.w
        move.w  JAG_BTN.w, d1
        not.w   d1
        btst    #1, d1
        beq.s   .no_fc
        btst.b  #1, G_JOY_PREV.l
        bne.s   .no_fc
        bset.b  #0, G_JOY_PREV.l
.no_fc:
        ; Row 3: $fff7 -> Option (btn bit 1) = toggle music mode!
        move.w  #$fff7, JAG_DIR.w
        move.w  JAG_BTN.w, d1
        not.w   d1
        btst    #1, d1
        sne     d2
        tst.b   d2
        beq.s   .o_clr
        tst.b   jag_prev_o
        bne.s   .o_clr
        bsr.w   toggle_music_mode
.o_clr:
        move.b  d2, jag_prev_o
        movem.l (a7)+, d0-d3
.rj_done:
        rts

; ============================================================================
; bl_pause_overlay — Pause Castle Minimap ([P], [;], or JagPad Pause)
;   Shows 16x16 visited room grid, lamp-rack rooms, blinking current room,
;   live room exits from $76e0, 9-lamp rack ($76f2), and [M]/[V] quick toggles!
; ============================================================================
bl_pause_overlay:
        movem.l d0-d7/a0-a6, -(a7)
        bsr.w   mark_room_visited

        ; Wait for any pending VBL flip to settle so we draw onto the displayed buffer!
.po_fwait:
        tst.w   flip_pending
        bne.s   .po_fwait
        tst.w   ste_present
        beq.s   .po_stfm
        move.w  #PF_STRIDE, po_stride
        lea     PF0_BASE, a5
        tst.b   disp_buf_idx
        beq.s   .po_pf_ok
        lea     PF1_BASE, a5
.po_pf_ok:
        ; Reset fine HScroll on visible playfield while paused? Keep word-aligned!
        move.w  cam_x_vis, d0
        lsr.w   #4, d0
        lsl.w   #3, d0
        adda.w  d0, a5
        bra.s   .po_draw
.po_stfm:
        move.w  #160, po_stride
        movea.l G_BUF_FRONT.l, a5
        adda.w  #16*160, a5
.po_draw:
        move.l  a5, po_base
        bsr.w   po_render_panel

        ; Wait for pause key release (if entered via P or ;)
        moveq   #20, d7
.po_rel:
        move.b  G_KEY_RAW.l, d1
        cmp.b   #$27, d1                ; Help still held?
        beq.s   .po_wait_v
        tst.b   d1
        beq.s   .po_loop_init
        btst    #4, d1                  ; key break sets bit 4
        bne.s   .po_loop_init
        cmp.b   #$10, $007502.l         ; P still held?
        bne.s   .po_loop_init
.po_wait_v:
        move.l  vbl_count, d0
.po_wv1:
        cmp.l   vbl_count, d0
        beq.s   .po_wv1
        dbra    d7, .po_rel

.po_loop_init:
        clr.b   prev_p_key
        clr.b   prev_m_key
        clr.b   prev_v_key
        clr.b   jag_pause_req
        clr.w   po_blink

.po_loop:
        ; Wait 1 VBL for clean ~2 Hz cursor blink
        move.l  vbl_count, d0
.po_wv:
        cmp.l   vbl_count, d0
        beq.s   .po_wv
        addq.w  #1, po_blink
        move.w  po_blink, d0
        and.w   #15, d0
        bne.s   .po_no_redr
        bsr.w   po_render_panel
.po_no_redr:
        ; Check resume: Undo ($26), L ($7502=$0c held), P edge, or JagPad Pause
        move.b  G_KEY_RAW.l, d0
        cmp.b   #$26, d0
        beq.s   .po_exit
        tst.b   d0
        beq.s   .po_no_l
        btst    #4, d0
        bne.s   .po_no_l
        cmp.b   #$0c, $007502.l         ; L key held?
        beq.s   .po_exit
.po_no_l:
        bsr.w   poll_hotkeys
        bsr.w   read_jagpad
        tst.b   jag_pause_req
        bne.s   .po_exit
        ; Redraw immediately if M or V toggled
        tst.b   title_dirty
        beq.s   .po_loop
        clr.b   title_dirty
        bsr.w   po_render_panel
        bra.s   .po_loop

.po_exit:
        clr.b   jag_pause_req
        clr.b   prev_p_key
        clr.b   title_dirty
        ; Invalidate playfield caches so next render restores clean room!
        move.w  #-1, pf_room0
        move.w  #-1, pf_room1
        clr.w   dirty_cnt0
        clr.w   dirty_cnt1
        clr.w   world_acc
        movem.l (a7)+, d0-d7/a0-a6
        rts

; Render centered minimap overlay panel inside playfield [x=48..271, y=14..145]
po_render_panel:
        movem.l d0-d7/a0-a6, -(a7)
        movea.l po_base, a5
        move.w  po_stride, d6

        ; 1. Fill dark panel box (col 3..16 -> x=48..271, y=14..145) with color 1 (black)
        move.w  #14, d0
        mulu.w  d6, d0
        lea     24(a5, d0.w), a0        ; x=48 (3*8=24)
        move.w  #131, d7                ; 132 rows
.box_r:
        movea.l a0, a1
        moveq   #13, d5                 ; 14 cols (224 px)
.box_c:
        move.l  #$ffff0000, (a1)+       ; color 1 = black (plane0=ffff, p1..3=0)
        clr.l   (a1)+
        dbra    d5, .box_c
        adda.w  d6, a0
        dbra    d7, .box_r

        ; 2. Draw crisp gold top/bottom border lines (color 6 = $fd7 gold: p1+p2)
        move.w  #14, d0
        mulu.w  d6, d0
        lea     24(a5, d0.w), a0
        move.w  #131, d1
        mulu.w  d6, d1
        lea     0(a0, d1.w), a1
        moveq   #13, d5
.brd_lp:
        move.l  #$0000ffff, (a0)+       ; p1=ffff, p2=ffff -> color 6
        move.l  #$ffff0000, (a0)+
        move.l  #$0000ffff, (a1)+
        move.l  #$ffff0000, (a1)+
        dbra    d5, .brd_lp

        ; 3. Title line: "CASTLE MAP"
        move.w  #18, d0
        mulu.w  d6, d0
        lea     0(a5, d0.w), a4
        move.l  a4, d0
        move.w  #135, d6
        moveq   #9, d4                  ; white
        lea     po_title_str(pc), a0
        bsr.w   po_draw_str

        ; 4. Draw 16x16 room grid (word-aligned at x=64, 4-px pitch -> 3x3 cells never cross words!)
        moveq   #0, d7                  ; room id 0..255
.grid_lp:
        move.w  d7, d0
        lsr.w   #4, d0                  ; row (0..15)
        move.w  d7, d1
        and.w   #15, d1                 ; col (0..15)
        lsl.w   #2, d0
        add.w   #30, d0                 ; py (30..90)
        lsl.w   #2, d1
        add.w   #64, d1                 ; px (64..124, always 4-px aligned!)

        ; Pick cell color:
        ;   current room (blink) -> 9 (white) / 14 (orange)
        ;   lamp rack room ($12b2) -> 15 (yellow) if unvisited / 6 (gold)
        ;   visited outdoor ($00..$18) -> 8 (bright green)
        ;   visited castle  ($19..$ff) -> 4 (light stone)
        ;   unvisited -> 2 (slate blue)
        moveq   #2, d4
        ; Check visited bit
        move.w  d7, d2
        lsr.w   #3, d2
        move.w  d7, d3
        and.w   #7, d3
        lea     visited_rooms, a0
        btst.b  d3, (a0, d2.w)
        beq.s   .chk_lamp
        moveq   #4, d4
        cmp.w   #$18, d7
        bhi.s   .chk_lamp
        moveq   #8, d4
.chk_lamp:
        lea     $0012b2.l, a0
        moveq   #19, d3
.lp_chk:
        cmp.b   (a0)+, d7
        beq.s   .is_lamp
        dbra    d3, .lp_chk
        bra.s   .chk_cur
.is_lamp:
        moveq   #6, d4
.chk_cur:
        moveq   #0, d3
        move.b  G_ROOM_ID.l, d3
        cmp.w   d3, d7
        bne.s   .draw_cell
        moveq   #9, d4
        btst    #4, po_blink+1
        beq.s   .draw_cell
        moveq   #14, d4
.draw_cell:
        bsr.w   po_fill_4x4
        addq.w  #1, d7
        cmp.w   #256, d7
        blt.s   .grid_lp

        ; 5. Draw Room ID + visited count on right side (x=148)
        lea     po_line_buf, a0
        move.b  #'R', (a0)+
        move.b  #'O', (a0)+
        move.b  #'O', (a0)+
        move.b  #'M', (a0)+
        move.b  #' ', (a0)+
        move.b  #'$', (a0)+
        moveq   #0, d0
        move.b  G_ROOM_ID.l, d0
        bsr.w   fmt_hex2
        move.b  #' ', (a0)+
        cmp.b   #$18, G_ROOM_ID.l
        bhi.s   .lbl_in
        move.b  #'O', (a0)+
        move.b  #'U', (a0)+
        move.b  #'T', (a0)+
        bra.s   .lbl_end
.lbl_in:
        move.b  #'I', (a0)+
        move.b  #'N', (a0)+
        move.b  #'D', (a0)+
.lbl_end:
        clr.b   (a0)
        move.w  #28, d0
        mulu.w  po_stride, d0
        lea     0(a5, d0.w), a4
        move.l  a4, d0
        move.w  #148, d6
        moveq   #9, d4
        lea     po_line_buf, a0
        bsr.w   po_draw_str

        ; Count visited rooms (popcount 32 bytes)
        lea     visited_rooms, a0
        moveq   #0, d2
        moveq   #31, d3
.vc_b:
        move.b  (a0)+, d0
        moveq   #7, d1
.vc_bt:
        lsr.b   #1, d0
        bcc.s   .vc_no
        addq.w  #1, d2
.vc_no:
        dbra    d1, .vc_bt
        dbra    d3, .vc_b
        lea     po_line_buf, a0
        move.b  #'V', (a0)+
        move.b  #'I', (a0)+
        move.b  #'S', (a0)+
        move.b  #':', (a0)+
        move.w  d2, d0
        bsr.w   fmt_dec3
        move.b  #'/', (a0)+
        move.b  #'2', (a0)+
        move.b  #'5', (a0)+
        move.b  #'3', (a0)+
        clr.b   (a0)
        move.w  #38, d0
        mulu.w  po_stride, d0
        lea     0(a5, d0.w), a4
        move.l  a4, d0
        move.w  #148, d6
        moveq   #8, d4
        lea     po_line_buf, a0
        bsr.w   po_draw_str

        ; 6. Draw 9-lamp rack status ($76f2..$76fa, +9 if $752e != 0)
        lea     $0076f2.l, a2
        tst.w   $00752e.l
        beq.s   .lm_p0
        adda.w  #9, a2
.lm_p0:
        moveq   #0, d5                  ; placed count (entry >= 9 means placed/done)
        moveq   #8, d7
.lm_lp:
        moveq   #0, d0
        move.b  (a2, d7.w), d0
        cmp.b   #9, d0
        blo.s   .lm_no
        addq.w  #1, d5
.lm_no:
        dbra    d7, .lm_lp
        lea     po_line_buf, a0
        move.b  #'L', (a0)+
        move.b  #'A', (a0)+
        move.b  #'M', (a0)+
        move.b  #'P', (a0)+
        move.b  #'S', (a0)+
        move.b  #':', (a0)+
        move.b  #' ', (a0)+
        move.b  d5, d0
        add.b   #'0', d0
        move.b  d0, (a0)+
        move.b  #'/', (a0)+
        move.b  #'9', (a0)+
        clr.b   (a0)
        move.w  #50, d0
        mulu.w  po_stride, d0
        lea     0(a5, d0.w), a4
        move.l  a4, d0
        move.w  #148, d6
        moveq   #15, d4
        lea     po_line_buf, a0
        bsr.w   po_draw_str

        ; Draw 3x3 lamp mini-grid (x=148, y=58)
        moveq   #0, d7
.lgrid:
        moveq   #0, d0
        move.w  d7, d0
        divu.w  #3, d0
        move.w  d0, d1                  ; row
        swap    d0                      ; col
        mulu.w  #7, d1
        add.w   #58, d1                 ; py
        mulu.w  #7, d0
        add.w   #148, d0                ; px
        exg     d0, d1
        moveq   #2, d4                  ; unlit = blue
        cmp.b   #9, (a2, d7.w)
        blo.s   .lg_dr
        moveq   #15, d4                 ; lit = bright yellow
.lg_dr:
        bsr.w   po_fill_4x4
        addq.w  #1, d7
        cmp.w   #9, d7
        blt.s   .lgrid

        ; 7. Legend + footer toggles ([M] music, [V] fps, RESUME: P/L)
        move.w  #112, d0
        mulu.w  po_stride, d0
        lea     0(a5, d0.w), a4
        move.l  a4, d0
        move.w  #58, d6
        moveq   #6, d4
        lea     po_leg_str(pc), a0
        bsr.w   po_draw_str

        move.w  #122, d0
        mulu.w  po_stride, d0
        lea     0(a5, d0.w), a4
        move.l  a4, d0
        move.w  #58, d6
        moveq   #9, d4
        lea     mus_fg_str(pc), a0
        tst.w   music_mode
        beq.s   .po_m0
        lea     mus_tf_str(pc), a0
.po_m0:
        bsr.w   po_draw_str

        move.w  #132, d0
        mulu.w  po_stride, d0
        lea     0(a5, d0.w), a4
        move.l  a4, d0
        move.w  #58, d6
        moveq   #9, d4
        lea     po_fps25_str(pc), a0
        cmp.w   #1, render_cap
        bne.s   .po_f25
        lea     po_fps50_str(pc), a0
.po_f25:
        bsr.w   po_draw_str

        movem.l (a7)+, d0-d7/a0-a6
        rts

po_draw_str:
        movem.l d0-d7/a0-a6, -(a7)
        movea.l d0, a5
        move.w  d4, a6
        move.w  po_stride, d7
        bsr.w   draw_str_common
        movem.l (a7)+, d0-d7/a0-a6
        rts

; po_fill_4x4 — draw solid 4x4 px cell at (d1=px, d0=py) color d4 on a5 (stride po_stride)
po_fill_4x4:
        movem.l d0-d5/a0, -(a7)
        mulu.w  po_stride, d0
        move.w  d1, d2
        lsr.w   #4, d2
        lsl.w   #3, d2
        add.w   d2, d0
        lea     0(a5, d0.w), a0
        and.w   #15, d1
        move.w  #$e000, d2
        lsr.w   d1, d2
        move.w  d2, d3
        not.w   d3
        moveq   #2, d5
.fc_r:
        and.w   d3, 0(a0)
        and.w   d3, 2(a0)
        and.w   d3, 4(a0)
        and.w   d3, 6(a0)
        btst    #0, d4
        beq.s   .fc0
        or.w    d2, 0(a0)
.fc0:   btst    #1, d4
        beq.s   .fc1
        or.w    d2, 2(a0)
.fc1:   btst    #2, d4
        beq.s   .fc2
        or.w    d2, 4(a0)
.fc2:   btst    #3, d4
        beq.s   .fc3
        or.w    d2, 6(a0)
.fc3:
        adda.w  po_stride, a0
        dbra    d5, .fc_r
        movem.l (a7)+, d0-d5/a0
        rts

fmt_hex2:
        move.b  d0, d1
        lsr.b   #4, d1
        bsr.s   .fh_n
        move.b  d0, d1
        and.b   #$0f, d1
.fh_n:
        cmp.b   #10, d1
        blo.s   .fh_d
        add.b   #'A'-10, d1
        move.b  d1, (a0)+
        rts
.fh_d:
        add.b   #'0', d1
        move.b  d1, (a0)+
        rts

fmt_dec3:
        and.l   #$ffff, d0
        divu.w  #100, d0
        add.b   #'0', d0
        move.b  d0, (a0)+
        clr.w   d0
        swap    d0
        divu.w  #10, d0
        add.b   #'0', d0
        move.b  d0, (a0)+
        swap    d0
        add.b   #'0', d0
        move.b  d0, (a0)+
        rts

; ============================================================================
; Phase 2 — 4-Channel Stereo STE / Falcon DMA Audio Engine (BLAUD.BIN @ $0cf800)
;           + Dual Soundtrack: Fred Gray (16-bit) / Tim Follin (C64 BLC64.BIN)
;   Ch 0: Harpsichord/Lute or C64 Pulse/Tri (L-weighted)
;   Ch 1: Woodwind/Strings or C64 Pulse/Tri (R-weighted)
;   Ch 2: Bass Lute/Organ  or C64 Pulse/Tri (center)
;   Ch 3: Sampled PCM SFX  (center, saturated)
;   Title: 12,517 Hz (4 x 500 B ring), Gameplay: 6,258.5 Hz (4 x 250 B ring)
; ============================================================================
dma_init:
        tst.w   has_dma
        beq.w   .di_no
        ; Allow DMA on 68000 STE/Mega STE OR Falcon 030 (skip TT030)
        tst.w   cpu_020
        beq.s   .di_cpuok
        tst.w   is_falcon
        beq.w   .di_no
.di_cpuok:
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

        ; Bus-error-guarded Falcon 030 DMA Sound Crossbar init ($ff8930..$ff893a)
        tst.w   is_falcon
        beq.s   .di_mw
        move.w  sr, d7
        move.w  #$2700, sr
        move.l  $8.w, a4
        move.l  a7, a6
        lea     .di_xb_done(pc), a0
        move.l  a0, $8.w
        tst.w   XB_MODE.w
        move.w  #$0001, XB_MODE.w       ; DMA Play -> DAC (no handshake)
        clr.w   XB_SRC.w
        clr.w   XB_DST.w
        clr.b   XB_GAIN.w
        move.b  #$03, XB_MIX.w          ; internal 25.175 MHz clock, adder = matrix
        clr.w   XB_DATA.w
        clr.b   DMA_TRACK.w
.di_xb_done:
        move.l  a6, a7
        move.l  a4, $8.w
        move.w  d7, sr
        bra.s   .di_cache_ptrs

.di_mw:
        ; Initialize LMC1992 Microwire volume/tone/mix with safe timeout (STE / Mega STE only)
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

.di_cache_ptrs:
        ; Cache BLAUD.BIN header pointers
        lea     BLAUD_BASE, a0
        move.l  $08(a0), aud_waves
        move.l  $0c(a0), aud_noise
        move.l  $10(a0), aud_vol
        move.l  $14(a0), aud_plut
        move.l  $18(a0), aud_sdesc
        ; Default per-voice wavetable bases -> Fred Gray (ch 0/1/2)
        move.l  $08(a0), d0
        move.l  d0, v0_wave_base
        add.l   #$1000, d0
        move.l  d0, v1_wave_base
        add.l   #$1000, d0
        move.l  d0, v2_wave_base
        ; Cache Tim Follin C64 bank if present
        clr.w   has_c64
        cmp.l   #'BLC6', BLC64_BASE.l
        bne.s   .di_no_c64
        lea     BLC64_BASE, a0
        move.l  $08(a0), c64_waves
        move.l  $0c(a0), c64_flut
        move.w  #1, has_c64
        clr.w   c64_active_song
        st.b    c64_need_reset
.di_no_c64:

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
;   In music_mode == 1 (Tim Follin C64), drives voices from BLC64.BIN instead of YM!
bl_audio_ym:
        tst.w   dma_active
        beq.w   .ym_stfm
        tst.w   music_mode
        beq.s   .ym_fred_gray
        tst.w   has_c64
        beq.s   .ym_fred_gray
        bsr.w   c64_music_tick
        rts
.ym_fred_gray:
        ; Ensure Fred Gray wave bases are active
        move.l  aud_waves, d0
        move.l  d0, v0_wave_base
        add.l   #$1000, d0
        move.l  d0, v1_wave_base
        add.l   #$1000, d0
        move.l  d0, v2_wave_base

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

; ============================================================================
; c64_music_tick — 50 Hz Tim Follin C64 bytecode player (BLC64.BIN @ $0e3800)
;   Supports $00 END, $01..$7f WAIT, $80..$82 OFF, $90..$92 PULSE, $a0..$a2 TRI,
;   $b0..$b2 NOISE, $c0..$c2 VOL, and $ff off16 len8 (1-level phrase CALL).
; ============================================================================
c64_music_tick:
        movem.l d0-d4/a0-a2, -(a7)
        ; Check mute ($7504)
        tst.b   $007504.l
        bne.s   .cm_unmuted
        clr.w   v0_vol
        clr.w   v1_vol
        clr.w   v2_vol
        bra.w   .cm_done
.cm_unmuted:
        ; Determine desired song: 0 = title (!play_active), 1 = game (play_active)
        moveq   #0, d0
        tst.w   play_active
        beq.s   .cm_s0
        moveq   #1, d0
.cm_s0:
        tst.b   c64_need_reset
        bne.s   .cm_reset
        cmp.w   c64_active_song, d0
        beq.w   .cm_run
.cm_reset:
        move.w  d0, c64_active_song
        clr.b   c64_need_reset
        lea     BLC64_BASE, a0
        tst.w   d0
        beq.s   .cm_ld_t
        move.l  $18(a0), d1             ; game_addr
        move.l  $1c(a0), c64_loop_ptr
        bra.s   .cm_ld_ok
.cm_ld_t:
        move.l  $10(a0), d1             ; title_addr
        move.l  $14(a0), c64_loop_ptr
.cm_ld_ok:
        move.l  d1, c64_base_ptr
        move.l  d1, c64_ptr
        clr.w   c64_wait
        clr.w   c64_call_rem
        clr.w   v0_vol
        clr.w   v1_vol
        clr.w   v2_vol
        clr.b   v0_is_noise
        clr.b   v1_is_noise
        clr.b   v2_is_noise
        move.l  c64_waves, d1
        move.l  d1, v0_wave_base
        move.l  d1, v1_wave_base
        move.l  d1, v2_wave_base

.cm_run:
        tst.w   c64_wait
        beq.s   .cm_fetch
        subq.w  #1, c64_wait
        bra.w   .cm_done

.cm_fetch:
        movea.l c64_ptr, a0
        movea.l c64_flut, a1
        move.w  #64, d4                 ; safety guard against malformed stream loop
.cm_lp:
        ; Check if inside a phrase CALL and finished
        tst.w   c64_call_rem
        beq.s   .cm_no_ret
        move.l  a0, d0
        sub.l   c64_call_end, d0
        blo.s   .cm_no_ret
        movea.l c64_ret_ptr, a0
        clr.w   c64_call_rem
.cm_no_ret:
        moveq   #0, d0
        move.b  (a0)+, d0
        beq.s   .cm_eof
        bmi.s   .cm_cmd
        ; $01..$7f: WAIT n frames (set wait = n - 1, finish this tick)
        subq.w  #1, d0
        move.w  d0, c64_wait
        move.l  a0, c64_ptr
        bra.w   .cm_done

.cm_eof:
        movea.l c64_loop_ptr, a0
        clr.w   c64_call_rem
        dbra    d4, .cm_lp
        move.l  a0, c64_ptr
        bra.w   .cm_done

.cm_cmd:
        cmp.b   #$ff, d0
        bne.s   .cm_voice
        ; $ff off_hi off_lo len (1-level CALL)
        moveq   #0, d1
        move.b  (a0)+, d1
        lsl.w   #8, d1
        move.b  (a0)+, d1
        moveq   #0, d2
        move.b  (a0)+, d2               ; len
        move.l  a0, c64_ret_ptr
        move.w  #1, c64_call_rem
        movea.l c64_base_ptr, a0
        adda.w  d1, a0
        move.l  a0, d1
        add.l   d2, d1
        move.l  d1, c64_call_end
        dbra    d4, .cm_lp
        move.l  a0, c64_ptr
        bra.w   .cm_done

.cm_voice:
        move.w  d0, d1
        and.w   #3, d1                  ; voice index 0..2
        and.w   #$f0, d0                ; opcode class
        lea     v0_vol, a2
        move.w  d1, d2
        add.w   d2, d2
        cmp.b   #$80, d0
        bne.s   .cm_chk_c0
        ; OFF
        clr.w   0(a2, d2.w)
        bra.w   .cm_next
.cm_chk_c0:
        cmp.b   #$c0, d0
        bne.s   .cm_set
        ; VOL only
        moveq   #0, d3
        move.b  (a0)+, d3
        and.w   #$0f, d3
        move.w  d3, 0(a2, d2.w)
        bra.s   .cm_next
.cm_set:
        moveq   #0, d3
        move.b  (a0)+, d3               ; vol (0..15)
        and.w   #$0f, d3
        move.w  d3, 0(a2, d2.w)
        moveq   #0, d3
        move.b  (a0)+, d3               ; flut_idx or noise step byte
        cmp.b   #$b0, d0
        beq.s   .cm_noise
        ; Melodic pulse ($90) or triangle ($a0)
        lea     v0_is_noise, a2
        clr.b   0(a2, d1.w)
        add.w   d3, d3
        move.w  0(a1, d3.w), d3         ; phase step @ 6,258.5 Hz
        tst.w   dma_rate_mode
        beq.s   .cm_sp_ok
        lsr.w   #1, d3                  ; halve for 12,517 Hz title mode
.cm_sp_ok:
        lea     v0_step, a2
        move.w  d3, 0(a2, d2.w)
        ; Set wavetable bank pointer ($90=C64 25% pulse, $a0=BLAUD warm wave 1)
        move.l  c64_waves, d3
        cmp.b   #$a0, d0
        bne.s   .cm_wb_ok
        move.l  aud_waves, d3
        add.l   #$1000, d3              ; reuse BLAUD wave 1 (smooth woodwind/triangle)
.cm_wb_ok:
        lea     v0_wave_base, a2
        move.w  d1, d2
        lsl.w   #2, d2
        move.l  d3, 0(a2, d2.w)
        bra.s   .cm_next
.cm_noise:
        lea     v0_is_noise, a2
        move.b  #1, 0(a2, d1.w)
        lsl.w   #5, d3
        tst.w   dma_rate_mode
        beq.s   .cm_ns_ok
        lsr.w   #1, d3
.cm_ns_ok:
        lea     v0_step, a2
        move.w  d3, 0(a2, d2.w)
.cm_next:
        dbra    d4, .cm_lp
        move.l  a0, c64_ptr
.cm_done:
        movem.l (a7)+, d0-d4/a0-a2
        rts

; dma_vbl_service — fill up to 2 ahead quadrants of the 4-chunk stereo DMA ring
dma_vbl_service:
        movem.l d0-d7/a0-a3, -(a7)

        ; Select chunk params: d5 = chunk_frames (125/250), d6 = chunk_bytes (250/500)
        tst.w   dma_rate_mode
        bne.s   .dvs_hi
        move.w  #DMA_CH_LO, d5
        move.w  #DMA_CH_LO*2, d6
        move.l  #DMA_CH_LO*8, d4
        move.w  #(DMA_CH_LO/5)-1, dma_cur_f5
        bra.s   .dvs_rd
.dvs_hi:
        move.w  #DMA_CH_HI, d5
        move.w  #DMA_CH_HI*2, d6
        move.l  #DMA_CH_HI*8, d4
        move.w  #(DMA_CH_HI/5)-1, dma_cur_f5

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

        ; ---- Pass 0: Ch 0 (Fred Gray Lute or C64 Pulse/Tri, L-weighted: L=s0, R=s0>>1) ----
        move.w  v0_vol, d0
        beq.w   .p0_clr
        tst.b   v0_is_noise
        bne.w   .p0_noise
        ; Fast 1-lookup pre-scaled wavetable path
        lsl.w   #8, d0
        movea.l v0_wave_base, a1
        adda.w  d0, a1
        move.b  v0_frac, d0
        moveq   #0, d1
        move.b  v0_idx, d1
        move.w  v0_step, d3
        move.b  d3, d2                  ; step_lo
        lsr.w   #8, d3                  ; step_hi
        move.w  dma_cur_f5, d6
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

        ; ---- Pass 1: Ch 1 (Fred Gray Woodwind or C64 Pulse/Tri, R-weighted: L+=s1>>1, R+=s1) ----
.pass1:
        move.w  v1_vol, d0
        beq.w   .pass2
        tst.b   v1_is_noise
        bne.w   .p1_noise
        ; Fast 1-lookup pre-scaled wavetable path
        lsl.w   #8, d0
        movea.l v1_wave_base, a1
        adda.w  d0, a1
        move.b  v1_frac, d0
        moveq   #0, d1
        move.b  v1_idx, d1
        move.w  v1_step, d3
        move.b  d3, d2
        lsr.w   #8, d3
        move.w  dma_cur_f5, d6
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

        ; ---- Pass 2: Ch 2 (Fred Gray Bass or C64 Pulse/Tri, center: L+=s2, R+=s2) ----
.pass2:
        move.w  v2_vol, d0
        beq.w   .pass3
        tst.b   v2_is_noise
        bne.w   .p2_noise
        ; Fast 1-lookup pre-scaled wavetable path
        lsl.w   #8, d0
        movea.l v2_wave_base, a1
        adda.w  d0, a1
        move.b  v2_frac, d0
        moveq   #0, d1
        move.b  v2_idx, d1
        move.w  v2_step, d3
        move.b  d3, d2
        lsr.w   #8, d3
        move.w  dma_cur_f5, d6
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

pal_ste_splash:
        dc.w    $400, $5ba, $fff, $765, $760, $4a9, $f65, $650
        dc.w    $444, $000, $544, $555, $655, $666, $766, $494
pal_ste_title:
        dc.w    $556, $000, $bbc, $ccd, $dde, $5ba, $feb, $b50
        dc.w    $b60, $fff, $aef, $83f, $516, $f00, $fd1, $ff1
pal_ste_ingame:
        dc.w    $600, $000, $bbc, $ccd, $dde, $5ba, $feb, $b50
        dc.w    $b60, $fff, $aef, $83f, $516, $f00, $fd1, $ff1

credit_str:
        dc.b    'enhanced by dad_prg v2.0', 0
mus_fg_str:
        dc.b    '[M] MUS: FRED GRAY ', 0
mus_tf_str:
        dc.b    '[M] MUS: TIM FOLLIN', 0
po_title_str:
        dc.b    'CASTLE MAP', 0
po_leg_str:
        dc.b    'GRN:OUT WHT:CUR GLD:LMP', 0
po_fps25_str:
        dc.b    '[V] FPS: 25  RESUME:P/L', 0
po_fps50_str:
        dc.b    '[V] FPS: 50  RESUME:P/L', 0
        even

font_4x5:
        dc.b    $0,$0,$0,$0,$0     ; ' '
        dc.b    $2,$2,$2,$0,$2     ; '!'
        dc.b    $5,$5,$0,$0,$0     ; '"'
        dc.b    $5,$f,$5,$f,$5     ; '#'
        dc.b    $7,$c,$6,$3,$e     ; '$'
        dc.b    $9,$1,$2,$4,$9     ; '%'
        dc.b    $6,$9,$6,$a,$5     ; '&'
        dc.b    $2,$2,$0,$0,$0     ; "'"
        dc.b    $2,$4,$4,$4,$2     ; '('
        dc.b    $4,$2,$2,$2,$4     ; ')'
        dc.b    $0,$a,$4,$a,$0     ; '*'
        dc.b    $0,$4,$e,$4,$0     ; '+'
        dc.b    $0,$0,$0,$2,$4     ; ','
        dc.b    $0,$0,$e,$0,$0     ; '-'
        dc.b    $0,$0,$0,$0,$4     ; '.'
        dc.b    $1,$2,$2,$4,$8     ; '/'
        dc.b    $6,$9,$9,$9,$6     ; '0'
        dc.b    $2,$6,$2,$2,$7     ; '1'
        dc.b    $e,$1,$6,$8,$f     ; '2'
        dc.b    $e,$1,$6,$1,$e     ; '3'
        dc.b    $9,$9,$f,$1,$1     ; '4'
        dc.b    $f,$8,$e,$1,$e     ; '5'
        dc.b    $7,$8,$e,$9,$6     ; '6'
        dc.b    $f,$1,$2,$4,$4     ; '7'
        dc.b    $6,$9,$6,$9,$6     ; '8'
        dc.b    $6,$9,$7,$1,$e     ; '9'
        dc.b    $0,$4,$0,$4,$0     ; ':'
        dc.b    $0,$4,$0,$4,$8     ; ';'
        dc.b    $2,$4,$8,$4,$2     ; '<'
        dc.b    $0,$e,$0,$e,$0     ; '='
        dc.b    $8,$4,$2,$4,$8     ; '>'
        dc.b    $e,$1,$6,$0,$4     ; '?'
        dc.b    $6,$9,$b,$8,$7     ; '@'
        dc.b    $6,$9,$f,$9,$9     ; 'A'
        dc.b    $e,$9,$e,$9,$e     ; 'B'
        dc.b    $7,$8,$8,$8,$7     ; 'C'
        dc.b    $e,$9,$9,$9,$e     ; 'D'
        dc.b    $f,$8,$e,$8,$f     ; 'E'
        dc.b    $f,$8,$e,$8,$8     ; 'F'
        dc.b    $7,$8,$b,$9,$7     ; 'G'
        dc.b    $9,$9,$f,$9,$9     ; 'H'
        dc.b    $e,$4,$4,$4,$e     ; 'I'
        dc.b    $1,$1,$1,$9,$6     ; 'J'
        dc.b    $9,$a,$c,$a,$9     ; 'K'
        dc.b    $8,$8,$8,$8,$f     ; 'L'
        dc.b    $9,$f,$f,$9,$9     ; 'M'
        dc.b    $9,$d,$b,$9,$9     ; 'N'
        dc.b    $6,$9,$9,$9,$6     ; 'O'
        dc.b    $e,$9,$e,$8,$8     ; 'P'
        dc.b    $6,$9,$9,$b,$7     ; 'Q'
        dc.b    $e,$9,$e,$a,$9     ; 'R'
        dc.b    $7,$8,$6,$1,$e     ; 'S'
        dc.b    $e,$4,$4,$4,$4     ; 'T'
        dc.b    $9,$9,$9,$9,$6     ; 'U'
        dc.b    $9,$9,$9,$6,$6     ; 'V'
        dc.b    $9,$9,$f,$f,$9     ; 'W'
        dc.b    $9,$6,$6,$6,$9     ; 'X'
        dc.b    $9,$9,$6,$2,$2     ; 'Y'
        dc.b    $f,$1,$6,$8,$f     ; 'Z'
        dc.b    $6,$4,$4,$4,$6     ; '['
        dc.b    $8,$4,$4,$2,$1     ; '\\'
        dc.b    $6,$2,$2,$2,$6     ; ']'
        dc.b    $4,$a,$0,$0,$0     ; '^'
        dc.b    $0,$0,$0,$0,$f     ; '_'
        even

; ============================================================================
; Runtime BSS (mapped at fixed $0bc600..$0bcbff, zeroed in bl_ste_init)
; ============================================================================
            rsset   BSS_FIXED
bss_start:      rs.b    0
world_acc:      rs.w    1
world_period:   rs.w    1
interp_frac:    rs.w    1
flip_pending:   rs.w    1
last_present_vbl: rs.l  1
pend_pf_addr:   rs.l    1
pend_fine_x:    rs.b    1
pend_linewid:   rs.b    1
pend_buf_idx:   rs.b    1
draw_buf_idx:   rs.b    1
disp_buf_idx:   rs.b    1
room_changed_flag: rs.b 1
interp_active:  rs.b    1
prev_room_id:   rs.b    1
prev_valid_cnt: rs.w    1
prev_cam_x:     rs.w    1
saved_cam_x:    rs.w    1
spr_x_shift:    rs.w    1
spr_behind:     rs.w    1
pf_room0:       rs.w    1
pf_room1:       rs.w    1
pf_cw0:         rs.w    1
pf_cw1:         rs.w    1
ind_prev_room:  rs.w    1
dirty_cnt0:     rs.w    1
dirty_cnt1:     rs.w    1
cur_pf_base:    rs.l    1
cache_ptr:      rs.l    1
ent_prev_buf:   rs.b    G_ENT_COUNT*6   ; 330 B
ent_save_buf:   rs.b    G_ENT_COUNT*4   ; 220 B
                rs.w    0
sp_sy:          rs.w    1
sp_sw:          rs.w    1
sp_skip:        rs.w    1
sp_h:           rs.w    1
sp_dw:          rs.w    1
sp_em1:         rs.w    1
sp_em3:         rs.w    1
sp_syinc:       rs.w    1
sp_blt_skew:    rs.b    1
sp_pad:         rs.b    1
; Phase 2 DMA audio runtime BSS
aud_waves:      rs.l    1
aud_noise:      rs.l    1
aud_vol:        rs.l    1
aud_plut:       rs.l    1
aud_sdesc:      rs.l    1
sfx_ptr:        rs.l    1
sfx_rem:        rs.w    1
sfx_step:       rs.w    1
sfx_vol:        rs.w    1
sfx_frac:       rs.b    1
sfx_prio:       rs.b    1
v0_vol:         rs.w    1
v1_vol:         rs.w    1
v2_vol:         rs.w    1
v0_step:        rs.w    1
v1_step:        rs.w    1
v2_step:        rs.w    1
v0_is_noise:    rs.b    1
v1_is_noise:    rs.b    1
v2_is_noise:    rs.b    1
v0_frac:        rs.b    1
v1_frac:        rs.b    1
v2_frac:        rs.b    1
v0_idx:         rs.b    1
v1_idx:         rs.b    1
v2_idx:         rs.b    1
v_pad:          rs.b    1
noise_off:      rs.w    1
dma_write_q:    rs.w    1
dma_play_q:     rs.w    1
dma_cur_frames: rs.w    1
dma_cur_bytes:  rs.w    1
; v2.0 runtime BSS (hardware flags, room-load profiler, Blitter tile scratch, C64 player, minimap)
has_ste_pal:    rs.w    1
is_megaste:     rs.w    1
is_falcon:      rs.w    1
is_fast_cpu:    rs.w    1
has_jagpad:     rs.w    1
has_c64:        rs.w    1
room_load_vbls: rs.w    1
room_load_start_vbl: rs.l 1
title_ink:      rs.w    1
str_stride:     rs.w    1
po_stride:      rs.w    1
po_base:        rs.l    1
po_blink:       rs.w    1
jag_prev_p:     rs.b    1
jag_prev_o:     rs.b    1
jag_pause_req:  rs.b    1
title_dirty:    rs.b    1
prev_m_key:     rs.b    1
prev_v_key:     rs.b    1
prev_p_key:     rs.b    1
c64_need_reset: rs.b    1
                rs.w    0
c64_active_song: rs.w   1
c64_waves:      rs.l    1
c64_flut:       rs.l    1
c64_base_ptr:   rs.l    1
c64_ptr:        rs.l    1
c64_loop_ptr:   rs.l    1
c64_ret_ptr:    rs.l    1
c64_call_end:   rs.l    1
c64_wait:       rs.w    1
c64_call_rem:   rs.w    1
v0_wave_base:   rs.l    1
v1_wave_base:   rs.l    1
v2_wave_base:   rs.l    1
tb_d0_save:     rs.l    1
tb_dst_y:       rs.w    1
tb_dst_w:       rs.w    1
tb_src_off:     rs.w    1
tb_dw:          rs.w    1
tb_h:           rs.w    1
tb_mwords:      rs.w    1
tb_em1:         rs.w    1
tb_em3:         rs.w    1
tb_src_yinc:    rs.w    1
tb_skew:        rs.b    1
tb_pad:         rs.b    1
visited_rooms:  rs.b    32
po_line_buf:    rs.b    40
dma_cur_f5:     rs.w    1
cache_base:     rs.l    1
cache_end:      rs.l    1
hud_dirty:      rs.b    1
hud_pad:        rs.b    1
bss_end:        rs.b    0
