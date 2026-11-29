; =============================================================================
; TOMB ARCHITECT — In-Game Mouse-Driven Level Editor for Entombed (Atari STe)
;   - Full 8x4 room world editor (Primary + Alternate morph layers)
;   - Scrollable 32x16 visual Tile Grid + 5-Recent Tiles quick drawer
;   - Visual Object, Enemy Patrol (◄──►), Locked Door & Chest editor
;   - Zero-scripting Switch-to-Trap wire-up + Multi-Stage Timed Morph painter
;   - Instant [TESTR] (Test Room) & [PLAY] (Test Tomb) with ESC return
;   - GEMDOS Save/Load of native CUSTOM1.TMB..CUSTOM4.TMB tomb binaries
; =============================================================================

        section text

ED_MAX_OBJS     equ 384
ED_OBJ_SIZE     equ 32              ; power-of-2 (lsl.w #5)
ED_COMP_MAX     equ 16384

; Modes
MODE_TILE       equ 0
MODE_OBJ        equ 1
MODE_TRIG       equ 2
MODE_TIME       equ 3

; Modals
MODAL_NONE      equ 0
MODAL_TILES     equ 1
MODAL_OBJS      equ 2
MODAL_MAP       equ 3
MODAL_FILE      equ 4

; Tile picker target
PICK_FOR_ROOM   equ 0
PICK_FOR_MORPHA equ 1
PICK_FOR_MORPHB equ 2

; =============================================================================
; Tomb Select & Gameplay Bridge Hooks
; =============================================================================
ed_hook_sel_draw:
        movea.l orig_base,a1
        adda.l  #O_DRAW_STR,a1
        jsr     (a1)
        movem.l d0-d3/a0-a2,-(sp)
        ; Scan CUSTOM1.TMB..CUSTOM4.TMB once per Tomb Select visit
        tst.b   sel_scanned
        bne.s   .sc_ok
        bsr.w   ed_scan_custom_slots
        st      sel_scanned
.sc_ok:
        ; If any CUSTOM1..4.TMB files exist on disk, draw slot launcher line at y=$b2!
        move.b  custom_avail_mask,d2
        beq.s   .no_slots
        lea     ed_cust_line,a0
        lea     str_cust_pfx(pc),a1
.cpfx:  move.b  (a1)+,(a0)+
        bne.s   .cpfx
        subq.l  #1,a0
        moveq   #0,d3
.cslp:  btst    d3,d2
        beq.s   .csnx
        move.b  #'[',(a0)+
        move.b  #'1',d0
        add.b   d3,d0
        move.b  d0,(a0)+
        move.b  #']',(a0)+
        move.b  #' ',(a0)+
.csnx:  addq.w  #1,d3
        cmpi.w  #4,d3
        blt.s   .cslp
        clr.b   (a0)+
        move.b  #$ff,(a0)
        moveq   #0,d0
        move.w  #$1e,d1
        lea     ed_cust_line,a0
        movea.l orig_base,a1
        adda.l  #O_DRAW_STR,a1
        jsr     (a1)
.no_slots:
        moveq   #0,d0
        move.w  #$be,d1
        lea     str_sel_norm(pc),a0
        tst.b   fast_mode
        beq.s   .dr_go
        lea     str_sel_fast(pc),a0
.dr_go: movea.l orig_base,a1
        adda.l  #O_DRAW_STR,a1
        jsr     (a1)
        movem.l (sp)+,d0-d3/a0-a2
        rts

str_cust_pfx:
        dc.b    " Custom Disk Tombs: ",0
str_sel_norm:
        dc.b    " [E] Editor [C] Custom [F] Mode: Normal",0,$ff
str_sel_fast:
        dc.b    " [E] Editor [C] Custom [F] Mode: Fast  ",0,$ff
        even

; Scan CUSTOM1.TMB .. CUSTOM4.TMB via GEMDOS Fsfirst ($4e) -> custom_avail_mask
ed_scan_custom_slots:
        movem.l d0-d3/a0-a1,-(sp)
        moveq   #0,d3               ; mask
        moveq   #0,d2               ; slot 0..3
.slp:   lea     ed_fname_buf,a0
        move.b  #'C',(a0)+
        move.b  #'U',(a0)+
        move.b  #'S',(a0)+
        move.b  #'T',(a0)+
        move.b  #'O',(a0)+
        move.b  #'M',(a0)+
        move.b  #'1',d0
        add.b   d2,d0
        move.b  d0,(a0)+
        move.b  #'.',(a0)+
        move.b  #'T',(a0)+
        move.b  #'M',(a0)+
        move.b  #'B',(a0)+
        clr.b   (a0)
        clr.w   -(sp)               ; attr = 0
        pea     ed_fname_buf
        move.w  #$4e,-(sp)          ; Fsfirst
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bne.s   .snx
        bset    d2,d3
.snx:   addq.w  #1,d2
        cmpi.w  #4,d2
        blt.s   .slp
        move.b  d3,custom_avail_mask
        movem.l (sp)+,d0-d3/a0-a1
        rts

; Load raw CUSTOM(d0+1).TMB directly into compiled_tomb_buf (d0=0..3) -> d0.l >= 0 ok, < 0 err
ed_load_raw_slot:
        movem.l d1-d7/a0-a3,-(sp)
        addi.b  #'1',d0
        lea     ed_fname_buf,a0
        move.b  #'C',(a0)+
        move.b  #'U',(a0)+
        move.b  #'S',(a0)+
        move.b  #'T',(a0)+
        move.b  #'O',(a0)+
        move.b  #'M',(a0)+
        move.b  d0,(a0)+
        move.b  #'.',(a0)+
        move.b  #'T',(a0)+
        move.b  #'M',(a0)+
        move.b  #'B',(a0)+
        clr.b   (a0)
        clr.w   -(sp)
        pea     ed_fname_buf
        move.w  #$3d,-(sp)          ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi.s   .rerr
        move.w  d0,d7
        pea     compiled_tomb_buf
        move.l  #ED_COMP_MAX,-(sp)
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)          ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d5
        move.w  d7,-(sp)
        move.w  #$3e,-(sp)          ; Fclose
        trap    #1
        addq.l  #4,sp
        cmpi.l  #44,d5
        blt.s   .rerr
        st      has_compiled_tomb
        move.l  d5,d0
        movem.l (sp)+,d1-d7/a0-a3
        rts
.rerr:  moveq   #-1,d0
        movem.l (sp)+,d1-d7/a0-a3
        rts

ed_hook_sel_key:
        cmp.b   #'e',d0
        beq.w   .enter_ed
        cmp.b   #'E',d0
        beq.w   .enter_ed
        cmp.b   #'c',d0
        beq.w   .play_cust
        cmp.b   #'C',d0
        beq.w   .play_cust
        cmp.b   #'f',d0
        beq.w   .tog_fast
        cmp.b   #'F',d0
        beq.w   .tog_fast
        cmp.b   #'h',d0
        beq.w   .tog_hz
        cmp.b   #'H',d0
        beq.w   .tog_hz
        ; Direct CUSTOM1..4.TMB launch via keys '1'..'4'!
        cmp.b   #'1',d0
        bcs.s   .norm
        cmp.b   #'4',d0
        bhi.s   .norm
        sub.b   #'1',d0
        andi.w  #3,d0
        move.b  custom_avail_mask,d1
        btst    d0,d1
        beq.s   .norm
        move.w  d0,-(sp)
        bsr.w   ed_load_raw_slot
        move.w  (sp)+,d1
        tst.l   d0
        bmi.s   .norm
        addq.b  #1,d1
        move.b  d1,custom_camp_slot ; 1..4 -> enables custom campaign auto-advance!
        st      use_custom_tomb
        clr.b   in_test_mode
        addq.l  #4,sp
        movea.l orig_base,a0
        adda.l  #O_SEL_EXIT,a0
        jmp     (a0)
.norm:
        movea.l orig_base,a0
        move.b  O_JOY_STATE(a0),d0
        rts
.tog_fast:
        not.b   fast_mode
        bra.s   .norm
.tog_hz:
        st      sync_toggle_req
        bra.s   .norm
.play_cust:
        tst.b   has_compiled_tomb
        beq.s   .norm
        clr.b   custom_camp_slot
        st      use_custom_tomb
        clr.b   in_test_mode
        addq.l  #4,sp               ; pop hook_sel_key return -> inside Tomb Select
        movea.l orig_base,a0
        adda.l  #O_SEL_EXIT,a0      ; fade out & start custom tomb!
        jmp     (a0)
.enter_ed:
        addq.l  #8,sp               ; pop hook_sel_key ($12cee) + TombSelect ($1271e) -> [outer=$12668]
        bra.w   editor_enter_fresh

ed_hook_level_ptr:
        tst.b   use_custom_tomb
        bne.s   .custom
        movea.l orig_base,a0
        move.w  O_TOMB_IDX(a0),d0
        asl.w   #2,d0
        adda.l  #O_LVL_PTRS,a0
        movea.l 0(a0,d0.w),a6
        rts
.custom:
        lea     compiled_tomb_buf,a6
        ; In Test Room mode, optionally equip Test Gear (1 Bow, 9 Arrows, 2 Keys)
        cmpi.b  #1,in_test_mode
        bne.s   .done
        tst.b   ed_test_gear
        beq.s   .done
        movea.l orig_base,a0
        move.w  #1,O_BOWS_CNT(a0)
        move.w  #9,O_ARROWS_CNT(a0)
        move.w  #2,O_KEYS_CNT(a0)
.done:  rts

ed_hook_check_win:
        movea.l orig_base,a0
        tst.w   O_TOMB_WON(a0)
        beq.w   .not_won
        tst.b   in_test_mode
        bne.w   .test_won

        ; Show Speedrun Tomb-Clear Summary (MM:SS.d, Deaths, Normal/Fast)!
        bsr.w   ed_show_run_summary

        ; Custom tomb campaign? Advance automatically to next existing CUSTOM(n+1)..CUSTOM4.TMB!
        tst.b   use_custom_tomb
        beq.s   .real_win
        moveq   #0,d2
        move.b  custom_camp_slot,d2 ; 1..4 (or 0 if single [C] play)
        beq.s   .cust_end
.nxt_c: cmpi.w  #4,d2
        bge.s   .cust_end
        move.b  custom_avail_mask,d1
        btst    d2,d1               ; bit d2 = CUSTOM(d2+1).TMB
        beq.s   .inc_c
        move.w  d2,d0
        bsr.w   ed_load_raw_slot
        tst.l   d0
        bmi.s   .inc_c
        addq.b  #1,d2
        move.b  d2,custom_camp_slot
        movea.l orig_base,a0
        clr.w   O_TOMB_WON(a0)
        addq.l  #4,sp               ; pop $129e2 -> restart play loop for next custom tomb!
        adda.l  #O_PLAY_START,a0
        jmp     (a0)
.inc_c: addq.w  #1,d2
        bra.s   .nxt_c
.cust_end:
        clr.b   use_custom_tomb
        clr.b   custom_camp_slot
        movea.l orig_base,a0
        move.w  #4,O_TOMB_IDX(a0)   ; treat as final tomb so it exits to victory/hiscore
.real_win:
        moveq   #1,d0               ; Z=0 -> tomb won!
        rts
.not_won:
        moveq   #0,d0               ; Z=1 -> continue tick loop
        rts
.test_won:
        addq.l  #4,sp               ; pop $129e2 -> sp has [outer=$12668]
        bsr.w   disable_ste_scroll
        lea     msg_cleared(pc),a0
        bsr.w   ed_set_msg
        bra.w   editor_resume

; =============================================================================
; Speedrun Tomb-Clear Summary Banner (TIME MM:SS.d, DEATHS NN, NORMAL/FAST)
; =============================================================================
ed_show_run_summary:
        movem.l d0-d7/a0-a5,-(sp)
        bsr.w   disable_ste_scroll
        movea.l orig_base,a5

        ; Clear back screen ($18134) and swap to display cleanly
        movea.l O_SCR_BACK(a5),a0
        move.w  #7999,d0
.cls:   clr.l   (a0)+
        dbra    d0,.cls

        ; Format TIME: MM:SS.d from run_ticks_300 (300 ticks/sec exact!)
        move.l  run_ticks_300,d0
        divu.w  #30,d0              ; tenths of a second (up to 6553.5s = 109 min)
        andi.l  #$ffff,d0
        divu.w  #10,d0              ; low = total_secs, high = tenths (0..9)
        move.l  d0,d1
        swap    d1                  ; d1.w = tenths (0..9)
        andi.l  #$ffff,d0           ; d0 = total_secs
        divu.w  #60,d0              ; low = mins, high = secs (0..59)
        move.w  d0,d2               ; mins
        swap    d0
        move.w  d0,d3               ; secs

        lea     ed_sum_line,a0
        lea     str_sum_t(pc),a1
.ct1:   move.b  (a1)+,(a0)+
        bne.s   .ct1
        subq.l  #1,a0
        ; MM
        andi.l  #$ffff,d2
        divu.w  #10,d2
        addi.b  #'0',d2
        move.b  d2,(a0)+
        swap    d2
        addi.b  #'0',d2
        move.b  d2,(a0)+
        move.b  #':',(a0)+
        ; SS
        andi.l  #$ffff,d3
        divu.w  #10,d3
        addi.b  #'0',d3
        move.b  d3,(a0)+
        swap    d3
        addi.b  #'0',d3
        move.b  d3,(a0)+
        move.b  #'.',(a0)+
        addi.b  #'0',d1
        move.b  d1,(a0)+
        ; "   DEATHS: NN"
        lea     str_sum_d(pc),a1
.ct2:   move.b  (a1)+,(a0)+
        bne.s   .ct2
        subq.l  #1,a0
        moveq   #0,d4
        move.w  run_deaths,d4
        cmpi.w  #99,d4
        bls.s   .d_ok
        moveq   #99,d4
.d_ok:  divu.w  #10,d4
        addi.b  #'0',d4
        move.b  d4,(a0)+
        swap    d4
        addi.b  #'0',d4
        move.b  d4,(a0)+
        clr.b   (a0)+
        move.b  #$ff,(a0)

        ; Draw 4 centered lines onto O_SCR_BACK using Nick's font renderer ($0179c4)
        moveq   #0,d0
        move.w  #56,d1
        lea     str_sum_hdr(pc),a0
        movea.l a5,a1
        adda.l  #O_DRAW_STR,a1
        jsr     (a1)

        moveq   #0,d0
        move.w  #84,d1
        lea     ed_sum_line,a0
        movea.l a5,a1
        adda.l  #O_DRAW_STR,a1
        jsr     (a1)

        moveq   #0,d0
        move.w  #104,d1
        lea     str_sum_mn(pc),a0
        tst.b   fast_mode
        beq.s   .sm_go
        lea     str_sum_mf(pc),a0
.sm_go: movea.l a5,a1
        adda.l  #O_DRAW_STR,a1
        jsr     (a1)

        moveq   #0,d0
        move.w  #140,d1
        lea     str_sum_go(pc),a0
        movea.l a5,a1
        adda.l  #O_DRAW_STR,a1
        jsr     (a1)

        ; Swap screen so summary is visible
        movea.l a5,a1
        adda.l  #O_SWAP_SCR,a1
        jsr     (a1)

        ; Brief 30-VBL debounce, then wait for Fire or Space/Return
        move.l  vbl_count,d7
        addi.l  #30,d7
.w_deb: cmp.l   vbl_count,d7
        bgt.s   .w_deb
.w_go:  btst    #7,O_JOY_STATE(a5)
        bne.s   .w_rel
        move.w  #$ff,-(sp)
        move.w  #$6,-(sp)           ; Crawio
        trap    #1
        addq.l  #4,sp
        tst.w   d0
        beq.s   .w_go
        bra.s   .sum_done
.w_rel: btst    #7,O_JOY_STATE(a5)
        bne.s   .w_rel
.sum_done:
        movem.l (sp)+,d0-d7/a0-a5
        rts

str_sum_hdr: dc.b "            TOMB CLEARED!",0,$ff
str_sum_t:   dc.b "      TIME: ",0
str_sum_d:   dc.b "   DEATHS: ",0
str_sum_mn:  dc.b "          MODE: NORMAL (16.7HZ)",0,$ff
str_sum_mf:  dc.b "          MODE: FAST (25.0HZ)",0,$ff
str_sum_go:  dc.b "     PRESS FIRE OR KEY TO CONTINUE",0,$ff
        even

editor_from_test:
        lea     msg_stopped(pc),a0
        bsr.w   ed_set_msg
        bra.w   editor_resume

editor_from_gameover:
        lea     msg_died(pc),a0
        bsr.w   ed_set_msg
        bra.w   editor_resume

; =============================================================================
; Editor Entry & Main Loop
; =============================================================================
editor_enter_fresh:
        bsr.w   disable_ste_scroll
        tst.b   ed_initialized
        bne.w   editor_resume
        st      ed_initialized
        move.w  #160,ed_mx
        move.w  #96,ed_my
        move.b  #'.',ed_cur_char
        lea     ed_recent_chars,a0
        move.b  #'0',(a0)+
        move.b  #'1',(a0)+
        move.b  #'-',(a0)+
        move.b  #'|',(a0)+
        move.b  #'^',(a0)+
        move.b  #'0',ed_cur_char
        clr.b   ed_mode
        clr.b   ed_layer
        clr.b   ed_modal
        clr.b   ed_show_recent
        clr.w   ed_tile_scroll
        move.w  #-1,ed_sel_obj
        move.b  #1,ed_cur_obj_kind
        clr.b   ed_wire_sw
        move.b  #1,ed_cur_stg
        move.b  #10,ed_cur_sec      ; 10 * 0.5s = 5.0s default
        clr.b   ed_time_sub
        st      ed_test_gear
        move.w  #-1,ed_tp_arm_obj
        move.b  #$ff,ed_clip_valid
        move.b  #$ff,ed_undo_rm_id
        ; Default: load Nick's Tomb 1 right into workspace so user can explore or clear!
        moveq   #0,d0
        bsr.w   ed_load_orig_tomb
        lea     msg_welcome(pc),a0
        bsr.w   ed_set_msg

editor_resume:
        clr.b   in_test_mode
        clr.b   use_custom_tomb
        movea.l orig_base,a5
        clr.w   O_CAM_X(a5)
        clr.w   O_CAM_Y(a5)
        clr.l   O_CHKPT_PTR(a5)
        moveq   #2,d0
        movea.l orig_base,a0
        adda.l  #O_SET_PAL,a0
        jsr     (a0)
        bsr.w   ed_mouse_on

ed_main_loop:
        ; 1. Snapshot mouse & poll keyboard
        bsr.w   ed_poll_inputs

        ; 2. Dispatch input (modal first, else main canvas/bars)
        tst.b   ed_exit_req
        bne.w   ed_do_exit_menu
        cmpi.b  #1,ed_launch_req
        beq.w   ed_do_test_room
        cmpi.b  #2,ed_launch_req
        beq.w   ed_do_play_tomb

        bsr.w   ed_handle_ui

        tst.b   ed_exit_req
        bne.w   ed_do_exit_menu
        cmpi.b  #1,ed_launch_req
        beq.w   ed_do_test_room
        cmpi.b  #2,ed_launch_req
        beq.w   ed_do_play_tomb

        ; 3. Render Editor Frame into O_SCR_BACK ($18134) + cursor + swap!
        bsr.w   ed_render_frame
        move.w  ed_mx,d0
        move.w  ed_my,d1
        bsr.w   ed_draw_cursor

        movea.l orig_base,a0
        adda.l  #O_SWAP_SCR,a0
        jsr     (a0)

        tst.w   ed_msg_timer
        beq.s   ed_main_loop
        subq.w  #1,ed_msg_timer
        bra.s   ed_main_loop

; ---- Exit / Launch Transitions (sp ALWAYS holds [outer=$012668]) ----
ed_do_test_room:
        clr.b   ed_launch_req
        moveq   #10,d0
        bsr.w   ed_draw_progress
        moveq   #1,d0               ; mode 1 = Test Current Room
        bsr.w   ed_compile_tomb
        moveq   #85,d0
        bsr.w   ed_draw_progress
        bsr.w   ed_mouse_off
        move.b  #1,in_test_mode
        st      use_custom_tomb
        movea.l orig_base,a0
        clr.w   O_TOMB_IDX(a0)
        move.w  #1,O_SKIP_SEL(a0)
        adda.l  #O_PLAY_START,a0
        jmp     (a0)

ed_do_play_tomb:
        clr.b   ed_launch_req
        moveq   #10,d0
        bsr.w   ed_draw_progress
        moveq   #0,d0               ; mode 0 = Full Custom Tomb
        bsr.w   ed_compile_tomb
        moveq   #85,d0
        bsr.w   ed_draw_progress
        bsr.w   ed_mouse_off
        move.b  #2,in_test_mode
        st      use_custom_tomb
        movea.l orig_base,a0
        clr.w   O_TOMB_IDX(a0)
        move.w  #1,O_SKIP_SEL(a0)
        adda.l  #O_PLAY_START,a0
        jmp     (a0)

ed_do_exit_menu:
        clr.b   ed_exit_req
        ; Compile current workspace so [C] on Tomb Select plays your latest edits!
        moveq   #0,d0
        bsr.w   ed_compile_tomb
        bsr.w   ed_mouse_off
        clr.b   in_test_mode
        clr.b   use_custom_tomb
        movea.l orig_base,a0
        clr.w   O_SKIP_SEL(a0)
        adda.l  #O_PLAY_LOOP,a0
        jmp     (a0)

; =============================================================================
; IKBD Relative Mouse Driver + Keyboard Polling
; =============================================================================
ed_mouse_on:
        movem.l d0-d2/a0-a2,-(sp)
        move.w  #$22,-(sp)          ; Kbdvbase()
        trap    #14
        addq.l  #2,sp
        movea.l d0,a0
        move.w  sr,d2
        ori.w   #$0700,sr
        move.l  16(a0),ed_old_mousevec
        lea     ed_mouse_isr(pc),a1
        move.l  a1,16(a0)
        clr.b   ed_raw_btn
        clr.b   ed_prev_btn
        clr.b   ed_isr_lclick
        clr.b   ed_isr_rclick
        move.w  d2,sr
        ; Send $08 (IKBD Set Relative Mouse Mode)
        pea     ikbd_cmd_mouse(pc)
        clr.w   -(sp)               ; len-1 = 0 (1 byte)
        move.w  #$19,-(sp)          ; Ikbdws
        trap    #14
        addq.l  #8,sp
        movem.l (sp)+,d0-d2/a0-a2
        rts

ed_mouse_off:
        movem.l d0-d2/a0-a2,-(sp)
        move.w  #$22,-(sp)
        trap    #14
        addq.l  #2,sp
        movea.l d0,a0
        move.w  sr,d2
        ori.w   #$0700,sr
        move.l  ed_old_mousevec,d0
        beq.s   .no_old
        move.l  d0,16(a0)
.no_old:
        move.w  d2,sr
        movea.l orig_base,a0
        clr.b   O_JOY_STATE(a0)
        adda.l  #O_IKBD_JOY,a0      ; restores IKBD $14 joystick mode!
        jsr     (a0)
        movem.l (sp)+,d0-d2/a0-a2
        rts

ikbd_cmd_mouse:
        dc.b    $08,0
        even

; TOS mousevec ISR: a0 -> [hdr ($f8..$fb), dx (s8), dy (s8)]
ed_mouse_isr:
        movem.l d0-d1,-(sp)
        move.b  (a0),d0
        andi.b  #$fc,d0
        cmpi.b  #$f8,d0
        bne.s   .done
        move.b  (a0),d0
        andi.b  #3,d0               ; bit 1 = Left, bit 0 = Right
        move.b  ed_raw_btn,d1
        move.b  d0,ed_raw_btn
        not.b   d1
        and.b   d0,d1               ; newly pressed edge bits!
        btst    #1,d1
        beq.s   .chk_rc
        st      ed_isr_lclick
.chk_rc:
        btst    #0,d1
        beq.s   .mv_x
        st      ed_isr_rclick
.mv_x:  move.b  1(a0),d0
        ext.w   d0
        add.w   ed_mx,d0
        bpl.s   .x0
        moveq   #0,d0
.x0:    cmpi.w  #319,d0
        ble.s   .x1
        move.w  #319,d0
.x1:    move.w  d0,ed_mx
        move.b  2(a0),d0
        ext.w   d0
        add.w   ed_my,d0
        bpl.s   .y0
        moveq   #0,d0
.y0:    cmpi.w  #199,d0
        ble.s   .y1
        move.w  #199,d0
.y1:    move.w  d0,ed_my
.done:  movem.l (sp)+,d0-d1
        rts

ed_poll_inputs:
        clr.b   ed_key_ascii
        clr.b   ed_key_scan

        ; Atomically snapshot ISR-latched button edges + held state
        move.w  sr,d2
        ori.w   #$0700,sr
        move.b  ed_raw_btn,d0
        move.b  ed_isr_lclick,d1
        clr.b   ed_isr_lclick
        move.b  d1,ed_lclick
        move.b  ed_isr_rclick,d1
        clr.b   ed_isr_rclick
        move.b  d1,ed_rclick
        move.w  d2,sr

        move.b  ed_prev_btn,d1
        move.b  d0,ed_prev_btn
        tst.b   ed_lclick
        beq.s   .hl_ok
        bset    #1,d0               ; ensure 1-frame left tap also paints in TILE/TIME mode!
.hl_ok: move.b  d0,ed_btn_held
        ; Poll keyboard via Crawio($ff) — returns (scancode<<16)|ascii in d0.l!
        move.w  #$ff,-(sp)
        move.w  #6,-(sp)
        trap    #1
        addq.l  #4,sp
        tst.l   d0
        beq.s   .no_k
        move.b  d0,ed_key_ascii
        swap    d0
        move.b  d0,ed_key_scan
.no_k:  rts

; =============================================================================
; UI Input & Tool Dispatch
; =============================================================================
ed_handle_ui:
        ; Global keyboard shortcuts
        move.b  ed_key_ascii,d0
        cmpi.b  #'h',d0
        beq.s   .khz
        cmpi.b  #'H',d0
        bne.s   .no_hz
.khz:   st      sync_toggle_req
        rts
.no_hz:
        ; ESC closes any open modal or 5-recent strip
        cmpi.b  #$1b,d0
        bne.s   .no_esc
        tst.b   ed_modal
        beq.s   .esc_rec
        clr.b   ed_modal
        clr.b   ed_pick_target
        rts
.esc_rec:
        clr.b   ed_show_recent
        move.w  #-1,ed_sel_obj
        rts
.no_esc:
        ; If a modal is open, route all clicks/keys to that modal!
        moveq   #0,d1
        move.b  ed_modal,d1
        beq.s   .no_modal
        cmpi.b  #MODAL_TILES,d1
        beq.w   ed_ui_modal_tiles
        cmpi.b  #MODAL_OBJS,d1
        beq.w   ed_ui_modal_objs
        cmpi.b  #MODAL_MAP,d1
        beq.w   ed_ui_modal_map
        cmpi.b  #MODAL_FILE,d1
        beq.w   ed_ui_modal_file
        clr.b   ed_modal
        rts

.no_modal:
        ; Non-modal keyboard shortcuts:
        ; Space = toggle 5-Recent strip, Tab = toggle PRI/ALT, T = Test Room, P = Play Tomb
        ; Arrow scan codes: $48=Up, $50=Down, $4b=Left, $4d=Right (change room!)
        cmpi.b  #' ',d0
        bne.s   .nk_sp
        not.b   ed_show_recent
        rts
.nk_sp:
        cmpi.b  #9,d0               ; Tab -> toggle PRI / ALT
        bne.s   .nk_tab
        eori.b  #1,ed_layer
        rts
.nk_tab:
        cmpi.b  #'t',d0
        beq.s   .go_tr
        cmpi.b  #'T',d0
        bne.s   .nk_tr
.go_tr: move.b  #1,ed_launch_req
        rts
.nk_tr:
        cmpi.b  #'p',d0
        beq.s   .go_pl
        cmpi.b  #'P',d0
        bne.s   .nk_pl
.go_pl: move.b  #2,ed_launch_req
        rts
.nk_pl:
        cmpi.b  #'m',d0
        beq.s   .go_mp
        cmpi.b  #'M',d0
        bne.s   .nk_mp
.go_mp: move.b  #MODAL_MAP,ed_modal
        rts
.nk_mp:
        cmpi.b  #'z',d0
        beq.s   .go_un
        cmpi.b  #'Z',d0
        bne.s   .nk_un
.go_un: bsr.w   ed_undo_room
        rts
.nk_un:
        cmpi.b  #'g',d0
        beq.s   .go_gr
        cmpi.b  #'G',d0
        bne.s   .nk_gr
.go_gr: clr.b   ed_pick_target
        move.b  #MODAL_TILES,ed_modal
        rts
.nk_gr: cmpi.b  #'f',d0
        beq.s   .go_fl
        cmpi.b  #'F',d0
        bne.s   .nk_fl
.go_fl: move.b  #MODAL_FILE,ed_modal
        rts
.nk_fl: cmpi.b  #'o',d0
        beq.s   .go_ob
        cmpi.b  #'O',d0
        bne.s   .nk_ob
.go_ob: cmpi.b  #MODE_OBJ,ed_mode
        beq.s   .go_obm
        move.b  #MODE_OBJ,ed_mode
        rts
.go_obm:move.b  #MODAL_OBJS,ed_modal
        rts
.nk_ob: cmpi.b  #'w',d0
        beq.s   .go_tr2
        cmpi.b  #'W',d0
        bne.s   .nk_tr2
.go_tr2:move.b  #MODE_TRIG,ed_mode
        rts
.nk_tr2:cmpi.b  #'l',d0
        beq.s   .go_tm2
        cmpi.b  #'L',d0
        bne.s   .nk_tm2
.go_tm2:move.b  #MODE_TIME,ed_mode
        rts
.nk_tm2:
        ; 1..5 keys select directly from 5-Recent tiles!
        cmpi.b  #'1',d0
        bcs.s   .nk_num
        cmpi.b  #'5',d0
        bhi.s   .nk_num
        subi.b  #'1',d0
        andi.w  #$ff,d0
        lea     ed_recent_chars,a0
        move.b  0(a0,d0.w),ed_cur_char
        clr.b   ed_mode
        rts
.nk_num:
        ; Arrow keys navigate rooms in the 8x4 world!
        move.b  ed_key_scan,d1
        cmpi.b  #$4b,d1             ; Left
        bne.s   .nk_l
        moveq   #0,d0
        move.b  ed_cur_room,d0
        move.w  d0,d2
        andi.w  #7,d2
        beq.s   .nk_done
        subq.b  #1,ed_cur_room
        move.w  #-1,ed_sel_obj
        rts
.nk_l:  cmpi.b  #$4d,d1             ; Right
        bne.s   .nk_r
        moveq   #0,d0
        move.b  ed_cur_room,d0
        move.w  d0,d2
        andi.w  #7,d2
        cmpi.w  #7,d2
        beq.s   .nk_done
        addq.b  #1,ed_cur_room
        move.w  #-1,ed_sel_obj
        rts
.nk_r:  cmpi.b  #$48,d1             ; Up
        bne.s   .nk_u
        cmpi.b  #8,ed_cur_room
        bcs.s   .nk_done
        subq.b  #8,ed_cur_room
        move.w  #-1,ed_sel_obj
        rts
.nk_u:  cmpi.b  #$50,d1             ; Down
        bne.s   .nk_done
        cmpi.b  #24,ed_cur_room
        bcc.s   .nk_done
        addq.b  #8,ed_cur_room
        move.w  #-1,ed_sel_obj
        rts
.nk_done:

        ; Check bottom command bar click (y >= 192)
        move.w  ed_mx,d0
        move.w  ed_my,d1
        cmpi.w  #192,d1
        bcc.w   ed_ui_bottom_bar

        ; Check floating 5-Recent strip if visible (y in 168..190, x in 32..287)
        tst.b   ed_show_recent
        beq.s   .no_rec_bar
        tst.b   ed_lclick
        beq.s   .no_rec_bar
        cmpi.w  #168,d1
        bcs.s   .no_rec_bar
        cmpi.w  #190,d1
        bhi.s   .no_rec_bar
        cmpi.w  #32,d0
        bcs.s   .no_rec_bar
        cmpi.w  #287,d0
        bhi.s   .no_rec_bar
        bra.w   ed_click_recent_bar
.no_rec_bar:

        ; Dispatch by active mode (TILE / OBJ / TRIG / TIME)
        moveq   #0,d2
        move.b  ed_mode,d2
        beq.w   ed_ui_canvas_tile
        cmpi.b  #MODE_OBJ,d2
        beq.w   ed_ui_canvas_obj
        cmpi.b  #MODE_TRIG,d2
        beq.w   ed_ui_canvas_trig
        bra.w   ed_ui_canvas_time

; ---- Bottom Command Bar (y = 192..199) ----
ed_ui_bottom_bar:
        tst.b   ed_lclick
        beq.w   .ret
        ; x zones:
        ;  0..27  : R:X,Y (World Map)
        ; 28..59  : TILE  (Tile mode / open Tile Grid if already in Tile mode)
        ; 60..87  : 5REC  (toggle 5-Recent strip)
        ; 88..111 : PRI/ALT
        ; 112..139: OBJ   (Obj mode / open Obj Picker if already in Obj mode)
        ; 140..171: TRIG
        ; 172..203: TIME
        ; 204..243: TESTR
        ; 244..279: PLAY
        ; 280..319: FILE
        cmpi.w  #28,d0
        bcs.s   .b_map
        cmpi.w  #60,d0
        bcs.s   .b_tile
        cmpi.w  #88,d0
        bcs.s   .b_rec
        cmpi.w  #112,d0
        bcs.s   .b_lay
        cmpi.w  #140,d0
        bcs.s   .b_obj
        cmpi.w  #172,d0
        bcs.w   .b_trig
        cmpi.w  #204,d0
        bcs.w   .b_time
        cmpi.w  #244,d0
        bcs.w   .b_testr
        cmpi.w  #280,d0
        bcs.w   .b_play
        move.b  #MODAL_FILE,ed_modal
        rts
.b_map:
        move.b  #MODAL_MAP,ed_modal
        rts
.b_tile:
        tst.b   ed_mode
        bne.s   .set_tm
        clr.b   ed_pick_target
        move.b  #MODAL_TILES,ed_modal
        rts
.set_tm:
        clr.b   ed_mode
        move.w  #-1,ed_sel_obj
        rts
.b_rec:
        not.b   ed_show_recent
        rts
.b_lay:
        eori.b  #1,ed_layer
        rts
.b_obj:
        cmpi.b  #MODE_OBJ,ed_mode
        bne.s   .set_om
        move.b  #MODAL_OBJS,ed_modal
        rts
.set_om:
        move.b  #MODE_OBJ,ed_mode
        clr.b   ed_show_recent
        rts
.b_trig:
        move.b  #MODE_TRIG,ed_mode
        clr.b   ed_show_recent
        rts
.b_time:
        move.b  #MODE_TIME,ed_mode
        clr.b   ed_show_recent
        move.w  #-1,ed_sel_obj
        rts
.b_testr:
        move.b  #1,ed_launch_req
        rts
.b_play:
        move.b  #2,ed_launch_req
.ret:   rts

; ---- 5-Recent Floating Strip Click (x in 32..287, y in 168..190) ----
; Tiles sit at x = 48, 80, 112, 144, 176 (5 x 32 = 160 px -> 48..207), [ALL] at 212..259, [X] at 262..283
ed_click_recent_bar:
        cmpi.w  #48,d0
        bcs.s   .done
        cmpi.w  #208,d0
        bcc.s   .btns
        subi.w  #48,d0
        lsr.w   #5,d0               ; 0..4
        lea     ed_recent_chars,a0
        move.b  0(a0,d0.w),ed_cur_char
        clr.b   ed_mode
        rts
.btns:  cmpi.w  #260,d0
        bcc.s   .close
        clr.b   ed_pick_target
        move.b  #MODAL_TILES,ed_modal
        rts
.close: clr.b   ed_show_recent
.done:  rts

; =============================================================================
; Mode 0: TILE Canvas Painting (Left-drag = paint, Right-click = eyedropper/erase)
; =============================================================================
ed_ui_canvas_tile:
        ; Auto-activate room if user paints on an inactive room!
        move.b  ed_btn_held,d2
        andi.b  #3,d2
        beq.w   .ret

        move.w  ed_mx,d0
        lsr.w   #5,d0               ; tx = mx / 32 (0..9)
        move.w  ed_my,d1
        lsr.w   #4,d1               ; ty = my / 16 (0..11)

        moveq   #0,d3
        move.b  ed_cur_room,d3
        lea     ed_room_active,a0
        tst.b   0(a0,d3.w)
        bne.s   .act_ok
        move.b  #1,0(a0,d3.w)
.act_ok:
        mulu.w  #120,d3
        move.w  d1,d4
        mulu.w  #10,d4
        add.w   d0,d4
        add.w   d4,d3               ; offset in ed_pri_tiles / ed_alt_tiles

        lea     ed_pri_tiles,a1
        tst.b   ed_layer
        beq.s   .got_l
        lea     ed_alt_tiles,a1
.got_l:
        btst    #1,ed_btn_held      ; Left held -> paint ed_cur_char!
        beq.s   .chk_r
        move.b  ed_cur_char,d5
        move.b  d5,0(a1,d3.w)
        ; Remember last clicked empty spot for quick Test Room spawn if '.'
        cmpi.b  #'.',d5
        bne.s   .push_r
        move.b  ed_cur_room,ed_room_test_set
        move.b  d0,ed_test_tx
        move.b  d1,ed_test_ty
.push_r:
        move.b  d5,d0
        bsr.w   ed_push_recent
        rts
.chk_r:
        tst.b   ed_rclick           ; Right click: if cell != '.' and != cur, pick (eyedropper), else erase to '.'!
        beq.s   .ret
        move.b  0(a1,d3.w),d5
        cmpi.b  #'.',d5
        beq.s   .set_test_sp
        cmp.b   ed_cur_char,d5
        beq.s   .erase
        move.b  d5,ed_cur_char
        move.b  d5,d0
        bsr.w   ed_push_recent
        lea     msg_picked(pc),a0
        bsr.w   ed_set_msg
        rts
.erase:
        move.b  #'.',0(a1,d3.w)
.set_test_sp:
        ; Right-clicking an empty tile sets the Test Room spawn spot right there!
        move.b  ed_cur_room,ed_room_test_set
        move.b  d0,ed_test_tx
        move.b  d1,ed_test_ty
.ret:   rts

; =============================================================================
; Mode 1: OBJ Mode (Place/Select/Inspect Enemies, Platforms, Containers, Start)
; =============================================================================
ed_ui_canvas_obj:
        tst.b   ed_lclick
        bne.s   .lclk
        tst.b   ed_rclick
        bne.w   .rclk
        rts
.lclk:
        ; If an object is selected, check Inspector Bar first!
        ; Inspector sits at y=0..11 (or y=180..191 if selected object ty < 2)
        move.w  ed_sel_obj,d6
        bmi.s   .click_room
        bsr.w   ed_get_insp_y       ; returns d4 = insp_y0 (0 or 180)
        move.w  ed_my,d1
        cmp.w   d4,d1
        bcs.s   .click_room
        addi.w  #12,d4
        cmp.w   d4,d1
        bcc.s   .click_room
        bra.w   ed_click_obj_inspector

.click_room:
        move.w  ed_mx,d0
        lsr.w   #5,d0               ; tx (0..9)
        move.w  ed_my,d1
        lsr.w   #4,d1               ; ty (0..11)

        ; If armed to pick a Teleporter ('X') destination, set dst_x/dst_y now!
        move.w  ed_tp_arm_obj,d7
        bmi.s   .not_tp_arm
        move.w  #-1,ed_tp_arm_obj
        lsl.w   #5,d7
        lea     ed_objs,a0
        adda.w  d7,a0
        tst.b   (a0)
        beq.s   .not_tp_arm
        cmpi.b  #'X',5(a0)
        bne.s   .not_tp_arm
        moveq   #0,d2
        move.b  ed_cur_room,d2
        move.w  d2,d3
        andi.w  #7,d2
        mulu.w  #320,d2
        move.w  d0,d4
        lsl.w   #5,d4
        add.w   d4,d2               ; dst_x
        move.w  d2,-(sp)
        move.b  (sp)+,8(a0)
        move.b  d2,9(a0)
        lsr.w   #3,d3
        mulu.w  #192,d3
        move.w  d1,d4
        lsl.w   #4,d4
        subq.w  #8,d4
        bpl.s   .tpy_ok
        moveq   #0,d4
.tpy_ok:add.w   d4,d3               ; dst_y
        move.w  d3,-(sp)
        move.b  (sp)+,10(a0)
        move.b  d3,11(a0)
        lea     msg_tp_set(pc),a0
        bsr.w   ed_set_msg
        rts
.not_tp_arm:

        ; Ensure room is active
        moveq   #0,d2
        move.b  ed_cur_room,d2
        lea     ed_room_active,a0
        move.b  #1,0(a0,d2.w)

        ; Did user click an existing object in this room?
        bsr.w   ed_find_obj_at      ; (d0=tx, d1=ty) -> d7 = obj idx or -1
        tst.w   d7
        bmi.s   .place_new
        move.w  d7,ed_sel_obj
        rts

.place_new:
        ; Kind 0 = Ya Salam Tomb Start!
        moveq   #0,d2
        move.b  ed_cur_obj_kind,d2
        bne.s   .not_start
        moveq   #0,d3
        move.b  ed_cur_room,d3
        move.w  d3,d4
        andi.w  #7,d3
        mulu.w  #320,d3
        move.w  d0,d5
        lsl.w   #5,d5
        add.w   d5,d3
        move.w  d3,ed_start_x
        lsr.w   #3,d4
        mulu.w  #192,d4
        move.w  d1,d5
        lsl.w   #4,d5
        subq.w  #8,d5
        bpl.s   .sy_ok
        moveq   #0,d5
.sy_ok: add.w   d5,d4
        move.w  d4,ed_start_y
        move.b  ed_cur_room,ed_room_test_set
        move.b  d0,ed_test_tx
        move.b  d1,ed_test_ty
        lea     msg_start_set(pc),a0
        bsr.w   ed_set_msg
        rts

.not_start:
        bsr.w   ed_create_obj_kind  ; (d0=tx, d1=ty, d2=kind) -> d7 = idx
        move.w  d7,ed_sel_obj
        rts

.rclk:
        move.w  ed_mx,d0
        lsr.w   #5,d0
        move.w  ed_my,d1
        lsr.w   #4,d1
        bsr.w   ed_find_obj_at
        tst.w   d7
        bmi.s   .r_ret
        cmp.w   ed_sel_obj,d7
        bne.s   .del_it
        move.w  #-1,ed_sel_obj
.del_it:
        lsl.w   #5,d7
        lea     ed_objs,a0
        clr.b   0(a0,d7.w)
.r_ret: rts

; ---- Object Inspector Bar Click (d6 = ed_sel_obj) ----
ed_click_obj_inspector:
        move.w  d6,d7
        lsl.w   #5,d7
        lea     ed_objs,a0
        adda.w  d7,a0               ; a0 -> selected obj
        move.w  ed_mx,d0
        ; Far right [DEL] button at x >= 288
        cmpi.w  #288,d0
        bcs.s   .not_del
        clr.b   (a0)
        move.w  #-1,ed_sel_obj
        rts
.not_del:
        move.b  5(a0),d1            ; type char
        cmpi.b  #'M',d1
        beq.w   .insp_patrol
        cmpi.b  #'S',d1
        beq.w   .insp_patrol
        cmpi.b  #'-',d1
        beq.w   .insp_plat
        cmpi.b  #'Q',d1
        beq.w   .insp_slider
        cmpi.b  #'X',d1
        beq.w   .insp_tele
        cmpi.b  #'C',d1
        beq.w   .insp_cont
        cmpi.b  #'U',d1
        beq.w   .insp_door
        cmpi.b  #'{',d1
        beq.w   .insp_trap
        cmpi.b  #'}',d1
        beq.w   .insp_trap
        ; Simple 1-byte value objects ('A', 'H', 'P'): [-] x=40..67, [+] x=68..120
        cmpi.w  #68,d0
        bcs.s   .val_dec
        cmpi.w  #124,d0
        bcc.w   .done
        cmpi.b  #'P',d1
        bne.s   .v_norm
        addq.b  #1,8(a0)
        andi.b  #3,8(a0)            ; 'P' bonus index 0..3
        rts
.v_norm:
        cmpi.b  #99,8(a0)
        bcc.w   .done
        addq.b  #1,8(a0)
        rts
.val_dec:
        cmpi.b  #'P',d1
        bne.s   .vd_norm
        subq.b  #1,8(a0)
        andi.b  #3,8(a0)
        rts
.vd_norm:
        cmpi.b  #1,8(a0)
        bls.w   .done
        subq.b  #1,8(a0)
        rts

; Mummy ('M') / Spitting Snake ('S') inspector zones (4px/char aligned):
; [L-] 0..21 | [L+] 22..45 | [R-] 46..66 | [R+] 67..91 | [SPD] 92..121 | [DIR] 122..151 | [HP+] 152..181 | [FIR] 182..224
.insp_patrol:
        cmpi.w  #22,d0
        bcs.w   .pl_dec
        cmpi.w  #46,d0
        bcs.w   .pl_inc
        cmpi.w  #67,d0
        bcs.w   .pr_dec
        cmpi.w  #92,d0
        bcs.w   .pr_inc
        cmpi.w  #122,d0
        bcs.w   .p_spd
        cmpi.w  #152,d0
        bcs.w   .p_dir
        cmpi.w  #182,d0
        bcs.s   .p_hp
        cmpi.w  #224,d0
        bcc.w   .done
        cmpi.b  #'S',d1
        bne.w   .done
        ; Cycle Snake venom spit period: $10 -> $18 -> $24 -> $38
        addi.b  #8,12(a0)
        andi.b  #$3f,12(a0)
        bne.w   .done
        move.b  #8,12(a0)
        rts
.p_hp:
        ; Cycle HP (extra hits beyond 1): 0 -> 1 -> 2 -> 4 -> 0
        lea     12(a0),a1
        cmpi.b  #'S',d1
        bne.s   .hp_ptr
        lea     13(a0),a1
.hp_ptr:
        addq.b  #1,(a1)
        cmpi.b  #5,(a1)
        bcs.w   .done
        clr.b   (a1)
        rts
.pl_dec:
        tst.b   8(a0)
        beq.w   .done
        subq.b  #1,8(a0)
        rts
.pl_inc:
        cmpi.b  #18,8(a0)
        bcc.w   .done
        addq.b  #1,8(a0)
        rts
.pr_dec:
        tst.b   9(a0)
        beq.w   .done
        subq.b  #1,9(a0)
        rts
.pr_inc:
        cmpi.b  #18,9(a0)
        bcc.w   .done
        addq.b  #1,9(a0)
        rts
.p_spd:
        eori.b  #1,11(a0)
        rts
.p_dir:
        eori.b  #1,10(a0)
        rts

; Moving Platform ('-'): 8(a0)=left, 9(a0)=right, 10(a0)=vx0, 11(a0)=-vx0 (engine swaps 10<->11 at ends!)
.insp_plat:
        cmpi.w  #22,d0
        bcs.s   .pl_dec
        cmpi.w  #46,d0
        bcs.s   .pl_inc
        cmpi.w  #67,d0
        bcs.s   .pr_dec
        cmpi.w  #92,d0
        bcs.s   .pr_inc
        cmpi.w  #122,d0
        bcs.s   .pl_spd
        cmpi.w  #152,d0
        bcc.w   .done
        ; Swap 10(a0) <-> 11(a0) to flip initial travel direction!
        move.b  10(a0),d2
        move.b  11(a0),10(a0)
        move.b  d2,11(a0)
        rts
.pl_spd:
        move.b  10(a0),d2
        bpl.s   .ps_abs
        neg.b   d2
.ps_abs:
        cmpi.b  #1,d2
        bne.s   .ps2
        moveq   #2,d2
        bra.s   .ps_set
.ps2:   cmpi.b  #2,d2
        bne.s   .ps1
        moveq   #4,d2
        bra.s   .ps_set
.ps1:   moveq   #1,d2
.ps_set:
        tst.b   10(a0)
        bmi.s   .ps_neg
        move.b  d2,10(a0)
        neg.b   d2
        move.b  d2,11(a0)
        rts
.ps_neg:
        move.b  d2,11(a0)
        neg.b   d2
        move.b  d2,10(a0)
        rts

; Sliding Block ('Q'): 8(a0)=kind(0=Rock,1=Ice,2=Fire), 9(a0)=bg_tile($18), 10(a0)=vx(-2/0/+2), 11..12(a0)=lifetime
.insp_slider:
        cmpi.w  #88,d0
        bcs.s   .sl_kind
        cmpi.w  #148,d0
        bcs.s   .sl_vx
        cmpi.w  #212,d0
        bcc.w   .done
        ; Toggle lifetime: $ffff (infinite) <-> $0096 (~9s timed)
        cmpi.b  #$ff,11(a0)
        beq.s   .sl_tim
        move.b  #$ff,11(a0)
        move.b  #$ff,12(a0)
        rts
.sl_tim:
        clr.b   11(a0)
        move.b  #$96,12(a0)
        rts
.sl_kind:
        addq.b  #1,8(a0)
        cmpi.b  #3,8(a0)
        bcs.w   .done
        clr.b   8(a0)
        rts
.sl_vx:
        move.b  10(a0),d2
        cmpi.b  #$fe,d2
        bne.s   .sv2
        clr.b   10(a0)
        rts
.sv2:   tst.b   d2
        bne.s   .sv3
        move.b  #2,10(a0)
        rts
.sv3:   move.b  #$fe,10(a0)
        rts

; Teleporter Vortex ('X'): 8..9(a0)=dst_x, 10..11(a0)=dst_y, 12(a0)=reusable(0/1)
.insp_tele:
        cmpi.w  #104,d0
        bcs.s   .tp_arm
        cmpi.w  #204,d0
        bcc.w   .done
        eori.b  #1,12(a0)
        rts
.tp_arm:
        move.w  ed_sel_obj,ed_tp_arm_obj
        lea     msg_tp_arm(pc),a0
        bsr.w   ed_set_msg
        rts

; Key Chest ('C') contents: [NONE] [KEY] [BOW] [ARW] [HGL] [GEM] across x=32..199 (28px each)
.insp_cont:
        cmpi.w  #32,d0
        bcs.w   .done
        cmpi.w  #200,d0
        bcc.w   .done
        subi.w  #32,d0
        divu.w  #28,d0              ; 0..5
        lea     8(a0),a1
        bra.s   .set_drop_payload

; Shootable Sarcophagus ('U'): 8(a0)=HP(0..3), payload at 9(a0); [HP+] at x=204..252
.insp_door:
        cmpi.w  #204,d0
        bcs.s   .ud_drp
        cmpi.w  #256,d0
        bcc.w   .done
        addq.b  #1,8(a0)
        andi.b  #3,8(a0)
        rts
.ud_drp:
        cmpi.w  #32,d0
        bcs.w   .done
        cmpi.w  #200,d0
        bcc.w   .done
        subi.w  #32,d0
        divu.w  #28,d0
        lea     9(a0),a1

.set_drop_payload:
        ; d0.w = 0:NONE, 1:KEY('K'), 2:BOW('B'), 3:ARW('A',3), 4:HGL('H',5), 5:GEM('P',1)
        cmpi.w  #0,d0
        bne.s   .dp1
        move.b  #$fe,(a1)
        moveq   #1,d2
        bra.s   .dp_len
.dp1:   cmpi.w  #1,d0
        bne.s   .dp2
        move.b  #'K',(a1)
        move.b  #$fe,1(a1)
        moveq   #2,d2
        bra.s   .dp_len
.dp2:   cmpi.w  #2,d0
        bne.s   .dp3
        move.b  #'B',(a1)
        move.b  #$fe,1(a1)
        moveq   #2,d2
        bra.s   .dp_len
.dp3:   cmpi.w  #3,d0
        bne.s   .dp4
        move.b  #'A',(a1)
        move.b  #3,1(a1)
        move.b  #$fe,2(a1)
        moveq   #3,d2
        bra.s   .dp_len
.dp4:   cmpi.w  #4,d0
        bne.s   .dp5
        move.b  #'H',(a1)
        move.b  #5,1(a1)
        move.b  #$fe,2(a1)
        moveq   #3,d2
        bra.s   .dp_len
.dp5:   move.b  #'P',(a1)
        move.b  #1,1(a1)
        move.b  #$fe,2(a1)
        moveq   #3,d2
.dp_len:
        cmpi.b  #'U',5(a0)
        bne.s   .dp_set
        addq.w  #1,d2
.dp_set:
        move.w  d2,6(a0)
        rts

; Wall Launcher ('{' / '}'): [PER-] x=0..35, [PER+] x=36..71, [ARROW SPD] x=72..140
.insp_trap:
        cmpi.w  #36,d0
        bcs.s   .tr_dec
        cmpi.w  #72,d0
        bcs.s   .tr_inc
        cmpi.w  #140,d0
        bcc.s   .done
        eori.b  #3,10(a0)           ; toggle arrow speed 1 <-> 2
        bne.s   .done
        move.b  #1,10(a0)
        rts
.tr_dec:
        cmpi.b  #8,9(a0)
        bls.s   .done
        subq.b  #8,9(a0)
        move.b  9(a0),8(a0)
        rts
.tr_inc:
        addi.b  #8,9(a0)
        move.b  9(a0),8(a0)
.done:  rts

; =============================================================================
; Mode 2: TRIG Mode — Visual Switch-to-Trap Wire-Up & Morph Tiles (+)
;   Sub-bar (y=0..11 or 180..191):
;   [+SW] 0..39 | [+TRAP] 40..87 | [A:xx] 88..131 | [B:xx] 132..175 |
;   [1X/CY] 176..223 | [SW:nn] 224..275 | [FREE] 276..319
; =============================================================================
ed_ui_canvas_trig:
        tst.b   ed_lclick
        bne.s   .lclk
        tst.b   ed_rclick
        bne.w   .rclk
        rts
.lclk:
        bsr.w   ed_get_subbar_y     ; d4 = 0 or 180
        move.w  ed_my,d1
        cmp.w   d4,d1
        bcs.w   .room_clk
        addi.w  #12,d4
        cmp.w   d4,d1
        bcc.w   .room_clk

        ; Sub-bar button clicked!
        ; [+SW] 0..31 | [+TRAP] 32..75 | [A:TILE] 76..115 | [B:TILE] 116..155 |
        ; [1X/CY] 156..195 | [SW:nn] 196..255 | [FREE] 256..319
        move.w  ed_mx,d0
        cmpi.w  #32,d0
        bcs.s   .tb_sw
        cmpi.w  #76,d0
        bcs.s   .tb_trap
        cmpi.w  #116,d0
        bcs.s   .tb_picka
        cmpi.w  #156,d0
        bcs.w   .tb_pickb
        cmpi.w  #196,d0
        bcs.w   .tb_mode
        cmpi.w  #256,d0
        bcs.w   .tb_swid
        ; [FREE] -> set selected trap's switch_id = $ff (auto-cycle, no switch!)
        bsr.w   ed_get_sel_ptr
        beq.w   .ret
        cmpi.b  #'+',5(a0)
        bne.s   .fr_lau
        move.b  #$ff,14(a0)
        move.b  #$20,10(a0)
        move.b  #$20,11(a0)
        move.b  #$20,12(a0)
        move.b  #$ff,13(a0)
        rts
.fr_lau:
        cmpi.b  #'{',5(a0)
        beq.s   .fr_l2
        cmpi.b  #'}',5(a0)
        bne.w   .ret
.fr_l2: move.b  #$ff,11(a0)
        rts
.tb_sw:
        clr.b   ed_trig_tool        ; 0 = Place Switch
        rts
.tb_trap:
        move.b  #1,ed_trig_tool     ; 1 = Place Morph Trap (+)
        rts
.tb_picka:
        bsr.w   ed_get_sel_ptr
        beq.w   .ret
        cmpi.b  #'+',5(a0)
        bne.w   .ret
        move.b  #PICK_FOR_MORPHA,ed_pick_target
        move.b  #MODAL_TILES,ed_modal
        rts
.tb_pickb:
        bsr.w   ed_get_sel_ptr
        beq.w   .ret
        cmpi.b  #'+',5(a0)
        bne.w   .ret
        move.b  #PICK_FOR_MORPHB,ed_pick_target
        move.b  #MODAL_TILES,ed_modal
        rts
.tb_mode:
        bsr.w   ed_get_sel_ptr
        beq.w   .ret
        cmpi.b  #'+',5(a0)
        bne.w   .ret
        ; Toggle between 1-shot (t2=$ff: 01 ff 01 01) and Cycling (20 20 20 ff)
        cmpi.b  #$ff,11(a0)
        beq.s   .set_cyc
        move.b  #$01,10(a0)
        move.b  #$ff,11(a0)
        move.b  #$01,12(a0)
        move.b  #$01,13(a0)
        rts
.set_cyc:
        move.b  #$20,10(a0)
        move.b  #$20,11(a0)
        move.b  #$20,12(a0)
        move.b  #$ff,13(a0)
        rts
.tb_swid:
        addq.b  #1,ed_wire_sw
        andi.b  #$1f,ed_wire_sw
        rts

.room_clk:
        move.w  ed_mx,d0
        lsr.w   #5,d0
        move.w  ed_my,d1
        lsr.w   #4,d1
        moveq   #0,d2
        move.b  ed_cur_room,d2
        lea     ed_room_active,a0
        move.b  #1,0(a0,d2.w)

        ; Check if clicking an existing object!
        bsr.w   ed_find_obj_at
        tst.w   d7
        bmi.s   .new_trig_obj

        ; Clicked existing object:
        ; - If it's a Switch ('T' < $fe): select it AND arm ed_wire_sw = its switch_id!
        ; - If it's a Morph Trap ('+') or Launcher ('{'/'}'): select it AND wire it to ed_wire_sw!
        move.w  d7,ed_sel_obj
        lsl.w   #5,d7
        lea     ed_objs,a0
        adda.w  d7,a0
        move.b  5(a0),d2
        cmpi.b  #'T',d2
        bne.s   .chk_link_target
        cmpi.b  #$fe,8(a0)
        bcc.w   .ret
        move.b  8(a0),ed_wire_sw
        lea     msg_sw_armed(pc),a0
        bsr.w   ed_set_msg
        rts
.chk_link_target:
        cmpi.b  #'+',d2
        bne.s   .chk_lau_link
        move.b  ed_wire_sw,14(a0)
        lea     msg_wired(pc),a0
        bsr.w   ed_set_msg
        rts
.chk_lau_link:
        cmpi.b  #'{',d2
        beq.s   .do_ll
        cmpi.b  #'}',d2
        bne.w   .ret
.do_ll: move.b  ed_wire_sw,11(a0)
        lea     msg_wired(pc),a0
        bsr.w   ed_set_msg
        rts

.new_trig_obj:
        tst.b   ed_trig_tool
        bne.s   .place_morph
        ; Place Switch ('T' [ed_wire_sw, $01])
        bsr.w   ed_alloc_obj
        tst.w   d7
        bmi.w   .ret
        move.w  d7,ed_sel_obj
        move.b  #'T',5(a0)
        move.w  #2,6(a0)
        move.b  ed_wire_sw,8(a0)
        move.b  #1,9(a0)
        rts
.place_morph:
        ; Place Morph Trap ('+' [$30, $24, $01, $ff, $01, $01, ed_wire_sw, $00, $ff])
        bsr.w   ed_alloc_obj
        tst.w   d7
        bmi.s   .ret
        move.w  d7,ed_sel_obj
        move.b  #'+',5(a0)
        move.w  #9,6(a0)
        move.b  #$30,8(a0)          ; tileA = Empty ($30)
        move.b  #$24,9(a0)          ; tileB = Spikes Up ($24)
        move.b  #$01,10(a0)
        move.b  #$ff,11(a0)
        move.b  #$01,12(a0)
        move.b  #$01,13(a0)
        move.b  ed_wire_sw,14(a0)
        clr.b   15(a0)
        move.b  #$ff,16(a0)
        rts

.rclk:
        move.w  ed_mx,d0
        lsr.w   #5,d0
        move.w  ed_my,d1
        lsr.w   #4,d1
        bsr.w   ed_find_obj_at
        tst.w   d7
        bmi.s   .ret
        cmp.w   ed_sel_obj,d7
        bne.s   .del2
        move.w  #-1,ed_sel_obj
.del2:  lsl.w   #5,d7
        lea     ed_objs,a0
        clr.b   0(a0,d7.w)
.ret:   rts

; =============================================================================
; Mode 3: TIME Mode — Multi-Stage Timed PRI->ALT Morph Painter & Stage Gates
;   Sub-bar (y=0..11 or 180..191):
;   [S-] 0..23 | STG:nn 24..63 | [S+] 64..87 | [T-] 92..115 | nn.nS 116..159 |
;   [T+] 160..183 | [PAINT] 188..247 | [+GATE] 252..319
; =============================================================================
ed_ui_canvas_time:
        bsr.w   ed_get_subbar_y     ; d4 = 0 or 180
        move.w  ed_my,d1
        tst.b   ed_lclick
        beq.w   .paint_drag
        cmp.w   d4,d1
        bcs.w   .paint_drag
        addi.w  #12,d4
        cmp.w   d4,d1
        bcc.w   .paint_drag

        ; Sub-bar click (4px/char aligned):
        ; [S-] 0..23 | STG..[S+] 24..75 | [T-] 76..103 | ..[T+] 104..147 | [PAINT] 148..199 | [+GATE] 200..319
        move.w  ed_mx,d0
        cmpi.w  #24,d0
        bcs.s   .s_dec
        cmpi.w  #76,d0
        bcs.s   .s_inc
        cmpi.w  #104,d0
        bcs.s   .t_dec
        cmpi.w  #148,d0
        bcs.s   .t_inc
        cmpi.w  #200,d0
        bcs.s   .set_pnt
        move.b  #1,ed_time_sub      ; +GATE
        tst.b   ed_cur_stg
        bne.s   .ret
        move.b  #1,ed_cur_stg       ; gates start stages >= 1
        rts
.set_pnt:
        clr.b   ed_time_sub
        rts
.s_dec:
        tst.b   ed_cur_stg
        beq.s   .ret
        subq.b  #1,ed_cur_stg
        rts
.s_inc:
        cmpi.b  #19,ed_cur_stg
        bcc.s   .ret
        addq.b  #1,ed_cur_stg
        rts
.t_dec:
        cmpi.b  #2,ed_cur_sec
        bls.s   .ret
        subq.b  #2,ed_cur_sec       ; -1.0s
        rts
.t_inc:
        cmpi.b  #120,ed_cur_sec
        bcc.s   .ret
        addq.b  #2,ed_cur_sec       ; +1.0s
.ret:   rts

.paint_drag:
        move.w  ed_mx,d0
        lsr.w   #5,d0               ; tx
        move.w  ed_my,d1
        lsr.w   #4,d1               ; ty

        tst.b   ed_time_sub
        bne.s   .gate_mode

        ; Paint / erase timed morph cell
        move.b  ed_btn_held,d2
        andi.b  #3,d2
        beq.s   .ret
        ; Ignore if cursor is inside sub-bar!
        bsr.w   ed_get_subbar_y
        cmp.w   ed_my,d4
        bhi.s   .ok_p
        addi.w  #12,d4
        cmp.w   ed_my,d4
        bhi.s   .ret
.ok_p:
        moveq   #0,d3
        move.b  ed_cur_room,d3
        lea     ed_room_active,a0
        move.b  #1,0(a0,d3.w)
        mulu.w  #120,d3
        move.w  d1,d4
        mulu.w  #10,d4
        add.w   d0,d4
        add.w   d4,d3
        lea     ed_morph_stg,a0
        lea     ed_morph_sec,a1
        btst    #1,ed_btn_held
        beq.s   .erase_m
        move.b  ed_cur_stg,0(a0,d3.w)
        move.b  ed_cur_sec,0(a1,d3.w)
        rts
.erase_m:
        move.b  #$ff,0(a0,d3.w)
        clr.b   0(a1,d3.w)
        rts

.gate_mode:
        tst.b   ed_lclick
        bne.s   .place_gate
        tst.b   ed_rclick
        beq.w   .ret
        bsr.w   ed_find_obj_at
        tst.w   d7
        bmi.w   .ret
        lsl.w   #5,d7
        lea     ed_objs,a0
        clr.b   0(a0,d7.w)
        rts
.place_gate:
        moveq   #0,d2
        move.b  ed_cur_room,d2
        lea     ed_room_active,a0
        move.b  #1,0(a0,d2.w)
        bsr.w   ed_find_obj_at
        tst.w   d7
        bpl.s   .upd_gate
        bsr.w   ed_alloc_obj
        tst.w   d7
        bmi.w   .ret
        bra.s   .init_gate
.upd_gate:
        lsl.w   #5,d7
        lea     ed_objs,a0
        adda.w  d7,a0
.init_gate:
        move.b  #'T',5(a0)
        move.w  #2,6(a0)
        move.b  #$fe,8(a0)
        move.b  ed_cur_stg,d2
        bne.s   .gs_ok
        moveq   #1,d2
.gs_ok: move.b  d2,9(a0)
        rts

; =============================================================================
; Modals: TILES / OBJS / MAP / FILE
; =============================================================================

; ---- MODAL 1: Scrollable 32x16 Visual Tile Picker ----
; Layout (box x=12..307, y=8..184):
;   5-Recent row: x=32..191 (5 x 32px), y=20..35
;   Main 6x5 scrollable grid: x=32..223 (6 cols x 32px = 192px), y=48..127 (5 rows x 16px = 80px)
;   Scroll buttons: [UP] x=236..295, y=48..79 | [DN] x=236..295, y=96..127 | [CLOSE] x=236..295, y=148..168
ed_ui_modal_tiles:
        ; Keyboard Up/Down also scrolls tile grid!
        cmpi.b  #$48,ed_key_scan
        beq.w   .sc_up
        cmpi.b  #$50,ed_key_scan
        beq.w   .sc_dn
        tst.b   ed_rclick
        bne.w   .close
        tst.b   ed_lclick
        beq.w   .ret

        move.w  ed_mx,d0
        move.w  ed_my,d1

        ; Outside dialog -> close
        cmpi.w  #12,d0
        bcs.w   .close
        cmpi.w  #307,d0
        bhi.w   .close
        cmpi.w  #8,d1
        bcs.w   .close
        cmpi.w  #184,d1
        bhi.w   .close

        ; 1. 5-Recent strip inside modal (x=32..191, y=20..35)
        cmpi.w  #20,d1
        bcs.s   .chk_grid
        cmpi.w  #36,d1
        bcc.s   .chk_grid
        cmpi.w  #32,d0
        bcs.s   .chk_grid
        cmpi.w  #192,d0
        bcc.s   .chk_grid
        subi.w  #32,d0
        lsr.w   #5,d0
        lea     ed_recent_chars,a0
        move.b  0(a0,d0.w),d0
        bra.w   .picked_char

.chk_grid:
        ; 2. 6x5 Tile Grid (x=32..223, y=48..127)
        cmpi.w  #48,d1
        bcs.s   .chk_btns
        cmpi.w  #128,d1
        bcc.s   .chk_btns
        cmpi.w  #32,d0
        bcs.s   .chk_btns
        cmpi.w  #224,d0
        bcc.s   .chk_btns
        subi.w  #32,d0
        lsr.w   #5,d0               ; col 0..5
        subi.w  #48,d1
        lsr.w   #4,d1               ; row 0..4
        add.w   ed_tile_scroll,d1
        mulu.w  #6,d1
        add.w   d0,d1               ; index 0..35
        cmpi.w  #36,d1
        bcc.w   .ret
        add.w   d1,d1
        lea     ed_tile_palette(pc),a0
        move.b  0(a0,d1.w),d0       ; ASCII char
        bra.s   .picked_char

.chk_btns:
        cmpi.w  #236,d0
        bcs.w   .ret
        cmpi.w  #80,d1
        bcs.s   .sc_up
        cmpi.w  #132,d1
        bcs.s   .sc_dn
        cmpi.w  #144,d1
        bcc.s   .close
        rts
.sc_up:
        tst.w   ed_tile_scroll
        beq.s   .ret
        subq.w  #1,ed_tile_scroll
        rts
.sc_dn:
        cmpi.w  #1,ed_tile_scroll   ; 6 total rows - 5 visible = max scroll 1
        bcc.s   .ret
        addq.w  #1,ed_tile_scroll
        rts

.picked_char:
        ; Check if picking for Morph Trap Tile A or Tile B!
        tst.b   ed_pick_target
        bne.s   .pick_for_morph
        move.b  d0,ed_cur_char
        bsr.w   ed_push_recent
        clr.b   ed_mode
        clr.b   ed_modal
        rts
.pick_for_morph:
        ; Convert char -> tile_id (with '.' -> $30 empty air for '+' morphs!)
        cmpi.b  #'.',d0
        bne.s   .lu_tid
        moveq   #$30,d1
        bra.s   .set_mtid
.lu_tid:
        bsr.w   ed_char_to_tid      ; d0=char -> d1=tile_id
.set_mtid:
        bsr.w   ed_get_sel_ptr
        beq.s   .close
        cmpi.b  #PICK_FOR_MORPHA,ed_pick_target
        bne.s   .set_mb
        move.b  d1,8(a0)
        bra.s   .close
.set_mb:
        move.b  d1,9(a0)
.close:
        clr.b   ed_pick_target
        clr.b   ed_modal
.ret:   rts

; ---- MODAL 2: Visual 4x4 Object & Enemy Picker (with live sprite/tile icons!) ----
; Box x=16..303, y=8..186
; 4 cols (x=32, 96, 160, 224; stride 64, width 60 each) x 4 rows (y=22, 62, 102, 142; stride 40, height 38 each)
; Slots 0..14 = object kinds 0..14; Slot 15 (col 3, row 3) = [CLOSE]!
ed_ui_modal_objs:
        tst.b   ed_rclick
        bne.w   .close
        tst.b   ed_lclick
        beq.w   .ret
        move.w  ed_mx,d0
        move.w  ed_my,d1
        cmpi.w  #16,d0
        bcs.w   .close
        cmpi.w  #303,d0
        bhi.w   .close
        cmpi.w  #8,d1
        bcs.s   .close
        cmpi.w  #186,d1
        bhi.s   .close

        cmpi.w  #22,d1
        bcs.s   .ret
        cmpi.w  #182,d1
        bcc.s   .ret
        cmpi.w  #32,d0
        bcs.s   .ret
        cmpi.w  #284,d0
        bcc.s   .ret
        subi.w  #32,d0
        lsr.w   #6,d0               ; col 0..3 (stride 64!)
        cmpi.w  #3,d0
        bhi.s   .ret
        subi.w  #22,d1
        divu.w  #40,d1              ; row 0..3 (stride 40!)
        cmpi.w  #3,d1
        bhi.s   .ret
        lsl.w   #2,d1
        add.w   d0,d1               ; slot 0..15
        cmpi.w  #15,d1
        beq.s   .close              ; slot 15 = [CLOSE]
        move.b  d1,ed_cur_obj_kind
        move.b  #MODE_OBJ,ed_mode
        move.w  #-1,ed_sel_obj
        move.w  #-1,ed_tp_arm_obj
        clr.b   ed_modal
        rts
.close: clr.b   ed_modal
.ret:   rts

; ---- MODAL 3: 8x4 World Room Map ----
; Box x=16..303, y=14..178
; 8x4 grid at x=32..287 (8 cols x 32px = 256px), y=32..127 (4 rows x 24px = 96px)
; Buttons at y=140..164: [ON/OFF] 28..87 | [CLEAR] 92..147 | [COPY] 152..199 | [PASTE] 204..255 | [OK] 260..295
ed_ui_modal_map:
        tst.b   ed_rclick
        bne.w   .close
        tst.b   ed_lclick
        beq.w   .ret
        move.w  ed_mx,d0
        move.w  ed_my,d1
        cmpi.w  #16,d0
        bcs.w   .close
        cmpi.w  #303,d0
        bhi.w   .close
        cmpi.w  #14,d1
        bcs.w   .close
        cmpi.w  #178,d1
        bhi.w   .close

        ; Grid click?
        cmpi.w  #32,d1
        bcs.w   .ret
        cmpi.w  #128,d1
        bcc.s   .map_btns
        cmpi.w  #32,d0
        bcs.w   .ret
        cmpi.w  #288,d0
        bcc.w   .ret
        subi.w  #32,d0
        lsr.w   #5,d0               ; rx 0..7
        subi.w  #32,d1
        divu.w  #24,d1              ; ry 0..3
        lsl.w   #3,d1
        add.w   d0,d1               ; room 0..31
        move.b  d1,ed_cur_room
        move.w  #-1,ed_sel_obj
        clr.b   ed_modal
        rts

.map_btns:
        cmpi.w  #138,d1
        bcs.s   .ret
        cmpi.w  #68,d0
        bcs.s   .tog_rm
        cmpi.w  #108,d0
        bcs.s   .clr_rm
        cmpi.w  #148,d0
        bcs.s   .cpy_rm
        cmpi.w  #196,d0
        bcs.s   .pst_rm
        clr.b   ed_modal
        rts
.tog_rm:
        moveq   #0,d2
        move.b  ed_cur_room,d2
        lea     ed_room_active,a0
        eori.b  #1,0(a0,d2.w)
        rts
.clr_rm:
        moveq   #0,d0
        move.b  ed_cur_room,d0
        bsr.w   ed_clear_single_room
        lea     msg_rm_cleared(pc),a0
        bsr.w   ed_set_msg
        rts
.cpy_rm:
        move.b  ed_cur_room,ed_clip_valid
        lea     msg_copied(pc),a0
        bsr.w   ed_set_msg
        rts
.pst_rm:
        cmpi.b  #$ff,ed_clip_valid
        beq.s   .ret
        bsr.w   ed_paste_room
        lea     msg_pasted(pc),a0
        bsr.w   ed_set_msg
        rts
.close: clr.b   ed_modal
.ret:   rts

; ---- MODAL 4: FILE / PRESETS / SAVE & LOAD / EXIT ----
; Box x=16..303, y=12..182
; Row 1 (y=32..50):  Load Orig Tomb: [T1] 32..67 [T2] 72..107 [T3] 112..147 [T4] 152..187 [T5] 192..227 [NEW] 236..292
; Row 2 (y=68..86):  Save Custom:    [S1] 96..135 [S2] 140..179 [S3] 184..223 [S4] 228..267
; Row 3 (y=96..114): Load Custom:    [L1] 96..135 [L2] 140..179 [L3] 184..223 [L4] 228..267
; Row 4 (y=130..148):[TEST GEAR: ON/OFF] 32..175
; Row 5 (y=156..174):[RESUME EDIT] 32..140   [EXIT TO MENU] 180..292
ed_ui_modal_file:
        tst.b   ed_rclick
        bne.w   .close
        tst.b   ed_lclick
        beq.w   .ret
        move.w  ed_mx,d0
        move.w  ed_my,d1
        cmpi.w  #16,d0
        bcs.w   .close
        cmpi.w  #303,d0
        bhi.w   .close
        cmpi.w  #12,d1
        bcs.w   .close
        cmpi.w  #182,d1
        bhi.w   .close

        ; Row 1: y=32..50 ([T1]..[T5] at x=32..171, 28px each; [NEW BLANK] at x>=176)
        cmpi.w  #32,d1
        bcs.w   .ret
        cmpi.w  #52,d1
        bcc.s   .r2
        cmpi.w  #176,d0
        bcc.s   .new_blank
        cmpi.w  #32,d0
        bcs.w   .ret
        subi.w  #32,d0
        divu.w  #28,d0              ; 0..4
        cmpi.w  #4,d0
        bhi.w   .ret
        bsr.w   ed_load_orig_tomb
        clr.b   ed_modal
        lea     msg_loaded_orig(pc),a0
        bsr.w   ed_set_msg
        rts
.new_blank:
        bsr.w   ed_init_blank_tomb
        clr.b   ed_modal
        lea     msg_new_tomb(pc),a0
        bsr.w   ed_set_msg
        rts

.r2:    ; Row 2: Save Custom (y=68..86, [S1]..[S4] at x=92..219, 32px each)
        cmpi.w  #68,d1
        bcs.w   .ret
        cmpi.w  #88,d1
        bcc.s   .r3
        cmpi.w  #90,d0
        bcs.w   .ret
        cmpi.w  #220,d0
        bcc.w   .ret
        subi.w  #90,d0
        divu.w  #32,d0              ; slot 0..3
        cmpi.w  #3,d0
        bhi.w   .ret
        bsr.w   ed_save_disk_slot
        clr.b   ed_modal
        rts

.r3:    ; Row 3: Load Custom (y=96..114, [L1]..[L4] at x=92..219, 32px each)
        cmpi.w  #96,d1
        bcs.w   .ret
        cmpi.w  #116,d1
        bcc.s   .r4
        cmpi.w  #90,d0
        bcs.w   .ret
        cmpi.w  #220,d0
        bcc.w   .ret
        subi.w  #90,d0
        divu.w  #32,d0              ; slot 0..3
        cmpi.w  #3,d0
        bhi.w   .ret
        bsr.w   ed_load_disk_slot
        clr.b   ed_modal
        rts

.r4:    ; Row 4: Test Gear toggle (left, x<176) & God Mode toggle (right, x>=176) (y=130..148)
        cmpi.w  #130,d1
        bcs.s   .ret
        cmpi.w  #150,d1
        bcc.s   .r5
        cmpi.w  #176,d0
        bcc.s   .tog_god
        not.b   ed_test_gear
        rts
.tog_god:
        not.b   ed_test_god
        rts

.r5:    ; Row 5: Resume / Exit (y=156..174)
        cmpi.w  #154,d1
        bcs.s   .ret
        cmpi.w  #170,d0
        bcs.s   .close
        st      ed_exit_req
.close: clr.b   ed_modal
.ret:   rts

; =============================================================================
; GEMDOS Save / Load CUSTOM1.TMB .. CUSTOM4.TMB
; =============================================================================
ed_save_disk_slot:
        movem.l d0-d7/a0-a6,-(sp)
        addi.b  #'1',d0
        lea     ed_fname_buf,a0
        move.b  #'C',(a0)+
        move.b  #'U',(a0)+
        move.b  #'S',(a0)+
        move.b  #'T',(a0)+
        move.b  #'O',(a0)+
        move.b  #'M',(a0)+
        move.b  d0,(a0)+
        move.b  #'.',(a0)+
        move.b  #'T',(a0)+
        move.b  #'M',(a0)+
        move.b  #'B',(a0)+
        clr.b   (a0)

        moveq   #0,d0
        bsr.w   ed_compile_tomb     ; returns d0.l = compiled byte size!
        move.l  d0,d6

        clr.w   -(sp)               ; attr = 0
        pea     ed_fname_buf
        move.w  #$3c,-(sp)          ; Fcreate
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi.s   .err
        move.w  d0,d7               ; handle

        pea     compiled_tomb_buf
        move.l  d6,-(sp)
        move.w  d7,-(sp)
        move.w  #$40,-(sp)          ; Fwrite
        trap    #1
        lea     12(sp),sp
        move.l  d0,d5

        move.w  d7,-(sp)
        move.w  #$3e,-(sp)          ; Fclose
        trap    #1
        addq.l  #4,sp

        cmp.l   d6,d5
        bne.s   .err
        ; Pre-save sanity check: warn if Start position is in an inactive room!
        moveq   #0,d0
        move.w  ed_start_x,d0
        divu.w  #320,d0
        andi.w  #7,d0
        moveq   #0,d1
        move.w  ed_start_y,d1
        divu.w  #192,d1
        andi.w  #3,d1
        lsl.w   #3,d1
        add.w   d0,d1
        lea     ed_room_active,a0
        tst.b   0(a0,d1.w)
        beq.s   .warn_st
        lea     msg_saved_ok(pc),a0
        bsr.w   ed_set_msg
        bra.s   .done
.warn_st:
        lea     msg_saved_warn(pc),a0
        bsr.w   ed_set_msg
        bra.s   .done
.err:
        lea     msg_disk_err(pc),a0
        bsr.w   ed_set_msg
.done:  movem.l (sp)+,d0-d7/a0-a6
        rts

ed_load_disk_slot:
        movem.l d0-d7/a0-a6,-(sp)
        addi.b  #'1',d0
        lea     ed_fname_buf,a0
        move.b  #'C',(a0)+
        move.b  #'U',(a0)+
        move.b  #'S',(a0)+
        move.b  #'T',(a0)+
        move.b  #'O',(a0)+
        move.b  #'M',(a0)+
        move.b  d0,(a0)+
        move.b  #'.',(a0)+
        move.b  #'T',(a0)+
        move.b  #'M',(a0)+
        move.b  #'B',(a0)+
        clr.b   (a0)

        clr.w   -(sp)               ; mode 0 = read-only
        pea     ed_fname_buf
        move.w  #$3d,-(sp)          ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi.s   .err
        move.w  d0,d7

        pea     compiled_tomb_buf
        move.l  #ED_COMP_MAX,-(sp)
        move.w  d7,-(sp)
        move.w  #$3f,-(sp)          ; Fread
        trap    #1
        lea     12(sp),sp
        move.l  d0,d5

        move.w  d7,-(sp)
        move.w  #$3e,-(sp)          ; Fclose
        trap    #1
        addq.l  #4,sp

        cmpi.l  #44,d5
        blt.s   .err
        st      has_compiled_tomb
        lea     compiled_tomb_buf,a0
        bsr.w   ed_decompile_tomb
        lea     msg_loaded_ok(pc),a0
        bsr.w   ed_set_msg
        bra.s   .done
.err:
        lea     msg_disk_err(pc),a0
        bsr.w   ed_set_msg
.done:  movem.l (sp)+,d0-d7/a0-a6
        rts

; =============================================================================
; Decompiler & Compiler (Lossless 5-Tomb Format <-> Editable Workspace)
; =============================================================================
ed_clear_workspace:
        movem.l d0/a0,-(sp)
        lea     ed_room_active,a0
        moveq   #31,d0
.cr:    clr.b   (a0)+
        dbra    d0,.cr

        lea     ed_pri_tiles,a0
        move.w  #3839,d0
.cp:    move.b  #'.',(a0)+
        dbra    d0,.cp

        lea     ed_alt_tiles,a0
        move.w  #3839,d0
.ca:    move.b  #'.',(a0)+
        dbra    d0,.ca

        lea     ed_morph_stg,a0
        move.w  #3839,d0
.cm:    move.b  #$ff,(a0)+
        dbra    d0,.cm

        lea     ed_morph_sec,a0
        move.w  #3839,d0
.cs:    clr.b   (a0)+
        dbra    d0,.cs

        lea     ed_objs,a0
        move.w  #(ED_MAX_OBJS*ED_OBJ_SIZE)/4-1,d0
.co:    clr.l   (a0)+
        dbra    d0,.co

        move.w  #-1,ed_sel_obj
        move.b  #$ff,ed_room_test_set
        movem.l (sp)+,d0/a0
        rts

ed_init_blank_tomb:
        movem.l d0-d2/a0,-(sp)
        bsr.w   ed_clear_workspace
        move.b  #1,ed_room_active   ; Room (0,0) active
        clr.b   ed_cur_room
        move.w  #64,ed_start_x      ; x = tile 2
        move.w  #152,ed_start_y     ; standing on row 11 floor!
        move.w  #16,ed_timer_param
        ; Put solid ceiling (row 0) and floor (row 11) in Room (0,0)
        lea     ed_pri_tiles,a0
        moveq   #9,d0
.fl:    move.b  #'0',0(a0,d0.w)
        move.b  #'1',110(a0,d0.w)
        dbra    d0,.fl
        movem.l (sp)+,d0-d2/a0
        rts

; =============================================================================
; Room Undo / Redo Snapshot (Z key)
; =============================================================================
ed_snapshot_undo:
        movem.l d0-d1/a0-a3,-(sp)
        moveq   #0,d0
        move.b  ed_cur_room,d0
        move.b  d0,ed_undo_rm_id
        mulu.w  #120,d0
        lea     ed_pri_tiles,a0
        adda.w  d0,a0
        lea     ed_undo_pri,a1
        lea     ed_alt_tiles,a2
        adda.w  d0,a2
        lea     ed_undo_alt,a3
        moveq   #119,d1
.sn1:   move.b  (a0)+,(a1)+
        move.b  (a2)+,(a3)+
        dbra    d1,.sn1
        lea     ed_morph_stg,a0
        adda.w  d0,a0
        lea     ed_undo_stg,a1
        lea     ed_morph_sec,a2
        adda.w  d0,a2
        lea     ed_undo_sec,a3
        moveq   #119,d1
.sn2:   move.b  (a0)+,(a1)+
        move.b  (a2)+,(a3)+
        dbra    d1,.sn2
        movem.l (sp)+,d0-d1/a0-a3
        rts

ed_undo_room:
        movem.l d0-d2/a0-a3,-(sp)
        moveq   #0,d0
        move.b  ed_undo_rm_id,d0
        cmpi.b  #$ff,d0
        beq.s   .u_none
        cmp.b   ed_cur_room,d0
        bne.s   .u_none
        mulu.w  #120,d0
        ; Swap current room <-> undo snapshot (so pressing Z twice acts as Redo!)
        lea     ed_pri_tiles,a0
        adda.w  d0,a0
        lea     ed_undo_pri,a1
        lea     ed_alt_tiles,a2
        adda.w  d0,a2
        lea     ed_undo_alt,a3
        moveq   #119,d1
.sw1:   move.b  (a0),d2
        move.b  (a1),(a0)+
        move.b  d2,(a1)+
        move.b  (a2),d2
        move.b  (a3),(a2)+
        move.b  d2,(a3)+
        dbra    d1,.sw1
        lea     ed_morph_stg,a0
        adda.w  d0,a0
        lea     ed_undo_stg,a1
        lea     ed_morph_sec,a2
        adda.w  d0,a2
        lea     ed_undo_sec,a3
        moveq   #119,d1
.sw2:   move.b  (a0),d2
        move.b  (a1),(a0)+
        move.b  d2,(a1)+
        move.b  (a2),d2
        move.b  (a3),(a2)+
        move.b  d2,(a3)+
        dbra    d1,.sw2
        lea     msg_undo_ok(pc),a0
        bsr.w   ed_set_msg
        movem.l (sp)+,d0-d2/a0-a3
        rts
.u_none:
        lea     msg_undo_none(pc),a0
        bsr.w   ed_set_msg
        movem.l (sp)+,d0-d2/a0-a3
        rts

ed_clear_single_room:
        ; d0.w = room (0..31)
        bsr.w   ed_snapshot_undo
        movem.l d0-d3/a0-a1,-(sp)
        move.w  d0,d2
        mulu.w  #120,d0
        lea     ed_pri_tiles,a0
        adda.w  d0,a0
        lea     ed_alt_tiles,a1
        adda.w  d0,a1
        moveq   #119,d1
.clt:   move.b  #'.',(a0)+
        move.b  #'.',(a1)+
        dbra    d1,.clt
        lea     ed_morph_stg,a0
        adda.w  d0,a0
        moveq   #119,d1
.clm:   move.b  #$ff,(a0)+
        dbra    d1,.clm
        ; Delete objects in room d2
        lea     ed_objs,a0
        move.w  #ED_MAX_OBJS-1,d1
.clo:   tst.b   (a0)
        beq.s   .nxo
        cmp.b   1(a0),d2
        bne.s   .nxo
        clr.b   (a0)
.nxo:   lea     ED_OBJ_SIZE(a0),a0
        dbra    d1,.clo
        move.w  #-1,ed_sel_obj
        movem.l (sp)+,d0-d3/a0-a1
        rts

ed_paste_room:
        bsr.w   ed_snapshot_undo
        movem.l d0-d4/a0-a3,-(sp)
        moveq   #0,d0
        move.b  ed_clip_valid,d0
        moveq   #0,d1
        move.b  ed_cur_room,d1
        cmp.w   d0,d1
        beq.s   .done
        move.w  d1,d0
        bsr.w   ed_clear_single_room
        moveq   #0,d0
        move.b  ed_clip_valid,d0
        moveq   #0,d1
        move.b  ed_cur_room,d1
        lea     ed_room_active,a0
        move.b  #1,0(a0,d1.w)
        mulu.w  #120,d0
        mulu.w  #120,d1
        lea     ed_pri_tiles,a0
        lea     0(a0,d1.w),a1
        adda.w  d0,a0
        lea     ed_alt_tiles,a2
        lea     0(a2,d1.w),a3
        adda.w  d0,a2
        moveq   #119,d2
.cp:    move.b  (a0)+,(a1)+
        move.b  (a2)+,(a3)+
        dbra    d2,.cp
.done:  movem.l (sp)+,d0-d4/a0-a3
        rts

; Load Nick's Original Tomb d0 (0..4) into workspace
ed_load_orig_tomb:
        movem.l d0-d1/a0-a1,-(sp)
        andi.w  #7,d0
        lsl.w   #2,d0
        movea.l orig_base,a1
        adda.l  #O_LVL_PTRS,a1
        movea.l 0(a1,d0.w),a0
        bsr.s   ed_decompile_tomb
        movem.l (sp)+,d0-d1/a0-a1
        rts

; Decompile raw Tomb binary at a0 into ed_tomb workspace
ed_decompile_tomb:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l a0,a6
        bsr.w   ed_clear_workspace

        move.w  (a6)+,d0
        move.w  d0,ed_start_x
        move.w  (a6)+,d1
        move.w  d1,ed_start_y
        addq.l  #4,a6               ; skip cam_max_x, cam_max_y (auto-computed on compile)
        move.w  (a6)+,ed_timer_param

        ; Set initial ed_cur_room to the room containing (start_x, start_y)!
        divu.w  #320,d0             ; rx
        andi.w  #7,d0
        divu.w  #192,d1             ; ry
        andi.w  #3,d1
        lsl.w   #3,d1
        add.w   d0,d1
        move.b  d1,ed_cur_room

        ; Read 32-byte room_grid ('0' / '1')
        lea     ed_room_active,a0
        moveq   #31,d0
.rg:    moveq   #0,d1
        cmpi.b  #'1',(a6)+
        bne.s   .rg_set
        moveq   #1,d1
.rg_set:
        move.b  d1,(a0)+
        dbra    d0,.rg

        ; Parse each active room (0..31)
        lea     ed_objs,a4          ; next free object slot
        moveq   #0,d7               ; room index 0..31
.rm_loop:
        lea     ed_room_active,a0
        tst.b   0(a0,d7.w)
        beq.w   .next_rm

        ; Clear 26-entry anchor position table: ed_anc_pos[0..25] (tx, ty, layer, valid)
        lea     ed_anc_tab,a5
        moveq   #25,d0
.ca_t:  clr.l   (a5)+
        dbra    d0,.ca_t
        lea     ed_anc_tab,a5

        move.w  d7,d0
        mulu.w  #120,d0
        lea     ed_pri_tiles,a1
        adda.w  d0,a1
        lea     ed_alt_tiles,a2
        adda.w  d0,a2

        moveq   #0,d6               ; anchor count in this room
        moveq   #0,d5               ; ty = 0..11
.row_l:
        ; Cols 0..9 -> PRI
        moveq   #0,d4               ; tx = 0..9
.col_p: move.b  (a6)+,d0
        bsr.w   ed_check_is_anchor  ; Z=0 if anchor ('A'..'Z' except 'B','K')
        beq.s   .st_p
        addq.w  #1,d6
        moveq   #0,d1
        move.b  d0,d1
        subi.b  #'A',d1
        lsl.w   #2,d1
        move.b  d4,0(a5,d1.w)       ; tx
        move.b  d5,1(a5,d1.w)       ; ty
        clr.b   2(a5,d1.w)          ; layer = 0 (PRI)
        move.b  #1,3(a5,d1.w)       ; valid
        move.b  #'.',d0
.st_p:  move.b  d0,(a1)+
        addq.w  #1,d4
        cmpi.w  #10,d4
        blt.s   .col_p

        ; Cols 10..19 -> ALT
        moveq   #0,d4               ; tx = 0..9
.col_a: move.b  (a6)+,d0
        bsr.w   ed_check_is_anchor
        beq.s   .st_a
        addq.w  #1,d6
        moveq   #0,d1
        move.b  d0,d1
        subi.b  #'A',d1
        lsl.w   #2,d1
        move.b  d4,0(a5,d1.w)
        move.b  d5,1(a5,d1.w)
        move.b  #1,2(a5,d1.w)       ; layer = 1 (ALT)
        move.b  #1,3(a5,d1.w)
        move.b  #'.',d0
.st_a:  move.b  d0,(a2)+
        addq.w  #1,d4
        cmpi.w  #10,d4
        blt.s   .col_a

        addq.w  #1,d5
        cmpi.w  #12,d5
        blt.s   .row_l

        ; Now read d6 anchor descriptors for room d7
        tst.w   d6
        beq.w   .next_rm
        subq.w  #1,d6
.desc_l:
        moveq   #0,d0
        move.b  (a6)+,d0            ; anchor letter 'A'..'Z'
        move.b  (a6)+,d1            ; type char
        subi.b  #'A',d0
        andi.w  #$1f,d0
        lsl.w   #2,d0

        ; Determine parameter byte length -> d2
        movea.l a6,a3               ; start of params
        bsr.w   ed_measure_desc_params ; (d1=type, a6=stream) -> advances a6, returns d2=plen

        ; Store into ed_objs if room left
        lea     ed_objs+ED_MAX_OBJS*ED_OBJ_SIZE,a0
        cmpa.l  a0,a4
        bcc.s   .nx_d
        tst.b   3(a5,d0.w)
        beq.s   .nx_d
        move.b  #1,0(a4)            ; used = 1
        move.b  d7,1(a4)            ; room
        move.b  0(a5,d0.w),2(a4)    ; tx
        move.b  1(a5,d0.w),3(a4)    ; ty
        move.b  2(a5,d0.w),4(a4)    ; layer
        move.b  d1,5(a4)            ; type
        move.w  d2,6(a4)            ; plen
        tst.w   d2
        beq.s   .adv_o
        cmpi.w  #24,d2
        ble.s   .pl_ok
        moveq   #24,d2
.pl_ok: lea     8(a4),a0
        subq.w  #1,d2
.cp_p:  move.b  (a3)+,(a0)+
        dbra    d2,.cp_p
.adv_o: lea     ED_OBJ_SIZE(a4),a4
.nx_d:  dbra    d6,.desc_l

.next_rm:
        addq.w  #1,d7
        cmpi.w  #32,d7
        blt.w   .rm_loop

        ; Parse Timed Morph Schedule into ed_morph_stg / ed_morph_sec!
        moveq   #0,d6               ; current stage = 0
.ev_loop:
        cmpi.b  #$ff,(a6)
        beq.w   .dec_done
        move.b  (a6)+,d0
        lsl.w   #8,d0
        move.b  (a6)+,d0            ; T (frames)
        cmpi.w  #$7fff,d0
        bne.s   .ev_runs
        addq.w  #1,d6               ; $7fff = stage barrier!
        bra.s   .ev_loop
.ev_runs:
        ; Convert T (frames) -> half-seconds (T / 8), clamped [1..250]
        lsr.w   #3,d0
        bne.s   .t_min
        moveq   #1,d0
.t_min: cmpi.w  #250,d0
        bls.s   .t_max
        move.w  #250,d0
.t_max: move.w  d0,d5               ; d5 = sec_half
        moveq   #0,d7               ; current room
.run_l:
        move.b  (a6)+,d0
        cmpi.b  #$ff,d0
        beq.s   .ev_loop
        btst    #7,d0
        beq.s   .got_len
        ; Room selector: 0x80 | (rx<<4) | ry
        move.b  d0,d1
        andi.w  #3,d1               ; ry
        lsl.w   #3,d1
        lsr.b   #4,d0
        andi.w  #7,d0               ; rx
        add.w   d0,d1
        move.w  d1,d7               ; room = ry*8 + rx
        move.b  (a6)+,d0            ; length - 1
.got_len:
        andi.w  #$ff,d0             ; d0 = len - 1
        moveq   #0,d1
        move.b  (a6)+,d1            ; (tx<<4) | ty
        move.w  d1,d2
        andi.w  #$0f,d2             ; ty
        lsr.w   #4,d1               ; tx
        move.w  d7,d3
        mulu.w  #120,d3
        mulu.w  #10,d2
        add.w   d2,d3
        add.w   d1,d3               ; cell index
        lea     ed_morph_stg,a0
        lea     ed_morph_sec,a1
.set_m: cmpi.w  #3840,d3
        bcc.s   .nx_m
        move.b  d6,0(a0,d3.w)
        move.b  d5,0(a1,d3.w)
.nx_m:  addq.w  #1,d3
        dbra    d0,.set_m
        bra.s   .run_l

.dec_done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; Helper: d0.b = char -> Z=1 if NOT anchor, Z=0 if anchor ('A'..'Z' excluding 'B','K')
ed_check_is_anchor:
        cmpi.b  #'A',d0
        bcs.s   .no
        cmpi.b  #'Z',d0
        bhi.s   .no
        cmpi.b  #'B',d0
        beq.s   .no
        cmpi.b  #'K',d0
        beq.s   .no
        moveq   #1,d1               ; Z=0 (is anchor!)
        rts
.no:    moveq   #0,d1               ; Z=1
        rts

; Helper: d1.b = type, a6 = param stream -> advances a6, returns d2.w = plen
ed_measure_desc_params:
        movea.l a6,a0
        cmpi.b  #'A',d1
        beq.s   .p1
        cmpi.b  #'H',d1
        beq.s   .p1
        cmpi.b  #'P',d1
        beq.s   .p1
        cmpi.b  #'D',d1
        beq.s   .p1
        cmpi.b  #'B',d1
        beq.s   .p0
        cmpi.b  #'K',d1
        beq.s   .p0
        cmpi.b  #'T',d1
        beq.s   .pt
        cmpi.b  #'-',d1
        beq.s   .p4
        cmpi.b  #'+',d1
        beq.s   .p9
        cmpi.b  #'{',d1
        beq.s   .p6
        cmpi.b  #'}',d1
        beq.s   .p6
        cmpi.b  #')',d1
        beq.s   .p12
        cmpi.b  #'(',d1
        beq.s   .p12
        cmpi.b  #'M',d1
        beq.s   .p5
        cmpi.b  #'Q',d1
        beq.s   .p5
        cmpi.b  #'X',d1
        beq.s   .p5
        cmpi.b  #'S',d1
        beq.s   .p6
        cmpi.b  #'U',d1
        beq.s   .pu
        cmpi.b  #'C',d1
        beq.s   .pc
.p0:    moveq   #0,d2
        rts
.p1:    addq.l  #1,a6
        moveq   #1,d2
        rts
.p4:    addq.l  #4,a6
        moveq   #4,d2
        rts
.p5:    addq.l  #5,a6
        moveq   #5,d2
        rts
.p6:    addq.l  #6,a6
        moveq   #6,d2
        rts
.p9:    lea     9(a6),a6
        moveq   #9,d2
        rts
.p12:   lea     12(a6),a6
        moveq   #12,d2
        rts
.pt:    cmpi.b  #$ff,(a6)
        beq.s   .p15
        addq.l  #2,a6
        moveq   #2,d2
        rts
.p15:   lea     15(a6),a6
        moveq   #15,d2
        rts
.pu:    addq.l  #1,a6
.pc:    cmpi.b  #$fe,(a6)+
        bne.s   .pc
        move.l  a6,d2
        sub.l   a0,d2
        rts

; =============================================================================
; Compiler: ed_tomb -> compiled_tomb_buf
;   Input:  d0.w = 0 (Full Tomb) or 1 (Test Current Room)
;   Output: d0.l = total compiled byte count, has_compiled_tomb = $ff
; =============================================================================
ed_compile_tomb:
        movem.l d1-d7/a0-a6,-(sp)
        move.w  d0,d7               ; d7 = is_test_room
        lea     compiled_tomb_buf,a6

        ; Ensure at least 1 room is active (activate ed_cur_room ifTest Room or none active)
        tst.w   d7
        beq.s   .chk_any
        moveq   #0,d0
        move.b  ed_cur_room,d0
        lea     ed_room_active,a0
        move.b  #1,0(a0,d0.w)
.chk_any:
        lea     ed_room_active,a0
        moveq   #0,d0
        moveq   #0,d5               ; max_rx
        moveq   #0,d6               ; max_ry
        moveq   #0,d4               ; active count
.scan_r:
        tst.b   0(a0,d0.w)
        beq.s   .nx_sr
        addq.w  #1,d4
        move.w  d0,d1
        andi.w  #7,d1
        cmp.w   d5,d1
        ble.s   .sr_y
        move.w  d1,d5
.sr_y:  move.w  d0,d1
        lsr.w   #3,d1
        cmp.w   d6,d1
        ble.s   .nx_sr
        move.w  d1,d6
.nx_sr: addq.w  #1,d0
        cmpi.w  #32,d0
        blt.s   .scan_r

        tst.w   d4
        bne.s   .has_r
        moveq   #0,d0
        move.b  ed_cur_room,d0
        move.b  #1,0(a0,d0.w)
        move.w  d0,d5
        andi.w  #7,d5
        move.w  d0,d6
        lsr.w   #3,d6
.has_r:
        ; Determine start_x, start_y
        move.w  ed_start_x,d0
        move.w  ed_start_y,d1
        tst.w   d7
        beq.s   .wr_hdr
        bsr.w   ed_calc_test_room_spawn ; returns d0=sx, d1=sy inside ed_cur_room!

.wr_hdr:
        move.w  d0,(a6)+            ; +0 start_x
        move.w  d1,(a6)+            ; +2 start_y
        mulu.w  #320,d5
        move.w  d5,(a6)+            ; +4 cam_max_x
        mulu.w  #192,d6
        move.w  d6,(a6)+            ; +6 cam_max_y
        move.w  ed_timer_param,d0
        bne.s   .tp_ok
        moveq   #16,d0
.tp_ok: move.w  d0,(a6)+            ; +8 timer_param

        ; +10: 32-byte ASCII room_grid
        lea     ed_room_active,a0
        moveq   #31,d0
.w_rg:  move.b  #'0',d1
        tst.b   (a0)+
        beq.s   .w_rgs
        move.b  #'1',d1
.w_rgs: move.b  d1,(a6)+
        dbra    d0,.w_rg

        ; Emit each active room (240-byte grid + anchor descriptors)
        moveq   #0,d7               ; room 0..31
.crm_loop:
        ; Update progress 10%..34% every 8 rooms
        move.w  d7,d0
        andi.w  #7,d0
        bne.s   .no_rp
        move.w  d7,d0
        mulu.w  #24,d0
        lsr.w   #5,d0
        addi.w  #10,d0
        bsr.w   ed_draw_progress
.no_rp:
        lea     ed_room_active,a0
        tst.b   0(a0,d7.w)
        beq.w   .next_crm

        ; Build 240-byte grid at (a6)
        movea.l a6,a5               ; a5 = start of 240-byte room grid
        move.w  d7,d0
        mulu.w  #120,d0
        lea     ed_pri_tiles,a1
        adda.w  d0,a1
        lea     ed_alt_tiles,a2
        adda.w  d0,a2
        moveq   #11,d1              ; 12 rows
.cp_row:
        moveq   #9,d2
.cp_c1: move.b  (a1)+,(a6)+
        dbra    d2,.cp_c1
        moveq   #9,d2
.cp_c2: move.b  (a2)+,(a6)+
        dbra    d2,.cp_c2
        dbra    d1,.cp_row
        ; Now a6 points right past the 240-byte grid, where descriptors go!

        ; Scan ed_objs for objects in room d7 (up to 24 anchors!)
        lea     ed_objs,a3
        lea     ed_anc_letters(pc),a4
        moveq   #0,d6               ; anchor index 0..23
        move.w  #ED_MAX_OBJS-1,d5
.co_loop:
        tst.b   (a3)
        beq.s   .nx_co
        cmp.b   1(a3),d7
        bne.s   .nx_co
        cmpi.w  #24,d6
        bcc.s   .nx_co

        ; Compute cell offset in 240-byte grid: ty*20 + layer*10 + tx
        moveq   #0,d0
        move.b  3(a3),d0            ; ty
        mulu.w  #20,d0
        tst.b   4(a3)               ; layer
        beq.s   .co_l0
        addi.w  #10,d0
.co_l0: moveq   #0,d1
        move.b  2(a3),d1            ; tx
        add.w   d1,d0

        move.b  0(a4,d6.w),d2       ; anchor letter ('A','C'..'Z')
        move.b  d2,0(a5,d0.w)       ; stamp anchor into room grid!
        addq.w  #1,d6

        ; Emit [anchor][type][params...]
        move.b  d2,(a6)+
        move.b  5(a3),(a6)+
        move.w  6(a3),d1            ; plen
        beq.s   .nx_co
        lea     8(a3),a0
        subq.w  #1,d1
.em_p:  move.b  (a0)+,(a6)+
        dbra    d1,.em_p

.nx_co: lea     ED_OBJ_SIZE(a3),a3
        dbra    d5,.co_loop

.next_crm:
        addq.w  #1,d7
        cmpi.w  #32,d7
        blt.w   .crm_loop

        moveq   #35,d0
        bsr.w   ed_draw_progress

        ; Emit Multi-Stage Timed Morph Schedule (~50x faster via per-stage ed_sec_used[256]!)
        ; Find max stage used across ed_morph_stg and T $fe <stg> gates
        moveq   #-1,d7              ; max_stg (-1 = none)
        lea     ed_morph_stg,a0
        move.w  #3839,d0
.fms1:  move.b  (a0)+,d1
        cmpi.b  #$ff,d1
        beq.s   .fn1
        andi.w  #$ff,d1
        cmp.w   d7,d1
        ble.s   .fn1
        move.w  d1,d7
.fn1:   dbra    d0,.fms1

        lea     ed_objs,a0
        move.w  #ED_MAX_OBJS-1,d0
.fms2:  tst.b   (a0)
        beq.s   .fn2
        cmpi.b  #'T',5(a0)
        bne.s   .fn2
        cmpi.b  #$fe,8(a0)
        bne.s   .fn2
        moveq   #0,d1
        move.b  9(a0),d1
        cmp.w   d7,d1
        ble.s   .fn2
        move.w  d1,d7
.fn2:   lea     ED_OBJ_SIZE(a0),a0
        dbra    d0,.fms2

        tst.w   d7
        bmi.w   .sched_end          ; no timed morphs at all!

        moveq   #0,d6               ; stage = 0 .. d7
.stg_loop:
        ; Live progress update per stage: 35% .. 80%
        move.w  d6,d0
        mulu.w  #45,d0
        move.w  d7,d1
        addq.w  #1,d1
        divu.w  d1,d0
        addi.w  #35,d0
        bsr.w   ed_draw_progress

        ; Clear ed_sec_used[256] and ed_rm_has_stg[32]
        lea     ed_sec_used,a0
        moveq   #63,d0
.csu:   clr.l   (a0)+
        dbra    d0,.csu
        lea     ed_rm_has_stg,a0
        moveq   #7,d0
.crs:   clr.l   (a0)+
        dbra    d0,.crs

        ; Single room-by-room pass (32 x 120 = 3840 cells) marking BOTH active rooms & active timestamps!
        lea     ed_morph_stg,a0
        lea     ed_morph_sec,a1
        lea     ed_sec_used,a2
        lea     ed_rm_has_stg,a3
        moveq   #0,d2               ; room 0..31
        moveq   #0,d1
.bs_rm: moveq   #119,d0
.bsu:   cmp.b   (a0)+,d6
        bne.s   .bsn
        move.b  (a1),d1
        st      0(a2,d1.w)
        st      0(a3,d2.w)
.bsn:   addq.l  #1,a1
        dbra    d0,.bsu
        addq.w  #1,d2
        cmpi.w  #32,d2
        blt.s   .bs_rm

        ; Scan sec = 1..250, ONLY calling ed_emit_stage_sec_event when ed_sec_used[sec] != 0!
        moveq   #1,d5               ; sec = 1..250
.sec_loop:
        lea     ed_sec_used,a0
        tst.b   0(a0,d5.w)
        beq.s   .nx_sec
        bsr.w   ed_emit_stage_sec_event
.nx_sec:
        addq.w  #1,d5
        cmpi.w  #250,d5
        bls.s   .sec_loop

        ; Stage separator $7fff if stage < max_stg
        cmp.w   d7,d6
        bcc.s   .sched_end
        move.b  #$7f,(a6)+
        move.b  #$ff,(a6)+
        addq.w  #1,d6
        bra.w   .stg_loop

.sched_end:
        moveq   #80,d0
        bsr.w   ed_draw_progress
        move.b  #$ff,(a6)+          ; schedule terminator!
        st      has_compiled_tomb
        move.l  a6,d0
        subi.l  #compiled_tomb_buf,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts

ed_anc_letters:
        dc.b    "ACDEFGHIJLMNOPQRSTUVWXYZ"
        even

; Emit single timed event at (d6=stage, d5=sec_half) into (a6) if any matching cells exist
ed_emit_stage_sec_event:
        movem.l d0-d4/d7/a0-a3,-(sp)
        moveq   #0,d4               ; event_started = 0
        moveq   #0,d7               ; room = 0..31
.rm_l:
        lea     ed_rm_has_stg,a0
        tst.b   0(a0,d7.w)
        beq.w   .nx_rm
        lea     ed_room_active,a0
        tst.b   0(a0,d7.w)
        beq.w   .nx_rm

        moveq   #0,d3               ; room_header_emitted = 0
        move.w  d7,d0
        mulu.w  #120,d0
        lea     ed_morph_stg,a1
        adda.w  d0,a1
        lea     ed_morph_sec,a2
        adda.w  d0,a2

        moveq   #0,d2               ; ty = 0..11
.ty_l:  moveq   #0,d1               ; tx = 0..9
.tx_l:  cmpi.w  #10,d1
        bcc.w   .nx_ty
        move.w  d2,d0
        mulu.w  #10,d0
        add.w   d1,d0
        cmp.b   0(a1,d0.w),d6
        bne.s   .no_m
        cmp.b   0(a2,d0.w),d5
        beq.s   .start_run
.no_m:  addq.w  #1,d1
        bra.s   .tx_l

.start_run:
        ; Measure horizontal run length starting at tx=d1
        move.w  d1,-(sp)            ; save run start tx
        moveq   #0,d0               ; len - 1
.cnt_r: addq.w  #1,d1
        cmpi.w  #10,d1
        bcc.s   .got_r
        move.w  d2,a3
        move.l  d0,-(sp)
        move.w  a3,d0
        mulu.w  #10,d0
        add.w   d1,d0
        cmp.b   0(a1,d0.w),d6
        bne.s   .end_r
        cmp.b   0(a2,d0.w),d5
        bne.s   .end_r
        move.l  (sp)+,d0
        addq.w  #1,d0
        bra.s   .cnt_r
.end_r: move.l  (sp)+,d0
.got_r:
        ; Emit timestamp header if first run of event
        tst.w   d4
        bne.s   .ev_ok
        moveq   #1,d4
        move.w  d5,d3
        lsl.w   #3,d3               ; T = sec_half * 8 frames
        move.w  d3,-(sp)
        move.b  (sp)+,(a6)+
        move.b  d3,(a6)+
        moveq   #0,d3
.ev_ok:
        ; Emit room selector byte if first run in this room
        tst.w   d3
        bne.s   .rm_ok
        moveq   #1,d3
        move.w  d7,d3
        andi.w  #7,d3
        lsl.w   #4,d3
        move.w  d7,a3
        move.w  d0,-(sp)
        move.w  a3,d0
        lsr.w   #3,d0
        andi.w  #3,d0
        or.w    d0,d3
        ori.w   #$80,d3
        move.b  d3,(a6)+
        move.w  (sp)+,d0
        moveq   #1,d3
.rm_ok:
        move.b  d0,(a6)+            ; length - 1
        move.w  (sp)+,d0            ; start tx
        lsl.w   #4,d0
        or.w    d2,d0               ; (tx<<4) | ty
        move.b  d0,(a6)+
        bra.w   .tx_l

.nx_ty: addq.w  #1,d2
        cmpi.w  #12,d2
        blt.w   .ty_l
.nx_rm: addq.w  #1,d7
        cmpi.w  #32,d7
        blt.w   .rm_l

        tst.w   d4
        beq.s   .done
        move.b  #$ff,(a6)+          ; end of event!
.done:  movem.l (sp)+,d0-d4/d7/a0-a3
        rts

; Compute safe Test Room spawn (d0=start_x, d1=start_y) inside ed_cur_room
ed_calc_test_room_spawn:
        movem.l d2-d6/a0,-(sp)
        moveq   #0,d2
        move.b  ed_cur_room,d2
        move.w  d2,d3
        andi.w  #7,d2               ; rx
        mulu.w  #320,d2             ; room_px_x
        lsr.w   #3,d3               ; ry
        mulu.w  #192,d3             ; room_px_y

        ; 1. If Tomb Start is ALREADY in ed_cur_room, use exact Tomb Start!
        move.w  ed_start_x,d0
        cmp.w   d2,d0
        bcs.s   .chk_manual
        move.w  d2,d4
        addi.w  #320,d4
        cmp.w   d4,d0
        bcc.s   .chk_manual
        move.w  ed_start_y,d1
        cmp.w   d3,d1
        bcs.s   .chk_manual
        move.w  d3,d4
        addi.w  #192,d4
        cmp.w   d4,d1
        bcs.w   .done

.chk_manual:
        ; 2. If user clicked/erased an empty spot in ed_cur_room, spawn there!
        move.b  ed_cur_room,d0
        cmp.b   ed_room_test_set,d0
        bne.s   .auto_scan
        moveq   #0,d0
        move.b  ed_test_tx,d0
        lsl.w   #5,d0
        add.w   d2,d0
        moveq   #0,d1
        move.b  ed_test_ty,d1
        lsl.w   #4,d1
        subq.w  #8,d1
        bpl.s   .my_ok
        moveq   #0,d1
.my_ok: add.w   d3,d1
        bra.s   .done

.auto_scan:
        ; 3. Scan room bottom-up for an empty '.' tile above a solid floor tile!
        moveq   #0,d0
        move.b  ed_cur_room,d0
        mulu.w  #120,d0
        lea     ed_pri_tiles,a0
        adda.w  d0,a0
        moveq   #10,d5              ; ty = 10 downto 1
.as_y:  moveq   #1,d4               ; tx = 1..8
.as_x:  move.w  d5,d6
        mulu.w  #10,d6
        add.w   d4,d6
        cmpi.b  #'.',0(a0,d6.w)
        bne.s   .as_nx
        move.b  10(a0,d6.w),d0      ; tile below
        cmpi.b  #'0',d0
        beq.s   .found
        cmpi.b  #'1',d0
        beq.s   .found
        cmpi.b  #'-',d0
        beq.s   .found
        cmpi.b  #'~',d0
        beq.s   .found
        cmpi.b  #'#',d0
        beq.s   .found
.as_nx: addq.w  #1,d4
        cmpi.w  #9,d4
        blt.s   .as_x
        subq.w  #1,d5
        bgt.s   .as_y
        ; Fallback center of room
        move.w  d2,d0
        addi.w  #64,d0
        move.w  d3,d1
        addi.w  #136,d1
        bra.s   .done
.found:
        lsl.w   #5,d4
        move.w  d2,d0
        add.w   d4,d0
        lsl.w   #4,d5
        subq.w  #8,d5
        move.w  d3,d1
        add.w   d5,d1
.done:  movem.l (sp)+,d2-d6/a0
        rts

; =============================================================================
; Object Helpers
; =============================================================================
ed_find_obj_at:
        ; Input: d0.w = tx, d1.w = ty -> Output: d7.w = index or -1
        movem.l d2/a0,-(sp)
        move.b  ed_cur_room,d2
        lea     ed_objs,a0
        moveq   #0,d7
.lp:    tst.b   (a0)
        beq.s   .nx
        cmp.b   1(a0),d2
        bne.s   .nx
        cmp.b   2(a0),d0
        bne.s   .nx
        cmp.b   3(a0),d1
        beq.s   .hit
.nx:    lea     ED_OBJ_SIZE(a0),a0
        addq.w  #1,d7
        cmpi.w  #ED_MAX_OBJS,d7
        blt.s   .lp
        moveq   #-1,d7
.hit:   movem.l (sp)+,d2/a0
        rts

ed_alloc_obj:
        ; Input: d0.w = tx, d1.w = ty -> Output: d7.w = index (or -1), a0 = slot ptr
        move.l  d2,-(sp)
        ; Count existing objects in ed_cur_room (cap at 24 per room = Nick's A..Z limit!)
        move.b  ed_cur_room,d2
        lea     ed_objs,a0
        moveq   #0,d7
        move.w  #ED_MAX_OBJS-1,-(sp)
.cnt:   tst.b   (a0)
        beq.s   .cnx
        cmp.b   1(a0),d2
        bne.s   .cnx
        addq.w  #1,d7
.cnx:   lea     ED_OBJ_SIZE(a0),a0
        subq.w  #1,(sp)
        bpl.s   .cnt
        addq.l  #2,sp
        cmpi.w  #24,d7
        bcc.s   .full

        lea     ed_objs,a0
        moveq   #0,d7
.fnd:   tst.b   (a0)
        beq.s   .got
        lea     ED_OBJ_SIZE(a0),a0
        addq.w  #1,d7
        cmpi.w  #ED_MAX_OBJS,d7
        blt.s   .fnd
.full:  moveq   #-1,d7
        move.l  (sp)+,d2
        rts
.got:   ; Zero slot and set header
        move.l  a0,-(sp)
        moveq   #7,d2
.zs:    clr.l   (a0)+
        dbra    d2,.zs
        movea.l (sp)+,a0
        move.b  #1,0(a0)
        move.b  ed_cur_room,1(a0)
        move.b  d0,2(a0)
        move.b  d1,3(a0)
        move.b  ed_layer,4(a0)
        move.l  (sp)+,d2
        rts

ed_create_obj_kind:
        ; d0=tx, d1=ty, d2=kind (1..14) -> returns d7=idx
        bsr.s   ed_alloc_obj
        tst.w   d7
        bmi.w   .ret
        cmpi.w  #1,d2               ; 1: Mummy ('M')
        bne.s   .k2
        move.b  #'M',5(a0)
        move.w  #5,6(a0)
        move.b  #2,8(a0)            ; left 1 tile
        move.b  #2,9(a0)            ; right 1 tile
        rts
.k2:    cmpi.w  #2,d2               ; 2: Spitting Cobra Snake ('S')
        bne.s   .k3
        move.b  #'S',5(a0)
        move.w  #6,6(a0)
        move.b  #2,8(a0)
        move.b  #2,9(a0)
        move.b  #$18,12(a0)         ; venom spit period
        rts
.k3:    cmpi.w  #3,d2               ; 3: Sliding Ice Block ('Q' kind=1, freezes water!)
        bne.s   .k4
        move.b  #'Q',5(a0)
        move.w  #5,6(a0)
        move.b  #1,8(a0)            ; kind 1 = Ice Block (16:$01)
        move.b  #$18,9(a0)          ; bg_tile = $18 (empty air!)
        move.b  #2,10(a0)           ; vx = +2 (slides & bounces!)
        move.b  #$ff,11(a0)         ; lifetime = $ffff (infinite!)
        move.b  #$ff,12(a0)
        rts
.k4:    cmpi.w  #4,d2               ; 4: Sliding Fireball ('Q' kind=2, melts ice!)
        bne.s   .k5
        move.b  #'Q',5(a0)
        move.w  #5,6(a0)
        move.b  #2,8(a0)            ; kind 2 = Fire Block (16:$02)
        move.b  #$18,9(a0)          ; bg_tile = $18
        move.b  #2,10(a0)           ; vx = +2
        move.b  #$ff,11(a0)         ; lifetime = $ffff (infinite!)
        move.b  #$ff,12(a0)
        rts
.k5:    cmpi.w  #5,d2               ; 5: Moving Platform ('-')
        bne.s   .k6
        move.b  #'-',5(a0)
        move.w  #4,6(a0)
        move.b  #4,8(a0)            ; 2 tiles left
        move.b  #4,9(a0)            ; 2 tiles right
        move.b  #$fe,10(a0)         ; vx0 = -2 (engine swaps 10<->11 at patrol ends!)
        move.b  #2,11(a0)           ; vx1 = +2
        rts
.k6:    cmpi.w  #6,d2               ; 6: Teleporter Vortex ('X')
        bne.s   .k7
        move.b  #'X',5(a0)
        move.w  #5,6(a0)
        move.w  ed_start_x,d3
        move.w  d3,-(sp)
        move.b  (sp)+,8(a0)
        move.b  d3,9(a0)
        move.w  ed_start_y,d3
        move.w  d3,-(sp)
        move.b  (sp)+,10(a0)
        move.b  d3,11(a0)
        move.b  #1,12(a0)           ; reusable = 1 by default!
        rts
.k7:    cmpi.w  #7,d2               ; 7: Key Chest ('C' -> opens with Key, drops Key/Bow/etc.)
        bne.s   .k8
        move.b  #'C',5(a0)
        move.w  #3,6(a0)
        move.b  #'A',8(a0)          ; default drop: 5 Arrows
        move.b  #5,9(a0)
        move.b  #$fe,10(a0)
        rts
.k8:    cmpi.w  #8,d2               ; 8: 2-tile Shootable Sarcophagus ('U' -> shatter with Arrows!)
        bne.s   .k9
        move.b  #'U',5(a0)
        move.w  #3,6(a0)
        clr.b   8(a0)               ; HP = 0 (1 arrow hit shatters!)
        move.b  #'K',9(a0)          ; default drop: Key!
        move.b  #$fe,10(a0)
        rts
.k9:    cmpi.w  #9,d2               ; 9: Wall Trap Left ('{')
        bne.s   .k10
        move.b  #'{',5(a0)
        bra.s   .init_lau
.k10:   cmpi.w  #10,d2              ; 10: Wall Trap Right ('}')
        bne.s   .k11
        move.b  #'}',5(a0)
.init_lau:
        move.w  #6,6(a0)
        move.b  #$20,8(a0)
        move.b  #$30,9(a0)
        move.b  #1,10(a0)
        move.b  #$ff,11(a0)
        move.b  #$ff,13(a0)
        rts
.k11:   cmpi.w  #11,d2              ; 11: Arrows ('A')
        bne.s   .k12
        move.b  #'A',5(a0)
        move.w  #1,6(a0)
        move.b  #5,8(a0)
        rts
.k12:   cmpi.w  #12,d2              ; 12: Hourglass ('H')
        bne.s   .k13
        move.b  #'H',5(a0)
        move.w  #1,6(a0)
        move.b  #5,8(a0)
        rts
.k13:   cmpi.w  #13,d2              ; 13: Treasure ('P')
        bne.s   .k14
        move.b  #'P',5(a0)
        move.w  #1,6(a0)
        move.b  #1,8(a0)
        rts
.k14:   ; 14: Checkpoint ('T' $ff ...)
        move.b  #'T',5(a0)
        move.w  #15,6(a0)
        move.b  #$ff,8(a0)
        move.b  #$18,9(a0)
        move.b  #$18,10(a0)
        ; Compute world px, py for checkpoint respawn
        moveq   #0,d3
        move.b  ed_cur_room,d3
        move.w  d3,d4
        andi.w  #7,d3
        mulu.w  #320,d3
        move.w  d0,d5
        lsl.w   #5,d5
        add.w   d5,d3
        move.w  d3,-(sp)
        move.b  (sp)+,11(a0)
        move.b  d3,12(a0)
        lsr.w   #3,d4
        mulu.w  #192,d4
        move.w  d1,d5
        lsl.w   #4,d5
        subq.w  #8,d5
        bpl.s   .cy_ok
        moveq   #0,d5
.cy_ok: add.w   d5,d4
        move.w  d4,-(sp)
        move.b  (sp)+,13(a0)
        move.b  d4,14(a0)
        move.b  #1,15(a0)           ; 1 bow
        move.b  #$80,19(a0)         ; timer hi = $8000
        move.b  ed_cur_stg,21(a0)
.ret:   rts

ed_get_sel_ptr:
        ; Returns a0 = selected obj ptr in current room, Z=1 if none
        move.w  ed_sel_obj,d7
        bmi.s   .none
        lsl.w   #5,d7
        lea     ed_objs,a0
        adda.w  d7,a0
        tst.b   (a0)
        beq.s   .none
        move.b  ed_cur_room,d7
        cmp.b   1(a0),d7
        bne.s   .none
        moveq   #1,d7               ; Z=0
        rts
.none:  move.w  #-1,ed_sel_obj
        moveq   #0,d7               ; Z=1
        rts

ed_get_insp_y:
        ; Returns d4 = 0 (or 180 if selected object is near top rows 0..1)
        moveq   #0,d4
        bsr.s   ed_get_sel_ptr
        beq.s   .r
        cmpi.b  #2,3(a0)
        bcc.s   .r
        move.w  #180,d4
.r:     rts

ed_get_subbar_y:
        ; Bar is 11 px tall (y=0..10), so y=11..15 still maps to ty = y/16 = 0!
        moveq   #0,d4
        rts

ed_push_recent:
        ; d0.b = tile char -> insert at ed_recent_chars[0], shifting down unique entries
        movem.l d1-d2/a0,-(sp)
        lea     ed_recent_chars,a0
        moveq   #4,d1               ; default shift from pos 4
        moveq   #0,d2
.find:  cmp.b   0(a0,d2.w),d0
        beq.s   .found
        addq.w  #1,d2
        cmpi.w  #5,d2
        blt.s   .find
        bra.s   .shift
.found: move.w  d2,d1
.shift: tst.w   d1
        beq.s   .put
.slp:   move.b  -1(a0,d1.w),0(a0,d1.w)
        subq.w  #1,d1
        bne.s   .slp
.put:   move.b  d0,(a0)
        movem.l (sp)+,d1-d2/a0
        rts

ed_char_to_tid:
        ; Input: d0.b = ASCII char -> Output: d1.w = tile_id (0..63)
        move.l  a0,-(sp)
        movea.l orig_base,a0
        move.w  O_CHAR_TAB_CNT(a0),d1
        adda.l  #O_CHAR_TAB,a0
.lp:    cmp.b   (a0),d0
        beq.s   .hit
        addq.l  #2,a0
        dbra    d1,.lp
        moveq   #$18,d1
        movea.l (sp)+,a0
        rts
.hit:   moveq   #0,d1
        move.b  1(a0),d1
        movea.l (sp)+,a0
        rts

ed_set_msg:
        ; a0 = null-terminated string
        movem.l d0/a0-a1,-(sp)
        lea     ed_msg_buf,a1
        moveq   #38,d0
.cp:    move.b  (a0)+,d1
        move.b  d1,(a1)+
        beq.s   .ok
        dbra    d0,.cp
        clr.b   (a1)
.ok:    move.w  #90,ed_msg_timer
        movem.l (sp)+,d0/a0-a1
        rts

; =============================================================================
; Editor Frame Renderer (renders into O_SCR_BACK, 320x200, 160-byte stride)
; =============================================================================
ed_render_frame:
        movem.l d0-d7/a0-a6,-(sp)

        ; 1. Render 10x12 Room Tiles (PRI or ALT)
        moveq   #0,d7
        move.b  ed_cur_room,d7
        lea     ed_room_active,a0
        tst.b   0(a0,d7.w)
        bne.s   .draw_active_rm

        ; Inactive room: fill with dark brick pattern + notice
        moveq   #0,d5
.iy_l:  moveq   #0,d4
.ix_l:  moveq   #$19,d0
        btst    #0,d5
        beq.s   .it_go
        moveq   #$1a,d0
.it_go: move.w  d4,d1
        lsl.w   #5,d1
        move.w  d5,d2
        lsl.w   #4,d2
        bsr.w   ed_blit_tile
        addq.w  #1,d4
        cmpi.w  #10,d4
        blt.s   .ix_l
        addq.w  #1,d5
        cmpi.w  #12,d5
        blt.s   .iy_l

        move.w  #68,d0
        move.w  #84,d1
        move.w  #252,d2
        move.w  #106,d3
        moveq   #0,d4
        moveq   #7,d5
        bsr.w   ed_box
        lea     str_inact_rm(pc),a0
        move.w  #76,d0
        move.w  #92,d1
        moveq   #15,d2
        bsr.w   ed_print
        bra.w   .after_objs

.draw_active_rm:
        mulu.w  #120,d7
        lea     ed_pri_tiles,a3
        tst.b   ed_layer
        beq.s   .got_tl
        lea     ed_alt_tiles,a3
.got_tl:
        adda.w  d7,a3

        moveq   #0,d5               ; ty 0..11
.ry_l:  moveq   #0,d4               ; tx 0..9
.rx_l:  move.b  (a3)+,d0
        bsr.w   ed_char_to_tid      ; -> d1 = tile_id
        move.w  d1,d0
        move.w  d4,d1
        lsl.w   #5,d1
        move.w  d5,d2
        lsl.w   #4,d2
        bsr.w   ed_blit_tile
        addq.w  #1,d4
        cmpi.w  #10,d4
        blt.s   .rx_l
        addq.w  #1,d5
        cmpi.w  #12,d5
        blt.s   .ry_l

        ; 2. Draw Timed Morph cell overlays (always bright in TIME mode, subtle ticks otherwise)
        bsr.w   ed_render_morph_overlays

        ; 3. Draw Objects, Sprites, Patrol Bars & Switch Wires in current room!
        bsr.w   ed_render_room_objs

        ; 4. Draw Ya Salam Tomb Start if in current room!
        bsr.w   ed_render_start_marker

.after_objs:
        ; 5. Draw Hover Tile Cursor Box (when no modal open & y < 192)
        tst.b   ed_modal
        bne.s   .skip_hov
        cmpi.w  #192,ed_my
        bcc.s   .skip_hov
        move.w  ed_mx,d0
        andi.w  #$ffe0,d0
        move.w  ed_my,d1
        andi.w  #$fff0,d1
        move.w  d0,d2
        addi.w  #31,d2
        move.w  d1,d3
        addi.w  #15,d3
        moveq   #5,d4               ; subtle grey cell outline
        bsr.w   ed_frame_rect
.skip_hov:

        ; 6. Mode-specific Inspector / Sub-bar (OBJ / TRIG / TIME)
        tst.b   ed_modal
        bne.s   .skip_sub
        cmpi.b  #MODE_OBJ,ed_mode
        bne.s   .chk_st
        bsr.w   ed_render_obj_inspector
        bra.s   .skip_sub
.chk_st:
        cmpi.b  #MODE_TRIG,ed_mode
        bne.s   .chk_tm
        bsr.w   ed_render_trig_bar
        bra.s   .skip_sub
.chk_tm:
        cmpi.b  #MODE_TIME,ed_mode
        bne.s   .skip_sub
        bsr.w   ed_render_time_bar
.skip_sub:

        ; 7. Floating 5-Recent Tiles Strip (if toggled on & no modal)
        tst.b   ed_modal
        bne.s   .skip_rec
        tst.b   ed_show_recent
        beq.s   .skip_rec
        bsr.w   ed_render_recent_bar
.skip_rec:

        ; 8. Status Toast Message (if ed_msg_timer > 0 & no modal) — top center y=14..23
        tst.b   ed_modal
        bne.s   .skip_msg
        tst.w   ed_msg_timer
        beq.s   .skip_msg
        move.w  #56,d0
        move.w  #14,d1
        move.w  #264,d2
        move.w  #23,d3
        moveq   #0,d4
        moveq   #6,d5
        bsr.w   ed_box
        lea     ed_msg_buf,a0
        move.w  #62,d0
        move.w  #16,d1
        moveq   #7,d2
        bsr.w   ed_print
.skip_msg:

        ; 9. Always-visible 8-px Bottom Command Bar (y = 192..199)
        bsr.w   ed_render_bottom_bar

        ; 10. Active Modal Overlay (TILES / OBJS / MAP / FILE)
        moveq   #0,d0
        move.b  ed_modal,d0
        beq.s   .done
        cmpi.b  #MODAL_TILES,d0
        bne.s   .m2
        bsr.w   ed_render_modal_tiles
        bra.s   .done
.m2:    cmpi.b  #MODAL_OBJS,d0
        bne.s   .m3
        bsr.w   ed_render_modal_objs
        bra.s   .done
.m3:    cmpi.b  #MODAL_MAP,d0
        bne.s   .m4
        bsr.w   ed_render_modal_map
        bra.s   .done
.m4:    bsr.w   ed_render_modal_file
.done:
        movem.l (sp)+,d0-d7/a0-a6
        rts

; ---- Render Timed Morph Overlays ----
ed_render_morph_overlays:
        movem.l d0-d7/a0-a2,-(sp)
        moveq   #0,d7
        move.b  ed_cur_room,d7
        mulu.w  #120,d7
        lea     ed_morph_stg,a1
        adda.w  d7,a1
        lea     ed_morph_sec,a2
        adda.w  d7,a2
        moveq   #0,d5               ; ty
.my_l:  moveq   #0,d4               ; tx
.mx_l:  move.b  (a1)+,d6            ; stg
        move.b  (a2)+,d7            ; sec_half
        cmpi.b  #$ff,d6
        beq.w   .mnx
        move.w  d4,d0
        lsl.w   #5,d0
        move.w  d5,d1
        lsl.w   #4,d1
        cmpi.b  #MODE_TIME,ed_mode
        beq.s   .full_m
        ; Subtle cyan corner tick in other modes
        move.w  d0,d2
        addq.w  #3,d2
        move.w  d1,d3
        addq.w  #3,d3
        move.l  d4,-(sp)
        moveq   #8,d4
        bsr.w   ed_fill_rect
        move.l  (sp)+,d4
        bra.s   .mnx
.full_m:
        movem.l d4-d5,-(sp)
        move.w  d0,d2
        addi.w  #31,d2
        move.w  d1,d3
        addi.w  #15,d3
        moveq   #8,d4
        bsr.w   ed_frame_rect
        ; Badge "S:SS" inside tile
        move.w  d0,d2
        addi.w  #21,d2
        move.w  d1,d3
        addq.w  #7,d3
        addq.w  #1,d0
        addq.w  #1,d1
        moveq   #0,d4
        bsr.w   ed_fill_rect
        ; Format stage:sec
        lea     ed_tmp_str,a0
        moveq   #0,d2
        move.b  d6,d2
        divu.w  #10,d2
        swap    d2
        addi.b  #'0',d2
        move.b  d2,(a0)+
        move.b  #':',(a0)+
        moveq   #0,d2
        move.b  d7,d2
        lsr.w   #1,d2               ; whole seconds
        bsr.w   ed_fmt_dec2
        clr.b   (a0)
        lea     ed_tmp_str,a0
        addq.w  #1,d0
        moveq   #7,d2
        bsr.w   ed_print
        movem.l (sp)+,d4-d5
.mnx:   addq.w  #1,d4
        cmpi.w  #10,d4
        blt.w   .mx_l
        addq.w  #1,d5
        cmpi.w  #12,d5
        blt.w   .my_l
        movem.l (sp)+,d0-d7/a0-a2
        rts

; ---- Render Room Objects, Sprites, Patrol Spans & Switch Wires ----
ed_render_room_objs:
        movem.l d0-d7/a0-a6,-(sp)

        ; Pass 1 (in TRIG mode): draw Bresenham wire lines from every Switch ('T'<$fe)
        ; in this room to every '+' / '{' / '}' in this room with matching switch_id!
        cmpi.b  #MODE_TRIG,ed_mode
        bne.w   .pass_objs
        lea     ed_objs,a3
        move.w  #ED_MAX_OBJS-1,d7
.w_s1:  tst.b   (a3)
        beq.w   .w_nx1
        move.b  ed_cur_room,d0
        cmp.b   1(a3),d0
        bne.w   .w_nx1
        cmpi.b  #'T',5(a3)
        bne.w   .w_nx1
        move.b  8(a3),d6            ; switch_id
        cmpi.b  #$fe,d6
        bcc.w   .w_nx1
        ; Switch center (x0, y0)
        moveq   #0,d4
        move.b  2(a3),d4
        lsl.w   #5,d4
        addi.w  #16,d4              ; x0
        moveq   #0,d5
        move.b  3(a3),d5
        lsl.w   #4,d5
        addq.w  #8,d5               ; y0

        lea     ed_objs,a4
        move.w  #ED_MAX_OBJS-1,d3
.w_s2:  tst.b   (a4)
        beq.s   .w_nx2
        move.b  ed_cur_room,d0
        cmp.b   1(a4),d0
        bne.s   .w_nx2
        move.b  5(a4),d0
        cmpi.b  #'+',d0
        bne.s   .w_cl
        cmp.b   14(a4),d6
        beq.s   .w_line
        bra.s   .w_nx2
.w_cl:  cmpi.b  #'{',d0
        beq.s   .w_cl2
        cmpi.b  #'}',d0
        bne.s   .w_nx2
.w_cl2: cmp.b   11(a4),d6
        bne.s   .w_nx2
.w_line:
        movem.l d3/d6-d7,-(sp)
        move.w  d4,d0
        move.w  d5,d1
        moveq   #0,d2
        move.b  2(a4),d2
        lsl.w   #5,d2
        addi.w  #16,d2
        moveq   #0,d3
        move.b  3(a4),d3
        lsl.w   #4,d3
        addq.w  #8,d3
        moveq   #6,d4               ; orange wire (yellow if armed!)
        cmp.b   ed_wire_sw,d6
        bne.s   .wl_go
        moveq   #7,d4
.wl_go: bsr.w   ed_draw_line
        movem.l (sp)+,d3/d6-d7
        ; Restore d4,d5 switch center
        moveq   #0,d4
        move.b  2(a3),d4
        lsl.w   #5,d4
        addi.w  #16,d4
        moveq   #0,d5
        move.b  3(a3),d5
        lsl.w   #4,d5
        addq.w  #8,d5
.w_nx2: lea     ED_OBJ_SIZE(a4),a4
        dbra    d3,.w_s2
.w_nx1: lea     ED_OBJ_SIZE(a3),a3
        dbra    d7,.w_s1

.pass_objs:
        ; Pass 2: Draw each object in ed_cur_room
        lea     ed_objs,a3
        moveq   #0,d6               ; obj index
.o_lp:  tst.b   (a3)
        beq.w   .o_nx
        move.b  ed_cur_room,d0
        cmp.b   1(a3),d0
        bne.w   .o_nx

        moveq   #0,d4
        move.b  2(a3),d4
        lsl.w   #5,d4               ; px = tx * 32
        moveq   #0,d5
        move.b  3(a3),d5
        lsl.w   #4,d5               ; py = ty * 16

        move.b  5(a3),d0            ; type
        cmpi.b  #'M',d0
        beq.s   .dr_mummy
        cmpi.b  #'S',d0
        beq.w   .dr_snake
        cmpi.b  #'Q',d0
        beq.w   .dr_slider
        cmpi.b  #'X',d0
        beq.w   .dr_tele
        cmpi.b  #'-',d0
        beq.w   .dr_plat
        cmpi.b  #'U',d0
        beq.w   .dr_door
        cmpi.b  #'C',d0
        beq.w   .dr_chest
        cmpi.b  #'A',d0
        beq.w   .dr_arw
        cmpi.b  #'H',d0
        beq.w   .dr_hgl
        cmpi.b  #'P',d0
        beq.w   .dr_trs
        cmpi.b  #'{',d0
        beq.w   .dr_laul
        cmpi.b  #'}',d0
        beq.w   .dr_laur
        cmpi.b  #'+',d0
        beq.w   .dr_morph
        cmpi.b  #'T',d0
        beq.w   .dr_trig
        bra.w   .chk_sel

.dr_mummy:
        bsr.w   ed_draw_patrol_span
        moveq   #$1c,d0             ; facing right
        tst.b   10(a3)
        beq.s   .md_ok
        moveq   #$20,d0             ; facing left!
.md_ok: move.w  d4,d1
        move.w  d5,d2
        subq.w  #8,d2
        bpl.s   .my_p
        moveq   #0,d2
.my_p:  bsr.w   ed_draw_spr24_a
        bra.w   .chk_sel

.dr_snake:
        bsr.w   ed_draw_patrol_span
        moveq   #$24,d0             ; Cobra Snake facing right
        tst.b   10(a3)
        beq.s   .sd_ok
        moveq   #$28,d0             ; Cobra Snake facing left!
.sd_ok: move.w  d4,d1
        move.w  d5,d2
        subq.w  #8,d2
        bpl.s   .sy_p
        moveq   #0,d2
.sy_p:  bsr.w   ed_draw_spr24_a
        bra.w   .chk_sel

.dr_slider:
        ; 'Q' Sliding Block: 8(a3) = 0 (Rock 16:$00), 1 (Ice 16:$01), 2 (Fire 16:$02)
        moveq   #0,d0
        move.b  8(a3),d0
        cmpi.w  #2,d0
        bls.s   .sl_ok
        moveq   #1,d0
.sl_ok: move.w  d4,d1
        move.w  d5,d2
        bsr.w   ed_draw_spr16
        bra.w   .chk_sel

.dr_tele:
        ; 'X' Teleporter Vortex: 16:$03 + cyan wire if destination is in current room!
        moveq   #3,d0
        move.w  d4,d1
        move.w  d5,d2
        bsr.w   ed_draw_spr16
        ; Check if dst (8..11(a3)) lies inside ed_cur_room
        movem.l d4-d6,-(sp)
        moveq   #0,d0
        move.b  ed_cur_room,d0
        move.w  d0,d1
        andi.w  #7,d0
        mulu.w  #320,d0             ; room_x0
        lsr.w   #3,d1
        mulu.w  #192,d1             ; room_y0
        move.b  8(a3),d2
        lsl.w   #8,d2
        move.b  9(a3),d2            ; dst_x
        sub.w   d0,d2
        bmi.s   .tp_done
        cmpi.w  #319,d2
        bhi.s   .tp_done
        move.b  10(a3),d3
        lsl.w   #8,d3
        move.b  11(a3),d3           ; dst_y
        sub.w   d1,d3
        bmi.s   .tp_done
        cmpi.w  #191,d3
        bhi.s   .tp_done
        addi.w  #12,d2
        addi.w  #12,d3
        move.w  d4,d0
        addi.w  #16,d0
        move.w  d5,d1
        addq.w  #8,d1
        moveq   #8,d4               ; cyan teleport destination beam!
        bsr.w   ed_draw_line
.tp_done:
        movem.l (sp)+,d4-d6
        bra.w   .chk_sel

.dr_plat:
        bsr.w   ed_draw_patrol_span
        moveq   #0,d0
        move.w  d4,d1
        move.w  d5,d2
        bsr.w   ed_draw_spr16
        bra.w   .chk_sel

.dr_door:
        moveq   #$2a,d0
        move.w  d4,d1
        move.w  d5,d2
        bsr.w   ed_blit_tile
        cmpi.w  #16,d5
        bcs.w   .chk_sel
        moveq   #$2b,d0
        move.w  d4,d1
        move.w  d5,d2
        subi.w  #16,d2
        bsr.w   ed_blit_tile
        bra.w   .chk_sel

.dr_chest:
        moveq   #$2c,d0
        move.w  d4,d1
        move.w  d5,d2
        bsr.w   ed_blit_tile
        bra.w   .chk_sel

.dr_arw:
        moveq   #$29,d0
        move.w  d4,d1
        move.w  d5,d2
        bsr.w   ed_blit_tile
        bra.w   .chk_sel

.dr_hgl:
        moveq   #$2e,d0
        move.w  d4,d1
        move.w  d5,d2
        bsr.w   ed_blit_tile
        bra.w   .chk_sel

.dr_trs:
        moveq   #$36,d0
        move.w  d4,d1
        move.w  d5,d2
        bsr.w   ed_blit_tile
        bra.w   .chk_sel

.dr_laul:
        moveq   #$22,d0
        bra.s   .dr_lau_c
.dr_laur:
        moveq   #$23,d0
.dr_lau_c:
        move.w  d4,d1
        move.w  d5,d2
        bsr.w   ed_blit_tile
        cmpi.b  #$ff,11(a3)
        beq.w   .chk_sel
        move.b  11(a3),d0
        bsr.w   ed_draw_sw_badge
        bra.w   .chk_sel

.dr_morph:
        ; Show tileA (or tileB if tileA is empty $30/$18 so you can SEE hidden spike traps!)
        moveq   #0,d0
        move.b  8(a3),d0
        cmpi.b  #$30,d0
        beq.s   .use_tb
        cmpi.b  #$18,d0
        bne.s   .dm_blt
.use_tb:
        move.b  9(a3),d0
.dm_blt:
        move.w  d4,d1
        move.w  d5,d2
        bsr.w   ed_blit_tile
        ; Dashed/colored border + switch badge
        move.w  d4,d0
        move.w  d5,d1
        move.w  d4,d2
        addi.w  #31,d2
        move.w  d5,d3
        addi.w  #15,d3
        move.l  d4,-(sp)
        moveq   #8,d4
        bsr.w   ed_frame_rect
        move.l  (sp)+,d4
        move.b  14(a3),d0
        bsr.w   ed_draw_sw_badge
        bra.w   .chk_sel

.dr_trig:
        move.b  8(a3),d0
        cmpi.b  #$ff,d0
        beq.w   .dr_chkpt
        cmpi.b  #$fe,d0
        beq.s   .dr_gate
        ; Switch ('T' <sw> <val>): draw badge "Snn"
        move.w  d4,d0
        addq.w  #2,d0
        move.w  d5,d1
        addq.w  #2,d1
        move.w  d4,d2
        addi.w  #29,d2
        move.w  d5,d3
        addi.w  #13,d3
        move.l  d4,-(sp)
        moveq   #6,d4
        bsr.w   ed_frame_rect
        move.l  (sp)+,d4
        move.b  8(a3),d0
        bsr.w   ed_draw_sw_badge
        bra.w   .chk_sel

.dr_gate:
        ; Stage Tripwire ('T' $fe <stg>): orange box + "Gnn"
        movem.l d4-d5,-(sp)
        move.w  d4,d0
        addq.w  #3,d0
        move.w  d5,d1
        addq.w  #3,d1
        move.w  d4,d2
        addi.w  #25,d2
        move.w  d5,d3
        addi.w  #11,d3
        moveq   #0,d4
        moveq   #6,d5
        bsr.w   ed_box
        lea     ed_tmp_str,a0
        move.b  #'G',(a0)+
        moveq   #0,d2
        move.b  9(a3),d2
        bsr.w   ed_fmt_dec2
        clr.b   (a0)
        movem.l (sp)+,d4-d5
        lea     ed_tmp_str,a0
        move.w  d4,d0
        addq.w  #6,d0
        move.w  d5,d1
        addq.w  #5,d1
        moveq   #7,d2
        bsr.w   ed_print
        bra.s   .chk_sel

.dr_chkpt:
        ; Checkpoint ('T' $ff ...): teal box + "CP"
        movem.l d4-d5,-(sp)
        move.w  d4,d0
        addq.w  #4,d0
        move.w  d5,d1
        addq.w  #3,d1
        move.w  d4,d2
        addi.w  #24,d2
        move.w  d5,d3
        addi.w  #12,d3
        moveq   #8,d4
        moveq   #15,d5
        bsr.w   ed_box
        movem.l (sp)+,d4-d5
        lea     str_cp(pc),a0
        move.w  d4,d0
        addq.w  #8,d0
        move.w  d5,d1
        addq.w  #5,d1
        moveq   #15,d2
        bsr.w   ed_print

.chk_sel:
        ; Highlight selected object with bright yellow double border!
        cmp.w   ed_sel_obj,d6
        bne.s   .o_nx
        move.w  d4,d0
        move.w  d5,d1
        move.w  d4,d2
        addi.w  #31,d2
        move.w  d5,d3
        addi.w  #15,d3
        moveq   #7,d4
        bsr.w   ed_frame_rect
.o_nx:
        lea     ED_OBJ_SIZE(a3),a3
        addq.w  #1,d6
        cmpi.w  #ED_MAX_OBJS,d6
        blt.w   .o_lp

        movem.l (sp)+,d0-d7/a0-a6
        rts

; Draw yellow/grey patrol line for a3 object at (d4=px, d5=py)
ed_draw_patrol_span:
        movem.l d0-d5,-(sp)
        moveq   #0,d0
        move.b  8(a3),d0            ; left half-tiles (*16 px)
        lsl.w   #4,d0
        move.w  d4,d2
        sub.w   d0,d2
        bpl.s   .x0_ok
        moveq   #0,d2
.x0_ok: moveq   #0,d0
        move.b  9(a3),d0            ; right half-tiles (*16 px)
        lsl.w   #4,d0
        move.w  d4,d3
        addi.w  #31,d3
        add.w   d0,d3
        cmpi.w  #319,d3
        ble.s   .x1_ok
        move.w  #319,d3
.x1_ok:
        move.w  d2,d0               ; x0
        move.w  d5,d1
        addq.w  #8,d1               ; y_mid
        move.w  d3,d2               ; x1
        move.w  d1,d3               ; y_mid
        moveq   #7,d4               ; bright yellow span!
        bsr.w   ed_draw_line
        ; End ticks (left & right vertical caps: |------|)
        move.w  d2,-(sp)            ; save x1
        subq.w  #3,d1
        move.w  d1,d3
        addq.w  #6,d3
        move.w  d0,d2               ; left cap at x0
        bsr.w   ed_draw_line
        move.w  (sp)+,d0            ; right cap at x1
        move.w  d0,d2
        bsr.w   ed_draw_line
        movem.l (sp)+,d0-d5
        rts

; Draw "Snn" (or "CYC" if $ff) badge at (d4=px, d5=py) for switch_id d0.b
ed_draw_sw_badge:
        movem.l d0-d5/a0,-(sp)
        move.b  d0,d6
        move.w  d4,d0
        addq.w  #4,d0
        move.w  d5,d1
        addq.w  #4,d1
        move.w  d4,d2
        addi.w  #20,d2
        move.w  d5,d3
        addi.w  #11,d3
        moveq   #0,d4
        bsr.w   ed_fill_rect
        lea     ed_tmp_str,a0
        cmpi.b  #$ff,d6
        bne.s   .num
        move.b  #'C',(a0)+
        move.b  #'Y',(a0)+
        move.b  #'C',(a0)+
        clr.b   (a0)
        bra.s   .pr
.num:   move.b  #'S',(a0)+
        moveq   #0,d2
        move.b  d6,d2
        bsr.w   ed_fmt_dec2
        clr.b   (a0)
.pr:    lea     ed_tmp_str,a0
        addq.w  #2,d0
        addq.w  #1,d1
        moveq   #15,d2
        cmp.b   ed_wire_sw,d6
        bne.s   .go
        moveq   #7,d2
.go:    bsr.w   ed_print
        movem.l (sp)+,d0-d5/a0
        rts

; Draw Ya Salam Start Marker if Tomb Start lies inside ed_cur_room
ed_render_start_marker:
        movem.l d0-d5/a0,-(sp)
        moveq   #0,d2
        move.b  ed_cur_room,d2
        move.w  d2,d3
        andi.w  #7,d2
        mulu.w  #320,d2
        lsr.w   #3,d3
        mulu.w  #192,d3
        move.w  ed_start_x,d1
        sub.w   d2,d1
        bmi.s   .done
        cmpi.w  #320,d1
        bcc.s   .done
        move.w  ed_start_y,d2
        sub.w   d3,d2
        bmi.s   .done
        cmpi.w  #192,d2
        bcc.s   .done
        moveq   #$0b,d0
        bsr.w   ed_draw_spr24_a
        lea     str_st_tag(pc),a0
        move.w  d1,d0
        addq.w  #2,d0
        move.w  d2,d1
        moveq   #7,d2
        bsr.w   ed_print
.done:  movem.l (sp)+,d0-d5/a0
        rts

; =============================================================================
; Bars & Inspector Renderers
; =============================================================================
ed_render_bottom_bar:
        movem.l d0-d5/a0,-(sp)
        moveq   #0,d0
        move.w  #192,d1
        move.w  #319,d2
        move.w  #199,d3
        moveq   #4,d4               ; dark grey bar bg
        bsr.w   ed_fill_rect
        moveq   #0,d0
        move.w  #192,d1
        move.w  #319,d2
        moveq   #5,d4               ; top bevel line
        bsr.w   ed_hline

        ; Room label "R0,0" at x=2
        lea     ed_tmp_str,a0
        move.b  #'R',(a0)+
        moveq   #0,d0
        move.b  ed_cur_room,d0
        move.w  d0,d1
        andi.w  #7,d0
        addi.b  #'0',d0
        move.b  d0,(a0)+
        move.b  #',',(a0)+
        lsr.w   #3,d1
        addi.b  #'0',d1
        move.b  d1,(a0)+
        clr.b   (a0)
        lea     ed_tmp_str,a0
        moveq   #3,d0
        move.w  #194,d1
        moveq   #7,d2
        bsr.w   ed_print

        ; Highlight active mode button
        moveq   #0,d0
        move.b  ed_mode,d0
        bne.s   .hm1
        move.w  #28,d0
        move.w  #59,d2
        bra.s   .hm_draw
.hm1:   cmpi.b  #MODE_OBJ,d0
        bne.s   .hm2
        move.w  #112,d0
        move.w  #139,d2
        bra.s   .hm_draw
.hm2:   cmpi.b  #MODE_TRIG,d0
        bne.s   .hm3
        move.w  #140,d0
        move.w  #171,d2
        bra.s   .hm_draw
.hm3:   move.w  #172,d0
        move.w  #203,d2
.hm_draw:
        move.w  #193,d1
        move.w  #199,d3
        moveq   #6,d4               ; bright orange active tab!
        bsr.w   ed_fill_rect

        ; Labels across y=194
        lea     str_bb_tile(pc),a0
        move.w  #34,d0
        move.w  #194,d1
        moveq   #15,d2
        bsr.w   ed_print

        lea     str_bb_5rec(pc),a0
        move.w  #64,d0
        move.w  #194,d1
        moveq   #15,d2
        tst.b   ed_show_recent
        beq.s   .p_5r
        moveq   #7,d2
.p_5r:  bsr.w   ed_print

        lea     str_bb_pri(pc),a0
        moveq   #15,d2
        tst.b   ed_layer
        beq.s   .p_ly
        lea     str_bb_alt(pc),a0
        moveq   #8,d2
.p_ly:  move.w  #92,d0
        move.w  #194,d1
        bsr.w   ed_print

        lea     str_bb_obj(pc),a0
        move.w  #118,d0
        move.w  #194,d1
        moveq   #15,d2
        bsr.w   ed_print

        lea     str_bb_trig(pc),a0
        move.w  #146,d0
        move.w  #194,d1
        moveq   #15,d2
        bsr.w   ed_print

        lea     str_bb_time(pc),a0
        move.w  #178,d0
        move.w  #194,d1
        moveq   #15,d2
        bsr.w   ed_print

        ; [TESTR] in bright yellow/green
        move.w  #205,d0
        move.w  #193,d1
        move.w  #242,d2
        move.w  #199,d3
        moveq   #8,d4
        bsr.w   ed_fill_rect
        lea     str_bb_testr(pc),a0
        move.w  #212,d0
        move.w  #194,d1
        moveq   #15,d2
        bsr.w   ed_print

        lea     str_bb_play(pc),a0
        move.w  #250,d0
        move.w  #194,d1
        moveq   #7,d2
        bsr.w   ed_print

        lea     str_bb_file(pc),a0
        move.w  #288,d0
        move.w  #194,d1
        moveq   #15,d2
        bsr.w   ed_print

        movem.l (sp)+,d0-d5/a0
        rts

; ---- Render Floating 5-Recent Tiles Strip ----
ed_render_recent_bar:
        movem.l d0-d6/a0-a2,-(sp)
        move.w  #32,d0
        move.w  #168,d1
        move.w  #287,d2
        move.w  #190,d3
        moveq   #0,d4
        moveq   #5,d5
        bsr.w   ed_box

        lea     ed_recent_chars,a2
        moveq   #0,d6
.rlp:   move.b  0(a2,d6.w),d0
        bsr.w   ed_char_to_tid      ; -> d1
        move.w  d1,d0
        move.w  d6,d1
        lsl.w   #5,d1
        addi.w  #48,d1              ; 48, 80, 112, 144, 176 (16px-aligned!)
        move.w  #171,d2
        bsr.w   ed_blit_tile

        ; Highlight active tile
        move.b  0(a2,d6.w),d0
        cmp.b   ed_cur_char,d0
        bne.s   .rnx
        move.w  d6,d0
        lsl.w   #5,d0
        addi.w  #48,d0
        move.w  #171,d1
        move.w  d0,d2
        addi.w  #31,d2
        move.w  #186,d3
        moveq   #7,d4
        bsr.w   ed_frame_rect
.rnx:   addq.w  #1,d6
        cmpi.w  #5,d6
        blt.s   .rlp

        ; [ALL...] button at 214..257 + [X] at 264..282
        move.w  #214,d0
        move.w  #172,d1
        move.w  #258,d2
        move.w  #186,d3
        moveq   #6,d4
        moveq   #15,d5
        bsr.w   ed_box
        lea     str_all_btn(pc),a0
        move.w  #222,d0
        move.w  #177,d1
        moveq   #15,d2
        bsr.w   ed_print

        move.w  #264,d0
        move.w  #172,d1
        move.w  #282,d2
        move.w  #186,d3
        moveq   #4,d4
        moveq   #15,d5
        bsr.w   ed_box
        lea     str_x_btn(pc),a0
        move.w  #271,d0
        move.w  #177,d1
        moveq   #15,d2
        bsr.w   ed_print

        movem.l (sp)+,d0-d6/a0-a2
        rts

; ---- Render OBJ Inspector Bar ----
ed_render_obj_inspector:
        bsr.w   ed_get_sel_ptr
        bne.s   .has_sel
        ; Show active placement kind prompt at top-left
        moveq   #0,d0
        moveq   #0,d1
        move.w  #148,d2
        moveq   #9,d3
        moveq   #0,d4
        moveq   #5,d5
        bsr.w   ed_box
        moveq   #0,d0
        move.b  ed_cur_obj_kind,d0
        mulu.w  #10,d0
        lea     ed_obj_kind_names(pc),a0
        adda.w  d0,a0
        moveq   #4,d0
        moveq   #2,d1
        moveq   #7,d2
        bsr.w   ed_print
        lea     str_click_place(pc),a0
        move.w  #48,d0
        moveq   #2,d1
        moveq   #15,d2
        bsr.w   ed_print
        rts

.has_sel:
        movea.l a0,a3
        bsr.w   ed_get_insp_y       ; d4 = 0 or 180
        move.w  d4,d6
        moveq   #0,d0
        move.w  d6,d1
        move.w  #319,d2
        move.w  d6,d3
        addi.w  #10,d3
        moveq   #0,d4
        moveq   #7,d5
        bsr.w   ed_box

        ; [DEL] at right
        lea     str_del_btn(pc),a0
        move.w  #294,d0
        move.w  d6,d1
        addq.w  #3,d1
        moveq   #6,d2
        bsr.w   ed_print

        move.b  5(a3),d0
        cmpi.b  #'M',d0
        beq.s   .ri_pat
        cmpi.b  #'S',d0
        beq.s   .ri_pat
        cmpi.b  #'-',d0
        beq.s   .ri_plat
        cmpi.b  #'Q',d0
        beq.s   .ri_slider
        cmpi.b  #'X',d0
        beq.s   .ri_tele
        cmpi.b  #'C',d0
        beq.s   .ri_cont
        cmpi.b  #'U',d0
        beq.s   .ri_door
        cmpi.b  #'{',d0
        beq.s   .ri_lau
        cmpi.b  #'}',d0
        beq.s   .ri_lau

        ; Value inspector
        lea     str_insp_val(pc),a0
        moveq   #4,d0
        move.w  d6,d1
        addq.w  #3,d1
        moveq   #15,d2
        bsr.w   ed_print
        lea     ed_tmp_str,a0
        moveq   #0,d2
        move.b  8(a3),d2
        bsr.w   ed_fmt_dec2
        clr.b   (a0)
        lea     ed_tmp_str,a0
        move.w  #68,d0
        move.w  d6,d1
        addq.w  #3,d1
        moveq   #7,d2
        bsr.w   ed_print
        rts

.ri_pat:
        lea     str_insp_pat(pc),a0
        bra.s   .ri_pr

.ri_plat:
        lea     str_insp_plat(pc),a0
        bra.s   .ri_pr

.ri_slider:
        lea     str_insp_q(pc),a0
        bra.s   .ri_pr

.ri_tele:
        lea     str_insp_x(pc),a0
        bra.s   .ri_pr

.ri_cont:
        lea     str_insp_drop(pc),a0
        bra.s   .ri_pr

.ri_door:
        lea     str_insp_door(pc),a0
        bra.s   .ri_pr

.ri_lau:
        lea     str_insp_lau(pc),a0
.ri_pr: moveq   #4,d0
        move.w  d6,d1
        addq.w  #3,d1
        moveq   #15,d2
        bsr.w   ed_print
        rts

; ---- Render TRIG Sub-Bar ----
ed_render_trig_bar:
        moveq   #0,d0
        moveq   #0,d1
        move.w  #319,d2
        moveq   #10,d3
        moveq   #0,d4
        moveq   #6,d5
        bsr.w   ed_box
        lea     str_trig_bar(pc),a0
        moveq   #4,d0
        moveq   #3,d1
        moveq   #15,d2
        bsr.w   ed_print
        ; Highlight active subtool ([+SW] or [+TRAP])
        moveq   #4,d0
        lea     str_t_sw(pc),a0
        tst.b   ed_trig_tool
        beq.s   .ht
        move.w  #36,d0
        lea     str_t_tr(pc),a0
.ht:    moveq   #3,d1
        moveq   #7,d2
        bsr.w   ed_print
        ; Print armed [SW:nn] at x=200
        lea     ed_tmp_str,a0
        move.b  #'[',(a0)+
        move.b  #'S',(a0)+
        move.b  #'W',(a0)+
        move.b  #':',(a0)+
        moveq   #0,d2
        move.b  ed_wire_sw,d2
        bsr.w   ed_fmt_dec2
        move.b  #']',(a0)+
        clr.b   (a0)
        lea     ed_tmp_str,a0
        move.w  #200,d0
        moveq   #3,d1
        moveq   #7,d2
        bsr.w   ed_print
        rts

; ---- Render TIME Sub-Bar ----
ed_render_time_bar:
        moveq   #0,d0
        moveq   #0,d1
        move.w  #319,d2
        moveq   #10,d3
        moveq   #0,d4
        moveq   #8,d5
        bsr.w   ed_box
        lea     str_time_bar(pc),a0
        moveq   #4,d0
        moveq   #3,d1
        moveq   #15,d2
        bsr.w   ed_print
        ; Stage number at x=40
        lea     ed_tmp_str,a0
        moveq   #0,d2
        move.b  ed_cur_stg,d2
        bsr.w   ed_fmt_dec2
        clr.b   (a0)
        lea     ed_tmp_str,a0
        move.w  #40,d0
        moveq   #3,d1
        moveq   #7,d2
        bsr.w   ed_print
        ; Delay seconds at x=104
        lea     ed_tmp_str,a0
        moveq   #0,d2
        move.b  ed_cur_sec,d2
        lsr.w   #1,d2
        bsr.w   ed_fmt_dec2
        move.b  #'S',(a0)+
        clr.b   (a0)
        lea     ed_tmp_str,a0
        move.w  #104,d0
        moveq   #3,d1
        moveq   #7,d2
        bsr.w   ed_print
        ; Highlight [PAINT] vs [+GATE]
        move.w  #152,d0
        lea     str_tm_pnt(pc),a0
        tst.b   ed_time_sub
        beq.s   .hp
        move.w  #208,d0
        lea     str_tm_gat(pc),a0
.hp:    moveq   #3,d1
        moveq   #7,d2
        bsr.w   ed_print
        rts

; =============================================================================
; Modal Renderers
; =============================================================================

; ---- Render MODAL 1: Scrollable 32x16 Tile Grid + 5-Recent ----
ed_render_modal_tiles:
        move.w  #12,d0
        move.w  #8,d1
        move.w  #307,d2
        move.w  #184,d3
        moveq   #0,d4
        moveq   #15,d5
        bsr.w   ed_box

        lea     str_mt_hdr(pc),a0
        move.w  #20,d0
        move.w  #12,d1
        moveq   #7,d2
        bsr.w   ed_print

        ; 5-Recent strip at x=32..191, y=20..35
        lea     ed_recent_chars,a2
        moveq   #0,d6
.r5:    move.b  0(a2,d6.w),d0
        bsr.w   ed_char_to_tid
        move.w  d1,d0
        move.w  d6,d1
        lsl.w   #5,d1
        addi.w  #32,d1
        move.w  #20,d2
        bsr.w   ed_blit_tile
        addq.w  #1,d6
        cmpi.w  #5,d6
        blt.s   .r5

        ; 6x5 Scrollable Tile Grid at x=32..223, y=48..127
        moveq   #0,d5               ; vis row 0..4
.gy:    moveq   #0,d4               ; col 0..5
.gx:    move.w  d5,d6
        add.w   ed_tile_scroll,d6
        mulu.w  #6,d6
        add.w   d4,d6               ; palette index 0..35
        cmpi.w  #36,d6
        bcc.s   .gnx
        move.w  d6,d7
        add.w   d7,d7
        lea     ed_tile_palette(pc),a0
        moveq   #0,d0
        move.b  1(a0,d7.w),d0       ; tile_id
        move.w  d4,d1
        lsl.w   #5,d1
        addi.w  #32,d1              ; 32, 64, 96, 128, 160, 192 (all 16px-aligned!)
        move.w  d5,d2
        lsl.w   #4,d2
        addi.w  #48,d2
        bsr.w   ed_blit_tile

        ; Subtle border + highlight if current char
        move.b  0(a0,d7.w),d0
        move.w  d4,d1
        lsl.w   #5,d1
        addi.w  #32,d1
        move.w  d5,d2
        lsl.w   #4,d2
        addi.w  #48,d2
        cmp.b   ed_cur_char,d0
        bne.s   .gnx
        movem.l d4-d5,-(sp)
        move.w  d1,d0
        move.w  d2,d1
        move.w  d0,d2
        addi.w  #31,d2
        move.w  d1,d3
        addi.w  #15,d3
        moveq   #7,d4
        bsr.w   ed_frame_rect
        movem.l (sp)+,d4-d5
.gnx:   addq.w  #1,d4
        cmpi.w  #6,d4
        blt.s   .gx
        addq.w  #1,d5
        cmpi.w  #5,d5
        blt.w   .gy

        ; [UP], [DN], [CLOSE] buttons on right (x=236..295)
        move.w  #236,d0
        move.w  #48,d1
        move.w  #295,d2
        move.w  #76,d3
        moveq   #4,d4
        moveq   #15,d5
        bsr.w   ed_box
        lea     str_up_btn(pc),a0
        move.w  #250,d0
        move.w  #60,d1
        moveq   #15,d2
        bsr.w   ed_print

        move.w  #236,d0
        move.w  #96,d1
        move.w  #295,d2
        move.w  #124,d3
        moveq   #4,d4
        moveq   #15,d5
        bsr.w   ed_box
        lea     str_dn_btn(pc),a0
        move.w  #250,d0
        move.w  #108,d1
        moveq   #15,d2
        bsr.w   ed_print

        move.w  #236,d0
        move.w  #148,d1
        move.w  #295,d2
        move.w  #172,d3
        moveq   #6,d4
        moveq   #15,d5
        bsr.w   ed_box
        lea     str_cl_btn(pc),a0
        move.w  #252,d0
        move.w  #158,d1
        moveq   #15,d2
        bsr.w   ed_print

        ; Show hovered tile name at bottom (y=158)
        move.w  ed_mx,d0
        move.w  ed_my,d1
        cmpi.w  #32,d0
        bcs.s   .done
        cmpi.w  #224,d0
        bcc.s   .done
        cmpi.w  #48,d1
        bcs.s   .done
        cmpi.w  #128,d1
        bcc.s   .done
        subi.w  #32,d0
        lsr.w   #5,d0
        subi.w  #48,d1
        lsr.w   #4,d1
        add.w   ed_tile_scroll,d1
        mulu.w  #6,d1
        add.w   d0,d1
        cmpi.w  #36,d1
        bcc.s   .done
        mulu.w  #10,d1
        lea     ed_tile_names(pc),a0
        adda.w  d1,a0
        move.w  #32,d0
        move.w  #158,d1
        moveq   #7,d2
        bsr.w   ed_print
.done:  rts

; ---- Render MODAL 2: Visual 4x4 Object & Enemy Picker (with live sprite/tile icons!) ----
; Box x=16..303, y=8..186
; 4 cols (x=32, 96, 160, 224; stride 64, width 60) x 4 rows (y=22, 62, 102, 142; stride 40, height 38)
; Every icon x = x0 + 16 = 48, 112, 176, 240 (100% 16px-aligned for hardware Blitter tiles!)
ed_render_modal_objs:
        move.w  #16,d0
        move.w  #8,d1
        move.w  #303,d2
        move.w  #186,d3
        moveq   #0,d4
        moveq   #15,d5
        bsr.w   ed_box

        lea     str_mo_hdr(pc),a0
        move.w  #24,d0
        move.w  #13,d1
        moveq   #7,d2
        bsr.w   ed_print

        moveq   #0,d6               ; slot 0..15
.olp:   move.w  d6,d0
        andi.w  #3,d0
        lsl.w   #6,d0
        addi.w  #32,d0              ; x0 = 32, 96, 160, 224
        move.w  d6,d1
        lsr.w   #2,d1
        mulu.w  #40,d1
        addi.w  #22,d1              ; y0 = 22, 62, 102, 142
        move.w  d0,d2
        addi.w  #59,d2
        move.w  d1,d3
        addi.w  #37,d3
        moveq   #1,d4               ; dark cell bg so sprites pop!
        cmpi.w  #15,d6
        bne.s   .chk_ak
        moveq   #6,d4               ; slot 15 = orange [CLOSE] button!
        bra.s   .obx
.chk_ak:
        moveq   #5,d5
        cmp.b   ed_cur_obj_kind,d6
        bne.s   .obx_go
        moveq   #7,d5               ; bright yellow border on active kind!
        bra.s   .obx_go
.obx:   moveq   #15,d5
.obx_go:
        bsr.w   ed_box

        cmpi.w  #15,d6
        bne.s   .dr_ico
        lea     str_cl_btn(pc),a0
        addi.w  #20,d0
        addi.w  #16,d1
        moveq   #15,d2
        bsr.w   ed_print
        bra.w   .onx

.dr_ico:
        ; Draw live sprite or tile icon at (x0+16, y0+3..y0+7)!
        movem.l d0-d1/d6,-(sp)
        move.w  d6,d7
        add.w   d7,d7
        lea     ed_obj_icon_tab(pc),a0
        move.b  0(a0,d7.w),d4       ; mode: 0=spr24, 1=spr16, 2=tile, 3=CP badge
        moveq   #0,d5
        move.b  1(a0,d7.w),d5       ; id
        addi.w  #16,d0              ; icon x = 48, 112, 176, 240
        tst.b   d4
        bne.s   .ic1
        ; 24px sprite
        move.w  d1,d2
        addq.w  #3,d2
        move.w  d0,d1
        move.w  d5,d0
        bsr.w   ed_draw_spr24_a
        bra.s   .ic_dn
.ic1:   cmpi.b  #1,d4
        bne.s   .ic2
        ; 16px sprite
        move.w  d1,d2
        addq.w  #8,d2
        move.w  d0,d1
        move.w  d5,d0
        bsr.w   ed_draw_spr16
        bra.s   .ic_dn
.ic2:   cmpi.b  #2,d4
        bne.s   .ic3
        ; 32x16 tile
        move.w  d1,d2
        addq.w  #8,d2
        move.w  d0,d1
        move.w  d5,d0
        bsr.w   ed_blit_tile
        bra.s   .ic_dn
.ic3:   ; Checkpoint teal badge
        addq.w  #6,d0
        addi.w  #10,d1
        move.w  d0,d2
        addi.w  #19,d2
        move.w  d1,d3
        addi.w  #9,d3
        moveq   #8,d4
        moveq   #15,d5
        bsr.w   ed_box
        lea     str_cp(pc),a0
        addq.w  #6,d0
        addq.w  #3,d1
        moveq   #15,d2
        bsr.w   ed_print
.ic_dn: movem.l (sp)+,d0-d1/d6

        ; Label at bottom of cell (y0 + 30)
        move.w  d6,d4
        mulu.w  #10,d4
        lea     ed_obj_kind_names(pc),a0
        adda.w  d4,a0
        addi.w  #12,d0
        addi.w  #30,d1
        moveq   #15,d2
        cmp.b   ed_cur_obj_kind,d6
        bne.s   .olb
        moveq   #7,d2
.olb:   bsr.w   ed_print

.onx:   addq.w  #1,d6
        cmpi.w  #16,d6
        blt.w   .olp
        rts

ed_obj_icon_tab:
        ; [0=spr24 / 1=spr16 / 2=tile / 3=CP, id] for kinds 0..14
        dc.b    0,$0b               ; 0: YA SALAM (Tomb Start)
        dc.b    0,$1c               ; 1: MUMMY
        dc.b    0,$24               ; 2: SNAKE (Spitting Cobra)
        dc.b    1,$01               ; 3: ICE BLOCK ('Q' kind 1)
        dc.b    1,$02               ; 4: FIREBALL ('Q' kind 2)
        dc.b    1,$00               ; 5: PLATFORM ('-')
        dc.b    1,$03               ; 6: TELEPORT ('X' Vortex)
        dc.b    2,$2c               ; 7: KEY CHEST ('C')
        dc.b    2,$2a               ; 8: SARCOPH. ('U' Shootable)
        dc.b    2,$22               ; 9: TRAP L <
        dc.b    2,$23               ; 10: TRAP R >
        dc.b    2,$29               ; 11: ARROWS
        dc.b    2,$2e               ; 12: HOURGLASS
        dc.b    2,$36               ; 13: TREASURE
        dc.b    3,$00               ; 14: CHECKPNT
        even

; ---- Live Percentage Progress Modal (zero-flicker incremental bar on O_SCR_PHYS!) ----
; Input: d0.w = percentage (0..100; <=10 draws full dialog frame & trough, >10 updates % & orange bar!)
ed_draw_progress:
        movem.l d0-d7/a0-a3,-(sp)
        move.w  d0,d6               ; pct (0..100)
        movea.l orig_base,a3
        move.l  O_SCR_BACK(a3),-(sp)
        move.l  O_SCR_PHYS(a3),O_SCR_BACK(a3)

        cmpi.w  #10,d6
        bgt.s   .upd_only

        ; Initial draw: dialog box x=52..267, y=78..116 + title + grey bar trough
        move.w  #52,d0
        move.w  #78,d1
        move.w  #267,d2
        move.w  #116,d3
        moveq   #0,d4
        moveq   #15,d5
        bsr.w   ed_box

        lea     str_prog_hdr(pc),a0
        move.w  #64,d0
        move.w  #85,d1
        moveq   #7,d2
        bsr.w   ed_print

        move.w  #64,d0
        move.w  #96,d1
        move.w  #255,d2
        move.w  #108,d3
        moveq   #4,d4
        moveq   #15,d5
        bsr.w   ed_box

.upd_only:
        ; Clear only the 16x7 percentage readout box at x=230..252, y=84..90
        move.w  #230,d0
        move.w  #84,d1
        move.w  #252,d2
        move.w  #90,d3
        moveq   #0,d4
        bsr.w   ed_fill_rect

        ; Format " XX%" or "100%" at x=232, y=85
        lea     ed_tmp_str,a0
        cmpi.w  #100,d6
        bcs.s   .p_2d
        move.b  #'1',(a0)+
        move.b  #'0',(a0)+
        move.b  #'0',(a0)+
        bra.s   .p_pc
.p_2d:  move.b  #' ',(a0)+
        move.w  d6,d2
        bsr.w   ed_fmt_dec2
.p_pc:  move.b  #'%',(a0)+
        clr.b   (a0)
        lea     ed_tmp_str,a0
        move.w  #232,d0
        move.w  #85,d1
        moveq   #15,d2
        bsr.w   ed_print

        ; Extend orange filled bar width = (pct * 188) / 100
        tst.w   d6
        ble.s   .p_dn
        move.w  d6,d2
        mulu.w  #188,d2
        divu.w  #100,d2
        beq.s   .p_dn
        addi.w  #65,d2
        cmpi.w  #253,d2
        ble.s   .p_fok
        move.w  #253,d2
.p_fok: move.w  #66,d0
        move.w  #98,d1
        move.w  #106,d3
        moveq   #6,d4               ; bright orange progress fill!
        bsr.w   ed_fill_rect

.p_dn:  movea.l orig_base,a3
        move.l  (sp)+,O_SCR_BACK(a3)
        movem.l (sp)+,d0-d7/a0-a3
        rts

; ---- Render MODAL 3: 8x4 World Room Map ----
ed_render_modal_map:
        move.w  #16,d0
        move.w  #14,d1
        move.w  #303,d2
        move.w  #178,d3
        moveq   #0,d4
        moveq   #15,d5
        bsr.w   ed_box

        lea     str_mm_hdr(pc),a0
        move.w  #24,d0
        move.w  #20,d1
        moveq   #7,d2
        bsr.w   ed_print

        moveq   #0,d6               ; room 0..31
.mlp:   move.w  d6,d0
        andi.w  #7,d0
        lsl.w   #5,d0
        addi.w  #32,d0              ; x0 = 32 + rx*32
        move.w  d6,d1
        lsr.w   #3,d1
        mulu.w  #24,d1
        addi.w  #32,d1              ; y0 = 32 + ry*24
        move.w  d0,d2
        addi.w  #29,d2
        move.w  d1,d3
        addi.w  #21,d3

        lea     ed_room_active,a0
        moveq   #1,d4               ; dark inactive
        tst.b   0(a0,d6.w)
        beq.s   .mb
        moveq   #4,d4               ; grey active
.mb:    moveq   #5,d5
        cmp.b   ed_cur_room,d6
        bne.s   .mb_go
        moveq   #7,d5               ; bright yellow border on current room!
.mb_go: bsr.w   ed_box

        ; Draw miniature 10x12 pixel preview if active!
        lea     ed_room_active,a0
        tst.b   0(a0,d6.w)
        beq.s   .mnx
        movem.l d0-d1/d6,-(sp)
        move.w  d0,d4               ; base x
        addq.w  #5,d4
        move.w  d1,d5               ; base y
        addq.w  #5,d5
        mulu.w  #120,d6
        lea     ed_pri_tiles,a1
        adda.w  d6,a1
        moveq   #0,d7               ; ty
.mpy:   moveq   #0,d6               ; tx
.mpx:   move.b  (a1)+,d0
        cmpi.b  #'.',d0
        beq.s   .mpn
        move.w  d4,d0
        add.w   d6,d0
        add.w   d6,d0
        move.w  d5,d1
        add.w   d7,d1
        move.w  d0,d2
        addq.w  #1,d2
        move.w  d1,d3
        movem.l d4-d7,-(sp)
        moveq   #9,d4               ; sand mini-pixel!
        bsr.w   ed_fill_rect
        movem.l (sp)+,d4-d7
.mpn:   addq.w  #1,d6
        cmpi.w  #10,d6
        blt.s   .mpx
        addq.w  #1,d7
        cmpi.w  #12,d7
        blt.s   .mpy
        movem.l (sp)+,d0-d1/d6

.mnx:   addq.w  #1,d6
        cmpi.w  #32,d6
        blt.w   .mlp

        ; Map action buttons at y=142..162
        lea     str_mm_btns(pc),a0
        move.w  #28,d0
        move.w  #150,d1
        moveq   #15,d2
        bsr.w   ed_print
        rts

; ---- Render MODAL 4: FILE / PRESETS / DISK ----
ed_render_modal_file:
        move.w  #16,d0
        move.w  #12,d1
        move.w  #303,d2
        move.w  #182,d3
        moveq   #0,d4
        moveq   #15,d5
        bsr.w   ed_box

        lea     str_mf_hdr(pc),a0
        move.w  #24,d0
        move.w  #18,d1
        moveq   #7,d2
        bsr.w   ed_print

        lea     str_mf_r1(pc),a0
        move.w  #32,d0
        move.w  #38,d1
        moveq   #15,d2
        bsr.w   ed_print

        lea     str_mf_r2(pc),a0
        move.w  #28,d0
        move.w  #74,d1
        moveq   #15,d2
        bsr.w   ed_print

        lea     str_mf_r3(pc),a0
        move.w  #28,d0
        move.w  #102,d1
        moveq   #15,d2
        bsr.w   ed_print

        lea     str_mf_goff(pc),a0
        tst.b   ed_test_gear
        beq.s   .pg
        lea     str_mf_gon(pc),a0
.pg:    move.w  #32,d0
        move.w  #136,d1
        moveq   #8,d2
        bsr.w   ed_print

        lea     str_mf_gdoff(pc),a0
        tst.b   ed_test_god
        beq.s   .pgd
        lea     str_mf_gdon(pc),a0
.pgd:   move.w  #180,d0
        move.w  #136,d1
        moveq   #11,d2
        bsr.w   ed_print

        move.w  #32,d0
        move.w  #156,d1
        move.w  #140,d2
        move.w  #174,d3
        moveq   #4,d4
        moveq   #15,d5
        bsr.w   ed_box
        lea     str_mf_res(pc),a0
        move.w  #48,d0
        move.w  #163,d1
        moveq   #15,d2
        bsr.w   ed_print

        move.w  #180,d0
        move.w  #156,d1
        move.w  #292,d2
        move.w  #174,d3
        moveq   #6,d4
        moveq   #15,d5
        bsr.w   ed_box
        lea     str_mf_exit(pc),a0
        move.w  #196,d0
        move.w  #163,d1
        moveq   #15,d2
        bsr.w   ed_print
        rts

; =============================================================================
; Low-Level Blitter & Planar Graphics Primitives (onto O_SCR_BACK, 160 B/line)
; =============================================================================

; Blit 32x16 tile d0.w (0..109) at 16px-aligned (d1=px, d2=py) onto O_SCR_BACK
ed_blit_tile:
        movem.l d0-d2/a0-a1,-(sp)
        cmpi.w  #109,d0
        bls.s   .t_ok
        moveq   #$18,d0
.t_ok:  lsl.w   #8,d0               ; * 256 bytes
        lea     tile_cache,a0
        adda.w  d0,a0

        movea.l orig_base,a1
        movea.l O_SCR_BACK(a1),a1
        mulu.w  #160,d2
        lsr.w   #1,d1
        andi.w  #$fff8,d1
        add.w   d1,d2
        adda.l  d2,a1

        move.w  #2,BLT_SRC_XINC
        move.w  #2,BLT_SRC_YINC
        move.w  #2,BLT_DST_XINC
        move.w  #146,BLT_DST_YINC   ; 160 - 16 + 2
        move.w  #$ffff,BLT_ENDMASK1
        move.w  #$ffff,BLT_ENDMASK2
        move.w  #$ffff,BLT_ENDMASK3
        move.b  #2,BLT_HOP
        move.b  #3,BLT_OP
        clr.b   BLT_SKEW
        move.l  a0,BLT_SRC_ADDR
        move.l  a1,BLT_DST_ADDR
        move.w  #8,BLT_XCOUNT
        move.w  #16,BLT_YCOUNT
        move.b  #$c0,BLT_CTRL
        movem.l (sp)+,d0-d2/a0-a1
        rts

ed_draw_spr24_a:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l orig_base,a0
        adda.l  #O_SPR24_A,a0
        jsr     (a0)
        movem.l (sp)+,d0-d7/a0-a6
        rts

ed_draw_spr24_b:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l orig_base,a0
        adda.l  #O_SPR24_B,a0
        jsr     (a0)
        movem.l (sp)+,d0-d7/a0-a6
        rts

ed_draw_spr16:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l orig_base,a0
        adda.l  #O_SPR16,a0
        jsr     (a0)
        movem.l (sp)+,d0-d7/a0-a6
        rts

; Plot single pixel (d0=x, d1=y, d4=color 0..15) onto O_SCR_BACK
ed_put_px:
        cmpi.w  #319,d0
        bhi.s   .out
        cmpi.w  #199,d1
        bhi.s   .out
        movem.l d0-d3/a0,-(sp)
        movea.l orig_base,a0
        movea.l O_SCR_BACK(a0),a0
        mulu.w  #160,d1
        move.w  d0,d2
        andi.w  #15,d2
        eori.w  #15,d2              ; bit index 15..0
        lsr.w   #4,d0
        lsl.w   #3,d0
        add.w   d0,d1
        adda.l  d1,a0
        moveq   #0,d3
        bset    d2,d3               ; mask
        move.w  d3,d0
        not.w   d0                  ; ~mask

        btst    #0,d4
        beq.s   .p0c
        or.w    d3,(a0)+
        bra.s   .p1
.p0c:   and.w   d0,(a0)+
.p1:    btst    #1,d4
        beq.s   .p1c
        or.w    d3,(a0)+
        bra.s   .p2
.p1c:   and.w   d0,(a0)+
.p2:    btst    #2,d4
        beq.s   .p2c
        or.w    d3,(a0)+
        bra.s   .p3
.p2c:   and.w   d0,(a0)+
.p3:    btst    #3,d4
        beq.s   .p3c
        or.w    d3,(a0)+
        bra.s   .pd
.p3c:   and.w   d0,(a0)+
.pd:    movem.l (sp)+,d0-d3/a0
.out:   rts

; Ultra-fast 16-px word-chunk horizontal line (d0=x1, d1=y, d2=x2, d4=color 0..15)
ed_hline:
        cmpi.w  #199,d1
        bhi.w   .out
        movem.l d0-d7/a0,-(sp)
        cmp.w   d0,d2
        bge.s   .ord
        exg     d0,d2
.ord:   tst.w   d2
        bmi.w   .dn
        tst.w   d0
        bpl.s   .c0
        moveq   #0,d0
.c0:    cmpi.w  #319,d0
        bhi.w   .dn
        cmpi.w  #319,d2
        bls.s   .c2
        move.w  #319,d2
.c2:
        movea.l orig_base,a0
        movea.l O_SCR_BACK(a0),a0
        mulu.w  #160,d1
        adda.l  d1,a0

        move.w  d0,d1
        lsr.w   #4,d1               ; w1 = x1 >> 4
        move.w  d2,d3
        lsr.w   #4,d3               ; w2 = x2 >> 4

        move.w  d1,d5
        lsl.w   #3,d5
        adda.w  d5,a0               ; ptr to first 16px 4-plane group

        ; Left mask = $ffff >> (x1 & 15)
        andi.w  #15,d0
        moveq   #-1,d5
        lsr.w   d0,d5               ; d5.w = lmask

        ; Right mask = ~($ffff >> ((x2 & 15)+1)) -> $8000 asr (x2 & 15)
        andi.w  #15,d2
        move.w  #$8000,d6
        asr.w   d2,d6               ; d6.w = rmask

        sub.w   d1,d3               ; w2 - w1
        bne.s   .multi_w
        ; Single 16px group: mask = lmask & rmask
        and.w   d6,d5
        bsr.s   .apply_mask_a0
        bra.s   .dn

.multi_w:
        ; 1. Partial/full left group
        bsr.s   .apply_mask_a0
        subq.w  #1,d3
        beq.s   .right_w

        ; 2. Full 16px middle groups (no read-modify-write needed!)
        subq.w  #1,d3               ; count - 1 for dbra
        moveq   #0,d0
        btst    #0,d4
        beq.s   .b1
        moveq   #-1,d0
.b1:    moveq   #0,d1
        btst    #1,d4
        beq.s   .b2
        moveq   #-1,d1
.b2:    moveq   #0,d2
        btst    #2,d4
        beq.s   .b3
        moveq   #-1,d2
.b3:    moveq   #0,d7
        btst    #3,d4
        beq.s   .mid_lp
        moveq   #-1,d7
.mid_lp:
        move.w  d0,(a0)+
        move.w  d1,(a0)+
        move.w  d2,(a0)+
        move.w  d7,(a0)+
        dbra    d3,.mid_lp

.right_w:
        ; 3. Partial/full right group
        move.w  d6,d5
        bsr.s   .apply_mask_a0
.dn:    movem.l (sp)+,d0-d7/a0
.out:   rts

; Apply mask d5.w with color d4.w to 4 planes at (a0)+
.apply_mask_a0:
        move.w  d5,d7
        not.w   d7                  ; ~mask
        btst    #0,d4
        beq.s   .m0c
        or.w    d5,(a0)+
        bra.s   .m1
.m0c:   and.w   d7,(a0)+
.m1:    btst    #1,d4
        beq.s   .m1c
        or.w    d5,(a0)+
        bra.s   .m2
.m1c:   and.w   d7,(a0)+
.m2:    btst    #2,d4
        beq.s   .m2c
        or.w    d5,(a0)+
        bra.s   .m3
.m2c:   and.w   d7,(a0)+
.m3:    btst    #3,d4
        beq.s   .m3c
        or.w    d5,(a0)+
        rts
.m3c:   and.w   d7,(a0)+
        rts

ed_fill_rect:
        ; d0=x1, d1=y1, d2=x2, d3=y2, d4=color
        movem.l d1/d3,-(sp)
.fr:    bsr.w   ed_hline
        addq.w  #1,d1
        cmp.w   d3,d1
        ble.s   .fr
        movem.l (sp)+,d1/d3
        rts

ed_vline:
        ; Fast 160-byte-stride vertical line (d0=x, d1=y1, d3=y2, d4=color)
        cmpi.w  #319,d0
        bhi.w   .vo
        movem.l d0-d5/a0,-(sp)
        cmp.w   d1,d3
        bge.s   .vord
        exg     d1,d3
.vord:  tst.w   d3
        bmi.w   .vdn
        tst.w   d1
        bpl.s   .vc1
        moveq   #0,d1
.vc1:   cmpi.w  #199,d1
        bhi.w   .vdn
        cmpi.w  #199,d3
        bls.s   .vc3
        move.w  #199,d3
.vc3:   sub.w   d1,d3
        movea.l orig_base,a0
        movea.l O_SCR_BACK(a0),a0
        mulu.w  #160,d1
        adda.l  d1,a0
        move.w  d0,d2
        andi.w  #15,d2
        eori.w  #15,d2
        lsr.w   #4,d0
        lsl.w   #3,d0
        adda.w  d0,a0
        moveq   #0,d5
        bset    d2,d5
        move.w  d5,d0
        not.w   d0
.vlp:   btst    #0,d4
        beq.s   .vp0
        or.w    d5,(a0)
        bra.s   .vp1
.vp0:   and.w   d0,(a0)
.vp1:   btst    #1,d4
        beq.s   .vp2
        or.w    d5,2(a0)
        bra.s   .vp3
.vp2:   and.w   d0,2(a0)
.vp3:   btst    #2,d4
        beq.s   .vp4
        or.w    d5,4(a0)
        bra.s   .vp5
.vp4:   and.w   d0,4(a0)
.vp5:   btst    #3,d4
        beq.s   .vp6
        or.w    d5,6(a0)
        bra.s   .vpn
.vp6:   and.w   d0,6(a0)
.vpn:   lea     160(a0),a0
        dbra    d3,.vlp
.vdn:   movem.l (sp)+,d0-d5/a0
.vo:    rts

ed_frame_rect:
        ; d0=x1, d1=y1, d2=x2, d3=y2, d4=color
        movem.l d0-d3,-(sp)
        bsr.w   ed_hline            ; top
        exg     d1,d3
        bsr.w   ed_hline            ; bottom
        exg     d1,d3
        bsr.w   ed_vline            ; left
        exg     d0,d2
        bsr.w   ed_vline            ; right
        movem.l (sp)+,d0-d3
        rts

ed_box:
        ; Filled rect (d4=bg) + 1px border (d5=border)
        bsr.w   ed_fill_rect
        move.l  d4,-(sp)
        move.w  d5,d4
        bsr.w   ed_frame_rect
        move.l  (sp)+,d4
        rts

; Bresenham Line (d0=x0, d1=y0, d2=x1, d3=y1, d4=color)
ed_draw_line:
        movem.l d0-d7/a0-a2,-(sp)
        moveq   #1,d6               ; sx = +1 (set BEFORE sub.w so N flag is preserved!)
        move.w  d2,d5
        sub.w   d0,d5               ; dx
        bpl.s   .dx_p
        neg.w   d5
        moveq   #-1,d6
.dx_p:  movea.w #1,a0               ; sy = +1
        move.w  d3,d7
        sub.w   d1,d7               ; dy
        bpl.s   .dy_p
        neg.w   d7
        movea.w #-1,a0
.dy_p:  neg.w   d7                  ; -abs(dy)
        movea.w d5,a1
        adda.w  d7,a1               ; err = dx - dy
.llp:   bsr.w   ed_put_px
        cmp.w   d0,d2
        bne.s   .st
        cmp.w   d1,d3
        beq.s   .ldn
.st:    movea.w a1,a2
        adda.w  a1,a2               ; e2 = 2 * err
        cmpa.w  d7,a2
        blt.s   .chk_y
        adda.w  d7,a1
        add.w   d6,d0
.chk_y: cmpa.w  d5,a2
        bgt.s   .llp
        adda.w  d5,a1
        add.w   a0,d1
        bra.s   .llp
.ldn:   movem.l (sp)+,d0-d7/a0-a2
        rts

; Masked 9x11 Atari Arrow Mouse Cursor at (d0=mx, d1=my)
ed_draw_cursor:
        movem.l d0-d6/a0,-(sp)
        move.w  d0,d5
        move.w  d1,d6
        lea     ed_cursor_bmp(pc),a0
        moveq   #0,d3               ; row 0..10
.cy:    move.w  (a0)+,d2            ; outline mask (9 bits in 8..0)
        move.w  (a0)+,d4            ; white fill mask
        moveq   #8,d7               ; bit 8..0 -> dx 0..8
.cx:    btst    d7,d2
        beq.s   .cnx
        move.w  d5,d0
        move.w  #8,d1
        sub.w   d7,d1
        add.w   d1,d0
        move.w  d6,d1
        add.w   d3,d1
        movem.l d2-d4,-(sp)
        btst    d7,d4
        bne.s   .c_wht
        moveq   #0,d4               ; black border
        bra.s   .c_pl
.c_wht: moveq   #15,d4              ; white fill
.c_pl:  bsr.w   ed_put_px
        movem.l (sp)+,d2-d4
.cnx:   dbra    d7,.cx
        addq.w  #1,d3
        cmpi.w  #11,d3
        blt.s   .cy
        movem.l (sp)+,d0-d6/a0
        rts

ed_cursor_bmp:
        ; [outline_mask.w, fill_mask.w] (bit 8 = leftmost pixel)
        dc.w    $0100,$0000
        dc.w    $0180,$0000
        dc.w    $01c0,$0080
        dc.w    $01e0,$00c0
        dc.w    $01f0,$00e0
        dc.w    $01f8,$00f0
        dc.w    $01fc,$00f8
        dc.w    $01fe,$00fc
        dc.w    $01f0,$00c0
        dc.w    $01b0,$0000
        dc.w    $0030,$0000

; =============================================================================
; Crisp 4x6 Tiny UI Font Renderer (ASCII 32..95, 3x5 glyph in nibbles)
; =============================================================================
ed_fmt_dec2:
        ; d2.w (0..99) -> writes 2 ASCII digits to (a0)+
        andi.l  #$ffff,d2
        divu.w  #10,d2
        addi.b  #'0',d2
        move.b  d2,(a0)+
        swap    d2
        addi.b  #'0',d2
        move.b  d2,(a0)+
        rts

ed_print:
        ; Fast direct-planar 3x5 glyph renderer (25x faster than per-pixel!)
        ; a0 = null-term string, d0.w = x, d1.w = y, d2.w = color (0..15)
        cmpi.w  #195,d1
        bhi.w   .out_p
        movem.l d0-d7/a0-a3,-(sp)
        move.w  d0,d5               ; cur_x
        move.w  d2,d4               ; color
        movea.l orig_base,a2
        movea.l O_SCR_BACK(a2),a2
        mulu.w  #160,d1
        adda.l  d1,a2               ; base row ptr

.ch_lp: moveq   #0,d3
        move.b  (a0)+,d3
        beq.w   .done
        cmpi.b  #'a',d3
        bcs.s   .up_ok
        cmpi.b  #'z',d3
        bhi.s   .up_ok
        subi.b  #32,d3
.up_ok: subi.b  #32,d3
        bls.w   .adv                ; <= ' ' (space or ctrl) -> just advance +4px!
        cmpi.b  #64,d3
        bcc.w   .adv
        tst.w   d5
        bmi.w   .adv
        cmpi.w  #317,d5
        bhi.w   .adv

        mulu.w  #5,d3
        lea     ed_font3x5(pc),a1
        adda.w  d3,a1

        move.w  d5,d6
        lsr.w   #4,d6
        lsl.w   #3,d6
        lea     0(a2,d6.w),a3       ; a3 = first 16px plane group
        move.w  d5,d6
        andi.w  #15,d6              ; bit shift (0..15)
        moveq   #4,d7               ; 5 rows

.ry:    moveq   #0,d0
        move.b  (a1)+,d0
        beq.w   .nxr
        ror.l   #3,d0               ; bits 2..0 -> bits 31..29
        lsr.l   d6,d0               ; hi.w = group 0 mask, lo.w = group 1 spill mask
        move.w  d0,d1               ; save group 1 spill mask
        swap    d0                  ; d0.w = group 0 mask
        beq.s   .chk_g1
        move.w  d0,d2
        not.w   d2
        btst    #0,d4
        beq.s   .g0p0
        or.w    d0,(a3)
        bra.s   .g0p1
.g0p0:  and.w   d2,(a3)
.g0p1:  btst    #1,d4
        beq.s   .g0p2
        or.w    d0,2(a3)
        bra.s   .g0p3
.g0p2:  and.w   d2,2(a3)
.g0p3:  btst    #2,d4
        beq.s   .g0p4
        or.w    d0,4(a3)
        bra.s   .g0p5
.g0p4:  and.w   d2,4(a3)
.g0p5:  btst    #3,d4
        beq.s   .g0p6
        or.w    d0,6(a3)
        bra.s   .chk_g1
.g0p6:  and.w   d2,6(a3)

.chk_g1:
        tst.w   d1
        beq.s   .nxr
        move.w  d1,d2
        not.w   d2
        btst    #0,d4
        beq.s   .g1p0
        or.w    d1,8(a3)
        bra.s   .g1p1
.g1p0:  and.w   d2,8(a3)
.g1p1:  btst    #1,d4
        beq.s   .g1p2
        or.w    d1,10(a3)
        bra.s   .g1p3
.g1p2:  and.w   d2,10(a3)
.g1p3:  btst    #2,d4
        beq.s   .g1p4
        or.w    d1,12(a3)
        bra.s   .g1p5
.g1p4:  and.w   d2,12(a3)
.g1p5:  btst    #3,d4
        beq.s   .g1p6
        or.w    d1,14(a3)
        bra.s   .nxr
.g1p6:  and.w   d2,14(a3)

.nxr:   lea     160(a3),a3
        dbra    d7,.ry
.adv:   addq.w  #4,d5
        bra.w   .ch_lp
.done:  movem.l (sp)+,d0-d7/a0-a3
.out_p: rts

; 64 glyphs (ASCII 32..95), 5 rows x 3 bits (bits 2..0)
ed_font3x5:
        dc.b 0,0,0,0,0         ; 32 ' '
        dc.b 2,2,2,0,2         ; 33 '!'
        dc.b 5,5,0,0,0         ; 34 '"'
        dc.b 5,7,5,7,5         ; 35 '#'
        dc.b 3,6,2,3,6         ; 36 '$'
        dc.b 5,1,2,4,5         ; 37 '%'
        dc.b 2,5,2,5,3         ; 38 '&'
        dc.b 2,2,0,0,0         ; 39 '''
        dc.b 1,2,2,2,1         ; 40 '('
        dc.b 4,2,2,2,4         ; 41 ')'
        dc.b 5,2,7,2,5         ; 42 '*'
        dc.b 0,2,7,2,0         ; 43 '+'
        dc.b 0,0,0,2,4         ; 44 ','
        dc.b 0,0,7,0,0         ; 45 '-'
        dc.b 0,0,0,0,2         ; 46 '.'
        dc.b 1,1,2,4,4         ; 47 '/'
        dc.b 7,5,5,5,7         ; 48 '0'
        dc.b 2,6,2,2,7         ; 49 '1'
        dc.b 7,1,7,4,7         ; 50 '2'
        dc.b 7,1,3,1,7         ; 51 '3'
        dc.b 5,5,7,1,1         ; 52 '4'
        dc.b 7,4,7,1,7         ; 53 '5'
        dc.b 7,4,7,5,7         ; 54 '6'
        dc.b 7,1,2,2,2         ; 55 '7'
        dc.b 7,5,7,5,7         ; 56 '8'
        dc.b 7,5,7,1,7         ; 57 '9'
        dc.b 0,2,0,2,0         ; 58 ':'
        dc.b 0,2,0,2,4         ; 59 ';'
        dc.b 1,2,4,2,1         ; 60 '<'
        dc.b 0,7,0,7,0         ; 61 '='
        dc.b 4,2,1,2,4         ; 62 '>'
        dc.b 7,1,2,0,2         ; 63 '?'
        dc.b 7,5,7,4,7         ; 64 '@'
        dc.b 2,5,7,5,5         ; 65 'A'
        dc.b 6,5,6,5,6         ; 66 'B'
        dc.b 3,4,4,4,3         ; 67 'C'
        dc.b 6,5,5,5,6         ; 68 'D'
        dc.b 7,4,6,4,7         ; 69 'E'
        dc.b 7,4,6,4,4         ; 70 'F'
        dc.b 3,4,5,5,3         ; 71 'G'
        dc.b 5,5,7,5,5         ; 72 'H'
        dc.b 7,2,2,2,7         ; 73 'I'
        dc.b 1,1,1,5,2         ; 74 'J'
        dc.b 5,5,6,5,5         ; 75 'K'
        dc.b 4,4,4,4,7         ; 76 'L'
        dc.b 5,7,7,5,5         ; 77 'M'
        dc.b 5,7,7,7,5         ; 78 'N'
        dc.b 2,5,5,5,2         ; 79 'O'
        dc.b 6,5,6,4,4         ; 80 'P'
        dc.b 2,5,5,7,3         ; 81 'Q'
        dc.b 6,5,6,5,5         ; 82 'R'
        dc.b 3,4,2,1,6         ; 83 'S'
        dc.b 7,2,2,2,2         ; 84 'T'
        dc.b 5,5,5,5,7         ; 85 'U'
        dc.b 5,5,5,5,2         ; 86 'V'
        dc.b 5,5,7,7,5         ; 87 'W'
        dc.b 5,5,2,5,5         ; 88 'X'
        dc.b 5,5,2,2,2         ; 89 'Y'
        dc.b 7,1,2,4,7         ; 90 'Z'
        dc.b 3,2,2,2,3         ; 91 '['
        dc.b 4,4,2,1,1         ; 92 '\'
        dc.b 6,2,2,2,6         ; 93 ']'
        dc.b 2,5,0,0,0         ; 94 '^'
        dc.b 0,0,0,0,7         ; 95 '_'
        even

; =============================================================================
; Static Tables & UI Strings
; =============================================================================
ed_tile_palette:
        ; 36 entries: [ascii_char, tile_id]
        dc.b '.', $18,  '0', $19,  '1', $1a,  '~', $1d,  '#', $1e,  '-', $1c
        dc.b '|', $20,  ']', $21,  '=', $1f,  '^', $24,  '\', $27,  '<', $25
        dc.b '>', $26,  'f', $01,  'g', $00,  'w', $03,  'x', $02,  '_', $05
        dc.b '2', $3b,  '3', $3a,  '4', $3c,  '5', $3d,  '6', $3e,  '*', $04
        dc.b ':', $33,  ';', $34,  'B', $28,  'K', $1b,  $9c, $3f,  'T', $2f
        dc.b '{', $22,  '}', $23,  ')', $14,  '(', $15,  '0', $35,  '.', $30
        even

ed_tile_names:
        ; 36 x 10-byte null-terminated labels
        dc.b "EMPTY AIR",0, "BRICK A  ",0, "BRICK B  ",0, "STONE A  ",0, "STONE B  ",0, "PLATFORM ",0
        dc.b "LADDER   ",0, "LADDER BG",0, "BEAM     ",0, "SPIKES UP",0, "SPIKES DN",0, "SPIKES LT",0
        dc.b "SPIKES RT",0, "FIRE TOP ",0, "FIRE BASE",0, "WATER TOP",0, "WATER BAS",0, "ACID FLR ",0
        dc.b "CARVED 1 ",0, "CARVED 2 ",0, "CARVED 3 ",0, "CARVED 4 ",0, "CARVED 5 ",0, "DECOR    ",0
        dc.b "PILLAR T ",0, "PILLAR B ",0, "BOW ITEM ",0, "KEY ITEM ",0, "TOMB EXIT",0, "STEP TRIG",0
        dc.b "TRAP L   ",0, "TRAP R   ",0, "AIMED L  ",0, "AIMED R  ",0, "BRIDGE 35",0, "AIR 30   ",0
        even

ed_obj_kind_names:
        ; 15 x 10-byte labels
        dc.b "YA SALAM ",0
        dc.b "MUMMY    ",0
        dc.b "SNAKE    ",0
        dc.b "ICE BLK  ",0
        dc.b "FIREBALL ",0
        dc.b "PLATFORM ",0
        dc.b "TELEPORT ",0
        dc.b "KEY CHST ",0
        dc.b "SARCOPH. ",0
        dc.b "TRAP L < ",0
        dc.b "TRAP R > ",0
        dc.b "ARROWS   ",0
        dc.b "HOURGLAS ",0
        dc.b "TREASURE ",0
        dc.b "CHECKPNT ",0
        even

str_bb_tile:    dc.b "TILE",0
str_bb_5rec:    dc.b "5REC",0
str_bb_pri:     dc.b "PRI",0
str_bb_alt:     dc.b "ALT",0
str_bb_obj:     dc.b "OBJ",0
str_bb_trig:    dc.b "TRIG",0
str_bb_time:    dc.b "TIME",0
str_bb_testr:   dc.b "TESTR",0
str_bb_play:    dc.b "PLAY",0
str_bb_file:    dc.b "FILE",0

str_all_btn:    dc.b "GRID..",0
str_x_btn:      dc.b "X",0
str_up_btn:     dc.b "UP ^",0
str_dn_btn:     dc.b "DN V",0
str_cl_btn:     dc.b "CLOSE",0
str_del_btn:    dc.b "DEL",0
str_cp:         dc.b "CP",0
str_st_tag:     dc.b "ST",0

str_inact_rm:   dc.b "INACTIVE ROOM - PAINT TO ENABLE",0
str_click_place:dc.b "- CLICK ROOM TO PLACE",0
str_insp_val:   dc.b "COUNT:    [-]      [+]",0
str_insp_pat:   dc.b "[L-] [L+]  [R-] [R+]   [SPD]  [DIR]  [HP+]  [FIR]",0
str_insp_plat:  dc.b "[L-] [L+]  [R-] [R+]   [SPD]  [DIR]",0
str_insp_q:     dc.b "[TYPE: ICE/FIR/RCK]   [DIR: </0/>]   [INF/TIMED]",0
str_insp_x:     dc.b "TELEPORT: [CLICK DEST]     [1-SHOT / REUSABLE]",0
str_insp_drop:  dc.b "DROP:  [NONE] [KEY]  [BOW]  [ARW]  [HGL]  [GEM]",0
str_insp_door:  dc.b "DROP:  [NONE] [KEY]  [BOW]  [ARW]  [HGL]  [GEM]  [HP+]",0
str_insp_lau:   dc.b "[PER-]   [PER+]   [ARROW SPD]",0
str_prog_hdr:   dc.b "BUILDING & LOADING TOMB...",0

str_trig_bar:   dc.b "[+SW]   [+TRAP]   [A:TILE]  [B:TILE]  [1X/CY]                   [FREE]",0
str_t_sw:       dc.b "[+SW]",0
str_t_tr:       dc.b "[+TRAP]",0

str_time_bar:   dc.b "[S-] STG:   [S+]   [T-]      [T+]    [PAINT]       [+GATE]",0
str_tm_pnt:     dc.b "[PAINT]",0
str_tm_gat:     dc.b "[+GATE]",0

str_mt_hdr:     dc.b "RECENT 5 (TOP) & SCROLLABLE TILE GRID:",0
str_mo_hdr:     dc.b "SELECT OBJECT / ENEMY TO PLACE:",0
str_mo_cp:      dc.b "PLACE CHECKPOINT",0
str_mm_hdr:     dc.b "8X4 WORLD MAP (CLICK ROOM TO JUMP):",0
str_mm_btns:    dc.b "[ON/OFF]   [CLEAR]    [COPY]    [PASTE]    [OK]",0

str_mf_hdr:     dc.b "TOMB ARCHITECT - FILE & PRESETS",0
str_mf_r1:      dc.b "[T1]   [T2]   [T3]   [T4]   [T5]     [NEW BLANK]",0
str_mf_r2:      dc.b "SAVE DISK:      [S1]    [S2]    [S3]    [S4]",0
str_mf_r3:      dc.b "LOAD DISK:      [L1]    [L2]    [L3]    [L4]",0
str_mf_gon:     dc.b "[TEST GEAR: ON ]",0
str_mf_goff:    dc.b "[TEST GEAR: OFF]",0
str_mf_gdon:    dc.b "[GOD MODE: ON ]",0
str_mf_gdoff:   dc.b "[GOD MODE: OFF]",0
str_mf_res:     dc.b "BACK TO EDITOR",0
str_mf_exit:    dc.b "EXIT TO MENU",0

msg_welcome:    dc.b "TOMB ARCHITECT READY! ESC EXITS TEST",0
msg_stopped:    dc.b "RETURNED FROM TEST PLAY",0
msg_died:       dc.b "OUT OF LIVES - BACK IN EDITOR",0
msg_cleared:    dc.b "TOMB EXIT REACHED! NICE WORK!",0
msg_picked:     dc.b "EYEDROPPER PICKED TILE",0
msg_start_set:  dc.b "YA SALAM TOMB START UPDATED",0
msg_sw_armed:   dc.b "SWITCH ARMED - CLICK TRAP TO WIRE!",0
msg_wired:      dc.b "LINKED TRAP TO ARMED SWITCH!",0
msg_rm_cleared: dc.b "ROOM CLEARED",0
msg_copied:     dc.b "ROOM COPIED TO CLIPBOARD",0
msg_pasted:     dc.b "ROOM PASTED FROM CLIPBOARD",0
msg_loaded_orig:dc.b "LOADED ORIGINAL TOMB INTO EDITOR",0
msg_new_tomb:   dc.b "NEW BLANK TOMB CREATED",0
msg_saved_ok:   dc.b "SAVED CUSTOM.TMB TO DISK!",0
msg_saved_warn: dc.b "SAVED (WARN: START IN EMPTY ROOM!)",0
msg_undo_ok:    dc.b "UNDO / REDO APPLIED TO ROOM",0
msg_undo_none:  dc.b "NOTHING TO UNDO IN THIS ROOM",0
msg_loaded_ok:  dc.b "LOADED CUSTOM.TMB FROM DISK!",0
msg_disk_err:   dc.b "DISK FILE ERROR / NOT FOUND",0
msg_tp_arm:     dc.b "CLICK ANY ROOM TILE TO SET TELEPORT!",0
msg_tp_set:     dc.b "TELEPORT DESTINATION UPDATED!",0
        even

; =============================================================================
; Editor BSS Workspace
; =============================================================================
        section bss
        even
ed_old_mousevec:    ds.l 1
ed_mx:              ds.w 1
ed_my:              ds.w 1
ed_sel_obj:         ds.w 1
ed_tp_arm_obj:      ds.w 1
ed_tile_scroll:     ds.w 1
ed_msg_timer:       ds.w 1
ed_start_x:         ds.w 1
ed_start_y:         ds.w 1
ed_timer_param:     ds.w 1

ed_initialized:     ds.b 1
in_test_mode:       ds.b 1
use_custom_tomb:    ds.b 1
has_compiled_tomb:  ds.b 1
ed_raw_btn:         ds.b 1
ed_prev_btn:        ds.b 1
ed_btn_held:        ds.b 1
ed_isr_lclick:      ds.b 1
ed_isr_rclick:      ds.b 1
ed_lclick:          ds.b 1
ed_rclick:          ds.b 1
ed_key_ascii:       ds.b 1
ed_key_scan:        ds.b 1
ed_exit_req:        ds.b 1
ed_launch_req:      ds.b 1
ed_cur_room:        ds.b 1
ed_cur_char:        ds.b 1
ed_mode:            ds.b 1
ed_layer:           ds.b 1
ed_modal:           ds.b 1
ed_show_recent:     ds.b 1
ed_pick_target:     ds.b 1
ed_cur_obj_kind:    ds.b 1
ed_trig_tool:       ds.b 1
ed_wire_sw:         ds.b 1
ed_cur_stg:         ds.b 1
ed_cur_sec:         ds.b 1
ed_time_sub:        ds.b 1
ed_test_gear:       ds.b 1
ed_clip_valid:      ds.b 1
ed_room_test_set:   ds.b 1
ed_test_tx:         ds.b 1
ed_test_ty:         ds.b 1
        even

ed_recent_chars:    ds.b 6
ed_fname_buf:       ds.b 20
ed_tmp_str:         ds.b 16
ed_msg_buf:         ds.b 44
ed_cust_line:       ds.b 44
ed_sum_line:        ds.b 44
ed_undo_rm_id:      ds.b 1
        even
ed_undo_pri:        ds.b 120
ed_undo_alt:        ds.b 120
ed_undo_stg:        ds.b 120
ed_undo_sec:        ds.b 120
ed_anc_tab:         ds.l 26
ed_sec_used:        ds.b 256
ed_rm_has_stg:      ds.b 32

ed_room_active:     ds.b 32
ed_pri_tiles:       ds.b 3840
ed_alt_tiles:       ds.b 3840
ed_morph_stg:       ds.b 3840
ed_morph_sec:       ds.b 3840
        even
ed_objs:            ds.b ED_MAX_OBJS*ED_OBJ_SIZE
compiled_tomb_buf:  ds.b ED_COMP_MAX
        even
