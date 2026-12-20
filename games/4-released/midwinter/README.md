# Midwinter (v1.3)

**Original game:** Maelstrom Games / Rainbird (1989)  
**Status:** Done (v1.3)  
**Source:** PP's April 2014 HAGA hard-disk conversion (`RUNME.TOS`, `HAGA`, `FILES/MWA`–`MWC`)  
**Requirements:** 1 MB RAM minimum (ST, STE, Mega STE, TT, Falcon)

## Why

- **Low 8 MHz frame rate:** Baseline 1 MB STE ski view ran at **4.0 fps** standing, **5.4 fps** walking, **7.5 fps** turning, and **3.9 fps** in busy scenes. Per-edge overhead was heavy, and an anti-tamper routine re-checksummed 1–1.6 KB of 3D model data per object every frame (up to 7% of frame time).
- **Clock-coupled simulation:** World logic ran 1 step per rendered frame, causing the game to run **2× too fast on 16 MHz** machines and 20% fast at 60 Hz.
- **Yoke-style steering:** Mouse, joystick, and keyboard fed an undecaying turn-rate accumulator (`$24faa`), so a small nudge kept turning until manually countered.
- **Loader & RAM limits:** PP's HAGA faded the screen to grey on every 200 KB read (25 palette changes per load) and on 68000 machines with ≥4 MB RAM cached whole disk images over `$81000–$E5000`, clobbering patch memory.

## What Was Done

- **Fixed 5 Hz world + 25 Hz interpolated view (`p3b_*`):** World logic is locked to **5.00 steps/s** across 8/16 MHz and 50/60 Hz (157/157 steps identical in position, speed, heading, and RNG state), while the 3D view interpolates 5 sub-passes (25 Hz) per step.
- **Direct controls (`p5_ctl_turn`, `p5_ctl_buggy`):** Mouse turns only while moving (with sub-step remainder carry); joystick and keyboard turn at a constant rate while held and stop immediately on release.
- **Pixel-identical 3D speed-ups (`p4_*`, `p7_cell_*`, `p8_fill_fast`):**
  - Skips the redundant per-frame anti-tamper model checksum (`p4_ck_skip`, up to −7%).
  - Trims edge-walker register saves and redundant window checks, adds per-buffer dirty-row sky/goggles redraw across all 3 buffers, zero-roll 2-multiply fast path, shift-replaced `/512` divides, per-frame cell object tables with inside-cell clip skip, and (v1.3) single-pass solid polygon fill + once-per-polygon checkerboard dither.
  - **Measured cycle savings (byte-identical picture):** **−11.3%** standing, **−11.3%** walking, **−14.8%** turning, **−12.5%** busy.
  - **Cold-boot FPS (1 MB STE):** Standing 3.9 → **4.4–7.7 fps** (8 MHz) / 7.8 → **19.0 fps** (16 MHz); Walking 4.2 → **4.6 fps** (8 MHz) / 10.9 → **12.3 fps** (16 MHz), with world speed locked at 1× on both clocks.
- **Static-frame redraw skip (`p7_skip_*`):** Hashes all 3D inputs and skips redraw once all 3 buffers match, cutting standing cost by **60–81%** (−62.9% measured, up to ~5× faster when stationary).
- **Selectable 3D detail mode (v1.3, `p8_det_*`):** Press `D` in 3D view to cycle **HIGH** (default, 8-ring, dithered, exact DDA), **MEDIUM** (6-ring + fast reciprocal walker, ~+17–23% FPS), and **LOW** (5-ring + flat shading + fast walker, ~+47–52% FPS on 8 MHz STE).
- **Atari Jaguar pad (v1.2, `jag_*`):** Supported on STE and Falcon enhanced joystick ports in J-mode (`D-pad` = stick, `B` = fire, `A` = `>`, `C` = Space, `Option` = `X`, `Pause` = `P`, `1/2/3` = `M/S/H`).
- **PP loader & floppy fixes:** `pp_nofade` (25 → 1 palette change per load), `pp_bigram_cache` (fixes ≥4 MB hangs), manual security check bypass (`floppy_secbypass`), two-drive floppy support (`MWB.st` in drive `B:`, `MWC.st` in `A:`), TT compatibility (`floppy_cpu`), and discreet `v1.3 enhanced by dad_prg` credit on Game Options.

## How It Works

- **HD delivery:** `tools/mw1patch.py` unpacks `RUNME.TOS`, appends a 32 KB payload (`$B3000–$BAFFF`) to its relocation-adjusted data segment, and hooks PP's patcher tail (`jmp $800.w`) into a two-pass trampoline at `$B3000`. The trampoline verifies every original byte first and applies all-or-nothing (`MWPO`/`MWPF` marker at `$B2FF8`). Overlay patches hook `sub_010cd2` at `$10D6C`.
- **Floppy delivery:** Stores the payload in 64 unused `$E5` sectors (706–769) of `MWA.st`; a 44-byte stage-1 stub in stage-2 (`$3EE3C`) loads it via the FDC loader and jumps to `$B3000`.
- **Deeper documentation:** [`REPORT.md`](REPORT.md) (full evidence and measurements), [`PLAN.md`](PLAN.md), [`patches/README.md`](patches/README.md), [`patches/PATCHES.TXT`](patches/PATCHES.TXT), and `work/notes/`.

## Files Needed

Obtain PP's April 2014 HAGA hard-disk version and place its files in this folder (git-ignored):

| File | MD5 |
|---|---|
| `RUNME.TOS` | `6156606e5cb79ff75b0e226841ffef9b` |
| `HAGA` | `b34607ed9baecc5982a5a01ecaf5a3dd` |
| `FILES/MWA` | `3e3d3b1966ed6d119b06de5fbf2b2c7c` |
| `FILES/MWB` | `ae1dbe50dcef64e3ed19503892afebdb` |
| `FILES/MWC` (data/save disk) | `22e592651ab1564fafed23a13c22d171` |
| `FMW273.HST`, `LMW273.HST`, `MW240R.BMP` | intro pictures |

## Build, Run & Package

```sh
python3 tools/mw1patch.py verify
python3 tools/mw1patch.py build              # patched HD copy in build/game/
python3 tools/mw1patch.py build --floppy     # patched 3-disk floppy set
tools/run.sh [ste|st|megaste|tt|falcon|orig]
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]   # standalone auto-booting .vhd from dist/
tools/run_floppy.sh [ste|st|megaste|tt|falcon]     # 3-disk floppy set from dist/
tools/play.sh [--machine st|megast|ste|megaste|tt|falcon] [--ram KiB] [--original] [--fresh]
tools/package.sh                             # HD + floppy zips into dist/
python3 ../../../tools/make_game_vhds.py midwinter   # standalone 8 MB .vhd
```

Outputs in `dist/`:
- `Midwinter_v1.3_patched_<date>.zip` — HD folder (`MW1PATCH/`)
- `Midwinter_v1.3_patched_floppies_<date>.zip` — 3-disk 400 KB raw `.st` set (`MWA.st`, `MWB.st`, `MWC.st`) + `README.TXT`
- `Midwinter_v1.3_patched_vhd_<date>.zip` — standalone 8 MB auto-booting `Midwinter_v1.3.vhd`

## Compatibility & Notes

- Tested in Hatari on **STE** (TOS 1.62, 1 MB), **Mega STE** (TOS 2.06, 4 MB), **TT** (TOS 3.06, 4 MB; HD requires `--mmu true`, floppy runs natively), and **Falcon** (TOS 4.04, Jaguar pad).
- Buggy and hang-glider receive fixed world speed and direct controls, but 25 Hz interpolation and static redraw skip were verified only on skis. Floppy saving to `MWC` and real hardware are untested.
