; ============================================================================
; DMEDIT.PRG — "Dungeon Architect" Standalone Launcher & Editor (Milestone C1)
; Pure 68000 (STfm / STE / MegaSTE / TT030 / Falcon 030, 1 MB+ RAM)
; Build: vasmm68k_mot -Ftos -m68000 -quiet -Ieditor -o build/hd/DMEDIT.PRG editor/dmedit.s
;
; Critical 1 MB RAM layout:
;   First 512 B of TEXT holds pexec_trampoline + saved_bp + private 256 B stack.
;   Launching RUNME.TOS executes Mshrink(0, saved_bp, 768) -> frees ~160 KB
;   back to TOS BEFORE Pexec(0, "RUNME.TOS", "", "").
; ============================================================================

ED_MAX_LVLS     equ     14
ED_MAX_DIM      equ     32
ED_MAX_ENTS     equ     1024            ; ordinary rebuilding compiler
ED_BIG_ENTS     equ     4096            ; CSB packed workspace
CSB_FILE_LEN    equ     29199
ED_ENT_SZ       equ     32
ED_MAX_TXTS     equ     128
ED_TXT_SZ       equ     112
ED_IO_SZ        equ     49152
ED_MAX_DUN_SZ   equ     34000

MODE_LAUNCHER   equ     0
MODE_EDITOR     equ     1
MODE_QUIT       equ     2
MODE_LAUNCH_DM  equ     3
MODE_TITLE      equ     4

; Entity record layout (32 bytes per slot in ed_ents)
ENT_USED        equ     0               ; u8: 0=free, 1=used
ENT_LVL         equ     1               ; u8: 0..13
ENT_X           equ     2               ; u8: 0..31
ENT_Y           equ     3               ; u8: 0..31
ENT_DB          equ     4               ; u8: 0..15
ENT_SIDE        equ     5               ; u8: 0..3
ENT_FLAGS       equ     6               ; u8: bit0=inside chest
ENT_PAD         equ     7               ; u8
ENT_W2          equ     8               ; u16
ENT_W4          equ     10              ; u16
ENT_W6          equ     12              ; u16
ENT_W8          equ     14              ; u16
ENT_W10         equ     16              ; u16
ENT_W12         equ     18              ; u16
ENT_W14         equ     20              ; u16
ENT_RAW_GFX     equ     22              ; u16 ($FFFF = none)
ENT_TXT_IDX     equ     24              ; u16 ($FFFF = none)
ENT_CHEST_ID    equ     26              ; u16 (parent ent idx if bit0 of FLAGS, else $FFFF)
ENT_ORIG_IDX    equ     28              ; u16 (scratch DB rec idx during compile)
ENT_ORIG_OID    equ     30              ; u16 (scratch OID during load)

        section text

; ---- Entry + Mshrink(768) / Pexec Trampoline (MUST stay within first 512 B) ----
start:
        move.l  4(sp),d0                ; basepage pointer
        lea     tramp_bp(pc),a0
        move.l  d0,(a0)
        bra.w   dmedit_main

pexec_trampoline:
        lea     tramp_stack_top(pc),sp
        move.l  #768,-(sp)
        move.l  tramp_bp(pc),-(sp)
        clr.w   -(sp)
        move.w  #$4A,-(sp)              ; Mshrink(0, saved_bp, 768)
        trap    #1
        lea     12(sp),sp

        pea     tramp_env(pc)
        pea     tramp_cmd(pc)
        pea     tramp_prog(pc)
        clr.w   -(sp)                   ; mode 0 = load & go
        move.w  #$4B,-(sp)              ; Pexec
        trap    #1
        lea     16(sp),sp

        clr.w   -(sp)
        trap    #1                      ; Pterm0

tramp_bp:
        dc.l    0
tramp_prog:
        dc.b    "RUNME.TOS",0
tramp_cmd:
        dc.b    0,0
tramp_env:
        dc.b    0,0
        even
tramp_stack:
        ds.b    256
tramp_stack_top:
tramp_guard:
        ifgt    (*-start)-512
        fail    "pexec_trampoline exceeded 512-byte Mshrink(768) budget!"
        endc

; ============================================================================
; Main Startup & Mode Dispatch
; ============================================================================
dmedit_main:
        movea.l tramp_bp(pc),a5
        move.l  12(a5),d0               ; tlen
        add.l   20(a5),d0               ; dlen
        add.l   28(a5),d0               ; blen
        addi.l  #256+4096,d0            ; basepage + stack margin
        movea.l a5,a0
        adda.l  d0,a0
        movea.l a0,sp                   ; own stack inside TPA
        move.l  d0,-(sp)
        move.l  a5,-(sp)
        clr.w   -(sp)
        move.w  #$4A,-(sp)              ; Mshrink own TPA
        trap    #1
        lea     12(sp),sp

        ; Runtime 68020+ check (safe on 68000)
        moveq   #2,d0
        lea     cpu_tbl,a0
        dc.w    $3030,$0200             ; move.w (a0,d0.w*2),d0
        move.b  d0,cpu_is_020

        ; Align 32 KB screen buffer to 256-byte boundary
        move.l  #ed_screen_raw+255,d0
        clr.b   d0
        move.l  d0,ed_screen

        ; Save video state & palette, check _VDO cookie
        move.w  #2,-(sp)                ; Physbase
        trap    #14
        addq.l  #2,sp
        move.l  d0,orig_phys
        move.w  #3,-(sp)                ; Logbase
        trap    #14
        addq.l  #2,sp
        move.l  d0,orig_log
        move.w  #4,-(sp)                ; Getrez
        trap    #14
        addq.l  #2,sp
        move.w  d0,orig_rez

        pea     sup_init_hw(pc)
        move.w  #38,-(sp)               ; Supexec
        trap    #14
        addq.l  #6,sp

        ; Switch to 320x200 ST-Low on our aligned ed_screen
        cmpi.l  #$00030000,vdo_cookie
        bne.s   .set_non_falc
        move.w  #-1,-(sp)
        move.w  #88,-(sp)               ; VsetMode(-1)
        trap    #14
        addq.l  #4,sp
        move.w  d0,orig_vmode
        andi.w  #$0030,d0               ; preserve PAL ($20) & VGA ($10)
        ori.w   #$0082,d0               ; ST-Low compat
        btst    #4,d0
        beq.s   .f_set
        ori.w   #$0100,d0               ; VERTFLAG for VGA 60Hz ST-Low
.f_set:
        move.w  d0,-(sp)
        move.w  #3,-(sp)                ; FALCON_REZ
        move.l  ed_screen,-(sp)
        move.l  ed_screen,-(sp)
        move.w  #5,-(sp)                ; VsetScreen
        trap    #14
        lea     14(sp),sp
        bra.s   .set_pal
.set_non_falc:
        clr.w   -(sp)                   ; ST-Low (0)
        move.l  ed_screen,-(sp)
        move.l  ed_screen,-(sp)
        move.w  #5,-(sp)                ; Setscreen
        trap    #14
        lea     12(sp),sp
.set_pal:
        jsr     pal_prepare_tiles
        pea     ed_palette
        move.w  #6,-(sp)                ; Setpalette
        trap    #14
        addq.l  #6,sp

        ; Initialize mouse at center & hook IKBD mousevec
        move.w  #160,mouse_x
        move.w  #100,mouse_y
        clr.w   mouse_btn
        clr.w   prev_mbtn
        clr.w   cursor_drawn
        move.w  #34,-(sp)               ; Kbdvbase
        trap    #14
        addq.l  #2,sp
        move.l  d0,kbd_base
        pea     sup_hook_mouse(pc)
        move.w  #38,-(sp)               ; Supexec
        trap    #14
        addq.l  #6,sp

        ; Default editor state
        clr.w   app_mode
        clr.b   ed_dirty
        clr.b   import_flag
        move.b  #1,keep_gear
        clr.w   imp_n_ch
        clr.w   imp_n_items
        clr.b   imp_name_buf
        clr.w   lnch_sel
        clr.w   lnch_cnt
        clr.b   ed_has_path
        clr.b   ed_cur_path
        clr.b   launched_from_dm
        clr.b   launched_from_title
        clr.b   start_mode_flag
        clr.w   title_sel

        ; Parse optional command line from Door loop controller ("-C", "-E", or "-M")
        movea.l tramp_bp(pc),a5
        moveq   #0,d0
        move.b  128(a5),d0              ; p_cmdlin length
        cmpi.w  #2,d0
        blt.s   .no_args
        cmpi.b  #'-',129(a5)
        bne.s   .no_args
        move.b  130(a5),d1
        cmpi.b  #'a',d1
        blo.s   .arg_u
        cmpi.b  #'z',d1
        bhi.s   .arg_u
        subi.b  #$20,d1
.arg_u: cmpi.b  #'C',d1
        bne.s   .arg_e
        move.b  #1,launched_from_dm
        move.b  #1,start_mode_flag
        bra.s   .no_args
.arg_e: cmpi.b  #'E',d1
        bne.s   .arg_m
        move.b  #1,launched_from_dm
        move.b  #2,start_mode_flag
        bra.s   .no_args
.arg_m: cmpi.b  #'M',d1
        bne.s   .no_args
        move.b  #1,launched_from_dm
        move.b  #1,launched_from_title
        move.b  #3,start_mode_flag
.no_args:
        bsr     dun_new_template

        ; -M Title Selector boots immediately with ZERO A:\ or HD scan!
        cmpi.b  #3,start_mode_flag
        bne.s   .init_lnch
        move.w  #MODE_TITLE,app_mode
        bra.s   main_loop
.init_lnch:
        ; Initial fast HD-only scan; defer A:\ scan until after first Launcher draw
        bsr     lnch_scan_hd
        move.b  #1,lnch_need_a_scan
        bsr     lnch_apply_start_mode

main_loop:
        move.w  app_mode,d0
        cmpi.w  #MODE_TITLE,d0
        bne.s   .chk_lnch
        bsr     title_menu_run
        bra.s   main_loop
.chk_lnch:
        cmpi.w  #MODE_LAUNCHER,d0
        bne.s   .chk_ed
        bsr     launcher_run
        bra.s   main_loop
.chk_ed:
        cmpi.w  #MODE_EDITOR,d0
        bne.s   .chk_launch
        bsr     editor_run
        bra.s   main_loop
.chk_launch:
        cmpi.w  #MODE_LAUNCH_DM,d0
        bne.s   .do_quit
        bsr     restore_system
        tst.b   launched_from_dm
        beq.s   .cl_standalone
        move.w  #42,-(sp)
        move.w  #$4C,-(sp)              ; Pterm(42) -> return to loop_ctrl (relaunch DM)
        trap    #1
.cl_standalone:
        bra.w   pexec_trampoline
.do_quit:
        bsr     restore_system
        tst.b   title_want_quit
        bne.s   .dq_standalone          ; Esc/Q on Title Selector -> Pterm(0) to Desktop!
        tst.b   launched_from_dm
        beq.s   .dq_standalone
        move.w  #42,-(sp)
        move.w  #$4C,-(sp)              ; Pterm(42) -> Back Door (relaunch DM)
        trap    #1
.dq_standalone:
        clr.w   -(sp)
        trap    #1

; ---- Supervisor hardware init (save palette, read _VDO cookie) ----
sup_init_hw:
        lea     $FFFF8240.w,a0
        lea     orig_pal,a1
        moveq   #15,d0
.sp_lp: move.w  (a0)+,(a1)+
        dbf     d0,.sp_lp
        clr.l   vdo_cookie
        move.l  $5A0.w,d0
        beq.s   .v_done
        movea.l d0,a0
.v_lp:  move.l  (a0)+,d1
        beq.s   .v_done
        move.l  (a0)+,d2
        cmpi.l  #'_VDO',d1
        bne.s   .v_lp
        move.l  d2,vdo_cookie
.v_done:
        ; Save original etv_critic ($404.w)
        move.l  $0404.w,orig_critic
        rts

sup_hook_mouse:
        movea.l kbd_base,a0
        move.l  16(a0),orig_mousevec
        move.l  #ed_mousevec,16(a0)
        rts

sup_unhook_mouse:
        movea.l kbd_base,a0
        move.l  orig_mousevec,16(a0)
        move.l  orig_critic,$0404.w
        rts

; ---- Cleanly restore mouse, palette & screen mode before exit/Pexec ----
restore_system:
        bsr     cursor_restore
        pea     sup_unhook_mouse(pc)
        move.w  #38,-(sp)
        trap    #14
        addq.l  #6,sp

        cmpi.l  #$00030000,vdo_cookie
        bne.s   .r_non_falc
        move.w  orig_vmode,-(sp)
        move.w  #3,-(sp)
        move.l  orig_phys,-(sp)
        move.l  orig_log,-(sp)
        move.w  #5,-(sp)
        trap    #14
        lea     14(sp),sp
        bra.s   .r_pal
.r_non_falc:
        move.w  orig_rez,-(sp)
        move.l  orig_phys,-(sp)
        move.l  orig_log,-(sp)
        move.w  #5,-(sp)
        trap    #14
        lea     12(sp),sp
.r_pal:
        pea     orig_pal
        move.w  #6,-(sp)
        trap    #14
        addq.l  #6,sp
        move.w  #37,-(sp)               ; Vsync
        trap    #14
        addq.l  #2,sp
        rts

; ---- IKBD relative mouse vector handler (a0 -> [hdr, dx.b, dy.b]) ----
ed_mousevec:
        move.b  (a0),d0
        cmpi.b  #$F8,d0
        blo.s   .mv_chain
        cmpi.b  #$FB,d0
        bhi.s   .mv_chain
        andi.w  #3,d0
        move.w  d0,mouse_btn
        move.b  1(a0),d0
        ext.w   d0
        add.w   mouse_x,d0
        bpl.s   .mx_lo
        moveq   #0,d0
.mx_lo: cmpi.w  #319,d0
        ble.s   .mx_hi
        move.w  #319,d0
.mx_hi: move.w  d0,mouse_x
        move.b  2(a0),d0
        ext.w   d0
        add.w   mouse_y,d0
        bpl.s   .my_lo
        moveq   #0,d0
.my_lo: cmpi.w  #199,d0
        ble.s   .my_hi
        move.w  #199,d0
.my_hi: move.w  d0,mouse_y
        rts
.mv_chain:
        move.l  orig_mousevec,-(sp)
        rts

; ---- Safe etv_critic suppressor (prevents TOS dialog on empty A:\) ----
critic_on:
        pea     .sup_on(pc)
        move.w  #38,-(sp)
        trap    #14
        addq.l  #6,sp
        rts
.sup_on:
        move.l  $0404.w,orig_critic
        move.l  #critic_handler,$0404.w
        rts

critic_off:
        pea     .sup_off(pc)
        move.w  #38,-(sp)
        trap    #14
        addq.l  #6,sp
        rts
.sup_off:
        move.l  orig_critic,$0404.w
        rts

critic_handler:
        moveq   #-1,d0                  ; fail immediately without dialog
        rts

; ---- Wait for VBL ----
wait_vbl:
        movem.l d0-d2/a0-a2,-(sp)
        move.w  #37,-(sp)
        trap    #14
        addq.l  #2,sp
        movem.l (sp)+,d0-d2/a0-a2
        rts

; ---- Non-blocking key read -> d0.l (0 if none; high word = scancode, low byte = ascii) ----
poll_key:
        move.w  #11,-(sp)               ; Cconis
        trap    #1
        addq.l  #2,sp
        tst.w   d0
        beq.s   .pk_none
        move.w  #7,-(sp)                ; Crawcin
        trap    #1
        addq.l  #2,sp
        rts
.pk_none:
        moveq   #0,d0
        rts

; ---- Shared string helpers ----
; copy_cstr(a0=src, a1=dst) -> advances a1 to NUL terminator
copy_cstr:
.cc_lp: move.b  (a0)+,d0
        move.b  d0,(a1)+
        bne.s   .cc_lp
        subq.l  #1,a1
        rts

; copy_cstr_max(a0=src, a1=dst, d0.w=max_chars_excl_nul)
copy_cstr_max:
        subq.w  #1,d0
        bmi.s   .cm_end
.cm_lp: move.b  (a0)+,d1
        beq.s   .cm_end
        move.b  d1,(a1)+
        dbf     d0,.cm_lp
.cm_end:
        clr.b   (a1)
        rts

; fmt_u16_2d(d0.w -> 2 ASCII digits at (a1)+)
fmt_u16_2d:
        andi.l  #$FFFF,d0
        divu.w  #10,d0
        addi.b  #'0',d0
        move.b  d0,(a1)+
        swap    d0
        addi.b  #'0',d0
        move.b  d0,(a1)+
        rts

; fmt_u32_dec(d0.l -> ASCII decimal at (a1)+, NUL terminated)
fmt_u32_dec:
        movem.l d1-d3/a0,-(sp)
        lea     fmt_dec_tmp,a0
        moveq   #0,d2
.fd_lp: divu.w  #10,d0
        swap    d0
        addi.b  #'0',d0
        move.b  d0,(a0)+
        clr.w   d0
        swap    d0
        addq.w  #1,d2
        tst.l   d0
        bne.s   .fd_lp
.fd_cp: move.b  -(a0),(a1)+
        subq.w  #1,d2
        bne.s   .fd_cp
        clr.b   (a1)
        movem.l (sp)+,d1-d3/a0
        rts

; Include submodules (each submodule may switch to data/bss)
        include "gfx.s"
        section text
        include "dun_io.s"
        section text
        include "save_imp.s"
        section text
        include "campaign.s"
        section text
        include "launcher.s"
        section text
        include "title_menu.s"
        section text
        include "csb_objects.s"
        section text
        include "ed_tools.s"
        section text
        include "overview.s"
        include "preview.s"
        include "ed_ui.s"
        section text
        include "recent.s"
        section text
        include "palette.s"

; ============================================================================
; Initialized Data
; ============================================================================
        section data
        even
cpu_tbl:
        dc.w    0,0,1,1
db_rec_sizes:
        dc.b    4,6,4,8,16,4,4,4,4,8,4,0,0,0,8,4
        even
        include "../patches/dmmap_assets.inc"
        even
pal_groups: include "objects.inc"

; ============================================================================
; BSS Workspace (~150 KB static — zero heap fragmentation!)
; ============================================================================
        section bss
        even
ed_screen:      ds.l    1
orig_phys:      ds.l    1
orig_log:       ds.l    1
vdo_cookie:     ds.l    1
kbd_base:       ds.l    1
orig_mousevec:  ds.l    1
orig_critic:    ds.l    1
orig_rez:       ds.w    1
orig_vmode:     ds.w    1
orig_pal:       ds.w    16

mouse_x:        ds.w    1
mouse_y:        ds.w    1
mouse_btn:      ds.w    1
prev_mbtn:      ds.w    1
cursor_drawn:   ds.w    1
cursor_x:       ds.w    1
cursor_y:       ds.w    1
cursor_bg:      ds.b    256

app_mode:       ds.w    1
cpu_is_020:     ds.b    1
ed_dirty:       ds.b    1
import_flag:    ds.b    1
keep_gear:      ds.b    1
ed_has_path:    ds.b    1
launched_from_dm: ds.b  1
launched_from_title: ds.b 1
start_mode_flag: ds.b   1
        even
imp_n_ch:       ds.w    1
imp_n_items:    ds.w    1
imp_name_buf:   ds.b    16
fmt_dec_tmp:    ds.b    16

; Dungeon state
ed_seed:        ds.w    1
ed_pad:         ds.w    1
ed_n_lvl:       ds.w    1
ed_start_x:     ds.w    1
ed_start_y:     ds.w    1
ed_start_dir:   ds.w    1
ed_w:           ds.b    ED_MAX_LVLS
ed_h:           ds.b    ED_MAX_LVLS
ed_xoff:        ds.b    ED_MAX_LVLS
ed_yoff:        ds.b    ED_MAX_LVLS
ed_diff:        ds.b    ED_MAX_LVLS
ed_door1:       ds.b    ED_MAX_LVLS
ed_door2:       ds.b    ED_MAX_LVLS
ed_wset:        ds.b    ED_MAX_LVLS
ed_fset:        ds.b    ED_MAX_LVLS
ed_dorn_hi:     ds.b    ED_MAX_LVLS
ed_rflr:        ds.b    ED_MAX_LVLS
ed_rwall:       ds.b    ED_MAX_LVLS
ed_raw_mid:     ds.b    ED_MAX_LVLS*4
        even
ed_cur_path:    ds.b    64
ed_cur_name:    ds.b    16
ed_cur_is_a:    ds.b    1
        even

; Launcher state
lnch_sel:       ds.w    1
lnch_cnt:       ds.w    1
lnch_status:    ds.b    64
lnch_dta:       ds.b    44
lnch_entries:   ds.b    24*20           ; 24 entries x 20 B: type.b(0=orig,1=hd,2=a), pad.b, name[14], pad2[4]
        even

; Editor UI state
eu_lvl:         ds.w    1
eu_cam_x:       ds.w    1
eu_cam_y:       ds.w    1
eu_cur_x:       ds.w    1
eu_cur_y:       ds.w    1
eu_status:      ds.b    64
        even

; Large aligned pools
ed_screen_raw:  ds.b    32256
ed_tiles:       ds.b    ED_MAX_LVLS*1024
ed_ents:        ds.b    ED_BIG_ENTS*ED_ENT_SZ
ed_texts:       ds.b    ED_MAX_TXTS*ED_TXT_SZ
ed_io_buf:      ds.b    ED_IO_SZ
        even

        even
ed_terrain:     ds.w    1
ed_pip_range:   ds.l    ED_MAX_LVLS*1024 ; entity index/count per immutable chain
csb_probe:      ds.b    ED_MAX_DUN_SZ+1
