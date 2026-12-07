; STE DMA In-Game SFX Driver for Gods (hooks YM2149 trigger at $02006c on STE)
; Supports both:
;   - 1 MB STE:  GODSSFXL.BIN loaded to $0a3400 (35 KB, 6258 Hz mono)
;   - 2 MB+ STE: GODSSFXH.BIN loaded to $100000 (~92 KB, 12517/6258 Hz mono)
; Plain ST skips this hook completely and uses original YM2149.
;
; Bank header format (loaded by START.TOS stub):
;   +$0000: 'GSFX' ($47534658)
;   +$0004: 55 * 8-byte entries (indexed by ST SFX ID 0..54):
;             +0.l: byte offset from bank base
;             +4.w: byte length (even)
;             +6.b: STE DMA mode ($80=6258Hz mono, $81=12517Hz mono)
;             +7.b: flags (0=DMA, 1=fallback to YM2149)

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

SFX_MAX_ID      equ     55

sfx_bank_ptr:   dc.l    0               ; set by stage2 init ($0a3400 or $100000)
sfx_cur_prio:   dc.w    0               ; priority of currently playing DMA SFX
sfx_play_cnt:   dc.l    0               ; diagnostic counter: total DMA SFX triggered
sfx_last_id:    dc.w    -1              ; diagnostic: last DMA SFX ID triggered
mus_playing:    dc.w    0               ; 1 while Nation 12 DMA title music is looping

; ---------------------------------------------------------------------------
; ste_mw_write: Send an 11-bit LMC1992 Microwire command in d0.w (STE/MegaSTE)
; Waits for any prior shift to finish, writes mask+data, then waits >=25 us
; so consecutive writes NEVER drop on 8 MHz STE or 16 MHz Mega STE.
; ---------------------------------------------------------------------------
ste_mw_write:
        movem.l d1/a0-a2,-(a7)
        movea.l $8.w,a1
        lea     .mw_berr(pc),a0
        move.l  a0,$8.w
        movea.l a7,a2
        move.w  #$07ff,MW_MASK.w
        move.w  d0,MW_DATA.w
        ; Fixed ~60 us delay (safe on both 8 MHz STE & 16 MHz Mega STE with cache!)
        move.w  #128,d1
.mw_dly:
        nop
        dbra    d1,.mw_dly
        ; Also verify shift register returned to idle ($07ff)
        move.w  #512,d1
.mw_wait:
        cmpi.w  #$07ff,MW_MASK.w
        beq.s   .mw_done
        dbra    d1,.mw_wait
.mw_berr:
        movea.l a2,a7
.mw_done:
        move.l  a1,$8.w
        movem.l (a7)+,d1/a0-a2
        rts

; ---------------------------------------------------------------------------
; ste_falcon_xbar: Bus-error-safe Falcon DMA sound crossbar init (TOS 4.0x)
; ---------------------------------------------------------------------------
ste_falcon_xbar:
        movem.l a0-a2,-(a7)
        movea.l $8.w,a1
        lea     .fx_berr(pc),a0
        move.l  a0,$8.w
        movea.l a7,a2
        tst.w   $ffff8930.w             ; probe Falcon crossbar
        move.w  #$0001,$ffff8930.w      ; DMAPLAY -> DAC, internal 25.175 MHz clock, no handshake
        clr.w   $ffff8932.w             ; disconnect other crossbar sources
        clr.w   $ffff8934.w             ; prescale = 0 (STE-compatible divider)
        clr.b   $ffff8936.w             ; 1 playback track
        move.b  #$03,$ffff8937.w        ; ADDERIN: DAC receives PSG + Matrix (DMA)
        clr.w   $ffff893a.w             ; attenuation = 0 dB
        clr.b   $ffff8920.w             ; play track 0
.fx_berr:
        movea.l a2,a7
        move.l  a1,$8.w
        movem.l (a7)+,a0-a2
        rts

; ---------------------------------------------------------------------------
; ste_music_start: Play Nation 12 "Into The Wonderful" DMA intro on 2 MB+ STE
;   - 2 MB+ STE/MegaSTE: GODSMUSH.BIN at $128000 (full 61.44s pos 0..15 @ 6258 Hz, mode $80)
;     Mutes YM2149 via LMC1992 ($0402) so ST chiptune does not clash with DMA music.
;   - 1 MB STE: returns without touching DMA/LMC1992 so the full-length original
;     ST intro music plays cleanly (locked at 50 Hz PAL), while in-game still gets
;     full STE Tier 2 + Amiga DMA SFX (GODSSFXL.BIN).
; ---------------------------------------------------------------------------
ste_music_start:
        tst.w   mus_playing             ; already playing? don't restart!
        bne.w   .mus_already
        movem.l d0-d3/a0,-(a7)
        ; Only play Amiga DMA intro music on 2 MB+ STE/MegaSTE where full 61.44s fits
        tst.w   has_2mb
        beq.s   .mus_ret
        cmpi.l  #$474d5553,$00128000.l  ; 'GMUS'
        bne.s   .mus_ret
        movea.l #$00128000,a0
        moveq   #$ffffff80,d1           ; 6258 Hz mono (full 61.44s pos 0..15 cycle!)
.mus_play:
        move.l  4(a0),d3                ; PCM byte length (even)
        beq.s   .mus_ret
        lea     8(a0),a0                ; PCM start addr
        move.l  a0,d2
        add.l   d2,d3                   ; PCM end addr

        move.w  sr,-(a7)
        ori.w   #$0700,sr

        clr.b   DMA_CTRL.w
        nop
        nop
        move.b  d2,DMA_START_LO.w
        lsr.l   #8,d2
        move.b  d2,DMA_START_MID.w
        lsr.l   #8,d2
        move.b  d2,DMA_START_HI.w

        move.b  d3,DMA_END_LO.w
        lsr.l   #8,d3
        move.b  d3,DMA_END_MID.w
        lsr.l   #8,d3
        move.b  d3,DMA_END_HI.w

        move.b  d1,DMA_MODE.w           ; $80 (6258 Hz) or $81 (12517 Hz) mono
        bsr.w   ste_falcon_xbar
        move.w  #$0402,d0               ; LMC1992 Mix = DMA ONLY (mute YM2149 chiptune!)
        bsr.w   ste_mw_write
        move.b  #3,DMA_CTRL.w           ; start hardware-looping DMA playback!
        move.w  #1,mus_playing

        move.w  (a7)+,sr
.mus_ret:
        movem.l (a7)+,d0-d3/a0
.mus_already:
        rts

; ---------------------------------------------------------------------------
; ste_music_stop: Stop title DMA music cleanly and restore DMA+YM2149 mix
; Called automatically on first gameplay tile draw (before BUF0 is touched!).
; ---------------------------------------------------------------------------
ste_music_stop:
        tst.w   mus_playing
        beq.s   .ms_ret
        clr.w   mus_playing
        move.w  d0,-(a7)
        clr.b   DMA_CTRL.w              ; stop looping DMA music
        move.w  #$0401,d0               ; LMC1992 Mix = DMA + YM2149
        bsr.w   ste_mw_write
        move.w  (a7)+,d0
.ms_ret:
        rts

; ---------------------------------------------------------------------------
; ste_audio_init: Detect SFX bank and start Nation 12 DMA title music
; Called once from stage2.s when ste_present != 0 (right before jmp $140.w).
; ---------------------------------------------------------------------------
ste_audio_init:
        clr.l   sfx_bank_ptr
        clr.w   sfx_cur_prio
        clr.l   sfx_play_cnt
        move.w  #-1,sfx_last_id

        ; Check 2 MB+ bank at $100000 first (only if START.TOS detected >= 2 MB RAM)
        tst.w   has_2mb
        beq.s   .chk_1mb
        cmpi.l  #$47534658,$00100000.l  ; 'GSFX'
        bne.s   .chk_1mb
        move.l  #$00100000,sfx_bank_ptr
        bra.s   .no_bank
.chk_1mb:
        cmpi.l  #$47534658,$000a2200.l  ; 'GSFX'
        bne.s   .no_bank
        move.l  #$000a2200,sfx_bank_ptr
.no_bank:
        ; Intro/title has ended; stop Nation 12 DMA music so ST 18 (level-start
        ; 4-voice trumpet fanfare) plays cleanly as soon as Level 1 opens!
        bsr.w   ste_falcon_xbar
        bsr.w   ste_music_stop
        rts

; ---------------------------------------------------------------------------
; ste_sfx_trigger: Hook at $02006c (replaces 8 bytes: movem.l + lea $1ff90(pc),a0)
; Inputs: d0.w = SFX ID (0..54), d1.w = priority (0 = highest/unconditional in Gods!)
; Preserves: all registers (same contract as $02006c)
; ---------------------------------------------------------------------------
ste_sfx_trigger:
        tst.w   mus_playing             ; don't let title menu ticks clobber title music
        beq.s   .sfx_go
        rts
.sfx_go:
        tst.l   sfx_bank_ptr
        beq.w   .ym_fallback
        cmpi.w  #SFX_MAX_ID,d0
        bhs.w   .ym_fallback

        movem.l d0-d3/a0,-(a7)
        ; ST 8 ($126ea, d1=2) is called ONLY from the ladder-climb routine ($126de)
        ; immediately before ST 51 (AM 53 = actual ladder rung step, smp 39 @ note $3d).
        ; Skip ST 8 (d1=2) so single-channel STE DMA plays ST 51 cleanly on every rung!
        ; ST 8 ($13764, d1=5) is score-tally tick -> redirect to ST 9 (AM 55).
        cmpi.w  #8,d0
        bne.s   .not_st8
        cmpi.w  #2,d1
        beq.w   .done                   ; let immediately-following ST 51 play!
        cmpi.w  #5,d1
        bne.s   .not_st8
        moveq   #9,d0                   ; redirect to unused slot ST 9 = AM 55!
.not_st8:
        movea.l sfx_bank_ptr(pc),a0
        move.w  d0,d2
        lsl.w   #3,d2                   ; d2 = id * 8
        lea     4(a0,d2.w),a0           ; a0 = &table[id]
        tst.b   7(a0)                   ; flags != 0 => YM2149 fallback
        bne.w   .pop_ym

        ; Priority + anti-stutter check if DMA is currently playing
        btst    #0,DMA_CTRL.w
        beq.s   .do_play                ; DMA idle -> play immediately!
        ; If DMA is busy: don't stutter-restart the exact same SFX ID!
        cmp.w   sfx_last_id(pc),d0
        beq.s   .done
        ; In Gods ($020090), d1 == 0 means unconditional/highest priority!
        tst.w   d1
        beq.s   .do_play
        ; Otherwise only interrupt if strictly higher priority than active sound
        cmp.w   sfx_cur_prio(pc),d1
        ble.s   .done

.do_play:
        move.l  0(a0),d2                ; sample byte offset
        add.l   sfx_bank_ptr(pc),d2     ; d2 = start addr (even)
        moveq   #0,d3
        move.w  4(a0),d3                ; length (even)
        beq.s   .done
        add.l   d2,d3                   ; d3 = end addr (even)

        move.w  sr,-(a7)
        ori.w   #$0700,sr               ; atomic DMA register programming

        clr.b   DMA_CTRL.w              ; stop current DMA
        nop
        nop
        nop
        nop
        move.b  d2,DMA_START_LO.w
        lsr.l   #8,d2
        move.b  d2,DMA_START_MID.w
        lsr.l   #8,d2
        move.b  d2,DMA_START_HI.w

        move.b  d3,DMA_END_LO.w
        lsr.l   #8,d3
        move.b  d3,DMA_END_MID.w
        lsr.l   #8,d3
        move.b  d3,DMA_END_HI.w

        move.b  6(a0),DMA_MODE.w        ; 6258 Hz ($80) or 12517 Hz ($81) mono
        move.b  #1,DMA_CTRL.w           ; start one-shot DMA playback

        move.w  (a7)+,sr

        move.w  d1,sfx_cur_prio
        move.w  d0,sfx_last_id
        addq.l  #1,sfx_play_cnt

.done:
        movem.l (a7)+,d0-d3/a0
        rts

.pop_ym:
        movem.l (a7)+,d0-d3/a0
.ym_fallback:
        ; Execute displaced 8 bytes from $02006c and resume at $020074
        movem.l d0-d7/a0-a2/a4,-(a7)
        lea     $0001ff90.l,a0
        jmp     $00020074.l
