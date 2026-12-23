; name: pp_bigram_cache
; default: yes
; image: HAGA
; edit: $3228 2412b3c26f0a24896006
; doc: Keeps PP's HAGA 4 MB whole-image disk cache at $280100 on 68000 ST/STE/Mega STE (clear of payload at $B2700, himem $100000-$1C7FFF, and resident ACSI/TOS/ACC drivers); 68020+ stays at $300100.
; note: Keeps PP's HAGA 4 MB whole-image disk cache clear of the payload on 68000 machines (ST, STE, Mega ST/STE) with >= 4 MB RAM.
; note: Without it HAGA's init (HAGA+$3122) puts the 4 MB whole-image buffer at $81000..: RUNME then Freads the whole MS1 (286,507 B) / MS2 (772,096 B)
; note: over $81000-$13D7FF, overwriting the patch payload at $B2700.  Replacing the 10-byte 68000 branch at HAGA+$3228..$3231 with
; note: `move.l #$280100,(a2); bra.b $3238; nop` uses $280100 ($280100-$33C900) on 68000 >= 4 MB, avoiding the payload ($B2700-$E2BFF), 2 MB+ himem
; note: ($100000-$1C7FFF), and HAGA's TOS snapshot ($3D89B4 / $3CD8BC) even with large resident ACSI/TOS/ACC drivers on real 4 MB hardware,
; note: while leaving HAGA+$3232 ($300100) untouched for 68020+ TT/Falcon (avoids the +$200000 shift to $480100 observed on 14 MB Falcon).
        org     HB+$3228
        move.l  #$280100,(a2)
        bra.b   HB+$3238
        nop
