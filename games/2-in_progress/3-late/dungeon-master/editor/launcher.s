; ============================================================================
; editor/launcher.s — Launcher & Campaign Disk Manager UI (320x200 ST-Low)
; Lists ORIGINAL DUNGEON + FILES\CUSTOM\*.DUN + A:\*.DUN (etv_critic guarded)
; Buttons/Keys: [P] PLAY, [I] IMPORT, [G] GEAR, [E] EDIT, [N] NEW,
;               [C] COPY HD<->A:, [R] RESCAN A:, [Q] QUIT
; ============================================================================

LNCH_MAX_ENT    equ     24
LNCH_ENT_SZ     equ     20

; Entry layout in lnch_entries:
;   +0 u8 type (0=ORIGINAL, 1=HD:, 2=A:)
;   +1 u8 pad
;   +2 char name[14] (e.g. "CRYPT.DUN",0)

; Fast HD-only scan (entry 0 + FILES\CUSTOM\*.DUN) — never touches A:\
lnch_scan_hd:
        movem.l d0-d7/a0-a3,-(sp)
        clr.w   lnch_cnt
        ; Entry 0: ORIGINAL DUNGEON
        lea     lnch_entries,a0
        clr.b   (a0)
        clr.b   1(a0)
        lea     s_orig_name,a1
        exg     a0,a1
        addq.l  #2,a1
        bsr     copy_cstr
        move.w  #1,lnch_cnt

        ; Set DTA
        pea     lnch_dta
        move.w  #$1A,-(sp)              ; Fsetdta
        trap    #1
        addq.l  #6,sp

        ; Scan FILES\CUSTOM\*.DUN (type=1)
        moveq   #1,d7
        lea     s_glob_hd,a0
        bsr     lnch_scan_glob

        ; Clamp selection
        move.w  lnch_sel,d0
        cmp.w   lnch_cnt,d0
        blt.s   .lsh_ok
        clr.w   lnch_sel
.lsh_ok:
        lea     s_lnch_ready,a0
        lea     lnch_status,a1
        bsr     copy_cstr
        movem.l (sp)+,d0-d7/a0-a3
        rts

; Deferred floppy scan (A:\*.DUN, type=2, etv_critic suppressed!)
lnch_scan_a:
        movem.l d0-d7/a0-a3,-(sp)
        ; Set DTA
        pea     lnch_dta
        move.w  #$1A,-(sp)              ; Fsetdta
        trap    #1
        addq.l  #6,sp

        ; Remove any previous type=2 entries before appending fresh A:\ entries
        move.w  lnch_cnt,d1
        moveq   #0,d0
        lea     lnch_entries,a0
.lsa_f: cmp.w   d1,d0
        bge.s   .lsa_fc
        cmpi.b  #2,(a0)
        beq.s   .lsa_fc
        adda.w  #LNCH_ENT_SZ,a0
        addq.w  #1,d0
        bra.s   .lsa_f
.lsa_fc:
        move.w  d0,lnch_cnt

        bsr     critic_on
        moveq   #2,d7
        lea     s_glob_a,a0
        bsr     lnch_scan_glob
        bsr     critic_off

        ; Clamp selection
        move.w  lnch_sel,d0
        cmp.w   lnch_cnt,d0
        blt.s   .lsa_ok
        clr.w   lnch_sel
.lsa_ok:
        lea     s_lnch_ready,a0
        lea     lnch_status,a1
        bsr     copy_cstr
        movem.l (sp)+,d0-d7/a0-a3
        rts

lnch_rescan:
        bsr     lnch_scan_hd
        bsr     lnch_scan_a
        rts

lnch_scan_glob:
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$4E,-(sp)              ; Fsfirst
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bne.s   .sg_end
.sg_lp: move.w  lnch_cnt,d0
        cmpi.w  #LNCH_MAX_ENT,d0
        bge.s   .sg_end
        mulu.w  #LNCH_ENT_SZ,d0
        lea     lnch_entries,a1
        adda.w  d0,a1
        move.b  d7,(a1)
        clr.b   1(a1)
        addq.l  #2,a1
        lea     lnch_dta+30,a0
        moveq   #13,d0
        bsr     copy_cstr_max
        addq.w  #1,lnch_cnt
        move.w  #$4F,-(sp)              ; Fsnext
        trap    #1
        addq.l  #2,sp
        tst.w   d0
        beq.s   .sg_lp
.sg_end:
        rts

; ---- Startup mode helpers (-C Campaign Loader, -E Direct Editor) ----
; Read FILES\DMACTIVE.CFG into cfg_buf; returns d0.l = 0 if valid 'DMCC'
load_active_cfg_path:
        movem.l d6-d7/a0,-(sp)
        clr.w   -(sp)
        pea     s_cfg_path
        move.w  #$3D,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.s   .lac_no
        pea     cfg_buf
        move.l  #176,-(sp)
        move.w  d7,-(sp)
        move.w  #$3F,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d6
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        cmpi.l  #176,d6
        bne.s   .lac_no
        cmpi.l  #'DMCC',cfg_buf
        bne.s   .lac_no
        tst.b   cfg_buf+4
        beq.s   .lac_no
        moveq   #0,d0
        movem.l (sp)+,d6-d7/a0
        rts
.lac_no:
        moveq   #-1,d0
        movem.l (sp)+,d6-d7/a0
        rts

; Find basename after last '\' or ':' in a0 -> returns a1
find_basename:
        movea.l a0,a1
.fb_lp: move.b  (a0)+,d0
        beq.s   .fb_r
        cmpi.b  #'\',d0
        beq.s   .fb_mk
        cmpi.b  #':',d0
        bne.s   .fb_lp
.fb_mk: movea.l a0,a1
        bra.s   .fb_lp
.fb_r:  rts

; Case-insensitive C-string compare (a0 vs a1); returns d0.w = 1 if equal, 0 otherwise
cstr_eq_ci:
        movem.l d1-d2/a0-a1,-(sp)
.ce_lp: move.b  (a0)+,d1
        move.b  (a1)+,d2
        cmpi.b  #'a',d1
        blo.s   .ce_u2
        cmpi.b  #'z',d1
        bhi.s   .ce_u2
        subi.b  #$20,d1
.ce_u2: cmpi.b  #'a',d2
        blo.s   .ce_cm
        cmpi.b  #'z',d2
        bhi.s   .ce_cm
        subi.b  #$20,d2
.ce_cm: cmp.b   d1,d2
        bne.s   .ce_no
        tst.b   d1
        bne.s   .ce_lp
        moveq   #1,d0
        movem.l (sp)+,d1-d2/a0-a1
        rts
.ce_no: moveq   #0,d0
        movem.l (sp)+,d1-d2/a0-a1
        rts

; Pre-select matching entry in lnch_entries from DMACTIVE.CFG (-C mode)
lnch_preselect_active:
        movem.l d0-d7/a0-a3,-(sp)
        bsr     load_active_cfg_path
        tst.l   d0
        bne.s   .lpa_fallback
        moveq   #1,d7                   ; HD: type=1
        cmpi.b  #':',cfg_buf+5
        bne.s   .lpa_bn
        moveq   #2,d7                   ; A: type=2
.lpa_bn:
        lea     cfg_buf+4,a0
        bsr     find_basename
        movea.l a1,a2                   ; basename ptr
        lea     lnch_entries,a3
        moveq   #0,d6
.lpa_lp:
        cmp.w   lnch_cnt,d6
        bge.s   .lpa_fallback
        cmp.b   (a3),d7
        bne.s   .lpa_nx
        lea     2(a3),a0
        movea.l a2,a1
        bsr     cstr_eq_ci
        tst.w   d0
        beq.s   .lpa_nx
        move.w  d6,lnch_sel
        bra.s   .lpa_done
.lpa_nx:
        adda.w  #LNCH_ENT_SZ,a3
        addq.w  #1,d6
        bra.s   .lpa_lp
.lpa_fallback:
        tst.w   lnch_sel
        bne.s   .lpa_done
        cmpi.w  #1,lnch_cnt
        ble.s   .lpa_done
        move.w  #1,lnch_sel             ; default to first custom campaign
.lpa_done:
        movem.l (sp)+,d0-d7/a0-a3
        rts

; Apply -C (Campaign Loader) or -E (Direct Editor) startup mode after lnch_scan_hd
lnch_apply_start_mode:
        movem.l d0-d7/a0-a3,-(sp)
        move.b  start_mode_flag,d0
        beq.w   .asm_done
        cmpi.b  #1,d0
        bne.s   .asm_edit
        bsr     lnch_preselect_active
        bra.w   .asm_done
.asm_edit:
        ; -E Direct Editor: load active campaign if DMACTIVE.CFG points to valid .DUN
        bsr     load_active_cfg_path
        tst.l   d0
        bne.w   .asm_tmpl
        ; Build OS path relative to game root (FILES\ + CUSTOM\X.DUN, or A:\X.DUN)
        lea     lnch_dun_p,a1
        cmpi.b  #':',cfg_buf+5
        bne.s   .asm_hd
        moveq   #1,d5                   ; is_a = 1
        lea     cfg_buf+4,a0
        bsr     copy_cstr
        bra.s   .asm_nm
.asm_hd:
        moveq   #0,d5                   ; is_a = 0
        lea     s_pfx_files,a0
        bsr     copy_cstr
        lea     cfg_buf+4,a0
        bsr     copy_cstr
.asm_nm:
        lea     cfg_buf+4,a0
        bsr     find_basename
        movea.l a1,a0
        lea     lnch_stem,a1
        bsr     copy_cstr
        ; Open and read .DUN file (etv_critic guarded for A:\)
        bsr     critic_on
        clr.w   -(sp)
        pea     lnch_dun_p
        move.w  #$3D,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.w   .asm_ferr
        pea     ed_io_buf
        move.l  #ED_IO_SZ,-(sp)
        move.w  d7,-(sp)
        move.w  #$3F,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d6
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)              ; Fclose
        trap    #1
        addq.l  #4,sp
        bsr     critic_off
        lea     ed_io_buf,a0
        move.l  d6,d0
        bsr     dun_load_buf
        tst.l   d0
        bmi.w   .asm_failed
        ; Loaded successfully — copy path/name/flags
        lea     lnch_dun_p,a0
        lea     ed_cur_path,a1
        bsr     copy_cstr
        lea     lnch_stem,a0
        lea     ed_cur_name,a1
        bsr     copy_cstr
        move.b  d5,ed_cur_is_a
        move.b  #1,ed_has_path
        move.w  ed_start_x,eu_cur_x
        move.w  ed_start_y,eu_cur_y
        lea     s_ed_loaded,a0
        lea     eu_status,a1
        bsr     copy_cstr
        bra.s   .asm_enter
.asm_failed:
        bsr     lnch_import_error
        clr.b   lnch_need_a_scan
        move.w  #MODE_LAUNCHER,app_mode
        bra.s   .asm_done
.asm_ferr:
        bsr     critic_off
        moveq   #-1,d0
        bra.s   .asm_failed
.asm_tmpl:
        move.w  #2,eu_cur_x
        move.w  #2,eu_cur_y
.asm_enter:
        clr.w   eu_lvl
        clr.w   eu_cam_x
        clr.w   eu_cam_y
        move.w  #1,eu_tool
        clr.w   eu_wire_mode
        clr.b   eu_status_lock
        move.w  #MODE_EDITOR,app_mode
.asm_done:
        movem.l (sp)+,d0-d7/a0-a3
        rts

; ---- Main Launcher Loop ----
launcher_run:
        move.w  #-1,pv_slot
        clr.w   lnch_top
        clr.w   cursor_drawn
        tst.b   lnch_need_a_scan
        beq.s   .lr_drw
        lea     s_scan_a(pc),a0
        lea     lnch_status,a1
        bsr     copy_cstr
.lr_drw:
        bsr     lnch_draw_all
        clr.w   lnch_dirty
        move.w  mouse_btn,prev_mbtn
        bsr     cursor_draw
        tst.b   lnch_need_a_scan
        beq.s   .l_lp
        ; Let the initial HD-populated frame display before probing A:\
        bsr     wait_vbl
        clr.b   lnch_need_a_scan
        bsr     lnch_scan_a
        cmpi.b  #1,start_mode_flag
        bne.s   .lr_sa_d
        bsr     lnch_preselect_active
.lr_sa_d:
        move.w  #1,lnch_dirty
.l_lp:  bsr     wait_vbl
        ; Redraw if dirty
        tst.w   lnch_dirty
        beq.s   .l_chk_k
        clr.w   lnch_dirty
        bsr     cursor_restore
        bsr     lnch_draw_all
        bsr     cursor_draw
.l_chk_k:
        ; Check keyboard
        bsr     poll_key
        tst.l   d0
        beq.w   .l_chk_m
        move.b  d0,d6                   ; ascii
        swap    d0
        move.b  d0,d5                   ; scancode
        ; Fold lowercase
        cmpi.b  #'a',d6
        blo.s   .lk_u
        cmpi.b  #'z',d6
        bhi.s   .lk_u
        subi.b  #$20,d6
.lk_u:
        cmpi.b  #'S',d6
        beq.w   .slots
        cmpi.b  #'B',d6
        beq.w   .backups
        cmpi.b  #$4b,d5
        beq.w   .previous
        cmpi.b  #$4d,d5
        beq.w   .next
        cmpi.b  #$48,d5                 ; Up
        beq.w   .k_up
        cmpi.b  #$50,d5                 ; Down
        beq.w   .k_dn
        cmpi.b  #$1C,d5                 ; Return
        beq.w   .do_play
        cmpi.b  #'P',d6
        beq.w   .do_play
        cmpi.b  #'I',d6
        beq.w   .do_imp
        cmpi.b  #'G',d6
        beq.w   .do_gear
        cmpi.b  #'E',d6
        beq.w   .do_edit
        cmpi.b  #'N',d6
        beq.w   .do_new
        cmpi.b  #'C',d6
        beq.w   .do_copy
        cmpi.b  #'R',d6
        beq.w   .do_rescan
        cmpi.b  #'Q',d6
        beq.w   .do_quit
        cmpi.b  #$01,d5                 ; Esc (scancode)
        beq.w   .do_quit
        cmpi.b  #$1B,d6                 ; Esc (ascii)
        beq.w   .do_quit
        bra.w   .l_chk_m
.previous:
        tst.w   pv_levels
        beq.w   .l_lp
        tst.w   pv_level
        bne.s   .dec
        move.w  pv_levels,pv_level
.dec:   subq.w  #1,pv_level
        bra.s   .refresh
.next:  tst.w   pv_levels
        beq.w   .l_lp
        addq.w  #1,pv_level
        move.w  pv_level,d0
        cmp.w   pv_levels,d0
        blo.s   .refresh
        clr.w   pv_level
.refresh: move.w #1,lnch_dirty
        bra.w   .l_lp
.k_up:  tst.w   lnch_sel
        beq.w   .l_chk_m
        subq.w  #1,lnch_sel
        move.w  #1,lnch_dirty
        bra.w   .l_chk_m
.k_dn:  move.w  lnch_sel,d0
        addq.w  #1,d0
        cmp.w   lnch_cnt,d0
        bge.w   .l_chk_m
        move.w  d0,lnch_sel
        move.w  #1,lnch_dirty
        bra.w   .l_chk_m

.l_chk_m:
        ; Update cursor if moved
        move.w  mouse_x,d0
        cmp.w   cursor_x,d0
        bne.s   .lm_mv
        move.w  mouse_y,d0
        cmp.w   cursor_y,d0
        beq.s   .lm_btn
.lm_mv: bsr     lnch_track
        bsr     cursor_draw
.lm_btn:
        move.w  mouse_btn,d0
        move.w  prev_mbtn,d1
        move.w  d0,prev_mbtn
        btst    #1,d0                   ; left button down?
        beq.w   .l_lp
        btst    #1,d1                   ; rising edge?
        bne.w   .l_lp
        move.w  mouse_x,d2
        move.w  mouse_y,d3
        cmpi.w  #14,d3
        bhs.s   .body
        cmpi.w  #202,d2
        blo.w   .l_lp
        cmpi.w  #256,d2
        blo.w   .slots
        bra.w   .backups
.body:
        ; Click inside list panel (x=10..192, y=28..178)?
        cmpi.w  #10,d2
        blt.w   .lm_btns
        cmpi.w  #192,d2
        bgt.w   .lm_btns
        cmpi.w  #26,d3
        blt.w   .l_lp
        cmpi.w  #98,d3
        blo.s   .list
        cmpi.w  #110,d3
        bhs.s   .preview
        cmpi.w  #102,d2
        blo.w   .k_up
        bra.w   .k_dn
.preview:
        cmpi.w  #84,d2
        blo.w   .l_lp
        cmpi.w  #142,d3
        blo.w   .l_lp
        cmpi.w  #153,d3
        blo.w   .slots
        cmpi.w  #155,d3
        blo.w   .l_lp
        cmpi.w  #171,d3
        bhs.w   .l_lp
        cmpi.w  #84,d2
        blo.w   .l_lp
        cmpi.w  #188,d2
        bhs.w   .l_lp
        cmpi.w  #136,d2
        blo.w   .previous
        bra.w   .next
.list:  subi.w  #26,d3
        ext.l   d3
        divu.w  #12,d3
        add.w   lnch_top,d3
        cmp.w   lnch_cnt,d3
        bge.w   .l_lp
        move.w  d3,lnch_sel
        move.w  #1,lnch_dirty
        bra.w   .l_lp
.lm_btns:
        bsr     lnch_button_at
        cmpi.w  #0,d3
        beq.s   .do_play
        cmpi.w  #1,d3
        beq.w   .do_imp
        cmpi.w  #2,d3
        beq.w   .do_gear
        cmpi.w  #3,d3
        beq.w   .do_edit
        cmpi.w  #4,d3
        beq.w   .do_new
        cmpi.w  #5,d3
        beq.w   .do_copy
        cmpi.w  #6,d3
        beq.w   .do_rescan
        cmpi.w  #7,d3
        beq.w   .do_quit
        bra.w   .l_lp

.do_play:
        move.w  #-1,pv_slot
        bsr     lnch_play_selected
        tst.l   d0
        bne.s   .dp_err
        move.w  #MODE_LAUNCH_DM,app_mode
        rts
.dp_err:
        move.w  #1,lnch_dirty
        bra.w   .l_lp

.do_imp:
        tst.b   import_flag
        beq.s   .di_on
        clr.b   import_flag
        lea     s_imp_off(pc),a0
        lea     lnch_status,a1
        bsr     copy_cstr
        move.w  #1,lnch_dirty
        bra.w   .l_lp
.di_on:
        moveq   #0,d0                   ; probe only (do not write yet)
        move.b  keep_gear,d1
        bsr     save_imp_run
        tst.l   d0
        bmi.s   .di_fail
        move.b  #1,import_flag
        ; Format "IMPORT: <NAME> (+N ITEMS)"
        lea     lnch_status,a1
        lea     s_imp_hdr(pc),a0
        bsr     copy_cstr
        lea     imp_name_buf,a0
        bsr     copy_cstr
        lea     s_imp_mid(pc),a0
        bsr     copy_cstr
        moveq   #0,d0
        move.w  imp_n_items,d0
        bsr     fmt_u32_dec
        move.w  #1,lnch_dirty
        bra.w   .l_lp
.di_fail:
        clr.b   import_flag
        lea     s_imp_none(pc),a0
        lea     lnch_status,a1
        bsr     copy_cstr
        move.w  #1,lnch_dirty
        bra.w   .l_lp

.do_gear:
        eori.b  #1,keep_gear
        move.w  #1,lnch_dirty
        bra.w   .l_lp

.do_edit:
        bsr     lnch_load_selected_for_edit
        tst.l   d0
        bne.s   .de_err
        move.w  #MODE_EDITOR,app_mode
        rts
.de_err:
        move.w  #1,lnch_dirty
        bra.w   .l_lp

.do_new:
        bsr     dun_new_template
        clr.w   eu_lvl
        clr.w   eu_cam_x
        clr.w   eu_cam_y
        move.w  #2,eu_cur_x
        move.w  #2,eu_cur_y
        move.w  #1,eu_tool
        clr.w   eu_wire_mode
        clr.b   eu_status_lock
        move.w  #MODE_EDITOR,app_mode
        rts

.slots:
        jsr     cm_names
        bra.s   .refresh_manager
.backups:
        jsr     cm_backups
.refresh_manager:
        move.w  #-1,pv_slot
        move.w  #-1,lnch_hover
        move.w  #1,lnch_dirty
        bra.w   .l_lp
.do_copy:
        move.w  #-1,pv_slot
        bsr     lnch_copy_selected
        move.w  #1,lnch_dirty
        bra.w   .l_lp

.do_rescan:
        move.w  #-1,pv_slot
        bsr     lnch_rescan
        move.w  #1,lnch_dirty
        bra.w   .l_lp

.do_quit:
        tst.b   launched_from_title
        beq.s   .dq_exit
        move.w  #MODE_TITLE,app_mode    ; return straight to pixel-art Title Selector!
        rts
.dq_exit:
        move.w  #MODE_QUIT,app_mode
        rts

; ---- Helper: get selected entry ptr -> a0, type -> d0.b ----
lnch_get_sel:
        move.w  lnch_sel,d0
        mulu.w  #LNCH_ENT_SZ,d0
        lea     lnch_entries,a0
        adda.w  d0,a0
        move.b  (a0),d0
        rts

; ---- Write 176-byte FILES\DMACTIVE.CFG from selected dungeon entry ----
; Edited copies can be renamed. Identify their CSB geometry
; before handing off to DMLA, independently of the Entrance Door flag.
mark_csb_copy:
        movem.l d0-d7/a0-a6,-(sp)
        lea     csb_probe,a1
        cmpi.b  #':',5(a3)
        beq.s   .absolute
        lea     s_pfx_files(pc),a0
        bsr     copy_cstr
.absolute:
        lea     4(a3),a0
        bsr     copy_cstr
        clr.w   -(sp)
        pea     csb_probe
        move.w  #$3D,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.s   .out
        pea     csb_probe
        move.l  #ED_MAX_DUN_SZ+1,-(sp)
        move.w  d7,-(sp)
        move.w  #$3F,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d6
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)
        trap    #1
        addq.l  #4,sp
        move.l  d6,d0
        lea     csb_probe,a0
        bsr     csb_layout
        bne.s   .out
        move.w  #$4353,cfg_buf+154
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts

; write_dmactive_cfg(a0=dun_path, a1=sav_path, a2=map_path, d0.b=imp, d1.b=gear) -> d0.l
; (sets csb_door_mode = 0; call write_dmactive_cfg_ex with d2.w=1 for CSB Door!)
write_dmactive_cfg:
        moveq   #0,d2
write_dmactive_cfg_ex:
        movem.l d1-d7/a0-a3,-(sp)
        lea     cfg_buf,a3
        move.l  a3,-(sp)
        moveq   #43,d3
.wc_z:  clr.l   (a3)+
        dbf     d3,.wc_z
        movea.l (sp)+,a3
        move.l  #'DMCC',(a3)
        movem.l d0-d2/a1-a2,-(sp)
        lea     4(a3),a1
        moveq   #47,d0
        bsr     copy_cstr_max
        movem.l (sp)+,d0-d2/a1-a2
        movem.l d0-d2/a2,-(sp)
        movea.l a1,a0
        lea     52(a3),a1
        moveq   #47,d0
        bsr     copy_cstr_max
        movem.l (sp)+,d0-d2/a2
        movem.l d0-d2,-(sp)
        movea.l a2,a0
        lea     100(a3),a1
        moveq   #47,d0
        bsr     copy_cstr_max
        movem.l (sp)+,d0-d2
        andi.w  #1,d0
        move.w  d0,148(a3)
        andi.w  #1,d1
        move.w  d1,150(a3)
        andi.w  #1,d2
        move.w  d2,152(a3)              ; CUST_CFG_CSB (1 = authentic CSB Entrance Door)
        bne.s   .door
        bsr     mark_csb_copy
.door:
        clr.w   -(sp)
        pea     s_cfg_path(pc)
        move.w  #$3C,-(sp)              ; Fcreate
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.s   .wc_err
        pea     cfg_buf
        move.l  #176,-(sp)
        move.w  d7,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d6
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)
        trap    #1
        addq.l  #4,sp
        tst.l   d0
        bmi.s   .wc_err
        cmpi.l  #176,d6
        bne.s   .wc_err
        moveq   #0,d0
        movem.l (sp)+,d1-d7/a0-a3
        rts
.wc_err:
        moveq   #-1,d0
        movem.l (sp)+,d1-d7/a0-a3
        rts

; Build base name without extension (e.g. "CRYPT.DUN" -> "CRYPT") into a1
strip_ext:
.se_lp: move.b  (a0)+,d0
        beq.s   .se_end
        cmpi.b  #'.',d0
        beq.s   .se_end
        move.b  d0,(a1)+
        bra.s   .se_lp
.se_end:
        clr.b   (a1)
        rts

; Build dun/sav/map paths into lnch_dun_p, lnch_sav_p, lnch_map_p
; d0.b = type (1=HD CUSTOM\, 2=A:\), a2 = name ("CRYPT.DUN")
build_cfg_paths:
        cmpi.b  #2,d0
        beq.s   .bp_a
        lea     s_pfx_cust(pc),a3
        bra.s   .bp_go
.bp_a:  lea     s_pfx_a(pc),a3
.bp_go:
        lea     lnch_stem,a1
        movea.l a2,a0
        bsr     strip_ext

        lea     lnch_dun_p,a1
        movea.l a3,a0
        bsr     copy_cstr
        movea.l a2,a0
        bsr     copy_cstr

        lea     lnch_sav_p,a1
        movea.l a3,a0
        bsr     copy_cstr
        lea     lnch_stem,a0
        bsr     copy_cstr
        lea     s_ext_sav(pc),a0
        bsr     copy_cstr

        lea     lnch_map_p,a1
        movea.l a3,a0
        bsr     copy_cstr
        lea     lnch_stem,a0
        bsr     copy_cstr
        lea     s_ext_map(pc),a0
        bsr     copy_cstr
        rts

lnch_play_selected:
        bsr     lnch_get_sel
        tst.b   d0
        bne.s   .ps_cust
        ; ORIGINAL DUNGEON -> delete FILES\DMACTIVE.CFG
        pea     s_cfg_path(pc)
        move.w  #$41,-(sp)              ; Fdelete
        trap    #1
        addq.l  #6,sp
        moveq   #0,d0
        rts
.ps_cust:
        lea     2(a0),a2                ; name
        bsr     build_cfg_paths
        tst.b   import_flag
        beq.s   .ps_cfg
        moveq   #1,d0                   ; write DMIMPORT.TMP
        move.b  keep_gear,d1
        bsr     save_imp_run
        tst.l   d0
        bmi.s   .ps_imp_err
.ps_cfg:
        lea     lnch_dun_p,a0
        lea     lnch_sav_p,a1
        lea     lnch_map_p,a2
        move.b  import_flag,d0
        move.b  keep_gear,d1
        bsr     write_dmactive_cfg
        rts
.ps_imp_err:
        lea     s_imp_none(pc),a0
        lea     lnch_status,a1
        bsr     copy_cstr
        moveq   #-1,d0
        rts

lnch_load_selected_for_edit:
        bsr     lnch_get_sel
        tst.b   d0
        beq.w   .le_orig
        lea     2(a0),a2
        subq.b  #1,d0                   ; normalize 1=HD,2=A: -> 0=HD,1=A:
        move.b  d0,ed_cur_is_a
        movea.l a2,a0
        lea     ed_cur_name,a1
        bsr     copy_cstr
        ; Build full OS path (FILES\CUSTOM\<NAME> or A:\<NAME>)
        lea     ed_cur_path,a1
        tst.b   ed_cur_is_a
        bne.s   .le_pa
        lea     s_pfx_fhd(pc),a0
        bra.s   .le_pb
.le_pa: lea     s_pfx_a(pc),a0
.le_pb: bsr     copy_cstr
        movea.l a2,a0
        bsr     copy_cstr
        ; Read file into ed_io_buf
        bsr     critic_on
        clr.w   -(sp)
        pea     ed_cur_path
        move.w  #$3D,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.w   .le_ferr
        pea     ed_io_buf
        move.l  #ED_IO_SZ,-(sp)
        move.w  d7,-(sp)
        move.w  #$3F,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d6
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)
        trap    #1
        addq.l  #4,sp
        bsr     critic_off
        lea     ed_io_buf,a0
        move.l  d6,d0
        bsr     dun_load_buf
        tst.l   d0
        bmi.s   .le_perr
        move.b  #1,ed_has_path
        clr.w   eu_lvl
        clr.w   eu_cam_x
        clr.w   eu_cam_y
        move.w  ed_start_x,eu_cur_x
        move.w  ed_start_y,eu_cur_y
        move.w  #1,eu_tool
        clr.w   eu_wire_mode
        clr.b   eu_status_lock
        lea     s_ed_loaded(pc),a0
        lea     eu_status,a1
        bsr     copy_cstr
        moveq   #0,d0
        rts
.le_orig:
        lea     s_cant_edit_orig(pc),a0
        lea     lnch_status,a1
        bsr     copy_cstr
        moveq   #-1,d0
        rts
.le_ferr:
        bsr     critic_off
        moveq   #-1,d0
.le_perr:
lnch_import_error:
        lea     s_load_err(pc),a0
        cmpi.l  #-2,d0
        bne.s   .msg
        lea     s_limit_err(pc),a0
.msg:
        lea     lnch_status,a1
        bsr     copy_cstr
        moveq   #-1,d0
        rts

lnch_copy_selected:
        bsr     lnch_get_sel
        tst.b   d0
        beq.w   .cp_no
        move.b  d0,d6                   ; src type (1=HD, 2=A:)
        lea     2(a0),a2                ; name
        ; src path -> lnch_dun_p, dst path -> lnch_sav_p
        cmpi.b  #1,d6
        beq.s   .cp_h2a
        ; A: -> HD
        lea     lnch_dun_p,a1
        lea     s_pfx_a(pc),a0
        bsr     copy_cstr
        movea.l a2,a0
        bsr     copy_cstr
        lea     lnch_sav_p,a1
        lea     s_pfx_fhd(pc),a0
        bsr     copy_cstr
        movea.l a2,a0
        bsr     copy_cstr
        moveq   #0,d5                   ; Dfree default drive (HD)
        bra.s   .cp_go
.cp_h2a:
        lea     lnch_dun_p,a1
        lea     s_pfx_fhd(pc),a0
        bsr     copy_cstr
        movea.l a2,a0
        bsr     copy_cstr
        lea     lnch_sav_p,a1
        lea     s_pfx_a(pc),a0
        bsr     copy_cstr
        movea.l a2,a0
        bsr     copy_cstr
        moveq   #1,d5                   ; Dfree A:
.cp_go:
        bsr     critic_on
        clr.w   -(sp)
        pea     lnch_dun_p
        move.w  #$3D,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.w   .cp_err
        pea     ed_io_buf
        move.l  #ED_IO_SZ,-(sp)
        move.w  d7,-(sp)
        move.w  #$3F,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d4                   ; file len
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)
        trap    #1
        addq.l  #4,sp
        tst.l   d0
        bmi.w   .cp_err
        tst.l   d4
        ble.w   .cp_err
        cmpi.l  #ED_IO_SZ,d4            ; full buffer could be truncated
        bhs.w   .cp_err
        move.b  d5,ed_cur_is_a
        lea     ed_cur_path,a1
        lea     lnch_sav_p,a0
        bsr     copy_cstr
        lea     ed_cur_path,a0
        bsr     eu_probe
        cmpi.l  #-33,d0
        beq.s   .new
        tst.l   d0
        bmi.w   .cp_err
        bsr     critic_off
        ; No writes while waiting for confirmation. The default keeps
        ; the existing file and the normal editor writer keeps a backup.
        move.l  d4,-(sp)                ; preserve read length across footer and dialog
        lea     .copy_help(pc),a0
        lea     lnch_status,a1
        bsr     copy_cstr
        move.w  #-1,lnch_hover
        bsr     cursor_restore
        bsr     lnch_draw_all_footer
        lea     ed_cur_path,a0
        lea     lnch_replace,a1
        moveq   #2,d0
        bsr     modal_pick_list
        move.l  (sp)+,d4
        cmpi.w  #1,d0
        beq.s   .publish
        lea     .cancelled(pc),a0
        bra.s   .report
.new:   bsr     critic_off
.publish:
        bsr     eu_publish
        tst.l   d0
        bmi.s   .error
        bsr     lnch_rescan
        lea     lnch_status,a1
        lea     s_copied(pc),a0
        bsr     copy_cstr
        move.l  d4,d0
        bsr     fmt_u32_dec
        move.w  #1,lnch_dirty
        rts
.cp_err:
        bsr     critic_off
.error: lea     s_copy_err(pc),a0
.report: lea    lnch_status,a1
        bsr     copy_cstr
        rts
.cp_no:
        lea     s_cant_copy_orig(pc),a0
        lea     lnch_status,a1
        bsr     copy_cstr
        rts

.copy_help: dc.b "DUNGEON ONLY   SAVE FILES AND MAPS STAY IN PLACE",0
.cancelled: dc.b "COPY CANCELLED   DESTINATION UNCHANGED",0
        even
lnch_replace: dc.l .keep,.replace
.keep: dc.b "1  KEEP EXISTING FILE",0
.replace: dc.b "2  BACK UP AND REPLACE",0
        even

; ---- Render Launcher Screen ----
; Click and hover share the same eight targets, including the 3px gaps.
lnch_button_at:
        subi.w  #204,d2
        cmpi.w  #106,d2
        bhs.s   .miss
        subi.w  #22,d3
        cmpi.w  #152,d3
        bhs.s   .miss
        ext.l   d3
        divu.w  #19,d3
        rts
.miss:  moveq   #-1,d3
        rts

; Repaint only the old and new rims and the hint. No preview I/O on motion.
lnch_track:
        move.w  mouse_x,d2
        move.w  mouse_y,d3
        bsr     lnch_button_at
        cmp.w   lnch_hover,d3
        beq.s   .done
        bsr     cursor_restore
        move.w  d3,d6
        move.w  lnch_hover,d1
        moveq   #2,d4
        bsr.s   .rim
        move.w  d6,lnch_hover
        move.w  d6,d1
        moveq   #14,d4
        bsr.s   .rim
        bsr     lnch_draw_all_footer
.done:  rts
.rim:   tst.w   d1
        bmi.s   .done
        mulu.w  #19,d1
        addi.w  #22,d1
        move.w  #204,d0
        moveq   #106,d2
        moveq   #16,d3
        bra     gfx_draw_rect_outline

lnch_draw_all:
        bra.w   .start
.csb: dc.b "CSB.DUN",0
.prison: dc.b "CSBPRIS.DUN",0
.adventure: dc.b "ADVENTURE",0
.rescue: dc.b "PRISON",0
.to_hd: dc.b "[C] COPY TO HD",0
.to_a: dc.b "[C] COPY TO A:",0
        even
.start:
        move.w  #-1,lnch_hover
        moveq   #0,d0
        bsr     gfx_clear

        ; Top bar (y=0..14)
        moveq   #0,d0
        moveq   #0,d1
        move.w  #320,d2
        moveq   #15,d3
        moveq   #2,d4
        bsr     gfx_fill_rect
        moveq   #14,d1
        bsr     gfx_bar_rule
        lea     s_lnch_title(pc),a0
        cmpi.b  #1,start_mode_flag
        beq.s   .ld_ct
        cmpi.b  #3,start_mode_flag
        bne.s   .ld_ttl
.ld_ct: lea     s_lnch_camp_title(pc),a0
.ld_ttl:
        moveq   #8,d0
        moveq   #4,d1
        moveq   #15,d2
        bsr     gfx_draw_str

        lea     .manage(pc),a0
        move.w  #203,d0
        moveq   #14,d2
        bsr     gfx_draw_str
        bra.s   .list_box
.manage: dc.b "[S]SAVES [B]BACKUP",0
        even
.list_box:
        ; Left dungeon list box (x=8..195, y=22..178)
        moveq   #8,d0
        moveq   #22,d1
        move.w  #188,d2
        move.w  #156,d3
        moveq   #5,d4
        moveq   #2,d5
        bsr     gfx_draw_box

        ; Keep the selection visible in a six-row scrolling list.
        move.w  lnch_sel,d7
        cmp.w   lnch_top,d7
        blo.s   .follow
        sub.w   lnch_top,d7
        cmpi.w  #6,d7
        blo.s   .visible
        move.w  lnch_sel,d7
        subq.w  #5,d7
.follow: move.w d7,lnch_top
.visible: move.w lnch_top,d7
.ld_lp: cmp.w   lnch_cnt,d7
        bge.w   .ld_btns
        move.w  d7,d1
        sub.w   lnch_top,d1
        cmpi.w  #6,d1
        bge.w   .ld_btns
        mulu.w  #12,d1
        addi.w  #26,d1
        cmp.w   lnch_sel,d7
        bne.s   .ld_txt
        moveq   #10,d0
        move.w  #184,d2
        moveq   #11,d3
        moveq   #2,d4
        bsr     gfx_fill_rect
.ld_txt:
        move.w  d7,d0
        mulu.w  #LNCH_ENT_SZ,d0
        lea     lnch_entries,a2
        adda.w  d0,a2
        lea     lnch_row_buf,a1
        moveq   #7,d6                   ; original party arrow
        move.b  (a2),d0
        beq.s   .ld_nm
        moveq   #3,d6                   ; custom stairs
        cmpi.b  #1,d0
        bne.s   .ld_pa
        lea     s_tag_hd(pc),a0
        bra.s   .ld_tg
.ld_pa: lea     s_tag_a(pc),a0
.ld_tg: bsr     copy_cstr
.ld_nm: lea     2(a2),a0
        bsr     copy_cstr
        lea     2(a2),a0
        lea     .csb(pc),a1
        bsr     cstr_eq_ci
        tst.w   d0
        beq.s   .check_prison
        moveq   #5,d6                   ; adventure portal
        lea     .adventure(pc),a0
        bra.s   .describe
.check_prison:
        lea     .prison(pc),a1
        bsr     cstr_eq_ci
        tst.w   d0
        beq.s   .row
        moveq   #2,d6                   ; prison gate
        lea     .rescue(pc),a0
.describe:
        lea     lnch_row_buf+16,a1
        lea     lnch_row_buf,a3
.pad:   tst.b   (a3)+
        bne.s   .pad
        subq.l  #1,a3
.space: cmpa.l  a1,a3
        bhs.s   .append
        move.b  #' ',(a3)+
        bra.s   .space
.append: bsr    copy_cstr
.row:   lea     lnch_row_buf,a0
        ; Small terrain samples match the editor tool illustrations.
        movem.l d0-d3/a0-a2,-(sp)
        move.w  d6,d0
        mulu.w  #80,d0
        lea     tool_art,a0
        adda.w  d0,a0
        addq.w  #1,d1
        mulu.w  #160,d1
        movea.l ed_screen,a1
        lea     8(a1,d1.w),a1
        moveq   #9,d0
.lines: move.l  (a0)+,(a1)
        move.l  (a0)+,4(a1)
        lea     160(a1),a1
        dbf     d0,.lines
        movem.l (sp)+,d0-d3/a0-a2
        moveq   #36,d0
        addq.w  #2,d1
        moveq   #2,d2
        cmp.w   lnch_sel,d7
        bne.s   .ld_dc
        moveq   #14,d2                  ; gold highlight text
.ld_dc: bsr     gfx_draw_str
        addq.w  #1,d7
        bra.w   .ld_lp

.ld_btns:
        moveq   #10,d0
        moveq   #98,d1
        move.w  #184,d2
        moveq   #12,d3
        moveq   #4,d4
        bsr     gfx_fill_rect
        moveq   #101,d0
        moveq   #2,d2
        moveq   #2,d4
        bsr     gfx_fill_rect
        moveq   #21,d0
        moveq   #100,d1
        moveq   #15,d2
        lea     pv_scroll(pc),a0
        bsr     gfx_draw_str
        bsr     pv_draw
        ; Right column: 8 clickable buttons (x=204, w=106, h=16, pitch=19, y0=22)
        moveq   #0,d7
.lb_lp: move.w  d7,d1
        mulu.w  #19,d1
        addi.w  #22,d1
        move.w  #204,d0
        move.w  #106,d2
        moveq   #16,d3
        moveq   #4,d4
        cmpi.w  #0,d7
        bne.s   .lb_bg
        moveq   #11,d4                  ; blue primary action
.lb_bg: moveq   #2,d5
        bsr     gfx_draw_box
        ; Dynamic labels for IMPORT (1) and GEAR (2)
        cmpi.w  #1,d7
        bne.s   .lb_c2
        tst.b   import_flag
        beq.s   .lb_iof
        lea     s_btn_imp_on(pc),a0
        bra.s   .lb_dr
.lb_iof:
        lea     s_btn_imp_off(pc),a0
        bra.s   .lb_dr
.lb_c2: cmpi.w  #2,d7
        bne.s   .lb_tb
        tst.b   keep_gear
        beq.s   .lb_gof
        lea     s_btn_gear_on(pc),a0
        bra.s   .lb_dr
.lb_gof:
        lea     s_btn_gear_off(pc),a0
        bra.s   .lb_dr
.lb_tb: cmpi.w  #7,d7
        bne.s   .lb_tb2
        tst.b   launched_from_title
        beq.s   .lb_bd
        lea     s_btn_back_menu(pc),a0
        bra.s   .lb_dr
.lb_bd: tst.b   launched_from_dm
        beq.s   .lb_tb2
        lea     s_btn_back_door(pc),a0
        bra.s   .lb_dr
.lb_tb2:
        cmpi.w  #5,d7
        bne.s   .fixed
        move.w  d1,-(sp)
        bsr     lnch_get_sel
        move.w  (sp)+,d1
        cmpi.b  #1,d0
        beq.s   .to_disk
        cmpi.b  #2,d0
        bne.s   .fixed
        lea     .to_hd(pc),a0
        bra.s   .lb_dr
.to_disk:
        lea     .to_a(pc),a0
        bra.s   .lb_dr
.fixed: lea     btn_lbls(pc),a1
        move.w  d7,d0
        lsl.w   #2,d0
        movea.l (a1,d0.w),a0
.lb_dr: move.w  #210,d0
        addq.w  #4,d1
        moveq   #15,d2
        bsr     gfx_draw_str
        addq.w  #1,d7
        cmpi.w  #8,d7
        blt.w   .lb_lp

lnch_draw_all_footer:
        ; Footer status bar (y=184..199)
        moveq   #0,d0
        move.w  #184,d1
        move.w  #320,d2
        moveq   #16,d3
        moveq   #2,d4
        bsr     gfx_fill_rect
        bsr     gfx_bar_rule
        lea     lnch_status,a0
        move.w  lnch_hover,d0
        bmi.s   .status
        lsl.w   #2,d0
        lea     .hints(pc),a1
        movea.l (a1,d0.w),a0
.status: moveq  #8,d0
        move.w  #188,d1
        moveq   #15,d2
        bsr     gfx_draw_str
        rts
        even
.hints: dc.l .play,.party,.gear,.edit,.new,.copy,.scan,.back
.play:  dc.b "PLAY THE SELECTED CAMPAIGN",0
.party: dc.b "BRING YOUR SAVED PARTY INTO A CUSTOM DUNGEON",0
.gear:  dc.b "KEEP EQUIPMENT WHEN IMPORTING A PARTY",0
.edit:  dc.b "OPEN THE SELECTED DUNGEON IN THE EDITOR",0
.new:   dc.b "START A NEW DUNGEON FROM A TEMPLATE",0
.copy:  dc.b "COPY BETWEEN THE HARD DISK AND DRIVE A",0
.scan:  dc.b "LOOK FOR DUNGEONS ON DRIVE A AGAIN",0
.back:  dc.b "LEAVE THE CAMPAIGN SELECTOR",0
        even
        section data
        even
pv_scroll: dc.b "< PREVIOUS        NEXT >",0
        even
s_lnch_title:   dc.b "DUNGEON ARCHITECT  -  LAUNCHER",0
s_lnch_camp_title: dc.b "DUNGEON ARCHITECT  -  CAMPAIGNS",0
s_orig_name:    dc.b "ORIGINAL DUNGEON",0
s_tag_hd:       dc.b "HD: ",0
s_tag_a:        dc.b "A:  ",0
s_glob_hd:      dc.b "FILES\CUSTOM\*.DUN",0
s_glob_a:       dc.b "A:\*.DUN",0
s_cfg_path:     dc.b "FILES\DMACTIVE.CFG",0
s_pfx_cust:     dc.b "CUSTOM\",0
s_pfx_files:    dc.b "FILES\",0
s_pfx_fhd:      dc.b "FILES\CUSTOM\",0
s_pfx_a:        dc.b "A:\",0
s_ext_sav:      dc.b ".SAV",0
s_ext_map:      dc.b ".MAP",0
s_btn_play:     dc.b "[P] PLAY",0
s_btn_imp_off:  dc.b "[I] IMPORT: OFF",0
s_btn_imp_on:   dc.b "[I] IMPORT: ON",0
s_btn_gear_on:  dc.b "[G] GEAR: ON",0
s_btn_gear_off: dc.b "[G] GEAR: OFF",0
s_btn_edit:     dc.b "[E] EDIT",0
s_btn_new:      dc.b "[N] NEW DUNGEON",0
s_btn_copy:     dc.b "[C] COPY HD<>A:",0
s_btn_scan:     dc.b "[R] RESCAN A:",0
s_btn_quit:     dc.b "[Q] QUIT",0
s_btn_back_door: dc.b "[Q] BACK DOOR",0
s_btn_back_menu: dc.b "[Q] BACK MENU",0
s_lnch_ready:   dc.b "UP/DN SELECT  LEFT/RIGHT FLOOR  ENTER PLAY  E EDIT",0
s_scan_a:       dc.b "SCANNING A:...",0
s_imp_off:      dc.b "PARTY IMPORT: OFF",0
s_imp_hdr:      dc.b "IMPORT: ",0
s_imp_mid:      dc.b "  ITEMS:",0
s_imp_none:     dc.b "ERR: NO VALID DMGAME.DAT",0
s_cant_edit_orig: dc.b "SELECT A .DUN FILE TO EDIT",0
s_cant_copy_orig: dc.b "SELECT A .DUN FILE TO COPY",0
s_limit_err:    dc.b "TOO MANY OBJECTS OR TEXTS - EDIT BLOCKED",0
s_load_err:     dc.b "INCOMPLETE IMPORT - EDIT BLOCKED",0
s_copied:       dc.b "COPIED BYTES: ",0
s_copy_err:     dc.b "ERR: COPY FAILED (CHECK A:)",0
s_ed_loaded:    dc.b "LOADED - ARROWS:PAN  V:VAL  S:SAVE",0
        even
btn_lbls:
        dc.l    s_btn_play,s_btn_imp_off,s_btn_gear_on,s_btn_edit
        dc.l    s_btn_new,s_btn_copy,s_btn_scan,s_btn_quit

        section bss
        even
lnch_hover:     ds.w 1
lnch_dirty:     ds.w    1
lnch_need_a_scan: ds.b  1
        even
lnch_df_buf:    ds.l    4
cfg_buf:        ds.b    176
lnch_stem:      ds.b    16
lnch_dun_p:     ds.b    48
lnch_sav_p:     ds.b    48
lnch_map_p:     ds.b    48
lnch_row_buf:   ds.b    32
        even
