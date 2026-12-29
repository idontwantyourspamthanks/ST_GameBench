; F-19 Stealth Fighter — Unified 1 MB Extended Campaign Code & Tables ($0d9000..$0dafff)
; Maps, thumbnails, and 82 mission strings stream on-demand from appended FILES/F23 sectors
; via jsr $007a72.w into CAM_SCRATCH ($0a7000, shared with flight RECIP_Z_TBL).
; Zero direct hardware register writes!
; Assembled with: vasmm68k_mot -Fbin -m68000 -spaces -o work/cam/f19_cam.bin patches/f19_cam.s

        org     $0d9000

; ===========================================================================
; Fixed Header ($0d9000..$0d907f) — patched by tools/f19patch.py
; ===========================================================================
hdr_magic:        dc.l  'F19C'                  ; +$00
ptr_mission_tbl:  dc.l  0                       ; +$04 (82 x 12 B)
hdr_mstr_sec:     dc.w  0                       ; +$08 (F23 start sector for 82 strings)
hdr_mstr_cnt:     dc.w  0                       ; +$0a (F23 sector count for 82 strings)
ptr_menu_str:     dc.l  0                       ; +$0c (2-col 9-theater bytecode string)
ptr_hotspots:     dc.l  0                       ; +$10 (9 x 4w + $ffff)
ptr_desc_ptrs:    dc.l  0                       ; +$14 (9 x .l ptrs to desc strings)
ptr_risk_tbl:     dc.l  0                       ; +$18 (9 x .w)
ptr_mult_tbl:     dc.l  0                       ; +$1c (9 x .w)
ptr_wsec_tbl:     dc.l  0                       ; +$20 (9 x (sec.w, cnt.w))
ptr_onc_tbl:      dc.l  0                       ; +$24 (9 x 4 B ASCII)
ptr_map_secs:     dc.l  0                       ; +$28 (5 x (sec.w, cnt.w) for briefing maps)
hdr_thumb_sec:    dc.w  0                       ; +$2c (F23 start sector for thumb pack)
hdr_thumb_cnt:    dc.w  0                       ; +$2e (F23 sector count for thumb pack)
ptr_mod_7d:       dc.l  0                       ; +$30 (MIRAGE.SBN ptr for slot $7d)
ptr_mod_7e:       dc.l  0                       ; +$34 (MIG21.SBN ptr for slot $7e)
ptr_onc_xy_tbl:   dc.l  0                       ; +$38 (9 x (d6.w, d7.w))

; Fixed jump table ($0d903c..$0d9073) — 4 bytes per slot
jt_unpack_map:    bra.w fn_unpack_map           ; +$3c ($0d903c)
jt_unpack_thumb:  bra.w fn_unpack_thumb         ; +$40 ($0d9040)
jt_brief_str:     bra.w fn_brief_str            ; +$44 ($0d9044)
jt_theater_menu:  bra.w fn_theater_menu         ; +$48 ($0d9048)
jt_theater_hit:   bra.w fn_theater_hit          ; +$4c ($0d904c)
jt_theater_desc:  bra.w fn_theater_desc         ; +$50 ($0d9050)
jt_world_sec:     bra.w fn_world_sec            ; +$54 ($0d9054)
jt_risk_tbl:      bra.w fn_risk_tbl             ; +$58 ($0d9058)
jt_mult_tbl:      bra.w fn_mult_tbl             ; +$5c ($0d905c)
jt_onc_tbl:       bra.w fn_onc_tbl              ; +$60 ($0d9060)
jt_mission_tbl:   bra.w fn_mission_tbl          ; +$64 ($0d9064)
jt_onc_xy:        bra.w fn_onc_xy               ; +$68 ($0d9068)
jt_extra_models:  bra.w fn_extra_models         ; +$6c ($0d906c)
jt_restore_extra: bra.w fn_restore_extra        ; +$70 ($0d9070)
jt_init_car:      bra.w fn_init_car             ; +$74 ($0d9074)
jt_map_clear:     bra.w fn_map_clear            ; +$78 ($0d9078)
hdr_scratch_tag:  dc.w  0                       ; +$7c ($0d907c): 0=empty, 1=thumbs, 2=mstrs, 4..8=map
jt_pad:           dc.w  0                       ; +$7e pad header to exact $80 (128 B)
jt_pick_missions: bra.w fn_pick_missions_fast   ; +$80 ($0d9080)
jt_mission_a6_38: bra.w fn_mission_a6_02386c    ; +$84 ($0d9084)

; Game & payload addresses
CAM_SCRATCH     equ     $0a7000                 ; 32 KB scratch shared w/ flight RECIP_Z_TBL
OPT_FLAGS       equ     $0a4020                 ; bit 2 = OPT_PROJ_LUT
RECIP_Z_BUILT   equ     $0a40c8                 ; .w 1 if RECIP_Z_TBL built
API_BUILD_RECIP equ     $0a40d4                 ; build_recip_z_tbl service entry
F1A_DISK_READ   equ     $007a72                 ; d0=sec,d1=cnt,d2=1(F23),d3=0,a0=dst
F23_HEAD_SIG    equ     $0215b8                 ; 'HEAD' when flight F23 resident
F1A_FILL_BOX    equ     $00dc9c                 ; d0=x0,d1=y0,d2=x1,d3=y1,d4=color
F1A_DRAW_MENU   equ     $00e1da                 ; a2=bytecode string
F1A_BRIEF_STR   equ     $00e334                 ; a2=string
F1A_BRIEF_PAL   equ     $00bc38                 ; 32 B briefing palette buffer

; Stream sectors from FILES/F23 into CAM_SCRATCH ($0a7000), invalidating RECIP_Z_TBL.
; Input: d0.w = start sector, d1.w = sector count. Preserves ALL registers.
cam_read_f23:
        movem.l d0-d7/a0-a6,-(a7)
        clr.w   RECIP_Z_BUILT.l
        lea     CAM_SCRATCH.l,a0
        moveq   #1,d2                           ; file 1 = FILES/F23
        moveq   #0,d3                           ; not save file
        jsr     F1A_DISK_READ.w
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        move.l  #$0000cea2,$0118.w              ; reset IKBD ISR to header-byte state (never mid-packet $cf00)
        clr.w   $0000d000.l                     ; clear pending multi-byte IKBD packet count
        clr.b   $0000d08a.l                     ; clear stuck joystick port 1 direction/fire
        clr.b   $0000d088.l                     ; clear stuck joystick port 0 state
        clr.b   $0000d096.l                     ; clear VBL-mirrored joystick state
        clr.w   $0000d092.l                     ; clear stale relative mouse dx/dy
        move.b  #$80,$0000d078.l                ; ensure left-mouse button released
        move.b  #$80,$0000d079.l                ; ensure joy1-fire / return button released
        move.w  (a7)+,sr
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Rebuild RECIP_Z_TBL if flight is active, LUT requested, and ov0 borrowed CAM_SCRATCH.
cam_ensure_lut:
        cmpi.l  #'HEAD',F23_HEAD_SIG.l
        bne.s   .cl_rts
        btst.b  #2,OPT_FLAGS+1.l
        beq.s   .cl_rts
        tst.w   RECIP_Z_BUILT.l
        bne.s   .cl_rts
        movem.l d0-d2/a0,-(a7)
        jsr     API_BUILD_RECIP.l
        move.w  #1,RECIP_Z_BUILT.l
        clr.w   hdr_scratch_tag
        movem.l (a7)+,d0-d2/a0
.cl_rts:
        rts

; ===========================================================================
; 1. Streamed Plane-Separated PackBits Unpacker (briefing maps & 128x68 thumbs)
; ===========================================================================
; fn_unpack_map: d0.w = theater (4..8), a1 = dst ($dad2.l)
fn_unpack_map:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  d0,d2                           ; d2 = theater (4..8)
        tst.w   RECIP_Z_BUILT.l
        bne.s   .um_load
        cmp.w   hdr_scratch_tag(pc),d2
        beq.s   .um_have
.um_load:
        movea.l ptr_map_secs(pc),a0
        move.w  d2,d0
        subq.w  #4,d0
        lsl.w   #2,d0
        adda.w  d0,a0
        move.w  (a0)+,d0                        ; start sector
        move.w  (a0),d1                         ; sector count
        bsr.w   cam_read_f23
        move.w  d2,hdr_scratch_tag
.um_have:
        lea     CAM_SCRATCH.l,a0
        ; Copy 32 B ST palette header -> $00bc38.l
        lea     F1A_BRIEF_PAL.l,a2
        moveq   #7,d7
.um_pal:
        move.l  (a0)+,(a2)+
        dbra    d7,.um_pal
        ; Decode 4 x 8,000 B planes (40 B/row/plane, 0 B row skip)
        moveq   #40,d4
        moveq   #0,d5
        move.w  #8000,d7
        bsr.s   pb_decode_sep
        movem.l (a7)+,d0-d7/a0-a6
        rts

; fn_unpack_thumb: d0.w = theater (4..8), a1 = dst ($dad2 + $3d0)
fn_unpack_thumb:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  d0,d2                           ; d2 = theater (4..8)
        tst.w   RECIP_Z_BUILT.l
        bne.s   .ut_load
        cmpi.w  #1,hdr_scratch_tag
        beq.s   .ut_have
.ut_load:
        move.w  hdr_thumb_sec(pc),d0
        move.w  hdr_thumb_cnt(pc),d1
        bsr.w   cam_read_f23
        move.w  #1,hdr_scratch_tag
.ut_have:
        subq.w  #4,d2
        lsl.w   #2,d2
        lea     CAM_SCRATCH.l,a0
        adda.l  0(a0,d2.w),a0
        ; Decode 4 x 1,088 B planes (16 B/row/plane, 96 B skip to stride 160)
        moveq   #16,d4
        moveq   #96,d5
        move.w  #1088,d7
        bsr.s   pb_decode_sep
        movem.l (a7)+,d0-d7/a0-a6
        rts

; pb_decode_sep:
;   a0 = PackBits RLE source
;   a1 = ST-Low planar destination base
;   d4.w = bytes per row per plane (40 or 16)
;   d5.w = extra skip after each row (0 or 96)
;   d7.w = bytes per plane (8000 or 1088)
pb_decode_sep:
        movea.l a1,a2                   ; write cursor
        moveq   #0,d6                   ; plane index (0..3)
        move.w  d7,a3                   ; save plane_bytes
        move.w  d7,d3                   ; plane_rem
        move.w  d4,a4                   ; save row_bytes
        move.w  d4,d2                   ; row_rem
        moveq   #0,d1                   ; bit 0 = odd byte (0 -> +1, 1 -> +7)

.pb_tok:
        cmpi.w  #4,d6
        bge.s   .pb_done
        move.b  (a0)+,d0
        ext.w   d0
        bmi.s   .pb_rep
        ; Literal run of d0 + 1 bytes
.pb_lit:
        move.b  (a0)+,(a2)
        bsr.s   .pb_adv
        cmpi.w  #4,d6
        bge.s   .pb_done
        dbra    d0,.pb_lit
        bra.s   .pb_tok

.pb_rep:
        cmpi.w  #-128,d0
        beq.s   .pb_tok                 ; PackBits NOP
        neg.w   d0                      ; d0 = run - 1
        move.b  (a0)+,d7                ; repeated byte
.pb_rl:
        move.b  d7,(a2)
        bsr.s   .pb_adv
        cmpi.w  #4,d6
        bge.s   .pb_done
        dbra    d0,.pb_rl
        bra.s   .pb_tok
.pb_done:
        rts

.pb_adv:
        subq.w  #1,d3
        bne.s   .pa_same
        addq.w  #1,d6
        move.w  d6,d1
        add.w   d1,d1
        lea     0(a1,d1.w),a2
        move.w  a3,d3
        move.w  a4,d2
        moveq   #0,d1
        rts
.pa_same:
        eori.w  #1,d1
        beq.s   .pa_word
        addq.l  #1,a2
        bra.s   .pa_row
.pa_word:
        addq.l  #7,a2
.pa_row:
        subq.w  #1,d2
        bne.s   .pa_rts
        adda.w  d5,a2
        move.w  a4,d2
.pa_rts:
        rts

; ===========================================================================
; 2. 9-Theater UI, Table Lookup & Streamed 82-Entry Mission Helpers
; ===========================================================================
fn_brief_str:
        tst.w   RECIP_Z_BUILT.l
        bne.s   .bs_load
        cmpi.w  #2,hdr_scratch_tag
        beq.s   .bs_have
.bs_load:
        move.w  hdr_mstr_sec(pc),d0
        move.w  hdr_mstr_cnt(pc),d1
        bsr.w   cam_read_f23
        move.w  #2,hdr_scratch_tag
.bs_have:
        lea     CAM_SCRATCH.l,a2
        tst.w   d3
        beq.s   .bs_go
.bs_lp:
        tst.b   (a2)+
        bne.s   .bs_lp
        subq.w  #1,d3
        bne.s   .bs_lp
.bs_go:
        jmp     F1A_BRIEF_STR.l

fn_theater_menu:
        tst.w   RECIP_Z_BUILT.l
        bne.s   .tm_load
        cmpi.w  #1,hdr_scratch_tag
        beq.s   .tm_draw
.tm_load:
        move.w  hdr_thumb_sec(pc),d0
        move.w  hdr_thumb_cnt(pc),d1
        bsr.w   cam_read_f23
        move.w  #1,hdr_scratch_tag
.tm_draw:
        ; Strictly inside white clipboard paper: x=134..262 ($86..$106), y=144..199 ($90..$c7), color 15
        move.w  #$0086,d0
        move.w  #$0090,d1
        move.w  #$0106,d2
        move.w  #$00c7,d3
        moveq   #15,d4
        jsr     F1A_FILL_BOX.l
        movea.l ptr_menu_str(pc),a2
        jsr     F1A_DRAW_MENU.l
        rts

fn_theater_hit:
        movea.l ptr_hotspots(pc),a0
        rts

fn_theater_desc:
        movea.l ptr_desc_ptrs(pc),a2
        add.w   d0,d0
        add.w   d0,d0
        movea.l 0(a2,d0.w),a2
        rts

fn_world_sec:
        add.w   d0,d0
        add.w   d0,d0
        movea.l ptr_wsec_tbl(pc),a4
        lea     0(a4,d0.w),a4
        rts

fn_risk_tbl:
        movea.l ptr_risk_tbl(pc),a0
        rts

fn_mult_tbl:
        movea.l ptr_mult_tbl(pc),a1
        rts

fn_onc_tbl:
        movea.l ptr_onc_tbl(pc),a0
        rts

fn_mission_tbl:
        movea.l ptr_mission_tbl(pc),a5
        rts

fn_onc_xy:
        movea.l ptr_onc_xy_tbl(pc),a1
        rts

; Extra Amiga .SBN aircraft models in slots $7d (MIRAGE) and $7e (MIG21)
; Safe: $41c6 + $7e*4 = $43be, strictly before $43c2.w!
F23_MOD_7D      equ     $0043ba
F23_MOD_7E      equ     $0043be
AC_MIRAGE_MOD   equ     $0b48c0+20*36+30
AC_MIG21_MOD    equ     $0b48c0+25*36+30

fn_extra_models:
        bsr.w   cam_ensure_lut
        move.l  ptr_mod_7d(pc),d0
        beq.s   .em_chk7e
        move.l  d0,F23_MOD_7D.w
        move.w  #23,AC_MIRAGE_MOD.l             ; $66 + 23 = $7d
.em_chk7e:
        move.l  ptr_mod_7e(pc),d0
        beq.s   .em_rts
        move.l  d0,F23_MOD_7E.w
        move.w  #24,AC_MIG21_MOD.l              ; $66 + 24 = $7e
.em_rts:
        rts

fn_restore_extra:
        bsr.w   cam_ensure_lut
        clr.l   F23_MOD_7D.w
        clr.l   F23_MOD_7E.w
        move.w  #16,AC_MIRAGE_MOD.l
        move.w  #10,AC_MIG21_MOD.l
        rts

; Copy staged FILES/F19CAR ($0ac000, 8 KB) -> resident $0a2000 (after RUNME+0x368 F1A load),
; then move staged thumbnail pack ($0b1000) -> CAM_SCRATCH ($0a7000) if preloaded at boot.
fn_init_car:
        lea     $0ac000.l,a0
        lea     $0a2000.l,a1
        move.w  #$07ff,d1
.cp:    move.l  (a0)+,(a1)+
        dbra    d1,.cp
        cmpi.w  #1,hdr_scratch_tag
        bne.s   .ic_done
        move.w  hdr_thumb_cnt(pc),d1
        beq.s   .ic_done
        lsl.w   #7,d1                           ; cnt * 128 longs = cnt * 512 B
        subq.w  #1,d1
        lea     $0b1000.l,a0
        lea     CAM_SCRATCH.l,a1
.cp_th: move.l  (a0)+,(a1)+
        dbra    d1,.cp_th
.ic_done:
        rts

; Clear left MFD (x=48..143, y=124..197, 48 B x 74 rows @ $dad2+$4d98) to ocean blue (idx 6)
; before running F23 MAP terrain rebuild ($045b82), preventing F3 Tactical bleed-through.
fn_map_clear:
        movem.l d0-d7/a0-a5,-(a7)
        movea.l $00dad2.l,a0
        lea     $4d98(a0),a0
        move.l  #$0000ffff,d0                   ; planes 0,1 (idx 6)
        move.l  #$ffff0000,d1                   ; planes 2,3 (idx 6)
        move.l  d0,d2
        move.l  d1,d3
        move.l  d0,d4
        move.l  d1,d5
        move.l  d0,d6
        movea.l d1,a1
        movea.l d0,a2
        movea.l d1,a3
        movea.l d0,a4
        movea.l d1,a5
        moveq   #73,d7                          ; 74 rows
.mc_lp:
        movem.l d0-d6/a1-a5,(a0)                ; 12 longs = 48 B (96 px)
        adda.w  #160,a0
        dbra    d7,.mc_lp
        movem.l (a7)+,d0-d7/a0-a5
        jmp     $045b82.l

; Single-pass mission picker replacing OV0 $0235d4..$0236ba (~40x faster).
; Precomputes theater/difficulty masks & target meta2 category once per target,
; collects matching indices on stack, bails early if Primary has 0 matches, and
; skips forbidden Secondary mission types (5..8) to eliminate wasted retries.
fn_pick_missions_fast:
        movem.l d0-d7/a0-a6,-(a7)
        moveq   #1,d2
        move.w  $2072.w,d0                      ; theater index (0..8)
        lsl.w   d0,d2                           ; d2 = theater bitmask
        moveq   #1,d3
        move.w  $2074.w,d0                      ; difficulty index
        lsl.w   d0,d3                           ; d3 = difficulty bitmask
        lea     $312c.w,a6                      ; Primary target struct
        moveq   #0,d7                           ; d7 = 0 (Primary), 1 (Secondary)
.pm_tgt:
        clr.w   4(a6)                           ; clear mission type w2
        move.w  2(a6),d0                        ; target site index
        add.w   d0,d0
        lea     $5378.w,a4
        adda.w  d0,a4
        move.w  $41a(a4),d0                     ; meta2 index
        andi.w  #$7f,d0
        add.w   d0,d0
        lea     $32e8.w,a4
        move.w  0(a4,d0.w),d1                   ; d1 = target category
        suba.w  #164,a7                         ; 82 x .w match buffer on stack
        movea.l a7,a2
        movea.l ptr_mission_tbl(pc),a5
        moveq   #0,d4                           ; mission index 0..81
        moveq   #0,d5                           ; match count
        moveq   #81,d6
.pm_lp:
        move.w  (a5),d0
        and.w   d2,d0
        beq.s   .pm_nx
        move.w  2(a5),d0
        and.w   d3,d0
        beq.s   .pm_nx
        cmp.w   6(a5),d1
        bne.s   .pm_nx
        tst.w   d7
        beq.s   .pm_add
        cmp.w   $3134.w,d4                      ; don't repeat Primary mission
        beq.s   .pm_nx
        cmpi.w  #5,4(a5)                        ; Secondary forbids types 5..8
        bge.s   .pm_nx
.pm_add:
        move.w  d4,(a2)+
        addq.w  #1,d5
.pm_nx:
        lea     12(a5),a5
        addq.w  #1,d4
        dbra    d6,.pm_lp
        tst.w   d5
        bne.s   .pm_pick
        adda.w  #164,a7
        tst.w   d7
        bne.s   .pm_done
        clr.w   $3146.w                         ; Primary 0 matches -> bail early
        bra.s   .pm_done
.pm_pick:
        move.w  d5,d0
        movem.l d2-d3/d7/a6,-(a7)
        jsr     $00e0f0.l                       ; rnd(d5) -> d0.w
        movem.l (a7)+,d2-d3/d7/a6
        add.w   d0,d0
        move.w  0(a7,d0.w),d4                   ; chosen mission index
        adda.w  #164,a7
        movea.l ptr_mission_tbl(pc),a5
        move.w  d4,d0
        mulu.w  #12,d0
        adda.w  d0,a5
        move.w  4(a5),4(a6)                     ; w2 = mission type
        move.w  d4,8(a6)                        ; mission index
        move.w  8(a5),6(a6)                     ; w4
        move.w  10(a5),d0                       ; w5
        ble.s   .pm_nxt
        lsl.w   #8,d0
        add.w   d0,6(a6)
.pm_nxt:
        lea     $3142.w,a6                      ; Secondary target struct
        addq.w  #1,d7
        cmpi.w  #2,d7
        bne.w   .pm_tgt
.pm_done:
        movem.l (a7)+,d0-d7/a0-a6
        rts

; Redirect OV0 $02386c (lea $2d92.w,a6; mulu.w #12,d0) to extended 82-entry table.
fn_mission_a6_02386c:
        movea.l ptr_mission_tbl(pc),a6
        mulu.w  #12,d0
        rts

cam_code_end:
