Moonshine Racers for Atari ST - enhanced hard-disk release v@VERSION@ (dad_prg)
build: {GIT}
==============================================================================

What it is
  PP's HAGA hard-disk conversion of Moonshine Racers (Millennium / Peak Star, 1991), with the game's code patched in RAM at
  start-up: fixed game speed, faster drawing, extra in-between pictures on machines with time to spare, a new top-bar HUD.
  The game files are PP's, unchanged.  PATCHES.TXT lists every change.

v1.4.5
  Fixed:
  - Moved the 68000 4 MB HAGA whole-image disk cache from `$300100` to `$280100` (`$280100-$33C900`) in `pp_bigram_cache`, giving
    large resident ACSI/TOS/ACC drivers (~256 KB extra headroom) room without colliding with HAGA's TOS snapshot (`$9c`) on
    real 4 MB STE hardware. 68020+ (TT/Falcon) keeps PP's original `$300100`.

v1.4.3
  Fixed:
  - Random gear-toggle and right-steer input corruption on real Atari STE hardware and STEem SSE (`tb_horiz`): when Timer B was
    stopped, the unguarded Blitter HOG horizon/sky passes could lock the 68000 off the bus for up to 3.8 ms (3x the 1.28 ms
    IKBD ACIA byte period), causing ACIA receiver overruns that turned dropped joystick packets into `$FF` (Fire + Right).  HOG
    passes are now chunked at 4 rows (horizon) / 8 rows (sky) (<= 0.32 ms per pass).
  - 15-20 s loading pause and chunk-cache thrashing on 4 MB real hardware (`pp_bigram_cache`): HAGA's 4 MB whole-image disk
    cache is now placed at `$300100` (`$300100-$3BC900`, clear of our payload at `$B2700` and himem `$100000-$1C7FFF`), instead
    of forcing 200 KB chunked mode on 4 MB machines.
  - Defensive 48-row bounds guard in `tb_car`.

v1.4.2
  Version bump matching the floppy v1.4.3
  Fixed:
  - Random gear-toggle and right-steer input corruption on real Atari STE hardware and STEem SSE (`tb_horiz`): when Timer B was
    stopped, the unguarded Blitter HOG horizon/sky passes could lock the 68000 off the bus for up to 3.8 ms (3x the 1.28 ms
    IKBD ACIA byte period), causing ACIA receiver overruns that turned dropped joystick packets into `$FF` (Fire + Right).  HOG
    passes are now chunked at 4 rows (horizon) / 8 rows (sky) (<= 0.32 ms per pass).
  - 15-20 s loading pause and chunk-cache thrashing on 4 MB real hardware (`pp_bigram_cache`): HAGA's 4 MB whole-image disk
    cache is now placed at `$300100` (`$300100-$3BC900`, clear of our payload at `$B2700` and himem `$100000-$1C7FFF`), instead
    of forcing 200 KB chunked mode on 4 MB machines.
  - Defensive 48-row bounds guard in `tb_car`.

v1.4.2 release (fixes `disk_a.st` BPB Divide Error in Makedisk and other ST/PC disk
  writers; adds uncompressed `.msa` images and `WRITING_DISKS.TXT` to the floppy zip).  HD gameplay is unchanged from v1.4.1.

v1.4.1
  Fixed: Track Editor (`FILES\MSEDIT.OVL`) could get stuck scrolling down as if the Down key were held.
  When HAGA swapped TOS in and out to read/write files (entering the editor, loading a track via `rd_stock`, saving a
  campaign, or returning from test drive), any key-break or joystick-release packet that arrived while TOS owned the IKBD
  was lost, leaving `$5ffe+$50` (Down held) or `$6105` latched.  The editor and `trk_read` now clear the held-key table,
  joystick bytes, IKBD parser state, and key queue on entry and after every HAGA/TOS swap, and reset the repeat timer.

v1.4
  New: 8 MHz STE Blitter & 68000 rendering speedups (100% pixel-identical; ~18-23 fps while driving on 8 MHz STE,
  up from ~16 fps in v1.3 and ~4-8 fps in the original game; plain ST and Mega STE also benefit from the 68000 paths):
  - STE Blitter: unguarded HOG passes when Timer B is stopped, lazy 1-bit sprite mask cache (98.7% hit rate across both
    normal and Timer-B-guarded paths), 3-part sprite inner kernel hooks (`$38b0-$38f7`), 1-pass `ENDMASK` post/stem blits
    (`tb_post`), and Blitter horizon copy + sky fill (`tb_horiz`).
  - 68000 CPU (ST / STE / Mega STE): fast zero-SMC 1-column shifted sprite kernels (`tb_cpu1` / `tb_cpu13`, skipping empty
    rows/columns and using `rol.l (16-shift)` for shifts > 8), 4x-unrolled road geometry passes (`rd_geom`), and inline
    fall-through span fill chains (`rd_draw`).

v1.3
  New: IN-GAME CAMPAIGN SAVING in the Track Editor (`FILES\MSEDIT.OVL`, 2 MB+ ST family).
  - From the editor's track list, choose `SAVE CAMPAIGN... >` to write `MSTRACKS.TRK` either to the hard disk
    (`FILES\MSTRACKS.TRK`) or to a formatted campaign disk in drive A: (`A:\MSTRACKS.TRK`).
  - Floppy save prompts to insert a formatted campaign disk in drive A:, checks the disk format via BIOS `Getbpb` before
    writing, flushes dirty FAT/directory buffers (`Dfree`), and reports write-protected, unformatted/missing, or full disks
    so you can swap and retry.

v1.2
  New: IN-GAME TRACK EDITOR (ST, Mega ST, STE and Mega STE with 2 MB or more; overlay FILES\MSEDIT.OVL loaded on first use).
  Open from F10 -> TRACK EDITOR (F10 now also works on the WELCOME PARTNERS screen, which shows `F10 = CAMPAIGNS` on 2 MB+
  machines and `2 MB: CAMPAIGNS + TRACK EDITOR` on 1 MB ST-family machines).
  - Build-as-you-go tile grid + text panel: NEW TRACK starts with 5 x 200-unit straight segments + FINISH (1000 units), or copy
    any of the 15 original tracks or edit a loaded campaign track.
  - Road building: INS / I = new segment after cursor (Shift = before), A = add at end, D = duplicate, DEL = delete segment
    and its objects, Shift+B = end the road here (700..28000 units), L / + / - = length, C / , / . = curve, H = hill shapes
    (stay one tile with two-half rise/drop colour; S explodes a shape into raw pieces), W / E = widths, O = add object,
    TAB = object list (T type, S side, M move, DEL delete), U / Shift+U = undo / redo, K = check, HELP / F1 = keys & legend.
  - Test drive from the cursor with P (on the FINISH tile: last 1000 units); Esc / F10 or finishing returns to the editor.
  - Kept tracks update the campaign in RAM (with per-track race length, MSTRACKS.TRK version 2).
  New: per-track race length (MSTRACKS.TRK version 2, `cp_len` patch): custom tracks shorter or longer than their base level
  (700..28000 units) race with their own length and a scaled time limit; version 1 campaigns stay unchanged.

v1.1
  New: CAMPAIGNS.  Track sets made with the track tool (tools/msrtrack.py: a file MSTRACKS.TRK, put in this folder's FILES\ or on a
  campaign disk in drive A) replace the 15 tracks; see "Campaigns" below.  Needs an ST, Mega ST, STE or Mega STE with 2 MB or more;
  on a machine with 1 MB, a TT or a Falcon no campaign code is installed.
  Fixed: with "music" chosen in the shop (top right, instead of "fx") the extra in-between pictures were switched off in v1.0 and
  v1.0.1, so the race looked as slow as the original game.  Music mode now gets the same smoothness as fx mode (all machines).

v1.0.1
  Fixes a frozen mouse pointer in the spare-parts shop after a race (and on the title screen) in v1.0: the shop's EXIT could not
  be used, so the game could not get past race 1.

How to run
  Copy the folder to a hard disk (or any GEMDOS drive) and start RUNME.TOS from the desktop (or put it in AUTO), as PP's version.
  1 MB RAM or more.  Recommended: STE or Mega STE; a plain ST is supported by the code (no blitter sprites there) but this set was not booted on one.
  At the screens press SPACE; a race starts with one SPACE after the position table.  Joystick, or Hatari's cursor keys + right Ctrl.
  The "Moonshine Racers" title picture (the hot rod, shown while the game loads) carries "v@VERSION@ enhanced by dad_prg" at the bottom.

Game speed
  10 game steps per second, fixed: exact at 50 and 60 Hz, 20 % faster than the original on a stock 8 MHz STE (8.33 steps/s)
  and the same on every CPU clock (the original ran about twice as fast on a 16 MHz Mega STE).  A machine that cannot do a step
  in time runs late and catches up; it never skips steps.

Extra pictures (smoothness)
  When the machine has time left in a step it draws additional in-between pictures of the same step; the game logic does not
  run in them.  Displayed pictures per second over steered racing (steps after the standing start), measured in Hatari:
     8 MHz STE:          18.1 - 23.5  (an extra picture in 80 - 100 % of the steps; v1.3 showed 16.0, original 8.3)
     16 MHz Mega STE:    28.8
     32 MHz:             47.9
  Other measurements with other definitions (cold-boot windows etc.) are in the source notes, not here.  None of these
  are real-hardware figures.  Not drawn while the car stands or the race is being set up.
  The default margin lets a few steps (8.5 % at 8 MHz) take more than one frame; the build option SAFE=3 is smoother
  (15.3 pictures/s, 1.5 % such steps): see "Switching patches off".

Things that look different from the original (all intended)
  - New HUD: one black bar across the top (score, race clock, position, speed, gear, engine temperature, turbo fuel).  The
    minimap, speedometer, gear lever, thermometer, turbo cup and the clouds are gone; the sky is plain.
  - The talking face is drawn once per message: its mouth no longer moves while a message is typed or held; eyes etc. as before.
    The message text/ticker are the same.
  - An extra picture shows the top bar of its own step, and in a collision bounce the two extra pictures of that step still
    show the car before the bounce: a tiny lag in the HUD / bounce in those pictures only.  Normal pictures are as the original.
  - Everything else, including the game state at every step, equals the original game on every pass that was compared.

Mega STE
  Tested in Hatari with TOS 2.06 and 1 MB: the emulator launcher boots it at 8 MHz and raises the clock after the TOS start.
  Whether a real machine needs anything similar was not tested; no statement is made.

Campaigns (ST, Mega ST, STE and Mega STE with 2 MB or more only)
  Track sets made with the track tool (tools/msrtrack.py, a file MSTRACKS.TRK) replace the 15 tracks: each custom track keeps the
  scenery, colours, sky and object types of the original level it was made on.  On a machine with 1 MB, a TT or a Falcon the
  game is exactly the original game and F10 does nothing special.
  Put the file next to the game's data: FILES\MSTRACKS.TRK in this folder (hard-disk copy), or on a campaign disk in drive A
  (a 720 KB disk with the one file MSTRACKS.TRK in its root, made with `msrtrack.py disk`).
  On the title screen (the face and the typing text, or the hi-score table) press F10:
     ORIGINAL GAME                   start the original game at once and switch the campaign off (a loaded campaign stays in memory)
     LOAD CAMPAIGN FROM HARD DISK    read FILES\MSTRACKS.TRK (about a second)
     LOAD CAMPAIGN FROM DRIVE A      read A:\MSTRACKS.TRK; the drive is only touched when you ask for it (a disk takes a few seconds;
                                     with an empty drive the game waits for TOS's own floppy timeout before it reports "no campaign disk": about 17 seconds with TOS 1.62 (STE), about 6 seconds with TOS 2.06 (Mega STE), measured in Hatari; insert the disk first)
     LOADED CAMPAIGN: N TRACKS       (once one is loaded) the track list: choose "play from track N" and the game starts there
  Up / Down and Return / Space (or the joystick: up, down, fire), Esc / Backspace / Left = back.  The file is checked before it
  is used (magic, version, sizes, CRC-32 of the table and of every track); a damaged or wrong file gives a message and the game
  stays as it was.  A campaign is ARMED when it has been loaded or when you play from one of its tracks, and stays armed until you choose
  ORIGINAL GAME in the F10 menu (or switch the machine off): while it is armed, ANY key at the title starts it from track 1, F10 only
  opens the menu.  After the last track the game's own ending runs and you are back at the title, the campaign still armed (and
  loaded: F10 -> LOADED CAMPAIGN lists it again, ORIGINAL GAME switches it off).  The game's own name entry / password screens are unchanged.

REAL-HARDWARE CHECK LIST (nobody has run this on real hardware yet - please report)
  Drive 2-3 minutes each time, sky in view at the horizon and over hills:
  1. Sky colour bands: clean bands, no flicker, no band jumping a line, no colour flash at the horizon.   (tb_blit*, ta_rb, ta_rb0)
  2. Sprites (cars, scenery) look the same as the original.  STE only: this is the riskiest item - the blitter is used only
     between two raster interrupts; Hatari does not model a real STE bus.                              (tb_blit*)
  3. Menus and race-setup screens: the mouse moves the pointer and clicks; in the race joystick/keyboard steer and accelerate. (ta_nomouse)
  4. Face area: a radio message while driving: face drawn, first mouth frame held, text and box unchanged.   (ta_facestat)
  5. Top bar: the gauges step once per game step; nothing flickers or tears; frame spacing acceptable.     (mg_sync, mg_pace)

Switching patches off (this zip is a fixed build)
  The sources are in the project tree, not in this zip.  With the tree: `python3 tools/msrpatch.py list` shows the patches;
  `python3 tools/msrpatch.py build --out DIR` builds this set; `tools/play.sh` (Hatari) takes one switch per patch group:
     --no-blit (tb_blit, tb_blit11, tb_blit13, tb_blit15)   --no-rb (ta_rb, ta_rb0)   --no-nomouse (ta_nomouse)
     --no-facestat (ta_facestat; ta_face instead)   --noextrap (mt_sync instead of mg_sync + mg_pace: fixed tick, no extras)
     --safex N (build option SAFE=N; 3 = smoother)
  For a real machine: `python3 tools/msrpatch.py build --only <the list without the unwanted names> --out DIR`
  (add `--set SAFE=3`), then copy DIR.  The default list is `python3 tools/msrpatch.py list` (column default = yes).

Not tested
  Real hardware (ST, STE, Mega STE), TT, Falcon, MiSTer.  Hatari only: STE TOS 1.62 (1 MB, 2 MB, 4 MB), Mega STE TOS 2.06 (1 MB, 2 MB, 4 MB), ST TOS 1.04 and Mega ST TOS 1.04 (1 MB, 2 MB, 4 MB); TT TOS 3.06 and Falcon TOS 4.04 (4 MB: the game stays the v1.0.1 game).
  The campaign code reads the hard disk through HAGA's own file window and drive A through GEMDOS; neither was run on real hardware, and the Mega STE cache with the code HAGA's reader copies into its top region is not modelled by Hatari.

Credits
  Moonshine Racers: Millennium / Peak Star, 1991.  HAGA hard-disk conversion: PP.  Enhancements (patches, tools): dad_prg.
