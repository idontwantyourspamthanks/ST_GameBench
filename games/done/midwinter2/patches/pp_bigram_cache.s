; name: pp_bigram_cache
; default: yes
; image: HAGA
; edit: $3228 2412
; note: fixes the hang at the orange "Flames of Freedom" title on 68000 machines (ST, STE,
; note: Mega STE) with >= 4 MB RAM. Evidence and test log: work/notes/bigram.md.
; note:
; note: Bug. PP's HAGA init routine (entry 13, HAGA+$3122, called once by RUNME) fills the 10-byte
; note:   cache record at HAGA+$3274 {buf.l = $81000, chunk.l = $30D40, flag.b}, which RUNME copies
; note:   into the low-RAM stub's cache descriptor ($3C4/$3C8/$3CC). With RAM code d1 >= 8
; note:   (HAGA+$87 = ST-RAM / 512 KB, i.e. >= 4 MB) the routine switches to "whole image" mode:
; note:   chunk := $B4000 (the 737280-byte FFA/FFB/FFC image), flag := $ff, and buf := max($81000,
; note:   a1) on a 68000, or $300100 when a 68020+ is present (HAGA+$88 != 0, TT/Falcon). The $200
; note:   stub then Freads the WHOLE image to $81000..$135000 on every cache miss, which zeroes
; note:   our payload at $B3000-$B4EFF (and then the game returns into zeros: hang).
; note:   Below 4 MB the record keeps its defaults: 200000-byte chunks, $81000..$B1D40.
; note:
; note: Original code (HAGA offsets):
; note:   $321c cmp.b #8,d1 ; $3220 bcs.b $3254          RAM < 4 MB: keep default record
; note:   $3222 move.b $88(pc),d2 ; $3226 bne.b $3232    68020+: buf := $300100
; note:   $3228 move.l (a2),d2 ; cmpa.l d2,a1 ; ble ; move.l a1,(a2)   68000: buf := max($81000,a1)
; note:   $3232 move.l #$300100,(a2)
; note:   $3238 move.l a0,4(a2) (chunk := image size) ; st.b 8(a2) (flag) ; ... ; $326e rts
; note:   $3254 d2 := HAGA+$83 (machine type, 5 = TT) -> TT-only record, else falls to $326e
; note:
; note: Change: the 68000 branch of the whole-image block (first instruction at $3228,
; note:   `move.l (a2),d2`) becomes `bra.b $3232`, i.e. 68000 machines with >= 4 MB
; note:   use PP's $300100 whole-image cache ($300100-$3B4100 for 720 KB FFA-FFE images),
; note:   clear of the payload at $B3000-$B9FFF and HAGA's TOS snapshot ($3CD8BC /
; note:   $3D89B4), avoiding 200 KB chunk thrashing and audio stalls on real hardware.
        org     HB+$3228
        bra.b   HB+$3232
