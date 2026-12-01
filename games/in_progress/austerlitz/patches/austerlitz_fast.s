; Austerlitz Speedup v2 payload (68000, position-independent, appended at TEXT+$5cd96)
; Assemble with: vasmm68k_mot -m68000 -spaces -Fbin -L payload.lst -o payload.bin austerlitz_fast.s

PAYLOAD_OFF     equ     $5cd96
DATA_43146      equ     $30bd0          ; $43146 - $12576
DATA_43208      equ     $30c92          ; $43208 - $12576
DATA_4517C      equ     $32c06          ; $4517c - $12576
DATA_64ADC      equ     $52566          ; $64adc - $12576
VAR_64984       equ     $5240e          ; $64984 - $12576 (mode)
VAR_412AC       equ     $2ed36          ; $412ac - $12576 (VDI contrl/ptsin)
VAR_6F2D0       equ     $5cd5a          ; $6f2d0 - $12576 (VDI handle)

ORIG_36A42_OFF  equ     $244cc          ; sub_036a42
ORIG_36B80_OFF  equ     $2460a          ; sky/ground clear in sub_036a42
ORIG_36C3C_OFF  equ     $246c6          ; compass jsr in sub_036a42
ORIG_36788_OFF  equ     $24212          ; sub_036788
ORIG_361CC_OFF  equ     $23c56          ; sub_0361cc
ORIG_362AE_OFF  equ     $23d38          ; unit block in sub_0361cc
ORIG_36EB0_OFF  equ     $2493a          ; sub_036eb0
ORIG_3758A_OFF  equ     $25014          ; sub_03758a
ORIG_3D2E6_OFF  equ     $2ad70          ; sub_03d2e6
ORIG_3D520_OFF  equ     $2afaa          ; sub_03d520

ORIG_LDIV_OFF   equ     $2e228          ; sub_04079e
ORIG_13068_HIT  equ     $00cdc          ; 0x013252
ORIG_13068_DONE equ     $00f7e          ; 0x0134f4
ORIG_PLOT_OFF   equ     $2b164          ; sub_03d6da
ORIG_LINE_OFF   equ     $2ac7a          ; sub_03d1f0
ORIG_TRI_OFF    equ     $2acee          ; sub_03d264
ORIG_QUAD_OFF   equ     $2ada2          ; sub_03d318
ORIG_VSWR_OFF   equ     $2ea2a          ; sub_040fa0
ORIG_VSLT_OFF   equ     $2eaa2          ; sub_041018
ORIG_VSFI_OFF   equ     $2ebb6          ; sub_04112c

        org     0

payload_start:

; ============================================================================
; Slow-paths for in-place 32-bit math (lmul, sdiv, ldiv)
; ============================================================================

fast_lmul_slow:
        movea.l d2, a0
        movea.l d3, a1
        move.l  d0, d2
        move.l  d1, d3
        swap    d2
        swap    d3
        mulu.w  d1, d2
        mulu.w  d0, d3
        mulu.w  d1, d0
        add.w   d3, d2
        swap    d2
        clr.w   d2
        add.l   d2, d0
        move.l  a1, d3
        move.l  a0, d2
        rts

fast_sdiv_slow:
        lea     payload_start(pc), a0
        adda.l  #(ORIG_LDIV_OFF-PAYLOAD_OFF), a0
        tst.l   d0
        bpl.s   .pos0
        neg.l   d0
        tst.l   d1
        bpl.s   .neg0_pos1
        neg.l   d1
        jsr     (a0)
        neg.l   d1
        rts
.neg0_pos1:
        jsr     (a0)
        neg.l   d0
        neg.l   d1
        rts
.pos0:
        tst.l   d1
        bpl.s   .pos_both
        neg.l   d1
        jsr     (a0)
        neg.l   d0
        rts
.pos_both:
        jmp     (a0)

fast_ldiv_slow:
        move.l  d2, -(sp)
        swap    d1
        move.w  d1, d2
        bne.s   .div32
        swap    d0
        swap    d1
        swap    d2
        move.w  d0, d2
        beq.s   .nohi
        divu.w  d1, d2
        move.w  d2, d0
.nohi:
        swap    d0
        move.w  d0, d2
        divu.w  d1, d2
        move.w  d2, d0
        swap    d2
        move.w  d2, d1
        move.l  (sp)+, d2
        rts
.div32:
        move.l  d3, -(sp)
        moveq   #$10, d3
        cmpi.w  #$80, d1
        bcc.s   .s1
        rol.l   #8, d1
        subq.w  #8, d3
.s1:
        cmpi.w  #$800, d1
        bcc.s   .s2
        rol.l   #4, d1
        subq.w  #4, d3
.s2:
        cmpi.w  #$2000, d1
        bcc.s   .s3
        rol.l   #2, d1
        subq.w  #2, d3
.s3:
        tst.w   d1
        bmi.s   .s4
        rol.l   #1, d1
        subq.w  #1, d3
.s4:
        move.w  d0, d2
        lsr.l   d3, d0
        swap    d2
        clr.w   d2
        lsr.l   d3, d2
        swap    d3
        divu.w  d1, d0
        move.w  d0, d3
        move.w  d2, d0
        move.w  d3, d2
        swap    d1
        mulu.w  d1, d2
        sub.l   d2, d0
        bcc.s   .ok
        subq.w  #1, d3
        add.l   d1, d0
.loop:
        bcc.s   .loop
.ok:
        moveq   #0, d1
        move.w  d3, d1
        swap    d3
        rol.l   d3, d0
        swap    d0
        exg     d0, d1
        move.l  (sp)+, d3
        move.l  (sp)+, d2
        rts

; ============================================================================
; Fast Grid Helpers (direct jmp targets)
; ============================================================================

fast_2f326:
        move.l  4(sp), d0
        add.l   d0, d0
        move.l  d0, d1
        add.l   d0, d0
        add.l   d1, d0
        add.l   8(sp), d0
        lea     payload_start(pc), a0
        adda.l  #(DATA_43146-PAYLOAD_OFF+2), a0
        tst.b   0(a0, d0.l)
        bgt.s   .yes
        moveq   #0, d0
        rts
.yes:
        moveq   #1, d0
        rts

fast_36f2c:
        move.l  4(sp), d0
        mulu.w  #$30c, d0
        move.l  8(sp), d1
        add.l   d1, d1
        add.l   d1, d0
        add.l   d1, d1
        add.l   d0, d1
        lea     payload_start(pc), a0
        adda.l  #(DATA_4517C-PAYLOAD_OFF+1), a0
        moveq   #0, d0
        move.b  0(a0, d1.l), d0
        lsr.b   #4, d0
        rts

fast_2b6e8:
        lea     payload_start(pc), a0
        adda.l  #(VAR_64984-PAYLOAD_OFF), a0
        move.l  (a0), d0
        asl.l   #2, d0
        lea     payload_start(pc), a0
        adda.l  #(DATA_43208-PAYLOAD_OFF), a0
        move.l  0(a0, d0.l), d0
        sub.l   4(sp), d0
        subq.l  #1, d0
        rts

; ============================================================================
; Fast sub_013068 7x6 neighbor inner loop
; ============================================================================

fast_13068_enter:
        movem.l d2-d5/a2-a4, -(sp)
        ; Compute area_ptr = $64adc + (-4(a6) * $604) + (-8(a6) * $46)
        move.l  -4(a6), d0
        mulu.w  #$604, d0
        move.l  -8(a6), d1
        mulu.w  #$46, d1
        add.l   d1, d0
        lea     payload_start(pc), a0
        adda.l  #(DATA_64ADC-PAYLOAD_OFF), a0
        adda.l  d0, a0
        moveq   #0, d4
        move.b  $3f(a0), d4             ; base_x (unsigned byte)
        move.w  $40(a0), d5             ; base_y (signed word)
        lea     s13068_bx(pc), a1
        move.w  d4, (a1)+
        move.w  d5, (a1)
        moveq   #-3, d2                 ; dx = -3
        moveq   #-2, d3                 ; dy = -2
        bra.s   s13_setup

fast_13068_next:
        movem.l d2-d5/a2-a4, -(sp)
        move.w  s13068_bx(pc), d4
        move.w  s13068_by(pc), d5
        move.l  -$24(a6), d2            ; dx
        move.l  -$28(a6), d3            ; dy
        addq.w  #1, d3
        cmpi.w  #4, d3
        blt.s   s13_setup
        moveq   #-2, d3
        addq.w  #1, d2
        cmpi.w  #4, d2
        bge.w   s13_done

s13_setup:
        lea     payload_start(pc), a2
        adda.l  #(DATA_43146-PAYLOAD_OFF+2), a2
        lea     payload_start(pc), a3
        adda.l  #(DATA_4517C-PAYLOAD_OFF), a3

.s13_loop:
        ; nx = d4 + d2, ny = d5 + d3
        move.w  d4, d0
        add.w   d2, d0                  ; nx
        cmpi.w  #1, d0
        ble.w   .s13_adv
        cmpi.w  #$50, d0
        bge.w   .s13_adv
        move.w  d5, d1
        add.w   d3, d1                  ; ny
        bmi.w   .s13_adv
        cmpi.w  #$81, d1
        bge.w   .s13_adv

        ; Check $43146[dx*6 + dy + 2] > 0
        move.w  d2, d6
        add.w   d6, d6
        move.w  d6, d7
        add.w   d6, d6
        add.w   d7, d6
        add.w   d3, d6
        ext.l   d6
        tst.b   0(a2, d6.l)
        ble.s   .s13_adv

        ; Compute map_ptr = $4517c + nx*$30c + ny*6
        move.w  d0, d6
        mulu.w  #$30c, d6
        move.w  d1, d7
        add.w   d7, d7
        add.l   d7, d6
        add.w   d7, d7
        add.l   d7, d6
        lea     0(a3, d6.l), a4
        moveq   #0, d6
        move.b  3(a4), d6
        cmpi.w  #$ff, d6
        beq.s   .s13_adv

        ; Rare hit! Populate stack frame locals and jump to 0x013252
        ext.l   d2
        ext.l   d3
        move.l  d2, -$24(a6)
        move.l  d3, -$28(a6)
        ext.l   d0
        ext.l   d1
        move.l  d0, -$14(a6)
        move.l  d1, -$18(a6)
        moveq   #0, d7
        move.b  1(a4), d7
        lsr.w   #4, d7
        move.l  d7, -$34(a6)
        move.l  d6, -$38(a6)
        moveq   #0, d7
        move.b  4(a4), d7
        move.l  d7, -$3c(a6)
        clr.l   -$4c(a6)
        ; Also set d0 = byte3 (-$38(a6)) as 0x013252 expects!
        move.l  d6, d0
        movem.l (sp)+, d2-d5/a2-a4
        lea     payload_start(pc), a0
        adda.l  #(ORIG_13068_HIT-PAYLOAD_OFF), a0
        jmp     (a0)

.s13_adv:
        addq.w  #1, d3
        cmpi.w  #4, d3
        blt.w   .s13_loop
        moveq   #-2, d3
        addq.w  #1, d2
        cmpi.w  #4, d2
        blt.w   .s13_loop

s13_done:
        movem.l (sp)+, d2-d5/a2-a4
        lea     payload_start(pc), a0
        adda.l  #(ORIG_13068_DONE-PAYLOAD_OFF), a0
        jmp     (a0)

; ============================================================================
; VDI Mode Hooks & Native ST-Low 4-Plane Rasterizer
; ============================================================================

hook_vswr_mode:
        lea     cur_wrmode(pc), a0
        move.w  10(sp), (a0)
        lea     payload_start(pc), a0
        adda.l  #(VAR_412AC-PAYLOAD_OFF), a0
        jmp     (ORIG_VSWR_OFF+6-VAR_412AC)(a0)

hook_vsl_type:
        lea     cur_ltype(pc), a0
        move.w  10(sp), (a0)
        lea     payload_start(pc), a0
        adda.l  #(VAR_412AC-PAYLOAD_OFF), a0
        jmp     (ORIG_VSLT_OFF+6-VAR_412AC)(a0)

hook_vsf_interior:
        lea     cur_fint(pc), a0
        move.w  10(sp), (a0)
        lea     payload_start(pc), a0
        adda.l  #(VAR_412AC-PAYLOAD_OFF), a0
        jmp     (ORIG_VSFI_OFF+6-VAR_412AC)(a0)

ensure_screen_init:
        move.b  scr_inited(pc), d0
        bne.s   .done
        movem.l d1-d2/a1-a2, -(sp)
        move.w  #4, -(sp)
        trap    #14
        addq.l  #2, sp
        lea     scr_rez(pc), a0
        move.w  d0, (a0)
        move.w  #3, -(sp)
        trap    #14
        addq.l  #2, sp
        lea     real_scr_base(pc), a0
        move.l  d0, (a0)
        lea     scr_base(pc), a0
        move.l  d0, (a0)
        lea     scr_inited(pc), a0
        move.b  #1, (a0)
        movem.l (sp)+, d1-d2/a1-a2
.done:
        move.w  scr_rez(pc), d0
        rts

; ============================================================================
; Offscreen Terrain Cache + STE Blitter (with CPU movem.l fallback)
; ============================================================================

ensure_cache_init:
        move.b  cache_inited(pc), d0
        bne.s   .cdone
        movem.l d1-d2/a1-a2, -(sp)
        ; Probe STE/Mega blitter via XBIOS Blitmode(-1)
        move.w  #-1, -(sp)
        move.w  #64, -(sp)
        trap    #14
        addq.l  #4, sp
        lea     has_blitter(pc), a0
        btst    #1, d0
        sne     (a0)
        lea     terrain_cache_bss(pc), a0
        move.l  a0, d0
        addi.l  #255, d0
        clr.b   d0
        lea     terrain_cache_ptr(pc), a1
        move.l  d0, (a1)
        lea     cache_inited(pc), a0
        move.b  #1, (a0)
        movem.l (sp)+, d1-d2/a1-a2
.cdone:
        rts

; blitter_copy_32k (runs in Supervisor mode via Supexec)
blitter_copy_32k:
        move.l  terrain_cache_ptr(pc), $ffff8a24.w
        move.l  real_scr_base(pc), $ffff8a32.w
        move.w  #2, $ffff8a20.w         ; SRC_XINC
        move.w  #2, $ffff8a22.w         ; SRC_YINC
        move.w  #-1, $ffff8a28.w        ; ENDMASK1
        move.w  #-1, $ffff8a2a.w        ; ENDMASK2
        move.w  #-1, $ffff8a2c.w        ; ENDMASK3
        move.w  #2, $ffff8a2e.w         ; DST_XINC
        move.w  #2, $ffff8a30.w         ; DST_YINC
        move.w  #80, $ffff8a36.w        ; XCOUNT = 80 words (160 bytes)
        move.w  #200, $ffff8a38.w       ; YCOUNT = 200 lines
        move.b  #2, $ffff8a3a.w         ; HOP = source
        move.b  #3, $ffff8a3b.w         ; OP = replace
        clr.b   $ffff8a3d.w             ; SKEW = 0
        move.b  #$80, $ffff8a3c.w       ; Start shared (non-HOG) mode
.bwait:
        tas     $ffff8a3c.w
        bmi.s   .bwait
        rts

; blit_terrain_to_screen: copies 32,000 bytes from terrain_cache_ptr to real_scr_base
blit_terrain_to_screen:
        move.b  has_blitter(pc), d0
        beq.s   .cpu_copy
        movem.l d0-d2/a0-a2, -(sp)
        pea     blitter_copy_32k(pc)
        move.w  #38, -(sp)              ; XBIOS Supexec
        trap    #14
        addq.l  #6, sp
        movem.l (sp)+, d0-d2/a0-a2
        rts
.cpu_copy:
        movem.l d0-d7/a0-a4, -(sp)
        movea.l terrain_cache_ptr(pc), a0
        movea.l real_scr_base(pc), a1
        move.w  #799, d7                ; 800 * 40 bytes = 32,000 bytes
.cpul:
        movem.l (a0)+, d0-d6/a2-a4      ; 10 longs = 40 bytes
        movem.l d0-d6/a2-a4, (a1)
        lea     40(a1), a1
        dbra    d7, .cpul
        movem.l (sp)+, d0-d7/a0-a4
        rts

; copy_screen_to_cache: copies 32,000 bytes from real_scr_base to terrain_cache_ptr
copy_screen_to_cache:
        movem.l d0-d7/a0-a4, -(sp)
        movea.l real_scr_base(pc), a0
        movea.l terrain_cache_ptr(pc), a1
        move.w  #799, d7                ; 800 * 40 bytes = 32,000 bytes
.c2cl:
        movem.l (a0)+, d0-d6/a2-a4
        movem.l d0-d6/a2-a4, (a1)
        lea     40(a1), a1
        dbra    d7, .c2cl
        movem.l (sp)+, d0-d7/a0-a4
        rts

; ----------------------------------------------------------------------------
; Hook 1: sub_036a42(vx, vy, dir) — Two-pass terrain cache controller
; ----------------------------------------------------------------------------
hook_36a42:
        bsr.w   ensure_screen_init
        bne.s   .no_cache
        bsr.w   ensure_cache_init
        move.l  terrain_cache_ptr(pc), d0
        bne.s   .use_cache
.no_cache:
        lea     render_phase(pc), a0
        clr.b   (a0)
        lea     scr_base(pc), a0
        move.l  real_scr_base(pc), (a0)
        link.w  a6, #$ffe0
        moveq   #0, d0
        lea     payload_start(pc), a0
        adda.l  #(ORIG_36A42_OFF+6-PAYLOAD_OFF), a0
        jmp     (a0)

.use_cache:
        movem.l d2-d5, -(sp)
        ; Args at 16+4=20(sp): vx(20), vy(24), dir(28)
        move.l  20(sp), d2              ; vx
        move.l  24(sp), d3              ; vy
        move.l  28(sp), d4              ; dir
        lea     payload_start(pc), a0
        adda.l  #(VAR_64984-PAYLOAD_OFF), a0
        move.l  (a0), d5                ; display mode
        move.b  cache_valid(pc), d0
        beq.s   .cache_miss
        cmp.l   cache_vx(pc), d2
        bne.s   .cache_miss
        cmp.l   cache_vy(pc), d3
        bne.s   .cache_miss
        cmp.l   cache_dir(pc), d4
        bne.s   .cache_miss
        cmp.l   cache_mode(pc), d5
        beq.w   .cache_hit

.cache_miss:
        ; Preserve viewport border & HUD in terrain_cache_ptr
        bsr.w   copy_screen_to_cache
        ; Point TOS Logbase at terrain_cache_ptr so VDI calls render into cache
        move.w  #-1, -(sp)
        move.l  #-1, -(sp)
        move.l  terrain_cache_ptr(pc), -(sp)
        move.w  #5, -(sp)
        trap    #14
        lea     12(sp), sp

        ; Pass 1: terrain-only -> terrain_cache_ptr
        lea     render_phase(pc), a0
        move.b  #1, (a0)
        lea     scr_base(pc), a0
        move.l  terrain_cache_ptr(pc), (a0)
        move.l  d4, -(sp)
        move.l  d3, -(sp)
        move.l  d2, -(sp)
        bsr.w   .call_orig_36a42
        lea     12(sp), sp

        ; Restore TOS Logbase to real_scr_base
        move.w  #-1, -(sp)
        move.l  #-1, -(sp)
        move.l  real_scr_base(pc), -(sp)
        move.w  #5, -(sp)
        trap    #14
        lea     12(sp), sp

        ; sub_036a42 clobbers d2/d3; reload vx/vy/dir/mode before storing cache key and running Pass 2
        move.l  20(sp), d2
        move.l  24(sp), d3
        move.l  28(sp), d4
        lea     payload_start(pc), a0
        adda.l  #(VAR_64984-PAYLOAD_OFF), a0
        move.l  (a0), d5

        lea     cache_vx(pc), a0
        move.l  d2, (a0)
        lea     cache_vy(pc), a0
        move.l  d3, (a0)
        lea     cache_dir(pc), a0
        move.l  d4, (a0)
        lea     cache_mode(pc), a0
        move.l  d5, (a0)
        lea     cache_valid(pc), a0
        move.b  #1, (a0)

.cache_hit:
        lea     scr_base(pc), a0
        move.l  real_scr_base(pc), (a0)
        bsr.w   blit_terrain_to_screen

        ; Pass 2: units-only -> real_scr_base
        lea     hit_count(pc), a0
        clr.w   (a0)
        lea     render_phase(pc), a0
        move.b  #2, (a0)
        move.l  d4, -(sp)
        move.l  d3, -(sp)
        move.l  d2, -(sp)
        bsr.w   .call_orig_36a42
        lea     12(sp), sp

        lea     render_phase(pc), a0
        clr.b   (a0)
        movem.l (sp)+, d2-d5
        rts

.call_orig_36a42:
        link.w  a6, #$ffe0
        moveq   #0, d0
        lea     payload_start(pc), a0
        adda.l  #(ORIG_36A42_OFF+6-PAYLOAD_OFF), a0
        jmp     (a0)

; Hook 2: 0x036b80 (sky/ground clear inside sub_036a42)
hook_36b80:
        move.b  render_phase(pc), d0
        cmpi.b  #2, d0
        beq.s   .skip_clear
        lea     payload_start(pc), a0
        adda.l  #(ORIG_3D2E6_OFF-PAYLOAD_OFF), a0
        jsr     (a0)
        lea     payload_start(pc), a0
        adda.l  #(ORIG_36B80_OFF+6-PAYLOAD_OFF), a0
        jmp     (a0)
.skip_clear:
        lea     14(sp), sp              ; pop 5 args from 036b74..036b7e (Wait: 036b86 does lea $14(a7),a7 = 20 bytes!)
        ; Fix: lea $14(sp), sp = 20 bytes!
        lea     6(sp), sp               ; total 20 bytes!
        lea     payload_start(pc), a0
        adda.l  #(ORIG_36B80_OFF+14-PAYLOAD_OFF), a0
        jmp     (a0)

; Hook 3: 0x036c3c (compass jsr inside sub_036a42)
hook_36c3c:
        move.b  render_phase(pc), d0
        cmpi.b  #1, d0
        beq.s   .skip_compass
        lea     payload_start(pc), a0
        adda.l  #(ORIG_3D520_OFF-PAYLOAD_OFF), a0
        jsr     (a0)
.skip_compass:
        lea     payload_start(pc), a0
        adda.l  #(ORIG_36C3C_OFF+6-PAYLOAD_OFF), a0
        jmp     (a0)

; Hook 4: 0x036788 (per-cell draw) — skip empty cells in Pass 2 (units-only)
hook_36788:
        move.b  render_phase(pc), d0
        cmpi.b  #2, d0
        bne.s   .normal_cell
        ; Check byte 3($4517c + x*$30c + y*6)
        move.l  4(sp), d0               ; x
        mulu.w  #$30c, d0
        move.l  8(sp), d1               ; y
        add.l   d1, d1
        add.l   d1, d0
        add.l   d1, d1
        add.l   d1, d0
        lea     payload_start(pc), a0
        adda.l  #(DATA_4517C-PAYLOAD_OFF), a0
        adda.l  d0, a0
        cmpi.b  #$ff, 3(a0)
        bne.s   .normal_cell
        ; Also check sub_03758a((byte 1(a0)) >> 4)
        moveq   #0, d0
        move.b  1(a0), d0
        lsr.w   #4, d0
        move.l  d0, -(sp)
        lea     payload_start(pc), a0
        adda.l  #(ORIG_3758A_OFF-PAYLOAD_OFF), a0
        jsr     (a0)
        addq.l  #4, sp
        tst.l   d0
        bne.s   .normal_cell
        rts                             ; empty cell in Pass 2 -> skip!
.normal_cell:
        link.w  a6, #$ffd0
        pea     -$30(a6)
        lea     payload_start(pc), a0
        adda.l  #(ORIG_36788_OFF+8-PAYLOAD_OFF), a0
        jmp     (a0)

; Hook 5: 0x0361cc (sub_0361cc entry) — skip terrain calls in Pass 2
hook_361cc:
        move.b  render_phase(pc), d0
        cmpi.b  #2, d0
        bne.s   .normal_361cc
        link.w  a6, #$fff8
        move.l  12(a6), -(sp)
        move.l  8(a6), -(sp)
        lea     payload_start(pc), a0
        adda.l  #(ORIG_36EB0_OFF-PAYLOAD_OFF), a0
        jsr     (a0)
        addq.l  #8, sp
        move.l  d0, -4(a6)
        lea     payload_start(pc), a0
        adda.l  #(ORIG_362AE_OFF+10-PAYLOAD_OFF), a0
        ; Wait: jump to ORIG_362AE_OFF+10 would skip 0x362ae! We want the body of 0x362ae!
        ; Do the overwritten 10 bytes of 0x362ae here and jump to ORIG_362AE_OFF+10!
        move.l  8(a6), d0
        move.l  #$30c, d1
        jmp     (a0)
.normal_361cc:
        link.w  a6, #$fff8
        move.l  12(a6), -(sp)
        lea     payload_start(pc), a0
        adda.l  #(ORIG_361CC_OFF+8-PAYLOAD_OFF), a0
        jmp     (a0)

; Hook 6: 0x0362ae (unit block inside sub_0361cc) — skip units in Pass 1
hook_362ae:
        move.b  render_phase(pc), d0
        cmpi.b  #1, d0
        beq.s   .skip_units
        move.l  8(a6), d0
        move.l  #$30c, d1
        lea     payload_start(pc), a0
        adda.l  #(ORIG_362AE_OFF+10-PAYLOAD_OFF), a0
        jmp     (a0)
.skip_units:
        unlk    a6
        rts

; ----------------------------------------------------------------------------
; fast_plot(x, y, color)
; ----------------------------------------------------------------------------
fast_plot:
        bsr.w   ensure_screen_init
        bne.w   .fallback
        move.w  cur_wrmode(pc), d0
        subq.w  #1, d0
        bne.w   .fallback
        move.l  4(sp), d0
        cmpi.l  #319, d0
        bhi.s   .ret
        move.l  #199, d1
        sub.l   8(sp), d1
        cmpi.l  #199, d1
        bhi.s   .ret
        move.l  d2, -(sp)
        move.l  16(sp), d2
        andi.w  #15, d2
        lea     vdi_to_hw(pc), a0
        move.b  0(a0, d2.w), d2
        movea.l scr_base(pc), a0
        mulu.w  #160, d1
        adda.l  d1, a0
        move.w  d0, d1
        andi.w  #$fff0, d1
        lsr.w   #1, d1
        adda.w  d1, a0
        andi.w  #15, d0
        add.w   d0, d0
        lea     bit_tbl(pc), a1
        move.w  0(a1, d0.w), d1
        move.w  d1, d0
        not.w   d0
        btst    #0, d2
        beq.s   .p0c
        or.w    d1, (a0)+
        bra.s   .p1
.p0c:   and.w   d0, (a0)+
.p1:    btst    #1, d2
        beq.s   .p1c
        or.w    d1, (a0)+
        bra.s   .p2
.p1c:   and.w   d0, (a0)+
.p2:    btst    #2, d2
        beq.s   .p2c
        or.w    d1, (a0)+
        bra.s   .p3
.p2c:   and.w   d0, (a0)+
.p3:    btst    #3, d2
        beq.s   .p3c
        or.w    d1, (a0)
        bra.s   .pdone
.p3c:   and.w   d0, (a0)
.pdone:
        move.l  (sp)+, d2
.ret:
        rts
.fallback:
        link.w  a6, #0
        move.l  8(a6), d0
        lea     payload_start(pc), a0
        adda.l  #(ORIG_PLOT_OFF+8-PAYLOAD_OFF), a0
        jmp     (a0)

; ----------------------------------------------------------------------------
; fast_line(x1, y1, x2, y2, color)
; ----------------------------------------------------------------------------
fast_line:
        bsr.w   ensure_screen_init
        bne.s   .fallback
        move.w  cur_wrmode(pc), d0
        subq.w  #1, d0
        bne.s   .fallback
        move.w  cur_ltype(pc), d0
        subq.w  #1, d0
        beq.s   .native
.fallback:
        link.w  a6, #0
        move.w  (VAR_6F2D0-PAYLOAD_OFF)(pc), d0
        lea     payload_start(pc), a0
        adda.l  #(ORIG_LINE_OFF+10-PAYLOAD_OFF), a0
        jmp     (a0)

.native:
        movem.l d2-d7/a2-a4, -(sp)
        ; 9 regs = 36 bytes; args at 40(sp): x1(40), y1(44), x2(48), y2(52), color(56)
        move.l  40(sp), d0              ; x1
        move.l  #199, d1
        sub.l   44(sp), d1              ; y1
        move.l  48(sp), d2              ; x2
        move.l  #199, d3
        sub.l   52(sp), d3              ; y2
        move.l  56(sp), d7
        andi.w  #15, d7
        lea     vdi_to_hw(pc), a0
        move.b  0(a0, d7.w), d7         ; hw_color

        ; Horizontal fast-path
        cmp.l   d1, d3
        bne.s   .not_horiz
        cmpi.l  #199, d1
        bhi.s   .ldone
        cmp.l   d0, d2
        bge.s   .h_ord
        exg     d0, d2
.h_ord:
        tst.w   d0
        bpl.s   .hx0
        moveq   #0, d0
.hx0:
        cmpi.w  #319, d2
        ble.s   .hx1
        move.w  #319, d2
.hx1:
        cmp.w   d0, d2
        blt.s   .ldone
        movea.l scr_base(pc), a5
        mulu.w  #160, d1
        adda.l  d1, a5
        move.w  d7, d1
        add.w   d1, d1
        add.w   d1, d1
        add.w   d1, d1
        lea     plane_fills(pc), a1
        adda.w  d1, a1
        move.l  (a1)+, d4
        move.l  (a1), d5
        bsr.w   draw_hspan_row
.ldone:
        movem.l (sp)+, d2-d7/a2-a4
        rts

.not_horiz:
        ; Check if both endpoints are strictly on-screen (0..319, 0..199)
        cmpi.l  #319, d0
        bhi.w   .clipped_bres
        cmpi.l  #319, d2
        bhi.w   .clipped_bres
        cmpi.l  #199, d1
        bhi.w   .clipped_bres
        cmpi.l  #199, d3
        bhi.w   .clipped_bres

        ; Fast unclipped incremental Bresenham!
        ; Ensure x1 <= x2 so we always step right with ror.w #1, d1!
        cmp.w   d0, d2
        bge.s   .x_ord
        exg     d0, d2
        exg     d1, d3
.x_ord:
        move.w  d2, d4
        sub.w   d0, d4                  ; dx >= 0
        move.w  d3, d5
        sub.w   d1, d5                  ; dy_signed
        move.w  #160, d6                ; y_byte_step
        tst.w   d5
        bpl.s   .y_pos
        neg.w   d5                      ; abs_dy
        move.w  #-160, d6               ; y_byte_step = -160
.y_pos:
        movea.w d6, a3                  ; a3 = y_byte_step (+160 or -160)
        ; Compute initial screen ptr a0 = scr_base + y1*160 + ((x1>>4)*8)
        movea.l scr_base(pc), a0
        move.w  d1, d6
        mulu.w  #160, d6
        adda.l  d6, a0
        move.w  d0, d6
        andi.w  #$fff0, d6
        lsr.w   #1, d6
        adda.w  d6, a0

        ; Initial bit mask in d1
        andi.w  #15, d0
        add.w   d0, d0
        lea     bit_tbl(pc), a1
        move.w  0(a1, d0.w), d1         ; d1 = bit mask ($8000 >> (x&15))

        ; Preload plane_set_mask into d2/d3? No: we can use d0 = ~d1, and test hw_color bits?
        ; Even faster: jump to specialized 1-of-16 color or just use a4 = err?
        ; Wait: dx = d4, dy = d5! Let's split steep vs shallow!
        cmp.w   d5, d4
        blt.s   .fast_steep

        ; Shallow (dx >= dy): loop dx + 1 times (d2 = counter)
        move.w  d4, d2                  ; dx
        move.w  d4, d6
        lsr.w   #1, d6                  ; err = dx / 2
.fs_loop:
        ; Plot pixel at (a0) with mask d1, ~d1 in d0, color d7
        move.w  d1, d0
        not.w   d0
        btst    #0, d7
        beq.s   .fs0c
        or.w    d1, (a0)+
        bra.s   .fs1
.fs0c:  and.w   d0, (a0)+
.fs1:   btst    #1, d7
        beq.s   .fs1c
        or.w    d1, (a0)+
        bra.s   .fs2
.fs1c:  and.w   d0, (a0)+
.fs2:   btst    #2, d7
        beq.s   .fs2c
        or.w    d1, (a0)+
        bra.s   .fs3
.fs2c:  and.w   d0, (a0)+
.fs3:   btst    #3, d7
        beq.s   .fs3c
        or.w    d1, (a0)
        bra.s   .fs_step
.fs3c:  and.w   d0, (a0)
.fs_step:
        subq.l  #6, a0                  ; back to plane 0
        ror.w   #1, d1                  ; x++
        bcc.s   .fs_nox
        addq.l  #8, a0
.fs_nox:
        sub.w   d5, d6                  ; err -= dy
        bpl.s   .fs_next
        add.w   d4, d6                  ; err += dx
        adda.w  a3, a0                  ; y += sy
.fs_next:
        dbra    d2, .fs_loop
        movem.l (sp)+, d2-d7/a2-a4
        rts

.fast_steep:
        ; Steep (dy > dx): loop dy + 1 times (d2 = counter)
        move.w  d5, d2
        move.w  d5, d6
        lsr.w   #1, d6                  ; err = dy / 2
.ft_loop:
        move.w  d1, d0
        not.w   d0
        btst    #0, d7
        beq.s   .ft0c
        or.w    d1, (a0)+
        bra.s   .ft1
.ft0c:  and.w   d0, (a0)+
.ft1:   btst    #1, d7
        beq.s   .ft1c
        or.w    d1, (a0)+
        bra.s   .ft2
.ft1c:  and.w   d0, (a0)+
.ft2:   btst    #2, d7
        beq.s   .ft2c
        or.w    d1, (a0)+
        bra.s   .ft3
.ft2c:  and.w   d0, (a0)+
.ft3:   btst    #3, d7
        beq.s   .ft3c
        or.w    d1, (a0)
        bra.s   .ft_step
.ft3c:  and.w   d0, (a0)
.ft_step:
        subq.l  #6, a0
        adda.w  a3, a0                  ; y += sy
        sub.w   d4, d6                  ; err -= dx
        bpl.s   .ft_next
        add.w   d5, d6                  ; err += dy
        ror.w   #1, d1                  ; x++
        bcc.s   .ft_next
        addq.l  #8, a0
.ft_next:
        dbra    d2, .ft_loop
        movem.l (sp)+, d2-d7/a2-a4
        rts

.clipped_bres:
        ; Fallback Bresenham with per-pixel clipping
        move.l  d2, d4
        sub.l   d0, d4
        moveq   #1, d6
        movea.l d6, a2
        tst.l   d4
        bpl.s   .dxpos
        neg.l   d4
        moveq   #-1, d6
        movea.l d6, a2
.dxpos:
        move.l  d3, d5
        sub.l   d1, d5
        moveq   #1, d6
        movea.l d6, a3
        tst.l   d5
        bpl.s   .dypos
        neg.l   d5
        moveq   #-1, d6
        movea.l d6, a3
.dypos:
        move.l  d4, d6
        sub.l   d5, d6
        neg.l   d5
        movea.l scr_base(pc), a1
.bloop:
        cmpi.l  #319, d0
        bhi.s   .skip_px
        cmpi.l  #199, d1
        bhi.s   .skip_px
        movem.l d0-d1, -(sp)
        mulu.w  #160, d1
        lea     0(a1, d1.l), a0
        move.w  d0, d1
        andi.w  #$fff0, d1
        lsr.w   #1, d1
        adda.w  d1, a0
        andi.w  #15, d0
        move.w  #$8000, d1
        lsr.w   d0, d1
        move.w  d1, d0
        not.w   d0
        btst    #0, d7
        beq.s   .bp0c
        or.w    d1, (a0)+
        bra.s   .bp1
.bp0c:  and.w   d0, (a0)+
.bp1:   btst    #1, d7
        beq.s   .bp1c
        or.w    d1, (a0)+
        bra.s   .bp2
.bp1c:  and.w   d0, (a0)+
.bp2:   btst    #2, d7
        beq.s   .bp2c
        or.w    d1, (a0)+
        bra.s   .bp3
.bp2c:  and.w   d0, (a0)+
.bp3:   btst    #3, d7
        beq.s   .bp3c
        or.w    d1, (a0)
        bra.s   .bpdone
.bp3c:  and.w   d0, (a0)
.bpdone:
        movem.l (sp)+, d0-d1
.skip_px:
        cmp.l   d0, d2
        bne.s   .bstep
        cmp.l   d1, d3
        beq.w   .ldone
.bstep:
        movea.l d6, a0
        adda.l  d6, a0
        cmpa.l  d5, a0
        ble.s   .no_x
        add.l   d5, d6
        add.l   a2, d0
.no_x:
        cmpa.l  d4, a0
        bge.w   .bloop
        add.l   d4, d6
        add.l   a3, d1
        bra.w   .bloop

; ----------------------------------------------------------------------------
; fast_tri / fast_quad
; ----------------------------------------------------------------------------
fast_tri:
        bsr.w   ensure_screen_init
        bne.s   .fallback
        move.w  cur_wrmode(pc), d0
        subq.w  #1, d0
        bne.s   .fallback
        move.w  cur_fint(pc), d0
        subq.w  #1, d0
        beq.s   .native
.fallback:
        link.w  a6, #$fff4
        move.w  (VAR_6F2D0-PAYLOAD_OFF)(pc), d0
        lea     payload_start(pc), a0
        adda.l  #(ORIG_TRI_OFF+10-PAYLOAD_OFF), a0
        jmp     (a0)
.native:
        movem.l d2-d7/a2-a5, -(sp)
        ; 10 regs = 40 bytes; args at 44(sp): x1(44),y1(48),x2(52),y2(56),x3(60),y3(64),col(68)
        lea     poly_pts(pc), a2
        move.w  46(sp), (a2)+
        move.w  #199, d0
        sub.w   50(sp), d0
        move.w  d0, (a2)+
        move.w  54(sp), (a2)+
        move.w  #199, d0
        sub.w   58(sp), d0
        move.w  d0, (a2)+
        move.w  62(sp), (a2)+
        move.w  #199, d0
        sub.w   66(sp), d0
        move.w  d0, (a2)+
        move.l  68(sp), d7
        moveq   #3, d6
        bsr.s   poly_fill
        movem.l (sp)+, d2-d7/a2-a5
        rts

fast_quad:
        bsr.w   ensure_screen_init
        bne.s   .fallback
        move.w  cur_wrmode(pc), d0
        subq.w  #1, d0
        bne.s   .fallback
        move.w  cur_fint(pc), d0
        subq.w  #1, d0
        beq.s   .native
.fallback:
        link.w  a6, #$fff0
        move.w  (VAR_6F2D0-PAYLOAD_OFF)(pc), d0
        lea     payload_start(pc), a0
        adda.l  #(ORIG_QUAD_OFF+10-PAYLOAD_OFF), a0
        jmp     (a0)
.native:
        movem.l d2-d7/a2-a5, -(sp)
        ; 10 regs = 40 bytes; args at 44(sp): x1(44),y1(48),...,x4(68),y4(72),col(76)
        lea     poly_pts(pc), a2
        move.w  46(sp), (a2)+
        move.w  #199, d0
        sub.w   50(sp), d0
        move.w  d0, (a2)+
        move.w  54(sp), (a2)+
        move.w  #199, d0
        sub.w   58(sp), d0
        move.w  d0, (a2)+
        move.w  62(sp), (a2)+
        move.w  #199, d0
        sub.w   66(sp), d0
        move.w  d0, (a2)+
        move.w  70(sp), (a2)+
        move.w  #199, d0
        sub.w   74(sp), d0
        move.w  d0, (a2)+
        move.l  76(sp), d7
        moveq   #4, d6
        bsr.s   poly_fill
        movem.l (sp)+, d2-d7/a2-a5
        rts

; ----------------------------------------------------------------------------
; poly_fill: d6.w = nverts (3 or 4), d7.l = vdi_color
; ----------------------------------------------------------------------------
poly_fill:
        andi.w  #15, d7
        lea     vdi_to_hw(pc), a0
        move.b  0(a0, d7.w), d7

        lea     poly_pts(pc), a2
        move.w  #32767, d4
        move.w  #-32768, d5
        move.w  d6, d0
        subq.w  #1, d0
        movea.l a2, a0
.mm_loop:
        addq.l  #2, a0
        move.w  (a0)+, d1
        cmp.w   d4, d1
        bge.s   .not_min
        move.w  d1, d4
.not_min:
        cmp.w   d5, d1
        ble.s   .not_max
        move.w  d1, d5
.not_max:
        dbra    d0, .mm_loop

        tst.w   d4
        bpl.s   .ymin_ok
        moveq   #0, d4
.ymin_ok:
        cmpi.w  #199, d5
        ble.s   .ymax_ok
        move.w  #199, d5
.ymax_ok:
        cmp.w   d4, d5
        blt.w   .pf_done

        lea     xmin_tbl(pc), a3
        lea     xmax_tbl(pc), a4
        move.w  d4, d0
        add.w   d0, d0
        lea     0(a3, d0.w), a0
        lea     0(a4, d0.w), a1
        move.w  d5, d0
        sub.w   d4, d0
        move.w  #32767, d1
        move.w  #-32768, d2
.init_loop:
        move.w  d1, (a0)+
        move.w  d2, (a1)+
        dbra    d0, .init_loop

        move.w  d6, d0
        asl.w   #2, d0
        move.l  (a2), 0(a2, d0.w)

        move.w  d6, d3
        subq.w  #1, d3
        move.l  d4, -(sp)               ; save ymin
        move.l  d5, -(sp)               ; save ymax
        move.l  d7, -(sp)               ; save hw_color
.edge_loop:
        move.w  (a2)+, d0               ; x0
        move.w  (a2)+, d1               ; y0
        move.w  (a2), d2                ; x1
        move.w  2(a2), d4               ; y1
        cmp.w   d1, d4
        bge.s   .e_ord
        exg     d0, d2
        exg     d1, d4
.e_ord:
        move.w  d4, d5
        sub.w   d1, d5                  ; dy = y1 - y0
        bne.s   .e_slope
        cmpi.w  #199, d1
        bhi.w   .e_next
        move.w  d1, d5
        add.w   d5, d5
        cmp.w   0(a3, d5.w), d0
        bge.s   .h1
        move.w  d0, 0(a3, d5.w)
.h1:    cmp.w   0(a4, d5.w), d0
        ble.s   .h2
        move.w  d0, 0(a4, d5.w)
.h2:    cmp.w   0(a3, d5.w), d2
        bge.s   .h3
        move.w  d2, 0(a3, d5.w)
.h3:    cmp.w   0(a4, d5.w), d2
        ble.w   .e_next
        move.w  d2, 0(a4, d5.w)
        bra.w   .e_next

.e_slope:
        sub.w   d0, d2                  ; dx
        moveq   #1, d7
        tst.w   d2
        bpl.s   .dx_pos
        neg.w   d2
        moveq   #-1, d7
.dx_pos:
        ; Check if edge is strictly within y in [0..199]
        tst.w   d1
        bmi.s   .clipped_edge
        cmpi.w  #199, d4
        bgt.s   .clipped_edge

        ; Fast unclipped edge: precompute a0=&xmin[y0], a1=&xmax[y0]
        move.w  d1, d6
        add.w   d6, d6
        lea     0(a3, d6.w), a0
        lea     0(a4, d6.w), a1
        move.w  d2, d4                  ; abs_dx
        move.w  d7, d2                  ; sx
        cmp.w   d5, d4
        bgt.s   .u_shallow

        ; Unclipped steep (abs_dx <= dy)
        move.w  d5, d6
        lsr.w   #1, d6
        move.w  d5, d7
.us_loop:
        cmp.w   (a0), d0
        bge.s   .us_nmin
        move.w  d0, (a0)
.us_nmin:
        cmp.w   (a1), d0
        ble.s   .us_nmax
        move.w  d0, (a1)
.us_nmax:
        addq.l  #2, a0
        addq.l  #2, a1
        sub.w   d4, d6
        bpl.s   .us_next
        add.w   d5, d6
        add.w   d2, d0
.us_next:
        dbra    d7, .us_loop
        bra.w   .e_next

.u_shallow:
        ; Unclipped shallow (abs_dx > dy)
        move.w  d4, d6
        lsr.w   #1, d6
        move.w  d4, d7
.uh_loop:
        cmp.w   (a0), d0
        bge.s   .uh_nmin
        move.w  d0, (a0)
.uh_nmin:
        cmp.w   (a1), d0
        ble.s   .uh_nmax
        move.w  d0, (a1)
.uh_nmax:
        add.w   d2, d0
        sub.w   d5, d6
        bpl.s   .uh_next
        add.w   d4, d6
        addq.l  #2, a0
        addq.l  #2, a1
.uh_next:
        dbra    d7, .uh_loop
        bra.w   .e_next

.clipped_edge:
        move.w  d2, d4
        move.w  d7, d2
        cmp.w   d5, d4
        bgt.s   .c_shallow
        move.w  d5, d6
        lsr.w   #1, d6
        move.w  d5, d7
.cs_loop:
        cmpi.w  #199, d1
        bhi.s   .cs_skip
        movea.l a3, a0
        adda.w  d1, a0
        adda.w  d1, a0
        cmp.w   (a0), d0
        bge.s   .cs_nmin
        move.w  d0, (a0)
.cs_nmin:
        movea.l a4, a1
        adda.w  d1, a1
        adda.w  d1, a1
        cmp.w   (a1), d0
        ble.s   .cs_skip
        move.w  d0, (a1)
.cs_skip:
        addq.w  #1, d1
        sub.w   d4, d6
        bpl.s   .cs_next
        add.w   d5, d6
        add.w   d2, d0
.cs_next:
        dbra    d7, .cs_loop
        bra.s   .e_next

.c_shallow:
        move.w  d4, d6
        lsr.w   #1, d6
        move.w  d4, d7
.ch_loop:
        cmpi.w  #199, d1
        bhi.s   .ch_skip
        movea.l a3, a0
        adda.w  d1, a0
        adda.w  d1, a0
        cmp.w   (a0), d0
        bge.s   .ch_nmin
        move.w  d0, (a0)
.ch_nmin:
        movea.l a4, a1
        adda.w  d1, a1
        adda.w  d1, a1
        cmp.w   (a1), d0
        ble.s   .ch_skip
        move.w  d0, (a1)
.ch_skip:
        add.w   d2, d0
        sub.w   d5, d6
        bpl.s   .ch_next
        add.w   d4, d6
        addq.w  #1, d1
.ch_next:
        dbra    d7, .ch_loop

.e_next:
        dbra    d3, .edge_loop

        move.l  (sp)+, d7               ; hw_color
        move.l  (sp)+, d5               ; ymax
        move.l  (sp)+, d4               ; ymin

        ; Precompute a5 = scr_base + ymin*160, and d4/d5 = plane_fills[hw_color]
        movea.l scr_base(pc), a5
        move.w  d4, d0
        mulu.w  #160, d0
        adda.l  d0, a5

        move.w  d5, d3
        sub.w   d4, d3                  ; count - 1
        add.w   d4, d4
        lea     xmin_tbl(pc), a3
        lea     xmax_tbl(pc), a4
        adda.w  d4, a3
        adda.w  d4, a4

        andi.w  #15, d7
        add.w   d7, d7
        add.w   d7, d7
        add.w   d7, d7
        lea     plane_fills(pc), a0
        adda.w  d7, a0
        move.l  (a0)+, d4
        move.l  (a0), d5

.emit_loop:
        move.w  (a3)+, d0               ; x0
        move.w  (a4)+, d2               ; x1
        tst.w   d0
        bpl.s   .ex0
        moveq   #0, d0
.ex0:
        cmpi.w  #319, d2
        ble.s   .ex1
        move.w  #319, d2
.ex1:
        cmp.w   d0, d2
        blt.s   .emit_next
        bsr.s   draw_hspan_row
.emit_next:
        adda.w  #160, a5
        dbra    d3, .emit_loop
.pf_done:
        rts

; ----------------------------------------------------------------------------
; draw_hspan_row: d0.w=x0 (0..319), d2.w=x1 (0..319, x0<=x1), a5=row_ptr, d4/d5=planes
; Clobbers d0-d2, d6-d7, a0-a2. Preserves d3, d4, d5, a3, a4, a5!
; ----------------------------------------------------------------------------
draw_hspan_row:
        move.w  d0, d6
        andi.w  #$fff0, d6
        lsr.w   #1, d6
        lea     0(a5, d6.w), a0         ; word ptr

        move.w  d0, d6
        lsr.w   #4, d6                  ; w0
        move.w  d2, d7
        lsr.w   #4, d7                  ; w1

        andi.w  #15, d0
        add.w   d0, d0
        lea     left_mask_tbl(pc), a1
        move.w  0(a1, d0.w), d1         ; d1 = left_mask

        andi.w  #15, d2
        add.w   d2, d2
        lea     right_mask_tbl(pc), a1
        move.w  0(a1, d2.w), d0         ; d0 = right_mask

        sub.w   d6, d7                  ; w1 - w0
        bne.s   .multi_word

        ; Single word
        and.w   d0, d1
        move.w  d1, d2
        not.w   d2
        swap    d4
        move.w  (a0), d6
        and.w   d2, d6
        move.w  d4, d0
        and.w   d1, d0
        or.w    d0, d6
        move.w  d6, (a0)+
        swap    d4
        move.w  (a0), d6
        and.w   d2, d6
        move.w  d4, d0
        and.w   d1, d0
        or.w    d0, d6
        move.w  d6, (a0)+
        swap    d5
        move.w  (a0), d6
        and.w   d2, d6
        move.w  d5, d0
        and.w   d1, d0
        or.w    d0, d6
        move.w  d6, (a0)+
        swap    d5
        move.w  (a0), d6
        and.w   d2, d6
        move.w  d5, d0
        and.w   d1, d0
        or.w    d0, d6
        move.w  d6, (a0)+
        rts

.multi_word:
        move.w  d0, -(sp)               ; save right_mask
        move.w  d1, d2
        not.w   d2
        swap    d4
        move.w  (a0), d6
        and.w   d2, d6
        move.w  d4, d0
        and.w   d1, d0
        or.w    d0, d6
        move.w  d6, (a0)+
        swap    d4
        move.w  (a0), d6
        and.w   d2, d6
        move.w  d4, d0
        and.w   d1, d0
        or.w    d0, d6
        move.w  d6, (a0)+
        swap    d5
        move.w  (a0), d6
        and.w   d2, d6
        move.w  d5, d0
        and.w   d1, d0
        or.w    d0, d6
        move.w  d6, (a0)+
        swap    d5
        move.w  (a0), d6
        and.w   d2, d6
        move.w  d5, d0
        and.w   d1, d0
        or.w    d0, d6
        move.w  d6, (a0)+

        subq.w  #2, d7
        bmi.s   .right_word
.mid_loop:
        move.l  d4, (a0)+
        move.l  d5, (a0)+
        dbra    d7, .mid_loop

.right_word:
        move.w  (sp)+, d1               ; right_mask
        move.w  d1, d2
        not.w   d2
        swap    d4
        move.w  (a0), d6
        and.w   d2, d6
        move.w  d4, d0
        and.w   d1, d0
        or.w    d0, d6
        move.w  d6, (a0)+
        swap    d4
        move.w  (a0), d6
        and.w   d2, d6
        move.w  d4, d0
        and.w   d1, d0
        or.w    d0, d6
        move.w  d6, (a0)+
        swap    d5
        move.w  (a0), d6
        and.w   d2, d6
        move.w  d5, d0
        and.w   d1, d0
        or.w    d0, d6
        move.w  d6, (a0)+
        swap    d5
        move.w  (a0), d6
        and.w   d2, d6
        move.w  d5, d0
        and.w   d1, d0
        or.w    d0, d6
        move.w  d6, (a0)+
        rts

; ============================================================================
; Data & Tables
; ============================================================================
        even
s13068_bx:      dc.w    0
s13068_by:      dc.w    0
cur_wrmode:     dc.w    1
cur_ltype:      dc.w    1
cur_fint:       dc.w    1
scr_inited:     dc.b    0
cache_inited:   dc.b    0
has_blitter:    dc.b    0
cache_valid:    dc.b    0
render_phase:   dc.b    0
                even
scr_rez:        dc.w    0
scr_base:       dc.l    0
real_scr_base:  dc.l    0
terrain_cache_ptr: dc.l 0
cache_vx:       dc.l    -1
cache_vy:       dc.l    -1
cache_dir:      dc.l    -1
cache_mode:     dc.l    -1

vdi_to_hw:
        dc.b    0, 15, 1, 2, 4, 6, 3, 5, 7, 8, 9, 10, 12, 14, 11, 13
        even

bit_tbl:
        dc.w    $8000,$4000,$2000,$1000,$0800,$0400,$0200,$0100
        dc.w    $0080,$0040,$0020,$0010,$0008,$0004,$0002,$0001

left_mask_tbl:
        dc.w    $ffff,$7fff,$3fff,$1fff,$0fff,$07ff,$03ff,$01ff
        dc.w    $00ff,$007f,$003f,$001f,$000f,$0007,$0003,$0001

right_mask_tbl:
        dc.w    $8000,$c000,$e000,$f000,$f800,$fc00,$fe00,$ff00
        dc.w    $ff80,$ffc0,$ffe0,$fff0,$fff8,$fffc,$fffe,$ffff

plane_fills:
        dc.w    $0000,$0000,$0000,$0000  ; 0
        dc.w    $ffff,$0000,$0000,$0000  ; 1
        dc.w    $0000,$ffff,$0000,$0000  ; 2
        dc.w    $ffff,$ffff,$0000,$0000  ; 3
        dc.w    $0000,$0000,$ffff,$0000  ; 4
        dc.w    $ffff,$0000,$ffff,$0000  ; 5
        dc.w    $0000,$ffff,$ffff,$0000  ; 6
        dc.w    $ffff,$ffff,$ffff,$0000  ; 7
        dc.w    $0000,$0000,$0000,$ffff  ; 8
        dc.w    $ffff,$0000,$0000,$ffff  ; 9
        dc.w    $0000,$ffff,$0000,$ffff  ; 10
        dc.w    $ffff,$ffff,$0000,$ffff  ; 11
        dc.w    $0000,$0000,$ffff,$ffff  ; 12
        dc.w    $ffff,$0000,$ffff,$ffff  ; 13
        dc.w    $0000,$ffff,$ffff,$ffff  ; 14
        dc.w    $ffff,$ffff,$ffff,$ffff  ; 15

poly_pts:       ds.w    10
xmin_tbl:       ds.w    200
xmax_tbl:       ds.w    200
        even
        include "austerlitz_ui.s"
        even
terrain_cache_bss:
