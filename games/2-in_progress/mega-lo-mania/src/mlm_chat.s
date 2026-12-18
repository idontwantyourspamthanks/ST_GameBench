; mlm_chat.s - Multiplayer In-Game Chat UI for Mega Lo Mania (at $0cf700)
; Assembled with: vasmm68k_mot -Fbin -m68000 -o build/chat_ui.bin src/mlm_chat.s
;
; Double-buffer & flicker-free design:
;   - Hooks $00478a (chat_pre_flip) to draw icon, banner & dropdown onto the
;     off-screen back buffer (*$0007ce0c.l) before every flip.
;   - Hooks $005c1e (chat_ikbd_isr) to push typed ASCII into a 16-byte FIFO
;     so fast typing never drops keystrokes between State 4 frames.
;   - Front-buffer updates in chat_tick_draw / open_menu / close_menu happen
;     ONLY on state transitions (VBL-synced), never steady-state per tick.

V              equ $0d5000
NET_ACTIVE     equ V+$120
NET_HUMAN_MASK equ V+$121
CHAT_TYPING    equ V+$12c
CHAT_LEN       equ V+$12d
CHAT_TIMER     equ V+$12e
CHAT_BUF       equ V+$160         ; 32 B
CHAT_DISP      equ V+$180         ; 40 B
NET_TX_BUF     equ V+$1c8         ; 24 B

CHAT_MENU      equ V+$3c8         ; byte: $ff when dropdown open, 0 closed
CHAT_TARGET    equ V+$3c9         ; byte: 4-bit god mask + bit 7 ($80) = ALL
CHAT_DIRTY     equ V+$3ca         ; byte: bit 0 = banner changed externally
CHAT_MENU_CNT  equ V+$3cb         ; byte: 2..4 rows in dropdown
CHAT_MENU_MAP  equ V+$3cc         ; 4 B: target_mask per dropdown row
CHAT_KEY_W     equ V+$3d8         ; byte: IKBD FIFO write index (0..15)
CHAT_KEY_R     equ V+$3d9         ; byte: IKBD FIFO read index (0..15)
CHAT_KEY_Q     equ V+$3e0         ; 16 B: IKBD ASCII ring buffer

CHAT_BG_SAVE   equ $0d6400        ; 40 * 48 = 1920 B dropdown bg save

MAX_CHAT_LEN   equ 18             ; max 18 chars so ">SCARLET: " + 18 + "_" = 29

MIDI_TX_PKT    equ $0d00f0        ; d0.b=type, d1.b=len, a0=payload
PLOT_PX        equ $0d00f4        ; a1=line_base, d3.w=x, d4.b=color
DRAW_STR_C     equ $0d00f8        ; a0=str, a6=screen, d5.w=x, d2.w=y, d4.b=col, d1.w=scale
SND_PLAY_SFX   equ $0cf008        ; d0.w=sfx_id
HIT_TEST       equ $012406        ; d1=x, d2=y, d3=w, d4=h -> d0.l != 0

        org     $0cf700

        ; Jump table ($0cf700..$0cf71b)
        bra.w   chat_mouse_hook   ; $0cf700
        bra.w   chat_key_hook     ; $0cf704
        bra.w   chat_rx_pkt       ; $0cf708
        bra.w   chat_tick_draw    ; $0cf70c
        bra.w   chat_reset        ; $0cf710
        bra.w   chat_pre_flip     ; $0cf714
        bra.w   chat_ikbd_isr     ; $0cf718

; ---- Helper: a6 = active front screen base ----
get_scr:
        moveq   #0,d0
        move.b  $ffff8201.w,d0
        swap    d0
        move.b  $ffff8203.w,d0
        lsl.w   #8,d0
        movea.l d0,a6
        rts

; ---- Helper: wait for next VBL tick (clobbers d0) ----
wait_vbl:
        move.w  $40c2.w,d0
.wv:    cmp.w   $40c2.w,d0
        beq.s   .wv
        rts

; ---- Helper: hide VBL cursor & wait 1 VBL ----
cursor_hide:
        clr.w   $40ee.w
        bsr.s   wait_vbl
        rts

; ---- Helper: restore VBL cursor ----
cursor_show:
        clr.l   $6184.l
        move.w  #1,$40ee.w
        rts

; ---- Helper: d0.b = all-remote-humans mask | $80 ----
calc_all_mask:
        move.b  NET_HUMAN_MASK.l,d0
        move.w  $6386.w,d1
        andi.w  #3,d1
        bclr    d1,d0
        ori.b   #$80,d0
        rts

; ---- Helper: fast 16px-aligned clear of banner (x=96..287, y=2..14) on a6 ----
clear_banner_fast:
        movem.l d0-d1/a1,-(a7)
        lea     2*160+48(a6),a1
        moveq   #12,d1                  ; 13 rows (y=2..14)
.cbf_r: moveq   #23,d0                  ; 24 longs = 96 bytes = 192 px
.cbf_l: clr.l   (a1)+
        dbra    d0,.cbf_l
        lea     64(a1),a1               ; 160 - 96 = 64
        dbra    d1,.cbf_r
        movem.l (a7)+,d0-d1/a1
        rts

; ---- Helper: clear rect (d1=x0, d2=y0, d3=w, d5=h) on a6 to color 0 ----
clear_rect_px:
        movem.l d0-d7/a1,-(a7)
        mulu.w  #160,d2
        lea     0(a6,d2.l),a1
        move.w  d5,d7
        subq.w  #1,d7
.cr_y:  move.w  d1,d4
        move.w  d3,d6
        subq.w  #1,d6
.cr_x:  move.w  d4,d0
        lsr.w   #4,d0
        lsl.w   #3,d0
        btst    #3,d4
        beq.s   .cr_e
        addq.w  #1,d0
.cr_e:  move.w  d4,d2
        andi.w  #7,d2
        moveq   #7,d5
        sub.w   d2,d5
        bclr    d5,0(a1,d0.w)
        bclr    d5,2(a1,d0.w)
        bclr    d5,4(a1,d0.w)
        bclr    d5,6(a1,d0.w)
        addq.w  #1,d4
        dbra    d6,.cr_x
        lea     160(a1),a1
        dbra    d7,.cr_y
        movem.l (a7)+,d0-d7/a1
        rts

; ---- Helper: draw 1px box outline (d1=x0, d2=y0, d3=w, d5=h, d4=col) on a6 ----
draw_rect_outline:
        movem.l d0-d7/a1-a2,-(a7)
        move.w  d1,d6
        move.w  d3,d7
        mulu.w  #160,d2
        lea     0(a6,d2.l),a1
        move.w  d5,d0
        subq.w  #1,d0
        mulu.w  #160,d0
        lea     0(a1,d0.l),a2
        move.w  d7,d0
        subq.w  #1,d0
        move.w  d6,d3
.dro_h: jsr     PLOT_PX.l
        exg     a1,a2
        jsr     PLOT_PX.l
        exg     a1,a2
        addq.w  #1,d3
        dbra    d0,.dro_h
        move.w  d5,d0
        subq.w  #1,d0
        move.w  d6,d5
        add.w   d7,d5
        subq.w  #1,d5
.dro_v: move.w  d6,d3
        jsr     PLOT_PX.l
        move.w  d5,d3
        jsr     PLOT_PX.l
        lea     160(a1),a1
        dbra    d0,.dro_v
        movem.l (a7)+,d0-d7/a1-a2
        rts

; ---- Draw 20x14 speech bubble icon at (298, 2) on a6 ----
draw_bubble_icon:
        movem.l d0-d7/a0-a1,-(a7)
        move.w  #298,d1
        moveq   #2,d2
        moveq   #20,d3
        moveq   #14,d5
        bsr.w   clear_rect_px
        moveq   #2,d4                   ; white outline when idle
        tst.b   CHAT_MENU.l
        bne.s   .dbi_g
        tst.b   CHAT_TYPING.l
        beq.s   .dbi_b
.dbi_g: moveq   #15,d4                  ; gold outline when active
.dbi_b: lea     3*160(a6),a1
        lea     icon_bubble(pc),a0
        moveq   #11,d7
.dbi_r: move.w  #300,d3
        move.w  (a0)+,d6
        moveq   #15,d0
.dbi_c: btst    d0,d6
        beq.s   .dbi_s
        jsr     PLOT_PX.l
.dbi_s: addq.w  #1,d3
        dbra    d0,.dbi_c
        lea     160(a1),a1
        dbra    d7,.dbi_r
        ; 3 gold dots at y=7..8, x=304,307,310
        moveq   #15,d4
        lea     7*160(a6),a1
        moveq   #1,d7
.dbi_dr:
        move.w  #304,d3
        moveq   #2,d6
.dbi_dx:
        jsr     PLOT_PX.l
        addq.w  #3,d3
        dbra    d6,.dbi_dx
        lea     160(a1),a1
        dbra    d7,.dbi_dr
        movem.l (a7)+,d0-d7/a0-a1
        rts

icon_bubble:
        dc.w    %0011111111111100
        dc.w    %0100000000000010
        dc.w    %1000000000000001
        dc.w    %1000000000000001
        dc.w    %1000000000000001
        dc.w    %1000000000000001
        dc.w    %1000000000000001
        dc.w    %0100000000000010
        dc.w    %0011100111111100
        dc.w    %0001001000000000
        dc.w    %0010010000000000
        dc.w    %0011100000000000

; ---- Draw mini 9x8 speech bubble at (99, 4) on a6 ----
draw_mini_bubble:
        movem.l d0-d7/a0-a1,-(a7)
        lea     4*160(a6),a1
        lea     mini_bubble(pc),a0
        moveq   #15,d4
        moveq   #7,d7
.dmb_r: move.w  #99,d3
        move.w  (a0)+,d6
        moveq   #8,d0
.dmb_c: btst    d0,d6
        beq.s   .dmb_s
        jsr     PLOT_PX.l
.dmb_s: addq.w  #1,d3
        dbra    d0,.dmb_c
        lea     160(a1),a1
        dbra    d7,.dmb_r
        movem.l (a7)+,d0-d7/a0-a1
        rts

mini_bubble:
        dc.w    %001111110
        dc.w    %010000001
        dc.w    %100101001
        dc.w    %100000001
        dc.w    %010000010
        dc.w    %001011100
        dc.w    %001100000
        dc.w    %010000000

; ---- Save 40x48 bg behind dropdown (x=240..319, y=17..64) from a6 ----
save_menu_bg:
        movem.l d6-d7/a0-a1,-(a7)
        lea     17*160+120(a6),a0
        lea     CHAT_BG_SAVE.l,a1
        moveq   #47,d7
.sm_r:  moveq   #9,d6
.sm_l:  move.l  (a0)+,(a1)+
        dbra    d6,.sm_l
        lea     120(a0),a0
        dbra    d7,.sm_r
        movem.l (a7)+,d6-d7/a0-a1
        rts

; ---- Restore 40x48 bg behind dropdown onto a6 ----
restore_menu_bg:
        movem.l d6-d7/a0-a1,-(a7)
        lea     CHAT_BG_SAVE.l,a0
        lea     17*160+120(a6),a1
        moveq   #47,d7
.rm_r:  moveq   #9,d6
.rm_l:  move.l  (a0)+,(a1)+
        dbra    d6,.rm_l
        lea     120(a1),a1
        dbra    d7,.rm_r
        movem.l (a7)+,d6-d7/a0-a1
        rts

; ---- Draw dropdown menu onto a6 (uses CHAT_MENU_CNT & CHAT_MENU_MAP) ----
draw_menu_on_a6:
        movem.l d0-d7/a0-a2,-(a7)
        moveq   #0,d4
        move.b  CHAT_MENU_CNT.l,d4
        beq.w   .dmo_dn
        move.w  d4,d5
        mulu.w  #11,d5
        addq.w  #4,d5
        move.w  #240,d1
        moveq   #17,d2
        moveq   #80,d3
        bsr.w   clear_rect_px
        moveq   #2,d4
        bsr.w   draw_rect_outline

        moveq   #0,d7
        moveq   #0,d6
        move.b  CHAT_MENU_CNT.l,d6
        lea     CHAT_MENU_MAP.l,a2
.dmo_r: move.w  d7,d2
        mulu.w  #11,d2
        addi.w  #21,d2
        move.b  0(a2,d7.w),d0
        tst.b   d0
        bmi.s   .dmo_all
        moveq   #0,d3
.dmo_fb:
        btst    d3,d0
        bne.s   .dmo_fg
        addq.w  #1,d3
        cmpi.w  #4,d3
        blo.s   .dmo_fb
        moveq   #0,d3
.dmo_fg:
        lea     god_cols(pc),a0
        move.b  0(a0,d3.w),d4
        move.w  d2,d1
        mulu.w  #160,d1
        lea     0(a6,d1.l),a1
        moveq   #4,d5
.dmo_py:
        move.w  d3,-(a7)
        move.w  #245,d3
        moveq   #3,d0
.dmo_px:
        jsr     PLOT_PX.l
        addq.w  #1,d3
        dbra    d0,.dmo_px
        move.w  (a7)+,d3
        lea     160(a1),a1
        dbra    d5,.dmo_py
        bsr.w   god_ptr_d3
        move.w  #252,d5
        moveq   #2,d4
        moveq   #1,d1
        jsr     DRAW_STR_C.l
        bra.s   .dmo_n
.dmo_all:
        lea     str_all(pc),a0
        move.w  #252,d5
        moveq   #15,d4
        moveq   #1,d1
        jsr     DRAW_STR_C.l
.dmo_n: addq.w  #1,d7
        cmp.w   d6,d7
        blo.w   .dmo_r
.dmo_dn:
        movem.l (a7)+,d0-d7/a0-a2
        rts

; ---- Draw tooltip banner (x=96..287, y=2..14) onto a6 ----
draw_banner_on_a6:
        movem.l d0-d7/a0-a1,-(a7)
        bsr.w   clear_banner_fast
        moveq   #96,d1
        moveq   #2,d2
        move.w  #192,d3
        moveq   #13,d5
        moveq   #2,d4
        tst.b   CHAT_TYPING.l
        beq.s   .dbo_ol
        moveq   #15,d4
.dbo_ol:
        bsr.w   draw_rect_outline
        bsr.w   draw_mini_bubble

        tst.b   CHAT_TYPING.l
        beq.w   .dbo_ds

        suba.w  #16,a7
        movea.l a7,a1
        move.b  #'>',(a1)+
        move.b  CHAT_TARGET.l,d3
        bsr.w   target_name_a0
        moveq   #0,d4
.dbo_c1:
        move.b  (a0)+,d0
        beq.s   .dbo_c2
        move.b  d0,(a1)+
        addq.w  #1,d4
        bra.s   .dbo_c1
.dbo_c2:
        move.b  #':',(a1)+
        move.b  #' ',(a1)+
        clr.b   (a1)
        addq.w  #3,d4

        movea.l a7,a0
        moveq   #110,d5
        moveq   #6,d2
        move.w  d4,d3
        moveq   #15,d4
        moveq   #1,d1
        jsr     DRAW_STR_C.l
        adda.w  #16,a7

        mulu.w  #6,d3
        addi.w  #110,d3
        move.w  d3,d5
        lea     CHAT_BUF.l,a0
        moveq   #2,d4
        jsr     DRAW_STR_C.l
        moveq   #0,d0
        move.b  CHAT_LEN.l,d0
        mulu.w  #6,d0
        add.w   d0,d5
        lea     str_cur(pc),a0
        moveq   #15,d4
        jsr     DRAW_STR_C.l
        bra.s   .dbo_dn
.dbo_ds:
        lea     CHAT_DISP.l,a0
        moveq   #110,d5
        moveq   #6,d2
        moveq   #2,d4
        moveq   #1,d1
        jsr     DRAW_STR_C.l
.dbo_dn:
        movem.l (a7)+,d0-d7/a0-a1
        rts

; ---- Open recipient dropdown ----
open_menu:
        movem.l d0-d7/a0-a6,-(a7)
        lea     CHAT_MENU_MAP.l,a2
        bsr.w   calc_all_mask
        move.b  d0,(a2)+
        moveq   #1,d4
        move.w  $6386.w,d5
        andi.w  #3,d5
        move.b  NET_HUMAN_MASK.l,d6
        moveq   #0,d3
.om_g:  cmp.w   d5,d3
        beq.s   .om_nx
        btst    d3,d6
        beq.s   .om_nx
        moveq   #0,d0
        bset    d3,d0
        move.b  d0,(a2)+
        addq.w  #1,d4
.om_nx: addq.w  #1,d3
        cmpi.w  #4,d3
        blo.s   .om_g
        move.b  d4,CHAT_MENU_CNT.l
        st      CHAT_MENU.l

        bsr.w   get_scr
        bsr.w   cursor_hide
        bsr.w   save_menu_bg
        bsr.w   draw_menu_on_a6
        bsr.w   draw_bubble_icon
        bsr.w   cursor_show
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---- Close recipient dropdown & restore saved background ----
close_menu:
        tst.b   CHAT_MENU.l
        beq.s   .cm_dn
        movem.l d0-d7/a0-a6,-(a7)
        clr.b   CHAT_MENU.l
        bsr.w   get_scr
        bsr.w   cursor_hide
        bsr.w   restore_menu_bg
        bsr.w   draw_bubble_icon
        bsr.w   cursor_show
        movem.l (a7)+,d0-d7/a0-a6
.cm_dn: rts

; ---- Begin typing (d0.b = target_mask) ----
start_typing:
        movem.l d0/a6,-(a7)
        move.b  d0,CHAT_TARGET.l
        clr.b   CHAT_KEY_W.l
        clr.b   CHAT_KEY_R.l
        clr.b   CHAT_LEN.l
        clr.b   CHAT_BUF.l
        st      CHAT_TYPING.l
        bset    #0,CHAT_DIRTY.l
        movem.l (a7)+,d0/a6
        rts

; ---- $0cf700: chat_mouse_hook (called from latch_mouse in State 4 MP click) ----
chat_mouse_hook:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  #296,d1
        moveq   #0,d2
        moveq   #24,d3
        moveq   #17,d4
        jsr     HIT_TEST.l
        tst.l   d0
        beq.s   .cmh_m
        moveq   #0,d0
        jsr     SND_PLAY_SFX.l
        tst.b   CHAT_MENU.l
        beq.s   .cmh_op
        bsr.w   close_menu
        bra.w   .cmh_eat
.cmh_op:
        tst.b   CHAT_TYPING.l
        beq.s   .cmh_o2
        clr.b   CHAT_TYPING.l
        bset    #0,CHAT_DIRTY.l
.cmh_o2:
        bsr.w   open_menu
        bra.s   .cmh_eat
.cmh_m:
        tst.b   CHAT_MENU.l
        beq.s   .cmh_dn
        moveq   #0,d5
        moveq   #0,d6
        move.b  CHAT_MENU_CNT.l,d6
.cmh_r: move.w  #240,d1
        move.w  d5,d2
        mulu.w  #11,d2
        addi.w  #19,d2
        moveq   #80,d3
        moveq   #11,d4
        jsr     HIT_TEST.l
        tst.l   d0
        bne.s   .cmh_pk
        addq.w  #1,d5
        cmp.w   d6,d5
        blo.s   .cmh_r
        bsr.w   close_menu
        bra.s   .cmh_eat
.cmh_pk:
        lea     CHAT_MENU_MAP.l,a0
        move.b  0(a0,d5.w),d7
        bsr.w   close_menu
        move.b  d7,d0
        bsr.w   start_typing
        moveq   #0,d0
        jsr     SND_PLAY_SFX.l
.cmh_eat:
        clr.b   $40a4.w
        clr.b   $40a5.w
        clr.b   $40a6.w
.cmh_dn:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---- $0cf704: chat_key_hook (d0.w = ASCII -> d0.w = 1 if consumed, 0 else) ----
chat_key_hook:
        movem.l d1/a0,-(a7)
        tst.b   CHAT_MENU.l
        beq.s   .ckh_t
        cmpi.w  #$1b,d0
        bne.s   .ckh_t
        bsr.w   close_menu
        bra.s   .ckh_yes
.ckh_t:
        tst.b   CHAT_TYPING.l
        bne.s   .ckh_yes                ; typing keys arrive via CHAT_KEY_Q FIFO
        cmpi.w  #$54,d0                 ; 'T'
        beq.s   .ckh_st
        cmpi.w  #$74,d0                 ; 't'
        beq.s   .ckh_st
        moveq   #0,d0
        bra.s   .ckh_dn
.ckh_st:
        bsr.w   close_menu
        bsr.w   calc_all_mask
        bsr.w   start_typing
.ckh_yes:
        moveq   #1,d0
.ckh_dn:
        movem.l (a7)+,d1/a0
        rts

; ---- Send CHAT_BUF as PKT_CHAT (4): [sender_god, target_mask, text...] ----
chat_send:
        movem.l d0-d3/a0-a2,-(a7)
        moveq   #0,d1
        move.b  CHAT_LEN.l,d1
        beq.w   .cs_dn
        cmpi.w  #MAX_CHAT_LEN,d1
        bls.s   .cs_len
        moveq   #MAX_CHAT_LEN,d1
.cs_len:
        move.w  $6386.w,d2
        andi.w  #3,d2
        move.b  CHAT_TARGET.l,d3
        bclr    d2,d3
        lea     NET_TX_BUF.l,a0
        move.b  d2,(a0)
        move.b  d3,1(a0)
        lea     CHAT_BUF.l,a1
        lea     2(a0),a2
        move.w  d1,d0
        subq.w  #1,d0
.cs_cp: move.b  (a1)+,(a2)+
        dbra    d0,.cs_cp
        addq.w  #2,d1
        moveq   #4,d0
        jsr     MIDI_TX_PKT.l

        lea     CHAT_DISP.l,a1
        move.b  #'>',(a1)+
        bsr.w   target_name_a0
.cs_hd: move.b  (a0)+,(a1)+
        bne.s   .cs_hd
        subq.l  #1,a1
        move.b  #':',(a1)+
        move.b  #' ',(a1)+
        lea     CHAT_BUF.l,a0
.cs_tx: move.b  (a0)+,(a1)+
        bne.s   .cs_tx
        move.w  #250,CHAT_TIMER.l
        bset    #0,CHAT_DIRTY.l
.cs_dn:
        movem.l (a7)+,d0-d3/a0-a2
        rts

; ---- $0cf708: chat_rx_pkt (a0 = payload, d1.b = len) ----
chat_rx_pkt:
        movem.l d0-d4/a0-a2,-(a7)
        moveq   #0,d2
        move.b  d1,d2
        cmpi.w  #3,d2
        blo.s   .crx_dn
        move.b  (a0)+,d3
        andi.w  #3,d3
        move.b  (a0)+,d4
        subq.w  #2,d2
        cmpi.w  #MAX_CHAT_LEN,d2
        bls.s   .crx_chk
        moveq   #MAX_CHAT_LEN,d2
.crx_chk:
        move.w  $6386.w,d0
        andi.w  #3,d0
        btst    d0,d4
        beq.s   .crx_dn

        lea     CHAT_DISP.l,a2
        move.l  a0,-(a7)                ; preserve payload text ptr
        bsr.w   god_ptr_d3
        movea.l a0,a1
        movea.l (a7)+,a0
        tst.b   d4
        bmi.s   .crx_pub
        ; Private message: 4 chars of god name + "(PM)"
        moveq   #3,d0
.crx_p4:
        move.b  (a1)+,(a2)+
        dbra    d0,.crx_p4
        lea     str_pm(pc),a1
.crx_pub:
        move.b  (a1)+,(a2)+
        bne.s   .crx_pub
        subq.l  #1,a2
        move.b  #':',(a2)+
        move.b  #' ',(a2)+
        subq.w  #1,d2
        bmi.s   .crx_z
.crx_t: move.b  (a0)+,(a2)+
        dbra    d2,.crx_t
.crx_z: clr.b   (a2)
        move.w  #250,CHAT_TIMER.l
        bset    #0,CHAT_DIRTY.l
        moveq   #0,d0
        jsr     SND_PLAY_SFX.l
.crx_dn:
        movem.l (a7)+,d0-d4/a0-a2
        rts

; ---- $0cf70c: chat_tick_draw (called every State 4 tick; event-driven only) ----
chat_tick_draw:
        movem.l d0-d7/a0-a6,-(a7)
        moveq   #0,d6                   ; d6 != 0 if front buffer needs update

        ; 1. Drain IKBD chat key FIFO
.ctd_kq:
        move.b  CHAT_KEY_R.l,d2
        cmp.b   CHAT_KEY_W.l,d2
        beq.w   .ctd_tm
        andi.w  #15,d2
        lea     CHAT_KEY_Q.l,a0
        moveq   #0,d0
        move.b  0(a0,d2.w),d0
        addq.w  #1,d2
        andi.w  #15,d2
        move.b  d2,CHAT_KEY_R.l
        tst.b   CHAT_TYPING.l
        beq.s   .ctd_kq

        cmpi.b  #$1b,d0                 ; Esc -> cancel
        bne.s   .ctd_rt
        clr.b   CHAT_TYPING.l
        moveq   #1,d6
        bra.s   .ctd_kq
.ctd_rt:
        cmpi.b  #$0d,d0                 ; Return -> send
        bne.s   .ctd_bs
        bsr.w   chat_send
        clr.b   CHAT_TYPING.l
        moveq   #1,d6
        bra.s   .ctd_kq
.ctd_bs:
        cmpi.b  #$08,d0                 ; Backspace
        bne.s   .ctd_ch
        moveq   #0,d1
        move.b  CHAT_LEN.l,d1
        beq.s   .ctd_kq
        subq.b  #1,CHAT_LEN.l
        subq.w  #1,d1
        lea     CHAT_BUF.l,a0
        clr.b   0(a0,d1.w)
        moveq   #1,d6
        bra.s   .ctd_kq
.ctd_ch:
        cmpi.b  #$20,d0
        blo.w   .ctd_kq
        cmpi.b  #$7a,d0
        bhi.w   .ctd_kq
        cmpi.b  #$61,d0
        blo.s   .ctd_ad
        subi.b  #$20,d0                 ; fold a..z -> A..Z
.ctd_ad:
        moveq   #0,d1
        move.b  CHAT_LEN.l,d1
        cmpi.w  #MAX_CHAT_LEN,d1
        bhs.w   .ctd_kq
        lea     CHAT_BUF.l,a0
        move.b  d0,0(a0,d1.w)
        clr.b   1(a0,d1.w)
        addq.b  #1,CHAT_LEN.l
        moveq   #1,d6
        bra.w   .ctd_kq

        ; 2. Decrement banner timer
.ctd_tm:
        tst.w   CHAT_TIMER.l
        beq.s   .ctd_chk
        subq.w  #1,CHAT_TIMER.l
        bne.s   .ctd_chk
        tst.b   CHAT_TYPING.l
        bne.s   .ctd_chk
        moveq   #1,d6                   ; expired -> erase once

        ; 3. Update front buffer ONLY on state change / keypress / RX / expiry
.ctd_chk:
        bclr    #0,CHAT_DIRTY.l
        bne.s   .ctd_up
        tst.w   d6
        beq.s   .ctd_dn
.ctd_up:
        bsr.w   wait_vbl
        bsr.w   get_scr
        tst.b   CHAT_TYPING.l
        bne.s   .ctd_bn
        tst.w   CHAT_TIMER.l
        bne.s   .ctd_bn
        bsr.w   clear_banner_fast
        bra.s   .ctd_ic
.ctd_bn:
        bsr.w   draw_banner_on_a6
.ctd_ic:
        bsr.w   draw_bubble_icon
.ctd_dn:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---- $0cf710: chat_reset (called when not in State 4) ----
chat_reset:
        clr.b   CHAT_MENU.l
        clr.b   CHAT_TYPING.l
        clr.b   CHAT_DIRTY.l
        clr.b   CHAT_KEY_W.l
        clr.b   CHAT_KEY_R.l
        rts

; ---- $0cf714: chat_pre_flip (replaces $00478a: move.l $0007ce0c.l,$00005738.l) ----
chat_pre_flip:
        tst.b   NET_ACTIVE.l
        beq.s   .cpf_go
        cmpi.w  #4,$017a74.l
        bne.s   .cpf_go
        movem.l d0-d7/a0-a6,-(a7)
        movea.l $0007ce0c.l,a0          ; back-buffer descriptor ptr
        movea.l (a0),a6                 ; off-screen back buffer base
        bsr.w   draw_bubble_icon
        tst.b   CHAT_TYPING.l
        bne.s   .cpf_bn
        tst.w   CHAT_TIMER.l
        bne.s   .cpf_bn
        bsr.w   clear_banner_fast
        bra.s   .cpf_mn
.cpf_bn:
        bsr.w   draw_banner_on_a6
.cpf_mn:
        tst.b   CHAT_MENU.l
        beq.s   .cpf_dn
        bsr.w   save_menu_bg            ; refresh clean bg from back buffer
        bsr.w   draw_menu_on_a6
.cpf_dn:
        movem.l (a7)+,d0-d7/a0-a6
.cpf_go:
        move.l  $0007ce0c.l,$00005738.l
        rts

; ---- $0cf718: chat_ikbd_isr (replaces $005c1e: andi.w #$00ff,d0; move.w d0,$40d6.w) ----
chat_ikbd_isr:
        andi.w  #$00ff,d0
        tst.b   NET_ACTIVE.l
        beq.s   .ci_old
        tst.b   CHAT_TYPING.l
        beq.s   .ci_old
        movem.l d1-d2/a0,-(a7)
        moveq   #0,d1
        move.b  CHAT_KEY_W.l,d1
        move.w  d1,d2
        addq.w  #1,d2
        andi.w  #15,d2
        cmp.b   CHAT_KEY_R.l,d2
        beq.s   .ci_ful
        lea     CHAT_KEY_Q.l,a0
        move.b  d0,0(a0,d1.w)
        move.b  d2,CHAT_KEY_W.l
.ci_ful:
        movem.l (a7)+,d1-d2/a0
        rts
.ci_old:
        move.w  d0,$40d6.w
        rts

; ---- Helper: target_mask in d3.b -> a0 = str_all or god name ----
target_name_a0:
        tst.b   d3
        bmi.s   .tn_all
        move.l  d0,-(a7)
        moveq   #0,d0
.tn_fg: btst    d0,d3
        bne.s   .tn_gn
        addq.w  #1,d0
        cmpi.w  #4,d0
        blo.s   .tn_fg
        moveq   #0,d0
.tn_gn: lsl.w   #3,d0
        lea     god_names(pc),a0
        adda.w  d0,a0
        move.l  (a7)+,d0
        rts
.tn_all:
        lea     str_all(pc),a0
        rts

; ---- Helper: god id in d3.w -> a0 = god name ----
god_ptr_d3:
        move.l  d3,-(a7)
        andi.w  #3,d3
        lsl.w   #3,d3
        lea     god_names(pc),a0
        adda.w  d3,a0
        move.l  (a7)+,d3
        rts

god_cols:
        dc.b    10,15,12,13
god_names:
        dc.b    "SCARLET",0
        dc.b    "CAESAR",0,0
        dc.b    "OBERON",0,0
        dc.b    "MADCAP",0,0
str_pm:
        dc.b    "(PM)",0
str_all:
        dc.b    "ALL",0
str_cur:
        dc.b    "_",0
        even
