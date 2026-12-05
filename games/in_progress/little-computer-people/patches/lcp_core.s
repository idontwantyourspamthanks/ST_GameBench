; Little Computer People -- Core 68000 Patch (v0.4: Coroutines + Smart Parser + P2 Name)
; Assembled with: vasmm68k_mot -quiet -Ftos
;
; Entry jump table at offset 0 (15 entries * 4 bytes = 60 bytes):
;   +0:  init_patch
;   +4:  read_timers
;   +8:  title_credit
;   +12: p2_init
;   +16: p2_render_hook
;   +20: coro_enable
;   +24: coro_p2_wait_hook
;   +28: coro_tick_hook
;   +32: coro_event_gate
;   +36: coro_act_gate
;   +40: coro_guard_body
;   +44: coro_guard_head
;   +48: parser_hook
;   +52: reply_hold_hook
;   +56: spare
;
; Import table at offset 60 (80 longs = 320 bytes, relocated by lcp_patch.py):

        bra.w   init_patch
        bra.w   read_timers
        bra.w   title_credit
        bra.w   p2_init
        bra.w   p2_render_hook
        bra.w   coro_enable
        bra.w   coro_p2_wait_hook
        bra.w   coro_tick_hook
        bra.w   coro_event_gate
        bra.w   coro_act_gate
        bra.w   coro_guard_body
        bra.w   coro_guard_head
        bra.w   parser_hook
        bra.w   reply_hold_hook
        rts
        dc.w    0

; --- 25 core imports (60..156) ---
imp_6680:   dc.l    $6680
imp_6576:   dc.l    $6576
imp_16ea8:  dc.l    $16ea8
imp_1a399:  dc.l    $1a399
imp_167b0:  dc.l    $167b0
imp_1605c:  dc.l    $1605c
imp_16ae4:  dc.l    $16ae4
imp_6428:   dc.l    $6428
imp_169b4:  dc.l    $169b4
imp_2f8b0:  dc.l    $2f8b0
imp_2d23c:  dc.l    $2d23c
imp_40212:  dc.l    $40212
imp_44134:  dc.l    $44134
imp_43a26:  dc.l    $43a26
imp_43a36:  dc.l    $43a36
imp_43b24:  dc.l    $43b24
imp_4410c:  dc.l    $4410c
imp_2f78a:  dc.l    $2f78a
imp_43a46:  dc.l    $43a46
imp_19bb2:  dc.l    $19bb2
imp_19f8c:  dc.l    $19f8c
imp_19c9e:  dc.l    $19c9e
imp_19d58:  dc.l    $19d58
imp_16368:  dc.l    $16368
imp_1ba2c:  dc.l    $1ba2c

; --- 20 coroutine/parser/UI imports (160..236) ---
imp_5ce2:   dc.l    $5ce2
imp_6038:   dc.l    $6038
imp_5faa:   dc.l    $5faa
imp_156a6:  dc.l    $156a6
imp_158e4:  dc.l    $158e4
imp_15138:  dc.l    $15138
imp_5d00:   dc.l    $5d00
imp_44008:  dc.l    $44008
imp_19b84:  dc.l    $19b84
imp_401aa:  dc.l    $401aa
imp_1b6da:  dc.l    $1b6da
imp_19b8c:  dc.l    $19b8c
imp_19b8e:  dc.l    $19b8e
imp_3d28a:  dc.l    $3d28a
imp_3b9d0:  dc.l    $3b9d0
imp_43fe4:  dc.l    $43fe4
imp_16d5a:  dc.l    $16d5a
imp_16dcc:  dc.l    $16dcc
imp_4022e:  dc.l    $4022e
imp_1a389:  dc.l    $1a389
imp_3d00c:  dc.l    $3d00c
imp_43ea0:  dc.l    $43ea0

; --- 35 per-person context global pointers (248..384; 82 total imports at 60..384) ---
ctx_ptrs:
        dc.l    $44134                  ; [0]  x
        dc.l    $44136                  ; [1]  y
        dc.l    $3cfcc                  ; [2]  goal_x
        dc.l    $3cfce                  ; [3]  goal_y
        dc.l    $2ccec                  ; [4]  wp_x
        dc.l    $2cf82                  ; [5]  wp_y
        dc.l    $1a07c                  ; [6]  on_stairs
        dc.l    $40080                  ; [7]  body_anim
        dc.l    $2cc76                  ; [8]  body_flip
        dc.l    $19b98                  ; [9]  head_dir
        dc.l    $40238                  ; [10] last_head_dir
        dc.l    $43a5c                  ; [11] step_snd
imp_3b9c2:  dc.l    $3b9c2              ; [12] carrying
        dc.l    $19b96                  ; [13] head_cur_dir
        dc.l    $19b9a                  ; [14] head_behavior_mode
        dc.l    $1ba2a                  ; [15] head_look_timer
        dc.l    $401e0                  ; [16] head_mood
        dc.l    $402fa                  ; [17] head_base_frame
        dc.l    $4a25e                  ; [18] head_flip
imp_19b9e:  dc.l    $19b9e              ; [19] cur_act
        dc.l    $3b336                  ; [20] last_act
        dc.l    $1c864                  ; [21] in_event
        dc.l    $401f6                  ; [22] thirst
        dc.l    $401fc                  ; [23] hunger
        dc.l    $2ccfe                  ; [24] urg1
        dc.l    $40202                  ; [25] urg2
        dc.l    $19baa                  ; [26] daily1
        dc.l    $19bac                  ; [27] daily2
        dc.l    $19bae                  ; [28] daily3
        dc.l    $19bb0                  ; [29] daily4
        dc.l    $2cce0                  ; [30] unint_walk
imp_2cce2:  dc.l    $2cce2              ; [31] hidden
imp_37ea2:  dc.l    $37ea2              ; [32] invis
        dc.l    $401f2                  ; [33] sitting
        dc.l    $2f77c                  ; [34] carry_id

; ---------------------------------------------------------------------------
; init_patch: called from 0x055a2 (replacing bsr.w $6680 + bsr.w $6576)
; ---------------------------------------------------------------------------
init_patch:
        movem.l d0-d2/a0-a2,-(a7)
        pea     install_vbl(pc)
        move.w  #$26,-(a7)              ; XBIOS Supexec
        trap    #$e
        addq.l  #$6,a7
        move.w  is_falcon(pc),d0
        beq.s   .not_fal
        move.w  #-1,-(a7)
        move.w  #$58,-(a7)              ; VsetMode(-1)
        trap    #$e
        addq.l  #4,a7
        move.w  d0,d1
        andi.w  #$0030,d0               ; preserve VGA | PAL
        ori.w   #$0082,d0               ; STMODES | BPS4 (320x200 16-col)
        btst    #4,d1                   ; VGA?
        beq.s   .fal_rgb
        ori.w   #$0100,d0               ; VERTFLAG
.fal_rgb:
        move.w  d0,-(a7)
        move.w  #3,-(a7)
        move.l  #-1,-(a7)
        move.l  #-1,-(a7)
        move.w  #5,-(a7)                ; VsetScreen(-1, -1, 3, mode)
        trap    #$e
        lea     14(a7),a7
.not_fal:
        movem.l (a7)+,d0-d2/a0-a2
        movea.l imp_6680(pc),a0
        jsr     (a0)
        movea.l imp_6576(pc),a0
        jmp     (a0)

install_vbl:
        lea     is_falcon(pc),a1
        clr.w   (a1)
        move.l  $5a0.w,d0
        beq.s   .vdo_done
        movea.l d0,a0
.ck_vdo:
        move.l  (a0)+,d0
        beq.s   .vdo_done
        move.l  (a0)+,d1
        cmpi.l  #$5f56444f,d0           ; '_VDO'
        bne.s   .ck_vdo
        cmpi.l  #$00030000,d1
        bne.s   .vdo_done
        move.w  #1,(a1)
.vdo_done:
        lea     mirror_hz200(pc),a0
        move.w  $4bc.w,(a0)+
        move.l  $462.w,(a0)

        move.w  $454.w,d0
        subq.w  #$1,d0
        bmi.s   .done
        movea.l $456.w,a0
.find:
        tst.l   (a0)
        beq.s   .found
        addq.l  #$4,a0
        dbf     d0,.find
        bra.s   .done
.found:
        lea     vbl_mirror(pc),a1
        move.l  a1,(a0)
.done:
        rts

vbl_mirror:
        lea     mirror_hz200(pc),a0
        move.w  $4bc.w,(a0)+
        move.l  $462.w,(a0)
        rts
is_falcon:
        dc.w    0

; ---------------------------------------------------------------------------
; read_timers: called from 0x1513c in sub_15138
; ---------------------------------------------------------------------------
read_timers:
        move.w  mirror_hz200(pc),-$16(a6)
        move.l  mirror_vbclock(pc),-$32(a6)
        rts

; ---------------------------------------------------------------------------
; title_credit: called from 0x06e42 (replacing NAME: draw)
; ---------------------------------------------------------------------------
title_credit:
        move.w  #$09,-(a7)              ; color 9 ($631 gold)
        move.w  #$9e,-(a7)              ; y = 158
        move.w  #$40,-(a7)              ; x = 64
        pea     credit_str(pc)
        movea.l imp_16ea8(pc),a0
        jsr     (a0)
        adda.l  #$0a,a7

        move.w  -$0a(a6),-(a7)
        move.w  #$6e,-(a7)
        move.w  #$50,-(a7)
        move.l  imp_1a399(pc),-(a7)
        movea.l imp_16ea8(pc),a0
        jsr     (a0)
        adda.l  #$0a,a7
        rts

; ---------------------------------------------------------------------------
; ctx_save / ctx_load: copy 35 words between engine globals and buffer (a0)
; ---------------------------------------------------------------------------
ctx_save:
        lea     ctx_ptrs(pc),a1
        moveq   #34,d0
.cs_lp:
        movea.l (a1)+,a2
        move.w  (a2),(a0)+
        dbf     d0,.cs_lp
        rts

ctx_load:
        lea     ctx_ptrs(pc),a1
        moveq   #34,d0
.cl_lp:
        movea.l (a1)+,a2
        move.w  (a0)+,(a2)
        dbf     d0,.cl_lp
        rts

; ---------------------------------------------------------------------------
; coro_yield: cooperative context switch between LCP 0 and LCP 1
; ---------------------------------------------------------------------------
coro_yield:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  cur_lcp(pc),d0
        bne.s   .from_1

        lea     coro_sp0(pc),a0
        move.l  a7,(a0)
        lea     coro_ctx0(pc),a0
        bsr.s   ctx_save
        lea     coro_ctx1(pc),a0
        bsr.s   ctx_load
        lea     cur_lcp(pc),a0
        move.w  #$1,(a0)
        movea.l coro_sp1(pc),a7
        movem.l (a7)+,d0-d7/a0-a6
        rts

.from_1:
        lea     coro_sp1(pc),a0
        move.l  a7,(a0)
        lea     coro_ctx1(pc),a0
        bsr.s   ctx_save
        lea     coro_ctx0(pc),a0
        bsr.s   ctx_load
        lea     cur_lcp(pc),a0
        clr.w   (a0)
        movea.l coro_sp0(pc),a7
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---------------------------------------------------------------------------
; p2_coro_main: LCP 2's main AI loop running on its 4 KB stack
; ---------------------------------------------------------------------------
p2_coro_main:
        clr.w   -(a7)
        movea.l imp_156a6(pc),a0
        jsr     (a0)
        addq.l  #$2,a7
.p2_loop:
        movea.l imp_5ce2(pc),a0
        jsr     (a0)
        clr.w   -(a7)
        movea.l imp_156a6(pc),a0
        jsr     (a0)
        addq.l  #$2,a7
        bra.s   .p2_loop

; ---------------------------------------------------------------------------
; trim_name: copy up to 10 chars from (a0) to (a1), stopping at '.' / CR / LF / 0
; Also writes uppercase version to (a2).
; ---------------------------------------------------------------------------
trim_name:
        moveq   #9,d1
.tn_lp:
        move.b  (a0)+,d0
        beq.s   .tn_done
        cmpi.b  #'.',d0
        beq.s   .tn_done
        cmpi.b  #$0d,d0
        beq.s   .tn_done
        cmpi.b  #$0a,d0
        beq.s   .tn_done
        cmpi.b  #' ',d0
        beq.s   .tn_done
        move.b  d0,(a1)+
        cmpi.b  #'a',d0
        blt.s   .tn_up
        cmpi.b  #'z',d0
        bgt.s   .tn_up
        subi.b  #$20,d0
.tn_up:
        move.b  d0,(a2)+
        dbf     d1,.tn_lp
.tn_done:
        clr.b   (a1)
        clr.b   (a2)
        rts

; ---------------------------------------------------------------------------
; p2_init: called from 0x056c2 (replacing jsr $167b0.l)
; ---------------------------------------------------------------------------
p2_init:
        movea.l imp_167b0(pc),a0
        jsr     (a0)
        movem.l d0-d7/a0-a5,-(a7)

        lea     p2_enabled(pc),a0
        clr.w   (a0)
        lea     p2_ready(pc),a0
        clr.w   (a0)
        lea     cur_lcp(pc),a0
        clr.w   (a0)
        lea     coro_active(pc),a0
        clr.w   (a0)
        lea     event_wait_ticks(pc),a0
        clr.w   (a0)
        lea     reply_hold(pc),a0
        clr.w   (a0)
        lea     joke_idx(pc),a0
        clr.w   (a0)
        lea     lcp_active_act(pc),a0
        move.w  #$ffff,(a0)+
        move.w  #$ffff,(a0)+
        move.w  #$ffff,(a0)+             ; cmd_mailbox[0] = -1
        move.w  #$ffff,(a0)              ; cmd_mailbox[1] = -1

        ; Copy & trim LCP 1 name from $4022e
        movea.l imp_4022e(pc),a0
        lea     p1_name(pc),a1
        lea     p1_name_up(pc),a2
        bsr.w   trim_name
        move.b  p1_name(pc),d0
        bne.s   .p1_named
        lea     p1_name(pc),a0
        lea     p1_name_up(pc),a1
        move.l  #'JACK',(a0)
        clr.b   $4(a0)
        move.l  #'JACK',(a1)
        clr.b   $4(a1)
.p1_named:

        ; Load or generate LCP 2 identity (hyber2)
        bsr.w   init_p2_identity

        ; Malloc(40960): 0..35400 sprite buffers, 36864..40960 LCP 2 4 KB stack
        move.l  #$a000,-(a7)
        move.w  #$48,-(a7)
        trap    #$1
        addq.l  #$6,a7
        tst.l   d0
        ble.w   .init_done

        lea     p2_mem(pc),a0
        move.l  d0,(a0)
        movea.l d0,a4

        ; Load PE?.LCP (using hyber2_pe)
        move.w  hyber2_pe(pc),d0
        add.w   #$30,d0
        lea     p2_pe_name(pc),a0
        move.b  d0,$2(a0)
        lea     16464(a4),a1
        move.l  a1,-(a7)
        move.l  a0,-(a7)
        movea.l imp_6428(pc),a2
        jsr     (a2)
        addq.l  #$8,a7

        ; Precompute 66 head masks
        move.l  a4,d5
        add.l   #16464,d5
        move.l  a4,d6
        add.l   #27552,d6
        moveq   #65,d7
.mask_loop:
        move.w  #$15,-(a7)
        move.l  d6,-(a7)
        move.l  d5,-(a7)
        movea.l imp_169b4(pc),a0
        jsr     (a0)
        adda.l  #$0a,a7
        add.l   #168,d5
        add.l   #84,d6
        dbf     d7,.mask_loop

        ; Zero coro_ctx1 (35 words) then set initial LCP 2 state
        lea     coro_ctx1(pc),a0
        moveq   #34,d0
.z_ctx:
        clr.w   (a0)+
        dbf     d0,.z_ctx

        lea     coro_ctx1(pc),a0
        move.w  #240,$00(a0)
        move.w  #198,$02(a0)
        move.w  #8,$0e(a0)
        move.w  #1,$10(a0)
        move.w  #$42,$1c(a0)
        move.w  #5,$1e(a0)
        move.w  #1,$20(a0)
        move.w  #7,$22(a0)
        move.w  #$ffff,$28(a0)

        ; Build initial coroutine stack frame on p2_mem + 40960
        movea.l a4,a1
        adda.l  #40960,a1
        lea     p2_coro_main(pc),a2
        move.l  a2,-(a1)
        moveq   #14,d0
.z_stk:
        clr.l   -(a1)
        dbf     d0,.z_stk
        lea     coro_sp1(pc),a0
        move.l  a1,(a0)

        lea     p2_enabled(pc),a0
        move.w  #$1,(a0)

        lea     coro_ctx1(pc),a3
        bsr.w   p2_update_shifted_ctx

.init_done:
        movem.l (a7)+,d0-d7/a0-a5
        rts

; ---------------------------------------------------------------------------
; init_p2_identity: load DATA\HYBER2 or pick random name from DATA\NAMES
; ---------------------------------------------------------------------------
init_p2_identity:
        clr.w   -(a7)
        pea     hyber2_fname(pc)
        move.w  #$3d,-(a7)              ; Fopen
        trap    #$1
        addq.l  #$8,a7
        tst.w   d0
        bmi.s   .gen_new

        move.w  d0,d6
        pea     hyber2_pe(pc)
        move.l  #16,-(a7)
        move.w  d6,-(a7)
        move.w  #$3f,-(a7)              ; Fread
        trap    #$1
        adda.l  #$0c,a7
        move.w  d6,-(a7)
        move.w  #$3e,-(a7)              ; Fclose
        trap    #$1
        addq.l  #$4,a7

        move.w  hyber2_pe(pc),d0
        cmpi.w  #$2,d0
        blt.s   .gen_new
        cmpi.w  #$6,d0
        bgt.s   .gen_new
        lea     hyber2_raw(pc),a0
        tst.b   (a0)
        beq.s   .gen_new
        lea     p2_name(pc),a1
        lea     p2_name_up(pc),a2
        bsr.w   trim_name
        rts

.gen_new:
        ; Pick distinct head PE?.LCP
        movea.l imp_40212(pc),a0
        move.w  (a0),d0
        addq.w  #$1,d0
        cmpi.w  #$6,d0
        ble.s   .gp_ok
        moveq   #$2,d0
.gp_ok:
        lea     hyber2_pe(pc),a0
        move.w  d0,(a0)

        ; Compute pseudo-random index 0..265 from mirror_hz200 + p1_name
        move.w  mirror_hz200(pc),d0
        mulu.w  #37,d0
        lea     p1_name(pc),a0
        add.b   (a0),d0
        andi.l  #$ffff,d0
        divu.w  #266,d0
        swap    d0                      ; d0.w = 0..265
        move.w  d0,d5

        ; Open DATA\NAMES
        clr.w   -(a7)
        move.l  imp_1a389(pc),-(a7)
        move.w  #$3d,-(a7)
        trap    #$1
        addq.l  #$8,a7
        tst.w   d0
        bmi.s   .fallback_name
        move.w  d0,d6

        mulu.w  #10,d5
        clr.w   -(a7)
        move.w  d6,-(a7)
        move.l  d5,-(a7)
        move.w  #$42,-(a7)              ; Fseek
        trap    #$1
        adda.l  #$0a,a7

        pea     hyber2_raw(pc)
        move.l  #10,-(a7)
        move.w  d6,-(a7)
        move.w  #$3f,-(a7)
        trap    #$1
        adda.l  #$0c,a7

        move.w  d6,-(a7)
        move.w  #$3e,-(a7)
        trap    #$1
        addq.l  #$4,a7

        lea     hyber2_raw(pc),a0
        lea     p2_name(pc),a1
        lea     p2_name_up(pc),a2
        bsr.w   trim_name

        ; Ensure P2 name != P1 name
        lea     p1_name_up(pc),a0
        lea     p2_name_up(pc),a1
        bsr.w   str_eq
        tst.w   d0
        beq.s   .save_hyber2
.fallback_name:
        lea     hyber2_raw(pc),a0
        move.l  #'Sam.',(a0)
        move.l  #'....',$4(a0)
        lea     p2_name(pc),a1
        lea     p2_name_up(pc),a2
        bsr.w   trim_name

.save_hyber2:
        clr.w   -(a7)
        pea     hyber2_fname(pc)
        move.w  #$3c,-(a7)              ; Fcreate
        trap    #$1
        addq.l  #$8,a7
        tst.w   d0
        bmi.s   .id_ret
        move.w  d0,d6
        pea     hyber2_pe(pc)
        move.l  #16,-(a7)
        move.w  d6,-(a7)
        move.w  #$40,-(a7)              ; Fwrite
        trap    #$1
        adda.l  #$0c,a7
        move.w  d6,-(a7)
        move.w  #$3e,-(a7)
        trap    #$1
        addq.l  #$4,a7
.id_ret:
        rts

; ---------------------------------------------------------------------------
; coro_enable: called from 0x05cc8 (replacing move.w #$5, $44008.l)
; ---------------------------------------------------------------------------
coro_enable:
        movea.l imp_44008(pc),a0
        move.w  #$5,(a0)
        move.w  p2_enabled(pc),d0
        beq.s   .ce_done
        lea     coro_active(pc),a0
        move.w  #$1,(a0)

        ; Welcome banner: "<P1> & <P2> ARE HOME! TYPE HELP"
        movem.l d0-d7/a0-a5,-(a7)
        lea     reply_buf(pc),a1
        lea     p1_name_up(pc),a0
        bsr.w   app_str
        lea     str_and(pc),a0
        bsr.w   app_str
        lea     p2_name_up(pc),a0
        bsr.w   app_str
        lea     str_welcome(pc),a0
        bsr.w   app_str
        clr.b   (a1)
        bsr.w   show_reply
        movem.l (a7)+,d0-d7/a0-a5
.ce_done:
        rts

; ---------------------------------------------------------------------------
; reply_hold_hook: called from 0x15c9e (replacing bsr.w $16d5a + subq.w #1,$3b9d0)
; Scrolls the top white bar up by 2 scanlines and decrements $3b9d0.
; ---------------------------------------------------------------------------
reply_hold_hook:
        movea.l imp_16d5a(pc),a0
        jsr     (a0)
        movea.l imp_3b9d0(pc),a0
        subq.w  #$1,(a0)
        rts

; ---------------------------------------------------------------------------
; clear_bar_rows: clears (d7 + 1) scanlines starting at row d6 via $16dcc
; Preserves all registers.
; ---------------------------------------------------------------------------
clear_bar_rows:
        movem.l d0-d7/a0-a5,-(a7)
.cbr_lp:
        move.w  d6,-(a7)
        movea.l imp_43fe4(pc),a0
        move.l  (a0),-(a7)
        movea.l imp_16dcc(pc),a0
        jsr     (a0)
        addq.l  #$6,a7
        addq.w  #$1,d6
        dbf     d7,.cbr_lp
        movem.l (a7)+,d0-d7/a0-a5
        rts

; ---------------------------------------------------------------------------
; show_reply: clears top white bar and draws reply_buf at (8, 10) in black
; ---------------------------------------------------------------------------
show_reply:
        movem.l d0-d7/a0-a5,-(a7)
        clr.w   d6
        moveq   #25,d7                  ; clear all 26 interior scanlines (0..25)
        bsr.s   clear_bar_rows

        clr.w   -(a7)                   ; color 0 (black)
        move.w  #$0a,-(a7)              ; y = 10 (scanlines 3..10, unclipped)
        move.w  #$08,-(a7)              ; x = 8
        pea     reply_buf(pc)
        movea.l imp_16ea8(pc),a0
        jsr     (a0)
        adda.l  #$0a,a7

        movea.l imp_3b9d0(pc),a0
        clr.w   (a0)                    ; do not block keyboard input
        lea     reply_hold(pc),a0
        move.w  #28,(a0)                ; ~3.5s hold before clearing/scrolling

        movea.l imp_43ea0(pc),a0
        move.w  (a0),d0
        bmi.s   .sr_done                ; never overwrite negative timer
        cmpi.w  #64,d0
        bge.s   .sr_done
        move.w  #64,(a0)                ; keep top bar visible long enough
.sr_done:
        movem.l (a7)+,d0-d7/a0-a5
        rts

; ---------------------------------------------------------------------------
; parser_hook: called from 0x15eaa (replacing bsr.w $1721c; move.w #$4,$3b9d0)
; Parses $3d28a with target routing, live-state replies, and fuzzy intents.
; ---------------------------------------------------------------------------
parser_hook:
        movem.l d0-d7/a0-a5,-(a7)

        ; 1. Normalize $3d28a -> parse_buf (uppercase, punctuation -> space)
        movea.l imp_3d28a(pc),a0
        lea     parse_buf(pc),a1
        moveq   #77,d7
.norm_lp:
        move.b  (a0)+,d0
        beq.s   .norm_done
        cmpi.b  #'a',d0
        blt.s   .n_chk
        cmpi.b  #'z',d0
        bgt.s   .n_chk
        subi.b  #$20,d0
        bra.s   .n_store
.n_chk:
        cmpi.b  #'A',d0
        bge.s   .n_store
        cmpi.b  #'0',d0
        blt.s   .n_spc
        cmpi.b  #'9',d0
        ble.s   .n_store
.n_spc:
        moveq   #' ',d0
.n_store:
        move.b  d0,(a1)+
        dbf     d7,.norm_lp
.norm_done:
        clr.b   (a1)

        ; Empty input?
        lea     parse_buf(pc),a0
.skip_sp:
        move.b  (a0)+,d0
        beq.w   .ph_done
        cmpi.b  #' ',d0
        beq.s   .skip_sp

        ; 2. Detect target: 0 = LCP1, 1 = LCP2, 2 = BOTH (default = 0)
        clr.w   d6                      ; d6 = target (0, 1, 2)
        lea     tok_both(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.s   .t_both
        lea     tok_all(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.s   .t_both
        lea     tok_guys(pc),a0
        bsr.w   has_word
        tst.w   d0
        beq.s   .chk_t2
.t_both:
        moveq   #$2,d6
        bra.s   .t_done
.chk_t2:
        lea     p2_name_up(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.s   .t_two
        lea     tok_p2(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.s   .t_two
        lea     tok_2(pc),a0
        bsr.w   has_word
        tst.w   d0
        beq.s   .t_done
.t_two:
        moveq   #$1,d6
.t_done:
        ; 3. Check profanity first (cheeky retort, never crashes or forwards)
        lea     sw_w_fuck(pc),a0
        bsr.w   has_prefix_or_typo
        tst.w   d0
        bne.w   .do_swear
        lea     sw_w_shit(pc),a0
        bsr.w   has_prefix_or_typo
        tst.w   d0
        bne.w   .do_swear
        lea     swear_word_tbl(pc),a4
.sw_lp:
        move.w  (a4)+,d0
        beq.s   .sw_none
        lea     swear_word_tbl(pc),a0
        adda.w  d0,a0
        bsr.w   has_word
        tst.w   d0
        bne.w   .do_swear
        bra.s   .sw_lp
.sw_none:
        ; 4. Check conversational / info queries
        lea     tok_help(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.w   .do_help

        lea     tok_who(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.w   .do_who
        lea     tok_names(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.w   .do_who

        lea     tok_joke(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.w   .do_joke

        lea     tok_how(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.w   .do_status
        lea     tok_status(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.w   .do_status
        lea     tok_where(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.w   .do_status
        lea     tok_doing(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.w   .do_status
        lea     tok_feel(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.w   .do_status

        ; 4. Scan intent table for action match (exact/prefix first, then 1-char typo)
        lea     intent_tbl(pc),a4
.it_loop:
        move.w  (a4)+,d5                ; activity ID or -1
        bmi.s   .no_action
        move.w  (a4)+,d0                ; offset from intent_tbl to keyword
        lea     intent_tbl(pc),a0
        adda.w  d0,a0
        bsr.w   has_prefix_or_typo
        tst.w   d0
        beq.s   .it_loop

        ; Matched action d5! Route to cmd_mailbox[0/1]
        lea     cmd_mailbox(pc),a0
        cmpi.w  #$2,d6
        beq.s   .q_both
        move.w  d6,d1
        add.w   d1,d1
        move.w  d5,(a0,d1.w)
        bra.s   .q_reply
.q_both:
        move.w  d5,(a0)
        move.w  d5,$2(a0)
.q_reply:
        lea     reply_buf(pc),a1
        cmpi.w  #$2,d6
        beq.s   .r_both
        tst.w   d6
        bne.s   .r_p2
        lea     p1_name_up(pc),a0
        bra.s   .r_name
.r_p2:
        lea     p2_name_up(pc),a0
        bra.s   .r_name
.r_both:
        lea     tok_both(pc),a0
.r_name:
        bsr.w   app_str
        lea     str_on_it(pc),a0
        bsr.w   app_str
        clr.b   (a1)
        bsr.w   show_reply
        bra.w   .ph_done

.no_action:
        ; Check greetings / thanks
        lea     tok_hello(pc),a0
        bsr.w   has_prefix_or_typo
        tst.w   d0
        bne.w   .do_greet
        lea     tok_hi(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.w   .do_greet
        lea     tok_hey(pc),a0
        bsr.w   has_word
        tst.w   d0
        bne.w   .do_greet
        lea     tok_thanks(pc),a0
        bsr.w   has_prefix_or_typo
        tst.w   d0
        bne.w   .do_thanks

        ; Helpful fallback
        lea     reply_buf(pc),a1
        lea     str_fallback(pc),a0
        bsr.w   app_str
        clr.b   (a1)
        bsr.w   show_reply
        bra.w   .ph_done

.do_help:
        lea     reply_buf(pc),a1
        lea     str_help(pc),a0
        bsr.w   app_str
        clr.b   (a1)
        bsr.w   show_reply
        bra.w   .ph_done

.do_who:
        lea     reply_buf(pc),a1
        lea     str_we_are(pc),a0
        bsr.w   app_str
        lea     p1_name_up(pc),a0
        bsr.w   app_str
        lea     str_and(pc),a0
        bsr.w   app_str
        lea     p2_name_up(pc),a0
        bsr.w   app_str
        move.b  #'!',(a1)+
        clr.b   (a1)
        bsr.w   show_reply
        bra.w   .ph_done

.do_joke:
        lea     joke_idx(pc),a0
        move.w  (a0),d0
        addq.w  #$1,d0
        andi.w  #$3,d0
        move.w  d0,(a0)
        add.w   d0,d0
        add.w   d0,d0
        lea     joke_ptrs(pc),a0
        move.l  (a0,d0.w),d1
        lea     joke_ptrs(pc),a0
        adda.l  d1,a0
        lea     reply_buf(pc),a1
        bsr.w   app_str
        clr.b   (a1)
        bsr.w   show_reply
        bra.w   .ph_done

.do_swear:
        lea     swear_idx(pc),a0
        move.w  (a0),d0
        addq.w  #$1,d0
        andi.w  #$3,d0
        move.w  d0,(a0)
        add.w   d0,d0
        add.w   d0,d0
        lea     swear_ptrs(pc),a0
        move.l  (a0,d0.w),d1
        lea     swear_ptrs(pc),a0
        adda.l  d1,a0
        lea     reply_buf(pc),a1
        bsr.w   app_str
        clr.b   (a1)
        bsr.w   show_reply
        bra.w   .ph_done

.do_greet:
        ; Queue wave (24) for target
        lea     cmd_mailbox(pc),a0
        cmpi.w  #$1,d6
        beq.s   .gr_p2
        move.w  #24,(a0)
        bra.s   .gr_msg
.gr_p2:
        move.w  #24,$2(a0)
.gr_msg:
        lea     reply_buf(pc),a1
        cmpi.w  #$1,d6
        beq.s   .gr_n2
        lea     p1_name_up(pc),a0
        bra.s   .gr_go
.gr_n2:
        lea     p2_name_up(pc),a0
.gr_go:
        bsr.w   app_str
        lea     str_greet(pc),a0
        bsr.w   app_str
        clr.b   (a1)
        bsr.w   show_reply
        bra.w   .ph_done

.do_thanks:
        lea     reply_buf(pc),a1
        lea     str_thanks(pc),a0
        bsr.w   app_str
        clr.b   (a1)
        bsr.w   show_reply
        bra.w   .ph_done

.do_status:
        ; Snapshot live state of target (0 = P1, 1 = P2)
        ; If cur_lcp == 0: P1 is live, P2 is in coro_ctx1
        ; (parser_hook always runs on LCP 0's stack -> cur_lcp == 0!)
        lea     reply_buf(pc),a1
        cmpi.w  #$1,d6
        beq.s   .st_p2
        lea     p1_name_up(pc),a0
        bsr.w   app_str
        movea.l imp_44134(pc),a0
        move.w  $2(a0),d3               ; y
        movea.l ctx_ptrs+16*4(pc),a0
        move.w  (a0),d4                 ; head_mood
        movea.l ctx_ptrs+23*4(pc),a0
        move.w  (a0),d5                 ; hunger
        bra.s   .st_fmt
.st_p2:
        lea     p2_name_up(pc),a0
        bsr.w   app_str
        lea     coro_ctx1(pc),a0
        move.w  $02(a0),d3              ; y
        move.w  $20(a0),d4              ; head_mood
        move.w  $2e(a0),d5              ; hunger
.st_fmt:
        tst.w   d4
        bne.s   .m_not0
        lea     str_happy(pc),a0
        bra.s   .m_ok
.m_not0:
        cmpi.w  #$1,d4
        bne.s   .m_sad
        lea     str_good(pc),a0
        bra.s   .m_ok
.m_sad:
        lea     str_tired(pc),a0
.m_ok:
        bsr.w   app_str
        ; Floor from Y: <= 77 -> 3, <= 140 -> 2, else 1
        cmpi.w  #77,d3
        ble.s   .fl3
        cmpi.w  #140,d3
        ble.s   .fl2
        lea     str_fl1(pc),a0
        bra.s   .fl_ok
.fl2:
        lea     str_fl2(pc),a0
        bra.s   .fl_ok
.fl3:
        lea     str_fl3(pc),a0
.fl_ok:
        bsr.w   app_str
        tst.w   d5
        ble.s   .st_end
        lea     str_hungry(pc),a0
        bsr.w   app_str
.st_end:
        clr.b   (a1)
        bsr.w   show_reply

.ph_done:
        movem.l (a7)+,d0-d7/a0-a5
        rts

; ---------------------------------------------------------------------------
; String & Matching Helpers
; ---------------------------------------------------------------------------
app_str:
        move.b  (a0)+,d0
        beq.s   .as_done
        move.b  d0,(a1)+
        bra.s   app_str
.as_done:
        rts

str_eq:
        move.b  (a0)+,d0
        move.b  (a1)+,d1
        cmp.b   d1,d0
        bne.s   .se_no
        tst.b   d0
        bne.s   str_eq
        moveq   #$1,d0
        rts
.se_no:
        clr.w   d0
        rts

; has_word(a0 = target_word): returns d0 = 1 if exact word appears in parse_buf
has_word:
        movem.l d1-d2/a1-a3,-(a7)
        lea     parse_buf(pc),a1
.hw_next:
        move.b  (a1),d0
        beq.s   .hw_no
        cmpi.b  #' ',d0
        bne.s   .hw_cmp
        addq.l  #$1,a1
        bra.s   .hw_next
.hw_cmp:
        movea.l a0,a2
        movea.l a1,a3
.hw_lp:
        move.b  (a2)+,d1
        beq.s   .hw_end_t
        move.b  (a3)+,d2
        cmp.b   d1,d2
        beq.s   .hw_lp
        bra.s   .hw_skip
.hw_end_t:
        move.b  (a3),d2
        beq.s   .hw_yes
        cmpi.b  #' ',d2
        beq.s   .hw_yes
.hw_skip:
        move.b  (a1)+,d0
        beq.s   .hw_no
        cmpi.b  #' ',d0
        bne.s   .hw_skip
        bra.s   .hw_next
.hw_yes:
        moveq   #$1,d0
        movem.l (a7)+,d1-d2/a1-a3
        rts
.hw_no:
        clr.w   d0
        movem.l (a7)+,d1-d2/a1-a3
        rts

; has_prefix_or_typo(a0 = keyword): returns d0 = 1 if any token in parse_buf
; starts with keyword OR (for len >= 4) matches with <= 1 char substitution
has_prefix_or_typo:
        movem.l d1-d4/a1-a3,-(a7)
        ; Compute keyword length in d3
        movea.l a0,a2
        clr.w   d3
.hpt_len:
        tst.b   (a2)+
        beq.s   .hpt_scan
        addq.w  #$1,d3
        bra.s   .hpt_len
.hpt_scan:
        lea     parse_buf(pc),a1
.hpt_next:
        move.b  (a1),d0
        beq.s   .hpt_no
        cmpi.b  #' ',d0
        bne.s   .hpt_tok
        addq.l  #$1,a1
        bra.s   .hpt_next
.hpt_tok:
        ; Check prefix match
        movea.l a0,a2
        movea.l a1,a3
        clr.w   d4                      ; mismatch count
.hpt_cmp:
        move.b  (a2)+,d1
        beq.s   .hpt_end_kw
        move.b  (a3)+,d2
        beq.s   .hpt_chk_typo
        cmpi.b  #' ',d2
        beq.s   .hpt_chk_typo
        cmp.b   d1,d2
        beq.s   .hpt_cmp
        addq.w  #$1,d4
        cmpi.w  #$1,d4
        ble.s   .hpt_cmp
        bra.s   .hpt_skip
.hpt_end_kw:
        tst.w   d4
        beq.s   .hpt_yes
.hpt_chk_typo:
        cmpi.w  #$4,d3
        blt.s   .hpt_skip
        cmpi.w  #$1,d4
        bgt.s   .hpt_skip
        ; For 1-char typo, token must end right here
        move.b  (a3),d2
        beq.s   .hpt_yes
        cmpi.b  #' ',d2
        beq.s   .hpt_yes
.hpt_skip:
        move.b  (a1)+,d0
        beq.s   .hpt_no
        cmpi.b  #' ',d0
        bne.s   .hpt_skip
        bra.s   .hpt_next
.hpt_yes:
        moveq   #$1,d0
        movem.l (a7)+,d1-d4/a1-a3
        rts
.hpt_no:
        clr.w   d0
        movem.l (a7)+,d1-d4/a1-a3
        rts

; ---------------------------------------------------------------------------
; coro_p2_wait_hook / coro_tick_hook / coro_guard_body / coro_guard_head
; ---------------------------------------------------------------------------
coro_p2_wait_hook:
        move.w  cur_lcp(pc),d0
        bne.s   .pw_lcp1
        movea.l imp_3b9c2(pc),a0
        tst.w   (a0)
        beq.s   .pw_lcp0_zero
        rts
.pw_lcp0_zero:
        addq.l  #$4,a7
        movea.l imp_158e4(pc),a0
        jmp     (a0)

.pw_lcp1:
        addq.l  #$4,a7
        clr.w   d7
.pw_loop:
        move.w  $8(a6),d0
        cmp.w   d0,d7
        bgt.s   .pw_exit
        move.w  d7,-(a7)
        movea.l imp_16368(pc),a0
        jsr     (a0)
        bsr.w   p2_update_shifted_live
        bsr.w   coro_yield
        move.w  (a7)+,d7
        addq.w  #$1,d7
        bra.s   .pw_loop
.pw_exit:
        unlk    a6
        rts

coro_tick_hook:
        move.w  cur_lcp(pc),d0
        bne.s   .ct_no_yield
        move.w  reply_hold(pc),d0
        beq.s   .ct_chk_coro
        movea.l imp_19b84(pc),a0
        tst.w   (a0)
        beq.s   .ct_dec_rh
        lea     reply_hold(pc),a0
        clr.w   (a0)
        bra.s   .ct_chk_coro
.ct_dec_rh:
        lea     reply_hold(pc),a0
        subq.w  #$1,(a0)
        bne.s   .ct_chk_coro
        movea.l imp_3d00c(pc),a0
        tst.w   (a0)
        bne.s   .ct_clr_top
        movea.l imp_3b9d0(pc),a0
        move.w  #13,(a0)                ; 13 * 2 = 26 scanlines -> full clean scroll
        bra.s   .ct_chk_coro
.ct_clr_top:
        clr.w   d6
        moveq   #13,d7                  ; clear rows 0..13, keep user typing at 16..23
        bsr.w   clear_bar_rows

.ct_chk_coro:
        move.w  coro_active(pc),d0
        beq.s   .ct_no_yield
        movea.l imp_19b84(pc),a0
        tst.w   (a0)
        beq.s   .ct_do_yield
        lea     lcp_active_act(pc),a0
        cmpi.w  #$ffff,(a0)
        bne.s   .ct_do_yield
        move.w  $2(a0),d0
        cmpi.w  #7,d0
        beq.s   .ct_do_yield
        cmpi.w  #16,d0
        beq.s   .ct_do_yield
        bra.s   .ct_no_yield
.ct_do_yield:
        bsr.w   coro_yield
.ct_no_yield:
        movea.l imp_15138(pc),a0
        jsr     (a0)
        addq.w  #$1,-$4(a6)
        rts

coro_guard_body:
        move.w  cur_lcp(pc),d0
        bne.s   cg_skip
        movea.l imp_19b8c(pc),a0
.cg_bwait:
        cmpi.w  #$1,(a0)
        beq.s   .cg_bwait
        rts
cg_skip:
        addq.l  #$4,a7
        unlk    a6
        rts

coro_guard_head:
        move.w  cur_lcp(pc),d0
        bne.s   cg_skip
        movea.l imp_19b8e(pc),a0
.cg_hwait:
        cmpi.w  #$1,(a0)
        beq.s   .cg_hwait
        rts

; ---------------------------------------------------------------------------
; coro_event_gate: called from 0x05ce6 at top of sub_5ce2
;   1. Checks front-door deliveries ($1c,$1d,$1f,$20) -> nearest resident
;   2. Checks cmd_mailbox[cur_lcp] -> executes user command directly!
; ---------------------------------------------------------------------------
coro_event_gate:
        lea     lcp_active_act(pc),a0
        move.w  cur_lcp(pc),d0
        add.w   d0,d0
        move.w  #$ffff,(a0,d0.w)

        movea.l imp_1b6da(pc),a0
        move.w  (a0),d0
        cmpi.w  #$ffff,d0
        beq.w   .ev_chk_mail

        move.w  coro_active(pc),d1
        beq.w   .ev_take

        cmpi.w  #$1c,d0
        beq.s   .ev_door
        cmpi.w  #$1d,d0
        beq.s   .ev_door
        cmpi.w  #$1f,d0
        beq.s   .ev_door
        cmpi.w  #$20,d0
        beq.s   .ev_door

        move.w  cur_lcp(pc),d1
        bne.w   .ev_skip
        bra.w   .ev_take

.ev_door:
        movea.l imp_44134(pc),a0
        move.w  (a0),d1
        subi.w  #270,d1
        bpl.s   .dc_x
        neg.w   d1
.dc_x:
        move.w  $2(a0),d2
        subi.w  #198,d2
        bpl.s   .dc_y
        neg.w   d2
.dc_y:
        add.w   d2,d2
        add.w   d2,d1

        move.w  cur_lcp(pc),d0
        bne.s   .other_0
        lea     coro_ctx1(pc),a0
        bra.s   .calc_other
.other_0:
        lea     coro_ctx0(pc),a0
.calc_other:
        move.w  (a0),d2
        subi.w  #270,d2
        bpl.s   .do_x
        neg.w   d2
.do_x:
        move.w  $2(a0),d3
        subi.w  #198,d3
        bpl.s   .do_y
        neg.w   d3
.do_y:
        add.w   d3,d3
        add.w   d3,d2

        cmp.w   d2,d1
        ble.s   .ev_take
        move.w  event_wait_ticks(pc),d0
        cmpi.w  #$8,d0
        bge.s   .ev_take
        lea     event_wait_ticks(pc),a0
        addq.w  #$1,(a0)
        bra.s   .ev_skip

.ev_chk_mail:
        lea     event_wait_ticks(pc),a0
        clr.w   (a0)
        lea     cmd_mailbox(pc),a0
        move.w  cur_lcp(pc),d0
        add.w   d0,d0
        move.w  (a0,d0.w),d1
        bmi.s   .ev_skip
        move.w  #$ffff,(a0,d0.w)
        movea.l imp_19b9e(pc),a1
        move.w  d1,(a1)
        addq.l  #$4,a7                  ; pop gate return addr
        movea.l imp_6038(pc),a0
        jsr     (a0)
        movea.l imp_5faa(pc),a0
        jmp     (a0)

.ev_skip:
        addq.l  #$4,a7
        movea.l imp_5d00(pc),a0
        jmp     (a0)

.ev_take:
        lea     event_wait_ticks(pc),a0
        clr.w   (a0)
        rts

coro_act_gate:
        movea.l imp_19b9e(pc),a0
        move.w  (a0),d0
        move.w  d0,-$2(a6)

        move.w  coro_active(pc),d1
        beq.s   .ag_ok

        move.w  cur_lcp(pc),d1
        eori.w  #$1,d1
        add.w   d1,d1
        lea     lcp_active_act(pc),a1
        cmp.w   (a1,d1.w),d0
        bne.s   .ag_chk_bar
.ag_reject:
        addq.l  #$4,a7
        unlk    a6
        rts

.ag_chk_bar:
        cmpi.w  #7,d0
        beq.s   .ag_bar_busy
        cmpi.w  #16,d0
        bne.s   .ag_record
.ag_bar_busy:
        movea.l imp_19b84(pc),a0
        tst.w   (a0)
        bne.s   .ag_reject
        move.w  (a1,d1.w),d2            ; other LCP's active activity
        cmpi.w  #7,d2
        beq.s   .ag_reject
        cmpi.w  #16,d2
        beq.s   .ag_reject

.ag_record:
        move.w  cur_lcp(pc),d1
        add.w   d1,d1
        move.w  d0,(a1,d1.w)
.ag_ok:
        rts

; ---------------------------------------------------------------------------
; p2_update_shifted_live / p2_update_shifted_ctx
; ---------------------------------------------------------------------------
p2_update_shifted_live:
        movea.l imp_2cce2(pc),a0
        tst.w   (a0)
        bne.s   .p2_hide
        movea.l imp_37ea2(pc),a0
        tst.w   (a0)
        beq.s   .p2_vis
.p2_hide:
        lea     p2_ready(pc),a0
        clr.w   (a0)
        rts
.p2_vis:
        lea     coro_ctx1(pc),a0
        bsr.w   ctx_save
        lea     coro_ctx1(pc),a3

p2_update_shifted_ctx:
        movea.l p2_mem(pc),a4
        move.w  $0e(a3),d0
        add.w   d0,d0
        movea.l imp_19bb2(pc),a0
        move.w  (a0,d0.w),d1
        movea.l imp_19f8c(pc),a0
        move.w  (a0,d0.w),d2
        movea.l imp_19c9e(pc),a0
        move.w  (a0,d0.w),d5
        movea.l imp_19d58(pc),a0
        move.w  (a0,d0.w),d6

        move.w  (a3),d3
        move.w  $10(a3),d0
        bne.s   .scr_left
        subq.w  #$4,d3
        bra.s   .scr_x_done
.scr_left:
        subi.w  #14,d3
.scr_x_done:
        lea     p2_body_scr_x(pc),a0
        move.w  d3,(a0)

        move.w  (a3),d3
        add.w   d5,d3
        move.w  $24(a3),d0
        bne.s   .hscr_left
        subq.w  #$4,d3
        bra.s   .hscr_done
.hscr_left:
        subi.w  #14,d3
.hscr_done:
        lea     p2_head_scr_x(pc),a0
        move.w  d3,(a0)

        move.w  $2(a3),d4
        add.w   d2,d4
        move.w  d4,d3
        subi.w  #21,d3
        lea     p2_body_scr_y(pc),a0
        move.w  d3,(a0)
        addi.w  #21,d6
        sub.w   d6,d4
        lea     p2_head_scr_y(pc),a0
        move.w  d4,(a0)

        ; Shift Body
        move.w  #$1,-(a7)
        move.w  $10(a3),-(a7)
        move.w  #$15,-(a7)
        move.w  #$2,-(a7)
        movea.l a4,a0
        adda.l  #33864,a0
        move.l  a0,-(a7)
        movea.l a4,a0
        adda.l  #33096,a0
        move.l  a0,-(a7)
        move.w  d1,d0
        mulu.w  #84,d0
        add.l   imp_2d23c(pc),d0
        move.l  d0,-(a7)
        move.w  d1,d0
        mulu.w  #168,d0
        add.l   imp_2f8b0(pc),d0
        move.l  d0,-(a7)
        movea.l imp_16ae4(pc),a0
        jsr     (a0)
        adda.l  #$18,a7

        ; Remap 4-plane shifted body
        movea.l p2_mem(pc),a4
        movea.l a4,a0
        adda.l  #33096,a0
        moveq   #41,d7
.remap_sh:
        move.w  (a0),d0
        move.w  $2(a0),d1
        move.w  $6(a0),d3
        move.w  d0,d5
        not.w   d5
        and.w   d1,d5
        move.w  d1,d6
        not.w   d6
        and.w   d0,d6
        eor.w   d6,d0
        or.w    d5,d3
        or.w    d6,d3
        move.w  d0,(a0)
        move.w  d3,$6(a0)
        addq.l  #$8,a0
        dbf     d7,.remap_sh

        ; Shift Head
        lea     coro_ctx1(pc),a3
        move.w  $22(a3),d0
        andi.w  #$7f,d0
        move.w  $20(a3),d1
        add.w   d1,d1
        movea.l imp_1ba2c(pc),a0
        add.w   (a0,d1.w),d0

        clr.w   -(a7)
        move.w  $24(a3),-(a7)
        move.w  #$15,-(a7)
        move.w  #$2,-(a7)
        movea.l a4,a0
        adda.l  #35016,a0
        move.l  a0,-(a7)
        movea.l a4,a0
        adda.l  #34248,a0
        move.l  a0,-(a7)
        move.w  d0,d1
        mulu.w  #84,d1
        add.l   #27552,d1
        add.l   a4,d1
        move.l  d1,-(a7)
        mulu.w  #168,d0
        add.l   #16464,d0
        add.l   a4,d0
        move.l  d0,-(a7)
        movea.l imp_16ae4(pc),a0
        jsr     (a0)
        adda.l  #$18,a7

        lea     p2_ready(pc),a0
        move.w  #$1,(a0)
        rts

; ---------------------------------------------------------------------------
; p2_render_hook
; ---------------------------------------------------------------------------
p2_render_hook:
        movem.l d0-d2/a0-a2/a4,-(a7)
        move.w  -$2(a6),d0
        move.w  p2_ready(pc),d1
        beq.s   .just_orig

        movea.l imp_43b24(pc),a0
        tst.l   $0c(a0)
        beq.s   .just_orig

        movea.l imp_44134(pc),a1
        move.w  $2(a1),d1
        lea     coro_ctx1(pc),a0
        move.w  $2(a0),d2
        cmp.w   d1,d2
        blt.s   .p2_behind

        cmpi.w  #$4,d0
        bne.s   .just_orig
        move.w  d0,-(a7)
        movea.l imp_1605c(pc),a0
        jsr     (a0)
        addq.l  #$2,a7
        bsr.s   draw_p2_both
        bra.s   .rend_done

.p2_behind:
        cmpi.w  #$3,d0
        bne.s   .just_orig
        bsr.s   draw_p2_both
        move.w  #$3,-(a7)
        movea.l imp_1605c(pc),a0
        jsr     (a0)
        addq.l  #$2,a7
        bra.s   .rend_done

.just_orig:
        move.w  d0,-(a7)
        movea.l imp_1605c(pc),a0
        jsr     (a0)
        addq.l  #$2,a7

.rend_done:
        movem.l (a7)+,d0-d2/a0-a2/a4
        rts

draw_p2_both:
        movea.l imp_43a26(pc),a0
        movea.l imp_43a36(pc),a1
        movea.l imp_2f78a(pc),a2
        move.l  $6(a0),-(a7)
        move.l  $6(a1),-(a7)
        move.l  $6(a2),-(a7)
        movea.l imp_43a46(pc),a0
        movea.l imp_43b24(pc),a1
        movea.l imp_4410c(pc),a2
        move.l  $6(a0),-(a7)
        move.l  $0c(a1),-(a7)
        move.l  $10(a1),-(a7)
        move.l  $0c(a2),-(a7)
        move.l  $10(a2),-(a7)

        movea.l p2_mem(pc),a4
        movea.l imp_43a26(pc),a0
        move.w  p2_body_scr_x(pc),$6(a0)
        move.w  p2_head_scr_x(pc),$8(a0)
        movea.l imp_43a36(pc),a0
        move.w  p2_body_scr_y(pc),$6(a0)
        move.w  p2_head_scr_y(pc),$8(a0)
        movea.l imp_2f78a(pc),a0
        move.w  #$15,$6(a0)
        move.w  #$15,$8(a0)
        movea.l imp_43a46(pc),a0
        move.w  #$20,$6(a0)
        move.w  #$20,$8(a0)

        movea.l a4,a0
        adda.l  #33096,a0
        move.l  a0,$0c(a1)
        movea.l a4,a0
        adda.l  #34248,a0
        move.l  a0,$10(a1)
        movea.l a4,a0
        adda.l  #33864,a0
        move.l  a0,$0c(a2)
        movea.l a4,a0
        adda.l  #35016,a0
        move.l  a0,$10(a2)

        move.w  #$3,-(a7)
        movea.l imp_1605c(pc),a0
        jsr     (a0)
        move.w  #$4,(a7)
        movea.l imp_1605c(pc),a0
        jsr     (a0)
        addq.l  #$2,a7

        movea.l imp_4410c(pc),a2
        move.l  (a7)+,$10(a2)
        move.l  (a7)+,$0c(a2)
        movea.l imp_43b24(pc),a1
        move.l  (a7)+,$10(a1)
        move.l  (a7)+,$0c(a1)
        movea.l imp_43a46(pc),a0
        move.l  (a7)+,$6(a0)
        movea.l imp_2f78a(pc),a2
        move.l  (a7)+,$6(a2)
        movea.l imp_43a36(pc),a1
        move.l  (a7)+,$6(a1)
        movea.l imp_43a26(pc),a0
        move.l  (a7)+,$6(a0)
        rts

; ---------------------------------------------------------------------------
; Patch Data & Parser Tables (PC-relative)
; ---------------------------------------------------------------------------
        even
mirror_hz200:     dc.w  0
mirror_vbclock:   dc.l  0

p2_enabled:       dc.w  0
p2_ready:         dc.w  0
coro_active:      dc.w  0
cur_lcp:          dc.w  0
event_wait_ticks: dc.w  0
reply_hold:       dc.w  0
joke_idx:         dc.w  0
swear_idx:        dc.w  0
lcp_active_act:   dc.w  -1,-1
cmd_mailbox:      dc.w  -1,-1
p2_mem:           dc.l  0
coro_sp0:         dc.l  0
coro_sp1:         dc.l  0

coro_ctx0:        dcb.w 35,0
coro_ctx1:        dcb.w 35,0

p2_body_scr_x:    dc.w  0
p2_head_scr_x:    dc.w  0
p2_body_scr_y:    dc.w  0
p2_head_scr_y:    dc.w  0

; HYBER2 16-byte record
hyber2_pe:        dc.w  2
hyber2_raw:       dcb.b 14,0

p1_name:          dcb.b 12,0
p1_name_up:       dcb.b 12,0
p2_name:          dcb.b 12,0
p2_name_up:       dcb.b 12,0

parse_buf:        dcb.b 80,0
reply_buf:        dcb.b 80,0

; Action intent table: (act_id .w, offset_from_intent_tbl .w)
intent_tbl:
        dc.w    26,kw_piano-intent_tbl
        dc.w    26,kw_organ-intent_tbl
        dc.w    26,kw_song-intent_tbl
        dc.w    26,kw_tune-intent_tbl
        dc.w    26,kw_jazz-intent_tbl
        dc.w    26,kw_ivories-intent_tbl
        dc.w    5,kw_stereo-intent_tbl
        dc.w    5,kw_music-intent_tbl
        dc.w    5,kw_record-intent_tbl
        dc.w    5,kw_turntable-intent_tbl
        dc.w    6,kw_stop-intent_tbl
        dc.w    6,kw_quiet-intent_tbl
        dc.w    8,kw_dance-intent_tbl
        dc.w    8,kw_boogie-intent_tbl
        dc.w    20,kw_fire-intent_tbl
        dc.w    20,kw_cold-intent_tbl
        dc.w    20,kw_chilly-intent_tbl
        dc.w    20,kw_warm-intent_tbl
        dc.w    18,kw_eat-intent_tbl
        dc.w    18,kw_food-intent_tbl
        dc.w    18,kw_fridge-intent_tbl
        dc.w    18,kw_refrig-intent_tbl
        dc.w    18,kw_hungry-intent_tbl
        dc.w    18,kw_snack-intent_tbl
        dc.w    18,kw_cook-intent_tbl
        dc.w    13,kw_drink-intent_tbl
        dc.w    13,kw_water-intent_tbl
        dc.w    13,kw_thirst-intent_tbl
        dc.w    31,kw_feed-intent_tbl
        dc.w    31,kw_dog-intent_tbl
        dc.w    31,kw_mutt-intent_tbl
        dc.w    31,kw_pooch-intent_tbl
        dc.w    43,kw_sleep-intent_tbl
        dc.w    43,kw_nap-intent_tbl
        dc.w    43,kw_bed-intent_tbl
        dc.w    21,kw_bath-intent_tbl
        dc.w    21,kw_shower-intent_tbl
        dc.w    21,kw_wash-intent_tbl
        dc.w    21,kw_toilet-intent_tbl
        dc.w    17,kw_brush-intent_tbl
        dc.w    17,kw_teeth-intent_tbl
        dc.w    2,kw_computer-intent_tbl
        dc.w    2,kw_atari-intent_tbl
        dc.w    2,kw_program-intent_tbl
        dc.w    7,kw_write-intent_tbl
        dc.w    7,kw_type-intent_tbl
        dc.w    7,kw_letter-intent_tbl
        dc.w    36,kw_clean-intent_tbl
        dc.w    36,kw_tidy-intent_tbl
        dc.w    36,kw_sweep-intent_tbl
        dc.w    4,kw_tv-intent_tbl
        dc.w    4,kw_telly-intent_tbl
        dc.w    4,kw_telev-intent_tbl
        dc.w    0,kw_sit-intent_tbl
        dc.w    0,kw_chair-intent_tbl
        dc.w    0,kw_relax-intent_tbl
        dc.w    0,kw_read-intent_tbl
        dc.w    16,kw_game-intent_tbl
        dc.w    16,kw_card-intent_tbl
        dc.w    16,kw_poker-intent_tbl
        dc.w    16,kw_blackjack-intent_tbl
        dc.w    16,kw_anagram-intent_tbl
        dc.w    14,kw_sneeze-intent_tbl
        dc.w    14,kw_allergy-intent_tbl
        dc.w    24,kw_wave-intent_tbl
        dc.w    -1

kw_piano:     dc.b "PIANO",0
kw_organ:     dc.b "ORGAN",0
kw_song:      dc.b "SONG",0
kw_tune:      dc.b "TUNE",0
kw_jazz:      dc.b "JAZZ",0
kw_ivories:   dc.b "IVOR",0
kw_stereo:    dc.b "STEREO",0
kw_music:     dc.b "MUSIC",0
kw_record:    dc.b "RECORD",0
kw_turntable: dc.b "TURNTABLE",0
kw_stop:      dc.b "STOP",0
kw_quiet:     dc.b "QUIET",0
kw_dance:     dc.b "DANCE",0
kw_boogie:    dc.b "BOOGIE",0
kw_fire:      dc.b "FIRE",0
kw_cold:      dc.b "COLD",0
kw_chilly:    dc.b "CHILL",0
kw_warm:      dc.b "WARM",0
kw_eat:       dc.b "EAT",0
kw_food:      dc.b "FOOD",0
kw_fridge:    dc.b "FRIDG",0
kw_refrig:    dc.b "REFRIG",0
kw_hungry:    dc.b "HUNGR",0
kw_snack:     dc.b "SNACK",0
kw_cook:      dc.b "COOK",0
kw_drink:     dc.b "DRINK",0
kw_water:     dc.b "WATER",0
kw_thirst:    dc.b "THIRST",0
kw_feed:      dc.b "FEED",0
kw_dog:       dc.b "DOG",0
kw_mutt:      dc.b "MUTT",0
kw_pooch:     dc.b "POOCH",0
kw_sleep:     dc.b "SLEEP",0
kw_nap:       dc.b "NAP",0
kw_bed:       dc.b "BED",0
kw_bath:      dc.b "BATH",0
kw_shower:    dc.b "SHOWER",0
kw_wash:      dc.b "WASH",0
kw_toilet:    dc.b "TOILET",0
kw_brush:     dc.b "BRUSH",0
kw_teeth:     dc.b "TEETH",0
kw_computer:  dc.b "COMPUT",0
kw_atari:     dc.b "ATARI",0
kw_program:   dc.b "PROGRAM",0
kw_write:     dc.b "WRITE",0
kw_type:      dc.b "TYPE",0
kw_letter:    dc.b "LETTER",0
kw_clean:     dc.b "CLEAN",0
kw_tidy:      dc.b "TIDY",0
kw_sweep:     dc.b "SWEEP",0
kw_tv:        dc.b "TV",0
kw_telly:     dc.b "TELLY",0
kw_telev:     dc.b "TELEV",0
kw_sit:       dc.b "SIT",0
kw_chair:     dc.b "CHAIR",0
kw_relax:     dc.b "RELAX",0
kw_read:      dc.b "READ",0
kw_game:      dc.b "GAME",0
kw_card:      dc.b "CARD",0
kw_poker:     dc.b "POKER",0
kw_blackjack: dc.b "BLACK",0
kw_anagram:   dc.b "ANAG",0
kw_sneeze:    dc.b "SNEEZ",0
kw_allergy:   dc.b "ALLERG",0
kw_wave:      dc.b "WAVE",0

tok_both:     dc.b "BOTH",0
tok_all:      dc.b "ALL",0
tok_guys:     dc.b "GUYS",0
tok_p2:       dc.b "P2",0
tok_2:        dc.b "2",0
tok_help:     dc.b "HELP",0
tok_who:      dc.b "WHO",0
tok_names:    dc.b "NAME",0
tok_joke:     dc.b "JOKE",0
tok_how:      dc.b "HOW",0
tok_status:   dc.b "STATUS",0
tok_where:    dc.b "WHERE",0
tok_doing:    dc.b "DOING",0
tok_feel:     dc.b "FEEL",0
tok_hello:    dc.b "HELLO",0
tok_hi:       dc.b "HI",0
tok_hey:      dc.b "HEY",0
tok_thanks:   dc.b "THANK",0

str_and:      dc.b " & ",0
str_welcome:  dc.b " ARE HOME! TYPE HELP",0
str_on_it:    dc.b ": ON IT!",0
str_help:     dc.b "TRY: PIANO TV DANCE EAT NAP DOG STATUS",0
str_we_are:   dc.b "WE ARE ",0
str_greet:    dc.b ": HEY! GOOD TO SEE YOU!",0
str_thanks:   dc.b "ANYTIME, FRIEND!",0
str_fallback: dc.b "DIDN'T CATCH THAT. TYPE HELP!",0
str_happy:    dc.b ": FEELING GREAT",0
str_good:     dc.b ": DOING FINE",0
str_tired:    dc.b ": A BIT TIRED",0
str_fl1:      dc.b " ON FLOOR 1",0
str_fl2:      dc.b " ON FLOOR 2",0
str_fl3:      dc.b " ON FLOOR 3",0
str_hungry:   dc.b " (HUNGRY!)",0

        even
joke_ptrs:
        dc.l    jk0-joke_ptrs
        dc.l    jk1-joke_ptrs
        dc.l    jk2-joke_ptrs
        dc.l    jk3-joke_ptrs
jk0:    dc.b "8 MHZ AND I STILL BEAT YOU AT WAR!",0
jk1:    dc.b "TWO LCPS, ONE BATHROOM. SEND HELP!",0
jk2:    dc.b "ATARI ST: EVEN THE DOG IS 16 COLORS!",0
jk3:    dc.b "NO LLM NEEDED, JUST PURE 68000 CHARM!",0

        even
swear_word_tbl:
        dc.w    sw_w_ass-swear_word_tbl
        dc.w    sw_w_arse-swear_word_tbl
        dc.w    sw_w_hell-swear_word_tbl
        dc.w    sw_w_damn-swear_word_tbl
        dc.w    sw_w_crap-swear_word_tbl
        dc.w    sw_w_piss-swear_word_tbl
        dc.w    sw_w_dick-swear_word_tbl
        dc.w    sw_w_cock-swear_word_tbl
        dc.w    sw_w_cunt-swear_word_tbl
        dc.w    sw_w_twat-swear_word_tbl
        dc.w    sw_w_shag-swear_word_tbl
        dc.w    sw_w_bloody-swear_word_tbl
        dc.w    sw_w_bugger-swear_word_tbl
        dc.w    sw_w_bollocks-swear_word_tbl
        dc.w    sw_w_wanker-swear_word_tbl
        dc.w    sw_w_bastard-swear_word_tbl
        dc.w    sw_w_bitch-swear_word_tbl
        dc.w    sw_w_shit-swear_word_tbl
        dc.w    sw_w_fuck-swear_word_tbl
        dc.w    0

sw_w_ass:      dc.b "ASS",0
sw_w_arse:     dc.b "ARSE",0
sw_w_hell:     dc.b "HELL",0
sw_w_damn:     dc.b "DAMN",0
sw_w_crap:     dc.b "CRAP",0
sw_w_piss:     dc.b "PISS",0
sw_w_dick:     dc.b "DICK",0
sw_w_cock:     dc.b "COCK",0
sw_w_cunt:     dc.b "CUNT",0
sw_w_twat:     dc.b "TWAT",0
sw_w_shag:     dc.b "SHAG",0
sw_w_bloody:   dc.b "BLOODY",0
sw_w_bugger:   dc.b "BUGGER",0
sw_w_bollocks: dc.b "BOLLOCKS",0
sw_w_wanker:   dc.b "WANKER",0
sw_w_bastard:  dc.b "BASTARD",0
sw_w_bitch:    dc.b "BITCH",0
sw_w_shit:     dc.b "SHIT",0
sw_w_fuck:     dc.b "FUCK",0

        even
swear_ptrs:
        dc.l    sw0-swear_ptrs
        dc.l    sw1-swear_ptrs
        dc.l    sw2-swear_ptrs
        dc.l    sw3-swear_ptrs
sw0:    dc.b "OI! WATCH IT, THE DOG IS LISTENING!",0
sw1:    dc.b "OH! WASH YOUR KEYBOARD OUT WITH SOAP!",0
sw2:    dc.b "CHARMING! WE'RE TELLING ACTIVISION!",0
sw3:    dc.b "MIND YOUR MANNERS, WE LIVE IN HERE!",0

hyber2_fname: dc.b "hyber2",0
p2_pe_name:   dc.b "pe2.lcp",0
credit_str:   dc.b "enhanced by dad_prg v0.4",0
        even
