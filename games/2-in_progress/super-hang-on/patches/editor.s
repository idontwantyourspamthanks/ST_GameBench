; ---------------------------------------------------------------------------
; Super Hang-On Enhanced v1.1 — WYSIWYG Mouse-Driven Track & Campaign Editor
; enhanced by dad_prg v1.1
;
; Pure 68000 TOS program (EDITOR.TOS) — safe on 1 MB STfm, STE, Mega STE,
; TT030, and Falcon 030 (RGB & VGA).
;
;   - Live WYSIWYG 3D Vista (real horizons, real roadside sprites, exact
;     $8fdc curve & $93dc hill waveforms, live stage colors)
;   - Interactive 2D Track Map (click to jump to any stage & segment)
;   - 8-Segment Visual Timeline (click/drag paint + right-click reset)
;     + continuous Stage Elevation Ribbon + H7 altitude balance checker
;   - 6 Visual Modals: 27-Sprite Picker (real sprites), 9-Horizon Picker
;     (real horizons), RGB Palette & 8 Biome Presets, Course Manager
;     (1..4 courses, 2..18 stages, procedural generator, timers), Test Drive
;     (This Stage / Full Course / Music), and File & Remix (.SHC HD/A:\)
;   - 8-level Undo ring + instant cursor restore (50/60 Hz on 8 MHz STfm)
; ---------------------------------------------------------------------------

        section text

; ---- Constants -------------------------------------------------------------
SHC_HDR_SZ      equ     64
SHC_CRS_SZ      equ     1024
SHC_MAX_CRS     equ     4
SHC_MAX_SZ      equ     SHC_HDR_SZ+SHC_MAX_CRS*SHC_CRS_SZ ; 4,160 B
SHC_MIN_STG     equ     2
SHC_MAX_STG     equ     18
SHC_SEGS_STG    equ     8
SHC_MAX_SEGS    equ     144

; Offsets inside a 1,024-byte SHC1 Course Record
C_NAME          equ     $000
C_SUB           equ     $010
C_NSTG          equ     $020
C_CROWD         equ     $021
C_INIT_T        equ     $022
C_BONUS_T       equ     $023
C_THEMES        equ     $030            ; 18 x 14 B (bg.w, sky.w, g1.w, g2.w, r1.w, r2.w, cb.w)
C_SLOTS         equ     $12c            ; 18 x 4 B
C_SEGS          equ     $174            ; 144 x 2 B (chev.b, crv_hill.b)
C_PATS          equ     $294            ; 144 B

; Asset pool sizes (selective streaming — ~120 KB total on 1 MB ST, ~227 KB on 2 MB!)
        ifd     ARCADE_2MB
BG_POOL_SZ      equ     124928          ; 17 horizons (~116,080 B)
SPR_POOL_SZ     equ     102400          ; 47 sprites x (vista + thumb)
NUM_BG          equ     17
MAX_BG_ID       equ     16
NUM_SKY         equ     24
MAX_SKY_ID      equ     23
NUM_SPR_SLOTS   equ     47
MAX_SPR_ID      equ     46
NUM_SPR_VALID   equ     47
SPR_MAX_PAGE    equ     3               ; 4 pages of 15 (0..46)
BG_MAX_PAGE     equ     1               ; 2 pages of 9 (0..16)
        else
BG_POOL_SZ      equ     66560           ; 9 horizons (~62,448 B)
SPR_POOL_SZ     equ     56000           ; 27 sprites x (vista + thumb)
NUM_BG          equ     9
MAX_BG_ID       equ     8
NUM_SKY         equ     10
MAX_SKY_ID      equ     9
NUM_SPR_SLOTS   equ     32
MAX_SPR_ID      equ     31
NUM_SPR_VALID   equ     27
SPR_MAX_PAGE    equ     1
BG_MAX_PAGE     equ     0
        endc
UNDO_SLOTS      equ     8
GAME_BASE       equ     $000900
MAX_FILES       equ     24

; Modes (bottom bar tabs 0..3)
MODE_ROAD       equ     0
MODE_HILL       equ     1
MODE_PROP       equ     2
MODE_LOOK       equ     3

; Modals
MOD_NONE        equ     0
MOD_SPR         equ     1
MOD_BG          equ     2
MOD_PAL         equ     3
MOD_CRSE        equ     4
MOD_TEST        equ     5
MOD_FILE        equ     6

; UI palette indices (Colors 4..15 fixed, Colors 0..3 live from stage theme!)
COL_SKY         equ     0
COL_CURB        equ     1
COL_GND         equ     2
COL_ROAD        equ     3
COL_RED         equ     4
COL_GRN         equ     5
COL_GOLD        equ     6
COL_WHT         equ     7
COL_ORG         equ     8
COL_SLT         equ     9
COL_NAVY        equ     10
COL_SLV         equ     11
COL_CYN         equ     12
COL_BRN         equ     13
COL_DGRN        equ     14
COL_MINT        equ     15

; ---- Entry Point -----------------------------------------------------------
start:
        movea.l 4(sp),a5                ; basepage
        ; Check command tail ($80(a5)) for "MENU" (launched by RUNME.TOS)
        clr.b   ed_from_menu
        cmpi.b  #4,$80(a5)
        bne.s   .no_menu_arg
        cmpi.b  #'M',$81(a5)
        bne.s   .no_menu_arg
        cmpi.b  #'E',$82(a5)
        bne.s   .no_menu_arg
        cmpi.b  #'N',$83(a5)
        bne.s   .no_menu_arg
        cmpi.b  #'U',$84(a5)
        bne.s   .no_menu_arg
        st.b    ed_from_menu
.no_menu_arg:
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

        ; Detect _VDO & switch ST-Low (Falcon RGB/VGA safe)
        pea     ed_detect_vdo(pc)
        move.w  #$26,-(sp)              ; Supexec
        trap    #14
        addq.l  #6,sp
        bsr.w   ed_set_st_low

        ; Save original palette
        pea     ed_save_pal(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp

        ; Allocate 32 KB aligned backbuffer via Malloc
        move.l  #32256,-(sp)
        move.w  #$48,-(sp)              ; Malloc
        trap    #1
        addq.l  #6,sp
        tst.l   d0
        beq.w   ed_die_mem
        move.l  d0,ed_back_raw
        addi.l  #255,d0
        andi.l  #$ffffff00,d0
        move.l  d0,ed_back

        ; Ensure working dir has FILES\SHOGRAFX.DIR (Dsetpath("..") fallback for AUTO\)
        lea     fn_dir(pc),a0
        lea     ed_dir_buf,a1
        move.l  #512,d0
        bsr.w   gemdos_load
        tst.l   d0
        bgt.s   .dir_ok
        pea     fn_parent(pc)
        move.w  #$3b,-(sp)
        trap    #1
        addq.l  #6,sp
        lea     fn_dir(pc),a0
        lea     ed_dir_buf,a1
        move.l  #512,d0
        bsr.w   gemdos_load
        tst.l   d0
        ble.w   ed_die_files
.dir_ok:
        pea     fn_courses(pc)
        move.w  #$39,-(sp)              ; Dcreate (ignore error)
        trap    #1
        addq.l  #6,sp

        ; Load selective real game assets (~120 KB total)
        bsr.w   ed_load_assets
        tst.l   d0
        bmi.w   ed_die_files

        ; Initialize state defaults
        clr.b   ed_mode
        clr.b   ed_modal
        clr.b   ed_show_map
        clr.b   ed_drive_on
        clr.b   ed_drive_a
        clr.b   ed_dirty_file
        clr.b   ed_paint_drag
        clr.b   ed_text_mode
        clr.b   ed_spr_page
        clr.b   ed_bg_page
        clr.b   ed_cur_slot
        move.b  #1,ed_brush_crv         ; Gentle right
        clr.b   ed_brush_csgn
        move.b  #$ff,ed_brush_chev      ; Auto
        move.b  #1,ed_brush_hill
        clr.b   ed_brush_hsgn
        move.b  #1,ed_brush_pat
        move.b  #$ff,ed_test_music
        move.w  #40,ed_vista_step
        clr.w   ed_undo_cnt
        clr.w   ed_undo_head
        clr.w   ed_clip_valid
        clr.w   ed_msg_timer
        clr.w   ed_exit_code
        move.w  #-1,ed_exit_code
        move.w  #160,ed_mx
        move.w  #100,ed_my
        clr.b   ed_mbtn
        clr.b   ed_prev_mbtn
        clr.b   ed_cur_saved

        ; Initial pack load: _TEST.SHC -> WORLDTR.SHC -> Stock Africa
        bsr.w   ed_load_initial_pack

        ; Install mouse vector & enter main loop
        bsr.w   ed_install_mouse
        bsr.w   ed_apply_pal
        st.b    ed_dirty

; ---- Main Editor Loop ------------------------------------------------------
ed_main_loop:
        ; 1. Drive preview animation step (if enabled and no modal open)
        tst.b   ed_modal
        bne.s   .no_drv
        tst.b   ed_drive_on
        beq.s   .no_drv
        addq.w  #1,ed_drv_div
        cmpi.w  #2,ed_drv_div
        blt.s   .no_drv
        clr.w   ed_drv_div
        addq.w  #6,ed_vista_step
        cmpi.w  #112,ed_vista_step
        blt.s   .drv_ok
        subi.w  #112,ed_vista_step
        addq.b  #1,ed_cur_seg
        cmpi.b  #8,ed_cur_seg
        blt.s   .drv_ok
        clr.b   ed_cur_seg
.drv_ok:
        st.b    ed_dirty
.no_drv:
        ; 2. Toast timer
        tst.w   ed_msg_timer
        beq.s   .no_msg
        subq.w  #1,ed_msg_timer
        bne.s   .no_msg
        st.b    ed_dirty
.no_msg:
        ; 3. Render full frame into backbuffer -> Vsync -> fast blit to phys screen
        tst.b   ed_dirty
        beq.s   .no_redraw
        sf.b    ed_dirty
        bsr.w   ed_apply_pal
        bsr.w   ed_render_all
        bsr.w   ed_cur_restore_flag
        bsr.w   ed_wait_vbl
        bsr.w   ed_flip_copy
        bsr.w   ed_cur_draw_now
        bra.s   .after_cur
.no_redraw:
        bsr.w   ed_wait_vbl
        bsr.w   ed_cur_tick
.after_cur:

        ; 4. Keyboard input (non-blocking Bconstat)
        bsr.w   ed_poll_key
        tst.w   ed_exit_code
        bpl.w   ed_finish

        ; 5. Mouse input (fresh click / drag / release)
        bsr.w   ed_poll_mouse
        tst.w   ed_exit_code
        bpl.w   ed_finish
        bra.w   ed_main_loop

ed_finish:
        bsr.w   ed_restore_mouse
        bsr.w   ed_restore_pal
        move.l  ed_back_raw,-(sp)
        move.w  #$49,-(sp)              ; Mfree
        trap    #1
        addq.l  #6,sp
        move.w  ed_exit_code(pc),d0
        cmpi.w  #42,d0
        bne.s   .exit_0
        tst.b   ed_from_menu
        bne.s   .pterm_42
        ; Launched standalone from Desktop -> Pexec RUNME.TOS directly!
        pea     ed_empty_env(pc)
        pea     ed_empty_cmd(pc)
        pea     fn_runme(pc)
        clr.w   -(sp)
        move.w  #$4b,-(sp)
        trap    #1
        lea     16(sp),sp
.exit_0:
        clr.w   -(sp)
        trap    #1
.pterm_42:
        move.w  #42,-(sp)
        move.w  #$4c,-(sp)              ; Pterm(42) -> RUNME.TOS launches Test Drive!
        trap    #1

ed_die_mem:
        lea     msg_mem(pc),a0
        bra.s   ed_die
ed_die_files:
        lea     msg_files(pc),a0
ed_die:
        move.l  a0,-(sp)
        move.w  #9,-(sp)
        trap    #1
        addq.l  #6,sp
        move.w  #7,-(sp)
        trap    #1
        addq.l  #2,sp
        clr.w   -(sp)
        trap    #1

; ---------------------------------------------------------------------------
; Hardware & Mouse Helpers
; ---------------------------------------------------------------------------
ed_detect_vdo:
        clr.l   ed_vdo
        move.l  $5a0.w,d0
        beq.s   .dv_r
        movea.l d0,a0
.dv_l:  move.l  (a0)+,d1
        beq.s   .dv_r
        move.l  (a0)+,d2
        cmpi.l  #'_VDO',d1
        bne.s   .dv_l
        move.l  d2,ed_vdo
.dv_r:  rts

ed_set_st_low:
        cmpi.l  #$00030000,ed_vdo
        bne.s   .st_l
        move.w  #-1,-(sp)
        move.w  #88,-(sp)
        trap    #14
        addq.l  #4,sp
        andi.w  #$0030,d0
        ori.w   #$0082,d0
        btst    #4,d0
        beq.s   .f_go
        ori.w   #$0100,d0
.f_go:  move.w  d0,-(sp)
        move.w  #3,-(sp)
        move.l  #-1,-(sp)
        move.l  #-1,-(sp)
        move.w  #5,-(sp)
        trap    #14
        lea     14(sp),sp
        bra.s   .g_scr
.st_l:  clr.w   -(sp)
        move.l  #-1,-(sp)
        move.l  #-1,-(sp)
        move.w  #5,-(sp)
        trap    #14
        lea     12(sp),sp
.g_scr: move.w  #3,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,ed_phys
        rts

ed_save_pal:
        lea     $ffff8240.w,a0
        lea     ed_saved_pal,a1
        moveq   #7,d0
.sp:    move.l  (a0)+,(a1)+
        dbra    d0,.sp
        rts

ed_restore_pal:
        pea     .rp(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp
        rts
.rp:    lea     ed_saved_pal,a0
        lea     $ffff8240.w,a1
        moveq   #7,d0
.rpl:   move.l  (a0)+,(a1)+
        dbra    d0,.rpl
        rts

; Apply live stage colors (0..3) + fixed authentic UI colors (4..15)
ed_apply_pal:
        movem.l d0/a0-a1,-(sp)
        bsr.w   ed_cur_theme_ptr        ; -> a0 = 14 B theme (bg, sky, g1, g2, r1, r2, cb)
        lea     ed_live_pal,a1
        move.w  2(a0),d0                ; sky_id
        cmpi.w  #MAX_SKY_ID,d0
        bls.s   .sk_ok
        moveq   #0,d0
.sk_ok: add.w   d0,d0
        lea     sky_rgb_tbl(pc),a0
        move.w  (a0,d0.w),(a1)+         ; col 0 = sky
        bsr.w   ed_cur_theme_ptr
        move.w  12(a0),(a1)+            ; col 1 = curb
        move.w  4(a0),(a1)+             ; col 2 = gnd1
        move.w  8(a0),(a1)+             ; col 3 = road1
        ; Colors 4..15 fixed authentic game palette
        lea     fixed_ui_pal(pc),a0
        moveq   #5,d0
.fp:    move.l  (a0)+,(a1)+
        dbra    d0,.fp
        pea     .ap_sup(pc)
        move.w  #$26,-(sp)
        trap    #14
        addq.l  #6,sp
        movem.l (sp)+,d0/a0-a1
        rts
.ap_sup:
        lea     ed_live_pal,a0
        lea     $ffff8240.w,a1
        moveq   #7,d0
.apl:   move.l  (a0)+,(a1)+
        dbra    d0,.apl
        rts

ed_wait_vbl:
        move.w  #37,-(sp)               ; Vsync
        trap    #14
        addq.l  #2,sp
        rts

; Fast 32,000 B movem.l copy ed_back -> ed_phys
ed_flip_copy:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l ed_back(pc),a0
        movea.l ed_phys(pc),a1
        move.w  #(32000/48)-1,d7        ; 666 * 48 = 31968 B
.fc_lp: movem.l (a0)+,d0-d6/a2-a6       ; 12 regs = 48 B
        movem.l d0-d6/a2-a6,(a1)
        lea     48(a1),a1
        dbra    d7,.fc_lp
        moveq   #7,d7                   ; remaining 32 B
.fc_tl: move.l  (a0)+,(a1)+
        dbra    d7,.fc_tl
        movem.l (sp)+,d0-d7/a0-a6
        rts

; XBIOS Kbdvbase()->mousevec hook
ed_install_mouse:
        move.w  #34,-(sp)               ; Kbdvbase
        trap    #14
        addq.l  #2,sp
        movea.l d0,a0
        move.l  a0,ed_kbdvbase
        move.l  16(a0),ed_old_mousevec
        move.l  #ed_mouse_isr,16(a0)
        rts

ed_restore_mouse:
        move.l  ed_kbdvbase(pc),d0
        beq.s   .rm_r
        movea.l d0,a0
        move.l  ed_old_mousevec(pc),16(a0)
.rm_r:  rts

; IKBD mouse packet ISR: a0 -> [hdr ($f8..$fb), dx.b, dy.b]
ed_mouse_isr:
        movem.l d0-d1,-(sp)
        move.b  (a0),d0
        move.b  d0,d1
        andi.b  #$03,d1
        move.b  d1,ed_mbtn              ; bit 1 = left, bit 0 = right
        move.b  1(a0),d0
        ext.w   d0
        add.w   ed_mx(pc),d0
        bpl.s   .mx0
        moveq   #0,d0
.mx0:   cmpi.w  #319,d0
        ble.s   .mx1
        move.w  #319,d0
.mx1:   move.w  d0,ed_mx
        move.b  2(a0),d0
        ext.w   d0
        add.w   ed_my(pc),d0
        bpl.s   .my0
        moveq   #0,d0
.my0:   cmpi.w  #199,d0
        ble.s   .my1
        move.w  #199,d0
.my1:   move.w  d0,ed_my
        movem.l (sp)+,d0-d1
        rts

; Software masked 8x10 arrow cursor (direct on ed_phys, save/restore 16x10)
ed_cur_restore_flag:
        clr.b   ed_cur_drawn
        rts

ed_cur_tick:
        move.w  ed_mx(pc),d0
        move.w  ed_my(pc),d1
        tst.b   ed_cur_drawn
        beq.s   .do_drw
        cmp.w   ed_cur_x(pc),d0
        bne.s   .do_upd
        cmp.w   ed_cur_y(pc),d1
        beq.s   .ct_r
.do_upd:
        bsr.s   ed_cur_restore_now
.do_drw:
        bsr.s   ed_cur_draw_now
.ct_r:  rts

ed_cur_restore_now:
        tst.b   ed_cur_drawn
        beq.s   .cr_r
        movem.l d0-d3/a0-a1,-(sp)
        movea.l ed_cur_addr(pc),a1
        lea     ed_cur_save,a0
        move.w  ed_cur_rows(pc),d0
        subq.w  #1,d0
.cr_l:  move.l  (a0)+,(a1)
        move.l  (a0)+,4(a1)
        move.l  (a0)+,8(a1)
        move.l  (a0)+,12(a1)
        lea     160(a1),a1
        dbra    d0,.cr_l
        clr.b   ed_cur_drawn
        movem.l (sp)+,d0-d3/a0-a1
.cr_r:  rts

ed_cur_draw_now:
        movem.l d0-d7/a0-a2,-(sp)
        move.w  ed_mx(pc),d0
        move.w  ed_my(pc),d1
        move.w  d0,ed_cur_x
        move.w  d1,ed_cur_y
        move.w  #200,d2
        sub.w   d1,d2
        cmpi.w  #10,d2
        ble.s   .cd_h
        moveq   #10,d2
.cd_h:  move.w  d2,ed_cur_rows
        ; Word-group base (clamp to col 19 = x 304 so 16-byte save stays inside line!)
        move.w  d0,d3
        andi.w  #15,d3                  ; shift 0..15
        move.w  d0,d4
        lsr.w   #4,d4                   ; word col 0..19
        cmpi.w  #19,d4
        blt.s   .cd_gx
        moveq   #18,d4
        move.w  d0,d3
        subi.w  #288,d3
.cd_gx: lsl.w   #3,d4
        move.w  d1,d5
        mulu.w  #160,d5
        add.w   d4,d5
        movea.l ed_phys(pc),a1
        adda.w  d5,a1
        move.l  a1,ed_cur_addr
        ; Save 10 x 16 bytes
        lea     ed_cur_save,a0
        movea.l a1,a2
        move.w  d2,d4
        subq.w  #1,d4
.cd_sv: move.l  (a2),(a0)+
        move.l  4(a2),(a0)+
        move.l  8(a2),(a0)+
        move.l  12(a2),(a0)+
        lea     160(a2),a2
        dbra    d4,.cd_sv
        ; Draw cursor (mask=outline, fill=gold/white)
        lea     cur_mask(pc),a0
        lea     cur_fill(pc),a2
        move.w  d2,d4
        subq.w  #1,d4
.cd_lp: moveq   #0,d5
        move.w  (a0)+,d5                ; outline bits in top 16
        swap    d5
        lsr.l   d3,d5                   ; shifted 32-bit mask
        moveq   #0,d6
        move.w  (a2)+,d6                ; fill bits (color 7 white)
        swap    d6
        lsr.l   d3,d6
        ; Left word group
        swap    d5
        swap    d6
        move.w  d5,d7
        not.w   d7
        and.w   d7,(a1)
        and.w   d7,2(a1)
        and.w   d7,4(a1)
        and.w   d7,6(a1)
        or.w    d6,(a1)
        or.w    d6,2(a1)
        or.w    d6,4(a1)
        ; Right word group (d5.w/d6.w after swap back)
        swap    d5
        swap    d6
        move.w  d5,d7
        not.w   d7
        and.w   d7,8(a1)
        and.w   d7,10(a1)
        and.w   d7,12(a1)
        and.w   d7,14(a1)
        or.w    d6,8(a1)
        or.w    d6,10(a1)
        or.w    d6,12(a1)
        lea     160(a1),a1
        dbra    d4,.cd_lp
        st.b    ed_cur_drawn
        movem.l (sp)+,d0-d7/a0-a2
        rts

; ---------------------------------------------------------------------------
; GEMDOS File I/O & CRC-32
; ---------------------------------------------------------------------------
gemdos_load:
        movem.l d3-d4/a3,-(sp)
        move.l  d0,d4
        movea.l a1,a3
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        move.l  d0,d3
        bmi.s   .gl_e
        move.l  a3,-(sp)
        move.l  d4,-(sp)
        move.w  d3,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d4
        move.w  d3,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        move.l  d4,d0
.gl_e:  movem.l (sp)+,d3-d4/a3
        rts

gemdos_save:
        movem.l d3-d4/a3,-(sp)
        move.l  d0,d4
        movea.l a1,a3
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$3c,-(sp)
        trap    #1
        addq.l  #8,sp
        move.l  d0,d3
        bmi.s   .gs_e
        move.l  a3,-(sp)
        move.l  d4,-(sp)
        move.w  d3,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d4
        move.w  d3,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        move.l  d4,d0
.gs_e:  movem.l (sp)+,d3-d4/a3
        rts

; Read slice at file offset d1, length d2 into a1 from open handle d7
fseek_read:
        movem.l d0-d3/a0-a2,-(sp)
        clr.w   -(sp)                   ; SEEK_SET
        move.w  d7,-(sp)
        move.l  d1,-(sp)
        move.w  #$42,-(sp)              ; Fseek
        trap    #1
        lea     10(sp),sp
        move.l  a1,-(sp)
        move.l  d2,-(sp)
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        movem.l (sp)+,d0-d3/a0-a2
        rts

shc_crc32:
        movem.l d1-d5/a0-a2,-(sp)
        movea.l a0,a2
        move.l  d0,d4
        move.l  $20(a2),d5
        clr.l   $20(a2)
        moveq   #-1,d0
        move.l  #$edb88320,d3
.c1:    moveq   #0,d1
        move.b  (a2)+,d1
        eor.l   d1,d0
        moveq   #7,d2
.c2:    lsr.l   #1,d0
        bcc.s   .c3
        eor.l   d3,d0
.c3:    dbra    d2,.c2
        subq.l  #1,d4
        bne.s   .c1
        not.l   d0
        move.l  d5,$20(a0)
        movem.l (sp)+,d1-d5/a0-a2
        rts

shc_validate:
        movem.l d1-d3/a0,-(sp)
        cmpi.l  #SHC_HDR_SZ+SHC_CRS_SZ,d0
        blt.s   .bad
        cmpi.l  #'SHC1',(a0)
        bne.s   .bad
        cmpi.w  #1,4(a0)
        bne.s   .bad
        moveq   #0,d1
        move.b  6(a0),d1
        beq.s   .bad
        cmpi.w  #SHC_MAX_CRS,d1
        bhi.s   .bad
        move.l  d1,d2
        moveq   #10,d3
        lsl.l   d3,d2
        addi.l  #SHC_HDR_SZ,d2
        cmp.l   d2,d0
        bne.s   .bad
        move.l  $20(a0),d1
        bsr.w   shc_crc32
        cmp.l   d0,d1
        bne.s   .bad
        movem.l (sp)+,d1-d3/a0
        moveq   #0,d0
        rts
.bad:   movem.l (sp)+,d1-d3/a0
        moveq   #-1,d0
        rts

shc_cur_len:
        moveq   #0,d0
        move.b  ed_shc_buf+6,d0
        moveq   #10,d1
        lsl.l   d1,d0
        addi.l  #SHC_HDR_SZ,d0
        rts

; ---------------------------------------------------------------------------
; Selective Real Asset Loader (~120 KB, zero bloat on 1 MB STfm)
; ---------------------------------------------------------------------------
ed_load_assets:
        movem.l d1-d7/a0-a6,-(sp)
        clr.l   ed_bg_cursor
        clr.l   ed_spr_cursor

        ; Clear pointer tables
        lea     ed_bg_ptrs,a0
        moveq   #NUM_BG-1,d0
.zb:    clr.l   (a0)+
        dbra    d0,.zb
        lea     ed_spr_vista,a0
        moveq   #NUM_SPR_SLOTS-1,d0
.zs1:   clr.l   (a0)+
        dbra    d0,.zs1
        lea     ed_spr_thumb,a0
        moveq   #NUM_SPR_SLOTS-1,d0
.zs2:   clr.l   (a0)+
        dbra    d0,.zs2

        ; 1. Open FILES\HANGON.GAM
        clr.w   -(sp)
        pea     fn_gam(pc)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.w   .la_err

        ; Curves ($8fdc, 1024 B), Hills ($93dc, 1024 B), Patterns ($981c, 512 B)
        move.l  #$8fdc-GAME_BASE,d1
        move.l  #1024,d2
        lea     ed_curves,a1
        bsr.w   fseek_read
        move.l  #$93dc-GAME_BASE,d1
        move.l  #1024,d2
        lea     ed_hills,a1
        bsr.w   fseek_read
        move.l  #$981c-GAME_BASE,d1
        move.l  #512,d2
        lea     ed_pats,a1
        bsr.w   fseek_read

        ; Stock courses ($159f4..$169cf, 4060 B)
        move.l  #$159f4-GAME_BASE,d1
        move.l  #4060,d2
        lea     ed_stock_buf,a1
        bsr.w   fseek_read

        ; Built-in horizon bg[5] MOUN @ $03ffa4 (6,528 B)
        move.l  #$03ffa4-GAME_BASE,d1
        move.l  #6528,d2
        lea     ed_bg_pool,a1
        bsr.w   fseek_read
        move.l  a1,ed_bg_ptrs+5*4
        move.l  #6528,ed_bg_cursor

        ; Built-in sprites 0 ($03c124), 1 ($03dc60), 9 ($0419d4)
        moveq   #0,d4
        move.l  #$03c124-GAME_BASE,d5
        bsr.w   ed_pick_read_spr
        moveq   #1,d4
        move.l  #$03dc60-GAME_BASE,d5
        bsr.w   ed_pick_read_spr
        moveq   #9,d4
        move.l  #$0419d4-GAME_BASE,d5
        bsr.w   ed_pick_read_spr

        ; Close HANGON.GAM
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp

        ; 2. Open FILES\SHOGRAFX.DAT and stream external horizons + sprite frames
        clr.w   -(sp)
        pea     fn_dat(pc)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.w   .la_err

        lea     ed_dir_buf,a5
.dl:    move.l  (a5)+,d0
        beq.w   .dl_done
        move.w  (a5)+,d4                ; idx
        move.l  (a5)+,d5                ; file offset in SHOGRAFX.DAT
        move.l  (a5)+,d6                ; size
        cmpi.l  #$008cac,d0
        bne.s   .chk_spr
        ; Horizon bg[d4]
        cmpi.w  #8,d4
        bhi.s   .dl
        move.l  ed_bg_cursor(pc),d3
        move.l  d3,d2
        add.l   d6,d2
        cmpi.l  #BG_POOL_SZ,d2
        bhi.s   .dl
        lea     ed_bg_pool,a1
        adda.l  d3,a1
        move.l  d5,d1
        move.l  d6,d2
        bsr.w   fseek_read
        move.w  d4,d1
        lsl.w   #2,d1
        lea     ed_bg_ptrs,a0
        move.l  a1,(a0,d1.w)
        addq.l  #1,d6
        andi.l  #$fffffffe,d6
        add.l   d6,ed_bg_cursor
        bra.s   .dl
.chk_spr:
        cmpi.l  #$008d10,d0
        bne.s   .dl
        cmpi.w  #31,d4
        bhi.s   .dl
        bsr.w   ed_pick_read_spr
        bra.s   .dl

.dl_done:
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        ifd     ARCADE_2MB
        ; 3. Stream 8 new horizons (BG 9..16) from FILES\SHOEXTLO.DAT
        clr.w   -(sp)
        pea     fn_ext_lo(pc)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.s   .la_no_lo
        moveq   #0,d1
        moveq   #64,d2
        lea     ed_ext_hdr_tmp,a1
        bsr.w   fseek_read
        cmpi.l  #'SH2L',ed_ext_hdr_tmp
        bne.s   .la_clo_lo
        move.l  ed_ext_hdr_tmp+$10,d1   ; hor_tbl_off
        moveq   #32,d2                  ; 8 x u32 file offsets
        lea     ed_ext_hdr_tmp+64,a1
        bsr.w   fseek_read
        lea     ed_ext_hdr_tmp+64,a5
        moveq   #9,d4                   ; bg_id 9..16
.la_bg2:
        move.l  (a5)+,d1                ; file offset inside SHOEXTLO.DAT
        move.l  #6704,d2                ; exact size of each 352x32 ST-format horizon
        move.l  ed_bg_cursor(pc),d3
        move.l  d3,d0
        add.l   d2,d0
        cmpi.l  #BG_POOL_SZ,d0
        bhi.s   .la_clo_lo
        lea     ed_bg_pool,a1
        adda.l  d3,a1
        bsr.w   fseek_read
        move.w  d4,d0
        lsl.w   #2,d0
        lea     ed_bg_ptrs,a0
        move.l  a1,(a0,d0.w)
        add.l   d2,ed_bg_cursor
        addq.w  #1,d4
        cmpi.w  #NUM_BG,d4
        blt.s   .la_bg2
.la_clo_lo:
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
.la_no_lo:
        ; 4. Stream 20 new roadside sprites (7,15,20,21,26 & 32..46) from FILES\SHOEXTHI.DAT
        clr.w   -(sp)
        pea     fn_ext_hi(pc)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.s   .la_no_hi
        moveq   #0,d1
        move.l  #168,d2                 ; 8 B header + 20 x 8 B entries
        lea     ed_ext_hdr_tmp,a1
        bsr.w   fseek_read
        cmpi.l  #'SH2H',ed_ext_hdr_tmp
        bne.s   .la_clo_hi
        moveq   #0,d6
        move.w  ed_ext_hdr_tmp+4,d6     ; count (20)
        beq.s   .la_clo_hi
        cmpi.w  #20,d6
        bls.s   .la_hi_cnt
        moveq   #20,d6
.la_hi_cnt:
        subq.w  #1,d6
        lea     ed_ext_hdr_tmp+8,a5
.la_hi_lp:
        moveq   #0,d4
        move.w  (a5)+,d4                ; slot_id
        addq.l  #2,a5                   ; pad
        move.l  (a5)+,d5                ; chunk file offset inside SHOEXTHI.DAT
        cmpi.w  #MAX_SPR_ID,d4
        bhi.s   .la_hi_nx
        bsr.w   ed_pick_read_spr
.la_hi_nx:
        dbra    d6,.la_hi_lp
.la_clo_hi:
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
.la_no_hi:
        endc
        movem.l (sp)+,d1-d7/a0-a6
        moveq   #0,d0
        rts
.la_err:
        movem.l (sp)+,d1-d7/a0-a6
        moveq   #-1,d0
        rts

; ed_pick_read_spr: d7=open handle, d4=spr_id (0..31), d5=base offset in file
; Reads 128-byte offset table, picks best vista (14<=h<=36, w<=8) & thumb (8<=h<=22, w<=6)
ed_pick_read_spr:
        movem.l d0-d6/a0-a4,-(sp)
        move.l  d5,d1
        move.l  #128,d2
        lea     ed_spr_tbl_tmp,a1
        bsr.w   fseek_read
        move.l  ed_spr_tbl_tmp,d6       ; offs[0] = dummy sentinel (0x80 or 0x100)
        clr.l   ed_tmp_vs_off
        clr.l   ed_tmp_vs_sz
        clr.l   ed_tmp_th_off
        clr.l   ed_tmp_th_sz
        clr.l   ed_tmp_fb_off
        clr.l   ed_tmp_fb_sz
        moveq   #2,d2                   ; scan k=2..25
.ps_lp: move.w  d2,d0
        lsl.w   #2,d0
        lea     ed_spr_tbl_tmp,a0
        move.l  (a0,d0.w),d1            ; rel off
        cmp.l   d6,d1
        ble.w   .ps_nx
        add.l   d5,d1                   ; file off
        move.l  d2,-(sp)
        move.l  d1,-(sp)
        moveq   #4,d2
        lea     ed_spr_hdr_tmp,a1
        bsr.w   fseek_read
        move.l  (sp)+,d1
        move.l  (sp)+,d2
        move.w  ed_spr_hdr_tmp,d0       ; w_cols (exact count 1..N)
        cmpi.w  #1,d0
        blt.w   .ps_nx
        cmpi.w  #8,d0
        bhi.w   .ps_nx
        move.w  ed_spr_hdr_tmp+2,d3     ; h_rows (exact count 1..N)
        cmpi.w  #1,d3
        blt.s   .ps_nx
        cmpi.w  #48,d3
        bhi.s   .ps_nx
        ; Compute frame size = 4 + w * h * 5
        move.w  d0,-(sp)
        move.w  d3,-(sp)
        mulu.w  d3,d0
        mulu.w  #5,d0
        addq.l  #4,d0                   ; d0.l = frame size
        move.w  (sp)+,d3                ; h
        move.w  (sp)+,ed_tmp_w          ; w_cols
        cmpi.l  #1800,d0
        bhi.s   .ps_nx
        ; Save fallback (smallest valid <=36h seen)
        cmpi.w  #36,d3
        bhi.s   .ps_chk_v
        move.l  d1,ed_tmp_fb_off
        move.l  d0,ed_tmp_fb_sz
.ps_chk_v:
        tst.l   ed_tmp_vs_off
        bne.s   .ps_chk_t
        cmpi.w  #14,d3
        blo.s   .ps_chk_t
        cmpi.w  #36,d3
        bhi.s   .ps_chk_t
        move.l  d1,ed_tmp_vs_off
        move.l  d0,ed_tmp_vs_sz
.ps_chk_t:
        tst.l   ed_tmp_th_off
        bne.s   .ps_nx
        cmpi.w  #8,d3
        blo.s   .ps_nx
        cmpi.w  #22,d3
        bhi.s   .ps_nx
        cmpi.w  #6,ed_tmp_w
        bhi.s   .ps_nx
        move.l  d1,ed_tmp_th_off
        move.l  d0,ed_tmp_th_sz
.ps_nx: addq.w  #1,d2
        cmpi.w  #26,d2
        blt.w   .ps_lp
        ; Read vista frame (fallback if needed)
        move.l  ed_tmp_vs_off(pc),d1
        move.l  ed_tmp_vs_sz(pc),d2
        bne.s   .ps_rv
        move.l  ed_tmp_fb_off(pc),d1
        move.l  ed_tmp_fb_sz(pc),d2
        beq.w   .ps_dn
.ps_rv: move.l  ed_spr_cursor(pc),d3
        move.l  d3,d0
        add.l   d2,d0
        cmpi.l  #SPR_POOL_SZ,d0
        bhi.s   .ps_dn
        lea     ed_spr_pool,a1
        adda.l  d3,a1
        bsr.w   fseek_read
        move.w  d4,d0
        lsl.w   #2,d0
        lea     ed_spr_vista,a0
        move.l  a1,(a0,d0.w)
        addq.l  #1,d2
        andi.l  #$fffffffe,d2
        add.l   d2,ed_spr_cursor
        ; Read thumb frame (or reuse vista if none)
        move.l  ed_tmp_th_off(pc),d1
        move.l  ed_tmp_th_sz(pc),d2
        beq.s   .ps_reuse
        move.l  ed_spr_cursor(pc),d3
        move.l  d3,d0
        add.l   d2,d0
        cmpi.l  #SPR_POOL_SZ,d0
        bhi.s   .ps_reuse
        lea     ed_spr_pool,a1
        adda.l  d3,a1
        bsr.w   fseek_read
        move.w  d4,d0
        lsl.w   #2,d0
        lea     ed_spr_thumb,a0
        move.l  a1,(a0,d0.w)
        addq.l  #1,d2
        andi.l  #$fffffffe,d2
        add.l   d2,ed_spr_cursor
        bra.s   .ps_dn
.ps_reuse:
        move.w  d4,d0
        lsl.w   #2,d0
        lea     ed_spr_thumb,a0
        move.l  a1,(a0,d0.w)
.ps_dn: movem.l (sp)+,d0-d6/a0-a4
        rts

; ---------------------------------------------------------------------------
; Load Initial Pack & Decode Stock Courses (read-only from ed_stock_buf)
; ---------------------------------------------------------------------------
ed_load_initial_pack:
        ; 1. Try COURSES\_TEST.SHC
        lea     fn_test_shc(pc),a0
        lea     ed_shc_buf,a1
        move.l  #SHC_MAX_SZ,d0
        bsr.w   gemdos_load
        tst.l   d0
        ble.s   .try_wt
        lea     ed_shc_buf,a0
        bsr.w   shc_validate
        tst.l   d0
        bne.s   .try_wt
        ; Restore bookmark!
        move.b  ed_shc_buf+$19,ed_cur_crs
        move.b  ed_shc_buf+$1a,ed_cur_stg
        move.b  ed_shc_buf+$1b,ed_cur_seg
        move.b  ed_shc_buf+$1c,ed_test_music
        clr.b   ed_shc_buf+$18
        bsr.w   ed_clamp_cursor
        lea     msg_resumed(pc),a0
        bra.w   ed_set_toast
.try_wt:
        ifd     ARCADE_2MB
        ; 2a. On 2 MB Arcade Edition, prefer COURSES\ARCADE.SHC first
        lea     fn_arcade(pc),a0
        lea     ed_shc_buf,a1
        move.l  #SHC_MAX_SZ,d0
        bsr.w   gemdos_load
        tst.l   d0
        ble.s   .try_wt_fb
        lea     ed_shc_buf,a0
        bsr.w   shc_validate
        tst.l   d0
        bne.s   .try_wt_fb
        clr.b   ed_cur_crs
        clr.b   ed_cur_stg
        clr.b   ed_cur_seg
        lea     str_fn_arc(pc),a0
        bsr.w   ed_set_fname
        rts
.try_wt_fb:
        endc
        ; 2. Try COURSES\WORLDTR.SHC
        lea     fn_worldtr(pc),a0
        lea     ed_shc_buf,a1
        move.l  #SHC_MAX_SZ,d0
        bsr.w   gemdos_load
        tst.l   d0
        ble.s   .def_stock
        lea     ed_shc_buf,a0
        bsr.w   shc_validate
        tst.l   d0
        bne.s   .def_stock
        clr.b   ed_cur_crs
        clr.b   ed_cur_stg
        clr.b   ed_cur_seg
        lea     str_fn_wt(pc),a0
        bsr.w   ed_set_fname
        rts
.def_stock:
        moveq   #0,d0                   ; Africa
        bsr.w   ed_load_stock_course
        rts

; ed_load_stock_course: d0 = 0..3 (Africa..Europe) -> builds 1-course SHC1 in ed_shc_buf
ed_load_stock_course:
        movem.l d0-d7/a0-a6,-(sp)
        move.w  d0,d6
        andi.w  #3,d6
        lea     ed_shc_buf,a6
        move.w  #(SHC_HDR_SZ+SHC_CRS_SZ)/4-1,d0
        movea.l a6,a0
.z:     clr.l   (a0)+
        dbra    d0,.z
        move.l  #'SHC1',(a6)
        move.w  #1,4(a6)
        move.b  #1,6(a6)
        ifd     ARCADE_2MB
        move.b  #3,7(a6)                ; FLAG_PER_STAGE | FLAG_ARCADE_2MB
        else
        move.b  #1,7(a6)
        endc
        move.b  #$ff,$1c(a6)
        ; Title = stock name
        move.w  d6,d0
        add.w   d0,d0
        lea     stock_names(pc),a0
        adda.w  (a0,d0.w),a0
        lea     8(a6),a1
        bsr.w   ed_copy_str15
        lea     SHC_HDR_SZ(a6),a5       ; Course 0 rec
        move.w  d6,d0
        add.w   d0,d0
        lea     stock_names(pc),a0
        adda.w  (a0,d0.w),a0
        lea     C_NAME(a5),a1
        bsr.w   ed_copy_str15
        move.w  d6,d0
        add.w   d0,d0
        lea     stock_subs(pc),a0
        adda.w  (a0,d0.w),a0
        lea     C_SUB(a5),a1
        bsr.w   ed_copy_str15
        ; Locate stock struct inside ed_stock_buf (base = $0159f4)
        move.w  d6,d0
        lsl.w   #2,d0
        lea     stock_addrs(pc),a0
        move.l  (a0,d0.w),d1
        subi.l  #$0159f4,d1
        lea     ed_stock_buf,a4
        adda.l  d1,a4                   ; a4 = course struct
        move.l  $28(a4),d5              ; num_stages
        move.b  d5,C_NSTG(a5)
        move.l  $2c(a4),d0
        move.b  d0,C_CROWD(a5)
        move.b  #50,C_INIT_T(a5)
        move.b  #32,C_BONUS_T(a5)
        ; Copy themes (duplicate each 2-stage entry to both stages)
        move.l  $18(a4),d1
        subi.l  #$0159f4,d1
        lea     ed_stock_buf,a2
        adda.l  d1,a2
        lea     C_THEMES(a5),a3
        moveq   #0,d4
.th_lp: move.w  d4,d0
        lsr.w   #1,d0
        mulu.w  #14,d0
        lea     (a2,d0.w),a0
        moveq   #13,d1
.th_c:  move.b  (a0)+,(a3)+
        dbra    d1,.th_c
        addq.w  #1,d4
        cmp.w   d5,d4
        blt.s   .th_lp
        ; Decode per-stage sprite slots
        move.l  $24(a4),d1
        subi.l  #$0159f4,d1
        lea     ed_stock_buf,a2
        adda.l  d1,a2
        lea     ed_tmp_slots(pc),a0
        move.b  #10,(a0)+
        move.b  #4,(a0)+
        move.b  #16,(a0)+
        move.b  #29,(a0)+
        lea     C_SLOTS(a5),a3
        moveq   #0,d4
.sl_lp:
        moveq   #0,d0
.sl_rd: move.b  (a2)+,d0
        cmpi.b  #$ff,d0
        beq.s   .sl_dn
        move.b  (a2)+,d1
        cmpi.b  #1,d0
        blo.s   .sl_rd
        cmpi.b  #4,d0
        bhi.s   .sl_rd
        lea     ed_tmp_slots(pc),a0
        move.b  d1,-1(a0,d0.w)
        bra.s   .sl_rd
.sl_dn: lea     ed_tmp_slots(pc),a0
        move.l  (a0),(a3)+
        addq.w  #1,d4
        cmp.w   d5,d4
        blt.s   .sl_lp
        ; Copy road segments
        move.l  $1c(a4),d1
        subi.l  #$0159f4,d1
        lea     ed_stock_buf,a2
        adda.l  d1,a2
        lea     C_SEGS(a5),a3
        move.w  d5,d0
        lsl.w   #4,d0
        subq.w  #1,d0
.rd_c:  move.b  (a2)+,(a3)+
        dbra    d0,.rd_c
        ; Copy scenery patterns
        move.l  $20(a4),d1
        subi.l  #$0159f4,d1
        lea     ed_stock_buf,a2
        adda.l  d1,a2
        lea     C_PATS(a5),a3
        move.w  d5,d0
        lsl.w   #3,d0
        subq.w  #1,d0
.pt_c:  move.b  (a2)+,(a3)+
        dbra    d0,.pt_c
        ; Fill remaining unused segs with $ff,$00
        move.w  d5,d0
        lsl.w   #3,d0
.pad_s: cmpi.w  #SHC_MAX_SEGS,d0
        bge.s   .pad_ok
        move.w  d0,d1
        add.w   d1,d1
        lea     C_SEGS(a5),a3
        move.b  #$ff,0(a3,d1.w)
        clr.b   1(a3,d1.w)
        addq.w  #1,d0
        bra.s   .pad_s
.pad_ok:
        clr.b   ed_cur_crs
        clr.b   ed_cur_stg
        clr.b   ed_cur_seg
        clr.w   ed_undo_cnt
        lea     str_fn_new(pc),a0
        bsr.w   ed_set_fname
        st.b    ed_dirty
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ed_init_blank_pack: 1-course 4-stage blank coastal pack
ed_init_blank_pack:
        movem.l d0-d3/a0-a1,-(sp)
        lea     ed_shc_buf,a0
        move.w  #(SHC_HDR_SZ+SHC_CRS_SZ)/4-1,d0
.z:     clr.l   (a0)+
        dbra    d0,.z
        lea     ed_shc_buf,a0
        move.l  #'SHC1',(a0)
        move.w  #1,4(a0)
        move.b  #1,6(a0)
        move.b  #1,7(a0)
        move.b  #$ff,$1c(a0)
        lea     str_new_pack(pc),a0
        lea     ed_shc_buf+8,a1
        bsr.w   ed_copy_str15
        lea     ed_shc_buf+SHC_HDR_SZ,a1
        bsr.w   ed_init_blank_course
        clr.b   ed_cur_crs
        clr.b   ed_cur_stg
        clr.b   ed_cur_seg
        clr.w   ed_undo_cnt
        lea     str_fn_new(pc),a0
        bsr.w   ed_set_fname
        st.b    ed_dirty
        movem.l (sp)+,d0-d3/a0-a1
        rts

ed_init_blank_course:
        movem.l d0-d3/a0-a2,-(sp)
        movea.l a1,a2
        move.w  #SHC_CRS_SZ/4-1,d0
        movea.l a2,a0
.z:     clr.l   (a0)+
        dbra    d0,.z
        lea     str_custom_nm(pc),a0
        lea     C_NAME(a2),a1
        bsr.w   ed_copy_str15
        lea     str_custom_sb(pc),a0
        lea     C_SUB(a2),a1
        bsr.w   ed_copy_str15
        move.b  #4,C_NSTG(a2)
        clr.b   C_CROWD(a2)
        move.b  #50,C_INIT_T(a2)
        move.b  #32,C_BONUS_T(a2)
        moveq   #0,d2
.st:    lea     biome_presets(pc),a0    ; SAVANNA preset
        move.w  d2,d0
        mulu.w  #14,d0
        lea     C_THEMES(a2),a1
        adda.w  d0,a1
        moveq   #13,d1
.tc:    move.b  (a0)+,(a1)+
        dbra    d1,.tc
        move.w  d2,d0
        lsl.w   #2,d0
        lea     C_SLOTS(a2),a1
        adda.w  d0,a1
        move.b  #11,(a1)+               ; PLM1
        move.b  #4,(a1)+                ; ROCK
        move.b  #16,(a1)+               ; BARL
        move.b  #29,(a1)+               ; BDGS
        addq.w  #1,d2
        cmpi.w  #SHC_MAX_STG,d2
        blt.s   .st
        lea     C_SEGS(a2),a1
        move.w  #SHC_MAX_SEGS-1,d0
.sg:    move.b  #$ff,(a1)+
        clr.b   (a1)+
        dbra    d0,.sg
        movem.l (sp)+,d0-d3/a0-a2
        rts

; ---------------------------------------------------------------------------
; Course / Stage / Segment Pointer & Undo Helpers
; ---------------------------------------------------------------------------
ed_cur_crs_ptr:
        move.l  d0,-(sp)
        moveq   #0,d0
        move.b  ed_cur_crs(pc),d0
        lsl.w   #8,d0
        lsl.w   #2,d0
        lea     ed_shc_buf+SHC_HDR_SZ,a0
        adda.w  d0,a0
        move.l  (sp)+,d0
        rts

ed_cur_theme_ptr:
        move.l  d0,-(sp)
        bsr.s   ed_cur_crs_ptr
        moveq   #0,d0
        move.b  ed_cur_stg(pc),d0
        mulu.w  #14,d0
        adda.w  #C_THEMES,a0
        adda.w  d0,a0
        move.l  (sp)+,d0
        rts

ed_cur_slots_ptr:
        move.l  d0,-(sp)
        bsr.s   ed_cur_crs_ptr
        moveq   #0,d0
        move.b  ed_cur_stg(pc),d0
        lsl.w   #2,d0
        adda.w  #C_SLOTS,a0
        adda.w  d0,a0
        move.l  (sp)+,d0
        rts

ed_seg_ptr:
        ; d0.b = seg 0..7 in current stage -> a0
        movem.l d0-d1,-(sp)
        bsr.s   ed_cur_crs_ptr
        moveq   #0,d1
        move.b  ed_cur_stg(pc),d1
        lsl.w   #3,d1
        andi.w  #7,d0
        add.w   d1,d0
        add.w   d0,d0
        adda.w  #C_SEGS,a0
        adda.w  d0,a0
        movem.l (sp)+,d0-d1
        rts

ed_pat_ptr:
        movem.l d0-d1,-(sp)
        bsr.w   ed_cur_crs_ptr
        moveq   #0,d1
        move.b  ed_cur_stg(pc),d1
        lsl.w   #3,d1
        andi.w  #7,d0
        add.w   d1,d0
        adda.w  #C_PATS,a0
        adda.w  d0,a0
        movem.l (sp)+,d0-d1
        rts

ed_clamp_cursor:
        move.b  ed_shc_buf+6,d0
        subq.b  #1,d0
        cmp.b   ed_cur_crs(pc),d0
        bcc.s   .cc1
        move.b  d0,ed_cur_crs
.cc1:   bsr.w   ed_cur_crs_ptr
        move.b  C_NSTG(a0),d0
        subq.b  #1,d0
        cmp.b   ed_cur_stg(pc),d0
        bcc.s   .cc2
        move.b  d0,ed_cur_stg
.cc2:   andi.b  #7,ed_cur_seg
        rts

ed_push_undo:
        movem.l d0-d1/a0-a1,-(sp)
        move.w  ed_undo_head(pc),d0
        mulu.w  #SHC_MAX_SZ,d0
        lea     ed_undo_ring,a1
        adda.l  d0,a1
        lea     ed_shc_buf,a0
        move.w  #SHC_MAX_SZ/4-1,d1
.u_c:   move.l  (a0)+,(a1)+
        dbra    d1,.u_c
        addq.w  #1,ed_undo_head
        cmpi.w  #UNDO_SLOTS,ed_undo_head
        blt.s   .u_w
        clr.w   ed_undo_head
.u_w:   cmpi.w  #UNDO_SLOTS,ed_undo_cnt
        bge.s   .u_r
        addq.w  #1,ed_undo_cnt
.u_r:   movem.l (sp)+,d0-d1/a0-a1
        rts

ed_do_undo:
        tst.w   ed_undo_cnt
        beq.s   .un_e
        movem.l d0-d1/a0-a1,-(sp)
        subq.w  #1,ed_undo_cnt
        subq.w  #1,ed_undo_head
        bpl.s   .un_ok
        move.w  #UNDO_SLOTS-1,ed_undo_head
.un_ok: move.w  ed_undo_head(pc),d0
        mulu.w  #SHC_MAX_SZ,d0
        lea     ed_undo_ring,a0
        adda.l  d0,a0
        lea     ed_shc_buf,a1
        move.w  #SHC_MAX_SZ/4-1,d1
.un_c:  move.l  (a0)+,(a1)+
        dbra    d1,.un_c
        bsr.w   ed_clamp_cursor
        lea     msg_undone(pc),a0
        bsr.w   ed_set_toast
        st.b    ed_dirty
        movem.l (sp)+,d0-d1/a0-a1
.un_e:  rts

; Compute cumulative H7 altitude balance across active course -> d0.w (signed)
ed_calc_h7:
        movem.l d1-d3/a0,-(sp)
        bsr.w   ed_cur_crs_ptr
        moveq   #0,d1
        move.b  C_NSTG(a0),d1
        lsl.w   #3,d1
        subq.w  #1,d1
        adda.w  #C_SEGS,a0
        moveq   #0,d0
.h7_l:  move.b  1(a0),d2
        addq.l  #2,a0
        move.b  d2,d3
        lsr.b   #5,d3
        andi.b  #7,d3
        cmpi.b  #7,d3
        bne.s   .h7_n
        btst    #4,d2
        beq.s   .h7_p
        subq.w  #1,d0
        bra.s   .h7_n
.h7_p:  addq.w  #1,d0
.h7_n:  dbra    d1,.h7_l
        movem.l (sp)+,d1-d3/a0
        rts

; Auto-fix H7 balance by balancing the last segment of the current/final stage
ed_fix_h7:
        bsr.w   ed_calc_h7
        tst.w   d0
        beq.s   .fx_ok
        bsr.w   ed_push_undo
        bsr.w   ed_cur_crs_ptr
        moveq   #0,d1
        move.b  C_NSTG(a0),d1
        lsl.w   #3,d1
        subq.w  #2,d1                   ; second-to-last seg of course
        add.w   d1,d1
        adda.w  #C_SEGS,a0
        adda.w  d1,a0
        tst.w   d0
        bpl.s   .fx_dn
        ; Need H7 UP ($e0)
        andi.b  #$0f,1(a0)
        ori.b   #$e0,1(a0)
        bra.s   .fx_msg
.fx_dn:
        ; Need H7 DOWN ($f0)
        andi.b  #$0f,1(a0)
        ori.b   #$f0,1(a0)
.fx_msg:
        lea     msg_h7_fix(pc),a0
        bsr.w   ed_set_toast
        st.b    ed_dirty
.fx_ok: rts

ed_set_toast:
        movem.l a0-a1,-(sp)
        lea     ed_msg_buf,a1
.st_l:  move.b  (a0)+,(a1)+
        bne.s   .st_l
        move.w  #70,ed_msg_timer
        st.b    ed_dirty
        movem.l (sp)+,a0-a1
        rts

ed_set_fname:
        movem.l d0/a0-a1,-(sp)
        lea     ed_cur_fname,a1
        moveq   #12,d0
.sf_l:  move.b  (a0)+,(a1)+
        dbeq    d0,.sf_l
        clr.b   (a1)
        movem.l (sp)+,d0/a0-a1
        rts

ed_copy_str15:
        movem.l d0/a0-a1,-(sp)
        moveq   #14,d0
.cs_l:  move.b  (a0)+,d1
        beq.s   .cs_z
        move.b  d1,(a1)+
        dbra    d0,.cs_l
        clr.b   (a1)
        bra.s   .cs_r
.cs_z:  clr.b   (a1)+
        dbra    d0,.cs_z
.cs_r:  movem.l (sp)+,d0/a0-a1
        rts

; ---------------------------------------------------------------------------
; Real Game Graphics Primitives & Backbuffer Drawing
; ---------------------------------------------------------------------------
; ed_plot: d0=x, d1=y, d4=color (0..15) onto ed_back
ed_plot:
        movem.l d0-d3/a0,-(sp)
        cmpi.w  #319,d0
        bhi.s   .ep_r
        cmpi.w  #199,d1
        bhi.s   .ep_r
        movea.l ed_back(pc),a0
        move.w  d1,d2
        mulu.w  #160,d2
        adda.w  d2,a0
        move.w  d0,d2
        lsr.w   #1,d2
        andi.w  #$fff8,d2
        adda.w  d2,a0
        not.w   d0
        andi.w  #15,d0
        moveq   #0,d2
        bset    d0,d2
        move.w  d2,d3
        not.w   d3
        btst    #0,d4
        bne.s   .p0
        and.w   d3,(a0)
        bra.s   .p1c
.p0:    or.w    d2,(a0)
.p1c:   btst    #1,d4
        bne.s   .p1
        and.w   d3,2(a0)
        bra.s   .p2c
.p1:    or.w    d2,2(a0)
.p2c:   btst    #2,d4
        bne.s   .p2
        and.w   d3,4(a0)
        bra.s   .p3c
.p2:    or.w    d2,4(a0)
.p3c:   btst    #3,d4
        bne.s   .p3
        and.w   d3,6(a0)
        bra.s   .ep_r
.p3:    or.w    d2,6(a0)
.ep_r:  movem.l (sp)+,d0-d3/a0
        rts

; Fast horizontal span fill: d0=x1, d2=x2 (inclusive), d1=y, d4=color (0..15)
ed_hline:
        movem.l d0-d7/a0-a1,-(sp)
        cmpi.w  #199,d1
        bhi.w   .hl_r
        tst.w   d0
        bpl.s   .hl_x0
        moveq   #0,d0
.hl_x0: cmpi.w  #319,d2
        ble.s   .hl_x1
        move.w  #319,d2
.hl_x1: cmp.w   d2,d0
        bgt.w   .hl_r
        ; Build 4 plane fill words in d6/d7? Simpler word-span fill!
        movea.l ed_back(pc),a0
        move.w  d1,d3
        mulu.w  #160,d3
        adda.w  d3,a0
        move.w  d0,d5
        lsr.w   #4,d5                   ; first word group
        move.w  d2,d6
        lsr.w   #4,d6                   ; last word group
        move.w  d5,d3
        lsl.w   #3,d3
        adda.w  d3,a0
        ; Build left mask in d3, right mask in d7
        move.w  d0,d3
        andi.w  #15,d3
        move.w  #$ffff,d0
        lsr.w   d3,d0                   ; left mask (1s from x0%16..15)
        move.w  d2,d3
        andi.w  #15,d3
        moveq   #15,d7
        sub.w   d3,d7
        move.w  #$ffff,d3
        lsl.w   d7,d3                   ; right mask (1s from 0..x2%16)
        cmp.w   d5,d6
        bne.s   .hl_multi
        and.w   d3,d0
        bsr.s   .hl_masked
        bra.s   .hl_r
.hl_multi:
        bsr.s   .hl_masked
        addq.l  #8,a0
        addq.w  #1,d5
        cmp.w   d6,d5
        bge.s   .hl_end
        ; Full middle groups: compute plane pair longs into d1/d2
        moveq   #0,d1
        btst    #0,d4
        beq.s   .mp1
        ori.l   #$ffff0000,d1
.mp1:   btst    #1,d4
        beq.s   .mp2
        ori.w   #$ffff,d1
.mp2:   moveq   #0,d2
        btst    #2,d4
        beq.s   .mp3
        ori.l   #$ffff0000,d2
.mp3:   btst    #3,d4
        beq.s   .mp4
        ori.w   #$ffff,d2
.mp4:   move.w  d6,d7
        sub.w   d5,d7
        subq.w  #1,d7
.hl_ml: move.l  d1,(a0)+
        move.l  d2,(a0)+
        dbra    d7,.hl_ml
.hl_end:
        move.w  d3,d0
        bsr.s   .hl_masked
.hl_r:  movem.l (sp)+,d0-d7/a0-a1
        rts
.hl_masked:
        move.w  d0,d7
        not.w   d7
        btst    #0,d4
        bne.s   .hm0
        and.w   d7,(a0)
        bra.s   .hm1c
.hm0:   or.w    d0,(a0)
.hm1c:  btst    #1,d4
        bne.s   .hm1
        and.w   d7,2(a0)
        bra.s   .hm2c
.hm1:   or.w    d0,2(a0)
.hm2c:  btst    #2,d4
        bne.s   .hm2
        and.w   d7,4(a0)
        bra.s   .hm3c
.hm2:   or.w    d0,4(a0)
.hm3c:  btst    #3,d4
        bne.s   .hm3
        and.w   d7,6(a0)
        rts
.hm3:   or.w    d0,6(a0)
        rts

; ed_fill_rect: d0=x, d1=y, d2=w, d3=h, d4=color
ed_fill_rect:
        movem.l d0-d3/d5-d6,-(sp)
        tst.w   d2
        ble.s   .fr_r
        tst.w   d3
        ble.s   .fr_r
        move.w  d2,d6
        add.w   d0,d6
        subq.w  #1,d6                   ; x2
        move.w  d3,d5
        subq.w  #1,d5
        move.w  d6,d2
.fr_l:  bsr.w   ed_hline
        addq.w  #1,d1
        dbra    d5,.fr_l
.fr_r:  movem.l (sp)+,d0-d3/d5-d6
        rts

; ed_frame: d0=x, d1=y, d2=w, d3=h, d4=border
ed_frame:
        movem.l d0-d5,-(sp)
        move.w  d0,d5
        add.w   d2,d5
        subq.w  #1,d5
        move.w  d5,d2
        bsr.w   ed_hline                ; top
        movem.l (sp),d0-d5
        add.w   d3,d1
        subq.w  #1,d1
        move.w  d0,d5
        add.w   d2,d5
        subq.w  #1,d5
        move.w  d5,d2
        bsr.w   ed_hline                ; bottom
        movem.l (sp),d0-d5
        moveq   #1,d2
        bsr.w   ed_fill_rect            ; left
        movem.l (sp),d0-d5
        add.w   d2,d0
        subq.w  #1,d0
        moveq   #1,d2
        bsr.w   ed_fill_rect            ; right
        movem.l (sp)+,d0-d5
        rts

; ed_box: d0=x, d1=y, d2=w, d3=h, d4=fill, d5=border
ed_box:
        movem.l d0-d5,-(sp)
        bsr.w   ed_fill_rect
        movem.l (sp),d0-d5
        move.w  d5,d4
        bsr.w   ed_frame
        movem.l (sp)+,d0-d5
        rts

; ed_line (Bresenham): d0=x0, d1=y0, d2=x1, d3=y1, d4=color
ed_line:
        movem.l d0-d7/a0-a3,-(sp)
        move.w  d2,d5
        sub.w   d0,d5                   ; dx >= 0
        movea.w #1,a0                   ; sx
        bpl.s   .lx
        neg.w   d5
        movea.w #-1,a0
.lx:    move.w  d3,d6
        sub.w   d1,d6                   ; dy >= 0
        movea.w #1,a1                   ; sy
        bpl.s   .ly
        neg.w   d6
        movea.w #-1,a1
.ly:    move.w  d6,a2
        suba.w  a2,a2
        suba.w  d6,a2                   ; a2 = -dy
        move.w  d5,d7
        sub.w   d6,d7                   ; err = dx - dy
.llp:   bsr.w   ed_plot
        cmp.w   d2,d0
        bne.s   .lgo
        cmp.w   d3,d1
        beq.s   .ldn
.lgo:   move.w  d7,a3
        add.w   a3,a3                   ; a3 = e2 = 2*err
        cmpa.w  a2,a3                   ; e2 > -dy ?
        ble.s   .lnx
        sub.w   d6,d7
        add.w   a0,d0
.lnx:   cmpa.w  d5,a3                   ; e2 < dx ?
        bge.s   .llp
        add.w   d5,d7
        add.w   a1,d1
        bra.s   .llp
.ldn:   movem.l (sp)+,d0-d7/a0-a3
        rts

; ---------------------------------------------------------------------------
; 5x7 Font String Renderer & Number Formatting
; ---------------------------------------------------------------------------
ed_str:
        ; a0=cstr, d0=x, d1=y, d4=color (5x7 glyphs in 6x8 cells, lowercase auto-upper)
        movem.l d0-d7/a0-a2,-(sp)
.es_ch: moveq   #0,d3
        move.b  (a0)+,d3
        beq.s   .es_end
        cmpi.b  #'a',d3
        blo.s   .es_up
        cmpi.b  #'z',d3
        bhi.s   .es_up
        subi.b  #32,d3
.es_up: cmpi.b  #' ',d3
        blo.s   .es_sp
        cmpi.b  #'_',d3
        bhi.s   .es_sp
        subi.b  #' ',d3
        mulu.w  #5,d3
        lea     ed_font5(pc),a2
        adda.w  d3,a2
        move.w  d0,-(sp)
        moveq   #4,d6
.es_c:  move.b  (a2)+,d7
        move.w  d1,-(sp)
        moveq   #6,d3
.es_r:  lsr.b   #1,d7
        bcc.s   .es_nr
        bsr.w   ed_plot
.es_nr: addq.w  #1,d1
        dbra    d3,.es_r
        move.w  (sp)+,d1
        addq.w  #1,d0
        dbra    d6,.es_c
        move.w  (sp)+,d0
.es_sp: addq.w  #6,d0
        bra.s   .es_ch
.es_end:
        movem.l (sp)+,d0-d7/a0-a2
        rts

; Format unsigned d0 (0..99) into 2 ASCII digits at (a1)+
ed_fmt_u2:
        movem.l d0-d1,-(sp)
        andi.l  #$ffff,d0
        divu.w  #10,d0
        addi.b  #'0',d0
        move.b  d0,(a1)+
        swap    d0
        addi.b  #'0',d0
        move.b  d0,(a1)+
        movem.l (sp)+,d0-d1
        rts

; Draw simple clickable button: d0=x, d1=y, d2=w, d3=h, d4=fill, d5=border, d6=textcol, a0=str
ed_btn:
        movem.l d0-d6/a0,-(sp)
        bsr.w   ed_box
        movem.l (sp),d0-d6/a0
        ; Vertically center 7px text inside h
        subq.w  #7,d3
        lsr.w   #1,d3
        add.w   d3,d1
        addq.w  #3,d0
        move.w  d6,d4
        bsr.w   ed_str
        movem.l (sp)+,d0-d6/a0
        rts

; ---------------------------------------------------------------------------
; Real Game Asset Blitters (Horizons & Column-Major 5-byte Sprites)
; ---------------------------------------------------------------------------
; ed_blit_horizon:
;   d0 = bg_id (0..8)
;   d1 = dst_x (pixel, snapped to 16-px group!)
;   d2 = dst_y_bottom (bottom row of horizon inside viewport, exclusive)
;   d3 = w_groups (16-px groups to draw, 1..22)
;   d4 = pan_groups (0..21-w_groups)
;   d5 = clip_y0 (top row clip inclusive)
;   d6 = clip_y1 (bottom row clip exclusive)
ed_blit_horizon:
        movem.l d0-d7/a0-a6,-(sp)
        cmpi.w  #MAX_BG_ID,d0
        bhi.w   .bh_r
        lsl.w   #2,d0
        lea     ed_bg_ptrs,a0
        movea.l (a0,d0.w),a0
        cmpa.w  #0,a0
        beq.w   .bh_r
        ; Header: o0.l, o1.l, o2.l, h0.b, h1.b, h2.b, w_cols.b (44 -> 176 B/row = 22 groups)
        move.l  0(a0),d0
        lea     (a0,d0.l),a3            ; o0 base
        move.l  4(a0),d0
        lea     (a0,d0.l),a4            ; o1 base
        move.l  8(a0),d0
        lea     (a0,d0.l),a5            ; o2 mask base
        moveq   #0,d0
        move.b  12(a0),d0               ; h0
        moveq   #0,d7
        move.b  13(a0),d7               ; h1
        move.w  d0,ed_tmp_h0
        move.w  d7,ed_tmp_h1
        moveq   #0,d0
        move.b  14(a0),d0               ; h2 (overlap)
        move.w  d0,ed_tmp_h2
        ; Total height = h0 + h1 - h2
        move.w  ed_tmp_h0(pc),d7
        add.w   ed_tmp_h1(pc),d7
        sub.w   d0,d7                   ; total_h
        ; top_y = dst_y_bottom - total_h
        move.w  d2,ed_tmp_y0
        sub.w   d7,ed_tmp_y0
        move.w  ed_tmp_h0(pc),d0
        sub.w   ed_tmp_h2(pc),d0
        move.w  d0,ed_tmp_top_rows      ; pure o0 rows
        ; Dst X group byte offset
        lsr.w   #4,d1
        lsl.w   #3,d1
        move.w  d1,ed_tmp_dx
        ; Pan offsets
        move.w  d4,ed_tmp_pan           ; pan in 16-px groups
        ; Iterate row r = 0..total_h-1
        moveq   #0,d0                   ; r
.bh_row:
        cmp.w   d7,d0
        bge.w   .bh_r
        move.w  ed_tmp_y0(pc),d1
        add.w   d0,d1                   ; screen y
        cmp.w   d5,d1
        blt.w   .bh_nxt
        cmp.w   d6,d1
        bge.w   .bh_r
        ; Dst row pointer
        movea.l ed_back(pc),a1
        move.w  d1,d2
        mulu.w  #160,d2
        adda.w  d2,a1
        adda.w  ed_tmp_dx(pc),a1
        ; Classify row: < top_rows (pure o0), < h0 (overlap o0&m|o1), else (pure o1)
        cmp.w   ed_tmp_top_rows(pc),d0
        bge.s   .bh_ovl
        ; Pure o0 row (remap Color 2 sky -> Color 0 COL_SKY)
        move.w  d0,d2
        mulu.w  #176,d2
        lea     (a3,d2.w),a2
        move.w  ed_tmp_pan(pc),d2
        lsl.w   #3,d2
        adda.w  d2,a2
        movem.l d5-d7,-(sp)
        move.w  d3,d2
        subq.w  #1,d2
.bh_c0: move.w  (a2)+,d1
        move.w  (a2)+,d4
        move.w  (a2)+,d5
        move.w  (a2)+,d6
        move.w  d1,d7
        or.w    d5,d7
        or.w    d6,d7
        not.w   d7
        and.w   d4,d7
        eor.w   d7,d4
        move.w  d1,(a1)+
        move.w  d4,(a1)+
        move.w  d5,(a1)+
        move.w  d6,(a1)+
        dbra    d2,.bh_c0
        movem.l (sp)+,d5-d7
        bra.w   .bh_nxt
.bh_ovl:
        cmp.w   ed_tmp_h0(pc),d0
        bge.s   .bh_bot
        ; Overlap row: o0[r], o1[r - top_rows], mask o2[r - top_rows] (remap Color 2 -> Color 0)
        move.w  d0,d2
        mulu.w  #176,d2
        lea     (a3,d2.w),a2            ; o0
        move.w  d0,d2
        sub.w   ed_tmp_top_rows(pc),d2
        move.w  d2,ed_tmp_w
        mulu.w  #176,d2
        lea     (a4,d2.w),a6            ; o1
        move.w  ed_tmp_w(pc),d2
        mulu.w  #44,d2
        lea     (a5,d2.w),a0            ; o2 mask (1 word / 16-px group!)
        move.w  ed_tmp_pan(pc),d2
        lsl.w   #3,d2
        adda.w  d2,a2
        adda.w  d2,a6
        move.w  ed_tmp_pan(pc),d2
        add.w   d2,d2
        adda.w  d2,a0
        movem.l d0/d5-d7,-(sp)
        move.w  d3,d2
        subq.w  #1,d2
.bh_cm: move.w  (a0)+,d0                ; 16-bit mask word (1=sky/keep o0, 0=replace o1)
        move.w  (a2)+,d1
        and.w   d0,d1
        or.w    (a6)+,d1
        move.w  (a2)+,d4
        and.w   d0,d4
        or.w    (a6)+,d4
        move.w  (a2)+,d5
        and.w   d0,d5
        or.w    (a6)+,d5
        move.w  (a2)+,d6
        and.w   d0,d6
        or.w    (a6)+,d6
        move.w  d1,d7
        or.w    d5,d7
        or.w    d6,d7
        not.w   d7
        and.w   d4,d7
        eor.w   d7,d4
        move.w  d1,(a1)+
        move.w  d4,(a1)+
        move.w  d5,(a1)+
        move.w  d6,(a1)+
        dbra    d2,.bh_cm
        movem.l (sp)+,d0/d5-d7
        bra.w   .bh_nxt
.bh_bot:
        ; Pure o1 row (remap Color 2 -> Color 0)
        move.w  d0,d2
        sub.w   ed_tmp_top_rows(pc),d2
        mulu.w  #176,d2
        lea     (a4,d2.w),a2
        move.w  ed_tmp_pan(pc),d2
        lsl.w   #3,d2
        adda.w  d2,a2
        movem.l d5-d7,-(sp)
        move.w  d3,d2
        subq.w  #1,d2
.bh_c1: move.w  (a2)+,d1
        move.w  (a2)+,d4
        move.w  (a2)+,d5
        move.w  (a2)+,d6
        move.w  d1,d7
        or.w    d5,d7
        or.w    d6,d7
        not.w   d7
        and.w   d4,d7
        eor.w   d7,d4
        move.w  d1,(a1)+
        move.w  d4,(a1)+
        move.w  d5,(a1)+
        move.w  d6,(a1)+
        dbra    d2,.bh_c1
        movem.l (sp)+,d5-d7
.bh_nxt:
        addq.w  #1,d0
        bra.w   .bh_row
.bh_r:  movem.l (sp)+,d0-d7/a0-a6
        rts

; ed_blit_sprite:
;   a0 = sprite frame ptr (w_m1.w, h_m1.w, col-major h*5 bytes (mask,p0,p1,p2,p3))
;   d0 = center_x (snapped to 8-px column)
;   d1 = bottom_y (bottom exclusive, sprite grows upward)
;   d2 = clip_x0, d3 = clip_x1 (inclusive), d4 = clip_y0, d5 = clip_y1 (inclusive)
ed_blit_sprite:
        movem.l d0-d7/a0-a3,-(sp)
        cmpa.w  #0,a0
        beq.w   .bs_r
        move.w  (a0)+,d6                ; w_cols (exact count 1..N, each 8 px wide)
        move.w  (a0)+,d7                ; h_rows (exact count 1..N)
        ; start_x byte col = (center_x - w_cols*4) >> 3
        move.w  d1,-(sp)
        move.w  d6,d1
        lsl.w   #2,d1
        sub.w   d1,d0
        move.w  (sp)+,d1                ; restore bottom_y!
        asr.w   #3,d0                   ; col_x (0..39)
        ; start_y = bottom_y - h_rows
        sub.w   d7,d1
        ; Save clip bounds in temps
        move.w  d2,ed_clip_x0
        move.w  d3,ed_clip_x1
        move.w  d4,ed_clip_y0
        move.w  d5,ed_clip_y1
        move.w  d7,ed_tmp_h
        move.w  d1,ed_tmp_y0
        move.w  d0,ed_tmp_cx
        subq.w  #1,d6                   ; col dbra
.bs_col:
        ; Check column pixel range [col_x*8 .. col_x*8+7] vs clip_x0..clip_x1
        move.w  ed_tmp_cx(pc),d0
        lsl.w   #3,d0
        cmp.w   ed_clip_x0(pc),d0
        blt.s   .bs_skip_col
        addq.w  #7,d0
        cmp.w   ed_clip_x1(pc),d0
        bgt.s   .bs_skip_col
        ; Compute column byte offset in ST-Low row: (col/2)*8 + (col&1)
        move.w  ed_tmp_cx(pc),d0
        moveq   #0,d1
        lsr.w   #1,d0
        roxl.w  #1,d1
        lsl.w   #3,d0
        add.w   d1,d0                   ; row byte offset
        move.w  ed_tmp_h(pc),d7
        subq.w  #1,d7
        move.w  ed_tmp_y0(pc),d2
.bs_row:
        cmp.w   ed_clip_y0(pc),d2
        blt.s   .bs_sr
        cmp.w   ed_clip_y1(pc),d2
        bgt.s   .bs_sr
        movea.l ed_back(pc),a1
        move.w  d2,d3
        mulu.w  #160,d3
        adda.w  d3,a1
        adda.w  d0,a1
        move.b  (a0)+,d3                ; mask
        move.b  (a1),d4
        and.b   d3,d4
        or.b    (a0)+,d4
        move.b  d4,(a1)
        move.b  2(a1),d4
        and.b   d3,d4
        or.b    (a0)+,d4
        move.b  d4,2(a1)
        move.b  4(a1),d4
        and.b   d3,d4
        or.b    (a0)+,d4
        move.b  d4,4(a1)
        move.b  6(a1),d4
        and.b   d3,d4
        or.b    (a0)+,d4
        move.b  d4,6(a1)
        bra.s   .bs_nr
.bs_sr: addq.l  #5,a0
.bs_nr: addq.w  #1,d2
        dbra    d7,.bs_row
        bra.s   .bs_nc
.bs_skip_col:
        move.w  ed_tmp_h(pc),d0
        mulu.w  #5,d0
        adda.w  d0,a0
.bs_nc: addq.w  #1,ed_tmp_cx
        dbra    d6,.bs_col
.bs_r:  movem.l (sp)+,d0-d7/a0-a3
        rts

; ed_draw_chev_icon: crisp vector warning sign for CHEV0 (d2=0, '>') & CHEV1 (d2=1, '<')
;   d0 = center_x, d1 = bottom_y, d2 = spr_id (0 or 1)
ed_draw_chev_icon:
        movem.l d0-d6,-(sp)
        move.w  d0,d5
        move.w  d1,d6
        ; Post under sign plaque
        move.w  d5,d0
        subq.w  #1,d0
        move.w  d6,d1
        subq.w  #6,d1
        moveq   #2,d2
        moveq   #6,d3
        moveq   #COL_SLV,d4
        bsr.w   ed_fill_rect
        ; White sign plaque with red border (16x13)
        move.w  d5,d0
        subq.w  #8,d0
        move.w  d6,d1
        subi.w  #19,d1
        moveq   #16,d2
        moveq   #13,d3
        moveq   #COL_WHT,d4
        moveq   #COL_RED,d5
        bsr.w   ed_box
        movem.l (sp),d0-d6
        move.w  d0,d5
        move.w  d1,d6
        moveq   #COL_RED,d4
        tst.w   d2
        bne.s   .cv_left
        ; Bold right chevron '>'
        move.w  d5,d0
        subq.w  #3,d0
        move.w  d6,d1
        subi.w  #16,d1
        move.w  d5,d2
        addq.w  #2,d2
        move.w  d6,d3
        subi.w  #13,d3
        bsr.w   ed_line
        addq.w  #1,d0
        addq.w  #1,d2
        bsr.w   ed_line
        move.w  d5,d0
        addq.w  #2,d0
        move.w  d6,d1
        subi.w  #13,d1
        move.w  d5,d2
        subq.w  #3,d2
        move.w  d6,d3
        subi.w  #10,d3
        bsr.w   ed_line
        addq.w  #1,d0
        addq.w  #1,d2
        bsr.w   ed_line
        bra.s   .cv_dn
.cv_left:
        ; Bold left chevron '<'
        move.w  d5,d0
        addq.w  #3,d0
        move.w  d6,d1
        subi.w  #16,d1
        move.w  d5,d2
        subq.w  #2,d2
        move.w  d6,d3
        subi.w  #13,d3
        bsr.w   ed_line
        subq.w  #1,d0
        subq.w  #1,d2
        bsr.w   ed_line
        move.w  d5,d0
        subq.w  #2,d0
        move.w  d6,d1
        subi.w  #13,d1
        move.w  d5,d2
        addq.w  #3,d2
        move.w  d6,d3
        subi.w  #10,d3
        bsr.w   ed_line
        subq.w  #1,d0
        subq.w  #1,d2
        bsr.w   ed_line
.cv_dn: movem.l (sp)+,d0-d6
        rts

; ---------------------------------------------------------------------------
; Full Screen Renderer (renders ed_back cleanly at 320x200)
; ---------------------------------------------------------------------------
ed_render_all:
        movem.l d0-d7/a0-a6,-(sp)
        ; 1. Background fill (COL_NAVY = 10)
        movea.l ed_back(pc),a0
        move.w  #4000-1,d0
        move.l  #$0000ffff,d1           ; p0=0, p1=$ffff (col 2? No! col 10 = p1+p3 = $0000ffff, $0000ffff!)
        move.l  #$0000ffff,d2
.clr:   move.l  d1,(a0)+
        move.l  d2,(a0)+
        dbra    d0,.clr

        ; 2. Top Header Bar (y=0..11)
        bsr.w   ed_render_topbar

        ; 3. Top-Left: Live WYSIWYG 3D Vista (x=2..177, y=13..105)
        bsr.w   ed_render_vista

        ; 4. Top-Right: Contextual Mode Panel or Interactive 2D Map (x=180..317, y=13..105)
        bsr.w   ed_render_right_panel

        ; 5. Middle: 8 Visual Segment Cards + Continuous Elevation Ribbon
        bsr.w   ed_render_timeline
        bsr.w   ed_render_elev_ribbon

        ; 6. Bottom Command Bar (y=184..199)
        bsr.w   ed_render_bottom_bar

        ; 7. Toast banner overlay (when ed_msg_timer > 0 and no modal open)
        tst.b   ed_modal
        bne.s   .chk_mod
        tst.w   ed_msg_timer
        beq.s   .chk_mod
        moveq   #60,d0
        moveq   #16,d1
        move.w  #200,d2
        moveq   #13,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_GOLD,d5
        bsr.w   ed_box
        lea     ed_msg_buf,a0
        moveq   #68,d0
        moveq   #19,d1
        moveq   #COL_GOLD,d4
        bsr.w   ed_str
.chk_mod:
        ; 8. Active Modal Overlay
        moveq   #0,d0
        move.b  ed_modal(pc),d0
        beq.s   .ra_dn
        cmpi.b  #MOD_SPR,d0
        bne.s   .m2
        bsr.w   ed_render_mod_spr
        bra.s   .ra_dn
.m2:    cmpi.b  #MOD_BG,d0
        bne.s   .m3
        bsr.w   ed_render_mod_bg
        bra.s   .ra_dn
.m3:    cmpi.b  #MOD_PAL,d0
        bne.s   .m4
        bsr.w   ed_render_mod_pal
        bra.s   .ra_dn
.m4:    cmpi.b  #MOD_CRSE,d0
        bne.s   .m5
        bsr.w   ed_render_mod_crse
        bra.s   .ra_dn
.m5:    cmpi.b  #MOD_TEST,d0
        bne.s   .m6
        bsr.w   ed_render_mod_test
        bra.s   .ra_dn
.m6:    bsr.w   ed_render_mod_file
.ra_dn: movem.l (sp)+,d0-d7/a0-a6
        rts

; ---- Top Bar (y=0..11) -----------------------------------------------------
ed_render_topbar:
        moveq   #0,d0
        moveq   #0,d1
        move.w  #320,d2
        moveq   #11,d3
        moveq   #COL_SLT,d4
        bsr.w   ed_fill_rect
        moveq   #0,d0
        moveq   #11,d1
        move.w  #319,d2
        moveq   #COL_SLV,d4
        bsr.w   ed_hline
        ; Course name (up to 10 chars at x=4, y=2)
        bsr.w   ed_cur_crs_ptr
        move.l  a0,-(sp)
        moveq   #4,d0
        moveq   #2,d1
        moveq   #COL_GOLD,d4
        bsr.w   ed_str
        ; Stage indicator "S01/06" at x=78
        lea     ed_str_buf,a1
        move.b  #'S',(a1)+
        moveq   #0,d0
        move.b  ed_cur_stg(pc),d0
        addq.w  #1,d0
        bsr.w   ed_fmt_u2
        move.b  #'/',(a1)+
        movea.l (sp)+,a0
        moveq   #0,d0
        move.b  C_NSTG(a0),d0
        bsr.w   ed_fmt_u2
        clr.b   (a1)
        lea     ed_str_buf,a0
        moveq   #80,d0
        moveq   #2,d1
        moveq   #COL_WHT,d4
        bsr.w   ed_str
        ; [<] [>] stage arrows (122..135, 138..151)
        moveq   #122,d0
        moveq   #1,d1
        moveq   #14,d2
        moveq   #9,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        lea     s_lt(pc),a0
        bsr.w   ed_btn
        move.w  #138,d0
        lea     s_gt(pc),a0
        bsr.w   ed_btn
        ; [CPY] 162..193, [PST] 196..227, [UND] 230..261, [DRV] 264..315
        move.w  #162,d0
        moveq   #32,d2
        lea     s_cpy(pc),a0
        bsr.w   ed_btn
        move.w  #196,d0
        moveq   #COL_SLV,d5
        tst.w   ed_clip_valid
        beq.s   .np
        moveq   #COL_GOLD,d5
.np:    lea     s_pst(pc),a0
        bsr.w   ed_btn
        move.w  #230,d0
        moveq   #COL_SLV,d5
        tst.w   ed_undo_cnt
        beq.s   .nu
        moveq   #COL_CYN,d5
.nu:    lea     s_und(pc),a0
        bsr.w   ed_btn
        move.w  #264,d0
        moveq   #52,d2
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        lea     s_drv_off(pc),a0
        tst.b   ed_drive_on
        beq.s   .ndo
        moveq   #COL_GRN,d4
        moveq   #COL_WHT,d5
        moveq   #COL_NAVY,d6
        lea     s_drv_on(pc),a0
.ndo:   bsr.w   ed_btn
        rts

; ---- Top-Left: Live WYSIWYG 3D Vista (x=2..177, y=13..105) ----------------
ed_render_vista:
        ; Frame x=2..177 (176px = 11 x 16px groups starting at x=0 -> draw frame around x=2..177!)
        ; Use x=0..175 (11 groups exact 16px aligned!) with frame drawn on top!
        move.b  ed_cur_seg(pc),d0
        bsr.w   ed_seg_ptr              ; a0 = (chev.b, crv_hill.b)
        move.b  (a0),ed_v_chev
        move.b  1(a0),d7
        move.b  d7,d0
        lsr.b   #1,d0
        andi.w  #7,d0                   ; crv_id
        move.w  d0,ed_v_crv
        move.b  d7,d0
        andi.w  #1,d0
        move.w  d0,ed_v_csgn
        move.b  d7,d0
        lsr.b   #5,d0
        andi.w  #7,d0                   ; hill_id
        move.w  d0,ed_v_hil
        move.b  d7,d0
        lsr.b   #4,d0
        andi.w  #1,d0
        move.w  d0,ed_v_hsgn

        ; Sample curve & hill at ed_vista_step (0..111)
        move.w  ed_v_crv(pc),d0
        lsl.w   #7,d0
        add.w   ed_vista_step(pc),d0
        lea     ed_curves,a0
        move.b  (a0,d0.w),d1
        ext.w   d1
        tst.w   ed_v_csgn
        beq.s   .vc_ok
        neg.w   d1
.vc_ok: move.w  d1,ed_v_cval            ; -6..+6

        ; Integrate hill waveform up to vista_step -> horizon_y shift
        move.w  ed_v_hil(pc),d0
        lsl.w   #7,d0
        lea     ed_hills,a0
        adda.w  d0,a0
        moveq   #0,d1
        move.w  ed_vista_step(pc),d2
.vh_l:  move.b  (a0)+,d3
        ext.w   d3
        add.w   d3,d1
        dbra    d2,.vh_l
        tst.w   ed_v_hsgn
        beq.s   .vh_ok
        neg.w   d1
.vh_ok: asr.w   #2,d1                   ; -15..+15 px shift
        moveq   #52,d0
        add.w   d1,d0
        cmpi.w  #38,d0
        bge.s   .hy0
        moveq   #38,d0
.hy0:   cmpi.w  #68,d0
        ble.s   .hy1
        moveq   #68,d0
.hy1:   move.w  d0,ed_v_hory            ; horizon Y (38..68)

        ; 1. Fill sky (x=0..175, y=13..hory, COL_SKY=0)
        moveq   #0,d0
        moveq   #13,d1
        move.w  #176,d2
        move.w  ed_v_hory(pc),d3
        subi.w  #12,d3
        moveq   #COL_SKY,d4
        bsr.w   ed_fill_rect

        ; 2. Blit real horizon (bg_id, x=0, bottom=hory+2, 11 groups, pan by curve!)
        bsr.w   ed_cur_theme_ptr
        move.w  (a0),d0                 ; bg_id 0..8
        moveq   #0,d1
        move.w  ed_v_hory(pc),d2
        addq.w  #2,d2
        moveq   #11,d3                  ; 176 px = 11 groups
        moveq   #5,d4
        add.w   ed_v_cval(pc),d4
        bpl.s   .pn0
        moveq   #0,d4
.pn0:   cmpi.w  #11,d4
        ble.s   .pn1
        moveq   #11,d4
.pn1:   moveq   #13,d5
        move.w  ed_v_hory(pc),d6
        addq.w  #3,d6
        bsr.w   ed_blit_horizon

        ; 3. Pseudo-3D perspective road (y = hory+1 .. 104)
        move.w  ed_v_hory(pc),d5
        addq.w  #1,d5                   ; scanline y
        move.w  #104,d6
        sub.w   ed_v_hory(pc),d6        ; total road height H
        bgt.s   .rd_go
        bra.w   .after_rd
.rd_go: moveq   #1,d7                   ; dy = 1..H
.rd_lp:
        ; rw = 4 + (dy * 64) / H
        move.w  d7,d0
        mulu.w  #64,d0
        divu.w  d6,d0
        addq.w  #4,d0
        move.w  d0,ed_v_rw
        ; curb = 1 + rw / 12
        move.w  d0,d1
        ext.l   d1
        divu.w  #12,d1
        addq.w  #1,d1
        move.w  d1,ed_v_cw
        ; Curve deflection cx = 88 + (cval * (H - dy) * (H - dy)) / (H * H / 6 + 1)
        move.w  d6,d2
        sub.w   d7,d2                   ; H - dy
        mulu.w  d2,d2                   ; (H - dy)^2
        move.w  ed_v_cval(pc),d3
        muls.w  d3,d2                   ; scaled curve * 6
        move.w  d6,d3
        mulu.w  d6,d3
        lsr.l   #3,d3                   ; H^2 / 8 (max deflection ~48 px at horizon!)
        tst.l   d3
        bne.s   .dv_ok
        moveq   #1,d3
.dv_ok: divs.w  d3,d2
        addi.w  #88,d2
        move.w  d2,ed_v_cx
        ; Ground span (full 0..175)
        moveq   #0,d0
        move.w  #175,d2
        move.w  d5,d1
        moveq   #COL_GND,d4
        bsr.w   ed_hline
        ; Curb span (cx-rw-cw .. cx+rw+cw) — alternating red/curb stripes by perspective band!
        move.w  d7,d0
        add.w   ed_vista_step(pc),d0
        move.w  ed_v_cx(pc),d0
        sub.w   ed_v_rw(pc),d0
        sub.w   ed_v_cw(pc),d0
        move.w  ed_v_cx(pc),d2
        add.w   ed_v_rw(pc),d2
        add.w   ed_v_cw(pc),d2
        move.w  d5,d1
        moveq   #COL_CURB,d4
        move.w  d6,d3
        sub.w   d7,d3
        add.w   d3,d3
        add.w   ed_vista_step(pc),d3
        lsr.w   #4,d3
        btst    #0,d3
        beq.s   .cb_c
        moveq   #COL_RED,d4
.cb_c:  bsr.w   ed_hline
        ; Road asphalt span (cx-rw .. cx+rw)
        move.w  ed_v_cx(pc),d0
        sub.w   ed_v_rw(pc),d0
        move.w  ed_v_cx(pc),d2
        add.w   ed_v_rw(pc),d2
        move.w  d5,d1
        moveq   #COL_ROAD,d4
        bsr.w   ed_hline
        ; Center dashed white line
        move.w  d7,d3
        add.w   ed_vista_step(pc),d3
        andi.w  #15,d3
        cmpi.w  #7,d3
        bhi.s   .no_ds
        move.w  ed_v_cx(pc),d0
        move.w  d0,d2
        move.w  d5,d1
        moveq   #COL_WHT,d4
        bsr.w   ed_hline
.no_ds: addq.w  #1,d5
        addq.w  #1,d7
        cmp.w   d6,d7
        ble.w   .rd_lp
.after_rd:

        ; 4. Blit 2-3 real roadside sprites from active stage S1..S4 (back-to-front)
        bsr.w   ed_cur_slots_ptr        ; a0 = [s1,s2,s3,s4]
        movea.l a0,a4
        ; Far left sprite (S2, thumb)
        moveq   #0,d0
        move.b  1(a4),d0
        cmpi.w  #MAX_SPR_ID,d0
        bls.s   .vs2_ok
        moveq   #4,d0
.vs2_ok:
        lsl.w   #2,d0
        lea     ed_spr_thumb,a1
        movea.l (a1,d0.w),a0
        move.w  #36,d0
        move.w  ed_v_hory(pc),d1
        addi.w  #14,d1
        moveq   #2,d2
        move.w  #173,d3
        moveq   #14,d4
        moveq   #103,d5
        bsr.w   ed_blit_sprite
        ; Far right sprite (S3, thumb)
        moveq   #0,d0
        move.b  2(a4),d0
        cmpi.w  #MAX_SPR_ID,d0
        bls.s   .vs3_ok
        moveq   #4,d0
.vs3_ok:
        lsl.w   #2,d0
        lea     ed_spr_thumb,a1
        movea.l (a1,d0.w),a0
        move.w  #140,d0
        move.w  ed_v_hory(pc),d1
        addi.w  #16,d1
        moveq   #2,d2
        move.w  #173,d3
        moveq   #14,d4
        moveq   #103,d5
        bsr.w   ed_blit_sprite
        ; Near left sprite (S1, vista size — or CHEV0 if left corner chevron active!)
        moveq   #0,d0
        move.b  0(a4),d0
        cmpi.b  #$20,ed_v_chev
        bne.s   .nsl_ok
        moveq   #0,d0                   ; CHEV0 on left warning
.nsl_ok:
        cmpi.w  #MAX_SPR_ID,d0
        bls.s   .vs1_ok
        moveq   #4,d0
.vs1_ok:
        lsl.w   #2,d0
        lea     ed_spr_vista,a1
        movea.l (a1,d0.w),a0
        moveq   #24,d0
        moveq   #98,d1
        moveq   #2,d2
        move.w  #173,d3
        moveq   #14,d4
        moveq   #103,d5
        bsr.w   ed_blit_sprite
        ; Near right sprite (S4, vista size — or CHEV0 if corner chevron active!)
        moveq   #0,d0
        move.b  3(a4),d0
        cmpi.b  #$00,ed_v_chev
        bne.s   .ns_ok
        moveq   #0,d0                   ; CHEV0 on right warning
.ns_ok: cmpi.w  #MAX_SPR_ID,d0
        bls.s   .vs4_ok
        moveq   #4,d0
.vs4_ok:
        lsl.w   #2,d0
        lea     ed_spr_vista,a1
        movea.l (a1,d0.w),a0
        move.w  #146,d0
        moveq   #100,d1
        moveq   #2,d2
        move.w  #173,d3
        moveq   #14,d4
        moveq   #103,d5
        bsr.w   ed_blit_sprite

        ; 5. Crisp border + compact corner tag
        moveq   #0,d0
        moveq   #13,d1
        move.w  #176,d2
        moveq   #92,d3
        moveq   #COL_SLV,d4
        bsr.w   ed_frame
        ; Small badge at bottom-left of vista: "SEG 01" + live mode tag
        lea     ed_str_buf,a1
        move.b  #'S',(a1)+
        move.b  #'E',(a1)+
        move.b  #'G',(a1)+
        move.b  #' ',(a1)+
        moveq   #0,d0
        move.b  ed_cur_seg(pc),d0
        addq.w  #1,d0
        addi.b  #'0',d0
        move.b  d0,(a1)+
        clr.b   (a1)
        moveq   #3,d0
        moveq   #15,d1
        moveq   #34,d2
        moveq   #10,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        bsr.w   ed_box
        lea     ed_str_buf,a0
        moveq   #5,d0
        moveq   #17,d1
        moveq   #COL_GOLD,d4
        bsr.w   ed_str
        ; Horizon name badge top-right of vista
        bsr.w   ed_cur_theme_ptr
        move.w  (a0),d0
        cmpi.w  #MAX_BG_ID,d0
        bls.s   .vbgn
        moveq   #0,d0
.vbgn:  mulu.w  #5,d0
        lea     bg_names(pc),a0
        adda.w  d0,a0
        move.w  #143,d0
        moveq   #15,d1
        moveq   #30,d2
        moveq   #10,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        bsr.w   ed_btn
        rts

; ---- Top-Right: Contextual Mode Panel or Interactive 2D Map ----------------
ed_render_right_panel:
        move.w  #179,d0
        moveq   #13,d1
        move.w  #139,d2
        moveq   #92,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_GOLD,d5
        bsr.w   ed_box
        ; Gold title strip (y=14..24) + [MAP]/[PAN] toggle at x=282..316
        move.w  #180,d0
        moveq   #14,d1
        move.w  #137,d2
        moveq   #10,d3
        moveq   #COL_GOLD,d4
        bsr.w   ed_fill_rect
        lea     s_rp_map(pc),a0
        tst.b   ed_show_map
        bne.s   .rp_hdr
        moveq   #0,d0
        move.b  ed_mode(pc),d0
        add.w   d0,d0
        lea     mode_hdrs(pc),a0
        adda.w  (a0,d0.w),a0
.rp_hdr:
        move.w  #184,d0
        moveq   #16,d1
        moveq   #COL_NAVY,d4
        bsr.w   ed_str
        ; Toggle button [MAP] / [MOD]
        move.w  #282,d0
        moveq   #14,d1
        moveq   #34,d2
        moveq   #10,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        lea     s_btn_map(pc),a0
        tst.b   ed_show_map
        beq.s   .bt_m
        lea     s_btn_pan(pc),a0
.bt_m:  bsr.w   ed_btn

        tst.b   ed_show_map
        bne.w   ed_render_minimap
        moveq   #0,d0
        move.b  ed_mode(pc),d0
        beq.w   ed_rp_road
        cmpi.b  #MODE_HILL,d0
        beq.w   ed_rp_hill
        cmpi.b  #MODE_PROP,d0
        beq.w   ed_rp_prop
        bra.w   ed_rp_look

; -- Interactive 2D Track Map (x=182..314, y=26..102) --
ed_render_minimap:
        move.w  #184,d0
        moveq   #28,d1
        move.w  #129,d2
        moveq   #72,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLT,d5
        bsr.w   ed_box
        move.w  #186,d0
        moveq   #30,d1
        move.w  #125,d2
        moveq   #68,d3
        bsr.w   ed_draw_track_map
        rts

; ed_draw_track_map: d0=x, d1=y, d2=w, d3=h (auto-scales whole active course!)
ed_draw_track_map:
        movem.l d0-d7/a0-a5,-(sp)
        move.w  d0,ed_map_x
        move.w  d1,ed_map_y
        move.w  d2,ed_map_w
        move.w  d3,ed_map_h
        bsr.w   ed_cur_crs_ptr
        movea.l a0,a5
        moveq   #0,d7
        move.b  C_NSTG(a5),d7
        lsl.w   #3,d7                   ; nseg (16..144)
        move.w  d7,ed_map_nseg
        adda.w  #C_SEGS,a5              ; seg array
        lea     ed_map_xs,a2
        lea     ed_map_ys,a3
        clr.l   ed_map_cx
        clr.l   ed_map_cy
        moveq   #0,d2                   ; heading 0..255
        moveq   #0,d6                   ; i
.mi_l:  move.l  ed_map_cx(pc),d0
        asr.l   #4,d0
        move.w  d0,(a2)+
        move.l  ed_map_cy(pc),d0
        asr.l   #4,d0
        move.w  d0,(a3)+
        move.b  1(a5),d4
        addq.l  #2,a5
        move.b  d4,d5
        lsr.b   #1,d5
        andi.w  #7,d5                   ; crv_id
        lsl.w   #7,d5
        lea     ed_curves,a0
        move.b  24(a0,d5.w),d3          ; first half-segment curve delta
        ext.w   d3
        btst    #0,d4
        beq.s   .cs_p1
        neg.w   d3
.cs_p1: lsl.w   #2,d3                   ; 4x deflection for dramatic bends
        add.w   d3,d2
        andi.w  #255,d2
        lea     sin_tbl(pc),a0
        move.b  (a0,d2.w),d0
        ext.w   d0
        ext.l   d0
        add.l   d0,ed_map_cx
        move.w  d2,d0
        addi.w  #64,d0
        andi.w  #255,d0
        move.b  (a0,d0.w),d0
        ext.w   d0
        ext.l   d0
        sub.l   d0,ed_map_cy
        lea     ed_curves,a0
        move.b  84(a0,d5.w),d3          ; second half-segment curve delta
        ext.w   d3
        btst    #0,d4
        beq.s   .cs_p2
        neg.w   d3
.cs_p2: lsl.w   #2,d3                   ; 4x deflection for readable chicanes
        add.w   d3,d2
        andi.w  #255,d2
        lea     sin_tbl(pc),a0
        move.b  (a0,d2.w),d0
        ext.w   d0
        ext.l   d0
        add.l   d0,ed_map_cx
        move.w  d2,d0
        addi.w  #64,d0
        andi.w  #255,d0
        move.b  (a0,d0.w),d0
        ext.w   d0
        ext.l   d0
        sub.l   d0,ed_map_cy
        addq.w  #1,d6
        cmp.w   d7,d6
        blt.w   .mi_l
        ; Bounding box
        lea     ed_map_xs,a2
        lea     ed_map_ys,a3
        move.w  (a2),d3                 ; minx
        move.w  d3,d4                   ; maxx
        move.w  (a3),d5                 ; miny
        move.w  d5,d6                   ; maxy
        move.w  d7,d0
        subq.w  #1,d0
.bb:    move.w  (a2)+,d1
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
.b4:    dbra    d0,.bb
        move.w  d4,d0
        sub.w   d3,d0
        move.w  d6,d1
        sub.w   d5,d1
        cmp.w   d1,d0
        bge.s   .sp1
        move.w  d1,d0
.sp1:   cmpi.w  #16,d0
        bge.s   .sp2
        moveq   #16,d0
.sp2:   move.w  d0,ed_map_span
        add.w   d4,d3
        asr.w   #1,d3
        move.w  d3,ed_map_midx
        add.w   d6,d5
        asr.w   #1,d5
        move.w  d5,ed_map_midy
        ; Plot scaled segments (and store screen coords for hit-testing!)
        moveq   #0,d0
        move.b  ed_cur_stg(pc),d0
        lsl.w   #3,d0
        moveq   #0,d1
        move.b  ed_cur_seg(pc),d1
        add.w   d0,d1
        move.w  d1,ed_map_act_i         ; active global seg
        move.w  d0,ed_map_act_s0
        addq.w  #7,d0
        move.w  d0,ed_map_act_s1
        lea     ed_map_xs,a2
        lea     ed_map_ys,a3
        lea     ed_map_sx,a4
        lea     ed_map_sy,a5
        move.w  ed_map_w(pc),d5
        subq.w  #8,d5
        move.w  ed_map_h(pc),d6
        subq.w  #8,d6
        cmp.w   d6,d5
        ble.s   .sc_ok
        move.w  d6,d5
.sc_ok: move.w  d5,ed_map_scale
        moveq   #0,d6                   ; i
.mp_l:  move.w  (a2)+,d0
        sub.w   ed_map_midx(pc),d0
        muls.w  ed_map_scale(pc),d0
        divs.w  ed_map_span(pc),d0
        move.w  ed_map_w(pc),d1
        lsr.w   #1,d1
        add.w   ed_map_x(pc),d1
        add.w   d1,d0
        move.w  (a3)+,d1
        sub.w   ed_map_midy(pc),d1
        muls.w  ed_map_scale(pc),d1
        divs.w  ed_map_span(pc),d1
        move.w  ed_map_h(pc),d2
        lsr.w   #1,d2
        add.w   ed_map_y(pc),d2
        add.w   d2,d1
        move.w  d0,(a4)+
        move.w  d1,(a5)+
        ; Draw line from previous point
        tst.w   d6
        beq.s   .no_ln
        move.w  -4(a4),d2
        move.w  -4(a5),d3
        moveq   #COL_SLV,d4
        cmp.w   ed_map_act_s0(pc),d6
        blt.s   .lc
        cmp.w   ed_map_act_s1(pc),d6
        bgt.s   .lc
        moveq   #COL_WHT,d4             ; highlight active stage!
.lc:    bsr.w   ed_line
.no_ln: ; Special markers: start (GRN), checkpoint (CYN), goal (RED), active (GOLD cross)
        tst.w   d6
        bne.s   .m_cp
        moveq   #COL_GRN,d4
        bsr.w   .dot3
        bra.s   .m_act
.m_cp:  move.w  d7,d2
        subq.w  #1,d2
        cmp.w   d2,d6
        bne.s   .m_cp2
        moveq   #COL_RED,d4
        bsr.w   .dot3
        bra.s   .m_act
.m_cp2: move.w  d6,d2
        andi.w  #7,d2
        bne.s   .m_act
        moveq   #COL_CYN,d4
        bsr.w   ed_plot
.m_act: cmp.w   ed_map_act_i(pc),d6
        bne.s   .m_nx
        moveq   #COL_GOLD,d4
        bsr.w   .dot3
.m_nx:  addq.w  #1,d6
        cmp.w   d7,d6
        blt.w   .mp_l
        movem.l (sp)+,d0-d7/a0-a5
        rts
.dot3:  subq.w  #1,d0
        subq.w  #1,d1
        moveq   #3,d2
        moveq   #3,d3
        bsr.w   ed_fill_rect
        addq.w  #1,d0
        addq.w  #1,d1
        rts

; -- Mode 0: ROAD Panel (16 curve brushes + 4 chevron modes) --
ed_rp_road:
        moveq   #0,d7                   ; i = 0..15 -> 4 cols x 4 rows (x=182, stride 34; y=27, stride 14)
.rr_l:  move.w  d7,d0
        andi.w  #3,d0
        mulu.w  #34,d0
        addi.w  #182,d0
        move.w  d7,d1
        lsr.w   #2,d1
        mulu.w  #14,d1
        addi.w  #27,d1
        moveq   #32,d2
        moveq   #12,d3
        ; Compare active brush
        move.b  d7,d4
        lsr.b   #1,d4                   ; crv_id 0..7
        move.b  d7,d5
        andi.b  #1,d5                   ; crv_sgn 0..1
        moveq   #COL_SLT,d6
        cmp.b   ed_brush_crv(pc),d4
        bne.s   .rr_u
        cmp.b   ed_brush_csgn(pc),d5
        bne.s   .rr_u
        move.w  d0,ed_tmp_x
        move.w  d1,ed_tmp_y
        moveq   #COL_GOLD,d4
        moveq   #COL_WHT,d5
        moveq   #COL_NAVY,d6
        bra.s   .rr_d
.rr_u:  moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
.rr_d:  bsr.s   .rr_lbl
        addq.w  #1,d7
        cmpi.w  #16,d7
        blt.s   .rr_l
        ; Chevron row (y=85..99): [AUT] [OFF] [R] [L]
        moveq   #0,d7
.cv_l:  move.w  d7,d0
        mulu.w  #34,d0
        addi.w  #182,d0
        moveq   #86,d1
        moveq   #32,d2
        moveq   #14,d3
        lea     chev_vals(pc),a0
        move.b  (a0,d7.w),d4
        cmp.b   ed_brush_chev(pc),d4
        bne.s   .cv_u
        moveq   #COL_CYN,d4
        moveq   #COL_WHT,d5
        moveq   #COL_NAVY,d6
        bra.s   .cv_g
.cv_u:  moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
.cv_g:  lea     chev_strs(pc),a0
        add.w   d7,d7
        adda.w  (a0,d7.w),a0
        lsr.w   #1,d7
        bsr.w   ed_btn
        addq.w  #1,d7
        cmpi.w  #4,d7
        blt.s   .cv_l
        rts
.rr_lbl:
        lea     crv_strs(pc),a0
        move.w  d7,-(sp)
        add.w   d7,d7
        adda.w  (a0,d7.w),a0
        bsr.w   ed_btn
        move.w  (sp)+,d7
        rts

; -- Mode 1: HILL Panel (16 hill brushes + H7 balance indicator & FIX) --
ed_rp_hill:
        moveq   #0,d7                   ; 4x4 grid (x=182, stride 34; y=27, stride 14)
.rh_l:  move.w  d7,d0
        andi.w  #3,d0
        mulu.w  #34,d0
        addi.w  #182,d0
        move.w  d7,d1
        lsr.w   #2,d1
        mulu.w  #14,d1
        addi.w  #27,d1
        moveq   #32,d2
        moveq   #12,d3
        move.b  d7,d4
        lsr.b   #1,d4
        move.b  d7,d5
        andi.b  #1,d5
        cmp.b   ed_brush_hill(pc),d4
        bne.s   .rh_u
        cmp.b   ed_brush_hsgn(pc),d5
        bne.s   .rh_u
        moveq   #COL_GOLD,d4
        moveq   #COL_WHT,d5
        moveq   #COL_NAVY,d6
        bra.s   .rh_d
.rh_u:  moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
.rh_d:  lea     hil_strs(pc),a0
        move.w  d7,-(sp)
        add.w   d7,d7
        adda.w  (a0,d7.w),a0
        bsr.w   ed_btn
        move.w  (sp)+,d7
        addq.w  #1,d7
        cmpi.w  #16,d7
        blt.s   .rh_l
        ; H7 Balance row (y=86..100)
        bsr.w   ed_calc_h7              ; d0.w signed
        lea     ed_str_buf,a1
        move.b  #'H',(a1)+
        move.b  #'7',(a1)+
        move.b  #':',(a1)+
        tst.w   d0
        beq.s   .h7_ok
        bpl.s   .h7_pl
        move.b  #'-',(a1)+
        neg.w   d0
        bra.s   .h7_dg
.h7_pl: move.b  #'+',(a1)+
.h7_dg: addi.b  #'0',d0
        move.b  d0,(a1)+
        move.b  #'!',(a1)+
        clr.b   (a1)
        move.w  #182,d0
        moveq   #89,d1
        moveq   #COL_RED,d4
        lea     ed_str_buf,a0
        bsr.w   ed_str
        move.w  #258,d0
        moveq   #86,d1
        moveq   #56,d2
        moveq   #14,d3
        moveq   #COL_RED,d4
        moveq   #COL_WHT,d5
        moveq   #COL_WHT,d6
        lea     s_h7_fix(pc),a0
        bsr.w   ed_btn
        rts
.h7_ok: move.b  #'0',(a1)+
        move.b  #' ',(a1)+
        move.b  #'O',(a1)+
        move.b  #'K',(a1)+
        clr.b   (a1)
        move.w  #182,d0
        moveq   #89,d1
        moveq   #COL_GRN,d4
        lea     ed_str_buf,a0
        bsr.w   ed_str
        rts

; -- Mode 2: PROP Panel (4 real sprite slot boxes + P0..P7 pattern buttons) --
ed_rp_prop:
        bsr.w   ed_cur_slots_ptr
        movea.l a0,a4                   ; [s1,s2,s3,s4]
        moveq   #0,d7
.pr_l:  move.w  d7,d0
        mulu.w  #34,d0
        addi.w  #182,d0
        moveq   #27,d1
        moveq   #32,d2
        moveq   #32,d3
        moveq   #COL_SLT,d4
        moveq   #COL_SLV,d5
        cmp.b   ed_cur_slot(pc),d7
        bne.s   .pr_b
        moveq   #COL_GOLD,d5
.pr_b:  bsr.w   ed_box
        ; Render real sprite thumb inside box
        moveq   #0,d0
        move.b  (a4,d7.w),d0
        cmpi.w  #MAX_SPR_ID,d0
        bls.s   .pr_idok
        moveq   #4,d0
.pr_idok:
        move.w  d0,-(sp)
        lsl.w   #2,d0
        lea     ed_spr_thumb,a1
        movea.l (a1,d0.w),a0
        move.w  d7,d0
        mulu.w  #34,d0
        addi.w  #198,d0                 ; center_x
        moveq   #57,d1                  ; bottom_y
        cmpa.w  #0,a0
        bne.s   .pr_spr
        move.w  (sp),d2
        bsr.w   ed_draw_chev_icon
        bra.s   .pr_lbl
.pr_spr:
        move.w  d7,d2
        mulu.w  #34,d2
        addi.w  #183,d2
        move.w  d2,d3
        addi.w  #29,d3
        moveq   #28,d4
        moveq   #58,d5
        bsr.w   ed_blit_sprite
.pr_lbl:
        move.w  (sp)+,d0
        ; Label "S1".."S4"
        lea     ed_str_buf,a1
        move.b  #'S',(a1)+
        move.b  #'1',d1
        add.b   d7,d1
        move.b  d1,(a1)+
        clr.b   (a1)
        move.w  d7,d0
        mulu.w  #34,d0
        addi.w  #184,d0
        moveq   #29,d1
        moveq   #COL_WHT,d4
        lea     ed_str_buf,a0
        bsr.w   ed_str
        addq.w  #1,d7
        cmpi.w  #4,d7
        blt.w   .pr_l

        ; 8 Scenery Pattern buttons (P0..P7, 4x2 grid at y=63, 79)
        moveq   #0,d7
.pt_l:  move.w  d7,d0
        andi.w  #3,d0
        mulu.w  #34,d0
        addi.w  #182,d0
        move.w  d7,d1
        lsr.w   #2,d1
        lsl.w   #4,d1
        addi.w  #63,d1
        moveq   #32,d2
        moveq   #13,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        cmp.b   ed_brush_pat(pc),d7
        bne.s   .pt_u
        moveq   #COL_GOLD,d4
        moveq   #COL_WHT,d5
        moveq   #COL_NAVY,d6
.pt_u:  lea     ed_str_buf,a1
        move.b  #'P',(a1)+
        move.b  #'0',d0
        add.b   d7,d0
        move.b  d0,(a1)+
        clr.b   (a1)
        lea     ed_str_buf,a0
        move.w  d7,d0
        andi.w  #3,d0
        mulu.w  #34,d0
        addi.w  #182,d0
        bsr.w   ed_btn
        addq.w  #1,d7
        cmpi.w  #8,d7
        blt.s   .pt_l
        ; Hint line at y=94
        move.w  #182,d0
        moveq   #94,d1
        moveq   #COL_CYN,d4
        lea     s_prop_hint(pc),a0
        bsr.w   ed_str
        rts

; -- Mode 3: LOOK Panel (Horizon thumb, Sky selector, 5 color swatches, Copy/All) --
ed_rp_look:
        bsr.w   ed_cur_theme_ptr
        movea.l a0,a4                   ; (bg, sky, g1, g2, r1, r2, cb)
        ; Horizon clickable preview box (x=182..314, y=27..52)
        move.w  #182,d0
        moveq   #27,d1
        move.w  #132,d2
        moveq   #26,d3
        moveq   #COL_SKY,d4
        moveq   #COL_SLV,d5
        bsr.w   ed_box
        move.w  (a4),d0                 ; bg_id
        move.w  #192,d1                 ; snapped to 16px group (192 = 12*16)
        moveq   #44,d2
        moveq   #7,d3                   ; 112 px wide
        moveq   #6,d4
        moveq   #28,d5
        moveq   #44,d6
        bsr.w   ed_blit_horizon
        move.w  #183,d0
        moveq   #43,d1
        move.w  #130,d2
        moveq   #9,d3
        moveq   #COL_NAVY,d4
        bsr.w   ed_fill_rect
        move.w  (a4),d0
        cmpi.w  #MAX_BG_ID,d0
        bls.s   .lbgn
        moveq   #0,d0
.lbgn:  mulu.w  #5,d0
        lea     bg_names(pc),a0
        adda.w  d0,a0
        move.w  #186,d0
        moveq   #44,d1
        moveq   #COL_GOLD,d4
        bsr.w   ed_str
        move.w  #274,d0
        moveq   #44,d1
        moveq   #COL_CYN,d4
        lea     s_chg(pc),a0
        bsr.w   ed_str

        ; Sky selector row (y=56..68): [<] SKY:NAME [>]
        move.w  #182,d0
        moveq   #56,d1
        moveq   #18,d2
        moveq   #12,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        lea     s_lt(pc),a0
        bsr.w   ed_btn
        move.w  #296,d0
        lea     s_gt(pc),a0
        bsr.w   ed_btn
        move.w  2(a4),d0                ; sky_id
        cmpi.w  #MAX_SKY_ID,d0
        bls.s   .skn
        moveq   #0,d0
.skn:   move.w  d0,-(sp)
        move.w  #206,d0
        moveq   #59,d1
        moveq   #COL_WHT,d4
        lea     s_sky_lbl(pc),a0
        bsr.w   ed_str
        move.w  (sp)+,d0
        mulu.w  #6,d0
        lea     sky_names(pc),a0
        adda.w  d0,a0
        move.w  #230,d0
        moveq   #59,d1
        moveq   #COL_GOLD,d4
        bsr.w   ed_str

        ; Color swatch button row (y=71..84): click opens RGB Palette Modal!
        move.w  #182,d0
        moveq   #71,d1
        move.w  #132,d2
        moveq   #13,d3
        moveq   #COL_SLT,d4
        moveq   #COL_GOLD,d5
        bsr.w   ed_box
        ; Live color sample bars: GND(2), ROAD(3), CURB(1)
        move.w  #185,d0
        moveq   #73,d1
        moveq   #18,d2
        moveq   #9,d3
        moveq   #COL_GND,d4
        bsr.w   ed_fill_rect
        move.w  #206,d0
        moveq   #COL_ROAD,d4
        bsr.w   ed_fill_rect
        move.w  #227,d0
        moveq   #COL_CURB,d4
        bsr.w   ed_fill_rect
        move.w  #250,d0
        moveq   #74,d1
        moveq   #COL_WHT,d4
        lea     s_pal_btn(pc),a0
        bsr.w   ed_str

        ; [CPY PREV] (182..246)  [ALL STG] (250..314) at y=87..100
        move.w  #182,d0
        moveq   #87,d1
        moveq   #64,d2
        moveq   #13,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        lea     s_cpy_prev(pc),a0
        bsr.w   ed_btn
        move.w  #250,d0
        lea     s_all_stg(pc),a0
        bsr.w   ed_btn
        rts

; ---- Middle: 8 Visual Segment Cards (y=108..154) ---------------------------
ed_render_timeline:
        moveq   #0,d7                   ; seg 0..7
.tl_l:  move.w  d7,d0
        mulu.w  #39,d0
        addq.w  #4,d0                   ; card x = 4 + i*39 (w=38 -> ends at 315)
        move.w  d0,ed_tmp_x
        moveq   #109,d1
        moveq   #38,d2
        moveq   #46,d3
        moveq   #COL_SLT,d4
        moveq   #COL_SLV,d5
        cmp.b   ed_cur_seg(pc),d7
        bne.s   .tl_b
        moveq   #COL_GOLD,d5
        moveq   #COL_NAVY,d4
.tl_b:  bsr.w   ed_box
        ; Read segment (chev, crv_hill) & pattern
        move.b  d7,d0
        bsr.w   ed_seg_ptr
        move.b  (a0),ed_tmp_chev
        move.b  1(a0),d6
        move.b  d7,d0
        bsr.w   ed_pat_ptr
        move.b  (a0),ed_tmp_pat

        ; Seg number + chevron badge top row (y=111)
        lea     ed_str_buf,a1
        move.b  #'1',d0
        add.b   d7,d0
        move.b  d0,(a1)+
        move.b  #' ',(a1)+
        cmpi.b  #$00,ed_tmp_chev
        bne.s   .t_cl
        move.b  #'>',(a1)+
        bra.s   .t_cd
.t_cl:  cmpi.b  #$20,ed_tmp_chev
        bne.s   .t_cn
        move.b  #'<',(a1)+
        bra.s   .t_cd
.t_cn:  move.b  #' ',(a1)+
.t_cd:  clr.b   (a1)
        move.w  ed_tmp_x(pc),d0
        addq.w  #3,d0
        moveq   #111,d1
        moveq   #COL_WHT,d4
        cmp.b   ed_cur_seg(pc),d7
        bne.s   .t_nc
        moveq   #COL_GOLD,d4
.t_nc:  lea     ed_str_buf,a0
        bsr.w   ed_str

        ; Mini curve ribbon (bottom y=144 -> top y=122)
        move.b  d6,d0
        lsr.b   #1,d0
        andi.w  #7,d0                   ; crv_id
        lsl.w   #7,d0
        lea     ed_curves,a0
        adda.w  d0,a0
        move.w  ed_tmp_x(pc),d2
        addi.w  #19,d2                  ; center x
        moveq   #0,d3                   ; step 0..10 (sample * 10)
        move.w  #142,d1
.mc_l:  move.w  d3,d0
        mulu.w  #10,d0
        move.b  (a0,d0.w),d4
        ext.w   d4
        btst    #0,d6
        beq.s   .mc_s
        neg.w   d4
.mc_s:  add.w   d4,d4
        move.w  d2,d0
        add.w   d4,d0
        moveq   #COL_CYN,d4
        bsr.w   ed_plot
        addq.w  #1,d0
        bsr.w   ed_plot
        subq.w  #2,d1
        addq.w  #1,d3
        cmpi.w  #11,d3
        blt.s   .mc_l

        ; Pattern density pips bottom row (y=149..151)
        moveq   #0,d0
        move.b  ed_tmp_pat(pc),d0
        addq.w  #1,d0                   ; 1..8 pips
        move.w  ed_tmp_x(pc),d5
        addq.w  #3,d5
        move.w  d0,d6
        subq.w  #1,d6
.pp_l:  move.w  d5,d0
        move.w  #149,d1
        moveq   #3,d2
        moveq   #3,d3
        moveq   #COL_GOLD,d4
        bsr.w   ed_fill_rect
        addq.w  #4,d5
        dbra    d6,.pp_l
        addq.w  #1,d7
        cmpi.w  #8,d7
        blt.w   .tl_l
        rts

; ---- Continuous Stage Elevation Ribbon (y=158..180) ------------------------
ed_render_elev_ribbon:
        bsr.w   ed_calc_h7
        moveq   #COL_SLV,d5
        tst.w   d0
        beq.s   .er_b
        moveq   #COL_RED,d5
.er_b:  moveq   #4,d0
        move.w  #158,d1
        move.w  #312,d2
        moveq   #22,d3
        moveq   #COL_NAVY,d4
        bsr.w   ed_box
        ; Active segment highlight band
        moveq   #0,d0
        move.b  ed_cur_seg(pc),d0
        mulu.w  #39,d0
        addq.w  #5,d0
        move.w  #159,d1
        moveq   #37,d2
        moveq   #20,d3
        moveq   #COL_SLT,d4
        bsr.w   ed_fill_rect
        ; Midline y=169
        moveq   #5,d0
        move.w  #314,d2
        move.w  #169,d1
        moveq   #COL_SLV,d4
        bsr.w   ed_hline
        ; Integrate hill waveform across 8 segments (sample every 3rd step -> 304 px!)
        moveq   #0,d5                   ; cumulative height
        moveq   #0,d7                   ; seg 0..7
.ev_s:  move.b  d7,d0
        bsr.w   ed_seg_ptr
        move.b  1(a0),d6                ; crv_hill
        move.b  d6,d0
        lsr.b   #5,d0
        andi.w  #7,d0                   ; hill_id
        lsl.w   #7,d0
        lea     ed_hills,a0
        adda.w  d0,a0
        moveq   #0,d3                   ; column inside seg (0..37)
.ev_c:  move.w  d3,d0
        mulu.w  #3,d0
        cmpi.w  #112,d0
        blt.s   .ev_i
        moveq   #111,d0
.ev_i:  move.b  (a0,d0.w),d1
        ext.w   d1
        btst    #4,d6
        beq.s   .ev_sg
        neg.w   d1
.ev_sg: add.w   d1,d5
        move.w  d5,d1
        asr.w   #3,d1
        neg.w   d1
        addi.w  #169,d1
        cmpi.w  #159,d1
        bge.s   .ec0
        move.w  #159,d1
.ec0:   cmpi.w  #178,d1
        ble.s   .ec1
        move.w  #178,d1
.ec1:   move.w  d7,d0
        mulu.w  #39,d0
        add.w   d3,d0
        addq.w  #5,d0
        cmpi.w  #314,d0
        ble.s   .ev_xok
        move.w  #314,d0
.ev_xok:
        moveq   #COL_GRN,d4
        bsr.w   ed_plot
        addq.w  #1,d1
        bsr.w   ed_plot
        addq.w  #1,d3
        cmpi.w  #38,d3
        blt.s   .ev_c
        addq.w  #1,d7
        cmpi.w  #8,d7
        blt.w   .ev_s
        rts

; ---- Always-Visible Bottom Command Bar (y=184..199, 8 x 40 px) -------------
ed_render_bottom_bar:
        moveq   #0,d7
.bb_l:  move.w  d7,d0
        mulu.w  #40,d0
        move.w  #184,d1
        moveq   #40,d2
        moveq   #16,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        cmp.b   ed_mode(pc),d7
        bne.s   .bb_n
        moveq   #COL_GOLD,d4
        moveq   #COL_WHT,d5
        moveq   #COL_NAVY,d6
.bb_n:  lea     bar_strs(pc),a0
        move.w  d7,-(sp)
        add.w   d7,d7
        adda.w  (a0,d7.w),a0
        bsr.w   ed_btn
        move.w  (sp)+,d7
        addq.w  #1,d7
        cmpi.w  #8,d7
        blt.s   .bb_l
        rts

; ---------------------------------------------------------------------------
; 6 Rich Visual Modals
; ---------------------------------------------------------------------------
; ---- MODAL 1: Visual 27-Sprite Picker (2 pages of 5x3) ---------------------
ed_render_mod_spr:
        moveq   #10,d0
        moveq   #8,d1
        move.w  #300,d2
        move.w  #172,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_GOLD,d5
        bsr.w   ed_box
        moveq   #11,d0
        moveq   #9,d1
        move.w  #298,d2
        moveq   #12,d3
        moveq   #COL_GOLD,d4
        bsr.w   ed_fill_rect
        moveq   #16,d0
        moveq   #12,d1
        moveq   #COL_NAVY,d4
        lea     s_mspr_hdr(pc),a0
        bsr.w   ed_str
        ; Grid: 5 cols x 3 rows (x=18, stride 57, w=55; y=24, stride 44, h=42)
        moveq   #0,d7                   ; slot 0..14
.ms_l:  moveq   #0,d6
        move.b  ed_spr_page(pc),d6
        mulu.w  #15,d6
        add.w   d7,d6                   ; index into valid_spr_ids (0..26)
        cmpi.w  #NUM_SPR_VALID,d6
        bge.w   .ms_nx
        move.w  d7,d0
        ext.l   d0
        divu.w  #5,d0                   ; row (low), col (high)
        move.w  d0,ed_tmp_y             ; row
        swap    d0                      ; col
        mulu.w  #57,d0
        addi.w  #18,d0
        move.w  d0,ed_tmp_x
        move.w  ed_tmp_y(pc),d1
        mulu.w  #44,d1
        addi.w  #24,d1
        move.w  d1,ed_tmp_y
        moveq   #55,d2
        moveq   #42,d3
        moveq   #COL_SLT,d4
        moveq   #COL_SLV,d5
        bsr.w   ed_box
        ; Draw real sprite thumb centered!
        lea     valid_spr_ids(pc),a0
        moveq   #0,d0
        move.b  (a0,d6.w),d0
        move.w  d0,-(sp)
        lsl.w   #2,d0
        lea     ed_spr_thumb,a1
        movea.l (a1,d0.w),a0
        move.w  ed_tmp_x(pc),d0
        addi.w  #27,d0
        move.w  ed_tmp_y(pc),d1
        addi.w  #29,d1
        cmpa.w  #0,a0
        bne.s   .ms_spr
        move.w  (sp)+,d2
        bsr.w   ed_draw_chev_icon
        bra.s   .ms_lbl
.ms_spr:
        addq.l  #2,sp
        move.w  ed_tmp_x(pc),d2
        addq.w  #1,d2
        move.w  d2,d3
        addi.w  #52,d3
        move.w  ed_tmp_y(pc),d4
        addq.w  #1,d4
        move.w  d4,d5
        addi.w  #29,d5
        bsr.w   ed_blit_sprite
.ms_lbl:
        ; Label underneath
        move.w  d6,d0
        mulu.w  #7,d0
        lea     spr_names(pc),a0
        adda.w  d0,a0
        move.w  ed_tmp_x(pc),d0
        addq.w  #4,d0
        move.w  ed_tmp_y(pc),d1
        addi.w  #32,d1
        moveq   #COL_WHT,d4
        bsr.w   ed_str
.ms_nx: addq.w  #1,d7
        cmpi.w  #15,d7
        blt.w   .ms_l
        ; Page & Close buttons (y=158..174)
        moveq   #18,d0
        move.w  #158,d1
        moveq   #60,d2
        moveq   #15,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_CYN,d5
        moveq   #COL_WHT,d6
        lea     s_prev(pc),a0
        bsr.w   ed_btn
        moveq   #84,d0
        lea     s_next(pc),a0
        bsr.w   ed_btn
        ; Page indicator P1/N
        lea     ed_str_buf,a1
        move.b  #'P',(a1)+
        move.b  ed_spr_page(pc),d0
        addi.b  #'1',d0
        move.b  d0,(a1)+
        move.b  #'/',(a1)+
        move.b  #'1'+SPR_MAX_PAGE,(a1)+
        clr.b   (a1)
        move.w  #166,d0
        move.w  #162,d1
        moveq   #COL_GOLD,d4
        lea     ed_str_buf,a0
        bsr.w   ed_str
        move.w  #240,d0
        move.w  #158,d1
        moveq   #60,d2
        moveq   #15,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        lea     s_close(pc),a0
        bsr.w   ed_btn
        rts

; ---- MODAL 2: Visual Horizon Picker (3x3 real horizons; 2 pages on 2 MB!) --
ed_render_mod_bg:
        moveq   #10,d0
        moveq   #8,d1
        move.w  #300,d2
        move.w  #172,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_GOLD,d5
        bsr.w   ed_box
        moveq   #11,d0
        moveq   #9,d1
        move.w  #298,d2
        moveq   #12,d3
        moveq   #COL_GOLD,d4
        bsr.w   ed_fill_rect
        moveq   #16,d0
        moveq   #12,d1
        moveq   #COL_NAVY,d4
        lea     s_mbg_hdr(pc),a0
        bsr.w   ed_str
        ifd     ARCADE_2MB
        ; Compact 3x3 grid (y=24,68,112, h=42) leaving room for P1/2..P2/2 footer!
        moveq   #0,d7
.mb_l:  moveq   #0,d6
        move.b  ed_bg_page(pc),d6
        mulu.w  #9,d6
        add.w   d7,d6                   ; real bg_id (0..16)
        cmpi.w  #NUM_BG,d6
        bge.w   .mb_nx
        move.w  d7,d0
        ext.l   d0
        divu.w  #3,d0
        move.w  d0,ed_tmp_y
        swap    d0                      ; col 0..2
        mulu.w  #96,d0
        addi.w  #16,d0                  ; multiple of 16!
        move.w  d0,ed_tmp_x
        move.w  ed_tmp_y(pc),d1
        mulu.w  #44,d1
        addi.w  #24,d1
        move.w  d1,ed_tmp_y
        move.w  #92,d2
        moveq   #42,d3
        moveq   #COL_SKY,d4
        moveq   #COL_SLV,d5
        bsr.w   ed_box
        move.w  d6,d0                   ; real bg_id
        move.w  ed_tmp_x(pc),d1
        move.w  ed_tmp_y(pc),d2
        addi.w  #32,d2
        moveq   #5,d3                   ; 80 px wide
        moveq   #6,d4                   ; mid pan
        move.w  ed_tmp_y(pc),d5
        addq.w  #1,d5
        move.w  ed_tmp_y(pc),d6
        addi.w  #32,d6
        bsr.w   ed_blit_horizon
        move.w  ed_tmp_x(pc),d0
        addq.w  #1,d0
        move.w  ed_tmp_y(pc),d1
        addi.w  #32,d1
        moveq   #90,d2
        moveq   #9,d3
        moveq   #COL_NAVY,d4
        bsr.w   ed_fill_rect
        moveq   #0,d0
        move.b  ed_bg_page(pc),d0
        mulu.w  #9,d0
        add.w   d7,d0
        mulu.w  #5,d0
        lea     bg_names(pc),a0
        adda.w  d0,a0
        move.w  ed_tmp_x(pc),d0
        addq.w  #4,d0
        move.w  ed_tmp_y(pc),d1
        addi.w  #33,d1
        moveq   #COL_GOLD,d4
        bsr.w   ed_str
.mb_nx: addq.w  #1,d7
        cmpi.w  #9,d7
        blt.w   .mb_l
        ; Page & Close buttons (y=158..173)
        moveq   #18,d0
        move.w  #158,d1
        moveq   #60,d2
        moveq   #15,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_CYN,d5
        moveq   #COL_WHT,d6
        lea     s_prev(pc),a0
        bsr.w   ed_btn
        moveq   #84,d0
        lea     s_next(pc),a0
        bsr.w   ed_btn
        lea     ed_str_buf,a1
        move.b  #'P',(a1)+
        move.b  ed_bg_page(pc),d0
        addi.b  #'1',d0
        move.b  d0,(a1)+
        move.b  #'/',(a1)+
        move.b  #'2',(a1)+
        clr.b   (a1)
        move.w  #166,d0
        move.w  #162,d1
        moveq   #COL_GOLD,d4
        lea     ed_str_buf,a0
        bsr.w   ed_str
        move.w  #240,d0
        move.w  #158,d1
        moveq   #60,d2
        moveq   #15,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        lea     s_close(pc),a0
        bsr.w   ed_btn
        rts
        else
        ; 3x3 grid: x=16,112,208 (w=96 = 6*16px groups exact!) y=26,76,126 (h=44)
        moveq   #0,d7
.mb_l:  move.w  d7,d0
        ext.l   d0
        divu.w  #3,d0
        move.w  d0,ed_tmp_y
        swap    d0                      ; col 0..2
        mulu.w  #96,d0
        addi.w  #16,d0                  ; multiple of 16!
        move.w  d0,ed_tmp_x
        move.w  ed_tmp_y(pc),d1
        mulu.w  #49,d1
        addi.w  #26,d1
        move.w  d1,ed_tmp_y
        move.w  #92,d2
        moveq   #44,d3
        moveq   #COL_SKY,d4
        moveq   #COL_SLV,d5
        bsr.w   ed_box
        move.w  d7,d0                   ; bg_id
        move.w  ed_tmp_x(pc),d1
        move.w  ed_tmp_y(pc),d2
        addi.w  #34,d2
        moveq   #5,d3                   ; 80 px wide
        moveq   #6,d4                   ; mid pan
        move.w  ed_tmp_y(pc),d5
        addq.w  #1,d5
        move.w  ed_tmp_y(pc),d6
        addi.w  #34,d6
        bsr.w   ed_blit_horizon
        move.w  ed_tmp_x(pc),d0
        addq.w  #1,d0
        move.w  ed_tmp_y(pc),d1
        addi.w  #34,d1
        moveq   #90,d2
        moveq   #9,d3
        moveq   #COL_NAVY,d4
        bsr.w   ed_fill_rect
        move.w  d7,d0
        mulu.w  #5,d0
        lea     bg_names(pc),a0
        adda.w  d0,a0
        move.w  ed_tmp_x(pc),d0
        addq.w  #4,d0
        move.w  ed_tmp_y(pc),d1
        addi.w  #35,d1
        moveq   #COL_GOLD,d4
        bsr.w   ed_str
        addq.w  #1,d7
        cmpi.w  #9,d7
        blt.w   .mb_l
        rts
        endc

; ---- MODAL 3: RGB Palette & 8 Biome Presets --------------------------------
ed_render_mod_pal:
        moveq   #12,d0
        moveq   #10,d1
        move.w  #296,d2
        move.w  #168,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_GOLD,d5
        bsr.w   ed_box
        moveq   #13,d0
        moveq   #11,d1
        move.w  #294,d2
        moveq   #12,d3
        moveq   #COL_GOLD,d4
        bsr.w   ed_fill_rect
        moveq   #18,d0
        moveq   #14,d1
        moveq   #COL_NAVY,d4
        lea     s_mpal_hdr(pc),a0
        bsr.w   ed_str

        ; 5 color rows: GND1, GND2, RD1, RD2, CURB (y=28, 48, 68, 88, 108)
        bsr.w   ed_cur_theme_ptr
        movea.l a0,a4                   ; +4=g1, +6=g2, +8=r1, +10=r2, +12=cb
        moveq   #0,d7
.pl_r:  move.w  d7,d1
        mulu.w  #19,d1
        addi.w  #28,d1
        move.w  d1,ed_tmp_y
        lea     pal_row_strs(pc),a0
        move.w  d7,d0
        mulu.w  #6,d0
        adda.w  d0,a0
        moveq   #18,d0
        addi.w  #4,d1
        moveq   #COL_WHT,d4
        bsr.w   ed_str
        ; Read 9-bit ST RGB word
        move.w  d7,d0
        add.w   d0,d0
        move.w  4(a4,d0.w),d6           ; $0RGB
        ; 3 channel blocks: R(x=66), G(x=136), B(x=206) each with [-] val [+]
        moveq   #0,d5                   ; ch 0=R, 1=G, 2=B
.pl_c:  move.w  d5,d0
        mulu.w  #70,d0
        addi.w  #66,d0
        move.w  d0,ed_tmp_x
        move.w  ed_tmp_y(pc),d1
        moveq   #16,d2
        moveq   #15,d3
        moveq   #COL_SLT,d4
        move.w  d5,-(sp)
        move.w  d6,-(sp)
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        lea     s_minus(pc),a0
        bsr.w   ed_btn
        ; Value nibble (shift 8, 4, 0 for R, G, B)
        move.w  (sp),d6
        move.w  2(sp),d0
        moveq   #8,d1
        tst.w   d0
        beq.s   .ch_sh
        moveq   #4,d1
        cmpi.w  #1,d0
        beq.s   .ch_sh
        moveq   #0,d1
.ch_sh: lsr.w   d1,d6
        andi.w  #7,d6
        lea     ed_str_buf,a1
        lea     rgb_ch_lbl(pc),a0
        move.b  (a0,d0.w),(a1)+
        move.b  #':',(a1)+
        addi.b  #'0',d6
        move.b  d6,(a1)+
        clr.b   (a1)
        move.w  ed_tmp_x(pc),d0
        addi.w  #18,d0
        move.w  ed_tmp_y(pc),d1
        addq.w  #4,d1
        moveq   #COL_GOLD,d4
        lea     ed_str_buf,a0
        bsr.w   ed_str
        move.w  ed_tmp_x(pc),d0
        addi.w  #42,d0
        move.w  ed_tmp_y(pc),d1
        moveq   #16,d2
        moveq   #15,d3
        moveq   #COL_SLT,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        lea     s_plus(pc),a0
        bsr.w   ed_btn
        move.w  (sp)+,d6
        move.w  (sp)+,d5
        addq.w  #1,d5
        cmpi.w  #3,d5
        blt.w   .pl_c
        ; Swatch box at right of row (x=274..300) for GND1/RD1/CURB live preview
        cmpi.w  #1,d7
        beq.s   .pl_sw_n
        cmpi.w  #3,d7
        beq.s   .pl_sw_n
        moveq   #COL_GND,d4
        tst.w   d7
        beq.s   .pl_sw
        moveq   #COL_ROAD,d4
        cmpi.w  #2,d7
        beq.s   .pl_sw
        moveq   #COL_CURB,d4
.pl_sw: move.w  #276,d0
        move.w  ed_tmp_y(pc),d1
        moveq   #22,d2
        moveq   #15,d3
        moveq   #COL_WHT,d5
        bsr.w   ed_box
.pl_sw_n:
        addq.w  #1,d7
        cmpi.w  #5,d7
        blt.w   .pl_r

        ; 8 Biome preset buttons (4x2 at y=126, 143)
        moveq   #0,d7
.bp_l:  move.w  d7,d0
        andi.w  #3,d0
        mulu.w  #70,d0
        addi.w  #18,d0
        move.w  d7,d1
        lsr.w   #2,d1
        mulu.w  #16,d1
        addi.w  #127,d1
        moveq   #66,d2
        moveq   #14,d3
        moveq   #COL_SLT,d4
        moveq   #COL_CYN,d5
        moveq   #COL_WHT,d6
        lea     biome_names(pc),a0
        move.w  d7,-(sp)
        mulu.w  #9,d7
        adda.w  d7,a0
        bsr.w   ed_btn
        move.w  (sp)+,d7
        addq.w  #1,d7
        cmpi.w  #8,d7
        blt.s   .bp_l
        ; [CLOSE] button
        move.w  #240,d0
        move.w  #160,d1
        moveq   #60,d2
        moveq   #14,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_GOLD,d5
        moveq   #COL_WHT,d6
        lea     s_close(pc),a0
        bsr.w   ed_btn
        rts

; ---- MODAL 4: Course Manager (full map, name, stages, crowd, timers, gen) --
ed_render_mod_crse:
        moveq   #10,d0
        moveq   #8,d1
        move.w  #300,d2
        move.w  #172,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_GOLD,d5
        bsr.w   ed_box
        moveq   #11,d0
        moveq   #9,d1
        move.w  #298,d2
        moveq   #12,d3
        moveq   #COL_GOLD,d4
        bsr.w   ed_fill_rect
        moveq   #16,d0
        moveq   #12,d1
        moveq   #COL_NAVY,d4
        lea     s_mcrse_hdr(pc),a0
        bsr.w   ed_str
        ; Left: full-course 2D map (16,26, 120x120)
        moveq   #16,d0
        moveq   #26,d1
        move.w  #120,d2
        moveq   #120,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        bsr.w   ed_box
        moveq   #18,d0
        moveq   #28,d1
        move.w  #116,d2
        moveq   #116,d3
        bsr.w   ed_draw_track_map
        ; Right controls (x=142..302):
        ; Row 1: Course slots [C1][C2][C3][C4] [+C][-C] (y=26..40)
        moveq   #0,d7
.cs_l:  move.w  d7,d0
        mulu.w  #24,d0
        addi.w  #142,d0
        moveq   #26,d1
        moveq   #22,d2
        moveq   #14,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        cmp.b   ed_shc_buf+6,d7
        bcs.s   .cs_ex
        moveq   #COL_SLT,d6
        bra.s   .cs_tx
.cs_ex: cmp.b   ed_cur_crs(pc),d7
        bne.s   .cs_tx
        moveq   #COL_GOLD,d4
        moveq   #COL_WHT,d5
        moveq   #COL_NAVY,d6
.cs_tx: lea     ed_str_buf,a1
        move.b  #'C',(a1)+
        move.w  d0,-(sp)
        move.b  #'1',d0
        add.b   d7,d0
        move.b  d0,(a1)+
        clr.b   (a1)
        move.w  (sp)+,d0
        lea     ed_str_buf,a0
        bsr.w   ed_btn
        addq.w  #1,d7
        cmpi.w  #4,d7
        blt.s   .cs_l
        move.w  #240,d0
        moveq   #26,d1
        moveq   #28,d2
        moveq   #14,d3
        moveq   #COL_GRN,d4
        moveq   #COL_WHT,d5
        moveq   #COL_NAVY,d6
        lea     s_add_c(pc),a0
        bsr.w   ed_btn
        move.w  #272,d0
        moveq   #COL_RED,d4
        lea     s_del_c(pc),a0
        bsr.w   ed_btn

        ; Row 2: Editable course name box (y=45..60)
        move.w  #142,d0
        moveq   #45,d1
        move.w  #158,d2
        moveq   #15,d3
        moveq   #COL_SLT,d4
        moveq   #COL_SLV,d5
        cmpi.b  #1,ed_text_mode
        bne.s   .cn_u
        moveq   #COL_GOLD,d5
.cn_u:  bsr.w   ed_box
        bsr.w   ed_cur_crs_ptr
        move.w  #146,d0
        moveq   #49,d1
        moveq   #COL_GOLD,d4
        bsr.w   ed_str

        ; Row 3: Stage count [-] STG:06 [+] (y=65..80)
        move.w  #142,d0
        moveq   #65,d1
        moveq   #22,d2
        moveq   #14,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        lea     s_minus(pc),a0
        bsr.w   ed_btn
        move.w  #278,d0
        lea     s_plus(pc),a0
        bsr.w   ed_btn
        bsr.w   ed_cur_crs_ptr
        lea     ed_str_buf,a1
        move.b  #'S',(a1)+
        move.b  #'T',(a1)+
        move.b  #'G',(a1)+
        move.b  #':',(a1)+
        moveq   #0,d0
        move.b  C_NSTG(a0),d0
        bsr.w   ed_fmt_u2
        clr.b   (a1)
        move.w  #188,d0
        moveq   #69,d1
        moveq   #COL_WHT,d4
        lea     ed_str_buf,a0
        bsr.w   ed_str

        ; Row 4: [+INS] [-DEL] [<MV] [MV>] (y=84..99)
        move.w  #142,d0
        moveq   #84,d1
        moveq   #38,d2
        moveq   #14,d3
        moveq   #COL_SLT,d4
        moveq   #COL_CYN,d5
        moveq   #COL_WHT,d6
        lea     s_ins(pc),a0
        bsr.w   ed_btn
        move.w  #182,d0
        moveq   #COL_RED,d5
        lea     s_del(pc),a0
        bsr.w   ed_btn
        move.w  #222,d0
        moveq   #COL_SLV,d5
        lea     s_mv_l(pc),a0
        bsr.w   ed_btn
        move.w  #262,d0
        lea     s_mv_r(pc),a0
        bsr.w   ed_btn

        ; Row 5: [GEN RANDOM STAGE] (y=103..117)
        move.w  #142,d0
        moveq   #103,d1
        move.w  #158,d2
        moveq   #14,d3
        moveq   #COL_GRN,d4
        moveq   #COL_WHT,d5
        moveq   #COL_NAVY,d6
        lea     s_gen_stg(pc),a0
        bsr.w   ed_btn

        ; Row 6: Crowd toggle + Timers (y=122..152)
        bsr.w   ed_cur_crs_ptr
        move.b  C_CROWD(a0),d0
        lea     s_crd_afr(pc),a0
        tst.b   d0
        beq.s   .cg
        lea     s_crd_amr(pc),a0
.cg:    move.w  #142,d0
        moveq   #122,d1
        move.w  #158,d2
        moveq   #14,d3
        moveq   #COL_SLT,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        bsr.w   ed_btn

        ; Timers: INIT:50 [-] [+]  BON:32 [-] [+] (y=140..154)
        bsr.w   ed_cur_crs_ptr
        lea     ed_str_buf,a1
        move.b  #'I',(a1)+
        move.b  #'N',(a1)+
        move.b  #':',(a1)+
        moveq   #0,d0
        move.b  C_INIT_T(a0),d0
        bsr.w   ed_fmt_u2
        move.b  #'S',(a1)+
        clr.b   (a1)
        move.w  #142,d0
        move.w  #144,d1
        moveq   #COL_WHT,d4
        lea     ed_str_buf,a0
        bsr.w   ed_str
        move.w  #184,d0
        move.w  #140,d1
        moveq   #16,d2
        moveq   #14,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        lea     s_minus(pc),a0
        bsr.w   ed_btn
        move.w  #202,d0
        lea     s_plus(pc),a0
        bsr.w   ed_btn

        bsr.w   ed_cur_crs_ptr
        lea     ed_str_buf,a1
        move.b  #'B',(a1)+
        move.b  #'N',(a1)+
        move.b  #':',(a1)+
        moveq   #0,d0
        move.b  C_BONUS_T(a0),d0
        bsr.w   ed_fmt_u2
        clr.b   (a1)
        move.w  #224,d0
        move.w  #144,d1
        moveq   #COL_WHT,d4
        lea     ed_str_buf,a0
        bsr.w   ed_str
        move.w  #262,d0
        move.w  #140,d1
        moveq   #16,d2
        moveq   #14,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        lea     s_minus(pc),a0
        bsr.w   ed_btn
        move.w  #280,d0
        lea     s_plus(pc),a0
        bsr.w   ed_btn

        ; Bottom row: [CLOSE] (y=160..174)
        move.w  #240,d0
        move.w  #160,d1
        moveq   #60,d2
        moveq   #14,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_GOLD,d5
        moveq   #COL_WHT,d6
        lea     s_close(pc),a0
        bsr.w   ed_btn
        moveq   #16,d0
        move.w  #158,d1
        moveq   #COL_CYN,d4
        lea     s_crse_hint(pc),a0
        bsr.w   ed_str
        rts

; ---- MODAL 5: Test Drive (This Stage / Full Course / Music) ----------------
ed_render_mod_test:
        moveq   #32,d0
        moveq   #28,d1
        move.w  #256,d2
        move.w  #134,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_GOLD,d5
        bsr.w   ed_box
        moveq   #33,d0
        moveq   #29,d1
        move.w  #254,d2
        moveq   #12,d3
        moveq   #COL_GOLD,d4
        bsr.w   ed_fill_rect
        moveq   #42,d0
        moveq   #32,d1
        moveq   #COL_NAVY,d4
        lea     s_mtest_hdr(pc),a0
        bsr.w   ed_str

        ; [TEST THIS STAGE] y=52..72
        moveq   #48,d0
        moveq   #52,d1
        move.w  #224,d2
        moveq   #20,d3
        moveq   #COL_GRN,d4
        moveq   #COL_WHT,d5
        moveq   #COL_NAVY,d6
        lea     s_t_stage(pc),a0
        bsr.w   ed_btn
        ; [TEST FULL COURSE] y=78..98
        moveq   #48,d0
        moveq   #78,d1
        moveq   #COL_CYN,d4
        moveq   #COL_WHT,d5
        moveq   #COL_NAVY,d6
        lea     s_t_full(pc),a0
        bsr.w   ed_btn
        ; [MUSIC: OFF / TRK 1..4] y=104..122
        lea     s_t_mus_off(pc),a0
        move.b  ed_test_music(pc),d0
        bmi.s   .tm_g
        lea     ed_str_buf,a1
        move.b  #'M',(a1)+
        move.b  #'U',(a1)+
        move.b  #'S',(a1)+
        move.b  #'I',(a1)+
        move.b  #'C',(a1)+
        move.b  #':',(a1)+
        move.b  #' ',(a1)+
        move.b  #'T',(a1)+
        move.b  #'R',(a1)+
        move.b  #'K',(a1)+
        move.b  #' ',(a1)+
        addi.b  #'1',d0
        move.b  d0,(a1)+
        clr.b   (a1)
        lea     ed_str_buf,a0
.tm_g:  moveq   #48,d0
        moveq   #104,d1
        move.w  #224,d2
        moveq   #16,d3
        moveq   #COL_SLT,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        bsr.w   ed_btn
        ; Hint text y=129 + [CLOSE] y=140
        moveq   #44,d0
        move.w  #128,d1
        moveq   #COL_GOLD,d4
        lea     s_t_hint(pc),a0
        bsr.w   ed_str
        move.w  #128,d0
        move.w  #141,d1
        moveq   #64,d2
        moveq   #14,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        lea     s_close(pc),a0
        bsr.w   ed_btn
        rts

; ---- MODAL 6: File & Remix (.SHC HD / A:\ + Stock Templates) ---------------
ed_render_mod_file:
        moveq   #10,d0
        moveq   #8,d1
        move.w  #300,d2
        move.w  #172,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_GOLD,d5
        bsr.w   ed_box
        moveq   #11,d0
        moveq   #9,d1
        move.w  #298,d2
        moveq   #12,d3
        moveq   #COL_GOLD,d4
        bsr.w   ed_fill_rect
        moveq   #16,d0
        moveq   #12,d1
        moveq   #COL_NAVY,d4
        lea     s_mfile_hdr(pc),a0
        bsr.w   ed_str

        ; Row 1: Remix Original [AFR] [ASI] [AME] [EUR] [NEW] (y=26..40)
        moveq   #18,d0
        moveq   #26,d1
        moveq   #50,d2
        moveq   #14,d3
        moveq   #COL_SLT,d4
        moveq   #COL_CYN,d5
        moveq   #COL_WHT,d6
        lea     s_rx_afr(pc),a0
        bsr.w   ed_btn
        moveq   #72,d0
        lea     s_rx_asi(pc),a0
        bsr.w   ed_btn
        moveq   #126,d0
        lea     s_rx_ame(pc),a0
        bsr.w   ed_btn
        move.w  #180,d0
        lea     s_rx_eur(pc),a0
        bsr.w   ed_btn
        move.w  #234,d0
        moveq   #68,d2
        moveq   #COL_GRN,d5
        lea     s_rx_new(pc),a0
        bsr.w   ed_btn

        ; Row 2: Drive toggle [COURSES\] [A:\] (y=44..58)
        moveq   #18,d0
        moveq   #44,d1
        moveq   #96,d2
        moveq   #14,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        tst.b   ed_drive_a
        bne.s   .dc_u
        moveq   #COL_GOLD,d4
        moveq   #COL_WHT,d5
        moveq   #COL_NAVY,d6
.dc_u:  lea     s_drv_c(pc),a0
        bsr.w   ed_btn
        moveq   #120,d0
        moveq   #96,d2
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        moveq   #COL_WHT,d6
        tst.b   ed_drive_a
        beq.s   .da_u
        moveq   #COL_GOLD,d4
        moveq   #COL_WHT,d5
        moveq   #COL_NAVY,d6
.da_u:  lea     s_drv_a(pc),a0
        bsr.w   ed_btn

        ; Row 3: File list box (x=18..302, y=62..130, 6 visible rows)
        moveq   #18,d0
        moveq   #62,d1
        move.w  #284,d2
        moveq   #68,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_SLV,d5
        bsr.w   ed_box
        move.w  ed_fl_cnt(pc),d7
        beq.s   .fl_none
        cmpi.w  #6,d7
        ble.s   .fl_ok
        moveq   #6,d7
.fl_ok: moveq   #0,d6
.fl_lp: move.w  d6,d1
        mulu.w  #11,d1
        addi.w  #64,d1
        move.w  d6,d0
        add.w   ed_fl_scr(pc),d0
        cmp.w   ed_fl_sel(pc),d0
        bne.s   .fl_u
        moveq   #20,d0
        move.w  #280,d2
        moveq   #10,d3
        moveq   #COL_GOLD,d4
        bsr.w   ed_fill_rect
        moveq   #COL_NAVY,d4
        bra.s   .fl_t
.fl_u:  moveq   #COL_WHT,d4
.fl_t:  move.w  d6,d0
        add.w   ed_fl_scr(pc),d0
        lsl.w   #4,d0
        lea     ed_fl_names,a0
        adda.w  d0,a0
        moveq   #24,d0
        addq.w  #1,d1
        bsr.w   ed_str
        addq.w  #1,d6
        cmp.w   d7,d6
        blt.s   .fl_lp
        bra.s   .fl_act
.fl_none:
        moveq   #64,d0
        moveq   #92,d1
        moveq   #COL_GOLD,d4
        lea     s_fl_none(pc),a0
        bsr.w   ed_str
.fl_act:
        ; Row 4: Editable filename box + [LOAD] [SAVE] [CLOSE] (y=136..152)
        moveq   #18,d0
        move.w  #136,d1
        move.w  #116,d2
        moveq   #15,d3
        moveq   #COL_SLT,d4
        moveq   #COL_SLV,d5
        cmpi.b  #2,ed_text_mode
        bne.s   .fn_u
        moveq   #COL_GOLD,d5
.fn_u:  bsr.w   ed_box
        lea     ed_cur_fname,a0
        moveq   #22,d0
        move.w  #140,d1
        moveq   #COL_WHT,d4
        bsr.w   ed_str
        move.w  #140,d0
        move.w  #136,d1
        moveq   #48,d2
        moveq   #15,d3
        moveq   #COL_NAVY,d4
        moveq   #COL_CYN,d5
        moveq   #COL_WHT,d6
        lea     s_load(pc),a0
        bsr.w   ed_btn
        move.w  #194,d0
        moveq   #COL_GRN,d5
        lea     s_save(pc),a0
        bsr.w   ed_btn
        move.w  #248,d0
        moveq   #54,d2
        moveq   #COL_SLV,d5
        lea     s_close(pc),a0
        bsr.w   ed_btn
        ; Hint line y=158
        moveq   #18,d0
        move.w  #158,d1
        moveq   #COL_CYN,d4
        lea     s_fl_hint(pc),a0
        bsr.w   ed_str
        rts

; ---------------------------------------------------------------------------
; Keyboard Input Handler (non-blocking Bconstat(2)/Bconin(2))
; ---------------------------------------------------------------------------
ed_poll_key:
        move.w  #2,-(sp)
        move.w  #1,-(sp)                ; Bconstat(CON)
        trap    #13
        addq.l  #4,sp
        tst.w   d0
        beq.w   .pk_r
        move.w  #2,-(sp)
        move.w  #2,-(sp)                ; Bconin(CON)
        trap    #13
        addq.l  #4,sp
        move.l  d0,d1
        swap    d1                      ; d1.b = scancode, d0.b = ASCII

        ; Text entry mode (Course Name = 1, Filename = 2)
        tst.b   ed_text_mode
        bne.w   ed_handle_text_key

        ; ESC closes modal or exits editor
        cmpi.b  #$01,d1
        bne.s   .pk_no_esc
        tst.b   ed_modal
        beq.s   .pk_exit
        clr.b   ed_modal
        clr.b   ed_text_mode
        st.b    ed_dirty
        rts
.pk_exit:
        clr.w   ed_exit_code
        rts
.pk_no_esc:
        ; If modal open, handle simple modal shortcuts
        tst.b   ed_modal
        beq.w   .pk_no_mod
        ifd     ARCADE_2MB
        cmpi.b  #MOD_BG,ed_modal
        bne.s   .pk_not_bg
        cmpi.b  #'[',d0
        beq.s   .pk_bgtog
        cmpi.b  #']',d0
        beq.s   .pk_bgtog
        cmpi.b  #' ',d0
        bne.w   .pk_r
.pk_bgtog:
        eori.b  #1,ed_bg_page
        st.b    ed_dirty
        rts
.pk_not_bg:
        endc
        cmpi.b  #MOD_SPR,ed_modal
        bne.w   .pk_r
        cmpi.b  #'[',d0
        bne.s   .pk_sp1
        subq.b  #1,ed_spr_page
        bpl.s   .pk_sp_ok
        move.b  #SPR_MAX_PAGE,ed_spr_page
.pk_sp_ok:
        st.b    ed_dirty
        rts
.pk_sp1:
        cmpi.b  #']',d0
        beq.s   .pk_sp_nx
        cmpi.b  #' ',d0
        bne.w   .pk_r
.pk_sp_nx:
        addq.b  #1,ed_spr_page
        cmpi.b  #SPR_MAX_PAGE,ed_spr_page
        bls.s   .pk_sp_ok
        clr.b   ed_spr_page
        st.b    ed_dirty
        rts
.pk_no_mod:
        ; Arrow keys
        cmpi.b  #$4b,d1                 ; Left -> prev seg
        bne.s   .pk_rgt
        tst.b   ed_cur_seg
        beq.w   .pk_r
        subq.b  #1,ed_cur_seg
        st.b    ed_dirty
        rts
.pk_rgt:
        cmpi.b  #$4d,d1                 ; Right -> next seg
        bne.s   .pk_up
        cmpi.b  #7,ed_cur_seg
        bge.w   .pk_r
        addq.b  #1,ed_cur_seg
        st.b    ed_dirty
        rts
.pk_up: cmpi.b  #$48,d1                 ; Up -> prev stage
        bne.s   .pk_dn
        bra.w   ed_prev_stage
.pk_dn: cmpi.b  #$50,d1                 ; Down -> next stage
        bne.s   .pk_asc
        bra.w   ed_next_stage
.pk_asc:
        cmpi.b  #'a',d0
        blo.s   .pk_up2
        cmpi.b  #'z',d0
        bhi.s   .pk_up2
        subi.b  #32,d0
.pk_up2:
        cmpi.b  #'1',d0
        bne.s   .k2
        move.b  #MODE_ROAD,ed_mode
        clr.b   ed_show_map
        st.b    ed_dirty
        rts
.k2:    cmpi.b  #'2',d0
        bne.s   .k3
        move.b  #MODE_HILL,ed_mode
        clr.b   ed_show_map
        st.b    ed_dirty
        rts
.k3:    cmpi.b  #'3',d0
        bne.s   .k4
        move.b  #MODE_PROP,ed_mode
        clr.b   ed_show_map
        st.b    ed_dirty
        rts
.k4:    cmpi.b  #'4',d0
        bne.s   .km
        move.b  #MODE_LOOK,ed_mode
        clr.b   ed_show_map
        st.b    ed_dirty
        rts
.km:    cmpi.b  #'M',d0
        bne.s   .kd
        eori.b  #1,ed_show_map
        st.b    ed_dirty
        rts
.kd:    cmpi.b  #'D',d0
        bne.s   .kz
        eori.b  #1,ed_drive_on
        clr.w   ed_drv_div
        st.b    ed_dirty
        rts
.kz:    cmpi.b  #'Z',d0
        bne.s   .kc
        bra.w   ed_do_undo
.kc:    cmpi.b  #'C',d0
        bne.s   .kt
        move.b  #MOD_CRSE,ed_modal
        st.b    ed_dirty
        rts
.kt:    cmpi.b  #'T',d0
        bne.s   .kf
        move.b  #MOD_TEST,ed_modal
        st.b    ed_dirty
        rts
.kf:    cmpi.b  #'F',d0
        bne.s   .ks
        bsr.w   ed_scan_files
        move.b  #MOD_FILE,ed_modal
        st.b    ed_dirty
        rts
.ks:    cmpi.b  #'S',d0
        bne.s   .kb
        move.b  #MOD_SPR,ed_modal
        st.b    ed_dirty
        rts
.kb:    cmpi.b  #'B',d0
        bne.s   .kp
        move.b  #MOD_BG,ed_modal
        st.b    ed_dirty
        rts
.kp:    cmpi.b  #'P',d0
        bne.s   .kbr
        move.b  #MOD_PAL,ed_modal
        st.b    ed_dirty
        rts
.kbr:   cmpi.b  #'[',d0
        beq.w   ed_prev_stage
        cmpi.b  #']',d0
        beq.w   ed_next_stage
.pk_r:  rts

ed_handle_text_key:
        cmpi.b  #$01,d1                 ; ESC
        beq.w   .tk_end
        cmpi.b  #$1c,d1                 ; Return
        beq.w   .tk_end
        cmpi.b  #1,ed_text_mode
        beq.s   .tk_crs
        lea     ed_cur_fname,a0
        moveq   #8,d3                   ; base name max 8 chars (before .SHC)
        bra.s   .tk_do
.tk_crs:
        bsr.w   ed_cur_crs_ptr
        moveq   #11,d3                  ; course name max 11 chars
.tk_do:
        cmpi.b  #$0e,d1                 ; Backspace
        bne.s   .tk_ch
        moveq   #0,d2
.tk_ln: tst.b   0(a0,d2.w)
        beq.s   .tk_bs
        addq.w  #1,d2
        bra.s   .tk_ln
.tk_bs: tst.w   d2
        beq.s   .tk_done
        clr.b   -1(a0,d2.w)
        st.b    ed_dirty
        rts
.tk_ch:
        cmpi.b  #'a',d0
        blo.s   .tk_up
        cmpi.b  #'z',d0
        bhi.s   .tk_up
        subi.b  #32,d0
.tk_up: cmpi.b  #' ',d0
        blo.s   .tk_done
        cmpi.b  #'Z',d0
        bhi.s   .tk_done
        ; Don't allow space in DOS filename
        cmpi.b  #2,ed_text_mode
        bne.s   .tk_ap
        cmpi.b  #' ',d0
        beq.s   .tk_done
        cmpi.b  #'.',d0
        beq.s   .tk_done
.tk_ap: moveq   #0,d2
.tk_l2: tst.b   0(a0,d2.w)
        beq.s   .tk_p
        addq.w  #1,d2
        bra.s   .tk_l2
.tk_p:  cmp.w   d3,d2
        bge.s   .tk_done
        move.b  d0,0(a0,d2.w)
        clr.b   1(a0,d2.w)
        st.b    ed_dirty
        rts
.tk_end:
        clr.b   ed_text_mode
        st.b    ed_dirty
.tk_done:
        rts

; ---------------------------------------------------------------------------
; Mouse Input & Hit-Testing
; ---------------------------------------------------------------------------
ed_poll_mouse:
        move.b  ed_mbtn(pc),d2
        move.b  ed_prev_mbtn(pc),d3
        move.b  d2,ed_prev_mbtn
        move.w  ed_mx(pc),d0
        move.w  ed_my(pc),d1
        ; Compute fresh click edges
        move.b  d2,d4
        not.b   d3
        and.b   d3,d4                   ; fresh pressed bits: bit 1=L, bit 0=R
        ; Release ends drag
        btst    #1,d2
        bne.s   .pm_chk_r
        clr.b   ed_paint_drag
.pm_chk_r:
        ; Right-click closes modal OR resets segment card
        btst    #0,d4
        beq.s   .pm_chk_l
        tst.b   ed_modal
        beq.s   .pm_rc_main
        clr.b   ed_modal
        clr.b   ed_text_mode
        st.b    ed_dirty
        rts
.pm_rc_main:
        cmpi.w  #109,d1
        blo.s   .pm_ret
        cmpi.w  #155,d1
        bhi.s   .pm_ret
        bra.w   ed_rclick_timeline
.pm_chk_l:
        ; Fresh left click?
        btst    #1,d4
        bne.s   .pm_lclick
        ; Continuous drag painting on timeline?
        tst.b   ed_paint_drag
        beq.s   .pm_ret
        tst.b   ed_modal
        bne.s   .pm_ret
        cmpi.w  #109,d1
        blo.s   .pm_ret
        cmpi.w  #155,d1
        bhi.s   .pm_ret
        bra.w   ed_paint_timeline_seg
.pm_ret:
        rts

.pm_lclick:
        clr.b   ed_text_mode
        moveq   #0,d5
        move.b  ed_modal(pc),d5
        beq.s   .pm_main
        cmpi.b  #MOD_SPR,d5
        beq.w   ed_click_mod_spr
        cmpi.b  #MOD_BG,d5
        beq.w   ed_click_mod_bg
        cmpi.b  #MOD_PAL,d5
        beq.w   ed_click_mod_pal
        cmpi.b  #MOD_CRSE,d5
        beq.w   ed_click_mod_crse
        cmpi.b  #MOD_TEST,d5
        beq.w   ed_click_mod_test
        bra.w   ed_click_mod_file

.pm_main:
        ; Bottom Command Bar (y >= 184)
        cmpi.w  #184,d1
        bge.w   ed_click_bottom_bar
        ; Top Header Bar (y < 12)
        cmpi.w  #12,d1
        blt.w   ed_click_topbar
        ; Middle: 8 Segment Cards (y=109..155)
        cmpi.w  #109,d1
        blt.s   .pm_top_pan
        cmpi.w  #155,d1
        ble.w   ed_lclick_timeline
        ; Elevation ribbon (y=158..180): click jumps to segment!
        cmpi.w  #158,d1
        blt.s   .pm_ret
        cmpi.w  #180,d1
        bhi.s   .pm_ret
        bra.w   ed_click_elev_jump
.pm_top_pan:
        ; Vista (x < 178): click toggles [DRV] live preview!
        cmpi.w  #178,d0
        bge.w   ed_click_right_panel
        eori.b  #1,ed_drive_on
        clr.w   ed_drv_div
        st.b    ed_dirty
        rts

ed_click_bottom_bar:
        ext.l   d0
        divu.w  #40,d0                  ; 0..7
        cmpi.w  #4,d0
        bge.s   .cb_m
        move.b  d0,ed_mode
        clr.b   ed_show_map
        st.b    ed_dirty
        rts
.cb_m:  cmpi.w  #4,d0
        bne.s   .cb_t
        move.b  #MOD_CRSE,ed_modal
        st.b    ed_dirty
        rts
.cb_t:  cmpi.w  #5,d0
        bne.s   .cb_f
        move.b  #MOD_TEST,ed_modal
        st.b    ed_dirty
        rts
.cb_f:  cmpi.w  #6,d0
        bne.s   .cb_x
        bsr.w   ed_scan_files
        move.b  #MOD_FILE,ed_modal
        st.b    ed_dirty
        rts
.cb_x:  clr.w   ed_exit_code
        rts

ed_click_topbar:
        cmpi.w  #122,d0
        blt.s   .ct_r
        cmpi.w  #136,d0
        ble.w   ed_prev_stage
        cmpi.w  #138,d0
        blt.s   .ct_r
        cmpi.w  #152,d0
        ble.w   ed_next_stage
        cmpi.w  #162,d0
        blt.s   .ct_r
        cmpi.w  #194,d0
        ble.w   ed_copy_stage
        cmpi.w  #196,d0
        blt.s   .ct_r
        cmpi.w  #228,d0
        ble.w   ed_paste_stage
        cmpi.w  #230,d0
        blt.s   .ct_r
        cmpi.w  #262,d0
        ble.w   ed_do_undo
        cmpi.w  #264,d0
        blt.s   .ct_r
        eori.b  #1,ed_drive_on
        clr.w   ed_drv_div
        st.b    ed_dirty
.ct_r:  rts

ed_click_right_panel:
        ; Toggle [MAP] / [PAN] at x=282..316, y=14..24
        cmpi.w  #25,d1
        bge.s   .cr_body
        cmpi.w  #280,d0
        blt.s   .cr_r
        eori.b  #1,ed_show_map
        st.b    ed_dirty
.cr_r:  rts
.cr_body:
        tst.b   ed_show_map
        bne.w   ed_click_minimap
        moveq   #0,d5
        move.b  ed_mode(pc),d5
        beq.s   .cr_road
        cmpi.b  #MODE_HILL,d5
        beq.w   .cr_hill
        cmpi.b  #MODE_PROP,d5
        beq.w   .cr_prop
        bra.w   .cr_look

.cr_road:
        cmpi.w  #84,d1
        bge.s   .cr_chev
        subi.w  #182,d0
        bmi.s   .cr_r
        ext.l   d0
        divu.w  #34,d0
        cmpi.w  #3,d0
        bhi.s   .cr_r
        subi.w  #27,d1
        bmi.s   .cr_r
        ext.l   d1
        divu.w  #14,d1
        cmpi.w  #3,d1
        bhi.s   .cr_r
        lsl.w   #2,d1
        add.w   d0,d1                   ; 0..15
        cmpi.w  #1,d1
        bne.s   .cr_road_set
        bsr.w   ed_push_undo
        move.b  ed_cur_seg(pc),d0
        bsr.w   ed_seg_ptr
        move.b  #$ff,(a0)
        andi.b  #$f0,1(a0)
        clr.b   ed_brush_crv
        clr.b   ed_brush_csgn
        st.b    ed_dirty
        rts
.cr_road_set:
        move.b  d1,d0
        lsr.b   #1,d0
        move.b  d0,ed_brush_crv
        andi.b  #1,d1
        move.b  d1,ed_brush_csgn
        ; Immediately apply to active segment too for tactile response!
        bsr.w   ed_push_undo
        bsr.w   ed_apply_road_brush
        st.b    ed_dirty
        rts
.cr_chev:
        subi.w  #182,d0
        bmi.w   .cr_r
        ext.l   d0
        divu.w  #34,d0
        cmpi.w  #3,d0
        bhi.w   .cr_r
        lea     chev_vals(pc),a0
        move.b  (a0,d0.w),ed_brush_chev
        bsr.w   ed_push_undo
        bsr.w   ed_apply_road_brush
        st.b    ed_dirty
        rts

.cr_hill:
        cmpi.w  #84,d1
        bge.w   .cr_hfix
        subi.w  #182,d0
        bmi.w   .cr_r
        ext.l   d0
        divu.w  #34,d0
        cmpi.w  #3,d0
        bhi.w   .cr_r
        subi.w  #27,d1
        bmi.w   .cr_r
        ext.l   d1
        divu.w  #14,d1
        cmpi.w  #3,d1
        bhi.w   .cr_r
        lsl.w   #2,d1
        add.w   d0,d1
        cmpi.w  #1,d1
        bne.s   .cr_hill_set
        bsr.w   ed_push_undo
        move.b  ed_cur_seg(pc),d0
        bsr.w   ed_seg_ptr
        andi.b  #$0f,1(a0)
        clr.b   ed_brush_hill
        clr.b   ed_brush_hsgn
        st.b    ed_dirty
        rts
.cr_hill_set:
        move.b  d1,d0
        lsr.b   #1,d0
        move.b  d0,ed_brush_hill
        andi.b  #1,d1
        move.b  d1,ed_brush_hsgn
        bsr.w   ed_push_undo
        bsr.w   ed_apply_hill_brush
        st.b    ed_dirty
        rts
.cr_hfix:
        cmpi.w  #258,d0
        blt.w   .cr_r
        bra.w   ed_fix_h7

.cr_prop:
        cmpi.w  #60,d1
        bge.s   .cr_pat
        subi.w  #182,d0
        bmi.w   .cr_r
        ext.l   d0
        divu.w  #34,d0
        cmpi.w  #3,d0
        bhi.w   .cr_r
        move.b  d0,ed_cur_slot
        move.b  #MOD_SPR,ed_modal
        st.b    ed_dirty
        rts
.cr_pat:
        cmpi.w  #94,d1
        bge.w   .cr_r
        subi.w  #182,d0
        bmi.w   .cr_r
        ext.l   d0
        divu.w  #34,d0
        cmpi.w  #3,d0
        bhi.w   .cr_r
        subi.w  #63,d1
        bmi.w   .cr_r
        lsr.w   #4,d1
        cmpi.w  #1,d1
        bhi.w   .cr_r
        lsl.w   #2,d1
        add.w   d0,d1
        move.b  d1,ed_brush_pat
        bsr.w   ed_push_undo
        move.b  ed_cur_seg(pc),d0
        bsr.w   ed_pat_ptr
        move.b  ed_brush_pat(pc),(a0)
        st.b    ed_dirty
        rts

.cr_look:
        cmpi.w  #54,d1
        bge.s   .cl_sky
        move.b  #MOD_BG,ed_modal
        st.b    ed_dirty
        rts
.cl_sky:
        cmpi.w  #70,d1
        bge.s   .cl_pal
        bsr.w   ed_cur_theme_ptr
        cmpi.w  #248,d0
        bge.s   .cl_sn
        bsr.w   ed_push_undo
        bsr.w   ed_cur_theme_ptr
        subq.w  #1,2(a0)
        bpl.s   .cl_sd
        move.w  #MAX_SKY_ID,2(a0)
.cl_sd: st.b    ed_dirty
        rts
.cl_sn: bsr.w   ed_push_undo
        bsr.w   ed_cur_theme_ptr
        addq.w  #1,2(a0)
        cmpi.w  #MAX_SKY_ID,2(a0)
        ble.s   .cl_sd
        clr.w   2(a0)
        st.b    ed_dirty
        rts
.cl_pal:
        cmpi.w  #86,d1
        bge.s   .cl_btns
        move.b  #MOD_PAL,ed_modal
        st.b    ed_dirty
        rts
.cl_btns:
        cmpi.w  #248,d0
        bge.s   .cl_all
        ; Copy previous stage look
        tst.b   ed_cur_stg
        beq.w   .cr_r
        bsr.w   ed_push_undo
        bsr.w   ed_cur_theme_ptr
        movea.l a0,a1
        lea     -14(a1),a0
        moveq   #13,d0
.cp_th: move.b  (a0)+,(a1)+
        dbra    d0,.cp_th
        lea     msg_look_cp(pc),a0
        bsr.w   ed_set_toast
        rts
.cl_all:
        ; Apply current stage look to ALL stages in course
        bsr.w   ed_push_undo
        bsr.w   ed_cur_theme_ptr
        movea.l a0,a2
        bsr.w   ed_cur_crs_ptr
        adda.w  #C_THEMES,a0
        moveq   #SHC_MAX_STG-1,d2
.ca_l:  movea.l a2,a1
        moveq   #13,d0
.ca_c:  move.b  (a1)+,(a0)+
        dbra    d0,.ca_c
        dbra    d2,.ca_l
        lea     msg_look_all(pc),a0
        bsr.w   ed_set_toast
        rts

; Click on 2D minimap jumps to closest plotted segment!
ed_click_minimap:
        move.w  ed_map_nseg(pc),d7
        beq.s   .cm_r
        lea     ed_map_sx,a0
        lea     ed_map_sy,a1
        move.l  #$7fffffff,d6           ; best dist2
        moveq   #0,d5                   ; best idx
        moveq   #0,d4                   ; i
.cm_l:  move.w  (a0)+,d2
        sub.w   d0,d2
        bpl.s   .dxp
        neg.w   d2
.dxp:   move.w  (a1)+,d3
        sub.w   d1,d3
        bpl.s   .dyp
        neg.w   d3
.dyp:   add.w   d3,d2                   ; Manhattan dist
        cmp.w   d6,d2
        bge.s   .cm_n
        move.w  d2,d6
        move.w  d4,d5
.cm_n:  addq.w  #1,d4
        cmp.w   d7,d4
        blt.s   .cm_l
        ; Convert global seg d5 -> stage + seg
        move.w  d5,d0
        lsr.w   #3,d0
        move.b  d0,ed_cur_stg
        andi.b  #7,d5
        move.b  d5,ed_cur_seg
        st.b    ed_dirty
.cm_r:  rts

; Timeline segment clicks & drag paint
ed_lclick_timeline:
        bsr.w   ed_xy_to_seg
        bmi.s   .lt_r
        move.b  d0,ed_cur_seg
        bsr.w   ed_push_undo
        st.b    ed_paint_drag
        bsr.w   ed_paint_cur_mode
        st.b    ed_dirty
.lt_r:  rts

ed_paint_timeline_seg:
        bsr.w   ed_xy_to_seg
        bmi.s   .pt_r
        cmp.b   ed_cur_seg(pc),d0
        beq.s   .pt_r
        move.b  d0,ed_cur_seg
        bsr.w   ed_paint_cur_mode
        st.b    ed_dirty
.pt_r:  rts

ed_rclick_timeline:
        bsr.w   ed_xy_to_seg
        bmi.s   .rt_r
        move.b  d0,ed_cur_seg
        bsr.w   ed_push_undo
        move.b  ed_mode(pc),d1
        cmpi.b  #MODE_ROAD,d1
        bne.s   .rt_h
        move.b  ed_cur_seg(pc),d0
        bsr.w   ed_seg_ptr
        move.b  #$ff,(a0)
        andi.b  #$f0,1(a0)
        st.b    ed_dirty
        rts
.rt_h:  cmpi.b  #MODE_HILL,d1
        bne.s   .rt_p
        move.b  ed_cur_seg(pc),d0
        bsr.w   ed_seg_ptr
        andi.b  #$0f,1(a0)
        st.b    ed_dirty
        rts
.rt_p:  cmpi.b  #MODE_PROP,d1
        bne.s   .rt_r
        move.b  ed_cur_seg(pc),d0
        bsr.w   ed_pat_ptr
        clr.b   (a0)
        st.b    ed_dirty
.rt_r:  rts

ed_click_elev_jump:
        bsr.w   ed_xy_to_seg
        bmi.s   .ej_r
        move.b  d0,ed_cur_seg
        st.b    ed_dirty
.ej_r:  rts

ed_xy_to_seg:
        subq.w  #4,d0
        bmi.s   .xs_b
        ext.l   d0
        divu.w  #39,d0
        cmpi.w  #7,d0
        bhi.s   .xs_b
        rts
.xs_b:  moveq   #-1,d0
        rts

ed_paint_cur_mode:
        move.b  ed_mode(pc),d0
        cmpi.b  #MODE_ROAD,d0
        beq.s   ed_apply_road_brush
        cmpi.b  #MODE_HILL,d0
        beq.s   ed_apply_hill_brush
        cmpi.b  #MODE_PROP,d0
        bne.s   .pcm_r
        move.b  ed_cur_seg(pc),d0
        bsr.w   ed_pat_ptr
        move.b  ed_brush_pat(pc),(a0)
.pcm_r: rts

ed_apply_road_brush:
        move.b  ed_cur_seg(pc),d0
        bsr.w   ed_seg_ptr
        move.b  ed_brush_crv(pc),d1
        move.b  ed_brush_csgn(pc),d2
        move.b  1(a0),d3
        andi.b  #$f0,d3                 ; keep hill bits
        lsl.b   #1,d1
        or.b    d2,d1
        or.b    d1,d3
        move.b  d3,1(a0)
        ; Chevron: $fe = AUTO, else explicit ($ff/$00/$20)
        move.b  ed_brush_chev(pc),d0
        cmpi.b  #$fe,d0
        bne.s   .arb_ex
        move.b  ed_brush_crv(pc),d1
        move.b  #$ff,d0
        cmpi.b  #2,d1
        blo.s   .arb_ex
        cmpi.b  #3,d1
        bhi.s   .arb_ex
        moveq   #0,d0
        tst.b   ed_brush_csgn
        beq.s   .arb_ex
        moveq   #$20,d0
.arb_ex:
        move.b  d0,(a0)
        rts

ed_apply_hill_brush:
        move.b  ed_cur_seg(pc),d0
        bsr.w   ed_seg_ptr
        move.b  1(a0),d3
        andi.b  #$0f,d3                 ; keep curve bits
        move.b  ed_brush_hill(pc),d1
        lsl.b   #5,d1
        move.b  ed_brush_hsgn(pc),d2
        lsl.b   #4,d2
        or.b    d2,d1
        or.b    d1,d3
        move.b  d3,1(a0)
        rts

; ---------------------------------------------------------------------------
; Stage Navigation & Copy/Paste/Insert/Delete/Move/Procedural Gen
; ---------------------------------------------------------------------------
ed_prev_stage:
        tst.b   ed_cur_stg
        beq.s   .ps_r
        subq.b  #1,ed_cur_stg
        st.b    ed_dirty
.ps_r:  rts

ed_next_stage:
        bsr.w   ed_cur_crs_ptr
        move.b  C_NSTG(a0),d0
        subq.b  #1,d0
        cmp.b   ed_cur_stg(pc),d0
        bls.s   .ns_r
        addq.b  #1,ed_cur_stg
        st.b    ed_dirty
.ns_r:  rts

ed_copy_stage:
        bsr.w   ed_cur_theme_ptr
        lea     ed_clip_theme,a1
        moveq   #13,d0
.ct:    move.b  (a0)+,(a1)+
        dbra    d0,.ct
        bsr.w   ed_cur_slots_ptr
        move.l  (a0),ed_clip_slots
        moveq   #0,d0
        bsr.w   ed_seg_ptr
        lea     ed_clip_segs,a1
        moveq   #15,d0
.cs:    move.b  (a0)+,(a1)+
        dbra    d0,.cs
        moveq   #0,d0
        bsr.w   ed_pat_ptr
        lea     ed_clip_pats,a1
        move.l  (a0),(a1)+
        move.l  4(a0),(a1)+
        move.w  #1,ed_clip_valid
        lea     msg_stg_cp(pc),a0
        bra.w   ed_set_toast

ed_paste_stage:
        tst.w   ed_clip_valid
        beq.s   .ps_n
        bsr.w   ed_push_undo
        bsr.w   ed_cur_theme_ptr
        lea     ed_clip_theme,a1
        moveq   #13,d0
.pt:    move.b  (a1)+,(a0)+
        dbra    d0,.pt
        bsr.w   ed_cur_slots_ptr
        move.l  ed_clip_slots,(a0)
        moveq   #0,d0
        bsr.w   ed_seg_ptr
        lea     ed_clip_segs,a1
        moveq   #15,d0
.ps:    move.b  (a1)+,(a0)+
        dbra    d0,.ps
        moveq   #0,d0
        bsr.w   ed_pat_ptr
        lea     ed_clip_pats,a1
        move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
        lea     msg_stg_ps(pc),a0
        bra.w   ed_set_toast
.ps_n:  rts

; Procedural arcade stage generator (balanced curves, hills & scenery!)
ed_gen_stage:
        bsr.w   ed_push_undo
        ; Seed LFSR from ed_mx ^ ed_cur_stg ^ $1357
        move.w  ed_rng(pc),d6
        bne.s   .rg_ok
        move.w  #$ace1,d6
.rg_ok: moveq   #0,d7
.rg_l:  ; Advance 16-bit LFSR
        lsr.w   #1,d6
        bcc.s   .rf
        eori.w  #$b400,d6
.rf:    move.b  d7,d0
        bsr.w   ed_seg_ptr
        ; Keep seg 0 and seg 7 gentle/straight for clean checkpoint flow!
        tst.w   d7
        beq.s   .rg_str
        cmpi.w  #7,d7
        beq.s   .rg_str
        move.w  d6,d1
        andi.w  #7,d1                   ; crv 0..7
        move.w  d6,d2
        lsr.w   #3,d2
        andi.w  #1,d2                   ; csgn 0..1
        move.w  d6,d3
        lsr.w   #4,d3
        andi.w  #7,d3
        cmpi.w  #7,d3                   ; avoid unbalanced H7
        bne.s   .rh_ok
        moveq   #2,d3
.rh_ok: move.w  d6,d4
        lsr.w   #7,d4
        andi.w  #1,d4                   ; hsgn
        lsl.b   #5,d3
        lsl.b   #4,d4
        lsl.b   #1,d1
        or.b    d2,d1
        or.b    d4,d3
        or.b    d1,d3
        move.b  d3,1(a0)
        ; Auto chevron for tight turns
        move.b  #$ff,(a0)
        move.b  d3,d1
        lsr.b   #1,d1
        andi.b  #7,d1
        cmpi.b  #2,d1
        blo.s   .rg_pat
        cmpi.b  #3,d1
        bhi.s   .rg_pat
        move.b  #$00,(a0)
        btst    #0,d3
        beq.s   .rg_pat
        move.b  #$20,(a0)
        bra.s   .rg_pat
.rg_str:
        move.b  #$ff,(a0)
        clr.b   1(a0)
.rg_pat:
        move.b  d7,d0
        bsr.w   ed_pat_ptr
        move.w  d6,d0
        lsr.w   #8,d0
        andi.b  #7,d0
        move.b  d0,(a0)
        addq.w  #1,d7
        cmpi.w  #8,d7
        blt.w   .rg_l
        move.w  d6,ed_rng
        lea     msg_gen_ok(pc),a0
        bra.w   ed_set_toast

; ---------------------------------------------------------------------------
; 6 Modal Click Handlers
; ---------------------------------------------------------------------------
ed_click_mod_spr:
        cmpi.w  #10,d0
        blt.s   .cs_x
        cmpi.w  #310,d0
        bhi.s   .cs_x
        cmpi.w  #8,d1
        blt.s   .cs_x
        cmpi.w  #180,d1
        bhi.s   .cs_x
        cmpi.w  #156,d1
        bge.s   .cs_btns
        subi.w  #18,d0
        bmi.s   .cs_r
        ext.l   d0
        divu.w  #57,d0
        cmpi.w  #4,d0
        bhi.s   .cs_r
        subi.w  #24,d1
        bmi.s   .cs_r
        ext.l   d1
        divu.w  #44,d1
        cmpi.w  #2,d1
        bhi.s   .cs_r
        mulu.w  #5,d1
        add.w   d0,d1
        moveq   #0,d2
        move.b  ed_spr_page(pc),d2
        mulu.w  #15,d2
        add.w   d1,d2
        cmpi.w  #NUM_SPR_VALID,d2
        bge.s   .cs_r
        bsr.w   ed_push_undo
        lea     valid_spr_ids(pc),a0
        move.b  (a0,d2.w),d3
        bsr.w   ed_cur_slots_ptr
        moveq   #0,d0
        move.b  ed_cur_slot(pc),d0
        move.b  d3,(a0,d0.w)
.cs_x:  clr.b   ed_modal
        st.b    ed_dirty
.cs_r:  rts
.cs_btns:
        cmpi.w  #82,d0
        bge.s   .cs_b2
        subq.b  #1,ed_spr_page
        bpl.s   .cs_pgok
        move.b  #SPR_MAX_PAGE,ed_spr_page
.cs_pgok:
        st.b    ed_dirty
        rts
.cs_b2: cmpi.w  #150,d0
        bge.s   .cs_x
        addq.b  #1,ed_spr_page
        cmpi.b  #SPR_MAX_PAGE,ed_spr_page
        bls.s   .cs_pgok
        clr.b   ed_spr_page
        st.b    ed_dirty
        rts

ed_click_mod_bg:
        cmpi.w  #10,d0
        blt.s   .cb_x
        cmpi.w  #310,d0
        bhi.s   .cb_x
        cmpi.w  #8,d1
        blt.s   .cb_x
        cmpi.w  #180,d1
        bhi.s   .cb_x
        ifd     ARCADE_2MB
        cmpi.w  #156,d1
        bge.s   .cb_btns
        subi.w  #16,d0
        bmi.s   .cb_r
        ext.l   d0
        divu.w  #96,d0
        cmpi.w  #2,d0
        bhi.s   .cb_r
        subi.w  #24,d1
        bmi.s   .cb_r
        ext.l   d1
        divu.w  #44,d1
        cmpi.w  #2,d1
        bhi.s   .cb_r
        mulu.w  #3,d1
        add.w   d0,d1
        moveq   #0,d2
        move.b  ed_bg_page(pc),d2
        mulu.w  #9,d2
        add.w   d2,d1
        cmpi.w  #NUM_BG,d1
        bge.s   .cb_r
        bsr.w   ed_push_undo
        bsr.w   ed_cur_theme_ptr
        move.w  d1,(a0)
.cb_x:  clr.b   ed_modal
        st.b    ed_dirty
.cb_r:  rts
.cb_btns:
        cmpi.w  #150,d0
        bge.s   .cb_x
        eori.b  #1,ed_bg_page
        st.b    ed_dirty
        rts
        else
        subi.w  #16,d0
        bmi.s   .cb_r
        ext.l   d0
        divu.w  #96,d0
        cmpi.w  #2,d0
        bhi.s   .cb_r
        subi.w  #26,d1
        bmi.s   .cb_r
        ext.l   d1
        divu.w  #49,d1
        cmpi.w  #2,d1
        bhi.s   .cb_r
        mulu.w  #3,d1
        add.w   d0,d1
        bsr.w   ed_push_undo
        bsr.w   ed_cur_theme_ptr
        move.w  d1,(a0)
.cb_x:  clr.b   ed_modal
        st.b    ed_dirty
.cb_r:  rts
        endc

ed_click_mod_pal:
        cmpi.w  #12,d0
        blt.w   .cp_x
        cmpi.w  #308,d0
        bhi.w   .cp_x
        cmpi.w  #10,d1
        blt.w   .cp_x
        cmpi.w  #178,d1
        bhi.w   .cp_x
        cmpi.w  #158,d1
        bge.w   .cp_x
        cmpi.w  #125,d1
        bge.w   .cp_preset
        ; Slider click: row = (y-28)/19, ch = (x-66)/70, sub = (x-66)%70 (<20 dec, >=40 inc)
        subi.w  #28,d1
        bmi.s   .cp_r
        ext.l   d1
        divu.w  #19,d1
        cmpi.w  #4,d1
        bhi.s   .cp_r
        subi.w  #66,d0
        bmi.s   .cp_r
        ext.l   d0
        divu.w  #70,d0
        cmpi.w  #2,d0
        bhi.s   .cp_r
        move.l  d0,d2
        swap    d2                      ; rem inside 70px block
        moveq   #0,d3                   ; delta = -1 or +1
        cmpi.w  #20,d2
        bge.s   .cp_inc
        moveq   #-1,d3
        bra.s   .cp_adj
.cp_inc:
        cmpi.w  #38,d2
        blt.s   .cp_r
        moveq   #1,d3
.cp_adj:
        bsr.w   ed_push_undo
        bsr.w   ed_cur_theme_ptr
        add.w   d1,d1
        lea     4(a0,d1.w),a1
        move.w  (a1),d4                 ; $0RGB
        moveq   #8,d5
        tst.w   d0
        beq.s   .cs_sh
        moveq   #4,d5
        cmpi.w  #1,d0
        beq.s   .cs_sh
        moveq   #0,d5
.cs_sh: move.w  d4,d6
        lsr.w   d5,d6
        andi.w  #7,d6
        add.w   d3,d6
        bmi.s   .cp_r
        cmpi.w  #7,d6
        bhi.s   .cp_r
        moveq   #7,d7
        lsl.w   d5,d7
        not.w   d7
        and.w   d7,d4
        lsl.w   d5,d6
        or.w    d6,d4
        move.w  d4,(a1)
        st.b    ed_dirty
.cp_r:  rts
.cp_x:  clr.b   ed_modal
        st.b    ed_dirty
        rts
.cp_preset:
        subi.w  #18,d0
        bmi.s   .cp_r
        ext.l   d0
        divu.w  #70,d0
        cmpi.w  #3,d0
        bhi.s   .cp_r
        subi.w  #127,d1
        bmi.s   .cp_r
        lsr.w   #4,d1
        cmpi.w  #1,d1
        bhi.s   .cp_r
        lsl.w   #2,d1
        add.w   d0,d1
        bsr.w   ed_push_undo
        bsr.w   ed_cur_theme_ptr
        movea.l a0,a1
        mulu.w  #14,d1
        lea     biome_presets(pc),a0
        adda.w  d1,a0
        moveq   #13,d0
.pb_c:  move.b  (a0)+,(a1)+
        dbra    d0,.pb_c
        st.b    ed_dirty
        rts

ed_click_mod_crse:
        cmpi.w  #10,d0
        blt.w   .cc_x
        cmpi.w  #310,d0
        bhi.w   .cc_x
        cmpi.w  #8,d1
        blt.w   .cc_x
        cmpi.w  #180,d1
        bhi.w   .cc_x
        cmpi.w  #158,d1
        bge.w   .cc_x
        ; Row 1: course slots C1..C4 / +C / -C (y=26..40)
        cmpi.w  #42,d1
        bge.w   .cc_r2
        cmpi.w  #240,d0
        blt.s   .cc_sel
        cmpi.w  #270,d0
        blt.s   .cc_add
        ; Delete course (if > 1)
        move.b  ed_shc_buf+6,d2
        cmpi.b  #1,d2
        bls.s   .cc_r
        bsr.w   ed_push_undo
        subq.b  #1,ed_shc_buf+6
        bsr.w   ed_clamp_cursor
        st.b    ed_dirty
.cc_r:  rts
.cc_add:
        moveq   #0,d2
        move.b  ed_shc_buf+6,d2
        cmpi.w  #SHC_MAX_CRS,d2
        bge.s   .cc_r
        bsr.w   ed_push_undo
        move.w  d2,d0
        lsl.w   #8,d0
        lsl.w   #2,d0
        lea     ed_shc_buf+SHC_HDR_SZ,a1
        adda.w  d0,a1
        bsr.w   ed_init_blank_course
        addq.b  #1,ed_shc_buf+6
        move.b  d2,ed_cur_crs
        clr.b   ed_cur_stg
        clr.b   ed_cur_seg
        st.b    ed_dirty
        rts
.cc_sel:
        subi.w  #142,d0
        bmi.s   .cc_r
        ext.l   d0
        divu.w  #24,d0
        cmp.b   ed_shc_buf+6,d0
        bcc.s   .cc_r
        move.b  d0,ed_cur_crs
        clr.b   ed_cur_stg
        clr.b   ed_cur_seg
        st.b    ed_dirty
        rts
.cc_r2: ; Name box (y=45..60)
        cmpi.w  #62,d1
        bge.s   .cc_r3
        cmpi.w  #142,d0
        blt.s   .cc_r
        move.b  #1,ed_text_mode
        st.b    ed_dirty
        rts
.cc_r3: ; Stage count [-] [+] (y=65..80)
        cmpi.w  #82,d1
        bge.s   .cc_r4
        bsr.w   ed_cur_crs_ptr
        cmpi.w  #200,d0
        bge.s   .cc_sp
        cmpi.b  #SHC_MIN_STG,C_NSTG(a0)
        bls.w   .cc_r
        bsr.w   ed_push_undo
        bsr.w   ed_cur_crs_ptr
        subq.b  #1,C_NSTG(a0)
        bsr.w   ed_clamp_cursor
        st.b    ed_dirty
        rts
.cc_sp: cmpi.b  #SHC_MAX_STG,C_NSTG(a0)
        bcc.w   .cc_r
        bsr.w   ed_push_undo
        bsr.w   ed_cur_crs_ptr
        addq.b  #1,C_NSTG(a0)
        st.b    ed_dirty
        rts
.cc_r4: ; [+INS] [-DEL] [<MV] [MV>] (y=84..99)
        cmpi.w  #101,d1
        bge.w   .cc_r5
        cmpi.w  #142,d0
        blt.w   .cc_r
        cmpi.w  #180,d0
        blt.s   .cc_sp
        cmpi.w  #220,d0
        blt.s   .cc_sd
        cmpi.w  #260,d0
        blt.s   .cc_ml
        ; Move stage right (swap with next)
        bsr.w   ed_cur_crs_ptr
        move.b  C_NSTG(a0),d2
        subq.b  #1,d2
        cmp.b   ed_cur_stg(pc),d2
        bls.w   .cc_r
        bsr.w   ed_push_undo
        move.b  ed_cur_stg(pc),d0
        move.b  d0,d1
        addq.b  #1,d1
        bsr.w   ed_swap_stages
        addq.b  #1,ed_cur_stg
        st.b    ed_dirty
        rts
.cc_ml: tst.b   ed_cur_stg
        beq.w   .cc_r
        bsr.w   ed_push_undo
        move.b  ed_cur_stg(pc),d0
        move.b  d0,d1
        subq.b  #1,d1
        bsr.w   ed_swap_stages
        subq.b  #1,ed_cur_stg
        st.b    ed_dirty
        rts
.cc_sd: bsr.w   ed_cur_crs_ptr
        cmpi.b  #SHC_MIN_STG,C_NSTG(a0)
        bls.w   .cc_r
        bsr.w   ed_push_undo
        bsr.w   ed_cur_crs_ptr
        subq.b  #1,C_NSTG(a0)
        bsr.w   ed_clamp_cursor
        st.b    ed_dirty
        rts
.cc_r5: ; [GEN RANDOM STAGE] (y=103..117)
        cmpi.w  #120,d1
        bge.s   .cc_r6
        bsr.w   ed_gen_stage
        st.b    ed_dirty
        rts
.cc_r6: ; Crowd toggle (y=122..137)
        cmpi.w  #138,d1
        bge.s   .cc_r7
        bsr.w   ed_push_undo
        bsr.w   ed_cur_crs_ptr
        eori.b  #1,C_CROWD(a0)
        st.b    ed_dirty
        rts
.cc_r7: ; Timers INIT (184..218), BON (262..296)
        bsr.w   ed_cur_crs_ptr
        cmpi.w  #224,d0
        bge.s   .cc_bt
        cmpi.w  #202,d0
        blt.s   .cc_id
        cmpi.b  #99,C_INIT_T(a0)
        bcc.w   .cc_r
        addq.b  #5,C_INIT_T(a0)
        cmpi.b  #99,C_INIT_T(a0)
        bls.s   .cc_td
        move.b  #99,C_INIT_T(a0)
.cc_td: st.b    ed_dirty
        rts
.cc_id: cmpi.b  #20,C_INIT_T(a0)
        bls.w   .cc_r
        subq.b  #5,C_INIT_T(a0)
        st.b    ed_dirty
        rts
.cc_bt: cmpi.w  #280,d0
        blt.s   .cc_bd
        cmpi.b  #60,C_BONUS_T(a0)
        bcc.w   .cc_r
        addq.b  #2,C_BONUS_T(a0)
        st.b    ed_dirty
        rts
.cc_bd: cmpi.b  #10,C_BONUS_T(a0)
        bls.w   .cc_r
        subq.b  #2,C_BONUS_T(a0)
        st.b    ed_dirty
        rts
.cc_x:  clr.b   ed_modal
        clr.b   ed_text_mode
        st.b    ed_dirty
        rts

ed_swap_stages:
        ; d0.b = stg A, d1.b = stg B
        movem.l d0-d5/a0-a3,-(sp)
        andi.w  #31,d0
        andi.w  #31,d1
        bsr.w   ed_cur_crs_ptr
        movea.l a0,a2
        ; Swap themes (14 B)
        move.w  d0,d2
        mulu.w  #14,d2
        move.w  d1,d3
        mulu.w  #14,d3
        lea     C_THEMES(a2),a0
        adda.w  d2,a0
        lea     C_THEMES(a2),a1
        adda.w  d3,a1
        moveq   #13,d4
.st1:   move.b  (a0),d5
        move.b  (a1),(a0)+
        move.b  d5,(a1)+
        dbra    d4,.st1
        ; Swap slots (4 B)
        move.w  d0,d2
        lsl.w   #2,d2
        move.w  d1,d3
        lsl.w   #2,d3
        lea     C_SLOTS(a2),a0
        adda.w  d2,a0
        lea     C_SLOTS(a2),a1
        adda.w  d3,a1
        move.l  (a0),d4
        move.l  (a1),(a0)
        move.l  d4,(a1)
        ; Swap segs (16 B)
        move.w  d0,d2
        lsl.w   #4,d2
        move.w  d1,d3
        lsl.w   #4,d3
        lea     C_SEGS(a2),a0
        adda.w  d2,a0
        lea     C_SEGS(a2),a1
        adda.w  d3,a1
        moveq   #15,d4
.st2:   move.b  (a0),d5
        move.b  (a1),(a0)+
        move.b  d5,(a1)+
        dbra    d4,.st2
        ; Swap pats (8 B)
        move.w  d0,d2
        lsl.w   #3,d2
        move.w  d1,d3
        lsl.w   #3,d3
        lea     C_PATS(a2),a0
        adda.w  d2,a0
        lea     C_PATS(a2),a1
        adda.w  d3,a1
        moveq   #7,d4
.st3:   move.b  (a0),d5
        move.b  (a1),(a0)+
        move.b  d5,(a1)+
        dbra    d4,.st3
        movem.l (sp)+,d0-d5/a0-a3
        rts

ed_click_mod_test:
        cmpi.w  #32,d0
        blt.s   .ct_x
        cmpi.w  #288,d0
        bhi.s   .ct_x
        cmpi.w  #28,d1
        blt.s   .ct_x
        cmpi.w  #162,d1
        bhi.s   .ct_x
        cmpi.w  #74,d1
        bge.s   .ct_f2
        ; [TEST THIS STAGE] -> test_mode = 2
        moveq   #2,d0
        bra.w   ed_launch_test
.ct_f2: cmpi.w  #100,d1
        bge.s   .ct_f3
        ; [TEST FULL COURSE] -> test_mode = 1
        moveq   #1,d0
        bra.w   ed_launch_test
.ct_f3: cmpi.w  #122,d1
        bge.s   .ct_x
        ; Cycle music $ff -> 0 -> 1 -> 2 -> 3 -> $ff
        move.b  ed_test_music(pc),d0
        bmi.s   .tm_0
        addq.b  #1,d0
        cmpi.b  #4,d0
        blt.s   .tm_s
        moveq   #-1,d0
        bra.s   .tm_s
.tm_0:  moveq   #0,d0
.tm_s:  move.b  d0,ed_test_music
        st.b    ed_dirty
        rts
.ct_x:  clr.b   ed_modal
        st.b    ed_dirty
        rts

ed_launch_test:
        ; Save COURSES\_TEST.SHC with test_mode = d0, bookmark, recomputed CRC-32
        lea     ed_shc_buf,a0
        move.b  d0,$18(a0)
        move.b  ed_cur_crs(pc),$19(a0)
        move.b  ed_cur_stg(pc),$1a(a0)
        move.b  ed_cur_seg(pc),$1b(a0)
        move.b  ed_test_music(pc),$1c(a0)
        bsr.w   shc_cur_len
        move.l  d0,d4
        lea     ed_shc_buf,a0
        bsr.w   shc_crc32
        move.l  d0,ed_shc_buf+$20
        lea     fn_test_shc(pc),a0
        lea     ed_shc_buf,a1
        move.l  d4,d0
        bsr.w   gemdos_save
        tst.l   d0
        bmi.s   .lt_err
        move.w  #42,ed_exit_code
        rts
.lt_err:
        clr.b   ed_modal
        lea     msg_save_err(pc),a0
        bra.w   ed_set_toast

ed_click_mod_file:
        cmpi.w  #10,d0
        blt.w   .cf_x
        cmpi.w  #310,d0
        bhi.w   .cf_x
        cmpi.w  #8,d1
        blt.w   .cf_x
        cmpi.w  #180,d1
        bhi.w   .cf_x
        ; Row 1: Remix [AFR][ASI][AME][EUR][NEW] (y=26..40)
        cmpi.w  #42,d1
        bge.s   .cf_r2
        cmpi.w  #232,d0
        bge.s   .cf_new
        subi.w  #18,d0
        bmi.s   .cf_r
        ext.l   d0
        divu.w  #54,d0
        cmpi.w  #3,d0
        bhi.s   .cf_r
        bsr.w   ed_load_stock_course
        clr.b   ed_modal
        lea     msg_loaded_st(pc),a0
        bra.w   ed_set_toast
.cf_new:
        bsr.w   ed_init_blank_pack
        clr.b   ed_modal
        lea     msg_new_ok(pc),a0
        bra.w   ed_set_toast
.cf_r2: ; Drive toggle (y=44..58)
        cmpi.w  #60,d1
        bge.s   .cf_r3
        cmpi.w  #118,d0
        bge.s   .cf_da
        clr.b   ed_drive_a
        bsr.w   ed_scan_files
        st.b    ed_dirty
.cf_r:  rts
.cf_da: move.b  #1,ed_drive_a
        bsr.w   ed_scan_files
        st.b    ed_dirty
        rts
.cf_r3: ; File list click (y=62..130)
        cmpi.w  #132,d1
        bge.s   .cf_r4
        subi.w  #64,d1
        bmi.s   .cf_r
        ext.l   d1
        divu.w  #11,d1
        add.w   ed_fl_scr(pc),d1
        cmp.w   ed_fl_cnt(pc),d1
        bge.s   .cf_r
        move.w  d1,ed_fl_sel
        ; Copy selected filename into ed_cur_fname (without .SHC extension)
        lsl.w   #4,d1
        lea     ed_fl_names,a0
        adda.w  d1,a0
        lea     ed_cur_fname,a1
        moveq   #7,d2
.cf_cn: move.b  (a0)+,d3
        beq.s   .cf_cz
        cmpi.b  #'.',d3
        beq.s   .cf_cz
        move.b  d3,(a1)+
        dbra    d2,.cf_cn
.cf_cz: clr.b   (a1)
        st.b    ed_dirty
        rts
.cf_r4: ; Bottom row (y=136..152): [NAME] [LOAD] [SAVE] [CLOSE]
        cmpi.w  #156,d1
        bge.s   .cf_x
        cmpi.w  #138,d0
        blt.s   .cf_nm
        cmpi.w  #192,d0
        blt.s   .cf_ld
        cmpi.w  #246,d0
        blt.s   .cf_sv
.cf_x:  clr.b   ed_modal
        clr.b   ed_text_mode
        st.b    ed_dirty
        rts
.cf_nm: move.b  #2,ed_text_mode
        st.b    ed_dirty
        rts
.cf_ld: bsr.w   ed_do_load_file
        clr.b   ed_modal
        rts
.cf_sv: bsr.w   ed_do_save_file
        clr.b   ed_modal
        rts

; ---- File Scanner / Save / Load (.SHC) ------------------------------------
ed_build_file_path:
        lea     ed_path_buf,a0
        lea     s_pfx_c(pc),a1
        tst.b   ed_drive_a
        beq.s   .bp_cp
        lea     s_pfx_a(pc),a1
.bp_cp: move.b  (a1)+,(a0)+
        bne.s   .bp_cp
        subq.l  #1,a0
        lea     ed_cur_fname,a1
        moveq   #7,d0
.bp_n:  move.b  (a1)+,d1
        beq.s   .bp_ext
        cmpi.b  #'.',d1
        beq.s   .bp_ext
        move.b  d1,(a0)+
        dbra    d0,.bp_n
.bp_ext:
        move.b  #'.',(a0)+
        move.b  #'S',(a0)+
        move.b  #'H',(a0)+
        move.b  #'C',(a0)+
        clr.b   (a0)
        rts

ed_scan_files:
        movem.l d0-d4/a0-a2,-(sp)
        clr.w   ed_fl_cnt
        clr.w   ed_fl_sel
        clr.w   ed_fl_scr
        pea     ed_dta
        move.w  #$1a,-(sp)
        trap    #1
        addq.l  #6,sp
        lea     s_glob_c(pc),a0
        tst.b   ed_drive_a
        beq.s   .sf_g
        lea     s_glob_a(pc),a0
.sf_g:  clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$4e,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bne.s   .sf_d
.sf_l:  cmpi.w  #MAX_FILES,ed_fl_cnt
        bge.s   .sf_d
        lea     ed_dta+30,a0
        cmpi.b  #'_',(a0)               ; hide _TEST.SHC
        beq.s   .sf_nx
        move.w  ed_fl_cnt(pc),d0
        lsl.w   #4,d0
        lea     ed_fl_names,a1
        adda.w  d0,a1
        moveq   #12,d1
.sf_c:  move.b  (a0)+,(a1)+
        dbeq    d1,.sf_c
        clr.b   (a1)
        addq.w  #1,ed_fl_cnt
.sf_nx: move.w  #$4f,-(sp)
        trap    #1
        addq.l  #2,sp
        tst.l   d0
        beq.s   .sf_l
.sf_d:  movem.l (sp)+,d0-d4/a0-a2
        rts

ed_do_save_file:
        tst.b   ed_cur_fname
        bne.s   .sv_go
        lea     str_fn_new(pc),a0
        bsr.w   ed_set_fname
.sv_go: bsr.w   ed_build_file_path
        clr.b   ed_shc_buf+$18          ; clear test_mode for clean saved file
        ifd     ARCADE_2MB
        ori.b   #2,ed_shc_buf+7         ; mark FLAG_ARCADE_2MB
        endc
        bsr.w   shc_cur_len
        move.l  d0,d4
        lea     ed_shc_buf,a0
        bsr.w   shc_crc32
        move.l  d0,ed_shc_buf+$20
        lea     ed_path_buf,a0
        lea     ed_shc_buf,a1
        move.l  d4,d0
        bsr.w   gemdos_save
        tst.l   d0
        bmi.s   .sv_e
        lea     msg_saved(pc),a0
        bra.w   ed_set_toast
.sv_e:  lea     msg_save_err(pc),a0
        bra.w   ed_set_toast

ed_do_load_file:
        bsr.w   ed_build_file_path
        lea     ed_path_buf,a0
        lea     ed_tmp_load_buf,a1
        move.l  #SHC_MAX_SZ,d0
        bsr.w   gemdos_load
        tst.l   d0
        ble.s   .ld_e
        move.l  d0,d4
        lea     ed_tmp_load_buf,a0
        bsr.w   shc_validate
        tst.l   d0
        bne.s   .ld_e
        ; Copy validated pack into ed_shc_buf
        lea     ed_tmp_load_buf,a0
        lea     ed_shc_buf,a1
        move.w  #SHC_MAX_SZ/4-1,d0
.ld_c:  move.l  (a0)+,(a1)+
        dbra    d0,.ld_c
        clr.b   ed_cur_crs
        clr.b   ed_cur_stg
        clr.b   ed_cur_seg
        clr.w   ed_undo_cnt
        lea     msg_loaded(pc),a0
        bra.w   ed_set_toast
.ld_e:  lea     msg_load_err(pc),a0
        bra.w   ed_set_toast

; ---------------------------------------------------------------------------
; Read-Only Data Tables & 5x7 Font
; ---------------------------------------------------------------------------
        section data
fn_dir:         dc.b    "FILES\SHOGRAFX.DIR",0
fn_parent:      dc.b    "..",0
fn_gam:         dc.b    "FILES\HANGON.GAM",0
fn_dat:         dc.b    "FILES\SHOGRAFX.DAT",0
        ifd     ARCADE_2MB
fn_ext_lo:      dc.b    "FILES\SHOEXTLO.DAT",0
fn_ext_hi:      dc.b    "FILES\SHOEXTHI.DAT",0
fn_arcade:      dc.b    "COURSES\ARCADE.SHC",0
str_fn_arc:     dc.b    "ARCADE",0
        endc
fn_courses:     dc.b    "COURSES",0
fn_test_shc:    dc.b    "COURSES\_TEST.SHC",0
fn_worldtr:     dc.b    "COURSES\WORLDTR.SHC",0
fn_runme:       dc.b    "RUNME.TOS",0
ed_empty_cmd:   dc.b    0,0
ed_empty_env:   dc.b    0,0
s_pfx_c:        dc.b    "COURSES\",0
s_pfx_a:        dc.b    "A:\",0
s_glob_c:       dc.b    "COURSES\*.SHC",0
s_glob_a:       dc.b    "A:\*.SHC",0

msg_mem:        dc.b    13,10,"EDITOR.TOS: out of memory",13,10,0
msg_files:      dc.b    13,10,"EDITOR.TOS: missing FILES\*",13,10,0
msg_resumed:    dc.b    "RESUMED FROM TEST DRIVE",0
msg_undone:     dc.b    "UNDONE",0
msg_h7_fix:     dc.b    "H7 CLIMB BALANCED",0
msg_look_cp:    dc.b    "COPIED PREV STAGE LOOK",0
msg_look_all:   dc.b    "APPLIED LOOK TO COURSE",0
msg_stg_cp:     dc.b    "STAGE COPIED",0
msg_stg_ps:     dc.b    "STAGE PASTED",0
msg_gen_ok:     dc.b    "STAGE GENERATED",0
msg_saved:      dc.b    "SAVED .SHC PACK!",0
msg_save_err:   dc.b    "ERROR SAVING FILE",0
msg_loaded:     dc.b    "LOADED .SHC PACK!",0
msg_load_err:   dc.b    "INVALID / MISSING .SHC",0
msg_loaded_st:  dc.b    "LOADED STOCK COURSE",0
msg_new_ok:     dc.b    "NEW BLANK PACK CREATED",0

str_fn_wt:      dc.b    "WORLDTR",0
str_fn_new:     dc.b    "MYTRACK",0
str_new_pack:   dc.b    "CUSTOM PACK",0
str_custom_nm:  dc.b    "CUSTOM",0
str_custom_sb:  dc.b    "CUSTOM COURSE",0

s_lt:           dc.b    "<",0
s_gt:           dc.b    ">",0
s_cpy:          dc.b    "CPY",0
s_pst:          dc.b    "PST",0
s_und:          dc.b    "UND",0
s_drv_off:      dc.b    "DRV:OFF",0
s_drv_on:       dc.b    "DRV:ON ",0
s_btn_map:      dc.b    "MAP",0
s_btn_pan:      dc.b    "MOD",0
s_rp_map:       dc.b    "2D TRACK MAP",0
s_h7_fix:       dc.b    "FIX H7",0
s_prop_hint:    dc.b    "CLICK S1-S4 TO PICK",0
s_chg:          dc.b    "[PICK]",0
s_sky_lbl:      dc.b    "SKY",0
s_pal_btn:      dc.b    "EDIT RGB",0
s_cpy_prev:     dc.b    "CPY PREV",0
s_all_stg:      dc.b    "ALL STG",0
s_mspr_hdr:     dc.b    "PICK ROADSIDE SPRITE (REAL ART)",0
s_mbg_hdr:      dc.b    "PICK HORIZON (REAL ART)",0
s_mpal_hdr:     dc.b    "STAGE RGB COLORS & BIOME PRESETS",0
s_mcrse_hdr:    dc.b    "COURSE MANAGER & FULL MAP",0
s_mtest_hdr:    dc.b    "TEST DRIVE",0
s_mfile_hdr:    dc.b    "FILE / REMIX ORIGINAL (.SHC)",0
s_prev:         dc.b    "PREV",0
s_next:         dc.b    "NEXT",0
s_close:        dc.b    "CLOSE",0
s_minus:        dc.b    "-",0
s_plus:         dc.b    "+",0
s_add_c:        dc.b    "+C",0
s_del_c:        dc.b    "-C",0
s_ins:          dc.b    "+INS",0
s_del:          dc.b    "-DEL",0
s_mv_l:         dc.b    "<MV",0
s_mv_r:         dc.b    "MV>",0
s_gen_stg:      dc.b    "GEN RANDOM STAGE",0
s_crd_afr:      dc.b    "CROWD: AFRICA",0
s_crd_amr:      dc.b    "CROWD: AMERICA",0
s_crse_hint:    dc.b    "CLICK NAME TO EDIT",0
s_t_stage:      dc.b    "TEST THIS STAGE (FAST)",0
s_t_full:       dc.b    "TEST FULL COURSE",0
s_t_mus_off:    dc.b    "MUSIC: OFF",0
s_t_hint:       dc.b    "RACE: [R] RESTART  [ESC] EDITOR",0
s_rx_afr:       dc.b    "AFRICA",0
s_rx_asi:       dc.b    "ASIA",0
s_rx_ame:       dc.b    "AMER.",0
s_rx_eur:       dc.b    "EUROPE",0
s_rx_new:       dc.b    "NEW BLANK",0
s_drv_c:        dc.b    "COURSES\",0
s_drv_a:        dc.b    "A:\ DRIVE",0
s_fl_none:      dc.b    "NO .SHC FILES FOUND",0
s_load:         dc.b    "LOAD",0
s_save:         dc.b    "SAVE",0
s_fl_hint:      dc.b    "CLICK BOX TO TYPE NAME (8 CHARS)",0

rgb_ch_lbl:     dc.b    "RGB",0
chev_vals:      dc.b    $fe,$ff,$00,$20
        even
chev_strs:      dc.w    sc0-chev_strs, sc1-chev_strs, sc2-chev_strs, sc3-chev_strs
sc0:            dc.b    "AUT",0
sc1:            dc.b    "OFF",0
sc2:            dc.b    "CH>",0
sc3:            dc.b    "<CH",0
        even
bar_strs:
        dc.w    sb0-bar_strs, sb1-bar_strs, sb2-bar_strs, sb3-bar_strs
        dc.w    sb4-bar_strs, sb5-bar_strs, sb6-bar_strs, sb7-bar_strs
sb0:    dc.b    "ROAD",0
sb1:    dc.b    "HILL",0
sb2:    dc.b    "PROP",0
sb3:    dc.b    "LOOK",0
sb4:    dc.b    "CRSE",0
sb5:    dc.b    "TEST",0
sb6:    dc.b    "FILE",0
sb7:    dc.b    "EXIT",0
        even
mode_hdrs:
        dc.w    mh0-mode_hdrs, mh1-mode_hdrs, mh2-mode_hdrs, mh3-mode_hdrs
mh0:    dc.b    "ROAD CURVES",0
mh1:    dc.b    "HILLS & H7",0
mh2:    dc.b    "PROPS & PAT",0
mh3:    dc.b    "STAGE LOOK",0
        even
crv_strs:
        dc.w    cr0-crv_strs,cr1-crv_strs,cr2-crv_strs,cr3-crv_strs
        dc.w    cr4-crv_strs,cr5-crv_strs,cr6-crv_strs,cr7-crv_strs
        dc.w    cr8-crv_strs,cr9-crv_strs,cr10-crv_strs,cr11-crv_strs
        dc.w    cr12-crv_strs,cr13-crv_strs,cr14-crv_strs,cr15-crv_strs
cr0:    dc.b    "STR",0
cr1:    dc.b    "CLR",0
cr2:    dc.b    "R1",0
cr3:    dc.b    "L1",0
cr4:    dc.b    "R2",0
cr5:    dc.b    "L2",0
cr6:    dc.b    "R3",0
cr7:    dc.b    "L3",0
cr8:    dc.b    "S1R",0
cr9:    dc.b    "S1L",0
cr10:   dc.b    "S2R",0
cr11:   dc.b    "S2L",0
cr12:   dc.b    "S3R",0
cr13:   dc.b    "S3L",0
cr14:   dc.b    "S4R",0
cr15:   dc.b    "S4L",0
        even
hil_strs:
        dc.w    hl0-hil_strs,hl1-hil_strs,hl2-hil_strs,hl3-hil_strs
        dc.w    hl4-hil_strs,hl5-hil_strs,hl6-hil_strs,hl7-hil_strs
        dc.w    hl8-hil_strs,hl9-hil_strs,hl10-hil_strs,hl11-hil_strs
        dc.w    hl12-hil_strs,hl13-hil_strs,hl14-hil_strs,hl15-hil_strs
hl0:    dc.b    "FLT",0
hl1:    dc.b    "CLR",0
hl2:    dc.b    "C1+",0
hl3:    dc.b    "C1-",0
hl4:    dc.b    "C2+",0
hl5:    dc.b    "C2-",0
hl6:    dc.b    "RL1",0
hl7:    dc.b    "RL2",0
hl8:    dc.b    "RL3",0
hl9:    dc.b    "RL4",0
hl10:   dc.b    "RL5",0
hl11:   dc.b    "RL6",0
hl12:   dc.b    "RL7",0
hl13:   dc.b    "RL8",0
hl14:   dc.b    "CL+",0
hl15:   dc.b    "DN-",0

bg_names:
        dc.b    "AFR2",0,"ASIA",0,"DSRT",0,"HILL",0,"HIL2",0
        dc.b    "MOUN",0,"NY1 ",0,"PARS",0,"SEAS",0
        ifd     ARCADE_2MB
        dc.b    "MTFJ",0,"TOKY",0,"MANH",0,"PYRM",0
        dc.b    "ALPS",0,"MESA",0,"CLDS",0,"NITE",0
        endc
sky_names:
        dc.b    "BLUE ",0,"DEEP ",0,"HAZE ",0,"CRISP",0,"GOLD ",0
        dc.b    "DUSK ",0,"MIST ",0,"FOG  ",0,"STORM",0,"RED  ",0
        ifd     ARCADE_2MB
        dc.b    "NITE ",0,"OSUN ",0,"VDUS ",0,"PSUN ",0
        dc.b    "DAWN ",0,"MFOG ",0,"MINT ",0,"AZUR ",0
        dc.b    "COAS ",0,"LVND ",0,"CRIM ",0,"COBL ",0
        dc.b    "CREM ",0,"LIME ",0
        endc
pal_row_strs:
        dc.b    "GND1 ",0,"GND2 ",0,"RD 1 ",0,"RD 2 ",0,"CURB ",0
biome_names:
        ifd     ARCADE_2MB
        dc.b    "SAVANNA ",0,"MT FUJI ",0,"TOKYO NT",0,"MANHATN ",0
        dc.b    "PYRAMID ",0,"ALPS    ",0,"CANYON  ",0,"V.DUSK  ",0
        else
        dc.b    "SAVANNA ",0,"ALPINE  ",0,"DESERT  ",0,"COASTAL ",0
        dc.b    "CITY    ",0,"SUNSET  ",0,"NIGHT   ",0,"SNOW    ",0
        endc

valid_spr_ids:
        ifd     ARCADE_2MB
        dc.b    0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15
        dc.b    16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
        dc.b    32,33,34,35,36,37,38,39,40,41,42,43,44,45,46
        else
        dc.b    0,1,2,3,4,5,6,8,9,10,11,12,13,14
        dc.b    16,17,18,19,22,23,24,25,27,28,29,30,31
        endc
spr_names:
        ifd     ARCADE_2MB
        dc.b    "CHEV0 ",0,"CHEV1 ",0,"PARIS ",0,"PHONE ",0,"ROCK  ",0
        dc.b    "SHRUB ",0,"BUSH  ",0,"SUSHI ",0,"TRLG  ",0,"AFRTR ",0
        dc.b    "DEDTR ",0,"PALM1 ",0,"PALM2 ",0,"CACT1 ",0,"CACT2 ",0
        dc.b    "RUINS ",0,"BARRL ",0,"BOTTL ",0,"GOLF  ",0,"PRAWN ",0
        dc.b    "STEAK ",0,"NOVA  ",0,"CRASH ",0,"CIBIE ",0,"KEIHN ",0
        dc.b    "RKSN  ",0,"HLAMP ",0,"TACH  ",0,"NGK   ",0,"BRDG  ",0
        dc.b    "ELF   ",0,"BRDL  ",0
        dc.b    "BOOT  ",0,"BIRDL ",0,"CRUSH ",0,"BRDG2 ",0,"RKCHN ",0
        dc.b    "NGK2  ",0,"KEIH2 ",0,"ACACA ",0,"PINE  ",0,"CYPRS ",0
        dc.b    "BONSA ",0,"OAK   ",0,"BCACT ",0,"VLAMP ",0,"LOGS  ",0
        else
        dc.b    "CHEV0 ",0,"CHEV1 ",0,"PARIS ",0,"PHONE ",0,"ROCK  ",0
        dc.b    "SHRUB ",0,"BUSH  ",0,"TRLG  ",0,"AFRTR ",0,"DEDTR ",0
        dc.b    "PALM1 ",0,"PALM2 ",0,"CACT1 ",0,"CACT2 ",0
        dc.b    "BARRL ",0,"BOTTL ",0,"GOLF  ",0,"PRAWN ",0,"CRASH ",0
        dc.b    "CIBIE ",0,"KEIHN ",0,"RKSN  ",0,"TACH  ",0,"NGK   ",0
        dc.b    "BRDG  ",0,"ELF   ",0,"BRDL  ",0
        endc

stock_names:
        dc.w    sn0-stock_names, sn1-stock_names, sn2-stock_names, sn3-stock_names
sn0:    dc.b    "AFRICA",0
sn1:    dc.b    "ASIA",0
sn2:    dc.b    "AMERICA",0
sn3:    dc.b    "EUROPE",0
stock_subs:
        dc.w    ss0-stock_subs, ss1-stock_subs, ss2-stock_subs, ss3-stock_subs
ss0:    dc.b    "BEGINNER COURSE",0
ss1:    dc.b    "JUNIOR COURSE",0
ss2:    dc.b    "SENIOR COURSE",0
ss3:    dc.b    "EXPERT COURSE",0
        even
stock_addrs:
        dc.l    $0159f4, $015cd8, $016078, $0164d0

; 8 Biome Presets (14 B each: bg, sky, g1, g2, r1, r2, cb)
biome_presets:
        ifd     ARCADE_2MB
        dc.w    0,18,$473,$474,$444,$445,$777   ; SAVANNA
        dc.w    9,21,$563,$564,$444,$445,$777   ; MT FUJI
        dc.w    10,10,$001,$002,$113,$114,$665  ; TOKYO NT
        dc.w    11,14,$334,$445,$333,$444,$765  ; MANHATN
        dc.w    12,11,$642,$753,$432,$443,$764  ; PYRAMID
        dc.w    13,22,$565,$676,$444,$445,$777  ; ALPS
        dc.w    14,17,$631,$742,$432,$443,$654  ; CANYON
        dc.w    16,12,$213,$324,$223,$334,$756  ; V.DUSK
        else
        dc.w    0,0,$473,$474,$444,$445,$777  ; SAVANNA
        dc.w    5,6,$663,$664,$444,$445,$777  ; ALPINE
        dc.w    2,5,$553,$554,$442,$443,$555  ; DESERT
        dc.w    8,9,$553,$554,$444,$445,$777  ; COASTAL
        dc.w    6,8,$776,$777,$332,$333,$666  ; CITY
        dc.w    4,4,$652,$663,$332,$443,$765  ; SUNSET
        dc.w    8,5,$334,$445,$222,$333,$666  ; NIGHT
        dc.w    5,1,$677,$777,$334,$445,$600  ; SNOW
        endc

; Colors 4..15 fixed authentic game palette (never clobbered by stage colors!)
fixed_ui_pal:
        dc.w    $600,$050,$550,$777           ; 4=Red 5=Grn 6=Gold 7=Wht
        dc.w    $530,$334,$005,$556           ; 8=Org 9=Slt 10=Navy 11=Slv
        dc.w    $346,$420,$030,$563           ; 12=Cyn 13=Brn 14=DGrn 15=Mint

; Sky zenith display RGB for sky_id
sky_rgb_tbl:
        dc.w    $257,$136,$057,$367,$751,$532,$356,$566,$334,$467
        ifd     ARCADE_2MB
        dc.w    $002,$730,$517,$744,$647,$777,$076,$047,$066,$447,$401,$037,$677,$376
        endc

; Arrow cursor bitmap (10 rows, high bits left)
cur_mask:
        dc.w    $c000,$e000,$f000,$f800,$fc00,$fe00,$f800,$d800,$8c00,$0c00
cur_fill:
        dc.w    $8000,$c000,$e000,$f000,$f800,$f000,$d000,$8800,$0400,$0000

; 256-entry signed sin table (-64..+64)
sin_tbl:
        dc.b    0,2,3,5,6,8,9,11,12,14,16,17,19,20,22,23
        dc.b    24,26,27,29,30,32,33,34,36,37,38,39,41,42,43,44
        dc.b    45,46,47,48,49,50,51,52,53,54,55,56,56,57,58,59
        dc.b    59,60,60,61,61,62,62,62,63,63,63,64,64,64,64,64
        dc.b    64,64,64,64,64,64,63,63,63,62,62,62,61,61,60,60
        dc.b    59,59,58,57,56,56,55,54,53,52,51,50,49,48,47,46
        dc.b    45,44,43,42,41,39,38,37,36,34,33,32,30,29,27,26
        dc.b    24,23,22,20,19,17,16,14,12,11,9,8,6,5,3,2
        dc.b    0,-2,-3,-5,-6,-8,-9,-11,-12,-14,-16,-17,-19,-20,-22,-23
        dc.b    -24,-26,-27,-29,-30,-32,-33,-34,-36,-37,-38,-39,-41,-42,-43,-44
        dc.b    -45,-46,-47,-48,-49,-50,-51,-52,-53,-54,-55,-56,-56,-57,-58,-59
        dc.b    -59,-60,-60,-61,-61,-62,-62,-62,-63,-63,-63,-64,-64,-64,-64,-64
        dc.b    -64,-64,-64,-64,-64,-64,-63,-63,-63,-62,-62,-62,-61,-61,-60,-60
        dc.b    -59,-59,-58,-57,-56,-56,-55,-54,-53,-52,-51,-50,-49,-48,-47,-46
        dc.b    -45,-44,-43,-42,-41,-39,-38,-37,-36,-34,-33,-32,-30,-29,-27,-26
        dc.b    -24,-23,-22,-20,-19,-17,-16,-14,-12,-11,-9,-8,-6,-5,-3,-2

; 5x7 font (ASCII $20..$5f)
ed_font5:
        dc.b $00,$00,$00,$00,$00,$00,$00,$5f,$00,$00,$00,$07,$00,$07,$00,$14,$7f,$14,$7f,$14
        dc.b $24,$2a,$7f,$2a,$12,$23,$13,$08,$64,$62,$36,$49,$55,$22,$50,$00,$05,$03,$00,$00
        dc.b $00,$1c,$22,$41,$00,$00,$41,$22,$1c,$00,$14,$08,$3e,$08,$14,$08,$08,$3e,$08,$08
        dc.b $00,$50,$30,$00,$00,$08,$08,$08,$08,$08,$00,$60,$60,$00,$00,$20,$10,$08,$04,$02
        dc.b $3e,$51,$49,$45,$3e,$00,$42,$7f,$40,$00,$42,$61,$51,$49,$46,$21,$41,$45,$4b,$31
        dc.b $18,$14,$12,$7f,$10,$27,$45,$45,$45,$39,$3c,$4a,$49,$49,$30,$01,$71,$09,$05,$03
        dc.b $36,$49,$49,$49,$36,$06,$49,$49,$29,$1e,$00,$36,$36,$00,$00,$00,$56,$36,$00,$00
        dc.b $08,$14,$22,$41,$00,$14,$14,$14,$14,$14,$00,$41,$22,$14,$08,$02,$01,$51,$09,$06
        dc.b $32,$49,$79,$41,$3e,$7e,$11,$11,$11,$7e,$7f,$49,$49,$49,$36,$3e,$41,$41,$41,$22
        dc.b $7f,$41,$41,$22,$1c,$7f,$49,$49,$49,$41,$7f,$09,$09,$09,$01,$3e,$41,$49,$49,$7a
        dc.b $7f,$08,$08,$08,$7f,$00,$41,$7f,$41,$00,$20,$40,$41,$3f,$01,$7f,$08,$14,$22,$41
        dc.b $7f,$40,$40,$40,$40,$7f,$02,$0c,$02,$7f,$7f,$04,$08,$10,$7f,$3e,$41,$41,$41,$3e
        dc.b $7f,$09,$09,$09,$06,$3e,$41,$51,$21,$5e,$7f,$09,$19,$29,$46,$46,$49,$49,$49,$31
        dc.b $01,$01,$7f,$01,$01,$3f,$40,$40,$40,$3f,$1f,$20,$40,$20,$1f,$3f,$40,$38,$40,$3f
        dc.b $63,$14,$08,$14,$63,$07,$08,$70,$08,$07,$61,$51,$49,$45,$43,$00,$7f,$41,$41,$00
        dc.b $02,$04,$08,$10,$20,$00,$41,$41,$7f,$00,$04,$02,$01,$02,$04,$40,$40,$40,$40,$40
        even

; ---------------------------------------------------------------------------
; BSS (zero-filled by TOS loader — NOT stored on disk!)
; ---------------------------------------------------------------------------
        section bss
ed_vdo:         ds.l    1
ed_phys:        ds.l    1
ed_back_raw:    ds.l    1
ed_back:        ds.l    1
ed_kbdvbase:    ds.l    1
ed_old_mousevec: ds.l   1
ed_cur_addr:    ds.l    1
ed_bg_cursor:   ds.l    1
ed_spr_cursor:  ds.l    1
ed_tmp_vs_off:  ds.l    1
ed_tmp_vs_sz:   ds.l    1
ed_tmp_th_off:  ds.l    1
ed_tmp_th_sz:   ds.l    1
ed_tmp_fb_off:  ds.l    1
ed_tmp_fb_sz:   ds.l    1
ed_map_cx:      ds.l    1
ed_map_cy:      ds.l    1

ed_saved_pal:   ds.w    16
ed_live_pal:    ds.w    16
ed_mx:          ds.w    1
ed_my:          ds.w    1
ed_cur_x:       ds.w    1
ed_cur_y:       ds.w    1
ed_cur_rows:    ds.w    1
ed_exit_code:   ds.w    1
ed_vista_step:  ds.w    1
ed_drv_div:     ds.w    1
ed_undo_cnt:    ds.w    1
ed_undo_head:   ds.w    1
ed_clip_valid:  ds.w    1
ed_msg_timer:   ds.w    1
ed_fl_cnt:      ds.w    1
ed_fl_sel:      ds.w    1
ed_fl_scr:      ds.w    1
ed_rng:         ds.w    1
ed_tmp_w:       ds.w    1
ed_tmp_h:       ds.w    1
ed_tmp_cx:      ds.w    1
ed_tmp_x:       ds.w    1
ed_tmp_y:       ds.w    1
ed_tmp_y0:      ds.w    1
ed_tmp_dx:      ds.w    1
ed_tmp_pan:     ds.w    1
ed_tmp_h0:      ds.w    1
ed_tmp_h1:      ds.w    1
ed_tmp_h2:      ds.w    1
ed_tmp_top_rows: ds.w   1
ed_clip_x0:     ds.w    1
ed_clip_x1:     ds.w    1
ed_clip_y0:     ds.w    1
ed_clip_y1:     ds.w    1
ed_v_crv:       ds.w    1
ed_v_csgn:      ds.w    1
ed_v_hil:       ds.w    1
ed_v_hsgn:      ds.w    1
ed_v_cval:      ds.w    1
ed_v_hory:      ds.w    1
ed_v_rw:        ds.w    1
ed_v_cw:        ds.w    1
ed_v_cx:        ds.w    1
ed_map_x:       ds.w    1
ed_map_y:       ds.w    1
ed_map_w:       ds.w    1
ed_map_h:       ds.w    1
ed_map_nseg:    ds.w    1
ed_map_span:    ds.w    1
ed_map_midx:    ds.w    1
ed_map_midy:    ds.w    1
ed_map_scale:   ds.w    1
ed_map_act_i:   ds.w    1
ed_map_act_s0:  ds.w    1
ed_map_act_s1:  ds.w    1
ed_e2_tmp:      ds.w    1

ed_from_menu:   ds.b    1
ed_mode:        ds.b    1
ed_modal:       ds.b    1
ed_show_map:    ds.b    1
ed_drive_on:    ds.b    1
ed_drive_a:     ds.b    1
ed_dirty:       ds.b    1
ed_dirty_file:  ds.b    1
ed_paint_drag:  ds.b    1
ed_text_mode:   ds.b    1
ed_spr_page:    ds.b    1
ed_bg_page:     ds.b    1
ed_cur_slot:    ds.b    1
ed_cur_crs:     ds.b    1
ed_cur_stg:     ds.b    1
ed_cur_seg:     ds.b    1
ed_brush_crv:   ds.b    1
ed_brush_csgn:  ds.b    1
ed_brush_chev:  ds.b    1
ed_brush_hill:  ds.b    1
ed_brush_hsgn:  ds.b    1
ed_brush_pat:   ds.b    1
ed_test_music:  ds.b    1
ed_mbtn:        ds.b    1
ed_prev_mbtn:   ds.b    1
ed_cur_drawn:   ds.b    1
ed_cur_saved:   ds.b    1
ed_v_chev:      ds.b    1
ed_tmp_chev:    ds.b    1
ed_tmp_pat:     ds.b    1
ed_tmp_slots:   ds.b    4
        even

ed_cur_save:    ds.b    16*10
ed_dir_buf:     ds.b    512
ed_spr_tbl_tmp: ds.l    32
ed_spr_hdr_tmp: ds.w    2
        ifd     ARCADE_2MB
ed_ext_hdr_tmp: ds.b    256
        endc
ed_bg_ptrs:     ds.l    NUM_BG
ed_spr_vista:   ds.l    NUM_SPR_SLOTS
ed_spr_thumb:   ds.l    NUM_SPR_SLOTS
ed_curves:      ds.b    1024
ed_hills:       ds.b    1024
ed_pats:        ds.b    512
ed_stock_buf:   ds.b    4096
ed_shc_buf:     ds.b    SHC_MAX_SZ
ed_tmp_load_buf: ds.b   SHC_MAX_SZ
ed_undo_ring:   ds.b    UNDO_SLOTS*SHC_MAX_SZ
ed_clip_theme:  ds.b    14
ed_clip_slots:  ds.l    1
ed_clip_segs:   ds.b    16
ed_clip_pats:   ds.b    8
ed_map_xs:      ds.w    SHC_MAX_SEGS
ed_map_ys:      ds.w    SHC_MAX_SEGS
ed_map_sx:      ds.w    SHC_MAX_SEGS
ed_map_sy:      ds.w    SHC_MAX_SEGS
ed_dta:         ds.b    44
ed_fl_names:    ds.b    MAX_FILES*16
ed_cur_fname:   ds.b    16
ed_path_buf:    ds.b    64
ed_str_buf:     ds.b    48
ed_msg_buf:     ds.b    48
ed_bg_pool:     ds.b    BG_POOL_SZ
ed_spr_pool:    ds.b    SPR_POOL_SZ
        end
