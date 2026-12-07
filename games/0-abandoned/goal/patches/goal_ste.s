; Goal! Atari STE Triple-Buffered Amiga Engine + DMA Audio (Stage 3, 100% PC-relative)
; Loaded at $1c0000..$1c3fff (max 16 KB) ONLY on Atari STE / Mega STE with >= 2 MB RAM.
; AMIGASND.SND resides at $1c4000..$1e0fff.
; AMIGAP0..7.BIN (active pitch) loads on demand at $1a0000..$1b7fff.
;
; 2 MB+ STE Match Arena ($168000..$1f8fff, strictly above Goal!'s $166d7e max Malloc):
;   $168000..$17a5ff : DB_A 448-line linear ring buffer (168 B/line, 75,264 B = $12600)
;   $17a600..$18cbff : DB_B 448-line linear ring buffer
;   $18cc00..$19f1ff : DB_C 448-line linear ring buffer
;   $1a0000..$1b7fff : Active AMIGAP<n>.BIN (Zoom 1 + Zoom 2 maps & 3bpp tiles + STE pal)
;   $1b8000..$1b8fff : Descriptors, STE_SPR_LIST, DB_STK_A/B/C
;   $1c0000..$1c3fff : GOALSTE.BIN
;   $1c4000..$1e0fff : AMIGASND.SND
;   $1e1000..$1f8fff : DB_SAV_A / DB_SAV_B / DB_SAV_C (3 x 32 KB save-under pools)

        org     0

GOAL_A5         equ     $0ed604
GOAL_SCR        equ     $0f8000

STE_ARENA_LO    equ     $158000         ; start of TOS-reserved STE arena (64 KB sprite cache)
STE_ARENA_HI    equ     $1f6000         ; end of TOS-reserved STE arena (below $1f8000 Physbase)
STE_SPR_CACHE   equ     $158000         ; 256 slots x 256 bytes = 64 KB ($158000..$167fff)

DB_RING_A       equ     $168000
DB_RING_B       equ     $17aa00
DB_RING_C       equ     $18d400         ; $12a00 = 76,288B each (448*168 + 1024B corkscrew)
RING_STRIDE     equ     168
RING_H          equ     224
RING_BYTES      equ     37632           ; 224 * 168

AMIGAP_BASE     equ     $1a0000
AP_PAL          equ     $1a0000         ; 8 words
AP_MW1          equ     $1a0010
AP_MH1          equ     $1a0012
AP_OX1          equ     $1a0014
AP_OY1          equ     $1a0016
AP_MW2          equ     $1a0018
AP_MH2          equ     $1a001a
AP_OX2          equ     $1a001c
AP_OY2          equ     $1a001e
AP_Z1_TILES     equ     $1a0020         ; .l offset from AMIGAP_BASE
AP_Z2_MAP       equ     $1a0024         ; .l offset from AMIGAP_BASE
AP_Z2_TILES     equ     $1a0028         ; .l offset from AMIGAP_BASE
AP_Z1_MAP       equ     $1a0030

DB_DESC_A       equ     $1b8000
DB_DESC_B       equ     $1b8020
DB_DESC_C       equ     $1b8040
DB_RAD_A        equ     $1b8060         ; 3 x 16B Radar V-line restore descriptors

; Radar descriptor fields (16 bytes per buffer)
DBR_CNT         equ     0               ; .w (V-line restore count)
DBR_STK         equ     4               ; .l (DB_RV_STK_A/B/C)
DBR_DOT_CNT     equ     8               ; .w (Dot restore count)
DBR_DOT_SAV     equ     12              ; .l (DB_DOT_SAV_A/B/C)

; Descriptor fields (32 bytes per buffer)
DBD_RING        equ     0               ; .l
DBD_SAV         equ     4               ; .l
DBD_STK         equ     8               ; .l
DBD_TX          equ     12              ; .w
DBD_TY          equ     14              ; .w
DBD_ZOOM        equ     16              ; .w
DBD_SCNT        equ     18              ; .w
DBD_START       equ     20              ; .l
DBD_HSCR        equ     24              ; .w
DBD_LINEWID     equ     26              ; .w
DBD_SP_CNT      equ     28              ; .w (sparse Radar/HUD restore count)

STE_SPR_LIST    equ     $1b8100         ; 32 x 16 bytes (x.w, y.w, h.w, pad.w, src.l, pad.l)
DB_STK_A        equ     $1b8400         ; 128 x 12 bytes (dst.l, sav.l, w_words.w, h.w)
DB_STK_B        equ     $1b8a00
DB_STK_C        equ     $1b9000
STE_MSK_BUF     equ     $1b9800         ; 48B sprite mask buffer (24 rows x 2B)
DB_RV_STK_A     equ     $1b9900         ; 16 x 12B Radar V-line restore records
DB_RV_STK_B     equ     $1b9a00
DB_RV_STK_C     equ     $1b9b00
STE_RLINE_H     equ     $1b9c00         ; max 12 x 6B scaled H-lines (x1, y, x2)
STE_RLINE_V     equ     $1b9c80         ; max 12 x 6B scaled V-lines (x, y1, y2)
STE_Y168_TBL    equ     $1b9d00         ; 224 words: y * RING_STRIDE ($1b9d00..$1b9ebf)
STE_RAD_DIV_TBL equ     $1b9f00         ; 512 words: (i * 4) / scale ($1b9f00..$1ba2ff)
STE_HUD_LIST    equ     $1ba300         ; max 160 x 10B sparse HUD entries ($1ba300..$1ba93f)
DB_DOT_SAV_A    equ     $1ba940         ; 25 x 20B dot save-under ($1ba940..$1bab33)
DB_DOT_SAV_B    equ     $1bab40         ; 25 x 20B dot save-under ($1bab40..$1bad33)
DB_DOT_SAV_C    equ     $1bad40         ; 25 x 20B dot save-under ($1bad40..$1baf33)

DB_SAV_A        equ     $1e1000
DB_SAV_B        equ     $1e7000
DB_SAV_C        equ     $1ed000         ; ends at $1f3000, strictly below $1f8000 Physbase!
DB_RAD_SAV_OFF  equ     $3400           ; 3 KB slot for Radar V-line save (max ~2000 B)
DB_SP_SAV_OFF   equ     $4000           ; upper 8 KB of each 24 KB DB_SAV pool (max 682 x 12B)

; STE Blitter registers
BLT_SRC_XINC    equ     $ffff8a20
BLT_SRC_YINC    equ     $ffff8a22
BLT_SRC_ADDR    equ     $ffff8a24
BLT_ENDMASK1    equ     $ffff8a28
BLT_ENDMASK2    equ     $ffff8a2a
BLT_ENDMASK3    equ     $ffff8a2c
BLT_DST_XINC    equ     $ffff8a2e
BLT_DST_YINC    equ     $ffff8a30
BLT_DST_ADDR    equ     $ffff8a32
BLT_XCOUNT      equ     $ffff8a36
BLT_YCOUNT      equ     $ffff8a38
BLT_HOP         equ     $ffff8a3a
BLT_OP          equ     $ffff8a3b
BLT_LINE        equ     $ffff8a3c
BLT_SKEW        equ     $ffff8a3d

; ---------------------------------------------------------------------------
; Header & Fixed State Variables (all accessed PC-relatively via a3 = ste_entry)
; ---------------------------------------------------------------------------
ste_entry:
        bra.w   ste_boot_install        ; +$00 (4 bytes)

STE_SND_BASE:   dc.l    0               ; +$04: base + $4000 (AMIGASND.SND)
STE_SCRIPT_ST:  dc.l    0               ; +$08: start of current SFX script
STE_SCRIPT_PTR: dc.l    0               ; +$0c: current script word pointer
STE_DMA_CNT:    dc.w    0               ; +$10: DMA trigger counter
STE_REPEAT_CNT: dc.w    0               ; +$12: negative repeat counter
STE_ORIG_VBL:   dc.l    0               ; +$14: saved $70.w VBL vector
STE_VBL_HOOKED: dc.w    0               ; +$18: 1 = $70.w hooked
STE_SND_STOP:   dc.w    0               ; +$1a: 1 = stop DMA on next VBL
STE_FLIP_CNT:   dc.w    0               ; +$1c: VBL frame flip counter
STE_IN_MATCH:   dc.w    0               ; +$1e: 1 = active STE match renderer
STE_PITCH_IDX:  dc.w    0               ; +$20: loaded AMIGAP<n>.BIN index (0..7)
STE_LAST_ZOOM:  dc.w    0               ; +$22: last rendered zoom (0/1)
STE_SPR_CNT:    dc.w    0               ; +$24: queued sprites this frame
STE_DRAW_IDX:   dc.w    0               ; +$26: next ring buffer to draw (0..2)
STE_DISP_IDX:   dc.w    -1              ; +$28: currently displayed buffer (0..2 or -1)
STE_PEND_IDX:   dc.w    -1              ; +$2a: buffer queued in VBASE for next VSync (-1 = none)
STE_NEW_FRAME:  dc.w    0               ; +$2c: 1 = new frame completed for STE_SHOW_IDX
STE_SAV_PTR:    dc.l    0               ; +$2e: current save-under write ptr
STE_STK_PTR:    dc.l    0               ; +$32: current restore stack write ptr
STE_CUR_SCNT:   dc.w    0               ; +$36: current restore record count
STE_LAST_SCNT:  dc.w    0               ; +$38: last frame's queued sprite count
STE_RAD_CNT:    dc.w    0               ; +$3a: sparse Radar entry count
STE_HUD_CNT:    dc.w    0               ; +$3c: sparse HUD entry count
STE_RAD_TICK:   dc.w    0               ; +$3e: Radar rescan throttle
STE_HUD_TICK:   dc.w    0               ; +$40: HUD rescan throttle
STE_RAD_LAST_XY: dc.l   -1              ; +$42: last (-$12d0, -$12ce) pair
STE_CUR_RAD:    dc.l    0               ; +$46: current DB_RAD descriptor ptr
STE_SHOW_IDX:   dc.w    -1              ; +$4a: newest completed buffer (0..2 or -1)
STE_PEND_HSCR:  dc.w    0               ; +$4c: hscr matching STE_PEND_IDX
STE_RAD_KEY1:   dc.l    -1              ; +$4e: cached -$12d0(a5).l (rx|ry)
STE_RAD_KEY2:   dc.l    -1              ; +$52: cached scale|horiz
STE_RAD_HCNT:   dc.w    0               ; +$56: cached H-line count
STE_RAD_VCNT:   dc.w    0               ; +$58: cached V-line count
STE_RAD_INV:    dc.w    0               ; +$5a: 65536 / scale divisor
STE_KBD_IOREC:  dc.l    0               ; +$5c: XBIOS Iorec(1) ptr for 44-cycle Cconis
STE_HUD_LAST_CLK: dc.w  -1              ; +$60: last GOAL_A5-$20f8 clock value
STE_CTRL_CNT:   dc.w    0               ; +$62: queued human-control underlines (0..2)
STE_CTRL_BUF:   ds.w    8               ; +$64: 2 x (x.w, y.w, zoom.w, pad.w)
STE_VBL_SEQ:    dc.w    0               ; +$74: monotonic VBL counter
STE_LAST_VBL:   dc.w    0               ; +$76: last VBL seen by ste_present_sup

; ---------------------------------------------------------------------------
; ste_boot_install (User mode, a0 = $1c0000)
; ---------------------------------------------------------------------------
ste_boot_install:
        movem.l d0-d7/a0-a3,-(sp)
        lea     ste_entry(pc),a3
        move.l  a0,d0
        add.l   #$4000,d0
        move.l  d0,STE_SND_BASE-ste_entry(a3)

        move.w  #1,-(sp)                ; XBIOS Iorec(1) = IKBD/MIDI input buffer
        move.w  #14,-(sp)
        trap    #14
        addq.l  #4,sp
        move.l  d0,STE_KBD_IOREC-ste_entry(a3)

        ; Reserve STE arena ($158000..$1f5fff) from TOS Malloc() so Goal! never collides
        move.l  #-1,-(sp)
        move.w  #$48,-(sp)              ; Malloc(-1) = largest free block
        trap    #1
        addq.l  #6,sp
        move.l  d0,d4
        ble.w   .skip_patch

        move.l  d4,-(sp)
        move.w  #$48,-(sp)              ; Malloc(d4) -> d5 = base
        trap    #1
        addq.l  #6,sp
        move.l  d0,d5
        beq.w   .skip_patch

        move.l  d5,d0
        add.l   d4,d0                   ; end = base + d4
        cmpi.l  #STE_ARENA_LO,d5
        bhs.w   .free_probe_fail
        cmpi.l  #STE_ARENA_HI,d0
        blo.w   .free_probe_fail

        move.l  d5,-(sp)
        move.w  #$49,-(sp)              ; Mfree(base)
        trap    #1
        addq.l  #6,sp

        move.l  #STE_ARENA_LO,d0
        sub.l   d5,d0
        andi.l  #$fffffffc,d0           ; spacer_size = (STE_ARENA_LO - base) & ~3
        move.l  d0,-(sp)
        move.w  #$48,-(sp)              ; Malloc(spacer_size) -> d6
        trap    #1
        addq.l  #6,sp
        move.l  d0,d6
        beq.w   .skip_patch

        move.l  #(STE_ARENA_HI-STE_ARENA_LO),-(sp)
        move.w  #$48,-(sp)              ; Malloc($9e000) -> d7 owns $158000..$1f5fff!
        trap    #1
        addq.l  #6,sp
        move.l  d0,d7

        move.l  d6,-(sp)
        move.w  #$49,-(sp)              ; Mfree(spacer) -> returns ~$347 KB below $158000
        trap    #1
        addq.l  #6,sp

        tst.l   d7
        beq.w   .skip_patch
        cmpi.l  #STE_ARENA_LO,d7
        bhi.w   .skip_patch

        ; Load AMIGASND.SND -> base + $4000 ($1c4000)
        clr.w   -(sp)
        pea     fn_snd(pc)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        move.w  d0,d3
        bmi.s   .skip_patch
        move.l  STE_SND_BASE-ste_entry(a3),-(sp)
        move.l  #$1d000,-(sp)
        move.w  d3,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d4
        move.w  d3,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        tst.l   d4
        bmi.s   .skip_patch

        pea     ste_patch_init(pc)
        move.w  #38,-(sp)               ; XBIOS Supexec
        trap    #14
        addq.l  #6,sp
.skip_patch:
        movem.l (sp)+,d0-d7/a0-a3
        rts

.free_probe_fail:
        move.l  d5,-(sp)
        move.w  #$49,-(sp)
        trap    #1
        addq.l  #6,sp
        bra.s   .skip_patch

fn_snd: dc.b    "AMIGASND.SND",0
fn_pit: dc.b    "AMIGAP0.BIN",0
        even

; ---------------------------------------------------------------------------
; ste_patch_init (Supervisor mode via Supexec): patch PROG & hook $70.w
; ---------------------------------------------------------------------------
ste_patch_init:
        lea     ste_entry(pc),a3

        ; Stage 2 Audio hooks
        lea     $0cb65a.l,a0            ; init_sfx
        move.w  #$4ef9,(a0)+
        lea     ste_init_sfx(pc),a1
        move.l  a1,(a0)

        lea     $0cb696.l,a0            ; play_sfx_if_idle
        move.w  #$4ef9,(a0)+
        lea     ste_play_if_idle(pc),a1
        move.l  a1,(a0)

        lea     $0cb69e.l,a0            ; play_sfx
        move.w  #$4ef9,(a0)+
        lea     ste_play_sfx(pc),a1
        move.l  a1,(a0)

        lea     $0cb730.l,a0            ; stop_sfx
        move.w  #$4ef9,(a0)+
        lea     ste_stop_sfx(pc),a1
        move.l  a1,(a0)

        ; Stage 3 Video hooks (A5 jump table at $0ed604 + offset)
        lea     $0e5696.l,a0            ; -0x7f6e(a5): load_pitch
        move.w  #$4ef9,(a0)+
        lea     ste_load_pitch(pc),a1
        move.l  a1,(a0)

        lea     $0c5b0e.l,a0            ; match_start (replaces Timer B install)
        move.w  #$4ef9,(a0)+
        lea     ste_match_start(pc),a1
        move.l  a1,(a0)

        lea     $0e56b4.l,a0            ; -0x7f50(a5): match_cleanup
        move.w  #$4ef9,(a0)+
        lea     ste_match_cleanup(pc),a1
        move.l  a1,(a0)

        move.l  #$60000132,$0c6010.l    ; skip ST line-erase -> $0c6144 (keep camera update!)
        move.l  #$60000168,$0c61d8.l    ; skip ST line-draw  -> $0c6342 (keep -2ce4/-2ce0 copy!)
        move.w  #$4e75,$0c5b50.l        ; disable Goal!'s mowed-grass Timer B VBL routine
        move.w  #$6032,$0d55b8.l        ; skip Timer B raster-beam abort -> $0d55ec (all 22 players!)
        move.w  #$4e75,$0d3a9c.l        ; disable Goal!'s software Radar lines on Physbase
        move.w  #$4e75,$0d3f1a.l        ; disable Goal!'s software Radar dots on Physbase

        lea     $0e1d7a.l,a0            ; replace TRAP #1 Cconis with 44-cycle Iorec(1) check
        move.w  #$4eb9,(a0)+
        lea     ste_fast_cconis(pc),a1
        move.l  a1,(a0)+
        move.w  #$4e71,(a0)

        lea     $0e5720.l,a0            ; -0x7ee4(a5): draw_sprite_init
        move.w  #$4ef9,(a0)+
        lea     ste_queue_sprite(pc),a1
        move.l  a1,(a0)

        lea     $0e572c.l,a0            ; -0x7ed8(a5): draw_sprite
        move.w  #$4ef9,(a0)+
        lea     ste_queue_sprite(pc),a1
        move.l  a1,(a0)

        lea     $0e5726.l,a0            ; -0x7ede(a5): erase_sprite
        move.w  #$4ef9,(a0)+
        lea     ste_rts(pc),a1
        move.l  a1,(a0)

        lea     $0e5756.l,a0            ; -0x7eae(a5): draw_ball_shadow
        move.w  #$4ef9,(a0)+
        lea     ste_queue_ball(pc),a1
        move.l  a1,(a0)

        lea     $0e575c.l,a0            ; -0x7ea8(a5): draw_ball_shadow 2
        move.w  #$4ef9,(a0)+
        lea     ste_queue_ball(pc),a1
        move.l  a1,(a0)

        lea     $0e56ba.l,a0            ; -0x7f4a(a5): wait_vbl / frame present
        move.w  #$4ef9,(a0)+
        lea     ste_frame_present(pc),a1
        move.l  a1,(a0)

        lea     $0e5b6a.l,a0            ; -0x7a9a(a5): draw_ctrl_line (human underline)
        move.w  #$4ef9,(a0)+
        lea     ste_queue_ctrl_line(pc),a1
        move.l  a1,(a0)

        tst.w   STE_VBL_HOOKED-ste_entry(a3)
        bne.s   .vbl_done
        move.w  sr,d0
        move.w  #$2700,sr
        move.l  $70.w,STE_ORIG_VBL-ste_entry(a3)
        lea     ste_vbl_audio(pc),a0
        move.l  a0,$70.w
        move.w  #1,STE_VBL_HOOKED-ste_entry(a3)
        move.w  d0,sr
.vbl_done:
        rts

ste_rts:
        rts

; 44-cycle Cconis replacement via XBIOS Iorec(1)
ste_fast_cconis:
        movea.l STE_KBD_IOREC(pc),a0
        move.w  6(a0),d0                ; head
        sub.w   8(a0),d0                ; tail
        sne     d0
        ext.w   d0
        rts

; ===========================================================================
; STAGE 2: STE DMA AUDIO
; ===========================================================================
ste_init_sfx:
        move.w  #1,-$5ad8(a5)
        clr.w   -$2924(a5)
        clr.w   -$2922(a5)
        rts

ste_play_if_idle:
        tst.w   -$2924(a5)
        beq.s   ste_play_sfx
        rts

ste_play_sfx:
        tst.w   -$5ada(a5)
        bne.s   .ret
        movem.l d0-d4/a0-a3,-(sp)
        move.w  sr,d3
        move.w  #$2700,sr

        lea     ste_entry(pc),a3
        clr.w   STE_SND_STOP-ste_entry(a3)
        move.l  a2,STE_SCRIPT_ST-ste_entry(a3)
        move.l  a2,STE_SCRIPT_PTR-ste_entry(a3)
        clr.w   STE_REPEAT_CNT-ste_entry(a3)
        move.w  #1,-$2924(a5)

        clr.b   $ffff8901.w
        bsr.s   ste_step_script

        move.w  d3,sr
        movem.l (sp)+,d0-d4/a0-a3
.ret:
        rts

ste_stop_sfx:
        move.l  a3,-(sp)
        lea     ste_entry(pc),a3
        move.w  #1,STE_SND_STOP-ste_entry(a3)
        clr.l   STE_SCRIPT_PTR-ste_entry(a3)
        clr.w   -$2924(a5)
        clr.w   -$2922(a5)
        movea.l (sp)+,a3
        rts

ste_step_script:
        movea.l STE_SCRIPT_PTR-ste_entry(a3),a0
        move.l  a0,d0
        beq.w   .stop
        moveq   #8,d4
.next:
        subq.w  #1,d4
        blt.w   .stop
        addq.w  #1,STE_REPEAT_CNT-ste_entry(a3)
        blt.s   .read_word
        addq.l  #2,STE_SCRIPT_PTR-ste_entry(a3)
.read_word:
        move.w  (a0),d0
        beq.w   .stop
        bmi.w   .neg
        cmp.w   #200,d0
        bge.s   .adv
        cmp.w   #130,d0
        bge.s   .adv
        cmp.w   #100,d0
        blt.s   .norm
        sub.w   #101,d0
        bra.s   .play
.norm:
        subq.w  #1,d0
.play:
        cmp.w   #17,d0
        bhs.s   .stop
        lsl.w   #3,d0
        movea.l STE_SND_BASE-ste_entry(a3),a1
        move.l  0(a1,d0.w),d1
        move.l  4(a1,d0.w),d2
        beq.s   .adv
        add.l   a1,d1
        add.l   d1,d2

        clr.b   $ffff8901.w
        move.b  d1,$ffff8907.w
        lsr.l   #8,d1
        move.b  d1,$ffff8905.w
        lsr.w   #8,d1
        move.b  d1,$ffff8903.w

        move.b  d2,$ffff8913.w
        lsr.l   #8,d2
        move.b  d2,$ffff8911.w
        lsr.w   #8,d2
        move.b  d2,$ffff890f.w

        move.b  #$81,$ffff8921.w
        move.b  #$01,$ffff8901.w
        addq.w  #1,STE_DMA_CNT-ste_entry(a3)
        rts

.adv:
        movea.l STE_SCRIPT_PTR-ste_entry(a3),a0
        bra.w   .next

.neg:
        cmp.w   #-1,d0
        beq.s   .loop
        move.w  d0,STE_REPEAT_CNT-ste_entry(a3)
        movea.l STE_SCRIPT_PTR-ste_entry(a3),a0
        bra.w   .next

.loop:
        movea.l STE_SCRIPT_ST-ste_entry(a3),a0
        move.l  a0,STE_SCRIPT_PTR-ste_entry(a3)
        bra.w   .next

.stop:
        clr.b   $ffff8901.w
        clr.l   STE_SCRIPT_PTR-ste_entry(a3)
        clr.w   GOAL_A5-$2924.l
        clr.w   GOAL_A5-$2922.l
        rts

; ===========================================================================
; STAGE 3: VBL HANDLER (DMA Audio + Triple-Buffered Shifter Flip & Palette)
; ===========================================================================
ste_vbl_audio:
        movem.l d0-d4/a0-a3,-(sp)
        lea     ste_entry(pc),a3
        addq.w  #1,STE_VBL_SEQ-ste_entry(a3)

        ; 1. DMA stop / script step
        tst.w   STE_SND_STOP-ste_entry(a3)
        beq.s   .chk_active
        clr.w   STE_SND_STOP-ste_entry(a3)
        clr.b   $ffff8901.w
.chk_active:
        tst.w   $0eace0.l               ; active (-$2924(a5))?
        beq.s   .chk_flip
        btst    #0,$ffff8901.w
        bne.s   .chk_flip
        bsr.w   ste_step_script

.chk_flip:
        tst.w   STE_IN_MATCH-ste_entry(a3)
        beq.w   .vbl_done

        ; Step 1: Apply HSCR/LINEWID & palette for STE_PEND_IDX (the VBASE GSTMCU just latched!)
        move.w  STE_PEND_IDX-ste_entry(a3),d0
        bmi.s   .chk_show
        move.w  d0,STE_DISP_IDX-ste_entry(a3)
        move.w  STE_PEND_HSCR-ste_entry(a3),d1
        beq.s   .vbl_h0
        clr.b   $ffff820f.w
        move.b  d1,$ffff8265.w
        bra.s   .vbl_pal
.vbl_h0:
        move.b  #4,$ffff820f.w
        clr.b   $ffff8265.w
.vbl_pal:
        ; Palette 0..7 = Amiga pitch palette (AP_PAL)
        lea     AP_PAL.l,a1
        lea     $ffff8240.w,a2
        move.l  (a1)+,(a2)+
        move.l  (a1)+,(a2)+
        move.l  (a1)+,(a2)+
        move.l  (a1)+,(a2)+

        ; Palette 8..15 = Goal! sprite/HUD palette from $4cc2(a5) (converted >>1 & $777)
        move.w  #$0000,(a2)+            ; color 8 = black (shadow)
        lea     GOAL_A5+$4cc2+2.l,a1    ; colors 1..7 -> 9..15
        moveq   #6,d0
.pal_loop:
        move.w  (a1)+,d1
        lsr.w   #1,d1
        and.w   #$0777,d1
        move.w  d1,(a2)+
        dbra    d0,.pal_loop

.chk_show:
        ; Step 2: Queue newest completed buffer (STE_SHOW_IDX) into VBASE ONLY for next VSync!
        move.w  STE_SHOW_IDX-ste_entry(a3),d0
        bmi.s   .vbl_done
        move.w  d0,STE_PEND_IDX-ste_entry(a3)
        lsl.w   #5,d0                   ; * 32
        lea     DB_DESC_A.l,a0
        adda.w  d0,a0
        move.w  DBD_HSCR(a0),STE_PEND_HSCR-ste_entry(a3)

        move.l  DBD_START(a0),d1
        swap    d1
        move.b  d1,$ffff8201.w          ; HI first! (writing HI/MID clears LO on STE)
        swap    d1
        ror.w   #8,d1
        move.b  d1,$ffff8203.w          ; MID
        ror.w   #8,d1
        move.b  d1,$ffff820d.w          ; LO last!

        tst.w   STE_NEW_FRAME-ste_entry(a3)
        beq.s   .vbl_done
        clr.w   STE_NEW_FRAME-ste_entry(a3)
        addq.w  #1,STE_FLIP_CNT-ste_entry(a3)

.vbl_done:
        movem.l (sp)+,d0-d4/a0-a3
        move.l  STE_ORIG_VBL(pc),-(sp)
        rts

; ===========================================================================
; STAGE 3: MATCH LIFECYCLE & SPRITE QUEUEING HOOKS
; ===========================================================================

; Called at -0x7f6e(a5) in User mode (a0 = pitch name)
ste_load_pitch:
        movem.l d1-d4/a0-a3,-(sp)
        jsr     $0c58ec.l               ; original pitch setup (sets -$6cc8(a5), etc.)
        lea     ste_entry(pc),a3
        move.w  -$378c(a5),d0
        and.w   #7,d0
        move.w  d0,STE_PITCH_IDX-ste_entry(a3)

        lea     fn_pit(pc),a0
        add.b   #'0',d0
        move.b  d0,6(a0)                ; "AMIGAP<n>.BIN"

        clr.w   -(sp)
        pea     (a0)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        move.w  d0,d3
        bmi.s   .done
        pea     AMIGAP_BASE.l
        move.l  #$18000,-(sp)
        move.w  d3,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.w  d3,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
.done:
        moveq   #0,d0
        movem.l (sp)+,d1-d4/a0-a3
        rts

; Called at $0c5b0e (replaces Timer B install) in User mode
ste_match_start:
        movem.l d0-d2/a0-a3,-(sp)
        pea     ste_match_start_sup(pc)
        move.w  #38,-(sp)               ; XBIOS Supexec
        trap    #14
        addq.l  #6,sp
        movem.l (sp)+,d0-d2/a0-a3
        rts

ste_match_start_sup:
        lea     ste_entry(pc),a3
        clr.b   $fffffa1b.w             ; disable Timer B completely!
        bclr.b  #0,$fffffa07.w
        bclr.b  #0,$fffffa13.w

        ; Init DB_A, DB_B, DB_C descriptors
        lea     DB_DESC_A.l,a0
        move.l  #DB_RING_A,DBD_RING(a0)
        move.l  #DB_SAV_A,DBD_SAV(a0)
        move.l  #DB_STK_A,DBD_STK(a0)
        bsr.w   .init_one_db

        lea     DB_DESC_B.l,a0
        move.l  #DB_RING_B,DBD_RING(a0)
        move.l  #DB_SAV_B,DBD_SAV(a0)
        move.l  #DB_STK_B,DBD_STK(a0)
        bsr.w   .init_one_db

        lea     DB_DESC_C.l,a0
        move.l  #DB_RING_C,DBD_RING(a0)
        move.l  #DB_SAV_C,DBD_SAV(a0)
        move.l  #DB_STK_C,DBD_STK(a0)
        bsr.w   .init_one_db

        clr.w   STE_DRAW_IDX-ste_entry(a3)
        move.w  #-1,STE_DISP_IDX-ste_entry(a3)
        move.w  #-1,STE_PEND_IDX-ste_entry(a3)
        move.w  #-1,STE_SHOW_IDX-ste_entry(a3)
        clr.w   STE_PEND_HSCR-ste_entry(a3)
        clr.w   STE_NEW_FRAME-ste_entry(a3)
        clr.w   STE_SPR_CNT-ste_entry(a3)
        clr.w   STE_FLIP_CNT-ste_entry(a3)
        clr.w   STE_RAD_CNT-ste_entry(a3)
        clr.w   STE_HUD_CNT-ste_entry(a3)
        clr.w   STE_RAD_TICK-ste_entry(a3)
        clr.w   STE_HUD_TICK-ste_entry(a3)
        move.l  #-1,STE_RAD_LAST_XY-ste_entry(a3)
        move.l  #-1,STE_RAD_KEY1-ste_entry(a3)
        move.l  #-1,STE_RAD_KEY2-ste_entry(a3)
        clr.w   STE_RAD_HCNT-ste_entry(a3)
        clr.w   STE_RAD_VCNT-ste_entry(a3)
        move.w  #-1,STE_HUD_LAST_CLK-ste_entry(a3)
        clr.w   STE_CTRL_CNT-ste_entry(a3)
        move.w  STE_VBL_SEQ-ste_entry(a3),STE_LAST_VBL-ste_entry(a3)
        clr.w   DB_RAD_A+DBR_CNT.l
        move.l  #DB_RV_STK_A,DB_RAD_A+DBR_STK.l
        clr.w   DB_RAD_A+DBR_DOT_CNT.l
        move.l  #DB_DOT_SAV_A,DB_RAD_A+DBR_DOT_SAV.l
        clr.w   DB_RAD_A+16+DBR_CNT.l
        move.l  #DB_RV_STK_B,DB_RAD_A+16+DBR_STK.l
        clr.w   DB_RAD_A+16+DBR_DOT_CNT.l
        move.l  #DB_DOT_SAV_B,DB_RAD_A+16+DBR_DOT_SAV.l
        clr.w   DB_RAD_A+32+DBR_CNT.l
        move.l  #DB_RV_STK_C,DB_RAD_A+32+DBR_STK.l
        clr.w   DB_RAD_A+32+DBR_DOT_CNT.l
        move.l  #DB_DOT_SAV_C,DB_RAD_A+32+DBR_DOT_SAV.l

        ; Invalidate 256-slot sprite cache keys at match start
        lea     STE_SPR_CACHE.l,a0
        move.w  #255,d0
.clr_sc:
        clr.l   (a0)
        lea     256(a0),a0
        dbra    d0,.clr_sc

        ; Clear all 3 ring buffers ($168000..$19fdff = $37e00 B) once via Blitter so plane 3 stays 0
        move.w  #$ffff,BLT_ENDMASK1.w
        move.w  #$ffff,BLT_ENDMASK2.w
        move.w  #$ffff,BLT_ENDMASK3.w
        move.w  #2,BLT_DST_XINC.w
        move.w  #2,BLT_DST_YINC.w
        move.l  #DB_RING_A,BLT_DST_ADDR.w
        move.w  #256,BLT_XCOUNT.w
        move.w  #447,BLT_YCOUNT.w       ; 256 * 447 * 2 = 228,864 B = $37e00
        move.b  #2,BLT_HOP.w
        clr.b   BLT_OP.w                ; OP = 0 (all zeroes)
        clr.b   BLT_SKEW.w
        move.b  #$c0,BLT_LINE.w

        ; Clear Physbase HUD band (rows 168..183) so stale menu/boot pixels never inflate STE_HUD_CNT
        movea.l GOAL_A5+$499e.l,a0
        adda.w  #168*160,a0
        move.l  a0,BLT_DST_ADDR.w
        move.w  #80,BLT_XCOUNT.w
        move.w  #16,BLT_YCOUNT.w
        move.b  #$c0,BLT_LINE.w

        ; Build STE_Y168_TBL (224 words: 0, 168, 336, ..., 223*168)
        lea     STE_Y168_TBL.l,a0
        moveq   #0,d0
        move.w  #223,d1
.y168_lp:
        move.w  d0,(a0)+
        add.w   #RING_STRIDE,d0
        dbra    d1,.y168_lp

        move.w  #1,STE_IN_MATCH-ste_entry(a3)
        rts

.init_one_db:
        move.w  #-1,DBD_TX(a0)
        move.w  #-1,DBD_TY(a0)
        move.w  #-1,DBD_ZOOM(a0)
        clr.w   DBD_SCNT(a0)
        clr.w   DBD_SP_CNT(a0)
        move.l  DBD_RING(a0),DBD_START(a0)
        clr.w   DBD_HSCR(a0)
        move.w  #4,DBD_LINEWID(a0)
        rts

; Called at -0x7f50(a5) in User mode
ste_match_cleanup:
        movem.l d0-d2/a0-a3,-(sp)
        lea     ste_entry(pc),a3
        clr.w   STE_IN_MATCH-ste_entry(a3)
        move.w  #-1,STE_SHOW_IDX-ste_entry(a3)
        move.w  #-1,STE_PEND_IDX-ste_entry(a3)
        clr.w   STE_NEW_FRAME-ste_entry(a3)
        pea     ste_restore_hw(pc)
        move.w  #38,-(sp)
        trap    #14
        addq.l  #6,sp
        movem.l (sp)+,d0-d2/a0-a3
        jmp     $0c5ab2.l

ste_restore_hw:
        move.l  GOAL_A5+$499e.l,d0
        swap    d0
        move.b  d0,$ffff8201.w
        swap    d0
        ror.w   #8,d0
        move.b  d0,$ffff8203.w
        ror.w   #8,d0
        move.b  d0,$ffff820d.w
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
        lea     GOAL_A5+$4cc2.l,a0
        lea     $ffff8240.w,a1
        moveq   #15,d0
.rest_pal:
        move.w  (a0)+,d1
        lsr.w   #1,d1
        and.w   #$0777,d1
        move.w  d1,(a1)+
        dbra    d0,.rest_pal
        rts

; Called at -0x7ee4(a5) & -0x7ed8(a5): d0=x, d1=y, d2=sprite_idx
ste_queue_sprite:
        tst.w   -$6cca(a5)              ; Zoom 2?
        bne.s   .z2
        cmp.w   #$12f,d0
        bhs.s   .out
        cmp.w   #$af,d1
        bhs.s   .out
        move.l  #1,(a0)                 ; mark drawn so 32px-wide keeper halves also queue
        movem.l d0-d3/a0-a3,-(sp)
        moveq   #24,d2
        bra.s   .push
.z2:
        cmp.w   #$277,d0
        bhs.s   .out
        cmp.w   #$183,d1
        bhs.s   .out
        move.l  #1,(a0)
        movem.l d0-d3/a0-a3,-(sp)
        lsr.w   #1,d0
        lsr.w   #1,d1
        moveq   #12,d2
.push:
        lea     ste_entry(pc),a3
        move.w  STE_SPR_CNT-ste_entry(a3),d3
        cmp.w   #32,d3
        bhs.s   .pop
        addq.w  #1,STE_SPR_CNT-ste_entry(a3)
        lsl.w   #4,d3
        lea     STE_SPR_LIST.l,a0
        adda.w  d3,a0
        move.w  d0,(a0)+                ; x
        move.w  d1,(a0)+                ; y
        move.w  d2,(a0)+                ; h (24 or 12)
        clr.w   (a0)+
        move.l  8(sp),d2                ; original d2 = sprite_idx
        lsl.w   #2,d2
        movea.l -$2bf6(a5),a1
        move.l  0(a1,d2.w),(a0)         ; src ptr
.pop:
        movem.l (sp)+,d0-d3/a0-a3
        rts
.out:
        clr.l   (a0)
        rts

; Called at -0x7eae(a5) & -0x7ea8(a5): draw ball shadow (when airborne) + actual ball
ste_queue_ball:
        movem.l d0-d5/a0-a3,-(sp)
        move.w  -$2bc0(a5),d0
        move.w  -$2bbc(a5),d1
        sub.w   -$2ce4(a5),d0
        sub.w   -$2ce0(a5),d1
        tst.w   -$6cc8(a5)
        beq.s   .no_exg
        exg     d0,d1
.no_exg:
        move.w  d0,d4                   ; save screen-relative ball X
        move.w  d1,d5                   ; save screen-relative ball Y
        lea     ste_entry(pc),a3

        ; --- Part 1: Ball Shadow (when airborne: -$2bca(a5) <= 0 and ball_z/2 >= 4) ---
        tst.w   -$2bca(a5)
        bgt.s   .do_ball
        move.w  #$ffff,-$2bca(a5)
        move.w  -$2bb8(a5),d3
        asr.w   #1,d3
        move.w  d3,-$2bd0(a5)
        cmp.w   #4,d3
        blt.s   .do_ball
        add.w   d3,d0
        sub.w   d3,d1
        subq.w  #8,d0
        subq.w  #8,d1
        movea.l -$5ee0(a5),a2
        lea     $10(a2),a2
        tst.w   -$6cca(a5)
        beq.s   .z1_shad
        asr.w   #1,d0
        asr.w   #1,d1
        lea     $12(a2),a2
        subq.w  #2,d1
        moveq   #6,d2
        bra.s   .clip_shad
.z1_shad:
        moveq   #10,d2
.clip_shad:
        addq.w  #5,d1                   ; match $320(a1) = +5 lines offset
        cmp.w   #$12f,d0
        bhs.s   .do_ball
        cmp.w   #$b7,d1
        bhs.s   .do_ball
        move.w  STE_SPR_CNT-ste_entry(a3),d3
        cmp.w   #32,d3
        bhs.s   .do_ball
        addq.w  #1,STE_SPR_CNT-ste_entry(a3)
        lsl.w   #4,d3
        lea     STE_SPR_LIST.l,a0
        adda.w  d3,a0
        move.w  d0,(a0)+
        move.w  d1,(a0)+
        move.w  d2,(a0)+
        clr.w   (a0)+
        lea     $258(a2),a2
        move.l  a2,(a0)

        ; --- Part 2: Actual Ball (ALWAYS drawn, matches $0ca150..$0ca7e6) ---
.do_ball:
        move.w  d4,d0                   ; bx
        move.w  d5,d1                   ; by
        move.w  -$2bb8(a5),d2
        move.w  d2,d3
        asr.w   #2,d3
        sub.w   d3,d2                   ; 3/4 * ball_z
        sub.w   d2,d1
        asr.w   #4,d2
        tst.w   d2
        bpl.s   .bz_pos
        moveq   #0,d2
.bz_pos:
        cmp.w   #4,d2
        blt.s   .bz_ok
        moveq   #3,d2
.bz_ok:
        subq.w  #8,d0
        subq.w  #8,d1
        movea.l -$5ee0(a5),a2
        move.w  -$2bd0(a5),d3
        bpl.s   .bd_pos
        moveq   #0,d3
.bd_pos:
        cmp.w   #4,d3
        blt.s   .bd_ok
        moveq   #4,d3
        add.w   d2,d3
.bd_ok:
        lsl.w   #1,d3
        lea     0(a2,d3.w),a2
        tst.w   -$6cca(a5)
        beq.s   .z1_ball
        asr.w   #1,d0
        asr.w   #1,d1
        lea     $12(a2),a2
        subq.w  #1,d1
        moveq   #8,d2
        bra.s   .clip_ball
.z1_ball:
        moveq   #12,d2
.clip_ball:
        addq.w  #3,d1                   ; match $1e0(a1) = +3 lines offset
        cmp.w   #$12f,d0
        bhs.s   .ball_done
        cmp.w   #$b7,d1
        bhs.s   .ball_done
        move.w  STE_SPR_CNT-ste_entry(a3),d3
        cmp.w   #32,d3
        bhs.s   .ball_done
        addq.w  #1,STE_SPR_CNT-ste_entry(a3)
        lsl.w   #4,d3
        lea     STE_SPR_LIST.l,a0
        adda.w  d3,a0
        move.w  d0,(a0)+
        move.w  d1,(a0)+
        move.w  d2,(a0)+
        clr.w   (a0)+
        lea     $168(a2),a2
        move.l  a2,(a0)
.ball_done:
        movem.l (sp)+,d0-d5/a0-a3
        rts

; ===========================================================================
; STAGE 3: PER-FRAME COMPOSITOR (called at -0x7f4a(a5), User mode!)
; ===========================================================================
ste_frame_present:
        lea     ste_entry(pc),a3
        tst.w   STE_IN_MATCH-ste_entry(a3)
        bne.s   .in_match
        jmp     $0c5ad6.l
.in_match:
        movem.l d0-d7/a0-a6,-(sp)
        pea     ste_present_sup(pc)
        move.w  #38,-(sp)
        trap    #14
        addq.l  #6,sp
        movem.l (sp)+,d0-d7/a0-a6
        rts

ste_present_sup:
        lea     ste_entry(pc),a3
        lea     GOAL_A5.l,a5

        ; 0. Pace to max 1 physics tick per VBL (eliminates double-tick & double-stall)
        move.w  STE_LAST_VBL-ste_entry(a3),d0
.wait_vbl:
        cmp.w   STE_VBL_SEQ-ste_entry(a3),d0
        beq.s   .wait_vbl
        move.w  STE_VBL_SEQ-ste_entry(a3),STE_LAST_VBL-ste_entry(a3)

        ; 1. Select next free ring buffer (never overwrite DISP or PEND!)
        move.w  STE_DRAW_IDX-ste_entry(a3),d7
.wait_free:
        cmp.w   STE_DISP_IDX-ste_entry(a3),d7
        beq.s   .wait_free
        cmp.w   STE_PEND_IDX-ste_entry(a3),d7
        beq.s   .wait_free
.got_buf:
        move.w  d7,d0
        addq.w  #1,d0
        cmp.w   #3,d0
        blo.s   .nxt_ok
        moveq   #0,d0
.nxt_ok:
        move.w  d0,STE_DRAW_IDX-ste_entry(a3)
        move.w  d7,-(sp)                ; preserve current buffer index across sprite/HUD draws

        move.w  d7,d0
        lsl.w   #5,d0
        lea     DB_DESC_A.l,a4
        adda.w  d0,a4                   ; a4 = current DB_DESC
        lsr.w   #1,d0                   ; d7 * 16
        lea     DB_RAD_A.l,a0
        adda.w  d0,a0
        move.l  a0,STE_CUR_RAD-ste_entry(a3)

        ; 2. Restore previous frame's save-unders (LIFO: dots -> sparse -> Radar V -> sprites)
        bsr.w   ste_restore_dots
        bsr.w   ste_restore_sparse
        bsr.w   ste_restore_radar
        bsr.w   ste_restore_buf

        ; 3. Compute clamped camera (pitch_x, pitch_y) for current zoom
        move.w  -$6cca(a5),d6           ; zoom: 0 or 1
        move.w  d6,STE_LAST_ZOOM-ste_entry(a3)
        lea     AP_MW1.l,a0
        tst.w   d6
        beq.s   .use_z1
        lea     AP_MW2.l,a0
.use_z1:
        move.w  (a0)+,d4                ; mw
        move.w  (a0)+,d5                ; mh
        move.w  (a0)+,d0                ; ox
        move.w  (a0)+,d1                ; oy
        add.w   -$2cdc(a5),d0           ; pitch_x
        add.w   -$2cd8(a5),d1           ; pitch_y

        tst.w   d0
        bpl.s   .px_min
        moveq   #0,d0
.px_min:
        move.w  d4,d2
        lsl.w   #4,d2
        sub.w   #320,d2
        cmp.w   d2,d0
        ble.s   .px_max
        move.w  d2,d0
.px_max:
        tst.w   d1
        bpl.s   .py_min
        moveq   #0,d1
.py_min:
        move.w  d5,d2
        lsl.w   #4,d2
        sub.w   #200,d2
        cmp.w   d2,d1
        ble.s   .py_max
        move.w  d2,d1
.py_max:
        ; d0 = pitch_x, d1 = pitch_y, d4 = mw, d5 = mh, d6 = zoom
        move.w  d0,d2
        and.w   #15,d2
        move.w  d2,DBD_HSCR(a4)
        moveq   #4,d3
        tst.w   d2
        beq.s   .lw_ok
        moveq   #0,d3
.lw_ok:
        move.w  d3,DBD_LINEWID(a4)

        lsr.w   #4,d0                   ; tx
        move.w  d1,d3
        lsr.w   #4,d3                   ; ty

        ; y0 = pitch_y % 224 -> DBD_START = DB_RING + y0*168 + tx*8 (corkscrew!)
        ext.l   d1
        divu.w  #RING_H,d1
        swap    d1                      ; d1.w = y0 (0..223)
        mulu.w  #RING_STRIDE,d1
        moveq   #0,d2
        move.w  d0,d2
        lsl.w   #3,d2                   ; tx * 8
        add.l   d2,d1
        add.l   DBD_RING(a4),d1
        move.l  d1,DBD_START(a4)

        ; 4. Update dirty tiles on this ring buffer (d0=tx, d3=ty, d4=mw, d6=zoom)
        bsr.w   ste_update_ring_tiles

        ; 5. Reset save-under write pointers for this frame
        move.l  DBD_SAV(a4),STE_SAV_PTR-ste_entry(a3)
        move.l  DBD_STK(a4),STE_STK_PTR-ste_entry(a3)
        clr.w   STE_CUR_SCNT-ste_entry(a3)

        ; 6. Draw queued sprites onto DB_RING
        bsr.w   ste_draw_sprites

        ; 7. Draw human-control player underlines, Radar, and HUD
        bsr.w   ste_draw_ctrl_lines
        bsr.w   ste_draw_radar_hud

        move.w  STE_CUR_SCNT-ste_entry(a3),DBD_SCNT(a4)
        move.w  STE_SPR_CNT-ste_entry(a3),STE_LAST_SCNT-ste_entry(a3)
        clr.w   STE_SPR_CNT-ste_entry(a3)
        clr.w   STE_CTRL_CNT-ste_entry(a3)

        ; 8. Publish completed buffer for VBL Step 2
        move.w  (sp)+,d7
        move.w  d7,STE_SHOW_IDX-ste_entry(a3)
        move.w  #1,STE_NEW_FRAME-ste_entry(a3)
        rts

; ---------------------------------------------------------------------------
; ste_restore_buf (a4 = DB_DESC)
; ---------------------------------------------------------------------------
ste_restore_buf:
        move.w  DBD_SCNT(a4),d0
        beq.s   .done
        move.w  d0,d1
        mulu.w  #12,d1
        movea.l DBD_STK(a4),a1
        adda.l  d1,a1                   ; end of stack (reverse restore N-1 .. 0!)
        move.w  #$ffff,BLT_ENDMASK1.w
        move.w  #$ffff,BLT_ENDMASK2.w
        move.w  #$ffff,BLT_ENDMASK3.w
        move.w  #2,BLT_SRC_XINC.w
        move.w  #2,BLT_SRC_YINC.w
        move.w  #2,BLT_DST_XINC.w
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w
        clr.b   BLT_SKEW.w
        subq.w  #1,d0
.rec_loop:
        lea     -12(a1),a1
        move.l  (a1),BLT_DST_ADDR.w     ; dst
        move.l  4(a1),BLT_SRC_ADDR.w    ; sav
        move.w  8(a1),d1                ; w_words (1..21)
        move.w  d1,d2
        lsl.w   #2,d2                   ; w_words * 4 = XCOUNT
        move.w  d2,BLT_XCOUNT.w
        add.w   d2,d2                   ; w_words * 8 = bytes/row
        move.w  #RING_STRIDE+2,d3
        sub.w   d2,d3
        move.w  d3,BLT_DST_YINC.w
        move.w  10(a1),BLT_YCOUNT.w     ; h
        move.b  #$c0,BLT_LINE.w         ; HOG mode blit
        dbra    d0,.rec_loop
        clr.w   DBD_SCNT(a4)
.done:
        rts

; ---------------------------------------------------------------------------
; ste_save_rect_blt: a1=dst, d2=w_words, d3=h (preserves a0,a1,a3,a4,d2,d3)
; ---------------------------------------------------------------------------
ste_save_rect_blt:
        movem.l d0-d1/a2,-(sp)
        movea.l STE_STK_PTR-ste_entry(a3),a2
        move.l  a1,(a2)+
        move.l  STE_SAV_PTR-ste_entry(a3),d0
        move.l  d0,(a2)+
        move.w  d2,(a2)+
        move.w  d3,(a2)+
        move.l  a2,STE_STK_PTR-ste_entry(a3)
        addq.w  #1,STE_CUR_SCNT-ste_entry(a3)

        move.l  a1,BLT_SRC_ADDR.w
        move.l  d0,BLT_DST_ADDR.w
        move.w  #$ffff,BLT_ENDMASK1.w
        move.w  #$ffff,BLT_ENDMASK2.w
        move.w  #$ffff,BLT_ENDMASK3.w
        move.w  #2,BLT_SRC_XINC.w
        move.w  #2,BLT_DST_XINC.w
        move.w  #2,BLT_DST_YINC.w
        move.w  d2,d1
        lsl.w   #2,d1                   ; w_words * 4 = XCOUNT
        move.w  d1,BLT_XCOUNT.w
        add.w   d1,d1                   ; w_words * 8 = bytes/row
        move.w  #RING_STRIDE+2,d0
        sub.w   d1,d0
        move.w  d0,BLT_SRC_YINC.w
        move.w  d3,BLT_YCOUNT.w
        move.b  #2,BLT_HOP.w
        move.b  #3,BLT_OP.w
        clr.b   BLT_SKEW.w
        move.b  #$c0,BLT_LINE.w

        mulu.w  d3,d1                   ; total bytes = (w_words*8) * h
        add.l   d1,STE_SAV_PTR-ste_entry(a3)
        movem.l (sp)+,d0-d1/a2
        rts

; ---------------------------------------------------------------------------
; ste_update_ring_tiles: d0=tx, d3=ty, d4=mw, d6=zoom, a4=DB_DESC
; ---------------------------------------------------------------------------
ste_update_ring_tiles:
        cmp.w   DBD_ZOOM(a4),d6
        bne.w   .full_fill
        move.w  d0,d1
        sub.w   DBD_TX(a4),d1
        cmp.w   #8,d1
        bgt.w   .full_fill
        cmp.w   #-8,d1
        blt.w   .full_fill
        move.w  d3,d2
        sub.w   DBD_TY(a4),d2
        cmp.w   #13,d2
        bgt.s   .full_fill
        cmp.w   #-13,d2
        blt.s   .full_fill

        ; Multi-column incremental X update (handles |dtx| <= 8 across 3 buffers!)
        tst.w   d1
        beq.s   .chk_y
        bgt.s   .step_right
        ; tx < old_tx: draw columns tx .. old_tx-1
        neg.w   d1
        subq.w  #1,d1
        move.w  d1,d2                   ; loop count
        move.w  d0,d1                   ; start col = tx
.col_l_loop:
        bsr.w   ste_draw_tile_col
        addq.w  #1,d1
        dbra    d2,.col_l_loop
        bra.s   .chk_y
.step_right:
        ; tx > old_tx: draw columns old_tx+21 .. tx+20
        subq.w  #1,d1
        move.w  d1,d2                   ; loop count
        move.w  DBD_TX(a4),d1
        add.w   #21,d1                  ; start col = old_tx + 21
.col_r_loop:
        bsr.w   ste_draw_tile_col
        addq.w  #1,d1
        dbra    d2,.col_r_loop

.chk_y:
        move.w  d3,d2
        sub.w   DBD_TY(a4),d2
        beq.s   .done_tiles
        bgt.s   .inc_y_down
        ; ty decreased: draw rows d3 .. old_ty-1
        neg.w   d2
        subq.w  #1,d2
        move.w  d3,d1                   ; start row = d3
.up_loop:
        bsr.w   ste_draw_tile_row
        addq.w  #1,d1
        dbra    d2,.up_loop
        bra.s   .done_tiles
.inc_y_down:
        ; ty increased: draw rows old_ty+14 .. d3+13
        subq.w  #1,d2
        move.w  DBD_TY(a4),d1
        add.w   #14,d1
.dn_loop:
        bsr.w   ste_draw_tile_row
        addq.w  #1,d1
        dbra    d2,.dn_loop
.done_tiles:
        move.w  d0,DBD_TX(a4)
        move.w  d3,DBD_TY(a4)
        move.w  d6,DBD_ZOOM(a4)
        rts

.full_fill:
        move.w  d0,DBD_TX(a4)
        move.w  d3,DBD_TY(a4)
        move.w  d6,DBD_ZOOM(a4)
        move.w  d3,d1                   ; row = ty
        moveq   #13,d2                  ; 14 tile rows
.full_loop:
        bsr.s   ste_draw_tile_row
        addq.w  #1,d1
        dbra    d2,.full_loop
        rts

; ---------------------------------------------------------------------------
; ste_draw_tile_row: d0=tx, d1=map_row, d4=mw, d6=zoom, a4=DB_DESC (preserves d0-d6)
; ---------------------------------------------------------------------------
ste_draw_tile_row:
        movem.l d0-d7/a0-a3/a6,-(sp)
        bsr.w   ste_get_map_tiles       ; a0 = map_base, a1 = tiles_base
        mulu.w  d4,d1
        add.w   d0,d1
        add.l   d1,d1
        adda.l  d1,a0                   ; a0 = &map[map_row * mw + tx]

        ; ring_row = map_row % 14, col_off = tx * 8 (corkscrew)
        move.l  4(sp),d1                ; original d1 = map_row
        ext.l   d1
        divu.w  #14,d1
        swap    d1                      ; 0..13
        lsl.w   #4,d1                   ; * 16 lines
        mulu.w  #RING_STRIDE,d1
        moveq   #0,d2
        move.w  2(sp),d2                ; original d0.w = tx
        lsl.w   #3,d2
        add.l   d2,d1
        movea.l DBD_RING(a4),a2
        adda.l  d1,a2                   ; a2 = ring_y + tx*8
        move.l  a2,d7                   ; save strip start for mirror blit

        moveq   #21,d5
        move.w  d4,d3
        sub.w   2(sp),d3                ; mw - tx
        ble.w   .row_done
        cmp.w   d5,d3
        bge.s   .row_cnt_ok
        move.w  d3,d5
.row_cnt_ok:
        move.w  d5,d6                   ; save n_tiles (1..21)
        subq.w  #1,d5

        ; Blit 3bpp tiles onto a2 using STE Blitter (plane 3 stays 0)
        lea     BLT_SRC_ADDR.w,a3
        move.w  #2,-4(a3)               ; SRC_XINC = 2
        move.w  #2,-2(a3)               ; SRC_YINC = 2
        moveq   #-1,d3
        move.l  d3,4(a3)                ; ENDMASK1/2 = $ffffffff
        move.w  d3,8(a3)                ; ENDMASK3 = $ffff
        move.w  #2,10(a3)               ; DST_XINC = 2
        move.w  #RING_STRIDE-4,12(a3)   ; DST_YINC = 164
        move.w  #3,18(a3)               ; XCOUNT = 3 (planes 0..2)
        move.w  #$0203,22(a3)           ; HOP=2, OP=3 (src)
        clr.b   25(a3)                  ; SKEW=0
        moveq   #16,d4
        moveq   #-$40,d3                ; $c0 HOG
.col_loop:
        moveq   #0,d2
        move.w  (a0)+,d2
        lsl.l   #5,d2                   ; * 32
        move.l  d2,d1
        add.l   d2,d2                   ; * 64
        add.l   d1,d2                   ; * 96
        lea     0(a1,d2.l),a6
        move.l  a6,(a3)                 ; SRC_ADDR
        move.l  a2,14(a3)               ; DST_ADDR
        move.w  d4,20(a3)               ; YCOUNT = 16
        move.b  d3,24(a3)               ; GO
        addq.l  #8,a2
        dbra    d5,.col_loop

        ; Mirror entire 16-line strip to +RING_BYTES in ONE Blitter HOG blit
        move.w  d6,d0
        lsl.w   #3,d0                   ; n_tiles * 8 bytes
        move.w  #RING_STRIDE+2,d1
        sub.w   d0,d1                   ; 170 - n_tiles*8
        move.w  d1,-2(a3)               ; SRC_YINC
        move.w  d1,12(a3)               ; DST_YINC
        lsl.w   #2,d6                   ; n_tiles * 4 words
        move.w  d6,18(a3)               ; XCOUNT
        move.l  d7,(a3)                 ; SRC_ADDR
        addi.l  #RING_BYTES,d7
        move.l  d7,14(a3)               ; DST_ADDR
        move.w  d4,20(a3)               ; YCOUNT = 16
        move.b  d3,24(a3)               ; GO
.row_done:
        movem.l (sp)+,d0-d7/a0-a3/a6
        rts

; ---------------------------------------------------------------------------
; ste_draw_tile_col: d1=map_col, d3=ty, d4=mw, d6=zoom, a4=DB_DESC
; ---------------------------------------------------------------------------
ste_draw_tile_col:
        movem.l d0-d7/a0-a3/a6,-(sp)
        bsr.w   ste_get_map_tiles       ; a0 = map_base, a1 = tiles_base
        move.w  d3,d2
        mulu.w  d4,d2
        add.w   d1,d2
        add.l   d2,d2
        adda.l  d2,a0                   ; &map[ty*mw + map_col]
        add.w   d4,d4                   ; map row stride in bytes = mw * 2

        lsl.w   #3,d1                   ; map_col * 8 bytes (corkscrew!)
        movea.l DBD_RING(a4),a2
        adda.w  d1,a2
        move.l  a2,d0                   ; d0 = DB_RING + map_col*8 (for 224-line mirror blit)

        move.w  d3,d5
        ext.l   d5
        divu.w  #14,d5
        swap    d5                      ; d5 = ring_row (0..13)
        move.w  d5,d6
        lsl.w   #4,d6
        mulu.w  #RING_STRIDE,d6
        adda.l  d6,a2                   ; a2 = initial tile dst

        lea     BLT_SRC_ADDR.w,a3
        move.w  #2,-4(a3)               ; SRC_XINC = 2
        move.w  #2,-2(a3)               ; SRC_YINC = 2
        moveq   #-1,d3
        move.l  d3,4(a3)                ; ENDMASK1/2 = $ffffffff
        move.w  d3,8(a3)                ; ENDMASK3 = $ffff
        move.w  #2,10(a3)               ; DST_XINC = 2
        move.w  #RING_STRIDE-4,12(a3)   ; DST_YINC = 164
        move.w  #3,18(a3)               ; XCOUNT = 3
        move.w  #$0203,22(a3)           ; HOP=2, OP=3
        clr.b   25(a3)                  ; SKEW=0
        moveq   #16,d1
        moveq   #-$40,d3                ; $c0 HOG

        moveq   #13,d7                  ; 14 tiles
.row_loop:
        moveq   #0,d2
        move.w  (a0),d2
        adda.w  d4,a0
        lsl.l   #5,d2                   ; * 32
        move.l  d2,d6
        add.l   d2,d2                   ; * 64
        add.l   d6,d2                   ; * 96
        lea     0(a1,d2.l),a6
        move.l  a6,(a3)                 ; SRC_ADDR
        move.l  a2,14(a3)               ; DST_ADDR
        move.w  d1,20(a3)               ; YCOUNT = 16
        move.b  d3,24(a3)               ; GO

        addq.w  #1,d5
        cmp.w   #14,d5
        blt.s   .col_nxt
        moveq   #0,d5
        suba.l  #(RING_BYTES-16*RING_STRIDE),a2
        bra.s   .col_db
.col_nxt:
        adda.w  #(16*RING_STRIDE),a2
.col_db:
        dbra    d7,.row_loop

        ; Mirror entire 224-line column to +RING_BYTES in ONE Blitter HOG blit
        move.w  #RING_STRIDE-4,-2(a3)   ; SRC_YINC = 164
        move.l  d0,(a3)                 ; SRC_ADDR
        addi.l  #RING_BYTES,d0
        move.l  d0,14(a3)               ; DST_ADDR
        move.w  #RING_H,20(a3)          ; YCOUNT = 224
        move.b  d3,24(a3)               ; GO
        movem.l (sp)+,d0-d7/a0-a3/a6
        rts

; Returns a0 = map_base, a1 = tiles_base for d6 = zoom
ste_get_map_tiles:
        lea     AMIGAP_BASE.l,a1
        tst.w   d6
        bne.s   .z2
        lea     AP_Z1_MAP.l,a0
        adda.l  AP_Z1_TILES-AMIGAP_BASE(a1),a1
        rts
.z2:
        movea.l a1,a0
        adda.l  AP_Z2_MAP-AMIGAP_BASE(a1),a0
        adda.l  AP_Z2_TILES-AMIGAP_BASE(a1),a1
        rts

; ---------------------------------------------------------------------------
; ste_draw_sprites: 256-slot cached masks/planes + STE Blitter masked sprites
; ---------------------------------------------------------------------------
ste_draw_sprites:
        move.w  STE_SPR_CNT-ste_entry(a3),d7
        beq.w   .done
        lea     STE_SPR_LIST.l,a6
        subq.w  #1,d7
.spr_loop:
        move.w  (a6)+,d0                ; x
        move.w  (a6)+,d1                ; y
        move.w  (a6)+,d2                ; h_orig (6, 8, 10, 12, 24)
        addq.l  #2,a6
        movea.l (a6)+,a0                ; src (stride $78, planes at +0,+$28,+$50)
        addq.l  #4,a6

        ; 1. Lookup (src=a0, h_orig=d2) in 256-slot STE_SPR_CACHE
        move.l  a0,d3
        lsr.l   #4,d3
        move.w  d3,d4
        lsr.w   #8,d4
        eor.w   d4,d3
        andi.l  #$ff,d3
        lsl.l   #8,d3
        lea     STE_SPR_CACHE.l,a2
        adda.l  d3,a2
        cmp.l   (a2),a0
        bne.s   .cache_miss
        cmp.w   4(a2),d2
        beq.w   .cache_hit

.cache_miss:
        move.l  a0,(a2)                 ; key src
        move.w  d2,4(a2)                ; key h_orig
        movem.w d0-d1,-(sp)
        movea.l a0,a5                   ; scan cursor
        moveq   #-1,d4                  ; d4 = y_top
        moveq   #0,d5                   ; d5 = y_bot
        moveq   #0,d3                   ; row idx
        clr.w   -(sp)                   ; +0(sp) = or_p0
        clr.w   -(sp)                   ; +0(sp) = or_p1, +2(sp) = or_p0
        clr.w   -(sp)                   ; +0(sp) = or_p2, +2(sp) = or_p1, +4(sp) = or_p0
        subq.w  #1,d2
.cm_scan:
        move.w  (a5),d6
        move.w  $28(a5),d0
        or.w    d0,d6
        move.w  $50(a5),d1
        or.w    d1,d6
        beq.s   .cm_nxt
        move.w  (a5),d6
        or.w    d6,4(sp)
        or.w    d0,2(sp)
        or.w    d1,(sp)
        tst.w   d4
        bpl.s   .cm_bot
        move.w  d3,d4
.cm_bot:
        move.w  d3,d5
.cm_nxt:
        lea     $78(a5),a5
        addq.w  #1,d3
        dbra    d2,.cm_scan

        move.w  (sp)+,d2                ; or_p2
        move.w  (sp)+,d1                ; or_p1
        move.w  (sp)+,d0                ; or_p0
        tst.w   d4
        bpl.s   .cm_nonempty
        move.w  #-1,6(a2)               ; empty sprite
        movem.w (sp)+,d0-d1
        bra.w   .next_spr

.cm_nonempty:
        move.w  d4,6(a2)                ; y_top
        sub.w   d4,d5
        addq.w  #1,d5                   ; h_trim (1..24)
        move.w  d5,8(a2)
        move.w  d0,d3
        or.w    d1,d3
        or.w    d2,d3
        move.w  d3,10(a2)               ; or_all
        moveq   #0,d3
        tst.w   d0
        beq.s   .cm_f1
        addq.w  #1,d3
.cm_f1:
        tst.w   d1
        beq.s   .cm_f2
        addq.w  #2,d3
.cm_f2:
        tst.w   d2
        beq.s   .cm_f3
        addq.w  #4,d3
.cm_f3:
        move.w  d3,12(a2)               ; plane_flags

        ; Copy trimmed mask & contiguous p0/p1/p2 into cache slot (a2)
        mulu.w  #$78,d4
        adda.l  d4,a0                   ; a0 = trimmed src
        lea     16(a2),a1               ; mask dst (+16)
        lea     64(a2),a5               ; p0 dst (+64)
        subq.w  #1,d5
.cm_copy:
        move.w  (a0),d0
        move.w  $28(a0),d1
        move.w  $50(a0),d2
        move.w  d0,(a5)                 ; p0 (+64)
        move.w  d1,48(a5)               ; p1 (+112)
        move.w  d2,96(a5)               ; p2 (+160)
        or.w    d1,d0
        or.w    d2,d0
        move.w  d0,(a1)+                ; mask (+16)
        addq.l  #2,a5
        lea     $78(a0),a0
        dbra    d5,.cm_copy
        movem.w (sp)+,d0-d1

.cache_hit:
        move.w  6(a2),d4                ; y_top
        bmi.w   .next_spr
        add.w   d4,d1
        tst.w   d1
        bmi.w   .next_spr
        cmp.w   #200,d1
        bge.w   .next_spr
        move.w  8(a2),d5                ; h_trim (1..24)
        move.w  #200,d3
        sub.w   d1,d3
        cmp.w   d3,d5
        ble.s   .spr_hok
        move.w  d3,d5
.spr_hok:
        tst.w   d5
        ble.w   .next_spr

        add.w   DBD_HSCR(a4),d0
        move.w  d0,d3
        and.w   #15,d0                  ; d0 = shift (0..15)
        eor.w   d0,d3
        lsr.w   #1,d3                   ; byte offset (col * 8)
        cmp.w   #21*8,d3
        bhs.w   .next_spr

        add.w   d1,d1
        lea     STE_Y168_TBL.l,a5
        move.w  0(a5,d1.w),d1
        andi.l  #$ffff,d1
        add.l   DBD_START(a4),d1
        movea.l d1,a1
        adda.w  d3,a1                   ; a1 = dst on DB_RING

        ; Determine 1-column vs 2-column from cached or_all = 10(a2)
        moveq   #1,d2                   ; assume 1 col
        tst.w   d0
        beq.s   .do_save
        moveq   #16,d6
        sub.w   d0,d6
        move.w  10(a2),d1
        lsl.w   d6,d1
        beq.s   .do_save                ; 1-column skew fast path!
        cmp.w   #20*8,d3
        bhs.w   .next_spr               ; 2-column at col>=20 would overflow ring!
        moveq   #2,d2
.do_save:
        ; Check sprite save-under pool limit ($3400) before saving
        move.w  d5,d1
        lsl.w   #3,d1                   ; h * 8
        cmp.w   #1,d2
        beq.s   .chk_sav1
        add.w   d1,d1                   ; h * 16
.chk_sav1:
        ext.l   d1
        add.l   STE_SAV_PTR-ste_entry(a3),d1
        move.l  DBD_SAV(a4),d6
        addi.l  #DB_RAD_SAV_OFF,d6
        cmp.l   d6,d1
        bhi.w   .next_spr

        ; Push 12-byte restore record (dst=a1, sav=d6, w_words=d2, h=d5)
        move.l  a6,-(sp)
        movea.l STE_STK_PTR-ste_entry(a3),a6
        move.l  a1,(a6)+
        move.l  STE_SAV_PTR-ste_entry(a3),d6
        move.l  d6,(a6)+
        move.w  d2,(a6)+
        move.w  d5,(a6)+
        move.l  a6,STE_STK_PTR-ste_entry(a3)
        addq.w  #1,STE_CUR_SCNT-ste_entry(a3)
        movea.l (sp)+,a6
        move.l  d1,STE_SAV_PTR-ste_entry(a3)

        cmp.w   #1,d2
        bne.w   .blt_2col_save

        ; --- Fast 68000 1-column save + draw in ONE pass (no Blitter setups!) ---
        movea.l d6,a5                   ; a5 = save-under dst
        lea     16(a2),a0               ; a0 = cached mask (+46=p0, +94=p1, +142=p2 after (a0)+)
        subq.w  #1,d5
        tst.w   d0
        bne.s   .cpu1_sh
.cpu1_s0:
        movem.w (a1),d1-d4              ; read p0,p1,p2,p3
        movem.w d1-d4,(a5)              ; save to DB_SAV
        addq.l  #8,a5
        move.w  (a0)+,d6                ; mask
        or.w    d6,d4                   ; p3 |= mask (colors 9..15)
        not.w   d6
        and.w   d6,d1
        and.w   d6,d2
        and.w   d6,d3
        or.w    46(a0),d1               ; p0
        or.w    94(a0),d2               ; p1
        or.w    142(a0),d3              ; p2
        movem.w d1-d4,(a1)              ; write p0,p1,p2,p3
        lea     RING_STRIDE(a1),a1
        dbra    d5,.cpu1_s0
        bra.w   .next_spr

.cpu1_sh:
        movem.w (a1),d1-d4
        movem.w d1-d4,(a5)
        addq.l  #8,a5
        move.w  (a0)+,d6
        lsr.w   d0,d6
        or.w    d6,d4
        not.w   d6
        and.w   d6,d1
        and.w   d6,d2
        and.w   d6,d3
        move.w  46(a0),d6
        beq.s   .c1_p1
        lsr.w   d0,d6
        or.w    d6,d1
.c1_p1:
        move.w  94(a0),d6
        beq.s   .c1_p2
        lsr.w   d0,d6
        or.w    d6,d2
.c1_p2:
        move.w  142(a0),d6
        beq.s   .c1_wr
        lsr.w   d0,d6
        or.w    d6,d3
.c1_wr:
        movem.w d1-d4,(a1)
        lea     RING_STRIDE(a1),a1
        dbra    d5,.cpu1_sh
        bra.w   .next_spr

.blt_2col_save:
        move.l  d6,d1                   ; d1 = old sav_ptr

        lea     BLT_SRC_ADDR.w,a5
        moveq   #-$40,d3                ; $c0 HOG
        move.l  a1,(a5)                 ; SRC_ADDR
        move.l  d1,14(a5)               ; DST_ADDR
        moveq   #-1,d1
        move.l  d1,4(a5)                ; ENDMASK1/2 = $ffffffff
        move.w  d1,8(a5)                ; ENDMASK3 = $ffff
        move.w  #2,-4(a5)               ; SRC_XINC = 2
        move.w  #2,10(a5)               ; DST_XINC = 2
        move.w  #2,12(a5)               ; DST_YINC = 2
        move.w  d2,d1
        lsl.w   #2,d1                   ; w_words * 4 = XCOUNT
        move.w  d1,18(a5)               ; XCOUNT
        add.w   d1,d1                   ; w_words * 8 = bytes/row
        move.w  #RING_STRIDE+2,d6
        sub.w   d1,d6
        move.w  d6,-2(a5)               ; SRC_YINC
        move.w  d5,20(a5)               ; YCOUNT
        move.w  #$0203,22(a5)           ; HOP=2, OP=3
        clr.b   25(a5)                  ; SKEW=0
        move.b  d3,24(a5)               ; GO!

        ; Configure STE Blitter for 2-column sprite (a2 = cache slot, a5 = BLT_SRC_ADDR.w)
        clr.w   -4(a5)                  ; SRC_XINC = 0
        move.w  #2,-2(a5)               ; SRC_YINC = 2 (contiguous cached planes!)
.blt_2col:
        move.w  #2,18(a5)               ; XCOUNT = 2
        moveq   #-1,d6
        lsr.w   d0,d6
        move.w  d6,4(a5)                ; ENDMASK1
        not.w   d6
        move.w  d6,8(a5)                ; ENDMASK3
        move.w  #8,10(a5)               ; DST_XINC = 8
        move.w  #RING_STRIDE-8,12(a5)   ; DST_YINC = 160
        or.b    #$40,d0                 ; NFSR
        move.b  d0,25(a5)               ; SKEW
.blt_mask_go:
        lea     16(a2),a0               ; a0 = cached mask
        move.w  #$0204,22(a5)           ; HOP=2, OP=4 (~S & D)
        move.l  a0,(a5)
        move.l  a1,14(a5)
        move.w  d5,20(a5)
        move.b  d3,24(a5)

        move.l  a0,(a5)
        lea     2(a1),a1
        move.l  a1,14(a5)
        move.w  d5,20(a5)
        move.b  d3,24(a5)

        move.l  a0,(a5)
        addq.l  #2,a1
        move.l  a1,14(a5)
        move.w  d5,20(a5)
        move.b  d3,24(a5)

        move.w  #$0207,22(a5)           ; HOP=2, OP=7 (S | D)
        move.l  a0,(a5)
        addq.l  #2,a1
        move.l  a1,14(a5)
        move.w  d5,20(a5)
        move.b  d3,24(a5)
        subq.l  #6,a1                   ; restore a1 = p0

.blt_planes:
        ; Pass 3: S | D (OP=7) on non-zero cached planes (+64, +112, +160)
        move.w  12(a2),d6               ; plane_flags
        btst    #0,d6
        beq.s   .skip_p0
        lea     64(a2),a0
        move.l  a0,(a5)
        move.l  a1,14(a5)
        move.w  d5,20(a5)
        move.b  d3,24(a5)
.skip_p0:
        btst    #1,d6
        beq.s   .skip_p1
        lea     112(a2),a0
        move.l  a0,(a5)
        lea     2(a1),a0
        move.l  a0,14(a5)
        move.w  d5,20(a5)
        move.b  d3,24(a5)
.skip_p1:
        btst    #2,d6
        beq.s   .next_spr
        lea     160(a2),a0
        move.l  a0,(a5)
        lea     4(a1),a0
        move.l  a0,14(a5)
        move.w  d5,20(a5)
        move.b  d3,24(a5)

.next_spr:
        dbra    d7,.spr_loop
.done:
        lea     GOAL_A5.l,a5            ; restore a5 = GOAL_A5
        rts

; ---------------------------------------------------------------------------
; ste_draw_radar_hud: dynamic resizable Radar (7 H-lines + 12 Blitter HOP=0
;                     V-lines + 23 live 50 Hz dots) + throttled sparse HUD
; ---------------------------------------------------------------------------
ste_draw_radar_hud:
        tst.w   -$12d6(a5)
        ble.s   .hud_chk

        bsr.w   ste_build_rad_lines
        bsr.w   ste_draw_rad_vlines
        bsr.w   ste_draw_rad_hlines

.hud_chk:
        move.w  -$20f8(a5),d0           ; displayed match clock
        cmp.w   STE_HUD_LAST_CLK-ste_entry(a3),d0
        bne.s   .rescan_clk
        addq.w  #1,STE_HUD_TICK-ste_entry(a3)
        cmpi.w  #16,STE_HUD_TICK-ste_entry(a3)
        blo.s   .draw_hud
.rescan_clk:
        move.w  d0,STE_HUD_LAST_CLK-ste_entry(a3)
        clr.w   STE_HUD_TICK-ste_entry(a3)
.rescan_hud:
        movea.l GOAL_A5+$499e.l,a0
        adda.w  #168*160,a0
        move.w  #168,d0
        moveq   #0,d1
        moveq   #20,d2
        moveq   #16,d3
        lea     STE_HUD_LIST.l,a1
        move.w  #160,d7
        bsr.w   ste_scan_rect
        move.w  d0,STE_HUD_CNT-ste_entry(a3)
.draw_hud:
        move.w  STE_HUD_CNT-ste_entry(a3),d5
        lea     STE_HUD_LIST.l,a0
        bsr.w   ste_draw_sparse_list
        tst.w   -$12d6(a5)
        ble.s   .drh_ret
        bra.w   ste_draw_radar_dots_direct
.drh_ret:
        rts

; ---------------------------------------------------------------------------
; ste_build_rad_lines: rebuilds STE_RLINE_H / STE_RLINE_V only when pos/scale/orient changes
; ---------------------------------------------------------------------------
ste_build_rad_lines:
        move.w  -$12cc(a5),d1           ; scale divisor
        ble.w   .brl_none
        swap    d1
        move.w  -$6cc8(a5),d1           ; horiz flag
        move.l  -$12d0(a5),d0           ; rx | ry
        cmp.l   STE_RAD_KEY1-ste_entry(a3),d0
        bne.s   .brl_rebuild
        cmp.l   STE_RAD_KEY2-ste_entry(a3),d1
        beq.w   .brl_ret
.brl_rebuild:
        move.l  d0,STE_RAD_KEY1-ste_entry(a3)
        move.l  d1,STE_RAD_KEY2-ste_entry(a3)
        clr.w   STE_RAD_HCNT-ste_entry(a3)
        clr.w   STE_RAD_VCNT-ste_entry(a3)

        move.l  #$10000,d2
        move.w  -$12cc(a5),d6
        divu.w  d6,d2
        move.w  d2,STE_RAD_INV-ste_entry(a3)

        ; Build STE_RAD_DIV_TBL (512 words: (i * 4) / scale) for fast dot lookup
        lea     STE_RAD_DIV_TBL.l,a0
        moveq   #0,d2
        move.w  #511,d3
.brl_lut:
        move.l  d2,d4
        divu.w  d6,d4
        move.w  d4,(a0)+
        addq.l  #4,d2
        dbra    d3,.brl_lut

        movem.l d2-d7/a0-a2,-(sp)
        move.w  d0,d5                   ; d5 = ry
        swap    d0
        move.w  d0,d4                   ; d4 = rx
        move.w  -$12cc(a5),d6           ; d6 = scale
        move.w  -$6cc8(a5),d7           ; d7 = horiz

        lea     GOAL_A5-$530c.l,a0
        lea     STE_RLINE_H.l,a1
        lea     STE_RLINE_V.l,a2

        ; List 1: vertical->H-line, horizontal->V-line
.brl_l1:
        move.w  (a0)+,d0
        bmi.s   .brl_l2
        ext.l   d0
        divs.w  d6,d0
        move.w  (a0)+,d1
        ext.l   d1
        divs.w  d6,d1
        move.w  (a0)+,d2
        ext.l   d2
        divs.w  d6,d2
        tst.w   d7
        bne.s   .l1_v
        bsr.s   .add_h
        bra.s   .brl_l1
.l1_v:
        exg     d0,d1
        bsr.s   .add_v
        bra.s   .brl_l1

        ; List 2: vertical->V-line, horizontal->H-line
.brl_l2:
        move.w  (a0)+,d0
        bmi.s   .brl_done
        ext.l   d0
        divs.w  d6,d0
        move.w  (a0)+,d1
        ext.l   d1
        divs.w  d6,d1
        move.w  (a0)+,d2
        ext.l   d2
        divs.w  d6,d2
        tst.w   d7
        bne.s   .l2_h
        bsr.s   .add_v
        bra.s   .brl_l2
.l2_h:
        exg     d0,d1
        bsr.s   .add_h
        bra.s   .brl_l2

.brl_done:
        movem.l (sp)+,d2-d7/a0-a2
.brl_ret:
        rts
.brl_none:
        clr.w   STE_RAD_HCNT-ste_entry(a3)
        clr.w   STE_RAD_VCNT-ste_entry(a3)
        rts

; Helper: append H-line (x1=d0+rx, y=d1+ry, x2=d2+rx) to (a1)+
.add_h:
        cmpi.w  #12,STE_RAD_HCNT-ste_entry(a3)
        bhs.s   .ah_ret
        add.w   d5,d1                   ; y
        tst.w   d1
        bmi.s   .ah_ret
        cmp.w   #199,d1
        bgt.s   .ah_ret
        add.w   d4,d0                   ; x1
        add.w   d4,d2                   ; x2
        tst.w   d0
        bpl.s   .ah_x1ok
        moveq   #0,d0
.ah_x1ok:
        cmp.w   #319,d2
        ble.s   .ah_x2ok
        move.w  #319,d2
.ah_x2ok:
        cmp.w   d2,d0
        bgt.s   .ah_ret
        move.w  d0,(a1)+
        move.w  d1,(a1)+
        move.w  d2,(a1)+
        addq.w  #1,STE_RAD_HCNT-ste_entry(a3)
.ah_ret:
        rts

; Helper: append V-line (x=d0+rx, y1=d1+ry, y2=d2+ry) to (a2)+, merging collinear V-lines
.add_v:
        add.w   d4,d0                   ; x
        tst.w   d0
        bmi.s   .av_ret
        cmp.w   #319,d0
        bgt.s   .av_ret
        add.w   d5,d1                   ; y1
        add.w   d5,d2                   ; y2
        tst.w   d1
        bpl.s   .av_y1ok
        moveq   #0,d1
.av_y1ok:
        cmp.w   #199,d2
        ble.s   .av_y2ok
        move.w  #199,d2
.av_y2ok:
        cmp.w   d2,d1
        bgt.s   .av_ret
        move.w  STE_RAD_VCNT-ste_entry(a3),d3
        beq.s   .av_new
        cmp.w   -6(a2),d0               ; x == prev_x?
        bne.s   .av_new
        cmp.w   -2(a2),d1               ; y1 == prev_y2?
        bne.s   .av_new
        move.w  d2,-2(a2)               ; merge: extend prev_y2 = y2!
        rts
.av_new:
        cmpi.w  #12,d3
        bhs.s   .av_ret
        move.w  d0,(a2)+
        move.w  d1,(a2)+
        move.w  d2,(a2)+
        addq.w  #1,STE_RAD_VCNT-ste_entry(a3)
.av_ret:
        rts

; ---------------------------------------------------------------------------
; ste_draw_rad_hlines: draw cached H-lines into DB_RING + save 12B records to DB_SP_SAV
; ---------------------------------------------------------------------------
ste_draw_rad_hlines:
        move.w  STE_RAD_HCNT-ste_entry(a3),d5
        ble.w   .rh_ret
        move.w  DBD_SP_CNT(a4),d0
        move.w  d0,d1
        lsl.w   #2,d1
        move.w  d1,d2
        add.w   d1,d1
        add.w   d2,d1                   ; d0 * 12
        movea.l DBD_SAV(a4),a2
        adda.l  #DB_SP_SAV_OFF,a2
        adda.w  d1,a2

        lea     STE_RLINE_H.l,a0
        movea.l DBD_START(a4),a5
        move.w  DBD_HSCR(a4),d6
        subq.w  #1,d5
.rh_lp:
        move.w  (a0)+,d0                ; x1
        move.w  (a0)+,d1                ; y
        move.w  (a0)+,d2                ; x2
        add.w   d6,d0
        add.w   d6,d2

        move.w  d0,d3
        lsr.w   #4,d3                   ; w0
        cmp.w   #20,d3
        bhi.w   .rh_nxt
        move.w  d2,d4
        lsr.w   #4,d4                   ; w1
        cmp.w   #20,d4
        ble.s   .rh_w1ok
        moveq   #20,d4
.rh_w1ok:
        add.w   d1,d1
        lea     STE_Y168_TBL.l,a1
        moveq   #0,d7
        move.w  0(a1,d1.w),d7
        moveq   #0,d1
        move.w  d3,d1
        lsl.w   #3,d1
        add.l   d1,d7
        lea     0(a5,d7.l),a1           ; a1 = dst word0

        and.w   #15,d0
        moveq   #-1,d7
        lsr.w   d0,d7                   ; d7 = left_mask

        and.w   #15,d2
        moveq   #15,d0
        sub.w   d2,d0
        moveq   #-1,d1
        lsl.w   d0,d1                   ; d1 = right_mask

        sub.w   d3,d4                   ; w1 - w0
        bne.s   .rh_multi
        and.w   d1,d7                   ; single word mask
        cmpi.w  #680,DBD_SP_CNT(a4)
        bhs.w   .rh_end
        move.l  a1,(a2)+
        move.l  (a1),(a2)+
        move.l  4(a1),(a2)+
        addq.w  #1,DBD_SP_CNT(a4)
        or.w    d7,6(a1)
        not.w   d7
        and.w   d7,(a1)
        and.w   d7,2(a1)
        and.w   d7,4(a1)
        bra.s   .rh_nxt

.rh_multi:
        cmpi.w  #680,DBD_SP_CNT(a4)
        bhs.w   .rh_end
        move.l  a1,(a2)+
        move.l  (a1),(a2)+
        move.l  4(a1),(a2)+
        addq.w  #1,DBD_SP_CNT(a4)
        or.w    d7,6(a1)
        not.w   d7
        and.w   d7,(a1)
        and.w   d7,2(a1)
        and.w   d7,4(a1)
        addq.l  #8,a1

        subq.w  #2,d4                   ; mid words - 1
        bmi.s   .rh_last
        moveq   #-1,d7
.rh_mid:
        cmpi.w  #680,DBD_SP_CNT(a4)
        bhs.s   .rh_end
        move.l  a1,(a2)+
        move.l  (a1),(a2)+
        move.l  4(a1),(a2)+
        addq.w  #1,DBD_SP_CNT(a4)
        move.w  d7,(a1)
        clr.l   2(a1)
        move.w  d7,6(a1)
        addq.l  #8,a1
        dbra    d4,.rh_mid

.rh_last:
        cmpi.w  #680,DBD_SP_CNT(a4)
        bhs.s   .rh_end
        move.l  a1,(a2)+
        move.l  (a1),(a2)+
        move.l  4(a1),(a2)+
        addq.w  #1,DBD_SP_CNT(a4)
        or.w    d1,6(a1)
        not.w   d1
        and.w   d1,(a1)
        and.w   d1,2(a1)
        and.w   d1,4(a1)

.rh_nxt:
        dbra    d5,.rh_lp
.rh_end:
        lea     GOAL_A5.l,a5
.rh_ret:
        rts

; ---------------------------------------------------------------------------
; ste_draw_rad_vlines: save p1/p2 & draw 1px Black V-lines via Blitter (3 blits/line)
;                      Stipples every 2nd scanline when scale < 12 (full-screen radar)
; ---------------------------------------------------------------------------
ste_draw_rad_vlines:
        move.w  STE_RAD_VCNT-ste_entry(a3),d5
        ble.w   .rv_ret
        movea.l STE_CUR_RAD-ste_entry(a3),a6
        movea.l DBR_STK(a6),a2
        move.l  DBD_SAV(a4),d4
        add.l   #DB_RAD_SAV_OFF,d4

        move.w  -$12cc(a5),d0           ; scale (< 12 -> stipple!)
        cmp.w   #12,d0
        slt     d0                      ; d0.b = $ff if stippled, $00 if solid
        ext.w   d0
        swap    d0                      ; hi.w = $ffff (stipple) or $0000 (solid)
        move.w  DBD_HSCR(a4),d0         ; lo.w = hscr
        move.l  d0,-(sp)                ; (sp): hi.w = stipple_flag, lo.w = hscr

        lea     BLT_SRC_ADDR.w,a5
        move.w  #$ffff,6(a5)            ; ENDMASK2 = $ffff
        move.w  #2,-4(a5)               ; SRC_XINC = 2
        move.w  #2,10(a5)               ; DST_XINC = 2
        clr.b   25(a5)                  ; SKEW = 0

        lea     STE_RLINE_V.l,a0
        subq.w  #1,d5
.rv_lp:
        cmpi.w  #16,DBR_CNT(a6)
        bhs.w   .rv_pop
        move.w  (a0)+,d0                ; x
        move.w  (a0)+,d1                ; y1
        move.w  (a0)+,d2                ; y2
        add.w   2(sp),d0                ; x_ring = x + hscr
        move.w  d0,d3
        lsr.w   #4,d3                   ; col
        cmp.w   #21,d3
        bhs.w   .rv_nxt

        and.w   #15,d0
        move.w  #$8000,d7
        lsr.w   d0,d7                   ; d7 = mask

        sub.w   d1,d2
        addq.w  #1,d2                   ; d2 = h
        move.w  #RING_STRIDE-2,d6       ; solid p1+p2 YINC
        tst.b   (sp)
        beq.s   .rv_h_ok
        addq.w  #1,d2
        lsr.w   #1,d2                   ; ceil(h / 2)
        beq.w   .rv_nxt
        move.w  #2*RING_STRIDE-2,d6     ; stippled p1+p2 YINC
.rv_h_ok:
        add.w   d1,d1
        lea     STE_Y168_TBL.l,a1
        moveq   #0,d0
        move.w  0(a1,d1.w),d0
        and.l   #$ffff,d3
        lsl.w   #3,d3
        add.l   d3,d0
        movea.l DBD_START(a4),a1
        adda.l  d0,a1                   ; a1 = dst

        move.w  d2,d0
        lsl.w   #2,d0
        ext.l   d0
        add.l   d4,d0
        move.l  DBD_SAV(a4),d3
        addi.l  #DB_SP_SAV_OFF,d3
        cmp.l   d3,d0
        bhi.w   .rv_nxt

        move.l  a1,(a2)+
        move.l  d4,(a2)+
        move.w  d2,d1
        tst.b   (sp)
        beq.s   .rv_stk_w
        or.w    #$8000,d1               ; bit 15 = stippled!
.rv_stk_w:
        move.w  d1,(a2)+
        move.w  d7,(a2)+
        addq.w  #1,DBR_CNT(a6)

        ; 1. Save p1 & p2 in ONE blit (XCOUNT=2)
        move.w  #$ffff,4(a5)            ; ENDMASK1
        move.w  #$ffff,8(a5)            ; ENDMASK3
        move.w  #2,-4(a5)               ; SRC_XINC = 2
        move.w  d6,-2(a5)               ; SRC_YINC (166 or 334)
        move.w  #2,10(a5)               ; DST_XINC = 2
        move.w  #2,12(a5)               ; DST_YINC = 2
        move.w  #2,18(a5)               ; XCOUNT = 2
        move.w  #$0203,22(a5)           ; HOP=2, OP=3

        lea     2(a1),a3
        move.l  a3,(a5)                 ; SRC_ADDR
        move.l  d4,14(a5)               ; DST_ADDR
        move.w  d2,20(a5)               ; YCOUNT
        move.b  #$c0,24(a5)             ; GO
        move.l  d0,d4                   ; d4 += h * 4

        ; 2. Clear p1 & p2 in ONE blit (HOP=0, OP=0, XCOUNT=2)
        move.w  #$0000,22(a5)           ; HOP=0, OP=0
        move.w  d7,4(a5)                ; ENDMASK1
        move.w  d7,8(a5)                ; ENDMASK3
        move.w  d6,12(a5)               ; DST_YINC (166 or 334)
        move.l  a3,14(a5)               ; DST_ADDR
        move.w  d2,20(a5)               ; YCOUNT
        move.b  #$c0,24(a5)             ; GO

        ; 3. Set p3 in ONE blit (HOP=0, OP=15, XCOUNT=1, DST_XINC=0)
        move.b  #15,23(a5)              ; OP=15
        move.w  #1,18(a5)               ; XCOUNT=1
        clr.w   10(a5)                  ; DST_XINC=0
        addq.w  #2,d6                   ; 168 or 336
        move.w  d6,12(a5)               ; DST_YINC
        lea     6(a1),a3
        move.l  a3,14(a5)               ; DST_ADDR
        move.w  d2,20(a5)               ; YCOUNT
        move.b  #$c0,24(a5)             ; GO
.rv_nxt:
        dbra    d5,.rv_lp
.rv_pop:
        addq.l  #4,sp
        lea     ste_entry(pc),a3
        lea     GOAL_A5.l,a5
.rv_ret:
        rts

; ---------------------------------------------------------------------------
; ste_restore_radar: reverse-order restore of V-line p1/p2 + p3 clear (2 blits/line)
; ---------------------------------------------------------------------------
ste_restore_radar:
        movea.l STE_CUR_RAD-ste_entry(a3),a6
        move.w  DBR_CNT(a6),d5
        beq.w   .rr_done
        clr.w   DBR_CNT(a6)

        move.w  d5,d0
        lsl.w   #2,d0
        move.w  d0,d1
        add.w   d0,d0
        add.w   d1,d0                   ; d5 * 12
        movea.l DBR_STK(a6),a2
        adda.w  d0,a2

        lea     BLT_SRC_ADDR.w,a5
        move.w  #$ffff,6(a5)            ; ENDMASK2
        move.w  #2,-4(a5)               ; SRC_XINC = 2
        move.w  #2,-2(a5)               ; SRC_YINC = 2
        clr.b   25(a5)                  ; SKEW = 0

        subq.w  #1,d5
.rr_lp:
        lea     -12(a2),a2
        move.l  (a2),d0                 ; dst
        move.l  4(a2),d1                ; sav
        move.w  8(a2),d2                ; h | (stipple << 15)
        move.w  10(a2),d3               ; mask
        move.w  #RING_STRIDE-2,d6
        bclr    #15,d2
        beq.s   .rr_yok
        move.w  #2*RING_STRIDE-2,d6
.rr_yok:
        ; 1. Restore p1 & p2 in ONE blit
        move.w  #$ffff,4(a5)            ; ENDMASK1
        move.w  #$ffff,8(a5)            ; ENDMASK3
        move.w  #2,10(a5)               ; DST_XINC = 2
        move.w  d6,12(a5)               ; DST_YINC (166 or 334)
        move.w  #2,18(a5)               ; XCOUNT = 2
        move.w  #$0203,22(a5)           ; HOP=2, OP=3

        move.l  d1,(a5)                 ; SRC_ADDR
        addq.l  #2,d0
        move.l  d0,14(a5)               ; DST_ADDR
        move.w  d2,20(a5)               ; YCOUNT
        move.b  #$c0,24(a5)             ; GO

        ; 2. Clear p3 in ONE blit
        move.w  #$0000,22(a5)           ; HOP=0, OP=0
        move.w  d3,4(a5)                ; ENDMASK1
        clr.w   10(a5)                  ; DST_XINC = 0
        addq.w  #2,d6
        move.w  d6,12(a5)               ; DST_YINC (168 or 336)
        move.w  #1,18(a5)               ; XCOUNT = 1
        addq.l  #4,d0
        move.l  d0,14(a5)               ; DST_ADDR
        move.w  d2,20(a5)               ; YCOUNT
        move.b  #$c0,24(a5)             ; GO
        dbra    d5,.rr_lp
        lea     GOAL_A5.l,a5
.rr_done:
        rts

; ---------------------------------------------------------------------------
; ste_restore_dots: reverse-order restore of DBR_DOT_CNT 20-byte 2x2 dot records
; ---------------------------------------------------------------------------
ste_restore_dots:
        movea.l STE_CUR_RAD-ste_entry(a3),a6
        move.w  DBR_DOT_CNT(a6),d0
        beq.s   .rd_done
        clr.w   DBR_DOT_CNT(a6)
        move.w  d0,d1
        mulu.w  #20,d1
        movea.l DBR_DOT_SAV(a6),a1
        adda.w  d1,a1
        subq.w  #1,d0
.rd_lp:
        lea     -20(a1),a1
        movea.l (a1),a0
        move.l  4(a1),(a0)
        move.l  8(a1),4(a0)
        move.l  12(a1),RING_STRIDE(a0)
        move.l  16(a1),RING_STRIDE+4(a0)
        dbra    d0,.rd_lp
.rd_done:
        rts

; ---------------------------------------------------------------------------
; ste_draw_radar_dots_direct: draw all 22 players + ball directly onto DB_RING
;                             using STE_RAD_DIV_TBL LUT + dedicated DB_DOT_SAV
; ---------------------------------------------------------------------------
ste_draw_radar_dots_direct:
        movea.l STE_CUR_RAD-ste_entry(a3),a0
        movea.l DBR_DOT_SAV(a0),a2
        clr.w   DBR_DOT_CNT(a0)

        move.w  -$2bbc(a5),-(sp)        ; save ball_y
        move.w  -$2bc0(a5),-(sp)        ; save ball_x
        movea.l -$4722(a5),a6           ; player 0 struct
        move.l  -$472a(a5),d5           ; team A ptr (Red)
        move.l  STE_RAD_KEY1-ste_entry(a3),d4 ; hi.w = rx, lo.w = ry
        lea     STE_RAD_DIV_TBL.l,a5
        move.w  #21,d7                  ; 22 players
.drd_plp:
        tst.l   $14c(a6)
        beq.s   .drd_pnxt
        tst.l   $176(a6)
        bne.s   .drd_pnxt
        move.w  (a6),d0
        move.w  4(a6),d1
        tst.w   STE_RAD_KEY2+2-ste_entry(a3)
        beq.s   .drd_nosw
        exg     d0,d1
.drd_nosw:
        tst.w   d0
        bpl.s   .px_pos
        moveq   #0,d0
.px_pos:
        cmp.w   #2044,d0
        ble.s   .px_ok2
        move.w  #2044,d0
.px_ok2:
        lsr.w   #1,d0
        and.w   #$3fe,d0
        move.w  0(a5,d0.w),d0
        swap    d4
        add.w   d4,d0
        swap    d4

        tst.w   d1
        bpl.s   .py_pos
        moveq   #0,d1
.py_pos:
        cmp.w   #2044,d1
        ble.s   .py_ok2
        move.w  #2044,d1
.py_ok2:
        lsr.w   #1,d1
        and.w   #$3fe,d1
        move.w  0(a5,d1.w),d1
        add.w   d4,d1

        cmp.l   $14(a6),d5
        beq.s   .drd_red
        moveq   #1,d6                   ; White
        bsr.s   .plot_2x2
        bra.s   .drd_pnxt
.drd_red:
        moveq   #0,d6                   ; Red
        bsr.s   .plot_2x2
.drd_pnxt:
        adda.w  #$666,a6
        dbra    d7,.drd_plp

        ; Ball dot (white)
        move.w  (sp)+,d0
        move.w  (sp)+,d1
        tst.w   STE_RAD_KEY2+2-ste_entry(a3)
        beq.s   .drd_bsw
        exg     d0,d1
.drd_bsw:
        tst.w   d0
        bpl.s   .bx_pos
        moveq   #0,d0
.bx_pos:
        cmp.w   #2044,d0
        ble.s   .bx_ok2
        move.w  #2044,d0
.bx_ok2:
        lsr.w   #1,d0
        and.w   #$3fe,d0
        move.w  0(a5,d0.w),d0
        swap    d4
        add.w   d4,d0
        swap    d4

        tst.w   d1
        bpl.s   .by_pos
        moveq   #0,d1
.by_pos:
        cmp.w   #2044,d1
        ble.s   .by_ok2
        move.w  #2044,d1
.by_ok2:
        lsr.w   #1,d1
        and.w   #$3fe,d1
        move.w  0(a5,d1.w),d1
        add.w   d4,d1
        moveq   #1,d6
        bsr.s   .plot_2x2
        lea     GOAL_A5.l,a5
.pl_ret2:
        rts

; Plot 2x2 dot (d6: 1=White p1|p3, 0=Red p2|p3) at (d0=x, d1=y)
.plot_2x2:
        tst.w   d1
        bmi.s   .pl_ret2
        cmp.w   #198,d1
        bgt.s   .pl_ret2
        add.w   DBD_HSCR(a4),d0
        bmi.s   .pl_ret2
        move.w  d0,d2
        lsr.w   #4,d2                   ; col
        cmp.w   #21,d2
        bhs.s   .pl_ret2

        add.w   d1,d1
        lea     STE_Y168_TBL.l,a1
        moveq   #0,d3
        move.w  0(a1,d1.w),d3
        moveq   #0,d1
        move.w  d2,d1
        lsl.w   #3,d1
        add.l   d1,d3
        movea.l DBD_START(a4),a1
        adda.l  d3,a1

        and.w   #15,d0
        cmp.w   #15,d0
        beq.s   .pl_split

        ; Fast inlined 2-row non-split plot with single 20B DB_DOT_SAV record
        movea.l STE_CUR_RAD-ste_entry(a3),a0
        cmpi.w  #25,DBR_DOT_CNT(a0)
        bhs.s   .pl_ret
        addq.w  #1,DBR_DOT_CNT(a0)
        move.w  #$c000,d3
        lsr.w   d0,d3                   ; mask
        move.w  d3,d0
        not.w   d0                      ; ~mask

        move.l  a1,(a2)+
        move.l  (a1),(a2)+
        move.l  4(a1),(a2)+
        move.l  RING_STRIDE(a1),(a2)+
        move.l  RING_STRIDE+4(a1),(a2)+

        ; Row 0
        and.w   d0,(a1)
        or.w    d3,6(a1)
        tst.w   d6
        beq.s   .r0_red
        or.w    d3,2(a1)
        and.w   d0,4(a1)
        bra.s   .r1_go
.r0_red:
        and.w   d0,2(a1)
        or.w    d3,4(a1)
.r1_go:
        ; Row 1
        lea     RING_STRIDE(a1),a1
        and.w   d0,(a1)
        or.w    d3,6(a1)
        tst.w   d6
        beq.s   .r1_red
        or.w    d3,2(a1)
        and.w   d0,4(a1)
        rts
.r1_red:
        and.w   d0,2(a1)
        or.w    d3,4(a1)
.pl_ret:
        rts

.pl_split:
        moveq   #1,d3
        moveq   #-2,d0                  ; ~$0001
        bsr.s   .pl_2row
        cmpi.w  #20,d2
        bhs.s   .pl_ret
        lea     8(a1),a1
        move.w  #$8000,d3
        move.w  #$7fff,d0
.pl_2row:
        movea.l STE_CUR_RAD-ste_entry(a3),a0
        cmpi.w  #25,DBR_DOT_CNT(a0)
        bhs.s   .pl_ret
        addq.w  #1,DBR_DOT_CNT(a0)
        move.l  a1,(a2)+
        move.l  (a1),(a2)+
        move.l  4(a1),(a2)+
        move.l  RING_STRIDE(a1),(a2)+
        move.l  RING_STRIDE+4(a1),(a2)+
        and.w   d0,(a1)
        or.w    d3,6(a1)
        tst.w   d6
        beq.s   .p2_r0
        or.w    d3,2(a1)
        and.w   d0,4(a1)
        bra.s   .p2_row1
.p2_r0:
        and.w   d0,2(a1)
        or.w    d3,4(a1)
.p2_row1:
        and.w   d0,RING_STRIDE(a1)
        or.w    d3,RING_STRIDE+6(a1)
        tst.w   d6
        beq.s   .p2_r1
        or.w    d3,RING_STRIDE+2(a1)
        and.w   d0,RING_STRIDE+4(a1)
        rts
.p2_r1:
        and.w   d0,RING_STRIDE+2(a1)
        or.w    d3,RING_STRIDE+4(a1)
        rts

; ---------------------------------------------------------------------------
; ste_scan_rect: a0=Physbase src, a1=list, d0=y, d1=x_byte, d2=w_words, d3=h, d7=max
; Entry format (10B): dst_off.w, p0.w, p1.w, p2.w, type.w (0=p0, 1=p1, 2=p2, 3=multi)
; Returns d0.w = entry count
; ---------------------------------------------------------------------------
ste_scan_rect:
        movem.l d1-d7/a0-a2/a6,-(sp)
        movea.w d7,a6                   ; save max_entries
        move.w  d0,d4
        mulu.w  #RING_STRIDE,d4
        add.w   d1,d4                   ; d4.w = cur dst_off

        move.w  d2,d5
        lsl.w   #3,d5                   ; w_words * 8
        move.w  #160,d6
        sub.w   d5,d6                   ; src_row_delta
        move.w  #RING_STRIDE,d1
        sub.w   d5,d1                   ; dst_row_delta
        move.w  d6,d5                   ; d5 = src_row_delta
        move.w  d1,d6                   ; d6 = dst_row_delta

        subq.w  #1,d2
        movea.w d2,a2                   ; a2 = w_words - 1
        subq.w  #1,d3                   ; d3 = h - 1
.sc_ylp:
        move.w  a2,d2
.sc_xlp:
        move.l  (a0)+,d0                ; p0 | p1
        bne.s   .sc_nz
        tst.w   (a0)                    ; p2
        bne.s   .sc_nz
        addq.l  #4,a0                   ; skip p2, p3
        addq.w  #8,d4
        dbra    d2,.sc_xlp
        bra.s   .sc_ny
.sc_nz:
        move.w  (a0)+,d1                ; p2
        addq.l  #2,a0                   ; skip p3
        move.w  d4,(a1)+                ; dst_off
        move.l  d0,(a1)+                ; p0, p1
        move.w  d1,(a1)+                ; p2
        tst.w   d1                      ; p2 == 0?
        bne.s   .sc_has_p2
        tst.w   d0                      ; p1 == 0?
        bne.s   .sc_chk_p1
        clr.w   (a1)+                   ; type 0: p0-only (Black)
        bra.s   .sc_cap
.sc_chk_p1:
        swap    d0
        tst.w   d0                      ; p0 == 0?
        bne.s   .sc_col
        move.w  #1,(a1)+                ; type 1: p1-only (White)
        bra.s   .sc_cap
.sc_has_p2:
        tst.l   d0                      ; p0 == 0 && p1 == 0?
        bne.s   .sc_col
        move.w  #2,(a1)+                ; type 2: p2-only (Red)
        bra.s   .sc_cap
.sc_col:
        move.w  #3,(a1)+                ; type 3: multi-plane
.sc_cap:
        addq.w  #8,d4
        subq.w  #1,d7
        beq.s   .sc_done
        dbra    d2,.sc_xlp
.sc_ny:
        adda.w  d5,a0
        add.w   d6,d4
        dbra    d3,.sc_ylp
.sc_done:
        move.w  a6,d0
        sub.w   d7,d0
        movem.l (sp)+,d1-d7/a0-a2/a6
        rts

; ---------------------------------------------------------------------------
; ste_restore_sparse: reverse-order restore of DBD_SP_CNT 12-byte records
; ---------------------------------------------------------------------------
ste_restore_sparse:
        move.w  DBD_SP_CNT(a4),d0
        beq.s   .sp_rdone
        move.w  d0,d1
        lsl.w   #2,d1                   ; d0 * 4
        move.w  d1,d2
        add.w   d1,d1                   ; d0 * 8
        add.w   d2,d1                   ; d0 * 12
        movea.l DBD_SAV(a4),a1
        adda.l  #DB_SP_SAV_OFF,a1
        adda.w  d1,a1
        subq.w  #1,d0
.sp_rlp:
        lea     -12(a1),a1
        movea.l (a1),a0
        move.l  4(a1),(a0)+
        move.l  8(a1),(a0)
        dbra    d0,.sp_rlp
        clr.w   DBD_SP_CNT(a4)
.sp_rdone:
        rts

; ---------------------------------------------------------------------------
; ste_draw_sparse_list: a0=list, d5=count, a4=DB_DESC (restores a5=GOAL_A5)
; ---------------------------------------------------------------------------
ste_draw_sparse_list:
        tst.w   d5
        ble.w   .sp_ret
        move.w  DBD_SP_CNT(a4),d0
        move.w  d0,d1
        lsl.w   #2,d1                   ; d0 * 4
        move.w  d1,d2
        add.w   d1,d1                   ; d0 * 8
        add.w   d2,d1                   ; d0 * 12
        movea.l DBD_SAV(a4),a2
        adda.l  #DB_SP_SAV_OFF,a2
        adda.w  d1,a2
        movea.l DBD_START(a4),a5
        move.w  DBD_HSCR(a4),d6
        subq.w  #1,d5
.sp_lp:
        cmpi.w  #680,DBD_SP_CNT(a4)
        bhs.w   .sp_end
        moveq   #0,d0
        move.w  (a0)+,d0                ; dst_off
        lea     0(a5,d0.l),a1
        move.l  a1,(a2)+
        move.l  (a1),(a2)+
        move.l  4(a1),(a2)+
        addq.w  #1,DBD_SP_CNT(a4)

        move.w  (a0)+,d0                ; p0
        move.w  (a0)+,d1                ; p1
        move.w  (a0)+,d2                ; p2
        move.w  (a0)+,d3                ; type (0..3)
        bne.s   .sp_not_t0

        ; Type 0: p0-only (Black, color 9)
        and.l   #$0000ffff,d0
        ror.l   d6,d0
        or.w    d0,(a1)
        or.w    d0,6(a1)
        not.w   d0
        and.w   d0,2(a1)
        and.w   d0,4(a1)
        swap    d0
        tst.w   d0
        beq.s   .sp_nxt
        lea     8(a1),a1
        move.l  a1,(a2)+
        move.l  (a1),(a2)+
        move.l  4(a1),(a2)+
        addq.w  #1,DBD_SP_CNT(a4)
        or.w    d0,(a1)
        or.w    d0,6(a1)
        not.w   d0
        and.w   d0,2(a1)
        and.w   d0,4(a1)
.sp_nxt:
        dbra    d5,.sp_lp
.sp_end:
        lea     GOAL_A5.l,a5
.sp_ret:
        rts

.sp_not_t0:
        subq.w  #1,d3
        bne.s   .sp_not_t1

        ; Type 1: p1-only (White, color 10)
        and.l   #$0000ffff,d1
        ror.l   d6,d1
        or.w    d1,2(a1)
        or.w    d1,6(a1)
        not.w   d1
        and.w   d1,(a1)
        and.w   d1,4(a1)
        swap    d1
        tst.w   d1
        beq.s   .sp_nxt
        lea     8(a1),a1
        move.l  a1,(a2)+
        move.l  (a1),(a2)+
        move.l  4(a1),(a2)+
        addq.w  #1,DBD_SP_CNT(a4)
        or.w    d1,2(a1)
        or.w    d1,6(a1)
        not.w   d1
        and.w   d1,(a1)
        and.w   d1,4(a1)
        dbra    d5,.sp_lp
        bra.s   .sp_end

.sp_not_t1:
        subq.w  #1,d3
        bne.s   .sp_col

        ; Type 2: p2-only (Red, color 12)
        and.l   #$0000ffff,d2
        ror.l   d6,d2
        or.w    d2,4(a1)
        or.w    d2,6(a1)
        not.w   d2
        and.w   d2,(a1)
        and.w   d2,2(a1)
        swap    d2
        tst.w   d2
        beq.s   .sp_nxt
        lea     8(a1),a1
        move.l  a1,(a2)+
        move.l  (a1),(a2)+
        move.l  4(a1),(a2)+
        addq.w  #1,DBD_SP_CNT(a4)
        or.w    d2,4(a1)
        or.w    d2,6(a1)
        not.w   d2
        and.w   d2,(a1)
        and.w   d2,2(a1)
        dbra    d5,.sp_lp
        bra.w   .sp_end

.sp_col:
        ; Type 3: multi-plane fallback
        and.l   #$0000ffff,d0
        ror.l   d6,d0
        and.l   #$0000ffff,d1
        ror.l   d6,d1
        and.l   #$0000ffff,d2
        ror.l   d6,d2
        move.l  d0,d7
        or.l    d1,d7
        or.l    d2,d7
        not.l   d7
        and.w   d7,(a1)
        or.w    d0,(a1)
        and.w   d7,2(a1)
        or.w    d1,2(a1)
        and.w   d7,4(a1)
        or.w    d2,4(a1)
        not.w   d7
        or.w    d7,6(a1)

        swap    d7
        cmp.w   #$ffff,d7
        beq.w   .sp_nxt
        lea     8(a1),a1
        move.l  a1,(a2)+
        move.l  (a1),(a2)+
        move.l  4(a1),(a2)+
        addq.w  #1,DBD_SP_CNT(a4)
        swap    d0
        swap    d1
        swap    d2
        and.w   d7,(a1)
        or.w    d0,(a1)
        and.w   d7,2(a1)
        or.w    d1,2(a1)
        and.w   d7,4(a1)
        or.w    d2,4(a1)
        not.w   d7
        or.w    d7,6(a1)
        dbra    d5,.sp_lp
        bra.w   .sp_end

; ---------------------------------------------------------------------------
; ste_queue_ctrl_line: hooked at -$7a9a(a5) ($0e5b6a), a0=team struct, a5=GOAL_A5
; Preserves replay stream (#$d8ef, x, y) and queues human-control underline
; ---------------------------------------------------------------------------
ste_queue_ctrl_line:
        clr.l   $34(a0)
        tst.l   $2c(a0)
        beq.s   .qc_ret
        movem.l d0-d2/a1-a4,-(sp)
        movea.l $30(a0),a4
        tst.l   $40e(a4)
        beq.s   .qc_pop
        move.w  (a4),d0
        move.w  4(a4),d1
        movea.l -$3678(a5),a1
        move.w  #$d8ef,(a1)+
        move.w  d0,(a1)+
        move.w  d1,(a1)+
        move.l  a1,-$3678(a5)

        sub.w   -$2ce4(a5),d0
        sub.w   -$2ce0(a5),d1
        tst.w   -$6cc8(a5)
        beq.s   .qc_noexg
        exg     d0,d1
.qc_noexg:
        subq.w  #8,d0
        add.w   #12,d1
        move.w  -$6cca(a5),d2           ; zoom (0 or 1)
        beq.s   .qc_z1
        lsr.w   #1,d0
        lsr.w   #1,d1
.qc_z1:
        cmp.w   #$13f,d0
        bhs.s   .qc_pop
        cmp.w   #$c7,d1
        bhs.s   .qc_pop

        lea     ste_entry(pc),a3
        move.w  STE_CTRL_CNT-ste_entry(a3),d2
        cmp.w   #2,d2
        bhs.s   .qc_pop
        addq.w  #1,STE_CTRL_CNT-ste_entry(a3)
        lsl.w   #3,d2
        lea     STE_CTRL_BUF(pc),a2
        adda.w  d2,a2
        move.w  d0,(a2)+
        move.w  d1,(a2)+
        move.w  -$6cca(a5),(a2)+
        clr.w   (a2)
.qc_pop:
        movem.l (sp)+,d0-d2/a1-a4
.qc_ret:
        rts

; ---------------------------------------------------------------------------
; ste_draw_ctrl_lines: draw queued human-control underlines into DB_RING + DB_SP_SAV
; ---------------------------------------------------------------------------
ste_draw_ctrl_lines:
        move.w  STE_CTRL_CNT-ste_entry(a3),d5
        ble.w   .dc_ret
        move.w  DBD_SP_CNT(a4),d0
        move.w  d0,d1
        lsl.w   #2,d1
        move.w  d1,d2
        add.w   d1,d1
        add.w   d2,d1                   ; d0 * 12
        movea.l DBD_SAV(a4),a2
        adda.l  #DB_SP_SAV_OFF,a2
        adda.w  d1,a2

        lea     STE_CTRL_BUF(pc),a0
        subq.w  #1,d5
.dc_lp:
        move.w  (a0)+,d0                ; x
        move.w  (a0)+,d1                ; y
        move.w  (a0)+,d2                ; zoom (0 or 1)
        addq.l  #2,a0
        cmp.w   #200,d1
        bhs.w   .dc_nxt
        add.w   DBD_HSCR(a4),d0
        move.w  d0,d3
        lsr.w   #4,d3                   ; col
        cmp.w   #21,d3
        bhs.w   .dc_nxt

        and.w   #15,d0                  ; shift (0..15)
        lsl.w   #2,d0
        lea     -$35b0(a5),a6           ; Zoom 1 mask table (16px)
        tst.w   d2
        beq.s   .dc_tbl
        lea     -$3570(a5),a6           ; Zoom 2 mask table (8px)
.dc_tbl:
        move.l  0(a6,d0.w),d4           ; d4 = hi_word | lo_word

        add.w   d1,d1
        lea     STE_Y168_TBL.l,a1
        moveq   #0,d6
        move.w  0(a1,d1.w),d6
        moveq   #0,d1
        move.w  d3,d1
        lsl.w   #3,d1
        add.l   d1,d6
        movea.l DBD_START(a4),a1
        adda.l  d6,a1

        ; High word (col)
        swap    d4
        tst.w   d4
        beq.s   .dc_lo
        cmpi.w  #680,DBD_SP_CNT(a4)
        bhs.s   .dc_ret
        move.l  a1,(a2)+
        move.l  (a1),(a2)+
        move.l  4(a1),(a2)+
        addq.w  #1,DBD_SP_CNT(a4)
        or.w    d4,(a1)
        or.w    d4,6(a1)
        not.w   d4
        and.w   d4,2(a1)
        and.w   d4,4(a1)

.dc_lo:
        swap    d4
        tst.w   d4
        beq.s   .dc_nxt
        cmp.w   #20,d3
        bhs.s   .dc_nxt
        cmpi.w  #680,DBD_SP_CNT(a4)
        bhs.s   .dc_ret
        lea     8(a1),a1
        move.l  a1,(a2)+
        move.l  (a1),(a2)+
        move.l  4(a1),(a2)+
        addq.w  #1,DBD_SP_CNT(a4)
        or.w    d4,(a1)
        or.w    d4,6(a1)
        not.w   d4
        and.w   d4,2(a1)
        and.w   d4,4(a1)

.dc_nxt:
        dbra    d5,.dc_lp
.dc_ret:
        rts
