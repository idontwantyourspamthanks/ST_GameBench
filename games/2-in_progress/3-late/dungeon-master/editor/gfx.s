; ============================================================================
; editor/gfx.s — Parchment 320x200 ST-Low 4bpp Graphics & Software Cursor
; Canvas palette from illustrations.py (picker installs its own inks):
;   0=$0653 warm parchment  1=$0542 dot/shadow   2=$0210 dark ink/bar
;   3=$0321 mortar/edge     4=$0432 brick dark   5=$0764 floor light
;   6=$0742 wood door       7=$0505 violet       8=$0111 pit/black
;   9=$0040 dark green     10=$0060 leaf green  11=$0047 tele dark
;  12=$0067 cyan/mirror    13=$0710 red/danger  14=$0760 gold/sign
;  15=$0776 cream text
; ============================================================================

; gfx_clear(d0.w = color 0..15)
gfx_clear:
        movem.l d0-d3/a0,-(sp)
        bsr     color_to_planewords
        movea.l ed_screen,a0
        move.w  #3999,d3                ; 32000 / 8 = 4000 groups of 4 words
.gc_lp: move.l  d1,(a0)+
        move.l  d2,(a0)+
        dbf     d3,.gc_lp
        movem.l (sp)+,d0-d3/a0
        rts

; color_to_planewords(d0.w = 0..15) -> d1.l = (p0<<16)|p1, d2.l = (p2<<16)|p3
color_to_planewords:
        moveq   #0,d1
        moveq   #0,d2
        btst    #0,d0
        beq.s   .cp1
        ori.l   #$FFFF0000,d1
.cp1:   btst    #1,d0
        beq.s   .cp2
        ori.w   #$FFFF,d1
.cp2:   btst    #2,d0
        beq.s   .cp3
        ori.l   #$FFFF0000,d2
.cp3:   btst    #3,d0
        beq.s   .cp4
        ori.w   #$FFFF,d2
.cp4:   rts

; gfx_put_pixel(d0.w=x, d1.w=y, d2.w=col)
gfx_put_pixel:
        movem.l d0-d4/a0,-(sp)
        cmpi.w  #320,d0
        bhs.s   .gp_out
        cmpi.w  #200,d1
        bhs.s   .gp_out
        movea.l ed_screen,a0
        mulu.w  #160,d1
        adda.l  d1,a0
        move.w  d0,d3
        lsr.w   #4,d3
        lsl.w   #3,d3
        adda.w  d3,a0
        andi.w  #15,d0
        moveq   #15,d3
        sub.w   d0,d3
        moveq   #0,d4
        bset    d3,d4                   ; bit mask
        move.w  d4,d3
        not.w   d3                      ; inv mask
        moveq   #3,d0
.gp_pl: and.w   d3,(a0)
        lsr.w   #1,d2
        bcc.s   .gp_n
        or.w    d4,(a0)
.gp_n:  addq.l  #2,a0
        dbf     d0,.gp_pl
.gp_out:
        movem.l (sp)+,d0-d4/a0
        rts

; gfx_fill_rect(d0.w=x, d1.w=y, d2.w=w, d3.w=h, d4.w=col)
gfx_fill_rect:
        movem.l d0-d7/a0-a3,-(sp)
        tst.w   d2
        ble.w   .fr_out
        tst.w   d3
        ble.w   .fr_out
        move.w  d0,d5
        add.w   d2,d5
        subq.w  #1,d5                   ; x1 = x + w - 1
        cmpi.w  #320,d5
        blt.s   .fr_xok
        move.w  #319,d5
.fr_xok:
        movea.l ed_screen,a3
        move.w  d1,d6
        mulu.w  #160,d6
        adda.l  d6,a3
        move.w  d0,d6                   ; x0
        move.w  d4,d0
        bsr     color_to_planewords     ; d1.l=p0p1, d2.l=p2p3
        move.w  d6,d7                   ; save x0
        move.w  d3,d4                   ; h
        subq.w  #1,d4
.fr_row:
        move.w  d7,d0                   ; cur x
        movea.l a3,a0
.fr_x:  cmp.w   d5,d0
        bgt.w   .fr_rnxt
        move.w  d0,d3
        andi.w  #15,d3
        bne.s   .fr_part
        move.w  d5,d6
        sub.w   d0,d6
        cmpi.w  #15,d6
        blt.s   .fr_part
        ; Fast aligned 16-px chunk
        move.w  d0,d3
        lsr.w   #4,d3
        lsl.w   #3,d3
        move.l  d1,(a0,d3.w)
        move.l  d2,4(a0,d3.w)
        addi.w  #16,d0
        bra.s   .fr_x
.fr_part:
        ; Build contiguous bit mask inside this 16-px word
        move.w  d0,d3
        lsr.w   #4,d3
        lsl.w   #3,d3
        lea     (a0,d3.w),a1
        move.w  d0,d3
        andi.w  #15,d3                  ; start bit (0=MSB)
        move.w  d0,d6
        ori.w   #15,d6                  ; end of word
        cmp.w   d5,d6
        ble.s   .fr_eok
        move.w  d5,d6
.fr_eok:
        movem.l d4/d5,-(sp)
        moveq   #0,d4                   ; mask
        move.w  d6,d5
        sub.w   d0,d5                   ; count-1
        move.w  #$8000,d6
        lsr.w   d3,d6
.fr_mb: or.w    d6,d4
        lsr.w   #1,d6
        dbf     d5,.fr_mb
        move.w  d4,d5
        not.w   d5
        ; Apply mask to 4 planes from d1/d2
        move.w  d1,d6                   ; p1
        swap    d1
        and.w   d5,(a1)
        move.w  d1,d3
        and.w   d4,d3
        or.w    d3,(a1)+
        swap    d1
        and.w   d5,(a1)
        and.w   d4,d6
        or.w    d6,(a1)+
        move.w  d2,d6                   ; p3
        swap    d2
        and.w   d5,(a1)
        move.w  d2,d3
        and.w   d4,d3
        or.w    d3,(a1)+
        swap    d2
        and.w   d5,(a1)
        and.w   d4,d6
        or.w    d6,(a1)+
        movem.l (sp)+,d4/d5
        ori.w   #15,d0
        addq.w  #1,d0
        bra.w   .fr_x
.fr_rnxt:
        lea     160(a3),a3
        dbf     d4,.fr_row
.fr_out:
        movem.l (sp)+,d0-d7/a0-a3
        rts

; One-pixel gold rule at d1. Match the live map bars.
gfx_bar_rule:
        moveq   #0,d0
        move.w  #320,d2
        moveq   #14,d3
        ; fall through

; gfx_draw_hline(d0.w=x, d1.w=y, d2.w=w, d3.w=col)
gfx_draw_hline:
        movem.l d3-d4,-(sp)
        move.w  d3,d4
        moveq   #1,d3
        bsr     gfx_fill_rect
        movem.l (sp)+,d3-d4
        rts

; gfx_draw_vline(d0.w=x, d1.w=y, d2.w=h, d3.w=col)
gfx_draw_vline:
        movem.l d2-d4,-(sp)
        move.w  d3,d4
        move.w  d2,d3
        moveq   #1,d2
        bsr     gfx_fill_rect
        movem.l (sp)+,d2-d4
        rts

; gfx_draw_rect_outline(d0.w=x, d1.w=y, d2.w=w, d3.w=h, d4.w=col)
gfx_draw_rect_outline:
        movem.l d0-d5,-(sp)
        move.w  d4,d5
        move.w  d5,d3                   ; top
        bsr     gfx_draw_hline
        movem.l (sp),d0-d5
        move.w  d4,d5
        add.w   d3,d1
        subq.w  #1,d1
        move.w  d5,d3                   ; bottom
        bsr     gfx_draw_hline
        movem.l (sp),d0-d5
        move.w  d4,d5
        move.w  d3,d2
        move.w  d5,d3                   ; left
        bsr     gfx_draw_vline
        movem.l (sp),d0-d5
        move.w  d4,d5
        add.w   d2,d0
        subq.w  #1,d0
        move.w  d3,d2
        move.w  d5,d3                   ; right
        bsr     gfx_draw_vline
        movem.l (sp)+,d0-d5
        rts

; gfx_draw_line(d0.w=x0, d1.w=y0, d2.w=x1, d3.w=y1, d4.w=col) — Bresenham
gfx_draw_line:
        movem.l d0-d7/a0-a3,-(sp)
        move.w  d0,a0                   ; x0
        move.w  d1,a1                   ; y0
        move.w  d2,a2                   ; x1
        move.w  d3,a3                   ; y1
        move.w  d4,d7                   ; col
        ; dx = |x1 - x0|, sx = x0 < x1 ? 1 : -1
        move.w  d2,d4
        sub.w   d0,d4
        moveq   #1,d0
        tst.w   d4
        bpl.s   .gl_dxp
        neg.w   d4
        moveq   #-1,d0
.gl_dxp:
        ; dy = -|y1 - y0|, sy = y0 < y1 ? 1 : -1
        move.w  d3,d5
        sub.w   d1,d5
        moveq   #1,d1
        tst.w   d5
        bpl.s   .gl_dyp
        neg.w   d5
        moveq   #-1,d1
.gl_dyp:
        neg.w   d5                      ; dy <= 0
        move.w  d4,d6
        add.w   d5,d6                   ; err = dx + dy
        move.w  d0,d2                   ; sx
        move.w  d1,d3                   ; sy
.gl_lp:
        ; Plot (a0, a1) in color d7 (preserve d2-d7/a0-a3)
        movem.w d2-d3,-(sp)
        move.w  a0,d0
        move.w  a1,d1
        move.w  d7,d2
        bsr     gfx_put_pixel
        movem.w (sp)+,d2-d3
        cmp.w   a0,a2
        bne.s   .gl_stp
        cmp.w   a1,a3
        beq.s   .gl_dn
.gl_stp:
        move.w  d6,d0
        add.w   d0,d0                   ; e2 = 2 * err
        cmp.w   d5,d0                   ; if e2 >= dy
        blt.s   .gl_y
        add.w   d5,d6                   ; err += dy
        adda.w  d2,a0                   ; x0 += sx
.gl_y:  cmp.w   d4,d0                   ; if e2 <= dx
        bgt.s   .gl_lp
        add.w   d4,d6                   ; err += dx
        adda.w  d3,a1                   ; y0 += sy
        bra.s   .gl_lp
.gl_dn:
        movem.l (sp)+,d0-d7/a0-a3
        rts

; gfx_draw_box(d0.w=x, d1.w=y, d2.w=w, d3.w=h, d4.w=bg_col, d5.w=border_col)
gfx_draw_box:
        movem.l d0-d5,-(sp)
        bsr     gfx_fill_rect
        movem.l (sp),d0-d5
        move.w  d5,d3                   ; top
        bsr     gfx_draw_hline
        movem.l (sp),d0-d5
        add.w   d3,d1
        subq.w  #1,d1
        move.w  d5,d3                   ; bottom
        bsr     gfx_draw_hline
        movem.l (sp),d0-d5
        move.w  d3,d2
        move.w  d5,d3                   ; left
        bsr     gfx_draw_vline
        movem.l (sp),d0-d5
        add.w   d2,d0
        subq.w  #1,d0
        move.w  d3,d2
        move.w  d5,d3                   ; right
        bsr     gfx_draw_vline
        movem.l (sp)+,d0-d5
        rts

; gfx_draw_str(a0=NUL-term ASCII, d0.w=x, d1.w=y, d2.w=fg_col)
gfx_draw_str:
        movem.l d0-d7/a0-a3,-(sp)
        move.w  d0,d4                   ; cur x
        move.w  d2,d7                   ; fg col
        mulu.w  #160,d1
        movea.l ed_screen,a3
        adda.l  d1,a3
.gs_ch:
        moveq   #0,d0
        move.b  (a0)+,d0
        beq.w   .gs_done
        cmpi.b  #'a',d0
        blo.s   .gs_up
        cmpi.b  #'z',d0
        bhi.s   .gs_up
        subi.b  #$20,d0                 ; fold lowercase to uppercase
.gs_up: cmpi.b  #$20,d0
        blo.w   .gs_adv
        cmpi.b  #$5F,d0
        bhi.w   .gs_adv
        subi.b  #$20,d0
        lsl.w   #3,d0
        lea     font_6x8,a2
        adda.w  d0,a2
        cmpi.w  #314,d4
        bhi.w   .gs_done
        move.w  d4,d1
        lsr.w   #4,d1
        lsl.w   #3,d1
        lea     (a3,d1.w),a1
        move.w  d4,d2
        andi.w  #15,d2                  ; shift right in word
        moveq   #7,d3
.gs_row:
        moveq   #0,d5
        move.b  (a2)+,d5
        lsl.l   #8,d5
        swap    d5                      ; into high word bit 24..31
        lsr.l   d2,d5
        ; First 16-px word (high word of d5)
        swap    d5
        tst.w   d5
        beq.s   .gs_w2
        move.w  d5,d6
        not.w   d6
        move.w  d7,d0
        and.w   d6,(a1)
        lsr.w   #1,d0
        bcc.s   .p0a
        or.w    d5,(a1)
.p0a:   and.w   d6,2(a1)
        lsr.w   #1,d0
        bcc.s   .p1a
        or.w    d5,2(a1)
.p1a:   and.w   d6,4(a1)
        lsr.w   #1,d0
        bcc.s   .p2a
        or.w    d5,4(a1)
.p2a:   and.w   d6,6(a1)
        lsr.w   #1,d0
        bcc.s   .gs_w2
        or.w    d5,6(a1)
.gs_w2: swap    d5
        tst.w   d5
        beq.s   .gs_nr
        move.w  d5,d6
        not.w   d6
        move.w  d7,d0
        and.w   d6,8(a1)
        lsr.w   #1,d0
        bcc.s   .p0b
        or.w    d5,8(a1)
.p0b:   and.w   d6,10(a1)
        lsr.w   #1,d0
        bcc.s   .p1b
        or.w    d5,10(a1)
.p1b:   and.w   d6,12(a1)
        lsr.w   #1,d0
        bcc.s   .p2b
        or.w    d5,12(a1)
.p2b:   and.w   d6,14(a1)
        lsr.w   #1,d0
        bcc.s   .gs_nr
        or.w    d5,14(a1)
.gs_nr: lea     160(a1),a1
        dbf     d3,.gs_row
.gs_adv:
        addq.w  #6,d4
        bra.w   .gs_ch
.gs_done:
        movem.l (sp)+,d0-d7/a0-a3
        rts

; gfx_blit_tile16(d0.w=x (16-px aligned), d1.w=y, a0=128-byte 4bpp sprite)
gfx_blit_tile16:
        movem.l d0-d2/a0-a1,-(sp)
        mulu.w  #160,d1
        lsr.w   #4,d0
        lsl.w   #3,d0
        movea.l ed_screen,a1
        adda.l  d1,a1
        adda.w  d0,a1
        moveq   #15,d2
.bt_lp: move.l  (a0)+,(a1)
        move.l  (a0)+,4(a1)
        lea     160(a1),a1
        dbf     d2,.bt_lp
        movem.l (sp)+,d0-d2/a0-a1
        rts

; gfx_blit_masked16(d0.w=x (16-px aligned), d1.w=y, a0=160-byte sprite: mask,p0,p1,p2,p3 per row)
gfx_blit_masked16:
        movem.l d0-d4/a0-a1,-(sp)
        mulu.w  #160,d1
        lsr.w   #4,d0
        lsl.w   #3,d0
        movea.l ed_screen,a1
        adda.l  d1,a1
        adda.w  d0,a1
        moveq   #15,d2
.bm_lp: move.w  (a0)+,d3                ; mask
        not.w   d3                      ; inv mask
        move.w  (a0)+,d4
        and.w   d3,(a1)
        or.w    d4,(a1)+
        move.w  (a0)+,d4
        and.w   d3,(a1)
        or.w    d4,(a1)+
        move.w  (a0)+,d4
        and.w   d3,(a1)
        or.w    d4,(a1)+
        move.w  (a0)+,d4
        and.w   d3,(a1)
        or.w    d4,(a1)+
        lea     152(a1),a1
        dbf     d2,.bm_lp
        movem.l (sp)+,d0-d4/a0-a1
        rts

; gfx_overlay_pad16(d0.w=x (16-px aligned), d1.w=y, a0=128-byte sprite, transparent col 0)
gfx_overlay_pad16:
        movem.l d0-d6/a0-a1,-(sp)
        mulu.w  #160,d1
        lsr.w   #4,d0
        lsl.w   #3,d0
        movea.l ed_screen,a1
        adda.l  d1,a1
        adda.w  d0,a1
        moveq   #15,d2
.ov_lp: move.w  (a0),d3
        move.w  2(a0),d4
        move.w  4(a0),d5
        move.w  6(a0),d6
        move.w  d3,d0
        or.w    d4,d0
        or.w    d5,d0
        or.w    d6,d0
        not.w   d0
        and.w   d0,(a1)
        or.w    d3,(a1)
        and.w   d0,2(a1)
        or.w    d4,2(a1)
        and.w   d0,4(a1)
        or.w    d5,4(a1)
        and.w   d0,6(a1)
        or.w    d6,6(a1)
        addq.l  #8,a0
        lea     160(a1),a1
        dbf     d2,.ov_lp
        movem.l (sp)+,d0-d6/a0-a1
        rts

; ---- Software cursor save/restore/draw (mask + 4 planes in cursor_sprite) ----
cursor_restore:
        tst.w   cursor_drawn
        beq.s   .cr_out
        movem.l d0-d3/a0-a1,-(sp)
        move.w  cursor_x,d0
        move.w  cursor_y,d1
        movea.l ed_screen,a1
        mulu.w  #160,d1
        adda.l  d1,a1
        lsr.w   #4,d0
        lsl.w   #3,d0
        adda.w  d0,a1
        lea     cursor_bg,a0
        moveq   #15,d2
        move.w  cursor_y,d3
.cr_lp: cmpi.w  #200,d3
        bhs.s   .cr_done
        move.l  (a0)+,(a1)
        move.l  (a0)+,4(a1)
        cmpi.w  #304,cursor_x
        bhs.s   .cr_nw
        move.l  (a0)+,8(a1)
        move.l  (a0)+,12(a1)
        bra.s   .cr_nxt
.cr_nw: addq.l  #8,a0
.cr_nxt:
        lea     160(a1),a1
        addq.w  #1,d3
        dbf     d2,.cr_lp
.cr_done:
        clr.w   cursor_drawn
        movem.l (sp)+,d0-d3/a0-a1
.cr_out:
        rts

cursor_draw:
        movem.l d0-d7/a0-a3,-(sp)
        bsr     cursor_restore
        move.w  mouse_x,d0
        move.w  mouse_y,d1
        move.w  d0,cursor_x
        move.w  d1,cursor_y
        move.w  #1,cursor_drawn

        ; Save 32x16 background strip
        movea.l ed_screen,a1
        move.w  d1,d3
        mulu.w  #160,d3
        adda.l  d3,a1
        move.w  d0,d3
        lsr.w   #4,d3
        lsl.w   #3,d3
        adda.w  d3,a1
        lea     cursor_bg,a0
        moveq   #15,d2
        move.w  d1,d3
.cs_lp: cmpi.w  #200,d3
        bhs.s   .cs_dn
        move.l  (a1),(a0)+
        move.l  4(a1),(a0)+
        cmpi.w  #304,d0
        bhs.s   .cs_nw
        move.l  8(a1),(a0)+
        move.l  12(a1),(a0)+
        bra.s   .cs_nx
.cs_nw: clr.l   (a0)+
        clr.l   (a0)+
.cs_nx: lea     160(a1),a1
        addq.w  #1,d3
        dbf     d2,.cs_lp
.cs_dn:
        ; Composite shifted cursor_sprite (5 words/row: mask, p0, p1, p2, p3)
        movea.l ed_screen,a1
        move.w  cursor_y,d1
        move.w  d1,d3
        mulu.w  #160,d3
        adda.l  d3,a1
        move.w  cursor_x,d0
        move.w  d0,d3
        lsr.w   #4,d3
        lsl.w   #3,d3
        adda.w  d3,a1
        andi.w  #15,d0                  ; shift count
        lea     cursor_sprite,a2
        moveq   #15,d2
.cd_lp: cmpi.w  #200,d1
        bhs.s   .cd_done
        moveq   #0,d4
        move.w  (a2)+,d4                ; mask
        swap    d4
        lsr.l   d0,d4
        move.l  d4,d7
        not.l   d7                      ; inv mask
        moveq   #3,d3
        movea.l a1,a3
.cd_pl: moveq   #0,d5
        move.w  (a2)+,d5
        swap    d5
        lsr.l   d0,d5
        swap    d7
        swap    d5
        and.w   d7,(a3)
        or.w    d5,(a3)
        swap    d7
        swap    d5
        cmpi.w  #304,cursor_x
        bhs.s   .cd_nw
        and.w   d7,8(a3)
        or.w    d5,8(a3)
.cd_nw: addq.l  #2,a3
        dbf     d3,.cd_pl
        lea     160(a1),a1
        addq.w  #1,d1
        dbf     d2,.cd_lp
.cd_done:
        movem.l (sp)+,d0-d7/a0-a3
        rts
