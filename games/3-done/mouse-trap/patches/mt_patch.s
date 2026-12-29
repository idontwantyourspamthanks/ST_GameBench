; =============================================================================
; Mouse Trap Enhanced: patch code appended after the original MOUSE.PRG TEXT.
; Built by tools/build_mousetrap.py (vasmm68k_mot -Ftos, -DPATCH_OFF=<offset>,
; -I work for the generated mt_speed.i).
;
; ORIG+<offset> addresses the original code/variables (offsets as in the notes).
; The hook table must stay first: hook N is at patch start + 4*N (see HOOKS in
; build_mousetrap.py).
;
; Two speeds, chosen once at start-up (init, called from the first frame wait):
; - 50 Hz mode (blitter: STE, Mega STE, Mega ST, Falcon; or a 68020+: TT): the
;   game frame ($152e) runs once per 50 Hz tick (it ran every 2 VBLs). Every
;   per-frame step is halved: the code constants in mt_speed.i (generated from
;   SPEED_PATCHES in the build script) are written in, each enemy record is
;   converted as it is loaded (hook 5), and the per-frame counters that can't
;   be halved in data step on `parity` (every second game frame).
; - 25 Hz mode (plain ST: no blitter, 68000): the original game, unchanged.
; Every other wait (life lost, level end) keeps its original 2-tick length.
; Ticks come from the VBL on a 50 Hz display and from the 200 Hz timer
; ($4ba) on any other refresh rate (60 Hz, TT/Falcon VGA, 70 Hz), so the game
; speed never depends on the display.
; =============================================================================

        section text

patch_start:
ORIG    equ     patch_start-PATCH_OFF
HZ200   equ     $4ba
COOKIES equ     $5a0

; ---- Hook table --------------------------------------------------------------
        bra.w   hook_frame_wait         ; [0] $1e6c frame wait (all flips)
        bra.w   hook_game_flip          ; [1] $1534 game frame: clr.w $4de0 + flip
        bra.w   hook_walk_anim          ; [2] $092e mouse walk animation step
        bra.w   hook_pickups            ; [3] $1566 pickups ($f10) + crumbling ($9ac)
        bra.w   hook_shift              ; [4] $3cbc sprite pre-shift (blitter)
        bra.w   hook_enemies_loaded     ; [5] $11a0 end of the enemy loader
        bra.w   blt_r0                  ; [6] sprite routine 0 (copy)          } entries of the
        bra.w   blt_r1                  ; [7] sprite routine 1 (copy + save)   } routine table
        bra.w   blt_r2                  ; [8] sprite routine 2 (restore)       } at $4de2
        bra.w   blt_r3                  ; [9] sprite routine 3 (EOR)           }
        bra.w   blt_r4                  ; [10] sprite routine 4 (masked + save) }
        bra.w   hook_mask               ; [11] $4cec mask build
        bra.w   hook_border             ; [12] $192e left border line
        bra.w   hook_level_built        ; [13] $151c level built: bsr $1092 / bsr $170e
        bra.w   hook_tile               ; [14] $1a46 tile drawn: bsr $3ab6 / bsr $191a
        bra.w   cpu_r6                  ; [15] sprite routine 6 (the mouse)    } routine table
        bra.w   cpu_r7                  ; [16] sprite routine 7 (behind)       } at $4de2
        bra.w   hook_load_files         ; [17] $00c4 start-up file loads (+ LEVELS.MTL)
        bra.w   hook_level_select       ; [18] $1506 level d0 -> record pointer $518
        bra.w   hook_tile_replay        ; [19] $1a70 tile replayed into this screen
        bra.w   hook_restore_all        ; [20] $1720 restore every object
        bra.w   hook_cell               ; [21] $0570 world position -> map cell
        bra.w   hook_row                ; [22] $1a00, $1000 cell -> tile row (pixels)
        bra.w   hook_build_map          ; [23] $1958 build the map from the level file
        bra.w   hook_addr               ; [24] $4e02 screen address of a draw
        bra.w   hook_skip               ; [25] $3b28 line skip of a draw
        bra.w   hook_vbl                ; [26] $0182 VBL: counter, scroll registers
        bra.w   hook_flip               ; [27] $1bc8 flip: screen base
        bra.w   hook_copy               ; [28] $1ba4 copy this screen to the other
        bra.w   hook_fuse_px            ; [29] $0d64 fuse pixel in both screens
        dc.l    obj_table               ; [30] data: the object table (build_mousetrap.py)
        bra.w   hook_clear_scr          ; [31] $1b8a clear both screens
        bra.w   hook_clip_left          ; [32] $4d8c left clip (aligned sprites keep last group)
        bra.w   hook_attract_menu       ; [33] $1780 attract mode menu & input
        bra.w   hook_game_start         ; [34] $1592 start level (39 or 0 for custom packs)
        bra.w   hook_next_level         ; [35] $1604 next level (down or up for custom packs)
        bra.w   hook_title_credit       ; [36] $01b4 title screen credit overlay
        bra.w   hook_ikbd_byte          ; [37] $7cea IKBD byte (mouse packets)
        bra.w   hook_title_credit1      ; [38] $0140 initial title screen credit overlay
        bra.w   hook_after_game         ; [39] $0166 return from game -> instant editor resume
        bra.w   hook_2p_physics         ; [40] $153e 1P/2P mouse physics
        bra.w   hook_2p_draw            ; [41] $1572 1P/2P draw objects + death check
        bra.w   hook_sfx                ; [42] $62f2 STE 12.5 kHz DMA SFX (with YM fallback)
        bra.w   hook_ingame_keys        ; [43] $17a4 in-game keys (L/Tab -> level select)

; ---- Variables (in TEXT: they need initial values) ---------------------------
fast:           dc.b    -1              ; -1 before init, 0 = 25 Hz mode, 1 = 50 Hz mode
rate_mode:      dc.b    0               ; 0 = 50 Hz VBL ticks, 1 = 200 Hz timer ticks
game_frame:     dc.b    0               ; set by the game-frame flip: its wait is 1 tick
parity:         dc.b    -1              ; 50 Hz: toggles every game frame; 25 Hz: always set
has_blitter:    dc.b    -1              ; -1 not probed yet, 0 no, 1 yes
masks_ok:       dc.b    0               ; sprite masks built (blitter machines)
direct:         dc.b    0               ; the pre-shift was left to routine 3/4 (hook 4)
                even
cur_skew:       dc.w    0               ; ... with this shift
spr_base:       dc.l    0               ; sprite frame data range (masks mirror it at 1/4)
spr_end:        dc.l    0
clean:          dc.b    0               ; this level restores sprites from clean_bg
in_pickups:     dc.b    0               ; tile borders are deferred (hook 3, blitter)
scr_border:     dc.b    0               ; left border due on the screen being drawn
p_border:       dc.b    0               ; ... and on clean_bg
level_live:     dc.b    0               ; at least one game frame flipped in this level
catchup:        dc.b    0               ; frame overran 1 tick: run an extra physics tick
did_catchup:    dc.b    0               ; extra physics tick ran this frame
                even
last_tick:      dc.l    0               ; timer mode: HZ200 time of the last tick
lvl_src:        dc.l    LVL_BUF         ; active .MTL pack in high RAM ($80000)
lvl_cur:        dc.l    0               ; the current level in lvl_src
orig_vbl:       dc.l    0               ; original TOS $70.w VBL vector (for GEMDOS disk I/O)
boot_drv:       dc.w    0               ; boot drive (0=A, 2=C, etc.)
pack_custom:    dc.b    0               ; 0 = main campaign (39->0), 1 = custom pack (0..N-1)
lvl_dirty:      dc.b    0               ; 1 if LVL_BUF no longer holds main LEVELS.MTL
menu_active:    dc.b    0               ; 1 when attract menu overlay is enabled
                even
lvl_w:          dc.w    16              ; its size in cells
lvl_h:          dc.w    12
can_scroll:     dc.b    0               ; STE video, 1 MB, blitter
scroll:         dc.b    0               ; this level scrolls
has_clean_ring: dc.b    0               ; 3rd ring fits for clean-background restores
in_level_load:  dc.b    0               ; $1506 level select -> $1b8a clear screens
is020:          dc.b    0               ; 68020+: flush the cache after code writes
                even
pend_on:        dc.b    0               ; VBL: set the scroll registers + HUD split
pend_hs:        dc.b    0               ;  hscroll
pend_lo:        dc.b    0               ;  line offset (words)
disp_on:        dc.b    0               ; the registers are not the defaults
phit:           dc.b    0,0             ; per screen: a sprite reached the panel's columns
hdirty:         dc.b    1,1             ; per screen: the bottom HUD strip was drawn on
jag_ok:         dc.b    0               ; 0=unprobed, 1=STE/Falcon enhanced ports, -1=none
jag_prev:       dc.b    0               ; last merged STE/JagPad mask in ORIG+$7c5a
joy_ste_a:      dc.b    0               ; STE Enhanced Port A / JagPad A (bits 0..3,7)
joy_ste_b:      dc.b    0               ; STE Enhanced Port B / JagPad B (bits 0..3,7)
two_player:     dc.b    0               ; 0=1P, 1=2P co-op
p1_port:        dc.b    0               ; 0=MainJoy, 1=MouseJoy, 2=STE_A, 3=STE_B, 4=Keys
p2_port:        dc.b    1
db9_p1_raw:     dc.b    0               ; saved DB9 Port 1 byte during 2P physics
p1_in_b:        dc.b    0               ; sampled P1 controller byte for current frame
p2_in_b:        dc.b    0               ; sampled P2 controller byte for current frame
p2_spr_ok:      dc.b    0               ; 1 once P2 recoloured frames & P1 safe eyes built
                even
p1_invuln:      dc.w    0               ; respawn invulnerability frames
p2_invuln:      dc.w    0
p1_dying:       dc.w    0               ; >0: P1 death animation countdown (48..1)
p2_dying:       dc.w    0               ; >0: P2 death animation countdown (48..1)
p1_start_x:     dc.w    0               ; saved level start X/Y for P1
p1_start_y:     dc.w    0
p2_start_x:     dc.w    0               ; saved level start X/Y for P2
p2_start_y:     dc.w    0
p1_fb2:         dc.w    0               ; saved $0fb2 touched-tile index for P1
p2_fb2:         dc.w    0               ; saved $0fb2 touched-tile index for P2
p1_dead:        dc.b    0               ; 1 = P1 permanently dead (0 spare lives)
p2_dead:        dc.b    0               ; 1 = P2 permanently dead (0 spare lives)
p1_final:       dc.b    0               ; 1 = P1 dying on 0 spare lives (will stay dead)
p2_final:       dc.b    0               ; 1 = P2 dying on 0 spare lives (will stay dead)
p1_rest:        dc.b    0               ; remaining restore frames (2..0) after becoming dead
p2_rest:        dc.b    0
dma_ok:         dc.b    0               ; 0=unprobed, 1=STE/Falcon/TT DMA, -1=none
dma_sfx_on:     dc.b    1               ; 1=STE 12.5 kHz DMA SFX enabled
                even
dma_cur_prio:   dc.w    0
pdirty:         dc.b    1,1             ; per screen: the side panel was drawn on
                even
ls:             dc.w    160             ; ring line stride (bytes)
ring_copy:      dc.l    0               ; R * ls: from a ring line to its copy
ring_slot:      dc.l    0               ; RING_LINES * ls: bytes per ring buffer
cam_x:          dc.w    0               ; camera, world pixels
cam_y:          dc.w    0
act_base:       dc.l    0               ; window of the screen being drawn
clean_delta:    dc.l    0               ; clean_ring - SB_RING(cur_sb)

; ---- [0] Frame wait ($1e6c) --------------------------------------------------
; Original: wait until the VBL counter $18c reaches 2, then clear it.
; Now: a game frame in 50 Hz mode waits 1 tick, everything else 2 ticks; and
; always at least until the next VBL. The flip ($1bbe) has just written the
; screen address, which the shifter only takes at the next VBL: if a frame ran
; past a VBL (counter already >= 1 here) and the game went straight on, it
; would draw the next frame into the screen being shown (flicker).
hook_frame_wait:
        movem.l d0-d3,-(sp)
        tst.b   fast
        bpl.s   .ready
        bsr     init
.ready: move.w  ORIG+$18c,d3            ; VBLs so far; the next one shows the flip
        addq.w  #1,d3
        moveq   #2,d1
        tst.b   game_frame
        beq.s   .len
        sf      game_frame
        tst.b   fast
        beq.s   .len
        moveq   #1,d1
.len:   tst.b   rate_mode
        bne.s   .timer
        cmp.w   d3,d1                   ; VBL ticks: at least d1 VBLs since the last
        bcc.s   .vbl                    ; wait and at least one since the flip
        cmpi.w  #1,d1
        bne.s   .setv
        tst.b   level_live
        beq.s   .setv
        st      catchup
.setv:  move.w  d3,d1
.vbl:   cmp.w   ORIG+$18c,d1            ; wait until the VBL counter >= d1
        bhi.s   .vbl
        clr.w   ORIG+$18c
        bra.s   .done
.timer: lsl.l   #2,d1                   ; 1 tick = 4 x 5 ms
        move.l  last_tick,d0
        add.l   d1,d0
.tw:    move.l  HZ200.w,d2
        sub.l   d0,d2
        bmi.s   .tw
        cmpi.l  #8,d2                   ; more than 2 ticks late: don't try to catch up
        bls.s   .chk_cu
        add.l   d2,d0
        bra.s   .set_cu
.chk_cu:
        cmpi.l  #4,d2
        bcs.s   .ontime
.set_cu:
        cmpi.l  #4,d1
        bne.s   .ontime
        tst.b   level_live
        beq.s   .ontime
        st      catchup
        cmpi.l  #8,d2
        bhi.s   .ontime
        addq.l  #4,d0
.ontime:
        move.l  d0,last_tick
.flip:  cmp.w   ORIG+$18c,d3            ; and a VBL since the flip
        bhi.s   .flip
        clr.w   ORIG+$18c
.done:  movem.l (sp)+,d0-d3
        rts

; ---- Start-up: display refresh, blitter, CPU -> speed mode --------------------
init:   movem.l d0-d3/a0-a1,-(sp)
        move.l  #coll_map,d0            ; the map's other users: movea.l #$1e82,a0
        move.l  d0,ORIG+$9fe            ;  (crumbling, pickups, exit search); written
        move.l  d0,ORIG+$f26            ;  before any level is built (the 68030 cache
        move.l  d0,ORIG+$f74            ;  is flushed below)
        bsr     detect_rate
        tst.b   has_blitter
        bpl.s   .probed
        bsr     probe_blitter
.probed:
        tst.b   has_blitter
        ble.s   .nomask
        bsr     build_masks
.nomask:
        moveq   #0,d3                   ; d3: 68020 or better ('_CPU' cookie >= 20)
        move.l  COOKIES.w,d1
        beq.s   .cpu_done
        movea.l d1,a0
.cookie:
        move.l  (a0)+,d1
        beq.s   .cpu_done
        move.l  (a0)+,d2
        cmpi.l  #'_VDO',d1
        bne.s   .notvdo
        swap    d2
        cmpi.w  #1,d2                   ; STE video (STE, Mega STE)
        bne.s   .cookie
        cmpi.l  #$100000,PHYSTOP.w      ; the rings live above $80000
        bcs.s   .cookie
        tst.b   has_blitter
        ble.s   .cookie
        st      can_scroll
        bra.s   .cookie
.notvdo:
        cmpi.l  #'_CPU',d1
        bne.s   .cookie
        cmpi.l  #20,d2
        bcs.s   .cookie
        moveq   #1,d3
        st      is020
        bra.s   .cookie
.cpu_done:
        move.b  has_blitter,d0          ; blitter or 68020+: 50 Hz
        or.b    d3,d0
        move.b  d0,fast
        beq.s   .slow
        lea     speed_table,a0          ; 50 Hz: write the halved constants
.entry: move.w  (a0)+,d1                ; text offset (0 = end)
        beq.s   .end
        move.w  (a0)+,d2                ; length
        lea     ORIG,a1
        adda.w  d1,a1
        subq.w  #1,d2
.copy:  move.b  (a0)+,(a1)+
        dbra    d2,.copy
        move.l  a0,d1                   ; entries are word-aligned
        addq.l  #1,d1
        andi.w  #-2,d1
        movea.l d1,a0
        bra.s   .entry
.end:   tst.b   d3
        beq.s   .flushed
        dc.l    $4e7a0002               ; movec cacr,d0  (68020+: code was written,
        ori.w   #$0808,d0               ;  clear the instruction and data caches)
        dc.l    $4e7b0002               ; movec d0,cacr
.flushed:
        sf      parity
        bra.s   .out
.slow:  st      parity
.out:   movem.l (sp)+,d0-d3/a0-a1
        rts

; Measure the display refresh once: 8 VBLs take 32 HZ200 ticks at 50 Hz,
; ~27 at 60 Hz, ~23 at 70 Hz. No VBL within 200 ms: use the timer.
detect_rate:
        move.l  HZ200.w,d2
        addi.l  #40,d2
        move.w  ORIG+$18c,d0
.edge:  cmp.w   ORIG+$18c,d0
        bne.s   .got
        cmp.l   HZ200.w,d2
        bpl.s   .edge
        bra.s   .use_timer
.got:   move.l  HZ200.w,d2
        move.w  ORIG+$18c,d0
        addq.w  #8,d0
.eight: cmp.w   ORIG+$18c,d0
        bhi.s   .eight
        move.l  HZ200.w,d0
        sub.l   d2,d0
        cmpi.l  #30,d0
        bcs.s   .use_timer
        sf      rate_mode
        rts
.use_timer:
        move.b  #1,rate_mode
        move.l  HZ200.w,last_tick
        rts

; ---- [1] Game-frame flip ($1534: clr.w $4de0.l / bsr $1bbe) ------------------
hook_game_flip:
        sf      in_pickups
        tst.b   scr_border              ; (only if the pickups never returned)
        beq.s   .bordered
        bsr     flush_scr_border
.bordered:
        clr.w   ORIG+$4de0
        st      game_frame
        tst.b   fast
        beq.s   .flip
        not.b   parity
.flip:  tst.b   ORIG+$2a1
        bne.s   .do_flip
        tst.b   menu_active
        beq.s   .do_flip
        bsr     menu_draw_overlay
.do_flip:
        jsr     ORIG+$1bbe
        tst.b   fast
        ble.s   .done
        st      level_live
        tst.b   catchup
        beq.s   .done
        sf      catchup
        tst.b   ORIG+$79a
        bne.s   .done
        st      did_catchup
        jsr     ORIG+$01c6              ; input
        jsr     ORIG+$02a6              ; walk
        jsr     ORIG+$07e8              ; jump
        jsr     ORIG+$091a              ; walk anim
        jsr     ORIG+$05ba              ; gravity / fall
        jsr     ORIG+$0612              ; floor / landing
        tst.w   ORIG+$0a64
        beq.s   .no_en
        jsr     ORIG+$0a46              ; enemy AI / patrol
.no_en: jsr     ORIG+$0c8a              ; fuse
        not.b   parity
        tst.b   ORIG+$79a
        beq.s   .done
        sf      did_catchup
        addq.l  #4,sp                   ; died in catch-up tick: skip 2nd tick
        jmp     ORIG+$155e
.done:  rts

; ---- [2] Mouse walk animation ($092e: addq.b #1,$9a9.l) -----------------------
; 8-frame walk cycle stepped every original frame.
hook_walk_anim:
        tst.b   parity
        beq.s   .skip
        addq.b  #1,ORIG+$9a9
.skip:  rts

; ---- [3] Pickups + crumbling ($1566: bsr $f10 / bsr $9ac) ---------------------
; A crumbling platform loses one step per original frame. The tiles these
; change are drawn via hook 14, which leaves the left border line to the end.
hook_pickups:
        tst.b   scroll
        beq.s   .flat
        bsr     scroll_frame            ; camera + background fills (after the replay)
.flat:
        tst.b   has_blitter
        sgt     in_pickups
        bsr     hook_2p_world
.skip:  sf      did_catchup
        sf      in_pickups
        tst.b   scr_border
        beq.s   .out
        bsr     flush_scr_border
.out:   rts

; ---- [5] Enemy records loaded ($11a0: move.l a0,$518.l) -----------------------
; 50 Hz: convert each enemy's per-frame values (slots 1..$a64 at $1fc6+n*64):
; animation delay d (+$08: d+1 frames per step) -> 2d+1; speed (dx +$2a / x rate
; +$2b, dy +$2c / y rate +$2d): an even step is halved, an odd one keeps its
; size and moves on half as many frames (rate r -> r/2; 0 and $ff, every
; frame -> $80).
hook_enemies_loaded:
        move.l  a0,ORIG+$518
        tst.b   fast
        beq.s   .done
        movem.l d0-d2/a1,-(sp)
        move.w  ORIG+$a64,d2
        beq.s   .out
.slot:  lea     OBJS+$1fc6,a1
        move.w  d2,d0
        lsl.w   #6,d0
        adda.w  d0,a1
        move.w  8(a1),d0
        add.w   d0,d0
        addq.w  #1,d0
        move.w  d0,8(a1)
        lea     $2a(a1),a1
        bsr.s   .axis
        bsr.s   .axis
        subq.w  #1,d2
        bne.s   .slot
.out:   movem.l (sp)+,d0-d2/a1
.done:  rts
.axis:  move.b  (a1)+,d0                ; step
        move.b  (a1),d1                 ; rate
        btst    #0,d0
        bne.s   .odd
        asr.b   #1,d0
        move.b  d0,-1(a1)
        bra.s   .next
.odd:   tst.b   d1
        beq.s   .every
        cmpi.b  #$ff,d1
        bne.s   .half
.every: moveq   #$80-256,d1
        bra.s   .put
.half:  lsr.b   #1,d1
.put:   move.b  d1,(a1)
.next:  addq.l  #1,a1
        rts

; ---- [4] Sprite pre-shift ($3cbc) ---------------------------------------------
; In:  a1 = sprite (4 interleaved planes, 16 px groups), d1 = shift 0..15,
;      d5 = group count. Out: a1 = $3cec, the sprite shifted right by d1 pixels,
;      each plane as one continuous stream (a group's spill goes to the next
;      group of the same plane), first group cleared. d0-d7/a0/a2-a6 kept.
; The original does this with a ror.l per word (39 % of the CPU on level 34);
; the blitter does each plane in one pass. No blitter (ST, TT): the original.
BLT_SRC_XINC    equ     $ffff8a20
BLT_SRC_ADDR    equ     $ffff8a24
BLT_DST_ADDR    equ     $ffff8a32
BLT_XCOUNT      equ     $ffff8a36
BLT_YCOUNT      equ     $ffff8a38
BLT_HOP         equ     $ffff8a3a
BLT_CTRL        equ     $ffff8a3c
BLT_SKEW        equ     $ffff8a3d

hook_shift:
        tst.b   has_blitter
        bmi.s   .probe
        bne.s   .blit
.cpu:   movem.w d0/d5,-(sp)             ; the replaced instructions
        lsl.w   #2,d5
        jmp     ORIG+$3cc2
.probe: bsr     probe_blitter
        tst.b   has_blitter
        beq.s   .cpu
.blit:  tst.b   masks_ok                ; routines 3 and 4 shift sprite data
        beq.s   .shift                  ; themselves as they draw (one pass less)
        cmpa.l  spr_base,a1
        bcs.s   .shift
        cmpa.l  spr_end,a1
        bcc.s   .shift
        cmpi.b  #4,ORIG+$4ddf
        beq.s   .direct
        cmpi.b  #3,ORIG+$4ddf
        bne.s   .shift
.direct:
        move.w  d1,cur_skew
        st      direct
        rts
.shift: movem.l d0/d2/d5/a0/a5,-(sp)
        lea     ORIG+$3cec,a5
        clr.l   (a5)                    ; group 0 has no spill coming in
        clr.l   4(a5)
        tst.w   d5
        bne.s   .n
        moveq   #1,d5
.n:     lea     BLT_SRC_XINC.w,a0
        move.w  #8,(a0)+                ; src x inc: next group, same plane
        move.w  #8,(a0)+                ; src y inc (one line)
        addq.l  #4,a0                   ; src address: per plane
        moveq   #-1,d0
        lsr.w   d1,d0
        move.w  d0,(a0)+                ; first word: only the bits shifted in from this group
        move.w  #-1,(a0)+
        move.w  #-1,(a0)+
        move.w  #8,(a0)+                ; dst x inc
        move.w  #8,(a0)+                ; dst y inc
        move.w  #$0203,BLT_HOP.w        ; HOP source, OP copy
        move.b  d1,BLT_SKEW.w           ; shift right d1, no FXSR/NFSR
        moveq   #3,d2
.plane: move.l  a1,BLT_SRC_ADDR.w
        move.l  a5,BLT_DST_ADDR.w
        move.w  d5,BLT_XCOUNT.w
        move.w  #1,BLT_YCOUNT.w
        move.b  #$c0,BLT_CTRL.w         ; start, HOG
.busy:  tst.b   BLT_CTRL.w
        bmi.s   .busy
        addq.l  #2,a1
        addq.l  #2,a5
        dbra    d2,.plane
        movem.l (sp)+,d0/d2/d5/a0/a5
        lea     ORIG+$3cec,a1
        rts

; Blitter present? (ST, TT: no.) Supervisor mode; bus error = no blitter.
probe_blitter:
        movem.l a0-a2,-(sp)
        move.w  sr,-(sp)
        ori.w   #$0700,sr
        move.l  $8.w,a2
        move.l  sp,a1
        lea     .none(pc),a0
        move.l  a0,$8.w
        sf      has_blitter
        tst.b   BLT_CTRL.w
        move.b  #1,has_blitter
.none:  move.l  a1,sp
        move.l  a2,$8.w
        move.w  (sp)+,sr
        movem.l (sp)+,a0-a2
        rts

; ---- [6]..[10] Sprite routines on the blitter ---------------------------------
; Entries 0-4 of the routine table at $4de2 (called from $3b32 with jsr (a3)).
; In (as the originals): a0 = screen, a1 = sprite data (shifted if the mode
; asks), a2 = save area, d1 = screen bytes to skip after a line, d2 = 16 px
; groups - 1, d3 = lines - 1, $4dce = extra source bytes per line (clipping).
; Sprite data and save area hold 8 bytes per group (4 interleaved plane
; words). All registers are kept. No blitter: the original CPU routine.
; Routines 5 (grab), 6 (the mouse, with its pixel death test) and 7 (behind:
; faster on the CPU, it needs a 4-plane test of the screen) stay on the CPU.
BLT_ENDMASK1    equ     $ffff8a28
BLT_ENDMASK2    equ     $ffff8a2a
BLT_ENDMASK3    equ     $ffff8a2c
TEMP_WORDS      equ     256             ; routine 4 mask: groups x lines (largest frame: 152)
MASK_BYTES      equ     32768           ; start-up masks: 1 word per 8-byte sprite group
LVL_BUF         equ     $80000          ; 64 KB level pack buffer in high RAM
LVL_MAX         equ     65536           ; LEVELS.MTL load buffer (tools/mtl.py FILE_MAX)
MAX_ENEMIES     equ     15              ; object slots 1..15 (tools/mtl.py MAX_ENEMIES)

; ---- Object table ------------------------------------------------------------------
; The original keeps $1fc2/$1fc4 and 10 object slots of 64 bytes (the mouse +
; 9 enemies) at $1fc2-$2245, with code right after. The build points every
; relocated address in that range here (hook table entry 30 says where) and
; copies the original contents: 16 slots, the mouse + 15 enemies. Sprite saves
; ($6c000 + slot * 1 KB) end at the screens at $70000 with slot 15.
        even
obj_table:
        dcb.b   4+16*64,0
OBJS            equ     obj_table-$1fc2 ; OBJS+$1fc6 = the mouse's slot, as ORIG+$1fc6 was

; ---- Level file (LEVELS.MTL) ----------------------------------------------------
; Every level comes from LEVELS.MTL (work/notes/LEVEL_FORMAT.md, "Level file"),
; written at build time from the original screens 0-39 by tools/mtl.py. Choosing
; level n builds the game's 512-byte screen record from it (lvl_rec) and points
; the original loaders ($10bc slots/start/palette, $1958 map, $1130 enemies)
; at it, so they and everything after them are unchanged. Until scrolling
; (step 5) the record holds the level's top-left 16 x 12 cells.
; SCRENS1.BIN is still loaded: the title screen (40) reads its slots and
; palette from $45000.

; [17] $00c4: move.l #$40000,d1 / move.l #$6000,d0 / bsr $2fec (SCRENS1.BIN)
hook_load_files:
        move.l  $70.w,orig_vbl          ; save TOS VBL for safe GEMDOS disk access
        move.l  #$40000,d1
        move.l  #$6000,d0
        jsr     ORIG+$2fec              ; (prints a disk error and goes on if missing)
        lea     lvl_name(pc),a0
        move.l  #LVL_BUF,d1
        move.l  #LVL_MAX,d0
        jmp     ORIG+$2fec

lvl_name:
        dc.b    "LEVELS.MTL",0
        even

; [18] $1506: moveq #9,d1 / ext.l d0 / lsl.w d1,d0 / addi.l #$40000,d0 /
; move.l d0,$518 -- d0 = level number.
LV_W            equ     0               ; level record offsets (see tools/mtl.py)
LV_H            equ     1
LV_START        equ     20              ; x, y: signed world pixels
LV_SFLAGS       equ     24
LV_COUNT        equ     25
LV_SLOTS        equ     26
LV_PALETTE      equ     58
LV_CELLS        equ     90

hook_level_select:
        movem.l d0-d4/a0-a3,-(sp)
        movea.l lvl_src,a0              ; LEVELS.MTL, or the editor's set (test play)
        cmp.w   6(a0),d0                ; no such level: the first
        bcs.s   .known
        moveq   #0,d0
.known: add.w   d0,d0
        add.w   d0,d0
        movea.l a0,a1
        adda.l  8(a0,d0.w),a1           ; a1: the level
        move.l  a1,lvl_cur
        moveq   #0,d1
        move.b  LV_W(a1),d1
        move.w  d1,lvl_w
        move.b  LV_H(a1),d1
        move.w  d1,lvl_h
        sf      scroll
        sf      has_clean_ring
        st      in_level_load
        btst    #0,3(a1)                ; flags bit 0: scrolling
        beq.w   .flat
        tst.b   can_scroll
        beq.w   .flat
        move.w  lvl_w,d1
        addq.w  #5,d1
        lsl.w   #3,d1
        move.w  d1,ls
        move.w  d1,d2
        mulu    #RING_R,d1
        move.l  d1,ring_copy
        mulu    #RING_LINES,d2
        move.l  d2,ring_slot
        move.l  $436.w,d1               ; _memtop: usable RAM below TOS screen & BSS
        cmp.l   PHYSTOP.w,d1
        bls.s   .mtop_ok
        move.l  PHYSTOP.w,d1
        subi.l  #$8000,d1               ; safety margin if _memtop looks uninitialized
.mtop_ok:
        subi.l  #$2000,d1               ; keep 8 KB headroom for user/supervisor stack
        subi.l  #RING0,d1
        bcs.s   .flat
        move.l  d2,d0
        add.l   d2,d0
        cmp.l   d1,d0                   ; at least 2 rings must fit safely below stack/screen
        bhi.s   .flat
        st      scroll
        add.l   d2,d0
        cmp.l   d1,d0
        sls     has_clean_ring
        lea     ls_tab,a2
        moveq   #0,d0
        move.w  ls,d1
        ext.l   d1
        move.w  #255,d2
.lst:   move.l  d0,(a2)+
        add.l   d1,d0
        dbra    d2,.lst
.flat:  move.l  #$03ff04bd,ORIG+$4dd2   ; clip window (scrolling: set per frame)
        move.l  #$04000500,ORIG+$4dd6
        move.w  lvl_h,d1                ; lowest mouse y: $400 + H*16 + 47
        lsl.w   #4,d1
        addi.w  #$42f,d1
        move.w  d1,ORIG+$684
        move.w  d1,ORIG+$68c
        move.w  lvl_w,d1                ; rightmost mouse x: $400 + W*16 - 26
        lsl.w   #4,d1
        addi.w  #$3e6,d1
        move.w  d1,ORIG+$2c6
        tst.b   is020
        beq.s   .nf
        dc.l    $4e7a0002               ; movec cacr,d0
        ori.w   #$0808,d0               ; clear the caches (code was written)
        dc.l    $4e7b0002               ; movec d0,cacr
.nf:
        lea     lvl_rec,a2
        lea     LV_SLOTS(a1),a0         ; slots + palette: record $000-$03f
        movea.l a2,a3
        moveq   #64-1,d1
.head:  move.b  (a0)+,(a3)+
        dbra    d1,.head
        move.w  LV_START(a1),d1
        addi.w  #$400,d1
        move.w  d1,(a3)+                ; $040 start x
        move.w  LV_START+2(a1),d1
        addi.w  #$400,d1
        move.w  d1,(a3)+                ; $042 start y
        move.b  LV_SFLAGS(a1),(a3)+     ; $044 flags
        moveq   #0,d2                   ; $045 map: 16 x 12 window, 0 outside the level
        move.b  LV_W(a1),d2
        moveq   #0,d3
        move.b  LV_H(a1),d3
        lea     LV_CELLS(a1),a0
        moveq   #0,d0                   ; row
.row:   moveq   #0,d1                   ; column
.col:   moveq   #0,d4
        cmp.w   d3,d0
        bcc.s   .put
        cmp.w   d2,d1
        bcc.s   .put
        move.b  (a0,d1.w),d4
.put:   move.b  d4,(a3)+
        addq.w  #1,d1
        cmpi.w  #16,d1
        bne.s   .col
        cmp.w   d3,d0
        bcc.s   .nextrow
        adda.w  d2,a0
.nextrow:
        addq.w  #1,d0
        cmpi.w  #12,d0
        bne.s   .row
        move.w  d2,d0                   ; enemies follow the cells, word aligned
        mulu.w  d3,d0
        addq.l  #1,d0
        andi.w  #-2,d0
        lea     LV_CELLS(a1,d0.l),a0
        moveq   #0,d1
        move.b  LV_COUNT(a1),d1
        cmpi.w  #MAX_ENEMIES,d1
        bls.s   .count
        moveq   #MAX_ENEMIES,d1
.count: move.b  d1,(a3)+                ; $105 count, $106 records
        bra.s   .next
.enemy: moveq   #24-1,d2                ; copy; then +$400 on x, y, box (words 0, 1, 8-11)
        movea.l a3,a1                   ;  = +4 on their high bytes (odd address: bytes)
.copy:  move.b  (a0)+,(a3)+
        dbra    d2,.copy
        addq.b  #4,(a1)
        addq.b  #4,2(a1)
        addq.b  #4,16(a1)
        addq.b  #4,18(a1)
        addq.b  #4,20(a1)
        addq.b  #4,22(a1)
.next:  dbra    d1,.enemy
        move.l  #lvl_rec,ORIG+$518
        movem.l (sp)+,d0-d4/a0-a3
        rts

; ---- 64 x 48 collision map ------------------------------------------------------
; The original keeps one byte per cell for a 16 x 12 screen at $1e82, indexed
; row << 4 | col. Here the map is coll_map, 64 x 48, indexed row * 64 + col
; (a word), whatever the level's size; cells outside the level read as empty
; (MAP_GUARD, a 0 byte after the map). Every index goes through $570 (hook 21);
; index -> pixels at $19f8 and $1000 (hook 22 + static patches), one row up
; in the side test ($8f2), the exit search ($f6e) and the map's base address
; (init) are the other places that know the layout.
MAP_W           equ     64
MAP_H           equ     48
MAP_GUARD       equ     MAP_W*MAP_H

; [21] $0570: d0 = x - $400, d1 = y - $3fe (>= 0) -> d1 cell, a0 map.
hook_cell:
        lea     coll_map,a0
        lsr.w   #4,d0
        cmp.w   lvl_w,d0
        bcc.s   .out
        lsr.w   #4,d1
        cmp.w   lvl_h,d1
        bcc.s   .out
        lsl.w   #6,d1
        or.w    d0,d1
        rts
.out:   move.w  #MAP_GUARD,d1
        rts

; [22] $1a00, $1000: d1 = the pixel y of cell d7's row.
hook_row:
        move.w  d7,d1
        lsr.w   #2,d1
        andi.w  #$fff0,d1
        rts

; [23] $1958: the map, from the level's cells (the record's 16 x 12 copy is
; skipped: $1130 reads the enemies after it). Collision bytes as the original
; (crumbling $8f, cheese $cf counted in $19d0, spring $c6, else the slot; bit 5
; kept); the cells of the 16 x 12 screen are drawn into both screens.
hook_build_map:
        lea     coll_map,a0
        move.w  #(MAP_GUARD+4)/4-1,d0
.clr:   clr.l   (a0)+
        dbra    d0,.clr
        addi.l  #192,ORIG+$518
        movea.l lvl_cur,a1
        lea     LV_CELLS(a1),a1
        moveq   #0,d5                   ; row
.row:   moveq   #0,d4                   ; column
.col:   moveq   #0,d0
        move.b  (a1)+,d0
        move.w  d0,d1
        andi.w  #$1f,d1
        move.w  d0,d3
        andi.w  #$20,d3
        cmpi.b  #9,d1
        bne.s   .n9
        move.w  #$8f,d1
.n9:    cmpi.b  #$f,d1
        bne.s   .nf
        move.w  #$cf,d1
        addq.w  #1,ORIG+$19d0
.nf:    cmpi.b  #7,d1
        bne.s   .n7
        move.w  #$c6,d1
.n7:    or.w    d3,d1
        move.w  d5,d7
        lsl.w   #6,d7
        add.w   d4,d7
        lea     coll_map,a0
        move.b  d1,(a0,d7.w)
        tst.b   scroll                  ; scrolling: the rings are drawn from the map
        bne.s   .next
        cmpi.w  #12,d5
        bcc.s   .next
        cmpi.w  #16,d4
        bcc.s   .next
        movem.l d4-d5/a1,-(sp)
        move.l  #$70000,ORIG+$4e26
        jsr     ORIG+$19d2
        move.l  #$78000,ORIG+$4e26
        jsr     ORIG+$1a50
        movem.l (sp)+,d4-d5/a1
.next:  addq.w  #1,d4
        cmp.w   lvl_w,d4
        bcs     .col
        addq.w  #1,d5
        cmp.w   lvl_h,d5
        bcs     .row
        rts

; ---- Sprite masks, built once at start-up (blitter machines) ------------------
; For every frame of the table at $2876 (191 frames: +0 width-1, +2 height-1,
; +6 pointer to the cut sprite data), one word per 16 px group: the OR of its
; 4 planes (the non-transparent pixels). The masks mirror the sprite data at a
; quarter of its size: mask = mask_buf + (sprite - spr_base) / 4, which also
; holds for a clipped sprite (its offsets are whole groups).
build_masks:
        movem.l d0-d7/a0-a2,-(sp)
        lea     ORIG+$2876,a0
        move.w  #191-1,d7
        moveq   #-1,d3                  ; lowest sprite address
        moveq   #0,d4                   ; end of the highest
.ext:   move.w  (a0),d0
        lsr.w   #4,d0
        addq.w  #1,d0
        move.w  2(a0),d1
        addq.w  #1,d1
        mulu.w  d1,d0
        lsl.l   #3,d0                   ; bytes
        move.l  6(a0),d1
        cmp.l   d3,d1
        bcc.s   .nomin
        move.l  d1,d3
.nomin: add.l   d1,d0
        cmp.l   d4,d0
        bls.s   .nomax
        move.l  d0,d4
.nomax: lea     10(a0),a0
        dbra    d7,.ext
        move.l  d4,d0
        sub.l   d3,d0
        lsr.l   #2,d0
        cmpi.l  #MASK_BYTES,d0
        bhi.s   .out                    ; doesn't fit: routine 4 builds T itself
        move.l  d3,spr_base
        move.l  d4,spr_end
        lea     ORIG+$2876,a0
        move.w  #191-1,d7
.frame: move.w  (a0),d6
        lsr.w   #4,d6
        addq.w  #1,d6
        move.w  2(a0),d1
        addq.w  #1,d1
        mulu.w  d1,d6
        subq.w  #1,d6
        movea.l 6(a0),a1
        move.l  a1,d0
        sub.l   d3,d0
        lsr.l   #2,d0
        lea     mask_buf,a2
        adda.l  d0,a2
.group: move.l  (a1)+,d0
        or.l    (a1)+,d0
        move.l  d0,d1
        swap    d1
        or.w    d1,d0
        move.w  d0,(a2)+
        dbra    d6,.group
        lea     10(a0),a0
        dbra    d7,.frame
        st      masks_ok
.out:   movem.l (sp)+,d0-d7/a0-a2
        rts

blt_r0: tst.b   has_blitter
        bgt.s   .go
        jmp     ORIG+$3b36
.go:    movem.l d0-d7/a0-a6,-(sp)
        bsr     blt_setup
        move.w  #$0203,d0               ; copy
        bsr     blt_draw_rect
        movem.l (sp)+,d0-d7/a0-a6
        rts

blt_r1: tst.b   has_blitter
        bgt.s   .go
        jmp     ORIG+$3b54
.go:    movem.l d0-d7/a0-a6,-(sp)
        bsr     blt_setup
        bsr     blt_save
        move.w  #$0203,d0
        bsr     blt_draw_rect
        movem.l (sp)+,d0-d7/a0-a6
        rts

blt_r2: tst.b   has_blitter
        bgt.s   .go
        jmp     ORIG+$3b76
.go:    movem.l d0-d7/a0-a6,-(sp)
        tst.b   p_border
        beq.s   .setup
        sf      p_border
        lea     CLEAN_BG,a5
        bsr     border_a5
.setup: bsr     blt_setup
        movea.l a2,a3                   ; save area -> screen
        tst.b   clean
        beq.s   .src
        movea.l a0,a3                   ; or the same place in the clean background
        tst.b   scroll
        beq.s   .cflat
        adda.l  clean_delta,a3
        bra.s   .cstr
.cflat: suba.l  ORIG+$4e26,a3
        adda.l  #CLEAN_BG,a3
.cstr:  moveq   #2,d2
        move.w  blt_dyf,d3
        bra.s   .dst
.src:   moveq   #2,d2
        moveq   #2,d3
.dst:
        movea.l a0,a5
        moveq   #2,d4
        move.w  blt_dyf,d5
        move.w  blt_w,d6
        lsl.w   #2,d6
        move.w  blt_l,d7
        move.w  #$0203,d0
        bsr     bltop
        movem.l (sp)+,d0-d7/a0-a6
        rts

blt_r3: tst.b   has_blitter
        bgt.s   .go
        jmp     ORIG+$3b94
.go:    movem.l d0-d7/a0-a6,-(sp)
        bsr     blt_setup
        tst.b   direct
        bne.s   .skew
        move.w  #$0206,d0               ; source XOR screen
        bsr     blt_draw_rect
        bra.s   .out
.skew:  sf      direct                  ; unshifted sprite: shift each plane as it goes
        bsr     blt_skew_setup
        moveq   #3,d1
.plane: movea.l a1,a3
        move.w  #$0206,d0
        bsr     blt_plane_to_screen
        addq.l  #2,a0
        addq.l  #2,a1
        dbra    d1,.plane
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts

; Masked: the sprite is drawn where it isn't colour 0. Per plane: screen =
; (screen AND NOT T) OR sprite, T = the sprite's non-transparent pixels.
; Usually (hook 4 left the sprite unshifted, `direct`): T comes from the masks
; built at start-up and both passes shift on the fly (8 passes in all).
; Otherwise T is ORed together from the 4 shifted planes first (12 passes).
; The mask the original builds on the CPU ($4cec) is never built here (hook 11).
blt_r4: tst.b   has_blitter
        bgt.s   .go
        jmp     ORIG+$3bb6
.go:    movem.l d0-d7/a0-a6,-(sp)
        bsr     blt_setup
        bsr     blt_save
        tst.b   direct
        beq.s   .tpath
        sf      direct
        move.l  a1,d0                   ; T = masks + (sprite - spr_base) / 4
        sub.l   spr_base,d0
        lsr.l   #2,d0
        lea     mask_buf,a4
        adda.l  d0,a4
        bsr     blt_skew_setup
        moveq   #3,d1
.dplane:
        movea.l a4,a3                   ; screen plane = NOT T AND screen
        moveq   #2,d2
        move.w  blt_mya,d3
        movea.l a0,a5
        moveq   #8,d4
        move.w  blt_dyp,d5
        move.w  blt_w,d6
        move.w  blt_l,d7
        move.w  #$0204,d0
        bsr     bltop
        movea.l a1,a3                   ; screen plane OR= sprite plane
        move.w  #$0207,d0
        bsr     blt_plane_to_screen
        addq.l  #2,a0
        addq.l  #2,a1
        dbra    d1,.dplane
        bra.s   .out
.tpath: movea.l a1,a3                   ; T = sprite plane 0 | 1 | 2 | 3
        moveq   #8,d2
        move.w  blt_syp,d3
        lea     blt_t,a5
        moveq   #2,d4
        moveq   #2,d5
        move.w  blt_w,d6
        move.w  blt_l,d7
        move.w  #$0203,d0
        bsr     bltop
        moveq   #2,d1
.or:    addq.l  #2,a3
        move.w  #$0207,d0
        bsr     bltop
        dbra    d1,.or
        moveq   #3,d1
.plane: lea     blt_t,a3                ; screen plane = NOT T AND screen
        moveq   #2,d2
        moveq   #2,d3
        movea.l a0,a5
        moveq   #8,d4
        move.w  blt_dyp,d5
        move.w  #$0204,d0
        bsr     bltop
        movea.l a1,a3                   ; screen plane OR= sprite plane
        move.w  #$0207,d0
        bsr     blt_plane_to_screen
        addq.l  #2,a0
        addq.l  #2,a1
        dbra    d1,.plane
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts

; Shift right by cur_skew on the fly. The first word of each line only takes the
; bits shifted in from its own group: the bits from the left come from the
; previous blit's last word, and are 0 (transparent) in the original.
blt_skew_setup:
        move.w  cur_skew,d0
        move.b  d0,BLT_SKEW.w
        moveq   #-1,d2
        lsr.w   d0,d2
        move.w  d2,BLT_ENDMASK1.w
        rts

; ---- [13] Mask build ($4cec) --------------------------------------------------
; Only routine 4 (CPU) reads the mask. Modes $0707/$0504 build one for
; routine 7/4 drawn elsewhere; skip it unless the CPU routine 4 will use it.
hook_mask:
        cmpi.b  #4,ORIG+$4ddf           ; routine = low nibble of the mode word $4dde
        bne.s   .skip
        tst.b   has_blitter
        bgt.s   .skip                   ; blitter routine 4 works out its own
        move.l  a1,-(sp)                ; the replaced instructions
        movea.l #ORIG+$4e90,a4
        jmp     ORIG+$4cf4
.skip:  rts

; Sizes and line increments from d1-d3/$4dce; full masks, no shift.
blt_setup:
        move.w  d2,d0
        addq.w  #1,d0
        move.w  d0,blt_w
        move.w  d3,d0
        addq.w  #1,d0
        move.w  d0,blt_l
        move.w  d1,d0
        addq.w  #2,d0
        move.w  d0,blt_dyf               ; screen, all planes (x inc 2)
        addq.w  #6,d0
        move.w  d0,blt_dyp               ; screen, one plane (x inc 8)
        move.l  ORIG+$4dce,d0
        move.w  d0,d2
        addq.w  #2,d0
        move.w  d0,blt_syf               ; sprite, all planes
        addq.w  #6,d0
        move.w  d0,blt_syp               ; sprite, one plane
        lsr.w   #2,d2
        addq.w  #2,d2
        move.w  d2,blt_mya               ; start-up mask (1 word per group)
        moveq   #-1,d0
        move.w  d0,BLT_ENDMASK1.w
        move.w  d0,BLT_ENDMASK2.w
        move.w  d0,BLT_ENDMASK3.w
        clr.b   BLT_SKEW.w
        rts

; Save the screen rectangle (all planes) to the save area a2.
blt_save:
        tst.b   clean                   ; restores come from clean_bg: nothing to save
        bne.s   .none
        movea.l a0,a3
        moveq   #2,d2
        move.w  blt_dyf,d3
        movea.l a2,a5
        moveq   #2,d4
        moveq   #2,d5
        move.w  blt_w,d6
        lsl.w   #2,d6
        move.w  blt_l,d7
        move.w  #$0203,d0
        bra     bltop
.none:  rts

; ---- Clean background ----------------------------------------------------------
; The original saves the screen under every sprite as it draws it and puts it
; back two frames later. Here, on blitter machines, a copy of the level's
; background (clean_bg) is kept instead, and restoring a sprite copies its
; rectangle from there: no save pass at all. clean_bg is taken when a level has
; been built (hook 13). All sprites are restored before any is drawn again
; ($1720, then $170e). Two things keep this exact:
; - clean_bg must show what the other restores expect under them. A tile change
;   is drawn into this screen at once and replayed into the other screen next
;   frame, after that screen's restores; clean_bg takes it at the replay
;   (hook 19), so both screens' restores see the background as it was.
; - Objects restored another way (EOR: the ball, sparks; copy: crushers) are
;   restored first, in their original order, and the clean_bg copies after
;   (hook 20). An EOR sprite undoes itself only on the pixels it was drawn on;
;   a clean_bg copy done before it (the mouse passing close) left it EORing
;   bare background: a trail of sprite pieces.
; Not on levels with a swinging rope (type $18): its line is EOR-drawn between
; the restores and the draws and lives in the saves; those levels keep them.

; [20] $1720: restore objects 0..count ($32c each).
hook_restore_all:
        tst.b   scroll
        beq.s   .flat
        bsr     cur_sb                  ; restore with the camera the screen was drawn with
        bsr     set_active
.flat:  bsr     menu_restore_overlay
        move.w  ORIG+$a64,d5
        tst.b   clean
        beq.s   .all_go
        bsr.w   .two
        bra.s   .rest_p2
.all_go:
        ; When clean==0 (e.g. 1 MB STE 2-ring scrolling or rope levels), sprites save/restore
        ; the live screen. Draw order is enemies -> P1 -> P2, so restore P2 FIRST (LIFO),
        ; then P1 (d6=0), then enemies (d6=1..count), preventing overlapping ghost trails!
        tst.b   two_player
        beq.s   .all_p1
        tst.b   p2_dead
        beq.s   .ag_p2
        tst.b   p2_rest
        beq.s   .all_p1
        subq.b  #1,p2_rest
.ag_p2: bsr     swap_p2_slot
        moveq   #0,d0
        jsr     ORIG+$32c
        bsr     swap_p2_slot
.all_p1:
        clr.w   d6
.all:   tst.w   d6
        bne.s   .all_r
        tst.b   two_player
        beq.s   .all_r
        tst.b   p1_dead
        beq.s   .all_r
        tst.b   p1_rest
        beq.s   .all_n
        subq.b  #1,p1_rest
.all_r: move.w  d6,d0
        jsr     ORIG+$32c
.all_n: addq.w  #1,d6
        dbra    d5,.all
        rts
.rest_p2:
        tst.b   two_player
        beq.s   .r_out
        tst.b   p2_dead
        beq.s   .rp2_go
        tst.b   p2_rest
        beq.s   .r_out
        subq.b  #1,p2_rest
.rp2_go:
        bsr     swap_p2_slot
        moveq   #0,d0
        jsr     ORIG+$32c
        bsr     swap_p2_slot
.r_out: rts
.two:   moveq   #0,d7                   ; pass 0: not routine 2, pass 1: routine 2
.pass:  move.w  ORIG+$a64,d5
        clr.w   d6
.obj:   move.w  d6,d0
        lsl.w   #6,d0
        lea     OBJS+$1fc6+$1f,a0       ; restore mode, low byte: routine
        moveq   #$f,d1
        and.b   (a0,d0.w),d1
        subq.b  #2,d1
        seq     d1
        cmp.b   d7,d1
        bne.s   .skip
        tst.w   d6
        bne.s   .obj_r
        tst.b   two_player
        beq.s   .obj_r
        tst.b   p1_dead
        beq.s   .obj_r
        tst.b   p1_rest
        beq.s   .skip
        subq.b  #1,p1_rest
.obj_r: move.w  d6,d0
        movem.w d5-d7,-(sp)
        jsr     ORIG+$32c
        movem.w (sp)+,d5-d7
.skip:  addq.w  #1,d6
        dbra    d5,.obj
        not.b   d7
        bne.s   .pass
        rts

; [13] $151c: bsr $1092 (build the level) / bsr $170e (draw the sprites)
hook_level_built:
        sf      in_pickups
        sf      scr_border
        sf      level_live
        sf      catchup
        sf      did_catchup
        jsr     ORIG+$1092
        tst.b   p2_spr_ok
        bne.s   .p2_ok
        bsr     p2_build_sprites
.p2_ok: tst.b   two_player
        beq.w   .no_2p_init
        clr.w   p1_invuln
        clr.w   p2_invuln
        clr.w   p1_dying
        clr.w   p2_dying
        clr.w   p1_fb2
        clr.w   p2_fb2
        sf      p1_dead
        sf      p2_dead
        sf      p1_final
        sf      p2_final
        sf      p1_rest
        sf      p2_rest
        move.w  OBJS+$1fc6+0,d0
        move.w  OBJS+$1fc6+2,d1
        move.w  d0,p1_start_x
        move.w  d1,p1_start_y
        lea     p1_state,a1
        bsr     save_mouse_ctx
        lea     p2_state,a1
        bsr     save_mouse_ctx
        ; Offset P2's starting X by -16 (or +16 if near left edge) so both mice are visible
        lea     p2_state,a1
        move.w  p1_start_x,d0
        cmpi.w  #$410,d0
        blt.s   .p2_rt
        subi.w  #16,d0
        bra.s   .p2_x
.p2_rt: addi.w  #16,d0
.p2_x:  move.w  d0,p2_start_x
        move.w  p1_start_y,p2_start_y
        move.w  d0,0(a1)
        move.w  d0,$0c(a1)
        move.w  d0,$18(a1)
.no_2p_init:
        tst.b   scroll
        beq.s   .flat
        move.b  has_clean_ring,clean
        beq.s   .sinit
        bsr.s   clean_allowed           ; Z=1 if level has rope or copy-restored crusher
        bne.s   .sinit
        sf      clean
.sinit: bsr     scroll_level_init
        bra.s   .draw_init
.flat:  bsr.s   clean_setup
.draw_init:
        tst.b   two_player
        bne.w   hook_2p_draw
        jmp     ORIG+$170e              ; its rts returns to the level loader

; Out: Z=1 if any enemy is a rope ($18) or uses restore mode routine 0 (copy, e.g. crushers).
; Such objects modify the live screen directly, so clean_bg restores break them.
clean_allowed:
        move.w  ORIG+$a64,d0
        beq.s   .ok
        lea     OBJS+$1fc6+$40+$28,a0   ; slot 1 type
        subq.w  #1,d0
.chk:   cmpi.b  #$18,(a0)               ; rope: EOR line drawn between restore and draw
        beq.s   .bad
        moveq   #$f,d1
        and.b   -$9(a0),d1              ; restore mode (+$1f) routine 0 = copy (crushers)
        beq.s   .bad
        lea     64(a0),a0
        dbra    d0,.chk
.ok:    moveq   #1,d0                   ; Z=0: clean restores allowed
        rts
.bad:   moveq   #0,d0                   ; Z=1: keep live save/restore
        rts

clean_setup:
        movem.l d0-d7/a0-a6,-(sp)
        sf      clean
        sf      p_border
        tst.b   masks_ok                ; (only set with a blitter)
        beq.s   .out
        cmpi.l  #$100000,PHYSTOP.w      ; clean_bg lives at RING0 (unused on flat levels)
        bcs.s   .out
        bsr.s   clean_allowed
        beq.s   .out
.copy:  moveq   #-1,d0
        move.w  d0,BLT_ENDMASK1.w
        move.w  d0,BLT_ENDMASK2.w
        move.w  d0,BLT_ENDMASK3.w
        clr.b   BLT_SKEW.w
        movea.l ORIG+$4e26,a3           ; both screens hold the bare level now
        lea     CLEAN_BG,a5
        moveq   #2,d2
        moveq   #2,d3
        moveq   #2,d4
        moveq   #2,d5
        move.w  #16000,d6
        moveq   #1,d7
        move.w  #$0203,d0
        bsr     bltop
        st      clean
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts

; [14] $1a46: a tile was queued for the other screen; draw it now into this
; screen. Then the left border line ($191a: only after a tile in column 0,
; $1956 = its x). The line sets 1 px per line to colour 12 whatever is under
; it, so drawing it once after several EOR'd tiles gives the same pixels as
; after each: in the pickups/crumbling step (2-4 tiles in column 0 under a
; crumbling wall) it is drawn once at the end.
hook_tile:
        tst.b   scroll
        beq.s   .flat
        bra     world_tile              ; (world_tile does the border in column 0)
.flat:  movem.l d0-d5/a1-a2,-(sp)
        jsr     ORIG+$3ab6
        movem.l (sp)+,d0-d5/a1-a2
        tst.b   in_pickups
        bne.s   .defer
        jmp     ORIG+$191a
.defer: bsr.s   border_wanted
        bne.s   .out
        st      scr_border
.out:   rts

; [19] $1a70: bsr $3ab6 / subq.w #1,$1a88 -- the queued tile into this
; screen, and on clean levels into clean_bg (its border before the next read,
; blt_r2). Returns the subq's flags for the bne after it.
hook_tile_replay:
        tst.b   scroll
        beq.s   .flat
        bsr     world_tile
        tst.b   has_clean_ring
        beq.s   .done
        movem.l a5,-(sp)
        lea     sbuf+2*SB_SIZE,a5
        bsr     world_tile_sb
        movem.l (sp)+,a5
        bra.s   .done
.flat:  movem.l d0-d5/a1-a2,-(sp)
        jsr     ORIG+$3ab6
        movem.l (sp)+,d0-d5/a1-a2
        tst.b   clean
        beq.s   .done
        move.l  ORIG+$4e26,-(sp)
        move.l  #CLEAN_BG,ORIG+$4e26
        jsr     ORIG+$3ab6
        move.l  (sp)+,ORIG+$4e26
        bsr.s   border_wanted
        bne.s   .done
        st      p_border
.done:  subq.w  #1,ORIG+$1a88
        rts

; Z set when $191a would draw the border line now.
border_wanted:
        tst.w   ORIG+$1956
        bne.s   .no
        tst.w   ORIG+$3ab4
.no:    rts

flush_scr_border:
        sf      scr_border
        movem.l a5,-(sp)
        movea.l ORIG+$4e26,a5
        bsr     border_a5
        movem.l (sp)+,a5
        rts

; [15], [16] Routines 6 and 7 on the CPU: the originals ($3c38, $3c86) with
; their save writes taken out on clean levels.
cpu_r6: tst.b   clean
        bne.s   .l
        jmp     ORIG+$3c38
.l:     move.w  d2,d0
.g:     move.l  (a1),d6                 ; mask: planes 0-2 (as the original)
        bne.s   .draw
        tst.l   4(a1)
        bne.s   .draw
        addq.l  #8,a1
        addq.l  #8,a0
        dbra    d0,.g
        bra.s   .next
.draw:  or.l    2(a1),d6
        move.l  d6,d7
        swap    d7
        or.l    d7,d6
        not.l   d6
        move.l  (a0),d5
        and.l   d6,d5
        or.l    (a1)+,d5
        move.l  d5,(a0)+
        move.l  d6,d5                   ; mouse pixel on colour 12-15: killed
        not.w   d5
        and.w   (a0),d5
        and.w   2(a0),d5
        or.w    d5,ORIG+$4de0
        move.l  (a0),d5
        and.l   d6,d5
        or.l    (a1)+,d5
        move.l  d5,(a0)+
        dbra    d0,.g
.next:  adda.w  d1,a0
        adda.l  ORIG+$4dce,a1
        dbra    d3,.l
        rts

cpu_r7: tst.b   clean
        bne.s   .l
        jmp     ORIG+$3c86
.l:     move.w  d2,d0
.g:     move.l  (a1),d5                 ; transparent sprite group?
        or.l    4(a1),d5
        bne.s   .nempty
        addq.l  #8,a1
        addq.l  #8,a0
        dbra    d0,.g
        bra.s   .next
.nempty:
        move.l  (a0),d5                 ; where the screen is colour 0
        or.l    4(a0),d5
        bne.s   .mask
        move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
        dbra    d0,.g
        bra.s   .next
.mask:  move.l  d5,d6
        swap    d6
        or.l    d5,d6
        not.l   d6
        move.l  d6,d5
        and.l   (a1)+,d5
        or.l    d5,(a0)+
        and.l   (a1)+,d6
        or.l    d6,(a0)+
        dbra    d0,.g
.next:  adda.w  d1,a0
        adda.l  ORIG+$4dce,a1
        dbra    d3,.l
        rts

; Sprite a1 (all planes) to the screen a0 with HOP/OP d0.
blt_draw_rect:
        movea.l a1,a3
        moveq   #2,d2
        move.w  blt_syf,d3
        movea.l a0,a5
        moveq   #2,d4
        move.w  blt_dyf,d5
        move.w  blt_w,d6
        lsl.w   #2,d6
        move.w  blt_l,d7
        bra     bltop

; One plane of a3 (sprite or mask layout) to one plane of the screen a0, HOP/OP d0.
blt_plane_to_screen:
        moveq   #8,d2
        move.w  blt_syp,d3
        movea.l a0,a5
        moveq   #8,d4
        move.w  blt_dyp,d5
        move.w  blt_w,d6
        move.w  blt_l,d7

; One blitter pass: a3 source, a5 destination, d2/d3 source x/y increment,
; d4/d5 destination x/y increment, d6 words per line, d7 lines, d0 HOP<<8|OP.
; HOG mode: the CPU waits until it is done.
bltop:  lea     BLT_SRC_XINC.w,a6
        move.w  d2,(a6)+                ; $8a20
        move.w  d3,(a6)+                ; $8a22
        move.l  a3,(a6)+                ; $8a24
        addq.l  #6,a6                   ; end masks
        move.w  d4,(a6)+                ; $8a2e
        move.w  d5,(a6)+                ; $8a30
        move.l  a5,(a6)+                ; $8a32
        move.w  d6,(a6)+                ; $8a36
        move.w  d7,(a6)+                ; $8a38
        move.w  d0,(a6)+                ; $8a3a HOP, $8a3b OP
        move.b  #$c0,(a6)               ; $8a3c start, HOG
.busy:  tst.b   (a6)
        bmi.s   .busy
        rts

; ---- [12] Left border line ($192e) --------------------------------------------
; The game draws colour 12 into pixel column 0 of all 200 lines of the screen
; being drawn (planes 0/1 bit 15 cleared, planes 2/3 set): 10 % of a busy frame
; on the CPU. Two blitter passes with an end mask of bit 15.
hook_border:
        tst.b   has_blitter
        bgt.s   .go
        move.w  #$c7,d0                 ; the replaced instructions
        move.l  #$7fff7fff,d1
        jmp     ORIG+$1938
.go:    movem.l a5,-(sp)
        movea.l ORIG+$4e26,a5           ; the screen being drawn
        bsr.s   border_a5
        movem.l (sp)+,a5
        rts

; The border line into the screen at a5 (blitter).
border_a5:
        movem.l d0-d7/a3/a5-a6,-(sp)
        move.w  #$8000,d0
        move.w  d0,BLT_ENDMASK1.w
        move.w  d0,BLT_ENDMASK2.w
        move.w  d0,BLT_ENDMASK3.w
        clr.b   BLT_SKEW.w
        movea.l a5,a3                   ; (no source read)
        moveq   #2,d2
        moveq   #2,d3
        moveq   #2,d4
        move.w  #158,d5                 ; next line, words 0-1
        moveq   #2,d6
        move.w  #200,d7
        move.w  #$0000,d0               ; planes 0/1: bit 15 = 0
        bsr     bltop
        addq.l  #4,a5
        move.w  #$000f,d0               ; planes 2/3: bit 15 = 1
        bsr     bltop
        movem.l (sp)+,d0-d7/a3/a5-a6
        rts

; ---- Scrolling ------------------------------------------------------------------
; Design: work/notes/RESEARCH.md, "Scrolling (step 5)". Two ring buffers above
; $80000 hold the playfield (one per screen); the original screens at
; $70000/$78000 keep the HUD (score strip, panel) drawn by the original code.
; World line y is ring line y mod R and again R lines below, so the window is
; contiguous wherever it starts. The background is drawn into the rings in
; 8-line bands from the map; each ring keeps its own camera and its valid
; bands / columns (SB_*).
RING_R          equ     256
RING_BANDS      equ     RING_R/8
RING_LINES      equ     RING_R+200
RING_COPY_MAX   equ     200/8
RING0           equ     $90000          ; rings / clean_bg live above the 64 KB LVL_BUF
VIEW_H          equ     184             ; playfield lines; the HUD split below
MAX_COLS        equ     24              ; valid columns kept per ring
PHYSTOP         equ     $42e
SB_RING         equ     0               ; long
SB_CX           equ     4               ; camera this ring was drawn with
SB_CY           equ     6
SB_TOP          equ     8               ; valid bands [top, bot)
SB_BOT          equ     10
SB_LO           equ     12              ; valid columns [lo, hi)
SB_HI           equ     14
SB_DMGY         equ     16              ; first world line the HUD strip overwrote
SB_PCX          equ     18              ; camera of the panel now in the ring (-1: none)
SB_PCY          equ     20
SB_SIZE         equ     22

; a5 = the state of the ring drawn into now ($4e26: $70000 -> 0, $78000 -> 1).
cur_sb: lea     sbuf,a5
        btst    #7,ORIG+$4e28
        beq.s   .0
        lea     SB_SIZE(a5),a5
.0:     rts

other_sb:
        lea     sbuf,a5
        btst    #7,ORIG+$4e28
        bne.s   .0
        lea     SB_SIZE(a5),a5
.0:     rts

; a0 = window base of ring a5 for camera d0, d1 (d2 used).
win_base:
        move.w  d1,d2
        andi.w  #RING_R-1,d2
        add.w   d2,d2
        add.w   d2,d2
        lea     ls_tab,a0
        move.l  (a0,d2.w),d2
        movea.l SB_RING(a5),a0
        adda.l  d2,a0
        move.w  d0,d2
        lsr.w   #4,d2
        lsl.w   #3,d2
        adda.w  d2,a0
        rts

; Draws go to ring a5 with its camera: window base, clip bounds (the clip
; subtracts xmin/ymin, static patch at $4db6). xmin is whole groups (the clip
; keeps x & 15); the fine scroll hides the left pixels.
set_active:
        movem.l d0-d2/a0,-(sp)
        move.l  sbuf+2*SB_SIZE+SB_RING,d0
        sub.l   SB_RING(a5),d0
        move.l  d0,clean_delta
        move.w  SB_CX(a5),d0
        move.w  SB_CY(a5),d1
        bsr.s   win_base
        move.l  a0,act_base
        addi.w  #$3ff,d1
        move.w  d1,ORIG+$4dd2
        addi.w  #VIEW_H,d1
        move.w  d1,ORIG+$4dd4
        andi.w  #$fff0,d0
        addi.w  #$400,d0
        move.w  d0,ORIG+$4dd6
        addi.w  #272,d0
        move.w  d0,ORIG+$4dd8
        movem.l (sp)+,d0-d2/a0
        rts

; Camera: keep the mouse inside a dead zone, clamp to the level.
update_camera:
        movem.l d0-d2,-(sp)
        move.w  OBJS+$1fc6,d0           ; mouse x (+ origin)
        tst.b   two_player
        beq.s   .cam_x1
        tst.b   p1_dead
        beq.s   .cx_p1ok
        tst.b   p2_dead
        bne.s   .cam_x1
        move.w  p2_state,d0
        bra.s   .cam_x1
.cx_p1ok:
        tst.b   p2_dead
        bne.s   .cam_x1
        add.w   p2_state,d0
        lsr.w   #1,d0
.cam_x1:
        subi.w  #$400-16,d0             ; ~ its middle
        move.w  d0,d1
        sub.w   cam_x,d1
        cmpi.w  #96,d1
        bge.s   .xr
        subi.w  #96,d0
        move.w  d0,cam_x
        bra.s   .xc
.xr:    cmpi.w  #160,d1
        ble.s   .xc
        subi.w  #160,d0
        move.w  d0,cam_x
.xc:    move.w  lvl_w,d2                ; 0 .. W*16 - 256
        lsl.w   #4,d2
        subi.w  #256,d2
        bpl.s   .xm
        moveq   #0,d2
.xm:    move.w  cam_x,d0
        bpl.s   .x0
        moveq   #0,d0
.x0:    cmp.w   d2,d0
        ble.s   .x1
        move.w  d2,d0
.x1:    move.w  d0,cam_x
        move.w  OBJS+$1fc8,d0
        tst.b   two_player
        beq.s   .cam_y1
        tst.b   p1_dead
        beq.s   .cy_p1ok
        tst.b   p2_dead
        bne.s   .cam_y1
        move.w  p2_state+2,d0
        bra.s   .cam_y1
.cy_p1ok:
        tst.b   p2_dead
        bne.s   .cam_y1
        add.w   p2_state+2,d0
        lsr.w   #1,d0
.cam_y1:
        subi.w  #$3ff-12,d0
        move.w  d0,d1
        sub.w   cam_y,d1
        cmpi.w  #64,d1
        bge.s   .yr
        subi.w  #64,d0
        move.w  d0,cam_y
        bra.s   .yc
.yr:    cmpi.w  #120,d1
        ble.s   .yc
        subi.w  #120,d0
        move.w  d0,cam_y
.yc:    move.w  lvl_h,d2                ; 0 .. H*16 - VIEW_H
        lsl.w   #4,d2
        subi.w  #VIEW_H,d2
        bpl.s   .ym
        moveq   #0,d2
.ym:    move.w  cam_y,d0
        bpl.s   .y0
        moveq   #0,d0
.y0:    cmp.w   d2,d0
        ble.s   .y1
        move.w  d2,d0
.y1:    move.w  d0,cam_y
        movem.l (sp)+,d0-d2
        rts

; Game frame, after the restores and the tile replay: move the camera, bring
; this screen's ring up to it, draw with it.
scroll_frame:
        movem.l d0-d7/a0-a6,-(sp)
        bsr     update_camera
        tst.b   has_clean_ring
        beq.s   .cur
        lea     sbuf+2*SB_SIZE,a5
        bsr     update_ring
.cur:   bsr     cur_sb
        move.w  SB_PCX(a5),d0           ; the panel moves: put back the background
        bmi.s   .ring                   ;  it covered in column c + 16
        move.w  SB_PCY(a5),d1
        cmp.w   cam_y,d1
        bne.s   .fix
        move.w  cam_x,d2
        cmp.w   d0,d2
        bls.s   .no_col                 ; cam_x <= SB_PCX (same y): panel covers >= same pixels
.fix:   bsr     repair_col
.no_col:
        tst.b   has_clean_ring
        beq.s   .ring
        bsr.s   repair_hud
.ring:  bsr     update_ring
        bsr     set_active
        movem.l (sp)+,d0-d7/a0-a6
        rts

; The HUD strip overwrote lines [SB_PCY + VIEW_H, SB_PCY + 200) of cur_sb.
; On downward moves of 1..16 px without ring wrap, repair the d7 newly exposed
; lines directly from clean_ring; otherwise cut SB_BOT so update_ring refills.
repair_hud:
        movem.l d0-d7/a0-a6,-(sp)
        move.w  SB_PCY(a5),d1
        move.w  cam_y,d7
        sub.w   d1,d7
        beq     .out
        ble.s   .cut
        cmpi.w  #16,d7
        bgt.s   .cut
        move.w  cam_y,d0
        andi.w  #RING_R-1,d0
        move.w  d1,d2
        andi.w  #RING_R-1,d2
        cmp.w   d2,d0
        bcs.s   .cut
        move.w  cam_x,d0
        bsr     win_base
        lea     ls_tab,a1
        adda.l  VIEW_H*4(a1),a0
        movea.l a0,a3
        suba.l  SB_RING(a5),a3
        adda.l  sbuf+2*SB_SIZE+SB_RING,a3
        movea.l a0,a5
        movea.l a3,a4
        bsr     blt_full_masks
        move.w  ls,d3
        subi.w  #134,d3
        moveq   #2,d2
        moveq   #2,d4
        move.w  d3,d5
        moveq   #68,d6
        move.w  #$0203,d0
        bsr     bltop
        move.w  d1,d2
        andi.w  #RING_R-1,d2
        addi.w  #VIEW_H,d2
        cmpi.w  #200,d2
        bcc.s   .out
        adda.l  ring_copy,a5
        movea.l a4,a3
        move.w  #$0203,d0
        bsr     bltop
        bra.s   .out
.cut:   move.w  d1,d0
        addi.w  #VIEW_H,d0
        lsr.w   #3,d0
        cmp.w   SB_BOT(a5),d0
        bcc.s   .out
        cmp.w   SB_TOP(a5),d0
        bcc.s   .bot
        move.w  SB_TOP(a5),d0
.bot:   move.w  d0,SB_BOT(a5)
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts

; The panel blitted for camera d0, d1 covered column (d0 >> 4) + 16 from
; pixel d0 & 15 on, in the window lines: redraw that column there (clear,
; then each tile clipped to the window) if it is a valid column.
repair_col:
        movem.l d0-d7/a0-a6,-(sp)
        move.w  d0,d5
        lsr.w   #4,d5
        addi.w  #16,d5                  ; column
        cmp.w   SB_LO(a5),d5
        bcs     .out
        move.w  cam_x,d2                ; valid after this frame's update: < c + 17
        lsr.w   #4,d2
        addi.w  #17,d2
        cmp.w   d2,d5
        bcc     .out
        move.w  d1,d6                   ; d6 window top (world line)
        bsr     win_base
        lea     128(a0),a2              ; group 16 of the window
        tst.b   has_clean_ring
        beq.s   .clr
        movea.l a2,a3                   ; clean_ring -> cur_sb in one blit
        suba.l  SB_RING(a5),a3
        adda.l  sbuf+2*SB_SIZE+SB_RING,a3
        movea.l a2,a5
        bsr     blt_full_masks
        move.w  ls,d5
        subq.w  #6,d5
        moveq   #2,d2
        move.w  d5,d3
        moveq   #2,d4
        moveq   #4,d6
        move.w  #VIEW_H,d7
        move.w  #$0203,d0
        bsr     bltop
        bra     .out
.clr:   movea.l a2,a0
        bsr     blt_full_masks
        movea.l a0,a5
        movea.l a0,a3
        moveq   #2,d2
        moveq   #2,d3
        moveq   #2,d4
        move.w  ls,d5
        subq.w  #6,d5
        moveq   #4,d6
        move.w  #VIEW_H,d7
        move.w  #$0000,d0
        bsr     bltop
        movem.l (sp),d0-d7/a0-a6        ; again: d0 d1 camera, a5 ring
        bsr     win_base
        lea     128(a0),a2
        move.w  d0,d5
        lsr.w   #4,d5
        addi.w  #16,d5
        cmp.w   lvl_w,d5
        bcc     .out
        move.w  d1,d6
        move.w  d1,d7                   ; rows (top - 39) / 16 .. (top + VIEW_H) / 16
        subi.w  #39,d7
        bpl.s   .r0
        moveq   #0,d7
.r0:    lsr.w   #4,d7
.row:   move.w  d7,d0
        lsl.w   #4,d0
        move.w  d6,d1
        addi.w  #VIEW_H,d1
        cmp.w   d1,d0
        bge     .out
        cmp.w   lvl_h,d7
        bcc     .out
        move.w  d7,d0
        lsl.w   #6,d0
        add.w   d5,d0
        lea     coll_map,a0
        move.b  (a0,d0.w),d0
        bsr     cell_tile
        beq.s   .next
        move.w  d7,d2                   ; tile top
        lsl.w   #4,d2
        add.w   d1,d2
        move.w  d2,d0                   ; lines [max(top, d6), min(top + 16, d6 + VIEW_H))
        cmp.w   d6,d0
        bge.s   .f
        move.w  d6,d0
.f:     move.w  d2,d3
        addi.w  #16,d3
        move.w  d6,d4
        addi.w  #VIEW_H,d4
        cmp.w   d4,d3
        ble.s   .t
        move.w  d4,d3
.t:     sub.w   d0,d3
        ble.s   .next
        move.w  d0,d4
        sub.w   d2,d4                   ; first tile line
        lsl.w   #3,d4
        lea     (a1,d4.w),a3
        sub.w   d6,d0                   ; window line
        mulu    ls,d0
        lea     (a2,d0.l),a5
        movem.l d5-d7/a2,-(sp)
        move.w  d3,d7
        moveq   #2,d2
        moveq   #2,d3
        moveq   #2,d4
        move.w  ls,d5
        subq.w  #6,d5
        moveq   #4,d6
        move.w  #$0206,d0
        bsr     bltop
        movem.l (sp)+,d5-d7/a2
.next:  addq.w  #1,d7
        bra     .row
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts

; New level: camera on the mouse, rings drawn for it.
scroll_level_init:
        movem.l d0-d7/a0-a6,-(sp)
        move.w  OBJS+$1fc6,d0
        subi.w  #$400+128-16,d0
        move.w  d0,cam_x
        move.w  OBJS+$1fc8,d0
        subi.w  #$3ff+VIEW_H/2-12,d0
        move.w  d0,cam_y
        bsr     update_camera           ; (clamps)
        lea     sbuf,a5
        move.l  #RING0,d0
        move.l  d0,SB_RING(a5)
        add.l   ring_slot,d0
        move.l  d0,SB_SIZE+SB_RING(a5)
        add.l   ring_slot,d0
        move.l  d0,2*SB_SIZE+SB_RING(a5)
        tst.b   has_clean_ring
        beq.s   .no_clean
        lea     sbuf+2*SB_SIZE,a5
        bsr.s   .init_sb
        bsr     update_ring
        movea.l a5,a1
        lea     sbuf,a5
        bsr.s   .copy_ring
        lea     sbuf+SB_SIZE,a5
        bsr.s   .copy_ring
        bra.s   .done
.no_clean:
        lea     sbuf,a5
        moveq   #1,d7
.ring:  bsr.s   .init_sb
        bsr     update_ring
        lea     SB_SIZE(a5),a5
        dbra    d7,.ring
.done:  bsr     cur_sb
        bsr     set_active
        movem.l (sp)+,d0-d7/a0-a6
        rts
.init_sb:
        clr.l   SB_TOP(a5)              ; nothing valid
        clr.l   SB_LO(a5)
        move.w  #-1,SB_CX(a5)
        move.w  #-1,SB_PCX(a5)
        move.w  #$7fff,SB_DMGY(a5)
        rts
.copy_ring:
        move.l  4(a1),4(a5)
        move.l  8(a1),8(a5)
        move.l  12(a1),12(a5)
        move.w  #-1,SB_PCX(a5)
        move.w  #$7fff,SB_DMGY(a5)
        movem.l a1/a5,-(sp)
        movea.l SB_RING(a1),a3
        movea.l SB_RING(a5),a5
        bsr     blt_full_masks
        moveq   #2,d2
        moveq   #2,d3
        moveq   #2,d4
        moveq   #2,d5
        move.w  ls,d6
        lsr.w   #1,d6
        move.w  #RING_LINES,d7
        move.w  #$0203,d0
        bsr     bltop
        movem.l (sp)+,a1/a5
        rts

; Bring ring a5 up to (cam_x, cam_y): bands, columns, the column under the
; panel's left edge; it is then drawn with that camera.
update_ring:
        movem.l d0-d7/a0-a4,-(sp)
        move.w  cam_y,d6
        lsr.w   #3,d6                   ; d6 first band needed
        move.w  cam_y,d7
        addi.w  #VIEW_H-1,d7
        lsr.w   #3,d7                   ; d7 last band needed
        move.w  cam_x,d5
        lsr.w   #4,d5                   ; d5 first column
        move.w  SB_TOP(a5),d0           ; nothing usable: start again
        cmp.w   SB_BOT(a5),d0
        bcc.s   .reset
        cmp.w   SB_BOT(a5),d6
        bcc.s   .reset
        cmp.w   d0,d7
        bcs.s   .reset
        move.w  SB_LO(a5),d0
        cmp.w   SB_HI(a5),d0
        bcc.s   .reset
        bra.s   .cols
.reset: move.w  d6,SB_TOP(a5)
        move.w  d6,SB_BOT(a5)
        move.w  d5,SB_LO(a5)
        move.w  d5,d0
        addi.w  #17,d0
        move.w  d0,SB_HI(a5)
        bra     .bands
.cols:  move.w  d5,d0                   ; columns: [c, c + 17)
        addi.w  #17,d0
        cmpa.l  #sbuf+2*SB_SIZE,a5
        beq.s   .lo                     ; clean_ring has no panel: keep right columns
        cmp.w   SB_HI(a5),d0            ; under the panel: not valid any more
        bcc.s   .lo
        move.w  d0,SB_HI(a5)
.lo:    cmp.w   SB_LO(a5),d5
        bcc.s   .hi
        subq.w  #1,SB_LO(a5)
        move.w  SB_LO(a5),d4
        bsr     fill_col
        bra.s   .lo
.hi:    move.w  SB_HI(a5),d4
        cmp.w   d0,d4
        bcc.s   .trim
        bsr     fill_col
        addq.w  #1,SB_HI(a5)
        bra.s   .hi
.trim:  tst.b   has_clean_ring
        beq.s   .tmax
        cmpa.l  #sbuf+2*SB_SIZE,a5
        beq.s   .tmax
        cmp.w   SB_LO(a5),d5            ; cur_sb: keep strictly [d5, d5 + 17)
        bls.s   .bands
        move.w  d5,SB_LO(a5)
        bra.s   .bands
.tmax:  move.w  SB_HI(a5),d0
        sub.w   SB_LO(a5),d0
        cmpi.w  #MAX_COLS,d0
        bls.s   .bands
        cmp.w   SB_LO(a5),d5
        beq.s   .tleft
        move.w  SB_HI(a5),d0
        subi.w  #MAX_COLS,d0
        move.w  d0,SB_LO(a5)
        bra.s   .bands
.tleft: move.w  SB_LO(a5),d0
        addi.w  #MAX_COLS,d0
        move.w  d0,SB_HI(a5)
.bands: cmp.w   SB_TOP(a5),d6           ; bands
        bcc.s   .down
        subq.w  #1,SB_TOP(a5)
        move.w  SB_TOP(a5),d4
        bsr     fill_band
        bra.s   .bands
.down:  move.w  SB_BOT(a5),d4
        cmp.w   d7,d4
        bhi.s   .btrim
        bsr     fill_band
        addq.w  #1,SB_BOT(a5)
        bra.s   .down
.btrim: move.w  SB_BOT(a5),d0           ; at most R lines: drop the far side
        sub.w   SB_TOP(a5),d0
        cmpi.w  #RING_BANDS,d0
        bls.s   .edge
        move.w  d6,d0
        sub.w   SB_TOP(a5),d0
        move.w  SB_BOT(a5),d1
        subq.w  #1,d1
        sub.w   d7,d1
        cmp.w   d1,d0
        blt.s   .dbot
        addq.w  #1,SB_TOP(a5)
        bra.s   .btrim
.dbot:  subq.w  #1,SB_BOT(a5)
        bra.s   .btrim
.edge:  move.w  cam_y,d0                ; lines the HUD strip covered now in view:
        addi.w  #VIEW_H-1,d0            ;  redraw that band
        cmp.w   SB_DMGY(a5),d0
        blt.s   .done
        move.w  SB_DMGY(a5),d4
        lsr.w   #3,d4
        move.w  #$7fff,SB_DMGY(a5)
        cmp.w   SB_TOP(a5),d4
        bcs.s   .done
        cmp.w   SB_BOT(a5),d4
        bcc.s   .done
        bsr     fill_band
.done:  move.w  cam_x,SB_CX(a5)
        move.w  cam_y,SB_CY(a5)
        movem.l (sp)+,d0-d7/a0-a4
        rts

; a0 = ring a5, first line of band d3 (first copy), column 0.
band_addr:
        move.l  d3,-(sp)
        andi.w  #RING_BANDS-1,d3
        lsl.w   #5,d3
        lea     ls_tab,a0
        move.l  (a0,d3.w),d3
        movea.l SB_RING(a5),a0
        adda.l  d3,a0
        move.l  (sp)+,d3
        rts

; Band d4 (8 lines), all valid columns: clear, the tiles, the border line.
; With clean_ring, non-clean rings just copy the band from clean_ring.
fill_band:
        movem.l d0-d7/a0-a6,-(sp)
        move.w  d4,d3
        bsr.s   band_addr
        move.w  SB_LO(a5),d0
        move.w  SB_HI(a5),d6
        sub.w   d0,d6
        ble.s   .out
        lsl.w   #3,d0
        adda.w  d0,a0
        lsl.w   #2,d6                   ; words per line
        moveq   #8,d7
        tst.b   has_clean_ring
        beq.s   .draw
        cmpa.l  #sbuf+2*SB_SIZE,a5
        beq.s   .draw
        movea.l a0,a3
        suba.l  SB_RING(a5),a3
        adda.l  sbuf+2*SB_SIZE+SB_RING,a3
        bsr     blt_copy_both
        bra.s   .out
.draw:  bsr     blt_clear_both
        move.w  SB_LO(a5),d4            ; d3 band, d4 column
.col:   bsr     band_col_tiles
        addq.w  #1,d4
        cmp.w   SB_HI(a5),d4
        bcs.s   .col
        tst.w   SB_LO(a5)
        bne.s   .out
        move.w  d3,d4
        bsr     band_border
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts

; Column d4 for every valid band.
fill_col:
        movem.l d3,-(sp)
        move.w  SB_TOP(a5),d3
.band:  cmp.w   SB_BOT(a5),d3
        bcc.s   .out
        bsr.s   band_col_fill
        addq.w  #1,d3
        bra.s   .band
.out:   movem.l (sp)+,d3
        rts

; Band d3, column d4: clear the group, tiles, border (or copy from clean_ring).
band_col_fill:
        movem.l d0-d7/a0-a6,-(sp)
        bsr     band_addr
        move.w  d4,d0
        lsl.w   #3,d0
        adda.w  d0,a0
        moveq   #4,d6
        moveq   #8,d7
        tst.b   has_clean_ring
        beq.s   .draw
        cmpa.l  #sbuf+2*SB_SIZE,a5
        beq.s   .draw
        movea.l a0,a3
        suba.l  SB_RING(a5),a3
        adda.l  sbuf+2*SB_SIZE+SB_RING,a3
        bsr     blt_copy_both
        bra.s   .out
.draw:  bsr     blt_clear_both
        move.w  d4,d5                   ; band_tiles: d4 band, d5 column
        move.w  d3,d4
        bsr     band_tiles
        tst.w   d5
        bne.s   .out
        bsr     band_border
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts

; fill_band's step: d3 band, d4 column.
band_col_tiles:
        movem.l d0-d7/a0-a6,-(sp)
        move.w  d4,d5
        move.w  d3,d4
        bsr.s   band_tiles
        movem.l (sp)+,d0-d7/a0-a6
        rts

; Tiles of column d5 that reach band d4: rows d4/2 - 2 .. d4/2 (an 8 px low
; tile plus a crumbling one's drop reach 39 px below its row).
band_tiles:
        movem.l d0-d7/a0-a6,-(sp)
        cmp.w   lvl_w,d5
        bcc.s   .out
        move.w  d4,d7
        lsr.w   #1,d7
        subq.w  #2,d7                   ; d7 row
        moveq   #2,d6
.row:   tst.w   d7
        bmi.s   .next
        cmp.w   lvl_h,d7
        bcc.s   .next
        move.w  d7,d0
        lsl.w   #6,d0
        add.w   d5,d0
        lea     coll_map,a0
        move.b  (a0,d0.w),d0
        bsr     cell_tile               ; a1 tile, d1 top offset; Z: none
        beq.s   .next
        move.w  d7,d2                   ; top = 16 * row + offset
        lsl.w   #4,d2
        add.w   d1,d2
        bsr     tile_part
.next:  addq.w  #1,d7
        dbra    d6,.row
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts

; Map byte d0 -> a1 tile graphic, d1 its offset below the row (0/8 + drop);
; Z set for an empty cell.
cell_tile:
        movem.l d0/d2,-(sp)
        andi.w  #$ff,d0
        beq.s   .none
        moveq   #0,d1
        btst    #5,d0
        bne.s   .al
        moveq   #8,d1
.al:    move.w  d0,d2
        andi.w  #$c0,d2
        cmpi.w  #$80,d2                 ; crumbling: slot 9, dropped 15 - count
        bne.s   .nc
        moveq   #$f,d2
        and.w   d0,d2
        eori.w  #$f,d2
        add.w   d2,d1
        moveq   #9,d0
        bra.s   .slot
.nc:    move.w  d0,d2
        andi.w  #$df,d2
        cmpi.w  #$cf,d2                 ; cheese
        bne.s   .ns
        moveq   #15,d0
        bra.s   .slot
.ns:    cmpi.w  #$c6,d2                 ; spring
        bne.s   .ne
        moveq   #7,d0
        bra.s   .slot
.ne:    cmpi.w  #$c7,d2                 ; the opened exit
        bne.s   .plain
        moveq   #1,d0
        bra.s   .slot
.plain: andi.w  #$1f,d0
.slot:  lea     ORIG+$1f82,a1           ; slot -> tile
        moveq   #0,d2
        move.b  (a1,d0.w),d2
        lsl.w   #7,d2
        movea.l ORIG+$2674,a1
        adda.l  d2,a1
        movem.l (sp)+,d0/d2
        andi.b  #$fb,ccr                ; Z clear
        rts
.none:  movem.l (sp)+,d0/d2
        ori.b   #4,ccr
        rts

; EOR the part of tile a1 (16 x 16, top at world y d2) inside band d4 into
; column d5 of ring a5, both copies.
tile_part:
        movem.l d0-d7/a0-a6,-(sp)
        move.w  d4,d0
        lsl.w   #3,d0                   ; band top
        move.w  d2,d1                   ; from max(top, band)
        cmp.w   d0,d1
        bge.s   .f
        move.w  d0,d1
.f:     move.w  d2,d3                   ; to min(top + 16, band + 8)
        addi.w  #16,d3
        move.w  d0,d7
        addq.w  #8,d7
        cmp.w   d7,d3
        ble.s   .t
        move.w  d7,d3
.t:     sub.w   d1,d3                   ; lines
        ble.s   .out
        move.w  d1,d6
        sub.w   d2,d6                   ; first tile line
        lsl.w   #3,d6
        lea     (a1,d6.w),a3
        sub.w   d0,d1                   ; line within the band
        move.w  d3,d7
        move.w  d4,d3
        bsr     band_addr
        mulu    ls,d1
        adda.l  d1,a0
        move.w  d5,d0
        lsl.w   #3,d0
        adda.w  d0,a0
        bsr     blt_full_masks
        moveq   #2,d2
        moveq   #2,d3
        moveq   #2,d4
        move.w  ls,d5
        subq.w  #6,d5
        moveq   #4,d6
        move.w  #$0206,d0               ; EOR
        movea.l a0,a5
        movea.l a3,a4
        bsr     bltop
        move.w  d4,d0
        andi.w  #RING_BANDS-1,d0
        cmpi.w  #RING_COPY_MAX,d0
        bcc.s   .out
        adda.l  ring_copy,a5
        movea.l a4,a3
        move.w  #$0206,d0
        bsr     bltop
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts

; The left border line (colour 12 in pixel column 0) on band d4, both copies.
band_border:
        movem.l d0-d7/a0-a6,-(sp)
        move.w  d4,d3
        bsr     band_addr
        movea.l a0,a5
        moveq   #8,d7
        bsr.s   .two
        move.w  d4,d0
        andi.w  #RING_BANDS-1,d0
        cmpi.w  #RING_COPY_MAX,d0
        bcc.s   .out
        adda.l  ring_copy,a5
        bsr.s   .two
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts
.two:   move.l  a5,-(sp)
        move.w  #$8000,d0
        move.w  d0,BLT_ENDMASK1.w
        move.w  d0,BLT_ENDMASK2.w
        move.w  d0,BLT_ENDMASK3.w
        clr.b   BLT_SKEW.w
        movea.l a5,a3
        moveq   #2,d2
        moveq   #2,d3
        moveq   #2,d4
        move.w  ls,d5
        subq.w  #2,d5
        moveq   #2,d6
        move.w  #$0000,d0               ; planes 0/1: bit 15 = 0
        bsr     bltop
        addq.l  #4,a5
        move.w  #$000f,d0               ; planes 2/3: bit 15 = 1
        bsr     bltop
        move.l  (sp)+,a5
        rts

; Clear d6 words x d7 lines at a0 (stride ls, band d3), both copies.
blt_clear_both:
        movem.l d0-d7/a3-a6,-(sp)
        bsr     blt_full_masks
        movea.l a0,a5
        movea.l a0,a3
        moveq   #2,d2
        move.w  d3,d1
        moveq   #2,d3
        moveq   #2,d4
        move.w  ls,d5
        move.w  d6,d0
        subq.w  #1,d0
        add.w   d0,d0
        sub.w   d0,d5
        move.w  #$0000,d0
        bsr     bltop
        andi.w  #RING_BANDS-1,d1
        cmpi.w  #RING_COPY_MAX,d1
        bcc.s   .out
        adda.l  ring_copy,a5
        move.w  #$0000,d0
        bsr     bltop
.out:   movem.l (sp)+,d0-d7/a3-a6
        rts

; Copy d6 words x d7 lines from a3 to a0 (stride ls, band d3), both copies.
blt_copy_both:
        movem.l d0-d7/a3-a6,-(sp)
        bsr.s   blt_full_masks
        move.w  d3,d1
        moveq   #2,d2
        move.w  ls,d3
        move.w  d6,d0
        subq.w  #1,d0
        add.w   d0,d0
        sub.w   d0,d3
        moveq   #2,d4
        move.w  d3,d5
        movea.l a0,a5
        movea.l a3,a4
        move.w  #$0203,d0
        bsr     bltop
        andi.w  #RING_BANDS-1,d1
        cmpi.w  #RING_COPY_MAX,d1
        bcc.s   .out
        adda.l  ring_copy,a5
        movea.l a4,a3
        move.w  #$0203,d0
        bsr     bltop
.out:   movem.l (sp)+,d0-d7/a3-a6
        rts

blt_full_masks:
        move.l  d0,-(sp)
        moveq   #-1,d0
        move.w  d0,BLT_ENDMASK1.w
        move.w  d0,BLT_ENDMASK2.w
        move.w  d0,BLT_ENDMASK3.w
        clr.b   BLT_SKEW.w
        move.l  (sp)+,d0
        rts

; A tile changed (crumbling, cheese, exit): the $3ab6 arguments d0 x, d1 y,
; a1 graphic (16 x 16). EOR it into the valid bands of this screen's ring.
world_tile:
        movem.l d0-d7/a0-a6,-(sp)
        bsr     cur_sb
        bra.s   world_tile_go
world_tile_sb:
        movem.l d0-d7/a0-a6,-(sp)
world_tile_go:
        move.w  d0,d5
        lsr.w   #4,d5                   ; column
        cmp.w   SB_LO(a5),d5
        bcs.s   .out
        move.w  SB_CX(a5),d0            ; valid columns, or the one under the panel
        lsr.w   #4,d0
        addi.w  #16,d0
        cmp.w   d0,d5
        beq.s   .ok
        cmp.w   SB_HI(a5),d5
        bcc.s   .out
.ok:    move.w  d1,d2                   ; top
        move.w  d1,d4
        lsr.w   #3,d4                   ; bands top/8 .. (top+15)/8
        moveq   #2,d6
.band:  cmp.w   SB_TOP(a5),d4
        bcs.s   .next
        cmp.w   SB_BOT(a5),d4
        bcc.s   .next
        bsr     tile_part
        tst.w   d5
        bne.s   .next
        bsr     band_border
.next:  addq.w  #1,d4
        dbra    d6,.band
.out:   movem.l (sp)+,d0-d7/a0-a6
        rts

; The panel (x 256-319, lines 0-183 of the original screen d0) into ring a5's
; window, shifted right by the fine scroll; the end masks keep the playfield.
panel_blit:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l d0,a4
        lea     128(a4),a4              ; group 16
        move.w  SB_CX(a5),d0
        move.w  SB_CY(a5),d1
        bsr     win_base
        lea     128(a0),a6
        moveq   #$f,d1
        and.w   SB_CX(a5),d1            ; fine
        moveq   #-1,d0
        lsr.w   d1,d0
        move.w  d0,BLT_ENDMASK1.w
        move.w  #-1,BLT_ENDMASK2.w
        move.w  #-1,BLT_ENDMASK3.w
        move.b  d1,BLT_SKEW.w
        moveq   #4,d6                   ; words per line, line increments
        move.w  #160-24,d3
        move.w  ls,d5
        subi.w  #24,d5
        tst.w   d1
        beq.s   .n
        moveq   #5,d6
        subq.w  #8,d3
        subq.w  #8,d5
.n:     moveq   #8,d2
        moveq   #8,d4
        move.w  #VIEW_H,d7
        move.w  #$0203,d0
        moveq   #3,d1
.plane: movea.l a4,a3
        move.l  a6,-(sp)
        movea.l a6,a5
        bsr     bltop
        movea.l (sp)+,a6
        addq.l  #2,a4
        addq.l  #2,a6
        dbra    d1,.plane
        movem.l (sp)+,d0-d7/a0-a6
        rts

; [27] $1bc8: move.b $4e28,$ff8203 / move.b $4e27,$ff8201 -- show $4e26.
; Scrolling: the panel into its window, the window's base; hscroll, line
; offset and the HUD split at the VBL. Then draws go to the other ring.
hook_flip:
        tst.b   scroll
        bne.s   .s
        move.w  sr,-(sp)
        ori.w   #$0700,sr
        move.b  ORIG+$4e28,$ffff8203.w
        move.b  ORIG+$4e27,$ffff8201.w
        sf      pend_on
        move.w  (sp)+,sr
        rts
.s:     movem.l d0-d3/a0/a5,-(sp)
        bsr     cur_sb
        lea     phit,a0                 ; panel and HUD strip again? the camera moved,
        btst    #7,ORIG+$4e28           ;  a sprite reached the panel, or the
        beq.s   .b0                     ;  original screen's HUD changed
        addq.l  #1,a0
.b0:    move.w  SB_CX(a5),d0
        cmp.w   SB_PCX(a5),d0
        bne.s   .both
        move.w  SB_CY(a5),d0
        cmp.w   SB_PCY(a5),d0
        bne.s   .both
        move.b  (a0),d0                 ; phit | pdirty -> panel only
        or.b    4(a0),d0
        beq.s   .chk_hud
        sf      (a0)
        sf      4(a0)
        move.l  ORIG+$4e26,d0
        bsr     panel_blit
.chk_hud:
        tst.b   2(a0)                   ; hdirty -> HUD strip only
        beq.s   .shown
        sf      2(a0)
        move.l  ORIG+$4e26,d0
        bsr     hud_blit
        bra.s   .shown
.both:  sf      (a0)
        sf      2(a0)
        sf      4(a0)
        move.w  SB_CX(a5),SB_PCX(a5)
        move.w  SB_CY(a5),SB_PCY(a5)
        move.l  ORIG+$4e26,d0
        bsr     panel_blit
        bsr     hud_blit
.shown:
        move.w  SB_CX(a5),d0
        move.w  SB_CY(a5),d1
        bsr     win_base
        move.l  a0,d0
        move.b  d0,d2
        lsr.l   #8,d0
        move.b  d0,d3
        lsr.l   #8,d0                   ; d0.b = hi, d3.b = mid, d2.b = lo
        moveq   #$f,d1
        and.w   SB_CX(a5),d1            ; d1.w = hscroll
        swap    d1                      ; high word = hscroll
        move.w  ls,d1
        subi.w  #160,d1
        lsr.w   #1,d1
        swap    d1                      ; low word = hscroll, high word = lineoff
        tst.b   d1
        beq.s   .lo
        subi.l  #$40000,d1
.lo:    move.w  sr,-(sp)
        ori.w   #$0700,sr
        move.b  d3,$ffff8203.w
        move.b  d0,$ffff8201.w
        move.b  d2,$ffff820d.w          ; (after $8201/$8203, which clear it)
        move.b  d1,pend_hs
        swap    d1
        move.b  d1,pend_lo
        st      pend_on
        move.w  (sp)+,sr
        bsr     other_sb
        bsr     set_active
        movem.l (sp)+,d0-d3/a0/a5
        rts

; [31] $1b8a: clear both screens ($78000/$70000). On Game Over / non-level-load
; calls, turn off scrolling; if the Shifter was scanning a ring buffer, reset
; it atomically to the cleared $70000 screen and wait 1 VBL before returning.
hook_clear_scr:
        tst.b   in_level_load
        bne.s   .in_ld
        sf      scroll
        sf      has_clean_ring
        sf      pack_custom
        move.l  #$03ff04bd,ORIG+$4dd2
        move.l  #$04000500,ORIG+$4dd6
.in_ld: sf      in_level_load
        sf      menu_drawn
        sf      menu_drawn+1
        sf      cur_drawn
        sf      cur_drawn+1
        move.w  #$1f3f,d0
        movea.l #$78000,a0
        movea.l #$70000,a1
.clr:   clr.l   (a0)+
        clr.l   (a1)+
        dbra    d0,.clr
        move.b  disp_on,d0
        or.b    pend_on,d0
        beq.s   .out
        move.w  sr,-(sp)
        ori.w   #$0700,sr
        clr.b   $ffff8203.w
        move.b  #$07,$ffff8201.w        ; ($8201/$8203 clear $820d on STE)
        sf      pend_on
        move.w  (sp)+,sr
        move.w  d0,-(sp)
        move.w  ORIG+$18c,d0
.wvbl:  cmp.w   ORIG+$18c,d0
        beq.s   .wvbl
        move.w  (sp)+,d0
        moveq   #-1,d0                  ; preserve exact $1b8a post-condition (d0=$ffff)
.out:   rts

; [32] $4d8c: left-clip of a sprite (d7 = x - xmin < 0).
; The original subtracts 15 to skip a partial shifted group, which drops the
; last visible 16 px group of word-aligned sprites (x & 15 == 0, e.g. crushers)
; when xmin = x + 16, freezing them at the left edge. Keep it when x & 15 == 0.
hook_clip_left:
        add.w   d2,d7                   ; d7 = (x + width - 1) - xmin
        move.w  d0,d6
        andi.w  #$f,d6
        beq.s   .aligned
        subi.w  #15,d7
        ble.s   .out
        jmp     ORIG+$4d96
.aligned:
        tst.w   d7
        bmi.s   .out
        jmp     ORIG+$4d96
.out:   jmp     ORIG+$4dc8

; The HUD strip (lines 184-199 of the original screen d0: the score, the
; panel's bottom) into window lines 184-199 of ring a5, shifted by the fine
; scroll. (A Timer B split was tried: HOG-mode blits delay the interrupt and
; the strip lands at random offsets.) The ring lines under it are world lines
; below the view: bands entirely under it are no longer valid; a band only
; partly under it is redrawn when its covered lines come into view (SB_DMGY).
hud_blit:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l d0,a4
        lea     VIEW_H*160(a4),a4
        move.w  SB_CX(a5),d0
        move.w  SB_CY(a5),d1
        bsr     win_base
        move.w  ls,d1
        mulu    #VIEW_H,d1
        lea     (a0,d1.l),a6
        moveq   #$f,d1
        and.w   SB_CX(a5),d1            ; fine
        moveq   #-1,d0
        move.w  d0,BLT_ENDMASK1.w
        move.w  d0,BLT_ENDMASK2.w
        moveq   #20,d6
        tst.w   d1
        beq.s   .em
        moveq   #21,d6
.em:    move.w  d0,BLT_ENDMASK3.w
        move.b  d1,BLT_SKEW.w
        move.w  d6,d0
        subq.w  #1,d0
        lsl.w   #3,d0
        move.w  #160,d3
        sub.w   d0,d3
        move.w  ls,d5
        sub.w   d0,d5
        moveq   #8,d2
        moveq   #8,d4
        moveq   #200-VIEW_H,d7
        move.w  #$0203,d0
        moveq   #3,d1
.plane: movea.l a4,a3
        move.l  a6,-(sp)
        movea.l a6,a5
        bsr     bltop
        movea.l (sp)+,a6
        addq.l  #2,a4
        addq.l  #2,a6
        dbra    d1,.plane
        movem.l (sp)+,d0-d7/a0-a6
        tst.b   has_clean_ring
        bne.s   .hud_ret
        movem.l d0-d1,-(sp)
        move.w  SB_CY(a5),d0
        addi.w  #VIEW_H,d0              ; first covered line
        move.w  d0,SB_DMGY(a5)
        moveq   #7,d1
        and.w   d0,d1
        lsr.w   #3,d0                   ; its band
        tst.w   d1                      ; partly visible: keep it, redraw later
        beq.s   .cut
        addq.w  #1,d0
.cut:   cmp.w   SB_BOT(a5),d0
        bcc.s   .out
        cmp.w   SB_TOP(a5),d0
        bcc.s   .bot
        move.w  SB_TOP(a5),d0
.bot:   move.w  d0,SB_BOT(a5)
.out:   movem.l (sp)+,d0-d1
.hud_ret:
        rts

; [26] $0182: addq.w #1,$18c -- the VBL. Scroll registers for the screen
; just shown (its base was set at the flip and is taken now).
hook_vbl:
        addq.w  #1,ORIG+$18c
        tst.b   pend_on
        beq.s   .off
        move.b  pend_hs,$ffff8265.w
        move.b  pend_lo,$ffff820f.w
        st      disp_on
        bra.s   jag_vbl_poll
.off:   tst.b   disp_on
        beq.s   jag_vbl_poll
        clr.b   $ffff8265.w
        clr.b   $ffff820f.w
        sf      disp_on

; Poll STE Enhanced Joystick Ports (A & B) + Atari Jaguar Joypads (A & B),
; storing joy_ste_a / joy_ste_b and merging into ORIG+$7c5a in 1P mode.
jag_vbl_poll:
        tst.b   jag_ok
        bmi.w   .jret
        beq.w   jag_probe
        movem.l d0-d3/a0,-(sp)
        moveq   #0,d2                   ; d2 = Port A byte
        moveq   #0,d3                   ; d3 = Port B byte
        lea     $ffff9200.w,a0          ; word/long accesses only (byte read faults on STE)
        move.l  (a0),d0                 ; high word=$ff9200, low word=$ff9202 (Group 4)
        move.w  d0,d1
        andi.w  #$0f00,d1               ; Port A directions (bits 8..11, active-low)
        beq.s   .no_pa
        lsr.w   #8,d1
        not.b   d1
        andi.b  #$0f,d1
        or.b    d1,d2
.no_pa: move.w  d0,d1
        andi.w  #$f000,d1               ; Port B directions (bits 12..15, active-low)
        beq.s   .no_pb
        lsr.w   #8,d1
        lsr.w   #4,d1
        not.b   d1
        andi.b  #$0f,d1
        or.b    d1,d3
.no_pb: swap    d0                      ; d0.w = $ff9200: bit 0 = Port A Fire/A, bit 2 = Port B Fire/A
        btst    #0,d0
        bne.s   .fa_b
        bset    #7,d2
.fa_b:  btst    #2,d0
        bne.s   .grp3
        bset    #7,d3
.grp3:  move.w  #$ffdd,2(a0)            ; Group 3: JagPad B (bit 1 Port A, bit 3 Port B)
        nop
        nop
        nop
        nop
        move.w  (a0),d1
        btst    #1,d1
        bne.s   .fb_b
        bset    #7,d2
.fb_b:  btst    #3,d1
        bne.s   .grp2
        bset    #7,d3
.grp2:  move.w  #$ffbb,2(a0)            ; Group 2: JagPad C (bit 1 Port A, bit 3 Port B)
        nop
        nop
        nop
        nop
        move.w  (a0),d1
        btst    #1,d1
        bne.s   .fc_b
        bset    #7,d2
.fc_b:  btst    #3,d1
        bne.s   .re_g4
        bset    #7,d3
.re_g4: move.w  #$ffee,2(a0)            ; leave Group 4 selected for next VBL
        move.b  d2,joy_ste_a
        move.b  d3,joy_ste_b
        tst.b   two_player
        bne.s   .jpop
        or.b    d3,d2                   ; 1P: merge Port A | Port B into ORIG+$7c5a
        move.b  ORIG+$7c5a,d0
        move.b  jag_prev,d1
        not.b   d1
        and.b   d1,d0
        or.b    d2,d0
        move.b  d0,ORIG+$7c5a
        move.b  d2,jag_prev
.jpop:  movem.l (sp)+,d0-d3/a0
.jret:  rts

; One-time bus-error-guarded probe for STE/Falcon enhanced joystick ports
jag_probe:
        movem.l d0-d3/a0-a2,-(sp)
        moveq   #-1,d2
        movea.l $8.w,a1
        movea.l sp,a2
        lea     .berr(pc),a0
        move.l  a0,$8.w
        moveq   #0,d3                   ; stage 0: SCU must fault (absent on ST/STE/Falcon)
        tst.b   $ffff8e01.w
        bra.s   .done                   ; Mega STE / TT answered -> disable
.berr:  movea.l a2,sp
        tst.w   d3
        bne.s   .done                   ; stage 1 faulted -> plain ST/Mega ST -> disable
        moveq   #1,d3
        move.w  #$ffff,$ffff9202.w      ; deselect all groups
        move.w  $ffff9202.w,d0
        move.w  $ffff9200.w,d1
        andi.w  #$ff00,d0               ; idle sanity: all direction lines high
        cmpi.w  #$ff00,d0
        bne.s   .done
        andi.w  #$000f,d1               ; idle sanity: all button lines high
        cmpi.w  #$000f,d1
        bne.s   .done
        moveq   #1,d2
        move.w  #$ffee,$ffff9202.w      ; pre-select Group 4 for next VBL
.done:  move.l  a1,$8.w
        move.b  d2,jag_ok
        movem.l (sp)+,d0-d3/a0-a2
        rts

; [29] $0d64: the fuse burns a pixel into both screens ($4e58 each): on
; scrolling levels the panel needs blitting again.
hook_fuse_px:
        st      pdirty
        st      pdirty+1
        movem.l d0-d2,-(sp)
        bchg    #7,ORIG+$4e28
        jsr     ORIG+$4e58
        bchg    #7,ORIG+$4e28
        movem.l (sp)+,d0-d2
        jmp     ORIG+$4e58

; [28] $1ba4: copy the screen being drawn to the other (life lost, level
; end); scrolling: the ring and its state too.
hook_copy:
        sf      level_live
        sf      catchup
        sf      did_catchup
        move.l  ORIG+$4e26,d0
        movea.l d0,a0
        bchg    #15,d0
        movea.l d0,a1
        move.w  #$1f3f,d0
.copy:  move.l  (a0)+,(a1)+
        dbra    d0,.copy
        tst.b   scroll
        beq.s   .out
        movem.l d0-d7/a0-a6,-(sp)
        bsr     cur_sb
        movea.l a5,a1
        bsr     other_sb
        movea.l SB_RING(a1),a3          ; ring a1 -> ring a5: 2R lines of ls bytes
        move.l  4(a1),4(a5)             ; camera, bands, columns
        move.l  8(a1),8(a5)
        move.l  12(a1),12(a5)
        move.l  16(a1),16(a5)
        move.w  20(a1),20(a5)
        st      hdirty
        st      hdirty+1
        st      pdirty
        st      pdirty+1
        movea.l SB_RING(a5),a5
        bsr     blt_full_masks
        moveq   #2,d2
        moveq   #2,d3
        moveq   #2,d4
        moveq   #2,d5
        move.w  ls,d6
        lsr.w   #1,d6
        move.w  #RING_LINES,d7
        move.w  #$0203,d0
        bsr     bltop
        movem.l (sp)+,d0-d7/a0-a6
.out:   rts

; [24] $4e02: screen address of a draw (d0 x, d1 y) -> a0, d1 = x & 15,
; d0 = byte offset of x. Scrolling, clipped (world) draws: the window.
hook_addr:
        moveq   #0,d3
        move.w  d1,d3
        tst.b   scroll
        beq.s   .flat
        btst    #0,ORIG+$4dde
        beq.s   .flat
        add.w   d3,d3
        add.w   d3,d3
        lea     ls_tab,a0
        movea.l (a0,d3.w),a0
        adda.l  act_base,a0
        move.w  d0,d3                   ; right edge (d2 = width - 1) in the panel's
        add.w   d2,d3                   ;  columns (from pixel 256 of the window)
        cmpi.w  #256,d3
        blt.s   .x
        btst    #7,ORIG+$4e28
        bne.s   .p1
        st      phit
        bra.s   .x
.p1:    st      phit+1
        bra.s   .x
.flat:  mulu    #160,d3
        movea.l d3,a0
        adda.l  ORIG+$4e26,a0
        tst.b   scroll                  ; scrolling: the original screen holds the HUD
        beq.s   .x
        cmpi.w  #VIEW_H,d1              ; y >= 184: bottom HUD strip; y < 184: side panel
        bcc.s   .hd
        btst    #7,ORIG+$4e28
        bne.s   .pd1
        st      pdirty
        bra.s   .x
.pd1:   st      pdirty+1
        bra.s   .x
.hd:    btst    #7,ORIG+$4e28
        bne.s   .d1
        st      hdirty
        bra.s   .x
.d1:    st      hdirty+1
.x:     move.w  d0,d1
        andi.w  #$f,d1
        andi.w  #$fff0,d0
        lsr.w   #1,d0
        adda.w  d0,a0
        rts

; [25] $3b28: ori.w #4,d1 / subi.w #$9c,d1 -- the line skip ($a0 - 4 - bytes).
hook_skip:
        ori.w   #4,d1
        tst.b   scroll
        beq.s   .flat
        btst    #0,ORIG+$4dde
        beq.s   .flat
        sub.w   ls,d1
        addq.w  #4,d1
        rts
.flat:  subi.w  #$9c,d1
        rts

; =============================================================================
; Simultaneous 2-Player Co-op Engine (Hooks 40 & 41)
; =============================================================================

; Build P2 recoloured sprites (frames 0..15: yellow jumper->blue, blue shorts->red)
; and remap deadly col 12/15 eye pixels -> safe col 10/2 on both P1 and P2.
p2_build_sprites:
        movem.l d0-d7/a0-a3,-(sp)
        moveq   #0,d7                   ; frame 0..15
.flp:   move.w  d7,d0
        mulu    #10,d0
        lea     ORIG+$2876,a2
        movea.l 6(a2,d0.w),a0           ; P1 cut frame
        move.w  d7,d0
        mulu    #576,d0
        lea     p2_frames,a1
        adda.l  d0,a1                   ; P2 frame dest
        moveq   #71,d6                  ; 72 groups (3 groups x 24 lines)
.glp:   move.w  0(a0),d0                ; p0
        move.w  2(a0),d1                ; p1
        move.w  4(a0),d2                ; p2
        move.w  6(a0),d3                ; p3
        move.l  d6,-(sp)
        moveq   #0,d4                   ; P1 out p0/p1
        moveq   #0,d5                   ; P1 out p2/p3
        swap    d4                      ; high word = P2 out p0/p1? Use stack!
        clr.l   -(sp)                   ; [sp] = P2 p0.w, 2(sp) = P2 p1.w
        clr.l   -(sp)                   ; [sp] = P2 p2.w, 2(sp) = P2 p3.w
        ; Simpler: accumulate P1 in d4/d5 (each holds 2 words) and P2 in 4 words on stack
        moveq   #15,d6                  ; bit 15..0
.px:    moveq   #0,d4
        btst    d6,d0
        beq.s   .b1
        bset    #0,d4
.b1:    btst    d6,d1
        beq.s   .b2
        bset    #1,d4
.b2:    btst    d6,d2
        beq.s   .b3
        bset    #2,d4
.b3:    btst    d6,d3
        beq.s   .c_ok
        bset    #3,d4
.c_ok:  ; d4 = original colour 0..15; remap P1 deadly eye pixels (12->10, 15->2)
        move.w  d4,d5
        cmpi.w  #12,d5
        bne.s   .p1_15
        moveq   #10,d5
        bra.s   .p1_wr
.p1_15: cmpi.w  #15,d5
        bne.s   .p1_wr
        moveq   #2,d5
.p1_wr: ; Update P1 planes in d0..d3? Wait: d0..d3 still hold source! Write back to a0?
        ; Let's clear/set bit d6 in 0..6(a0) and 0..6(a1) directly? Faster in registers!
        ; Actually, a0/a1 are already in RAM: test bits of d5 and d4 -> set bits in (sp)!
        ; Let's use 8(sp)..14(sp) for P1, 0(sp)..6(sp) for P2.
        ; Even cleaner: let's just do bit-set/clr on (a0) for P1 if d5 != d4!
        cmp.w   d4,d5
        beq.s   .do_p2
        bclr    d6,d0
        btst    #0,d5
        beq.s   .p1a
        bset    d6,d0
.p1a:   bclr    d6,d1
        btst    #1,d5
        beq.s   .p1b
        bset    d6,d1
.p1b:   bclr    d6,d2
        btst    #2,d5
        beq.s   .p1c
        bset    d6,d2
.p1c:   bclr    d6,d3
        btst    #3,d5
        beq.s   .do_p2
        bset    d6,d3
.do_p2: ; Remap P2 colour: 12->10, 15->2, 4/9->1 (blue jumper), 1->6 (red shorts)
        cmpi.w  #12,d4
        bne.s   .p2_15
        moveq   #10,d4
        bra.s   .p2_wr
.p2_15: cmpi.w  #15,d4
        bne.s   .p2_4
        moveq   #2,d4
        bra.s   .p2_wr
.p2_4:  cmpi.w  #4,d4
        beq.s   .p2_bl
        cmpi.w  #9,d4
        bne.s   .p2_1
.p2_bl: moveq   #1,d4
        bra.s   .p2_wr
.p2_1:  cmpi.w  #1,d4
        bne.s   .p2_wr
        moveq   #6,d4
.p2_wr: ; Memory bset is byte-only on 68000: bits 8..15 go to high byte (0/2/4/6(sp)), bits 0..7 to low byte (1/3/5/7(sp))
        move.w  d6,d5
        cmpi.w  #8,d5
        blt.s   .p2_lo
        subq.w  #8,d5
        btst    #0,d4
        beq.s   .qh1
        bset    d5,6(sp)                ; p0 high byte
.qh1:   btst    #1,d4
        beq.s   .qh2
        bset    d5,4(sp)                ; p1 high byte
.qh2:   btst    #2,d4
        beq.s   .qh3
        bset    d5,2(sp)                ; p2 high byte
.qh3:   btst    #3,d4
        beq.s   .qnx
        bset    d5,0(sp)                ; p3 high byte
        bra.s   .qnx
.p2_lo: btst    #0,d4
        beq.s   .q1
        bset    d5,7(sp)                ; p0 low byte
.q1:    btst    #1,d4
        beq.s   .q2
        bset    d5,5(sp)                ; p1 low byte
.q2:    btst    #2,d4
        beq.s   .q3
        bset    d5,3(sp)                ; p2 low byte
.q3:    btst    #3,d4
        beq.s   .qnx
        bset    d5,1(sp)                ; p3 low byte
.qnx:   dbra    d6,.px
        move.w  d0,(a0)+
        move.w  d1,(a0)+
        move.w  d2,(a0)+
        move.w  d3,(a0)+
        move.w  6(sp),(a1)+
        move.w  4(sp),(a1)+
        move.w  2(sp),(a1)+
        move.w  0(sp),(a1)+
        addq.l  #8,sp
        move.l  (sp)+,d6
        dbra    d6,.glp
        addq.w  #1,d7
        cmpi.w  #16,d7
        blt.w   .flp
        st      p2_spr_ok
        movem.l (sp)+,d0-d7/a0-a3
        rts

; Save active mouse context -> (a1) (106 bytes)
save_mouse_ctx:
        movem.l d0/a0-a1,-(sp)
        lea     OBJS+$1fc6,a0
        moveq   #15,d0                  ; 64 B slot 0
.s0:    move.l  (a0)+,(a1)+
        dbra    d0,.s0
        move.l  ORIG+$029e,(a1)+        ; 8 B ($029e..$02a5)
        move.l  ORIG+$02a2,(a1)+
        move.w  ORIG+$04e4,(a1)+        ; 2 B ($04e4..$04e5)
        move.l  ORIG+$0670,(a1)+        ; 12 B ($0670..$067b)
        move.l  ORIG+$0674,(a1)+
        move.l  ORIG+$0678,(a1)+
        move.w  ORIG+$079c,(a1)+        ; 6 B ($079c..$07a1; preserve global $079a)
        move.l  ORIG+$079e,(a1)+
        move.l  ORIG+$09a8,(a1)+        ; 4 B ($09a8..$09ab)
        move.l  ORIG+$1da8,(a1)+        ; 8 B ($1da8..$1daf)
        move.l  ORIG+$1dac,(a1)+
        movem.l (sp)+,d0/a0-a1
        rts

; Load (a1) -> active mouse context (106 bytes)
load_mouse_ctx:
        movem.l d0/a0-a1,-(sp)
        lea     OBJS+$1fc6,a0
        moveq   #15,d0
.l0:    move.l  (a1)+,(a0)+
        dbra    d0,.l0
        move.l  (a1)+,ORIG+$029e
        move.l  (a1)+,ORIG+$02a2
        move.w  (a1)+,ORIG+$04e4
        move.l  (a1)+,ORIG+$0670
        move.l  (a1)+,ORIG+$0674
        move.l  (a1)+,ORIG+$0678
        move.w  (a1)+,ORIG+$079c
        move.l  (a1)+,ORIG+$079e
        move.l  (a1)+,ORIG+$09a8
        move.l  (a1)+,ORIG+$1da8
        move.l  (a1)+,ORIG+$1dac
        movem.l (sp)+,d0/a0-a1
        rts

; Swap 64-byte slot 0 (OBJS+$1fc6) <-> p2_state, and $6c000 <-> p2_save if clean==0
swap_p2_slot:
        movem.l d0-d1/a0-a1,-(sp)
        lea     OBJS+$1fc6,a0
        lea     p2_state,a1
        moveq   #15,d0
.sw0:   move.l  (a0),d1
        move.l  (a1),(a0)+
        move.l  d1,(a1)+
        dbra    d0,.sw0
        tst.b   clean
        bne.s   .sw_out
        movea.l #$6c000,a0
        lea     p2_save,a1
        move.w  #255,d0
.sw1:   move.l  (a0),d1
        move.l  (a1),(a0)+
        move.l  d1,(a1)+
        dbra    d0,.sw1
.sw_out:
        movem.l (sp)+,d0-d1/a0-a1
        rts

; Handle death in 2P co-op.
; In: d7 = 0 (P1) or 1 (P2), dying mouse active in slot 0 (OBJS+$1fc6).
handle_2p_death:
        clr.b   ORIG+$079a
        clr.w   ORIG+$4de0
        cmpi.w  #1,ORIG+$03c4
        ble.s   .no_spare
        movem.l d0-d7/a0-a6,-(sp)
        jsr     ORIG+$0380              ; EOR-erase old mouse heads on both screens
        subq.w  #1,ORIG+$03c4
        jsr     ORIG+$0380              ; EOR-draw updated mouse heads on both screens
        moveq   #4,d0
        jsr     ORIG+$62f2              ; death SFX
        movem.l (sp)+,d0-d7/a0-a6
        st      pdirty
        st      pdirty+1
        move.w  #$2f,OBJS+$1fc6+4
        tst.w   d7
        beq.s   .d1_sp
        move.w  #48,p2_dying
        sf      p2_final
        rts
.d1_sp: move.w  #48,p1_dying
        sf      p1_final
        rts
.no_spare:
        tst.w   d7
        beq.s   .chk_p2
        move.b  p1_dead,d0
        or.b    p1_final,d0
        bne.s   .game_over
        bra.s   .final_one
.chk_p2:
        move.b  p2_dead,d0
        or.b    p2_final,d0
        bne.s   .game_over
.final_one:
        movem.l d0-d7/a0-a6,-(sp)
        moveq   #4,d0
        jsr     ORIG+$62f2              ; death SFX
        movem.l (sp)+,d0-d7/a0-a6
        move.w  #$2f,OBJS+$1fc6+4
        tst.w   d7
        beq.s   .f1
        move.w  #48,p2_dying
        st      p2_final
        rts
.f1:    move.w  #48,p1_dying
        st      p1_final
        rts
.game_over:
        tst.w   d7
        beq.s   .go_set
        ; P2 is the final dying mouse: copy slot 0 -> p1_state so $1678 animates at P2's coords
        movem.l d0/a0-a1,-(sp)
        lea     OBJS+$1fc6,a0
        lea     p1_state,a1
        moveq   #15,d0
.cp_go: move.l  (a0)+,(a1)+
        dbra    d0,.cp_go
        movem.l (sp)+,d0/a0-a1
.go_set:
        move.w  #1,ORIG+$03c4           ; $15e2 drops 1 -> 0 (Game Over)
        move.b  #1,ORIG+$079a           ; trigger original $1678 death anim + exit
        rts

; Advance one frame of 2P death animation (48..1 -> respawn or final dead).
; In: d7 = 0 (P1) or 1 (P2), dying mouse loaded in slot 0 (OBJS+$1fc6).
tick_2p_dying:
        tst.w   d7
        beq.s   .td1
        subq.w  #1,p2_dying
        move.w  p2_dying,d0
        bra.s   .td_c
.td1:   subq.w  #1,p1_dying
        move.w  p1_dying,d0
.td_c:  beq.s   .td_done
        cmpi.w  #33,d0
        bcs.s   .td_poof
        move.w  #$2f,d1
        btst    #1,d0
        beq.s   .td_sf
        moveq   #$30,d1
.td_sf: move.w  d1,OBJS+$1fc6+4
        rts
.td_poof:
        cmpi.w  #32,d0
        bne.s   .td_pf
        addq.w  #5,OBJS+$1fc6
.td_pf: moveq   #32,d1
        sub.w   d0,d1
        divu    #6,d1
        andi.w  #$ffff,d1
        cmpi.w  #4,d1
        ble.s   .td_ok
        moveq   #4,d1
.td_ok: addi.w  #$ba,d1
        move.w  d1,OBJS+$1fc6+4
        rts
.td_done:
        tst.w   d7
        beq.s   .dn1
        tst.b   p2_final
        beq.s   .resp2
        st      p2_dead
        move.b  #2,p2_rest
        sf      p2_final
        bra.s   .chk_all_dead
.dn1:   tst.b   p1_final
        beq.s   .resp1
        st      p1_dead
        move.b  #2,p1_rest
        sf      p1_final
.chk_all_dead:
        tst.b   p1_dead
        beq.s   .td_r
        tst.b   p2_dead
        beq.s   .td_r
        move.w  #1,ORIG+$03c4
        move.b  #1,ORIG+$079a
.td_r:  rts
.resp2: move.w  p2_start_x,OBJS+$1fc6+0
        move.w  p2_start_y,OBJS+$1fc6+2
        move.w  #75,p2_invuln
        bra.s   .resp_clr
.resp1: move.w  p1_start_x,OBJS+$1fc6+0
        move.w  p1_start_y,OBJS+$1fc6+2
        move.w  #75,p1_invuln
.resp_clr:
        clr.w   OBJS+$1fc6+4
        move.w  #$306,OBJS+$1fc6+6
        clr.w   ORIG+$029e
        clr.b   ORIG+$02a0
        move.b  #1,ORIG+$02a1           ; keep player controls enabled!
        clr.l   ORIG+$02a2
        clr.w   ORIG+$04e4
        move.w  #3,ORIG+$0670
        clr.w   ORIG+$0672
        clr.l   ORIG+$0674
        clr.w   ORIG+$0678
        move.w  #$ffff,ORIG+$067a
        clr.w   ORIG+$079c
        clr.l   ORIG+$079e
        clr.l   ORIG+$1da8
        clr.l   ORIG+$1dac
        rts

; [40] $153e: 1P/2P mouse physics
hook_2p_physics:
        tst.b   two_player
        bne.w   .go2p
        cmpi.b  #1,p1_port
        bne.s   .p1_stock
        move.b  ORIG+$7c5a,db9_p1_raw
        move.b  ORIG+$7c52,d0
        or.b    d0,ORIG+$7c5a
        jsr     ORIG+$01c6
        jsr     ORIG+$02a6
        jsr     ORIG+$07e8
        jsr     ORIG+$091a
        jsr     ORIG+$05ba
        jsr     ORIG+$0612
        move.b  db9_p1_raw,d0
        or.b    ORIG+$7c52,d0
        cmp.b   ORIG+$7c5a,d0
        bne.s   .p1_r
        move.b  db9_p1_raw,ORIG+$7c5a
.p1_r:  rts
.p1_stock:
        jsr     ORIG+$01c6
        jsr     ORIG+$02a6
        jsr     ORIG+$07e8
        jsr     ORIG+$091a
        jsr     ORIG+$05ba
        jmp     ORIG+$0612
.go2p:  move.b  ORIG+$7c5a,db9_p1_raw
        move.b  p1_port,d0
        bsr     read_ctrl_port
        move.b  d0,p1_in_b
        move.b  p2_port,d0
        bsr     read_ctrl_port
        move.b  d0,p2_in_b
        ; --- Player 1 ---
        tst.b   p1_dead
        bne.w   .p2_go
        tst.w   p1_dying
        beq.s   .p1_live
        moveq   #0,d7
        bsr     tick_2p_dying
        bra.s   .p1_sv
.p1_live:
        tst.w   p1_invuln
        beq.s   .p1_in
        subq.w  #1,p1_invuln
.p1_in: clr.w   ORIG+$0fb2
        move.b  p1_in_b,ORIG+$7c5a
        jsr     ORIG+$01c6
        jsr     ORIG+$02a6
        jsr     ORIG+$07e8
        jsr     ORIG+$091a
        jsr     ORIG+$05ba
        jsr     ORIG+$0612
        move.w  ORIG+$0fb2,p1_fb2
        tst.b   ORIG+$079a
        beq.s   .p1_sv
        bmi.s   .p1_sv
        tst.w   p1_invuln
        beq.s   .p1_die
        clr.b   ORIG+$079a
        bra.s   .p1_sv
.p1_die:
        moveq   #0,d7
        bsr     handle_2p_death
.p1_sv: lea     p1_state,a1
        bsr     save_mouse_ctx
        ; --- Player 2 ---
.p2_go: tst.b   ORIG+$079a
        bne.w   .p2_done
        tst.b   p2_dead
        bne.w   .p2_done
        lea     p2_state,a1
        bsr     load_mouse_ctx
        tst.w   p2_dying
        beq.s   .p2_live
        moveq   #1,d7
        bsr     tick_2p_dying
        bra.s   .p2_sv
.p2_live:
        tst.w   p2_invuln
        beq.s   .p2_in
        subq.w  #1,p2_invuln
.p2_in: clr.w   ORIG+$0fb2
        move.b  p2_in_b,ORIG+$7c5a
        jsr     ORIG+$01c6
        jsr     ORIG+$02a6
        jsr     ORIG+$07e8
        jsr     ORIG+$091a
        jsr     ORIG+$05ba
        jsr     ORIG+$0612
        move.w  ORIG+$0fb2,p2_fb2
        tst.b   ORIG+$079a
        beq.s   .p2_sv
        bmi.s   .p2_sv
        tst.w   p2_invuln
        beq.s   .p2_die
        clr.b   ORIG+$079a
        bra.s   .p2_sv
.p2_die:
        moveq   #1,d7
        bsr     handle_2p_death
.p2_sv: lea     p2_state,a1
        bsr     save_mouse_ctx
        ; --- Restore P1 active & raw DB9 Port 1 (unless IKBD updated mid-frame) ---
.p2_done:
        lea     p1_state,a1
        bsr     load_mouse_ctx
        move.b  p2_in_b,d0
        cmp.b   ORIG+$7c5a,d0
        bne.s   .keep_ikbd
        move.b  db9_p1_raw,ORIG+$7c5a
.keep_ikbd:
        rts

; Called from hook_pickups ($1566): 1P/2P cheese/exit ($0f10) & disappearing tiles ($09ac)
hook_2p_world:
        tst.b   two_player
        bne.s   .w2p
        jsr     ORIG+$0f10
        move.b  parity,d0
        or.b    did_catchup,d0
        beq.w   .w_out
        jmp     ORIG+$09ac
.w2p:   tst.b   ORIG+$079a
        bne.w   .w_out
        tst.b   p1_dead
        bne.s   .w_p2
        tst.w   p1_dying
        bne.s   .w_p2
        move.w  p1_fb2,ORIG+$0fb2
        jsr     ORIG+$0f10
        move.b  parity,d0
        or.b    did_catchup,d0
        beq.s   .w_p1sv
        jsr     ORIG+$09ac
.w_p1sv:
        lea     p1_state,a1
        bsr     save_mouse_ctx
.w_p2:  tst.b   ORIG+$079a
        bne.s   .w_out
        tst.b   p2_dead
        bne.s   .w_out
        tst.w   p2_dying
        bne.s   .w_out
        lea     p2_state,a1
        bsr     load_mouse_ctx
        move.w  p2_fb2,ORIG+$0fb2
        jsr     ORIG+$0f10
        move.b  parity,d0
        or.b    did_catchup,d0
        beq.s   .w_p2sv
        jsr     ORIG+$09ac
.w_p2sv:
        lea     p2_state,a1
        bsr     save_mouse_ctx
        lea     p1_state,a1
        bsr     load_mouse_ctx
.w_out: rts

; [41] $1572: 1P/2P draw all objects + collision death check
hook_2p_draw:
        tst.b   two_player
        bne.s   .go2p
        jsr     ORIG+$170e
        jmp     ORIG+$1e52
.go2p:  ; Draw enemies (count..1, skipping slot 0)
        move.w  ORIG+$0a64,d6
        beq.s   .dr_p1
.el:    move.w  d6,d0
        jsr     ORIG+$02f6
        subq.w  #1,d6
        bne.s   .el
.dr_p1: clr.w   ORIG+$4de0
        tst.b   p1_dead
        bne.s   .p2_dr
        tst.w   p1_dying
        beq.s   .p1_chk
        moveq   #0,d0
        jsr     ORIG+$02f6
        bra.s   .p2_dr
.p1_chk:
        tst.w   p1_invuln
        beq.s   .p1_go
        btst    #2,p1_invuln+1
        bne.s   .p2_dr                  ; blink off during invuln
.p1_go: moveq   #0,d0
        jsr     ORIG+$02f6
        tst.w   p1_invuln
        bne.s   .p2_dr
        tst.w   ORIG+$4de0
        beq.s   .p2_dr
        moveq   #0,d7
        bsr     handle_2p_death
        lea     p1_state,a1
        bsr     save_mouse_ctx
.p2_dr: tst.b   ORIG+$079a
        beq.s   .p2_dr0
        clr.w   ORIG+$4de0
        rts
.p2_dr0:
        clr.w   ORIG+$4de0
        bsr     swap_p2_slot
        tst.b   p2_dead
        bne.w   .p2_un
        tst.w   p2_dying
        beq.s   .p2_chk
        moveq   #0,d0
        jsr     ORIG+$02f6
        bra.w   .p2_un
.p2_chk:
        tst.w   p2_invuln
        beq.s   .p2_go
        btst    #2,p2_invuln+1
        bne.w   .p2_un
.p2_go: move.w  OBJS+$1fc6+4,d1         ; P2 current frame (0..15)
        cmpi.w  #16,d1
        bcc.s   .p2_nf
        move.w  d1,d2
        mulu    #10,d2
        lea     ORIG+$2876,a2
        adda.w  d2,a2
        move.l  6(a2),-(sp)             ; save original frame ptr
        move.l  a2,-(sp)
        mulu    #576,d1
        lea     p2_frames,a3
        adda.l  d1,a3
        move.l  a3,6(a2)                ; point frame -> P2 recoloured sprite
        moveq   #0,d0
        jsr     ORIG+$02f6
        movea.l (sp)+,a2
        move.l  (sp)+,6(a2)             ; restore original frame ptr
        bra.s   .p2_col
.p2_nf: moveq   #0,d0
        jsr     ORIG+$02f6
.p2_col:
        tst.w   p2_invuln
        bne.s   .p2_un
        tst.w   ORIG+$4de0
        beq.s   .p2_un
        moveq   #1,d7
        bsr     handle_2p_death
.p2_un: bsr     swap_p2_slot
        clr.w   ORIG+$4de0
        cmpi.b  #1,ORIG+$079a
        bne.s   .d_out
        lea     p1_state,a1
        bsr     load_mouse_ctx
.d_out: rts

; ---- [42] $62f2: STE 12.5 kHz DMA Sample SFX (with YM fallback) -------------
; Probe STE DMA Sound Control ($ffff8901) via bus-error vector ($8.w).
dma_probe:
        movem.l d0/a0,-(sp)
        move.w  sr,-(sp)
        ori.w   #$0700,sr
        move.l  $8.w,a0
        move.l  sp,d0
        move.l  #.berr,$8.w
        tst.b   $ffff8901.w
        clr.b   $ffff8901.w
        move.b  #1,dma_ok
        bra.s   .done
.berr:  movea.l d0,sp
        move.b  #-1,dma_ok
.done:  move.l  a0,$8.w
        move.w  (sp)+,sr
        movem.l (sp)+,d0/a0
        rts

; In: d0.w = sound index (0=Cakewalk YM music, 1=jump, 2=cheese, 3=fuse, 4=death)
hook_sfx:
        tst.w   d0
        beq.w   .ym_orig
        cmpi.w  #4,d0
        bhi.w   .ym_orig
        tst.b   dma_sfx_on
        beq.w   .ym_orig
        tst.b   dma_ok
        bne.s   .chk_dma
        bsr.s   dma_probe
.chk_dma:
        tst.b   dma_ok
        ble.w   .ym_orig

        movem.l d0-d3/a0,-(sp)
        btst    #0,$ffff8901.w
        bne.s   .busy
        clr.w   dma_cur_prio
.busy:  move.w  d0,d1
        subq.w  #1,d1
        mulu    #10,d1
        lea     sfx_bank,a0
        adda.w  d1,a0
        move.w  8(a0),d2                ; priority
        cmp.w   dma_cur_prio,d2
        blt.s   .sfx_skip               ; don't interrupt higher-priority sound (e.g. death)
        move.w  d2,dma_cur_prio

        clr.b   $ffff8901.w             ; stop current DMA playback
        move.l  0(a0),d2                ; byte offset from sfx_bank
        move.l  4(a0),d3                ; byte length
        lea     sfx_bank,a0
        adda.l  d2,a0
        move.l  a0,d2                   ; physical start address
        add.l   d2,d3                   ; physical end address
        move.b  d2,$ffff8907.w          ; DMA start low
        lsr.l   #8,d2
        move.b  d2,$ffff8905.w          ; DMA start mid
        lsr.w   #8,d2
        move.b  d2,$ffff8903.w          ; DMA start high
        move.b  d3,$ffff8913.w          ; DMA end low
        lsr.l   #8,d3
        move.b  d3,$ffff8911.w          ; DMA end mid
        lsr.w   #8,d3
        move.b  d3,$ffff890f.w          ; DMA end high
        move.w  #$0081,$ffff8920.w      ; 12,517 Hz mono signed 8-bit PCM
        move.b  #$01,$ffff8901.w        ; play once
.sfx_skip:
        movem.l (sp)+,d0-d3/a0
        rts

.ym_orig:
        lsl.w   #3,d0
        movea.l #$ff8800,a2
        jmp     ORIG+$62fa

        include "mt_menu.s"

        even
sfx_bank:
        incbin  "sfx_bank.bin"
        even

        section bss
sbuf:   ds.b    3*SB_SIZE
ls_tab: ds.l    256
blt_w:  ds.w    1
blt_l:  ds.w    1
blt_dyf: ds.w   1
blt_dyp: ds.w   1
blt_syf: ds.w   1
blt_syp: ds.w   1
blt_mya: ds.w   1
blt_t:  ds.w    TEMP_WORDS
mask_buf: ds.b  MASK_BYTES
lvl_rec: ds.b   $106+MAX_ENEMIES*24     ; the original 512-byte record, longer enemy list
coll_map: ds.b  MAP_GUARD+4
p2_frames: ds.b 16*576                  ; 9216 B recoloured P2 mouse frames (0..15)
p2_save: ds.b   1024                    ; 1 KB sprite save area for P2
p1_state: ds.b  112                     ; saved P1 context (64B slot 0 + mouse vars)
p2_state: ds.b  112                     ; saved P2 context (64B slot 0 + mouse vars)
        section text

; The flat levels' clean background (32000 B) lives at RING0: the rings are only
; used by scrolling levels. Needs 1 MB (clean_setup checks).
CLEAN_BG        equ     RING0

; ---- 50 Hz constants (generated) ---------------------------------------------
        even
speed_table:
        include "mt_speed.i"
        dc.w    0
