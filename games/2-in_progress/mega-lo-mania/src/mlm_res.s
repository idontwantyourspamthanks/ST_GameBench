; mlm_res.s - Resident GEMDOS HD bridge for Mega Lo Mania (at $0d0000)
; Assembled with: vasmm68k_mot -Fbin -m68000 -o build/res_hd.bin src/mlm_res.s

SBASE    equ $0d8000            ; TOS swap buffer (1 MB machines)
SBASE_HI equ $180000            ; TOS swap buffer (2 MB+ machines)

V        equ $0d5000            ; variables ($0d5000..$0d5fff)
READY    equ V+0                ; long: 'MLMH'
RHI      equ V+4                ; long: end of TOS low-RAM R (exclusive)
RLEN     equ V+8                ; long: RHI - 8
GSP      equ V+12               ; long: game stack pointer during TOS call
SMFP     equ V+16               ; 6 B: game MFP state
GV118    equ V+22               ; long: game vector $118
TV118    equ V+26               ; long: TOS vector $118
SBASEP   equ V+30               ; long: active swap buffer (SBASE or SBASE_HI)
STRM_H   equ V+34               ; word: active streaming GEMDOS handle (-1 = none)
SAV_SR   equ V+36               ; word: saved SR
SAV_DMA  equ V+38               ; byte: saved $ffff8901 across GEMDOS (debounce countdown)
SPL_BASE equ V+40               ; long: preloaded AMIGASPL.BIN base (0 if none)
HAS_BLIT equ V+44               ; byte: $ff if STE Blitter present, 0 otherwise
HAS_STE_PAL equ V+45            ; byte: $ff if STE/Falcon 12-bit palette present
HDBASE   equ V+$40              ; 64 B: "C:\...\DATA\"
PATHBUF  equ V+$80              ; 128 B: full path buffer

STKTOP   equ $0d6ffc            ; private stack ($0d6000..$0d6ffc)
STRM_BUF equ $0d1000            ; 16 KB streaming / chunk buffer ($0d1000..$0d4fff)
STRM_SZ  equ 16384
MFP      equ $fffffa00

        org     $0d0000

        ; Jump table at $0d0000
        bra.w   res_launch      ; $0d0000: a0 = mlm_buf -> copy to $4000, patch, jmp $4000
        bra.w   hd_disp         ; $0d0004: unused (keep $0d0008 aligned!)
        bra.w   hd_disp         ; $0d0008: replaces $007e7a (d0 = cmd $00..$24)
        bra.w   hd_strm_hook    ; $0d000c: replaces $0078f2 (streaming chunk read)
        bra.w   blit_53bc       ; $0d0010: replaces $0053bc (unmasked 4-plane copy)
        bra.w   blit_4d60       ; $0d0014: replaces $004d60 (masked <=16px sprite)
        bra.w   pal_fade_ste    ; $0d0018: replaces $0047d6 (12-bit STE fade)
        bra.w   pal_copy_ste    ; $0d001c: replaces $004748 (12-bit STE copy)
        bra.w   pal_white_ste   ; $0d0020: replaces $0048ec (12-bit STE white fade)
        bra.w   latch_mouse     ; $0d0024: replaces $00607a (atomic mouse latch)
        bra.w   key_hook        ; $0d0028: replaces $00411e (keyboard hotkeys)
        bra.w   draw_credit     ; $0d002c: replaces $019a8c (title credit)

; ---- $0d0000: copy MLM (a0) to $004000, patch, and launch ----
; Runs from $0d0000 so it never gets overwritten by the copy to $004000..$026c6c.
res_launch:
        move.w  #$2700,sr
        lea     $004000.w,a1
        move.w  #(142444/4)-1,d2
.cmlm:  move.l  (a0)+,(a1)+
        dbra    d2,.cmlm

        ; 1. $007e7a: jmp $0d0008.l
        move.w  #$4ef9,$007e7a.w
        move.l  #$000d0008,$007e7c.w

        ; 2. $0078f2: jmp $0d000c.l
        move.w  #$4ef9,$0078f2.w
        move.l  #$000d000c,$0078f4.w

        ; 3. $007666: move.l #$80000, $6cce.w -> cap to #$26000 ($080000..$0a5fff)
        move.l  #$00026000,$007668.w

        ; 4. $006ce0: bypass Copylock -> addq.w #1, $6d4c.w; rts
        move.w  #$5278,$006ce0.w
        move.w  #$6d4c,$006ce2.w
        move.w  #$4e75,$006ce4.w

        ; 5. STE DMA Audio hooks ($0cf000)
        ;    VBL $00597e: jsr $0cf004.l; bra.w $0059b8
        move.w  #$4eb9,$00597e.w
        move.l  #$000cf004,$005980.w
        move.w  #$6000,$005984.w
        move.w  #$0032,$005986.w

        ;    SFX $00b43a: jmp $0cf008.l
        move.w  #$4ef9,$00b43a.l
        move.l  #$000cf008,$00b43c.l

        ;    Speech $009c8a: jmp $0cf00c.l
        move.w  #$4ef9,$009c8a.l
        move.l  #$000cf00c,$009c8c.l

        ;    Skip unsigned YM2149 anti-click ramps around .SPL files ($00b77a / $00b7a0)
        move.w  #$600c,$00b77a.l        ; bra.s $00b788
        move.w  #$6012,$00b7a0.l        ; bra.s $00b7b4

        ;    Bypass YM2149 music fade-out ($009bce) which spins on bypassed VBL $9bc8
        move.w  #$4e75,$009bce.l        ; rts

        ; 6. Unlock OPTIONS toggles (NOP out mutual-exclusion clr.w instructions)
        lea     $00b022.l,a0
        moveq   #5,d0
.n1:    move.w  #$4e71,(a0)+
        dbra    d0,.n1
        lea     $00b044.l,a0
        moveq   #5,d0
.n2:    move.w  #$4e71,(a0)+
        dbra    d0,.n2
        lea     $00b066.l,a0
        moveq   #5,d0
.n3:    move.w  #$4e71,(a0)+
        dbra    d0,.n3

        ; 7. Default SPEECH ($af80), MUSIC ($af7c), SFX ($af7e) all ON
        move.w  #1,$00af7c.l
        move.w  #1,$00af7e.l
        move.w  #1,$00af80.l
        move.w  #1,$01b206.l
        move.w  #1,$01b20e.l
        move.w  #1,$01b216.l

        ; 8. Start STE DMA audio loop ($0cf000)
        jsr     $0cf000.l

        ; 9. Install STE Blitter hooks if Blitter hardware is present
        tst.b   HAS_BLIT.l
        beq.s   .no_blit_hooks
        move.w  #$4ef9,$0053bc.w
        move.l  #$000d0010,$0053be.w
        move.w  #$4ef9,$004d60.w
        move.l  #$000d0014,$004d62.w
.no_blit_hooks:

        ; 10. Amiga 12-bit STE/Falcon palettes
        tst.b   HAS_STE_PAL.l
        beq.s   .no_ste_pal
        move.w  #$5489,$00447c.w        ; addq.l #2,a1 (keep linear 12-bit $0RGB)
        move.w  #$4e71,$00447e.w
        move.w  #$4e71,$004480.w
        move.w  #$000f,$0047bc.w        ; 4-bit G/B masks in fade helper
        move.w  #$000f,$0047cc.w
        move.w  #$4ef9,$0047d6.w        ; jmp pal_fade_ste
        move.l  #$000d0018,$0047d8.w
        move.w  #$4ef9,$004748.w        ; jmp pal_copy_ste
        move.l  #$000d001c,$00474a.w
        move.w  #$0fff,$004884.w        ; 12-bit white flash
        move.w  #$000f,$0048ce.w        ; 4-bit G/B masks in white fade
        move.w  #$000f,$0048e2.w
        move.w  #$4eb9,$0048ec.w        ; jsr pal_white_ste
        move.l  #$000d0020,$0048ee.w
.no_ste_pal:

        ; 11. Atomic IKBD mouse click latch, keyboard hotkeys, and title credit
        move.w  #$4eb9,$00607a.w
        move.l  #$000d0024,$00607c.w
        move.w  #$6016,$006080.w        ; bra.s $006098
        move.w  #$4ef9,$00411e.w
        move.l  #$000d0028,$004120.w
        move.w  #$4eb9,$019a8c.l
        move.l  #$000d002c,$019a8e.l

        jmp     $004000.w

; ---- $0d000c: replaces $0078f2 (streaming chunk read) ----
hd_strm_hook:
        move.w  #$ffff,$40e2.w  ; match $00636e (freeze cursor timeout)
        bra.w   cmd_read_chunk

; ---- $0d0008: replaces $007e7a ----
; d0.w = command ($00, $04, $08, $0c, $10, $14, $18, $1c, $20, $24)
; Returns Z=1 (d0=0) on success, Z=0 (d0!=0) on error.
hd_disp:
        cmpi.w  #$08,d0
        beq.w   cmd_read
        cmpi.w  #$18,d0
        beq.w   cmd_open_size
        cmpi.w  #$1c,d0
        beq.w   cmd_read_chunk
        cmpi.w  #$20,d0
        beq.w   cmd_close
        cmpi.w  #$0c,d0
        beq.w   cmd_write
        cmpi.w  #$14,d0
        beq.w   cmd_delete
        cmpi.w  #$00,d0
        beq.w   cmd_init
        clr.w   d0              ; $04, $10, $24 -> ok (Z=1)
        rts

cmd_init:
        cmpa.l  #$ffffffff,a0
        beq.s   .ok
        move.l  a0,$87e8.l
.ok:    clr.w   d0
        rts

; ---- Build full path PATHBUF = HDBASE + filename (a0) ----
mk_path:
        lea     HDBASE.l,a2
        lea     PATHBUF.l,a3
.h:     move.b  (a2)+,(a3)+
        bne.s   .h
        subq.l  #1,a3
.f:     move.b  (a0)+,(a3)+
        bne.s   .f
        rts

; ---- Look up filename (a0) in preloaded AMIGASPL.BIN ----
; Preserves a0, a1, d1. Clobbers d0, d2, d7, a2-a5.
; Returns Z=1 with a2 = SPL_BASE and a3 = entry ptr on hit; Z=0 on miss.
spl_find:
        move.l  SPL_BASE.l,d0
        beq.s   .miss
        movea.l d0,a2
        cmpi.l  #'ASPL',(a2)
        bne.s   .miss
        move.w  4(a2),d7
        beq.s   .miss
        subq.w  #1,d7
        lea     8(a2),a3
.scan:  movea.l a0,a4
        movea.l a3,a5
        moveq   #11,d2
.cmp:   move.b  (a4)+,d0
        cmpi.b  #'a',d0
        blo.s   .nc
        cmpi.b  #'z',d0
        bhi.s   .nc
        subi.b  #$20,d0
.nc:    cmp.b   (a5)+,d0
        bne.s   .next
        tst.b   d0
        beq.s   .hit
        dbra    d2,.cmp
        tst.b   (a4)
        beq.s   .hit
.next:  lea     20(a3),a3
        dbra    d7,.scan
.miss:  andi.b  #$fb,ccr                ; Z=0
        rts
.hit:   ori.b   #$04,ccr                ; Z=1
        rts

; ---- cmd $18: open file for streaming and return size in d1 (and $8788) ----
cmd_open_size:
        movem.l d2-d7/a0-a6,-(a7)
        tst.w   STRM_H.l
        bpl.s   .no_spl_open
        bsr.s   spl_find
        bne.s   .no_spl_open
        move.l  16(a3),d1               ; entry.size
        move.l  d1,$8788.l
        movem.l (a7)+,d2-d7/a0-a6
        clr.w   d0                      ; Z=1
        rts

.no_spl_open:
        move.w  sr,SAV_SR.l
        ori.w   #$0700,sr
        bsr.w   mk_path
        bsr.w   tos_in

        move.w  STRM_H.l,d0
        bmi.s   .no_old
        move.w  d0,-(a7)        ; Fclose(old)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
        move.w  #-1,STRM_H.l

.no_old:
        clr.w   -(a7)           ; Fopen(PATHBUF, 0)
        pea     PATHBUF.l
        move.w  #$3d,-(a7)
        trap    #1
        addq.l  #8,a7
        tst.l   d0
        bmi.s   .err
        move.w  d0,STRM_H.l
        move.w  d0,d6

        move.w  #2,-(a7)        ; Fseek(0, handle, SEEK_END)
        move.w  d6,-(a7)
        clr.l   -(a7)
        move.w  #$42,-(a7)
        trap    #1
        lea     10(a7),a7
        move.l  d0,d5           ; size

        clr.w   -(a7)           ; Fseek(0, handle, SEEK_SET)
        move.w  d6,-(a7)
        clr.l   -(a7)
        move.w  #$42,-(a7)
        trap    #1
        lea     10(a7),a7

        bsr.w   tos_out
        move.l  d5,d1
        move.l  d5,$8788.l
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d2-d7/a0-a6
        clr.w   d0              ; Z=1
        rts

.err:   bsr.w   tos_out
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d2-d7/a0-a6
        moveq   #-1,d0          ; Z=0
        rts

; ---- cmd $1c: read next 16 KB chunk into STRM_BUF -> a4=STRM_BUF, d7=len-1 ----
; Preserves d0-d6/a0-a3/a5-a6 (caller $0042b8 uses d0 as dbra counter).
cmd_read_chunk:
        movem.l d0-d6/a0-a3/a5-a6,-(a7)
        move.w  sr,SAV_SR.l
        ori.w   #$0700,sr
        move.w  STRM_H.l,d6
        bmi.s   .err

        bsr.w   tos_in
        pea     STRM_BUF.l
        move.l  #STRM_SZ,-(a7)
        move.w  d6,-(a7)
        move.w  #$3f,-(a7)      ; Fread
        trap    #1
        lea     12(a7),a7
        move.l  d0,d5
        bsr.w   tos_out

        tst.l   d5
        ble.s   .err
        lea     STRM_BUF.l,a4
        move.w  d5,d7
        subq.w  #1,d7
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d0-d6/a0-a3/a5-a6
        ori.b   #$04,ccr        ; Z=1 (success)
        rts

.err:   move.w  SAV_SR.l,sr
        movem.l (a7)+,d0-d6/a0-a3/a5-a6
        andi.b  #$fb,ccr        ; Z=0 (EOF/error)
        rts

; ---- cmd $20: close streaming handle ----
cmd_close:
        movem.l d1-d7/a0-a6,-(a7)
        move.w  sr,SAV_SR.l
        ori.w   #$0700,sr
        move.w  STRM_H.l,d6
        bmi.s   .done
        bsr.w   tos_in
        move.w  d6,-(a7)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
        move.w  #-1,STRM_H.l
        bsr.w   tos_out
.done:  move.w  SAV_SR.l,sr
        movem.l (a7)+,d1-d7/a0-a6
        clr.w   d0
        rts

; ---- cmd $08: read whole file (a0=name, a1=dest, d1=max bytes or -1) ----
; Returns d0=0 (Z=1), d1=bytes read. Uses STRM_BUF if dest < RHI so TOS low RAM is never overwritten.
cmd_read:
        movem.l d2-d7/a0-a6,-(a7)

        ; Fast RAM path for preloaded .SPL speech files (no tos_in / no DMA pause)
        bsr.w   spl_find
        bne.s   .no_spl_cache

.spl_hit:
        move.l  16(a3),d5               ; entry.size
        cmp.l   d1,d5                   ; min(size, max_bytes)
        bls.s   .spl_sz
        move.l  d1,d5
.spl_sz:
        movea.l 12(a3),a4
        adda.l  a2,a4                   ; src = SPL_BASE + entry.offset
        movea.l a1,a5                   ; dest
        move.l  d5,d0
        lsr.l   #2,d0
        beq.s   .spl_b
        subq.w  #1,d0
.spl_cp4:
        move.l  (a4)+,(a5)+
        dbra    d0,.spl_cp4
.spl_b: move.w  d5,d0
        andi.w  #3,d0
        beq.s   .spl_done
        subq.w  #1,d0
.spl_cp1:
        move.b  (a4)+,(a5)+
        dbra    d0,.spl_cp1
.spl_done:
        move.l  d5,d1
        movem.l (a7)+,d2-d7/a0-a6
        clr.w   d0                      ; Z=1
        rts

.no_spl_cache:
        move.w  sr,SAV_SR.l
        ori.w   #$0700,sr
        movea.l a1,a5           ; dest
        move.l  d1,d4           ; max bytes
        bsr.w   mk_path
        bsr.w   tos_in

        clr.w   -(a7)
        pea     PATHBUF.l
        move.w  #$3d,-(a7)      ; Fopen
        trap    #1
        addq.l  #8,a7
        tst.l   d0
        bmi.w   .err_tos
        move.w  d0,d6           ; handle

        move.w  #2,-(a7)        ; Fseek end
        move.w  d6,-(a7)
        clr.l   -(a7)
        move.w  #$42,-(a7)
        trap    #1
        lea     10(a7),a7
        move.l  d0,d5           ; file size

        clr.w   -(a7)           ; Fseek start
        move.w  d6,-(a7)
        clr.l   -(a7)
        move.w  #$42,-(a7)
        trap    #1
        lea     10(a7),a7

        cmp.l   d4,d5           ; min(file_size, max_bytes) (unsigned)
        bls.s   .sz_ok
        move.l  d4,d5
.sz_ok:
        cmpa.l  RHI.l,a5        ; dest completely above R?
        blo.s   .chunked

        move.l  a5,-(a7)        ; direct Fread into dest
        move.l  d5,-(a7)
        move.w  d6,-(a7)
        move.w  #$3f,-(a7)
        trap    #1
        lea     12(a7),a7
        move.l  d0,d5

        move.w  d6,-(a7)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
        bsr.w   tos_out
        bra.s   .ok

.chunked:
        moveq   #0,d3           ; total read
.cloop: move.l  d5,d2
        sub.l   d3,d2
        beq.s   .cdone
        cmpi.l  #4096,d2
        bls.s   .cgo
        move.l  #4096,d2
.cgo:   pea     STRM_BUF.l
        move.l  d2,-(a7)
        move.w  d6,-(a7)
        move.w  #$3f,-(a7)
        trap    #1
        lea     12(a7),a7
        tst.l   d0
        ble.s   .cdone
        move.l  d0,d7           ; bytes read this chunk
        bsr.w   tos_out
        lea     STRM_BUF.l,a0
        move.l  d7,d0
        subq.l  #1,d0
.cp:    move.b  (a0)+,(a5)+
        dbra    d0,.cp
        add.l   d7,d3
        bsr.w   tos_in
        bra.s   .cloop

.cdone: move.w  d6,-(a7)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
        bsr.w   tos_out
        move.l  d3,d5

.ok:    move.l  d5,d1
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d2-d7/a0-a6
        clr.w   d0              ; Z=1
        rts

.err_tos:
        bsr.w   tos_out
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d2-d7/a0-a6
        moveq   #-1,d0          ; Z=0
        rts

; ---- cmd $0c: write file (a0=name, a1=src, d1=len) ----
cmd_write:
        movem.l d2-d7/a0-a6,-(a7)
        move.w  sr,SAV_SR.l
        ori.w   #$0700,sr
        movea.l a1,a5
        move.l  d1,d5
        bsr.w   mk_path
        bsr.w   tos_in

        clr.w   -(a7)
        pea     PATHBUF.l
        move.w  #$3c,-(a7)      ; Fcreate
        trap    #1
        addq.l  #8,a7
        tst.l   d0
        bmi.s   .werr
        move.w  d0,d6

        moveq   #0,d3
.wloop: move.l  d5,d2
        sub.l   d3,d2
        beq.s   .wdone
        cmpi.l  #4096,d2
        bls.s   .wgo
        move.l  #4096,d2
.wgo:   bsr.w   tos_out
        lea     STRM_BUF.l,a0
        move.l  d2,d0
        subq.l  #1,d0
.wcp:   move.b  (a5)+,(a0)+
        dbra    d0,.wcp
        bsr.w   tos_in
        pea     STRM_BUF.l
        move.l  d2,-(a7)
        move.w  d6,-(a7)
        move.w  #$40,-(a7)      ; Fwrite
        trap    #1
        lea     12(a7),a7
        add.l   d2,d3
        bra.s   .wloop

.wdone: move.w  d6,-(a7)
        move.w  #$3e,-(a7)
        trap    #1
        addq.l  #4,a7
        bsr.w   tos_out
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d2-d7/a0-a6
        clr.w   d0
        rts

.werr:  bsr.w   tos_out
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d2-d7/a0-a6
        moveq   #-1,d0
        rts

; ---- cmd $14: delete file (a0=name) ----
cmd_delete:
        movem.l d2-d7/a0-a6,-(a7)
        move.w  sr,SAV_SR.l
        ori.w   #$0700,sr
        bsr.w   mk_path
        bsr.w   tos_in
        pea     PATHBUF.l
        move.w  #$41,-(a7)      ; Fdelete
        trap    #1
        addq.l  #6,a7
        bsr.w   tos_out
        move.w  SAV_SR.l,sr
        movem.l (a7)+,d2-d7/a0-a6
        clr.w   d0
        rts

; ---- TOS low-RAM swap (from powermonger/patches/hd_core.s) ----
tos_in:
        move.l  (a7)+,a6
        move.l  a7,GSP.l
        lea     STKTOP.l,a7
        bsr.w   drain
        tst.b   $ffff8901.w
        bne.s   .stop_dma
        tst.b   SAV_DMA.l
        beq.s   .no_dma
.stop_dma:
        move.b  #15,SAV_DMA.l           ; debounce: stay silent for 15 VBLs (300ms) after last GEMDOS call
        clr.b   $ffff8901.w
.no_dma:
        lea     MFP.l,a0
        lea     SMFP.l,a1
        move.b  9(a0),(a1)+     ; IERB
        move.b  $13(a0),(a1)+   ; IMRA
        move.b  $15(a0),(a1)+   ; IMRB
        move.b  $1d(a0),(a1)+   ; TCDCR
        move.b  7(a0),(a1)+     ; IERA
        clr.b   (a1)
        clr.b   $13(a0)
        move.b  #$40,$15(a0)
        lea     hd_acia(pc),a2
        move.l  $118.w,GV118.l
        move.l  a2,$118.w
        movea.l SBASEP.l,a1
        move.l  $110(a1),TV118.l
        move.l  a2,$110(a1)
        move.b  #$bf,$d(a0)
        move.w  #$2500,sr
        bsr.w   xchg
        move.w  #$2700,sr
        lea     MFP.l,a0
        move.b  SMFP+3.l,d0
        move.b  d0,d1
        andi.b  #$70,d1
        cmpi.b  #$50,d1
        beq.s   .tc
        move.b  #192,$23(a0)
        andi.b  #$0f,d0
        ori.b   #$50,d0
        move.b  d0,$1d(a0)
        st      SMFP+5.l
.tc:    bset    #5,9(a0)
        move.b  #$df,$11(a0)
        move.b  #$60,$15(a0)
        move.w  #$2500,sr
        jmp     (a6)

tos_out:
        move.l  (a7)+,a6
        lea     MFP.l,a0
        move.b  #$40,$15(a0)
        bsr.w   xchg
        move.w  #$2700,sr
        move.l  GV118.l,$118.w
        movea.l SBASEP.l,a1
        move.l  TV118.l,$110(a1)
        bsr.w   drain
        cmpi.l  #$00005bd0,GV118.l
        bne.s   .no_ikbd
        clr.w   $5dc0.w         ; reset any partial $f7 mouse packet state
        clr.w   $5dd0.w         ; clear any mouse button stuck across GEMDOS load
.no_ikbd:
        lea     MFP.l,a0
        lea     SMFP.l,a1
        move.b  (a1)+,d2
        move.b  (a1)+,$13(a0)
        move.b  (a1)+,$15(a0)
        move.b  (a1)+,d1
        move.b  (a1)+,d0
        tst.b   (a1)
        beq.s   .tc
        move.b  d1,$1d(a0)
.tc:    move.b  d2,9(a0)
        movea.l GSP.l,a7
        jmp     (a6)

hd_acia:
        movem.l d0-d1/a0-a1,-(a7)
        bsr.w   drain
        bclr    #6,$fffffa11.l
        movem.l (a7)+,d0-d1/a0-a1
        rte

drain:  lea     $fffffc00.l,a0
.l:     btst    #0,(a0)
        beq.s   .o
        move.b  2(a0),d0
        bra.s   .l
.o:     rts

xchg:   lea     $8.w,a0
        movea.l SBASEP.l,a1
        move.l  RLEN.l,d1
        lsr.l   #2,d1
        subq.l  #1,d1
.l:     move.l  (a0),d0
        move.l  (a1),(a0)+
        move.l  d0,(a1)+
        dbra    d1,.l
        rts

; ---- $0d0010: STE Blitter replacement for $0053bc (word-aligned 4-plane copy) ----
; Inputs: a0=src, d0.w=src_stride, d1.w=srcX, d2.w=srcY,
;         a1=dst, d7.w=dst_stride, d3.w=dstX, d4.w=dstY, d5.w=width, d6.w=height
blit_53bc:
        movem.l d0-d7/a0-a4,-(a7)
        lsr.w   #4,d5
        lsl.w   #2,d5                   ; x_words = (width >> 4) << 2
        beq.s   .b53_done
        tst.w   d6
        beq.s   .b53_done

        lsr.w   #3,d1
        andi.l  #$fffe,d1
        lsl.l   #2,d1
        adda.l  d1,a0
        mulu.w  d0,d2
        adda.l  d2,a0                   ; src_addr

        lsr.w   #3,d3
        andi.l  #$fffe,d3
        lsl.l   #2,d3
        adda.l  d3,a1
        mulu.w  d7,d4
        adda.l  d4,a1                   ; dst_addr

        move.w  d5,d1
        subq.w  #1,d1
        add.w   d1,d1                   ; line_bytes = (x_words - 1) * 2
        sub.w   d1,d0                   ; src_y_inc
        sub.w   d1,d7                   ; dst_y_inc

        lea     $ffff8a20.w,a4
        move.w  #2,(a4)                 ; SRC_X_INC
        move.w  d0,2(a4)                ; SRC_Y_INC
        move.l  a0,4(a4)                ; SRC_ADDR
        moveq   #-1,d0
        move.w  d0,8(a4)                ; ENDMASK1
        move.w  d0,10(a4)               ; ENDMASK2
        move.w  d0,12(a4)               ; ENDMASK3
        move.w  #2,14(a4)               ; DST_X_INC
        move.w  d7,16(a4)               ; DST_Y_INC
        move.l  a1,18(a4)               ; DST_ADDR
        move.w  d5,22(a4)               ; X_COUNT
        move.w  d6,24(a4)               ; Y_COUNT
        move.w  #$0203,26(a4)           ; HOP=2 (source), OP=3 (source)
        clr.b   29(a4)                  ; SKEW=0
        move.b  #$80,28(a4)             ; start shared-bus (IKBD-safe)
.b53_w: bset    #7,28(a4)
        nop
        bne.s   .b53_w
.b53_done:
        movem.l (a7)+,d0-d7/a0-a4
        rts

; ---- $0d0014: STE Blitter replacement for $004d60 (masked <=16px 4-plane sprite) ----
; Inputs: a0=pixels, a1=inv_mask, a2=dst, d1.w=dstX, d2.w=dstY,
;         d3.w=src_stride, d4.w=width(<=16), d5.w=height, d6.w=mask_stride, d7.w=dst_stride
blit_4d60:
        movem.l d0-d7/a0-a4,-(a7)
        tst.w   d5
        beq.w   .b4d_done

        move.w  d1,d0
        lsr.w   #3,d0
        andi.l  #$fffe,d0
        lsl.l   #2,d0
        adda.l  d0,a2
        mulu.w  d7,d2
        adda.l  d2,a2                   ; dst_addr

        andi.w  #$000f,d1               ; skew (0..15)
        moveq   #-1,d0
        lsr.w   d1,d0                   ; mask_left = $ffff >> skew

        lea     $ffff8a20.w,a4
        clr.w   (a4)                    ; SRC_X_INC = 0
        move.b  #2,26(a4)               ; HOP = 2 (source)
        move.w  d0,8(a4)                ; ENDMASK1 = mask_left

        move.w  d1,d2
        add.w   d4,d2
        cmpi.w  #16,d2
        bhi.s   .b4d_two

        ; Case A: 1 dest word (x_count = 1)
        clr.w   14(a4)                  ; DST_X_INC = 0
        move.w  #1,22(a4)               ; X_COUNT = 1
        move.b  d1,29(a4)               ; SKEW = skew
        bra.s   .b4d_go

.b4d_two:
        ; Case B: 2 dest words (x_count = 2, NFSR=1)
        move.w  #-1,10(a4)              ; ENDMASK2 = $ffff
        not.w   d0
        move.w  d0,12(a4)               ; ENDMASK3 = ~mask_left
        move.w  #8,14(a4)               ; DST_X_INC = 8
        move.w  #2,22(a4)               ; X_COUNT = 2
        ori.b   #$40,d1
        move.b  d1,29(a4)               ; SKEW = $40 | skew (NFSR)
        subq.w  #8,d7                   ; dst_y_inc = dst_stride - 8

.b4d_go:
        move.w  d7,16(a4)               ; DST_Y_INC
        moveq   #3,d4                   ; 4 planes
.b4d_pl:
        ; Pass 1: mask (OP = 1: S AND D)
        move.w  d6,2(a4)                ; SRC_Y_INC = mask_stride
        move.l  a1,4(a4)                ; SRC_ADDR = inv_mask
        move.l  a2,18(a4)               ; DST_ADDR = dst
        move.w  d5,24(a4)               ; Y_COUNT = height
        move.b  #1,27(a4)               ; OP = 1
        move.b  #$c0,28(a4)             ; start HOG (<=0.05ms)

        ; Pass 2: pixels (OP = 7: S OR D)
        move.w  d3,2(a4)                ; SRC_Y_INC = src_stride
        move.l  a0,4(a4)                ; SRC_ADDR = pixels
        move.l  a2,18(a4)               ; DST_ADDR = dst
        move.w  d5,24(a4)               ; Y_COUNT = height
        move.b  #7,27(a4)               ; OP = 7
        move.b  #$c0,28(a4)             ; start HOG

        addq.l  #2,a0
        addq.l  #2,a2
        dbra    d4,.b4d_pl

.b4d_done:
        movem.l (a7)+,d0-d7/a0-a4
        rts

; ---- Phase 3b: Amiga 12-bit linear $0RGB -> STE 12-bit palette ----
; d3.w = linear $0RGB -> d3.w = STE swizzled (clobbers d0)
amiga12_to_ste:
        move.w  d3,d0
        lsr.w   #1,d3
        andi.w  #$0777,d3
        andi.w  #$0111,d0
        lsl.w   #3,d0
        or.w    d0,d3
        rts

pal_fade_ste:
        bsr.s   amiga12_to_ste
        movem.l (a7)+,d0
        rts

pal_copy_ste:
        move.l  d3,-(a7)
        lea     $ffff8240.l,a1
        moveq   #15,d1
.pc_lp: move.w  (a0)+,d3
        bsr.s   amiga12_to_ste
        move.w  d3,(a1)+
        dbra    d1,.pc_lp
        move.l  (a7)+,d3
        movem.l (a7)+,d0-d1/a0-a1
        rts

pal_white_ste:
        move.l  d0,-(a7)
        neg.w   d3
        addi.w  #$0fff,d3
        bsr.s   amiga12_to_ste
        move.w  d3,(a1)+
        move.l  (a7)+,d0
        rts

; ---- Phase 3b: Atomic IKBD mouse click latch ----
latch_mouse:
        move.w  sr,-(a7)
        ori.w   #$0700,sr
        move.b  $409c.w,$40a4.w
        move.b  $409d.w,$40a5.w
        move.b  $409e.w,$40a6.w
        clr.b   $409c.w
        clr.b   $409d.w
        clr.b   $409e.w
        move.w  (a7)+,sr
        rts

; ---- Phase 3b: Keyboard hotkeys (Space=pause, +/-/1/2/3=speed) ----
key_hook:
        movem.l d0-d7/a0-a6,-(a7)
        cmpi.w  #$ffff,$01824c.l
        bne.s   .kh_exit
        cmpi.w  #4,$017a74.l
        bne.s   .kh_orig
        cmpi.w  #5,$40c0.w
        blt.s   .kh_orig

        cmpi.w  #$20,d0                 ; Space -> Pause ($50)
        bne.s   .not_sp
        move.w  #$50,d0
        bra.s   .kh_orig
.not_sp:
        cmpi.w  #$2b,d0                 ; '+'
        beq.s   .spd_up
        cmpi.w  #$3d,d0                 ; '='
        bne.s   .not_up
.spd_up:
        cmpi.w  #2,$017a88.l
        bhs.s   .kh_exit
        addq.w  #1,$017a88.l
        move.w  #2,$63ce.w
        bra.s   .kh_exit
.not_up:
        cmpi.w  #$2d,d0                 ; '-'
        bne.s   .not_dn
        tst.w   $017a88.l
        beq.s   .kh_exit
        subq.w  #1,$017a88.l
        move.w  #2,$63ce.w
        bra.s   .kh_exit
.not_dn:
        cmpi.w  #$31,d0                 ; '1'..'3'
        blo.s   .kh_orig
        cmpi.w  #$33,d0
        bhi.s   .kh_orig
        subi.w  #$31,d0
        move.w  d0,$017a88.l
        move.w  #2,$63ce.w
.kh_exit:
        jmp     $0041d0.l
.kh_orig:
        jmp     $00412e.l

; ---- Phase 3b: Discreet "ENHANCED BY / DAD_PRG V1.0" credit on PLAYER SELECT ----
draw_credit:
        move.w  #$1,$40c4.w
        movem.l d0-d7/a0-a4,-(a7)
        lea     cred_str1(pc),a0
        lea     $061620+(6*160).l,a3
        bsr.s   .dc_line
        lea     cred_str2(pc),a0
        lea     $061620+(13*160).l,a3
        bsr.s   .dc_line
        movem.l (a7)+,d0-d7/a0-a4
        rts

.dc_line:
        move.w  #242,d5                 ; x = 242 (top-right empty margin)
.dc_ch: moveq   #0,d0
        move.b  (a0)+,d0
        beq.s   .dc_done
        lea     cred_font(pc),a2
        mulu.w  #5,d0
        adda.w  d0,a2                   ; glyph ptr (5 rows)
        movea.l a3,a1
        moveq   #4,d6                   ; 5 rows
.dc_row:
        move.b  (a2)+,d4
        moveq   #4,d7                   ; 5 cols
        move.w  d5,d3                   ; px = x
.dc_col:
        btst    d7,d4
        beq.s   .dc_skip
        move.w  d3,d1
        lsr.w   #4,d1
        lsl.w   #3,d1                   ; word_off = (px >> 4) * 8
        btst    #3,d3
        beq.s   .dc_even
        addq.w  #1,d1                   ; low byte of 16-bit word
.dc_even:
        move.w  d3,d2
        andi.w  #7,d2
        moveq   #7,d0
        sub.w   d2,d0                   ; bit = 7 - (px & 7)
        bset    d0,0(a1,d1.w)           ; plane 0
        bset    d0,4(a1,d1.w)           ; plane 2 (color 5 = medium grey)
.dc_skip:
        addq.w  #1,d3
        dbra    d7,.dc_col
        lea     160(a1),a1
        dbra    d6,.dc_row
        addq.w  #6,d5
        bra.s   .dc_ch
.dc_done:
        rts

; Glyph indices (1-based; 0 = NUL terminator):
; 1:A 2:B 3:C 4:D 5:E 6:G 7:H 8:N 9:P 10:R 11:V 12:Y 13:0 14:1 15:. 16:_ 17:space
cred_str1:
        dc.b    5,8,7,1,8,3,5,4,17,2,12,0
cred_str2:
        dc.b    4,1,4,16,9,10,6,17,11,14,15,13,0
cred_font:
        dc.b    0,0,0,0,0               ; 0 (unused)
        dc.b    $0e,$11,$1f,$11,$11     ; 1: A
        dc.b    $1e,$11,$1e,$11,$1e     ; 2: B
        dc.b    $0e,$11,$10,$11,$0e     ; 3: C
        dc.b    $1e,$11,$11,$11,$1e     ; 4: D
        dc.b    $1f,$10,$1e,$10,$1f     ; 5: E
        dc.b    $0e,$10,$13,$11,$0e     ; 6: G
        dc.b    $11,$11,$1f,$11,$11     ; 7: H
        dc.b    $11,$19,$15,$13,$11     ; 8: N
        dc.b    $1e,$11,$1e,$10,$10     ; 9: P
        dc.b    $1e,$11,$1e,$12,$11     ; 10: R
        dc.b    $11,$11,$11,$0a,$04     ; 11: V
        dc.b    $11,$11,$0a,$04,$04     ; 12: Y
        dc.b    $0e,$13,$15,$19,$0e     ; 13: 0
        dc.b    $04,$0c,$04,$04,$0e     ; 14: 1
        dc.b    $00,$00,$00,$00,$04     ; 15: .
        dc.b    $00,$00,$00,$00,$1f     ; 16: _
        dc.b    $00,$00,$00,$00,$00     ; 17: space
        even
