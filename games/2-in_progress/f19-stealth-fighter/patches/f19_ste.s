; F-19 Stealth Fighter (Atari ST, PP HAGA) — Round 1 Runtime Payload
; Assembled with: vasmm68k_mot -Fbin -m68000 -spaces -o work/f19_ste.bin patches/f19_ste.s
;
; Resides in verified free RAM $0a2000..$0dafff (228 KB on 1 MB ST/STE, leaving
; 148 KB $0db000..$0fffff clear for HAGA + TOS + HDDRIVER.SYS backup!).
; RUNME trims its 1 MB F23 cache to $081000..$0a1fff ($21000 B = 132 KB) and places
; F19CAR (shared resident carrier kit) at $0a2000..$0a3fff, with 68000 & 68020+ 4 MB
; caches at $280100.
;
; Unified 1 MB-14 MB memory map ($0a2000..$0dafff):
;   $0a2000..$0a3fff  ( 8 KB) FILES/F19CAR (shared resident carrier battle group models)
;   $0a4000..$0a6fff  (12 KB) Payload code, state, jump table & embedded constants
;   $0a7000..$0aefff  (32 KB) recip_z_hi_tbl (flight LUT) / F19CAM streaming scratch (ov0)
;   $0af000..$0affff  ( 4 KB) vol_tbl (16 x 256 B signed volume table, [-63..+63])
;   $0b0000..$0b03ff  ( 1 KB) edge_recip_tbl (256 x long: ceil(2^32 / dy), 0-mismatch)
;   $0b0400..$0b09ff  (1.5KB) span_l_tbl (384 x long: mask16.w | byte_off.w, x=-32..351)
;   $0b0a00..$0b0fff  (1.5KB) span_r_tbl (384 x long: mask16.w | byte_off.w, x=-32..351)
;   $0b1000..$0b3fff  (12 KB) 16-byte-stride terrain vector tables A/B/C (3 x 4 KB)
;   $0b4000..$0b47cf  ( 2 KB) DMA_RING (4 x 500 B stereo / 4 x 126 B STE mono)
;   $0b4800..$0b48bf  (192 B) VCH_TABLE (4 x 48 B Virtual Paula channels for OctaMED)
;   $0b48c0..$0b4df7  (1.3KB) 30x36 B AC table ($0b48c0) + f19_ac.bin ($0b4cf8)
;   $0b5000..$0c04ff  (45.25KB) FILES/F19SFX ('F19S': 12 slots F-117A SFX + 2 jet engines)
;   $0c0500..$0c13ff  ( 3.75KB) f19_ui.bin (Pause Config Menu + MFD throttle + palette + sky)
;   $0c1400..$0d4fff  (79 KB) FILES/F19MUS ('F19M': play2 OctaMED MMD1 50Hz stream + 12 smp)
;   $0d5000..$0d8fff  (16 KB) FILES/F19MOD ('F19G': F-117A + MiG-29 + Su-27 + MiG-23 models)
;   $0d9000..$0dafff  ( 8 KB) FILES/F19CAM ('F19C': resident 9-theater code/tables + MIRAGE/MIG21)

        org     $0a4000

; ---- Option flag bits (written by f19patch.py into opt_flags) -------------
OPT_DMA         equ     0
OPT_BLT         equ     1
OPT_PROJ_LUT    equ     2
OPT_CLOCK60     equ     3
OPT_CREDIT      equ     4
OPT_F117_MODEL  equ     5
OPT_STE_PAL     equ     6
OPT_PAUSE_MENU  equ     7

; ---- Fixed data addresses -------------------------------------------------
RECIP_Z_TBL     equ     $0a7000
VOL_TBL_BASE    equ     $0af000
EDGE_RECIP_TBL  equ     $0b0000
SPAN_L_TBL      equ     $0b0400
SPAN_L_ZERO     equ     $0b0480
SPAN_R_TBL      equ     $0b0a00
SPAN_R_ZERO     equ     $0b0a80
TERR_TBL_A      equ     $0b1000
TERR_TBL_B      equ     $0b2000
TERR_TBL_C      equ     $0b3000
DMA_RING_BASE   equ     $0b4000
VCH_TABLE_BASE  equ     $0b4800
F19SFX_BASE     equ     $0b5000
F19UI_BASE      equ     $0c0500
F19UI_MAX       equ     $0f00
F19MUS_BASE     equ     $0c1400
F19MOD_BASE     equ     $0d5000
F19CAM_BASE     equ     $0d9000

; Virtual Paula channel struct (48 bytes x 4)
VCH_CUR_PTR     equ     0               ; .l
VCH_CUR_LEN     equ     4               ; .l (bytes)
VCH_NEXT_PTR    equ     8               ; .l (0 if one-shot)
VCH_NEXT_LEN    equ     12              ; .l (bytes)
VCH_POS_INT     equ     16              ; .w
VCH_POS_FRAC    equ     18              ; .w
VCH_STEP_INT    equ     20              ; .w
VCH_STEP_FRAC   equ     22              ; .w
VCH_VOL         equ     24              ; .w (0..15)
VCH_ACTIVE      equ     26              ; .b (0/1)
VCH_PAD         equ     27              ; .b
VCH_SIZE        equ     48

; DMA ring sizes (Mode 1 = 12,517 Hz stereo; Mode 2 = 6,258 Hz STE / 12,517 Hz Falcon mono)
MUS_RING_BYTES  equ     2000            ; 4 x 500 B (250 stereo frames)
MUS_SLOT_BYTES  equ     500
MUS_SLOT_SAMPS  equ     250
FLT_SLOT_SRC    equ     126             ; 21 x 6 = 126 mono 6,258 Hz samples (even, 20.13 ms)
FLT_SLOT_STE    equ     126             ; STE/MegaSTE native $80 (6,258 Hz mono)
FLT_RING_STE    equ     504             ; 4 x 126 B (even-aligned)
FLT_SLOT_FAL    equ     252             ; Falcon doubled $81 (12,517 Hz mono)
FLT_RING_FAL    equ     1008            ; 4 x 252 B

; ---- Game RAM addresses (F1A + F23) ---------------------------------------
F1A_SND_BUSY    equ     $00716c         ; .w non-zero while SFX/title active
F1A_SND_LOOP    equ     $00716e         ; .w 1 if looping SFX
F1A_SND_LVL     equ     $00cd22         ; .w sound enable level (0 = off)
F1A_PAUSED      equ     $00cea0         ; .w 1 when game paused
F1A_CMP50_IMM   equ     $00ce60         ; immediate word inside cmpi.w #$32,$cd2a.l
F1A_NO_ENGINE   equ     $00cd24         ; .w 1 when engine noise suppressed
F1A_TEXT_DRAW   equ     $00e2fa         ; draws string (a2), d0=x, d1=w, d2=y
F1A_VBL_NOISE_RET equ   $00cdd6
F1A_VBL_PCM_TEST  equ   $00cd5c
F1A_VBL_PCM_SKIP  equ   $00cdca
F1A_TIMERC_DONE equ     $007136
F1A_PCM_ORIG    equ     $03e2f4
F1A_TMUS_ORIG   equ     $014276
F1A_C91A_ORIG   equ     $00c91a
F23_FENTER_ORIG equ     $01efc8
F23_FEXIT_ORIG  equ     $0203f4
F23_PITCH       equ     $005b2e         ; .w signed 16-bit pitch angle
F23_THROTTLE    equ     $005b98         ; .w throttle 0..100
F23_COCKPIT_FLG equ     $005ba2         ; .w 1=cockpit, 0=exterior chase
F23_NIGHT_FLG   equ     $005b0c         ; .w 1=night, 0=day
F23_PAL_DAY     equ     $0046b8         ; 16-word day palette
F23_PAL_DAY_L1  equ     $0046ba         ; idx 1 theater land color
F23_PAL_DAY_SKY equ     $0046c6         ; idx 7 theater sky color
F23_MOD_6C      equ     $004376         ; $41c6 + $6c*4 (clean player aircraft)
F23_MOD_6D      equ     $00437a         ; $41c6 + $6d*4 (gear-down player aircraft)
F23_MOD_70      equ     $004386         ; $41c6 + $70*4 (MiG-23 Flogger)
F23_MOD_7A      equ     $0043ae         ; $41c6 + $7a*4 (MiG-29 Fulcrum)
F23_MOD_7B      equ     $0043b2         ; $41c6 + $7b*4 (player shadow)
F23_MOD_7C      equ     $0043b6         ; $41c6 + $7c*4 (Su-27 Flanker, empty in stock)
F1A_AC_SU27_MOD equ     $0024b0         ; .w aircraft table [4] Su-27 model offset ($14->$16)
F1A_FLIGHT_LIVE equ     $00cd50         ; .w 1 while flight live (0 during fades/menus)
F23_HEAD_SIG    equ     $0215b8         ; 'HEAD' when live flight active

F23_MAT         equ     $020424         ; 9 words (3x3), +$12=$20436, +$2a..$32=out
F23_MAT_OBJ     equ     $0233b0         ; 9 words (chase/object matrix)
F23_SHIFT       equ     $0241fc         ; .w projection shift (8 normal, 9 zoom)
F23_XOFF        equ     $024ea4         ; .w viewport center X (160)
F23_YOFF        equ     $024ea6         ; .w viewport center Y
F23_CLIP        equ     $024e8c         ; 4 words minx,maxx,miny,maxy
F23_PROJ_OUT    equ     $04a21a         ; 12 bytes/vert: flg.w, x.l, y.l, ovf.w
F23_SPAN_L      equ     $04a85a
F23_SPAN_R      equ     $04a9fa
F23_MASK_TBL    equ     $00aeca
F23_SPAN_C6     equ     $024f38         ; .l plane 0/1 fill pattern
F23_SPAN_C7     equ     $024f3c         ; .l plane 2/3 fill pattern
F23_PT_MASK     equ     $00afaa
F23_PT_ROWTBL   equ     $00b02a
F23_SKY_TBL     equ     $00cca2

; ---- Hardware registers ---------------------------------------------------
HW_YM           equ     $ffff8800
HW_DMA_CTRL     equ     $ffff8901
HW_DMA_SHI      equ     $ffff8903
HW_DMA_SMID     equ     $ffff8905
HW_DMA_SLO      equ     $ffff8907
HW_DMA_CHI      equ     $ffff8909
HW_DMA_CMID     equ     $ffff890b
HW_DMA_CLO      equ     $ffff890d
HW_DMA_EHI      equ     $ffff890f
HW_DMA_EMID     equ     $ffff8911
HW_DMA_ELO      equ     $ffff8913
HW_DMA_MODE     equ     $ffff8921
HW_MW_DATA      equ     $ffff8922
HW_MW_MASK      equ     $ffff8924
HW_XB_CTRL      equ     $ffff8930
HW_PAL          equ     $ffff8240
HW_MFP_IERA     equ     $fffffa07
HW_MFP_IERB     equ     $fffffa09
HW_MFP_ISRA     equ     $fffffa0f
HW_MFP_IMRA     equ     $fffffa13
HW_MFP_TBCR     equ     $fffffa1b
HW_MFP_TBDR     equ     $fffffa21

HW_BLT_HALFTONE equ     $ffff8a00
HW_BLT_SXINC    equ     $ffff8a20
HW_BLT_SYINC    equ     $ffff8a22
HW_BLT_ENDM1    equ     $ffff8a28
HW_BLT_ENDM2    equ     $ffff8a2a
HW_BLT_ENDM3    equ     $ffff8a2c
HW_BLT_DXINC    equ     $ffff8a2e
HW_BLT_DYINC    equ     $ffff8a30
HW_BLT_DST      equ     $ffff8a32
HW_BLT_XCNT     equ     $ffff8a36
HW_BLT_YCNT     equ     $ffff8a38
HW_BLT_HOP      equ     $ffff8a3a
HW_BLT_OP       equ     $ffff8a3b
HW_BLT_CTRL     equ     $ffff8a3c

; ===========================================================================
; Header ($0b3000..$0b3027)
; ===========================================================================
hdr_magic:      dc.b    'F','1','9','P'         ; +$00
hdr_init:       bra.w   f19_ste_init            ; +$04
hw_mch:         dc.l    0                       ; +$08 _MCH cookie
hw_vdo:         dc.l    0                       ; +$0c _VDO cookie
hw_cpu:         dc.l    0                       ; +$10 _CPU cookie
hw_snd:         dc.l    0                       ; +$14 _SND cookie
hw_hz60:        dc.w    0                       ; +$18 1 if 60 Hz at boot
hw_longframe:   dc.w    0                       ; +$1a $59e.w
hw_dma_ok:      dc.w    0                       ; +$1c 1 if STE/MegaSTE DMA enabled
hw_blt_ok:      dc.w    0                       ; +$1e 1 if 8MHz STE Blitter enabled
opt_flags:      dc.w    0                       ; +$20 feature bitmask
dma_active:     dc.w    0                       ; +$22 runtime state: 1 if DMA SFX started
dma_count:      dc.w    0                       ; +$24 runtime counter: DMA SFX starts
terr_c0_zero:   dc.w    0                       ; +$26 runtime flag: $4652 entry 0 == 0

; ===========================================================================
; Fixed jump table ($0b3028..$0b3087) — 4 bytes per slot (bra.w)
; ===========================================================================
jt_ym_init:     bra.w   fn_ym_init              ; +$28 ($0b3028)
jt_ym_timerc:   bra.w   fn_ym_timerc            ; +$2c ($0b302c)
jt_ym_noise_on: bra.w   fn_ym_noise_on          ; +$30 ($0b3030)
jt_ym_noise_off: bra.w  fn_ym_noise_off         ; +$34 ($0b3034)
jt_credit:      bra.w   fn_credit               ; +$38 ($0b3038)
jt_pcm_start:   bra.w   fn_pcm_start            ; +$3c ($0b303c)
jt_vbl_pcm_poll: bra.w  fn_vbl_pcm_poll         ; +$40 ($0b3040)
jt_span_fill:   bra.w   fn_span_fill            ; +$44 ($0b3044)
jt_span2_edge:  bra.w   fn_span2_edge           ; +$48 ($0b3048)
jt_edge_div_b:  bra.w   fn_edge_div_b           ; +$4c ($0b304c)
jt_edge_div_a:  bra.w   fn_edge_div_a           ; +$50 ($0b3050)
jt_mat_22cb0:   bra.w   fn_mat_22cb0            ; +$54 ($0b3054)
jt_mat_23874:   bra.w   fn_mat_23874            ; +$58 ($0b3058)
jt_mat_23d66:   bra.w   fn_mat_23d66            ; +$5c ($0b305c)
jt_pt_proj:     bra.w   fn_pt_proj              ; +$60 ($0b3060)
jt_proj_3d:     bra.w   fn_proj_3d              ; +$64 ($0b3064)
jt_sky_clear:   bra.w   fn_sky_clear            ; +$68 ($0b3068)
jt_edge_scan:   bra.w   fn_edge_scan            ; +$6c ($0b306c)
jt_mat_21e9c:   bra.w   fn_mat_21e9c            ; +$70 ($0b3070)
jt_terrain_accum: bra.w fn_terrain_accum        ; +$74 ($0b3074)
jt_title_music_start: bra.w fn_title_music_start ; +$78 ($0b3078)
jt_menu_to_flight: bra.w fn_menu_to_flight      ; +$7c ($0b307c)
jt_flight_enter: bra.w  fn_flight_enter         ; +$80 ($0b3080)
jt_flight_exit: bra.w   fn_flight_exit          ; +$84 ($0b3084)

; ===========================================================================
; Extended Header / Public Audio State ($0b3088..$0b309f)
; ===========================================================================
lut_src_off:    dc.l    0                       ; +$88 offset of 4 KB LUTs inside F19STE (0=already placed)
hw_mus_ok:      dc.w    0                       ; +$8c 1 if F19MUS OctaMED audio enabled
audio_mode:     dc.w    0                       ; +$8e 0=idle, 1=title/menu stereo, 2=flight 2-ch mono
dma_wr_slot:    dc.w    0                       ; +$90 ring buffer writer slot (0..3)
mus_loops:      dc.w    0                       ; +$92 OctaMED loop count
mus_ticks:      dc.w    0                       ; +$94 OctaMED mixed 50 Hz ticks
flt_sfx_active: dc.w    0                       ; +$96 1 if flight Channel B SFX playing
flt_sfx_loop:   dc.w    0                       ; +$98 1 if current flight SFX loops
flt_eng_slot:   dc.w    0                       ; +$9a active jet engine slot (9=cruise, 10=burner)
flt_eng_vol:    dc.w    0                       ; +$9c active jet engine vol (0..15)
audio_pad:      dc.w    0                       ; +$9e reserved

; Milestone 2 public state ($0b30a0..$0b30bf)
hw_ste_pal_ok:  dc.w    0                       ; +$a0 1 on STE / Mega STE / Falcon 030
cfg_f117_model: dc.w    0                       ; +$a2 1=F-117A Nighthawk, 0=stock F-19
cfg_ste_pal:    dc.w    0                       ; +$a4 1=12-bit STE flight palettes
cfg_cockpit_split: dc.w 0                       ; +$a6 1=y=108 Timer-B 32-col cockpit split
tb_split_active: dc.w   0                       ; +$a8 1 while Timer B armed
cfg_sky_grad:   dc.w    0                       ; +$aa 1=tilted horizon-parallel sky gradient
orig_mod_6c:    dc.l    0                       ; +$ac saved stock $4376
orig_mod_6d:    dc.l    0                       ; +$b0 saved stock $437a
orig_mod_7b:    dc.l    0                       ; +$b4 saved stock $43b2
pal_cache_key:  dc.l    $ffffffff               ; +$b8 (land1<<16)|(sky<<1)|night

; Milestone 3 public state ($0b30bc..$0b30cf)
ui_src_off:     dc.l    0                       ; +$bc offset of f19_ui.bin in F19STE (0=placed)
ui_src_len:     dc.l    0                       ; +$c0 byte length of f19_ui.bin
cfg_jet_eng:    dc.w    1                       ; +$c4 1=flight jet engine ON, 0=OFF
cfg_mfd_speed:  dc.w    0                       ; +$c6 0=1X (stock), 1=2X, 2=4X
recip_z_built:  dc.w    0                       ; +$c8 1 if RECIP_Z_TBL ($0b6000) built
ui_menu_active: dc.w    0                       ; +$ca 1 while Pause Config Menu open
ui_cursor:      dc.w    0                       ; +$cc selected menu row (0..7)
mfd_last_mode:  dc.w    $ffff                   ; +$ce last $30bc.w MFD mode (forces instant switch)

; Service API for f19_ui.bin at $0d0000 ($0b30d0..$0b30e7) — 4 bytes per slot
api_apply_model:  bra.w apply_aircraft_model    ; +$d0 ($0b30d0)
api_build_recip:  bra.w build_recip_z_tbl       ; +$d4 ($0b30d4)
api_flush_cache:  bra.w flush_caches            ; +$d8 ($0b30d8)
api_trigger_click: bra.w trigger_ui_click       ; +$dc ($0b30dc)
api_restore_pal:  bra.w restore_stock_pal       ; +$e0 ($0b30e0)
api_silence_ym:   bra.w silence_ym_safe         ; +$e4 ($0b30e4)

; Milestone 5 public state ($0b30e8..$0b30ef)
hw_phystop:     dc.l    0                       ; +$e8 $42e.l written by boot stub
hw_cam_ok:      dc.w    0                       ; +$ec 1 if F19CAM loaded at $0e8000 (>=1.5MB)
ac_src_off:     dc.w    0                       ; +$ee offset of 1080 B AC table in F19STE (0=placed)

; Internal audio & palette buffers (cleared/populated by f19_ste_init)
mus_cursor:     dc.l    0
mus_loop_ptr:   dc.l    0
mus_samp_tbl:   dc.l    0
flt_eng_start:  dc.l    0
flt_eng_cur:    dc.l    0
flt_eng_end:    dc.l    0
flt_sfx_start:  dc.l    0
flt_sfx_cur:    dc.l    0
flt_sfx_end:    dc.l    0
ste_top_pal_buf: dcb.w  16,0
ste_bot_pal_buf: dcb.w  16,0                    ; contiguous 64 B block with top+bot

; ===========================================================================
; Stage-2 init (called from RUNME right before jmp $1000.w, supervisor mode)
; ===========================================================================
f19_ste_init:
        movem.l d0-d7/a0-a2,-(a7)

        ; Unconditionally clear runtime state (never trust junk DRAM)
        clr.w   dma_active
        clr.w   dma_count
        clr.w   terr_c0_zero
        clr.w   hw_dma_ok
        clr.w   hw_blt_ok
        clr.w   hw_mus_ok
        clr.w   audio_mode
        clr.w   dma_wr_slot
        clr.w   mus_loops
        clr.w   mus_ticks
        clr.w   flt_sfx_active
        clr.w   flt_sfx_loop
        clr.w   flt_eng_slot
        clr.w   flt_eng_vol
        clr.w   hw_ste_pal_ok
        clr.w   cfg_f117_model
        clr.w   cfg_ste_pal
        clr.w   cfg_cockpit_split
        clr.w   tb_split_active
        clr.w   cfg_sky_grad
        clr.l   orig_mod_6c
        clr.l   orig_mod_6d
        clr.l   orig_mod_7b
        move.l  #-1,pal_cache_key
        move.w  #1,cfg_jet_eng
        clr.w   cfg_mfd_speed
        clr.w   recip_z_built
        clr.w   ui_menu_active
        clr.w   ui_cursor
        move.w  #$ffff,mfd_last_mode
        clr.w   hw_cam_ok
        clr.l   mus_cursor
        clr.l   mus_loop_ptr
        clr.l   mus_samp_tbl
        clr.l   flt_eng_start
        clr.l   flt_eng_cur
        clr.l   flt_eng_end
        clr.l   flt_sfx_start
        clr.l   flt_sfx_cur
        clr.l   flt_sfx_end

        ; Copy appended 4 KB edge/span LUTs from $0a4000+lut_src_off -> $0b0000
        move.l  lut_src_off(pc),d0
        beq.s   .no_lut_cp
        lea     $0a4000.l,a0
        adda.l  d0,a0
        lea     EDGE_RECIP_TBL.l,a1
        move.w  #1023,d1                ; 1024 longs = 4,096 B
.lut_cp:
        move.l  (a0)+,(a1)+
        dbra    d1,.lut_cp
.no_lut_cp:

        ; Copy appended f19_ui.bin from $0a4000+ui_src_off -> $0c0500 (before build_recip_z_tbl)
        move.l  ui_src_off(pc),d0
        beq.s   .no_ui_cp
        move.l  ui_src_len(pc),d1
        beq.s   .no_ui_cp
        addq.l  #3,d1
        lsr.l   #2,d1
        subq.w  #1,d1
        lea     $0a4000.l,a0
        adda.l  d0,a0
        lea     F19UI_BASE.l,a1
.ui_cp:
        move.l  (a0)+,(a1)+
        dbra    d1,.ui_cp
.no_ui_cp:

        ; Copy 1,080 B AC table + 256 B stubs (334 longs = 1,336 B) -> $0b48c0
        moveq   #0,d0
        move.w  ac_src_off(pc),d0
        beq.s   .no_ac_cp
        lea     $0a4000.l,a0
        adda.l  d0,a0
        lea     $0b48c0.l,a1
        move.w  #333,d1
.ac_cp: move.l  (a0)+,(a1)+
        dbra    d1,.ac_cp
.no_ac_cp:

        ; Detect resident extended campaign pack F19CAM at $0d9000 (all RAM sizes >= 1 MB!)
        cmpi.l  #'F19C',F19CAM_BASE.l
        bne.s   .no_cam
        move.w  #1,hw_cam_ok
        jsr     $0d9074.l               ; copy staged F19CAR ($0a7000 -> $0a2000)
.no_cam:

        ; Zero DMA_RING ($0c3000, 2000 B) and VCH_TABLE ($0c3800, 192 B)
        lea     DMA_RING_BASE.l,a0
        move.w  #499,d1
.zr_ring:
        clr.l   (a0)+
        dbra    d1,.zr_ring
        lea     VCH_TABLE_BASE.l,a0
        move.w  #47,d1
.zr_vch:
        clr.l   (a0)+
        dbra    d1,.zr_vch

        ; Build VOL_TBL ($0be000, 16 x 256 B signed volume table, [-63..+63])
        bsr.w   build_vol_tbl

        ; Enable STE/Falcon DMA audio (_MCH>>16 == 1 or 3) if requested & F19SFX present
        move.w  opt_flags(pc),d0
        btst    #OPT_DMA,d0
        beq.s   .no_dma
        move.l  hw_mch(pc),d1
        swap    d1
        cmpi.w  #1,d1                   ; STE ($00010000) or Mega STE ($00010010)
        beq.s   .mch_dma_ok
        cmpi.w  #3,d1                   ; Falcon 030 ($00030000)
        bne.s   .no_dma
.mch_dma_ok:
        cmpi.l  #'F19S',F19SFX_BASE.l
        bne.s   .no_dma
        move.w  #1,hw_dma_ok
        cmpi.l  #'F19M',F19MUS_BASE.l
        bne.s   .no_dma
        move.w  #1,hw_mus_ok
.no_dma:

        ; Enable 12-bit STE palette + y=108 cockpit split on STE/MegaSTE/Falcon
        move.l  hw_mch(pc),d1
        swap    d1
        cmpi.w  #1,d1
        beq.s   .mch_pal_ok
        cmpi.w  #3,d1
        bne.s   .no_pal_hw
.mch_pal_ok:
        move.w  #1,hw_ste_pal_ok
        btst    #OPT_STE_PAL,d0
        beq.s   .no_pal_hw
        move.w  #1,cfg_ste_pal
        move.w  #1,cfg_cockpit_split
        move.w  #1,cfg_sky_grad
.no_pal_hw:

        ; Enable F-117A Nighthawk 3D player model if requested & F19MOD present
        btst    #OPT_F117_MODEL,d0
        beq.s   .no_f117m
        cmpi.l  #'F19G',F19MOD_BASE.l
        bne.s   .no_f117m
        move.w  #1,cfg_f117_model
.no_f117m:

        ; Enable STE Blitter clear ONLY on plain 8 MHz STE (_MCH == $00010000)
        ; (NOT Mega STE, where Blitter bus grants clear the 16 KB external cache)
        btst    #OPT_BLT,d0
        beq.s   .no_blt
        cmpi.l  #$00010000,hw_mch
        bne.s   .no_blt
        move.w  #1,hw_blt_ok
.no_blt:

        ; Fix 60 Hz NTSC 1-second timer ($00ce5e: cmpi.w #$32,$cd2a.l -> #$3c)
        btst    #OPT_CLOCK60,d0
        beq.s   .no_clk60
        tst.w   hw_hz60
        beq.s   .no_clk60
        cmpi.w  #$0032,F1A_CMP50_IMM.l
        bne.s   .no_clk60
        move.w  #$003c,F1A_CMP50_IMM.l
.no_clk60:

        ; Build recip_z_hi_tbl ($0b6000, 16384 words) if OPT_PROJ_LUT enabled
        btst    #OPT_PROJ_LUT,d0
        beq.s   .no_lut
        bsr.w   build_recip_z_tbl
        move.w  #1,recip_z_built
.no_lut:

        ; STE/Mega STE LMC1992 Microwire mixer init (DMA + YM2149, BERR-guarded)
        move.l  hw_mch(pc),d1
        swap    d1
        cmpi.w  #1,d1
        bne.s   .no_mw
        bsr.w   init_ste_microwire
.no_mw:

        ; Falcon 030 DMA sound crossbar init (bus-error guarded)
        cmpi.l  #$00030000,hw_vdo
        bne.s   .no_fal_xb
        bsr.w   init_falcon_crossbar
.no_fal_xb:

        ; Cookie-free 68020/030/040 I+D cache flush after patching $00ce60
        bsr.w   flush_caches

        movem.l (a7)+,d0-d7/a0-a2
        jmp     $1000.w

; Build 16 x 256 B signed volume table at VOL_TBL_BASE ($0be000):
;   entry[v][b] = clamp(-63, +63, trunc(sign_ext(b) * v / 30))
build_vol_tbl:
        lea     VOL_TBL_BASE.l,a0
        moveq   #0,d3                   ; v = 0..15
.vt_v:  moveq   #0,d2                   ; b = 0..255
.vt_b:  move.b  d2,d0
        ext.w   d0                      ; signed -128..127
        muls.w  d3,d0                   ; -1920..+1905
        divs.w  #30,d0                  ; -64..+63
        cmpi.w  #63,d0
        ble.s   .vt_hi
        moveq   #63,d0
        bra.s   .vt_st
.vt_hi: cmpi.w  #-63,d0
        bge.s   .vt_st
        moveq   #-63,d0
.vt_st: move.b  d0,(a0)+
        addq.w  #1,d2
        cmpi.w  #256,d2
        blt.s   .vt_b
        addq.w  #1,d3
        cmpi.w  #16,d3
        blt.s   .vt_v
        rts

; STE/Mega STE LMC1992 Microwire init (DMA + YM2149, 0dB master/L/R, +2dB bass)
init_ste_microwire:
        move.l  $8.w,a1
        movea.l a7,a2
        lea     .mw_berr(pc),a0
        move.l  a0,$8.w
        lea     .mw_cmds(pc),a0
        moveq   #5,d2
.mw_lp: move.w  #$07ff,HW_MW_MASK.w
        move.w  (a0)+,HW_MW_DATA.w
        moveq   #127,d1
.mw_wt: cmpi.w  #$07ff,HW_MW_MASK.w
        beq.s   .mw_nx
        dbra    d1,.mw_wt
.mw_nx: dbra    d2,.mw_lp
.mw_berr:
        movea.l a2,a7
        move.l  a1,$8.w
        rts
.mw_cmds:
        dc.w    $04e8                   ; Master volume 0 dB (40)
        dc.w    $0554                   ; Left volume 0 dB (20)
        dc.w    $0514                   ; Right volume 0 dB (20)
        dc.w    $0486                   ; Treble 0 dB (6)
        dc.w    $0447                   ; Bass +2 dB (7)
        dc.w    $0401                   ; Mixer: DMA + YM2149

build_recip_z_tbl:
        lea     RECIP_Z_TBL.l,a0
        clr.w   d1                      ; index 0..16383
        move.w  #256,d2
.clr_lo:
        clr.l   (a0)+                   ; 0..513? 257 longs = 514 bytes -> do 128 longs = 256 words
        dbra    d2,.clr_lo
        ; Rewrite exact range 257..512 and 513..16383 using 32-bit divu
        lea     RECIP_Z_TBL+(257*2).l,a0
        move.w  #257,d1
.lp_mid:
        move.l  #$00800000,d0           ; 2^23
        move.w  d1,d2
        lsr.w   #1,d2
        ext.l   d2
        add.l   d2,d0                   ; + d4/2 rounding
        divu.w  d1,d0
        move.w  d0,(a0)+
        addq.w  #1,d1
        cmpi.w  #512,d1
        ble.s   .lp_mid
.lp_hi:
        move.l  #$01000000,d0           ; 2^24
        move.w  d1,d2
        lsr.w   #1,d2
        ext.l   d2
        add.l   d2,d0
        divu.w  d1,d0
        move.w  d0,(a0)+
        addq.w  #1,d1
        cmpi.w  #16383,d1
        ble.s   .lp_hi
        rts

init_falcon_crossbar:
        move.l  $8.w,a1                 ; save bus error vector
        movea.l a7,a2
        lea     .xb_berr(pc),a0
        move.l  a0,$8.w
        tst.w   HW_XB_CTRL.w
        move.w  #$0001,HW_XB_CTRL.w     ; DMA Play -> DAC, no handshake
        clr.w   $ffff8932.w
        clr.w   $ffff8934.w
        clr.b   $ffff8936.w
        move.b  #$03,$ffff8937.w
        clr.w   $ffff893a.w
        clr.b   $ffff8920.w
.xb_berr:
        movea.l a2,a7
        move.l  a1,$8.w
        rts

; Cookie-free 68020/030/040 cache flush (temporary $10 illegal / $2c line-F guards)
flush_caches:
        move.w  sr,-(a7)
        move.w  #$2700,sr
        move.l  $10.w,a0
        move.l  $2c.w,a1
        movea.l a7,a2
        lea     .fc_skip(pc),a3
        move.l  a3,$10.w
        move.l  a3,$2c.w
        ; 68020/030: movec cacr,d0 ($4e7a0002), ori.w #$0808,d0, movec d0,cacr ($4e7b0002)
        dc.w    $4e7a,$0002
        ori.w   #$0808,d0
        dc.w    $4e7b,$0002
.fc_skip:
        movea.l a2,a7
        move.l  a0,$10.w
        move.l  a1,$2c.w
        move.w  (a7)+,sr
        rts

; ===========================================================================
; 1. Falcon-safe YM2149 helpers (eliminates all 7 YM_MIRROR movep.l writes)
;    Always preserves PSG reg 7 bits 6+7 (port A/B output) for floppy safety!
; ===========================================================================
fn_ym_init:
        lea     HW_YM.w,a0
        move.w  #$0000,d0
        movep.w d0,0(a0)
        move.w  #$0100,d0
        movep.w d0,0(a0)
        move.w  #$0200,d0
        movep.w d0,0(a0)
        move.w  #$0300,d0
        movep.w d0,0(a0)
        move.w  #$0400,d0
        movep.w d0,0(a0)
        move.w  #$0500,d0
        movep.w d0,0(a0)
        move.w  #$07ff,d1               ; bits 6+7 set, all tone/noise off
        movep.w d1,0(a0)
        move.w  #$0800,d1
        movep.w d1,0(a0)
        move.w  #$0900,d1
        movep.w d1,0(a0)
        move.w  #$0a00,d1
        movep.w d1,0(a0)
        rts

; Called via jsr from $00712e (replaces movep.l d1,0(a0); movep.w d0,0(a0))
fn_ym_timerc:
        swap    d1
        movep.w d1,0(a0)                ; reg 8 + vol A
        swap    d1
        movep.w d1,0(a0)                ; reg 9 + vol B
        movep.w d0,0(a0)                ; reg 10 + vol C
        rts

; Replaces $00cd98..$00cdb3 (jmp from $00cd98; returns to $00cdd6)
fn_ym_noise_on:
        move.w  #$07c7,d0               ; noise on A/B/C, port A/B OUTPUT (bits 6+7=1!)
        movep.w d0,0(a0)
        move.w  #$0807,d0
        movep.w d0,0(a0)
        move.w  #$0907,d0
        movep.w d0,0(a0)
        move.w  #$0a07,d0
        movep.w d0,0(a0)
        jmp     F1A_VBL_NOISE_RET.l

; Replaces $00cdb8..$00cdc9 (jmp from $00cdb8; returns to $00cdca)
fn_ym_noise_off:
        move.w  #$0800,d0
        movep.w d0,0(a0)
        move.w  #$0900,d0
        movep.w d0,0(a0)
        move.w  #$0a00,d0
        movep.w d0,0(a0)
        jmp     F1A_VBL_PCM_SKIP.l

; ===========================================================================
; 2. Discreet title-screen credit ("enhanced by dad_prg v1.0")
;    Hooks jsr $e2fa.l at $0141b6 on the Select Control Method screen.
; ===========================================================================
fn_credit:
        jsr     F1A_TEXT_DRAW.l         ; draw original "All Rights Reserved."
        move.w  opt_flags(pc),d0
        btst    #OPT_CREDIT,d0
        beq.s   .skip
        movem.l d0-d2/a2,-(a7)
        lea     credit_str(pc),a2
        moveq   #0,d0
        move.w  #$0140,d1
        moveq   #$44,d2                 ; Y=68: below box (0..60), above heading (100)
        jsr     F1A_TEXT_DRAW.l
        movem.l (a7)+,d0-d2/a2
.skip:  rts

credit_str:
        dc.b    'enhanced by dad_prg v1.0',0
        even

; ===========================================================================
; 3. Amiga F-117A Audio Engine (STE / Mega STE / Falcon 030 DMA Sound)
;    Mode 1 (Title/Menus): 4-ch stereo 12,517 Hz Virtual Paula OctaMED MMD1
;    Mode 2 (3D Flight):   2-ch mono 12,517 Hz (doubled 6,258 Hz) Jet Engine + 9-slot SFX
;    ST/TT fallback:       original F-19 F1B music & Timer C YM PCM
; ===========================================================================

; Helper: silence YM2149 A/B/C while keeping PSG reg 7 bits 6+7 = 1 ($ff)
silence_ym_safe:
        move.l  a0,-(a7)
        move.w  d0,-(a7)
        lea     HW_YM.w,a0
        move.w  #$07ff,d0
        movep.w d0,0(a0)
        move.w  #$0800,d0
        movep.w d0,0(a0)
        move.w  #$0900,d0
        movep.w d0,0(a0)
        move.w  #$0a00,d0
        movep.w d0,0(a0)
        move.w  (a7)+,d0
        movea.l (a7)+,a0
        rts

; Helper: program DMA start/end/mode/ctrl (a0=start, d1=bytes, d2.b=mode, d3.b=ctrl)
dma_start_hw:
        clr.b   HW_DMA_CTRL.w
        move.l  a0,d0
        move.b  d0,HW_DMA_SLO.w
        lsr.l   #8,d0
        move.b  d0,HW_DMA_SMID.w
        lsr.l   #8,d0
        move.b  d0,HW_DMA_SHI.w
        move.l  a0,d0
        add.l   d1,d0
        move.b  d0,HW_DMA_ELO.w
        lsr.l   #8,d0
        move.b  d0,HW_DMA_EMID.w
        lsr.l   #8,d0
        move.b  d0,HW_DMA_EHI.w
        move.b  d2,HW_DMA_MODE.w
        move.b  d3,HW_DMA_CTRL.w
        rts

; Helper: read live DMA play offset relative to DMA_RING_BASE
dma_read_slot:
        moveq   #0,d0
        move.b  HW_DMA_CHI.w,d0
        swap    d0
        move.b  HW_DMA_CMID.w,d0
        lsl.w   #8,d0
        move.b  HW_DMA_CLO.w,d0
        sub.l   #DMA_RING_BASE,d0
        rts

; Start Title/Menu OctaMED music (d0.w = 1 to set F1A_SND_BUSY for title wait)
start_octamed_music:
        movem.l d0-d7/a0-a5,-(a7)
        move.w  d0,-(a7)                ; save set_busy flag
        clr.b   HW_DMA_CTRL.w
        bclr.b  #5,HW_MFP_IERB.w        ; disable Timer C PCM
        bsr.w   silence_ym_safe

        ; Zero DMA_RING (2000 B) and VCH_TABLE (192 B)
        lea     DMA_RING_BASE.l,a0
        move.w  #499,d7
.sm_zr: clr.l   (a0)+
        dbra    d7,.sm_zr
        lea     VCH_TABLE_BASE.l,a0
        move.w  #47,d7
.sm_zv: clr.l   (a0)+
        dbra    d7,.sm_zv

        ; Load F19MUS header ('F19M' @ +0, stream_start @ +8, stream_loop @ +12, samp_tbl @ +16)
        lea     F19MUS_BASE.l,a0
        move.l  8(a0),mus_cursor
        move.l  12(a0),mus_loop_ptr
        move.l  16(a0),mus_samp_tbl
        clr.w   mus_loops
        clr.w   mus_ticks
        clr.w   dma_wr_slot

        ; Pre-fill slots 0 & 1 (40 ms lead-in) before enabling DMA loop
        moveq   #0,d0
        bsr.w   mus_fill_slot
        moveq   #1,d0
        bsr.w   mus_fill_slot
        move.w  #2,dma_wr_slot

        move.w  #1,audio_mode
        move.w  (a7)+,d0
        beq.s   .sm_go
        move.w  #1,F1A_SND_BUSY.w
.sm_go: lea     DMA_RING_BASE.l,a0
        move.l  #MUS_RING_BYTES,d1
        moveq   #$01,d2                 ; 12,517 Hz stereo signed 8-bit
        moveq   #$03,d3                 ; loop continuous
        bsr.w   dma_start_hw
        movem.l (a7)+,d0-d7/a0-a5
        rts

; Start 2-ch mono 12,517 Hz Flight Engine + SFX mixer
start_flight_audio:
        movem.l d0-d3/a0,-(a7)
        clr.b   HW_DMA_CTRL.w
        bclr.b  #5,HW_MFP_IERB.w
        bsr.w   silence_ym_safe

        ; Zero 1,008 B mono flight ring (covers both 504 B STE and 1,008 B Falcon)
        lea     DMA_RING_BASE.l,a0
        move.w  #251,d0
.sf_zr: clr.l   (a0)+
        dbra    d0,.sf_zr

        clr.w   flt_sfx_active
        clr.w   flt_sfx_loop
        clr.w   dma_active
        clr.w   dma_wr_slot
        ; Select Slot 9 (cruise jet engine)
        lea     F19SFX_BASE+8+(9*12).l,a0
        move.l  (a0)+,d0
        move.l  (a0)+,d1
        move.l  d0,flt_eng_start
        move.l  d0,flt_eng_cur
        move.l  d1,flt_eng_end
        move.w  #9,flt_eng_slot
        move.w  #4,flt_eng_vol

        move.w  #2,audio_mode
        lea     DMA_RING_BASE.l,a0
        cmpi.l  #$00030000,hw_vdo
        beq.s   .sf_fal
        move.l  #FLT_RING_STE,d1
        move.b  #$80,d2                 ; STE/MegaSTE native 6,258 Hz mono
        bra.s   .sf_go
.sf_fal:
        move.l  #FLT_RING_FAL,d1
        move.b  #$81,d2                 ; Falcon 030 12,517 Hz mono (doubled)
.sf_go:
        moveq   #$03,d3                 ; continuous loop
        bsr.w   dma_start_hw
        movem.l (a7)+,d0-d3/a0
        rts

; Stop any DMA audio cleanly
stop_dma_audio:
        clr.b   HW_DMA_CTRL.w
        clr.w   audio_mode
        clr.w   flt_sfx_active
        clr.w   flt_sfx_loop
        clr.w   dma_active
        rts

; Hook F1A $014276 (14 B): start Title/Menu OctaMED music (or stock F1B on ST/TT)
fn_title_music_start:
        tst.w   hw_mus_ok
        beq.s   .tm_orig
        moveq   #1,d0                   ; set F1A_SND_BUSY=1 so title screen plays 1 pass
        bsr.w   start_octamed_music
        rts
.tm_orig:
        moveq   #3,d0
        jsr     $70a6.w
        move.l  #$0001a874,$710c.w
        jmp     (F1A_TMUS_ORIG+14).l

; Hook F1A $00def8 (6 B: asl.w #4,d0; lea $e00e(pc),a4):
; stop menu OctaMED music only when loading F23 flight overlay (d0 == 1)
fn_menu_to_flight:
        cmpi.w  #1,d0
        bne.s   .mf_go
        bsr.w   stop_cockpit_split
        tst.w   hw_dma_ok
        beq.s   .mf_go
        bsr.w   stop_dma_audio
        clr.w   F1A_SND_BUSY.w
.mf_go: asl.w   #4,d0
        lea     $00e00e.l,a4
        jmp     $00defe.l

; Hook F23 $01efc8 (12 B): flight enter -> apply F-117A model + start 2-ch Jet Engine + SFX
fn_flight_enter:
        clr.w   F1A_SND_BUSY.w
        move.w  #$00ff,$d098.l
        move.l  #-1,pal_cache_key
        bsr.w   apply_aircraft_model
        tst.w   hw_dma_ok
        beq.s   .fe_done
        bsr.w   start_flight_audio
.fe_done:
        jmp     (F23_FENTER_ORIG+12).l

; Hook F23 $0203f4 (10 B): flight exit -> stop Timer-B split & flight DMA, resume menu OctaMED
fn_flight_exit:
        clr.w   F23_THROTTLE.w
        clr.w   $00cd50.l
        bsr.w   stop_cockpit_split
        tst.w   hw_dma_ok
        beq.s   .fx_done
        bsr.w   stop_dma_audio
        clr.w   F1A_SND_BUSY.w
        tst.w   hw_mus_ok
        beq.s   .fx_done
        moveq   #0,d0                   ; loop menu music without blocking UI
        bsr.w   start_octamed_music
.fx_done:
        jmp     (F23_FEXIT_ORIG+10).l

; Hook F23 $03e2f4 (12 B): start flight SFX (ALL 9 slots 0..8!)
fn_pcm_start:
        tst.w   hw_dma_ok
        bne.s   .use_dma
        ; ST / TT fallback: execute displaced original bytes + resume
        lea     $057d52.l,a0
        move.l  0(a0,d0.w),$710c.w
        jmp     (F1A_PCM_ORIG+12).l

.use_dma:
        ; Auto-start flight mixer if invoked before fn_flight_enter (e.g. live snapshot)
        cmpi.w  #2,audio_mode
        beq.s   .ps_ok
        bsr.w   start_flight_audio
.ps_ok:
        bclr.b  #5,HW_MFP_IERB.w        ; ensure Timer C PCM stays disabled
        move.w  d0,d1
        lsr.w   #2,d1                   ; sample_id 0..8
        cmpi.w  #9,d1
        bcc.s   .done
        mulu.w  #12,d1
        lea     F19SFX_BASE+8.l,a0
        adda.w  d1,a0
        move.w  sr,-(a7)
        ori.w   #$0700,sr               ; atomic update vs VBL mixer
        move.l  (a0)+,d1                ; start addr
        move.l  (a0)+,d2                ; end addr
        move.w  (a0)+,d3                ; loop flag
        move.l  d1,flt_sfx_start
        move.l  d1,flt_sfx_cur
        move.l  d2,flt_sfx_end
        move.w  d3,flt_sfx_loop
        move.w  #1,flt_sfx_active
        move.w  #1,dma_active
        addq.w  #1,dma_count
        move.w  (a7)+,sr
.done:  movea.l (a7)+,a0
        rts

; Replaces $00cd56 (tst.w $716c.w; bne.b $cdca) in VBL ISR
fn_vbl_pcm_poll:
        bsr.w   vbl_ste_pal_split       ; 12-bit STE palettes + y=108 Timer-B split BEFORE audio!
        tst.w   hw_dma_ok
        beq.w   .orig
        move.w  audio_mode(pc),d0
        cmpi.w  #1,d0
        beq.s   .mode_mus
        cmpi.w  #2,d0
        beq.s   .mode_flt
        ; Live snapshot auto-enter: if inside 3D flight ('HEAD'), swap model + start flight mixer
        cmpi.l  #'HEAD',F23_HEAD_SIG.l
        bne.s   .no_auto
        bsr.w   apply_aircraft_model
        bsr.w   start_flight_audio
        bra.s   .mode_flt
.no_auto:
        jmp     F1A_VBL_PCM_TEST.l

.mode_mus:
        bsr.s   mus_vbl_pump
        jmp     F1A_VBL_PCM_SKIP.l

.mode_flt:
        bsr.w   flt_vbl_pump
        jmp     F1A_VBL_PCM_SKIP.l

.orig:
        tst.w   F1A_SND_BUSY.w
        bne.s   .still_busy
        jmp     F1A_VBL_PCM_TEST.l
.still_busy:
        jmp     F1A_VBL_PCM_SKIP.l

; ---- Mode 1: OctaMED 4-channel stereo 12,517 Hz VBL ring pump -------------
mus_vbl_pump:
        bsr.w   dma_read_slot
        cmpi.l  #MUS_RING_BYTES,d0
        bcs.s   .mp_ok
        moveq   #0,d0
.mp_ok: divu.w  #MUS_SLOT_BYTES,d0      ; play_slot 0..3
        andi.w  #3,d0
        move.w  dma_wr_slot(pc),d1
        sub.w   d0,d1
        andi.w  #3,d1                   ; ahead = (wr - play) & 3
        cmpi.w  #2,d1
        bcc.s   .mp_ret                 ; already >=2 slots ahead
        moveq   #1,d6
        sub.w   d1,d6                   ; 0->2 slots, 1->1 slot
.mp_lp: move.w  dma_wr_slot(pc),d0
        move.w  d6,-(a7)
        bsr.s   mus_fill_slot
        move.w  (a7)+,d6
        move.w  dma_wr_slot(pc),d0
        addq.w  #1,d0
        andi.w  #3,d0
        move.w  d0,dma_wr_slot
        dbra    d6,.mp_lp
.mp_ret:
        rts

; Fill one 500-byte (250 stereo sample) OctaMED ring slot (d0 = slot 0..3)
mus_fill_slot:
        move.w  d0,-(a7)
        ; 1. Advance event stream until ($00,$00) end-of-tick
        movea.l mus_cursor(pc),a0
        movea.l mus_samp_tbl(pc),a2
        lea     VCH_TABLE_BASE.l,a4
.me_lp: move.b  (a0)+,d0
        move.b  (a0)+,d1
        tst.b   d0
        beq.w   .me_end
        cmpi.b  #$fe,d0
        bne.s   .me_notloop
        movea.l mus_loop_ptr(pc),a0
        addq.w  #1,mus_loops
        clr.w   F1A_SND_BUSY.w          ; allow title screen to advance after 1 pass
        bra.s   .me_lp
.me_notloop:
        cmpi.b  #4,d0
        bhi.s   .me_not_trig
        ; Trigger: d0=1..4 (ch+1), d1=smp_idx, +0=0, +1=vol, +2=step.l
        subq.b  #1,d0
        ext.w   d0
        mulu.w  #VCH_SIZE,d0
        lea     0(a4,d0.w),a1
        moveq   #0,d2
        move.b  d1,d2
        lsl.w   #4,d2                   ; smp_idx * 16
        lea     0(a2,d2.w),a3
        move.l  (a3)+,VCH_CUR_PTR(a1)
        move.l  (a3)+,VCH_CUR_LEN(a1)
        move.l  (a3)+,VCH_NEXT_PTR(a1)
        move.l  (a3)+,VCH_NEXT_LEN(a1)
        clr.w   VCH_POS_INT(a1)
        clr.w   VCH_POS_FRAC(a1)
        addq.l  #1,a0                   ; skip pad byte
        moveq   #0,d2
        move.b  (a0)+,d2
        move.w  d2,VCH_VOL(a1)
        move.w  (a0)+,VCH_STEP_INT(a1)
        move.w  (a0)+,VCH_STEP_FRAC(a1)
        move.b  #1,VCH_ACTIVE(a1)
        bra.s   .me_lp
.me_not_trig:
        cmpi.b  #$14,d0
        bcc.s   .me_not_per
        ; Update period step: d0=$10..$13, +0=step.l
        andi.w  #3,d0
        mulu.w  #VCH_SIZE,d0
        lea     0(a4,d0.w),a1
        move.w  (a0)+,VCH_STEP_INT(a1)
        move.w  (a0)+,VCH_STEP_FRAC(a1)
        bra.w   .me_lp
.me_not_per:
        cmpi.b  #$24,d0
        bcc.s   .me_not_vol
        ; Update volume: d0=$20..$23, d1=vol 0..15
        andi.w  #3,d0
        mulu.w  #VCH_SIZE,d0
        moveq   #0,d2
        move.b  d1,d2
        move.w  d2,VCH_VOL(a4,d0.w)
        bra.w   .me_lp
.me_not_vol:
        ; Stop channel: d0=$30..$33
        andi.w  #3,d0
        mulu.w  #VCH_SIZE,d0
        clr.b   VCH_ACTIVE(a4,d0.w)
        bra.w   .me_lp
.me_end:
        move.l  a0,mus_cursor
        addq.w  #1,mus_ticks

        ; 2. Mix 4 Virtual Paula channels -> stereo slot (L=ch0+ch3, R=ch1+ch2)
        move.w  (a7)+,d0
        mulu.w  #MUS_SLOT_BYTES,d0
        lea     DMA_RING_BASE.l,a5
        adda.w  d0,a5

        movea.l a5,a3
        lea     VCH_TABLE_BASE+(0*VCH_SIZE).l,a1
        bsr.s   mix_vp_rep
        movea.l a5,a3
        lea     VCH_TABLE_BASE+(3*VCH_SIZE).l,a1
        bsr.w   mix_vp_add

        lea     1(a5),a3
        lea     VCH_TABLE_BASE+(1*VCH_SIZE).l,a1
        bsr.s   mix_vp_rep
        lea     1(a5),a3
        lea     VCH_TABLE_BASE+(2*VCH_SIZE).l,a1
        bsr.w   mix_vp_add
        rts

; Replace 250 strided (+2) bytes from VCH (a1) -> (a3)
mix_vp_rep:
        tst.b   VCH_ACTIVE(a1)
        beq.w   .mvr_z
        move.w  VCH_VOL(a1),d0
        beq.w   .mvr_z
        lsl.w   #8,d0
        lea     VOL_TBL_BASE.l,a2
        adda.w  d0,a2
        movea.l VCH_CUR_PTR(a1),a0
        move.w  VCH_POS_FRAC(a1),d0
        move.w  VCH_STEP_FRAC(a1),d1
        moveq   #0,d2
        move.w  VCH_POS_INT(a1),d2
        move.w  VCH_STEP_INT(a1),d3
        move.l  VCH_CUR_LEN(a1),d5
        moveq   #0,d4
        ; Fast non-wrapping check (eliminates per-sample cmp.l+blo!)
        move.w  d3,d6
        addq.w  #1,d6
        mulu.w  #MUS_SLOT_SAMPS,d6
        add.l   d2,d6
        cmp.l   d5,d6
        bhs.s   .mvr_slow
        moveq   #124,d7                 ; 125 * 2 = 250 samples
.mvr_flp:
        move.b  0(a0,d2.w),d4
        move.b  0(a2,d4.w),(a3)
        addq.l  #2,a3
        add.w   d1,d0
        addx.w  d3,d2
        move.b  0(a0,d2.w),d4
        move.b  0(a2,d4.w),(a3)
        addq.l  #2,a3
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.mvr_flp
        move.w  d0,VCH_POS_FRAC(a1)
        move.w  d2,VCH_POS_INT(a1)
        rts
.mvr_slow:
        move.w  #MUS_SLOT_SAMPS-1,d7
.mvr_lp:
        cmp.l   d5,d2
        blo.s   .mvr_ok
        move.l  VCH_NEXT_LEN(a1),d6
        cmpi.l  #2,d6
        ble.s   .mvr_stop
        sub.l   d5,d2
        movea.l VCH_NEXT_PTR(a1),a0
        move.l  a0,VCH_CUR_PTR(a1)
        move.l  d6,d5
        move.l  d6,VCH_CUR_LEN(a1)
        cmp.l   d5,d2
        blo.s   .mvr_ok
        moveq   #0,d2
.mvr_ok:
        move.b  0(a0,d2.w),d4
        move.b  0(a2,d4.w),(a3)
        addq.l  #2,a3
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.mvr_lp
        move.w  d0,VCH_POS_FRAC(a1)
        move.w  d2,VCH_POS_INT(a1)
        rts
.mvr_stop:
        clr.b   VCH_ACTIVE(a1)
.mvr_rem:
        clr.b   (a3)
        addq.l  #2,a3
        dbra    d7,.mvr_rem
        rts
.mvr_z: moveq   #49,d7                  ; 50 * 5 = 250 samples
.mvr_zl:
        clr.b   (a3)
        clr.b   2(a3)
        clr.b   4(a3)
        clr.b   6(a3)
        clr.b   8(a3)
        lea     10(a3),a3
        dbra    d7,.mvr_zl
        rts

; Add 250 strided (+2) bytes from VCH (a1) -> (a3)
mix_vp_add:
        tst.b   VCH_ACTIVE(a1)
        beq.w   .mva_ret
        move.w  VCH_VOL(a1),d0
        beq.w   .mva_ret
        lsl.w   #8,d0
        lea     VOL_TBL_BASE.l,a2
        adda.w  d0,a2
        movea.l VCH_CUR_PTR(a1),a0
        move.w  VCH_POS_FRAC(a1),d0
        move.w  VCH_STEP_FRAC(a1),d1
        moveq   #0,d2
        move.w  VCH_POS_INT(a1),d2
        move.w  VCH_STEP_INT(a1),d3
        move.l  VCH_CUR_LEN(a1),d5
        moveq   #0,d4
        move.w  d3,d6
        addq.w  #1,d6
        mulu.w  #MUS_SLOT_SAMPS,d6
        add.l   d2,d6
        cmp.l   d5,d6
        bhs.s   .mva_slow
        moveq   #124,d7
.mva_flp:
        move.b  0(a0,d2.w),d4
        move.b  0(a2,d4.w),d6
        add.b   d6,(a3)
        addq.l  #2,a3
        add.w   d1,d0
        addx.w  d3,d2
        move.b  0(a0,d2.w),d4
        move.b  0(a2,d4.w),d6
        add.b   d6,(a3)
        addq.l  #2,a3
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.mva_flp
        move.w  d0,VCH_POS_FRAC(a1)
        move.w  d2,VCH_POS_INT(a1)
        rts
.mva_slow:
        move.w  #MUS_SLOT_SAMPS-1,d7
.mva_lp:
        cmp.l   d5,d2
        blo.s   .mva_ok
        move.l  VCH_NEXT_LEN(a1),d6
        cmpi.l  #2,d6
        ble.s   .mva_stop
        sub.l   d5,d2
        movea.l VCH_NEXT_PTR(a1),a0
        move.l  a0,VCH_CUR_PTR(a1)
        move.l  d6,d5
        move.l  d6,VCH_CUR_LEN(a1)
        cmp.l   d5,d2
        blo.s   .mva_ok
        moveq   #0,d2
.mva_ok:
        move.b  0(a0,d2.w),d4
        move.b  0(a2,d4.w),d6
        add.b   d6,(a3)
        addq.l  #2,a3
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.mva_lp
        move.w  d0,VCH_POS_FRAC(a1)
        move.w  d2,VCH_POS_INT(a1)
.mva_ret:
        rts
.mva_stop:
        clr.b   VCH_ACTIVE(a1)
        rts

; ---- Mode 2: Flight 2-ch mono (6,258 Hz STE $80 / 12,517 Hz Falcon $81) -----
flt_vbl_pump:
        bsr.w   dma_read_slot
        cmpi.l  #$00030000,hw_vdo
        beq.s   .fp_fal
        cmpi.l  #FLT_RING_STE,d0
        bcs.s   .fp_ok_ste
        moveq   #0,d0
.fp_ok_ste:
        moveq   #0,d1
        cmpi.w  #252,d0
        blt.s   .fp_lo2
        moveq   #2,d1
        subi.w  #252,d0
.fp_lo2:
        cmpi.w  #126,d0
        blt.s   .fp_got
        addq.w  #1,d1
.fp_got:
        move.w  d1,d0
        bra.s   .fp_have
.fp_fal:
        cmpi.l  #FLT_RING_FAL,d0
        bcs.s   .fp_ok_fal
        moveq   #0,d0
.fp_ok_fal:
        divu.w  #FLT_SLOT_FAL,d0
.fp_have:
        andi.w  #3,d0
        move.w  dma_wr_slot(pc),d1
        sub.w   d0,d1
        andi.w  #3,d1
        cmpi.w  #2,d1
        bcc.s   .fp_ret
        moveq   #1,d6
        sub.w   d1,d6
.fp_lp: move.w  dma_wr_slot(pc),d0
        move.w  d6,-(a7)
        bsr.s   flt_fill_slot
        move.w  (a7)+,d6
        move.w  dma_wr_slot(pc),d0
        addq.w  #1,d0
        andi.w  #3,d0
        move.w  d0,dma_wr_slot
        dbra    d6,.fp_lp
.fp_ret:
        rts

; Fill one mono flight slot (126 B native $80 on STE/MegaSTE; 252 B doubled $81 on Falcon)
flt_fill_slot:
        cmpi.l  #$00030000,hw_vdo
        beq.s   .ff_addr_fal
        add.w   d0,d0
        move.w  .ste_soff(pc,d0.w),d0
        bra.s   .ff_addr_ok
.ste_soff:
        dc.w    0,126,252,378
.ff_addr_fal:
        mulu.w  #FLT_SLOT_FAL,d0
.ff_addr_ok:
        lea     DMA_RING_BASE.l,a2
        adda.w  d0,a2

        ; Determine Channel A jet engine slot & throttle volume
        moveq   #0,d3                   ; default muted
        tst.w   F1A_SND_LVL.l
        beq.s   .ff_eng_done
        tst.w   F1A_PAUSED.l
        bne.s   .ff_eng_done
        tst.w   cfg_jet_eng
        beq.s   .ff_eng_done
        move.w  F23_THROTTLE.w,d1
        moveq   #9,d2                   ; Slot 9: cockpit cruise jet
        cmpi.w  #85,d1
        bge.s   .ff_burn
        tst.w   F23_COCKPIT_FLG.w
        bne.s   .ff_slot_ok
.ff_burn:
        moveq   #10,d2                  ; Slot 10: afterburner / exterior deep jet
.ff_slot_ok:
        cmp.w   flt_eng_slot(pc),d2
        beq.s   .ff_same_slot
        move.w  d2,flt_eng_slot
        mulu.w  #12,d2
        lea     F19SFX_BASE+8.l,a0
        adda.w  d2,a0
        move.l  (a0)+,d0
        move.l  (a0)+,d2
        move.l  d0,flt_eng_start
        move.l  d0,flt_eng_cur
        move.l  d2,flt_eng_end
.ff_same_slot:
        ; Map throttle 0..100 -> VOL_TBL row 4..13 (subtle idle hum -> full roar)
        tst.w   d1
        bpl.s   .ff_tpos
        moveq   #0,d1
.ff_tpos:
        cmpi.w  #100,d1
        ble.s   .ff_tcap
        moveq   #100,d1
.ff_tcap:
        lsr.w   #4,d1                   ; 0..6
        addq.w  #4,d1                   ; 4..10
        move.w  d1,d3
        cmpi.w  #85,F23_THROTTLE.w
        blt.s   .ff_eng_done
        addq.w  #3,d3                   ; afterburner boost -> 12..13
.ff_eng_done:
        move.w  d3,flt_eng_vol

        ; Check Channel B looping SFX stop ($716e cleared when key released)
        tst.w   flt_sfx_active
        beq.s   .ff_sfx_ok
        tst.w   flt_sfx_loop
        beq.s   .ff_sfx_ok
        tst.w   F1A_SND_LOOP.w
        bne.s   .ff_sfx_ok
        clr.w   flt_sfx_active
        clr.w   dma_active
.ff_sfx_ok:
        cmpi.l  #$00030000,hw_vdo
        beq.w   .ff_fal_mix

        ; STE / Mega STE native 6,258 Hz mono ($80, 126 B/slot, 6x-unrolled bulk engine path)
        tst.w   d3
        beq.w   .ff_ste_no_eng
        lsl.w   #8,d3
        lea     VOL_TBL_BASE.l,a3
        adda.w  d3,a3
        movea.l flt_eng_cur(pc),a0
        movea.l flt_eng_end(pc),a4
        moveq   #0,d0
        tst.w   flt_sfx_active
        bne.s   .ff_ste_eng_sfx

        ; Fast path: Engine only (126 samples = 21 x 6 unrolled, no wrap branch in bulk!)
        move.l  a4,d1
        sub.l   a0,d1
        cmpi.l  #FLT_SLOT_SRC,d1
        blt.s   .ff_ste_eo_wrap
        moveq   #20,d7
.ff_ste_eo_fast:
        rept    6
        move.b  (a0)+,d0
        move.b  0(a3,d0.w),(a2)+
        endr
        dbra    d7,.ff_ste_eo_fast
        move.l  a0,flt_eng_cur
        rts
.ff_ste_eo_wrap:
        moveq   #FLT_SLOT_SRC-1,d7
.ff_ste_eo_wlp:
        cmpa.l  a4,a0
        bcs.s   .ff_ste_eo_ok
        movea.l flt_eng_start(pc),a0
.ff_ste_eo_ok:
        move.b  (a0)+,d0
        move.b  0(a3,d0.w),(a2)+
        dbra    d7,.ff_ste_eo_wlp
        move.l  a0,flt_eng_cur
        rts

.ff_ste_eng_sfx:
        ; Engine + SFX (VOL_TBL [-63..+63] + SFX [-62..+62] = [-125..+125], zero clip!)
        movea.l flt_sfx_cur(pc),a1
        movea.l flt_sfx_end(pc),a5
        move.l  a4,d1
        sub.l   a0,d1
        cmpi.l  #FLT_SLOT_SRC,d1
        blt.s   .ff_ste_es_wrap
        move.l  a5,d1
        sub.l   a1,d1
        cmpi.l  #FLT_SLOT_SRC,d1
        blt.s   .ff_ste_es_wrap
        moveq   #62,d7                  ; 63 x 2 = 126 samples, zero wrap branches!
.ff_ste_es_fast:
        rept    2
        move.b  (a0)+,d0
        move.b  0(a3,d0.w),d1
        add.b   (a1)+,d1
        move.b  d1,(a2)+
        endr
        dbra    d7,.ff_ste_es_fast
        move.l  a0,flt_eng_cur
        move.l  a1,flt_sfx_cur
        rts
.ff_ste_es_wrap:
        moveq   #FLT_SLOT_SRC-1,d7
.ff_ste_es_lp:
        cmpa.l  a4,a0
        bcs.s   .ff_ste_es_eok
        movea.l flt_eng_start(pc),a0
.ff_ste_es_eok:
        move.b  (a0)+,d0
        move.b  0(a3,d0.w),d1
        tst.w   flt_sfx_active
        beq.s   .ff_ste_es_wr
        cmpa.l  a5,a1
        bcs.s   .ff_ste_es_sok
        tst.w   flt_sfx_loop
        beq.s   .ff_ste_es_end
        movea.l flt_sfx_start(pc),a1
.ff_ste_es_sok:
        add.b   (a1)+,d1
        bra.s   .ff_ste_es_wr
.ff_ste_es_end:
        clr.w   flt_sfx_active
        clr.w   dma_active
        clr.w   F1A_SND_BUSY.w
.ff_ste_es_wr:
        move.b  d1,(a2)+
        dbra    d7,.ff_ste_es_lp
        move.l  a0,flt_eng_cur
        move.l  a1,flt_sfx_cur
        rts

.ff_ste_no_eng:
        tst.w   flt_sfx_active
        bne.s   .ff_ste_sfx_only
        ; Fast path: silence (126 B = 31 longs + 1 word)
        moveq   #30,d7
.ff_ste_zr:
        clr.l   (a2)+
        dbra    d7,.ff_ste_zr
        clr.w   (a2)+
        rts
.ff_ste_sfx_only:
        movea.l flt_sfx_cur(pc),a1
        movea.l flt_sfx_end(pc),a5
        moveq   #FLT_SLOT_SRC-1,d7
.ff_ste_so_lp:
        tst.w   flt_sfx_active
        beq.s   .ff_ste_so_z
        cmpa.l  a5,a1
        bcs.s   .ff_ste_so_ok
        tst.w   flt_sfx_loop
        beq.s   .ff_ste_so_end
        movea.l flt_sfx_start(pc),a1
.ff_ste_so_ok:
        move.b  (a1)+,d1
        bra.s   .ff_ste_so_wr
.ff_ste_so_end:
        clr.w   flt_sfx_active
        clr.w   dma_active
        clr.w   F1A_SND_BUSY.w
.ff_ste_so_z:
        moveq   #0,d1
.ff_ste_so_wr:
        move.b  d1,(a2)+
        dbra    d7,.ff_ste_so_lp
        move.l  a1,flt_sfx_cur
        rts

.ff_fal_mix:
        ; Falcon 030 doubled 12,517 Hz mono ($81, 252 B/slot)
        tst.w   d3
        beq.w   .ff_no_eng
        lsl.w   #8,d3
        lea     VOL_TBL_BASE.l,a3
        adda.w  d3,a3
        movea.l flt_eng_cur(pc),a0
        movea.l flt_eng_end(pc),a4
        moveq   #0,d0
        tst.w   flt_sfx_active
        bne.s   .ff_eng_sfx

        ; Fast path: Engine only (126 samples doubled -> 252 B, no wrap branch in bulk!)
        move.l  a4,d1
        sub.l   a0,d1
        cmpi.l  #FLT_SLOT_SRC,d1
        blt.s   .ff_eo_wrap
        moveq   #FLT_SLOT_SRC-1,d7
.ff_eo_fast:
        move.b  (a0)+,d0
        move.b  0(a3,d0.w),d1
        move.b  d1,(a2)+
        move.b  d1,(a2)+
        dbra    d7,.ff_eo_fast
        move.l  a0,flt_eng_cur
        rts
.ff_eo_wrap:
        moveq   #FLT_SLOT_SRC-1,d7
.ff_eo_wlp:
        cmpa.l  a4,a0
        bcs.s   .ff_eo_ok
        movea.l flt_eng_start(pc),a0
.ff_eo_ok:
        move.b  (a0)+,d0
        move.b  0(a3,d0.w),d1
        move.b  d1,(a2)+
        move.b  d1,(a2)+
        dbra    d7,.ff_eo_wlp
        move.l  a0,flt_eng_cur
        rts

.ff_eng_sfx:
        ; Engine + SFX (VOL_TBL [-63..+63] + SFX [-62..+62] = [-125..+125], zero clip!)
        movea.l flt_sfx_cur(pc),a1
        movea.l flt_sfx_end(pc),a5
        moveq   #FLT_SLOT_SRC-1,d7
.ff_es_lp:
        cmpa.l  a4,a0
        bcs.s   .ff_es_eok
        movea.l flt_eng_start(pc),a0
.ff_es_eok:
        move.b  (a0)+,d0
        move.b  0(a3,d0.w),d1
        tst.w   flt_sfx_active
        beq.s   .ff_es_wr
        cmpa.l  a5,a1
        bcs.s   .ff_es_sok
        tst.w   flt_sfx_loop
        beq.s   .ff_es_end
        movea.l flt_sfx_start(pc),a1
.ff_es_sok:
        add.b   (a1)+,d1
        bra.s   .ff_es_wr
.ff_es_end:
        clr.w   flt_sfx_active
        clr.w   dma_active
        clr.w   F1A_SND_BUSY.w
.ff_es_wr:
        move.b  d1,(a2)+
        move.b  d1,(a2)+
        dbra    d7,.ff_es_lp
        move.l  a0,flt_eng_cur
        move.l  a1,flt_sfx_cur
        rts

.ff_no_eng:
        tst.w   flt_sfx_active
        bne.s   .ff_sfx_only
        ; Fast path: silence (252 B = 63 longs)
        moveq   #62,d7
.ff_zr: clr.l   (a2)+
        dbra    d7,.ff_zr
        rts
.ff_sfx_only:
        movea.l flt_sfx_cur(pc),a1
        movea.l flt_sfx_end(pc),a5
        moveq   #FLT_SLOT_SRC-1,d7
.ff_so_lp:
        tst.w   flt_sfx_active
        beq.s   .ff_so_z
        cmpa.l  a5,a1
        bcs.s   .ff_so_ok
        tst.w   flt_sfx_loop
        beq.s   .ff_so_end
        movea.l flt_sfx_start(pc),a1
.ff_so_ok:
        move.b  (a1)+,d1
        bra.s   .ff_so_wr
.ff_so_end:
        clr.w   flt_sfx_active
        clr.w   dma_active
        clr.w   F1A_SND_BUSY.w
.ff_so_z:
        moveq   #0,d1
.ff_so_wr:
        move.b  d1,(a2)+
        move.b  d1,(a2)+
        dbra    d7,.ff_so_lp
        move.l  a1,flt_sfx_cur
        rts

; ===========================================================================
; 3B. Milestone 2: F-117A 3D Model Swap + 12-bit STE Palettes + y=108 Split
; ===========================================================================

apply_aircraft_model:
        jmp     F19UI_BASE+$14.l

stop_cockpit_split:
        clr.b   HW_MFP_TBCR.w
        bclr.b  #0,HW_MFP_IERA.w
        bclr.b  #0,HW_MFP_IMRA.w
        move.l  #$0000ce9e,$120.w
        clr.w   tb_split_active
        move.l  #-1,pal_cache_key
        jmp     F19UI_BASE+$18.l

; Milestone 3 service helper: disable Timer B split & restore stock palette (keeps orig_mod_6c & idx 13!)
restore_stock_pal:
        clr.b   HW_MFP_TBCR.w
        bclr.b  #0,HW_MFP_IERA.w
        bclr.b  #0,HW_MFP_IMRA.w
        move.l  #$0000ce9e,$120.w
        clr.w   tb_split_active
        move.l  #-1,pal_cache_key
        lea     F23_PAL_DAY.w,a0
        tst.w   F23_NIGHT_FLG.w
        beq.s   .rp_go
        lea     $46d8.w,a0
.rp_go: lea     HW_PAL.w,a1
        move.l  (a0)+,(a1)+             ; 0, 1
        move.l  (a0)+,(a1)+             ; 2, 3
        move.l  (a0)+,(a1)+             ; 4, 5
        move.l  (a0)+,(a1)+             ; 6, 7
        move.l  (a0)+,(a1)+             ; 8, 9
        move.l  (a0)+,(a1)+             ; 10, 11
        move.w  (a0)+,(a1)+             ; 12
        addq.l  #2,a0                   ; skip 13
        addq.l  #2,a1                   ; preserve $ffff825a strobe
        move.l  (a0)+,(a1)+             ; 14, 15
        rts

; Milestone 3 service helper: play Slot 11 UI click over active flight DMA channel B
trigger_ui_click:
        movem.l d0-d3/a0,-(a7)
        tst.w   hw_dma_ok
        beq.s   .tc_ret
        tst.w   F1A_SND_LVL.l
        beq.s   .tc_ret
        cmpi.w  #2,audio_mode
        bne.s   .tc_ret
        lea     F19SFX_BASE+8+(11*12).l,a0
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        move.l  (a0)+,d1
        move.l  (a0)+,d2
        move.w  (a0)+,d3
        move.l  d1,flt_sfx_start
        move.l  d1,flt_sfx_cur
        move.l  d2,flt_sfx_end
        move.w  d3,flt_sfx_loop
        move.w  #1,flt_sfx_active
        move.w  #1,dma_active
        addq.w  #1,dma_count
        move.w  (a7)+,sr
.tc_ret:
        movem.l (a7)+,d0-d3/a0
        rts

vbl_ste_pal_split:
        tst.w   tb_split_active
        beq.s   .vs_chk
        clr.b   HW_MFP_TBCR.w
        clr.w   tb_split_active
.vs_chk:
        tst.w   hw_ste_pal_ok
        beq.w   .vs_ret
        tst.w   cfg_ste_pal
        beq.w   .vs_ret
        cmpi.l  #'HEAD',F23_HEAD_SIG.l
        bne.w   .vs_ret
        tst.w   F1A_FLIGHT_LIVE.l
        beq.w   .vs_ret
        ; Build cache key: (theater << 24) | (land1 << 8) | (sky << 1) | (night & 1)
        move.w  $2072.w,d0
        lsl.w   #8,d0
        or.w    F23_PAL_DAY_L1.w,d0
        swap    d0
        move.w  F23_PAL_DAY_SKY.w,d1
        add.w   d1,d1
        move.w  F23_NIGHT_FLG.w,d2
        andi.w  #1,d2
        or.w    d2,d1
        move.w  d1,d0
        cmp.l   pal_cache_key(pc),d0
        beq.s   .vs_upload
        move.l  d0,pal_cache_key
        lea     ste_top_pal_buf(pc),a1
        jsr     F19UI_BASE+$10.l
.vs_upload:
        ; Upload top (viewport) palette, preserving index 13 ($ffff825a) strobe!
        lea     ste_top_pal_buf(pc),a0
        lea     HW_PAL.w,a1
        move.l  (a0)+,(a1)+             ; 0, 1
        move.l  (a0)+,(a1)+             ; 2, 3
        move.l  (a0)+,(a1)+             ; 4, 5
        move.l  (a0)+,(a1)+             ; 6, 7
        move.l  (a0)+,(a1)+             ; 8, 9
        move.l  (a0)+,(a1)+             ; 10, 11
        move.w  (a0)+,(a1)+             ; 12
        addq.l  #2,a0                   ; skip 13
        addq.l  #2,a1                   ; keep $ffff825a untouched
        move.l  (a0)+,(a1)+             ; 14, 15

        tst.w   cfg_cockpit_split
        beq.s   .vs_ret
        tst.w   F23_COCKPIT_FLG.w
        beq.s   .vs_ret
        lea     tb_cockpit_isr(pc),a0
        move.l  a0,$120.w
        move.b  #108,HW_MFP_TBDR.w      ; exact scanline where cockpit begins
        move.b  #8,HW_MFP_TBCR.w        ; event count mode
        bset.b  #0,HW_MFP_IERA.w
        bset.b  #0,HW_MFP_IMRA.w
        move.w  #1,tb_split_active
.vs_ret:
        rts

tb_cockpit_isr:
        movem.l a0-a1,-(a7)
        clr.b   HW_MFP_TBCR.w
        lea     ste_bot_pal_buf(pc),a0
        lea     HW_PAL.w,a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.b  #$fe,HW_MFP_ISRA.w
        movem.l (a7)+,a0-a1
        rte

; ===========================================================================
; 4. Fast Span Rasterizer v2 ($024bf0 & $024e46) — 100% pixel-identical
;    Precomputed SPAN_L/R_TBL (mask16.w | byte_off.w) + 16 solid-color fast
;    paths (4x word and/or edges, zero XOR RMW) + 2-RMW XOR dither fallback.
; ===========================================================================
SPAN_EDGE_WRITE macro
        ifne \1
        or.w    \5,(a0)+
        else
        and.w   \6,(a0)+
        endc
        ifne \2
        or.w    \5,(a0)+
        else
        and.w   \6,(a0)+
        endc
        ifne \3
        or.w    \5,(a0)+
        else
        and.w   \6,(a0)+
        endc
        ifne \4
        or.w    \5,(a0)+
        else
        and.w   \6,(a0)+
        endc
        endm

SPAN_SOLID macro
.ss_row\@:
        move.w  (a2)+,d0
        move.w  (a3)+,d3
        cmp.w   d0,d3
        blt.w   .ss_exit\@
        add.w   d0,d0
        add.w   d0,d0
        move.l  0(a4,d0.w),d4           ; mask16.hi | off_L.lo
        add.w   d3,d3
        add.w   d3,d3
        move.l  0(a5,d3.w),d5           ; mask16.hi | off_R.lo
        lea     0(a1,d4.w),a0
        sub.w   d5,d4                   ; -8 * (word_R - word_L)
        beq.w   .ss_sw\@
        move.w  d4,d0
        swap    d4
        ifeq (\1+\2+\3+\4)
        not.w   d4
        and.w   d4,(a0)+
        and.w   d4,(a0)+
        and.w   d4,(a0)+
        and.w   d4,(a0)+
        else
        ifeq (\1+\2+\3+\4)-4
        or.w    d4,(a0)+
        or.w    d4,(a0)+
        or.w    d4,(a0)+
        or.w    d4,(a0)+
        else
        move.w  d4,d1
        not.w   d1
        SPAN_EDGE_WRITE \1,\2,\3,\4,d4,d1
        endc
        endc
        asr.w   #1,d0
        addq.w  #4,d0
        jmp     .ss_me\@(pc,d0.w)
        rept    18
        move.l  d6,(a0)+
        move.l  d7,(a0)+
        endr
.ss_me\@:
        swap    d5
        ifeq (\1+\2+\3+\4)
        not.w   d5
        and.w   d5,(a0)+
        and.w   d5,(a0)+
        and.w   d5,(a0)+
        and.w   d5,(a0)+
        else
        ifeq (\1+\2+\3+\4)-4
        or.w    d5,(a0)+
        or.w    d5,(a0)+
        or.w    d5,(a0)+
        or.w    d5,(a0)+
        else
        move.w  d5,d1
        not.w   d1
        SPAN_EDGE_WRITE \1,\2,\3,\4,d5,d1
        endc
        endc
        lea     $a0(a1),a1
        dbra    d2,.ss_row\@
.ss_exit\@:
        movem.l (a7)+,d1/a5
        rts
.ss_sw\@:
        swap    d4
        swap    d5
        and.w   d4,d5
        ifeq (\1+\2+\3+\4)
        not.w   d5
        and.w   d5,(a0)+
        and.w   d5,(a0)+
        and.w   d5,(a0)+
        and.w   d5,(a0)+
        else
        ifeq (\1+\2+\3+\4)-4
        or.w    d5,(a0)+
        or.w    d5,(a0)+
        or.w    d5,(a0)+
        or.w    d5,(a0)+
        else
        move.w  d5,d1
        not.w   d1
        SPAN_EDGE_WRITE \1,\2,\3,\4,d5,d1
        endc
        endc
        lea     $a0(a1),a1
        dbra    d2,.ss_row\@
        bra.s   .ss_exit\@
        endm

fn_span_fill:
        movem.l d1/a5,-(a7)
        lea     F23_SPAN_L.l,a2
        lea     F23_SPAN_R.l,a3
        move.w  F23_XOFF.l,d0
        add.w   d0,d0
        add.w   d0,d0
        lea     SPAN_L_ZERO.l,a4
        adda.w  d0,a4
        lea     SPAN_R_ZERO.l,a5
        adda.w  d0,a5
        swap    d7
        move.w  d7,d2
        move.l  F23_SPAN_C6.l,d6        ; keep within +$3f for neg_ctrl pattern!
        move.l  F23_SPAN_C7.l,d7

        ; Detect solid 4-plane color ($0000 or $ffff per plane) once per poly
        moveq   #0,d1
        swap    d6
        move.w  d6,d0
        addq.w  #1,d0
        cmpi.w  #1,d0
        bhi.w   .sf_dither_sw6
        tst.w   d0
        bne.s   .sf_p1
        addq.w  #1,d1
.sf_p1: swap    d6
        move.w  d6,d0
        addq.w  #1,d0
        cmpi.w  #1,d0
        bhi.w   .sf_dither
        tst.w   d0
        bne.s   .sf_p2
        addq.w  #2,d1
.sf_p2: swap    d7
        move.w  d7,d0
        addq.w  #1,d0
        cmpi.w  #1,d0
        bhi.w   .sf_dither_sw7
        tst.w   d0
        bne.s   .sf_p3
        addq.w  #4,d1
.sf_p3: swap    d7
        move.w  d7,d0
        addq.w  #1,d0
        cmpi.w  #1,d0
        bhi.w   .sf_dither
        tst.w   d0
        bne.s   .sf_go
        addq.w  #8,d1
.sf_go: add.w   d1,d1
        add.w   d1,d1
        jmp     .sf_jt(pc,d1.w)
.sf_jt:
        bra.w   sf_c0
        bra.w   sf_c1
        bra.w   sf_c2
        bra.w   sf_c3
        bra.w   sf_c4
        bra.w   sf_c5
        bra.w   sf_c6
        bra.w   sf_c7
        bra.w   sf_c8
        bra.w   sf_c9
        bra.w   sf_c10
        bra.w   sf_c11
        bra.w   sf_c12
        bra.w   sf_c13
        bra.w   sf_c14
        bra.w   sf_c15

.sf_dither_sw6:
        swap    d6
        bra.s   .sf_dither
.sf_dither_sw7:
        swap    d7
.sf_dither:
.d_row:
        move.w  (a2)+,d0
        move.w  (a3)+,d3
        cmp.w   d0,d3
        blt.w   .d_exit
        add.w   d0,d0
        add.w   d0,d0
        move.l  0(a4,d0.w),d4
        add.w   d3,d3
        add.w   d3,d3
        move.l  0(a5,d3.w),d5
        lea     0(a1,d4.w),a0
        sub.w   d5,d4
        beq.w   .d_sw
        move.w  d4,d0
        swap    d4
        move.w  d4,d1
        swap    d4
        move.w  d1,d4
        move.l  (a0),d1
        eor.l   d6,d1
        and.l   d4,d1
        eor.l   d1,(a0)+
        move.l  (a0),d1
        eor.l   d7,d1
        and.l   d4,d1
        eor.l   d1,(a0)+
        asr.w   #1,d0
        addq.w  #4,d0
        jmp     .d_me(pc,d0.w)
        rept    18
        move.l  d6,(a0)+
        move.l  d7,(a0)+
        endr
.d_me:
        swap    d5
        move.w  d5,d1
        swap    d5
        move.w  d1,d5
        move.l  (a0),d1
        eor.l   d6,d1
        and.l   d5,d1
        eor.l   d1,(a0)+
        move.l  (a0),d1
        eor.l   d7,d1
        and.l   d5,d1
        eor.l   d1,(a0)+
        lea     $a0(a1),a1
        dbra    d2,.d_row
        movem.l (a7)+,d1/a5
        rts
.d_sw:
        swap    d4
        swap    d5
        and.w   d4,d5
        move.w  d5,d1
        swap    d5
        move.w  d1,d5
        move.l  (a0),d1
        eor.l   d6,d1
        and.l   d5,d1
        eor.l   d1,(a0)+
        move.l  (a0),d1
        eor.l   d7,d1
        and.l   d5,d1
        eor.l   d1,(a0)+
        lea     $a0(a1),a1
        dbra    d2,.d_row
.d_exit:
        movem.l (a7)+,d1/a5
        rts

sf_c0:  SPAN_SOLID 0,0,0,0
sf_c1:  SPAN_SOLID 1,0,0,0
sf_c2:  SPAN_SOLID 0,1,0,0
sf_c3:  SPAN_SOLID 1,1,0,0
sf_c4:  SPAN_SOLID 0,0,1,0
sf_c5:  SPAN_SOLID 1,0,1,0
sf_c6:  SPAN_SOLID 0,1,1,0
sf_c7:  SPAN_SOLID 1,1,1,0
sf_c8:  SPAN_SOLID 0,0,0,1
sf_c9:  SPAN_SOLID 1,0,0,1
sf_c10: SPAN_SOLID 0,1,0,1
sf_c11: SPAN_SOLID 1,1,0,1
sf_c12: SPAN_SOLID 0,0,1,1
sf_c13: SPAN_SOLID 1,0,1,1
sf_c14: SPAN_SOLID 0,1,1,1
sf_c15: SPAN_SOLID 1,1,1,1

; Replaces $024e46..$024e62 (jmp from $024e46)
fn_span2_edge:
        move.l  (a0),d0
        eor.l   d6,d0
        and.l   d5,d0
        eor.l   d0,(a0)+
        move.l  (a0),d0
        eor.l   d7,d0
        and.l   d5,d0
        eor.l   d0,(a0)+
        rts

; ===========================================================================
; 5. Fast Bit-Exact Edge Scan-Conv Division (100% 0-mismatch vs divu.w)
;    edge_recip_tbl[dy] = ceil(2^32 / dy) stored as (r_hi.w, r_lo.w)
;    For 0 <= dx <= 320, 2 <= dy <= 200: dx*r_hi + ((dx*r_lo)>>16) == (dx<<16)//dy
; ===========================================================================
; Case B: d5 >= d6, computes 32-bit d4 = (d5 << 16) // d6; clobbers d0, d4 only
; (Exact fallback retained for jt_edge_div_b compatibility; fn_edge_scan inlines LUT)
fn_edge_div_b:
        cmpi.w  #1,d6
        beq.s   .dy1
        moveq   #0,d0
        move.w  d5,d0
        divu.w  d6,d0
        move.w  d0,d4
        swap    d4
        clr.w   d0
        divu.w  d6,d0
        move.w  d0,d4
        rts
.dy1:
        move.w  d5,d4
        swap    d4
        clr.w   d4
        rts

; Case A: d5 < d6, computes d4 = (d5 << 16) // d6 (unsigned 16-bit in d4.l)
fn_edge_div_a:
        moveq   #0,d0
        move.w  d5,d0
        swap    d0
        divu.w  d6,d0
        moveq   #0,d4
        move.w  d0,d4
        rts

; ===========================================================================
; 6. Fast Non-Self-Modifying 3x3 Matrix Loops (68030 & Mega STE cache-safe)
; ===========================================================================
; Replaces $021e9c..$021eea (2D ground/object vertices; caches cols 0 & 1)
fn_mat_21e9c:
        movem.l d4-d6/a4,-(a7)
        lea     F23_MAT.l,a4
        move.w  0(a4),d4                ; $20424
        move.w  6(a4),d5                ; $2042a
        move.w  2(a4),d6                ; $20426
        subq.w  #1,d7
.lp:    move.w  (a0)+,d2
        add.w   d2,d2
        move.w  (a0)+,d3
        add.w   d3,d3
        addq.l  #2,a0
        move.w  d2,d0
        move.w  d3,d1
        muls.w  d4,d0
        muls.w  d5,d1
        add.l   d1,d0
        add.l   a1,d0
        move.l  d0,(a6)+
        move.w  d2,d0
        move.w  d3,d1
        muls.w  d6,d0
        muls.w  8(a4),d1               ; $2042c
        add.l   d1,d0
        add.l   a2,d0
        move.l  d0,(a6)+
        muls.w  4(a4),d2                ; $20428
        muls.w  10(a4),d3               ; $2042e
        add.l   d3,d2
        add.l   a3,d2
        move.l  d2,(a6)+
        dbra    d7,.lp
        movem.l (a7)+,d4-d6/a4
        jmp     $021eea.l

; Replaces $022cb0..$022d4c: caches matrix coeffs, skips d1==0 multiplies, and
; writes 16-byte-stride tables TERR_TBL_A/B/C for fn_terrain_accum.
fn_mat_22cb0:
        movem.l d3-d5,-(a7)
        lea     F23_MAT.l,a1
        movem.w (a1),d3-d5              ; $20424, $20426, $20428
        lea     $4586.w,a0
        move.w  (a0)+,d2
        beq.s   .l2
        lea     TERR_TBL_A.l,a1
        subq.w  #1,d2
.lp1:   move.w  (a0)+,d1
        bne.s   .nz1
        clr.l   (a1)+
        clr.l   (a1)+
        clr.l   (a1)+
        addq.l  #4,a1
        dbra    d2,.lp1
        bra.s   .l2
.nz1:   add.w   d1,d1
        move.w  d1,d0
        muls.w  d3,d0
        move.l  d0,(a1)+
        move.w  d1,d0
        muls.w  d4,d0
        move.l  d0,(a1)+
        muls.w  d5,d1
        move.l  d1,(a1)+
        addq.l  #4,a1
        dbra    d2,.lp1
.l2:
        lea     F23_MAT+6.l,a1
        movem.w (a1),d3-d5              ; $2042a, $2042c, $2042e
        lea     $45ec.w,a0
        move.w  (a0)+,d2
        beq.s   .l3
        lea     TERR_TBL_B.l,a1
        subq.w  #1,d2
.lp2:   move.w  (a0)+,d1
        bne.s   .nz2
        clr.l   (a1)+
        clr.l   (a1)+
        clr.l   (a1)+
        addq.l  #4,a1
        dbra    d2,.lp2
        bra.s   .l3
.nz2:   add.w   d1,d1
        move.w  d1,d0
        muls.w  d3,d0
        move.l  d0,(a1)+
        move.w  d1,d0
        muls.w  d4,d0
        move.l  d0,(a1)+
        muls.w  d5,d1
        move.l  d1,(a1)+
        addq.l  #4,a1
        dbra    d2,.lp2
.l3:
        clr.w   terr_c0_zero
        lea     F23_MAT+12.l,a1
        movem.w (a1),d3-d5              ; $20430, $20432, $20434
        lea     $4652.w,a0
        move.w  (a0)+,d2
        beq.s   .done
        tst.w   (a0)
        bne.s   .l3_go
        move.w  #1,terr_c0_zero
.l3_go: lea     TERR_TBL_C.l,a1
        subq.w  #1,d2
.lp3:   move.w  (a0)+,d1
        bne.s   .nz3
        clr.l   (a1)+
        clr.l   (a1)+
        clr.l   (a1)+
        addq.l  #4,a1
        dbra    d2,.lp3
        bra.s   .done
.nz3:   add.w   d1,d1
        move.w  d1,d0
        muls.w  d3,d0
        move.l  d0,(a1)+
        move.w  d1,d0
        muls.w  d4,d0
        move.l  d0,(a1)+
        muls.w  d5,d1
        move.l  d1,(a1)+
        addq.l  #4,a1
        dbra    d2,.lp3
.done:
        movem.l (a7)+,d3-d5
        jmp     $022d4c.l

; Replaces $022d68..$022dc6: 16-byte-stride terrain vertex accumulation (lsl #4)
; + fast-skip when stream 3 index == 0 and terr_c0_zero != 0.
fn_terrain_accum:
        movem.l a5-a6,-(a7)
        lea     TERR_TBL_A.l,a5
        lea     TERR_TBL_B.l,a6
        move.l  #TERR_TBL_C,d7
        tst.w   terr_c0_zero
        beq.s   .ta_gen
.ta_z0:
        moveq   #0,d0
        move.b  (a0)+,d0
        lsl.w   #4,d0
        movem.l 0(a5,d0.w),d1-d3
        moveq   #0,d0
        move.b  (a1)+,d0
        lsl.w   #4,d0
        lea     0(a6,d0.w),a3
        add.l   (a3)+,d1
        add.l   (a3)+,d2
        add.l   (a3)+,d3
        moveq   #0,d0
        move.b  (a2)+,d0
        beq.s   .ta_z0_w
        lsl.w   #4,d0
        movea.l d7,a3
        adda.w  d0,a3
        add.l   (a3)+,d1
        add.l   (a3)+,d2
        add.l   (a3)+,d3
.ta_z0_w:
        move.l  d1,(a4)+
        move.l  d2,(a4)+
        move.l  d3,(a4)+
        dbra    d4,.ta_z0
        movem.l (a7)+,a5-a6
        rts
.ta_gen:
        moveq   #0,d0
        move.b  (a0)+,d0
        lsl.w   #4,d0
        movem.l 0(a5,d0.w),d1-d3
        moveq   #0,d0
        move.b  (a1)+,d0
        lsl.w   #4,d0
        lea     0(a6,d0.w),a3
        add.l   (a3)+,d1
        add.l   (a3)+,d2
        add.l   (a3)+,d3
        moveq   #0,d0
        move.b  (a2)+,d0
        lsl.w   #4,d0
        movea.l d7,a3
        adda.w  d0,a3
        add.l   (a3)+,d1
        add.l   (a3)+,d2
        add.l   (a3)+,d3
        move.l  d1,(a4)+
        move.l  d2,(a4)+
        move.l  d3,(a4)+
        dbra    d4,.ta_gen
        movem.l (a7)+,a5-a6
        rts

; Replaces $023874..$0238de (saves a4 once outside loop; uses d(a4)!)
fn_mat_23874:
        move.l  a4,-(a7)
        lea     F23_MAT.l,a4
.lp:    move.w  (a0)+,d3
        add.w   d3,d3
        move.w  (a0)+,d4
        add.w   d4,d4
        move.w  (a0)+,d5
        add.w   d5,d5
        move.w  d3,d0
        move.w  d4,d1
        move.w  d5,d2
        muls.w  0(a4),d0
        muls.w  6(a4),d1
        muls.w  12(a4),d2
        add.l   d1,d0
        add.l   d2,d0
        add.l   a1,d0
        move.l  d0,(a6)+
        move.w  d3,d0
        move.w  d4,d1
        move.w  d5,d2
        muls.w  2(a4),d0
        muls.w  8(a4),d1
        muls.w  14(a4),d2
        add.l   d1,d0
        add.l   d2,d0
        add.l   a2,d0
        move.l  d0,(a6)+
        muls.w  4(a4),d3
        muls.w  10(a4),d4
        muls.w  16(a4),d5
        add.l   d4,d3
        add.l   d5,d3
        add.l   a3,d3
        move.l  d3,(a6)+
        dbra    d7,.lp
        movea.l (a7)+,a4
        jmp     $0238de.l

; Replaces $023d66..$023e14 (chase/object matrix at $0233b0)
fn_mat_23d66:
        move.l  a4,-(a7)
        lea     F23_MAT_OBJ.l,a4
.lp:    move.w  (a0)+,d3
        add.w   d3,d3
        move.w  (a0)+,d4
        add.w   d4,d4
        move.w  (a0)+,d5
        add.w   d5,d5
        move.w  d3,d0
        move.w  d4,d1
        move.w  d5,d2
        muls.w  0(a4),d0
        muls.w  6(a4),d1
        muls.w  12(a4),d2
        add.l   d2,d0
        move.l  d0,d6
        add.l   d1,d0
        move.l  d0,(a5)+
        sub.l   d1,d6
        move.l  d6,8(a5)
        asr.l   #4,d0
        asr.l   #4,d6
        add.l   a1,d0
        add.l   a1,d6
        move.l  d0,(a6)+
        move.l  d6,8(a6)
        move.w  d3,d0
        move.w  d4,d1
        move.w  d5,d2
        muls.w  2(a4),d0
        muls.w  8(a4),d1
        muls.w  14(a4),d2
        add.l   d2,d0
        move.l  d0,d6
        add.l   d1,d0
        move.l  d0,(a5)+
        sub.l   d1,d6
        move.l  d6,8(a5)
        asr.l   #4,d0
        asr.l   #4,d6
        add.l   a2,d0
        add.l   a2,d6
        move.l  d0,(a6)+
        move.l  d6,8(a6)
        muls.w  4(a4),d3
        muls.w  10(a4),d4
        muls.w  16(a4),d5
        add.l   d5,d3
        move.l  d3,d6
        add.l   d4,d3
        move.l  d3,(a5)+
        sub.l   d4,d6
        move.l  d6,8(a5)
        asr.l   #4,d3
        asr.l   #4,d6
        add.l   a3,d3
        add.l   a3,d6
        move.l  d3,(a6)+
        move.l  d6,8(a6)
        lea     12(a5),a5
        lea     12(a6),a6
        dbra    d7,.lp
        movea.l (a7)+,a4
        jmp     $023e14.l

; Replaces $02b520..$02b5f4 (point/star projection loop; caches F23_MAT in a6)
; Hoists OPT_PROJ_LUT + shift==8 check OUTSIDE dbra loop (fixes Round 1 overhead).
fn_pt_proj:
        move.l  a6,-(a7)
        lea     F23_MAT.l,a6
        lea     F23_PT_MASK.l,a3
        lea     F23_PT_ROWTBL.l,a2
        lea     F23_CLIP.l,a1
        move.w  F23_SHIFT.l,d3
        btst    #OPT_PROJ_LUT,opt_flags+1
        beq.s   .pt_ex_lp
        cmpi.w  #8,d3
        beq.w   .pt_lut_lp

; ---- Exact path (no per-point opt_flags check, no tst.l branches) ----
.pt_ex_lp:
        move.w  (a5)+,d4
        move.w  (a5)+,d5
        move.w  (a5)+,d6
        move.w  d4,d0
        move.w  d5,d1
        move.w  d6,d2
        muls.w  2(a6),d0
        muls.w  8(a6),d1
        muls.w  14(a6),d2
        add.l   d1,d0
        add.l   d2,d0
        bmi.w   .pt_ex_next
        movea.l d0,a0
        move.w  d4,d0
        move.w  d5,d1
        move.w  d6,d2
        muls.w  0(a6),d0
        muls.w  6(a6),d1
        muls.w  12(a6),d2
        add.l   d1,d0
        add.l   d2,d0
        muls.w  4(a6),d4
        muls.w  10(a6),d5
        muls.w  16(a6),d6
        add.l   d5,d4
        add.l   d6,d4
        move.l  d4,d2
        move.l  a0,d1
        swap    d1
        cmpi.w  #1,d1
        blt.s   .pt_ex_next
        asr.l   d3,d0
        divs.w  d1,d0
        bvs.s   .pt_ex_next
        asr.l   d3,d2
        divs.w  d1,d2
        bvs.s   .pt_ex_next
        neg.w   d2
        cmp.w   0(a1),d0
        blt.s   .pt_ex_next
        cmp.w   2(a1),d0
        bgt.s   .pt_ex_next
        cmp.w   4(a1),d2
        blt.s   .pt_ex_next
        cmp.w   6(a1),d2
        bgt.s   .pt_ex_next
        add.w   $18(a1),d0              ; F23_XOFF ($24ea4 = $24e8c + $18)
        add.w   $1a(a1),d2              ; F23_YOFF ($24ea6 = $24e8c + $1a)
        movea.l a4,a0
        add.w   d2,d2
        adda.w  0(a2,d2.w),a0
        move.w  d0,d1
        andi.w  #$000f,d0
        add.w   d0,d0
        add.w   d0,d0
        move.l  0(a3,d0.w),d0
        andi.w  #$01f0,d1
        lsr.w   #1,d1
        adda.w  d1,a0
        or.l    d0,(a0)+
        or.l    d0,(a0)+
.pt_ex_next:
        dbra    d7,.pt_ex_lp
        movea.l (a7)+,a6
        jmp     $02b5f4.l

; ---- Optional Reciprocal-Z LUT path (shift constant == 8, no stack push) ----
.pt_lut_lp:
        move.w  (a5)+,d4
        move.w  (a5)+,d5
        move.w  (a5)+,d6
        move.w  d4,d0
        move.w  d5,d1
        move.w  d6,d2
        muls.w  2(a6),d0
        muls.w  8(a6),d1
        muls.w  14(a6),d2
        add.l   d1,d0
        add.l   d2,d0
        bmi.w   .pt_lut_next
        move.l  d0,d3                   ; keep Z in d3 (shift is constant 8!)
        move.w  d4,d0
        move.w  d5,d1
        move.w  d6,d2
        muls.w  0(a6),d0
        muls.w  6(a6),d1
        muls.w  12(a6),d2
        add.l   d1,d0
        add.l   d2,d0
        muls.w  4(a6),d4
        muls.w  10(a6),d5
        muls.w  16(a6),d6
        add.l   d5,d4
        add.l   d6,d4
        move.l  d4,d2
        swap    d3
        cmpi.w  #1,d3
        blt.w   .pt_lut_next
        cmpi.w  #257,d3
        bcs.s   .pt_lut_fb
        cmpi.w  #16383,d3
        bhi.s   .pt_lut_fb
        lea     RECIP_Z_TBL.l,a0
        move.w  d3,d4
        add.w   d4,d4
        move.w  0(a0,d4.w),d4
        cmpi.w  #512,d3
        bhi.s   .pt_lut_hi
        swap    d0
        muls.w  d4,d0
        add.l   d0,d0
        swap    d0
        swap    d2
        muls.w  d4,d2
        add.l   d2,d2
        swap    d2
        bra.s   .pt_lut_chk
.pt_lut_hi:
        swap    d0
        muls.w  d4,d0
        swap    d0
        swap    d2
        muls.w  d4,d2
        swap    d2
        bra.s   .pt_lut_chk
.pt_lut_fb:
        asr.l   #8,d0
        divs.w  d3,d0
        bvs.s   .pt_lut_next
        asr.l   #8,d2
        divs.w  d3,d2
        bvs.s   .pt_lut_next
.pt_lut_chk:
        neg.w   d2
        cmp.w   0(a1),d0
        blt.s   .pt_lut_next
        cmp.w   2(a1),d0
        bgt.s   .pt_lut_next
        cmp.w   4(a1),d2
        blt.s   .pt_lut_next
        cmp.w   6(a1),d2
        bgt.s   .pt_lut_next
        add.w   $18(a1),d0
        add.w   $1a(a1),d2
        movea.l a4,a0
        add.w   d2,d2
        adda.w  0(a2,d2.w),a0
        move.w  d0,d1
        andi.w  #$000f,d0
        add.w   d0,d0
        add.w   d0,d0
        move.l  0(a3,d0.w),d0
        andi.w  #$01f0,d1
        lsr.w   #1,d1
        adda.w  d1,a0
        or.l    d0,(a0)+
        or.l    d0,(a0)+
.pt_lut_next:
        dbra    d7,.pt_lut_lp
        movea.l (a7)+,a6
        jmp     $02b5f4.l

; ===========================================================================
; 7. Fast 3D Vertex Projection ($024284..$0242f6)
;    Default (proj_exact): 100% bit-exact zero-skips & Z_hi==1 fast path.
;    Optional (OPT_PROJ_LUT): reciprocal-Z LUT for 257<=Z_hi<=16383, d1==8.
; ===========================================================================
fn_proj_3d:
        lea     F23_PROJ_OUT.l,a2
        move.w  F23_SHIFT.l,d1
        moveq   #0,d6
        btst    #OPT_PROJ_LUT,opt_flags+1
        bne.w   .lut_entry

; ---- Exact path (100% bit-identical to original $024292) ----
.ex_lp:
        move.l  (a1)+,d3
        move.l  (a1)+,d4
        swap    d4
        move.l  (a1)+,d5
        cmpi.w  #1,d4
        blt.w   .ex_behind
        moveq   #-1,d6
        move.w  d6,(a2)+
        moveq   #0,d0
        cmpi.w  #1,d4
        beq.s   .ex_z1

        tst.l   d3
        beq.s   .ex_x_out
        move.l  d3,d2
        asr.l   d1,d3
        divs.w  d4,d3
        bvc.s   .ex_x_ext
        addq.w  #1,d0
        move.l  d2,d3
        swap    d3
        ext.l   d3
        divs.w  d4,d3
        swap    d3
        clr.w   d3
        asr.l   d1,d3
        bra.s   .ex_x_out
.ex_x_ext:
        ext.l   d3
.ex_x_out:
        move.l  d3,(a2)+

        tst.l   d5
        beq.s   .ex_y_out
        move.l  d5,d2
        asr.l   d1,d5
        divs.w  d4,d5
        bvc.s   .ex_y_ext
        addq.w  #1,d0
        move.l  d2,d5
        swap    d5
        ext.l   d5
        divs.w  d4,d5
        swap    d5
        clr.w   d5
        asr.l   d1,d5
        bra.s   .ex_y_neg
.ex_y_ext:
        ext.l   d5
.ex_y_neg:
        neg.l   d5
.ex_y_out:
        move.l  d5,(a2)+
        move.w  d0,(a2)+
        dbra    d7,.ex_lp
        rts

.ex_z1:
        ; Exact fast path when Z_hi == 1: skip both divs.w!
        move.l  d3,d2
        asr.l   d1,d3
        move.w  d3,d2
        ext.l   d2
        cmp.l   d2,d3                   ; signed 16-bit fit check (same as divs.w #1)
        bne.s   .ex_z1_xovf
        move.l  d3,(a2)+
        bra.s   .ex_z1_y
.ex_z1_xovf:
        addq.w  #1,d0
        move.l  -12(a1),d3
        clr.w   d3
        asr.l   d1,d3
        move.l  d3,(a2)+
.ex_z1_y:
        move.l  d5,d2
        asr.l   d1,d5
        move.w  d5,d2
        ext.l   d2
        cmp.l   d2,d5
        bne.s   .ex_z1_yovf
        neg.l   d5
        move.l  d5,(a2)+
        move.w  d0,(a2)+
        dbra    d7,.ex_lp
        rts
.ex_z1_yovf:
        addq.w  #1,d0
        move.l  -4(a1),d5
        clr.w   d5
        asr.l   d1,d5
        neg.l   d5
        move.l  d5,(a2)+
        move.w  d0,(a2)+
        dbra    d7,.ex_lp
        rts

.ex_behind:
        clr.w   (a2)
        lea     12(a2),a2
        dbra    d7,.ex_lp
        rts

; ---- Optional Reciprocal-Z LUT path (OPT_PROJ_LUT) ----
.lut_entry:
        cmpi.w  #8,d1
        bne.w   .ex_lp                  ; zoom mode (d1=9): exact path
        move.l  a0,-(a7)
        lea     RECIP_Z_TBL.l,a0
.lut_lp:
        move.l  (a1)+,d3
        move.l  (a1)+,d4
        swap    d4
        move.l  (a1)+,d5
        cmpi.w  #1,d4
        blt.w   .lut_behind
        moveq   #-1,d6
        move.w  d6,(a2)+
        moveq   #0,d0
        cmpi.w  #257,d4
        bcs.s   .lut_fb
        cmpi.w  #16383,d4
        bhi.s   .lut_fb
        add.w   d4,d4
        move.w  0(a0,d4.w),d2           ; recip
        cmpi.w  #1024,d4                ; d4 doubled => 512*2 = 1024
        bhi.s   .lut_hi
        ; mid: 257..512 (2^23 / z)
        tst.l   d3
        beq.s   .lm_x
        swap    d3
        muls.w  d2,d3
        add.l   d3,d3
        swap    d3
        ext.l   d3
.lm_x:  move.l  d3,(a2)+
        tst.l   d5
        beq.s   .lm_y
        swap    d5
        muls.w  d2,d5
        add.l   d5,d5
        swap    d5
        ext.l   d5
        neg.l   d5
.lm_y:  move.l  d5,(a2)+
        move.w  d0,(a2)+
        dbra    d7,.lut_lp
        movea.l (a7)+,a0
        rts
.lut_hi:
        ; hi: 513..16383 (2^24 / z)
        tst.l   d3
        beq.s   .lh_x
        swap    d3
        muls.w  d2,d3
        swap    d3
        ext.l   d3
.lh_x:  move.l  d3,(a2)+
        tst.l   d5
        beq.s   .lh_y
        swap    d5
        muls.w  d2,d5
        swap    d5
        ext.l   d5
        neg.l   d5
.lh_y:  move.l  d5,(a2)+
        move.w  d0,(a2)+
        dbra    d7,.lut_lp
        movea.l (a7)+,a0
        rts
.lut_fb:
        ; exact fallback for z < 257 or z > 16383
        tst.l   d3
        beq.s   .lf_x
        move.l  d3,d2
        asr.l   d1,d3
        divs.w  d4,d3
        bvc.s   .lf_xe
        addq.w  #1,d0
        move.l  d2,d3
        swap    d3
        ext.l   d3
        divs.w  d4,d3
        swap    d3
        clr.w   d3
        asr.l   d1,d3
        bra.s   .lf_x
.lf_xe: ext.l   d3
.lf_x:  move.l  d3,(a2)+
        tst.l   d5
        beq.s   .lf_y
        move.l  d5,d2
        asr.l   d1,d5
        divs.w  d4,d5
        bvc.s   .lf_ye
        addq.w  #1,d0
        move.l  d2,d5
        swap    d5
        ext.l   d5
        divs.w  d4,d5
        swap    d5
        clr.w   d5
        asr.l   d1,d5
        bra.s   .lf_yn
.lf_ye: ext.l   d5
.lf_yn: neg.l   d5
.lf_y:  move.l  d5,(a2)+
        move.w  d0,(a2)+
        dbra    d7,.lut_lp
        movea.l (a7)+,a0
        rts
.lut_behind:
        clr.w   (a2)
        lea     12(a2),a2
        dbra    d7,.lut_lp
        movea.l (a7)+,a0
        rts

; ===========================================================================
; 8. Optional STE Blitter Sky Clear ($02051a) — 8 MHz STE ONLY
;    Solid 4-plane colors from $00cca2; chunked <= 8-row HOG bursts (<=2,560 cyc)
;    to stay safely below the 0.5 ms IKBD ACIA overrun limit!
; ===========================================================================
fn_sky_clear:
        tst.w   cfg_sky_grad
        beq.s   .stock_or_blt
        jmp     F19UI_BASE+$1c.l
.stock_or_blt:
        tst.w   hw_blt_ok
        bne.s   .use_blt
        ; Fallback: execute original header & jump into movem.l unroll at $02052e
        move.w  #$00c8,d7
        sub.w   d0,d7
        lsl.w   #4,d7
        movea.l $dad2.l,a6
        mulu.w  #$a0,d0
        adda.w  d0,a6
        jmp     $02052e.l

.use_blt:
        ; d0 = number of rows (1..200); fills rows 0..d0-1 of buffer $dad2
        tst.w   d0
        ble.s   .done
        move.w  d0,d7                   ; remaining rows
        movea.l $dad2.l,a6
        move.w  $233c4.l,d1             ; sky color index (0..15)
        lsl.w   #3,d1
        lea     F23_SKY_TBL.l,a0
        adda.w  d1,a0
        move.l  (a0)+,d2                ; plane0.w | plane1.w
        move.l  (a0)+,d3                ; plane2.w | plane3.w

        ; Common blitter setup (no source read, HOP=0)
        move.w  #-1,HW_BLT_ENDM1.w
        move.w  #-1,HW_BLT_ENDM2.w
        move.w  #-1,HW_BLT_ENDM3.w
        move.b  #0,HW_BLT_HOP.w

        ; Super-fast path for color 0 (night sky: all 4 planes == 0 -> single XINC=2 pass!)
        move.l  d2,d4
        or.l    d3,d4
        bne.s   .col_nonzero

        move.w  #2,HW_BLT_DXINC.w
        move.w  #2,HW_BLT_DYINC.w
        move.b  #0,HW_BLT_OP.w          ; fill 0
        move.l  a6,HW_BLT_DST.w
.c0_lp:
        moveq   #8,d1
        cmp.w   d1,d7
        bge.s   .c0_go
        move.w  d7,d1
.c0_go:
        move.w  #80,HW_BLT_XCNT.w
        move.w  d1,HW_BLT_YCNT.w
        move.b  #$c0,HW_BLT_CTRL.w      ; HOG burst: <= 640 words = ~2,560 cyc (<0.5 ms)
        sub.w   d1,d7
        bgt.s   .c0_lp
.done:  rts

.col_nonzero:
        ; 4 single-plane passes (XINC=8, YINC=8, XCNT=20) per 8-row chunk
        move.w  #8,HW_BLT_DXINC.w
        move.w  #8,HW_BLT_DYINC.w
.cn_chunk:
        moveq   #8,d1
        cmp.w   d1,d7
        bge.s   .cn_go
        move.w  d7,d1
.cn_go:
        ; plane 0 (upper word of d2)
        swap    d2
        moveq   #0,d0
        tst.w   d2
        beq.s   .p0
        moveq   #15,d0
.p0:    move.b  d0,HW_BLT_OP.w
        move.l  a6,HW_BLT_DST.w
        move.w  #20,HW_BLT_XCNT.w
        move.w  d1,HW_BLT_YCNT.w
        move.b  #$c0,HW_BLT_CTRL.w
        ; plane 1 (lower word of d2)
        swap    d2
        moveq   #0,d0
        tst.w   d2
        beq.s   .p1
        moveq   #15,d0
.p1:    move.b  d0,HW_BLT_OP.w
        lea     2(a6),a0
        move.l  a0,HW_BLT_DST.w
        move.w  #20,HW_BLT_XCNT.w
        move.w  d1,HW_BLT_YCNT.w
        move.b  #$c0,HW_BLT_CTRL.w
        ; plane 2 (upper word of d3)
        swap    d3
        moveq   #0,d0
        tst.w   d3
        beq.s   .p2
        moveq   #15,d0
.p2:    move.b  d0,HW_BLT_OP.w
        lea     4(a6),a0
        move.l  a0,HW_BLT_DST.w
        move.w  #20,HW_BLT_XCNT.w
        move.w  d1,HW_BLT_YCNT.w
        move.b  #$c0,HW_BLT_CTRL.w
        ; plane 3 (lower word of d3)
        swap    d3
        moveq   #0,d0
        tst.w   d3
        beq.s   .p3
        moveq   #15,d0
.p3:    move.b  d0,HW_BLT_OP.w
        lea     6(a6),a0
        move.l  a0,HW_BLT_DST.w
        move.w  #20,HW_BLT_XCNT.w
        move.w  d1,HW_BLT_YCNT.w
        move.b  #$c0,HW_BLT_CTRL.w

        move.w  d1,d0
        mulu.w  #$a0,d0
        adda.w  d0,a6
        sub.w   d1,d7
        bgt.w   .cn_chunk
        rts

; ===========================================================================
; 9. Unified Fast Edge Scan-Conversion ($0248c8..$024bef) — 100% bit-exact
;    Inlines EDGE_DIV_A/B (a0=EDGE_RECIP_TBL cached for whole poly) and uses
;    4x-unrolled split-16-bit sub.w/subx.w & add.w/addx.w stepping loops.
; ===========================================================================
EDGE_DIV_A_INL macro
        cmpi.w  #200,d6
        bhi.s   .eda_s\@
        cmpi.w  #320,d5
        bhi.s   .eda_s\@
        move.w  d6,d0
        add.w   d0,d0
        add.w   d0,d0
        move.w  2(a0,d0.w),d4
        mulu.w  d5,d4
        clr.w   d4
        swap    d4
        move.w  0(a0,d0.w),d0
        mulu.w  d5,d0
        add.l   d0,d4
        bra.s   .eda_e\@
.eda_s\@:
        bsr.w   fn_edge_div_a
.eda_e\@:
        endm

EDGE_DIV_B_INL macro
        cmpi.w  #1,d6
        beq.s   .edb_1\@
        cmpi.w  #200,d6
        bhi.s   .edb_s\@
        cmpi.w  #320,d5
        bhi.s   .edb_s\@
        move.w  d6,d0
        add.w   d0,d0
        add.w   d0,d0
        move.w  2(a0,d0.w),d4
        mulu.w  d5,d4
        clr.w   d4
        swap    d4
        move.w  0(a0,d0.w),d0
        mulu.w  d5,d0
        add.l   d0,d4
        bra.s   .edb_e\@
.edb_1\@:
        move.w  d5,d4
        swap    d4
        clr.w   d4
        bra.s   .edb_e\@
.edb_s\@:
        bsr.w   fn_edge_div_b
.edb_e\@:
        endm

EDGE_STEP_SUB macro
        subq.w  #1,d6
        moveq   #3,d0
        and.w   d6,d0
        lsr.w   #2,d6
        add.w   d0,d0
        jmp     .ess_j\@(pc,d0.w)
.ess_j\@:
        bra.s   .ess3\@
        bra.s   .ess2\@
        bra.s   .ess1\@
.ess0\@:
        sub.w   d4,d3
        subx.w  d5,d1
        move.w  d1,(a2)+
.ess1\@:
        sub.w   d4,d3
        subx.w  d5,d1
        move.w  d1,(a2)+
.ess2\@:
        sub.w   d4,d3
        subx.w  d5,d1
        move.w  d1,(a2)+
.ess3\@:
        sub.w   d4,d3
        subx.w  d5,d1
        move.w  d1,(a2)+
        dbra    d6,.ess0\@
        endm

EDGE_STEP_ADD macro
        subq.w  #1,d6
        moveq   #3,d0
        and.w   d6,d0
        lsr.w   #2,d6
        add.w   d0,d0
        jmp     .esa_j\@(pc,d0.w)
.esa_j\@:
        bra.s   .esa3\@
        bra.s   .esa2\@
        bra.s   .esa1\@
.esa0\@:
        add.w   d4,d3
        addx.w  d5,d1
        move.w  d1,(a2)+
.esa1\@:
        add.w   d4,d3
        addx.w  d5,d1
        move.w  d1,(a2)+
.esa2\@:
        add.w   d4,d3
        addx.w  d5,d1
        move.w  d1,(a2)+
.esa3\@:
        add.w   d4,d3
        addx.w  d5,d1
        move.w  d1,(a2)+
        dbra    d6,.esa0\@
        endm

fn_edge_scan:
        move.l  a4,-(a7)                ; save top vertex ptr for right edge
        lea     EDGE_RECIP_TBL.l,a0     ; cached for entire polygon
        lea     F23_SPAN_L.l,a2
.es_l_skip0:
        movea.l a4,a3
        move.w  (a3),d2
        lea     -4(a4),a4
        cmpa.l  a4,a5
        ble.s   .es_l_nw0
        movea.l a6,a4
.es_l_nw0:
        move.w  2(a4),d6
        sub.w   2(a3),d6
        beq.s   .es_l_skip0
.es_l_go:
        sub.w   d6,d7
        move.w  (a4),d5
        sub.w   d2,d5
        bpl.w   .es_l_pos
        neg.w   d5
        cmp.w   d5,d6
        blt.w   .es_ln_b
        beq.s   .es_ln_eq
        ; left neg A: d6 > d5 > 0
        EDGE_DIV_A_INL
        move.w  d2,d1
        move.w  #$8000,d3
        moveq   #0,d5
        add.w   d4,d3
        addx.w  d5,d1
        EDGE_STEP_SUB
        bra.w   .es_ln_next
.es_ln_eq:
        move.w  d2,d1
        addq.w  #1,d1
        moveq   #0,d3
        moveq   #1,d5
        moveq   #0,d4
        EDGE_STEP_SUB
        bra.w   .es_ln_next
.es_ln_b:
        EDGE_DIV_B_INL
        moveq   #0,d3
        move.w  d2,d3
        swap    d3
        move.l  d4,d0
        lsr.l   #1,d0
        sub.l   d0,d3
        swap    d3
        move.w  d3,d1
        move.w  d1,(a2)+
        swap    d3
        swap    d4
        move.w  d4,d5
        swap    d4
        subq.w  #1,d6
        beq.s   .es_ln_next
        EDGE_STEP_SUB
.es_ln_next:
        movea.l a4,a3
        move.w  (a3),d2
        lea     -4(a4),a4
        cmpa.l  a4,a5
        ble.s   .es_ln_nw
        movea.l a6,a4
.es_ln_nw:
        move.w  2(a4),d6
        sub.w   2(a3),d6
        cmpi.w  #0,d7
        ble.w   .es_l_done
        tst.w   d6
        bmi.w   .es_pop_rts
        beq.s   .es_ln_next
        bra.w   .es_l_go

.es_pop_rts:
        addq.l  #4,a7
        rts

.es_l_pos:
        bne.s   .es_lp_nz
        subq.w  #1,d6
.es_lv: move.w  d2,(a2)+
        dbra    d6,.es_lv
        bra.s   .es_ln_next
.es_lp_nz:
        cmp.w   d5,d6
        bgt.s   .es_lp_a
        bne.w   .es_lp_b
        ; left pos eq
        move.w  d2,d1
        subq.w  #1,d1
        moveq   #0,d3
        moveq   #1,d5
        moveq   #0,d4
        EDGE_STEP_ADD
        bra.s   .es_lp_next
.es_lp_a:
        EDGE_DIV_A_INL
        move.w  d2,d1
        move.w  #$8000,d3
        moveq   #0,d5
        sub.w   d4,d3
        subx.w  d5,d1
        EDGE_STEP_ADD
.es_lp_next:
        movea.l a4,a3
        move.w  (a3),d2
        lea     -4(a4),a4
        cmpa.l  a4,a5
        ble.s   .es_lp_nw
        movea.l a6,a4
.es_lp_nw:
        move.w  2(a4),d6
        sub.w   2(a3),d6
        cmpi.w  #0,d7
        ble.w   .es_l_done
        tst.w   d6
        bmi.w   .es_pop_rts
        beq.s   .es_lp_next
        sub.w   d6,d7
        move.w  (a4),d5
        sub.w   d2,d5
        bra.w   .es_lp_nz
.es_lp_b:
        move.w  d2,(a2)+
.es_lpb_div:
        EDGE_DIV_B_INL
        moveq   #0,d3
        move.w  d2,d3
        swap    d3
        move.l  d4,d0
        lsr.l   #1,d0
        add.l   d0,d3
        swap    d3
        move.w  d3,d1
        move.w  d1,(a2)+
        swap    d3
        swap    d4
        move.w  d4,d5
        swap    d4
        subq.w  #1,d6
        beq.s   .es_lpb_next
        EDGE_STEP_ADD
.es_lpb_next:
        cmpi.w  #0,d7
        ble.s   .es_right
.es_lpb_sk:
        movea.l a4,a3
        move.w  (a3),d2
        lea     -4(a4),a4
        cmpa.l  a4,a5
        ble.s   .es_lpb_nw
        movea.l a6,a4
.es_lpb_nw:
        move.w  2(a4),d6
        sub.w   2(a3),d6
        beq.s   .es_lpb_sk
        bmi.w   .es_pop_rts
        sub.w   d6,d7
        move.w  (a4),d5
        sub.w   d2,d5
        bra.w   .es_lpb_div

.es_l_done:
        move.w  d2,(a2)+
.es_right:
        movea.l (a7)+,a4                ; restore top vertex ptr
        lea     F23_SPAN_R.l,a2
        move.l  d7,d2
        swap    d2
        move.w  d2,d7                   ; move right height into d7.lo; keep d7.hi!
.es_r_skip0:
        movea.l a4,a3
        move.w  (a3),d2
        lea     4(a4),a4
        cmpa.l  a4,a6
        bge.s   .es_r_nw0
        movea.l a5,a4
.es_r_nw0:
        move.w  2(a4),d6
        sub.w   2(a3),d6
        beq.s   .es_r_skip0
.es_r_go:
        sub.w   d6,d7
        move.w  (a4),d5
        sub.w   d2,d5
        ble.w   .es_r_np
        cmp.w   d5,d6
        blt.w   .es_rp_b
        beq.s   .es_rp_eq
        ; right pos A: d6 > d5 > 0
        EDGE_DIV_A_INL
        move.w  d2,d1
        move.w  #$8000,d3
        moveq   #0,d5
        sub.w   d4,d3
        subx.w  d5,d1
        EDGE_STEP_ADD
        bra.w   .es_rp_next
.es_rp_eq:
        move.w  d2,d1
        subq.w  #1,d1
        moveq   #0,d3
        moveq   #1,d5
        moveq   #0,d4
        EDGE_STEP_ADD
        bra.w   .es_rp_next
.es_rp_b:
        EDGE_DIV_B_INL
        moveq   #0,d3
        move.w  d2,d3
        swap    d3
        move.l  d4,d0
        lsr.l   #1,d0
        add.l   d0,d3
        swap    d3
        move.w  d3,d1
        move.w  d1,(a2)+
        swap    d3
        swap    d4
        move.w  d4,d5
        swap    d4
        subq.w  #1,d6
        beq.s   .es_rp_next
        EDGE_STEP_ADD
.es_rp_next:
        movea.l a4,a3
        move.w  (a3),d2
        lea     4(a4),a4
        cmpa.l  a4,a6
        bge.s   .es_rp_nw
        movea.l a5,a4
.es_rp_nw:
        move.w  2(a4),d6
        sub.w   2(a3),d6
        cmpi.w  #0,d7
        ble.w   .es_r_done
        tst.w   d6
        bmi.w   .es_rts
        beq.s   .es_rp_next
        bra.w   .es_r_go

.es_rts:
        rts

.es_r_np:
        bne.s   .es_rn_nz
        subq.w  #1,d6
.es_rv: move.w  d2,(a2)+
        dbra    d6,.es_rv
        bra.s   .es_rp_next
.es_rn_nz:
        neg.w   d5
        cmp.w   d5,d6
        bgt.s   .es_rn_a
        bne.w   .es_rn_b
        ; right neg eq
        move.w  d2,d1
        addq.w  #1,d1
        moveq   #0,d3
        moveq   #1,d5
        moveq   #0,d4
        EDGE_STEP_SUB
        bra.s   .es_rn_next
.es_rn_a:
        EDGE_DIV_A_INL
        move.w  d2,d1
        move.w  #$8000,d3
        moveq   #0,d5
        add.w   d4,d3
        addx.w  d5,d1
        EDGE_STEP_SUB
.es_rn_next:
        movea.l a4,a3
        move.w  (a3),d2
        lea     4(a4),a4
        cmpa.l  a4,a6
        bge.s   .es_rn_nw
        movea.l a5,a4
.es_rn_nw:
        move.w  2(a4),d6
        sub.w   2(a3),d6
        cmpi.w  #0,d7
        ble.w   .es_r_done
        tst.w   d6
        bmi.w   .es_rts
        beq.s   .es_rn_next
        sub.w   d6,d7
        move.w  (a4),d5
        sub.w   d2,d5
        bra.w   .es_rn_nz
.es_rn_b:
        move.w  d2,(a2)+
.es_rnb_div:
        EDGE_DIV_B_INL
        moveq   #0,d3
        move.w  d2,d3
        swap    d3
        move.l  d4,d0
        lsr.l   #1,d0
        sub.l   d0,d3
        swap    d3
        move.w  d3,d1
        move.w  d1,(a2)+
        swap    d3
        swap    d4
        move.w  d4,d5
        swap    d4
        subq.w  #1,d6
        beq.s   .es_rnb_next
        EDGE_STEP_SUB
.es_rnb_next:
        cmpi.w  #0,d7
        ble.w   fn_span_fill
.es_rnb_sk:
        movea.l a4,a3
        move.w  (a3),d2
        lea     4(a4),a4
        cmpa.l  a4,a6
        bge.s   .es_rnb_nw
        movea.l a5,a4
.es_rnb_nw:
        move.w  2(a4),d6
        sub.w   2(a3),d6
        beq.s   .es_rnb_sk
        bmi.w   .es_rts
        sub.w   d6,d7
        move.w  (a4),d5
        sub.w   d2,d5
        neg.w   d5
        bra.w   .es_rnb_div

.es_r_done:
        move.w  d2,(a2)+
        bra.w   fn_span_fill

; ===========================================================================
; 10. Milestone 5: Campaign Dispatchers (hw_cam_ok-guarded; 1 MB falls back cleanly)
;     (AI RCS hook + 12 x $2402 stubs live at $0c3cf8 right after the AC table!)
; ===========================================================================
cam_theater_menu:
        tst.w   hw_cam_ok
        beq.s   .tm_st
        jmp     $0d9048.l
.tm_st: move.w  #$0096,d0
        move.w  #$0090,d1
        move.w  #$0104,d2
        move.w  #$00c7,d3
        moveq   #15,d4
        jsr     $00dc9c.l
        lea     $029d32.l,a2
        jmp     $00e1da.l

cam_theater_hit:
        tst.w   hw_cam_ok
        beq.s   .th_st
        jmp     $0d904c.l
.th_st: lea     $029d6c.l,a0
        rts

cam_theater_desc:
        move.w  $00daf8.l,d0
        tst.w   hw_cam_ok
        beq.s   .td_st
        jmp     $0d9050.l
.td_st: lea     $029d8e.l,a2
        add.w   d0,d0
        add.w   d0,d0
        movea.l 0(a2,d0.w),a2
        rts

cam_thumb_blit:
        cmpi.w  #4,d0
        blt.s   .tb_st
        tst.w   hw_cam_ok
        beq.s   .tb_st
        jmp     $0d9040.l
.tb_st: mulu.w  #$1104,d0
        lea     $03e9f0.l,a0
        jmp     $0200f0.l

cam_brief_map:
        move.w  $2072.w,d0
        cmpi.w  #4,d0
        blt.s   .bm_st
        tst.w   hw_cam_ok
        beq.s   .bm_st
        movea.l $dad2.l,a1
        jmp     $0d903c.l
.bm_st: lea     $022d26.l,a0
cam_map_go:
        add.w   d0,d0
        add.w   d0,d0
        movea.l 0(a0,d0.w),a0
        movea.l $dad2.l,a1
        moveq   #-1,d0
        jmp     $00bcd0.l

cam_debr_map:
        move.w  $2072.w,d0
        cmpi.w  #4,d0
        blt.s   .dm_st
        tst.w   hw_cam_ok
        beq.s   .dm_st
        movea.l $dad2.l,a1
        jmp     $0d903c.l
.dm_st: lea     $016748.l,a0
        bra.s   cam_map_go

cam_world_sec:
        move.w  $2072.w,d0
        tst.w   hw_cam_ok
        beq.s   .ws_st
        jmp     $0d9054.l
.ws_st: add.w   d0,d0
        add.w   d0,d0
        lea     $0231f2.l,a4
        lea     0(a4,d0.w),a4
        rts

cam_risk_tbl:
        tst.w   hw_cam_ok
        beq.s   .rk_st
        jmp     $0d9058.l
.rk_st: lea     $0201ac.l,a0
        rts

cam_mult_tbl:
        tst.w   hw_cam_ok
        beq.s   .mt_st
        jmp     $0d905c.l
.mt_st: lea     $015da0.l,a1
        rts

cam_onc_tbl:
        add.w   d2,d2
        add.w   d2,d2
        tst.w   hw_cam_ok
        beq.s   .on_st
        jsr     $0d9060.l
        move.l  0(a0,d2.w),(a1)
        jsr     $0d9068.l
        adda.w  d2,a1
        rts
.on_st: lea     $02437e.l,a0
        move.l  0(a0,d2.w),(a1)
        lea     $02438e.l,a1
        adda.w  d2,a1
        rts

cam_mission_a5:
        tst.w   hw_cam_ok
        beq.s   .ma5_st
        jsr     $0d9064.l
        move.w  d4,d0
        rts
.ma5_st: lea    $2d92.w,a5
        move.w  d4,d0
        rts

cam_mission_a6:
        tst.w   hw_cam_ok
        beq.s   .ma6_st
        move.l  a5,-(a7)
        jsr     $0d9064.l
        movea.l a5,a6
        movea.l (a7)+,a5
        move.w  d0,$3134.w
        rts
.ma6_st: lea    $2d92.w,a6
        move.w  d0,$3134.w
        rts

cam_mission_cmp:
        addq.w  #1,d4
        tst.w   hw_cam_ok
        beq.s   .mc_st
        cmpi.w  #82,d4
        rts
.mc_st: cmpi.w  #56,d4
        rts

cam_brief_str:
        tst.w   hw_cam_ok
        beq.s   .bs_st
        addq.l  #4,a7
        jmp     $0d9044.l
.bs_st: lea     $042dfc.l,a2
        rts
