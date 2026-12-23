# Player Manager (v1.5.10)

**v1.5.10** Fixed blue rectangles appearing over text when moving the mouse while
editing names in the Custom Nation Editor.

**v1.5.9** Fixed Custom Nation Editor text entry. Typed names display correctly and
pressing Return keeps the edited value. Use Save Now to write the slot.

**Original game:** Dino Dini / Anco Software (1990)  
**Status:** Done (v1.5.10 released — Custom Nation Editor & Shareable `.PMN` Export/Import)  
**Source:** PP's HAGA HD conversion (`originals/PLAYERME/`) + Atari ST *Kick Off 2* (`KRD`) + Amiga *Kick Off 2* audio/pitches  
**Requirements:** **2 MB RAM minimum** (Atari STE / Mega STE 2 MB+ runs the 50 FPS Amiga STE engine; plain 2 MB+ ST auto-falls back to Classic v1.0 ST match mode)

## Why

- **Small fictional 44-team league:** Stock *Player Manager* had only 44 clubs (`[10, 10, 12, 12]`, 18/22-week seasons) and a 1,500-player pool.
- **Older match engine & ST visuals/audio:** Used the pre-*Kick Off 2* match engine without aftertouch, banana shots, replays, pitch conditions, or referees, and lacked STE hardware scrolling, 12-bit Amiga pitches, and STE DMA sound.
- **Sluggish management UI & setup:** Menus thrashed Line-A mouse hide/show per field and New Game player generation was slow.
- **Single-player / single-country only:** No multi-country leagues, no hotseat multiplayer, no player fitness/fatigue, and no career honours tracking.

## What Was Done

### v1.5 — In-Game Custom Nation Editor & Shareable `.PMN` Export/Import
- **Main Menu Launcher & On-Demand Overlay (`FILES/PMEDIT.BIN` at `$0d0000`, `9.3 KB`):** Click **`CUSTOM NATION EDITOR (C)`** or press `C` right off the Main Menu. Loads into idle STE match RAM with zero impact on `PMLA` (`79,409` B exact ceiling) or `PMEXT.BIN`.
- **Full 6-Screen Nation Builder ([patches/pmedit.s](patches/pmedit.s)):**
  1. **Identity & Flag Designer:** Country Name, Cup Name, Division 1–4 labels, and 6 pixel-flag styles (*H-Tricolour*, *V-Tricolour*, *Cross*, *Saltire*, *Bicolour*, *Nordic Cross*) with 3 colours and live preview.
  2. **League Structure & Currency:** 3 or 4 divisions, configurable club counts (`10..24` per division, up to 92 total), Promotion/Relegation rules, Transfer Deadline week, custom 1–3 char Currency Symbol, and Exchange Rate multiplier (`×1`..`×2000`).
  3. **Clubs & Home/Away Kits:** 2-column club list per division with inline rename and built-in Home/Away Kit Designer with live jersey preview.
  4. **Surname Pool:** Paged 183-surname inline editor + one-click Seed from England, Scotland, Italy, or Spain.
  5. **Custom Slots (1–4) & Clone:** Save-as-you-go (`S` / `SAVE NOW`) to `FILES/LG_CST1..4.BIN`, clone any built-in country as a template, with unsaved-changes guard on exit.
  6. **Shareable `.PMN` Export / Import:** Export compact (~3.3 KB) `.PMN` nation packs directly to a blank floppy (`A:\` / `B:\`) or HD `FILES\` for easy online sharing, and import any `.PMN` pack into a custom slot.
- **New Game Custom Nations Picker ([patches/countries.s](patches/countries.s)):** Press `5` or click **`5. CUSTOM NATIONS`** on the Country Picker to launch 1–4 player careers in any saved custom nation (IDs `4..7`, persisted in savegames) with live custom currency formatting.

- **v1.0 — 92-Club 1989–90 English League & Native Kick Off 2 Match Engine (`patches/league92.s`, `patches/ko2_bridge.s`, `patches/micro_opt.s`):**
  - Expanded to 92 clubs (`[20, 24, 24, 24]`), 2,600-player pool, 38/46-week Berger fixtures, 3-up/3-down, 92-team Cup, and `DEMO92.DAT`.
  - Ported the genuine **Kick Off 2** match engine (`$010000` overlay) with aftertouch, replays (`R`), live tactics (`1`–`4`), referees, pitch conditions, Cup Extra Time, Play-in-Position / Play-as-Team, and full stat/card/injury/scorer commit back to PM.
  - **~4.2× faster New Game setup** plus HAGA loader fixes (`pp_nofade`, `pp_bigram_cache`, uncached KRD `Fseek` fix).
- **v1.1 — Atari STE Amiga Visuals, DMA Audio & Fast UI (`patches/ko2_ste.s`, `patches/ui_fast.s`, `patches/kit_picker.s`):**
  - Triple-buffered **50/60 FPS full-screen 320×200 STE hardware-scrolled Amiga pitch engine** (`AMIGAP0..3.BIN`, 12-bit palettes, 160 KB pre-trimmed/masked 4bpp sprite cache, 160 KB 5-scale transparent vector radar, NFSR Blitter HUD), with auto 50 Hz PAL match switch and live `H` 50/60 Hz toggle.
  - **STE DMA Audio** (`AMIGASND.BIN`, 17 Amiga 8-bit PCM SFX @ 6,258 Hz mono, zero Timer-A overhead).
  - Authentic 1989–90 Home/Away kits for all clubs with perceptual RGB clash avoidance, New Game Kit Picker, KO2 Pre-Match screen (`ko6.men`), and near-instant single-screen 92-team UI with `0%–100%` progress bars.
- **v1.2 — 1989–90 Multi-Country Edition (`patches/countries.s`):**
  - New Game Flag Country Picker for **England** (92 clubs, 4 divs, FA Cup, £), **Scotland** (38 clubs, genuine 3-div SFL, Scottish Cup, £), **Italy** (74 clubs, Serie A/B + parallel C1/A & C1/B, Coppa Italia, Lire), and **Spain** (80 clubs, 4 divs, Copa del Rey, Pesetas) via external packs `FILES/LG_{ENG,SCO,ITA,ESP}.BIN` with era-accurate surnames and currencies.
- **v1.3 — 1–4 Player Hotseat Multiplayer & 2-Disk 800 KB Floppy (`patches/hotseat.s`):**
  - 1–4 human managers in the same Tier 3 division with turn handoffs, **2-Player Head-to-Head Kick Off 2 matches** (Port 1 vs Port 0), live **Pass-the-Mouse** human-to-human transfer negotiations, and backward-compatible `"HS13"` save tail.
  - **2-Disk 800 KB DS/DD (`80×10×2`) Floppy Edition** with dual-drive `A:`+`B:` auto-detection (zero swaps) and clean single-drive swap prompts.
- **v1.4 — "Squad & Season Edition" (`patches/season14.s`):**
  - Per-player **Match Fitness (0–100%)** across all 2,600 players (bars on *Select Team*, `%` on *The Squad*, tired `<75%` Pace/Agility/Stamina scaling in matches), benched-player morale loss & transfer requests, one-click **`LAST XI`** (`L`), **Division Top Scorers** (`S`), **5-Match Club Form (`W/D/L`)**, **Career Honours** (`H`), direct unsolicited H2H transfer approaches, Transfer Deadline countdown, and backward-compatible `"PM14"` save tail.

## How It Works

- **Loader & static patching (`tools/pmpatch.py`):** Patches PP's `FILES/PMLA` (kept at its exact `79,409`-byte HAGA ceiling) and `HAGA` (32-bit-clean `phystop >> 19` RAM clamp, `pp_nofade`, `pp_bigram_cache`).
- **Modular 2 MB+ overlay architecture:**
  - `FILES/PMEXT.BIN` (`$16C000–$173FFF`): Resident extension overlay housing `countries.s`, `hotseat.s`, and `season14.s`.
  - **Match overlay swap:** On match entry (`$018E86`), disarms PM's IKBD `mousevec` and `_vblqueue`, loads `KO2ENG.BIN` + `KO2HND.BIN` + `KO2STE.BIN` + `KRD` + `AMIGASND.BIN` + `AMIGAP0..3.BIN` (using `$0D0000–$169FFF` for triple ring buffers, sprite cache, and radar), and restores `PMCODE.BIN` + hooks at Full Time.
- **Deeper documentation:** [`PLAN.md`](PLAN.md), [`patches/README_HD.TXT`](patches/README_HD.TXT), and `work/notes/` (`newgame_setup.md`, `match_perf.md`, `surnames_1990.md`).

## Files Needed

**Primary (`originals/PLAYERME/`, PP's HAGA English build, git-ignored; `PLAYERMA` also archived):**

| Path | Bytes | MD5 |
|---|---:|---|
| `PLAYERME/FILES/D15RF.FIC` | 66,238 | `c968ea4d4748982611f1104c3300c584` |
| `PLAYERME/FILES/D15RH.FIC` | 66,063 | `36d430583c4992db8adc6606be9d460d` |
| `PLAYERME/FILES/PMLA` | 79,409 | `157f0423fab4e8bec2dbbb00457a69c5` |
| `PLAYERME/FILES/PRD` | 160,038 | `6c9c2dd0251bd6370bf7f4a84d53211d` |
| `PLAYERME/HAGA` | 13,448 | `b34607ed9baecc5982a5a01ecaf5a3dd` |
| `PLAYERME/LOG.TXT` | 780 | `9b60f02578ffa3d6a46359bc9ec15ad0` |
| `PLAYERME/MANUAL.TXT` | 23,584 | `836b6dd45dff2a409cb3fe7fa846c77f` |
| `PLAYERME/PLAYMA.PCH` | 102,470 | `b5fc4c97fa3ee2f5d3bca9d41a4579a3` |
| `PLAYERME/README.TXT` | 648 | `10b7acdc90d84096a4fcec26b3a7862e` |
| `PLAYERME/RUNME.TOS` | 4,818 | `a320e198918aa0340a4d8322f23004ac` |

**Additional build inputs (git-ignored):**
- Atari ST *Kick Off 2*: `games/queue/kick-off-2/originals/KICKOFF2/FILES/KRD` + extracted `work/{ko2_ram.bin,setup_ram.bin,DEMO92.DAT}`
- Amiga *Kick Off 2*: `work/amiga/extracted/{sounds,pitches.dat}`

## Build, Run & Package

```sh
python3 tools/pmpatch.py                        # builds into build/game/
tools/run.sh [ste|st|megaste|tt|falcon|orig]    # standard Hatari launcher (default: ste 2 MB)
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]   # standalone auto-booting .vhd from dist/
tools/run_floppy.sh [ste|st|megaste|tt|falcon]     # 2-disk 800 KB floppy set from dist/
tools/play.sh [--original] [--machine ste|megaste|st] [--ram 2048|4096] [--fresh]
bash tools/package.sh                           # HD zip + standalone 8 MB .vhd
python3 tools/mkfloppy.py                       # 2-disk 800 KB DS/DD floppy set
```

Outputs in `dist/` (latest packaged release: `v1.5.10`):
- `PlayerManager_v1.5.10_patched_hd_<date>.zip` — HD folder
- `PlayerManager_v1.5.10_patched_vhd_<date>.zip` — standalone 8 MB auto-booting `.vhd`

## Compatibility & Notes

- Verified in **Hatari** across:
  - **2 MB & 4 MB Atari STE (TOS 1.62) / Mega STE (TOS 2.06):** Full Enhanced `KO2STE.BIN` (50/60 Hz Amiga pitch + DMA audio).
  - **2 MB+ Atari ST (TOS 1.04):** Classic ST match mode auto-fallback.
  - **4 MB Atari TT 030 (TOS 3.06):** Classic ST 68030 match mode (no Blitter guard, 68030-clean `D15RF`/`D15RH` vectors, HAGA PMMU bypass, `$0d0000` overlay reload bounce).
  - **14 MB Atari Falcon 030 (TOS 4.02, RGB & VGA):** Full Enhanced `KO2STE.BIN` with VIDEL ST-Low auto-switch, Falcon crossbar (`$ff8930`/`$ff8937`), cookie-free 68030 I+D `cflush`, and `$0d0000` overlay reload bounce. *(Minor cosmetic note: Falcon VGA menu is shifted ~30px right; RGB is centered.)*
- Verified on **MiSTerFPGA** across 2 MB & 4 MB Atari STE/ST with real ACSI `HDDRIVER` `.vhd` and the 2-disk 800 KB DS/DD floppy set. *(Real TT/Falcon hardware verification remains open.)*
- Includes real-hardware/MiSTer hardening: IKBD/VBL disarm during overlay loads, `XBIOS Ongibit($06)` floppy motor deselect, and 32-bit-clean HAGA RAM clamp.
