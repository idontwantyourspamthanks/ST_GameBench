F-19 Stealth Fighter - Atari ST/STE Enhanced (v1.0)
enhanced by dad_prg v1.0

Requirements:
- 1 MB+ RAM (unified build runs identically from 1 MB through 14 MB)
- Atari ST, STE, Mega STE, TT 030, or Falcon 030
- Hard disk, CF, SD, UltraSatan, ACSI2STM, MiSTer, or Hatari
  (launch RUNME.TOS from the F19SF\ folder; Falcon 030 has no ACSI port,
  so copy F19SF\ to IDE/SCSI/CF instead of using the ACSI .vhd image)

What's Included in v1.0:
- Unified 1 MB-14 MB Memory Map ($0a2000..$0dafff):
  * Leaves 148 KB ($0db000..$0fffff) clear at the top of 1 MB RAM for
    HAGA, TOS, and resident hard-disk drivers (such as HDDRIVER.SYS).
  * 1 MB F23 sliding cache trimmed to 132 KB ($081000..$0a1fff); shared
    carrier battle group kit (F19CAR) resides at $0a2000..$0a3fff.
  * 68000 and 68020+ (TT) 4 MB whole-image F23 caches moved to $280100.
- Full 9-Theater Amiga F-117A Campaign (all RAM sizes 1 MB-14 MB):
  * Libya, Persian Gulf, North Cape, Central Europe, plus Vietnam,
    Middle East, Desert Storm, Cuba, and Korea.
  * 82-entry Amiga mission generator and briefing orders, +12 px aligned
    plane-separated PackBits briefing maps, and full-height 128x68
    thumbnails streamed on demand from FILES\F23 into shared scratch RAM.
- Amiga F-117A Audio Suite (STE / Mega STE / Falcon 030 DMA audio;
  automatic YM2149 fallback on plain ST and TT 030):
  * 4-channel stereo 12.5 kHz OctaMED title & menu soundtrack (F19MUS).
  * 6.25 kHz (STE/Mega STE) / 12.5 kHz (Falcon) mono flight jet engine
    loops, 9-slot F-117A SFX mixer, and UI click (F19SFX).
  * BERR-guarded LMC1992 STE Microwire and Falcon 030 crossbar init.
- Amiga F-117A 3D Model Pack (F19MOD + F19CAM):
  * Flyable F-117A Nighthawk (clean, gear-down, delta shadow).
  * Enemy MiG-29, Su-27, MiG-23, Mirage, and MiG-21 3D models.
- True Tilted Horizon-Parallel Sky Gradient & 32-Color STE Cockpit Split:
  * 5-band dithered sky gradient locked to the exact 3D ground horizon
    across all pitch/bank/inverted attitudes, with 12-bit day/night
    palettes for all 9 theaters and an exact y=108 Timer-B cockpit split
    on STE, Mega STE, and Falcon 030 (stock palette on plain ST/TT).
- Amiga F-117A Enemy AI, Balance & 29-Aircraft Roster:
  * Escort AI, patrol waypoint Y, and enemy Y_32 unpack fixes.
  * Halved enemy terrain-avoidance cadence, fixed-skill dogfight BFM
    table, rebalanced SA-12, training-mode RCS halving, and 30x36 B
    extended aircraft table.
- In-Flight Pause Configuration Menu (press P or Alt+P in flight):
  * Controls: Up/Down move, Left/Right/Space/Return change, P/Esc resume.
  * 8 live toggles: AUDIO LEVEL, JET ENGINE, MFD UPDATE (1X/2X/4X),
    3D PROJECTION (EXACT/LUT), AIRCRAFT (F-117A/F-19),
    STE 32-COL (+SKY/ON/OFF), DETAIL LEVEL, and SENSITIVITY.
- Pure-68000 Speedups & Multi-Machine Compatibility:
  * Exact fast paths for polygon span fill, edge scan, 3x3 matrix
    transforms, terrain accumulation, point projection, and MFD radar.
  * Falcon 030 auto ST-Low VIDEL mode (RGB & VGA), Falcon-safe split
    movep.w YM2149 writes (preserving PSG reg 7 bits 6+7), cookie-free
    68030 I+D cache flush, 60 Hz NTSC clock fix ($32 -> $3c), and
    Mega STE 16 KB cache safety (Blitter disabled).
  * PP HAGA hotkeys retained: NumPad * exits to Desktop,
    NumPad / saves gamestate to GS00.TOS.
  * Aircraft Identification Exam always accepts any selection as
    "Correct Identification" (no manual lookup or C trainer key required).
  * Fixed carrier battle group 3D models, deck height/offsets, Middle
    East biome mapping, Kuwait site model slots, and carrier mission
    order text across all 5 Amiga F-117A theaters.

See README.TXT and LOG.TXT for original PP hard-disk conversion notes.
