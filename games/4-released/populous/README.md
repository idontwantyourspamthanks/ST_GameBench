# Populous (v1.1)

**Original game:** Bullfrog Productions / Electronic Arts (1989)  
**Status:** Done (v1.1)  
**Source:** PP's HAGA hard-disk conversion (`originals/POPULOUS/`)  
**Requirements:** 1 MB RAM minimum (ST, STE, Mega STE; TT & Falcon via floppy build)

## Why

- **Clock-coupled simulation:** Ran 1 turn per rendered frame (~3.0–8.7 turns/s on 8 MHz STE, 2× at 16 MHz, ~25 on TT, ~42 on Falcon).
- **Heavy CPU bottlenecks:** Land-score calculation took 33% of a busy frame, alongside software tile/cliff/sprite blits, a 32 KB background copy, every-VBL pointer redraws (7.4%), and Timer-A YM sample playback.
- **Copy-protection & crash bugs:** Protection check (`$EE16`) triggered Armageddon once >18 peeps existed on unprotected runs; garbled IKBD mouse packets during disk access crashed the game; 4 MB HAGA whole-image cache overwrote patch RAM; Falcon bus-errored on YM mirror `$FF8804/06` in both `DEMO.TOS` and `POPULOUS.TOS`; TT/Falcon lost or flickered the mouse pointer.

## What Was Done

- **Fixed 5.0 turns/s world clock (`pop_tick*`):** Locks world simulation to **5.0 turns/s** at both 50 Hz and 60 Hz across all machines while keeping pointer and scrolling smooth (paused, paint mode, and 2P link games remain unthrottled).
- **Pixel-identical speed-ups & STE DMA sound:**
  - **v1.0:** Optimized land-score and land-mul, dirty-check pointer redraw, 13-register `movem` 32 KB background copy (247.6k → 138.7k cycles/frame).
  - **v1.1:** Optimized terrain/object tile blit (`pop_tile`), cliff blit (`pop_cliff`), 16px sprite blit (`pop_spr16`), STE DMA SFX on STE/Mega STE/TT/Falcon (`pop_snd*`, plain ST keeps YM), and `F5` Low Detail toggle (`pop_detail*`, skips decorative trees/rocks/cliff blocks and freezes water animation).
  - **Measured Hatari FPS (8 MHz STE busy map):** `~3.2` → **`5.6 fps`** (`5.4 fps` during earthquakes/volcanoes), holding the full 5.0 turns/s.
- **QoL & UI:** 23 keyboard shortcuts (`pop_keys*`, guarded against text entry and dialogs), hover tooltips in the top book strip showing icon name, key, and manna cost (`pop_tooltip`), and discreet `v1.1 enhanced by dad_prg` title credit.
- **Bug & machine fixes:** Neutralized `$EE16` Armageddon trap (`pop_noprot`), filtered malformed IKBD packets (`pop_ptrfix`), Falcon YM mirror fixes (`pop_fal_ym*`), TT/Falcon visible pointer (`pop_tt_ptr*`), and HAGA `pp_bigram_cache` + `pp_nofade`.

## How It Works

- **HD delivery (`tools/poppatch.py`):** Appends a 16.9 KB sparse segment payload to unpacked `RUNME.TOS`, copies it to `$B3000–$BDFFF` (below `$C4000` for 1 MB + HDDRIVER safety), replaces `FILES\POLA` with `patches/loader.s` (`Pexec(3)` → apply → `Pexec(4)`), and patches `HAGA`. `POM` and `POP` stay byte-identical.
- **Floppy delivery:** Double-sided 80×10 (800 KB) `Populous_boot.st` (side 0 FAT12 from `POP` + patched `AUTO\LOADER.PRG`, side 1 raw `POM` title music, payload in `POM`'s unused tracks 52–77 with internal stack for TOS 4.04 safety), paired with blank 720 KB `Populous_save.st`.
- **Automatic relocation:** `poppatch.py` assembles patches twice to build a 32-bit relocation table so `apply` automatically relocates game addresses for TT (`+$3E56`) and Falcon (`+$5222`), flushes 68020+ caches, and verifies all original bytes before writing (`POPO`/`POPF`).
- **Deeper documentation:** [`PLAN.md`](PLAN.md), [`patches/README.md`](patches/README.md), [`patches/README_HD.TXT`](patches/README_HD.TXT), [`patches/README_FLOPPY.TXT`](patches/README_FLOPPY.TXT), [`patches/WRITING_DISKS.TXT`](patches/WRITING_DISKS.TXT), and `work/notes/` (including `bullfrog_family.md`).

## Files Needed

Obtain PP's HAGA hard-disk version and place `POPULOUS/` under `originals/` (git-ignored):

| Path | Bytes | MD5 |
|---|---:|---|
| `POPULOUS/FILES/D15RF.FIC` | 66,238 | `c968ea4d4748982611f1104c3300c584` |
| `POPULOUS/FILES/D15RH.FIC` | 66,063 | `36d430583c4992db8adc6606be9d460d` |
| `POPULOUS/FILES/POLA` | 1,556 | `2bf81f3b87d34117db0f37375ee98a20` |
| `POPULOUS/FILES/POM` | 409,600 | `f1ddd7bf31cb7601828410fbd76b57fc` |
| `POPULOUS/FILES/POP` | 524,288 | `c0f1dd8af83236143fe80d919d7ff02f` |
| `POPULOUS/FPO273.HST` | 69,888 | `49402ea2f4ebcebdee69ac727ada5068` |
| `POPULOUS/HAGA` | 13,448 | `b34607ed9baecc5982a5a01ecaf5a3dd` |
| `POPULOUS/LOG.TXT` | 751 | `e4d1e53dc87901403e59b2840e8673bb` |
| `POPULOUS/LPO273.HST` | 69,888 | `8b5c57a17c73ccb73766d734e6fc7287` |
| `POPULOUS/PO240R.BMP` | 77,878 | `aab60d8ee5df6117855f15f04a54e5ae` |
| `POPULOUS/POPULOUS.SWR` | 49,309 | `b575ccc7f248db9661efd9ab5726d81e` |
| `POPULOUS/README.TXT` | 427 | `3ae90ab63c85e4e7f08cc2ade4e7e99d` |
| `POPULOUS/RUNME.TOS` | 3,510 | `bc637e81c4e5a2660ebb7e9baf09c2b5` |

## Build, Run & Package

```sh
python3 tools/poppatch.py verify
python3 tools/poppatch.py build --hd --out build/dist_hd
python3 tools/poppatch.py build --floppy --out build/dist_floppy
tools/run.sh [ste|st|megaste|tt|falcon|orig]
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]
tools/run_floppy.sh [ste|st|megaste|tt|falcon]
tools/package.sh
python3 ../../../tools/make_game_vhds.py populous   # standalone 8 MB .vhd
```

Outputs in `dist/`:
- `Populous_v1.1_patched_hd_<date>.zip` — HD folder (`POPULOUS/`)
- `Populous_v1.1_patched_floppy_<date>.zip` — `Populous_boot.st`/`.msa`, `Populous_save.st`/`.msa`, `README.TXT`, `WRITING_DISKS.TXT`
- `Populous_v1.1_patched_vhd_<date>.zip` — standalone 8 MB auto-booting `Populous_v1.1.vhd`

## Compatibility & Notes

- Hatari-tested on **ST** 1 MB (TOS 1.04), **STE** 1 & 4 MB (TOS 1.62, 8/16 MHz, 50/60 Hz, ACSI+HDDRIVER), **Mega STE** 4 MB (TOS 2.06, 16 MHz), and via floppy on **TT** 4 MB (TOS 3.06) and **Falcon** 4 MB (TOS 4.04). (TT/Falcon require the floppy build because PP's stock HD loader does not start on them.)
- Not tested on real hardware. Known open visual issue noted in `work/notes/bug_render_flicker.md`: render-only passes above 8 MHz can briefly flash blank/half-drawn terrain once per turn.
