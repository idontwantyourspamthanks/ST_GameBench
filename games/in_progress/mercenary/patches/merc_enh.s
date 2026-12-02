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

; ---------------------------------------------------------------------------
; Startup: verify 1MB+ RAM, safely probe STE Blitter, select E3/S3 table, jump to $40000
; ---------------------------------------------------------------------------
merc_enh_init:
    lea     struct_ptrs_e3(pc),a0
    cmpi.w  #$010f,$58204.l
    beq.s   .is_e3
    lea     struct_ptrs_s3(pc),a0
.is_e3:
    move.l  a0,struct_poly_base
    cmpi.l  #$100000,$42e.w     ; _phystop >= 1 MB?
    blo.s   .no_blt             ; safety guard
    bsr.s   probe_blitter
.no_blt:
    jmp     $40000.l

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
    tst.b   flat_mode
    bne.s   .flat_vbl
    tst.b   wf_pal_restore
    beq.s   .orig_only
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
    tst.w   $623fc.l            ; space/intro/underground mode?
    bne.s   .orig_only
    tst.w   $6244c.l            ; crash-landing siren (no Timer B)?
    bne.s   .orig_only

    movem.l d0-d7,-(sp)
    movem.l vp_pal(pc),d0-d7    ; load 16-colour viewport palette
    movem.l d0-d7,$ffff8240.w
    movem.l (sp)+,d0-d7
.arm_tb:
    tst.w   $624e4.l            ; Timer B line count already set?
    bne.s   .orig_only
    clr.b   $fffffa1b.w         ; stop Timer B
    move.b  #$88,$fffffa21.w    ; 136 scanlines
    move.b  #$08,$fffffa1b.w    ; Event Count mode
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
    bra.s   .arm_tb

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
    tst.b   flat_mode
    bne.s   .do_clear
    tst.b   wf_clean_cnt
    beq.w   .done
    subq.b  #1,wf_clean_cnt
.do_clear:
    tst.w   $623fc.l
    bne.w   .done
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
    move.b  #$c0,BLT_CTRL.w     ; HOG mode

    ; STE Blitter plane 3 set (op=15 -> all 1s)
    lea     6(a1),a0
    move.l  a0,BLT_DST_ADDR.w
    move.w  #20,BLT_XCOUNT.w
    move.w  #136,BLT_YCOUNT.w
    move.b  #15,BLT_OP.w        ; all 1s
    move.b  #$c0,BLT_CTRL.w     ; HOG mode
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

; ---------------------------------------------------------------------------
; Hook: 3D Object Renderer ($43f0e)
;   Original: movea.l a4,a0 ; move.b (a0)+,d1 ; bpl.b $43f34 (6 bytes, jmp $80038.l)
; ---------------------------------------------------------------------------
hook_obj_draw:
    tst.b   flat_mode
    beq.w   .fallback_wire
    tst.w   $623fc.l
    bne.w   .fallback_wire

    move.w  $6240e.l,d0
    andi.w  #63,d0
    lsl.w   #2,d0
    lea     obj_poly_ptrs(pc),a0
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
    bne.w   .s_fallback_wire

    move.w  cur_struct_id,d0
    andi.w  #255,d0
    lsl.w   #2,d0
    movea.l struct_poly_base,a0
    movea.l (a0,d0.w),a0
    move.w  (a0)+,d7            ; n_faces
    beq.w   .s_fallback_wire

    ; Draw black road/ground edges FIRST (a0 = $623a2 down to > $623dc)
    ; so solid 3D walls/roofs always draw cleanly ON TOP of ground outlines.
    movem.l d7/a0,-(sp)
    movea.l $623a2.l,a0
    clr.w   $624c8.l            ; 0 = black lines
.s_road_loop:
    move.w  a0,d0
    cmp.w   $623dc.l,d0
    ble.s   .s_road_done        ; stop at $623dc (white building edges below)
    movea.w $180e(a0),a1
    adda.l  #$60000,a1
    movea.w $190e(a0),a2
    adda.l  #$60000,a2
    move.l  a0,-(sp)
    jsr     $4745e.l
    movea.l (sp)+,a0
    suba.w  #4,a0
    move.w  a0,d0
    bpl.s   .s_road_loop
.s_road_done:
    movem.l (sp)+,d7/a0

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
; Hook: Keyboard poll ($45344)
;   Original: move.w d0,$62422.l ; move.w d0,$62424.l (12 bytes)
;   Tab (scancode $0f) toggles flat_mode between 1 (flat-shaded) and 0 (wireframe).
; ---------------------------------------------------------------------------
hook_key_poll:
    cmpi.b  #$0f,d0             ; Tab key?
    bne.s   .store_key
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
    blt.w   .clip_done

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
    move.w  d6,-(sp)            ; preserve face color
    lea     clip_buf_a,a2
    lea     clip_buf_b,a3
    moveq   #0,d6               ; plane 0: z >= Z_NEAR
    bsr.w   sh_clip_plane
    cmpi.w  #3,d7
    blt.s   .clip_abort
    move.w  d7,d5
    lea     clip_buf_b,a2
    lea     clip_buf_a,a3
    moveq   #1,d6               ; plane 1: 2z - x >= 0
    bsr.w   sh_clip_plane
    cmpi.w  #3,d7
    blt.s   .clip_abort
    move.w  d7,d5
    lea     clip_buf_a,a2
    lea     clip_buf_b,a3
    moveq   #2,d6               ; plane 2: 2z + x >= 0
    bsr.w   sh_clip_plane
    cmpi.w  #3,d7
    blt.s   .clip_abort
    move.w  d7,d5
    lea     clip_buf_b,a2
    lea     clip_buf_a,a3
    moveq   #3,d6               ; plane 3: 2z - y >= 0
    bsr.w   sh_clip_plane
    cmpi.w  #3,d7
    blt.s   .clip_abort
    move.w  d7,d5
    lea     clip_buf_a,a2
    lea     clip_buf_b,a3
    moveq   #4,d6               ; plane 4: 2z + y >= 0
    bsr.w   sh_clip_plane
    cmpi.w  #3,d7
    bge.s   .clip_ok
.clip_abort:
    move.w  (sp)+,d6
    bra.w   .clip_done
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
    addi.w  #159,d0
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
    ; sy = 68 + (y * 128) / z, guard |y| >= z * 16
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
    addi.w  #68,d1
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
    ble.s   .clip_done
.clip_cull_ok:

    lea     poly_scratch,a0
    move.w  d6,d0
    bsr.w   draw_poly_4bp
.clip_done:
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
; draw_road_dashes: draw 2 white dashed centreline segments along road quad
;   In: a0 = pointer to 4 vertex index bytes [a1, b1, b2, a2], a1 = screen
; ---------------------------------------------------------------------------
draw_road_dashes:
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

    ; Draw 2 dash segments: t = 1/8..3/8 and t = 5/8..7/8
    moveq   #1,d6
    moveq   #3,d7
    bsr.s   .draw_dash_seg
    moveq   #5,d6
    moveq   #7,d7
.draw_dash_seg:
    ; Save M0 (d0..d2) and delta (d3..d5)
    movem.l d0-d5,-(sp)
    ; P = M0 + delta * d6 / 8 -> clip_buf_a[0..2]
    lea     clip_buf_a,a4
    move.w  d3,d4
    muls.w  d6,d4
    asr.l   #3,d4
    add.w   d0,d4
    move.w  d4,(a4)+
    move.w  18(sp),d4           ; dY
    muls.w  d6,d4
    asr.l   #3,d4
    add.w   d1,d4
    move.w  d4,(a4)+
    move.w  d5,d4
    muls.w  d6,d4
    asr.l   #3,d4
    add.w   d2,d4
    move.w  d4,(a4)+

    ; Q = M0 + delta * d7 / 8 -> clip_buf_a[3..5]
    move.w  d3,d4
    muls.w  d7,d4
    asr.l   #3,d4
    add.w   d0,d4
    move.w  d4,(a4)+
    move.w  18(sp),d4           ; dY
    muls.w  d7,d4
    asr.l   #3,d4
    add.w   d1,d4
    move.w  d4,(a4)+
    move.w  d5,d4
    muls.w  d7,d4
    asr.l   #3,d4
    add.w   d2,d4
    move.w  d4,(a4)+

    ; Clip segment (P, Q) against z >= Z_NEAR (4)
    lea     clip_buf_a,a2
    lea     6(a2),a3
    move.w  4(a2),d0            ; Pz
    move.w  4(a3),d1            ; Qz
    cmpi.w  #Z_NEAR,d0
    bge.s   .p_in
    cmpi.w  #Z_NEAR,d1
    blt.s   .seg_done           ; both behind
    ; P behind, Q in front: P' = Q + (P - Q) * (Qz - 4) / (Qz - Pz)
    move.w  d1,d2
    sub.w   #Z_NEAR,d2          ; num
    move.w  d1,d3
    sub.w   d0,d3               ; dz > 0
    move.w  (a2),d4
    sub.w   (a3),d4
    muls.w  d2,d4
    divs.w  d3,d4
    add.w   (a3),d4
    move.w  d4,(a2)
    move.w  2(a2),d4
    sub.w   2(a3),d4
    muls.w  d2,d4
    divs.w  d3,d4
    add.w   2(a3),d4
    move.w  d4,2(a2)
    move.w  #Z_NEAR,4(a2)
    bra.s   .seg_proj
.p_in:
    cmpi.w  #Z_NEAR,d1
    bge.s   .seg_proj           ; both in front
    ; P in front, Q behind: Q' = P + (Q - P) * (Pz - 4) / (Pz - Qz)
    move.w  d0,d2
    sub.w   #Z_NEAR,d2
    move.w  d0,d3
    sub.w   d1,d3
    move.w  (a3),d4
    sub.w   (a2),d4
    muls.w  d2,d4
    divs.w  d3,d4
    add.w   (a2),d4
    move.w  d4,(a3)
    move.w  2(a3),d4
    sub.w   2(a2),d4
    muls.w  d2,d4
    divs.w  d3,d4
    add.w   2(a2),d4
    move.w  d4,2(a3)
    move.w  #Z_NEAR,4(a3)

.seg_proj:
    ; Project P (a2) -> (d0, d1), Q (a3) -> (d2, d3)
    movea.l a2,a4
    bsr.s   .proj_pt
    move.w  d4,d0
    move.w  d5,d1
    movea.l a3,a4
    bsr.s   .proj_pt
    move.w  d4,d2
    move.w  d5,d3
    bsr.s   draw_line_white
.seg_done:
    movem.l (sp)+,d0-d5
.dr_done:
    rts

; Project 3D point (a4) -> (d4.w=sx, d5.w=sy)
.proj_pt:
    move.w  (a4),d4
    move.w  4(a4),d6            ; z >= Z_NEAR
    move.w  d6,d7
    lsl.w   #4,d7               ; z * 16
    move.w  d4,d5
    bpl.s   .pp_xp
    neg.w   d5
.pp_xp:
    cmp.w   d7,d5
    bcs.s   .pp_xd
    tst.w   d4
    bmi.s   .pp_xneg
    move.w  #-1889,d4
    bra.s   .pp_y
.pp_xneg:
    move.w  #2207,d4
    bra.s   .pp_y
.pp_xd:
    ext.l   d4
    asl.l   #7,d4
    divs.w  d6,d4
    neg.w   d4
    addi.w  #159,d4
.pp_y:
    move.w  2(a4),d5
    move.w  d5,d7
    bpl.s   .pp_yp
    neg.w   d7
.pp_yp:
    move.w  d6,a5
    move.w  a5,d7
    lsl.w   #4,d7
    cmp.w   d7,d5
    bcs.s   .pp_yd
    tst.w   2(a4)
    bmi.s   .pp_yneg
    move.w  #2116,d5
    rts
.pp_yneg:
    move.w  #-1980,d5
    rts
.pp_yd:
    ext.l   d5
    asl.l   #7,d5
    divs.w  d6,d5
    addi.w  #68,d5
    rts

; ---------------------------------------------------------------------------
; draw_line_white: Bresenham line in color 8 (white) clipped to [0..319]x[0..135]
;   In: d0.w=x0, d1.w=y0, d2.w=x1, d3.w=y1, a1=screen
; ---------------------------------------------------------------------------
draw_line_white:
    movem.l d0-d7/a0/a2-a5,-(sp)
    cmp.w   d0,d2
    bge.s   .dl_xok
    exg     d0,d2
    exg     d1,d3
.dl_xok:
    tst.w   d2
    bmi.w   .dl_exit
    cmpi.w  #319,d0
    bgt.w   .dl_exit
    cmpi.w  #135,d1
    ble.s   .dl_y1ok
    cmpi.w  #135,d3
    bgt.w   .dl_exit
.dl_y1ok:
    tst.w   d1
    bpl.s   .dl_y0ok
    tst.w   d3
    bmi.w   .dl_exit
.dl_y0ok:
    move.w  d2,d4
    sub.w   d0,d4               ; dx (>= 0)
    move.w  d3,d5
    sub.w   d1,d5               ; dy
    moveq   #1,d6               ; sy_step
    tst.w   d5
    bpl.s   .dl_dyp
    neg.w   d5
    moveq   #-1,d6
.dl_dyp:
    move.w  d4,d7
    cmp.w   d5,d7
    bge.s   .dl_maxok
    move.w  d5,d7
.dl_maxok:
    cmpi.w  #512,d7
    bgt.w   .dl_exit

    movea.w d2,a4               ; a4 = x1
    movea.w d3,a5               ; a5 = y1
    move.w  d4,d7
    sub.w   d5,d7               ; err = dx - dy
    lea     y_off_tbl(pc),a2
.dl_loop:
    cmpi.w  #319,d0
    bhi.s   .dl_skip_px
    cmpi.w  #135,d1
    bhi.s   .dl_skip_px
    move.w  d1,d2
    add.w   d2,d2
    move.w  (a2,d2.w),d2
    movea.l a1,a0
    adda.w  d2,a0
    move.w  d0,d2
    lsr.w   #4,d2
    lsl.w   #3,d2
    adda.w  d2,a0
    move.w  d0,d2
    andi.w  #15,d2
    moveq   #15,d3
    sub.w   d2,d3
    moveq   #1,d2
    lsl.w   d3,d2               ; pixel bit mask
    move.w  d2,d3
    not.w   d3                  ; ~mask
    and.w   d3,(a0)+            ; plane 0 = 0
    and.w   d3,(a0)+            ; plane 1 = 0
    and.w   d3,(a0)+            ; plane 2 = 0
    or.w    d2,(a0)             ; plane 3 = 1 -> color 8 (white)
.dl_skip_px:
    cmp.w   a4,d0
    bne.s   .dl_step
    cmp.w   a5,d1
    beq.s   .dl_exit
.dl_step:
    move.w  d7,d2
    add.w   d2,d2               ; e2 = 2 * err
    move.w  d5,d3
    neg.w   d3                  ; -dy
    cmp.w   d3,d2
    ble.s   .dl_no_x
    sub.w   d5,d7
    addq.w  #1,d0
.dl_no_x:
    cmp.w   d4,d2
    bge.s   .dl_loop
    add.w   d4,d7
    add.w   d6,d1
    bra.s   .dl_loop
.dl_exit:
    movem.l (sp)+,d0-d7/a0/a2-a5
    rts

; ---------------------------------------------------------------------------
; draw_poly_4bp(a0=poly_ptr, d0.w=color 0..15, a1=screen_base)
;   poly_ptr: dc.w n_verts, followed by n_verts * (x.w, y.w)
;   Clips Y to [0..135], X to [0..319].
; ---------------------------------------------------------------------------
draw_poly_4bp:
    movem.l d0-d7/a0-a6,-(sp)
    move.w  d0,poly_color
    move.l  a1,poly_screen
    move.w  (a0)+,d7            ; n_verts
    cmpi.w  #3,d7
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

    ; Middle full 16-pixel word groups (d7 = n_mid)
    subq.w  #1,d7
    bmi.s   .right_word
    move.l  (a5),d0             ; planes 0 & 1
    move.l  4(a5),d1            ; planes 2 & 3
.mw_loop:
    move.l  d0,(a0)+
    move.l  d1,(a0)+
    dbra    d7,.mw_loop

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

    include "obj_polys.inc"
    include "struct_polys.inc"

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
    dc.b    4,4, 3,2,1,0          ; ceiling (color 4, lightest)
    dc.b    4,1, 4,5,6,7          ; floor (color 1, darkest)
    dc.b    4,3, 5,4,0,1          ; X=W wall (color 3, base)
    dc.b    4,3, 7,6,2,3          ; X=0 wall (color 3, base)
    dc.b    4,2, 6,5,1,2          ; Z=0 wall (color 2, medium-dark)
    dc.b    4,2, 4,7,3,0          ; Z=D wall (color 2, medium-dark)
    even
cur_face_flags: dc.b    0
ug_cur_shape:   dc.b    0
ug_cur_start:   dc.b    0
                dc.b    0
ug_door_cnt:    dc.w    0
ug_doors:       ds.b    64
ug_door_face:   ds.b    8
road_pts:       ds.w    12
xmin_tbl:       ds.w    136
xmax_tbl:       ds.w    136

