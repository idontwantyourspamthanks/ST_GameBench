; ---------------------------------------------------------------------------
; Super Hang-On Enhanced — Clean GEMDOS Loader & Resident Runtime (v1.1)
; enhanced by dad_prg
;
; Phase 1:
;   - Zero raw FDC sector I/O: loads FILES\HANGON.GAM, FILES\SHOGRAFX.DIR,
;     and FILES\SHOGRAFX.DAT via TOS GEMDOS Fopen/Fread/Fclose.
;   - ST / STE / Mega STE / TT030 / Falcon 030 hardware compatibility:
;       * Falcon VIDEL ST-Low auto-switch + DMA crossbar init
;       * Fixes $1954 14 MB screen-base bug ($ffff8201 & $0f -> $080000)
;       * Guards $ffff820a / $ffff8260 writes on TT030 & Falcon 030
;       * Clears $0380..$0400, zeros VBR on 68010+, disables TT030 TC.E
;         (preserving TT0/TT1 cache-inhibit), flushes 68020-060 caches
;   - Exact 200 Hz fractional-remainder race-speed parity patches:
;       * $29d2 player steering (/20)
;       * $2a40 skid threshold (/200)
;       * $2da2 rival Z distance (/2000 combined, overflow-safe)
;       * $2df0 rival lateral weave (/200)
;       * $342c crash/finish recenter (/200)
;   - Discreet title-screen credit: ENHANCED BY DAD PRG V1.1
;
; Phase 4 (loader-only, 0 bytes added to RT_BASE):
;   - Authentic arcade ST-Low Boot Menu (Original / Custom / Editor / Exit)
;   - Unified SHC1 custom course pack compiler with per-stage biomes
;   - Direct Test-Drive launch (Stage N or Full) with R restart & ESC return
;
; Phase 2:
;   - Pre-shifted rival bike sprites (zero runtime $3d2c flipping):
;       * 1 MB STfm/STE: 2-px shifts (0, 2, 4, 6) in free RAM ($0a5196..$0ea000)
;       * 2 MB+ Mega STE/TT030/Falcon: 1-px shifts (0..7) at $100000+
;   - Unified bit-15-tagged hybrid 16-px word-pair + trailing-byte sprite
;     blitter with transparent-skip and opaque fastpaths (0 bytes disk growth).
;   - Odd-X player bike 8-px pre-shift so 100% of player bike draws hit the
;     aligned 32-bit word-pair fastpath.
;   - Playfield clear (2-pass movem.l), road plane-0 unrolled fill slide,
;     road perspective & divu #10 reciprocal LUTs, horizon movem.l / top-border
;     4-row STE Blitter HOG copy (plain STE only, never Mega STE), masked
;     mountain fast word-pair loop, and 4-color specialized HUD glyph loops.
; ---------------------------------------------------------------------------

RT_BASE         equ     $0ec000         ; 16 KB resident runtime slot ($0ec000..$0effff)
RT_SSP          equ     $0efc00         ; Temporary boot supervisor stack (grows down during boot only)
RT_MAX_SZ       equ     $003c00         ; 15 KB max resident code+data (keep actual <= $3b00 for >=256 B boot stack)
DIR_BUF_TMP     equ     $0efc00         ; 512 B boot-only SHOGRAFX.DIR buffer ($0efc00..$0efdff < $0f0000)

SCRATCH_FLIP    equ     $0ea000         ; 2 KB boot scratch (flipped rival source)
SCRATCH_PAIR    equ     $0ea800         ; 2 KB boot scratch (in-place pair packing)
SCRATCH_SHIFT   equ     $0eb000         ; 4 KB boot scratch (shifted 5-byte staging)
POOL_1M_LIMIT   equ     $0e2700         ; End of 1 MB free pre-shift pool (actual end ~$0e11e0; $0e2700-1024=$0e2300 leaves 4.3 KB margin)
GAME_SSP        equ     $0e2700         ; 1 KB+ game Supervisor stack ($0e2300..$0e26ff on 1 MB; 9.9 KB $0e0000..$0e26ff on 2 MB; pre-dec never touches M10_LUT_BASE $0e2700)
M10_LUT_BASE    equ     $0e2700         ; 2,304 B (9x256 B) road_setup (d0*m+5)//10 LUT ($0e2700..$0e2fff)
STEEP_LUT_BASE  equ     $0e3000         ; 1,024 B (256x4 B) road_interp steep DDA LUT ($0e3000..$0e33ff)
M4_LUT_BASE     equ     $0e3400         ; 1 KB byte->4-plane mask LUT ($0e3400..$0e37ff)
DIRTY_BUF_BASE  equ     $0e3800         ; 2 KB free ST-RAM for 3-buffer dirty rect tables
DIRTY_MAX_RECTS equ     32              ; 32 rects * 4 B = 128 B per buffer (384 B total)

SHC_HDR_SZ      equ     64
SHC_CRS_SZ      equ     1024
SHC_MAX_CRS     equ     4
SHC_MAX_SZ      equ     SHC_HDR_SZ+SHC_MAX_CRS*SHC_CRS_SZ ; 4,160 B
SHC_SLOT0       equ     $0159f4         ; 1,088 B ($0159f4..$015e33; max 18-stg = 1,079 B)
SHC_SLOT1       equ     $015e34         ; 1,088 B ($015e34..$016273)
SHC_SLOT2       equ     $016274         ; 1,088 B ($016274..$0166b3)
SHC_SLOT3       equ     $0e3a00         ; 1,120 B ($0e3a00..$0e3e5f, above DIRTY_BUF_BASE)
SHC_SHARED      equ     $0166c0         ; 784 B ($0166c0..$0169cf: pal, timers, hooks, hiscore tpl)
SHC_PAL_ADDR    equ     $0166c0         ; 16 B shared 8-word base palette
SHC_CFG_ADDR    equ     $0166d0         ; 16 B custom cfg (init_t[4], bonus[4], mus, nc, is_test)
SHC_HOOK_BASE   equ     $0166e0         ; 416 B hooks ($0166e0..$01687f; 324/336 B actual)
SHC_HISCORE     equ     $016880         ; 330 B shared high-score table ($016880..$0169c9 <= $0169cf)
SHC_HISCORE_LEN equ     330
SHC_MAX_FILES   equ     16

GAME_BASE       equ     $000900
GAME_SIZE       equ     285184          ; $45a00 bytes
CHUNK_BASE      equ     $04828e
CHUNK_MAX_END   equ     $0a5800
STAGE_1M_GAM    equ     $0a5800         ; 1 MB staging for HANGON.GAM ($0a5800..$0eb200 < RT_BASE $0ec000!)
STAGE_2M_GAM    equ     $100000         ; 2 MB+ staging for HANGON.GAM
STAGE_2M_DAT    equ     $150000         ; 2 MB+ staging for SHOGRAFX.DAT
DAT_MAX_SZ      equ     $05f000         ; max SHOGRAFX.DAT size (380,680 B actual)
DIR_MAX_SZ      equ     512             ; 34 * 14 + 4 = 480 B actual (frees 512 B in RT_BASE)

        ifd     ARCADE_2MB
SHOEXT_LO_BASE  equ     $0a5200         ; SHOEXTLO.DAT (~143 KB, < $0ce000)
SHOEXT_LO_MAX   equ     $028e00         ; 163.5 KB cap
FM_TIERS_BASE   equ     $0ce000         ; 73,728 B boot-expanded FM waveforms ($0ce000..$0dffff)
STAGE_2M_DAT_2M equ     $146000         ; SHOGRAFX.DAT staging ($146000..$1a2f08)
SHOEXT_HI_BASE  equ     $1ac000         ; SHOEXTHI.DAT (~209 KB, $1ac000..$1def02)
SHOEXT_HI_MAX   equ     $034000         ; 208 KB cap (< $1e0000)
SHOMUS_BASE     equ     $1e0000         ; SHOMUS.DAT (~58 KB, $1e0000..$1ee3c0)
SHOMUS_MAX      equ     $014000         ; 80 KB cap (< $1f4000)
RT_2MB_EXT      equ     $1f4000         ; 48 KB relocated 2 MB+ extension runtime ($1f4000..$1fffff)
LOGO_MAX_SZ     equ     8192            ; SHOLOGO.DAT (7,492 B)
        endc

SCREEN_DISP     equ     $0f0000
SCREEN_DRAW     equ     $0f8000
SCREEN_BUF3     equ     $0e4000         ; 32 KB 3rd screen buffer ($0e4000..$0ebfff, reclaims boot scratch)

BITREV_TBL      equ     $0082b8         ; Game's 256-byte bit-reversal table
DUMMY_SPR       equ     $008f04         ; Sentinel 1x1 dummy rival entry

; Rival pre-shift table dimensions
RIVAL_NTBL      equ     13              ; 1 ($1bb80) + 4 straight + 4 R-lean + 4 L-lean
RIVAL_NSCALES   equ     25              ; d6 = $00..$60 step 4

; STE Blitter registers
BLT_SRC_XINC    equ     $ffff8a20
BLT_SRC_YINC    equ     $ffff8a22
BLT_SRC_ADDR    equ     $ffff8a24
BLT_ENDMASK1    equ     $ffff8a28
BLT_ENDMASK2    equ     $ffff8a2a
BLT_ENDMASK3    equ     $ffff8a2c
BLT_DST_XINC    equ     $ffff8a2e
BLT_DST_YINC    equ     $ffff8a30
BLT_DST_ADDR    equ     $ffff8a32
BLT_X_COUNT     equ     $ffff8a36
BLT_Y_COUNT     equ     $ffff8a38
BLT_HOP         equ     $ffff8a3a
BLT_OP          equ     $ffff8a3b
BLT_LINE_NUM    equ     $ffff8a3c
BLT_SKEW        equ     $ffff8a3d

        section text

; ---------------------------------------------------------------------------
; TOS Program Entry (User mode)
; ---------------------------------------------------------------------------
start:
        clr.b   ldr_pal_saved
        movea.l 4(sp),a5                ; basepage
        move.l  $c(a5),d0               ; text
        add.l   $14(a5),d0              ; data
        add.l   $1c(a5),d0              ; bss
        add.l   #$1000,d0               ; basepage + 4 KB stack
        lea     (a5,d0.l),sp
        move.l  sp,ldr_tpa_end
        move.l  d0,-(sp)
        move.l  a5,-(sp)
        clr.w   -(sp)
        move.w  #$4a,-(sp)              ; Mshrink
        trap    #1
        lea     12(sp),sp

        ; Detect hardware in Supervisor mode
        pea     detect_hw(pc)
        move.w  #$26,-(sp)              ; Supexec
        trap    #14
        addq.l  #6,sp

        ifd     ARCADE_2MB
        ; Require 2 MB+ RAM for Arcade Edition
        cmpi.l  #$00200000,hw_phystop
        blo.w   ram2m_fail
        ; Default audio mode: 0=YM2149 (no DMA), 1=6kHz Mono (plain 8 MHz STE), 3=12kHz Stereo (16 MHz+ Mega STE/TT/Falcon)
        clr.b   ldr_aud_mode
        tst.w   hw_has_dma
        beq.s   .no_def_dma
        move.b  #3,ldr_aud_mode
        cmpi.l  #$00010000,hw_mch
        bne.s   .no_def_dma
        move.b  #1,ldr_aud_mode
.no_def_dma:
        ; Falcon 030: wire DMA+PSG cleanly through XBIOS sound matrix
        cmpi.l  #$00030000,hw_vdo
        bne.s   .no_fal_xb_aud
        move.w  #1,-(sp)                ; NO_HANDSHAKE
        move.w  #7,-(sp)                ; CLK_12K (12.5 kHz-ish prescale)
        clr.w   -(sp)                   ; CLK_25M
        move.w  #8,-(sp)                ; DAC
        clr.w   -(sp)                   ; DMAPLAY
        move.w  #139,-(sp)              ; Devconnect
        trap    #14
        lea     12(sp),sp
        move.w  #3,-(sp)                ; ADDERIN: matrix + PSG
        move.w  #4,-(sp)
        move.w  #130,-(sp)              ; Soundcmd
        trap    #14
        addq.l  #6,sp
        clr.w   -(sp)                   ; LTATTEN = 0 dB
        clr.w   -(sp)
        move.w  #130,-(sp)
        trap    #14
        addq.l  #6,sp
        clr.w   -(sp)                   ; RTATTEN = 0 dB
        move.w  #1,-(sp)
        move.w  #130,-(sp)
        trap    #14
        addq.l  #6,sp
.no_fal_xb_aud:
        endc

        ; Falcon 030: switch VIDEL to ST-Low compat mode (RGB & VGA safe)
        cmpi.l  #$00030000,hw_vdo
        bne.s   .not_fal
        move.w  #-1,-(sp)
        move.w  #88,-(sp)               ; VsetMode(-1)
        trap    #14
        addq.l  #4,sp
        andi.w  #$0030,d0               ; preserve PAL ($20) & VGA ($10)
        ori.w   #$0082,d0               ; ST-Low compat (320x200 16-col)
        btst    #4,d0
        beq.s   .f_setm
        ori.w   #$0100,d0               ; VERTFLAG on VGA
.f_setm:
        move.w  d0,-(sp)
        move.w  #3,-(sp)                ; FALCON_REZ
        move.l  #-1,-(sp)
        move.l  #-1,-(sp)
        move.w  #5,-(sp)                ; VsetScreen
        trap    #14
        lea     14(sp),sp
        bra.s   .rez_ok
.not_fal:
        clr.w   -(sp)                   ; ST-Low
        move.l  #-1,-(sp)
        move.l  #-1,-(sp)
        move.w  #5,-(sp)                ; Setscreen
        trap    #14
        lea     12(sp),sp
.rez_ok:

        ; Load FILES\SHOGRAFX.DIR into BSS buffer (fallback to parent dir if double-clicked from AUTO\)
        lea     fn_dir(pc),a0
        lea     ldr_dir_buf,a1
        move.l  #DIR_MAX_SZ,d0
        bsr.w   gemdos_load
        tst.l   d0
        bgt.s   .dir_loaded
        pea     fn_parent(pc)
        move.w  #$3b,-(sp)              ; Dsetpath("..")
        trap    #1
        addq.l  #6,sp
        lea     fn_dir(pc),a0
        lea     ldr_dir_buf,a1
        move.l  #DIR_MAX_SZ,d0
        bsr.w   gemdos_load
        tst.l   d0
        ble.w   load_fail
.dir_loaded:
        ; Ensure COURSES\ exists (ignore error on read-only/existing)
        pea     fn_courses_dir(pc)
        move.w  #$39,-(sp)              ; Dcreate
        trap    #1
        addq.l  #6,sp

        ifd     ARCADE_2MB
        ; Load optional chrome SUPER HANG-ON Boot Menu logo
        clr.b   ldr_has_logo
        lea     fn_logo(pc),a0
        lea     ldr_logo_buf,a1
        move.l  #LOGO_MAX_SZ,d0
        bsr.w   gemdos_load
        cmpi.l  #4,d0
        ble.s   .no_logo
        st.b    ldr_has_logo
.no_logo:
        endc

        ; Save current hardware palette & Logbase for Boot Menu
        move.w  #3,-(sp)                ; Logbase
        trap    #14
        addq.l  #2,sp
        move.l  d0,ldr_scr
        pea     save_pal_sup(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp
        st.b    ldr_pal_saved

        ; Check COURSES\_TEST.SHC for Test-Drive launch (1/2) or return-to-editor (3)
        clr.b   ldr_use_shc
        clr.b   ldr_test_mode
        bsr.w   check_test_shc
        tst.w   d0
        bmi.s   .go_menu                ; no valid _TEST.SHC -> Boot Menu
        beq.w   .go_boot_game           ; test_mode 1/2 armed -> direct Test Drive!
        ; d0 == 1: returned from Test Drive -> launch EDITOR.TOS
        bra.s   .run_editor

.go_menu:
        ifd     ARCADE_2MB
        bsr.w   boot_menu               ; returns d0: 0=Arcade, 1=Original ST, 2=Custom SHC, 3=Editor, 4=Exit
        cmpi.w  #4,d0
        beq.w   clean_exit
        cmpi.w  #3,d0
        beq.s   .run_editor
        cmpi.w  #2,d0
        beq.s   .go_custom_shc
        cmpi.w  #1,d0
        beq.s   .go_orig_st
        ; d0 == 0: PLAY ARCADE EDITION -> load & validate COURSES\ARCADE.SHC
        clr.b   ldr_use_shc
        clr.b   ldr_test_mode
        lea     fn_arcade_shc(pc),a0
        lea     ldr_shc_buf,a1
        move.l  #SHC_MAX_SZ,d0
        bsr.w   gemdos_load
        tst.l   d0
        ble.s   .go_boot_game
        lea     ldr_shc_buf,a0
        bsr.w   shc_validate
        tst.l   d0
        bne.s   .go_boot_game
        st.b    ldr_use_shc
        bra.s   .go_boot_game
.go_orig_st:
        clr.b   ldr_use_shc
        clr.b   ldr_test_mode
        bra.s   .go_boot_game
.go_custom_shc:
        st.b    ldr_use_shc
        clr.b   ldr_test_mode
        bra.s   .go_boot_game
        else
        bsr.w   boot_menu               ; returns d0: 0=Enhanced ST, 1=Custom SHC, 2=Editor, 3=Exit
        cmpi.w  #3,d0
        beq.w   clean_exit
        cmpi.w  #2,d0
        beq.s   .run_editor
        tst.w   d0
        beq.s   .go_boot_game
        ; Custom SHC already loaded into ldr_shc_buf
        st.b    ldr_use_shc
        clr.b   ldr_test_mode
        bra.s   .go_boot_game
        endc

.run_editor:
        bsr.w   restore_pal_only
        pea     ed_env(pc)
        pea     ed_cmd(pc)
        pea     fn_editor(pc)
        clr.w   -(sp)                   ; mode 0 = load & go
        move.w  #$4b,-(sp)              ; Pexec
        trap    #1
        lea     16(sp),sp
        move.l  d0,d3
        ; Restore ST-Low rez & check if editor requested Test Drive (exit code 42)
        bsr.w   ensure_st_low
        cmpi.l  #42,d3
        bne.w   .go_menu
        bsr.w   check_test_shc
        tst.w   d0
        beq.s   .go_boot_game
        bra.w   .go_menu

.go_boot_game:
        ; Drain buffered keys while TOS $118 ISR stays active so key-break releases cleanly
        moveq   #11,d3
.gb_drain_v:
        move.w  #37,-(sp)               ; Vsync
        trap    #14
        addq.l  #2,sp
.gb_drain_k:
        move.w  #2,-(sp)
        move.w  #1,-(sp)                ; Bconstat(CON)
        trap    #13
        addq.l  #4,sp
        tst.w   d0
        beq.s   .gb_next_v
        move.w  #2,-(sp)
        move.w  #2,-(sp)                ; Bconin(CON)
        trap    #13
        addq.l  #4,sp
        bra.s   .gb_drain_k
.gb_next_v:
        dbra    d3,.gb_drain_v

        ; Choose staging buffers (2 MB+ high RAM vs 1 MB safe RAM)
        cmpi.l  #$00200000,hw_phystop
        bhs.s   .hi_mem

        ; 1 MB mode: ensure RUNME.TOS TPA ends below $048000
        cmpi.l  #CHUNK_BASE-512,ldr_tpa_end
        bhi.w   mem_fail
        move.l  #STAGE_1M_GAM,ldr_gam_src
        move.l  #CHUNK_BASE,ldr_dat_src
        clr.w   ldr_is_2mb
        bra.s   .load_assets

.hi_mem:
        move.l  #STAGE_2M_GAM,ldr_gam_src
        ifd     ARCADE_2MB
        move.l  #STAGE_2M_DAT_2M,ldr_dat_src
        else
        move.l  #STAGE_2M_DAT,ldr_dat_src
        endc
        move.w  #1,ldr_is_2mb

.load_assets:
        lea     fn_gam(pc),a0
        movea.l ldr_gam_src(pc),a1
        move.l  #GAME_SIZE,d0
        bsr.w   gemdos_load
        cmpi.l  #GAME_SIZE,d0
        bne.w   load_fail

        lea     fn_dat(pc),a0
        movea.l ldr_dat_src(pc),a1
        move.l  #DAT_MAX_SZ,d0
        bsr.w   gemdos_load
        tst.l   d0
        ble.w   load_fail
        move.l  d0,ldr_dat_len

        ifd     ARCADE_2MB
        lea     fn_ext_lo(pc),a0
        lea     SHOEXT_LO_BASE,a1
        move.l  #SHOEXT_LO_MAX,d0
        bsr.w   gemdos_load
        tst.l   d0
        ble.w   load_fail

        lea     fn_ext_hi(pc),a0
        lea     SHOEXT_HI_BASE,a1
        move.l  #SHOEXT_HI_MAX,d0
        bsr.w   gemdos_load
        tst.l   d0
        ble.w   load_fail

        lea     fn_mus(pc),a0
        lea     SHOMUS_BASE,a1
        move.l  #SHOMUS_MAX,d0
        bsr.w   gemdos_load
        tst.l   d0
        ble.w   load_fail
        endc

        ; Hand off permanently to Supervisor mode & relocated RT_BASE runtime
        ; First copy custom SHC1 metadata flag & buffer pointer (still intact in TPA above $000900!)
        tst.b   ldr_use_shc
        beq.s   .no_shc_prep
        bsr.w   compile_shc_into_game
.no_shc_prep:
        pea     install_rt_and_boot(pc)
        move.w  #$26,-(sp)              ; Supexec
        trap    #14
        addq.l  #6,sp

clean_exit:
        bsr.w   restore_pal_only
        clr.w   -(sp)
        trap    #1

load_fail:
        lea     msg_load_err(pc),a0
        bra.s   die_msg
mem_fail:
        lea     msg_mem_err(pc),a0
        bra.s   die_msg
        ifd     ARCADE_2MB
ram2m_fail:
        lea     msg_ram2m_err(pc),a0
        endc
die_msg:
        bsr.w   restore_pal_only
        move.l  a0,-(sp)
        move.w  #9,-(sp)                ; Cconws
        trap    #1
        addq.l  #6,sp
        move.w  #7,-(sp)                ; Crawcin
        trap    #1
        addq.l  #2,sp
        clr.w   -(sp)                   ; Pterm0
        trap    #1

; ---------------------------------------------------------------------------
; Phase 4 Loader Helpers (discarded when HANGON.GAM loads over $000900)
; ---------------------------------------------------------------------------
ensure_st_low:
        cmpi.l  #$00030000,hw_vdo
        bne.s   .esl_nonfal
        move.w  #-1,-(sp)
        move.w  #88,-(sp)
        trap    #14
        addq.l  #4,sp
        andi.w  #$0030,d0
        ori.w   #$0082,d0
        btst    #4,d0
        beq.s   .esl_fset
        ori.w   #$0100,d0
.esl_fset:
        move.w  d0,-(sp)
        move.w  #3,-(sp)
        move.l  #-1,-(sp)
        move.l  #-1,-(sp)
        move.w  #5,-(sp)
        trap    #14
        lea     14(sp),sp
        bra.s   .esl_log
.esl_nonfal:
        clr.w   -(sp)
        move.l  #-1,-(sp)
        move.l  #-1,-(sp)
        move.w  #5,-(sp)
        trap    #14
        lea     12(sp),sp
.esl_log:
        move.w  #3,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,ldr_scr
        rts

save_pal_sup:
        lea     $ffff8240.w,a0
        lea     ldr_saved_pal,a1
        moveq   #7,d0
.sp_lp: move.l  (a0)+,(a1)+
        dbra    d0,.sp_lp
        rts

restore_pal_only:
        tst.b   ldr_pal_saved
        beq.s   .rp_skip
        pea     .rp_sup(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp
.rp_skip:
        rts
.rp_sup:
        lea     ldr_saved_pal,a0
        lea     $ffff8240.w,a1
        moveq   #7,d0
.rp_lp: move.l  (a0)+,(a1)+
        dbra    d0,.rp_lp
        rts

set_menu_pal_sup:
        lea     menu_pal(pc),a0
        lea     $ffff8240.w,a1
        moveq   #7,d0
.mp_lp: move.l  (a0)+,(a1)+
        dbra    d0,.mp_lp
        rts

; gemdos_save: a0 = filename, a1 = src, d0 = byte count -> d0 = bytes written (<0 err)
gemdos_save:
        movem.l d3-d4/a3,-(sp)
        move.l  d0,d4
        movea.l a1,a3
        clr.w   -(sp)                   ; attr = 0
        move.l  a0,-(sp)
        move.w  #$3c,-(sp)              ; Fcreate
        trap    #1
        addq.l  #8,sp
        move.l  d0,d3
        bmi.s   .gs_done
        move.l  a3,-(sp)
        move.l  d4,-(sp)
        move.w  d3,-(sp)
        move.w  #$40,-(sp)              ; Fwrite
        trap    #1
        lea     12(sp),sp
        move.l  d0,d4
        move.w  d3,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        move.l  d4,d0
.gs_done:
        movem.l (sp)+,d3-d4/a3
        rts

; CRC-32 table init & compute (IEEE 0xedb88320) over SHC1 buffer (a0, len d0, +$20 zeroed)
shc_crc32:
        movem.l d1-d5/a0-a2,-(sp)
        movea.l a0,a2
        move.l  d0,d4                   ; length
        move.l  $20(a2),d5              ; save stored crc
        clr.l   $20(a2)
        ; Compute bit-by-bit (fast enough for <=4160 B: ~0.04 s on 8 MHz 68000!)
        moveq   #-1,d0
        move.l  #$edb88320,d3
.cb_byte:
        moveq   #0,d1
        move.b  (a2)+,d1
        eor.l   d1,d0
        moveq   #7,d2
.cb_bit:
        lsr.l   #1,d0
        bcc.s   .cb_no
        eor.l   d3,d0
.cb_no: dbra    d2,.cb_bit
        subq.l  #1,d4
        bne.s   .cb_byte
        not.l   d0
        move.l  d5,$20(a0)              ; restore stored crc
        movem.l (sp)+,d1-d5/a0-a2
        rts

; shc_validate: a0 = buf, d0 = byte len -> d0 = 0 ok, <0 invalid
shc_validate:
        movem.l d1-d3/a0,-(sp)
        cmpi.l  #SHC_HDR_SZ+SHC_CRS_SZ,d0
        blt.s   .sv_bad
        cmpi.l  #'SHC1',(a0)
        bne.s   .sv_bad
        cmpi.w  #1,4(a0)
        bne.s   .sv_bad
        moveq   #0,d1
        move.b  6(a0),d1
        beq.s   .sv_bad
        cmpi.w  #SHC_MAX_CRS,d1
        bhi.s   .sv_bad
        move.l  d1,d2
        moveq   #10,d3
        lsl.l   d3,d2                   ; d2 = nc * 1024
        addi.l  #SHC_HDR_SZ,d2
        cmp.l   d2,d0
        bne.s   .sv_bad
        move.l  $20(a0),d1
        bsr.w   shc_crc32
        cmp.l   d0,d1
        bne.s   .sv_bad
        movem.l (sp)+,d1-d3/a0
        moveq   #0,d0
        rts
.sv_bad:
        movem.l (sp)+,d1-d3/a0
        moveq   #-1,d0
        rts

; check_test_shc: checks COURSES\_TEST.SHC
;   returns d0 = -1 (none/invalid), 0 (launch test_mode 1/2), 1 (return to editor from mode 3)
check_test_shc:
        movem.l d3-d4/a3,-(sp)
        lea     fn_test_shc(pc),a0
        lea     ldr_shc_buf,a1
        move.l  #SHC_MAX_SZ,d0
        bsr.w   gemdos_load
        tst.l   d0
        ble.s   .ct_none
        move.l  d0,d4                   ; file length
        lea     ldr_shc_buf,a0
        bsr.w   shc_validate
        tst.l   d0
        bne.s   .ct_none
        lea     ldr_shc_buf,a3
        move.b  $18(a3),d3              ; test_mode
        cmpi.b  #1,d3
        beq.s   .ct_launch
        cmpi.b  #2,d3
        beq.s   .ct_launch
        cmpi.b  #3,d3
        beq.s   .ct_resume
.ct_none:
        movem.l (sp)+,d3-d4/a3
        moveq   #-1,d0
        rts
.ct_launch:
        st.b    ldr_use_shc
        move.b  d3,ldr_test_mode
        move.b  #3,$18(a3)              ; mark return-to-editor on warm boot!
        movea.l a3,a0
        move.l  d4,d0
        bsr.w   shc_crc32
        move.l  d0,$20(a3)
        lea     fn_test_shc(pc),a0
        movea.l a3,a1
        move.l  d4,d0
        bsr.w   gemdos_save
        movem.l (sp)+,d3-d4/a3
        moveq   #0,d0
        rts
.ct_resume:
        clr.b   $18(a3)                 ; clear test_mode for editor
        movea.l a3,a0
        move.l  d4,d0
        bsr.w   shc_crc32
        move.l  d0,$20(a3)
        lea     fn_test_shc(pc),a0
        movea.l a3,a1
        move.l  d4,d0
        bsr.w   gemdos_save
        movem.l (sp)+,d3-d4/a3
        moveq   #1,d0
        rts

; ---------------------------------------------------------------------------
; Authentic Super Hang-On Boot Menu (320x200 ST-Low, keyboard-driven)
;   Returns d0.w: 0 = Original, 1 = Custom SHC loaded, 2 = Editor, 3 = Exit
; ---------------------------------------------------------------------------
boot_menu:
        movem.l d3-d7/a2-a6,-(sp)
        move.w  #37,-(sp)               ; Vsync
        trap    #14
        addq.l  #2,sp
        pea     menu_pal(pc)
        move.w  #6,-(sp)                ; Setpalette (ST/STE/TT/Falcon safe)
        trap    #14
        addq.l  #6,sp
        move.w  #37,-(sp)               ; Vsync
        trap    #14
        addq.l  #2,sp
        pea     set_menu_pal_sup(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp
        clr.w   ldr_menu_sel
        clr.b   ldr_drive_a

.bm_redraw:
        bsr.w   bm_draw_bg
        ifd     ARCADE_2MB
        ; Draw chrome SUPER HANG-ON logo (288x52 4-plane) centered at (16, 10)
        tst.b   ldr_has_logo
        beq.s   .bm_nologo
        lea     ldr_logo_buf,a0
        move.w  (a0)+,d2                ; w_groups (18)
        move.w  (a0)+,d3                ; h (52)
        movea.l ldr_scr(pc),a1
        lea     10*160+8(a1),a1         ; y=10, x=16 (8 bytes in)
        subq.w  #1,d3
.lg_row:
        movea.l a1,a2
        move.w  d2,d4
        subq.w  #1,d4
.lg_grp:
        move.l  (a0)+,(a2)+
        move.l  (a0)+,(a2)+
        dbra    d4,.lg_grp
        lea     160(a1),a1
        dbra    d3,.lg_row
.bm_nologo:
        lea     str_bm_sub(pc),a0
        move.w  #61,d0
        moveq   #64,d1
        moveq   #6,d2
        bsr.w   bm_str
        else
        ; Title plaque
        move.w  #20,d0
        moveq   #18,d1
        move.w  #280,d2
        moveq   #44,d3
        moveq   #10,d4                  ; dark navy fill
        moveq   #6,d5                   ; gold border
        bsr.w   bm_box
        ; Top red racing stripe inside plaque
        move.w  #22,d0
        moveq   #20,d1
        move.w  #276,d2
        moveq   #3,d3
        moveq   #4,d4
        bsr.w   bm_fill_rect
        move.w  #22,d0
        moveq   #57,d1
        move.w  #276,d2
        moveq   #3,d3
        moveq   #4,d4
        bsr.w   bm_fill_rect
        ; Big banner text (2x scaled 5x7 font = crisp 12x14 arcade header!)
        lea     str_bm_title(pc),a0
        move.w  #48,d0
        moveq   #29,d1
        moveq   #4,d2                   ; red shadow
        bsr.w   bm_str_2x
        lea     str_bm_title(pc),a0
        move.w  #46,d0
        moveq   #27,d1
        moveq   #6,d2                   ; gold foreground
        bsr.w   bm_str_2x
        lea     str_bm_sub(pc),a0
        move.w  #79,d0
        moveq   #47,d1
        moveq   #7,d2
        bsr.w   bm_str
        endc

        ; Main menu panel
        move.w  #36,d0
        ifd     ARCADE_2MB
        moveq   #72,d1
        move.w  #248,d2
        moveq   #82,d3
        else
        moveq   #70,d1
        move.w  #248,d2
        moveq   #88,d3
        endc
        moveq   #10,d4
        moveq   #11,d5
        bsr.w   bm_box

        moveq   #0,d6
.bm_row:
        ifd     ARCADE_2MB
        move.w  d6,d1
        mulu.w  #15,d1
        addi.w  #78,d1
        cmp.w   ldr_menu_sel(pc),d6
        bne.s   .bm_unsel
        ; Highlight bar
        move.w  #44,d0
        move.w  d1,d7
        subq.w  #3,d1
        move.w  #232,d2
        moveq   #12,d3
        moveq   #6,d4                   ; gold bar
        bsr.w   bm_fill_rect
        move.w  d7,d1
        moveq   #10,d2                  ; dark navy text
        bra.s   .bm_txt
        else
        move.w  d6,d1
        lsl.w   #4,d1
        add.w   d6,d1                   ; d1 = row * 17
        addi.w  #80,d1
        cmp.w   ldr_menu_sel(pc),d6
        bne.s   .bm_unsel
        ; Highlight bar
        move.w  #44,d0
        move.w  d1,d7
        subq.w  #3,d1
        move.w  #232,d2
        moveq   #13,d3
        moveq   #6,d4                   ; gold bar
        bsr.w   bm_fill_rect
        move.w  d7,d1
        moveq   #10,d2                  ; dark navy text
        bra.s   .bm_txt
        endc
.bm_unsel:
        moveq   #7,d2
.bm_txt:
        move.w  d6,d0
        add.w   d0,d0
        lea     bm_items(pc),a0
        adda.w  (a0,d0.w),a0
        move.w  #54,d0
        bsr.w   bm_str
        addq.w  #1,d6
        ifd     ARCADE_2MB
        cmpi.w  #5,d6
        else
        cmpi.w  #4,d6
        endc
        blt.s   .bm_row

        ; Footer hints + credit (cleanly above y=192 checkered stripe!)
        ifd     ARCADE_2MB
        moveq   #0,d0
        move.b  ldr_aud_mode,d0
        andi.w  #3,d0
        add.w   d0,d0
        lea     bm_aud_strs(pc),a0
        adda.w  (a0,d0.w),a0
        move.w  #91,d0
        move.w  #158,d1
        moveq   #7,d2
        bsr.w   bm_str
        lea     str_bm_hint(pc),a0
        move.w  #67,d0
        move.w  #169,d1
        moveq   #11,d2
        bsr.w   bm_str
        lea     str_bm_credit(pc),a0
        move.w  #88,d0
        move.w  #180,d1
        moveq   #6,d2
        bsr.w   bm_str
        else
        lea     str_bm_hint(pc),a0
        move.w  #62,d0
        move.w  #164,d1
        moveq   #11,d2
        bsr.w   bm_str
        lea     str_bm_credit(pc),a0
        move.w  #88,d0
        move.w  #178,d1
        moveq   #6,d2
        bsr.w   bm_str
        endc

.bm_key:
        move.w  #2,-(sp)
        move.w  #2,-(sp)                ; Bconin(CON)
        trap    #13
        addq.l  #4,sp
        move.l  d0,d1
        swap    d1                      ; d1.b = scan, d0.b = ascii
        cmpi.b  #$48,d1                 ; Up
        beq.w   .bm_up
        cmpi.b  #$50,d1                 ; Down
        beq.w   .bm_dn
        ifd     ARCADE_2MB
        cmpi.b  #'1',d0
        beq.w   .bm_pick0
        cmpi.b  #'2',d0
        beq.w   .bm_pick1
        cmpi.b  #'3',d0
        beq.w   .bm_pick2
        cmpi.b  #'c',d0
        beq.w   .bm_pick2
        cmpi.b  #'C',d0
        beq.w   .bm_pick2
        cmpi.b  #'4',d0
        beq.w   .bm_pick3
        cmpi.b  #'e',d0
        beq.w   .bm_pick3
        cmpi.b  #'E',d0
        beq.w   .bm_pick3
        cmpi.b  #'5',d0
        beq.w   .bm_pick4
        cmpi.b  #'a',d0
        beq.s   .bm_aud_cyc
        cmpi.b  #'A',d0
        beq.s   .bm_aud_cyc
        cmpi.b  #$01,d1                 ; ESC -> Exit
        beq.w   .bm_pick4
        else
        cmpi.b  #'1',d0
        beq.w   .bm_pick0
        cmpi.b  #'2',d0
        beq.w   .bm_pick1
        cmpi.b  #'c',d0
        beq.w   .bm_pick1
        cmpi.b  #'C',d0
        beq.w   .bm_pick1
        cmpi.b  #'3',d0
        beq.w   .bm_pick2
        cmpi.b  #'e',d0
        beq.w   .bm_pick2
        cmpi.b  #'E',d0
        beq.w   .bm_pick2
        cmpi.b  #'4',d0
        beq.w   .bm_pick3
        cmpi.b  #$01,d1                 ; ESC -> Exit
        beq.w   .bm_pick3
        endc
        cmpi.b  #$1c,d1                 ; Return
        beq.w   .bm_go
        cmpi.b  #' ',d0
        beq.w   .bm_go
        bra.w   .bm_key

        ifd     ARCADE_2MB
.bm_aud_cyc:
        tst.w   hw_has_dma
        beq.w   .bm_key
        move.b  ldr_aud_mode,d0
        addq.b  #1,d0
        andi.b  #3,d0                   ; 1(6k)->2(12kM)->3(12kS)->0(YM)->1(6k)
        move.b  d0,ldr_aud_mode
        bra.w   .bm_redraw
        endc

.bm_up:
        subq.w  #1,ldr_menu_sel
        bpl.w   .bm_redraw
        ifd     ARCADE_2MB
        move.w  #4,ldr_menu_sel
        else
        move.w  #3,ldr_menu_sel
        endc
        bra.w   .bm_redraw
.bm_dn:
        addq.w  #1,ldr_menu_sel
        ifd     ARCADE_2MB
        cmpi.w  #5,ldr_menu_sel
        else
        cmpi.w  #4,ldr_menu_sel
        endc
        blt.w   .bm_redraw
        clr.w   ldr_menu_sel
        bra.w   .bm_redraw
.bm_pick0:
        clr.w   ldr_menu_sel
        bra.s   .bm_go
.bm_pick1:
        move.w  #1,ldr_menu_sel
        bra.s   .bm_go
.bm_pick2:
        move.w  #2,ldr_menu_sel
        bra.s   .bm_go
.bm_pick3:
        move.w  #3,ldr_menu_sel
        ifd     ARCADE_2MB
        bra.s   .bm_go
.bm_pick4:
        move.w  #4,ldr_menu_sel
        endc
.bm_go:
        move.w  ldr_menu_sel(pc),d0
        ifd     ARCADE_2MB
        cmpi.w  #2,d0
        bne.s   .bm_ret
        bsr.w   custom_course_browser
        tst.w   d0
        bmi.w   .bm_redraw
        moveq   #2,d0
        else
        cmpi.w  #1,d0
        bne.s   .bm_ret
        bsr.w   custom_course_browser
        tst.w   d0
        bmi.w   .bm_redraw
        moveq   #1,d0
        endc
.bm_ret:
        movem.l (sp)+,d3-d7/a2-a6
        rts

; ---------------------------------------------------------------------------
; Custom Course Browser (scans COURSES\*.SHC or A:\COURSES\*.SHC / A:\*.SHC)
;   Returns d0 = 0 (loaded into ldr_shc_buf) or -1 (cancelled)
; ---------------------------------------------------------------------------
custom_course_browser:
        movem.l d3-d7/a2-a6,-(sp)
.cb_rescan:
        bsr.w   cb_scan_files
        clr.w   ldr_cb_sel
.cb_draw:
        bsr.w   bm_draw_bg
        move.w  #14,d0
        moveq   #14,d1
        move.w  #292,d2
        move.w  #172,d3
        moveq   #10,d4
        moveq   #6,d5
        bsr.w   bm_box
        move.w  #16,d0
        moveq   #16,d1
        move.w  #288,d2
        moveq   #12,d3
        moveq   #12,d4
        bsr.w   bm_fill_rect
        lea     str_cb_hdr_c(pc),a0
        tst.b   ldr_drive_a
        beq.s   .cb_hdr
        lea     str_cb_hdr_a(pc),a0
.cb_hdr:
        move.w  #24,d0
        moveq   #19,d1
        moveq   #7,d2
        bsr.w   bm_str

        move.w  ldr_cb_cnt(pc),d7
        bne.s   .cb_list
        lea     str_cb_none(pc),a0
        move.w  #56,d0
        moveq   #84,d1
        moveq   #6,d2
        bsr.w   bm_str
        bra.w   .cb_foot

.cb_list:
        cmpi.w  #11,d7
        ble.s   .cb_cnt_ok
        moveq   #11,d7
.cb_cnt_ok:
        moveq   #0,d6
.cb_lp:
        move.w  d6,d1
        mulu.w  #11,d1
        addi.w  #36,d1
        cmp.w   ldr_cb_sel(pc),d6
        bne.s   .cb_uns
        move.w  #20,d0
        move.w  d1,d3
        subq.w  #1,d1
        move.w  #280,d2
        moveq   #10,d3
        moveq   #6,d4
        bsr.w   bm_fill_rect
        move.w  d6,d1
        mulu.w  #11,d1
        addi.w  #36,d1
        moveq   #10,d2
        bra.s   .cb_rowtxt
.cb_uns:
        moveq   #7,d2
.cb_rowtxt:
        move.w  d6,d0
        lsl.w   #5,d0                   ; 32 B per entry: fname(14) + title(16) + nc(1) + pad(1)
        lea     ldr_cb_list,a0
        adda.w  d0,a0
        move.l  a0,-(sp)
        move.w  #26,d0
        bsr.w   bm_str                  ; filename
        movea.l (sp)+,a0
        lea     14(a0),a0
        move.l  a0,-(sp)
        move.w  #116,d0
        bsr.w   bm_str                  ; pack title
        movea.l (sp)+,a0
        moveq   #0,d0
        move.b  16(a0),d0               ; num_courses 1..4
        addi.b  #'0',d0
        lea     ldr_tmp_str,a1
        move.b  d0,(a1)
        move.b  #'C',1(a1)
        clr.b   2(a1)
        movea.l a1,a0
        move.w  #268,d0
        bsr.w   bm_str
        addq.w  #1,d6
        cmp.w   d7,d6
        blt.w   .cb_lp

.cb_foot:
        lea     str_cb_hint(pc),a0
        move.w  #24,d0
        move.w  #170,d1
        moveq   #11,d2
        bsr.w   bm_str

.cb_key:
        move.w  #2,-(sp)
        move.w  #2,-(sp)
        trap    #13
        addq.l  #4,sp
        move.l  d0,d1
        swap    d1
        cmpi.b  #$01,d1                 ; ESC
        beq.w   .cb_cancel
        cmpi.b  #'a',d0
        beq.s   .cb_drva
        cmpi.b  #'A',d0
        beq.s   .cb_drva
        cmpi.b  #'c',d0
        beq.s   .cb_drvc
        cmpi.b  #'C',d0
        beq.s   .cb_drvc
        tst.w   ldr_cb_cnt
        beq.s   .cb_key
        cmpi.b  #$48,d1
        beq.s   .cb_up
        cmpi.b  #$50,d1
        beq.s   .cb_dn
        cmpi.b  #$1c,d1
        beq.s   .cb_load
        cmpi.b  #' ',d0
        beq.s   .cb_load
        bra.s   .cb_key
.cb_drva:
        move.b  #1,ldr_drive_a
        bra.w   .cb_rescan
.cb_drvc:
        clr.b   ldr_drive_a
        bra.w   .cb_rescan
.cb_up:
        subq.w  #1,ldr_cb_sel
        bpl.w   .cb_draw
        move.w  ldr_cb_cnt(pc),d0
        subq.w  #1,d0
        move.w  d0,ldr_cb_sel
        bra.w   .cb_draw
.cb_dn:
        addq.w  #1,ldr_cb_sel
        move.w  ldr_cb_cnt(pc),d0
        cmp.w   ldr_cb_sel,d0
        bgt.w   .cb_draw
        clr.w   ldr_cb_sel
        bra.w   .cb_draw
.cb_load:
        bsr.w   cb_build_path
        lea     ldr_path_buf,a0
        lea     ldr_shc_buf,a1
        move.l  #SHC_MAX_SZ,d0
        bsr.w   gemdos_load
        tst.l   d0
        ble.w   .cb_draw
        lea     ldr_shc_buf,a0
        bsr.w   shc_validate
        tst.l   d0
        bne.w   .cb_draw
        movem.l (sp)+,d3-d7/a2-a6
        moveq   #0,d0
        rts
.cb_cancel:
        movem.l (sp)+,d3-d7/a2-a6
        moveq   #-1,d0
        rts

cb_build_path:
        lea     ldr_path_buf,a0
        lea     str_pfx_c(pc),a1
        tst.b   ldr_drive_a
        beq.s   .cbp_cp
        lea     str_pfx_a(pc),a1
        tst.b   ldr_drive_a_root
        beq.s   .cbp_cp
        lea     str_pfx_ar(pc),a1
.cbp_cp:
        move.b  (a1)+,(a0)+
        bne.s   .cbp_cp
        subq.l  #1,a0
        move.w  ldr_cb_sel(pc),d0
        lsl.w   #5,d0
        lea     ldr_cb_list,a1
        adda.w  d0,a1
.cbp_fn:
        move.b  (a1)+,(a0)+
        bne.s   .cbp_fn
        rts

cb_scan_files:
        movem.l d3-d6/a2-a4,-(sp)
        clr.w   ldr_cb_cnt
        clr.b   ldr_drive_a_root
        ; Set DTA
        pea     ldr_dta
        move.w  #$1a,-(sp)              ; Fsetdta
        trap    #1
        addq.l  #6,sp

        lea     str_glob_c(pc),a3
        tst.b   ldr_drive_a
        beq.s   .cs_go
        lea     str_glob_a(pc),a3
.cs_go:
        clr.w   -(sp)
        move.l  a3,-(sp)
        move.w  #$4e,-(sp)              ; Fsfirst
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        beq.s   .cs_loop
        ; Fallback on A:\ root if A:\COURSES\ empty
        tst.b   ldr_drive_a
        beq.w   .cs_done
        tst.b   ldr_drive_a_root
        bne.w   .cs_done
        move.b  #1,ldr_drive_a_root
        lea     str_glob_ar(pc),a3
        clr.w   -(sp)
        move.l  a3,-(sp)
        move.w  #$4e,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bne.w   .cs_done

.cs_loop:
        cmpi.w  #SHC_MAX_FILES,ldr_cb_cnt
        bge.w   .cs_done
        ; Skip _TEST.SHC
        lea     ldr_dta+30,a0
        cmpi.b  #'_',(a0)
        beq.w   .cs_next
        ; Copy filename into slot
        move.w  ldr_cb_cnt(pc),d0
        lsl.w   #5,d0
        lea     ldr_cb_list,a2
        adda.w  d0,a2
        moveq   #12,d1
.cs_fn: move.b  (a0)+,(a2)+
        dbeq    d1,.cs_fn
        clr.b   (a2)
        ; Build full path & read 64-byte SHC1 header
        move.w  ldr_cb_cnt(pc),ldr_cb_sel
        bsr.w   cb_build_path
        lea     ldr_path_buf,a0
        lea     ldr_shc_hdr,a1
        moveq   #SHC_HDR_SZ,d0
        bsr.w   gemdos_load
        cmpi.l  #SHC_HDR_SZ,d0
        bne.s   .cs_next
        lea     ldr_shc_hdr,a0
        cmpi.l  #'SHC1',(a0)
        bne.s   .cs_next
        move.w  ldr_cb_cnt(pc),d0
        lsl.w   #5,d0
        lea     ldr_cb_list+14,a2
        adda.w  d0,a2
        lea     8(a0),a1
        moveq   #14,d1
.cs_ti: move.b  (a1)+,(a2)+
        dbra    d1,.cs_ti
        clr.b   (a2)+
        move.b  6(a0),(a2)              ; num_courses
        addq.w  #1,ldr_cb_cnt
.cs_next:
        move.w  #$4f,-(sp)              ; Fsnext
        trap    #1
        addq.l  #2,sp
        tst.l   d0
        beq.w   .cs_loop
.cs_done:
        clr.w   ldr_cb_sel
        movem.l (sp)+,d3-d6/a2-a4
        rts

; ---------------------------------------------------------------------------
; Boot Menu 4-plane ST-Low graphics (zero BIOS/VT-52 flicker)
; ---------------------------------------------------------------------------
bm_draw_bg:
        movem.l d0-d5/a0,-(sp)
        ; Fill whole screen with dark slate/navy (color 8 = $003 -> p3=1 only)
        movea.l ldr_scr(pc),a0
        move.w  #4000-1,d0
        move.l  #$00000000,d1
        move.l  #$0000ffff,d2
.bg_lp: move.l  d1,(a0)+
        move.l  d2,(a0)+
        dbra    d0,.bg_lp
        ; Top & bottom checkered racing stripes (y=0..7 and y=192..199, colors 4/7)
        moveq   #0,d1
        bsr.s   .bm_checker
        move.w  #192,d1
        bsr.s   .bm_checker
        movem.l (sp)+,d0-d5/a0
        rts
.bm_checker:
        moveq   #0,d5
.ch_y:  moveq   #0,d0
.ch_x:  move.w  d0,d4
        lsr.w   #3,d4
        move.w  d5,d3
        lsr.w   #2,d3
        add.w   d3,d4
        btst    #0,d4
        beq.s   .ch_w
        moveq   #4,d4
        bra.s   .ch_go
.ch_w:  moveq   #7,d4
.ch_go: moveq   #8,d2
        moveq   #1,d3
        move.w  d1,-(sp)
        add.w   d5,d1
        bsr.w   bm_fill_rect
        move.w  (sp)+,d1
        addq.w  #8,d0
        cmpi.w  #320,d0
        blt.s   .ch_x
        addq.w  #1,d5
        cmpi.w  #8,d5
        blt.s   .ch_y
        rts

; Fast horizontal span fill: d0=x1, d2=x2 (inclusive), d1=y, d4=color (0..15)
bm_hline:
        movem.l d0-d7/a0-a1,-(sp)
        cmpi.w  #199,d1
        bhi.w   .hl_r
        tst.w   d0
        bpl.s   .hl_x0
        moveq   #0,d0
.hl_x0: cmpi.w  #319,d2
        ble.s   .hl_x1
        move.w  #319,d2
.hl_x1: cmp.w   d2,d0
        bgt.w   .hl_r
        movea.l ldr_scr(pc),a0
        move.w  d1,d3
        mulu.w  #160,d3
        adda.w  d3,a0
        move.w  d0,d5
        lsr.w   #4,d5
        move.w  d2,d6
        lsr.w   #4,d6
        move.w  d5,d3
        lsl.w   #3,d3
        adda.w  d3,a0
        move.w  d0,d3
        andi.w  #15,d3
        move.w  #$ffff,d0
        lsr.w   d3,d0
        move.w  d2,d3
        andi.w  #15,d3
        moveq   #15,d7
        sub.w   d3,d7
        move.w  #$ffff,d3
        lsl.w   d7,d3
        cmp.w   d5,d6
        bne.s   .hl_multi
        and.w   d3,d0
        bsr.s   .hl_masked
        bra.s   .hl_r
.hl_multi:
        bsr.s   .hl_masked
        addq.l  #8,a0
        addq.w  #1,d5
        cmp.w   d6,d5
        bge.s   .hl_end
        moveq   #0,d1
        btst    #0,d4
        beq.s   .mp1
        ori.l   #$ffff0000,d1
.mp1:   btst    #1,d4
        beq.s   .mp2
        ori.w   #$ffff,d1
.mp2:   moveq   #0,d2
        btst    #2,d4
        beq.s   .mp3
        ori.l   #$ffff0000,d2
.mp3:   btst    #3,d4
        beq.s   .mp4
        ori.w   #$ffff,d2
.mp4:   move.w  d6,d7
        sub.w   d5,d7
        subq.w  #1,d7
.hl_ml: move.l  d1,(a0)+
        move.l  d2,(a0)+
        dbra    d7,.hl_ml
.hl_end:
        move.w  d3,d0
        bsr.s   .hl_masked
.hl_r:  movem.l (sp)+,d0-d7/a0-a1
        rts
.hl_masked:
        move.w  d0,d7
        not.w   d7
        btst    #0,d4
        bne.s   .hm0
        and.w   d7,(a0)
        bra.s   .hm1c
.hm0:   or.w    d0,(a0)
.hm1c:  btst    #1,d4
        bne.s   .hm1
        and.w   d7,2(a0)
        bra.s   .hm2c
.hm1:   or.w    d0,2(a0)
.hm2c:  btst    #2,d4
        bne.s   .hm2
        and.w   d7,4(a0)
        bra.s   .hm3c
.hm2:   or.w    d0,4(a0)
.hm3c:  btst    #3,d4
        bne.s   .hm3
        and.w   d7,6(a0)
        rts
.hm3:   or.w    d0,6(a0)
        rts

; bm_fill_rect: d0=x, d1=y, d2=w, d3=h, d4=color (0..15)
bm_fill_rect:
        movem.l d0-d3/d5-d6,-(sp)
        tst.w   d2
        ble.s   .bfr_ret
        tst.w   d3
        ble.s   .bfr_ret
        move.w  d2,d6
        add.w   d0,d6
        subq.w  #1,d6
        move.w  d3,d5
        subq.w  #1,d5
        move.w  d6,d2
.bfr_y:
        bsr.w   bm_hline
        addq.w  #1,d1
        dbra    d5,.bfr_y
.bfr_ret:
        movem.l (sp)+,d0-d3/d5-d6
        rts

bm_plot_px:
        movem.l d0-d3/a0,-(sp)
        cmpi.w  #319,d5
        bhi.s   .bp_ret
        cmpi.w  #199,d1
        bhi.s   .bp_ret
        movea.l ldr_scr(pc),a0
        move.w  d1,d0
        mulu.w  #160,d0
        adda.w  d0,a0
        move.w  d5,d0
        lsr.w   #1,d0
        andi.w  #$fff8,d0
        adda.w  d0,a0
        move.w  d5,d0
        not.w   d0
        andi.w  #15,d0
        moveq   #0,d2
        bset    d0,d2
        move.w  d2,d3
        not.w   d3
        btst    #0,d4
        bne.s   .bp0
        and.w   d3,(a0)
        bra.s   .bp1c
.bp0:   or.w    d2,(a0)
.bp1c:  btst    #1,d4
        bne.s   .bp1
        and.w   d3,2(a0)
        bra.s   .bp2c
.bp1:   or.w    d2,2(a0)
.bp2c:  btst    #2,d4
        bne.s   .bp2
        and.w   d3,4(a0)
        bra.s   .bp3c
.bp2:   or.w    d2,4(a0)
.bp3c:  btst    #3,d4
        bne.s   .bp3
        and.w   d3,6(a0)
        bra.s   .bp_ret
.bp3:   or.w    d2,6(a0)
.bp_ret:
        movem.l (sp)+,d0-d3/a0
        rts

; bm_box: d0=x, d1=y, d2=w, d3=h, d4=fill, d5=border
bm_box:
        movem.l d0-d5,-(sp)
        bsr.w   bm_fill_rect
        movem.l (sp),d0-d5
        move.w  d5,d4
        moveq   #1,d3
        bsr.w   bm_fill_rect            ; top
        movem.l (sp),d0-d5
        add.w   d3,d1
        subq.w  #1,d1
        move.w  d5,d4
        moveq   #1,d3
        bsr.w   bm_fill_rect            ; bottom
        movem.l (sp),d0-d5
        move.w  d5,d4
        moveq   #1,d2
        bsr.w   bm_fill_rect            ; left
        movem.l (sp),d0-d5
        add.w   d2,d0
        subq.w  #1,d0
        move.w  d5,d4
        moveq   #1,d2
        bsr.w   bm_fill_rect            ; right
        movem.l (sp)+,d0-d5
        rts

; bm_str / bm_str_2x: a0=cstr, d0=x, d1=y, d2=color (5x7 bitmap font in 6x8 cells)
bm_str:
        movem.l d0-d7/a0-a2,-(sp)
        move.w  d2,d4
.bs_ch:
        moveq   #0,d3
        move.b  (a0)+,d3
        beq.s   .bs_end
        cmpi.b  #' ',d3
        blo.s   .bs_sp
        cmpi.b  #'_',d3
        bhi.s   .bs_sp
        subi.b  #' ',d3
        mulu.w  #5,d3
        lea     bm_font5(pc),a2
        adda.w  d3,a2
        move.w  d0,d5
        moveq   #4,d6                   ; 5 columns
.bs_col:
        move.b  (a2)+,d7                ; 7 vertical bits (bit 0 = top)
        move.w  d1,-(sp)
        moveq   #6,d3
.bs_row:
        lsr.b   #1,d7
        bcc.s   .bs_nr
        bsr.w   bm_plot_px
.bs_nr: addq.w  #1,d1
        dbra    d3,.bs_row
        move.w  (sp)+,d1
        addq.w  #1,d5
        dbra    d6,.bs_col
.bs_sp: addq.w  #6,d0
        bra.s   .bs_ch
.bs_end:
        movem.l (sp)+,d0-d7/a0-a2
        rts

bm_str_2x:
        movem.l d0-d7/a0-a2,-(sp)
        move.w  d2,d4
.b2_ch:
        moveq   #0,d3
        move.b  (a0)+,d3
        beq.s   .b2_end
        cmpi.b  #' ',d3
        blo.s   .b2_sp
        cmpi.b  #'_',d3
        bhi.s   .b2_sp
        subi.b  #' ',d3
        mulu.w  #5,d3
        lea     bm_font5(pc),a2
        adda.w  d3,a2
        move.w  d0,d5
        moveq   #4,d6
.b2_col:
        move.b  (a2)+,d7
        move.w  d1,-(sp)
        moveq   #6,d3
.b2_row:
        lsr.b   #1,d7
        bcc.s   .b2_nr
        bsr.w   bm_plot_px
        addq.w  #1,d5
        bsr.w   bm_plot_px
        addq.w  #1,d1
        bsr.w   bm_plot_px
        subq.w  #1,d5
        bsr.w   bm_plot_px
        subq.w  #1,d1
.b2_nr: addq.w  #2,d1
        dbra    d3,.b2_row
        move.w  (sp)+,d1
        addq.w  #2,d5
        dbra    d6,.b2_col
.b2_sp: addi.w  #12,d0
        bra.s   .b2_ch
.b2_end:
        movem.l (sp)+,d0-d7/a0-a2
        rts

; ---------------------------------------------------------------------------
; compile_shc_into_game: compiles ldr_shc_buf directly into staged HANGON.GAM
;   (runs before install_rt_and_boot; Course 3 goes into SHC_SLOT3 $0e3a00
;    inside rt_boot_finish right after step 7 clears free 1 MB gap!)
; ---------------------------------------------------------------------------
compile_shc_into_game:
        movem.l d0-d7/a0-a6,-(sp)
        clr.b   ldr_has_slot3
        lea     ldr_shc_buf,a5
        movea.l ldr_gam_src(pc),a4
        suba.l  #GAME_BASE,a4           ; a4 + game_ram_addr = staged address!

        ; 1. Copy stock Africa 330-byte high-score table -> SHC_HISCORE ($016860)
        ;    and shared 8-word base palette -> SHC_PAL_ADDR ($016720)
        lea     ($015a8e).l,a0
        adda.l  a4,a0
        lea     (SHC_HISCORE).l,a1
        adda.l  a4,a1
        move.w  #SHC_HISCORE_LEN-1,d0
.cp_hi: move.b  (a0)+,(a1)+
        dbra    d0,.cp_hi

        lea     (SHC_PAL_ADDR).l,a1
        adda.l  a4,a1
        lea     shc_base_pal(pc),a0
        moveq   #3,d0
.cp_bp: move.l  (a0)+,(a1)+
        dbra    d0,.cp_bp

        ; 2. Populate SHC_CFG_ADDR ($016730)
        lea     (SHC_CFG_ADDR).l,a1
        adda.l  a4,a1
        moveq   #3,d0
.clr_cf:
        clr.l   (a1)+
        dbra    d0,.clr_cf

        ; Determine test mode & num_courses
        move.b  ldr_test_mode(pc),d6    ; 0=normal, 1=test full, 2=test single stage
        moveq   #0,d7
        move.b  6(a5),d7                ; num_courses (1..4)
        tst.b   d6
        beq.s   .norm_nc
        moveq   #1,d7                   ; Test Drive compiles target course into slot 0!
.norm_nc:
        lea     (SHC_CFG_ADDR).l,a3
        adda.l  a4,a3
        move.b  $1c(a5),8(a3)           ; test_music
        move.b  d7,9(a3)                ; effective num_courses
        move.b  d6,10(a3)               ; test_mode

        ; Compile each course 0..d7-1 (Course 3 goes into loader temp buf -> copied after step 7!)
        moveq   #0,d5
.crs_lp:
        ; Source course record in SHC1
        moveq   #0,d0
        move.b  d5,d0
        moveq   #0,d4                   ; start_stage = 0
        tst.b   d6
        beq.s   .src_ok
        move.b  $19(a5),d0              ; test_course
        cmpi.b  #2,d6
        bne.s   .src_ok
        move.b  $1a(a5),d4              ; test_stage
.src_ok:
        lsl.w   #8,d0
        lsl.w   #2,d0                   ; * 1024
        lea     SHC_HDR_SZ(a5,d0.w),a2  ; a2 = source course record

        ; Destination RAM address & staged pointer
        move.w  d5,d0
        lsl.w   #2,d0
        lea     shc_slot_addrs(pc),a0
        move.l  (a0,d0.w),d3            ; d3 = target GAME RAM addr
        cmpi.w  #3,d5
        bne.s   .dst_gam
        lea     ldr_slot3_buf,a1        ; hold Course 3 until rt_boot_finish clears $04828e..$0ec000!
        st.b    ldr_has_slot3
        bra.s   .dst_ok
.dst_gam:
        movea.l d3,a1
        adda.l  a4,a1
.dst_ok:
        ; Record timer bytes into SHC_CFG_ADDR
        move.b  $22(a2),0(a3,d5.w)      ; init_time
        move.b  $23(a2),4(a3,d5.w)      ; stage_bonus

        ; Call shc_compile_one: a2=src_rec, a1=dst_buf, d3=game_ram_base, d4=start_stage
        bsr.w   shc_compile_one

        ; Point $7512 + d5*4 to d3
        move.w  d5,d0
        lsl.w   #2,d0
        lea     ($007512).l,a0
        adda.l  a4,a0
        move.l  d3,(a0,d0.w)

        addq.w  #1,d5
        cmp.w   d7,d5
        blt.w   .crs_lp

        ; Fill unused $7512 slots with Course 0 pointer
        lea     ($007512).l,a0
        adda.l  a4,a0
        move.l  (a0),d0
.fill_7512:
        cmpi.w  #4,d5
        bge.s   .f7_ok
        move.w  d5,d1
        lsl.w   #2,d1
        move.l  d0,(a0,d1.w)
        addq.w  #1,d5
        bra.s   .fill_7512
.f7_ok:

        ; 3. Patch per-stage biome switch ($0037ae: bra.s $37bc = $600c)
        lea     ($0037ae).l,a0
        adda.l  a4,a0
        move.w  #$600c,(a0)

        ; 4. Patch timer init hook ($001578: 6 B clr.b $7875.l -> jmp SHC_HOOK_BASE)
        lea     (SHC_HOOK_BASE).l,a1
        adda.l  a4,a1
        ; Copy hook blob & relocate absolute target offsets
        lea     shc_hooks_start(pc),a0
        move.w  #(shc_hooks_end-shc_hooks_start)/2-1,d0
.cp_hk: move.w  (a0)+,(a1)+
        dbra    d0,.cp_hk

        lea     ($001578).l,a0
        adda.l  a4,a0
        move.w  #$4ef9,(a0)
        move.l  #SHC_HOOK_BASE,2(a0)

        ; 5. For 1..3-course packs, patch course-select wrap ($0dae..$0db7 -> jmp hk_wrap)
        cmpi.w  #4,d7
        bge.s   .no_wrap
        lea     ($000dae).l,a0
        adda.l  a4,a0
        move.w  #$4ef9,(a0)+
        move.l  #SHC_HOOK_BASE+(hk_wrap-shc_hooks_start),(a0)+
        move.l  #$4e714e71,(a0)
.no_wrap:

        ; 6. Direct launch for Test Drive only ($000904: 6 B -> jmp hk_start)
        tst.b   d6
        beq.s   .no_direct
        lea     ($000904).l,a0
        adda.l  a4,a0
        move.w  #$4ef9,(a0)+
        move.l  #SHC_HOOK_BASE+(hk_start-shc_hooks_start),(a0)
.no_direct:

        ; 7. Test Drive ESC (warm reset) / R (instant restart) / P (pause) hooks
        tst.b   d6
        beq.s   .no_test_hk
        lea     ($0026dc).l,a0
        adda.l  a4,a0
        move.w  #$4ef9,(a0)+
        move.l  #SHC_HOOK_BASE+(hk_pause-shc_hooks_start),(a0)
        ; Note: $0065fc (Time Over) is bra.w $66ae, so patching $0066ae catches both!
        lea     ($0066ae).l,a0
        adda.l  a4,a0
        move.w  #$4ef9,(a0)+
        move.l  #SHC_HOOK_BASE+(hk_end-shc_hooks_start),(a0)
.no_test_hk:

        movem.l (sp)+,d0-d7/a0-a6
        rts

; shc_compile_one: a2=src SHC course rec, a1=dst buffer, d3=game RAM base, d4=start_stage
shc_compile_one:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l a1,a6                   ; dst base
        moveq   #0,d5
        move.b  $20(a2),d5              ; total stages
        sub.w   d4,d5                   ; effective nstg
        cmpi.w  #1,d5
        bge.s   .co_st_ok
        moveq   #1,d5
.co_st_ok:
        ; Header at +$00..+$33 (52 B); variable payload starts at +$34
        lea     $34(a6),a0              ; write cursor inside dst
        move.l  a0,d0
        sub.l   a6,d0
        add.l   d3,d0                   ; game RAM addr of +$00 string
        move.l  d0,$00(a6)

        ; Progress bar pairs: max(0, min(12, nstg-6))
        move.w  d5,d1
        subq.w  #6,d1
        bpl.s   .co_p0
        moveq   #0,d1
.co_p0: cmpi.w  #12,d1
        ble.s   .co_p1
        moveq   #12,d1
.co_p1: tst.w   d1
        beq.s   .co_bar_done
        subq.w  #1,d1
.co_bar:
        move.b  #$5b,(a0)+
        move.b  #$5c,(a0)+
        dbra    d1,.co_bar
.co_bar_done:
        move.b  #$47,(a0)+
        move.b  #$80,(a0)+
        move.b  #$16,(a0)+
        move.b  #$06,(a0)+
        move.b  #$01,(a0)+
        ; +$04 points here (" 1000000")
        move.l  a0,d0
        sub.l   a6,d0
        add.l   d3,d0
        move.l  d0,$04(a6)
        lea     str_hud_1m(pc),a3
.co_1m: move.b  (a3)+,(a0)+
        bne.s   .co_1m
        subq.l  #1,a0
        move.b  #$81,(a0)+
        move.b  #$16,(a0)+
        move.b  #$09,(a0)+
        move.b  #$03,(a0)+
        ; Course name (if start_stage > 0, prefix "Sxx ", clamp total <= 8 chars)
        moveq   #7,d1
        tst.w   d4
        beq.s   .co_nm
        move.b  #'S',(a0)+
        move.w  d4,d0
        addq.w  #1,d0
        ext.l   d0
        divu.w  #10,d0
        addi.b  #'0',d0
        move.b  d0,(a0)+
        swap    d0
        addi.b  #'0',d0
        move.b  d0,(a0)+
        move.b  #' ',(a0)+
        moveq   #3,d1
.co_nm: lea     $00(a2),a3
.co_nc: move.b  (a3)+,d0
        beq.s   .co_nend
        move.b  d0,(a0)+
        dbra    d1,.co_nc
.co_nend:
        clr.b   (a0)+

        ; +$08 subtitle string
        move.l  a0,d0
        sub.l   a6,d0
        add.l   d3,d0
        move.l  d0,$08(a6)
        move.b  #$16,(a0)+
        move.b  #$89,(a0)+
        move.b  #$07,(a0)+
        move.b  #$82,(a0)+
        lea     $10(a2),a3
        moveq   #14,d1
.co_sb: move.b  (a3)+,d0
        beq.s   .co_sbe
        move.b  d0,(a0)+
        dbra    d1,.co_sb
.co_sbe:
        lea     str_rank_hdr(pc),a3
.co_rh: move.b  (a3)+,(a0)+
        bne.s   .co_rh
        ; Even-align cursor
        move.l  a0,d0
        btst    #0,d0
        beq.s   .co_al1
        clr.b   (a0)+
.co_al1:
        ; +$0c shared high-score table, +$14 shared 8-word base palette
        move.l  #SHC_HISCORE,$0c(a6)
        move.l  #SHC_PAL_ADDR,$14(a6)

        ; +$10 best-time buffer (nstg * 4 B of $ff)
        move.l  a0,d0
        sub.l   a6,d0
        add.l   d3,d0
        move.l  d0,$10(a6)
        move.w  d5,d1
        subq.w  #1,d1
.co_bt: move.l  #$ffffffff,(a0)+
        dbra    d1,.co_bt

        ; +$18 per-stage themes (nstg * 14 B)
        move.l  a0,d0
        sub.l   a6,d0
        add.l   d3,d0
        move.l  d0,$18(a6)
        move.w  d4,d0
        mulu.w  #14,d0
        lea     $30(a2,d0.w),a3
        move.w  d5,d1
        mulu.w  #14,d1
        subq.w  #1,d1
.co_th: move.b  (a3)+,(a0)+
        dbra    d1,.co_th

        ; +$1c road segments ((nstg * 8 + 2) * 2 B + run-out $ff,$00,$ff,$00)
        move.l  a0,d0
        sub.l   a6,d0
        add.l   d3,d0
        move.l  d0,$1c(a6)
        move.w  d4,d0
        lsl.w   #4,d0                   ; start_stage * 8 * 2
        lea     $174(a2),a3
        adda.w  d0,a3
        move.w  d5,d1
        lsl.w   #4,d1                   ; nstg * 8 * 2 bytes
        subq.w  #1,d1
.co_rd: move.b  (a3)+,(a0)+
        dbra    d1,.co_rd
        move.b  #$ff,(a0)+
        clr.b   (a0)+
        move.b  #$ff,(a0)+
        clr.b   (a0)+

        ; +$20 scenery patterns (nstg * 8 + 2 B)
        move.l  a0,d0
        sub.l   a6,d0
        add.l   d3,d0
        move.l  d0,$20(a6)
        move.w  d4,d0
        lsl.w   #3,d0
        lea     $294(a2),a3
        adda.w  d0,a3
        move.w  d5,d1
        lsl.w   #3,d1
        subq.w  #1,d1
.co_pt: move.b  (a3)+,(a0)+
        dbra    d1,.co_pt
        clr.b   (a0)+
        clr.b   (a0)+

        ; +$24 per-stage sprite slots (nstg * 9 B: 1,s1, 2,s2, 3,s3, 4,s4, $ff)
        move.l  a0,d0
        sub.l   a6,d0
        add.l   d3,d0
        move.l  d0,$24(a6)
        move.w  d4,d0
        lsl.w   #2,d0
        lea     $12c(a2),a3
        adda.w  d0,a3
        move.w  d5,d1
        subq.w  #1,d1
.co_sl: move.b  #1,(a0)+
        move.b  (a3)+,(a0)+
        move.b  #2,(a0)+
        move.b  (a3)+,(a0)+
        move.b  #3,(a0)+
        move.b  (a3)+,(a0)+
        move.b  #4,(a0)+
        move.b  (a3)+,(a0)+
        move.b  #$ff,(a0)+
        dbra    d1,.co_sl

        ; +$28 num_stages.l, +$2c crowd_id.l, +$30 dummy preload ptr
        move.l  d5,$28(a6)
        moveq   #0,d0
        move.b  $21(a2),d0
        move.l  d0,$2c(a6)
        move.l  a0,d0
        sub.l   a6,d0
        add.l   d3,d0
        move.l  d0,$30(a6)
        move.b  #$ff,(a0)+
        move.b  #$ff,(a0)+
        move.b  #$ff,(a0)+
        clr.b   (a0)+

        movem.l (sp)+,d0-d7/a0-a6
        rts

; Relocatable hook blob copied to SHC_HOOK_BASE ($016740)
        even
shc_hooks_start:
; +$00: hk_timer (replaces $1578: sets per-course init_time & stage_bonus, runs clr.b $7875.w)
hk_timer:
        moveq   #0,d0
        move.b  $7522.w,d0
        andi.w  #3,d0
        lea     SHC_CFG_ADDR.l,a0
        move.b  0(a0,d0.w),$1592.w
        move.b  4(a0,d0.w),$6437.w
        clr.b   $7875.w
        jmp     $157e.w

; hk_wrap (replaces $0dae..$0db7 for 2..3-course packs)
hk_wrap:
        addq.b  #1,d5
        cmp.b   (SHC_CFG_ADDR+9).l,d5
        bcs.s   .hw_ok
        moveq   #0,d5
.hw_ok: jmp     $0d2e.w

; hk_start (replaces $1530 for 1-course / Test Drive direct launch)
hk_start:
        lea     $0900.w,a7
        clr.b   $7522.w
        clr.b   $761e.w
        clr.b   $761f.w
        tst.b   (SHC_CFG_ADDR+10).l
        beq.s   .hs_mus
        st.b    $8293.l
        move.b  (SHC_CFG_ADDR+8).l,$7523.w
        jmp     $0f86.w
.hs_mus:
        jmp     $0dd0.w

; hk_pause (replaces $26dc during Test Drive: ESC=warm reset to editor, R=instant restart, P=pause)
hk_pause:
        tst.b   $75ab.w                 ; ESC scancode $01
        bne.s   hk_reset
        tst.b   $75bd.w                 ; R scancode $13
        bne.s   hk_restart
        tst.b   $75c3.w                 ; P scancode $19
        bne.s   .hp_do
        rts
.hp_do:
        move.b  $7875.w,d0
        move.w  d0,-(sp)
        clr.b   $7875.w
        movem.l d0-d7/a0-a4,-(sp)
        moveq   #0,d0
        moveq   #1,d6
        moveq   #0,d7
        jsr     $2010.w
        movem.l (sp)+,d0-d7/a0-a4
.hp_rel:
        tst.b   $75c3.w
        bne.s   .hp_rel
.hp_wt:
        tst.b   $75ab.w
        bne.s   hk_reset
        tst.b   $75bd.w
        bne.w   hk_restart
        tst.b   $75c3.w
        beq.s   .hp_wt
.hp_rel2:
        tst.b   $75c3.w
        bne.s   .hp_rel2
        move.w  (sp)+,d0
        move.b  d0,$7875.w
        rts

hk_restart:
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        beq.s   .hr_notb
        jsr     RT_BASE+(rt_tb_exit-rt_start)
.hr_notb:
        move.b  #$81,d0
        jsr     $5e80.w
        lea     $0900.w,a7
        move.b  (SHC_CFG_ADDR+8).l,$7523.w
        jmp     $0f86.w

hk_reset:
        trap    #0
        move.w  #$2700,sr
        move.b  #8,$ffff8800.w
        clr.b   $ffff8802.w
        move.b  #9,$ffff8800.w
        clr.b   $ffff8802.w
        move.b  #10,$ffff8800.w
        clr.b   $ffff8802.w
        ifd     ARCADE_2MB
        jsr     RT_2MB_EXT+(rt2_stop_dma-rt2_start)
        endc
        clr.b   $fffffa07.w
        clr.b   $fffffa09.w
        clr.b   $fffffa13.w
        clr.b   $fffffa15.w
        clr.b   $fffffa1b.w
        clr.l   $0420.w                 ; force clean TOS reset (no stale phystop/cookies)
        clr.l   $0426.w                 ; clear resvalid (no stale HDDRIVER resvector jump!)
        movea.l $0004.w,a0
        jmp     (a0)

; hk_end (Time Over / Course Clear during Test Drive: ESC -> editor, R/Space/Fire -> restart)
hk_end:
        move.b  #$81,d0
        jsr     $5e80.w
.he_wt:
        tst.b   $75ab.w
        bne.s   hk_reset
        tst.b   $75bd.w
        bne.w   hk_restart
        tst.b   $75e3.w                 ; Space scancode $39
        bne.w   hk_restart
        tst.b   $761f.w                 ; Fire
        bne.w   hk_restart
        tst.b   $7641.w                 ; Joy fire
        bmi.w   hk_restart
        bra.s   .he_wt
        even
shc_hooks_end:

shc_slot_addrs:
        dc.l    SHC_SLOT0, SHC_SLOT1, SHC_SLOT2, SHC_SLOT3
shc_base_pal:
        dc.w    $0530,$0334,$0005,$0556,$0346,$0420,$0030,$0563
str_hud_1m:
        dc.b    " 1000000",0
str_rank_hdr:
        dc.b    $16,$82,$09,$83,"RANK  SCORE  NAME   TIME",0
        even

; ---------------------------------------------------------------------------
; gemdos_load: a0 = filename, a1 = dest, d0 = max bytes -> d0 = bytes read (<0 err)
; ---------------------------------------------------------------------------
gemdos_load:
        movem.l d3-d4/a3,-(sp)
        move.l  d0,d4
        movea.l a1,a3
        clr.w   -(sp)                   ; read-only
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        move.l  d0,d3
        bmi.s   .gl_done
        move.l  a3,-(sp)
        move.l  d4,-(sp)
        move.w  d3,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d4
        move.w  d3,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        move.l  d4,d0
.gl_done:
        movem.l (sp)+,d3-d4/a3
        rts

; ---------------------------------------------------------------------------
; detect_hw (Supervisor): read _VDO, _MCH, _CPU, phystop, Blitter, DMA
; ---------------------------------------------------------------------------
detect_hw:
        move.l  $042e.w,hw_phystop
        clr.l   hw_vdo
        clr.l   hw_mch
        clr.l   hw_cpu
        move.l  $5a0.w,d0
        beq.s   .no_ck
        movea.l d0,a0
.ck_lp: move.l  (a0)+,d1
        beq.s   .no_ck
        move.l  (a0)+,d2
        cmpi.l  #'_VDO',d1
        bne.s   .c2
        move.l  d2,hw_vdo
        bra.s   .ck_lp
.c2:    cmpi.l  #'_MCH',d1
        bne.s   .c3
        move.l  d2,hw_mch
        bra.s   .ck_lp
.c3:    cmpi.l  #'_CPU',d1
        bne.s   .ck_lp
        move.l  d2,hw_cpu
        bra.s   .ck_lp
.no_ck:
        clr.w   hw_has_blt
        movea.l $8.w,a1
        lea     .no_blt(pc),a0
        move.l  a0,$8.w
        movea.l sp,a2
        tst.b   $ffff8a3c.w
        move.w  #1,hw_has_blt
.no_blt:
        movea.l a2,sp
        move.l  a1,$8.w

        clr.w   hw_has_dma
        movea.l $8.w,a1
        lea     .no_dma(pc),a0
        move.l  a0,$8.w
        movea.l sp,a2
        tst.b   $ffff8901.w
        move.w  #1,hw_has_dma
.no_dma:
        movea.l a2,sp
        move.l  a1,$8.w
        rts

; ---------------------------------------------------------------------------
; install_rt_and_boot (Supervisor): relocate resident runtime to RT_BASE
; ---------------------------------------------------------------------------
install_rt_and_boot:
        move.w  #$2700,sr
        lea     RT_SSP,sp

        ; Copy resident runtime code+data to RT_BASE ($0ec000)
        lea     rt_start(pc),a0
        lea     RT_BASE,a1
        move.l  #(rt_end-rt_start+3)/4-1,d0
.cp_rt: move.l  (a0)+,(a1)+
        dbra    d0,.cp_rt

        ; Enable Mega STE 16 MHz + 16 KB cache ($ff8e21=$03) safely on cold boot
        cmpi.l  #$00010010,hw_mch
        bne.s   .no_mste_turbo
        movea.l $8.w,a1
        lea     .mste_berr(pc),a0
        move.l  a0,$8.w
        movea.l sp,a2
        move.b  #$03,$ffff8e21.w
.mste_berr:
        movea.l a2,sp
        move.l  a1,$8.w
.no_mste_turbo:

        ifd     ARCADE_2MB
        ; Redirect Shifter away from TOS's 2 MB screen ($1f8000) before copying RT_2MB_EXT ($1f4000)
        lea     $ffff8200.w,a0
        move.w  #$0f00,d0
        movep.w d0,1(a0)
        cmpi.l  #$00010000,hw_vdo
        blo.s   .r2_sh_ok
        clr.b   $ffff820d.w
.r2_sh_ok:
        lea     rt2_start(pc),a0
        lea     RT_2MB_EXT,a1
        move.l  #(rt2_end-rt2_start+3)/4-1,d0
.cp_rt2:
        move.l  (a0)+,(a1)+
        dbra    d0,.cp_rt2
        move.b  ldr_aud_mode,RT_2MB_EXT+(rt2_aud_mode-rt2_start)
        endc

        ; Copy detected hardware info & boot parameters into RT_BASE vars
        move.l  hw_vdo(pc),RT_BASE+(rt_vdo-rt_start)
        move.l  hw_mch(pc),RT_BASE+(rt_mch-rt_start)
        move.l  hw_cpu(pc),RT_BASE+(rt_cpu-rt_start)
        move.l  hw_phystop(pc),RT_BASE+(rt_phystop-rt_start)
        move.w  hw_has_blt(pc),RT_BASE+(rt_has_blt-rt_start)
        move.w  hw_has_dma(pc),RT_BASE+(rt_has_dma-rt_start)
        move.l  ldr_gam_src(pc),RT_BASE+(rt_gam_src-rt_start)
        move.l  ldr_dat_src(pc),RT_BASE+(rt_dat_src-rt_start)
        move.l  ldr_dat_len(pc),RT_BASE+(rt_dat_len-rt_start)
        move.w  ldr_is_2mb(pc),RT_BASE+(rt_is_2mb-rt_start)

        ; Compute plain-STE Blitter flag (never enable on Mega STE $00010010!)
        clr.w   RT_BASE+(rt_ste_blt-rt_start)
        tst.w   hw_has_blt
        beq.s   .no_steblt
        cmpi.l  #$00010000,hw_mch
        bne.s   .no_steblt
        move.w  #1,RT_BASE+(rt_ste_blt-rt_start)
.no_steblt:

        ; Copy SHOGRAFX.DIR manifest into boot-only DIR_BUF_TMP (frees 512 B in RT_BASE)
        lea     ldr_dir_buf,a0
        lea     DIR_BUF_TMP.l,a1
        move.w  #(DIR_MAX_SZ/4)-1,d0
.cp_dir:
        move.l  (a0)+,(a1)+
        dbra    d0,.cp_dir

        ; Copy custom Course 3 buffer (if compiled) into $0eb800 (above STAGE_1M_GAM end $0eb200!)
        ; and rt_boot_finish moves it -> SHC_SLOT3 ($0e3a00) after step 7 clears free RAM.
        clr.b   RT_BASE+(rt_has_s3-rt_start)
        tst.b   ldr_has_slot3
        beq.s   .no_s3
        move.b  #1,RT_BASE+(rt_has_s3-rt_start)
        lea     ldr_slot3_buf,a0
        lea     $0eb800.l,a1
        move.w  #(1120/4)-1,d0
.cp_s3: move.l  (a0)+,(a1)+
        dbra    d0,.cp_s3
.no_s3:

        ; Zero all mutable patch state cells unconditionally
        clr.l   RT_BASE+(rt_frame_cnt-rt_start)
        clr.l   RT_BASE+(rt_rival_draws-rt_start)
        clr.l   RT_BASE+(rt_rival_sub8_draws-rt_start)
        clr.w   RT_BASE+(rt_rival_shift_mask-rt_start)
        clr.w   RT_BASE+(rt_preshift_mode-rt_start)
        clr.l   RT_BASE+(rt_rival_ptrtbl-rt_start)
        clr.l   RT_BASE+(rt_pool_end-rt_start)
        clr.w   RT_BASE+(rt_steer_rem-rt_start)
        clr.w   RT_BASE+(rt_skid_rem-rt_start)
        clr.w   RT_BASE+(rt_rival_rem-rt_start)
        clr.w   RT_BASE+(rt_recen_rem-rt_start)
        clr.w   RT_BASE+(rt_spr_fmt-rt_start)
        clr.w   RT_BASE+(rt_spr_orig_w-rt_start)
        clr.w   RT_BASE+(rt_spr_clip_start-rt_start)
        clr.w   RT_BASE+(rt_spr_clip_skip-rt_start)
        clr.w   RT_BASE+(rt_spr_pcols-rt_start)
        clr.w   RT_BASE+(rt_spr_vis10-rt_start)
        clr.w   RT_BASE+(rt_spr_ytop-rt_start)
        clr.w   RT_BASE+(rt_spr_skew-rt_start)
        clr.b   RT_BASE+(rt_hud_sp_mask-rt_start)
        clr.b   RT_BASE+(rt_hud_tm_mask-rt_start)
        clr.b   RT_BASE+(rt_hud_1buf-rt_start)
        clr.b   RT_BASE+(rt_tb_on-rt_start)
        clr.b   RT_BASE+(rt_tb_hw-rt_start)
        clr.b   RT_BASE+(rt_tb_latched-rt_start)
        st.b    RT_BASE+(rt_tb_ready-rt_start)
        move.b  #1,RT_BASE+(rt_tb_draw-rt_start)
        clr.b   RT_BASE+(rt_tb_rect_cnt-rt_start)
        clr.b   RT_BASE+(rt_tb_rect_cnt+1-rt_start)
        clr.b   RT_BASE+(rt_tb_rect_cnt+2-rt_start)
        move.b  #1,RT_BASE+(rt_tb_full_dirty-rt_start)
        move.b  #1,RT_BASE+(rt_tb_full_dirty+1-rt_start)
        move.b  #1,RT_BASE+(rt_tb_full_dirty+2-rt_start)
        move.b  #1,RT_BASE+(rt_tb_sky_dirty-rt_start)
        move.b  #1,RT_BASE+(rt_tb_sky_dirty+1-rt_start)
        move.b  #1,RT_BASE+(rt_tb_sky_dirty+2-rt_start)
        clr.b   RT_BASE+(rt_tb_prev_sky-rt_start)
        clr.b   RT_BASE+(rt_tb_prev_sky+1-rt_start)
        clr.b   RT_BASE+(rt_tb_prev_sky+2-rt_start)
        move.b  #152,RT_BASE+(rt_tb_prev_grassy-rt_start)
        move.b  #152,RT_BASE+(rt_tb_prev_grassy+1-rt_start)
        move.b  #152,RT_BASE+(rt_tb_prev_grassy+2-rt_start)

        ; Flush caches before jumping into relocated RT_BASE (68020-060 safe)
        bsr.w   rt_cflush_sup
        jmp     RT_BASE+(rt_boot_finish-rt_start)

; ---------------------------------------------------------------------------
; RESIDENT RUNTIME — copied verbatim to RT_BASE ($0ec000), position-independent
; ---------------------------------------------------------------------------
        even
rt_start:
        bra.w   rt_boot_finish          ; RT_BASE+$00 (4 B)
rt_frame_cnt:
        dc.l    0                       ; RT_BASE+$04 (4 B)
rt_rival_draws:
        dc.l    0                       ; RT_BASE+$08 (4 B)
rt_rival_sub8_draws:
        dc.l    0                       ; RT_BASE+$0c (4 B)
rt_rival_shift_mask:
        dc.w    0                       ; RT_BASE+$10 (2 B)
rt_preshift_mode:
        dc.w    0                       ; RT_BASE+$12 (2 B: 0=2px 1MB, 1=1px 2MB+)
rt_pool_end:
        dc.l    0                       ; RT_BASE+$14 (4 B: end of pre-shift pool)

rt_boot_finish:
        ; 1. Zero VBR on 68010+ and disable 68030 PMMU TC.E (preserve TT0/TT1!)
        ;    before overwriting low ST-RAM where TOS 3.06 keeps its page table.
        movea.l sp,a2
        movea.l $10.w,a1
        movea.l $2c.w,a3
        lea     .no_vbr(pc),a0
        move.l  a0,$10.w
        move.l  a0,$2c.w
        moveq   #0,d0
        dc.w    $4e7b,$0801             ; movec d0,vbr (68010+)
.no_vbr:
        movea.l a2,sp
        lea     .no_mmu_chk(pc),a0
        move.l  a0,$10.w
        move.l  a0,$2c.w
        moveq   #0,d1
        dc.w    $4e7a,$0002             ; movec cacr,d0 (68000/010 illegal -> d1=0)
        moveq   #1,d1
        dc.w    $f4f8                   ; cpusha bc (68020/030 traps -> d1=1)
        bra.s   .no_mmu
.no_mmu_chk:
        movea.l a2,sp
        tst.w   d1
        beq.s   .no_mmu
        cmpi.w  #2,d1
        bhs.s   .no_mmu
        lea     .no_mmu(pc),a0
        move.l  a0,$10.w
        move.l  a0,$2c.w
        moveq   #2,d1
        subq.l  #4,sp
        dc.w    $f017,$4200             ; pmove.l tc,(sp)
        bclr    #7,(sp)                 ; TC.E = 0 (preserve TT0/TT1!)
        dc.w    $f017,$4000             ; pmove.l (sp),tc
        addq.l  #4,sp
        dc.w    $f000,$2400             ; pflusha
.no_mmu:
        movea.l a2,sp
        move.l  a1,$10.w
        move.l  a3,$2c.w

        ; 2. Silence IKBD & clear palette
.wait_acia:
        btst.b  #1,$fffffc00.w
        beq.s   .wait_acia
        move.b  #$13,$fffffc02.w

        lea     $ffff8240.w,a0
        moveq   #7,d0
.clr_pal:
        clr.l   (a0)+
        dbra    d0,.clr_pal

        ; 3. Clear $0380..$0400
        lea     $0380.w,a0
        moveq   #(($0400-$0380)/4)-1,d0
.clr_lo:
        clr.l   (a0)+
        dbra    d0,.clr_lo

        ; 4. Install safe $0200 rte stub for vectors $08..$1fc
        lea     $0008.w,a0
        lea     $0200.w,a1
        move.w  #$4e73,(a1)
.fill_vec:
        move.l  a1,(a0)+
        cmpa.l  a0,a1
        bne.s   .fill_vec

        ; 5. Copy GAME binary (285,184 B) from staging -> $000900
        movea.l rt_gam_src(pc),a0
        lea     GAME_BASE,a1
        lea     GAME_BASE+GAME_SIZE,a2
.cp_gam:
        move.l  (a0)+,(a1)+
        cmpa.l  a2,a1
        blo.s   .cp_gam

        ; 6. On 2 MB+, copy SHOGRAFX.DAT from $150000 -> $04828e
        move.w  rt_is_2mb(pc),d0
        beq.s   .dat_in_place
        movea.l rt_dat_src(pc),a0
        lea     CHUNK_BASE,a1
        move.l  rt_dat_len(pc),d0
        addq.l  #3,d0
        andi.l  #$fffffffc,d0
        lea     (a1,d0.l),a2
.cp_dat:
        move.l  (a0)+,(a1)+
        cmpa.l  a2,a1
        blo.s   .cp_dat
.dat_in_place:

        ; 7. Clear free 1 MB gap ($04828e+dat_len .. RT_BASE), erasing 1 MB staging
        ;    (preserve temporary Course 3 staging at $0eb800..$0ebc60 until relocated to $0e3a00)
        ;    (on ARCADE_2MB, SHOEXTLO.DAT occupies $0a5200..$0cdfff, so start clearing at $0ce000!)
        ifd     ARCADE_2MB
        lea     FM_TIERS_BASE,a0
        else
        lea     CHUNK_BASE,a0
        move.l  rt_dat_len(pc),d0
        addq.l  #1,d0
        andi.l  #$fffffffe,d0
        adda.l  d0,a0
        move.l  a0,d0
        btst    #1,d0
        beq.s   .cf_aligned
        clr.w   (a0)+
.cf_aligned:
        endc
        lea     $0eb800.l,a1
        moveq   #0,d0
.clr_free:
        cmpa.l  a1,a0
        bhs.s   .free_ok
        move.l  d0,(a0)+
        bra.s   .clr_free
.free_ok:
        tst.b   RT_BASE+(rt_has_s3-rt_start)
        beq.s   .s3_done
        lea     $0eb800.l,a0
        lea     SHC_SLOT3.l,a1
        move.w  #(1120/4)-1,d0
.mv_s3: move.l  (a0)+,(a1)+
        dbra    d0,.mv_s3
.s3_done:
        lea     $0eb800.l,a0
        lea     RT_BASE,a1
        moveq   #0,d0
.clr_tail:
        cmpa.l  a1,a0
        bhs.s   .tail_ok
        move.l  d0,(a0)+
        bra.s   .clr_tail
.tail_ok:

        ; 7b. Populate M4_LUT_BASE[0..255] = (b<<24)|(b<<16)|(b<<8)|b for movep.l masking
        lea     M4_LUT_BASE.l,a0
        moveq   #0,d0
.m4_lp:
        move.b  d0,d1
        lsl.w   #8,d1
        move.b  d0,d1
        move.w  d1,d2
        swap    d1
        move.w  d2,d1
        move.l  d1,(a0)+
        addq.w  #1,d0
        cmpi.w  #256,d0
        blo.s   .m4_lp

        ; 7c. Populate M10_LUT_BASE[(m-1)*256 + d0] = (d0 * m + 5) // 10 for m=1..9, d0=0..255
        lea     M10_LUT_BASE.l,a0
        moveq   #1,d3
.m10_m:
        moveq   #0,d0
.m10_d:
        move.w  d0,d1
        mulu.w  d3,d1                   ; d0 * m (0..2295, upper word = 0)
        addq.w  #5,d1
        divu.w  #10,d1
        move.b  d1,(a0)+
        addq.w  #1,d0
        cmpi.w  #256,d0
        blo.s   .m10_d
        addq.w  #1,d3
        cmpi.w  #10,d3
        blo.s   .m10_m

        ; 7d. Populate STEEP_LUT_BASE[s] = [(256//s)*4 .w, (256%s) .w] for s=1..255 (entry 0 = 0,0)
        lea     STEEP_LUT_BASE.l,a0
        clr.l   (a0)+
        moveq   #1,d0
.st_lp:
        move.l  #256,d1
        divu.w  d0,d1                   ; d1.w = 256//s (1..256), high word = 256%s (0..s-1)
        move.w  d1,d2
        lsl.w   #2,d2
        move.w  d2,(a0)+                ; +0: qb4.w = (256//s)*4
        swap    d1
        move.w  d1,(a0)+                ; +2: rem.w = 256%s
        addq.w  #1,d0
        cmpi.w  #256,d0
        blo.s   .st_lp

        ; 8. Populate $8cac / $8d10 / $8dbc chunk pointers from SHOGRAFX.DIR
        lea     DIR_BUF_TMP.l,a0
.dir_lp:
        move.l  (a0)+,d0
        beq.s   .dir_done
        movea.l d0,a1
        move.w  (a0)+,d1
        lsl.w   #2,d1
        move.l  (a0)+,d2
        add.l   #CHUNK_BASE,d2
        move.l  d2,(a1,d1.w)
        addq.l  #4,a0
        bra.s   .dir_lp
.dir_done:

        ; 9. Build pre-shifted rival bike tables BEFORE in-place sprite conversion,
        ;    then convert non-flipped sprites in-place to bit-15 hybrid pair format
        ;    and emit 8-px-shifted copies for odd-X player bike sprites.
        ifd     ARCADE_2MB
        jsr     RT_2MB_EXT+(rt2_init_pre-rt2_start)
        endc
        bsr.w   rt_build_preshifts
        bsr.w   rt_convert_all_sprites
        ifd     ARCADE_2MB
        jsr     RT_2MB_EXT+(rt2_init_post-rt2_start)
        endc

        ; 10. Falcon 030 DMA sound crossbar init (bus-error safe)
        move.l  rt_vdo(pc),d0
        cmpi.l  #$00030000,d0
        bne.s   .no_xbar
        movea.l sp,a2
        movea.l $8.w,a1
        lea     .no_xbar_end(pc),a0
        move.l  a0,$8.w
        tst.w   $ffff8930.w
        move.w  #$0001,$ffff8930.w
        clr.w   $ffff8932.w
        clr.w   $ffff8934.w
        clr.b   $ffff8936.w
        move.b  #$03,$ffff8937.w
        clr.w   $ffff893a.w
        clr.b   $ffff8920.w
.no_xbar_end:
        movea.l a2,sp
        move.l  a1,$8.w
.no_xbar:

        ; 11. Apply binary patches to GAME ($000900..$046300)
        ; --- Phase 1 hardware & speed-parity hooks ---
        ; (a) $1526: skip disk preload bsr.w $696c
        move.l  #$4e714e71,$001526.w

        ; (b) $1934..$1941: guard $ffff820a / $ffff8260 on TT/Falcon
        move.w  #$4eb9,$001934.w
        move.l  #RT_BASE+(rt_video_mode_init-rt_start),$001936.w
        move.l  #$4e714e71,$00193a.w
        move.l  #$4e714e71,$00193e.w

        ; (c) $1952..$1979: fix 14 MB Falcon $ffff8201 & $0f bug
        move.w  #$4eb9,$001952.w
        move.l  #RT_BASE+(rt_screen_base_init-rt_start),$001954.w
        lea     $001958.w,a0
        moveq   #16,d0
.nop_1958:
        move.w  #$4e71,(a0)+
        dbra    d0,.nop_1958

        ; (d) $19b6..$19bd: guard 50/60 Hz bchg on TT/Falcon
        move.w  #$4eb9,$0019b6.w
        move.l  #RT_BASE+(rt_toggle_hz-rt_start),$0019b8.w
        move.w  #$4e71,$0019bc.w

        ; (d2) Phase 2E: Hardware-safe triple buffering hooks (live race only)
        ; $1046..$104b (6 B): enter triple buffering (copy $0f0000 -> $0e4000)
        move.w  #$4eb9,$001046.w
        move.l  #RT_BASE+(rt_tb_enter-rt_start),$001048.w

        ; $107c..$1083 (8 B): skip VBL spin wait when rt_tb_on != 0
        move.w  #$4eb9,$00107c.w
        move.l  #RT_BASE+(rt_tb_wait-rt_start),$00107e.w
        move.w  #$4e71,$001082.w

        ; $19dc..$19e5 (10 B): VBL-ISR-queued triple-buffer flip (+ rt_frame_cnt)
        move.w  #$4ef9,$0019dc.w
        move.l  #RT_BASE+(rt_tb_flip-rt_start),$0019de.w
        move.l  #$4e714e71,$0019e2.w

        ; $1a92..$1a9d (12 B): VBL ISR Shifter base & Timer B slot latch
        move.w  #$4ef9,$001a92.w
        move.l  #RT_BASE+(rt_vbl_hook-rt_start),$001a94.w
        move.l  #$4e714e71,$001a98.w
        move.w  #$4e71,$001a9c.w

        ; $5b76..$5b7d (8 B): associate Timer B slot k with rt_tb_draw k
        move.w  #$4eb9,$005b76.w
        move.l  #RT_BASE+(rt_tb_select-rt_start),$005b78.w
        move.w  #$601c,$005b7c.w        ; bra.s $5b9a

        ; $6558..$655d (6 B): HUD SPEED/SCORE/TIME drawn across all 3 buffers
        move.w  #$4ef9,$006558.w
        move.l  #RT_BASE+(rt_hud_3buf-rt_start),$00655a.w

        ; $646e..$6475 (8 B): STAGE X checkpoint string across all 3 buffers
        move.w  #$4ef9,$00646e.w
        move.l  #RT_BASE+(rt_stage_3buf-rt_start),$006470.w
        move.w  #$4e71,$006474.w

        ; Bug 2 fix: guard $16/$1f cursor X bit-7 (+$8000) & 3-buffer progress/gameover strings
        move.w  #$4eb9,$001b56.w
        move.l  #RT_BASE+(rt_txt_pos16-rt_start),$001b58.w
        move.w  #$4eb9,$001b78.w
        move.l  #RT_BASE+(rt_txt_pos16-rt_start),$001b7a.w
        move.w  #$4eb9,$006316.w
        move.l  #RT_BASE+(rt_prog_3buf-rt_start),$006318.w
        move.w  #$600a,$00631c.w        ; bra.s $06328
        move.w  #$4eb9,$0065ce.w
        move.l  #RT_BASE+(rt_gameover_3buf-rt_start),$0065d0.w
        move.w  #$4e71,$0065d4.w

        ; $10c8..$10cf (8 B): Phase 2F lazy 3-bit HUD dirty mask + flip
        move.w  #$4eb9,$0010c8.w
        move.l  #RT_BASE+(rt_hud_and_flip-rt_start),$0010ca.w
        move.w  #$4e71,$0010ce.w

        ; $3592..$3597 (6 B): clean exit from triple buffering (race end/abort)
        move.w  #$4ef9,$003592.w
        move.l  #RT_BASE+(rt_tb_exit-rt_start),$003594.w

        ; (e) $09b8..$09bf: title-screen credit
        move.w  #$4eb9,$0009b8.w
        move.l  #RT_BASE+(rt_title_credit-rt_start),$0009ba.w
        move.w  #$4e71,$0009be.w

        ; (f) $110e..$1115: clear fractional remainders on race start
        move.w  #$4eb9,$00110e.w
        move.l  #RT_BASE+(rt_race_init-rt_start),$001110.w
        move.w  #$4e71,$001114.w

        ; (g) $29d2..$29db: exact steering remainder (/20)
        move.w  #$4eb9,$0029d2.w
        move.l  #RT_BASE+(rt_steer-rt_start),$0029d4.w
        move.l  #$4e714e71,$0029d8.w

        ; (h) $2a40..$2a4b: exact skid threshold remainder (/200)
        move.w  #$4eb9,$002a40.w
        move.l  #RT_BASE+(rt_skid-rt_start),$002a42.w
        move.l  #$4e714e71,$002a46.w
        move.w  #$4e71,$002a4a.w

        ; (i) $2da2..$2dbd: combined exact rival Z remainder (/2000)
        move.w  #$4eb9,$002da2.w
        move.l  #RT_BASE+(rt_rival_z-rt_start),$002da4.w
        lea     $002da8.w,a0
        moveq   #10,d0
.nop_2da8:
        move.w  #$4e71,(a0)+
        dbra    d0,.nop_2da8

        ; (j) $2df0..$2df7: exact rival lateral weave remainder (/200)
        move.w  #$4eb9,$002df0.w
        move.l  #RT_BASE+(rt_rival_weave-rt_start),$002df2.w
        move.w  #$4e71,$002df6.w

        ; (k) $342c..$3437: exact crash/finish recenter remainder (/200)
        move.w  #$4eb9,$00342c.w
        move.l  #RT_BASE+(rt_recenter-rt_start),$00342e.w
        move.l  #$4e714e71,$003432.w
        move.w  #$4e71,$003436.w

        ; --- Phase 2 smooth rival bikes & frame-rate optimizations ---
        ; (l) $325a: pre-shifted smooth rival bike draw -> $329e
        move.w  #$4eb9,$00325a.w
        move.l  #RT_BASE+(rt_draw_rival-rt_start),$00325c.w
        move.w  #$603c,$003260.w        ; bra.s $329e

        ; (m) $3de0: vertical clip (strips bit-15 hybrid tag, records clip_start/skip)
        move.w  #$4ef9,$003de0.w
        move.l  #RT_BASE+(rt_vclip-rt_start),$003de2.w

        ; (n) $3e9c: horizontal 8-px snap + hybrid word-pair blitter
        move.w  #$4ef9,$003e9c.w
        move.l  #RT_BASE+(rt_hclip_snap-rt_start),$003e9e.w

        ; (o) $3ecc: player bike / crash / lights entry
        move.w  #$4ef9,$003ecc.w
        move.l  #RT_BASE+(rt_draw_3ecc-rt_start),$003ece.w

        ; (p) $5df2: fast 2-pass movem.l playfield clear
        move.w  #$4eb9,$005df2.w
        move.l  #RT_BASE+(rt_clear_playfield-rt_start),$005df4.w
        move.w  #$4e75,$005df8.w        ; rts

        ; (q) $3cb6: unrolled road plane-0 fill slide
        move.w  #$4ef9,$003cb6.w
        move.l  #RT_BASE+(rt_road_fill-rt_start),$003cb8.w

        ; (r) $388a: road perspective reciprocal LUT loop
        move.w  #$4ef9,$00388a.w
        move.l  #RT_BASE+(rt_road_persp-rt_start),$00388c.w

        ; (s) Phase 2F: $3946..$394d (8 B) -> inline 31-segment setup with 1-mulu LUT
        move.w  #$4ef9,$003946.w
        move.l  #RT_BASE+(rt_road_setup-rt_start),$003948.w
        move.w  #$4e71,$00394c.w

        ; (t) $5dc6: horizon unmasked copy (top-border STE Blitter or movem.l)
        move.w  #$4ef9,$005dc6.w
        move.l  #RT_BASE+(rt_horizon_copy-rt_start),$005dc8.w

        ; (t2) Phase 2H: per-buffer generation-cached horizon ($5c24, $5ca4, $5de0, $5ade)
        move.w  #$4ef9,$005c24.w
        move.l  #RT_BASE+(rt_hor_entry-rt_start),$005c26.w
        move.w  #$4ef9,$005ca4.w
        move.l  #RT_BASE+(rt_hor_cache-rt_start),$005ca6.w
        move.w  #$4eb9,$005de0.w
        move.l  #RT_BASE+(rt_hor_nohor-rt_start),$005de2.w
        move.w  #$4eb9,$005ade.w
        move.l  #RT_BASE+(rt_hor_stage-rt_start),$005ae0.w

        ; (u) $5cce..$5d5b: fast masked mountain row loop -> bra.w $5d5c
        move.w  #$4eb9,$005cce.w
        move.l  #RT_BASE+(rt_horizon_masked-rt_start),$005cd0.w
        move.w  #$6000,$005cd4.w
        move.w  #($5d5c-$5cd6),$005cd6.w

        ; (v) $1dc6: 4-color specialized HUD glyph loops -> jmp $1c1c
        move.w  #$4ef9,$001dc6.w
        move.l  #RT_BASE+(rt_hud_glyph-rt_start),$001dc8.w

        ; --- Phase 2B bit-exact optimizations toward locked 25 fps ---
        ; (w) $39e8: unrolled road segment interpolation (falls back to $3a86/$3ac6)
        move.w  #$4ef9,$0039e8.w
        move.l  #RT_BASE+(rt_road_interp-rt_start),$0039ea.w

        ; (x) $3b82: inline $3bc2 curb blit inside road outer loop
        move.w  #$4ef9,$003b82.w
        move.l  #RT_BASE+(rt_road_outer-rt_start),$003b84.w

        ; (y) $237e: bit-exact YM2149 idle/sustain-settled channel skip
        move.w  #$4ef9,$00237e.w
        move.l  #RT_BASE+(rt_ym_ch_loop-rt_start),$002380.w

        ; --- Phase 2C zero-stop Timer B ISR (+1 scanline align in VBL) ---
        ; (z) $1aa8..$1ab3 (12 B): VBL Timer B delta[0]+1 alignment
        move.w  #$4eb9,$001aa8.w
        move.l  #RT_BASE+(rt_vbl_tb-rt_start),$001aaa.w
        move.l  #$4e714e71,$001aae.w
        move.w  #$4e71,$001ab2.w

        ; (aa) $1ad6: zero-stop HBLANK Timer B ISR
        move.w  #$4ef9,$001ad6.w
        move.l  #RT_BASE+(rt_timerb-rt_start),$001ad8.w

        ; --- Phase 2D locked 25 fps optimizations ---
        ; (ab) $2fb0..$2fb7 (8 B): build 32-bit rival Z-slice bitmask
        move.w  #$4eb9,$002fb0.w
        move.l  #RT_BASE+(rt_build_rzmask-rt_start),$002fb2.w
        move.w  #$4e71,$002fb6.w

        ; (ac) $323a..$323f (6 B): skip 6-rival loop when bit d7 is clear ($3240 kept for dbra!)
        move.w  #$4ef9,$00323a.w
        move.l  #RT_BASE+(rt_rival_zchk-rt_start),$00323c.w

        ; (ad) 100 Hz Timer C YM2149 + fast odd 200 Hz tick ($15b6, $15ce..$15df, $22d4)
        move.w  #$4ef9,$0015b6.w
        move.l  #RT_BASE+(rt_timerc-rt_start),$0015b8.w
        move.w  #$4e71,$0015bc.w
        lea     $0015ce.w,a0
        moveq   #8,d0
.nop_15ce:
        move.w  #$4e71,(a0)+
        dbra    d0,.nop_15ce
        move.w  #$5c79,$0022d4.w        ; addq.w #3 -> addq.w #6, $157e6.l (exact tempo at 100 Hz)

        ; (ae) Relocate game Supervisor stack ($0300 -> GAME_SSP $0e2700) & raise IKBD SR ($2300 -> $2500)
        ;      so level-4 VBL (2MB DMA mixer) never preempts Timer C/IKBD and ISP has >=1 KB (9.9 KB on 2 MB).
        move.w  #$4ef9,$001498.w
        move.l  #RT_BASE+(rt_init_ssp-rt_start),$00149a.w
        move.w  #$2500,$001852.w

        ; Initialize Phase 2D/2E state
        clr.b   RT_BASE+(rt_tc_odd-rt_start)
        clr.l   RT_BASE+(rt_rival_zmask-rt_start)
        clr.b   RT_BASE+(rt_tb_on-rt_start)
        clr.b   RT_BASE+(rt_tb_hw-rt_start)
        clr.b   RT_BASE+(rt_tb_latched-rt_start)
        st.b    RT_BASE+(rt_tb_ready-rt_start)
        move.b  #1,RT_BASE+(rt_tb_draw-rt_start)

        ; 11b. Drain & master-reset IKBD ACIA (plus pending MIDI IRQ)
        ;      and patch $00172c so HANGON.GAM also clears ACIA right before enabling IERB bit 6.
        move.w  #$4eb9,$00172c.w        ; jsr rt_acia_clean (6 B)
        move.l  #RT_BASE+(rt_acia_clean-rt_start),$00172e.w
        move.w  #$4e71,$001732.w        ; nop (2 B -> 8 B exact over bset #6,$fffffa15.l)
        moveq   #63,d0
.drain_ikbd:
        move.b  $fffffc00.w,d1
        andi.b  #$a1,d1                 ; IRQ | OVRN | RDRF
        beq.s   .ikbd_ok
        move.b  $fffffc02.w,d1
        dbra    d0,.drain_ikbd
.ikbd_ok:
        move.b  #$03,$fffffc00.w        ; 6850 ACIA master reset
        move.b  #$96,$fffffc00.w        ; restore divide/64, 8N1, RX IRQ on
        btst    #7,$fffffc04.w          ; also clear pending MIDI ACIA /IRQ (shares GPIP4)
        beq.s   .midi_ok
        move.b  $fffffc06.w,d1
.midi_ok:
        move.b  #$bf,$fffffa11.w        ; clear pending MFP ACIA ISRB (bit 6 = 0, others = 1)

        ; 12. Flush 68020-060 I+D caches & enter Super Hang-On at $000900
        bsr.w   rt_cflush_sup
        move.b  #$ff,$00753c.w          ; mark all assets preloaded
        jmp     GAME_BASE

; ---------------------------------------------------------------------------
; Boot-time pre-shifted rival bike generator
; ---------------------------------------------------------------------------
rt_build_preshifts:
        movem.l d0-d7/a0-a6,-(sp)

        ; Select pool base & shift mode:
        ;   2 MB+ (all machines incl. STE): 1-px 8 pre-shifted copies at $100000..$19df20 (zero edge snap + 50% 1-word aligned blits)
        ;   1 MB STE: 1-px HW Blitter barrel-shift skew (1 base slot, saves ~194 KB RAM)
        ;   1 MB STfm: 2-px 4 shifts (0, 2, 4, 6)
        move.w  rt_is_2mb(pc),d0
        beq.s   .bp_1m
        lea     STAGE_2M_GAM,a5         ; $100000+ free after step 5 & 6 copies
        moveq   #8,d6                   ; 2 MB+: 8 shifts (0..7)
        moveq   #1,d5
        move.w  #1,RT_BASE+(rt_preshift_mode-rt_start)
        bra.s   .bp_mode_ok
.bp_1m:
        lea     CHUNK_BASE,a5
        move.l  rt_dat_len(pc),d0
        addq.l  #1,d0
        andi.l  #$fffffffe,d0
        adda.l  d0,a5                   ; even-aligned start of 1 MB free RAM
        tst.w   RT_BASE+(rt_ste_blt-rt_start)
        beq.s   .bp_1m_stfm
        moveq   #1,d6                   ; 1 MB STE: 1 base slot + HW Blitter barrel shift
        moveq   #0,d5
        move.w  #2,RT_BASE+(rt_preshift_mode-rt_start)
        bra.s   .bp_mode_ok
.bp_1m_stfm:
        moveq   #4,d6                   ; 1 MB STfm: 4 shifts (0, 2, 4, 6)
        moveq   #2,d5
        clr.w   RT_BASE+(rt_preshift_mode-rt_start)
.bp_mode_ok:
        move.l  a5,RT_BASE+(rt_rival_ptrtbl-rt_start)
        ; Reserve pointer table: 13 * 25 * shift_count * 4 bytes
        move.w  #RIVAL_NTBL*RIVAL_NSCALES,d0
        mulu.w  d6,d0
        lsl.l   #2,d0
        movea.l a5,a6                   ; a6 = pointer table write cursor
        adda.l  d0,a5                   ; a5 = sprite data write cursor (even!)

        ; Iterate tbl_idx = 0..12
        lea     RT_BASE+(rt_rival_origw-rt_start),a4
        moveq   #0,d7                   ; tbl_idx
.bp_tbl_lp:
        ; Locate raw pointer table for tbl_idx:
        ;   0:      $1bb80 (no flip header)
        ;   1..4:   $89cc[0,2,4,6] (has flip header, want unflipped)
        ;   5..8:   $89cc[1,3,5,7] (has flip header, want unflipped R-lean)
        ;   9..12:  $89cc[1,3,5,7] (has flip header, want flipped L-lean)
        tst.w   d7
        bne.s   .bp_lean_tbl
        lea     $01bb80.l,a3
        bra.s   .bp_scale_init
.bp_lean_tbl:
        move.w  d7,d0
        subq.w  #1,d0
        cmpi.w  #4,d0
        blo.s   .bp_even_lean
        subq.w  #4,d0
        cmpi.w  #4,d0
        blo.s   .bp_odd_lean
        subq.w  #4,d0
.bp_odd_lean:
        add.w   d0,d0
        addq.w  #1,d0
        bra.s   .bp_get_89cc
.bp_even_lean:
        add.w   d0,d0
.bp_get_89cc:
        lsl.w   #2,d0
        lea     $0089cc.l,a3
        movea.l (a3,d0.w),a3
.bp_scale_init:
        moveq   #0,d4                   ; scale 0..24
.bp_scale_lp:
        move.w  d4,d0
        lsl.w   #2,d0
        movea.l (a3,d0.w),a0
        cmpa.l  #DUMMY_SPR,a0
        bne.s   .bp_valid_spr
        ; Dummy sentinel sprite
        clr.b   (a4)+                   ; origw = 0
        move.w  d6,d0
        subq.w  #1,d0
.bp_dum:
        move.l  #DUMMY_SPR,(a6)+
        dbra    d0,.bp_dum
        bra.w   .bp_next_scale

.bp_valid_spr:
        ; Determine source header (a2) and whether we need horizontal flip
        ; d3 = 0 if source is unflipped & usable directly for s=0, 1 if flipped copy
        moveq   #0,d3
        tst.w   d7
        beq.s   .bp_no_fliphdr
        move.w  (a0)+,d1                ; read flip header word, advance a0 -> (w, h)
        cmpi.w  #9,d7
        bhs.s   .bp_want_flip
        ; Want unflipped (tbl_idx 1..8)
        tst.w   d1
        bpl.s   .bp_src_ready
        bsr.w   rt_flip_to_scratch      ; a0 -> SCRATCH_FLIP
        moveq   #1,d3
        bra.s   .bp_src_ready
.bp_want_flip:
        ; Want flipped L-lean (tbl_idx 9..12)
        tst.w   d1
        bmi.s   .bp_src_ready
        bsr.w   rt_flip_to_scratch      ; a0 -> SCRATCH_FLIP
        moveq   #1,d3
.bp_no_fliphdr:
.bp_src_ready:
        movea.l a0,a2                   ; a2 = 5-byte unshifted (w.w, h.w, data...)
        move.w  (a2),d0
        move.b  d0,(a4)+                ; save origw (1..4)

        ; Emit shift_count variants (s = 0, shift_step, 2*shift_step, ...)
        moveq   #0,d2                   ; current shift s
        moveq   #0,d1                   ; shift slot index k
.bp_sh_lp:
        tst.w   d2
        bne.s   .bp_emit_sh
        ; Mode 2 (1 MB STE HW 1-px): odd width (1 or 3) -> append 1 transparent right col (d2=0)!
        cmpi.w  #2,RT_BASE+(rt_preshift_mode-rt_start)
        bne.s   .bp_s0_norm
        btst.b  #0,1(a2)
        bne.s   .bp_do_emit
.bp_s0_norm:
        ; s == 0: if unflipped table (0..8) and not flipped into scratch, reuse original!
        tst.w   d3
        bne.s   .bp_copy_s0
        cmpi.w  #9,d7
        bhs.s   .bp_copy_s0
        move.l  a2,(a6)+
        bra.s   .bp_sh_next
.bp_copy_s0:
        ; Emit unshifted copy (width w) into pool in hybrid format
        move.l  a5,(a6)+
        movem.l d1-d7/a2-a4/a6,-(sp)
        movea.l a2,a0
        bsr.w   rt_pack_hybrid          ; a0=5B src, a5=dst -> advances even-aligned a5
        movem.l (sp)+,d1-d7/a2-a4/a6
        bra.s   .bp_sh_next
.bp_emit_sh:
        ; Overflow guard on 1 MB before writing shifted sprite
        move.w  rt_is_2mb(pc),d0
        bne.s   .bp_do_emit
        cmpa.l  #POOL_1M_LIMIT-1024,a5
        blo.s   .bp_do_emit
        ; Emergency fallback: point remaining slots to unshifted a2
        move.l  a2,(a6)+
        bra.s   .bp_sh_next
.bp_do_emit:
        move.l  a5,(a6)+
        movem.l d1-d7/a2-a4/a6,-(sp)
        movea.l a2,a0                   ; 5-byte src (w, h, data)
        move.w  d2,d0                   ; shift amount s (1..7)
        bsr.w   rt_shift_to_scratch     ; writes (w+1)-col 5-byte sprite to SCRATCH_SHIFT
        lea     SCRATCH_SHIFT,a0
        bsr.w   rt_pack_hybrid          ; packs SCRATCH_SHIFT -> a5 (even-aligned)
        movem.l (sp)+,d1-d7/a2-a4/a6
.bp_sh_next:
        add.w   d5,d2                   ; s += shift_step
        addq.w  #1,d1
        cmp.w   d6,d1
        blo.s   .bp_sh_lp

.bp_next_scale:
        addq.w  #1,d4
        cmpi.w  #RIVAL_NSCALES,d4
        blo.w   .bp_scale_lp

        addq.w  #1,d7
        cmpi.w  #RIVAL_NTBL,d7
        blo.w   .bp_tbl_lp

        move.l  a5,RT_BASE+(rt_pool_end-rt_start)
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; rt_flip_to_scratch: a0 = 5-byte src (w.w, h.w, data...)
; Writes horizontally flipped copy to SCRATCH_FLIP and returns a0 = SCRATCH_FLIP
; Uses game's BITREV_TBL ($0082b8).
; ---------------------------------------------------------------------------
rt_flip_to_scratch:
        movem.l d0-d5/a1-a4,-(sp)
        lea     SCRATCH_FLIP,a1
        move.w  (a0)+,d0                ; w cols
        move.w  (a0)+,d1                ; h rows
        move.w  d0,(a1)+
        move.w  d1,(a1)+
        move.w  d1,d4
        mulu.w  #5,d4                   ; col_bytes = h * 5
        lea     BITREV_TBL,a4
        move.w  d0,d2
        subq.w  #1,d2                   ; c_dst = 0..w-1
        ; Start src at last column: a0 + (w-1)*col_bytes
        move.w  d2,d3
        mulu.w  d4,d3
        lea     (a0,d3.w),a2            ; src col ptr
        moveq   #0,d3
.rf_col:
        movea.l a2,a3
        move.w  d4,d5
        subq.w  #1,d5
.rf_byt:
        move.b  (a3)+,d3
        move.b  (a4,d3.w),(a1)+
        dbra    d5,.rf_byt
        suba.w  d4,a2
        dbra    d2,.rf_col
        lea     SCRATCH_FLIP,a0
        movem.l (sp)+,d0-d5/a1-a4
        rts

; ---------------------------------------------------------------------------
; rt_shift_to_scratch: a0 = 5-byte src (w, h, data), d0.w = right shift s (1..7)
; Writes (w+1)-column 5-byte shifted sprite to SCRATCH_SHIFT.
; ---------------------------------------------------------------------------
rt_shift_to_scratch:
        movem.l d0-d7/a0-a6,-(sp)
        lea     SCRATCH_SHIFT,a1
        move.w  (a0)+,d2                ; w_orig (1..4)
        move.w  (a0)+,d3                ; h (1..44)
        move.w  d2,d1
        addq.w  #1,d1                   ; w_new = w_orig + 1
        move.w  d1,(a1)+
        move.w  d3,(a1)+
        move.w  d0,d6                   ; d6 = shift s (1..7)

        move.w  d3,d4
        mulu.w  #5,d4                   ; col_stride = h * 5 (bytes/col)
        movea.l a0,a2                   ; src data start
        movea.l a1,a3                   ; dst data start

        ; Loop row r = 0..h-1
        moveq   #0,d7                   ; row offset in bytes (r * 5)
        subq.w  #1,d3                   ; dbra h-1
.sh_row:
        movea.l a2,a4
        adda.w  d7,a4                   ; src cell (col 0, row r)
        movea.l a3,a5
        adda.w  d7,a5                   ; dst cell (col 0, row r)

        ; Previous cell bytes packed in: prev_m in d5.b? Store 5 prev bytes on stack!
        ; Actually use 5 bytes of stack frame: (sp)=m, 1(sp)=p0, 2(sp)=p1, 3(sp)=p2, 4(sp)=p3
        subq.l  #6,sp
        move.b  #$ff,(sp)               ; prev_m = $ff
        clr.b   1(sp)                   ; prev_p0..p3 = 0 (byte writes; sp+1 is odd!)
        clr.b   2(sp)
        clr.b   3(sp)
        clr.b   4(sp)

        move.w  d2,d5
        subq.w  #1,d5                   ; col c = 0..w_orig-1
.sh_col:
        ; Plane/mask loop: j = 0..4
        moveq   #4,d0
        movea.l sp,a6
        movea.l a4,a0
        movea.l a5,a1
.sh_pl:
        move.b  (a6),d1                 ; prev byte
        lsl.w   #8,d1
        move.b  (a0)+,d1                ; cur byte
        move.b  d1,(a6)+                ; update prev = cur
        lsr.w   d6,d1                   ; shift right by s
        move.b  d1,(a1)+                ; write shifted low byte
        dbra    d0,.sh_pl

        adda.w  d4,a4                   ; next src col
        adda.w  d4,a5                   ; next dst col
        dbra    d5,.sh_col

        ; Trailing extra column (c = w_orig): cur_m = $ff, cur_p0..p3 = 0
        moveq   #4,d0
        movea.l sp,a6
        movea.l a5,a1
        move.b  (a6)+,d1
        lsl.w   #8,d1
        move.b  #$ff,d1
        lsr.w   d6,d1
        move.b  d1,(a1)+
        moveq   #3,d0
.sh_tr:
        move.b  (a6)+,d1
        lsl.w   #8,d1                   ; cur = 0
        lsr.w   d6,d1
        move.b  d1,(a1)+
        dbra    d0,.sh_tr

        addq.l  #6,sp
        addq.w  #5,d7                   ; next row
        dbra    d3,.sh_row

        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; rt_pack_hybrid: a0 = 5-byte src (w, h, data), a5 = even-aligned dst pool ptr
; Emits hybrid 16-px word-pair + trailing-byte sprite (bit 15 set iff w >= 2).
; Returns updated even-aligned a5!
; ---------------------------------------------------------------------------
rt_pack_hybrid:
        movem.l d0-d5/a0-a4,-(sp)
        move.w  (a0)+,d2                ; w_cols
        move.w  (a0)+,d3                ; h_rows
        move.w  d2,d0
        cmpi.w  #2,d2
        blo.s   .ph_hdr
        ori.w   #$8000,d0               ; tag hybrid pair format iff w >= 2
.ph_hdr:
        move.w  d0,(a5)+
        move.w  d3,(a5)+
        move.w  d3,d4
        mulu.w  #5,d4                   ; col_bytes = h * 5

        ; Emit w/2 pairs
        move.w  d2,d5
        lsr.w   #1,d5
        beq.s   .ph_tail_chk
        subq.w  #1,d5
.ph_pair:
        movea.l a0,a1                   ; left col (col 2p)
        lea     (a0,d4.w),a2            ; right col (col 2p+1)
        move.w  d3,d1
        subq.w  #1,d1
.ph_prow:
        move.b  (a1)+,(a5)+             ; m0
        move.b  (a2)+,(a5)+             ; m1
        move.b  (a1)+,(a5)+             ; p0h
        move.b  (a2)+,(a5)+             ; p0l
        move.b  (a1)+,(a5)+             ; p1h
        move.b  (a2)+,(a5)+             ; p1l
        move.b  (a1)+,(a5)+             ; p2h
        move.b  (a2)+,(a5)+             ; p2l
        move.b  (a1)+,(a5)+             ; p3h
        move.b  (a2)+,(a5)+             ; p3l
        dbra    d1,.ph_prow
        adda.w  d4,a0
        adda.w  d4,a0                   ; advance 2 columns
        dbra    d5,.ph_pair

.ph_tail_chk:
        btst    #0,d2
        beq.s   .ph_align
        move.w  d4,d1
        subq.w  #1,d1
.ph_tbyt:
        move.b  (a0)+,(a5)+
        dbra    d1,.ph_tbyt

.ph_align:
        move.l  a5,d0
        btst    #0,d0
        beq.s   .ph_done
        clr.b   (a5)+                   ; pad to even byte boundary
.ph_done:
        movem.l (sp)+,d0-d5/a0-a4
        rts

; ---------------------------------------------------------------------------
; rt_convert_all_sprites: idempotent in-place conversion to bit-15 hybrid format
;   - $1bb80[0..24] & $89cc[0..7][0..24] (shared s=0 rival sprites)
;   - $8d10[2..31] roadside chunks (incl. $8d10[9] at $0419d4)
;   - $1ba68, $1baa0, $1bad8, $1bb10, $1bb48 player bike (shift odd X by -8!)
; Leaves $8d10[0,1] chevrons, $8d10[32..44] arches, $8dbc, crash untagged!
; ---------------------------------------------------------------------------
rt_convert_all_sprites:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l RT_BASE+(rt_pool_end-rt_start),a5

        ; 1. $1bb80[0..24] (no flip header)
        lea     $01bb80.l,a3
        moveq   #RIVAL_NSCALES-1,d7
.cs_1bb:
        movea.l (a3)+,a0
        cmpa.l  #DUMMY_SPR,a0
        beq.s   .cs_1bb_n
        bsr.w   rt_convert_sprite_inplace
.cs_1bb_n:
        dbra    d7,.cs_1bb

        ; 2. $89cc[0..7][0..24] (skip 2-byte flip header)
        lea     $0089cc.l,a4
        moveq   #7,d6
.cs_89t:
        movea.l (a4)+,a3
        moveq   #RIVAL_NSCALES-1,d7
.cs_89s:
        movea.l (a3)+,a0
        cmpa.l  #DUMMY_SPR,a0
        beq.s   .cs_89n
        addq.l  #2,a0                   ; skip flip header
        bsr.w   rt_convert_sprite_inplace
.cs_89n:
        dbra    d7,.cs_89s
        dbra    d6,.cs_89t

        ; 3. $8d10[2..31] roadside chunks (30 entries)
        lea     $008d10+8.l,a4
        moveq   #29,d6
.cs_rs:
        movea.l (a4)+,a3
        cmpa.l  #0,a3
        beq.s   .cs_rs_n
        cmpa.l  #$008e84,a3
        beq.s   .cs_rs_n
        moveq   #RIVAL_NSCALES-1,d7
.cs_rss:
        move.w  d7,d0
        lsl.w   #2,d0
        movea.l a3,a0
        adda.l  (a3,d0.w),a0
        bsr.w   rt_convert_sprite_inplace
        dbra    d7,.cs_rss
.cs_rs_n:
        dbra    d6,.cs_rs

        ; 4. Player bike tables (5 tables x 7 entries x 8 B [x.w, y.w, ptr.l])
        lea     .pb_tbls(pc),a4
        moveq   #4,d6
.cs_pbt:
        movea.l (a4)+,a3
        moveq   #6,d7
.cs_pbs:
        move.w  (a3),d0                 ; x
        movea.l 4(a3),a0                ; ptr
        btst    #3,d0                   ; odd 8-px column (x & 15 == 8)?
        beq.s   .cs_pb_even
        ; Pre-shift odd-X player bike sprite by +1 transparent left column & x -= 8!
        ; Guard: only if not already converted (shared $01c4d2 is at x=144 even anyway)
        tst.w   (a0)
        bmi.s   .cs_pb_next
        ; Also verify room in pool on 1 MB
        move.w  rt_is_2mb(pc),d1
        bne.s   .cs_pb_emit
        cmpa.l  #POOL_1M_LIMIT-1024,a5
        bhs.s   .cs_pb_even
.cs_pb_emit:
        move.l  a5,4(a3)                ; update table entry ptr -> new shifted copy
        subq.w  #8,(a3)                 ; x -= 8 (now 16-px word-aligned!)
        bsr.w   rt_emit_prepend_col
        bra.s   .cs_pb_next
.cs_pb_even:
        bsr.w   rt_convert_sprite_inplace
.cs_pb_next:
        addq.l  #8,a3
        dbra    d7,.cs_pbs
        dbra    d6,.cs_pbt

        move.l  a5,RT_BASE+(rt_pool_end-rt_start)
        movem.l (sp)+,d0-d7/a0-a6
        rts
.pb_tbls:
        dc.l    $01ba68,$01baa0,$01bad8,$01bb10,$01bb48

; ---------------------------------------------------------------------------
; rt_emit_prepend_col: a0 = untagged 5-byte src, a5 = dst pool ptr
; Emits 1 blank transparent left column + w orig cols in hybrid pair format.
; ---------------------------------------------------------------------------
rt_emit_prepend_col:
        movem.l d0-d4/a0-a2,-(sp)
        lea     SCRATCH_SHIFT,a1
        move.w  (a0)+,d2                ; w_orig
        move.w  (a0)+,d3                ; h
        move.w  d2,d0
        addq.w  #1,d0                   ; w_new = w_orig + 1
        move.w  d0,(a1)+
        move.w  d3,(a1)+
        ; Column 0: h transparent cells [$ff, 0, 0, 0, 0]
        move.w  d3,d0
        subq.w  #1,d0
.ep_blk:
        move.b  #$ff,(a1)+
        clr.b   (a1)+
        clr.b   (a1)+
        clr.b   (a1)+
        clr.b   (a1)+
        dbra    d0,.ep_blk
        ; Columns 1..w_orig: copy w_orig * h * 5 bytes
        move.w  d3,d0
        mulu.w  #5,d0
        mulu.w  d2,d0
        subq.w  #1,d0
.ep_cp:
        move.b  (a0)+,(a1)+
        dbra    d0,.ep_cp
        ; Pack SCRATCH_SHIFT -> a5 (even-aligned)
        lea     SCRATCH_SHIFT,a0
        bsr.w   rt_pack_hybrid
        movem.l (sp)+,d0-d4/a0-a2
        rts

; ---------------------------------------------------------------------------
; rt_convert_sprite_inplace: a0 = ptr to (w.w, h.w, data...)
; Idempotent! Leaves w < 2 or odd-addressed sprites untouched (bit 15 = 0).
; ---------------------------------------------------------------------------
rt_convert_sprite_inplace:
        movem.l d0-d5/a0-a3,-(sp)
        move.l  a0,d0
        btst    #0,d0
        bne.s   .ci_done
        move.w  (a0),d2                 ; w_cols
        bmi.s   .ci_done                ; already bit-15 tagged!
        cmpi.w  #2,d2
        blo.s   .ci_done                ; w == 1 stays untagged 5-byte format
        move.w  2(a0),d3                ; h_rows
        beq.s   .ci_done
        move.w  d2,d0
        ori.w   #$8000,d0
        move.w  d0,(a0)                 ; tag bit 15
        addq.l  #4,a0                   ; a0 -> data start
        move.w  d3,d4
        mulu.w  #5,d4                   ; col_bytes = h * 5
        move.w  d2,d5
        lsr.w   #1,d5                   ; num_pairs
        subq.w  #1,d5
.ci_pair:
        movea.l a0,a1                   ; col 2p
        lea     (a0,d4.w),a2            ; col 2p+1
        lea     SCRATCH_PAIR,a3
        move.w  d3,d1
        subq.w  #1,d1
.ci_row:
        move.b  (a1)+,(a3)+             ; m0
        move.b  (a2)+,(a3)+             ; m1
        move.b  (a1)+,(a3)+             ; p0h
        move.b  (a2)+,(a3)+             ; p0l
        move.b  (a1)+,(a3)+             ; p1h
        move.b  (a2)+,(a3)+             ; p1l
        move.b  (a1)+,(a3)+             ; p2h
        move.b  (a2)+,(a3)+             ; p2l
        move.b  (a1)+,(a3)+             ; p3h
        move.b  (a2)+,(a3)+             ; p3l
        dbra    d1,.ci_row
        ; Copy 10*h bytes (2*col_bytes, even!) back over a0 via words
        lea     SCRATCH_PAIR,a3
        move.w  d4,d1                   ; col_bytes = (10*h)/2 words
        subq.w  #1,d1
.ci_wb:
        move.w  (a3)+,(a0)+
        dbra    d1,.ci_wb
        dbra    d5,.ci_pair
.ci_done:
        movem.l (sp)+,d0-d5/a0-a3
        rts

; ---------------------------------------------------------------------------
; Phase 1 Hardware Guard & Credit Hooks
; ---------------------------------------------------------------------------
rt_video_mode_init:
        move.l  d0,-(sp)
        move.l  rt_vdo(pc),d0
        cmpi.l  #$00020000,d0
        bhs.s   .vmi_done
        bclr.b  #0,$ffff820a.l
        clr.b   $ffff8260.l
.vmi_done:
        move.l  (sp)+,d0
        rts

rt_screen_base_init:
        move.l  #SCREEN_DISP,d0
        movea.l d0,a0
        move.l  #SCREEN_DRAW,$00764c.l
        move.b  #$0f,$ffff8201.l
        clr.b   $ffff8203.l
        move.l  rt_vdo(pc),d0
        cmpi.l  #$00010000,d0
        blo.s   .sbi_done
        clr.b   $ffff820d.l
.sbi_done:
        rts

rt_toggle_hz:
        move.l  d0,-(sp)
        move.l  rt_vdo(pc),d0
        cmpi.l  #$00020000,d0
        bhs.s   .thz_done
        bchg.b  #1,$ffff820a.l
.thz_done:
        move.l  (sp)+,d0
        rts

; ---------------------------------------------------------------------------
; Phase 2E: Hardware-Safe Triple Buffering (VBL-ISR-only Shifter base write)
; Zero HBL-310 race across real ST/STE/Mega STE/TT030/Falcon 030 & Hatari.
; ---------------------------------------------------------------------------
rt_tb_enter:
        movem.l d0-d1/a0-a1,-(sp)
        ; Copy $0f0000..$0f7cff (32,000 B) -> SCREEN_BUF3 ($0e4000)
        lea     SCREEN_DISP,a0
        lea     SCREEN_BUF3,a1
        move.w  #7999,d0
.te_cp:
        move.l  (a0)+,(a1)+
        dbra    d0,.te_cp
        ; Determine current draw/hw from $00764e bit 7
        moveq   #1,d0                   ; draw = 1 ($0f8000)
        moveq   #0,d1                   ; hw   = 0 ($0f0000)
        tst.b   $00764e.w
        bmi.s   .te_got
        moveq   #0,d0
        moveq   #1,d1
.te_got:
        trap    #0
        move.w  #$2700,sr
        move.b  d1,RT_BASE+(rt_tb_hw-rt_start)
        move.b  d1,RT_BASE+(rt_tb_latched-rt_start)
        st.b    RT_BASE+(rt_tb_ready-rt_start)
        move.b  d0,RT_BASE+(rt_tb_draw-rt_start)
        ; Sync Shifter base to hw
        add.w   d1,d1
        lea     rt_tb_hw13(pc),a0
        move.w  (a0,d1.w),d0
        lea     $ffff8200.w,a0
        movep.w d0,1(a0)
        move.l  rt_vdo(pc),d0
        cmpi.l  #$00010000,d0
        blo.s   .te_nolo
        clr.b   $ffff820d.w
.te_nolo:
        move.b  #1,RT_BASE+(rt_tb_on-rt_start)
        clr.b   RT_BASE+(rt_hud_sp_mask-rt_start)
        clr.b   RT_BASE+(rt_hud_tm_mask-rt_start)
        clr.b   RT_BASE+(rt_hud_1buf-rt_start)
        bsr.w   rt_hud_cache_inval
        clr.b   RT_BASE+(rt_tb_rect_cnt-rt_start)
        clr.b   RT_BASE+(rt_tb_rect_cnt+1-rt_start)
        clr.b   RT_BASE+(rt_tb_rect_cnt+2-rt_start)
        move.b  #1,RT_BASE+(rt_tb_full_dirty-rt_start)
        move.b  #1,RT_BASE+(rt_tb_full_dirty+1-rt_start)
        move.b  #1,RT_BASE+(rt_tb_full_dirty+2-rt_start)
        move.b  #1,RT_BASE+(rt_tb_sky_dirty-rt_start)
        move.b  #1,RT_BASE+(rt_tb_sky_dirty+1-rt_start)
        move.b  #1,RT_BASE+(rt_tb_sky_dirty+2-rt_start)
        clr.b   RT_BASE+(rt_tb_prev_sky-rt_start)
        clr.b   RT_BASE+(rt_tb_prev_sky+1-rt_start)
        clr.b   RT_BASE+(rt_tb_prev_sky+2-rt_start)
        move.b  #152,RT_BASE+(rt_tb_prev_grassy-rt_start)
        move.b  #152,RT_BASE+(rt_tb_prev_grassy+1-rt_start)
        move.b  #152,RT_BASE+(rt_tb_prev_grassy+2-rt_start)
        move.l  #1,RT_BASE+(rt_hor_gen-rt_start)
        lea     RT_BASE+(rt_tb_hor_key-rt_start),a0
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)
        clr.b   RT_BASE+(rt_tb_hor_ymin-rt_start)
        clr.b   RT_BASE+(rt_tb_hor_ymin+1-rt_start)
        clr.b   RT_BASE+(rt_tb_hor_ymin+2-rt_start)
        move.w  #$0300,sr
        movem.l (sp)+,d0-d1/a0-a1
        st.b    $007524.w
        rts

rt_tb_wait:
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        bne.s   .tw_ret
.tw_lp:
        tst.b   $007668.w
        bne.s   .tw_lp
.tw_ret:
        rts

rt_tb_flip:
        addq.l  #1,RT_BASE+(rt_frame_cnt-rt_start)
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        bne.s   .tf_tb
        ; Standard 2-buffer flip (menus / non-race)
        trap    #0
        bchg.b  #7,$00764e.w
        bchg.b  #7,$ffff8203.w
        move.w  #$2500,sr
        move.l  $007654.w,$007650.w
        move.l  $00765c.w,$007660.w
        move.w  #$0300,sr
        st.b    $007668.w
        rts
.tf_tb:
        movem.l d0-d2/a0,-(sp)          ; saved on USP before trap #0
        trap    #0
        move.w  #$2500,sr
.tf_retry:
        ; Wait only if a previous completed frame is still queued
        tst.b   RT_BASE+(rt_tb_ready-rt_start)
        bpl.w   .tf_wait_rdy
        ; If all 3 buffers are occupied (hw != latched), queue & wait 1 VBL to free old hw
        move.b  rt_tb_hw(pc),d0
        cmp.b   rt_tb_latched(pc),d0
        bne.s   .tf_queue_wait
        ; hw == latched AND ready == $ff!
        ; If Timer B is armed ($fffffa1b != 0), raster is on lines 0..199
        ; (>= 27..77 lines before HBL 260/310, VBL not pending) -> safe direct Shifter write!
        tst.b   $fffffa1b.w
        beq.s   .tf_queue_now           ; bottom border -> queue safely for VBL ISR
        moveq   #0,d0
        move.b  rt_tb_draw(pc),d0
        move.b  d0,RT_BASE+(rt_tb_latched-rt_start)
        add.w   d0,d0
        lea     rt_tb_hw13(pc),a0
        move.w  (a0,d0.w),d1
        lea     $ffff8200.w,a0
        movep.w d1,1(a0)
        move.l  rt_vdo(pc),d0
        cmpi.l  #$00010000,d0
        blo.s   .tf_pick
        clr.b   $ffff820d.w
        bra.s   .tf_pick
.tf_queue_now:
        move.b  rt_tb_draw(pc),RT_BASE+(rt_tb_ready-rt_start)
        bra.s   .tf_pick
.tf_queue_wait:
        move.b  rt_tb_draw(pc),RT_BASE+(rt_tb_ready-rt_start)
        move.w  #$2300,sr
.tf_wait_free:
        tst.b   RT_BASE+(rt_tb_ready-rt_start)
        bpl.s   .tf_wait_free
        move.w  #$2500,sr
.tf_pick:
        moveq   #0,d0
        move.b  rt_tb_hw(pc),d1
        move.b  rt_tb_latched(pc),d2
.pf_lp:
        cmp.b   d1,d0
        beq.s   .pf_nxt
        cmp.b   d2,d0
        beq.s   .pf_nxt
        cmp.b   rt_tb_ready(pc),d0
        bne.s   .pf_ok
.pf_nxt:
        addq.w  #1,d0
        bra.s   .pf_lp
.pf_ok:
        move.b  d0,RT_BASE+(rt_tb_draw-rt_start)
        lsl.w   #2,d0
        lea     rt_tb_addrs(pc),a0
        move.l  (a0,d0.w),$00764c.w
        move.w  #$0300,sr
        movem.l (sp)+,d0-d2/a0
        rts
.tf_wait_rdy:
        move.w  #$2300,sr
.tf_wr_lp:
        tst.b   RT_BASE+(rt_tb_ready-rt_start)
        bpl.s   .tf_wr_lp
        move.w  #$2500,sr
        bra.w   .tf_retry

rt_vbl_hook:
        move.w  #$2700,sr
        clr.b   $fffffa1b.w
        move.l  a0,-(sp)                ; kept on stack for $1ad2
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        beq.s   .vh_orig
        movem.l d0-d1,-(sp)
        ; 1. If Shifter just switched at this VBL, advance hw & Timer B slot
        moveq   #0,d0
        move.b  rt_tb_latched(pc),d0
        cmp.b   rt_tb_hw(pc),d0
        beq.s   .vh_chk_rdy
        move.b  d0,RT_BASE+(rt_tb_hw-rt_start)
        lsl.w   #3,d0
        lea     $0076e6.w,a0
        adda.w  d0,a0
        move.l  (a0)+,$007650.w
        move.l  (a0),$007660.w
        ; 2. If a completed frame is ready, write Shifter base for NEXT VBL
.vh_chk_rdy:
        moveq   #0,d0
        move.b  rt_tb_ready(pc),d0
        bmi.s   .vh_done
        move.b  d0,RT_BASE+(rt_tb_latched-rt_start)
        st.b    RT_BASE+(rt_tb_ready-rt_start)
        add.w   d0,d0
        lea     rt_tb_hw13(pc),a0
        move.w  (a0,d0.w),d1
        lea     $ffff8200.w,a0
        movep.w d1,1(a0)
        move.l  rt_vdo(pc),d0
        cmpi.l  #$00010000,d0
        blo.s   .vh_done
        clr.b   $ffff820d.w
.vh_done:
        movem.l (sp)+,d0-d1
.vh_orig:
        jmp     $001a9e.w

rt_tb_select:
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        beq.s   .ts_orig
        moveq   #0,d0
        move.b  rt_tb_draw(pc),d0
        lsl.w   #3,d0
        lea     $0076e6.w,a0
        adda.w  d0,a0
        movea.l (a0)+,a2
        movea.l (a0),a3
        move.l  a2,$007654.w
        move.l  a3,$00765c.w
        rts
.ts_orig:
        lea     $0076ee.w,a0
        move.l  $007650.w,d0
        cmp.l   (a0),d0
        bcs.s   .ts_do
        beq.s   .ts_add
        subq.l  #8,a0
        bra.s   .ts_do
.ts_add:
        addq.l  #8,a0
.ts_do:
        movea.l (a0)+,a2
        movea.l (a0),a3
        move.l  a2,$007654.w
        move.l  a3,$00765c.w
        rts

; ---------------------------------------------------------------------------
; Phase 2F: Lazy 3-Bit Per-Buffer HUD Dirty Mask + Banner Dirty Hook ($10c8)
; Cuts SPEED/SCORE/TIME HUD redraws by 3x across the 3 rotating buffers.
; ---------------------------------------------------------------------------
rt_hud_and_flip:
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        bne.s   .hf_tb
        jsr     $0064a4.w
        bra.w   rt_tb_flip
.hf_tb:
        tst.b   $007873.w
        bne.s   .hf_chk_tm
        move.b  #7,RT_BASE+(rt_hud_sp_mask-rt_start)
.hf_chk_tm:
        tst.b   $007874.w
        bne.s   .hf_apply
        move.b  #7,RT_BASE+(rt_hud_tm_mask-rt_start)
.hf_apply:
        moveq   #0,d0
        move.b  rt_tb_draw(pc),d0
        bclr.b  d0,RT_BASE+(rt_hud_sp_mask-rt_start)
        beq.s   .hf_tm_bit
        clr.b   $007873.w
.hf_tm_bit:
        bclr.b  d0,RT_BASE+(rt_hud_tm_mask-rt_start)
        beq.s   .hf_call
        clr.b   $007874.w
        clr.b   $007873.w
.hf_call:
        move.b  #1,RT_BASE+(rt_hud_1buf-rt_start)
        jsr     $0064a4.w
        clr.b   RT_BASE+(rt_hud_1buf-rt_start)
        ; Force full 4-plane & sky clear next visit if banner text hit playfield
        tst.b   $008417.l
        bne.s   .hf_dirty
        tst.b   $00861a.l
        bne.s   .hf_dirty
        tst.w   $008530.l
        bne.w   rt_tb_flip
.hf_dirty:
        moveq   #0,d0
        move.b  rt_tb_draw(pc),d0
        lea     RT_BASE+(rt_tb_full_dirty-rt_start),a0
        move.b  #1,(a0,d0.w)
        lea     RT_BASE+(rt_tb_sky_dirty-rt_start),a0
        move.b  #1,(a0,d0.w)
        lea     RT_BASE+(rt_tb_hor_ymin-rt_start),a0
        clr.b   (a0,d0.w)
        bra.w   rt_tb_flip

rt_hud_cache_inval:
        movem.l d0/a0,-(sp)
        lea     RT_BASE+(rt_hud_sp_cache-rt_start),a0
        moveq   #-1,d0
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        movem.l (sp)+,d0/a0
        rts

rt_hud_3buf:
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        bne.s   .h3_tb
        move.l  a0,-(sp)
        jsr     (a6)
        movea.l (sp)+,a0
        eori.b  #$80,1(a0)
        jmp     (a6)
.h3_tb:
        tst.b   RT_BASE+(rt_hud_1buf-rt_start)
        beq.w   .h3_all3
        bclr.b  #7,1(a0)                ; 1-buffer lazy HUD draw
        ; Phase 2G: per-buffer SPEED/SCORE character diff-skip
        cmpa.l  #$00843b,a0
        beq.s   .h3_speed
        cmpa.l  #$008443,a0
        beq.s   .h3_score
        jmp     (a6)
.h3_speed:
        moveq   #0,d0
        move.b  rt_tb_draw(pc),d0
        lsl.w   #2,d0
        lea     RT_BASE+(rt_hud_sp_cache-rt_start),a1
        adda.w  d0,a1
        move.b  3(a0),d0                ; color ($83 yellow / $80 red)
        cmp.b   (a1),d0
        beq.s   .h3_sp_diff
        move.l  3(a0),(a1)              ; $843e is even & a1 is even -> copy [col,d0,d1,d2]
        jmp     (a6)
.h3_sp_diff:
        addq.l  #4,a0                   ; src = $843f (3 digits)
        addq.l  #1,a1                   ; cache = [d0,d1,d2]
        moveq   #3,d0
        moveq   #$20,d1
        moveq   #$03,d2
        bra.s   .h3_diff
.h3_score:
        moveq   #0,d0
        move.b  rt_tb_draw(pc),d0
        lsl.w   #3,d0
        lea     RT_BASE+(rt_hud_sc_cache-rt_start),a1
        adda.w  d0,a1
        addq.l  #4,a0                   ; src = $8447 (ODD! byte ops only)
        moveq   #8,d0
        moveq   #$1f,d1
        moveq   #$01,d2
.h3_diff:
        movem.l d2-d5/a2-a3,-(sp)
        moveq   #0,d3                   ; first = 0
.hd_f:
        move.b  (a0,d3.w),d5
        cmp.b   (a1,d3.w),d5
        bne.s   .hd_got_f
        addq.w  #1,d3
        cmp.w   d0,d3
        blo.s   .hd_f
        movem.l (sp)+,d2-d5/a2-a3
        rts                             ; all chars match cache -> skip $1d6e
.hd_got_f:
        move.w  d0,d4
        subq.w  #1,d4                   ; last = len - 1
.hd_l:
        move.b  (a0,d4.w),d5
        cmp.b   (a1,d4.w),d5
        bne.s   .hd_got_l
        subq.w  #1,d4
        bra.s   .hd_l
.hd_got_l:
        lea     RT_BASE+(rt_hud_tmp-rt_start),a2
        move.b  #$16,(a2)+
        add.b   d3,d1                   ; base_col + first
        move.b  d1,(a2)+
        move.b  d2,(a2)+                ; row
        move.b  -1(a0),(a2)+            ; col_byte (always emit!)
.hd_em:
        move.b  (a0,d3.w),d5
        cmp.b   (a1,d3.w),d5
        beq.s   .hd_same
        move.b  d5,(a1,d3.w)
        move.b  d5,(a2)+
        bra.s   .hd_nxt
.hd_same:
        move.b  #$20,(a2)+              ; space cursor-advance skip
.hd_nxt:
        addq.w  #1,d3
        cmp.w   d4,d3
        bls.s   .hd_em
        clr.b   (a2)
        lea     RT_BASE+(rt_hud_tmp-rt_start),a0
        movem.l (sp)+,d2-d5/a2-a3
        jmp     (a6)
.h3_all3:
        bclr.b  #7,1(a0)                ; never add $8000 (would smash RT_BASE on $0e4000!)
        bsr.w   rt_hud_cache_inval
rt_draw_all3:
        move.l  $00764c.w,-(sp)
        move.l  a0,-(sp)
        move.l  #SCREEN_DISP,$00764c.w
        jsr     (a6)
        movea.l (sp),a0
        move.l  #SCREEN_DRAW,$00764c.w
        jsr     (a6)
        movea.l (sp)+,a0
        move.l  #SCREEN_BUF3,$00764c.w
        jsr     (a6)
        move.l  (sp)+,$00764c.w
        rts

rt_stage_3buf:
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        bne.s   .s3_tb
        move.b  #$16,6(a0)
        move.w  d1,$a(a0)
        jmp     $001d6e.w
.s3_tb:
        clr.b   6(a0)                   ; NUL-terminate before hardcoded $16 $88 half
        move.l  a6,-(sp)
        lea     $001d6e.w,a6
        bsr.w   rt_hud_3buf
        movea.l (sp)+,a6
        rts

rt_txt_pos16:
        move.b  (a0)+,d0
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        beq.s   .tp_ok
        andi.b  #$7f,d0                 ; guard: never add $8000 while SCREEN_BUF3 is active!
.tp_ok:
        moveq   #0,d1
        lsr.b   #1,d0                   ; preserves X = bit 0 across rts for roxl.w #1,d1!
        rts

rt_prog_3buf:
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        bne.s   .p3_tb
        move.l  a0,-(sp)
        jsr     $001b38.w
        movea.l (sp)+,a0
        addi.b  #$80,1(a0)
        jmp     $001b38.w
.p3_tb:
        move.l  a6,-(sp)
        lea     $001b38.w,a6
        bsr.w   rt_draw_all3
        movea.l (sp)+,a6
        rts

rt_gameover_3buf:
        lea     $0084ab.l,a0
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        beq.s   .go_2buf
        move.l  a6,-(sp)
        lea     $001cd2.w,a6
        bsr.w   rt_draw_all3
        movea.l (sp)+,a6
        rts
.go_2buf:
        jmp     $001cd2.w

rt_tb_exit:
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        bne.s   .tx_tb
        move.l  $00764c.w,d0
        movea.l d0,a0
        bchg    #15,d0
        movea.l d0,a1
        move.w  #$c7,d7
        jmp     $00353c.w
.tx_tb:
        movem.l d0-d1/a0-a1,-(sp)       ; saved on USP before trap #0
        trap    #0
        move.w  #$2700,sr
.tx_drain:
        tst.b   RT_BASE+(rt_tb_ready-rt_start)
        bpl.s   .tx_wait
        move.b  rt_tb_hw(pc),d0
        cmp.b   rt_tb_latched(pc),d0
        beq.s   .tx_drained
.tx_wait:
        st.b    $007668.w
        move.w  #$2300,sr
.tx_wv1:
        tst.b   $007668.w
        bne.s   .tx_wv1
        move.w  #$2700,sr
        bra.s   .tx_drain
.tx_drained:
        move.w  #$2300,sr
        ; Now rt_tb_hw (0..2) is stable on Shifter; sync both $0f0000 and $0f8000
        moveq   #0,d0
        move.b  rt_tb_hw(pc),d0
        lsl.w   #2,d0
        lea     rt_tb_addrs(pc),a0
        movea.l (a0,d0.w),a1
        tst.b   RT_BASE+(rt_tb_hw-rt_start)
        beq.s   .tx_chk1
        movea.l a1,a0
        lea     SCREEN_DISP,a1
        move.w  #7999,d1
.tx_cp0:
        move.l  (a0)+,(a1)+
        dbra    d1,.tx_cp0
.tx_chk1:
        moveq   #0,d0
        move.b  rt_tb_hw(pc),d0
        cmpi.b  #1,d0
        beq.s   .tx_reset
        lsl.w   #2,d0
        lea     rt_tb_addrs(pc),a0
        movea.l (a0,d0.w),a0
        lea     SCREEN_DRAW,a1
        move.w  #7999,d1
.tx_cp1:
        move.l  (a0)+,(a1)+
        dbra    d1,.tx_cp1
.tx_reset:
        move.w  #$2700,sr
        clr.b   RT_BASE+(rt_tb_on-rt_start)
        clr.b   RT_BASE+(rt_tb_hw-rt_start)
        clr.b   RT_BASE+(rt_tb_latched-rt_start)
        st.b    RT_BASE+(rt_tb_ready-rt_start)
        move.b  #1,RT_BASE+(rt_tb_draw-rt_start)
        move.l  #SCREEN_DRAW,$00764c.w
        move.l  $0076e6.w,$007650.w
        move.l  $0076ea.w,$007660.w
        move.l  $0076ee.w,$007654.w
        move.l  $0076f2.w,$00765c.w
        lea     $ffff8200.w,a0
        move.w  #$0f00,d0
        movep.w d0,1(a0)
        move.l  rt_vdo(pc),d0
        cmpi.l  #$00010000,d0
        blo.s   .tx_wfinal
        clr.b   $ffff820d.w
.tx_wfinal:
        st.b    $007668.w
        move.w  #$2300,sr
.tx_wv2:
        tst.b   $007668.w
        bne.s   .tx_wv2
        ifd     ARCADE_2MB
        jsr     RT_2MB_EXT+(rt2_stop_sfx_only-rt2_start)
        endc
        move.w  #$0300,sr
        movem.l (sp)+,d0-d1/a0-a1
        rts

; ---------------------------------------------------------------------------
; Phase 2C: Zero-stop Timer B ISR ($1ad6) & VBL +1 scanline align ($1aa8)
; Cuts Timer B from 14,357 -> ~4,750 cyc/VBL (frees ~19k cyc per 2-VBL frame).
; ---------------------------------------------------------------------------
rt_vbl_tb:
        move.l  d0,-(sp)
        move.b  (a0)+,d0
        addq.b  #1,d0                   ; +1 line matches original stop #$2100
        move.b  d0,$fffffa21.w
        move.l  a0,$007664.w
        move.l  (sp)+,d0
        rts

rt_timerb:
        move.l  a0,-(sp)
        movea.l $007658.w,a0
        move.l  (a0)+,$ffff8244.w       ; update colors 2 & 3 in HBLANK
        move.l  a0,$007658.w
        clr.b   $fffffa1b.w             ; stop Timer B before reloading TBDR
        movea.l $007664.w,a0
        move.b  (a0)+,$fffffa21.w       ; next delta (Z=1 if end sentinel 0)
        beq.s   .tb_end
        move.l  a0,$007664.w
        move.b  #$08,$fffffa1b.w        ; re-arm Event Count Mode
.tb_end:
        movea.l (sp)+,a0
        bclr.b  #0,$fffffa0f.w          ; clear MFP ISRA bit 0
        rte

rt_title_credit:
        lea     $006dd0.w,a0
        jsr     $001b38.w
        lea     rt_credit_str(pc),a0
        jsr     $001b38.w
        rts

rt_credit_str:
        ifd     ARCADE_2MB
        dc.b    $16,$86,$17,$81,"ARCADE 2MB  BY DAD PRG V2;0",0
        else
        dc.b    $16,$88,$17,$81,"ENHANCED BY DAD PRG V1;1",0
        endc
        even

; ---------------------------------------------------------------------------
; Phase 1 Race-Start Reset & 200 Hz Speed-Parity Hooks
; ---------------------------------------------------------------------------
rt_race_init:
        clr.l   RT_BASE+(rt_frame_cnt-rt_start)
        clr.l   RT_BASE+(rt_rival_draws-rt_start)
        clr.l   RT_BASE+(rt_rival_sub8_draws-rt_start)
        clr.w   RT_BASE+(rt_rival_shift_mask-rt_start)
        clr.w   RT_BASE+(rt_steer_rem-rt_start)
        clr.w   RT_BASE+(rt_skid_rem-rt_start)
        clr.w   RT_BASE+(rt_rival_rem-rt_start)
        clr.b   RT_BASE+(rt_tc_odd-rt_start)
        clr.l   RT_BASE+(rt_rival_zmask-rt_start)
        clr.b   RT_BASE+(rt_tb_on-rt_start)
        clr.b   RT_BASE+(rt_tb_hw-rt_start)
        clr.b   RT_BASE+(rt_tb_latched-rt_start)
        st.b    RT_BASE+(rt_tb_ready-rt_start)
        move.b  #1,RT_BASE+(rt_tb_draw-rt_start)
        clr.w   RT_BASE+(rt_recen_rem-rt_start)
        clr.w   $00852e.l
        jsr     $001a5e.w
        lea     $0000.w,a0
        rts

rt_steer:
        move.b  $007525.l,d0
        muls.w  d0,d2
        tst.w   d2
        bne.s   .st_nz
        clr.w   RT_BASE+(rt_steer_rem-rt_start)
        rts
.st_nz:
        add.w   rt_steer_rem(pc),d2
        ext.l   d2
        divs.w  #$0014,d2
        swap    d2
        move.w  d2,RT_BASE+(rt_steer_rem-rt_start)
        swap    d2
        rts

rt_skid:
        move.b  $007525.l,d3
        mulu.w  #$01e0,d3
        move.l  d0,-(sp)
        moveq   #0,d0
        move.w  rt_skid_rem(pc),d0
        add.l   d0,d3
        move.l  (sp)+,d0
        divu.w  #$00c8,d3
        swap    d3
        move.w  d3,RT_BASE+(rt_skid_rem-rt_start)
        swap    d3
        rts

rt_rival_z:
        mulu.w  $008530.l,d6
        move.l  d0,-(sp)
        moveq   #0,d0
        move.w  $00852e.l,d0
        add.l   d0,d6
        move.l  (sp)+,d0
        divu.w  #2000,d6
        swap    d6
        move.w  d6,$00852e.l
        swap    d6
        rts

rt_rival_weave:
        mulu.w  #$0050,d4
        add.w   rt_rival_rem(pc),d4
        andi.l  #$0000ffff,d4
        divu.w  #$00c8,d4
        swap    d4
        move.w  d4,RT_BASE+(rt_rival_rem-rt_start)
        swap    d4
        rts

rt_recenter:
        move.b  $007525.l,d0
        mulu.w  #$0064,d0
        add.w   rt_recen_rem(pc),d0
        andi.l  #$0000ffff,d0
        divu.w  #$00c8,d0
        swap    d0
        move.w  d0,RT_BASE+(rt_recen_rem-rt_start)
        swap    d0
        rts

; ---------------------------------------------------------------------------
; Phase 2: Pre-Shifted Smooth Rival Bike Draw ($325a -> $329e)
; Preserves d6, d7, a4, a5, a6.
; ---------------------------------------------------------------------------
rt_draw_rival:
        ; Inputs: a0 = rival+6, d1.w = -$6(a0) (0..4), d6.w = scale*4 (0..$60),
        ;         d7.b = scale+$10, a5 = road row, a6 = Y row
        ; Determine tbl_idx (0..12) in d2
        moveq   #0,d2
        tst.w   d1
        beq.s   .dr_tbl_ok
        move.w  d1,d2                   ; 1..4 (note color c = d1 - 1 = 0..3)
        tst.b   1(a0)
        beq.s   .dr_tbl_ok              ; 1..4: straight color c
        addq.w  #4,d2                   ; 5..8: right-lean color c
        tst.b   1(a0)
        bpl.s   .dr_tbl_ok
        addq.w  #4,d2                   ; 9..12: left-lean color c
.dr_tbl_ok:
        ; Compute idx = tbl_idx * 25 + scale
        move.w  d6,d3
        lsr.w   #2,d3                   ; scale 0..24
        move.w  d2,d0
        mulu.w  #RIVAL_NSCALES,d0
        add.w   d3,d0                   ; d0 = idx (0..324)

        ; Read original unshifted width (0 = dummy sentinel)
        lea     rt_rival_origw(pc),a1
        moveq   #0,d3
        move.b  (a1,d0.w),d3
        bne.s   .dr_have_w
        rts
.dr_have_w:
        ifd     ARCADE_2MB
        jsr     RT_2MB_EXT+(rt2_check_pass_sfx-rt2_start)
        endc
        ; Exact 1-pixel screen X using $3e64..$3e84 formula
        move.w  d0,-(sp)                ; save table idx
        move.w  d3,-(sp)                ; save w_orig
        move.w  -$4(a0),d0              ; rival X offset
        move.w  d7,d3
        andi.w  #$00ff,d3
        addi.w  #$fff6,d3               ; d3 = d7 - 10
        move.w  d0,d1
        muls.w  #6,d1
        divs.w  d3,d1
        muls.w  $100(a5),d0
        swap    d0
        sub.w   d0,d1
        add.w   $80(a5),d1
        move.w  (sp)+,d3                ; w_orig
        lsl.w   #2,d3                   ; w_orig * 4
        sub.w   d3,d1                   ; d1 = exact 1-pixel screen X!

        ; Choose shift slot & x_col (no 8-px snap!)
        move.w  rt_preshift_mode(pc),d0
        beq.s   .dr_2px
        cmpi.w  #2,d0
        beq.s   .dr_ste_hw
        ; 1-px mode (2 MB+): 8 shifts (0..7)
        move.w  d1,d2
        andi.w  #7,d2                   ; shift_idx = 0..7
        move.w  d2,d3                   ; pixel shift bit = 0..7
        asr.w   #3,d1                   ; x_col = floor(X / 8)
        move.w  (sp)+,d0                ; table idx
        lsl.w   #3,d0                   ; * 8 shifts
        add.w   d2,d0
        bra.s   .dr_lookup
.dr_ste_hw:
        ; 1-px STE HW Blitter skew mode (1 slot per table/scale, even word-aligned!)
        move.w  (sp)+,d0                ; table idx (0..324)
        move.w  d1,-(sp)                ; save exact X
        lea     rt_rival_origw(pc),a1
        moveq   #0,d3
        move.b  (a1,d0.w),d3            ; origw (1..4)
        addq.w  #1,d3
        lsr.w   #1,d3                   ; w_even_words (1 or 2)
        move.w  d1,d2
        andi.w  #15,d2                  ; HW skew 0..15
        tst.w   d1
        bmi.s   .dr_hw_clip
        asr.w   #4,d1                   ; x_word = X >> 4
        add.w   d1,d3
        tst.w   d2
        beq.s   .dr_hw_ev
        cmpi.w  #20,d3                  ; skew>0 needs +1 spillover word
        bhs.s   .dr_hw_clip
        move.w  d2,RT_BASE+(rt_spr_skew-rt_start)
        bra.s   .dr_hw_ok
.dr_hw_ev:
        cmpi.w  #20,d3                  ; skew==0 fits if <= 20
        bhi.s   .dr_hw_clip
        clr.w   RT_BASE+(rt_spr_skew-rt_start)
.dr_hw_ok:
        add.w   d1,d1                   ; x_col = x_word * 2 (even!)
        addq.l  #2,sp
        move.w  d2,d3
        andi.w  #7,d3                   ; pixel shift bit 0..7
        bra.s   .dr_lookup
.dr_hw_clip:
        move.w  (sp)+,d1
        clr.w   RT_BASE+(rt_spr_skew-rt_start)
        move.w  d1,d3
        andi.w  #7,d3
        addq.w  #4,d1
        asr.w   #3,d1
        move.w  d3,d2
        bra.s   .dr_lookup
.dr_2px:
        ; 2-px mode (1 MB): 4 shifts (0, 2, 4, 6)
        addq.w  #1,d1
        andi.w  #$fffe,d1               ; round to nearest even pixel
        move.w  d1,d3
        andi.w  #6,d3                   ; pixel shift bit = 0, 2, 4, 6
        move.w  d3,d2
        lsr.w   #1,d2                   ; shift_idx = 0..3
        asr.w   #3,d1                   ; x_col = floor(X / 8)
        move.w  (sp)+,d0                ; table idx
        lsl.w   #2,d0                   ; * 4 shifts
        add.w   d2,d0
.dr_lookup:
        ; Verification counters
        addq.l  #1,RT_BASE+(rt_rival_draws-rt_start)
        tst.w   d2
        beq.s   .dr_cnt_ok
        addq.l  #1,RT_BASE+(rt_rival_sub8_draws-rt_start)
.dr_cnt_ok:
        moveq   #1,d2
        lsl.w   d3,d2
        or.w    d2,RT_BASE+(rt_rival_shift_mask-rt_start)

        ; Fetch pre-shifted sprite pointer
        movea.l rt_rival_ptrtbl(pc),a0
        lsl.w   #2,d0
        movea.l (a0,d0.w),a0
        cmpa.l  #DUMMY_SPR,a0
        bne.s   .dr_draw
        rts
.dr_draw:
        move.w  d1,-(sp)                ; save x_col
        moveq   #0,d1                   ; vertical Y offset = 0 (matches $3298)
        bsr.s   rt_vclip_inner
        beq.s   .dr_vclipped
        move.w  (sp)+,d1                ; restore x_col
        bra.w   rt_hclip_xcol
.dr_vclipped:
        clr.w   RT_BASE+(rt_spr_skew-rt_start)
        addq.l  #2,sp
        rts

; ---------------------------------------------------------------------------
; Phase 2: Sprite Vertical Clip ($3de0) & Internal Helper
; rt_vclip: exact $3de0..$3e2c semantics (pops caller return addr if clipped!)
; Sets rt_spr_fmt, rt_spr_orig_w, rt_spr_clip_start, rt_spr_clip_skip.
; Leaves a0 pointing at sprite data start (immediately after w.w, h.w).
; ---------------------------------------------------------------------------
rt_vclip:
        bsr.s   rt_vclip_inner
        beq.s   .vc_skip_caller
        rts
.vc_skip_caller:
        addq.l  #4,sp                   ; same as original $3e2a
        rts

; Returns CCR Z=1 if completely clipped, Z=0 if visible. Preserves d0!
rt_vclip_inner:
        move.w  d0,-(sp)
        suba.l  a2,a2
        move.w  (a0)+,d2                ; raw w_cols (bit 15 = hybrid pair tag)
        move.w  d2,d0
        andi.w  #$8000,d0
        move.w  d0,RT_BASE+(rt_spr_fmt-rt_start)
        andi.w  #$7fff,d2
        move.w  d2,RT_BASE+(rt_spr_orig_w-rt_start)
        move.w  (a0)+,d3                ; h_rows
        move.w  d3,d4                   ; vis_h = h_rows
        movea.w d3,a3                   ; a3 = orig_h
        clr.w   RT_BASE+(rt_spr_clip_start-rt_start)
        clr.w   RT_BASE+(rt_spr_clip_skip-rt_start)
        add.b   $20(a6),d1
        add.b   d1,d3
        sub.b   (a6),d1
        bcc.s   .vc_no_bot
        neg.b   d1
        sub.b   d1,d4
        bls.s   .vc_gone
        ext.w   d1
        move.w  d1,RT_BASE+(rt_spr_clip_skip-rt_start)
        mulu.w  #5,d1
        movea.w d1,a2
.vc_no_bot:
        subi.w  #$d8,d3
        bls.s   .vc_calc_y
        sub.w   d3,d4
        bls.s   .vc_gone
        move.w  d3,RT_BASE+(rt_spr_clip_start-rt_start)
        add.w   d3,RT_BASE+(rt_spr_clip_skip-rt_start)
        mulu.w  #5,d3
        adda.w  d3,a2
        moveq   #0,d3
.vc_calc_y:
        neg.w   d3
        move.w  d3,RT_BASE+(rt_spr_ytop-rt_start)
        mulu.w  #5,d3
        lsl.w   #5,d3
        addi.w  #$1e00,d3
        add.l   $00764c.l,d3
        movea.l d3,a1
        move.w  (sp)+,d0
        tst.w   d4                      ; Z=0 (vis_h > 0)
        rts
.vc_gone:
        move.w  (sp)+,d0
        moveq   #0,d4                   ; Z=1 (clipped out)
        rts

; ---------------------------------------------------------------------------
; Phase 2: Sprite Entry $3ecc (player bike / crash / start lights)
; ---------------------------------------------------------------------------
rt_draw_3ecc:
        suba.l  a2,a2
        move.w  (a0)+,d2
        move.w  d2,d3
        andi.w  #$8000,d3
        move.w  d3,RT_BASE+(rt_spr_fmt-rt_start)
        andi.w  #$7fff,d2
        move.w  d2,RT_BASE+(rt_spr_orig_w-rt_start)
        move.w  (a0)+,d4                ; h_rows
        movea.w d4,a3                   ; orig_h
        clr.w   RT_BASE+(rt_spr_clip_start-rt_start)
        clr.w   RT_BASE+(rt_spr_clip_skip-rt_start)
        add.w   d4,d0
        subi.w  #$98,d0
        neg.w   d0
        move.w  d0,RT_BASE+(rt_spr_ytop-rt_start)
        mulu.w  #5,d0
        lsl.w   #5,d0
        addi.w  #$1e00,d0
        add.l   $00764c.l,d0
        movea.l d0,a1
        ; Fall through into rt_hclip_snap

; ---------------------------------------------------------------------------
; Phase 2: Horizontal 8-px Snap ($3e9c) + Unified Hybrid Blitter
; ---------------------------------------------------------------------------
rt_hclip_snap:
        addq.w  #4,d1
        andi.w  #$fff8,d1
        asr.w   #3,d1

; Inputs: a0 = sprite data start, a1 = screen row base (X=0), d1.w = x_col,
;         d2.w = w_cols, d4.w = vis_h, a3 = orig_h
; Preserves d5-d7, a4-a6.
rt_hclip_xcol:
        movem.l d5-d7/a4-a6,-(sp)
        moveq   #0,d5                   ; skip_left = 0
        tst.w   d1
        bpl.s   .hc_nonneg
        neg.w   d1
        cmp.w   d2,d1
        bhs.w   .hc_done                ; skip_left >= w -> off left edge
        move.w  d1,d5                   ; skip_left = -x_col
        sub.w   d1,d2                   ; rem_cols = w - skip_left (1..w-1)
        moveq   #0,d1                   ; x_col = 0
        bra.s   .hc_addr
.hc_nonneg:
        cmpi.w  #40,d1
        bge.w   .hc_done                ; x_col >= 40 -> off right edge
        moveq   #40,d0
        sub.w   d1,d0                   ; max_vis = 40 - x_col (1..40)
        cmp.w   d0,d2
        bls.s   .hc_addr                ; w <= max_vis -> fits completely
        move.w  d0,d2                   ; rem_cols = 40 - x_col (1..39)
.hc_addr:
        ; Clamp safety: vis_h must be > 0
        tst.w   d4
        ble.w   .hc_done
        ; Phase 2G: Log per-buffer sprite bounding rect (STE) & sky_dirty (all)
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        beq.w   .hc_nolog
        tst.w   RT_BASE+(rt_ste_blt-rt_start)
        bne.s   .hl_ste
        moveq   #0,d0
        move.b  rt_tb_draw(pc),d0
        move.w  rt_spr_ytop(pc),d7      ; d7 saved at entry, unused until loop setup
        bpl.s   .hly_nn
        moveq   #0,d7
.hly_nn:
        cmpi.w  #152,d7
        bhs.w   .hc_nolog
        lea     RT_BASE+(rt_tb_hor_ymin-rt_start),a4
        cmp.b   (a4,d0.w),d7            ; unsigned byte compare (0..151 vs 0..152)
        bhs.w   .hc_nolog
        move.b  d7,(a4,d0.w)
        cmp.b   $0083d5.l,d7            ; y_top < cur_sky?
        bhs.w   .hc_nolog
        lea     RT_BASE+(rt_tb_sky_dirty-rt_start),a4
        move.b  #1,(a4,d0.w)
        bra.w   .hc_nolog
.hl_ste:
        movem.l d1-d2/d4/a4,-(sp)
        moveq   #0,d0
        move.b  rt_tb_draw(pc),d0       ; b = 0..2
        move.w  rt_spr_ytop(pc),d6      ; raw y_top
        bpl.s   .hl_yok
        add.w   d6,d4
        ble.w   .hl_done
        moveq   #0,d6
.hl_yok:
        cmpi.w  #152,d6
        bhs.w   .hl_done
        add.w   d6,d4                   ; y_bot = y_top + vis_h
        cmpi.w  #152,d4
        bls.s   .hl_ybok
        move.w  #152,d4
.hl_ybok:
        cmp.w   d6,d4
        ble.w   .hl_done
        lea     RT_BASE+(rt_tb_hor_ymin-rt_start),a4
        cmp.b   (a4,d0.w),d6
        bhs.s   .hl_hyok
        move.b  d6,(a4,d0.w)
.hl_hyok:
        moveq   #0,d7
        move.b  $0083d5.l,d7
        cmp.w   d7,d6
        bhs.s   .hl_nosky
        lea     RT_BASE+(rt_tb_sky_dirty-rt_start),a4
        move.b  #1,(a4,d0.w)
.hl_nosky:
        lea     RT_BASE+(rt_tb_rect_cnt-rt_start),a4
        moveq   #0,d7
        move.b  (a4,d0.w),d7
        cmpi.w  #DIRTY_MAX_RECTS,d7
        blo.s   .hl_add
        lea     RT_BASE+(rt_tb_full_dirty-rt_start),a4
        move.b  #1,(a4,d0.w)
        bra.s   .hl_done
.hl_add:
        addq.b  #1,(a4,d0.w)
        lsl.w   #7,d0                   ; b * 128
        lsl.w   #2,d7                   ; cnt * 4
        add.w   d7,d0
        lea     DIRTY_BUF_BASE,a4
        adda.w  d0,a4
        add.w   d1,d2
        subq.w  #1,d2
        lsr.w   #1,d1                   ; first_w (0..19)
        lsr.w   #1,d2                   ; last_w (first_w..19)
        sub.w   d1,d2
        addq.w  #1,d2                   ; w_words (1..20)
        tst.w   RT_BASE+(rt_spr_skew-rt_start)
        beq.s   .hl_nskw
        moveq   #20,d7
        sub.w   d1,d7                   ; max words from first_w to right edge
        cmp.w   d7,d2
        bhs.s   .hl_nskw
        addq.w  #1,d2                   ; +1 spillover word for HW barrel shift!
.hl_nskw:
        lsl.w   #3,d1                   ; x_byte_off (0,8,...,152)
        move.b  d6,(a4)+                ; y_top
        move.b  d4,(a4)+                ; y_bot
        move.b  d1,(a4)+                ; x_byte_off
        move.b  d2,(a4)                 ; w_words
.hl_done:
        movem.l (sp)+,d1-d2/d4/a4
.hc_nolog:
        ; a1 += (x_col >> 1) * 8 + (x_col & 1)
        moveq   #0,d0
        lsr.w   #1,d1
        roxl.w  #1,d0
        lsl.w   #3,d1
        add.w   d0,d1
        adda.w  d1,a1

        movea.l a0,a4                   ; a4 = sprite data start (preserved)
        movea.l a1,a5                   ; a5 = current screen column ptr
        move.w  d4,d7                   ; d7 = vis_h (1..160)
        move.w  a3,d6                   ; d6 = orig_h
        move.w  #160,d3

        tst.w   RT_BASE+(rt_spr_fmt-rt_start)
        bne.w   .hb_start

; === Branch A: Untagged 5-byte column-major sprite ===
        move.w  d6,d0
        mulu.w  #5,d0                   ; orig_h * 5
        move.w  d5,d1
        mulu.w  d0,d1                   ; skip_left * orig_h * 5
        move.w  rt_spr_clip_start(pc),d0
        mulu.w  #5,d0
        add.w   d0,d1
        lea     (a4,d1.w),a0            ; src start
        move.w  rt_spr_clip_skip(pc),d0
        mulu.w  #5,d0
        movea.w d0,a2                   ; col_skip = clip_skip * 5
        subq.w  #1,d2                   ; dbra rem_cols - 1
.b5_col_lp:
        movea.l a5,a1
        move.w  d7,d4
        subq.w  #1,d4
        bsr.w   rt_blit_col5
        adda.w  a2,a0
        move.l  a5,d0
        btst    #0,d0
        beq.s   .b5_ev
        addq.l  #7,a5
        dbra    d2,.b5_col_lp
        bra.w   .hc_done
.b5_ev:
        addq.l  #1,a5
        dbra    d2,.b5_col_lp
        bra.w   .hc_done

; === Branch B: Bit-15 hybrid word-pair + trailing-byte sprite ===
.hb_start:
        ; d5 = col_idx (starts at skip_left), d2 = rem_cols (>=1)
        ; orig_pairs = orig_w >> 1; pair_col_bytes = orig_pairs * 2
        move.w  rt_spr_orig_w(pc),d0
        lsr.w   #1,d0
        add.w   d0,d0                   ; d0 = orig_pair_cols (even)
        move.w  d0,-(sp)                ; (sp) = orig_pair_cols
        move.w  d5,d0
        or.w    rt_spr_clip_start(pc),d0
        or.w    rt_spr_clip_skip(pc),d0
        bne.s   .hb_clipped
        ; Unclipped fast-enter (>90% of sprites): skip mulu #10, clip checks, B1!
        clr.w   -(sp)                   ; (sp) = clip10 = 0, 2(sp) = orig_pair_cols
        suba.l  a2,a2                   ; a2 = clip_skip*10 = 0
        movea.l a4,a0                   ; a0 = sprite data start
        bra.s   .hb_pi_ok
.hb_clipped:
        move.w  d6,d0
        add.w   d0,d0                   ; orig_h * 2
        move.w  d0,d1
        lsl.w   #2,d0                   ; orig_h * 8
        add.w   d1,d0                   ; orig_h * 10 (16 cyc vs 44 cyc mulu!)
        movea.w d0,a3                   ; a3 = orig_h * 10 (bytes per pair)
        move.w  rt_spr_clip_start(pc),d0
        beq.s   .hb_cs_zero
        mulu.w  #10,d0
.hb_cs_zero:
        move.w  d0,-(sp)                ; (sp) = clip_start * 10, 2(sp) = orig_pair_cols
        move.w  rt_spr_clip_skip(pc),d0
        beq.s   .hb_sk_zero
        mulu.w  #10,d0
.hb_sk_zero:
        movea.w d0,a2                   ; a2 = clip_skip * 10

        ; Subcase B1: skip_left odd AND skip_left < orig_pair_cols -> draw RIGHT byte of pair
        btst    #0,d5
        beq.s   .hb_pairs_init
        cmp.w   2(sp),d5
        bhs.w   .hb_tail_check
        move.w  d5,d0
        lsr.w   #1,d0
        move.w  a3,d1
        mulu.w  d1,d0
        add.w   (sp),d0                 ; + clip_start * 10
        lea     (a4,d0.w),a0
        movea.l a5,a1
        move.w  d7,d4
        subq.w  #1,d4
        bsr.w   rt_blit_pair_right
        ; Advance screen col by 1 (left-clipped starts at col 0 even -> now col 1 odd)
        move.l  a5,d0
        btst    #0,d0
        beq.s   .hb_b1_ev
        addq.l  #7,a5
        bra.s   .hb_b1_n
.hb_b1_ev:
        addq.l  #1,a5
.hb_b1_n:
        addq.w  #1,d5
        subq.w  #1,d2
        beq.w   .hb_end

.hb_pairs_init:
        ; Point a0 at pair (col_idx >> 1) + clip_start*10
        cmp.w   2(sp),d5
        bhs.w   .hb_tail_check
        move.w  d5,d0
        beq.s   .hb_pi_zero
        lsr.w   #1,d0
        move.w  a3,d1
        mulu.w  d1,d0
        add.w   (sp),d0
        lea     (a4,d0.w),a0
        bra.s   .hb_pi_ok
.hb_pi_zero:
        movea.l a4,a0
        adda.w  (sp),a0
.hb_pi_ok:

        ; Subcase B2: full 16-px pairs while rem >= 2 AND col_idx < orig_pair_cols
        ; Save d6 (orig_h) because even word-pair fastpath uses d6 = 156!
        move.w  d6,-(sp)                ; (sp)=orig_h, 2(sp)=clip10, 4(sp)=orig_pair_cols
        move.w  d7,-(sp)                ; (sp)=vis_h, 2(sp)=orig_h, 4(sp)=clip10, 6(sp)=orig_pair_cols
        ; Phase 2E: Plain 8 MHz STE Blitter sprite acceleration (never Mega STE!)
        tst.w   RT_BASE+(rt_ste_blt-rt_start)
        beq.s   .hb_cpu_disp
        cmpi.w  #2,d2
        blo.w   .hb_pop_tail
        cmp.w   6(sp),d5
        bhs.w   .hb_pop_tail
        move.w  6(sp),RT_BASE+(rt_spr_pcols-rt_start)
        move.w  d7,d0
        add.w   d0,d0
        move.w  d0,d1
        lsl.w   #2,d0
        add.w   d1,d0                   ; vis_h * 10
        move.w  d0,RT_BASE+(rt_spr_vis10-rt_start)
        move.w  d7,d6                   ; d6 = vis_h
        move.w  rt_spr_skew(pc),d0
        bne.w   .hb_blt_skew
        move.l  a5,d0
        btst    #0,d0
        bne.s   .hb_blt_chk_odd
        cmpi.w  #10,d7
        bhs.w   .hb_blt_ev
        bra.s   .hb_cpu_disp
.hb_blt_chk_odd:
        cmpi.w  #8,d7
        blo.s   .hb_cpu_disp
        moveq   #8,d0
        bra.w   .hb_blt_skew
.hb_cpu_disp:
        move.w  #156,d6
        move.l  a5,d0
        btst    #0,d0
        bne.s   .hb_odd_lp

        ; --- Even 16-px word-aligned fastpath (branchless 32-bit .l, 2x unrolled!) ---
.hb_ev_lp:
        cmpi.w  #2,d2
        blo.w   .hb_pop_tail
        cmp.w   6(sp),d5
        bhs.w   .hb_pop_tail
        movea.l a5,a1
        move.w  (sp),d4                 ; vis_h (>= 1)
        lsr.w   #1,d4                   ; pairs = vis_h >> 1, C = vis_h & 1
        bcc.s   .wp_even
        move.w  (a0)+,d0
        move.w  d0,d1
        swap    d0
        move.w  d1,d0
        move.l  (a1),d1
        and.l   d0,d1
        or.l    (a0)+,d1
        move.l  d1,(a1)+
        move.l  (a1),d1
        and.l   d0,d1
        or.l    (a0)+,d1
        move.l  d1,(a1)
        adda.w  d6,a1
.wp_even:
        subq.w  #1,d4
        bmi.s   .hb_ev_next
.wp_row:
        move.w  (a0)+,d0
        move.w  d0,d1
        swap    d0
        move.w  d1,d0
        move.l  (a1),d1
        and.l   d0,d1
        or.l    (a0)+,d1
        move.l  d1,(a1)+
        move.l  (a1),d1
        and.l   d0,d1
        or.l    (a0)+,d1
        move.l  d1,(a1)
        adda.w  d6,a1
        move.w  (a0)+,d0
        move.w  d0,d1
        swap    d0
        move.w  d1,d0
        move.l  (a1),d1
        and.l   d0,d1
        or.l    (a0)+,d1
        move.l  d1,(a1)+
        move.l  (a1),d1
        and.l   d0,d1
        or.l    (a0)+,d1
        move.l  d1,(a1)
        adda.w  d6,a1
        dbra    d4,.wp_row
.hb_ev_next:
        adda.w  a2,a0                   ; pair_skip = clip_skip * 10
        addq.l  #8,a5
        addq.w  #2,d5
        subq.w  #2,d2
        bra.s   .hb_ev_lp

        ; --- Odd 8-px split-byte pair loop (movep.l + M4_LUT_BASE mask LUT) ---
.hb_odd_lp:
        lea     M4_LUT_BASE.l,a6
.hb_odd_col:
        cmpi.w  #2,d2
        blo.w   .hb_pop_tail
        cmp.w   6(sp),d5
        bhs.w   .hb_pop_tail
        move.w  d5,-(sp)                ; spill col_idx during column
        moveq   #-1,d5                  ; d5.b = $ff (4-cyc cmp.b vs 8-cyc cmpi.b!)
        movea.l a5,a1
        move.w  2(sp),d4                ; vis_h (+2 offset for spilled d5!)
        subq.w  #1,d4
.op_row:
        moveq   #0,d7
        move.b  (a0)+,d7                ; m0; free Z=1 iff $00! a0 = base+1
        beq.s   .op_m0_opq
        cmp.b   d5,d7
        beq.s   .op_m1
        add.w   d7,d7
        add.w   d7,d7
        movep.l 0(a1),d1
        and.l   (a6,d7.w),d1
        movep.l 1(a0),d6                ; p0h..p3h at base+2,4,6,8
        or.l    d6,d1
        movep.l d1,0(a1)
.op_m1:
        moveq   #0,d0
        move.b  (a0)+,d0                ; m1; free Z=1 iff $00! a0 = base+2
        beq.s   .op_m1_opq
        cmp.b   d5,d0
        beq.s   .op_next
        add.w   d0,d0
        add.w   d0,d0
        movep.l 7(a1),d1
        and.l   (a6,d0.w),d1
        movep.l 1(a0),d6                ; p0l..p3l at base+3,5,7,9
        or.l    d6,d1
        movep.l d1,7(a1)
.op_next:
        addq.w  #8,a0
        adda.w  d3,a1
        dbra    d4,.op_row
        bra.s   .hb_odd_next
.op_m0_opq:
        movep.l 1(a0),d1
        movep.l d1,0(a1)
        bra.s   .op_m1
.op_m1_opq:
        movep.l 1(a0),d1
        movep.l d1,7(a1)
        addq.w  #8,a0
        adda.w  d3,a1
        dbra    d4,.op_row
.hb_odd_next:
        move.w  (sp)+,d5                ; restore col_idx
        adda.w  a2,a0
        addq.l  #8,a5
        addq.w  #2,d5
        subq.w  #2,d2
        bra.w   .hb_odd_col

; ---------------------------------------------------------------------------
; Phase 2E: Plain 8 MHz STE Blitter Hybrid Pair Loops (rt_ste_blt == 1 only!)
; Every HOG pass <= 0.40 ms (even: <=1920 cyc = 0.24 ms, odd: <=3200 cyc = 0.40 ms).
; NEVER touch USP-relative (sp)/6(sp) between trap #0 and move.w #$0300,sr!
; ---------------------------------------------------------------------------
.hb_blt_ev:
        trap    #0
        clr.w   BLT_SRC_XINC.w
        move.w  #10,BLT_SRC_YINC.w
        move.l  #$ffffffff,BLT_ENDMASK1.w
        move.w  #$ffff,BLT_ENDMASK3.w
        clr.w   BLT_DST_XINC.w
        move.w  #160,BLT_DST_YINC.w
        move.w  #1,BLT_X_COUNT.w
        move.b  #2,BLT_HOP.w
        clr.b   BLT_SKEW.w
.be_col:
        cmpi.w  #2,d2
        blo.w   .be_exit
        cmp.w   rt_spr_pcols(pc),d5
        bhs.w   .be_exit
        movea.l a0,a6
        adda.w  rt_spr_vis10(pc),a6     ; a6 = col end ptr
        lea     (a6,a2.w),a1
        move.l  a1,d7                   ; d7 = next_a0
        movea.l a5,a1                   ; a1 = even screen dst
        move.w  d6,d4                   ; d4 = vis_h
.be_tl:
        cmpi.w  #$ffff,(a0)
        bne.s   .be_tb
        lea     10(a0),a0
        adda.w  d3,a1
        subq.w  #1,d4
        bne.s   .be_tl
        bra.s   .be_next
.be_tb:
        cmpi.w  #$ffff,-10(a6)
        bne.s   .be_chk_h
        lea     -10(a6),a6
        subq.w  #1,d4
        bra.s   .be_tb
.be_chk_h:
        tst.b   $fffffa1b.w
        bne.s   .be_cpu                 ; Timer B armed -> pure CPU (0 bus lock, 2.5x faster!)
        cmpi.w  #10,d4
        bhs.s   .be_hog
.be_cpu:
        ; Short / Timer-B-active even column CPU path (no extra regs/stack)
        subq.w  #1,d4
.be_sr:
        move.w  (a0)+,d0
        beq.s   .be_so
        cmpi.w  #$ffff,d0
        beq.s   .be_st
        move.w  d0,d1
        swap    d0
        move.w  d1,d0
        move.l  (a1),d1
        and.l   d0,d1
        or.l    (a0)+,d1
        move.l  d1,(a1)+
        move.l  (a1),d1
        and.l   d0,d1
        or.l    (a0)+,d1
        move.l  d1,(a1)
        lea     156(a1),a1
        dbra    d4,.be_sr
        bra.s   .be_next
.be_so:
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)
        lea     156(a1),a1
        dbra    d4,.be_sr
        bra.s   .be_next
.be_st:
        addq.w  #8,a0
        adda.w  d3,a1
        dbra    d4,.be_sr
        bra.s   .be_next
.be_hog:
        bsr.w   rt_blit_8pass_hog
.be_next:
        movea.l d7,a0
        addq.l  #8,a5
        addq.w  #2,d5
        subq.w  #2,d2
        bra.w   .be_col
.be_exit:
        move.w  #$0300,sr
        bra.w   .hb_pop_tail

.hb_blt_skew:
        move.w  #$ffff,d1
        lsr.w   d0,d1                   ; em1 = $ffff >> s (s=8 -> $00ff)
        ori.b   #$40,d0                 ; NFSR=1 | skew (s=8 -> $48)
        trap    #0
        clr.w   BLT_SRC_XINC.w          ; forward shift (>= 0)
        move.w  #10,BLT_SRC_YINC.w      ; X_COUNT=2 NFSR=1 skips SRC_XINC -> +10/row
        move.w  d1,BLT_ENDMASK1.w
        move.w  #$ffff,BLT_ENDMASK2.w
        not.w   d1
        move.w  d1,BLT_ENDMASK3.w
        move.w  #8,BLT_DST_XINC.w       ; word 0 -> word 1
        move.w  #152,BLT_DST_YINC.w     ; word 1 -> next row word 0 (+8+152 = +160)
        move.w  #2,BLT_X_COUNT.w
        move.b  #2,BLT_HOP.w
        move.b  d0,BLT_SKEW.w
.bo_col:
        cmpi.w  #2,d2
        blo.w   .be_exit
        cmp.w   rt_spr_pcols(pc),d5
        bhs.w   .be_exit
        movea.l a0,a6
        adda.w  rt_spr_vis10(pc),a6     ; a6 = col end ptr
        lea     (a6,a2.w),a1
        move.l  a1,d7                   ; d7 = next_a0
        movea.l a5,a1
        tst.w   RT_BASE+(rt_spr_skew-rt_start)
        bne.s   .bo_al
        subq.l  #1,a1                   ; odd s=8 path aligns to word 0 plane 0
.bo_al:
        move.w  d6,d4                   ; d4 = vis_h
.bo_tl:
        cmpi.w  #$ffff,(a0)
        bne.s   .bo_tb
        lea     10(a0),a0
        adda.w  d3,a1
        subq.w  #1,d4
        bne.s   .bo_tl
        bra.w   .bo_next
.bo_tb:
        cmpi.w  #$ffff,-10(a6)
        bne.s   .bo_chk_h
        lea     -10(a6),a6
        subq.w  #1,d4
        bra.s   .bo_tb
.bo_chk_h:
        tst.w   RT_BASE+(rt_spr_skew-rt_start)
        bne.w   .bo_blit                ; skewed rival ALWAYS uses Blitter (never s=8 CPU fallback!)
        tst.b   $fffffa1b.w
        bne.s   .bo_cpu                 ; Timer B armed -> pure CPU (0 bus lock, 2.3x faster!)
        cmpi.w  #8,d4
        bhs.w   .bo_hog
.bo_cpu:
        ; Short / Timer-B-active odd column CPU path (spills d6-d7 cleanly on SSP)
        movem.l d6-d7,-(sp)
        addq.l  #1,a1                   ; restore odd dst byte ptr
        lea     M4_LUT_BASE.l,a6
        subq.w  #1,d4
.bo_sr:
        move.w  (a0),d0
        beq.s   .bo_so
        cmpi.w  #$ffff,d0
        beq.w   .bo_st
        moveq   #0,d7
        move.b  (a0)+,d7
        moveq   #0,d0
        move.b  (a0)+,d0
        cmpi.b  #$ff,d7
        beq.s   .bo_m1
        tst.b   d7
        bne.s   .bo_m0r
        movep.l 0(a0),d1
        movep.l d1,0(a1)
        bra.s   .bo_m1
.bo_m0r:
        add.w   d7,d7
        add.w   d7,d7
        movep.l 0(a1),d1
        and.l   (a6,d7.w),d1
        movep.l 0(a0),d6
        or.l    d6,d1
        movep.l d1,0(a1)
.bo_m1:
        cmpi.b  #$ff,d0
        beq.s   .bo_sn
        tst.b   d0
        bne.s   .bo_m1r
        movep.l 1(a0),d1
        movep.l d1,7(a1)
        bra.s   .bo_sn
.bo_m1r:
        add.w   d0,d0
        add.w   d0,d0
        movep.l 7(a1),d1
        and.l   (a6,d0.w),d1
        movep.l 1(a0),d6
        or.l    d6,d1
        movep.l d1,7(a1)
.bo_sn:
        addq.w  #8,a0
        adda.w  d3,a1
        dbra    d4,.bo_sr
        bra.s   .bo_sd
.bo_so:
        movep.l 2(a0),d1
        movep.l d1,0(a1)
        movep.l 3(a0),d1
        movep.l d1,7(a1)
        lea     10(a0),a0
        adda.w  d3,a1
        dbra    d4,.bo_sr
        bra.s   .bo_sd
.bo_st:
        lea     10(a0),a0
        adda.w  d3,a1
        dbra    d4,.bo_sr
.bo_sd:
        movem.l (sp)+,d6-d7
        bra.s   .bo_next
.bo_blit:
        tst.b   $fffffa1b.w
        beq.s   .bo_hog
        cmpi.w  #3,d4
        bls.s   .bo_hog
        bsr.w   rt_blit_8pass_nh
        bra.s   .bo_next
.bo_hog:
        bsr.w   rt_blit_8pass_hog
.bo_next:
        movea.l d7,a0
        addq.l  #8,a5
        addq.w  #2,d5
        subq.w  #2,d2
        bra.w   .bo_col

.hb_pop_tail:
        move.w  (sp)+,d7                ; vis_h
        move.w  (sp)+,d6                ; orig_h

        ; Subcase B3: 1 remaining column (either left half of a pair, or trailing 5-byte col!)
.hb_tail_check:
        tst.w   d2
        beq.s   .hb_end
        cmp.w   2(sp),d5
        bhs.s   .hb_trailing_5b
        ; Right-clipped mid-pair: draw ONLY left byte of pair (a0 already points there!)
        movea.l a5,a1
        move.w  d7,d4
        subq.w  #1,d4
        bsr.w   rt_blit_pair_left
        bra.s   .hb_end

.hb_trailing_5b:
        ; Odd trailing 5-byte column! Compute from d6 (= orig_h on ALL paths!)
        move.w  d6,d1
        add.w   d1,d1
        move.w  d1,d0
        lsl.w   #2,d1
        add.w   d0,d1                   ; d1 = orig_h * 10
        move.w  2(sp),d0                ; orig_pair_cols (= 2 * orig_pairs)
        lsr.w   #1,d0
        mulu.w  d1,d0
        move.w  rt_spr_clip_start(pc),d1
        beq.s   .hb_tr_ncs
        mulu.w  #5,d1
        add.w   d1,d0
.hb_tr_ncs:
        lea     (a4,d0.w),a0
        movea.l a5,a1
        move.w  d7,d4
        subq.w  #1,d4
        bsr.w   rt_blit_col5

.hb_end:
        addq.l  #4,sp                   ; pop clip10 + orig_pair_cols
.hc_done:
        clr.w   RT_BASE+(rt_spr_skew-rt_start)
        movem.l (sp)+,d5-d7/a4-a6
        rts

; 4x mask-AND (OP=1) + 4x plane-OR reverse (OP=7) via BLT_SRC_ADDR.w (a6)
; Entry: a0 = first trimmed row [mask,p0,p1,p2,p3], a1 = even_dst pl0, d4.w = span_h
; Clobbers: d0, a0, a1, a6
; rt_blit_8pass_hog: fast 0-wait HOG ($c0) — safe when Timer B off or <= 240 cyc!
; rt_blit_8pass_nh:  non-HOG restart ($80 + bset #7) — max 256 cyc bus hold.
rt_blit_8pass_hog:
        lea     BLT_SRC_ADDR.w,a6
        moveq   #-64,d0                 ; HOG start (byte = $c0)
        move.b  #1,23(a6)               ; OP = AND (mask)
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
        addq.l  #2,a1
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
        addq.l  #2,a1
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
        addq.l  #2,a1
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
        move.b  #7,23(a6)               ; OP = OR (planes 3 -> 0)
        addq.l  #8,a0
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
        subq.l  #2,a0
        subq.l  #2,a1
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
        subq.l  #2,a0
        subq.l  #2,a1
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
        subq.l  #2,a0
        subq.l  #2,a1
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
        rts

rt_blit_8pass_nh:
        movem.l d1-d3,-(sp)
        lea     BLT_SRC_ADDR.w,a6
        moveq   #-64,d0                 ; HOG start ($c0)
        moveq   #3,d1                   ; 3 rows/chunk <= 36 cyc (even) / 60 cyc (odd)!
        move.b  #1,23(a6)               ; OP = AND (mask)
        bsr.s   .b8_p
        addq.l  #2,a1
        bsr.s   .b8_p
        addq.l  #2,a1
        bsr.s   .b8_p
        addq.l  #2,a1
        bsr.s   .b8_p
        move.b  #7,23(a6)               ; OP = OR (planes 3 -> 0)
        addq.l  #8,a0
        bsr.s   .b8_p
        subq.l  #2,a0
        subq.l  #2,a1
        bsr.s   .b8_p
        subq.l  #2,a0
        subq.l  #2,a1
        bsr.s   .b8_p
        subq.l  #2,a0
        subq.l  #2,a1
        bsr.s   .b8_p
        movem.l (sp)+,d1-d3
        rts
.b8_p:  move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,d2
.b8_pl: move.w  d1,d3
        cmp.w   d3,d2
        bhs.s   .b8_pg
        move.w  d2,d3
.b8_pg: move.w  d3,20(a6)               ; Y_COUNT (1..3)
        move.b  d0,24(a6)               ; HOG start
        sub.w   d3,d2
        bhi.s   .b8_pl
        rts

; ---------------------------------------------------------------------------
; Single-column blitter helpers (a0=src, a1=dst, d4=rows-1, d3=160)
; ---------------------------------------------------------------------------
rt_blit_col5:
.c5_lp:
        move.b  (a0)+,d0
        beq.s   .c5_opq
        cmpi.b  #$ff,d0
        beq.s   .c5_trn
        move.b  (a1),d1
        and.b   d0,d1
        or.b    (a0)+,d1
        move.b  d1,(a1)
        addq.w  #2,a1
        move.b  (a1),d1
        and.b   d0,d1
        or.b    (a0)+,d1
        move.b  d1,(a1)
        addq.w  #2,a1
        move.b  (a1),d1
        and.b   d0,d1
        or.b    (a0)+,d1
        move.b  d1,(a1)
        addq.w  #2,a1
        move.b  (a1),d1
        and.b   d0,d1
        or.b    (a0)+,d1
        move.b  d1,(a1)
        lea     154(a1),a1
        dbra    d4,.c5_lp
        rts
.c5_opq:
        move.b  (a0)+,0(a1)
        move.b  (a0)+,2(a1)
        move.b  (a0)+,4(a1)
        move.b  (a0)+,6(a1)
        adda.w  d3,a1
        dbra    d4,.c5_lp
        rts
.c5_trn:
        addq.w  #4,a0
        adda.w  d3,a1
        dbra    d4,.c5_lp
        rts

rt_blit_pair_left:
        movem.l d6/a6,-(sp)
        lea     M4_LUT_BASE.l,a6
        moveq   #0,d0
.pl_lp:
        move.b  0(a0),d0
        beq.s   .pl_opq
        cmpi.b  #$ff,d0
        beq.s   .pl_trn
        lsl.w   #2,d0
        movep.l 0(a1),d1
        and.l   (a6,d0.w),d1
        movep.l 2(a0),d6
        or.l    d6,d1
        movep.l d1,0(a1)
        lea     10(a0),a0
        adda.w  d3,a1
        moveq   #0,d0
        dbra    d4,.pl_lp
        movem.l (sp)+,d6/a6
        rts
.pl_opq:
        movep.l 2(a0),d1
        movep.l d1,0(a1)
        lea     10(a0),a0
        adda.w  d3,a1
        dbra    d4,.pl_lp
        movem.l (sp)+,d6/a6
        rts
.pl_trn:
        lea     10(a0),a0
        adda.w  d3,a1
        dbra    d4,.pl_lp
        movem.l (sp)+,d6/a6
        rts

rt_blit_pair_right:
        movem.l d6/a6,-(sp)
        lea     M4_LUT_BASE.l,a6
        moveq   #0,d0
.pr_lp:
        move.b  1(a0),d0
        beq.s   .pr_opq
        cmpi.b  #$ff,d0
        beq.s   .pr_trn
        lsl.w   #2,d0
        movep.l 0(a1),d1
        and.l   (a6,d0.w),d1
        movep.l 3(a0),d6
        or.l    d6,d1
        movep.l d1,0(a1)
        lea     10(a0),a0
        adda.w  d3,a1
        moveq   #0,d0
        dbra    d4,.pr_lp
        movem.l (sp)+,d6/a6
        rts
.pr_opq:
        movep.l 3(a0),d1
        movep.l d1,0(a1)
        lea     10(a0),a0
        adda.w  d3,a1
        dbra    d4,.pr_lp
        movem.l (sp)+,d6/a6
        rts
.pr_trn:
        lea     10(a0),a0
        adda.w  d3,a1
        dbra    d4,.pr_lp
        movem.l (sp)+,d6/a6
        rts

; ---------------------------------------------------------------------------
; Phase 2B: Fast 2-Pass 12-Reg movem.l Playfield Clear ($5df2)
; Upper sky dither ($83d5 rows from $764c+$1e00): row 0=$aaaaffff/0, row 1=$5555ffff/0
; Lower grass solid ($83d6 rows from $83d8): $0000ffff/0
; 3x movem.l d0-d6/a1-a5,-(a0) (48 B) + movem.l d0-d3,-(a0) (16 B) = 160 B/row.
; Register order ascending in RAM: d0=pat,d1=0,d2=pat,d3=0,d4=pat,d5=0,d6=pat,
;   a1=0,a2=pat,a3=0,a4=pat,a5=0 -> [pat,0]*6!
; ---------------------------------------------------------------------------
; ---------------------------------------------------------------------------
; Phase 2F: Per-Buffer Dirty-Plane Playfield Clear ($5df2)
; Plain 8 MHz STE: skips static upper sky + clears grass P0/P1 full,
;   grass P2/P3 ONLY on horizon-up delta + logged sprite bounding rects.
; STfm / Mega STE / TT030 / Falcon 030: skips static upper sky + clears
;   sky delta rows only when horizon drops; full 12-reg movem.l grass clear.
; ---------------------------------------------------------------------------
rt_clear_playfield:
        movem.l d0-d7/a0-a5,-(sp)
        tst.w   RT_BASE+(rt_ste_blt-rt_start)
        beq.w   .cp_cpu

        ; Plain 8 MHz STE Blitter clear (bracket HW access with trap #0 / SR=$0300)
        trap    #0
        move.l  #$ffffffff,BLT_ENDMASK1.w
        move.w  #$ffff,BLT_ENDMASK3.w
        move.w  #8,BLT_DST_XINC.w
        move.w  #8,BLT_DST_YINC.w
        move.b  #1,BLT_HOP.w            ; halftone only
        clr.b   BLT_SKEW.w

        moveq   #0,d6
        move.b  rt_tb_draw(pc),d6       ; b = 0..2
        movea.l $00764c.w,a5
        lea     $1e00(a5),a5            ; a5 = playfield top (row 0)

        ; --- Upper sky ($83d5 rows from a5) ---
        moveq   #0,d4
        move.b  $0083d5.l,d4            ; cur_sky
        moveq   #0,d7                   ; halftone start line = 0
        movea.l a5,a1                   ; sky clear dst = playfield top
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        beq.s   .cb_sky_go
        lea     RT_BASE+(rt_tb_full_dirty-rt_start),a0
        tst.b   (a0,d6.w)
        bne.s   .cb_sky_full
        lea     RT_BASE+(rt_tb_sky_dirty-rt_start),a0
        tst.b   (a0,d6.w)
        bne.s   .cb_sky_full
        ; Delta sky check: skip completely if cur_sky <= prev_sky!
        lea     RT_BASE+(rt_tb_prev_sky-rt_start),a0
        moveq   #0,d0
        move.b  (a0,d6.w),d0            ; prev_sky
        move.b  d4,(a0,d6.w)            ; save cur_sky
        sub.w   d0,d4                   ; delta = cur_sky - prev_sky
        ble.w   .cb_grass
        move.w  d0,d7
        andi.w  #1,d7                   ; halftone line = prev_sky & 1
        mulu.w  #160,d0
        adda.w  d0,a1                   ; dst = playfield top + prev_sky * 160
        bra.s   .cb_sky_go
.cb_sky_full:
        lea     RT_BASE+(rt_tb_sky_dirty-rt_start),a0
        clr.b   (a0,d6.w)
        lea     RT_BASE+(rt_tb_prev_sky-rt_start),a0
        move.b  d4,(a0,d6.w)
.cb_sky_go:
        tst.w   d4
        beq.w   .cb_grass
        lea     $ffff8a00.w,a2
        move.l  #$aaaa5555,d0
        move.l  d0,(a2)+
        move.l  d0,(a2)+
        move.l  d0,(a2)+
        move.l  d0,(a2)+
        move.l  d0,(a2)+
        move.l  d0,(a2)+
        move.l  d0,(a2)+
        move.l  d0,(a2)+
        lea     .cb_sky_tbl(pc),a3
        moveq   #3,d5                   ; 4 planes
.cb_sp_lp:
        moveq   #0,d0
        move.b  (a3)+,d0
        lea     (a1,d0.w),a2
        move.l  a2,BLT_DST_ADDR.w
        move.b  (a3)+,BLT_OP.w
        move.b  #$c0,d0
        or.b    d7,d0
        move.w  d4,d2
        tst.b   $fffffa1b.w
        bne.s   .cb_s10_enter
        move.w  #20,BLT_X_COUNT.w
.cb_sch:
        tst.b   $fffffa1b.w
        bne.s   .cb_s10_enter
        moveq   #20,d3                  ; bottom border: 20-row HOG <= 0.20 ms
        cmp.w   d3,d2
        bhs.s   .cb_sch_go
        move.w  d2,d3
.cb_sch_go:
        move.w  d3,BLT_Y_COUNT.w
        move.b  d0,BLT_LINE_NUM.w
        sub.w   d3,d2
        bhi.s   .cb_sch
        dbra    d5,.cb_sp_lp
        bra.s   .cb_grass
.cb_s10_enter:
        move.w  #10,BLT_X_COUNT.w       ; Timer B armed: 2x10 words/row (40 cyc max HOG!)
        lea     BLT_Y_COUNT.w,a2
        moveq   #1,d3
        subq.w  #1,d2
.cb_s10:
        move.w  d3,(a2)                 ; left 10 words = 40 cyc HOG
        move.b  d0,4(a2)                ; BLT_LINE_NUM = $c0 | parity
        move.w  d3,(a2)                 ; right 10 words = 40 cyc HOG (same parity!)
        move.b  d0,4(a2)
        eori.b  #1,d0                   ; flip halftone parity for next scanline
        dbra    d2,.cb_s10
        dbra    d5,.cb_sp_lp

        ; --- Lower grass ($83d6 rows from $83d8) ---
.cb_grass:
        moveq   #0,d4
        move.b  $0083d6.l,d4            ; grass_h
        move.w  #152,d7
        sub.w   d4,d7                   ; d7 = cur_grass_y (0..152)
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        beq.s   .cb_gr_full
        lea     RT_BASE+(rt_tb_full_dirty-rt_start),a0
        tst.b   (a0,d6.w)
        bne.s   .cb_gr_full_clr
        ; Fast path: clear ONLY Plane 0 (road) & Plane 1 (curbs/dashes)!
        tst.w   d4
        beq.s   .cb_gr_p23
        movea.l $0083d8.l,a1
        lea     .cb_gr_tbl(pc),a3
        moveq   #1,d5                   ; 2 planes (P0 & P1)
        bsr.w   .cb_gr_planes
        bra.s   .cb_gr_p23
.cb_gr_full_clr:
        clr.b   (a0,d6.w)
.cb_gr_full:
        tst.w   d4
        beq.s   .cb_gr_rst
        movea.l $0083d8.l,a1
        lea     .cb_gr_tbl(pc),a3
        moveq   #3,d5                   ; all 4 planes
        bsr.w   .cb_gr_planes
.cb_gr_rst:
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        beq.w   .cb_done
        lea     RT_BASE+(rt_tb_prev_grassy-rt_start),a0
        move.b  d7,(a0,d6.w)
        lea     RT_BASE+(rt_tb_rect_cnt-rt_start),a0
        clr.b   (a0,d6.w)
        bra.w   .cb_done

        ; Clear grass Planes 2 & 3 (OP=0) ONLY on horizon-up delta + logged sprite rects
.cb_gr_p23:
        clr.b   BLT_OP.w                ; OP = 0 (zero fill)
        lea     RT_BASE+(rt_tb_prev_grassy-rt_start),a0
        moveq   #0,d0
        move.b  (a0,d6.w),d0            ; prev_grass_y
        move.b  d7,(a0,d6.w)            ; save cur_grass_y
        sub.w   d7,d0                   ; delta = prev_grass_y - cur_grass_y
        ble.s   .cb_rects
        ; Horizon rose: clear full-width P2 & P3 across newly exposed band
        movea.l $0083d8.l,a1
        addq.l  #4,a1                   ; Plane 2
        move.w  #20,BLT_X_COUNT.w
        move.w  #8,BLT_DST_YINC.w
        move.w  d0,d1
        bsr.s   .cb_p23_blit
.cb_rects:
        lea     RT_BASE+(rt_tb_rect_cnt-rt_start),a0
        moveq   #0,d5
        move.b  (a0,d6.w),d5
        clr.b   (a0,d6.w)
        tst.w   d5
        beq.w   .cb_done
        move.w  d6,d0
        lsl.w   #7,d0
        lea     DIRTY_BUF_BASE,a4
        adda.w  d0,a4
        subq.w  #1,d5
.cb_r_lp:
        moveq   #0,d0
        move.b  (a4)+,d0                ; y_top
        moveq   #0,d1
        move.b  (a4)+,d1                ; y_bot
        moveq   #0,d2
        move.b  (a4)+,d2                ; x_byte_off
        moveq   #0,d3
        move.b  (a4)+,d3                ; w_words
        cmp.w   d7,d1                   ; y_bot <= cur_grass_y?
        ble.s   .cb_r_nx
        cmp.w   d7,d0                   ; y_top < cur_grass_y?
        bge.s   .cb_r_go
        move.w  d7,d0
.cb_r_go:
        sub.w   d0,d1                   ; d1 = h (>= 1)
        mulu.w  #160,d0
        add.w   d2,d0
        lea     4(a5,d0.w),a1           ; Plane 2 dst
        move.w  d3,BLT_X_COUNT.w
        lsl.w   #3,d3
        move.w  #168,d0
        sub.w   d3,d0
        move.w  d0,BLT_DST_YINC.w
        bsr.s   .cb_p23_blit
.cb_r_nx:
        dbra    d5,.cb_r_lp
        bra.w   .cb_done

; Clear Planes 2 (a1) and 3 (2(a1)), height d1.w, HBLANK-safe HOG
.cb_p23_blit:
        move.l  a1,BLT_DST_ADDR.w
        tst.b   $fffffa1b.w
        beq.s   .cb_p23_hog
        move.w  d1,d2
        subq.w  #1,d2
.cb_p23_r0:
        move.w  #1,BLT_Y_COUNT.w
        move.b  #$c0,BLT_LINE_NUM.w     ; 1-row HOG <= 80 cyc <= HBLANK
        dbra    d2,.cb_p23_r0
        addq.l  #2,a1
        move.l  a1,BLT_DST_ADDR.w
        move.w  d1,d2
        subq.w  #1,d2
.cb_p23_r1:
        move.w  #1,BLT_Y_COUNT.w
        move.b  #$c0,BLT_LINE_NUM.w
        dbra    d2,.cb_p23_r1
        rts
.cb_p23_hog:
        move.w  d1,BLT_Y_COUNT.w
        move.b  #$c0,BLT_LINE_NUM.w
        addq.l  #2,a1
        move.l  a1,BLT_DST_ADDR.w
        move.w  d1,BLT_Y_COUNT.w
        move.b  #$c0,BLT_LINE_NUM.w
        rts

.cb_gr_planes:
        moveq   #0,d0
        move.b  (a3)+,d0
        lea     (a1,d0.w),a2
        move.l  a2,BLT_DST_ADDR.w
        move.b  (a3)+,BLT_OP.w
        move.w  d4,d2
        tst.b   $fffffa1b.w
        bne.s   .cb_g10_enter
        move.w  #20,BLT_X_COUNT.w
.cb_gch:
        tst.b   $fffffa1b.w
        bne.s   .cb_g10_enter
        moveq   #20,d3                  ; bottom border: 20-row HOG <= 0.20 ms
        cmp.w   d3,d2
        bhs.s   .cb_gch_go
        move.w  d2,d3
.cb_gch_go:
        move.w  d3,BLT_Y_COUNT.w
        move.b  #$c0,BLT_LINE_NUM.w
        sub.w   d3,d2
        bhi.s   .cb_gch
        dbra    d5,.cb_gr_planes
        rts
.cb_g10_enter:
        move.w  #10,BLT_X_COUNT.w       ; Timer B armed: 2x10 words/row (40 cyc max HOG!)
        lea     BLT_Y_COUNT.w,a2
        moveq   #1,d3
        moveq   #-64,d0
        subq.w  #1,d2
.cb_g10:
        move.w  d3,(a2)                 ; left 10 words = 40 cyc HOG
        move.b  d0,4(a2)                ; BLT_LINE_NUM = $c0
        move.w  d3,(a2)                 ; right 10 words = 40 cyc HOG
        move.b  d0,4(a2)
        dbra    d2,.cb_g10
        dbra    d5,.cb_gr_planes
        rts

.cb_done:
        move.w  #$0300,sr
        movem.l (sp)+,d0-d7/a0-a5
        rts

.cb_sky_tbl:
        dc.b    0,3, 2,15, 4,0, 6,0
.cb_gr_tbl:
        dc.b    0,0, 2,15, 4,0, 6,0

        ; === CPU sky delta-skip + 2-pass 12-reg movem.l clear (STfm / Mega STE / TT / Falcon) ===
.cp_cpu:
        moveq   #0,d0
        move.b  $0083d5.l,d0            ; cur_sky
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        beq.w   .cp_sky_full
        moveq   #0,d6
        move.b  rt_tb_draw(pc),d6
        lea     RT_BASE+(rt_tb_rect_cnt-rt_start),a0
        clr.b   (a0,d6.w)
        lea     RT_BASE+(rt_tb_full_dirty-rt_start),a0
        tst.b   (a0,d6.w)
        bne.w   .cp_sky_full_clr
        lea     RT_BASE+(rt_tb_sky_dirty-rt_start),a0
        tst.b   (a0,d6.w)
        bne.w   .cp_sky_full_clr
        ; Check sky delta: skip completely if cur_sky <= prev_sky!
        lea     RT_BASE+(rt_tb_prev_sky-rt_start),a0
        moveq   #0,d7
        move.b  (a0,d6.w),d7            ; prev_sky
        move.b  d0,(a0,d6.w)            ; save cur_sky
        sub.w   d7,d0                   ; delta = cur_sky - prev_sky
        ble.w   .cp_lower
        ; Clear only rows prev_sky .. cur_sky-1
        movea.l $00764c.l,a0
        lea     $1e00(a0),a0
        move.w  d7,d1
        mulu.w  #160,d1
        adda.w  d1,a0
        move.w  d0,d6
        subq.w  #1,d6                   ; dbra count
        moveq   #0,d1
        moveq   #0,d3
        moveq   #0,d5
        movea.l d1,a2
        movea.l d1,a4
.cp_sd_lp:
        move.l  #$aaaaffff,d0
        btst    #0,d7
        beq.s   .cp_sd_go
        move.l  #$5555ffff,d0
.cp_sd_go:
        move.l  d0,d2
        move.l  d0,d4
        movea.l d0,a1
        movea.l d0,a3
        movem.l d0-d5/a1-a4,(a0)       ; 40 B = [pat,0]*5
        movem.l d0-d5/a1-a4,40(a0)     ; 80 B
        movem.l d0-d5/a1-a4,80(a0)     ; 120 B
        movem.l d0-d5/a1-a4,120(a0)    ; 160 B
        lea     160(a0),a0
        addq.w  #1,d7
        dbra    d6,.cp_sd_lp
        bra.w   .cp_lower

.cp_sky_full_clr:
        lea     RT_BASE+(rt_tb_full_dirty-rt_start),a0
        clr.b   (a0,d6.w)
        lea     RT_BASE+(rt_tb_sky_dirty-rt_start),a0
        clr.b   (a0,d6.w)
        lea     RT_BASE+(rt_tb_prev_sky-rt_start),a0
        move.b  d0,(a0,d6.w)
.cp_sky_full:
        tst.w   d0
        beq.w   .cp_lower

        ; Pass 1: even rows 0, 2, 4, ... (n_even = (rows + 1) >> 1)
        move.w  d0,d7
        addq.w  #1,d7
        lsr.w   #1,d7
        beq.s   .cp_u_odd
        subq.w  #1,d7
        movea.l $00764c.l,a0
        lea     $1e00(a0),a0
        move.w  d7,d0
        mulu.w  #320,d0
        addi.w  #160,d0
        adda.w  d0,a0                   ; end of last even row
        move.l  #$aaaaffff,d0
        moveq   #0,d1
        move.l  d0,d2
        moveq   #0,d3
        move.l  d0,d4
        moveq   #0,d5
        move.l  d0,d6
        movea.l d1,a1
        movea.l d0,a2
        movea.l d1,a3
        movea.l d0,a4
        movea.l d1,a5
.cp_ev_lp:
        movem.l d0-d6/a1-a5,-(a0)       ; 48 B
        movem.l d0-d6/a1-a5,-(a0)       ; 96 B
        movem.l d0-d6/a1-a5,-(a0)       ; 144 B
        movem.l d0-d3,-(a0)             ; 160 B
        lea     -160(a0),a0             ; skip odd row
        dbra    d7,.cp_ev_lp

.cp_u_odd:
        moveq   #0,d7
        move.b  $0083d5.l,d7
        lsr.w   #1,d7                   ; n_odd = rows >> 1
        beq.s   .cp_lower
        subq.w  #1,d7
        movea.l $00764c.l,a0
        lea     $1e00(a0),a0
        move.w  d7,d0
        mulu.w  #320,d0
        addi.w  #320,d0
        adda.w  d0,a0                   ; end of last odd row
        move.l  #$5555ffff,d0
        moveq   #0,d1
        move.l  d0,d2
        moveq   #0,d3
        move.l  d0,d4
        moveq   #0,d5
        move.l  d0,d6
        movea.l d1,a1
        movea.l d0,a2
        movea.l d1,a3
        movea.l d0,a4
        movea.l d1,a5
.cp_od_lp:
        movem.l d0-d6/a1-a5,-(a0)
        movem.l d0-d6/a1-a5,-(a0)
        movem.l d0-d6/a1-a5,-(a0)
        movem.l d0-d3,-(a0)
        lea     -160(a0),a0
        dbra    d7,.cp_od_lp

.cp_lower:
        moveq   #0,d7
        move.b  $0083d6.l,d7            ; lower grass row count (0..152)
        beq.s   .cp_ret
        movea.l $0083d8.l,a0
        move.w  d7,d0
        mulu.w  #160,d0
        adda.w  d0,a0                   ; end of lower clear region
        move.l  #$0000ffff,d0
        moveq   #0,d1
        move.l  d0,d2
        moveq   #0,d3
        move.l  d0,d4
        moveq   #0,d5
        move.l  d0,d6
        movea.l d1,a1
        movea.l d0,a2
        movea.l d1,a3
        movea.l d0,a4
        movea.l d1,a5
        subq.w  #3,d7
        bmi.s   .cp_lo_tail
.cp_lo_3:
        movem.l d0-d6/a1-a5,-(a0)       ;  48 B
        movem.l d0-d6/a1-a5,-(a0)       ;  96 B
        movem.l d0-d6/a1-a5,-(a0)       ; 144 B
        movem.l d0-d6/a1-a5,-(a0)       ; 192 B
        movem.l d0-d6/a1-a5,-(a0)       ; 240 B
        movem.l d0-d6/a1-a5,-(a0)       ; 288 B
        movem.l d0-d6/a1-a5,-(a0)       ; 336 B
        movem.l d0-d6/a1-a5,-(a0)       ; 384 B
        movem.l d0-d6/a1-a5,-(a0)       ; 432 B
        movem.l d0-d6/a1-a5,-(a0)       ; 480 B = 3 rows
        subq.w  #3,d7
        bpl.s   .cp_lo_3
.cp_lo_tail:
        addq.w  #2,d7                   ; rem-1: -1 (0 rows), 0 (1 row), 1 (2 rows)
        bmi.s   .cp_ret
.cp_lo_1:
        movem.l d0-d6/a1-a5,-(a0)
        movem.l d0-d6/a1-a5,-(a0)
        movem.l d0-d6/a1-a5,-(a0)
        movem.l d0-d3,-(a0)
        dbra    d7,.cp_lo_1

.cp_ret:
        movem.l (sp)+,d0-d7/a0-a5
        rts

; ---------------------------------------------------------------------------
; Phase 2B: Unrolled Road Segment Interpolation ($39e8..$3a84)
; Jumps back to $003a86 / $003ac6 for rare steep slopes (|dx| >= $20).
; ---------------------------------------------------------------------------
rt_road_interp:
        lea     $007b01.l,a4
        move.w  (a6)+,d3
        subq.w  #8,d3
        cmpi.w  #$0013,d7
        beq.w   .ri_cs_init
.ri_lp:
        moveq   #0,d0
        move.w  (a6)+,d1
        subq.w  #8,d1
        move.b  (a4)+,d0
        bmi.w   .ri_neg_h
        sub.w   d3,d1
        bmi.w   .ri_left
        cmpi.w  #$0020,d1
        bcc.w   .ri_steep_pos
        lsl.w   #5,d0
        add.w   d1,d0
        add.w   d0,d0
        add.w   d0,d0
        movea.l (a3,d0.w),a0
        add.w   d3,d3
        add.w   d3,d3
        tst.b   $1f(a4)
        beq.s   .ri_p_fill
        moveq   #0,d4
        move.b  $1f(a4),d4
        subq.w  #1,d4
.ri_p_sk:
        add.w   (a0)+,d3
        dbra    d4,.ri_p_sk
.ri_p_fill:
        moveq   #0,d4
        move.b  $3f(a4),d4
        beq.s   .ri_done_seg
        cmpi.w  #16,d4
        bhi.s   .ri_p_big
        add.w   d4,d4
        add.w   d4,d4
        neg.w   d4
        jmp     .ri_p_end(pc,d4.w)
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        move.w  d3,(a2)+
        add.w   (a0)+,d3
.ri_p_end:
        asr.w   #2,d3
        dbra    d7,.ri_lp
        rts
.ri_p_big:
        subq.w  #1,d4
.ri_p_blp:
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        dbra    d4,.ri_p_blp
.ri_done_seg:
        asr.w   #2,d3
        dbra    d7,.ri_lp
        rts

.ri_left:
        neg.w   d1
        cmpi.w  #$0020,d1
        bcc.w   .ri_steep_neg
        lsl.w   #5,d0
        add.w   d1,d0
        add.w   d0,d0
        add.w   d0,d0
        movea.l (a3,d0.w),a0
        add.w   d3,d3
        add.w   d3,d3
        tst.b   $1f(a4)
        beq.s   .ri_n_fill
        moveq   #0,d4
        move.b  $1f(a4),d4
        subq.w  #1,d4
.ri_n_sk:
        sub.w   (a0)+,d3
        dbra    d4,.ri_n_sk
.ri_n_fill:
        moveq   #0,d4
        move.b  $3f(a4),d4
        beq.s   .ri_done_seg
        cmpi.w  #16,d4
        bhi.s   .ri_n_big
        add.w   d4,d4
        add.w   d4,d4
        neg.w   d4
        jmp     .ri_n_end(pc,d4.w)
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
.ri_n_end:
        asr.w   #2,d3
        dbra    d7,.ri_lp
        rts
.ri_n_big:
        subq.w  #1,d4
.ri_n_blp:
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        dbra    d4,.ri_n_blp
        asr.w   #2,d3
        dbra    d7,.ri_lp
        rts

.ri_neg_h:
        move.w  d1,d3
        dbra    d7,.ri_lp
        rts

        ; --- Center-stripe blank-dash skip pass (ZERO stack pushes for steep fallback!) ---
.ri_cs_init:
        move.b  $007d62.w,d5
        andi.b  #$03,d5
        ror.b   #2,d5
.ri_cs_lp:
        moveq   #0,d0
        move.w  (a6)+,d1
        subq.w  #8,d1
        move.b  (a4)+,d0
        bmi.s   .rics_neg_h
        tst.b   d5
        beq.s   .rics_skip_all          ; d5 == $00: both s1 & s2 blank
        cmpi.b  #$40,d5
        bne.s   .rics_chk_c0
        tst.b   $7f(a4)
        beq.s   .rics_skip_all          ; d5 == $40 and s2 == 0: nothing drawn
        moveq   #0,d4
        move.b  $5f(a4),d4              ; advance a2 past blank s1
        add.w   d4,d4
        adda.w  d4,a2
        moveq   #0,d4
        move.b  $7f(a4),d4              ; fill count = s2
        move.w  d1,d2                   ; save next start X
        sub.w   d3,d1
        bmi.w   .rics_neg_go
        cmpi.w  #$0020,d1
        bcc.w   .rics_steep_pos_s2
        lsl.w   #5,d0
        add.w   d1,d0
        add.w   d0,d0
        add.w   d0,d0
        movea.l (a3,d0.w),a0
        add.w   d3,d3
        add.w   d3,d3
        move.w  d4,-(sp)                ; balanced push after steep check
        moveq   #0,d4
        move.b  $1f(a4),d4
        add.b   $5f(a4),d4              ; skip + s1
        beq.s   .rics_ps2_f
        subq.w  #1,d4
.rics_ps2_sk:
        add.w   (a0)+,d3
        dbra    d4,.rics_ps2_sk
.rics_ps2_f:
        move.w  (sp)+,d4
        bra.w   .rics_pos_fill_d2
.rics_skip_all:
        moveq   #0,d4
        move.b  $3f(a4),d4
        add.w   d4,d4
        adda.w  d4,a2
.rics_neg_h:
        move.w  d1,d3
.rics_next:
        addi.b  #$40,d5
        dbra    d7,.ri_cs_lp
        rts
.rics_chk_c0:
        cmpi.b  #$c0,d5
        bne.w   .rics_both              ; d5 == $80: both s1 & s2 drawn
        tst.b   $5f(a4)
        beq.s   .rics_skip_all          ; d5 == $c0 and s1 == 0: nothing drawn
        move.w  d1,d2                   ; save next start X
        sub.w   d3,d1
        bmi.s   .rics_neg_c0
        cmpi.w  #$0020,d1
        bcc.w   .rics_steep_pos_c0      ; a2/a4/a6/d0/d1/d3/d7 all exact!
        lsl.w   #5,d0
        add.w   d1,d0
        add.w   d0,d0
        add.w   d0,d0
        movea.l (a3,d0.w),a0
        add.w   d3,d3
        add.w   d3,d3
        tst.b   $1f(a4)
        beq.s   .rics_pc0_f
        moveq   #0,d4
        move.b  $1f(a4),d4
        subq.w  #1,d4
.rics_pc0_sk:
        add.w   (a0)+,d3
        dbra    d4,.rics_pc0_sk
.rics_pc0_f:
        moveq   #0,d4
        move.b  $5f(a4),d4              ; fill count = s1
        bsr.w   .rics_pos_slide
        moveq   #0,d4
        move.b  $7f(a4),d4              ; skip blank s2
        add.w   d4,d4
        adda.w  d4,a2
        move.w  d2,d3
        addi.b  #$40,d5
        dbra    d7,.ri_cs_lp
        rts
.rics_neg_c0:
        neg.w   d1
        cmpi.w  #$0020,d1
        bcc.w   .rics_steep_neg_c0
        lsl.w   #5,d0
        add.w   d1,d0
        add.w   d0,d0
        add.w   d0,d0
        movea.l (a3,d0.w),a0
        add.w   d3,d3
        add.w   d3,d3
        tst.b   $1f(a4)
        beq.s   .rics_nc0_f
        moveq   #0,d4
        move.b  $1f(a4),d4
        subq.w  #1,d4
.rics_nc0_sk:
        sub.w   (a0)+,d3
        dbra    d4,.rics_nc0_sk
.rics_nc0_f:
        moveq   #0,d4
        move.b  $5f(a4),d4
        bsr.w   .rics_neg_slide
        moveq   #0,d4
        move.b  $7f(a4),d4
        add.w   d4,d4
        adda.w  d4,a2
        move.w  d2,d3
        addi.b  #$40,d5
        dbra    d7,.ri_cs_lp
        rts
.rics_neg_go:
        neg.w   d1
        cmpi.w  #$0020,d1
        bcc.w   .rics_steep_neg_s2
        lsl.w   #5,d0
        add.w   d1,d0
        add.w   d0,d0
        add.w   d0,d0
        movea.l (a3,d0.w),a0
        add.w   d3,d3
        add.w   d3,d3
        move.w  d4,-(sp)
        moveq   #0,d4
        move.b  $1f(a4),d4
        add.b   $5f(a4),d4
        beq.s   .rics_ns2_f
        subq.w  #1,d4
.rics_ns2_sk:
        sub.w   (a0)+,d3
        dbra    d4,.rics_ns2_sk
.rics_ns2_f:
        move.w  (sp)+,d4
        bsr.w   .rics_neg_slide
        move.w  d2,d3
        addi.b  #$40,d5
        dbra    d7,.ri_cs_lp
        rts
.rics_pos_fill_d2:
        bsr.w   .rics_pos_slide
        move.w  d2,d3
        addi.b  #$40,d5
        dbra    d7,.ri_cs_lp
        rts
.rics_steep_pos_s2:
        moveq   #0,d6
        move.b  $1f(a4),d6
        add.b   $5f(a4),d6              ; skip + s1
        movea.w d6,a0
        bsr.w   rt_steep_pos_sub        ; d4 already = s2; returns exact d3 = final_x>>2
        addi.b  #$40,d5
        dbra    d7,.ri_cs_lp
        rts
.rics_steep_neg_s2:
        moveq   #0,d6
        move.b  $1f(a4),d6
        add.b   $5f(a4),d6
        movea.w d6,a0
        bsr.w   rt_steep_neg_sub
        addi.b  #$40,d5
        dbra    d7,.ri_cs_lp
        rts
.rics_steep_pos_c0:
        moveq   #0,d4
        move.b  $1f(a4),d4
        movea.w d4,a0
        moveq   #0,d4
        move.b  $5f(a4),d4              ; s1
        bsr.w   rt_steep_pos_sub
        moveq   #0,d4
        move.b  $7f(a4),d4              ; advance a2 past blank s2
        add.w   d4,d4
        adda.w  d4,a2
        move.w  d2,d3
        addi.b  #$40,d5
        dbra    d7,.ri_cs_lp
        rts
.rics_steep_neg_c0:
        moveq   #0,d4
        move.b  $1f(a4),d4
        movea.w d4,a0
        moveq   #0,d4
        move.b  $5f(a4),d4
        bsr.w   rt_steep_neg_sub
        moveq   #0,d4
        move.b  $7f(a4),d4
        add.w   d4,d4
        adda.w  d4,a2
        move.w  d2,d3
        addi.b  #$40,d5
        dbra    d7,.ri_cs_lp
        rts
.rics_steep_pos_b:
        moveq   #0,d4
        move.b  $1f(a4),d4
        movea.w d4,a0
        moveq   #0,d4
        move.b  $3f(a4),d4
        bsr.w   rt_steep_pos_sub
        addi.b  #$40,d5
        dbra    d7,.ri_cs_lp
        rts
.rics_steep_neg_b:
        moveq   #0,d4
        move.b  $1f(a4),d4
        movea.w d4,a0
        moveq   #0,d4
        move.b  $3f(a4),d4
        bsr.w   rt_steep_neg_sub
        addi.b  #$40,d5
        dbra    d7,.ri_cs_lp
        rts
.rics_both:
        move.w  d1,d2
        sub.w   d3,d1
        bmi.s   .rics_nb
        cmpi.w  #$0020,d1
        bcc.s   .rics_steep_pos_b
        lsl.w   #5,d0
        add.w   d1,d0
        add.w   d0,d0
        add.w   d0,d0
        movea.l (a3,d0.w),a0
        add.w   d3,d3
        add.w   d3,d3
        tst.b   $1f(a4)
        beq.s   .rics_pb_f
        moveq   #0,d4
        move.b  $1f(a4),d4
        subq.w  #1,d4
.rics_pb_sk:
        add.w   (a0)+,d3
        dbra    d4,.rics_pb_sk
.rics_pb_f:
        moveq   #0,d4
        move.b  $3f(a4),d4
        beq.s   .rics_bdone
        bsr.s   .rics_pos_slide
.rics_bdone:
        move.w  d2,d3
        addi.b  #$40,d5
        dbra    d7,.ri_cs_lp
        rts
.rics_nb:
        neg.w   d1
        cmpi.w  #$0020,d1
        bcc.s   .rics_steep_neg_b
        lsl.w   #5,d0
        add.w   d1,d0
        add.w   d0,d0
        add.w   d0,d0
        movea.l (a3,d0.w),a0
        add.w   d3,d3
        add.w   d3,d3
        tst.b   $1f(a4)
        beq.s   .rics_nb_f
        moveq   #0,d4
        move.b  $1f(a4),d4
        subq.w  #1,d4
.rics_nb_sk:
        sub.w   (a0)+,d3
        dbra    d4,.rics_nb_sk
.rics_nb_f:
        moveq   #0,d4
        move.b  $3f(a4),d4
        beq.s   .rics_bdone
        bsr.s   .rics_neg_slide
        move.w  d2,d3
        addi.b  #$40,d5
        dbra    d7,.ri_cs_lp
        rts
.rics_pos_slide:
        subq.w  #1,d4
.rics_ps_lp:
        move.w  d3,(a2)+
        add.w   (a0)+,d3
        dbra    d4,.rics_ps_lp
        rts
.rics_neg_slide:
        subq.w  #1,d4
.rics_ns_lp:
        move.w  d3,(a2)+
        sub.w   (a0)+,d3
        dbra    d4,.rics_ns_lp
        rts
.ri_steep_pos:
        moveq   #0,d4
        move.b  $1f(a4),d4
        movea.w d4,a0
        moveq   #0,d4
        move.b  $3f(a4),d4
        bsr.s   rt_steep_pos_sub
        dbra    d7,.ri_lp
        rts
.ri_steep_neg:
        moveq   #0,d4
        move.b  $1f(a4),d4
        movea.w d4,a0
        moveq   #0,d4
        move.b  $3f(a4),d4
        bsr.s   rt_steep_neg_sub
        dbra    d7,.ri_lp
        rts

; Bit-exact 0-inner-loop steep-slope DDA subroutines (STEEP_LUT_BASE)
; Inputs: d0.l=h, d1.w=|dx| (>= $20), d3.w=x0, d4.w=vis, a0.w=skip, a2=out
; Preserves d2, d5, d7, a3-a6; clobbers d0, d1, d4, d6, a0, a1; returns d3=final_x>>2.
rt_steep_pos_sub:
        move.w  d2,-(sp)
        lsl.w   #8,d0
        add.w   d0,d0                   ; d0.l = h << 9
        divu.w  d1,d0                   ; d0.w = (h << 9) // dx
        moveq   #0,d1                   ; d1.b = acc = 0
        lsr.w   #1,d0
        addx.w  d1,d0                   ; step = (q >> 1) + (q & 1)
        andi.w  #$00ff,d0               ; exact match to add.b d0,d1
        beq.s   .sp_zero
        asl.w   #2,d3
        move.w  d0,d6
        add.w   d6,d6
        add.w   d6,d6
        lea     STEEP_LUT_BASE.l,a1
        adda.w  d6,a1
        move.w  (a1)+,d6                ; d6.w = qb4 = (256 // step) * 4
        move.w  (a1),d2                 ; d2.b = rem = 256 % step
        swap    d4                      ; d4.hw = vis
        move.w  a0,d4                   ; d4.lw = skip
        subq.w  #1,d4
        bmi.s   .sp_vis
.sp_sk:
        add.w   d6,d3
        sub.b   d2,d1
        bcc.s   .sp_skn
        add.b   d0,d1
        addq.w  #4,d3
.sp_skn:
        dbra    d4,.sp_sk
.sp_vis:
        swap    d4                      ; d4.lw = vis
        subq.w  #1,d4
        bmi.s   .sp_ret
.sp_vlp:
        move.w  d3,(a2)+
        add.w   d6,d3
        sub.b   d2,d1
        bcc.s   .sp_vn
        add.b   d0,d1
        addq.w  #4,d3
.sp_vn:
        dbra    d4,.sp_vlp
.sp_ret:
        asr.w   #2,d3
.sp_zero:
        move.w  (sp)+,d2
        rts

rt_steep_neg_sub:
        move.w  d2,-(sp)
        lsl.w   #8,d0
        add.w   d0,d0
        divu.w  d1,d0
        moveq   #0,d1
        lsr.w   #1,d0
        addx.w  d1,d0
        andi.w  #$00ff,d0
        beq.s   .sn_zero
        asl.w   #2,d3
        move.w  d0,d6
        add.w   d6,d6
        add.w   d6,d6
        lea     STEEP_LUT_BASE.l,a1
        adda.w  d6,a1
        move.w  (a1)+,d6
        move.w  (a1),d2
        swap    d4
        move.w  a0,d4
        subq.w  #1,d4
        bmi.s   .sn_vis
.sn_sk:
        sub.w   d6,d3
        sub.b   d2,d1
        bcc.s   .sn_skn
        add.b   d0,d1
        subq.w  #4,d3
.sn_skn:
        dbra    d4,.sn_sk
.sn_vis:
        swap    d4
        subq.w  #1,d4
        bmi.s   .sn_ret
.sn_vlp:
        move.w  d3,(a2)+
        sub.w   d6,d3
        sub.b   d2,d1
        bcc.s   .sn_vn
        add.b   d0,d1
        subq.w  #4,d3
.sn_vn:
        dbra    d4,.sn_vlp
.sn_ret:
        asr.w   #2,d3
.sn_zero:
        move.w  (sp)+,d2
        rts

; ---------------------------------------------------------------------------
; Phase 2D: Road Outer Loop with Inlined $3bc2, $3c0c, and $3ca2 ($3b82)
; Eliminates all jsr (a6) / rts overhead across left/right curbs & center stripe.
; ---------------------------------------------------------------------------
rt_road_outer:
        cmpa.l  #$003bc2,a6
        beq.s   .ro_lp
        cmpa.l  #$003c0c,a6
        beq.w   .rm_lp
        cmpa.l  #$003ca2,a6
        beq.w   .cs_lp
        bra.w   .ro_generic

        ; === Fast loop with $3bc2 inlined (whole-segment bounds check!) ===
.ro_lp:
        tst.b   (a4)+
        bpl.s   .ro_vis
        addq.w  #2,a5
        addi.b  #$40,d5
        bra.s   .ro_chk_adv
.ro_vis:
        move.w  (a5)+,d1
        moveq   #0,d0
        move.b  $3f(a4),d0              ; n_tot = n1 + n2
        beq.s   .ro_vis_empty
        cmpi.w  #$04c0,(a2)
        bcc.s   .ro_slow_seg
        subq.w  #1,d0
        beq.s   .ro_fast_go
        add.w   d0,d0
        cmpi.w  #$04c0,(a2,d0.w)
        bcc.s   .ro_slow_seg
.ro_fast_go:
        ; Fast path: ALL n_tot rows are strictly in [0, $04bf]
        moveq   #0,d4
        move.b  $5f(a4),d4              ; n1
        subq.w  #1,d4
        bmi.s   .ro_f2_init
.ro_f1:
        sub.w   d2,d6
        move.w  (a2),d3
        add.w   d1,(a2)+
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1)+,(a0)
        move.w  (a1),8(a0)
        dbra    d4,.ro_f1
.ro_f2_init:
        addi.b  #$40,d5
        moveq   #0,d4
        move.b  $7f(a4),d4
        beq.s   .ro_chk_adv
        subq.w  #1,d4
.ro_f2:
        sub.w   d2,d6
        move.w  (a2),d3
        add.w   d1,(a2)+
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1)+,(a0)
        move.w  (a1),8(a0)
        dbra    d4,.ro_f2
.ro_chk_adv:
        tst.w   $3e(a5)
        beq.s   .ro_next
        addi.l  #$0100,d5
.ro_next:
        dbra    d7,.ro_lp
        rts
.ro_vis_empty:
        addi.b  #$40,d5
        bra.s   .ro_chk_adv
.ro_slow_seg:
        moveq   #0,d4
        move.b  $5f(a4),d4              ; n1
        subq.w  #1,d4
        bmi.s   .ro_s2
.ro_c1_sl:
        sub.w   d2,d6
        move.w  (a2),d3
        add.w   d1,(a2)+
        cmpi.w  #$04c0,d3
        bcc.s   .ro_c1_edge
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1)+,(a0)
        move.w  (a1),8(a0)
        dbra    d4,.ro_c1_sl
        bra.s   .ro_s2
.ro_c1_edge:
        cmpi.w  #$0500,d3
        bcs.s   .ro_c1_one
        cmpi.w  #$ffc4,d3
        bcs.s   .ro_c1_sk
.ro_c1_one:
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1),(a0)
.ro_c1_sk:
        dbra    d4,.ro_c1_sl
.ro_s2:
        addi.b  #$40,d5
        moveq   #0,d4
        move.b  $7f(a4),d4
        beq.s   .ro_chk_adv
        subq.w  #1,d4
.ro_c2_sl:
        sub.w   d2,d6
        move.w  (a2),d3
        add.w   d1,(a2)+
        cmpi.w  #$04c0,d3
        bcc.s   .ro_c2_edge
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1)+,(a0)
        move.w  (a1),8(a0)
        dbra    d4,.ro_c2_sl
        bra.w   .ro_chk_adv
.ro_c2_edge:
        cmpi.w  #$0500,d3
        bcs.s   .ro_c2_one
        cmpi.w  #$ffc4,d3
        bcs.s   .ro_c2_sk
.ro_c2_one:
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1),(a0)
.ro_c2_sk:
        dbra    d4,.ro_c2_sl
        bra.w   .ro_chk_adv

        ; === Fast loop with $3c0c inlined (far right curb: whole-segment bounds check!) ===
.rm_lp:
        tst.b   (a4)+
        bpl.s   .rm_vis
        addq.w  #2,a5
        addi.b  #$40,d5
        bra.s   .rm_chk_adv
.rm_vis:
        move.w  (a5)+,d1
        moveq   #0,d0
        move.b  $3f(a4),d0              ; n_tot = n1 + n2
        beq.s   .rm_vis_empty
        cmpi.w  #$04c0,(a2)
        bcc.s   .rm_slow_seg
        subq.w  #1,d0
        beq.s   .rm_fast_go
        add.w   d0,d0
        cmpi.w  #$04c0,(a2,d0.w)
        bcc.s   .rm_slow_seg
.rm_fast_go:
        moveq   #0,d4
        move.b  $5f(a4),d4              ; n1
        subq.w  #1,d4
        bmi.s   .rm_f2_init
.rm_f1:
        sub.w   d2,d6
        move.w  (a2),d3
        add.w   d1,(a2)+
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1)+,d0
        and.w   d0,(a0)
        move.w  (a1),8(a0)
        dbra    d4,.rm_f1
.rm_f2_init:
        addi.b  #$40,d5
        moveq   #0,d4
        move.b  $7f(a4),d4
        beq.s   .rm_chk_adv
        subq.w  #1,d4
.rm_f2:
        sub.w   d2,d6
        move.w  (a2),d3
        add.w   d1,(a2)+
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1)+,d0
        and.w   d0,(a0)
        move.w  (a1),8(a0)
        dbra    d4,.rm_f2
.rm_chk_adv:
        tst.w   $3e(a5)
        beq.s   .rm_next
        addi.l  #$0100,d5
.rm_next:
        dbra    d7,.rm_lp
        rts
.rm_vis_empty:
        addi.b  #$40,d5
        bra.s   .rm_chk_adv
.rm_slow_seg:
        moveq   #0,d4
        move.b  $5f(a4),d4              ; n1
        subq.w  #1,d4
        bmi.s   .rm_s2
.rm_c1_sl:
        sub.w   d2,d6
        move.w  (a2),d3
        add.w   d1,(a2)+
        cmpi.w  #$04c0,d3
        bcc.s   .rm_c1_edge
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1)+,d0
        and.w   d0,(a0)
        move.w  (a1),8(a0)
        dbra    d4,.rm_c1_sl
        bra.s   .rm_s2
.rm_c1_edge:
        cmpi.w  #$0500,d3
        bcs.s   .rm_c1_one
        cmpi.w  #$ffc4,d3
        bcs.s   .rm_c1_sk
.rm_c1_one:
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1),d0
        and.w   d0,(a0)
.rm_c1_sk:
        dbra    d4,.rm_c1_sl
.rm_s2:
        addi.b  #$40,d5
        moveq   #0,d4
        move.b  $7f(a4),d4
        beq.s   .rm_chk_adv
        subq.w  #1,d4
.rm_c2_sl:
        sub.w   d2,d6
        move.w  (a2),d3
        add.w   d1,(a2)+
        cmpi.w  #$04c0,d3
        bcc.s   .rm_c2_edge
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1)+,d0
        and.w   d0,(a0)
        move.w  (a1),8(a0)
        dbra    d4,.rm_c2_sl
        bra.w   .rm_chk_adv
.rm_c2_edge:
        cmpi.w  #$0500,d3
        bcs.s   .rm_c2_one
        cmpi.w  #$ffc4,d3
        bcs.s   .rm_c2_sk
.rm_c2_one:
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1),d0
        and.w   d0,(a0)
.rm_c2_sk:
        dbra    d4,.rm_c2_sl
        bra.w   .rm_chk_adv

        ; === Fast loop with $3ca2 inlined (center dashed stripe) ===
.cs_lp:
        tst.b   (a4)+
        bpl.s   .cs_vis
        addq.w  #2,a5
        addi.b  #$40,d5
        bra.w   .cs_chk_adv
.cs_vis:
        move.w  (a5)+,d1
        tst.b   d5
        bne.s   .cs_vis_chk
        moveq   #0,d4
        move.b  $5f(a4),d4
        moveq   #0,d0
        move.b  $7f(a4),d0
        add.w   d0,d4
        beq.s   .cs_vis_add40
        add.w   d4,d4
        adda.w  d4,a2
        lsl.w   #4,d4
        sub.w   d4,d6
        lsl.w   #2,d4
        sub.w   d4,d6
.cs_vis_add40:
        addi.b  #$40,d5
        bra.w   .cs_chk_adv
.cs_vis_chk:
        moveq   #0,d4
        move.b  $5f(a4),d4
        beq.w   .cs_s2
        tst.b   d5
        bmi.s   .cs_d1_go
        add.w   d4,d4
        adda.w  d4,a2
        lsl.w   #4,d4
        sub.w   d4,d6
        lsl.w   #2,d4
        sub.w   d4,d6
        bra.s   .cs_s2
.cs_d1_go:
        subq.w  #1,d4
        beq.s   .cs_c1_sl
        cmpi.w  #$04c0,(a2)
        bcc.s   .cs_c1_sl
        move.w  d4,d0
        add.w   d0,d0
        cmpi.w  #$04c0,(a2,d0.w)
        bcc.s   .cs_c1_sl
.cs_c1_f:
        sub.w   d2,d6
        move.w  (a2)+,d3
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1)+,(a0)
        move.w  (a1),8(a0)
        dbra    d4,.cs_c1_f
        bra.s   .cs_s2
.cs_c1_sl:
        sub.w   d2,d6
        move.w  (a2)+,d3
        cmpi.w  #$04c0,d3
        bcc.s   .cs_c1_edge
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1)+,(a0)
        move.w  (a1),8(a0)
        dbra    d4,.cs_c1_sl
        bra.s   .cs_s2
.cs_c1_edge:
        cmpi.w  #$0500,d3
        bcs.s   .cs_c1_one
        cmpi.w  #$ffc4,d3
        bcs.s   .cs_c1_sk
.cs_c1_one:
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1),(a0)
.cs_c1_sk:
        dbra    d4,.cs_c1_sl

.cs_s2:
        addi.b  #$40,d5
        moveq   #0,d4
        move.b  $7f(a4),d4
        beq.w   .cs_chk_adv
        tst.b   d5
        bmi.s   .cs_d2_go
        add.w   d4,d4
        adda.w  d4,a2
        lsl.w   #4,d4
        sub.w   d4,d6
        lsl.w   #2,d4
        sub.w   d4,d6
        bra.s   .cs_chk_adv
.cs_d2_go:
        subq.w  #1,d4
        beq.s   .cs_c2_sl
        cmpi.w  #$04c0,(a2)
        bcc.s   .cs_c2_sl
        move.w  d4,d0
        add.w   d0,d0
        cmpi.w  #$04c0,(a2,d0.w)
        bcc.s   .cs_c2_sl
.cs_c2_f:
        sub.w   d2,d6
        move.w  (a2)+,d3
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1)+,(a0)
        move.w  (a1),8(a0)
        dbra    d4,.cs_c2_f
        bra.s   .cs_chk_adv
.cs_c2_sl:
        sub.w   d2,d6
        move.w  (a2)+,d3
        cmpi.w  #$04c0,d3
        bcc.s   .cs_c2_edge
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1)+,(a0)
        move.w  (a1),8(a0)
        dbra    d4,.cs_c2_sl
        bra.s   .cs_chk_adv
.cs_c2_edge:
        cmpi.w  #$0500,d3
        bcs.s   .cs_c2_one
        cmpi.w  #$ffc4,d3
        bcs.s   .cs_c2_sk
.cs_c2_one:
        movea.l d6,a0
        adda.w  (a3,d3.w),a0
        movea.l d5,a1
        adda.w  2(a3,d3.w),a1
        move.w  (a1),(a0)
.cs_c2_sk:
        dbra    d4,.cs_c2_sl

.cs_chk_adv:
        tst.w   $3e(a5)
        beq.s   .cs_next
        addi.l  #$0100,d5
.cs_next:
        dbra    d7,.cs_lp
        rts

        ; Generic fallback
.ro_generic:
        tst.b   (a4)+
        bpl.s   .rg_vis
        addq.w  #2,a5
        addi.b  #$40,d5
        bra.s   .rg_adv
.rg_vis:
        move.w  (a5)+,d1
        moveq   #0,d4
        move.b  $5f(a4),d4
        subq.w  #1,d4
        bmi.s   .rg_s2
        jsr     (a6)
.rg_s2:
        addi.b  #$40,d5
        moveq   #0,d4
        move.b  $7f(a4),d4
        subq.w  #1,d4
        bmi.s   .rg_adv
        jsr     (a6)
.rg_adv:
        tst.w   $3e(a5)
        beq.s   .rg_n
        addi.l  #$0100,d5
.rg_n:
        dbra    d7,.ro_generic
        rts

; ---------------------------------------------------------------------------
; Phase 2D: 100 Hz Timer C YM2149 + Fast Odd 200 Hz Tick ($15b6)
; Keeps exact 200 Hz $7870 delta clock; cuts Timer C overhead in half.
; ---------------------------------------------------------------------------
rt_timerc:
        move.w  #$2500,sr               ; allow MFP level-6 Timer B / IKBD preemption, mask VBL level-4
        addq.b  #1,$007870.w            ; exact 200 Hz race-speed delta clock
        bchg.b  #0,RT_BASE+(rt_tc_odd-rt_start)
        beq.s   .tc_even                ; 100 Hz even tick -> full game + YM
        bclr.b  #5,$fffffa11.w          ; clear MFP ISRB bit 5
        rte
.tc_even:
        movem.l d0-d7/a0-a4,-(sp)
        jmp     $0015c4.w

; ---------------------------------------------------------------------------
; Phase 2D: Bit-Exact 100 Hz YM2149 Channel Loop ($237e, 2x ADSR/LFO/dur)
; Promotes steady sustain state 3 -> 5 (when LFO == 0) so steady notes skip
; redundant ADSR + muls + YM register writes until note-off ($2652 sets 4).
; ---------------------------------------------------------------------------
rt_ym_ch_loop:
.ym_ch:
        tst.w   (a0)
        beq.w   .ym_next

        ; --- Volume ADSR + LFO + out ---
        move.w  $8(a0),d0
        move.l  $1a(a0),d1              ; vol LFO depth
        bne.s   .ym_vol_act
        tst.b   d0
        beq.w   .ym_pitch
        cmpi.b  #5,d0
        beq.w   .ym_pitch
.ym_vol_act:
        move.l  $74(a0),d1
        cmpi.b  #1,d0
        bne.s   .ym_v2
        add.l   $a(a0),d1
        add.l   $a(a0),d1
        cmpi.l  #$f0000,d1
        blt.s   .ym_v_st
        move.l  #$f0000,d1
        addq.w  #1,$8(a0)
        bra.s   .ym_v_st
.ym_v2:
        cmpi.b  #2,d0
        bne.s   .ym_v4
        add.l   $e(a0),d1
        add.l   $e(a0),d1
        cmp.l   $12(a0),d1
        bgt.s   .ym_v_st
        move.w  $12(a0),d1
        addq.w  #1,$8(a0)
        bra.s   .ym_v_st
.ym_v4:
        cmpi.b  #4,d0
        bne.s   .ym_v_lfo
        add.l   $16(a0),d1
        add.l   $16(a0),d1
        tst.l   d1
        bgt.s   .ym_v_st
        moveq   #0,d1
        move.w  d1,$8(a0)
        move.w  #1,$0(a0)
.ym_v_st:
        move.l  d1,$74(a0)
.ym_v_lfo:
        move.l  $1a(a0),d0
        beq.s   .ym_v_out
        tst.w   $22(a0)
        beq.s   .ym_vl_go
        subq.w  #2,$22(a0)
        bpl.s   .ym_v_out
        clr.w   $22(a0)
        bra.s   .ym_v_out
.ym_vl_go:
        move.l  $78(a0),d1
        add.l   $1e(a0),d1
        add.l   $1e(a0),d1
        cmp.l   d0,d1
        bge.s   .ym_vl_cl
        neg.l   d0
        cmp.l   d0,d1
        bgt.s   .ym_vl_ok
.ym_vl_cl:
        move.l  d0,d1
        neg.l   $1e(a0)
.ym_vl_ok:
        move.l  d1,$78(a0)
.ym_v_out:
        move.w  $8(a0),d0
        or.w    $1a(a0),d0
        beq.s   .ym_pitch
        move.w  $6(a0),d0
        add.w   d0,d0
        move.w  (a2,d0.w),d0
        move.l  $74(a0),d1
        add.l   $78(a0),d1
        bpl.s   .ym_vo_pos
        moveq   #0,d0
        bra.s   .ym_vo_wr
.ym_vo_pos:
        asr.l   #8,d1
        muls.w  d1,d0
        swap    d0
        cmpi.w  #$f,d0
        ble.s   .ym_vo_wr
        moveq   #$f,d0
.ym_vo_wr:
        ifd     ARCADE_2MB
        tst.w   RT_2MB_EXT+(rt2_aud_running-rt2_start)
        beq.s   .ym_vo_full
        subq.w  #5,d0
        bpl.s   .ym_vo_full
        moveq   #0,d0
.ym_vo_full:
        endif
        move.b  d2,d1
        addq.b  #8,d1
        move.b  d1,(a1)
        move.b  d0,2(a1)
        cmpi.w  #3,$8(a0)
        bne.s   .ym_pitch
        tst.l   $1a(a0)
        bne.s   .ym_pitch
        move.w  #5,$8(a0)               ; settled sustain (skip until release!)

        ; --- Pitch ADSR + LFO + out ---
.ym_pitch:
        move.w  $24(a0),d0
        move.l  $3a(a0),d1
        bne.s   .ym_p_act
        tst.b   d0
        beq.w   .ym_noise
        cmpi.b  #5,d0
        beq.w   .ym_noise
.ym_p_act:
        move.l  $7c(a0),d1
        cmpi.b  #1,d0
        bne.s   .ym_p2
        add.l   $26(a0),d1
        add.l   $26(a0),d1
        tst.w   $26(a0)
        bmi.s   .ym_p1n
        cmp.l   $2a(a0),d1
        blt.s   .ym_p_st
        bra.s   .ym_p1h
.ym_p1n:
        cmp.l   $2a(a0),d1
        bgt.s   .ym_p_st
.ym_p1h:
        move.l  $2a(a0),d1
        addq.w  #1,$24(a0)
        bra.s   .ym_p_st
.ym_p2:
        cmpi.b  #2,d0
        bne.s   .ym_p4
        add.l   $2e(a0),d1
        add.l   $2e(a0),d1
        tst.w   $2e(a0)
        bmi.s   .ym_p2n
        cmp.l   $32(a0),d1
        blt.s   .ym_p_st
        bra.s   .ym_p2h
.ym_p2n:
        cmp.l   $32(a0),d1
        bgt.s   .ym_p_st
.ym_p2h:
        move.l  $32(a0),d1
        addq.w  #1,$24(a0)
        bra.s   .ym_p_st
.ym_p4:
        cmpi.b  #4,d0
        bne.s   .ym_p_lfo
        add.l   $36(a0),d1
        add.l   $36(a0),d1
        tst.w   $36(a0)
        bmi.s   .ym_p4n
        tst.l   d1
        bmi.s   .ym_p_st
        bra.s   .ym_p4z
.ym_p4n:
        tst.l   d1
        bgt.s   .ym_p_st
.ym_p4z:
        moveq   #0,d1
.ym_p_st:
        move.l  d1,$7c(a0)
.ym_p_lfo:
        move.l  $3a(a0),d0
        beq.s   .ym_p_out
        tst.w   $4e(a0)
        beq.s   .ym_pl_go
        subq.w  #2,$4e(a0)
        bpl.s   .ym_p_out
        clr.w   $4e(a0)
        bra.s   .ym_p_out
.ym_pl_go:
        move.l  $3e(a0),d1
        bmi.s   .ym_pl_neg
        add.l   d1,d1
        add.l   $80(a0),d1
        bcc.s   .ym_pl_c1
        move.l  $42(a0),$3e(a0)
.ym_pl_c1:
        cmp.l   d0,d1
        blt.s   .ym_pl_ok
        bra.s   .ym_pl_cl
.ym_pl_neg:
        move.l  $46(a0),d0
        add.l   d1,d1
        add.l   $80(a0),d1
        bcs.s   .ym_pl_c2
        move.l  $4a(a0),$3e(a0)
.ym_pl_c2:
        cmp.l   d0,d1
        bgt.s   .ym_pl_ok
.ym_pl_cl:
        move.l  d0,d1
        neg.l   $3e(a0)
.ym_pl_ok:
        move.l  d1,$80(a0)
.ym_p_out:
        move.w  $24(a0),d0
        or.w    $3a(a0),d0
        beq.s   .ym_noise
        move.l  $80(a0),d0
        add.l   $7c(a0),d0
        swap    d0
        muls.w  $2(a0),d0
        asl.l   #4,d0
        swap    d0
        bpl.s   .ym_po_s
        addq.w  #1,d0
.ym_po_s:
        add.w   $2(a0),d0
        bpl.s   .ym_po_hi
        moveq   #0,d0
        bra.s   .ym_po_wr
.ym_po_hi:
        cmpi.w  #$fff,d0
        ble.s   .ym_po_wr
        move.w  #$fff,d0
.ym_po_wr:
        move.b  d2,d1
        add.b   d1,d1
        move.b  d1,(a1)
        move.b  d0,2(a1)
        addq.b  #1,d1
        move.b  d1,(a1)
        asr.w   #8,d0
        move.b  d0,2(a1)
        cmpi.w  #3,$24(a0)
        bne.s   .ym_noise
        tst.l   $3a(a0)
        bne.s   .ym_noise
        move.w  #5,$24(a0)

        ; --- Noise ADSR + LFO + out ---
.ym_noise:
        move.w  $50(a0),d0
        move.l  $66(a0),d1
        bne.s   .ym_n_act
        tst.b   d0
        beq.w   .ym_dur
        cmpi.b  #5,d0
        beq.w   .ym_dur
.ym_n_act:
        move.l  $84(a0),d1
        cmpi.b  #1,d0
        bne.s   .ym_n2
        add.l   $52(a0),d1
        add.l   $52(a0),d1
        tst.w   $52(a0)
        bmi.s   .ym_n1n
        cmp.l   $56(a0),d1
        blt.s   .ym_n_st
        bra.s   .ym_n1h
.ym_n1n:
        cmp.l   $56(a0),d1
        bgt.s   .ym_n_st
.ym_n1h:
        move.l  $56(a0),d1
        addq.w  #1,$50(a0)
        bra.s   .ym_n_st
.ym_n2:
        cmpi.b  #2,d0
        bne.s   .ym_n4
        add.l   $5a(a0),d1
        add.l   $5a(a0),d1
        tst.w   $5a(a0)
        bmi.s   .ym_n2n
        cmp.l   $5e(a0),d1
        blt.s   .ym_n_st
        bra.s   .ym_n2h
.ym_n2n:
        cmp.l   $5e(a0),d1
        bgt.s   .ym_n_st
.ym_n2h:
        move.l  $5e(a0),d1
        addq.w  #1,$50(a0)
        bra.s   .ym_n_st
.ym_n4:
        cmpi.b  #4,d0
        bne.s   .ym_n_lfo
        add.l   $62(a0),d1
        add.l   $62(a0),d1
        tst.w   $62(a0)
        bmi.s   .ym_n4n
        tst.l   d1
        bmi.s   .ym_n_st
        bra.s   .ym_n4z
.ym_n4n:
        tst.l   d1
        bgt.s   .ym_n_st
.ym_n4z:
        moveq   #0,d1
.ym_n_st:
        move.l  d1,$84(a0)
.ym_n_lfo:
        move.l  $66(a0),d0
        beq.s   .ym_n_out
        tst.w   $6e(a0)
        beq.s   .ym_nl_go
        subq.w  #2,$6e(a0)
        bpl.s   .ym_n_out
        clr.w   $6e(a0)
        bra.s   .ym_n_out
.ym_nl_go:
        move.l  $88(a0),d1
        add.l   $6a(a0),d1
        add.l   $6a(a0),d1
        cmp.l   d0,d1
        bge.s   .ym_nl_cl
        neg.l   d0
        cmp.l   d0,d1
        bgt.s   .ym_nl_ok
.ym_nl_cl:
        move.l  d0,d1
        neg.l   $6a(a0)
.ym_nl_ok:
        move.l  d1,$88(a0)
.ym_n_out:
        move.w  $50(a0),d0
        or.w    $66(a0),d0
        beq.s   .ym_dur
        move.l  $88(a0),d0
        add.l   $84(a0),d0
        swap    d0
        add.w   $4(a0),d0
        bpl.s   .ym_no_hi
        moveq   #0,d0
        bra.s   .ym_no_wr
.ym_no_hi:
        cmpi.b  #$1f,d0
        ble.s   .ym_no_wr
        moveq   #$1f,d0
.ym_no_wr:
        move.b  #6,(a1)
        move.b  d0,2(a1)
        cmpi.w  #3,$50(a0)
        bne.s   .ym_dur
        tst.l   $66(a0)
        bne.s   .ym_dur
        move.w  #5,$50(a0)

        ; --- Duration & note-off release ($262c..$2694) ---
.ym_dur:
        tst.w   $70(a0)
        bpl.s   .ym_next
        subq.w  #2,$0(a0)
        bgt.s   .ym_next
        clr.w   $0(a0)
        clr.w   $72(a0)
        tst.w   $8(a0)
        bne.s   .ym_rel
        move.b  d2,d1
        addq.b  #8,d1
        move.b  d1,(a1)
        clr.b   2(a1)
        bra.s   .ym_next
.ym_rel:
        subq.w  #1,(a0)
        moveq   #4,d0
        move.w  d0,$8(a0)
        tst.w   $24(a0)
        beq.s   .ym_rel_n
        move.w  d0,$24(a0)
        move.w  $36(a0),d1
        move.w  $7c(a0),d0
        eor.w   d1,d0
        bmi.s   .ym_rel_n
        neg.l   $36(a0)
.ym_rel_n:
        tst.w   $50(a0)
        beq.s   .ym_next
        move.w  #4,$50(a0)
        move.w  $62(a0),d1
        move.w  $84(a0),d0
        eor.w   d1,d0
        bmi.s   .ym_next
        neg.l   $62(a0)
.ym_next:
        lea     -$8c(a0),a0
        dbra    d2,.ym_ch
        rts

; ---------------------------------------------------------------------------
; Phase 2: Unrolled Road Plane-0 Fill Slide ($3cb6)
; Entry: d7 = dbra row count. Exact same output contract as $3cb6..$3d28.
; ---------------------------------------------------------------------------
; ---------------------------------------------------------------------------
; Phase 2D: 32-Bit Rival Z-Slice Bitmask ($2fb0 & $323a)
; ---------------------------------------------------------------------------
rt_build_rzmask:
        movem.l d0-d2/a0,-(sp)
        moveq   #0,d0
        lea     $008532.l,a0
        moveq   #5,d2
.rz_lp:
        cmpi.w  #4,(a0)
        bhi.s   .rz_nx
        moveq   #0,d1
        move.b  6(a0),d1
        cmpi.b  #$10,d1
        blo.s   .rz_nx
        cmpi.b  #$28,d1
        bhi.s   .rz_nx
        bset    d1,d0
.rz_nx:
        addq.w  #8,a0
        dbra    d2,.rz_lp
        move.l  d0,RT_BASE+(rt_rival_zmask-rt_start)
        movem.l (sp)+,d0-d2/a0
        lea     $007bd0.w,a5
        lea     $007ad8.w,a6
        rts

rt_rival_zchk:
        move.l  rt_rival_zmask(pc),d0
        btst    d7,d0
        beq.s   .rz_none
        moveq   #5,d0
        lea     $008538.l,a0
        jmp     $003240.w
.rz_none:
        jmp     $0032a4.w

; ---------------------------------------------------------------------------
; Phase 2D: Clean Fast Unrolled Road Plane-0 Fill Slide ($3cb6)
; Entry: d7 = dbra row count. Zero span-recording overhead.
; ---------------------------------------------------------------------------
rt_road_fill:
        tst.w   d7
        bmi.w   .rf_ret
        lea     $007d7a.w,a6            ; left edge
        lea     $007eaa.w,a1            ; right edge
        lea     $00b240.l,a2            ; left mask LUT
        lea     $00b7c0.l,a5            ; right mask LUT
        movea.l $00764c.w,a0
        lea     $7d00(a0),a0
        moveq   #-1,d5
        move.w  #$0500,d6
        tst.w   RT_BASE+(rt_ste_blt-rt_start)
        bne.w   .rf_ste
        bra.s   .rf_lp
.rf_l_edge:
        tst.w   d3
        bpl.s   .rf_l_sk                ; d3 >= $0500 -> off right edge
        moveq   #0,d3                   ; d3 < 0 -> clamp to 0
        bra.s   .rf_r
.rf_r_edge:
        tst.w   d4
        bmi.s   .rf_r_sk                ; d4 < 0 -> off left edge
        move.w  #$04fc,d4               ; d4 >= $0500 -> clamp to $04fc
        bra.s   .rf_r_ok
.rf_l_sk:
        addq.w  #2,a1
.rf_r_sk:
        dbra    d7,.rf_lp
        rts
.rf_same:
        move.w  2(a2,d3.w),d0
        and.w   2(a5,d4.w),d0
        move.w  d0,(a0,d1.w)
        dbra    d7,.rf_lp
        rts
.rf_lp:
        lea     -160(a0),a0
        move.w  (a6)+,d3
        cmp.w   d6,d3                   ; single unsigned check: [0, $04fc] falls through!
        bhs.s   .rf_l_edge
.rf_r:
        move.w  (a1)+,d4
        cmp.w   d6,d4                   ; single unsigned check: [0, $04fc] falls through!
        bhs.s   .rf_r_edge
.rf_r_ok:
        move.w  (a2,d3.w),d0            ; left word offset (0,8,...,152)
        move.w  (a5,d4.w),d1            ; right word offset (0,8,...,152)
        cmp.w   d1,d0
        beq.s   .rf_same
        lea     (a0,d0.w),a3
        move.w  2(a5,d4.w),(a0,d1.w)    ; right mask
        move.w  2(a2,d3.w),(a3)         ; left mask
        sub.w   d1,d0                   ; -8,-16,...,-152 (negative iff d0 < d1)
        bpl.s   .rf_slide_end           ; crossed edges (d0 > d1): masks written, skip slide!
        asr.w   #1,d0                   ; -4,-8,...,-76
        jmp     .rf_slide_end+4(pc,d0.w)
        move.w  d5,144(a3)
        move.w  d5,136(a3)
        move.w  d5,128(a3)
        move.w  d5,120(a3)
        move.w  d5,112(a3)
        move.w  d5,104(a3)
        move.w  d5,96(a3)
        move.w  d5,88(a3)
        move.w  d5,80(a3)
        move.w  d5,72(a3)
        move.w  d5,64(a3)
        move.w  d5,56(a3)
        move.w  d5,48(a3)
        move.w  d5,40(a3)
        move.w  d5,32(a3)
        move.w  d5,24(a3)
        move.w  d5,16(a3)
        move.w  d5,8(a3)
.rf_slide_end:
        dbra    d7,.rf_lp
.rf_ret:
        rts

; Plain 8 MHz STE Blitter wide-row road fill (span >= 5 words: 4 cyc/word, <= 88 cyc HOG!)
.rf_ste:
        move.l  a4,-(sp)                ; saved on USP before trap #0
        trap    #0
        lea     BLT_ENDMASK1.w,a4       ; $ffff8a28
        move.w  #$ffff,2(a4)            ; ENDMASK2
        move.w  #8,6(a4)                ; DST_XINC
        clr.w   8(a4)                   ; DST_YINC
        clr.b   18(a4)                  ; HOP = 0
        move.b  #15,19(a4)              ; OP = 15 (all 1s)
        clr.b   21(a4)                  ; SKEW = 0
        bra.s   .rfb_lp
.rfb_l_edge:
        tst.w   d3
        bpl.s   .rfb_l_sk
        moveq   #0,d3
        bra.s   .rfb_r
.rfb_r_edge:
        tst.w   d4
        bmi.s   .rfb_r_sk
        move.w  #$04fc,d4
        bra.s   .rfb_r_ok
.rfb_l_sk:
        addq.w  #2,a1
.rfb_r_sk:
        dbra    d7,.rfb_lp
        move.w  #$0300,sr
        movea.l (sp)+,a4
        rts
.rfb_same:
        move.w  2(a2,d3.w),d0
        and.w   2(a5,d4.w),d0
        move.w  d0,(a0,d1.w)
        dbra    d7,.rfb_lp
        move.w  #$0300,sr
        movea.l (sp)+,a4
        rts
.rfb_cross:
        move.w  2(a5,d4.w),(a0,d1.w)
        move.w  2(a2,d3.w),(a0,d0.w)
        bra.s   .rfb_next
.rfb_lp:
        lea     -160(a0),a0
        move.w  (a6)+,d3
        cmp.w   d6,d3
        bhs.s   .rfb_l_edge
.rfb_r:
        move.w  (a1)+,d4
        cmp.w   d6,d4
        bhs.s   .rfb_r_edge
.rfb_r_ok:
        move.w  (a2,d3.w),d0            ; left word offset (0,8,...,152)
        move.w  (a5,d4.w),d1            ; right word offset (0,8,...,152)
        cmp.w   d1,d0
        beq.s   .rfb_same
        bhi.s   .rfb_cross              ; crossed edges (d0 > d1): write masks only, NEVER Blitter!
        sub.w   d0,d1                   ; span_bytes (8,16,...,152)
        cmpi.w  #32,d1                  ; >= 5 words -> Blitter!
        bhs.s   .rfb_blt
        lea     (a0,d0.w),a3
        move.w  2(a5,d4.w),(a3,d1.w)    ; right mask
        move.w  2(a2,d3.w),(a3)         ; left mask
        subq.w  #8,d1                   ; 0, 8, 16
        beq.s   .rfb_next
        move.w  d5,8(a3)
        subq.w  #8,d1
        beq.s   .rfb_next
        move.w  d5,16(a3)
        subq.w  #8,d1
        beq.s   .rfb_next
        move.w  d5,24(a3)
.rfb_next:
        dbra    d7,.rfb_lp
        move.w  #$0300,sr
        movea.l (sp)+,a4
        rts
.rfb_blt:
        move.w  2(a2,d3.w),(a4)         ; ENDMASK1 = left mask
        move.w  2(a5,d4.w),4(a4)        ; ENDMASK3 = right mask
        lea     (a0,d0.w),a3
        move.l  a3,10(a4)               ; DST_ADDR
        lsr.w   #3,d1
        addq.w  #1,d1
        move.w  d1,14(a4)               ; X_COUNT (5..20)
        move.w  #1,16(a4)               ; Y_COUNT = 1
        move.b  #$c0,20(a4)             ; HOG <= 88 cyc (< 108 cyc HBLANK slack!)
        dbra    d7,.rfb_lp
        move.w  #$0300,sr
        movea.l (sp)+,a4
        rts

; ---------------------------------------------------------------------------
; Phase 2: Road Perspective Reciprocal LUT Loop ($388a..$3902)
; Replaces 62x divs.w d7,d0 (d7 = 7..37) with muls.w round(32768/d7)
; ---------------------------------------------------------------------------
rt_road_persp:
        movem.l d6/a5,-(sp)
        lea     rt_recip2(pc),a5
        move.l  #$00008000,d6
        moveq   #30,d7                  ; 31 segments (d7 = 7..37)
.rp_lp:
        move.b  -$50(a0),d0
        ext.w   d0
        add.w   d0,d3
        move.w  (a2,d3.w),d0
        add.w   d0,d0
        adda.w  d0,a3
        move.b  -$20(a0),d0
        ext.w   d0
        add.w   d0,d4
        adda.w  (a2,d4.w),a4
        move.w  (a5)+,d5                ; R2 = round(32768 / z)
        move.w  a4,d0                   ; sets Z flag iff a4 == 0
        beq.s   .rp_flat
        muls.w  d5,d0
        add.l   d6,d0
        swap    d0
        addi.w  #$009f,d0
        cmpi.w  #$00d8,d0
        bls.s   .rp_cl
        move.w  #$00d8,d0
        bra.s   .rp_cl
.rp_flat:
        move.w  #$009f,d0
.rp_cl:
        move.b  d0,$20(a0)
        move.b  d0,(a0)+
        cmp.b   -$2(a0),d0
        bcc.s   .rp_mo
        move.b  -$2(a0),-$1(a0)
.rp_mo:
        move.w  d1,d2
        muls.w  $100(a1),d2
        swap    d2
        move.w  a3,d0                   ; sets Z flag iff a3 == 0
        beq.s   .rp_str
        muls.w  d5,d0
        add.l   d6,d0
        swap    d0
.rp_str:
        add.w   d2,d0
        addi.w  #$00a0,d0
        move.w  d0,$80(a1)
        move.w  $c0(a1),d2
        move.w  d0,d5
        add.w   d2,d0
        move.w  d0,$40(a1)
        sub.w   d2,d5
        move.w  d5,(a1)+
        dbra    d7,.rp_lp
        movem.l (sp)+,d6/a5
        rts

rt_recip2:
        dc.w    4681,4096,3641,3277,2979,2731,2521,2341
        dc.w    2185,2048,1928,1820,1725,1638,1560,1489
        dc.w    1425,1365,1311,1260,1214,1170,1130,1092
        dc.w    1057,1024,993,964,936,910,886

; ---------------------------------------------------------------------------
; Phase 2F: Inlined $3946..$39bb Road Segment Setup with Bit-Exact 1-mulu LUT
; Identity: (((d0 * 2m) // 10) + 1) >> 1 == (d0 * m + 5) // 10 == (d0 * K[m] + $8000) >> 16
; Verified exact for ALL d0 in 0..255 and ALL m in 0..9; m == 10 uses 0-mulu path!
; ---------------------------------------------------------------------------
rt_road_setup:
        moveq   #10,d4
        move.w  $007d62.w,d0            ; low byte = $7d63 (0..9)
        sub.b   d0,d4                   ; m = 1..10
        lea     $007ae0.w,a0
        move.b  -$20(a0),d2
        move.b  (a0)+,d6
        moveq   #30,d7
        cmpi.w  #10,d4
        beq.w   .rs_m10
        subq.w  #1,d4                   ; m-1 (0..8)
        lsl.w   #8,d4                   ; (m-1) * 256
        lea     M10_LUT_BASE.l,a1
        adda.w  d4,a1                   ; a1 -> row for m (a1 dead at $0039bc!)
.rs_lp:
        move.b  d6,d3
        move.b  (a0),d6
        cmp.b   d2,d6
        bls.s   .rs_neg
        moveq   #0,d1
        move.b  d6,d1
        sub.b   d3,d1
        move.b  d1,$20(a0)
        sub.b   d3,d2
        move.b  d2,$40(a0)
        moveq   #0,d0
        move.b  d1,d0
        sub.b   d2,d1
        move.b  d1,$60(a0)
        move.b  (a1,d0.w),d0            ; bit-exact (d0 * m + 5) // 10
        sub.b   d2,d0
        spl.b   d2
        and.b   d2,d0
        move.b  d0,$80(a0)
        sub.b   d0,d1
        move.b  d1,$a0(a0)
        add.b   d3,d0
        move.b  d0,(a0)+
        move.b  -$21(a0),d2
        move.b  d0,-$21(a0)
        dbra    d7,.rs_lp
        jmp     $0039bc.w
.rs_neg:
        st.b    $20(a0)
        addq.w  #1,a0
        move.b  -$21(a0),d2
        dbra    d7,.rs_lp
        jmp     $0039bc.w

.rs_m10:
        move.b  d6,d3
        move.b  (a0),d6
        cmp.b   d2,d6
        bls.s   .rs_m10_neg
        moveq   #0,d1
        move.b  d6,d1
        sub.b   d3,d1
        move.b  d1,$20(a0)
        sub.b   d3,d2
        move.b  d2,$40(a0)
        move.b  d1,d0                   ; res == h directly when m == 10!
        sub.b   d2,d1
        move.b  d1,$60(a0)
        sub.b   d2,d0
        spl.b   d2
        and.b   d2,d0
        move.b  d0,$80(a0)
        sub.b   d0,d1
        move.b  d1,$a0(a0)
        add.b   d3,d0
        move.b  d0,(a0)+
        move.b  -$21(a0),d2
        move.b  d0,-$21(a0)
        dbra    d7,.rs_m10
        jmp     $0039bc.w
.rs_m10_neg:
        st.b    $20(a0)
        addq.w  #1,a0
        move.b  -$21(a0),d2
        dbra    d7,.rs_m10
        jmp     $0039bc.w

; ---------------------------------------------------------------------------
; Phase 2H: Per-Buffer Generation-Cached Horizon with Dirty-Row Restore
; ---------------------------------------------------------------------------
rt_hor_stage:
        addq.l  #1,RT_BASE+(rt_hor_gen-rt_start)
        lea     $046118.l,a1
        rts

rt_hor_nohor:
        move.l  d1,$0083d8.l
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        beq.s   .rhn_ret
        movem.l d0/a0,-(sp)
        moveq   #0,d0
        move.b  rt_tb_draw(pc),d0
        lea     RT_BASE+(rt_tb_hor_ymin-rt_start),a0
        move.b  #152,(a0,d0.w)
        lsl.w   #3,d0
        lea     RT_BASE+(rt_tb_hor_key-rt_start),a0
        clr.l   (a0,d0.w)               ; invalidate prev_gen[b]
        movem.l (sp)+,d0/a0
.rhn_ret:
        rts

rt_hor_entry:
        lea     $0083b8.l,a6
        move.b  $0082b6.l,d3
        beq.s   .he_go
        addq.l  #1,RT_BASE+(rt_hor_gen-rt_start)
        tst.b   d3
        bmi.s   .he_neg
        jmp     $006062.w
.he_neg:
        jmp     $005ebe.w
.he_go:
        jmp     $005c34.w

; Entry from $5ca4: d0.w=top_y, d1.w=stride, d3=upper_rows, d4=masked_rows,
;                   d5=lower_rows, a3=sky_src, a4=mask_src, a5=mtn_src.
; Scratch: d2, d6, d7, a0, a1. Preserves d1, d3-d5, a3-a5 (updated on partial hit).
rt_hor_cache:
        move.b  d0,$0083d5.l            ; ALWAYS store true sky_h
        tst.b   RT_BASE+(rt_tb_on-rt_start)
        beq.w   .rhc_full
        moveq   #0,d2
        move.b  rt_tb_draw(pc),d2
        lea     RT_BASE+(rt_tb_hor_ymin-rt_start),a0
        moveq   #0,d7
        move.b  (a0,d2.w),d7            ; d7 = dirty_y (0..152)
        move.b  #152,(a0,d2.w)          ; reset for this frame's sprites

        ; Pack geometry key d6 = (top_y<<24) | (d3<<16) | (d4<<8) | d5
        move.b  d0,d6
        lsl.w   #8,d6
        move.b  d3,d6
        swap    d6
        move.b  d4,d6
        lsl.w   #8,d6
        move.b  d5,d6

        lsl.w   #3,d2
        lea     RT_BASE+(rt_tb_hor_key-rt_start),a0
        adda.w  d2,a0
        move.l  RT_BASE+(rt_hor_gen-rt_start),d2
        cmp.l   (a0),d2
        bne.s   .rhc_miss
        cmp.l   4(a0),d6
        bne.s   .rhc_miss

        ; Cache hit! Compute skip = dirty_y - top_y
        sub.w   d0,d7
        ble.s   .rhc_full               ; dirty_y <= top_y -> full redraw
        move.w  d3,d2
        add.w   d4,d2
        add.w   d5,d2                   ; d2 = tot_h = d3 + d4 + d5
        cmp.w   d2,d7
        blo.s   .rhc_partial
        ; 100% clean horizon -> compute $83d8 directly and skip all blits!
        add.w   d0,d2                   ; cur_grass_y = top_y + tot_h
        mulu.w  #160,d2
        addi.l  #$1e00,d2
        add.l   $00764c.w,d2
        move.l  d2,$0083d8.l
        rts

.rhc_partial:
        ; Redraw ONLY rows [dirty_y .. cur_grass_y-1] using exact $5c7c..$5ca0 advance
        add.w   d7,d0                   ; start screen row = top_y + skip (= dirty_y)
        move.w  d7,d2                   ; save skip
        mulu.w  d1,d7                   ; d7.l = skip * stride
        adda.l  d7,a3
        sub.w   d2,d3
        bcc.s   .rhc_full               ; skip <= d3 -> a4/a5 untouched
        neg.w   d3                      ; rem = skip - orig_d3
        move.w  d3,d7
        mulu.w  d1,d7                   ; d7.l = rem * stride
        adda.l  d7,a5
        lsr.l   #2,d7
        adda.l  d7,a4
        sub.w   d3,d4
        bcc.s   .rhc_clr3               ; rem <= d4
        neg.w   d4                      ; rem2 = rem - orig_d4
        sub.w   d4,d5                   ; d5 -= rem2 (> 0)
        clr.w   d4
.rhc_clr3:
        clr.w   d3
        jmp     $005caa.w

.rhc_miss:
        move.l  d2,(a0)+
        move.l  d6,(a0)
.rhc_full:
        jmp     $005caa.w

; ---------------------------------------------------------------------------
; Phase 2: Horizon Unmasked Copy ($5dc6)
; Entry: d0.w = row count, a1 = src, a0 = dst, d1.w = src modulo (stride - 160)
; Must return updated a0 (stored into $83d8 at $5d6c)!
; Uses 4-row HOG Blitter chunks (<= 0.32 ms) on plain 8 MHz STE only.
; ---------------------------------------------------------------------------
rt_horizon_copy:
        tst.w   d0
        ble.w   .hc_ret
        tst.w   RT_BASE+(rt_ste_blt-rt_start)
        beq.w   .hc_cpu

        ; Plain 8 MHz STE bottom-border Blitter copy: HOG (6-row <= 0.48 ms)
        movem.l d2-d3,-(sp)
        trap    #0
        tst.b   $fffffa1b.w             ; Timer B armed? Use interruptible CPU movem.l!
        beq.s   .hcb_sup
        move.w  #$0300,sr
        movem.l (sp)+,d2-d3
        bra.s   .hc_cpu
.hcb_sup:
        move.w  #2,BLT_SRC_XINC.w
        move.w  d1,d3
        addq.w  #2,d3
        move.w  d3,BLT_SRC_YINC.w
        move.w  #2,BLT_DST_XINC.w
        move.w  #2,BLT_DST_YINC.w
        move.l  #$ffffffff,BLT_ENDMASK1.w
        move.w  #$ffff,BLT_ENDMASK3.w
        move.b  #2,BLT_HOP.w            ; source only
        move.b  #3,BLT_OP.w             ; replace
        clr.b   BLT_SKEW.w
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a0,BLT_DST_ADDR.w
        move.w  d0,d2
.hcb_lp:
        moveq   #6,d3
        cmp.w   d3,d2
        bhs.s   .hcb_go
        move.w  d2,d3
.hcb_go:
        move.w  #80,BLT_X_COUNT.w
        move.w  d3,BLT_Y_COUNT.w
        move.b  #$c0,BLT_LINE_NUM.w
        sub.w   d3,d2
        bhi.s   .hcb_lp
.hcb_done:
        movea.l BLT_SRC_ADDR.w,a1
        movea.l BLT_DST_ADDR.w,a0
        move.w  #$0300,sr
        movem.l (sp)+,d2-d3
.hc_ret:
        rts

.hc_cpu:
        ; Fast movem.l copy (3x11 regs + 7 regs = 160 B/row, dbra loop)
        movem.l d2-d7/a2-a6,-(sp)
        subq.w  #1,d0
.hcc_lp:
        movem.l (a1)+,d2-d7/a2-a6       ; 11 regs = 44 B
        movem.l d2-d7/a2-a6,(a0)
        movem.l (a1)+,d2-d7/a2-a6       ; 44 B (88)
        movem.l d2-d7/a2-a6,44(a0)
        movem.l (a1)+,d2-d7/a2-a6       ; 44 B (132)
        movem.l d2-d7/a2-a6,88(a0)
        movem.l (a1)+,d2-d7/a2          ; 7 regs = 28 B (160)
        movem.l d2-d7/a2,132(a0)
        lea     160(a0),a0
        adda.w  d1,a1
        dbra    d0,.hcc_lp
        movem.l (sp)+,d2-d7/a2-a6
        rts

; ---------------------------------------------------------------------------
; Phase 2G: Horizon Masked Mountain Row ($5cce -> $5d5c)
; 10 word-pairs (320 px) with 32-bit all-sky / all-opaque fastpaths.
; ---------------------------------------------------------------------------
rt_horizon_masked:
        moveq   #9,d6
        moveq   #-1,d3
.hm_lp:
        move.l  (a4)+,d7
        cmp.l   d3,d7
        bne.s   .hm_mix
        move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
        lea     16(a5),a5
        dbra    d6,.hm_lp
        rts
.hm_mix:
        tst.l   d7
        bne.s   .hm_one
        move.l  (a5)+,(a0)+
        move.l  (a5)+,(a0)+
        move.l  (a5)+,(a0)+
        move.l  (a5)+,(a0)+
        lea     16(a1),a1
        dbra    d6,.hm_lp
        rts
.hm_one:
        move.w  d7,-(sp)
        swap    d7
        tst.w   d7
        beq.s   .hm_l_opq
        cmp.w   d3,d7
        beq.s   .hm_l_sky
        move.w  d7,d0
        swap    d7
        move.w  d0,d7
        move.l  (a1)+,d0
        and.l   d7,d0
        or.l    (a5)+,d0
        move.l  d0,(a0)+
        move.l  (a1)+,d0
        and.l   d7,d0
        or.l    (a5)+,d0
        move.l  d0,(a0)+
        bra.s   .hm_right
.hm_l_opq:
        move.l  (a5)+,(a0)+
        move.l  (a5)+,(a0)+
        addq.w  #8,a1
        bra.s   .hm_right
.hm_l_sky:
        move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
        addq.w  #8,a5
.hm_right:
        move.w  (sp)+,d7
        beq.s   .hm_r_opq
        cmp.w   d3,d7
        beq.s   .hm_r_sky
        move.w  d7,d0
        swap    d7
        move.w  d0,d7
        move.l  (a1)+,d0
        and.l   d7,d0
        or.l    (a5)+,d0
        move.l  d0,(a0)+
        move.l  (a1)+,d0
        and.l   d7,d0
        or.l    (a5)+,d0
        move.l  d0,(a0)+
        dbra    d6,.hm_lp
        rts
.hm_r_opq:
        move.l  (a5)+,(a0)+
        move.l  (a5)+,(a0)+
        addq.w  #8,a1
        dbra    d6,.hm_lp
        rts
.hm_r_sky:
        move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
        addq.w  #8,a5
        dbra    d6,.hm_lp
        rts

; ---------------------------------------------------------------------------
; Phase 2G: 4-Color Specialized HUD Glyph Loops ($1dc6 -> jmp $1c1c)
; Uses move.b d4,6(a2) (d4=0) instead of dummy-read clr.b 6(a2).
; Exact pixel match: p0=(dith&mask)|(b8?g:0), p1=mask|(b9?g:0), p2=g, p3=0
; ---------------------------------------------------------------------------
rt_hud_glyph:
        movem.l d3-d4,-(sp)
        moveq   #0,d4
        move.w  $00787c.l,d0
        lsr.w   #8,d0
        andi.w  #3,d0
        moveq   #3,d3                   ; 4 pairs = 8 rows
        add.w   d0,d0
        move.w  .hg_jt(pc,d0.w),d0
        jmp     .hg_jt(pc,d0.w)
.hg_jt:
        dc.w    .hg_00-.hg_jt
        dc.w    .hg_01-.hg_jt
        dc.w    .hg_10-.hg_jt
        dc.w    .hg_11-.hg_jt

.hg_00:
        move.b  (a1)+,d1
        move.b  (a1)+,d2
        move.b  #$aa,d0
        and.b   d1,d0
        move.b  d0,(a2)
        move.b  d1,2(a2)
        move.b  d2,4(a2)
        move.b  d4,6(a2)
        lea     160(a2),a2
        move.b  (a1)+,d1
        move.b  (a1)+,d2
        move.b  #$55,d0
        and.b   d1,d0
        move.b  d0,(a2)
        move.b  d1,2(a2)
        move.b  d2,4(a2)
        move.b  d4,6(a2)
        lea     160(a2),a2
        dbra    d3,.hg_00
        movem.l (sp)+,d3-d4
        jmp     $001c1c.w

.hg_01:
        move.b  (a1)+,d1
        move.b  (a1)+,d2
        move.b  #$aa,d0
        and.b   d1,d0
        or.b    d2,d0
        move.b  d0,(a2)
        move.b  d1,2(a2)
        move.b  d2,4(a2)
        move.b  d4,6(a2)
        lea     160(a2),a2
        move.b  (a1)+,d1
        move.b  (a1)+,d2
        move.b  #$55,d0
        and.b   d1,d0
        or.b    d2,d0
        move.b  d0,(a2)
        move.b  d1,2(a2)
        move.b  d2,4(a2)
        move.b  d4,6(a2)
        lea     160(a2),a2
        dbra    d3,.hg_01
        movem.l (sp)+,d3-d4
        jmp     $001c1c.w

.hg_10:
        move.b  (a1)+,d1
        move.b  (a1)+,d2
        move.b  #$aa,d0
        and.b   d1,d0
        move.b  d0,(a2)
        or.b    d2,d1
        move.b  d1,2(a2)
        move.b  d2,4(a2)
        move.b  d4,6(a2)
        lea     160(a2),a2
        move.b  (a1)+,d1
        move.b  (a1)+,d2
        move.b  #$55,d0
        and.b   d1,d0
        move.b  d0,(a2)
        or.b    d2,d1
        move.b  d1,2(a2)
        move.b  d2,4(a2)
        move.b  d4,6(a2)
        lea     160(a2),a2
        dbra    d3,.hg_10
        movem.l (sp)+,d3-d4
        jmp     $001c1c.w

.hg_11:
        move.b  (a1)+,d1
        move.b  (a1)+,d2
        move.b  #$aa,d0
        and.b   d1,d0
        or.b    d2,d0
        move.b  d0,(a2)
        or.b    d2,d1
        move.b  d1,2(a2)
        move.b  d2,4(a2)
        move.b  d4,6(a2)
        lea     160(a2),a2
        move.b  (a1)+,d1
        move.b  (a1)+,d2
        move.b  #$55,d0
        and.b   d1,d0
        or.b    d2,d0
        move.b  d0,(a2)
        or.b    d2,d1
        move.b  d1,2(a2)
        move.b  d2,4(a2)
        move.b  d4,6(a2)
        lea     160(a2),a2
        dbra    d3,.hg_11
        movem.l (sp)+,d3-d4
        jmp     $001c1c.w

; ---------------------------------------------------------------------------
; rt_cflush_sup: Cookie-free 68020/030/040/060 I+D cache flush (Supervisor)
; ---------------------------------------------------------------------------
rt_cflush_sup:
        movem.l d0-d1/a0-a3,-(sp)
        movea.l sp,a2
        movea.l $10.w,a1
        movea.l $2c.w,a3
        lea     .cf_trap(pc),a0
        move.l  a0,$10.w
        move.l  a0,$2c.w
        moveq   #0,d1
        dc.w    $4e7a,$0002             ; movec cacr,d0
        moveq   #1,d1
        dc.w    $f4f8                   ; cpusha bc
        bra.s   .cf_done
.cf_trap:
        movea.l a2,sp
        tst.w   d1
        beq.s   .cf_done
        ori.w   #$0808,d0
        dc.w    $4e7b,$0002             ; movec d0,cacr
.cf_done:
        move.l  a1,$10.w
        move.l  a3,$2c.w
        movem.l (sp)+,d0-d1/a0-a3
        rts

; Resident hook at $00172c (runs right after HANGON.GAM sends its IKBD init commands,
; before $1734 enables IERB bit 6): drain stale IKBD/MIDI bytes so GPIP4 /IRQ releases.
rt_acia_clean:
        moveq   #31,d0
.rac_l: move.b  $fffffc00.w,d1
        andi.b  #$a1,d1                 ; IRQ | OVRN | RDRF
        beq.s   .rac_ok
        move.b  $fffffc02.w,d1
        dbra    d0,.rac_l
.rac_ok:
        btst    #7,$fffffc04.w
        beq.s   .rac_m
        move.b  $fffffc06.w,d1
.rac_m: move.b  #$bf,$fffffa11.w        ; clear MFP ACIA ISRB bit 6
        bset    #6,$fffffa15.l          ; original $172c instruction
        rts

rt_init_ssp:
        lea     GAME_SSP,sp
        lea     $0900.w,a0
        move.l  a0,usp
        jmp     $0014a2.w

; ---------------------------------------------------------------------------
; Resident runtime variables (relocated inside RT_BASE)
; ---------------------------------------------------------------------------
        even
rt_vdo:             dc.l    0
rt_mch:             dc.l    0
rt_cpu:             dc.l    0
rt_phystop:         dc.l    0
rt_gam_src:         dc.l    0
rt_dat_src:         dc.l    0
rt_dat_len:         dc.l    0
rt_rival_ptrtbl:    dc.l    0
rt_has_blt:         dc.w    0
rt_ste_blt:         dc.w    0
rt_has_dma:         dc.w    0
rt_is_2mb:          dc.w    0
rt_steer_rem:       dc.w    0
rt_skid_rem:        dc.w    0
rt_rival_rem:       dc.w    0
rt_recen_rem:       dc.w    0
rt_spr_fmt:         dc.w    0
rt_spr_orig_w:      dc.w    0
rt_spr_clip_start:  dc.w    0
rt_spr_clip_skip:   dc.w    0
rt_spr_pcols:       dc.w    0
rt_spr_vis10:       dc.w    0
rt_spr_ytop:        dc.w    0
rt_spr_skew:        dc.w    0
rt_rival_zmask:     dc.l    0
rt_tb_addrs:        dc.l    SCREEN_DISP,SCREEN_DRAW,SCREEN_BUF3
rt_tb_hw13:         dc.w    $0f00,$0f80,$0e40
rt_tb_on:           dc.b    0
rt_tb_hw:           dc.b    0
rt_tb_latched:      dc.b    0
rt_tb_ready:        dc.b    $ff
rt_tb_draw:         dc.b    1
rt_tc_odd:          dc.b    0
rt_has_s3:          dc.b    0
rt_hud_sp_mask:     dc.b    0
rt_hud_tm_mask:     dc.b    0
rt_hud_1buf:        dc.b    0
rt_tb_rect_cnt:     dc.b    0,0,0
rt_tb_full_dirty:   dc.b    1,1,1
rt_tb_sky_dirty:    dc.b    1,1,1
rt_tb_prev_sky:     dc.b    0,0,0
rt_tb_prev_grassy:  dc.b    152,152,152
rt_tb_hor_ymin:     dc.b    0,0,0
        even
rt_hor_gen:         dc.l    1                       ; bumped on $82b6!=0 curve scroll & $5ade stage load
rt_tb_hor_key:      ds.l    6                       ; 3 buffers x [prev_gen.l, prev_geom.l] (24 B)
rt_hud_sp_cache:    ds.b    12                      ; 3 buffers x [col, d0, d1, d2]
rt_hud_sc_cache:    ds.b    24                      ; 3 buffers x 8 SCORE chars
rt_hud_tmp:         ds.b    16                      ; scratch diff-emitted HUD string
        even
rt_rival_origw:     ds.b    RIVAL_NTBL*RIVAL_NSCALES
        even
rt_end:

        ifd     ARCADE_2MB
; ---------------------------------------------------------------------------
; 2 MB+ Arcade Edition Relocatable Extension Runtime (RT_2MB_EXT = $1f4000)
; Includes real Sega Arcade Music (YM2151 + SegaPCM 5-ch Mono / 6-ch Stereo)
; ---------------------------------------------------------------------------
CH_SAMP_PTR     equ     0
CH_SAMP_LEN     equ     4
CH_LOOP_PTR     equ     8
CH_LOOP_LEN     equ     12
CH_POS_INT      equ     16
CH_POS_FRAC     equ     18
CH_STEP_INT     equ     20
CH_STEP_FRAC    equ     22
CH_BASE_TIER    equ     24
CH_CUR_TIER     equ     25
CH_ACTIVE       equ     26
CH_INST         equ     27
CH_TRK_PTR      equ     28
CH_TRK_LOOP     equ     32
CH_TRK_REM      equ     36
CH_VOL_CUR      equ     38
CH_DECAY        equ     40
CH_SUST         equ     42
CH_SIZE         equ     48

DMA_CTRL        equ     $ffff8901
DMA_START_HI    equ     $ffff8903
DMA_START_MID   equ     $ffff8905
DMA_START_LO    equ     $ffff8907
DMA_CNT_HI      equ     $ffff8909
DMA_CNT_MID     equ     $ffff890b
DMA_CNT_LO      equ     $ffff890d
DMA_END_HI      equ     $ffff890f
DMA_END_MID     equ     $ffff8911
DMA_END_LO      equ     $ffff8913
DMA_MODE        equ     $ffff8921
MW_DATA         equ     $ffff8922
MW_MASK         equ     $ffff8924

MONO6K_SLOT_B   equ     64              ; even! 8 x 64 = 512 B (97.78 slots/s @ 6,258 Hz)
MONO6K_RING_B   equ     512
FAL6K_SLOT_B    equ     128             ; Falcon CLK_12K 2x dup! 8 x 128 = 1,024 B
FAL6K_RING_B    equ     1024
MONO_SLOT_B     equ     126             ; even! 8 x 126 = 1,008 B (99.34 slots/s @ 12,517 Hz)
MONO_RING_B     equ     1008
STEREO_SLOT_B   equ     250             ; 125 stereo frames! 8 x 250 = 2,000 B (100.14 slots/s)
STEREO_RING_B   equ     2000

        even
rt2_start:
rt2_aud_mode:       dc.b    0           ; +0 (0=YM2149 off, 1=6kHz Mono, 2=12kHz Mono, 3=12kHz Stereo)
rt2_stereo_mode:    dc.b    0           ; +1 (0=Mono, 1=7ch Warm Stereo)
rt2_aud_running:    dc.w    0           ; +2
rt2_aud_busy:       dc.b    0           ; +4
rt2_sfx_prio:       dc.b    0           ; +5
rt2_cur_song:       dc.w    -1          ; +6
rt2_dma_wr_slot:    dc.w    0           ; +8
rt2_song_speed:     dc.w    0           ; +10
rt2_tick_acc:       dc.w    0           ; +12
rt2_pending_sfx:    dc.w    -1          ; +14 (User-mode lock-free trigger slot)
rt2_num_songs:      dc.w    0           ; +16
rt2_ext_ok:         dc.w    0           ; +18
rt2_last_pass:      dc.l    0           ; +20
rt2_last_skid:      dc.l    0           ; +24
rt2_sfx_plays:      dc.l    0           ; +28
rt2_songs_started:  dc.l    0           ; +32
rt2_dma_ticks:      dc.l    0           ; +36
rt2_last_reb:       dc.l    0           ; +40
rt2_inst_tbl_ptr:   dc.l    0           ; +44
rt2_drum_tbl_ptr:   dc.l    0           ; +48
rt2_song_tbl_ptr:   dc.l    0           ; +52
rt2_step_tbl_ptr:   dc.l    0           ; +56
rt2_ext_bg_tbl:     ds.l    17          ; BG 0..16
rt2_ext_sky_tbl:    ds.l    24          ; SKY 0..23
rt2_ext_spr_tbl:    ds.l    47          ; SPR 0..46
rt2_crash_tbl:      ds.b    8*8         ; 8 x [x.w, y.w, ptr.l]
rt2_pcm_tbl:        ds.b    12*12       ; up to 12 slots: CRASH, ENGINE, SKID, START_HI, START_LO, PASS, CHECKPOINT, CHEER, NITRO
rt2_inst_tier_ptr:  ds.l    8*6         ; 48 ptrs to boot-expanded FM waveforms in FM_TIERS_BASE
rt2_ch_tbl:         ds.b    7*CH_SIZE   ; 336 B (Ch 0..3 FM, Ch 4 Drums, Ch 5 SFX, Ch 6 Engine)
rt2_mix_center:     ds.b    128         ; even-aligned center bus for Stereo mode
rt2_dma_ring:       ds.b    2048        ; even-aligned DMA ring (1008 B mono / 2000 B stereo)
rt2_slot_alias:     dc.b    0,7,15,20,21
rt2_tier_scales:    dc.b    15,24,33,42,52,64
rt2_fm_expanded:    dc.b    0
rt2_a_prev:         dc.b    0
        even
rt2_last_chk:       dc.l    0
rt2_last_nitro:     dc.l    0
rt2_last_song:      dc.w    0
rt2_turbo_prev:     dc.b    0
rt2_has_jagpad:     dc.b    0
rt2_jp_joy:         dc.b    0
rt2_jp_pause:       dc.b    0
rt2_jp_opt:         dc.b    0
rt2_paused:         dc.b    0
        even

; rt2_init_pre: relocate SH2L + SH2H tables & install arcade bikes BEFORE rt_build_preshifts
rt2_init_pre:
        movem.l d0-d7/a0-a6,-(sp)
        clr.w   RT_2MB_EXT+(rt2_ext_ok-rt2_start)
        lea     SHOEXT_LO_BASE,a4
        cmpi.l  #'SH2L',(a4)
        bne.w   .ip_done
        lea     SHOEXT_HI_BASE,a5
        cmpi.l  #'SH2H',(a5)
        bne.w   .ip_done
        move.w  #1,RT_2MB_EXT+(rt2_ext_ok-rt2_start)

        ; 1. Relocate PCM SFX directory (up to 12 balanced samples)
        move.l  $08(a4),d0              ; pcm_dir_off
        lea     (a4,d0.l),a0
        move.w  (a0)+,d7                ; count.w
        beq.s   .ip_pcm_done
        cmpi.w  #12,d7
        bls.s   .ip_pcm_cnt
        moveq   #12,d7
.ip_pcm_cnt:
        subq.w  #1,d7
        move.l  $0c(a4),d5              ; pcm_dat_off
        add.l   #SHOEXT_LO_BASE,d5      ; abs base of pcm_dat
        lea     RT_2MB_EXT+(rt2_pcm_tbl-rt2_start),a1
.ip_pcm:
        move.l  (a0)+,d0                ; rel offset
        move.l  (a0)+,d1                ; len bytes
        move.w  (a0)+,d2                ; loop flag
        addq.l  #2,a0                   ; pad
        add.l   d5,d0                   ; abs start
        move.l  d0,(a1)+
        add.l   d1,d0                   ; abs end
        move.l  d0,(a1)+
        move.w  d2,(a1)+
        clr.w   (a1)+
        dbra    d7,.ip_pcm
.ip_pcm_done:

        ; 2. Relocate horizons table BG 0..8 (from $8cac) + BG 9..16 (from SH2L)
        lea     $008cac.l,a0
        lea     RT_2MB_EXT+(rt2_ext_bg_tbl-rt2_start),a1
        moveq   #8,d7
.ip_bg0:
        move.l  (a0)+,(a1)+
        dbra    d7,.ip_bg0
        move.l  $10(a4),d0              ; hor_tbl_off
        lea     (a4,d0.l),a0
        moveq   #7,d7
.ip_bg1:
        move.l  (a0)+,d1
        add.l   #SHOEXT_LO_BASE,d1
        move.l  d1,(a1)+
        dbra    d7,.ip_bg1

        ; 3. Relocate sky gradient table SKY 0..9 (from $9a1c) + SKY 10..23 (from SH2L)
        lea     $009a1c.l,a0
        lea     RT_2MB_EXT+(rt2_ext_sky_tbl-rt2_start),a1
        moveq   #9,d7
.ip_sk0:
        move.l  (a0)+,(a1)+
        dbra    d7,.ip_sk0
        move.l  $14(a4),d0              ; sky_tbl_off
        lea     (a4,d0.l),a0
        moveq   #13,d7
.ip_sk1:
        move.l  (a0)+,d1
        add.l   #SHOEXT_LO_BASE,d1
        move.l  d1,(a1)+
        dbra    d7,.ip_sk1

        ; 4. Relocate roadside sprite table SPR 0..31 (from $8d10) + 20 new from SH2H
        lea     $008d10.l,a0
        lea     RT_2MB_EXT+(rt2_ext_spr_tbl-rt2_start),a1
        moveq   #31,d7
.ip_sp0:
        move.l  (a0)+,(a1)+
        dbra    d7,.ip_sp0
        moveq   #14,d7
.ip_spz:
        move.l  #$00008e84,(a1)+        ; init 32..46 to dummy sentinel
        dbra    d7,.ip_spz
        move.w  4(a5),d7                ; SH2H count (20)
        lea     8(a5),a0
        lea     RT_2MB_EXT+(rt2_ext_spr_tbl-rt2_start),a1
        subq.w  #1,d7
.ip_sp1:
        move.w  (a0)+,d0                ; slot_id
        addq.l  #2,a0                   ; pad
        move.l  (a0)+,d1                ; rel off
        cmpi.w  #46,d0
        bhi.s   .ip_spn
        add.l   #SHOEXT_HI_BASE,d1
        lsl.w   #2,d0
        move.l  d1,(a1,d0.w)
.ip_spn:
        dbra    d7,.ip_sp1

        ; 5. Install arcade Player Bike (7 poses -> $01ba68, exact symmetric 8-px X)
        move.l  $18(a4),d0              ; ply_tbl_off
        lea     (a4,d0.l),a0
        lea     $01ba68.l,a1
        moveq   #6,d7
.ip_ply:
        move.w  (a0)+,(a1)+
        move.w  (a0)+,(a1)+
        move.l  (a0)+,d1
        add.l   #SHOEXT_LO_BASE,d1
        move.l  d1,(a1)+
        dbra    d7,.ip_ply

        ; 5b. Relocate 8-frame arcade Crash/Tumble table -> rt2_crash_tbl
        move.l  $1c(a4),d0              ; cr_tbl_off
        lea     (a4,d0.l),a0
        lea     RT_2MB_EXT+(rt2_crash_tbl-rt2_start),a1
        moveq   #7,d7
.ip_cr:
        move.w  (a0)+,(a1)+
        move.w  (a0)+,(a1)+
        move.l  (a0)+,d1
        add.l   #SHOEXT_LO_BASE,d1
        move.l  d1,(a1)+
        dbra    d7,.ip_cr

        ; 6. Install arcade Rival Bikes (center $1bb80 + 4 liveries x ST/LN -> $89cc[0..7])
        move.l  $20(a4),d0              ; r1_tbl_off (25 x u32)
        lea     (a4,d0.l),a0
        lea     $01bb80.l,a1
        moveq   #24,d7
.ip_r1:
        move.l  (a0)+,d1
        add.l   #SHOEXT_LO_BASE,d1
        move.l  d1,(a1)+
        dbra    d7,.ip_r1

        move.l  $24(a4),d0              ; r8_tbl_off (8 x 25 x u32)
        lea     (a4,d0.l),a0
        lea     $0089cc.l,a2
        moveq   #7,d6
.ip_r8t:
        movea.l (a2)+,a1
        moveq   #24,d7
.ip_r8s:
        move.l  (a0)+,d1
        add.l   #SHOEXT_LO_BASE,d1
        move.l  d1,(a1)+
        dbra    d7,.ip_r8s
        dbra    d6,.ip_r8t
.ip_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; rt2_init_post: convert 20 new roadside sprites, patch hooks & start Sega arcade audio
rt2_init_post:
        movem.l d0-d7/a0-a6,-(sp)
        tst.w   RT_2MB_EXT+(rt2_ext_ok-rt2_start)
        beq.w   .ipo_done

        ; 1. Convert all 20 SH2H roadside sprite chunks in-place to bit-15 hybrid format
        lea     SHOEXT_HI_BASE,a4
        move.w  4(a4),d6                ; count (20)
        lea     8(a4),a4
        subq.w  #1,d6
.ipo_sc:
        addq.l  #4,a4
        move.l  (a4)+,d0
        add.l   #SHOEXT_HI_BASE,d0
        movea.l d0,a3
        moveq   #24,d7
.ipo_ss:
        move.w  d7,d0
        lsl.w   #2,d0
        movea.l a3,a0
        adda.l  (a3,d0.w),a0
        tst.w   (a0)
        bmi.s   .ipo_sn
        jsr     RT_BASE+(rt_convert_sprite_inplace-rt_start)
.ipo_sn:
        dbra    d7,.ipo_ss
        dbra    d6,.ipo_sc

        ; 1b. Convert all 8 arcade Crash/Tumble sprites in-place to bit-15 hybrid format
        lea     RT_2MB_EXT+(rt2_crash_tbl-rt2_start),a3
        moveq   #7,d7
.ipo_cr:
        movea.l 4(a3),a0
        tst.w   (a0)
        bmi.s   .ipo_crn
        jsr     RT_BASE+(rt_convert_sprite_inplace-rt_start)
.ipo_crn:
        addq.l  #8,a3
        dbra    d7,.ipo_cr

        ; 2. Patch sky table pointer ($0059b4 = addi.l #$9a1c,d0 -> imm32 at $0059b6!)
        move.l  #RT_2MB_EXT+(rt2_ext_sky_tbl-rt2_start),$0059b6.w

        ; 3. Patch horizon BG lookup ($0059e4..$0059eb = 8 B)
        move.w  #$4eb9,$0059e4.w
        move.l  #RT_2MB_EXT+(rt2_get_bg_a1-rt2_start),$0059e6.w
        move.w  #$4e71,$0059ea.w

        ; 4. Patch stage sprite slot loader ($002ae0 = lea $8d10(pc),a2 -> jmp rt2_stage_sprites)
        move.w  #$4ef9,$002ae0.w
        move.l  #RT_2MB_EXT+(rt2_stage_sprites-rt2_start),$002ae2.w

        ; 5. NOP old ST wheel/brake overlays & disable old boost exhaust over arcade player bike
        lea     $0032e8.w,a0
        move.l  #$4e714e71,(a0)+
        move.l  #$4e714e71,(a0)+
        move.w  #$4e71,(a0)+
        lea     $0032fa.w,a0
        move.l  #$4e714e71,(a0)+
        move.l  #$4e714e71,(a0)+
        move.w  #$4e71,(a0)+
        move.w  #$4e75,$00339a.w

        ; 5b. Hook 8-frame arcade Crash/Tumble animation ($0034a6..$0034ad -> $0034be)
        move.w  #$4eb9,$0034a6.w
        move.l  #RT_2MB_EXT+(rt2_get_crash_spr-rt2_start),$0034a8.w
        move.w  #$6010,$0034ac.w

        ; 6. Hook Music trigger ($001fe0), VBL tail ($001acc), SFX ($00201a) & YM vol ($00224a)
        move.w  #$4ef9,$001fe0.w
        move.l  #RT_2MB_EXT+(rt2_music_hook-rt2_start),$001fe2.w
        move.w  #$4ef9,$001acc.w
        move.l  #RT_2MB_EXT+(rt2_vbl_tail-rt2_start),$001ace.w
        move.w  #$4ef9,$00201a.w
        move.l  #RT_2MB_EXT+(rt2_sfx_hook-rt2_start),$00201c.w
        move.w  #$4ef9,$00224a.w
        move.l  #RT_2MB_EXT+(rt2_ym_vol_hook-rt2_start),$00224c.w

        ; 6b. Hook Music Select screen for live [A] audio quality toggle
        ; Move "NITRO SELECTS - SPACE FOR NO MUSIC" from row 23 (y=184) -> y=179
        move.b  #$1f,$007398.w
        move.b  #$b3,$00739a.w
        move.w  #$4eb9,$000e64.w
        move.l  #RT_2MB_EXT+(rt2_mussel_init-rt2_start),$000e66.w
        move.w  #$4e71,$000e6a.w
        move.w  #$4eb9,$000ea6.w
        move.l  #RT_2MB_EXT+(rt2_mussel_poll1-rt2_start),$000ea8.w
        move.w  #$4e71,$000eac.w
        move.w  #$4eb9,$000ebc.w
        move.l  #RT_2MB_EXT+(rt2_mussel_poll2-rt2_start),$000ebe.w

        ; 6c. Hook JagPad input merge ($0027ea) & in-race [P]/[A]/PAUSE/OPTION ($0026dc)
        move.w  #$4eb9,$0027ea.w
        move.l  #RT_2MB_EXT+(rt2_jagpad_in-rt2_start),$0027ec.w
        move.w  #$4ef9,$0026dc.w
        move.l  #RT_2MB_EXT+(rt2_inrace_keys-rt2_start),$0026de.w

        ; 7. Clear diagnostic/input state, probe JagPad (STE/MegaSTE/Falcon only), start audio
        clr.b   RT_2MB_EXT+(rt2_fm_expanded-rt2_start)
        clr.b   RT_2MB_EXT+(rt2_a_prev-rt2_start)
        clr.b   RT_2MB_EXT+(rt2_sfx_prio-rt2_start)
        move.l  #-100,RT_2MB_EXT+(rt2_last_pass-rt2_start)
        move.l  #-100,RT_2MB_EXT+(rt2_last_skid-rt2_start)
        clr.l   RT_2MB_EXT+(rt2_last_reb-rt2_start)
        move.l  #-100,RT_2MB_EXT+(rt2_last_chk-rt2_start)
        move.l  #-100,RT_2MB_EXT+(rt2_last_nitro-rt2_start)
        clr.w   RT_2MB_EXT+(rt2_last_song-rt2_start)
        clr.b   RT_2MB_EXT+(rt2_turbo_prev-rt2_start)
        clr.b   RT_2MB_EXT+(rt2_has_jagpad-rt2_start)
        clr.b   RT_2MB_EXT+(rt2_jp_joy-rt2_start)
        clr.b   RT_2MB_EXT+(rt2_jp_pause-rt2_start)
        clr.b   RT_2MB_EXT+(rt2_jp_opt-rt2_start)
        clr.b   RT_2MB_EXT+(rt2_paused-rt2_start)
        clr.l   RT_2MB_EXT+(rt2_sfx_plays-rt2_start)
        clr.l   RT_2MB_EXT+(rt2_songs_started-rt2_start)
        clr.l   RT_2MB_EXT+(rt2_dma_ticks-rt2_start)
        move.w  #-1,RT_2MB_EXT+(rt2_pending_sfx-rt2_start)

        ; Probe enhanced joystick port ($ffff9200) ONLY on STE / Mega STE / Falcon
        move.l  RT_BASE+(rt_mch-rt_start),d0
        cmpi.l  #$00010000,d0
        beq.s   .ipo_jp_try
        cmpi.l  #$00010010,d0
        beq.s   .ipo_jp_try
        cmpi.l  #$00030000,d0
        bne.s   .ipo_jp_done
.ipo_jp_try:
        movea.l $8.w,a1
        lea     .ipo_jp_berr(pc),a0
        move.l  a0,$8.w
        movea.l sp,a2
        tst.w   $ffff9200.w
        move.b  #1,RT_2MB_EXT+(rt2_has_jagpad-rt2_start)
.ipo_jp_berr:
        movea.l a2,sp
        move.l  a1,$8.w
.ipo_jp_done:
        bsr.w   rt2_audio_init
.ipo_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; Graphics helpers (horizon, crash, stage sprites)
; ---------------------------------------------------------------------------
rt2_get_bg_a1:
        cmpi.w  #16*4,d0
        bls.s   .gb_ok
        moveq   #0,d0
.gb_ok:
        lea     rt2_ext_bg_tbl(pc),a1
        movea.l (a1,d0.w),a1
        rts

rt2_get_crash_spr:
        divu.w  #50,d0
        andi.w  #7,d0
        lsl.w   #3,d0
        lea     rt2_crash_tbl(pc),a0
        move.w  (a0,d0.w),d1
        movea.l 4(a0,d0.w),a0
        rts

rt2_stage_sprites:
        movem.l d2-d4/a3-a4,-(sp)
        lea     $008d10.l,a2
        lea     rt2_ext_spr_tbl(pc),a3
.ss_lp:
        moveq   #0,d0
        moveq   #0,d1
        move.b  (a0)+,d0
        bmi.s   .ss_done
        move.b  (a0)+,d1
        cmpi.w  #4,d0
        bhi.s   .ss_lp
        cmpi.w  #46,d1
        bls.s   .ss_idok
        moveq   #4,d1
.ss_idok:
        move.w  d1,d2
        lsl.w   #2,d2
        move.l  (a3,d2.w),d2
        lea     rt2_slot_alias(pc),a4
        moveq   #0,d3
        move.b  (a4,d0.w),d3
        move.w  d3,d4
        lsl.w   #2,d4
        move.l  d2,(a2,d4.w)
        cmpi.l  #$00008e84,d2
        bne.s   .ss_act
        move.b  #$ff,0(a1,d0.w)
        bra.s   .ss_lp
.ss_act:
        move.b  d3,0(a1,d0.w)
        bra.s   .ss_lp
.ss_done:
        move.l  a0,$0085ca.l
        movem.l (sp)+,d2-d4/a3-a4
        rts

; ---------------------------------------------------------------------------
; LMC1992 Microwire helper (bus-error safe, >=60 us delay for Mega STE cache)
; ---------------------------------------------------------------------------
rt2_mw_write:
        movem.l d1/a0-a2,-(sp)
        movea.l $8.w,a1
        lea     .mw_berr(pc),a0
        move.l  a0,$8.w
        movea.l sp,a2
        move.w  #$07ff,MW_MASK.w
        move.w  d0,MW_DATA.w
        move.w  #128,d1
.mw_dly:
        nop
        dbra    d1,.mw_dly
        move.w  #512,d1
.mw_wait:
        cmpi.w  #$07ff,MW_MASK.w
        beq.s   .mw_done
        dbra    d1,.mw_wait
.mw_berr:
        movea.l a2,sp
.mw_done:
        move.l  a1,$8.w
        movem.l (sp)+,d1/a0-a2
        rts

; ---------------------------------------------------------------------------
; rt2_audio_init: boot-expand 8 FM x 6 tiers -> $0ce000 & start DMA ring
; ---------------------------------------------------------------------------
rt2_audio_init:
        movem.l d0-d7/a0-a6,-(sp)
        clr.w   RT_2MB_EXT+(rt2_aud_running-rt2_start)
        move.w  #-1,RT_2MB_EXT+(rt2_cur_song-rt2_start)
        clr.b   RT_2MB_EXT+(rt2_aud_busy-rt2_start)
        clr.w   RT_2MB_EXT+(rt2_song_speed-rt2_start)
        clr.w   RT_2MB_EXT+(rt2_tick_acc-rt2_start)
        clr.w   RT_2MB_EXT+(rt2_num_songs-rt2_start)

        lea     RT_2MB_EXT+(rt2_ch_tbl-rt2_start),a0
        moveq   #(7*CH_SIZE/4)-1,d0
.ai_zch:
        clr.l   (a0)+
        dbra    d0,.ai_zch

        tst.b   RT_2MB_EXT+(rt2_aud_mode-rt2_start)
        beq.w   .ai_done
        tst.w   RT_BASE+(rt_has_dma-rt_start)
        beq.w   .ai_done
        cmpi.l  #'SHAM',SHOMUS_BASE
        bne.w   .ai_done

        ; Cache 'SHAM' table pointers
        lea     SHOMUS_BASE,a4
        move.w  $0a(a4),RT_2MB_EXT+(rt2_num_songs-rt2_start)
        move.l  $10(a4),d0
        add.l   #SHOMUS_BASE,d0
        move.l  d0,RT_2MB_EXT+(rt2_inst_tbl_ptr-rt2_start)
        move.l  $14(a4),d0
        add.l   #SHOMUS_BASE,d0
        move.l  d0,RT_2MB_EXT+(rt2_drum_tbl_ptr-rt2_start)
        move.l  $18(a4),d0
        add.l   #SHOMUS_BASE,d0
        move.l  d0,RT_2MB_EXT+(rt2_song_tbl_ptr-rt2_start)
        move.l  $1c(a4),d0
        add.l   #SHOMUS_BASE,d0
        move.l  d0,RT_2MB_EXT+(rt2_step_tbl_ptr-rt2_start)

        ; Set rt2_stereo_mode strictly from rt2_aud_mode (3=Stereo, 1/2=Mono)
        clr.b   RT_2MB_EXT+(rt2_stereo_mode-rt2_start)
        cmpi.b  #3,RT_2MB_EXT+(rt2_aud_mode-rt2_start)
        bne.s   .ai_mode_ok
        move.b  #1,RT_2MB_EXT+(rt2_stereo_mode-rt2_start)
        ; Check Mega STE 16 MHz bit (bit 1 of $ff8e21; bit 0 is cache)
        cmpi.l  #$00010010,RT_BASE+(rt_mch-rt_start)
        bne.s   .ai_mode_ok
        btst.b  #1,$ffff8e21.w
        bne.s   .ai_mode_ok
        clr.b   RT_2MB_EXT+(rt2_stereo_mode-rt2_start)
        move.b  #1,RT_2MB_EXT+(rt2_aud_mode-rt2_start)
.ai_mode_ok:

        ; Expand 8 FM instruments x 6 amplitude tiers (73,728 B) -> FM_TIERS_BASE ($0ce000)
        tst.b   RT_2MB_EXT+(rt2_fm_expanded-rt2_start)
        bne.s   .ai_fm_ok
        movea.l RT_2MB_EXT+(rt2_inst_tbl_ptr-rt2_start),a2
        lea     FM_TIERS_BASE,a3
        lea     RT_2MB_EXT+(rt2_inst_tier_ptr-rt2_start),a5
        moveq   #7,d7                   ; 8 instruments
.ai_ilp:
        move.l  (a2),d0                 ; src_off
        add.l   #SHOMUS_BASE,d0
        movea.l d0,a6                   ; src wave (1,536 B)
        lea     rt2_tier_scales(pc),a1
        moveq   #5,d6                   ; 6 tiers (0..5)
.ai_tlp:
        move.l  a3,(a5)+                ; record rt2_inst_tier_ptr[inst*6 + tier]
        moveq   #0,d3
        move.b  (a1)+,d3                ; scale (15..64)
        movea.l a6,a0
        move.w  #1535,d4
.ai_slp:
        move.b  (a0)+,d0
        ext.w   d0
        muls.w  d3,d0
        asr.w   #6,d0
        move.b  d0,(a3)+
        dbra    d4,.ai_slp
        dbra    d6,.ai_tlp
        lea     12(a2),a2               ; next inst_tbl entry
        dbra    d7,.ai_ilp
        move.b  #1,RT_2MB_EXT+(rt2_fm_expanded-rt2_start)
.ai_fm_ok:

        ; Clear 2,048 B DMA ring buffer
        lea     RT_2MB_EXT+(rt2_dma_ring-rt2_start),a0
        move.w  #511,d0
.ai_cr:
        clr.l   (a0)+
        dbra    d0,.ai_cr

        ; LMC1992 Microwire init (0 dB Master/L/R, Mix = DMA + YM2149 PSG)
        ; Skip on TT030 ($0002xxxx) & Falcon 030 ($0003xxxx)
        cmpi.l  #$00020000,RT_BASE+(rt_vdo-rt_start)
        bhs.s   .ai_nomw
        move.w  #$04e8,d0               ; Master 0 dB
        bsr.w   rt2_mw_write
        move.w  #$0554,d0               ; Left 0 dB
        bsr.w   rt2_mw_write
        move.w  #$0514,d0               ; Right 0 dB
        bsr.w   rt2_mw_write
        move.w  #$0401,d0               ; Mix = DMA + YM2149
        bsr.w   rt2_mw_write
.ai_nomw:

        ; Start continuous hardware-looping DMA ring (6k Mono / 12k Mono / 12k Stereo)!
        clr.b   DMA_CTRL.w
        move.l  #RT_2MB_EXT+(rt2_dma_ring-rt2_start),d0
        move.l  d0,d1
        move.b  RT_2MB_EXT+(rt2_aud_mode-rt2_start),d2
        cmpi.b  #3,d2
        beq.s   .ai_st_hw
        cmpi.b  #2,d2
        beq.s   .ai_mono_hw
        ; Mode 1: 6,258 Hz Mono (on Falcon CLK_12K, use 12.5 kHz Mono 2x sample-dup for exact pitch!)
        cmpi.l  #$00030000,RT_BASE+(rt_vdo-rt_start)
        bne.s   .ai_m6_ste
        move.b  #$81,DMA_MODE.w         ; Falcon 12,517 Hz MONO (2x dup'd 6 kHz)
        addi.l  #FAL6K_RING_B,d1
        bra.s   .ai_prog_hw
.ai_m6_ste:
        move.b  #$80,DMA_MODE.w         ; 6,258 Hz MONO signed 8-bit
        addi.l  #MONO6K_RING_B,d1
        bra.s   .ai_prog_hw
.ai_st_hw:
        move.b  #$01,DMA_MODE.w         ; 12,517 Hz STEREO signed 8-bit
        addi.l  #STEREO_RING_B,d1
        bra.s   .ai_prog_hw
.ai_mono_hw:
        move.b  #$81,DMA_MODE.w         ; 12,517 Hz MONO signed 8-bit
        addi.l  #MONO_RING_B,d1
.ai_prog_hw:
        move.b  d0,DMA_START_LO.w
        lsr.l   #8,d0
        move.b  d0,DMA_START_MID.w
        lsr.l   #8,d0
        move.b  d0,DMA_START_HI.w
        move.b  d1,DMA_END_LO.w
        lsr.l   #8,d1
        move.b  d1,DMA_END_MID.w
        lsr.l   #8,d1
        move.b  d1,DMA_END_HI.w
        move.b  #$03,DMA_CTRL.w         ; continuous hardware loop!
        move.w  #4,RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start)
        move.w  #1,RT_2MB_EXT+(rt2_aud_running-rt2_start)
.ai_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; Stop helpers: rt2_stop_sfx_only (race exit), rt2_stop_music, rt2_stop_dma (ESC reset)
; ---------------------------------------------------------------------------
rt2_stop_sfx_only:
        clr.b   RT_2MB_EXT+(rt2_ch_tbl+5*CH_SIZE+CH_ACTIVE-rt2_start)
        clr.b   RT_2MB_EXT+(rt2_ch_tbl+6*CH_SIZE+CH_ACTIVE-rt2_start)
        clr.b   RT_2MB_EXT+(rt2_sfx_prio-rt2_start)
        move.w  #-1,RT_2MB_EXT+(rt2_pending_sfx-rt2_start)
        rts

rt2_stop_music:
        move.l  a0,-(sp)
        move.w  sr,-(sp)
        ori.w   #$0700,sr
        move.w  #-1,RT_2MB_EXT+(rt2_cur_song-rt2_start)
        clr.w   RT_2MB_EXT+(rt2_song_speed-rt2_start)
        lea     RT_2MB_EXT+(rt2_ch_tbl-rt2_start),a0
        clr.b   CH_ACTIVE(a0)
        clr.b   CH_ACTIVE+CH_SIZE(a0)
        clr.b   CH_ACTIVE+2*CH_SIZE(a0)
        clr.b   CH_ACTIVE+3*CH_SIZE(a0)
        clr.b   CH_ACTIVE+4*CH_SIZE(a0)
        move.w  (sp)+,sr
        movea.l (sp)+,a0
        rts

rt2_stop_dma:
        tst.w   RT_BASE+(rt_has_dma-rt_start)
        beq.s   .sd_r
        clr.w   RT_2MB_EXT+(rt2_aud_running-rt2_start)
        clr.b   DMA_CTRL.w
        clr.b   RT_2MB_EXT+(rt2_sfx_prio-rt2_start)
.sd_r:  rts

; ---------------------------------------------------------------------------
; rt2_play_song: d0.w = song_id (0..6) — Supervisor safe
; ---------------------------------------------------------------------------
rt2_play_song:
        movem.l d0-d2/a0-a1,-(sp)
        tst.w   RT_2MB_EXT+(rt2_aud_running-rt2_start)
        beq.w   .ps_ret
        tst.w   d0
        bmi.w   .ps_ret
        cmp.w   RT_2MB_EXT+(rt2_num_songs-rt2_start),d0
        bge.w   .ps_ret
        cmp.w   RT_2MB_EXT+(rt2_cur_song-rt2_start),d0
        beq.w   .ps_ret

        move.w  sr,-(sp)
        ori.w   #$0700,sr
        move.w  d0,RT_2MB_EXT+(rt2_cur_song-rt2_start)
        addq.l  #1,RT_2MB_EXT+(rt2_songs_started-rt2_start)
        mulu.w  #24,d0
        movea.l RT_2MB_EXT+(rt2_song_tbl_ptr-rt2_start),a0
        adda.w  d0,a0
        move.w  (a0)+,d1                ; speed_88 (160 stereo / +1 12k mono / +4 6k mono)
        move.b  RT_2MB_EXT+(rt2_aud_mode-rt2_start),d2
        cmpi.b  #3,d2
        beq.s   .ps_spd
        cmpi.b  #2,d2
        bne.s   .ps_spd6
        addq.w  #1,d1                   ; 161 compensates 126 vs 125 B slot rate!
        bra.s   .ps_spd
.ps_spd6:
        addq.w  #4,d1                   ; 164 compensates 64 B @ 6,258 Hz (97.78 -> 100.22 slots/s!)
.ps_spd:
        move.w  d1,RT_2MB_EXT+(rt2_song_speed-rt2_start)
        addq.l  #2,a0                   ; skip flags
        move.w  #256,RT_2MB_EXT+(rt2_tick_acc-rt2_start)

        lea     RT_2MB_EXT+(rt2_ch_tbl-rt2_start),a1
        moveq   #4,d2                   ; Ch 0..4 (leave Ch 5 SFX running!)
.ps_ch:
        move.l  (a0)+,d1
        add.l   #SHOMUS_BASE,d1
        move.l  d1,CH_TRK_PTR(a1)
        move.l  d1,CH_TRK_LOOP(a1)
        clr.w   CH_TRK_REM(a1)
        clr.w   CH_POS_INT(a1)
        clr.w   CH_POS_FRAC(a1)
        clr.b   CH_ACTIVE(a1)
        clr.b   CH_INST(a1)
        move.b  #5,CH_BASE_TIER(a1)
        move.b  #5,CH_CUR_TIER(a1)
        move.w  #5<<8,CH_VOL_CUR(a1)
        clr.w   CH_DECAY(a1)
        move.w  #5<<8,CH_SUST(a1)
        lea     CH_SIZE(a1),a1
        dbra    d2,.ps_ch
        move.w  (sp)+,sr
.ps_ret:
        movem.l (sp)+,d0-d2/a0-a1
        rts

; ---------------------------------------------------------------------------
; rt2_music_hook: replaces $001fe0 (tst.w d7; beq.s $200c; lsl.w #2,d7)
; YM2149 music channels were already stopped by $001fbc..$001fdf!
; ---------------------------------------------------------------------------
rt2_music_hook:
        tst.w   d7
        beq.s   .mh_nosave
        cmpi.w  #7,d7
        bhi.s   .mh_nosave
        move.w  d7,RT_2MB_EXT+(rt2_last_song-rt2_start)
.mh_nosave:
        tst.w   RT_2MB_EXT+(rt2_aud_running-rt2_start)
        beq.s   .mh_orig
        tst.w   d7
        beq.s   .mh_stop
        cmpi.w  #7,d7
        bhi.s   .mh_done
        movem.l d0-d1,-(sp)
        move.w  d7,d0
        subq.w  #1,d0                   ; song_id 0..6
        bsr.w   rt2_play_song
        cmpi.w  #7,d7                   ; Goal Fanfare ($9e) -> trigger crowd CHEER (slot 7)!
        bne.s   .mh_nocheer
        moveq   #7,d0
        moveq   #5,d1
        bsr.w   rt2_trigger_sfx_ch5
.mh_nocheer:
        movem.l (sp)+,d0-d1
        rts
.mh_stop:
        bsr.w   rt2_stop_music
.mh_done:
        rts
.mh_orig:
        tst.w   d7
        beq.s   .mh_done
        lsl.w   #2,d7
        jmp     $001fe6.w

; ---------------------------------------------------------------------------
; rt2_trigger_sfx_ch5: d0.w = sfx id (0..8), d1.b = priority (1..5)
; Plays balanced SegaPCM SFX on dedicated Mixer Ch 5 (never interrupts music!)
; ---------------------------------------------------------------------------
rt2_trigger_sfx_ch5:
        tst.w   RT_2MB_EXT+(rt2_aud_running-rt2_start)
        beq.s   .ts_r
        cmpi.w  #8,d0
        bhi.s   .ts_r
        movem.l d0-d3/a0-a1,-(sp)
        move.w  sr,-(sp)
        ori.w   #$0700,sr
        lea     RT_2MB_EXT+(rt2_ch_tbl+5*CH_SIZE-rt2_start),a1
        tst.b   CH_ACTIVE(a1)
        bne.s   .ts_busy
        clr.b   RT_2MB_EXT+(rt2_sfx_prio-rt2_start)
.ts_busy:
        cmp.b   RT_2MB_EXT+(rt2_sfx_prio-rt2_start),d1
        blo.s   .ts_out
        move.b  d1,RT_2MB_EXT+(rt2_sfx_prio-rt2_start)
        mulu.w  #12,d0
        lea     RT_2MB_EXT+(rt2_pcm_tbl-rt2_start),a0
        adda.w  d0,a0
        move.l  (a0)+,d2                ; start addr
        move.l  (a0)+,d3                ; end addr
        sub.l   d2,d3                   ; byte length
        move.l  d2,CH_SAMP_PTR(a1)
        move.l  d3,CH_SAMP_LEN(a1)
        clr.l   CH_LOOP_PTR(a1)
        clr.l   CH_LOOP_LEN(a1)
        clr.w   CH_POS_INT(a1)
        clr.w   CH_POS_FRAC(a1)
        move.b  #1,CH_ACTIVE(a1)
        addq.l  #1,RT_2MB_EXT+(rt2_sfx_plays-rt2_start)
.ts_out:
        move.w  (sp)+,sr
        movem.l (sp)+,d0-d3/a0-a1
.ts_r:  rts

; ---------------------------------------------------------------------------
; rt2_sfx_hook: replaces $00201a..$00201f (Supervisor mode)
; ---------------------------------------------------------------------------
rt2_sfx_hook:
        tst.w   RT_2MB_EXT+(rt2_aud_running-rt2_start)
        beq.w   .sh_orig
        tst.w   d0
        bne.s   .sh_chk
        bsr.w   rt2_stop_sfx_only
        bra.w   .sh_orig                ; let YM2149 clear its SFX channel cleanly
.sh_chk:
        cmpi.w  #4,d0                   ; Crash
        bne.s   .sh_c2
        movem.l d0-d1,-(sp)
        moveq   #0,d0
        moveq   #5,d1
        bsr.w   rt2_trigger_sfx_ch5
        movem.l (sp)+,d0-d1
        rts                             ; suppress raspy YM crash!
.sh_c2:
        cmpi.w  #2,d0                   ; YM2149 engine ($167e player / $2d02 rival)
        bne.s   .sh_c3
        rts                             ; replaced by pitch-tracked SegaPCM Ch 6 engine!
.sh_c3:
        cmpi.w  #3,d0                   ; Off-road ($2a64) & curb/road-edge ($3378) -> subtle SKID only
        bne.s   .sh_c1
        movem.l d0-d2,-(sp)
        move.l  RT_BASE+(rt_frame_cnt-rt_start),d2
        sub.l   RT_2MB_EXT+(rt2_last_skid-rt2_start),d2
        cmpi.l  #22,d2                  ; clean curb/gravel cooldown (never roaring REBOUND!)
        blo.s   .sh_sk_out
        move.l  RT_BASE+(rt_frame_cnt-rt_start),RT_2MB_EXT+(rt2_last_skid-rt2_start)
        moveq   #2,d0                   ; SKID (low-pass attenuated!)
        moveq   #1,d1
        bsr.w   rt2_trigger_sfx_ch5
.sh_sk_out:
        movem.l (sp)+,d0-d2
        rts                             ; suppress harsh YM skid buzz!
.sh_c1:
        cmpi.w  #1,d0
        bne.s   .sh_orig
        cmpi.w  #$0f00,d6               ; Start Light Red/Yellow ($364e/$365c)
        bne.s   .sh_sl
        movem.l d0-d1,-(sp)
        moveq   #4,d0                   ; START_LO (Sega YM2151 cmd $94, p3)
        moveq   #4,d1
        bsr.w   rt2_trigger_sfx_ch5
        movem.l (sp)+,d0-d1
        rts
.sh_sl:
        cmpi.w  #$0f82,d6               ; Start Light Green/GO ($366a) & Extended Play ($1634)
        bne.s   .sh_orig
        tst.b   $007875.l               ; 0 = grid start lights, !=0 = live race checkpoint/extended play
        bne.s   .sh_chkpt
        movem.l d0-d1,-(sp)
        moveq   #3,d0                   ; START_HI (Sega YM2151 cmd $95, p3)
        moveq   #4,d1
        bsr.w   rt2_trigger_sfx_ch5
        movem.l (sp)+,d0-d1
        rts
.sh_chkpt:
        movem.l d0-d2,-(sp)
        move.l  RT_BASE+(rt_frame_cnt-rt_start),d2
        sub.l   RT_2MB_EXT+(rt2_last_chk-rt2_start),d2
        cmpi.l  #40,d2                  ; cooldown prevents rapid repeat chime stutter
        blo.s   .sh_cp_out
        move.l  RT_BASE+(rt_frame_cnt-rt_start),RT_2MB_EXT+(rt2_last_chk-rt2_start)
        moveq   #6,d0                   ; CHECKPOINT (YM2151 FM 3-note chime)
        moveq   #4,d1
        bsr.w   rt2_trigger_sfx_ch5
.sh_cp_out:
        movem.l (sp)+,d0-d2
        rts
.sh_orig:
        neg.w   d6
        tst.w   d0
        bne.s   .sh_nz
        jmp     $002020.w
.sh_nz:
        jmp     $002030.w

; ---------------------------------------------------------------------------
; rt2_ym_vol_hook: replaces $00224a..$00224f (move.b d0,$ffff8800.l)
; Attenuates YM2149 volume regs 8..10 by -15 dB while Sega arcade DMA runs.
; ---------------------------------------------------------------------------
rt2_ym_vol_hook:
        move.b  d0,$ffff8800.w
        tst.w   RT_2MB_EXT+(rt2_aud_running-rt2_start)
        beq.s   .yvh_pass
        cmpi.b  #8,d0
        blo.s   .yvh_pass
        cmpi.b  #10,d0
        bhi.s   .yvh_pass
        btst    #4,d1                   ; leave hardware envelope mode untouched
        bne.s   .yvh_pass
        move.w  d1,-(sp)
        subq.b  #5,d1
        bpl.s   .yvh_wr
        moveq   #0,d1
.yvh_wr:
        move.b  d1,$ffff8802.w
        move.w  (sp)+,d1
        move.w  (sp)+,sr
        rts
.yvh_pass:
        jmp     $002250.w

; rt2_check_pass_sfx: User mode! Lock-free pending slot consumed inside VBL mixer
rt2_check_pass_sfx:
        cmpi.w  #8,d6                   ; only close rival (scale 0..2)
        bhi.s   .cp_r
        tst.w   RT_2MB_EXT+(rt2_aud_running-rt2_start)
        beq.s   .cp_r
        cmpi.b  #120,$007525.l
        blo.s   .cp_r
        move.l  d0,-(sp)
        move.l  RT_BASE+(rt_frame_cnt-rt_start),d0
        sub.l   RT_2MB_EXT+(rt2_last_pass-rt2_start),d0
        cmpi.l  #55,d0
        blo.s   .cp_p
        move.l  RT_BASE+(rt_frame_cnt-rt_start),RT_2MB_EXT+(rt2_last_pass-rt2_start)
        move.w  #5,RT_2MB_EXT+(rt2_pending_sfx-rt2_start)
.cp_p:
        move.l  (sp)+,d0
.cp_r:  rts

; ---------------------------------------------------------------------------
; rt2_vbl_tail: replaces $001acc..$001ad1 (clr.b $007668.l)
; Lowers SR to $2400 (MFP Timer B/C/IKBD live, VBL masked), plain rte (68000/030 safe!)
; ---------------------------------------------------------------------------
rt2_vbl_tail:
        clr.b   $007668.w
        movea.l (sp)+,a0                ; displaced $001ad2 instruction
        bsr.w   rt2_poll_jagpad
        tst.w   RT_2MB_EXT+(rt2_aud_running-rt2_start)
        beq.s   .vt_rte
        bset.b  #0,RT_2MB_EXT+(rt2_aud_busy-rt2_start)
        bne.s   .vt_rte
        move.w  #$2400,sr
        bsr.w   rt2_dma_vbl_tick
        clr.b   RT_2MB_EXT+(rt2_aud_busy-rt2_start)
.vt_rte:
        rte

; ---------------------------------------------------------------------------
; rt2_dma_vbl_tick: live-cursor DMA ring filler (zero Timer A!)
; ---------------------------------------------------------------------------
rt2_dma_vbl_tick:
        movem.l d0-d7/a0-a6,-(sp)
        ; Consume lock-free User-mode pass SFX request
        move.w  RT_2MB_EXT+(rt2_pending_sfx-rt2_start),d0
        bmi.s   .dt_nopend
        move.w  #-1,RT_2MB_EXT+(rt2_pending_sfx-rt2_start)
        moveq   #3,d1
        bsr.w   rt2_trigger_sfx_ch5
.dt_nopend:
        bsr.w   rt2_update_engine
        ; Atomically read 24-bit live DMA cursor ($ff8909/$0b/$0d)
.rd_c:  moveq   #0,d0
        move.b  DMA_CNT_HI.w,d0
        move.b  DMA_CNT_MID.w,d1
        move.b  DMA_CNT_LO.w,d2
        cmp.b   DMA_CNT_MID.w,d1
        bne.s   .rd_c
        cmp.b   DMA_CNT_HI.w,d0
        bne.s   .rd_c
        lsl.l   #8,d0
        move.b  d1,d0
        lsl.l   #8,d0
        move.b  d2,d0

        lea     RT_2MB_EXT+(rt2_dma_ring-rt2_start),a5
        sub.l   a5,d0
        move.b  RT_2MB_EXT+(rt2_aud_mode-rt2_start),d2
        cmpi.b  #3,d2
        beq.s   .dt_stereo
        cmpi.b  #2,d2
        beq.w   .dt_mono
        bra.w   .dt_mono6k

.dt_stereo:

        ; --- 6-channel Warm Stereo (250 B/slot, 2,000 B ring) ---
        tst.l   d0
        bmi.s   .ds_r0
        cmpi.l  #STEREO_RING_B,d0
        blt.s   .ds_rok
.ds_r0: moveq   #0,d0
.ds_rok:
        move.w  RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start),d1
        mulu.w  #STEREO_SLOT_B,d1
        sub.w   d1,d0
        bpl.s   .ds_pos
        addi.w  #STEREO_RING_B,d0
.ds_pos:
        moveq   #2,d6                   ; up to 3 x 250 B slots/VBL
.ds_lp:
        cmpi.w  #STEREO_SLOT_B,d0
        blt.w   .dt_done
        subi.w  #STEREO_SLOT_B,d0
        movem.w d0/d6,-(sp)
        move.w  RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start),d1
        mulu.w  #STEREO_SLOT_B,d1
        lea     (a5,d1.w),a4
        move.l  a5,-(sp)
        bsr.w   rt2_seq_tick_10ms
        bsr.w   rt2_mix_stereo
        movea.l (sp)+,a5
        addq.l  #1,RT_2MB_EXT+(rt2_dma_ticks-rt2_start)
        move.w  RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start),d1
        addq.w  #1,d1
        andi.w  #7,d1
        move.w  d1,RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start)
        movem.w (sp)+,d0/d6
        dbra    d6,.ds_lp
        bra.w   .dt_done

        ; --- 5-channel Mono (126 B/slot, 1,008 B ring) ---
.dt_mono:
        tst.l   d0
        bmi.s   .dm_r0
        cmpi.l  #MONO_RING_B,d0
        blt.s   .dm_rok
.dm_r0: moveq   #0,d0
.dm_rok:
        move.w  RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start),d1
        mulu.w  #MONO_SLOT_B,d1
        sub.w   d1,d0
        bpl.s   .dm_pos
        addi.w  #MONO_RING_B,d0
.dm_pos:
        moveq   #2,d6                   ; up to 3 x 126 B slots/VBL
.dm_lp:
        cmpi.w  #MONO_SLOT_B,d0
        blt.w   .dt_done
        subi.w  #MONO_SLOT_B,d0
        movem.w d0/d6,-(sp)
        move.w  RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start),d1
        mulu.w  #MONO_SLOT_B,d1
        lea     (a5,d1.w),a4
        move.l  a5,-(sp)
        bsr.w   rt2_seq_tick_10ms
        bsr.w   rt2_mix_mono
        movea.l (sp)+,a5
        addq.l  #1,RT_2MB_EXT+(rt2_dma_ticks-rt2_start)
        move.w  RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start),d1
        addq.w  #1,d1
        andi.w  #7,d1
        move.w  d1,RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start)
        movem.w (sp)+,d0/d6
        dbra    d6,.dm_lp
        bra.w   .dt_done

        ; --- 6-channel 6,258 Hz Mono (64 B/slot / 512 B ring; Falcon CLK_12K 128 B/slot / 1,024 B ring) ---
.dt_mono6k:
        cmpi.l  #$00030000,RT_BASE+(rt_vdo-rt_start)
        beq.s   .dt_fal6k
        tst.l   d0
        bmi.s   .d6_r0
        cmpi.l  #MONO6K_RING_B,d0
        blt.s   .d6_rok
.d6_r0: moveq   #0,d0
.d6_rok:
        move.w  RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start),d1
        lsl.w   #6,d1                   ; * 64
        sub.w   d1,d0
        bpl.s   .d6_pos
        addi.w  #MONO6K_RING_B,d0
.d6_pos:
        moveq   #2,d6                   ; up to 3 x 64 B slots/VBL
.d6_lp:
        cmpi.w  #MONO6K_SLOT_B,d0
        blt.w   .dt_done
        subi.w  #MONO6K_SLOT_B,d0
        movem.w d0/d6,-(sp)
        move.w  RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start),d1
        lsl.w   #6,d1
        lea     (a5,d1.w),a4
        move.l  a5,-(sp)
        bsr.w   rt2_seq_tick_10ms
        bsr.w   rt2_mix_mono6k
        movea.l (sp)+,a5
        addq.l  #1,RT_2MB_EXT+(rt2_dma_ticks-rt2_start)
        move.w  RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start),d1
        addq.w  #1,d1
        andi.w  #7,d1
        move.w  d1,RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start)
        movem.w (sp)+,d0/d6
        dbra    d6,.d6_lp
        bra.w   .dt_done

.dt_fal6k:
        tst.l   d0
        bmi.s   .df_r0
        cmpi.l  #FAL6K_RING_B,d0
        blt.s   .df_rok
.df_r0: moveq   #0,d0
.df_rok:
        move.w  RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start),d1
        lsl.w   #7,d1                   ; * 128
        sub.w   d1,d0
        bpl.s   .df_pos
        addi.w  #FAL6K_RING_B,d0
.df_pos:
        moveq   #2,d6
.df_lp:
        cmpi.w  #FAL6K_SLOT_B,d0
        blt.w   .dt_done
        subi.w  #FAL6K_SLOT_B,d0
        movem.w d0/d6,-(sp)
        move.w  RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start),d1
        lsl.w   #7,d1
        lea     (a5,d1.w),a4
        move.l  a5,-(sp)
        bsr.w   rt2_seq_tick_10ms
        move.l  a4,-(sp)
        lea     RT_2MB_EXT+(rt2_mix_center-rt2_start),a4
        bsr.w   rt2_mix_mono6k
        movea.l (sp)+,a4
        lea     RT_2MB_EXT+(rt2_mix_center-rt2_start),a0
        moveq   #63,d7
.df_dup:
        move.b  (a0)+,d0
        move.b  d0,(a4)+
        move.b  d0,(a4)+
        dbra    d7,.df_dup
        movea.l (sp)+,a5
        addq.l  #1,RT_2MB_EXT+(rt2_dma_ticks-rt2_start)
        move.w  RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start),d1
        addq.w  #1,d1
        andi.w  #7,d1
        move.w  d1,RT_2MB_EXT+(rt2_dma_wr_slot-rt2_start)
        movem.w (sp)+,d0/d6
        dbra    d6,.df_lp
.dt_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; rt2_seq_tick_10ms: ADSR tier decay + compact 'SHAM' sequencer fetch
; ---------------------------------------------------------------------------
rt2_seq_tick_10ms:
        ; 1. Per-slot ADSR tier decay on Ch 0..3
        lea     RT_2MB_EXT+(rt2_ch_tbl-rt2_start),a1
        moveq   #3,d7
.env_lp:
        tst.b   CH_ACTIVE(a1)
        beq.s   .env_nxt
        move.w  CH_VOL_CUR(a1),d0
        move.w  CH_SUST(a1),d1
        cmp.w   d1,d0
        ble.s   .env_nxt
        sub.w   CH_DECAY(a1),d0
        cmp.w   d1,d0
        bge.s   .env_st
        move.w  d1,d0
.env_st:
        move.w  d0,CH_VOL_CUR(a1)
        lsr.w   #8,d0                   ; new tier 0..5
        cmp.b   CH_CUR_TIER(a1),d0
        beq.s   .env_nxt
        move.b  d0,CH_CUR_TIER(a1)
        moveq   #0,d2
        move.b  CH_INST(a1),d2
        mulu.w  #6,d2
        add.w   d0,d2
        lsl.w   #2,d2
        lea     RT_2MB_EXT+(rt2_inst_tier_ptr-rt2_start),a2
        move.l  (a2,d2.w),d2            ; tier base (attack starts here)
        move.l  d2,d3
        addi.l  #768,d3                 ; loop base (+768)
        move.l  d3,CH_LOOP_PTR(a1)
        cmpi.l  #768,CH_SAMP_LEN(a1)    ; already in loop section?
        beq.s   .env_in_lp
        move.l  d2,CH_SAMP_PTR(a1)
        bra.s   .env_nxt
.env_in_lp:
        move.l  d3,CH_SAMP_PTR(a1)
.env_nxt:
        lea     CH_SIZE(a1),a1
        dbra    d7,.env_lp

        ; 2. Advance sequencer clock
        tst.w   RT_2MB_EXT+(rt2_cur_song-rt2_start)
        bmi.w   .st_ret
        move.w  RT_2MB_EXT+(rt2_song_speed-rt2_start),d0
        beq.w   .st_ret
        add.w   d0,RT_2MB_EXT+(rt2_tick_acc-rt2_start)
.st_lp:
        cmpi.w  #256,RT_2MB_EXT+(rt2_tick_acc-rt2_start)
        blt.w   .st_ret
        subi.w  #256,RT_2MB_EXT+(rt2_tick_acc-rt2_start)

        lea     RT_2MB_EXT+(rt2_ch_tbl-rt2_start),a1
        moveq   #0,d7
.ch_lp:
        move.w  CH_TRK_REM(a1),d0
        beq.s   .fetch
        subq.w  #1,d0
        move.w  d0,CH_TRK_REM(a1)
        bne.w   .ch_nxt
.fetch:
        movea.l CH_TRK_PTR(a1),a0
        moveq   #15,d5
.f_lp:
        moveq   #0,d0
        move.b  (a0)+,d0
        cmpi.b  #$80,d0
        bne.s   .not_80
        move.l  a0,CH_TRK_LOOP(a1)
        dbra    d5,.f_lp
        bra.w   .f_save
.not_80:
        cmpi.b  #$81,d0
        bne.s   .not_81
        move.b  (a0)+,CH_INST(a1)
        dbra    d5,.f_lp
        bra.w   .f_save
.not_81:
        cmpi.b  #$82,d0
        bne.s   .not_82
        move.b  (a0)+,d1
        cmpi.b  #5,d1
        bls.s   .bt_ok
        moveq   #5,d1
.bt_ok: move.b  d1,CH_BASE_TIER(a1)
        dbra    d5,.f_lp
        bra.w   .f_save
.not_82:
        cmpi.b  #$83,d0
        bne.s   .not_83
        movea.l CH_TRK_LOOP(a1),a0
        dbra    d5,.f_lp
        bra.w   .f_save
.not_83:
        cmpi.b  #$84,d0
        bne.s   .not_84
        subq.l  #1,a0
        move.w  #255,CH_TRK_REM(a1)
        clr.b   CH_ACTIVE(a1)
        bra.w   .f_save
.not_84:
        moveq   #0,d1
        move.b  (a0)+,d1
        move.w  d1,CH_TRK_REM(a1)
        tst.w   d0
        bne.s   .note_on
        clr.b   CH_ACTIVE(a1)
        bra.w   .f_save
.note_on:
        clr.w   CH_POS_INT(a1)
        clr.w   CH_POS_FRAC(a1)
        cmpi.w  #4,d7                   ; Ch 4 = SegaPCM Drum Kit (d0 = 1..8)
        bne.s   .fm_on
        subq.w  #1,d0
        andi.w  #7,d0
        lsl.w   #3,d0
        movea.l RT_2MB_EXT+(rt2_drum_tbl_ptr-rt2_start),a2
        adda.w  d0,a2
        move.l  (a2)+,d2
        add.l   #SHOMUS_BASE,d2
        move.l  d2,CH_SAMP_PTR(a1)
        move.l  (a2),CH_SAMP_LEN(a1)
        clr.l   CH_LOOP_PTR(a1)
        clr.l   CH_LOOP_LEN(a1)
        move.w  #1,CH_STEP_INT(a1)
        clr.w   CH_STEP_FRAC(a1)
        move.b  #1,CH_ACTIVE(a1)
        bra.w   .f_save
.fm_on:
        moveq   #0,d2
        move.b  CH_INST(a1),d2
        andi.w  #7,d2
        move.w  d2,d3
        mulu.w  #12,d2
        movea.l RT_2MB_EXT+(rt2_inst_tbl_ptr-rt2_start),a2
        adda.w  d2,a2
        move.w  8(a2),CH_DECAY(a1)
        move.w  10(a2),d2               ; sust_tier (0..5)
        moveq   #0,d1
        move.b  CH_BASE_TIER(a1),d1
        cmp.w   d1,d2
        bls.s   .su_ok
        move.w  d1,d2
.su_ok: lsl.w   #8,d2
        move.w  d2,CH_SUST(a1)
        move.b  d1,CH_CUR_TIER(a1)
        move.w  d1,d2
        lsl.w   #8,d2
        move.w  d2,CH_VOL_CUR(a1)
        mulu.w  #6,d3
        add.w   d1,d3
        lsl.w   #2,d3
        lea     RT_2MB_EXT+(rt2_inst_tier_ptr-rt2_start),a2
        move.l  (a2,d3.w),d2            ; attack start
        move.l  d2,CH_SAMP_PTR(a1)
        move.l  #1536,CH_SAMP_LEN(a1)
        addi.l  #768,d2
        move.l  d2,CH_LOOP_PTR(a1)
        move.l  #768,CH_LOOP_LEN(a1)
        lsl.w   #2,d0
        movea.l RT_2MB_EXT+(rt2_step_tbl_ptr-rt2_start),a2
        move.l  (a2,d0.w),d2
        cmpi.b  #1,RT_2MB_EXT+(rt2_aud_mode-rt2_start)
        bne.s   .fm_st1
        add.l   d2,d2                   ; double 16.16 step for 6,258 Hz Mono pitch parity!
.fm_st1:
        move.w  d2,CH_STEP_FRAC(a1)
        swap    d2
        move.w  d2,CH_STEP_INT(a1)
        move.b  #1,CH_ACTIVE(a1)
.f_save:
        move.l  a0,CH_TRK_PTR(a1)
.ch_nxt:
        lea     CH_SIZE(a1),a1
        addq.w  #1,d7
        cmpi.w  #5,d7
        blt.w   .ch_lp
        bra.w   .st_lp
.st_ret:
        rts

; ---------------------------------------------------------------------------
; Zero-VOL_TBL Mixing Cores (Mono 5-ch 126 B / Warm Stereo 6-ch 250 B)
; ---------------------------------------------------------------------------
rt2_mix_mono6k:
        ; 6,258 Hz 6-ch Mono (64 B/slot): Fused Ch 0+1, Ch 2, Ch 6 Engine, Ch 4 drum 2x, Ch 5 SFX clamp 2x
        movea.l a4,a3
        moveq   #MONO6K_SLOT_B,d7
        moveq   #7,d6                   ; 8 x 8 = 64
        bsr.w   rt2_mix_c0_c1
        lea     RT_2MB_EXT+(rt2_ch_tbl+2*CH_SIZE-rt2_start),a1
        movea.l a4,a3
        moveq   #MONO6K_SLOT_B,d7
        bsr.w   rt2_mix_add
        lea     RT_2MB_EXT+(rt2_ch_tbl+6*CH_SIZE-rt2_start),a1
        movea.l a4,a3
        moveq   #MONO6K_SLOT_B,d7
        bsr.w   rt2_mix_add
        lea     RT_2MB_EXT+(rt2_ch_tbl+4*CH_SIZE-rt2_start),a1
        movea.l a4,a3
        bsr.w   rt2_mix_fast_add_2x
        lea     RT_2MB_EXT+(rt2_ch_tbl+5*CH_SIZE-rt2_start),a1
        movea.l a4,a3
        bra.w   rt2_mix_sfx_clamp_2x

rt2_mix_mono:
        ; Fused Ch 0 + Ch 1 -> a4 (126 B), Ch 2 add, Ch 6 Engine add, Ch 4 drum add, Ch 5 SFX clamp!
        movea.l a4,a3
        moveq   #MONO_SLOT_B,d7
        moveq   #20,d6                  ; 21 x 6 = 126
        bsr.w   rt2_mix_c0_c1
        lea     RT_2MB_EXT+(rt2_ch_tbl+2*CH_SIZE-rt2_start),a1
        movea.l a4,a3
        moveq   #MONO_SLOT_B,d7
        bsr.w   rt2_mix_add
        lea     RT_2MB_EXT+(rt2_ch_tbl+6*CH_SIZE-rt2_start),a1
        movea.l a4,a3
        moveq   #MONO_SLOT_B,d7
        bsr.w   rt2_mix_add
        lea     RT_2MB_EXT+(rt2_ch_tbl+4*CH_SIZE-rt2_start),a1
        movea.l a4,a3
        moveq   #MONO_SLOT_B,d7
        bsr.w   rt2_mix_fast_add
        lea     RT_2MB_EXT+(rt2_ch_tbl+5*CH_SIZE-rt2_start),a1
        movea.l a4,a3
        moveq   #MONO_SLOT_B,d7
        bra.w   rt2_mix_sfx_clamp

rt2_mix_stereo:
        ; Center bus (125 B): Fused Ch 0+1 + Ch 6 Engine + Ch 4 drum + Ch 5 SFX clamp
        lea     RT_2MB_EXT+(rt2_mix_center-rt2_start),a3
        moveq   #125,d7
        moveq   #24,d6                  ; 25 x 5 = 125
        bsr.w   rt2_mix_c0_c1
        lea     RT_2MB_EXT+(rt2_ch_tbl+6*CH_SIZE-rt2_start),a1
        lea     RT_2MB_EXT+(rt2_mix_center-rt2_start),a3
        moveq   #125,d7
        bsr.w   rt2_mix_add
        lea     RT_2MB_EXT+(rt2_ch_tbl+4*CH_SIZE-rt2_start),a1
        lea     RT_2MB_EXT+(rt2_mix_center-rt2_start),a3
        moveq   #125,d7
        bsr.w   rt2_mix_fast_add
        lea     RT_2MB_EXT+(rt2_ch_tbl+5*CH_SIZE-rt2_start),a1
        lea     RT_2MB_EXT+(rt2_mix_center-rt2_start),a3
        moveq   #125,d7
        bsr.w   rt2_mix_sfx_clamp
        ; Stereo wings (125 frames -> 250 B interleaved L/R)
        lea     RT_2MB_EXT+(rt2_ch_tbl+2*CH_SIZE-rt2_start),a1
        lea     RT_2MB_EXT+(rt2_mix_center-rt2_start),a5
        movea.l a4,a3
        bsr.w   rt2_mix_wing
        lea     RT_2MB_EXT+(rt2_ch_tbl+3*CH_SIZE-rt2_start),a1
        lea     RT_2MB_EXT+(rt2_mix_center-rt2_start),a5
        lea     1(a4),a3
        bra.w   rt2_mix_wing

; ---------------------------------------------------------------------------
; rt2_update_engine: pitch-tracked SegaPCM superbike engine on Mixer Ch 6
; Active only during live race/grid ($7524 != 0) and suppressed during CRASH.
; ---------------------------------------------------------------------------
rt2_update_engine:
        lea     RT_2MB_EXT+(rt2_ch_tbl+6*CH_SIZE-rt2_start),a1
        tst.b   $007524.l
        beq.w   .eu_off
        tst.b   RT_2MB_EXT+(rt2_paused-rt2_start)
        bne.w   .eu_off
        cmpi.b  #5,RT_2MB_EXT+(rt2_sfx_prio-rt2_start)
        beq.w   .eu_off
        tst.b   CH_ACTIVE(a1)
        bne.s   .eu_pitch
        lea     RT_2MB_EXT+(rt2_pcm_tbl+12-rt2_start),a0
        move.l  (a0)+,d2                ; ENGINE start addr
        move.l  (a0)+,d3                ; ENGINE end addr
        sub.l   d2,d3                   ; length (1,644 B)
        move.l  d2,CH_SAMP_PTR(a1)
        move.l  d3,CH_SAMP_LEN(a1)
        move.l  d2,CH_LOOP_PTR(a1)
        move.l  d3,CH_LOOP_LEN(a1)
        clr.w   CH_POS_INT(a1)
        clr.w   CH_POS_FRAC(a1)
        move.b  #1,CH_ACTIVE(a1)
.eu_pitch:
        moveq   #0,d0
        move.w  $00828a.l,d0            ; speed 0..324
        bne.s   .eu_run
        tst.b   $007875.l               ; grid idle vs stopped idle
        beq.s   .eu_grid
        move.l  #$00008800,d0           ; 0.53x stopped idle
        bra.s   .eu_st
.eu_grid:
        move.l  #$0000947b,d0           ; 0.58x grid idle
        bra.s   .eu_st
.eu_run:
        cmpi.w  #330,d0
        bls.s   .eu_ok
        move.w  #330,d0
.eu_ok:
        mulu.w  #351,d0
        addi.l  #44564,d0               ; 0.68x @ 1 km/h -> 2.18x @ 280 -> 2.42x @ 324
.eu_st:
        ; Nitro/Turbo rising-edge supercharger spool-up (slot 8) + debounced +6% engine pitch boost
        tst.b   $008290.l
        bne.s   .eu_turbo
        tst.b   RT_2MB_EXT+(rt2_turbo_prev-rt2_start)
        beq.s   .eu_st1
        subq.b  #1,RT_2MB_EXT+(rt2_turbo_prev-rt2_start)
        bra.s   .eu_boost               ; hold +6.25% boost across $273c..$288c per-frame clear
.eu_turbo:
        tst.b   RT_2MB_EXT+(rt2_turbo_prev-rt2_start)
        bne.s   .eu_hold
        move.l  d0,-(sp)
        move.l  RT_BASE+(rt_frame_cnt-rt_start),d0
        sub.l   RT_2MB_EXT+(rt2_last_nitro-rt2_start),d0
        cmpi.l  #45,d0
        blo.s   .eu_tn
        move.l  RT_BASE+(rt_frame_cnt-rt_start),RT_2MB_EXT+(rt2_last_nitro-rt2_start)
        movem.l d1/a1,-(sp)
        moveq   #8,d0                   ; NITRO supercharger spool-up (band-limited <= 2.4 kHz)
        moveq   #3,d1
        bsr.w   rt2_trigger_sfx_ch5
        movem.l (sp)+,d1/a1
.eu_tn:
        move.l  (sp)+,d0
.eu_hold:
        move.b  #4,RT_2MB_EXT+(rt2_turbo_prev-rt2_start)
.eu_boost:
        move.l  d0,d1
        lsr.l   #4,d1
        add.l   d1,d0                   ; +1/16 (~+6.25%) pitch boost during Turbo
.eu_st1:
        cmpi.b  #1,RT_2MB_EXT+(rt2_aud_mode-rt2_start)
        bne.s   .eu_st2
        add.l   d0,d0                   ; double 16.16 step for 6,258 Hz Mono engine pitch parity!
.eu_st2:
        move.w  d0,CH_STEP_FRAC(a1)
        swap    d0
        move.w  d0,CH_STEP_INT(a1)
        rts
.eu_off:
        clr.b   CH_ACTIVE(a1)
        clr.b   RT_2MB_EXT+(rt2_turbo_prev-rt2_start)
        rts

; Fused Ch 0 (Lead) + Ch 1 (Bass) -> (a3), d7.w = 125 or 126, d6.w = 24 (5x) or 20 (6x)
rt2_mix_c0_c1:
        movem.l a3-a5/d6-d7,-(sp)
        lea     RT_2MB_EXT+(rt2_ch_tbl-rt2_start),a0
        lea     RT_2MB_EXT+(rt2_ch_tbl+CH_SIZE-rt2_start),a1
        tst.b   CH_ACTIVE(a0)
        beq.w   .fc_fallback
        tst.b   CH_ACTIVE(a1)
        beq.w   .fc_fallback
        ; Verify neither Ch 0 nor Ch 1 wraps within d7 samples
        move.w  CH_STEP_INT(a0),d0
        addq.w  #1,d0
        mulu.w  d7,d0
        add.w   CH_POS_INT(a0),d0
        bcs.w   .fc_fallback
        cmp.l   CH_SAMP_LEN(a0),d0
        bhs.w   .fc_fallback
        move.w  CH_STEP_INT(a1),d0
        addq.w  #1,d0
        mulu.w  d7,d0
        add.w   CH_POS_INT(a1),d0
        bcs.w   .fc_fallback
        cmp.l   CH_SAMP_LEN(a1),d0
        bhs.w   .fc_fallback

        ; Load both channels into registers for blazing 26 cyc/sample/voice mixing!
        move.w  CH_POS_FRAC(a0),d0
        movea.w CH_STEP_FRAC(a0),a2
        move.w  CH_POS_INT(a0),d2
        move.w  CH_STEP_INT(a0),d3
        move.w  CH_POS_FRAC(a1),d4
        movea.w CH_STEP_FRAC(a1),a4
        move.w  CH_POS_INT(a1),d5
        move.w  CH_STEP_INT(a1),d7
        movea.l CH_SAMP_PTR(a0),a0
        movea.l CH_SAMP_PTR(a1),a1
        move.w  d6,-(sp)
        cmpi.w  #20,d6
        beq.s   .fc_l6
        cmpi.w  #7,d6
        beq.w   .fc_l8
.fc_l5:
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        dbra    d6,.fc_l5
        bra.w   .fc_store
.fc_l6:
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        dbra    d6,.fc_l6
        bra.w   .fc_store
.fc_l8:
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        move.b  (a0,d2.w),d1
        add.b   (a1,d5.w),d1
        move.b  d1,(a3)+
        add.w   a2,d0
        addx.w  d3,d2
        add.w   a4,d4
        addx.w  d7,d5
        dbra    d6,.fc_l8
.fc_store:
        addq.l  #2,sp
        lea     RT_2MB_EXT+(rt2_ch_tbl-rt2_start),a0
        move.w  d0,CH_POS_FRAC(a0)
        move.w  d2,CH_POS_INT(a0)
        move.w  d4,CH_SIZE+CH_POS_FRAC(a0)
        move.w  d5,CH_SIZE+CH_POS_INT(a0)
        movem.l (sp)+,a3-a5/d6-d7
        rts
.fc_fallback:
        movem.l (sp)+,a3-a5/d6-d7
        move.l  a3,-(sp)
        move.w  d7,-(sp)
        lea     RT_2MB_EXT+(rt2_ch_tbl-rt2_start),a1
        bsr.s   rt2_mix_replace
        move.w  (sp)+,d7
        movea.l (sp)+,a3
        lea     RT_2MB_EXT+(rt2_ch_tbl+CH_SIZE-rt2_start),a1
        bra.w   rt2_mix_add

; Replace d7.w samples (125 or 126) from channel a1 -> (a3) (zero-VOL_TBL)
rt2_mix_replace:
        tst.b   CH_ACTIVE(a1)
        beq.s   .mr_z
        movea.l CH_SAMP_PTR(a1),a0
        move.w  CH_POS_FRAC(a1),d0
        move.w  CH_STEP_FRAC(a1),d1
        move.w  CH_POS_INT(a1),d2
        move.w  CH_STEP_INT(a1),d3
        move.l  CH_SAMP_LEN(a1),d5
        move.w  d7,d4
        subq.w  #1,d4
.mr_lp:
        cmp.w   d5,d2
        blo.s   .mr_ok
        move.l  CH_LOOP_LEN(a1),d6
        beq.s   .mr_end
        sub.w   d5,d2
        movea.l CH_LOOP_PTR(a1),a0
        move.l  a0,CH_SAMP_PTR(a1)
        move.l  d6,d5
        move.l  d6,CH_SAMP_LEN(a1)
        cmp.w   d5,d2
        blo.s   .mr_ok
        moveq   #0,d2
.mr_ok:
        move.b  (a0,d2.w),(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d4,.mr_lp
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
        rts
.mr_z:
        move.w  d7,d4
        subq.w  #1,d4
.mr_zl: clr.b   (a3)+
        dbra    d4,.mr_zl
        rts
.mr_end:
        clr.b   CH_ACTIVE(a1)
.mr_rm: clr.b   (a3)+
        dbra    d4,.mr_rm
        rts

; Add d7.w samples (125 or 126) from channel a1 -> (a3) (zero-VOL_TBL)
rt2_mix_add:
        tst.b   CH_ACTIVE(a1)
        beq.w   .ma_rt
        movea.l CH_SAMP_PTR(a1),a0
        move.w  CH_POS_FRAC(a1),d0
        move.w  CH_STEP_FRAC(a1),d1
        move.w  CH_POS_INT(a1),d2
        move.w  CH_STEP_INT(a1),d3
        move.l  CH_SAMP_LEN(a1),d5
        move.w  d3,d6
        addq.w  #1,d6
        mulu.w  d7,d6
        add.w   d2,d6
        bcs.w   .ma_sl
        cmp.w   d5,d6
        bhs.w   .ma_sl
        cmpi.w  #64,d7
        beq.s   .ma_fl8
        cmpi.w  #126,d7
        bne.w   .ma_fl5
        moveq   #20,d4                  ; 21 x 6 = 126 (Mono)
.ma_fl6:
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d4,.ma_fl6
        bra.w   .ma_save
.ma_fl8:
        moveq   #7,d4                   ; 8 x 8 = 64 (6 kHz Mono)
.ma_fl8l:
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d4,.ma_fl8l
        bra.s   .ma_save
.ma_fl5:
        moveq   #24,d4                  ; 25 x 5 = 125 (Stereo)
.ma_fl5l:
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d4,.ma_fl5l
.ma_save:
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
.ma_rt: rts
.ma_sl:
        move.w  d7,d4
        subq.w  #1,d4
.ma_sp:
        cmp.w   d5,d2
        blo.s   .ma_ok
        move.l  CH_LOOP_LEN(a1),d6
        beq.s   .ma_end
        sub.w   d5,d2
        movea.l CH_LOOP_PTR(a1),a0
        move.l  a0,CH_SAMP_PTR(a1)
        move.l  d6,d5
        move.l  d6,CH_SAMP_LEN(a1)
        cmp.w   d5,d2
        blo.s   .ma_ok
        moveq   #0,d2
.ma_ok:
        move.b  (a0,d2.w),d6
        add.b   d6,(a3)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d4,.ma_sp
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
        rts
.ma_end:
        clr.b   CH_ACTIVE(a1)
        rts

; Ch 4 (SegaPCM Drums) 6 kHz: stride-2 through 12,517 Hz drum (64 out = 128 in)
rt2_mix_fast_add_2x:
        tst.b   CH_ACTIVE(a1)
        beq.s   .mf2_rt
        move.w  CH_POS_INT(a1),d2
        move.l  CH_SAMP_LEN(a1),d6
        sub.w   d2,d6
        ble.s   .mf2_end
        movea.l CH_SAMP_PTR(a1),a0
        adda.w  d2,a0
        cmpi.w  #128,d6
        blo.s   .mf2_sl
        moveq   #7,d4                   ; 8 x 8 = 64 output samples
.mf2_fl:
        move.b  (a0),d0
        addq.l  #2,a0
        add.b   d0,(a3)+
        move.b  (a0),d0
        addq.l  #2,a0
        add.b   d0,(a3)+
        move.b  (a0),d0
        addq.l  #2,a0
        add.b   d0,(a3)+
        move.b  (a0),d0
        addq.l  #2,a0
        add.b   d0,(a3)+
        move.b  (a0),d0
        addq.l  #2,a0
        add.b   d0,(a3)+
        move.b  (a0),d0
        addq.l  #2,a0
        add.b   d0,(a3)+
        move.b  (a0),d0
        addq.l  #2,a0
        add.b   d0,(a3)+
        move.b  (a0),d0
        addq.l  #2,a0
        add.b   d0,(a3)+
        dbra    d4,.mf2_fl
        addi.w  #128,CH_POS_INT(a1)
.mf2_rt:
        rts
.mf2_sl:
        lsr.w   #1,d6
        beq.s   .mf2_end
        subq.w  #1,d6
.mf2_lp:
        move.b  (a0),d0
        addq.l  #2,a0
        add.b   d0,(a3)+
        dbra    d6,.mf2_lp
.mf2_end:
        clr.b   CH_ACTIVE(a1)
        rts

; Ch 5 (Dedicated SegaPCM SFX) 6 kHz: stride-2 with signed saturation clamp
rt2_mix_sfx_clamp_2x:
        tst.b   CH_ACTIVE(a1)
        beq.s   .ms2_rt
        move.w  CH_POS_INT(a1),d2
        move.l  CH_SAMP_LEN(a1),d6
        sub.w   d2,d6
        ble.s   .ms2_end
        movea.l CH_SAMP_PTR(a1),a0
        adda.w  d2,a0
        cmpi.w  #128,d6
        blo.s   .ms2_sl
        moveq   #63,d4
.ms2_fl:
        move.b  (a0),d0
        addq.l  #2,a0
        add.b   (a3),d0
        bvc.s   .ms2_o1
        smi     d0
        eori.b  #$80,d0
.ms2_o1:
        move.b  d0,(a3)+
        dbra    d4,.ms2_fl
        addi.w  #128,CH_POS_INT(a1)
.ms2_rt:
        rts
.ms2_sl:
        lsr.w   #1,d6
        beq.s   .ms2_end
        subq.w  #1,d6
.ms2_lp:
        move.b  (a0),d0
        addq.l  #2,a0
        add.b   (a3),d0
        bvc.s   .ms2_o2
        smi     d0
        eori.b  #$80,d0
.ms2_o2:
        move.b  d0,(a3)+
        dbra    d6,.ms2_lp
.ms2_end:
        clr.b   CH_ACTIVE(a1)
        clr.b   RT_2MB_EXT+(rt2_sfx_prio-rt2_start)
        rts

; Ch 4 (SegaPCM Drums): fast 1:1 12,517 Hz add (d7.w = 125 or 126)
rt2_mix_fast_add:
        tst.b   CH_ACTIVE(a1)
        beq.s   .mf_rt
        move.w  CH_POS_INT(a1),d2
        move.l  CH_SAMP_LEN(a1),d6
        sub.w   d2,d6
        ble.s   .mf_end
        movea.l CH_SAMP_PTR(a1),a0
        adda.w  d2,a0
        cmp.w   d7,d6
        blo.s   .mf_sl
        cmpi.w  #126,d7
        bne.s   .mf_fl5
        moveq   #20,d4                  ; 21 x 6 = 126 (Mono)
.mf_fl6:
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        dbra    d4,.mf_fl6
        bra.s   .mf_save
.mf_fl5:
        moveq   #24,d4                  ; 25 x 5 = 125 (Stereo)
.mf_fl5l:
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        dbra    d4,.mf_fl5l
.mf_save:
        add.w   d7,CH_POS_INT(a1)
.mf_rt: rts
.mf_sl:
        subq.w  #1,d6
.mf_lp:
        move.b  (a0)+,d0
        add.b   d0,(a3)+
        dbra    d6,.mf_lp
.mf_end:
        clr.b   CH_ACTIVE(a1)
        rts

; Ch 5 (Dedicated SegaPCM SFX): 1:1 add with CORRECT signed saturation clamp (smi!)
rt2_mix_sfx_clamp:
        tst.b   CH_ACTIVE(a1)
        beq.s   .ms_rt
        move.w  CH_POS_INT(a1),d2
        move.l  CH_SAMP_LEN(a1),d6
        sub.w   d2,d6
        ble.s   .ms_end
        movea.l CH_SAMP_PTR(a1),a0
        adda.w  d2,a0
        cmp.w   d7,d6
        blo.s   .ms_sl
        move.w  d7,d4
        subq.w  #1,d4
.ms_fl:
        move.b  (a0)+,d0
        add.b   (a3),d0
        bvc.s   .ms_o1
        smi     d0                      ; overflow pos -> N=1 -> $ff; neg -> N=0 -> $00
        eori.b  #$80,d0                 ; -> $7f (+127) or $80 (-128)!
.ms_o1: move.b  d0,(a3)+
        dbra    d4,.ms_fl
        add.w   d7,CH_POS_INT(a1)
.ms_rt: rts
.ms_sl:
        subq.w  #1,d6
.ms_lp:
        move.b  (a0)+,d0
        add.b   (a3),d0
        bvc.s   .ms_o2
        smi     d0
        eori.b  #$80,d0
.ms_o2: move.b  d0,(a3)+
        dbra    d6,.ms_lp
.ms_end:
        clr.b   CH_ACTIVE(a1)
        clr.b   RT_2MB_EXT+(rt2_sfx_prio-rt2_start)
        rts

; Stereo wing output: (a3) stride 2 <- (a5)+ [MIX_CENTER] + Ch 2/3 (125 frames)
rt2_mix_wing:
        tst.b   CH_ACTIVE(a1)
        beq.s   .mw_copy
        movea.l CH_SAMP_PTR(a1),a0
        move.w  CH_POS_FRAC(a1),d0
        move.w  CH_STEP_FRAC(a1),d1
        move.w  CH_POS_INT(a1),d2
        move.w  CH_STEP_INT(a1),d3
        move.l  CH_SAMP_LEN(a1),d5
        move.w  d3,d6
        addq.w  #1,d6
        mulu.w  #125,d6
        add.w   d2,d6
        bcs.s   .mw_sl
        cmp.w   d5,d6
        bhs.s   .mw_sl
        moveq   #24,d7
.mw_fl:
        move.b  (a0,d2.w),d6
        add.b   (a5)+,d6
        move.b  d6,0(a3)
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   (a5)+,d6
        move.b  d6,2(a3)
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   (a5)+,d6
        move.b  d6,4(a3)
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   (a5)+,d6
        move.b  d6,6(a3)
        add.w   d1,d0
        addx.w  d3,d2
        move.b  (a0,d2.w),d6
        add.b   (a5)+,d6
        move.b  d6,8(a3)
        add.w   d1,d0
        addx.w  d3,d2
        lea     10(a3),a3
        dbra    d7,.mw_fl
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
        rts
.mw_copy:
        moveq   #24,d7
.mw_cl:
        move.b  (a5)+,0(a3)
        move.b  (a5)+,2(a3)
        move.b  (a5)+,4(a3)
        move.b  (a5)+,6(a3)
        move.b  (a5)+,8(a3)
        lea     10(a3),a3
        dbra    d7,.mw_cl
        rts
.mw_sl:
        moveq   #124,d7
.mw_sp:
        cmp.w   d5,d2
        blo.s   .mw_ok
        move.l  CH_LOOP_LEN(a1),d6
        beq.s   .mw_end
        sub.w   d5,d2
        movea.l CH_LOOP_PTR(a1),a0
        move.l  a0,CH_SAMP_PTR(a1)
        move.l  d6,d5
        move.l  d6,CH_SAMP_LEN(a1)
        cmp.w   d5,d2
        blo.s   .mw_ok
        moveq   #0,d2
.mw_ok:
        move.b  (a0,d2.w),d6
        add.b   (a5)+,d6
        move.b  d6,(a3)
        addq.l  #2,a3
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.mw_sp
        move.w  d0,CH_POS_FRAC(a1)
        move.w  d2,CH_POS_INT(a1)
        rts
.mw_end:
        clr.b   CH_ACTIVE(a1)
.mw_rm:
        move.b  (a5)+,(a3)
        addq.l  #2,a3
        dbra    d7,.mw_rm
        rts
        even
; ---------------------------------------------------------------------------
; Music Select live [A] audio quality toggle (RT_2MB_EXT only)
; ---------------------------------------------------------------------------
rt2_mussel_init:
        lea     $007378.w,a0
        jsr     $001b38.w
        move.b  $0075c8.w,RT_2MB_EXT+(rt2_a_prev-rt2_start)
rt2_mussel_draw:
        movem.l d0-d7/a0-a6,-(sp)
        tst.w   RT_BASE+(rt_has_dma-rt_start)
        beq.s   .md_done
        ; Erase 8 scanlines (y=190..197) on visible buffer a5 with brown col 1
        lea     190*160(a5),a0
        move.l  #$ffff0000,d1
        move.w  #159,d0
.md_clr:
        move.l  d1,(a0)+
        clr.l   (a0)+
        dbra    d0,.md_clr
        moveq   #0,d0
        move.b  RT_2MB_EXT+(rt2_aud_mode-rt2_start),d0
        andi.w  #3,d0
        add.w   d0,d0
        lea     rt2_ms_aud_tbl(pc),a0
        adda.w  (a0,d0.w),a0
        jsr     $001b38.w
.md_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

rt2_mussel_poll1:
        bsr.s   rt2_mussel_check_a
        cmpi.b  #$32,$007870.w
        rts

rt2_mussel_poll2:
        bsr.s   rt2_mussel_check_a
        tst.b   $0075e3.w
        rts

rt2_mussel_check_a:
        tst.w   RT_BASE+(rt_has_dma-rt_start)
        beq.s   .mc_ret
        tst.b   $0075c8.w               ; ST scancode $1e ('A') in $75aa key matrix
        bne.s   .mc_down
        clr.b   RT_2MB_EXT+(rt2_a_prev-rt2_start)
        rts
.mc_down:
        tst.b   RT_2MB_EXT+(rt2_a_prev-rt2_start)
        bne.s   .mc_ret
        st.b    RT_2MB_EXT+(rt2_a_prev-rt2_start)
        movem.l d0-d7/a0-a6,-(sp)
        ; Cycle 0(YM)->1(6kM)->2(12kM)->3(12kS)->0(YM)
        move.b  RT_2MB_EXT+(rt2_aud_mode-rt2_start),d0
        addq.b  #1,d0
        andi.b  #3,d0
        move.b  d0,RT_2MB_EXT+(rt2_aud_mode-rt2_start)
        ; Stop current music cleanly in User mode (triggers $1fb2)
        movem.l d5/a5,-(sp)
        moveq   #0,d7
        moveq   #-1,d2
        jsr     $001fb2.w
        movem.l (sp)+,d5/a5
        ; Reconfigure DMA engine atomically in Supervisor mode
        trap    #0
        move.w  #$2700,sr
        bsr.w   rt2_stop_dma
        tst.b   RT_2MB_EXT+(rt2_aud_mode-rt2_start)
        beq.s   .mc_nodma
        bsr.w   rt2_audio_init
.mc_nodma:
        move.w  #$0300,sr
        ; Restart highlighted Music Select preview track (d5 + 2) live
        movem.l d5/a5,-(sp)
        move.w  d5,d7
        addq.w  #2,d7
        moveq   #0,d2
        jsr     $001fb2.w
        movem.l (sp)+,d5/a5
        bsr.w   rt2_mussel_draw
        movem.l (sp)+,d0-d7/a0-a6
.mc_ret:
        rts

rt2_ms_aud_tbl:
        dc.w    rt2_ms_a0-rt2_ms_aud_tbl, rt2_ms_a1-rt2_ms_aud_tbl
        dc.w    rt2_ms_a2-rt2_ms_aud_tbl, rt2_ms_a3-rt2_ms_aud_tbl
rt2_ms_a0:      dc.b    $1f,$87,190,$83,"PRESS A ? AUDIO YM2149 OFF",0
rt2_ms_a1:      dc.b    $1f,$87,190,$83,"PRESS A ? AUDIO 6KHZ MONO",0
rt2_ms_a2:      dc.b    $1f,$87,190,$83,"PRESS A ? AUDIO 12KHZ MONO",0
rt2_ms_a3:      dc.b    $1f,$86,190,$83,"PRESS A ? AUDIO 12KHZ STEREO",0
        even

; ---------------------------------------------------------------------------
; JagPad 3-button polling (Supervisor VBL) + input merge + in-race [P]/[A]
;   Fire B = Gas (bit 0), Fire A = Brake (bit 1), Fire C = Turbo (bit 7+0)
;   D-pad  = Left (bit 2), Right (bit 3), Up (bit 0), Down (bit 1)
;   Pause  = pause/resume, Option = live audio mode cycle
; ---------------------------------------------------------------------------
rt2_poll_jagpad:
        tst.b   RT_2MB_EXT+(rt2_has_jagpad-rt2_start)
        beq.w   .pj_ret
        movem.l d0-d2,-(sp)
        move.w  #$fffe,$ffff9202.w      ; row 0: D-pad + Fire A + Pause
        move.w  $ffff9202.w,d1
        move.w  $ffff9200.w,d2
        move.w  d1,d0
        andi.w  #$0300,d0               ; Up+Down both low => floating/absent
        beq.w   .pj_clr
        move.w  d1,d0
        andi.w  #$0c00,d0               ; Left+Right both low => floating/absent
        beq.w   .pj_clr
        moveq   #0,d0
        btst    #10,d1                  ; Left (active low)
        bne.s   .pj_nl
        bset    #2,d0
.pj_nl: btst    #11,d1                  ; Right (active low)
        bne.s   .pj_nr
        bset    #3,d0
.pj_nr: btst    #8,d1                   ; Up = Gas (active low)
        bne.s   .pj_nu
        bset    #0,d0
.pj_nu: btst    #9,d1                   ; Down = Brake (active low)
        bne.s   .pj_nd
        bset    #1,d0
.pj_nd: btst    #1,d2                   ; Fire A = Brake (active low)
        bne.s   .pj_na
        bset    #1,d0
.pj_na: btst    #0,d2                   ; Pause (active low)
        seq     RT_2MB_EXT+(rt2_jp_pause-rt2_start)
        move.w  #$fffd,$ffff9202.w      ; row 1: Fire B = Gas
        move.w  $ffff9200.w,d2
        btst    #1,d2
        bne.s   .pj_nb
        bset    #0,d0
.pj_nb: move.w  #$fffb,$ffff9202.w      ; row 2: Fire C = Turbo (+ Gas if not braking)
        move.w  $ffff9200.w,d2
        btst    #1,d2
        bne.s   .pj_nc
        bset    #7,d0
        btst    #1,d0
        bne.s   .pj_nc
        bset    #0,d0
.pj_nc: move.w  #$fff7,$ffff9202.w      ; row 3: Option = Audio toggle
        move.w  $ffff9200.w,d2
        btst    #1,d2
        seq     RT_2MB_EXT+(rt2_jp_opt-rt2_start)
        move.w  #$fffe,$ffff9202.w      ; restore row 0
        move.b  d0,RT_2MB_EXT+(rt2_jp_joy-rt2_start)
        movem.l (sp)+,d0-d2
.pj_ret:
        rts
.pj_clr:
        clr.b   RT_2MB_EXT+(rt2_jp_joy-rt2_start)
        clr.b   RT_2MB_EXT+(rt2_jp_pause-rt2_start)
        clr.b   RT_2MB_EXT+(rt2_jp_opt-rt2_start)
        movem.l (sp)+,d0-d2
        rts

rt2_jagpad_in:
        move.b  $007641.l,d0
        or.b    RT_2MB_EXT+(rt2_jp_joy-rt2_start),d0
        move.b  d0,d1
        rts

rt2_inrace_keys:
        bsr.w   rt2_inrace_check_a
        tst.b   (SHC_CFG_ADDR+10).l     ; Test Drive active? Delegate to hk_pause!
        beq.s   .ik_std
        jmp     SHC_HOOK_BASE+(hk_pause-shc_hooks_start)
.ik_std:
        tst.b   $0075c3.w               ; [P] scancode $19
        bne.s   .ik_pause
        tst.b   RT_2MB_EXT+(rt2_jp_pause-rt2_start)
        bne.s   .ik_pause
        tst.b   $0075ab.l               ; stock [ESC] pause
        bne.s   .ik_esc
        rts
.ik_esc:
        jmp     $0026e6.w
.ik_pause:
        move.b  $007875.w,d0
        move.w  d0,-(sp)
        clr.b   $007875.w
        st.b    RT_2MB_EXT+(rt2_paused-rt2_start)
        movem.l d0-d7/a0-a4,-(sp)
        moveq   #0,d0
        moveq   #1,d6
        moveq   #0,d7
        jsr     $002010.w
        movem.l (sp)+,d0-d7/a0-a4
.ip_r1: tst.b   $0075c3.w
        bne.s   .ip_r1
        tst.b   RT_2MB_EXT+(rt2_jp_pause-rt2_start)
        bne.s   .ip_r1
.ip_wt: bsr.s   rt2_inrace_check_a
        tst.b   $0075c3.w
        bne.s   .ip_r2
        tst.b   RT_2MB_EXT+(rt2_jp_pause-rt2_start)
        beq.s   .ip_wt
.ip_r2: tst.b   $0075c3.w
        bne.s   .ip_r2
        tst.b   RT_2MB_EXT+(rt2_jp_pause-rt2_start)
        bne.s   .ip_r2
        clr.b   RT_2MB_EXT+(rt2_paused-rt2_start)
        move.w  (sp)+,d0
        move.b  d0,$007875.w
        rts

rt2_inrace_check_a:
        tst.w   RT_BASE+(rt_has_dma-rt_start)
        beq.s   .ia_ret
        tst.b   $0075c8.w               ; [A] scancode $1e
        bne.s   .ia_dn
        tst.b   RT_2MB_EXT+(rt2_jp_opt-rt2_start)
        bne.s   .ia_dn
        clr.b   RT_2MB_EXT+(rt2_a_prev-rt2_start)
        rts
.ia_dn: tst.b   RT_2MB_EXT+(rt2_a_prev-rt2_start)
        bne.s   .ia_ret
        st.b    RT_2MB_EXT+(rt2_a_prev-rt2_start)
        movem.l d0-d7/a0-a6,-(sp)
        move.b  RT_2MB_EXT+(rt2_aud_mode-rt2_start),d0
        addq.b  #1,d0
        andi.b  #3,d0
        move.b  d0,RT_2MB_EXT+(rt2_aud_mode-rt2_start)
        moveq   #0,d7
        moveq   #-1,d2
        jsr     $001fb2.w
        trap    #0
        move.w  #$2700,sr
        bsr.w   rt2_stop_dma
        tst.b   RT_2MB_EXT+(rt2_aud_mode-rt2_start)
        beq.s   .ia_nodma
        bsr.w   rt2_audio_init
.ia_nodma:
        move.w  #$0300,sr
        move.w  RT_2MB_EXT+(rt2_last_song-rt2_start),d7
        beq.s   .ia_done
        cmpi.w  #7,d7
        bhi.s   .ia_done
        moveq   #0,d2
        jsr     $001fb2.w
.ia_done:
        movem.l (sp)+,d0-d7/a0-a6
.ia_ret:
        rts
        even
rt2_end:
        endc

; ---------------------------------------------------------------------------
; Loader data & BSS (discarded when GAME loads over $000900)
; ---------------------------------------------------------------------------
        section data
fn_dir:         dc.b    "FILES\SHOGRAFX.DIR",0
fn_parent:      dc.b    "..",0
fn_gam:         dc.b    "FILES\HANGON.GAM",0
fn_dat:         dc.b    "FILES\SHOGRAFX.DAT",0
fn_courses_dir: dc.b    "COURSES",0
fn_test_shc:    dc.b    "COURSES\_TEST.SHC",0
fn_editor:      dc.b    "EDITOR.TOS",0
ed_cmd:         dc.b    4,"MENU",0
ed_env:         dc.b    0,0
msg_load_err:   dc.b    13,10,"Super Hang-On: failed to load FILES\*",13,10,0
msg_mem_err:    dc.b    13,10,"Super Hang-On: loader TPA too high for 1 MB RAM",13,10,0

        ifd     ARCADE_2MB
fn_ext_lo:      dc.b    "FILES\SHOEXTLO.DAT",0
fn_ext_hi:      dc.b    "FILES\SHOEXTHI.DAT",0
fn_mus:         dc.b    "FILES\SHOMUS.DAT",0
fn_logo:        dc.b    "FILES\SHOLOGO.DAT",0
fn_arcade_shc:  dc.b    "COURSES\ARCADE.SHC",0
msg_ram2m_err:  dc.b    13,10,"Super Hang-On 2MB Arcade Edition",13,10,"requires at least 2 MB of RAM.",13,10,"Please run v1.1 on 1 MB machines.",13,10,0
str_bm_title:   dc.b    "SUPER HANG-ON",0
str_bm_sub:     dc.b    "ARCADE 2MB EDITION - DAD PRG V2.0",0
str_bm_hint:    dc.b    "UP/DN+RET [1-5] [C] [E] [A]:AUD",0
str_bm_credit:  dc.b    "ENHANCED BY DAD PRG V2.0",0
        even
bm_aud_strs:
        dc.w    s_aud0-bm_aud_strs, s_aud1-bm_aud_strs, s_aud2-bm_aud_strs, s_aud3-bm_aud_strs
s_aud0: dc.b    "[A] AUDIO: YM2149 (OFF)",0
s_aud1: dc.b    "[A] AUDIO: 6KHZ MONO   ",0
s_aud2: dc.b    "[A] AUDIO: 12KHZ MONO  ",0
s_aud3: dc.b    "[A] AUDIO: 12KHZ STEREO",0
        else
str_bm_title:   dc.b    "SUPER HANG-ON",0
str_bm_sub:     dc.b    "ENHANCED EDITION  V1.1",0
str_bm_hint:    dc.b    "UP/DN + RETURN   [1-4] [C] [E]",0
str_bm_credit:  dc.b    "ENHANCED BY DAD PRG V1.1",0
        endc
        even
        ifd     ARCADE_2MB
bm_items:
        dc.w    s_bm0-bm_items, s_bm1-bm_items, s_bm2-bm_items, s_bm3-bm_items, s_bm4-bm_items
s_bm0:  dc.b    "1.  PLAY ARCADE EDITION",0
s_bm1:  dc.b    "2.  PLAY ORIGINAL ST COURSES",0
s_bm2:  dc.b    "3.  PLAY CUSTOM COURSES",0
s_bm3:  dc.b    "4.  TRACK EDITOR",0
s_bm4:  dc.b    "5.  EXIT TO DESKTOP",0
        else
bm_items:
        dc.w    s_bm0-bm_items, s_bm1-bm_items, s_bm2-bm_items, s_bm3-bm_items
s_bm0:  dc.b    "1.  PLAY ENHANCED GAME",0
s_bm1:  dc.b    "2.  PLAY CUSTOM COURSES",0
s_bm2:  dc.b    "3.  TRACK EDITOR",0
s_bm3:  dc.b    "4.  EXIT TO DESKTOP",0
        endc

str_cb_hdr_c:   dc.b    "CUSTOM COURSES (COURSES\*.SHC)",0
str_cb_hdr_a:   dc.b    "CUSTOM COURSES (A:\*.SHC)",0
str_cb_none:    dc.b    "NO .SHC PACKS FOUND",0
str_cb_hint:    dc.b    "RET:PLAY  [A/C]:DRIVE  ESC:BACK",0
str_glob_c:     dc.b    "COURSES\*.SHC",0
str_glob_a:     dc.b    "A:\COURSES\*.SHC",0
str_glob_ar:    dc.b    "A:\*.SHC",0
str_pfx_c:      dc.b    "COURSES\",0
str_pfx_a:      dc.b    "A:\COURSES\",0
str_pfx_ar:     dc.b    "A:\",0

        even
menu_pal:
        dc.w    $0000,$0550,$0777,$0346,$0600,$0556,$0550,$0777
        dc.w    $0003,$0334,$0005,$0556,$0346,$0420,$0030,$0563

; 5x7 column-major bitmap font for ASCII $20..'_' (bit 0 = top row, bit 6 = bottom)
bm_font5:
        dc.b $00,$00,$00,$00,$00 ; ' '
        dc.b $00,$00,$5f,$00,$00 ; '!'
        dc.b $00,$07,$00,$07,$00 ; '"'
        dc.b $14,$7f,$14,$7f,$14 ; '#'
        dc.b $24,$2a,$7f,$2a,$12 ; '$'
        dc.b $23,$13,$08,$64,$62 ; '%'
        dc.b $36,$49,$55,$22,$50 ; '&'
        dc.b $00,$05,$03,$00,$00 ; '''
        dc.b $00,$1c,$22,$41,$00 ; '('
        dc.b $00,$41,$22,$1c,$00 ; ')'
        dc.b $14,$08,$3e,$08,$14 ; '*'
        dc.b $08,$08,$3e,$08,$08 ; '+'
        dc.b $00,$50,$30,$00,$00 ; ','
        dc.b $08,$08,$08,$08,$08 ; '-'
        dc.b $00,$60,$60,$00,$00 ; '.'
        dc.b $20,$10,$08,$04,$02 ; '/'
        dc.b $3e,$51,$49,$45,$3e ; '0'
        dc.b $00,$42,$7f,$40,$00 ; '1'
        dc.b $42,$61,$51,$49,$46 ; '2'
        dc.b $21,$41,$45,$4b,$31 ; '3'
        dc.b $18,$14,$12,$7f,$10 ; '4'
        dc.b $27,$45,$45,$45,$39 ; '5'
        dc.b $3c,$4a,$49,$49,$30 ; '6'
        dc.b $01,$71,$09,$05,$03 ; '7'
        dc.b $36,$49,$49,$49,$36 ; '8'
        dc.b $06,$49,$49,$29,$1e ; '9'
        dc.b $00,$36,$36,$00,$00 ; ':'
        dc.b $00,$56,$36,$00,$00 ; ';'
        dc.b $08,$14,$22,$41,$00 ; '<'
        dc.b $14,$14,$14,$14,$14 ; '='
        dc.b $00,$41,$22,$14,$08 ; '>'
        dc.b $02,$01,$51,$09,$06 ; '?'
        dc.b $32,$49,$79,$41,$3e ; '@'
        dc.b $7e,$11,$11,$11,$7e ; 'A'
        dc.b $7f,$49,$49,$49,$36 ; 'B'
        dc.b $3e,$41,$41,$41,$22 ; 'C'
        dc.b $7f,$41,$41,$22,$1c ; 'D'
        dc.b $7f,$49,$49,$49,$41 ; 'E'
        dc.b $7f,$09,$09,$09,$01 ; 'F'
        dc.b $3e,$41,$49,$49,$7a ; 'G'
        dc.b $7f,$08,$08,$08,$7f ; 'H'
        dc.b $00,$41,$7f,$41,$00 ; 'I'
        dc.b $20,$40,$41,$3f,$01 ; 'J'
        dc.b $7f,$08,$14,$22,$41 ; 'K'
        dc.b $7f,$40,$40,$40,$40 ; 'L'
        dc.b $7f,$02,$0c,$02,$7f ; 'M'
        dc.b $7f,$04,$08,$10,$7f ; 'N'
        dc.b $3e,$41,$41,$41,$3e ; 'O'
        dc.b $7f,$09,$09,$09,$06 ; 'P'
        dc.b $3e,$41,$51,$21,$5e ; 'Q'
        dc.b $7f,$09,$19,$29,$46 ; 'R'
        dc.b $46,$49,$49,$49,$31 ; 'S'
        dc.b $01,$01,$7f,$01,$01 ; 'T'
        dc.b $3f,$40,$40,$40,$3f ; 'U'
        dc.b $1f,$20,$40,$20,$1f ; 'V'
        dc.b $3f,$40,$38,$40,$3f ; 'W'
        dc.b $63,$14,$08,$14,$63 ; 'X'
        dc.b $07,$08,$70,$08,$07 ; 'Y'
        dc.b $61,$51,$49,$45,$43 ; 'Z'
        dc.b $00,$7f,$41,$41,$00 ; '['
        dc.b $02,$04,$08,$10,$20 ; '\'
        dc.b $00,$41,$41,$7f,$00 ; ']'
        dc.b $04,$02,$01,$02,$04 ; '^'
        dc.b $40,$40,$40,$40,$40 ; '_'
        even

        section bss
hw_vdo:         ds.l    1
hw_mch:         ds.l    1
hw_cpu:         ds.l    1
hw_phystop:     ds.l    1
hw_has_blt:     ds.w    1
hw_has_dma:     ds.w    1
ldr_tpa_end:    ds.l    1
ldr_gam_src:    ds.l    1
ldr_dat_src:    ds.l    1
ldr_dat_len:    ds.l    1
ldr_is_2mb:     ds.w    1
ldr_scr:        ds.l    1
ldr_saved_pal:  ds.w    16
ldr_menu_sel:   ds.w    1
ldr_cb_sel:     ds.w    1
ldr_cb_cnt:     ds.w    1
ldr_drive_a:    ds.b    1
ldr_drive_a_root: ds.b  1
ldr_use_shc:    ds.b    1
ldr_test_mode:  ds.b    1
ldr_has_slot3:  ds.b    1
ldr_pal_saved:  ds.b    1
        even
ldr_dir_buf:    ds.b    DIR_MAX_SZ
ldr_shc_hdr:    ds.b    SHC_HDR_SZ
ldr_shc_buf:    ds.b    SHC_MAX_SZ
ldr_slot3_buf:  ds.b    1120
ldr_cb_list:    ds.b    SHC_MAX_FILES*32
ldr_dta:        ds.b    44
ldr_path_buf:   ds.b    64
ldr_tmp_str:    ds.b    16
        ifd     ARCADE_2MB
ldr_aud_mode:   ds.b    1
ldr_has_logo:   ds.b    1
        even
ldr_logo_buf:   ds.b    LOGO_MAX_SZ
        endc
        end
