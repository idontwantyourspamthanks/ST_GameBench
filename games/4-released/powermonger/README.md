# Powermonger (v1.3)

**Original game:** Bullfrog Productions / Electronic Arts (1990)  
**Status:** Done (v1.3)  
**Source:** Original 800 KB single-disk Atari ST floppy (`disks/protected.st`, `AUTO/WAR.PRG` + `DATA/*.DAT`)  
**Requirements:** 1 MB RAM minimum (4 MB default for TT/Falcon)

## Why

- **Floppy-only & copy protection:** Bypassed TOS to drive the FDC directly with its own FAT12 reader (no HD support) and prompted a manual-lookup protection question on every new conquest.
- **Slow & clock-coupled:** Baseline 1 MB 8 MHz STE ran at **2.38 fps** map view (with sound playing) and **3.88 fps** in battle; the 8 kHz Timer-A YM sample player ate **26.4% of an 8 MHz CPU**, while 16 MHz machines ran **2.1–2.9× too fast**.
- **Platform & QoL issues:** Crashed on TT/Falcon (stale 68030 I-cache over self-unpacking code; Falcon YM mirror bus errors; missing pointer; 10× too-fast intro & palette overflow); unbounded resource cache could overwrite patch memory on Retire/win/lose; Mega STE booted stuck at 8 MHz; no tooltips or keyboard shortcuts.

## What Was Done

- **Fixed 4.00 ticks/s real-time world (`tick_*`):** Decouples tick, catch-up, and render-only passes using VBLs converted to 1/300 s units (exact at **50 Hz and 60 Hz**, 8/16/32 MHz, bit-identical per-tick low-RAM state).
- **STE DMA sound (`snd_*`):** Replaces Timer-A YM IRQ with VBL-fed DMA resampling (6,258 / 12,517 Hz) on STE/Mega STE/TT/Falcon, cutting ambient-loop CPU from **26.4% → 4.9%** (+43% map-view FPS). Plain ST keeps YM.
- **Pixel-identical 3D & UI speed-ups (`p4_*`, `p6_*`, `p7_triple_*`, `p8_spr8`):**
  - Dirty-check mouse pointer, STE Blitter sprites (or 62 KB pre-shifted cache on plain ST), pre-shifted 8×11 small-sprite cache (v1.3), empty-row sprite trimming, 64×64 exact `divu` terrain slope table + rewritten triangle span fill, IKBD-safe 4-row-chunked Blitter 32 KB window copy, and **triple buffering** (3rd page at `$70000–$77CFF`).
  - **Combined cold-boot FPS (map view / get_men):** ST 8 MHz `2.30/3.45` → **`4.65/4.85`** (+102%/+41%); STE 8 MHz `2.80/3.45` → **`4.85/5.30`** (+73%/+54%); Mega STE 16 MHz **`10.20/12.48`**; TT 32 MHz **`22.62/27.12`**; Falcon **`11.40/12.20`**.
- **Smooth motion & rain (`p3b_interp`, `tick_rain`):** Viewport-culled predict-ahead walker/projectile interpolation on fast machines; rain/snow drawn every frame instead of only 4×/s.
- **Native hard-disk conversion (`hd_*`):** Replaces custom FDC FAT12 reader with GEMDOS via a TOS low-RAM swap buffer (`$DD000`), saving to `SAVEDISK.DAT` (400 KB).
- **Copy protection removed (`pm_noprot*`):** Skips the manual lookup dialog while keeping Save/Format enabled.
- **QoL & UI (`pm_tooltip`, `qol_*`):**
  - Top-bar hover tooltips (posture-aware) and village hover (workshop production/progress or Invent preview).
  - Full keyboard shortcuts (`1–3`, `A/D/E/F/G/H/I/L/M/N/O/Q/R/S/T/X/Y`, `F1–F4`, `[`/`]`, `=`/`-`), phantom-click bug fixed.
  - **v1.3:** `F5`/`Alt+D` 3D detail toggle (High / Medium / Low), 32-key FIFO buffered typing in name/save dialogs, clickable golden **VICTORY** button when in a winning position, and discreet `v1.3 enhanced by dad_prg` credit.
- **Platform fixes:** 68020+ cache-off at init, Falcon YM mirror fix (`fal_ym`), TT/Falcon pointer fix (`tt_ptr`), intro timing/palette overflow fix (`pm_intro_*`), Retire/win/lose resource-cache cap (v1.1 `pm_cachecap`), and Mega STE 16 MHz + 16 KB cache enable (v1.2 `pm_mste`).

## How It Works

- **Patch injection (`tools/pmpatch.py`, `patches/core.s`):** `pmpatch.py verify` unpacks `disks/protected.st` directly to check every original byte. A sparse payload is appended to `AUTO\WAR.PRG`'s data segment and copied to free RAM `$B8000–$DC023`; a 30-byte hook at the end of `DATA\SPRITE40.DAT`'s unpacker verifies all original bytes and applies all-or-nothing (`PMPO`/`PMPF`).
- **HD TOS swap:** `hd_core` saves low RAM (`$8..prog_start`, ~77–88 KB) into `$DD000` at boot and swaps it in/out around every GEMDOS call while queuing IKBD bytes to prevent mouse desync. `PMLATE.DAT` restores payload memory overwritten when stage 1 loads `SPRITE40.DAT`.
- **Deeper documentation:** [`REPORT.md`](REPORT.md), [`PLAN.md`](PLAN.md), [`patches/README_HD.TXT`](patches/README_HD.TXT), [`patches/README_FLOPPY.TXT`](patches/README_FLOPPY.TXT), and `work/notes/`.

## Files Needed

Place the original unmodified single-disk Atari ST floppy image here (git-ignored):

| File | Bytes | MD5 |
|---|---:|---|
| `disks/protected.st` (contains unmodified `AUTO/WAR.PRG`, MD5 `d569e03e487fc47011658187c361097e`) | 819,200 | `b0f6972e81067a5822c0b21e6d00b8dc` |

## Build, Run & Package

```sh
python3 tools/pmpatch.py verify
python3 tools/pmpatch.py build [--floppy|--hd] --out build/dist_build
tools/run.sh [ste|st|megaste|tt|falcon|orig]
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]
tools/run_floppy.sh [ste|st|megaste|tt|falcon]
tools/play.sh [--hd] [--gemdos] [--original] [--machine st|megast|ste|megaste|tt|falcon] [--ram KiB] [--mhz N] [--fresh]
tools/package.sh
python3 ../../../tools/make_game_vhds.py powermonger   # standalone 8 MB .vhd
```

Outputs in `dist/`:
- `Powermonger_v1.3_patched_floppy_<date>.zip` — 800 KB `Powermonger_patched.st` + `README.TXT`
- `Powermonger_v1.3_patched_hd_<date>.zip` — HD folder (`POWERMONGER/`)
- `Powermonger_v1.3_patched_vhd_<date>.zip` — standalone 8 MB auto-booting `Powermonger_v1.3.vhd`

## Compatibility & Notes

- Tested in Hatari on **ST** (TOS 1.04, 1 MB), **STE** (TOS 1.62, 1 MB, floppy + ACSI/HDDRIVER + GEMDOS), **Mega STE** (TOS 2.06, 4 MB, 8/16 MHz), **TT** (TOS 3.06, 4 MB), and **Falcon** (TOS 4.04, 4 MB, floppy + GEMDOS).
- Tested in Hatari only; real hardware untested. Mega STE 16 KB CPU cache (`pm_mste`, `$FF8E21=$03`) can be bypassed by pre-setting `$FF8E21` to a non-zero value (e.g. `$02`) if issues occur on real hardware. HD TOS swap requires a GEMDOS driver with ≤100 KB low-RAM footprint.
