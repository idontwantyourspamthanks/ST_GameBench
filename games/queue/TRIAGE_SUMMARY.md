# Game Queue — 1 MB 8 MHz STE (TOS 1.62) Triage Summary

Baseline VBL budget and 1 MB STE improvement triage across all **41** queued games in `games/queue/` (excluding `steve-outrun-local`, which is git-ignored as a third-party project). All measurements were captured with [`tools/triage_probe.py`](../../tools/triage_probe.py) in headless Hatari (`--machine ste --tos tos/TOS_1_62.img --memsize 1024 --sound 50066`, 1 VBL = **160,256 cycles** at 8 MHz 50 Hz PAL).

Individual detailed reports live in `games/queue/<slug>/TRIAGE.md`.

---

## Master Triage Table (All 41 Games)

| Slug | Title | Loader | 1 MB STE Boot | Measured FPS | VBLs/frame | Busy VBLs | STE HW Active? | Top Bottleneck | Recommended 1 MB STE Fix |
|---|---|---|---|---|---|---|---|---|---|
| [damocles](damocles/TRIAGE.md) | Damocles | Gamex | PASS | ~43.2 | ~1.16 | ~0.68 / frame | No | VBL-wait spin (`41.1%`) + 3D transform (`32.5%`) | STE Blitter clears/fills + triple-buffering |
| [pacmania](pacmania/TRIAGE.md) | Pacmania | Gamex | PASS | ~24.9 | ~2.01 | ~1.81 / frame | No | Byte-wise isometric playfield redraw (`49.7%`) | STE Blitter playfield copy + sprites (→ 50 fps) |
| [rick-dangerous](rick-dangerous/TRIAGE.md) | Rick Dangerous | Gamex | PASS | ~25.0 | ~2.00 | ~0.35 / frame | No | Redundant dual VBL-wait loops (`82.5%` idle) | Remove redundant VBL wait + halve physics step (→ 50 fps) |
| [black-lamp](black-lamp/TRIAGE.md) | Black Lamp | PP HAGA | PASS | ~8.9 | ~5.61 | ~2.17 / frame | No | VBL cap (`$80d4`) + `movem.l` copy (`12.3%`) + CPU sprites (`19.5%`) | Lower VBL cap + Blitter copy/sprites (→ 16.7–25 fps) |
| [goal](goal/TRIAGE.md) | Goal! | Floppy | PASS | ~50.0 (beam) | ~1.04 | ~1.03 / frame | No | `ror.l` sprite blitter (`12.4%`) + Timer A YM SFX (`6.4%`) | STE DMA SFX + Blitter sprites + HD/VHD port |
| [fire-and-ice](fire-and-ice/TRIAGE.md) | Fire and Ice | PP HAGA | PASS | 50 Hz VBL-sync | ~1.0 | 0.18 / VBL | No | Timer B palette split (`8.8%`) | STE HScroll (`$ff8265`) + double-buffering + DMA audio |
| [kick-off](kick-off/TRIAGE.md) | Kick Off | PP HAGA | PASS | 50 Hz VBL-sync | ~1.0 | 0.47 / VBL | No | EOR sprite draw (`11.8%`) | STE HScroll + double-buffering + Blitter sprites + DMA SFX |
| [kick-off-2](kick-off-2/TRIAGE.md) | Kick Off 2 | PP HAGA | PASS | Single-buf (`0` flips) | — | 0.61 / VBL | Blitter probed | Pitch/overlay draw (`13.1%`) + shifted sprites (`10.8%`) | Offload sprite shifts to Blitter + double-buffering |
| [xenon-2](xenon-2/TRIAGE.md) | Xenon 2 | PP HAGA | PASS | Single-buf (`0` flips) | — | 0.60 / VBL | No | Unrolled bg strip copy (`37.2%`) + scanline sync (`39.9%`) | STE Blitter bg copy & sprite shifts |
| [mega-lo-mania](mega-lo-mania/TRIAGE.md) | Mega Lo Mania | PP HAGA | PASS | Single-buf (`0` flips) | — | 0.73 / VBL | No | Masked sprite/water blit (`42.1%`) + preshifting (`18.4%`) | Route speech/SFX to STE DMA + unlock simultaneous music+SFX+speech |
| [speedball-2](speedball-2/TRIAGE.md) | Speedball 2 | PP HAGA | PASS | Single-buf (`0` flips) | — | 0.93 / VBL | No | `movem.l` block copy (`18.0%`) + sprite shifts (`9.8%`) | STE Blitter block copy & sprite shifts |
| [speedball](speedball/TRIAGE.md) | Speedball (*Speedboat Assassin*) | PP HAGA | PASS | Single-buf (`0` flips) | — | ~0.88–1.0 / VBL | No | Object sort/collision (`25.3%`) + block fill (`12.0%`) | STE Blitter clear/copy/sprites + optimize sort |
| [double-dragon](double-dragon/TRIAGE.md) | Double Dragon | PP HAGA | PASS | Single-buf (`0` flips) | — | 0.93 / VBL | No | Byte-stride screen scroll/copy (`57.6%`) | STE HScroll (`$ff8265`/`$ff820f`) + Blitter sprites + double-buffer |
| [dungeon-master](dungeon-master/TRIAGE.md) | Dungeon Master (`DMHAGA`) | PP HAGA | PASS | Single-buf (`0` flips) | — | 0.92 / VBL | No | 4-plane viewport/wall blit (`26.8%`) | STE Blitter viewport blits + 1 MB streamed DMA audio |
| [baby-jo](baby-jo/TRIAGE.md) | Baby Jo - Going Home | Floppy | PASS | Single-buf (`0` flips) | — | 0.94 / VBL | No | Software bitplane-shifted scroll/tiles (`47.3%`) | STE HScroll (`$ff8265`/`$ff820f`) + Blitter + double-buffer |
| [little-computer-people](little-computer-people/TRIAGE.md) | Little Computer People | Floppy | PASS | Single-buf (VDI) | — | 0.83 / VBL | No | 10,294× `Super()` timer polls (`26.1%` + `38.6%` ROM) | Eliminate `Super()` polling + `move.l` Blitter copy |
| [super-hang-on](super-hang-on/TRIAGE.md) | Super Hang-On | Floppy | PASS | ~16.7 (single-buf) | ~3.0 | ~2.94 / frame | No | Byte-wise masked sprite blitter (`22.9%`) + clear (`12.3%`) | STE Blitter clear/road/sprites + double-buffer (→ 25 fps) + DMA SFX |
| [carrier-command](carrier-command/TRIAGE.md) | Carrier Command | Gamex | PASS (menu) | ~12.6 | ~3.98 | ~3.53 / frame | No | Polygon span rasterizer (`38.0%`) + clear (`6.4%`) | STE Blitter clears/solid+halftone spans + `divs.w` LUT |
| [chase-hq-2](chase-hq-2/TRIAGE.md) | Chase HQ 2 | PP HAGA | PASS | ~8.2 | ~6.07 | ~6.07 / frame | No | Masked sprite/billboard blits (`34.2%`) + road copy (`15.3%`) | STE Blitter sprites/road (non-HOG for Timer B) + `divu.w` LUT |
| [interphase](interphase/TRIAGE.md) | Interphase | Gamex | PASS | ~7.93 | ~6.30 | ~6.30 / frame | No | 3D span rasterizers (`32.4%`) + `divs.w` projection (`19.5%`) | Reciprocal LUT projection + Blitter clears + STE DMA audio |
| [mercenary-3](mercenary-3/TRIAGE.md) | Mercenary 3 | Gamex | PASS (bypass 2MB) | ~6.58 | ~7.60 | ~7.05 / frame | No | 3D transform (`10.4%`) + clipping (`9.2%`) + line plot (`4.3%`) | Blitter clears + triple-buffering (target ~8–9 fps) |
| [toyota-celica-gt-rally](toyota-celica-gt-rally/TRIAGE.md) | Toyota Celica GT Rally | Floppy | PASS | ~5.2 (single-buf) | ~9.7 | ~8.97 / frame | No | `ror.l`/`lsr.w` software blitter (`42.5%`) + screen copy (`11.4%`) | STE Blitter + `$ff8201/$03` page-flipping + DMA audio |
| [frontier-elite-2](frontier-elite-2/TRIAGE.md) | Frontier: Elite II | Gamex | PASS | ~1.4 | ~36.4 | ~36.4 / frame | No | 3D transform/proj (`28.9%`) + rasterizer (`9.7%`) | Blitter clears/fills + LOD culling + static-frame skip |
| [driller](driller/TRIAGE.md) | Driller | Gamex | PASS | On-demand | — | ~93.7 (burst) | No | Polygon rasterizer (`11.6%`) + offscreen copy (`10.5%`) | Blitter viewport copy/fills + `$ff8201/$03` double-buffering |
| [castle-master](castle-master/TRIAGE.md) | Castle Master | Floppy | PASS | Single-buf (`0` flips) | — | 1.00 / VBL (burst) | No | Polygon span shifts (`23.5%`) + clear (`11.9%`) + copy (`10.9%`) | Hardware `$ff8201/$03` double-buffering + Blitter clear/spans |
| [atf-2](atf-2/TRIAGE.md) | ATF 2 | PP HAGA | PASS (menu) | Menu (`0` flips) | — | 0.06 / VBL | No | Blocked on mouse-driven ops menu | Profile 3D flight with relative mouse; Blitter 3D fills |
| [b17-flying-fortress](b17-flying-fortress/TRIAGE.md) | B-17 Flying Fortress | PP HAGA | PASS (menu) | Menu (`0` flips) | — | 0.12 / VBL | No | Blocked on mouse-driven bomber select | Profile 3D flight with relative mouse; Blitter 3D/cockpit |
| [brat](brat/TRIAGE.md) | Brat | PP HAGA | PASS (menu) | Menu (`0` flips) | — | 0.60 / VBL | No | Full-screen `move.l` copy (`32.0%`) + `YM_MIRROR` crit | Blitter screen copies/shifts + STE DMA audio |
| [cannon-fodder](cannon-fodder/TRIAGE.md) | Cannon Fodder | PP HAGA | PASS (intro) | Intro (`0` flips) | — | 0.65 / VBL | No | ACIA polling (`33.6%`) + Timer A YM `movep.l` (`30.7%`) | Replace Timer A `movep.l` sample player with STE DMA audio |
| [f19-stealth-fighter](f19-stealth-fighter/TRIAGE.md) | F19 Stealth Fighter | PP HAGA | PARTIAL | Menu (`0` flips) | — | N/A | No | Blocked at `Mission assignment` menu + 7 `YM_MIRROR` crits | Debug mission launch stall + fix YM mirrors + Blitter 3D |
| [mean-streets](mean-streets/TRIAGE.md) | Mean Streets | PP HAGA | BLOCKED | — | — | — | — | Randomized manual copy-protection at `Starting GOS` | Patch/bypass copy protection in `MSD` and re-triage |
| [zool](zool/TRIAGE.md) | Zool | PP HAGA | FAIL (1 MB) / PASS (2 MB) | Single-buf (2 MB) | — | 0.34 / VBL (2 MB) | Yes (Blitter + HScroll) | Hangs entering World 1 on 1 MB STE (RAM footprint) | Trim HAGA/asset RAM footprint so World 1 fits in 1 MB |
| [f1gp](f1gp/TRIAGE.md) | Formula One Grand Prix | PP HAGA | FAIL | — | — | — | — | Halts on black screen (`ASO` requires 3.2 MB RAM) | Bypass `ASO` video on 1 MB STE + guard `$ff8e21` |
| [black-tiger](black-tiger/TRIAGE.md) | Black Tiger | Plain PRG | FAIL (1.62) / PASS (2.06) | Single-buf (2.06) | — | 0.77 / VBL (2.06) | No | Crashes (3 bombs) on TOS 1.62; byte-wise copy (`29.6%`) | Fix Klaz loader TOS 1.62 crash + STE HScroll & Blitter |
| [sim-city](sim-city/TRIAGE.md) | Sim City | Plain PRG | FAIL (1.62) / PASS (2.06) | Single-buf (2.06) | — | 0.77 / VBL (2.06) | No | Crashes (2–3 bombs) on TOS 1.62; Klaz `OS.DAT` (`~25%`) | Fix TOS 1.62 crash + bypass `OS.DAT` on STE TOS |
| [armour-geddon](armour-geddon/TRIAGE.md) | Armour-Geddon | Gamex | FAIL (GEMDOS) | — | — | — | — | `D15R_5F.FIC`/`5H.FIC` rejects Hatari GEMDOS `C:` | Boot via 8 MB HDDRIVER `.vhd` (`--acsi 0=`) or patch GEMDOS I/O |
| [chase-hq](chase-hq/TRIAGE.md) | Chase HQ | Gamex | FAIL (GEMDOS) | — | — | — | — | `D15R_H5.FIC` exits to TOS desktop under GEMDOS `C:` | Boot via 8 MB HDDRIVER `.vhd` (`--acsi 0=`) or patch GEMDOS I/O |
| [elite](elite/TRIAGE.md) | Elite | Gamex | FAIL (GEMDOS) | — | — | — | — | `D15R_F4.FIC`/`HH4.FIC` exits to TOS desktop under GEMDOS `C:` | Boot via 8 MB HDDRIVER `.vhd` (`--acsi 0=`) or patch GEMDOS I/O |
| [legend-of-valour](legend-of-valour/TRIAGE.md) | Legend of Valour | Gamex | FAIL (2MB+GEMDOS) | — | — | — | — | Gamex `Min RAM: 2MB !` + `D15R` rejects GEMDOS `C:` | Strip Gamex/D15R for 1 MB GEMDOS I/O or ACSI `.vhd` at 2 MB |
| [operation-stealth](operation-stealth/TRIAGE.md) | Operation Stealth | Gamex | FAIL (GEMDOS) | — | — | — | — | `D15R_F4.FIC`/`HH4.FIC` exits to desktop under GEMDOS `C:` | Boot via 8 MB HDDRIVER `.vhd` (`--acsi 0=`) or patch GEMDOS I/O |
| [rick-dangerous-2](rick-dangerous-2/TRIAGE.md) | Rick Dangerous 2 | Gamex | FAIL (GEMDOS) | — | — | — | — | `D15R_5F.FIC`/`5H.FIC` explicitly requires PP/AHDI/HDDRIVER | Boot via 8 MB HDDRIVER `.vhd` (`--acsi 0=`) or patch GEMDOS I/O |

---

## Priority Groupings for Next Work

### 1. High-ROI 2D & Smoothness Candidates (Near 50 fps or Capped at 25 fps)
- **`damocles`** (~43.2 fps, 0.68 busy VBLs/frame): Triple-buffering + STE Blitter clears/fills can push this to a locked 50 fps.
- **`rick-dangerous`** (~25.0 fps, 0.35 busy VBLs/frame): Massive 82.5% VBL-wait spin across two wait loops — removing the redundant wait and halving the physics step yields locked 50 fps immediately.
- **`pacmania`** (~24.9 fps, 1.81 busy VBLs/frame): 49.7% of CPU is spent in a byte-by-byte playfield redraw; STE Blitter copy/sprites can unlock 50 fps.
- **`black-lamp`** (~8.9 fps, 2.17 busy VBLs/frame): Artificially capped + 31.8% in `movem.l` playfield copy and CPU sprite shifts; STE Blitter + lowering the cap targets 16.7–25 fps.
- **`double-dragon`** (0.93 busy VBLs/VBL), **`baby-jo`** (0.94 busy VBLs/VBL), **`xenon-2`** (0.60 busy VBLs/VBL), **`speedball-2`** (0.93 busy VBLs/VBL), **`kick-off-2`** (0.61 busy VBLs/VBL): All spend 18–58% of CPU in software scrolling, `movem.l` copies, or CPU-shifted sprites that map directly to STE HScroll (`$ff8265`/`$ff820f`) and Blitter.

### 2. 3D & Racing Heavy Renderers (Multi-VBL Speedup Candidates)
- **`super-hang-on`** (~16.7 fps, 2.94 busy VBLs/frame) & **`chase-hq-2`** (~8.2 fps, 6.07 busy VBLs/frame) & **`toyota-celica-gt-rally`** (~5.2 fps, 8.97 busy VBLs/frame): Classic software road/sprite scalers; STE Blitter (non-HOG when Timer B is active) + double-buffering + `divu.w` LUTs + STE DMA engine/SFX.
- **`carrier-command`** (~12.6 fps), **`interphase`** (~7.9 fps), **`mercenary-3`** (~6.6 fps), **`frontier-elite-2`** (~1.4 fps), **`driller`** / **`castle-master`**: 3D polygon/line engines where STE Blitter viewport clears/span fills, reciprocal-Z LUTs, cockpit/LOD culling, and fixed-timestep decoupling apply directly.

### 3. Already 50 fps / STE Audio & QoL Candidates
- **`mega-lo-mania`**: User wish to enable speech + SFX + music simultaneously — offloading sample playback (`42.1%` blit + YM/sample overhead) to STE DMA (`$ff8901`) frees CPU and unlocks all audio channels together.
- **`goal`** (~50 fps beam-chasing): Offload Timer A YM sample SFX (`6.4%`) to STE DMA + Blitter sprites.
- **`fire-and-ice`** (0.18 busy VBLs/VBL) & **`kick-off`** (0.47 busy VBLs/VBL): Huge CPU headroom for STE HScroll, double-buffering, and STE DMA audio.
- **`dungeon-master`** (`DMHAGA`): Offload 4-plane wall/viewport blits (`26.8%`) to Blitter and backport `DM_ADMA` DMA audio into 1 MB.
- **`little-computer-people`**: Fix the 10,294× `Super()` `trap #1` timer-polling loop (`64.7%` combined CPU+ROM) and add Blitter copies.

### 4. Blockers & Compatibility Fixes Needed First
- **Gamex `D15R_*.FIC` GEMDOS rejections (6 games)**: `armour-geddon`, `chase-hq`, `elite`, `legend-of-valour`, `operation-stealth`, `rick-dangerous-2` — require booting via an 8 MB HDDRIVER `.vhd` (`--acsi 0=`) or patching `D15R` to standard GEMDOS file I/O.
- **TOS 1.62 crashes (2 games)**: `black-tiger` and `sim-city` crash with 2–3 bombs on TOS 1.62 (both pass on 1 MB STE TOS 2.06).
- **1 MB RAM limits (2 games)**: `zool` hangs entering World 1 on 1 MB (passes on 2 MB); `f1gp` halts due to `ASO` requiring 3.2 MB RAM.
- **Copy protection / Menu navigation (5 games)**: `mean-streets` (manual lookup), `atf-2` / `b17-flying-fortress` / `brat` (relative-mouse menu navigation), `cannon-fodder` (intro loop), `f19-stealth-fighter` (`Mission assignment` menu stall).
