# Double Dragon Arcade — Full Port Roadmap (1 MB Atari STE)

This roadmap takes *Double Dragon Arcade* from the committed Mission 1 vertical slice proof of concept (`ca1b0c41`, `build-db928bad5e94` / `m1-slice-d8a93a24684d`) to a complete, arcade-faithful **4-mission, 2-player simultaneous co-op** native 68000 Atari STE port.

---

## Guiding Principles

1. **Port, don't invent.** Every tile, sprite, palette, enemy wave, AI rule, friendly-fire rule, weapon interaction, and sound traces directly to the 1987 Technos Japan arcade ROM (`games/0-abandoned/double-dragon/alt/mame/ddragon.zip`, `21j-*` parent set).
2. **1 MB Atari STE (TOS 1.62) at 50 Hz baseline.** All RAM, Blitter, and DMA budgets must fit comfortably on a stock 1 MB STE with TOS 1.62 before targeting higher-spec STs.
3. **2-Player Simultaneous Co-Op with Friendly Fire is mandatory, not optional.** Billy & Jimmy Lee drop-in co-op, arcade friendly fire, co-op hair-grab assist, and the iconic Mission 4 final duel are core defining features of *Double Dragon*.
4. **Evidence after every edit.** Every phase ends with automated Hatari checks, visual inspection of live gameplay captures (plus MAME side-by-side contact sheets), and real `.wav` audio listening checks.

---

## Architecture & 1 MB STE Reality Check

Measured directly from the current Mission 1 PoC (`build-db928bad5e94`):

- **Estimated 1 MB STE RAM footprint:** `892,125 B` (**~871.2 KB**, leaving `~153 KB` gross before TOS — tight in real TPA).
- **`DATA/` total:** `680,113 B` (`664.2 KB`), dominated by **`M1_SPR.BIN`: `502,484 B` (`490.7 KB`, 375 pre-baked R+L sprites)** and **`M1_TILES.BIN`: `67,840 B` (`66.3 KB`, 530 tiles)**.

Exact `M1_SPR.BIN` breakdown (`hdr=6,004 B`, `pix=397,184 B`, `msk=99,296 B`):

| Sprite Group | Count | Bytes | KB | Palette-Variant Opportunity |
| --- | ---: | ---: | ---: | --- |
| `BILLY` | 98 | 128,128 | 125.1 | Shared base for **Jimmy Lee (2P)** & M2 boss **Jeff** |
| `ABOBO` | 56 | 100,716 | 98.4 | Deduplicate **Black Mohawk / Green Abobo** from Bald Tan base |
| `RBLK` | 62 | 78,312 | 76.5 | Deduplicate **Black Roper** from White Roper base |
| `WILL` | 48 | 62,528 | 61.1 | Core grunt shared across Missions 1–4 |
| `ROPER` | 46 | 58,696 | 57.3 | Core grunt shared across Missions 1–4 |
| `LINDA` | 34 | 40,044 | 39.1 | Core grunt shared across Missions 1–4 |
| `WALL` | 4 | 11,494 | 11.2 | Mission 1-only |
| `MARIAN` | 8 | 9,598 | 9.4 | Intro / Ending cutscene only |
| `DOOR` | 2 | 4,832 | 4.7 | Mission 1-only |
| `DRUM` | 4 | 4,544 | 4.4 | Shared prop |
| `WHIP` | 7 | 2,692 | 2.6 | Shared weapon |
| `GO` / `KNIFE` / `HIT` / `BAT` | 6 | 896 | 0.9 | Shared UI/FX/weapons |

**Why Phase 1 strengthens the vertical slice before Missions 2–4:**
- Duplicating pre-baked `BILLY` (`125.1 KB`) for **Jimmy Lee** would overflow 1 MB STE immediately.
- Sharing sprite geometry + masks and doing a fast 68k bitplane color-remap into a tiny (`~2 KB`) scratch buffer before Blitter draw eliminates **`~150+ KB`** of duplicate RAM in Mission 1 alone (RBLK ← ROPER, Black Abobo ← Abobo) and unlocks **Jimmy Lee**, **Green Abobo**, and **Jeff** for near-zero extra sprite RAM.
- Refactoring `p1_*` into `players[2]`, enemy AI into `EN_TARGET`, and camera/scroll math into 2P tether **once** in Mission 1 means Missions 2–4 are built 2P-native from Day 1 instead of being retrofitted later.
- Optimizing scroll FPS (`36.7 fps` today vs `47.16 fps` idle) under worst-case **2P + 4 enemies + weapons** Blitter load sets the real performance budget before adding Missions 2–4 hazards.

---

## Phases

### Phase 1 — Strengthen the Mission 1 Vertical Slice (RAM, 2P Co-Op + Friendly Fire, 50 fps)

#### 1A. Sprite Palette-Remap Sharing & Multi-Mission Streaming
- Deduplicate palette-swapped characters using shared sprite geometry + masks and a fast 68k bitplane color-remap into a `~2 KB` scratch buffer before Blitter draw:
  - **Jimmy Lee** ← Billy (`BILLY`)
  - **Black Roper** ← White Roper (`ROPER`)
  - **Black Mohawk / Green Abobo** ← Bald Tan Abobo (`ABOBO`)
  - *(Ready for Phase 2)* **Jeff** ← Billy (`BILLY`)
- Split assets into shared **`CORE_SPR.BIN`** (Billy/Jimmy base, core grunts, shared weapons/FX) and per-mission **`M{1..4}_TILES.BIN`**, **`M{1..4}_MAP.BIN`**, **`M{1..4}_PAL.BIN`**, **`M{1..4}_SPR.BIN`**, and **`M{1..4}_MUS.BIN`**, loaded and `Mfree`'d cleanly between missions.

#### 1B. 2-Player Simultaneous Co-Op (Billy & Jimmy) with Arcade Friendly Fire
- Refactor `p1_*` globals (`src/combat.s`) into a 2-slot `players[2]` struct (`PL_SIZE`) so all combat, physics, weapons, climbing, and rendering share one code path across both brothers.
- **Dual Input & Drop-In**:
  - STE **JagPad Port A + Port B**, **ST Joystick Port 1 + Port 0**, and **split keyboard**.
  - Live mid-game 2P drop-in (`INSERT COIN` → Jimmy joins) driving the already-reserved 2P HUD (Jimmy portrait, lives, score, and 5-block HP bar).
- **ROM-Verified Friendly Fire** (`21j-1.26` / `21j-2-3.25`):
  - PvP punches, kicks, back elbows, headbutts, jump kicks, bat/whip hits, thrown oil drums/knives, and knockdowns.
  - Co-op hair-grab assist (one brother holds an enemy in lock while the other strikes them).
- **2P Camera Tether & Elevation Framing**:
  - Horizontal screen-edge tether clamping both players within the active viewport, scroll-lock advancement rules, and vertical `cam_y` framing across street level and Screen 4 roof ledge.
- **2P Enemy AI & Wave Scaling**:
  - Replace hardcoded `p1_*` enemy targeting with nearest/active player selection (`EN_TARGET`).
  - Match 1987 arcade 2P enemy wave counts and spawn timing from `21j-1.26`.

#### 1C. Engine Smoothness Under 2P Load & M1 Polish
- Profile and optimize scroll/dirty-rect/Blitter rendering to lift `fps_scroll` from **`36.7 fps`** toward **`45–50 fps`** under worst-case 2P + 4 enemies + weapons load.
- Fix minor M1 visual polish: draw the standing red oil drum during ticks `0..3` (`f71`) of `PST_LIFT`/`EST_LIFT`.
- Re-run live `.wav` audio audit across all M1 SFX (including jump-kick, pickups, bat/whip/hit impacts) plus City Slums, Boss Theme, and Clear themes using `tools/media_checks.py wav` and direct listening.

**Gate:** Expanded `m1-slice` automated test verifies 2P drop-in, Jimmy remap sprites, friendly fire hits/knockdowns, co-op hair-grab assist, 2P camera tether, 1 MB STE RAM headroom, scroll FPS, and live `.wav` audio.

---

### Phase 2 — Mission 2: Industrial Factory
- Extract M2 tiles, palettes, screen maps, multi-tier elevation, fences, conveyor belt, pit hazard, and elevator lift from `ddragon.zip`.
- Port M2 enemy waves (1P & 2P), new props/weapons (dynamite, crates, boulders), and boss **Jeff** (reusing Billy/Jimmy geometry via Phase 1A palette remap).
- **Gate:** `m2-slice` automated check + side-by-side `[MAME reference | STe capture]` contact sheet.

---

### Phase 3 — Mission 3: Woods, Bridge & Cave
- Extract M3 forest, broken bridge, pit falls, cave transition, palettes, and screen maps from `ddragon.zip`.
- Port M3 waves (1P & 2P), boulders, **Green Abobo** / multi-Abobo encounters (via Phase 1A palette remap), and cave boss encounter.
- **Gate:** `m3-slice` automated check + side-by-side `[MAME reference | STe capture]` contact sheet.

---

### Phase 4 — Mission 4: Shadow Boss Hideout, Ending & 2P Final Duel
- Extract M4 temple/hideout tiles, palettes, moving brick-wall traps, and spear walls from `ddragon.zip`.
- Port final waves (1P & 2P), **Machine-Gun Willy** boss (gunfire + reload + knockdown), Marian rescue & ending sequence.
- Port the iconic **2-Player Billy vs. Jimmy Final Duel** when both brothers defeat Willy.
- **Gate:** `m4-slice` + end-to-end Mission 1→4 playthrough checks (both 1P and 2P).

---

### Phase 5 — Audio Fidelity, Release Packaging & Real-Hardware Verification
- Complete YM2151 (OPM) arcade music tracks for Missions 2–4, Ending, and Final Duel + live `.wav` verification for every track and SFX.
- Add discreet `enhanced by dad_prg vX.Y` credit on the title screen.
- Build release packages: HD zip, standalone auto-booting `.vhd` (registered in `tools/make_game_vhds.py`), and evaluate/package `.st` + `.msa` floppy (`tools/check_floppy.py`).
- Run `.omp/skills/st-prerelease-check/SKILL.md` hardware checks: 1 MB & 4 MB STE TOS 1.62 ACSI VHD cold boot, Mega STE 16 MHz TOS 2.06, Falcon 030 TOS 4.02, Blitter HOG `<= 0.5 ms` vs. IKBD ACIA.
