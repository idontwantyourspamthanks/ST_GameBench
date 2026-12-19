; =============================================================================
; Chase HQ Enhanced (v0.2 dev) - Payload assembled to $0aa000
; Loaded from CHQ Track 0 sectors 2..9 (4,096 B) or HD CHQPATCH.BIN
; Memory map (verified 0 nonzero across attract/cruise/busy on 1 MB STE):
;   $0a2000..$0a9fff : 32 KB triple-buffer page 2 (BUF2)
;   $0aa000..$0aaff7 : <=4,088 B patch payload & runtime state
;   $0aaff8..$0aafff : 'CHQO' init marker
;   $0ab000..$0aefff : 16 KB pre-baked right-kerb 4-plane table (4x256x16 B)
;   $0af000..$0b0fff : LIVE DATA - DO NOT TOUCH
;   $0b9000..$0bdfff : 20 KB STE Blitter direct-mapped sprite caches
;   $0be000..$0bf3ff : 5 KB pre-composited player car + shadow (5x32x32 B)
;   $0bf400..$0bffff : 3 KB HUD stamps, digit-diff cache, sky dirty-Y, scratch
; =============================================================================

        org     $0aa000

PAYLOAD_BASE    equ $0aa000
MARKER_ADDR     equ $0abff8
BUF0            equ $020000
BUF1            equ $028000
BUF2            equ $0a2000
KERB_R_TBL      equ $0b9000             ; 16 KB: 4 combos * 256 * 16 B
BLT_CACHE1      equ $0ac000             ; 4 KB: 16 x 256 B (1w/2w masks, <=62r)
BLT_CACHE2      equ $0ad000             ; 8 KB: 4 x 2048 B (3w/4w unpacked, <=63r)
CAR_COMP_BUF    equ $0bd000             ; 4 KB: 4 slots * 1024 B planar (m,p0,p1,p2)
TURBO_STAMP     equ $0be000             ; 1400 B: combined 1/2/3-icon planar stamps
STAGE_STAMP     equ $0be580             ; 256 B: 8 rows * 4 words planar (m,p0,p2,p3)
HUD_CACHE_BUF   equ $0be8a0             ; 3 * 16 B per-buffer digit-diff cache
SKY_STATE_BUF   equ $0be8e0             ; 3 * 2 W sky_dirty_top + 3 * 2 W buf_spr_min_y
STG_SCRATCH     equ $0bf000             ; scratch for baking stamps (14*160=2240 B)
TICK_VBLS_DEF   equ 3                   ; 50 Hz / 3 = 16.67 Hz

; cfg_flags bits (at +$0a)
;   bit 0: no_delay
;   bit 1: triple_buf
;   bit 2: decouple
; cfg_flags2 bits (at +$0e)
;   bit 0: road_fast
;   bit 1: hud_opt
;   bit 2: blt_spr
;   bit 3: city_opt

; ---------------------------------------------------------------------------
; Fixed Header ($0aa000..$0aa00f) - NEVER SHIFT THESE OFFSETS!
; ---------------------------------------------------------------------------
        dc.l    'CHQP'                  ; +$00 magic
        bra.w   chq_init                ; +$04 runtime init (called before $400)
cfg_tick_vbls:  dc.w    TICK_VBLS_DEF   ; +$08 logic tick interval in VBLs
cfg_flags:      dc.w    $0007           ; +$0a feature flags 1
has_blitter:    dc.b    0               ; +$0c 1 if Blitter present
pad0:           dc.b    0               ; +$0d pad
cfg_flags2:     dc.w    $0001           ; +$0e feature flags 2

; ---------------------------------------------------------------------------
; Jump table ($0aa010+) - chqpatch.py resolves symbols via -L listing
; ---------------------------------------------------------------------------
jt_hud_fast_8:      bra.w   hud_fast_8      ; +$10 hooked at $75d8
jt_hud_fast_16:     bra.w   hud_fast_16     ; +$14 hooked at $7832
jt_hud_trans_fast:  bra.w   hud_trans_fast  ; +$18 hooked at $76da
jt_stripe_fast_r:   bra.w   stripe_fast_r   ; +$1c hooked at $b246
jt_stripe_fast_l:   bra.w   stripe_fast_l   ; +$20 hooked at $b372
jt_road_proj_fast:  bra.w   road_proj_fast  ; +$24 hooked at $af54
jt_decouple_flip:   bra.w   decouple_flip   ; +$28 hooked at $1870
jt_tb_flip:         bra.w   tb_flip         ; +$2c hooked at $29d8
jt_spr1w_blt:       bra.w   spr_1w_v1       ; +$30 (legacy alias)
jt_rkerb_baked:     bra.w   rkerb_baked     ; +$34 hooked at $b23a
jt_time_fast:       bra.w   time_fast       ; +$38 hooked at $79f8
jt_hud_score:       bra.w   hud_score_diff  ; +$3c hooked at $7e0c
jt_hud_dist:        bra.w   hud_dist_diff   ; +$40 hooked at $7eea
jt_hud_speed:       bra.w   hud_speed_diff  ; +$44 hooked at $7f20
jt_stage_stamp:     bra.w   stage_stamp     ; +$48 hooked at $7f56
jt_turbo_stamp:     bra.w   turbo_stamp     ; +$4c hooked at $510e
jt_car_inval:       bra.w   car_inval       ; +$50 hooked at $4e94
jt_car_comp:        bra.w   car_comp        ; +$54 hooked at $4fee
jt_zsort_skip:      bra.w   zsort_skip      ; +$58 hooked at $5042
jt_lkerb_fast:      bra.w   lkerb_fast      ; +$5c hooked at $b366
jt_spr_stubs:       bra.w   spr_1w_v0       ; +$60 hooked at $5b7a
                    bra.w   spr_1w_v1       ; +$64 hooked at $5bdc
                    bra.w   spr_1w_v2       ; +$68 hooked at $5c4e
                    bra.w   spr_2w_v0       ; +$6c hooked at $5cc0
                    bra.w   spr_2w_v1       ; +$70 hooked at $5d54
                    bra.w   spr_2w_v2       ; +$74 hooked at $5e02
                    bra.w   spr_3w_v0       ; +$78 hooked at $5eb0
                    bra.w   spr_3w_v1       ; +$7c hooked at $5f6c
                    bra.w   spr_3w_v2       ; +$80 hooked at $6050
                    bra.w   spr_4w_v0       ; +$84 hooked at $6134
                    bra.w   spr_4w_v1       ; +$88 hooked at $6222
                    bra.w   spr_4w_v2       ; +$8c hooked at $6342
jt_city_blt:        bra.w   city_blt        ; +$90 hooked at $c75a
jt_sky_clear:       bra.w   sky_clear_dirty ; +$94 hooked at $cc68
jt_hud_reset:       bra.w   hud_reset_sky   ; +$98 hooked at $7f9c

; ---------------------------------------------------------------------------
; Runtime state
; ---------------------------------------------------------------------------
tb_idx:         dc.w    0
tb_init_done:   dc.w    0
tb_in_game:     dc.w    0
tb_last_q_vbl:  dc.w    0
tb_last_buf:    dc.l    BUF0
dec_last_vbl:   dc.w    0
dec_acc:        dc.w    0
dec_skips:      dc.w    0
dec_valid:      dc.w    0
buf_ring:       dc.l    BUF0, BUF1, BUF2

baked_kerb_fn:  dc.l    0               ; ($cdf8) last baked into KERB_R_TBL
rp_all_w40:     dc.b    0               ; 1 when all $92e4/$96e4 == 40
rp_all_flat:    dc.b    0               ; 1 when all $9b40 == rp_hill_base
rp_hill_base:   dc.b    0
kerb_active:    dc.b    0               ; 1 when road_fast enabled (hoisted)
        even
rp_last_stage:  dc.w    -1
rp_last_wptr:   dc.l    0
rp_last_hptr:   dc.l    0

; ---------------------------------------------------------------------------
; chq_init: hardware probe + state reset + BUF2 clear + 'CHQO' marker
; ---------------------------------------------------------------------------
chq_init:
        movem.l d0-d7/a0-a6,-(a7)

        clr.b   has_blitter
        move.w  sr,d7
        move.w  #$2700,sr
        move.l  $8.w,a5
        lea     .no_blt(pc),a0
        move.l  a0,$8.w
        movea.l a7,a6
        tst.w   $ffff8a3c.w
        move.b  #1,has_blitter
.no_blt:
        movea.l a6,a7
        move.l  a5,$8.w
        move.w  d7,sr

        clr.w   tb_idx
        clr.w   tb_init_done
        clr.w   tb_in_game
        clr.w   dec_valid
        clr.w   dec_acc
        clr.w   dec_skips
        clr.l   baked_kerb_fn
        clr.w   rp_all_w40              ; clears rp_all_w40 + rp_all_flat
        move.w  #-1,rp_last_stage
        clr.l   rp_last_wptr
        clr.l   rp_last_hptr
        move.w  #-1,stg_cached_num
        clr.b   turbo_valid
        clr.b   car_xor_state
        clr.b   kerb_active
        lea     car_slot_tags(pc),a0
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        move.l  #BUF0,tb_last_buf
        ; Invalidate per-buffer HUD digit caches & sky dirty-Y state
        lea     HUD_CACHE_BUF,a0
        moveq   #11,d0
.ihc:   move.l  #-1,(a0)+
        dbra    d0,.ihc
        ; Reset BLT_CACHE1 + BLT_CACHE2 tags (zero 12 KB once at boot)
        lea     BLT_CACHE1,a0
        move.w  #(12288/16)-1,d0
        moveq   #0,d1
.ibc:   move.l  d1,(a0)+
        move.l  d1,(a0)+
        move.l  d1,(a0)+
        move.l  d1,(a0)+
        dbra    d0,.ibc
        bsr.w   reset_sky_state

        ; Zero BUF2 (32 KB at $0a2000)
        lea     BUF2,a0
        move.w  #(32768/16)-1,d0
        moveq   #0,d1
.clr:   move.l  d1,(a0)+
        move.l  d1,(a0)+
        move.l  d1,(a0)+
        move.l  d1,(a0)+
        dbra    d0,.clr

        move.l  #'CHQO',MARKER_ADDR
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; 1. Fast opaque HUD glyph plotters ($75d8 8x8, $7832 16-row) - pixel-exact
; ---------------------------------------------------------------------------
hud_fast_8:
        moveq   #7,d7
        move.w  #-$500,d0
        bra.s   hud_dispatch

hud_fast_16:
        moveq   #15,d7
        move.w  #-$a00,d0

hud_dispatch:
        btst    #1,cfg_flags2+1(pc)
        beq.s   .hud_chk_std
        cmp.w   d4,d2
        bne.s   .hud_chk_std
        cmp.w   d4,d3
        beq.w   .solid_bg
.hud_chk_std:
        cmp.w   #1,d3
        bne.w   hud_slow
        cmp.w   #9,d4
        beq.s   .bg9
        cmp.w   #1,d4
        bne.w   hud_slow
        cmp.w   #13,d2
        beq.s   .c_1_13_1
        cmp.w   #4,d2
        beq.w   .c_1_4_1
        cmp.w   #5,d2
        beq.w   .c_1_5_1
        bra.w   hud_slow
.bg9:
        cmp.w   #13,d2
        beq.s   .c_9_13_1
        cmp.w   #4,d2
        beq.s   .c_9_4_1
        cmp.w   #5,d2
        beq.w   .c_9_5_1
        bra.w   hud_slow

.c_9_13_1:
.l1:    move.b  (a3)+,d5
        move.b  (a3)+,d6
        not.b   d6
        st.b    (a2)
        clr.b   2(a2)
        move.b  d5,4(a2)
        move.b  d6,6(a2)
        lea     $a0(a2),a2
        dbra    d7,.l1
        bra.w   hud_done

.c_9_4_1:
.l2:    move.b  (a3)+,d5
        move.b  (a3)+,d6
        or.b    d5,d6
        not.b   d6
        move.b  d5,4(a2)
        not.b   d5
        move.b  d5,(a2)
        clr.b   2(a2)
        move.b  d6,6(a2)
        lea     $a0(a2),a2
        dbra    d7,.l2
        bra.w   hud_done

.c_1_13_1:
.l3:    move.b  (a3)+,d5
        addq.l  #1,a3
        st.b    (a2)
        clr.b   2(a2)
        move.b  d5,4(a2)
        move.b  d5,6(a2)
        lea     $a0(a2),a2
        dbra    d7,.l3
        bra.w   hud_done

.c_1_4_1:
.l4:    move.b  (a3)+,d5
        addq.l  #1,a3
        move.b  d5,4(a2)
        not.b   d5
        move.b  d5,(a2)
        clr.b   2(a2)
        clr.b   6(a2)
        lea     $a0(a2),a2
        dbra    d7,.l4
        bra.s   hud_done

; (d4=9, d2=5, d3=1): yellow on blue: p0=$ff, p1=0, p2=d5, p3=~(d5|d6)
.c_9_5_1:
.l5:    move.b  (a3)+,d5
        move.b  (a3)+,d6
        move.b  d5,4(a2)
        or.b    d5,d6
        not.b   d6
        st.b    (a2)
        clr.b   2(a2)
        move.b  d6,6(a2)
        lea     $a0(a2),a2
        dbra    d7,.l5
        bra.s   hud_done

; (d4=1, d2=5, d3=1): yellow on dark: p0=$ff, p1=0, p2=d5, p3=0
.c_1_5_1:
.l6:    move.b  (a3)+,d5
        addq.l  #1,a3
        st.b    (a2)
        clr.b   2(a2)
        move.b  d5,4(a2)
        clr.b   6(a2)
        lea     $a0(a2),a2
        dbra    d7,.l6
        bra.s   hud_done

; Solid bg fill (d2==d4 && d3==d4)
.solid_bg:
        move.w  d0,-(a7)
        btst    #0,d4
        sne.b   d5
        btst    #1,d4
        sne.b   d6
        btst    #2,d4
        sne.b   d0
        btst    #3,d4
        sne.b   d1
.ls:    move.b  d5,(a2)
        move.b  d6,2(a2)
        move.b  d0,4(a2)
        move.b  d1,6(a2)
        lea     $a0(a2),a2
        dbra    d7,.ls
        move.w  (a7)+,d0

hud_done:
        adda.w  d0,a2
        swap    d6
        swap    d5
        swap    d1
        move.l  a2,d0
        addq.l  #7,d0
        andi.w  #$fff9,d0
        movea.l d0,a2
        rts

hud_slow:
        movem.w d0/d2-d4,-(a7)
.sl:    move.b  (a3)+,d5
        move.b  (a3)+,d6
        moveq   #0,d1
.sp:    move.w  6(a7),d0                ; d4 (bg)
        btst    d1,d0
        seq.b   d0
        or.b    d5,d0
        or.b    d6,d0
        not.b   d0
        move.w  2(a7),d2                ; d2 (fg1)
        btst    d1,d2
        beq.s   .sa
        or.b    d5,d0
.sa:    move.w  4(a7),d3                ; d3 (fg2)
        btst    d1,d3
        beq.s   .sb
        or.b    d6,d0
.sb:    move.b  d0,(a2)
        addq.l  #2,a2
        addq.w  #1,d1
        cmp.w   #4,d1
        bcs.s   .sp
        lea     $98(a2),a2
        dbra    d7,.sl
        movem.w (a7)+,d0/d2-d4
        bra.w   hud_done

; ---------------------------------------------------------------------------
; 2. Fast transparent 8x8 HUD plotter ($76da, "STAGE 1") - pixel-exact
; ---------------------------------------------------------------------------
hud_trans_fast:
        moveq   #7,d7
        cmp.w   #1,d3
        bne.s   .slow
        cmp.w   #4,d2
        beq.s   .red
        cmp.w   #13,d2
        beq.s   .white
        bra.s   .slow
.red:
.rl:    move.b  (a3)+,d5
        move.b  (a3)+,d6
        move.b  d5,d0
        or.b    d6,d0
        not.b   d0
        and.b   d0,(a2)
        or.b    d6,(a2)
        and.b   d0,2(a2)
        and.b   d0,4(a2)
        or.b    d5,4(a2)
        and.b   d0,6(a2)
        lea     $a0(a2),a2
        dbra    d7,.rl
        bra.s   .done
.white:
.wl:    move.b  (a3)+,d5
        move.b  (a3)+,d6
        move.b  d5,d0
        or.b    d6,d0
        move.b  d0,d1
        not.b   d0
        and.b   d0,(a2)
        or.b    d1,(a2)
        and.b   d0,2(a2)
        and.b   d0,4(a2)
        or.b    d5,4(a2)
        and.b   d0,6(a2)
        or.b    d5,6(a2)
        lea     $a0(a2),a2
        dbra    d7,.wl
.done:
        lea     -$500(a2),a2
        swap    d6
        swap    d5
        swap    d1
        move.l  a2,d0
        addq.l  #7,d0
        andi.w  #$fff9,d0
        movea.l d0,a2
        rts
.slow:
.sl:    move.b  (a3)+,d5
        move.b  (a3)+,d6
        move.b  d5,d0
        or.b    d6,d0
        not.b   d0
        moveq   #0,d1
.tp:    and.b   d0,(a2)
        btst    d1,d2
        beq.s   .ta
        or.b    d5,(a2)
.ta:    btst    d1,d3
        beq.s   .tb
        or.b    d6,(a2)
.tb:    addq.l  #2,a2
        addq.w  #1,d1
        cmp.w   #4,d1
        bcs.s   .tp
        lea     $98(a2),a2
        dbra    d7,.sl
        bra.w   .done

; ---------------------------------------------------------------------------
; 3. Inlined road stripe fn ($b246, $b372) - used by mid-road fallback
; ---------------------------------------------------------------------------
stripe_fast_r:
        bsr.s   stripe_inline
        cmp.w   #$130,d3
        jmp     $00b24c

stripe_fast_l:
        bsr.s   stripe_inline
        cmp.w   #$130,d1
        jmp     $00b378

stripe_inline:
        cmpa.l  #$00cf78,a4
        bne.s   .slow
        tst.w   d7
        bpl.s   .pos
        btst    #13,d7
        bne.s   .neg_b
        move.l  d6,d0
        move.l  d6,d2
        move.l  d4,d6
        move.l  d5,d4
        rts
.neg_b: move.l  d5,d0
        or.l    d6,d0
        move.l  d6,d2
        move.l  d5,d4
        moveq   #-1,d6
        rts
.pos:   btst    #13,d7
        bne.s   .pos_b
        move.l  d6,d0
        move.l  d4,d2
        or.l    d6,d2
        move.l  d4,d6
        move.l  d5,d4
        rts
.pos_b: move.l  d5,d0
        or.l    d6,d0
        move.l  d4,d2
        or.l    d6,d2
        move.l  d5,d4
        moveq   #-1,d6
        rts
.slow:  jmp     (a4)

; ---------------------------------------------------------------------------
; 3B. Pre-baked 16 KB right-kerb table builder ($0ab000..$0aefff)
;     4 stripe combos ($0000, $2000, $8000, $a000) x 256 entries x 16 B
;     Entry layout: [w1_p0, w1_p1, w1_p2, w1_p3, w0_p0, w0_p1, w0_p2, w0_p3]
;     so movem.l (a3),d0/d2/d4/d6; movem.l d0/d2/d4/d6,-(a0) is exact!
; ---------------------------------------------------------------------------
bake_kerb_table:
        movem.l d0-d7/a0-a5,-(a7)
        move.l  a4,baked_kerb_fn
        lea     KERB_R_TBL,a3
        lea     .combos(pc),a5
        moveq   #3,d3
.cloop:
        move.w  (a5)+,d7                ; stripe flags ($0000,$2000,$8000,$a000)
        lea     $00fc14,a2
        move.w  #255,d1
.eloop:
        move.l  8(a2),d4                ; right kerb: +8=d4, +4=d5, +0=d6
        move.l  4(a2),d5
        move.l  (a2),d6
        lea     16(a2),a2
        jsr     (a4)
        ; Write high words first (left screen word), then low words (right screen word)
        swap    d0
        swap    d2
        swap    d4
        swap    d6
        move.w  d0,(a3)+
        move.w  d2,(a3)+
        move.w  d4,(a3)+
        move.w  d6,(a3)+
        swap    d0
        swap    d2
        swap    d4
        swap    d6
        move.w  d0,(a3)+
        move.w  d2,(a3)+
        move.w  d4,(a3)+
        move.w  d6,(a3)+
        dbra    d1,.eloop
        dbra    d3,.cloop
        movem.l (a7)+,d0-d7/a0-a5
        rts
.combos:
        dc.w    $0000,$2000,$8000,$a000

; ---------------------------------------------------------------------------
; 3C. Road entry hoist ($00b088), lean pre-baked right kerb ($00b23a),
;     & Stage 1 zero-swap left kerb ($00b366)
; ---------------------------------------------------------------------------
road_entry:
        movea.l $00cdf8,a4
        movea.l $00ce08,a5
        btst    #0,cfg_flags2+1(pc)
        sne.b   kerb_active
        beq.s   .re_go
        cmp.l   baked_kerb_fn(pc),a4
        beq.s   .re_go
        bsr.w   bake_kerb_table
.re_go:
        jmp     $00b090

rkerb_baked:
        tst.b   kerb_active
        beq.s   .rk_slow
        tst.w   d3
        bmi.s   .rk_slow
        cmp.w   #$0130,d3
        bge.s   .rk_slow
        cmp.l   baked_kerb_fn(pc),a4
        beq.s   .rk_ok
        bsr.w   bake_kerb_table
.rk_ok:
        lea     KERB_R_TBL,a3
        tst.w   d7
        bpl.s   .rk_p
        adda.w  #$2000,a3
.rk_p:  btst    #13,d7
        beq.s   .rk_0
        adda.w  #$1000,a3
.rk_0:  adda.w  d1,a3
        movem.l (a3),d0/d2/d4/d6
        movem.l d0/d2/d4/d6,-(a0)
        jmp     $00b262
.rk_slow:
        move.l  8(a2,d1.w),d4
        move.l  4(a2,d1.w),d5
        move.l  (a2,d1.w),d6
        bsr.w   stripe_inline
        cmp.w   #$0130,d3
        jmp     $00b24c

lkerb_fast:
        tst.b   kerb_active
        beq.w   .lk_slow
        cmpa.l  #$00cf78,a4
        bne.w   .lk_slow
        tst.w   d1
        bmi.w   .lk_slow
        cmp.w   #$0130,d1
        bge.w   .lk_slow
        lea     (a2,d3.w),a3
        tst.w   d7
        bpl.s   .lk_p
        btst    #13,d7
        bne.s   .lk_nb
        ; combo 2 ($8000): p0=m2, p1=m2, p2=m1, p3=m0
        move.w  10(a3),d0
        move.w  d0,d2
        move.w  6(a3),d4
        move.w  2(a3),d6
        movem.w d0/d2/d4/d6,-(a0)
        move.w  8(a3),d0
        move.w  d0,d2
        move.w  4(a3),d4
        move.w  (a3),d6
        movem.w d0/d2/d4/d6,-(a0)
        jmp     $00b390
.lk_nb: ; combo 3 ($a000): p0=m1|m2, p1=m2, p2=m1, p3=$ffff
        move.w  10(a3),d2
        move.w  6(a3),d4
        move.w  d4,d0
        or.w    d2,d0
        moveq   #-1,d6
        movem.w d0/d2/d4/d6,-(a0)
        move.w  8(a3),d2
        move.w  4(a3),d4
        move.w  d4,d0
        or.w    d2,d0
        movem.w d0/d2/d4/d6,-(a0)
        jmp     $00b390
.lk_p:  btst    #13,d7
        bne.s   .lk_pb
        ; combo 0 ($0000): p0=m2, p1=m0|m2, p2=m1, p3=m0
        move.w  10(a3),d0
        move.w  2(a3),d6
        move.w  d6,d2
        or.w    d0,d2
        move.w  6(a3),d4
        movem.w d0/d2/d4/d6,-(a0)
        move.w  8(a3),d0
        move.w  (a3),d6
        move.w  d6,d2
        or.w    d0,d2
        move.w  4(a3),d4
        movem.w d0/d2/d4/d6,-(a0)
        jmp     $00b390
.lk_pb: ; combo 1 ($2000): p0=m1|m2, p1=m0|m2, p2=m1, p3=$ffff
        move.w  10(a3),d2
        move.w  6(a3),d4
        move.w  d4,d0
        or.w    d2,d0
        or.w    2(a3),d2
        moveq   #-1,d6
        movem.w d0/d2/d4/d6,-(a0)
        move.w  8(a3),d2
        move.w  4(a3),d4
        move.w  d4,d0
        or.w    d2,d0
        or.w    (a3),d2
        movem.w d0/d2/d4/d6,-(a0)
        jmp     $00b390
.lk_slow:
        move.l  (a2,d3.w),d4
        move.l  4(a2,d3.w),d5
        move.l  8(a2,d3.w),d6
        bsr.w   stripe_inline
        cmp.w   #$0130,d1
        jmp     $00b378

; ---------------------------------------------------------------------------
; 4. Registerized road projection ($00af54..$00b02c)
;    - Hoists $9b3e and (a5,$9b3e) outside the 76-row loop
;    - When all wL==40 && wR==40 (cached per stream ptr + last $92b4 bytes),
;      replaces 150 RAM lookups & multiplies with alternating +2/+3 half-width!
;    - When hill window is flat, skips 76 hill lookups!
; ---------------------------------------------------------------------------
road_proj_fast:
        move.w  $0092bc,d0
        move.w  d0,rp_d0_start
        addi.w  #$4b,d0
        move.w  d0,rp_base_h
        move.w  $0092e2,rp_zbase
        move.l  $00d9d4,rp_step
        move.l  $00d9d8,rp_acc

        ; Hoist hill base ONCE!
        move.w  $009b3e,d4
        move.w  d4,rp_hill_z
        move.b  (a5,d4.w),rp_hill_base

        ; Refresh cached w40 / flat flags ONLY when stage changes (NOT stream cursors!)
        move.w  $001904,d0
        cmp.w   rp_last_stage(pc),d0
        bne.w   .rescan
        ; Also verify last $92b4 written bytes if flags currently 1
        tst.b   rp_all_w40
        beq.s   .chk_flat_inc
        move.w  $0092b4,d1
        cmp.w   #24,d1
        bgt.w   .rescan
        cmp.w   #40,$0092da
        bne.s   .clr_w40
        move.w  rp_zbase(pc),d2
        lea     $0092e4,a6
        subq.w  #1,d1
        bmi.s   .chk_flat_inc
.vw:    subq.w  #1,d2
        andi.w  #$3ff,d2
        cmp.b   #40,(a6,d2.w)
        bne.s   .clr_w40
        addi.w  #$400,d2
        cmp.b   #40,(a6,d2.w)
        bne.s   .clr_w40
        dbra    d1,.vw
        bra.s   .chk_flat_inc
.clr_w40:
        clr.b   rp_all_w40
.chk_flat_inc:
        tst.b   rp_all_flat
        beq.s   .flags_ok
        move.w  $0092b4,d1
        cmp.w   #24,d1
        bgt.w   .rescan
        move.w  rp_hill_z(pc),d2
        move.b  rp_hill_base(pc),d3
        subq.w  #1,d1
        bmi.s   .flags_ok
.vf:    subq.w  #1,d2
        andi.w  #$3ff,d2
        cmp.b   (a5,d2.w),d3
        bne.s   .clr_flat
        dbra    d1,.vf
        bra.s   .flags_ok
.clr_flat:
        clr.b   rp_all_flat
.flags_ok:
        bra.s   .pick_loop

.rescan:
        move.w  $001904,rp_last_stage
        move.l  $009ae4,rp_last_wptr
        move.l  $009f42,rp_last_hptr
        ; Scan $92e4 & $96e4 (512 longs == $28282828)
        move.b  #1,rp_all_w40
        lea     $0092e4,a6
        move.l  #$28282828,d1
        move.w  #511,d2
.sw:    cmp.l   (a6)+,d1
        bne.s   .sw_no
        dbra    d2,.sw
        bra.s   .sw_ok
.sw_no: clr.b   rp_all_w40
.sw_ok:
        ; Scan $9b40 (256 longs == replicated rp_hill_base)
        move.b  #1,rp_all_flat
        move.b  rp_hill_base(pc),d1
        move.b  d1,d2
        lsl.w   #8,d1
        move.b  d2,d1
        move.w  d1,d2
        swap    d1
        move.w  d2,d1
        movea.l a5,a6
        move.w  #255,d2
.sf:    cmp.l   (a6)+,d1
        bne.s   .sf_no
        dbra    d2,.sf
        bra.s   .sf_ok
.sf_no: clr.b   rp_all_flat
.sf_ok:

.pick_loop:
        ; Restore a6 = $d894 (destroyed by rescan above)
        lea     $00d894,a6
        tst.b   rp_all_w40
        beq.w   .gen_loop

        ; --- FAST W40 LOOP: zero width RAM lookups, zero multiplies! ---
        ; Keep hw in d3.lo and alternating inc (2/3) in d3.hi across all 76 rows!
        move.w  rp_d0_start(pc),d0
        move.w  d0,d3
        lsl.w   #2,d3
        add.w   d0,d3
        lsr.w   #1,d3
        swap    d3
        andi.w  #1,d0
        addq.w  #2,d0
        move.w  d0,d3
        swap    d3

        moveq   #$4b,d7
.w40_lp:
        swap    d7
        move.l  rp_acc(pc),d1
        add.l   rp_step(pc),d1
        move.l  d1,rp_acc
        swap    d1
        addi.w  #$a0,d1
        add.w   (a2)+,d1
        move.w  d1,d2
        move.w  d1,$96(a2)
        sub.w   d3,d2
        add.w   d3,d1
        swap    d3
        move.w  d3,d0
        eor.w   #1,d3
        swap    d3
        add.w   d0,d3
        subq.l  #2,a1                   ; keep a1 synced with -(a1)

        move.w  (a3)+,d0
        dbra    d7,.w40_tl
        clr.w   d7
.w40_z: move.b  d5,d7
        move.b  (a4),d5
        sub.b   d5,d7
        bne.s   .w40_n
        addi.w  #$2000,d6
        lea     -$10(a4),a4
        bra.s   .w40_z
.w40_n: neg.b   d7
        subq.w  #1,d7
.w40_tl:
        swap    d5
        swap    d6
        move.w  rp_hill_z(pc),d5
        add.w   (a1),d5
        andi.w  #$3ff,d5
        move.b  (a5,d5.w),d5
        sub.b   rp_hill_base(pc),d5
        ext.w   d5
        addi.w  #$80,d5
.w40_hd:
        move.l  d7,d4
        swap    d4
        lsl.w   #8,d4
        or.w    d4,d5
        move.w  d6,d4
        clr.w   d6
        move.b  (a0,d5.w),d6
        sub.w   d6,d4
        swap    d6
        swap    d5
        move.w  d4,$12e(a2)
        subq.w  #1,d4
        tst.w   d4
        bpl.s   .w40_dr
        neg.w   d4
        subq.w  #1,d4
.w40_sk:
        lea     8(a6),a6
        dbra    d4,.w40_sk
        lea     -8(a6),a6
        bra.s   .w40_nx
.w40_dr:
        movem.w d0-d2/d6,-(a6)
        dbra    d4,.w40_dr
.w40_nx:
        addq.b  #2,d6
        swap    d7
        dbra    d7,.w40_lp
        move.l  rp_acc(pc),$00d9d8
        jmp     $00b02c

        ; --- General loop (non-w40 widths, e.g. bridges/forks) ---
.gen_loop:
        moveq   #$4b,d7
.loop:
        swap    d7
        move.l  rp_acc(pc),d1
        add.l   rp_step(pc),d1
        move.l  d1,rp_acc
        swap    d1
        addi.w  #$a0,d1
        add.w   (a2)+,d1
        move.w  d1,d2
        move.w  d1,$96(a2)
        swap    d5
        swap    d7
        move.w  rp_base_h(pc),d0
        sub.w   d7,d0
        swap    d7
        move.w  -(a1),d5
        add.w   rp_zbase(pc),d5
        andi.w  #$3ff,d5
        addi.w  #$f7a4,d5
        moveq   #0,d3
        move.b  (a5,d5.w),d3
        mulu.w  d0,d3
        lsr.w   #4,d3
        sub.w   d3,d2
        addi.w  #$400,d5
        moveq   #0,d3
        move.b  (a5,d5.w),d3
        mulu.w  d0,d3
        lsr.w   #4,d3
        add.w   d3,d1
        swap    d5

        move.w  (a3)+,d0
        dbra    d7,.tail
        clr.w   d7
.zlp:   move.b  d5,d7
        move.b  (a4),d5
        sub.b   d5,d7
        bne.s   .zne
        addi.w  #$2000,d6
        lea     -$10(a4),a4
        bra.s   .zlp
.zne:   neg.b   d7
        subq.w  #1,d7
.tail:
        swap    d5
        swap    d6
        move.w  rp_hill_z(pc),d5
        add.w   (a1),d5
        andi.w  #$3ff,d5
        move.b  (a5,d5.w),d5
        sub.b   rp_hill_base(pc),d5
        ext.w   d5
        addi.w  #$80,d5
        move.l  d7,d4
        swap    d4
        lsl.w   #8,d4
        or.w    d4,d5
        move.w  d6,d4
        clr.w   d6
        move.b  (a0,d5.w),d6
        sub.w   d6,d4
        swap    d6
        swap    d5
        move.w  d4,$12e(a2)
        subq.w  #1,d4
        tst.w   d4
        bpl.s   .draw
        neg.w   d4
        subq.w  #1,d4
.skp:   lea     8(a6),a6
        dbra    d4,.skp
        lea     -8(a6),a6
        bra.s   .nxt
.draw:  movem.w d0-d2/d6,-(a6)
        dbra    d4,.draw
.nxt:   addq.b  #2,d6
        swap    d7
        dbra    d7,.loop
        move.l  rp_acc(pc),$00d9d8
        jmp     $00b02c

rp_base_h:  dc.w 0
rp_d0_start: dc.w 0
rp_hw:      dc.w 0
rp_hw_par:  dc.w 0
rp_zbase:   dc.w 0
rp_hill_z:  dc.w 0
rp_step:    dc.l 0
rp_acc:     dc.l 0

; ---------------------------------------------------------------------------
; 5. Triple-buffer flip (replaces $29d8)
; ---------------------------------------------------------------------------
tb_flip:
        btst    #1,cfg_flags+1(pc)
        beq.w   .double_orig
        tst.w   tb_in_game
        beq.w   .double_orig

        tst.b   d0
        beq.s   .no_wait_d0
.wl:    cmp.b   $0021a1,d0
        bhi.s   .wl
.no_wait_d0:
        clr.b   $0021a1

        tst.w   tb_init_done
        bne.s   .tb_ready
        movem.l d0-d1/a0-a1,-(a7)
        move.l  $0018ee,a0
        lea     BUF2,a1
        move.w  #(32000/16)-1,d1
.cp:    move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        dbra    d1,.cp
        ; Invalidate HUD digit caches & sky dirty-Y on BUF2 init/re-init
        lea     HUD_CACHE_BUF,a0
        moveq   #11,d1
.tbihc: move.l  #-1,(a0)+
        dbra    d1,.tbihc
        bsr.w   reset_sky_state
        movem.l (a7)+,d0-d1/a0-a1
        move.w  #1,tb_init_done
        move.l  $0018f2,d0
        cmp.l   #BUF0,d0
        beq.s   .i0
        move.w  #1,tb_idx
        bra.s   .tb_ready
.i0:    clr.w   tb_idx

.tb_ready:
        move.w  tb_last_q_vbl(pc),d0
.vwait: cmp.w   $002196,d0
        beq.s   .vwait
        move.w  $002196,tb_last_q_vbl

        move.l  $0018f2,d0
        move.l  d0,tb_last_buf
        lsr.l   #8,d0
        move.b  d0,$ffff8203.w
        lsr.l   #8,d0
        move.b  d0,$ffff8201.w

        move.w  tb_idx(pc),d0
        addq.w  #1,d0
        cmp.w   #3,d0
        bcs.s   .ok
        moveq   #0,d0
.ok:    move.w  d0,tb_idx
        add.w   d0,d0
        add.w   d0,d0
        lea     buf_ring(pc),a0
        move.l  $0018f2,$0018ee
        move.l  (a0,d0.w),$0018f2
        rts

.double_orig:
.dw:    cmp.b   $0021a1,d0
        bhi.s   .dw
        clr.b   $0021a1
        cmp.l   #BUF2,$0018ee
        bne.s   .chk_f2
        move.l  #BUF0,$0018ee
.chk_f2:
        cmp.l   #BUF2,$0018f2
        bne.s   .do_dbl
        move.l  #BUF1,$0018f2
.do_dbl:
        move.b  $ffff8201.w,d0
        cmp.b   #$02,d0
        beq.s   .dbl_flip
        move.b  #$02,$ffff8201.w
        move.b  #$00,$ffff8203.w
.dbl_flip:
        move.b  $ffff8203.w,d0
        eori.b  #$80,d0
        move.b  d0,$ffff8203.w
.ds:    cmp.b   $ffff8207.w,d0
        bne.s   .ds
        move.l  $0018ee,d0
        move.l  $0018f2,$0018ee
        move.l  d0,$0018f2
        rts

; ---------------------------------------------------------------------------
; 6. Decoupled fixed-timestep flip hook (called from $1870)
; ---------------------------------------------------------------------------
decouple_flip:
        btst    #2,cfg_flags+1(pc)
        beq.w   .fixed_cap

        move.w  $002196,d1
        tst.w   dec_valid
        bne.s   .have_last
        move.w  d1,dec_last_vbl
        clr.w   dec_acc
        clr.w   dec_skips
        move.w  #1,dec_valid
        moveq   #0,d0
        move.w  #1,tb_in_game
        bsr.w   tb_flip
        clr.w   tb_in_game
        sf.b    $0018fa
        jmp     $0015c2

.have_last:
        move.w  d1,d2
        sub.w   dec_last_vbl(pc),d2
        move.w  d1,dec_last_vbl
        cmp.w   #12,d2
        ble.s   .no_clamp
        moveq   #0,d2
        clr.w   dec_acc
        clr.w   dec_skips
        clr.w   tb_init_done
.no_clamp:
        move.w  cfg_tick_vbls(pc),d3
        add.w   dec_acc(pc),d2
        sub.w   d3,d2

        tst.w   d2
        bpl.s   .not_ahead
        neg.w   d2
        add.w   d1,d2
.aw:    move.w  d2,d0
        sub.w   $002196,d0
        bgt.s   .aw
        move.w  $002196,dec_last_vbl
        moveq   #0,d2
.not_ahead:
        tst.b   $0018fa
        bne.s   .no_flip
        moveq   #0,d0
        move.w  #1,tb_in_game
        bsr.w   tb_flip
        clr.w   tb_in_game
.no_flip:
        cmp.w   d3,d2
        blt.s   .render_next
        cmp.w   #2,dec_skips
        bge.s   .cap_acc
        addq.w  #1,dec_skips
        move.w  d2,dec_acc
        st.b    $0018fa
        jmp     $0015c2
.cap_acc:
        move.w  d3,d2
        subq.w  #1,d2
.render_next:
        clr.w   dec_skips
        move.w  d2,dec_acc
        sf.b    $0018fa
        jmp     $0015c2

.fixed_cap:
        moveq   #3,d0
        bsr.w   tb_flip
        sf.b    $0018fa
        jmp     $0015c2

; ---------------------------------------------------------------------------
; 7. Unified STE Blitter sprite drawer (1w/2w/3w/4w x 3 plane variants)
;    + direct-mapped mask/planar caches ($0ac000/$0ad800)
;    + Cityscape Blitter copy ($c75a) + dirty-height sky clear ($cc68)
; ---------------------------------------------------------------------------
BLT_SRC_XINC    equ $ffff8a20
BLT_SRC_YINC    equ $ffff8a22
BLT_SRC_ADDR    equ $ffff8a24
BLT_ENDMASK1    equ $ffff8a28
BLT_ENDMASK2    equ $ffff8a2a
BLT_ENDMASK3    equ $ffff8a2c
BLT_DST_XINC    equ $ffff8a2e
BLT_DST_YINC    equ $ffff8a30
BLT_DST_ADDR    equ $ffff8a32
BLT_XCOUNT      equ $ffff8a36
BLT_YCOUNT      equ $ffff8a38
BLT_HOP         equ $ffff8a3a
BLT_OP          equ $ffff8a3b
BLT_CTRL        equ $ffff8a3c
BLT_SKEW        equ $ffff8a3d

spr_1w_v0:  moveq   #0,d2
            bra.w   spr_blt_common
spr_1w_v1:  moveq   #1,d2
            bra.w   spr_blt_common
spr_1w_v2:  moveq   #2,d2
            bra.w   spr_blt_common
spr_2w_v0:  moveq   #3,d2
            bra.w   spr_blt_common
spr_2w_v1:  moveq   #4,d2
            bra.w   spr_blt_common
spr_2w_v2:  moveq   #5,d2
            bra.w   spr_blt_common
spr_3w_v0:  moveq   #6,d2
            bra.w   spr_blt_common
spr_3w_v1:  moveq   #7,d2
            bra.w   spr_blt_common
spr_3w_v2:  moveq   #8,d2
            bra.w   spr_blt_common
spr_4w_v0:  moveq   #9,d2
            bra.w   spr_blt_common
spr_4w_v1:  moveq   #10,d2
            bra.w   spr_blt_common
spr_4w_v2:  moveq   #11,d2

; Inputs: d0=x, d4=src_off, d5=y, d7=rows-1, a4=spr_ptr_ptr, a5=backbuf, a6=obj, d2=idx
; Preserves: a0, a5, a6; advances a4+4 and returns d7=-1 when drawn.
spr_blt_common:
        ; Fast fallback check BEFORE touching d0/d4/d5/d7!
        btst    #2,cfg_flags2+1(pc)
        beq.w   .spr_cpu_fb
        tst.b   has_blitter
        beq.w   .spr_cpu_fb
        tst.w   d5
        bmi.w   .spr_cpu_fb
        ; Lookup W (1..4) and V (0..2) from d2
        add.w   d2,d2
        lea     spr_meta_tbl(pc),a1
        move.w  (a1,d2.w),d3            ; hi = W, lo = V
        move.w  d3,d1
        lsr.w   #8,d1                   ; d1 = W (1..4)
        move.w  d1,spr_w
        andi.w  #$ff,d3
        move.w  d3,spr_v

        ; Bounds check (same as original entry: x <= -16*W or d7 < 0 -> rts)
        move.w  d1,d6
        lsl.w   #4,d6                   ; 16*W
        neg.w   d6
        cmp.w   d6,d0
        ble.w   .spr_ret_only
        tst.w   d7
        bmi.w   .spr_ret_only
        cmp.w   #320,d0
        bge.w   .spr_ret_only

        ; Inline dirty sky min-Y tracking using a5 directly
        cmp.w   #80,d5
        bge.s   .no_sky_y
        moveq   #0,d6
        cmpa.l  #BUF0,a5
        beq.s   .sgb
        moveq   #2,d6
        cmpa.l  #BUF1,a5
        beq.s   .sgb
        moveq   #4,d6
.sgb:   lea     SKY_STATE_BUF+6,a1
        cmp.w   (a1,d6.w),d5
        bge.s   .no_sky_y
        move.w  d5,(a1,d6.w)
.no_sky_y:
        ; Save a0 only (all other caller-clobberable regs free!)
        move.l  a0,-(a7)

        ; Compute horizontal clip + Blitter skew/masks/counts ONCE for sprite
        moveq   #15,d6
        and.w   d0,d6                   ; d6 = skew (0..15)
        asr.w   #4,d0                   ; d0 = dst_w0 (signed word column)
        move.w  d1,d2                   ; out_w = W
        tst.w   d6
        beq.s   .hc_noskew_ow
        addq.w  #1,d2                   ; out_w = W + 1
.hc_noskew_ow:
        ; vis_l = max(0, dst_w0), vis_r = min(19, dst_w0 + out_w - 1)
        move.w  d0,d3
        add.w   d2,d3
        subq.w  #1,d3                   ; d3 = raw_r
        moveq   #0,d2                   ; d2 = L_clip flag (0 or 1)
        tst.w   d0
        bpl.s   .hc_vl_ok
        move.w  d0,d2
        neg.w   d2                      ; d2 = skip_l (> 0)
        moveq   #0,d0                   ; d0 = vis_l = 0
.hc_vl_ok:
        moveq   #0,d1                   ; d1.b = R_clip flag (hi byte = 0)
        cmp.w   #19,d3
        ble.s   .hc_vr_ok
        moveq   #1,d1                   ; R_clip = 1
        moveq   #19,d3                  ; d3 = vis_r = 19
.hc_vr_ok:
        sub.w   d0,d3
        addq.w  #1,d3                   ; d3 = x_count
        ble.w   .spr_pop_ret

        ; dst a3 = a5 + y*160 + vis_l*8; save rem_rows = d7+1
        addq.w  #1,d7
        move.w  d7,spr_rem
        lsl.w   #3,d0                   ; vis_l * 8
        move.w  d5,d7
        add.w   d7,d7
        add.w   d7,d7
        add.w   d5,d7
        lsl.w   #5,d7                   ; y * 160
        add.w   d7,d0
        lea     (a5,d0.w),a3            ; dst plane 0
        movea.l (a4),a2
        adda.w  d4,a2                   ; src sprite ptr

        ; Program chunk-invariant Blitter regs ONCE per sprite
        move.b  #2,BLT_HOP.w
        move.w  #2,BLT_SRC_XINC.w
        move.w  #8,BLT_DST_XINC.w
        move.w  #$ffff,d0
        move.w  d0,BLT_ENDMASK2.w
        move.w  d3,BLT_XCOUNT.w
        move.w  d3,d7
        subq.w  #1,d7
        lsl.w   #3,d7
        move.w  #160,d4
        sub.w   d7,d4
        move.w  d4,BLT_DST_YINC.w

        ; Compute skew_reg(d5), em1, em3, src_x_off(d4), steps(d7)
        ; Current: d1=R_clip, d2=skip_l, d3=x_count, d6=skew
        tst.w   d6
        bne.s   .hc_skew
        move.w  d0,BLT_ENDMASK1.w       ; $ffff
        move.w  d0,BLT_ENDMASK3.w       ; $ffff
        moveq   #0,d5                   ; skew_reg = 0
        move.w  d2,d4
        add.w   d4,d4                   ; src_x_off = skip_l * 2
        move.w  d3,d7
        subq.w  #1,d7                   ; steps = x_count - 1
        bra.s   .hc_done
.hc_skew:
        lsr.w   d6,d0                   ; d0 = m1 = $ffff >> skew
        cmp.w   #1,d3
        bne.s   .hc_multi
        ; x_count == 1
        move.w  #$ffff,BLT_ENDMASK3.w
        tst.w   d2
        bne.s   .hc_1l
        move.w  d0,BLT_ENDMASK1.w       ; !L_clip: em1=m1, FXSR=0, src_off=0, steps=0
        move.w  d6,d5
        moveq   #0,d4
        moveq   #0,d7
        bra.s   .hc_done
.hc_1l: not.w   d0                      ; L_clip: em1=m3, FXSR=1, src_off=(W-1)*2, steps=1
        move.w  d0,BLT_ENDMASK1.w
        move.w  d6,d5
        ori.w   #$80,d5
        move.w  spr_w(pc),d4
        subq.w  #1,d4
        add.w   d4,d4
        moveq   #1,d7
        bra.s   .hc_done
.hc_multi:
        move.w  d6,d5                   ; skew_reg = skew
        move.w  d3,d7
        subq.w  #1,d7                   ; steps = x_count - 1
        tst.w   d2
        beq.s   .hc_ml0
        move.w  #$ffff,BLT_ENDMASK1.w   ; L_clip
        ori.w   #$80,d5                 ; FXSR
        move.w  d2,d4
        subq.w  #1,d4
        add.w   d4,d4                   ; src_x_off = (skip_l - 1) * 2
        addq.w  #1,d7                   ; steps += 1
        bra.s   .hc_mr
.hc_ml0:
        move.w  d0,BLT_ENDMASK1.w       ; !L_clip: em1=m1
        moveq   #0,d4                   ; src_x_off = 0
.hc_mr: not.w   d0                      ; d0 = m3
        tst.w   d1
        beq.s   .hc_mr0
        move.w  #$ffff,BLT_ENDMASK3.w   ; R_clip: NFSR=0
        bra.s   .hc_done
.hc_mr0:
        move.w  d0,BLT_ENDMASK3.w       ; !R_clip: em3=m3, NFSR=1, steps -= 1
        ori.w   #$40,d5
        subq.w  #1,d7
.hc_done:
        move.b  d5,BLT_SKEW.w
        move.w  d4,spr_src_xoff
        add.w   d7,d7                   ; 2 * steps
        move.w  d7,spr_steps2
        move.w  spr_w(pc),d4
        add.w   d4,d4
        sub.w   d7,d4
        move.w  d4,spr_mask_syi         ; W*2 - 2*steps

        ; --- Chunk loop (max 62 rows per chunk -> <= 0.31 ms HOG, fits caches!) ---
.chunk_lp:
        move.l  a2,spr_chunk_a2
        move.w  spr_rem(pc),d6
        cmp.w   #62,d6
        ble.s   .ch_ok
        moveq   #62,d6
.ch_ok: move.w  d6,spr_cnt
        move.w  d6,d7
        subq.w  #1,d7                   ; d7 = c_m1 (0..61)
        move.w  spr_w(pc),d4
        cmp.w   #3,d4
        bge.w   .spr_w34

        ; --- W = 1 or 2: 16 x 256 B direct-mapped mask cache ($0ac000) ---
        move.l  a2,d0
        move.l  d0,d1
        lsr.l   #4,d0
        lsr.l   #8,d1
        lsr.l   #2,d1
        eor.w   d1,d0
        andi.w  #15,d0
        lsl.w   #8,d0                   ; d0 = slot * 256 (no mulu!)
        lea     BLT_CACHE1,a1
        adda.w  d0,a1
        cmp.l   (a1),a2
        bne.s   .c1_miss
        cmp.w   4(a1),d7
        beq.s   .c1_hit
.c1_miss:
        move.l  a2,(a1)
        move.w  d7,4(a1)
        move.l  a1,spr_mask
        lea     8(a1),a0
        movea.l a2,a1
        move.w  d7,d5
        cmp.w   #1,d4
        bne.s   .c1_mk2
.c1_mk1:
        move.w  (a1)+,d0
        or.w    (a1)+,d0
        or.w    (a1)+,d0
        move.w  d0,(a0)+
        dbra    d5,.c1_mk1
        bra.s   .c1_mkd
.c1_mk2:
        move.l  (a1)+,d0
        or.l    (a1)+,d0
        or.l    (a1)+,d0
        move.l  d0,(a0)+
        dbra    d5,.c1_mk2
.c1_mkd:
        movea.l spr_mask(pc),a1
.c1_hit:
        addq.l  #8,a1
        move.w  spr_src_xoff(pc),d0
        adda.w  d0,a1                   ; mask_ptr = slot+8+src_x_off
        adda.w  d0,a2                   ; pA = src+src_x_off
        move.l  a2,spr_pa
        cmp.w   #1,d4
        bne.s   .c1_p2
        lea     2(a2),a0
        move.l  a0,spr_pb
        lea     4(a2),a0
        move.l  a0,spr_pc
        moveq   #6,d0
        bra.s   .c1_syi
.c1_p2: lea     4(a2),a0
        move.l  a0,spr_pb
        lea     8(a2),a0
        move.l  a0,spr_pc
        moveq   #12,d0
.c1_syi:
        sub.w   spr_steps2(pc),d0
        move.w  d0,spr_plane_syi
        bra.w   .do_blt_common

        ; --- W = 3 or 4: 4 x 2048 B direct-mapped unpacked cache ($0ad000) ---
.spr_w34:
        move.l  a2,d0
        move.l  d0,d1
        lsr.l   #5,d0
        lsr.l   #8,d1
        lsr.l   #1,d1
        eor.w   d1,d0
        andi.w  #3,d0
        lsl.w   #8,d0
        lsl.w   #3,d0                   ; d0 = slot * 2048 (no mulu!)
        lea     BLT_CACHE2,a1
        adda.w  d0,a1
        ; plane_sz = cnt * W * 2
        move.w  d6,d5
        mulu.w  d4,d5
        add.w   d5,d5
        cmp.l   (a1),a2
        bne.s   .c2_miss
        cmp.w   4(a1),d7
        beq.w   .c2_hit
.c2_miss:
        move.l  a2,(a1)
        move.w  d7,4(a1)
        move.w  d4,6(a1)
        lea     8(a1),a0                ; mask base
        move.l  a0,spr_mask
        adda.w  d5,a0
        move.l  a0,spr_pa
        adda.w  d5,a0
        move.l  a0,spr_pb
        adda.w  d5,a0
        move.l  a0,spr_pc
        movea.l a2,a0
        movea.l spr_mask(pc),a1
        movea.l spr_pa(pc),a2
        move.l  spr_pc(pc),-(a7)
        move.l  spr_pb(pc),-(a7)
        move.l  a3,-(a7)
        move.w  d5,spr_planesz
        move.w  d7,d5
        cmp.w   #3,d4
        bne.s   .c2_u4
.c2_u3:
        move.l  (a0)+,d0
        move.l  (a0)+,d1
        move.l  (a0)+,d2
        move.l  d0,(a2)+
        move.l  d0,d3
        or.l    d1,d3
        or.l    d2,d3
        move.l  d3,(a1)+
        movea.l 4(a7),a3
        move.l  d1,(a3)+
        move.l  a3,4(a7)
        movea.l 8(a7),a3
        move.l  d2,(a3)+
        move.l  a3,8(a7)
        move.w  (a0)+,d0
        move.w  (a0)+,d1
        move.w  (a0)+,d2
        move.w  d0,(a2)+
        or.w    d1,d0
        or.w    d2,d0
        move.w  d0,(a1)+
        movea.l 4(a7),a3
        move.w  d1,(a3)+
        move.l  a3,4(a7)
        movea.l 8(a7),a3
        move.w  d2,(a3)+
        move.l  a3,8(a7)
        dbra    d5,.c2_u3
        bra.s   .c2_udone
.c2_u4:
        move.l  (a0)+,d0
        move.l  (a0)+,d1
        move.l  (a0)+,d2
        move.l  d0,(a2)+
        move.l  d0,d3
        or.l    d1,d3
        or.l    d2,d3
        move.l  d3,(a1)+
        movea.l 4(a7),a3
        move.l  d1,(a3)+
        move.l  a3,4(a7)
        movea.l 8(a7),a3
        move.l  d2,(a3)+
        move.l  a3,8(a7)
        moveq   #1,d4
.c2_u4w:
        move.w  (a0)+,d0
        move.w  (a0)+,d1
        move.w  (a0)+,d2
        move.w  d0,(a2)+
        or.w    d1,d0
        or.w    d2,d0
        move.w  d0,(a1)+
        movea.l 4(a7),a3
        move.w  d1,(a3)+
        move.l  a3,4(a7)
        movea.l 8(a7),a3
        move.w  d2,(a3)+
        move.l  a3,8(a7)
        dbra    d4,.c2_u4w
        dbra    d5,.c2_u4
.c2_udone:
        movea.l (a7)+,a3
        addq.l  #8,a7
        movea.l spr_mask(pc),a1
        moveq   #0,d0
        move.w  spr_src_xoff(pc),d0
        adda.w  d0,a1
        add.l   d0,spr_pa
        add.l   d0,spr_pb
        add.l   d0,spr_pc
        move.w  spr_mask_syi(pc),spr_plane_syi
        bra.s   .do_blt_common
.c2_hit:
        addq.l  #8,a1
        move.w  spr_src_xoff(pc),d0
        adda.w  d0,a1                   ; mask_ptr
        lea     (a1,d5.w),a0
        move.l  a0,spr_pa
        adda.w  d5,a0
        move.l  a0,spr_pb
        adda.w  d5,a0
        move.l  a0,spr_pc
        move.w  spr_mask_syi(pc),spr_plane_syi

.do_blt_common:
        move.w  spr_cnt(pc),d7          ; y_count = cnt (1..62)
        ; 4 mask clear passes (OP=4, dst += 2 each pass, then -6)
        move.b  #4,BLT_OP.w
        move.w  spr_mask_syi(pc),BLT_SRC_YINC.w
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  d7,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  d7,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  d7,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  d7,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        subq.l  #6,a3

        ; 3 plane OR passes (OP=7)
        move.b  #7,BLT_OP.w
        move.w  spr_plane_syi(pc),BLT_SRC_YINC.w
        move.w  spr_v(pc),d0
        move.l  spr_pa(pc),BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  d7,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w

        move.l  spr_pb(pc),BLT_SRC_ADDR.w
        cmp.w   #2,d0
        beq.s   .pb_4
        lea     2(a3),a0
        bra.s   .pb_go
.pb_4:  lea     4(a3),a0
.pb_go: move.l  a0,BLT_DST_ADDR.w
        move.w  d7,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w

        move.l  spr_pc(pc),BLT_SRC_ADDR.w
        tst.w   d0
        bne.s   .pc_6
        lea     4(a3),a0
        bra.s   .pc_go
.pc_6:  lea     6(a3),a0
.pc_go: move.l  a0,BLT_DST_ADDR.w
        move.w  d7,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w

        ; More chunks if tall sprite (>62 rows)?
        move.w  spr_rem(pc),d0
        sub.w   d7,d0
        ble.s   .spr_done
        move.w  d0,spr_rem
        movea.l spr_chunk_a2(pc),a2
        move.w  spr_w(pc),d0
        move.w  d0,d1
        add.w   d0,d0
        add.w   d1,d0
        add.w   d0,d0                   ; row_stride = W * 6
        mulu.w  d7,d0
        adda.w  d0,a2
        mulu.w  #160,d7
        adda.w  d7,a3
        bra.w   .chunk_lp

.spr_done:
        movea.l (a7)+,a0
        addq.l  #4,a4
        moveq   #-1,d7
        rts

.spr_cpu_fb:
        add.w   d2,d2
        add.w   d2,d2
        lea     spr_fb_tbl(pc),a1
        movea.l (a1,d2.w),a1
        jmp     (a1)
.spr_ret_only:
        rts
.spr_pop_ret:
        movea.l (a7)+,a0
        rts

spr_meta_tbl:
        dc.w    $0100,$0101,$0102,$0200,$0201,$0202
        dc.w    $0300,$0301,$0302,$0400,$0401,$0402
spr_fb_tbl:
        dc.l    $005b80,$005be2,$005c54,$005cc6,$005d5a,$005e08
        dc.l    $005eb6,$005f72,$006056,$00613a,$006228,$006348
spr_w:        dc.w 0
spr_v:        dc.w 0
spr_rem:      dc.w 0
spr_cnt:      dc.w 0
spr_src_xoff: dc.w 0
spr_steps2:   dc.w 0
spr_mask_syi: dc.w 0
spr_plane_syi: dc.w 0
spr_planesz:  dc.w 0
spr_chunk_a2: dc.l 0
spr_mask:     dc.l 0
spr_pa:       dc.l 0
spr_pb:       dc.l 0
spr_pc:       dc.l 0

; ---------------------------------------------------------------------------
; 7B. Cityscape STE Blitter copy ($c75a) + dirty-height sky clear ($cc68)
; ---------------------------------------------------------------------------
reset_sky_state:
        lea     SKY_STATE_BUF,a0
        move.w  #20,(a0)+
        move.w  #20,(a0)+
        move.w  #20,(a0)+
        move.w  #200,(a0)+
        move.w  #200,(a0)+
        move.w  #200,(a0)+
        rts

sky_get_buf:
        ; Returns d1 = 0, 2, or 4 matching current backbuffer ($18f2)
        moveq   #0,d1
        cmpi.l  #BUF0,$0018f2
        beq.s   .sgb_ok
        moveq   #2,d1
        cmpi.l  #BUF1,$0018f2
        beq.s   .sgb_ok
        moveq   #4,d1
.sgb_ok:
        rts

hud_reset_sky:
        subq.b  #1,$010c23
        movem.l d0/a0,-(a7)
        bsr.s   reset_sky_state
        movem.l (a7)+,d0/a0
        jmp     $007fa2

city_blt:
        lea     $00c770,a1
        movea.l (a1,d6.w),a1
        adda.w  d0,a1
        btst    #3,cfg_flags2+1(pc)
        beq.w   .cb_orig
        tst.b   has_blitter
        beq.w   .cb_orig
        ; off = d1 >> 1 (0..152 bytes, multiple of 8), rows = d7 + 1
        lsr.w   #1,d1
        move.w  d1,d6                   ; d6 = off (bytes)
        addq.w  #1,d7                   ; d7 = total rows
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w             ; pure copy (S)
        move.w  #2,BLT_SRC_XINC.w
        move.w  #2,BLT_DST_XINC.w
        move.w  #$ffff,d0
        move.w  d0,BLT_ENDMASK1.w
        move.w  d0,BLT_ENDMASK2.w
        move.w  d0,BLT_ENDMASK3.w
        clr.b   BLT_SKEW.w
        lea     (a1,d6.w),a2            ; left segment src = a1 + off
        move.w  #160,d2
        sub.w   d6,d2                   ; left_bytes = 160 - off
        move.w  d2,d3
        lsr.w   #1,d3                   ; W_L = left_bytes / 2
        move.w  d6,d4
        lsr.w   #1,d4                   ; W_R = off / 2
        ; Chunk into <= 6 rows per HOG burst (<= 0.48 ms max!)
.cb_chunk:
        move.w  d7,d5
        cmp.w   #6,d5
        ble.s   .cb_cnt_ok
        moveq   #6,d5
.cb_cnt_ok:
        ; Left segment: src=a2, dst=a0-160, x_count=W_L
        move.w  d3,BLT_XCOUNT.w
        move.w  d3,d0
        subq.w  #1,d0
        add.w   d0,d0
        move.w  #160,d1
        sub.w   d0,d1
        move.w  d1,BLT_SRC_YINC.w
        move.w  #-160,d1
        sub.w   d0,d1
        move.w  d1,BLT_DST_YINC.w
        move.l  a2,BLT_SRC_ADDR.w
        lea     -160(a0),a3
        move.l  a3,BLT_DST_ADDR.w
        move.w  d5,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        ; Right segment (if off > 0): src=a1, dst=a0-off, x_count=W_R
        tst.w   d4
        beq.s   .cb_adv
        move.w  d4,BLT_XCOUNT.w
        move.w  d4,d0
        subq.w  #1,d0
        add.w   d0,d0
        move.w  #160,d1
        sub.w   d0,d1
        move.w  d1,BLT_SRC_YINC.w
        move.w  #-160,d1
        sub.w   d0,d1
        move.w  d1,BLT_DST_YINC.w
        move.l  a1,BLT_SRC_ADDR.w
        movea.l a0,a3
        suba.w  d6,a3
        move.l  a3,BLT_DST_ADDR.w
        move.w  d5,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
.cb_adv:
        move.w  d5,d0
        mulu.w  #160,d0
        adda.w  d0,a1
        adda.w  d0,a2
        suba.w  d0,a0
        sub.w   d5,d7
        bgt.w   .cb_chunk
        ; Load sky color 9 ($ffff0000, $0000ffff) into d0-d6/a3-a5 (matches $cc68 exit)
        move.l  #$ffff0000,d0
        move.l  #$0000ffff,d1
        move.l  d0,d2
        move.l  d1,d3
        move.l  d0,d4
        move.l  d1,d5
        move.l  d0,d6
        movea.l d1,a3
        movea.l d0,a4
        movea.l d1,a5
        moveq   #-1,d7
        jmp     $00cc68
.cb_orig:
        movea.l a1,a2
        lsr.w   #1,d1
        adda.w  d1,a2
        lsr.w   #1,d1
        jmp     $00c768

sky_clear_dirty:
        move.w  d7,-(a7)
        move.w  $0021ae,d7              ; bottom row of sky (top of cityscape - 1)
        btst    #3,cfg_flags2+1(pc)
        beq.s   .sc_full
        bsr.w   sky_get_buf             ; d1 = 0, 2, or 4
        lea     SKY_STATE_BUF,a1
        move.w  (a1,d1.w),d2            ; prev dirty top Y (>= 20)
        move.w  d7,d3                   ; new dirty top = min(d7, buf_spr_min_y)
        cmp.w   6(a1,d1.w),d3
        ble.s   .sc_m
        move.w  6(a1,d1.w),d3
.sc_m:  cmp.w   #20,d3
        bge.s   .sc_c
        moveq   #20,d3
.sc_c:  move.w  d3,(a1,d1.w)            ; save sky_dirty_top[buf]
        move.w  #200,6(a1,d1.w)         ; reset buf_spr_min_y[buf]
        ; Compute rows-1 BEFORE restoring d1/d2/d3 to sky color 9!
        sub.w   d2,d7                   ; rows-1 = cur_sky_bot - prev_dirty_top
        bmi.s   .sc_done
        move.l  #$0000ffff,d1
        move.l  d0,d2
        move.l  d1,d3
        bra.s   .sc_lp
.sc_full:
        subi.w  #20,d7
        bmi.s   .sc_done
.sc_lp:
        movem.l d0-d6/a3-a5,-(a0)
        movem.l d0-d6/a3-a5,-(a0)
        movem.l d0-d6/a3-a5,-(a0)
        movem.l d0-d6/a3-a5,-(a0)
        dbra    d7,.sc_lp
.sc_done:
        move.w  (a7)+,d7
        jmp     $00cc8c

; ===========================================================================
; MILESTONE 2: HUD yellow/TIME, digit-diff, STAGE/turbo stamps, car+shd, Z-sort
; All guarded by cfg_flags2 bit 1 ($0002) for instant 0-diff A/B testing!
; ===========================================================================

stg_cached_num: dc.w    -1
turbo_valid:    dc.b    0
car_xor_state:  dc.b    0
turbo_key:      dc.l    0               ; packed (x/y/h/frame) check for $3f4c
car_slot_tags:  dc.l    0,0,0,0         ; 4-slot tag: (frame<<24)|(xor<<16)|sample_w
turbo_planes:   dc.b    0,0,0           ; bitmask of nonzero planes for 1/2/3 icons
pad_m2:         dc.b    0

; ---------------------------------------------------------------------------
; M2-1. Fast TIME 22-row x 16-bit plotter (hooked at $0079f8)
; ---------------------------------------------------------------------------
time_fast:
        moveq   #$15,d7
        btst    #1,cfg_flags2+1(pc)
        beq.s   .slow
        cmp.w   #1,d3
        bne.s   .slow
        cmp.w   #5,d2
        bne.s   .slow
        cmp.w   #9,d4
        beq.s   .y9
        cmp.w   #1,d4
        bne.s   .slow
        ; (d4=1, d2=5, d3=1): p0=$ffff, p1=0, p2=d5, p3=0
.y1l:   move.w  (a3)+,d5
        addq.l  #2,a3
        move.w  #$ffff,(a2)+
        clr.w   (a2)+
        move.w  d5,(a2)+
        clr.w   (a2)+
        lea     $98(a2),a2
        dbra    d7,.y1l
        jmp     $007a8e
.y9:    ; (d4=9, d2=5, d3=1): p0=$ffff, p1=0, p2=d5, p3=~(d5|d6)
.y9l:   move.w  (a3)+,d5
        move.w  (a3)+,d6
        move.w  #$ffff,(a2)+
        clr.w   (a2)+
        move.w  d5,(a2)+
        or.w    d5,d6
        not.w   d6
        move.w  d6,(a2)+
        lea     $98(a2),a2
        dbra    d7,.y9l
        jmp     $007a8e
.slow:
        move.w  d1,-(a7)                ; 6(a7)
        move.w  d2,-(a7)                ; 4(a7) = fg1
        move.w  d3,-(a7)                ; 2(a7) = fg2
        move.w  d4,-(a7)                ; 0(a7) = bg
.tfl:   move.w  (a3)+,d5
        move.w  (a3)+,d6
        moveq   #0,d0
.tfp:   move.w  (a7),d1
        btst    d0,d1
        seq.b   d2
        ext.w   d2
        or.w    d5,d2
        or.w    d6,d2
        not.w   d2
        move.w  4(a7),d1
        btst    d0,d1
        beq.s   .tfa
        or.w    d5,d2
.tfa:   move.w  2(a7),d1
        btst    d0,d1
        beq.s   .tfb
        or.w    d6,d2
.tfb:   move.w  d2,(a2)+
        addq.w  #1,d0
        cmp.w   #4,d0
        bcs.s   .tfp
        lea     $98(a2),a2
        dbra    d7,.tfl
        move.w  (a7)+,d4
        move.w  (a7)+,d3
        move.w  (a7)+,d2
        move.w  (a7)+,d1
        jmp     $007a8e

; ---------------------------------------------------------------------------
; M2-2. Per-buffer digit-diffing for SCORE ($7e0c), DIST ($7eea), SPEED ($7f20)
; ---------------------------------------------------------------------------
hud_get_buf:
        ; Returns a1 = HUD_CACHE_BUF + buf_idx*16 (buf_idx from a5)
        lea     HUD_CACHE_BUF,a1
        cmpa.l  #BUF0,a5
        beq.s   .hgb_ok
        lea     16(a1),a1
        cmpa.l  #BUF1,a5
        beq.s   .hgb_ok
        lea     16(a1),a1
.hgb_ok:
        cmp.w   8(a1),d4
        beq.s   .hgb_ret
        move.w  d4,8(a1)
        clr.b   10(a1)
        clr.b   11(a1)
        clr.b   12(a1)
.hgb_ret:
        rts

; Helper: advance a2 by 1 char column (matches $75d8/$7832 exit)
hud_adv_a2:
        move.l  a2,d0
        addq.l  #7,d0
        andi.w  #$fff9,d0
        movea.l d0,a2
        rts

; Shared nibble-diffed BCD drawer
;   a0 = new BCD ptr, a1 = cached BCD ptr, a2 = screen ptr,
;   d1 = (digits-1), d2/d3/d4 = colors, a4 = glyph plotter ($75ba or $7814)
;   NOTE: d6 tracks leading-zero suppression (new_nz in lo byte, old_nz in hi byte)
hud_diff_draw:
        move.l  d5,-(a7)
        move.l  d6,-(a7)
        move.l  a3,-(a7)
        moveq   #0,d6                   ; lo=new_nz, hi=old_nz
        moveq   #0,d0
        move.w  d1,d5
.pair:
        moveq   #0,d0
        move.b  (a0)+,d0
        moveq   #0,d5
        move.b  (a1)+,d5
        move.w  d0,-(a7)                ; 2(a7) = new byte
        move.w  d5,-(a7)                ; 0(a7) = old byte
        ; Hi nibble
        lsr.w   #4,d0
        or.b    d0,d6                   ; new_nz |= hi
        lsr.w   #4,d5
        swap    d6
        or.b    d5,d6                   ; old_nz |= old_hi
        ; Compare rendered char (taking leading zero into account)
        tst.w   d1
        beq.s   .hd_hc
        swap    d6
        tst.b   d6
        bne.s   .hd_h1
        moveq   #$20,d0
        swap    d6
        bra.s   .hd_h2
.hd_h1: swap    d6
        addi.w  #$30,d0
.hd_h2: tst.b   d6
        bne.s   .hd_h3
        moveq   #$20,d5
        bra.s   .hd_h4
.hd_h3: addi.w  #$30,d5
.hd_h4: swap    d6
        cmp.w   d5,d0
        bne.s   .hd_hp
        bsr.s   hud_adv_a2
        bra.s   .hd_hd
.hd_hc: swap    d6
        addi.w  #$30,d0
        addi.w  #$30,d5
        cmp.w   d5,d0
        bne.s   .hd_hp
        bsr.s   hud_adv_a2
        bra.s   .hd_hd
.hd_hp:
        ; Note: for 16-row ($7814) leading zero is $2f, so convert $20->$2f!
        cmpa.l  #$007814,a4
        bne.s   .hd_hcall
        cmp.w   #$20,d0
        bne.s   .hd_hcall
        moveq   #$2f,d0
.hd_hcall:
        move.w  d6,-(a7)
        jsr     (a4)
        move.w  (a7)+,d6
.hd_hd:
        subq.w  #1,d1
        bmi.s   .hd_endpair
        ; Lo nibble
        move.w  2(a7),d0
        andi.w  #15,d0
        or.b    d0,d6
        move.w  (a7),d5
        andi.w  #15,d5
        swap    d6
        or.b    d5,d6
        tst.w   d1
        beq.s   .hd_lc
        swap    d6
        tst.b   d6
        bne.s   .hd_l1
        moveq   #$20,d0
        swap    d6
        bra.s   .hd_l2
.hd_l1: swap    d6
        addi.w  #$30,d0
.hd_l2: tst.b   d6
        bne.s   .hd_l3
        moveq   #$20,d5
        bra.s   .hd_l4
.hd_l3: addi.w  #$30,d5
.hd_l4: swap    d6
        cmp.w   d5,d0
        bne.s   .hd_lp
        bsr.w   hud_adv_a2
        bra.s   .hd_ld
.hd_lc: swap    d6
        addi.w  #$30,d0
        addi.w  #$30,d5
        cmp.w   d5,d0
        bne.s   .hd_lp
        bsr.w   hud_adv_a2
        bra.s   .hd_ld
.hd_lp:
        cmpa.l  #$007814,a4
        bne.s   .hd_lcall
        cmp.w   #$20,d0
        bne.s   .hd_lcall
        moveq   #$2f,d0
.hd_lcall:
        move.w  d6,-(a7)
        jsr     (a4)
        move.w  (a7)+,d6
.hd_ld:
        addq.l  #4,a7
        subq.w  #1,d1
        bpl.w   .pair
        bra.s   .hd_out
.hd_endpair:
        addq.l  #4,a7
.hd_out:
        movea.l (a7)+,a3
        move.l  (a7)+,d6
        move.l  (a7)+,d5
        rts

hud_score_diff:
        move.l  $008618,d0
        cmp.l   $00860a,d0
        beq.s   .sc_chk
        move.l  d0,$00860a
        move.b  #3,$008602
.sc_chk:
        move.b  $008602,d6
        beq.s   .sc_done
        subq.b  #1,$008602
        lea     $008618,a0
        lea     $a21(a5),a2
        moveq   #6,d1
        moveq   #$d,d2
        moveq   #1,d3
        btst    #1,cfg_flags2+1(pc)
        beq.s   .sc_orig
        bsr.w   hud_get_buf
        tst.b   10(a1)
        bne.s   .sc_diff
        jsr     $007590
        move.l  $008618,(a1)
        move.b  #1,10(a1)
        bra.s   .sc_done
.sc_diff:
        move.l  (a1),d0
        cmp.l   $008618,d0
        beq.s   .sc_done
        move.l  a4,-(a7)
        lea     $0075ba,a4
        bsr.w   hud_diff_draw
        movea.l (a7)+,a4
        move.l  $008618,-4(a1)          ; save updated score in cache slot!
        bra.s   .sc_done
.sc_orig:
        jsr     $007590
.sc_done:
        jmp     $007e42

hud_dist_diff:
        move.w  $008622,d0
        cmp.w   $008614,d0
        beq.s   .di_chk
        move.w  d0,$008614
        move.b  #3,$008605
.di_chk:
        move.b  $008605,d6
        beq.s   .di_done
        subq.b  #1,$008605
        lea     $008622,a0
        lea     $589(a5),a2
        moveq   #3,d1
        moveq   #$d,d2
        moveq   #1,d3
        btst    #1,cfg_flags2+1(pc)
        beq.s   .di_orig
        bsr.w   hud_get_buf
        addq.l  #4,a1
        tst.b   7(a1)
        bne.s   .di_diff
        jsr     $007590
        move.w  $008622,(a1)
        move.b  #1,7(a1)
        bra.s   .di_done
.di_diff:
        move.w  (a1),d0
        cmp.w   $008622,d0
        beq.s   .di_done
        move.l  a4,-(a7)
        lea     $0075ba,a4
        bsr.w   hud_diff_draw
        movea.l (a7)+,a4
        move.w  $008622,-2(a1)
        bra.s   .di_done
.di_orig:
        jsr     $007590
.di_done:
        jmp     $007f20

hud_speed_diff:
        move.w  $008624,d0
        cmp.w   $008616,d0
        beq.s   .sp_chk
        move.w  d0,$008616
        move.b  #3,$008606
.sp_chk:
        move.b  $008606,d6
        beq.s   .sp_done
        subq.b  #1,$008606
        lea     $008624,a0
        lea     $f79(a5),a2
        moveq   #2,d1
        moveq   #4,d2
        moveq   #1,d3
        btst    #1,cfg_flags2+1(pc)
        beq.s   .sp_orig
        bsr.w   hud_get_buf
        addq.l  #6,a1
        tst.b   6(a1)
        bne.s   .sp_diff
        jsr     $0077ea
        move.w  $008624,(a1)
        move.b  #1,6(a1)
        bra.s   .sp_done
.sp_diff:
        move.w  (a1),d0
        cmp.w   $008624,d0
        beq.s   .sp_done
        move.l  a4,-(a7)
        lea     $007814,a4
        bsr.w   hud_diff_draw
        movea.l (a7)+,a4
        move.w  $008624,-2(a1)
        bra.s   .sp_done
.sp_orig:
        jsr     $0077ea
.sp_done:
        jmp     $007f56

; ---------------------------------------------------------------------------
; M2-3. Pre-baked "STAGE <N>" transparent stamp (hooked at $007f56)
;       Planar layout at STAGE_STAMP ($0be580): [inv_mask, p0, p2, p3] (64 B each)
;       Uses STE Blitter (OP=1 mask + 3 OP=7 plane ORs); p1 strictly 0 for cols 1,4,13.
; ---------------------------------------------------------------------------
stage_stamp:
        btst    #1,cfg_flags2+1(pc)
        beq.w   ss_orig
        tst.b   has_blitter
        beq.w   ss_orig
        move.w  $001904,d0
        cmp.w   stg_cached_num(pc),d0
        beq.s   .ss_blit
        bsr.w   bake_stage_stamp
.ss_blit:
        lea     $7380(a5),a3
        lea     STAGE_STAMP,a1
        move.b  #2,BLT_HOP.w
        move.w  #2,BLT_SRC_XINC.w
        move.w  #2,BLT_SRC_YINC.w
        move.w  #8,BLT_DST_XINC.w
        move.w  #136,BLT_DST_YINC.w
        move.w  #$ffff,d0
        move.w  d0,BLT_ENDMASK1.w
        move.w  d0,BLT_ENDMASK2.w
        move.w  d0,BLT_ENDMASK3.w
        clr.b   BLT_SKEW.w
        move.w  #4,BLT_XCOUNT.w
        ; 4 mask AND passes (OP=1)
        move.b  #1,BLT_OP.w
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  #8,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  #8,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  #8,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  #8,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        subq.l  #6,a3
        ; 3 plane OR passes (OP=7): p0->+0, p2->+4, p3->+6
        move.b  #7,BLT_OP.w
        lea     64(a1),a1
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  #8,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        lea     64(a1),a1
        addq.l  #4,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  #8,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        lea     64(a1),a1
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  #8,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        jmp     $007f7c

bake_stage_stamp:
        movem.l d0-d7/a0-a5,-(a7)
        move.w  $001904,stg_cached_num
        ; Pass 1: zero STG_SCRATCH (8*160 B), render STAGE <N> -> pure planes
        lea     STG_SCRATCH,a0
        moveq   #0,d0
        move.w  #(8*160/4)-1,d7
.bs_z:  move.l  d0,(a0)+
        dbra    d7,.bs_z
        lea     STG_SCRATCH,a2
        lea     $008469,a0
        moveq   #4,d2
        moveq   #1,d3
        jsr     $007682
        lea     STG_SCRATCH+$18,a2
        move.w  $001904,d0
        addq.w  #1,d0
        addi.w  #$30,d0
        moveq   #$d,d2
        moveq   #1,d3
        jsr     $0076c8
        ; Pass 2: fill STG_SCRATCH+1280 with $ff, render STAGE <N> -> (~mask | p)
        lea     STG_SCRATCH+1280,a0
        moveq   #-1,d0
        move.w  #(8*160/4)-1,d7
.bs_f:  move.l  d0,(a0)+
        dbra    d7,.bs_f
        lea     STG_SCRATCH+1280,a2
        lea     $008469,a0
        moveq   #4,d2
        moveq   #1,d3
        jsr     $007682
        lea     STG_SCRATCH+1280+$18,a2
        move.w  $001904,d0
        addq.w  #1,d0
        addi.w  #$30,d0
        moveq   #$d,d2
        moveq   #1,d3
        jsr     $0076c8
        ; Pack 8 rows x 4 words into planar [inv_mask(64), p0(64), p2(64), p3(64)]
        lea     STG_SCRATCH,a0
        lea     STG_SCRATCH+1280,a1
        lea     STAGE_STAMP,a2
        lea     64(a2),a3               ; p0
        lea     128(a2),a4              ; p2
        lea     192(a2),a5              ; p3
        moveq   #7,d7
.bs_p:
        moveq   #3,d6
.bs_w:
        move.w  (a0)+,d0                ; p0
        addq.l  #2,a0                   ; skip p1 (strictly 0 for colors 1,4,13)
        move.w  (a0)+,d2                ; p2
        move.w  (a0)+,d3                ; p3
        move.w  (a1)+,d4
        eor.w   d0,d4                   ; inv_mask = (on_ff ^ on_00)
        addq.l  #6,a1
        move.w  d4,(a2)+
        move.w  d0,(a3)+
        move.w  d2,(a4)+
        move.w  d3,(a5)+
        dbra    d6,.bs_w
        lea     128(a0),a0
        lea     128(a1),a1
        dbra    d7,.bs_p
        movem.l (a7)+,d0-d7/a0-a5
        rts

ss_orig:
        lea     $7380(a5),a2
        lea     $008469,a0
        jmp     $007f5e

; ---------------------------------------------------------------------------
; M2-4. Pre-baked combined 1/2/3 turbo icon stamps (hooked at $00510e)
;       Planar layout at TURBO_STAMP ($0be000):
;         1-icon: +0,   W=2, 14r, 5 planes (56 B each = 280 B)
;         2-icon: +280, W=3, 14r, 5 planes (84 B each = 420 B)
;         3-icon: +700, W=5, 14r, 5 planes (140 B each = 700 B)
;       Single STE Blitter draw per frame (skips all-zero planes)!
; ---------------------------------------------------------------------------
turbo_stamp:
        lea     $003f4c,a6
        btst    #1,cfg_flags2+1(pc)
        beq.w   ts_orig
        tst.b   has_blitter
        beq.w   ts_orig
        move.w  $0039f0,d0
        beq.w   .ts_done
        cmpi.w  #$0008,(a6)
        bne.w   ts_orig
        cmpi.w  #$00b2,2(a6)
        bne.w   ts_orig
        cmpi.w  #$000e,$c(a6)
        bne.w   ts_orig
        cmpi.w  #$c000,8(a6)
        bne.w   ts_orig
        move.l  $10(a6),d1
        add.w   $a(a6),d1
        tst.b   turbo_valid
        beq.s   .ts_bake
        cmp.l   turbo_key(pc),d1
        beq.s   .ts_draw
.ts_bake:
        move.l  d1,turbo_key
        move.b  #1,turbo_valid
        bsr.w   bake_turbo_stamps
.ts_draw:
        move.w  $0039f0,d0
        cmp.w   #3,d0
        ble.s   .ts_ok
        moveq   #3,d0
.ts_ok:
        subq.w  #1,d0                   ; 0, 1, or 2
        lea     .ts_meta(pc),a2
        move.w  d0,d1
        lsl.w   #3,d1
        adda.w  d1,a2
        move.w  (a2)+,d2                ; stamp offset
        move.w  (a2)+,d3                ; W (2, 3, or 5)
        move.w  (a2)+,d4                ; plane_sz (56, 84, or 140)
        move.w  (a2)+,d5                ; dst_y_inc (152, 144, or 128)
        lea     TURBO_STAMP,a1
        adda.w  d2,a1
        lea     178*160(a5),a3
        lea     turbo_planes(pc),a2
        move.b  (a2,d0.w),d6            ; nonzero plane bitmask (bits 0..3)

        move.b  #2,BLT_HOP.w
        move.w  #2,BLT_SRC_XINC.w
        move.w  #2,BLT_SRC_YINC.w
        move.w  #8,BLT_DST_XINC.w
        move.w  d5,BLT_DST_YINC.w
        move.w  #$ffff,d1
        move.w  d1,BLT_ENDMASK1.w
        move.w  d1,BLT_ENDMASK2.w
        move.w  d1,BLT_ENDMASK3.w
        clr.b   BLT_SKEW.w
        move.w  d3,BLT_XCOUNT.w
        ; 4 mask AND passes (OP=1)
        move.b  #1,BLT_OP.w
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  #14,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  #14,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  #14,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  #14,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        subq.l  #6,a3
        ; Plane OR passes (OP=7), skip any plane that is all zeros!
        move.b  #7,BLT_OP.w
        moveq   #3,d2
.ts_plp:
        adda.w  d4,a1
        lsr.b   #1,d6
        bcc.s   .ts_skp
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  #14,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
.ts_skp:
        addq.l  #2,a3
        dbra    d2,.ts_plp
.ts_done:
        jmp     $005150
.ts_meta:
        dc.w    0,2,56,152              ; 1 icon: off=0, W=2, psz=56, dyi=152
        dc.w    280,3,84,144            ; 2 icons: off=280, W=3, psz=84, dyi=144
        dc.w    700,5,140,128           ; 3 icons: off=700, W=5, psz=140, dyi=128

bake_turbo_stamps:
        movem.l d0-d7/a0-a6,-(a7)
        ; Render combined 1, 2, 3 icons on 0 (STG_SCRATCH) and $ff (STG_SCRATCH+40)
        lea     TURBO_STAMP,a1
        lea     turbo_planes(pc),a3
        moveq   #0,d4                   ; n = 0,1,2 -> count = 1,2,3
.bt_cnt:
        movem.l d4/a1/a3,-(a7)
        ; Clear 14*160 B scratch
        lea     STG_SCRATCH,a0
        moveq   #0,d0
        move.w  #(14*160/4)-1,d7
.bt_z:  move.l  d0,(a0)+
        dbra    d7,.bt_z
        ; Fill 5 words/row at STG_SCRATCH+40 with $ff
        lea     STG_SCRATCH+40,a0
        moveq   #13,d7
        moveq   #-1,d0
.bt_f:  moveq   #9,d1
.bt_fw: move.l  d0,(a0)+
        dbra    d1,.bt_fw
        lea     120(a0),a0
        dbra    d7,.bt_f
        ; Render count = d4+1 icons onto both buffers
        lea     $003f4c,a6
        move.w  d4,d6
.bt_ic:
        movem.l d6/a6,-(a7)
        lea     STG_SCRATCH-178*160,a5
        lea     $00483e,a4
        jsr     $005262
        movem.l (a7),d6/a6
        lea     STG_SCRATCH+40-178*160,a5
        lea     $00483e,a4
        jsr     $005262
        movem.l (a7)+,d6/a6
        lea     $1a(a6),a6
        dbra    d6,.bt_ic
        movem.l (a7)+,d4/a1/a3

        ; Width = 2, 3, or 5 words; plane_sz = W * 28
        moveq   #2,d5
        cmp.w   #1,d4
        bne.s   .bt_w2
        moveq   #3,d5
        bra.s   .bt_wg
.bt_w2: cmp.w   #2,d4
        bne.s   .bt_wg
        moveq   #5,d5
.bt_wg:
        move.w  d5,d6
        mulu.w  #28,d6                  ; plane_sz
        lea     STG_SCRATCH,a0
        lea     STG_SCRATCH+40,a2
        ; Compute skip bytes per row = 160 - W*8
        move.w  d5,d7
        lsl.w   #3,d7
        move.w  #160,d0
        sub.w   d7,d0
        move.w  d0,-(a7)                ; 0(a7) = row skip
        moveq   #0,d0                   ; nonzero plane flags
        move.w  d5,-(a7)                ; 0(a7) = W (row skip now 2(a7))
        move.l  a3,-(a7)                ; save turbo_planes ptr
        ; Pack using offset a1 + k*d6 for planes 0..4 (d3 = p1/p2/p3? use stack/regs)
        move.w  #13,d7
.bt_p:
        move.w  4(a7),d5                ; W
        subq.w  #1,d5
.bt_w:
        move.w  (a0)+,d1                ; p0
        move.w  (a0)+,d2                ; p1
        move.w  (a0)+,d3                ; p2
        move.w  (a0)+,a4                ; p3 (temp via a4)
        move.w  (a2)+,a5                ; ff p0
        addq.l  #6,a2
        move.l  d4,-(a7)
        move.w  a5,d4
        eor.w   d1,d4                   ; inv_mask
        move.w  d4,(a1)
        move.w  d1,(a1,d6.w)
        move.w  d2,d4
        or.w    d2,d2
        beq.s   .bt_p0n
        bset    #1,d0
.bt_p0n:
        tst.w   d1
        beq.s   .bt_p1n
        bset    #0,d0
.bt_p1n:
        tst.w   d3
        beq.s   .bt_p2n
        bset    #2,d0
.bt_p2n:
        move.w  a4,d4
        tst.w   d4
        beq.s   .bt_p3n
        bset    #3,d0
.bt_p3n:
        lea     (a1,d6.w),a5
        move.w  d2,(a5,d6.w)
        adda.w  d6,a5
        move.w  d3,(a5,d6.w)
        adda.w  d6,a5
        move.w  a4,(a5,d6.w)
        addq.l  #2,a1
        move.l  (a7)+,d4
        dbra    d5,.bt_w
        adda.w  6(a7),a0
        adda.w  6(a7),a2
        dbra    d7,.bt_p
        movea.l (a7)+,a3
        move.b  d0,(a3,d4.w)
        addq.l  #4,a7                   ; pop W + skip
        ; Advance a1 past remaining 4 planes: already advanced by plane_sz (1 plane), so add 4*d6
        lsl.w   #2,d6
        adda.w  d6,a1
        addq.w  #1,d4
        cmp.w   #3,d4
        bcs.w   .bt_cnt
        movem.l (a7)+,d0-d7/a0-a6
        rts

ts_orig:
        cmpi.w  #1,$0039f0
        jmp     $00511a

; ---------------------------------------------------------------------------
; M2-5. Blitter pre-composited player car + shadow with 4-slot XOR-state cache
;       Hooked at $4e56 (brake XOR), $4e66 (tire/siren XOR), and $4fee (draw)
;       Slot layout at CAR_COMP_BUF ($0bd000): 4 x 1024 B [mask, p0, p1, p2]
;       Raw mask (0=opaque, 1=transparent) -> Blitter OP=1 (S & D), 3 OP=7 ORs!
; ---------------------------------------------------------------------------
car_xor_b0:
        eor.b   #1,car_xor_state
        lea     $0048f6,a1
        lea     $00041e00,a6
        jmp     $004e60

car_xor_b1:
        eor.b   #2,car_xor_state
        lea     $004a8a,a1
        lea     $00041e00,a6
        jmp     $004e70

car_inval:
        dbra    d7,.ci_lp
        rts
.ci_lp: jmp     $004e74

car_comp:
        lea     $0040a2,a4
        btst    #1,cfg_flags2+1(pc)
        beq.w   cc_orig
        tst.b   has_blitter
        beq.w   cc_orig
        ; Verify normal car+shadow alignment (frames 0..4, dy=+16, shd=frm+10)
        lea     $003ee4,a6              ; shadow
        lea     $0039fa,a2              ; car
        cmpi.b  #$c0,8(a6)
        bcs.w   cc_orig
        cmpi.b  #$c0,8(a2)
        bcs.w   cc_orig
        move.w  (a2),d0
        cmp.w   (a6),d0
        bne.w   cc_orig
        move.w  2(a2),d0
        addi.w  #16,d0
        cmp.w   2(a6),d0
        bne.w   cc_orig
        move.w  $a(a2),d0
        add.w   $14(a2),d0
        cmp.w   #5,d0
        bcc.w   cc_orig
        move.w  $a(a6),d1
        add.w   $14(a6),d1
        sub.w   d0,d1
        cmp.w   #10,d1
        bne.w   cc_orig

        ; Compute slot = ((frame & 1) << 1) | ((xor ^ (xor>>1)) & 1)
        ; Tag = (frame << 24) | (xor << 16) | sample_word(row 23, +4)
        ; CRITICAL: preserve a0 (Z-sort slot list pointer in $4fde!)
        move.w  d0,d1
        andi.w  #1,d1
        add.w   d1,d1
        moveq   #0,d2
        move.b  car_xor_state(pc),d2
        move.w  d2,d3
        lsr.w   #1,d3
        eor.w   d2,d3
        andi.w  #1,d3
        or.w    d3,d1                   ; d1 = slot (0..3)

        ; Build coherence tag
        move.w  d0,d3
        lsl.w   #2,d3
        movea.l (a4,d3.w),a1
        move.w  23*32+4(a1),d3          ; live sample word from $41e00
        lsl.w   #8,d0
        or.w    d2,d0
        swap    d0
        move.w  d3,d0                   ; d0 = (frame<<24)|(xor<<16)|sample_w
        move.w  d1,d2
        lsl.w   #2,d2
        lea     car_slot_tags(pc),a1
        cmp.l   (a1,d2.w),d0
        beq.s   .cc_draw
        move.l  d0,(a1,d2.w)
        swap    d0
        lsr.w   #8,d0                   ; d0 = frame (0..4)
        bsr.w   bake_car_comp
.cc_draw:
        ; a1 = slot base = CAR_COMP_BUF + slot * 1024
        lsl.w   #8,d1
        lsl.w   #2,d1
        lea     CAR_COMP_BUF,a1
        adda.w  d1,a1
        ; Compute screen dst a3 (same as $5ae4..$5b04)
        movea.l a2,a6                   ; a6 = player car struct ($39fa)
        move.w  $c(a6),d7               ; height (32)
        moveq   #-16,d0
        and.w   (a6),d0
        asr.w   #1,d0
        move.w  2(a6),d1
        move.w  d1,d2
        add.w   d1,d1
        add.w   d1,d1
        add.w   d2,d1
        lsl.w   #5,d1
        add.w   d1,d0
        lea     (a5,d0.w),a3

        ; STE Blitter draw: skew=0, x_count=4, y_count=d7, dst_y_inc=136
        move.b  #2,BLT_HOP.w
        move.w  #2,BLT_SRC_XINC.w
        move.w  #2,BLT_SRC_YINC.w
        move.w  #8,BLT_DST_XINC.w
        move.w  #136,BLT_DST_YINC.w
        move.w  #$ffff,d0
        move.w  d0,BLT_ENDMASK1.w
        move.w  d0,BLT_ENDMASK2.w
        move.w  d0,BLT_ENDMASK3.w
        clr.b   BLT_SKEW.w
        move.w  #4,BLT_XCOUNT.w
        ; 4 mask AND passes (OP=1, raw 0=opaque mask)
        move.b  #1,BLT_OP.w
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  d7,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  d7,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  d7,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  d7,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        subq.l  #6,a3
        ; 3 plane OR passes (OP=7): p0->+0, p1->+2, p2->+4 (p3 always 0!)
        move.b  #7,BLT_OP.w
        lea     256(a1),a1
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  d7,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        lea     256(a1),a1
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  d7,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        lea     256(a1),a1
        addq.l  #2,a3
        move.l  a1,BLT_SRC_ADDR.w
        move.l  a3,BLT_DST_ADDR.w
        move.w  d7,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w
        jmp     $005002

; bake_car_comp: composite car (frame d0) + shadow into planar slot d1 (0..3)
; Preserves all regs except none (saves d0-d7/a0-a5).
; Chunk -> planar mapping verified from $5b18:
;   w0: mask=m0(d0.hi), p0=d1.hi, p1=d1.lo, p2=d2.lo, p3=0
;   w1: mask=m1(d0.lo), p0=d3.hi, p1=d3.lo, p2=d2.hi, p3=0
bake_car_comp:
        movem.l d0-d7/a0-a5,-(a7)
        move.w  d0,d7
        lsl.w   #2,d7
        movea.l (a4,d7.w),a0            ; car src (32 rows x 32 B)
        movea.l 40(a4,d7.w),a1          ; shadow src (15 rows x 32 B)
        move.w  d1,d7
        lsl.w   #8,d7
        lsl.w   #2,d7                   ; slot * 1024
        lea     CAR_COMP_BUF,a2         ; mask
        adda.w  d7,a2
        lea     256(a2),a3              ; p0
        lea     512(a2),a4              ; p1
        lea     768(a2),a5              ; p2
        ; Rows 0..15: pure car (16 rows * 2 chunks = 32 chunks)
        moveq   #31,d7
.bc_t:  movem.l (a0)+,d0-d3
        bsr.s   .bc_emit
        dbra    d7,.bc_t
        ; Rows 16..30: car over shadow (15 rows * 2 chunks = 30 chunks)
        moveq   #29,d7
.bc_m:
        movem.l (a0)+,d0-d3             ; car chunk
        movem.l (a1)+,d4-d6             ; shd m, s1, s2 (s3 read below)
        ; m_out = s_m & c_m
        and.l   d0,d4
        move.l  d4,-(a7)                ; save m_out
        ; d1_out = (s1 & (c_m0<<16 | c_m0)) | c1
        move.l  d0,d4
        swap    d0                      ; d0.lo=c_m0, d0.hi=c_m1
        move.w  d0,d4
        and.l   d4,d5
        or.l    d1,d5                   ; d5 = d1_out
        ; d2_out = (s2 & (c_m0<<16)) | c2
        clr.w   d4
        and.l   d4,d6
        or.l    d2,d6                   ; d6 = d2_out
        ; d3_out = (s3 & (c_m1<<16 | c_m1)) | c3
        swap    d0                      ; d0.lo=c_m1
        move.w  d0,d4
        swap    d4
        move.w  d0,d4
        move.l  (a1)+,d1                ; s3
        and.l   d4,d1
        or.l    d3,d1                   ; d1 = d3_out
        ; Move to (d0=m_out, d1=d1_out, d2=d2_out, d3=d3_out) and emit!
        move.l  d1,d3
        move.l  d6,d2
        move.l  d5,d1
        move.l  (a7)+,d0
        bsr.s   .bc_emit
        dbra    d7,.bc_m
        ; Row 31: pure car (2 chunks)
        moveq   #1,d7
.bc_b:  movem.l (a0)+,d0-d3
        bsr.s   .bc_emit
        dbra    d7,.bc_b
        movem.l (a7)+,d0-d7/a0-a5
        rts
.bc_emit:
        move.l  d0,(a2)+                ; mask: m0, m1
        move.w  d2,d4                   ; d4.lo = d2.lo (w0 p2)
        swap    d2                      ; d2.lo = d2.hi (w1 p2)
        move.w  d1,(a4)+                ; w0 p1 = d1.lo
        swap    d1
        move.w  d1,(a3)+                ; w0 p0 = d1.hi
        move.w  d3,(a4)+                ; w1 p1 = d3.lo
        swap    d3
        move.w  d3,(a3)+                ; w1 p0 = d3.hi
        move.w  d4,(a5)+                ; w0 p2 = d2.lo_orig
        move.w  d2,(a5)+                ; w1 p2 = d2.hi_orig
        rts

cc_orig:
        lea     $003ee4,a6
        jsr     $005ad4
        lea     $0039fa,a6
        jsr     $005ad4
        jmp     $005002

; ---------------------------------------------------------------------------
; M2-6. Z-sort / sprite dispatch early-skip (hooked at $005042)
; ---------------------------------------------------------------------------
zsort_skip:
        tst.w   d0
        bmi.w   .zs_neg
        adda.w  d0,a6
        btst    #1,cfg_flags2+1(pc)
        beq.s   .zs_go
        move.b  8(a6),d1
        btst    #2,d1
        bne.s   .zs_go                  ; special flag -> let $5312 handle
        andi.b  #$c0,d1
        cmpi.b  #$c0,d1
        beq.s   .zs_go
        jmp     $0050ce                 ; inactive/hidden -> skip immediately!
.zs_go:
        jmp     $005048
.zs_neg:
        jmp     $0051ac

