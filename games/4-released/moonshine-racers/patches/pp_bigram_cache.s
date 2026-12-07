; name: pp_bigram_cache
; default: yes
; image: HAGA
; edit: $3228 2412
; doc: Keeps PP's HAGA 4 MB whole-image disk cache at $300100 on 68000 ST/STE/Mega STE (clear of the payload at $B2700 and himem $100000-$1C7FFF).
; note: Keeps PP's HAGA 4 MB whole-image disk cache clear of the payload on 68000 machines (ST, STE, Mega ST/STE) with >= 4 MB RAM.
; note: Without it HAGA's init (HAGA+$3122) puts the 4 MB whole-image buffer at $81000..: RUNME then Freads the whole MS1 (286,507 B) / MS2 (772,096 B)
; note: over $81000-$13D7FF, overwriting the patch payload at $B2700.  Routing HAGA+$3228 (`move.l (a2),d2`, 24 12) to `bra.b $3232` (60 08) uses
; note: PP's own 68020+ whole-image address $300100 ($300100-$3BC900), avoiding both the payload ($B2700-$E2BFF), 2 MB+ himem ($100000-$1C7FFF),
; note: and HAGA's TOS snapshot ($3D89B4 / $3CD8BC), while preserving fast single-read loading on 4 MB real hardware (no 200 KB chunk thrashing).
        org     HB+$3228
        bra.b   HB+$3232
