; F-19 Stealth Fighter — Milestone 5 Pure-RAM AI RCS Hook & 12 x $2402 Stubs
; Resides at $0b4cf8..$0b4df7 (immediately after 1,080 B 30-entry AC table at $0b48c0..$0b4cf7).
; Zero direct hardware register writes.

        org     $0b4cf8

fn_rcs_hook:
        move.w  $02d540.l,d0
        tst.w   $5b00.w
        beq.s   .rh_rts
        asr.w   #1,d0
.rh_rts:
        rts

ac_a1_add_d0:   lea     $0b48c0.l,a1
                adda.w  d0,a1
                rts
ac_a2_lea_d0:   lea     $0b48c0.l,a2
                lea     0(a2,d0.w),a2
                rts
ac_a1_m3098:    lea     $0b48c0.l,a1
                move.w  $3098.w,d0
                rts
ac_a2_add_d0:   lea     $0b48c0.l,a2
                adda.w  d0,a2
                rts
ac_a1_a2_d0:    lea     $0b48c0.l,a1
                lea     0(a1,d0.w),a2
                rts
ac_a1_w1e_d6:   lea     $0b48c0.l,a1
                move.w  $1e(a1,d6.w),d6
                rts
ac_a2_w1e_d0:   lea     $0b48c0.l,a2
                move.w  $1e(a2,d0.w),d0
                rts
ac_a1_a0_d0:    lea     $0b48c0.l,a1
                lea     0(a1,d0.w),a0
                rts
ac_a1_w1e_d0:   lea     $0b48c0.l,a1
                move.w  $1e(a1,d0.w),d0
                rts
ac_a1_mv_d7:    lea     $0b48c0.l,a1
                move.w  d7,d0
                rts
ac_a3_add_d7:   lea     $0b48c0.l,a3
                adda.w  d7,a3
                rts
ac_a2_w1b8_a0:  lea     $0b48c0.l,a2
                move.w  $1b8(a0),d2
                rts
fn_site_at_hook:
                tst.b   (a0)
                beq.s   .sa_rts
                lea     $02d5aa.l,a2
                jmp     $0000e98a.l
.sa_rts:        rts

fn_ai_takeoff_pitch:
                move.l  d0,-(a7)
                move.l  #$00000800,d0
                divu.w  $5b42.w,d0
                add.w   d0,$168(a0)
                move.l  (a7)+,d0
                rts

fn_ai_takeoff_accel:
                moveq   #$28,d0
                divu.w  $5b42.w,d0
                tst.w   d0
                bne.s   .ta_ok
                moveq   #1,d0
.ta_ok:         add.w   d0,$208(a0)
                rts

fn_ai_land_decel:
                moveq   #$3c,d0
                divu.w  $5b42.w,d0
                tst.w   d0
                bne.s   .ld_ok
                moveq   #1,d0
.ld_ok:         sub.w   d0,$208(a0)
                rts
ac_stubs_end:
