; ---------------------------------------------------------------------------
; Super Hang-On Enhanced — Clean GEMDOS Loader & Resident Runtime (v1.0)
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
;   - Discreet title-screen credit: ENHANCED BY DAD PRG V1.0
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
M10_LUT_BASE    equ     $0e2700         ; 2,304 B (9x256 B) road_setup (d0*m+5)//10 LUT ($0e2700..$0e2fff)
STEEP_LUT_BASE  equ     $0e3000         ; 1,024 B (256x4 B) road_interp steep DDA LUT ($0e3000..$0e33ff)
M4_LUT_BASE     equ     $0e3400         ; 1 KB byte->4-plane mask LUT ($0e3400..$0e37ff)
DIRTY_BUF_BASE  equ     $0e3800         ; 2 KB free ST-RAM for 3-buffer dirty rect tables
DIRTY_MAX_RECTS equ     32              ; 32 rects * 4 B = 128 B per buffer (384 B total)

GAME_BASE       equ     $000900
GAME_SIZE       equ     285184          ; $45a00 bytes
CHUNK_BASE      equ     $04828e
CHUNK_MAX_END   equ     $0a5800
STAGE_1M_GAM    equ     $0a5800         ; 1 MB staging for HANGON.GAM ($0a5800..$0eb200 < RT_BASE $0ec000!)
STAGE_2M_GAM    equ     $100000         ; 2 MB+ staging for HANGON.GAM
STAGE_2M_DAT    equ     $150000         ; 2 MB+ staging for SHOGRAFX.DAT
DAT_MAX_SZ      equ     $05f000         ; max SHOGRAFX.DAT size (380,680 B actual)
DIR_MAX_SZ      equ     512             ; 34 * 14 + 4 = 480 B actual (frees 512 B in RT_BASE)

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

        ; Load FILES\SHOGRAFX.DIR into BSS buffer
        lea     fn_dir(pc),a0
        lea     ldr_dir_buf,a1
        move.l  #DIR_MAX_SZ,d0
        bsr.w   gemdos_load
        tst.l   d0
        ble.w   load_fail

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
        move.l  #STAGE_2M_DAT,ldr_dat_src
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

        ; Hand off permanently to Supervisor mode & relocated RT_BASE runtime
        pea     install_rt_and_boot(pc)
        move.w  #$26,-(sp)              ; Supexec
        trap    #14
        addq.l  #6,sp

load_fail:
        lea     msg_load_err(pc),a0
        bra.s   die_msg
mem_fail:
        lea     msg_mem_err(pc),a0
die_msg:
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
        lea     RT_BASE,a1
        moveq   #0,d0
.clr_free:
        cmpa.l  a1,a0
        bhs.s   .free_ok
        move.l  d0,(a0)+
        bra.s   .clr_free
.free_ok:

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
        bsr.w   rt_build_preshifts
        bsr.w   rt_convert_all_sprites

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

        ; Initialize Phase 2D/2E state
        clr.b   RT_BASE+(rt_tc_odd-rt_start)
        clr.l   RT_BASE+(rt_rival_zmask-rt_start)
        clr.b   RT_BASE+(rt_tb_on-rt_start)
        clr.b   RT_BASE+(rt_tb_hw-rt_start)
        clr.b   RT_BASE+(rt_tb_latched-rt_start)
        st.b    RT_BASE+(rt_tb_ready-rt_start)
        move.b  #1,RT_BASE+(rt_tb_draw-rt_start)

        ; 12. Flush 68020-060 I+D caches & enter Super Hang-On at $000900
        bsr.w   rt_cflush_sup
        move.b  #$ff,$00753c.w          ; mark all assets preloaded
        jmp     GAME_BASE

; ---------------------------------------------------------------------------
; Boot-time pre-shifted rival bike generator
; ---------------------------------------------------------------------------
rt_build_preshifts:
        movem.l d0-d7/a0-a6,-(sp)

        ; Select pool base & shift mode (1 MB: 2-px 4 shifts; 2 MB+: 1-px 8 shifts)
        lea     CHUNK_BASE,a5
        move.l  rt_dat_len(pc),d0
        addq.l  #1,d0
        andi.l  #$fffffffe,d0
        adda.l  d0,a5                   ; even-aligned start of 1 MB free RAM
        moveq   #4,d6                   ; shift_count = 4 (0, 2, 4, 6)
        moveq   #2,d5                   ; shift_step = 2
        clr.w   RT_BASE+(rt_preshift_mode-rt_start)
        move.w  rt_is_2mb(pc),d0
        beq.s   .bp_pool_ok
        lea     STAGE_2M_GAM,a5         ; $100000+ free after step 5 & 6 copies
        moveq   #8,d6                   ; shift_count = 8 (0..7)
        moveq   #1,d5                   ; shift_step = 1
        move.w  #1,RT_BASE+(rt_preshift_mode-rt_start)
.bp_pool_ok:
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
        move.w  #$2700,sr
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
        move.w  #$2700,sr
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
        move.w  #$2700,sr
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
        dc.b    $16,$88,$17,$81,"ENHANCED BY DAD PRG V1;0",0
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
        ; 1-px mode (2 MB+): 8 shifts (0..7)
        move.w  d1,d2
        andi.w  #7,d2                   ; shift_idx = 0..7
        move.w  d2,d3                   ; pixel shift bit = 0..7
        asr.w   #3,d1                   ; x_col = floor(X / 8)
        move.w  (sp)+,d0                ; table idx
        lsl.w   #3,d0                   ; * 8 shifts
        add.w   d2,d0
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
        move.l  a5,d0
        btst    #0,d0
        bne.s   .hb_blt_chk_odd
        cmpi.w  #10,d7
        bhs.w   .hb_blt_ev
        bra.s   .hb_cpu_disp
.hb_blt_chk_odd:
        cmpi.w  #8,d7
        bhs.w   .hb_blt_odd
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
        move.w  6(sp),RT_BASE+(rt_spr_pcols-rt_start)
        move.w  d7,d0
        add.w   d0,d0
        move.w  d0,d1
        lsl.w   #2,d0
        add.w   d1,d0                   ; vis_h * 10
        move.w  d0,RT_BASE+(rt_spr_vis10-rt_start)
        move.w  d7,d6                   ; d6 = vis_h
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
        cmpi.w  #10,d4
        bhs.s   .be_blit
        ; Short trimmed even column CPU fallback (no extra regs/stack)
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
.be_blit:
        tst.b   $fffffa1b.w
        beq.s   .be_hog
        cmpi.w  #20,d4
        bls.s   .be_hog
        bsr.w   rt_blit_8pass_nh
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

.hb_blt_odd:
        move.w  6(sp),RT_BASE+(rt_spr_pcols-rt_start)
        move.w  d7,d0
        add.w   d0,d0
        move.w  d0,d1
        lsl.w   #2,d0
        add.w   d1,d0                   ; vis_h * 10
        move.w  d0,RT_BASE+(rt_spr_vis10-rt_start)
        move.w  d7,d6                   ; d6 = vis_h
        trap    #0
        clr.w   BLT_SRC_XINC.w          ; forward shift (>= 0)
        move.w  #10,BLT_SRC_YINC.w      ; X_COUNT=2 NFSR=1 skips SRC_XINC -> +10/row
        move.l  #$00ffffff,BLT_ENDMASK1.w
        move.w  #$ff00,BLT_ENDMASK3.w
        move.w  #8,BLT_DST_XINC.w       ; word 0 -> word 1
        move.w  #152,BLT_DST_YINC.w     ; word 1 -> next row word 0 (+8+152 = +160)
        move.w  #2,BLT_X_COUNT.w
        move.b  #2,BLT_HOP.w
        move.b  #$48,BLT_SKEW.w         ; NFSR=1, SKEW=8
.bo_col:
        cmpi.w  #2,d2
        blo.w   .be_exit
        cmp.w   rt_spr_pcols(pc),d5
        bhs.w   .be_exit
        movea.l a0,a6
        adda.w  rt_spr_vis10(pc),a6     ; a6 = col end ptr
        lea     (a6,a2.w),a1
        move.l  a1,d7                   ; d7 = next_a0
        lea     -1(a5),a1               ; a1 = even_dst (word 0 plane 0)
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
        cmpi.w  #8,d4
        bhs.w   .bo_blit
        ; Short trimmed odd column CPU fallback (spills d6-d7 cleanly on SSP)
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
        cmpi.w  #12,d4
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
        lea     BLT_SRC_ADDR.w,a6
        moveq   #-128,d0                ; non-HOG start (byte = $80, <= 0.5 scanline bus hold)
        move.b  #1,23(a6)               ; OP = AND (mask)
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
.b8_w0: bset.b  #7,24(a6)
        nop
        bne.s   .b8_w0
        addq.l  #2,a1
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
.b8_w1: bset.b  #7,24(a6)
        nop
        bne.s   .b8_w1
        addq.l  #2,a1
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
.b8_w2: bset.b  #7,24(a6)
        nop
        bne.s   .b8_w2
        addq.l  #2,a1
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
.b8_w3: bset.b  #7,24(a6)
        nop
        bne.s   .b8_w3
        move.b  #7,23(a6)               ; OP = OR (planes 3 -> 0)
        addq.l  #8,a0
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
.b8_w4: bset.b  #7,24(a6)
        nop
        bne.s   .b8_w4
        subq.l  #2,a0
        subq.l  #2,a1
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
.b8_w5: bset.b  #7,24(a6)
        nop
        bne.s   .b8_w5
        subq.l  #2,a0
        subq.l  #2,a1
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
.b8_w6: bset.b  #7,24(a6)
        nop
        bne.s   .b8_w6
        subq.l  #2,a0
        subq.l  #2,a1
        move.l  a0,(a6)
        move.l  a1,14(a6)
        move.w  d4,20(a6)
        move.b  d0,24(a6)
.b8_w7: bset.b  #7,24(a6)
        nop
        bne.s   .b8_w7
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
        tst.b   $fffffa1b.w
        bne.s   .cb_snh
        move.w  d4,d2
.cb_sch:
        moveq   #40,d3                  ; bottom border: 40-row HOG <= 0.40 ms
        cmp.w   d3,d2
        bhs.s   .cb_sch_go
        move.w  d2,d3
.cb_sch_go:
        move.w  #20,BLT_X_COUNT.w
        move.w  d3,BLT_Y_COUNT.w
        move.b  #$c0,d0
        or.b    d7,d0
        move.b  d0,BLT_LINE_NUM.w
        sub.w   d3,d2
        bhi.s   .cb_sch
        dbra    d5,.cb_sp_lp
        bra.s   .cb_grass
.cb_snh:
        move.w  #20,BLT_X_COUNT.w
        move.w  d4,BLT_Y_COUNT.w
        move.b  #$80,d0
        or.b    d7,d0
        move.b  d0,BLT_LINE_NUM.w       ; Timer B active: non-HOG (<= 0.5 scanline)
.cb_sw:
        bset.b  #7,BLT_LINE_NUM.w       ; preserves halftone line in bits 3..0
        nop
        bne.s   .cb_sw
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

; Clear Planes 2 (a1) and 3 (2(a1)), height d1.w, adaptive HOG/non-HOG
.cb_p23_blit:
        move.l  a1,BLT_DST_ADDR.w
        move.w  d1,BLT_Y_COUNT.w
        tst.b   $fffffa1b.w
        beq.s   .cb_p23_hog
        cmpi.w  #10,d1
        bls.s   .cb_p23_hog
        move.b  #$80,BLT_LINE_NUM.w
.cb_p23_w0:
        bset.b  #7,BLT_LINE_NUM.w
        nop
        bne.s   .cb_p23_w0
        addq.l  #2,a1
        move.l  a1,BLT_DST_ADDR.w
        move.w  d1,BLT_Y_COUNT.w
        move.b  #$80,BLT_LINE_NUM.w
.cb_p23_w1:
        bset.b  #7,BLT_LINE_NUM.w
        nop
        bne.s   .cb_p23_w1
        rts
.cb_p23_hog:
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
        tst.b   $fffffa1b.w
        bne.s   .cb_gnh
        move.w  d4,d2
.cb_gch:
        moveq   #40,d3
        cmp.w   d3,d2
        bhs.s   .cb_gch_go
        move.w  d2,d3
.cb_gch_go:
        move.w  #20,BLT_X_COUNT.w
        move.w  d3,BLT_Y_COUNT.w
        move.b  #$c0,BLT_LINE_NUM.w
        sub.w   d3,d2
        bhi.s   .cb_gch
        dbra    d5,.cb_gr_planes
        rts
.cb_gnh:
        move.w  #20,BLT_X_COUNT.w
        move.w  d4,BLT_Y_COUNT.w
        move.b  #$80,BLT_LINE_NUM.w
.cb_gw:
        bset.b  #7,BLT_LINE_NUM.w
        nop
        bne.s   .cb_gw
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
        move.w  #$2300,sr               ; allow Timer B (ISRA bit 0) preemption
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
        sub.w   d1,d0                   ; -8,-16,...,-152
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

        ; Plain 8 MHz STE adaptive Blitter copy: HOG (6-row <= 0.48 ms) in border,
        ; non-HOG restart ($80 + bset #7) while Timer B is armed.
        movem.l d2-d3,-(sp)
        trap    #0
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
        tst.b   $fffffa1b.w
        bne.s   .hcb_nh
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
        bra.s   .hcb_done
.hcb_nh:
        move.w  #80,BLT_X_COUNT.w
        move.w  d0,BLT_Y_COUNT.w
        move.b  #$80,BLT_LINE_NUM.w     ; non-HOG start
.hcb_w:
        bset.b  #7,BLT_LINE_NUM.w
        nop
        bne.s   .hcb_w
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
rt_rival_zmask:     dc.l    0
rt_tb_addrs:        dc.l    SCREEN_DISP,SCREEN_DRAW,SCREEN_BUF3
rt_tb_hw13:         dc.w    $0f00,$0f80,$0e40
rt_tb_on:           dc.b    0
rt_tb_hw:           dc.b    0
rt_tb_latched:      dc.b    0
rt_tb_ready:        dc.b    $ff
rt_tb_draw:         dc.b    1
rt_tc_odd:          dc.b    0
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

; ---------------------------------------------------------------------------
; Loader data & BSS (discarded when GAME loads over $000900)
; ---------------------------------------------------------------------------
        section data
fn_dir:         dc.b    "FILES\SHOGRAFX.DIR",0
fn_gam:         dc.b    "FILES\HANGON.GAM",0
fn_dat:         dc.b    "FILES\SHOGRAFX.DAT",0
msg_load_err:   dc.b    13,10,"Super Hang-On: failed to load FILES\*",13,10,0
msg_mem_err:    dc.b    13,10,"Super Hang-On: loader TPA too high for 1 MB RAM",13,10,0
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
ldr_dir_buf:    ds.b    DIR_MAX_SZ
        end
