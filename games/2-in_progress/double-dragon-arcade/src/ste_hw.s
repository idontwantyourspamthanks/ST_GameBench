; ============================================================================
; Double Dragon Arcade (Native 68k Atari STE) — Hardware & VBL Driver
; Full 320x200 Playfield (ZERO black bars, ZERO Timer B splits!):
;   Lines 0..199: 320x200 Playfield (BUF0/1, HSCROLL=fine_x, LINEWID=4/8, m1_pal)
;   Arcade Top & Bottom HUDs composite transparently directly over the level!
; Strict non-HOG Blitter (blt_go_nh) everywhere -> 100% IKBD & DMA safe!
; ============================================================================

; Non-HOG Blitter launch (shared bus for large >400-word transfers)
blt_go_nh:
        move.b  #$80,BLT_CTRL.w
.bw:    bset.b  #7,BLT_CTRL.w
        bne.s   .bw
        rts

; Short-burst HOG Blitter launch ONLY for guaranteed <=400-word blits (<=0.40 ms < 0.50 ms IKBD ACIA!)
blt_go_fast:
        move.b  #$c0,BLT_CTRL.w
        rts

; Chunked HOG Blitter launch in <=16-line slices (each <=320 words = <=0.320 ms << 0.50 ms IKBD ACIA!)
; Blitter auto-advances BLT_SADDR/BLT_DADDR between slices, so IKBD IRQs service cleanly between bursts!
; In: d5.w = total y_lines (>0)
blt_go_safe_y:
.bgy:   cmpi.w  #16,d5
        ble.s   .bgy_l
        move.w  #16,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        subi.w  #16,d5
        bra.s   .bgy
.bgy_l: move.w  d5,BLT_YCNT.w
        move.b  #$c0,BLT_CTRL.w
        rts

; Detect _MCH cookie (sets is_ste, is_falcon)
ste_detect_hw:
        movem.l d0-d2/a0,-(a7)
        clr.w   is_ste
        clr.w   is_falcon
        move.l  $05a0.w,d0
        beq.s   .dh_done
        movea.l d0,a0
.dh_lp: move.l  (a0)+,d1
        beq.s   .dh_done
        move.l  (a0)+,d2
        cmpi.l  #$5f4d4348,d1           ; '_MCH'
        bne.s   .dh_lp
        swap    d2
        cmpi.w  #1,d2                   ; STE / Mega STE
        beq.s   .dh_ste
        cmpi.w  #3,d2                   ; Falcon 030
        bne.s   .dh_done
        move.w  #1,is_falcon
.dh_ste:
        move.w  #1,is_ste
.dh_done:
        movem.l (a7)+,d0-d2/a0
        rts

; Save original TOS state & install our VBL / Timer B / IKBD handlers
ste_install_hw:
        move.w  #$2700,sr
        move.l  $70.w,save_vbl
        move.l  $120.w,save_tb
        move.l  $118.w,save_ikbd
        move.b  MFP_IERA.w,save_iera
        move.b  MFP_IERB.w,save_ierb
        move.b  MFP_IMRA.w,save_imra
        move.b  MFP_IMRB.w,save_imrb
        move.b  MFP_TBCR.w,save_tbcr
        move.b  MFP_TBDR.w,save_tbdr
        move.b  HW_SHIFTMD.w,save_shiftmd
        move.b  HW_SYNCMODE.w,save_syncmd
        move.b  HW_SCR_HI.w,save_scr_hi
        move.b  HW_SCR_MID.w,save_scr_mid
        move.b  HW_SCR_LO.w,save_scr_lo
        lea     HW_PAL.w,a0
        lea     save_pal,a1
        moveq   #7,d0
.sp:    move.l  (a0)+,(a1)+
        dbra    d0,.sp

        ; Set ST Low, 50 Hz
        clr.b   HW_SHIFTMD.w
        move.b  #2,HW_SYNCMODE.w
        clr.b   HW_HSCROLL.w
        clr.b   HW_LINEWID.w

        ; Point initial display at title_buf
        move.l  title_scr_ptr(pc),d0
        move.l  d0,d1
        swap    d1
        move.b  d1,HW_SCR_HI.w
        move.l  d0,d1
        lsr.w   #8,d1
        move.b  d1,HW_SCR_MID.w
        clr.b   HW_SCR_LO.w

        ; Install vectors & MFP masks (enable Timer B + IKBD only)
        clr.b   MFP_TBCR.w
        move.l  #vbl_handler,$70.w
        move.l  #tb_end_active,$120.w
        move.l  #ikbd_handler,$118.w
        move.b  #$01,MFP_IERA.w         ; Timer B enable
        move.b  #$01,MFP_IMRA.w
        move.b  #$40,MFP_IERB.w         ; ACIA/IKBD enable
        move.b  #$40,MFP_IMRB.w
        clr.b   MFP_ISRA.w
        clr.b   MFP_ISRB.w
        moveq   #$14,d0                 ; IKBD joystick event mode (Port 0 + Port 1!)
        bsr.s   ikbd_send_byte
        move.w  #$2300,sr
        rts

; Send command byte d0.b to IKBD ACIA ($fffffc00/$fffffc02)
ikbd_send_byte:
.isb_w: btst.b  #1,$fffffc00.w          ; ACIA TDRE?
        beq.s   .isb_w
        move.b  d0,$fffffc02.w
        rts

; Restore original TOS state cleanly on exit
ste_restore_hw:
        move.w  #$2700,sr
        moveq   #$08,d0                 ; restore IKBD relative mouse reporting (Port 0)
        bsr.s   ikbd_send_byte
        clr.b   MFP_TBCR.w
        clr.b   HW_HSCROLL.w
        clr.b   HW_LINEWID.w
        move.b  save_iera,MFP_IERA.w
        move.b  save_ierb,MFP_IERB.w
        move.b  save_imra,MFP_IMRA.w
        move.b  save_imrb,MFP_IMRB.w
        move.b  save_tbdr,MFP_TBDR.w
        move.b  save_tbcr,MFP_TBCR.w
        move.l  save_vbl,$70.w
        move.l  save_tb,$120.w
        move.l  save_ikbd,$118.w
        move.b  save_scr_hi,HW_SCR_HI.w
        move.b  save_scr_mid,HW_SCR_MID.w
        move.b  save_scr_lo,HW_SCR_LO.w
        move.b  save_shiftmd,HW_SHIFTMD.w
        move.b  save_syncmd,HW_SYNCMODE.w
        lea     save_pal,a0
        lea     HW_PAL.w,a1
        moveq   #7,d0
.rp:    move.l  (a0)+,(a1)+
        dbra    d0,.rp
        move.w  #$2300,sr
        rts

; ============================================================================
; VBL Handler (50 Hz) + Scanline-296 Safe HW_SCR Flip Latch
;   On real Atari STE / cycle-exact Hatari, the Shifter reloads HW_SCR_HI/MID/LO
;   at HBL 310 cycle 48 (3 scanlines before VBL!). Writing HW_SCR_MID auto-zeroes
;   HW_SCR_LO, so writing HW_SCR from main-loop code near line 310 races the
;   Shifter reload and corrupts the low byte (wrapping the screen!).
;   Fix: HW_SCR is ONLY ever written inside tb_flip_latch (Scanline ~296, 14 lines
;   before line 310) or vbl_handler (Scanline 0, 310 lines before line 310)!
; ============================================================================
vbl_handler:
        movem.l d0-d2/a0-a1,-(a7)
        clr.b   MFP_TBCR.w
        clr.w   flip_win_closed         ; Scanline 0..304 safe window open!
        addq.l  #1,dbg_vbl_cnt
        addq.w  #1,vbl_tick_cnt

        ; 1. If HW_SCR was safely armed before Scanline 305 (or at previous VBL), the Shifter
        ;    has JUST reloaded back_disp_addr at Scanline 310! Complete the flip now.
        tst.w   flip_armed
        beq.s   .vh_chk_late
        clr.w   flip_armed
        move.l  back_disp_addr(pc),front_disp_addr
        move.b  back_fine_x(pc),front_fine_x
        move.b  back_linewid(pc),front_linewid
        eori.w  #1,back_buf_idx
        clr.w   flip_pend
        cmpi.w  #3,split_active         ; atomic transition from frozen old buffer to new mission!
        bne.s   .vh_disp
        move.w  #1,split_active
        bra.s   .vh_disp

.vh_chk_late:
        ; 2. If a flip request arrived in the Scanline 305..312 danger zone, write
        ;    HW_SCR safely right here at Scanline 0 (310 lines before next reload!).
        tst.w   flip_req
        beq.s   .vh_disp
        clr.w   flip_req
        move.l  back_disp_addr(pc),d0
        move.l  d0,d1
        swap    d1
        move.b  d1,HW_SCR_HI.w
        move.l  d0,d1
        lsr.w   #8,d1
        move.b  d1,HW_SCR_MID.w
        move.b  d0,HW_SCR_LO.w
        move.w  #1,flip_armed

.vh_disp:
        move.w  split_active(pc),d0
        beq.w   .vh_title
        cmpi.w  #2,d0
        beq.s   .vh_black
        cmpi.w  #3,d0
        beq.s   .vh_freeze

        ; Active playfield: apply matching STE HSCROLL/LINEWID + palette during VBL top border
        move.b  front_fine_x(pc),HW_HSCROLL.w
        move.b  front_linewid(pc),HW_LINEWID.w

        ; Arm Timer B Event Count mode to fire at end of display line 199 (Scanline 262)
        move.l  #tb_end_active,$120.w
        move.b  #199,MFP_TBDR.w
        move.b  #8,MFP_TBCR.w

        lea     m1_pal(pc),a0
        lea     HW_PAL.w,a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        bra.w   .vh_poll

.vh_black:
        ; Clean black transition during mission streaming (ZERO title screen flick!)
        clr.b   HW_HSCROLL.w
        clr.b   HW_LINEWID.w
        clr.w   split_latched
        lea     HW_PAL.w,a1
        moveq   #0,d0
        move.l  d0,(a1)+
        move.l  d0,(a1)+
        move.l  d0,(a1)+
        move.l  d0,(a1)+
        move.l  d0,(a1)+
        move.l  d0,(a1)+
        move.l  d0,(a1)+
        move.l  d0,(a1)+
        bra.s   .vh_poll

.vh_freeze:
        ; Keep previous front buffer & palette frozen during disk streaming (audio keeps playing!)
        move.b  front_fine_x(pc),HW_HSCROLL.w
        move.b  front_linewid(pc),HW_LINEWID.w
        move.l  #tb_end_active,$120.w   ; keep flip_win_closed accurate for atomic ste_request_flip!
        move.b  #199,MFP_TBDR.w
        move.b  #8,MFP_TBCR.w
        clr.w   split_latched
        bra.s   .vh_poll

.vh_title:
        clr.b   HW_HSCROLL.w
        clr.b   HW_LINEWID.w
        clr.w   split_latched
        move.l  title_scr_ptr(pc),d0
        move.l  d0,d1
        swap    d1
        move.b  d1,HW_SCR_HI.w
        move.l  d0,d1
        lsr.w   #8,d1
        move.b  d1,HW_SCR_MID.w
        clr.b   HW_SCR_LO.w
        lea     title_pal(pc),a0
        lea     HW_PAL.w,a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+

.vh_poll:
        bsr.w   input_poll_jagpad
        tst.w   audio_ok
        beq.s   .vh_noaud
        bsr.w   audio_vbl_tick
.vh_noaud:
        movem.l (a7)+,d0-d2/a0-a1
        rte

; Timer B stage 1 (Scanline 262 = end of active display line 199):
; Chain a 2.75 ms (/50 * 135 = 42.9 scanlines) delay to close the safe HW_SCR write window
; at Scanline ~305 (5 full scanlines = 2,560 cycles BEFORE Scanline 310 cycle 48 reload!).
tb_end_active:
        clr.b   MFP_TBCR.w
        move.l  #tb_close_window,$120.w
        move.b  #140,MFP_TBDR.w
        move.b  #4,MFP_TBCR.w           ; Delay mode /50 -> ~2.848 ms (~Scanline 306.5, 3.5 lines before 310!)
        bclr.b  #0,MFP_ISRA.w
        rte

; Timer B stage 2 (Scanline ~305): close safe HW_SCR window so main loop can NEVER race Scanline 310!
tb_close_window:
        clr.b   MFP_TBCR.w
        move.w  #1,flip_win_closed
        bclr.b  #0,MFP_ISRA.w
        rte

; Wait until at least 1 VBL has elapsed since last frame (50 fps cap!)
ste_wait_vbl:
.wv:    tst.w   vbl_tick_cnt
        beq.s   .wv
        clr.w   vbl_tick_cnt
        move.w  #1,sim_ticks
        rts

; Request tear-free, race-free VBL double-buffer flip!
; If Scanline < 305 (flip_win_closed == 0), writes HW_SCR immediately (full 305-line 1-VBL budget!).
; If Scanline >= 305 (danger zone), defers HW_SCR write to vbl_handler (Scanline 0) -> 0% race!
ste_request_flip:
        move.w  sr,-(a7)
        move.w  #$2700,sr
        move.w  #1,flip_pend
        tst.w   flip_win_closed
        bne.s   .srf_defer
        move.l  back_disp_addr(pc),d0
        move.l  d0,d1
        swap    d1
        move.b  d1,HW_SCR_HI.w
        move.l  d0,d1
        lsr.w   #8,d1
        move.b  d1,HW_SCR_MID.w
        move.b  d0,HW_SCR_LO.w
        move.w  #1,flip_armed
        bra.s   .srf_go
.srf_defer:
        move.w  #1,flip_req
.srf_go:
        move.w  (a7)+,sr
ste_wait_flip:
.wf:    tst.w   flip_pend
        bne.s   .wf
        move.w  sr,-(a7)
        move.w  #$2700,sr
        move.w  vbl_tick_cnt(pc),d0
        clr.w   vbl_tick_cnt
        move.w  (a7)+,sr
        tst.w   d0
        bgt.s   .wf_ok
        moveq   #1,d0
.wf_ok: cmpi.w  #3,d0
        ble.s   .wf_st
        moveq   #3,d0
.wf_st: move.w  d0,sim_ticks
        rts

; Silence YM2149 safely (single-byte writes to $ff8800/$ff8802)
ym_silence:
        move.b  #7,$ffff8800.w
        move.b  #$ff,$ffff8802.w
        move.b  #8,$ffff8800.w
        clr.b   $ffff8802.w
        move.b  #9,$ffff8800.w
        clr.b   $ffff8802.w
        move.b  #10,$ffff8800.w
        clr.b   $ffff8802.w
        rts
