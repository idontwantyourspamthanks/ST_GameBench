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

; ---- Variables (in TEXT: they need initial values) ---------------------------
fast:           dc.b    -1              ; -1 before init, 0 = 25 Hz mode, 1 = 50 Hz mode
rate_mode:      dc.b    0               ; 0 = 50 Hz VBL ticks, 1 = 200 Hz timer ticks
game_frame:     dc.b    0               ; set by the game-frame flip: its wait is 1 tick
parity:         dc.b    -1              ; 50 Hz: toggles every game frame; 25 Hz: always set
has_blitter:    dc.b    -1              ; -1 not probed yet, 0 no, 1 yes
                even
last_tick:      dc.l    0               ; timer mode: HZ200 time of the last tick

; ---- [0] Frame wait ($1e6c) --------------------------------------------------
; Original: wait until the VBL counter $18c reaches 2, then clear it.
; Now: a game frame in 50 Hz mode waits 1 tick, everything else 2 ticks.
hook_frame_wait:
        movem.l d0-d2,-(sp)
        tst.b   fast
        bpl.s   .ready
        bsr     init
.ready: moveq   #2,d1
        tst.b   game_frame
        beq.s   .len
        sf      game_frame
        tst.b   fast
        beq.s   .len
        moveq   #1,d1
.len:   tst.b   rate_mode
        bne.s   .timer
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
        bls.s   .ontime
        add.l   d2,d0
.ontime:
        move.l  d0,last_tick
        clr.w   ORIG+$18c
.done:  movem.l (sp)+,d0-d2
        rts

; ---- Start-up: display refresh, blitter, CPU -> speed mode --------------------
init:   movem.l d0-d3/a0-a1,-(sp)
        bsr     detect_rate
        tst.b   has_blitter
        bpl.s   .probed
        bsr     probe_blitter
.probed:
        moveq   #0,d3                   ; d3: 68020 or better ('_CPU' cookie >= 20)
        move.l  COOKIES.w,d1
        beq.s   .cpu_done
        movea.l d1,a0
.cookie:
        move.l  (a0)+,d1
        beq.s   .cpu_done
        move.l  (a0)+,d2
        cmpi.l  #'_CPU',d1
        bne.s   .cookie
        cmpi.l  #20,d2
        bcs.s   .cpu_done
        moveq   #1,d3
.cpu_done:
        move.b  has_blitter,d0          ; blitter or 68020+: 50 Hz
        or.b    d3,d0
        move.b  d0,fast
        beq.s   .slow
        lea     speed_table(pc),a0      ; 50 Hz: write the halved constants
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
        clr.w   ORIG+$4de0
        st      game_frame
        tst.b   fast
        beq.s   .flip
        not.b   parity
.flip:  jmp     ORIG+$1bbe              ; its rts returns to the game frame

; ---- [2] Mouse walk animation ($092e: addq.b #1,$9a9.l) -----------------------
; 8-frame walk cycle stepped every original frame.
hook_walk_anim:
        tst.b   parity
        beq.s   .skip
        addq.b  #1,ORIG+$9a9
.skip:  rts

; ---- [3] Pickups + crumbling ($1566: bsr $f10 / bsr $9ac) ---------------------
; A crumbling platform loses one step per original frame.
hook_pickups:
        jsr     ORIG+$f10
        tst.b   parity
        beq.s   .skip
        jsr     ORIG+$9ac
.skip:  rts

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
.slot:  lea     ORIG+$1fc6,a1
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
.blit:  movem.l d0/d2/d5/a0/a5,-(sp)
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

; ---- 50 Hz constants (generated) ---------------------------------------------
        even
speed_table:
        include "mt_speed.i"
        dc.w    0
