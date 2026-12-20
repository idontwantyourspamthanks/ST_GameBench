; Relocatable optimization payload for The 3D Construction Kit v1.20
; Works for BOTH 3DKIT.PRG (E_DELTA=$132b4, IS_3DKIT=1) and RUNNER (E_DELTA=$00000, IS_3DKIT=0).
;
; Assembled twice by tools/kitpatch.py with vasmm68k_mot -Fbin -m68000 -no-opt:
;   -DORG_BASE=0         and   -DORG_BASE=$100000
; Every longword differing by exactly $100000 is automatically added to the
; TOS PRG relocation table. Never use PC-relative refs to the base program!

; ---------------------------------------------------------------------------
; Engine addresses (RUNNER offset + E_DELTA + ORG_BASE)
; ---------------------------------------------------------------------------
E_SPAN_MASKS    equ ORG_BASE+E_DELTA+$041e0   ; 3DKIT+$17494 ($29a0a) left[16], right[16]
E_VERT_BUF      equ ORG_BASE+E_DELTA+$04264   ; 3DKIT+$17518 ($29a8e)
E_PAT_D4        equ ORG_BASE+E_DELTA+$042e4   ; 3DKIT+$17598 ($29b0e)
E_PAT_D5        equ ORG_BASE+E_DELTA+$042e8   ; 3DKIT+$1759c ($29b12)
E_DITHER_TBL    equ ORG_BASE+E_DELTA+$0443e   ; 3DKIT+$176f2 ($29c68)
E_POLY_LINE_FB  equ ORG_BASE+E_DELTA+$0456a   ; 3DKIT+$1781e ($29d94)

E_FCL_CNT       equ ORG_BASE+E_DELTA+$06460   ; 3DKIT+$19714 ($2bc8a)
E_FCL_TBL       equ ORG_BASE+E_DELTA+$06462   ; 3DKIT+$19716 ($2bc8c)
E_FCL_SEC       equ ORG_BASE+E_DELTA+$06a48   ; 3DKIT+$19cfc ($2c272)
E_FCL_DISPATCH  equ ORG_BASE+E_DELTA+$06a92   ; 3DKIT+$19d46 ($2c2bc)

E_TEXT_W        equ ORG_BASE+E_DELTA+$0858c   ; 3DKIT+$1b840 ($2ddb6)
E_TEXT_H        equ ORG_BASE+E_DELTA+$0858e   ; 3DKIT+$1b842 ($2ddb8)
E_TEXT_MAXY     equ ORG_BASE+E_DELTA+$08590   ; 3DKIT+$1b844 ($2ddba)
E_TEXT_MAXX     equ ORG_BASE+E_DELTA+$08592   ; 3DKIT+$1b846 ($2ddbc)
E_TEXT_CURY     equ ORG_BASE+E_DELTA+$08594   ; 3DKIT+$1b848 ($2ddbe)
E_TEXT_CURX     equ ORG_BASE+E_DELTA+$08596   ; 3DKIT+$1b84a ($2ddc0)
E_TEXT_CNT      equ ORG_BASE+E_DELTA+$08598   ; 3DKIT+$1b84c ($2ddc2)
E_TEXT_CMASK    equ ORG_BASE+E_DELTA+$0859e   ; 3DKIT+$1b852 ($2ddc8)
E_TEXT_MASKW    equ ORG_BASE+E_DELTA+$085a0   ; 3DKIT+$1b854 ($2ddca)
E_TEXT_FLAGS    equ ORG_BASE+E_DELTA+$085a2   ; 3DKIT+$1b856 ($2ddcc)
E_TEXT_FLAGS2   equ ORG_BASE+E_DELTA+$085a3   ; 3DKIT+$1b857 ($2ddcd)
E_TEXT_SCR      equ ORG_BASE+E_DELTA+$085c8   ; 3DKIT+$1b87c ($2ddf2)
E_TEXT_SHIFT    equ ORG_BASE+E_DELTA+$085cc   ; 3DKIT+$1b880 ($2ddf6)
E_TEXT_CONT     equ ORG_BASE+E_DELTA+$08640   ; 3DKIT+$1b8f4 ($2de6a)
E_TEXT_DECA     equ ORG_BASE+E_DELTA+$086a0   ; 3DKIT+$1b954 ($2deca)
E_TEXT_NL       equ ORG_BASE+E_DELTA+$08978   ; 3DKIT+$1bc2c ($2e1a2)
E_TEXT_DFFA     equ ORG_BASE+E_DELTA+$087d0   ; 3DKIT+$1ba84 ($2dffa)
E_TEXT_TBL      equ ORG_BASE+E_DELTA+$089e4   ; 3DKIT+$1bc98 ($2e20e)

E_SELBOX_CNT    equ ORG_BASE+E_DELTA+$09178   ; 3DKIT+$1c42c ($2e9a2)
E_SELBOX_SCR    equ ORG_BASE+E_DELTA+$0917a   ; 3DKIT+$1c42e ($2e9a4)
E_VBL_AFTER_RST equ ORG_BASE+E_DELTA+$09674   ; 3DKIT+$1c928 ($2ee9e)
E_VBL_AFTER_DRW equ ORG_BASE+E_DELTA+$0975c   ; 3DKIT+$1ca10 ($2ef86)

E_SND_DIS       equ ORG_BASE+E_DELTA+$0cc82   ; 3DKIT+$1ff36 ($324ac)
E_SMP_DIV       equ ORG_BASE+E_DELTA+$0cc84   ; 3DKIT+$1ff38 ($324ae)
E_SMP_BANK      equ ORG_BASE+E_DELTA+$0cca2   ; 3DKIT+$1ff56 ($324cc)
E_SMP_DONE      equ ORG_BASE+E_DELTA+$0ccaa   ; 3DKIT+$1ff5e ($324d4)
E_SMP_LOOP      equ ORG_BASE+E_DELTA+$0ccb0   ; 3DKIT+$1ff64 ($324da)
E_SMP_VAR1      equ ORG_BASE+E_DELTA+$0ccb2   ; 3DKIT+$1ff66 ($324dc)
E_SMP_PRIO      equ ORG_BASE+E_DELTA+$0ccb4   ; 3DKIT+$1ff68 ($324de)
E_PLAY_SMP_CONT equ ORG_BASE+E_DELTA+$0cd30   ; 3DKIT+$1ffe4 ($3255a)
E_SND_DIS_CONT  equ ORG_BASE+E_DELTA+$0ceb4   ; 3DKIT+$20168 ($326de)

E_CUR_HIDDEN    equ ORG_BASE+E_DELTA+$0db8a   ; 3DKIT+$20e3e ($333b4)
E_CUR_DRAW      equ ORG_BASE+E_DELTA+$0dbae   ; 3DKIT+$20e62 ($333d8)
E_CUR_RESTORE   equ ORG_BASE+E_DELTA+$0ddda   ; 3DKIT+$2108e ($33604)

E_MOUSE_MOVED   equ ORG_BASE+E_DELTA+$0e3d8   ; 3DKIT+$2168c ($33c02)
E_MOUSE_XY      equ ORG_BASE+E_DELTA+$0e3da   ; 3DKIT+$2168e ($33c04)
E_FRONT_SCR     equ ORG_BASE+E_DELTA+$0e756   ; 3DKIT+$21a0a ($33f80)
E_BACK_SCR      equ ORG_BASE+E_DELTA+$0e75e   ; 3DKIT+$21a12 ($33f88)

E_MODE_FLAG     equ ORG_BASE+E_DELTA+$0efa8   ; 3DKIT+$2225c ($347d2)
E_POLY_NVERT    equ ORG_BASE+E_DELTA+$0f6e8   ; 3DKIT+$2299c ($34f12)
E_POLY_COLOR    equ ORG_BASE+E_DELTA+$0f7fe   ; 3DKIT+$22ab2 ($35028)
E_FONT_PTR      equ ORG_BASE+E_DELTA+$10476   ; 3DKIT+$2372a ($35ca0)

    if IS_3DKIT
E_STATUS_BUF    equ ORG_BASE+$0a562           ; 3DKIT status bar text buffer ($01cad8)
    endif

; STE DMA sound registers
DMASND_CTRL     equ $ffff8901
DMASND_BASE_HI  equ $ffff8903
DMASND_BASE_MID equ $ffff8905
DMASND_BASE_LO  equ $ffff8907
DMASND_END_HI   equ $ffff890f
DMASND_END_MID  equ $ffff8911
DMASND_END_LO   equ $ffff8913
DMASND_MODE     equ $ffff8921

; ---------------------------------------------------------------------------
; Payload header table (fixed offsets from PAYLOAD_OFF so kitpatch.py finds entries)
; ---------------------------------------------------------------------------
        org     ORG_BASE+PAYLOAD_OFF

payload_start:
        dc.l    $33444b50                     ; +00 magic '3DKP'
    if OPT_SPAN
        dc.l    fast_poly_draw                ; +04
    else
        dc.l    0
    endif
    if OPT_CURSOR
        dc.l    fast_vbl_cursor               ; +08
        dc.l    fast_vbl_flip_cur             ; +0c
    else
        if OPT_DMA
        dc.l    fast_vbl_dma_only             ; +08 (DMA VBL poll when cursor patch off)
        else
        dc.l    0
        endif
        dc.l    0
    endif
    if OPT_TEXT
        dc.l    fast_text                     ; +10
    else
        dc.l    0
    endif
    if OPT_FCL
        dc.l    fast_fcl_lookup               ; +14
    else
        dc.l    0
    endif
    if OPT_DMA
        dc.l    fast_dma_play                 ; +18
        dc.l    fast_dma_stop                 ; +1c
        dc.l    fast_dma_dis                  ; +20
    else
        dc.l    0
        dc.l    0
        dc.l    0
    endif
    if IS_3DKIT
    if OPT_GIZMO
        dc.l    gizmo_render                  ; +24
        dc.l    gizmo_vp_click                ; +28
        dc.l    gizmo_ed_poll                 ; +2c
        dc.l    gizmo_sel_click               ; +30
        dc.l    gizmo_main_click              ; +34
    else
        dc.l    0
        dc.l    0
        dc.l    0
        dc.l    0
        dc.l    0
    endif
    else
        dc.l    0
        dc.l    0
        dc.l    0
        dc.l    0
        dc.l    0
    endif

; ===========================================================================
; PATCH 1 (v3): Inlined, 16.16 fixed-point swap, XOR-mask, unrolled span fill
; Replaces 3DKIT+$175a0 ($029b16) / RUNNER+$042ec
; ===========================================================================
    if OPT_SPAN
fast_poly_draw:
        move.w  E_POLY_NVERT,d7
        cmp.w   #2,d7
        ble.w   .line_fallback

        ; Compute odd-scanline dither longs (d4, d5) identically to original
        move.w  E_POLY_COLOR,d4
        andi.w  #$000f,d4
        asl.w   #3,d4
        lea     E_DITHER_TBL,a0
        move.l  (a0,d4.w),d0
        move.l  4(a0,d4.w),d1
        lsr.l   #1,d0
        lsr.l   #1,d1
        move.w  E_POLY_COLOR,d4
        andi.w  #$0f00,d4
        lsr.w   #5,d4
        or.l    (a0,d4.w),d0
        or.l    4(a0,d4.w),d1
        move.l  d0,E_PAT_D4
        move.l  d1,E_PAT_D5

        ; Store even (idx 0) and odd (idx 8) pairs contiguously for branchless select
        lea     span_pat_odd(pc),a0
        move.l  d0,(a0)+                      ; +0 = d4_odd
        move.l  d1,(a0)+                      ; +4 = d5_odd
        ror.w   #1,d0
        swap    d0
        ror.w   #1,d0
        swap    d0
        ror.w   #1,d1
        swap    d1
        ror.w   #1,d1
        swap    d1
        move.l  d0,(a0)+                      ; +8 = d4_even
        move.l  d1,(a0)+                      ; +12 = d5_even

        ; Flip Y ($c7 - y) and locate top vertex (exact match to $29b62..$29bb0)
        move.w  #$7fff,d0
        move.l  d7,d6
        lsl.w   #2,d6
        subq.w  #1,d7
        lea     E_VERT_BUF,a0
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

        movea.l E_BACK_SCR,a6
        move.w  d0,d1
        lsl.w   #2,d0
        add.w   d1,d0
        lsl.w   #5,d0
        adda.w  d0,a6
        move.w  2(a4),d7
        addq.w  #4,a3
        subq.w  #4,a4
        lea     E_SPAN_MASKS,a0
        bra.w   .check_left

.line_fallback:
        jmp     E_POLY_LINE_FB

        ; -------------------------------------------------------------------
        ; Inlined span fill for one scanline (edge d0/d1/d5/d6 are 16.16 FP!)
        ; -------------------------------------------------------------------
.draw_span:
        movea.l d0,a2                         ; save edge d0 (16.16)
        movea.l d1,a5                         ; save edge d1 (16.16)
        lea     span_save(pc),a1
        move.l  d5,(a1)+                      ; save edge d5
        move.l  d6,(a1)                       ; save edge d6

        ; Select odd (d7&1==1 -> offset 0) vs even (d7&1==0 -> offset 8)
        moveq   #1,d2
        and.w   d7,d2
        eori.w  #1,d2
        lsl.w   #3,d2
        lea     span_pat_odd(pc),a1
        adda.w  d2,a1
        move.l  (a1)+,d4
        move.l  (a1),d5

        ; 16.16 -> integer X in 4 cycles each (swap instead of lsr.l #8!)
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
        andi.w  #$00f8,d2                     ; c0 = byte offset of left chunk
        lea     (a6,d2.w),a1                  ; a1 = write ptr
        move.w  d1,d3
        lsr.w   #1,d3
        andi.w  #$00f8,d3                     ; c1 = byte offset of right chunk
        andi.w  #$000f,d0
        andi.w  #$000f,d1
        asl.w   #2,d0
        asl.w   #2,d1
        move.l  (a0,d0.w),d6                  ; d6 = lmask
        cmp.w   d2,d3
        beq.w   .single_chunk

        ; ---- Multi-chunk span (c0 < c1), 1-pass XOR-mask edges ----
        sub.w   d2,d3                         ; d3 = c1 - c0
        move.l  (a1),d0
        eor.l   d4,d0
        and.l   d6,d0
        eor.l   d0,(a1)+
        move.l  (a1),d0
        eor.l   d5,d0
        and.l   d6,d0
        eor.l   d0,(a1)+

        subq.w  #8,d3                         ; d3 = 8 * (# full middle chunks)
        beq.s   .do_right
        cmpi.w  #144,d3
        bhi.s   .mid_loop
        lsr.w   #1,d3                         ; 4 bytes per unrolled chunk pair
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
        move.l  $40(a0,d1.w),d6               ; d6 = rmask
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
        and.l   $40(a0,d1.w),d6               ; mask = lmask & rmask
        move.l  (a1),d0
        eor.l   d4,d0
        and.l   d6,d0
        eor.l   d0,(a1)+
        move.l  (a1),d0
        eor.l   d5,d0
        and.l   d6,d0
        eor.l   d0,(a1)+

.span_done:
        move.l  a2,d0                         ; restore edge d0 (16.16)
        move.l  a5,d1                         ; restore edge d1 (16.16)
        lea     span_save(pc),a1
        move.l  (a1)+,d5                      ; restore edge d5
        move.l  (a1),d6                       ; restore edge d6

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
        lsl.l   #8,d5                         ; exact 24.8 -> 16.16 slope!
        move.w  (a3),d0
        swap    d0
        clr.w   d0                            ; exact X << 16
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
        lsl.l   #8,d6                         ; exact 24.8 -> 16.16 slope!
        move.w  (a4),d1
        swap    d1
        clr.w   d1                            ; exact X << 16
        add.l   d6,d1
        cmpa.l  a3,a4
        blt.w   .draw_span
        bra.w   .draw_span
.poly_done:
        rts

span_pat_odd:   dc.l    0,0
span_pat_even:  dc.l    0,0
span_save:      dc.l    0,0
    endif

; ===========================================================================
; PATCH 2: Dirty-skip software mouse cursor redraw inside VBL (+ DMA VBL poll)
; Replaces jsr $33604 at 3DKIT+$1c922 ($02ee98) / RUNNER+$0966e
; And jsr $333d8 at 3DKIT+$1c828 ($02ed9e) / RUNNER+$09574
; ===========================================================================
    if OPT_CURSOR
fast_vbl_cursor:
        if OPT_DMA
        bsr.w   dma_vbl_poll
        endif
        tst.b   E_MOUSE_MOVED
        bne.s   .do_cursor
        tst.l   E_SELBOX_SCR
        bne.s   .do_cursor
        tst.w   E_SELBOX_CNT
        bgt.s   .do_cursor
        tst.w   E_CUR_HIDDEN
        bne.s   .do_cursor
        move.l  E_FRONT_SCR,d0
        cmp.l   cur_last_scr(pc),d0
        bne.s   .do_cursor
        move.l  E_MOUSE_XY,d1
        cmp.l   cur_last_xy(pc),d1
        bne.s   .do_cursor
        move.w  E_MODE_FLAG,d2
        cmp.w   cur_last_mode(pc),d2
        bne.s   .do_cursor
        jmp     E_VBL_AFTER_DRW

.do_cursor:
        lea     cur_last_scr(pc),a0
        move.l  E_FRONT_SCR,(a0)+
        move.l  E_MOUSE_XY,(a0)+
        move.w  E_MODE_FLAG,(a0)+
        jsr     E_CUR_RESTORE
        jmp     E_VBL_AFTER_RST

fast_vbl_flip_cur:
        jsr     E_CUR_DRAW
        lea     cur_last_scr(pc),a0
        move.l  E_FRONT_SCR,(a0)+
        move.l  E_MOUSE_XY,(a0)+
        move.w  E_MODE_FLAG,(a0)+
        rts

cur_last_scr:   dc.l    $ffffffff
cur_last_xy:    dc.l    $ffffffff
cur_last_mode:  dc.w    $7fff
    else
        if OPT_DMA
fast_vbl_dma_only:
        bsr.w   dma_vbl_poll
        jsr     E_CUR_RESTORE
        jmp     E_VBL_AFTER_RST
        endif
    endif

; ===========================================================================
; PATCH 3 (v2): Fast 6x6 fg=2/bg=6 text renderer + per-screen dirty-char diff
; Replaces 3DKIT+$1b8da ($02de50) / RUNNER+$08626 (10 bytes)
; ===========================================================================
    if OPT_TEXT
fast_text:
        move.w  E_TEXT_MAXX,E_TEXT_CURX
        move.w  E_TEXT_MAXY,E_TEXT_CURY
        jsr     E_CUR_RESTORE

        if IS_3DKIT
        ; Any non-status-bar text call or mode change invalidates both status shadows
        move.l  a6,d0
        cmpi.l  #E_STATUS_BUF,d0
        bne.s   .inv_and_check
        move.w  E_MODE_FLAG,d0
        cmp.w   sb_last_mode(pc),d0
        beq.s   .sb_mode_ok
.inv_and_check:
        lea     sb_scr0(pc),a0
        clr.l   (a0)+                         ; sb_scr0 = 0
        clr.l   (a0)+                         ; sb_scr1 = 0
        move.w  E_MODE_FLAG,(a0)              ; sb_last_mode
.sb_mode_ok:
        endif

.no_shadow:
        ; Check eligibility for ultra-fast 6x6 fg=2/bg=6 opaque path (Editor status bar!)
        cmpi.w  #$0026,d2
        bne.w   .fallback
        tst.b   E_TEXT_FLAGS2
        bne.w   .fallback
        movea.l E_FONT_PTR,a3
        cmpi.w  #6,(a3)                       ; font width == 6
        bne.w   .fallback
        cmpi.w  #6,2(a3)                      ; font height == 6
        bne.w   .fallback

        ; Store font metrics exactly like original
        move.w  #6,E_TEXT_W
        move.w  #6,E_TEXT_H
        move.w  #$03ff,E_TEXT_MASKW
        move.w  d7,E_TEXT_CNT
        move.w  d2,d3
        andi.w  #$000f,d2
        lsl.w   #2,d2
        lea     E_TEXT_TBL,a1
        movea.l (a1,d2.w),a5
        lsr.w   #4,d3
        andi.w  #$000f,d3
        lsl.w   #2,d3
        movea.l $40(a1,d3.w),a4
        movea.l E_TEXT_SCR,a0
        move.w  E_TEXT_SHIFT,d4
        addq.w  #4,a3                         ; a3 = font glyph bitmap start (12 bytes/char)

        ; Setup per-screen dirty-char shadow ptr in a5 (0 if shadow disabled for this call)
        suba.l  a5,a5
        if IS_3DKIT
        move.l  a6,d0
        cmpi.l  #E_STATUS_BUF,d0
        bne.s   .sh_ready
        move.l  a0,d0
        cmp.l   sb_scr0(pc),d0
        beq.s   .use_sh0
        cmp.l   sb_scr1(pc),d0
        beq.s   .use_sh1
        ; Allocate free slot (0 if empty, else 1 if empty, else evict 0) and mark dirty
        lea     sb_scr0(pc),a1
        tst.l   (a1)
        beq.s   .alloc0
        tst.l   4(a1)
        beq.s   .alloc1
.alloc0:
        move.l  d0,(a1)
        lea     sb_buf0(pc),a5
        bra.s   .fill_ff
.alloc1:
        move.l  d0,4(a1)
        lea     sb_buf1(pc),a5
.fill_ff:
        movea.l a5,a1
        moveq   #15,d3                        ; 16 longs = 64 bytes
        moveq   #-1,d0
.ff_l:  move.l  d0,(a1)+
        dbra    d3,.ff_l
        bra.s   .sh_ready
.use_sh0:
        lea     sb_buf0(pc),a5
        bra.s   .sh_ready
.use_sh1:
        lea     sb_buf1(pc),a5
.sh_ready:
        endif

        ; Precompute d6 = KEEP mask (0 in cell), d1 = CELL mask (1 in cell)
        move.l  E_TEXT_CMASK,d6
        rol.l   d4,d6
        move.l  d6,d1
        not.l   d1

        movea.l a0,a2
        move.w  d4,d5
        subq.w  #6,d5
        bpl.s   .next_ch
        addq.w  #8,a2
        addi.w  #16,d5

.next_ch:
        move.b  (a6),d0
        beq.w   .done
        cmpi.b  #$1b,d0
        beq.w   .fallback_mid
        addq.w  #1,a6

        ; Dirty-char check (only when a5 != 0 and col < 64)
        move.l  a5,d3
        beq.s   .draw_ch
        cmp.b   (a5),d0
        bne.s   .mark_dirty
        addq.w  #1,a5
        bra.w   .advance_ch
.mark_dirty:
        move.b  d0,(a5)+

.draw_ch:
        ; Compute glyph ptr = a3 + ((char - $20) * 12)
        ext.w   d0
        subi.w  #$20,d0
        lsl.w   #2,d0
        move.w  d0,d3
        add.w   d0,d0
        add.w   d3,d0
        lea     (a3,d0.w),a1

        ; Choose single-chunk-hi, single-chunk-lo, or straddle loop
        tst.w   d1
        beq.s   .only_hi
        swap    d1
        tst.w   d1
        beq.s   .only_lo
        swap    d1
        bra.w   .straddle

; ---- Fits strictly in (a0)..6(a0) ----
.only_hi:
        swap    d6
        swap    d1
        moveq   #5,d7
.hi_loop:
        moveq   #0,d0
        move.w  (a1)+,d0
        lsl.l   d4,d0
        swap    d0
        and.w   d6,(a0)
        or.w    d1,2(a0)
        or.w    d1,4(a0)
        tst.w   d0
        beq.s   .hi_zero
        not.w   d0
        and.w   d0,4(a0)
.hi_zero:
        and.w   d6,6(a0)
        lea     $a0(a0),a0
        dbra    d7,.hi_loop
        btst    #0,E_TEXT_FLAGS
        bne.s   .hi_skip_bot
        and.w   d6,(a0)
        or.w    d1,2(a0)
        or.w    d1,4(a0)
        and.w   d6,6(a0)
.hi_skip_bot:
        swap    d6
        swap    d1
        bra.w   .advance_ch

; ---- Fits strictly in 8(a0)..14(a0) ----
.only_lo:
        swap    d1
        moveq   #5,d7
.lo_loop:
        move.w  (a1)+,d0
        lsl.w   d4,d0
        and.w   d6,8(a0)
        or.w    d1,10(a0)
        or.w    d1,12(a0)
        tst.w   d0
        beq.s   .lo_zero
        not.w   d0
        and.w   d0,12(a0)
.lo_zero:
        and.w   d6,14(a0)
        lea     $a0(a0),a0
        dbra    d7,.lo_loop
        btst    #0,E_TEXT_FLAGS
        bne.w   .advance_ch
        and.w   d6,8(a0)
        or.w    d1,10(a0)
        or.w    d1,12(a0)
        and.w   d6,14(a0)
        bra.w   .advance_ch

; ---- Straddles 16-px chunk boundary ----
.straddle:
        moveq   #5,d7
.st_loop:
        moveq   #0,d0
        move.w  (a1)+,d0
        lsl.l   d4,d0
        not.l   d0
        and.w   d6,8(a0)
        or.w    d1,10(a0)
        or.w    d1,12(a0)
        and.w   d0,12(a0)
        and.w   d6,14(a0)
        swap    d6
        swap    d1
        swap    d0
        and.w   d6,(a0)
        or.w    d1,2(a0)
        or.w    d1,4(a0)
        and.w   d0,4(a0)
        and.w   d6,6(a0)
        swap    d6
        swap    d1
        lea     $a0(a0),a0
        dbra    d7,.st_loop
        btst    #0,E_TEXT_FLAGS
        bne.w   .advance_ch
        and.w   d6,8(a0)
        or.w    d1,10(a0)
        or.w    d1,12(a0)
        and.w   d6,14(a0)
        swap    d6
        swap    d1
        and.w   d6,(a0)
        or.w    d1,2(a0)
        or.w    d1,4(a0)
        and.w   d6,6(a0)
        swap    d6
        swap    d1

.advance_ch:
        movea.l a2,a0
        move.w  d5,d4
        subq.w  #6,d5
        bpl.s   .no_chunk_adv
        addq.w  #8,a2
        addi.w  #16,d5
.no_chunk_adv:
        move.l  E_TEXT_CMASK,d6
        rol.l   d4,d6
        move.l  d6,d1
        not.l   d1
        subq.w  #1,E_TEXT_CNT
        subq.w  #6,E_TEXT_CURX
        ble.s   .wrap_fallback
        tst.w   E_TEXT_CNT
        bne.w   .next_ch

.done:
        jmp     E_TEXT_DFFA

.wrap_fallback:
        move.l  a0,E_TEXT_SCR
        move.w  d4,E_TEXT_SHIFT
        move.b  #$4e,d0
        addq.w  #2,E_TEXT_CNT
        jsr     E_TEXT_NL
        tst.w   E_TEXT_CNT
        beq.s   .done
        movea.l E_TEXT_SCR,a0
        movea.l a0,a2
        move.w  E_TEXT_SHIFT,d4
        move.w  d4,d5
        subq.w  #6,d5
        bpl.s   .wf_ok
        addq.w  #8,a2
        addi.w  #16,d5
.wf_ok:
.fallback_mid:
        ; Restore a5 (bg[6]) and invalidate shadows before jumping into original loop
        if IS_3DKIT
        lea     sb_scr0(pc),a1
        clr.l   (a1)+
        clr.l   (a1)
        endif
        lea     E_TEXT_TBL,a1
        movea.l $18(a1),a5                    ; bg[6] = 6 * 4 = $18
        move.l  a3,d0
        subq.l  #4,d0
        movea.l d0,a3
        jmp     E_TEXT_DECA

.fallback:
        jmp     E_TEXT_CONT

        if IS_3DKIT
sb_scr0:        dc.l    0
sb_scr1:        dc.l    0
sb_last_mode:   dc.w    $7fff
sb_buf0:        dcb.b   64,$ff
sb_buf1:        dcb.b   64,$ff
        endif
    endif

; ===========================================================================
; PATCH 4: O(1) 256-entry FCL opcode jump table
; Replaces 3DKIT+$19cde ($02c254) / RUNNER+$06a2a (8 bytes)
; ===========================================================================
    if OPT_FCL
fast_fcl_lookup:
        tst.b   fcl_init
        bne.s   .ready
        movem.l d0-d1/d7/a1-a2,-(a7)
        lea     E_FCL_TBL,a1
        lea     fcl_lut(pc),a2
        move.w  E_FCL_CNT,d7
        subq.w  #1,d7
        bmi.s   .init_done
.init_loop:
        move.l  (a1)+,d0                      ; opcode
        move.l  (a1)+,d1                      ; handler ptr
        cmpi.l  #255,d0
        bhi.s   .init_next
        add.w   d0,d0
        add.w   d0,d0
        move.l  d1,(a2,d0.w)
.init_next:
        dbra    d7,.init_loop
.init_done:
        lea     fcl_init(pc),a1
        st.b    (a1)
        movem.l (a7)+,d0-d1/d7/a1-a2
.ready:
        move.w  (a0),d0
        andi.w  #$00ff,d0
        add.w   d0,d0
        add.w   d0,d0
        lea     fcl_lut(pc),a1
        move.l  (a1,d0.w),d7
        beq.s   .miss
        movea.l d7,a2
        moveq   #0,d7
        jmp     E_FCL_DISPATCH
.miss:
        move.w  (a0),d0
        andi.l  #$000000ff,d0
        jmp     E_FCL_SEC

fcl_init:       dc.w    0
        align   2
fcl_lut:        dcb.l   256,0
    endif

; ===========================================================================
; PATCH 5: STE/Mega STE hardware DMA audio backend for SAMPLES.BNK
; Strictly guarded by _MCH cookie == 1 (STE / Mega STE); ST/TT/Falcon keep YM.
; Never touches YM reg 7 or 14.
; ===========================================================================
    if OPT_DMA
dma_probe:
        move.l  d0,-(a7)
        move.l  a0,-(a7)
        lea     dma_probed(pc),a0
        st.b    (a0)
        movea.l ($05a0).w,a0                  ; _p_cookies
        move.l  a0,d0
        beq.s   .no_dma
.ck_loop:
        move.l  (a0)+,d0
        beq.s   .no_dma
        cmpi.l  #$5f4d4348,d0                 ; '_MCH'
        beq.s   .got_mch
        addq.w  #4,a0
        bra.s   .ck_loop
.got_mch:
        move.l  (a0),d0
        swap    d0
        cmpi.w  #1,d0                         ; 1 = STE / Mega STE
        bne.s   .no_dma
        lea     dma_avail(pc),a0
        st.b    (a0)
.no_dma:
        movea.l (a7)+,a0
        move.l  (a7)+,d0
        rts

; Replaces 3DKIT+$1ffdc ($032552) / RUNNER+$0cd28 (8 bytes)
fast_dma_play:
        tst.b   dma_probed
        bne.s   .probed
        bsr.s   dma_probe
.probed:
        tst.b   dma_avail
        bne.s   .ste_play
        ; Non-STE fallback: execute overwritten instructions and resume original YM player
        move.w  d1,d4
        tst.w   E_SND_DIS
        jmp     E_PLAY_SMP_CONT

.ste_play:
        move.w  d1,d4
        tst.w   E_SND_DIS
        bne.w   .ret
        subq.w  #1,d0
        bmi.w   .ret
        subq.w  #1,d3
        bpl.s   .ok3
        clr.w   d3
.ok3:
        move.w  d3,E_SMP_LOOP
        clr.w   E_SMP_DONE
        clr.b   $fffffa19.w                   ; stop Timer A
        clr.b   DMASND_CTRL.w                 ; stop any prior DMA
        movem.l d0-d4/a0,-(a7)
        lea     dma_active(pc),a0
        clr.b   (a0)                          ; prevent VBL poll race during setup
        movea.l E_SMP_BANK,a0
.walk:
        move.l  (a0)+,d1                      ; sample length (long)
        addq.w  #2,a0                         ; skip 2-byte header word
        dbra    d0,.walk_next
        bra.s   .found
.walk_next:
        adda.l  d1,a0
        bra.s   .walk
.found:
        andi.l  #$0000ffff,d4
        cmp.l   d1,d4
        bge.s   .no_off
        adda.l  d4,a0
        sub.l   d4,d1
.no_off:
        ; Even-align start & end for STE DMA
        move.l  a0,d0
        addq.l  #1,d0
        andi.l  #$fffffffe,d0
        add.l   d0,d1
        andi.l  #$fffffffe,d1
        cmp.l   d0,d1
        ble.s   .skip_trig

        ; Program DMA start address ($ff8903/05/07)
        move.b  d0,DMASND_BASE_LO.w
        lsr.l   #8,d0
        move.b  d0,DMASND_BASE_MID.w
        lsr.l   #8,d0
        move.b  d0,DMASND_BASE_HI.w

        ; Program DMA end address ($ff890f/11/13)
        move.b  d1,DMASND_END_LO.w
        lsr.l   #8,d1
        move.b  d1,DMASND_END_MID.w
        lsr.l   #8,d1
        move.b  d1,DMASND_END_HI.w

        ; Select rate: mono 6258 Hz ($80) if div > 16, else 12517 Hz ($81)
        move.b  #$80,d0
        cmpi.w  #16,E_SMP_DIV
        bgt.s   .set_mode
        move.b  #$81,d0
.set_mode:
        move.b  d0,DMASND_MODE.w
        move.b  #1,DMASND_CTRL.w              ; play once
        lea     dma_active(pc),a0
        st.b    (a0)
.skip_trig:
        movem.l (a7)+,d0-d4/a0
.ret:
        rts

; Replaces bclr.b #5,$fa13.w; bclr.b #5,$fa07.w at 3DKIT+$1ffae ($032524) / RUNNER+$0ccfa
fast_dma_stop:
        bclr.b  #5,$fffffa13.w
        bclr.b  #5,$fffffa07.w
        tst.b   dma_avail
        beq.s   .st_done
        clr.b   DMASND_CTRL.w
        move.l  a0,-(a7)
        lea     dma_active(pc),a0
        clr.b   (a0)
        movea.l (a7)+,a0
.st_done:
        rts

; Replaces st.b E_SND_DIS at 3DKIT+$20162 ($0326d8) / RUNNER+$0ceae
fast_dma_dis:
        st.b    E_SND_DIS
        tst.b   dma_avail
        beq.s   .dis_done
        clr.b   DMASND_CTRL.w
        lea     dma_active(pc),a0
        clr.b   (a0)
.dis_done:
        jmp     E_SND_DIS_CONT

; Called once per VBL to advance loop counter / mark sample finished
dma_vbl_poll:
        tst.b   dma_active
        beq.s   .poll_done
        btst.b  #0,DMASND_CTRL.w
        bne.s   .poll_done
        subq.w  #1,E_SMP_LOOP
        bmi.s   .dma_finished
        move.b  #1,DMASND_CTRL.w
        rts
.dma_finished:
        lea     dma_active(pc),a0
        clr.b   (a0)
        move.w  #-1,E_SMP_DONE
        clr.w   E_SMP_VAR1
        clr.w   E_SMP_PRIO
.poll_done:
        rts

dma_probed:     dc.b    0
dma_avail:      dc.b    0
dma_active:     dc.b    0
        align   1
    endif

    if IS_3DKIT
    if OPT_GIZMO
        include "kit_gizmo.s"
    endif
    endif

payload_end:
