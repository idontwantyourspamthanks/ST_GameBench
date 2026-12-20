# Sensible Player Manager (v1.5.1)

- **Slug:** `sensible-player-manager`
- **Status:** Done (v1.5.1)
- **Source:** Player Manager v1.5.1 grafted with Sensible Soccer v1.1 match engine, Amiga 12-bit STE graphics, and STE Hardware DMA Amiga 8SVX audio (`originals/PLAYERME/`, `originals/sensible-amiga/`, `originals/sensible-soccer/`).
- **Requirements:** 2 MB+ Atari STE / Mega STE.

## Build, Run & Package

```sh
python3 tools/pmpatch.py                        # builds into build/game/
tools/run.sh [ste|st|megaste|tt|falcon|orig]    # standard Hatari launcher (default: ste 2 MB)
tools/run_ste.sh                                # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]   # standalone auto-booting .vhd from dist/
tools/play.sh [--original] [--machine ste|megaste|st] [--ram 2048|4096] [--fresh]
bash tools/package.sh                           # HD zip + standalone 8 MB .vhd
```
