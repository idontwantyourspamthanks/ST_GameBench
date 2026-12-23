; ---------------------------------------------------------------------------
; Toyota Celica GT Rally — Clean GEMDOS Loader & Resident Runtime (v1.1)
; enhanced by dad_prg
;
; Loaded by TOS, relocates resident runtime (celica_rt) to $080000,
; preloads all 17 asset files into $100000+ when >= 2 MB RAM is present
; (falling back to safe TOS GEMDOS Fopen/Fread/Fclose on 1 MB ST/STE),
; initializes Falcon VIDEL ST-Low + DMA crossbar when on Falcon 030,
; probes Blitter (ST/TT safe), loads FILES\RALLY to $000600, patches the
; 3 disk I/O entry points, flushes 68030 I+D caches, and launches $0130C2.
;
; Notice: zero HAGA, zero Gamex, zero cracktro, zero direct FDC ($8604/$8606).
; ---------------------------------------------------------------------------

RT_BASE         equ     $080000         ; Resident runtime (below $0f8000, above game's $07ffff!)
RT_MAX_SZ       equ     $002000         ; 8 KB code+vars slot
CACHE_BASE      equ     $100000         ; 2 MB+ whole-file RAM cache ($100000..$18FFFF)
CACHE_MAX_END   equ     $190000
MAX_FILES       equ     24
RALLY_BASE      equ     $000600
RALLY_ENTRY     equ     $0130c2

; Resident state table offsets relative to rt_start (installed at RT_BASE)
; Fixed jump table at RT_BASE+$00..$17:
;   RT_BASE+$00: jmp rt_load_file       ($00224a hook)
;   RT_BASE+$08: jmp rt_save_file       ($002144 hook)
;   RT_BASE+$10: jmp rt_cflush_sup      (cookie-free 68020-060 I+D flush)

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
        lea     (a5,d0.l),sp            ; private stack inside TPA
        move.l  d0,-(sp)
        move.l  a5,-(sp)
        clr.w   -(sp)
        move.w  #$4a,-(sp)              ; Mshrink
        trap    #1
        lea     12(sp),sp

        ; Detect _VDO / _MCH / phystop / Blitter in Supervisor mode
        pea     detect_hw(pc)
        move.w  #$26,-(sp)              ; Supexec
        trap    #14
        addq.l  #6,sp

        ; Falcon 030: switch VIDEL to ST-Low compat mode (preserving PAL/NTSC & VGA/RGB)
        cmpi.l  #$00030000,hw_vdo
        bne.s   .not_fal
        move.w  #-1,-(sp)
        move.w  #88,-(sp)               ; VsetMode(-1)
        trap    #14
        addq.l  #4,sp
        andi.w  #$0030,d0               ; preserve PAL ($20) and VGA ($10)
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
.not_fal:

        ; Set ST-Low on non-Falcon colour machines
        cmpi.l  #$00030000,hw_vdo
        beq.s   .rez_ok
        clr.w   -(sp)                   ; ST-Low
        move.l  #-1,-(sp)
        move.l  #-1,-(sp)
        move.w  #5,-(sp)                ; Setscreen
        trap    #14
        lea     12(sp),sp
.rez_ok:

        ; Interactive Boot Menu (Original Game / Load Campaign / Track Editor / Car)
        ; Sets camp_on=0 (original) or loads selected .CRG into camp_hdr/camp_buf!
        clr.b   ldr_camp_on
        clr.b   ldr_camp_cnt
        clr.b   ldr_camp_sel
        clr.b   ldr_car
        bsr.w   boot_menu

        ; Copy resident runtime to RT_BASE ($080000) via Supervisor mode
        ; (ensures write succeeds regardless of TOS memory protection)
        pea     install_rt_and_boot(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp

        ; Should never return — clean Pterm0 if load failed
        pea     msg_err(pc)
        move.w  #$9,-(sp)
        trap    #1
        addq.l  #6,sp
        move.w  #$7,-(sp)
        trap    #1
        addq.l  #2,sp
        clr.w   -(sp)
        trap    #1

; ---------------------------------------------------------------------------
; detect_hw (Supervisor): fill hw_vdo, hw_mch, hw_phystop, hw_has_blt
; ---------------------------------------------------------------------------
detect_hw:
        move.l  $042e.w,hw_phystop
        clr.l   hw_vdo
        clr.l   hw_mch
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
        bne.s   .ck_lp
        move.l  d2,hw_mch
        bra.s   .ck_lp
.no_ck:
        ; Bus-error-safe Blitter probe ($ff8a3c)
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

        ; Bus-error-safe STE/TT/Falcon DMA sound probe ($ff8901)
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

        ; Enhanced Joystick Port A ($ff9200/$ff9202) — ONLY on STE, Mega STE, Falcon 030!
        ; Never touch $ff9200/$ff9202 on plain ST or TT 030.
        clr.w   hw_has_jag
        move.l  hw_mch(pc),d0
        cmpi.l  #$00010000,d0           ; STE
        beq.s   .has_jag
        cmpi.l  #$00010010,d0           ; Mega STE
        beq.s   .has_jag
        cmpi.l  #$00030000,d0           ; Falcon 030
        bne.s   .no_jag
.has_jag:
        move.w  #1,hw_has_jag
.no_jag:
        rts

; ---------------------------------------------------------------------------
; install_rt_and_boot (Supervisor):
;   1. Copy resident runtime to RT_BASE ($080000)
;   2. Load FILES\RALLY directly to $000600 (wait — save TOS vectors first!)
;   3. On 2 MB+ RAM, preload all 17 asset files into $100000+
;   4. Patch RALLY's disk I/O + crack + Falcon guard
;   5. Flush caches & jump to $0130C2!
; ---------------------------------------------------------------------------
install_rt_and_boot:
        ; 1. Record current boot drive & directory path into resident vars
        lea     rt_src(pc),a0
        lea     RT_BASE.l,a1
        move.l  #(rt_end-rt_src+3)/4-1,d0
.cp_rt: move.l  (a0)+,(a1)+
        dbra    d0,.cp_rt

        ; Store detected hardware flags inside RT_BASE
        move.l  hw_vdo(pc),RT_BASE+RT_OFF_VDO
        move.l  hw_mch(pc),RT_BASE+RT_OFF_MCH
        move.w  hw_has_blt(pc),RT_BASE+RT_OFF_BLT
        move.w  hw_has_dma(pc),RT_BASE+RT_OFF_DMA
        move.l  hw_phystop(pc),RT_BASE+RT_OFF_PHYSTOP
        move.w  hw_has_jag(pc),RT_BASE+RT_OFF_HAS_JAG
        clr.b   RT_BASE+RT_OFF_JAG_PREV
        clr.b   RT_BASE+RT_OFF_JAG_FIRE
        clr.b   RT_BASE+RT_OFF_JAG_AUX
        clr.b   RT_BASE+RT_OFF_GEAR_REQ
        clr.b   RT_BASE+RT_OFF_GEAR_HOLD
        clr.b   RT_BASE+RT_OFF_GEAR_SHOW
        clr.b   RT_BASE+RT_OFF_BTN2_PREV
        clr.b   RT_BASE+RT_OFF_SHIFT_DIR
        clr.b   RT_BASE+RT_OFF_CAMP_ON
        clr.b   RT_BASE+RT_OFF_CAMP_CNT
        clr.b   RT_BASE+RT_OFF_CAMP_SEL
        clr.b   RT_BASE+RT_OFF_CAMP_CUR
        clr.w   RT_BASE+RT_OFF_NCACHE
        move.l  #CACHE_BASE,RT_BASE+RT_OFF_CPTR

        ; Copy 1990 WRC extended runtime + 12 palettes to EXT_BASE ($081a00)
        lea     wrc_rt_src(pc),a0
        lea     EXT_BASE.l,a1
        move.l  #(wrc_rt_end-wrc_rt_src+3)/4-1,d0
.cp_wrc:
        move.l  (a0)+,(a1)+
        dbra    d0,.cp_wrc

        ; Record 1990 WRC season mode flag (flags bit 0)
        clr.b   EXT_BASE+(wrc_mode_1990-wrc_rt_src)
        clr.b   EXT_BASE+(wrc_cur_pal-wrc_rt_src)
        move.w  #-1,EXT_BASE+(wrc_prev_cty-wrc_rt_src)
        tst.b   ldr_camp_on
        beq.s   .no_wrc_mode
        btst.b  #0,ldr_camp_flags+1
        beq.s   .no_wrc_mode
        move.b  #1,EXT_BASE+(wrc_mode_1990-wrc_rt_src)
.no_wrc_mode:

        ; Copy selected Group A car preset (32 B tuning + 16 B name = 48 B) into RT_BASE
        moveq   #0,d0
        move.b  ldr_car(pc),d0
        cmpi.w  #5,d0
        bls.s   .car_ok
        moveq   #0,d0
.car_ok:
        mulu.w  #48,d0
        lea     car_tbl(pc),a0
        adda.w  d0,a0
        lea     RT_BASE+(rt_car_preset-rt_src),a1
        moveq   #11,d0                  ; 12 longs = 48 bytes
.cp_car:
        move.l  (a0)+,(a1)+
        dbra    d0,.cp_car

        ; Capture current boot drive & cwd (e.g. "C:\CELICA") for GEMDOS reloads
        move.w  #$19,-(sp)              ; Dgetdrv
        trap    #1
        addq.l  #2,sp
        move.w  d0,RT_BASE+RT_OFF_DRV

        ; Build "FILES\" prefix in RT_BASE+RT_OFF_DIR? We just keep cwd as game root
        ; and open "FILES\<name>"! Save current TOS vectors & MFP BEFORE loading RALLY
        ; (loading RALLY to $000600 doesn't touch TOS vectors yet, so we do all TOS
        ; Fopen/Fread calls first, then save TOS state right before jumping to $0130C2!).

        ; 2. Save TOS vectors ($08..$13f) + MFP + Shifter into RT_BASE
        lea     $000008.w,a0
        lea     RT_BASE+RT_OFF_VECS,a1
        move.w  #((($140-8)/4)-1),d0
.sv_v:  move.l  (a0)+,(a1)+
        dbra    d0,.sv_v

        lea     RT_BASE+RT_OFF_MFP,a1
        move.b  $fffffa07.w,(a1)+
        move.b  $fffffa09.w,(a1)+
        move.b  $fffffa0d.w,(a1)+
        move.b  $fffffa0f.w,(a1)+
        move.b  $fffffa11.w,(a1)+
        move.b  $fffffa13.w,(a1)+
        move.b  $fffffa15.w,(a1)+
        move.b  $fffffa17.w,(a1)+
        move.b  $fffffa19.w,(a1)+
        move.b  $fffffa1b.w,(a1)+
        move.b  $fffffa1d.w,(a1)+
        move.b  $fffffa1f.w,(a1)+
        move.b  $fffffa21.w,(a1)+
        clr.b   (a1)+

        ; Save TOS $0400..$05ff? Not touched by RALLY!
        ; Wait: check RALLY clears $06f4..$1001 in $1006, and $016bd2..$01d22a in $130cc.
        ; Wait! On TOS 1.x/2.x/3.x/4.x, TOS's own BSS/vars sit at $000800..$007xxx!
        ; So on 1 MB we MUST preload as much as fits above $082000 (AND save TOS low RAM
        ; $000600..$01ffff only if needed)!
        ; Check total size of all 17 compressed asset files: ONLY 492,168 bytes ($78288)!
        ; On 1 MB STE ($100000), $082000..$0F8000 = 483,328 bytes ($76000) -> 9 KB short!
        ; Wait: move screen base to $070600 (already set by game!), so TOS's $0f8000 screen
        ; is UNUSED once RALLY starts -> $082000..$0FFFFF = 516,096 bytes ($7E000) -> ALL 17
        ; FILES (492 KB) FIT 100% IN 1 MB STE RAM WITH 24 KB TO SPARE!!
        ;
        ; OH, THAT IS BRILLIANT! ZERO TOS CALLBACKS EVER NEEDED FOR ASSETS EVEN ON 1 MB!!

        ; Preload ALL 17 asset files into RT_CACHE_BASE:
        ;   If phystop >= $180000 (2 MB+): cache at $100000
        ;   Else (1 MB STE):               cache at $082000..$0FFFFF (504 KB free!)
        move.l  #CACHE_BASE,d6
        cmpi.l  #$00180000,hw_phystop
        bhs.s   .use_hi
        move.l  #$082000,d6
.use_hi:
        move.l  d6,RT_BASE+RT_OFF_CPTR

        ; Set up preload table loop (names in preload_list)
        lea     preload_list(pc),a4
        lea     RT_BASE+RT_OFF_DIRTBL,a5
.pl_lp:
        tst.b   (a4)
        beq.w   .pl_done
        ; Copy name into fullpath "FILES\<name>"
        lea     tmp_path(pc),a0
        move.b  #'F',(a0)+
        move.b  #'I',(a0)+
        move.b  #'L',(a0)+
        move.b  #'E',(a0)+
        move.b  #'S',(a0)+
        move.b  #'\',(a0)+
        movea.l a4,a1
        movea.l a5,a2                   ; entry[0..15] = uppercase/lowercase name
        moveq   #15,d0
.clr_n: clr.b   (a2)+
        dbra    d0,.clr_n
        movea.l a5,a2
.cp_n:  move.b  (a1)+,d0
        move.b  d0,(a0)+
        move.b  d0,(a2)+
        bne.s   .cp_n
        ; Advance a4 past this NUL-terminated string
.adv:   tst.b   (a4)+
        bne.s   .adv

        ; Open & read file into d6 (even-aligned)
        move.w  #0,-(sp)
        pea     tmp_path(pc)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .pl_skip                ; optional file (e.g. records/Toyota missing)
        move.w  d0,d7                   ; handle

        move.l  d6,-(sp)                ; buf
        move.l  #$040000,-(sp)          ; max 256 KB
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d5                   ; bytes read

        move.w  d7,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp

        tst.l   d5
        ble.s   .pl_skip
        ; Record cache entry: +$00..$0f name, +$10 ptr.l, +$14 len.l (24 bytes each)
        move.l  d6,$10(a5)
        move.l  d5,$14(a5)
        lea     24(a5),a5
        addq.w  #1,RT_BASE+RT_OFF_NCACHE
        add.l   d5,d6
        addq.l  #1,d6
        andi.l  #$fffffffe,d6           ; even-align next slot
.pl_skip:
        bra.w   .pl_lp
.pl_done:
        move.l  d6,RT_BASE+RT_OFF_CPTR

        ; 2b. If a custom campaign was chosen in boot_menu, load its stages right after
        ;     the asset cache (2 MB+: $190000, up to 10 stages; 1 MB: $0FA288, 1 stage!).
        tst.b   ldr_camp_on
        beq.w   .no_camp_load
        move.l  #$190000,d4             ; 2 MB+ campaign buffer
        cmpi.l  #$00180000,hw_phystop
        bhs.s   .cl_go
        ; 1 MB: right after preloaded assets (check space before RECIP_TBL=$0FF000)
        move.l  d6,d4
        addq.l  #1,d4
        andi.l  #$fffffffe,d4
        move.l  #RECIP_TBL,d0
        sub.l   d4,d0
        cmpi.l  #16032,d0
        blo.w   .no_camp_load           ; safety: not enough RAM
.cl_go:
        move.l  d4,RT_BASE+(camp_base-rt_src)
        move.b  ldr_camp_def_c(pc),RT_BASE+(camp_def_c-rt_src)
        move.b  ldr_camp_def_wx(pc),RT_BASE+(camp_def_wx-rt_src)
        clr.w   -(sp)
        pea     ldr_camp_path(pc)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.w   .no_camp_load
        move.w  d0,d7

        ; Skip 64-byte CRG1 header + optional start offset for 1 MB single-stage load
        moveq   #0,d3
        move.b  ldr_camp_cnt(pc),d3
        moveq   #0,d2
        cmpi.l  #$00180000,hw_phystop
        bhs.s   .cl_read_all
        ; 1 MB: seek to selected stage (ldr_camp_sel) and load 1 stage (16,032 B)!
        moveq   #0,d2
        move.b  ldr_camp_sel(pc),d2
        mulu.w  #16032,d2
        moveq   #1,d3
        clr.b   ldr_camp_sel            ; mapped to slot 0 in RAM!
.cl_read_all:
        addi.l  #64,d2
        clr.w   -(sp)                   ; SEEK_SET
        move.w  d7,-(sp)
        move.l  d2,-(sp)
        move.w  #$42,-(sp)              ; Fseek
        trap    #1
        lea     10(sp),sp

        move.l  d3,d1
        mulu.w  #16032,d1               ; bytes to read
        move.l  d4,-(sp)
        move.l  d1,-(sp)
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d5

        move.w  d7,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp

        cmpi.l  #16032,d5
        blo.s   .no_camp_load
        ; Record loaded count & activate campaign hooks!
        move.b  d3,RT_BASE+RT_OFF_CAMP_CNT
        move.b  ldr_camp_sel(pc),RT_BASE+RT_OFF_CAMP_SEL
        move.b  #1,RT_BASE+RT_OFF_CAMP_ON
        ; Copy up to 12 stage names (16 B each) into EXT_ROUND_NMS
        movea.l d4,a0
        lea     EXT_BASE+(wrc_round_nms-wrc_rt_src),a1
        moveq   #0,d0
        move.b  d3,d0
        cmpi.w  #12,d0
        bls.s   .nm_ok
        moveq   #12,d0
.nm_ok: subq.w  #1,d0
        bmi.s   .no_camp_load
.nm_lp: movea.l a0,a2
        moveq   #15,d1
.nm_ch: move.b  (a2)+,(a1)+
        dbra    d1,.nm_ch
        adda.w  #16032,a0
        dbra    d0,.nm_lp
.no_camp_load:

        ; 3. Load FILES\RALLY into temporary high buffer (say $060000? no, right at $014000?
        ;    Wait: RALLY is 91,602 B ($165d2), AND our RUNME.TOS sits above $01xxxx!
        ;    Load RALLY into a safe temp buffer first (right after cache? No, $020000?
        ;    If 1 MB: $082000 + $78288 = $0FA288, so put RALLY temporarily at $040000!
        ;    Then disable interrupts, copy RALLY to $000600..$016bd1, patch, cflush, jmp $0130C2!)
        move.w  #0,-(sp)
        pea     rally_path(pc)
        move.w  #$3d,-(sp)              ; Fopen("FILES\RALLY", 0)
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.w   .boot_fail
        move.w  d0,d7

        move.l  #$040000,-(sp)          ; safe temp load buffer ($040000..$0565d2)
        move.l  #$020000,-(sp)          ; max 128 KB
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d5                   ; RALLY length ($165d2)

        move.w  d7,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        tst.l   d5
        ble.w   .boot_fail

        ; === POINT OF NO RETURN: mask IRQs, switch SP to safe high RAM, and jump to RT_BASE launcher ===
        ; (Must NOT execute or keep SP inside $000600..$016bd1, where RALLY copies!)
        move.w  #$2700,sr
        lea     $03fff0.l,sp            ; safe stack well clear of EXT_BASE ($081a00..$081fe6) and RALLY ($040000)
        move.l  d5,RT_BASE+RT_OFF_RSZ
        jmp     RT_BASE+$18             ; rt_launch (runs from $080000, safe from RALLY copy!)

.boot_fail:
        rts

; ---------------------------------------------------------------------------
; Resident Runtime (copied verbatim to RT_BASE = $080000)
; ---------------------------------------------------------------------------
rt_src:
        dc.w    $4ef9
        dc.l    RT_BASE+(rt_load_file-rt_src)   ; RT_BASE+$00
        nop
        dc.w    $4ef9
        dc.l    RT_BASE+(rt_save_file-rt_src)   ; RT_BASE+$08
        nop
        dc.w    $4ef9
        dc.l    RT_BASE+(rt_cflush_sup-rt_src)  ; RT_BASE+$10
        nop
        dc.w    $4ef9
        dc.l    RT_BASE+(rt_launch-rt_src)      ; RT_BASE+$18
        nop
        dc.w    $4ef9
        dc.l    RT_BASE+(rt_noop-rt_src)        ; RT_BASE+$20 (unused)
        nop
        dc.w    $4ef9
        dc.l    RT_BASE+(rt_noop-rt_src)        ; RT_BASE+$28 (unused)
        nop
        dc.w    $4ef9
        dc.l    RT_BASE+(rt_noop-rt_src)        ; RT_BASE+$30 (unused)
        nop
        dc.w    $4ef9
        dc.l    RT_BASE+(rt_dma_audio-rt_src)   ; RT_BASE+$38 ($003086 hook)
        nop
        ; Note: keep RT_OFF_VDO at $40! Put extra hooks via direct RT_BASE+(label-rt_src)

; Fixed data offsets inside RT_BASE
RT_OFF_VDO      equ     $40
RT_OFF_MCH      equ     $44
RT_OFF_BLT      equ     $48
RT_OFF_DMA      equ     $4a
RT_OFF_PHYSTOP  equ     $4c
RT_OFF_DRV      equ     $50
RT_OFF_NCACHE   equ     $52
RT_OFF_CPTR     equ     $54
RT_OFF_RSZ      equ     $58
RT_OFF_IN_BLT   equ     $5c
RT_OFF_DMA_ON   equ     $5d
RT_OFF_DMA_DIR  equ     $5e
RT_OFF_DMA_REV  equ     $5f
RT_OFF_DMA_EPTR equ     $60             ; current engine sample pointer (.l)
RT_OFF_DMA_SPTR equ     $64             ; current speech/skid sample pointer (.l)
RT_OFF_DMA_SLEN equ     $68             ; remaining speech/skid samples (.w)
RT_OFF_DMA_SPCH equ     $6a             ; 1 = speech active (2x step), 0 = skid
RT_OFF_HAS_JAG  equ     $6c             ; 1 = STE/MegaSTE/Falcon Enhanced Port A (.w)
RT_OFF_JAG_PREV equ     $6e             ; prev Jag D-pad bits 0..3 (.b)
RT_OFF_JAG_FIRE equ     $6f             ; prev Jag A fire bit 6 (.b)
RT_OFF_DIRTBL   equ     $70             ; 24 entries x 24 bytes = 576 bytes ($70..$2af)
RT_OFF_VECS     equ     $2b0            ; ($140-8) = $138 bytes ($2b0..$3e7)
RT_OFF_MFP      equ     $3e8            ; 14 bytes ($3e8..$3f5)
RT_OFF_JAG_AUX  equ     $3f6            ; prev Jag aux bits: 0=Up, 1=Down, 2=Pause (.b)
RT_OFF_GEAR_REQ equ     $3f7            ; pending dedicated shift: 1=UP, 2=DOWN (.b)
RT_OFF_GEAR_HOLD equ    $3f8            ; VBLs to keep gear sprite after shift (.b)
RT_OFF_GEAR_SHOW equ    $3f9            ; nonzero while dedicated shift owns $0afe (.b)
RT_OFF_BTN2_PREV equ    $3fa            ; prev Port-0/Y-splitter btn2 ($0ec0 bit 7) (.b)
RT_OFF_SHIFT_DIR equ    $3fb            ; prev U/D bits while Fire held (edge detect) (.b)
RT_OFF_CAMP_ON  equ     $3fc            ; 1 = custom campaign active (.b)
RT_OFF_CAMP_CNT equ     $3fd            ; loaded stage count 1..10 (.b)
RT_OFF_CAMP_SEL equ     $3fe            ; selected stage index for Practice (.b)
RT_OFF_CAMP_CUR equ     $3ff            ; currently active stage index (.b)
RT_OFF_VARS_END equ     $400
DMA_BUF         equ     $081800         ; 512-byte ring buffer ($081800..$0819ff)
RECIP_TBL       equ     $0ff000         ; 4 KB reciprocal LUT (z=1..2047, safe on 1 MB & 2 MB+!)

        ds.b    (RT_OFF_VARS_END-($40))

; ---------------------------------------------------------------------------
; rt_launch (runs safely at $080000+ with SP=$081ff0):
;   Silence YM, init Falcon crossbar, set screen base, copy RALLY $040000->$000600,
;   apply clean patches, flush 68030 I+D caches, and jmp $0130C2!
; ---------------------------------------------------------------------------
rt_launch:
        ; Silence YM2149 channels
        move.b  #8,$ffff8800.w
        clr.b   $ffff8802.w
        move.b  #9,$ffff8800.w
        clr.b   $ffff8802.w
        move.b  #10,$ffff8800.w
        clr.b   $ffff8802.w

        ; Falcon 030: init DMA sound crossbar ($ff8930/$ff8937)
        cmpi.l  #$00030000,RT_BASE+RT_OFF_VDO
        bne.s   .no_fx
        move.w  #$0001,$ffff8930.w
        clr.w   $ffff8932.w
        clr.w   $ffff8934.w
        clr.b   $ffff8936.w
        move.b  #$03,$ffff8937.w
        clr.w   $ffff893a.w
        clr.b   $ffff8920.w
.no_fx:

        ; Set ST-Low display base cleanly to $070600 (freeing $0f8000 on 1 MB!)
        move.b  #$07,$ffff8201.w
        move.b  #$06,$ffff8203.w
        clr.b   $ffff820d.w

        ; Copy RALLY from $040000 -> $000600
        move.l  RT_BASE+RT_OFF_RSZ,d0
        lea     $040000.l,a0
        lea     RALLY_BASE.w,a1
        addq.l  #3,d0
        lsr.l   #2,d0
        subq.l  #1,d0
.cp_r:  move.l  (a0)+,(a1)+
        dbra    d0,.cp_r

        ; Apply clean minimal patches to RALLY at $000600..$016bd1:
        ; 1. $00224a (load_file) -> jmp RT_BASE+$00 (rt_load_file)
        move.w  #$4ef9,$00224a.l
        move.l  #RT_BASE+$00,$00224c.l
        ; 2. $002144 (save_file) -> jmp RT_BASE+$08 (rt_save_file)
        move.w  #$4ef9,$002144.l
        move.l  #RT_BASE+$08,$002146.l
        ; 3. $001f9e (disk2_chk) -> move.l #'TOY2',d0; rts
        move.w  #$203c,$001f9e.l
        move.l  #$544f5932,$001fa0.l
        move.w  #$4e75,$001fa4.l
        ; 4. $0082c6 (disk2 swap prompt) -> rts
        move.w  #$4e75,$0082c6.l
        ; 5. $001b6a (VBL floppy motor-off FDC poll) -> rts
        move.w  #$4e75,$001b6a.l
        ; 6. $013114 (jsr $606 anti-tamper vector overwrite) -> nop; nop; nop
        ;    Plus NOP the 4 obfuscated indirect `jsr (a0)` calls to $000008 so
        ;    TOS exception vectors $0008..$002f stay completely intact on all hardware!
        move.w  #$4e71,$013114.l
        move.w  #$4e71,$013116.l
        move.w  #$4e71,$013118.l
        move.w  #$4e71,$00af22.l
        move.w  #$4e71,$00b286.l
        move.w  #$4e71,$00b6b4.l
        move.w  #$4e71,$00f10a.l
        ; 6b. $007bf8 (manual road-sign password screen) -> rts (clean instant boot!)
        move.w  #$4e75,$007bf8.l
        ; 6c. $007ab8 (dead FDC track 0/79 timing check) & $00a21c (track 81 FDC check) -> rts
        move.w  #$4e75,$007ab8.l
        move.w  #$4e75,$00a21c.l
        ; 7. On Falcon 030, NOP `clr.b $8260.w` inside VBL ($00629c) to keep VIDEL intact,
        ;    and patch title music's `movep.l d6,0(a1)` ($254fa -> $ff8804 Bus Error!)
        ;    via trap #6 ($98.w) split into two Falcon-safe `movep.w` writes!
        cmpi.l  #$00030000,RT_BASE+RT_OFF_VDO
        bne.s   .no_fg
        move.w  #$4e71,$00629c.l
        move.w  #$4e71,$00629e.l
        move.l  #RT_BASE+(rt_ym_trap6-rt_src),$000098.w
        move.w  #$4eb9,$0062d2.l
        move.l  #RT_BASE+(rt_music_fal-rt_src),$0062d4.l
.no_fg:

        ; 7b. On 68010/020/030/040/060 (_longframe $59e.w != 0), install trap #7 ($9c.w)
        ;     emulation for rally's 5 `move.w sr,-(sp) ... rte` sites (68000 6-byte frames)!
        ;     Zero impact on 68000 ST/STE/Mega STE.
        tst.w   $059e.w
        beq.s   .no_030_rte
        move.l  #RT_BASE+(rt_rte68-rt_src),$00009c.w
        move.w  #$4e47,$001b68.l
        move.w  #$4e47,$007930.l
        move.w  #$4e47,$007982.l
        move.w  #$4e47,$007bac.l
        move.w  #$4e47,$00a26a.l
.no_030_rte:

        ; 8. Keep original 68000 $0065e2 span renderer (measured fastest on 1 MB STE:
        ;    646.1 cyc/span vs 676.6 non-HOG Blt / ~676 HOG Blt / 672.2 rt_span_hdr
        ;    because 93.8% of spans are 1-2 words wide, 1 scanline tall!).
        clr.b   RT_BASE+RT_OFF_IN_BLT

        ; 9. STE/MegaSTE/TT/Falcon DMA audio (auto-skipped on plain ST!)
        clr.b   RT_BASE+RT_OFF_DMA_ON
        clr.l   RT_BASE+RT_OFF_DMA_EPTR
        tst.w   RT_BASE+RT_OFF_DMA
        beq.s   .no_dma_hook
        clr.b   $ffff8901.w             ; ensure DMA stopped
        ; $003086 (VBL engine/speech audio update) -> jmp RT_BASE+$38
        move.w  #$4ef9,$003086.l
        move.l  #RT_BASE+$38,$003088.l
.no_dma_hook:

        ; 10. Build 4 KB reciprocal-Z LUT at $0ff000 (z = 1..2047) and patch the 3
        ;     identical 256*x/z, 256*y/z projection blocks ($0dc88, $0de1a, $0ba6c)!
        bsr.w   rt_init_recip
        ; $00dc88 (18 bytes: $0dc88..$0dc9f -> jsr rt_proj_xy; nop...)
        move.w  #$4eb9,$00dc88.l
        move.l  #RT_BASE+(rt_proj_xy-rt_src),$00dc8a.l
        move.w  #$4e71,$00dc8e.l
        move.w  #$4e71,$00dc90.l
        move.w  #$4e71,$00dc92.l
        move.w  #$4e71,$00dc94.l
        move.w  #$4e71,$00dc96.l
        move.w  #$4e71,$00dc98.l
        move.w  #$4e71,$00dc9a.l
        move.w  #$4e71,$00dc9c.l
        move.w  #$4e71,$00dc9e.l
        ; $00de1a (24 bytes: $0de1a..$0de31)
        move.w  #$4eb9,$00de1a.l
        move.l  #RT_BASE+(rt_proj_xy-rt_src),$00de1c.l
        move.w  #$4e71,$00de20.l
        move.w  #$4e71,$00de22.l
        move.w  #$4e71,$00de24.l
        move.w  #$4e71,$00de26.l
        move.w  #$4e71,$00de28.l
        move.w  #$4e71,$00de2a.l
        move.w  #$4e71,$00de2c.l
        move.w  #$4e71,$00de2e.l
        move.w  #$4e71,$00de30.l
        ; $00ba6c (24 bytes: $0ba6c..$0ba83)
        move.w  #$4eb9,$00ba6c.l
        move.l  #RT_BASE+(rt_proj_xy-rt_src),$00ba6e.l
        move.w  #$4e71,$00ba72.l
        move.w  #$4e71,$00ba74.l
        move.w  #$4e71,$00ba76.l
        move.w  #$4e71,$00ba78.l
        move.w  #$4e71,$00ba7a.l
        move.w  #$4e71,$00ba7c.l
        move.w  #$4e71,$00ba7e.l
        move.w  #$4e71,$00ba80.l
        move.w  #$4e71,$00ba82.l

        ; 11. Discreet "enhanced by dad_prg v1.1" credit on What now ? menu ($010784)
        move.w  #$4eb9,$010784.l
        move.l  #RT_BASE+(rt_menu_credit-rt_src),$010786.l

        ; 11b. Remaining fast math + dashboard/sunstrip optimizations:
        ;      a) $00e43c..$00e453 (SIGNS 3D projection: 4th identical divs.w pair!)
        move.w  #$4eb9,$00e43c.l
        move.l  #RT_BASE+(rt_proj_xy-rt_src),$00e43e.l
        move.w  #$4e71,$00e442.l
        move.w  #$4e71,$00e444.l
        move.w  #$4e71,$00e446.l
        move.w  #$4e71,$00e448.l
        move.w  #$4e71,$00e44a.l
        move.w  #$4e71,$00e44c.l
        move.w  #$4e71,$00e44e.l
        move.w  #$4e71,$00e450.l
        move.w  #$4e71,$00e452.l
        ;      b) $0059dc..$0059e3 (road DDA divu.w d2,d3 w/ $7fff -> RECIP_TBL!)
        move.w  #$4eb9,$0059dc.l
        move.l  #RT_BASE+(rt_recip7fff-rt_src),$0059de.l
        move.w  #$4e71,$0059e2.l
        ;      c) $00dc76..$00dc7b (sub.l a0,d7; divu.w #6,d7 -> mulu #10923; swap)
        move.w  #$4eb9,$00dc76.l
        move.l  #RT_BASE+(rt_div6-rt_src),$00dc78.l
        ;      d) Keep original $006f08 vp clear (#$1a = y=29..136, exact for flag!)
        ;      e) $010cd8 (stage entry) resets dash cache; $010dfa skips static
        ;         sunstrip (y<29, off < $1220) + unchanged dashboard (y>=137) per buffer!
        move.w  #$4eb9,$010cd8.l
        move.l  #RT_BASE+(rt_dash_reset-rt_src),$010cda.l
        move.w  #$4eb9,$010dfa.l
        move.l  #RT_BASE+(rt_dash_fast-rt_src),$010dfc.l
        ;      f) $006b26 (rain/snow/mud windscreen overlay): skip-zero-long fast path!
        ;         Cuts wet/snowy stages dramatically on clean/freshly-wiped glass.
        move.w  #$4ef9,$006b26.l
        move.l  #RT_BASE+(rt_rain_fast-rt_src),$006b28.l
        ;      g) $00b066 (rain/snow/mud accumulation): gate by 50 Hz dt/9 (180 ms)
        ;         so faster STE/MegaSTE/TT/Falcon don't dirty the glass faster!
        clr.w   RT_BASE+(dt_wx_acc-rt_src)
        move.w  #$4ef9,$00b066.l
        move.l  #RT_BASE+(rt_weather_dt-rt_src),$00b068.l
        move.w  #$4e71,$00b06c.l

        ; 12. Eliminate ALL self-modifying code in RALLY (critical for 68030 I-cache!):
        ;     a) $005294 (vline drawer: SMC patched `4afc ILLEGAL` at $5346..$534c!)
        move.w  #$4ef9,$005294.l
        move.l  #RT_BASE+(rt_vline_clean-rt_src),$005296.l
        ;     b) $0017e6/$0018f2 (trap #0 glyph plotter: SMC patched $18f8..$1916!)
        move.w  #$6000,$0017e6.l
        move.w  #$00ae,$0017e8.l        ; bra.w $1896 (skip 8 SMC writes)
        move.w  #$4ef9,$0018f2.l
        move.l  #RT_BASE+(rt_t0_draw-rt_src),$0018f4.l

        ; 13. Frame-rate-independent delta-time physics fixes (Timer C 50 Hz):
        ;     a) Remove fake +1 tick reset at $010cf2 (was adding +20 ms/frame:
        ;        +50% too fast at 25 FPS, 2x at 50 FPS!) — $130be is now cleared
        ;        atomically inside rt_dt_capture so zero sub-tick time is ever lost.
        move.w  #$4e71,$010cf2.l
        move.w  #$4e71,$010cf4.l
        move.w  #$4e71,$010cf6.l
        move.w  #$4e71,$010cf8.l
        move.w  #$4279,$010d78.l
        move.l  #$000130be,$010d7a.l
        move.w  #$4e71,$010d7e.l
        ;     b) $010e34 (dt capture): atomic read+clear, clamped <= 12 ticks
        clr.l   RT_BASE+(dt_yaw_rem-rt_src)
        clr.l   RT_BASE+(dt_dist_rem-rt_src)
        move.w  #$4eb9,$010e34.l
        move.l  #RT_BASE+(rt_dt_capture-rt_src),$010e36.l
        ;     c) $00efea (steering yaw): fractional remainder accumulator
        move.w  #$4eb9,$00efea.l
        move.l  #RT_BASE+(rt_yaw_dt-rt_src),$00efec.l
        move.w  #$4e71,$00eff0.l
        ;     d) $00f50c (forward distance): fractional remainder accumulator
        move.w  #$4eb9,$00f50c.l
        move.l  #RT_BASE+(rt_dist_dt-rt_src),$00f50e.l
        move.w  #$4e71,$00f512.l
        move.w  #$4e71,$00f514.l
        move.w  #$4e71,$00f516.l
        move.w  #$4e71,$00f518.l
        move.w  #$4e71,$00f51a.l
        move.w  #$4e71,$00f51c.l
        move.w  #$4e71,$00f51e.l
        ;     e) $00f024 (drift/grip yaw clamp): scale by dt/9 with remainder
        move.w  #$4eb9,$00f024.l
        move.l  #RT_BASE+(rt_drift_dt-rt_src),$00f026.l

        ; 14. Zero-flicker double-buffered gearbox sprite + Jaguar Joypad & 2-btn joystick:
        ;     a) Skip VBL front-buffer-only gearbox draw at $0062f6 (bra.s $6316) —
        ;        rt_dash_fast now draws gearbox cleanly into the back buffer $06f6.w!
        move.w  #$601e,$0062f6.l
        ;     b) $0062de (VBL before pause check): poll Enhanced Port A Jagpad / 2-btn joy
        ;        and Port 0 btn2 (works in menus, pause, and driving; ST/TT safe!)
        move.w  #$4ef9,$0062de.l
        move.l  #RT_BASE+(rt_vbl_input-rt_src),$0062e0.l
        ;     c) $00e71c (gearbox controller): dedicated edge-triggered Gear UP/DOWN
        ;        + animated hold timer + single-step edge guard for Up+Fire / Down+Fire!
        move.w  #$4ef9,$00e71c.l
        move.l  #RT_BASE+(rt_gear_ctl-rt_src),$00e71e.l

        ; 15. Custom Campaign Disk hooks (ONLY installed when a .CRG campaign is loaded!)
        tst.b   RT_BASE+RT_OFF_CAMP_ON
        beq.w   .no_camp_hooks
        ;     a) $00a396 (stage generator): load stage meta + 16,000 B track -> $016ef6
        move.w  #$4ef9,$00a396.l
        move.l  #RT_BASE+(rt_camp_stage-rt_src),$00a398.l
        ;     b) Preserve custom co-driver pacenotes ($010c8e NOPx2, $012400 RTS)
        move.w  #$4e71,$010c8e.l
        move.w  #$4e71,$010c90.l
        move.w  #$4e75,$012400.l
        ;     c) $001138..$00114d (weather bit 0 -> $0b16.b)
        move.w  #$4eb9,$001138.l
        move.l  #RT_BASE+(rt_camp_wx-rt_src),$00113a.l
        move.w  #$4e71,$00113e.l
        move.w  #$4e71,$001140.l
        move.w  #$4e71,$001142.l
        move.w  #$4e71,$001144.l
        move.w  #$4e71,$001146.l
        move.w  #$4e71,$001148.l
        move.w  #$4e71,$00114a.l
        move.w  #$4e71,$00114c.l
        ;     d) $006f7a (ALL 3 countries: custom 1990 WRC palette or stock!)
        move.w  #$4ef9,$006f7a.l
        move.l  #EXT_BASE+(wrc_camp_pal-wrc_rt_src),$006f7c.l
        move.w  #$4e71,$006f80.l
        ;     d2) $00e4d2 (England sky/grass raster table: shift wx>>1 & clamp 0..2!)
        move.w  #$4ef9,$00e4d2.l
        move.l  #RT_BASE+(rt_fix_sky_tbl-rt_src),$00e4d4.l
        ;     e) 1990 WRC 12-round points championship hooks (only active when wrc_mode_1990 == 1)
        tst.b   EXT_BASE+(wrc_mode_1990-wrc_rt_src)
        beq.w   .no_camp_hooks
        ;        - Reset points + prev terrain at New Championship ($010c22)
        move.w  #$4eb9,$010c22.l
        move.l  #EXT_BASE+(wrc_new_champ-wrc_rt_src),$010c24.l
        ;        - Pre-stage banner: "Round XX: <Name>" ($01100e)
        move.w  #$4ef9,$01100e.l
        move.l  #EXT_BASE+(wrc_stg_banner-wrc_rt_src),$011010.l
        ;        - Award 20-15-12-10-8-6-4-3-2-1 pts + sort standings ($0111fa)
        move.w  #$4ef9,$0111fa.l
        move.l  #EXT_BASE+(wrc_stage_end-wrc_rt_src),$0111fc.l
        move.w  #$4e71,$011200.l
        move.w  #$4e71,$011202.l
        move.w  #$4e71,$011204.l
        move.w  #$4e71,$011206.l
        ;        - Standings header: "1990 WRC ROUND XX/12" ($011410) + lift banner cleanly above blue panel
        move.w  #$4ef9,$011410.l
        move.l  #EXT_BASE+(wrc_hdr-wrc_rt_src),$011412.l
        move.w  #$7208,$011462.l
        ;        - Driver row right column: " XX pts" ($011580)
        move.w  #$4ef9,$011580.l
        move.l  #EXT_BASE+(wrc_row_pts-wrc_rt_src),$011582.l
        ;        - No cut Rounds 1..11; Championship Trophy after Round 12 ($011600)
        move.w  #$4ef9,$011600.l
        move.l  #EXT_BASE+(wrc_cut-wrc_rt_src),$011602.l
.no_camp_hooks:

        ; 16. Apply selected Group A 1990 car tuning preset (zero runtime overhead!)
        lea     RT_BASE+(rt_car_preset-rt_src),a0
        lea     $00ea48.l,a1            ; accel mult gears 1..5 (5 words)
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.w  (a0)+,(a1)+
        lea     $00ea5e.l,a1            ; RPM/ratio divisor gears 1..5 (5 words)
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.w  (a0)+,(a1)+
        move.w  (a0)+,$00e97a.l         ; brake bite
        move.w  (a0)+,$00f00c.l         ; grip England dry
        move.w  (a0)+,$00f016.l         ; grip England wet
        move.w  (a0)+,$00f01c.l         ; grip Mexico desert
        move.w  (a0)+,$00f022.l         ; grip Finland snow
        addq.l  #2,a0                   ; skip reserved word
        lea     $008326.l,a1            ; 16-byte car name badge
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+

        ; Flush 68020/030/040/060 I+D caches cleanly before entering RALLY!
        bsr.w   rt_cflush_sup

        ; Launch Toyota Celica GT Rally!
        jmp     RALLY_ENTRY.l

; ---------------------------------------------------------------------------
; rt_load_file (called via $00224a):
;   Inputs:  a0 = C string filename (e.g. "gameback", "records", "Toyota")
;            a1 = destination buffer
;            d0.l = max bytes (-1 = whole file)
;            d1.b = side (ignored)
;   Outputs: $1ad7e.w = 0 ok / -1 not found
;            $1ad8a.l = bytes read
; ---------------------------------------------------------------------------
rt_load_file:
        movem.l d0-d7/a0-a6,-(sp)
        move.l  d0,d6                   ; max bytes (-1 = all)
        movea.l a1,a3                   ; dst

        ; Lowercase-insensitive lookup in preloaded RAM cache (RT_BASE+RT_OFF_DIRTBL)
        lea     RT_BASE+RT_OFF_DIRTBL,a4
        move.w  RT_BASE+RT_OFF_NCACHE,d7
        beq.w   .lf_miss
        subq.w  #1,d7
.lf_scan:
        movea.l a0,a1
        movea.l a4,a2
.lf_cmp:
        move.b  (a1)+,d0
        move.b  (a2)+,d1
        ; lowercase both
        cmpi.b  #'A',d0
        blo.s   .l0
        cmpi.b  #'Z',d0
        bhi.s   .l0
        addi.b  #$20,d0
.l0:    cmpi.b  #'A',d1
        blo.s   .l1
        cmpi.b  #'Z',d1
        bhi.s   .l1
        addi.b  #$20,d1
.l1:    cmp.b   d0,d1
        bne.s   .lf_next
        tst.b   d0
        bne.s   .lf_cmp
        ; MATCH! Copy min(len, max_len) from $10(a4) -> a3
        movea.l $10(a4),a1              ; src
        move.l  $14(a4),d2              ; file len
        cmpi.l  #-1,d6
        beq.s   .lf_sz_ok
        cmp.l   d2,d6
        bhs.s   .lf_sz_ok
        move.l  d6,d2
.lf_sz_ok:
        move.l  d2,$1ad8a.l
        move.l  d2,d0
        beq.s   .lf_ok
        lsr.l   #2,d0
        beq.s   .lf_tail
        subq.l  #1,d0
.lf_cpl:
        move.l  (a1)+,(a3)+
        dbra    d0,.lf_cpl
.lf_tail:
        move.l  d2,d0
        andi.l  #3,d0
        beq.s   .lf_ok
        subq.w  #1,d0
.lf_cpb:
        move.b  (a1)+,(a3)+
        dbra    d0,.lf_cpb
.lf_ok:
        clr.w   $1ad7e.l
        movem.l (sp)+,d0-d7/a0-a6
        rts

.lf_next:
        lea     24(a4),a4
        dbra    d7,.lf_scan
.lf_miss:
        move.w  #-1,$1ad7e.l
        clr.l   $1ad8a.l
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; rt_save_file (called via $002144):
;   Updates existing RAM cache slot in-place (for records/Toyota) so reloads
;   during the same session reflect saved high scores & championships.
;   (Full persistent disk writeback hook will be wired on pass 2.)
; ---------------------------------------------------------------------------
rt_save_file:
        movem.l d0-d7/a0-a6,-(sp)
        move.l  d0,d6                   ; bytes
        movea.l a1,a3                   ; src
        lea     RT_BASE+RT_OFF_DIRTBL,a4
        move.w  RT_BASE+RT_OFF_NCACHE,d7
        beq.s   .sf_new
        subq.w  #1,d7
.sf_scan:
        movea.l a0,a1
        movea.l a4,a2
.sf_cmp:
        move.b  (a1)+,d0
        move.b  (a2)+,d1
        cmpi.b  #'A',d0
        blo.s   .s0
        cmpi.b  #'Z',d0
        bhi.s   .s0
        addi.b  #$20,d0
.s0:    cmpi.b  #'A',d1
        blo.s   .s1
        cmpi.b  #'Z',d1
        bhi.s   .s1
        addi.b  #$20,d1
.s1:    cmp.b   d0,d1
        bne.s   .sf_next
        tst.b   d0
        bne.s   .sf_cmp
        ; Existing slot: copy src -> cache buffer
        movea.l $10(a4),a2
        move.l  d6,$14(a4)
        bra.s   .sf_copy
.sf_next:
        lea     24(a4),a4
        dbra    d7,.sf_scan
.sf_new:
        ; Allocate a new cache slot at RT_OFF_CPTR
        move.w  RT_BASE+RT_OFF_NCACHE,d0
        cmpi.w  #MAX_FILES,d0
        bhs.s   .sf_done
        lea     RT_BASE+RT_OFF_DIRTBL,a4
        mulu.w  #24,d0
        adda.w  d0,a4
        movea.l a4,a2
        moveq   #15,d0
.sc0:   clr.b   (a2)+
        dbra    d0,.sc0
        movea.l a4,a2
.sc1:   move.b  (a0)+,(a2)+
        bne.s   .sc1
        movea.l RT_BASE+RT_OFF_CPTR,a2
        move.l  a2,$10(a4)
        move.l  d6,$14(a4)
        move.l  a2,d0
        add.l   d6,d0
        addq.l  #1,d0
        andi.l  #$fffffffe,d0
        move.l  d0,RT_BASE+RT_OFF_CPTR
        addq.w  #1,RT_BASE+RT_OFF_NCACHE
.sf_copy:
        move.l  d6,d0
        beq.s   .sf_done
        subq.l  #1,d0
.sf_cp: move.b  (a3)+,(a2)+
        dbra    d0,.sf_cp
.sf_done:
        clr.w   $1ad7e.l
        move.l  d6,$1ad8a.l
        movem.l (sp)+,d0-d7/a0-a6
        rts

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
; rt_noop: Stub for unused fixed jump table slots ($20/$28/$30)
; ---------------------------------------------------------------------------
rt_noop:
        rts

; ---------------------------------------------------------------------------
; rt_dma_audio ($003086 hook) — 12,517 Hz mono STE/TT/Falcon DMA audio mixer
;   Replaces Timer A YM2149 movep.l (7.90% CPU / 14,322 IRQs per 145 VBLs)
;   with a 512-byte double-buffered DMA ring ($081800..$0819ff, 256 B/half).
;   Preserves engine RPM grain, skid/gravel ($b4a.w), and co-driver speech!
; ---------------------------------------------------------------------------
rt_dma_audio:
        tst.b   $0af4.w
        beq.w   .da_off
        tst.b   $0c9a.w
        beq.w   .da_off

        ; Disable Timer A YM2149 interrupt completely!
        clr.b   $fffffa19.w

        ; Check speech active ($ca2.b != 0)
        tst.b   $0ca2.w
        bne.w   .da_speech

        ; Normal engine + optional skid/gravel ($b4a.w)
        clr.b   RT_BASE+RT_OFF_DMA_SPCH
        tst.w   $0ca0.w
        bpl.s   .da_skid_ok
        tst.b   $0b4a.w
        beq.s   .da_eng_sel
        ; Trigger skid/gravel grain at $22a12 + rand&$3ff
        cmpi.w  #$0096,$0ca0.w
        bgt.s   .da_skid_ok
        jsr     $00aed8.l
        andi.l  #$03ff,d0
        addi.l  #$022a12,d0
        move.l  d0,RT_BASE+RT_OFF_DMA_SPTR
        move.w  #$076c,$0ca0.w
.da_skid_ok:
.da_eng_sel:
        move.w  $0b1c.w,d0              ; RPM index
        mulu.w  #50,d0
        addi.l  #$01d742,d0
        move.l  d0,$0c96.w
        ; Refresh engine grain pointer if drifted >= $320 bytes
        move.l  RT_BASE+RT_OFF_DMA_EPTR,d1
        sub.l   d0,d1
        bpl.s   .da_ad
        neg.l   d1
.da_ad: cmpi.l  #$0320,d1
        blt.w   .da_mix
        movea.l d0,a0
        jsr     $00aed8.l
        andi.w  #$03ff,d0
        adda.w  d0,a0
        move.l  a0,RT_BASE+RT_OFF_DMA_EPTR
        bra.w   .da_mix

.da_off:
        tst.b   RT_BASE+RT_OFF_DMA_ON
        beq.s   .da_off_done
        clr.b   $ffff8901.w             ; stop DMA cleanly
        clr.b   RT_BASE+RT_OFF_DMA_ON
.da_off_done:
        clr.l   $0c96.w
        move.w  #-1,$0ca0.w
        clr.b   $0ca2.w
        clr.b   $fffffa19.w
        rts

.da_speech:
        move.b  #1,RT_BASE+RT_OFF_DMA_SPCH
        tst.w   $0ca0.w
        bpl.s   .da_sp_ok
        movea.l $0ca4.w,a0
        move.b  (a0)+,d0
        bmi.s   .da_sp_end
        ext.w   d0
        lea     $0235cc.l,a1
        add.w   d0,d0
        move.w  2(a1,d0.w),d1
        sub.w   (a1,d0.w),d1
        adda.w  (a1,d0.w),a1
        move.l  a1,RT_BASE+RT_OFF_DMA_SPTR
        move.w  d1,$0ca0.w
        move.l  a0,$0ca4.w
.da_sp_ok:
        move.w  $0b1c.w,d0
        mulu.w  #50,d0
        addi.l  #$01d742,d0
        move.l  d0,$0c96.w
        bra.s   .da_mix
.da_sp_end:
        clr.b   $0ca2.w
        clr.b   RT_BASE+RT_OFF_DMA_SPCH
        bra.w   .da_eng_sel

.da_mix:
        ; Start looping 512-byte 12,517 Hz mono DMA buffer if not yet started
        tst.b   RT_BASE+RT_OFF_DMA_ON
        bne.s   .da_running
        ; Zero buffer first (silent start, signed 0 = $00)
        lea     DMA_BUF.l,a2
        moveq   #127,d0
.da_z:  clr.l   (a2)+
        dbra    d0,.da_z
        ; Set DMA start = $081800, end = $081a00
        lea     $ffff8900.w,a3
        clr.b   $01(a3)
        move.b  #$08,$03(a3)
        move.b  #$18,$05(a3)
        clr.b   $07(a3)
        move.b  #$08,$0f(a3)
        move.b  #$1a,$11(a3)
        clr.b   $13(a3)
        move.b  #$81,$21(a3)            ; 12,517 Hz mono (STE/TT/Falcon!)
        move.b  #$03,$01(a3)            ; loop play ON
        move.b  #1,RT_BASE+RT_OFF_DMA_ON

.da_running:
        ; Select inactive 256-byte half of ring buffer via frame counter mid-byte bit 0
        lea     DMA_BUF.l,a2
        btst.b  #0,$ffff890b.w          ; playing $0819xx ?
        bne.s   .da_fill                ; yes -> fill $0818xx
        adda.w  #256,a2                 ; playing $0818xx -> fill $0819xx
.da_fill:
        movea.l RT_BASE+RT_OFF_DMA_EPTR,a0
        move.w  $0ca0.w,d2              ; remaining speech/skid bytes
        bmi.s   .da_eng_only

        ; Mix 256 samples: engine + speech/skid (speech steps 2x for 24 kHz pitch)
        movea.l RT_BASE+RT_OFF_DMA_SPTR,a1
        moveq   #0,d3
        move.b  RT_BASE+RT_OFF_DMA_SPCH,d3
        addq.w  #1,d3                   ; step = 1 (skid) or 2 (speech)
        move.w  #255,d7
        moveq   #0,d0
        moveq   #0,d1
.da_m2:
        move.b  (a0)+,d0
        tst.w   d2
        bmi.s   .da_m1_s
        move.b  (a1),d1
        add.w   d1,d0
        lsr.w   #1,d0                   ; clip-free 2-channel average mix
        adda.w  d3,a1
        sub.w   d3,d2
.da_m1_s:
        eori.b  #$80,d0                 ; unsigned 0..255 -> signed -128..127
        move.b  d0,(a2)+
        dbra    d7,.da_m2
        move.l  a0,RT_BASE+RT_OFF_DMA_EPTR
        move.l  a1,RT_BASE+RT_OFF_DMA_SPTR
        move.w  d2,$0ca0.w
        rts

.da_eng_only:
        ; Ultra-fast 4x-unrolled longword XOR $80808080 fill (256 B = 64 longs, ~0.8% CPU!)
        ; Safe even if a0 is odd (check bit 0 once per VBL).
        move.l  #$80808080,d1
        move.l  a0,d0
        btst    #0,d0
        bne.s   .da_eng_odd
        moveq   #15,d7                  ; 16 * 16 B = 256 B
.da_m1l:
        move.l  (a0)+,d0
        eor.l   d1,d0
        move.l  d0,(a2)+
        move.l  (a0)+,d0
        eor.l   d1,d0
        move.l  d0,(a2)+
        move.l  (a0)+,d0
        eor.l   d1,d0
        move.l  d0,(a2)+
        move.l  (a0)+,d0
        eor.l   d1,d0
        move.l  d0,(a2)+
        dbra    d7,.da_m1l
        move.l  a0,RT_BASE+RT_OFF_DMA_EPTR
        rts
.da_eng_odd:
        moveq   #63,d7                  ; 64 * 4 B = 256 B (odd src -> byte reads, long writes? no, byte loop)
.da_m1b:
        move.b  (a0)+,d0
        eor.b   d1,d0
        move.b  d0,(a2)+
        move.b  (a0)+,d0
        eor.b   d1,d0
        move.b  d0,(a2)+
        move.b  (a0)+,d0
        eor.b   d1,d0
        move.b  d0,(a2)+
        move.b  (a0)+,d0
        eor.b   d1,d0
        move.b  d0,(a2)+
        dbra    d7,.da_m1b
        move.l  a0,RT_BASE+RT_OFF_DMA_EPTR
        rts

; ---------------------------------------------------------------------------
; rt_init_recip: Build 4 KB reciprocal LUT at $0ff000: tbl[z] = 65536 / z
;   for z = 3..2047 (clamped to <= 32767 so signed muls.w never overflows).
; ---------------------------------------------------------------------------
rt_init_recip:
        lea     RECIP_TBL.l,a0
        clr.l   (a0)+                   ; z = 0, 1
        clr.w   (a0)+                   ; z = 2
        move.w  #3,d1
.ir_lp: move.l  #$00010000,d0
        divu.w  d1,d0
        move.w  d0,(a0)+
        addq.w  #1,d1
        cmpi.w  #2048,d1
        blt.s   .ir_lp
        rts

; ---------------------------------------------------------------------------
; rt_proj_xy: Replaces (d4<<8)/d6 + $96 -> d0.w, (d5<<8)/d6 + $5a -> d1.w
;   Fast path (3 <= d6 < 2048): 2x muls.w with reciprocal LUT (3x faster!).
;   Fallback (d6 < 3 or d6 >= 2048): exact original ext.l; lsl.l #8; divs.w.
; ---------------------------------------------------------------------------
rt_proj_xy:
        cmpi.w  #3,d6
        blt.s   .px_div
        cmpi.w  #2048,d6
        bge.s   .px_div
        move.l  a0,-(sp)                ; never touch a5/a6 (plain ST Timer A owns them!)
        move.w  d6,d0
        add.w   d0,d0
        lea     RECIP_TBL.l,a0
        move.w  (a0,d0.w),d1            ; d1 = 65536 / d6 (signed positive <= 21845)
        movea.l (sp)+,a0
        move.w  d4,d0
        muls.w  d1,d0
        asr.l   #8,d0
        addi.w  #$0096,d0
        muls.w  d5,d1
        asr.l   #8,d1
        addi.w  #$005a,d1
        rts
.px_div:
        move.w  d4,d0
        ext.l   d0
        lsl.l   #8,d0
        divs.w  d6,d0
        addi.w  #$0096,d0
        move.w  d5,d1
        ext.l   d1
        lsl.l   #8,d1
        divs.w  d6,d1
        addi.w  #$005a,d1
        rts

; ---------------------------------------------------------------------------
; rt_menu_credit: Replaces $010784 (lea $10796,a0; trap #1) on What now ? menu
;   Prints the normal menu, then adds a discreet "enhanced by dad_prg v1.1".
; ---------------------------------------------------------------------------
rt_menu_credit:
        lea     $010796.l,a0
        trap    #1
        ; Print discreet credit on BOTH buffers? No, $6f6 is the back buffer about
        ; to be flipped by $006f62! Place cleanly inside y=182..189 dark-blue band.
        ; Force $9c4=0 (transparent background) so the dark-blue band shows through!
        move.b  $09c4.w,-(sp)
        clr.b   $09c4.w
        lea     .mc_txt(pc),a0
        trap    #1
        move.b  (sp)+,$09c4.w
        rts
.mc_txt:
        dc.b    $01,$0f,$02,$08,$b6,"enhanced by dad_prg v1.1",$1f,$00
        even

; ---------------------------------------------------------------------------
; rt_rte68 (trap #7 handler on 68010+/TT/Falcon):
;   Emulates 68000 `move.w sr,-(sp) ... rte` (6-byte frame without format word).
;   Drops trap #7's own 8-byte 68030 frame, restores full 16-bit SR, returns!
; ---------------------------------------------------------------------------
rt_rte68:
        addq.l  #8,sp
        move.w  (sp)+,sr
        rts

; ---------------------------------------------------------------------------
; rt_music_fal ($0062d2 hook on Falcon 030 only):
;   Once MUSIC depacks to $025484, patch `$254fa: movep.l d6,0(a1)` ($0dc9 0000)
;   which writes to $ff8804 (Bus Error on real Falcon 030!) into trap #6 + nop.
; ---------------------------------------------------------------------------
rt_music_fal:
        cmpi.w  #$0dc9,$0254fa.l
        bne.s   .mf_go
        move.w  #$4e46,$0254fa.l        ; trap #6
        move.w  #$4e71,$0254fc.l        ; nop
        bsr.w   rt_cflush_sup
.mf_go: jmp     $025488.l

; ---------------------------------------------------------------------------
; rt_ym_trap6 (trap #6 handler on Falcon 030):
;   Splits `movep.l d6,0(a1)` into two YM2149-safe `movep.w` writes ($ff8800/$8802).
; ---------------------------------------------------------------------------
rt_ym_trap6:
        move.l  d6,-(sp)
        swap    d6
        movep.w d6,$0(a1)
        swap    d6
        movep.w d6,$0(a1)
        move.l  (sp)+,d6
        rte

; ---------------------------------------------------------------------------
; rt_t0_draw ($0018f2 hook): Cache-safe non-SMC 4bpp glyph loop for trap #0.
;   Inputs: a0 = 8-byte glyph, a1 = dst, d1 = 7, $09bb.w = fg(3..0)|bg(7..4),
;           $09c4.b = opaque flag. Must preserve d3 (not saved by trap #0)!
; ---------------------------------------------------------------------------
rt_t0_draw:
        move.w  d3,-(sp)
        move.b  $09bb.w,d3              ; color byte ($09bb is odd -> byte read!)
        move.b  $09c4.w,d2
.td_lp:
        tst.b   d2
        beq.s   .td_fg
        ; Opaque bg fill for planes 0..3 (bits 4..7 of d3)
        btst    #4,d3
        sne     (a1)
        btst    #5,d3
        sne     2(a1)
        btst    #6,d3
        sne     4(a1)
        btst    #7,d3
        sne     6(a1)
.td_fg:
        move.b  (a0)+,d0
        btst    #0,d3
        bne.s   .p0_or
        not.b   d0
        and.b   d0,(a1)
        not.b   d0
        bra.s   .p1
.p0_or: or.b    d0,(a1)
.p1:    btst    #1,d3
        bne.s   .p1_or
        not.b   d0
        and.b   d0,2(a1)
        not.b   d0
        bra.s   .p2
.p1_or: or.b    d0,2(a1)
.p2:    btst    #2,d3
        bne.s   .p2_or
        not.b   d0
        and.b   d0,4(a1)
        not.b   d0
        bra.s   .p3
.p2_or: or.b    d0,4(a1)
.p3:    btst    #3,d3
        bne.s   .p3_or
        not.b   d0
        and.b   d0,6(a1)
        bra.s   .td_nx
.p3_or: or.b    d0,6(a1)
.td_nx:
        lea     $a0(a1),a1
        dbra    d1,.td_lp
        move.w  (sp)+,d3
        jmp     $001922.l

; ---------------------------------------------------------------------------
; rt_vline_clean ($005294 hook): Cache-safe non-SMC vertical line drawer.
;   Replaces $005294..$005354 which patched `4afc ILLEGAL` at $5346..$534c!
;   Inputs: d0.w = x, d1.w = y0, d3.w = y1, $0a42.w = 4-bit color.
; ---------------------------------------------------------------------------
rt_vline_clean:
        cmp.w   d3,d1
        ble.s   .vl_ok
        exg     d3,d1
.vl_ok:
        move.w  d3,d7
        sub.w   d1,d7                   ; dy = count - 1
        lea     $0037a0.l,a0
        add.w   d1,d1
        movea.w (a0,d1.w),a0
        adda.l  $06f6.w,a0
        move.w  d0,d1
        lsr.w   #1,d1
        andi.w  #$fff8,d1
        adda.w  d1,a0
        not.w   d0
        andi.w  #$000f,d0
        moveq   #0,d1
        bset    d0,d1                   ; d1 = set mask
        move.w  d1,d2
        not.w   d2                      ; d2 = clear mask
        move.w  $0a42.w,d3              ; color bits 0..3
        move.w  #160,d0
.vl_lp:
        btst    #0,d3
        bne.s   .v0_s
        and.w   d2,(a0)
        bra.s   .v1
.v0_s:  or.w    d1,(a0)
.v1:    btst    #1,d3
        bne.s   .v1_s
        and.w   d2,2(a0)
        bra.s   .v2
.v1_s:  or.w    d1,2(a0)
.v2:    btst    #2,d3
        bne.s   .v2_s
        and.w   d2,4(a0)
        bra.s   .v3
.v2_s:  or.w    d1,4(a0)
.v3:    btst    #3,d3
        bne.s   .v3_s
        and.w   d2,6(a0)
        bra.s   .vl_nx
.v3_s:  or.w    d1,6(a0)
.vl_nx:
        adda.w  d0,a0
        dbra    d7,.vl_lp
        rts

; ---------------------------------------------------------------------------
; Delta-Time Physics Decoupling (50 Hz Timer C = $130be.w -> $0b36.w)
;   Fixes:
;     1. $010cf2 / $010d78 reset $130be to 0 instead of 1 (eliminates fake +20 ms/f)
;     2. rt_dt_capture clamps spikes <= 12 ticks (240 ms) and passes exact elapsed ticks
;     3. rt_yaw_dt, rt_dist_dt, rt_drift_dt keep fractional remainders so 5..50 FPS
;        all drive at the exact same speed, turn rate, and grip per second!
; ---------------------------------------------------------------------------
dt_yaw_rem:     dc.w    0
dt_drift_rem:   dc.w    0
dt_dist_rem:    dc.w    0
dt_pad:         dc.w    0

rt_dt_capture:
        ; Atomic read-and-clear so sub-tick time carries into the next frame at 50+ FPS
        move.w  sr,-(sp)
        ori.w   #$0700,sr
        move.w  $0130be.l,d0
        clr.w   $0130be.l
        move.w  (sp)+,sr
        cmpi.w  #12,d0
        ble.s   .dc_ok
        moveq   #12,d0
.dc_ok:
        move.w  d0,$0b36.w
        rts

; $00efea: d0.w = steering yaw numerator -> d0.w = (d0 * dt + rem) / 7
rt_yaw_dt:
        muls.w  $0b36.w,d0
        move.w  RT_BASE+(dt_yaw_rem-rt_src),d1
        ext.l   d1
        add.l   d1,d0
        divs.w  #7,d0
        move.l  d0,d1
        swap    d1
        move.w  d1,RT_BASE+(dt_yaw_rem-rt_src)
        rts

; $00f50c: d0.w = speed -> d0.w = d1.w = (d0 * dt + rem) / ($5dc or $546)
rt_dist_dt:
        muls.w  $0b36.w,d0
        move.w  #$05dc,d1
        tst.w   $1162.w
        bne.s   .dd_div
        move.w  #$0546,d1
.dd_div:
        move.l  d2,-(sp)
        move.w  RT_BASE+(dt_dist_rem-rt_src),d2
        ext.l   d2
        add.l   d2,d0
        divs.w  d1,d0
        move.l  d0,d2
        swap    d2
        move.w  d2,RT_BASE+(dt_dist_rem-rt_src)
        move.l  (sp)+,d2
        rts

; $00f024: d0.w = max_speed ($3200/$3000/$3800/$2300) ->
;   d0.w = (((d0 - speed) >> 8) * dt + rem) / 9  (calibrated to orig 5.5 FPS @ dt=9)
rt_drift_dt:
        sub.w   $0b1a.w,d0
        bpl.s   .dr_pos
        moveq   #0,d0
.dr_pos:
        lsr.w   #8,d0
        mulu.w  $0b36.w,d0
        add.w   RT_BASE+(dt_drift_rem-rt_src),d0
        divu.w  #9,d0
        swap    d0
        move.w  d0,RT_BASE+(dt_drift_rem-rt_src)
        swap    d0
        ext.l   d0
        rts

; ---------------------------------------------------------------------------
; Extra Math Optimizations ($0059dc, $00dc76)
; ---------------------------------------------------------------------------
rt_recip7fff:
        cmpi.w  #3,d2
        blt.s   .r7_div
        cmpi.w  #2048,d2
        bge.s   .r7_div
        move.l  a0,-(sp)                ; never touch a5/a6 (plain ST Timer A owns them!)
        move.w  d2,d3
        add.w   d3,d3
        lea     RECIP_TBL.l,a0
        move.w  (a0,d3.w),d3            ; 65536 / d2
        movea.l (sp)+,a0
        lsr.w   #1,d3                   ; 32768 / d2 (~$7fff / d2)
        ext.l   d3
        rts
.r7_div:
        move.l  #$00007fff,d3
        divu.w  d2,d3
        rts

rt_div6:
        sub.l   a0,d7
        mulu.w  #10923,d7               ; exact for multiples of 6 (0..12000+)
        swap    d7
        rts

; ---------------------------------------------------------------------------
; rt_dash_reset ($010cd8) & rt_dash_fast ($010dfa):
;   Skips redrawing static TOYOTA sunstrip (y<29) on every frame after init,
;   and skips the 10.4 KB y>=137 dashboard block on a buffer when steering wheel
;   ($0b1e), MPH ($0b1a), RPM ($0b1c), and gearbox visibility ($0afe) are
;   unchanged since that buffer's last draw!
;   When $0afe != 0 (and not stalled), draws the gearbox sprite directly onto
;   the BACK buffer ($06f6.w) — 100% solid, zero VBL strobe flicker!
; ---------------------------------------------------------------------------
dc_init:        dc.w    1,1
dc_prev_spd:    dc.w    -1,-1
dc_prev_rpm:    dc.w    -1,-1
dc_prev_whl:    dc.w    -1,-1
dc_prev_grf:    dc.w    -1,-1

rt_dash_reset:
        lea     RT_BASE+(dc_init-rt_src),a1
        move.w  #1,(a1)
        move.w  #1,2(a1)
        move.w  #-1,16(a1)              ; dc_prev_grf[0]
        move.w  #-1,18(a1)              ; dc_prev_grf[1]
        jmp     $006f62.l

rt_dash_fast:
        ; Compute effective gearbox frame d3 (clear if stalled $b40 != 0 or out of 1..11)
        move.w  $0afe.w,d3
        tst.b   $0b40.w
        beq.s   .df_gr_chk
        moveq   #0,d3
        clr.w   $0afe.w
        clr.b   RT_BASE+RT_OFF_GEAR_REQ
        clr.b   RT_BASE+RT_OFF_GEAR_SHOW
        clr.b   RT_BASE+RT_OFF_GEAR_HOLD
.df_gr_chk:
        cmpi.w  #11,d3
        bls.s   .df_gr_ok
        moveq   #0,d3
.df_gr_ok:
        ; Identify which double-buffer $06f6.w points to (0 = $070600, 1 = $078300)
        move.l  $06f6.w,d0
        cmpi.l  #$070600,d0
        beq.s   .df_b0
        cmpi.l  #$078300,d0
        bne.s   .df_full_gr             ; unknown screen addr -> full draw + gearbox
        moveq   #2,d1                   ; byte offset into word arrays (buf 1)
        bra.s   .df_chk
.df_b0:
        moveq   #0,d1                   ; buf 0
.df_chk:
        lea     RT_BASE+(dc_init-rt_src),a1
        tst.w   (a1,d1.w)
        beq.s   .df_inited
        ; First draw for this buffer: full $00697c + record state!
        clr.w   (a1,d1.w)
        move.w  $0b1a.w,4(a1,d1.w)      ; dc_prev_spd
        move.w  $0b1c.w,8(a1,d1.w)      ; dc_prev_rpm
        move.w  $0b1e.w,12(a1,d1.w)     ; dc_prev_whl
        move.w  d3,16(a1,d1.w)          ; dc_prev_grf
.df_full_gr:
        move.w  d3,-(sp)
        jsr     $00697c.l
        move.w  (sp)+,d3
        bra.w   rt_draw_gear_back

.df_inited:
        ; Check if dashboard (wheel/MPH/RPM) changed or gearbox just hid (prev!=0 -> 0)
        moveq   #0,d4                   ; d4 = 0 -> can skip y>=137, 1 -> must draw y>=137
        move.w  $0b1a.w,d2
        cmp.w   4(a1,d1.w),d2
        beq.s   .df_c2
        move.w  d2,4(a1,d1.w)
        moveq   #1,d4
.df_c2: move.w  $0b1c.w,d2
        cmp.w   8(a1,d1.w),d2
        beq.s   .df_c3
        move.w  d2,8(a1,d1.w)
        moveq   #1,d4
.df_c3: move.w  $0b1e.w,d2
        cmp.w   12(a1,d1.w),d2
        beq.s   .df_c4
        move.w  d2,12(a1,d1.w)
        moveq   #1,d4
.df_c4: move.w  16(a1,d1.w),d2          ; prev gearbox frame on THIS buffer
        move.w  d3,16(a1,d1.w)
        tst.w   d3
        bne.s   .df_go                  ; visible -> gearbox draw overwrites x=0..79 anyway
        tst.w   d2
        beq.s   .df_go                  ; was already hidden -> safe to skip y>=137
        moveq   #1,d4                   ; just hidden! redraw y>=137 to restore dashboard!
.df_go:
        ; Run $00697c skipping static top TOYOTA banner (y<29, off < $1220)
        ; and, when d4==0, clamping opaque runs to y<137 (off < $55a0)!
        ; NEVER touch a5/a6 (plain ST Timer A owns them asynchronously at 8-12 kHz!).
        movem.l d3/d5-d7,-(sp)
        movem.l a0/d4,-(sp)
        adda.l  (a0),a0
        movea.l $06f6.w,a1
        lea     $7d00(a1),a2
        lea     $1220(a1),a3            ; y = 29 (exact top of $006ef0 clear!)
        lea     $55a0(a1),a4            ; y = 137
        ; Pass 1: masked quads (skip y < 29; skip y >= 137 if d4 == 0)
.dm_lp:
        adda.w  (a0)+,a1
        cmpa.l  a2,a1
        beq.s   .dm_done
        move.l  (a0)+,d0
        move.l  (a0)+,d2
        cmpa.l  a3,a1
        blo.s   .dm_sk
        tst.w   d4
        bne.s   .dm_wr
        cmpa.l  a4,a1
        bhs.s   .dm_sk
.dm_wr:
        move.l  d0,d1
        and.l   (a1),d0
        or.l    d2,d0
        move.l  d0,(a1)+
        and.l   (a1),d1
        or.l    (a0)+,d1
        move.l  d1,(a1)+
        bra.s   .dm_lp
.dm_sk:
        addq.l  #4,a0                   ; skip second OR longword
        addq.l  #8,a1
        bra.s   .dm_lp
.dm_done:
        movem.l (sp)+,a0/d4
        adda.l  4(a0),a0
        movea.l $06f6.w,a1
        lea     $7d00(a1),a2
        lea     $1220(a1),a3            ; y = 29
        lea     $55a0(a1),a4            ; y = 137
        move.l  a2,-(sp)                ; (sp) = end-of-screen sentinel ($7d00)
        ; Pass 2: opaque runs (a5/a6 strictly untouched!)
.do_lp:
        adda.w  (a0)+,a1
        cmpa.l  (sp),a1
        beq.w   .do_done
        move.w  (a0)+,d7                ; count-1 (bytes = (d7+1)*8)
        move.w  d7,d5
        addq.w  #1,d5
        lsl.w   #3,d5                   ; d5 = total bytes in this run
        lea     (a1,d5.w),a2            ; a2 = exact unclamped run end on screen
        cmpa.l  a3,a2
        bls.s   .do_skip                ; entire run ends at or before y=29
        tst.w   d4
        bne.s   .do_chk_lo
        cmpa.l  a4,a1
        bhs.s   .do_skip                ; entire run starts at or after y=137
.do_chk_lo:
        move.l  a2,-(sp)                ; save exact unclamped screen end
        movea.l a0,a2                   ; a2 = src copy ptr
        move.w  d7,d0
        addq.w  #1,d0
        lsl.w   #3,d0
        adda.w  d0,a0                   ; a0 -> next run header!
        cmpa.l  a3,a1
        bhs.s   .do_chk_hi
        move.l  a3,d0
        sub.l   a1,d0
        adda.l  d0,a1
        adda.l  d0,a2
        sub.w   d0,d5
.do_chk_hi:
        tst.w   d4
        bne.s   .do_cp
        move.l  (sp),d0                 ; unclamped end
        cmp.l   a4,d0
        bls.s   .do_cp
        move.l  a4,d0
        sub.l   a1,d0
        move.w  d0,d5
.do_cp:
        lsr.w   #3,d5                   ; d5 = number of 8-byte quads to copy
        beq.s   .do_end_cp
.do_m4:
        cmpi.w  #4,d5
        blo.s   .do_q1
        movem.l (a2)+,d0-d3/d6-d7       ; 24 bytes (6 longs)
        movem.l d0-d3/d6-d7,(a1)
        lea     24(a1),a1
        move.l  (a2)+,(a1)+             ; +8 bytes = 32 bytes (4 quads)!
        move.l  (a2)+,(a1)+
        subq.w  #4,d5
        bra.s   .do_m4
.do_q1:
        tst.w   d5
        beq.s   .do_end_cp
        subq.w  #1,d5
.do_q1l:
        move.l  (a2)+,(a1)+
        move.l  (a2)+,(a1)+
        dbra    d5,.do_q1l
.do_end_cp:
        movea.l (sp)+,a1                ; restore exact unclamped run end!
        bra.w   .do_lp
.do_skip:
        adda.w  d5,a0
        movea.l a2,a1
        bra.w   .do_lp
.do_done:
        addq.l  #4,sp                   ; drop $7d00 sentinel
        movem.l (sp)+,d3/d5-d7
        ; Fall through to rt_draw_gear_back (d3 = effective gearbox frame 0 or 1..11)

; Draw gearbox sprite frame d3 (1..11) onto BACK buffer $06f6.w (x=0..79, y=137..199).
; Exact layout of $006ebc, minus front-buffer $007754 clock call. Zero a5/a6 usage!
rt_draw_gear_back:
        tst.w   d3
        beq.s   .dg_ret
        movem.l d4-d7/a2-a4,-(sp)
        subq.w  #1,d3
        mulu.w  #$09d8,d3               ; 63 rows * 40 B = 2520 B per frame
        lea     $027194.l,a0
        adda.w  d3,a0
        movea.l $06f6.w,a1
        lea     $7c88(a1),a1            ; bottom-right of 80x63 box at y=199
        moveq   #62,d7
.dg_lp:
        movem.l (a0)+,d0-d6/a2-a4       ; 40 B (a5/a6 strictly untouched!)
        movem.l d0-d6/a2-a4,-(a1)
        lea     -120(a1),a1
        dbra    d7,.dg_lp
        movem.l (sp)+,d4-d7/a2-a4
.dg_ret:
        rts

; ---------------------------------------------------------------------------
; rt_rain_fast ($006b26 hook): Skip-zero-long rain/snow/mud glass overlay.
;   Draws the 1-bpp $1b990 mask (106 lines x 20 words = 1060 longs) onto
;   planes 0..3 at scr+$12c0 (plane 2 OR, planes 0/1/3 AND ~mask).
;   On clean or freshly-wiped glass, skips 32 pixels in just 16 cycles!
; ---------------------------------------------------------------------------
rt_rain_fast:
        tst.b   $0b4c.w
        beq.s   .rf_ret
        lea     $01b990.l,a0
        movea.l $06f6.w,a1
        adda.w  #$12c0,a1
        move.w  #1059,d7                ; 106 * 10 longs - 1
.rf_lp:
        move.l  (a0)+,d2                ; 2 consecutive 16-pixel words (32 px)
        bne.s   .rf_hit
        lea     16(a1),a1
        dbra    d7,.rf_lp
.rf_ret:
        rts
.rf_hit:
        ; High word (left 16 px)
        swap    d2
        tst.w   d2
        beq.s   .rf_lo
        move.w  d2,d1
        not.w   d1
        and.w   d1,(a1)+
        and.w   d1,(a1)+
        or.w    d2,(a1)+
        and.w   d1,(a1)+
        bra.s   .rf_lo2
.rf_lo:
        addq.l  #8,a1
.rf_lo2:
        ; Low word (right 16 px)
        swap    d2
        tst.w   d2
        beq.s   .rf_nxt
        move.w  d2,d1
        not.w   d1
        and.w   d1,(a1)+
        and.w   d1,(a1)+
        or.w    d2,(a1)+
        and.w   d1,(a1)+
        dbra    d7,.rf_lp
        rts
.rf_nxt:
        addq.l  #8,a1
        dbra    d7,.rf_lp
        rts

; ---------------------------------------------------------------------------
; rt_weather_dt ($00b066 hook): Time-normalized rain/snow/mud accumulation.
;   Gates weather drops to once per 9 Timer C ticks (180 ms, matching stock
;   5.5 FPS STE) so faster STE / Mega STE / TT / Falcon don't fog glass faster!
; ---------------------------------------------------------------------------
dt_wx_acc:      dc.w    0

rt_weather_dt:
        tst.b   $0b16.w
        beq.s   .wx_ret
        move.w  $0b36.w,d0
        add.w   RT_BASE+(dt_wx_acc-rt_src),d0
        cmpi.w  #9,d0
        blt.s   .wx_st
        subi.w  #9,d0
        cmpi.w  #18,d0
        ble.s   .wx_ok
        moveq   #0,d0
.wx_ok:
        move.w  d0,RT_BASE+(dt_wx_acc-rt_src)
        jmp     $00b06e.l
.wx_st:
        move.w  d0,RT_BASE+(dt_wx_acc-rt_src)
.wx_ret:
        rts

; ---------------------------------------------------------------------------
; rt_vbl_input ($0062de hook):
;   Polls Jaguar Joypad / 2-button joystick (Enhanced Port A on STE/MegaSTE/Falcon,
;   plus Port 0 btn2 / $0ec0 bit 7 in Joystick mode on ALL machines including ST/TT!).
;   Runs every VBL (menus, pause, and driving!). Zero a5/a6 usage!
; ---------------------------------------------------------------------------
rt_vbl_input:
        bsr.s   rt_jag_poll
        tst.b   $0b60.w
        bne.s   .vi_skip
        jsr     $00e534.l
        jmp     $0062ea.l
.vi_skip:
        jmp     $006316.l

rt_jag_poll:
        movem.l d0-d4,-(sp)
        moveq   #0,d2                   ; new Jag D-pad bits 0..3
        moveq   #0,d3                   ; new aux bits: 0=GearUP, 1=GearDOWN, 2=Pause
        moveq   #0,d4                   ; new Jag A fire bit 6 ($40)

        ; 1. STE / Mega STE / Falcon 030 Enhanced Port A ($ffff9200/$ffff9202)
        tst.w   RT_BASE+RT_OFF_HAS_JAG
        beq.w   .jp_merge

        ; Row 0: U/D/L/R ($9202 bits 8..11), A ($9200 bit 0), Pause ($9200 bit 1)
        move.w  #$fffe,$ffff9202.w
        move.w  $ffff9202.w,d0
        move.w  d0,d1
        andi.w  #$0f00,d1
        beq.w   .jp_restore             ; floating-low / unmapped bus guard!
        move.w  $ffff9200.w,d1

        btst    #8,d0                   ; Up
        bne.s   .j_nu
        bset    #0,d2
.j_nu:  btst    #9,d0                   ; Down
        bne.s   .j_nd
        bset    #1,d2
.j_nd:  btst    #10,d0                  ; Left
        bne.s   .j_nl
        bset    #2,d2
.j_nl:  btst    #11,d0                  ; Right
        bne.s   .j_nr
        bset    #3,d2
.j_nr:  btst    #0,d1                   ; A -> Fire/Clutch/Menu Select (bit 6)
        bne.s   .j_na
        moveq   #$40,d4
.j_na:
        ; Collect fire-bit-1 across all 4 rows in low nibble of d0 to detect
        ; a simple 2-button joystick (Pin 9 pulls ALL 4 rows low = $0f) vs Jagpad!
        moveq   #0,d0
        btst    #1,d1                   ; Row 0: Pause
        bne.s   .r0_hi
        bset    #0,d0
.r0_hi:
        move.w  #$fffd,$ffff9202.w      ; Row 1: B
        move.w  $ffff9200.w,d1
        btst    #1,d1
        bne.s   .r1_hi
        bset    #1,d0
.r1_hi:
        move.w  #$fffb,$ffff9202.w      ; Row 2: C
        move.w  $ffff9200.w,d1
        btst    #1,d1
        bne.s   .r2_hi
        bset    #2,d0
.r2_hi:
        move.w  #$fff7,$ffff9202.w      ; Row 3: Option
        move.w  $ffff9200.w,d1
        btst    #1,d1
        bne.s   .r3_hi
        bset    #3,d0
.r3_hi:
        cmpi.b  #$0f,d0
        bne.s   .jp_jagpad
        ; 2-button joystick Pin 9 pressed on Enhanced Port A!
        ; Tap Btn2 = Gear UP; hold Down + tap Btn2 = Gear DOWN!
        btst    #1,d2
        bne.s   .j2_dn
        move.b  $0ebe.w,d1
        btst    #1,d1
        beq.s   .j2_up
.j2_dn: bset    #1,d3                   ; Gear DOWN
        bra.s   .jp_restore
.j2_up: bset    #0,d3                   ; Gear UP
        bra.s   .jp_restore

.jp_jagpad:
        ; Genuine Jaguar Joypad matrix decoding
        btst    #1,d0                   ; B -> Dedicated Gear UP
        beq.s   .jg_nb
        bset    #0,d3
.jg_nb: btst    #2,d0                   ; C -> Dedicated Gear DOWN
        beq.s   .jg_nc
        bset    #1,d3
.jg_nc: andi.b  #$09,d0                 ; Pause (row 0) or Option (row 3) -> Pause
        beq.s   .jp_restore
        bset    #2,d3
.jp_restore:
        move.w  #$ffff,$ffff9202.w      ; leave Port A rows idle high

.jp_merge:
        ; Merge Jag D-pad into $0ebe.w cleanly (preserve IKBD Joy 1 bits!)
        move.b  $0ebe.w,d0
        move.b  RT_BASE+RT_OFF_JAG_PREV,d1
        not.b   d1
        and.b   d1,d0
        or.b    d2,d0
        move.b  d0,$0ebe.w
        move.b  d2,RT_BASE+RT_OFF_JAG_PREV

        ; Merge Jag A into $0ec0.w bit 6 cleanly (preserve IKBD Fire/Mouse bits!)
        move.b  $0ec0.w,d0
        move.b  RT_BASE+RT_OFF_JAG_FIRE,d1
        not.b   d1
        and.b   d1,d0
        or.b    d4,d0
        move.b  d0,$0ec0.w
        move.b  d4,RT_BASE+RT_OFF_JAG_FIRE

        ; 2. 2-button joystick via Port 0 Pin 6 / $0ec0.w bit 7 (works on ST/STE/TT/Falcon!)
        ;    Only active during driving in Joystick mode ($0af4 != 0 && $1160 == 0).
        moveq   #0,d0
        tst.b   $0af4.w
        beq.s   .b2_save
        tst.w   $1160.w
        bne.s   .b2_save
        btst    #7,$0ec0.w
        beq.s   .b2_save
        moveq   #1,d0
        tst.b   RT_BASE+RT_OFF_BTN2_PREV
        bne.s   .b2_save
        ; Newly pressed button 2! Down+Btn2 -> Gear DOWN, else Gear UP!
        btst    #1,$0ebe.w
        bne.s   .b2_dn
        bset    #0,d3
        bra.s   .b2_save
.b2_dn: bset    #1,d3
.b2_save:
        move.b  d0,RT_BASE+RT_OFF_BTN2_PREV

        ; Edge-detect aux buttons (bit 0=GearUP, bit 1=GearDOWN, bit 2=Pause)
        move.b  RT_BASE+RT_OFF_JAG_AUX,d0
        not.b   d0
        and.b   d3,d0
        move.b  d3,RT_BASE+RT_OFF_JAG_AUX
        btst    #0,d0
        beq.s   .no_gu
        move.b  #1,RT_BASE+RT_OFF_GEAR_REQ
.no_gu: btst    #1,d0
        beq.s   .no_gd
        move.b  #2,RT_BASE+RT_OFF_GEAR_REQ
.no_gd: btst    #2,d0
        beq.s   .jp_done
        move.b  #$19,$0ecc.w            ; 'P' pause / unpause!
.jp_done:
        movem.l (sp)+,d0-d4
        rts

; ---------------------------------------------------------------------------
; rt_gear_ctl ($00e71c hook):
;   Handles:
;     - Active shift animation ($0b06.b != 0 -> $00e828)
;     - Auto mode ($1162.w != 0 -> $00e77c) & Keyboard mode ($1160.w != 0 -> $00e7d2)
;     - Dedicated Gear UP/DOWN (Jag B/C or 2-btn joy Btn2) with hold timer so the
;       full animated shift plays visibly without holding clutch!
;     - Single-step edge detection on classic Fire+Up / Fire+Down (no N->5th runaway!)
;   Zero a5/a6 usage!
; ---------------------------------------------------------------------------
rt_gear_ctl:
        tst.b   $0b06.w
        beq.s   .gc_idle
        jmp     $00e828.l
.gc_idle:
        tst.w   $1162.w
        beq.s   .gc_man
        clr.b   RT_BASE+RT_OFF_GEAR_REQ
        clr.b   RT_BASE+RT_OFF_GEAR_SHOW
        clr.b   RT_BASE+RT_OFF_GEAR_HOLD
        jmp     $00e77c.l
.gc_man:
        tst.w   $1160.w
        beq.s   .gc_joy
        jmp     $00e7d2.l
.gc_joy:
        ; Check pending dedicated Gear UP (1) or Gear DOWN (2) request
        move.b  RT_BASE+RT_OFF_GEAR_REQ,d0
        beq.s   .gc_chk_fire
        clr.b   RT_BASE+RT_OFF_GEAR_REQ
        cmpi.b  #1,d0
        beq.s   .gc_req_up
        lea     $00e8a4.l,a0            ; DOWN table
        bra.s   .gc_start_ded
.gc_req_up:
        lea     $00e858.l,a0            ; UP table
.gc_start_ded:
        move.w  $0afc.w,d0
        cmpi.w  #11,d0
        bhi.s   .gc_ret
        move.w  d0,$0afe.w
        add.w   d0,d0
        add.w   d0,d0
        movea.l (a0,d0.w),a0
        move.b  #1,RT_BASE+RT_OFF_GEAR_SHOW
        move.b  #16,RT_BASE+RT_OFF_GEAR_HOLD    ; hold ~320 ms so shift is clearly seen
        tst.b   (a0)
        beq.s   .gc_ret                 ; at gate stop (N/5): just flash current lever
        move.l  a0,$0b08.w
        st.b    $0b06.w
.gc_ret:
        rts

.gc_chk_fire:
        ; Classic Fire (clutch) + Up/Down with single-step edge guard
        btst.b  #6,$0ec0.w
        beq.s   .gc_no_fire
        clr.b   RT_BASE+RT_OFF_GEAR_SHOW
        clr.b   RT_BASE+RT_OFF_GEAR_HOLD
        move.w  $0afc.w,$0afe.w
        move.b  $0ebe.w,d1
        andi.b  #$03,d1                 ; bits 0=Up, 1=Down
        move.b  RT_BASE+RT_OFF_SHIFT_DIR,d2
        move.b  d1,RT_BASE+RT_OFF_SHIFT_DIR
        not.b   d2
        and.b   d2,d1                   ; newly pressed U/D bits since last poll
        btst    #0,d1
        bne.s   .gc_f_up
        btst    #1,d1
        beq.s   .gc_ret
        lea     $00e8a4.l,a0            ; DOWN table
        bra.s   .gc_start_f
.gc_f_up:
        lea     $00e858.l,a0            ; UP table
.gc_start_f:
        move.w  $0afc.w,d0
        cmpi.w  #11,d0
        bhi.s   .gc_ret
        add.w   d0,d0
        add.w   d0,d0
        movea.l (a0,d0.w),a0
        tst.b   (a0)
        beq.s   .gc_ret
        move.l  a0,$0b08.w
        st.b    $0b06.w
        rts

.gc_no_fire:
        clr.b   RT_BASE+RT_OFF_SHIFT_DIR
        tst.b   RT_BASE+RT_OFF_GEAR_SHOW
        beq.s   .gc_hide
        tst.b   RT_BASE+RT_OFF_GEAR_HOLD
        beq.s   .gc_end_hold
        subq.b  #1,RT_BASE+RT_OFF_GEAR_HOLD
        move.w  $0afc.w,$0afe.w
        rts
.gc_end_hold:
        clr.b   RT_BASE+RT_OFF_GEAR_SHOW
.gc_hide:
        clr.w   $0afe.w
        rts

; ---------------------------------------------------------------------------
; Custom Campaign Disk Runtime Hooks (installed ONLY when CAMP_ON == 1)
;   Zero a5/a6 usage (plain ST Timer A safe!).
; ---------------------------------------------------------------------------
camp_base:      dc.l    0
camp_def_c:     dc.b    0
camp_def_wx:    dc.b    0
camp_act_wx:    dc.b    0
camp_pad:       dc.b    0

rt_camp_stage:
        move.w  $115e.w,d0
        cmpi.w  #30,d0
        blo.s   .cs_ch
        moveq   #0,d0
        move.b  RT_BASE+RT_OFF_CAMP_SEL,d0
        bra.s   .cs_ok
.cs_ch:
        moveq   #0,d1
        move.b  RT_BASE+RT_OFF_CAMP_CNT,d1
        beq.w   .cs_ret
        divu.w  d1,d0
        swap    d0                      ; d0 = $115e % num_stages
.cs_ok:
        move.b  d0,RT_BASE+RT_OFF_CAMP_CUR
        andi.l  #$000000ff,d0
        mulu.w  #16032,d0
        movea.l RT_BASE+(camp_base-rt_src),a0
        adda.l  d0,a0
        move.w  $14(a0),$0f48.w         ; finish_seg
        move.b  $16(a0),d0              ; stage country (or $ff = inherit)
        cmpi.b  #$ff,d0
        bne.s   .cs_c_ok
        move.b  RT_BASE+(camp_def_c-rt_src),d0
.cs_c_ok:
        andi.w  #3,d0
        cmpi.w  #2,d0
        bls.s   .cs_c_ok2
        moveq   #0,d0
.cs_c_ok2:
        move.w  d0,$0fe6.w              ; $0fe6 = 0 Eng, 1 Mex, 2 Fin
        move.b  $17(a0),d0              ; stage weather (or $ff = inherit)
        cmpi.b  #$ff,d0
        bne.s   .cs_w_ok
        move.b  RT_BASE+(camp_def_wx-rt_src),d0
.cs_w_ok:
        move.b  d0,RT_BASE+(camp_act_wx-rt_src)
        move.b  $18(a0),$0fb7.w         ; difficulty
        move.b  $19(a0),EXT_BASE+(wrc_cur_pal-wrc_rt_src) ; custom pal_id (0=stock, 1..12=1990)
        lea     $20(a0),a0              ; 16,000 B raw $016ef6 data
        lea     $016ef6.l,a1
        move.w  #3999,d7
.cs_cp: move.l  (a0)+,(a1)+
        dbra    d7,.cs_cp
        jsr     EXT_BASE+(wrc_on_stage-wrc_rt_src)
.cs_ret:
        rts

rt_camp_wx:
        move.b  RT_BASE+(camp_act_wx-rt_src),d0
        btst    #0,d0
        sne.b   $0b16.w
        rts

; rt_fix_sky_tbl: Hook at $00e4d2 (replaces move.w (sp),d0; andi.w #7,d0)
;   In CRG1 campaigns, wx bits 1..2 encode palette (0=Day,1=Overcast,2=Dusk/Night),
;   and bit 0 is rain/snow. Stock $0e4d2 indexed $013278[wx & 7] (only 3 entries!),
;   causing out-of-bounds garbage sky/grass on wx=3,4,5 (Portugal/Sanremo/RAC GB)!
rt_fix_sky_tbl:
        move.w  (sp),d0
        lsr.w   #1,d0
        andi.w  #3,d0
        cmpi.w  #2,d0
        bls.s   .fst_ok
        moveq   #2,d0
.fst_ok:
        jmp     $00e4d8.l

rt_car_preset:  ds.b    48
rt_end:

; ---------------------------------------------------------------------------
; 1990 WRC Extended Runtime + Palettes (copied to EXT_BASE = $081a00)
;   Sits cleanly between DMA_BUF ($081800..$0819ff) and CACHE_BASE ($082000).
;   Zero a5/a6 usage (plain ST Timer A safe!).
; ---------------------------------------------------------------------------
EXT_BASE        equ     $081a00

wrc_rt_src:
wrc_pts_tbl:    dc.b    20,15,12,10,8,6,4,3,2,1
wrc_mode_1990:  dc.b    0
wrc_cur_pal:    dc.b    0
wrc_prev_cty:   dc.w    -1
wrc_drv_pts:    ds.w    34              ; 68 B: championship pts for drivers 0..33
wrc_round_nms:  ds.b    12*16           ; 192 B: stage names copied from .CRG

; 12 curated 1990 WRC ST-Low palettes (12 x 32 B = 384 B, mirrors celicacamp.py!)
wrc_pal_tbl:
        ; 1. Monte-Carlo (Alpine snow/ice tarmac dusk)
        dc.w    $000,$111,$223,$334,$445,$200,$300,$410,$003,$114,$650,$021,$031,$112,$667,$124
        ; 2. Portugal (Wet terracotta clay & green hills)
        dc.w    $000,$111,$222,$332,$443,$310,$420,$520,$114,$235,$650,$230,$340,$441,$552,$346
        ; 3. Safari Kenya (Red African earth, scorching sky)
        dc.w    $000,$111,$211,$321,$532,$300,$410,$520,$026,$247,$760,$631,$130,$240,$521,$357
        ; 4. Tour de Corse (Bright Mediterranean cliff tarmac)
        dc.w    $000,$111,$222,$444,$555,$200,$310,$410,$016,$047,$760,$031,$141,$251,$362,$257
        ; 5. Acropolis (Bleached Greek limestone dust)
        dc.w    $000,$111,$222,$443,$665,$200,$310,$420,$026,$147,$760,$654,$230,$340,$543,$357
        ; 6. New Zealand (Lush emerald misty gravel)
        dc.w    $000,$111,$222,$333,$444,$200,$300,$410,$124,$235,$650,$031,$042,$052,$162,$245
        ; 7. Argentina (Ochre Andean highlands, overcast)
        dc.w    $000,$111,$222,$332,$543,$200,$310,$420,$113,$335,$650,$542,$131,$241,$431,$345
        ; 8. 1000 Lakes Finland (Bright Nordic pine forest)
        dc.w    $000,$111,$222,$444,$555,$200,$310,$420,$025,$257,$760,$030,$140,$151,$261,$367
        ; 9. Australia (Red outback bauxite, dusk sky)
        dc.w    $000,$111,$210,$421,$532,$300,$410,$620,$214,$523,$750,$621,$130,$230,$410,$534
        ; 10. Sanremo (Golden autumn Italian dusk)
        dc.w    $000,$111,$221,$332,$443,$300,$410,$520,$103,$422,$750,$220,$320,$430,$540,$423
        ; 11. Cote d'Ivoire (Humid tropical mud & rain)
        dc.w    $000,$111,$211,$321,$432,$200,$310,$410,$123,$234,$650,$421,$030,$140,$321,$234
        ; 12. Lombard RAC GB (Dark wet muddy forest night)
        dc.w    $000,$000,$111,$222,$333,$100,$200,$310,$002,$013,$540,$010,$020,$120,$130,$023

wrc_fn_eng:     dc.b    "objects",0
wrc_fn_mex:     dc.b    "desert",0
wrc_fn_fin:     dc.b    "norway",0
wrc_s_rnd:      dc.b    "Round ",0
wrc_s_hdr:      dc.b    "1990 WRC ROUND ",0
wrc_s_fin:      dc.b    "1990 WRC FINAL STANDINGS",0
wrc_s_pts:      dc.b    " pts",0
        even

; wrc_on_stage: Called from rt_camp_stage after loading stage metadata & $016ef6
;   1) If $0fe6.w != prev_cty, reload objects/desert/norway -> $04ba42 from RAM cache!
;   2) In 1990 WRC mode, clear $13f2[0..33] so every round ranks on THIS stage's time.
wrc_on_stage:
        movem.l d0-d1/a0-a1,-(sp)
        move.w  $0fe6.w,d0
        cmp.w   EXT_BASE+(wrc_prev_cty-wrc_rt_src),d0
        beq.s   .os_t_ok
        move.w  d0,EXT_BASE+(wrc_prev_cty-wrc_rt_src)
        lea     EXT_BASE+(wrc_fn_eng-wrc_rt_src),a0
        cmpi.w  #1,d0
        bne.s   .os_n1
        lea     EXT_BASE+(wrc_fn_mex-wrc_rt_src),a0
        bra.s   .os_ld
.os_n1: cmpi.w  #2,d0
        bne.s   .os_ld
        lea     EXT_BASE+(wrc_fn_fin-wrc_rt_src),a0
.os_ld: lea     $04ba42.l,a1
        moveq   #-1,d0
        jsr     RT_BASE+$00.l           ; rt_load_file (instant RAM copy!)
.os_t_ok:
        tst.b   EXT_BASE+(wrc_mode_1990-wrc_rt_src)
        beq.s   .os_ret
        lea     $13f2.w,a0
        moveq   #33,d0
.os_cl: clr.l   (a0)+
        dbra    d0,.os_cl
.os_ret:
        movem.l (sp)+,d0-d1/a0-a1
        rts

; wrc_camp_pal: Hook at $006f7a (handles ALL 3 terrain sets + custom 1990 pal_id!)
wrc_camp_pal:
        moveq   #0,d0
        move.b  EXT_BASE+(wrc_cur_pal-wrc_rt_src),d0
        beq.s   .wp_stk
        cmpi.w  #12,d0
        bhi.s   .wp_stk
        subq.w  #1,d0
        lsl.w   #5,d0                   ; x 32 B
        lea     EXT_BASE+(wrc_pal_tbl-wrc_rt_src),a0
        adda.w  d0,a0
        move.w  $1e(a0),$0f2c.w
        jmp     $006fdc.l
.wp_stk:
        move.w  $0fe6.w,d0
        beq.s   .wp_eng
        cmpi.w  #1,d0
        bne.s   .wp_fin
        lea     $013226.l,a0            ; Desert
        bra.s   .wp_go
.wp_fin:
        lea     $013246.l,a0            ; Snow
        bra.s   .wp_go
.wp_eng:
        move.b  RT_BASE+(camp_act_wx-rt_src),d0
        lsr.b   #1,d0
        andi.w  #3,d0
        cmpi.w  #2,d0
        bls.s   .wp_eok
        moveq   #2,d0
.wp_eok:
        add.w   d0,d0
        add.w   d0,d0
        lea     $006fb0.l,a0
        movea.l (a0,d0.w),a0
.wp_go:
        move.w  $1e(a0),$0f2c.w
        jmp     $006fdc.l

; wrc_new_champ: Hook at $010c22 (replaces move.w #0,$115e.w)
wrc_new_champ:
        clr.w   $115e.w
        move.w  #-1,EXT_BASE+(wrc_prev_cty-wrc_rt_src)
        lea     EXT_BASE+(wrc_drv_pts-wrc_rt_src),a0
        moveq   #33,d0
.nc_lp: clr.w   (a0)+
        dbra    d0,.nc_lp
        rts

; wrc_stage_end: Hook at $0111fa (awards 20-15-12-10-8-6-4-3-2-1 + sorts by pts!)
wrc_stage_end:
        jsr     $01120a.l               ; compute & add stage times
        jsr     $01136c.l               ; sort $1134a[0..33] ascending by $13f2[d].l
        tst.b   EXT_BASE+(wrc_mode_1990-wrc_rt_src)
        beq.w   .se_show
        ; 1. Award 20-15-12-10-8-6-4-3-2-1 to top 10 non-retired finishers
        lea     $01134a.l,a0            ; sorted driver indices
        lea     $13f2.w,a1              ; driver status+time
        lea     EXT_BASE+(wrc_pts_tbl-wrc_rt_src),a2
        lea     EXT_BASE+(wrc_drv_pts-wrc_rt_src),a3
        moveq   #0,d2                   ; rank 0..9
        moveq   #33,d7                  ; scan all 34 slots
.se_aw:
        moveq   #0,d0
        move.b  (a0)+,d0                ; driver id
        cmpi.w  #33,d0
        bhi.s   .se_nx
        move.w  d0,d1
        lsl.w   #2,d1
        tst.b   0(a1,d1.w)              ; retired?
        bne.s   .se_nx
        moveq   #0,d3
        move.b  0(a2,d2.w),d3           ; points for rank d2
        add.w   d0,d0
        add.w   d3,0(a3,d0.w)
        addq.w  #1,d2
        cmpi.w  #10,d2
        bhs.s   .se_sort
.se_nx: dbra    d7,.se_aw
.se_sort:
        ; 2. Bubble-sort $1134a[0..33] by wrc_drv_pts DESC (tie-break by $13f2 ASC)
        moveq   #32,d7
.se_o:  lea     $01134a.l,a0
        moveq   #32,d6
.se_i:  moveq   #0,d0
        move.b  (a0),d0
        moveq   #0,d1
        move.b  1(a0),d1
        move.w  d0,d2
        add.w   d2,d2
        move.w  0(a3,d2.w),d4           ; pts[a]
        move.w  d1,d3
        add.w   d3,d3
        move.w  0(a3,d3.w),d5           ; pts[b]
        cmp.w   d4,d5
        bhi.s   .se_sw
        bne.s   .se_ok
        add.w   d2,d2
        add.w   d3,d3
        move.l  0(a1,d2.w),d4
        cmp.l   0(a1,d3.w),d4
        bls.s   .se_ok
.se_sw: move.b  d1,(a0)
        move.b  d0,1(a0)
.se_ok: addq.l  #1,a0
        dbra    d6,.se_i
        dbra    d7,.se_o
.se_show:
        jsr     $0113c8.l               ; draw standings screen
        jmp     $011600.l               ; end-of-country / end-of-season check

; wrc_stg_banner: Hook at $01100e ("Round XX: <Name>" in 1990 WRC mode)
wrc_stg_banner:
        tst.b   EXT_BASE+(wrc_mode_1990-wrc_rt_src)
        bne.s   .sb_90
        move.w  $0fe6.w,d0
        add.w   d0,d0
        add.w   d0,d0
        jmp     $011014.l
.sb_90: lea     EXT_BASE+(wrc_s_rnd-wrc_rt_src),a0
.sb_c1: move.b  (a0)+,d0
        beq.s   .sb_nm
        move.b  d0,(a1)+
        bra.s   .sb_c1
.sb_nm: move.w  $115e.w,d0
        addq.w  #1,d0
        bsr.w   wrc_put_dec2
        move.b  #':',(a1)+
        move.b  #' ',(a1)+
        move.w  $115e.w,d0
        cmpi.w  #11,d0
        bls.s   .sb_ok
        moveq   #11,d0
.sb_ok: lsl.w   #4,d0                   ; x 16 B
        lea     EXT_BASE+(wrc_round_nms-wrc_rt_src),a0
        adda.w  d0,a0
        moveq   #15,d1
.sb_c2: move.b  (a0)+,d0
        beq.s   .sb_dn
        move.b  d0,(a1)+
        dbra    d1,.sb_c2
.sb_dn: jmp     $01103a.l

; wrc_hdr: Hook at $011410 ("1990 WRC ROUND XX/12" or "1990 WRC FINAL STANDINGS")
wrc_hdr:
        tst.b   EXT_BASE+(wrc_mode_1990-wrc_rt_src)
        bne.s   .wh_90
        move.w  $115e.w,d0
        addq.w  #1,d0
        jmp     $011416.l
.wh_90: move.w  $115e.w,d0
        cmpi.w  #11,d0
        blo.s   .wh_rd
        lea     EXT_BASE+(wrc_s_fin-wrc_rt_src),a0
.wh_cf: move.b  (a0)+,d0
        beq.s   .wh_dn
        move.b  d0,(a1)+
        bra.s   .wh_cf
.wh_rd: lea     EXT_BASE+(wrc_s_hdr-wrc_rt_src),a0
.wh_cr: move.b  (a0)+,d0
        beq.s   .wh_rn
        move.b  d0,(a1)+
        bra.s   .wh_cr
.wh_rn: move.w  $115e.w,d0
        addq.w  #1,d0
        bsr.w   wrc_put_dec2
        move.b  #'/',(a1)+
        move.b  #'1',(a1)+
        move.b  #'2',(a1)+
.wh_dn: jmp     $011458.l

; wrc_row_pts: Hook at $011580 (" XXX pts" in 1990 WRC mode)
wrc_row_pts:
        tst.b   EXT_BASE+(wrc_mode_1990-wrc_rt_src)
        bne.s   .rp_90
        move.w  d4,d0
        add.w   d0,d0
        add.w   d0,d0
        jmp     $011586.l
.rp_90: moveq   #0,d0
        move.b  d4,d0
        add.w   d0,d0
        lea     EXT_BASE+(wrc_drv_pts-wrc_rt_src),a0
        move.w  0(a0,d0.w),d0           ; pts 0..240
        ; 3-digit decimal (e.g. "105 pts", " 20 pts", "  0 pts")
        moveq   #0,d2                   ; had_nonzero
        andi.l  #$0000ffff,d0
        divu.w  #100,d0
        tst.w   d0
        beq.s   .rp_b1
        moveq   #1,d2
        addi.w  #'0',d0
        move.b  d0,(a1)+
        bra.s   .rp_t1
.rp_b1: move.b  #' ',(a1)+
.rp_t1: swap    d0
        andi.l  #$0000ffff,d0
        divu.w  #10,d0
        tst.w   d0
        bne.s   .rp_td
        tst.b   d2
        bne.s   .rp_td
        move.b  #' ',(a1)+
        bra.s   .rp_o1
.rp_td: addi.w  #'0',d0
        move.b  d0,(a1)+
.rp_o1: swap    d0
        addi.w  #'0',d0
        move.b  d0,(a1)+
        lea     EXT_BASE+(wrc_s_pts-wrc_rt_src),a0
.rp_cp: move.b  (a0)+,d0
        beq.s   .rp_dn
        move.b  d0,(a1)+
        bra.s   .rp_cp
.rp_dn: rts

; wrc_cut: Hook at $011600 (no elimination cuts Rounds 1..11; Trophy after Round 12!)
wrc_cut:
        tst.b   EXT_BASE+(wrc_mode_1990-wrc_rt_src)
        bne.s   .wc_90
        move.w  $115e.w,d0
        addq.w  #1,d0
        jmp     $011606.l
.wc_90: cmpi.w  #11,$115e.w
        bhs.s   .wc_win
        rts
.wc_win:
        jmp     $011a58.l

; wrc_put_dec2: writes 2-digit decimal d0.w (0..99) to (a1)+
wrc_put_dec2:
        andi.l  #$000000ff,d0
        divu.w  #10,d0
        addi.w  #'0',d0
        move.b  d0,(a1)+
        swap    d0
        addi.w  #'0',d0
        move.b  d0,(a1)+
        rts

wrc_rt_end:

; ---------------------------------------------------------------------------
; Boot Menu + Campaign Disk Browser (pure TOS/GEMDOS, discarded at boot!)
;   Reuses the game's OWN FILES\MENUBACK (Celica GT-Four photo + 16-color palette)
;   and FILES\RALLY 8x8 bold rally font ($0ece) with a beveled dithered royal-blue
;   panel matching the authentic "What now ?" menu!
;   1. ORIGINAL GAME      -> return immediately (ldr_camp_on = 0)
;   2. LOAD CAMPAIGN DISK -> scan CAMPAIGN\*.CRG or A:\*.CRG, pick file & stage
;   3. TRACK EDITOR       -> Pexec EDITOR.TOS (exit 42 = TEST DRIVE _TEST.CRG!)
;   4. CAR                -> Cycle 6 Group A 1990 tuning presets
; ---------------------------------------------------------------------------
BM_BUF_PACK     equ     $040000         ; temp packed MENUBACK load buffer
BM_BUF_RAW      equ     $048000         ; depacked DEGAS .PI1 (32,034 B)

boot_menu:
        moveq   #0,d6                   ; selected menu row (0..3)
        ; Query Logbase (screen address)
        move.w  #3,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,bm_scr

        ; Load & depack FILES\MENUBACK + read 768 B rally font from FILES\RALLY+$0ece
        bsr.w   bm_load_assets

.bm_draw:
        ; Copy clean Celica GT-Four backdrop + apply exact MENUBACK palette
        bsr.w   bm_draw_bg

        ; Draw authentic Gremlin beveled royal-blue dithered rally panel (x=32..287, y=26..168, word-aligned!)
        move.w  #32,d0
        move.w  #26,d1
        move.w  #287,d2
        move.w  #168,d3
        bsr.w   bm_draw_panel

        ; Title (centered white + yellow subtitle, crisp black drop shadow)
        moveq   #72,d0
        moveq   #34,d1
        moveq   #15,d2                  ; white
        lea     bm_t_main(pc),a0
        bsr.w   gfx_puts
        moveq   #96,d0
        moveq   #45,d1
        moveq   #1,d2                   ; yellow
        lea     bm_t_sub(pc),a0
        bsr.w   gfx_puts

        ; Subtle horizontal divider inside box (y=56)
        move.w  #44,d0
        move.w  #56,d1
        move.w  #275,d2
        moveq   #2,d3                   ; dark navy
        bsr.w   gfx_hline
        move.w  #44,d0
        move.w  #57,d1
        move.w  #275,d2
        moveq   #6,d3                   ; electric blue
        bsr.w   gfx_hline

        ; Menu options (5 rows: OG, 1990 WRC Season, Campaign Disk, Editor, Car)
        moveq   #0,d5
.bm_lp:
        move.w  d5,d1
        mulu.w  #13,d1
        addi.w  #64,d1                  ; y = 64, 77, 90, 103, 116
        moveq   #15,d2                  ; white
        cmp.w   d5,d6
        bne.s   .bm_nc
        moveq   #14,d2                  ; bright RED (matches "Practice a track"!)
        ; Draw dark-navy highlight bar behind active row (x=36..283, 11px tall)
        move.w  d1,-(sp)
        move.w  #36,d0
        subq.w  #2,d1
        move.w  #283,d2
        move.w  d1,d3
        addi.w  #10,d3
        moveq   #2,d4
        bsr.w   gfx_bar
        move.w  (sp)+,d1
        ; Draw yellow '>' chevron on left
        move.w  d1,-(sp)
        moveq   #40,d0
        moveq   #1,d2
        lea     bm_chev(pc),a0
        bsr.w   gfx_puts
        move.w  (sp)+,d1
        moveq   #14,d2
.bm_nc:
        moveq   #52,d0
        cmpi.w  #4,d5
        beq.s   .bm_car_row
        move.w  d5,d3
        add.w   d3,d3
        add.w   d3,d3
        lea     bm_items(pc),a0
        movea.l (a0,d3.w),a0
        bsr.w   gfx_puts
        bra.s   .bm_next
.bm_car_row:
        move.w  d1,-(sp)
        move.w  d2,-(sp)
        lea     bm_i4(pc),a0
        bsr.w   gfx_puts
        moveq   #0,d3
        move.b  ldr_car(pc),d3
        add.w   d3,d3
        add.w   d3,d3
        lea     car_names(pc),a0
        movea.l (a0,d3.w),a0
        move.w  #116,d0
        move.w  2(sp),d1
        move.w  (sp)+,d2
        bsr.w   gfx_puts
        move.w  (sp)+,d1
.bm_next:
        addq.w  #1,d5
        cmpi.w  #5,d5
        blt.w   .bm_lp

        ; Car handling subtitle (yellow right under row 5, y=131)
        moveq   #0,d3
        move.b  ldr_car(pc),d3
        add.w   d3,d3
        add.w   d3,d3
        lea     car_stats(pc),a0
        movea.l (a0,d3.w),a0
        moveq   #52,d0
        move.w  #131,d1
        moveq   #1,d2                   ; yellow
        bsr.w   gfx_puts

        ; Bottom controls hint inside panel (white, y=151)
        moveq   #44,d0
        move.w  #151,d1
        moveq   #15,d2
        lea     bm_ftr(pc),a0
        bsr.w   gfx_puts

        ; Discreet credit in bottom dark-blue band of MENUBACK (y=182, exact match to What now ?)
        moveq   #64,d0
        move.w  #182,d1
        moveq   #15,d2
        lea     bm_cred(pc),a0
        bsr.w   gfx_puts

.bm_key:
        move.w  #2,-(sp)
        move.w  #2,-(sp)                ; Bconin(CON)
        trap    #13
        addq.l  #4,sp
        move.l  d0,d1
        swap    d1                      ; d1.b = scancode, d0.b = ASCII
        cmpi.b  #$48,d1                 ; Up
        beq.s   .bm_up
        cmpi.b  #$50,d1                 ; Down
        beq.s   .bm_dn
        cmpi.b  #$4b,d1                 ; Left (prev car)
        beq.s   .bm_car_prev
        cmpi.b  #$4d,d1                 ; Right (next car)
        beq.s   .bm_car_next
        cmpi.b  #'1',d0
        beq.w   .bm_orig
        cmpi.b  #'2',d0
        beq.w   .bm_1990
        cmpi.b  #'3',d0
        beq.w   .bm_camp
        cmpi.b  #'4',d0
        beq.w   .bm_edit
        cmpi.b  #'5',d0
        beq.s   .bm_car_next
        cmpi.b  #$0d,d0                 ; Return
        beq.s   .bm_go
        cmpi.b  #' ',d0                 ; Space
        beq.s   .bm_go
        bra.s   .bm_key

.bm_up:
        subq.w  #1,d6
        bpl.w   .bm_draw
        moveq   #4,d6
        bra.w   .bm_draw
.bm_dn:
        addq.w  #1,d6
        cmpi.w  #5,d6
        blt.w   .bm_draw
        moveq   #0,d6
        bra.w   .bm_draw
.bm_car_prev:
        subq.b  #1,ldr_car
        bpl.w   .bm_draw
        move.b  #5,ldr_car
        bra.w   .bm_draw
.bm_car_next:
        addq.b  #1,ldr_car
        cmpi.b  #5,ldr_car
        bls.w   .bm_draw
        clr.b   ldr_car
        bra.w   .bm_draw
.bm_go:
        tst.w   d6
        beq.s   .bm_orig
        cmpi.w  #1,d6
        beq.s   .bm_1990
        cmpi.w  #2,d6
        beq.s   .bm_camp
        cmpi.w  #3,d6
        beq.s   .bm_edit
        bra.s   .bm_car_next

.bm_orig:
        clr.b   ldr_camp_on
        clr.w   ldr_camp_flags
        rts

.bm_1990:
        ; On 1 MB STE, open campaign browser so user can pick any round 01..12
        cmpi.l  #$00180000,hw_phystop
        blo.s   .bm_camp
        lea     wrc_crg_path(pc),a0
        bsr.w   camp_try_load_hdr
        tst.w   d0
        bmi.s   .bm_camp
        clr.b   ldr_camp_sel
        move.b  #1,ldr_camp_on
        rts

.bm_camp:
        bsr.w   camp_browser
        tst.b   ldr_camp_on
        bne.s   .bm_ret
        bra.w   .bm_draw

.bm_edit:
        ; Launch EDITOR.TOS via Pexec(0, "EDITOR.TOS", "", "")
        pea     null_env(pc)
        pea     null_cmd(pc)
        pea     ed_path(pc)
        clr.w   -(sp)                   ; mode 0 = load & go
        move.w  #$4b,-(sp)              ; Pexec
        trap    #1
        lea     16(sp),sp
        cmpi.l  #-33,d0                 ; EFILNF -> show friendly message
        beq.s   .bm_no_ed
        cmpi.l  #42,d0                  ; exit 42 = TEST DRIVE CAMPAIGN\_TEST.CRG!
        bne.w   .bm_draw
        lea     test_crg_path(pc),a0
        bsr.w   camp_try_load_hdr
        tst.w   d0
        bmi.w   .bm_draw
        clr.b   ldr_camp_sel
        move.b  #1,ldr_camp_on
        rts
.bm_no_ed:
        moveq   #48,d0
        move.w  #129,d1
        moveq   #14,d2
        lea     bm_noed_msg(pc),a0
        bsr.w   gfx_puts
        move.w  #2,-(sp)
        move.w  #2,-(sp)
        trap    #13
        addq.l  #4,sp
        bra.w   .bm_draw
.bm_ret:
        rts

; ---------------------------------------------------------------------------
; bm_load_assets: Load & depack FILES\MENUBACK + read 768 B rally 8x8 font
; ---------------------------------------------------------------------------
bm_load_assets:
        clr.b   bm_has_bg
        clr.b   bm_has_font
        ; 1. Load & depack FILES\MENUBACK
        clr.w   -(sp)
        pea     mb_path(pc)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.w   .la_font
        move.w  d0,d7
        move.l  #BM_BUF_PACK,-(sp)
        move.l  #32768,-(sp)
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d5
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        cmpi.l  #1024,d5
        blo.w   .la_font
        ; Depack with game's own *FUNGUS* depacker -> BM_BUF_RAW (32,034 B)
        movem.l d0-d7/a0-a4,-(sp)
        lea     BM_BUF_PACK,a0
        lea     BM_BUF_RAW,a1
        bsr.w   fungus_depack
        ; Convert MENUBACK chunky 4bpp (BM_BUF_RAW+34) -> ST-Low planar (BM_BUF_PACK, once!)
        ; Exact mirror of RALLY $0073dc/$008186 (writes plane order d4, d3, d2, d1).
        lea     BM_BUF_RAW+34,a0
        lea     BM_BUF_PACK,a1
        move.w  #3999,d7
.c2p_o: moveq   #1,d6
.c2p_l: move.l  (a0)+,d0
        moveq   #7,d5
.c2p_n: add.l   d0,d0
        addx.w  d1,d1
        add.l   d0,d0
        addx.w  d2,d2
        add.l   d0,d0
        addx.w  d3,d3
        add.l   d0,d0
        addx.w  d4,d4
        dbra    d5,.c2p_n
        dbra    d6,.c2p_l
        move.w  d4,(a1)+
        move.w  d3,(a1)+
        move.w  d2,(a1)+
        move.w  d1,(a1)+
        dbra    d7,.c2p_o
        movem.l (sp)+,d0-d7/a0-a4
        move.b  #1,bm_has_bg
.la_font:
        ; 2. Read 768 B 8x8 rally font from FILES\RALLY offset $0ece ($14ce - $600)
        clr.w   -(sp)
        pea     rally_path(pc)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .la_done
        move.w  d0,d7
        clr.w   -(sp)                   ; SEEK_SET
        move.w  d7,-(sp)
        move.l  #$0ece,-(sp)
        move.w  #$42,-(sp)
        trap    #1
        lea     10(sp),sp
        pea     ldr_font
        move.l  #768,-(sp)
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d5
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        cmpi.l  #768,d5
        bne.s   .la_done
        move.b  #1,bm_has_font
.la_done:
        ; Set exact MENUBACK 16-color palette
        pea     bm_palette(pc)
        move.w  #6,-(sp)                ; Setpalette
        trap    #14
        addq.l  #6,sp
        rts

; ---------------------------------------------------------------------------
; bm_draw_bg: Copy depacked MENUBACK Celica GT-Four photo to bm_scr
; ---------------------------------------------------------------------------
bm_draw_bg:
        movea.l bm_scr(pc),a1
        tst.b   bm_has_bg
        beq.s   .bg_fb
        lea     BM_BUF_PACK,a0          ; pre-converted ST-Low planar Celica GT-Four photo!
        move.w  #7999,d7                ; 32,000 B = 8,000 longs
.bg_cp: move.l  (a0)+,(a1)+
        dbra    d7,.bg_cp
        rts
.bg_fb:
        ; Fallback: clean solid royal-blue fill (color 4 = plane 2)
        move.w  #3999,d7
.bg_fl: clr.l   (a1)+
        move.l  #$ffffffff,(a1)+
        dbra    d7,.bg_fl
        rts

; ---------------------------------------------------------------------------
; bm_draw_panel: Authentic Gremlin beveled royal-blue dithered rally box
;   Inputs: d0=x0, d1=y0, d2=x1, d3=y1
; ---------------------------------------------------------------------------
bm_draw_panel:
        movem.l d4-d7/a0-a2,-(sp)
        move.w  d0,d4
        move.w  d1,d5
        move.w  d2,d6
        move.w  d3,d7
        ; Word-aligned speckled Gremlin royal-blue dither (colors 2,3,4,5)
        ; LFSR mixes p2 (~75% 1 = royal blue 4/5), p1 = ~p2 (navy 2/3), p0 = random
        move.l  #$ace19537,d3           ; deterministic PRNG seed
        move.w  d5,d1
        addq.w  #3,d1
.dp_yl:
        cmp.w   d7,d1
        bge.s   .dp_bd
        movea.l bm_scr(pc),a0
        move.w  d1,d0
        mulu.w  #160,d0
        adda.w  d0,a0
        move.w  d4,d0
        lsr.w   #4,d0
        lsl.w   #3,d0
        adda.w  d0,a0
        move.w  d6,d0
        lsr.w   #4,d0
        move.w  d4,d2
        lsr.w   #4,d2
        sub.w   d2,d0                   ; word count - 1
        move.w  d0,-(sp)
        move.w  d0,a1
.dp_xl:
        ; Step 1: r1 -> d2
        ror.l   #7,d3
        eori.l  #$5a3c9e1f,d3
        add.l   d1,d3
        move.w  d3,d2
        ; Step 2: r2, OR into d2 -> ~75% royal blue (4/5), ~25% navy (2/3)
        rol.l   #5,d3
        eor.w   d2,d3
        or.w    d3,d2
        ; Step 3: r3 -> p0 (50/50 split between 4/5 and 2/3)
        rol.l   #3,d3
        move.w  d3,(a0)+                ; p0
        move.w  d2,d0
        not.w   d0
        move.w  d0,(a0)+                ; p1 = ~p2
        move.w  d2,(a0)+                ; p2
        clr.w   (a0)+                   ; p3 = 0
        move.w  a1,d0
        subq.w  #1,d0
        move.w  d0,a1
        bpl.s   .dp_xl
        move.w  (sp)+,d0
        addq.w  #1,d1
        bra.s   .dp_yl

.dp_bd:
        ; Outer 1px black frame (color 0)
        move.w  d4,d0
        move.w  d5,d1
        move.w  d6,d2
        moveq   #0,d3
        bsr.w   gfx_hline
        move.w  d4,d0
        move.w  d7,d1
        move.w  d6,d2
        moveq   #0,d3
        bsr.w   gfx_hline
        move.w  d4,d0
        move.w  d5,d1
        move.w  d7,d2
        moveq   #0,d3
        bsr.w   gfx_vline
        move.w  d6,d0
        move.w  d5,d1
        move.w  d7,d2
        moveq   #0,d3
        bsr.w   gfx_vline
        ; Top & Left bright blue bevel (color 6 = $117, 7 = $227)
        move.w  d4,d0
        addq.w  #1,d0
        move.w  d5,d1
        addq.w  #1,d1
        move.w  d6,d2
        subq.w  #1,d2
        moveq   #7,d3
        bsr.w   gfx_hline
        move.w  d4,d0
        addq.w  #2,d0
        move.w  d5,d1
        addq.w  #2,d1
        move.w  d6,d2
        subq.w  #2,d2
        moveq   #6,d3
        bsr.w   gfx_hline
        move.w  d4,d0
        addq.w  #1,d0
        move.w  d5,d1
        addq.w  #1,d1
        move.w  d7,d2
        subq.w  #1,d2
        moveq   #7,d3
        bsr.w   gfx_vline
        move.w  d4,d0
        addq.w  #2,d0
        move.w  d5,d1
        addq.w  #2,d1
        move.w  d7,d2
        subq.w  #2,d2
        moveq   #6,d3
        bsr.w   gfx_vline
        ; Bottom & Right dark navy bevel (color 2 = $003, 3 = $004)
        move.w  d4,d0
        addq.w  #1,d0
        move.w  d7,d1
        subq.w  #1,d1
        move.w  d6,d2
        subq.w  #1,d2
        moveq   #2,d3
        bsr.w   gfx_hline
        move.w  d4,d0
        addq.w  #2,d0
        move.w  d7,d1
        subq.w  #2,d1
        move.w  d6,d2
        subq.w  #2,d2
        moveq   #3,d3
        bsr.w   gfx_hline
        move.w  d6,d0
        subq.w  #1,d0
        move.w  d5,d1
        addq.w  #1,d1
        move.w  d7,d2
        subq.w  #1,d2
        moveq   #2,d3
        bsr.w   gfx_vline
        move.w  d6,d0
        subq.w  #2,d0
        move.w  d5,d1
        addq.w  #2,d1
        move.w  d7,d2
        subq.w  #2,d2
        moveq   #3,d3
        bsr.w   gfx_vline
        movem.l (sp)+,d4-d7/a0-a2
        rts

; ---------------------------------------------------------------------------
; Graphics & Bold 8x8 Rally Font Helpers (1px black drop shadow!)
; ---------------------------------------------------------------------------
gfx_hline:
        movem.l d0-d4,-(sp)
.hl_l:  cmp.w   d2,d0
        bgt.s   .hl_d
        move.w  d3,d4
        bsr.s   gfx_px
        addq.w  #1,d0
        bra.s   .hl_l
.hl_d:  movem.l (sp)+,d0-d4
        rts

gfx_vline:
        movem.l d0-d4,-(sp)
.vl_l:  cmp.w   d2,d1
        bgt.s   .vl_d
        move.w  d3,d4
        bsr.s   gfx_px
        addq.w  #1,d1
        bra.s   .vl_l
.vl_d:  movem.l (sp)+,d0-d4
        rts

; gfx_px: d0=x, d1=y, d4=color (0..15)
gfx_px:
        movem.l d0-d3/a0,-(sp)
        cmpi.w  #319,d0
        bhi.s   .px_r
        cmpi.w  #199,d1
        bhi.s   .px_r
        movea.l bm_scr(pc),a0
        mulu.w  #160,d1
        adda.w  d1,a0
        move.w  d0,d2
        lsr.w   #1,d2
        andi.w  #$fff8,d2
        adda.w  d2,a0
        not.w   d0
        andi.w  #15,d0
        moveq   #0,d1
        bset    d0,d1
        move.w  d1,d2
        not.w   d2
        btst    #0,d4
        bne.s   .p0s
        and.w   d2,(a0)
        bra.s   .p1
.p0s:   or.w    d1,(a0)
.p1:    btst    #1,d4
        bne.s   .p1s
        and.w   d2,2(a0)
        bra.s   .p2
.p1s:   or.w    d1,2(a0)
.p2:    btst    #2,d4
        bne.s   .p2s
        and.w   d2,4(a0)
        bra.s   .p3
.p2s:   or.w    d1,4(a0)
.p3:    btst    #3,d4
        bne.s   .p3s
        and.w   d2,6(a0)
        bra.s   .px_r
.p3s:   or.w    d1,6(a0)
.px_r:  movem.l (sp)+,d0-d3/a0
        rts

; gfx_puts: a0 = NUL-terminated string, d0=x, d1=y, d2=color
gfx_puts:
        movem.l d0-d7/a0-a2,-(sp)
        tst.b   bm_has_font
        beq.s   .gp_done
        movea.l a0,a2
        move.w  d0,d5                   ; cur x
        move.w  d1,d6                   ; y
        move.w  d2,d7                   ; color
.gp_lp: moveq   #0,d0
        move.b  (a2)+,d0
        beq.s   .gp_done
        bsr.w   gfx_char
        addq.w  #8,d5
        bra.s   .gp_lp
.gp_done:
        movem.l (sp)+,d0-d7/a0-a2
        rts

gfx_puts_24:
        movem.l d0-d7/a0-a2,-(sp)
        tst.b   bm_has_font
        beq.s   .g24_d
        movea.l a0,a2
        move.w  d0,d5
        move.w  d1,d6
        move.w  d2,d7
        moveq   #23,d3
.g24_l: moveq   #0,d0
        move.b  (a2)+,d0
        bne.s   .g24_c
        moveq   #' ',d0
        subq.l  #1,a2
.g24_c: move.w  d3,-(sp)
        bsr.w   gfx_char
        move.w  (sp)+,d3
        addq.w  #8,d5
        dbra    d3,.g24_l
.g24_d: movem.l (sp)+,d0-d7/a0-a2
        rts

; gfx_bar: solid ST-Low filled rectangle, d0=x0, d1=y0, d2=x1, d3=y1, d4=color
;   Fast planar word-aligned + masked edge writes (no pixel loop!)
gfx_bar:
        movem.l d0-d7/a0-a1,-(sp)
        move.w  d0,d5                   ; x0
        move.w  d2,d6                   ; x1
        move.w  d3,d7                   ; y1
        ; Build 4 plane fill words (0 or $ffff) in a1..no, test d4 per plane
.gb_yl: cmp.w   d7,d1
        bgt.w   .gb_done
        movea.l bm_scr(pc),a0
        move.w  d1,d0
        mulu.w  #160,d0
        adda.w  d0,a0
        ; Start word & end word indices
        move.w  d5,d2
        lsr.w   #4,d2                   ; wx0
        move.w  d6,d3
        lsr.w   #4,d3                   ; wx1
        lsl.w   #3,d2
        adda.w  d2,a0
        lsr.w   #3,d2
        ; First word left mask: $ffff >> (x0 & 15)
        move.w  d5,d0
        andi.w  #15,d0
        move.l  #$0000ffff,d2
        lsr.l   d0,d2                   ; d2.w = left mask
        ; Wait: use d0=left_mask, a1=right_mask
        move.w  d2,d0
        move.w  d6,d2
        andi.w  #15,d2
        move.w  #15,d3
        sub.w   d2,d3
        move.l  #$0000ffff,d2
        lsl.l   d3,d2                   ; d2.w = right mask
        move.w  d2,a1
        move.w  d5,d2
        lsr.w   #4,d2
        move.w  d6,d3
        lsr.w   #4,d3
        sub.w   d2,d3                   ; span = wx1 - wx0
        bne.s   .gb_multi
        ; Single word
        move.w  a1,d2
        and.w   d2,d0
        bsr.s   .gb_wm
        bra.s   .gb_ny
.gb_multi:
        ; First word (masked by d0)
        bsr.s   .gb_wm
        addq.l  #8,a0
        subq.w  #1,d3
        beq.s   .gb_last
        ; Full middle words
.gb_mid:
        move.w  #$ffff,d0
        bsr.s   .gb_wm
        addq.l  #8,a0
        subq.w  #1,d3
        bne.s   .gb_mid
.gb_last:
        move.w  a1,d0
        bsr.s   .gb_wm
.gb_ny: addq.w  #1,d1
        bra.w   .gb_yl
.gb_done:
        movem.l (sp)+,d0-d7/a0-a1
        rts
; Write masked word d0.w at (a0) in color d4.w
.gb_wm:
        move.w  d0,d2
        not.w   d2
        btst    #0,d4
        bne.s   .gm0s
        and.w   d2,(a0)
        bra.s   .gm1
.gm0s:  or.w    d0,(a0)
.gm1:   btst    #1,d4
        bne.s   .gm1s
        and.w   d2,2(a0)
        bra.s   .gm2
.gm1s:  or.w    d0,2(a0)
.gm2:   btst    #2,d4
        bne.s   .gm2s
        and.w   d2,4(a0)
        bra.s   .gm3
.gm2s:  or.w    d0,4(a0)
.gm3:   btst    #3,d4
        bne.s   .gm3s
        and.w   d2,6(a0)
        rts
.gm3s:  or.w    d0,6(a0)
        rts

; gfx_char: Fast direct 4-plane 8x8 glyph with 1px black drop shadow at (x+1,y+1)
;   Inputs: d0=ASCII, d5=x, d6=y, d7=color
gfx_char:
        movem.l d0-d4/a0-a1,-(sp)
        cmpi.w  #32,d0
        blo.w   .gc_r
        cmpi.w  #127,d0
        bhs.w   .gc_r
        subi.w  #32,d0
        lsl.w   #3,d0
        lea     ldr_font,a0
        adda.w  d0,a0
        movea.l bm_scr(pc),a1
        move.w  d6,d1
        mulu.w  #160,d1
        adda.w  d1,a1
        move.w  d5,d1
        lsr.w   #4,d1
        lsl.w   #3,d1
        adda.w  d1,a1
        move.w  d5,d3
        andi.w  #15,d3                  ; bit shift 0..15
        moveq   #7,d4                   ; 8 rows
.gc_ry:
        moveq   #0,d0
        move.b  (a0)+,d0
        beq.w   .gc_ny
        swap    d0
        lsl.l   #8,d0                   ; glyph byte in bits 31..24
        lsr.l   d3,d0                   ; high 16 px in d0.h, low 16 px in d0.l
        ; 1. Shadow at (x+1, y+1) in color 0 (clears all 4 planes)
        move.l  d0,d1
        lsr.l   #1,d1
        move.w  d1,d2                   ; shadow low word
        swap    d1                      ; shadow high word in d1.w
        not.w   d1
        and.w   d1,160(a1)
        and.w   d1,162(a1)
        and.w   d1,164(a1)
        and.w   d1,166(a1)
        tst.w   d2
        beq.s   .gc_fg
        cmpi.w  #304,d5
        bhs.s   .gc_fg
        not.w   d2
        and.w   d2,168(a1)
        and.w   d2,170(a1)
        and.w   d2,172(a1)
        and.w   d2,174(a1)
.gc_fg:
        ; 2. Foreground at (x, y) in color d7 (0..15)
        move.w  d0,d2                   ; fg low word
        swap    d0                      ; fg high word in d0.w
        move.w  d0,d1
        not.w   d1                      ; ~fg high word
        btst    #0,d7
        bne.s   .gf0s
        and.w   d1,(a1)
        bra.s   .gf1
.gf0s:  or.w    d0,(a1)
.gf1:   btst    #1,d7
        bne.s   .gf1s
        and.w   d1,2(a1)
        bra.s   .gf2
.gf1s:  or.w    d0,2(a1)
.gf2:   btst    #2,d7
        bne.s   .gf2s
        and.w   d1,4(a1)
        bra.s   .gf3
.gf2s:  or.w    d0,4(a1)
.gf3:   btst    #3,d7
        bne.s   .gf3s
        and.w   d1,6(a1)
        bra.s   .gf_lo
.gf3s:  or.w    d0,6(a1)
.gf_lo:
        tst.w   d2
        beq.s   .gc_ny
        cmpi.w  #304,d5
        bhs.s   .gc_ny
        move.w  d2,d1
        not.w   d1
        btst    #0,d7
        bne.s   .gl0s
        and.w   d1,8(a1)
        bra.s   .gl1
.gl0s:  or.w    d2,8(a1)
.gl1:   btst    #1,d7
        bne.s   .gl1s
        and.w   d1,10(a1)
        bra.s   .gl2
.gl1s:  or.w    d2,10(a1)
.gl2:   btst    #2,d7
        bne.s   .gl2s
        and.w   d1,12(a1)
        bra.s   .gl3
.gl2s:  or.w    d2,12(a1)
.gl3:   btst    #3,d7
        bne.s   .gl3s
        and.w   d1,14(a1)
        bra.s   .gc_ny
.gl3s:  or.w    d2,14(a1)
.gc_ny:
        adda.w  #160,a1
        dbra    d4,.gc_ry
.gc_r:  movem.l (sp)+,d0-d4/a0-a1
        rts

; ---------------------------------------------------------------------------
; fungus_depack: Exact copy of RALLY $007f1e (*FUNGUS* depacker)
;   Inputs: a0 = packed buffer, a1 = destination buffer
; ---------------------------------------------------------------------------
fungus_depack:
        move.l  #$2a46554e,d0           ; "*FUN"
        move.l  #$4755532a,d1           ; "GUS*"
.fd_sc: cmp.l   (a0)+,d0
        beq.s   .fd_m2
        cmp.l   (a0)+,d0
        bne.s   .fd_sc
.fd_m2: cmp.l   (a0)+,d1
        bne.s   .fd_sc
        subq.w  #8,a0
        movea.l -(a0),a2
        adda.l  a1,a2
        move.l  -(a0),d0
        move.l  -(a0),d4
        move.l  -(a0),d5
        move.l  -(a0),d6
        move.l  -(a0),d7
.fd_lp: add.l   d0,d0
        bne.s   .fd_b1
        move.l  d4,d0
        move.l  d5,d4
        move.l  d6,d5
        move.l  d7,d6
        move.l  -(a0),d7
        move.w  #$00ff,ccr
        addx.l  d0,d0
.fd_b1: bcs.w   .fd_lz
        moveq   #3,d1
        moveq   #0,d3
        add.l   d0,d0
        bne.s   .fd_b2
        move.l  d4,d0
        move.l  d5,d4
        move.l  d6,d5
        move.l  d7,d6
        move.l  -(a0),d7
        move.w  #$00ff,ccr
        addx.l  d0,d0
.fd_b2: bcs.s   .fd_lit
        moveq   #1,d3
        moveq   #8,d1
        bra.w   .fd_cp
.fd_l8: moveq   #8,d1
        moveq   #8,d3
.fd_lit:
        bsr.w   .fd_gb
        add.w   d2,d3
.fd_ll: moveq   #7,d1
.fd_lb: add.l   d0,d0
        bne.s   .fd_b3
        move.l  d4,d0
        move.l  d5,d4
        move.l  d6,d5
        move.l  d7,d6
        move.l  -(a0),d7
        move.w  #$00ff,ccr
        addx.l  d0,d0
.fd_b3: addx.w  d2,d2
        dbra    d1,.fd_lb
        move.b  d2,-(a2)
        dbra    d3,.fd_ll
        bra.s   .fd_chk
.fd_lz: moveq   #0,d2
        add.l   d0,d0
        bne.s   .fd_b4
        move.l  d4,d0
        move.l  d5,d4
        move.l  d6,d5
        move.l  d7,d6
        move.l  -(a0),d7
        move.w  #$00ff,ccr
        addx.l  d0,d0
.fd_b4: addx.w  d2,d2
        add.l   d0,d0
        bne.s   .fd_b5
        move.l  d4,d0
        move.l  d5,d4
        move.l  d6,d5
        move.l  d7,d6
        move.l  -(a0),d7
        move.w  #$00ff,ccr
        addx.l  d0,d0
.fd_b5: addx.w  d2,d2
        cmpi.b  #2,d2
        blt.s   .fd_s
        cmpi.b  #3,d2
        beq.s   .fd_l8
        moveq   #8,d1
        bsr.s   .fd_gb
        move.w  d2,d3
        move.w  #12,d1
        bra.s   .fd_cp
.fd_s:  moveq   #2,d3
        add.w   d2,d3
        move.w  #9,d1
        add.w   d2,d1
.fd_cp: bsr.s   .fd_gb
        lea     1(a2,d2.w),a3
.fd_cl: move.b  -(a3),-(a2)
        dbra    d3,.fd_cl
.fd_chk:
        cmpa.l  a2,a1
        bne.w   .fd_lp
        rts
.fd_gb: subq.w  #1,d1
        clr.w   d2
.fd_gl: add.l   d0,d0
        bne.s   .fd_b6
        move.l  d4,d0
        move.l  d5,d4
        move.l  d6,d5
        move.l  d7,d6
        move.l  -(a0),d7
        move.w  #$00ff,ccr
        addx.l  d0,d0
.fd_b6: addx.w  d2,d2
        dbra    d1,.fd_gl
        rts

; ---------------------------------------------------------------------------
; camp_browser: Scan CAMPAIGN\*.CRG or A:\*.CRG — styled with MENUBACK panel!
; ---------------------------------------------------------------------------
camp_browser:
        clr.b   cb_drv                  ; 0 = CAMPAIGN\, 1 = A:\
        clr.b   ldr_camp_on
.cb_rescan:
        moveq   #0,d6                   ; selected index
        clr.w   cb_count
        clr.b   ldr_camp_sel
        pea     cb_dta(pc)
        move.w  #$1a,-(sp)              ; Fsetdta
        trap    #1
        addq.l  #6,sp
        lea     cb_pat_hd(pc),a0
        tst.b   cb_drv
        beq.s   .cb_fs
        lea     cb_pat_fl(pc),a0
.cb_fs:
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$4e,-(sp)              ; Fsfirst
        trap    #1
        addq.l  #8,sp
.cb_scan_lp:
        tst.w   d0
        bne.s   .cb_scan_done
        cmpi.w  #6,cb_count
        bhs.s   .cb_scan_done
        lea     cb_entries(pc),a2
        move.w  cb_count(pc),d0
        lsl.w   #6,d0
        adda.w  d0,a2
        lea     cb_pfx_hd(pc),a0
        tst.b   cb_drv
        beq.s   .cb_pf
        lea     cb_pfx_fl(pc),a0
.cb_pf: movea.l a2,a1
.cb_cp1: move.b (a0)+,d0
        beq.s   .cb_cp1d
        move.b  d0,(a1)+
        bra.s   .cb_cp1
.cb_cp1d:
        lea     cb_dta+30(pc),a0
.cb_cp2: move.b (a0)+,d0
        move.b  d0,(a1)+
        bne.s   .cb_cp2
        movea.l a2,a0
        bsr.w   camp_try_load_hdr
        tst.w   d0
        bmi.s   .cb_nxt
        lea     32(a2),a1
        lea     crg_hdr+$0c(pc),a0
        moveq   #23,d0
.cb_ct: move.b  (a0)+,(a1)+
        dbra    d0,.cb_ct
        move.b  crg_hdr+$06(pc),56(a2)
        move.b  crg_hdr+$07(pc),57(a2)
        move.b  crg_hdr+$09(pc),58(a2)
        addq.w  #1,cb_count
.cb_nxt:
        move.w  #$4f,-(sp)              ; Fsnext
        trap    #1
        addq.l  #2,sp
        bra.s   .cb_scan_lp
.cb_scan_done:

.cb_draw:
        bsr.w   bm_draw_bg
        move.w  #32,d0
        move.w  #28,d1
        move.w  #287,d2
        move.w  #164,d3
        bsr.w   bm_draw_panel

        moveq   #88,d0
        moveq   #38,d1
        moveq   #15,d2
        lea     cb_hdr_t(pc),a0
        bsr.w   gfx_puts

        moveq   #44,d0
        moveq   #51,d1
        moveq   #1,d2                   ; yellow
        lea     cb_src_lbl(pc),a0
        bsr.w   gfx_puts
        moveq   #108,d0
        moveq   #51,d1
        moveq   #15,d2
        lea     cb_src_hd(pc),a0
        tst.b   cb_drv
        beq.s   .cb_ps
        lea     cb_src_fl(pc),a0
.cb_ps: bsr.w   gfx_puts

        cmpi.l  #$00180000,hw_phystop
        bhs.s   .cb_ram_ok
        moveq   #40,d0
        moveq   #63,d1
        moveq   #1,d2
        lea     cb_1m_note(pc),a0
        bsr.w   gfx_puts
.cb_ram_ok:
        tst.w   cb_count
        bne.s   .cb_list
        moveq   #48,d0
        moveq   #88,d1
        moveq   #14,d2
        lea     cb_empty(pc),a0
        bsr.w   gfx_puts
        bra.w   .cb_ftr
.cb_list:
        moveq   #0,d5
.cb_dlp:
        cmp.w   cb_count(pc),d5
        bhs.w   .cb_sel_info
        move.w  d5,d1
        mulu.w  #12,d1
        addi.w  #78,d1
        moveq   #15,d2
        cmp.w   d5,d6
        bne.s   .cb_nc
        ; Draw dark-navy highlight bar behind active campaign row
        move.w  d1,-(sp)
        move.w  #36,d0
        subq.w  #2,d1
        move.w  #283,d2
        move.w  d1,d3
        addi.w  #10,d3
        moveq   #2,d4
        bsr.w   gfx_bar
        move.w  (sp)+,d1
        move.w  d1,-(sp)
        moveq   #38,d0
        moveq   #1,d2
        lea     bm_chev(pc),a0
        bsr.w   gfx_puts
        move.w  (sp)+,d1
        moveq   #14,d2                  ; red active
.cb_nc:
        lea     cb_entries(pc),a2
        move.w  d5,d0
        lsl.w   #6,d0
        adda.w  d0,a2
        moveq   #48,d0
        lea     32(a2),a0
        bsr.w   gfx_puts_24
        moveq   #0,d0
        move.b  56(a2),d0
        cmpi.w  #2,d0
        bls.s   .cb_co
        moveq   #0,d0
.cb_co: lsl.w   #2,d0
        lea     cb_cnames(pc),a0
        adda.w  d0,a0
        move.w  #240,d0
        bsr.w   gfx_puts
        move.w  #268,d0
        moveq   #0,d3
        move.b  58(a2),d3
        bsr.w   gfx_put_dec2
        addq.w  #1,d5
        bra.w   .cb_dlp
.cb_sel_info:
        moveq   #44,d0
        move.w  #134,d1
        moveq   #1,d2
        lea     cb_sel_msg(pc),a0
        bsr.w   gfx_puts
        move.w  #244,d0
        move.w  #134,d1
        moveq   #15,d2
        moveq   #0,d3
        move.b  ldr_camp_sel(pc),d3
        addq.w  #1,d3
        bsr.w   gfx_put_dec2
.cb_ftr:
        moveq   #44,d0
        move.w  #149,d1
        moveq   #15,d2
        lea     cb_ftr_txt(pc),a0
        bsr.w   gfx_puts
        moveq   #64,d0
        move.w  #181,d1
        moveq   #15,d2
        lea     bm_cred(pc),a0
        bsr.w   gfx_puts

.cb_key:
        move.w  #2,-(sp)
        move.w  #2,-(sp)
        trap    #13
        addq.l  #4,sp
        move.l  d0,d1
        swap    d1
        cmpi.b  #$1b,d0                 ; ESC -> back
        beq.w   .cb_cancel
        cmpi.b  #'d',d0                 ; D -> switch HD / Floppy A:
        beq.s   .cb_swdrv
        cmpi.b  #'D',d0
        beq.s   .cb_swdrv
        tst.w   cb_count
        beq.s   .cb_key
        cmpi.b  #$48,d1                 ; Up
        beq.s   .cb_up
        cmpi.b  #$50,d1                 ; Down
        beq.s   .cb_dn
        cmpi.b  #$4b,d1                 ; Left (prev start stage)
        beq.s   .cb_sl
        cmpi.b  #$4d,d1                 ; Right (next start stage)
        beq.s   .cb_sr
        cmpi.b  #$0d,d0                 ; Return
        beq.s   .cb_go
        cmpi.b  #' ',d0                 ; Space
        beq.s   .cb_go
        bra.s   .cb_key
.cb_swdrv:
        eori.b  #1,cb_drv
        bra.w   .cb_rescan
.cb_up:
        subq.w  #1,d6
        bpl.s   .cb_upok
        move.w  cb_count(pc),d6
        subq.w  #1,d6
.cb_upok:
        clr.b   ldr_camp_sel
        bra.w   .cb_draw
.cb_dn:
        addq.w  #1,d6
        cmp.w   cb_count(pc),d6
        blt.s   .cb_dnok
        moveq   #0,d6
.cb_dnok:
        clr.b   ldr_camp_sel
        bra.w   .cb_draw
.cb_sl:
        tst.b   ldr_camp_sel
        beq.w   .cb_draw
        subq.b  #1,ldr_camp_sel
        bra.w   .cb_draw
.cb_sr:
        lea     cb_entries(pc),a2
        move.w  d6,d0
        lsl.w   #6,d0
        adda.w  d0,a2
        move.b  ldr_camp_sel(pc),d0
        addq.b  #1,d0
        cmp.b   58(a2),d0
        bhs.w   .cb_draw
        move.b  d0,ldr_camp_sel
        bra.w   .cb_draw
.cb_go:
        lea     cb_entries(pc),a0
        move.w  d6,d0
        lsl.w   #6,d0
        adda.w  d0,a0
        bsr.w   camp_try_load_hdr
        tst.w   d0
        bmi.w   .cb_draw
        move.b  #1,ldr_camp_on
        rts
.cb_cancel:
        clr.b   ldr_camp_on
        rts

; gfx_put_dec2: d3.w (0..99), d0=x, d1=y, d2=color
gfx_put_dec2:
        movem.l d0-d7,-(sp)
        move.w  d0,d5
        move.w  d1,d6
        move.w  d2,d7
        andi.l  #$000000ff,d3
        divu.w  #10,d3
        move.l  d3,-(sp)
        andi.w  #$00ff,d3
        addi.w  #'0',d3
        move.w  d3,d0
        bsr.w   gfx_char
        addq.w  #8,d5
        move.l  (sp)+,d3
        swap    d3
        andi.w  #$00ff,d3
        addi.w  #'0',d3
        move.w  d3,d0
        bsr.w   gfx_char
        movem.l (sp)+,d0-d7
        rts

; a0 = path -> reads 64 B header, validates CRG1/ver=1/1..10, copies path/meta.
; Returns d0.w = 0 ok, -1 error.
camp_try_load_hdr:
        movem.l d7/a2-a3,-(sp)
        movea.l a0,a3
        clr.w   -(sp)
        move.l  a3,-(sp)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.w   .ct_err
        move.w  d0,d7
        pea     crg_hdr(pc)
        move.l  #64,-(sp)
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)              ; Fread 64 B
        trap    #1
        lea     12(sp),sp
        move.l  d0,d1
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        cmpi.l  #64,d1
        bne.s   .ct_err
        cmpi.l  #'CRG1',crg_hdr
        bne.s   .ct_err
        cmpi.w  #1,crg_hdr+4
        bne.s   .ct_err
        move.w  crg_hdr+8(pc),d0
        beq.s   .ct_err
        cmpi.w  #12,d0
        bhi.s   .ct_err
        lea     ldr_camp_path(pc),a2
.ct_cp: move.b  (a3)+,d1
        move.b  d1,(a2)+
        bne.s   .ct_cp
        move.b  crg_hdr+6(pc),ldr_camp_def_c
        move.b  crg_hdr+7(pc),ldr_camp_def_wx
        move.b  crg_hdr+9(pc),ldr_camp_cnt
        move.w  crg_hdr+$0a(pc),ldr_camp_flags
        moveq   #0,d0
        movem.l (sp)+,d7/a2-a3
        rts
.ct_err:
        moveq   #-1,d0
        movem.l (sp)+,d7/a2-a3
        rts

bm_palette:
        dc.w    $000,$760,$003,$004,$005,$006,$117,$227
        dc.w    $337,$447,$456,$556,$566,$666,$700,$777
bm_scr:         dc.l    0
bm_has_bg:      dc.b    0
bm_has_font:    dc.b    0
        even
mb_path:        dc.b    "FILES\MENUBACK",0
bm_t_main:      dc.b    "TOYOTA CELICA GT RALLY",0
bm_t_sub:       dc.b    "ENHANCED EDITION",0
bm_chev:        dc.b    ">",0
bm_i0:          dc.b    "1. ORIGINAL GAME",0
bm_i1:          dc.b    "2. 1990 WRC SEASON",0
bm_i2:          dc.b    "3. LOAD CAMPAIGN DISK",0
bm_i3:          dc.b    "4. TRACK & CAMPAIGN EDITOR",0
bm_i4:          dc.b    "5. CAR: ",0
bm_ftr:         dc.b    "UP/DN Pick  ENTER Go  L/R Car",0
bm_cred:        dc.b    "enhanced by dad_prg v1.1",0
bm_noed_msg:    dc.b    "EDITOR.TOS missing! Key...",0
        even
bm_items:       dc.l    bm_i0,bm_i1,bm_i2,bm_i3
cb_hdr_t:       dc.b    "LOAD CAMPAIGN DISK",0
cb_src_lbl:     dc.b    "SOURCE:",0
cb_src_hd:      dc.b    "CAMPAIGN\",0
cb_src_fl:      dc.b    "A:\ (FLOPPY)",0
cb_1m_note:     dc.b    "(1MB RAM: 1 stage; 2MB+ all)",0
cb_empty:       dc.b    "No *.CRG campaigns found.",0
cb_cnames:      dc.b    "ENG",0,"MEX",0,"FIN",0
cb_sel_msg:     dc.b    "START / PRACTICE STAGE:",0
cb_ftr_txt:     dc.b    "U/D File L/R Stg D Drv ESC",0
cb_pat_hd:      dc.b    "CAMPAIGN\*.CRG",0
cb_pat_fl:      dc.b    "A:\*.CRG",0
cb_pfx_hd:      dc.b    "CAMPAIGN\",0
cb_pfx_fl:      dc.b    "A:\",0
ed_path:        dc.b    "EDITOR.TOS",0
test_crg_path:  dc.b    "CAMPAIGN\_TEST.CRG",0
wrc_crg_path:   dc.b    "CAMPAIGN\1990WRC.CRG",0
null_cmd:       dc.b    0,0
null_env:       dc.b    0,0
        even
cb_drv:         dc.b    0
ldr_camp_on:    dc.b    0
ldr_camp_def_c: dc.b    0
ldr_camp_def_wx: dc.b   0
ldr_camp_cnt:   dc.b    0
ldr_camp_sel:   dc.b    0
ldr_car:        dc.b    0
        even
ldr_camp_flags: dc.w    0
cb_count:       dc.w    0
crg_hdr:        ds.b    64
cb_dta:         ds.b    44
ldr_camp_path:  ds.b    40
cb_entries:     ds.b    8*64
ldr_font:       ds.b    768

; ---------------------------------------------------------------------------
; Group A 1990 Car Presets (6 cars x 48 B: 5 accel, 5 ratio, brake, 4 grip, pad, 16 B name)
; ---------------------------------------------------------------------------
        even
car_tbl:
        ; 0: Toyota Celica GT-Four (stock balanced)
        dc.w    32767,16384,11564,8936,7562
        dc.w    5547,2773,1958,1513,1280
        dc.w    $0028,$3200,$3000,$3800,$2300,0
        dc.b    "Celica GT-Four  "
        ; 1: Lancia Delta Integrale 16V (+12% accel, tight ratios, high tarmac grip)
        dc.w    32767,18350,12952,10008,8469
        dc.w    5713,2856,2017,1558,1318
        dc.w    $002c,$3600,$3100,$3b00,$2100,0
        dc.b    "Delta Integrale "
        ; 2: Mitsubishi Galant VR-4 (endurance tank, huge brakes, steady gravel/snow)
        dc.w    32112,16056,11333,8757,7411
        dc.w    5436,2718,1919,1483,1254
        dc.w    $0032,$3200,$3200,$3a00,$2500,0
        dc.b    "Galant VR-4     "
        ; 3: Ford Sierra RS Cosworth 4x4 (+10% top speed, loose tail!)
        dc.w    31129,15565,10986,8489,7184
        dc.w    4992,2496,1762,1362,1152
        dc.w    $0026,$2e00,$2c00,$3400,$1f00,0
        dc.b    "Sierra Cosworth "
        ; 4: Subaru Legacy RS (+4% accel, forgiving mud/snow/desert grip!)
        dc.w    32767,17039,12027,9293,7864
        dc.w    5547,2773,1958,1513,1280
        dc.w    $002a,$3400,$3500,$3d00,$2800,0
        dc.b    "Legacy RS       "
        ; 5: Mazda 323 GT-X (+15% accel, short gearing, nimble corner-carver!)
        dc.w    32767,18842,13299,10276,8696
        dc.w    5880,2940,2076,1604,1357
        dc.w    $002e,$3500,$3300,$3900,$2400,0
        dc.b    "Mazda 323 GT-X  "

cn_c0:  dc.b    "Celica GT-Four",0
cn_c1:  dc.b    "Delta Integrale",0
cn_c2:  dc.b    "Galant VR-4",0
cn_c3:  dc.b    "Sierra Cosworth",0
cn_c4:  dc.b    "Legacy RS",0
cn_c5:  dc.b    "Mazda 323 GT-X",0
cs_c0:  dc.b    "Balanced All-Rounder",0
cs_c1:  dc.b    "Fast Launch / Tarmac Grip",0
cs_c2:  dc.b    "Heavy Brakes / Endurance",0
cs_c3:  dc.b    "Top Speed / Tail-Happy",0
cs_c4:  dc.b    "Max Mud, Gravel & Snow Grip",0
cs_c5:  dc.b    "Nimble / Short-Ratio Punch",0
        even
car_names:      dc.l    cn_c0,cn_c1,cn_c2,cn_c3,cn_c4,cn_c5
car_stats:      dc.l    cs_c0,cs_c1,cs_c2,cs_c3,cs_c4,cs_c5

; ---------------------------------------------------------------------------
; Loader Data (discarded once RALLY starts)
; ---------------------------------------------------------------------------
hw_vdo:         dc.l    0
hw_mch:         dc.l    0
hw_phystop:     dc.l    0
hw_has_blt:     dc.w    0
hw_has_dma:     dc.w    0
hw_has_jag:     dc.w    0

rally_path:     dc.b    "FILES\RALLY",0
msg_err:        dc.b    "Failed to load FILES\RALLY",13,10,0
preload_list:
        dc.b    "gameback",0
        dc.b    "menuback",0
        dc.b    "sc_back",0
        dc.b    "engine",0
        dc.b    "gears",0
        dc.b    "dash90",0
        dc.b    "wipers",0
        dc.b    "speech",0
        dc.b    "wheel",0
        dc.b    "stuff",0
        dc.b    "intro",0
        dc.b    "music",0
        dc.b    "signs",0
        dc.b    "objects",0
        dc.b    "desert",0
        dc.b    "norway",0
        dc.b    "winner",0
        dc.b    "records",0
        dc.b    "Toyota",0
        dc.b    0
        even
tmp_path:       ds.b    32
