; Brutal Kick Off — Dual-Binary Atari STE Engine (KO2STE + Relocated Speedball 2)
; Loaded at $16a000. Reclaims $082000..$0b6fff via K2LA 4 KiB KRD-cache clamp!

        org     $16a000

KO2_A4          equ     $0284aa

        ifd COMPACT
        fail    "BKOSTE requires 2MB+ non-compact mode"
        else
; Reclaimed $082000..$0b6fff (212 KB) for relocated Speedball 2 & 32x32 sprite pools
SB2_SIM_BASE    equ     $082000         ; 40 KB SB2SIM.SB2 (actual ~23.8 KB)
SB2_STATE       equ     $08c000         ; 32 KB live SB2_STATE (actual 24,064B)
SB2_STA_PRELOAD equ     $094000         ; 32 KB pristine SB2STA.SB2 snapshot (24,064B)
BKO_SAV32_A     equ     $09c000         ; 12 KB (16 x 768B save-under for 32x32 sprites)
BKO_SAV32_B     equ     $09f000         ; 12 KB
BKO_SAV32_C     equ     $0a2000         ; 12 KB
BKO_SPR16_BASE  equ     $0a5000         ; 24 KB BKOSPR16.SPR (90 x 256B = 23,040B)
BKO_STK32_A     equ     $0ab000         ; 256B (16 x 16B restore stack)
BKO_STK32_B     equ     $0ab100         ; 256B
BKO_STK32_C     equ     $0ab200         ; 256B
BKO_SPR32_LIST  equ     $0ab300         ; 128B (16 x 8B active 32x32 draw requests)
BKO_REM_P0      equ     $0ab380         ; 128B (32 x 4B Plane-0 13->12 remap scratch)

STE_SND_PRELOAD equ     $19d000         ; 76 KB BKOSND.SND ($19d000..$1affff, 22,376B used)
BKO_PIT_BUF     equ     $17a000         ; 64,544B active hybrid BKOPITx.STE ($17a000..$189c1f)
SKO_PIT_BUF     equ     BKO_PIT_BUF
SKO_KO2_TILES   equ     $17dc20         ; +15392: 256 KO2 3bpp tiles
SKO_SENSI_TILES equ     $183c20         ; +39968: 256 SB2 steel 3bpp tiles
BKO_SPR32_BASE  equ     $18a000         ; 76,544B BKOSPR32.SPR ($18a000..$19caff)
BKO_SPR32_BODY  equ     $18a500         ; +1280: 147 x 512B plane-grouped 32x32 sprites
BKO_SPR32_RIV_P0 equ    $1b0000         ; 4MB+ pre-baked rival Plane-0 (147*32*4 = 18,816B, <$200000!)
RAD_SCRATCH     equ     $10c400
RENDER_SP       equ     $10e000
ALIAS_DELTA     equ     $100000
BUF_COUNT       equ     3
; Active dual palettes ($0bf000..$0bf01f: 16B SB2 Steel North + 16B KO2 Turf South)
STE_PIT_PAL     equ     $0bf000
STE_PIT_PAL_S   equ     $0bf000         ; Speedball 2 North colors 0..7
STE_PIT_PAL_K   equ     $0bf010         ; Kick Off 2 South colors 0..7
STE_PIT_MAP     equ     $0bf020         ; legacy symbol
STE_PIT_TILES   equ     $0c0e20         ; legacy symbol

; Ring buffers & relocated save pools ($0b7000..$0befff, zero collision with $078000!)
STE_RING_A      equ     $0d0000
STE_RING_B      equ     $0e2800
STE_SAV_A       equ     $0b7000         ; $0b7000..$0b8fff (8 KB)
STE_SAV_B       equ     $0b9000         ; $0b9000..$0bafff (8 KB)
STE_HUD_SAV_A   equ     $168000         ; $168000..$168fff (4 KB — full 4-box HUD save-under!)
STE_HUD_SAV_B   equ     $169000         ; $169000..$169fff (4 KB — full 4-box HUD save-under!)
STE_HUD_MASK    equ     $0bc000         ; $0bc000..$0bcbff (box headers + 1bpp planes)
STE_HUD_SRC     equ     $07f1c0         ; KO2 hidden bottom HUD (16 lines x 160B)
STE_RPOOL_A     equ     $0bb000         ; $0bb000..$0bb7ff (2 KB)
STE_RPOOL_B     equ     $0bb800         ; $0bb800..$0bbfff (2 KB)

; Metadata in mid-RAM ($0bd000..$0be07f)
STE_STK_A       equ     $0bd000         ; 32 x 16B = 512B -> $0bd200
STE_STK_B       equ     $0bd200         ; 32 x 16B = 512B -> $0bd400
STE_RLR_A       equ     $0bd400         ; 448B -> $0bd5c0
STE_RLR_B       equ     $0bd5c0         ; 448B -> $0bd780
STE_SPR_LIST    equ     $0bd780         ; 32 x 16B = 512B -> $0bd980
STE_RAD_CACHE   equ     $0bd980         ; 24 x 8B  = 192B -> $0bda40
STE_RDR_A       equ     $0bda40         ; 48 x 12B = 576B -> $0bdc80
STE_RDR_B       equ     $0bdc80         ; 48 x 12B = 576B -> $0bdec0
STE_Y168_TBL    equ     $0bdec0         ; 224 x 2B = 448B y*168 LUT -> $0be080

; 2 MB+ Upper-RAM Pre-Baked Caches ($10e800..$1674ff)
STE_RAD_BAKE    equ     $10e800         ; 160 KB (5 scales x 32 KB)
STE_SPR_CACHE   equ     $136800         ; 160 KB (640 x 256B sprites)
STE_MAP32       equ     $15e800         ;  30 KB (7,680 x 4B tile ptrs)
STE_DOT_XLUT    equ     $166000         ; 5.3 KB (336 x 16B radar dot X-LUT)
STE_ARENA_END   equ     $1afffc         ; Bus-Error + anti-alias probe address ($1afffc vs $0afffc)

        endif

RING_STRIDE     equ     168             ; 336 pixels = 21 x 16px words (4bpp)
RING_H          equ     224             ; 14 tile rows = 224 scanlines
RING_ROWS       equ     14              ; 224 / 16
RING_BYTES      equ     37632           ; 224 * 168
PITCH_VIS_H     equ     200             ; full 320x200 pitch!
HUD_SCR_Y       equ     183             ; transparent HUD top scanline (183..198)

; Buffer descriptor offsets (64 bytes per buffer: DB_A at 0, DB_B at 64, DB_C at 128)
DB_RING         equ     0               ; .l ring base ($0d0000 / $0e2800 / $0f5000)
DB_SAV          equ     4               ; .l save-under base
DB_STK          equ     8               ; .l sprite restore stack base
DB_RPOOL        equ     12              ; .l radar line save pool base (2 KB)
DB_RLR          equ     16              ; .l radar line record base (256 x 4B)
DB_RDR          equ     20              ; .l radar dot record base (48 x 12B)
DB_TX           equ     24              ; .w last tile X drawn into this ring
DB_TY           equ     26              ; .w last tile Y drawn into this ring
DB_SCNT         equ     28              ; .w sprites drawn onto this ring (0..32)
DB_RLCNT        equ     30              ; .w radar words drawn onto this ring (0..254)
DB_RDCNT        equ     32              ; .w radar dots + UL drawn onto this ring (0..48)
DB_WTGT         equ     34              ; .w reserved
DB_START        equ     36              ; .l display start addr (RING + y0*168 + tx*8)
DB_WRAP         equ     40              ; .l display wrap addr  (RING + tx*8)
DB_WRAPY        equ     44              ; .w wrap scanline
DB_HSCR         equ     46              ; .w fine hscroll (0..15)
DB_HUDSAV       equ     48              ; .l HUD save-under base
DB_WY           equ     52              ; .w camera map Y matching this ring buffer (for Timer B split!)
DB_HUD_T        equ     52              ; legacy alias
DB_HUD_B        equ     56              ; .l unused
DB_HUD_H1       equ     60              ; .w HUD segment count drawn on this ring (0..4)
DB_HUD_H2       equ     62              ; .w unused
DB_SIZE         equ     64

; STE Blitter registers (short I/O addresses $ffff8a20..$ffff8a3d)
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

; Fixed Jump Table & Header at $0c8000
ste_entry:
        dc.w    $6000,ste_boot_entry-(ste_entry+2) ; +$00 (forced 4-byte bra.w -> $6000 magic!)
        bra.w   ste_cleanup             ; +$04
STE_SND_SIZE:   dc.l    0               ; +$08
        bra.w   ste_load_pitch          ; +$0c

ste_boot_entry:
        movem.l d0-d7/a0-a6,-(sp)
        bsr.w   ste_install_hooks
        movem.l (sp)+,d0-d7/a0-a6
        jmp     $010000.l

; ---------------------------------------------------------------------------
; Audio State variables (+$10 = STE_SND_BASE, read by ko2_bridge.s!)
; ---------------------------------------------------------------------------
STE_SND_BASE:   dc.l    0               ; +$10: base of AMIGASND.BIN in KO2 heap
STE_SCRIPT_ST:  dc.l    0
STE_SCRIPT_PTR: dc.l    0
STE_REPEAT_CNT: dc.w    0
STE_SND_PEND:   dc.b    0
STE_SND_STOP:   dc.b    0
STE_SND_PITCH:  dc.b    0
STE_SND_PAD:    dc.b    0
STE_DMA_CNT:    dc.w    0

; ---------------------------------------------------------------------------
; Triple-Buffered Video & Engine State (+$24 = STE_PITCH_OK)
; ---------------------------------------------------------------------------
STE_PITCH_OK:   dc.w    0               ; +$24: 1 = AMIGAPx.STE loaded & pre-baked
STE_BIG_RAM:    dc.w    0               ; 1 = STE arena verified
STE_4MB_RAM:    dc.w    0               ; 1 = 4 MB+ RAM verified (enables BKO_SPR32_RIV_P0!)
BKO_DMA_LOCK:   dc.w    0               ; VBL countdown blocking low-prio KO2 SFX during voice DMA
BKO_HUD_SB2_SIG: dc.l   0               ; packed SB2 HUD state signature for instant dirty check
BKO_JAG_OK:     dc.b    0               ; 0=unprobed, 1=STE/Falcon JagPad active, -1=disabled
                even
STE_SHOW_IDX:   dc.w    0               ; newest completed buffer index (0..2)
STE_DISP_IDX:   dc.w    0               ; buffer index currently scanned out by Shifter
STE_PEND_IDX:   dc.w    0               ; buffer index queued in $8201/$03/$0d for next VSync
STE_PEND_HSCR:  dc.w    0               ; hscr matching STE_PEND_IDX (applied after VSync!)
STE_BK_IDX:     dc.w    0               ; backbuffer index being rendered in ste_pu_sup
STE_VBL_SEQ:    dc.w    0               ; seqlock counter incremented in ste_vbl_end
STE_HUD_TICK:   dc.w    0               ; HUD cache refresh counter
STE_HUD_CCNT:   dc.w    0               ; cached non-empty HUD box count (0..4)
STE_HUD_HVALID: dc.w    0               ; 16-bit mask of valid hscr slots in STE_HUD_CACHE
STE_HUD_HASH:   dc.l    -1              ; rolling dirty hash of STE_HUD_SRC
STE_STATS_DIRTY: dc.w   0               ; 1 = returning from Half-Time/Stats ($078000 dirty)
STE_CORNER_PTR: dc.l    0               ; active CORNSEL1/2.IFF ptr (0 = inactive)
STE_CORNER_CX:  dc.w    0               ; corner cursor sprite #636 screen X
STE_CORNER_CY:  dc.w    0               ; corner cursor sprite #636 screen Y
STE_CORNER_DIRTY: dc.w  0               ; bitmask (bits 0..2) of rings needing corner tile redraw
STE_ORIG_TB:    dc.l    0               ; saved KO2 original Timer B vector ($120.w)
STE_ORIG_VBL:   dc.l    0               ; saved TOS original VBL vector ($70.w)
STE_KBD_IOREC:  dc.l    0               ; XBIOS Iorec(1) ptr for 44-cycle Cconis check!
STE_CUR_WX:     dc.w    176             ; current camera world X (pixels)
STE_CUR_WY:     dc.w    64              ; current camera world Y (pixels)
STE_SPR_CNT:    dc.w    0               ; active sprites in STE_SPR_LIST (0..32)
STE_WALKOUT:    dc.w    0               ; 1 = walk-out ($0a->$0b->$01), clears at centre circle ($02)
STE_CUR_60HZ:   dc.w    0               ; 0 = 50 Hz PAL, 1 = 60 Hz NTSC turbo (toggled by 'H')
STE_RAD_C_HCNT: dc.w    0
STE_RAD_C_VCNT: dc.w    0
STE_BK_HSCR:    dc.w    0               ; backbuffer hscr (0..15) during draw
STE_BK_Y0:      dc.w    0               ; backbuffer y0 (0..223) during draw
STE_BK_TX8:     dc.l    0               ; backbuffer tx*8 during draw
STE_UL_DASH:    dc.l    0               ; secondary/pass-target player struct ptr ($fc3f)
STE_FRM_CNT:    dc.l    0               ; published STE frames counter
STE_SAV_ISP:    dc.l    0               ; saved KO2 ISP across ste_pu_sup ($10e000 stack!)

str_60hz:       dc.b    "60 HZ MODE",0
str_50hz:       dc.b    "50 HZ MODE",0
                even

DB_A:
        dc.l    STE_RING_A, STE_SAV_A, STE_STK_A, STE_RPOOL_A, STE_RLR_A, STE_RDR_A
        dc.w    -999, -999, 0, 0, 0, 0
        dc.l    STE_RING_A, STE_RING_A
        dc.w    224, 0
        dc.l    STE_HUD_SAV_A, 0, 0
        dc.w    0, 0
DB_B:
        dc.l    STE_RING_B, STE_SAV_B, STE_STK_B, STE_RPOOL_B, STE_RLR_B, STE_RDR_B
        dc.w    -999, -999, 0, 0, 0, 0
        dc.l    STE_RING_B, STE_RING_B
        dc.w    224, 0
        dc.l    STE_HUD_SAV_B, 0, 0
        dc.w    0, 0
DB_C:
        dc.l    0, 0, 0, 0, 0, 0
        dc.w    -999, -999, 0, 0, 0, 0
        dc.l    0, 0
        dc.w    224, 0
        dc.l    0, 0, 0
        dc.w    0, 0

; ---------------------------------------------------------------------------
; ste_install_hooks: Verify STE arena & patch KO2ENG.BIN ($010000..$024000)
; ---------------------------------------------------------------------------
ste_install_hooks:
        clr.l   STE_SND_BASE
        clr.l   STE_SCRIPT_ST
        clr.l   STE_SCRIPT_PTR
        clr.w   STE_REPEAT_CNT
        clr.b   STE_SND_PEND
        clr.b   STE_SND_STOP
        clr.w   STE_DMA_CNT
        clr.w   BKO_DMA_LOCK
        clr.l   BKO_HUD_SB2_SIG
        clr.b   BKO_JAG_OK
        clr.w   STE_4MB_RAM
        clr.w   STE_PITCH_OK
        clr.w   STE_SHOW_IDX
        clr.w   STE_DISP_IDX
        clr.w   STE_PEND_IDX
        clr.w   STE_PEND_HSCR
        clr.w   STE_VBL_SEQ
        clr.w   STE_HUD_HVALID
        moveq   #-1,d0
        move.l  d0,STE_HUD_HASH
        clr.w   STE_STATS_DIRTY
        clr.l   STE_ORIG_TB
        clr.l   STE_ORIG_VBL
        clr.w   STE_SPR_CNT
        clr.w   STE_WALKOUT
        clr.w   STE_CUR_60HZ
        clr.l   STE_UL_DASH
        move.w  #-1,STE_LOADED_PITCH

        ; Cache XBIOS Iorec(1) keyboard ring-buffer struct for fast Cconis()!
        move.w  #1,-(sp)
        move.w  #14,-(sp)               ; XBIOS #14 Iorec(1)
        trap    #14
        addq.l  #4,sp
        move.l  d0,STE_KBD_IOREC

        ; Probe STE arena & install TRAP #8 ($a0.w) + VBL ($70.w) via Supexec
        pea     ste_inst_trap8(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp
        tst.w   STE_BIG_RAM
        beq.w   .ih_abort               ; Failed arena probe -> leave Classic ST intact!
        tst.w   STE_4MB_RAM
        beq.s   .ih_no4mb
        bsr.w   bko_prebake_riv32_p0    ; 4 MB+: pre-bake rival Plane-0 sheet at $1b0000 once!
.ih_no4mb:

        ; Prebuild 224-entry y*168 LUT ($09c8e0..$09ca9f)
        lea     STE_Y168_TBL.l,a0
        moveq   #0,d0
        move.w  #223,d1
.y168:  move.w  d0,(a0)+
        addi.w  #RING_STRIDE,d0
        dbra    d1,.y168

        ; Apply all 21 6-byte jmp hooks into KO2 ($010000..$0204ac) via compact table
        lea     ste_hook_tbl(pc),a0
        moveq   #(ste_hook_end-ste_hook_tbl)/8-1,d0
.ih_lp: movea.l (a0)+,a1
        move.w  #$4ef9,(a1)+
        move.l  (a0)+,(a1)
        dbra    d0,.ih_lp

        ; Replace KO2's two radar-dot divs.w pairs ($01fd00 & $01fd64, 12B each) with shift fast-path!
        move.w  #$4eb9,d0
        move.l  #ste_rad_div,d1
        move.w  #$6004,d2               ; bra.s +4 (lands on $01fd0c / $01fd70)
        move.w  d0,$01fd00.l
        move.l  d1,$01fd02.l
        move.w  d2,$01fd06.l
        move.w  d0,$01fd64.l
        move.l  d1,$01fd66.l
        move.w  d2,$01fd6a.l

        ; Expand KO2's sprite Y-culling limit from 183 ($b7) to 200 ($c8) for full 320x200 pitch!
        move.w  #PITCH_VIS_H,d1
        move.w  d1,$01a304.l
        move.w  d1,$01a34e.l
        move.w  d1,$01a3c4.l
        move.w  d1,$01a41c.l

        ; Skip ALL KO2 hidden $078000 radar line/dot & solid underline drawers!
        move.w  #$4e75,d1
        move.w  d1,$01fae8.l            ; rts (radar pitch lines)
        move.w  d1,$01fbb4.l            ; rts (radar dot plot 1; keeps $20(a5)/$22(a5) updates!)
        move.w  d1,$01fbf8.l            ; rts (radar dot plot 2)
        move.w  d1,$01fc3c.l            ; rts (radar dot erase — protects STE_SAV_B @ $078000!)
        move.w  d1,$01fca0.l            ; rts (radar ball dot — protects STE_SAV_B @ $078000!)
        move.l  #$60000036,$01f9e0.l    ; bra.w $01fa18 (skip $078000 solid underline!)

        ; Neutralize all 4 live KO2 anti-tamper checksum traps
        move.l  #$4e714e71,d0
        cmpi.l  #$66002b3e,$01e976.l
        bne.s   .ih_at2
        move.l  d0,$01e976.l            ; Trap #1: GK checksum ($01e95c -> bne.w $214b6)
.ih_at2:
        cmpi.l  #$4fef0012,$019918.l
        bne.s   .ih_at3
        move.l  d0,$019918.l            ; Trap #2: $0198f0 checksum -> lea $12(sp),sp
.ih_at3:
        cmpi.l  #$67024ed2,$015c62.l
        bne.s   .ih_at4
        move.l  d0,$015c62.l            ; Trap #3: $015c4a checksum -> jmp (a2)
.ih_at4:
        cmpi.l  #$66002f64,$014956.l
        bne.s   .ih_at_done
        move.l  d0,$014956.l            ; Trap #4: $01493e checksum -> bne.w $0178bc
.ih_at_done:
        bsr.w   sko_install_extra_hooks
        ; Flush 68020/030/040/060 I+D caches after patching KO2 code
        pea     ste_cflush(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp
.ih_abort:
        rts

ste_cflush:
        movem.l d0-d1/a0-a3,-(sp)
        movea.l sp,a2
        movea.l $10.w,a1
        movea.l $2c.w,a3
        lea     .cf_trap(pc),a0
        move.l  a0,$10.w
        move.l  a0,$2c.w
        moveq   #0,d1
        dc.w    $4e7a,$0002             ; movec cacr,d0
        moveq   #1,d1
        dc.w    $f4f8                   ; cpusha bc
        bra.s   .cf_done
.cf_trap:
        movea.l a2,sp
        tst.w   d1
        beq.s   .cf_done
        ori.w   #$0808,d0
        dc.w    $4e7b,$0002             ; movec d0,cacr
.cf_done:
        move.l  a1,$10.w
        move.l  a3,$2c.w
        movem.l (sp)+,d0-d1/a0-a3
        rts

ste_falcon_xbar:
        movem.l a0-a2,-(sp)
        movea.l $8.w,a1
        lea     .fx_berr(pc),a0
        move.l  a0,$8.w
        movea.l sp,a2
        tst.w   $ffff8930.w             ; probe Falcon crossbar
        move.w  #$0001,$ffff8930.w      ; DMAPLAY -> DAC, internal 25.175 MHz clock, no handshake
        clr.w   $ffff8932.w
        clr.w   $ffff8934.w
        clr.b   $ffff8936.w
        move.b  #$03,$ffff8937.w        ; ADDERIN: DAC receives PSG + Matrix (DMA)
        clr.w   $ffff893a.w
        clr.b   $ffff8920.w
.fx_berr:
        movea.l a2,sp
        move.l  a1,$8.w
        movem.l (sp)+,a0-a2
        rts

ste_hook_tbl:
        dc.l    $01849e,ste_load_samples
        dc.l    $0184fe,ste_play_sound
        dc.l    $018506,ste_play_sound_hi
        dc.l    $018598,ste_stop_sound
        dc.l    $018d06,ste_vbl_skip
        dc.l    $018e04,bko_psg_r7_restore
        dc.l    $018e0a,ste_vbl_end
        dc.l    $01c1d0,ste_pitch_update
        dc.l    $01a32c,ste_draw_id     ; intercept spr_id (0..639) -> 256B pre-baked cache!
        dc.l    $01a3a0,ste_draw_id
        dc.l    $01a3f6,ste_draw_id
        dc.l    $01a346,ste_draw2_clip
        dc.l    $01a426,ste_draw_spr_core
        dc.l    $01a83e,ste_erase_spr
        dc.l    $01a376,$01a39c         ; bypass KO2 Classic ST Timer B raster wait 1
        dc.l    $01a3cc,$01a3f2         ; bypass KO2 Classic ST Timer B raster wait 2
        dc.l    $01fa76,ste_rec_ul_dash
        dc.l    $01780e,ste_fast_sqrt
        dc.l    $02024a,ste_fast_cconis ; direct Iorec(1) empty check (skips TRAP #1!)
        dc.l    $01b63e,ste_key_hook    ; in-match 'H' = live 50 Hz <-> 60 Hz toggle!
        dc.l    $01afe6,ste_after_kit_load ; load selected Amiga pitch + prebake STE caches
        dc.l    $0101d6,ste_title_credit   ; draw discreet credit on title screen
        dc.l    $018f70,ste_corner_select  ; modal SELECT CORNER overlay on STE ring buffer
        ifd COMPACT
        dc.l    $01b484,compact_radar_default
        endif
ste_hook_end:

        ifd COMPACT
; Match setup normally clears the D-key latch. Start with it set and
; the native plotter inactive. D then takes KO2's normal enable path.
compact_radar_default:
        move.w  #1,-$1176(a4)
        clr.w   -$0e10(a4)
        clr.w   -$117e(a4)             ; displaced second clear
        jmp     $01b48c.l
        endif

; ---------------------------------------------------------------------------
; Fast KO2 Per-Frame Helpers: Underline, Sqrt, Radar Div, Iorec Cconis, 'H' Key
; ---------------------------------------------------------------------------
ste_rec_ul_dash:
        move.l  a5,STE_UL_DASH
        jmp     $01faae.l

ste_rad_div:
        tst.w   d0
        bmi.s   .srd_div
        tst.w   d1
        bmi.s   .srd_div
        cmpi.w  #16,-$0e0a(a4)
        beq.s   .srd_16
        cmpi.w  #8,-$0e0a(a4)
        beq.s   .srd_8
.srd_div:
        ext.l   d0
        ext.l   d1
        divs.w  -$0e0a(a4),d0
        divs.w  -$0e0a(a4),d1
        rts
.srd_16:
        lsr.w   #4,d0
        lsr.w   #4,d1
        rts
.srd_8:
        lsr.w   #3,d0
        lsr.w   #3,d1
        rts

; GEMDOS can keep typeahead after the BIOS ring empties. Check GEMDOS
; until it reports empty after a key or a return from the front end.
ste_poll_gemdos: dc.w -1
ste_fast_cconis:
        move.l  a0,-(sp)
        tst.w   ste_poll_gemdos
        bne.s   .fc_key
        movea.l STE_KBD_IOREC(pc),a0
        move.w  6(a0),d0                ; ibufhd
        cmp.w   8(a0),d0                ; == ibuftl?
        bne.s   .fc_key
        moveq   #0,d0                   ; empty -> 0 (no TRAP #1!)
        movea.l (sp)+,a0
        rts
.fc_key:
        move.w  #$0b,-(sp)              ; key waiting -> genuine GEMDOS Cconis()
        trap    #1
        addq.l  #2,sp
        move.w  d0,ste_poll_gemdos
        movea.l (sp)+,a0
        rts

ste_key_hook:
        move.w  d0,d1
        andi.w  #$df,d1
        cmpi.w  #'H',d1                 ; 'h' or 'H' = toggle 50 Hz <-> 60 Hz!
        bne.s   .kh_pass
        movem.l d0-d2/a0-a3,-(sp)
        ifnd COMPACT
        pea     ste_toggle_hz(pc)
        move.w  #$26,-(sp)              ; Supexec
        trap    #14
        addq.l  #6,sp
        lea     str_60hz(pc),a3
        tst.w   STE_CUR_60HZ
        bne.s   .kh_msg
        endif
        lea     str_50hz(pc),a3
.kh_msg:
        move.l  a3,-$11d8(a4)           ; KO2 bottom-centre HUD message ptr
        move.w  #90,-$11d4(a4)          ; show for ~1.5s, then auto-restore clock
        clr.w   STE_HUD_TICK            ; trigger immediate HUD dirty check next frame!
        moveq   #-1,d0
        move.l  d0,STE_HUD_HASH
        movem.l (sp)+,d0-d2/a0-a3
        jmp     $01b556.l
.kh_pass:
        cmpi.w  #$1b,d0                 ; Esc -> return to KO2 menu
        bne.s   .kh_not_esc
        jmp     $01b644.l
.kh_not_esc:
        jmp     $01b650.l               ; continue to $01b650 spacebar check

        ifnd COMPACT
ste_toggle_hz:
        move.b  $ffff8260.w,d0
        andi.b  #3,d0
        cmpi.b  #2,d0                   ; skip on 71 Hz monochrome monitor
        beq.s   .thz_ret
        bchg    #1,$ffff820a.w          ; flip bit 1 (1 = 50 Hz PAL, 0 = 60 Hz NTSC)
        btst    #1,$ffff820a.w
        beq.s   .thz_60
        move.w  #1,$448.w
        clr.w   STE_CUR_60HZ
        rts
.thz_60:
        clr.w   $448.w
        move.w  #1,STE_CUR_60HZ
.thz_ret:
        rts

        endif
ste_fast_sqrt:
        cmpi.l  #1,d0
        bls.s   .sq_ret
        movem.l d1-d2,-(sp)
        moveq   #32,d2                  ; clears d2[31:16] = 0 for all word-load paths below!
        cmpi.l  #$1000,d0
        bcc.s   .sq_hi
        cmpi.l  #$100,d0
        bcs.s   .sq_lp
        move.w  #128,d2
        bra.s   .sq_lp
.sq_hi: cmpi.l  #$100000,d0
        bcc.s   .sq_vhi
        move.w  #512,d2
        cmpi.l  #$10000,d0
        bcs.s   .sq_lp
        move.w  #2048,d2
        bra.s   .sq_lp
.sq_vhi:
        move.w  #8192,d2
        cmpi.l  #$1000000,d0
        bcs.s   .sq_lp
        move.w  #$ffff,d2
.sq_lp: move.l  d2,d1
        move.l  d0,d2
        divu.w  d1,d2
        ext.l   d2
        add.l   d1,d2
        lsr.l   #1,d2
        sub.l   d2,d1
        cmpi.w  #-1,d1
        blt.s   .sq_lp
        cmpi.w  #1,d1
        bgt.s   .sq_lp
        move.l  d2,d0
        movem.l (sp)+,d1-d2
.sq_ret:
        rts

ste_inst_trap8:
        movem.l d3-d6/a3,-(sp)
        clr.w   STE_BIG_RAM
        clr.w   STE_4MB_RAM
        ; HAGA overwrites $42e.w = $80000 and saves real top-$8000 in $608.w ($1f8000/$3f8000)!
        cmpi.l  #(STE_ARENA_END+4),$42e.w
        bge.s   .it8_probe
        cmpi.l  #(STE_ARENA_END+4),$608.w
        blt.w   .it8_done
.it8_probe:
        ; Belt-and-suspenders Bus-Error + anti-alias probe at STE_ARENA_END
        move.w  sr,d3
        move.w  #$2700,sr
        move.l  $8.w,a2
        move.l  sp,a3
        lea     .it8_pfail(pc),a0
        move.l  a0,$8.w
        moveq   #0,d4
        tst.b   BLT_LINE.w              ; TT 030 has no Blitter -> clean Classic ST fallback!
        move.l  STE_ARENA_END.l,d5
        move.l  (STE_ARENA_END-ALIAS_DELTA).l,d6
        move.l  #$5a3c96e1,STE_ARENA_END.l
        nop
        cmpi.l  #$5a3c96e1,STE_ARENA_END.l
        bne.s   .it8_prest
        cmp.l   (STE_ARENA_END-ALIAS_DELTA).l,d6
        bne.s   .it8_prest
        move.l  #$a5c3691e,STE_ARENA_END.l
        nop
        cmpi.l  #$a5c3691e,STE_ARENA_END.l
        bne.s   .it8_prest
        moveq   #1,d4
.it8_prest:
        move.l  d5,STE_ARENA_END.l
        bra.s   .it8_pdone
.it8_pfail:
        moveq   #0,d4
.it8_pdone:
        move.l  a3,sp
        move.l  a2,$8.w
        move.w  d3,sr
        tst.w   d4
        beq.w   .it8_done
        bsr.w   ste_falcon_xbar         ; route STE DMA -> DAC on Falcon 030 (TOS 4.0x)
        move.w  #1,STE_BIG_RAM
        ; Optional 4 MB+ probe ($27fffc vs $17fffc) for pre-baked Mode 3 rival sprites ($1b0000)
        cmpi.l  #$280000,$42e.w
        bge.s   .it8_p4
        cmpi.l  #$280000,$608.w
        blt.s   .it8_no4
.it8_p4:move.w  sr,d3
        move.w  #$2700,sr
        move.l  $8.w,a2
        move.l  sp,a3
        lea     .it8_p4f(pc),a0
        move.l  a0,$8.w
        moveq   #0,d4
        move.l  $27fffc.l,d5
        move.l  $17fffc.l,d6
        move.l  #$5a3c96e1,$27fffc.l
        nop
        cmpi.l  #$5a3c96e1,$27fffc.l
        bne.s   .it8_p4r
        cmp.l   $17fffc.l,d6
        bne.s   .it8_p4r
        move.l  #$a5c3691e,$27fffc.l
        nop
        cmpi.l  #$a5c3691e,$27fffc.l
        bne.s   .it8_p4r
        moveq   #1,d4
.it8_p4r:
        move.l  d5,$27fffc.l
        bra.s   .it8_p4d
.it8_p4f:
        moveq   #0,d4
.it8_p4d:
        move.l  a3,sp
        move.l  a2,$8.w
        move.w  d3,sr
        move.w  d4,STE_4MB_RAM
.it8_no4:
        bsr.w   bko_jag_probe           ; probe STE Enhanced Joy / JagPad Ports A & B once at boot
        ifd COMPACT
        ; Fixed PAL on the 1 MB floppy, including machines booted at 60 Hz.
        bset    #1,$ffff820a.w
        move.w  #1,$448.w
        move.w  #$4ef9,$6b92.w
        move.l  #compact_read,$6b94.w
        move.l  #$1000,$6c6e.w
        move.l  #-1,$6c72.w
        endif
        move.l  #ste_trap8_handler,$a0.w
        move.l  $70.w,STE_ORIG_VBL
        move.l  #ste_vbl_irq,$70.w
        ; Install K2LA 4 KiB KRD-cache clamp so $082000..$0b6fff is safely free!
        cmpi.l  #$28680008,$6b92.w
        bne.s   .no_krd_clamp
        cmpi.l  #$081000,$6c6a.w
        bne.s   .no_krd_clamp
        move.w  #$4ef9,$6b92.w
        move.l  #bko_compact_read,$6b94.w
        move.l  #$1000,$6c6e.w
        move.l  #-1,$6c72.w
.no_krd_clamp:
        ifnd COMPACT
        lea     DB_A(pc),a0
        move.l  #$0d0000,DB_RING(a0)    ; DB_A = $0d0000..$0e27ff (74 KB)
        move.l  #$10b640,DB_RLR(a0)     ; 256 x 4B fast radar restore ptrs -> $10ba40
        lea     DB_B(pc),a0
        move.l  #$0e2800,DB_RING(a0)    ; DB_B = $0e2800..$0f4fff (74 KB)
        move.l  #$10ba40,DB_RLR(a0)     ; 256 x 4B fast radar restore ptrs -> $10be40
        lea     DB_C(pc),a0
        move.l  #$0f5000,DB_RING(a0)    ; DB_C = $0f5000..$1077ff (74 KB)
        move.l  #$107800,DB_SAV(a0)     ; +$0000 (8 KB)
        move.l  #$109800,DB_HUDSAV(a0)  ; +$2000 (4 KB)
        move.l  #$10a800,DB_RPOOL(a0)   ; +$3000 (2 KB)
        move.l  #$10b000,DB_STK(a0)     ; +$3800 (512B)
        move.l  #$10be40,DB_RLR(a0)     ; 256 x 4B fast radar restore ptrs -> $10c240
        move.l  #$10b400,DB_RDR(a0)     ; +$3c00 (576B -> $10b640)
        endif
.it8_done:
        movem.l (sp)+,d3-d6/a3
        rts

; ---------------------------------------------------------------------------
; ste_cleanup: Called in Supervisor mode (SR=$2700) when exiting KO2 back to PM
; ---------------------------------------------------------------------------
ste_cleanup:
        clr.b   $ffff8901.w             ; stop STE DMA audio
        clr.w   BKO_DMA_LOCK
        clr.b   $fffffa1b.w             ; stop Timer B
        clr.w   BKO_SB2_ACTIVE
        jsr     (SB2_SIM_BASE+$0c).l    ; silence SB2 YM2149 safely
        tst.l   STE_ORIG_TB
        beq.s   .cl_notb
        move.l  STE_ORIG_TB(pc),$0120.w
.cl_notb:
        tst.l   STE_ORIG_VBL
        beq.s   .cl_novbl
        move.l  STE_ORIG_VBL(pc),$70.w
.cl_novbl:
        clr.b   $ffff820f.w
        clr.b   $ffff8265.w
        move.b  #$07,$ffff8201.w
        move.b  #$80,$ffff8203.w
        clr.b   $ffff820d.w
        clr.w   STE_PITCH_OK
        clr.l   STE_CORNER_PTR
        clr.w   STE_CORNER_DIRTY
        clr.l   STE_SCRIPT_PTR
        clr.b   STE_SND_PEND
        clr.b   STE_SND_STOP
        rts

; ---------------------------------------------------------------------------
; ste_load_pitch: Called after ko2_bridge.s loads AMIGAPx.BIN -> $081000
; ---------------------------------------------------------------------------
ste_load_pitch:
        tst.w   STE_BIG_RAM
        beq.s   .lp_fail
        cmpi.l  #64544,d0
        bne.s   .lp_fail
        clr.w   STE_SHOW_IDX
        clr.w   STE_DISP_IDX
        clr.w   STE_PEND_IDX
        clr.w   STE_PEND_HSCR
        clr.w   STE_VBL_SEQ
        clr.w   STE_HUD_TICK
        clr.w   STE_HUD_CCNT
        clr.w   STE_HUD_HVALID
        moveq   #-1,d1
        move.l  d1,STE_HUD_HASH
        clr.w   STE_SPR_CNT
        clr.w   STE_WALKOUT
        clr.l   STE_UL_DASH
        clr.w   STE_STATS_DIRTY
        clr.l   STE_CORNER_PTR
        clr.w   STE_CORNER_DIRTY
        bsr.s   ste_reset_bufs
        moveq   #4,d0                   ; cmd 4 = clear the linear rings
        trap    #8
        bsr.w   ste_prebake_all_rad     ; compact builds only the active scale
        bsr.w   ste_prebake_assets      ; initialize sprite cache and dot lookup
        move.w  #1,STE_PITCH_OK
        rts
.lp_fail:
        clr.w   STE_PITCH_OK
        rts

ste_reset_bufs:
        lea     DB_A(pc),a0
        bsr.s   .rb_one
        lea     DB_B(pc),a0
        bsr.s   .rb_one
        lea     DB_C(pc),a0
.rb_one:
        move.w  #-999,DB_TX(a0)
        move.w  #-999,DB_TY(a0)
        clr.w   DB_SCNT(a0)
        clr.w   DB_RLCNT(a0)
        clr.w   DB_RDCNT(a0)
        move.l  DB_RING(a0),DB_START(a0)
        move.l  DB_RING(a0),DB_WRAP(a0)
        move.w  #RING_H,DB_WRAPY(a0)
        clr.w   DB_HSCR(a0)
        move.w  #SKO_HALF_MAP_Y,DB_WY(a0)
        clr.w   DB_HUD_H1(a0)
        clr.w   DB_HUD_H2(a0)
        rts

; ---------------------------------------------------------------------------
; Audio: ste_load_samples / ste_play_sound / ste_play_sound_hi / ste_stop_sound
; ---------------------------------------------------------------------------
ste_load_samples:
        move.l  #STE_SND_PRELOAD,-$1452(a4)
        move.l  #STE_SND_PRELOAD,STE_SND_BASE
        clr.w   -$142a(a4)
        rts

ste_play_sound:
        tst.w   BKO_DMA_LOCK
        bne.s   ste_ps_rts
        tst.w   -$142a(a4)
        bne.s   ste_ps_rts
ste_play_sound_hi:
        tst.w   BKO_DMA_LOCK
        bne.s   ste_ps_rts
ste_play_voice_hi:
        tst.w   -$5eec(a4)
        bne.s   ste_ps_rts
        tst.l   STE_SND_BASE
        beq.s   ste_ps_rts
        clr.b   STE_SND_PEND
        clr.l   STE_SCRIPT_PTR
        move.l  a2,STE_SCRIPT_ST
        clr.w   STE_REPEAT_CNT
        move.w  #1,-$142a(a4)
        clr.b   STE_SND_STOP
        move.l  a2,STE_SCRIPT_PTR
        move.b  #1,STE_SND_PEND
ste_ps_rts:
        rts

ste_stop_sound:
        tst.w   BKO_DMA_LOCK
        bne.s   ste_ps_rts
        clr.b   STE_SND_PEND
        clr.l   STE_SCRIPT_PTR
        move.b  #1,STE_SND_STOP
        clr.w   -$142a(a4)
        rts

; ---------------------------------------------------------------------------
; VBL IRQ ($70.w) & VBL End ($018e0a): Lockstep Triple-Buffered Shifter Sync
; ---------------------------------------------------------------------------
ste_vbl_skip:
        movem.l d0-d1,-(sp)
        jmp     $018d6e.l

; Restore YM2149 reg 7 Port A/B output bits ($c0) after KO2 parallel-port joystick sample!
bko_psg_r7_restore:
        move.b  #7,$ffff8800.w
        move.b  $ffff8800.w,d0
        ori.b   #$c0,d0
        move.b  d0,$ffff8802.w
        move.w  (sp)+,sr
        movem.l (sp)+,d0-d1
        jmp     $018e0a.l

ste_vbl_irq:
        tst.w   STE_PITCH_OK
        beq.s   .vt_chain_fast
        tst.l   $0231c8.l               ; KO2 -$52e2(a4): KO2 VBL active?
        beq.s   .vt_stats_mark
        tst.w   $02356a.l               ; KO2 -$4f40(a4): Half-Time/Full-Time/Stats on $078000?
        bne.s   .vt_stats_mark
.vt_chain_fast:
        move.l  STE_ORIG_VBL(pc),-(sp)
        rts

.vt_stats_mark:
        clr.w   STE_SHOW_IDX
        clr.w   STE_DISP_IDX
        clr.w   STE_PEND_IDX
        clr.w   STE_PEND_HSCR
        move.w  #1,STE_STATS_DIRTY
        tst.l   $0231c8.l               ; back in menus (not just Half-Time/Stats)?
        bne.s   .vt_no_mute
        clr.b   $ffff8901.w             ; silence STE DMA audio in menus
        clr.l   STE_SCRIPT_PTR
        clr.b   STE_SND_PEND
        clr.b   STE_SND_STOP
        clr.w   BKO_DMA_LOCK
        clr.w   BKO_SB2_ACTIVE
        clr.w   BKO_SPR32_CNT
        bsr.w   bko_clear_ovl_handles
        jsr     (SB2_SIM_BASE+$0c).l    ; silence SB2 YM2149 in menus
.vt_no_mute:
        clr.b   $fffffa1b.w
        move.b  #$07,$ffff8201.w
        move.b  #$80,$ffff8203.w
        clr.b   $ffff820d.w
        move.b  #$07,$ffff8205.w
        move.b  #$80,$ffff8207.w
        clr.b   $ffff8209.w
        clr.b   $ffff820f.w
        clr.b   $ffff8265.w
        bra.w   .vt_chain_fast

ste_vbl_end:
        tst.w   STE_PITCH_OK
        beq.w   .ve_novid
        tst.w   $02356a.l               ; Half-Time/Full-Time/Stats active?
        bne.w   .ve_novid
        movem.l d0-d1/a0-a1,-(sp)
        clr.b   $fffffa1b.w             ; stop Timer B
        tst.l   STE_ORIG_TB
        bne.s   .ve_pal
        move.l  $0120.w,STE_ORIG_TB
.ve_pal:
        ; Force Brutal Kick Off shared sprite palette indices 8..15 (unchanged across halfway!)
        move.w  #BKO_SKIN_STE,$ffff8250.w       ; 8: warm skin / gold visor
        move.w  #$0000,$ffff8252.w              ; 9: black outline / boots
        move.w  #$0446,$ffff8254.w              ; 10: crisp steel armor / Team B score
        move.w  #$0777,$ffff8256.w              ; 11: bright chrome white
        move.w  BKO_SB2_PAL13(pc),$ffff825a.w   ; 13: primary SB2 team armor color
        cmpi.w  #3,BKO_MATCH_MODE
        bne.s   .ve_p12ok
        move.w  BKO_SB2_PAL12(pc),$ffff8258.w   ; 12: rival SB2 team armor color (Mode 3)
.ve_p12ok:
        move.w  #$0556,$ffff825c.w              ; 14: mid chrome / steel
        move.w  #$0111,$ffff825e.w              ; 15: dark charcoal shadow (clean on steel & grass!)

        ; Commit newest completed buffer (STE_SHOW_IDX) -> VBASE & track DISP buffer's DB_WY!
        move.w  STE_PEND_IDX(pc),STE_DISP_IDX
        move.w  STE_PEND_HSCR(pc),d0
        beq.s   .ve_bh0
        clr.b   $ffff820f.w
        move.b  d0,$ffff8265.w
        bra.s   .ve_b2
.ve_bh0:
        move.b  #4,$ffff820f.w
        clr.b   $ffff8265.w
.ve_b2:
        ; Load North/South pitch palette (0..7) + arm ONE Timer B split on halfway line!
        move.w  STE_DISP_IDX(pc),d0
        lsl.w   #6,d0
        lea     DB_A(pc),a0
        move.w  DB_WY(a0,d0.w),d1       ; camera map Y of currently displayed frame!
        move.w  #SKO_HALF_MAP_Y,d0
        sub.w   d1,d0                   ; split_y = 760 - cam_wy
        cmpi.w  #1,d0
        blt.s   .ve_all_ko2             ; halfway line off top -> all South (KO2)!
        cmpi.w  #199,d0
        bgt.s   .ve_all_sensi           ; halfway line off bottom -> all North (Sensible)!
        ; Split visible inside screen [1..199]: top = Sensi, bottom = KO2 via Timer B!
        lea     STE_PIT_PAL_S.l,a0
        lea     $ffff8240.w,a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        bclr    #0,$fffffa0f.w
        move.l  #sko_tb_split,$0120.w
        bset    #0,$fffffa07.w
        bset    #0,$fffffa13.w
        move.b  d0,$fffffa21.w
        move.b  #8,$fffffa1b.w
        bra.s   .ve_qbuf
.ve_all_sensi:
        lea     STE_PIT_PAL_S.l,a0
        bra.s   .ve_cpal
.ve_all_ko2:
        lea     STE_PIT_PAL_K.l,a0
.ve_cpal:
        lea     $ffff8240.w,a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
.ve_qbuf:
        ; 2. Queue newest completed buffer (STE_SHOW_IDX) into VBASE ($8201/$03/$0d) ONLY!
        move.w  STE_SHOW_IDX(pc),d0
        move.w  d0,STE_PEND_IDX
        addq.w  #1,STE_VBL_SEQ          ; notify .pu_pick3 seqlock that (DISP, PEND) rotated!
        lsl.w   #6,d0                   ; * 64 (DB_SIZE)
        lea     DB_A(pc),a0
        adda.w  d0,a0
        move.w  DB_HSCR(a0),STE_PEND_HSCR
        move.l  DB_START(a0),d0
        move.l  d0,d1
        swap    d1
        move.b  d1,$ffff8201.w          ; VBASE HI
        move.w  d0,d1
        lsr.w   #8,d1
        move.b  d1,$ffff8203.w          ; VBASE MID
        move.b  d0,$ffff820d.w          ; VBASE LO (latched cleanly by GSTMCU at next VSync!)
        movem.l (sp)+,d0-d1/a0-a1
        bra.s   .ve_vbl_flags
.ve_novid:
        clr.b   $fffffa1b.w             ; ensure Timer B stopped in menus/stats!
.ve_vbl_flags:
        clr.w   $2718a.l
        move.w  #$ffff,$27190.l         ; VBL sync flag!

        ; Poll STE Enhanced Joystick Ports / Atari JagPads (Port A->Joy1, Port B->Joy2)
        bsr.w   bko_jag_vbl_poll

        ; Step voice-DMA lock countdown
        tst.w   BKO_DMA_LOCK
        beq.s   .no_dlock
        subq.w  #1,BKO_DMA_LOCK
.no_dlock:

        ; Drive relocated Speedball 2 YM2149 SFX engine every VBL during active match!
        tst.w   BKO_SB2_ACTIVE
        beq.s   .no_sb2_ym
        movem.l d0-d7/a0-a6,-(sp)
        jsr     (SB2_SIM_BASE+$04).l
        movem.l (sp)+,d0-d7/a0-a6
.no_sb2_ym:
        ; STE DMA Audio step
        tst.b   STE_SND_STOP
        beq.s   .chk_pend
        clr.b   STE_SND_STOP
        clr.b   $ffff8901.w
        rts
.chk_pend:
        tst.b   STE_SND_PEND
        bne.s   .do_step
        tst.l   STE_SCRIPT_PTR
        beq.w   .vbl_done
        btst    #0,$ffff8901.w
        bne.w   .vbl_done
.do_step:
        clr.b   STE_SND_PEND
        movem.l d0-d4/a0-a1,-(sp)
        movea.l STE_SND_BASE(pc),a1
        move.l  a1,d0
        beq.w   .step_stop
        moveq   #8,d4
.next_cmd:
        subq.w  #1,d4
        blt.w   .step_stop
        movea.l STE_SCRIPT_PTR(pc),a0
        move.l  a0,d0
        beq.w   .step_stop
        btst    #0,d0
        bne.w   .step_stop
        addq.w  #1,STE_REPEAT_CNT
        blt.s   .keep_ptr
        addq.l  #2,STE_SCRIPT_PTR
.keep_ptr:
        move.w  (a0),d0
        beq.w   .step_stop
        blt.s   .cmd_neg
        cmpi.w  #200,d0
        bge.s   .cmd_pitch
        cmpi.w  #100,d0
        bge.s   .cmd_s_hi
        subq.w  #1,d0
        bra.s   .cmd_sample
.cmd_s_hi:
        subi.w  #101,d0
        bra.s   .cmd_sample
.cmd_neg:
        cmpi.w  #-1,d0
        beq.s   .cmd_loop
        move.w  d0,STE_REPEAT_CNT
        bra.s   .next_cmd
.cmd_loop:
        move.l  STE_SCRIPT_ST(pc),STE_SCRIPT_PTR
        clr.w   STE_REPEAT_CNT
        bra.s   .next_cmd
.cmd_pitch:
        subi.w  #200,d0
        move.b  d0,STE_SND_PITCH
        bra.s   .next_cmd
.cmd_sample:
        cmpi.w  #26,d0
        bcc.s   .next_cmd
        mulu.w  #12,d0
        lea     0(a1,d0.w),a0
        move.l  (a0)+,d1
        move.l  (a0)+,d2
        move.w  (a0)+,d3
        cmpi.l  #16,d2
        ble.s   .step_ret
        add.l   a1,d1
        add.l   d1,d2
        clr.b   $ffff8901.w
        move.b  d1,$ffff8907.w
        lsr.l   #8,d1
        move.b  d1,$ffff8905.w
        lsr.l   #8,d1
        move.b  d1,$ffff8903.w
        move.b  d2,$ffff8913.w
        lsr.l   #8,d2
        move.b  d2,$ffff8911.w
        lsr.l   #8,d2
        move.b  d2,$ffff890f.w
        move.b  d3,$ffff8921.w
        move.b  #1,$ffff8901.w
        addq.w  #1,STE_DMA_CNT
        bra.s   .step_ret
.step_stop:
        clr.b   $ffff8901.w
        clr.l   STE_SCRIPT_PTR
        clr.w   STE_REPEAT_CNT
        clr.w   $0284aa-$142a
.step_ret:
        movem.l (sp)+,d0-d4/a0-a1
.vbl_done:
        rts

; ---------------------------------------------------------------------------
; O(1) Direct-Indexed Sprite List Hooks ($01a32c/$01a3a0/$01a3f6/$01a426/$01a83e)
; Stores slot_idx (0..31) directly in 4(a3) of KO2's unused Classic-ST save struct!
; ---------------------------------------------------------------------------
ste_draw2_clip:
        cmpi.w  #$12f,d0
        bcc.s   .d2c_off
        cmpi.w  #-15,d1
        blt.s   .d2c_off
        cmpi.w  #$c8,d1
        bge.s   .d2c_off
        jmp     $01a352.l
.d2c_off:
        jmp     $01a3b4.l

ste_draw_id:
        tst.w   BKO_SB2_ACTIVE
        beq.s   .di_ko2
        ; Suppress KO2's native 16x16 sprites for any Speedball 2 team(s)!
        move.l  BKO_SUPPRESS_A(pc),d2
        beq.s   .di_chk_sb
        cmpa.l  d2,a3
        bcs.s   .di_chk_sb
        addi.l  #(11*$186),d2
        cmpa.l  d2,a3
        bcs.s   .di_skip
.di_chk_sb:
        move.l  BKO_SUPPRESS_B(pc),d2
        beq.s   .di_chk_ball
        cmpa.l  d2,a3
        bcs.s   .di_chk_ball
        addi.l  #(11*$186),d2
        cmpa.l  d2,a3
        bcs.s   .di_skip
.di_chk_ball:
        ; Transform KO2 ball into Speedball steel/electro ball in Steel North or when Blue holds it!
        cmpa.l  #KO2_BALL_HANDLE,a3
        bne.s   .di_ko2
        tst.w   BKO_BALL_OWNER
        bne.s   .di_sb_ball
        cmpi.w  #BKO_HALF_Y,(KO2_A4-$16d0).l
        bge.s   .di_ko2
.di_sb_ball:
        moveq   #0,d2
        move.w  (KO2_A4-$16cc).l,d2     ; ball_z height -> slot 0..4 (crisp 6px ground -> 13px lob!)
        lsr.w   #3,d2
        cmpi.w  #4,d2
        ble.s   .di_bb_ok
        moveq   #4,d2
.di_bb_ok:
        btst.b  #3,(SB2_BALL+$22).l     ; live electrified ball from Electro-Bumpers!
        beq.s   .di_bb_ptr
.di_bb_el:
        btst    #2,BKO_OVL_TICK+1(pc)
        beq.s   .di_bb_ptr
        moveq   #7,d2                   ; crisp 8x8 glowing electro-ball!
.di_bb_ptr:
        lsl.l   #8,d2
        lea     BKO_SPR16_BASE.l,a1
        adda.l  d2,a1
        bra.s   ste_draw_spr_core
.di_ko2:
        cmpi.w  #640,d3
        bcc.s   .di_skip
        moveq   #0,d2
        move.w  d3,d2
        lsl.l   #8,d2                   ; * 256 (ZERO mulu!)
        lea     STE_SPR_CACHE.l,a1
        adda.l  d2,a1
        bra.s   ste_draw_spr_core
.di_skip:
        clr.l   (a3)
        movem.l (sp)+,d0-d2/d4/d7/a0-a1/a3
        rts

ste_draw_spr_core:
        ; Input: d0.w = x_scr, d1.w = y_scr, a1 = sprite slot, a3 = &entity+$b8 (4-byte ptr ONLY!)
        ; Stores ($00070000 | (slot_idx + 1)) in (a3).l — keeps high word non-zero for KO2 tst.w $b8(a6)!
        add.w   STE_CUR_WX(pc),d0       ; world_x (0..1279)
        add.w   STE_CUR_WY(pc),d1       ; world_y (0..1535)
        lea     STE_SPR_LIST.l,a0
        move.w  STE_SPR_CNT(pc),d4      ; current count (0..32)
        move.l  (a3),d2                 ; O(1) cached ($00070000 | (slot_idx + 1)), or 0 if inactive
        subq.w  #1,d2                   ; d2.w = 0..31 (or $ffff if was 0)
        cmp.w   d4,d2
        bcc.s   .dsc_add
        lsl.w   #4,d2
        adda.w  d2,a0
        cmpa.l  (a0),a3                 ; exact hit at cached slot?
        beq.s   .dsc_upd
        lea     STE_SPR_LIST.l,a0
.dsc_add:
        cmpi.w  #32,d4
        bcc.s   .dsc_ret
        moveq   #0,d2
        move.w  d4,d2
        addq.w  #1,d2
        ori.l   #$00070000,d2           ; keep high word $b8(a5).w non-zero for KO2 tst.w $b8(a6)!
        move.l  d2,(a3)                 ; (a3) = $00070000 | (slot_idx + 1)
        move.w  d4,d2
        lsl.w   #4,d2
        adda.w  d2,a0
        move.l  a3,(a0)
        addq.w  #1,d4
        move.w  d4,STE_SPR_CNT          ; publish new count LAST!
        bra.s   .dsc_upd
.dsc_set1:
        move.l  #$00070001,(a3)
.dsc_upd:
        move.l  a1,4(a0)
        move.w  d0,8(a0)                ; world_x
        move.w  d1,10(a0)               ; world_y
        bra.s   .dsc_out
.dsc_ret:
        move.l  #$00070001,(a3)
.dsc_out:
        movem.l (sp)+,d0-d2/d4/d7/a0-a1/a3
        rts

ste_erase_spr:
        tst.l   (a3)                    ; fast O(1) skip for inactive/off-screen entities (28 cyc!)
        beq.s   .es_rts
        movem.l d0-d1/a0-a2,-(sp)
        move.l  (a3),d0                 ; O(1) cached ($00070000 | (slot_idx + 1))
        clr.l   (a3)                    ; mark entity inactive in KO2
        subq.w  #1,d0                   ; slot_idx (0..31)
        cmp.w   STE_SPR_CNT(pc),d0
        bcc.s   .es_ret
        move.w  d0,d1
        lsl.w   #4,d1
        lea     STE_SPR_LIST.l,a0
        adda.w  d1,a0
        cmpa.l  (a0),a3
        bne.s   .es_ret
        move.w  STE_SPR_CNT(pc),d1
        subq.w  #1,d1
        move.w  d1,STE_SPR_CNT
        cmp.w   d0,d1                   ; already last slot?
        beq.s   .es_ret
        lsl.w   #4,d1
        lea     STE_SPR_LIST.l,a1
        adda.w  d1,a1                   ; a1 = last entry moving into slot d0
        movea.l (a1),a2
        tst.l   (a2)                    ; only update if swapped entity wasn't cleared directly!
        beq.s   .es_cp
        moveq   #0,d1
        move.w  d0,d1
        addq.w  #1,d1
        ori.l   #$00070000,d1
        move.l  d1,(a2)                 ; update moved entity's (a2) = $00070000 | (d0 + 1)!
.es_cp: move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
.es_ret:
        movem.l (sp)+,d0-d1/a0-a2
.es_rts:
        rts

; ---------------------------------------------------------------------------
; ste_pitch_update ($01c1d0): User Camera Clamp -> ONE Supervisor Frame Render!
; ---------------------------------------------------------------------------
ste_pitch_update:
        ; 1. Exact KO2 smooth camera follow ($01c2b8..$01c2f0)
        movea.l -$110a(a4),a0
        move.l  (a0),d0
        move.l  $4(a0),d1
        subi.l  #$a00000,d0
        subi.l  #$640000,d1
        sub.l   -$1112(a4),d0
        asr.l   #3,d0
        add.l   d0,-$1112(a4)
        sub.l   -$110e(a4),d1
        asr.l   #3,d1
        add.l   d1,-$110e(a4)

        ; 2. Compute clamped world camera (wx, wy) & write back to -$1112/-$110e (0px edge drift!)
        movem.l d0-d7/a0-a3/a5-a6,-(sp)
        move.w  -$1112(a4),d0
        addi.w  #176,d0
        bge.s   .wx_lo
        moveq   #0,d0
        move.l  #$ff500000,-$1112(a4)
        bra.s   .wx_ok
.wx_lo: cmpi.w  #960,d0
        ble.s   .wx_ok
        move.w  #960,d0
        move.l  #$03100000,-$1112(a4)
.wx_ok:
        move.w  -$110e(a4),d1
        addi.w  #64,d1
        cmpi.w  #160,d1                 ; Brutal North camera clamp (shows steel goal + bulkhead!)
        bge.s   .wy_lo
        move.w  #160,d1
        move.l  #$00600000,-$110e(a4)
        bra.s   .wy_ok
.wy_lo: cmpi.w  #1336,d1
        ble.s   .wy_ok
        move.w  #1336,d1
        move.l  #$04f80000,-$110e(a4)
.wy_ok:
        move.w  d0,STE_CUR_WX
        move.w  d1,STE_CUR_WY

        ; Call KO2's off-screen goal arrow updater ($01bffa) in User mode BEFORE Backbuffer render!
        jsr     $01bffa.l

        ; Enter Supervisor mode ONCE (preserving IPL=0 so VBL/TC/IKBD fire freely!)
        ; for ALL Blitter + CPU backbuffer work — zero mid-frame TRAP #8 bouncing!
        moveq   #0,d0
        trap    #8
        movem.l (sp)+,d0-d7/a0-a3/a5-a6
        rts

; ---------------------------------------------------------------------------
; TRAP #8 ($a0.w): d0==0 -> Full Frame Render (ste_pu_sup), d0==4 -> Clear Rings
; ---------------------------------------------------------------------------
ste_trap8_handler:
        tst.w   d0
        bne.w   cmd4_clr

ste_pu_sup:
        move.l  sp,STE_SAV_ISP          ; isolate render + IRQ stack from KO2's tight $0282xx USP/ISP!
        lea     RENDER_SP.l,sp
        ; Returning from Half-Time/Stats screen ($078000 was overwritten)? Reset cleanly!
        tst.w   STE_STATS_DIRTY
        beq.s   .pu_clean
        clr.w   STE_STATS_DIRTY
        clr.w   STE_SHOW_IDX
        clr.w   STE_DISP_IDX
        clr.w   STE_PEND_IDX
        clr.w   STE_PEND_HSCR
        clr.w   STE_HUD_HVALID
        moveq   #-1,d0
        move.l  d0,STE_HUD_HASH
        bsr.w   ste_reset_bufs
        bsr.w   ste_clr_rings
.pu_clean:
        move.w  STE_CUR_WX(pc),d0
        move.w  STE_CUR_WY(pc),d1
        ; d2 = tx = wx >> 4 (0..60), d3 = ty = wy >> 4 (0..83), d7 = hscr = wx & 15
        move.w  d0,d2
        lsr.w   #4,d2
        move.w  d1,d3
        lsr.w   #4,d3
        move.w  d0,d7
        andi.w  #15,d7
        move.w  d7,STE_BK_HSCR

        ; Compute y0 = wy % 224 -> d4.w
        moveq   #0,d4
        move.w  d1,d4
        divu.w  #RING_H,d4
        swap    d4
        move.w  d4,STE_BK_Y0
        move.w  d2,d5
        lsl.w   #3,d5
        ext.l   d5
        move.l  d5,STE_BK_TX8

        ; Select an invisible backbuffer descriptor a6 (never DISP, PEND, or SHOW!)
.pu_pick3:
        move.w  STE_VBL_SEQ(pc),d0
        move.w  STE_DISP_IDX(pc),d1
        move.w  STE_PEND_IDX(pc),d4
        move.w  STE_SHOW_IDX(pc),d5
        cmp.w   STE_VBL_SEQ(pc),d0
        bne.s   .pu_pick3
        moveq   #0,d0
.pb_lp: cmp.w   d1,d0
        beq.s   .pb_nx
        cmp.w   d4,d0
        beq.s   .pb_nx
        cmp.w   d5,d0
        bne.s   .pb_got
.pb_nx: addq.w  #1,d0
        cmpi.w  #BUF_COUNT,d0
        blt.s   .pb_lp
        bra.s   .pu_pick3               ; all buffers in use (CPU ahead of VBL) -> VSync pace!
.pb_got:
        move.w  d0,STE_BK_IDX
        lsl.w   #6,d0
        lea     DB_A(pc),a6
        adda.w  d0,a6

.pu_got_bk:
        ; === STEP A: Reverse-LIFO Erase of Backbuffer's Previous Frame ===
        bsr.w   ste_bk_erase_hud
        bsr.w   bko_bk_erase_spr32
        bsr.w   ste_bk_erase_spr
        bsr.w   ste_bk_erase_rad

        tst.l   STE_CORNER_PTR
        bne.s   .pu_no_cclr
        move.w  STE_BK_IDX(pc),d0
        move.w  STE_CORNER_DIRTY(pc),d1
        btst    d0,d1
        beq.s   .pu_no_cclr
        bclr    d0,d1
        move.w  d1,STE_CORNER_DIRTY
        move.w  #-100,DB_TX(a6)         ; force full tile redraw on THIS invisible backbuffer only!
        ; Zero Plane 3 across DB_RING (both halves) since c89_setup copies 3bpp (XCOUNT=3)
        moveq   #-1,d0
        move.l  d0,BLT_ENDMASK1.w
        move.w  d0,BLT_ENDMASK3.w
        move.w  #8,BLT_DST_XINC.w
        move.w  #8,BLT_DST_YINC.w
        clr.w   BLT_HOP.w
        clr.b   BLT_SKEW.w
        move.w  #21,BLT_XCOUNT.w
        move.l  DB_RING(a6),d0
        addq.l  #6,d0
        move.l  d0,BLT_DST_ADDR.w
        move.w  #(2*RING_H),BLT_YCOUNT.w
        move.b  #$80,BLT_LINE.w
.pu_cwt:
        btst    #7,BLT_LINE.w
        bne.s   .pu_cwt
.pu_no_cclr:

        ; === STEP B: Update Backbuffer's Dirty Edge Tiles (14 rows x 21 cols + mirror) ===
        move.w  d2,d5
        sub.w   DB_TX(a6),d5            ; dtx
        move.w  d3,d6
        sub.w   DB_TY(a6),d6            ; dty
        move.w  d5,d0
        bpl.s   .adx
        neg.w   d0
.adx:   cmpi.w  #3,d0
        bgt.s   .bk_full
        move.w  d6,d0
        bpl.s   .ady
        neg.w   d0
.ady:   cmpi.w  #3,d0
        bgt.s   .bk_full

        tst.w   d5
        beq.s   .bk_chky
        bgt.s   .bk_sr
        move.w  d2,d0
.bk_sl: bsr.w   ste_bk_draw_col
        addq.w  #1,d0
        cmp.w   DB_TX(a6),d0
        blt.s   .bk_sl
        bra.s   .bk_chky
.bk_sr:
        move.w  DB_TX(a6),d0
        addi.w  #21,d0
        move.w  d2,d1
        addi.w  #20,d1
.bk_srl: bsr.w  ste_bk_draw_col
        addq.w  #1,d0
        cmp.w   d1,d0
        ble.s   .bk_srl

.bk_chky:
        tst.w   d6
        beq.s   .bk_tiles_ok
        bgt.s   .bk_sd
        move.w  d3,d0
.bk_su: bsr.w   ste_bk_draw_row
        addq.w  #1,d0
        cmp.w   DB_TY(a6),d0
        blt.s   .bk_su
        bra.s   .bk_tiles_ok
.bk_sd:
        move.w  DB_TY(a6),d0
        addi.w  #RING_ROWS,d0
        move.w  d3,d1
        addi.w  #(RING_ROWS-1),d1
.bk_sdl: bsr.w  ste_bk_draw_row
        addq.w  #1,d0
        cmp.w   d1,d0
        ble.s   .bk_sdl
        bra.s   .bk_tiles_ok

.bk_full:
        move.w  d3,d0
        moveq   #(RING_ROWS-1),d1
.bk_fy: bsr.w   ste_bk_draw_row
        addq.w  #1,d0
        dbra    d1,.bk_fy

.bk_tiles_ok:
        move.w  d2,DB_TX(a6)
        move.w  d3,DB_TY(a6)

        ; Precompute DB_WRAP = RING + tx*8 and DB_START = RING + y0*168 + tx*8
        move.l  DB_RING(a6),d0
        add.l   STE_BK_TX8(pc),d0
        move.l  d0,DB_WRAP(a6)
        move.w  STE_BK_Y0(pc),d1
        add.w   d1,d1
        lea     STE_Y168_TBL.l,a0
        moveq   #0,d4
        move.w  0(a0,d1.w),d4
        add.l   d0,d4
        move.l  d4,DB_START(a6)

        ; === STEP C: Transparent Vector Radar + 23 Dots + Active Player Underlines ===
        bsr.w   ste_bk_draw_rad
        bsr.w   ste_bk_draw_ul

        ; === STEP D: Batched 16x16 Sprites + Native 32x32 SB2 Sprites + Transparent HUD ===
        bsr.w   ste_bk_draw_spr
        bsr.w   bko_bk_draw_spr32
        bsr.w   ste_bk_draw_hud
        bsr.w   ste_bk_draw_corner

        ; === STEP E: Atomic 1-Instruction Front <-> Back Publish + RTE to User Mode ===
        move.w  STE_CUR_WY(pc),DB_WY(a6)
        move.w  STE_BK_HSCR(pc),DB_HSCR(a6)
        move.w  STE_BK_IDX(pc),STE_SHOW_IDX
        addq.l  #1,STE_FRM_CNT
        ori.w   #$0700,sr
        movea.l STE_SAV_ISP(pc),sp
        rte

; Direct Supervisor Tile Strip Blits (ZERO TRAP #8!)
ste_bk_draw_row:
        cmpi.w  #96,d0
        bcc.s   .bdr_ret
        movem.l d0-d2/a0,-(sp)
        move.w  d2,d1                   ; d1 = tx_left
        move.w  d0,d2                   ; d2 = ty_row
        movea.l DB_RING(a6),a0
        bsr.w   cmd8_blit_row
        movem.l (sp)+,d0-d2/a0
.bdr_ret:
        rts

ste_bk_draw_col:
        cmpi.w  #80,d0
        bcc.s   .bdc_ret
        movem.l d0-d2/a0,-(sp)
        move.w  d0,d1                   ; d1 = tx_col
        move.w  d3,d2                   ; d2 = ty_top
        movea.l DB_RING(a6),a0
        bsr.w   cmd9_blit_col
        movem.l (sp)+,d0-d2/a0
.bdc_ret:
        rts

; ---------------------------------------------------------------------------
; Helper: ste_sy_ptr(d1.w=sy 0..199, d0.l=rel_x_byte_off, a6=DB) -> a0=ring ptr
; ---------------------------------------------------------------------------
ste_sy_ptr:
        add.w   d1,d1
        lea     STE_Y168_TBL.l,a0
        move.w  0(a0,d1.w),d1
        andi.l  #$ffff,d1
        add.l   d0,d1
        movea.l DB_START(a6),a0
        adda.l  d1,a0
        rts

; ---------------------------------------------------------------------------
; Step A.1: Direct Reverse-LIFO Blitter Restore of Backbuffer's Old HUD
; Each 16-byte record in DB_HUDSAV: [+0: dst.l, +4: sav.l, +8: xcnt4.w, +10: ycnt.w, +12: dst_yinc.w]
; ---------------------------------------------------------------------------
ste_bk_erase_hud:
        move.w  DB_HUD_H1(a6),d1
        beq.s   .beh_ret
        clr.w   DB_HUD_H1(a6)
        movem.l d0-d2/a0-a1,-(sp)
        movea.l DB_HUDSAV(a6),a0
        lsl.w   #4,d1
        adda.w  d1,a0                   ; end of d1 16-byte restore records
        lsr.w   #4,d1
        subq.w  #1,d1
        lea     BLT_SRC_ADDR.w,a1
        moveq   #-1,d0
        move.l  d0,4(a1)                ; ENDMASK1/2 = $ffffffff
        move.w  d0,8(a1)                ; ENDMASK3 = $ffff
        clr.b   25(a1)                  ; SKEW = 0
        move.w  #2,-4(a1)               ; SRC_XINC = 2
        move.w  #2,-2(a1)               ; SRC_YINC = 2
        move.w  #2,10(a1)               ; DST_XINC = 2
        move.w  #$0203,22(a1)           ; COPY
        moveq   #-$40,d2                ; $c0 HOG
.c7_lp:
        lea     -16(a0),a0
        move.l  4(a0),(a1)              ; SRC = sav
        move.l  (a0),14(a1)             ; DST = dst
        move.w  12(a0),12(a1)           ; DST_YINC = precomputed dst_yinc
        move.w  8(a0),18(a1)            ; XCOUNT = xcnt4
        move.w  10(a0),20(a1)           ; YCOUNT = ycnt
        move.b  d2,24(a1)               ; HOG blit!
        dbra    d1,.c7_lp
        movem.l (sp)+,d0-d2/a0-a1
.beh_ret:
        rts

; ---------------------------------------------------------------------------
; 64 KB 16-HSCR Pre-Interleaved 3-Blit 4bpp Transparent Bottom HUD ($168000..$177fff)
;   - ste_hud_scan packs 1bpp planes when STE_HUD_SRC changes & clears STE_HUD_HVALID.
;   - ste_hud_bake_hscr Blitter-shifts 1bpp planes into [INV_MASK4] + [PIXELS4] once per hscr.
;   - Every frame executes ONLY 3 SKEW=0 contiguous HOG blits per non-empty HUD box!
; ---------------------------------------------------------------------------
STE_HUD_PDATA   equ     STE_HUD_MASK+192 ; packed 1bpp planes ($07b0c0..$07bbff = 2,880B)

ste_hud_regions:
        dc.b    0,9,0,7                 ; Box 0: Top-Left (player/card)
        dc.b    10,16,0,7               ; Box 1: Top-Mid-Right (Home score)
        dc.b    17,19,0,7               ; Box 2: Top-Far-Right (Away score)
        dc.b    0,19,8,15               ; Box 3: Bottom-Mid (clock/status)

ste_hud_scan:
        movem.l d0-d7/a0-a5,-(sp)
        lea     STE_HUD_MASK.l,a2       ; 4 x 16B box headers
        lea     STE_HUD_PDATA.l,a4      ; packed 1bpp plane arena
        lea     ste_hud_regions(pc),a5
        clr.w   STE_HUD_CCNT
        clr.w   STE_HUD_HVALID          ; invalidate all 16 hscr 4bpp slots!
        moveq   #3,d7
.hs_reg:
        moveq   #0,d0
        move.b  (a5)+,d0                ; c0
        moveq   #0,d1
        move.b  (a5)+,d1                ; c1
        moveq   #0,d2
        move.b  (a5)+,d2                ; y0
        moveq   #0,d3
        move.b  (a5)+,d3                ; y1
        moveq   #99,d4                  ; min_c
        moveq   #-1,d5                  ; max_c
        move.w  #99,-(sp)               ; +2(sp) = min_y
        move.w  #-1,-(sp)               ; +0(sp) = max_y
        move.w  d2,d6
        lsl.w   #5,d2
        move.w  d2,d3
        add.w   d2,d2
        add.w   d2,d2
        add.w   d3,d2                   ; y0 * 160
        move.w  d0,d3
        lsl.w   #3,d3
        add.w   d3,d2
        lea     STE_HUD_SRC.l,a1
        adda.w  d2,a1
.hs_ylp:
        movea.l a1,a0
        move.w  d0,d2
.hs_xlp:
        move.l  (a0)+,d3
        or.w    (a0)+,d3
        addq.l  #2,a0
        tst.l   d3
        beq.s   .hs_nx
        cmp.w   d4,d2
        bge.s   .hs_mxc
        move.w  d2,d4
.hs_mxc:
        cmp.w   d5,d2
        ble.s   .hs_my
        move.w  d2,d5
.hs_my: cmp.w   2(sp),d6
        bge.s   .hs_mxy
        move.w  d6,2(sp)
.hs_mxy:
        cmp.w   (sp),d6
        ble.s   .hs_nx
        move.w  d6,(sp)
.hs_nx: addq.w  #1,d2
        cmp.w   d1,d2
        ble.s   .hs_xlp
        lea     160(a1),a1
        addq.w  #1,d6
        cmp.b   -1(a5),d6
        ble.s   .hs_ylp

        move.w  (sp)+,d6                ; max_y
        move.w  (sp)+,d2                ; min_y
        tst.w   d6
        bge.s   .hs_got
        clr.w   6(a2)
        lea     16(a2),a2
        bra.w   .hs_nr
.hs_got:
        sub.w   d2,d6
        addq.w  #1,d6                   ; d6 = h (1..8)
        move.w  d5,d1
        sub.w   d4,d1
        addq.w  #1,d1                   ; d1 = w_src (1..20)
        move.w  d1,d0
        addq.w  #1,d0                   ; d0 = w_buf = w_src + 1
        mulu.w  d6,d0
        add.w   d0,d0                   ; d0 = plane_sz = w_buf * h * 2
        move.l  d0,d3
        lsl.l   #2,d3
        add.l   a4,d3
        cmpi.l  #(STE_HUD_MASK+$c00),d3
        bhi.w   .hs_skip
        addq.w  #1,STE_HUD_CCNT
        addi.w  #HUD_SCR_Y,d2
        move.w  d2,(a2)+                ; +0: y_off (183..198)
        move.w  d4,d2
        lsl.w   #3,d2
        move.w  d2,(a2)+                ; +2: col8
        move.w  d1,(a2)+                ; +4: w_src
        move.w  d6,(a2)+                ; +6: h
        move.w  d5,(a2)+                ; +8: hi=flags(bit0=has_p2, bit1=has_p1), lo=max_c(0..19)
        move.w  d0,(a2)+                ; +10: plane_sz
        move.l  a4,(a2)+                ; +12: pdata

        movea.l a4,a0                   ; TOTMASK
        movea.l a4,a1
        adda.w  d0,a1                   ; SHAD
        lea     0(a1,d0.w),a3           ; P2
        move.l  d3,-(sp)
        move.l  a5,-(sp)
        move.w  d7,-(sp)
        lea     0(a3,d0.w),a4           ; P1
        move.w  -16(a2),d2
        subi.w  #HUD_SCR_Y,d2
        mulu.w  #160,d2
        add.w   -14(a2),d2
        lea     STE_HUD_SRC.l,a5
        adda.w  d2,a5
        move.w  d1,d2
        lsl.w   #3,d2
        move.w  #160,d3
        sub.w   d2,d3
        subq.w  #1,d6
.hp_y:  moveq   #0,d5
        move.w  -12(a2),d4
        subq.w  #1,d4
.hp_x:  move.w  (a5)+,d0
        move.w  (a5)+,d1
        beq.s   .hp_np1
        bset    #1,-8(a2)
.hp_np1:
        move.w  (a5)+,d2
        beq.s   .hp_np2
        bset    #0,-8(a2)
.hp_np2:
        addq.l  #2,a5
        move.w  d1,(a4)+
        move.w  d2,(a3)+
        or.w    d1,d0
        or.w    d2,d0
        move.w  d0,d7
        lsr.w   #1,d7
        or.w    d5,d7
        move.w  d0,d1
        not.w   d1
        and.w   d1,d7
        or.w    d7,d0
        move.w  d0,(a0)+
        move.w  d7,(a1)+
        moveq   #0,d5
        roxr.w  #1,d5
        dbra    d4,.hp_x
        move.w  d5,(a0)+
        move.w  d5,(a1)+
        clr.w   (a3)+
        clr.w   (a4)+
        adda.w  d3,a5
        dbra    d6,.hp_y
        move.w  (sp)+,d7
        movea.l (sp)+,a5
        movea.l (sp)+,a4
        bra.s   .hs_nr
.hs_skip:
        clr.w   6(a2)
        lea     16(a2),a2
.hs_nr: dbra    d7,.hs_reg
        movem.l (sp)+,d0-d7/a0-a5
        rts

STE_HUD_TMP_SY: dc.w    0
STE_HUD_TMP_E1: dc.w    0
STE_HUD_TMP_E3: dc.w    0
STE_HUD_TMP_SK: dc.b    0,0

; Direct Supervisor 1-Plane NFSR Transparent Bottom HUD (ZERO TRAP #8, skips zero planes!)
ste_bk_draw_hud:
        movem.l d0-d7/a0-a5,-(sp)
        move.w  STE_HUD_TICK(pc),d0
        addq.w  #1,STE_HUD_TICK
        andi.w  #7,d0
        bne.s   .bdh_go
        tst.w   BKO_SB2_ACTIVE
        beq.s   .bdh_hash
        bsr.w   bko_stamp_hud_widgets
.bdh_hash:
        lea     (STE_HUD_SRC+2*160).l,a0
        moveq   #-1,d0
        bsr.s   .bh_hrow
        lea     (2*160)(a0),a0
        bsr.s   .bh_hrow
        lea     (4*160)(a0),a0
        bsr.s   .bh_hrow
        lea     (2*160)(a0),a0
        bsr.s   .bh_hrow
        move.l  BKO_HUD_SB2_SIG(pc),d1
        eor.l   d1,d0
        cmp.l   STE_HUD_HASH(pc),d0
        beq.s   .bdh_go
        move.l  d0,STE_HUD_HASH
        bsr.w   ste_hud_scan
        bra.s   .bdh_go

.bh_hrow:
        moveq   #9,d3
.bh_hc: add.l   (a0)+,d0
        add.w   (a0)+,d0
        addq.l  #2,a0
        rol.l   #3,d0
        add.l   (a0)+,d0
        add.w   (a0)+,d0
        addq.l  #2,a0
        dbra    d3,.bh_hc
        rts

.bdh_go:
        clr.w   DB_HUD_H1(a6)
        tst.w   STE_HUD_CCNT
        beq.w   .bdh_done
        move.w  STE_BK_HSCR(pc),d5
        bne.s   .bdh_hsk
        moveq   #-1,d0
        move.w  d0,STE_HUD_TMP_E1
        move.w  d0,STE_HUD_TMP_E3
        clr.b   STE_HUD_TMP_SK
        bra.s   .bdh_hset
.bdh_hsk:
        moveq   #-1,d0
        lsr.w   d5,d0
        move.w  d0,STE_HUD_TMP_E1
        not.w   d0
        move.w  d0,STE_HUD_TMP_E3
        move.w  d5,d0
        ori.b   #$40,d0                 ; NFSR | hscr (reads xcnt-1 source words/row!)
        move.b  d0,STE_HUD_TMP_SK
.bdh_hset:
        lea     STE_HUD_MASK.l,a2       ; 4 x 16B tight 1bpp box headers
        movea.l DB_HUDSAV(a6),a3        ; 16B restore records [0..63]
        lea     96(a3),a4               ; save-under pixel pool cursor
        lea     BLT_SRC_ADDR.w,a0
        move.w  #-1,6(a0)               ; ENDMASK2 = $ffff (constant!)
        move.w  #2,-4(a0)               ; SRC_XINC = 2 (constant!)
        moveq   #-$40,d7                ; $c0 HOG
        moveq   #3,d6                   ; 4 boxes
.bdh_bx:
        move.w  6(a2),d4                ; d4 = h (0 = empty)
        beq.w   .bdh_nb
        move.w  4(a2),d3                ; w_src
        tst.w   d5
        bne.s   .bdh_bsk
        move.w  #4,STE_HUD_TMP_SY
        cmpi.b  #19,9(a2)
        beq.s   .bdh_bwok
        addq.w  #1,d3
        move.w  #2,STE_HUD_TMP_SY
        bra.s   .bdh_bwok
.bdh_bsk:
        addq.w  #1,d3
        move.w  #4,STE_HUD_TMP_SY
        cmpi.b  #19,9(a2)
        beq.s   .bdh_bwok
        addq.w  #1,d3
        move.w  #2,STE_HUD_TMP_SY
.bdh_bwok:
        ; d3 = xcnt (1..20), d4 = h (1..8)
        move.w  (a2),d0                 ; y_off (183..198)
        add.w   d0,d0
        lea     STE_Y168_TBL.l,a1
        move.w  0(a1,d0.w),d0
        andi.l  #$ffff,d0
        movea.w 2(a2),a1                ; col8 (0..152)
        add.l   a1,d0
        movea.l DB_START(a6),a1
        adda.l  d0,a1                   ; a1 = dst_top in Backbuffer ring!

        move.w  d3,d1
        lsl.w   #2,d1                   ; d1 = xcnt4 = xcnt * 4
        move.w  d1,d2
        add.w   d2,d2                   ; xcnt * 8
        neg.w   d2
        addi.w  #170,d2                 ; d2 = sav_yinc = 170 - xcnt*8!

        ; Write 16B restore record [dst.l, sav.l, xcnt4.w, ycnt.w, sav_yinc.w, 0.w]
        move.l  a1,(a3)+
        move.l  a4,(a3)+
        move.w  d1,(a3)+
        move.w  d4,(a3)+
        move.w  d2,(a3)+
        clr.w   (a3)+
        addq.w  #1,DB_HUD_H1(a6)

        ; 1. Save-under 4bpp rectangle (ring -> sav, SKEW=0)
        moveq   #-1,d0
        move.w  d0,4(a0)                ; ENDMASK1 = $ffff
        move.w  d0,8(a0)                ; ENDMASK3 = $ffff
        clr.b   25(a0)                  ; SKEW = 0
        move.w  d2,-2(a0)               ; SRC_YINC = sav_yinc
        move.w  #2,10(a0)               ; DST_XINC = 2
        move.w  #2,12(a0)               ; DST_YINC = 2
        move.w  d1,18(a0)               ; XCOUNT = xcnt4
        move.w  #$0203,22(a0)
        move.l  a1,(a0)
        move.l  a4,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)

        move.w  d3,d0
        mulu.w  d4,d0
        lsl.l   #3,d0
        adda.l  d0,a4                   ; advance sav += xcnt * h * 8

        ; 2. Barrel-shift 1bpp planes directly onto ring (skips zero P2/P1 planes!)
        move.w  STE_HUD_TMP_E1(pc),4(a0)
        move.w  STE_HUD_TMP_E3(pc),8(a0)
        move.b  STE_HUD_TMP_SK(pc),25(a0)
        move.w  STE_HUD_TMP_SY(pc),-2(a0)
        move.w  #8,10(a0)               ; DST_XINC = 8
        addq.w  #6,d2                   ; d2 = (170 - xcnt*8) + 6 = 176 - xcnt*8!
        move.w  d2,12(a0)               ; DST_YINC = 176 - xcnt*8
        move.w  d3,18(a0)               ; XCOUNT = xcnt
        movea.l 12(a2),a5               ; TOTMASK
        ; AND ~TOTMASK onto P0, P1, P2 (3 planes, NOT 4!)
        move.w  #$0204,22(a0)
        move.l  a5,(a0)
        move.l  a1,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        move.l  a5,(a0)
        addq.l  #2,a1
        move.l  a1,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        move.l  a5,(a0)
        addq.l  #2,a1
        move.l  a1,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        ; OR TOTMASK -> P3 (+6), SHAD -> P0 (+0), optional P2_HOME -> P2 (+4), P1_AWAY -> P1 (+2)
        move.w  #$0207,22(a0)
        move.l  a5,(a0)
        addq.l  #2,a1                   ; a1 = dst_top + 6 (P3)
        move.l  a1,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        subq.l  #6,a1                   ; a1 = dst_top (P0)
        moveq   #0,d0
        move.w  10(a2),d0               ; plane_sz
        adda.l  d0,a5                   ; SHAD
        move.l  a5,(a0)
        move.l  a1,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        adda.l  d0,a5                   ; P2_HOME -> Plane 2 (+4, Color 12)
        btst    #0,8(a2)
        beq.s   .bdh_np2
        move.l  a5,(a0)
        addq.l  #4,a1
        move.l  a1,14(a0)
        subq.l  #4,a1
        move.w  d4,20(a0)
        move.b  d7,24(a0)
.bdh_np2:
        adda.l  d0,a5                   ; P1_AWAY -> Plane 1 (+2, Color 10)
        btst    #1,8(a2)
        beq.s   .bdh_nb
        move.l  a5,(a0)
        addq.l  #2,a1
        move.l  a1,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
.bdh_nb:
        lea     16(a2),a2
        dbra    d6,.bdh_bx
.bdh_done:
        movem.l (sp)+,d0-d7/a0-a5
        rts

; ---------------------------------------------------------------------------
; Step A.2: Direct Reverse-LIFO Blitter Sprite Restore (4w if 9(a0)!=0, else 8w)
; ---------------------------------------------------------------------------
ste_bk_erase_spr:
        move.w  DB_SCNT(a6),d1
        beq.w   .bes_ret
        clr.w   DB_SCNT(a6)
        movem.l d0-d2/a0-a2,-(sp)
        move.w  d1,d0
        lsl.w   #4,d0
        movea.l DB_STK(a6),a0
        adda.w  d0,a0                   ; end of Backbuffer's sprite restore stack
        move.w  d1,d0
        lsl.w   #8,d0
        ext.l   d0
        movea.l DB_SAV(a6),a1
        adda.l  d0,a1                   ; end of Backbuffer's save-under slots
        lea     BLT_SRC_ADDR.w,a2
        move.w  #2,-4(a2)               ; SRC_XINC = 2
        move.w  #2,-2(a2)               ; SRC_YINC = 2
        move.w  #2,10(a2)               ; DST_XINC = 2
        moveq   #-1,d0
        move.l  d0,4(a2)                ; ENDMASK1/2 = $ffffffff
        move.w  d0,8(a2)                ; ENDMASK3 = $ffff
        move.w  #$0203,22(a2)           ; COPY
        clr.b   25(a2)                  ; SKEW = 0
        moveq   #-$40,d2                ; $c0 HOG
        subq.w  #1,d1
.c2_blp:
        lea     -16(a0),a0
        lea     -256(a1),a1
        moveq   #0,d0
        move.b  8(a0),d0                ; h (1..16)
        beq.s   .c2_bsk
        tst.b   9(a0)                   ; is_4w (1 = 16px single col, 0 = 32px two cols)?
        beq.s   .c2_w8
        move.w  #(RING_STRIDE-6),12(a2)
        move.w  #4,18(a2)
        bra.s   .c2_go
.c2_w8: move.w  #(RING_STRIDE-14),12(a2)
        move.w  #8,18(a2)
.c2_go: move.l  a1,(a2)
        move.l  (a0),14(a2)
        move.w  d0,20(a2)
        move.b  d2,24(a2)
.c2_bsk:
        dbra    d1,.c2_blp
        movem.l (sp)+,d0-d2/a0-a2
.bes_ret:
        rts

; ---------------------------------------------------------------------------
; Step A.3: Reverse-LIFO CPU Restore of Radar Dots/UL + Unrolled Radar Words
; ---------------------------------------------------------------------------
ste_bk_erase_rad:
        movem.l d0-d1/a0-a2,-(sp)
        move.w  DB_RDCNT(a6),d0
        beq.s   .ber_nod
        clr.w   DB_RDCNT(a6)
        move.w  d0,d1
        lsl.w   #2,d0
        move.w  d0,a1
        add.w   d0,d0
        add.w   a1,d0                   ; d0 * 12 (ZERO mulu!)
        movea.l DB_RDR(a6),a0
        adda.w  d0,a0
        subq.w  #1,d1
.ber_dl:
        lea     -12(a0),a0
        movea.l (a0),a1
        move.l  4(a0),(a1)+
        move.l  8(a0),(a1)
        dbra    d1,.ber_dl
.ber_nod:
        move.w  DB_RLCNT(a6),d0
        beq.s   .ber_ret
        clr.w   DB_RLCNT(a6)
        movea.l DB_RLR(a6),a0
        movea.l DB_RPOOL(a6),a2
        move.w  d0,d1
        andi.w  #3,d1
        beq.s   .ber_f4
        subq.w  #1,d1
.ber_fr:
        movea.l (a0)+,a1
        move.l  (a2)+,(a1)+
        move.l  (a2)+,(a1)
        dbra    d1,.ber_fr
.ber_f4:
        lsr.w   #2,d0
        subq.w  #1,d0
        blt.s   .ber_ret
.ber_flp:
        movea.l (a0)+,a1
        move.l  (a2)+,(a1)+
        move.l  (a2)+,(a1)
        movea.l (a0)+,a1
        move.l  (a2)+,(a1)+
        move.l  (a2)+,(a1)
        movea.l (a0)+,a1
        move.l  (a2)+,(a1)+
        move.l  (a2)+,(a1)
        movea.l (a0)+,a1
        move.l  (a2)+,(a1)+
        move.l  (a2)+,(a1)
        dbra    d0,.ber_flp
.ber_ret:
        movem.l (sp)+,d0-d1/a0-a2
        rts

; ---------------------------------------------------------------------------
; Step C: Split Solid-$ffff + Masked Radar Draw + DOT_X_LUT 23-Dot Drawer
; ---------------------------------------------------------------------------
ste_bk_draw_rad:
        move.w  -$0f82(a4),d0
        cmpi.w  #$0a,d0
        beq.s   .bdr_wo_on
        cmpi.w  #$0b,d0
        beq.s   .bdr_wo_on
        cmpi.w  #$01,d0
        bne.s   .bdr_wo_off
        tst.w   STE_WALKOUT
        bne.w   .bdr_done_ret
        bra.s   .bdr_chk_en
.bdr_wo_on:
        move.w  #1,STE_WALKOUT
        rts
.bdr_wo_off:
        clr.w   STE_WALKOUT
        cmpi.w  #$0d,d0
        beq.w   .bdr_done_ret
        cmpi.w  #$0e,d0
        beq.w   .bdr_done_ret
.bdr_chk_en:
        tst.w   -$0e10(a4)
        ble.w   .bdr_done_ret
        move.w  -$0e0a(a4),d6
        ble.w   .bdr_done_ret
        movem.l d0-d7/a0-a3/a5,-(sp)
        movea.l DB_RLR(a6),a2
        movea.l DB_RPOOL(a6),a5
        moveq   #0,d7
        lsr.w   #2,d6
        subq.w  #2,d6                   ; 8,12,16,20,24 -> 0..4
        cmpi.w  #5,d6
        bcc.w   .br_dots
        ifd COMPACT
        addq.w  #2,d6
        lsl.w   #2,d6
        cmp.w   radar_scale(pc),d6
        beq.s   .scale_ready
        bsr.w   bake_scale
.scale_ready:
        moveq   #0,d6
        else
        swap    d6
        clr.w   d6
        lsr.l   #1,d6                   ; scale_idx * $8000
        endif
        moveq   #0,d0
        move.w  STE_BK_HSCR(pc),d0
        ifd COMPACT
        mulu.w  #1152,d0                ; max 1118 B at scale 8
        else
        lsl.l   #8,d0
        lsl.l   #3,d0                   ; hscr * 2048
        endif
        add.l   d6,d0
        lea     STE_RAD_BAKE.l,a3
        adda.l  d0,a3
        move.w  (a3)+,d0                ; solid_cnt ($ffff words)
        move.w  (a3)+,d1                ; mask_cnt (partial words)
        move.w  d0,d7
        add.w   d1,d7                   ; total words saved for ste_bk_erase_rad!
        beq.w   .br_dots

        ; 1. Solid $ffff horizontal radar words (2B delta only, ZERO RMW!)
        tst.w   d0
        beq.s   .br_ms_go
        movea.l DB_START(a6),a1
        move.l  #$ffff0000,d4
        move.l  #$0000ffff,d5
        move.w  d0,d6
        andi.w  #3,d6
        beq.s   .br_sf4
        subq.w  #1,d6
.br_srem:
        adda.w  (a3)+,a1
        move.l  a1,(a2)+
        move.l  (a1),(a5)+
        move.l  4(a1),(a5)+
        move.l  d4,(a1)
        move.l  d5,4(a1)
        dbra    d6,.br_srem
.br_sf4:
        lsr.w   #2,d0
        subq.w  #1,d0
        blt.s   .br_ms_go
.br_sflp:
        adda.w  (a3)+,a1
        move.l  a1,(a2)+
        move.l  (a1),(a5)+
        move.l  4(a1),(a5)+
        move.l  d4,(a1)
        move.l  d5,4(a1)
        adda.w  (a3)+,a1
        move.l  a1,(a2)+
        move.l  (a1),(a5)+
        move.l  4(a1),(a5)+
        move.l  d4,(a1)
        move.l  d5,4(a1)
        adda.w  (a3)+,a1
        move.l  a1,(a2)+
        move.l  (a1),(a5)+
        move.l  4(a1),(a5)+
        move.l  d4,(a1)
        move.l  d5,4(a1)
        adda.w  (a3)+,a1
        move.l  a1,(a2)+
        move.l  (a1),(a5)+
        move.l  4(a1),(a5)+
        move.l  d4,(a1)
        move.l  d5,4(a1)
        dbra    d0,.br_sflp

        ; 2. Masked radar words (endpoints & vertical dotted lines)
.br_ms_go:
        tst.w   d1
        beq.w   .br_dots
        movea.l DB_START(a6),a1
        move.w  d1,d6
        andi.w  #3,d6
        beq.s   .br_f4
        subq.w  #1,d6
.br_rem:
        adda.w  (a3)+,a1
        move.w  (a3)+,d4
        move.l  (a3)+,d5
        move.l  a1,(a2)+
        move.l  (a1),(a5)+
        move.l  4(a1),(a5)+
        or.w    d4,(a1)
        and.l   d5,2(a1)
        or.w    d4,6(a1)
        dbra    d6,.br_rem
.br_f4:
        lsr.w   #2,d1
        subq.w  #1,d1
        blt.s   .br_dots
.br_f0:
        adda.w  (a3)+,a1
        move.w  (a3)+,d4
        move.l  (a3)+,d5
        move.l  a1,(a2)+
        move.l  (a1),(a5)+
        move.l  4(a1),(a5)+
        or.w    d4,(a1)
        and.l   d5,2(a1)
        or.w    d4,6(a1)
        adda.w  (a3)+,a1
        move.w  (a3)+,d4
        move.l  (a3)+,d5
        move.l  a1,(a2)+
        move.l  (a1),(a5)+
        move.l  4(a1),(a5)+
        or.w    d4,(a1)
        and.l   d5,2(a1)
        or.w    d4,6(a1)
        adda.w  (a3)+,a1
        move.w  (a3)+,d4
        move.l  (a3)+,d5
        move.l  a1,(a2)+
        move.l  (a1),(a5)+
        move.l  4(a1),(a5)+
        or.w    d4,(a1)
        and.l   d5,2(a1)
        or.w    d4,6(a1)
        adda.w  (a3)+,a1
        move.w  (a3)+,d4
        move.l  (a3)+,d5
        move.l  a1,(a2)+
        move.l  (a1),(a5)+
        move.l  4(a1),(a5)+
        or.w    d4,(a1)
        and.l   d5,2(a1)
        or.w    d4,6(a1)
        dbra    d1,.br_f0

.br_dots:
        move.w  d7,DB_RLCNT(a6)
        bsr.w   ste_bk_draw_dots
        movem.l (sp)+,d0-d7/a0-a3/a5
.bdr_done_ret:
        rts

; ---------------------------------------------------------------------------
; Pre-bake 640 Sprites (with max_1col_skew!), 32-bit Tilemap, & 336-entry DOT_XLUT
; ---------------------------------------------------------------------------
ste_prebake_assets:
        movem.l d0-d7/a0-a6,-(sp)
        ifd COMPACT
        lea     SPR_OFFSETS.l,a0
        move.w  #319,d0
        moveq   #-1,d1
.invalidate:
        move.l  d1,(a0)+
        dbra    d0,.invalidate
        lea     STE_SPR_CACHE.l,a0
        moveq   #63,d0
.tags:
        move.w  d1,136(a0)
        lea     138(a0),a0
        dbra    d0,.tags
        clr.w   next_slot
        bra.w   build_dot_lut

; d0.w = frame ID, a2 = slot. Only save the baking registers on a miss.
; Both teams can use IDs 64 apart. Any frame can occupy any of the 64
; slots, and the list retains IDs so eviction never leaves a stale pointer.
next_slot: dc.w 0
get_sprite:
        add.w   d0,d0
        lea     SPR_OFFSETS.l,a2
        move.w  0(a2,d0.w),d3
        bmi.s   .miss
        lea     STE_SPR_CACHE.l,a2
        adda.w  d3,a2
        rts
.miss:
        movem.l d0-d6/a0-a1/a4-a6,-(sp)
        move.w  next_slot(pc),d3
; Low tag bit pins a queued slot until the batch draws it. At most 32
; of 64 slots can be pinned. Empty tags ($ffff) are always available.
.find_slot:
        lea     STE_SPR_CACHE.l,a6
        adda.w  d3,a6
        move.w  d3,d2
        addi.w  #138,d3
        cmpi.w  #64*138,d3
        blo.s   .advance
        moveq   #0,d3
.advance:
        move.w  136(a6),d1
        bmi.s   .unused
        btst    #0,d1
        bne.s   .find_slot
        move.w  #-1,0(a2,d1.w)
.unused:
        move.w  d3,next_slot
        move.w  d2,0(a2,d0.w)
        move.w  d0,136(a6)
        movea.l a6,a2
        movea.l (KO2_A4-$11f0).l,a4
        adda.w  d0,a4
        movea.l (KO2_A4-$1204).l,a5
        else
        movea.l (KO2_A4-$11f0).l,a4     ; 640-word sprite offset table
        movea.l (KO2_A4-$1204).l,a5     ; KO2 3bpp sprite sheet base
        lea     STE_SPR_CACHE.l,a6      ; 640 x 256B
        move.w  #639,d7
.pbs_sp:
        endif
        moveq   #0,d0
        move.w  (a4)+,d0
        lea     0(a5,d0.l),a1
        moveq   #0,d1                   ; y_skip (0..16)
        moveq   #15,d2
.pbs_tt:
        move.w  (a1),d0
        or.w    $28(a1),d0
        or.w    $50(a1),d0
        bne.s   .pbs_tf
        addq.w  #1,d1
        lea     $78(a1),a1
        dbra    d2,.pbs_tt
        clr.l   (a6)                    ; empty frame: y_skip=0, trimmed_h=0
        clr.l   4(a6)
        bra.s   .pbs_nx
.pbs_tf:
        move.w  d1,(a6)                 ; +0: y_skip.w
        lea     8(a6),a0                ; +8: contiguous [P0, P1, P2, MASK] rows
        moveq   #0,d1                   ; OR of all MASK rows (for max_1col_skew!)
        moveq   #0,d5                   ; flags: bit0=P0, bit1=P1, bit2=P2
        moveq   #0,d6                   ; row_idx (1..16)
        moveq   #0,d3                   ; trimmed_h (1..16)
.pbs_rw:
        addq.w  #1,d6
        move.w  (a1),d0
        beq.s   .pbs_p1
        bset    #0,d5
.pbs_p1:
        move.w  d0,(a0)+
        move.w  $28(a1),d4
        beq.s   .pbs_p2
        bset    #1,d5
.pbs_p2:
        move.w  d4,(a0)+
        or.w    d4,d0
        move.w  $50(a1),d4
        beq.s   .pbs_pm
        bset    #2,d5
.pbs_pm:
        move.w  d4,(a0)+
        or.w    d4,d0                   ; MASK = P0 | P1 | P2
        beq.s   .pbs_w3
        move.w  d6,d3
        or.w    d0,d1                   ; accumulate horizontal span across all active rows
.pbs_w3:
        move.w  d0,(a0)+
        lea     $78(a1),a1
        dbra    d2,.pbs_rw
        move.w  d3,2(a6)                ; +2: trimmed_h.w (1..16)
        move.w  d5,4(a6)                ; +4: flags.w
        ; Count trailing zero bits of d1.w (d1 != 0 guaranteed!) -> max_1col_skew (0..15)
        moveq   #0,d0
.pbs_tz:
        btst    d0,d1
        bne.s   .pbs_tzd
        addq.w  #1,d0
        bra.s   .pbs_tz
.pbs_tzd:
        move.w  d0,6(a6)                ; +6: max_1col_skew (skew <= this fits in 16px = 4w!)
.pbs_nx:
        ifd COMPACT
        movem.l (sp)+,d0-d6/a0-a1/a4-a6
        rts
        else
        lea     256(a6),a6
        dbra    d7,.pbs_sp

        ; Pre-expand 80x96 16-bit tilemap -> 7,680 32-bit tile addresses ($15e800..$165fff)
        ; IDs 0..255 = KO2 South tiles @ SKO_KO2_TILES; IDs 256..511 = Sensi North tiles @ SKO_SENSI_TILES
        lea     SKO_PIT_BUF+32.l,a0
        lea     STE_MAP32.l,a2
        move.w  #7679,d1
.pbm_lp:
        moveq   #0,d0
        move.w  (a0)+,d0
        cmpi.w  #256,d0
        bcs.s   .pbm_ko2
        subi.w  #256,d0
        mulu.w  #96,d0
        lea     SKO_SENSI_TILES.l,a1
        bra.s   .pbm_st
.pbm_ko2:
        mulu.w  #96,d0
        lea     SKO_KO2_TILES.l,a1
.pbm_st:
        lea     0(a1,d0.l),a3
        move.l  a3,(a2)+
        dbra    d1,.pbm_lp

        endif
build_dot_lut:
        ; Pre-build 336 x 16B DOT_XLUT ($166000..$1674ff) for zero-shift 32-bit dot plotting!
        ; Entry layout: [+0: col_off.w, +2: $0000.w, +4: m.w, +6: m.w, +8: ~m.w, +10: ~m.w, +12: ~m.w, +14: $ffff.w]
        lea     STE_DOT_XLUT.l,a0
        moveq   #0,d0                   ; x_sh = 0..335
.pbd_lp:
        move.w  d0,d1
        andi.w  #$fff0,d1
        lsr.w   #1,d1                   ; col_byte_off = (x_sh >> 4) * 8
        move.w  d0,d2
        andi.w  #15,d2
        move.w  #$c000,d3
        lsr.w   d2,d3                   ; m = $c000 >> (x_sh & 15)
        move.w  d3,d4
        not.w   d4                      ; ~m
        move.w  d1,(a0)+                ; +0: col_off.w
        clr.w   (a0)+                   ; +2: $0000 -> 2(a0).l = [$0000 : m]
        move.w  d3,(a0)+                ; +4: m     -> 4(a0).l = [m : m]
        move.w  d3,(a0)+                ; +6: m
        move.w  d4,(a0)+                ; +8: ~m    -> 8(a0).l = [~m : ~m]
        move.w  d4,(a0)+                ; +10: ~m
        move.w  d4,(a0)+                ; +12: ~m   -> 12(a0).l = [~m : $ffff]
        move.w  #-1,(a0)+               ; +14: $ffff
        addq.w  #1,d0
        cmpi.w  #336,d0
        blt.s   .pbd_lp

        movem.l (sp)+,d0-d7/a0-a6
        rts

; Pre-bake ALL 5 radar zoom scales (8, 12, 16, 20, 24 -> 5 x 32 KB = 160 KB @ $10e800..$1367ff)
ste_prebake_all_rad:
        ifd COMPACT
        moveq   #16,d6
bake_scale:
        move.w  d6,radar_scale
        movem.l d0-d7/a0-a5,-(sp)
        lea     STE_RAD_BAKE.l,a2
        moveq   #4,d4
        moveq   #4,d5
        bsr.w   ste_build_rad_cache
        bsr.w   ste_rad_bake_big
        movem.l (sp)+,d0-d7/a0-a5
        rts
radar_scale: dc.w 0
        else
        movem.l d0-d7/a0-a5,-(sp)
        lea     STE_RAD_BAKE.l,a2
        moveq   #8,d6
.pba_lp:
        moveq   #4,d4
        moveq   #4,d5
        bsr.s   ste_build_rad_cache
        bsr.w   ste_rad_bake_big
        adda.l  #$8000,a2
        addq.w  #4,d6
        cmpi.w  #24,d6
        ble.s   .pba_lp
        movem.l (sp)+,d0-d7/a0-a5
        rts

        endif
ste_build_rad_cache:
        movem.l d0-d3/d7/a0/a3,-(sp)
        lea     sko_rad_tbl(pc),a3
        lea     STE_RAD_CACHE.l,a0
        moveq   #0,d7
.rc_hl: move.w  (a3)+,d0
        blt.s   .rc_hd
        move.w  (a3)+,d1
        move.w  (a3)+,d2
        ext.l   d0
        divs.w  d6,d0
        add.w   d4,d0
        move.w  d0,(a0)+
        ext.l   d1
        divs.w  d6,d1
        add.w   d5,d1
        move.w  d1,(a0)+
        ext.l   d2
        divs.w  d6,d2
        add.w   d4,d2
        move.w  d2,(a0)+
        addq.w  #1,d7
        bra.s   .rc_hl
.rc_hd: move.w  d7,STE_RAD_C_HCNT
        moveq   #0,d7
.rc_vl: move.w  (a3)+,d0
        blt.s   .rc_vd
        move.w  (a3)+,d1
        move.w  (a3)+,d2
        ext.l   d0
        divs.w  d6,d0
        add.w   d4,d0
        move.w  d0,(a0)+
        ext.l   d1
        divs.w  d6,d1
        add.w   d5,d1
        move.w  d1,(a0)+
        ext.l   d2
        divs.w  d6,d2
        add.w   d5,d2
        move.w  d2,(a0)+
        addq.w  #1,d7
        bra.s   .rc_vl
.rc_vd: move.w  d7,STE_RAD_C_VCNT
        movem.l (sp)+,d0-d3/d7/a0/a3
        rts

ste_rad_bake_big:
        movem.l d0-d7/a0-a5,-(sp)
        moveq   #0,d5                   ; hscr = 0..15
.rbk_hs:
        lea     RAD_SCRATCH.l,a0
        move.w  #2099,d0
.rbk_cl:
        clr.l   (a0)+
        dbra    d0,.rbk_cl
        lea     RAD_SCRATCH.l,a1
        lea     STE_RAD_CACHE.l,a3
        move.w  STE_RAD_C_HCNT(pc),d6
        beq.s   .rbk_vs
        subq.w  #1,d6
.rbk_hl:
        move.w  (a3)+,d0
        move.w  (a3)+,d1
        move.w  (a3)+,d2
        cmpi.w  #PITCH_VIS_H,d1
        bcc.s   .rbk_hn
        add.w   d5,d0
        add.w   d5,d2
        mulu.w  #42,d1
        lea     0(a1,d1.l),a0
.rbk_hx:
        cmp.w   d2,d0
        bgt.s   .rbk_hn
        cmpi.w  #336,d0
        bcc.s   .rbk_hn
        move.w  d0,d3
        lsr.w   #4,d3
        add.w   d3,d3
        move.w  d0,d4
        not.w   d4
        andi.w  #15,d4
        move.w  0(a0,d3.w),d7
        bset    d4,d7
        move.w  d7,0(a0,d3.w)
        addq.w  #1,d0
        bra.s   .rbk_hx
.rbk_hn:
        dbra    d6,.rbk_hl
.rbk_vs:
        move.w  STE_RAD_C_VCNT(pc),d6
        beq.s   .rbk_pk
        subq.w  #1,d6
.rbk_vl:
        move.w  (a3)+,d0
        move.w  (a3)+,d1
        move.w  (a3)+,d2
        cmpi.w  #320,d0
        bcc.s   .rbk_vn
        cmpi.w  #PITCH_VIS_H,d2
        bcs.s   .rbk_vy2
        move.w  #(PITCH_VIS_H-1),d2
.rbk_vy2:
        add.w   d5,d0
        move.w  d0,d3
        lsr.w   #4,d3
        add.w   d3,d3
        move.w  d0,d4
        not.w   d4
        andi.w  #15,d4
.rbk_vy:
        cmp.w   d2,d1
        bgt.s   .rbk_vn
        move.w  d1,d7
        mulu.w  #42,d7
        add.w   d3,d7
        move.w  0(a1,d7.l),d0
        bset    d4,d0
        move.w  d0,0(a1,d7.l)
        addq.w  #4,d1
        bra.s   .rbk_vy
.rbk_vn:
        dbra    d6,.rbk_vl

        ; Pack Pass 1 (solid $ffff words -> delta.w) + Pass 2 (masked words -> [delta.w, m.w, ~m.w, ~m.w])
.rbk_pk:
        moveq   #0,d0
        move.w  d5,d0
        ifd COMPACT
        mulu.w  #1152,d0                ; max 1118 B at scale 8
        else
        lsl.l   #8,d0
        lsl.l   #3,d0                   ; hscr * 2048
        endif
        movea.l a2,a4
        adda.l  d0,a4
        movea.l a4,a5                   ; header [solid_cnt.w, mask_cnt.w]
        clr.l   (a4)+
        ; Pass 1: solid $ffff words
        movea.l a1,a0
        moveq   #0,d2                   ; prev_off = 0
        moveq   #0,d3                   ; rel_off = 0
        moveq   #0,d7                   ; total emitted (cap <= 254)
        move.w  #(194*21-1),d6
.rbk_p1:
        move.w  (a0)+,d0
        cmpi.w  #-1,d0
        bne.s   .rbk_p1n
        cmpi.w  #254,d7
        bcc.s   .rbk_p1d
        move.w  d3,d1
        sub.w   d2,d1
        move.w  d3,d2
        move.w  d1,(a4)+                ; 2-byte delta only!
        addq.w  #1,d7
.rbk_p1n:
        addq.w  #8,d3
        dbra    d6,.rbk_p1
.rbk_p1d:
        move.w  d7,(a5)                 ; +0: solid_cnt.w
        ; Pass 2: partial-mask words (0 < m < $ffff)
        movea.l a1,a0
        moveq   #0,d2                   ; reset prev_off = 0 (Pass 2 starts at DB_START!)
        moveq   #0,d3
        moveq   #0,d4                   ; mask_cnt
        move.w  #(194*21-1),d6
.rbk_p2:
        move.w  (a0)+,d0
        beq.s   .rbk_p2n
        cmpi.w  #-1,d0
        beq.s   .rbk_p2n
        cmpi.w  #254,d7
        bcc.s   .rbk_p2d
        ifd COMPACT
        move.l  a4,d1
        sub.l   a5,d1
        cmpi.w  #1152-8,d1
        bhi.s   .rbk_p2d
        endif
        move.w  d3,d1
        sub.w   d2,d1
        move.w  d3,d2
        move.w  d1,(a4)+                ; +0: delta.w
        move.w  d0,(a4)+                ; +2: m.w
        not.w   d0
        move.w  d0,(a4)+                ; +4: ~m.w
        move.w  d0,(a4)+                ; +6: ~m.w
        addq.w  #1,d7
        addq.w  #1,d4
.rbk_p2n:
        addq.w  #8,d3
        dbra    d6,.rbk_p2
.rbk_p2d:
        move.w  d4,2(a5)                ; +2: mask_cnt.w
        addq.w  #1,d5
        cmpi.w  #16,d5
        blt.w   .rbk_hs
        movem.l (sp)+,d0-d7/a0-a5
        rts

; ---------------------------------------------------------------------------
; Zero-Shift 32-Bit Register-Pipelined 23-Dot Drawer via STE_DOT_XLUT ($166000)
; ---------------------------------------------------------------------------
ste_bk_draw_dots:
        movem.l a1/a4,-(sp)
        movea.l DB_RDR(a6),a2
        lea     STE_Y168_TBL.l,a3
        moveq   #0,d7
        move.l  -$0e14(a4),-(sp)        ; +4(sp): ball_x.w | ball_y.w
        move.l  -$4fbc(a4),-(sp)        ; +0(sp): Away 11 players ptr
        movea.l -$5012(a4),a5           ; Home 11 players ptr
        movea.l DB_START(a6),a1
        move.w  STE_BK_HSCR(pc),d0
        lsl.w   #4,d0                   ; hscr * 16 (pre-offset into STE_DOT_XLUT!)
        lea     STE_DOT_XLUT.l,a4
        adda.w  d0,a4
        moveq   #10,d5
.bd2_hl:
        tst.w   $0c(a5)
        beq.s   .bd2_hn
        move.w  $20(a5),d0
        cmpi.w  #318,d0
        bcc.s   .bd2_hn
        move.w  $22(a5),d1
        cmpi.w  #194,d1
        bcc.s   .bd2_hn
        lsl.w   #4,d0
        lea     0(a4,d0.w),a0           ; 16B LUT entry for (x + hscr)
        add.w   d1,d1
        move.w  (a0),d0                 ; col_byte_off
        add.w   0(a3,d1.w),d0           ; + y * 168
        move.l  8(a0),d2                ; [~m : ~m]
        move.l  4(a0),d3                ; [m : m]
        lea     0(a1,d0.w),a0
        move.l  a0,(a2)+
        move.l  (a0)+,d0                ; [P0 : P1]
        move.l  (a0),d1                 ; [P2 : P3]
        move.l  d0,(a2)+
        move.l  d1,(a2)+
        and.l   d2,d0                   ; clear P0 & P1
        or.l    d3,d1                   ; set P2 & P3 -> Color 12 (Home)!
        move.l  d1,(a0)
        move.l  d0,-(a0)
        addq.w  #1,d7
.bd2_hn:
        lea     $186(a5),a5
        dbra    d5,.bd2_hl

        movea.l (sp)+,a5                ; Away 11 players ptr
        moveq   #10,d5
.bd2_al:
        tst.w   $0c(a5)
        beq.s   .bd2_an
        move.w  $20(a5),d0
        cmpi.w  #318,d0
        bcc.s   .bd2_an
        move.w  $22(a5),d1
        cmpi.w  #194,d1
        bcc.s   .bd2_an
        lsl.w   #4,d0
        lea     0(a4,d0.w),a0
        add.w   d1,d1
        move.w  (a0),d0
        add.w   0(a3,d1.w),d0
        move.l  12(a0),d2               ; [~m : $ffff]
        move.l  2(a0),d3                ; [$0000 : m]
        lea     0(a1,d0.w),a0
        move.l  a0,(a2)+
        move.l  (a0)+,d0
        move.l  (a0),d1
        move.l  d0,(a2)+
        move.l  d1,(a2)+
        and.l   d2,d0                   ; clear P0
        or.l    d3,d0                   ; set P1
        and.l   d2,d1                   ; clear P2
        or.l    d3,d1                   ; set P3 -> Color 10 (Away)!
        move.l  d1,(a0)
        move.l  d0,-(a0)
        addq.w  #1,d7
.bd2_an:
        lea     $186(a5),a5
        dbra    d5,.bd2_al

        move.w  (sp)+,d0                ; ball_x
        move.w  (sp)+,d1                ; ball_y
        cmpi.w  #318,d0
        bcc.s   .bd2_dn
        cmpi.w  #194,d1
        bcc.s   .bd2_dn
        lsl.w   #4,d0
        lea     0(a4,d0.w),a0
        add.w   d1,d1
        move.w  (a0),d0
        add.w   0(a3,d1.w),d0
        move.l  8(a0),d2                ; [~m : ~m]
        move.l  12(a0),d3               ; [~m : $ffff]
        move.l  2(a0),d4                ; [$0000 : m]
        lea     0(a1,d0.w),a0
        move.l  a0,(a2)+
        move.l  (a0)+,d0
        move.l  (a0),d1
        move.l  d0,(a2)+
        move.l  d1,(a2)+
        and.l   d2,d0
        and.l   d3,d1
        or.l    d4,d1
        move.l  d1,(a0)
        move.l  d0,-(a0)
        addq.w  #1,d7
.bd2_dn:
        movem.l (sp)+,a1/a4
        move.w  d7,DB_RDCNT(a6)
        rts

; ---------------------------------------------------------------------------
; Active Controlled Player Black Underline (16x1 solid $ffff, target dashed $fc3f)
; ---------------------------------------------------------------------------
ste_bk_draw_ul:
        movem.l d0-d4/d7/a0/a2/a5,-(sp)
        move.w  DB_RDCNT(a6),d7
        move.w  d7,d0
        lsl.w   #2,d0
        move.w  d0,d1
        add.w   d0,d0
        add.w   d1,d0                   ; d7 * 12 (ZERO mulu!)
        movea.l DB_RDR(a6),a2
        adda.w  d0,a2
        lea     -$5012(a4),a0
        tst.l   $12(a0)
        beq.s   .ul_away
        move.l  $16(a0),d0
        beq.s   .ul_away
        btst    #0,d0
        bne.s   .ul_away
        movea.l d0,a5
        move.w  #$ffff,d4
        bsr.s   .ul_one
.ul_away:
        lea     -$4fbc(a4),a0
        tst.l   $12(a0)
        beq.s   .ul_dash
        move.l  $16(a0),d0
        beq.s   .ul_dash
        btst    #0,d0
        bne.s   .ul_dash
        movea.l d0,a5
        move.w  #$ffff,d4
        bsr.s   .ul_one
.ul_dash:
        move.l  STE_UL_DASH(pc),d0
        beq.s   .ul_done
        clr.l   STE_UL_DASH
        btst    #0,d0
        bne.s   .ul_done
        movea.l d0,a5
        move.w  #$fc3f,d4
        bsr.s   .ul_one
.ul_done:
        move.w  d7,DB_RDCNT(a6)
        movem.l (sp)+,d0-d4/d7/a0/a2/a5
        rts

.ul_one:
        tst.l   $b8(a5)
        beq.s   .ul_ret
        cmpi.w  #46,d7
        bcc.s   .ul_ret
        move.w  (a5),d0
        addi.w  #168,d0
        sub.w   STE_CUR_WX(pc),d0
        cmpi.w  #305,d0
        bcc.s   .ul_ret
        move.w  4(a5),d1
        addi.w  #72,d1
        sub.w   STE_CUR_WY(pc),d1
        cmpi.w  #PITCH_VIS_H,d1
        bcc.s   .ul_ret
        add.w   STE_BK_HSCR(pc),d0
        move.w  d0,d2
        andi.w  #15,d2
        moveq   #0,d3
        move.w  d4,d3
        swap    d3
        lsr.l   d2,d3
        lsr.w   #4,d0
        lsl.w   #3,d0
        ext.l   d0
        bsr.w   ste_sy_ptr
        swap    d3
        tst.w   d3
        beq.s   .ul_w2
        bsr.s   .ul_put
.ul_w2: swap    d3
        tst.w   d3
        beq.s   .ul_ret
        addq.l  #8,a0
.ul_put:
        move.w  d3,d0
        not.w   d0
        move.l  a0,(a2)+
        move.l  (a0),(a2)+
        move.l  4(a0),(a2)+
        addq.w  #1,d7
        or.w    d3,(a0)
        and.w   d0,2(a0)
        and.w   d0,4(a0)
        or.w    d3,6(a0)
.ul_ret:
        rts

; ---------------------------------------------------------------------------
; Step D: Direct Batched Sprites (X-trimmed 4w single-col + 8w two-col HOG Blitter!)
; ---------------------------------------------------------------------------
ste_bk_draw_spr:
        tst.w   STE_SPR_CNT
        beq.w   .bds_ret
        movem.l d0-d7/a0-a6,-(sp)
        lea     STE_SPR_LIST.l,a5       ; active sprite source list
        movea.l DB_STK(a6),a3           ; Backbuffer sprite draw/restore stack
        lea     STE_Y168_TBL.l,a4       ; keep y*168 LUT in a4 (ZERO bsr ste_sy_ptr!)
        moveq   #0,d6                   ; drawn count (0..31)
        moveq   #0,d7                   ; current slot index
.bds_lp:
        cmp.w   STE_SPR_CNT(pc),d7
        bcc.w   .bds_done
        movea.l (a5),a0                 ; KO2 save-record ptr (a3)
        tst.l   (a0)                    ; did KO2 clear (a3) directly?
        bne.s   .bds_alive
        ; Purge dead sprite slot in-place & maintain (a3) = slot_idx + 1!
        move.w  STE_SPR_CNT(pc),d0
        subq.w  #1,d0
        move.w  d0,STE_SPR_CNT
        cmp.w   d7,d0
        beq.w   .bds_done
        lsl.w   #4,d0
        lea     STE_SPR_LIST.l,a0
        adda.w  d0,a0
        movea.l (a0),a2
        tst.l   (a2)                    ; only update if swapped entity is still alive!
        beq.s   .bds_pcp
        moveq   #0,d0
        move.w  d7,d0
        addq.w  #1,d0
        ori.l   #$00070000,d0
        move.l  d0,(a2)
.bds_pcp:
        movea.l a5,a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        bra.s   .bds_lp
.bds_alive:
        move.w  10(a5),d1               ; world_y
        sub.w   STE_CUR_WY(pc),d1       ; scr_y
        cmpi.w  #-15,d1
        blt.w   .bds_nxt
        cmpi.w  #PITCH_VIS_H,d1
        bge.w   .bds_nxt
        ifd COMPACT
        move.w  6(a5),d0
        bsr.w   get_sprite
        else
        movea.l 4(a5),a2                ; pre-baked 256B sprite slot
        endif
        move.w  2(a2),d3                ; pre-baked trimmed_h (0..16)
        beq.w   .bds_nxt
        add.w   (a2),d1                 ; scr_y += pre-baked y_skip
        cmpi.w  #PITCH_VIS_H,d1
        bge.w   .bds_nxt
        moveq   #0,d4                   ; top-clip byte offset into sprite rows
        tst.w   d1
        bge.s   .bds_ytop
        add.w   d1,d3
        ble.w   .bds_nxt
        move.w  d1,d4
        neg.w   d4
        lsl.w   #3,d4                   ; (-scr_y) * 8 bytes per row
        moveq   #0,d1
.bds_ytop:
        move.w  #PITCH_VIS_H,d0
        sub.w   d1,d0
        cmp.w   d3,d0
        bge.s   .bds_hok
        move.w  d0,d3
.bds_hok:
        move.w  8(a5),d0                ; world_x
        move.w  d0,d2
        andi.w  #15,d2                  ; d2 = skew (0..15)
        lsr.w   #4,d0                   ; world_col (0..79)
        sub.w   DB_TX(a6),d0            ; rel_col
        blt.s   .bds_nxt
        moveq   #0,d5                   ; d5 = is_4w (1 if skew <= max_1col_skew!)
        cmp.w   6(a2),d2
        bhi.s   .bds_chk20
        moveq   #1,d5
.bds_chk20:
        cmpi.w  #20,d0
        bgt.s   .bds_nxt
        bne.s   .bds_xok
        tst.w   d5                      ; rel_col == 20: safe whenever sprite fits in 1 col!
        beq.s   .bds_nxt
.bds_xok:
        lsl.w   #3,d0                   ; rel_col * 8 (0..160)
        add.w   d1,d1
        add.w   0(a4,d1.w),d0           ; + scr_y * 168 (<= 33,592 -> unsigned 16-bit, <65536!)
        moveq   #0,d1
        move.w  d0,d1
        movea.l DB_START(a6),a0
        adda.l  d1,a0                   ; a0 = dst_top (inlined, ZERO bsr!)
        ; Push 16B record: [+0: dst.l, +4: top_off.l, +8: h.b, +9: is_4w.b, +10: skew.w, +12: slot.l]
        move.l  a0,(a3)+
        move.l  d4,(a3)+
        move.b  d3,(a3)+
        move.b  d5,(a3)+
        move.w  d2,(a3)+
        move.l  a2,(a3)+
        ifd COMPACT
        bset    #0,137(a2)
        endif
        addq.w  #1,d6
        cmpi.w  #32,d6
        bcc.s   .bds_done
.bds_nxt:
        lea     16(a5),a5
        addq.w  #1,d7
        bra.w   .bds_lp
.bds_done:
        move.w  d6,DB_SCNT(a6)
        beq.w   .bds_fin

        ; === Inline Direct Supervisor HOG Sprite Loop (ZERO TRAP #8!) ===
        movea.l DB_SAV(a6),a5           ; a5 = DB_SAV slot
        movea.l DB_STK(a6),a6           ; a6 = DB_STK cursor
        lea     BLT_SRC_ADDR.w,a0
        move.w  #-1,6(a0)               ; ENDMASK2 = $ffff (constant across all sprites!)
        moveq   #-$40,d7                ; $c0 HOG
        subq.w  #1,d6
.c3_bsp:
        movea.l 12(a6),a1
        ifd COMPACT
        bclr    #0,137(a1)
        endif
        movea.l (a6),a4                 ; dst_top
        moveq   #0,d4
        move.b  8(a6),d4                ; trimmed h (1..16)
        move.w  4(a1),d2                ; flags: bit0=P0, bit1=P1, bit2=P2
        addq.l  #8,a1                   ; a1 -> [P0, P1, P2, MASK] rows
        adda.l  4(a6),a1                ; apply top-clip row offset
        lea     6(a1),a3                ; a3 -> MASK[0]

        ; Common Save-Under setup (ENDMASK1/3=$ffff, SKEW=0, SRC/DST_XINC=2, DST_YINC=2)
        moveq   #-1,d0
        move.w  d0,4(a0)
        move.w  d0,8(a0)
        clr.b   25(a0)
        move.w  #2,-4(a0)
        move.w  #2,10(a0)
        move.w  #2,12(a0)
        move.w  #$0203,22(a0)
        move.l  a4,(a0)
        move.l  a5,14(a0)
        move.w  d4,20(a0)
        move.w  10(a6),d1               ; skew (0..15)
        bne.s   .c3b_sk
        ; --- Path A: skew == 0 -> 3 blits total (4w save + 3w AND ~MASK + 4w OR)! ---
        move.w  #(RING_STRIDE-6),-2(a0)
        move.w  #4,18(a0)
        move.b  d7,24(a0)
        clr.w   -4(a0)
        move.w  #8,-2(a0)
        move.w  #3,18(a0)
        move.w  #(RING_STRIDE-4),12(a0)
        move.w  #$0204,22(a0)
        move.l  a3,(a0)
        move.l  a4,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        move.w  #2,-4(a0)
        move.w  #2,-2(a0)
        move.w  #4,18(a0)
        move.w  #(RING_STRIDE-6),12(a0)
        move.w  #$0207,22(a0)
        move.l  a1,(a0)
        move.l  a4,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        bra.w   .c3b_nx

.c3b_sk:
        tst.b   9(a6)                   ; Path B: 0 < skew <= max_1col_skew -> 1-col (4w)!
        beq.s   .c3b_s8
        move.w  #(RING_STRIDE-6),-2(a0) ; 4w save-under (50% fewer bus words!)
        move.w  #4,18(a0)
        move.b  d7,24(a0)
        lsr.w   d1,d0                   ; d0 = $ffff >> skew
        move.w  d0,4(a0)                ; ENDMASK1
        clr.w   -4(a0)                  ; SRC_XINC = 0
        move.w  #8,-2(a0)               ; SRC_YINC = 8
        move.w  #1,18(a0)               ; XCOUNT = 1 (single 16px column!)
        move.w  #RING_STRIDE,12(a0)     ; DST_YINC = 168
        move.b  d1,25(a0)               ; SKEW = skew (FXSR=0, NFSR=0)
        bra.s   .c3b_planes

.c3b_s8:
        ; --- Path C: 2-column skewed sprite (8w save + XCOUNT=2 NFSR) ---
        move.w  #(RING_STRIDE-14),-2(a0)
        move.w  #8,18(a0)
        move.b  d7,24(a0)
        lsr.w   d1,d0
        move.w  d0,4(a0)
        not.w   d0
        move.w  d0,8(a0)
        clr.w   -4(a0)
        move.w  #8,-2(a0)
        move.w  #2,18(a0)
        move.w  #8,10(a0)
        move.w  #(RING_STRIDE-8),12(a0)
        ori.b   #$40,d1
        move.b  d1,25(a0)

.c3b_planes:
        move.w  #$0204,22(a0)           ; AND ~MASK on P0, P1, P2
        move.l  a3,(a0)
        move.l  a4,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        move.l  a3,(a0)
        lea     2(a4),a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        move.l  a3,(a0)
        addq.l  #2,a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        move.w  #$0207,22(a0)           ; OR MASK->P3, then ONLY non-empty P0/P1/P2!
        move.l  a3,(a0)
        addq.l  #2,a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        btst    #0,d2
        beq.s   .c3b_np0
        move.l  a1,(a0)
        move.l  a4,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
.c3b_np0:
        btst    #1,d2
        beq.s   .c3b_np1
        lea     2(a1),a2
        move.l  a2,(a0)
        lea     2(a4),a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
.c3b_np1:
        btst    #2,d2
        beq.s   .c3b_nx
        lea     4(a1),a2
        move.l  a2,(a0)
        lea     4(a4),a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
.c3b_nx:
        lea     16(a6),a6
        lea     256(a5),a5
        dbra    d6,.c3_bsp
.bds_fin:
        movem.l (sp)+,d0-d7/a0-a6
.bds_ret:
        rts

; ---------------------------------------------------------------------------
; Ring Clear & Pre-Baked 32-Bit Tile Strip Blits (Direct Supervisor Routines!)
; ---------------------------------------------------------------------------
ste_clr_rings:
        moveq   #-1,d0
        move.l  d0,BLT_ENDMASK1.w
        move.w  d0,BLT_ENDMASK3.w
        move.w  #2,BLT_DST_XINC.w
        move.w  #2,BLT_DST_YINC.w
        clr.w   BLT_HOP.w
        clr.b   BLT_SKEW.w
        move.w  #84,BLT_XCOUNT.w
        lea     DB_A(pc),a0
        moveq   #BUF_COUNT-1,d0
.c4_blp:
        move.l  (a0),BLT_DST_ADDR.w
        move.w  #(2*RING_H+3),BLT_YCOUNT.w
        move.b  #$80,BLT_LINE.w
.c4_wt: btst    #7,BLT_LINE.w
        bne.s   .c4_wt
        lea     DB_SIZE(a0),a0
        dbra    d0,.c4_blp
        rts

cmd4_clr:
        movem.l d0/a0,-(sp)
        bsr.s   ste_clr_rings
        movem.l (sp)+,d0/a0
        rte

c89_setup:
        lea     BLT_SRC_ADDR.w,a4
        move.w  #2,-4(a4)               ; SRC_XINC = 2
        move.w  #2,-2(a4)               ; SRC_YINC = 2
        move.w  #2,10(a4)               ; DST_XINC = 2
        move.w  #(RING_STRIDE-4),12(a4) ; DST_YINC = 164
        moveq   #-1,d0
        move.l  d0,4(a4)                ; ENDMASK1/2 = $ffffffff
        move.w  d0,8(a4)                ; ENDMASK3 = $ffff
        move.w  #3,18(a4)               ; XCOUNT = 3 (3bpp tile, P3 already 0)
        move.w  #$0203,22(a4)
        clr.b   25(a4)
        move.w  d2,d0
        mulu.w  #80,d0
        add.w   d1,d0
        ifd COMPACT
        lea     STE_PIT_MAP.l,a2
        else
        lsl.l   #2,d0
        lea     STE_MAP32.l,a2
        endif
        adda.l  d0,a2                   ; a2 = &STE_MAP32[(ty*80 + tx)]!
        moveq   #0,d0
        move.w  d2,d0
        divu.w  #RING_ROWS,d0
        swap    d0
        move.w  d0,d6
        lsl.w   #4,d0
        add.w   d0,d0
        lea     STE_Y168_TBL.l,a1
        move.w  0(a1,d0.w),d0
        andi.l  #$ffff,d0
        move.w  d1,d3
        lsl.w   #3,d3
        ext.l   d3
        move.l  a0,d5
        add.l   d3,d5                   ; d5 = DB_RING + tx*8 (for cmd 9)
        add.l   d3,d0
        movea.l a0,a3
        adda.l  d0,a3
        rts

cmd8_blit_row:
        movem.l d3-d7/a1-a4,-(sp)
        bsr.s   c89_setup
        moveq   #21,d7
        moveq   #80,d0
        sub.w   d1,d0
        ble.s   .c8_done
        cmp.w   d7,d0
        bge.s   .c8_cnt
        move.w  d0,d7
.c8_cnt:
        move.w  d7,d6                   ; n_tiles (1..21)
        move.l  a3,d5                   ; row strip start
        subq.w  #1,d7
        moveq   #16,d4
        moveq   #-$40,d3
.c8_blp:
        ifd COMPACT
        moveq   #0,d0
        move.b  (a2)+,d0
        mulu.w  #96,d0
        addi.l  #STE_PIT_TILES,d0
        move.l  d0,(a4)
        else
        move.l  (a2)+,(a4)
        endif
        move.l  a3,14(a4)
        move.w  d4,20(a4)
        move.b  d3,24(a4)
        addq.l  #8,a3
        dbra    d7,.c8_blp
        ; Mirror entire 16-scanline strip using shared bus mode
        move.w  d6,d0
        lsl.w   #3,d0
        move.w  #170,d4
        sub.w   d0,d4                   ; 170 - n_tiles*8
        move.w  d4,-2(a4)
        move.w  d4,12(a4)
        lsl.w   #2,d6
        move.w  d6,18(a4)
        move.l  d5,(a4)
        addi.l  #RING_BYTES,d5
        move.l  d5,14(a4)
        move.w  #16,20(a4)
        move.b  #$80,24(a4)
.c8_wt: btst    #7,24(a4)
        bne.s   .c8_wt
.c8_done:
        movem.l (sp)+,d3-d7/a1-a4
        rts

cmd9_blit_col:
        movem.l d3-d7/a1-a4,-(sp)
        bsr.w   c89_setup
        moveq   #RING_ROWS,d7
        moveq   #96,d0
        sub.w   d2,d0
        ble.s   .c9_done
        cmp.w   d7,d0
        bge.s   .c9_cnt
        move.w  d0,d7
.c9_cnt:
        subq.w  #1,d7
        moveq   #16,d4
        moveq   #-$40,d3
.c9_blp:
        ifd COMPACT
        moveq   #0,d0
        move.b  (a2),d0
        mulu.w  #96,d0
        addi.l  #STE_PIT_TILES,d0
        move.l  d0,(a4)
        adda.w  #80,a2
        else
        move.l  (a2),(a4)
        adda.w  #320,a2
        endif
        move.l  a3,14(a4)
        move.w  d4,20(a4)
        move.b  d3,24(a4)
        addq.w  #1,d6
        cmpi.w  #RING_ROWS,d6
        blt.s   .c9_bst
        moveq   #0,d6
        suba.l  #(RING_BYTES-16*RING_STRIDE),a3
        bra.s   .c9_bnx
.c9_bst:
        adda.w  #(16*RING_STRIDE),a3
.c9_bnx:
        dbra    d7,.c9_blp
        move.w  #(RING_STRIDE-4),-2(a4)
        move.l  d5,(a4)
        addi.l  #RING_BYTES,d5
        move.l  d5,14(a4)
        move.w  #RING_H,20(a4)
        move.b  #$80,24(a4)
.c9_wt: btst    #7,24(a4)
        bne.s   .c9_wt
.c9_done:
        movem.l (sp)+,d3-d7/a1-a4
        rts

; ---------------------------------------------------------------------------
; ste_after_kit_load ($01afe6): Load AMIGAPx.BIN on demand -> STE_PIT_PAL & prebake
; ---------------------------------------------------------------------------
ste_after_kit_load:
        move.w  #-1,ste_poll_gemdos
        ; Force shared sprite palette (preserve Team A primary on index 12!)
        move.w  #BKO_SKIN_STE,-$4f0c(a4) ; 8: warm skin / gold visor
        move.w  #BKO_SKIN_STE,-$4f1c(a4)
        move.w  #$0000,-$4f0a(a4)        ; 9: black
        move.w  #$0000,-$4f1a(a4)
        move.w  #$0446,-$4f08(a4)        ; 10: crisp steel armor / Team B score
        move.w  #$0446,-$4f18(a4)
        move.w  #$0777,-$4f06(a4)        ; 11: bright chrome white
        move.w  #$0777,-$4f16(a4)
        move.w  BKO_SB2_PAL13(pc),-$4f02(a4) ; 13: primary SB2 team armor color
        move.w  BKO_SB2_PAL13(pc),-$4f12(a4)
        cmpi.w  #3,BKO_MATCH_MODE
        bne.s   .akl_p12ok
        move.w  BKO_SB2_PAL12(pc),-$4f04(a4) ; 12: rival SB2 team armor color (Mode 3)
        move.w  BKO_SB2_PAL12(pc),-$4f14(a4)
.akl_p12ok:
        move.w  #$0556,-$4f00(a4)        ; 14: mid chrome / steel
        move.w  #$0556,-$4f10(a4)
        move.w  #$0111,-$4efe(a4)        ; 15: dark charcoal shadow
        move.w  #$0111,-$4f0e(a4)
        movem.l d0-d7/a0-a6,-(sp)
        move.w  -$4eee(a4),d6           ; pitch condition (0=Nor, 1=Wet, 2=Sog, 3=Art)
        andi.w  #3,d6
        cmp.w   STE_LOADED_PITCH(pc),d6
        beq.s   .akl_prebake
        move.w  d6,d0
        addi.b  #'0',d0
        lea     str_amigapit(pc),a0
        move.b  d0,6(a0)                ; "SKOPITx.STE" (HAGA HD reader via $68c8!)
        bsr.s   .akl_load
        cmpi.l  #64544,d0
        bne.s   .akl_done
        ; Copy 32B dual palettes (16B Sensi North + 16B KO2 South) -> STE_PIT_PAL ($0bf000)
        lea     SKO_PIT_BUF.l,a0
        lea     STE_PIT_PAL.l,a1
        moveq   #7,d0
.akl_cp:move.l  (a0)+,(a1)+
        dbra    d0,.akl_cp
        move.w  d6,STE_LOADED_PITCH
.akl_prebake:
        move.l  #64544,d0
        bsr.w   ste_load_pitch
.akl_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

.akl_load:
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .akl_err
        move.w  d0,d4
        pea     SKO_PIT_BUF.l
        pea     64544
        move.w  d4,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d3
        move.w  d4,-(sp)
        move.w  #$3e,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        move.l  d3,d0
        rts
.akl_err:
        moveq   #-1,d0
        rts

STE_LOADED_PITCH: dc.w  -1
str_amigapit:     dc.b  "BKOPIT0.STE",0
                  even

; ---------------------------------------------------------------------------
; ste_title_credit ($0101d6): Displaced Mfree + discreet title-screen credit
; ---------------------------------------------------------------------------
ste_title_credit:
        move.l  -$4ca8(a4),-(sp)
        jsr     -$7ed2(a4)              ; Mfree temp PC1 buffer
        addq.l  #4,sp
        movem.l d0-d7/a0-a5,-(sp)
        move.w  #2,-(sp)                ; XBIOS Physbase()
        trap    #14
        addq.l  #2,sp
        movea.l d0,a3
        adda.l  #(2*160+72),a3          ; y=2, x=144 (42*4=168px -> ends at x=312 < 320)
        lea     str_credit(pc),a0
        moveq   #0,d6                   ; pixel x offset within current 16px word (0,4,8,12)
.tc_ch:
        moveq   #0,d0
        move.b  (a0)+,d0
        beq.s   .tc_done
        bsr.s   .tc_find
        movea.l a3,a1
        moveq   #5,d4                   ; 6 rows
.tc_row:
        move.b  (a2)+,d1
        lsl.w   #8,d1
        lsr.w   d6,d1                   ; shift 4-bit glyph into word position
        move.w  d1,d2
        lsr.w   #1,d2                   ; 1px right shadow
        move.w  d2,d3
        not.w   d3
        and.w   d3,160(a1)
        and.w   d3,162(a1)
        and.w   d3,164(a1)
        and.w   d3,166(a1)
        or.w    d1,(a1)
        or.w    d1,2(a1)
        or.w    d1,4(a1)
        or.w    d1,6(a1)
        adda.w  #160,a1
        dbra    d4,.tc_row
        addq.w  #4,d6
        cmpi.w  #16,d6
        blt.s   .tc_ch
        moveq   #0,d6
        addq.l  #8,a3
        bra.s   .tc_ch
.tc_done:
        movem.l (sp)+,d0-d7/a0-a5
        rts

.tc_find:
        lea     tc_font(pc),a2
.tf_lp: move.b  (a2)+,d1
        beq.s   .tf_sp
        cmp.b   d0,d1
        beq.s   .tf_ok
        addq.l  #6,a2
        bra.s   .tf_lp
.tf_sp: lea     tc_font+1(pc),a2
.tf_ok: rts

str_credit:
        dc.b    "brutal kick off - enhanced by dad_prg v1.0",0
        even

; Tiny 3x6 glyphs in high nibble (bits 7..4)
tc_font:
        dc.b    ' ',$00,$00,$00,$00,$00,$00
        dc.b    '-',$00,$00,$00,$e0,$00,$00
        dc.b    't',$40,$e0,$40,$40,$40,$20
        dc.b    'u',$00,$00,$a0,$a0,$a0,$60
        dc.b    's',$00,$60,$80,$40,$20,$c0
        dc.b    'i',$40,$00,$40,$40,$40,$40
        dc.b    'l',$80,$80,$80,$80,$80,$60
        dc.b    'k',$80,$a0,$c0,$a0,$a0,$a0
        dc.b    'o',$00,$60,$a0,$a0,$a0,$60
        dc.b    'f',$40,$a0,$80,$e0,$80,$80
        dc.b    'e',$00,$60,$90,$e0,$80,$60
        dc.b    'n',$00,$00,$c0,$a0,$a0,$a0
        dc.b    'h',$80,$80,$e0,$a0,$a0,$a0
        dc.b    'a',$00,$00,$60,$a0,$e0,$a0
        dc.b    'c',$00,$00,$60,$80,$80,$60
        dc.b    'd',$20,$20,$60,$a0,$a0,$60
        dc.b    'b',$80,$80,$c0,$a0,$a0,$c0
        dc.b    'y',$00,$a0,$a0,$60,$20,$40
        dc.b    '_',$00,$00,$00,$00,$00,$e0
        dc.b    'p',$00,$c0,$a0,$c0,$80,$80
        dc.b    'r',$00,$00,$60,$80,$80,$80
        dc.b    'g',$00,$60,$a0,$60,$20,$40
        dc.b    'v',$00,$00,$a0,$a0,$a0,$40
        dc.b    '1',$40,$c0,$40,$40,$40,$e0
        dc.b    '2',$40,$a0,$20,$40,$80,$e0
        dc.b    '3',$e0,$20,$60,$20,$20,$e0
        dc.b    '4',$a0,$a0,$e0,$20,$20,$20
        dc.b    '5',$e0,$80,$e0,$20,$20,$e0
        dc.b    '6',$60,$80,$e0,$a0,$a0,$60
        dc.b    '7',$e0,$20,$40,$40,$80,$80
        dc.b    '8',$e0,$a0,$e0,$a0,$a0,$e0
        dc.b    '9',$e0,$a0,$e0,$20,$20,$e0
        dc.b    '.',$00,$00,$00,$00,$00,$40
        dc.b    '0',$40,$a0,$a0,$a0,$a0,$40
        dc.b    0
        even

; ---------------------------------------------------------------------------
; sko_tb_split: Timer B HBL raster split right on the halfway line (Y=696)!
; Swaps pitch palette 0..7 from Sensible North -> Kick Off 2 South.
; Colors 8..15 (sprites, including index 8 warm skin) are NEVER touched!
; ---------------------------------------------------------------------------
sko_tb_split:
        clr.b   $fffffa1b.w
        movem.l a0-a1,-(sp)
        lea     STE_PIT_PAL_K.l,a0
        lea     $ffff8240.w,a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        movem.l (sp)+,a0-a1
        bclr    #0,$fffffa0f.w
        rte

        include "bko_bridge.s"

; ---------------------------------------------------------------------------
; K2LA 4 KiB KRD-cache reader hook (identical to verified ko2_ste.s compact_read!)
; ---------------------------------------------------------------------------
bko_compact_read:
        movea.l 8(a0),a4
        move.l  4(a0),d1
        add.l   $6c64.w,d4
        sub.l   $6c64.w,d3
        cmp.l   d1,d3
        bcc.s   .cr_ok
        move.l  d3,d1
.cr_ok: jmp     $6b9a.w

; ---------------------------------------------------------------------------
; Native 32x32 STE Blitter Sprite Pipeline (plane-grouped BKOSPR32.SPR!)
; Row layout: [MASK_L, MASK_R, P0_L, P0_R, P1_L, P1_R, P2_L, P2_R] (16 bytes/row)
; ---------------------------------------------------------------------------
BKO_S32_SCNT_OFF equ    DB_HUD_H2       ; unused word offset 62 in DB_A/B/C!

bko_sav32_tbl:
        dc.l    BKO_SAV32_A, BKO_SAV32_B, BKO_SAV32_C
bko_stk32_tbl:
        dc.l    BKO_STK32_A, BKO_STK32_B, BKO_STK32_C

bko_bk_erase_spr32:
        move.w  BKO_S32_SCNT_OFF(a6),d1
        beq.w   .e32_ret
        clr.w   BKO_S32_SCNT_OFF(a6)
        movem.l d0-d3/a0-a2,-(sp)
        move.w  STE_BK_IDX(pc),d0
        lsl.w   #2,d0
        lea     bko_stk32_tbl(pc),a0
        movea.l 0(a0,d0.w),a0
        lea     bko_sav32_tbl(pc),a1
        movea.l 0(a1,d0.w),a1
        move.w  d1,d0
        lsl.w   #4,d0                   ; * 16B stack record
        adda.w  d0,a0
        move.w  d1,d0
        mulu.w  #768,d0                 ; * 768B save-under slot
        adda.l  d0,a1
        lea     BLT_SRC_ADDR.w,a2
        move.w  #2,-4(a2)               ; SRC_XINC = 2
        move.w  #2,-2(a2)               ; SRC_YINC = 2
        move.w  #2,10(a2)               ; DST_XINC = 2
        moveq   #-1,d0
        move.l  d0,4(a2)                ; ENDMASK1/2 = $ffffffff
        move.w  d0,8(a2)                ; ENDMASK3 = $ffff
        move.w  #$0203,22(a2)           ; COPY
        clr.b   25(a2)                  ; SKEW = 0
        moveq   #-$40,d2                ; $c0 HOG
        subq.w  #1,d1
.e32_lp:
        lea     -16(a0),a0
        lea     -768(a1),a1
        moveq   #0,d0
        move.b  8(a0),d0                ; h (1..32)
        beq.s   .e32_nx
        tst.b   9(a0)                   ; is_2col (1 = 8w, 0 = 12w)
        beq.s   .e32_w12
        move.w  #(RING_STRIDE-14),12(a2)
        move.w  #8,18(a2)
        bra.s   .e32_go
.e32_w12:
        move.w  #(RING_STRIDE-22),12(a2)
        move.w  #12,18(a2)
.e32_go:
        move.l  a1,(a2)
        move.l  (a0),14(a2)
        move.w  d0,20(a2)
        move.b  d2,24(a2)
.e32_nx:
        dbra    d1,.e32_lp
        movem.l (sp)+,d0-d3/a0-a2
.e32_ret:
        rts

bko_bk_draw_spr32:
        move.w  BKO_SPR32_CNT(pc),d0
        beq.w   .d32_ret
        movem.l d0-d7/a0-a6,-(sp)
        move.w  STE_BK_IDX(pc),d1
        lsl.w   #2,d1
        lea     bko_stk32_tbl(pc),a3
        movea.l 0(a3,d1.w),a3           ; restore stack cursor
        lea     bko_sav32_tbl(pc),a5
        move.l  0(a5,d1.w),-(sp)        ; save base -> +0(sp)
        lea     BKO_SPR32_LIST.l,a5     ; source request list [slot.w, map_x.w, map_y.w, flags.w]
        lea     STE_Y168_TBL.l,a4
        move.w  d0,d7
        subq.w  #1,d7
        moveq   #0,d6                   ; drawn count (0..16)
.d32_prep:
        move.w  (a5),d0                 ; slot idx (0..146)
        cmpi.w  #147,d0
        bcc.w   .d32_pnx
        lsl.w   #3,d0
        lea     BKO_SPR32_BASE.l,a2
        adda.w  d0,a2                   ; header: +0 y_skip, +2 trimmed_h, +4 flags, +6 max_2col_skew
        move.w  2(a2),d3                ; trimmed_h
        beq.w   .d32_pnx
        move.w  4(a5),d1                ; map_y (top-left of 32x32 box)
        sub.w   STE_CUR_WY(pc),d1       ; scr_y
        add.w   (a2),d1                 ; + y_skip
        cmpi.w  #PITCH_VIS_H,d1
        bge.w   .d32_pnx
        moveq   #0,d4                   ; top-clip byte offset (16B per row!)
        tst.w   d1
        bge.s   .d32_ytop
        add.w   d1,d3
        ble.w   .d32_pnx
        move.w  d1,d4
        neg.w   d4
        add.w   (a2),d4                 ; src_row = y_skip + (-scr_y)
        lsl.w   #4,d4                   ; * 16 bytes/row
        moveq   #0,d1
        bra.s   .d32_ybot
.d32_ytop:
        move.w  (a2),d4
        lsl.w   #4,d4                   ; src_row = y_skip * 16 bytes/row
.d32_ybot:
        move.w  #PITCH_VIS_H,d0
        sub.w   d1,d0
        cmp.w   d3,d0
        bge.s   .d32_hok
        move.w  d0,d3
.d32_hok:
        move.w  2(a5),d0                ; map_x (top-left of 32x32 box)
        move.w  d0,d2
        andi.w  #15,d2                  ; skew (0..15)
        lsr.w   #4,d0                   ; world_col (0..79)
        sub.w   DB_TX(a6),d0            ; rel_col
        blt.s   .d32_pnx
        moveq   #0,d5                   ; is_2col (1 = 2 cols / 8w, 0 = 3 cols / 12w)
        cmp.w   6(a2),d2
        bhi.s   .d32_chk19
        moveq   #1,d5
.d32_chk19:
        cmpi.w  #19,d0
        bgt.s   .d32_pnx
        bne.s   .d32_xok
        tst.w   d5                      ; rel_col==19 safe only for 2-col (cols 19..20)
        beq.s   .d32_pnx
.d32_xok:
        lsl.w   #3,d0                   ; rel_col * 8
        add.w   d1,d1
        add.w   0(a4,d1.w),d0           ; + scr_y * 168
        moveq   #0,d1
        move.w  d0,d1
        movea.l DB_START(a6),a0
        adda.l  d1,a0                   ; dst_top
        ; body ptr = BKO_SPR32_BODY + slot*512 + top_off
        moveq   #0,d0
        move.w  (a5),d0
        moveq   #9,d1
        lsl.l   d1,d0
        addi.l  #BKO_SPR32_BODY,d0
        add.l   d4,d0
        ; Push 16B stack record: [+0 dst.l, +4 body_row0.l, +8 h.b, +9 is_2col.b, +10 skew.w, +12 flags.w, +14 pad.w]
        move.l  a0,(a3)+
        move.l  d0,(a3)+
        move.b  d3,(a3)+
        move.b  d5,(a3)+
        move.w  d2,(a3)+
        move.w  4(a2),(a3)+
        move.w  6(a5),(a3)+             ; +14: flags (1 = remap armor color 13 -> 12!)
        addq.w  #1,d6
        cmpi.w  #16,d6
        bcc.s   .d32_go
.d32_pnx:
        addq.l  #8,a5
        dbra    d7,.d32_prep
.d32_go:
        movea.l (sp)+,a5                ; BKO_SAV32 base
        move.w  d6,BKO_S32_SCNT_OFF(a6)
        beq.w   .d32_fin

        move.w  STE_BK_IDX(pc),d0
        lsl.w   #2,d0
        lea     bko_stk32_tbl(pc),a6
        movea.l 0(a6,d0.w),a6           ; stk cursor
        lea     BLT_SRC_ADDR.w,a0
        move.w  #-1,6(a0)               ; ENDMASK2 = $ffff
        moveq   #-$40,d7                ; $c0 HOG
        subq.w  #1,d6
.d32_blp:
        movea.l (a6),a4                 ; dst_top
        movea.l 4(a6),a1                ; MASK_L[row0] (P0=+4, P1=+8, P2=+12, stride 16B!)
        moveq   #0,d4
        move.b  8(a6),d4                ; h (1..32)
        move.w  12(a6),d2               ; plane_flags

        ; 1. Save-under copy
        moveq   #-1,d0
        move.w  d0,4(a0)
        move.w  d0,8(a0)
        clr.b   25(a0)
        move.w  #2,-4(a0)
        move.w  #2,10(a0)
        move.w  #2,12(a0)
        move.w  #$0203,22(a0)
        move.l  a4,(a0)
        move.l  a5,14(a0)
        move.w  d4,20(a0)
        move.w  10(a6),d1               ; skew (0..15)
        bne.s   .d32_sk
        ; --- Path A: skew == 0 (8w save, XCOUNT=2, SRC_YINC=14, DST_YINC=160) ---
        move.w  #(RING_STRIDE-14),-2(a0)
        move.w  #8,18(a0)
        move.b  d7,24(a0)
        move.w  #14,-2(a0)
        move.w  #2,18(a0)
        move.w  #8,10(a0)
        move.w  #(RING_STRIDE-8),12(a0)
        bra.s   .d32_pl
.d32_sk:
        tst.b   9(a6)                   ; is_2col?
        beq.s   .d32_3c
        ; --- Path B: 0 < skew <= max_2col_skew (8w save, XCOUNT=2, NO NFSR, ENDMASK1=$ffff>>skew) ---
        move.w  #(RING_STRIDE-14),-2(a0)
        move.w  #8,18(a0)
        move.b  d7,24(a0)
        lsr.w   d1,d0
        move.w  d0,4(a0)
        move.w  #14,-2(a0)
        move.w  #2,18(a0)
        move.w  #8,10(a0)
        move.w  #(RING_STRIDE-8),12(a0)
        move.b  d1,25(a0)
        bra.s   .d32_pl
.d32_3c:
        ; --- Path C: 3-col skewed (12w save, XCOUNT=3, NFSR=1 -> reads 2 src words, SRC_YINC=14!) ---
        move.w  #(RING_STRIDE-22),-2(a0)
        move.w  #12,18(a0)
        move.b  d7,24(a0)
        lsr.w   d1,d0
        move.w  d0,4(a0)                ; ENDMASK1 = $ffff >> skew
        not.w   d0
        move.w  d0,8(a0)                ; ENDMASK3 = ~($ffff >> skew)
        move.w  #14,-2(a0)              ; 2 words read (4B) - 2 = +2, +14 = +16B next row!
        move.w  #3,18(a0)               ; XCOUNT = 3
        move.w  #8,10(a0)               ; DST_XINC = 8
        move.w  #(RING_STRIDE-16),12(a0); 2*8 + 152 = 168
        ori.b   #$40,d1                 ; NFSR | skew
        move.b  d1,25(a0)

.d32_pl:
        ; AND ~MASK on P0 (+0), P1 (+2), P2 (+4)
        move.w  #$0204,22(a0)
        move.l  a1,(a0)
        move.l  a4,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        move.l  a1,(a0)
        lea     2(a4),a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        move.l  a1,(a0)
        addq.l  #2,a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        ; OR MASK -> P3 (+6)
        move.w  #$0207,22(a0)
        move.l  a1,(a0)
        addq.l  #2,a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        ; OR P0/P1/P2 (skipping empty planes!)
        btst    #0,d2
        beq.w   .d32_np0
        tst.w   14(a6)                  ; rival SB2 cyborg (remap color 13 -> 12)?
        beq.w   .d32_p0_nrm
        tst.w   STE_4MB_RAM
        beq.s   .d32_rm_cpu
        ; 4 MB+ fast path: pre-baked rival Plane-0 sheet at BKO_SPR32_RIV_P0 ($1b0000)
        move.l  a1,d0
        subi.l  #BKO_SPR32_BODY,d0
        lsr.l   #2,d0
        addi.l  #BKO_SPR32_RIV_P0,d0
        move.w  #2,-2(a0)               ; SRC_YINC = 2 (4B/row packed sheet!)
        move.l  d0,(a0)
        move.l  a4,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        move.w  #14,-2(a0)              ; restore SRC_YINC = 14
        bra.s   .d32_np0
.d32_rm_cpu:
        ; Build 128B Plane-0 scratch buffer: p0' = p0 & ~(p2 & ~p1 & p0)
        movem.l d0-d3/a2-a3,-(sp)
        lea     (a1),a2
        lea     BKO_REM_P0.l,a3
        move.w  d4,d0
        subq.w  #1,d0
.d32_rm:move.l  4(a2),d1                ; P0
        move.l  8(a2),d2                ; P1
        not.l   d2                      ; ~P1
        and.l   12(a2),d2               ; P2 & ~P1
        and.l   d1,d2                   ; P2 & ~P1 & P0 (pixels == index 13!)
        not.l   d2
        and.l   d2,d1                   ; clear P0 where index == 13 -> index 12!
        move.l  d1,(a3)+
        lea     16(a2),a2
        dbra    d0,.d32_rm
        movem.l (sp)+,d0-d3/a2-a3
        move.w  #2,-2(a0)               ; SRC_YINC = 2 (4B/row packed scratch!)
        lea     BKO_REM_P0.l,a2
        move.l  a2,(a0)
        move.l  a4,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
        move.w  #14,-2(a0)              ; restore SRC_YINC = 14
        bra.s   .d32_np0
.d32_p0_nrm:
        lea     4(a1),a2
        move.l  a2,(a0)
        move.l  a4,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
.d32_np0:
        btst    #1,d2
        beq.s   .d32_np1
        lea     8(a1),a2
        move.l  a2,(a0)
        lea     2(a4),a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
.d32_np1:
        btst    #2,d2
        beq.s   .d32_nx
        lea     12(a1),a2
        move.l  a2,(a0)
        lea     4(a4),a2
        move.l  a2,14(a0)
        move.w  d4,20(a0)
        move.b  d7,24(a0)
.d32_nx:
        lea     16(a6),a6
        lea     768(a5),a5
        dbra    d6,.d32_blp
.d32_fin:
        movem.l (sp)+,d0-d7/a0-a6
.d32_ret:
        rts

; ---------------------------------------------------------------------------
; ste_corner_select ($018f70): Modal SELECT CORNER overlay on STE ring buffer
; ---------------------------------------------------------------------------
ste_corner_select:
        movem.l d1-d4/a1-a3,-(sp)
        movea.l -$1318(a4),a1           ; CORNSEL1.IFF
        cmpi.w  #$01c8,-$16d4(a4)
        blt.s   .cs_l
        cmpi.w  #$02b8,-$16d0(a4)
        bgt.s   .cs_got
        movea.l -$1314(a4),a1           ; CORNSEL2.IFF
        bra.s   .cs_got
.cs_l:  cmpi.w  #$02b8,-$16d0(a4)
        blt.s   .cs_got
        movea.l -$1314(a4),a1
.cs_got:
        move.l  a1,STE_CORNER_PTR
        jsr     -$7fce(a4)              ; sync/flush input
        moveq   #-1,d4                  ; previous direction
.cs_lp:
        movea.l $12(a0),a2
        move.w  (a2),d2
        addq.w  #1,d2
        cmp.w   d2,d4
        beq.s   .cs_fire
        move.w  d2,d4
        moveq   #$70,d0
        moveq   #$35,d1
        lsl.w   #2,d2
        lea     -$5306(a4),a3
        add.w   0(a3,d2.w),d0
        add.w   2(a3,d2.w),d1
        move.w  d0,STE_CORNER_CX
        move.w  d1,STE_CORNER_CY
        movem.l d0-d7/a0-a6,-(sp)
        moveq   #0,d0
        trap    #8
        movem.l (sp)+,d0-d7/a0-a6
.cs_fire:
        tst.w   2(a2)
        bpl.s   .cs_lp
        clr.l   STE_CORNER_PTR
        movem.l d0-d7/a0-a6,-(sp)
        moveq   #0,d0
        trap    #8
        movem.l (sp)+,d0-d7/a0-a6
        move.w  (a2),d0
        addq.w  #1,d0
        move.w  d0,-(sp)
        jsr     -$7fd4(a4)
        move.w  (sp)+,d0
        movem.l (sp)+,d1-d4/a1-a3
        rts

; ---------------------------------------------------------------------------
; ste_bk_draw_corner: Draw 96x96 CORNSEL1/2.IFF + cursor #636 onto backbuffer
; ---------------------------------------------------------------------------
ste_bk_draw_corner:
        move.l  STE_CORNER_PTR(pc),d0
        beq.w   .cd_rts
        btst    #0,d0
        bne.w   .cd_rts
        movem.l d0-d7/a0-a5,-(sp)
        move.w  STE_BK_IDX(pc),d0
        move.w  STE_CORNER_DIRTY(pc),d1
        bset    d0,d1
        move.w  d1,STE_CORNER_DIRTY
        movea.l STE_CORNER_PTR(pc),a0   ; CORNSEL1/2.IFF (96 rows x 36B)
        movea.l DB_START(a6),a1
        adda.l  #(52*168+56),a1         ; y=52, x=112
        move.w  STE_BK_HSCR(pc),d7
        bne.s   .cd_sh
        moveq   #95,d6
.cd_ay: moveq   #5,d5
.cd_ax: move.w  (a0),d0
        move.w  12(a0),d1
        move.w  24(a0),d2
        addq.l  #2,a0
        move.w  d0,d3
        or.w    d1,d3
        or.w    d2,d3
        move.w  d0,(a1)+
        move.w  d1,(a1)+
        move.w  d2,(a1)+
        move.w  d3,(a1)+
        dbra    d5,.cd_ax
        lea     24(a0),a0
        lea     120(a1),a1
        dbra    d6,.cd_ay
        bra.w   .cd_spr
.cd_sh:
        moveq   #-1,d0
        lsr.w   d7,d0
        not.w   d0                      ; m_left (high d7 bits set)
        movea.w d0,a4
        moveq   #95,d0
        movea.w d0,a2                   ; row_cnt
.cd_sy:
        moveq   #0,d3                   ; prev0
        moveq   #0,d4                   ; prev1
        moveq   #0,d5                   ; prev2
        moveq   #0,d0
        movea.w d0,a3                   ; col = 0..6
.cd_sx:
        cmpa.w  #6,a3
        beq.s   .cd_s6
        move.w  (a0),d0
        move.w  12(a0),d1
        move.w  24(a0),d2
        addq.l  #2,a0
        bra.s   .cd_sg
.cd_s6:
        moveq   #0,d0
        moveq   #0,d1
        moveq   #0,d2
.cd_sg:
        swap    d3
        move.w  d0,d3
        lsr.l   d7,d3                   ; out0
        swap    d4
        move.w  d1,d4
        lsr.l   d7,d4                   ; out1
        swap    d5
        move.w  d2,d5
        lsr.l   d7,d5                   ; out2
        cmpa.w  #0,a3
        bne.s   .cd_n0
        move.w  a4,d6                   ; m_left
        and.w   d6,(a1)
        or.w    d3,(a1)+
        and.w   d6,(a1)
        or.w    d4,(a1)+
        and.w   d6,(a1)
        or.w    d5,(a1)+
        or.w    d4,d3
        or.w    d5,d3
        and.w   d6,(a1)
        or.w    d3,(a1)+
        bra.s   .cd_snx
.cd_n0:
        cmpa.w  #6,a3
        beq.s   .cd_n6
        move.w  d3,(a1)+
        move.w  d4,(a1)+
        move.w  d5,(a1)+
        or.w    d4,d3
        or.w    d5,d3
        move.w  d3,(a1)+
        bra.s   .cd_snx
.cd_n6:
        move.w  a4,d6
        not.w   d6                      ; m_right
        and.w   d6,(a1)
        or.w    d3,(a1)+
        and.w   d6,(a1)
        or.w    d4,(a1)+
        and.w   d6,(a1)
        or.w    d5,(a1)+
        or.w    d4,d3
        or.w    d5,d3
        and.w   d6,(a1)
        or.w    d3,(a1)+
.cd_snx:
        move.w  d0,d3
        move.w  d1,d4
        move.w  d2,d5
        addq.w  #1,a3
        cmpa.w  #7,a3
        blt.w   .cd_sx
        lea     24(a0),a0
        lea     112(a1),a1
        subq.w  #1,a2
        cmpa.w  #0,a2
        bge.w   .cd_sy
.cd_spr:
        ; Draw cursor sprite #636 at (STE_CORNER_CX + STE_BK_HSCR, STE_CORNER_CY)
        ifd COMPACT
        move.w  #636,d0
        bsr.w   get_sprite
        else
        lea     (STE_SPR_CACHE+636*256).l,a2
        endif
        move.w  2(a2),d6                ; trimmed_h
        beq.w   .cd_out
        move.w  STE_CORNER_CX(pc),d0
        add.w   d7,d0
        move.w  STE_CORNER_CY(pc),d1
        add.w   (a2),d1                 ; + y_skip
        move.w  d0,d7
        andi.w  #15,d7
        lsr.w   #4,d0
        lsl.w   #3,d0
        add.w   d1,d1
        lea     STE_Y168_TBL.l,a3
        add.w   0(a3,d1.w),d0
        movea.l DB_START(a6),a1
        adda.w  d0,a1
        addq.l  #8,a2
        subq.w  #1,d6
.cd_slp:
        move.w  (a2)+,d0
        swap    d0
        clr.w   d0
        lsr.l   d7,d0
        move.w  (a2)+,d1
        swap    d1
        clr.w   d1
        lsr.l   d7,d1
        move.w  (a2)+,d2
        swap    d2
        clr.w   d2
        lsr.l   d7,d2
        addq.l  #2,a2                   ; skip mask word
        tst.w   d7
        beq.s   .cd_s1w
        eor.w   d0,8(a1)
        eor.w   d1,10(a1)
        eor.w   d2,12(a1)
.cd_s1w:
        swap    d0
        swap    d1
        swap    d2
        eor.w   d0,(a1)
        eor.w   d1,2(a1)
        eor.w   d2,4(a1)
        adda.w  #168,a1
        dbra    d6,.cd_slp
.cd_out:
        movem.l (sp)+,d0-d7/a0-a5
.cd_rts:
        rts

; ---------------------------------------------------------------------------
; 4 MB+ Pre-Baked Mode 3 Rival Plane-0 Sheet (147 x 32 x 4B = 18,816B @ $1b0000)
;   p0' = p0 & ~(p2 & ~p1 & p0)  (remaps armor color index 13 -> 12 once at boot!)
; ---------------------------------------------------------------------------
bko_prebake_riv32_p0:
        movem.l d0-d2/a0-a1,-(sp)
        lea     BKO_SPR32_BODY.l,a0
        lea     BKO_SPR32_RIV_P0.l,a1
        move.w  #(147*32-1),d0
.pb_lp: move.l  4(a0),d1                ; P0
        move.l  8(a0),d2                ; P1
        not.l   d2                      ; ~P1
        and.l   12(a0),d2               ; P2 & ~P1
        and.l   d1,d2                   ; P2 & ~P1 & P0 (index == 13)
        not.l   d2
        and.l   d2,d1                   ; clear P0 bit -> index 12!
        move.l  d1,(a1)+
        lea     16(a0),a0
        dbra    d0,.pb_lp
        movem.l (sp)+,d0-d2/a0-a1
        rts

; ---------------------------------------------------------------------------
; STE Enhanced Joystick Ports / Atari Jaguar Joypads (Port A->Joy1, Port B->Joy2)
;   Word/long accesses ONLY on $ffff9200/$ffff9202 (byte reads fault on STE!).
;   Merges non-destructively with KO2 DB9/keyboard structs ($0276ba / $0276b2).
; ---------------------------------------------------------------------------
bko_jag_dir_lut:
        dc.b    -1, 0, 4, -1, 6, 7, 5, -1, 2, 1, 3, -1, -1, -1, -1, -1
        even

bko_jag_vbl_poll:
        tst.b   BKO_JAG_OK
        bmi.w   .bj_ret
        beq.w   bko_jag_probe
        movem.l d0-d3/a0-a1,-(sp)
        moveq   #0,d2                   ; Port A: bits 0..3 = UDLR, bit 7 = Fire A/B/C
        moveq   #0,d3                   ; Port B: bits 0..3 = UDLR, bit 7 = Fire A/B/C
        lea     $ffff9200.w,a0          ; word/long ONLY!
        move.l  (a0),d0                 ; hi=$ff9200 (buttons), lo=$ff9202 (dirs, Group 4)
        move.w  d0,d1
        andi.w  #$0f00,d1               ; Port A directions (active-low bits 8..11)
        lsr.w   #8,d1
        not.b   d1
        andi.b  #$0f,d1
        move.b  d1,d2
        move.w  d0,d1
        andi.w  #$f000,d1               ; Port B directions (active-low bits 12..15)
        lsr.w   #8,d1
        lsr.w   #4,d1
        not.b   d1
        andi.b  #$0f,d1
        move.b  d1,d3
        swap    d0                      ; d0.w = $ff9200: bit0=PortA Fire/A, bit2=PortB Fire/A
        btst    #0,d0
        bne.s   .bj_fa
        bset    #7,d2
.bj_fa: btst    #2,d0
        bne.s   .bj_g3
        bset    #7,d3
.bj_g3: move.w  #$ffdd,2(a0)            ; Group 3: JagPad Fire B
        nop
        nop
        nop
        nop
        move.w  (a0),d1
        btst    #1,d1
        bne.s   .bj_fb
        bset    #7,d2
.bj_fb: btst    #3,d1
        bne.s   .bj_g2
        bset    #7,d3
.bj_g2: move.w  #$ffbb,2(a0)            ; Group 2: JagPad Fire C
        nop
        nop
        nop
        nop
        move.w  (a0),d1
        btst    #1,d1
        bne.s   .bj_fc
        bset    #7,d2
.bj_fc: btst    #3,d1
        bne.s   .bj_rg4
        bset    #7,d3
.bj_rg4:move.w  #$ffee,2(a0)            ; restore Group 4 for next VBL
        lea     bko_jag_dir_lut(pc),a1
        ; Merge Port A -> KO2 Joy 1 ($0276ba: dir.w, fire.w)
        move.b  d2,d0
        andi.w  #$0f,d0
        beq.s   .bj_af
        move.b  0(a1,d0.w),d1
        ext.w   d1
        bmi.s   .bj_af
        move.w  d1,$0276ba.l
.bj_af: btst    #7,d2
        beq.s   .bj_pb
        move.w  #$ffff,$0276bc.l
        ; Merge Port B -> KO2 Joy 2 ($0276b2: dir.w, fire.w)
.bj_pb: move.b  d3,d0
        andi.w  #$0f,d0
        beq.s   .bj_bf
        move.b  0(a1,d0.w),d1
        ext.w   d1
        bmi.s   .bj_bf
        move.w  d1,$0276b2.l
.bj_bf: btst    #7,d3
        beq.s   .bj_pop
        move.w  #$ffff,$0276b4.l
.bj_pop:movem.l (sp)+,d0-d3/a0-a1
.bj_ret:rts

bko_jag_probe:
        movem.l d0-d3/a0-a2,-(sp)
        moveq   #-1,d2
        movea.l $8.w,a1
        movea.l sp,a2
        lea     .bjp_berr(pc),a0
        move.l  a0,$8.w
        moveq   #0,d3                   ; stage 0: SCU must fault (absent on ST/STE/Falcon)
        tst.b   $ffff8e01.w
        bra.s   .bjp_done               ; Mega STE / TT answered -> disable
.bjp_berr:
        movea.l a2,sp
        tst.w   d3
        bne.s   .bjp_done               ; stage 1 faulted -> plain ST -> disable
        moveq   #1,d3
        move.w  #$ffff,$ffff9202.w      ; deselect all groups
        move.w  $ffff9202.w,d0
        move.w  $ffff9200.w,d1
        andi.w  #$ff00,d0               ; idle sanity: all direction lines high
        cmpi.w  #$ff00,d0
        bne.s   .bjp_done
        andi.w  #$000f,d1               ; idle sanity: all button lines high
        cmpi.w  #$000f,d1
        bne.s   .bjp_done
        moveq   #1,d2
        move.w  #$ffee,$ffff9202.w      ; pre-select Group 4 for next VBL
.bjp_done:
        move.l  a1,$8.w
        move.b  d2,BKO_JAG_OK
        movem.l (sp)+,d0-d3/a0-a2
        rts


        ifd COMPACT
; K2LA's direct KRD path assumes a single read per member. Honour Fseek and
; split Freads just like its cached path ($6a5c), including the EOF clamp.
compact_read:
        movea.l 8(a0),a4
        move.l  4(a0),d1
        add.l   $6c64.w,d4
        sub.l   $6c64.w,d3
        cmp.l   d1,d3
        bcc.s   .size_ok
        move.l  d3,d1
.size_ok:
        jmp     $6b9a.w
        endif
