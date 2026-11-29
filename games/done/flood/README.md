# Flood (v1.1)

**Original game:** Bullfrog Productions / Electronic Arts (1990)  
**Status:** Done (v1.1)  
**Source:** PP's Gamex conversion (`originals/FLOODGX/FILES/`) + Amiga ADF (`alt/amiga/Flood (Bullfrog + Electronic Arts).adf`)  
**Requirements:** 1 MB RAM minimum (ST, STE, Mega STE, TT, Falcon)

## Why

- **Jerky chunk-scrolling & 8 MHz slowdowns:** Stock ST redrew the entire 20×12 tilemap in software (43.6–51.8% CPU) with jarring 128-pixel horizontal chunk jumps, plus CPU-shifted 32×32 sprites (12.8%) and Timer-A YM digi-SFX (12.7%), dropping Level 1 from 25 fps to **17.5–20.0 fps** whenever SFX played.
- **Uncapped fast-machine speed:** A 1-VBL wait made 16 MHz Mega STE run at 43 fps (2.5× speed) and 32 MHz TT at 50 fps (2.9× speed).
- **Audio & Falcon crash:** Minimal YM music and noisy 4-bit Timer-A digi-SFX that wrote Falcon-illegal YM mirror `$FF8804/06` (`$01ACD4`, bus error on Falcon).
- **Visual & control flaws:** Tilesets B and C duplicated tileset A's palette; 1-frame-lagged `$15/$16` IKBD joystick polling made water-exit/ledge-wrapping sluggish; staircase walk animation aliased/froze on 8-frame-period stairs.

## What Was Done

- **STE Blitter acceleration & smooth 1-pixel horizontal scrolling (`patches/flood_patch.s`):**
  - Replaced 128-pixel chunk jumps with continuous 1-pixel camera tracking centered on Quiffy, caching a 21-tile-wide (336×192) background buffer (`bg_cache`) copied via STE Blitter `FXSR` barrel-shifting (`SKEW = $80 | (16 - fine_x)`), with a dedicated CPU `lsl.l` shift path on plain ST and TT.
  - Pixel-aligned water overlay (`$013988`) shifted by `fine_x` with left/right clipping.
  - STE Blitter `SKEW` + `NFSR` + `ENDMASK` 32×32 masked sprites (**4.3× faster**: 12.8% → 3.0% CPU), with runtime Blitter probe (`$FFFF8A3C`) and clean CPU fallback.
- **Fixed 25.0 Hz VBL frame pacing (`$01328E`):** Exact 2-VBL intervals (25.0 fps) eliminating 8 MHz slowdowns (`17.5–20.0` → **`25.0 fps`**) and preventing 2.5×–2.9× speedups on Mega STE/TT/Falcon.
- **Full Amiga 4-channel stereo audio on STE DMA (12,517 Hz):**
  - Relocated the exact 3,932-byte Amiga 68000 music/SFX sequencer from the Amiga ADF, redirecting Paula writes to 4 Virtual Paula channels mixed into an atomic cursor-tracked 2,000-byte (80 ms) circular STE DMA ring buffer (glitch-free at 50/60/71 Hz).
  - Full Amiga music (`AM_MUS.BIN`, 129,920 B) on Title/High-Score/Ending and full Amiga 4-channel stereo SFX (`AM_SFX.BIN`, 99,460 B) in gameplay (cutting audio CPU 12.7% → 8.0%).
  - Runtime STE DMA probe (`$FFFF8901`) with plain-ST YM fallback + Falcon-safe YM mirror fix (`$01ACD4`, 0 `crit` in `tools/hwscan.py`).
- **Controls & polish:** Zero-lag IKBD `$14` joystick event reporting with overrun-safe ISR and short Blitter HOG chunks (≤0.48 ms), staircase walk-animation anti-aliasing fix (`$01D3C4`), restored Amiga 12-bit STE palettes for tilesets B and C, IKBD mouse disable/restore, TT/Medium-res → ST-Low video mode switch/restore, and discreet `"enhanced by dad_prg v1.1"` title banner.

## How It Works

- **Standalone relocatable PRG (`tools/build_flood.py`):** Unpacks C3-compressed `FLO.FIC` into a clean relocatable TOS PRG (`FLO.PRG`, no Gamex loader required), extracts and relocates the Amiga sequencer, music, SFX, and palettes from the Bullfrog LZ77 ADF, assembles `patches/flood_patch.s`, and links everything together. Uses unused RAM `$068000–$0F7FFF` for `bg_cache`, Amiga audio banks, and the DMA ring buffer.
- **Deeper documentation:** [`patches/flood_patch.s`](patches/flood_patch.s), [`tools/build_flood.py`](tools/build_flood.py), and [`work/notes/baseline.md`](work/notes/baseline.md).

## Files Needed

Place the original files here (git-ignored):

| File | MD5 |
|---|---|
| `originals/FLOODGX/FILES/FLO.FIC` (plus the other data files in `FILES/`, excluding `INTRO.TOS` and `LOADER.PRG`) | `81a6554abb7f7da0e661871720f190aa` |
| `alt/amiga/Flood (Bullfrog + Electronic Arts).adf` | `73ebdd6bde4f8210c882a797367f3245` |

## Build, Run & Package

```sh
python3 games/done/flood/tools/build_flood.py
python3 games/done/flood/tools/package_flood.py --version v1.1   # also builds standalone .vhd
games/done/flood/tools/run_ste.sh                                # or run_megaste.sh, run_tt.sh, run_falcon.sh, run_floppy.sh
```

Outputs in `dist/`:
- `Flood_hd_v1.1.zip` — HD `FLOOD/` folder (`FLO.PRG`, `AM_MUS.BIN`, `AM_SFX.BIN`, game data, `README.TXT`)
- `Flood_floppy_v1.1.zip` — auto-booting 720 KB floppy (`Flood_v1.1.st` with `\AUTO\FLO.PRG`)
- `Flood_vhd_v1.1.zip` — standalone 8 MB auto-booting `Flood_v1.1.vhd`

## Compatibility & Notes

| Machine | Media | Live Lv1 FPS | Audio | Status |
|---|---|---:|---|---|
| **1 MB 8 MHz STE** (TOS 1.62) | HD & 720 KB Floppy | **25.0 fps** (up from 17.5) | 12.5 kHz Stereo Amiga DMA | Pass |
| **1 MB 8 MHz ST** (TOS 1.04) | HD | **25.0 fps** (CPU fallback) | ST YM fallback | Pass |
| **2 MB 16 MHz Mega STE** (TOS 2.06) | HD | **25.0 fps** (paced) | 12.5 kHz Stereo Amiga DMA | Pass |
| **4 MB 32 MHz TT** (TOS 3.06) | HD | **25.0 fps** (CPU scroll path) | 12.5 kHz Stereo Amiga DMA | Pass |
| **4 MB 16 MHz Falcon** (TOS 4.04) | HD | **25.0 fps** | 12.5 kHz Stereo Amiga DMA | Pass |
