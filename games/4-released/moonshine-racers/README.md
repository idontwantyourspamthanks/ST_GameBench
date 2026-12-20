# Moonshine Racers (v1.4.3)

**Original game:** Peak Star / Millennium Interactive (1991)  
**Status:** Done (v1.4.3; standard 10 steps/s and optional `--fast` 2× speed build)  
**Source:** PP's HAGA HD conversion (`originals/MOONSHR/`) and original 2-disk STX floppy release (`originals/floppy/`)  
**Requirements:** 1 MB RAM minimum (2 MB+ required for Campaigns & HD Track Editor)

## Why

- **Sluggish 8 MHz frame rate:** Baseline 8 MHz STE ran at **8.3 fps** driving (6.0 VBL/frame) and **9.9 fps** on the grid, with pure CPU rendering (~810–960k cycles/frame) spread across sprites (27%), road draw (20–22%), road geometry (10–12%), scattered HUD/minimap (~16%), and 12 drifting cloud sprites (~9%).
- **3-VBL sync floor & clock-coupled speed:** Hard 3-VBL cap limited 16/32 MHz machines to 16.67 fps while scaling game speed directly with frame rate (16 MHz ran 2.03× faster than 8 MHz).
- **Fixed campaign & floppy friction:** No custom campaigns or track editor; floppy version had manual copy-protection and single-drive-only FDC loading.

## What Was Done

- **Fixed real-time game speed & extra in-between frames (`mg_sync`, `mg_pace`):**
  - Locked to **10 logic steps/s** (`TICK=30` in 1/300 s units, exact at 50 & 60 Hz across 8/16/32 MHz; optional `--fast`/`--2x` variant targets 20 steps/s).
  - Draws interpolated extra frames when CPU time remains without advancing logic: **18.1–23.5 fps** on 8 MHz STE (up from 8.3 fps), **28.8 fps** on 16 MHz Mega STE, and **47.9 fps** at 32 MHz.
- **New top-bar HUD (`hd_stage`, `hd_clouds`, `ta_init`):** Replaces scattered minimap, dials, and drifting clouds with a single 16-row top bar updated per-buffer only on change (cuts driving pass from 683k → 491k cycles).
- **STE Blitter & 68000 rendering speed-ups (v1.4, pixel-identical):**
  - STE Blitter: Timer-B-guarded shifted sprites, unguarded HOG passes when Timer B is stopped, lazy 1-bit sprite mask cache (98.7% hit rate), 3-part sprite kernels, 1-pass `ENDMASK` post/stem blits, Blitter horizon copy + sky fill.
  - 68000 CPU: runtime-generated player-car code cache (plain 68000 ST/STE, 44 KB pool at `$D8000–$E2BFF`), zero-SMC 1-col shifted sprite kernels, 4×-unrolled road geometry, inline span fill chains, Timer B sky-list pruning, race-only mouse query skip, and ticker/YM optimizations.
- **Custom Campaigns & In-Game Track Editor (v1.1–v1.4.1, 2 MB+ ST family):**
  - `F10` Campaign menu loading CRC-32-validated `MSTRACKS.TRK` (v1/v2 with per-track race lengths) from `FILES\` (HD) or 720 KB floppy in `A:`/`B:`.
  - In-game build-as-you-go tile-grid **Track Editor** (`FILES\MSEDIT.OVL`, HD 2 MB+ only) with undo/redo, object editor, live cursor test-drive, and in-game saving to HD or floppy `A:`.
- **Floppy & polish:** Manual copy-protection removed (`fl_deprot`), dual-drive Disk 2 auto-detection in `B:` (`fl_driveb`), v1.4.2 floppy BPB fix (`80×2×10`, avoiding DOS Makedisk Divide Error) with `.msa` copies + `WRITING_DISKS.TXT`, and discreet `v1.4.2 enhanced by dad_prg` title credit.

## How It Works

- **HD delivery (`tools/msrpatch.py`):** Unpacks PP's `RUNME.TOS`, appends a copy routine + payload (`$B2700`, max 61,440 B) to its data segment, patches `HAGA` (`pp_bigram_cache`), and hooks `jmp $1000.w` to `patches/core.s`. The trampoline verifies every original byte before applying all-or-nothing (`MSPO`/`MSPF` at `$B2700`) and gates 2 MB+ campaign sites (`; gate: ram2mb`).
- **Floppy delivery:** Boot-sector stage-0 (`$1E`) reads the payload from verified-blank sectors on Disk A into `$B2700` via XBIOS `Floprd`, then hooks `$6F50` to enter the trampoline.
- **Deeper documentation:** [`PLAN.md`](PLAN.md), [`patches/README.md`](patches/README.md), [`patches/PATCHES.TXT`](patches/PATCHES.TXT), [`patches/README_HD.TXT`](patches/README_HD.TXT), [`patches/README_FLOPPY.TXT`](patches/README_FLOPPY.TXT), and `work/notes/`.

## Files Needed

**HD (`originals/MOONSHR/`, PP's HAGA conversion, git-ignored):**

| Path | Bytes | MD5 |
|---|---:|---|
| `MOONSHR/FILES/MS1` | 286,507 | `1966ed9d8e39d39ed1ba2b92d586cea4` |
| `MOONSHR/FILES/MS2` | 772,096 | `cc3ff52922aed94663c5e03949921688` |
| `MOONSHR/FILES/MSR_S1.FIC` | 17,103 | `ab06c5b482289112a6131644cce44d79` |
| `MOONSHR/FMR273.HST` | 69,888 | `c666656048825b79fd6854f5ed2b360f` |
| `MOONSHR/HAGA` | 13,448 | `b34607ed9baecc5982a5a01ecaf5a3dd` |
| `MOONSHR/LMR273.HST` | 69,888 | `ee11982c469b33d311ce878c8c13fcd1` |
| `MOONSHR/LOG.TXT` | 745 | `43a55230c0eeee6283bb72e878b8398a` |
| `MOONSHR/MR240R.BMP` | 77,878 | `d0862c9d424ab189e10147567deb5afa` |
| `MOONSHR/README.TXT` | 294 | `9a178a37c67eca3cc020c21b1bbada44` |
| `MOONSHR/RUNME.TOS` | 3,922 | `6e1704d54f1feb44cc69c9d2796f877d` |

**Floppy (`originals/floppy/`):**
- `moonshine_racers_millennium_a.stx` (1,866,960 B, MD5 `19d5b545b60cad6a090c5037f82bcf54`)
- `moonshine_racers_millennium_b.stx` (1,875,082 B, MD5 `83b66b2d7276fe94099faac2e4e80ecb`)

## Build, Run & Package

```sh
python3 tools/msrpatch.py verify
python3 tools/msrpatch.py build --zip                 # HD zip (add --fast for 2x speed)
python3 tools/msrpatch.py build --floppy --zip        # Floppy zip (add --fast for 2x speed)
tools/run.sh [ste|st|megaste|tt|falcon|orig]
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]   # standalone auto-booting .vhd from dist/
tools/run_floppy.sh [ste|st|megaste|tt|falcon]     # 2-disk floppy set from dist/
tools/play.sh [--original] [--floppy] [--fast] [--machine ste|megaste|st] [--ram 1024|4096]
python3 ../../../tools/make_game_vhds.py moonshine-racers      # standalone 8 MB .vhd
python3 ../../../tools/make_game_vhds.py moonshine-racers-2x   # 2x speed .vhd
```

Outputs in `dist/`: `MoonshineRacers_{,2x_}{hd,floppy,vhd}_v1.4.3.zip`.

## Compatibility & Notes

- Tested in Hatari 2.6.1 on **ST/Mega ST** (TOS 1.04, 1–4 MB), **STE** (TOS 1.62, 1–4 MB), **Mega STE** (TOS 2.06, 1–4 MB), and HD-only on **TT** (TOS 3.06, 4 MB) and **Falcon** (TOS 4.04, 4 MB) with 2 MB+ campaign sites gated off.
- Real hardware / MiSTer not yet tested; see `patches/README_HD.TXT` and `patches/README_FLOPPY.TXT` for the real-hardware checklist.
