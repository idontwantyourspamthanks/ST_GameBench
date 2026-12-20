# Midwinter II: Flames of Freedom (v1.7)

**Original game:** Maelstrom Games / MicroProse (1991)  
**Status:** Done (v1.7)  
**Source:** PP's April 2014 HAGA hard-disk conversion + Amiga Disk 1 (`alt/amiga/disk1.adf`) for STE DMA audio  
**Requirements:** 1 MB RAM minimum (2 MB recommended on HD for STE/Mega STE Amiga sound; floppy keeps Amiga sound at 1 MB)

## Why

- **Slow 3D view & clock-coupled speed:** Baseline ran at ~4 fps on an 8 MHz STE while running **2.3× too fast at 16 MHz** (1 clock minute every 33 passes).
- **Yoke-style steering:** Mouse, joystick, and keyboard fed an undecaying turn-rate accumulator (`$6fb6/$6fba`).
- **Loader & RAM limits:** PP's HAGA faded to grey on every 200 KB read, doubling screen-change load times, and on ≥4 MB 68000 machines cached disk images over `$B3000`, hanging at the title.
- **Audio & platform gaps:** ST lacked the Amiga's sampled SFX and 4-channel module music; Atari TT lost its mouse pointer on 2D map screens; real STE/Mega STE floppy drives hit FDC timeouts, head-alignment, drive-B probe, and PSG port-A direction lockups.

## What Was Done

- **Fixed 5 Hz world + 25 Hz smooth motion for all 22 vehicle types (`p3cp_*`, `p3c_*`, `tick_vbl`):** World is locked at **5.00 steps/s** across 8/16/32 MHz and 50/60 Hz. Predict-ahead extrapolation renders up to 25 fps between steps across all 22 vehicles and on foot (66/66 runs bit-exact at 32 MHz), with terrain-following height and fire-rate fixes.
  - **Measured FPS (2 MB STE, 8 / 16 / 32 MHz):** On foot `5.3 / 10.9 / 24.9`; Jeep `5.0 / 9.5 / 22.1`; Biplane `9.2 / 24.5 / 24.9`; Helicopter `5.2 / 10.2 / 23.7`; standing Helicopter/Bus ~25 fps even at 8 MHz.
- **Pixel-identical 3D speed-ups (~18–23% faster on 8 MHz STE):** Unrolled terrain grid clear, vertex projection and `/512` shift optimizations, clean-prefix cockpit/sky redraw, terrain cell height culling, cockpit-occluded polygon culling, all-vehicle static-frame skip, plus (v1.7) HUD radar rotation and trivial edge clipping.
- **Selectable 3D detail mode (v1.7, `p8_det_*`, `p8_obj_cull`):** Press `D` in 3D view to cycle **HIGH** (default, full dithering), **MEDIUM** (distant scenery cull, ~+10% FPS), and **LOW** (tighter cull + flat terrain, ~+20% FPS on 8 MHz STE).
- **Direct controls (`p5_ctl_*`):** Direct mouse turning and constant-rate joystick/keyboard turning tied to the logic tick.
- **Amiga SFX & Music on STE DMA (v1.5–v1.6.2, `asn_*`, STE & Mega STE):** 4-voice port of the Amiga SFX driver (6,258 Hz mono) + 4-channel Amiga music player (12,517 Hz mono, all 13 ST-used tunes with LED-filtered samples) via a 2,048-byte DMA ring (`$BB000–$E61B2`, 176 KB). Plain ST/TT/Falcon keep YM. On 1 MB HD boots where HAGA's TOS swap buffer overlaps `$E2B6A+`, an `ASNE` end-canary cleanly falls back to YM (v1.6.2).
- **Atari Jaguar pad (v1.4, `jag_*`):** Supported on STE enhanced joystick ports in J-mode (`D-pad` = stick, `B` = fire, `A/C` = `<`/`>`, `Option` = Esc, `Pause` = `P`, `1–9/0` = `F1–F10`, `*`/`#` = keypad `-`/`+`).
- **Loader, TT & real-floppy fixes:** `pp_nofade` (halves screen-change load time: 349 → 173 frames), `pp_bigram_cache` (fixes ≥4 MB hangs), TT 2D map pointer fix (`p8_tt_ptr`), v1.6 real-floppy fixes (track-0 head park, doubled 68000 FDC timeout, single-drive `_nflops==1` skip of drive-B probe, halved campaign-copy buffer, paired `.st` + `.msa` + `WRITING_DISKS.TXT`), v1.6.1 PSG reg 7 port-A direction fix (`ym_porta`, confirmed on real STEs), and discreet `v1.7 enhanced by dad_prg` credit on the title screen.

## How It Works

- **HD delivery:** `tools/mw2patch.py` unpacks `RUNME.TOS`, grows its relocation-adjusted data segment by 32,802 B to stage a 32 KB payload to `$B3000–$BAFFF`, and hooks PP's patcher tail (`$594–$59F`). The trampoline verifies every boot site before writing all-or-nothing (`MWPO`/`MWPF` at `$B2FF8`); overlay sites hook `sub_2783E` at `$2789A`. A 94-byte splice in `RUNME.TOS` loads `FILES\ASNBANK.BIN` to `$BB000`.
- **Floppy delivery:** Payload + Amiga sound bank (209,330 B) are appended as FFA file 10 on track-sides 81–126 and loaded by a 36-byte stage-1 in the FFA boot stub (`$4DDAA`).
- **Deeper documentation:** [`REPORT.md`](REPORT.md), [`PLAN.md`](PLAN.md), [`patches/README.md`](patches/README.md), [`patches/PATCHES.TXT`](patches/PATCHES.TXT), [`patches/WRITING_DISKS.TXT`](patches/WRITING_DISKS.TXT), and `work/notes/`.

## Files Needed

Obtain PP's April 2014 HAGA hard-disk version and Amiga Disk 1 (SPL release) and place them here (git-ignored):

| File | MD5 |
|---|---|
| `RUNME.TOS` | `dc9f8a6c0a673e2d12d7f428ea120b73` |
| `HAGA` | `b34607ed9baecc5982a5a01ecaf5a3dd` |
| `FILES/FFA` | `b3e128ad8ee6c023d75d7e10f7a86fdd` |
| `FILES/FFB` | `9d4ea2ddfcfe5fa7fdf7b54f26168ed3` |
| `FILES/FFC` | `252d0ad0674db02ba5d104891db12e29` |
| `FILES/FFD` (blank campaign disk) | `5e034299f50432eb6fe5e7048a5d2ccc` |
| `FILES/FFE` | `543b759762797ffc8e861e28a6a1f8c4` |
| `FFF273.HST`, `LFF273.HST`, `FF240R.BMP` | intro pictures |
| `alt/amiga/disk1.adf` (Amiga Disk 1 of 3, required for Amiga audio) | `a30c167b5eb21f5a47df8c56b0b65574` |

## Build, Run & Package

```sh
python3 tools/asn_build.py                           # builds build/asn_bank.bin from alt/amiga/disk1.adf
python3 tools/mw2patch.py verify
python3 tools/mw2patch.py build                      # patched HD copy in build/game/
python3 tools/mw2patch.py build --floppy --zip out.zip
tools/run.sh [ste|st|megaste|tt|falcon|orig]
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]     # standalone auto-booting .vhd from dist/
tools/run_floppy.sh [ste|st|megaste|tt|falcon]       # 4-disk floppy set from dist/
tools/play.sh [--machine st|megast|ste|megaste|tt|falcon] [--ram KiB] [--original] [--fresh]
tools/package.sh                                     # HD + floppy zips into dist/
python3 ../../../tools/make_game_vhds.py midwinter2  # standalone 8 MB .vhd
```

Outputs in `dist/`:
- `Midwinter2_v1.7_patched_<date>.zip` — HD folder (`MW2PATCH/`, includes `FILES/ASNBANK.BIN`)
- `Midwinter2_v1.7_patched_floppies_<date>.zip` — 4-disk set (`FFA_boot`, `FFB_graphics`, `FFC_missions`, `FFD_campaign_blank` as both `.st` and `.msa`) + `README.TXT` + `WRITING_DISKS.TXT`
- `Midwinter2_v1.7_patched_vhd_<date>.zip` — standalone 8 MB auto-booting `Midwinter2_v1.7.vhd`

## Compatibility & Notes

- Tested in Hatari on **ST** (TOS 1.04, 1/4 MB), **STE** (TOS 1.62, 1/4 MB, 8/16 MHz), **Mega STE** (TOS 2.06, 1–14 MB), and **TT** (TOS 3.06, 4 MB, `--mmu true`). Falcon does not run MW2 (stock loader issue).
- Floppy v1.6.1+ was confirmed working on **real STEs and a real Mega ST** after the PSG reg 7 port-A fix.
- Known minor items: Crawler is slow on Hatari TT; music stutters briefly during HAGA hard-disk reads.
