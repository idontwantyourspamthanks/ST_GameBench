Kick Off 2 + World Cup 90 — Atari STE Enhanced (v1.1.1)
enhanced by dad_prg v1.1.1

What's New in v1.1.1:
- Fixed a 4 MB boot crash (static white screen / bombs right after PP loading
  text) when large resident hard-disk drivers, ACCs, or AUTO\ TSRs pushed
  HAGA's relocated D15RH.FIC down into the $300100 KRD cache buffer. Moved the
  4 MB whole-image cache to $280100 ($280100-$2C903A), adding +256 KB of
  resident low-RAM headroom (~480 KB total) while keeping full whole-image
  caching on ACSI/SD and full TT 030 / Falcon 030 compatibility.

What's New in v1.1.0:
- Separate 1 MB floppy only: Fixed 50 Hz, KO2LOW.STE and double buffering.
- 1 MB starts with radar off. Press D to toggle it and X to change scale.
- Main floppy, HD and VHD: 2 MB required for enhanced play. 1 MB runs Classic ST.
- Main edition only. Press H during play to toggle 50/60 Hz. Frame rate varies with load.
- Both editions drain queued keyboard input after menu transitions.
- Hardware and long-match testing still in progress. Keep your old disk.

What's New in v1.0.9:
- Preserved current 50 Hz / 60 Hz refresh rate when entering a match
  instead of forcing 50 Hz ('H' still toggles 50/60 Hz live in-match).
- Fixed SELECT CORNER cursor (#636) to XOR planes 0..2 instead of masked
  overwrite, keeping the selected direction arrow visible.
- Fixed top-edge sprite clipping (-15 <= scr_y < 0) so corner takers near
  the top ad hoarding remain visible before and during the run-in.

What's New in v1.0.8:
- Fixed left-side corner overlay leaving the 96x96 box stamped on the pitch
  (DB_TX invalidation uses -100 so |d2 - DB_TX| > 3 always triggers full redraw).
- Fixed title-screen credit line wrapping past x=320 onto the top-left corner.

What's New in v1.0.7:
- Fixed black screen flash when dismissing the "SELECT CORNER" interface by
  invalidating only the affected ring buffers instead of clearing all rings.

What's New in v1.0.6:
- Fixed the missing in-match "SELECT CORNER" interface (CORNSEL1/2.IFF + cursor
  sprite #636) by rendering it onto the STE triple-buffered pitch ring buffer.

What's New in v1.0.5:
- Neutralized all 3 remaining hidden KO2 anti-tamper checksum traps ($014956,
  $015c62, $019918) and switched the Blitter column mirror to shared-bus ($80)
  with BUSY polling.

What's New in v1.0.4:
- Fixed swapped Home/Away colours on the transparent radar dots and bottom HUD.

What's New (2 MB+ Atari STE / Mega STE)
- 50/60 Hz Triple-Buffered STE Hardware-Scrolled Amiga Pitch Engine:
  * Authentic 12-bit STE palettes and 16x16 tiled Amiga pitches for all 4
    pitch conditions (Normal, Wet, Soggy, Artificial — AMIGAP0..3.BIN).
  * 160 KB pre-trimmed & masked 4bpp sprite cache for zero-flicker players/ball.
  * 160 KB 5-scale transparent vector radar + NFSR Blitter HUD.
  * Preserves current refresh (press 'H' in-match to toggle 50/60 Hz).
- 17-Sample Atari STE DMA Audio (6,258 Hz mono 8-bit PCM from Amiga Kick Off 2).
- Automatic Classic ST Fallback & 68030 / TT / Falcon Support:
  * Plain 68000 ST and Atari TT 030 (TOS 3.06, 4 MB, no Blitter) run untouched
    Classic ST mode automatically.
  * Atari Falcon 030 (TOS 4.02, 14 MB, RGB & VGA) auto-switches VIDEL to
    ST-Low, routes DMA audio via the Falcon crossbar ($ff8930/$ff8937), flushes
    68030 I+D caches cleanly, and runs the full Enhanced KO2STE.STE engine.
- HAGA Hard-Disk Loader Fixes:
  * Removed grey fade on saves/loads (pp_nofade).
  * 4 MB whole-file cache (pp_bigram_cache), 32-bit-clean RAM clamp,
    68030-clean D15RF/D15RH exception vectors, and HAGA PMMU bypass on TOS 3/4.
