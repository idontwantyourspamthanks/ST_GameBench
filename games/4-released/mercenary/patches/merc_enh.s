; Mercenary Enhanced ($80000) — Milestone 1
;   - 16-colour VBL / Timer B viewport palette split (Benson HUD preserved)
;   - STE Blitter (+ CPU fallback) plane 2/3 viewport clear
;   - 4-bitplane convex polygon rasterizer (draw_poly_4bp / fill_span_4bp)
;
; Assemble: vasmm68k_mot -Fbin -m68000 -DFLAT_DEFAULT=1 -DTEST_POLY=0 -o MERC_ENH.BIN merc_enh.s

    ifnd FLAT_DEFAULT
FLAT_DEFAULT equ 1
    endif
    ifnd TEST_POLY
TEST_POLY equ 0
    endif

BLT_SRC_XINC equ $ffff8a20
BLT_SRC_YINC equ $ffff8a22
BLT_SRC_ADDR equ $ffff8a24
BLT_ENDMASK1 equ $ffff8a28
BLT_ENDMASK2 equ $ffff8a2a
BLT_ENDMASK3 equ $ffff8a2c
BLT_DST_XINC equ $ffff8a2e
BLT_DST_YINC equ $ffff8a30
BLT_DST_ADDR equ $ffff8a32
BLT_XCOUNT   equ $ffff8a36
BLT_YCOUNT   equ $ffff8a38
BLT_HOP      equ $ffff8a3a
BLT_OP       equ $ffff8a3b
BLT_CTRL     equ $ffff8a3c
BLT_SKEW     equ $ffff8a3d

    org $80000

; ---------------------------------------------------------------------------
; Header & fixed jump table ($80000..$8003f)
; ---------------------------------------------------------------------------
hdr_entry:
    bra.w   merc_enh_init       ; $80000
    dc.b    "MERC"              ; $80004
    dc.w    $0001               ; $80008 version
has_blitter:
    dc.b    0                   ; $8000a
flat_mode:
    dc.b    FLAT_DEFAULT        ; $8000b
test_poly:
    dc.b    TEST_POLY           ; $8000c
dash_pal_valid:
    dc.b    1                   ; $8000d
wf_clean_cnt:
    dc.b    0                   ; $8000e: frames remaining to clear planes 2&3 on flat->wireframe switch
wf_pal_restore:
    dc.b    0                   ; $8000f: restore dash_pal once on flat->wireframe switch
    ds.b    $80020-*            ; pad to $80020

    bra.w   hook_vbl_pal        ; $80020 (4 bytes)
    nop                         ; $80024 (2 bytes -> slot = 6 bytes)
    bra.w   hook_tb_pal         ; $80026
    nop
    bra.w   hook_pre_horizon    ; $8002c
    nop
    bra.w   hook_pre_flip       ; $80032
    nop
    bra.w   hook_obj_draw       ; $80038
    nop
    bra.w   hook_struct_id      ; $8003e
    nop
    bra.w   hook_struct_draw    ; $80044
    nop
    bra.w   hook_key_poll       ; $8004a
    nop
    bra.w   hook_ug_reset       ; $80050
    nop
    bra.w   hook_ug_shape       ; $80056
    nop
    bra.w   hook_ug_door        ; $8005c
    nop
    bra.w   hook_macro_roads    ; $80062
    nop
    bra.w   hook_load_map       ; $80068
    nop
    bra.w   hook_save_map       ; $8006e
    nop
    bra.w   hook_frame_pace     ; $80074
    nop
    bra.w   hook_cconis         ; $8007a
    nop
    bra.w   hook_crawcin        ; $80080
    nop

; ---------------------------------------------------------------------------
; Startup: verify 1MB+ RAM, safely probe STE Blitter, select E3/S3 table, jump to $40000
; ---------------------------------------------------------------------------
merc_enh_init:
    cmpi.w  #$010f,$58204.l
    beq.s   .is_e3
    move.b  #1,is_second_city
    lea     struct_ptrs_s3,a0
    move.l  a0,struct_poly_base
    lea     surf_meta_s3,a0
    move.l  a0,surf_meta_base
    lea     surf_names_s3,a0
    move.l  a0,surf_names_base
    lea     ug_room_to_comp_s3,a0
    move.l  a0,ug_r2c_base
    lea     ug_room_msg_s3,a0
    move.l  a0,ug_rmsg_base
    lea     ug_comp_ptrs_s3,a0
    move.l  a0,ug_comp_base
    bra.s   .chk_ram
.is_e3:
    clr.b   is_second_city
    lea     struct_ptrs_e3,a0
    move.l  a0,struct_poly_base
    lea     surf_meta_e3,a0
    move.l  a0,surf_meta_base
    lea     surf_names_e3,a0
    move.l  a0,surf_names_base
    lea     ug_room_to_comp_e3,a0
    move.l  a0,ug_r2c_base
    lea     ug_room_msg_e3,a0
    move.l  a0,ug_rmsg_base
    lea     ug_comp_ptrs_e3,a0
    move.l  a0,ug_comp_base
.chk_ram:
    clr.b   tt_pace_idx
    clr.b   is_tt
    clr.b   has_vbaselow
    bsr.s   probe_tt_vdo
    cmpi.l  #$100000,$42e.w     ; _phystop >= 1 MB?
    blo.s   .no_blt             ; safety guard
    bsr.w   probe_blitter
.no_blt:
    jmp     $40000.l

; Probe $ffff820d (has_vbaselow: STE/MegaSTE/TT/Falcon) and $ffff8400 (TT palette RAM)
probe_tt_vdo:
    movem.l d0/a0-a1,-(sp)
    move.w  sr,d0
    ori.w   #$0700,sr
    move.l  $8.w,a0
    lea     .ptv_nvl(pc),a1
    move.l  a1,$8.w
    move.l  sp,a1
    tst.b   $ffff820d.w
    move.b  #1,has_vbaselow
.ptv_nvl:
    move.l  a1,sp
    lea     .ptv_ntt(pc),a1
    move.l  a1,$8.w
    move.l  sp,a1
    tst.w   $ffff8400.w         ; TT palette RAM (exists ONLY on Atari TT)
    move.b  #1,is_tt
    clr.w   $ffff8262.w
.ptv_ntt:
    move.l  a1,sp
    move.l  a0,$8.w
    move.w  d0,sr

    ; Disable & flush 68030 Instruction Cache (safe via $10.w trap on 68000)
    move.l  d1,-(sp)
    move.w  sr,d0
    ori.w   #$0700,sr
    move.l  $10.w,a0
    lea     .no_030(pc),a1
    move.l  a1,$10.w
    move.l  sp,a1
    dc.w    $4e7a,$1002         ; movec cacr,d1
    andi.l  #$fffffffe,d1       ; clear EI (bit 0: disable I-cache, keep D-cache)
    ori.l   #$00000008,d1       ; set CI (bit 3: flush I-cache)
    dc.w    $4e7b,$1002         ; movec d1,cacr
.no_030:
    move.l  a1,sp
    move.l  a0,$10.w
    move.w  d0,sr
    move.l  (sp)+,d1

    movem.l (sp)+,d0/a0-a1
    rts

probe_blitter:
    movem.l d0/a0-a1,-(sp)
    move.w  sr,d0
    ori.w   #$0700,sr
    move.l  $8.w,a0             ; save Bus Error vector
    lea     .berr(pc),a1
    move.l  a1,$8.w
    move.l  sp,a1
    tst.b   BLT_CTRL.w          ; probe STE Blitter
    move.b  #1,has_blitter
    bra.s   .done
.berr:
    move.l  a1,sp
    clr.b   has_blitter
.done:
    move.l  a0,$8.w
    move.w  d0,sr
    movem.l (sp)+,d0/a0-a1
    rts

; ---------------------------------------------------------------------------
; Hook: VBL palette ($43302)
;   Original: move.l $623f2.l,$ff8250.l ; move.l $623f6.l,$ff8254.l (20 bytes)
; ---------------------------------------------------------------------------
hook_vbl_pal:
    move.b  #$80,$ffff8203.w    ; keep vbasemid=$80 ($078000/$0f8000) on TT/Falcon
    tst.b   has_vbaselow
    beq.s   .hvp_nvl
    clr.b   $ffff820d.w         ; keep vbaselow=0 on STE/MegaSTE/TT/Falcon
.hvp_nvl:
    tst.b   is_tt
    beq.s   .hvp_ntt
    move.b  $ffff8262.w,d0
    andi.b  #7,d0
    beq.s   .hvp_ntt
    clr.w   $ffff8262.w         ; keep TT Shifter in ST Low after E1 $8260 writes
.hvp_ntt:
    tst.b   map_active
    beq.s   .no_map_vbl
    movem.l d0-d7,-(sp)
    movem.l vp_pal(pc),d0-d7
    movem.l d0-d7,$ffff8240.w
    movem.l (sp)+,d0-d7
    tst.w   $624e4.l
    bne.s   .map_vbl_done
    clr.b   $fffffa1b.w         ; stop Timer B
    move.b  #$88,$fffffa21.w    ; 136 scanlines
    move.b  #$08,$fffffa1b.w    ; Event Count mode
.map_vbl_done:
    rts
.no_map_vbl:
    tst.b   flat_mode
    bne.s   .flat_vbl
    tst.b   wf_pal_restore
    beq.w   .orig_only
    clr.b   wf_pal_restore
    movem.l d0-d7,-(sp)
    movem.l dash_pal(pc),d0-d7
    movem.l d0-d7,$ffff8240.w
    movem.l (sp)+,d0-d7
    tst.w   $624e4.l
    bne.s   .orig_only
    clr.b   $fffffa1b.w         ; stop Timer B if game wasn't using it
    bra.s   .orig_only
.flat_vbl:
    tst.w   $6244c.l            ; crash-landing siren (no Timer B)?
    bne.s   .orig_only
    tst.w   $623fc.l            ; underground mode?
    bne.s   .ug_vbl

    movem.l d0-d7,-(sp)
    movem.l vp_pal(pc),d0-d7    ; load 16-colour viewport palette
    movem.l d0-d7,$ffff8240.w
    movem.l (sp)+,d0-d7
.arm_tb:
    tst.w   $624e4.l            ; Timer B line count already set?
    bne.s   .flat_pal_done
    clr.b   $fffffa1b.w         ; stop Timer B
    move.b  #$88,$fffffa21.w    ; 136 scanlines
    move.b  #$08,$fffffa1b.w    ; Event Count mode
.flat_pal_done:
    move.l  $623f2.l,$ffff8250.w
    move.l  $623f6.l,$ffff8254.w
    tst.w   $623fc.l
    bne.s   .skip_grey
    move.w  #$0222,$ffff8256.w  ; index 11 = asphalt grey (matches color 1)
.skip_grey:
    rts

.orig_only:
    move.l  $623f2.l,$ffff8250.w
    move.l  $623f6.l,$ffff8254.w
    rts

.ug_vbl:
    movem.l d0-d7/a0,-(sp)
    lea     ug_pal(pc),a0
    clr.w   (a0)                ; color 0 = black (doors)
    move.w  $623f6.l,d0         ; base room colour ($0RGB)
    beq.s   .ug_dark
    move.w  d0,d2               ; save base
    moveq   #-2,d1
    bsr.s   shade_st_rgb
    move.w  d0,2(a0)            ; color 1 = floor (darkest)
    move.w  d2,d0
    moveq   #-1,d1
    bsr.s   shade_st_rgb
    move.w  d0,4(a0)            ; color 2 = Z walls (medium-dark)
    move.w  d2,6(a0)            ; color 3 = X walls (base)
    move.w  d2,d0
    moveq   #1,d1
    bsr.s   shade_st_rgb
    move.w  d0,8(a0)            ; color 4 = ceiling (lightest)
    bra.s   .ug_load_pal
.ug_dark:
    clr.l   2(a0)
    clr.l   6(a0)
.ug_load_pal:
    movem.l (a0),d0-d7
    movem.l d0-d7,$ffff8240.w
    movem.l (sp)+,d0-d7/a0
    bra.w   .arm_tb

; Shade 3-bit-per-channel Atari ST $0RGB in d0.w by signed delta d1.w (-2..+1) -> d0.w
shade_st_rgb:
    movem.l d2-d5,-(sp)
    moveq   #0,d3               ; accumulator
    moveq   #0,d4               ; shift (0, 4, 8)
    moveq   #2,d5
.s_ch:
    move.w  d0,d2
    lsr.w   d4,d2
    andi.w  #7,d2
    add.w   d1,d2
    bpl.s   .s_nneg
    moveq   #0,d2
.s_nneg:
    cmpi.w  #7,d2
    ble.s   .s_nok
    moveq   #7,d2
.s_nok:
    lsl.w   d4,d2
    or.w    d2,d3
    addq.w  #4,d4
    dbra    d5,.s_ch
    move.w  d3,d0
    movem.l (sp)+,d2-d5
    rts

; ---------------------------------------------------------------------------
; Hook: Timer B dashboard palette ($42f76)
;   Original: move.l $62440.l,$ff8250.l ; move.l $62444.l,$ff8254.l (20 bytes)
; ---------------------------------------------------------------------------
hook_tb_pal:
    tst.b   flat_mode
    beq.s   .orig_only
    tst.b   dash_pal_valid
    beq.s   .orig_only
    movem.l d0-d7,-(sp)
    movem.l dash_pal(pc),d0-d7
    movem.l d0-d7,$ffff8240.w
    movem.l (sp)+,d0-d7
.orig_only:
    move.l  $62440.l,$ffff8250.w
    move.l  $62444.l,$ffff8254.w
    rts

; ---------------------------------------------------------------------------
; Hook: Pre-horizon clear ($48b72)
;   Original: move.w #$87,d5 ; movea.l $62340.l,a1 ; movea.l #$a0,a0 (16 bytes)
;   Clears bitplane 2 (+4) to 0 and sets bitplane 3 (+6) to $ffff across
;   the 136-line viewport (20 words x 136 lines) of back buffer $62340.l.
; ---------------------------------------------------------------------------
hook_pre_horizon:
    ; Track visited surface sectors & handle M map overlay request
    tst.w   $623fc.l
    bne.s   .chk_map_req
    tst.w   $6244c.l
    bne.s   .chk_map_req
    moveq   #0,d0
    move.b  $623a7.l,d0         ; sector X (0..15)
    moveq   #0,d1
    move.b  $623af.l,d1         ; sector Y (0..15)
    move.b  d0,d2
    or.b    d1,d2
    andi.b  #$f0,d2
    bne.s   .chk_map_req
    lsl.w   #4,d1
    or.w    d1,d0
    move.w  d0,last_surf_sid
    move.w  d0,d1
    lsr.w   #3,d1
    andi.w  #7,d0
    lea     visited_map(pc),a0
    bset    d0,(a0,d1.w)
    bra.s   .chk_benson
.chk_map_req:
    tst.w   $623fc.l
    beq.s   .chk_benson
    move.w  last_surf_sid(pc),d0
    bmi.s   .chk_benson
    move.w  #-1,last_surf_sid
    move.w  d0,d1
    lsr.w   #3,d1
    andi.w  #7,d0
    lea     visited_complexes(pc),a0
    bset    d0,(a0,d1.w)
.chk_benson:
    move.w  $62470.l,d0
    beq.s   .chk_ovl_req
    move.w  benson_last_off(pc),d2
    cmp.w   d2,d0
    beq.s   .chk_ovl_req
    move.w  d0,benson_last_off
    ; Filter out horizontal scroll ticks of the same message
    tst.w   d2
    beq.s   .bl_new
    cmp.w   d2,d0
    bls.s   .bl_new
    move.w  d0,d1
    sub.w   d2,d1
    cmpi.w  #64,d1
    bhs.s   .bl_new
    lea     $70000,a0
    adda.w  d2,a0
    subq.w  #1,d1
.bl_sc:
    move.b  (a0)+,d2
    beq.s   .bl_new
    cmpi.b  #$ff,d2
    beq.s   .bl_new
    dbra    d1,.bl_sc
    bra.s   .chk_ovl_req
.bl_new:
    ; Verify string at $70000+d0 has at least one non-space printable ASCII char
    lea     $70000,a0
    adda.w  d0,a0
.bl_chk:
    move.b  (a0)+,d1
    beq.s   .chk_ovl_req
    cmpi.b  #$ff,d1
    beq.s   .chk_ovl_req
    cmpi.b  #$21,d1
    blo.s   .bl_chk
    cmpi.b  #$7e,d1
    bhi.s   .bl_chk
    ; Shift benson_log[0..6] -> [1..7], insert newest at [0]
    lea     benson_log+14(pc),a0
    moveq   #6,d2
.bl_sh:
    move.w  -(a0),2(a0)
    dbra    d2,.bl_sh
    move.w  d0,benson_log
    cmpi.b  #8,benson_log_cnt
    bhs.s   .chk_ovl_req
    addq.b  #1,benson_log_cnt
.chk_ovl_req:
    moveq   #0,d0
    move.b  ovl_open_req(pc),d0
    beq.s   .no_map_req
    clr.b   ovl_open_req
    subq.b  #1,d0
    move.b  d0,ovl_tab
    bsr.w   run_tabbed_overlay
.no_map_req:
    tst.b   flat_mode
    bne.s   .do_clear
    tst.b   wf_clean_cnt
    beq.w   .done
    subq.b  #1,wf_clean_cnt
.do_clear:
    tst.b   flat_mode
    beq.s   .do_blt_or_cpu      ; wireframe cleanup still needs clear
    tst.w   $623fc.l            ; underground mode? 6 room quads cover 100% of viewport
    bne.w   .done
.do_blt_or_cpu:
    movea.l $62340.l,a1
    tst.b   has_blitter
    beq.s   .cpu_clear

    ; STE Blitter plane 2 clear (op=0 -> all 0s)
    move.w  #8,BLT_DST_XINC.w
    move.w  #8,BLT_DST_YINC.w
    move.w  #-1,BLT_ENDMASK1.w
    move.w  #-1,BLT_ENDMASK2.w
    move.w  #-1,BLT_ENDMASK3.w
    clr.b   BLT_HOP.w
    clr.b   BLT_SKEW.w

    lea     4(a1),a0
    move.l  a0,BLT_DST_ADDR.w
    move.w  #20,BLT_XCOUNT.w
    move.w  #136,BLT_YCOUNT.w
    clr.b   BLT_OP.w            ; all 0s
    move.b  #$80,BLT_CTRL.w     ; shared-bus non-HOG ($80) for IKBD ACIA safety
.blt_p2:
    bset    #7,BLT_CTRL.w
    nop
    bne.s   .blt_p2

    ; STE Blitter plane 3 set (op=15 -> all 1s)
    lea     6(a1),a0
    move.l  a0,BLT_DST_ADDR.w
    move.w  #20,BLT_XCOUNT.w
    move.w  #136,BLT_YCOUNT.w
    move.b  #15,BLT_OP.w        ; all 1s
    move.b  #$80,BLT_CTRL.w     ; shared-bus non-HOG ($80) for IKBD ACIA safety
.blt_p3:
    bset    #7,BLT_CTRL.w
    nop
    bne.s   .blt_p3
    bra.s   .done

.cpu_clear:
    movem.l d0-d1/a1,-(sp)
    moveq   #0,d0
    moveq   #-1,d1
    move.w  #136*20-1,d5
.cloop:
    move.w  d0,4(a1)
    move.w  d1,6(a1)
    addq.l  #8,a1
    dbra    d5,.cloop
    movem.l (sp)+,d0-d1/a1

.done:
    move.w  #$87,d5
    movea.l $62340.l,a1
    movea.l #$a0,a0
    rts

; ---------------------------------------------------------------------------
; Hook: Pre-flip ($48b40) — optional test polygons when TEST_POLY=1
;   Original: move.b $62341.l,d0 (6 bytes)
; ---------------------------------------------------------------------------
hook_pre_flip:
    tst.b   test_poly
    beq.s   .done
    tst.b   flat_mode
    beq.s   .done
    tst.w   $623fc.l
    bne.s   .done

    movem.l d0-d7/a0-a6,-(sp)
    movea.l $62340.l,a1
    lea     test_poly_1(pc),a0
    moveq   #2,d0               ; sunlit tan/yellow front wall
    bsr.w   draw_poly_4bp
    lea     test_poly_2(pc),a0
    moveq   #3,d0               ; shaded side wall
    bsr.w   draw_poly_4bp
    lea     test_poly_3(pc),a0
    moveq   #4,d0               ; roof
    bsr.w   draw_poly_4bp
    movem.l (sp)+,d0-d7/a0-a6

.done:
    move.b  $62341.l,d0
    rts

; Pace main loop to 12.500 FPS across 8/16/32MHz CPUs (4 VBLs @ 50Hz; 4.8 VBLs [5,5,5,5,4] @ 60Hz TT)
hook_frame_pace:
    move.w  $468.w,d0
.hfp_vbl1:
    cmp.w   $468.w,d0
    beq.s   .hfp_vbl1
    move.l  d1,-(sp)
    moveq   #4,d1
    tst.b   is_tt
    beq.s   .hfp_pace
    addq.b  #1,tt_pace_idx
    cmpi.b  #5,tt_pace_idx
    blo.s   .hfp_tt5
    clr.b   tt_pace_idx
    bra.s   .hfp_pace
.hfp_tt5:
    moveq   #5,d1
.hfp_pace:
    move.w  $468.w,d0
    sub.w   last_frame_vbl(pc),d0
    cmp.w   d1,d0
    blo.s   .hfp_pace
    move.w  $468.w,last_frame_vbl
    move.l  (sp)+,d1
    rts

; ---------------------------------------------------------------------------
; Hooks: Keyboard polling via BIOS Bconstat(2)/Bconin(2) ($45094..$45324)
;   Avoids GEMDOS trap #1 in the main loop (safe against non-XBRA trap #1 TSRs).
; ---------------------------------------------------------------------------
hook_cconis:
    move.w  #2,-(sp)            ; Bconstat(CON:)
    move.w  #1,-(sp)
    trap    #13
    addq.l  #4,sp
    rts

hook_crawcin:
    move.w  #2,-(sp)            ; Bconin(CON:)
    move.w  #2,-(sp)
    trap    #13
    addq.l  #4,sp
    rts

; ---------------------------------------------------------------------------
; Hook: 3D Object Renderer ($43f0e)
;   Original: movea.l a4,a0 ; move.b (a0)+,d1 ; bpl.b $43f34 (6 bytes, jmp $80038.l)
; ---------------------------------------------------------------------------
hook_obj_draw:
    tst.b   flat_mode
    beq.w   .fallback_wire

    move.w  $6240e.l,d0
    andi.w  #63,d0
    lsl.w   #2,d0
    lea     obj_poly_ptrs,a0
    movea.l (a0,d0.w),a0
    move.w  (a0)+,d7            ; n_faces
    beq.w   .fallback_wire
    bsr.w   draw_mesh_faces
    rts

.fallback_wire:
    movea.l a4,a0
    move.b  (a0)+,d1
    bpl.s   .is_bpl
    jmp     $43f14.l
.is_bpl:
    jmp     $43f34.l

; ---------------------------------------------------------------------------
; Hook: Structure ID capture ($44742)
;   Original: andi.w #$ff,d3 ; movea.l #$631f4,a0 (10 bytes, jsr $8003e.l)
; ---------------------------------------------------------------------------
hook_struct_id:
    andi.w  #$ff,d3
    move.w  d3,cur_struct_id
    movea.l #$631f4,a0
    rts

; ---------------------------------------------------------------------------
; Hook: Structure Renderer ($4741e)
;   Original: movea.l $623a2.l,a0 ; clr.w $624c8.l (12 bytes, jmp $80044.l)
; ---------------------------------------------------------------------------
hook_struct_draw:
    tst.b   flat_mode
    beq.w   .s_fallback_wire
    tst.w   $623fc.l
    bne.s   .ug_room_draw

    move.w  cur_struct_id,d0
    andi.w  #255,d0
    lsl.w   #2,d0
    movea.l struct_poly_base,a0
    movea.l (a0,d0.w),a0
    move.w  (a0)+,d7            ; n_faces
    beq.w   .s_fallback_wire

    bsr.w   draw_mesh_faces
    rts

.ug_room_draw:
    ; Underground room: draw 6 shaded walls/floor/ceiling, then solid black doors
    lea     ug_room_faces(pc),a0
    moveq   #6,d7
    bsr.w   draw_mesh_faces

    move.w  ug_door_cnt,d6
    beq.w   .ug_done
    subq.w  #1,d6
    lea     ug_doors,a4
.ug_dloop:
    moveq   #0,d0
    move.b  (a4)+,d0            ; start_v
    moveq   #0,d1
    move.b  (a4)+,d1            ; n_verts
    moveq   #0,d2
    move.b  (a4)+,d2            ; shape
    addq.l  #1,a4               ; pad

    lea     ug_door_face,a0
    cmpi.b  #6,d2
    beq.s   .ug_s6
    cmpi.b  #8,d2
    bhi.s   .ug_poly
    ; Shapes 0..5, 7, 8: outer frame is first 4 verts
    move.b  #4,(a0)+
    move.b  #$40,(a0)+          ; double-sided black (color 0)
    move.b  d0,(a0)+
    addq.b  #1,d0
    move.b  d0,(a0)+
    addq.b  #1,d0
    move.b  d0,(a0)+
    addq.b  #1,d0
    move.b  d0,(a0)+
    bra.s   .ug_ddraw
.ug_s6:
    move.b  #4,(a0)+
    move.b  #$40,(a0)+
    move.b  d0,d3
    addq.b  #4,d3
    move.b  d3,(a0)+            ; start+4
    move.b  d0,(a0)+            ; start+0
    move.b  d0,d3
    addq.b  #2,d3
    move.b  d3,(a0)+            ; start+2
    move.b  d0,d3
    addq.b  #1,d3
    move.b  d3,(a0)+            ; start+1
    bra.s   .ug_ddraw
.ug_poly:
    cmpi.w  #6,d1
    ble.s   .ug_pnok
    moveq   #6,d1
.ug_pnok:
    cmpi.w  #3,d1
    blt.s   .ug_dnext
    move.b  d1,(a0)+
    move.b  #$40,(a0)+
    subq.w  #1,d1
.ug_pv:
    move.b  d0,(a0)+
    addq.b  #1,d0
    dbra    d1,.ug_pv
.ug_ddraw:
    movem.l d6/a4,-(sp)
    lea     ug_door_face,a0
    moveq   #1,d7
    bsr.w   draw_mesh_faces
    movem.l (sp)+,d6/a4
.ug_dnext:
    dbra    d6,.ug_dloop
.ug_done:
    rts

.s_fallback_wire:
    movea.l $623a2.l,a0
    clr.w   $624c8.l
    jmp     $4742a.l

; ---------------------------------------------------------------------------
; Underground room & door tracking hooks ($44d34, $44dec, $44e46)
; ---------------------------------------------------------------------------
hook_ug_reset:
    clr.w   ug_door_cnt
    move.w  #$2c,$623a4.l
    move.w  #$1c,$623a0.l
    rts

hook_ug_shape:
    move.w  d2,d3
    andi.b  #$f,d3
    movea.l #$44f28,a3
    move.b  d3,ug_cur_shape
    move.w  d2,-(sp)
    move.w  $623a0.l,d2
    addq.w  #4,d2
    lsr.w   #2,d2
    move.b  d2,ug_cur_start
    move.w  (sp)+,d2
    rts

hook_ug_door:
    move.w  a4,$623a0.l
    move.w  a5,$623a4.l
    move.w  ug_door_cnt,d0
    cmpi.w  #16,d0
    bge.s   .ud_done
    move.w  d0,d1
    lsl.w   #2,d1
    lea     ug_doors,a0
    adda.w  d1,a0
    move.b  ug_cur_start,d1
    move.b  d1,(a0)+            ; start_v
    move.w  a4,d2
    lsr.w   #2,d2
    sub.b   d1,d2
    addq.b  #1,d2
    move.b  d2,(a0)+            ; n_verts
    move.b  ug_cur_shape,(a0)+  ; shape
    clr.b   (a0)+               ; pad
    addq.w  #1,d0
    move.w  d0,ug_door_cnt
.ud_done:
    rts

; ---------------------------------------------------------------------------
; Hook: Macro-road renderer ($445c4)
;   Original: movea.l $6241c.l,a0 ; cmpa.l #$627f8,a0 (12 bytes, jmp $80062.l)
;   Draws all visible city highways (surrounding + current sector) as 3D grey
;   asphalt quads so roads never vanish or turn into black lines at sector edges.
; ---------------------------------------------------------------------------
hook_macro_roads:
    tst.b   flat_mode
    beq.s   .mr_native
    tst.w   $623aa.l            ; high altitude (>= 256)? native lines in grey ($0222)!
    beq.s   .mr_flat
.mr_native:
    movea.l $6241c.l,a0
    cmpa.l  #$627f8,a0
    jmp     $445d0.l

.mr_flat:
    movem.l d0-d7/a0-a6,-(sp)

    ; Precompute 1/256-sector half-width vectors from $62372 rotation matrix:
    ;   macro_ex = (+1/256, 0, 0) rotated -> ($6237e, $6238a, $62372)
    ;   macro_ez = (0, 0, +1/256) rotated -> ($62386, $62392, $6237a)
    lea     macro_ex,a1
    move.l  $6237e.l,d0
    bsr.w   .mr_scale_hw
    move.l  d0,(a1)+
    move.l  $6238a.l,d0
    bsr.w   .mr_scale_hw
    move.l  d0,(a1)+
    move.l  $62372.l,d0
    bsr.w   .mr_scale_hw
    move.l  d0,(a1)+

    lea     macro_ez,a1
    move.l  $62386.l,d0
    bsr.w   .mr_scale_hw
    move.l  d0,(a1)+
    move.l  $62392.l,d0
    bsr.w   .mr_scale_hw
    move.l  d0,(a1)+
    move.l  $6237a.l,d0
    bsr.w   .mr_scale_hw
    move.l  d0,(a1)+

    movea.l $62340.l,a1         ; back buffer

    ; 1. Surrounding sector macro-road segments ($6241c down to $627f8)
    movea.l $6241c.l,a4
.mr_loop:
    cmpa.l  #$627f8,a4
    beq.s   .mr_cur_sector
    moveq   #0,d0
    move.b  -(a4),d0
    moveq   #0,d1
    move.b  -(a4),d1
    ; Far-segment fast path: if both endpoints in front AND z_exp >= 17 (>= 2 sectors),
    ; road width is < 0.5px, so draw 1px native line in asphalt grey ($0222).
    lea     $61e0e,a5
    move.w  (a5,d0.w),d2
    or.w    (a5,d1.w),d2
    bmi.s   .mr_draw_quad       ; at least one behind camera -> 3D clip
    lea     $6130e,a5
    cmpi.w  #17,(a5,d0.w)
    blt.s   .mr_draw_quad
    cmpi.w  #17,(a5,d1.w)
    blt.s   .mr_draw_quad
    move.l  a4,-(sp)
    addi.l  #$60000,d0
    addi.l  #$60000,d1
    movea.l d0,a1
    movea.l d1,a2
    jsr     $4745e.l
    movea.l (sp)+,a4
    movea.l $62340.l,a1
    bra.s   .mr_loop
.mr_draw_quad:
    bsr.s   draw_macro_road_seg
    bra.s   .mr_loop

.mr_cur_sector:
    ; 2. Current sector's 2 highways (unconditional regardless of $623aa altitude)
    tst.w   $6244c.l
    bne.s   .mr_done
    tst.b   $627e4.l
    beq.s   .mr_cur2
    move.w  #$f0,d0
    move.w  #$f4,d1
    bsr.s   draw_macro_road_seg
.mr_cur2:
    tst.b   $627ec.l
    beq.s   .mr_done
    move.w  #$f8,d0
    move.w  #$fc,d1
    bsr.s   draw_macro_road_seg

.mr_done:
    movem.l (sp)+,d0-d7/a0-a6
    rts

; Scale woakes float d0.l by 256 (exp += 8, or $fff01000 if exp <= -16)
.mr_scale_hw:
    swap    d0
    cmpi.w  #-16,d0
    ble.s   .mr_hw_zero
    addq.w  #8,d0
    swap    d0
    rts
.mr_hw_zero:
    move.l  #$fff01000,d0
    rts

; ---------------------------------------------------------------------------
; draw_macro_road_seg: draw one macro-road segment as a 3D grey quad
;   In: d0.w = v0 offset, d1.w = v1 offset, a1 = screen (preserved)
; ---------------------------------------------------------------------------
draw_macro_road_seg:
    ; Skip only if BOTH endpoints are behind camera (bit 15 of $61e0e)
    lea     $61e0e,a5
    move.w  (a5,d0.w),d2
    and.w   (a5,d1.w),d2
    bmi.w   .dmr_done

    ; Choose perpendicular half-width vector from original grid bytes at $626f4
    lea     $626f4,a5
    move.b  (a5,d0.w),d2
    move.b  (a5,d1.w),d3
    andi.b  #$0f,d2
    andi.b  #$0f,d3
    cmp.b   d2,d3
    beq.s   .dmr_ns
    lea     macro_ez,a2         ; East-West road -> width along Z
    bra.s   .dmr_got_hw
.dmr_ns:
    lea     macro_ex,a2         ; North-South road -> width along X
.dmr_got_hw:

    ; Find max_exp across P0 ($6110e/$6120e/$6130e[d0]), P1 ([d1]), and W (a2[0..2])
    move.w  #-32,d3
    lea     $6110e,a3
    move.w  (a3,d0.w),d2
    cmp.w   d3,d2
    ble.s   .dmr_e1
    move.w  d2,d3
.dmr_e1:
    move.w  (a3,d1.w),d2
    cmp.w   d3,d2
    ble.s   .dmr_e2
    move.w  d2,d3
.dmr_e2:
    lea     $6120e,a3
    move.w  (a3,d0.w),d2
    cmp.w   d3,d2
    ble.s   .dmr_e3
    move.w  d2,d3
.dmr_e3:
    move.w  (a3,d1.w),d2
    cmp.w   d3,d2
    ble.s   .dmr_e4
    move.w  d2,d3
.dmr_e4:
    lea     $6130e,a3
    move.w  (a3,d0.w),d2
    cmp.w   d3,d2
    ble.s   .dmr_e5
    move.w  d2,d3
.dmr_e5:
    move.w  (a3,d1.w),d2
    cmp.w   d3,d2
    ble.s   .dmr_e6
    move.w  d2,d3
.dmr_e6:
    move.w  (a2),d2
    cmp.w   d3,d2
    ble.s   .dmr_e7
    move.w  d2,d3
.dmr_e7:
    move.w  4(a2),d2
    cmp.w   d3,d2
    ble.s   .dmr_e8
    move.w  d2,d3
.dmr_e8:
    move.w  8(a2),d2
    cmp.w   d3,d2
    ble.s   .dmr_e9
    move.w  d2,d3
.dmr_e9:
    cmpi.w  #-15,d3
    blt.w   .dmr_done

    ; Decode P0 -> road_pts[0..2], P1 -> road_pts[3..5], W -> dash_hw[0..2]
    move.w  d1,d4               ; save v1 offset
    lea     road_pts,a5
    lea     $6110e,a3
    bsr.w   dec_comp_global
    move.w  d1,(a5)+
    lea     $6120e,a3
    bsr.w   dec_comp_global
    move.w  d1,(a5)+
    lea     $6130e,a3
    bsr.w   dec_comp_global
    move.w  d1,(a5)+

    move.w  d4,d0               ; v1 offset
    lea     $6110e,a3
    bsr.w   dec_comp_global
    move.w  d1,(a5)+
    lea     $6120e,a3
    bsr.w   dec_comp_global
    move.w  d1,(a5)+
    lea     $6130e,a3
    bsr.w   dec_comp_global
    move.w  d1,(a5)+

    movea.l a2,a3               ; macro_ex / macro_ez (3 longs)
    lea     dash_hw,a5
    moveq   #0,d0
    bsr.w   dec_comp_global
    move.w  d1,(a5)+
    moveq   #4,d0
    bsr.w   dec_comp_global
    move.w  d1,(a5)+
    moveq   #8,d0
    bsr.w   dec_comp_global
    move.w  d1,(a5)

    ; Build quad in clip_buf_a: P0-W, P1-W, P1+W, P0+W
    lea     road_pts,a3
    lea     dash_hw,a2
    lea     clip_buf_a,a5
    ; P0 - W
    move.w  (a3),d0
    sub.w   (a2),d0
    move.w  d0,(a5)+
    move.w  2(a3),d0
    sub.w   2(a2),d0
    move.w  d0,(a5)+
    move.w  4(a3),d0
    sub.w   4(a2),d0
    move.w  d0,(a5)+
    ; P1 - W
    move.w  6(a3),d0
    sub.w   (a2),d0
    move.w  d0,(a5)+
    move.w  8(a3),d0
    sub.w   2(a2),d0
    move.w  d0,(a5)+
    move.w  10(a3),d0
    sub.w   4(a2),d0
    move.w  d0,(a5)+
    ; P1 + W
    move.w  6(a3),d0
    add.w   (a2),d0
    move.w  d0,(a5)+
    move.w  8(a3),d0
    add.w   2(a2),d0
    move.w  d0,(a5)+
    move.w  10(a3),d0
    add.w   4(a2),d0
    move.w  d0,(a5)+
    ; P0 + W
    move.w  (a3),d0
    add.w   (a2),d0
    move.w  d0,(a5)+
    move.w  2(a3),d0
    add.w   2(a2),d0
    move.w  d0,(a5)+
    move.w  4(a3),d0
    add.w   4(a2),d0
    move.w  d0,(a5)+

    move.b  #$40,cur_face_flags ; double-sided grey asphalt (color 1)
    moveq   #4,d5
    moveq   #1,d6
    movem.l a1/a4,-(sp)
    bsr.w   clip_buf_a_and_draw
    movem.l (sp)+,a1/a4
.dmr_done:
    rts

; ---------------------------------------------------------------------------
; Hook: Keyboard poll ($45344)
;   Original: move.w d0,$62422.l ; move.w d0,$62424.l (12 bytes)
;   Tab (scancode $0f) toggles flat_mode between 1 (flat-shaded) and 0 (wireframe).
; ---------------------------------------------------------------------------
hook_key_poll:
    cmpi.b  #$0f,d0             ; Tab key?
    beq.w   .do_tab
    cmpi.b  #$32,d0             ; M key? (Map tab)
    bne.s   .chk_i
    move.b  #1,ovl_open_req
    bra.w   .swallow
.chk_i:
    cmpi.b  #$17,d0             ; I key? (Inventory tab)
    bne.s   .chk_b
    move.b  #2,ovl_open_req
    bra.w   .swallow
.chk_b:
    cmpi.b  #$23,d0             ; H key? (History / Benson Log tab)
    bne.s   .chk_k
    move.b  #3,ovl_open_req
    bra.w   .swallow
.chk_k:
    cmpi.b  #$62,d0             ; HELP key? (Controls tab)
    beq.s   .open_k
    cmpi.b  #$35,d0             ; '/' or '?' key? (Controls tab)
    bne.s   .chk_qsave
.open_k:
    move.b  #4,ovl_open_req
    bra.w   .swallow
.chk_qsave:
    cmpi.b  #$1a,d0             ; [ key -> Quick-Save Slot 0
    bne.s   .chk_qload
    addq.l  #4,sp               ; unwind hook_key_poll return -> $45344's caller
    move.w  #$19,-(sp)          ; Dgetdrv()
    trap    #1
    addq.l  #2,sp
    addi.b  #'A',d0
    move.b  d0,$451d6.l
    move.b  #'0',$451db.l
    jmp     $45218.l
.chk_qload:
    cmpi.b  #$1b,d0             ; ] key -> Quick-Load Slot 0
    bne.s   .store_key
    addq.l  #4,sp
    move.w  #$19,-(sp)          ; Dgetdrv()
    trap    #1
    addq.l  #2,sp
    addi.b  #'A',d0
    move.b  d0,$451d6.l
    move.b  #'0',$451db.l
    jmp     $45110.l
.do_tab:
    eor.b   #1,flat_mode
    bne.s   .to_flat
    move.b  #2,wf_clean_cnt     ; clean both double buffers ($68000 & $78000)
    move.b  #1,wf_pal_restore   ; restore original palette in VBL
    bra.s   .swallow
.to_flat:
    clr.b   wf_clean_cnt
    clr.b   wf_pal_restore
.swallow:
    move.w  #$ff,d0             ; consume Tab (matching game's no-key sentinel $00ff)
.store_key:
    move.w  d0,$62422.l
    move.w  d0,$62424.l
    rts

; ---------------------------------------------------------------------------
; Shared mesh face renderer: a0 = first face record, d7.w = n_faces (> 0)
; ---------------------------------------------------------------------------
draw_mesh_faces:
    subq.w  #1,d7

    lea     $61c0e,a2           ; sx[v*4]
    lea     $61d0e,a3           ; sy[v*4]
    lea     $61e0e,a5           ; clip_flag[v*4]
    movea.l $62340.l,a1         ; back buffer

.face_loop:
    moveq   #0,d5
    move.b  (a0)+,d5            ; n_verts
    moveq   #0,d6
    move.b  (a0)+,d6            ; raw color + flags ($40=2-sided, $80=dashed road)
    move.b  d6,cur_face_flags
    andi.w  #$3f,d6             ; palette color 0..15

    ; Quick-check behind-camera count (bit 15 of $61e0e)
    movea.l a0,a4               ; save vertex index pointer
    moveq   #0,d1               ; n_behind
    move.w  d5,d4
    subq.w  #1,d4
.chk_loop:
    moveq   #0,d0
    move.b  (a0)+,d0
    lsl.w   #2,d0
    tst.w   (a5,d0.w)
    bpl.s   .chk_ok
    addq.w  #1,d1
.chk_ok:
    dbra    d4,.chk_loop

    tst.w   d1
    beq.s   .fast_face          ; all vertices in front of camera
    cmp.w   d5,d1
    beq.w   .next_face          ; all vertices behind camera

    ; Straddles near plane: 3D Sutherland-Hodgman clip & draw
.do_near_clip:
    movem.l d5/d7/a0/a2-a5,-(sp)
    movea.l a4,a0
    bsr.w   clip_near_and_draw
    movem.l (sp)+,d5/d7/a0/a2-a5
    btst    #7,cur_face_flags
    beq.w   .next_face
    cmpi.w  #4,d5
    bne.w   .next_face
    movem.l d7/a0/a2-a3/a5,-(sp)
    movea.l a4,a0
    bsr.w   draw_road_dashes
    movem.l (sp)+,d7/a0/a2-a3/a5
    bra.w   .next_face

.fast_face:
    movea.l a4,a0               ; rewind to vertex indices
    lea     poly_scratch,a6
    move.w  d5,(a6)+
    move.w  d5,d4
    subq.w  #1,d4

.v_loop:
    moveq   #0,d0
    move.b  (a0)+,d0
    lsl.w   #2,d0
    move.w  #319,d1
    sub.w   (a2,d0.w),d1        ; screen_x = 319 - sx ($63450 is right-to-left)
    move.w  d1,d2
    addi.w  #1024,d2
    cmpi.w  #2048,d2            ; guard extreme projection overflow
    bhi.s   .overflow_clip
    move.w  (a3,d0.w),d2        ; sy
    move.w  d2,d3
    addi.w  #1024,d3
    cmpi.w  #2048,d3
    bhi.s   .overflow_clip
    move.w  d1,(a6)+
    move.w  d2,(a6)+
    dbra    d4,.v_loop

    ; 2D backface cull: (x1-x0)*(y2-y0) - (y1-y0)*(x2-x0)
    btst    #6,cur_face_flags   ; double-sided?
    bne.s   .fast_cull_ok
    lea     poly_scratch+2,a6
    move.w  (a6),d0             ; x0
    move.w  2(a6),d1            ; y0
    move.w  4(a6),d2            ; x1
    sub.w   d0,d2               ; dx1
    move.w  6(a6),d3            ; y1
    sub.w   d1,d3               ; dy1
    move.w  8(a6),d4            ; x2
    sub.w   d0,d4               ; dx2
    move.w  10(a6),d5           ; y2
    sub.w   d1,d5               ; dy2
    muls.w  d5,d2               ; dx1 * dy2
    muls.w  d4,d3               ; dx2 * dy1
    sub.l   d3,d2
    ble.s   .next_face
.fast_cull_ok:

    move.l  a0,-(sp)
    lea     poly_scratch,a0
    move.w  d6,d0
    bsr.w   draw_poly_4bp
    btst    #7,cur_face_flags
    beq.s   .no_fast_dash
    movem.l d7/a2-a5,-(sp)
    movea.l a4,a0
    bsr.w   draw_road_dashes
    movem.l (sp)+,d7/a2-a5
.no_fast_dash:
    movea.l (sp)+,a0
    bra.s   .next_face

.overflow_clip:
    adda.w  d4,a0               ; advance a0 to end of this face's vertex bytes
    bra.w   .do_near_clip       ; clip against z >= 4 instead of dropping the face
.next_face:
    dbra    d7,.face_loop
    rts

; ---------------------------------------------------------------------------
; clip_near_and_draw: 3D Sutherland-Hodgman near-plane clip (z >= 4)
;   In: a0 = vertex index bytes, d5.w = n_verts (3..8), d6.w = color, a1 = screen
; ---------------------------------------------------------------------------
Z_NEAR equ 8

clip_near_and_draw:
    ; 1. Find max_exp across all cx/cy/cz ($6110e/$6120e/$6130e)
    move.w  #-32,d3             ; max_exp
    movea.l a0,a2
    move.w  d5,d4
    subq.w  #1,d4
.exp_loop:
    moveq   #0,d0
    move.b  (a2)+,d0
    lsl.w   #2,d0
    lea     $6110e,a3
    move.w  (a3,d0.w),d1        ; cx exp
    cmp.w   d3,d1
    ble.s   .e1
    move.w  d1,d3
.e1:
    lea     $6120e,a3
    move.w  (a3,d0.w),d1        ; cy exp
    cmp.w   d3,d1
    ble.s   .e2
    move.w  d1,d3
.e2:
    lea     $6130e,a3
    move.w  (a3,d0.w),d1        ; cz exp
    cmp.w   d3,d1
    ble.s   .e3
    move.w  d1,d3
.e3:
    dbra    d4,.exp_loop

    cmpi.w  #-15,d3
    blt.w   clip_done_global

    ; 2. Decode and scale vertices into clip_buf_a (x.w, y.w, z.w)
    movea.l a0,a2
    lea     clip_buf_a,a4
    move.w  d5,d4
    subq.w  #1,d4
.dec_loop:
    moveq   #0,d0
    move.b  (a2)+,d0
    lsl.w   #2,d0
    ; x
    lea     $6110e,a3
    bsr.w   dec_comp_global
    move.w  d1,(a4)+
    ; y
    lea     $6120e,a3
    bsr.w   dec_comp_global
    move.w  d1,(a4)+
    ; z
    lea     $6130e,a3
    bsr.w   dec_comp_global
    move.w  d1,(a4)+
    dbra    d4,.dec_loop

    ; 3. 5-plane 3D frustum clip: clip_buf_a <-> clip_buf_b
clip_buf_a_and_draw:
    move.w  d6,-(sp)            ; preserve face color
    lea     clip_buf_a,a2
    lea     clip_buf_b,a3
    moveq   #0,d6               ; plane 0: z >= Z_NEAR
    bsr.w   sh_clip_plane
    cmpi.w  #2,d7
    blt.s   .clip_abort
    move.w  d7,d5
    lea     clip_buf_b,a2
    lea     clip_buf_a,a3
    moveq   #1,d6               ; plane 1: 2z - x >= 0
    bsr.w   sh_clip_plane
    cmpi.w  #2,d7
    blt.s   .clip_abort
    move.w  d7,d5
    lea     clip_buf_a,a2
    lea     clip_buf_b,a3
    moveq   #2,d6               ; plane 2: 2z + x >= 0
    bsr.w   sh_clip_plane
    cmpi.w  #2,d7
    blt.s   .clip_abort
    move.w  d7,d5
    lea     clip_buf_b,a2
    lea     clip_buf_a,a3
    moveq   #3,d6               ; plane 3: 2z - y >= 0
    bsr.w   sh_clip_plane
    cmpi.w  #2,d7
    blt.s   .clip_abort
    move.w  d7,d5
    lea     clip_buf_a,a2
    lea     clip_buf_b,a3
    moveq   #4,d6               ; plane 4: 2z + y >= 0
    bsr.w   sh_clip_plane
    cmpi.w  #2,d7
    bge.s   .clip_ok
.clip_abort:
    move.w  (sp)+,d6
    bra.w   clip_done_global
.clip_ok:
    move.w  (sp)+,d6            ; restore face color

    ; 4. Project clip_buf_b (d7 verts) -> poly_scratch
    lea     clip_buf_b,a2
    lea     poly_scratch,a6
    move.w  d7,(a6)+
    move.w  d7,d4
    subq.w  #1,d4
.proj_loop:
    move.w  (a2)+,d0            ; x
    move.w  (a2)+,d1            ; y
    move.w  (a2)+,d2            ; z (>= Z_NEAR)
    ; sx = 159 - (x * 128) / z, guard |x| >= z * 16
    move.w  d2,d3
    lsl.w   #4,d3               ; z * 16
    move.w  d0,d5
    bpl.s   .xp
    neg.w   d5
.xp:
    cmp.w   d3,d5
    bcs.s   .x_div
    move.w  #-1889,d0
    tst.w   (a2)                ; dummy? check original sign of x via d0!
    tst.w   d0                  ; wait: restore sign from x!
    bra.s   .x_clamped_skip     ; handled cleanly below
.x_div:
    ext.l   d0
    asl.l   #7,d0
    divs.w  d2,d0
    neg.w   d0
    move.w  #319,d5
    sub.w   $623c8.l,d5
    add.w   d5,d0
    bra.s   .proj_y
.x_clamped_skip:
    ; Use 159 -/+ 2048
    move.w  -6(a2),d5
    bmi.s   .x_neg_clamp
    move.w  #-1889,d0
    bra.s   .proj_y
.x_neg_clamp:
    move.w  #2207,d0

.proj_y:
    ; sy = cy + (y * 128) / z, guard |y| >= z * 16
    move.w  d1,d5
    bpl.s   .yp
    neg.w   d5
.yp:
    cmp.w   d3,d5
    bcs.s   .y_div
    tst.w   d1
    bmi.s   .y_neg_clamp
    move.w  #2116,d1
    bra.s   .store_proj
.y_neg_clamp:
    move.w  #-1980,d1
    bra.s   .store_proj
.y_div:
    ext.l   d1
    asl.l   #7,d1
    divs.w  d2,d1
    add.w   $623ca.l,d1
.store_proj:
    move.w  d0,(a6)+
    move.w  d1,(a6)+
    dbra    d4,.proj_loop

    ; 5. Backface cull (ble.s) and draw
    btst    #6,cur_face_flags   ; double-sided?
    bne.s   .clip_cull_ok
    lea     poly_scratch+2,a6
    move.w  (a6),d0
    move.w  2(a6),d1
    move.w  4(a6),d2
    sub.w   d0,d2
    move.w  6(a6),d3
    sub.w   d1,d3
    move.w  8(a6),d4
    sub.w   d0,d4
    move.w  10(a6),d5
    sub.w   d1,d5
    muls.w  d5,d2
    muls.w  d4,d3
    sub.l   d3,d2
    ble.s   clip_done_global
.clip_cull_ok:

    lea     poly_scratch,a0
    move.w  d6,d0
    bsr.w   draw_poly_4bp
clip_done_global:
    rts

; Helper: decode float at (a3, d0.w) scaled by max_exp (d3.w) -> d1.w
dec_comp_global:
    move.w  (a3,d0.w),d1        ; exp
    cmpi.w  #-16,d1
    ble.s   .dc_zero
    move.w  d3,d2
    sub.w   d1,d2
    addq.w  #1,d2               ; rshift = max_exp - exp + 1 (8x finer precision)
    cmpi.w  #15,d2
    bgt.s   .dc_zero
    move.w  2(a3,d0.w),d1       ; mant
    asr.w   d2,d1
    rts
.dc_zero:
    moveq   #0,d1
    rts

; Helper: emit intersection I = P_in + (P_out - P_in) * (d2 / d3) to (a3)+
;   a6 = P_in, a0 = P_out, d2 = num, d3 = dz, d7 incremented
emit_isect_global:
    move.w  (a0),d0
    sub.w   (a6),d0             ; dx
    muls.w  d2,d0
    divs.w  d3,d0
    add.w   (a6),d0
    move.w  d0,(a3)+
    move.w  2(a0),d0
    sub.w   2(a6),d0            ; dy
    muls.w  d2,d0
    divs.w  d3,d0
    add.w   2(a6),d0
    move.w  d0,(a3)+
    move.w  4(a0),d0
    sub.w   4(a6),d0            ; dz
    muls.w  d2,d0
    divs.w  d3,d0
    add.w   4(a6),d0
    move.w  d0,(a3)+
    addq.w  #1,d7
    rts

; Helper: Sutherland-Hodgman clip in_buf(a2, d5.w verts) -> out_buf(a3, d7.w verts)
;   against plane d6.w (0..4). Preserves d5, d6.
sh_clip_plane:
    moveq   #0,d7
    move.w  d5,d4
    subq.w  #1,d4
    movea.l a2,a4
.scp_loop:
    lea     6(a4),a5
    tst.w   d4
    bne.s   .scp_b
    movea.l a2,a5
.scp_b:
    bsr.s   plane_dist_a4
    move.w  d0,d2               ; d2 = dist(A)
    exg     a4,a5
    bsr.s   plane_dist_a4
    exg     a4,a5
    move.w  d0,d1               ; d1 = dist(B)

    tst.w   d2
    bmi.s   .scp_a_out
    ; A inside: emit A
    move.w  (a4),(a3)+
    move.w  2(a4),(a3)+
    move.w  4(a4),(a3)+
    addq.w  #1,d7
    tst.w   d1
    bpl.s   .scp_next
    ; A inside, B outside
    move.w  d2,d3
    sub.w   d1,d3               ; denom = dist(A) - dist(B) (> 0)
    movea.l a4,a6
    movea.l a5,a0
    bsr.w   emit_isect_global
    bra.s   .scp_next
.scp_a_out:
    tst.w   d1
    bmi.s   .scp_next
    ; A outside, B inside
    move.w  d1,d3
    sub.w   d2,d3               ; denom = dist(B) - dist(A) (> 0)
    move.w  d1,d2               ; num = dist(B)
    movea.l a5,a6
    movea.l a4,a0
    bsr.w   emit_isect_global
.scp_next:
    addq.l  #6,a4
    dbra    d4,.scp_loop
    rts

; Signed distance of point (a4) to plane d6.w (0..4) -> d0.w
plane_dist_a4:
    move.w  4(a4),d0            ; z
    tst.w   d6
    bne.s   .pd_1
    sub.w   #Z_NEAR,d0
    rts
.pd_1:
    add.w   d0,d0               ; 2z
    cmpi.w  #1,d6
    bne.s   .pd_2
    sub.w   (a4),d0             ; 2z - x
    rts
.pd_2:
    cmpi.w  #2,d6
    bne.s   .pd_3
    add.w   (a4),d0             ; 2z + x
    rts
.pd_3:
    cmpi.w  #3,d6
    bne.s   .pd_4
    sub.w   2(a4),d0            ; 2z - y
    rts
.pd_4:
    add.w   2(a4),d0            ; 2z + y
    rts

; ---------------------------------------------------------------------------
; draw_road_dashes: draw 2 coplanar 3D white stripe quads along road quad
;   In: a0 = pointer to 4 vertex index bytes [a1, b1, b2, a2], a1 = screen
; ---------------------------------------------------------------------------
draw_road_dashes:
    move.w  poly_ymax,d0
    sub.w   poly_ymin,d0
    cmpi.w  #6,d0
    blt.w   .dr_done            ; skip dashes unless road is > 5px tall on screen

    ; 1. Find max_exp across the 4 vertices
    move.w  #-32,d3
    movea.l a0,a2
    moveq   #3,d4
.dr_exp:
    moveq   #0,d0
    move.b  (a2)+,d0
    lsl.w   #2,d0
    lea     $6110e,a3
    move.w  (a3,d0.w),d1
    cmp.w   d3,d1
    ble.s   .dr_e1
    move.w  d1,d3
.dr_e1:
    lea     $6120e,a3
    move.w  (a3,d0.w),d1
    cmp.w   d3,d1
    ble.s   .dr_e2
    move.w  d1,d3
.dr_e2:
    lea     $6130e,a3
    move.w  (a3,d0.w),d1
    cmp.w   d3,d1
    ble.s   .dr_e3
    move.w  d1,d3
.dr_e3:
    dbra    d4,.dr_exp

    cmpi.w  #-15,d3
    blt.w   .dr_done

    ; 2. Decode 4 vertices into road_pts (4 * 3 words)
    movea.l a0,a2
    lea     road_pts,a4
    moveq   #3,d4
.dr_dec:
    moveq   #0,d0
    move.b  (a2)+,d0
    lsl.w   #2,d0
    lea     $6110e,a3
    bsr.w   dec_comp_global
    move.w  d1,(a4)+
    lea     $6120e,a3
    bsr.w   dec_comp_global
    move.w  d1,(a4)+
    lea     $6130e,a3
    bsr.w   dec_comp_global
    move.w  d1,(a4)+
    dbra    d4,.dr_dec

    ; 3. Compute M0 = (v[0] + v[3]) / 2 and M1 = (v[1] + v[2]) / 2
    lea     road_pts,a4
    move.w  (a4),d0             ; M0x = (v0x + v3x)/2
    add.w   18(a4),d0
    asr.w   #1,d0
    move.w  2(a4),d1            ; M0y
    add.w   20(a4),d1
    asr.w   #1,d1
    move.w  4(a4),d2            ; M0z
    add.w   22(a4),d2
    asr.w   #1,d2

    move.w  6(a4),d3            ; dX = M1x - M0x
    add.w   12(a4),d3
    asr.w   #1,d3
    sub.w   d0,d3
    move.w  8(a4),d4            ; dY = M1y - M0y
    add.w   14(a4),d4
    asr.w   #1,d4
    sub.w   d1,d4
    move.w  10(a4),d5           ; dZ = M1z - M0z
    add.w   16(a4),d5
    asr.w   #1,d5
    sub.w   d2,d5

    ; 3D width check: skip dashes if road width on screen < ~6px (w_sum * 21 < z_min)
    move.w  d2,d7               ; M0z
    move.w  d2,d6
    add.w   d5,d6               ; M1z = M0z + dZ
    cmp.w   d7,d6
    bge.s   .dr_zmin_ok
    move.w  d6,d7
.dr_zmin_ok:
    cmpi.w  #1,d7
    bge.s   .dr_zpos
    moveq   #1,d7
.dr_zpos:
    move.w  d2,-(sp)
    move.w  18(a4),d6
    sub.w   (a4),d6
    bpl.s   .dr_wx
    neg.w   d6
.dr_wx:
    move.w  20(a4),d2
    sub.w   2(a4),d2
    bpl.s   .dr_wy
    neg.w   d2
.dr_wy:
    add.w   d2,d6
    move.w  22(a4),d2
    sub.w   4(a4),d2
    bpl.s   .dr_wz
    neg.w   d2
.dr_wz:
    add.w   d2,d6
    move.w  (sp)+,d2
    mulu.w  #21,d6
    ext.l   d7
    cmp.l   d7,d6
    bcs.w   .dr_done

    ; Half-width vector hw = (v[3] - v[0]) >> 4 -> dash_hw[0..2]
    lea     dash_hw,a2
    move.w  18(a4),d6
    sub.w   (a4),d6
    asr.w   #4,d6
    move.w  d6,(a2)+
    move.w  20(a4),d6
    sub.w   2(a4),d6
    asr.w   #4,d6
    move.w  d6,(a2)+
    move.w  22(a4),d6
    sub.w   4(a4),d6
    asr.w   #4,d6
    move.w  d6,(a2)

    ; Draw 2 coplanar stripe quads (50% length): t = 3/16..5/16 and 11/16..13/16
    moveq   #3,d6
    moveq   #5,d7
    bsr.s   .draw_dash_quad
    moveq   #11,d6
    moveq   #13,d7
.draw_dash_quad:
    movem.l d0-d5/a1,-(sp)
    lea     dash_hw,a2
    lea     clip_buf_a,a4
    lea     road_pts,a3
    move.w  14(sp),d4           ; dX
    muls.w  d6,d4
    asr.l   #4,d4
    add.w   d0,d4
    move.w  d4,(a3)+            ; Px
    move.w  18(sp),d4           ; dY
    muls.w  d6,d4
    asr.l   #4,d4
    add.w   d1,d4
    move.w  d4,(a3)+            ; Py
    move.w  22(sp),d4           ; dZ
    muls.w  d6,d4
    asr.l   #4,d4
    add.w   d2,d4
    move.w  d4,(a3)+            ; Pz

    move.w  14(sp),d4           ; dX
    muls.w  d7,d4
    asr.l   #4,d4
    add.w   d0,d4
    move.w  d4,(a3)+            ; Qx
    move.w  18(sp),d4           ; dY
    muls.w  d7,d4
    asr.l   #4,d4
    add.w   d1,d4
    move.w  d4,(a3)+            ; Qy
    move.w  22(sp),d4           ; dZ
    muls.w  d7,d4
    asr.l   #4,d4
    add.w   d2,d4
    move.w  d4,(a3)             ; Qz

    ; Build 4 coplanar corners in clip_buf_a: C0=P-hw, C1=Q-hw, C2=Q+hw, C3=P+hw
    lea     road_pts,a3
    ; C0 = P - hw
    move.w  (a3),d0
    sub.w   (a2),d0
    move.w  d0,(a4)+
    move.w  2(a3),d0
    sub.w   2(a2),d0
    move.w  d0,(a4)+
    move.w  4(a3),d0
    sub.w   4(a2),d0
    move.w  d0,(a4)+
    ; C1 = Q - hw
    move.w  6(a3),d0
    sub.w   (a2),d0
    move.w  d0,(a4)+
    move.w  8(a3),d0
    sub.w   2(a2),d0
    move.w  d0,(a4)+
    move.w  10(a3),d0
    sub.w   4(a2),d0
    move.w  d0,(a4)+
    ; C2 = Q + hw
    move.w  6(a3),d0
    add.w   (a2),d0
    move.w  d0,(a4)+
    move.w  8(a3),d0
    add.w   2(a2),d0
    move.w  d0,(a4)+
    move.w  10(a3),d0
    add.w   4(a2),d0
    move.w  d0,(a4)+
    ; C3 = P + hw
    move.w  (a3),d0
    add.w   (a2),d0
    move.w  d0,(a4)+
    move.w  2(a3),d0
    add.w   2(a2),d0
    move.w  d0,(a4)+
    move.w  4(a3),d0
    add.w   4(a2),d0
    move.w  d0,(a4)+

    move.b  cur_face_flags,-(sp)
    move.b  #$40,cur_face_flags ; double-sided white quad
    moveq   #4,d5
    moveq   #8,d6
    bsr.w   clip_buf_a_and_draw
    move.b  (sp)+,cur_face_flags
    movem.l (sp)+,d0-d5/a1
.dr_done:
    rts

; ---------------------------------------------------------------------------
; draw_poly_4bp(a0=poly_ptr, d0.w=color 0..15, a1=screen_base)
;   poly_ptr: dc.w n_verts, followed by n_verts * (x.w, y.w)
;   Clips Y to [0..135], X to [0..319].
; ---------------------------------------------------------------------------
draw_poly_4bp:
    movem.l d0-d7/a0-a6,-(sp)
    move.w  #136,poly_ymin
    clr.w   poly_ymax
    move.w  d0,poly_color
    move.l  a1,poly_screen
    move.w  (a0)+,d7            ; n_verts
    cmpi.w  #2,d7
    blt.w   .poly_exit

    ; Find ymin / ymax across all vertices
    movea.l a0,a2
    move.w  d7,d6
    subq.w  #1,d6
    move.w  #32767,d4           ; ymin
    move.w  #-32768,d5          ; ymax
.minmax_loop:
    addq.l  #2,a2               ; skip x
    move.w  (a2)+,d0            ; y
    cmp.w   d4,d0
    bge.s   .not_min
    move.w  d0,d4
.not_min:
    cmp.w   d5,d0
    ble.s   .not_max
    move.w  d0,d5
.not_max:
    dbra    d6,.minmax_loop

    ; Clamp [ymin, ymax] to [0, 135]
    tst.w   d4
    bge.s   .ymin_ok
    moveq   #0,d4
.ymin_ok:
    cmpi.w  #135,d5
    ble.s   .ymax_ok
    move.w  #135,d5
.ymax_ok:
    cmp.w   d4,d5
    blt.w   .poly_exit

    ; Initialize xmin_tbl[ymin..ymax] = 32767, xmax_tbl[ymin..ymax] = -32768
    move.w  d5,d6
    sub.w   d4,d6               ; count - 1
    move.w  d4,d0
    add.w   d0,d0
    lea     xmin_tbl,a2
    adda.w  d0,a2
    lea     xmax_tbl,a3
    adda.w  d0,a3
    move.w  #32767,d0
    move.w  #-32768,d1
.init_tbl:
    move.w  d0,(a2)+
    move.w  d1,(a3)+
    dbra    d6,.init_tbl

    ; Walk edges: v[i] -> v[i+1] (last wraps to v[0])
    move.w  d4,poly_ymin
    move.w  d5,poly_ymax
    movea.l a0,a4               ; a4 = v[0]
    move.w  d7,d6
    subq.w  #1,d6               ; edge counter

.edge_loop:
    move.w  (a0)+,d0            ; x0
    move.w  (a0)+,d1            ; y0
    tst.w   d6
    beq.s   .wrap_v0
    move.w  (a0),d2             ; x1
    move.w  2(a0),d3            ; y1
    bra.s   .have_edge
.wrap_v0:
    move.w  (a4),d2
    move.w  2(a4),d3

.have_edge:
    cmp.w   d1,d3
    beq.w   .horiz_edge
    bgt.s   .y_ordered
    exg     d0,d2
    exg     d1,d3
.y_ordered:
    ; Skip edge if completely outside [0..135]
    tst.w   d3
    bmi.w   .next_edge
    cmpi.w  #135,d1
    bgt.w   .next_edge

    ; Compute dx = x1 - x0, dy = y1 - y0 (> 0)
    move.w  d2,d4
    sub.w   d0,d4               ; dx
    move.w  d3,d5
    sub.w   d1,d5               ; dy (> 0)

    ; step_fp (16.16) in d4
    cmpi.w  #1,d5
    bne.s   .not_dy1
    swap    d4
    clr.w   d4
    bra.s   .have_step
.not_dy1:
    cmpi.w  #255,d5
    bgt.s   .big_dy
    lea     recip_tbl(pc),a2
    move.w  d5,d7
    add.w   d7,d7
    muls.w  (a2,d7.w),d4        ; d4 = dx * (32768 / dy)
    add.l   d4,d4               ; *2 -> 16.16 step
    bra.s   .have_step
.big_dy:
    ; Fallback for dy > 255: (dx << 16) / dy via 32-bit shift-approx
    ext.l   d4
    asl.l   #8,d4
    divs.w  d5,d4
    ext.l   d4
    asl.l   #8,d4

.have_step:
    ; x_fp = (x0 << 16) + $8000
    swap    d0
    move.w  #$8000,d0

    ; Fast-forward if y0 < 0
    tst.w   d1
    bge.s   .y_start_ok
    neg.w   d1                  ; -y0
    ; x_fp += (-y0) * step_fp (loop since rare)
    subq.w  #1,d1
.ff_loop:
    add.l   d4,d0
    dbra    d1,.ff_loop
    moveq   #0,d1
.y_start_ok:
    cmpi.w  #135,d3
    ble.s   .y_end_ok
    move.w  #135,d3
.y_end_ok:
    sub.w   d1,d3               ; span count (y_end - y_start)
    bmi.s   .next_edge

    move.w  d1,d7
    add.w   d7,d7
    lea     xmin_tbl,a2
    adda.w  d7,a2
    lea     xmax_tbl,a3
    adda.w  d7,a3

.walk_y:
    move.l  d0,d7
    swap    d7                  ; integer x
    cmp.w   (a2),d7
    bge.s   .not_xmin
    move.w  d7,(a2)
.not_xmin:
    cmp.w   (a3),d7
    ble.s   .not_xmax
    move.w  d7,(a3)
.not_xmax:
    addq.l  #2,a2
    addq.l  #2,a3
    add.l   d4,d0
    dbra    d3,.walk_y
    bra.s   .next_edge

.horiz_edge:
    tst.w   d1
    bmi.s   .next_edge
    cmpi.w  #135,d1
    bgt.s   .next_edge
    cmp.w   d0,d2
    bge.s   .h_ord
    exg     d0,d2
.h_ord:
    move.w  d1,d7
    add.w   d7,d7
    lea     xmin_tbl,a2
    cmp.w   (a2,d7.w),d0
    bge.s   .h_not_min
    move.w  d0,(a2,d7.w)
.h_not_min:
    lea     xmax_tbl,a3
    cmp.w   (a3,d7.w),d2
    ble.s   .next_edge
    move.w  d2,(a3,d7.w)

.next_edge:
    dbra    d6,.edge_loop

    ; Rasterize spans from poly_ymin..poly_ymax
    move.w  poly_ymin,d4
    move.w  poly_ymax,d5
    sub.w   d4,d5               ; count - 1
    move.w  d4,d7
    add.w   d7,d7
    lea     xmin_tbl,a2
    adda.w  d7,a2
    lea     xmax_tbl,a3
    adda.w  d7,a3
    move.w  poly_color,d3
    movea.l poly_screen,a1

.span_loop:
    move.w  (a2)+,d0            ; x0
    move.w  (a3)+,d1            ; x1
    tst.w   d0
    bge.s   .x0_ok
    moveq   #0,d0
.x0_ok:
    cmpi.w  #319,d1
    ble.s   .x1_ok
    move.w  #319,d1
.x1_ok:
    cmp.w   d0,d1
    blt.s   .skip_span
    move.w  d4,d2               ; y
    bsr.s   fill_span_4bp
.skip_span:
    addq.w  #1,d4
    dbra    d5,.span_loop

.poly_exit:
    movem.l (sp)+,d0-d7/a0-a6
    rts

; ---------------------------------------------------------------------------
; fill_span_4bp(d0.w=x0, d1.w=x1, d2.w=y, d3.w=color, a1=screen_base)
;   Preserves d4, d5, a1, a2, a3. Clobbers d0-d2, d6-d7, a0, a4-a6.
; ---------------------------------------------------------------------------
fill_span_4bp:
    movem.l d4-d5,-(sp)
    ; a5 = color_planes_tbl + (color & 15)*8
    move.w  d3,d6
    andi.w  #15,d6
    lsl.w   #3,d6
    lea     color_planes_tbl(pc),a5
    adda.w  d6,a5

    ; a0 = screen_base + y*160 + (x0>>4)*8
    lea     y_off_tbl(pc),a0
    add.w   d2,d2
    move.w  (a0,d2.w),d2
    movea.l a1,a0
    adda.w  d2,a0

    move.w  d0,d6
    lsr.w   #4,d6               ; w0 = x0 >> 4
    move.w  d1,d7
    lsr.w   #4,d7               ; w1 = x1 >> 4
    move.w  d6,d2
    lsl.w   #3,d2
    adda.w  d2,a0               ; dst word group

    andi.w  #15,d0
    add.w   d0,d0
    lea     left_mask_tbl(pc),a4
    move.w  (a4,d0.w),d4        ; lmask

    andi.w  #15,d1
    add.w   d1,d1
    lea     right_mask_tbl(pc),a4
    move.w  (a4,d1.w),d5        ; rmask

    cmp.w   d6,d7
    bne.s   .multi_word

    ; Single 16-pixel word group: mask = lmask & rmask
    and.w   d5,d4
    move.w  d4,d5
    not.w   d5                  ; ~mask
    moveq   #3,d2
.sw_plane:
    move.w  (a0),d0
    and.w   d5,d0
    move.w  (a5)+,d1
    and.w   d4,d1
    or.w    d1,d0
    move.w  d0,(a0)+
    dbra    d2,.sw_plane
    movem.l (sp)+,d4-d5
    rts

.multi_word:
    sub.w   d6,d7
    subq.w  #1,d7               ; d7 = n_mid = w1 - w0 - 1 (>= 0)

    ; Left partial word (d4 = lmask)
    move.w  d4,d2
    not.w   d2                  ; ~lmask
    movea.l a5,a4
    moveq   #3,d0
.lw_plane:
    move.w  (a0),d1
    and.w   d2,d1
    move.w  (a4)+,d6
    and.w   d4,d6
    or.w    d6,d1
    move.w  d1,(a0)+
    dbra    d0,.lw_plane

    ; Middle full 16-pixel word groups (d7 = n_mid, 0..19) — Damocles-style unrolled jump table
    tst.w   d7
    ble.s   .right_word
    move.l  (a5),d0             ; planes 0 & 1
    move.l  4(a5),d1            ; planes 2 & 3
    neg.w   d7
    add.w   d7,d7
    add.w   d7,d7               ; -4 * n_mid
    jmp     .mw_end(pc,d7.w)
    rept    20
    move.l  d0,(a0)+
    move.l  d1,(a0)+
    endr
.mw_end:

.right_word:
    ; Right partial word (d5 = rmask)
    move.w  d5,d2
    not.w   d2                  ; ~rmask
    movea.l a5,a4
    moveq   #3,d0
.rw_plane:
    move.w  (a0),d1
    and.w   d2,d1
    move.w  (a4)+,d6
    and.w   d5,d6
    or.w    d6,d1
    move.w  d1,(a0)+
    dbra    d0,.rw_plane

    movem.l (sp)+,d4-d5
    rts

; ---------------------------------------------------------------------------
; Palettes & lookup tables
; ---------------------------------------------------------------------------
    even
vp_pal:
    ; 16-colour flat-shaded viewport palette (indices 8..11 overwritten by $623f2)
    dc.w    $0000,$0222,$0653,$0432   ; 0:black, 1:asphalt grey, 2:lit tan, 3:mid tan
    dc.w    $0321,$0567,$0346,$0235   ; 4:dark tan, 5:lit steel, 6:mid steel, 7:dark steel
    dc.w    $0777,$0357,$0040,$0000   ; 8:white, 9:sky, 10:ground, 11:black (dynamic)
    dc.w    $0621,$0410,$0740,$0151   ; 12:lit red-brown, 13:dark red-brown, 14:orange, 15:bright green

color_planes_tbl:
    dc.w    $0000,$0000,$0000,$0000   ; 0
    dc.w    $ffff,$0000,$0000,$0000   ; 1
    dc.w    $0000,$ffff,$0000,$0000   ; 2
    dc.w    $ffff,$ffff,$0000,$0000   ; 3
    dc.w    $0000,$0000,$ffff,$0000   ; 4
    dc.w    $ffff,$0000,$ffff,$0000   ; 5
    dc.w    $0000,$ffff,$ffff,$0000   ; 6
    dc.w    $ffff,$ffff,$ffff,$0000   ; 7
    dc.w    $0000,$0000,$0000,$ffff   ; 8
    dc.w    $ffff,$0000,$0000,$ffff   ; 9
    dc.w    $0000,$ffff,$0000,$ffff   ; 10
    dc.w    $ffff,$ffff,$0000,$ffff   ; 11
    dc.w    $0000,$0000,$ffff,$ffff   ; 12
    dc.w    $ffff,$0000,$ffff,$ffff   ; 13
    dc.w    $0000,$ffff,$ffff,$ffff   ; 14
    dc.w    $ffff,$ffff,$ffff,$ffff   ; 15

left_mask_tbl:
    dc.w    $ffff,$7fff,$3fff,$1fff,$0fff,$07ff,$03ff,$01ff
    dc.w    $00ff,$007f,$003f,$001f,$000f,$0007,$0003,$0001

right_mask_tbl:
    dc.w    $8000,$c000,$e000,$f000,$f800,$fc00,$fe00,$ff00
    dc.w    $ff80,$ffc0,$ffe0,$fff0,$fff8,$fffc,$fffe,$ffff

y_off_tbl:
    rept    136
    dc.w    REPTN*160
    endr

recip_tbl:
    dc.w    0, 32767
    rept    254
    dc.w    32768/(REPTN+2)
    endr

; Test polygons (angled building with front wall, side wall, and roof)
test_poly_1:
    dc.w    4
    dc.w    110,60, 175,55, 175,110, 110,115
test_poly_2:
    dc.w    4
    dc.w    175,55, 215,68, 215,102, 175,110
test_poly_3:
    dc.w    4
    dc.w    110,60, 150,45, 215,68, 175,55

; ---------------------------------------------------------------------------
; Hooks: Save/Load 36-byte visited-map footer ($45152, $45282)
;   Original: move.w $450d8.l,-(sp) ; move.w #$3e,-(sp) ; trap #1 ; addq.l #4,sp (14 bytes)
; ---------------------------------------------------------------------------
hook_load_map:
    movem.l d1-d2/a0-a2,-(sp)
    pea     map_io_buf(pc)
    move.l  #36,-(sp)
    move.w  $450d8.l,-(sp)
    move.w  #$3f,-(sp)          ; Fread
    trap    #1
    adda.l  #12,sp
    cmpi.l  #36,d0
    bne.s   .hl_clear
    cmpi.l  #$4d415031,map_io_buf ; "MAP1"
    bne.s   .hl_clear
    lea     map_io_buf+4(pc),a0
    lea     visited_map(pc),a1
    moveq   #7,d1
.hl_copy:
    move.l  (a0)+,(a1)+
    dbra    d1,.hl_copy
    bra.s   .hl_close
.hl_clear:
    lea     visited_map(pc),a1
    moveq   #7,d1
.hl_clr_lp:
    clr.l   (a1)+
    dbra    d1,.hl_clr_lp
.hl_close:
    movem.l (sp)+,d1-d2/a0-a2
    move.w  $450d8.l,-(sp)
    move.w  #$3e,-(sp)          ; Fclose
    trap    #1
    addq.l  #4,sp
    tst.l   d0
    rts

hook_save_map:
    movem.l d1-d2/a0-a2,-(sp)
    lea     map_io_buf(pc),a1
    move.l  #$4d415031,(a1)+    ; "MAP1"
    lea     visited_map(pc),a0
    moveq   #7,d1
.hs_copy:
    move.l  (a0)+,(a1)+
    dbra    d1,.hs_copy
    pea     map_io_buf(pc)
    move.l  #36,-(sp)
    move.w  $450d8.l,-(sp)
    move.w  #$40,-(sp)          ; Fwrite
    trap    #1
    adda.l  #12,sp
    movem.l (sp)+,d1-d2/a0-a2
    move.w  $450d8.l,-(sp)
    move.w  #$3e,-(sp)          ; Fclose
    trap    #1
    addq.l  #4,sp
    tst.l   d0
    rts

; ---------------------------------------------------------------------------
; Shared Overlay Begin / Clear / Wait-Close / End Helpers
; ---------------------------------------------------------------------------
overlay_begin:
    move.b  #1,map_active
    move.l  $62340.l,d0
    eori.l  #$10000,d0
    move.l  d0,map_screen
    movea.l d0,a0
    lea     map_save_buf,a1
    move.w  #(136*40)-1,d0
.ov_save_lp:
    move.l  (a0)+,(a1)+
    dbra    d0,.ov_save_lp
    rts

overlay_cls:
    movea.l map_screen(pc),a0
    move.w  #(136*40)-1,d0
    moveq   #0,d1
.ov_cls_lp:
    move.l  d1,(a0)+
    dbra    d0,.ov_cls_lp
    rts

overlay_end:
    lea     map_save_buf,a0
    movea.l map_screen(pc),a1
    move.w  #(136*40)-1,d0
.ov_rest_lp:
    move.l  (a0)+,(a1)+
    dbra    d0,.ov_rest_lp
    clr.b   map_active
    tst.b   flat_mode
    bne.s   .ov_ret
    move.b  #1,wf_pal_restore
.ov_ret:
    rts

; Draw unified tab bar "[M]MAP  [I]INV  [H]LOG" at (d0.w, 4)
ovl_draw_tabs:
    movem.l d0-d5/a0,-(sp)
    move.w  d0,d5               ; base_x

    ; Tab 0: [M]MAP (36px wide)
    moveq   #6,d4
    tst.b   ovl_tab
    bne.s   .odt_t0
    moveq   #14,d4
.odt_t0:
    lea     str_tab_map(pc),a0
    move.w  d5,d0
    moveq   #4,d1
    bsr.w   map_draw_str
    tst.b   ovl_tab
    bne.s   .odt_t1_c
    move.w  d5,d0
    moveq   #12,d1
    moveq   #36,d2
    moveq   #1,d3
    moveq   #14,d4
    bsr.w   map_fill_rect

.odt_t1_c:
    ; Tab 1: [I]INV at base_x + 42
    moveq   #6,d4
    cmpi.b  #1,ovl_tab
    bne.s   .odt_t1
    moveq   #14,d4
.odt_t1:
    lea     str_tab_inv(pc),a0
    move.w  d5,d0
    addi.w  #42,d0
    moveq   #4,d1
    bsr.w   map_draw_str
    cmpi.b  #1,ovl_tab
    bne.s   .odt_t2_c
    move.w  d5,d0
    addi.w  #42,d0
    moveq   #12,d1
    moveq   #36,d2
    moveq   #1,d3
    moveq   #14,d4
    bsr.w   map_fill_rect

.odt_t2_c:
    ; Tab 2: [H]LOG at base_x + 84
    moveq   #6,d4
    cmpi.b  #2,ovl_tab
    bne.s   .odt_t2
    moveq   #14,d4
.odt_t2:
    lea     str_tab_log(pc),a0
    move.w  d5,d0
    addi.w  #84,d0
    moveq   #4,d1
    bsr.w   map_draw_str
    cmpi.b  #2,ovl_tab
    bne.s   .odt_t3_c
    move.w  d5,d0
    addi.w  #84,d0
    moveq   #12,d1
    moveq   #36,d2
    moveq   #1,d3
    moveq   #14,d4
    bsr.w   map_fill_rect

.odt_t3_c:
    ; Tab 3: [?]KEY at base_x + 126
    moveq   #6,d4
    cmpi.b  #3,ovl_tab
    bne.s   .odt_t3
    moveq   #14,d4
.odt_t3:
    lea     str_tab_key(pc),a0
    move.w  d5,d0
    addi.w  #126,d0
    moveq   #4,d1
    bsr.w   map_draw_str
    cmpi.b  #3,ovl_tab
    bne.s   .odt_done
    move.w  d5,d0
    addi.w  #126,d0
    moveq   #12,d1
    moveq   #36,d2
    moveq   #1,d3
    moveq   #14,d4
    bsr.w   map_fill_rect
.odt_done:
    movem.l (sp)+,d0-d5/a0
    rts

; Draw 4-way heading (HDG: N/E/S/W) at (d0.w, d1.w)
map_draw_hdg:
    movem.l d0-d4/a0,-(sp)
    move.w  d0,d3
    lea     str_hdg(pc),a0
    moveq   #8,d4
    bsr.w   map_draw_str
    move.w  $6234c.l,d2
    addi.w  #$80,d2
    lsr.w   #8,d2
    andi.w  #3,d2
    lea     hdg_chars(pc),a0
    move.b  (a0,d2.w),dec_buf
    clr.b   dec_buf+1
    move.w  d3,d0
    addi.w  #24,d0
    lea     dec_buf(pc),a0
    moveq   #14,d4
    bsr.w   map_draw_str
    movem.l (sp)+,d0-d4/a0
    rts

; Draw E4/S4 string at a0 (control bytes skipped, uppercased, max 48 chars)
map_draw_e4_str:
    movem.l d2-d3/a0-a1,-(sp)
    lea     e4_str_buf(pc),a1
    moveq   #47,d2
    moveq   #0,d3               ; seen non-space flag
.e4_lp:
    move.b  (a0)+,d5
    beq.s   .e4_end
    cmpi.b  #$ff,d5
    beq.s   .e4_end
    cmpi.b  #$20,d5
    blo.s   .e4_lp
    cmpi.b  #$7e,d5
    bhi.s   .e4_lp
.e4_chk_sp:
    cmpi.b  #' ',d5
    bne.s   .e4_nonsp
    tst.w   d3
    beq.s   .e4_lp
    bra.s   .e4_store
.e4_nonsp:
    moveq   #1,d3
    cmpi.b  #'a',d5
    blo.s   .e4_store
    cmpi.b  #'z',d5
    bhi.s   .e4_store
    subi.b  #$20,d5
.e4_store:
    move.b  d5,(a1)+
    dbra    d2,.e4_lp
.e4_end:
    clr.b   (a1)
    lea     e4_str_buf(pc),a0
    bsr.w   map_draw_str
    movem.l (sp)+,d2-d3/a0-a1
    rts

; ---------------------------------------------------------------------------
; Inventory Tab Renderer (called from run_tabbed_overlay when ovl_tab == 1)
; ---------------------------------------------------------------------------
draw_inv_tab:
    moveq   #12,d0
    bsr.w   ovl_draw_tabs

    lea     str_on_foot(pc),a0
    moveq   #14,d4
    tst.w   $623fe.l
    bmi.s   .inv_mode
    lea     str_in_craft(pc),a0
    moveq   #9,d4
.inv_mode:
    move.w  #236,d0
    moveq   #4,d1
    bsr.w   map_draw_str

    ; Divider line under tab bar
    moveq   #12,d0
    moveq   #15,d1
    move.w  #296,d2
    moveq   #1,d3
    moveq   #6,d4
    bsr.w   map_fill_rect

    move.w  $62484.l,d7         ; carried count (0..10)
    ble.s   .inv_empty
    cmpi.w  #10,d7
    ble.s   .inv_cnt_ok
    moveq   #10,d7
.inv_cnt_ok:
    moveq   #0,d0
    move.b  inv_sel(pc),d0
    cmp.w   d7,d0
    blo.s   .inv_sel_ok
    clr.b   inv_sel
.inv_sel_ok:
    moveq   #0,d6               ; i = 0..count-1 (row 0 = top of stack count-1)
    moveq   #22,d1              ; y
.inv_lp:
    moveq   #8,d4
    tst.w   d6
    bne.s   .inv_chk_sel
    moveq   #5,d4               ; top-of-stack item (dropped next by D)
.inv_chk_sel:
    cmp.b   inv_sel(pc),d6
    bne.s   .inv_not_top
    moveq   #12,d0
    lea     str_top_gt(pc),a0
    moveq   #14,d4
    bsr.w   map_draw_str
.inv_not_top:
    move.w  d6,d2
    addq.w  #1,d2
    moveq   #20,d0
    bsr.w   map_draw_dec2

    lea     $62cf5,a0
    move.w  d7,d3
    subq.w  #1,d3
    sub.w   d6,d3               ; stack index = count - 1 - d6
    moveq   #0,d2
    move.b  (a0,d3.w),d2        ; item ID
    lsl.w   #1,d2
    lea     $70000,a0
    move.w  (a0,d2.w),d2
    adda.w  d2,a0
    moveq   #38,d0
    bsr.w   map_draw_e4_str

    addi.w  #9,d1
    addq.w  #1,d6
    cmp.w   d7,d6
    blt.s   .inv_lp
    bra.s   .inv_hint

.inv_empty:
    lea     str_inv_empty(pc),a0
    moveq   #16,d0
    moveq   #30,d1
    moveq   #6,d4
    bsr.w   map_draw_str

.inv_hint:
    lea     str_inv_hint(pc),a0
    moveq   #12,d0
    moveq   #120,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    rts

; ---------------------------------------------------------------------------
; Benson Message Log Tab Renderer (called from run_tabbed_overlay when ovl_tab == 2)
; ---------------------------------------------------------------------------
draw_log_tab:
    moveq   #12,d0
    bsr.w   ovl_draw_tabs

    lea     str_log_short(pc),a0
    move.w  #236,d0
    moveq   #4,d1
    moveq   #5,d4
    bsr.w   map_draw_str

    ; Divider line under tab bar
    moveq   #12,d0
    moveq   #15,d1
    move.w  #296,d2
    moveq   #1,d3
    moveq   #6,d4
    bsr.w   map_fill_rect

    moveq   #0,d7
    move.b  benson_log_cnt(pc),d7
    beq.s   .log_empty
    moveq   #0,d6
    moveq   #22,d1
.log_lp:
    moveq   #8,d4
    tst.w   d6
    bne.s   .log_col_ok
    moveq   #14,d4
.log_col_ok:
    move.w  d6,d2
    add.w   d2,d2
    lea     benson_log(pc),a0
    move.w  (a0,d2.w),d2
    lea     $70000,a0
    adda.w  d2,a0
    moveq   #12,d0
    bsr.w   map_draw_e4_str
    addi.w  #11,d1
    addq.w  #1,d6
    cmp.w   d7,d6
    blt.s   .log_lp
    bra.s   .log_hint

.log_empty:
    lea     str_log_empty(pc),a0
    moveq   #16,d0
    moveq   #30,d1
    moveq   #6,d4
    bsr.w   map_draw_str

.log_hint:
    lea     str_log_hint(pc),a0
    moveq   #12,d0
    moveq   #120,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    rts

; ---------------------------------------------------------------------------
; Controls Tab Renderer (called from run_tabbed_overlay when ovl_tab == 3)
; ---------------------------------------------------------------------------
draw_keys_tab:
    moveq   #12,d0
    bsr.w   ovl_draw_tabs

    lea     str_key_title(pc),a0
    move.w  #190,d0
    moveq   #4,d1
    moveq   #14,d4
    bsr.w   map_draw_str

    moveq   #12,d0
    moveq   #15,d1
    move.w  #296,d2
    moveq   #1,d3
    moveq   #6,d4
    bsr.w   map_fill_rect

    lea     m1_key_lines(pc),a1
    moveq   #22,d1
.dkt_lp:
    movea.l (a1)+,a0
    cmpa.w  #0,a0
    beq.s   .dkt_hint
    moveq   #12,d0
    moveq   #8,d4
    bsr.w   map_draw_str
    addi.w  #12,d1
    bra.s   .dkt_lp
.dkt_hint:
    lea     str_log_hint(pc),a0
    moveq   #12,d0
    moveq   #120,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    rts
    rts

; ---------------------------------------------------------------------------
; Unified Tabbed Overlay (M = Map, I = Inventory, H = Benson Log)
; ---------------------------------------------------------------------------
run_tabbed_overlay:
    movem.l d0-d7/a0-a6,-(sp)
    bsr.w   overlay_begin

    ; Initialize surface cursor & underground selected room
    moveq   #0,d0
    move.b  $623a7.l,d0
    andi.w  #15,d0
    move.w  d0,map_cx
    moveq   #0,d0
    move.b  $623af.l,d0
    andi.w  #15,d0
    move.w  d0,map_cy
    move.w  $62452.l,d0
    andi.w  #255,d0
    move.w  d0,map_ug_sel_rid
    clr.b   inv_sel
    move.b  #8,joy_hold_cnt     ; debounce any direction held on open

.map_redraw:
    bsr.w   overlay_cls
    cmpi.b  #1,ovl_tab
    beq.s   .do_inv_tab
    cmpi.b  #2,ovl_tab
    beq.s   .do_log_tab
    cmpi.b  #3,ovl_tab
    beq.s   .do_key_tab
    bra.s   .do_map_tab
.do_inv_tab:
    bsr.w   draw_inv_tab
    bra.w   .map_key_wait
.do_log_tab:
    bsr.w   draw_log_tab
    bra.w   .map_key_wait
.do_key_tab:
    bsr.w   draw_keys_tab
    bra.w   .map_key_wait
.do_map_tab:

    ; Outer frame around 128x128 map area: (5,3) .. (134,132)
    moveq   #5,d0
    moveq   #3,d1
    move.w  #130,d2
    moveq   #1,d3
    moveq   #5,d4
    bsr.w   map_fill_rect
    moveq   #5,d0
    move.w  #132,d1
    move.w  #130,d2
    moveq   #1,d3
    moveq   #5,d4
    bsr.w   map_fill_rect
    moveq   #5,d0
    moveq   #3,d1
    moveq   #1,d2
    move.w  #130,d3
    moveq   #5,d4
    bsr.w   map_fill_rect
    move.w  #134,d0
    moveq   #3,d1
    moveq   #1,d2
    move.w  #130,d3
    moveq   #5,d4
    bsr.w   map_fill_rect

    tst.w   $623fc.l
    bne.w   .draw_ug_map

; --- Surface Map ---
    moveq   #0,d6               ; sy = 0..15
.sy_lp:
    moveq   #0,d5               ; sx = 0..15
.sx_lp:
    move.w  d6,d7
    lsl.w   #4,d7
    or.w    d5,d7               ; sid = (sy<<4)|sx

    move.w  d5,d0
    lsl.w   #3,d0
    addq.w  #6,d0               ; px = 6 + sx*8
    move.w  d6,d1
    lsl.w   #3,d1
    addq.w  #4,d1               ; py = 4 + sy*8

    ; Check visited bit
    move.w  d7,d2
    lsr.w   #3,d2
    move.w  d7,d3
    andi.w  #7,d3
    lea     visited_map(pc),a0
    btst    d3,(a0,d2.w)
    bne.s   .cell_vis

    ; Unvisited: subtle grey center pixel
    addq.w  #3,d0
    addq.w  #3,d1
    moveq   #1,d2
    moveq   #1,d3
    moveq   #1,d4
    bsr.w   map_fill_rect
    bra.w   .cell_markers

.cell_vis:
    ; Green terrain fill (8x8)
    movem.w d0-d1,-(sp)
    moveq   #8,d2
    moveq   #8,d3
    moveq   #10,d4
    bsr.w   map_fill_rect
    movem.w (sp),d0-d1

    movea.l surf_meta_base(pc),a0
    move.b  (a0,d7.w),d7

    btst    #0,d7               ; EW road?
    beq.s   .no_ew
    movem.w (sp),d0-d1
    addq.w  #3,d1
    moveq   #8,d2
    moveq   #2,d3
    moveq   #1,d4
    bsr.w   map_fill_rect
.no_ew:
    btst    #1,d7               ; NS road?
    beq.s   .no_ns
    movem.w (sp),d0-d1
    addq.w  #3,d0
    moveq   #2,d2
    moveq   #8,d3
    moveq   #1,d4
    bsr.w   map_fill_rect
.no_ns:
    btst    #2,d7               ; building?
    beq.s   .no_bld
    movem.w (sp),d0-d1
    addq.w  #2,d0
    addq.w  #2,d1
    moveq   #4,d2
    moveq   #4,d3
    moveq   #2,d4
    bsr.w   map_fill_rect
.no_bld:
    btst    #3,d7               ; landmark?
    beq.s   .no_lmk
    movem.w (sp),d0-d1
    addq.w  #2,d0
    addq.w  #2,d1
    moveq   #4,d2
    moveq   #4,d3
    moveq   #14,d4
    bsr.w   map_fill_rect
.no_lmk:
    movem.w (sp)+,d0-d1

.cell_markers:
    move.w  d5,d0
    lsl.w   #3,d0
    addq.w  #6,d0
    move.w  d6,d1
    lsl.w   #3,d1
    addq.w  #4,d1

    ; Discovered complex entrance? (sky-blue 2x2 pin)
    move.w  d6,d2
    lsl.w   #4,d2
    or.w    d5,d2
    move.w  d2,d3
    lsr.w   #3,d3
    andi.w  #7,d2
    lea     visited_complexes(pc),a0
    btst    d2,(a0,d3.w)
    beq.s   .no_comp_pin
    movem.w d0-d1,-(sp)
    addq.w  #3,d0
    addq.w  #3,d1
    moveq   #2,d2
    moveq   #2,d3
    moveq   #9,d4
    bsr.w   map_fill_rect
    movem.w (sp)+,d0-d1
.no_comp_pin:

    ; Player sector? (white inner border)
    moveq   #0,d2
    move.b  $623a7.l,d2
    cmp.w   d2,d5
    bne.s   .not_plr
    move.b  $623af.l,d2
    cmp.w   d2,d6
    bne.s   .not_plr
    addq.w  #1,d0
    addq.w  #1,d1
    moveq   #6,d2
    moveq   #8,d4
    bsr.w   map_draw_box
    subq.w  #1,d0
    subq.w  #1,d1
.not_plr:
    ; Cursor sector? (orange outer border)
    cmp.w   map_cx(pc),d5
    bne.s   .next_sx
    cmp.w   map_cy(pc),d6
    bne.s   .next_sx
    moveq   #8,d2
    moveq   #14,d4
    bsr.w   map_draw_box

.next_sx:
    addq.w  #1,d5
    cmpi.w  #16,d5
    blt.w   .sx_lp
    addq.w  #1,d6
    cmpi.w  #16,d6
    blt.w   .sy_lp

; --- Surface Info Panel ---
    move.w  #144,d0
    bsr.w   ovl_draw_tabs

    lea     str_targ_map(pc),a0
    tst.b   is_second_city
    beq.s   .s_title
    lea     str_sec_map(pc),a0
.s_title:
    move.w  #144,d0
    moveq   #18,d1
    moveq   #5,d4
    bsr.w   map_draw_str

    lea     str_sector(pc),a0
    move.w  #144,d0
    moveq   #30,d1
    moveq   #8,d4
    bsr.w   map_draw_str
    move.w  map_cx(pc),d2
    move.w  #192,d0
    moveq   #30,d1
    moveq   #8,d4
    bsr.w   map_draw_dec2
    lea     str_dash(pc),a0
    move.w  #204,d0
    moveq   #30,d1
    moveq   #8,d4
    bsr.w   map_draw_str
    move.w  map_cy(pc),d2
    move.w  #210,d0
    moveq   #30,d1
    moveq   #8,d4
    bsr.w   map_draw_dec2
    move.w  #240,d0
    moveq   #30,d1
    bsr.w   map_draw_hdg

    ; Count explored sectors
    lea     visited_map(pc),a0
    moveq   #0,d2
    moveq   #31,d3
.cnt_lp:
    move.b  (a0)+,d0
    moveq   #7,d1
.bit_lp:
    lsr.b   #1,d0
    bcc.s   .bit_0
    addq.w  #1,d2
.bit_0:
    dbra    d1,.bit_lp
    dbra    d3,.cnt_lp

    lea     str_explored(pc),a0
    move.w  #144,d0
    moveq   #42,d1
    moveq   #15,d4
    bsr.w   map_draw_str
    move.w  #204,d0
    moveq   #42,d1
    moveq   #15,d4
    bsr.w   map_draw_dec3
    lea     str_of256(pc),a0
    move.w  #222,d0
    moveq   #42,d1
    moveq   #15,d4
    bsr.w   map_draw_str

    ; Cursor sector description
    move.w  map_cy(pc),d7
    lsl.w   #4,d7
    or.w    map_cx(pc),d7
    move.w  d7,d2
    lsr.w   #3,d2
    move.w  d7,d3
    andi.w  #7,d3
    lea     visited_map(pc),a0
    btst    d3,(a0,d2.w)
    bne.s   .cur_is_vis
    lea     str_unexp(pc),a0
    moveq   #6,d4
    bra.s   .draw_sname
.cur_is_vis:
    movea.l surf_names_base(pc),a0
.sn_lp:
    moveq   #0,d0
    move.b  (a0)+,d0
    cmpi.b  #$ff,d0
    beq.s   .sn_generic
    cmp.w   d7,d0
    beq.s   .sn_found
.sn_skip:
    tst.b   (a0)+
    bne.s   .sn_skip
    bra.s   .sn_lp
.sn_found:
    moveq   #14,d4
    bra.s   .draw_sname
.sn_generic:
    movea.l surf_meta_base(pc),a0
    move.b  (a0,d7.w),d0
    andi.b  #7,d0
    beq.s   .sn_open
    lea     str_city_sec(pc),a0
    moveq   #5,d4
    bra.s   .draw_sname
.sn_open:
    lea     str_open_ter(pc),a0
    moveq   #15,d4
.draw_sname:
    move.w  #144,d0
    moveq   #56,d1
    bsr.w   map_draw_str

    move.w  d7,d2
    lsr.w   #3,d2
    move.w  d7,d3
    andi.w  #7,d3
    lea     visited_complexes(pc),a0
    btst    d3,(a0,d2.w)
    beq.s   .no_comp_lbl
    lea     str_comp_ent(pc),a0
    move.w  #144,d0
    moveq   #68,d1
    moveq   #9,d4
    bsr.w   map_draw_str
.no_comp_lbl:

    lea     str_arrows(pc),a0
    move.w  #144,d0
    moveq   #102,d1
    moveq   #6,d4
    bsr.w   map_draw_str
    bra.w   .draw_close_hint

; --- Underground Complex Map ---
.draw_ug_map:
    move.w  $62452.l,d7         ; current room ID
    andi.w  #255,d7
    movea.l ug_r2c_base(pc),a0
    moveq   #0,d0
    move.b  (a0,d7.w),d0
    cmpi.b  #$ff,d0
    beq.w   .ug_info_only

    lsl.w   #2,d0
    movea.l ug_comp_base(pc),a0
    movea.l (a0,d0.w),a4        ; complex record: n_rooms, gw, gh, 0
    moveq   #0,d5
    move.b  (a4)+,d5            ; n_rooms
    moveq   #0,d2
    move.b  (a4)+,d2            ; gw
    moveq   #0,d3
    move.b  (a4)+,d3            ; gh
    addq.l  #1,a4               ; skip pad

    ; cell = min(120 / gw, 120 / gh), clamped [5, 14]
    move.w  d2,d0
    cmp.w   d3,d0
    bge.s   .gmax_ok
    move.w  d3,d0
.gmax_ok:
    moveq   #120,d6
    divu.w  d0,d6
    cmpi.w  #5,d6
    bge.s   .c_min_ok
    moveq   #5,d6
.c_min_ok:
    cmpi.w  #14,d6
    ble.s   .c_max_ok
    moveq   #14,d6
.c_max_ok:
    ; ox = 6 + (128 - gw*cell)/2, oy = 4 + (128 - gh*cell)/2
    mulu.w  d6,d2
    move.w  #128,d0
    sub.w   d2,d0
    asr.w   #1,d0
    addq.w  #6,d0               ; ox
    mulu.w  d6,d3
    move.w  #128,d1
    sub.w   d3,d1
    asr.w   #1,d1
    addq.w  #4,d1               ; oy
    movem.w d0-d1,-(sp)         ; save (ox, oy) on stack

    subq.w  #1,d5
.ug_rloop:
    moveq   #0,d0
    move.b  (a4)+,d0            ; gx
    moveq   #0,d1
    move.b  (a4)+,d1            ; gy
    moveq   #0,d2
    move.b  (a4)+,d2            ; flags
    moveq   #0,d3
    move.b  (a4)+,d3            ; room_id
    mulu.w  d6,d0
    add.w   (sp),d0             ; rx
    mulu.w  d6,d1
    add.w   2(sp),d1            ; ry

    ; Room fill + selected orange border
    moveq   #6,d4
    cmp.w   d7,d3
    bne.s   .ug_not_you
    moveq   #8,d4               ; white for current room
.ug_not_you:
    movem.l d0-d7/a4,-(sp)
    addq.w  #1,d0
    addq.w  #1,d1
    move.w  d6,d2
    subq.w  #2,d2
    move.w  d2,d3
    bsr.w   map_fill_rect
    movem.l (sp),d0-d7/a4
    cmp.w   map_ug_sel_rid(pc),d3
    bne.s   .ug_no_sel
    move.w  d6,d2
    moveq   #14,d4
    bsr.w   map_draw_box
    movem.l (sp),d0-d7/a4
.ug_no_sel:

    ; Special center dot (lift/exit = orange 14, transporter = blue 9)
    move.w  d6,d5
    asr.w   #1,d5
    btst    #4,d2
    beq.s   .ug_chk_tp
    add.w   d5,d0
    add.w   d5,d1
    subq.w  #1,d0
    subq.w  #1,d1
    moveq   #2,d2
    moveq   #2,d3
    moveq   #14,d4
    bsr.w   map_fill_rect
    bra.s   .ug_links
.ug_chk_tp:
    btst    #5,d2
    beq.s   .ug_links
    add.w   d5,d0
    add.w   d5,d1
    subq.w  #1,d0
    subq.w  #1,d1
    moveq   #2,d2
    moveq   #2,d3
    moveq   #9,d4
    bsr.w   map_fill_rect

.ug_links:
    movem.l (sp),d0-d7/a4
    move.w  d6,d5
    asr.w   #1,d5
    btst    #0,d2               ; N
    beq.s   .ug_lk_e
    movem.w d0-d2,-(sp)
    add.w   d5,d0
    moveq   #1,d2
    moveq   #1,d3
    moveq   #5,d4
    bsr.w   map_fill_rect
    movem.w (sp)+,d0-d2
.ug_lk_e:
    btst    #1,d2               ; E
    beq.s   .ug_lk_s
    movem.w d0-d2,-(sp)
    add.w   d6,d0
    subq.w  #1,d0
    add.w   d5,d1
    moveq   #1,d2
    moveq   #1,d3
    moveq   #5,d4
    bsr.w   map_fill_rect
    movem.w (sp)+,d0-d2
.ug_lk_s:
    btst    #2,d2               ; S
    beq.s   .ug_lk_w
    movem.w d0-d2,-(sp)
    add.w   d5,d0
    add.w   d6,d1
    subq.w  #1,d1
    moveq   #1,d2
    moveq   #1,d3
    moveq   #5,d4
    bsr.w   map_fill_rect
    movem.w (sp)+,d0-d2
.ug_lk_w:
    btst    #3,d2               ; W
    beq.s   .ug_lk_done
    add.w   d5,d1
    moveq   #1,d2
    moveq   #1,d3
    moveq   #5,d4
    bsr.w   map_fill_rect
.ug_lk_done:
    movem.l (sp)+,d0-d7/a4
    dbra    d5,.ug_rloop
    addq.l  #4,sp               ; pop (ox, oy)

.ug_info_only:
    move.w  #144,d0
    bsr.w   ovl_draw_tabs

    lea     str_complex_map(pc),a0
    move.w  #144,d0
    moveq   #18,d1
    moveq   #5,d4
    bsr.w   map_draw_str

    lea     str_room(pc),a0
    move.w  #144,d0
    moveq   #30,d1
    moveq   #8,d4
    bsr.w   map_draw_str
    move.w  map_ug_sel_rid(pc),d7
    move.w  d7,d2
    move.w  #180,d0
    moveq   #30,d1
    moveq   #8,d4
    bsr.w   map_draw_dec3
    move.w  #240,d0
    moveq   #30,d1
    bsr.w   map_draw_hdg

    movea.l ug_rmsg_base(pc),a0
    moveq   #0,d0
    move.b  (a0,d7.w),d0
    cmpi.w  #31,d0
    bhi.s   .ug_legend
    lsl.w   #2,d0
    lea     ug_msg_ptrs,a0
    movea.l (a0,d0.w),a0
    tst.b   (a0)
    beq.s   .ug_legend
    move.w  #144,d0
    moveq   #44,d1
    moveq   #14,d4
    bsr.w   map_draw_str

.ug_legend:
    lea     str_ug_you(pc),a0
    move.w  #144,d0
    moveq   #72,d1
    moveq   #8,d4
    bsr.w   map_draw_str
    lea     str_ug_lift(pc),a0
    move.w  #144,d0
    moveq   #84,d1
    moveq   #14,d4
    bsr.w   map_draw_str
    lea     str_ug_tp(pc),a0
    move.w  #144,d0
    moveq   #96,d1
    moveq   #9,d4
    bsr.w   map_draw_str
    lea     str_arrows(pc),a0
    move.w  #144,d0
    moveq   #106,d1
    moveq   #6,d4
    bsr.w   map_draw_str

.draw_close_hint:
    lea     str_close(pc),a0
    move.w  #144,d0
    moveq   #114,d1
    moveq   #6,d4
    bsr.w   map_draw_str

; --- VBL-paced non-blocking poll: keyboard (arrows + WASD) + IKBD joystick ($623b5) ---
.map_key_wait:
    move.w  $468.w,d0
.wvbl:
    cmp.w   $468.w,d0
    beq.s   .wvbl

    ; 1. Poll keyboard via Bconstat(2)
    move.w  #2,-(sp)
    move.w  #1,-(sp)            ; Bconstat(2)
    trap    #13
    addq.l  #4,sp
    tst.w   d0
    beq.w   .poll_joy

    move.w  #2,-(sp)
    move.w  #2,-(sp)            ; Bconin(2)
    trap    #13
    addq.l  #4,sp

    cmpi.b  #$1b,d0             ; Esc
    beq.w   .map_exit
    cmpi.b  #' ',d0             ; Space
    beq.w   .map_exit
    cmpi.b  #$09,d0             ; Tab -> cycle tab
    beq.w   .ovl_next_tab
    cmpi.b  #'m',d0
    beq.w   .ovl_tab_m
    cmpi.b  #'M',d0
    beq.w   .ovl_tab_m
    cmpi.b  #'i',d0
    beq.w   .ovl_tab_i
    cmpi.b  #'I',d0
    beq.w   .ovl_tab_i
    cmpi.b  #'h',d0
    beq.w   .ovl_tab_h
    cmpi.b  #'H',d0
    beq.w   .ovl_tab_h
    cmpi.b  #'?',d0
    beq.w   .ovl_tab_k
    cmpi.b  #'/',d0
    beq.w   .ovl_tab_k

    cmpi.b  #1,ovl_tab          ; Inventory tab ASCII keys
    beq.s   .ovl_inv_asc
    tst.b   ovl_tab             ; WASD/Arrows only active on Map tab
    bne.s   .ovl_chk_sc

    cmpi.b  #'w',d0
    beq.w   .mv_up
    cmpi.b  #'W',d0
    beq.w   .mv_up
    cmpi.b  #'s',d0
    beq.w   .mv_dn
    cmpi.b  #'S',d0
    beq.w   .mv_dn
    cmpi.b  #'a',d0
    beq.w   .mv_lt
    cmpi.b  #'A',d0
    beq.w   .mv_lt
    cmpi.b  #'d',d0
    beq.w   .mv_rt
    cmpi.b  #'D',d0
    beq.w   .mv_rt
    bra.s   .ovl_chk_sc

.ovl_inv_asc:
    cmpi.b  #'w',d0
    beq.w   .m_inv_up
    cmpi.b  #'W',d0
    beq.w   .m_inv_up
    cmpi.b  #'s',d0
    beq.w   .m_inv_dn
    cmpi.b  #'S',d0
    beq.w   .m_inv_dn
    cmpi.b  #$0d,d0
    beq.w   .m_inv_top

.ovl_chk_sc:
    swap    d0
    cmpi.b  #$0f,d0             ; Tab scancode
    beq.w   .ovl_next_tab
    cmpi.b  #$32,d0             ; M scancode
    beq.w   .ovl_tab_m
    cmpi.b  #$17,d0             ; I scancode
    beq.w   .ovl_tab_i
    cmpi.b  #$23,d0             ; H scancode
    beq.w   .ovl_tab_h
    cmpi.b  #$62,d0             ; HELP scancode
    beq.w   .ovl_tab_k
    cmpi.b  #$35,d0             ; '/' or '?' scancode
    beq.w   .ovl_tab_k
    cmpi.b  #1,ovl_tab
    beq.s   .m_inv_sc
    tst.b   ovl_tab
    bne.w   .poll_joy
    cmpi.b  #$48,d0             ; Up
    beq.w   .mv_up
    cmpi.b  #$50,d0             ; Down
    beq.w   .mv_dn
    cmpi.b  #$4b,d0             ; Left
    beq.w   .mv_lt
    cmpi.b  #$4d,d0             ; Right
    beq.w   .mv_rt
    bra.w   .poll_joy

.m_inv_sc:
    cmpi.b  #$48,d0             ; Up
    beq.s   .m_inv_up
    cmpi.b  #$50,d0             ; Down
    beq.s   .m_inv_dn
    cmpi.b  #$1c,d0             ; Return
    beq.s   .m_inv_top
    bra.w   .poll_joy

.m_inv_up:
    move.w  $62484.l,d1
    ble.w   .map_key_wait
    cmpi.w  #10,d1
    ble.s   .miu_ok
    moveq   #10,d1
.miu_ok:
    tst.b   inv_sel
    bne.s   .miu_1
    move.b  d1,inv_sel
.miu_1:
    subq.b  #1,inv_sel
    bra.w   .map_redraw

.m_inv_dn:
    move.w  $62484.l,d1
    ble.w   .map_key_wait
    cmpi.w  #10,d1
    ble.s   .mid_ok
    moveq   #10,d1
.mid_ok:
    addq.b  #1,inv_sel
    cmp.b   inv_sel(pc),d1
    bhi.w   .map_redraw
    clr.b   inv_sel
    bra.w   .map_redraw

.m_inv_top:
    move.w  $62484.l,d2
    cmpi.w  #2,d2
    blt.w   .map_key_wait
    cmpi.w  #10,d2
    ble.s   .mit_cnt_ok
    moveq   #10,d2
.mit_cnt_ok:
    moveq   #0,d3
    move.b  inv_sel(pc),d3
    beq.w   .map_key_wait
    cmp.w   d2,d3
    bhs.w   .map_key_wait
    ; Rotate $62cf5[0..d2-1] right d3 times so selected item moves to top ($62cf5[d2-1])
    subq.w  #1,d3
.mit_rot_outer:
    lea     $62cf5,a0
    adda.w  d2,a0
    move.b  -(a0),d0            ; save top item $62cf5[d2-1]
    move.w  d2,d1
    subq.w  #2,d1
.mit_rot_inner:
    move.b  -(a0),1(a0)
    dbra    d1,.mit_rot_inner
    move.b  d0,(a0)
    dbra    d3,.mit_rot_outer
    clr.b   inv_sel
    bra.w   .map_redraw

.ovl_next_tab:
    addq.b  #1,ovl_tab
    cmpi.b  #4,ovl_tab
    blo.w   .map_redraw
    clr.b   ovl_tab
    bra.w   .map_redraw
.ovl_tab_m:
    tst.b   ovl_tab
    beq.w   .map_exit
    clr.b   ovl_tab
    bra.w   .map_redraw
.ovl_tab_i:
    cmpi.b  #1,ovl_tab
    beq.w   .map_exit
    move.b  #1,ovl_tab
    bra.w   .map_redraw
.ovl_tab_h:
    cmpi.b  #2,ovl_tab
    beq.w   .map_exit
    move.b  #2,ovl_tab
    bra.w   .map_redraw
.ovl_tab_k:
    cmpi.b  #3,ovl_tab
    beq.w   .map_exit
    move.b  #3,ovl_tab
    bra.w   .map_redraw

.poll_joy:
    move.b  $623b5.l,d0         ; live IKBD Joystick 1 (bits 0..3=U/D/L/R, 7=Fire)
    bne.s   .joy_active
    clr.b   joy_hold_cnt
    bra.w   .map_key_wait
.joy_active:
    tst.b   joy_hold_cnt
    beq.s   .joy_fire
    subq.b  #1,joy_hold_cnt
    bra.w   .map_key_wait
.joy_fire:
    move.b  #6,joy_hold_cnt
    btst    #7,d0               ; Fire closes overlay
    bne.w   .map_exit
    tst.b   ovl_tab             ; Joystick U/D/L/R only active on Map tab
    bne.w   .map_key_wait
    btst    #0,d0               ; Up
    bne.s   .mv_up
    btst    #1,d0               ; Down
    bne.s   .mv_dn
    btst    #2,d0               ; Left
    bne.s   .mv_lt
    btst    #3,d0               ; Right
    bne.s   .mv_rt
    bra.w   .map_key_wait

.mv_up:
    tst.w   $623fc.l
    bne.s   .ug_u
    subq.w  #1,map_cy
    andi.w  #15,map_cy
    bra.w   .map_redraw
.ug_u:
    moveq   #0,d0
    bsr.w   ug_move_cursor
    bra.w   .map_redraw
.mv_dn:
    tst.w   $623fc.l
    bne.s   .ug_d
    addq.w  #1,map_cy
    andi.w  #15,map_cy
    bra.w   .map_redraw
.ug_d:
    moveq   #1,d0
    bsr.w   ug_move_cursor
    bra.w   .map_redraw
.mv_lt:
    tst.w   $623fc.l
    bne.s   .ug_l
    subq.w  #1,map_cx
    andi.w  #15,map_cx
    bra.w   .map_redraw
.ug_l:
    moveq   #2,d0
    bsr.w   ug_move_cursor
    bra.w   .map_redraw
.mv_rt:
    tst.w   $623fc.l
    bne.s   .ug_r
    addq.w  #1,map_cx
    andi.w  #15,map_cx
    bra.w   .map_redraw
.ug_r:
    moveq   #3,d0
    bsr.w   ug_move_cursor
    bra.w   .map_redraw

.map_exit:
    bsr.w   overlay_end
    movem.l (sp)+,d0-d7/a0-a6
    rts

; Move map_ug_sel_rid to nearest room in direction d0.w (0=U, 1=D, 2=L, 3=R)
ug_move_cursor:
    movem.l d0-d7/a0-a1,-(sp)
    move.w  $62452.l,d7
    andi.w  #255,d7
    movea.l ug_r2c_base(pc),a0
    moveq   #0,d1
    move.b  (a0,d7.w),d1
    cmpi.b  #$ff,d1
    beq.w   .umc_done
    lsl.w   #2,d1
    movea.l ug_comp_base(pc),a0
    movea.l (a0,d1.w),a0        ; complex header: n_rooms, gw, gh, 0
    moveq   #0,d5
    move.b  (a0)+,d5            ; n_rooms
    addq.l  #3,a0               ; skip gw, gh, pad

    ; Find (cur_gx, cur_gy) of map_ug_sel_rid
    movea.l a0,a1
    move.w  d5,d6
    subq.w  #1,d6
    move.w  map_ug_sel_rid(pc),d7
    moveq   #0,d2               ; cur_gx
    moveq   #0,d3               ; cur_gy
.umc_find:
    cmp.b   3(a1),d7
    beq.s   .umc_found
    addq.l  #4,a1
    dbra    d6,.umc_find
    bra.w   .umc_done
.umc_found:
    move.b  (a1),d2
    move.b  1(a1),d3

    move.w  #32767,d6           ; best_score
    moveq   #-1,d7              ; best_rid
    subq.w  #1,d5
.umc_scan:
    move.w  d7,-(sp)            ; save best_rid on stack
    moveq   #0,d1
    move.b  (a0)+,d1            ; gx
    moveq   #0,d4
    move.b  (a0)+,d4            ; gy
    addq.l  #1,a0               ; flags
    sub.w   d2,d1               ; dx = gx - cur_gx
    sub.w   d3,d4               ; dy = gy - cur_gy
    tst.w   d0
    beq.s   .umc_u
    cmpi.w  #1,d0
    beq.s   .umc_d
    cmpi.w  #2,d0
    beq.s   .umc_l
    ; dir 3: Right (dx > 0)
    move.w  d1,d7               ; primary = dx
    ble.s   .umc_skip
    tst.w   d4
    bpl.s   .umc_sc
    neg.w   d4
    bra.s   .umc_sc
.umc_u:
    move.w  d4,d7
    neg.w   d7                  ; primary = -dy
    ble.s   .umc_skip
    move.w  d1,d4
    bpl.s   .umc_sc
    neg.w   d4
    bra.s   .umc_sc
.umc_d:
    move.w  d4,d7               ; primary = dy
    ble.s   .umc_skip
    move.w  d1,d4
    bpl.s   .umc_sc
    neg.w   d4
    bra.s   .umc_sc
.umc_l:
    move.w  d1,d7
    neg.w   d7                  ; primary = -dx
    ble.s   .umc_skip
    tst.w   d4
    bpl.s   .umc_sc
    neg.w   d4
.umc_sc:
    lsl.w   #2,d4
    add.w   d4,d7               ; score = primary + 4*sec
    cmp.w   d6,d7
    bge.s   .umc_skip
    move.w  d7,d6
    moveq   #0,d7
    move.b  (a0)+,d7            ; new best_rid
    addq.l  #2,sp               ; discard old best_rid
    dbra    d5,.umc_scan
    bra.s   .umc_apply
.umc_skip:
    addq.l  #1,a0               ; skip rid
    move.w  (sp)+,d7            ; restore best_rid
    dbra    d5,.umc_scan
.umc_apply:
    tst.w   d7
    bmi.s   .umc_done
    move.w  d7,map_ug_sel_rid
.umc_done:
    movem.l (sp)+,d0-d7/a0-a1
    rts
    bne.s   .map_ret
    move.b  #1,wf_pal_restore
.map_ret:
    movem.l (sp)+,d0-d7/a0-a6
    rts

; ---------------------------------------------------------------------------
; Map Drawing Primitives (4-bitplane on map_screen)
; ---------------------------------------------------------------------------
; map_fill_rect(d0.w=x, d1.w=y, d2.w=w, d3.w=h, d4.w=color)
map_fill_rect:
    movem.l d0-d7/a0-a2,-(sp)
    tst.w   d2
    ble.w   .mfr_done
    tst.w   d3
    ble.w   .mfr_done
    movea.l map_screen(pc),a0
    move.w  d1,d5
    mulu.w  #160,d5
    adda.l  d5,a0               ; row start
    subq.w  #1,d3               ; y count
    subq.w  #1,d2               ; x count
.mfr_ylp:
    movea.l a0,a1
    move.w  d0,d5               ; cur_x
    move.w  d2,d6               ; x loop
.mfr_xlp:
    move.w  d5,d7
    lsr.w   #4,d7
    lsl.w   #3,d7               ; (x >> 4) * 8
    btst    #3,d5
    beq.s   .mfr_hi
    addq.w  #1,d7
.mfr_hi:
    lea     (a1,d7.w),a2
    moveq   #7,d7
    move.w  d5,d1
    andi.w  #7,d1
    sub.w   d1,d7               ; bit = 7 - (x & 7)
    btst    #0,d4
    beq.s   .p0c
    bset    d7,(a2)
    bra.s   .p1
.p0c:
    bclr    d7,(a2)
.p1:
    btst    #1,d4
    beq.s   .p1c
    bset    d7,2(a2)
    bra.s   .p2
.p1c:
    bclr    d7,2(a2)
.p2:
    btst    #2,d4
    beq.s   .p2c
    bset    d7,4(a2)
    bra.s   .p3
.p2c:
    bclr    d7,4(a2)
.p3:
    btst    #3,d4
    beq.s   .p3c
    bset    d7,6(a2)
    bra.s   .pnext
.p3c:
    bclr    d7,6(a2)
.pnext:
    addq.w  #1,d5
    dbra    d6,.mfr_xlp
    adda.w  #160,a0
    dbra    d3,.mfr_ylp
.mfr_done:
    movem.l (sp)+,d0-d7/a0-a2
    rts

; map_draw_box(d0.w=x, d1.w=y, d2.w=size, d4.w=color)
map_draw_box:
    movem.l d0-d3,-(sp)
    move.w  d2,-(sp)            ; save size
    moveq   #1,d3
    bsr.w   map_fill_rect       ; top
    move.w  (sp),d2
    add.w   d2,d1
    subq.w  #1,d1
    moveq   #1,d3
    bsr.w   map_fill_rect       ; bottom
    sub.w   d2,d1
    addq.w  #1,d1
    move.w  (sp),d3
    moveq   #1,d2
    bsr.w   map_fill_rect       ; left
    move.w  (sp)+,d3
    add.w   d3,d0
    subq.w  #1,d0
    moveq   #1,d2
    bsr.w   map_fill_rect       ; right
    movem.l (sp)+,d0-d3
    rts

; map_draw_str(d0.w=x, d1.w=y, a0=str, d4.w=color)
map_draw_str:
    movem.l d0-d7/a0-a3,-(sp)
.mds_ch:
    moveq   #0,d5
    move.b  (a0)+,d5
    beq.s   .mds_done
    cmpi.b  #$20,d5
    blo.s   .mds_sp
    cmpi.b  #$5d,d5
    bls.s   .mds_ok
.mds_sp:
    moveq   #$20,d5
.mds_ok:
    subi.w  #$20,d5
    mulu.w  #7,d5
    lea     map_font,a2
    adda.w  d5,a2
    moveq   #6,d6               ; 7 rows
    move.w  d1,d7               ; cur_y
.mds_rlp:
    move.b  (a2)+,d5            ; 5 bits in bits 7..3
    moveq   #4,d3
    move.w  d0,-(sp)
.mds_clp:
    add.b   d5,d5
    bcc.s   .mds_nx
    movem.w d0-d3,-(sp)
    move.w  d7,d1
    moveq   #1,d2
    moveq   #1,d3
    bsr.w   map_fill_rect
    movem.w (sp)+,d0-d3
.mds_nx:
    addq.w  #1,d0
    dbra    d3,.mds_clp
    move.w  (sp)+,d0
    addq.w  #1,d7
    dbra    d6,.mds_rlp
    addq.w  #6,d0
    bra.s   .mds_ch
.mds_done:
    movem.l (sp)+,d0-d7/a0-a3
    rts

; map_draw_dec2(d0.w=x, d1.w=y, d2.w=val 0..99, d4.w=color)
map_draw_dec2:
    movem.l d2/a0,-(sp)
    andi.l  #$ffff,d2
    divu.w  #10,d2
    addi.b  #'0',d2
    move.b  d2,dec_buf
    swap    d2
    addi.b  #'0',d2
    move.b  d2,dec_buf+1
    clr.b   dec_buf+2
    lea     dec_buf(pc),a0
    bsr.w   map_draw_str
    movem.l (sp)+,d2/a0
    rts

; map_draw_dec3(d0.w=x, d1.w=y, d2.w=val 0..256, d4.w=color)
map_draw_dec3:
    movem.l d2/a0,-(sp)
    andi.l  #$ffff,d2
    divu.w  #100,d2
    addi.b  #'0',d2
    move.b  d2,dec_buf
    swap    d2
    andi.l  #$ffff,d2
    divu.w  #10,d2
    addi.b  #'0',d2
    move.b  d2,dec_buf+1
    swap    d2
    addi.b  #'0',d2
    move.b  d2,dec_buf+2
    clr.b   dec_buf+3
    lea     dec_buf(pc),a0
    bsr.w   map_draw_str
    movem.l (sp)+,d2/a0
    rts

str_targ_map:       dc.b    "TARG SURFACE MAP",0
str_sec_map:        dc.b    "SECOND CITY MAP",0
str_complex_map:    dc.b    "COMPLEX MAP",0
str_sector:         dc.b    "SECTOR:",0
str_dash:           dc.b    "-",0
str_explored:       dc.b    "EXPLORED:",0
str_of256:          dc.b    "/256",0
str_unexp:          dc.b    "UNEXPLORED",0
str_city_sec:       dc.b    "CITY SECTOR",0
str_open_ter:       dc.b    "OPEN TERRAIN",0
str_room:           dc.b    "ROOM:",0
str_ug_you:         dc.b    "WHITE: YOU",0
str_ug_lift:        dc.b    "ORANGE: LIFT/EXIT",0
str_ug_tp:          dc.b    "BLUE: TELEPORT",0
str_arrows:         dc.b    "ARROWS: INSPECT",0
str_close:          dc.b    "TAB:SWITCH ESC:CLOSE",0
str_tab_map:        dc.b    "[M]MAP",0
str_tab_inv:        dc.b    "[I]INV",0
str_tab_log:        dc.b    "[H]LOG",0
str_tab_key:        dc.b    "[?]KEY",0
str_key_title:      dc.b    "CONTROLS",0
str_m1_k1:          dc.b    "JOY/ARROWS: MOVE / TURN",0
str_m1_k2:          dc.b    "0-9: THRUST  F1-F10: CRAFT",0
str_m1_k3:          dc.b    "E: BOARD/EXIT  RET: WALK/FLY",0
str_m1_k4:          dc.b    "D/P: DROP/PICK  I: INVENTORY",0
str_m1_k5:          dc.b    "[/]: Q-SAVE/LOAD  S: SAVE MENU",0
str_m1_k6:          dc.b    "TAB: 3D/WIREFRAME  P: PAUSE",0
str_m1_k7:          dc.b    "M/I/H/?: TABS  ESC/SPC: CLOSE",0
    even
m1_key_lines:
    dc.l    str_m1_k1,str_m1_k2,str_m1_k3,str_m1_k4,str_m1_k5,str_m1_k6,str_m1_k7,0
str_hdg:            dc.b    "HDG:",0
hdg_chars:          dc.b    "NWSE"
str_comp_ent:       dc.b    "COMPLEX ENTRANCE",0
str_on_foot:        dc.b    "ON FOOT",0
str_in_craft:       dc.b    "IN CRAFT",0
str_top_gt:         dc.b    ">",0
str_inv_empty:      dc.b    "NO ITEMS CARRIED",0
str_inv_hint:       dc.b    "U/D:SEL RET:TOP TAB:TAB ESC:CLOSE",0
str_log_short:      dc.b    "BENSON LOG",0
str_log_empty:      dc.b    "NO MESSAGES LOGGED",0
str_log_hint:       dc.b    "TAB/M/I/H: SWITCH  ESC/SPACE: CLOSE",0
    even

; ---------------------------------------------------------------------------
; Mutable state & scanline buffers ($80000+)
; ---------------------------------------------------------------------------
    even
cur_struct_id:      dc.w    0
struct_poly_base:   dc.l    0
poly_color:         dc.w    0
poly_ymin:      dc.w    0
poly_ymax:      dc.w    0
poly_screen:    dc.l    0
poly_scratch:   ds.w    36
clip_buf_a:     ds.w    48
clip_buf_b:     ds.w    48
dash_pal:
    dc.w    $0000,$0776,$0332,$0110,$0777,$0700,$0367,$0221
    dc.w    $0777,$0357,$0040,$0000,$0443,$0665,$0474,$0110
ug_pal:
    dc.w    $0000,$0111,$0222,$0333,$0444,$0777,$0555,$0333
    dc.w    $0777,$0357,$0040,$0000,$0700,$0500,$0653,$0432
ug_room_faces:
    dc.b    4,$44, 3,2,1,0      ; ceiling (color 4, lightest, double-sided)
    dc.b    4,$41, 4,5,6,7      ; floor (color 1, darkest, double-sided)
    dc.b    4,$43, 5,4,0,1      ; X=W wall (color 3, base, double-sided)
    dc.b    4,$43, 7,6,2,3      ; X=0 wall (color 3, base, double-sided)
    dc.b    4,$42, 6,5,1,2      ; Z=0 wall (color 2, medium-dark, double-sided)
    dc.b    4,$42, 4,7,3,0      ; Z=D wall (color 2, medium-dark, double-sided)
    even
cur_face_flags: dc.b    0
ug_cur_shape:   dc.b    0
ug_cur_start:   dc.b    0
                dc.b    0
ug_door_cnt:    dc.w    0
ug_doors:       ds.b    64
ug_door_face:   ds.b    8
road_pts:       ds.w    12
dash_hw:        ds.w    3
macro_ex:       ds.l    3
macro_ez:       ds.l    3
xmin_tbl:       ds.w    136
xmax_tbl:       ds.w    136
surf_meta_base: dc.l    0
surf_names_base: dc.l   0
ug_r2c_base:    dc.l    0
ug_rmsg_base:   dc.l    0
ug_comp_base:   dc.l    0
map_screen:     dc.l    0
map_cx:         dc.w    0
map_cy:         dc.w    0
map_ug_sel_rid: dc.w    0
is_second_city: dc.b    0
ovl_open_req:   dc.b    0
ovl_tab:        dc.b    0
map_active:     dc.b    0
joy_hold_cnt:   dc.b    0
benson_log_cnt: dc.b    0
inv_sel:        dc.b    0
is_tt:          dc.b    0
tt_pace_idx:    dc.b    0
has_vbaselow:   dc.b    0
    even
last_surf_sid:  dc.w    -1
last_frame_vbl: dc.w    0
benson_last_off: dc.w   0
benson_log:     ds.w    8
dec_buf:        ds.b    4
e4_str_buf:     ds.b    52
visited_map:    ds.b    32
visited_complexes: ds.b 32
map_io_buf:     ds.b    36
map_save_buf:   ds.b    136*160

    include "map_data.inc"
    even
    include "obj_polys.inc"
    include "struct_polys.inc"

