# B-17 Flying Fortress — 1 MB STE Triage Report

## Header & Metadata
- **Title**: B-17 Flying Fortress
- **Slug**: `b17-flying-fortress`
- **Loader**: PP's HAGA conversion (`RUNME.TOS` + `HAGA`, `B17FF.PCH`, `FILES/FF1`, `FILES/FF2`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS** (boots cleanly past HAGA screen, MicroProse presents, title screen, intro credits, and language select to `Select Your Bomber` on 1 MB STE).
- **Tested Scene**: `Select Your Bomber` menu (after selecting `FRANCAIS` at center of language screen). **Note on live gameplay**: The `Select Your Bomber` screen is mouse-driven (cursor starts at center over the bomber cards), and `tools/triage_probe.py`'s `click:X:Y` uses absolute `xdotool mousemove --window` rather than relative mouse packets, so the Atari IKBD cursor could not be moved left onto the `SELECT BOMBER` button within `triage_probe.py`. Profiling and `hwscan.py` were captured at `Select Your Bomber`.

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/b17-flying-fortress \
  --steps "wait:8,key:space,wait:35,key:space,wait:85,click:416:280,wait:6" \
  --profile --vbls 200
```
- `wait:8,key:space`: Dismisses PP HAGA green info screen.
- `wait:35,key:space,wait:85`: Advances through `MICROPROSE PRESENTS`, title screen, and intro credits to `CHOOSE LANGUAGE`.
- `click:416:280,wait:6`: Clicks center flag (`FRANCAIS`) to enter `Select Your Bomber`.
- **To reach live gameplay manually / with relative mouse**: Move mouse cursor left to `SELECT BOMBER` (`x≈220, y≈305` in 832x588) and left-click to start mission briefing / flight.

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
*(Measured at `Select Your Bomber` menu; live 3D flight / crew-station gameplay not yet profiled.)*
- **Buffering Mode**: Static menu screen at `$070600` (`flips: 0` over 200 VBLs).
- **Presented FPS & VBLs/Frame**: Not applicable on static menu (`flips: 0`).
- **Total Cycles/VBL**: `23,325,584` total cycles over `145.55` effective VBLs (`160,258` cycles/VBL).
- **Idle / VBL-Wait Spin**: `$00f324: tst.b $2cca.w / beq.b $f324` inside `$00f2c2..$00f32a` (**87.54%** of total cycles = `20,418,216` cycles).
- **Busy Cycles/VBL & Busy VBLs**: `~2,907,368` busy cycles (`~18.14` busy VBLs across `145.55` VBLs = `~19,975` busy cycles/VBL, ~12.46% CPU load on menu for cursor, palette/Timer B, and background tasks).
- **Active Interrupts & Hardware State**:
  - HBL `$68`: `$00d852` (custom HBL handler)
  - VBL `$70`: `$00ed36` (custom VBL handler)
  - Timer C `$114`: `$00f4c6` (custom Timer C handler)
  - IKBD `$118`: `$00e9a2` (custom IKBD mouse/keyboard handler)
  - Timer B `$120`: `$00f47a` (active raster split via `MFP_TBCR`/`MFP_TBDR`)
  - Timer A `$134`: `$00f1aa` (custom Timer A handler, increments `$2a00.w`)
  - STE Hardware: `screen_base=$070600`, `sync_ff820a=$fe` (50 Hz), `res_ff8260=$00` (ST Low), `ste_linewidth_ff820f=$00`, `ste_hscroll_ff8265=$00`, `ste_dma_ctrl_ff8901=$00`, `blitter_ctrl_ff8a3c=$08` (unused).

## Top CPU Hotspots (Menu Scene)
| PC Range | % Total Cycles | Cycles/VBL | Likely Role (from `triage.json`) |
|---|---:|---:|---|
| `$00f2c2–$00f32a` | 87.54% | 140,281 | VBL-wait spin (`tst.b $2cca.w / beq.b $f324`) + `move.l (a0)+,(a1)+` |
| `$00f7b8–$00f81a` | 3.11% | 4,982 | Masked sprite/cursor draw (`move.l (a0),(a2)+`, `and.l d5/d6,(a0)+`) |
| `$03c89e–$03c8dc` | 1.88% | 3,006 | UI / state table poll (`btst.b #$0,(a1,d0.w)`) |
| `$00f1aa–$00f252` | 1.50% | 2,402 | Timer A `$134` ISR (`bclr.b #$5,$fa0f.w`, `addq.l #$1,$2a00.w`, `divu.w #$64,d1`) |
| `$00eccc–$00ecf0` | 1.35% | 2,158 | XOR/copy blit (`eor.l d0,(a0)+`, `dbra d2,$ece0`) |
| `$00f87c–$00f89a` | 1.05% | 1,681 | `move.l (a0)+,(a1)+` buffer copy |

## Hardware & Compatibility Notes (`hwscan.py`)
- `hwscan` over `$d800–$69200` (375,296 bytes, 39% code): **0 critical**, **13 warnings**:
  - `MFP_IRQ` (6 warnings at `$00eae2–$00f4e6`): `bclr.b`/`bset.b` on `MFP_ISRA`/`MFP_ISRB`/`MFP_IERB`.
  - `MFP_TIMER` (6 warnings at `$00f42e–$00f48e`): `MFP_TBCR` (`$fa1b`) and `MFP_TBDR` (`$fa21`) for Timer B raster splits.
  - `VECTOR` (1 warning at `$00f480`): writes Timer B vector `$120`.
- No Falcon YM mirror writes (`$ff8804/06`), no illegal RAM accesses, runs cleanly in 1 MB RAM.

## 1 MB STE Improvement Suggestions
1. **Re-profile Live 3D Flight Gameplay with Relative Mouse Support**:
   - Add `mousemove_relative` (or mouse grab) to the test harness to click `SELECT BOMBER` and launch a mission so the 3D exterior/cockpit renderer's VBL budget can be measured.
2. **STE Blitter for Polygon/Horizon Clear & Cockpit Panel Blits**:
   - B-17's 3D flight view and crew-station panel switches are strong candidates for STE Blitter fills/copies (`$ff8a00–$ff8a3c`, non-HOG mode to preserve Timer B `$00f47a` raster splits).
3. **1 MB RAM Headroom**:
   - Code+data spans `$d800–$69200` (~375 KB) with `screen_base=$070600`, leaving tight headroom on 1 MB STE; avoid allocating extra large buffers.
