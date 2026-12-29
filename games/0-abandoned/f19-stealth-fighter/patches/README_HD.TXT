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
  * 2-channel stereo 6.25 kHz (STE/Mega STE) / 12.5 kHz (Falcon) flight
    audio mixer (F19SFX): centered jet engine loops, directional stereo
    RWR/SAM missile-alarm panning (slot 3 panned L/R by live threat
    bearing relative to heading), corrected 9-slot F-117A SFX mapping
    (0=cannon AM[21], 1=firemissile, 2=stall AM[18], 3=missile alarm
    AM[17], 4=flaps/gear AM[12], 5=chaff/flare AM[26], 6=touchdown
    AM[16], 7=explosion, 8=cam shutter AM[19]), plus introbeep UI click
    (slot 11). Fixed looping SFX $716c lockout that blocked missile launch.
  * BERR-guarded LMC1992 STE Microwire and Falcon 030 crossbar init.
- Amiga F-117A 3D Model Pack (F19MOD + F19CAM + F23):
  * Flyable F-117A Nighthawk (clean, gear-down, delta shadow).
  * Enemy MiG-29, Su-27, MiG-23, Mirage, and MiG-21 3D models, plus
    ex1wreck.sbn explosion wreckage (F19MOD).
  * 6 F23 aircraft slots upgraded in-place from alt/f117a/ .SBNs:
    MiG-25, F-14, An-72, F-16, A-50 Mainstay, and F-5E.
- FLIR Night-Vision Mode & Tactical Threat/Missile Cam (in flight):
  * Press F (or Pause Menu row 8) to cycle FLIR thermal viewport palette
    above y=108 only: OFF / GREEN / AMBER (0 extra CPU per frame).
  * Press T to cycle Missile/Threat Cam -> Reverse Threat Cam -> Cockpit.
- STE JagPad & Analog Paddle Controls (BERR-guarded probe):
  * Auto-detects $ff9202 on STE / Mega STE / Falcon 030 (safe on ST/TT).
  * Supports JagPad D-pad + Fire B/C/Option/Pause hotkeys and Analog
    Paddle ($ff9211/$ff9213), selectable via Pause Menu row 9:
    STD / JAGPAD / PADDLE.
- Solid 12-bit STE Viewport Sky & 32-Color STE Cockpit Split:
  * Crisp solid 12-bit STE day/night palettes for all 9 theaters (no
    PC-style dithered horizon bands) with an exact y=108 Timer-B cockpit
    split on STE, Mega STE, and Falcon 030 (stock palette on plain ST/TT).
- Amiga F-117A Enemy AI, Balance & 29-Aircraft Roster:
  * Escort AI, patrol waypoint Y, and enemy Y_32 unpack fixes.
  * Halved enemy terrain-avoidance cadence, fixed-skill dogfight BFM
    table, rebalanced SA-12, training-mode RCS halving, and 30x36 B
    extended aircraft table.
- In-Flight Pause Configuration Menu (press P or Alt+P in flight):
  * Controls: Up/Down move, Left/Right/Space/Return change, P/Esc resume.
  * 10 live toggles: AUDIO LEVEL, JET ENGINE, MFD UPDATE (1X/2X/4X),
    3D PROJECTION (EXACT/LUT), AIRCRAFT (F-117A/F-19),
    STE 32-COL (ON/OFF), DETAIL LEVEL, SENSITIVITY,
    FLIR VIEW (OFF/GREEN/AMBER), and STE CTRL (STD/JAGPAD/PADDLE).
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
  * Fixed Disk C debriefing/crash loading on HD/VHD (no "Please insert
    F19 disk C" prompt), Cuba GENERATING MISSION out-of-bounds target
    model mapping, and added a live progress bar with animated white
    scanner pip under GENERATING MISSION (F1A_FILL_BOX d7 save fix).
  * Sped up mission generation ~40x with a single-pass stack-buffered
    mission picker (F19CAM fn_pick_missions_fast) that skips forbidden
    Secondary mission types (5..8) and bails early on empty Primary
    matches; redirected OV0 $02386c to the extended 82-entry table.
  * Fixed inverted altitude-RCS formula (F23 $02cb1e) to match Amiga
    F-117A ((alt/3)*(conflict+1) instead of alt/(3*(conflict+1))),
    fixed SAM upgrade table stride (OV0 $023e98/$023ea6: lsl.w #2,d5),
    and promoted 2 extra CAP interceptors in Cuba/Korea (MiG-21/MiG-29).
  * Enriched Cuba land-only L1 cells (+52 compact forest/field/village
    instances, zero ocean cells modified) and remapped CU 0x61 -> 0x28
    ground building complex.
  * Removed PC-style tilted sky horizon bands in favor of solid 12-bit
    STE sky + y=108 32-color cockpit split.
  * Fixed hovering friendly F-18s at high FPS (F23 $02dc58 takeoff pitch
    scaled to $800/fps; $02dc6e/$02e01e min accel/decel clamped >= 1).
  * Enriched Cuba sites[] with 26 diverse L2/L3 ships & landmarks
    (ns=71, w7=68) so auto-Trackcam (M , . /) locks onto ground objects
    and vessels across Cuba just like stock ST F-19 theaters.
  * Fixed Cuba/Korea sea ship slots (native ST Tanker, Cargo Ship, and
    Patrol Boat replacing landlocked ST CE bridges/SAMs) and inlined
    NC 3D coastal mountains with green/slate CE colors and outward faces.
  * Fixed carrier battle group 3D models, deck height/offsets, Middle
    East biome mapping, Kuwait site model slots, and carrier mission
    order text across all 5 Amiga F-117A theaters.

See README.TXT and LOG.TXT for original PP hard-disk conversion notes.
