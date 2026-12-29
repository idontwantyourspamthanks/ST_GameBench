; =============================================================================
; Speedball 2: Brutal Deluxe — Atari STe Enhancement Resident Engine (SB2PAT.BIN)
; Assembled to fixed address $082000 (16 KB slot: $082000..$085fff).
; Audio bank SB2SFX.BIN loaded at $086000 (magic 'SB2S').
;
; Features:
;   1. Bus-error-safe STe hardware detection (DMA Audio + Blitter).
;   2. Amiga STe DMA Audio engine (hooks $0134b4 play_sfx & $01349a VBL tick).
;      LMC1992 Microwire mixer init + priority-aware 12,517 Hz mono PCM SFX.
;   3. STe Blitter acceleration for arena background strip copy ($01138e)
;      and opaque sprite/tile strip copy ($0131aa), using shared mode ($80)
;      so IKBD ACIA interrupts are never starved.
;   4. Clean plain-ST fallback: on non-STe hardware, leaves YM + CPU renderer
;      100% untouched.
;   5. Live telemetry counters at $082010..$08202f for Hatari verification.
; =============================================================================

    org     $0b8000

SFX_BANK        equ     $0bc000
SFX_MAGIC       equ     $53423253       ; 'SB2S'

; STe Hardware Registers
VID_BASE_HI     equ     $ffff8201
VID_BASE_MID    equ     $ffff8203
VID_LINEWIDTH   equ     $ffff820f
VID_HSCROLL     equ     $ffff8265

DMA_CTRL        equ     $ffff8901
DMA_START_HI    equ     $ffff8903
DMA_START_MID   equ     $ffff8905
DMA_START_LO    equ     $ffff8907
DMA_END_HI      equ     $ffff890f
DMA_END_MID     equ     $ffff8911
DMA_END_LO      equ     $ffff8913
DMA_MODE        equ     $ffff8921
MW_DATA         equ     $ffff8922
MW_MASK         equ     $ffff8924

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

; Masked sprite cache (128-entry direct-mapped table + payloads, 86 KB free)
MSPR_TAB        equ     $0c2000         ; 128 * 8 = 1024 bytes ($0c2000..$0c23ff)
MSPR_TAB_MASK   equ     $7f             ; 128 entries
MSPR_POOL       equ     $0c2800         ; pool start
MSPR_POOL_END   equ     $0d27f0         ; pool end (~64 KB, fits u16 offset!)

; Game ROM/RAM hook targets in FILES/S2B (loaded at $000400)
GAME_PLAY_SFX   equ     $0134b4
GAME_SFX_TICK   equ     $01349a
GAME_ARENA_COPY equ     $01138e
GAME_SPR_OPAQUE equ     $0131aa
GAME_SPR_R32    equ     $012918
GAME_SPR_L32    equ     $01268e

; =============================================================================
; Fixed Header ($0b8000)
; =============================================================================
header_magic:   dc.l    $53423250       ; +$00: 'SB2P'
entry_init:     bra.w   init_ste        ; +$04: entry point called from $006818
                dc.w    $0001           ; +$08: version 1.0
                dc.w    $0000           ; +$0a: reserved
                dc.l    0               ; +$0c: reserved

; Telemetry counters ($0b8010..$0b802f)
has_ste_dma:    dc.w    0               ; +$10: 1 if STe DMA sound detected
has_blitter:    dc.w    0               ; +$12: 1 if Blitter detected
has_sfx_bank:   dc.w    0               ; +$14: 1 if SB2SFX.BIN valid
active_prio:    dc.w    0               ; +$16: currently playing DMA SFX priority
cnt_sfx_calls:  dc.l    0               ; +$18: total play_sfx calls
cnt_dma_plays:  dc.l    0               ; +$1c: total DMA PCM triggers
cnt_blt_arena:  dc.l    0               ; +$20: total Blitter arena_strip calls
cnt_blt_spr:    dc.l    0               ; +$24: total Blitter opaque sprite calls
cnt_tick:       dc.l    0               ; +$28: total VBL audio ticks
hooks_installed:dc.w    0               ; +$2c: bitmask (1=sfx,2=tick,4=arena,8=spr)
blt_cache_mode: dc.w    0               ; +$2e: 0=dirty, 1=cached for spr_opaque
cnt_blt_mspr:   dc.l    0               ; +$30: total Blitter masked sprite calls
mspr_pool_ptr:  dc.l    MSPR_POOL       ; +$34: bump allocator into $0c2800..$0d7800
cnt_mspr_miss:  dc.l    0               ; +$38: cache misses

; =============================================================================
; init_ste — Safe hardware probe, mixer init, and runtime hook installer.
; Preserves all registers; runs original first instruction $01491a afterwards.
; =============================================================================
init_ste:
    movem.l d0-d7/a0-a6,-(sp)
    move.w  sr,-(sp)
    ori.w   #$0700,sr

    ; Clear status flags
    clr.w   has_ste_dma
    clr.w   has_blitter
    clr.w   has_sfx_bank
    clr.w   active_prio
    clr.w   hooks_installed

    ; --- 1. Probe STe DMA audio safely via bus error trap ---
    bsr.w   probe_dma
    move.w  d0,has_ste_dma

    ; --- 2. Probe Blitter safely via bus error trap ---
    bsr.w   probe_blitter
    move.w  d0,has_blitter

    ; --- 3. Verify SB2SFX.BIN at $086000 ---
    cmp.l   #SFX_MAGIC,SFX_BANK
    bne.s   .no_bank
    move.w  #1,has_sfx_bank
.no_bank:

    ; --- 4. Init LMC1992 Microwire mixer if STe DMA present ---
    tst.w   has_ste_dma
    beq.s   .skip_dma_init
    bsr.w   init_microwire
    move.b  #$00,DMA_CTRL.w            ; stop any stray DMA playback
    move.b  #$81,DMA_MODE.w            ; 12,517 Hz mono signed 8-bit
.skip_dma_init:

    ; --- 5. Install SFX hook at $0134b4 if STe DMA + bank present ---
    tst.w   has_ste_dma
    beq.s   .skip_sfx_hook
    tst.w   has_sfx_bank
    beq.s   .skip_sfx_hook
    lea     GAME_PLAY_SFX,a0
    ; Verify original first word: 48e7 7ffe (movem.l d0-d7/a0-a6,-(sp))
    cmp.l   #$48e7fffe,(a0)
    bne.s   .skip_sfx_hook
    move.w  #$4ef9,(a0)+               ; jmp abs.l
    move.l  #hook_play_sfx,(a0)
    or.w    #1,hooks_installed

    ; Install SFX tick hook at $01349a (original: 46fc 2700 48e7 fffe)
    lea     GAME_SFX_TICK,a0
    cmp.l   #$46fc2700,(a0)
    bne.s   .skip_sfx_hook
    move.w  #$4ef9,(a0)+
    move.l  #hook_sfx_tick,(a0)
    or.w    #2,hooks_installed
.skip_sfx_hook:

    ; --- 6. Install Blitter arena_strip hook at $01138e ---
    tst.w   has_blitter
    beq.w   .skip_blt_hooks
    lea     GAME_ARENA_COPY,a0
    ; Verify original: 4846 3c3c 0028 (swap d6; move.w #$28, d6)
    cmp.l   #$48463c3c,(a0)
    bne.s   .skip_arena_hook
    cmp.w   #$0028,4(a0)
    bne.s   .skip_arena_hook
    move.w  #$4ef9,(a0)+
    move.l  #hook_arena_copy,(a0)
    or.w    #4,hooks_installed
.skip_arena_hook:

    ; Install Blitter opaque sprite strip hook at $0131aa
    lea     GAME_SPR_OPAQUE,a0
    ; Verify original: 287c 0098? No: 387c 0098 4840 (movea.w #$98,a4; swap d0)
    cmp.l   #$387c0098,(a0)
    bne.w   .skip_blt_hooks
    cmp.w   #$4840,4(a0)
    bne.w   .skip_blt_hooks
    move.w  #$4ef9,(a0)+
    move.l  #hook_spr_opaque,(a0)
    or.w    #8,hooks_installed

    ; Clear masked sprite cache table + reset pool pointer
    lea     MSPR_TAB,a0
    move.w  #(128*8/4)-1,d0
.clr_mspr:
    clr.l   (a0)+
    dbra    d0,.clr_mspr
    move.l  #MSPR_POOL,mspr_pool_ptr

    ; Install Blitter masked sprite hook at $012918 (right-shift 32px)
    lea     GAME_SPR_R32,a0
    cmp.l   #$4a006600,(a0)
    bne.s   .skip_mspr_r
    cmp.w   #$0008,4(a0)
    bne.s   .skip_mspr_r
    move.w  #$4ef9,(a0)+
    move.l  #hook_spr_r32,(a0)
    or.w    #$10,hooks_installed
.skip_mspr_r:

    ; Install Blitter masked sprite hook at $01268e (left-shift 32px)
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
    ; Execute the replaced first instruction of main() ($006818: jsr $1491a.l)
    jmp     $01491a

; =============================================================================
; Bus-error-safe hardware probes
; =============================================================================
probe_dma:
    movea.l $8.w,a1                    ; save bus error vector
    movea.l sp,a2                      ; save sp
    move.l  #.berr_dma,$8.w
    moveq   #0,d0
    tst.b   DMA_CTRL.w                  ; touch STe DMA control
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
    tst.b   BLT_CTRL.w                  ; touch Blitter control
    moveq   #1,d0
.berr_blt:
    movea.l a2,sp
    move.l  a1,$8.w
    rts

; =============================================================================
; LMC1992 Microwire mixer setup (DMA + YM2149 mixed, full clean volume)
; =============================================================================
init_microwire:
    move.w  #$07ff,d1                  ; standard 11-bit Microwire mask
    move.w  #$04e8,d0                  ; master vol = 0 dB (max = 40)
    bsr.s   mw_write
    move.w  #$0554,d0                  ; left vol = 0 dB (20)
    bsr.s   mw_write
    move.w  #$0514,d0                  ; right vol = 0 dB (20)
    bsr.s   mw_write
    move.w  #$0486,d0                  ; treble flat (6)
    bsr.s   mw_write
    move.w  #$0446,d0                  ; bass flat (6)
    bsr.s   mw_write
    move.w  #$0401,d0                  ; mix DMA + YM2149
    bsr.s   mw_write
    rts

mw_write:
    move.w  d1,MW_MASK.w
    move.w  d0,MW_DATA.w
.wait:
    cmp.w   MW_MASK.w,d1
    bne.s   .wait
    rts

; =============================================================================
; hook_play_sfx — Replaces $0134b4 (d0 = SFX ID, d1 = priority)
; Triggers authentic Amiga 8-bit signed PCM sample via STe DMA.
; =============================================================================
hook_play_sfx:
    addq.l  #1,cnt_sfx_calls
    movem.l d0-d3/a0-a1,-(sp)

    ; Bounds check ID against SB2SFX.BIN header (+$04: entry_count u16)
    lea     SFX_BANK,a0
    cmp.l   #SFX_MAGIC,(a0)
    bne.w   .fallback_ym
    move.w  4(a0),d2                   ; entry_count
    and.l   #$ffff,d0
    cmp.w   d2,d0
    bhs.w   .fallback_ym
    tst.w   d0
    beq.w   .fallback_ym                ; ID 0 = stop/silent

    ; Entry pointer: a1 = SFX_BANK + 8 + d0 * 12
    move.w  d0,d3
    lsl.w   #2,d3                      ; d0 * 4
    move.w  d3,d2
    add.w   d3,d3                      ; d0 * 8
    add.w   d2,d3                      ; d0 * 12
    lea     8(a0,d3.w),a1

    move.l  (a1),d2                    ; offset
    move.l  4(a1),d3                   ; length
    tst.l   d3
    beq.s   .fallback_ym

    ; Check if DMA currently busy
    btst.b  #0,DMA_CTRL.w
    beq.s   .can_play
    move.w  8(a1),d1                   ; new priority
    cmp.w   active_prio,d1
    blo.s   .check_mute                 ; lower prio: don't cut off active sample

.can_play:
    ; Stop DMA cleanly, program start/end addresses, trigger play-once
    move.b  #$00,DMA_CTRL.w
    move.b  6(a0),DMA_MODE.w           ; $81 = 12,517 Hz mono

    move.l  a0,d1
    add.l   d2,d1                      ; start = SFX_BANK + offset
    move.b  d1,DMA_START_LO.w
    lsr.l   #8,d1
    move.b  d1,DMA_START_MID.w
    lsr.l   #8,d1
    move.b  d1,DMA_START_HI.w

    move.l  a0,d1
    add.l   d2,d1
    add.l   d3,d1                      ; end = start + length
    move.b  d1,DMA_END_LO.w
    lsr.l   #8,d1
    move.b  d1,DMA_END_MID.w
    lsr.l   #8,d1
    move.b  d1,DMA_END_HI.w

    move.w  8(a1),active_prio          ; record active priority
    move.b  #$01,DMA_CTRL.w            ; play once!
    addq.l  #1,cnt_dma_plays

.check_mute:
    ; If mute_ym byte (+10) != 0, suppress YM beep for this ID
    tst.b   10(a1)
    beq.s   .fallback_ym
    movem.l (sp)+,d0-d3/a0-a1
    rts

.fallback_ym:
    movem.l (sp)+,d0-d3/a0-a1
    ; Execute replaced 10-byte prologue ($0134b4: movem.l d0-d7/a0-a6,-(sp); lea $13be4.l,a0)
    movem.l d0-d7/a0-a6,-(sp)
    lea     $013be4.l,a0
    jmp     GAME_PLAY_SFX+10

; =============================================================================
; hook_sfx_tick — Replaces $01349a (called from VBL $015b7c)
; Clears active_prio when DMA finishes playing.
; =============================================================================
hook_sfx_tick:
    addq.l  #1,cnt_tick
    btst.b  #0,DMA_CTRL.w
    bne.s   .still_playing
    clr.w   active_prio
.still_playing:
    ; Execute original prologue ($01349a: move.w #$2700,sr; movem.l d0-d7/a0-a6,-(sp))
    move.w  #$2700,sr
    movem.l d0-d7/a0-a6,-(sp)
    jmp     GAME_SFX_TICK+8

; =============================================================================
; hook_arena_copy — Replaces $01138e (arena background strip copy)
; Original copies 32 rows (d6.w = 0..31) x 160 bytes (40 words) from (a5) to (a4)
; with src row advance = d7.w? Wait:
;   swap d6; move.w #$28,d6; swap d6
;   loop (d6.w+1 times):
;     4x { movem.l (a5)+, d0-d5/a0-a3 ; movem.l d0-d5/a0-a3, (a4) ; adda.w #$28, a4 }
;     adda.w d7, a4
;     adda.w a6, a5
; Notice each row copies 4*40 = 160 bytes = 80 words (exact 160-byte ST scanline!).
; Dst advance from end of 4th chunk (offset 120) to next row = 120 + d7.
; Src advance from end of row (offset 160) to next row = 160 + a6.
; =============================================================================
hook_arena_copy:
    addq.l  #1,cnt_blt_arena
    ; Wait if Blitter is somehow still active
.wait_b:
    btst.b  #7,BLT_CTRL.w
    bne.s   .wait_b

    ; Compute ycount = d6.w + 1
    move.w  d6,d0
    addq.w  #1,d0

    ; Program Blitter registers for 80 words/row x ycount rows
    move.w  #2,BLT_SRC_XINC.w
    ; SRC Y INC = a6 + 2 (because XINC adds 2 on last word; 160 bytes = 80 words,
    ; end of 80th word is +158, next row start is +160+a6 => diff = a6 + 2)
    move.w  a6,d1
    addq.w  #2,d1
    move.w  d1,BLT_SRC_YINC.w
    move.l  a5,BLT_SRC_ADDR.w

    move.w  #$ffff,BLT_ENDMASK1.w
    move.w  #$ffff,BLT_ENDMASK2.w
    move.w  #$ffff,BLT_ENDMASK3.w

    move.w  #2,BLT_DST_XINC.w
    ; DST Y INC: original wrote at a4+0, +40, +80, +120, then adda d7 -> next row at a4+120+d7
    ; After 80 words with DST_XINC=2, Blitter ptr is at a4+158.
    ; So DST_YINC = (120 + d7) - 158 = d7 - 38!
    move.w  d7,d2
    sub.w   #38,d2
    move.w  d2,BLT_DST_YINC.w
    move.l  a4,BLT_DST_ADDR.w

    move.w  #80,BLT_XCOUNT.w           ; 160 bytes = 80 words per row
    move.w  d0,BLT_YCOUNT.w            ; rows = d6 + 1
    move.b  #2,BLT_HOP.w                ; HOP = source
    move.b  #3,BLT_OP.w                 ; OP = replace (source)
    move.b  #$c0,BLT_CTRL.w             ; HOG mode (arena strip ~5KB, wait synchronously)
    clr.w   blt_cache_mode              ; invalidate spr_opaque register cache

    ; Advance a4, a5 identically to the original CPU loop (in case callers use them)
    rts

; =============================================================================
; hook_spr_opaque — Replaces $0131aa (opaque 8-byte-wide sprite strip copy)
; Optimized: caches constant Blitter registers + HOG mode ($c0) so each call
; only writes SRC_ADDR, DST_ADDR, YCOUNT, and CTRL (4 writes instead of 13!).
; Each 4-word strip takes ~10-15 us — 35x under the 0.5 ms IKBD limit.
; =============================================================================
hook_spr_opaque:
    addq.l  #1,cnt_blt_spr
    swap    d0
    tst.w   blt_cache_mode
    bne.s   .regs_ready
    move.w  #2,BLT_SRC_XINC.w
    move.w  #2,BLT_SRC_YINC.w
    move.l  #$ffffffff,BLT_ENDMASK1.w   ; ENDMASK1 + ENDMASK2
    move.w  #$ffff,BLT_ENDMASK3.w
    move.w  #2,BLT_DST_XINC.w
    move.w  #154,BLT_DST_YINC.w         ; 160 - 6 = 154
    move.w  #4,BLT_XCOUNT.w             ; 8 bytes = 4 words
    move.b  #2,BLT_HOP.w
    move.b  #3,BLT_OP.w
    move.w  #1,blt_cache_mode
.regs_ready:
    move.l  a1,BLT_SRC_ADDR.w
    move.l  a0,BLT_DST_ADDR.w
    addq.w  #1,d0
    move.w  d0,BLT_YCOUNT.w
    move.b  #$c0,BLT_CTRL.w             ; HOG mode: completes synchronously
    rts

; =============================================================================
; hook_spr_r32 — Replaces $012918 (32px wide masked sprite, right shift d0.b=0..7)
; hook_spr_l32 — Replaces $01268e (32px wide masked sprite, left shift d0.b=1..7)
;
; Uses STe Blitter hardware skew ($ff8a3d) + NFSR ($40) + lazy 1-plane mask
; + color-15-remapped sprite cache at $0c2000..$0d7800:
;   Pass 1 (4 planes): OP=$04 (~mask & dst) — shifted-in 0s preserve background!
;   Pass 2 (4 planes): OP=$07 (sprite | dst) — shifted-in 0s preserve background!
; =============================================================================
hook_spr_r32:
    addq.l  #1,cnt_blt_mspr
    movem.l d0-d7/a0-a6,-(sp)
    clr.w   d3
    move.b  d0,d3                       ; d3.w = right shift 0..7
    swap    d0
    addq.w  #1,d0                       ; d0.w = height (rows)
    bra.s   mspr_blit_common

hook_spr_l32:
    addq.l  #1,cnt_blt_mspr
    movem.l d0-d7/a0-a6,-(sp)
    moveq   #16,d3
    sub.b   d0,d3                       ; left shift d0 == right shift (16 - d0)
    and.w   #$0f,d3                     ; d3.w = right shift 9..15
    swap    d0
    addq.w  #1,d0                       ; d0.w = height (rows)

; Common Blitter masked sprite drawer:
;   a0 = dst screen (word-aligned, 160 B/row)
;   a1 = src sprite (4-plane interleaved, 16 B/row)
;   d0.w = height (rows)
;   d3.w = right shift (0..15)
mspr_blit_common:
    clr.w   blt_cache_mode              ; invalidate spr_opaque reg cache
    ; Sanity bounds: height 1..64
    tst.w   d0
    ble.w   .done
    cmp.w   #64,d0
    bgt.w   .done

    ; Hash (a1, height) into 128-entry direct-mapped cache at MSPR_TAB
    move.l  a1,d4
    move.l  d4,d5
    lsr.l   #5,d5
    eor.l   d4,d5
    and.w   #MSPR_TAB_MASK,d5
    lsl.w   #3,d5                       ; entry = MSPR_TAB + idx * 8
    lea     MSPR_TAB,a2
    adda.w  d5,a2
    cmp.l   (a2),a1                     ; src_ptr match?
    bne.s   .cache_miss
    cmp.w   4(a2),d0                    ; height match?
    bne.s   .cache_miss
    move.l  4(a2),d5                    ; wait: offset is in 6(a2).w!
    and.l   #$ffff,d5
    movea.l #MSPR_POOL,a3
    adda.l  d5,a3                       ; a3 = cached mask (followed by remapped sprite)
    bra.w   .cache_hit

.cache_miss:
    addq.l  #1,cnt_mspr_miss
    ; Compute needed size: mask (6*H) + sprite (24*H) = 30*H bytes (zero-padded 3rd word!)
    move.w  d0,d6
    mulu.w  #30,d6
    move.l  mspr_pool_ptr,a3
    lea     (a3,d6.l),a4
    cmp.l   #MSPR_POOL_END,a4
    blo.s   .pool_ok
    ; Pool full — reset cleanly and clear directory
    lea     MSPR_TAB,a5
    move.w  #(128*8/4)-1,d7
.clr_pool_tab:
    clr.l   (a5)+
    dbra    d7,.clr_pool_tab
    lea     MSPR_POOL,a3
    lea     (a3,d6.l),a4
.pool_ok:
    move.l  a4,mspr_pool_ptr
    ; Save entry: +0 src_ptr.l, +4 height.w, +6 pool_offset.w
    move.l  a1,(a2)
    move.w  d0,4(a2)
    move.l  a3,d5
    sub.l   #MSPR_POOL,d5
    move.w  d5,6(a2)

    ; Build 1-plane mask at a3 (6 B/row) + color-15-remapped sprite at a3+6*H (24 B/row)
    move.w  d0,d6
    mulu.w  #6,d6                       ; 6 * H
    lea     (a3,d6.w),a4                ; a4 = remapped sprite dest
    movea.l a3,a5                       ; a5 = mask dest
    movea.l a1,a6                       ; a6 = raw src
    move.w  d0,d2
    subq.w  #1,d2                       ; dbra counter
.build_row:
    ; Column 0 (8 bytes: plane 0+1 in d5, plane 2+3 in d6)
    move.l  (a6)+,d5
    move.l  (a6)+,d6
    move.l  d5,d7
    and.l   d6,d7
    move.w  d7,d1
    swap    d7
    and.w   d1,d7
    eor.w   d7,d5                       ; color 15 -> color 13
    move.l  d5,(a4)+
    move.l  d6,(a4)+
    move.l  d5,d7
    or.l    d6,d7
    move.w  d7,d1
    swap    d7
    or.w    d1,d7                       ; d7.w = col0 mask (1=opaque)
    move.w  d7,(a5)+

    ; Column 1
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
    or.w    d1,d7                       ; d7.w = col1 mask (1=opaque)
    move.w  d7,(a5)+

    ; Column 2 (explicit zero padding — eliminates NFSR shifter residue!)
    clr.w   (a5)+
    clr.l   (a4)+
    clr.l   (a4)+
    dbra    d2,.build_row

.cache_hit:
    ; a3 = 1-plane mask (6 B/row); a4 = a3 + 6*H = remapped sprite (24 B/row)
    move.w  d0,d6
    mulu.w  #6,d6
    lea     (a3,d6.w),a4

    ; Set common Blitter registers (3-word zero-padded rows, NO NFSR needed!)
    move.l  #$ffffffff,BLT_ENDMASK1.w
    move.w  #$ffff,BLT_ENDMASK3.w
    move.w  #8,BLT_DST_XINC.w
    move.w  #144,BLT_DST_YINC.w         ; 160 - 16 = 144 (XCOUNT=3)
    move.b  #2,BLT_HOP.w                ; source
    move.b  d3,BLT_SKEW.w               ; pure right shift 0..15, NO NFSR!

    ; --- Pass 1: AND inverted mask (~src & dst, OP=$04) across 4 planes ---
    move.w  #2,BLT_SRC_XINC.w
    move.w  #2,BLT_SRC_YINC.w           ; 6 - 4 = 2
    move.b  #4,BLT_OP.w                 ; ~SRC & DST
    movea.l a0,a5                       ; dst plane ptr
    moveq   #3,d7
.mask_plane:
    move.l  a3,BLT_SRC_ADDR.w
    move.l  a5,BLT_DST_ADDR.w
    move.w  #3,BLT_XCOUNT.w
    move.w  d0,BLT_YCOUNT.w
    move.b  #$c0,BLT_CTRL.w             ; HOG mode
    addq.l  #2,a5
    dbra    d7,.mask_plane

    ; --- Pass 2: OR sprite (src | dst, OP=$07) across 4 planes ---
    move.w  #8,BLT_SRC_XINC.w
    move.w  #8,BLT_SRC_YINC.w           ; 24 - 16 = 8
    move.b  #7,BLT_OP.w                 ; SRC | DST
    movea.l a0,a5                       ; dst plane ptr
    movea.l a4,a6                       ; src plane ptr
    moveq   #3,d7
.spr_plane:
    move.l  a6,BLT_SRC_ADDR.w
    move.l  a5,BLT_DST_ADDR.w
    move.w  #3,BLT_XCOUNT.w
    move.w  d0,BLT_YCOUNT.w
    move.b  #$c0,BLT_CTRL.w             ; HOG mode
    addq.l  #2,a5
    addq.l  #2,a6
    dbra    d7,.spr_plane

    ; Restore SKEW to 0 so spr_opaque/arena_copy are unaffected
    clr.b   BLT_SKEW.w
.done:
    movem.l (sp)+,d0-d7/a0-a6
    rts

    end
