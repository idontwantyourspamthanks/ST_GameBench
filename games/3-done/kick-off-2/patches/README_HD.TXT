Kick Off 2 + World Cup 90 — Atari STE Enhanced (v1.0.5)
enhanced by dad_prg v1.0.5

What's New in v1.0.5:
- Neutralized all 3 remaining hidden KO2 anti-tamper checksum traps ($014956,
  $015c62, $019918) and switched the Blitter column mirror to shared-bus ($80)
  with BUSY polling.

What's New in v1.0.4:
- Fixed swapped Home/Away colours on the transparent radar dots and bottom HUD.

What's New (2 MB+ Atari STE / Mega STE)
- 50/60 FPS Triple-Buffered STE Hardware-Scrolled Amiga Pitch Engine:
  * Authentic 12-bit STE palettes and 16x16 tiled Amiga pitches for all 4
    pitch conditions (Normal, Wet, Soggy, Artificial — AMIGAP0..3.BIN).
  * 160 KB pre-trimmed & masked 4bpp sprite cache for zero-flicker players/ball.
  * 160 KB 5-scale transparent vector radar + NFSR Blitter HUD.
  * Automatic 50 Hz PAL match mode (press 'H' in-match to toggle 50/60 Hz).
- 17-Sample Atari STE DMA Audio (6,258 Hz mono 8-bit PCM from Amiga Kick Off 2).
- Automatic Classic ST Fallback:
  * Plain 68000 ST or 1 MB machines automatically run untouched Classic ST mode.
- HAGA Hard-Disk Loader Fixes:
  * Removed grey fade on saves/loads (pp_nofade).
  * Safe >= 4 MB chunked cache (pp_bigram_cache) and 32-bit-clean RAM clamp.
