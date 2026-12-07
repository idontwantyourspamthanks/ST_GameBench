# Triage Report: Mean Streets (`mean-streets`)

## Header & Metadata
- **Title**: Mean Streets
- **Slug**: `mean-streets`
- **Loader**: PP's HAGA conversion (`RUNME.TOS` + `HAGA`, target `MEANSTRT`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS (boots to GOS / blocked at manual copy-protection prompt)**
- **Tested Scene**: Booted past HAGA splash and cover art (`MS240R.BMP`) into `Starting GOS ...` and the manual copy-protection screen. Live gameplay was **not** reached because the HAGA-packaged image retains randomized manual-lookup copy protection.

## Boot & Navigation Recipe
```
wait:6,key:space,wait:15,key:Return,wait:5
```
- `wait:6,key:space`: dismisses PP HAGA hardware-detect splash.
- `wait:15`: loads *Mean Streets* cover screen (`MEANSTRT/MS240R.BMP`) and transitions to `Starting GOS ...`.
- `Starting GOS ...` immediately presents a randomized manual-lookup prompt, e.g.:
  - `"On page 25 of the manual, under the paragraph titled PLAYING TIPS type in the 1st word and press [ENTER]."`
  - `"On page 14 of the manual, under the paragraph titled WHERE TO GO type in the 7th word and press [ENTER]."`
  - `"On page 2 of the manual, under the paragraph titled LOADING INSTRUCTIONS type in the 3rd word and press [ENTER]."`
- Incorrect input (or empty `[ENTER]`) re-prompts with a new random page/paragraph/word question; no manual text is bundled in `originals/MEANSTRT/` (`SOLUTION.TXT` only contains gameplay walkthrough/passcards).

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Not profiled in live gameplay**: blocked at the randomized manual copy-protection gate prior to the speeder/investigation engine.

## Top CPU Hotspots
- Not profiled (manual copy-protection gate).

## Hardware & Compatibility Notes (`hwscan.py`)
- Not scanned (did not reach live gameplay).
- Per `originals/MEANSTRT/README.TXT` and `LOG.TXT`, this is PP's Nov 2015 HAGA conversion (1 MB RAM min, overscan hi-color intro pic on STE, HAGA statesaves `/` on NumPad, exit `*` on NumPad; in-game save/load disabled).

## 1 MB STE Improvement Suggestions
1. **Crack / Bypass Manual Copy Protection**: The highest-priority fix for usability and automated testing is patching out the manual-lookup check in `MEANSTRT/FILES/MSD` (or supplying a pre-cracked binary) so the game boots directly into Tex Murphy's speeder/office.
2. **Re-triage Post-Crack**: Once the copy-protection check is bypassed, re-run `triage_probe.py --profile --vbls 200` during both 3D speeder flight (Access Software's *Echelon* engine) and 2D room-search scenes to measure VBL budget and identify 3D polygon/projection hotspots for 1 MB STE optimization.
