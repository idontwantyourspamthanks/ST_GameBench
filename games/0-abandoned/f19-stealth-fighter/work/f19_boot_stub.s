
f19_boot_stub:
        movem.l d0-d7/a0-a6,-(a7)

        ; Save cookie info & 50/60 Hz state via Supexec
        pea     .probe_hw(pc)
        move.w  #38,-(a7)               ; Supexec
        trap    #14
        addq.l  #6,a7

        ; Load FILES\F19STE -> $0b3000 (code + 4 KB LUTs + f19_ui.bin <= $6000 B)
        lea     .f19ste_path(pc),a4
        lea     .f19ste_alt(pc),a5
        move.l  #$a4000,d5
        move.l  #$6000,d6
        bsr.w   .load_file

        ; Load FILES\F19SFX -> $0c4000 (<= $b500 B = 46,336 B max before f19_ui.bin)
        lea     .f19sfx_path(pc),a4
        lea     .f19sfx_alt(pc),a5
        move.l  #$b5000,d5
        move.l  #$b500,d6
        bsr.w   .load_file

        ; Load FILES\F19MUS -> $0d0400 (<= $13c00 B = 80,896 B max before F19MOD)
        lea     .f19mus_path(pc),a4
        lea     .f19mus_alt(pc),a5
        move.l  #$c1400,d5
        move.l  #$13c00,d6
        bsr.w   .load_file

        ; Load FILES\F19MOD -> $0e4000 (<= $4000 B = 16,384 B F-117A + enemy 3D models)
        lea     .f19mod_path(pc),a4
        lea     .f19mod_alt(pc),a5
        move.l  #$d5000,d5
        move.l  #$4000,d6
        bsr.w   .load_file

        ; Load FILES\F19CAM -> $0d9000 (<= $2000 B resident 9-theater tables + MIRAGE/MIG21, ALL RAM >= 1 MB!)
        lea     .f19cam_path(pc),a4
        lea     .f19cam_alt(pc),a5
        move.l  #$d9000,d5
        move.l  #$2000,d6
        bsr.w   .load_file

        ; Load FILES\F19CAR -> staged at $0ac000 (above F19STE, copied to $0a2000 by f19_ste_init)
        lea     .f19car_path(pc),a4
        lea     .f19car_alt(pc),a5
        move.l  #$ac000,d5
        move.l  #$2000,d6
        bsr.w   .load_file

        ; Pre-load 5-theater thumbnail pack from FILES\F23 -> staging $0b1000..$0b47ff
        ; (moved to CAM_SCRATCH $0a7000 by fn_init_car after f19_ste_init unpacks F19STE)
        ; so the first Theater Select hover never invokes HAGA disk I/O mid-joystick-move.
        lea     $d9000.l,a0
        cmpi.l  #'F19C',(a0)
        bne.s   .no_prethumb
        moveq   #0,d4
        move.w  $2c(a0),d4              ; hdr_thumb_sec
        lsl.l   #8,d4
        add.l   d4,d4                   ; byte offset = sec * 512
        moveq   #0,d6
        move.w  $2e(a0),d6              ; hdr_thumb_cnt
        beq.s   .no_prethumb
        lsl.l   #8,d6
        add.l   d6,d6                   ; byte count = cnt * 512
        cmpi.l  #$3800,d6               ; strictly <= 14,336 B ($0b1000..$0b47ff)
        bhi.s   .no_prethumb
        lea     .f23_path(pc),a4
        lea     .f23_alt(pc),a5
        move.l  #$0b1000,d5             ; free gap before VCH_TABLE ($0b4800) & AC ($0b48c0)
        bsr.w   .load_file_off
        cmp.l   d6,d0
        bne.s   .no_prethumb
        lea     $d9000.l,a0
        move.w  #1,$7c(a0)              ; hdr_scratch_tag = 1 (thumbs staged -> $0a7000)
.no_prethumb:

        ; Verify 'F19P' magic before populating hardware capability block
        lea     $a4000.l,a0
        cmpi.l  #'F19P',(a0)
        bne.s   .done
        lea     .hw_buf(pc),a1
        move.l  (a1)+,8(a0)             ; hw_mch
        move.l  (a1)+,12(a0)            ; hw_vdo
        move.l  (a1)+,16(a0)            ; hw_cpu
        move.l  (a1)+,20(a0)            ; hw_snd
        move.w  (a1)+,24(a0)            ; hw_hz60
        move.w  (a1)+,26(a0)            ; hw_longframe
        move.l  (a1)+,$e8(a0)           ; hw_phystop ($42e.l)

        ; Falcon 030 VIDEL ST-Low auto-switch (preserving PAL/NTSC and VGA/RGB bits)
        cmpi.l  #$00030000,12(a0)
        bne.s   .flush
        move.w  #-1,-(a7)
        move.w  #88,-(a7)               ; VsetMode(-1)
        trap    #14
        addq.l  #4,a7
        andi.w  #$0030,d0
        ori.w   #$0082,d0
        btst    #4,d0                   ; VGA monitor?
        beq.s   .setv
        ori.w   #$0100,d0               ; VERTFLAG for VGA 60 Hz ST-Low
.setv:  move.w  d0,-(a7)
        move.w  #3,-(a7)
        move.l  #-1,-(a7)
        move.l  #-1,-(a7)
        move.w  #5,-(a7)                ; VsetScreen
        trap    #14
        lea     14(a7),a7

.flush:
        pea     .flush_030(pc)
        move.w  #38,-(a7)
        trap    #14
        addq.l  #6,a7

.done:
        movem.l (a7)+,d0-d7/a0-a6
        bra.w   .after_stub

; Helper: Fopen(a4 or fallback a5) -> Fread(d5, d6) -> Fclose
.load_file:
        clr.w   -(a7)
        move.l  a4,-(a7)
        move.w  #61,-(a7)               ; Fopen
        trap    #1
        addq.l  #8,a7
        tst.w   d0
        bpl.s   .lf_ok
        clr.w   -(a7)
        move.l  a5,-(a7)
        move.w  #61,-(a7)
        trap    #1
        addq.l  #8,a7
        tst.w   d0
        bmi.s   .lf_rts
.lf_ok:
        move.w  d0,d7
        move.l  d5,-(a7)
        move.l  d6,-(a7)
        move.w  d7,-(a7)
        move.w  #63,-(a7)               ; Fread
        trap    #1
        lea     12(a7),a7
        move.w  d7,-(a7)
        move.w  #62,-(a7)               ; Fclose
        trap    #1
        addq.l  #4,a7
.lf_rts:
        rts

; Helper: Fopen(a4 or fallback a5) -> Fseek(d4, 0) -> Fread(d5, d6) -> Fclose (result in d0.l)
.load_file_off:
        clr.w   -(a7)
        move.l  a4,-(a7)
        move.w  #61,-(a7)               ; Fopen
        trap    #1
        addq.l  #8,a7
        tst.w   d0
        bpl.s   .lfo_ok
        clr.w   -(a7)
        move.l  a5,-(a7)
        move.w  #61,-(a7)
        trap    #1
        addq.l  #8,a7
        tst.w   d0
        bmi.s   .lfo_rts
.lfo_ok:
        move.w  d0,d7
        clr.w   -(a7)                   ; SEEK_SET
        move.w  d7,-(a7)
        move.l  d4,-(a7)
        move.w  #66,-(a7)               ; Fseek
        trap    #1
        lea     10(a7),a7
        tst.l   d0
        bmi.s   .lfo_close
        move.l  d5,-(a7)
        move.l  d6,-(a7)
        move.w  d7,-(a7)
        move.w  #63,-(a7)               ; Fread
        trap    #1
        lea     12(a7),a7
.lfo_close:
        move.l  d0,d4                   ; save Fread/Fseek result across Fclose
        move.w  d7,-(a7)
        move.w  #62,-(a7)               ; Fclose
        trap    #1
        addq.l  #4,a7
        move.l  d4,d0
.lfo_rts:
        rts

.probe_hw:
        lea     .hw_buf(pc),a2
        clr.l   (a2)+                   ; _MCH
        clr.l   (a2)+                   ; _VDO
        clr.l   (a2)+                   ; _CPU
        clr.l   (a2)+                   ; _SND
        clr.w   (a2)+                   ; hz60
        clr.w   (a2)+                   ; longframe
        clr.l   (a2)+                   ; phystop ($42e.l)
        lea     .hw_buf(pc),a2
        move.l  $5a0.w,d0
        beq.s   .no_jar
        movea.l d0,a0
.jar_lp:
        move.l  (a0)+,d1
        beq.s   .no_jar
        move.l  (a0)+,d2
        cmpi.l  #'_MCH',d1
        bne.s   .c_vdo
        move.l  d2,0(a2)
        bra.s   .jar_lp
.c_vdo: cmpi.l  #'_VDO',d1
        bne.s   .c_cpu
        move.l  d2,4(a2)
        bra.s   .jar_lp
.c_cpu: cmpi.l  #'_CPU',d1
        bne.s   .c_snd
        move.l  d2,8(a2)
        bra.s   .jar_lp
.c_snd: cmpi.l  #'_SND',d1
        bne.s   .jar_lp
        move.l  d2,12(a2)
        bra.s   .jar_lp
.no_jar:
        move.b  $ffff820a.w,d0
        btst    #1,d0                   ; bit 1 = 0 -> 60 Hz NTSC
        bne.s   .hz50
        move.w  #1,16(a2)
.hz50:  move.w  $59e.w,18(a2)
        move.l  $42e.w,20(a2)           ; phystop
        rts

.flush_030:
        move.w  sr,-(a7)
        move.w  #$2700,sr
        move.l  $10.w,a0
        move.l  $2c.w,a1
        movea.l a7,a2
        lea     .f_skip(pc),a3
        move.l  a3,$10.w
        move.l  a3,$2c.w
        dc.w    $4e7a,$0002             ; movec cacr,d0
        ori.w   #$0808,d0               ; clear I+D caches
        dc.w    $4e7b,$0002             ; movec d0,cacr
.f_skip:
        movea.l a2,a7
        move.l  a0,$10.w
        move.l  a1,$2c.w
        move.w  (a7)+,sr
        rts

.hw_buf:        dcb.b   24,0
.f19ste_path:   dc.b    'FILES\F19STE',0
.f19ste_alt:    dc.b    'F19STE',0
.f19sfx_path:   dc.b    'FILES\F19SFX',0
.f19sfx_alt:    dc.b    'F19SFX',0
.f19mus_path:   dc.b    'FILES\F19MUS',0
.f19mus_alt:    dc.b    'F19MUS',0
.f19mod_path:   dc.b    'FILES\F19MOD',0
.f19mod_alt:    dc.b    'F19MOD',0
.f19cam_path:   dc.b    'FILES\F19CAM',0
.f19cam_alt:    dc.b    'F19CAM',0
.f19car_path:   dc.b    'FILES\F19CAR',0
.f19car_alt:    dc.b    'F19CAR',0
.f23_path:      dc.b    'FILES\F23',0
.f23_alt:       dc.b    'F23',0
                even
.after_stub:
