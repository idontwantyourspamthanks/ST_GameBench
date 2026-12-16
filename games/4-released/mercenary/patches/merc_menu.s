; ===========================================================================
; Mercenary Dual-Game Launcher (MERC.PRG)
;   Presents 16-colour ST low-res selection screen for:
;     1. Escape From Targ (MERC1.PRG)
;     2. The Second City  (SECOND.PRG)
; ===========================================================================

    section text

start:
    movea.l 4(sp),a5            ; basepage
    lea     stack_top,sp

    ; Shrink TPA to exact program size + stack
    move.l  #$100,d0
    add.l   $0c(a5),d0          ; text
    add.l   $14(a5),d0          ; data
    add.l   $1c(a5),d0          ; bss
    move.l  d0,-(sp)
    move.l  a5,-(sp)
    clr.w   -(sp)
    move.w  #$4a,-(sp)          ; Mshrink
    trap    #1
    lea     12(sp),sp

    ; Hide VT52 cursor
    pea     hide_cur(pc)
    move.w  #9,-(sp)
    trap    #1
    addq.l  #6,sp

    ; Save current resolution
    move.w  #4,-(sp)            ; Getrez
    trap    #14
    addq.l  #2,sp
    move.w  d0,orig_rez

    ; Save 16-colour palette
    lea     orig_pal,a4
    moveq   #0,d4
.save_pal:
    move.w  #-1,-(sp)
    move.w  d4,-(sp)
    move.w  #7,-(sp)            ; Setcolor
    trap    #14
    addq.l  #6,sp
    move.w  d0,(a4)+
    addq.w  #1,d4
    cmpi.w  #16,d4
    blt.s   .save_pal

    ; Switch to Falcon ST-Low compatibility mode if on Falcon, else ST low-res
    pea     .chk_vdo(pc)
    move.w  #38,-(sp)           ; Supexec
    trap    #14
    addq.l  #6,sp
    tst.w   d0
    beq.s   .not_fal
    move.w  #-1,-(sp)
    move.w  #$58,-(sp)          ; VsetMode(-1)
    trap    #14
    addq.l  #4,sp
    move.w  d0,d1
    andi.w  #$0030,d0           ; preserve VGA | PAL
    ori.w   #$0082,d0           ; STMODES | BPS4 (320x200 16-col)
    btst    #4,d1               ; VGA?
    beq.s   .fal_rgb
    ori.w   #$0100,d0           ; VERTFLAG
.fal_rgb:
    move.w  d0,-(sp)
    move.w  #3,-(sp)
    move.l  #-1,-(sp)
    move.l  #-1,-(sp)
    move.w  #5,-(sp)            ; VsetScreen(-1, -1, 3, mode)
    trap    #14
    lea     14(sp),sp
    bra.s   .is_low
.chk_vdo:
    move.l  $5a0.w,d0
    beq.s   .no_fal
    movea.l d0,a0
.ck_lp:
    move.l  (a0)+,d0
    beq.s   .no_fal
    move.l  (a0)+,d1
    cmpi.l  #$5f56444f,d0       ; '_VDO'
    bne.s   .ck_lp
    cmpi.l  #$00030000,d1
    bne.s   .no_fal
    moveq   #1,d0
    rts
.no_fal:
    moveq   #0,d0
    rts

.not_fal:
    ; Switch to ST low-res if needed
    tst.w   orig_rez
    beq.s   .is_low
    clr.w   -(sp)               ; rez = 0 (320x200)
    move.l  #-1,-(sp)
    move.l  #-1,-(sp)
    move.w  #5,-(sp)            ; Setscreen
    trap    #14
    lea     12(sp),sp
.is_low:
    move.w  #37,-(sp)           ; Vsync
    trap    #14
    addq.l  #2,sp

    ; Get physical screen base
    move.w  #2,-(sp)            ; Physbase
    trap    #14
    addq.l  #2,sp
    move.l  d0,phys_scr

    ; Clear screen & load black palette briefly while unpacking
    movea.l d0,a1
    bsr.w   clear_screen

    ; Decompress RLE artwork into Physbase
    lea     menu_art_rle(pc),a0
    movea.l phys_scr,a1
.rle_loop:
    move.b  (a0)+,d0
    cmpi.b  #$80,d0
    beq.s   .rle_done
    ext.w   d0
    bmi.s   .rle_rep
.rle_lit:
    move.b  (a0)+,(a1)+
    dbra    d0,.rle_lit
    bra.s   .rle_loop
.rle_rep:
    neg.w   d0
    move.b  (a0)+,d1
.rle_rep_lp:
    move.b  d1,(a1)+
    dbra    d0,.rle_rep_lp
    bra.s   .rle_loop
.rle_done:

    ; Apply menu palette
    pea     menu_pal(pc)
    move.w  #6,-(sp)            ; Setpalette
    trap    #14
    addq.l  #6,sp

    clr.w   cur_sel
    bsr.w   draw_selectors

    clr.b   joy1_state
    clr.b   joy1_prev
    pea     install_joyvec(pc)
    move.w  #38,-(sp)           ; Supexec: hook Kbdvbase()->joyvec
    trap    #14
    addq.l  #6,sp

    pea     ikbd_joy_on(pc)     ; Enable IKBD joystick event reporting ($14)
    clr.w   -(sp)               ; 0 = 1 byte
    move.w  #25,-(sp)           ; Ikbdws
    trap    #14
    addq.l  #8,sp

.key_loop:
    move.w  #37,-(sp)           ; Vsync
    trap    #14
    addq.l  #2,sp

    move.w  #2,-(sp)            ; Bconstat(2) -> CON:
    move.w  #1,-(sp)
    trap    #13
    addq.l  #4,sp
    tst.w   d0
    beq.s   .chk_joy

    move.w  #2,-(sp)            ; Bconin(2) -> CON:
    move.w  #2,-(sp)
    trap    #13
    addq.l  #4,sp

    ; Check ASCII in low byte, scancode in bits 16..23
    cmpi.b  #'1',d0
    beq.s   .pick_0
    cmpi.b  #'2',d0
    beq.s   .pick_1
    cmpi.b  #$0d,d0             ; Return
    beq.s   .launch
    cmpi.b  #' ',d0             ; Space
    beq.s   .launch
    cmpi.b  #$1b,d0             ; Esc
    beq.w   .exit_clean

    swap    d0
    cmpi.b  #$48,d0             ; Up arrow
    beq.s   .toggle_sel
    cmpi.b  #$50,d0             ; Down arrow
    beq.s   .toggle_sel

.chk_joy:
    move.b  joy1_state,d0
    move.b  joy1_prev,d1
    move.b  d0,joy1_prev
    not.b   d1
    and.b   d1,d0               ; rising edges only
    btst    #7,d0               ; Fire?
    bne.s   .launch
    andi.b  #$03,d0             ; Up (bit 0) or Down (bit 1)?
    beq.s   .key_loop

.toggle_sel:
    eor.w   #1,cur_sel
    bsr.w   draw_selectors
    bra.w   .key_loop

.pick_0:
    clr.w   cur_sel
    bsr.w   draw_selectors
    bra.s   .launch

.pick_1:
    move.w  #1,cur_sel
    bsr.w   draw_selectors

.launch:
    pea     restore_joyvec(pc)
    move.w  #38,-(sp)           ; Supexec: restore Kbdvbase()->joyvec
    trap    #14
    addq.l  #6,sp
    movea.l phys_scr,a1
    bsr.w   clear_screen
    lea     prg_targ(pc),a0
    tst.w   cur_sel
    beq.s   .do_pexec
    lea     prg_second(pc),a0
.do_pexec:
    clr.l   -(sp)               ; env = NULL
    pea     empty_cmd(pc)       ; cmdline = ""
    move.l  a0,-(sp)            ; filename
    clr.w   -(sp)               ; mode 0 = load & go
    move.w  #$4b,-(sp)          ; Pexec
    trap    #1
    lea     16(sp),sp

.exit_clean:
    pea     restore_joyvec(pc)
    move.w  #38,-(sp)           ; Supexec: restore Kbdvbase()->joyvec
    trap    #14
    addq.l  #6,sp
    pea     orig_pal
    move.w  #6,-(sp)            ; Setpalette
    trap    #14
    addq.l  #6,sp

    move.w  orig_rez,d0
    beq.s   .skip_rez
    move.w  d0,-(sp)
    move.l  #-1,-(sp)
    move.l  #-1,-(sp)
    move.w  #5,-(sp)            ; Setscreen
    trap    #14
    lea     12(sp),sp
.skip_rez:
    pea     show_cur(pc)
    move.w  #9,-(sp)
    trap    #1
    addq.l  #6,sp

    clr.w   -(sp)               ; Pterm0
    trap    #1

; Supervisor helpers & IKBD joyvec handler
install_joyvec:
    move.w  #34,-(sp)           ; Kbdvbase
    trap    #14
    addq.l  #2,sp
    movea.l d0,a0
    move.l  d0,kbdvecs_ptr
    move.l  $18(a0),old_joyvec
    lea     menu_joyvec(pc),a1
    move.l  a1,$18(a0)
    rts

restore_joyvec:
    move.l  kbdvecs_ptr,d0
    beq.s   .rj_done
    movea.l d0,a0
    move.l  old_joyvec,$18(a0)
    clr.l   kbdvecs_ptr
.rj_done:
    rts

menu_joyvec:
    cmpi.b  #$ff,(a0)           ; Port 1 joystick packet?
    bne.s   .mj_done
    move.b  2(a0),joy1_state
.mj_done:
    rts

; Clear 32,000 bytes at a1
clear_screen:
    move.w  #1999,d0
    moveq   #0,d1
.cls_lp:
    move.l  d1,(a1)+
    move.l  d1,(a1)+
    move.l  d1,(a1)+
    move.l  d1,(a1)+
    dbra    d0,.cls_lp
    rts

; Draw/erase gold '>' (x=48) and '<' (x=256) on row 0 (y=145) and row 1 (y=161)
draw_selectors:
    movea.l phys_scr,a0
    adda.l  #145*160,a0         ; row 0 y=145
    moveq   #1,d2
    tst.w   cur_sel
    beq.s   .r0_on
    moveq   #0,d2
.r0_on:
    bsr.s   .draw_row_arrows

    movea.l phys_scr,a0
    adda.l  #161*160,a0         ; row 1 y=161
    moveq   #1,d2
    cmpi.w  #1,cur_sel
    beq.s   .r1_on
    moveq   #0,d2
.r1_on:
    bsr.s   .draw_row_arrows
    rts

; a0 = scanline start, d2.w = 1 (active) or 0 (erase)
.draw_row_arrows:
    lea     glyph_gt(pc),a1
    lea     glyph_lt(pc),a2
    moveq   #7,d3
.arr_lp:
    moveq   #0,d0
    moveq   #0,d1
    tst.w   d2
    beq.s   .arr_put
    move.b  (a1)+,d0
    move.b  (a2)+,d1
.arr_put:
    ; Left arrow at x=48 (byte offset 24)
    move.b  #$ff,24(a0)         ; plane 0 (13 and 15 both have bit 0 = 1)
    move.b  d0,26(a0)           ; plane 1 (15=1, 13=0)
    move.b  #$ff,28(a0)         ; plane 2
    move.b  #$ff,30(a0)         ; plane 3
    ; Right arrow at x=256 (byte offset 128)
    move.b  #$ff,128(a0)
    move.b  d1,130(a0)
    move.b  #$ff,132(a0)
    move.b  #$ff,134(a0)
    adda.w  #160,a0
    dbra    d3,.arr_lp
    rts

    section data

glyph_gt:   dc.b    $60,$30,$18,$0c,$18,$30,$60,$00
glyph_lt:   dc.b    $0c,$18,$30,$60,$30,$18,$0c,$00
prg_targ:   dc.b    "MERC1.PRG",0
prg_second: dc.b    "SECOND.PRG",0
empty_cmd:  dc.b    0,0
hide_cur:   dc.b    27,"f",0
show_cur:   dc.b    27,"e",0
ikbd_joy_on:
            dc.b    $14,0
    even

    include "menu_art.inc"

    section bss

orig_rez:   ds.w    1
cur_sel:    ds.w    1
phys_scr:   ds.l    1
kbdvecs_ptr: ds.l   1
old_joyvec: ds.l    1
orig_pal:   ds.w    16
joy1_state: ds.b    1
joy1_prev:  ds.b    1
            even
            ds.b    512
stack_top:
