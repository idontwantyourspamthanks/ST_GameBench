; ============================================================================
; Flood 030 — Milestones 2 & 3: Unified 256-Color Engine (TT Low + Falcon VIDEL)
;   - TT030     : TT Low 320x480x256 (EsetShift $0700), 200->400 doubled @ y=40
;   - Falcon 030: VIDEL 320x200x256 (Vsetmode $0023 RGB / $0113 VGA)
;   - Both share exact 8-interleaved-word-bitplane format (16 B/col, 320 B/line)
;   - Restored Amiga art from AM_GFX.BIN:
;       * BIG_PIC.  (8-frame 32-color animated Quiffy face intro, skippable)
;       * TITLE.SC  (32-color full title screen + native interactive menu box)
;       * TEMPFILE  (16-color High-Score backdrop)
;       * END_SCRE  (16-color road backdrop + 8-frame steamroller squish ending)
;   - Enhanced 256-color gameplay:
;       * Atmospheric cavern depth gradient (Bank 2 = 32..47)
;       * 0.5x parallax cavern pillar silhouettes (Bank 4 = 64..79)
;       * True translucent tinted water overlay (Bank 3 = 48..63)
;       * Live splash / jump-dust / sparkle particles (Bank 5 = 80..95)
; ============================================================================

; AM_GFX.BIN header offsets (big-endian)
FGX_OFF_TITLE_PAL   equ     4
FGX_OFF_TITLE_GFX   equ     8
FGX_OFF_HSS_PAL     equ     12
FGX_OFF_HSS_GFX     equ     16
FGX_OFF_BIG_FRAMES  equ     20
FGX_N_BIG_FRAMES    equ     24
FGX_OFF_END_BG      equ     28
FGX_OFF_END_STRIPS  equ     32
FGX_N_END_STRIPS    equ     36
FGX_OFF_GAME_PALS   equ     40
FGX_OFF_END_PAL     equ     48          ; 16w = 32B true Amiga END_SCREEN palette (RUN_PROG+$cf28)
FGX_OFF_BIG_PAL     equ     52          ; 32w = 64B true Amiga BIG_PIC. palette (RUN_PROG+$20de)
FGX_OFF_AIR_MASKS   equ     56          ; 3x256x16w = 24,576B morphological open-air masks
FGX_OFF_GRAD18      equ     60          ; 3x64 longs = 768B true 18-bit Falcon VIDEL gradients

V256_STRIDE         equ     320         ; 20 word-cols x 16 B/col (8 bitplanes)
V256_TT_YOFF        equ     40*320      ; center 400 lines inside 320x480 TT Low
V256_MAX_PARTS      equ     32
P6_MAX_DIRTY        equ     256

; Falcon VIDEL mode constants
FALC_RGB_256        equ     $0023       ; PAL | COL40 | BPS8 = 320x200x256
FALC_VGA_256        equ     $0113       ; VERTFLAG | VGA | COL40 | BPS8 = 320x200x256

; ----------------------------------------------------------------------------
; gfx256_init — Load AM_GFX.BIN, allocate 8-plane ST-RAM buffers, enter 256c!
; Safe: if anything fails, clears has_256 and returns cleanly to ST-Low mode.
; ----------------------------------------------------------------------------
gfx256_init:
        clr.b   has_256
        clr.b   v256_title_mode
        clr.b   v256_game_mode
        clr.b   v256_hss_mode
        clr.b   v256_front_idx
        clr.b   v256_pal_dirty
        clr.b   v256_intro_done
        clr.b   v256_ending_req
        clr.b   v256_cur_tset
        clr.b   v256_tt_scanlines
        clr.b   v256_p4_dirty_0
        clr.b   v256_p4_dirty_1
        clr.w   p6_cnt_0
        clr.w   p6_cnt_1
        clr.l   gfx_buf_ptr
        clr.l   v256_buf0
        clr.l   v256_buf1
        clr.l   bg_air_cache
        clr.l   cur_air_buf
        clr.l   tt_lin_buf

        ; Require either TT030 or Falcon 030
        tst.b   is_tt
        bne.s   .g256_ok_mch
        tst.b   is_falcon
        beq.w   .g256_fail
.g256_ok_mch:

        ; Build 256-entry byte->doubled-word table (for BIG_PIC. 160x96 -> 320x192)
        lea     dup_byte_tbl(pc), a0
        moveq   #0, d0
.dup_lp:
        moveq   #0, d1
        moveq   #7, d2
.dup_b:
        btst    d2, d0
        beq.s   .dup_z
        move.w  d2, d3
        add.w   d3, d3
        bset    d3, d1
        addq.w  #1, d3
        bset    d3, d1
.dup_z:
        dbra    d2, .dup_b
        move.w  d1, (a0)+
        addq.w  #1, d0
        cmp.w   #256, d0
        blt.s   .dup_lp

        ; Allocate AM_GFX.BIN buffer (327,680 B) in TT-RAM preferred (ST-RAM fallback)
        move.l  #327680, d0
        bsr.w   alloc_fast_ram
        ble.w   .g256_fail
        move.l  d0, gfx_buf_ptr
        move.l  d0, diag_gfx_buf

        ; Load AM_GFX.BIN
        lea     fn_am_gfx(pc), a0
        move.l  gfx_buf_ptr(pc), a1
        move.l  #327680, d0
        bsr.w   load_file
        tst.l   d0
        ble.w   .g256_fail

        ; Verify magic "FGX1"
        move.l  gfx_buf_ptr(pc), a0
        cmp.l   #'FGX1', (a0)
        bne.w   .g256_fail

        ; Allocate morphological open-air caches:
        ;   bg_air_cache (192x21w = 8,064 B): MUST be ST-RAM on Falcon Blitter!
        move.l  #8064, d0
        tst.b   has_blitter
        beq.s   .g256_air_fast
        bsr.w   alloc_st_ram
        bra.s   .g256_air_chk
.g256_air_fast:
        bsr.w   alloc_fast_ram
.g256_air_chk:
        ble.w   .g256_fail
        move.l  d0, bg_air_cache
        move.l  #7680, d0               ; cur_air_buf:  192 x 20 words = 7,680 B
        bsr.w   alloc_fast_ram
        ble.w   .g256_fail
        move.l  d0, cur_air_buf

        ; On TT030, allocate 32 KB TT-RAM linear scratch buffer for fast rendering
        tst.b   is_tt
        beq.s   .g256_no_ttlin
        move.l  #32000, d0
        bsr.w   alloc_fast_ram
        ble.s   .g256_no_ttlin
        move.l  d0, tt_lin_buf
.g256_no_ttlin:

        ; Allocate 2x 256-byte-aligned 8-bitplane ST-RAM display buffers
        move.l  #77056, d2              ; Falcon: 320x240x8 = 76,800 B + align (covers VGA 240-line mode cleanly!)
        tst.b   is_tt
        beq.s   .g256_sz_ok
        move.l  #153856, d2             ; TT030 : 320x480x8 = 153,600 B + align
.g256_sz_ok:
        move.l  d2, d0
        bsr.w   alloc_st_ram
        ble.w   .g256_fail
        addi.l  #255, d0
        andi.l  #$ffffff00, d0
        move.l  d0, v256_buf0
        move.l  d0, diag_v256_buf0

        move.l  d2, d0
        bsr.w   alloc_st_ram
        ble.w   .g256_fail
        addi.l  #255, d0
        andi.l  #$ffffff00, d0
        move.l  d0, v256_buf1

        ; Clear both 8-plane framebuffers to black
        move.l  v256_buf0(pc), a0
        bsr.w   .g256_clr_buf
        move.l  v256_buf1(pc), a0
        bsr.w   .g256_clr_buf

        ; Clear particle array
        lea     part_arr(pc), a0
        move.w  #V256_MAX_PARTS*2-1, d0
.clr_p: clr.l   (a0)+
        dbra    d0, .clr_p

        ; Allocate two dedicated 256B-aligned 32KB ST-RAM buffers for Flood's 4-plane
        ; frontbuf/backbuf (never collide with 8-plane v256_buf0/1 and never zero!)
        move.l  #32256, d0
        bsr.w   alloc_st_ram
        ble.w   .g256_fail
        addi.l  #255, d0
        andi.l  #$ffffff00, d0
        move.l  d0, saved_st_fb
        move.l  #32256, d0
        bsr.w   alloc_st_ram
        ble.w   .g256_fail
        addi.l  #255, d0
        andi.l  #$ffffff00, d0
        move.l  d0, saved_st_bb

        ; Save original TOS Physbase/Logbase so gfx256_exit restores Desktop screen safely!
        move.w  #2, -(a7)               ; XBIOS Physbase()
        trap    #14
        addq.l  #2, a7
        move.l  d0, orig_phys
        move.w  #3, -(a7)               ; XBIOS Logbase()
        trap    #14
        addq.l  #2, a7
        move.l  d0, orig_log

        ; Switch hardware video mode to 256 colors!
        tst.b   is_falcon
        beq.s   .g256_enter_tt

        ; --- Falcon 030: XBIOS VgetMonitor (89) + Vsetmode (88) + Setscreen (5) ---
        move.w  #89, -(a7)              ; VgetMonitor()
        trap    #14
        addq.l  #2, a7
        move.w  d0, d3                  ; d3 = monitor (2 = VGA, else RGB/TV)

        move.w  #-1, -(a7)              ; Vsetmode(-1) -> query current mode
        move.w  #88, -(a7)
        trap    #14
        addq.l  #4, a7
        move.w  d0, orig_vmode

        move.w  #FALC_RGB_256, d4
        cmp.w   #2, d3
        bne.s   .g256_falc_go
        move.w  #FALC_VGA_256, d4
.g256_falc_go:
        move.w  d4, -(a7)               ; modecode
        move.w  #3, -(a7)               ; rez = 3 (Falcon extended mode)
        move.l  v256_buf0(pc), -(a7)    ; phys
        move.l  v256_buf0(pc), -(a7)    ; log
        move.w  #5, -(a7)               ; XBIOS Setscreen / VsetScreen
        trap    #14
        lea     14(a7), a7
        ; Snapshot Falcon 256c VIDEL regs so F8 toggles atomically with ZERO TRAP #14!
        move.w  $ffff8266.w, falc_256_8266
        move.w  $ffff8210.w, falc_256_8210
        ; Restore Flood's dedicated 4-plane ST-Low buffers (NEVER let Flood draw onto v256_buf0!)
        bsr.w   gfx256_protect_st_bufs
        bra.s   .g256_ready

.g256_enter_tt:
        ; --- TT030: XBIOS EgetShift (81) + EsetShift (80) = $0700 (TT Low 320x480x256) ---
        move.w  #81, -(a7)
        trap    #14
        addq.l  #2, a7
        move.w  d0, orig_eshift

        move.w  #$0700, -(a7)           ; TT Low 320x480x256
        move.w  #80, -(a7)
        trap    #14
        addq.l  #4, a7
        move.l  v256_buf0(pc), d0
        bsr.w   set_hw_vbase

.g256_ready:
        st.b    has_256
        bset.b  #0, diag_flags+2        ; bit 8 = has_256 active!
        bsr.w   cache_flush_030
.g256_fail:
        rts

.g256_clr_buf:
        move.l  #19199, d0              ; 76,800 B (19,200 longs) — covers Falcon VGA 320x240x8 cleanly!
        tst.b   is_tt
        beq.s   .clrb_lp
        move.l  #38399, d0              ; 153,600 B (38,400 longs)
.clrb_lp:
        clr.l   (a0)+
        subq.l  #1, d0
        bpl.s   .clrb_lp
        rts

; ----------------------------------------------------------------------------
; gfx256_exit — Cleanly restore original TT/Falcon video mode
; ----------------------------------------------------------------------------
; ----------------------------------------------------------------------------
; gfx256_reenter — Re-enable 256-color mode after F8 toggled back from ST-Low!
; ----------------------------------------------------------------------------
gfx256_reenter:
        tst.l   gfx_buf_ptr
        beq.s   .g256r_ret
        tst.b   has_256
        bne.s   .g256r_ret
        tst.b   is_falcon
        beq.s   .g256r_tt
        ; Direct atomic Falcon VIDEL restore to 256c (zero TRAP #14 inside game loop!)
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.w  falc_256_8266(pc), $ffff8266.w
        move.w  falc_256_8210(pc), $ffff8210.w
        move.w  (a7)+, sr
        move.l  v256_buf0(pc), d0
        bsr.w   set_hw_vbase
        bsr.w   gfx256_protect_st_bufs
        bra.s   .g256r_on
.g256r_tt:
        ; Direct hardware TT Low ($0700) — zero XBIOS/TRAP #14 dependency inside game loop!
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.w  #$0700, $ffff8262.w
        move.w  (a7)+, sr
        move.l  v256_buf0(pc), d0
        bsr.w   set_hw_vbase
.g256r_on:
        st.b    has_256
        clr.b   v256_user_off
        clr.b   v256_game_mode          ; force 128-color palette reload + clean HUD/p4
        clr.b   lin_pending_swap
        bset.b  #0, diag_flags+2
        bsr.w   gfx256_update_game_pal
        bsr.w   gfx256_clear_hud_hi_planes
.g256r_ret:
        rts

; ----------------------------------------------------------------------------
; gfx256_soft_exit_to_stlow — F8 toggle: switch cleanly to fast 320x200x16 ST-Low
;   without losing gfx_buf_ptr or v256_buf0/1 so F8 can toggle straight back!
; ----------------------------------------------------------------------------
gfx256_soft_exit_to_stlow:
        tst.b   has_256
        beq.w   .gse_ret
        clr.b   has_256
        st.b    v256_user_off
        clr.b   v256_title_mode
        clr.b   v256_game_mode
        clr.b   v256_hss_mode
        clr.b   lin_pending_swap
        bclr.b  #0, diag_flags+2
        tst.b   is_falcon
        beq.s   .gse_tt
        ; Direct atomic Falcon VIDEL switch to ST-Low (keeps sync/VGA timing intact!)
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        clr.w   $ffff8266.w             ; clear SPSHIFT (ST palette mode)
        clr.b   $ffff8260.w             ; ST Low (320x200x16)
        move.w  #80, $ffff8210.w        ; VWRAP = 80 words (160 B/line)
        move.w  (a7)+, sr
        move.l  saved_st_fb(pc), d0
        bsr.w   set_hw_vbase
        bra.s   .gse_pal
.gse_tt:
        ; Direct hardware ST Low ($0000) — zero XBIOS/TRAP #14 dependency!
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        clr.w   $ffff8262.w
        move.w  (a7)+, sr
        move.l  saved_st_fb(pc), d0
        bsr.w   set_hw_vbase
.gse_pal:
        bsr.w   gfx256_protect_st_bufs
        clr.b   bg_valid
        ; Push the active 16-color BLOCKA/B/C palette straight into $ffff8240!
        move.l  gfx_buf_ptr(pc), a0
        move.l  FGX_OFF_GAME_PALS(a0), d0
        adda.l  d0, a0
        moveq   #0, d1
        move.b  v256_cur_tset(pc), d1
        lsl.w   #8, d1
        adda.w  d1, a0
        lea     $ffff8240.w, a1
        moveq   #15, d0
.gse_pl:
        move.w  (a0)+, d2
        ; Convert 12-bit $0RGB -> STE nibble format
        move.w  d2, d3
        lsr.w   #8, d3
        andi.w  #$0f, d3
        move.w  d3, d4
        lsr.w   #1, d3
        lsl.w   #3, d4
        or.w    d4, d3
        andi.w  #$0f, d3
        lsl.w   #8, d3
        move.w  d2, d4
        lsr.w   #4, d4
        andi.w  #$0f, d4
        move.w  d4, d5
        lsr.w   #1, d4
        lsl.w   #3, d5
        or.w    d5, d4
        andi.w  #$0f, d4
        lsl.w   #4, d4
        or.w    d4, d3
        andi.w  #$0f, d2
        move.w  d2, d4
        lsr.w   #1, d2
        lsl.w   #3, d4
        or.w    d4, d2
        andi.w  #$0f, d2
        or.w    d2, d3
        move.w  d3, (a1)+
        dbra    d0, .gse_pl
.gse_ret:
        rts

gfx256_exit:
        tst.b   has_256
        beq.s   .g256e_ret
        clr.b   has_256
        clr.b   v256_user_off
        clr.b   v256_title_mode
        clr.b   v256_game_mode
        clr.b   v256_hss_mode
        tst.b   is_falcon
        beq.s   .g256e_tt
        move.w  orig_vmode(pc), -(a7)
        move.w  #3, -(a7)
        move.l  orig_phys(pc), -(a7)
        move.l  orig_log(pc), -(a7)
        move.w  #5, -(a7)
        trap    #14
        lea     14(a7), a7
        rts
.g256e_tt:
        move.w  orig_eshift(pc), -(a7)
        move.w  #80, -(a7)
        trap    #14
        addq.l  #4, a7
        move.w  #-1, -(a7)
        move.l  orig_phys(pc), -(a7)
        move.l  orig_log(pc), -(a7)
        move.w  #5, -(a7)
        trap    #14
        lea     12(a7), a7
.g256e_ret:
        rts

gfx256_ready_label:
        nop
gfx256_protect_st_bufs:
        move.l  ptr_frontbuf(pc), a0
        move.l  (a0), d0
        beq.s   .psb_fix_f
        cmp.l   v256_buf0(pc), d0
        beq.s   .psb_fix_f
        cmp.l   v256_buf1(pc), d0
        bne.s   .psb_chk_b
.psb_fix_f:
        move.l  saved_st_fb(pc), (a0)
.psb_chk_b:
        move.l  ptr_backbuf(pc), a0
        move.l  (a0), d0
        beq.s   .psb_fix_b
        cmp.l   v256_buf0(pc), d0
        beq.s   .psb_fix_b
        cmp.l   v256_buf1(pc), d0
        bne.s   .psb_ok
.psb_fix_b:
        move.l  saved_st_bb(pc), (a0)
.psb_ok:
        rts

; Helper: write 24-bit VBASE directly (d0 = 256B-aligned addr)
set_hw_vbase:
        move.w  sr, -(a7)
        ori.w   #$0700, sr
        move.b  d0, d1
        lsr.l   #8, d0
        move.b  d0, $ffff8203.w
        lsr.w   #8, d0
        move.b  d0, $ffff8201.w
        move.b  d1, $ffff820d.w
        move.w  (a7)+, sr
        rts

; ----------------------------------------------------------------------------
; gfx256_set_pal — Load count 12-bit $0RGB words into TT ($ff8400) or Falcon ($ff9800)
; Inputs: a0 = $0RGB words, d0.w = start index, d1.w = count
; ----------------------------------------------------------------------------
gfx256_set_pal:
        tst.b   has_256
        beq.s   .gp_ret
        movem.l d0-d4/a0-a1, -(a7)
        subq.w  #1, d1
        bmi.s   .gp_done
        tst.b   is_falcon
        bne.s   .gp_falc
        ; TT030: direct 12-bit $0RGB words at $ffff8400 + start*2
        lea     $ffff8400.w, a1
        add.w   d0, d0
        adda.w  d0, a1
.gp_tt_lp:
        move.w  (a0)+, (a1)+
        dbra    d1, .gp_tt_lp
        bra.s   .gp_done
.gp_falc:
        ; Falcon 030: $RRGG00BB longs at $ffff9800 + start*4
        lea     $ffff9800.w, a1
        lsl.w   #2, d0
        adda.w  d0, a1
.gp_fa_lp:
        move.w  (a0)+, d2
        move.w  d2, d3
        lsr.w   #8, d3
        andi.w  #$0f, d3
        move.w  d3, d4
        lsl.w   #4, d4
        or.w    d4, d3
        move.b  d3, (a1)+               ; R
        move.w  d2, d3
        lsr.w   #4, d3
        andi.w  #$0f, d3
        move.w  d3, d4
        lsl.w   #4, d4
        or.w    d4, d3
        move.b  d3, (a1)+               ; G
        clr.b   (a1)+                   ; 00
        andi.w  #$0f, d2
        move.w  d2, d4
        lsl.w   #4, d4
        or.w    d4, d2
        move.b  d2, (a1)+               ; B
        dbra    d1, .gp_fa_lp
.gp_done:
        movem.l (a7)+, d0-d4/a0-a1
.gp_ret:
        rts

; ----------------------------------------------------------------------------
; gfx256_blit_planar_320x200 — Expand 4- or 5-plane non-interleaved (8000B/pl)
;   into 8-interleaved-word-bitplane buffer a1 (TT Low doubled at +40*320!).
; Inputs: a0 = source planar gfx, a1 = v256_buf, d7.w = num planes (4 or 5)
; ----------------------------------------------------------------------------
gfx256_blit_planar_320x200:
        movem.l d0-d7/a0-a6, -(a7)
        tst.b   is_tt
        beq.s   .bp_not_tt
        adda.l  #V256_TT_YOFF, a1
.bp_not_tt:
        lea     8000(a0), a2            ; plane 1
        lea     16000(a0), a3           ; plane 2
        lea     24000(a0), a4           ; plane 3
        lea     32000(a0), a5           ; plane 4 (used only if d7 == 5)
        move.w  #199, d6                ; 200 lines
        subq.w  #5, d7                  ; Z=1 if 5 planes
.bp_ln:
        moveq   #19, d5                 ; 20 word-cols
        tst.b   is_tt
        bne.s   .bp_col_tt
.bp_col_fa:
        move.w  (a0)+, (a1)+
        move.w  (a2)+, (a1)+
        move.w  (a3)+, (a1)+
        move.w  (a4)+, (a1)+
        tst.w   d7
        bne.s   .bp_fa_z4
        move.w  (a5)+, (a1)+
        bra.s   .bp_fa_567
.bp_fa_z4:
        clr.w   (a1)+
.bp_fa_567:
        clr.w   (a1)+
        clr.l   (a1)+
        dbra    d5, .bp_col_fa
        dbra    d6, .bp_ln
        bra.s   .bp_done

.bp_col_tt:
        ; Write both y*2 and y*2+1 (a1 and a1+320) in a single pass!
        move.w  (a0)+, d0
        move.w  (a2)+, d1
        move.w  (a3)+, d2
        move.w  (a4)+, d3
        moveq   #0, d4
        tst.w   d7
        bne.s   .bp_tt_go
        move.w  (a5)+, d4
.bp_tt_go:
        move.w  d0, (a1)
        move.w  d1, 2(a1)
        move.w  d2, 4(a1)
        move.w  d3, 6(a1)
        move.w  d4, 8(a1)
        clr.w   10(a1)
        clr.l   12(a1)
        move.w  d0, 320(a1)
        move.w  d1, 322(a1)
        move.w  d2, 324(a1)
        move.w  d3, 326(a1)
        move.w  d4, 328(a1)
        clr.w   330(a1)
        clr.l   332(a1)
        lea     16(a1), a1
        dbra    d5, .bp_col_tt
        lea     320(a1), a1             ; skip the doubled line
        dbra    d6, .bp_ln
.bp_done:
        movem.l (a7)+, d0-d7/a0-a6
        rts

; ----------------------------------------------------------------------------
; gfx256_blit_big_frame — Scale 160x96x5 (9600B) -> 320x192 centered in v256_buf
; Inputs: a0 = frame src (1920 B/plane x 5 planes), a1 = v256_buf
; ----------------------------------------------------------------------------
gfx256_blit_big_frame:
        movem.l d0-d7/a0-a6, -(a7)
        tst.b   is_tt
        beq.s   .bb_nott
        adda.l  #V256_TT_YOFF+4*640, a1 ; vertically center 192->384 inside 480
        bra.s   .bb_go
.bb_nott:
        adda.l  #4*320, a1              ; center 192 inside 200
.bb_go:
        lea     dup_byte_tbl(pc), a6
        move.w  #95, d6                 ; 96 source rows
.bb_row:
        moveq   #19, d5                 ; 20 bytes = 160 src px -> 320 dst px
.bb_col:
        moveq   #0, d0
        move.b  (a0)+, d0               ; plane 0
        add.w   d0, d0
        move.w  (a6, d0.w), d0
        moveq   #0, d1
        move.b  1919(a0), d1            ; plane 1 (offset 1920 - 1 after postinc)
        add.w   d1, d1
        move.w  (a6, d1.w), d1
        moveq   #0, d2
        move.b  3839(a0), d2            ; plane 2
        add.w   d2, d2
        move.w  (a6, d2.w), d2
        moveq   #0, d3
        move.b  5759(a0), d3            ; plane 3
        add.w   d3, d3
        move.w  (a6, d3.w), d3
        moveq   #0, d4
        move.b  7679(a0), d4            ; plane 4
        add.w   d4, d4
        move.w  (a6, d4.w), d4

        ; Write doubled row y*2 and y*2+1 (on TT: write 4 lines -> 384 px tall!)
        move.w  d0, (a1)
        move.w  d1, 2(a1)
        move.w  d2, 4(a1)
        move.w  d3, 6(a1)
        move.w  d4, 8(a1)
        clr.w   10(a1)
        clr.l   12(a1)
        move.w  d0, 320(a1)
        move.w  d1, 322(a1)
        move.w  d2, 324(a1)
        move.w  d3, 326(a1)
        move.w  d4, 328(a1)
        clr.w   330(a1)
        clr.l   332(a1)
        tst.b   is_tt
        beq.s   .bb_adv
        move.w  d0, 640(a1)
        move.w  d1, 642(a1)
        move.w  d2, 644(a1)
        move.w  d3, 646(a1)
        move.w  d4, 648(a1)
        clr.w   650(a1)
        clr.l   652(a1)
        move.w  d0, 960(a1)
        move.w  d1, 962(a1)
        move.w  d2, 964(a1)
        move.w  d3, 966(a1)
        move.w  d4, 968(a1)
        clr.w   970(a1)
        clr.l   972(a1)
.bb_adv:
        lea     16(a1), a1
        dbra    d5, .bb_col
        lea     320(a1), a1             ; skip 2nd line
        tst.b   is_tt
        beq.s   .bb_next
        lea     640(a1), a1             ; skip 3rd & 4th lines on TT
.bb_next:
        dbra    d6, .bb_row
        movem.l (a7)+, d0-d7/a0-a6
        rts

; ----------------------------------------------------------------------------
; gfx256_play_intro — Play 8-frame 32-color Amiga BIG_PIC. intro (skippable!)
; ----------------------------------------------------------------------------
gfx256_play_intro:
        tst.b   has_256
        beq.w   .pi_ret
        tst.b   v256_intro_done
        bne.w   .pi_ret
        st.b    v256_intro_done

        movem.l d0-d7/a0-a6, -(a7)
        move.l  gfx_buf_ptr(pc), a5
        move.l  FGX_OFF_BIG_PAL(a5), d0
        bne.s   .pi_pal_ok
        move.l  FGX_OFF_TITLE_PAL(a5), d0
.pi_pal_ok:
        lea     (a5, d0.l), a0
        moveq   #0, d0
        moveq   #32, d1
        bsr.w   gfx256_set_pal

        move.l  v256_buf0(pc), d0
        bsr.w   set_hw_vbase

        move.l  FGX_OFF_BIG_FRAMES(a5), d0
        lea     (a5, d0.l), a4          ; a4 = frame 0 ptr
        move.l  FGX_N_BIG_FRAMES(a5), d7
        subq.w  #1, d7
.pi_lp:
        move.l  a4, a0
        move.l  v256_buf0(pc), a1
        bsr.w   gfx256_blit_big_frame
        addq.l  #1, diag_intro_frames
        ; Wait ~16 VBLs (~0.32s/frame) or skip on Fire/key
        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), d2
        addi.l  #16, d2
.pi_w:
        move.l  ptr_joy_byte(pc), a1
        btst    #7, (a1)
        bne.s   .pi_done
        cmp.l   (a0), d2
        bgt.s   .pi_w
        adda.w  #9600, a4
        dbra    d7, .pi_lp
.pi_done:
        movem.l (a7)+, d0-d7/a0-a6
.pi_ret:
        rts

; ----------------------------------------------------------------------------
; gfx256_show_title — Display true 32-color Amiga TITLE.SC + discreet credit
; ----------------------------------------------------------------------------
gfx256_show_title:
        tst.b   has_256
        beq.w   .st_ret
        movem.l d0-d7/a0-a6, -(a7)
        move.l  gfx_buf_ptr(pc), a5
        move.l  FGX_OFF_TITLE_PAL(a5), d0
        lea     (a5, d0.l), a0
        moveq   #0, d0
        moveq   #32, d1
        bsr.w   gfx256_set_pal

        move.l  FGX_OFF_TITLE_GFX(a5), d0
        lea     (a5, d0.l), a0
        move.l  v256_buf0(pc), a1
        moveq   #5, d7
        bsr.w   gfx256_blit_planar_320x200

        ; Draw discreet "enhanced by dad_prg 030 v0.2" on top-left of 32-color TITLE.SC!
        bsr.w   gfx256_draw_credit

        move.l  v256_buf0(pc), d0
        bsr.w   set_hw_vbase
        ; Also clear v256_hss_mode when leaving HSS back to title/game
        clr.b   v256_hss_mode
        clr.b   v256_game_mode
        st.b    v256_title_mode
        movem.l (a7)+, d0-d7/a0-a6
.st_ret:
        rts

; Mirror Flood's interactive ST-Low menu box (tightly cropped to gold border:
; x=80..223 [col 5..14, 10 cols? wait: box is x=80..223, 9 cols + border = 10 cols x 32 lines])
gfx256_sync_title_menu:
        tst.b   v256_title_mode
        beq.w   .stm_ret
        movem.l d0-d6/a0-a1, -(a7)
        move.l  ptr_frontbuf(pc), a0
        move.l  (a0), a0
        beq.w   .stm_done
        lea     79*160+5*8(a0), a0      ; y=79, x=80 (col 5)
        move.l  v256_buf0(pc), a1
        tst.b   is_tt
        beq.s   .stm_nott
        adda.l  #V256_TT_YOFF+79*640+5*16, a1
        bra.s   .stm_go
.stm_nott:
        adda.l  #79*320+5*16, a1
.stm_go:
        moveq   #33, d6                 ; 34 lines (y=79..112: exact gold box height!)
.stm_ln:
        moveq   #7, d5                  ; 8 full word-cols (x=80..207)
.stm_col:
        move.l  (a0)+, d0
        move.l  (a0)+, d1
        move.l  d0, (a1)
        move.l  d1, 4(a1)
        clr.l   8(a1)
        clr.l   12(a1)
        tst.b   is_tt
        beq.s   .stm_adv
        move.l  d0, 320(a1)
        move.l  d1, 324(a1)
        clr.l   328(a1)
        clr.l   332(a1)
.stm_adv:
        lea     16(a1), a1
        dbra    d5, .stm_col
        ; Rightmost border col 8 (x=208..215 high byte ONLY, keeping TITLE.SC pixels at x=216..223!)
        move.b  (a0), (a1)
        move.b  2(a0), 2(a1)
        move.b  4(a0), 4(a1)
        move.b  6(a0), 6(a1)
        clr.b   8(a1)
        clr.b   10(a1)
        clr.b   12(a1)
        clr.b   14(a1)
        tst.b   is_tt
        beq.s   .stm_adv8
        move.b  (a0), 320(a1)
        move.b  2(a0), 322(a1)
        move.b  4(a0), 324(a1)
        move.b  6(a0), 326(a1)
        clr.b   328(a1)
        clr.b   330(a1)
        clr.b   332(a1)
        clr.b   334(a1)
.stm_adv8:
        lea     160-8*8(a0), a0
        lea     320-8*16(a1), a1
        tst.b   is_tt
        beq.s   .stm_nl
        lea     320(a1), a1
.stm_nl:
        dbra    d6, .stm_ln
.stm_done:
        movem.l (a7)+, d0-d6/a0-a1
.stm_ret:
        rts

; ----------------------------------------------------------------------------
; gfx256_show_ending — Play Amiga END_SCRE road + 8-frame steamroller squish!
; ----------------------------------------------------------------------------
gfx256_show_ending:
        tst.b   has_256
        beq.w   .se_ret
        movem.l d0-d7/a0-a6, -(a7)
        move.b  lin50_active(pc), -(a7)
        clr.b   lin50_active            ; stop VBL from snapping VBASE back to gameplay!
        clr.b   v256_title_mode
        clr.b   v256_game_mode
        clr.b   v256_hss_mode

        move.l  gfx_buf_ptr(pc), a5
        move.l  FGX_OFF_END_PAL(a5), d0
        bne.s   .se_pal_ok
        move.l  FGX_OFF_HSS_PAL(a5), d0
.se_pal_ok:
        lea     (a5, d0.l), a0
        moveq   #0, d0
        moveq   #16, d1
        bsr.w   gfx256_set_pal

        ; Draw 320x200 END_SCRE backdrop
        move.l  FGX_OFF_END_BG(a5), d0
        lea     (a5, d0.l), a0
        move.l  v256_buf0(pc), a1
        moveq   #4, d7
        bsr.w   gfx256_blit_planar_320x200

        move.l  v256_buf0(pc), d0
        bsr.w   set_hw_vbase

        ; Animate 8 steamroller strips (320x48x4 = 7680 B each) at y=0..47!
        move.l  FGX_OFF_END_STRIPS(a5), d0
        lea     (a5, d0.l), a4
        move.l  FGX_N_END_STRIPS(a5), d7
        subq.w  #1, d7
.se_lp:
        move.l  a4, a0
        move.l  v256_buf0(pc), a1
        tst.b   is_tt
        beq.s   .se_nott
        adda.l  #V256_TT_YOFF, a1
.se_nott:
        moveq   #47, d6                 ; 48 lines
.se_ln:
        moveq   #19, d5
.se_col:
        move.w  (a0), (a1)
        move.w  1920(a0), 2(a1)
        move.w  3840(a0), 4(a1)
        move.w  5760(a0), 6(a1)
        clr.l   8(a1)
        clr.l   12(a1)
        tst.b   is_tt
        beq.s   .se_adv
        move.w  (a0), 320(a1)
        move.w  1920(a0), 322(a1)
        move.w  3840(a0), 324(a1)
        move.w  5760(a0), 326(a1)
        clr.l   328(a1)
        clr.l   332(a1)
.se_adv:
        addq.l  #2, a0
        lea     16(a1), a1
        dbra    d5, .se_col
        tst.b   is_tt
        beq.s   .se_nl
        lea     320(a1), a1
.se_nl:
        dbra    d6, .se_ln

        addq.l  #1, diag_end_frames
        move.l  ptr_vbl_cnt(pc), a0
        move.l  (a0), d2
        addi.l  #22, d2
.se_w:
        move.l  ptr_joy_byte(pc), a1
        btst    #7, (a1)
        bne.s   .se_done
        cmp.l   (a0), d2
        bgt.s   .se_w
        adda.w  #7680, a4
        dbra    d7, .se_lp
.se_done:
        move.b  (a7)+, lin50_active
        movem.l (a7)+, d0-d7/a0-a6
.se_ret:
        rts

; ----------------------------------------------------------------------------
; gfx256_show_hss — Display restored Amiga 16-color TEMPFILE High-Score backdrop
;   and mirror Flood's native high-score text overlay cleanly onto it!
; ----------------------------------------------------------------------------
gfx256_show_hss:
        tst.b   has_256
        beq.s   .sh_ret
        movem.l d0-d7/a0-a6, -(a7)
        clr.b   v256_title_mode
        clr.b   v256_game_mode
        st.b    v256_hss_mode
        move.l  gfx_buf_ptr(pc), a5
        move.l  FGX_OFF_HSS_PAL(a5), d0
        lea     (a5, d0.l), a0
        moveq   #0, d0
        moveq   #16, d1
        bsr.w   gfx256_set_pal

        move.l  FGX_OFF_HSS_GFX(a5), d0
        lea     (a5, d0.l), a0
        move.l  v256_buf0(pc), a1
        moveq   #4, d7
        bsr.w   gfx256_blit_planar_320x200

        ; Also keep a pristine copy of TEMPFILE in v256_buf1 (unused during HSS)
        ; so gfx256_sync_hss_text cleanly erases moving letters with zero smear!
        move.l  FGX_OFF_HSS_GFX(a5), d0
        lea     (a5, d0.l), a0
        move.l  v256_buf1(pc), a1
        moveq   #4, d7
        bsr.w   gfx256_blit_planar_320x200

        move.l  v256_buf0(pc), d0
        bsr.w   set_hw_vbase
        movem.l (a7)+, d0-d7/a0-a6
.sh_ret:
        rts

; Overlay Flood's ST-Low High-Score text onto pristine TEMPFILE backdrop (buf1 -> buf0)
gfx256_sync_hss_text:
        tst.b   v256_hss_mode
        beq.w   .sht_ret
        movem.l d0-d7/a0-a3, -(a7)
        move.l  ptr_frontbuf(pc), a0
        move.l  (a0), a0
        beq.w   .sht_done
        move.l  v256_buf0(pc), a1
        move.l  v256_buf1(pc), a3
        tst.b   is_tt
        beq.w   .sht_nott
        adda.l  #V256_TT_YOFF, a1
        adda.l  #V256_TT_YOFF, a3
        lea     320(a1), a2
        move.w  #199, d6
.sht_tt_ln:
        moveq   #19, d5
.sht_tt_col:
        move.l  (a0)+, d0
        move.l  (a0)+, d1
        move.l  d0, d2
        or.l    d1, d2
        beq.s   .sht_tt_bg
        move.w  d2, d3
        swap    d2
        or.w    d3, d2
        not.w   d2                      ; d2.w = ~text mask
        move.w  d2, d3
        swap    d3
        move.w  d2, d3
        move.l  (a3)+, d4
        and.l   d3, d4
        or.l    d0, d4
        move.l  d4, (a1)+
        move.l  d4, (a2)+
        move.l  (a3)+, d4
        and.l   d3, d4
        or.l    d1, d4
        move.l  d4, (a1)+
        move.l  d4, (a2)+
        addq.l  #8, a1
        addq.l  #8, a2
        addq.l  #8, a3
        dbra    d5, .sht_tt_col
        lea     320(a1), a1
        lea     320(a2), a2
        lea     320(a3), a3
        dbra    d6, .sht_tt_ln
        bra.s   .sht_done
.sht_tt_bg:
        move.l  (a3)+, d4
        move.l  d4, (a1)+
        move.l  d4, (a2)+
        move.l  (a3)+, d4
        move.l  d4, (a1)+
        move.l  d4, (a2)+
        addq.l  #8, a1
        addq.l  #8, a2
        addq.l  #8, a3
        dbra    d5, .sht_tt_col
        lea     320(a1), a1
        lea     320(a2), a2
        lea     320(a3), a3
        dbra    d6, .sht_tt_ln
        bra.s   .sht_done
.sht_nott:
        move.w  #199, d6
.sht_fa_ln:
        moveq   #19, d5
.sht_fa_col:
        move.l  (a0)+, d0
        move.l  (a0)+, d1
        move.l  d0, d2
        or.l    d1, d2
        beq.s   .sht_fa_bg
        move.w  d2, d3
        swap    d2
        or.w    d3, d2
        not.w   d2
        move.w  d2, d3
        swap    d3
        move.w  d2, d3
        move.l  (a3)+, d4
        and.l   d3, d4
        or.l    d0, d4
        move.l  d4, (a1)+
        move.l  (a3)+, d4
        and.l   d3, d4
        or.l    d1, d4
        move.l  d4, (a1)+
        addq.l  #8, a1
        addq.l  #8, a3
        dbra    d5, .sht_fa_col
        dbra    d6, .sht_fa_ln
        bra.s   .sht_done
.sht_fa_bg:
        move.l  (a3)+, (a1)+
        move.l  (a3)+, (a1)+
        addq.l  #8, a1
        addq.l  #8, a3
        dbra    d5, .sht_fa_col
        dbra    d6, .sht_fa_ln
.sht_done:
        movem.l (a7)+, d0-d7/a0-a3
.sht_ret:
        rts

; ----------------------------------------------------------------------------
; gfx256_draw_toast — Draw active toast_ptr string at (4,4) while toast_timer > 0
; ----------------------------------------------------------------------------
gfx256_draw_toast:
        tst.w   toast_timer
        beq.s   .gdt_ret
        subq.w  #1, toast_timer
        movem.l d0-d7/a0-a4, -(a7)
        move.l  cur_v256_back(pc), a3
        tst.b   is_tt
        beq.s   .gdt_nott
        adda.l  #V256_TT_YOFF, a3
.gdt_nott:
        move.l  toast_ptr(pc), a2
        move.l  a2, d0
        beq.s   .gdt_done
        moveq   #4, d4
        bsr.s   gfx256_draw_str
.gdt_done:
        movem.l (a7)+, d0-d7/a0-a4
.gdt_ret:
        rts

; ----------------------------------------------------------------------------
; gfx256_draw_credit — Draw credit_str256 in color 15 + shadow on v256_buf0
; ----------------------------------------------------------------------------
gfx256_draw_credit:
        movem.l d0-d7/a0-a4, -(a7)
        move.l  v256_buf0(pc), a3
        tst.b   is_tt
        beq.s   .gc_nott
        adda.l  #V256_TT_YOFF, a3
.gc_nott:
        lea     credit_str256(pc), a2
        moveq   #4, d4                  ; x = 4 px
        bsr.s   gfx256_draw_str
        movem.l (a7)+, d0-d7/a0-a4
        rts

gfx256_draw_str:
.gc_char:
        moveq   #0, d0
        move.b  (a2)+, d0
        beq.s   .gc_done
        cmp.b   #'a', d0
        blo.s   .gc_up
        cmp.b   #'z', d0
        bhi.s   .gc_up
        subi.b  #32, d0
.gc_up:
        lea     credit_chars(pc), a0
        moveq   #0, d1
.gc_find:
        move.b  (a0)+, d2
        beq.s   .gc_sp
        cmp.b   d2, d0
        beq.s   .gc_hit
        addq.w  #1, d1
        bra.s   .gc_find
.gc_hit:
        move.w  d1, d2
        add.w   d1, d1
        add.w   d1, d1
        add.w   d2, d1
        lea     credit_glyphs(pc), a1
        adda.w  d1, a1
        moveq   #0, d5
.gc_row:
        move.b  (a1)+, d6
        moveq   #0, d7
.gc_col:
        btst    #7, d6
        beq.s   .gc_npx
        ; black shadow (col 0)
        move.w  d4, d0
        add.w   d7, d0
        addq.w  #1, d0
        move.w  d5, d1
        addq.w  #5, d1
        moveq   #0, d2
        bsr.s   .gc_plot
        ; white pixel (col 15)
        move.w  d4, d0
        add.w   d7, d0
        move.w  d5, d1
        addq.w  #4, d1
        moveq   #15, d2
        bsr.s   .gc_plot
.gc_npx:
        add.b   d6, d6
        addq.w  #1, d7
        cmp.w   #5, d7
        blt.s   .gc_col
        addq.w  #1, d5
        cmp.w   #5, d5
        blt.s   .gc_row
.gc_sp:
        addq.w  #6, d4
        bra.s   .gc_char
.gc_done:
        rts

; Plot pixel (d0=x, d1=y, d2=col 0..15) onto 8-plane buffer a3 (doubles y on TT)
.gc_plot:
        tst.b   is_tt
        beq.s   .gcp_fa
        add.w   d1, d1
        mulu.w  #320, d1
        bra.s   .gcp_x
.gcp_fa:
        mulu.w  #320, d1
.gcp_x:
        move.w  d0, d3
        lsr.w   #4, d3
        lsl.w   #4, d3                  ; col * 16 bytes
        ext.l   d3
        add.l   d3, d1
        move.l  a3, a4
        adda.l  d1, a4                  ; unsigned 32-bit offset (>32KB on TT!)
        andi.w  #15, d0
        moveq   #15, d3
        sub.w   d0, d3
        moveq   #0, d0
        bset    d3, d0
        not.w   d0                      ; clear mask
        and.w   d0, (a4)
        and.w   d0, 2(a4)
        and.w   d0, 4(a4)
        and.w   d0, 6(a4)
        and.w   d0, 8(a4)
        and.w   d0, 10(a4)
        and.w   d0, 12(a4)
        and.w   d0, 14(a4)
        tst.w   d2
        beq.s   .gcp_tt_d
        not.w   d0
        or.w    d0, (a4)
        or.w    d0, 2(a4)
        or.w    d0, 4(a4)
        or.w    d0, 6(a4)
.gcp_tt_d:
        tst.b   is_tt
        beq.s   .gcp_ret
        move.l  (a4), 320(a4)
        move.l  4(a4), 324(a4)
        move.l  8(a4), 328(a4)
        move.l  12(a4), 332(a4)
.gcp_ret:
        rts

; ----------------------------------------------------------------------------
; ----------------------------------------------------------------------------
; gfx256_rebuild_air_cache — Build 192 x 21-word open-air mask cache from
;   bg_map_copy (13x21 tiles) + precomputed morphological tile air masks.
;   Ensures solid rock mortar NEVER turns transparent to gradient/parallax!
; ----------------------------------------------------------------------------
gfx256_rebuild_air_cache:
        tst.b   has_256
        beq.w   .rac_ret
        move.l  bg_air_cache(pc), d0
        beq.w   .rac_ret
        move.l  gfx_buf_ptr(pc), d0
        beq.w   .rac_ret
        movem.l d0-d7/a0-a6, -(a7)

        ; Ensure v256_cur_tset (0..2) matches active tileset BEFORE indexing air_masks!
        bsr.w   gfx256_update_game_pal

        move.l  gfx_buf_ptr(pc), a5
        move.l  FGX_OFF_AIR_MASKS(a5), d0
        beq.w   .rac_done
        adda.l  d0, a5
        moveq   #0, d0
        move.b  v256_cur_tset(pc), d0
        lsl.w   #8, d0                  ; * 256
        lsl.l   #5, d0                  ; * 32 = * 8,192 B/tileset
        adda.l  d0, a5                  ; a5 = air_masks[tset]

        lea     bg_map_copy(pc), a6     ; 13 rows x 21 tile IDs (already snapshotted!)
        move.l  bg_air_cache(pc), a1    ; 192 rows x 42 B (21 words)
        move.w  cur_fine_y(pc), d6      ; 0..15
        beq.s   .rac_full12

        ; Top partial row: h = 16 - fine_y
        move.w  d6, d0
        add.w   d0, d0                  ; fine_y * 2 bytes/row in tile mask
        move.l  a5, a2
        adda.w  d0, a2
        moveq   #16, d5
        sub.w   d6, d5
        bsr.w   .rac_draw_row
        move.w  d5, d0
        mulu.w  #42, d0
        adda.w  d0, a1
        moveq   #10, d3                 ; 11 full middle rows
        bra.s   .rac_mid
.rac_full12:
        moveq   #11, d3                 ; 12 full middle rows
.rac_mid:
        move.l  a5, a2
        moveq   #16, d5
.rac_mid_lp:
        bsr.w   .rac_draw_row
        lea     16*42(a1), a1
        dbra    d3, .rac_mid_lp
        tst.w   d6
        beq.s   .rac_bake
        move.l  a5, a2
        move.w  d6, d5
        bsr.w   .rac_draw_row
.rac_bake:
        tst.b   has_blitter
        beq.w   .rac_done
        ; Falcon 030: bake 32-step cavern depth gradient once into bg_cache (21 cols x 192 lines)
        ; using Blitter OR from bg_air_cache (strictly open-air color-0 pixels!).
        ; Bands 0..15 (y=0..95) map to Bank 2/3, bands 16..31 (y=96..191) map to Bank 10/11 (p7=1).
        lea     BLT_BASE.w, a4
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #21, BLT_XCOUNT(a4)
        move.w  #2, BLT_SRC_XINC(a4)
        move.w  #2, BLT_SRC_YINC(a4)    ; 20*2 + 2 = 42 B/row
        move.w  #8, BLT_DST_XINC(a4)
        move.w  #8, BLT_DST_YINC(a4)    ; 20*8 + 8 = 168 B/row
        move.w  #$0207, BLT_HOP(a4)     ; SRC | DST
        clr.b   BLT_SKEW(a4)
        move.l  bg_air_cache(pc), a3
        move.l  bg_cache_ptr(pc), a2
        moveq   #0, d2                  ; band 0..31 (6 lines/band)
.rac_b_band:
        move.w  d2, d1
        andi.w  #15, d1                 ; 4-bit color index within bank (skip 0!)
        beq.s   .rac_b_next
        moveq   #0, d3                  ; bit b = 0..3
.rac_b_bit:
        btst    d3, d1
        beq.s   .rac_b_nb
        move.w  d3, d4
        add.w   d4, d4
        lea     (a2, d4.w), a1
        move.l  a3, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        move.w  #6, BLT_YCOUNT(a4)
        move.b  #$c0, BLT_LINE_NUM(a4)
.rac_b_nb:
        addq.w  #1, d3
        cmp.w   #4, d3
        blt.s   .rac_b_bit
.rac_b_next:
        adda.w  #6*42, a3
        adda.w  #6*168, a2
        addq.w  #1, d2
        cmp.w   #32, d2
        blt.s   .rac_b_band
.rac_done:
        movem.l (a7)+, d0-d7/a0-a6
.rac_ret:
        rts

.rac_draw_row:
        movem.l d3-d4/a1, -(a7)
        moveq   #20, d4                 ; 21 tiles
.rac_col:
        moveq   #0, d0
        move.b  (a6)+, d0
        lsl.w   #5, d0                  ; * 32 bytes/tile
        lea     (a2, d0.w), a0
        move.l  a1, a3
        move.w  d5, d3
        subq.w  #1, d3
.rac_ln:
        move.w  (a0)+, (a3)
        lea     42(a3), a3
        dbra    d3, .rac_ln
        addq.l  #2, a1
        dbra    d4, .rac_col
        movem.l (a7)+, d3-d4/a1
        rts

; ----------------------------------------------------------------------------
; gfx256_shift_air_right — Incremental +1 col shift (col 1..20 -> col 0..19)
;   Shifts bg_air_cache left by 2 B, draws ONLY col 20 masks, and on Falcon
;   bakes the 32-step gradient for ONLY col 20!
; ----------------------------------------------------------------------------
gfx256_shift_air_right:
        tst.b   has_256
        beq.w   .sar_ret
        movem.l d0-d7/a0-a6, -(a7)
        move.l  bg_air_cache(pc), a1
        tst.b   has_blitter
        beq.s   .sar_cpu
        lea     BLT_BASE.w, a4
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #20, BLT_XCOUNT(a4)
        move.w  #2, BLT_SRC_XINC(a4)
        move.w  #2, BLT_DST_XINC(a4)
        move.w  #4, BLT_SRC_YINC(a4)    ; 42 - 19*2 = 4
        move.w  #4, BLT_DST_YINC(a4)
        move.w  #$0203, BLT_HOP(a4)
        clr.b   BLT_SKEW(a4)
        lea     2(a1), a0
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        moveq   #11, d3                 ; 12 x 16-line chunks
.sar_blt:
        move.w  #16, BLT_YCOUNT(a4)
        move.b  #$c0, BLT_LINE_NUM(a4)
        dbra    d3, .sar_blt
        bra.s   .sar_col
.sar_cpu:
        move.l  a1, a0
        move.w  #191, d7                ; d7 loop counter (NOT clobbered by movem!)
.sar_ln:
        movem.l 2(a0), d0-d6/a2-a4      ; 10 regs = 40 B
        movem.l d0-d6/a2-a4, (a0)
        lea     42(a0), a0
        dbra    d7, .sar_ln
.sar_col:
        moveq   #20, d4                 ; col 20
        bsr.w   sac_draw_col
        tst.b   has_blitter
        beq.s   .sar_done
        move.l  bg_air_cache(pc), a3
        lea     40(a3), a3              ; col 20 air
        move.l  bg_cache_ptr(pc), a2
        lea     160(a2), a2             ; col 20 bg_cache
        bsr.w   sac_bake_col
.sar_done:
        movem.l (a7)+, d0-d7/a0-a6
.sar_ret:
        rts

; ----------------------------------------------------------------------------
; gfx256_shift_air_left — Incremental -1 col shift (col 0..19 -> col 1..20)
;   Shifts bg_air_cache right by 2 B, draws ONLY col 0 masks, and on Falcon
;   bakes the 32-step gradient for ONLY col 0!
; ----------------------------------------------------------------------------
gfx256_shift_air_left:
        tst.b   has_256
        beq.w   .sal_ret
        movem.l d0-d7/a0-a6, -(a7)
        ; Use 32-bit movem.l on both Falcon & TT030 (avoids Blitter negative-XINC +2B shift!).
        bsr.w   dcache_flush_030
        move.l  bg_air_cache(pc), a0
        move.w  #191, d7                ; d7 loop counter (NOT clobbered by movem!)
.sal_ln:
        movem.l (a0), d0-d6/a2-a4       ; 10 regs = 40 B (read all before write)
        movem.l d0-d6/a2-a4, 2(a0)
        lea     42(a0), a0
        dbra    d7, .sal_ln
.sal_col:
        moveq   #0, d4                  ; col 0
        bsr.w   sac_draw_col
        tst.b   has_blitter
        beq.s   .sal_done
        move.l  bg_air_cache(pc), a3    ; col 0 air
        move.l  bg_cache_ptr(pc), a2    ; col 0 bg_cache
        bsr.w   sac_bake_col
.sal_done:
        movem.l (a7)+, d0-d7/a0-a6
.sal_ret:
        rts

; Draw 1 column (d4 = 0 or 20) of open-air masks into bg_air_cache
sac_draw_col:
        move.l  gfx_buf_ptr(pc), a5
        move.l  FGX_OFF_AIR_MASKS(a5), d0
        adda.l  d0, a5
        moveq   #0, d0
        move.b  v256_cur_tset(pc), d0
        lsl.w   #8, d0
        lsl.l   #5, d0                  ; * 8,192 B/tileset
        adda.l  d0, a5
        lea     bg_map_copy(pc), a6
        adda.w  d4, a6                  ; col offset in 21-B/row bg_map_copy
        move.l  bg_air_cache(pc), a1
        add.w   d4, d4                  ; col * 2 bytes in 42-B/row bg_air_cache
        adda.w  d4, a1
        move.w  cur_fine_y(pc), d6
        beq.s   .sdc_full12
        move.w  d6, d0
        add.w   d0, d0
        move.l  a5, a2
        adda.w  d0, a2
        moveq   #16, d5
        sub.w   d6, d5
        bsr.s   .sdc_one
        lea     21(a6), a6
        moveq   #10, d3
        bra.s   .sdc_mid
.sdc_full12:
        moveq   #11, d3
.sdc_mid:
        move.l  a5, a2
        moveq   #16, d5
.sdc_mid_lp:
        bsr.s   .sdc_one
        lea     21(a6), a6
        dbra    d3, .sdc_mid_lp
        tst.w   d6
        beq.s   .sdc_end
        move.l  a5, a2
        move.w  d6, d5
        bsr.s   .sdc_one
.sdc_end:
        rts
.sdc_one:
        moveq   #0, d0
        move.b  (a6), d0
        lsl.w   #5, d0                  ; * 32 B/tile
        lea     (a2, d0.w), a0
        move.w  d5, d1
        subq.w  #1, d1
.sdc_ln:
        move.w  (a0)+, (a1)
        lea     42(a1), a1
        dbra    d1, .sdc_ln
        rts

; Falcon Blitter: bake 32-step gradient on ONLY 1 column (a3=air col, a2=bg_cache col)
sac_bake_col:
        lea     BLT_BASE.w, a4
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #1, BLT_XCOUNT(a4)
        move.w  #2, BLT_SRC_XINC(a4)
        move.w  #42, BLT_SRC_YINC(a4)
        move.w  #8, BLT_DST_XINC(a4)
        move.w  #168, BLT_DST_YINC(a4)
        move.w  #$0207, BLT_HOP(a4)     ; SRC | DST
        clr.b   BLT_SKEW(a4)
        moveq   #0, d2                  ; band 0..31 (6 lines/band)
.sbc_band:
        move.w  d2, d1
        andi.w  #15, d1
        beq.s   .sbc_next
        moveq   #0, d3
.sbc_bit:
        btst    d3, d1
        beq.s   .sbc_nb
        move.w  d3, d4
        add.w   d4, d4
        lea     (a2, d4.w), a1
        move.l  a3, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        move.w  #6, BLT_YCOUNT(a4)
        move.b  #$c0, BLT_LINE_NUM(a4)
.sbc_nb:
        addq.w  #1, d3
        cmp.w   #4, d3
        blt.s   .sbc_bit
.sbc_next:
        adda.w  #6*42, a3
        adda.w  #6*168, a2
        addq.w  #1, d2
        cmp.w   #32, d2
        blt.s   .sbc_band
        rts

; ----------------------------------------------------------------------------
; gfx256_shift_air_buf — Shift bg_air_cache (192x21w) left by cur_fine_x
;   into cur_air_buf (192x20w).
; ----------------------------------------------------------------------------
gfx256_shift_air_buf:
        move.l  bg_air_cache(pc), a0
        move.l  cur_air_buf(pc), a1
        move.w  cur_fine_x(pc), d7
        bne.s   .sab_sh
        move.w  #191, d5
.sab_al_ln:
        rept    10
        move.l  (a0)+, (a1)+
        endr
        addq.l  #2, a0                  ; skip 21st word
        dbra    d5, .sab_al_ln
        rts
.sab_sh:
        move.w  #191, d5
.sab_sh_ln:
        moveq   #19, d4
.sab_sh_col:
        move.l  (a0), d0
        lsl.l   d7, d0
        swap    d0
        move.w  d0, (a1)+
        addq.l  #2, a0
        dbra    d4, .sab_sh_col
        addq.l  #2, a0                  ; skip 21st word
        dbra    d5, .sab_sh_ln
        rts

; ----------------------------------------------------------------------------
; gfx256_toggle_tt_scanlines — F7 live toggle on TT030: CRT scanlines ON/OFF
;   When ON, writes only even lines (y*2) -> half the ST-RAM bandwidth (~50-60 fps)!
; ----------------------------------------------------------------------------
gfx256_toggle_tt_scanlines:
        tst.b   is_tt
        beq.s   .tts_ret
        tst.b   has_256
        beq.s   .tts_ret
        movem.l d0-d2/a0-a1, -(a7)
        eor.b   #1, v256_tt_scanlines
        bchg.b  #1, diag_flags+2        ; bit 9 = TT CRT scanlines active
        tst.b   v256_tt_scanlines
        beq.s   .tts_done
        ; Zero every odd line (y*2+1, y=0..199) in BOTH v256_buf0 and v256_buf1
        move.l  v256_buf0(pc), a0
        bsr.s   .tts_clr_odd
        move.l  v256_buf1(pc), a0
        bsr.s   .tts_clr_odd
.tts_done:
        movem.l (a7)+, d0-d2/a0-a1
.tts_ret:
        rts
.tts_clr_odd:
        adda.l  #V256_TT_YOFF+320, a0   ; first odd line (y=0 -> line 41)
        move.w  #199, d1
.tts_ln:
        moveq   #19, d0
        move.l  a0, a1
.tts_cl:
        clr.l   (a1)+
        clr.l   (a1)+
        clr.l   (a1)+
        clr.l   (a1)+
        dbra    d0, .tts_cl
        lea     640(a0), a0
        dbra    d1, .tts_ln
        rts

; ----------------------------------------------------------------------------
; gfx256_clear_hud_hi_planes — Clear p4..p7 on HUD lines 192..199 of BOTH
;   display buffers so TITLE.SC / BIG_PIC. plane 4 never bleeds into the HUD!
; ----------------------------------------------------------------------------
gfx256_clear_hud_hi_planes:
        movem.l d0-d2/a0-a1, -(a7)
        st.b    v256_p4_dirty_0
        st.b    v256_p4_dirty_1
        move.l  v256_buf0(pc), a0
        bsr.s   .chhp_one
        move.l  v256_buf1(pc), a0
        bsr.s   .chhp_one
        movem.l (a7)+, d0-d2/a0-a1
        rts
.chhp_one:
        tst.b   is_tt
        bne.s   .chhp_tt
        ; Also clear p7 (+14) on top half (lines 0..95) so 32-step Bank 10/11 stays strictly y>=96!
        move.l  a0, a1
        moveq   #95, d1
.chhp_fa_t7:
        moveq   #19, d0
.chhp_fa_t7c:
        clr.w   14(a1)
        lea     16(a1), a1
        dbra    d0, .chhp_fa_t7c
        dbra    d1, .chhp_fa_t7
        adda.l  #192*320, a0
        moveq   #7, d1
.chhp_fa_ln:
        moveq   #19, d0
.chhp_fa_c:
        clr.l   8(a0)
        clr.l   12(a0)
        lea     16(a0), a0
        dbra    d0, .chhp_fa_c
        dbra    d1, .chhp_fa_ln
        rts
.chhp_tt:
        move.l  a0, a1
        adda.l  #V256_TT_YOFF, a1
        move.w  #191, d1                ; 96 lines x 2 doubled
.chhp_tt_t7:
        moveq   #19, d0
.chhp_tt_t7c:
        clr.w   14(a1)
        lea     16(a1), a1
        dbra    d0, .chhp_tt_t7c
        dbra    d1, .chhp_tt_t7
        adda.l  #V256_TT_YOFF+192*640, a0
        moveq   #15, d1                 ; 8 HUD lines x 2 doubled
.chhp_tt_ln:
        moveq   #19, d0
.chhp_tt_c:
        clr.l   8(a0)
        clr.l   12(a0)
        lea     16(a0), a0
        dbra    d0, .chhp_tt_c
        dbra    d1, .chhp_tt_ln
        rts

; ----------------------------------------------------------------------------
; p6_dirty tracking — clear only the few word-cols touched by foam or bubbles!
;   Always matches cur_v256_back (buf1 when v256_front_idx==0, else buf0).
; ----------------------------------------------------------------------------
gfx256_clear_p6_dirty:
        movem.l d0/a0/a4, -(a7)
        tst.b   v256_front_idx
        beq.s   .cp6_b1
        lea     p6_cnt_0(pc), a0
        move.w  (a0), d0
        beq.s   .cp6_ret
        clr.w   (a0)
        lea     p6_dirty_0(pc), a0
        bra.s   .cp6_go
.cp6_b1:
        lea     p6_cnt_1(pc), a0
        move.w  (a0), d0
        beq.s   .cp6_ret
        clr.w   (a0)
        lea     p6_dirty_1(pc), a0
.cp6_go:
        subq.w  #1, d0
        tst.b   is_tt
        bne.s   .cp6_tt
.cp6_fa:
        move.l  (a0)+, a4
        clr.w   12(a4)
        dbra    d0, .cp6_fa
        bra.s   .cp6_ret
.cp6_tt:
        move.l  (a0)+, a4
        clr.w   12(a4)
        clr.w   332(a4)
        dbra    d0, .cp6_tt
.cp6_ret:
        movem.l (a7)+, d0/a0/a4
        rts

; Input: a4 = word-column address in cur_v256_back (even line on TT)
gfx256_mark_p6_dirty:
        movem.l d0/a0, -(a7)
        tst.b   v256_front_idx
        beq.s   .mp6_b1
        lea     p6_cnt_0(pc), a0
        move.w  (a0), d0
        cmp.w   #P6_MAX_DIRTY, d0
        bge.s   .mp6_ret
        addq.w  #1, (a0)
        lea     p6_dirty_0(pc), a0
        bra.s   .mp6_put
.mp6_b1:
        lea     p6_cnt_1(pc), a0
        move.w  (a0), d0
        cmp.w   #P6_MAX_DIRTY, d0
        bge.s   .mp6_ret
        addq.w  #1, (a0)
        lea     p6_dirty_1(pc), a0
.mp6_put:
        lsl.w   #2, d0
        move.l  a4, (a0, d0.w)
.mp6_ret:
        movem.l (a7)+, d0/a0
        rts

; ----------------------------------------------------------------------------
; gfx256_render_falcon_direct — Falcon 030 Blitter direct-to-v256_back (v0.6)
;   Eliminates cur_lin_back AND the entire 16 MHz CPU 4->8-plane expansion!
; Input:  d7 = interp flag (1=interpolated sprites, 0=exact)
; Output: a0 = completed cur_v256_back address
; ----------------------------------------------------------------------------
gfx256_render_falcon_direct:
        movem.l d0-d7/a1-a6, -(a7)
        move.w  d7, -(a7)               ; save interp flag

        bsr.w   gfx256_update_game_pal

        move.l  v256_buf1(pc), a1
        tst.b   v256_front_idx
        beq.s   .fd_got_b
        move.l  v256_buf0(pc), a1
.fd_got_b:
        move.l  a1, cur_v256_back

        bsr.w   gfx256_clear_p6_dirty

        lea     BLT_BASE.w, a4
        move.l  #$ffffffff, BLT_ENDMASK1(a4)
        move.w  #$ffff, BLT_ENDMASK3(a4)
        move.w  #20, BLT_XCOUNT(a4)
        move.w  #16, BLT_DST_XINC(a4)
        move.w  #16, BLT_DST_YINC(a4)
        move.w  #$0203, BLT_HOP(a4)     ; SRC copy

        ; Compute skew byte & source YINC for bg_cache (168 B/line)
        move.w  cur_fine_x(pc), d7
        bne.s   .fd_skew
        moveq   #0, d6                  ; SKEW = 0
        moveq   #16, d5                 ; bg_cache SRC_YINC aligned
        moveq   #4, d4                  ; bg_air_cache SRC_YINC aligned
        bra.s   .fd_p1
.fd_skew:
        moveq   #16, d6
        sub.w   d7, d6
        ori.b   #$80, d6                ; FXSR = 1
        moveq   #8, d5                  ; bg_cache SRC_YINC shifted
        moveq   #2, d4                  ; bg_air_cache SRC_YINC shifted

.fd_p1:
        ; Pass 1: bg_cache 4 planes -> v256_back planes 0..3 (12x16-line HOG chunks)
        move.w  #8, BLT_SRC_XINC(a4)
        move.w  d5, BLT_SRC_YINC(a4)
        move.b  d6, BLT_SKEW(a4)
        move.l  bg_cache_ptr(pc), a0
        move.l  cur_v256_back(pc), a1
        moveq   #3, d2
.fd_p1_pl:
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        moveq   #11, d3
.fd_p1_st:
        move.w  #16, BLT_YCOUNT(a4)
        move.b  #$c0, BLT_LINE_NUM(a4)
        dbra    d3, .fd_p1_st
        addq.l  #2, a0
        addq.l  #2, a1
        dbra    d2, .fd_p1_pl

        ; Pass 2: bg_air_cache (1 plane) -> v256_back plane 5 (+10)
        move.l  bg_air_cache(pc), a0
        move.l  cur_v256_back(pc), a1
        lea     10(a1), a1
        move.w  #2, BLT_SRC_XINC(a4)
        move.w  d4, BLT_SRC_YINC(a4)
        move.b  d6, BLT_SKEW(a4)
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        moveq   #11, d3
.fd_p2_st:
        move.w  #16, BLT_YCOUNT(a4)
        move.b  #$c0, BLT_LINE_NUM(a4)
        dbra    d3, .fd_p2_st

        ; Pass 2b: bg_air_cache bottom half (y=96..191) -> v256_back plane 7 (+14)
        ; Selects Bank 10/11 (steps 16..31) for the 32-step 18-bit cavern gradient!
        move.l  bg_air_cache(pc), a0
        adda.w  #96*42, a0
        move.l  cur_v256_back(pc), a1
        adda.l  #96*320+14, a1
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        moveq   #5, d3
.fd_p2b_st:
        move.w  #16, BLT_YCOUNT(a4)
        move.b  #$c0, BLT_LINE_NUM(a4)
        dbra    d3, .fd_p2b_st

        ; Pass 3 eliminated: 32-step gradient is pre-baked into bg_cache on rebuild!

        ; Pass 4: Clear p4 (+8) ONLY if this buffer was previously tinted by water/TITLE.SC!
        tst.b   v256_front_idx
        beq.s   .fd_p4_b1
        tst.b   v256_p4_dirty_0
        beq.s   .fd_p4_ok
        clr.b   v256_p4_dirty_0
        bra.s   .fd_p4_clr
.fd_p4_b1:
        tst.b   v256_p4_dirty_1
        beq.s   .fd_p4_ok
        clr.b   v256_p4_dirty_1
.fd_p4_clr:
        move.w  #$0000, BLT_HOP(a4)     ; all zeros
        clr.b   BLT_SKEW(a4)
        move.l  cur_v256_back(pc), a1
        lea     8(a1), a1
        move.l  a1, BLT_DST_ADDR(a4)
        moveq   #11, d3
.fd_p4_st:
        move.w  #16, BLT_YCOUNT(a4)
        move.b  #$c0, BLT_LINE_NUM(a4)
        dbra    d3, .fd_p4_st
.fd_p4_ok:
        ; Flush 68030 Data Cache before CPU sprites/water/bubbles RMW Blitter output!
        bsr.w   dcache_flush_030

        ; Direct clipped/interpolated sprites into v256_back planes 0..3 (clears p5!)
        move.w  (a7)+, d7
        bsr.w   render_lin50_sprites_v256

        ; Blit HUD lines 192..199 (4 planes from frontbuf -> v256_back planes 0..3)
        lea     BLT_BASE.w, a4
        move.w  #8, BLT_SRC_XINC(a4)
        move.w  #8, BLT_SRC_YINC(a4)
        move.w  #16, BLT_DST_XINC(a4)
        move.w  #16, BLT_DST_YINC(a4)
        move.w  #$0203, BLT_HOP(a4)
        clr.b   BLT_SKEW(a4)
        move.l  ptr_frontbuf(pc), a0
        move.l  (a0), a0
        adda.l  #192*160, a0
        move.l  cur_v256_back(pc), a1
        adda.l  #192*320, a1
        moveq   #3, d2
.fd_hud_pl:
        move.l  a0, BLT_SRC_ADDR(a4)
        move.l  a1, BLT_DST_ADDR(a4)
        move.w  #8, BLT_YCOUNT(a4)
        move.b  #$c0, BLT_LINE_NUM(a4)
        addq.l  #2, a0
        addq.l  #2, a1
        dbra    d2, .fd_hud_pl

        ; Orthogonal water tint + underwater-only rising bubbles + toast!
        bsr.w   gfx256_water_tint
        bsr.w   gfx256_update_particles
        bsr.w   gfx256_draw_toast

        move.l  cur_v256_back(pc), a0
        movem.l (a7)+, d0-d7/a1-a6
        rts

; ----------------------------------------------------------------------------
; gfx256_present_gameplay — TT030 fast 3-long expander (v0.6, zero parallax!)
;   - Smooth 16-band dark cavern gradient strictly in open air (Bank 2)
;   - Solid rock mortar stays 100% opaque (morphological air mask)
;   - Skips untouched p6:p7 longs (cleared via p6_dirty tracking!)
;   - F7 live toggle between full doubled lines and CRT scanlines (2x speed!)
; Returns: a0 = completed v256_back address (ready for disp_vbase!)
; ----------------------------------------------------------------------------
gfx256_present_gameplay:
        movem.l d0-d7/a1-a6, -(a7)

        bsr.w   gfx256_update_game_pal
        bsr.w   gfx256_shift_air_buf

        move.l  v256_buf1(pc), a1
        tst.b   v256_front_idx
        beq.s   .pg_got_b
        move.l  v256_buf0(pc), a1
.pg_got_b:
        move.l  a1, cur_v256_back
        bsr.w   gfx256_clear_p6_dirty

        move.l  cur_lin_back(pc), a0
        move.l  cur_air_buf(pc), a5
        moveq   #0, d6                  ; constant 0
        move.w  #191, d5                ; 192 gameplay lines
        adda.l  #V256_TT_YOFF, a1
        lea     grad_y_tbl(pc), a6
        tst.b   v256_tt_scanlines
        bne.w   .pg_tt_scan_ln

; --- TT030 Full Doubled Lines (3-long burst, skips untouched p6:p7!) ---
        lea     320(a1), a2
.pg_tt_dbl_ln:
        moveq   #0, d2
        move.b  (a6)+, d2
        lsl.w   #3, d2
        lea     grad_masks(pc), a4
        move.l  0(a4, d2.w), a3         ; g0:g1
        move.l  4(a4, d2.w), a4         ; g2:g3
        moveq   #19, d4
.pg_td_col:
        move.l  (a0)+, d0
        move.l  (a0)+, d1
        move.w  (a5)+, d2
        beq.s   .pg_td_op
        move.l  d0, d3
        or.l    d1, d3
        move.w  d3, d7
        swap    d3
        or.w    d7, d3
        not.w   d3
        and.w   d3, d2                  ; vis_air
        beq.s   .pg_td_op
        move.w  d2, d3
        swap    d3
        move.w  d2, d3
        not.l   d3
        and.l   d3, d0
        and.l   d3, d1
        not.l   d3
        move.l  a3, d7
        and.l   d3, d7
        or.l    d7, d0
        move.l  a4, d7
        and.l   d3, d7
        or.l    d7, d1
        move.l  d0, (a1)+
        move.l  d1, (a1)+
        move.w  d6, (a1)+               ; p4 = 0
        move.w  d2, (a1)+               ; p5 = vis_air (Bank 2/10)
        cmp.w   #96, d5
        blt.s   .pg_td_b7
        addq.l  #4, a1                  ; top half: skip untouched p6:p7!
        move.l  d0, (a2)+
        move.l  d1, (a2)+
        move.w  d6, (a2)+
        move.w  d2, (a2)+
        addq.l  #4, a2
        dbra    d4, .pg_td_col
        lea     320(a1), a1
        lea     320(a2), a2
        dbra    d5, .pg_tt_dbl_ln
        bra.s   .pg_hud_td
.pg_td_b7:
        move.w  d6, (a1)+               ; p6 = 0
        move.w  d2, (a1)+               ; p7 = vis_air (Bank 10/11!)
        move.l  d0, (a2)+
        move.l  d1, (a2)+
        move.w  d6, (a2)+
        move.w  d2, (a2)+
        move.w  d6, (a2)+
        move.w  d2, (a2)+
        dbra    d4, .pg_td_col
        lea     320(a1), a1
        lea     320(a2), a2
        dbra    d5, .pg_tt_dbl_ln
        bra.s   .pg_hud_td
.pg_td_op:
        move.l  d0, (a1)+
        move.l  d1, (a1)+
        move.l  d6, (a1)+               ; p4:p5 = 0
        cmp.w   #96, d5
        blt.s   .pg_td_op7
        addq.l  #4, a1                  ; skip p6:p7
        move.l  d0, (a2)+
        move.l  d1, (a2)+
        move.l  d6, (a2)+
        addq.l  #4, a2
        dbra    d4, .pg_td_col
        lea     320(a1), a1
        lea     320(a2), a2
        dbra    d5, .pg_tt_dbl_ln
        bra.s   .pg_hud_td
.pg_td_op7:
        move.l  d6, (a1)+               ; p6:p7 = 0
        move.l  d0, (a2)+
        move.l  d1, (a2)+
        move.l  d6, (a2)+
        move.l  d6, (a2)+
        dbra    d4, .pg_td_col
        lea     320(a1), a1
        lea     320(a2), a2
        dbra    d5, .pg_tt_dbl_ln
.pg_hud_td:
        moveq   #7, d5
.pg_htd_ln:
        moveq   #19, d4
.pg_htd_col:
        move.l  (a0)+, d0
        move.l  (a0)+, d1
        move.l  d0, (a1)+
        move.l  d1, (a1)+
        move.l  d6, (a1)+
        addq.l  #4, a1
        move.l  d0, (a2)+
        move.l  d1, (a2)+
        move.l  d6, (a2)+
        addq.l  #4, a2
        dbra    d4, .pg_htd_col
        lea     320(a1), a1
        lea     320(a2), a2
        dbra    d5, .pg_htd_ln
        bra.w   .pg_post

; --- TT030 CRT Scanlines Mode (F7: even lines ONLY, half ST-RAM bandwidth!) ---
.pg_tt_scan_ln:
        moveq   #0, d2
        move.b  (a6)+, d2
        lsl.w   #3, d2
        lea     grad_masks(pc), a4
        move.l  0(a4, d2.w), a3
        move.l  4(a4, d2.w), a4
        moveq   #19, d4
.pg_ts_col:
        move.l  (a0)+, d0
        move.l  (a0)+, d1
        move.w  (a5)+, d2
        beq.s   .pg_ts_op
        move.l  d0, d3
        or.l    d1, d3
        move.w  d3, d7
        swap    d3
        or.w    d7, d3
        not.w   d3
        and.w   d3, d2
        beq.s   .pg_ts_op
        move.w  d2, d3
        swap    d3
        move.w  d2, d3
        not.l   d3
        and.l   d3, d0
        and.l   d3, d1
        not.l   d3
        move.l  a3, d7
        and.l   d3, d7
        or.l    d7, d0
        move.l  a4, d7
        and.l   d3, d7
        or.l    d7, d1
        move.l  d0, (a1)+
        move.l  d1, (a1)+
        move.w  d6, (a1)+
        move.w  d2, (a1)+
        cmp.w   #96, d5
        blt.s   .pg_ts_b7
        addq.l  #4, a1
        dbra    d4, .pg_ts_col
        lea     320(a1), a1
        dbra    d5, .pg_tt_scan_ln
        bra.s   .pg_hud_ts
.pg_ts_b7:
        move.w  d6, (a1)+
        move.w  d2, (a1)+
        dbra    d4, .pg_ts_col
        lea     320(a1), a1
        dbra    d5, .pg_tt_scan_ln
        bra.s   .pg_hud_ts
.pg_ts_op:
        move.l  d0, (a1)+
        move.l  d1, (a1)+
        move.l  d6, (a1)+
        cmp.w   #96, d5
        blt.s   .pg_ts_op7
        addq.l  #4, a1
        dbra    d4, .pg_ts_col
        lea     320(a1), a1
        dbra    d5, .pg_tt_scan_ln
        bra.s   .pg_hud_ts
.pg_ts_op7:
        move.l  d6, (a1)+
        dbra    d4, .pg_ts_col
        lea     320(a1), a1
        dbra    d5, .pg_tt_scan_ln
.pg_hud_ts:
        moveq   #7, d5
.pg_hts_ln:
        moveq   #19, d4
.pg_hts_col:
        move.l  (a0)+, (a1)+
        move.l  (a0)+, (a1)+
        move.l  d6, (a1)+
        addq.l  #4, a1
        dbra    d4, .pg_hts_col
        lea     320(a1), a1
        dbra    d5, .pg_hts_ln

.pg_post:
        bsr.w   gfx256_water_tint
        bsr.w   gfx256_update_particles
        bsr.w   gfx256_draw_toast
        move.l  cur_v256_back(pc), a0
        movem.l (a7)+, d0-d7/a1-a6
        rts

; ----------------------------------------------------------------------------
; gfx256_water_tint — Orthogonal 1-instruction water tint (v0.5)
;   Plane 4 (+16) is the SOLE UNDERWATER bit:
;     Bank 0->1: dry fg -> underwater fg
;     Bank 2->3: dry depth gradient -> smooth underwater blue/jade/violet gradient
;     Bank 4->5: dry parallax -> underwater parallax
;   Surface foam crest uses Bank 6 color 97 (p0=1, p5=1, p6=1, p4=0).
; ----------------------------------------------------------------------------
gfx256_water_tint:
        move.l  ptr_water_active(pc), a0
        tst.w   (a0)
        beq.w   .wt_done
        ; Mark current back buffer's plane 4 dirty for Falcon Pass 4 next time
        tst.b   v256_front_idx
        beq.s   .wt_d1
        st.b    v256_p4_dirty_0
        bra.s   .wt_d_ok
.wt_d1: st.b    v256_p4_dirty_1
.wt_d_ok:
        move.l  ptr_water_map(pc), a0
        move.l  (a0), a6
        move.w  cur_cy(pc), d0
        lsl.w   #7, d0
        add.w   cur_cx(pc), d0
        adda.w  d0, a6

        move.l  ptr_wblocks_ptr(pc), a0
        move.l  (a0), a4
        move.l  ptr_water_tog(pc), a0
        tst.w   (a0)
        bne.s   .wt_f0
        lea     $540(a4), a4
.wt_f0:
        move.l  cur_v256_back(pc), a1
        move.w  cur_fine_x(pc), d7
        move.w  cur_fine_y(pc), d6
        moveq   #16, d5
        sub.w   d6, d5
        move.w  d6, d2
        add.w   d2, d2
        tst.b   is_tt
        bne.w   .wt_tt_start

; --- Falcon 030 fast water tint (320 B/line) ---
        lea     .wt_row_fa(pc), a2
        jsr     (a2)
        move.w  d5, d0
        mulu.w  #320, d0
        adda.w  d0, a1
        lea     $6b(a6), a6
        moveq   #0, d2
        moveq   #16, d5
        moveq   #10, d3
.wt_fa_mid:
        jsr     (a2)
        lea     16*320(a1), a1
        lea     $6b(a6), a6
        dbra    d3, .wt_fa_mid
        tst.w   d6
        beq.s   .wt_fa_done
        move.w  d6, d5
        jsr     (a2)
.wt_fa_done:
        rts

.wt_row_fa:
        movem.l d3-d6/a1, -(a7)
        moveq   #0, d4
.wtf_col:
        moveq   #0, d0
        move.b  (a6)+, d0
        beq.w   .wtf_nc
        lsl.w   #5, d0
        lea     (a4, d0.w), a0
        adda.w  d2, a0
        move.l  a1, a5
        move.w  d5, d1
        subq.w  #1, d1
        tst.w   d7
        bne.w   .wtf_sh
        cmp.w   #20, d4
        beq.w   .wtf_nc
.wtf_u: move.w  (a0)+, d0
        beq.s   .wtf_us
        or.w    d0, 8(a5)               ; plane 4 ONLY (+16 = UNDERWATER!)
.wtf_us: lea    320(a5), a5
        dbra    d1, .wtf_u
        bra.w   .wtf_nc
.wtf_sh:
        tst.w   d4
        beq.s   .wtf_c0
        cmp.w   #20, d4
        beq.s   .wtf_c20
.wtf_m: moveq   #0, d0
        move.w  (a0)+, d0
        lsl.l   d7, d0
        tst.w   d0
        beq.s   .wtf_ml
        or.w    d0, 8(a5)
.wtf_ml: swap   d0
        tst.w   d0
        beq.s   .wtf_mn
        or.w    d0, -8(a5)              ; col-1 p4 (-16+8)
.wtf_mn: lea    320(a5), a5
        dbra    d1, .wtf_m
        bra.s   .wtf_nc
.wtf_c0:
        move.w  (a0)+, d0
        lsl.w   d7, d0
        beq.s   .wtf_0n
        or.w    d0, 8(a5)
.wtf_0n: lea    320(a5), a5
        dbra    d1, .wtf_c0
        bra.s   .wtf_nc
.wtf_c20:
        moveq   #0, d0
        move.w  (a0)+, d0
        lsl.l   d7, d0
        swap    d0
        tst.w   d0
        beq.s   .wtf_2n
        or.w    d0, -8(a5)
.wtf_2n: lea    320(a5), a5
        dbra    d1, .wtf_c20
.wtf_nc:
        ; Scroll-safe subtle cyan surface shimmer on actual waterline of pool tiles
        cmpi.b  #20, -1(a6)
        blo.s   .wtf_nsh
        tst.b   -129(a6)
        bne.s   .wtf_nsh
        bsr.w   .wt_do_shimmer_fa
.wtf_nsh:
        lea     16(a1), a1
        addq.w  #1, d4
        cmp.w   #21, d4
        blt.w   .wtf_col
        movem.l (a7)+, d3-d6/a1
        rts

; --- TT030 fast water tint (640 B/doubled-row) ---
.wt_tt_start:
        adda.l  #V256_TT_YOFF, a1
        lea     .wt_row_tt(pc), a2
        jsr     (a2)
        move.w  d5, d0
        add.w   d0, d0
        mulu.w  #320, d0
        adda.w  d0, a1
        lea     $6b(a6), a6
        moveq   #0, d2
        moveq   #16, d5
        moveq   #10, d3
.wt_tt_mid:
        jsr     (a2)
        lea     32*320(a1), a1
        lea     $6b(a6), a6
        dbra    d3, .wt_tt_mid
        tst.w   d6
        beq.w   .wt_done
        move.w  d6, d5
        jsr     (a2)
.wt_done:
        rts

.wt_row_tt:
        movem.l d3-d6/a1, -(a7)
        moveq   #0, d4
.wtt_col:
        moveq   #0, d0
        move.b  (a6)+, d0
        beq.w   .wtt_nc
        lsl.w   #5, d0
        lea     (a4, d0.w), a0
        adda.w  d2, a0
        move.l  a1, a5
        move.w  d5, d1
        subq.w  #1, d1
        tst.w   d7
        bne.w   .wtt_sh
        cmp.w   #20, d4
        beq.w   .wtt_nc
.wtt_u: move.w  (a0)+, d0
        beq.s   .wtt_us
        or.w    d0, 8(a5)               ; plane 4 ONLY (+16 = UNDERWATER!)
        tst.b   v256_tt_scanlines
        bne.s   .wtt_us
        or.w    d0, 328(a5)
.wtt_us: lea    640(a5), a5
        dbra    d1, .wtt_u
        bra.w   .wtt_nc
.wtt_sh:
        tst.w   d4
        beq.s   .wtt_c0
        cmp.w   #20, d4
        beq.s   .wtt_c20
.wtt_m: moveq   #0, d0
        move.w  (a0)+, d0
        lsl.l   d7, d0
        tst.w   d0
        beq.s   .wtt_ml
        or.w    d0, 8(a5)
        tst.b   v256_tt_scanlines
        bne.s   .wtt_ml
        or.w    d0, 328(a5)
.wtt_ml: swap   d0
        tst.w   d0
        beq.s   .wtt_mn
        or.w    d0, -8(a5)
        tst.b   v256_tt_scanlines
        bne.s   .wtt_mn
        or.w    d0, 312(a5)             ; 320-16+8
.wtt_mn: lea    640(a5), a5
        dbra    d1, .wtt_m
        bra.s   .wtt_nc
.wtt_c0:
        move.w  (a0)+, d0
        lsl.w   d7, d0
        beq.s   .wtt_0n
        or.w    d0, 8(a5)
        tst.b   v256_tt_scanlines
        bne.s   .wtt_0n
        or.w    d0, 328(a5)
.wtt_0n: lea    640(a5), a5
        dbra    d1, .wtt_c0
        bra.s   .wtt_nc
.wtt_c20:
        moveq   #0, d0
        move.w  (a0)+, d0
        lsl.l   d7, d0
        swap    d0
        tst.w   d0
        beq.s   .wtt_2n
        or.w    d0, -8(a5)
        tst.b   v256_tt_scanlines
        bne.s   .wtt_2n
        or.w    d0, 312(a5)
.wtt_2n: lea    640(a5), a5
        dbra    d1, .wtt_c20
.wtt_nc:
        ; Scroll-safe subtle cyan surface shimmer on actual waterline of pool tiles
        cmpi.b  #20, -1(a6)
        blo.s   .wtt_nsh
        tst.b   -129(a6)
        bne.s   .wtt_nsh
        bsr.w   .wt_do_shimmer_tt
.wtt_nsh:
        lea     16(a1), a1
        addq.w  #1, d4
        cmp.w   #21, d4
        blt.w   .wtt_col
        movem.l (a7)+, d3-d6/a1
        rts

; ----------------------------------------------------------------------------
; Scroll-safe subtle surface shimmer helpers (color 99 pale cyan, open-air p5 ONLY!)
;   Finds the topmost non-zero wet line in the current surface tile (id>=20, above==0),
;   masks with sparse animated foam_pats and open-air p5, shifts for fine_x!=0.
;   Preserves d2-d7/a1/a4/a6.
; ----------------------------------------------------------------------------
.wt_do_shimmer_fa:
        movem.l d0-d3/a0/a3-a5, -(a7)
        moveq   #0, d0
        move.b  -1(a6), d0
        lsl.w   #5, d0
        lea     (a4, d0.w), a0
        adda.w  d2, a0
        move.l  a1, a5
        move.w  d5, d1
        subq.w  #1, d1
.wsf_find:
        move.w  (a0)+, d0
        bne.s   .wsf_hit
        lea     320(a5), a5
        dbra    d1, .wsf_find
        bra.s   .wsf_end
.wsf_hit:
        move.l  diag_lin_flips(pc), d3
        lsr.w   #3, d3
        andi.w  #3, d3
        add.w   d3, d3
        lea     foam_pats(pc), a3
        and.w   (a3, d3.w), d0
        beq.s   .wsf_end
        tst.w   d7
        bne.s   .wsf_sh
        cmp.w   #20, d4
        beq.s   .wsf_end
        bsr.w   .wt_plot_shimmer
        bra.s   .wsf_end
.wsf_sh:
        moveq   #0, d1
        move.w  d0, d1
        lsl.l   d7, d1
        cmp.w   #20, d4
        beq.s   .wsf_hi
        move.w  d1, d0
        bsr.w   .wt_plot_shimmer
.wsf_hi:
        tst.w   d4
        beq.s   .wsf_end
        swap    d1
        move.w  d1, d0
        beq.s   .wsf_end
        lea     -16(a5), a5
        bsr.w   .wt_plot_shimmer
.wsf_end:
        movem.l (a7)+, d0-d3/a0/a3-a5
        rts

.wt_do_shimmer_tt:
        movem.l d0-d3/a0/a3-a5, -(a7)
        moveq   #0, d0
        move.b  -1(a6), d0
        lsl.w   #5, d0
        lea     (a4, d0.w), a0
        adda.w  d2, a0
        move.l  a1, a5
        move.w  d5, d1
        subq.w  #1, d1
.wst_find:
        move.w  (a0)+, d0
        bne.s   .wst_hit
        lea     640(a5), a5
        dbra    d1, .wst_find
        bra.s   .wst_end
.wst_hit:
        move.l  diag_lin_flips(pc), d3
        lsr.w   #3, d3
        andi.w  #3, d3
        add.w   d3, d3
        lea     foam_pats(pc), a3
        and.w   (a3, d3.w), d0
        beq.s   .wst_end
        tst.w   d7
        bne.s   .wst_sh
        cmp.w   #20, d4
        beq.s   .wst_end
        bsr.w   .wt_plot_shimmer
        bra.s   .wst_end
.wst_sh:
        moveq   #0, d1
        move.w  d0, d1
        lsl.l   d7, d1
        cmp.w   #20, d4
        beq.s   .wst_hi
        move.w  d1, d0
        bsr.w   .wt_plot_shimmer
.wst_hi:
        tst.w   d4
        beq.s   .wst_end
        swap    d1
        move.w  d1, d0
        beq.s   .wst_end
        lea     -16(a5), a5
        bsr.w   .wt_plot_shimmer
.wst_end:
        movem.l (a7)+, d0-d3/a0/a3-a5
        rts

; Plot subtle pale-cyan shimmer (color 99: p0=1, p1=1, p5=1, p6=1) strictly on open-air (p5=1)!
.wt_plot_shimmer:
        and.w   10(a5), d0              ; NEVER overwrite rock, grass, or tap!
        beq.s   .wps_ret
        move.w  d0, d3
        not.w   d3
        and.w   d3, 4(a5)               ; p2 = 0
        and.w   d3, 6(a5)               ; p3 = 0
        and.w   d3, 8(a5)               ; p4 = 0
        and.w   d3, 14(a5)              ; p7 = 0
        or.w    d0, (a5)                ; p0 = 1
        or.w    d0, 2(a5)               ; p1 = 1
        or.w    d0, 10(a5)              ; p5 = 1
        or.w    d0, 12(a5)              ; p6 = 1 -> color 99 (pale cyan glint)
        move.l  a5, a4
        bsr.w   gfx256_mark_p6_dirty
        tst.b   is_tt
        beq.s   .wps_ret
        tst.b   v256_tt_scanlines
        bne.s   .wps_ret
        and.w   d3, 324(a5)
        and.w   d3, 326(a5)
        and.w   d3, 328(a5)
        and.w   d3, 334(a5)
        or.w    d0, 320(a5)
        or.w    d0, 322(a5)
        or.w    d0, 330(a5)
        or.w    d0, 332(a5)
.wps_ret:
        rts

; ----------------------------------------------------------------------------
; gfx256_update_game_pal — Auto-select 128-color BLOCKA/B/C bank from active palette
; ----------------------------------------------------------------------------
gfx256_update_game_pal:
        ; Read color 1 from $ffff8242.w (Flood's STE-encoded palette for current level!)
        ; BLOCKA: ste=$0919 (am=$0323), BLOCKB: ste=$0989 (am=$0313), BLOCKC: ste=$0182 (am=$0214)
        move.w  $ffff8242.w, d0
        andi.w  #$0fff, d0
        moveq   #0, d1                  ; default BLOCKA
        cmp.w   #$0989, d0
        beq.s   .ugp_b
        cmp.w   #$0313, d0
        beq.s   .ugp_b
        cmp.w   #$0182, d0
        beq.s   .ugp_c
        cmp.w   #$0214, d0
        beq.s   .ugp_c
        bra.s   .ugp_chk
.ugp_b: moveq   #1, d1
        bra.s   .ugp_chk
.ugp_c: moveq   #2, d1
.ugp_chk:
        tst.b   v256_game_mode
        beq.s   .ugp_load
        cmp.b   v256_cur_tset(pc), d1
        beq.w   .ugp_ret
.ugp_load:
        move.b  d1, v256_cur_tset
        clr.b   bg_valid                ; force bg_air_cache rebuild for new tileset!
        tst.b   v256_game_mode
        bne.s   .ugp_no_hud_clr
        bsr.w   gfx256_clear_hud_hi_planes
.ugp_no_hud_clr:
        st.b    v256_game_mode
        clr.b   v256_title_mode
        clr.b   v256_hss_mode
        move.l  gfx_buf_ptr(pc), a0
        move.l  FGX_OFF_GAME_PALS(a0), d0
        adda.l  d0, a0
        move.w  d1, d2                  ; save tileset index 0..2
        lsl.w   #8, d1
        add.w   d1, d1                  ; * 512 bytes (256 words)
        adda.w  d1, a0
        moveq   #0, d0
        move.w  #256, d1
        bsr.w   gfx256_set_pal
        ; Falcon 030: overwrite Banks 2/3/10/11 with true 18-bit VIDEL RGB longs!
        tst.b   is_falcon
        beq.w   .ugp_ret
        move.l  gfx_buf_ptr(pc), a0
        move.l  FGX_OFF_GRAD18(a0), d0
        beq.w   .ugp_ret
        adda.l  d0, a0
        lsl.w   #8, d2                  ; * 256 bytes (64 longs per tileset)
        adda.w  d2, a0
        lea     $ffff9880.w, a1         ; Bank 2 (32..47): dry 0..15
        moveq   #15, d0
.ugp_g0: move.l (a0)+, (a1)+
        dbra    d0, .ugp_g0
        lea     $ffff9a80.w, a1         ; Bank 10 (160..175): dry 16..31
        moveq   #15, d0
.ugp_g1: move.l (a0)+, (a1)+
        dbra    d0, .ugp_g1
        lea     $ffff98c0.w, a1         ; Bank 3 (48..63): wet 0..15
        moveq   #15, d0
.ugp_g2: move.l (a0)+, (a1)+
        dbra    d0, .ugp_g2
        lea     $ffff9ac0.w, a1         ; Bank 11 (176..191): wet 16..31
        moveq   #15, d0
.ugp_g3: move.l (a0)+, (a1)+
        dbra    d0, .ugp_g3
.ugp_ret:
        rts

; ----------------------------------------------------------------------------
; gfx256_update_particles — Underwater-only rising bubbles (Bank 6: 96..111)
;   - Spawns ONLY when water_active != 0 AND Quiffy is submerged!
;   - ZERO dry-air splash droplets or random ambient cavern sparkles!
;   - Bubbles drift upward and pop cleanly when reaching dry air!
; ----------------------------------------------------------------------------
gfx256_update_particles:
        move.l  ptr_water_active(pc), a0
        tst.w   (a0)
        beq.w   .pt_clear_all           ; no water active -> no bubbles!
        move.l  ptr_water_map(pc), a0
        move.l  (a0), a6                ; a6 = water_map base (128 B/row)
        move.l  ptr_wblocks_ptr(pc), a0
        move.l  (a0), a5                ; a5 = active W_BLOCKS frame (exact pixel test!)
        move.l  ptr_water_tog(pc), a0
        tst.w   (a0)
        bne.s   .pt_wb_ok
        lea     $540(a5), a5
.pt_wb_ok:

        ; Exact-pixel check if Quiffy's head (px+8, py+5) is genuinely underwater!
        move.w  curr_px(pc), d0
        addq.w  #8, d0
        move.w  curr_py(pc), d1
        addq.w  #5, d1
        bsr.w   .pt_is_wet
        beq.s   .pt_no_spawn            ; Quiffy's head is in dry air -> NO bubbles!
        st.b    underwater_audio        ; Trigger live underwater LPF on DSP/DMA audio!

        ; Submerged! Emit rising snorkel bubble when moving OR every 8th frame
        move.w  curr_px(pc), d0
        sub.w   part_last_px(pc), d0
        move.w  curr_py(pc), d1
        sub.w   part_last_py(pc), d1
        move.w  curr_px(pc), part_last_px
        move.w  curr_py(pc), part_last_py
        or.w    d1, d0
        bne.s   .pt_emit
        move.l  diag_lin_flips(pc), d0
        andi.w  #7, d0
        bne.s   .pt_step
.pt_emit:
        ; Advance simple LCG RNG for gentle horizontal drift
        move.w  part_rng(pc), d0
        mulu.w  #25173, d0
        addi.w  #13849, d0
        move.w  d0, part_rng
        move.w  curr_px(pc), d0
        addq.w  #8, d0
        move.w  curr_py(pc), d1
        addq.w  #4, d1
        moveq   #97, d2                 ; bright white bubble (Bank 6)
        btst    #0, part_rng+1
        beq.s   .pt_em_go
        moveq   #99, d2                 ; pale cyan bubble (Bank 6)
.pt_em_go:
        bsr.w   .pt_spawn
        bra.s   .pt_step

.pt_no_spawn:
        clr.b   underwater_audio
        move.w  curr_px(pc), part_last_px
        move.w  curr_py(pc), part_last_py

.pt_step:
        move.l  cur_v256_back(pc), a3
        tst.b   is_tt
        beq.s   .pt_nott
        adda.l  #V256_TT_YOFF, a3
.pt_nott:
        lea     part_arr(pc), a2
        moveq   #V256_MAX_PARTS-1, d7
.pt_lp:
        tst.b   6(a2)                   ; life
        beq.s   .pt_next
        subq.b  #1, 6(a2)
        ; Integrate x, y (always rising upward!)
        move.b  4(a2), d0
        ext.w   d0
        add.w   d0, (a2)
        move.b  5(a2), d0
        ext.w   d0
        add.w   d0, 2(a2)
        ; Pop bubble cleanly at the exact W_BLOCKS water surface pixel!
        move.w  (a2), d0
        move.w  2(a2), d1
        bsr.w   .pt_is_wet
        beq.s   .pt_pop
        ; Screen coords
        move.w  (a2), d0
        sub.w   cam_x(pc), d0
        bmi.s   .pt_next
        cmp.w   #319, d0
        bge.s   .pt_next
        move.w  2(a2), d1
        sub.w   cam_y(pc), d1
        bmi.s   .pt_next
        cmp.w   #191, d1
        bge.s   .pt_next
        move.b  7(a2), d2
        bsr.w   .pt_plot80
        bra.s   .pt_next
.pt_pop:
        clr.b   6(a2)
.pt_next:
        addq.l  #8, a2
        dbra    d7, .pt_lp
        rts

; Helper: exact-pixel underwater test via water_map (a6) + W_BLOCKS frame (a5)
; Input: d0.w = world_x, d1.w = world_y | Output: Z=0 wet, Z=1 dry
; Preserves a2/a3/a5/a6/d7
.pt_is_wet:
        tst.w   d0
        bmi.s   .piw_dry
        tst.w   d1
        bmi.s   .piw_dry
        move.w  d0, d3
        andi.w  #15, d3                 ; pixel x within tile
        move.w  d1, d4
        andi.w  #15, d4                 ; pixel y within tile
        lsr.w   #4, d0
        lsr.w   #4, d1
        lsl.w   #7, d1
        add.w   d0, d1
        moveq   #0, d2
        move.b  (a6, d1.w), d2          ; water tile ID
        beq.s   .piw_dry
        lsl.w   #5, d2                  ; * 32 bytes/tile
        add.w   d4, d4                  ; * 2 bytes/row
        add.w   d4, d2
        move.w  (a5, d2.w), d0          ; 16-bit water row mask
        moveq   #15, d2
        sub.w   d3, d2                  ; bit index 15..0
        btst    d2, d0                  ; Z=0 if wet, Z=1 if dry!
        rts
.piw_dry:
        moveq   #0, d2                  ; Z=1 (dry)
        rts

.pt_clear_all:
        clr.b   underwater_audio
        move.w  curr_px(pc), part_last_px
        move.w  curr_py(pc), part_last_py
        lea     part_arr(pc), a2
        moveq   #V256_MAX_PARTS-1, d7
.pca_lp:
        clr.b   6(a2)
        addq.l  #8, a2
        dbra    d7, .pca_lp
        rts

.pt_spawn:
        lea     part_arr(pc), a2
        moveq   #V256_MAX_PARTS-1, d6
.ps_f:  tst.b   6(a2)
        beq.s   .ps_put
        addq.l  #8, a2
        dbra    d6, .ps_f
        rts
.ps_put:
        move.w  d0, (a2)
        move.w  d1, 2(a2)
        move.w  part_rng(pc), d3
        move.w  d3, d4
        andi.w  #3, d4
        cmp.w   #3, d4
        bne.s   .ps_vx_ok
        moveq   #1, d4
.ps_vx_ok:
        subq.w  #1, d4
        move.b  d4, 4(a2)               ; gentle drift vx in -1..+1
        moveq   #-1, d4
        btst    #4, d3
        beq.s   .ps_vy_ok
        moveq   #-2, d4
.ps_vy_ok:
        move.b  d4, 5(a2)               ; rising upward vy in -2..-1
        move.b  #20, 6(a2)              ; life = 20 subframes
        move.b  d2, 7(a2)               ; color (97/99 in Bank 6)
        rts

.pt_plot80:
        tst.b   is_tt
        beq.s   .pp_fa
        add.w   d1, d1
.pp_fa: mulu.w  #320, d1
        move.w  d0, d3
        lsr.w   #4, d3
        lsl.w   #4, d3
        ext.l   d3
        add.l   d3, d1
        move.l  a3, a4
        adda.l  d1, a4                  ; unsigned 32-bit offset
        andi.w  #15, d0
        moveq   #15, d3
        sub.w   d0, d3
        moveq   #0, d0
        bset    d3, d0
        move.w  d0, d4
        not.w   d4
        and.w   d4, (a4)
        and.w   d4, 2(a4)
        and.w   d4, 4(a4)
        and.w   d4, 6(a4)
        and.w   d4, 8(a4)
        and.w   d4, 10(a4)
        and.w   d4, 12(a4)
        and.w   d4, 14(a4)
        or.w    d0, 10(a4)              ; p5 = 32
        or.w    d0, 12(a4)              ; p6 = 64  -> Bank 6 (96..111)!
        btst    #0, d2
        beq.s   .pp_b1
        or.w    d0, (a4)
.pp_b1: btst    #1, d2
        beq.s   .pp_b2
        or.w    d0, 2(a4)
.pp_b2: btst    #2, d2
        beq.s   .pp_b3
        or.w    d0, 4(a4)
.pp_b3: bsr.w   gfx256_mark_p6_dirty
        tst.b   is_tt
        beq.s   .pp_ret
        tst.b   v256_tt_scanlines
        bne.s   .pp_ret
        move.l  (a4), 320(a4)
        move.l  4(a4), 324(a4)
        move.l  8(a4), 328(a4)
        move.l  12(a4), 332(a4)
.pp_ret:
        rts

; ----------------------------------------------------------------------------
; Data & Tables for 256-Color Engine
; ----------------------------------------------------------------------------
        even
fn_am_gfx:      dc.b    "AM_GFX.BIN",0
credit_str256:  dc.b    "enhanced by dad_prg 030 v0.7",0
        even
has_256:        dc.b    0
v256_user_off:  dc.b    0
v256_title_mode: dc.b   0
v256_game_mode: dc.b    0
v256_hss_mode:  dc.b    0
v256_front_idx: dc.b    0
v256_pal_dirty: dc.b    0
v256_intro_done: dc.b   0
v256_ending_req: dc.b   0
v256_cur_tset:  dc.b    0
v256_tt_scanlines: dc.b 0
v256_p4_dirty_0: dc.b   0
v256_p4_dirty_1: dc.b   0
        even
p6_cnt_0:       dc.w    0
p6_cnt_1:       dc.w    0
orig_vmode:     dc.w    0
orig_eshift:    dc.w    0
orig_phys:      dc.l    -1
orig_log:       dc.l    -1
falc_256_8266:  dc.w    0
falc_256_8210:  dc.w    0
part_last_px:   dc.w    0
part_last_py:   dc.w    0
part_rng:       dc.w    $5a3c
saved_st_fb:    dc.l    0
saved_st_bb:    dc.l    0
gfx_buf_ptr:    dc.l    0
v256_buf0:      dc.l    0
v256_buf1:      dc.l    0
cur_v256_back:  dc.l    0
bg_air_cache:   dc.l    0
cur_air_buf:    dc.l    0
tt_lin_buf:     dc.l    0
dup_byte_tbl:   ds.w    256
part_arr:       ds.b    V256_MAX_PARTS*8
p6_dirty_0:     ds.l    P6_MAX_DIRTY
p6_dirty_1:     ds.l    P6_MAX_DIRTY
foam_pats:      dc.w    $8421,$4210,$2108,$1084

; y (0..191) -> 4-bit gradient index within bank (0..15 for y=0..95, 0..15 for y=96..191 with p7=1)
grad_y_tbl:
        dcb.b 6,0
        dcb.b 6,1
        dcb.b 6,2
        dcb.b 6,3
        dcb.b 6,4
        dcb.b 6,5
        dcb.b 6,6
        dcb.b 6,7
        dcb.b 6,8
        dcb.b 6,9
        dcb.b 6,10
        dcb.b 6,11
        dcb.b 6,12
        dcb.b 6,13
        dcb.b 6,14
        dcb.b 6,15
        dcb.b 6,0
        dcb.b 6,1
        dcb.b 6,2
        dcb.b 6,3
        dcb.b 6,4
        dcb.b 6,5
        dcb.b 6,6
        dcb.b 6,7
        dcb.b 6,8
        dcb.b 6,9
        dcb.b 6,10
        dcb.b 6,11
        dcb.b 6,12
        dcb.b 6,13
        dcb.b 6,14
        dcb.b 6,15
; Pre-packed 4-plane fill words for gradient indices 0..15
grad_masks:
        dc.w $0000,$0000,$0000,$0000    ; 0
        dc.w $ffff,$0000,$0000,$0000    ; 1
        dc.w $0000,$ffff,$0000,$0000    ; 2
        dc.w $ffff,$ffff,$0000,$0000    ; 3
        dc.w $0000,$0000,$ffff,$0000    ; 4
        dc.w $ffff,$0000,$ffff,$0000    ; 5
        dc.w $0000,$ffff,$ffff,$0000    ; 6
        dc.w $ffff,$ffff,$ffff,$0000    ; 7
        dc.w $0000,$0000,$0000,$ffff    ; 8
        dc.w $ffff,$0000,$0000,$ffff    ; 9
        dc.w $0000,$ffff,$0000,$ffff    ; 10
        dc.w $ffff,$ffff,$0000,$ffff    ; 11
        dc.w $0000,$0000,$ffff,$ffff    ; 12
        dc.w $ffff,$0000,$ffff,$ffff    ; 13
        dc.w $0000,$ffff,$ffff,$ffff    ; 14
        dc.w $ffff,$ffff,$ffff,$ffff    ; 15
        even
