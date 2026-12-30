# Castle Master (1990, Domark / Incentive Software)

Status: **In progress — paused** (`games/2-in_progress/0-paused/castle-master/`) — **10-patch build implemented, gated, and verified**: `+97.5%` to `+138.6%` speedup on 1 MB 8 MHz STE, indoor `GATEHOUSE` move-trail fix verified, Falcon VIDEL/palette fixes applied, and decoupled `dt`-scaled smooth movement/turning (unthrottled up to **34+ fps** on TT 32 MHz with consistent **10 Hz** world speed).

## Launchers (`tools/run*.sh`)

All launchers auto-build `build/game/M.PRG` via `tools/cmpatch.py build`. `run_orig.sh` launches unmodified packed files from `work/orig/`.

```bash
./tools/run_ste.sh       # 1 MB 8 MHz STE, TOS 1.62 (default target)
./tools/run_st.sh        # 1 MB 8 MHz ST, TOS 1.04
./tools/run_megaste.sh   # 4 MB 16 MHz Mega STE, TOS 2.06
./tools/run_tt.sh        # 4 MB 32 MHz TT, TOS 3.06 (--mmu true)
./tools/run_falcon.sh    # 14 MB 16 MHz Falcon 030, TOS 4.02
./tools/run_orig.sh      # Unmodified packed original on 1 MB STE
```

Dispatcher: `./tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]`.

## Tools & Workflow

- `tools/extract_original.py` — verifies MD5 of `originals/Castle Master (1990)(Domark)(M3).st`, extracts FAT12 files to `work/orig/`, depacks Incentive Huffman+RLE `J.PRG`/`M.PRG` to `work/unpacked/`.
- `tools/cmpatch.py` + `patches/cm_payload.s` — 2-pass auto-relocatable PRG patcher (10 patches: `spirit`, `zsort`, `span`, `sky`, `horizon`, `objlut`, `copy`, `fal_ym`, `fal_vid`, `pace`; `+4,468 B` payload, `new_tlen=$64cd0`, `3,659` relocs).
- `tools/cm_harness.py` — `CastleHatari` subclass of `tools/stharness.py`.
- `tools/profile_baseline.py` — baseline 8 vs 16 MHz FPS, coupling check, and CPU cycle profiler.
- `tools/gate_and_bench.py` — `pixel` (A/B viewport dump), `bench` (Round 1 FPS & profile), `psg` (strict PSG gate), and `machines` (5-machine cold-boot smoke test).

## Round 1 Results (1 MB STE, `WILDERNESS`)

| Scenario | Clock | Orig FPS (VBL/f) | Round 1 FPS (VBL/f) | Speedup |
|---|---:|---:|---:|---:|
| Static (idle) | 8 MHz | 1.78 fps (28.07) | **3.52 fps (14.21)** | **+97.5% (1.98×)** |
| Rotate Right | 8 MHz | 3.31 fps (15.12) | **6.66 fps (7.51)** | **+101.3% (2.01×)** |
| Walk Backward (`Down`) | 8 MHz | 1.53 fps (32.75) | **3.64 fps (13.72)** | **+138.6% (2.39×)** |
| Rotate Right | 16 MHz | 9.01 fps (5.55) | **13.44 fps (3.72)** | **+49.2% (1.49×)** |
| Walk Backward (`Down`) | 16 MHz | 4.07 fps (12.28) | **8.42 fps (5.94)** | **+106.9% (2.07×)** |

## Decoupled Render FPS vs World-Tick Pacing (`OPT_PACE`, `WILDERNESS`)

| Machine | Action | Render FPS (VBL/f) | Real-World Speed | Step / Frame |
|---|---|---:|---:|---:|
| STE 8 MHz (50 Hz, `tv=5`) | Walk (`Down`) | **3.80 fps** (13.17) | `339.9 u/s` | `89.5 u/f` |
| STE 16 MHz (50 Hz, `tv=5`) | Walk (`Down`) | **7.94 fps** (6.30) | **`591.8 u/s`** | `74.6 u/f` |
| TT 32 MHz (60 Hz, `tv=6`) | Walk (`Down`) | **34.21 fps** (1.75) | **`598.3 u/s`** | **`17.5 u/f`** |
| STE 8 MHz (50 Hz, `tv=5`) | Turn (`Right`) | **6.78 fps** (7.37) | `84.7 deg/s` | `10°` / `5°` mix |
| STE 16 MHz (50 Hz, `tv=5`) | Turn (`Right`) | **11.05 fps** (4.53) | **`94.4 deg/s`** | mostly `5°` |
| TT 32 MHz (60 Hz, `tv=6`) | Turn (`Right`) | **27.56+ fps** (2.18) | **`110.0 deg/s`** | **pure `5°`** |

## Verification Summary

- **Pixel identity (`WILDERNESS`)**: `0` diffs outside animated moat specks (rows 92–95) at spawn (`0` HUD diff); `bisect_a` vs `bisect_sky` = `0 / 30,720` px.
- **Pixel identity (`GATEHOUSE` indoor, `move_trail.png` fix)**: spawn `0 / 30,720` px (`0` HUD diff); deterministic angled `yaw=15, pitch=4` `0 / 30,720` px (`0` HUD diff); corner `yaw=27, pitch=70` `30 / 30,720` px (strictly inside the `11×11` center crosshair sprite, `x=[155..165], y=[95..105]`). Zero move trails.
- **Strict PSG gate (rebuilt pacing build)**: `PASS (0 violations, 0 warnings, 161,691 selects, final reg 7 = $f8)`.
- **Multi-machine cold boots (`sound=True`)**: ST (`cm_is_ste=0`), plain STE (`cm_is_ste=1`, non-HOG Blitter), Mega STE (`cm_is_ste=0`, cache-safe `movem.l` copy), TT (`tv=7`, pixel-clean), and Falcon 030 RGB/VGA (`VsetMode` ST-Low, `0777`-masked 3D palette, Timer B `$32be/$331e` firing 50/50 per VBL; note Hatari's `hattari/src/falcon/videl.c:1030` updates Falcon colors only once per VBL, lacking TT-style per-scanline palette support).

See [work/PROFILE.md](work/PROFILE.md) and [work/NOTES.md](work/NOTES.md) for full details.
