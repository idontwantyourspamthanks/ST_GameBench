; STE Blitter Sprite Engine for Gods ($176d0 32px masked, $17b7a 16px masked, $19634 32px opaque)
; Uses HOG ($c0) per plane (16-48 lines * 2-3 words = <2 scanlines) + lazy 1-plane mask cache.
; Supports both 160B normal mode and 176B STE HW-scroll mode (with spr_fine_x + ste_save_bg!).

BLT_SXINC       equ     $ffff8a20
BLT_SYINC       equ     $ffff8a22
BLT_SADDR       equ     $ffff8a24
BLT_EM1         equ     $ffff8a28
BLT_EM2         equ     $ffff8a2a
BLT_EM3         equ     $ffff8a2c
BLT_DXINC       equ     $ffff8a2e
BLT_DYINC       equ     $ffff8a30
BLT_DADDR       equ     $ffff8a32
BLT_XCNT        equ     $ffff8a36
BLT_YCNT        equ     $ffff8a38
BLT_HOP         equ     $ffff8a3a
BLT_OP          equ     $ffff8a3b
BLT_CTRL        equ     $ffff8a3c
BLT_SKEW        equ     $ffff8a3d

MASK_LUT        equ     $09d600         ; 768 * 4 = 3072 bytes ($09d600-$09e1ff)
MASK_POOL       equ     $09e200         ; 12 KB for 1-plane masks ($09e200-$0a11ff; overflow uses spr_dyn_mask)
MASK_POOL_END   equ     $0a1000
; Relocated BSS buffers in $0a1200-$0a21ff (4 KB) to give GODSPAT.BIN ~2.4 KB free code headroom!
SPR_REC_BUF     equ     $0a1200         ; 64 * 16 = 1024 B ($0a1200-$0a15ff) Phase 1 recorded sprites
DIRTY_STACK0    equ     $0a1600         ; 80 * 12 =  960 B ($0a1600-$0a19bf)
DIRTY_STACK1    equ     $0a19c0         ; 80 * 12 =  960 B ($0a19c0-$0a1d7f)
SPR_PREV_BUF    equ     $0a1d80         ; 64 * 8  =  512 B ($0a1d80-$0a1f7f) Phase 0 sprite {type,wx,wy,id}

spr_cached_hdr:  dc.l   0
spr_pool_ptr:    dc.l   MASK_POOL
spr_stride:      dc.w   160
spr_scr_base:    dc.l   0
spr_fine_x:      dc.w   0
spr_save_enable: dc.w   0
spr_off_x:       dc.w   0               ; render camera delta X (sim_cam_x - render_cam_x)
spr_off_y:       dc.w   0               ; render camera delta Y (sim_cam_y - render_cam_y)
spr_rec_enable:  dc.w   0               ; 0=off, 1=Phase1 record+vel, 2=Phase0 prev record
spr_rec_cnt:     dc.w   0
spr_prev_cnt:    dc.w   0
SPR_REC_MAX      equ    64
spr_dyn_mask:    ds.b   192             ; uncached 1-plane mask scratch (up to 32x48; also MASK_POOL fallback!)

; Record sprite call (d0=sx, d1=sy, d2=id, d4=type: 0=32m, 1=16m, 2=32o)
; Phase 0 (spr_rec_enable==2): stores {type.w, wx.w, wy.w, id.w} in SPR_PREV_BUF.
; Phase 1 (spr_rec_enable==1): stores 16B entry in SPR_REC_BUF, computes (dx/3, dy/3)
;   from nearest same-type match in SPR_PREV_BUF (|dx|,|dy| <= 24), stores (+dx/3, +dy/3)
;   for Phase-2 replay, AND shifts d0/d1 by (-dx/3, -dy/3) right now on Phase 1 so EVERY
;   moving sprite (walk, ladder, jump, enemies, projectiles) moves at exact 2/3 & 1/3 25fps!
spr_record:
        tst.w   spr_rec_enable
        beq.w   .sr_ret
        movem.l d3/d5-d7/a2-a4,-(a7)
        cmpi.w  #2,spr_rec_enable
        beq.w   .sr_phase0

        ; --- Phase 1: record into SPR_REC_BUF + compute 1/3-step velocity ---
        move.w  spr_rec_cnt(pc),d3
        cmpi.w  #SPR_REC_MAX,d3
        bge.w   .sr_pop
        addq.w  #1,spr_rec_cnt
        lsl.w   #4,d3                   ; * 16 bytes/entry
        lea     SPR_REC_BUF,a2
        adda.w  d3,a2
        move.w  d4,(a2)+                ; +0: type
        move.w  d0,(a2)+                ; +2: sx (unshifted C1 screen X)
        move.w  d1,(a2)+                ; +4: sy (unshifted C1 screen Y)
        move.w  d2,(a2)+                ; +6: id
        movea.l $10e6.w,a3
        move.w  d2,d3
        asl.w   #3,d3
        adda.w  d3,a3
        move.w  2(a3),(a2)+             ; +8: live height
        move.l  4(a3),(a2)+             ; +10: live data_ptr

        ; Compute world coords (wx = sx + $4d6, wy = sy + $4d8) & match against SPR_PREV_BUF
        ; Optimized: skip opaque type==2, zero stack traffic in inner loop, early-exit on (0,0),
        ; and 49-byte div3_lut[-24..+24] ONCE after loop (eliminates all divs.w #3!).
        clr.w   (a2)                    ; +14: default dx_third=0, dy_third=0
        cmpi.w  #2,d4                   ; opaque 32x32 doors/pillars never move!
        beq.w   .sr_pop
        move.w  spr_prev_cnt(pc),d7
        beq.w   .sr_pop
        subq.w  #1,d7
        move.w  d0,-(a7)                ; save orig sx, sy once
        move.w  d1,-(a7)
        move.w  d0,d5
        add.w   $4d6.w,d5               ; d5 = wx1
        move.w  d1,d6
        add.w   $4d8.w,d6               ; d6 = wy1
        lea     SPR_PREV_BUF,a4
        moveq   #49,d3                  ; best Manhattan dist (<= 48)
        moveq   #0,d0                   ; best_dx (stored in a3.w? use upper/mem or reg!)
        clr.w   sr_best_dx
        clr.w   sr_best_dy
.sr_m_lp:
        cmp.w   (a4),d4                 ; same sprite type?
        bne.s   .sr_m_nxt
        move.w  d5,d0
        sub.w   2(a4),d0                ; d0 = dx = wx1 - wx0
        cmpi.w  #24,d0
        bgt.s   .sr_m_nxt
        cmpi.w  #-24,d0
        blt.s   .sr_m_nxt
        move.w  d6,d1
        sub.w   4(a4),d1                ; d1 = dy = wy1 - wy0
        cmpi.w  #24,d1
        bgt.s   .sr_m_nxt
        cmpi.w  #-24,d1
        blt.s   .sr_m_nxt
        ; Fast early-exit for static sprites (dx == 0 && dy == 0 -> ~70% of all sprites!)
        move.w  d0,a3
        or.w    d1,d0
        beq.s   .sr_static
        move.w  a3,d0                   ; restore signed dx
        ; Manhattan distance |dx| + |dy|
        move.w  d0,a3                   ; save signed dx in a3
        tst.w   d0
        bpl.s   .sr_dxp
        neg.w   d0
.sr_dxp:
        move.w  d1,-(a7)
        tst.w   d1
        bpl.s   .sr_dyp
        neg.w   d1
.sr_dyp:
        add.w   d1,d0                   ; d0 = |dx| + |dy|
        move.w  (a7)+,d1                ; restore signed dy
        cmp.w   d3,d0
        bge.s   .sr_m_nxt
        move.w  d0,d3                   ; new best distance
        move.w  a3,sr_best_dx
        move.w  d1,sr_best_dy
.sr_m_nxt:
        addq.l  #8,a4
        dbra    d7,.sr_m_lp
        ; Convert best_dx, best_dy -> /3 ONCE via 49-byte LUT (14 cycles instead of 316!)
        move.w  (a7)+,d1                ; restore sy
        move.w  (a7)+,d0                ; restore sx
        cmpi.w  #49,d3
        beq.s   .sr_pop
        lea     div3_lut+24(pc),a4
        move.w  sr_best_dx(pc),d5
        move.b  (a4,d5.w),d5            ; dx / 3
        move.b  d5,0(a2)                ; +14: dx_third
        ext.w   d5
        sub.w   d5,d0                   ; Phase 1: sx - dx/3
        move.w  sr_best_dy(pc),d6
        move.b  (a4,d6.w),d6            ; dy / 3
        move.b  d6,1(a2)                ; +15: dy_third
        ext.w   d6
        sub.w   d6,d1                   ; Phase 1: sy - dy/3
        bra.s   .sr_pop
.sr_static:
        move.w  (a7)+,d1                ; restore sy (dx=0, dy=0 -> no shift!)
        move.w  (a7)+,d0                ; restore sx
        bra.s   .sr_pop

.sr_phase0:
        ; --- Phase 0: record {type.w, wx.w, wy.w, id.w} into SPR_PREV_BUF ---
        move.w  spr_prev_cnt(pc),d3
        cmpi.w  #SPR_REC_MAX,d3
        bge.s   .sr_pop
        addq.w  #1,spr_prev_cnt
        lsl.w   #3,d3                   ; * 8 bytes/entry
        lea     SPR_PREV_BUF,a2
        adda.w  d3,a2
        move.w  d4,(a2)+                ; +0: type
        move.w  d0,d5
        add.w   $4d6.w,d5
        move.w  d5,(a2)+                ; +2: wx0
        move.w  d1,d5
        add.w   $4d8.w,d5
        move.w  d5,(a2)+                ; +4: wy0
        move.w  d2,(a2)+                ; +6: id
.sr_pop:
        movem.l (a7)+,d3/d5-d7/a2-a4
.sr_ret:
        rts

sr_best_dx: dc.w 0
sr_best_dy: dc.w 0
div3_lut:
        dc.b    -8,-7,-7,-7,-6,-6,-6,-5,-5,-5,-4,-4,-4,-3,-3,-3,-2,-2,-2,-1,-1,-1,0,0
        dc.b    0
        dc.b    0,0,1,1,1,2,2,2,3,3,3,4,4,4,5,5,5,6,6,6,7,7,7,8
        even

; Non-HOG ($80) STE Blitter trigger + official interrupt-safe restart loop
; Keeps Timer B HBL interrupts (gradient sky & bottom ticker bar) 100% jitter-free!
blt_go_nh:
        move.b  #$80,BLT_CTRL.w
.bnh_w: bset.b  #7,BLT_CTRL.w
        nop
        bne.s   .bnh_w
        rts

spr_check_cache:
        movem.l d0/a0,-(a7)
        move.l  $10e6.w,d0
        cmp.l   spr_cached_hdr(pc),d0
        beq.s   .ok
        move.l  d0,spr_cached_hdr
        move.l  #MASK_POOL,spr_pool_ptr
        lea     MASK_LUT,a0
        move.w  #767,d0
.clr:   clr.l   (a0)+
        dbra    d0,.clr
.ok:    movem.l (a7)+,d0/a0
        rts

spr_get_mask:
        movem.l d0-d1/d4-d5/a5,-(a7)
        cmpi.w  #$dc,d2                 ; rising/falling spikes ($dc/$11f/$12c): dynamic height+data_ptr -> never cache!
        beq.s   .dyn_mask
        cmpi.w  #$11f,d2
        beq.s   .dyn_mask
        cmpi.w  #$12c,d2
        beq.s   .dyn_mask
        cmpi.w  #768,d2
        bcc.s   .dyn_mask               ; out-of-range ID -> build on-the-fly (never drop sprite!)
        move.w  d2,d0
        add.w   d0,d0
        add.w   d0,d0
        lea     MASK_LUT,a4
        move.l  (a4,d0.w),d1
        bne.s   .hit
        move.l  spr_pool_ptr(pc),d1
        move.w  d3,d4
        add.w   d4,d4
        tst.w   d6
        beq.s   .sz_ok
        add.w   d4,d4
.sz_ok:
        move.l  d1,d5
        ext.l   d4
        add.l   d4,d5
        cmpi.l  #MASK_POOL_END,d5
        bcc.s   .dyn_mask               ; MASK_POOL full -> build on-the-fly (fixes flying-enemy flicker!)
        move.l  d5,spr_pool_ptr
        move.l  d1,(a4,d0.w)
        bra.s   .do_build
.dyn_mask:
        lea     spr_dyn_mask(pc),a4
        move.l  a4,d1
.do_build:
        movea.l d1,a4
        movea.l a0,a5
        move.w  d3,d4
        subq.w  #1,d4
        tst.w   d6
        bne.s   .build32
.build16:
        move.w  (a5)+,d0
        or.w    (a5)+,d0
        or.w    (a5)+,d0
        or.w    (a5)+,d0
        move.w  d0,(a4)+
        dbra    d4,.build16
        movea.l d1,a4
        movem.l (a7)+,d0-d1/d4-d5/a5
        rts
.build32:
        move.w  (a5)+,d0
        or.w    (a5)+,d0
        or.w    (a5)+,d0
        or.w    (a5)+,d0
        move.w  d0,(a4)+
        move.w  (a5)+,d0
        or.w    (a5)+,d0
        or.w    (a5)+,d0
        or.w    (a5)+,d0
        move.w  d0,(a4)+
        dbra    d4,.build32
        movea.l d1,a4
        movem.l (a7)+,d0-d1/d4-d5/a5
        rts
.hit:
        movea.l d1,a4
        movem.l (a7)+,d0-d1/d4-d5/a5
        rts
.fail:
        suba.l  a4,a4
        movem.l (a7)+,d0-d1/d4-d5/a5
        rts

; ---------------------------------------------------------------------------
; $176d0 replacement: 32px-wide MASKED sprite
; ---------------------------------------------------------------------------
ste_spr32_mask:
        tst.l   spr_scr_base
        bne.s   .hw32
        tst.w   d0
        bmi.w   .fallback_left
        cmpi.w  #$120,d0
        bgt.w   .fallback_right
.hw32:
        movem.l d0-d7/a0-a6,-(a7)
        moveq   #0,d4
        bsr.w   spr_record
        ; Enemy hit-flash + micro-recoil check (skip hero at $35e/$360!)
        clr.w   spr_is_flash
        tst.w   hit_timer
        beq.s   .no_hf32
        move.w  d0,d4
        add.w   $4d6.w,d4               ; wx
        move.w  d1,d5
        add.w   $4d8.w,d5               ; wy
        move.w  d4,d6
        sub.w   hit_wx(pc),d6
        cmpi.w  #24,d6
        bgt.s   .no_hf32
        cmpi.w  #-24,d6
        blt.s   .no_hf32
        move.w  d5,d6
        sub.w   hit_wy(pc),d6
        cmpi.w  #24,d6
        bgt.s   .no_hf32
        cmpi.w  #-24,d6
        blt.s   .no_hf32
        ; Ensure it's not the hero sprite!
        sub.w   $35e.w,d4
        cmpi.w  #8,d4
        bgt.s   .hf32_go
        cmpi.w  #-8,d4
        blt.s   .hf32_go
        sub.w   $360.w,d5
        cmpi.w  #8,d5
        bgt.s   .hf32_go
        cmpi.w  #-8,d5
        bge.s   .no_hf32
.hf32_go:
        add.w   hit_dir(pc),d0          ; snappy 3px visual micro-recoil!
        cmpi.w  #2,hit_timer
        blt.s   .no_hf32
        move.w  #1,spr_is_flash         ; pure-white arcade hit-flash silhouette!
.no_hf32:
        ; Apply interpolation camera delta + HW-scroll fine_x offset
        add.w   spr_off_x(pc),d0
        add.w   spr_off_y(pc),d1
        add.w   spr_fine_x(pc),d0
        ; Horizontal bounds check against [0, 320] in 352px HW buffer (or [0, 288] in 160B mode)
        tst.w   d0
        bmi.w   .done32                 ; (left-edge clip handled below if needed; skip if <0 for now)
        cmpi.w  #320,d0
        bgt.w   .done32

        bsr.w   spr_check_cache
        movea.l $10e6.w,a3
        move.w  d2,d4
        asl.w   #3,d4
        adda.w  d4,a3
        movea.l 4(a3),a0
        move.w  2(a3),d3
        addq.w  #1,d3

        moveq   #1,d6
        bsr.w   spr_get_mask
        move.l  a4,d4
        beq.w   .done32

        move.w  d3,d7
        tst.w   d1
        bpl.s   .y_top_ok
        neg.w   d1
        sub.w   d1,d7
        ble.w   .done32
        move.w  d1,d4
        asl.w   #4,d4
        adda.w  d4,a0
        asl.w   #2,d1
        adda.w  d1,a4
        moveq   #0,d1
        bra.s   .y_bot_chk
.y_top_ok:
        cmpi.w  #192,d1
        bge.w   .done32
.y_bot_chk:
        move.w  d1,d4
        add.w   d7,d4
        subi.w  #192,d4
        ble.s   .y_ok
        sub.w   d4,d7
        ble.w   .done32
.y_ok:
        move.l  spr_scr_base(pc),d4
        bne.s   .got_scr32
        move.l  $110a.w,d4
.got_scr32:
        movea.l d4,a1
        move.w  spr_stride(pc),d4
        mulu.w  d4,d1
        adda.l  d1,a1
        move.w  d0,d5
        andi.w  #$fff0,d0
        asr.w   #1,d0
        adda.w  d0,a1
        andi.w  #15,d5

        move.b  #2,BLT_HOP.w
        move.w  #8,BLT_DXINC.w
        tst.w   d5
        bne.s   .skewed32

        moveq   #2,d6
        bsr.w   ste_save_bg
        move.b  #2,BLT_HOP.w
        move.w  #8,BLT_DXINC.w

        move.w  #$ffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  #$ffff,BLT_EM3.w
        move.b  #0,BLT_SKEW.w
        subq.w  #8,d4
        move.w  d4,BLT_DYINC.w

        move.w  #2,BLT_SXINC.w
        move.w  #2,BLT_SYINC.w
        move.b  #4,BLT_OP.w
        bsr.w   blt_4planes_mask

        move.w  #8,BLT_SXINC.w
        move.w  #8,BLT_SYINC.w
        move.b  #7,BLT_OP.w
        tst.w   spr_is_flash
        bne.s   .flash32_al
        bsr.w   blt_4planes_data
        bra.w   .done32
.flash32_al:
        ; Pixel-exact bright cream/white silhouette flash (color 3 = planes 0+1):
        ; OR all 4 source planes into dst planes 0 & 1 -> 0|DST=DST on transparent (zero box!)
        moveq   #2,d6                   ; XCNT = 2 words (aligned 32px)
        bsr.w   blt_flash_planes
        bra.w   .done32

.skewed32:
        moveq   #3,d6
        bsr.w   ste_save_bg
        move.b  #2,BLT_HOP.w
        move.w  #8,BLT_DXINC.w

        moveq   #-1,d0
        lsr.w   d5,d0
        move.w  d0,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        not.w   d0
        move.w  d0,BLT_EM3.w
        move.w  d5,d0
        ori.b   #$40,d0
        move.b  d0,BLT_SKEW.w
        subi.w  #16,d4
        move.w  d4,BLT_DYINC.w

        move.w  #2,BLT_SXINC.w
        move.w  #2,BLT_SYINC.w
        move.b  #4,BLT_OP.w
        bsr.w   blt_4planes_mask3

        move.w  #8,BLT_SXINC.w
        move.w  #8,BLT_SYINC.w
        move.b  #7,BLT_OP.w
        tst.w   spr_is_flash
        bne.s   .flash32_sk
        bsr.w   blt_4planes_data3
        bra.s   .done32
.flash32_sk:
        moveq   #3,d6                   ; XCNT = 3 words (skewed 32px)
        bsr.w   blt_flash_planes

.done32:
        movem.l (a7)+,d0-d7/a0-a6
        rts
.fallback_left:
        move.w  d1,d4
        jmp     $0177e2
.fallback_right:
        move.w  d1,d4
        jmp     $0179bc

; ---------------------------------------------------------------------------
; $17b7a replacement: 16px-wide MASKED sprite
; ---------------------------------------------------------------------------
ste_spr16_mask:
        cmpi.w  #-16,d0
        ble.w   .ret16
        cmpi.w  #320,d0
        bge.w   .ret16
        cmpi.w  #192,d1
        bge.w   .ret16
        cmpi.w  #-16,d1
        ble.w   .ret16
        tst.l   spr_scr_base
        bne.s   .hw16
        tst.w   d0
        bmi.w   .fb16_left
        cmpi.w  #304,d0
        bgt.w   .fb16_right
.hw16:
        movem.l d0-d7/a0-a6,-(a7)
        moveq   #1,d4
        bsr.w   spr_record
        add.w   spr_off_x(pc),d0
        add.w   spr_off_y(pc),d1
        add.w   spr_fine_x(pc),d0
        cmpi.w  #-15,d0                 ; allow smooth left-edge clipping into -8B slack!
        blt.w   .done16
        cmpi.w  #336,d0
        bgt.w   .done16

        bsr.w   spr_check_cache
        movea.l $10e6.w,a3
        move.w  d2,d4
        asl.w   #3,d4
        adda.w  d4,a3
        movea.l 4(a3),a0
        move.w  2(a3),d3
        addq.w  #1,d3

        moveq   #0,d6
        bsr.w   spr_get_mask
        move.l  a4,d4
        beq.w   .done16

        move.w  d3,d7
        tst.w   d1
        bpl.s   .y16_top_ok
        neg.w   d1
        sub.w   d1,d7
        ble.w   .done16
        move.w  d1,d4
        asl.w   #3,d4
        adda.w  d4,a0
        add.w   d1,d1
        adda.w  d1,a4
        moveq   #0,d1
        bra.s   .y16_bot_chk
.y16_top_ok:
        cmpi.w  #192,d1
        bge.w   .done16
.y16_bot_chk:
        move.w  d1,d4
        add.w   d7,d4
        subi.w  #192,d4
        ble.s   .y16_ok
        sub.w   d4,d7
        ble.w   .done16
.y16_ok:
        move.l  spr_scr_base(pc),d4
        bne.s   .got_scr16
        move.l  $110a.w,d4
.got_scr16:
        movea.l d4,a1
        move.w  spr_stride(pc),d4
        mulu.w  d4,d1
        adda.l  d1,a1
        move.w  d0,d5
        andi.w  #$fff0,d0
        asr.w   #1,d0
        adda.w  d0,a1
        andi.w  #15,d5

        tst.w   d5
        bne.s   .skewed16

        moveq   #1,d6
        bsr.w   ste_save_bg
        move.b  #2,BLT_HOP.w
        move.w  #8,BLT_DXINC.w

        move.w  #$ffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  #$ffff,BLT_EM3.w
        move.b  #0,BLT_SKEW.w
        move.w  d4,BLT_DYINC.w

        move.w  #2,BLT_SXINC.w
        move.w  #2,BLT_SYINC.w
        move.b  #4,BLT_OP.w
        bsr.w   blt_4planes_mask1

        move.w  #8,BLT_SXINC.w
        move.w  #8,BLT_SYINC.w
        move.b  #7,BLT_OP.w
        bsr.w   blt_4planes_data1
        bra.s   .done16

.skewed16:
        moveq   #2,d6
        bsr.w   ste_save_bg
        move.b  #2,BLT_HOP.w
        move.w  #8,BLT_DXINC.w

        moveq   #-1,d0
        lsr.w   d5,d0
        move.w  d0,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        not.w   d0
        move.w  d0,BLT_EM3.w
        move.w  d5,d0
        ori.b   #$40,d0
        move.b  d0,BLT_SKEW.w
        subq.w  #8,d4
        move.w  d4,BLT_DYINC.w

        move.w  #2,BLT_SXINC.w
        move.w  #2,BLT_SYINC.w
        move.b  #4,BLT_OP.w
        bsr.w   blt_4planes_mask

        move.w  #8,BLT_SXINC.w
        move.w  #8,BLT_SYINC.w
        move.b  #7,BLT_OP.w
        bsr.w   blt_4planes_data

.done16:
        movem.l (a7)+,d0-d7/a0-a6
.ret16:
        rts
.fb16_left:
        move.w  d1,d4
        jmp     $017ce8
.fb16_right:
        move.w  d1,d4
        jmp     $017c50

; ---------------------------------------------------------------------------
; $19634 replacement: 32px-wide OPAQUE sprite
; ---------------------------------------------------------------------------
ste_spr32_opaq:
        tst.w   d0
        bmi.w   ste_spr32_mask
        cmpi.w  #$120,d0
        bgt.w   ste_spr32_mask
        movem.l d0-d7/a0-a6,-(a7)
        moveq   #2,d4
        bsr.w   spr_record
        add.w   spr_off_x(pc),d0
        add.w   spr_off_y(pc),d1
        add.w   spr_fine_x(pc),d0

        movea.l $10e6.w,a3
        move.w  d2,d4
        asl.w   #3,d4
        adda.w  d4,a3
        movea.l 4(a3),a0
        move.w  2(a3),d7
        addq.w  #1,d7

        tst.w   d1
        bpl.s   .yo_top_ok
        neg.w   d1
        sub.w   d1,d7
        ble.w   .done_op
        asl.w   #4,d1
        adda.w  d1,a0
        moveq   #0,d1
        bra.s   .yo_bot_chk
.yo_top_ok:
        cmpi.w  #192,d1
        bge.w   .done_op
.yo_bot_chk:
        move.w  d1,d4
        add.w   d7,d4
        subi.w  #192,d4
        ble.s   .yo_ok
        sub.w   d4,d7
        ble.w   .done_op
.yo_ok:
        move.l  spr_scr_base(pc),d4
        bne.s   .got_scro
        move.l  $110a.w,d4
.got_scro:
        movea.l d4,a1
        move.w  spr_stride(pc),d4
        mulu.w  d4,d1
        adda.l  d1,a1
        move.w  d0,d5
        andi.w  #$fff0,d0
        asr.w   #1,d0
        adda.w  d0,a1
        andi.w  #15,d5

        tst.w   d5
        bne.s   .skewed_op

        moveq   #2,d6
        bsr.w   ste_save_bg
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w
        move.w  #8,BLT_SXINC.w
        move.w  #8,BLT_SYINC.w
        move.w  #8,BLT_DXINC.w
        move.w  #$ffff,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        move.w  #$ffff,BLT_EM3.w
        move.b  #0,BLT_SKEW.w
        subq.w  #8,d4
        move.w  d4,BLT_DYINC.w
        bsr.w   blt_4planes_data
        bra.s   .done_op

.skewed_op:
        moveq   #3,d6
        bsr.w   ste_save_bg
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w
        move.w  #8,BLT_SXINC.w
        move.w  #8,BLT_SYINC.w
        move.w  #8,BLT_DXINC.w
        moveq   #-1,d0
        lsr.w   d5,d0
        move.w  d0,BLT_EM1.w
        move.w  #$ffff,BLT_EM2.w
        not.w   d0
        move.w  d0,BLT_EM3.w
        move.w  d5,d0
        ori.b   #$40,d0
        move.b  d0,BLT_SKEW.w
        subi.w  #16,d4
        move.w  d4,BLT_DYINC.w
        bsr.s   blt_4planes_data3

.done_op:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; Shared 4-plane Blitter loops (NON-HOG $80: zero Timer B HBL jitter!)
; ---------------------------------------------------------------------------
blt_4planes_mask1:
        moveq   #1,d6
        bra.s   blt_4m_go
blt_4planes_mask:
        moveq   #2,d6
        bra.s   blt_4m_go
blt_4planes_mask3:
        moveq   #3,d6
blt_4m_go:
        movea.l a1,a2
        moveq   #3,d0
.lp_m:
        move.l  a4,BLT_SADDR.w
        move.l  a2,BLT_DADDR.w
        move.w  d6,BLT_XCNT.w
        move.w  d7,BLT_YCNT.w
        bsr.w   blt_go_nh
        addq.l  #2,a2
        dbra    d0,.lp_m
        rts

blt_4planes_data1:
        moveq   #1,d6
        bra.s   blt_4d_go
blt_4planes_data:
        moveq   #2,d6
        bra.s   blt_4d_go
blt_4planes_data3:
        moveq   #3,d6
blt_4d_go:
        movea.l a0,a3
        movea.l a1,a2
        moveq   #3,d0
.lp_d:
        move.l  a3,BLT_SADDR.w
        move.l  a2,BLT_DADDR.w
        move.w  d6,BLT_XCNT.w
        move.w  d7,BLT_YCNT.w
        bsr.w   blt_go_nh
        addq.l  #2,a3
        addq.l  #2,a2
        dbra    d0,.lp_d
        rts

; blt_flash_planes: OR all 4 source planes (a0) into dst planes 0 & 1 (a1+0, a1+2)
; Produces bright white/cream color 3 on every opaque pixel, 0|DST=DST on transparent (zero box!)
; Inputs: a0=src, a1=dst, d6.w=XCNT (2 or 3), d7.w=YCNT
blt_flash_planes:
        movea.l a0,a3
        moveq   #3,d0
.bfp_lp:
        move.l  a3,BLT_SADDR.w
        move.l  a1,BLT_DADDR.w          ; dst plane 0
        move.w  d6,BLT_XCNT.w
        move.w  d7,BLT_YCNT.w
        bsr.w   blt_go_nh
        move.l  a3,BLT_SADDR.w
        lea     2(a1),a2
        move.l  a2,BLT_DADDR.w          ; dst plane 1
        move.w  d6,BLT_XCNT.w
        move.w  d7,BLT_YCNT.w
        bsr.w   blt_go_nh
        addq.l  #2,a3
        dbra    d0,.bfp_lp
        rts
