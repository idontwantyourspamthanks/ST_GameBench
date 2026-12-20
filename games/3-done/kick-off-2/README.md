# Kick Off 2 + World Cup 90 (v1.0 STE Enhanced)

- **Original game:** Dino Dini / Anco Software (1990)
- **Slug:** `kick-off-2`
- **Status:** Done (v1.0 STE Enhanced)
- **Source:** PP's HAGA conversion (`originals/KICKOFF2/`) + Amiga *Kick Off 2* audio/pitches
- **Requirements:**
  - **2 MB+ Atari STE / Mega STE:** Full 50/60 FPS triple-buffered STE hardware-scrolled Amiga pitch & DMA audio engine.
  - **1 MB ST / 1 MB STE:** Automatic graceful fallback to Classic ST *Kick Off 2*.

## What Was Done (v1.0)

- **Atari STE Amiga Visuals (`patches/ko2_ste.s`, `FILES/KO2STE.BIN`, `FILES/AMIGAP0..3.BIN`):**
  - Triple-buffered 50/60 FPS full-screen 320×200 STE hardware-scrolled Amiga tiled pitches for all 4 pitch conditions (Normal, Wet, Soggy, Artificial) with 12-bit STE palettes.
  - 160 KB pre-trimmed & masked 4bpp sprite cache, 160 KB 5-scale transparent vector radar, and NFSR Blitter HUD.
  - Automatic 50 Hz PAL match mode with live `'H'` 50/60 Hz toggle.
- **Atari STE DMA Audio (`FILES/AMIGASND.BIN`):**
  - 17 Amiga 8-bit signed PCM SFX resampled to 6,258 Hz mono DMA audio.
- **HAGA & Loader (`tools/ko2patch.py`):**
  - `K2LA` stager probes STE + 2 MB+ RAM (`$1a4000`), preloads STE assets into `$16a000..$1a3fff`, and hooks `$010000` cleanly.
  - `HAGA` patched with `pp_nofade`, `pp_bigram_cache`, and `pp_phystop_ram`.
  - Discreet `enhanced by dad_prg v1.0` credit on the title screen.

## Build, Run & Package

```sh
python3 tools/ko2patch.py                       # builds into build/game/
tools/run.sh [ste|st|megaste|tt|falcon|orig]    # standard Hatari launcher (default: ste 2 MB)
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]   # standalone auto-booting .vhd from dist/
tools/run_floppy.sh [ste|st|megaste|tt|falcon]     # 720 KB .st floppy from dist/
tools/play.sh [--original] [--machine ste|st|megaste] [--ram 1024|2048|4096] [--fresh]
bash tools/package.sh                           # HD zip + standalone 8 MB .vhd + 720 KB floppy (.st/.msa)
```
