; =============================================================================
; Speedball 2: Brutal Deluxe — Atari STe Enhancement Resident Engine (SB2PAT.BIN)
; Memory map (1 MB STe, strictly < $0d8000):
;   $0b5000..$0b7fff: SB2ICE.BIN (real Amiga v1.00 file $1b "Ice Cream!", 10,786 B)
;   $0b8000..$0b8fff: SB2PAT.BIN (code + vars + 4-ch Amiga bytecode engine)
;   $0b9000..$0b9fff: MIX_RING   (4 KB aligned 12,517 Hz mono DMA ring buffer)
;   $0ba000..$0d5bff: SB2SFX.BIN (111 KB: COMPLETE Amiga bank — 43 smp, 78 sc, 56 SFX)
;   $0d5c00..$0d5fff: VOL_LUTS   (4 x 256 B per-channel exact Amiga vol LUTs)
;   $0d6000..$0d63ff: MSPR_TAB   (1 KB masked sprite cache directory)
;   $0d6400..$0d7ff0: MSPR_POOL  (7 KB masked sprite cache pool)
;
; Features:
;   1. Bus-error-safe STe hardware detection (DMA Audio + Blitter).
;   2. Full 4-channel Richard Joseph Amiga bytecode engine at 12,517 Hz STe DMA:
;      ALL 43 original Amiga samples, ALL 78 scripts, ALL 56 SFX IDs, ALL 3 Paula
;      period tables (precomputed 8.8 phase steps), authentic crowd ch3 + 50/50
;      AM 10 ("Ice Cream!") on goals/own-goals, exact caller-PC overrides.
;   3. STe Blitter acceleration for arena strip copy ($01138e), opaque sprites
;      ($0131aa), and masked 32px sprites ($012918/$01268e).
;   4. Clean plain-ST fallback: on non-STe hardware, leaves YM + CPU untouched.
; =============================================================================

    org     $0b8000

ICE_BANK        equ     $0b5000
ICE_MAGIC       equ     $49434543       ; 'ICEC'
SFX_BANK        equ     $0ba000
SFX_MAGIC       equ     $53423253       ; 'SB2S'
VOL_LUTS        equ     $0d5c00         ; 4 x 256 B LUTs ($0d5c00..$0d5fff, after SB2SFX)

; SB2SFX.BIN header offsets
SB_SFX_TAB      equ     $08
SB_STEP_TAB     equ     $0c
SB_PRESETS      equ     $10
SB_AMT          equ     $14
SB_ST_MAP       equ     $18

; STe Hardware Registers
DMA_CTRL        equ     $ffff8901
DMA_START_HI    equ     $ffff8903
DMA_START_MID   equ     $ffff8905
DMA_START_LO    equ     $ffff8907
DMA_CUR_MID     equ     $ffff890b
DMA_CUR_LO      equ     $ffff890d
DMA_END_HI      equ     $ffff890f
DMA_END_MID     equ     $ffff8911
DMA_END_LO      equ     $ffff8913
DMA_MODE        equ     $ffff8921
MW_DATA         equ     $ffff8922
MW_MASK         equ     $ffff8924

; 4 KB DMA ring buffer for 12,517 Hz mixer ($0b9000..$0b9fff, aligned to $1000)
MIX_RING        equ     $0b9000
MIX_SIZE        equ     $1000
MIX_MASK        equ     $0fff
MIX_LEAD        equ     1024            ; ~82 ms ahead of DMA cursor
MIX_CAP         equ     512             ; max bytes written per VBL (even)

; Blitter Hardware Registers
BLT_SRC_XINC    equ     $ffff8a20
BLT_SRC_YINC    equ     $ffff8a22
BLT_SRC_ADDR    equ     $ffff8a24
BLT_ENDMASK1    equ     $ffff8a28
BLT_ENDMASK2    equ     $ffff8a2a
BLT_ENDMASK3    equ     $ffff8a2c
BLT_DST_XINC    equ     $ffff8a2e
BLT_DST_YINC    equ     $ffff8a30
BLT_DST_ADDR    equ     $ffff8a32
BLT_XCOUNT      equ     $ffff8a36
BLT_YCOUNT      equ     $ffff8a38
BLT_HOP         equ     $ffff8a3a
BLT_OP          equ     $ffff8a3b
BLT_CTRL        equ     $ffff8a3c
BLT_SKEW        equ     $ffff8a3d

; Masked sprite cache (128-entry direct-mapped table + 7 KB pool, strictly <$0d8000)
MSPR_TAB        equ     $0d6000
MSPR_TAB_MASK   equ     $7f
MSPR_POOL       equ     $0d6400
MSPR_POOL_END   equ     $0d7ff0

; Game hook targets in FILES/S2B (loaded at $000400)
GAME_PLAY_SFX   equ     $0134b4
GAME_SFX_TICK   equ     $01349a
GAME_ARENA_COPY equ     $01138e
GAME_SPR_OPAQUE equ     $0131aa
GAME_SPR_R32    equ     $012918
GAME_SPR_L32    equ     $01268e
GAME_MATCH_FRAME equ    $010354
GAME_ICE_INJ    equ     $00fa70         ; 2d7c 0000 5b76 000c (stretcher anim!)

; Channel struct layout (CH_SIZE = 36 bytes)
CH_SC_PTR       equ     $00             ; .l (0 = idle)
CH_SMP_BASE     equ     $04             ; .l (0 = no sample)
CH_SMP_LEN      equ     $08             ; .w (bytes)
CH_REP_START    equ     $0a             ; .w ($ffff = no loop)
CH_REP_LEN      equ     $0c             ; .w (bytes)
CH_POS_INT      equ     $0e             ; .w (sample offset)
CH_POS_FRAC     equ     $10             ; .b (0..255)
CH_PRIO         equ     $11             ; .b (priority)
CH_STEP_INT     equ     $12             ; .b (8.8 int)
CH_STEP_FRAC    equ     $13             ; .b (8.8 frac)
CH_WAIT         equ     $14             ; .w (VBLs until next opcode)
CH_VOL          equ     $16             ; .b (0..63)
CH_LUT_VOL      equ     $17             ; .b (cached vol, $ff = dirty)
CH_TSCALE       equ     $18             ; .b (750 / tempo)
CH_DUR          equ     $19             ; .b (last DUR arg)
CH_SMP          equ     $1a             ; .b (0..42)
CH_DETUNE       equ     $1b             ; .b (signed)
CH_LOOP_PTR     equ     $1c             ; .l (for op $c0/$c4)
CH_LOOP_CNT     equ     $20             ; .b
CH_TBL          equ     $21             ; .b (0..2 Paula period table)
CH_SIZE         equ     36

; =============================================================================
; Fixed Header ($0b8000)
; =============================================================================
header_magic:   dc.l    $53423250       ; +$00: 'SB2P'
entry_init:     bra.w   init_ste        ; +$04: entry point called from $006818
                dc.w    $0002           ; +$08: version 2.0 (full Amiga bytecode)
                dc.w    $0000           ; +$0a: reserved
                dc.l    0               ; +$0c: reserved

; Telemetry counters ($0b8010..$0b805d)
has_ste_dma:    dc.w    0               ; +$10
has_blitter:    dc.w    0               ; +$12
has_sfx_bank:   dc.w    0               ; +$14
active_prio:    dc.w    0               ; +$16: last triggered AM ID (debug)
cnt_sfx_calls:  dc.l    0               ; +$18
cnt_dma_plays:  dc.l    0               ; +$1c
cnt_blt_arena:  dc.l    0               ; +$20
cnt_blt_spr:    dc.l    0               ; +$24
cnt_tick:       dc.l    0               ; +$28
hooks_installed:dc.w    0               ; +$2c
blt_cache_mode: dc.w    0               ; +$2e
cnt_blt_mspr:   dc.l    0               ; +$30
mspr_pool_ptr:  dc.l    MSPR_POOL       ; +$34
cnt_mspr_miss:  dc.l    0               ; +$38
; Cached bank base pointers
sfx_tab_ptr:    dc.l    0               ; +$3c
step_tab_ptr:   dc.l    0               ; +$40
amt_base_ptr:   dc.l    0               ; +$44
sc_tab_ptr:     dc.l    0               ; +$48
smp_tab_ptr:    dc.l    0               ; +$4c
st_map_ptr:     dc.l    0               ; +$50
mix_wr_off:     dc.w    0               ; +$54
crowd_hold:     dc.w    0               ; +$56
prng_state:     dc.l    $31415926       ; +$58: Amiga PRNG seed (for 50/50 Ice Cream!)
cnt_ice_cream:  dc.w    0               ; +$5c: AM 10 trigger counter

; 4 Amiga Paula channel structs (4 x 36 = 144 bytes)
ch_state:       dcb.b   4*CH_SIZE,0

; =============================================================================
; init_ste — Safe hardware probe, mixer init, bank setup, hook installer.
; =============================================================================
init_ste:
    movem.l d0-d7/a0-a6,-(sp)
    move.w  sr,-(sp)
    ori.w   #$0700,sr

    clr.w   has_ste_dma
    clr.w   has_blitter
    clr.w   has_sfx_bank
    clr.w   active_prio
    clr.w   hooks_installed
    clr.w   mix_wr_off
    clr.w   crowd_hold
    clr.w   cnt_ice_cream
    lea     ch_state,a0
    move.w  #(4*CH_SIZE/4)-1,d0
.clr_ch:
    clr.l   (a0)+
    dbra    d0,.clr_ch

    bsr.w   probe_dma
    move.w  d0,has_ste_dma
    bsr.w   probe_blitter
    move.w  d0,has_blitter

    ; Verify SB2SFX.BIN magic 'SB2S' and flags==1 (bytecode bank)
    lea     SFX_BANK,a0
    cmp.l   #SFX_MAGIC,(a0)
    bne.s   .no_bank
    cmp.b   #1,7(a0)
    bne.s   .no_bank
    move.w  #1,has_sfx_bank
    move.l  a0,d1
    move.l  SB_SFX_TAB(a0),d0
    add.l   d1,d0
    move.l  d0,sfx_tab_ptr
    move.l  SB_STEP_TAB(a0),d0
    add.l   d1,d0
    move.l  d0,step_tab_ptr
    move.l  SB_ST_MAP(a0),d0
    add.l   d1,d0
    move.l  d0,st_map_ptr
    move.l  SB_AMT(a0),d0
    add.l   d1,d0
    move.l  d0,amt_base_ptr
    movea.l d0,a1
    move.l  (a1),d2                    ; amt sc_tab offset
    add.l   d0,d2
    move.l  d2,sc_tab_ptr
    move.l  4(a1),d2                   ; amt smp_tab offset
    add.l   d0,d2
    move.l  d2,smp_tab_ptr
.no_bank:

    tst.w   has_ste_dma
    beq.s   .skip_dma_init
    bsr.w   init_microwire
    move.b  #$00,DMA_CTRL.w
    move.b  #$81,DMA_MODE.w
.skip_dma_init:

    tst.w   has_ste_dma
    beq.w   .skip_sfx_hook
    tst.w   has_sfx_bank
    beq.w   .skip_sfx_hook

    ; Zero 4 KB MIX_RING ($0b9000..$0b9fff) and start continuous 12,517 Hz DMA
    lea     MIX_RING,a0
    move.w  #(MIX_SIZE/4)-1,d0
.clr_ring:
    clr.l   (a0)+
    dbra    d0,.clr_ring
    move.w  #MIX_LEAD,mix_wr_off

    move.b  #$00,DMA_CTRL.w
    move.b  #$81,DMA_MODE.w
    move.l  #MIX_RING,d0
    move.b  d0,DMA_START_LO.w
    lsr.l   #8,d0
    move.b  d0,DMA_START_MID.w
    lsr.l   #8,d0
    move.b  d0,DMA_START_HI.w
    move.l  #MIX_RING+MIX_SIZE,d0
    move.b  d0,DMA_END_LO.w
    lsr.l   #8,d0
    move.b  d0,DMA_END_MID.w
    lsr.l   #8,d0
    move.b  d0,DMA_END_HI.w
    move.b  #$03,DMA_CTRL.w

    ; Install SFX hook at $0134b4
    lea     GAME_PLAY_SFX,a0
    cmp.l   #$48e7fffe,(a0)
    bne.w   .skip_sfx_hook
    move.w  #$4ef9,(a0)+
    move.l  #hook_play_sfx,(a0)
    or.w    #1,hooks_installed

    ; Install VBL tick hook at $01349a
    lea     GAME_SFX_TICK,a0
    cmp.l   #$46fc2700,(a0)
    bne.s   .skip_sfx_hook
    move.w  #$4ef9,(a0)+
    move.l  #hook_sfx_tick,(a0)
    or.w    #2,hooks_installed

    ; Install match frame heartbeat hook at $010354 (kickoff, live match, replay)
    lea     GAME_MATCH_FRAME,a0
    cmp.l   #$3c3804cc,(a0)
    bne.s   .skip_sfx_hook
    cmp.l   #$0246fffe,4(a0)
    bne.s   .skip_sfx_hook
    move.w  #$4ef9,(a0)+
    move.l  #hook_match_frame,(a0)+
    move.w  #$4e71,(a0)
    or.w    #$40,hooks_installed

    ; Install injury/stretcher Ice Cream hook at $00fa70 (AM $0111f4 counterpart)
    lea     GAME_ICE_INJ,a0
    cmp.l   #$2d7c0000,(a0)
    bne.s   .skip_sfx_hook
    cmp.l   #$5b76000c,4(a0)
    bne.s   .skip_sfx_hook
    move.w  #$4ef9,(a0)+
    move.l  #hook_ice_inj,(a0)+
    move.w  #$4e71,(a0)
.skip_sfx_hook:

    tst.w   has_blitter
    beq.w   .skip_blt_hooks
    lea     GAME_ARENA_COPY,a0
    cmp.l   #$48463c3c,(a0)
    bne.s   .skip_arena_hook
    cmp.w   #$0028,4(a0)
    bne.s   .skip_arena_hook
    move.w  #$4ef9,(a0)+
    move.l  #hook_arena_copy,(a0)
    or.w    #4,hooks_installed
.skip_arena_hook:

    lea     GAME_SPR_OPAQUE,a0
    cmp.l   #$387c0098,(a0)
    bne.w   .skip_blt_hooks
    cmp.w   #$4840,4(a0)
    bne.w   .skip_blt_hooks
    move.w  #$4ef9,(a0)+
    move.l  #hook_spr_opaque,(a0)
    or.w    #8,hooks_installed

    lea     MSPR_TAB,a0
    move.w  #(128*8/4)-1,d0
.clr_mspr:
    clr.l   (a0)+
    dbra    d0,.clr_mspr
    move.l  #MSPR_POOL,mspr_pool_ptr

    lea     GAME_SPR_R32,a0
    cmp.l   #$4a006600,(a0)
    bne.s   .skip_mspr_r
    cmp.w   #$0008,4(a0)
    bne.s   .skip_mspr_r
    move.w  #$4ef9,(a0)+
    move.l  #hook_spr_r32,(a0)
    or.w    #$10,hooks_installed
.skip_mspr_r:

    lea     GAME_SPR_L32,a0
    cmp.l   #$48404840,(a0)
    bne.s   .skip_blt_hooks
    cmp.w   #$2a19,4(a0)
    bne.s   .skip_blt_hooks
    move.w  #$4ef9,(a0)+
    move.l  #hook_spr_l32,(a0)
    or.w    #$20,hooks_installed
.skip_blt_hooks:

    move.w  (sp)+,sr
    movem.l (sp)+,d0-d7/a0-a6
    jmp     $01491a

; =============================================================================
; Bus-error-safe hardware probes & Microwire init
; =============================================================================
probe_dma:
    movea.l $8.w,a1
    movea.l sp,a2
    move.l  #.berr_dma,$8.w
    moveq   #0,d0
    tst.b   DMA_CTRL.w
    moveq   #1,d0
.berr_dma:
    movea.l a2,sp
    move.l  a1,$8.w
    rts

probe_blitter:
    movea.l $8.w,a1
    movea.l sp,a2
    move.l  #.berr_blt,$8.w
    moveq   #0,d0
    tst.b   BLT_CTRL.w
    moveq   #1,d0
.berr_blt:
    movea.l a2,sp
    move.l  a1,$8.w
    rts

init_microwire:
    move.w  #$07ff,d1
    move.w  #$04e8,d0                  ; master vol 0 dB
    bsr.s   mw_write
    move.w  #$0554,d0                  ; left vol 0 dB
    bsr.s   mw_write
    move.w  #$0514,d0                  ; right vol 0 dB
    bsr.s   mw_write
    move.w  #$0486,d0                  ; treble flat
    bsr.s   mw_write
    move.w  #$0446,d0                  ; bass flat
    bsr.s   mw_write
    move.w  #$0401,d0                  ; mix DMA + YM2149
mw_write:
    move.w  d1,MW_MASK.w
    move.w  d0,MW_DATA.w
.wait:
    cmp.w   MW_MASK.w,d1
    bne.s   .wait
    rts

; =============================================================================
; hook_play_sfx — Replaces $0134b4 (d0 = ST SFX ID, d1 = priority)
; Maps ST ID (plus exact caller-PC overrides) to Amiga ID 0..55 and triggers
; Richard Joseph's 4-channel bytecode engine. Suppresses YM beep cleanly.
; =============================================================================
hook_play_sfx:
    addq.l  #1,cnt_sfx_calls
    movem.l d0-d4/a0-a4,-(sp)
    move.l  40(sp),d4                  ; caller return PC (10 longs * 4 = 40!)

    ; Exact caller-PC overrides where ST reused an ID for multiple Amiga SFX
    cmp.l   #$00f332,d4                ; ST $00f32c (was ID 0) -> AM 43
    bne.s   .chk_c92c
    moveq   #43,d0
    moveq   #0,d1
    bra.s   .have_am
.chk_c92c:
    cmp.l   #$00c932,d4                ; ST $00c92c (was ID 2) -> AM 53
    bne.s   .map_st
    moveq   #53,d0
    moveq   #5,d1
    bra.s   .have_am

.map_st:
    and.l   #$ffff,d0
    cmp.w   #42,d0
    bhs.w   .done
    movea.l st_map_ptr,a0
    move.b  (a0,d0.w),d0
    and.w   #$ff,d0
    ; Authentic Amiga 50/50 "Ice Cream!" (AM 10, ch0) on goal/own-goal banners!
    cmp.l   #$00c6e6,d4                ; ST $00c6e0 (SCORED / OWN GOAL)
    beq.s   .maybe_ice
    cmp.l   #$00c110,d4                ; ST $00c10a (GOAL / MATCH OVER)
    bne.s   .have_am
.maybe_ice:
    bsr.w   next_rand
    btst    #5,d2
    beq.s   .have_am
    move.w  d0,-(sp)
    move.w  d1,-(sp)
    moveq   #10,d0                     ; AM 10 ("Ice cream! Ice cream!" ch0 sc17)
    moveq   #1,d1
    bsr.w   play_amiga_sfx
    addq.w  #1,cnt_ice_cream
    move.w  (sp)+,d1
    move.w  (sp)+,d0

.have_am:
    bsr.w   play_amiga_sfx
    addq.l  #1,cnt_dma_plays
.done:
    movem.l (sp)+,d0-d4/a0-a4
    rts

; Tiny LCG PRNG matching Amiga $014ec4 spirit -> returns result in d2.l
next_rand:
    move.l  prng_state,d2
    add.l   cnt_tick,d2
    rol.l   #7,d2
    add.l   #$12345679,d2
    move.l  d2,prng_state
    rts

; =============================================================================
; play_amiga_sfx — d0.w = Amiga SFX ID (0..55), d1.b = priority
; Starts each non-zero channel script in the Amiga $013958 table.
; =============================================================================
play_amiga_sfx:
    cmp.w   #56,d0
    bhs.w   .ret
    move.w  d0,active_prio
    move.w  sr,-(sp)
    ori.w   #$0700,sr

    move.w  d0,d2
    mulu.w  #6,d2
    movea.l sfx_tab_ptr,a0
    lea     2(a0,d2.w),a0              ; a0 -> chs[0..3] bytes
    lea     ch_state,a4
    moveq   #0,d3                      ; channel index 0..3
.ch_loop:
    moveq   #0,d2
    move.b  (a0)+,d2                   ; script ID for this channel
    beq.s   .next_ch
    ; AM 0 unconditionally silences ch0..2 (leaves ch3 crowd alone)
    tst.w   d0
    beq.s   .start_it
    tst.l   CH_SC_PTR(a4)
    beq.s   .start_it
    cmp.b   CH_PRIO(a4),d1
    bhs.s   .start_it
    cmp.b   #2,CH_PRIO(a4)
    bhi.s   .next_ch
.start_it:
    movea.l sc_tab_ptr,a1
    lsl.w   #2,d2
    move.l  (a1,d2.w),d2
    add.l   amt_base_ptr,d2
    move.l  d2,CH_SC_PTR(a4)
    clr.l   CH_SMP_BASE(a4)
    clr.w   CH_WAIT(a4)
    move.b  d1,CH_PRIO(a4)
    move.b  #63,CH_VOL(a4)
    move.b  #$ff,CH_LUT_VOL(a4)
    move.b  #4,CH_TSCALE(a4)
    move.b  #4,CH_DUR(a4)
    clr.b   CH_DETUNE(a4)
    clr.b   CH_LOOP_CNT(a4)
    movem.l d0-d3/a0,-(sp)
    bsr.w   step_channel
    movem.l (sp)+,d0-d3/a0
.next_ch:
    adda.w  #CH_SIZE,a4
    addq.w  #1,d3
    cmp.w   #4,d3
    blo.s   .ch_loop

    move.w  (sp)+,sr
.ret:
    rts

; =============================================================================
; step_channel — Advances one channel's Amiga bytecode script (a4 = channel)
; Implements all 14 opcodes used across all 78 scripts in amtunenew.bin.unp.
; =============================================================================
step_channel:
    move.l  CH_SC_PTR(a4),d0
    beq.w   .done
    movea.l d0,a2
    moveq   #63,d4                     ; safety step limit per VBL
.op_loop:
    moveq   #0,d0
    move.b  (a2)+,d0
    cmp.b   #$80,d0
    blo.s   .do_note

    cmp.b   #$80,d0                    ; VOL
    beq.w   .op_vol
    cmp.b   #$8c,d0                    ; DUR
    beq.w   .op_dur
    cmp.b   #$90,d0                    ; REST
    beq.w   .op_rest
    cmp.b   #$94,d0                    ; TEMPO
    beq.w   .op_tempo
    cmp.b   #$9c,d0                    ; PRESET (skip 1)
    beq.w   .op_skip1
    cmp.b   #$a8,d0                    ; ENV/STOP (skip 1)
    beq.w   .op_skip1
    cmp.b   #$b8,d0                    ; DETUNE_ADD
    beq.w   .op_det_add
    cmp.b   #$bc,d0                    ; DETUNE
    beq.w   .op_det
    cmp.b   #$c0,d0                    ; LOOP_START
    beq.w   .op_lstart
    cmp.b   #$c4,d0                    ; LOOP_END
    beq.w   .op_lend
    cmp.b   #$d0,d0                    ; SMP
    beq.w   .op_smp
    cmp.b   #$d4,d0                    ; JUMP
    beq.w   .op_jmp
    ; $88 / $ac / unknown -> stop channel
    clr.l   CH_SC_PTR(a4)
    clr.l   CH_SMP_BASE(a4)
    clr.b   CH_PRIO(a4)
    rts

.do_note:
    ; idx = note * 4 + ext.w(detune), clamped to [0..399]
    lsl.w   #2,d0
    move.b  CH_DETUNE(a4),d1
    ext.w   d1
    add.w   d1,d0
    bpl.s   .n_lo
    moveq   #0,d0
.n_lo:
    cmp.w   #399,d0
    bls.s   .n_hi
    move.w  #399,d0
.n_hi:
    moveq   #0,d1
    move.b  CH_TBL(a4),d1
    mulu.w  #800,d1
    add.w   d0,d0
    add.w   d0,d1
    movea.l step_tab_ptr,a1
    move.w  (a1,d1.w),d0               ; 8.8 phase step @ 12,517 Hz
    move.b  d0,CH_STEP_FRAC(a4)
    lsr.w   #8,d0
    move.b  d0,CH_STEP_INT(a4)
    clr.w   CH_POS_INT(a4)
    clr.b   CH_POS_FRAC(a4)
    ; Reload sample base from cur_smp
    bsr.w   load_cur_smp
    ; wait_vbls = max(1, note_dur * tick_scale)
    moveq   #0,d0
    move.b  CH_DUR(a4),d0
    moveq   #0,d1
    move.b  CH_TSCALE(a4),d1
    mulu.w  d1,d0
    bne.s   .w_ok
    moveq   #1,d0
.w_ok:
    move.w  d0,CH_WAIT(a4)
    move.l  a2,CH_SC_PTR(a4)
.done:
    rts

.op_vol:
    move.b  (a2)+,d0
    cmp.b   #63,d0
    bls.s   .v_ok
    moveq   #63,d0
.v_ok:
    move.b  d0,CH_VOL(a4)
    bra.w   .next_op
.op_dur:
    move.b  (a2)+,CH_DUR(a4)
    bra.w   .next_op
.op_rest:
    clr.l   CH_SMP_BASE(a4)
    moveq   #0,d0
    move.b  CH_DUR(a4),d0
    moveq   #0,d1
    move.b  CH_TSCALE(a4),d1
    mulu.w  d1,d0
    bne.s   .r_ok
    moveq   #1,d0
.r_ok:
    move.w  d0,CH_WAIT(a4)
    move.l  a2,CH_SC_PTR(a4)
    rts
.op_tempo:
    move.b  (a2)+,d0
    beq.s   .t_def
    move.l  #750,d1
    divu.w  d0,d1
    tst.w   d1
    bne.s   .t_ok
.t_def:
    moveq   #1,d1
.t_ok:
    move.b  d1,CH_TSCALE(a4)
    bra.s   .next_op
.op_skip1:
    addq.l  #1,a2
    bra.s   .next_op
.op_det_add:
    move.b  (a2)+,d0
    add.b   d0,CH_DETUNE(a4)
    bra.s   .next_op
.op_det:
    move.b  (a2)+,CH_DETUNE(a4)
    bra.s   .next_op
.op_lstart:
    move.b  (a2)+,CH_LOOP_CNT(a4)
    move.l  a2,CH_LOOP_PTR(a4)
    bra.s   .next_op
.op_lend:
    tst.b   CH_LOOP_CNT(a4)
    beq.s   .next_op
    subq.b  #1,CH_LOOP_CNT(a4)
    beq.s   .next_op
    movea.l CH_LOOP_PTR(a4),a2
    bra.s   .next_op
.op_smp:
    move.b  (a2)+,CH_SMP(a4)
    bsr.s   load_cur_smp
    bra.s   .next_op
.op_jmp:
    moveq   #0,d0
    move.b  (a2)+,d0
    movea.l sc_tab_ptr,a1
    lsl.w   #2,d0
    move.l  (a1,d0.w),d0
    add.l   amt_base_ptr,d0
    movea.l d0,a2
.next_op:
    dbra    d4,.op_loop
    move.l  a2,CH_SC_PTR(a4)
    rts

load_cur_smp:
    moveq   #0,d0
    move.b  CH_SMP(a4),d0
    cmp.w   #43,d0
    bhs.w   .bad
    mulu.w  #14,d0
    movea.l smp_tab_ptr,a1
    adda.w  d0,a1
    move.w  (a1),d0                    ; rep_off
    move.w  2(a1),d1                   ; rep_len_w
    add.w   d1,d1                      ; rep_len bytes
    move.w  4(a1),d2                   ; len_w
    add.w   d2,d2                      ; len bytes
    beq.w   .bad
    move.l  6(a1),d3                   ; offset in amt
    add.l   amt_base_ptr,d3
    cmp.b   #22,CH_SMP(a4)             ; smp 22 = swapped Amiga v1.00 file $1b ("Ice Cream!")
    bne.s   .not_ice_smp
    cmp.l   #ICE_MAGIC,ICE_BANK
    bne.s   .not_ice_smp
    move.l  #ICE_BANK+4,d3
.not_ice_smp:
    move.l  d3,CH_SMP_BASE(a4)
    move.w  d2,CH_SMP_LEN(a4)
    move.l  10(a1),d3                  ; flags (0..2 = period table)
    cmp.l   #2,d3
    bls.s   .tbl_ok
    moveq   #2,d3
.tbl_ok:
    move.b  d3,CH_TBL(a4)
    ; Loop handling matching Amiga sample header
    cmp.w   #$ffff,d0
    bne.s   .chk_part
    cmp.w   #64,d2
    bhi.s   .chk_part
    clr.w   CH_REP_START(a4)
    move.w  d2,CH_REP_LEN(a4)
    rts
.chk_part:
    cmp.w   #4,d1
    bls.s   .no_loop
    cmp.w   d1,d2
    bls.s   .no_loop
    sub.w   d1,d2
    move.w  d2,CH_REP_START(a4)
    move.w  d1,CH_REP_LEN(a4)
    rts
.no_loop:
    move.w  #$ffff,CH_REP_START(a4)
    clr.w   CH_REP_LEN(a4)
    rts
.bad:
    clr.l   CH_SMP_BASE(a4)
    rts

; =============================================================================
; hook_sfx_tick — Replaces $01349a (called from VBL $015b7c, 50 Hz)
; Steps all 4 Amiga bytecode channels and mixes active ones into MIX_RING.
; =============================================================================
hook_sfx_tick:
    addq.l  #1,cnt_tick
    movem.l d0-d7/a0-a4,-(sp)
    move.w  sr,-(sp)
    ori.w   #$0700,sr

    ; Match / menu crowd gating (ch3 = channel index 3)
    lea     ch_state+3*CH_SIZE,a4
    btst    #6,$4ae.w
    beq.s   .not_menu
    clr.w   crowd_hold
    clr.l   CH_SC_PTR(a4)
    clr.l   CH_SMP_BASE(a4)
    clr.b   CH_PRIO(a4)
    bra.s   .step_all
.not_menu:
    tst.w   crowd_hold
    beq.s   .step_all
    subq.w  #1,crowd_hold
    btst    #4,$4ae.w
    bne.s   .step_all
    ; In match! Auto-start ch3 on sc48 (0x30, quiet 6.0s murmur) if idle
    tst.l   CH_SC_PTR(a4)
    bne.s   .step_all
    movea.l sc_tab_ptr,a1
    move.l  48*4(a1),d0
    add.l   amt_base_ptr,d0
    move.l  d0,CH_SC_PTR(a4)
    clr.l   CH_SMP_BASE(a4)
    clr.w   CH_WAIT(a4)
    clr.b   CH_PRIO(a4)
    move.b  #63,CH_VOL(a4)
    move.b  #$ff,CH_LUT_VOL(a4)
    move.b  #4,CH_TSCALE(a4)
    move.b  #4,CH_DUR(a4)
    clr.b   CH_DETUNE(a4)

.step_all:
    lea     ch_state,a4
    moveq   #3,d6
.st_loop:
    tst.l   CH_SC_PTR(a4)
    beq.s   .st_next
    tst.w   CH_WAIT(a4)
    beq.s   .st_go
    subq.w  #1,CH_WAIT(a4)
    bne.s   .st_next
.st_go:
    bsr.w   step_channel
.st_next:
    adda.w  #CH_SIZE,a4
    dbra    d6,.st_loop

    ; Atomically read DMA playback cursor (MIX_RING is $1000-aligned)
.rd_cur:
    move.b  DMA_CUR_MID.w,d0
    move.b  DMA_CUR_LO.w,d1
    cmp.b   DMA_CUR_MID.w,d0
    bne.s   .rd_cur
    lsl.w   #8,d0
    move.b  d1,d0
    and.w   #$0ffe,d0                  ; d0 = hw_off

    move.w  d0,d1
    add.w   #MIX_LEAD,d1
    and.w   #$0ffe,d1
    move.w  mix_wr_off,d2
    sub.w   d2,d1
    and.w   #$0ffe,d1                  ; d1 = todo bytes (even)
    beq.w   .mix_done
    cmp.w   #$0800,d1
    blo.s   .chk_cap
    move.w  d0,d2
    move.w  #MIX_CAP,d1
    bra.s   .do_zero
.chk_cap:
    cmp.w   #MIX_CAP,d1
    bls.s   .do_zero
    move.w  #MIX_CAP,d1

.do_zero:
    ; Update mix_wr_off now (save d1 = todo, d2 = start_off)
    move.w  d2,d3
    add.w   d1,d3
    and.w   #$0ffe,d3
    move.w  d3,mix_wr_off

    ; Zero the todo bytes in MIX_RING
    lea     MIX_RING,a0
    adda.w  d2,a0
    move.w  d1,d3
    subq.w  #1,d3
.z_loop:
    cmpa.l  #MIX_RING+MIX_SIZE,a0
    blo.s   .z_ok
    lea     MIX_RING,a0
.z_ok:
    clr.b   (a0)+
    dbra    d3,.z_loop

    ; Mix each active channel directly into MIX_RING
    lea     ch_state,a4
    lea     VOL_LUTS,a2
    moveq   #3,d6
.mx_ch:
    move.l  CH_SMP_BASE(a4),d0
    beq.w   .mx_next
    moveq   #0,d3
    move.b  CH_VOL(a4),d3
    beq.w   .mx_next

    ; Rebuild this channel's 256-byte LUT only if volume changed
    cmp.b   CH_LUT_VOL(a4),d3
    beq.s   .lut_ok
    move.b  d3,CH_LUT_VOL(a4)
    movea.l a2,a3
    moveq   #0,d4
.lut_fill:
    move.b  d4,d5
    ext.w   d5
    muls.w  d3,d5                      ; exact Paula sv * vol / 64!
    asr.w   #6,d5
    cmp.w   #127,d5
    ble.s   .l_lo
    moveq   #127,d5
.l_lo:
    cmp.w   #-128,d5
    bge.s   .l_hi
    move.w  #-128,d5
.l_hi:
    move.b  d5,(a3)+
    addq.w  #1,d4
    cmp.w   #256,d4
    blo.s   .lut_fill
.lut_ok:

    movem.l d1-d2/d6,-(sp)
    movea.l CH_SMP_BASE(a4),a1
    lea     MIX_RING,a0
    adda.w  d2,a0                      ; ring write start
    move.w  CH_POS_INT(a4),d2
    move.b  CH_POS_FRAC(a4),d3
    moveq   #0,d4
    move.b  CH_STEP_INT(a4),d4
    move.b  CH_STEP_FRAC(a4),d5
    move.w  CH_SMP_LEN(a4),d6
    moveq   #0,d7
    subq.w  #1,d1                      ; dbra counter
.s_loop:
    cmp.w   d6,d2
    blo.s   .pos_ok
    cmp.w   #$ffff,CH_REP_START(a4)
    beq.s   .smp_end
    move.w  CH_REP_START(a4),d2
.pos_ok:
    cmpa.l  #MIX_RING+MIX_SIZE,a0
    blo.s   .r_ok
    lea     MIX_RING,a0
.r_ok:
    move.b  (a1,d2.w),d7
    move.b  (a2,d7.w),d0
    add.b   (a0),d0
    bvc.s   .sat_ok
    smi     d0
    eor.b   #$80,d0
.sat_ok:
    move.b  d0,(a0)+
    add.b   d5,d3
    addx.w  d4,d2
    dbra    d1,.s_loop
    move.w  d2,CH_POS_INT(a4)
    move.b  d3,CH_POS_FRAC(a4)
    bra.s   .ch_done
.smp_end:
    clr.l   CH_SMP_BASE(a4)
.ch_done:
    movem.l (sp)+,d1-d2/d6

.mx_next:
    adda.w  #CH_SIZE,a4
    adda.w  #256,a2
    dbra    d6,.mx_ch

.mix_done:
    move.w  (sp)+,sr
    movem.l (sp)+,d0-d7/a0-a4
    move.w  #$2700,sr
    movem.l d0-d7/a0-a6,-(sp)
    jmp     GAME_SFX_TICK+8

; =============================================================================
; hook_match_frame — Replaces $010354 (kickoff, live match, AND replay frames)
; =============================================================================
hook_match_frame:
    move.w  #200,crowd_hold
    move.w  $04cc.w,d6
    andi.w  #$fffe,d6
    jmp     GAME_MATCH_FRAME+8

; Injury/stretcher Ice Cream trigger ($00fa70 == AM $0111f4)
hook_ice_inj:
    movem.l d0-d3/a0-a1/a4,-(sp)
    bsr.w   next_rand
    btst    #5,d2
    beq.s   .no_ic
    moveq   #10,d0
    moveq   #1,d1
    bsr.w   play_amiga_sfx
    addq.w  #1,cnt_ice_cream
.no_ic:
    movem.l (sp)+,d0-d3/a0-a1/a4
    move.l  #$00005b76,$0c(a6)
    jmp     GAME_ICE_INJ+8

; =============================================================================
; STe Blitter hooks (arena copy, opaque sprites, masked 32px sprites)
; =============================================================================
hook_arena_copy:
    addq.l  #1,cnt_blt_arena
.wait_b:
    btst.b  #7,BLT_CTRL.w
    bne.s   .wait_b
    move.w  d6,d0
    addq.w  #1,d0
    move.w  #2,BLT_SRC_XINC.w
    move.w  a6,d1
    addq.w  #2,d1
    move.w  d1,BLT_SRC_YINC.w
    move.l  a5,BLT_SRC_ADDR.w
    move.w  #$ffff,BLT_ENDMASK1.w
    move.w  #$ffff,BLT_ENDMASK2.w
    move.w  #$ffff,BLT_ENDMASK3.w
    move.w  #2,BLT_DST_XINC.w
    move.w  d7,d2
    sub.w   #38,d2
    move.w  d2,BLT_DST_YINC.w
    move.l  a4,BLT_DST_ADDR.w
    move.w  #80,BLT_XCOUNT.w
    move.w  d0,BLT_YCOUNT.w
    move.b  #2,BLT_HOP.w
    move.b  #3,BLT_OP.w
    move.b  #$c0,BLT_CTRL.w
    clr.w   blt_cache_mode
    rts

hook_spr_opaque:
    addq.l  #1,cnt_blt_spr
    swap    d0
    tst.w   blt_cache_mode
    bne.s   .regs_ready
    move.w  #2,BLT_SRC_XINC.w
    move.w  #2,BLT_SRC_YINC.w
    move.l  #$ffffffff,BLT_ENDMASK1.w
    move.w  #$ffff,BLT_ENDMASK3.w
    move.w  #2,BLT_DST_XINC.w
    move.w  #154,BLT_DST_YINC.w
    move.w  #4,BLT_XCOUNT.w
    move.b  #2,BLT_HOP.w
    move.b  #3,BLT_OP.w
    move.w  #1,blt_cache_mode
.regs_ready:
    move.l  a1,BLT_SRC_ADDR.w
    move.l  a0,BLT_DST_ADDR.w
    addq.w  #1,d0
    move.w  d0,BLT_YCOUNT.w
    move.b  #$c0,BLT_CTRL.w
    rts

hook_spr_r32:
    addq.l  #1,cnt_blt_mspr
    movem.l d0-d7/a0-a6,-(sp)
    clr.w   d3
    move.b  d0,d3
    swap    d0
    addq.w  #1,d0
    bra.s   mspr_blit_common

hook_spr_l32:
    addq.l  #1,cnt_blt_mspr
    movem.l d0-d7/a0-a6,-(sp)
    moveq   #16,d3
    sub.b   d0,d3
    and.w   #$0f,d3
    swap    d0
    addq.w  #1,d0

mspr_blit_common:
    clr.w   blt_cache_mode
    tst.w   d0
    ble.w   .done
    cmp.w   #64,d0
    bgt.w   .done
    move.l  a1,d4
    move.l  d4,d5
    lsr.l   #5,d5
    eor.l   d4,d5
    and.w   #MSPR_TAB_MASK,d5
    lsl.w   #3,d5
    lea     MSPR_TAB,a2
    adda.w  d5,a2
    cmp.l   (a2),a1
    bne.s   .cache_miss
    cmp.w   4(a2),d0
    bne.s   .cache_miss
    move.l  4(a2),d5
    and.l   #$ffff,d5
    movea.l #MSPR_POOL,a3
    adda.l  d5,a3
    bra.w   .cache_hit

.cache_miss:
    addq.l  #1,cnt_mspr_miss
    move.w  d0,d6
    mulu.w  #30,d6
    move.l  mspr_pool_ptr,a3
    lea     (a3,d6.l),a4
    cmp.l   #MSPR_POOL_END,a4
    blo.s   .pool_ok
    lea     MSPR_TAB,a5
    move.w  #(128*8/4)-1,d7
.clr_pool_tab:
    clr.l   (a5)+
    dbra    d7,.clr_pool_tab
    lea     MSPR_POOL,a3
    lea     (a3,d6.l),a4
.pool_ok:
    move.l  a4,mspr_pool_ptr
    move.l  a1,(a2)
    move.w  d0,4(a2)
    move.l  a3,d5
    sub.l   #MSPR_POOL,d5
    move.w  d5,6(a2)
    move.w  d0,d6
    mulu.w  #6,d6
    lea     (a3,d6.w),a4
    movea.l a3,a5
    movea.l a1,a6
    move.w  d0,d2
    subq.w  #1,d2
.build_row:
    move.l  (a6)+,d5
    move.l  (a6)+,d6
    move.l  d5,d7
    and.l   d6,d7
    move.w  d7,d1
    swap    d7
    and.w   d1,d7
    eor.w   d7,d5
    move.l  d5,(a4)+
    move.l  d6,(a4)+
    move.l  d5,d7
    or.l    d6,d7
    move.w  d7,d1
    swap    d7
    or.w    d1,d7
    move.w  d7,(a5)+

    move.l  (a6)+,d5
    move.l  (a6)+,d6
    move.l  d5,d7
    and.l   d6,d7
    move.w  d7,d1
    swap    d7
    and.w   d1,d7
    eor.w   d7,d5
    move.l  d5,(a4)+
    move.l  d6,(a4)+
    move.l  d5,d7
    or.l    d6,d7
    move.w  d7,d1
    swap    d7
    or.w    d1,d7
    move.w  d7,(a5)+

    clr.w   (a5)+
    clr.l   (a4)+
    clr.l   (a4)+
    dbra    d2,.build_row

.cache_hit:
    move.w  d0,d6
    mulu.w  #6,d6
    lea     (a3,d6.w),a4
    move.l  #$ffffffff,BLT_ENDMASK1.w
    move.w  #$ffff,BLT_ENDMASK3.w
    move.w  #8,BLT_DST_XINC.w
    move.w  #144,BLT_DST_YINC.w
    move.b  #2,BLT_HOP.w
    move.b  d3,BLT_SKEW.w

    move.w  #2,BLT_SRC_XINC.w
    move.w  #2,BLT_SRC_YINC.w
    move.b  #4,BLT_OP.w
    movea.l a0,a5
    moveq   #3,d7
.mask_plane:
    move.l  a3,BLT_SRC_ADDR.w
    move.l  a5,BLT_DST_ADDR.w
    move.w  #3,BLT_XCOUNT.w
    move.w  d0,BLT_YCOUNT.w
    move.b  #$c0,BLT_CTRL.w
    addq.l  #2,a5
    dbra    d7,.mask_plane

    move.w  #8,BLT_SRC_XINC.w
    move.w  #8,BLT_SRC_YINC.w
    move.b  #7,BLT_OP.w
    movea.l a0,a5
    movea.l a4,a6
    moveq   #3,d7
.spr_plane:
    move.l  a6,BLT_SRC_ADDR.w
    move.l  a5,BLT_DST_ADDR.w
    move.w  #3,BLT_XCOUNT.w
    move.w  d0,BLT_YCOUNT.w
    move.b  #$c0,BLT_CTRL.w
    addq.l  #2,a5
    addq.l  #2,a6
    dbra    d7,.spr_plane

    clr.b   BLT_SKEW.w
.done:
    movem.l (sp)+,d0-d7/a0-a6
    rts

    end
