# Fixed bug: the v1.1 main menu flickers (fixed 2026-11-29)

While recording promo footage (`~/Videos/AtariST/populous2-promo/raw/menu_v11.avi`), the v1.1 HD release (`build/dist/POPS2`) was cold-booted
on an STE (2 MB, TOS 1.62, 8 MHz, 50 Hz) and left idle on the stone-framed main menu. The displayed frame alternated between the full menu and a
mostly black frame that held only the menu text box (with the pointer). Frames 100-103 of that clip: black/box, full, full, black/box, as
`populous2-promo/work/menu_flicker.png` shows.

Measured over the first 8 s, with the picture scaled to 64x40 grey: mean brightness swung between 6 and 85, and 266 of 400 frames differed from
the previous one by more than 3 grey levels. The original (`originals/POPUL2`, `raw/menu_og.avi`) recorded the same way gave 0 of 400
(constant 85).

## Root cause

Confirmed: `pop2_triple` hooked `$1bfe` globally (all 15 callers). The main menu setup (`$15314-$15332`) and `pop2_credit` draw the stone frame and credit line only into the game's two screen buffers (`$392dc`, `$392e0`), while the menu loop redraws only the text box each pass. On 2 MB+ machines (`$42e > $100000`), `$1bfe` rotated the third buffer (`$90000`, all zeroes) into `$392e0` every 3rd flip.

## Fix applied (2026-11-29)

Restricted triple buffering to the in-game play loop only:
- `patches/pop2_tick_flip.s`: sets `TPLAY` (`PB+$17f0+12`) around the play loop's `jsr $1bfe.l` (`$1278c`).
- `patches/pop2_triple.s`: falls back to normal 2-buffer swapping (`.dbl`) whenever `TPLAY == 0` (all 14 non-play callers of `$1bfe`).
- `patches/pop2_triple_w.s`: skips the `$1bf4` VBL spin only for the play loop's caller (`$12548`, return address `$1254e`); all other callers run the original VBL wait.

Verification:
- Cold boot `build/dist/POPS2` (STE, 2 MB, TOS 1.62, 8 MHz, 50 Hz), 8 s idle on main menu: **0 / 400** frames with brightness diff > 3 (constant 47.5; `T` block stays zero on menu).
- `busy1.sav` (2 MB STE) with full v1.1 live set: `P2T3` activates in-game and rotates `$90000` as intended.
- `tools/package.sh` (both normal + ICS bases, `check_floppy.py` PASS) and `tools/make_game_vhds.py populous-2` rebuilt cleanly.
