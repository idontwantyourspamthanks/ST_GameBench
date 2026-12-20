# Powermonger: World War One Edition (v1.0)

**Original game:** Bullfrog Productions / Electronic Arts (1992)  
**Status:** Done (v1.0)  
**Source:** Original Electronic Arts STX (Pasti) floppy (`originals/powermonger_-_world_war_i_edition_electronic_arts.zip`, converted to `disks/ea.st`)  
**Requirements:** 1 MB RAM minimum (ST, STE, Mega STE, TT, Falcon)

## Why

- **Floppy-only, copy-protected & key-disk dependent:** The original EA floppy drove the FDC directly, prompted a manual copy-protection question, and demanded the original *Powermonger* disk as a key-disk (`DATA\SPRITE8.DAT`) on first START NEW CONQUEST.
- **Clock-coupled & slow 3D rendering:** World speed scaled directly with frame rate and 50/60 Hz; software landscape triangles, software sprites, every-VBL pointer redraws, and Timer-A YM sample playback dragged 8 MHz frame rates down to ~3–5 fps.
- **Platform bugs:** Crashed on 68030 (TT/Falcon) due to stale I-cache over unpacked code, Falcon bus-errored on YM mirror `$FF8804/06`, TT-Medium / Falcon VGA desktops didn't switch to ST-Low, TT/Falcon lost the mouse pointer, an unbounded resource cache could overwrite patch memory on Retire/win/lose, and out-of-range IKBD mouse coordinates could crash the parser.

## What Was Done

- **Copy protection & key-disk removed (`pm_noprot*`, `pm_nokeydisk`):** Standalone WW1 disk with no manual prompt and no original *Powermonger* key-disk check.
- **Fixed 4.00 world ticks/s + smooth motion (`tick_*`, `p3b_interp`, `p3b_delta`):** Simulation locked to 4.00 ticks/s at 50 & 60 Hz across all machines, with smooth walker interpolation on fast machines and rain/snow drawn every frame.
- **Pixel-identical rendering & CPU speed-ups:**
  - Dirty-check mouse pointer, STE Blitter sprites with empty-row trimming (or pre-shifted cache on plain ST), pre-shifted 8×11 small sprites (`p8_spr8`), IKBD-safe chunked Blitter 3D window copy (`p6_cpy`), boot-computed slope table + rewritten landscape triangle fill (`p6_slope`, `p6_tri`), and **triple buffering** (3rd screen at `$B0000`).
  - **Measured Hatari FPS (base → full set):** STE 8 MHz map `5.08 → 6.58` (+29.5%), zoomed `get_men` `2.97 → 4.58` (+54.2%), battle `4.44 → 5.71` (+28.5%); STE 16 MHz `10.10 → 14.11` / `6.35 → 9.63` / battle `9.31 → 12.68`; Plain ST 8 MHz `3.47 → 4.48` / `2.48 → 3.53`; Mega STE 16 MHz + cache `8.42 → 11.71` / `5.10 → 7.97`.
- **STE DMA audio & Falcon fix (`snd_*`, `fal_ym`):** Routes SFX to STE DMA on STE/Mega STE/TT/Falcon (plain ST keeps YM); fixes Falcon YM mirror bus error (`$FF8804/06` → `$FF8800/02`).
- **Native hard-disk support (`--hd`):** Replaces FDC/sector driver with GEMDOS calls via a TOS low-RAM swap, saving to `SAVEDISK.DAT` (400 KB).
- **QoL, UI & machine fixes:** Top-bar hover tooltips, town workshop hover status, full keyboard shortcuts, 32-key FIFO buffered typing, clickable golden **VICTORY** button, `F5`/`Alt+D` 3D detail toggle (High/Medium/Low), TT/Falcon ST-Low video switch and pointer fix, Mega STE 16 MHz + cache enable (`pm_mste`), IKBD mouse clamp (`p4_clamp`), resource cache cap (`pm_cachecap`), and discreet `v1.0 enhanced by dad_prg` credit.

## How It Works

- **Patch injection (`tools/wwpatch.py`):** Prepends a loader to `AUTO\WW1.PRG` carrying the payload in its data segment. Copies patch code to `$72000–$77FFF` and tables above `$B0000` (triple buffer `$B0000`, slope table `$B8000`, sprite cache `$DF000`), runs the original RNC-variant unpacker (`$576–$1D2AD`), then verifies every site's original bytes before applying all-or-nothing (`PMPO`/`PMPF` at `$727F8`).
- **HD TOS swap:** Saves up to ~112 KB of TOS/driver low RAM at boot and swaps it in/out around every GEMDOS call.
- **Deeper documentation:** [`PLAN.md`](PLAN.md), [`patches/PATCHES.TXT`](patches/PATCHES.TXT), [`patches/README_HD.TXT`](patches/README_HD.TXT), [`patches/README_FLOPPY.TXT`](patches/README_FLOPPY.TXT), [`patches/WRITING_DISKS.TXT`](patches/WRITING_DISKS.TXT), and `work/notes/`.

## Files Needed

Obtain the original Electronic Arts STX release (git-ignored) and convert it with `tools/stx2st.py`:

| File | Bytes | MD5 |
|---|---:|---|
| `originals/powermonger_-_world_war_i_edition_electronic_arts.zip` | 889,898 | `934d176f1781b22bb03b276aa067c130` |
| `.stx` inside zip (Pasti) | 889,658 | `8d2f6c6b6ecc060524950aab4ffefb7b` |
| `disks/ea.st` (derived via `tools/stx2st.py`) | 409,600 | `95354c89884a4cb82b62fe63400bf750` |
| `AUTO\WW1.PRG` (inside `ea.st`) | 76,336 | `dc93b917458125398a072c95f452f4b0` |

## Build, Run & Package

```sh
python3 tools/stx2st.py <EA .stx> disks/ea.st
python3 tools/wwpatch.py verify
python3 tools/wwpatch.py build --floppy --out build/default
python3 tools/wwpatch.py build --hd --out build/hd
tools/run.sh [ste|st|megaste|tt|falcon|orig]
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]
tools/run_floppy.sh [ste|st|megaste|tt|falcon]
tools/play.sh [--machine st|megast|ste|megaste|tt|falcon] [--ram KiB] [--mhz] [--original] [--fresh]
tools/package.sh
python3 ../../../tools/make_game_vhds.py powermonger-ww1   # standalone 8 MB .vhd
```

Outputs in `dist/`:
- `PowermongerWW1_v1.0_patched_floppy_<date>.zip` — `PowermongerWW1_patched.st` + `.msa`, `README.TXT`, `PATCHES.TXT`, `WRITING_DISKS.TXT`
- `PowermongerWW1_v1.0_patched_hd_<date>.zip` — HD folder (`POWERMONGER_WW1/`)
- `PowermongerWW1_v1.0_patched_vhd_<date>.zip` — standalone 8 MB auto-booting `PowermongerWW1_v1.0.vhd`

## Compatibility & Notes

- Hatari-tested on **ST** (TOS 1.04, 1 MB), **STE** (TOS 1.62, 1 MB), **Mega STE** (TOS 2.06, 4 MB, 16 MHz+cache), **TT** (TOS 3.06, 4 MB), and **Falcon** (TOS 4.04, 4 MB, RGB & VGA).
- Not yet tested on real hardware. Known minor HD issue on Hatari Falcon: occasional lost first mouse click after save/load.
