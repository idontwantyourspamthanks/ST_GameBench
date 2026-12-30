; mlm_ext.s - v1.1 Resident Expansion Bank ($0a2000..$0a4dff, max 11776 B)
; Assembled with: vasmm68k_mot -Fbin -m68000 -o build/ext_v11.bin src/mlm_ext.s
;
; Contents:
;   $0a2000: ext_blit_4e6a    - STE Blitter >16 px masked 4-plane sprite (shared-bus)
;   $0a2004: ext_shift_men    - Shift+Click +-10 men delta ($016bea hook)
;   $0a2008: ext_rts_keys     - RTS panel hotkeys + Tab sector cycling + Q/Esc back
;   $0a200c: ext_intro_load   - Load DATA\WARINTRO.MOD -> $33320 & start stereo DMA
;   $0a2010: ext_intro_wait   - Wait click/key with DMA playing, switch to MODMUSIC.BIN
;   $0a2014: ext_adp_init     - Init 1 MB 4-bit IMA-ADPCM speech LRU cache ($090000)
;   $0a2018: ext_adp_read     - Lookup & decode .SPL from ADPCM LRU cache
;   $0a201c: ext_adp_store    - Encode & insert .SPL into ADPCM LRU cache (compacting LRU)
;   $0a2020: ext_rs232_init   - Bare-metal MFP USART 19200 8N1 + $12c/$130 ISRs + DTR/RTS
;   $0a2024: ext_rs232_tx     - Send byte d0.b over MFP USART ($fffffa2d/$fffffa2f)
;   $0a2028: ext_rs232_suspend- Mask MFP USART IRQs & restore TOS vectors for tos_in
;   $0a202c: ext_rs232_resume - Restore MFP USART ISRs & drain for tos_out
;   $0a2030: ext_modem_ui     - WiFi232 / Zimodem AT command terminal modal
;   $0a2034: ext_shift_men_p7 - Shift+Click +-10 men delta for Panel 7 ($016b64 hook)
;   $0a2038: ext_patch_shift  - Install both Shift+Click hooks ($016bea & $016b64)

V              equ $0d5000
SPL_BASE       equ V+40
NET_ACTIVE     equ V+$120
NET_UART_W     equ V+$204
NET_UART_R     equ V+$205
NET_UART_BUF   equ V+$210
NET_RX_ST      equ V+$123
NET_RX_CNT     equ V+$128
NET_TX_DIV     equ V+$12a
NET_MIDI_ON    equ V+$318
NET_XPORT      equ V+$3d0
NET_RS_ON      equ V+$3d2
NO_DISK_SPL    equ V+$3d3
NET_OLD_V12C   equ V+$3f0
NET_OLD_V130   equ V+$3f4
ADP_USED       equ V+$3f8
ADP_CLOCK      equ V+$3fc

ADP_DIR        equ $090000      ; 16 entries * 24 B = 384 B ($090000..$09017f)
ADP_DATA       equ $090180      ; 73,344 B arena ($090180..$0a1fff)
ADP_ARENA_SZ   equ 73344
ADP_SLOTS      equ 16

EXT_ADDR       equ $0a2000
HD_DISP        equ $0d0008
DRAW_STR_C     equ $0d00f8
SND_START_INT  equ $0ce810
SND_STOP_INT   equ $0ce814
SND_SFX        equ $0ce808

WARINTRO_BUF   equ $033320

        org     $0a2000

        ; Jump table ($0a2000..$0a2033)
        bra.w   ext_blit_4e6a       ; $0a2000
        bra.w   ext_shift_men       ; $0a2004
        bra.w   ext_rts_keys        ; $0a2008
        bra.w   ext_intro_load      ; $0a200c
        bra.w   ext_intro_wait      ; $0a2010
        bra.w   ext_adp_init        ; $0a2014
        bra.w   ext_adp_read        ; $0a2018
        bra.w   ext_adp_store       ; $0a201c
        bra.w   ext_rs232_init      ; $0a2020
        bra.w   ext_rs232_tx        ; $0a2024
        bra.w   ext_rs232_suspend   ; $0a2028
        bra.w   ext_rs232_resume    ; $0a202c
        bra.w   ext_modem_ui        ; $0a2030
        bra.w   ext_shift_men_p7    ; $0a2034
        bra.w   ext_patch_shift     ; $0a2038

; ============================================================================
; 1. STE Blitter >16 px masked 4-plane sprite ($004e6a replacement)
;    Inputs: a0=pixels, a1=inv_mask, a2=dst, d1.w=dstX, d2.w=dstY,
;            d3.w=src_stride, d4.w=width(>16), d5.w=height, d6.w=mask_stride, d7.w=dst_stride
;    Shared-bus ($80) mode keeps IKBD/MIDI/RS-232 IRQs responsive on large sprites.
; ============================================================================
ext_blit_4e6a:
        movem.l d0-d7/a0-a6,-(a7)
        tst.w   d5
        beq.w   .b_done
        tst.w   d4
        beq.w   .b_done

        ; dst += ((dstX >> 4) * 8) + dstY * dst_stride
        move.w  d1,d0
        lsr.w   #3,d0
        andi.l  #$fffe,d0
        lsl.l   #2,d0
        adda.l  d0,a2
        mulu.w  d7,d2
        adda.l  d2,a2

        andi.w  #$000f,d1               ; skew (0..15)
        move.w  d4,d0
        addi.w  #15,d0
        lsr.w   #4,d0                   ; src_words (>= 1)
        move.w  d4,d2
        addi.w  #15,d2
        add.w   d1,d2
        lsr.w   #4,d2                   ; dst_words (>= src_words)

        lea     $ffff8a20.w,a4
        moveq   #-1,d4
        move.w  d4,10(a4)               ; ENDMASK2 = $ffff
        lsr.w   d1,d4                   ; mask_left = $ffff >> skew
        move.w  d4,8(a4)                ; ENDMASK1 = mask_left

        cmp.w   d0,d2
        bne.s   .b_extra
        ; dst_words == src_words -> NFSR = 0
        move.w  #-1,12(a4)              ; ENDMASK3 = $ffff
        move.b  d1,29(a4)               ; SKEW = skew
        bra.s   .b_incs
.b_extra:
        ; dst_words == src_words + 1 -> NFSR = 1
        not.w   d4
        move.w  d4,12(a4)               ; ENDMASK3 = ~mask_left
        ori.b   #$40,d1
        move.b  d1,29(a4)               ; SKEW = $40 | skew (NFSR)
.b_incs:
        ; Compute Y increments
        move.w  d0,d4
        subq.w  #1,d4                   ; src_words - 1
        move.w  d4,d1
        add.w   d1,d1                   ; (src_words - 1) * 2
        sub.w   d1,d6                   ; mask_y_inc
        lsl.w   #3,d4                   ; (src_words - 1) * 8
        sub.w   d4,d3                   ; pix_y_inc

        move.w  d2,d4
        subq.w  #1,d4
        lsl.w   #3,d4                   ; (dst_words - 1) * 8
        sub.w   d4,d7                   ; dst_y_inc

        move.w  #8,14(a4)               ; DST_X_INC = 8
        move.w  d7,16(a4)               ; DST_Y_INC = dst_y_inc
        move.w  d2,22(a4)               ; X_COUNT = dst_words
        move.b  #2,26(a4)               ; HOP = 2 (source)

        moveq   #3,d2                   ; 4 bitplanes
.b_pl:
        ; Pass 1: Mask (OP = 1: S AND D)
        move.w  #2,(a4)                 ; SRC_X_INC = 2
        move.w  d6,2(a4)                ; SRC_Y_INC = mask_y_inc
        move.l  a1,4(a4)                ; SRC_ADDR = inv_mask
        move.l  a2,18(a4)               ; DST_ADDR = dst
        move.w  d5,24(a4)               ; Y_COUNT = height
        move.b  #1,27(a4)               ; OP = 1
        move.b  #$80,28(a4)             ; start shared-bus
.bw1:   bset    #7,28(a4)
        nop
        bne.s   .bw1

        ; Pass 2: Pixels (OP = 7: S OR D)
        move.w  #8,(a4)                 ; SRC_X_INC = 8
        move.w  d3,2(a4)                ; SRC_Y_INC = pix_y_inc
        move.l  a0,4(a4)                ; SRC_ADDR = pixels
        move.l  a2,18(a4)               ; DST_ADDR = dst
        move.w  d5,24(a4)               ; Y_COUNT = height
        move.b  #7,27(a4)               ; OP = 7
        move.b  #$80,28(a4)             ; start shared-bus
.bw2:   bset    #7,28(a4)
        nop
        bne.s   .bw2

        addq.l  #2,a0
        addq.l  #2,a2
        dbra    d2,.b_pl

.b_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ============================================================================
; 2. Shift+Click +-10 men allocation ($016bea hook)
; ============================================================================
ext_shift_men:
        tst.b   $40dc.w                 ; live Left/Right Shift flag from IKBD
        beq.s   .sm_norm
        moveq   #10,d0
        rts
.sm_norm:
        moveq   #1,d0
        tst.b   $4095.w
        beq.s   .sm_r
        moveq   #6,d0
.sm_r:  rts

; Panel 7 Army Deploy ($016b64 inside $016b32)
ext_shift_men_p7:
        tst.b   $40a6.w                 ; fresh click?
        bne.s   .p7_act
        tst.b   $4095.w                 ; held > 72 VBLs?
        bne.s   .p7_act
        tst.b   $4094.w                 ; held > 16 VBLs?
        bne.s   .p7_act
        moveq   #0,d0                   ; initial hold pause -> return 0
        rts
.p7_act:
        tst.b   $40dc.w                 ; live Left/Right Shift flag from IKBD
        beq.s   .p7_norm
        moveq   #10,d0
        rts
.p7_norm:
        tst.b   $40a6.w
        bne.s   .p7_one
        tst.b   $4095.w
        beq.s   .p7_one
        moveq   #6,d0
        rts
.p7_one:
        moveq   #1,d0
        rts

; Install both Shift+Click hooks into d1_MLM
ext_patch_shift:
        ; $016bea inside $016bb8 (State 2 + Panels 1..5 via $016c2c)
        move.w  #$4eb9,$016bea.l
        move.l  #EXT_ADDR+$04,$016bec.l
        move.l  #$60084e71,$016bf0.l    ; bra.s $016bfa; nop
        move.l  #$4e714e71,$016bf4.l
        move.w  #$4e71,$016bf8.l
        ; $016b64 inside $016b32 (Panel 7 Army Deploy via $0154da)
        move.w  #$4eb9,$016b64.l
        move.l  #EXT_ADDR+$34,$016b66.l
        move.l  #$4a406744,$016b6a.l    ; tst.w d0; beq.s $016bb2
        move.w  #$6018,$016b6e.l        ; bra.s $016b88
        rts

; ============================================================================
; 3. RTS Hotkeys ($0a2008): d0.w = decoded key -> Z=1 handled, Z=0 pass through
; ============================================================================
ext_rts_keys:
        movem.l d1-d4/a0-a4,-(a7)
        ; Normalize a..z -> A..Z
        cmpi.w  #'a',d0
        blo.s   .rk_up
        cmpi.w  #'z',d0
        bhi.s   .rk_up
        subi.w  #$20,d0
.rk_up:
        ; Tab ($8f from scancode $0f) -> cycle owned sectors
        cmpi.w  #$8f,d0
        beq.w   .rk_tab

        ; Q or Esc ($81 from scancode $01) -> return to Sector Overview (panel 0)
        cmpi.w  #$81,d0
        beq.s   .rk_back
        cmpi.w  #'Q',d0
        bne.s   .rk_panels
.rk_back:
        move.w  $012744.l,d1
        beq.w   .rk_miss
        cmpi.w  #9,d1
        bhi.w   .rk_miss
        clr.w   $012746.l
        bra.w   .rk_hit_sfx

.rk_tab:
        movea.l $017a7c.l,a0
        cmpa.w  #0,a0
        beq.w   .rk_miss
        move.w  $402(a0),d1             ; current sector index (0..15)
        move.w  d1,d3
        move.w  $6386.w,d2              ; local god ID
        lea     $022f8e.l,a1
        moveq   #15,d4
.tab_lp:
        addq.w  #1,d1
        andi.w  #15,d1
        cmp.w   d3,d1
        beq.w   .rk_miss                ; only 1 owned sector
        move.w  d1,d0
        lsl.w   #2,d0
        movea.l 0(a1,d0.w),a0
        cmp.w   $3fe(a0),d2
        bne.s   .tab_lp
        jsr     $00ddf4.l               ; switch active sector to a0
        tst.w   $012744.l
        beq.s   .tab_ok
        clr.w   $012746.l
.tab_ok:
        bra.w   .rk_hit_sfx

.rk_panels:
        ; Only switch panels when inside normal sector views (0..9)
        cmpi.w  #9,$012744.l
        bhi.w   .rk_miss
        movea.l $017a7c.l,a4
        cmpa.w  #0,a4
        beq.w   .rk_miss
        move.w  $3fe(a4),d1
        cmp.w   $6386.w,d1
        bne.w   .rk_miss
        btst    #6,$448(a4)             ; nuked/destroyed?
        bne.w   .rk_miss
        btst    #5,$448(a4)             ; building tower?
        bne.w   .rk_miss

        cmpi.w  #'B',d0                 ; Build (panel 1)
        bne.s   .p_m
        cmpi.w  #1,$418(a4)
        blo.w   .rk_miss
        btst    #1,$433(a4)
        bne.s   .sw1
        btst    #1,$434(a4)
        beq.w   .rk_miss
.sw1:   moveq   #1,d1
        bra.w   .rk_sw

.p_m:   cmpi.w  #'M',d0                 ; Mine (panel 2)
        bne.s   .p_r
        btst    #1,$446(a4)
        beq.w   .rk_miss
        moveq   #2,d1
        bra.w   .rk_sw

.p_r:   cmpi.w  #'R',d0                 ; Research Lab (panel 3)
        beq.s   .chk_lab
        cmpi.w  #'L',d0
        bne.s   .p_f
.chk_lab:
        btst    #2,$446(a4)
        beq.w   .rk_miss
        moveq   #3,d1
        bra.s   .rk_sw

.p_f:   cmpi.w  #'F',d0                 ; Factory (panel 4)
        bne.s   .p_h
        btst    #3,$446(a4)
        beq.w   .rk_miss
        moveq   #4,d1
        bra.s   .rk_sw

.p_h:   cmpi.w  #'H',d0                 ; Tower/Home (panel 5)
        beq.s   .sw5
        cmpi.w  #'W',d0
        beq.s   .sw5
        cmpi.w  #'T',d0
        bne.s   .p_d
        tst.b   NET_ACTIVE.l
        bne.w   .rk_miss                ; reserve T for chat in MP
.sw5:   moveq   #5,d1
        bra.s   .rk_sw

.p_d:   cmpi.w  #'D',d0                 ; Defenses (panel 6)
        bne.s   .p_e
        movea.l a4,a0
        jsr     $00910a.l
        tst.l   d0
        bne.s   .sw6
        movea.l a4,a0
        jsr     $0091d2.l
        tst.l   d0
        beq.w   .rk_miss
.sw6:   moveq   #6,d1
        bra.s   .rk_sw

.p_e:   cmpi.w  #'E',d0                 ; Army/Deploy (panel 7)
        beq.s   .sw7
        cmpi.w  #'G',d0
        bne.s   .rk_miss
.sw7:   moveq   #7,d1

.rk_sw: move.w  d1,$012746.l
.rk_hit_sfx:
        moveq   #0,d0
        jsr     SND_SFX.l
        movem.l (a7)+,d1-d4/a0-a4
        ori.b   #$04,ccr                ; Z=1 handled
        rts
.rk_miss:
        movem.l (a7)+,d1-d4/a0-a4
        andi.b  #$fb,ccr                ; Z=0 not handled
        rts

; ============================================================================
; 4. Amiga WARINTRO.MOD Intro Hooks ($01a5e0 / $01a6fa replacements)
; ============================================================================
ext_intro_load:
        movem.l d0-d7/a0-a6,-(a7)
.il_rd: lea     str_warintro(pc),a0
        lea     WARINTRO_BUF.l,a1
        moveq   #-1,d1
        moveq   #8,d0
        jsr     HD_DISP.l
        bne.s   .il_rd
        lea     WARINTRO_BUF.l,a0
        jsr     SND_START_INT.l
        movem.l (a7)+,d0-d7/a0-a6
        rts

ext_intro_wait:
        movem.l d0-d7/a0-a6,-(a7)
        tst.w   $01a5c8.l
        beq.s   .iw_lp
        jsr     $01aa32.l               ; logo fade-in
.iw_lp: move.w  $40c2.w,d0
.iw_v:  cmp.w   $40c2.w,d0
        beq.s   .iw_v
        jsr     $006070.w               ; latch mouse
        tst.b   $40a3.w
        bne.s   .iw_end
        tst.b   $40a6.w
        bne.s   .iw_end
        tst.w   $40d6.w
        beq.s   .iw_lp
.iw_end:
        jsr     SND_STOP_INT.l
        clr.b   $40a3.w
        clr.b   $40a6.w
        clr.w   $40d6.w
        movem.l (a7)+,d0-d7/a0-a6
        rts

str_warintro:
        dc.b    "WARINTRO.MOD",0
        even

; ============================================================================
; 5. 1 MB STE Speech 4-bit IMA-ADPCM LRU Cache ($090000..$0a1fff)
;    Directory: 16 entries * 24 B:
;      +0: name[12], +12: offset.l, +16: adp_len.l, +20: pcm_len.w, +22: lru_tick.w
; ============================================================================
ext_adp_init:
        movem.l d0/a0,-(a7)
        lea     ADP_DIR.l,a0
        move.w  #(ADP_SLOTS*24/4)-1,d0
.ai_l:  clr.l   (a0)+
        dbra    d0,.ai_l
        clr.l   ADP_USED.l
        move.w  #1,ADP_CLOCK.l
        movem.l (a7)+,d0/a0
        rts

; Helper: check if filename (a0) ends with .SPL (case-insensitive) -> Z=1 if yes
is_spl_name:
        movem.l d0/a0-a1,-(a7)
        movea.l a0,a1
.is_e:  tst.b   (a1)+
        bne.s   .is_e
        subq.l  #1,a1
        move.l  a1,d0
        sub.l   a0,d0
        cmpi.l  #4,d0
        blo.s   .is_no
        cmpi.b  #'.',-4(a1)
        bne.s   .is_no
        move.b  -3(a1),d0
        andi.b  #$df,d0
        cmpi.b  #'S',d0
        bne.s   .is_no
        move.b  -2(a1),d0
        andi.b  #$df,d0
        cmpi.b  #'P',d0
        bne.s   .is_no
        move.b  -1(a1),d0
        andi.b  #$df,d0
        cmpi.b  #'L',d0
        bne.s   .is_no
        movem.l (a7)+,d0/a0-a1
        ori.b   #$04,ccr
        rts
.is_no: movem.l (a7)+,d0/a0-a1
        andi.b  #$fb,ccr
        rts

; Helper: find name (a0) in ADP_DIR -> Z=1, a3=entry ptr; Z=0 miss (preserves a0,a1,d1)
adp_find:
        movem.l d0/d2/d7/a2/a4-a5,-(a7)
        lea     ADP_DIR.l,a3
        moveq   #ADP_SLOTS-1,d7
.af_lp: tst.b   (a3)
        beq.s   .af_nx
        movea.l a0,a4
        movea.l a3,a5
        moveq   #11,d2
.af_c:  move.b  (a4)+,d0
        cmpi.b  #'a',d0
        blo.s   .af_u
        cmpi.b  #'z',d0
        bhi.s   .af_u
        subi.b  #$20,d0
.af_u:  cmp.b   (a5)+,d0
        bne.s   .af_nx
        tst.b   d0
        beq.s   .af_hit
        dbra    d2,.af_c
        tst.b   (a4)
        beq.s   .af_hit
.af_nx: lea     24(a3),a3
        dbra    d7,.af_lp
        movem.l (a7)+,d0/d2/d7/a2/a4-a5
        andi.b  #$fb,ccr
        rts
.af_hit:
        movem.l (a7)+,d0/d2/d7/a2/a4-a5
        ori.b   #$04,ccr
        rts

; ---- $0a2018: ext_adp_read (a0=name, a1=dest or NULL for size query, d1=max_bytes)
; Returns d0=0 (Z=1), d1=pcm_len on hit; d0=-1 (N=1, Z=0) on floppy missing .SPL;
; d0=1 (N=0, Z=0) on miss (fall through to GEMDOS).
ext_adp_read:
        bsr.w   is_spl_name
        bne.s   .ar_miss
        tst.b   NO_DISK_SPL.l
        beq.s   .ar_chk
        moveq   #-1,d0                  ; floppy without speech disk: skip FDC seek (N=1, Z=0)
        rts
.ar_chk:
        bsr.s   adp_find
        bne.s   .ar_miss
        movem.l d2-d7/a0-a5,-(a7)
        addq.w  #1,ADP_CLOCK.l
        move.w  ADP_CLOCK.l,22(a3)      ; touch LRU
        moveq   #0,d5
        move.w  20(a3),d5               ; pcm_len
        cmpa.w  #0,a1
        beq.s   .ar_sz                  ; size-only query
        cmp.l   d1,d5
        bls.s   .ar_go
        move.l  d1,d5
.ar_go: movea.l 12(a3),a0
        adda.l  #ADP_DATA,a0            ; src ADPCM
        move.l  d5,d0                   ; pcm bytes to decode
        bsr.w   adp_decode
.ar_sz: move.l  d5,d1
        movem.l (a7)+,d2-d7/a0-a5
        moveq   #0,d0                   ; Z=1, N=0 hit
        rts
.ar_miss:
        moveq   #1,d0                   ; Z=0, N=0 miss
        rts

; ---- $0a201c: ext_adp_store (a0=pcm_buf, d0.l=pcm_len, a1=name) ----
ext_adp_store:
        movem.l d0-d7/a0-a6,-(a7)
        movea.l a1,a4                   ; name
        movea.l a0,a5                   ; pcm_buf
        move.l  d0,d5                   ; pcm_len
        movea.l a4,a0
        bsr.w   is_spl_name
        bne.w   .as_done
        bsr.w   adp_find
        beq.w   .as_done                ; already cached
        tst.l   d5
        beq.w   .as_done
        cmpi.l  #65534,d5
        bhi.w   .as_done
        ; adp_len = (pcm_len + 1) >> 1, even-aligned
        move.l  d5,d6
        addq.l  #1,d6
        lsr.l   #1,d6
        addq.l  #1,d6
        andi.l  #-2,d6
        cmpi.l  #ADP_ARENA_SZ,d6
        bhi.w   .as_done

.as_ev_chk:
        ; Check free space & free directory slot
        move.l  #ADP_ARENA_SZ,d0
        sub.l   ADP_USED.l,d0
        cmp.l   d6,d0
        blo.s   .as_evict
        lea     ADP_DIR.l,a3
        moveq   #ADP_SLOTS-1,d7
.as_fs: tst.b   (a3)
        beq.w   .as_got_slot
        lea     24(a3),a3
        dbra    d7,.as_fs

.as_evict:
        ; Find active slot with smallest LRU tick
        lea     ADP_DIR.l,a2
        suba.l  a3,a3
        move.w  #$ffff,d2
        moveq   #ADP_SLOTS-1,d7
.ev_sc: tst.b   (a2)
        beq.s   .ev_nx
        cmp.w   22(a2),d2
        blo.s   .ev_nx
        move.w  22(a2),d2
        movea.l a2,a3
.ev_nx: lea     24(a2),a2
        dbra    d7,.ev_sc
        cmpa.w  #0,a3
        beq.w   .as_done                ; nothing to evict

        ; Compact arena: shift bytes above (off + len) down by len
        move.l  12(a3),d3               ; ev_off
        move.l  16(a3),d4               ; ev_len
        move.l  d3,d0
        add.l   d4,d0                   ; src_off = ev_off + ev_len
        move.l  ADP_USED.l,d1
        sub.l   d0,d1                   ; bytes to move
        ble.s   .ev_nomv
        lea     ADP_DATA.l,a0
        lea     0(a0,d0.l),a1           ; src
        lea     0(a0,d3.l),a0           ; dst
        lsr.l   #1,d1
        subq.w  #1,d1
.ev_cp: move.w  (a1)+,(a0)+
        dbra    d1,.ev_cp
.ev_nomv:
        sub.l   d4,ADP_USED.l
        ; Adjust offsets of all entries with offset > ev_off
        lea     ADP_DIR.l,a2
        moveq   #ADP_SLOTS-1,d7
.ev_aj: tst.b   (a2)
        beq.s   .ev_an
        cmp.l   12(a2),d3
        bhs.s   .ev_an
        sub.l   d4,12(a2)
.ev_an: lea     24(a2),a2
        dbra    d7,.ev_aj
        clr.b   (a3)                    ; free evicted slot
        bra.w   .as_ev_chk

.as_got_slot:
        ; Copy uppercased name (max 12 B)
        movea.l a3,a1
        movea.l a4,a0
        moveq   #11,d7
.as_nm: move.b  (a0)+,d0
        cmpi.b  #'a',d0
        blo.s   .as_nu
        cmpi.b  #'z',d0
        bhi.s   .as_nu
        subi.b  #$20,d0
.as_nu: move.b  d0,(a1)+
        beq.s   .as_nz
        dbra    d7,.as_nm
        bra.s   .as_n0
.as_nz: subq.w  #1,d7
        bmi.s   .as_n0
.as_np: clr.b   (a1)+
        dbra    d7,.as_np
.as_n0:
        move.l  ADP_USED.l,d3
        move.l  d3,12(a3)               ; offset
        move.l  d6,16(a3)               ; adp_len
        move.w  d5,20(a3)               ; pcm_len
        addq.w  #1,ADP_CLOCK.l
        move.w  ADP_CLOCK.l,22(a3)      ; lru_tick
        add.l   d6,ADP_USED.l

        ; Encode PCM (a5, d5 bytes) -> ADP_DATA + d3
        movea.l a5,a0
        lea     ADP_DATA.l,a1
        adda.l  d3,a1
        move.l  d5,d0
        bsr.s   adp_encode
.as_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---- IMA-ADPCM encode: a0=src s8 PCM, a1=dst 4-bit ADPCM, d0.l=pcm_len ----
; Full 32-bit signed math avoids 16-bit overflow on diff and pred += diff_q.
adp_encode:
        movem.l d0-d7/a0-a5,-(a7)
        move.l  d0,d7                   ; remaining samples
        beq.w   .ae_dn
        lea     ima_steps(pc),a2
        lea     ima_idx_t(pc),a3
        moveq   #0,d4                   ; predictor (32-bit signed, -32768..32767)
        moveq   #0,d5                   ; step index (0..88)
        moveq   #0,d6                   ; nibble state: 0=lo, $8000|lo=hi pending
.ae_lp:
        move.b  (a0)+,d0
        ext.w   d0
        lsl.w   #8,d0
        ext.l   d0                      ; target.l = s8 << 8
        moveq   #0,d2                   ; code = 0 (BEFORE sub.l so N flag is preserved!)
        sub.l   d4,d0                   ; diff.l = target - pred
        bpl.s   .ae_p
        neg.l   d0
        moveq   #8,d2                   ; sign bit
.ae_p:  move.w  d5,d1
        add.w   d1,d1
        moveq   #0,d3
        move.w  0(a2,d1.w),d3           ; step.l (7..32767)
        move.l  d3,d1
        lsr.l   #3,d1
        movea.l d1,a5                   ; diff_q.l = step >> 3
        ; bit 2
        cmp.l   d3,d0
        blo.s   .ae_b1
        sub.l   d3,d0
        adda.l  d3,a5
        ori.w   #4,d2
.ae_b1: ; bit 1
        lsr.l   #1,d3
        cmp.l   d3,d0
        blo.s   .ae_b0
        sub.l   d3,d0
        adda.l  d3,a5
        ori.w   #2,d2
.ae_b0: ; bit 0
        lsr.l   #1,d3
        cmp.l   d3,d0
        blo.s   .ae_up
        adda.l  d3,a5
        ori.w   #1,d2
.ae_up: move.l  a5,d0                   ; final diff_q.l (0..61438)
        ; Update 32-bit predictor and clamp to [-32768..32767]
        btst    #3,d2
        beq.s   .ae_ad
        sub.l   d0,d4
        cmpi.l  #-32768,d4
        bge.s   .ae_st
        move.l  #-32768,d4
        bra.s   .ae_st
.ae_ad: add.l   d0,d4
        cmpi.l  #32767,d4
        ble.s   .ae_st
        move.l  #32767,d4
.ae_st: ; Update step index (0..88)
        move.b  0(a3,d2.w),d0
        ext.w   d0
        add.w   d0,d5
        bpl.s   .ae_i1
        moveq   #0,d5
.ae_i1: cmpi.w  #88,d5
        bls.s   .ae_pk
        moveq   #88,d5
.ae_pk: tst.w   d6
        bmi.s   .ae_hi
        move.w  d2,d6
        ori.w   #$8000,d6               ; store low nibble, mark hi pending
        bra.s   .ae_nx
.ae_hi: lsl.b   #4,d2
        or.b    d6,d2
        move.b  d2,(a1)+
        clr.w   d6
.ae_nx: subq.l  #1,d7
        bne.w   .ae_lp
        tst.w   d6
        bpl.s   .ae_dn
        move.b  d6,(a1)+                ; emit trailing low nibble
.ae_dn: movem.l (a7)+,d0-d7/a0-a5
        rts

; ---- IMA-ADPCM decode: a0=src 4-bit ADPCM, a1=dst s8 PCM, d0.l=pcm_len ----
; Full 32-bit signed math matches adp_encode bit-for-bit.
adp_decode:
        movem.l d0-d7/a0-a3,-(a7)
        move.l  d0,d7
        beq.w   .ad_dn
        lea     ima_steps(pc),a2
        lea     ima_idx_t(pc),a3
        moveq   #0,d4                   ; predictor (32-bit signed, -32768..32767)
        moveq   #0,d5                   ; step index (0..88)
        moveq   #0,d6                   ; nibble toggle (0=lo, 1=hi)
        moveq   #0,d3
.ad_lp: tst.w   d6
        bne.s   .ad_hi
        move.b  (a0)+,d3
        move.b  d3,d2
        andi.w  #$0f,d2
        moveq   #1,d6
        bra.s   .ad_go
.ad_hi: move.b  d3,d2
        lsr.b   #4,d2
        andi.w  #$0f,d2
        moveq   #0,d6
.ad_go: move.w  d5,d0
        add.w   d0,d0
        moveq   #0,d1
        move.w  0(a2,d0.w),d1           ; step.l (7..32767)
        move.l  d1,d0
        lsr.l   #3,d0                   ; diff_q.l = step >> 3
        btst    #2,d2
        beq.s   .ad_b1
        add.l   d1,d0
.ad_b1: lsr.l   #1,d1
        btst    #1,d2
        beq.s   .ad_b0
        add.l   d1,d0
.ad_b0: lsr.l   #1,d1
        btst    #0,d2
        beq.s   .ad_up
        add.l   d1,d0
.ad_up: btst    #3,d2
        beq.s   .ad_p
        sub.l   d0,d4
        cmpi.l  #-32768,d4
        bge.s   .ad_s
        move.l  #-32768,d4
        bra.s   .ad_s
.ad_p:  add.l   d0,d4
        cmpi.l  #32767,d4
        ble.s   .ad_s
        move.l  #32767,d4
.ad_s:  move.l  d4,d0
        asr.l   #8,d0
        move.b  d0,(a1)+
        move.b  0(a3,d2.w),d0
        ext.w   d0
        add.w   d0,d5
        bpl.s   .ad_i1
        moveq   #0,d5
.ad_i1: cmpi.w  #88,d5
        bls.s   .ad_nx
        moveq   #88,d5
.ad_nx: subq.l  #1,d7
        bne.w   .ad_lp
.ad_dn: movem.l (a7)+,d0-d7/a0-a3
        rts

ima_idx_t:
        dc.b    -1,-1,-1,-1,2,4,6,8
        dc.b    -1,-1,-1,-1,2,4,6,8
ima_steps:
        dc.w    7,8,9,10,11,12,13,14,16,17,19,21,23,25,28,31
        dc.w    34,37,41,45,50,55,60,66,73,80,88,97,107,118,130,143
        dc.w    157,173,190,209,230,253,279,307,337,371,408,449,494,544,598,658
        dc.w    724,796,876,963,1060,1166,1282,1411,1552,1707,1878,2066,2272,2499,2749,3024
        dc.w    3327,3660,4026,4428,4871,5358,5894,6484,7132,7845,8630,9493,10442,11487,12635,13899
        dc.w    15289,16818,18500,20350,22385,24623,27086,29794,32767

; ============================================================================
; 6. Bare-Metal MFP 68901 RS-232 Driver (19,200 8N1, DTR/RTS asserted safely)
; ============================================================================
ext_rs232_init:
        movem.l d0-d1/a0,-(a7)
        move.w  sr,-(a7)
        ori.w   #$0700,sr

        ; Silence MIDI ACIA RX IRQ if previously active
        tst.b   NET_MIDI_ON.l
        beq.s   .ri_nm
        move.b  #$15,$fffffc04.w
.ri_nm:
        ; Timer D = /4, data = 1 -> 19,200 bps
        andi.b  #$f0,$fffffa1d.w
        move.b  #1,$fffffa25.w
        ori.b   #$01,$fffffa1d.w

        ; USART: /16, 8N1, RX enable, TX enable
        move.b  #$88,$fffffa29.w
        move.b  #$01,$fffffa2b.w
        move.b  #$01,$fffffa2d.w

        ; Assert DTR + RTS (YM2149 Port A bits 4,3 active-low; preserve bits 0..2 drive select!)
        move.b  #14,$ffff8800.w
        move.b  $ffff8800.w,d0
        andi.b  #$e7,d0
        move.b  #14,$ffff8800.w
        move.b  d0,$ffff8802.w

        ; Drain stale RX bytes
.ri_dr: tst.b   $fffffa2b.w
        bpl.s   .ri_ok
        move.b  $fffffa2f.w,d0
        bra.s   .ri_dr
.ri_ok:
        clr.b   NET_RX_ST.l
        clr.w   NET_RX_CNT.l
        clr.w   NET_TX_DIV.l
        clr.b   NET_UART_W.l
        clr.b   NET_UART_R.l

        tst.b   NET_RS_ON.l
        bne.s   .ri_en
        move.l  $012c.w,NET_OLD_V12C.l
        move.l  $0130.w,NET_OLD_V130.l
        st      NET_RS_ON.l
.ri_en:
        lea     rs232_err_isr(pc),a0
        move.l  a0,$012c.w
        lea     rs232_rx_isr(pc),a0
        move.l  a0,$0130.w
        ori.b   #$18,$fffffa07.w        ; IERA bits 4 (RX full) & 3 (RX err)
        ori.b   #$18,$fffffa13.w        ; IMRA bits 4 & 3

        move.w  (a7)+,sr
        movem.l (a7)+,d0-d1/a0
        rts

rs232_rx_isr:
        movem.l d0-d1/a0,-(a7)
        tst.b   $fffffa2b.w             ; read RSR first to clear error latches
        move.b  $fffffa2f.w,d0          ; read UDR
        moveq   #0,d1
        move.b  NET_UART_W.l,d1
        lea     NET_UART_BUF.l,a0
        move.b  d0,0(a0,d1.w)
        addq.b  #1,NET_UART_W.l
        bclr    #4,$fffffa0f.w          ; clear MFP ISRA bit 4
        movem.l (a7)+,d0-d1/a0
        rte

rs232_err_isr:
        move.l  d0,-(a7)
        move.b  $fffffa2b.w,d0          ; clear OE/PE/FE
        move.b  $fffffa2f.w,d0
        bclr    #3,$fffffa0f.w          ; clear MFP ISRA bit 3
        move.l  (a7)+,d0
        rte

; ---- $0a2024: ext_rs232_tx (d0.b = byte) ----
ext_rs232_tx:
        move.l  d1,-(a7)
        move.w  #$ffff,d1
.rt_w:  btst    #7,$fffffa2d.w          ; TSR buffer empty?
        bne.s   .rt_go
        dbra    d1,.rt_w
.rt_go: move.b  d0,$fffffa2f.w
        move.l  (a7)+,d1
        rts

; ---- $0a2028: ext_rs232_suspend (called from tos_in under sr=$2700) ----
ext_rs232_suspend:
        andi.b  #$e7,$fffffa07.w
        andi.b  #$e7,$fffffa13.w
        move.l  NET_OLD_V12C.l,$012c.w
        move.l  NET_OLD_V130.l,$0130.w
        rts

; ---- $0a202c: ext_rs232_resume (called from tos_out under sr=$2700) ----
ext_rs232_resume:
        move.l  d0,-(a7)
        lea     rs232_err_isr(pc),a0
        move.l  a0,$012c.w
        lea     rs232_rx_isr(pc),a0
        move.l  a0,$0130.w
.rr_dr: tst.b   $fffffa2b.w
        bpl.s   .rr_en
        move.b  $fffffa2f.w,d0
        bra.s   .rr_dr
.rr_en: ori.b   #$18,$fffffa07.w
        ori.b   #$18,$fffffa13.w
        move.l  (a7)+,d0
        rts

; ============================================================================
; 7. WiFi232 / Zimodem AT Command Terminal Modal ($0a2030)
; ============================================================================
MOD_IN_MAX     equ 32
MOD_LOG_MAX    equ 42

ext_modem_ui:
        movem.l d0-d7/a0-a6,-(a7)
        bsr.w   ext_rs232_init
        clr.b   mod_in_len
        clr.b   mod_in_buf
        clr.b   mod_log_len
        clr.b   mod_log_buf

.md_drw:
        ; Get active screen base into a6
        moveq   #0,d0
        move.b  $ffff8201.w,d0
        swap    d0
        move.b  $ffff8203.w,d0
        lsl.w   #8,d0
        movea.l d0,a6
        ; Clear screen (32 KB)
        movea.l a6,a0
        move.w  #7999,d0
.mc:    clr.l   (a0)+
        dbra    d0,.mc

        lea     str_md_t(pc),a0
        move.w  #64,d5
        move.w  #12,d2
        moveq   #15,d4
        moveq   #1,d1
        jsr     DRAW_STR_C.l

        lea     str_md_h(pc),a0
        move.w  #22,d5
        move.w  #32,d2
        moveq   #13,d4
        moveq   #1,d1
        jsr     DRAW_STR_C.l

        lea     str_md_rx(pc),a0
        move.w  #22,d5
        move.w  #76,d2
        moveq   #2,d4
        moveq   #1,d1
        jsr     DRAW_STR_C.l

        lea     mod_log_buf(pc),a0
        move.w  #22,d5
        move.w  #92,d2
        moveq   #12,d4
        moveq   #1,d1
        jsr     DRAW_STR_C.l

        lea     str_md_tx(pc),a0
        move.w  #22,d5
        move.w  #126,d2
        moveq   #2,d4
        moveq   #1,d1
        jsr     DRAW_STR_C.l

        lea     mod_in_buf(pc),a0
        move.w  #22,d5
        move.w  #140,d2
        moveq   #15,d4
        moveq   #1,d1
        jsr     DRAW_STR_C.l

        lea     str_md_bk(pc),a0
        move.w  #108,d5
        move.w  #174,d2
        moveq   #15,d4
        moveq   #1,d1
        jsr     DRAW_STR_C.l

        move.w  #1,$40ee.w
        clr.b   $40a6.w
        clr.w   $40d6.w

.md_lp:
        move.w  $40c2.w,d0
.md_v:  cmp.w   $40c2.w,d0
        beq.s   .md_v
        ; Poll incoming RS-232 bytes into mod_log_buf
        moveq   #0,d7
.md_rx: moveq   #0,d1
        move.b  NET_UART_R.l,d1
        cmp.b   NET_UART_W.l,d1
        beq.s   .md_k
        lea     NET_UART_BUF.l,a0
        move.b  0(a0,d1.w),d0
        addq.b  #1,NET_UART_R.l
        cmpi.b  #$0d,d0
        beq.s   .md_nl
        cmpi.b  #$0a,d0
        beq.s   .md_nl
        cmpi.b  #32,d0
        blo.s   .md_rx
        cmpi.b  #126,d0
        bhi.s   .md_rx
        moveq   #0,d2
        move.b  mod_log_len(pc),d2
        cmpi.w  #MOD_LOG_MAX,d2
        blo.s   .md_la
        clr.b   mod_log_len
        moveq   #0,d2
.md_la: lea     mod_log_buf(pc),a1
        move.b  d0,0(a1,d2.w)
        clr.b   1(a1,d2.w)
        addq.b  #1,mod_log_len
        moveq   #1,d7
        bra.w   .md_rx
.md_nl: moveq   #0,d2
        move.b  mod_log_len(pc),d2
        beq.s   .md_rx
        lea     mod_log_buf(pc),a1
        move.b  #' ',0(a1,d2.w)
        clr.b   1(a1,d2.w)
        addq.b  #1,mod_log_len
        moveq   #1,d7
        bra.w   .md_rx

.md_k:  tst.w   d7
        bne.w   .md_drw
        jsr     $006070.w
        tst.b   $40a6.w
        bne.w   .md_done                ; click anywhere exits back to lobby
        move.w  $40d6.w,d0
        beq.w   .md_lp
        clr.w   $40d6.w
        cmpi.w  #$81,d0                 ; Esc
        beq.w   .md_done
        cmpi.w  #$0d,d0                 ; Return -> send command + CR
        beq.s   .md_send
        cmpi.w  #$08,d0                 ; Backspace
        beq.s   .md_bs
        cmpi.w  #32,d0
        blo.w   .md_lp
        cmpi.w  #126,d0
        bhi.w   .md_lp
        moveq   #0,d2
        move.b  mod_in_len(pc),d2
        cmpi.w  #MOD_IN_MAX,d2
        bhs.w   .md_lp
        lea     mod_in_buf(pc),a1
        move.b  d0,0(a1,d2.w)
        clr.b   1(a1,d2.w)
        addq.b  #1,mod_in_len
        bra.w   .md_drw
.md_bs: move.b  mod_in_len(pc),d2
        beq.w   .md_lp
        subq.b  #1,d2
        move.b  d2,mod_in_len
        lea     mod_in_buf(pc),a1
        clr.b   0(a1,d2.w)
        bra.w   .md_drw
.md_send:
        lea     mod_in_buf(pc),a0
.ms_lp: move.b  (a0)+,d0
        beq.s   .ms_cr
        bsr.w   ext_rs232_tx
        bra.s   .ms_lp
.ms_cr: moveq   #$0d,d0
        bsr.w   ext_rs232_tx
        clr.b   mod_in_len
        clr.b   mod_in_buf
        clr.b   mod_log_len
        clr.b   mod_log_buf
        bra.w   .md_drw

.md_done:
        clr.b   $40a6.w
        clr.w   $40d6.w
        movem.l (a7)+,d0-d7/a0-a6
        rts

str_md_t:  dc.b "WIFI232 / ZIMODEM TERMINAL",0
str_md_h:  dc.b "ATDT HOST:PORT / ATA / AT&K0",0
str_md_rx: dc.b "MODEM RX:",0
str_md_tx: dc.b "CMD >",0
str_md_bk: dc.b "ESC / CLICK: BACK",0
mod_in_len:  dc.b 0
mod_log_len: dc.b 0
mod_in_buf:  dcb.b 36,0
mod_log_buf: dcb.b 48,0
        even
