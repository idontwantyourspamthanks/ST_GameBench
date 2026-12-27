; ---------------------------------------------------------------------------
; Task 2 (Milestone 2B): Kick Off 2 Match Engine Overlay Bridge (1 MB RAM!)
;
; Replaces PM's live match path ($018ebe..$018f10) with the genuine Kick Off 2
; match engine running natively at $010000 (zero relocation!).
; AI-vs-AI quick sim ($018f12) stays 100% untouched.
;
; 1 MB RAM Layout during a match:
;   $0b3000..$0b4fff : resident patches (micro_opt + league92 + ko2_bridge)
;   $0b5000..$0b51ff : bridge state + 26 compact player results
;   $0b5200..$0b561f : Home team KO2 $41e struct
;   $0b5620..$0b5a3f : Away team KO2 $41e struct
;   $0b5a40..$0b628f : Saved PM $6800..$7050 PP PRD handler
;   $0b6290..$0b6a9f : Loaded KO2 $6800..$7020 PP KRD handler (KO2HND.BIN)
;   $0b6b00..$0bf97f : Saved PM management code ($010000..$018e80, 36 KB)
;   $0bf980..$0c82ff : Saved PM data+bss ($02169c..$02a000, 35 KB)
;   (Ends at $c8300 — 15 KB below VDI/screen at $cc000!)
; ---------------------------------------------------------------------------

BR_STATE        equ     $0b7b00
BR_HOME_SC      equ     BR_STATE+$000   ; .w
BR_AWAY_SC      equ     BR_STATE+$002   ; .w
BR_HOME_HUM     equ     BR_STATE+$004   ; .w
BR_AWAY_HUM     equ     BR_STATE+$006   ; .w
BR_FAST         equ     BR_STATE+$008   ; .w (0=Normal 5m, 1=Fast 3m)
BR_CUP_ET       equ     BR_STATE+$00a   ; .w (0=League, 1=Cup Extra Time)
BR_PM_A4        equ     BR_STATE+$00c   ; .l
BR_PM_84        equ     BR_STATE+$010   ; .l
BR_TOS_84       equ     BR_STATE+$014   ; .l
BR_KICK_DIR     equ     BR_STATE+$018   ; .w (bit0=up/down, bit1=kickoff team)
BR_WEEK_SEED    equ     BR_STATE+$01a   ; .w (week number for ref/weather variety)
BR_SAV_70       equ     BR_STATE+$01c   ; .l saved $70.w VBL
BR_SAV_118      equ     BR_STATE+$020   ; .l saved $118.w IKBD
BR_KBDVBASE     equ     BR_STATE+$024   ; .l saved Kbdvbase()
BR_SAV_MVEC     equ     BR_STATE+$028   ; .l saved Kbdvbase+$10 (mousevec)
BR_SAV_JVEC     equ     BR_STATE+$02c   ; .l saved Kbdvbase+$18 (joyvec)
BR_OLD_SSP      equ     BR_STATE+$030   ; .l saved old SSP across .rs_d!
BR_OLD_SR       equ     BR_STATE+$034   ; .w saved old SR across .rs_d!
BR_LINEA_BASE   equ     BR_STATE+$038   ; .l saved Line-A base ptr from $a000!
BR_RESULTS      equ     BR_STATE+$040   ; 26 x 10 bytes = 260 bytes (+$040..+$143)
BR_LINEA_SAVE   equ     BR_STATE+$150   ; 8 bytes ($2e..$35 of Line-A vars)
BR_MFP_SAVE     equ     BR_STATE+$160   ; 24 bytes: $110,$114,$120,$134 + IERA/IERB/IMRA/IMRB
BR_IS_STE       equ     BR_STATE+$178   ; .w: 1 = Atari STE/Mega STE detected, 0 = plain ST
BR_SAV_A0       equ     BR_STATE+$17c   ; .l: saved $a0.w (TRAP #8) vector for STE Blitter call
BR_RNG_SEED     equ     BR_STATE+$180   ; .l: live VBL counter ($466.w) captured before KO2 PRNG seed!
BR_HOME_K1      equ     BR_STATE+$184   ; .w: Home team 1st kit (packed word)
BR_HOME_K2      equ     BR_STATE+$186   ; .w: Home team 2nd kit (packed word)
BR_AWAY_K1      equ     BR_STATE+$188   ; .w: Away team 1st kit (packed word)
BR_AWAY_K2      equ     BR_STATE+$18a   ; .w: Away team 2nd kit (packed word)
BR_HOME_ALT     equ     BR_STATE+$18c   ; .w: 0 = Home wearing 1st kit, 1 = wearing 2nd kit
BR_AWAY_ALT     equ     BR_STATE+$18e   ; .w: 0 = Away wearing 1st kit, 1 = wearing 2nd kit
BR_SAV_448      equ     BR_STATE+$190   ; .w: saved TOS palmode ($448.w) before auto-50Hz switch
BR_SAV_820A     equ     BR_STATE+$192   ; .b: saved Shifter syncmode ($ffff820a.w) before auto-50Hz switch
BR_DID_50HZ     equ     BR_STATE+$193   ; .b: 1 = switched colour monitor to 50 Hz PAL for match
BR_SAV_VBLQ     equ     BR_STATE+$194   ; .l: saved PM *($25c7e.l) _vblqueue entry ($0215ec)
BR_LOAD_SCR     equ     BR_STATE+$198   ; .l: active screen base for Line-Up / KO2 load % bar
BR_SWAPPED_B    equ     BR_STATE+$19c   ; .w: 1 = Disk 2 auto-detected in Drive B: (zero-swap!)
BR_WANT_DRV     equ     BR_STATE+$19e   ; .w: -1 = current drive, 0 = A:, 1 = B: (for HAGA Fopen hook)
BR_FORCE_MC     equ     BR_STATE+$1a0   ; .w: 1 = force TOS hdv_mediach(0)=2 once after A: disk swap!

KO2_STE_BASE    equ     $0ae940         ; $0ae940..$0b0eff (9.6 KB) for KO2STE.BIN (above FILES.CR $09d000..$0ae940!)

KO2_HOME_TEAM   equ     $0b7cd0         ; $41e bytes ($0b7cd0..$0b80ee)
KO2_AWAY_TEAM   equ     $0b80f0         ; $41e bytes ($0b80f0..$0b850e)
PM_HND_SAVE     equ     $0b8510         ; $850 bytes ($0b8510..$0b8d60)
KO2_HND_BUF     equ     $0b8d60         ; $820 bytes ($0b8d60..$0b9580)
PM_DATA1_SAVE   equ     $0b9580         ; $740 bytes ($0219c0..$022100 -> $0b9cc0)
PM_DATA2_SAVE   equ     $0b9cc0         ; $3e00 bytes ($025900..$029700 -> $0bdac0)
KO2_REPLAY_BUF  equ     $0bdb00         ; $6014 bytes ($0bdb00..$0c3b14 < $0c4000; 1MB shrinks to $0bdd84 < $0bdde4!)
KO2_SCRATCH_BUF equ     $099000         ; $2c00 bytes temp depack scratch during $015f4c ($099000..$09bc00 < $09d000!)
KO2_FILES_CR    equ     $09d000         ; $11940 bytes ($09d000..$0ae940 < KO2_STE_BASE $0ae940!)

KO2_A4          equ     $0284aa
PM_HUM_KIT_OFF  equ     -$24c8          ; Home (1st) kit saved in every PM savegame & DEMO92.DAT!
PM_HUM_AWAY_OFF equ     -$24c6          ; Away (2nd) kit saved in every PM savegame & DEMO92.DAT!

; Called from boot_entry; returns d0=0 ok, d0!=0 fail
init_ko2_bridge:
        cmpi.l  #$2f3c0001,$01d042.l    ; Malloc($1d4c0)
        bne.s   .k2_fail
        cmpi.w  #$d4c0,$01d046.l
        bne.s   .k2_fail
        cmpi.l  #$396cd28a,$018ebe.l    ; move.w -$2d76(a4),-$192c(a4)
        bne.s   .k2_fail

        ; 1. Shrink PM's boot match Malloc from $1d4c0 (120KB) -> $2800 (10KB)
        ;    Only allocates the two 13-player structs for AI-vs-AI quick sim,
        ;    freeing 110 KB of TOS heap for KO2's 139 KB match buffers in 1 MB RAM!
        move.w  #$4ef9,$01d042.l
        move.l  #pm_slim_match_init,$01d044.l

        ; 2. Hook PM's live human match path ($018ebe) -> ko2_bridge_match
        move.w  #$4ef9,$018ebe.l
        move.l  #ko2_bridge_match,$018ec0.l

        moveq   #0,d0
        rts
.k2_fail:
        moveq   #1,d0
        rts

; Replaces $01d042..$01d086: allocate 10 KB for AI-vs-AI quick sim structs only
pm_slim_match_init:
        move.l  #$2800,-(sp)
        move.w  #$48,-(sp)
        trap    #1
        addq.l  #6,sp
        tst.l   d0
        ble.s   .oom
        movea.l d0,a5
        move.l  d0,-$192a(a4)
        jsr     -$7f32(a4)              ; $020e68: sets -$3d6a(a4) and -$3d26(a4)!
        rts
.oom:
        jmp     -$7f38(a4)

; ---------------------------------------------------------------------------
; Main Bridge: entered at $018ebe in User mode with PM's a4 = $02969a
; ---------------------------------------------------------------------------
ko2_bridge_match:
        ; Save PM state & flags
        move.l  a4,BR_PM_A4.l

        ; CRITICAL MiSTerFPGA / Real-Hardware Fix:
        ; Unhook PM's live IKBD mousevec ($02155e) AND _vblqueue cursor handler ($0215ec)
        ; BEFORE load_hd_file("KO2ENG.BIN") overwrites $010000..$024000! Otherwise releasing
        ; the mouse button or any 50/60 Hz VBL mid-load jumps into overwritten KO2 data and hangs!
        movem.l d0-d7/a0-a3,-(sp)
        move.w  #$22,-(sp)              ; XBIOS Kbdvbase()
        trap    #14
        addq.l  #2,sp
        movea.l d0,a0
        move.l  a0,BR_KBDVBASE.l
        move.l  $10(a0),BR_SAV_MVEC.l
        move.l  $18(a0),BR_SAV_JVEC.l
        lea     dummy_ikbd_rts(pc),a1
        move.l  a1,$10(a0)              ; safe resident no-op mousevec during disk load!
        move.l  a1,$18(a0)              ; safe resident no-op joyvec during disk load!
        pea     unhook_pm_vblq(pc)
        move.w  #$26,-(sp)              ; XBIOS Supexec
        trap    #14
        addq.l  #6,sp
        ; Also deselect floppy drives A & B now so KO2's $0202ac motor-off poll never hangs!
        move.w  #$0006,-(sp)
        move.w  #$1e,-(sp)              ; XBIOS #30 Ongibit(0x06)
        trap    #14
        addq.l  #4,sp

        ; Replace "Done" button on "The Line Up" screen with native progress bar + "XX%"!
        move.w  #2,-(sp)                ; XBIOS Physbase -> d0 = active display screen
        trap    #14
        addq.l  #2,sp
        move.l  d0,BR_LOAD_SCR.l
        movea.l d0,a2
        ; Tile untouched native button background (x=32..47 -> +16) across x=64..255 (+32..+127)
        ; on y=182..195 (preserves exact blue PM button texture across full bar + % area!)
        lea     182*160(a2),a0
        moveq   #13,d1
.lu_cl: move.l  16(a0),d2
        move.l  20(a0),d3
        lea     32(a0),a1               ; x=64..255 (12 word-columns = 192px)
        moveq   #11,d0
.lu_c2: move.l  d2,(a1)+
        move.l  d3,(a1)+
        dbra    d0,.lu_c2
        lea     160(a0),a0
        dbra    d1,.lu_cl
        moveq   #5,d0
        bsr.w   ko2_draw_load_pct
        movem.l (sp)+,d0-d7/a0-a3

        movea.l -$1eec(a4),a0           ; PM home team
        movea.l -$1ee8(a4),a1           ; PM away team
        move.w  $28(a0),BR_HOME_HUM.l
        move.w  $28(a1),BR_AWAY_HUM.l
        move.w  -$2d76(a4),BR_FAST.l    ; 0=Normal (5m), 1=Fast (3m)
        move.w  -$1766(a4),BR_CUP_ET.l  ; 0=League, 1=Cup Extra Time (from d0!)
        move.w  -$1ee4(a4),BR_KICK_DIR.l ; bit0=up/down, bit1=kickoff (from d1!)
        move.w  -$336c(a4),BR_WEEK_SEED.l ; current week for referee variety

        ; Look up authentic 1989-90 Home (1st) + Away (2nd) kits for BOTH clubs!
        ; lookup_team_kits(a0) -> d0.w = 1st kit, d1.w = 2nd kit
        bsr.w   lookup_team_kits
        move.w  d0,BR_HOME_K1.l
        move.w  d1,BR_HOME_K2.l
        movea.l -$1ee8(a4),a0
        bsr.w   lookup_team_kits
        move.w  d0,BR_AWAY_K1.l
        move.w  d1,BR_AWAY_K2.l

        ; Perceptual RGB clash check:
        ; 1. Start with Home 1st kit vs Away 1st kit (standard Football League rule!).
        clr.w   BR_HOME_ALT.l
        clr.w   BR_AWAY_ALT.l
        move.w  BR_HOME_K1.l,d6         ; chosen home kit
        move.w  BR_AWAY_K1.l,d4         ; chosen away kit
        move.w  d6,d0
        move.w  d4,d1
        bsr.w   kit_contrast_score      ; d0.w = perceptual contrast score (0..42+; <14 = clash!)
        cmpi.w  #14,d0
        bge.w   .kits_chosen

        ; 2. Clash detected! Try Away team's 2nd kit first (real football rule: away side changes!).
        move.w  BR_HOME_K1.l,d0
        move.w  BR_AWAY_K2.l,d1
        bsr.w   kit_contrast_score
        move.w  d0,d5                   ; best_score = score(H1, A2)
        move.w  BR_AWAY_K2.l,d4         ; best_away = A2
        move.w  #1,BR_AWAY_ALT.l
        cmpi.w  #14,d5
        bge.w   .kits_chosen            ; Away 2nd kit resolves clash cleanly!

        ; 3. Even Away 2nd kit is too close to Home 1st -> test Home 2nd vs Away 1st & 4 neutral 3rd kits,
        ;    picking whichever strip yields the MAXIMUM visual contrast!
        move.w  BR_HOME_K2.l,d0
        move.w  BR_AWAY_K1.l,d1
        bsr.w   kit_contrast_score
        cmp.w   d5,d0
        ble.s   .try_3rd
        move.w  d0,d5
        move.w  BR_HOME_K2.l,d6
        move.w  BR_AWAY_K1.l,d4
        move.w  #1,BR_HOME_ALT.l
        clr.w   BR_AWAY_ALT.l
        cmpi.w  #14,d5
        bge.s   .kits_chosen
.try_3rd:
        lea     kit_3rd_pool(pc),a3
        moveq   #3,d7                   ; 4 ultra-distinct fallback strips
.t3_lp: move.w  BR_HOME_K1.l,d0
        move.w  (a3)+,d1
        bsr.w   kit_contrast_score
        cmp.w   d5,d0
        ble.s   .t3_nx
        move.w  d0,d5
        move.w  BR_HOME_K1.l,d6
        move.w  -2(a3),d4
        clr.w   BR_HOME_ALT.l
        move.w  #1,BR_AWAY_ALT.l
        move.w  d4,BR_AWAY_K2.l         ; store as Away's toggleable 2nd strip for this match!
.t3_nx: dbra    d7,.t3_lp

.kits_chosen:
        ; Pack Home & Away teams into KO2 $41e structs
        movea.l -$1eec(a4),a0
        lea     KO2_HOME_TEAM.l,a2
        move.w  d6,d0                   ; packed home kit word
        bsr.w   pack_pm_to_ko2_team
        movea.l -$1ee8(a4),a0
        lea     KO2_AWAY_TEAM.l,a2
        move.w  d4,d0                   ; packed away kit word
        bsr.w   pack_pm_to_ko2_team
        moveq   #15,d0
        bsr.w   ko2_draw_load_pct

        ; Load KO2HND.BIN ($820 bytes) into KO2_HND_BUF via PP HD mode
        jsr     $006946.w               ; PP HD mode
        clr.w   BR_SWAPPED_B.l
        lea     ko2_hnd_fname(pc),a0
        moveq   #2,d0
        bsr.w   ensure_disk
        lea     ko2_hnd_fname(pc),a0
        lea     KO2_HND_BUF.l,a1
        move.l  #$820,d0
        bsr.w   load_hd_file
        tst.l   d0
        ble.w   .abort_restore_prd

        ; Save ONLY PM's live mutable data regions (17.3 KB -> $0b7300..$0bb840, well below 1MB HDDRIVER!)
        ; Static code+tables ($010000..$025900) are reloaded cleanly from PMCODE.BIN on match exit.
        lea     $0219c0.l,a0
        lea     PM_DATA1_SAVE.l,a1
        move.w  #($740/4-1),d0
.sv_d1: move.l  (a0)+,(a1)+
        dbra    d0,.sv_d1
        lea     $025900.l,a0
        lea     PM_DATA2_SAVE.l,a1
        move.w  #($3e00/4-1),d0
.sv_d2: move.l  (a0)+,(a1)+
        dbra    d0,.sv_d2
        moveq   #25,d0
        bsr.w   ko2_draw_load_pct

        ; Load KO2ENG.BIN ($14000 bytes) via safe buffer $0d0000 (above HAGA's
        ; TOS 3.x/4.x low-RAM swap ceiling at $016868/$01e800!), then copy to $010000.
        lea     ko2_eng_fname(pc),a0
        lea     $0d0000.l,a1
        move.l  #$14000,d0
        bsr.w   load_hd_file
        move.l  d0,-(sp)
        tst.l   d0
        ble.s   .skip_cp_ko2
        lea     $0d0000.l,a0
        lea     $010000.l,a1
        move.w  #($14000/4-1),d0
.cp_ko2:move.l  (a0)+,(a1)+
        dbra    d0,.cp_ko2
        bsr.w   br_cflush_user
.skip_cp_ko2:
        moveq   #50,d0
        bsr.w   ko2_draw_load_pct
        ; Also preload KO2STE.BIN into $0ae940 (AMIGASND.BIN is loaded directly into KO2 heap after $013450!)
        clr.w   KO2_STE_BASE.l          ; clear header magic so missing KO2STE.BIN falls back cleanly!
        lea     ko2_ste_fname(pc),a0
        lea     KO2_STE_BASE.l,a1
        move.l  #$25c0,d0               ; max 9,664 bytes ($0ae940..$0b0eff)
        bsr.w   load_hd_file
        jsr     $006942.w               ; restore PP PRD mode (before swap)
        moveq   #65,d0
        bsr.w   ko2_draw_load_pct
        move.l  (sp)+,d0
        tst.l   d0
        ble.w   .restore_pm_only

        ; Zero KO2 BSS ($024000..$028500)
        lea     $024000.l,a0
        move.w  #($4500/4-1),d0
.clr_b: clr.l   (a0)+
        dbra    d0,.clr_b

        ; Route KO2's $014c80 FILES.CR ($11940 = 72 KB) to KO2_FILES_CR ($09d000..$0ae940)
        ; using the upper tail of HAGA's 200 KB cache buffer (shrunk to $18000 = 96 KB)!
        move.w  #$4ef9,$014c80.l
        move.l  #ko2_files_alloc,$014c82.l
        ; Route KO2's $01564c replay buffer ($6014) to KO2_REPLAY_BUF ($0bb900..$0c1914) with 1MB HDDRIVER guard!
        move.w  #$4ef9,$01564c.l
        move.l  #ko2_replay_alloc,$01564e.l
        ; Route KO2's $01adb8 temporary $2c00 sprite-depack scratch buffer to KO2_SCRATCH_BUF ($099000..$09bc00)
        ; (used only during $015f4c before STE rings init, and skip its Mfree at $01ae1a!)
        move.w  #$2c7c,$01adb8.l        ; movea.l #KO2_SCRATCH_BUF,a6
        move.l  #KO2_SCRATCH_BUF,$01adba.l
        move.w  #$6010,$01adbe.l        ; bra.s $01add0
        move.w  #$6006,$01ae1a.l        ; bra.s $01ae22 (skip Mfree(a6))
        ; Route KO2's $01ffb8 temporary $1600 depack scratch buffer to KO2_SCRATCH_BUF ($099000..$09a600)!
        move.w  #$2c7c,$01ffb8.l        ; movea.l #KO2_SCRATCH_BUF,a6
        move.l  #KO2_SCRATCH_BUF,$01ffba.l
        move.w  #$6010,$01ffbe.l        ; bra.s $01ffd0
        move.w  #$6006,$01fffa.l        ; bra.s $020002 (skip Mfree(a6))
        ; Route KO2's $010a2e ($20f0 = 8.4 KB) Malloc to static $0b0f00..$0b2fef (prevents Week 2+ 1 MB OOM!)
        move.w  #$297c,$010a2e.l        ; move.l #$000b0f00,-$4450(a4)
        move.l  #$000b0f00,$010a30.l
        move.w  #$bbb0,$010a34.l        ; -$4450
        move.w  #$600a,$010a36.l        ; bra.s $010a42 (skip Malloc + beq $1189a)
        ; Skip KO2's $100000 dummy floppy spin-up delay at $01aaee (instant KRD load!)
        move.l  #1,$01aaf0.l
        ; Disable KO2's standalone Esc match-abort key ($01b64c: bra.w $1b75e -> bra.w $1b556)!
        move.l  #$6000ff08,$01b64c.l

        ; (BR_KBDVBASE / BR_SAV_MVEC / BR_SAV_JVEC already saved & safely unhooked at entry!)
        ; Enter Supervisor briefly to swap $6800 handler + $84.w vector
        clr.l   -(sp)
        move.w  #$20,-(sp)
        trap    #1
        addq.l  #6,sp
        move.l  d0,-(sp)                ; save old SSP

        move.l  $70.w,BR_SAV_70.l
        move.l  $118.w,BR_SAV_118.l
        move.l  $a0.w,BR_SAV_A0.l
        move.l  $466.w,BR_RNG_SEED.l    ; live 50Hz VBL counter for match PRNG seed!
        ; Auto-switch colour ST/STE setups (incl. NTSC/60Hz boots) into 50 Hz PAL for exact KO2 speed & full 160,256-cyc VBL!
        clr.b   BR_DID_50HZ.l
        move.b  $ffff8260.w,d0
        andi.b  #3,d0
        cmpi.b  #2,d0                   ; skip on 71 Hz monochrome monitor
        beq.s   .keep_sync
        move.w  $448.w,BR_SAV_448.l
        move.b  $ffff820a.w,BR_SAV_820A.l
        move.w  #1,$448.w               ; TOS palmode = PAL 50 Hz
        bset    #1,$ffff820a.w          ; Shifter syncmode bit 1 = 50 Hz PAL
        move.b  #1,BR_DID_50HZ.l
.keep_sync:
        lea     BR_MFP_SAVE.l,a0
        move.l  $110.w,(a0)+            ; Timer D
        move.l  $114.w,(a0)+            ; Timer C (KO2 hooks this at $018602!)
        move.l  $120.w,(a0)+            ; Timer B (HBL raster stripes!)
        move.l  $134.w,(a0)+            ; Timer A
        move.b  $00fffa07.l,(a0)+       ; IERA
        move.b  $00fffa09.l,(a0)+       ; IERB
        move.b  $00fffa13.l,(a0)+       ; IMRA
        move.b  $00fffa15.l,(a0)+       ; IMRB
        move.l  $84.w,BR_PM_84.l
        move.l  $69a0.w,BR_TOS_84.l     ; original TOS TRAP #1 saved by PMLA!
        ; Save PM $6800..$7050
        lea     $6800.w,a0
        lea     PM_HND_SAVE.l,a1
        move.w  #($850/4-1),d0
.sv_h:  move.l  (a0)+,(a1)+
        dbra    d0,.sv_h
        ; Install KO2 $6800..$7020 handler & patch dynamic HAGA/TOS pointers
        lea     KO2_HND_BUF.l,a0
        lea     $6800.w,a1
        move.w  #($820/4-1),d0
.ld_h:  move.l  (a0)+,(a1)+
        dbra    d0,.ld_h
        move.l  $608.w,$6cb8.w
        move.l  #$00018000,$6c6e.w      ; 96 KB KRD cache ($81000..$99000), leaving $99000..$9d000 scratch & $9d000..$ae940 FILES.CR!
        clr.w   $6c68.w                 ; force chunked cache mode
        move.l  $60c.w,$6c6a.w
        move.l  #-1,$6c72.w             ; invalidate KRD cache so $81000 reloads KRD!
        ; Fix PP's uncached Fread ($6ba0) which forgot to add Fseek offset $6c64.w to d4!
        move.w  #$4ef9,$6ba0.w
        move.l  #ko2_uncached_fix,$6ba2.w
        move.w  #$4e71,$6ba6.w
        move.l  BR_TOS_84.l,$6916.w
        ; Snapshot patched $6800..$7020 BACK into KO2_HND_BUF so .swap_to_ko2_hnd preserves all dynamic pointers (4MB/ACSI fix!)
        lea     $6800.w,a0
        lea     KO2_HND_BUF.l,a1
        move.w  #($820/4-1),d0
.sv_kh: move.l  (a0)+,(a1)+
        dbra    d0,.sv_kh
        move.l  #$000068c8,$84.w        ; KO2 TRAP #1 handler!

        ; Detect Atari STE (DMA Sound $ff8901 + Blitter $ff8a3c) via Bus Error probe
        clr.w   BR_IS_STE.l
        move.w  sr,d3
        move.w  #$2700,sr
        move.l  $8.w,a2
        move.l  sp,a3
        lea     .not_ste(pc),a0
        move.l  a0,$8.w
        tst.b   $00ff8901.l             ; STE DMA sound control (Bus Error on plain ST)
        tst.b   $00ff8a3c.l             ; STE Blitter control
        move.w  #1,BR_IS_STE.l
.not_ste:
        move.l  a3,sp
        move.l  a2,$8.w
        move.w  d3,sr

        ; Return to User mode
        move.w  #$20,-(sp)
        trap    #1
        addq.l  #6,sp

        ; If Atari STE detected AND KO2STE.BIN loaded cleanly (header $6000 = bra.w),
        ; install STE Amiga Audio & Visuals hooks into KO2ENG!
        tst.w   BR_IS_STE.l
        beq.s   .skip_ste_init
        cmpi.w  #$6000,KO2_STE_BASE.l
        beq.s   .do_ste_init
        clr.w   BR_IS_STE.l             ; KO2STE.BIN missing -> graceful Classic ST fallback!
        bra.s   .skip_ste_init
.do_ste_init:
        jsr     KO2_STE_BASE.l          ; ste_install_hooks
.skip_ste_init:

        ; Save Line-A base & fill pattern (PATPTR $2e(a0), PATMSK $32(a0), MFILL $34(a0))!
        dc.w    $a000                   ; Line-A init -> a0 = Line-A base
        move.l  a0,BR_LINEA_BASE.l
        move.l  $2e(a0),BR_LINEA_SAVE.l
        move.l  $32(a0),BR_LINEA_SAVE+4.l

        ; --- Run Kick Off 2 natively at $010000 with a4 = $0284aa ---
        lea     KO2_A4.l,a4
        jsr     $01fd92.l               ; KO2 system/screen/IKBD init (sets screen = $078000)
        move.l  #$00078000,BR_LOAD_SCR.l
        ; Ensure col 15 is crisp white ($0777) on KO2's fresh $078000 screen so 75..100% bar stays visible!
        move.w  #$0777,-(sp)
        move.w  #15,-(sp)
        move.w  #7,-(sp)
        trap    #14
        addq.l  #6,sp
        moveq   #75,d0
        bsr.w   ko2_draw_load_pct
        move.w  #-1,-$df0(a4)           ; initialize Joystick 1 centered (-1, NOT 0=Up!)
        move.w  #-1,-$df8(a4)           ; initialize Joystick 0 centered
        jsr     $014c6a.l               ; KO2 load FILES.CR (tactics/fonts/data -> $09d000)
        moveq   #85,d0
        bsr.w   ko2_draw_load_pct
        jsr     $0139aa.l               ; KO2 Line-A menu graphics & font init (-$7724/-$7720)!
        jsr     $015f4c.l               ; KO2 Malloc($1c138) + KRD sprites + replay buf
        moveq   #95,d0
        bsr.w   ko2_draw_load_pct
        jsr     $014e54.l               ; KO2 string/name table init
        jsr     $010044.l               ; KO2 default match options
        moveq   #100,d0
        bsr.w   ko2_draw_load_pct

        ; Seed KO2's 48-bit LFSR PRNG (-$4cf6(a4), zeroed by BSS clear!) BEFORE $013450 / $0128a4
        ; so Pitch Condition (NORMAL/WET/SOGGY/PLASTIC), Wind, and Referee genuinely randomize!
        move.l  BR_RNG_SEED.l,d0
        move.w  BR_WEEK_SEED.l,d1
        mulu.w  #257,d1
        eor.l   d1,d0
        eor.l   #$5a3c91d7,d0
        bne.s   .rng_nz
        move.l  #$13579bdf,d0
.rng_nz:
        move.l  d0,-$4cf6(a4)
        move.w  #$a5c3,-$4cf2(a4)
        moveq   #11,d7
.rng_w: jsr     -$7e54(a4)              ; whiten 48-bit LFSR
        dbra    d7,.rng_w

        ; Configure KO2 match options BEFORE $013450:
        move.w  BR_CUP_ET.l,-$34ca(a4)  ; Extra time if cup tie
        move.w  #4,-$34d0(a4)           ; Pitch type = 4 (random: normal/wet/soggy/plastic!)
        clr.w   -$34c4(a4)              ; Game speed = 0 (FULL 50 FPS! 1=25fps slow mode!)
        moveq   #1,d0                   ; Default 5-min half (PM NORMAL)
        tst.w   BR_FAST.l
        beq.s   .len_ok
        moveq   #0,d0                   ; 3-min half (PM FAST)
.len_ok:
        move.w  d0,-$34ce(a4)
        jsr     -$7e54(a4)
        move.w  -$4cf6(a4),d0
        andi.w  #3,d0                   ; Valid Wind Strength 0..3 (table -$791c has 4 words!)
        move.w  d0,-$34cc(a4)
        jsr     $013450.l               ; randomize pitch (-$4eee), wind, half-length, aftertouch, ET
        clr.w   -$34be(a4)              ; random referee (0..23)
        jsr     $0128a4.l               ; initialize KO2 Referee (-$3a66 name + traits!)

        ; Show Kick Off 2's authentic Pre-Match Screen (ko6.men: clubs, kits, ref, pitch, wind)
        ; with live interactive kit changer (Joystick + Keyboard) BEFORE loading AMIGAPx.BIN!
        bsr.w   ko2_prematch_kits

        ; Preload the chosen Home & Away kit styles (0..5) from KRD NOW while KRD cache ($81000) is active,
        ; BEFORE AMIGAPx.BIN reuses $081000..$088e1f!
        move.w  KO2_HOME_TEAM+$418.l,-$4ec8(a4)
        move.w  KO2_AWAY_TEAM+$418.l,-$4ec6(a4)
        jsr     $01af88.l               ; loads Home/Away sprites into -$1204 heap & sets -$11f4/-$11f2!
        moveq   #25,d0
        bsr.w   ko2_draw_load_pct

        ; On Atari STE: now that KRD loading is finished ($081000..$09d000 is 100% free!)
        ; and pitch condition -$4eee(a4) (0..3) is chosen, load AMIGAP0..3.BIN via proven PM HD mode!
        tst.w   BR_IS_STE.l
        beq.w   .skip_ste_pit
        ; Patch '0'..'3' in "AMIGAP0.BIN"
        move.w  -$4eee(a4),d0
        andi.w  #3,d0
        addi.b  #'0',d0
        lea     amigapit_fname(pc),a0
        move.b  d0,6(a0)
        ; Briefly swap PM_HND ($6800 + $84.w) in to load AMIGAPx.BIN via proven load_hd_file!
        pea     .swap_to_pm_hnd(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp
        jsr     $006946.w               ; PP HD mode ON
        lea     amigapit_fname(pc),a0
        lea     $081000.l,a1            ; STE_PIT_PAL ($081000..$088e1f)
        move.l  #32288,d0
        bsr.w   load_hd_file
        move.l  d0,-(sp)                ; save pitch bytes read
        moveq   #55,d0
        bsr.w   ko2_draw_load_pct
        ; Load AMIGASND.BIN directly into KO2's reserved SAMPLES.DAT buffer (STE_SND_BASE = KO2_STE_BASE+$10)!
        move.l  KO2_STE_BASE+$10.l,d0
        beq.s   .skip_asnd
        movea.l d0,a1
        lea     amigasnd_fname(pc),a0
        move.l  #$5a00,d0
        bsr.w   load_hd_file
        move.l  d0,KO2_STE_BASE+8.l
        tst.l   d0
        bgt.s   .skip_asnd
        clr.l   KO2_STE_BASE+$10.l      ; missing AMIGASND.BIN -> silent fallback
.skip_asnd:
        moveq   #75,d0
        bsr.w   ko2_draw_load_pct
        jsr     $006942.w               ; PP PRD mode restored
        pea     .swap_to_ko2_hnd(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp
        move.l  (sp)+,d0                ; bytes read (32288 = ok!)
        jsr     KO2_STE_BASE+12.l       ; ste_init_pitch(d0 = bytes_read)
        moveq   #100,d0
        bsr.w   ko2_draw_load_pct
        bra.s   .skip_ste_pit

.swap_to_pm_hnd:
        lea     PM_HND_SAVE.l,a0
        lea     $6800.w,a1
        move.w  #($850/4-1),d0
.sp1:   move.l  (a0)+,(a1)+
        dbra    d0,.sp1
        move.l  BR_PM_84.l,$84.w
        rts

.swap_to_ko2_hnd:
        lea     KO2_HND_BUF.l,a0
        lea     $6800.w,a1
        move.w  #($820/4-1),d0
.sk1:   move.l  (a0)+,(a1)+
        dbra    d0,.sk1
        move.l  #$000068c8,$84.w
        rts
.skip_ste_pit:
        ; Deselect floppy drives A & B (PSG reg 14 bits 1..2 = 1 via XBIOS Ongibit)
        ; so the floppy motor stops cleanly during the match and KO2's $0202ac
        ; Giaccess(0,14) motor-off poll never hangs when booting from floppy!
        move.w  #$0006,-(sp)
        move.w  #$1e,-(sp)              ; XBIOS #30 Ongibit(0x06)
        trap    #14
        addq.l  #4,sp

        ; Configure Home/Away controllers & kickoff direction AFTER $013450
        ; Supports 1P vs CPU (Joy 1) AND 2P Head-to-Head (Home = Joy 1 Port 1, Away = Joy 2 Port 0)!
        clr.l   -$4f62(a4)
        clr.l   -$4f5e(a4)
        tst.w   BR_HOME_HUM.l
        beq.s   .away_hum
        lea     -$df0(a4),a2            ; Joystick 1 (Port 1) for Home
        move.l  a2,-$4f62(a4)
        tst.w   BR_AWAY_HUM.l
        beq.s   .ctrl_ok
        lea     -$df8(a4),a2            ; Joystick 2 (Port 0) for Away (2-Player Derby!)
        move.l  a2,-$4f5e(a4)
        bra.s   .ctrl_ok
.away_hum:
        lea     -$df0(a4),a2            ; Joystick 1 (Port 1) for Away
        move.l  a2,-$4f5e(a4)
.ctrl_ok:
        move.w  BR_KICK_DIR.l,d0
        move.w  d0,d1
        andi.w  #1,d1
        move.w  d1,-$4f50(a4)           ; Up Pitch (0) / Down Pitch (1)
        lsr.w   #1,d0
        andi.w  #1,d0
        move.w  d0,-$4f52(a4)           ; Kickoff team (0=Home, 1=Away)
        clr.l   -$4f4e(a4)
        lea     KO2_HOME_TEAM.l,a0
        lea     KO2_AWAY_TEAM.l,a1
        jsr     $0131b2.l               ; apply tactics
        lea     KO2_HOME_TEAM.l,a0
        lea     KO2_AWAY_TEAM.l,a1
        jsr     $0160c8.l               ; === PLAY KICK OFF 2 MATCH! ===

        ; Save scores & 13+13 player results from KO2 structs
        move.w  d0,BR_HOME_SC.l
        move.w  d1,BR_AWAY_SC.l
        lea     BR_RESULTS.l,a2
        movea.l -$5012(a4),a0           ; KO2 home 13 players (stride $186)
        bsr.w   extract_ko2_results
        movea.l -$4fbc(a4),a0           ; KO2 away 13 players (stride $186)
        bsr.w   extract_ko2_results

        ; Free KO2's $1c138 Malloc block -> zero memory leak!
        move.l  -$1170(a4),d0
        beq.s   .f_done
        move.l  d0,-(sp)
        move.w  #$49,-(sp)
        trap    #1
        addq.l  #6,sp
.f_done:

        ; 1. Restore PM's $6800 handler, $84.w, VBL/IKBD/Kbdvbase vectors, and Line-A PATPTR
        clr.l   -(sp)
        move.w  #$20,-(sp)
        trap    #1
        addq.l  #6,sp
        move.l  d0,BR_OLD_SSP.l

        move.w  sr,BR_OLD_SR.l
        move.w  #$2700,sr
        tst.w   BR_IS_STE.l
        beq.s   .skip_ste_clean
        jsr     KO2_STE_BASE+4.l        ; ste_cleanup (stop STE DMA + reset STE shifter)
.skip_ste_clean:
        tst.b   BR_DID_50HZ.l
        beq.s   .skip_sync_rest
        move.w  BR_SAV_448.l,$448.w
        move.b  BR_SAV_820A.l,$ffff820a.w
.skip_sync_rest:
        move.l  BR_SAV_70.l,$70.w
        move.l  BR_SAV_118.l,$118.w
        move.l  BR_SAV_A0.l,$a0.w
        lea     BR_MFP_SAVE.l,a0
        move.l  (a0)+,$110.w            ; restore Timer D
        move.l  (a0)+,$114.w            ; restore Timer C (unhook KO2 $018602!)
        move.l  (a0)+,$120.w            ; restore Timer B
        move.l  (a0)+,$134.w            ; restore Timer A
        move.b  (a0)+,$00fffa07.l       ; IERA
        move.b  (a0)+,$00fffa09.l       ; IERB
        move.b  (a0)+,$00fffa13.l       ; IMRA
        move.b  (a0)+,$00fffa15.l       ; IMRB
        clr.b   $00fffa0f.l             ; clear pending ISRA
        clr.b   $00fffa11.l             ; clear pending ISRB
        ; Keep mousevec/joyvec on dummy_ikbd_rts while PMCODE.BIN reloads $010000..$025900!
        movea.l BR_KBDVBASE.l,a0
        lea     dummy_ikbd_rts(pc),a1
        move.l  a1,$10(a0)
        move.l  a1,$18(a0)
        lea     PM_HND_SAVE.l,a0
        lea     $6800.w,a1
        move.w  #($850/4-1),d0
.rs_h:  move.l  (a0)+,(a1)+
        dbra    d0,.rs_h
        clr.b   $612f.w                 ; invalidate PM PRD cache (KO2 used $81000 for KRD!)
        move.l  BR_PM_84.l,$84.w
        movea.l BR_LINEA_BASE.l,a0
        move.l  BR_LINEA_SAVE.l,$2e(a0)
        move.l  BR_LINEA_SAVE+4.l,$32(a0)
        move.w  BR_OLD_SR.l,sr

        move.l  BR_OLD_SSP.l,-(sp)
        move.w  #$20,-(sp)
        trap    #1
        addq.l  #6,sp

.restore_pm_only:
        ; 2. Reload unmodified PM code+static data ($010000..$025900 = $15900 bytes) from PMCODE.BIN
        ; via safe buffer $0d0000 (above HAGA's TOS 3.x/4.x low-RAM swap ceiling!), then copy to $010000.
        jsr     $006946.w               ; PP HD mode
        lea     pm_code_fname(pc),a0
        lea     $0d0000.l,a1
        move.l  #$15900,d0
        bsr.w   load_hd_file
        lea     $0d0000.l,a0
        lea     $010000.l,a1
        move.w  #($15900/4-1),d0
.cp_pmr:move.l  (a0)+,(a1)+
        dbra    d0,.cp_pmr
        bsr.w   br_cflush_user
        ; If Disk 2 was in Drive B:, switch back to Drive A:; otherwise ensure Disk 1 is in A:!
        tst.w   BR_SWAPPED_B.l
        beq.s   .chk_d1
        clr.w   BR_SWAPPED_B.l
        clr.w   BR_WANT_DRV.l           ; switch HAGA back to Drive A:\FILES!
.chk_d1:
        lea     pm_prd_fname(pc),a0
        moveq   #1,d0
        bsr.w   ensure_disk
        move.w  #-1,BR_WANT_DRV.l       ; done switching drives (normal HD/floppy operation)
        jsr     $006942.w               ; restore PP PRD mode
        move.w  #$0006,-(sp)
        move.w  #$1e,-(sp)              ; XBIOS #30 Ongibit(0x06) - stop floppy motor cleanly
        trap    #14
        addq.l  #4,sp
        ; Re-apply all micro_opt + league92 + ko2_bridge hooks cleanly!
        bsr.w   reapply_pm_hooks
        bsr.w   br_cflush_user

        ; 3. Restore PM's two live mutable data chunks ($0219c0..$022100 & $025900..$029700)
        lea     PM_DATA1_SAVE.l,a0
        lea     $0219c0.l,a1
        move.w  #($740/4-1),d0
.rs_d1: move.l  (a0)+,(a1)+
        dbra    d0,.rs_d1
        lea     PM_DATA2_SAVE.l,a0
        lea     $025900.l,a1
        move.w  #($3e00/4-1),d0
.rs_d2: move.l  (a0)+,(a1)+
        dbra    d0,.rs_d2

        movea.l BR_PM_A4.l,a4

        ; NOW that PMCODE.BIN + PM_DATA1/2 are 100% back in RAM, safely re-arm PM's
        ; _vblqueue cursor handler ($0215ec) and IKBD mousevec/joyvec ($02155e)!
        pea     restore_pm_vblq_ikbd(pc)
        move.w  #$26,-(sp)              ; Supexec
        trap    #14
        addq.l  #6,sp

        ; Write scores & 13+13 player results back into PM's structs & commit via $018f5e!
        move.w  BR_HOME_SC.l,-$3ce2(a4)
        move.w  BR_AWAY_SC.l,-$3ce0(a4)
        lea     BR_RESULTS.l,a2
        movea.l -$3d6a(a4),a0           ; PM home 13 players (stride $182)
        bsr.w   inject_pm_results
        movea.l -$3d26(a4),a0           ; PM away 13 players (stride $182)
        bsr.w   inject_pm_results
        jsr     $018f5e.l               ; commit goals/cards/injuries/played to 2600-player pool!

        ; Restore IKBD mouse handler & enable mouse reporting (just like PM $018ef8)
        pea     $01b77e.l
        move.w  #$26,-(sp)              ; Supexec
        trap    #14
        addq.l  #6,sp

        ; Return d0 = home score, d1 = away score to $0166cc
        move.w  -$3ce2(a4),d0
        move.w  -$3ce0(a4),d1
        movem.l (sp)+,d2-d7/a0-a6
        rts

.abort_restore_prd:
        jsr     $006942.w
        pea     restore_pm_vblq_ikbd(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp
        moveq   #0,d0
        moveq   #0,d1
        movem.l (sp)+,d2-d7/a0-a6
        rts

unhook_pm_vblq:
        clr.l   BR_SAV_VBLQ.l
        move.l  $025c7e.l,d0            ; PM's _vblqueue slot ptr (set at boot $021556)
        beq.s   .uv_2
        movea.l d0,a0
        move.l  (a0),BR_SAV_VBLQ.l
        clr.l   (a0)                    ; disarm $0215ec before KO2ENG overwrites $0215ec!
.uv_2:  move.l  -$4102(a4),d0
        beq.s   .uv_ok
        movea.l d0,a0
        clr.l   (a0)
.uv_ok:
dummy_ikbd_rts:
        rts

restore_pm_vblq_ikbd:
        move.l  $025c7e.l,d0
        beq.s   .rv_ik
        move.l  BR_SAV_VBLQ.l,d1
        beq.s   .rv_ik
        movea.l d0,a0
        move.l  d1,(a0)
.rv_ik: movea.l BR_KBDVBASE.l,a0
        move.l  BR_SAV_MVEC.l,$10(a0)
        move.l  BR_SAV_JVEC.l,$18(a0)
        rts

; ---------------------------------------------------------------------------
; Direct-to-VRAM Load Progress Bar + "XX%" (interrupt-free, zero Line-A!)
; In: d0.w = pct (0..100). Draws at y=185..192 on BR_LOAD_SCR. Preserves all regs!
; ---------------------------------------------------------------------------
ko2_draw_load_pct:
        movem.l d0-d7/a0-a3,-(sp)
        move.l  BR_LOAD_SCR.l,d1
        beq.w   .kdp_ret
        movea.l d1,a2                   ; a2 = screen base
        move.w  d0,d6                   ; d6 = pct (0..100)

        ; 1. Clear 8-scanline trough (y=185..192, x=96..223 = 8 word-columns at +48..+111) to col 0
        lea     185*160+48(a2),a0
        moveq   #7,d1
.kdp_tr:
        movea.l a0,a1
        moveq   #7,d2
.kdp_tc:
        clr.l   (a1)+
        clr.l   (a1)+
        dbra    d2,.kdp_tc
        lea     160(a0),a0
        dbra    d1,.kdp_tr

        ; 2. Fill 6-scanline bar (y=186..191, x=96..191 = up to 96px = 6 word-columns) in col 15
        move.w  d6,d5
        mulu.w  #96,d5
        divu.w  #100,d5                 ; d5.w = filled pixels (0..96)
        lea     186*160+48(a2),a0
        moveq   #5,d3                   ; 6 columns (0..5)
.kdp_cl:
        moveq   #0,d4
        tst.w   d5
        ble.s   .kdp_wr
        moveq   #-1,d4                  ; $ffff (full 16px column)
        cmpi.w  #16,d5
        bge.s   .kdp_sub
        moveq   #-1,d4
        lsr.w   d5,d4
        not.w   d4                      ; top d5 bits set!
        moveq   #16,d5
.kdp_sub:
        subi.w  #16,d5
        move.w  d4,d0
        swap    d0
        move.w  d4,d0                   ; d0.l = [mask : mask]
        movea.l a0,a1
        moveq   #5,d1                   ; 6 scanlines (y=186..191)
.kdp_sl:
        move.l  d0,(a1)
        move.l  d0,4(a1)
        lea     160(a1),a1
        dbra    d1,.kdp_sl
.kdp_wr:
        addq.l  #8,a0
        dbra    d3,.kdp_cl

        ; 3. Format "XX%" into 8-byte stack buffer & draw at x=196, y=186 in col 15!
        subq.l  #8,sp
        movea.l sp,a1
        moveq   #0,d0
        move.w  d6,d0
        cmpi.w  #100,d0
        blt.s   .kdp_2d
        move.b  #'1',(a1)+
        move.b  #'0',(a1)+
        move.b  #'0',(a1)+
        bra.s   .kdp_pc
.kdp_2d:
        divu.w  #10,d0
        tst.w   d0
        beq.s   .kdp_1d
        addi.b  #'0',d0
        move.b  d0,(a1)+
.kdp_1d:
        swap    d0
        addi.b  #'0',d0
        move.b  d0,(a1)+
.kdp_pc:
        move.b  #'%',(a1)+
        clr.b   (a1)
        movea.l sp,a0
        lea     186*160(a2),a3
        move.w  #196,d4
        moveq   #15,d0
        bsr.w   draw_mini_str
        addq.l  #8,sp
.kdp_ret:
        movem.l (sp)+,d0-d7/a0-a3
        rts

; ---------------------------------------------------------------------------
; Helper: load_hd_file(a0=filename, a1=dest, d0.l=maxlen) -> d0.l bytes read
; ---------------------------------------------------------------------------
br_cflush_user:
        movem.l d0-d2/a0-a2,-(sp)
        pea     .cf_sup(pc)
        move.w  #$26,-(sp)              ; XBIOS Supexec
        trap    #14
        addq.l  #6,sp
        movem.l (sp)+,d0-d2/a0-a2
        rts
.cf_sup:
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

load_hd_file:
        movem.l d1-d3/a1-a2,-(sp)
        move.l  d0,d3
        movea.l a1,a2
        move.w  #0,-(sp)
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .lf_err
        move.w  d0,d2                   ; handle
        move.l  a2,-(sp)
        move.l  d3,-(sp)
        move.w  d2,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        adda.l  #12,sp
        move.l  d0,d3
        move.w  d2,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        move.l  d3,d0
        movem.l (sp)+,d1-d3/a1-a2
        rts
.lf_err:
        moveq   #-1,d0
        movem.l (sp)+,d1-d3/a1-a2
        rts

; ---------------------------------------------------------------------------
; Helper: pack_pm_to_ko2_team(a0=PM team, a2=KO2 $41e dst, d0.w=packed kit word)
; Copies team name + up to 24 players (remapping shirt 13 -> 14 for KO2!)
; ---------------------------------------------------------------------------
pack_pm_to_ko2_team:
        movem.l d0-d7/a0-a3/a5-a6,-(sp)
        move.w  d0,-(sp)                ; save packed kit word on stack
        ; Clear $41e bytes
        movea.l a2,a3
        move.w  #($41e/2-1),d1
.clr:   clr.w   (a3)+
        dbra    d1,.clr
        ; Copy 20-byte team name
        movea.l a0,a5
        movea.l a2,a3
        moveq   #19,d1
.cnm:   move.b  (a5)+,(a3)+
        dbra    d1,.cnm
        ; Copy squad players from $2c(a0) (25 word indices)
        lea     $2c(a0),a5
        lea     $16(a2),a3              ; dst player array
        moveq   #0,d5                   ; count copied (max 24)
        moveq   #0,d4                   ; bitmask of shirt numbers 1..14 seen
.pl_lp:
        cmpi.w  #24,d5
        bge.s   .pl_done
        move.w  (a5)+,d0
        bmi.s   .pl_done
        move.w  d0,-(sp)                ; save player index for v1.4 fatigue scaling
        mulu.w  #$2a,d0
        add.l   -$2e80(a4),d0
        movea.l d0,a6                   ; src 42-byte PM player
        movea.l a3,a1
        moveq   #41,d1
.cp42:  move.b  (a6)+,(a1)+
        dbra    d1,.cp42
        move.w  (sp)+,d0                ; d0 = player index, a3 = dst 42B KO2 player
        jsr     $16c02c.l               ; v14_apply_ko2_fatigue (zero KO2 engine edits!)
        ; Remap shirt 13 -> 14 for KO2's $015d0c (which looks for 1..12, 14!)
        move.b  $15(a3),d0
        move.b  d0,d1
        andi.w  #$f,d1
        cmpi.w  #13,d1
        bne.s   .sh_ok
        andi.b  #$f0,d0
        ori.b   #14,d0
        move.b  d0,$15(a3)
        moveq   #14,d1
.sh_ok:
        bset    d1,d4
        adda.l  #$2a,a3
        addq.w  #1,d5
        bra.s   .pl_lp
.pl_done:
        move.w  d5,$14(a2)              ; squad count
        ; Ensure shirts 1..12 & 14 all exist (fallback: assign unnumbered players)
        lea     $16(a2),a3
        moveq   #1,d7
.chk_sh:
        cmpi.w  #13,d7
        bne.s   .chk_bit
        moveq   #14,d7
.chk_bit:
        btst    d7,d4
        bne.s   .nxt_sh
        ; Find first player with ($15 & $f) == 0 and assign d7
        movea.l a3,a1
        move.w  d5,d2
        subq.w  #1,d2
        bmi.s   .nxt_sh
.f0:    move.b  $15(a1),d0
        andi.b  #$f,d0
        beq.s   .asg
        adda.l  #$2a,a1
        dbra    d2,.f0
        bra.s   .nxt_sh
.asg:   or.b    d7,$15(a1)
        bset    d7,d4
.nxt_sh:
        addq.w  #1,d7
        cmpi.w  #14,d7
        ble.s   .chk_sh

        ; Set KO2 tactics [0,1,2,3], active=0, unpack kit word -> style($418), col1($41a), col2($41c)
        lea     $406(a2),a3
        move.l  #0,(a3)+
        move.l  #1,(a3)+
        move.l  #2,(a3)+
        move.l  #3,(a3)+
        clr.w   $416(a2)
        move.w  (sp)+,d0                ; packed kit word: bit15=1, 12..10=style, 9..5=col1, 4..0=col2
        move.w  d0,d1
        andi.w  #31,d1                  ; col2 (0..19)
        move.w  d1,$41c(a2)
        lsr.w   #5,d0
        move.w  d0,d1
        andi.w  #31,d1                  ; col1 (0..19)
        move.w  d1,$41a(a2)
        lsr.w   #5,d0
        andi.w  #7,d0                   ; style (0..5)
        cmpi.w  #6,d0
        blt.s   .st_ok
        moveq   #1,d0
.st_ok: move.w  d0,$418(a2)
        movem.l (sp)+,d0-d7/a0-a3/a5-a6
        rts

; ---------------------------------------------------------------------------
; Helper: lookup_team_kits(a0 = PM team ptr, a4 = PM a4) -> d0.w = 1st kit, d1.w = 2nd kit
; ---------------------------------------------------------------------------
lookup_team_kits:
        movem.l d2-d3/a0-a3,-(sp)
        ; Human club? Use custom Home & Away kits (per-player slot in 2-4P hotseat!)
        move.w  $28(a0),d0
        beq.s   .ltk_ai
        cmpi.b  #1,hs_num_players.l
        ble.s   .ltk_1p
        jsr     EXT_KITS.l              ; d0=player_tag(1..4) -> d0=kit1, d1=kit2!
        tst.w   d0
        bmi.s   .ltk_h2_chk
        move.w  #$8024,d0
.ltk_h2_chk:
        tst.w   d1
        bmi.w   .ltk_ret
        bra.s   .ltk_h2_fb
.ltk_1p:
        move.w  PM_HUM_KIT_OFF(a4),d0
        bmi.s   .ltk_h2
        move.w  #$8024,d0               ; fallback Home: Plain Royal Blue / White
.ltk_h2:
        move.w  PM_HUM_AWAY_OFF(a4),d1
        bmi.w   .ltk_ret                ; valid custom Away (2nd) kit!
.ltk_h2_fb:
        ; Older save without 2nd kit: pick clean contrasting 2nd kit automatically
        move.w  d0,d2
        lsr.w   #5,d2
        andi.w  #31,d2
        lea     kit_family_tbl(pc),a2
        move.w  #$8180,d1               ; Yellow / Navy
        cmpi.b  #4,0(a2,d2.w)
        bne.w   .ltk_ret
        move.w  #$8024,d1               ; Royal Blue / White
        bra.w   .ltk_ret
.ltk_ai:
        ; Match club name against active country pack (lg_pack_ptr, follows promo/releg!)
        move.l  lg_pack_ptr.l,d1
        beq.w   .ltk_def
        movea.l d1,a1
        adda.w  LG_OFF_NAMES(a1),a1
        moveq   #0,d1                   ; idx 0..cur_total_teams-1
.ltk_lp:
        movea.l a0,a2
        movea.l a1,a3
.ltk_cm:
        move.b  (a2)+,d2
        move.b  (a3)+,d3
        cmp.b   d2,d3
        bne.s   .ltk_nx
        tst.b   d2
        bne.s   .ltk_cm
        ; Exact name match at index d1!
        add.w   d1,d1
        movea.l lg_pack_ptr.l,a2
        movea.l a2,a3
        adda.w  LG_OFF_KITS1(a2),a2
        adda.w  LG_OFF_KITS2(a3),a3
        move.w  0(a2,d1.w),d0           ; 1st (Home) kit
        move.w  0(a3,d1.w),d1           ; 2nd (Away) kit
        bra.s   .ltk_ret
.ltk_nx:
        tst.b   (a1)+
        bne.s   .ltk_nx
        addq.w  #1,d1
        cmp.w   cur_total_teams.l,d1
        blt.s   .ltk_lp
        ; Custom-renamed AI team: use its slot index in lg_pack_ptr kits1/kits2
        move.l  a0,d0
        sub.l   -$2e94(a4),d0
        divu.w  #100,d0
        cmp.w   cur_total_teams.l,d0
        bhs.s   .ltk_def
        move.w  d0,d1
        add.w   d1,d1
        movea.l lg_pack_ptr.l,a2
        movea.l a2,a3
        adda.w  LG_OFF_KITS1(a2),a2
        adda.w  LG_OFF_KITS2(a3),a3
        move.w  0(a2,d1.w),d0
        move.w  0(a3,d1.w),d1
        bra.s   .ltk_ret
.ltk_def:
        move.w  #$8024,d0
        move.w  #$8180,d1
.ltk_ret:
        movem.l (sp)+,d2-d3/a0-a3
        rts

; ---------------------------------------------------------------------------
; Perceptual RGB Contrast Scorer: kit_contrast_score(d0.w = kitA, d1.w = kitB) -> d0.w
; Computes luminance-weighted RGB distance (2*|dR| + 3*|dG| + |dB|) on ST 0..7 RGB
; between primary shirt colours, minus penalty if same colour family or patterned
; secondary colour overlaps opponent's primary shirt!
; Returns score (0..42+); < 14 indicates clashing / overly similar strips.
; ---------------------------------------------------------------------------
kit_contrast_score:
        movem.l d1-d6/a0-a1,-(sp)
        move.w  d0,d4                   ; save kitA
        move.w  d1,d5                   ; save kitB
        ; Extract primary shirt colour indices (0..19)
        lsr.w   #5,d0
        andi.w  #31,d0                  ; cA1
        lsr.w   #5,d1
        andi.w  #31,d1                  ; cB1
        bsr.s   .rgb_dist               ; d2.w = 2*|dR| + 3*|dG| + |dB| (0..42)
        move.w  d2,d6                   ; running score in d6
        ; Same perceptual colour family penalty (-10 -> forces clash on Red/Orange, Blue/Navy, White/Grey!)
        lea     kit_family_tbl(pc),a0
        move.b  0(a0,d0.w),d2
        cmp.b   0(a0,d1.w),d2
        bne.s   .kcs_pat
        subi.w  #10,d6
.kcs_pat:
        ; If kitA is patterned (style != 0, so col2 is visible on shirt!), penalize if kitA.col2 matches kitB.col1!
        move.w  d4,d2
        andi.w  #$1c00,d2
        beq.s   .kcs_pb
        move.w  d4,d0
        andi.w  #31,d0                  ; cA2
        bsr.s   .rgb_dist               ; dist(cA2, cB1)
        cmpi.w  #10,d2
        bge.s   .kcs_pb
        subq.w  #6,d6
.kcs_pb:
        ; If kitB is patterned (style != 0), penalize if kitB.col2 matches kitA.col1!
        move.w  d5,d2
        andi.w  #$1c00,d2
        beq.s   .kcs_done
        move.w  d4,d0
        lsr.w   #5,d0
        andi.w  #31,d0                  ; cA1
        move.w  d5,d1
        andi.w  #31,d1                  ; cB2
        bsr.s   .rgb_dist               ; dist(cA1, cB2)
        cmpi.w  #10,d2
        bge.s   .kcs_done
        subq.w  #6,d6
.kcs_done:
        move.w  d6,d0
        movem.l (sp)+,d1-d6/a0-a1
        rts

; Sub-helper: .rgb_dist(d0.w = colIdxA 0..19, d1.w = colIdxB 0..19) -> d2.w = 2*|dR|+3*|dG|+|dB|
; Preserves d0, d1, d4, d5, d6!
.rgb_dist:
        movem.l d0-d1/d3,-(sp)
        lea     kp_rgb_tbl(pc),a1
        add.w   d0,d0
        move.w  0(a1,d0.w),d0           ; ST RGB A ($0RGB)
        add.w   d1,d1
        move.w  0(a1,d1.w),d1           ; ST RGB B ($0RGB)
        ; Blue: |B_a - B_b| * 1
        move.w  d0,d2
        andi.w  #7,d2
        move.w  d1,d3
        andi.w  #7,d3
        sub.w   d3,d2
        bpl.s   .db_ok
        neg.w   d2
.db_ok:
        ; Green: |G_a - G_b| * 3
        lsr.w   #4,d0
        lsr.w   #4,d1
        move.w  d0,d3
        andi.w  #7,d3
        move.w  d1,-(sp)
        andi.w  #7,d1
        sub.w   d1,d3
        move.w  (sp)+,d1
        bpl.s   .dg_ok
        neg.w   d3
.dg_ok: add.w   d3,d2
        add.w   d3,d2
        add.w   d3,d2
        ; Red: |R_a - R_b| * 2
        lsr.w   #4,d0
        lsr.w   #4,d1
        andi.w  #7,d0
        andi.w  #7,d1
        sub.w   d1,d0
        bpl.s   .dr_ok
        neg.w   d0
.dr_ok: add.w   d0,d2
        add.w   d0,d2
        movem.l (sp)+,d0-d1/d3
        rts

; Helper: apply_kit_word(d0.w = packed kit word, a3 = KO2 team struct $41e)
apply_kit_word:
        move.w  d0,d1
        andi.w  #31,d1
        move.w  d1,$41c(a3)
        lsr.w   #5,d0
        move.w  d0,d1
        andi.w  #31,d1
        move.w  d1,$41a(a3)
        lsr.w   #5,d0
        andi.w  #7,d0
        cmpi.w  #6,d0
        blt.s   .akw_s
        moveq   #0,d0
.akw_s: move.w  d0,$418(a3)
        rts

; ---------------------------------------------------------------------------
; Pre-Match Screen (ko6.men): Display teams, kits, referee, pitch condition,
; wind, and allow toggling Home/Away between 1st & 2nd kits (or custom override)!
; Controls:
;   Joystick 1 Fire / Space / Return : KICK OFF!
;   Joystick 1 Up/Down (or H / U/D)  : toggle Home 1st <-> 2nd kit!
;   Joystick 1 L/R     (or A / L/R)  : toggle Away 1st <-> 2nd kit!
;   Keys 1 / 2 / 3                   : Custom Home Style / Shirt / Trim
;   Keys 4 / 5 / 6                   : Custom Away Style / Shirt / Trim
; ---------------------------------------------------------------------------
ko2_prematch_kits:
        movem.l d0-d7/a0-a3/a5-a6,-(sp)
        lea     KO2_HOME_TEAM.l,a0
        lea     KO2_AWAY_TEAM.l,a1
        jsr     $01338c.l               ; draw authentic Kick Off 2 ko6.men pre-match screen!

        ; Clear unused bottom area (y=132..199: below PITCH/WIND boxes -> zero clipping!)
        lea     $078000+132*160.l,a0
        move.w  #(68*160/4-1),d0
.pm_cb: clr.l   (a0)+
        dbra    d0,.pm_cb

        ; Set col 15 = pure crisp white ($0777) for our control legend (unused in y=0..131!)
        move.w  #$0777,-(sp)
        move.w  #15,-(sp)
        move.w  #7,-(sp)                ; XBIOS Setcolor(15, $0777)
        trap    #14
        addq.l  #6,sp

        ; Draw clean 4-line control legend centred in y=141..188
        lea     $078000+141*160.l,a3
        lea     pm_hint_l0(pc),a0
        moveq   #75,d4                  ; 34*5=170 -> (320-170)/2 = 75
        moveq   #15,d0
        bsr.w   draw_mini_str
        lea     $078000+155*160.l,a3
        lea     pm_hint_l1(pc),a0
        moveq   #75,d4
        moveq   #15,d0
        bsr.w   draw_mini_str
        lea     $078000+165*160.l,a3
        lea     pm_hint_l2(pc),a0
        moveq   #75,d4
        moveq   #15,d0
        bsr.w   draw_mini_str
        lea     $078000+181*160.l,a3
        lea     pm_hint_l3(pc),a0
        moveq   #82,d4                  ; 31*5=155 -> 82
        moveq   #15,d0
        bsr.w   draw_mini_str

        lea     KO2_HOME_TEAM.l,a5
        lea     KO2_AWAY_TEAM.l,a6
        ; NOTE: NEVER keep a2 across trap #1 / trap #14 (TOS clobbers d0-d2/a0-a2)!
        ; Read Joystick 1 directly via a4-relative -$df0(a4) (dir) & -$dee(a4) (fire)!
        ; Wait until fire button released so accidental held fire doesn't skip screen
.pm_wrel:
        move.w  #$25,-(sp)              ; XBIOS Vsync
        trap    #14
        addq.l  #2,sp
        tst.w   -$dee(a4)
        bne.s   .pm_wrel
        ; Flush any stale buffered keypresses
.pm_flsh:
        move.w  #$0b,-(sp)              ; GEMDOS Cconis
        trap    #1
        addq.l  #2,sp
        tst.w   d0
        beq.s   .pm_go
        move.w  #$08,-(sp)              ; GEMDOS Cnecin
        trap    #1
        addq.l  #2,sp
        bra.s   .pm_flsh
.pm_go:
        moveq   #-1,d5                  ; last joy dir (edge-triggered!)
.pm_loop:
        move.w  #$25,-(sp)              ; XBIOS Vsync (50 Hz poll)
        trap    #14
        addq.l  #2,sp

        ; 1. Check Joystick 1 Fire -> Kick Off!
        tst.w   -$dee(a4)
        bne.w   .pm_done

        ; 2. Check Joystick 1 Direction (edge-triggered: U/D = toggle Home 1st/2nd, L/R = toggle Away 1st/2nd!)
        move.w  -$df0(a4),d0
        cmp.w   d5,d0
        beq.s   .pm_chk_key
        move.w  d0,d5
        cmpi.w  #0,d0                   ; Joy Up -> Toggle Home 1st <-> 2nd kit
        beq.s   .h_tog
        cmpi.w  #4,d0                   ; Joy Down -> Toggle Home 1st <-> 2nd kit
        beq.s   .h_tog
        cmpi.w  #2,d0                   ; Joy Right -> Toggle Away 1st <-> 2nd kit
        beq.s   .a_tog
        cmpi.w  #6,d0                   ; Joy Left -> Toggle Away 1st <-> 2nd kit
        beq.s   .a_tog
        bra.s   .pm_chk_key

.h_tog: eori.w  #1,BR_HOME_ALT.l
        move.w  BR_HOME_K1.l,d0
        tst.w   BR_HOME_ALT.l
        beq.s   .ht_ap
        move.w  BR_HOME_K2.l,d0
.ht_ap: movea.l a5,a3
        bsr.w   apply_kit_word
        bra.w   .pm_redraw

.a_tog: eori.w  #1,BR_AWAY_ALT.l
        move.w  BR_AWAY_K1.l,d0
        tst.w   BR_AWAY_ALT.l
        beq.s   .at_ap
        move.w  BR_AWAY_K2.l,d0
.at_ap: movea.l a6,a3
        bsr.w   apply_kit_word
        bra.w   .pm_redraw

.h_c1_p: moveq  #1,d1
        lea     $41a(a5),a3
        bra.w   .mod_col
.a_c1_p: moveq  #1,d1
        lea     $41a(a6),a3
        bra.w   .mod_col

.pm_chk_key:
        move.w  #$0b,-(sp)              ; GEMDOS Cconis
        trap    #1
        addq.l  #2,sp
        tst.w   d0
        beq.w   .pm_loop
        move.w  #$08,-(sp)              ; GEMDOS Cnecin -> low byte ASCII, high word scancode
        trap    #1
        addq.l  #2,sp
        cmpi.b  #' ',d0                 ; Space -> Kick Off!
        beq.w   .pm_done
        cmpi.b  #$0d,d0                 ; Return -> Kick Off!
        beq.w   .pm_done
        cmpi.b  #'h',d0                 ; H = Toggle Home 1st/2nd kit!
        beq.w   .h_tog
        cmpi.b  #'H',d0
        beq.w   .h_tog
        cmpi.b  #'a',d0                 ; A = Toggle Away 1st/2nd kit!
        beq.w   .a_tog
        cmpi.b  #'A',d0
        beq.w   .a_tog
        cmpi.b  #'1',d0                 ; 1 = Custom Home Style (0..5)
        beq.s   .h_st
        cmpi.b  #'2',d0                 ; 2 = Custom Home Col1 (0..19)
        beq.s   .h_c1_p
        cmpi.b  #'3',d0                 ; 3 = Custom Home Col2 (0..19)
        beq.s   .h_c2_p
        cmpi.b  #'4',d0                 ; 4 = Custom Away Style (0..5)
        beq.s   .a_st
        cmpi.b  #'5',d0                 ; 5 = Custom Away Col1 (0..19)
        beq.s   .a_c1_p
        cmpi.b  #'6',d0                 ; 6 = Custom Away Col2 (0..19)
        beq.s   .a_c2_p
        swap    d0                      ; scancode in low byte
        cmpi.b  #$48,d0                 ; Up arrow -> Toggle Home 1st/2nd
        beq.w   .h_tog
        cmpi.b  #$50,d0                 ; Down arrow -> Toggle Home 1st/2nd
        beq.w   .h_tog
        cmpi.b  #$4d,d0                 ; Right arrow -> Toggle Away 1st/2nd
        beq.w   .a_tog
        cmpi.b  #$4b,d0                 ; Left arrow -> Toggle Away 1st/2nd
        beq.w   .a_tog
        bra.w   .pm_loop

.h_c2_p: moveq  #1,d1
        lea     $41c(a5),a3
        bra.s   .mod_col
.a_c2_p: moveq  #1,d1
        lea     $41c(a6),a3
        bra.s   .mod_col
.h_st:  lea     $418(a5),a3
        bra.s   .mod_st
.a_st:  lea     $418(a6),a3
.mod_st:
        move.w  (a3),d0
        addq.w  #1,d0
        cmpi.w  #6,d0
        blt.s   .st_sv
        moveq   #0,d0
.st_sv: move.w  d0,(a3)
        bra.s   .pm_redraw
.mod_col:
        move.w  (a3),d0
        add.w   d1,d0
        bpl.s   .mc_hi
        moveq   #19,d0
.mc_hi: cmpi.w  #20,d0
        blt.s   .mc_sv
        moveq   #0,d0
.mc_sv: move.w  d0,(a3)
.pm_redraw:
        movea.l a5,a0
        movea.l a6,a1
        jsr     $01331a.l               ; live-update both visual jerseys & palette slots 11..14!
        bra.w   .pm_loop

.pm_done:
        ; Replace bottom prompt line (y=179..195) with live 5%..100% progress bar while KRD/pitches load!
        lea     $078000+179*160.l,a0
        move.w  #(17*160/4-1),d0
.pm_cl: clr.l   (a0)+
        dbra    d0,.pm_cl
        moveq   #5,d0
        bsr.w   ko2_draw_load_pct
        ; Wait fire release before kicking off
.pm_wr2:
        move.w  #$25,-(sp)
        trap    #14
        addq.l  #2,sp
        tst.w   -$dee(a4)
        bne.s   .pm_wr2
        movem.l (sp)+,d0-d7/a0-a3/a5-a6
        rts

; ---------------------------------------------------------------------------
; Extract 13 KO2 player results (stride $186) -> 13 x 10 bytes at (a2)+
; ---------------------------------------------------------------------------
extract_ko2_results:
        moveq   #12,d7
.ex_lp:
        move.w  $14(a0),d0              ; shirt 0..13 (remap 13 -> 12 for PM!)
        cmpi.w  #13,d0
        bne.s   .sh_ok
        moveq   #12,d0
.sh_ok:
        move.w  d0,(a2)+
        move.w  $34(a0),(a2)+           ; played
        move.w  $a0(a0),(a2)+           ; cards
        move.w  $a8(a0),(a2)+           ; goals
        move.w  $aa(a0),(a2)+           ; injury
        adda.l  #$186,a0
        dbra    d7,.ex_lp
        rts

; Inject 13 x 10 bytes at (a2)+ -> PM 13 player structs (stride $182)
inject_pm_results:
        moveq   #12,d7
.in_lp:
        move.w  (a2)+,$14(a0)
        move.w  (a2)+,$34(a0)
        move.w  (a2)+,$a0(a0)
        move.w  (a2)+,$a8(a0)
        move.w  (a2)+,$aa(a0)
        adda.l  #$182,a0
        dbra    d7,.in_lp
        rts

ko2_uncached_fix:
        add.l   $6c64.w,d4              ; include Fseek file position!
        move.l  d4,$4(a0)
        move.l  d1,$8(a0)
        jmp     $006ba8.w

ko2_files_alloc:
        move.l  #KO2_FILES_CR,-$327e(a4)
        jmp     $014c96.l

ko2_replay_alloc:
        ; Check if full 24 KB KO2_REPLAY_BUF ($0bd700..$0c3714) fits below resident HDDRIVER/TOS ($69a0)!
        move.l  #KO2_REPLAY_BUF,-$2b8a(a4)
        cmpi.l  #$0cb000,BR_TOS_84.l
        bhs.s   .rep_full
        ; Shrink KO2 replay ring from $6000 (24 KB) -> $0270 (624B = 104x6B, $0bdb00..$0bdd84 < $0bdde4!)
        move.w  #$0137,$01568c.l
        move.w  #$0270,$01567e.l
        move.w  #$0270,$015736.l
        move.w  #$0270,$01a322.l
        move.w  #$0270,$01a36c.l
        move.w  #$0270,$01b270.l
        move.w  #$0270,$01b294.l
        move.w  #$0270,$01b2ba.l
        move.w  #$0270,$01b2e0.l
        move.w  #$0270,$01b4f4.l
        move.w  #$0270,$01f9d6.l
        move.w  #$0270,$01fa6c.l
.rep_full:
        jmp     $015664.l

; Perceptual colour-family table for KO2's 20 kit colours (0..19):
; 0=Blue, 1=White/Grey, 2=Black, 3=Red/Orange/Claret, 4=Yellow, 5=Pink/Purple, 6=Green/Teal
kit_family_tbl:
        dc.b    0,0,0,0, 1,1,1, 2, 3,3,3,3, 4, 5,5,5, 6,6, 0,6
        even
; 4 ultra-distinct 3rd-kit fallback strips (Yellow/Navy, White/Black, Red/White, RoyalBlue/White)
kit_3rd_pool:
        dc.w    $8180,$8087,$8144,$8024
pm_hint_l0:
        dc.b    "MATCH KIT CHECK - AUTO CLASH AVOID",0
pm_hint_l1:
        dc.b    "HOME: U/D OR H 1ST/2ND  1-3 CUSTOM",0
pm_hint_l2:
        dc.b    "AWAY: L/R OR A 1ST/2ND  4-6 CUSTOM",0
pm_hint_l3:
        dc.b    "PRESS FIRE OR SPACE TO KICK OFF",0
pm_loading_s:
        dc.b    "LOADING...",0
pm_load_match_s:
        dc.b    "LOADING MATCH...",0
        even
ko2_hnd_fname:
        dc.b    "KO2HND.BIN",0
ko2_eng_fname:
        dc.b    "KO2ENG.BIN",0
ko2_ste_fname:
        dc.b    "KO2STE.BIN",0
amigasnd_fname:
        dc.b    "AMIGASND.BIN",0
amigapit_fname:
        dc.b    "AMIGAP0.BIN",0
pm_code_fname:
        dc.b    "PMCODE.BIN",0
pm_prd_fname:
        dc.b    "PRD",0
pm_files_dir:
        dc.b    "\FILES",0
pm_mc_dummy:
        dc.b    "A:\X",0
pm_swap_d1:
        dc.b    "INSERT DISK 1 (MANAGER DISK)",0
pm_swap_d2:
        dc.b    "INSERT DISK 2 (MATCH DISK)",0
pm_swap_sub:
        dc.b    "INTO DRIVE A: AND PRESS ANY KEY",0
        even

; ---------------------------------------------------------------------------
; 2-Disk 800 KB DS/DD Floppy Support (ZERO overhead on Hard Disk / VHD!)
; Installs a 6-byte hook at HAGA's live TOS Fopen ($xx901e) so drive switching
; (Drive B: auto-detect) and E_CHNG (-14) + Dsetpath("\FILES") recovery run
; directly inside HAGA's own restored TOS low-RAM context!
; ---------------------------------------------------------------------------
ensure_disk:
        movem.l d0-d7/a0-a5,-(sp)
        movea.l a0,a5                   ; a5 = probe filename ("KO2HND.BIN" or "PRD")
        move.w  d0,d6                   ; d6 = disk number (1 or 2)
        clr.w   BR_FORCE_MC.l           ; always start clean (never stale RAM!)
        ; Fast path BEFORE touching HAGA or any floppy drive:
        ; On Hard Disk / VHD / GEMDOS, the file is already on the current drive -> return immediately!
        bsr.w   ed_probe
        bpl.w   .ed_done

        ; Only install HAGA's Fopen hook if the file was NOT on the current drive (2-disk floppy!)
        bsr.w   ed_install_haga_hook

        ; If asking for Disk 2, silently check if Disk 2 is in Drive B: (zero-swap dual-drive!)
        ; (Silence TOS etv_critic $0404.w during B: probe so empty Drive B: never pops a GEM alert!)
        cmpi.w  #2,d6
        bne.s   .ed_prompt
        move.w  #1,BR_WANT_DRV.l        ; tell HAGA Fopen hook to use Drive B:\FILES
        bsr.w   ed_probe
        bmi.s   .ed_no_b
        move.w  #1,BR_SWAPPED_B.l       ; Found Disk 2 in Drive B: — zero swaps!
        bra.w   .ed_done
.ed_no_b:
        clr.w   BR_WANT_DRV.l           ; back to Drive A:\FILES

.ed_prompt:
        ; Stop floppy motor cleanly before prompting
        move.w  #$0006,-(sp)
        move.w  #$1e,-(sp)              ; XBIOS Ongibit(0x06)
        trap    #14
        addq.l  #4,sp

        ; Draw crisp centered prompt box on Physbase() (preserve a5 across l92_*!)
        move.l  a5,-(sp)
        move.l  ui_logbase(pc),-(sp)
        move.w  #2,-(sp)                ; XBIOS Physbase()
        trap    #14
        addq.l  #2,sp
        move.l  d0,ui_logbase
        ; Ensure readable colours: col 1=navy, col 4=white, col 11=yellow
        move.w  #$0003,-(sp)
        move.w  #1,-(sp)
        move.w  #7,-(sp)                ; Setcolor(1, $003)
        trap    #14
        addq.l  #6,sp
        move.w  #$0777,-(sp)
        move.w  #4,-(sp)
        move.w  #7,-(sp)                ; Setcolor(4, $777)
        trap    #14
        addq.l  #6,sp
        move.w  #$0770,-(sp)
        move.w  #11,-(sp)
        move.w  #7,-(sp)                ; Setcolor(11, $770)
        trap    #14
        addq.l  #6,sp

        moveq   #36,d0
        moveq   #74,d1
        move.w  #283,d2
        moveq   #125,d3
        moveq   #4,d4                   ; white border
        bsr.w   l92_fill_rect
        moveq   #37,d0
        moveq   #75,d1
        move.w  #282,d2
        moveq   #124,d3
        moveq   #1,d4                   ; navy fill
        bsr.w   l92_fill_rect

        lea     pm_swap_d2(pc),a3
        moveq   #82,d0
        cmpi.w  #2,d6
        beq.s   .ed_t1
        lea     pm_swap_d1(pc),a3
        moveq   #76,d0
.ed_t1: moveq   #88,d1
        moveq   #11,d2                  ; yellow title
        bsr.w   l92_draw_str

        lea     pm_swap_sub(pc),a3
        moveq   #67,d0
        moveq   #106,d1
        moveq   #4,d2                   ; white subtitle
        bsr.w   l92_draw_str
        move.l  (sp)+,ui_logbase
        movea.l (sp)+,a5

.ed_wait:
        move.w  #2,-(sp)                ; Bconin(2) = CON keypress
        move.w  #2,-(sp)
        trap    #13
        addq.l  #4,sp
        clr.w   BR_WANT_DRV.l           ; force Drive A:\FILES inside HAGA!
        move.w  #1,BR_FORCE_MC.l        ; force Atari TOS hdv_mediach(0)=2 to flush Disk 1 cache!
        bsr.w   ed_probe
        bmi.s   .ed_wait
.ed_done:
        movem.l (sp)+,d0-d7/a0-a5
        rts

; One-time install of haga_fopen_hook at HAGA's Fopen site (3f00 4e41 508f 3e00 6a0a)
ed_install_haga_hook:
        tst.b   ed_hooked
        bne.s   .eih_r
        move.w  #-1,BR_WANT_DRV.l
        pea     .eih_sup(pc)
        move.w  #$26,-(sp)              ; Supexec
        trap    #14
        addq.l  #6,sp
.eih_r: rts
.eih_sup:
        ; HAGA is clamped to 2 MB top ($200000) on all 2MB/4MB/14MB machines -> $001f901e!
        lea     $001f901e.l,a0
        cmpi.l  #$3f004e41,(a0)
        bne.s   .eih_no
        cmpi.l  #$508f3e00,4(a0)
        bne.s   .eih_no
        cmpi.w  #$6a0a,8(a0)
        bne.s   .eih_no
        move.w  #$4eb9,(a0)+            ; jsr haga_fopen_hook.l (6 bytes replacing 3f00 4e41 508f)
        move.l  #haga_fopen_hook,(a0)
        st      ed_hooked
.eih_no:
        rts
ed_hooked:
        dc.b    0
        even

; Runs INSIDE HAGA's live TOS context!
; Stack at entry: 0(sp)=ret ($xx9024), 4(sp)=fname.l, 8(sp)=mode.w; d0.w=$3d or $3c
haga_fopen_hook:
        move.w  d0,-(sp)                ; 0(sp)=$3d/$3c, 2(sp)=ret, 6(sp)=fname.l, 10(sp)=mode.w
        move.l  $0404.w,-(sp)           ; save TOS etv_critic (shifted stack +4!)
        lea     .hfh_crit(pc),a0
        move.l  a0,$0404.w              ; silence empty-drive GEM alert during floppy probe!
        ; If BR_FORCE_MC != 0, execute the official Atari ST one-shot forced media-change flush
        ; (hook hdv_mediach=$47e -> 2 & hdv_rw=$476 -> -14 ONCE, call Fopen("A:\X",0), restore!)
        tst.w   BR_FORCE_MC.l
        beq.s   .hfh_no_mc
        clr.w   BR_FORCE_MC.l
        move.l  $047e.w,hfh_old_mc      ; save TOS hdv_mediach
        move.l  $0476.w,hfh_old_rw      ; save TOS hdv_rw
        lea     .hfh_mc2(pc),a0
        move.l  a0,$047e.w
        lea     .hfh_rw14(pc),a0
        move.l  a0,$0476.w
        clr.w   -(sp)
        pea     pm_mc_dummy(pc)
        move.w  #$3d,-(sp)              ; Fopen("A:\X", 0) -> triggers one-shot E_CHNG & flushes A:!
        trap    #1
        addq.l  #8,sp
        move.l  hfh_old_rw(pc),$0476.w  ; ensure both vectors restored even if rw14 wasn't called
        move.l  hfh_old_mc(pc),$047e.w
        clr.w   -(sp)
        move.w  #$0e,-(sp)              ; Dsetdrv(0) = A:
        trap    #1
        addq.l  #4,sp
        bsr.w   .hfh_sf                 ; now set \FILES on the newly read disk!
.hfh_no_mc:
        move.w  BR_WANT_DRV.l,d1
        bmi.w   .hfh_op
        ; v1.5 Custom Nation Editor modes inside live TOS context:
        ;   bit 6 ($40): scan *.PMN on A:($c0), B:($c1), or current FILES\($c2) -> $0e2a40 / $0e2b00
        ;   bit 7 ($80): root-dir Fopen/Fcreate on A:($80) or B:($81) with auto-restore of boot drv!\FILES
        btst    #6,d1
        bne.s   .hfh_scan
        btst    #7,d1
        bne.w   .hfh_root
        move.w  d1,-(sp)
        move.w  #$0e,-(sp)              ; Dsetdrv(BR_WANT_DRV)
        trap    #1
        addq.l  #4,sp
        bsr.w   .hfh_sf
        bra.w   .hfh_op

.hfh_scan:
        ; Live TOS Fsfirst/Fsnext scan for *.PMN -> $0e2a40 (12 x 16 B) & $0e2b00 (.w count)
        move.w  #$19,-(sp)              ; Dgetdrv()
        trap    #1
        addq.l  #2,sp
        move.w  d0,-(sp)                ; save old drive
        move.w  BR_WANT_DRV.l,d1
        andi.w  #3,d1
        cmpi.w  #2,d1
        beq.s   .hfs_go                 ; 2 = current HD FILES\ dir
        move.w  d1,-(sp)
        move.w  #$0e,-(sp)              ; Dsetdrv(0=A:, 1=B:)
        trap    #1
        addq.l  #4,sp
        pea     pm_root_dir(pc)
        move.w  #$3b,-(sp)              ; Dsetpath("\")
        trap    #1
        addq.l  #6,sp
.hfs_go:
        pea     $0e2a00.l               ; ED_DTA
        move.w  #$1a,-(sp)              ; Fsetdta
        trap    #1
        addq.l  #6,sp
        clr.w   $0e2b00.l               ; ED_IMP_CNT = 0
        clr.w   -(sp)
        pea     pm_pmn_wild(pc)         ; "*.PMN"
        move.w  #$4e,-(sp)              ; Fsfirst
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bne.s   .hfs_dn
        lea     $0e2a40.l,a2            ; ED_IMP_LIST
.hfs_nx:
        lea     $0e2a00+30.l,a0         ; DTA filename (14 bytes)
        movea.l a2,a1
        moveq   #13,d2
.hfs_cp: move.b (a0)+,(a1)+
        dbra    d2,.hfs_cp
        clr.b   (a1)
        adda.w  #16,a2
        addq.w  #1,$0e2b00.l
        cmpi.w  #12,$0e2b00.l
        bge.s   .hfs_dn
        move.w  #$4f,-(sp)              ; Fsnext
        trap    #1
        addq.l  #2,sp
        tst.w   d0
        beq.s   .hfs_nx
.hfs_dn:
        move.w  (sp)+,d0                ; restore old drive + \FILES!
        move.w  d0,-(sp)
        move.w  #$0e,-(sp)
        trap    #1
        addq.l  #4,sp
        bsr.w   .hfh_sf
        moveq   #-1,d0                  ; dummy Fopen fails cleanly
        bra.w   .hfh_ok

.hfh_root:
        ; Single Fopen/Fcreate on Drive A:\ ($80) or B:\ ($81), then restore old drive + \FILES!
        move.w  #$19,-(sp)              ; Dgetdrv()
        trap    #1
        addq.l  #2,sp
        move.w  d0,-(sp)                ; save old drive (+2 on stack!)
        move.w  BR_WANT_DRV.l,d1
        andi.w  #7,d1
        move.w  d1,-(sp)
        move.w  #$0e,-(sp)              ; Dsetdrv(0=A:, 1=B:)
        trap    #1
        addq.l  #4,sp
        pea     pm_root_dir(pc)
        move.w  #$3b,-(sp)              ; Dsetpath("\")
        trap    #1
        addq.l  #6,sp
        move.w  6(sp),d0                ; saved $3d/$3c (+2 for old drv)
        move.w  16(sp),-(sp)            ; mode.w
        move.l  14(sp),-(sp)            ; fname.l
        move.w  d0,-(sp)                ; Fopen / Fcreate
        trap    #1
        addq.l  #8,sp
        move.w  d0,d3                   ; preserve handle/err
        move.w  (sp)+,d0                ; restore old drive
        move.w  d0,-(sp)
        move.w  #$0e,-(sp)
        trap    #1
        addq.l  #4,sp
        bsr.s   .hfh_sf
        move.w  d3,d0                   ; return handle/err!
        bra.s   .hfh_ok

.hfh_op:
        move.w  4(sp),d0                ; saved $3d/$3c
        move.w  14(sp),-(sp)            ; mode.w (shifted +4 by etv_critic save!)
        move.l  12(sp),-(sp)            ; fname.l (shifted +2 by mode push!)
        move.w  d0,-(sp)                ; Fopen / Fcreate
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bpl.s   .hfh_ok
        cmpi.w  #$3d,4(sp)              ; only retry Fopen (not Fcreate)
        bne.s   .hfh_ok
        bsr.s   .hfh_sf                 ; flush E_CHNG & re-select \FILES
        move.w  14(sp),-(sp)
        move.l  12(sp),-(sp)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
.hfh_ok:
        move.l  (sp)+,$0404.w           ; restore TOS etv_critic
        addq.l  #2,sp                   ; pop saved $3d/$3c
        movea.l (sp)+,a0                ; pop return address ($xx9024)
        addq.l  #6,sp                   ; pop fname.l + mode.w (matches original addq.l #8,sp!)
        jmp     (a0)

.hfh_crit:
        move.w  4(sp),d0                ; return TOS error code silently (no GEM alert!)
        ext.l   d0
        rts
.hfh_mc2:
        moveq   #2,d0                   ; MEDCHANGE (2) -> forces TOS GEMDOS to flush floppy cache!
        rts
.hfh_rw14:
        move.l  hfh_old_rw(pc),$0476.w  ; ONE-SHOT: restore real hdv_rw immediately so TOS retry succeeds!
        move.l  hfh_old_mc(pc),$047e.w  ; restore real hdv_mediach!
        moveq   #-14,d0                 ; E_CHNG (-14) ONCE!
        rts

.hfh_sf:
        pea     pm_files_dir(pc)
        move.w  #$3b,-(sp)              ; Dsetpath("\FILES")
        trap    #1
        addq.l  #6,sp
        cmpi.w  #-14,d0                 ; E_CHNG (media changed)? Retry once!
        beq.s   .hfh_sf
        rts

hfh_old_mc:
        dc.l    0
hfh_old_rw:
        dc.l    0
pm_root_dir:
        dc.b    92,0
pm_pmn_wild:
        dc.b    "*.PMN",0
        even

ed_probe:
        clr.w   -(sp)                   ; read-only
        move.l  a5,-(sp)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.w   d0                      ; TOS Fopen returns signed 16-bit handle/error!
        bmi.s   .ep_no
        move.w  d0,d3                   ; save handle in callee-saved d3!
        subq.l  #4,sp                   ; 4-byte stack scratch
        move.l  sp,-(sp)
        move.l  #4,-(sp)
        move.w  d3,-(sp)
        move.w  #$3f,-(sp)              ; Fread(handle, 4, sp)
        trap    #1
        adda.l  #12,sp
        addq.l  #4,sp
        move.l  d0,d4                   ; save bytes read in callee-saved d4!
        move.w  d3,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        cmpi.l  #4,d4
        bne.s   .ep_no
        moveq   #0,d0
        rts
.ep_no: moveq   #-1,d0
        rts
