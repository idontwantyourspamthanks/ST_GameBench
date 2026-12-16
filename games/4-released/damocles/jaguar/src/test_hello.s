; ===========================================================================
; test_hello.s — Minimal 68000 + Tom GPU p2c + OP 8bpp CLUT test (.cof)
; ===========================================================================

    .include "jaguar.inc"

P2C_PARAMS  .equ    $180000
ST_SCREEN   .equ    $068000
CHUNKY_FB   .equ    $100000

    .text
    .globl  _start

_start:
    move.w  #$2700, sr
    move.l  #$70007, G_END          ; Big-endian GPU & DSP
    move.l  #$70007, D_END
    move.w  #$FFFF, VI              ; Disable VI during setup
    move.l  #INITSTACK, a7

    ; Copy tom_p2c.bin to Tom GPU SRAM ($F03000)
    lea     tom_p2c_data, a0
    lea     G_RAM, a1
    move.w  #(tom_p2c_end-tom_p2c_data)/4-1, d0
.cpy_gpu:
    move.l  (a0)+, (a1)+
    dbra    d0, .cpy_gpu

    ; Fill synthetic ST 4-bitplane screen ($068000, 200 lines * 20 groups)
    ; Each 16-pixel group i (0..19) gets color (i & 15) across all 16 pixels
    lea     ST_SCREEN, a0
    move.w  #200-1, d7
.fill_y:
    moveq   #0, d6
.fill_x:
    move.w  d6, d0
    andi.w  #$0f, d0
    btst    #0, d0
    sne     d1
    ext.w   d1
    move.w  d1, (a0)+               ; plane 0
    btst    #1, d0
    sne     d1
    ext.w   d1
    move.w  d1, (a0)+               ; plane 1
    btst    #2, d0
    sne     d1
    ext.w   d1
    move.w  d1, (a0)+               ; plane 2
    btst    #3, d0
    sne     d1
    ext.w   d1
    move.w  d1, (a0)+               ; plane 3
    addq.w  #1, d6
    cmpi.w  #20, d6
    blt.s   .fill_x
    dbra    d7, .fill_y

    ; Run Tom GPU p2c
    lea     P2C_PARAMS, a0
    move.l  #ST_SCREEN, (a0)+
    move.l  #CHUNKY_FB, (a0)+
    move.l  #80, (a0)+              ; horizon_y = 80
    clr.l   (a0)                    ; done_flag = 0

    move.l  #G_RAM, G_PC
    move.l  #RISCGO, G_CTRL
.wait_p2c:
    tst.l   P2C_PARAMS+12
    beq.s   .wait_p2c

    ; Populate 4 CLUT banks (64 entries at $F00400, R5 B5 G6)
    lea     CLUT, a0
    ; Bank 0 (0..15): blues
    moveq   #0, d0
.c0:
    move.w  d0, d1
    lsl.w   #7, d1                  ; blue bits 10..6
    or.w    d0, d1                  ; + green
    move.w  d1, (a0)+
    addq.w  #1, d0
    cmpi.w  #16, d0
    blt.s   .c0
    ; Bank 1 (16..31): reds/oranges
    moveq   #0, d0
.c1:
    move.w  d0, d1
    lsl.w   #8, d1
    lsl.w   #4, d1                  ; red bits 15..11
    move.w  d0, d2
    lsl.w   #1, d2
    or.w    d2, d1                  ; + green
    move.w  d1, (a0)+
    addq.w  #1, d0
    cmpi.w  #16, d0
    blt.s   .c1
    ; Bank 2 (32..47): cyans
    moveq   #0, d0
.c2:
    move.w  d0, d1
    lsl.w   #7, d1
    move.w  d0, d2
    lsl.w   #2, d2
    or.w    d2, d1
    move.w  d1, (a0)+
    addq.w  #1, d0
    cmpi.w  #16, d0
    blt.s   .c2
    ; Bank 3 (48..63): greys
    moveq   #0, d0
.c3:
    move.w  d0, d1
    lsl.w   #8, d1
    lsl.w   #4, d1
    move.w  d0, d2
    lsl.w   #7, d2
    or.w    d2, d1
    move.w  d0, d2
    lsl.w   #2, d2
    or.w    d2, d1
    move.w  d1, (a0)+
    addq.w  #1, d0
    cmpi.w  #16, d0
    blt.s   .c3

    ; Initialize Video (NTSC/PAL)
    bsr     InitVideo
    bsr     BuildObjList

    ; Set OLP via GPU
    move.l  #obj_list_buf, d0
    swap    d0
    move.l  d0, olp2set
    move.l  #gSetOLP, G_PC
    move.l  #RISCGO, G_CTRL
.wait_olp:
    move.l  G_CTRL, d0
    andi.l  #1, d0
    bne.s   .wait_olp

    ; Install VI handler at $100 (LEVEL0)
    move.l  #vi_handler, LEVEL0
    move.w  a_vde, d0
    ori.w   #1, d0
    move.w  d0, VI
    move.w  #C_VIDENA, INT1
    move.w  #$06C7, VMODE           ; 320px wide, 16-bit RGB CLUT, VIDEN

    move.w  sr, d0
    andi.w  #$F8FF, d0
    move.w  d0, sr

.idle:
    stop    #$2000
    bra.s   .idle

; ---------------------------------------------------------------------------
; VI Interrupt Handler
; ---------------------------------------------------------------------------
vi_handler:
    movem.l d0-d1/a0-a1, -(sp)
    bsr     BuildObjList
    move.w  #$101, INT1             ; Acknowledge VI
    move.w  #$0, INT2
    movem.l (sp)+, d0-d1/a0-a1
    rte

; ---------------------------------------------------------------------------
; InitVideo — standard NTSC/PAL setup
; ---------------------------------------------------------------------------
InitVideo:
    movem.l d0-d6, -(sp)
    move.w  CONFIG, d0
    andi.w  #VIDTYPE, d0
    beq.s   .pal
    move.w  #NTSC_HMID, d2
    move.w  #NTSC_WIDTH, d0
    move.w  #NTSC_VMID, d6
    move.w  #NTSC_HEIGHT, d4
    bra.s   .calc
.pal:
    move.w  #PAL_HMID, d2
    move.w  #PAL_WIDTH, d0
    move.w  #PAL_VMID, d6
    move.w  #PAL_HEIGHT, d4
.calc:
    move.w  d0, d1
    asr.w   #1, d1
    sub.w   d1, d2
    add.w   #4, d2
    sub.w   #1, d1
    ori.w   #$400, d1
    move.w  d1, HDE
    move.w  d2, HDB1
    move.w  d2, HDB2
    move.w  d6, d5
    sub.w   d4, d5
    move.w  d5, a_vdb
    add.w   d4, d6
    move.w  d6, a_vde
    move.w  a_vdb, VDB
    move.w  #$FFFF, VDE
    move.l  #0, BORD1
    move.w  #$0810, BG
    movem.l (sp)+, d0-d6
    rts

; ---------------------------------------------------------------------------
; BuildObjList — 320x200 8bpp CLUT BITMAP + STOP
; ---------------------------------------------------------------------------
BuildObjList:
    movem.l d0-d4/a0, -(sp)
    lea     obj_list_buf, a0
    ; Phrase 0..1: BITMAP object (16 bytes = 2 phrases)
    ; Link to STOP object at obj_list_buf+16
    move.l  #obj_list_buf+16, d2
    move.l  d2, d3
    lsr.l   #8, d2
    lsr.l   #3, d2                  ; link high (bits 42..32 -> bits 10..0 of long0)
    swap    d3
    clr.w   d3
    lsl.l   #5, d3                  ; link low (bits 31..24 of long1)

    ; Long 0: DATA[63..43] (phrase addr << 11 == byte addr << 8) | LINK[42..32]
    move.l  #CHUNKY_FB, d0
    lsl.l   #8, d0
    andi.l  #$FFFFF800, d0
    or.l    d2, d0
    move.l  d0, (a0)+

    ; Long 1: LINK[31..24] | HEIGHT[23..14] | YPOS[13..3] | TYPE[2..0]=0 (BITMAP)
    move.w  a_vdb, d4
    add.w   #40, d4                 ; center 200 lines in ~240p
    lsl.w   #3, d4
    move.l  #200, d1                ; 200 half-lines? Wait: non-interlaced = 200 lines * 2 = 400 half-lines -> HEIGHT=200
    lsl.l   #8, d1
    lsl.l   #6, d1                  ; bits 23..14
    or.w    d4, d1
    or.l    d3, d1
    move.l  d1, (a0)+

    ; Long 2: FIRSTPIX[54..49]=0 | FLAGS[48..45]=0 | IDX[44..38]=0 | IWIDTH[37..28]=40 | DWIDTH[27..18]=40 | PITCH[17..15]=1 | DEPTH[14..12]=3 (8bpp) | XPOS[11..0]=0
    move.l  #40, d0                 ; IWIDTH = 40 phrases (320 bytes)
    lsr.l   #4, d0                  ; top 6 bits go into long2[5..0]? Wait: IWIDTH is bits 37..28 -> long2[5..0] and long3[31..28]
    ; Easier: build long2 (bits 63..32 of second phrase) and long3 (bits 31..0 of second phrase)
    ; In second phrase:
    ;   IWIDTH = 40 ($28): bits 37..28 -> bits 5..0 of long2 = 40>>4 = 2, bits 31..28 of long3 = (40 & $F) << 28 = $80000000
    ;   DWIDTH = 40 ($28): bits 27..18 of long3 = 40 << 18 = $00A00000
    ;   PITCH  = 1:        bits 17..15 of long3 = 1 << 15 = $00008000
    ;   DEPTH  = 3 (8bpp): bits 14..12 of long3 = 3 << 12 = $00003000
    ;   XPOS   = 0:        bits 11..0  of long3 = 0
    move.l  #(40>>4), (a0)+
    move.l  #((40&$F)<<28)|(40<<18)|(1<<15)|O_DEPTH8|0, (a0)+

    ; STOP object (8 bytes)
    clr.l   (a0)+
    move.l  #STOPOBJ, (a0)+

    movem.l (sp)+, d0-d4/a0
    rts

; ---------------------------------------------------------------------------
; gSetOLP — tiny GPU helper to write OLP
; ---------------------------------------------------------------------------
    .long
    .gpu
gSetOLP:
    movei   #olp2set, r0
    load    (r0), r1
    movei   #OLP, r0
    store   r1, (r0)
    moveq   #0, r0
    movei   #G_CTRL, r1
    store   r0, (r1)
    nop
    nop
    .68000

    .data
    .long
tom_p2c_data:
    .incbin "work/tom_p2c.bin"
tom_p2c_end:

    .bss
    .phrase
obj_list_buf:   .ds.l   8
olp2set:        .ds.l   1
a_vdb:          .ds.w   1
a_vde:          .ds.w   1
