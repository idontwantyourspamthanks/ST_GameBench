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
        lea     s_orig_name(pc),a1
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
        lea     s_glob_hd(pc),a0
        bsr     lnch_scan_glob

        ; Clamp selection
        move.w  lnch_sel,d0
        cmp.w   lnch_cnt,d0
        blt.s   .lsh_ok
        clr.w   lnch_sel
.lsh_ok:
        lea     s_lnch_ready(pc),a0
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
        lea     s_glob_a(pc),a0
        bsr     lnch_scan_glob
        bsr     critic_off

        ; Clamp selection
        move.w  lnch_sel,d0
        cmp.w   lnch_cnt,d0
        blt.s   .lsa_ok
        clr.w   lnch_sel
.lsa_ok:
        lea     s_lnch_ready(pc),a0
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
        pea     s_cfg_path(pc)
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
        lea     s_pfx_files(pc),a0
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
        bmi.s   .asm_tmpl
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
        lea     s_ed_loaded(pc),a0
        lea     eu_status,a1
        bsr     copy_cstr
        bra.s   .asm_enter
.asm_ferr:
        bsr     critic_off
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
.lm_mv: bsr     cursor_draw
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
        ; Click inside list panel (x=10..192, y=28..178)?
        cmpi.w  #10,d2
        blt.s   .lm_btns
        cmpi.w  #192,d2
        bgt.s   .lm_btns
        cmpi.w  #28,d3
        blt.w   .l_lp
        subi.w  #28,d3
        ext.l   d3
        divu.w  #12,d3
        cmp.w   lnch_cnt,d3
        bge.w   .l_lp
        move.w  d3,lnch_sel
        move.w  #1,lnch_dirty
        bra.w   .l_lp
.lm_btns:
        ; Right button column x=204..309, 8 buttons 18px pitch starting y=22
        cmpi.w  #204,d2
        blt.w   .l_lp
        cmpi.w  #309,d2
        bgt.w   .l_lp
        cmpi.w  #22,d3
        blt.w   .l_lp
        subi.w  #22,d3
        ext.l   d3
        divu.w  #19,d3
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

.do_copy:
        bsr     lnch_copy_selected
        move.w  #1,lnch_dirty
        bra.w   .l_lp

.do_rescan:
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
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)
        trap    #1
        addq.l  #4,sp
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
.le_perr:
        lea     s_load_err(pc),a0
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
        tst.l   d4
        ble.s   .cp_err

        clr.w   -(sp)
        pea     lnch_sav_p
        move.w  #$3C,-(sp)
        trap    #1
        addq.l  #8,sp
        move.w  d0,d7
        bmi.w   .cp_err
        pea     ed_io_buf
        move.l  d4,-(sp)
        move.w  d7,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d3
        move.w  d7,-(sp)
        move.w  #$3E,-(sp)
        trap    #1
        addq.l  #4,sp
        cmp.l   d4,d3
        bne.s   .cp_err
        ; Flush target FAT/directory buffers
        move.w  d5,-(sp)
        pea     lnch_df_buf
        move.w  #$36,-(sp)              ; Dfree
        trap    #1
        addq.l  #8,sp
        bsr     critic_off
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
        lea     s_copy_err(pc),a0
        lea     lnch_status,a1
        bsr     copy_cstr
        rts
.cp_no:
        lea     s_cant_copy_orig(pc),a0
        lea     lnch_status,a1
        bsr     copy_cstr
        rts

; ---- Render Launcher Screen ----
lnch_draw_all:
        moveq   #0,d0
        bsr     gfx_clear

        ; Top bar (y=0..14)
        moveq   #0,d0
        moveq   #0,d1
        move.w  #320,d2
        moveq   #15,d3
        moveq   #2,d4
        bsr     gfx_fill_rect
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

        ; Left dungeon list box (x=8..195, y=22..178)
        moveq   #8,d0
        moveq   #22,d1
        move.w  #188,d2
        move.w  #156,d3
        moveq   #5,d4
        moveq   #2,d5
        bsr     gfx_draw_box

        ; Draw list entries (12 px row height)
        moveq   #0,d7
.ld_lp: cmp.w   lnch_cnt,d7
        bge.s   .ld_btns
        cmpi.w  #12,d7
        bge.s   .ld_btns
        move.w  d7,d1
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
        move.b  (a2),d0
        beq.s   .ld_nm
        cmpi.b  #1,d0
        bne.s   .ld_pa
        lea     s_tag_hd(pc),a0
        bra.s   .ld_tg
.ld_pa: lea     s_tag_a(pc),a0
.ld_tg: bsr     copy_cstr
.ld_nm: lea     2(a2),a0
        bsr     copy_cstr
        lea     lnch_row_buf,a0
        moveq   #14,d0
        addq.w  #2,d1
        moveq   #2,d2
        cmp.w   lnch_sel,d7
        bne.s   .ld_dc
        moveq   #14,d2                  ; gold highlight text
.ld_dc: bsr     gfx_draw_str
        addq.w  #1,d7
        bra.s   .ld_lp

.ld_btns:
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
        moveq   #6,d4                   ; warm accent for PLAY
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
        lea     btn_lbls(pc),a1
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

        ; Footer status bar (y=184..199)
        moveq   #0,d0
        move.w  #184,d1
        move.w  #320,d2
        moveq   #16,d3
        moveq   #2,d4
        bsr     gfx_fill_rect
        lea     lnch_status,a0
        moveq   #8,d0
        move.w  #188,d1
        moveq   #15,d2
        bsr     gfx_draw_str
        rts

        section data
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
s_lnch_ready:   dc.b "UP/DN:SELECT  ENTER/P:PLAY  E:EDIT",0
s_scan_a:       dc.b "SCANNING A:...",0
s_imp_off:      dc.b "PARTY IMPORT: OFF",0
s_imp_hdr:      dc.b "IMPORT: ",0
s_imp_mid:      dc.b "  ITEMS:",0
s_imp_none:     dc.b "ERR: NO VALID DMGAME.DAT",0
s_cant_edit_orig: dc.b "SELECT A .DUN FILE TO EDIT",0
s_cant_copy_orig: dc.b "SELECT A .DUN FILE TO COPY",0
s_load_err:     dc.b "ERR: FAILED TO LOAD .DUN",0
s_copied:       dc.b "COPIED BYTES: ",0
s_copy_err:     dc.b "ERR: COPY FAILED (CHECK A:)",0
s_ed_loaded:    dc.b "LOADED - ARROWS:PAN  V:VAL  S:SAVE",0
        even
btn_lbls:
        dc.l    s_btn_play,s_btn_imp_off,s_btn_gear_on,s_btn_edit
        dc.l    s_btn_new,s_btn_copy,s_btn_scan,s_btn_quit

        section bss
        even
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
