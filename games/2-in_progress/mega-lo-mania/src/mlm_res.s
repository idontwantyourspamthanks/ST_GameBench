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
