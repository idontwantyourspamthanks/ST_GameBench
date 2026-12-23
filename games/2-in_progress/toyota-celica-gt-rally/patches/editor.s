; ---------------------------------------------------------------------------
; Toyota Celica GT Rally Enhanced — Visual ST-Low Track & Campaign Editor
; enhanced by dad_prg v1.1
;
; Pure 68000 GEMDOS/BIOS/XBIOS TOS program (works on 1 MB ST/STE/MegaSTE/TT/Falcon).
; Edits lossless CRG1 campaign files (1..10 stages, 500x32-byte $016ef6 segments).
;   - Live top-down 2D track map + elevation profile
;   - Full segment editor (curve, slope, width, F1-style co-driver notes, objects)
;   - Load / Save / Export Campaign Disk (CAMPAIGN\*.CRG or A:\*.CRG) with IEEE CRC-32
;   - Import Original Stage (read-only copy from FILES\ORIGSTG.DAT)
;   - Procedural stage generator matching Country (England / Mexico / Finland)
;   - Test Drive (F7 -> saves CAMPAIGN\_TEST.CRG & exits Pterm(42) to launch RALLY!)
; ---------------------------------------------------------------------------

MAX_STAGES      equ     10
SEG_COUNT       equ     500
SEG_SIZE        equ     32
STG_DATA_SZ     equ     16000
STG_META_SZ     equ     32
STG_REC_SZ      equ     16032
HDR_SZ          equ     64

        section text

start:
        movea.l 4(sp),a5
        move.l  $c(a5),d0
        add.l   $14(a5),d0
        add.l   $1c(a5),d0
        add.l   #$2000,d0               ; 8 KB stack
        lea     (a5,d0.l),sp
        move.l  d0,-(sp)
        move.l  a5,-(sp)
        clr.w   -(sp)
        move.w  #$4a,-(sp)              ; Mshrink
        trap    #1
        lea     12(sp),sp

        ; Detect _VDO for Falcon ST-Low safety
        pea     ed_detect_vdo(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp

        ; Ensure ST-Low 320x200 16-col
        cmpi.l  #$00030000,ed_vdo
        bne.s   .non_fal
        move.w  #-1,-(sp)
        move.w  #88,-(sp)
        trap    #14
        addq.l  #4,sp
        andi.w  #$0030,d0
        ori.w   #$0082,d0
        btst    #4,d0
        beq.s   .fs
        ori.w   #$0100,d0
.fs:    move.w  d0,-(sp)
        move.w  #3,-(sp)
        move.l  #-1,-(sp)
        move.l  #-1,-(sp)
        move.w  #5,-(sp)
        trap    #14
        lea     14(sp),sp
        bra.s   .rez_ok
.non_fal:
        clr.w   -(sp)
        move.l  #-1,-(sp)
        move.l  #-1,-(sp)
        move.w  #5,-(sp)
        trap    #14
        lea     12(sp),sp
.rez_ok:
        ; Get screen base (Logbase)
        move.w  #3,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,ed_scr

        ; Set crisp 16-color rally editor palette
        bsr.w   ed_set_pal

        ; Build CRC-32 table & 256-entry sin table
        bsr.w   crc_init
        bsr.w   init_trig

        ; Initialize a fresh default campaign (1 stage, England, Clear)
        bsr.w   ed_init_default

        ; Ensure CAMPAIGN folder exists (ignore error if already exists)
        pea     dir_camp(pc)
        move.w  #$39,-(sp)              ; Dcreate
        trap    #1
        addq.l  #6,sp

; ---------------------------------------------------------------------------
; Main Editor Loop
; ---------------------------------------------------------------------------
main_loop:
        bsr.w   draw_editor
.ml_key:
        move.w  #2,-(sp)
        move.w  #2,-(sp)                ; Bconin(CON)
        trap    #13
        addq.l  #4,sp
        move.l  d0,d1
        swap    d1                      ; d1.b = scancode, d0.b = ASCII

        ; Check Shift state (Kbshift(-1) bit 0 or 1)
        movem.l d0-d1,-(sp)
        move.w  #-1,-(sp)
        move.w  #11,-(sp)               ; Kbshift
        trap    #13
        addq.l  #4,sp
        andi.w  #$03,d0
        move.w  d0,ed_shift
        movem.l (sp)+,d0-d1

        ; Function keys & navigation (scancodes)
        cmpi.b  #$3b,d1                 ; F1 -> Help
        beq.w   do_help
        cmpi.b  #$3c,d1                 ; F2 -> Campaign / Stage Settings
        beq.w   do_settings
        cmpi.b  #$3d,d1                 ; F3 -> Load Campaign
        beq.w   do_load
        cmpi.b  #$3e,d1                 ; F4 -> Save / Export Campaign Disk
        beq.w   do_save
        cmpi.b  #$3f,d1                 ; F5 -> Import Original Stage (read-only!)
        beq.w   do_import_orig
        cmpi.b  #$40,d1                 ; F6 -> Generate Random Stage
        beq.w   do_gen_stage
        cmpi.b  #$41,d1                 ; F7 -> Test Drive!
        beq.w   do_test_drive
        cmpi.b  #$44,d1                 ; F10 -> Exit
        beq.w   do_exit
        cmpi.b  #$01,d1                 ; ESC -> Exit
        beq.w   do_exit

        cmpi.b  #$4b,d1                 ; Left -> seg - 1 (-10 shift)
        beq.w   do_seg_dec
        cmpi.b  #$48,d1                 ; Up -> seg - 1
        beq.w   do_seg_dec
        cmpi.b  #$4d,d1                 ; Right -> seg + 1 (+10 shift)
        beq.w   do_seg_inc
        cmpi.b  #$50,d1                 ; Down -> seg + 1
        beq.w   do_seg_inc
        cmpi.b  #$47,d1                 ; Clr/Home -> seg 0
        beq.w   do_seg_home

        ; ASCII commands
        cmpi.b  #'[',d0
        beq.w   do_seg_m25
        cmpi.b  #']',d0
        beq.w   do_seg_p25
        cmpi.b  #'q',d0
        beq.w   do_curve_dec
        cmpi.b  #'Q',d0
        beq.w   do_curve_dec
        cmpi.b  #'w',d0
        beq.w   do_curve_inc
        cmpi.b  #'W',d0
        beq.w   do_curve_inc
        cmpi.b  #'e',d0
        beq.w   do_curve_zero
        cmpi.b  #'E',d0
        beq.w   do_curve_zero
        cmpi.b  #'a',d0
        beq.w   do_slope_dec
        cmpi.b  #'A',d0
        beq.w   do_slope_dec
        cmpi.b  #'s',d0
        beq.w   do_slope_inc
        cmpi.b  #'S',d0
        beq.w   do_slope_inc
        cmpi.b  #'z',d0
        beq.w   do_width_dec
        cmpi.b  #'Z',d0
        beq.w   do_width_dec
        cmpi.b  #'x',d0
        beq.w   do_width_inc
        cmpi.b  #'X',d0
        beq.w   do_width_inc
        cmpi.b  #'f',d0
        beq.w   do_set_finish
        cmpi.b  #'F',d0
        beq.w   do_set_finish
        cmpi.b  #'o',d0
        beq.w   do_obj_cycle
        cmpi.b  #'O',d0
        beq.w   do_obj_cycle
        cmpi.b  #'p',d0
        beq.w   do_obj_clear
        cmpi.b  #'P',d0
        beq.w   do_obj_clear
        cmpi.b  #'g',d0
        beq.w   do_pop_scenery
        cmpi.b  #'G',d0
        beq.w   do_pop_scenery
        cmpi.b  #'n',d0
        beq.w   do_next_stg
        cmpi.b  #'N',d0
        beq.w   do_next_stg
        cmpi.b  #'b',d0
        beq.w   do_prev_stg
        cmpi.b  #'B',d0
        beq.w   do_prev_stg
        cmpi.b  #'.',d0
        beq.w   do_note_then
        cmpi.b  #'0',d0
        blo.w   .ml_key
        cmpi.b  #'6',d0
        bhi.w   .ml_key
        bra.w   do_note_digit

; ---------------------------------------------------------------------------
; Segment Navigation & Edits
; ---------------------------------------------------------------------------
do_seg_dec:
        moveq   #1,d0
        tst.w   ed_shift
        beq.s   .sd1
        moveq   #10,d0
.sd1:   sub.w   d0,ed_seg
        bpl.w   main_loop
        clr.w   ed_seg
        bra.w   main_loop

do_seg_inc:
        moveq   #1,d0
        tst.w   ed_shift
        beq.s   .si1
        moveq   #10,d0
.si1:   add.w   d0,ed_seg
        cmpi.w  #SEG_COUNT-1,ed_seg
        bls.w   main_loop
        move.w  #SEG_COUNT-1,ed_seg
        bra.w   main_loop

do_seg_m25:
        subi.w  #25,ed_seg
        bpl.w   main_loop
        clr.w   ed_seg
        bra.w   main_loop

do_seg_p25:
        addi.w  #25,ed_seg
        cmpi.w  #SEG_COUNT-1,ed_seg
        bls.w   main_loop
        move.w  #SEG_COUNT-1,ed_seg
        bra.w   main_loop

do_seg_home:
        clr.w   ed_seg
        bra.w   main_loop

do_curve_dec:
        moveq   #-16,d2
        bra.s   apply_curve
do_curve_inc:
        moveq   #16,d2
apply_curve:
        bsr.w   cur_seg_ptr
        move.w  (a0),d0
        add.w   d2,d0
        cmpi.w  #-156,d0
        bge.s   .ck_hi
        move.w  #-156,d0
.ck_hi: cmpi.w  #156,d0
        ble.s   .ok
        move.w  #156,d0
.ok:    move.w  d0,(a0)
        ; Shift held: paint 8 segments forward for smooth corners!
        tst.w   ed_shift
        beq.w   main_loop
        move.w  ed_seg,d3
        moveq   #6,d7
.cp_lp: addq.w  #1,d3
        cmpi.w  #SEG_COUNT,d3
        bhs.w   main_loop
        lea     32(a0),a0
        move.w  d0,(a0)
        dbra    d7,.cp_lp
        bra.w   main_loop

do_curve_zero:
        bsr.w   cur_seg_ptr
        clr.w   (a0)
        bra.w   main_loop

do_slope_dec:
        moveq   #-8,d2
        bra.s   apply_slope
do_slope_inc:
        moveq   #8,d2
apply_slope:
        bsr.w   cur_seg_ptr
        move.w  4(a0),d0
        add.w   d2,d0
        cmpi.w  #-120,d0
        bge.s   .sk_hi
        move.w  #-120,d0
.sk_hi: cmpi.w  #120,d0
        ble.s   .sok
        move.w  #120,d0
.sok:   move.w  d0,4(a0)
        tst.w   ed_shift
        beq.w   main_loop
        move.w  ed_seg,d3
        moveq   #6,d7
.sp_lp: addq.w  #1,d3
        cmpi.w  #SEG_COUNT,d3
        bhs.w   main_loop
        lea     32(a0),a0
        move.w  d0,4(a0)
        dbra    d7,.sp_lp
        bra.w   main_loop

do_width_dec:
        bsr.w   cur_seg_ptr
        move.w  2(a0),d0
        subq.w  #4,d0
        cmpi.w  #60,d0
        bge.s   .wd
        moveq   #60,d0
.wd:    move.w  d0,2(a0)
        bra.w   main_loop

do_width_inc:
        bsr.w   cur_seg_ptr
        move.w  2(a0),d0
        addq.w  #4,d0
        cmpi.w  #140,d0
        ble.s   .wi
        move.w  #140,d0
.wi:    move.w  d0,2(a0)
        bra.w   main_loop

do_set_finish:
        move.w  ed_seg,d0
        cmpi.w  #50,d0
        bge.s   .f1
        moveq   #50,d0
.f1:    cmpi.w  #480,d0
        ble.s   .f2
        move.w  #480,d0
.f2:    bsr.w   cur_stage_ptr
        move.w  d0,$14(a0)
        bra.w   main_loop

; Co-driver pacenotes (exact F1 editor encoding: low nib call1, bit3=Then, hi nib call2)
do_note_then:
        bsr.w   cur_seg_ptr
        tst.b   6(a0)
        beq.w   main_loop
        bchg.b  #3,6(a0)
        bra.w   main_loop

do_note_digit:
        subi.b  #'0',d0
        bsr.w   cur_seg_ptr
        tst.b   d0
        bne.s   .nd_nz
        clr.b   6(a0)
        bra.w   main_loop
.nd_nz:
        btst.b  #3,6(a0)
        bne.s   .nd_c2
        move.b  d0,6(a0)
        bra.w   main_loop
.nd_c2:
        move.b  6(a0),d1
        andi.b  #$0f,d1
        lsl.b   #4,d0
        or.b    d1,d0
        move.b  d0,6(a0)
        bra.w   main_loop

do_obj_cycle:
        bsr.w   cur_seg_ptr
        move.w  8(a0),d0
        addq.w  #1,d0
        bsr.w   eff_country
        moveq   #14,d1
        tst.w   d2
        beq.s   .oc_m
        moveq   #9,d1
.oc_m:  cmp.w   d1,d0
        ble.s   .oc_ok
        moveq   #-1,d0
.oc_ok: move.w  d0,8(a0)
        tst.w   d0
        bmi.s   .oc_clr
        move.w  #-400,10(a0)            ; left side roadside angle
        move.w  #125,12(a0)             ; distance
        bra.w   main_loop
.oc_clr:
        clr.l   10(a0)
        bra.w   main_loop

do_obj_clear:
        bsr.w   cur_seg_ptr
        move.w  #-1,8(a0)
        clr.l   10(a0)
        move.w  #-1,14(a0)
        clr.l   16(a0)
        move.w  #-1,20(a0)
        clr.l   22(a0)
        move.w  #-1,26(a0)
        clr.l   28(a0)
        bra.w   main_loop

do_pop_scenery:
        bsr.w   cur_stage_ptr
        movea.l a0,a4
        lea     $20(a4),a0
        bsr.w   eff_country             ; d2 = country
        move.w  d2,d6
        bsr.w   fill_scenery
        bra.w   main_loop

do_next_stg:
        move.w  ed_cur_stg,d0
        addq.w  #1,d0
        cmp.w   ed_num_stg,d0
        bhs.w   main_loop
        move.w  d0,ed_cur_stg
        clr.w   ed_seg
        bra.w   main_loop

do_prev_stg:
        tst.w   ed_cur_stg
        beq.w   main_loop
        subq.w  #1,ed_cur_stg
        clr.w   ed_seg
        bra.w   main_loop

do_exit:
        clr.w   -(sp)
        trap    #1                      ; Pterm(0) -> back to RUNME.TOS menu

; ---------------------------------------------------------------------------
; F1: Help Screen
; ---------------------------------------------------------------------------
do_help:
        lea     txt_help(pc),a0
        bsr.w   con_puts
        move.w  #2,-(sp)
        move.w  #2,-(sp)
        trap    #13
        addq.l  #4,sp
        bra.w   main_loop

; ---------------------------------------------------------------------------
; F2: Campaign & Stage Settings
; ---------------------------------------------------------------------------
do_settings:
        moveq   #0,d6                   ; row 0..6
.st_draw:
        lea     txt_set_hdr(pc),a0
        bsr.w   con_puts
        ; Row 0: Title
        moveq   #0,d5
        bsr.w   .st_cur
        lea     txt_s_title(pc),a0
        bsr.w   con_puts
        lea     ed_title(pc),a0
        bsr.w   con_puts
        lea     txt_crlf(pc),a0
        bsr.w   con_puts
        ; Row 1: Campaign Country
        moveq   #1,d5
        bsr.w   .st_cur
        lea     txt_s_country(pc),a0
        bsr.w   con_puts
        moveq   #0,d0
        move.b  ed_country(pc),d0
        bsr.w   put_country_name
        lea     txt_crlf(pc),a0
        bsr.w   con_puts
        ; Row 2: Campaign Weather
        moveq   #2,d5
        bsr.w   .st_cur
        lea     txt_s_wx(pc),a0
        bsr.w   con_puts
        moveq   #0,d0
        move.b  ed_weather(pc),d0
        bsr.w   put_wx_name
        lea     txt_crlf(pc),a0
        bsr.w   con_puts
        ; Row 3: Stage Name
        moveq   #3,d5
        bsr.w   .st_cur
        lea     txt_s_sname(pc),a0
        bsr.w   con_puts
        bsr.w   cur_stage_ptr
        bsr.w   con_puts
        lea     txt_crlf(pc),a0
        bsr.w   con_puts
        ; Row 4: Stage Country Override
        moveq   #4,d5
        bsr.w   .st_cur
        lea     txt_s_sc(pc),a0
        bsr.w   con_puts
        bsr.w   cur_stage_ptr
        moveq   #0,d0
        move.b  $16(a0),d0
        cmpi.b  #$ff,d0
        bne.s   .sc_ov
        lea     txt_inherit(pc),a0
        bsr.w   con_puts
        bra.s   .sc_nl
.sc_ov: bsr.w   put_country_name
.sc_nl: lea     txt_crlf(pc),a0
        bsr.w   con_puts
        ; Row 5: Stage Weather Override
        moveq   #5,d5
        bsr.w   .st_cur
        lea     txt_s_sw(pc),a0
        bsr.w   con_puts
        bsr.w   cur_stage_ptr
        moveq   #0,d0
        move.b  $17(a0),d0
        cmpi.b  #$ff,d0
        bne.s   .sw_ov
        lea     txt_inherit(pc),a0
        bsr.w   con_puts
        bra.s   .sw_nl
.sw_ov: bsr.w   put_wx_name
.sw_nl: lea     txt_crlf(pc),a0
        bsr.w   con_puts
        ; Row 6: Add / Delete Stage info
        moveq   #6,d5
        bsr.w   .st_cur
        lea     txt_s_add(pc),a0
        bsr.w   con_puts
        move.w  ed_cur_stg(pc),d0
        addq.w  #1,d0
        bsr.w   put_u16_3
        move.w  #'/',-(sp)
        move.w  #2,-(sp)
        trap    #1
        addq.l  #4,sp
        move.w  ed_num_stg(pc),d0
        bsr.w   put_u16_3
        lea     txt_set_ftr(pc),a0
        bsr.w   con_puts
        bra.s   .st_key

.st_cur:
        lea     txt_cur_on(pc),a0
        cmp.w   d5,d6
        beq.s   .stc
        lea     txt_cur_off(pc),a0
.stc:   bra.w   con_puts

.st_key:
        move.w  #2,-(sp)
        move.w  #2,-(sp)
        trap    #13
        addq.l  #4,sp
        move.l  d0,d1
        swap    d1
        cmpi.b  #$01,d1                 ; ESC
        beq.w   main_loop
        cmpi.b  #$48,d1                 ; Up
        beq.s   .st_up
        cmpi.b  #$50,d1                 ; Down
        beq.s   .st_dn
        cmpi.b  #'a',d0
        beq.w   .st_add_stg
        cmpi.b  #'A',d0
        beq.w   .st_add_stg
        cmpi.b  #'d',d0
        beq.w   .st_del_stg
        cmpi.b  #'D',d0
        beq.w   .st_del_stg
        cmpi.b  #$0d,d0                 ; Return
        beq.s   .st_act
        cmpi.b  #' ',d0                 ; Space
        beq.s   .st_act
        cmpi.b  #$4d,d1                 ; Right
        beq.s   .st_act
        bra.s   .st_key
.st_up: subq.w  #1,d6
        bpl.w   .st_draw
        moveq   #6,d6
        bra.w   .st_draw
.st_dn: addq.w  #1,d6
        cmpi.w  #7,d6
        blt.w   .st_draw
        moveq   #0,d6
        bra.w   .st_draw
.st_act:
        tst.w   d6
        beq.s   .st_ed_title
        cmpi.w  #1,d6
        beq.s   .st_cyc_c
        cmpi.w  #2,d6
        beq.s   .st_cyc_w
        cmpi.w  #3,d6
        beq.s   .st_ed_sname
        cmpi.w  #4,d6
        beq.s   .st_cyc_sc
        cmpi.w  #5,d6
        beq.w   .st_cyc_sw
        bra.w   .st_add_stg
.st_ed_title:
        lea     txt_prompt_str(pc),a0
        bsr.w   con_puts
        lea     ed_title(pc),a0
        moveq   #23,d7
        bsr.w   read_line
        bra.w   .st_draw
.st_ed_sname:
        lea     txt_prompt_str(pc),a0
        bsr.w   con_puts
        bsr.w   cur_stage_ptr
        moveq   #19,d7
        bsr.w   read_line
        bra.w   .st_draw
.st_cyc_c:
        addq.b  #1,ed_country
        cmpi.b  #2,ed_country
        bls.w   .st_draw
        clr.b   ed_country
        bra.w   .st_draw
.st_cyc_w:
        addq.b  #1,ed_weather
        cmpi.b  #5,ed_weather
        bls.w   .st_draw
        clr.b   ed_weather
        bra.w   .st_draw
.st_cyc_sc:
        bsr.w   cur_stage_ptr
        move.b  $16(a0),d0
        cmpi.b  #$ff,d0
        beq.s   .sc0
        addq.b  #1,d0
        cmpi.b  #2,d0
        bls.s   .sc_st
        moveq   #-1,d0
        bra.s   .sc_st
.sc0:   moveq   #0,d0
.sc_st: move.b  d0,$16(a0)
        bra.w   .st_draw
.st_cyc_sw:
        bsr.w   cur_stage_ptr
        move.b  $17(a0),d0
        cmpi.b  #$ff,d0
        beq.s   .sw0
        addq.b  #1,d0
        cmpi.b  #5,d0
        bls.s   .sw_st
        moveq   #-1,d0
        bra.s   .sw_st
.sw0:   moveq   #0,d0
.sw_st: move.b  d0,$17(a0)
        bra.w   .st_draw
.st_add_stg:
        cmpi.w  #MAX_STAGES,ed_num_stg
        bhs.w   .st_draw
        move.w  ed_num_stg,d0
        move.w  d0,ed_cur_stg
        addq.w  #1,ed_num_stg
        bsr.w   cur_stage_ptr
        lea     txt_new_stg(pc),a1
        bsr.w   copy_str_20
        move.w  #240,$14(a0)
        move.b  #$ff,$16(a0)
        move.b  #$ff,$17(a0)
        move.b  #2,$18(a0)
        bsr.w   eff_country
        move.w  d2,d6
        lea     $20(a0),a0
        bsr.w   gen_random_stage
        bra.w   .st_draw
.st_del_stg:
        cmpi.w  #1,ed_num_stg
        bls.w   .st_draw
        subq.w  #1,ed_num_stg
        move.w  ed_cur_stg,d0
        cmp.w   ed_num_stg,d0
        blo.w   .st_draw
        move.w  ed_num_stg,d0
        subq.w  #1,d0
        move.w  d0,ed_cur_stg
        bra.w   .st_draw

; ---------------------------------------------------------------------------
; F3: Load Campaign (CAMPAIGN\*.CRG or A:\*.CRG)
; ---------------------------------------------------------------------------
do_load:
        clr.b   ed_drv
.ld_scan:
        moveq   #0,d6
        clr.w   ld_cnt
        pea     ed_dta(pc)
        move.w  #$1a,-(sp)
        trap    #1
        addq.l  #6,sp
        lea     pat_hd(pc),a0
        tst.b   ed_drv
        beq.s   .ld_fs
        lea     pat_fl(pc),a0
.ld_fs: clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$4e,-(sp)
        trap    #1
        addq.l  #8,sp
.ld_sl: tst.w   d0
        bne.s   .ld_sd
        cmpi.w  #8,ld_cnt
        bhs.s   .ld_sd
        lea     ld_paths(pc),a2
        move.w  ld_cnt(pc),d0
        lsl.w   #5,d0                   ; 32 B/path
        adda.w  d0,a2
        lea     pfx_hd(pc),a0
        tst.b   ed_drv
        beq.s   .ld_pf
        lea     pfx_fl(pc),a0
.ld_pf: movea.l a2,a1
.lp1:   move.b  (a0)+,d0
        beq.s   .lp2
        move.b  d0,(a1)+
        bra.s   .lp1
.lp2:   lea     ed_dta+30(pc),a0
.lp3:   move.b  (a0)+,d0
        move.b  d0,(a1)+
        bne.s   .lp3
        addq.w  #1,ld_cnt
        move.w  #$4f,-(sp)
        trap    #1
        addq.l  #2,sp
        bra.s   .ld_sl
.ld_sd:
        lea     txt_ld_hdr(pc),a0
        bsr.w   con_puts
        lea     txt_src_hd(pc),a0
        tst.b   ed_drv
        beq.s   .ld_ps
        lea     txt_src_fl(pc),a0
.ld_ps: bsr.w   con_puts
        lea     txt_crlf(pc),a0
        bsr.w   con_puts
        tst.w   ld_cnt
        bne.s   .ld_list
        lea     txt_no_crg(pc),a0
        bsr.w   con_puts
        bra.s   .ld_ftr
.ld_list:
        moveq   #0,d5
.ld_dl: cmp.w   ld_cnt(pc),d5
        bhs.s   .ld_ftr
        lea     txt_cur_on(pc),a0
        cmp.w   d5,d6
        beq.s   .ld_c
        lea     txt_cur_off(pc),a0
.ld_c:  bsr.w   con_puts
        lea     ld_paths(pc),a0
        move.w  d5,d0
        lsl.w   #5,d0
        adda.w  d0,a0
        bsr.w   con_puts
        lea     txt_crlf(pc),a0
        bsr.w   con_puts
        addq.w  #1,d5
        bra.s   .ld_dl
.ld_ftr:
        lea     txt_ld_ftr(pc),a0
        bsr.w   con_puts
.ld_key:
        move.w  #2,-(sp)
        move.w  #2,-(sp)
        trap    #13
        addq.l  #4,sp
        move.l  d0,d1
        swap    d1
        cmpi.b  #$01,d1
        beq.w   main_loop
        cmpi.b  #'d',d0
        beq.s   .ld_sw
        cmpi.b  #'D',d0
        beq.s   .ld_sw
        tst.w   ld_cnt
        beq.s   .ld_key
        cmpi.b  #$48,d1
        beq.s   .ld_up
        cmpi.b  #$50,d1
        beq.s   .ld_dn
        cmpi.b  #$0d,d0
        beq.s   .ld_open
        cmpi.b  #' ',d0
        beq.s   .ld_open
        bra.s   .ld_key
.ld_sw: eori.b  #1,ed_drv
        bra.w   .ld_scan
.ld_up: subq.w  #1,d6
        bpl.w   .ld_sd
        move.w  ld_cnt(pc),d6
        subq.w  #1,d6
        bra.w   .ld_sd
.ld_dn: addq.w  #1,d6
        cmp.w   ld_cnt(pc),d6
        blt.w   .ld_sd
        moveq   #0,d6
        bra.w   .ld_sd
.ld_open:
        lea     ld_paths(pc),a0
        move.w  d6,d0
        lsl.w   #5,d0
        adda.w  d0,a0
        bsr.w   load_crg_file
        bra.w   main_loop

; ---------------------------------------------------------------------------
; F4: Save / Export Campaign Disk (CAMPAIGN\<NAME>.CRG or A:\<NAME>.CRG)
; ---------------------------------------------------------------------------
do_save:
        lea     txt_sv_hdr(pc),a0
        bsr.w   con_puts
.sv_key:
        move.w  #2,-(sp)
        move.w  #2,-(sp)
        trap    #13
        addq.l  #4,sp
        move.l  d0,d1
        swap    d1
        cmpi.b  #$01,d1
        beq.w   main_loop
        cmpi.b  #'1',d0
        beq.s   .sv_hd
        cmpi.b  #'2',d0
        beq.s   .sv_fl
        bra.s   .sv_key
.sv_hd: lea     pfx_hd(pc),a0
        bra.s   .sv_ask
.sv_fl: lea     pfx_fl(pc),a0
.sv_ask:
        lea     sv_path(pc),a1
.sp1:   move.b  (a0)+,d0
        beq.s   .sp2
        move.b  d0,(a1)+
        bra.s   .sp1
.sp2:   lea     txt_sv_name(pc),a0
        bsr.w   con_puts
        lea     ed_fname(pc),a0
        moveq   #8,d7
        bsr.w   read_line
        ; Build full path: pfx + ed_fname + ".CRG"
        lea     ed_fname(pc),a0
        tst.b   (a0)
        bne.s   .sp3
        lea     def_fname(pc),a0
.sp3:   move.b  (a0)+,d0
        beq.s   .sp4
        move.b  d0,(a1)+
        bra.s   .sp3
.sp4:   move.b  #'.',(a1)+
        move.b  #'C',(a1)+
        move.b  #'R',(a1)+
        move.b  #'G',(a1)+
        clr.b   (a1)
        lea     sv_path(pc),a0
        bsr.w   save_crg_file
        bra.w   main_loop

; ---------------------------------------------------------------------------
; F5: Import Original Stage (READ-ONLY copy from FILES\ORIGSTG.DAT)
; ---------------------------------------------------------------------------
do_import_orig:
        lea     txt_imp_hdr(pc),a0
        bsr.w   con_puts
.im_key:
        move.w  #2,-(sp)
        move.w  #2,-(sp)
        trap    #13
        addq.l  #4,sp
        move.l  d0,d1
        swap    d1
        cmpi.b  #$01,d1
        beq.w   main_loop
        subi.b  #'1',d0
        cmpi.b  #2,d0
        bhi.s   .im_key
        andi.w  #3,d0
        move.w  d0,d6                   ; 0=England, 1=Mexico, 2=Finland
        ; Open FILES\ORIGSTG.DAT (read-only!)
        clr.w   -(sp)
        pea     orig_tpl_path(pc)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .im_missing
        move.w  d0,d7
        move.l  d6,d0
        mulu.w  #STG_DATA_SZ,d0
        clr.w   -(sp)                   ; SEEK_SET
        move.w  d7,-(sp)
        move.l  d0,-(sp)
        move.w  #$42,-(sp)
        trap    #1
        lea     10(sp),sp
        bsr.w   cur_stage_ptr
        move.b  d6,$16(a0)              ; set stage country to imported country
        move.w  #300,$14(a0)
        lea     $20(a0),a1
        move.l  a1,-(sp)
        move.l  #STG_DATA_SZ,-(sp)
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        lea     txt_imp_ok(pc),a0
        bsr.w   con_puts
        bra.s   .im_wait
.im_missing:
        lea     txt_imp_err(pc),a0
        bsr.w   con_puts
.im_wait:
        move.w  #2,-(sp)
        move.w  #2,-(sp)
        trap    #13
        addq.l  #4,sp
        bra.w   main_loop

; ---------------------------------------------------------------------------
; F6: Generate Fresh Random Stage
; ---------------------------------------------------------------------------
do_gen_stage:
        bsr.w   cur_stage_ptr
        movea.l a0,a4
        bsr.w   eff_country
        move.w  d2,d6
        lea     $20(a4),a0
        bsr.w   gen_random_stage
        bra.w   main_loop

; ---------------------------------------------------------------------------
; F7: Test Drive! Save active stage to CAMPAIGN\_TEST.CRG & Pterm(42)
; ---------------------------------------------------------------------------
do_test_drive:
        bsr.w   save_test_crg
        tst.w   d0
        bmi.w   main_loop
        move.w  #42,-(sp)               ; exit 42 tells RUNME.TOS to launch _TEST.CRG!
        move.w  #$4c,-(sp)              ; Pterm
        trap    #1

; ---------------------------------------------------------------------------
; Drawing: Top-Down Track Map + Elevation Profile + Right-Pane VT-52 HUD
; ---------------------------------------------------------------------------
draw_editor:
        ; Clear screen (VT-52 ESC E)
        lea     txt_cls(pc),a0
        bsr.w   con_puts

        ; Top banner (row 0)
        lea     txt_top_bar(pc),a0
        bsr.w   con_puts

        ; Draw map border box & elevation border box directly on ST-Low screen
        bsr.w   draw_map_frame
        bsr.w   draw_track_map
        bsr.w   draw_elev_profile

        ; Right pane VT-52 info (col 20)
        lea     txt_rp_pos(pc),a0
        bsr.w   con_puts
        lea     ed_title(pc),a0
        moveq   #19,d7
        bsr.w   con_puts_n

        ; Stage & Country
        lea     txt_rp_stg(pc),a0
        bsr.w   con_puts
        move.w  ed_cur_stg(pc),d0
        addq.w  #1,d0
        bsr.w   put_u16_2
        move.w  #'/',-(sp)
        move.w  #2,-(sp)
        trap    #1
        addq.l  #4,sp
        move.w  ed_num_stg(pc),d0
        bsr.w   put_u16_2

        lea     txt_rp_cty(pc),a0
        bsr.w   con_puts
        bsr.w   eff_country
        move.w  d2,d0
        bsr.w   put_country_short

        lea     txt_rp_wx(pc),a0
        bsr.w   con_puts
        bsr.w   eff_weather
        move.w  d2,d0
        bsr.w   put_wx_short

        lea     txt_rp_fin(pc),a0
        bsr.w   con_puts
        bsr.w   cur_stage_ptr
        move.w  $14(a0),d0
        bsr.w   put_u16_3

        ; Current segment inspector
        lea     txt_rp_seg(pc),a0
        bsr.w   con_puts
        move.w  ed_seg(pc),d0
        bsr.w   put_u16_3

        bsr.w   cur_seg_ptr
        movea.l a0,a4

        lea     txt_rp_crv(pc),a0
        bsr.w   con_puts
        move.w  (a4),d0
        bsr.w   put_s16_3

        lea     txt_rp_slp(pc),a0
        bsr.w   con_puts
        move.w  4(a4),d0
        bsr.w   put_s16_3

        lea     txt_rp_wid(pc),a0
        bsr.w   con_puts
        move.w  2(a4),d0
        bsr.w   put_u16_3

        lea     txt_rp_nt(pc),a0
        bsr.w   con_puts
        move.b  6(a4),d0
        bsr.w   put_note_short

        lea     txt_rp_obj(pc),a0
        bsr.w   con_puts
        moveq   #0,d1
        tst.w   8(a4)
        bmi.s   .o1
        addq.w  #1,d1
.o1:    tst.w   14(a4)
        bmi.s   .o2
        addq.w  #1,d1
.o2:    tst.w   20(a4)
        bmi.s   .o3
        addq.w  #1,d1
.o3:    tst.w   26(a4)
        bmi.s   .o4
        addq.w  #1,d1
.o4:    move.w  d1,d0
        bsr.w   put_u16_2

        ; Bottom function key bar (rows 23..24)
        lea     txt_bot_bar(pc),a0
        bsr.w   con_puts
        rts

; Draw clean white/cyan frames for Map (x=4..148, y=20..144) & Elev (x=4..148, y=152..178)
draw_map_frame:
        moveq   #2,d2                   ; color 2 (light blue)
        move.w  #4,d0
        move.w  #20,d1
.mf_top:
        bsr.w   plot_px
        addq.w  #1,d0
        cmpi.w  #148,d0
        bls.s   .mf_top
        move.w  #4,d0
        move.w  #144,d1
.mf_bot:
        bsr.w   plot_px
        addq.w  #1,d0
        cmpi.w  #148,d0
        bls.s   .mf_bot
        move.w  #4,d0
        move.w  #20,d1
.mf_l:  bsr.w   plot_px
        addq.w  #1,d1
        cmpi.w  #144,d1
        bls.s   .mf_l
        move.w  #148,d0
        move.w  #20,d1
.mf_r:  bsr.w   plot_px
        addq.w  #1,d1
        cmpi.w  #144,d1
        bls.s   .mf_r
        ; Elev midline y=165
        moveq   #2,d2
        move.w  #4,d0
        move.w  #165,d1
.el_m:  bsr.w   plot_px
        addq.w  #2,d0
        cmpi.w  #148,d0
        bls.s   .el_m
        rts

; Integrate curvature +0x00.w into 2D track points, auto-scale to (x=10..142, y=26..138)
draw_track_map:
        bsr.w   cur_stage_ptr
        move.w  $14(a0),d7              ; finish_seg
        lea     $20(a0),a4              ; segment base
        lea     map_xs,a2
        lea     map_ys,a3

        clr.l   map_cur_x
        clr.l   map_cur_y
        moveq   #0,d0                   ; x (8.8 fixed)
        moveq   #0,d1                   ; y (8.8 fixed)
        moveq   #0,d2                   ; heading (0..255)
        move.l  #0,d3                   ; min_x
        move.l  #0,d4                   ; max_x
        move.l  #0,d5                   ; min_y
        move.l  #0,d6                   ; max_y
        moveq   #0,d0
        move.w  #0,map_i
.tm_int:
        move.w  map_i(pc),d0
        add.w   d0,d0
        move.w  d3,-(sp)
        move.w  d4,-(sp)
        ; Store raw x,y in words (scaled >>4)
        move.l  map_cur_x(pc),d3
        move.l  map_cur_y(pc),d4
        move.l  d3,d0
        asr.l   #4,d0
        move.w  d0,(a2)+
        move.l  d4,d0
        asr.l   #4,d0
        move.w  d0,(a3)+
        ; Update heading from curvature
        move.w  map_i(pc),d0
        lsl.w   #5,d0
        move.w  (a4,d0.w),d0            ; curve (-156..156)
        asr.w   #4,d0                   ; ~ -9..+9
        add.w   d0,d2
        andi.w  #$00ff,d2
        ; Advance x += sin(h), y -= cos(h)
        lea     sin_tbl(pc),a1
        move.b  (a1,d2.w),d0
        ext.w   d0
        ext.l   d0
        add.l   d0,d3
        move.w  d2,d0
        addi.w  #64,d0
        andi.w  #$00ff,d0
        move.b  (a1,d0.w),d0
        ext.w   d0
        ext.l   d0
        sub.l   d0,d4
        move.l  d3,map_cur_x
        move.l  d4,map_cur_y
        move.w  (sp)+,d4
        move.w  (sp)+,d3
        ; Next segment
        addq.w  #1,map_i
        move.w  map_i(pc),d0
        cmp.w   d7,d0
        bls.s   .tm_int

        ; Wait: use simpler bbox scan over map_xs/map_ys[0..finish_seg]
        lea     map_xs,a2
        lea     map_ys,a3
        move.w  (a2),d3                 ; min_x
        move.w  d3,d4                   ; max_x
        move.w  (a3),d5                 ; min_y
        move.w  d5,d6                   ; max_y
        move.w  d7,d0
.bb_l:  move.w  (a2)+,d1
        cmp.w   d3,d1
        bge.s   .b1
        move.w  d1,d3
.b1:    cmp.w   d4,d1
        ble.s   .b2
        move.w  d1,d4
.b2:    move.w  (a3)+,d1
        cmp.w   d5,d1
        bge.s   .b3
        move.w  d1,d5
.b3:    cmp.w   d6,d1
        ble.s   .b4
        move.w  d1,d6
.b4:    dbra    d0,.bb_l

        ; Compute span & midpoint
        move.w  d4,d0
        sub.w   d3,d0                   ; span_x
        move.w  d6,d1
        sub.w   d5,d1                   ; span_y
        cmp.w   d1,d0
        bge.s   .sp_ok
        move.w  d1,d0                   ; max span
.sp_ok: cmpi.w  #10,d0
        bge.s   .sp_nz
        moveq   #10,d0
.sp_nz: move.w  d0,map_span
        add.w   d4,d3
        asr.w   #1,d3
        move.w  d3,map_midx
        add.w   d6,d5
        asr.w   #1,d5
        move.w  d5,map_midy

        ; Choose country track color: Eng=green(3), Mex=orange(5), Fin=white(15)
        bsr.w   eff_country
        moveq   #3,d6
        tst.w   d2
        beq.s   .tc_ok
        moveq   #5,d6
        cmpi.w  #1,d2
        beq.s   .tc_ok
        moveq   #15,d6
.tc_ok:
        ; Plot track points 0..finish_seg
        lea     map_xs,a2
        lea     map_ys,a3
        clr.w   map_i
.pl_l:  move.w  (a2)+,d0
        sub.w   map_midx(pc),d0
        muls.w  #112,d0
        divs.w  map_span(pc),d0
        addi.w  #76,d0
        move.w  (a3)+,d1
        sub.w   map_midy(pc),d1
        muls.w  #104,d1
        divs.w  map_span(pc),d1
        addi.w  #82,d1
        ; Color: default country color, cyan(4) if pacenote, yellow(1) at ed_seg, red(6) at finish
        move.w  d6,d2
        move.w  map_i(pc),d3
        lsl.w   #5,d3
        tst.b   6(a4,d3.w)
        beq.s   .p_nn
        moveq   #4,d2
.p_nn:  bsr.w   plot_px
        move.w  map_i(pc),d3
        cmp.w   ed_seg(pc),d3
        bne.s   .p_nc
        moveq   #1,d2                   ; yellow 3x3 cross at active cursor!
        subq.w  #1,d0
        bsr.w   plot_px
        addq.w  #2,d0
        bsr.w   plot_px
        subq.w  #1,d0
        subq.w  #1,d1
        bsr.w   plot_px
        addq.w  #2,d1
        bsr.w   plot_px
.p_nc:  move.w  map_i(pc),d3
        bne.s   .p_ns
        moveq   #3,d2                   ; start marker
        addq.w  #1,d0
        bsr.w   plot_px
.p_ns:  cmp.w   d7,d3
        bne.s   .p_nf
        moveq   #6,d2                   ; red finish marker
        bsr.w   plot_px
        addq.w  #1,d0
        bsr.w   plot_px
        subq.w  #2,d0
        bsr.w   plot_px
.p_nf:  addq.w  #1,map_i
        move.w  map_i(pc),d0
        cmp.w   d7,d0
        bls.w   .pl_l
        clr.l   map_cur_x
        clr.l   map_cur_y
        rts

draw_elev_profile:
        bsr.w   cur_stage_ptr
        lea     $20(a0),a4
        moveq   #0,d3                   ; col 0..143
.ep_l:  move.w  d3,d0
        mulu.w  #SEG_COUNT,d0
        divu.w  #144,d0                 ; seg index
        move.w  d0,d4
        lsl.w   #5,d0
        move.w  4(a4,d0.w),d1           ; slope (-120..120)
        asr.w   #3,d1                   ; -15..+15
        neg.w   d1
        addi.w  #165,d1
        cmpi.w  #152,d1
        bge.s   .e1
        move.w  #152,d1
.e1:    cmpi.w  #178,d1
        bls.s   .e2
        move.w  #178,d1
.e2:    move.w  d3,d0
        addq.w  #4,d0
        moveq   #3,d2                   ; green slope dot
        bsr.w   plot_px
        ; Highlight cursor segment column in yellow
        move.w  ed_seg(pc),d5
        mulu.w  #144,d5
        divu.w  #SEG_COUNT,d5
        cmp.w   d5,d3
        bne.s   .ep_n
        moveq   #1,d2
        move.w  #154,d1
.ep_c:  bsr.w   plot_px
        addq.w  #2,d1
        cmpi.w  #176,d1
        bls.s   .ep_c
.ep_n:  addq.w  #1,d3
        cmpi.w  #144,d3
        blo.s   .ep_l
        rts

; plot_px: d0.w = x (0..319), d1.w = y (0..199), d2.w = color (0..15)
plot_px:
        movem.l d0-d3/a0,-(sp)
        cmpi.w  #319,d0
        bhi.s   .pp_ret
        cmpi.w  #199,d1
        bhi.s   .pp_ret
        movea.l ed_scr(pc),a0
        mulu.w  #160,d1
        adda.w  d1,a0
        move.w  d0,d3
        lsr.w   #1,d3
        andi.w  #$fff8,d3
        adda.w  d3,a0
        not.w   d0
        andi.w  #15,d0
        moveq   #0,d1
        bset    d0,d1
        move.w  d1,d3
        not.w   d3
        btst    #0,d2
        bne.s   .p0s
        and.w   d3,(a0)
        bra.s   .p1
.p0s:   or.w    d1,(a0)
.p1:    btst    #1,d2
        bne.s   .p1s
        and.w   d3,2(a0)
        bra.s   .p2
.p1s:   or.w    d1,2(a0)
.p2:    btst    #2,d2
        bne.s   .p2s
        and.w   d3,4(a0)
        bra.s   .p3
.p2s:   or.w    d1,4(a0)
.p3:    btst    #3,d2
        bne.s   .p3s
        and.w   d3,6(a0)
        bra.s   .pp_ret
.p3s:   or.w    d1,6(a0)
.pp_ret:
        movem.l (sp)+,d0-d3/a0
        rts

; ---------------------------------------------------------------------------
; File I/O (CRG1 with real IEEE CRC-32)
; ---------------------------------------------------------------------------
load_crg_file:
        movem.l d6-d7/a2-a3,-(sp)
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.w   .lc_err
        move.w  d0,d7
        pea     crg_hdr(pc)
        move.l  #HDR_SZ,-(sp)
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        cmpi.l  #HDR_SZ,d0
        bne.w   .lc_cl_err
        cmpi.l  #'CRG1',crg_hdr
        bne.w   .lc_cl_err
        cmpi.w  #1,crg_hdr+4
        bne.w   .lc_cl_err
        move.w  crg_hdr+8(pc),d6
        beq.w   .lc_cl_err
        cmpi.w  #MAX_STAGES,d6
        bhi.w   .lc_cl_err
        ; Read stages into ed_stages
        move.l  d6,d1
        mulu.w  #STG_REC_SZ,d1
        pea     ed_stages
        move.l  d1,-(sp)
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        ; Copy header metadata into editor state
        move.b  crg_hdr+6(pc),ed_country
        move.b  crg_hdr+7(pc),ed_weather
        move.w  d6,ed_num_stg
        clr.w   ed_cur_stg
        clr.w   ed_seg
        lea     crg_hdr+$0c(pc),a0
        lea     ed_title(pc),a1
        moveq   #23,d0
.lct:   move.b  (a0)+,(a1)+
        dbra    d0,.lct
        clr.b   (a1)
        movem.l (sp)+,d6-d7/a2-a3
        rts
.lc_cl_err:
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
.lc_err:
        lea     txt_io_err(pc),a0
        bsr.w   con_puts
        move.w  #2,-(sp)
        move.w  #2,-(sp)
        trap    #13
        addq.l  #4,sp
        movem.l (sp)+,d6-d7/a2-a3
        rts

save_crg_file:
        ; a0 = full path; saves all ed_num_stg stages with IEEE CRC-32!
        movem.l d5-d7/a2-a3,-(sp)
        movea.l a0,a3
        ; Build header
        move.l  #'CRG1',crg_hdr
        move.w  #1,crg_hdr+4
        move.b  ed_country(pc),crg_hdr+6
        move.b  ed_weather(pc),crg_hdr+7
        move.w  ed_num_stg(pc),crg_hdr+8
        clr.w   crg_hdr+10
        lea     crg_hdr+$0c(pc),a1
        moveq   #47,d0
.zh:    clr.b   (a1)+
        dbra    d0,.zh
        lea     ed_title(pc),a0
        lea     crg_hdr+$0c(pc),a1
        moveq   #23,d0
.cp_t:  move.b  (a0)+,d1
        beq.s   .t_done
        move.b  d1,(a1)+
        dbra    d0,.cp_t
.t_done:
        lea     def_author(pc),a0
        lea     crg_hdr+$24(pc),a1
.cp_a:  move.b  (a0)+,d1
        beq.s   .a_done
        move.b  d1,(a1)+
        bra.s   .cp_a
.a_done:
        ; Compute CRC-32 over 8 reserved zero bytes + num_stages * 16032 B
        move.l  #$ffffffff,d5
        lea     crg_hdr+$38(pc),a0
        moveq   #8,d0
        bsr.w   crc_update
        move.w  ed_num_stg(pc),d0
        mulu.w  #STG_REC_SZ,d0
        lea     ed_stages,a0
        bsr.w   crc_update
        not.l   d5
        move.l  d5,crg_hdr+$34

        ; Fcreate & write
        clr.w   -(sp)
        move.l  a3,-(sp)
        move.w  #$3c,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .sc_err
        move.w  d0,d7
        pea     crg_hdr(pc)
        move.l  #HDR_SZ,-(sp)
        move.w  d7,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        cmpi.l  #HDR_SZ,d0
        bne.s   .sc_cerr
        move.w  ed_num_stg(pc),d0
        mulu.w  #STG_REC_SZ,d0
        pea     ed_stages
        move.l  d0,-(sp)
        move.w  d7,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        lea     txt_sv_ok(pc),a0
        bsr.w   con_puts
        move.w  #2,-(sp)
        move.w  #2,-(sp)
        trap    #13
        addq.l  #4,sp
        movem.l (sp)+,d5-d7/a2-a3
        rts
.sc_cerr:
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
.sc_err:
        lea     txt_io_err(pc),a0
        bsr.w   con_puts
        move.w  #2,-(sp)
        move.w  #2,-(sp)
        trap    #13
        addq.l  #4,sp
        movem.l (sp)+,d5-d7/a2-a3
        rts

save_test_crg:
        ; Write active single stage as CAMPAIGN\_TEST.CRG with real CRC-32
        movem.l d5-d7/a2-a3,-(sp)
        bsr.w   cur_stage_ptr
        movea.l a0,a2
        move.l  #'CRG1',crg_hdr
        move.w  #1,crg_hdr+4
        bsr.w   eff_country
        move.b  d2,crg_hdr+6
        bsr.w   eff_weather
        move.b  d2,crg_hdr+7
        move.w  #1,crg_hdr+8
        clr.w   crg_hdr+10
        lea     crg_hdr+$0c(pc),a1
        moveq   #47,d0
.tz:    clr.b   (a1)+
        dbra    d0,.tz
        lea     test_title(pc),a0
        lea     crg_hdr+$0c(pc),a1
.tc:    move.b  (a0)+,(a1)+
        bne.s   .tc
        move.l  #$ffffffff,d5
        lea     crg_hdr+$38(pc),a0
        moveq   #8,d0
        bsr.w   crc_update
        movea.l a2,a0
        move.l  #STG_REC_SZ,d0
        bsr.w   crc_update
        not.l   d5
        move.l  d5,crg_hdr+$34

        clr.w   -(sp)
        pea     test_path(pc)
        move.w  #$3c,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .st_err
        move.w  d0,d7
        pea     crg_hdr(pc)
        move.l  #HDR_SZ,-(sp)
        move.w  d7,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  a2,-(sp)
        move.l  #STG_REC_SZ,-(sp)
        move.w  d7,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        moveq   #0,d0
        movem.l (sp)+,d5-d7/a2-a3
        rts
.st_err:
        moveq   #-1,d0
        movem.l (sp)+,d5-d7/a2-a3
        rts

; ---------------------------------------------------------------------------
; Procedural Rally Stage Generator & Scenery Populator
; ---------------------------------------------------------------------------
ed_init_default:
        clr.b   ed_country              ; England
        move.b  #1,ed_weather           ; Rain
        move.w  #1,ed_num_stg
        clr.w   ed_cur_stg
        clr.w   ed_seg
        lea     def_title(pc),a0
        lea     ed_title(pc),a1
.id1:   move.b  (a0)+,(a1)+
        bne.s   .id1
        bsr.w   cur_stage_ptr
        lea     def_sname(pc),a1
        bsr.w   copy_str_20
        move.w  #240,$14(a0)
        move.b  #$ff,$16(a0)
        move.b  #$ff,$17(a0)
        move.b  #2,$18(a0)
        moveq   #0,d6
        lea     $20(a0),a0

; a0 = 16,000 B stage buffer, d6.w = country (0..2)
gen_random_stage:
        movem.l d0-d7/a0-a4,-(sp)
        movea.l a0,a4
        ; Clear buffer, set width=100, empty slots=-1
        move.w  #SEG_COUNT-1,d7
.gr_c:  clr.l   (a0)+
        move.w  #100,-2(a0)
        clr.l   (a0)+
        move.w  #-1,(a0)+
        clr.l   (a0)+
        move.w  #-1,(a0)+
        clr.l   (a0)+
        move.w  #-1,(a0)+
        clr.l   (a0)+
        move.w  #-1,(a0)+
        clr.l   (a0)+
        dbra    d7,.gr_c
        ; Generate bends + pacenotes from seg 14..220
        move.w  #14,d4
.gr_bl: cmpi.w  #215,d4
        bhs.w   .gr_bd
        bsr.w   ed_rand
        andi.w  #7,d0
        addq.w  #8,d0                   ; length 8..15
        move.w  d0,d5
        bsr.w   ed_rand
        move.w  d0,d1
        andi.w  #3,d1
        addq.w  #1,d1
        mulu.w  #32,d1                  ; 32, 64, 96, 128
        btst    #4,d0
        beq.s   .gr_sg
        neg.w   d1
.gr_sg:
        ; Note 5 segs earlier
        move.w  d4,d2
        subq.w  #5,d2
        lsl.w   #5,d2
        moveq   #1,d3
        tst.w   d1
        bpl.s   .gr_nr
        cmpi.w  #-48,d1
        bge.s   .gr_n1
        moveq   #2,d3
        cmpi.w  #-96,d1
        bge.s   .gr_n1
        moveq   #3,d3
        bra.s   .gr_n1
.gr_nr: moveq   #4,d3
        cmpi.w  #48,d1
        ble.s   .gr_n1
        moveq   #5,d3
        cmpi.w  #96,d1
        ble.s   .gr_n1
        moveq   #6,d3
.gr_n1: move.b  d3,6(a4,d2.w)
        ; Paint bend
        move.w  d5,d7
        subq.w  #1,d7
.gr_pb: cmpi.w  #230,d4
        bhs.w   .gr_bd
        move.w  d4,d2
        lsl.w   #5,d2
        move.w  d1,(a4,d2.w)
        addq.w  #1,d4
        dbra    d7,.gr_pb
        bsr.w   ed_rand
        andi.w  #7,d0
        addq.w  #7,d0
        add.w   d0,d4
        bra.w   .gr_bl
.gr_bd:
        movea.l a4,a0
        bsr.s   fill_scenery
        movem.l (sp)+,d0-d7/a0-a4
        rts

fill_scenery:
        ; a0 = 16,000 B stage buffer, d6.w = country (0..2)
        movem.l d0-d5/d7/a0,-(sp)
        move.w  #SEG_COUNT-1,d7
.fs_l:  move.w  (a0),d4                 ; curve
        ; Slot 0: turn sign on England bends or random tree/rock
        bsr.w   ed_rand
        andi.w  #3,d0
        beq.s   .fs_s0
        tst.w   d6
        bne.s   .fs_rnd
        tst.w   d4
        beq.s   .fs_rnd
        move.w  #10,8(a0)               ; right chevron
        move.w  #-512,10(a0)
        move.w  #60,12(a0)
        tst.w   d4
        bpl.s   .fs_s1
        move.w  #9,8(a0)                ; left chevron
        move.w  #512,10(a0)
        bra.s   .fs_s1
.fs_rnd:
        bsr.w   ed_rand
        andi.w  #7,d0
        move.w  d0,8(a0)
        move.w  #-380,10(a0)
        move.w  #130,12(a0)
.fs_s0:
.fs_s1: bsr.w   ed_rand
        andi.w  #1,d0
        beq.s   .fs_n
        bsr.w   ed_rand
        andi.w  #7,d0
        move.w  d0,14(a0)
        move.w  #380,16(a0)
        move.w  #140,18(a0)
.fs_n:  lea     32(a0),a0
        dbra    d7,.fs_l
        movem.l (sp)+,d0-d5/d7/a0
        rts

ed_rand:
        move.l  ed_rng(pc),d0
        mulu.w  #25173,d0
        add.l   #13849,d0
        move.l  d0,ed_rng
        lsr.l   #8,d0
        rts

; ---------------------------------------------------------------------------
; Helpers: CRC-32, Trig, Strings, Palette
; ---------------------------------------------------------------------------
crc_init:
        lea     crc_tbl,a0
        moveq   #0,d0
.ci_o:  move.l  d0,d1
        moveq   #7,d2
.ci_i:  lsr.l   #1,d1
        bcc.s   .ci_nc
        eori.l  #$edb88320,d1
.ci_nc: dbra    d2,.ci_i
        move.l  d1,(a0)+
        addq.w  #1,d0
        cmpi.w  #256,d0
        blo.s   .ci_o
        rts

crc_update:
        ; a0 = data, d0.l = len, d5.l = running CRC (inverted)
        movem.l d1-d2/a1,-(sp)
        lea     crc_tbl,a1
        tst.l   d0
        beq.s   .cu_d
.cu_l:  moveq   #0,d1
        move.b  (a0)+,d1
        eor.b   d5,d1
        lsr.l   #8,d5
        add.w   d1,d1
        add.w   d1,d1
        move.l  (a1,d1.w),d2
        eor.l   d2,d5
        subq.l  #1,d0
        bne.s   .cu_l
.cu_d:  movem.l (sp)+,d1-d2/a1
        rts

init_trig:
        ; Simple clean 256-entry sin approximation (-100..+100) using parabola on quarters
        lea     sin_tbl(pc),a0
        moveq   #0,d0
.it_l:  move.w  d0,d1
        andi.w  #127,d1
        cmpi.w  #64,d1
        bls.s   .it_q
        move.w  #128,d2
        sub.w   d1,d2
        move.w  d2,d1
.it_q:  ; approx sin(d1/64 * pi/2)*100 ~= d1*(128-d1)*100/4096
        move.w  #128,d2
        sub.w   d1,d2
        mulu.w  d1,d2
        mulu.w  #100,d2
        lsr.l   #8,d2
        lsr.l   #4,d2
        btst    #7,d0
        beq.s   .it_p
        neg.w   d2
.it_p:  move.b  d2,(a0)+
        addq.w  #1,d0
        cmpi.w  #256,d0
        blo.s   .it_l
        rts

cur_stage_ptr:
        move.w  ed_cur_stg(pc),d0
        mulu.w  #STG_REC_SZ,d0
        lea     ed_stages,a0
        adda.l  d0,a0
        rts

cur_seg_ptr:
        bsr.s   cur_stage_ptr
        lea     $20(a0),a0
        move.w  ed_seg(pc),d0
        lsl.w   #5,d0
        adda.w  d0,a0
        rts

eff_country:
        move.l  a0,-(sp)
        bsr.s   cur_stage_ptr
        moveq   #0,d2
        move.b  $16(a0),d2
        cmpi.b  #$ff,d2
        bne.s   .ec_ok
        move.b  ed_country(pc),d2
.ec_ok: andi.w  #3,d2
        movea.l (sp)+,a0
        rts

eff_weather:
        move.l  a0,-(sp)
        bsr.s   cur_stage_ptr
        moveq   #0,d2
        move.b  $17(a0),d2
        cmpi.b  #$ff,d2
        bne.s   .ew_ok
        move.b  ed_weather(pc),d2
.ew_ok: andi.w  #7,d2
        movea.l (sp)+,a0
        rts

ed_detect_vdo:
        clr.l   ed_vdo
        move.l  $5a0.w,d0
        beq.s   .dv_d
        movea.l d0,a0
.dv_l:  move.l  (a0)+,d1
        beq.s   .dv_d
        move.l  (a0)+,d2
        cmpi.l  #'_VDO',d1
        bne.s   .dv_l
        move.l  d2,ed_vdo
.dv_d:  rts

ed_set_pal:
        lea     ed_palette(pc),a0
        move.l  a0,-(sp)
        move.w  #6,-(sp)                ; Setpalette
        trap    #14
        addq.l  #6,sp
        rts

con_puts:
        move.l  a0,-(sp)
        move.w  #9,-(sp)
        trap    #1
        addq.l  #6,sp
        rts

con_puts_n:
        movem.l d5-d7/a2,-(sp)
        movea.l a0,a2
        subq.w  #1,d7
.cpn:   moveq   #0,d5
        move.b  (a2)+,d5
        beq.s   .cpn_d
        move.w  d5,-(sp)
        move.w  #2,-(sp)
        trap    #1
        addq.l  #4,sp
        dbra    d7,.cpn
.cpn_d: movem.l (sp)+,d5-d7/a2
        rts

copy_str_20:
        move.l  a0,-(sp)
        moveq   #19,d0
.cs20:  clr.b   (a0)+
        dbra    d0,.cs20
        movea.l (sp)+,a0
        move.l  a0,-(sp)
.cs21:  move.b  (a1)+,(a0)+
        bne.s   .cs21
        movea.l (sp)+,a0
        rts

read_line:
        ; a0 = buf, d7.w = max len (reads via Bconin, handles BS/Enter)
        movem.l d5-d7/a2,-(sp)
        movea.l a0,a2
        moveq   #0,d6
.rl_l:  move.w  #2,-(sp)
        move.w  #2,-(sp)
        trap    #13
        addq.l  #4,sp
        cmpi.b  #$0d,d0
        beq.s   .rl_done
        cmpi.b  #$08,d0
        beq.s   .rl_bs
        cmpi.b  #32,d0
        blo.s   .rl_l
        cmpi.b  #126,d0
        bhi.s   .rl_l
        cmp.w   d7,d6
        bhs.s   .rl_l
        move.b  d0,(a2,d6.w)
        addq.w  #1,d6
        andi.w  #$00ff,d0
        move.w  d0,-(sp)
        move.w  #2,-(sp)
        trap    #1
        addq.l  #4,sp
        bra.s   .rl_l
.rl_bs: tst.w   d6
        beq.s   .rl_l
        subq.w  #1,d6
        lea     txt_bs(pc),a0
        bsr.w   con_puts
        bra.s   .rl_l
.rl_done:
        clr.b   (a2,d6.w)
        movem.l (sp)+,d5-d7/a2
        rts

put_u16_2:
        andi.l  #$ffff,d0
        divu.w  #10,d0
        move.l  d0,-(sp)
        andi.w  #$ff,d0
        addi.w  #'0',d0
        move.w  d0,-(sp)
        move.w  #2,-(sp)
        trap    #1
        addq.l  #4,sp
        move.l  (sp)+,d0
        swap    d0
        andi.w  #$ff,d0
        addi.w  #'0',d0
        move.w  d0,-(sp)
        move.w  #2,-(sp)
        trap    #1
        addq.l  #4,sp
        rts

put_u16_3:
        andi.l  #$ffff,d0
        divu.w  #100,d0
        move.l  d0,-(sp)
        andi.w  #$ff,d0
        addi.w  #'0',d0
        move.w  d0,-(sp)
        move.w  #2,-(sp)
        trap    #1
        addq.l  #4,sp
        move.l  (sp)+,d0
        swap    d0
        bra.s   put_u16_2

put_s16_3:
        tst.w   d0
        bpl.s   .ps_p
        neg.w   d0
        move.w  d0,-(sp)
        move.w  #'-',-(sp)
        move.w  #2,-(sp)
        trap    #1
        addq.l  #4,sp
        move.w  (sp)+,d0
        bra.s   put_u16_3
.ps_p:  move.w  d0,-(sp)
        move.w  #'+',-(sp)
        move.w  #2,-(sp)
        trap    #1
        addq.l  #4,sp
        move.w  (sp)+,d0
        bra.s   put_u16_3

put_country_name:
        lea     tbl_cname(pc),a0
        cmpi.w  #2,d0
        bls.s   .pcn
        moveq   #0,d0
.pcn:   add.w   d0,d0
        add.w   d0,d0
        movea.l (a0,d0.w),a0
        bra.w   con_puts

put_country_short:
        lea     tbl_csh(pc),a0
        cmpi.w  #2,d0
        bls.s   .pcs
        moveq   #0,d0
.pcs:   add.w   d0,d0
        add.w   d0,d0
        movea.l (a0,d0.w),a0
        bra.w   con_puts

put_wx_name:
        lea     tbl_wname(pc),a0
        cmpi.w  #5,d0
        bls.s   .pwn
        moveq   #0,d0
.pwn:   add.w   d0,d0
        add.w   d0,d0
        movea.l (a0,d0.w),a0
        bra.w   con_puts

put_wx_short:
        lea     tbl_wsh(pc),a0
        cmpi.w  #5,d0
        bls.s   .pws
        moveq   #0,d0
.pws:   add.w   d0,d0
        add.w   d0,d0
        movea.l (a0,d0.w),a0
        bra.w   con_puts

put_note_short:
        move.b  d0,d2
        andi.w  #7,d0
        lea     tbl_notes(pc),a0
        add.w   d0,d0
        add.w   d0,d0
        movea.l (a0,d0.w),a0
        bsr.w   con_puts
        btst    #3,d2
        beq.s   .pnd
        lea     txt_then(pc),a0
        bsr.w   con_puts
        move.b  d2,d0
        lsr.b   #4,d0
        andi.w  #7,d0
        lea     tbl_notes(pc),a0
        add.w   d0,d0
        add.w   d0,d0
        movea.l (a0,d0.w),a0
        bsr.w   con_puts
.pnd:   rts

; ---------------------------------------------------------------------------
; Data Section
; ---------------------------------------------------------------------------
        section data
ed_palette:
        dc.w    $0002,$0760,$0357,$0262,$0077,$0740,$0711,$0444
        dc.w    $0222,$0555,$0666,$0333,$0707,$0114,$0420,$0777
ed_vdo:         dc.l    0
ed_scr:         dc.l    0
ed_rng:         dc.l    $12345678
ed_shift:       dc.w    0
ed_seg:         dc.w    0
ed_cur_stg:     dc.w    0
ed_num_stg:     dc.w    1
ed_country:     dc.b    0
ed_weather:     dc.b    1
ed_drv:         dc.b    0
        even
map_i:          dc.w    0
map_span:       dc.w    100
map_midx:       dc.w    0
map_midy:       dc.w    0
map_cur_x:      dc.l    0
map_cur_y:      dc.l    0
ld_cnt:         dc.w    0

dir_camp:       dc.b    "CAMPAIGN",0
pat_hd:         dc.b    "CAMPAIGN\*.CRG",0
pat_fl:         dc.b    "A:\*.CRG",0
pfx_hd:         dc.b    "CAMPAIGN\",0
pfx_fl:         dc.b    "A:\",0
orig_tpl_path:  dc.b    "FILES\ORIGSTG.DAT",0
test_path:      dc.b    "CAMPAIGN\_TEST.CRG",0
def_title:      dc.b    "MY RALLY CUP",0
def_sname:      dc.b    "CUSTOM STAGE 1",0
def_author:     dc.b    "dad_prg ed",0
def_fname:      dc.b    "CUSTOM",0
test_title:     dc.b    "EDITOR TEST DRIVE",0
txt_new_stg:    dc.b    "NEW STAGE",0
ed_fname:       dc.b    "CUSTOM",0,0,0,0,0,0

txt_cls:        dc.b    27,"E",0
txt_bs:         dc.b    8," ",8,0
txt_crlf:       dc.b    13,10,0
txt_cur_on:     dc.b    "  > ",0
txt_cur_off:    dc.b    "    ",0
txt_top_bar:    dc.b    27,"Y",32,32,"CELICA RALLY EDITOR  dad_prg v1.1",0
txt_bot_bar:
        dc.b    27,"Y",55,32,"F2 Set F3 Load F4 Save F5 Orig"
        dc.b    27,"Y",56,32,"F6 Rand F7 Drive F1 Help ESC Exit",0

txt_rp_pos:     dc.b    27,"Y",34,52,0
txt_rp_stg:     dc.b    27,"Y",36,52,"STG: ",0
txt_rp_cty:     dc.b    27,"Y",37,52,"CTY: ",0
txt_rp_wx:      dc.b    27,"Y",38,52,"WX : ",0
txt_rp_fin:     dc.b    27,"Y",39,52,"FIN: ",0
txt_rp_seg:     dc.b    27,"Y",41,52,"SEG: ",0
txt_rp_crv:     dc.b    27,"Y",42,52,"CRV: ",0
txt_rp_slp:     dc.b    27,"Y",43,52,"SLP: ",0
txt_rp_wid:     dc.b    27,"Y",44,52,"WID: ",0
txt_rp_nt:      dc.b    27,"Y",45,52,"NT : ",0
txt_rp_obj:     dc.b    27,"Y",46,52,"OBJ: ",0

txt_help:
        dc.b    27,"E",27,"Y",32,32
        dc.b    "=== TRACK EDITOR KEY REFERENCE ===",13,10,13,10
        dc.b    "ARROWS    Seg -/+1 (SHIFT +/-10)",13,10
        dc.b    "[ / ]     Seg -/+25   HOME=0",13,10
        dc.b    "Q / W     Curve -/+16 (SHF x7)",13,10
        dc.b    "E         Straighten curve",13,10
        dc.b    "A / S     Hill slope -/+8",13,10
        dc.b    "Z / X     Road width -/+4",13,10
        dc.b    "F         Set finish line here",13,10
        dc.b    "0-6 .     Co-driver notes (F1!)",13,10
        dc.b    "O / P     Cycle / clear objects",13,10
        dc.b    "G         Auto-fill scenery",13,10
        dc.b    "B / N     Prev / next stage",13,10
        dc.b    "F2        Campaign/country/wx",13,10
        dc.b    "F3 / F4   Load / Save .CRG",13,10
        dc.b    "F5        Import orig (RO copy)",13,10
        dc.b    "F6 / F7   Random / Test drive",13,10
        dc.b    "ESC       Back to launcher",13,10,13,10
        dc.b    "Press any key...",0

txt_set_hdr:    dc.b    27,"E",27,"Y",33,32,"==== CAMPAIGN & STAGE SETTINGS ====",13,10,13,10,0
txt_s_title:    dc.b    "Title:   ",0
txt_s_country:  dc.b    "Country: ",0
txt_s_wx:       dc.b    "Weather: ",0
txt_s_sname:    dc.b    "Stage:   ",0
txt_s_sc:       dc.b    "Stg Cty: ",0
txt_s_sw:       dc.b    "Stg Wx:  ",0
txt_s_add:      dc.b    "Stages:  ",0
txt_inherit:    dc.b    "(Campaign default)",0
txt_set_ftr:
        dc.b    13,10,13,10
        dc.b    "  ENTER Edit/Cycle   A Add Stage",13,10
        dc.b    "  D Delete Stage     ESC Done",0
txt_prompt_str: dc.b    13,10,13,10,"  > ",0

txt_ld_hdr:     dc.b    27,"E",27,"Y",33,32,"========= LOAD CAMPAIGN ==========",13,10,"  Source: ",0
txt_src_hd:     dc.b    "CAMPAIGN\",0
txt_src_fl:     dc.b    "A:\ (FLOPPY)",0
txt_no_crg:     dc.b    13,10,"  No *.CRG files found.",13,10,0
txt_ld_ftr:     dc.b    13,10,"  UP/DN Pick  D HD/Floppy",13,10,"  ENTER Load  ESC Cancel",0

txt_sv_hdr:
        dc.b    27,"E",27,"Y",34,32
        dc.b    "====== SAVE / EXPORT CAMPAIGN =====",13,10,13,10
        dc.b    "  1. Save to HD (CAMPAIGN\*.CRG)",13,10,13,10
        dc.b    "  2. Export to Floppy (A:\*.CRG)",13,10,13,10
        dc.b    "  (Never overwrites original game)",13,10,13,10
        dc.b    "  ESC Cancel",0
txt_sv_name:    dc.b    13,10,13,10,"  Filename (max 8): ",0
txt_sv_ok:      dc.b    13,10,"  Saved OK! Press key...",0
txt_io_err:     dc.b    13,10,"  I/O error! Press key...",0

txt_imp_hdr:
        dc.b    27,"E",27,"Y",34,32
        dc.b    "=== IMPORT ORIGINAL STAGE (RO) ===",13,10,13,10
        dc.b    "  1. England (Original Practice)",13,10
        dc.b    "  2. Mexico / Desert Template",13,10
        dc.b    "  3. Finland / Snow Template",13,10,13,10
        dc.b    "  Loads read-only copy into stage.",13,10
        dc.b    "  ESC Cancel",0
txt_imp_ok:     dc.b    13,10,"  Imported! Press key...",0
txt_imp_err:    dc.b    13,10,"  ORIGSTG.DAT missing! Press key...",0

cn0:    dc.b    "England",0
cn1:    dc.b    "Mexico (Desert)",0
cn2:    dc.b    "Finland (Snow)",0
cs0:    dc.b    "ENGLAND",0
cs1:    dc.b    "MEXICO ",0
cs2:    dc.b    "FINLAND",0
wn0:    dc.b    "Clear Day",0
wn1:    dc.b    "Rain/Snow/Mud",0
wn2:    dc.b    "Overcast Day",0
wn3:    dc.b    "Overcast Wet",0
wn4:    dc.b    "Night",0
wn5:    dc.b    "Wet Night",0
ws0:    dc.b    "CLEAR  ",0
ws1:    dc.b    "WET    ",0
ws2:    dc.b    "OVRCST ",0
ws3:    dc.b    "OVR+WET",0
ws4:    dc.b    "NIGHT  ",0
ws5:    dc.b    "NGT+WET",0
nt0:    dc.b    "None",0
nt1:    dc.b    "EzL",0
nt2:    dc.b    "Lft",0
nt3:    dc.b    "HdL",0
nt4:    dc.b    "EzR",0
nt5:    dc.b    "Rgt",0
nt6:    dc.b    "HdR",0
nt7:    dc.b    "?",0
txt_then:       dc.b    ">",0
        even
tbl_cname:      dc.l    cn0,cn1,cn2
tbl_csh:        dc.l    cs0,cs1,cs2
tbl_wname:      dc.l    wn0,wn1,wn2,wn3,wn4,wn5
tbl_wsh:        dc.l    ws0,ws1,ws2,ws3,ws4,ws5
tbl_notes:      dc.l    nt0,nt1,nt2,nt3,nt4,nt5,nt6,nt7

sin_tbl:        ds.b    256
ed_title:       ds.b    28
        even
crg_hdr:        ds.b    HDR_SZ
sv_path:        ds.b    40

        section bss
crc_tbl:        ds.l    256
ed_dta:         ds.b    44
ld_paths:       ds.b    8*32
map_xs:         ds.w    SEG_COUNT
map_ys:         ds.w    SEG_COUNT
ed_stages:      ds.b    MAX_STAGES*STG_REC_SZ
