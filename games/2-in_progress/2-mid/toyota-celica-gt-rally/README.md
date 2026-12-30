# Toyota Celica GT Rally Enhanced v1.1

`enhanced by dad_prg v1.1`

Clean GEMDOS Hard-Disk, standalone 8 MB ACSI `.vhd`, and standard 720 KB (`80×2×9`) floppy edition (plus paired Campaign Floppy Disk) of Gremlin's 1990 **Toyota Celica GT Rally**.

> **Status:** `games/2-in_progress/2-mid/toyota-celica-gt-rally/` — kept in `2-in_progress/` until Ryan approves promotion.

## New in v1.1

- **Authentic Gremlin Boot Menu (`RUNME.TOS`):** Reuses `FILES\MENUBACK` (Celica GT-Four photo + exact 16-color palette), the game's `8×8` bold rally font (`FILES\RALLY+$0ece`), a beveled LFSR-speckled royal-blue panel, and direct 4-plane text rendering (`0 B` added to `RT_BASE`). Choices:
  1. `ORIGINAL GAME`
  2. `1990 WRC SEASON` (direct launch on 2 MB+; round picker on 1 MB STE)
  3. `LOAD CAMPAIGN DISK` (`CAMPAIGN\` or `A:\`)
  4. `TRACK & CAMPAIGN EDITOR` (`EDITOR.TOS`)
  5. `CAR:` (cycles 6 Group A 1990 cars with handling subtitle)
- **Full 12-Round 1990 WRC Season (`CAMPAIGN\1990WRC.CRG`):**
  - All 12 scoring rounds of 1990 (Monte-Carlo, Portugal, Safari Kenya, Tour de Corse, Acropolis, New Zealand, Argentina, 1000 Lakes, Australia, Sanremo, Cote d'Ivoire, Lombard RAC GB; Sweden was cancelled for no snow).
  - Curated per-round 16-color palettes across all 3 terrain sets, dynamic RAM-cached terrain reloading (`objects` / `desert` / `norway`), fixed England sky/grass raster table clamp (`$00e4d2`), and round-name banners.
  - **Overhauled points:** Authentic **`20, 15, 12, 10, 8, 6, 4, 3, 2, 1`** championship scoring for the top 10 non-retired finishers each round, super-rally per-stage timing, descending points standings (`1990 WRC ROUND XX/12`), no mid-season cuts, and Round 12 → Trophy finale (`$011a58`).
- **Tier 1 Group A 1990 Car Selector:** 6 cars (`Celica GT-Four`, `Delta Integrale`, `Galant VR-4`, `Sierra Cosworth`, `Legacy RS`, `Mazda 323 GT-X`) with tuned acceleration, gear ratios, brake bite, surface grip, and dashboard/badge name.
- **1990 Gremlin-Style Driver Roster:** `Didier Oreo`, `Miki Bison`, `Markku Allen-Key`, `Ari Flatanan`, `Bjorn Tobewild`, `Mikael Hairicsson`, `Possum Born`, `Mike Kwikland`, `Patrick Two-Zac`, `Timo Salon-On`, `Alex Floor-io`, `Carlos Signs`, `Juha Cant-kunen`.
- **Visual Track & Campaign Editor (`EDITOR.TOS`):** Pure 68000 ST-Low editor with live 2D spline map, elevation profile, pacenote pips, read-only import from `FILES\ORIGSTG.DAT`, `CRG1` save/export to `CAMPAIGN\` or `A:\` with IEEE CRC-32, and `F7` Test Drive.
- **Gearbox & Controller Upgrades:** Double-buffered zero-flicker gearbox sprite fix, single-step `Fire + Up/Down`, `_MCH`-gated Jaguar Joypad support (`B`=UP, `C`=DOWN, `Pause/Option`=`$19`) on STE/Mega STE/Falcon, and 2-button joystick dedicated Gear UP/DOWN support.

## Core v1.0 Enhancements

- **Clean GEMDOS port (`RUNME.TOS` + `FILES\`):** Strips Empire cracktro, raw FDC copy-protection seeks, and manual road-sign password prompt. Zero disk swaps.
- **Whole-game RAM cache on 1 MB+:** All 17 compressed assets preload once at boot (`$100000+` on 2 MB+; `$082000..$0fa288` on 1 MB with screen moved to `$070600`).
- **STE Blitter span acceleration (`$0065e2`, non-HOG `$80`) + 12,517 Hz mono DMA audio (`$ff8901`) + 4 KB 3D reciprocal-Z LUT (`$0ff000`).** Plain ST & TT 030 fallbacks automatic. Measured **+10% real active driving FPS** on stock 1 MB 8 MHz STE (`5.00 → 5.50 FPS`, `5.75 FPS` with clutch held).
- **68010+/68030/TT/Falcon compatibility:** `trap #7` SR/`rte` emulation, non-SMC replacements, cookie-free I+D `cflush`, Falcon VIDEL ST-Low auto-switch (RGB & VGA), DMA crossbar init, and `trap #6` YM2149 split for `MUSIC`'s `movep.l`.
- **Credit:** `enhanced by dad_prg v1.1` on the Boot Menu and `What now ?` menu (and replaces the Empire banner inside `RALLY`).

## Hardware Matrix

| Target | Machine / TOS / RAM | Monitor | Result |
| --- | --- | --- | --- |
| `ste_1m` | STE, TOS 1.62, 1 MB | RGB 50 Hz | PASS |
| `ste_4m` | STE, TOS 1.62, 4 MB | RGB 50 Hz | PASS |
| `st_1m` | ST, TOS 1.04, 1 MB | RGB 50 Hz | PASS |
| `megaste_4m` | Mega STE, TOS 2.06, 4 MB | RGB | PASS |
| `tt_4m` | TT 030, TOS 3.06, 4 MB | VGA 60 Hz | PASS* |
| `falcon_rgb` | Falcon 030, TOS 4.04, 14 MB | RGB 50 Hz | PASS* |
| `falcon_vga` | Falcon 030, TOS 4.04, 14 MB | VGA 50 Hz | PASS* |

*\*Hatari's TT Shifter & VIDEL renderers sample the ST palette once per frame instead of per scanline; Timer B fires accurately on real hardware. Real Falcon has no ACSI port — copy `CELICA\` from the HD zip to IDE/SCSI/CF.*

## Building, Benchmarking & Packaging

```bash
python3 tools/celicapatch.py          # Build RUNME.TOS, EDITOR.TOS, ORIGSTG.DAT, DADPRG.CRG, 1990WRC.CRG
python3 tools/celicacamp.py info build/game/CAMPAIGN/1990WRC.CRG
python3 tools/bench_england.py        # Repeatable England Practice Stage FPS benchmark
./tools/package.sh                    # Build v1.1 HD zip, 8 MB VHD zip, Game Floppy & Campaign Disk + check_floppy.py
```

## Hatari Launchers (`tools/run*.sh`)

- `./tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]` (default: `ste`)
- Thin wrappers: `./tools/run_ste.sh`, `./tools/run_st.sh`, `./tools/run_megaste.sh`, `./tools/run_tt.sh`, `./tools/run_falcon.sh`, `./tools/run_orig.sh`
- Media launchers: `./tools/run_vhd.sh` (boots latest `dist/*_VHD*.zip`) and `./tools/run_floppy.sh` (boots latest `dist/*_Floppy*.zip`)
