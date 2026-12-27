Player Manager v1.5.10 enhanced by dad_prg (patched PP HAGA hard-disk conversion)

Changes in v1.5.10
Fixed blue rectangles appearing over text when moving the mouse while
editing names in the Custom Nation Editor.

Changes in v1.5.9
Fixed Custom Nation Editor text entry. Typed names display correctly and
pressing Return keeps the edited value. Use Save Now to write the slot.

Copy the PLAYERME folder to your Atari ST/STE hard disk (or Hatari GEMDOS drive)
and run RUNME.TOS. Requires 2 MB RAM or more (verified on Hatari and MiSTerFPGA
across 2 MB & 4 MB Atari STE/ST with real ACSI HDDRIVER .vhd).

What's New in v1.5.8:
- Fixed SELECT CORNER cursor (#636) to XOR planes 0..2 instead of masked
  overwrite, keeping the selected direction arrow visible.
- Fixed top-edge sprite clipping (-15 <= scr_y < 0) so corner takers near
  the top ad hoarding remain visible before and during the run-in.

What's New in v1.5.7:
- Fixed left-side corner overlay leaving the 96x96 box stamped on the pitch
  (DB_TX invalidation uses -100 so |d2 - DB_TX| > 3 always triggers full redraw).

What's New in v1.5.6:
- Fixed black screen flash when dismissing the "SELECT CORNER" interface by
  invalidating only the affected ring buffers instead of clearing all rings.

What's New in v1.5.5:
- Fixed the missing in-match "SELECT CORNER" interface (CORNSEL1/2.IFF + cursor
  sprite #636) by rendering it onto the STE triple-buffered pitch ring buffer.

What's New in v1.5.4:
- Neutralized all 3 remaining hidden Kick Off 2 anti-tamper checksum traps
  ($014956, $015c62, $019918) in KO2ENG.BIN (both Classic ST and STE modes),
  and switched the STE Blitter column mirror to shared-bus ($80) + BUSY poll.

What's New in v1.5.3:
- Fixed swapped Home/Away colours on the transparent radar dots and bottom HUD.

What's New in v1.5.2:
- Fixed a real-hardware Kick Off 2 match crash (screenwide bombs) triggered in
  goalkeeper situations when an original KO2 anti-tamper checksum collided with
  patched engine code (fixed in KO2ENG.BIN for both Classic ST and STE modes).
- Hardened the Atari STE engine (KO2STE.BIN): eliminated unsafe raw sprite
  fallback, preserved high-word entity flags, added NULL/odd-pointer & IRQ
  guards, and switched large Blitter fills/mirrors to shared-bus mode ($80)
  with BUSY polling for IKBD ACIA safety.

What's New in v1.5 ("Custom Nation Editor Edition"):
- In-Game Custom Nation Editor (right off the Main Menu - click "CUSTOM NATION
  EDITOR (C)" or press 'C'):
  * Loaded on-demand into idle match RAM (FILES/PMEDIT.BIN) with zero RAM
    impact on gameplay or Kick Off 2!
  * 1. Identity & Flag Designer: custom Country Name, Cup Name, Division 1-4
    labels, and 6 pixel-flag styles (H-Tricolour, V-Tricolour, Cross, Saltire,
    Bicolour, Nordic Cross) with 3 customisable colours and live preview.
  * 2. League Structure & Currency: 3 or 4 divisions, configurable club counts
    (10-24 per division, up to 92 total), Promotion/Relegation rules (Standard
    3 up/dn, Scotland 3-div, or Italy parallel C1), Transfer Deadline week,
    custom 1-3 char Currency Symbol (e.g. DM, Fr, $, £, Kr), and Exchange Rate
    multiplier (x1 to x2000).
  * 3. Clubs & Home/Away Kits: full 2-column club list per division with inline
    club rename and built-in Home (1st) & Away (2nd) Kit Designer with live
    jersey preview.
  * 4. Surname Pool: paged 183-surname inline editor + one-click Seed from
    England, Scotland, Italy, or Spain.
  * 5. Custom Slots (1-4) & Clone: save-as-you-go ('S' key / SAVE NOW) into 4
    persistent slots (FILES/LG_CST1.BIN..LG_CST4.BIN), clone any built-in
    country as a starting template, with unsaved-changes guard on exit.
  * 6. Shareable .PMN Export & Import: write any custom nation pack (~3.3 KB
    .PMN file) directly to a blank floppy in Drive A: or B: (ready to upload
    and share online!) or to HD FILES\, and import any shared .PMN pack into
    a custom slot.
- Custom Nations Picker on New Game:
  * Press '5' or click "5. CUSTOM NATIONS" on the New Game Country Picker to
    browse all 4 custom slots with their custom flags, club/div counts, cup
    names, and currencies, and start 1-4 player careers in your custom league!

What's New in v1.4 ("Squad & Season Edition"):
- Match Fatigue, Fitness & Benched-Player Morale:
  * Every player tracks Match Fitness (0%-100%): playing drains fitness based
    on Stamina and Age; resting recovers fitness each week; "The Coach -> Take
    a Break" grants +15% bonus squad recovery.
  * Colour-coded 12x4 fitness bars appear right on Select Team (and exact %
    readout on The Squad).
  * Tired players (<75% fitness) suffer a smooth temporary Pace, Agility &
    Stamina penalty when packed into Kick Off 2 (zero changes to the KO2 match
    engine itself!).
  * Established players left on the bench for 4+ consecutive matches lose Morale
    and can trigger Player Manager's native Transfer Request after 6+ weeks.
- One-Click "LAST XI" Button on Select Team:
  * Saves each human manager's last picked lineup (1..12, 14) and adds a crisp
    "LAST XI" button (or 'L' key) on Select Team that restores all healthy,
    eligible players in one click (automatically skipping injured/suspended).
- League & Season Depth:
  * Division Top Scorers (Golden Boot) table ('S' key or SCORERS button on
    Division Tables, keys 1-4 to switch divisions, human players highlighted).
  * 5-Match Club Form (W/D/L) column right on Division Tables.
  * Career Honours & Trophy Cabinet ('H' key or HONOURS button) + End-of-Season
    Awards summary (Golden Boot winner, Division Titles, Seasons & Best Finish).
- Direct Unsolicited Human-to-Human Approaches & Transfer Deadline Indicator:
  * Click another human's club row in Division Tables to inspect their squad
    and make a direct unsolicited bid for any non-Player-Manager via the live
    Pass-the-Mouse negotiation UI.
  * Per-country Transfer Deadline countdown ("DL LEFT: NNW") on the Transfer
    List + friendly "TRANSFER WINDOW CLOSED!" notice once the window shuts.
- Portable "PM14" Save/Load Persistence (100% backward-compatible with v1.1-v1.3).

What's New in v1.3 (1-4 Player Hotseat Multiplayer & 2-Player Head-to-Head):
- 1-4 Player Hotseat Careers in the Same League & Division:
  * Right after choosing your 1989-90 country (England, Scotland, Italy, or
    Spain), a crisp 1-4 Managers picker lets 1 to 4 human managers start in
    the same Tier 3 division (England Div 3, Scotland Div 2, Italy Serie C1/A,
    or Spain Segunda B) with mouse clicks or keys 1-4 (Back/Esc returns to the
    Country Picker).
  * Each manager names their own club & Player-Manager, chooses Play in Position
    / Play as Team, and picks their own custom Home & Away kits with live jersey
    preview. All human clubs are highlighted in red on League Names, Division
    Tables, and Fixtures.
  * Clean turn-based management flow: Main Office shows "Week N (P1)" .. "Week N
    (P4)" on the top bar. When a manager clicks "Match day", a crisp full-screen
    turn-handoff modal hands control to the next manager. Once the final manager
    clicks "Match day", all fixtures for the week play out!
  * Full per-player context isolation: every human manager keeps their own club,
    Player-Manager record, finances, career history, Home & Away kits, and
    transfer/squad state. (1-player solo careers work identically to v1.2 with
    zero handoff banners.)
- 2-Player Head-to-Head Kick Off 2 Matches:
  * Whenever two human-managed clubs meet in the League or Cup, BOTH managers
    get their own pre-match handoff ("MATCH DAY - HOME TEAM" then "MATCH DAY -
    AWAY TEAM") to scout the opponent and pick their own starting XI + subs
    before the Line-Up and Kit Clash Check screens!
  * Inside Kick Off 2, Home is controlled by Joystick 1 (Port 1) and Away is
    controlled by Joystick 2 (Port 0), with each club wearing its own custom
    Home/Away kit (with automatic perceptual RGB clash avoidance).
- Live "Pass-the-Mouse" Human-to-Human Transfers:
  * Whenever a human manager bids on a transfer-listed player belonging to
    another human's club, both managers negotiate live using Player Manager's
    native Buy/Sell negotiation screens with crisp pass-the-mouse handoffs
    ("INCOMING TRANSFER OFFER" / "TRANSFER COUNTER-OFFER" / "TRANSFER AGREED!"
    / "OFFER REJECTED!").
  * Supports full back-and-forth counter-offers, instant accept/reject, and
    accurate bank, squad, Transfer List, and per-manager Finances accounting
    (crediting Players Sold directly to the selling manager's slot).
- Full Hotseat Save/Load Persistence ("HS13" Savegame Tail):
  * Saving a 2-4 player career (on any player's turn) persists all human manager
    slots, active turn index, custom kits, and country pack cleanly in a
    portable 1,032-byte "HS13" tail -- 100% backward-compatible with v1.1/v1.2
    single-player saves.
- Also fixed / polished in v1.3:
  * Select Team now jumps to the lowest unoccupied shirt number (1..12, 14,
    skipping 13 and N/A slots) after each pick, so accidentally clicking the
    same player twice immediately re-selects the vacated shirt number.
  * Guaranteed 1..N fixture slot initialization and Tier 3 club pointer reset
    across all 4 countries (including 3-division Scotland).

What's New in v1.2 (1989-90 Multi-Country Edition: England, Scotland, Italy & Spain):
- New Game Country Picker with Pixel-Drawn Flags:
  * Choose from 4 authentic 1989-90 European leagues right at New Game (mouse
    click or keys 1-4; Esc/Cancel returns to the title menu):
    - ENGLAND:  92 clubs across 4 divisions (20/24/24/24), 38/46 weeks, 3 up /
                3 down, FA Cup, GBP (£ K/M), Start in Division 3.
    - SCOTLAND: 38 clubs across 3 divisions (Premier 10 x 4 = 36 games, Div 1
                14 x 3 = 39 games, Div 2 14 x 3 = 39 games), 1 up/down Prem<->D1,
                2 up/down D1<->D2, Scottish Cup (all 38 clubs), GBP (£ K/M),
                Start in Division 2 (Tier 3). 4th division tab cleanly hidden!
    - ITALY:    74 clubs across 4 divisions (Serie A 18, Serie B 20, parallel
                Serie C1/A 18 & Serie C1/B 18), 4 up/down Serie A<->B, BOTH
                Serie C1/A (top 2) and Serie C1/B (top 2) promote directly into
                Serie B (bottom 4 split 2 into C1/A & 2 into C1/B), Coppa Italia,
                Italian Lire (L. x2000 -> M / B), Start in Serie C1/A (Tier 3).
    - SPAIN:    80 clubs across 4 divisions (Primera 20, Segunda 20, Segunda B 20,
                Tercera 20), 38 weeks, 3 up / 3 down, Copa del Rey, Spanish
                Pesetas (P x200 -> K / M), Start in Segunda B (Tier 3).
- Authentic 1989-90 Club Kits, Era Surnames & Localized Currency/Labels:
  * External country data packs (FILES/LG_ENG.BIN, LG_SCO.BIN, LG_ITA.BIN,
    LG_ESP.BIN) carry authentic 1989-90 Home & Away kits for all 284 clubs,
    localized division & cup labels, and 183 era-accurate surnames per country
    (~93% domestic + ~7% iconic 1990 foreign stars reflecting the 3-foreigner rule).
  * Realistic 1990 currency formatting across Finances, Transfer Market, Offers,
    and Player Profiles: GBP (£K / £M), Italian Lire (L.M / L.B), and Spanish
    Pesetas (PK / PM).
  * Chosen country ID is persisted in every save game so Continue Game
    automatically restores the right league structure, kits, labels, currency,
    and regen surname pool (100% backward-compatible with v1.1 English saves).

What's New in v1.1 (Atari STE Amiga Visuals & Audio):
- Kick Off 2 Amiga Visuals on Atari STE (Triple-Buffered 50 FPS on 2 MB+ STE!):
  * All 4 Amiga tiled pitches (Normal, Wet, Soggy, Artificial) rendered across
    the full 320x200 visible screen with STE 12-bit RGB palettes, three 448-line
    linear Ring Buffers, lockstep VBlank STE Hardware Fine Scrolling (VBASE +
    LINEWID + HSCROLL), Blitter-accelerated HUD, 160 KB 5-scale pre-baked radar
    (cleanly suppressed during walk-out until arrival at the centre circle),
    160 KB 640-sprite pre-trimmed/pre-masked/X-trimmed 4bpp cache, direct
    Supervisor 1-plane NFSR HUD blits, and 30 KB 32-bit pitch tile pointer map
    for ultra-steady 50 FPS gameplay (and 60 Hz headroom!) with zero flicker/judder.
  * Automatic 50 Hz PAL Match Switch & Live 'H' 60 Hz Turbo Key: colour monitors
    (including 60 Hz NTSC boots) automatically switch to 50 Hz PAL on match
    entry for exact Kick Off 2 game speed, allow toggling 60 Hz turbo mode live
    in-match with the H key, and restore your original sync mode upon returning
    to Player Manager.
  * Dual-playfield 16-colour split (0..7 Amiga pitch, 8..15 KO2 club kits &
    HUD), transparent vector radar (X resize, D toggle), active player black
    underline, and transparent drop-shadowed bottom HUD (kit-matched player
    names & score + crisp white clock floating directly over the grass, no
    bottom bar!).
  * Exact 0-pixel pitch-edge camera alignment across all four touchlines and
    goal lines (goal kicks, corners, throw-ins and goals trigger right on the
    painted white lines).
- Authentic 1989-90 Home & Away Club Kits, Auto Clash Avoidance & Kit Picker:
  * All 92 English Football League clubs carry authentic 1989-90 Home (1st)
    and Away (2nd) kits across all 6 Kick Off 2 styles (Plain, Stripes, Chest
    Band, Sleeves, Shoulders, Sash).
  * Perceptual RGB contrast scoring automatically switches to the 2nd kit
    (or highest-contrast fallback strip) whenever two teams' kits are too
    similar.
  * New Game Club Kit Picker right after naming your club (e.g. Anco United):
    choose BOTH your Home (1st) and Away (2nd) kits with live visual jersey
    preview (mouse clicks or keys 1-3 + Space), persisted in every save game.
  * Kick Off 2 Pre-Match Screen before every match showing both clubs, live
    visual jerseys, randomized Referee, randomized Pitch Condition (Normal,
    Wet, Soggy, Plastic) and Wind. Override Home/Away between 1st & 2nd kits
    instantly (Joystick U/D or H = Home 1st/2nd, L/R or A = Away 1st/2nd,
    keys 1-3 / 4-6 for custom tweaks, Fire or Space to kick off).
- Kick Off 2 Amiga DMA Audio on Atari STE:
  * 17 authentic Amiga 8-bit signed PCM sound effects playing via STE DMA
    audio hardware (6,258 Hz mono) with zero Timer-A CPU overhead.
- Dedicated STE Mode & Plain ST Auto-Fallback:
  * Atari STE / Mega STE (2 MB+) runs the dedicated triple-buffered 50 FPS
    Amiga STE engine automatically.
  * Plain 68000 Atari ST (2 MB+) is detected automatically and runs classic
    v1.0 ST graphics (Timer B grass stripes) and YM audio with zero issues.
- Faster Management UI, 92-Team League Screens & Select Team Polish:
  * Direct 68000 ST Low 4bpp string renderer + cached screen Logbase +
    screen-level mouse batching (eliminates per-field Line-A mouse hide/show
    thrashing and per-string trap #14 calls) makes "The Squad", "The Club ->
    Finances", "The Opponents", "Select Team", "Player Information", and all
    menu screens render near-instantly.
  * Upgraded 92-Team League Screens (native styling):
    - "New Game -> The League" (League Names editor): displays ALL 20 (Div 1:
      2x10) or 24 (Div 2-4: 2x12) clubs on ONE screen inside the native framed
      panel with zero paging, opening on your club's division (highlighted in
      red) with Division 1-4 tabs (or keys 1-4), inline click-to-rename on all
      24 slots, and Load / Save / Done buttons.
    - "Division Tables": displays ALL 20 (Div 1) or 24 (Div 2-4) clubs on ONE
      screen with zero scrolling, right-aligned positions, human club highlight,
      and 3-up/3-down promotion & relegation lines.
    - "This Week's Fixtures" & "Last Week's Results": opens straight onto your
      current division's full fixture/result list (all 10 or 12 matches on one
      screen with your club highlighted) with native Division 1-4 & Done
      buttons along the bottom (or press 1-4 / Esc).
  * On "Select Team", assigning a shirt number updates only the changed shirt
    cell(s) in-place (zero full-list redraw/flicker) and automatically advances
    the active shirt number (1 -> 2 -> ... -> 12 -> 14 -> 1, skipping missing
    shirt 13 and any right-clicked N/A slots).
  * Live 0%-100% progress bar & percentage readout on all "Please Wait" and
    loading screens (New Game setup, Main Menu -> Match Day fixture simulation,
    The Line-Up -> Kick Off 2 Pre-Match & Kick Off loading, End-of-Week
    processing, and End-of-Season rollover).
  * Tactics Editor "Done" button now exits cleanly on a single click (removing
    the original hidden double-click requirement).
- Real Hard-Disk Driver & 2 MB / 4 MB+ RAM Compatibility:
  * 32-bit-clean HAGA RAM detection and dynamic TRAP #1 / HAGA pointer
    preservation on 2 MB / 4 MB+ machines (including MiSTerFPGA cold boots).
  * Disarms PM's live IKBD mousevec ($02155e) and _vblqueue cursor handler
    ($0215ec) across KO2ENG.BIN / PMCODE.BIN disk overlays so releasing the
    mouse button or hitting a VBL during slow SD/ACSI loads on MiSTerFPGA or
    real ST/STE hardware never jumps into overwritten code.
  * Title screens display a discreet "v1.1 enhanced by dad_prg" credit.

What's New in v1.0:
1. Full 1989-90 English Football League (92 Clubs, 4 Divisions)
   - Expanded from 44 teams (10/10/12/12) to the authentic 1989-90 92-club
     structure: Division 1 (20), Division 2 (24), Division 3 (24), Division 4 (24).
   - 2,600-player pool, 38/46-week Berger round-robin fixtures, 3-up/3-down
     promotion & relegation, and 92-team Cup competition (R0/R1 draws).
   - Scrolling League Names & Division Tables: click the active Division tab or
     press Space / Up / Down to scroll; Esc or Done exits.
   - Paged Weekly Fixtures & Results: click or press any key to advance pages.
   - 92-team DEMO92.DAT wired to Demo Game & Restart Game for instant Week 1 play.

2. Kick Off 2 Match Engine (50 FPS on 2 MB+ STE / ST!)
   - Replaces Player Manager's original "Kick Off 1.5" match engine with the
     genuine Kick Off 2 match engine running natively at 50 FPS.
   - Includes Kick Off 2's full physics & aftertouch (banana shots/swerve),
     instant replays (press R), live in-match tactics switching (keys 1-4 for
     4-2-4, 4-3-3, 4-4-2, 5-3-2), dynamic pitch conditions (Normal, Wet, Soggy,
     Artificial), referee variety, Cup Extra Time, Up/Down pitch selection,
     Normal (5:00) vs Fast (3:00) half lengths, and non-clashing club kits.
   - Full management integration: goals, bookings, injuries, appearances, and
     final scores commit back to Player Manager's 2,600-player pool, followed
     by AI simulation of the other 45 weekly fixtures.

3. New Game Setup Speedup (~4.2x faster)
   - Bit-exact 68000 optimisations to LFSR RNG, position rating calculations,
     best-position selection, and early bucket rejection cut setup time from
     ~7m 40s (44 teams) to ~1m 49s (44 teams) / ~4m 13s (92 teams, 1,918 players).

4. Quality-of-Life & Loader Fixes
   - HAGA loader patched to remove the grey screen fade on loads/saves
     (pp_nofade) and to keep chunked caching safe on 4 MB+ machines.
   - Fixed a latent bug in PP's uncached KRD Fread (missing Fseek offset) so
     Kick Off 2 sprites and palettes load cleanly in 1 MB RAM.

In-Match Controls (Kick Off 2):
  Joystick 1   Move + Fire (kick/pass/aftertouch)
  X            Cycle radar size
  D            Toggle radar on / off
  R            Instant Replay
  1 - 4        Switch tactics live (4-2-4, 4-3-3, 4-4-2, 5-3-2)
  H            Toggle 50 Hz PAL / 60 Hz Turbo mode live in-match
  P            Pause / Resume

Every patch verifies original bytes before patching (marker PMOK at $b2ff8).
Tested on Hatari: 2 MB & 4 MB STE (TOS 1.62 / 2.06), Mega STE, ST (TOS 1.04),
TT 030 4 MB (TOS 3.06, Classic ST 68030), and Falcon 030 14 MB (TOS 4.02,
RGB & VGA, full Enhanced KO2STE.BIN + VIDEL ST-Low + crossbar + cflush +
$0d0000 overlay reload bounce above HAGA's TOS 3/4 swap ceiling).
(Verified on MiSTerFPGA across 2 MB & 4 MB STE/ST with ACSI HDDRIVER .vhd;
real TT/Falcon hardware tests remain open.)
