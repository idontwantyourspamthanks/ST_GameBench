; ===========================================================================
; Mercenary Safe High-RAM Loader (MERC1.PRG / SECOND.PRG)
;   Assemble with:
;     vasmm68k_mot -Ftos -m68000 -DGAME_SECOND=0 -o MERC1.PRG merc_loader.s
;     vasmm68k_mot -Ftos -m68000 -DGAME_SECOND=1 -o SECOND.PRG merc_loader.s
;
;   1. Stages all 7 files into a Malloc'd high-RAM buffer (>= $90000) via
;      read-only GEMDOS Fopen/Fread/Fclose while TOS/HDDRIVER is intact.
;   2. Switches to ST-Low (including Falcon VIDEL) cleanly.
;   3. Copies a PC-relative trampoline to stage+$45000, enters Supervisor,
;      sanitizes any resident XBRA vectors / _vblqueue entries in $40000..$8FFFF,
;      copies all payloads to $40000..$8FFFF, sets video/palette, flushes
;      68020/030 caches, and jumps to $80000 (or $40000 if no MERC_ENH.BIN).
; ===========================================================================

    ifnd GAME_SECOND
GAME_SECOND equ 0
    endif

STAGE_SIZE  equ $46000          ; 280 KB staging window
TRAMP_OFF   equ $45000          ; trampoline offset inside staging buffer

    section text

start:
    movea.l 4(sp),a5            ; basepage
    lea     stack_top(pc),sp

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

    ; Probe _VDO cookie via Supexec
    pea     chk_vdo(pc)
    move.w  #38,-(sp)           ; Supexec
    trap    #14
    addq.l  #6,sp
    move.w  d0,vdo_type

    cmpi.w  #3,d0               ; Falcon?
    bne.s   .not_falcon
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
    bra.s   .vid_ok

.not_falcon:
    move.w  #4,-(sp)            ; Getrez
    trap    #14
    addq.l  #2,sp
    tst.w   d0
    beq.s   .vid_ok
    clr.w   -(sp)               ; ST-Low
    move.l  #-1,-(sp)
    move.l  #-1,-(sp)
    move.w  #5,-(sp)            ; Setscreen
    trap    #14
    lea     12(sp),sp
    move.w  #37,-(sp)           ; Vsync
    trap    #14
    addq.l  #2,sp

.vid_ok:
    ; Allocate largest available block and place staging at top of it (>= $90000)
    move.l  #-1,-(sp)
    move.w  #$48,-(sp)          ; Malloc(-1)
    trap    #1
    addq.l  #6,sp
    move.l  d0,d4               ; d4 = avail
    cmpi.l  #STAGE_SIZE,d4
    blo.w   .err_mem

    move.l  d4,-(sp)
    move.w  #$48,-(sp)          ; Malloc(avail)
    trap    #1
    addq.l  #6,sp
    tst.l   d0
    ble.w   .err_mem
    move.l  d0,buf_ptr

    add.l   d4,d0               ; buf + avail
    subi.l  #STAGE_SIZE,d0      ; top - STAGE_SIZE
    andi.l  #$ffffff00,d0       ; 256-byte aligned
    cmpi.l  #$90000,d0          ; must clear $40000..$8FFFF
    blo.w   .err_mem_free
    movea.l d0,a6               ; a6 = stage

    ; Stage all 6 core files into a6 + offset
    lea     fn_0(pc),a0
    movea.l a6,a1               ; stage + $00000
    move.l  #32768,d0
    bsr.w   load_file
    ble.w   .err_io_free

    lea     fn_1(pc),a0
    movea.l a6,a1
    adda.l  #$08000,a1
    move.l  #38912,d0
    bsr.w   load_file
    ble.w   .err_io_free

    lea     fn_2(pc),a0
    movea.l a6,a1
    adda.l  #$11800,a1
    move.l  #20480,d0
    bsr.w   load_file
    ble.w   .err_io_free

    lea     fn_3(pc),a0
    movea.l a6,a1
    adda.l  #$16800,a1
    move.l  #32768,d0
    bsr.w   load_file
    ble.w   .err_io_free

    lea     fn_4(pc),a0
    movea.l a6,a1
    adda.l  #$1e800,a1
    move.l  #8192,d0
    bsr.w   load_file
    ble.w   .err_io_free

    lea     fn_m(pc),a0
    movea.l a6,a1
    adda.l  #$20800,a1
    move.l  #61440,d0
    bsr.w   load_file
    ble.w   .err_io_free

    ; Stage optional MERC_ENH.BIN (fallback to $40000 if missing)
    lea     fn_enh(pc),a0
    movea.l a6,a1
    adda.l  #$2f800,a1
    move.l  #$15800,d0
    bsr.w   load_file
    bgt.s   .enh_ok
    moveq   #0,d0
.enh_ok:
    move.l  d0,d7               ; d7 = enh_len

    ; Disable IKBD mouse reporting cleanly (fix original move.l bug)
    pea     ikbd_mouse_off(pc)
    clr.w   -(sp)               ; 0 = 1 byte
    move.w  #25,-(sp)           ; Ikbdws
    trap    #14
    addq.l  #8,sp

    ; Save Kbdvbase() pointer in d5 before entering Supervisor
    move.w  #34,-(sp)           ; Kbdvbase
    trap    #14
    addq.l  #2,sp
    move.l  d0,d5               ; d5 = kbdvecs (preserved across trap #1)

    ; Copy PC-relative trampoline to stage + TRAMP_OFF
    lea     trampoline_start(pc),a0
    movea.l a6,a1
    adda.l  #TRAMP_OFF,a1
    movea.l a1,a4               ; save trampoline entry address
    move.w  #(trampoline_end-trampoline_start+3)/4-1,d0
.cp_tramp:
    move.l  (a0)+,(a1)+
    dbra    d0,.cp_tramp

    moveq   #0,d6
    move.w  vdo_type(pc),d6     ; d6 = vdo_type (preserved across trap #1)

    clr.l   -(sp)               ; Super(0)
    move.w  #$20,-(sp)
    trap    #1
    addq.l  #6,sp

    jmp     (a4)                ; enter trampoline at stage + TRAMP_OFF

; ---------------------------------------------------------------------------
; Error handlers (TOS still intact)
; ---------------------------------------------------------------------------
.err_io_free:
    pea     msg_io(pc)
    bra.s   .do_err_free
.err_mem_free:
    pea     msg_mem(pc)
.do_err_free:
    move.w  #9,-(sp)            ; Cconws
    trap    #1
    addq.l  #6,sp
    move.l  buf_ptr(pc),-(sp)
    move.w  #$49,-(sp)          ; Mfree
    trap    #1
    addq.l  #6,sp
    bra.s   .wait_exit

.err_mem:
    pea     msg_mem(pc)
    move.w  #9,-(sp)            ; Cconws
    trap    #1
    addq.l  #6,sp
.wait_exit:
    move.w  #7,-(sp)            ; Crawcin
    trap    #1
    addq.l  #2,sp
    move.w  #1,-(sp)            ; Pterm(1)
    trap    #1

; ---------------------------------------------------------------------------
; Helper: load_file(a0=name, a1=dest, d0.l=maxlen) -> d0.l=bytes_read or <=0
; ---------------------------------------------------------------------------
load_file:
    movem.l d3-d4/a2,-(sp)
    move.l  d0,d4               ; maxlen
    movea.l a1,a2               ; dest

    clr.w   -(sp)               ; mode 0 = read-only
    move.l  a0,-(sp)
    move.w  #$3d,-(sp)          ; Fopen
    trap    #1
    addq.l  #8,sp
    tst.w   d0
    bmi.s   .lf_fail
    move.w  d0,d3               ; handle

    move.l  a2,-(sp)
    move.l  d4,-(sp)
    move.w  d3,-(sp)
    move.w  #$3f,-(sp)          ; Fread
    trap    #1
    lea     12(sp),sp
    move.l  d0,d4               ; bytes read

    move.w  d3,-(sp)
    move.w  #$3e,-(sp)          ; Fclose
    trap    #1
    addq.l  #4,sp

    move.l  d4,d0
    bra.s   .lf_done
.lf_fail:
    moveq   #-1,d0
.lf_done:
    movem.l (sp)+,d3-d4/a2
    rts

; ---------------------------------------------------------------------------
; Supexec helper: return _VDO high word in d0.w (0=ST, 1=STE/MSTE, 2=TT, 3=Falc)
; ---------------------------------------------------------------------------
chk_vdo:
    move.l  $5a0.w,d0
    beq.s   .cv_st
    movea.l d0,a0
.cv_lp:
    move.l  (a0)+,d0
    beq.s   .cv_st
    move.l  (a0)+,d1
    cmpi.l  #$5f56444f,d0       ; "_VDO"
    bne.s   .cv_lp
    swap    d1
    move.w  d1,d0
    rts
.cv_st:
    moveq   #0,d0
    rts

; ===========================================================================
; PC-relative Trampoline (copied to stage + TRAMP_OFF >= $D5000)
;   In: a6 = stage, d7.l = enh_len, d6.w = vdo_type, Supervisor mode
; ===========================================================================
    even
trampoline_start:
    ori.w   #$0700,sr
    movea.l #$77000,sp

    ; 1. Sanitize resident vectors / XBRA chains pointing into [$40000, $90000)
    ;    Follows XBRA chains even when the head node is outside [$40000, $90000).
    lea     vec_list_safe0(pc),a2
    moveq   #0,d4
.v0_lp:
    move.w  (a2)+,d2
    beq.s   .v0_done
    movea.w d2,a1
    bsr.w   sanitize_chain
    bra.s   .v0_lp
.v0_done:

    ; xconstat[0..7] ($51e..$53a) and xconin[0..7] ($53e..$55a)
    lea     $051e.w,a2
    moveq   #15,d3
    moveq   #0,d4
.xcon_lp:
    movea.l a2,a1
    bsr.w   sanitize_chain
    addq.l  #4,a2
    dbra    d3,.xcon_lp

    ; Safe-RTS vectors ($400 etv_timer, $5ac bell_hook, $5b0 kcl_hook)
    lea     vec_list_rts(pc),a2
    moveq   #1,d4
.vrts_lp:
    move.w  (a2)+,d2
    beq.s   .vrts_done
    movea.w d2,a1
    bsr.w   sanitize_chain
    bra.s   .vrts_lp
.vrts_done:

    ; Kbdvbase() vectors (d5 = kbdvecs pointer)
    tst.l   d5
    beq.s   .kbd_done
    movea.l d5,a3
    lea     kbd_off_0(pc),a2
    moveq   #0,d4
.kbd0_lp:
    move.w  (a2)+,d2
    bmi.s   .kbd0_done
    lea     (a3,d2.w),a1
    bsr.w   sanitize_chain
    bra.s   .kbd0_lp
.kbd0_done:
    lea     kbd_off_rts(pc),a2
    moveq   #1,d4
.kbd1_lp:
    move.w  (a2)+,d2
    bmi.s   .kbd_done
    lea     (a3,d2.w),a1
    bsr.w   sanitize_chain
    bra.s   .kbd1_lp
.kbd_done:

    ; Clear any _vblqueue entries pointing into [$40000, $90000)
    move.w  $454.w,d1           ; nvbls
    ble.s   .vblq_done
    move.l  $456.w,d0           ; _vblqueue
    beq.s   .vblq_done
    movea.l d0,a0
    subq.w  #1,d1
.vblq_lp:
    move.l  (a0)+,d0
    cmpi.l  #$40000,d0
    blo.s   .vblq_ok
    cmpi.l  #$90000,d0
    bhs.s   .vblq_ok
    clr.l   -4(a0)
.vblq_ok:
    dbra    d1,.vblq_lp
.vblq_done:

    ; 2. Copy all staged payloads to fixed game addresses
    ; E0/S0 bitmap (+$80) -> $78000 (32,000 bytes = 8,000 longs)
    lea     $00080(a6),a0
    lea     $78000,a1
    move.w  #8000-1,d0
    bsr.w   tramp_copy_longs

    ; E1/S1 -> $40000 (38,272 bytes = 9,568 longs)
    movea.l a6,a0
    adda.l  #$08000,a0
    lea     $40000,a1
    move.w  #9568-1,d0
    bsr.w   tramp_copy_longs

    ; E2/S2 -> $60000 (20,480 bytes = 5,120 longs)
    movea.l a6,a0
    adda.l  #$11800,a0
    lea     $60000,a1
    move.w  #5120-1,d0
    bsr.w   tramp_copy_longs

    ; E3/S3 -> $58200 (32,256 bytes = 8,064 longs)
    movea.l a6,a0
    adda.l  #$16800,a0
    lea     $58200,a1
    move.w  #8064-1,d0
    bsr.w   tramp_copy_longs

    ; E4/S4 -> $70000 (8,192 bytes = 2,048 longs)
    movea.l a6,a0
    adda.l  #$1e800,a0
    lea     $70000,a1
    move.w  #2048-1,d0
    bsr.w   tramp_copy_longs

    ; M -> $49580 (60,544 bytes = 15,136 longs)
    movea.l a6,a0
    adda.l  #$20800,a0
    lea     $49580,a1
    move.w  #15136-1,d0
    bsr.w   tramp_copy_longs

    ; MERC_ENH.BIN -> $80000 (if enh_len > 0)
    move.l  d7,d0
    ble.s   .skip_enh
    addq.l  #3,d0
    lsr.l   #2,d0
    subq.l  #1,d0
    movea.l a6,a0
    adda.l  #$2f800,a0
    lea     $80000,a1
    bsr.w   tramp_copy_longs
.skip_enh:

    ; 3. Set title screen video registers & palette
    cmpi.w  #2,d6               ; TT or Falcon?
    bge.s   .skip_shifter
    move.b  #$00,$ffff8260.w    ; ST-Low
.skip_shifter:
    move.b  #$07,$ffff8201.w    ; $078000
    move.b  #$80,$ffff8203.w

    move.l  $8.w,a2             ; bus-error-guarded clr.b $ffff820d.w
    move.l  sp,a3
    lea     .no_vbaselow(pc),a0
    move.l  a0,$8.w
    clr.b   $ffff820d.w
.no_vbaselow:
    move.l  a3,sp
    move.l  a2,$8.w

    lea     title_pal(pc),a0
    lea     $ffff8240.w,a1
    moveq   #7,d0
.pal_lp:
    move.l  (a0)+,(a1)+
    dbra    d0,.pal_lp

    ; 4. Cookie-free 68020/030 cache flush (safe via $10.w trap on 68000)
    move.l  $10.w,a2
    move.l  sp,a3
    lea     .no_030(pc),a0
    move.l  a0,$10.w
    dc.w    $4e7a,$0002         ; movec cacr,d0
    ori.w   #$0808,d0           ; CI | CD
    dc.w    $4e7b,$0002         ; movec d0,cacr
.no_030:
    move.l  a3,sp
    move.l  a2,$10.w

    move.w  #$2300,sr
    tst.l   d7
    bne.s   .go_enh
    jmp     $40000.l
.go_enh:
    jmp     $80000.l

; Walk up to 16 XBRA nodes starting at slot (a1), splicing out any node in
; [$40000, $90000). If d4.w != 0, a non-XBRA target in [$40000, $90000) is
; replaced with $432f0 (rts in E1). Preserves d4-d7/a2-a6.
sanitize_chain:
    moveq   #15,d1              ; max 16 hops
.sc_loop:
    move.l  (a1),d0
    beq.s   .sc_done
    btst    #0,d0               ; odd address cannot be valid XBRA
    bne.s   .sc_done
    cmpi.l  #$40000,d0
    blo.s   .sc_outside
    cmpi.l  #$90000,d0
    bhs.s   .sc_outside
    ; Inside [$40000, $90000)
    movea.l d0,a0
    cmpi.l  #$58425241,-12(a0)  ; "XBRA"?
    bne.s   .sc_non_xbra
    move.l  -4(a0),(a1)         ; splice out XBRA node
    dbra    d1,.sc_loop
    rts
.sc_non_xbra:
    tst.w   d4
    beq.s   .sc_done
    move.l  #$432f0,(a1)        ; point to rts in E1
    rts
.sc_outside:
    cmpi.l  #$800,d0
    blo.s   .sc_done
    cmpi.l  #$e00000,d0         ; ROM?
    bhs.s   .sc_done
    movea.l d0,a0
    cmpi.l  #$58425241,-12(a0)  ; "XBRA"?
    bne.s   .sc_done
    lea     -4(a0),a1           ; follow XBRA next-pointer slot
    dbra    d1,.sc_loop
.sc_done:
    rts

; Copy (d0.w + 1) longs from a0 to a1
tramp_copy_longs:
    move.l  (a0)+,(a1)+
    dbra    d0,tramp_copy_longs
    rts

vec_list_safe0:
    dc.w    $0070,$0114,$0118,$0084,$0088,$00b4,$00b8,0
vec_list_rts:
    dc.w    $0400,$05ac,$05b0,0
kbd_off_0:
    dc.w    $0000,$0004,$0008,$0018,$0020,-1
kbd_off_rts:
    dc.w    $000c,$0010,$0014,-1

title_pal:
    if GAME_SECOND
    dc.w    $0010,$0700,$0000,$0770,$0740,$0222,$0400,$0755
    dc.w    $0121,$0000,$0000,$0000,$0000,$0000,$0000,$0777
    else
    dc.w    $0010,$0150,$0400,$0770,$0650,$0613,$0770,$0744
    dc.w    $0122,$0032,$0000,$0000,$0000,$0000,$0000,$0777
    endif
    even
trampoline_end:

; ---------------------------------------------------------------------------
; Data & BSS
; ---------------------------------------------------------------------------
    section data

    if GAME_SECOND
fn_0:       dc.b    "S0",0
fn_1:       dc.b    "S1",0
fn_2:       dc.b    "S2",0
fn_3:       dc.b    "S3",0
fn_4:       dc.b    "S4",0
    else
fn_0:       dc.b    "E0",0
fn_1:       dc.b    "E1",0
fn_2:       dc.b    "E2",0
fn_3:       dc.b    "E3",0
fn_4:       dc.b    "E4",0
    endif
fn_m:       dc.b    "M",0
fn_enh:     dc.b    "MERC_ENH.BIN",0
ikbd_mouse_off:
            dc.b    $12,0
msg_mem:    dc.b    13,10,"Mercenary: Not enough RAM above $90000.",13,10,0
msg_io:     dc.b    13,10,"Mercenary: Missing or unreadable game data file.",13,10,0
    even

    section bss

vdo_type:   ds.w    1
buf_ptr:    ds.l    1
            ds.b    512
stack_top:
