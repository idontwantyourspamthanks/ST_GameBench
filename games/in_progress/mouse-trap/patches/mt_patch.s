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
                even
last_tick:      dc.l    0               ; timer mode: HZ200 time of the last tick
lvl_cur:        dc.l    0               ; the current level in lvl_file
lvl_w:          dc.w    16              ; its size in cells
lvl_h:          dc.w    12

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
        move.w  d3,d1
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
.flip:  jmp     ORIG+$1bbe              ; its rts returns to the game frame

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
        tst.b   has_blitter
        sgt     in_pickups
        jsr     ORIG+$f10
        tst.b   parity
        beq.s   .skip
        jsr     ORIG+$9ac
.skip:  sf      in_pickups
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
LVL_MAX         equ     24576           ; LEVELS.MTL load buffer (tools/mtl.py FILE_MAX)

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
        move.l  #$40000,d1
        move.l  #$6000,d0
        jsr     ORIG+$2fec              ; (prints a disk error and goes on if missing)
        lea     lvl_name(pc),a0
        move.l  #lvl_file,d1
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
        lea     lvl_file,a0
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
        cmpi.w  #9,d1                   ; the object table holds 9
        bls.s   .count
        moveq   #9,d1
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
        lea     clean_bg,a5
        bsr     border_a5
.setup: bsr     blt_setup
        movea.l a2,a3                   ; save area -> screen
        tst.b   clean
        beq.s   .src
        movea.l a0,a3                   ; or the same place in the clean background
        suba.l  ORIG+$4e26,a3
        adda.l  #clean_bg,a3
        moveq   #2,d2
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
        move.w  ORIG+$a64,d5
        tst.b   clean
        bne.s   .two
        clr.w   d6
.all:   move.w  d6,d0
        jsr     ORIG+$32c
        addq.w  #1,d6
        dbra    d5,.all
        rts
.two:   moveq   #0,d7                   ; pass 0: not routine 2, pass 1: routine 2
.pass:  move.w  ORIG+$a64,d5
        clr.w   d6
.obj:   move.w  d6,d0
        lsl.w   #6,d0
        lea     ORIG+$1fc6+$1f,a0       ; restore mode, low byte: routine
        moveq   #$f,d1
        and.b   (a0,d0.w),d1
        subq.b  #2,d1
        seq     d1
        cmp.b   d7,d1
        bne.s   .skip
        move.w  d6,d0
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
        jsr     ORIG+$1092
        bsr.s   clean_setup
        jmp     ORIG+$170e              ; its rts returns to the level loader

clean_setup:
        movem.l d0-d7/a0-a6,-(sp)
        sf      clean
        sf      p_border
        tst.b   masks_ok                ; (only set with a blitter)
        beq.s   .out
        move.w  ORIG+$a64,d0            ; any rope?
        beq.s   .copy
        lea     ORIG+$1fc6+$40+$28,a0   ; slot 1 type
        subq.w  #1,d0
.rope:  cmpi.b  #$18,(a0)
        beq.s   .out
        lea     64(a0),a0
        dbra    d0,.rope
.copy:  moveq   #-1,d0
        move.w  d0,BLT_ENDMASK1.w
        move.w  d0,BLT_ENDMASK2.w
        move.w  d0,BLT_ENDMASK3.w
        clr.b   BLT_SKEW.w
        movea.l ORIG+$4e26,a3           ; both screens hold the bare level now
        lea     clean_bg,a5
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
        movem.l d0-d5/a1-a2,-(sp)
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
        movem.l d0-d5/a1-a2,-(sp)
        jsr     ORIG+$3ab6
        movem.l (sp)+,d0-d5/a1-a2
        tst.b   clean
        beq.s   .done
        move.l  ORIG+$4e26,-(sp)
        move.l  #clean_bg,ORIG+$4e26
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
        or.l    2(a1),d6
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
        adda.w  d1,a0
        adda.l  ORIG+$4dce,a1
        adda.l  ORIG+$4dce,a4
        dbra    d3,.l
        rts

cpu_r7: tst.b   clean
        bne.s   .l
        jmp     ORIG+$3c86
.l:     move.w  d2,d0
.g:     move.l  (a0),d5                 ; where the screen is colour 0
        or.l    4(a0),d5
        move.l  d5,d6
        swap    d6
        or.l    d5,d6
        not.l   d6
        move.l  d6,d5
        and.l   (a1)+,d5
        or.l    d5,(a0)+
        and.l   (a1)+,d6
        or.l    d6,(a0)+
        dbra    d0,.g
        adda.w  d1,a0
        adda.l  ORIG+$4dce,a1
        adda.l  ORIG+$4dce,a4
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

        section bss
blt_w:  ds.w    1
blt_l:  ds.w    1
blt_dyf: ds.w   1
blt_dyp: ds.w   1
blt_syf: ds.w   1
blt_syp: ds.w   1
blt_mya: ds.w   1
blt_t:  ds.w    TEMP_WORDS
mask_buf: ds.b  MASK_BYTES
clean_bg: ds.b  32000
lvl_file: ds.b  LVL_MAX
lvl_rec: ds.b   512
coll_map: ds.b  MAP_GUARD+4
        section text

; ---- 50 Hz constants (generated) ---------------------------------------------
        even
speed_table:
        include "mt_speed.i"
        dc.w    0
