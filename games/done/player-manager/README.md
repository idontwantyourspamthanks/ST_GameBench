# Player Manager

- Slug: `player-manager`
- Status: **v1.4 done**
- VHD source: `Atari3gb.vhd`, partition at offset 1840700928 (letters G-R), folder ::/P/PLAYERMA, partition at offset 1840700928 (letters G-R), folder ::/P/PLAYERME
- Local copy: `originals/PLAYERMA`, `originals/PLAYERME` (git-ignored)
- Loader: PP's HAGA conversion (`RUNME.TOS` + `HAGA`)
- Machine/RAM notes: HAGA, **2 MB minimum** (verified on Hatari and MiSTerFPGA across 2 MB & 4 MB Atari STE/ST with real ACSI `HDDRIVER` `.vhd` and 2-disk 800 KB DS/DD `80×10×2` floppy set).

## v1.4 Features ("Squad & Season Edition")
- **Match Fatigue, Fitness & Benched-Player Morale ([patches/season14.s](patches/season14.s)):**
  - Tracks per-player Match Fitness (`0–100%`) across all 2,600 players: starting drains fitness based on **Stamina** & **Age**; resting recovers `22–30%`/week; *The Coach → Take a Break* adds `+15%` bonus squad recovery.
  - Displays crisp colour-coded `12×4` fitness bars on *Select Team* and exact `%` fitness on *The Squad*.
  - Scales tired players' (`<75%`) temporary **Pace, Agility & Stamina** cleanly inside `ko2_bridge.s:pack_pm_to_ko2_team` with **zero changes to Kick Off 2's match engine**.
  - Established players (`Age >= 21`, primary skill `>= 95`) left on the bench for `4+` consecutive matches lose Morale and can trigger native Transfer Requests after `6+` weeks.
- **One-Click `LAST XI` Button on *Select Team*:**
  - Saves each human manager's last picked lineup (`1..12, 14`) on *Select Team → Done* and restores all healthy, eligible players in one click via the **`LAST XI`** button (or **`L`** key), automatically skipping injured/suspended/sold players.
- **League & Season Depth:**
  - **Division Top Scorers (Golden Boot):** Accessible via **`SCORERS`** (`S` key) on *Division Tables*, ranking the top 15 goalscorers in any division (keys `1`–`4`) with human players highlighted in yellow.
  - **5-Match Club Form (`W/D/L`):** Live form column right on *Division Tables* for all clubs.
  - **Career Honours & End-of-Season Awards:** **`HONOURS`** (`H` key) trophy cabinet + End-of-Season Awards summary tracking Seasons, Division Titles, Golden Boots, and Best Finish per human manager.
- **Direct Unsolicited Human-to-Human Approaches & Transfer Deadline Badge:**
  - Click another human's club row in *Division Tables* to view their squad and approach any non-Player-Manager via the live **Pass-the-Mouse** negotiation UI.
  - Per-country Transfer Deadline countdown (`DL LEFT: NNW`) on the Transfer List + friendly `TRANSFER WINDOW CLOSED!` notice once the window shuts.
- **Portable `"PM14"` Save/Load Persistence:** Saves fitness, club form, Last XI, and career trophies cleanly alongside `"HS13"` (100% backward-compatible with v1.1–v1.3 saves).

## v1.3 Features (1–4 Player Hotseat Multiplayer & 2-Player Head-to-Head)
- **External Resident Extension Overlay (`FILES/PMEXT.BIN`, `$16c000..$173fff`):** Houses the v1.2 Multi-Country engine ([patches/countries.s](patches/countries.s)) and v1.3 Hotseat engine ([patches/hotseat.s](patches/hotseat.s)) cleanly above the STE arena while keeping `FILES/PMLA` at its exact `79,409`-byte `HAGA` ceiling (`2,262` bytes free).
- **1–4 Player Hotseat Careers in the Same Tier 3 Division:**
  - Right after choosing a 1989–90 league (England, Scotland, Italy, or Spain), pick **1–4 Managers** (mouse or keys `1`–`4`; Back/`Esc` returns to the Country Picker).
  - Each manager names their own club & Player-Manager, selects Play in Position / Play as Team, and picks their own custom Home & Away kits with live jersey preview. All human clubs are highlighted across League Names, Division Tables, and Fixtures.
  - Turn-based management flow: Main Office displays `"Week N (P1)"` .. `"Week N (P4)"`. Clicking **Match day** saves the active player's 256-byte context and hands off to the next player via a full-screen handoff modal until the final manager triggers Match Day.
- **2-Player Head-to-Head Kick Off 2 Matches:**
  - When two human clubs meet in the League or Cup, both managers receive sequential pre-match handoffs (`MATCH DAY - HOME TEAM` then `MATCH DAY - AWAY TEAM`) to scout the opponent and pick their own starting XI + subs before Line-Up and Kit Clash Check.
  - Inside Kick Off 2, **Home = Joystick 1 (Port 1)** and **Away = Joystick 2 (Port 0)**, with each human club wearing its own custom Home/Away kit and automatic perceptual RGB clash avoidance.
- **Live "Pass-the-Mouse" Human-to-Human Transfers:**
  - When a human manager bids on another human's transfer-listed player, both managers negotiate live using Player Manager's native Buyer (`scr25.men`) and Seller (`scr26.men`) screens with crisp pass-the-mouse handoffs (`INCOMING TRANSFER OFFER` / `TRANSFER COUNTER-OFFER` / `TRANSFER AGREED!` / `OFFER REJECTED!`).
  - Supports full ping-pong counter-offers, accept/reject, and exact bank, squad, Transfer List, and per-manager Finances updates (crediting `Players Sold` directly to the selling manager's hotseat slot).
- **Portable `"HS13"` Hotseat Save/Load Persistence:**
  - Saving a 2–4 player career (on any player's turn) appends a portable 1,032-byte `"HS13"` tail storing all 4 player slots (pointer-independent club & player indices), active turn index, and custom kits — 100% backward-compatible with v1.1/v1.2 single-player saves.
- **2-Disk 800 KB DS/DD Floppy Edition (`80 tracks × 10 sectors × 2 sides`, `819,200` B each, `spc=2`):**
  - Works on every stock Atari ST/STE DS/DD floppy drive, Gotek/FlashFloppy, MiSTerFPGA, and Hatari — no 1.44 MB HD drive required.
  - **Disk 1 (Manager & Boot):** Auto-booting management disk + all 4 country packs with **`155 KB` free** for career saves (including 2–4P hotseat saves).
  - **Disk 2 (Match & STE Media):** Kick Off 2 engine, `KRD`, `KO2STE.BIN`, 4 STE Amiga pitches, Amiga DMA audio, and `PMCODE.BIN` (`176 KB` free).
  - **Dual-drive `A:` + `B:` auto-detection (zero swaps):** Automatically detects Disk 2 in Drive `B:` inside `HAGA`'s TOS context and switches back to `A:` after Full Time.
  - **Single-drive `A:` clean disk-swap prompt:** Displays `INSERT DISK 2 (MATCH DISK)` / `INSERT DISK 1 (MANAGER DISK)` with Atari ST one-shot `hdv_mediach` cache flush and silenced `etv_critic` alerts.
- **Quality-of-Life & Bug Fixes:**
  - *Select Team* now automatically jumps to the **lowest unoccupied shirt number** (`1..12, 14`, skipping `13` and N/A slots) after each assignment, so accidentally clicking the same player twice in a row immediately re-selects their vacated lower number (falling back to `+1` wrap once all shirts are filled).
  - Fixed `reset_team_names_92` `$26(club)` fixture-slot initialization (`1..N`) and `apply_country_pack` Tier 3 club pointer reset across all 4 countries (including 3-division Scotland).

## v1.2 Features (1989–90 Multi-Country Edition: England, Scotland, Italy & Spain)
- **New Game Flag Country Picker ([patches/countries.s](patches/countries.s), [tools/leagues_data.py](tools/leagues_data.py)):** Right at **New Game**, choose from 4 authentic 1989–90 European leagues presented with pixel-drawn ST Low flags (**St George's Cross**, **Saltire**, **Tricolore**, **Rojigualda**), mouse or keys `1`–`4` (`Esc`/Cancel returns to the title menu), always starting in **Tier 3**:
  - **England:** 4 divisions (`Division 1` 20, `Division 2` 24, `Division 3` 24, `Division 4` 24 = **92 clubs**), 38/46 weeks, 3 up/3 down, **FA Cup**, GBP (`£K` / `£M`).
  - **Scotland:** Genuine **3-division** SFL (`Premier` 10 × 4 = 36 games, `Division 1` 14 × 3 = 39 games, `Division 2` 14 × 3 = 39 games = **38 clubs**), 1 up/down Premier↔Div 1 & 2 up/down Div 1↔Div 2, **Scottish Cup** (all 38 clubs, 6-tie Prelim + 2 byes → 32-team R1), GBP (`£K` / `£M`). 4th division tab cleanly hidden and 3 tabs centered everywhere.
  - **Italy:** 4 divisions (`Serie A` 18, `Serie B` 20, parallel `Serie C1/A` 18 & `Serie C1/B` 18 = **74 clubs**), 34/38 weeks, 4 up/4 down Serie A↔B, **both Serie C1/A (top 2) and Serie C1/B (top 2) promote directly into Serie B** (Serie B's bottom 4 split 2 into C1/A and 2 into C1/B), **Coppa Italia**, Italian Lire (`L.` ×2,000 → `L.M` / `L.B`).
  - **Spain:** 4 divisions (`Primera` 20, `Segunda` 20, `Segunda B` 20, `Tercera` 20 = **80 clubs**), 38 weeks, 3 up/3 down, **Copa del Rey**, Spanish Pesetas (`P` ×200 → `PK` / `PM`).
- **External Country Data Packs, 1990 3-Foreigner-Rule Surnames & Savegame Persistence:**
  - Four compact external packs (`FILES/LG_ENG.BIN`, `LG_SCO.BIN`, `LG_ITA.BIN`, `LG_ESP.BIN`, 2.4–3.3 KB each) keep `FILES/PMLA` at its exact original `79,409`-byte `HAGA` loader size while providing authentic 1989–90 Home & Away kits for all 284 clubs, localized division/cup labels, and 183 era-accurate surnames per country (~93% domestic + ~7% iconic 1990 foreign stars).
  - Real 1990 currency formatting (`£K`/`£M`, `L.M`/`L.B`, `PK`/`PM`) across Finances, Transfer Market, Offers, and Player Profiles, with the chosen country ID persisted in every save game (`-$24c4(a4)`, 100% backward-compatible with v1.1 English saves).

## v1.1 Features (Atari STE Amiga Visuals, Audio & Match Polish)
- **Kick Off 2 Amiga Tiled Pitch & 12-Bit Palette on STE (Triple-Buffered 50/60 FPS Full-Screen 320×200 Ring Engine on 2 MB+ STE):** All 4 Amiga pitches (`normal`, `wet`, `soggy`, `artificial`) converted to STE 12-bit RGB palettes + `80×96` tilemaps + 256 3bpp tiles (`AMIGAP0..3.BIN`), rendered across the **full 320×200 visible screen** into three 448-line linear ring buffers (`$0d0000`/`$0e2800`/`$0f5000`) under a single Supervisor frame bracket via lockstep VBlank STE Hardware fine scrolling (`$ff8201/$03/$0d`, `$ff820f`, `$ff8265`), exact 0-pixel pitch-edge camera clamping across all four lines, $O(1)$ `(a3)` sprite slot indexing, **160 KB 640-sprite pre-trimmed/pre-masked/X-trimmed 4bpp cache** (`$136800..$15e7ff`, 3-blit `skew==0` + single-column `4w` skewed fast paths), direct Supervisor 1-plane NFSR transparent bottom HUD (`$168000..$169fff` 4 KB save pools, skipping zero planes), **30 KB pre-expanded 32-bit pitch tile pointer map** (`$15e800..$165fff`), **160 KB 5-scale pre-baked transparent vector radar** (`$10e800..$1367ff` split solid `$ffff` + masked words + `STE_DOT_XLUT`, hidden cleanly during player walk-out until arrival at the centre circle, with 0-stall `X` resize & `D` toggle), direct `Iorec(1)` keypress check, and active player black underline ([patches/ko2_ste.s](patches/ko2_ste.s)).
- **Automatic 50 Hz PAL Match Switch, Live `H` 60 Hz Key & Clean Restore:** Colour ST/STE setups (including 60 Hz NTSC boots) automatically switch into 50 Hz PAL (`$448.w = 1`, `$ffff820a |= 2`) on match entry for authentic Kick Off 2 speed, support pressing **`H`** live in-match to toggle **60 Hz Turbo / 50 Hz PAL** on the fly (with HUD status banner), and restore your original `$448.w` and `$ffff820a.w` on return to Player Manager ([patches/ko2_bridge.s](patches/ko2_bridge.s), [patches/ko2_ste.s](patches/ko2_ste.s)).
- **Kick Off 2 Amiga STE DMA Audio:** 17 Amiga 8-bit signed PCM sound effects (`AMIGASND.BIN`, 6,258 Hz mono) played via STE DMA audio hardware (`$ff8900..$ff8924`) with exact 16-bit word KO2 script parsing and zero Timer-A CPU overhead.
- **Authentic 1989–90 92-Club Home & Away Kits, Auto Clash Avoidance & Kit Picker:**
  - All 92 English Football League clubs carry authentic 1989–90 Home (`1st`) and Away (`2nd`) kits across all 6 verified Kick Off 2 styles (`Plain`, `Stripes`, `Chest Band`, `Sleeves`, `Shoulders`, `Sash`).
  - Luminance-weighted perceptual RGB contrast scoring (`2*|dR| + 3*|dG| + |dB|`, plus colour-family & patterned-shirt overlap checks) automatically switches to the 2nd kit (or highest-contrast fallback strip) whenever two teams' kits are too similar.
  - **2-Step New Game Club Kit Picker** ([patches/kit_picker.s](patches/kit_picker.s)) right after naming your club (e.g. `Anco United`) on `scr4.men`: pick both your **Home (1st)** and **Away (2nd)** kits with a live visual jersey preview (mouse clicks or keys `1`–`3` + `Space`), persisted in every save game at `-$24c8(a4)` and `-$24c6(a4)`.
  - **Kick Off 2 Pre-Match Screen (`ko6.men`)** before every match showing both clubs, live visual jerseys, genuinely randomized Referee (`0..23`), Pitch Condition (`NORMAL` / `WET` / `SOGGY` / `PLASTIC`), and Wind, with instant 1st↔2nd kit override before kick-off (Joystick `U/D` or `H` = Home 1st/2nd, `L/R` or `A` = Away 1st/2nd; keys `1`–`3` / `4`–`6` for custom tweaks; `Fire` / `Space` to kick off).
- **Fast Management UI, Upgraded 92-Team League Screens & Select Team Polish ([patches/ui_fast.s](patches/ui_fast.s), [patches/league92.s](patches/league92.s)):**
  - Direct 68000 ST Low 4bpp transparent string renderer + cached screen `Logbase` + universal screen-level mouse batching (`fast_draw_screen` / `fast_wait_event`, eliminating per-field Line-A mouse hide/show thrashing and per-string `trap #14` overhead) makes *The Squad*, *The Club → Finances*, *The Opponents*, *Select Team*, *Player Information*, and all menu screens render near-instantly.
  - **Single-Screen 92-Team New Game League Names Editor:** Displays all **20 (Div 1: 2×10)** or **24 (Div 2–4: 2×12)** clubs of the selected division on ONE screen inside `scr5.men`'s native framed panel with zero paging, opening on your club's division (highlighted in bright red) with `Division 1`–`4` tabs (or keys `1`–`4`), inline click-to-rename on all 24 slots, and `Load` / `Save` / `Done` buttons.
  - **Single-Screen 92-Team Division Tables:** Displays all **20 (Div 1)** or **24 (Div 2–4)** clubs on ONE screen with zero scrolling, right-aligned positions, bright yellow human-club highlight, and 3-up/3-down promotion & relegation lines.
  - **Division-Tabbed This Week's Fixtures & Last Week's Results:** Opens straight onto your current division's full fixture/result list (all 10 or 12 matches on one screen with your match highlighted) with native `Division 1`–`4` & `Done` buttons along the bottom (or press `1`–`4` / `Esc`).
  - *Select Team* updates only the changed shirt cell(s) in-place (zero full-list redraw) and auto-advances the active shirt number (`1 → 2 → … → 12 → 14 → 1`, skipping missing shirt 13 and any N/A slots); all *Please Wait* and loading screens (New Game setup, Main Menu → Match Day fixture simulation, *The Line-Up* → Kick Off 2 Pre-Match & Kick Off, End-of-Week, and End-of-Season) display a live `0%–100%` progress bar; and Tactics Editor *Done* exits on a single click.
- **Dedicated STE Mode & Plain ST Auto-Fallback:** Atari STE / Mega STE (2 MB+) runs the dedicated Triple-Buffered 50 FPS Amiga STE engine automatically (`BR_IS_STE = 1`, `STE_BIG_RAM = 1`); plain 2 MB+ 68000 ST auto-detects `BR_IS_STE = 0` and stays on Classic v1.0 ST mode untouched.
- **Real ACSI `HDDRIVER`, MiSTerFPGA & 2 MB / 4 MB+ Compatibility + Floppy Edition:**
  - 32-bit-clean `HAGA` `phystop >> 19` RAM clamp (`HAGA+$014c` & `HAGA+$21a0`) for cold-boot stability on MiSTerFPGA and 2 MB / 4 MB+ machines, plus dynamic `HDDRIVER` `TRAP #1` / HAGA pointer preservation across `KO2_HND_BUF`.
  - Replaces `PMMATCH.BIN` with `PMCODE.BIN` + `reapply_pm_hooks`, disarms PM's live IKBD `mousevec` (`$02155e`) and `_vblqueue` cursor handler (`$0215ec`) across `KO2ENG.BIN` / `PMCODE.BIN` disk overlays (preventing mid-load mouse-release/VBL hangs on MiSTerFPGA and real ACSI hardware), streams `AMIGASND.BIN` directly into KO2's heap, and renders a live `0%–100%` progress bar on *The Line-Up* and pre-match loading transitions.
  - Deselects floppy drives (`XBIOS Ongibit($06)`) after match/post-match loads so KO2's `$0202ac` motor-off poll never hangs when booting from floppy.
  - Discreet `"V1.1 ENHANCED BY DAD_PRG"` credit on `scr2.men` and `scr3.men` (hooked cleanly at `$010540` / `$01054c` so `$010554` click-retry branches stay intact).

## v1.0 Features
- **Full 1989–90 English Football League (92 clubs, 4 divisions):** `[20, 24, 24, 24]` with 2,600-player pool, 38/46-week Berger round-robin fixtures, 3-up/3-down promotion & relegation, scrolling League Names & Division Tables, paged Weekly Fixtures/Results, 92-team Cup (R0/R1 draws), and 92-team `DEMO92.DAT` wired to Demo/Restart Game ([patches/league92.s](patches/league92.s)).
- **Kick Off 2 Match Engine (50 FPS):** Genuine Kick Off 2 match engine overlay running natively at `$010000` with aftertouch, instant replays (`R`), live tactics switching (`1`–`4`), dynamic pitch conditions & referees, Cup Extra Time, Normal (5m) / Fast (3m) halves, non-clashing club kits, and full post-match stat commit back to Player Manager's 2,600-player pool ([patches/ko2_bridge.s](patches/ko2_bridge.s)).
- **New Game Setup Speedup (~4.2× faster):** Bit-exact 68000 optimisations + Option A early position rejection ([patches/micro_opt.s](patches/micro_opt.s), [work/notes/newgame_setup.md](work/notes/newgame_setup.md)).
- **HAGA Loader Fixes:** `pp_nofade` (removes grey fade on loads/saves), `pp_bigram_cache` (4 MB+ safe), and PP uncached KRD `Fread` `Fseek`-offset fix.

## Build, Play & Package
- **Build:** `python3 tools/pmpatch.py` (writes `build/game/`, requires `vasmm68k_mot`, `originals/PLAYERME`, `games/queue/kick-off-2/originals/KICKOFF2/FILES/KRD`, and `work/{ko2_ram.bin,setup_ram.bin,DEMO92.DAT}`).
- **Play:** `tools/play.sh` (launches `build/play-patched/` on Hatari 2 MB STE; `--original`, `--machine`, `--ram`, `--fresh`, `--fast-forward`).
- **Package (HD & Standalone VHD):** `tools/package.sh` (writes deterministic `dist/PlayerManager_v1.1_patched_hd_<date>.zip` and standalone auto-booting `dist/PlayerManager_v1.1_patched_vhd_<date>.zip`).
- **Package (Floppy):** `python3 tools/mkfloppy.py` (writes self-booting 1.44 MB Atari FAT12 `spc=2` floppy `dist/PlayerManager_v1.1_floppy_<date>.st` + `.zip` with ~200 KB free for saves).
- **Notes & Benchmarks:** [PLAN.md](PLAN.md), [work/notes/newgame_setup.md](work/notes/newgame_setup.md), [work/notes/match_perf.md](work/notes/match_perf.md).

## v1.4 Release MD5s (`2026-11-29`)

| Item | MD5 |
|---|---|
| `dist/PlayerManager_v1.4_patched_hd_2026-11-29.zip` | `6e3374ef1c6d59f5371fcdbef44cf080` |
| `dist/PlayerManager_v1.4_patched_vhd_2026-11-29.zip` | `075b311505869afe6d24355500548f61` |
| `dist/PlayerManager_v1.4_disks_2026-11-29.zip` | `f489bb88744b12a2a8c0950bb7688c67` |
| `dist/PlayerManager_v1.4_disk1_2026-11-29.st` | `477f8aeef60ca183ff542ff7ea5ec40f` |
| `dist/PlayerManager_v1.4_disk2_2026-11-29.st` | `d8851bdd929920b956c26bcd833ff01a` |
| `build/game/FILES/PMEXT.BIN` | `89080051e5239567bb8c0b184d02e373` |
| `build/game/FILES/PMLA` | `13a0ab853208b91a50fd8d760bcb64a8` |
| `build/game/HAGA` | `5d573a9cd79de06588ce53da9aa44e05` |

## v1.3 Release MD5s (`2026-11-29`)

| Item | MD5 |
|---|---|
| `dist/PlayerManager_v1.3_patched_hd_2026-11-29.zip` | `be27fd9f73bf3f4ef45456b6f9b48e7a` |
| `dist/PlayerManager_v1.3_patched_vhd_2026-11-29.zip` | `32211a219e591292f369943311a4525e` |
| `dist/PlayerManager_v1.3_disks_2026-11-29.zip` | `ceeebda867a14f07a6d3ddc0163e2a09` |
| `dist/PlayerManager_v1.3_disk1_2026-11-29.st` | `43c6d213b094b6c2171704fe17e4689b` |
| `dist/PlayerManager_v1.3_disk2_2026-11-29.st` | `38bb16068d077ab8844c2c392d89f368` |
| `build/game/FILES/PMEXT.BIN` | `4d0f5ecffd986ad2aeee1f293c3d3b71` |
| `build/game/FILES/PMLA` | `8a04bfa286198d0cf47f081f756c1e87` |
| `build/game/HAGA` | `5d573a9cd79de06588ce53da9aa44e05` |

## v1.2 Release MD5s (`2026-11-29`)

| Item | MD5 |
|---|---|
| `dist/PlayerManager_v1.2_patched_hd_2026-11-29.zip` | `f9afa2658ebe3812ebbe2fdee613cfbf` |
| `dist/PlayerManager_v1.2_patched_vhd_2026-11-29.zip` | `644ed5150042e44b724129f7ea810ae9` |
| `dist/PlayerManager_v1.2_floppy_2026-11-29.st` | `147691491a9f8e22684891a6534787de` |
| `dist/PlayerManager_v1.2_floppy_2026-11-29.zip` | `cfa062ba7b8a5a4b06fb1712e0123f53` |
| `build/game/HAGA` | `5d573a9cd79de06588ce53da9aa44e05` |
| `build/game/FILES/PMLA` | `11a0c2d3c7c8d426a17ab68907623588` |

## v1.1 Release MD5s (`2026-11-27`)

| Item | MD5 |
|---|---|
| `dist/PlayerManager_v1.1_patched_hd_2026-11-27.zip` | `3c2ff584c962bedf1487f30e06b339c2` |
| `dist/PlayerManager_v1.1_patched_vhd_2026-11-27.zip` | `538dc183a85d0562d3b86b60d9cb77ec` |
| `dist/PlayerManager_v1.1_floppy_2026-11-27.st` | `dd54dbc3a8ee6fed6da1d34a835efb80` |
| `dist/PlayerManager_v1.1_floppy_2026-11-27.zip` | `26921cabd316a4fe734ad9b14f7bb5c9` |
| `build/game/HAGA` | `5d573a9cd79de06588ce53da9aa44e05` |
| `build/game/FILES/PMLA` | `d1c99dbac8189ac0e60c8f6ad9a3b28d` |
| `build/game/FILES/KO2ENG.BIN` | `934b13a84279197ab58d46312253f078` |
| `build/game/FILES/KO2HND.BIN` | `a3505e2d266ec54f926b300b88d6be73` |
| `build/game/FILES/PMCODE.BIN` | `b151b784eec464874beb2a0db9810fcb` |
| `build/game/FILES/KO2STE.BIN` | `5a974b7487423d32e51bf28ab0351ec8` |
| `build/game/FILES/AMIGASND.BIN` | `d5bd5ab3b9e1051ed23d2d778a718753` |
| `build/game/FILES/AMIGAP0.BIN` | `29cb99c7587974a2b2fb4a571c31eaa7` |

## v1.0 Release MD5s (`2026-11-26`)

| Item | MD5 |
|---|---|
| `dist/PlayerManager_v1.0_patched_hd_2026-11-26.zip` | `0dec01df2c2a018eec3fcc34c658eb8b` |
| `build/game/HAGA` | `1074342dd4a917bafdc7d2a031e9b088` |
| `build/game/FILES/PMLA` | `65c6932437515bc09c8f85b355d3ec93` |
| `build/game/FILES/KO2ENG.BIN` | `934b13a84279197ab58d46312253f078` |
| `build/game/FILES/KO2HND.BIN` | `a3505e2d266ec54f926b300b88d6be73` |
| `build/game/FILES/PMMATCH.BIN` | `573090dad53da0a8539136558de7a1ae` |

## Original Intake Files

| path | bytes | md5 |
|---|---:|---|
| PLAYERMA/FILES/D15RF.FIC | 66238 | c968ea4d4748982611f1104c3300c584 |
| PLAYERMA/FILES/D15RH.FIC | 66063 | 36d430583c4992db8adc6606be9d460d |
| PLAYERMA/FILES/PMLA | 80723 | 64edf2d956bc67bbfc37a9363e1b5953 |
| PLAYERMA/FILES/PRD | 159554 | c70f5cff9297698023b7ce370f4e0b03 |
| PLAYERMA/HAGA | 13448 | b34607ed9baecc5982a5a01ecaf5a3dd |
| PLAYERMA/LOG.TXT | 780 | 9b60f02578ffa3d6a46359bc9ec15ad0 |
| PLAYERMA/MANUAL.TXT | 23584 | 836b6dd45dff2a409cb3fe7fa846c77f |
| PLAYERMA/PLAYMA.PCH | 102470 | b5fc4c97fa3ee2f5d3bca9d41a4579a3 |
| PLAYERMA/README.TXT | 648 | 10b7acdc90d84096a4fcec26b3a7862e |
| PLAYERMA/RUNME.TOS | 4794 | ff1a60df5be0e78c4283101802af88ba |
| PLAYERME/FILES/D15RF.FIC | 66238 | c968ea4d4748982611f1104c3300c584 |
| PLAYERME/FILES/D15RH.FIC | 66063 | 36d430583c4992db8adc6606be9d460d |
| PLAYERME/FILES/PMLA | 79409 | 157f0423fab4e8bec2dbbb00457a69c5 |
| PLAYERME/FILES/PRD | 160038 | 6c9c2dd0251bd6370bf7f4a84d53211d |
| PLAYERME/HAGA | 13448 | b34607ed9baecc5982a5a01ecaf5a3dd |
| PLAYERME/LOG.TXT | 780 | 9b60f02578ffa3d6a46359bc9ec15ad0 |
| PLAYERME/MANUAL.TXT | 23584 | 836b6dd45dff2a409cb3fe7fa846c77f |
| PLAYERME/PLAYMA.PCH | 102470 | b5fc4c97fa3ee2f5d3bca9d41a4579a3 |
| PLAYERME/README.TXT | 648 | 10b7acdc90d84096a4fcec26b3a7862e |
| PLAYERME/RUNME.TOS | 4818 | a320e198918aa0340a4d8322f23004ac |
