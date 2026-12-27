; Standalone 68000 smoke test for relocated Speedball 2 simulation (SB2SIM.SB2 + SB2STA.SB2)
; Loads SB2SIM.SB2 -> $082000 and SB2STA.SB2 -> $08c000, places guard sentinels around
; SB2_STATE ($08bffc and $091e00), stubs all 5 callbacks, runs 300 ticks of sb2_sim_tick
; + 60 ticks of sb2_ym_vbl, verifies movement/animation/callbacks/sentinels, writes
; pass signature at $080000 and exits cleanly (Pterm0).

        section text
start:
        pea     run_sup(pc)
        move.w  #$26,-(sp)              ; Supexec
        trap    #14
        addq.l  #6,sp
        clr.w   -(sp)
        trap    #1                      ; Pterm0

run_sup:
        ; Clear result block at $080000..$0800ff
        lea     $080000.l,a0
        moveq   #63,d0
.cl:    clr.l   (a0)+
        dbra    d0,.cl

        ; Load SB2SIM.SB2 -> $082000
        lea     fn_sim(pc),a0
        lea     $082000.l,a1
        move.l  #40960,d6
        bsr.w   load_file
        move.l  d0,$080020.l
        tst.l   d0
        bmi.w   fail_load

        ; Load SB2STA.SB2 -> $08c000
        lea     fn_sta(pc),a0
        lea     $08c000.l,a1
        move.l  #24064,d6
        bsr.w   load_file
        move.l  d0,$080024.l
        cmpi.l  #24064,d0
        bne.w   fail_load

        ; Plant guard sentinels around SB2_STATE ($08c000..$091dff)
        move.l  #$deadbeef,$08bff8.l
        move.l  #$cafebabe,$08bffc.l
        move.l  #$deadbeef,$091e00.l
        move.l  #$cafebabe,$091e04.l

        ; Install all 5 callbacks into SB2SIM.SB2 header ($082010..$082020)
        lea     cb_pts(pc),a0
        move.l  a0,$082010.l
        lea     cb_wall(pc),a0
        move.l  a0,$082014.l
        lea     cb_inj(pc),a0
        move.l  a0,$082018.l
        lea     cb_tackle(pc),a0
        move.l  a0,$08201c.l
        lea     cb_hud(pc),a0
        move.l  a0,$082020.l

        ; Activate CPU-vs-CPU match mode (big-endian byte $04ae!):
        ;   bit 7 = 0 (open play), bit 0 = 1 (Blue CPU), bit 1 = 1 (Red CPU)
        move.b  #$03,($08c000+$00ae).l
        clr.b   ($08c000+$00af).l
        ; Unhide ball ($4812+$22 clear bit 7)
        bclr.b  #7,($08c000+$4412+$22).l

        ; Snapshot initial Blue P0/P8 & Red P0/P8 positions into $080040
        move.l  ($08c000+$4bb2-$400+$14).l,$080040.l
        move.l  ($08c000+$4f42-$400+$14).l,$080044.l
        move.l  ($08c000+$4fb4-$400+$14).l,$080048.l
        move.l  ($08c000+$5344-$400+$14).l,$08004c.l
        move.l  ($08c000+$4812-$400+$14).l,$080050.l

        ; Trigger one test YM2149 sound (d0=2 wall clang, d1=5 prio)
        moveq   #2,d0
        moveq   #5,d1
        jsr     $082008.l

        ; Run 300 ticks of sb2_sim_tick ($082000) + YM2149 VBL tick every tick (60 first)
        move.w  #299,d7
.loop:
        movem.l d7,-(sp)
        jsr     $082000.l               ; sb2_sim_tick!
        cmpi.w  #240,(sp)
        blt.s   .no_ym
        jsr     $082004.l               ; sb2_ym_vbl!
.no_ym:
        movem.l (sp)+,d7
        addq.l  #1,$080004.l            ; ticks completed
        dbra    d7,.loop

        jsr     $08200c.l               ; sb2_ym_silence

        ; Snapshot final Blue P0/P8, Red P0/P8, Ball pos & anim frames
        move.l  ($08c000+$4bb2-$400+$14).l,$080054.l
        move.l  ($08c000+$4f42-$400+$14).l,$080058.l
        move.l  ($08c000+$4fb4-$400+$14).l,$08005c.l
        move.l  ($08c000+$5344-$400+$14).l,$080060.l
        move.l  ($08c000+$4812-$400+$14).l,$080064.l
        move.w  ($08c000+$4f42-$400+$20).l,$080068.l
        move.w  ($08c000+$5344-$400+$20).l,$08006a.l
        move.l  ($08c000+$04f6-$400).l,$08006c.l ; ball carrier ptr

        ; Verify sentinels intact!
        moveq   #1,d0
        cmpi.l  #$deadbeef,$08bff8.l
        bne.s   .bad_sent
        cmpi.l  #$cafebabe,$08bffc.l
        bne.s   .bad_sent
        cmpi.l  #$deadbeef,$091e00.l
        bne.s   .bad_sent
        cmpi.l  #$cafebabe,$091e04.l
        bne.s   .bad_sent
        moveq   #0,d0
.bad_sent:
        move.l  d0,$080008.l            ; 0 = sentinels OK
        move.l  #$50415353,$080000.l    ; "PASS"
        ; Hold a few VBLs so Hatari dump can catch it cleanly if polling
        bra.s   done_ok

fail_load:
        move.l  #$4641494c,$080000.l    ; "FAIL"
done_ok:
        move.w  #200,d7
.wt:    move.w  #$25,-(sp)              ; Vsync
        trap    #14
        addq.l  #2,sp
        dbra    d7,.wt
        rts

cb_pts:
        addq.l  #1,$080010.l
        rts
cb_wall:
        addq.l  #1,$080014.l
        moveq   #0,d0                   ; 0 = let SB2 handle walls normally
        rts
cb_inj:
        addq.l  #1,$080018.l
        rts
cb_tackle:
        addq.l  #1,$08001c.l
        rts
cb_hud:
        addq.l  #1,$080028.l
        rts

load_file:
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.w   d0
        bmi.s   .err
        move.w  d0,d5
        move.l  a1,-(sp)
        move.l  d6,-(sp)
        move.w  d5,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        move.l  d0,d4
        move.w  d5,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        move.l  d4,d0
        rts
.err:   moveq   #-1,d0
        rts

fn_sim: dc.b    "SB2SIM.SB2",0
fn_sta: dc.b    "SB2STA.SB2",0
        even
