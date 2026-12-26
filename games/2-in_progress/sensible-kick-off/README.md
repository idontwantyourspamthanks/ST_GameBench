# Sensible Kick Off (v1.0)

An unapologetic Atari STE abomination fusing **Kick Off 2 + World Cup 90** (`KO2STE.STE` triple-buffered Blitter + hardware scrolling engine) with **Sensible Soccer v1.1** (`TEAM1MK2.CJC` / `TEAMG2.CJC` sprites, mowed stripes, 3D goal net, sticky-ball controls, banana-curl aftertouch, slide tackles, and Sensi Amiga 8SVX SFX).

## What Makes It Cursed

- **Asymmetric T-Shaped Pitch** (world coordinates, map offset `+176, +64`):
  - **North Half (Sensible Soccer)**: `X = 192..720` (`528` px wide), `Y = 368..696` (`328` px long), **`64` px wide 3D goal** (`X = 424..488`) with crossbar/top-net overlay, Sensi penalty box (`312..600 × 368..456`), red corner flags, smaller `r=64` semicircle, and adboards directly behind the halfway step-in ledges.
  - **South Half (Kick Off 2)**: `X = 0..912` (`912` px wide), `Y = 696..1392` (`696` px long), **`96` px wide goal** (`X = 408..504`), Amiga textured turf, KO2 penalty box (`192..720 × 1176..1392`), and `r=108` semicircle.
  - **Timer B Halfway-Line Raster Split** swaps pitch palette `0..7` at `split_y = 760 - cam_wy`; sprite palette `8..15` (with **dedicated warm skin on index `8`**) is untouched so players never glitch crossing halfway!
  - **Cursed T-shaped vector radar** replaces KO2's rectangular radar outline.
- **Asymmetric Teams**:
  - **Team A**: Unmodified Kick Off 2 sprites, loose non-sticky dribbling, controls, and AI.
  - **Team B**: Authentic Sensible Soccer outfield + GK sprites, **sticky-ball dribbling**, short-tap pass (`1..7` VBLs), powered shot (`8..28` VBLs) with **18-VBL banana-curl aftertouch**, slide tackle / diving header, and sliding 4-4-2 Sensi-style AI + diving GK.
- **Unified Hybrid STE DMA Audio**: `SKOSND.SND` packs all 17 KO2 Amiga samples + 9 Sensible Soccer Amiga 8SVX samples (`goal1e`, `miss3c`, `cjcgoodsave`, `hitwoodwork`, `cjywhis`, `endwhistles`, `bassdrumsound`, `BOUNCE.ST`).

## Requirements

**2 MB+ Atari STE** (TOS 1.62), **Mega STE** (TOS 2.06), or **Falcon 030** (TOS 4.02).

## Build, Run & Package

```sh
python3 tools/skopatch.py                        # builds SKOPIT0..3.STE, SKOSPR.SPR, SKOSND.SND, SKOSTE.STE
tools/run.sh [ste|st|megaste|tt|falcon|orig]     # Hatari GEMDOS launcher (default: ste 2 MB)
tools/run_ste.sh                                 # or run_st.sh, run_megaste.sh, run_tt.sh, run_falcon.sh, run_orig.sh
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon] # standalone auto-booting .vhd from dist/
bash tools/package.sh                            # HD zip + standalone 8 MB .vhd in dist/
```

In-game: **Esc** returns to menu, **H** toggles 50/60 Hz.
