; ===========================================================================
; jerry_ym.s — Jerry DSP YM2149 PSG Synthesizer ($F1B000..$F1CFFF)
; Reads 16-byte YM shadow register block at DRAM $000380..$00038F:
;   $0380..$0385: Tone A/B/C 12-bit periods (lo, hi)
;   $0386:        Noise 5-bit period
;   $0387:        Mixer (bits 0..2 tone disable, bits 3..5 noise disable)
;   $0388..$038A: Channel A/B/C volume (bit 4 = env, bits 3..0 = level)
;   $038B..$038C: Envelope 16-bit period (lo, hi)
;   $038D:        Envelope shape (0..15)
;   $038E:        Envelope retrigger counter (incremented on reg 13 write)
; Outputs 16-bit stereo PCM to LTXD ($F1A148) / RTXD ($F1A14C) at ~20.77 kHz.
; ===========================================================================

    .include "jaguar.inc"

YM_SHADOW   .equ    $000380
DSP_STACK   .equ    $F1CFF0

    .dsp
    .org    $F1B000

; Vector 0 ($F1B000): Reset / Entry (10 bytes + 6 bytes nop = $10 bytes)
    movei   #dsp_init, r0
    jump    (r0)
    nop
    nop
    nop
    nop
; Vector 1 ($F1B010): I2S Interrupt
    movei   #i2s_isr, r29
    jump    (r29)
    nop

; ---------------------------------------------------------------------------
; Initialization (runs on Bank 0, then switches main loop to Bank 1)
; ---------------------------------------------------------------------------
dsp_init:
    movei   #DSP_STACK, r31
    moveta  r31, r31                ; Set stack in both banks

    ; Initialize YM state
    movei   #ym_state, r0
    moveq   #0, r1
    store   r1, (r0)                ; 0: tone_cnt A = 0
    addqt   #4, r0
    store   r1, (r0)                ; 1: tone_cnt B = 0
    addqt   #4, r0
    store   r1, (r0)                ; 2: tone_cnt C = 0
    addqt   #4, r0
    store   r1, (r0)                ; 3: tone_out = 0
    addqt   #4, r0
    store   r1, (r0)                ; 4: noise_cnt = 0
    addqt   #4, r0
    moveq   #1, r2
    store   r2, (r0)                ; 5: lfsr = 1 (must be non-zero)
    addqt   #4, r0
    store   r1, (r0)                ; 6: env_cnt = 0
    addqt   #4, r0
    store   r1, (r0)                ; 7: env_lvl = 0
    addqt   #4, r0
    store   r2, (r0)                ; 8: env_hold = 1
    addqt   #4, r0
    store   r1, (r0)                ; 9: env_dir = 0
    addqt   #4, r0
    store   r1, (r0)                ; 10: prev_trig = 0

    ; Enable I2S interrupt and switch to Register Bank 1 for idle loop
    movei   #D_FLAGS, r1
    load    (r1), r0
    bset    #14, r0                 ; REGPAGE = 1 (bank 1)
    bset    #5, r0                  ; D_I2SENA
    store   r0, (r1)
    nop
    nop

dsp_idle:
    nop
    jr      dsp_idle
    nop
    jr      dsp_idle
    nop

; ---------------------------------------------------------------------------
; I2S Interrupt Service Routine (runs on Register Bank 0)
; ---------------------------------------------------------------------------
i2s_isr:
    movei   #D_FLAGS, r30
    load    (r30), r12              ; Save D_FLAGS

    ; Constant masks
    moveq   #$0F, r25               ; $0F
    moveq   #$1F, r26               ; $1F
    movei   #$FF, r27               ; $FF

    ; Read 16-byte YM shadow block ($000380..$00038F)
    movei   #YM_SHADOW, r20
    load    (r20), r1               ; [r0, r1, r2, r3]
    addqt   #4, r20
    load    (r20), r2               ; [r4, r5, r6, r7]
    addqt   #4, r20
    load    (r20), r3               ; [r8, r9, r10, r11]
    addqt   #4, r20
    load    (r20), r4               ; [r12, r13, trig, pad]

    movei   #ym_state, r15          ; Indexable base for YM state (offsets in longs)

    ; --- Unpack & step Tone A, B, C ---
    load    (r15+3), r22            ; r22 = tone_out (bits 0..2)

    ; Tone A: period = ((r1>>24)&$FF) | (((r1>>16)&$F)<<8)
    move    r1, r5
    shrq    #24, r5                 ; r0 (lo)
    move    r1, r6
    shrq    #16, r6
    and     r25, r6
    shlq    #8, r6
    or      r6, r5
    cmpq    #1, r5
    jr      pl, .pa_ok
    nop
    moveq   #1, r5
.pa_ok:
    load    (r15), r7               ; tone_cnt A (offset 0)
    addqt   #12, r7
.pa_lp:
    cmp     r5, r7
    jr      mi, .pa_dn
    nop
    sub     r5, r7
    moveq   #1, r8
    xor     r8, r22
    jr      .pa_lp
    nop
.pa_dn:
    store   r7, (r15)

    ; Tone B: period = ((r1>>8)&$FF) | ((r1&$F)<<8)
    move    r1, r5
    shrq    #8, r5
    and     r27, r5                 ; r2 (lo)
    move    r1, r6
    and     r25, r6
    shlq    #8, r6
    or      r6, r5
    cmpq    #1, r5
    jr      pl, .pb_ok
    nop
    moveq   #1, r5
.pb_ok:
    load    (r15+1), r7             ; tone_cnt B
    addqt   #12, r7
.pb_lp:
    cmp     r5, r7
    jr      mi, .pb_dn
    nop
    sub     r5, r7
    moveq   #2, r8
    xor     r8, r22
    jr      .pb_lp
    nop
.pb_dn:
    store   r7, (r15+1)

    ; Tone C: period = ((r2>>24)&$FF) | (((r2>>16)&$F)<<8)
    move    r2, r5
    shrq    #24, r5                 ; r4 (lo)
    move    r2, r6
    shrq    #16, r6
    and     r25, r6
    shlq    #8, r6
    or      r6, r5
    cmpq    #1, r5
    jr      pl, .pc_ok
    nop
    moveq   #1, r5
.pc_ok:
    load    (r15+2), r7             ; tone_cnt C
    addqt   #12, r7
.pc_lp:
    cmp     r5, r7
    jr      mi, .pc_dn
    nop
    sub     r5, r7
    moveq   #4, r8
    xor     r8, r22
    jr      .pc_lp
    nop
.pc_dn:
    store   r7, (r15+2)
    store   r22, (r15+3)            ; save tone_out

    ; --- Step Noise (3 ticks/sample) ---
    move    r2, r5
    shrq    #8, r5
    and     r26, r5                 ; r6 & $1F
    cmpq    #1, r5
    jr      pl, .pn_ok
    nop
    moveq   #1, r5
.pn_ok:
    load    (r15+4), r7             ; noise_cnt
    load    (r15+5), r8             ; lfsr
    addqt   #6, r7
.pn_lp:
    cmp     r5, r7
    jr      mi, .pn_dn
    nop
    sub     r5, r7
    move    r8, r9
    shrq    #3, r9
    xor     r8, r9
    moveq   #1, r10
    and     r10, r9
    shlq    #16, r9
    shrq    #1, r8
    or      r9, r8
    jr      .pn_lp
    nop
.pn_dn:
    store   r7, (r15+4)
    store   r8, (r15+5)
    moveq   #1, r10
    and     r10, r8                 ; r8 = noise_out (0 or 1)

    ; --- Envelope Generator ---
    move    r4, r5
    shrq    #16, r5
    and     r27, r5                 ; r5 = shape (r13)
    move    r4, r6
    shrq    #8, r6
    and     r27, r6                 ; r6 = trig ($038E)

    load    (r15+6), r7             ; env_cnt
    load    (r15+7), r9             ; env_lvl (0..15)
    load    (r15+8), r10            ; env_hold (0/1)
    load    (r15+9), r11            ; env_dir (0=down, 1=up)
    load    (r15+10), r13           ; prev_trig

    cmp     r6, r13
    jr      eq, .env_no_trig
    nop
    store   r6, (r15+10)
    moveq   #0, r7                  ; env_cnt = 0
    moveq   #0, r10                 ; env_hold = 0
    btst    #2, r5                  ; attack bit (bit 2)?
    jr      z, .env_atk0
    nop
    moveq   #1, r11                 ; up
    moveq   #0, r9
    jr      .env_no_trig
    nop
.env_atk0:
    moveq   #0, r11                 ; down
    moveq   #15, r9
.env_no_trig:
    ; Envelope period = (r3 & $FF) | (((r4>>24)&$FF)<<8)
    move    r3, r14
    and     r27, r14                ; r11 (lo)
    move    r4, r16
    shrq    #24, r16                ; r12 (hi)
    shlq    #8, r16
    or      r16, r14
    cmpq    #1, r14
    jr      pl, .pe_ok
    nop
    moveq   #1, r14
.pe_ok:
    addqt   #6, r7
    movei   #.pe_lp, r29
    movei   #.pe_dn, r28
    moveq   #16, r20                ; constant 16 for env_lvl wrap check
.pe_lp:
    cmp     r14, r7
    jump    mi, (r28)
    nop
    sub     r14, r7
    cmpq    #0, r10                 ; env_hold?
    jump    nz, (r29)
    nop
    cmpq    #0, r11                 ; dir?
    jr      z, .pe_down
    nop
    addqt   #1, r9
    cmp     r20, r9
    jump    mi, (r29)
    nop
    jr      .pe_wrap
    nop
.pe_down:
    subq    #1, r9
    jump    pl, (r29)
    nop
.pe_wrap:
    btst    #3, r5                  ; continue bit?
    jr      nz, .pe_cont
    nop
    moveq   #0, r9
    moveq   #1, r10
    jump    (r29)
    nop
.pe_cont:
    btst    #0, r5                  ; hold bit?
    jr      z, .pe_nohold
    nop
    moveq   #1, r10
    move    r5, r16
    shrq    #1, r16
    xor     r5, r16
    btst    #2, r16                 ; (alt ^ atk)?
    jr      z, .pe_h0
    nop
    moveq   #15, r9
    jump    (r29)
    nop
.pe_h0:
    moveq   #0, r9
    jump    (r29)
    nop
.pe_nohold:
    btst    #1, r5                  ; alternate bit?
    jr      z, .pe_rep
    nop
    moveq   #1, r16
    xor     r16, r11
.pe_rep:
    cmpq    #0, r11
    jr      z, .pe_r15
    nop
    moveq   #0, r9
    jump    (r29)
    nop
.pe_r15:
    moveq   #15, r9
    jump    (r29)
    nop

.pe_dn:
    store   r7, (r15+6)
    store   r9, (r15+7)
    store   r10, (r15+8)
    store   r11, (r15+9)

    ; --- Mix 3 channels (bipolar: +/- ym_vol_lut[lvl] eliminates DC pop/click) ---
    movei   #ym_vol_lut, r23
    moveq   #0, r24                 ; PCM accumulator
    moveq   #1, r21                 ; bit 0 mask

    ; Channel A
    move    r3, r14
    shrq    #24, r14
    btst    #4, r14
    jr      z, .va_fix
    nop
    move    r9, r14
    jr      .va_lut
    nop
.va_fix:
    and     r25, r14
.va_lut:
    shlq    #2, r14
    add     r23, r14
    load    (r14), r17              ; r17 = vol A
    move    r22, r14
    and     r21, r14                ; tone A
    move    r2, r15
    and     r21, r15                ; mixer bit 0
    or      r15, r14
    move    r8, r15                 ; noise
    move    r2, r16
    shrq    #3, r16
    and     r21, r16                ; mixer bit 3
    or      r16, r15
    and     r15, r14
    jr      z, .ga_neg
    nop
    add     r17, r24
    jr      .ch_b
    nop
.ga_neg:
    sub     r17, r24

.ch_b:
    move    r3, r14
    shrq    #16, r14
    btst    #4, r14
    jr      z, .vb_fix
    nop
    move    r9, r14
    jr      .vb_lut
    nop
.vb_fix:
    and     r25, r14
.vb_lut:
    shlq    #2, r14
    add     r23, r14
    load    (r14), r17              ; r17 = vol B
    move    r22, r14
    shrq    #1, r14
    and     r21, r14                ; tone B
    move    r2, r15
    shrq    #1, r15
    and     r21, r15                ; mixer bit 1
    or      r15, r14
    move    r8, r15
    move    r2, r16
    shrq    #4, r16
    and     r21, r16                ; mixer bit 4
    or      r16, r15
    and     r15, r14
    jr      z, .gb_neg
    nop
    add     r17, r24
    jr      .ch_c
    nop
.gb_neg:
    sub     r17, r24

.ch_c:
    move    r3, r14
    shrq    #8, r14
    btst    #4, r14
    jr      z, .vc_fix
    nop
    move    r9, r14
    jr      .vc_lut
    nop
.vc_fix:
    and     r25, r14
.vc_lut:
    shlq    #2, r14
    add     r23, r14
    load    (r14), r17              ; r17 = vol C
    move    r22, r14
    shrq    #2, r14
    and     r21, r14                ; tone C
    move    r2, r15
    shrq    #2, r15
    and     r21, r15                ; mixer bit 2
    or      r15, r14
    move    r8, r15
    move    r2, r16
    shrq    #5, r16
    and     r21, r16                ; mixer bit 5
    or      r16, r15
    and     r15, r14
    jr      z, .gc_neg
    nop
    add     r17, r24
    jr      .mix_out
    nop
.gc_neg:
    sub     r17, r24

.mix_out:
    ; Write stereo 16-bit PCM sample to LTXD / RTXD
    movei   #LTXD, r14
    store   r24, (r14)
    movei   #RTXD, r14
    store   r24, (r14)

    ; Exit I2S interrupt cleanly
    bclr    #3, r12                 ; clear IMASK
    load    (r31), r28              ; pop return address
    bset    #10, r12                ; clear I2S interrupt (D_I2SCLR)
    addq    #2, r28                 ; advance PC
    addq    #4, r31                 ; pop stack
    jump    (r28)
    store   r12, (r30)              ; restore D_FLAGS in delay slot

    .long
ym_state:
    .ds.l   11                      ; 44 bytes of state

; 16-entry exponential YM2149 volume LUT (max 3 * $2600 = $7200 < $7FFF)
ym_vol_lut:
    dc.l    $0000, $0040, $0060, $0090
    dc.l    $00D8, $0140, $01E0, $02D0
    dc.l    $0430, $0640, $0960, $0E00
    dc.l    $1500, $1B00, $2100, $2600

    .68000
