# Advanced Tactical Fighter 2 (ATF 2) — 1 MB STE Triage Report

## Header & Metadata
- **Title**: Advanced Tactical Fighter 2 (ATF 2)
- **Slug**: `atf-2`
- **Loader**: PP's HAGA conversion (`RUNME.TOS` + `HAGA`, `FILES/ATF2D.FIC`, `FILES/ATLA`, `FILES/D15RF.FIC`, `FILES/D15RH.FIC`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS** (boots past HAGA screen, title screen, and security-code screen `201` to the main operations menu on 1 MB STE).
- **Tested Scene**: Main operations menu (`ABOUT ATF...`, `SOUND`, `SKILL`, `DEMO`, `HI-SCORE`, `OPTIONS`, `TAKE OFF...`). **Note on live gameplay**: The operations menu is strictly mouse-driven (cursor starts at top-left `(0,0)`), and `tools/triage_probe.py`'s `click:X:Y` uses absolute `xdotool mousemove --window` rather than relative mouse packets, so the Atari IKBD cursor could not be moved to `TAKE OFF...` (`x≈416, y≈420`) or `DEMO` within `triage_probe.py`. Profiling and `hwscan.py` were captured at the main operations menu.

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/atf-2 \
  --steps "wait:8,key:space,wait:4,key:Return,wait:4,key:space,wait:4,key:Return,wait:4,key:F1,wait:4,key:2,key:0,key:1,key:Return,wait:4" \
  --profile --vbls 200
```
- `wait:8,key:space`: Dismisses PP HAGA green info screen.
- `wait:4,key:Return,wait:4,key:space,wait:4,key:Return,wait:4,key:F1`: Advances through title/intro to the security-code screen (`SECURITY CODE = 201`).
- `key:2,key:0,key:1,key:Return,wait:4`: Enters security code `201` and loads the main operations menu.
- **To reach live gameplay manually / with relative mouse**: Move mouse cursor to `TAKE OFF...` (bottom center) and left-click.

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
*(Measured at main operations menu; live 3D flight gameplay not yet profiled.)*
- **Buffering Mode**: Static screen at `$078000` on menu (`flips: 0`).
- **Presented FPS & VBLs/Frame**: Not applicable on static menu (`flips: 0` over 200 VBLs).
- **Total Cycles/VBL**: `23,228,212` total cycles over `144.94` effective VBLs (`160,261` cycles/VBL).
- **Idle / VBL-Wait Spin**: **94.05%** (`21,847,228` cycles) in `$0193f2..$01944c` (`tst.w $1ff86.l / bne.b $1940a`).
- **Busy Cycles/VBL & Busy VBLs**: `1,380,984` busy cycles (`8.62` busy VBLs across `144.94` VBLs = `9,528` busy cycles/VBL, ~5.95% CPU load on menu for cursor/music/Timer B).
- **Active Interrupts & Hardware State**:
  - HBL `$68`: `$0d0178`
  - VBL `$70`: `$02000a` (decrements `$1ff86.l` VBL counter, enables Timer B)
  - Timer B `$120`: `$02010a` (active raster split via `MFP_TBCR`)
  - IKBD `$118`: `$00df4c` (custom IKBD mouse/keyboard handler)
  - Timer C `$114`: `$0d3c30`, Timer A `$134`: `$000000`
  - STE Hardware: `screen_base=$078000`, `sync_ff820a=$fe` (50 Hz), `res_ff8260=$00` (ST Low), `ste_linewidth_ff820f=$00`, `ste_hscroll_ff8265=$00`, `ste_dma_ctrl_ff8901=$00`, `blitter_ctrl_ff8a3c=$08` (unused).

## Top CPU Hotspots (Menu Scene)
| PC Range | % Total Cycles | Cycles/VBL | Likely Role (from `triage.json`) |
|---|---:|---:|---|
| `$0193f2–$01944c` | 94.05% | 150,728 | VBL-wait spin loop (`tst.w $1ff86.l / bne.b $1940a`) |
| `$021fd2–$02209e` | 1.17% | 1,872 | Cursor / menu sprite save-restore (`move.w $8(a1),d5`, `dbra d7`) |
| `$00cb90–$00cbf0` | 0.59% | 952 | Fast `move.l (a1)+,(a5)+` buffer copy |
| `$02b4ec–$02b50a` | 0.43% | 684 | YM2149 PSG music register write (`movep.w d0,$0(a0)`) |
| `$02b3fe–$02b4d2` | 0.43% | 681 | Music/SFX sequencer (`cmpi.w #$0,$a(a5)`) |
| `$00e294–$00e2da` | 0.40% | 636 | String/table scan (`tst.b (a2)+`, `dbne d0`) |
| `$00d16c–$00d194` | 0.39% | 630 | Input / event helper |
| `$01a65e–$01a6d8` | 0.34% | 546 | Menu animation / UI update loop |

## Hardware & Compatibility Notes (`hwscan.py`)
- `hwscan` over `$ca00–$2c600` (130,048 bytes, 59% code): **0 critical**, **5 warnings**:
  - `MFP_IRQ` (3 warnings at `$00df54`, `$00df5a`, `$020134`): `bclr.b` on `MFP_IERB`/`MFP_ISRB`/`MFP_ISRA` in IKBD and Timer B handlers.
  - `MFP_TIMER` (2 warnings at `$02002e`, `$020112`): `bset.b`/`bclr.b #$3` on `MFP_TBCR` (`$fffffa1b`) for Timer B raster split.
- No Falcon YM mirror writes (`$ff8804/06`), no illegal RAM accesses, fits in 1 MB RAM.
- Note from `README.md`: high-score save/load does not work in this HAGA conversion.

## 1 MB STE Improvement Suggestions
1. **Re-profile Live 3D Flight Gameplay with Relative Mouse Support**:
   - Add `mousemove_relative` (or mouse grab) to the test harness to click `TAKE OFF...` and measure the 3D terrain/polygon renderer's actual VBL budget.
2. **STE Blitter for 3D Polygon Clear / Span Fill & Cockpit Blits**:
   - ATF 2's filled-3D terrain and horizon/sky clears are prime targets for STE Blitter line/span fills (`$ff8a00–$ff8a3c`), while keeping HOG mode off (`$ff8a3c` bit 6 = 0) so Timer B (`$02010a`) raster splits remain jitter-free.
3. **Skip Security Code Prompt**:
   - Patching out the `SECURITY CODE = 201` prompt would streamline startup on real hardware/VHDs.
