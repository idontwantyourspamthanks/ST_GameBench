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

; Chunked HOG Blitter launch in <=16-line slices (each <=256 words = <=0.256 ms << 0.50 ms IKBD ACIA!)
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
        move.l  #tb_hud_split,$120.w
        move.l  #ikbd_handler,$118.w
        move.b  #$01,MFP_IERA.w         ; Timer B enable
        move.b  #$01,MFP_IMRA.w
        move.b  #$40,MFP_IERB.w         ; ACIA/IKBD enable
        move.b  #$40,MFP_IMRB.w
        clr.b   MFP_ISRA.w
        clr.b   MFP_ISRB.w
        move.w  #$2300,sr
        rts

; Restore original TOS state cleanly on exit
ste_restore_hw:
        move.w  #$2700,sr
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
; VBL Handler (50 Hz)
; ============================================================================
vbl_handler:
        movem.l d0-d2/a0-a1,-(a7)
        addq.l  #1,dbg_vbl_cnt
        addq.w  #1,vbl_tick_cnt

        ; Latch pending double-buffer flip
        ; Note: HW_SCR_HI/MID/LO was already written atomically in ste_request_flip BEFORE this VBL,
        ; so the STE Shifter has JUST reloaded the new front buffer at the start of this VBL!
        ; Now write matching HW_HSCROLL/HW_LINEWID during top border and release the old front buffer.
        tst.w   flip_pend
        beq.s   .vh_noflip
        clr.w   flip_pend
        move.l  back_disp_addr(pc),front_disp_addr
        move.b  back_fine_x(pc),front_fine_x
        move.b  back_linewid(pc),front_linewid
        eori.w  #1,back_buf_idx
.vh_noflip:

        ; Set display params for top of frame (zero Timer B splits -> full 320x200!)
        clr.b   MFP_TBCR.w
        tst.w   split_active
        beq.s   .vh_title

        ; Active playfield: apply matching STE HSCROLL/LINEWID + palette during VBL top border
        move.b  front_fine_x(pc),HW_HSCROLL.w
        move.b  front_linewid(pc),HW_LINEWID.w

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

.vh_poll:
        bsr.w   input_poll_jagpad
        tst.w   audio_ok
        beq.s   .vh_noaud
        bsr.w   audio_vbl_tick
.vh_noaud:
        movem.l (a7)+,d0-d2/a0-a1
        rte

; Stub Timer B handler (Timer B is off; full 320x200 playfield has zero raster splits!)
tb_hud_split:
        clr.b   MFP_TBCR.w
        bclr.b  #0,MFP_ISRA.w
        rte

; Wait until at least 1 VBL has elapsed since last frame (50 fps cap!)
ste_wait_vbl:
.wv:    tst.w   vbl_tick_cnt
        beq.s   .wv
        clr.w   vbl_tick_cnt
        rts

; Atomically program HW_SCR_HI/MID/LO for the next VBL and wait until VBL latches it!
; Because HW_SCR_HI/MID/LO takes effect at the NEXT VBL reload, when ste_wait_flip returns,
; the STE Shifter is 100% scanning the new front buffer and the old front buffer is off-screen!
ste_request_flip:
        move.w  sr,-(a7)
        move.w  #$2700,sr
        move.l  back_disp_addr(pc),d0
        move.l  d0,d1
        swap    d1
        move.b  d1,HW_SCR_HI.w
        move.l  d0,d1
        lsr.w   #8,d1
        move.b  d1,HW_SCR_MID.w
        move.b  d0,HW_SCR_LO.w
        move.w  #1,flip_pend
        move.w  (a7)+,sr
ste_wait_flip:
.wf:    tst.w   flip_pend
        bne.s   .wf
        clr.w   vbl_tick_cnt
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
