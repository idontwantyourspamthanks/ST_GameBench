; Relocatable Round 1 optimization + Falcon fix payload for Castle Master (M3).
; Assembled twice by tools/cmpatch.py with vasmm68k_mot -Fbin -m68000 -no-opt:
;   -DORG_BASE=0         and   -DORG_BASE=$100000
; Every longword differing by exactly $100000 is automatically merged into the
; TOS PRG relocation table. Never use PC-relative refs to the base program!

; ---------------------------------------------------------------------------
; Base M.PRG TEXT-relative addresses
; ---------------------------------------------------------------------------
CM_SPAN_MASKS   equ ORG_BASE+$000dc           ; left[16] (+$00), right[16] (+$40)
CM_VERT_BUF     equ ORG_BASE+$00160           ; polygon vertex scratch
CM_SCR_PHYS     equ ORG_BASE+$001a0           ; physical screen base (also $001a4)
CM_SCR_PHYS2    equ ORG_BASE+$001a4
CM_SCR_OFF      equ ORG_BASE+$001a8           ; offscreen backbuffer (also $001ac)
CM_SCR_OFF2     equ ORG_BASE+$001ac
CM_PAT_D4       equ ORG_BASE+$001b8
CM_PAT_D5       equ ORG_BASE+$001bc
CM_DITHER_TBL   equ ORG_BASE+$00470
CM_POLY_LINE_FB equ ORG_BASE+$0059e
CM_COPY_AFTER   equ ORG_BASE+$005dc

CM_SPIRIT_CUR   equ ORG_BASE+$00f54
CM_SPIRIT_REDRAW equ ORG_BASE+$013a8
CM_SPIRIT_SKIP  equ ORG_BASE+$01558

CM_CUR_DRAW     equ ORG_BASE+$01874
CM_CUR_RESTORE  equ ORG_BASE+$01a96

CM_SKY_HORIZ_Y  equ ORG_BASE+$03404
CM_SKY_BASE_Y   equ ORG_BASE+$03406
CM_SKY_COL_TBL  equ ORG_BASE+$03428
CM_HORIZ_CALL   equ ORG_BASE+$04ce8

CM_HORIZ_TBL    equ ORG_BASE+$04f08
CM_HORIZ_TMP0   equ ORG_BASE+$07a64
CM_HORIZ_Y      equ ORG_BASE+$07a66
CM_HORIZ_H      equ ORG_BASE+$07a68
CM_HORIZ_SY     equ ORG_BASE+$07a6a

CM_FAL_YM_TBL   equ ORG_BASE+$0c4dc
CM_FAL_YM_CONT  equ ORG_BASE+$0c4a2

CM_IKBD_INIT    equ ORG_BASE+$26322
CM_MOUSE_X      equ ORG_BASE+$264a6
CM_PLAYER_Y     equ ORG_BASE+$26b82
CM_TURN_STEP    equ ORG_BASE+$26b9c
CM_PITCH        equ ORG_BASE+$26bba
CM_YAW          equ ORG_BASE+$26bbc
CM_OBJ_CNT      equ ORG_BASE+$26c2a
CM_OBJ_PTR      equ ORG_BASE+$26c2c
CM_HORIZ_FLAG   equ ORG_BASE+$26c5a
CM_SKY_COLORS   equ ORG_BASE+$26c5c
CM_SPIRIT_TGT   equ ORG_BASE+$26c60
CM_AREA_ID      equ ORG_BASE+$26c6a
CM_POLY_LIST    equ ORG_BASE+$26d8a
CM_VBL_LONG     equ ORG_BASE+$26d58
CM_TARGET_Y     equ ORG_BASE+$26d42
CM_WORLD_ANIM   equ ORG_BASE+$2f022
CM_POLY_NVERT   equ ORG_BASE+$27008
CM_OBJ_FIND_ID  equ ORG_BASE+$27078
CM_MODE         equ ORG_BASE+$27120
CM_POLY_CNT     equ ORG_BASE+$27144
CM_POLY_COLOR   equ ORG_BASE+$27148
CM_PITCH_SCALE  equ ORG_BASE+$27164

CM_OBJ_MISS     equ ORG_BASE+$2d664
CM_OBJ_EMPTY    equ ORG_BASE+$2d66a

; STE Blitter registers
BLT_HALFTONE    equ $ffff8a00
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

; ---------------------------------------------------------------------------
; Fixed header table at PAYLOAD_OFF
; ---------------------------------------------------------------------------
        org     ORG_BASE+PAYLOAD_OFF

payload_start:
        dc.l    $434d5031                     ; +00 magic 'CMP1'
        dc.l    cm_init                       ; +04
    if OPT_SPIRIT
        dc.l    fast_spirit                   ; +08
    else
        dc.l    0
    endif
    if OPT_ZSORT
        dc.l    fast_zsort                    ; +0c
    else
        dc.l    0
    endif
    if OPT_SPAN
        dc.l    fast_poly                     ; +10
    else
        dc.l    0
    endif
    if OPT_SKY
        dc.l    fast_sky                      ; +14
    else
        dc.l    0
    endif
    if OPT_HORIZON
        dc.l    fast_horizon                  ; +18
    else
        dc.l    0
    endif
    if OPT_OBJLUT
        dc.l    fast_objlut                   ; +1c
    else
        dc.l    0
    endif
    if OPT_COPY
        dc.l    fast_copy                     ; +20
    else
        dc.l    0
    endif
    if OPT_FAL_YM
        dc.l    fix_fal_ym                    ; +24
    else
        dc.l    0
    endif
        dc.l    cm_is_ste                     ; +28 pointer to STE flag byte for harness check
    if OPT_FAL_VID
        dc.l    fix_fal_res                   ; +2c
        dc.l    fix_fal_pal                   ; +30
    else
        dc.l    0
        dc.l    0
    endif
    if OPT_PACE
        dc.l    fast_world_pace               ; +34
    else
        dc.l    0
    endif
        dc.l    cm_is_falcon                  ; +38
        dc.l    cm_tick_vbls                  ; +3c
    if OPT_PACE
        dc.l    pace_walk                     ; +40
        dc.l    pace_turn                     ; +44
    else
        dc.l    0
        dc.l    0
    endif

; ===========================================================================
; INIT: Detect STE (plain only, not Mega STE) & Falcon via cookies, init pacing
; Replaces jsr $26322.l at TEXT+$2666c
; ===========================================================================
cm_init:
        jsr     CM_IKBD_INIT
        movem.l d0-d3/a0-a2,-(a7)
        trap    #9                            ; enter supervisor mode
        clr.b   cm_is_ste
        clr.b   cm_is_falcon
        move.l  $5a0.l,d0                     ; _p_cookies
        beq.s   .no_cookie
        movea.l d0,a0
.ck_loop:
        move.l  (a0)+,d0
        beq.s   .no_cookie
        move.l  (a0)+,d1
        cmp.l   #$5f4d4348,d0                 ; '_MCH'
        bne.s   .not_mch
        cmp.l   #$00010000,d1                 ; plain 8 MHz STE only (Mega STE=$00010010 uses movem.l)
        bne.s   .ck_loop
        move.b  #1,cm_is_ste
        bra.s   .ck_loop
.not_mch:
        cmp.l   #$5f56444f,d0                 ; '_VDO'
        bne.s   .ck_loop
        cmp.l   #$00030000,d1                 ; Falcon 030 VIDEL
        bne.s   .ck_loop
        move.b  #1,cm_is_falcon
        bra.s   .ck_loop
.no_cookie:
        move.w  #5,cm_tick_vbls               ; 50 Hz PAL -> 10.0 Hz nominal
        btst.b  #1,$ff820a.l                  ; bit 1: 1 = 50 Hz PAL, 0 = 60 Hz
        bne.s   .is_pal
        move.w  #6,cm_tick_vbls               ; 60 Hz -> 10.0 Hz nominal
.is_pal:
        move.l  CM_VBL_LONG,d0
        move.l  d0,cm_frame_vbl
        move.l  d0,cm_turn_last_vbl
        move.w  cm_tick_vbls,d0
        move.w  d0,cm_frame_dt
        move.w  d0,cm_anim_acc
        clr.l   cm_walk_rem
        clr.w   cm_turn_acc
        clr.b   cm_turn_last_dir
        move.w  #-1,cm_last_area
        trap    #9                            ; exit supervisor mode
    if OPT_FAL_VID
        tst.b   cm_is_falcon
        beq.s   .init_done
        move.w  #-1,-(a7)
        move.w  #$58,-(a7)                    ; VsetMode(-1)
        trap    #14
        addq.l  #4,a7
        andi.w  #$0030,d0                     ; keep VGA ($10) + PAL ($20)
        btst    #4,d0                         ; VGA monitor?
        beq.s   .not_vga
        ori.w   #$0100,d0                     ; set VERTFLAG for 320x200 on VGA
.not_vga:
        ori.w   #$0082,d0                     ; STMODES | BPS4 (ST-Low)
        move.w  d0,-(a7)
        move.w  #3,-(a7)                      ; use modecode
        move.l  #-1,-(a7)
        move.l  #-1,-(a7)
        move.w  #5,-(a7)                      ; VsetScreen(-1,-1,3,mode)
        trap    #14
        lea     14(a7),a7
.init_done:
    endif
        move.w  #-1,cm_spirit_last
        clr.l   cm_objlut_ptr
        clr.w   cm_objlut_cnt
        movem.l (a7)+,d0-d3/a0-a2
        rts

; ===========================================================================
; PATCH 1: HUD spirit-level dirty-skip (TEXT+$01384..$01390)
; ===========================================================================
    if OPT_SPIRIT
fast_spirit:
        move.w  CM_SPIRIT_TGT,d0
        cmp.w   CM_SPIRIT_CUR,d0
        beq.s   .no_step
        blt.s   .dec
        addq.w  #1,CM_SPIRIT_CUR
        bra.s   .no_step
.dec:
        subq.w  #1,CM_SPIRIT_CUR
.no_step:
        tst.w   CM_MODE
        bne.s   .force_redraw
        move.w  CM_SPIRIT_CUR,d0
        cmp.w   cm_spirit_last,d0
        beq.s   .skip
        move.w  d0,cm_spirit_last
        jmp     CM_SPIRIT_REDRAW
.force_redraw:
        move.w  #-1,cm_spirit_last
        jmp     CM_SPIRIT_REDRAW
.skip:
        jmp     CM_SPIRIT_SKIP
    endif

; ===========================================================================
; PATCH 2: Fast polygon overlap / Z-sort (TEXT+$29b1e)
; Short-circuits on bit_A; exact behavioral match to $29b1e..$29ce6
; ===========================================================================
    if OPT_ZSORT
fast_zsort:
        movem.l d0-d7/a0-a5,-(a7)
        move.w  CM_POLY_CNT,d4
        subq.w  #2,d4
        bmi.w   .done
        move.w  d4,a3                         ; save n-2 in a3
.outer:
        move.w  a3,d7                         ; inner pair count = n-2
        movea.l CM_POLY_LIST,a0
        lea     $c(a0),a0
        moveq   #0,d6
        movea.l d6,a5                         ; swapped = 0
.inner:
        movea.l (a0),a1                       ; A bounds (6 words)
        movea.l 8(a0),a2                      ; B bounds (6 words)
        movea.l d6,a4                         ; has_B = 0

        ; ---- Axis 0 (X) ----
        move.w  (a1)+,d0                      ; A.min
        move.w  (a1)+,d1                      ; A.max
        move.w  (a2)+,d2                      ; B.min
        move.w  (a2)+,d3                      ; B.max
        move.w  d0,d5
        sub.w   d3,d5
        bpl.s   .x_sep
        move.w  d2,d5
        sub.w   d1,d5
        bmi.s   .axis1
.x_sep:
        move.w  d0,d5
        eor.w   d1,d5
        bmi.w   .do_swap                      ; A straddles 0 -> bit_A
        move.w  d2,d5
        eor.w   d3,d5
        bmi.s   .x_b                          ; B straddles 0 -> bit_B
        move.w  d0,d5
        eor.w   d2,d5
        bmi.s   .axis1                        ; opposite sides -> neither
        move.w  d2,d5
        sub.w   d0,d5
        beq.s   .x_eq
        eor.w   d0,d5
        bpl.w   .do_swap                      ; bit_A
        bra.s   .x_b
.x_eq:
        move.w  d3,d5
        sub.w   d1,d5
        eor.w   d1,d5
        bpl.w   .do_swap                      ; bit_A
.x_b:
        moveq   #1,d5
        movea.l d5,a4

        ; ---- Axis 1 (Y) ----
.axis1:
        move.w  (a1)+,d0
        move.w  (a1)+,d1
        move.w  (a2)+,d2
        move.w  (a2)+,d3
        move.w  d0,d5
        sub.w   d3,d5
        bpl.s   .y_sep
        move.w  d2,d5
        sub.w   d1,d5
        bmi.s   .axis2
.y_sep:
        move.w  d0,d5
        eor.w   d1,d5
        bmi.s   .do_swap
        move.w  d2,d5
        eor.w   d3,d5
        bmi.s   .y_b
        move.w  d0,d5
        eor.w   d2,d5
        bmi.s   .axis2
        move.w  d2,d5
        sub.w   d0,d5
        beq.s   .y_eq
        eor.w   d0,d5
        bpl.s   .do_swap
        bra.s   .y_b
.y_eq:
        move.w  d3,d5
        sub.w   d1,d5
        eor.w   d1,d5
        bpl.s   .do_swap
.y_b:
        moveq   #1,d5
        movea.l d5,a4

        ; ---- Axis 2 (Z) ----
.axis2:
        move.w  (a1)+,d0
        move.w  (a1)+,d1
        move.w  (a2)+,d2
        move.w  (a2)+,d3
        move.w  d0,d5
        sub.w   d3,d5
        bpl.s   .z_sep
        move.w  d2,d5
        sub.w   d1,d5
        bmi.s   .check_swap
.z_sep:
        move.w  d0,d5
        eor.w   d1,d5
        bmi.s   .do_swap
        move.w  d2,d5
        eor.w   d3,d5
        bmi.s   .no_swap                      ; bit_B and no prior bit_A -> no swap
        move.w  d0,d5
        eor.w   d2,d5
        bmi.s   .check_swap
        move.w  d2,d5
        sub.w   d0,d5
        beq.s   .z_eq
        eor.w   d0,d5
        bpl.s   .do_swap
        bra.s   .no_swap                      ; bit_B -> no swap
.z_eq:
        move.w  d3,d5
        sub.w   d1,d5
        eor.w   d1,d5
        bmi.s   .no_swap
        bra.s   .do_swap

.check_swap:
        move.l  a4,d5
        bne.s   .no_swap                      ; has_B && !has_A -> keep order
.do_swap:
        moveq   #1,d5
        movea.l d5,a5                         ; swapped = 1
        movem.l -4(a0),d0-d3
        movem.l d2-d3,-4(a0)
        movem.l d0-d1,4(a0)
.no_swap:
        addq.w  #8,a0
        dbra    d7,.inner
        move.l  a5,d5
        beq.s   .done
        dbra    d4,.outer
.done:
        movem.l (a7)+,d0-d7/a0-a5
        rts
    endif

; ===========================================================================
; PATCH 3: Inlined 16.16 XOR-mask unrolled polygon span filler (TEXT+$0031e)
; Ported directly from 3D Construction Kit Round 2
; ===========================================================================
    if OPT_SPAN
fast_poly:
        move.w  CM_POLY_NVERT,d7
        cmp.w   #2,d7
        ble.w   .line_fallback
        movem.l a2/a5,-(a7)

        move.w  CM_POLY_COLOR,d4
        andi.w  #$000f,d4
        asl.w   #3,d4
        lea     CM_DITHER_TBL,a0
        move.l  (a0,d4.w),d0
        move.l  4(a0,d4.w),d1
        lsr.l   #1,d0
        lsr.l   #1,d1
        move.w  CM_POLY_COLOR,d4
        andi.w  #$0f00,d4
        lsr.w   #5,d4
        or.l    (a0,d4.w),d0
        or.l    4(a0,d4.w),d1
        move.l  d0,CM_PAT_D4
        move.l  d1,CM_PAT_D5

        lea     span_pat_odd(pc),a0
        move.l  d0,(a0)+                      ; +0 odd
        move.l  d1,(a0)+
        ror.w   #1,d0
        swap    d0
        ror.w   #1,d0
        swap    d0
        ror.w   #1,d1
        swap    d1
        ror.w   #1,d1
        swap    d1
        move.l  d0,(a0)+                      ; +8 even
        move.l  d1,(a0)+

        move.w  #$7fff,d0
        move.l  d7,d6
        lsl.w   #2,d6
        subq.w  #1,d7
        lea     CM_VERT_BUF,a0
        move.w  -4(a1,d6.w),-4(a0)
        move.w  #$00c7,d1
        sub.w   -2(a1,d6.w),d1
        move.w  d1,-2(a0)
.vloop:
        move.w  #$00c7,d1
        sub.w   2(a1),d1
        cmp.w   d1,d0
        blt.s   .not_top
        movea.l a0,a4
        lea     (a0,d6.w),a3
        move.w  d1,d0
.not_top:
        move.w  #$00c7,d1
        sub.w   2(a1),d1
        move.w  d1,2(a0,d6.w)
        move.w  (a1),d2
        move.w  d2,(a0,d6.w)
        move.w  d2,(a0)+
        addq.w  #4,a1
        move.w  d1,(a0)+
        dbra    d7,.vloop

        movea.l CM_SCR_OFF,a6
        move.w  d0,d1
        lsl.w   #2,d0
        add.w   d1,d0
        lsl.w   #5,d0
        adda.w  d0,a6
        move.w  2(a4),d7
        addq.w  #4,a3
        subq.w  #4,a4
        lea     CM_SPAN_MASKS,a0
        bra.w   .check_left

.line_fallback:
        jmp     CM_POLY_LINE_FB

.draw_span:
        movea.l d0,a2
        movea.l d1,a5
        lea     span_save(pc),a1
        move.l  d5,(a1)+
        move.l  d6,(a1)

        moveq   #1,d2
        and.w   d7,d2
        eori.w  #1,d2
        lsl.w   #3,d2
        lea     span_pat_odd(pc),a1
        adda.w  d2,a1
        move.l  (a1)+,d4
        move.l  (a1),d5

        swap    d0
        swap    d1
        andi.w  #$01ff,d0
        andi.w  #$01ff,d1
        cmp.w   d0,d1
        bge.s   .ordered
        exg     d0,d1
.ordered:
        move.w  d0,d2
        lsr.w   #1,d2
        andi.w  #$00f8,d2
        lea     (a6,d2.w),a1
        move.w  d1,d3
        lsr.w   #1,d3
        andi.w  #$00f8,d3
        andi.w  #$000f,d0
        andi.w  #$000f,d1
        asl.w   #2,d0
        asl.w   #2,d1
        move.l  (a0,d0.w),d6
        cmp.w   d2,d3
        beq.w   .single_chunk

        sub.w   d2,d3
        move.l  (a1),d0
        eor.l   d4,d0
        and.l   d6,d0
        eor.l   d0,(a1)+
        move.l  (a1),d0
        eor.l   d5,d0
        and.l   d6,d0
        eor.l   d0,(a1)+

        subq.w  #8,d3
        beq.s   .do_right
        cmpi.w  #144,d3
        bhi.s   .mid_loop
        lsr.w   #1,d3
        neg.w   d3
        jmp     .mid_end(pc,d3.w)

        rept    18
        move.l  d4,(a1)+
        move.l  d5,(a1)+
        endr
.mid_end:
        bra.s   .do_right

.mid_loop:
        lsr.w   #3,d3
        subq.w  #1,d3
.mid_l:
        move.l  d4,(a1)+
        move.l  d5,(a1)+
        dbra    d3,.mid_l

.do_right:
        move.l  $40(a0,d1.w),d6
        move.l  (a1),d0
        eor.l   d4,d0
        and.l   d6,d0
        eor.l   d0,(a1)+
        move.l  (a1),d0
        eor.l   d5,d0
        and.l   d6,d0
        eor.l   d0,(a1)+
        bra.s   .span_done

.single_chunk:
        and.l   $40(a0,d1.w),d6
        move.l  (a1),d0
        eor.l   d4,d0
        and.l   d6,d0
        eor.l   d0,(a1)+
        move.l  (a1),d0
        eor.l   d5,d0
        and.l   d6,d0
        eor.l   d0,(a1)+

.span_done:
        move.l  a2,d0
        move.l  a5,d1
        lea     span_save(pc),a1
        move.l  (a1)+,d5
        move.l  (a1),d6

        addq.w  #1,d7
        lea     $a0(a6),a6
        add.l   d5,d0
.check_left:
        cmp.w   -2(a3),d7
        bne.s   .step_right
.next_left:
        subq.w  #4,a3
        move.w  (a3),d5
        sub.w   -4(a3),d5
        ext.l   d5
        lsl.l   #8,d5
        move.w  2(a3),d2
        sub.w   -2(a3),d2
        beq.s   .next_left
        bpl.s   .poly_done
        subq.w  #1,d2
        divs.w  d2,d5
        bvc.s   .ldiv_ok
        asr.l   #2,d5
        divs.w  d2,d5
        ext.l   d5
        lsl.l   #2,d5
        bra.s   .ldiv_done
.ldiv_ok:
        ext.l   d5
.ldiv_done:
        lsl.l   #8,d5
        move.w  (a3),d0
        swap    d0
        clr.w   d0
        add.l   d5,d0

.step_right:
        add.l   d6,d1
        cmp.w   6(a4),d7
        bne.w   .draw_span
.next_right:
        addq.w  #4,a4
        move.w  (a4),d6
        sub.w   4(a4),d6
        ext.l   d6
        lsl.l   #8,d6
        move.w  2(a4),d2
        sub.w   6(a4),d2
        beq.s   .next_right
        bpl.s   .poly_done
        subq.w  #1,d2
        divs.w  d2,d6
        bvc.s   .rdiv_ok
        asr.l   #2,d6
        divs.w  d2,d6
        ext.l   d6
        lsl.l   #2,d6
        bra.s   .rdiv_done
.rdiv_ok:
        ext.l   d6
.rdiv_done:
        lsl.l   #8,d6
        move.w  (a4),d1
        swap    d1
        clr.w   d1
        add.l   d6,d1
        cmpa.l  a3,a4
        blt.w   .draw_span
.poly_done:
        movem.l (a7)+,a2/a5
        rts
    endif

; ===========================================================================
; PATCH 4: Fast sky/ground fill with movem.l (TEXT+$034a8)
; ===========================================================================
    if OPT_SKY
fast_sky:
        movem.l d0-d7/a0-a5,-(a7)
        move.w  CM_PITCH,d1
        cmp.w   #$24,d1
        ble.s   .p_ok
        subi.w  #$48,d1
.p_ok:
        move.w  CM_PITCH_SCALE,d0
        muls.w  d1,d0
        move.w  CM_SKY_BASE_Y,d1
        sub.w   d0,d1
        move.w  d1,d2
        move.w  d2,CM_SKY_HORIZ_Y
        subi.w  #$16,d2
        move.w  d2,CM_HORIZ_Y
        cmp.w   #$98,d1
        blt.s   .y_ok
        move.w  #$98,d1
.y_ok:
        movea.l CM_SCR_OFF2,a0
        adda.w  #$1410,a0
        moveq   #$20,d4
        move.w  d1,d6                         ; d6 = split_y

        ; ---- Sky rows [d4..d6) ----
        move.w  d6,d7
        sub.w   d4,d7
        ble.s   .do_ground
        move.w  CM_SKY_COLORS,d5
        lsr.w   #8,d5
        andi.w  #$0f,d5
        lsl.w   #3,d5
        lea     CM_SKY_COL_TBL,a1
        adda.w  d5,a1
        bsr.s   .fill_rows
        move.w  d6,d4

        ; ---- Ground rows [d4..$98) ----
.do_ground:
        move.w  #$98,d7
        sub.w   d4,d7
        ble.s   .done
        move.w  CM_SKY_COLORS,d5
        andi.w  #$ff,d5
        lsl.w   #3,d5
        lea     CM_SKY_COL_TBL,a1
        adda.w  d5,a1
        bsr.s   .fill_rows
.done:
        movem.l (a7)+,d0-d7/a0-a5
        tst.w   CM_HORIZ_FLAG
        beq.s   .ret
        jsr     CM_HORIZ_CALL
.ret:
        rts

; Fill d7 (>0) rows at a0 using 8-byte pattern at (a1), stride $a0
; Preserves d4, d6
.fill_rows:
        move.l  (a1),d0
        move.l  4(a1),d1
        move.l  d0,d2
        move.l  d1,d3
        movea.l d0,a2
        movea.l d1,a3
        movea.l d0,a4
        movea.l d1,a5
        subq.w  #1,d7
.row:
        move.b  7(a1),7(a0)
        move.b  5(a1),5(a0)
        move.b  3(a1),3(a0)
        move.b  1(a1),1(a0)
        addq.w  #8,a0
        movem.l d0-d3/a2-a5,(a0)              ; 32 B
        movem.l d0-d3/a2-a5,32(a0)            ; 64 B
        movem.l d0-d3/a2-a5,64(a0)            ; 96 B
        movem.l d0-d3,96(a0)                  ; 112 B (14 chunks)
        lea     112(a0),a0
        move.b  6(a1),6(a0)
        move.b  4(a1),4(a0)
        move.b  2(a1),2(a0)
        move.b  (a1),(a0)
        lea     $28(a0),a0
        dbra    d7,.row
        rts
    endif

; ===========================================================================
; PATCH 5: Fast horizon panorama strip blit (TEXT+$04ce8)
; Zero-chunk skip + shift==0 fast path + direct solid write + border skip
; ===========================================================================
    if OPT_HORIZON
fast_horizon:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  #$15,CM_HORIZ_H
        clr.w   CM_HORIZ_SY
        move.w  CM_HORIZ_Y,d0
        cmp.w   #$20,d0
        bgt.s   .bot_chk
        addi.w  #$16,d0
        cmp.w   #$20,d0
        ble.w   .hz_exit
        subi.w  #$20,d0
        move.w  d0,CM_HORIZ_H
        subq.w  #1,CM_HORIZ_H
        move.w  #$16,CM_HORIZ_SY
        sub.w   d0,CM_HORIZ_SY
        move.w  #$20,CM_HORIZ_Y
        bra.s   .setup
.bot_chk:
        subi.w  #$97,d0
        bpl.w   .hz_exit
        neg.w   d0
        cmp.w   #$15,d0
        bgt.s   .setup
        move.w  d0,CM_HORIZ_H
.setup:
        movea.l CM_SCR_OFF2,a6
        move.w  CM_HORIZ_Y,d0
        move.w  d0,d1
        lsl.w   #2,d0
        add.w   d1,d0
        lsl.w   #5,d0
        adda.w  d0,a6
        adda.w  #$10,a6
        lea     CM_HORIZ_TBL,a0
        move.w  CM_HORIZ_SY,d0
        beq.s   .no_sy
        muls.w  #$1f8,d0
        adda.l  d0,a0
.no_sy:
        move.w  CM_YAW,d0
        move.w  d0,d1
        lsl.w   #4,d0
        sub.w   d1,d0
        sub.w   d1,d0                         ; d0 = yaw * 14
        move.w  d0,d1
        lsr.w   #4,d1
        moveq   #$3f,d7
        sub.w   d1,d7
        subq.w  #2,d7                         ; d7 = first run - 1
        lsl.w   #3,d1
        adda.w  d1,a0
        andi.w  #$0f,d0                       ; d0 = pixel shift (0..15)
        move.w  CM_HORIZ_H,d5                 ; row count - 1

        tst.w   d0
        beq.w   .row_noshift

        ; ---- Shifted row loop (1 <= d0 <= 15) ----
        move.w  d0,a5                         ; save shift
        lea     hz_save(pc),a4
        move.l  a0,(a4)
.srow:
        move.w  d5,-(a7)
        move.l  a6,-(a7)
        move.l  a0,-(a7)
        move.w  d7,-(a7)
        move.w  CM_HORIZ_TMP0,d6
        move.w  a5,d0
        tst.w   d7
        bmi.w   .swrap
.s1_loop:
        ; Fast 0-chunk skip: check 16 bytes (cur + next chunk)
        move.l  (a0),d1
        or.l    4(a0),d1
        or.l    8(a0),d1
        or.l    12(a0),d1
        beq.s   .s1_skip
        movem.w (a0),d2-d5
        swap    d2
        swap    d3
        swap    d4
        swap    d5
        move.w  8(a0),d2
        move.w  10(a0),d3
        move.w  12(a0),d4
        move.w  14(a0),d5
        lsl.l   d0,d2
        lsl.l   d0,d3
        lsl.l   d0,d4
        lsl.l   d0,d5
        swap    d2
        swap    d3
        swap    d4
        swap    d5
        move.w  d2,d1
        or.w    d3,d1
        or.w    d4,d1
        or.w    d5,d1
        beq.s   .s1_skip
        cmp.w   #-1,d1
        beq.s   .s1_solid
        not.w   d1
        and.w   d1,(a6)
        or.w    d2,(a6)+
        and.w   d1,(a6)
        or.w    d3,(a6)+
        and.w   d1,(a6)
        or.w    d4,(a6)+
        and.w   d1,(a6)
        or.w    d5,(a6)+
        addq.w  #8,a0
        subq.w  #1,d6
        bmi.w   .srow_end
        dbra    d7,.s1_loop
        bra.s   .swrap
.s1_solid:
        move.w  d2,(a6)+
        move.w  d3,(a6)+
        move.w  d4,(a6)+
        move.w  d5,(a6)+
        bra.s   .s1_adv
.s1_skip:
        addq.w  #8,a6
.s1_adv:
        addq.w  #8,a0
        subq.w  #1,d6
        bmi.w   .srow_end
        dbra    d7,.s1_loop
.swrap:
        movem.w (a0),d2-d5
        suba.l  #$1f0,a0
        swap    d2
        swap    d3
        swap    d4
        swap    d5
        move.w  (a0),d2
        move.w  2(a0),d3
        move.w  4(a0),d4
        move.w  6(a0),d5
        subq.w  #8,a0
        bra.s   .s2_shift
.s2_loop:
        move.l  (a0),d1
        or.l    4(a0),d1
        or.l    8(a0),d1
        or.l    12(a0),d1
        beq.s   .s2_skip
        movem.w (a0),d2-d5
        swap    d2
        swap    d3
        swap    d4
        swap    d5
        move.w  8(a0),d2
        move.w  10(a0),d3
        move.w  12(a0),d4
        move.w  14(a0),d5
.s2_shift:
        lsl.l   d0,d2
        lsl.l   d0,d3
        lsl.l   d0,d4
        lsl.l   d0,d5
        swap    d2
        swap    d3
        swap    d4
        swap    d5
        move.w  d2,d1
        or.w    d3,d1
        or.w    d4,d1
        or.w    d5,d1
        beq.s   .s2_skip
        cmp.w   #-1,d1
        beq.s   .s2_solid
        not.w   d1
        and.w   d1,(a6)
        or.w    d2,(a6)+
        and.w   d1,(a6)
        or.w    d3,(a6)+
        and.w   d1,(a6)
        or.w    d4,(a6)+
        and.w   d1,(a6)
        or.w    d5,(a6)+
        addq.w  #8,a0
        dbra    d6,.s2_loop
        bra.s   .srow_end
.s2_solid:
        move.w  d2,(a6)+
        move.w  d3,(a6)+
        move.w  d4,(a6)+
        move.w  d5,(a6)+
        bra.s   .s2_adv
.s2_skip:
        addq.w  #8,a6
.s2_adv:
        addq.w  #8,a0
        dbra    d6,.s2_loop
.srow_end:
        move.w  (a7)+,d7
        movea.l (a7)+,a0
        adda.w  #$1f8,a0
        movea.l (a7)+,a6
        adda.w  #$a0,a6
        move.w  (a7)+,d5
        dbra    d5,.srow
        bra.w   .hz_border

        ; ---- Unshifted row loop (d0 == 0) ----
.row_noshift:
        move.w  d5,-(a7)
        move.l  a6,-(a7)
        move.l  a0,-(a7)
        move.w  d7,-(a7)
        move.w  CM_HORIZ_TMP0,d6
        tst.w   d7
        bmi.s   .nwrap
.n1_loop:
        movem.w (a0)+,d2-d5
        move.w  d2,d1
        or.w    d3,d1
        or.w    d4,d1
        or.w    d5,d1
        beq.s   .n1_skip
        cmp.w   #-1,d1
        beq.s   .n1_solid
        not.w   d1
        and.w   d1,(a6)
        or.w    d2,(a6)+
        and.w   d1,(a6)
        or.w    d3,(a6)+
        and.w   d1,(a6)
        or.w    d4,(a6)+
        and.w   d1,(a6)
        or.w    d5,(a6)+
        subq.w  #1,d6
        bmi.s   .nrow_end
        dbra    d7,.n1_loop
        bra.s   .nwrap
.n1_solid:
        move.w  d2,(a6)+
        move.w  d3,(a6)+
        move.w  d4,(a6)+
        move.w  d5,(a6)+
        subq.w  #1,d6
        bmi.s   .nrow_end
        dbra    d7,.n1_loop
        bra.s   .nwrap
.n1_skip:
        addq.w  #8,a6
        subq.w  #1,d6
        bmi.s   .nrow_end
        dbra    d7,.n1_loop
.nwrap:
        movem.w (a0),d2-d5
        suba.l  #$1f0,a0
        bra.s   .n2_do
.n2_loop:
        movem.w (a0)+,d2-d5
.n2_do:
        move.w  d2,d1
        or.w    d3,d1
        or.w    d4,d1
        or.w    d5,d1
        beq.s   .n2_skip
        cmp.w   #-1,d1
        beq.s   .n2_solid
        not.w   d1
        and.w   d1,(a6)
        or.w    d2,(a6)+
        and.w   d1,(a6)
        or.w    d3,(a6)+
        and.w   d1,(a6)
        or.w    d4,(a6)+
        and.w   d1,(a6)
        or.w    d5,(a6)+
        dbra    d6,.n2_loop
        bra.s   .nrow_end
.n2_solid:
        move.w  d2,(a6)+
        move.w  d3,(a6)+
        move.w  d4,(a6)+
        move.w  d5,(a6)+
        dbra    d6,.n2_loop
        bra.s   .nrow_end
.n2_skip:
        addq.w  #8,a6
        dbra    d6,.n2_loop
.nrow_end:
        move.w  (a7)+,d7
        movea.l (a7)+,a0
        adda.w  #$1f8,a0
        movea.l (a7)+,a6
        adda.w  #$a0,a6
        move.w  (a7)+,d5
        dbra    d5,.row_noshift

        ; ---- Border byte restore (only touch cursor if near borders) ----
.hz_border:
        moveq   #0,d3
        move.w  CM_MOUSE_X,d1
        cmp.w   #48,d1
        blt.s   .hz_cur_hide
        cmp.w   #256,d1
        ble.s   .hz_no_cur
.hz_cur_hide:
        moveq   #1,d3
        jsr     CM_CUR_RESTORE
.hz_no_cur:
        movea.l CM_SCR_PHYS2,a0
        movea.l CM_SCR_OFF2,a1
        move.w  CM_HORIZ_Y,d0
        move.w  d0,d1
        lsl.w   #2,d0
        add.w   d1,d0
        lsl.w   #5,d0
        addi.w  #$10,d0
        adda.w  d0,a0
        adda.w  d0,a1
        moveq   #$15,d0
.hz_bl:
        move.b  (a0),(a1)
        move.b  2(a0),2(a1)
        move.b  4(a0),4(a1)
        move.b  6(a0),6(a1)
        move.b  $79(a0),$79(a1)
        move.b  $7b(a0),$7b(a1)
        move.b  $7d(a0),$7d(a1)
        move.b  $7f(a0),$7f(a1)
        lea     $a0(a0),a0
        lea     $a0(a1),a1
        dbra    d0,.hz_bl
        tst.w   d3
        beq.s   .hz_exit
        jsr     CM_CUR_DRAW
.hz_exit:
        movem.l (a7)+,d0-d7/a0-a6
        rts
    endif

; ===========================================================================
; PATCH 6: O(1) object-ID lookup table (TEXT+$2d638)
; ===========================================================================
    if OPT_OBJLUT
fast_objlut:
        movea.l CM_OBJ_PTR,a0
        move.w  CM_OBJ_CNT,d6
        beq.w   .empty
        cmpa.l  cm_objlut_ptr,a0
        bne.s   .rebuild
        cmp.w   cm_objlut_cnt,d6
        beq.s   .lookup
.rebuild:
        movem.l d0-d2/d6/a0-a2,-(a7)
        move.l  a0,cm_objlut_ptr
        move.w  d6,cm_objlut_cnt
        lea     cm_objlut_tbl,a1
        moveq   #0,d0
        moveq   #127,d1
.clr:
        move.l  d0,(a1)+
        move.l  d0,(a1)+
        dbra    d1,.clr
        lea     cm_objlut_tbl,a1
        subq.w  #1,d6
.bld:
        move.w  $e(a0),d1
        cmp.w   #$100,d1
        bhs.s   .bld_next
        lsl.w   #2,d1
        tst.l   (a1,d1.w)
        bne.s   .bld_next
        move.l  a0,(a1,d1.w)
.bld_next:
        move.w  $10(a0),d2
        add.w   d2,d2
        adda.w  d2,a0
        dbra    d6,.bld
        movem.l (a7)+,d0-d2/d6/a0-a2
.lookup:
        move.w  CM_OBJ_FIND_ID,d1
        cmp.w   #$100,d1
        bhs.s   .linear_fb
        lsl.w   #2,d1
        lea     cm_objlut_tbl,a0
        move.l  (a0,d1.w),d1
        beq.s   .miss
        movea.l d1,a0
        move.l  d1,d0
        rts
.miss:
        jmp     CM_OBJ_MISS
.empty:
        jmp     CM_OBJ_EMPTY
.linear_fb:
        subq.w  #1,d6
.lscan:
        cmp.w   $e(a0),d1
        beq.s   .lhit
        move.w  $10(a0),d2
        add.w   d2,d2
        adda.w  d2,a0
        dbra    d6,.lscan
        jmp     CM_OBJ_MISS
.lhit:
        move.l  a0,d0
        rts
    endif

; ===========================================================================
; PATCH 7: Fast offscreen->screen viewport copy (TEXT+$005dc)
; STE/Mega STE: non-HOG Blitter (IKBD safe, Mega STE cache auto-clear)
; ST/TT/Falcon: fast 3-store movem.l copy
; ===========================================================================
    if OPT_COPY
fast_copy:
        jsr     CM_CUR_RESTORE
        movem.l d0-d7/a0-a6,-(a7)
        movea.l CM_SCR_PHYS,a0
        movea.l CM_SCR_OFF,a1
        lea     $1410(a0),a0
        lea     $1410(a1),a1
        tst.b   cm_is_ste
        beq.w   .cpu_copy

        ; ---- STE / Mega STE Blitter copy (128 B x 120 rows) ----
        moveq   #0,d7
        move    sr,d0                         ; legal on 68000 STE/Mega STE
        btst    #13,d0
        bne.s   .in_sup
        trap    #9
        moveq   #1,d7
.in_sup:
.wait_prev:
        btst    #7,BLT_CTRL
        bne.s   .wait_prev
        move.w  #2,BLT_SRC_XINC
        move.w  #34,BLT_SRC_YINC              ; 160 - 128 + 2
        move.l  a1,BLT_SRC_ADDR
        moveq   #-1,d0
        move.w  d0,BLT_ENDMASK1
        move.w  d0,BLT_ENDMASK2
        move.w  d0,BLT_ENDMASK3
        move.w  #2,BLT_DST_XINC
        move.w  #34,BLT_DST_YINC
        move.l  a0,BLT_DST_ADDR
        move.w  #64,BLT_XCOUNT                ; 64 words = 128 bytes
        move.w  #120,BLT_YCOUNT               ; 120 rows
        move.b  #2,BLT_HOP                    ; source
        move.b  #3,BLT_OP                     ; replace
        move.b  #0,BLT_SKEW
        move.b  #$80,BLT_CTRL                 ; non-HOG start
.blt_wait:
        nop
        bset    #7,BLT_CTRL
        bne.s   .blt_wait
        tst.w   d7
        beq.s   .copy_done
        trap    #9
        bra.s   .copy_done

.cpu_copy:
        moveq   #119,d7
.crow:
        movem.l (a1),d0-d6/a2-a6              ; 48 B
        movem.l d0-d6/a2-a6,(a0)
        movem.l 48(a1),d0-d6/a2-a6            ; 96 B
        movem.l d0-d6/a2-a6,48(a0)
        movem.l 96(a1),d0-d6/a2               ; 128 B
        movem.l d0-d6/a2,96(a0)
        lea     $a0(a1),a1
        lea     $a0(a0),a0
        dbra    d7,.crow
.copy_done:
        movem.l (a7)+,d0-d7/a0-a6
        jsr     CM_CUR_DRAW
        rts
    endif

; ===========================================================================
; PATCH 8: Falcon 030 YM_MIRROR fix (TEXT+$0c492..$0c4a0)
; Replaces movep.l d0,$0(a0) (bus error on Falcon $ff8804/06) with 3 movep.w
; ===========================================================================
    if OPT_FAL_YM
fix_fal_ym:
        lea     CM_FAL_YM_TBL,a0
        move.l  0(a0,d1.w),d0
        move.w  4(a0,d1.w),d1
        movea.w #$8800,a0
        movep.w d1,0(a0)
        movep.w d0,0(a0)
        swap    d0
        movep.w d0,0(a0)
        jmp     CM_FAL_YM_CONT
    endif

; ===========================================================================
; PATCH 9: Falcon 030 VIDEL ST-Low safety + palette nibble-bleed fix
; ===========================================================================
    if OPT_FAL_VID
; Replaces move.b #0,$ff8260.l (8 B) at TEXT+$0024c
fix_fal_res:
        tst.b   cm_is_falcon
        bne.s   .skip
        move.b  #0,$ff8260.l
.skip:
        rts

; Replaces move.l (a0)+,d1; lsr.l #1,d1; move.l d1,(a1)+ (6 B) at TEXT+$2e6e6
fix_fal_pal:
        move.l  (a0)+,d1
        lsr.l   #1,d1
        tst.b   cm_is_falcon
        beq.s   .ok
        andi.l  #$07770777,d1                 ; prevent bit-0 leak into STE/Falcon nibbles
.ok:
        move.l  d1,(a1)+
        rts
    endif

; ===========================================================================
; PATCH 10: Decoupled dt-scaled smooth movement/turning + 10 Hz world anim
; Lets 16/32 MHz machines render at full unthrottled FPS (up to 50/60 Hz)
; while walking, turning (5 deg steps), and $2f022 object anims stay at 10 Hz.
; 8 MHz STE (dt >= cm_tick_vbls) runs completely untouched.
; ===========================================================================
    if OPT_PACE
; Replaces jsr $2f022.l at TEXT+$26a4a
fast_world_pace:
        movem.l d0-d1,-(a7)
        move.l  cm_frame_vbl,d1
.wait_vbl:
        move.l  CM_VBL_LONG,d0
        cmp.l   d1,d0
        beq.s   .wait_vbl                     ; cap peak rate to vsync (dt >= 1)
        sub.l   d1,d0                         ; d0.l = elapsed VBLs (dt)
        cmp.l   #25,d0                        ; clamp menu/load/wrap gaps
        bls.s   .dt_ok
        moveq   #0,d0
        move.w  cm_tick_vbls,d0
.dt_ok:
        move.l  CM_VBL_LONG,cm_frame_vbl
        move.w  d0,cm_frame_dt

        ; Reset accumulators on room transition so $2f022 always runs on entry
        move.w  CM_AREA_ID,d1
        cmp.w   cm_last_area,d1
        beq.s   .same_area
        move.w  d1,cm_last_area
        clr.l   cm_walk_rem
        clr.w   cm_turn_acc
        move.w  cm_tick_vbls,cm_anim_acc
.same_area:
        add.w   cm_anim_acc,d0
        move.w  cm_tick_vbls,d1
        cmp.w   d1,d0
        blt.s   .skip_anim
        sub.w   d1,d0
        cmp.w   d1,d0                         ; no spiral-of-death catch-up
        blt.s   .acc_ok
        moveq   #0,d0
.acc_ok:
        move.w  d0,cm_anim_acc
        movem.l (a7)+,d0-d1
        jmp     CM_WORLD_ANIM
.skip_anim:
        move.w  d0,cm_anim_acc
        movem.l (a7)+,d0-d1
        rts

; Replaces move.w $26b82.l,$26d42.l (10 B) at TEXT+$2b716
; Scales walk step d2.w by dt/cm_tick_vbls with fractional remainder.
; Preserves all regs except d2.
pace_walk:
        move.w  CM_PLAYER_Y,CM_TARGET_Y
        tst.w   d2
        beq.s   .pw_ret
        move.l  d1,-(a7)
        move.w  cm_frame_dt,d1
        cmp.w   cm_tick_vbls,d1
        bhs.s   .pw_unscaled                  ; 8 MHz STE: leave d2 untouched
        andi.l  #$0000ffff,d2
        mulu.w  d1,d2                         ; d2.l = orig_d2 * dt
        add.l   cm_walk_rem,d2
        divu.w  cm_tick_vbls,d2               ; lo = step, hi = rem
        move.w  d2,d1
        clr.w   d2
        swap    d2
        move.l  d2,cm_walk_rem
        move.w  d1,d2
        bne.s   .pw_done
        moveq   #1,d2                         ; guarantee forward progress
.pw_done:
        move.l  (a7)+,d1
.pw_ret:
        rts
.pw_unscaled:
        clr.l   cm_walk_rem
        move.l  (a7)+,d1
        rts

; Replaces move.w $26b9c.l,d1 (6 B) at TEXT+$2b7da
; Smoothly paces continuous yaw/pitch turns (d0.b in 5..10) into 5 deg steps.
; Preserves all regs except d1 (and clears d7 when 0 steps emitted).
pace_turn:
        move.w  CM_TURN_STEP,d1
        cmp.b   #5,d0
        bcs.w   .pt_ret
        cmp.b   #10,d0
        bhi.w   .pt_ret
        movem.l d2-d3,-(a7)
        move.w  cm_frame_dt,d2
        cmp.w   cm_tick_vbls,d2
        bhs.s   .pt_unscaled                  ; 8 MHz STE: leave d1 untouched

        ; Fresh tap or direction change: pre-charge for zero-lag first step
        move.l  CM_VBL_LONG,d3
        cmp.b   cm_turn_last_dir,d0
        bne.s   .pt_fresh
        sub.l   cm_turn_last_vbl,d3
        moveq   #0,d1
        move.w  d2,d1
        addq.w  #2,d1
        cmp.l   d1,d3
        bhi.s   .pt_fresh
        bra.s   .pt_accum
.pt_fresh:
        move.w  cm_tick_vbls,cm_turn_acc
        move.b  d0,cm_turn_last_dir
.pt_accum:
        move.l  CM_VBL_LONG,cm_turn_last_vbl
        move.w  CM_TURN_STEP,d1
        mulu.w  d2,d1                         ; d1.l = raw_turn * dt
        moveq   #0,d3
        move.w  cm_turn_acc,d3
        add.l   d3,d1
        divu.w  cm_tick_vbls,d1               ; lo = steps, hi = rem
        swap    d1
        move.w  d1,cm_turn_acc
        clr.w   d1
        swap    d1
        tst.w   d1
        bne.s   .pt_done
        clr.w   d7                            ; skip redundant redraw at same angle
.pt_done:
        movem.l (a7)+,d2-d3
.pt_ret:
        rts
.pt_unscaled:
        clr.w   cm_turn_acc
        clr.b   cm_turn_last_dir
        movem.l (a7)+,d2-d3
        rts
    endif

; ---------------------------------------------------------------------------
; Payload variables (appended inside TEXT so new_tlen covers them cleanly)
; ---------------------------------------------------------------------------
        even
span_pat_odd:   dc.l    0,0,0,0
span_save:      dc.l    0,0
hz_save:        dc.l    0
cm_objlut_ptr:  dc.l    0
cm_frame_vbl:   dc.l    0
cm_walk_rem:    dc.l    0
cm_turn_last_vbl: dc.l  0
cm_spirit_last: dc.w    -1
cm_objlut_cnt:  dc.w    0
cm_frame_dt:    dc.w    5
cm_anim_acc:    dc.w    5
cm_turn_acc:    dc.w    0
cm_last_area:   dc.w    -1
cm_tick_vbls:   dc.w    5
cm_turn_last_dir: dc.b  0
cm_is_ste:      dc.b    0
cm_is_falcon:   dc.b    0
        even
    if OPT_OBJLUT
cm_objlut_tbl:  dcb.l   256,0
    endif
payload_end:
