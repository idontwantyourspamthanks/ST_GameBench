# Sim City — Triage Report

## Header & Metadata
- **Title**: Sim City
- **Slug**: `sim-city`
- **Loader**: Plain files / cracked PRG (Klaz `.KLP` + `OS.DAT` modified TOS 1.04 core: `originals/SIMCITY/SIMCITY.PRG`)
- **1 MB STE (TOS 1.62) Boot Status**: **FAIL — crashes with 2–3 bombs (Bus/Address Error) on TOS 1.62** (tested at 1 MB, 2 MB, and 4 MB STE TOS 1.62, both via `--autorun` and launched manually from GEM desktop).
  - **TOS 2.06 Status**: **PASS on 1 MB STE (TOS 2.06)** — boots cleanly to Klaz intro, title screen, and live GEM gameplay.
- **Tested Scene**: Live city-building gameplay (`HERESVILLE`, `Jan 1900`, `$20,000`) on **1 MB 8 MHz STE (TOS 2.06)** with GEM map viewport and toolbar active.

## Boot & Navigation Recipe
```bash
# Note: requires TOS 2.06 on 1 MB STE (crashes with 2-3 bombs on TOS 1.62)
# 1. Boot C:\SIMCITY.PRG, wait:10 -> Klaz intro screen
# 2. key:space, wait:15 -> Title screen ("START NEW CITY" / "LOAD A CITY" / "SELECT SCENARIO")
# 3. rel:-20:125, lclick, wait:8 -> New City dialog ("HERESVILLE", Easy/Medium/Hard, OK)
# 4. rel:-12:105, lclick, wait:10 -> Live city gameplay
```

## VBL Budget & Frame Timing (1 MB 8 MHz STE, TOS 2.06)
- **Buffering Mode**: Single-buffered GEM/VDI window (`$ff8201/$ff8203` flips = `0`, `screen_base = $078000`).
- **Presented FPS & VBLs/frame**: N/A via `$ff8201/$ff8203` (`0` hardware page flips in 200 VBLs; GEM/AES dirty-rect updates).
- **Total Cycles (200 VBLs)**: `17,941,844` (`111.96` effective VBLs at 160,256 cycles/VBL)
- **Idle / VBL-Wait Spin**: `0.0%` (no VBL-wait spin loop detected; continuous GEM event + simulation loop)
- **Busy Cycles / Busy VBLs**: `17,941,844` cycles total (`111.96` busy VBLs across the 200-VBL window)
- **Active Interrupts & Hardware State**:
  - HBL (`$68`): `$0806aa` (Klaz `OS.DAT` core)
  - VBL (`$70`): `$0806c0` (Klaz `OS.DAT` core)
  - Timer C (`$114`): `$084242` (Klaz `OS.DAT` 200 Hz tick)
  - IKBD (`$118`): `$083aec` (Klaz `OS.DAT` mouse/keyboard)
  - Timer B (`$120`) / Timer A (`$134`): `$000000` (unused)
  - Sync / Res: `$ff820a = $fc` (60 Hz), `$ff8260 = $00` (ST Low)
  - STE Hardware: Blitter `$ff8a3c = $8a` (active for VDI/GEM via TOS 2.06/`OS.DAT`), HScroll `$ff8265 = $00` (unused), Linewidth `$ff820f = $00` (unused), DMA Audio `$ff8901 = $00` (unused)

## Top CPU Hotspots

| PC Range | % Total | Cycles (200 VBLs) | Cycles/VBL | Sample Instructions & Likely Role |
|---|---:|---:|---:|---|
| `$01de08–$01deea` | 13.35% | 2,394,900 | 21,391 | `movep.l d0,$0(a4)..$300(a4)` — Map tile column / bitplane render to screen RAM |
| `$0b54e8–$0b5542` | 10.09% | 1,810,116 | 16,168 | `movea.l (a0,d1.w),a0` — Klaz `OS.DAT` / AES-VDI trap/jump dispatcher |
| `$08b62a–$08b798` | 8.06% | 1,445,796 | 12,914 | `movem.l d5-d7/a4-a5,-(a7)` — `OS.DAT` GEM/VDI window & event context |
| `$01985a–$019938` | 7.90% | 1,418,136 | 12,667 | `add.l #$57fda,d0` — City simulation / map array indexing |
| `$014752–$01479e` | 5.74% | 1,029,432 | 9,195 | `move.l (a0)+,(a1)+` — Map/screen buffer block copy |
| `$01994c–$019b04` | 5.58% | 1,000,560 | 8,937 | `muls.w #$1a,d1`, `muls.w d3,d1` — Simulation grid / land-value / traffic math |
| `$01673e–$01679e` | 4.95% | 888,996 | 7,940 | `cmp.w #$64,d4`, `move.w d5,$55cee.l` — Simulation tile pass |
| `$08aac6–$08ab62` | 3.80% | 682,072 | 6,092 | `movem.l d1-d7/a0-a6,-(a7)`, `jsr $8b62a` — `OS.DAT` AES/VDI call wrapper |
| `$09d40a–$09d49a` | 1.92% | 344,460 | 3,077 | `movem.l d1-d7/a0-a6,-(a0)` — `OS.DAT` context switch |
| `$09e3cc–$09e498` | 1.85% | 331,344 | 2,960 | `dc.w $a6c4`, `dc.w $a831` — Line-A / VDI graphics primitives |

## Hardware & Compatibility Notes (`hwscan.py`)
- **Scan summary**: `hwscan` over `$12f00–$b6f00` (`192,646 / 671,744` bytes = 29% code coverage) reported **32 warnings/criticals (8 crit, 24 warn)**:
  - `MFP2_TT` (8 crit, first `$0b5bd6`): TT-only second MFP save/restore in Klaz `OS.DAT` (guarded by machine check at runtime, safe on STE).
  - `DMA_MODE` / `DMA_DATA` (2 warn, `$0b54d0/$0b54d6`): Direct `$8606/$8604` access in `OS.DAT`.
  - `MFP_IRQ` (8 warn, first `$08390c`) & `MFP_TIMER` (12 warn, first `$0b5c30`): `OS.DAT` timer/IRQ save-restore.
  - `VIDEO_BASE_LO` (2 warn, first `$0b472a`): `$ff820d` STE low-byte save/restore.
- **Falcon YM mirrors (`$ff8804/06`)**: None detected.
- **TOS 1.62 incompatibility**: Both `SIMCITY.PRG` and `BLACKTIG.PRG` (Klaz `.KLP` releases) crash with 2–3 bombs on TOS 1.62 regardless of RAM size (1 MB, 2 MB, 4 MB) or launch method (`--autorun` vs GEM desktop), but boot cleanly on TOS 2.06.
- **1 MB RAM**: Fits in 1 MB on TOS 2.06 (`$12f00–$b6f00`), though `OS.DAT` (104,750 bytes) adds significant memory and CPU overhead (~25% of profiled cycles in `$08xxxx–$0bxxxx`).

## 1 MB STE Improvement Suggestions
1. **Fix TOS 1.62 Compatibility in Klaz Loader (`SIMCITY.PRG`)**:
   - Diagnose the 2–3 bomb crash on TOS 1.62 (likely a TOS 2.06-only system variable, cookie, or `OS.DAT` relocation assumption) so the game boots on stock 1 MB STE TOS 1.62 without requiring TOS 2.06.
2. **Eliminate `movep.l` Tile Rendering (`$01de08`, 13.35%) & Falcon Risk**:
   - `$01de08–$01deea` uses `movep.l d0,$0(a4)..$300(a4)` to write map columns. Replacing this with word/long `move.l` or STE Blitter tile-blit operations speeds up map scrolling and avoids `movep` emulation penalties on 68060/accelerators.
3. **Bypass `OS.DAT` Overhead on Standard STE (`~25%` CPU)**:
   - `$0b54e8` (10.09%), `$08b62a` (8.06%), `$08aac6` (3.80%), `$09d40a` (1.92%), and `$09e3cc` (1.85%) are all inside Klaz's `OS.DAT` wrapper. Running natively on STE TOS (without the `OS.DAT` TOS-1.04-in-RAM shim) reclaims ~25% CPU and ~105 KB RAM on 1 MB STE.
4. **Dirty-Tile Map Updates**:
   - Only redraw map tiles that changed during simulation ticks rather than full-viewport `move.l` copies (`$014752`, 5.74%) when scrolling is idle.
