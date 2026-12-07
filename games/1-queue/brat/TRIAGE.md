# Brat — 1 MB STE Triage Report

## Header & Metadata
- **Title**: Brat
- **Slug**: `brat`
- **Loader**: PP's HAGA conversion (`RUNME.TOS` + `HAGA`, `FILES/BR1`, `FILES/BR2`, `FILES/BRATS1D.FIC`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS** (boots cleanly past HAGA screen, Image Works / Foursfield's intro, BRAT credits, and name-entry prompt to the main options menu on 1 MB STE).
- **Tested Scene**: Main options menu (`Choose an option BoneIdle`: `Enter new name`, `Toytown Demo`, `Whisper a Secret`, `Music & Fx`, `Play Brat!`). **Note on live gameplay**: The options menu is strictly mouse-driven (cursor starts over `Music & Fx`), and `tools/triage_probe.py`'s `click:X:Y` uses absolute `xdotool mousemove --window` rather than relative mouse packets, so the Atari IKBD cursor could not be moved down to `Play Brat!` within `triage_probe.py`. Profiling and `hwscan.py` were captured at the main options menu.

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/brat \
  --steps "wait:8,key:space,wait:25,key:Control_R,wait:5,key:Control_R,wait:5,key:Control_R,wait:5,key:Control_R,wait:45,key:Control_R,wait:4,key:a,key:Return,wait:5" \
  --profile --vbls 200
```
- `wait:8,key:space`: Dismisses PP HAGA green info screen.
- `wait:25,key:Control_R...` (x4) + `wait:45,key:Control_R`: Advances through Image Works / Foursfield's logos and BRAT credits to `Wot's your first name ? :`.
- `key:a,key:Return,wait:5`: Enters player name and opens the main options menu.
- **To reach live gameplay manually / with relative mouse**: Move mouse cursor down onto `Play Brat!` and left-click.

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
*(Measured at main options menu; live isometric gameplay not yet profiled.)*
- **Buffering Mode**: Static/menu screen at `$056600` (`flips: 0` over 200 VBLs).
- **Presented FPS & VBLs/Frame**: Not applicable on static menu (`flips: 0`).
- **Total Cycles/VBL**: `23,273,228` total cycles over `145.23` effective VBLs (`160,251` cycles/VBL).
- **Idle / VBL-Wait Spin**: `triage_probe.py` flagged `$00875e..$008774` (`32.01%`, screen buffer `move.l` copy) as a tight loop, while the true VBL-wait spin loop is `$0008fa: cmp.w $159a.l,d0 / beq.b $8fa` inside `$0008ca..$000932` (**39.52%** of total cycles = `9,196,596` cycles).
- **Active Interrupts & Hardware State**:
  - HBL `$68`: `$e007ec` (TOS default)
  - VBL `$70`: `$0008ca` (custom VBL handler + VBL-wait loop)
  - IKBD `$118`: `$001642` (custom IKBD mouse/keyboard handler)
  - Timer C `$114`: `$e04406` (TOS), Timer B `$120`: `$000000` (configured dynamically in `$000916–$000922`), Timer A `$134`: `$000000` (sample player `$004310` present in binary)
  - STE Hardware: `screen_base=$056600`, `sync_ff820a=$fe` (50 Hz), `res_ff8260=$00` (ST Low), `ste_linewidth_ff820f=$00`, `ste_hscroll_ff8265=$00`, `ste_dma_ctrl_ff8901=$00`, `blitter_ctrl_ff8a3c=$08` (unused).

## Top CPU Hotspots (Menu Scene)
| PC Range | % Total Cycles | Cycles/VBL | Likely Role (from `triage.json`) |
|---|---:|---:|---|
| `$0008ca–$000932` | 39.52% | 63,326 | VBL-wait spin (`cmp.w $159a.l,d0 / beq.b $8fa`) + Timer B setup |
| `$00875e–$008774` | 32.01% | 51,302 | Full-screen `move.l (a1)+,(a0)+` buffer copy (`dbra d7,$876e`) |
| `$001a02–$001ac6` | 12.47% | 19,984 | Masked byte/word sprite/font draw (`and.b d1,$2(a2)`, `or.b d1,$2(a2)`) |
| `$00e9aa–$00e9fa` | 3.72% | 5,963 | 4-plane `ror.l d5,d0..d3` sprite/tile shift |
| `$00eec2–$00efa8` | 1.81% | 2,896 | `movem.l (a5),d0-d5` / `movem.l d0-d5,(a0)` strip copy (`lea $a0(a5),a5`) |
| `$01a3ba–$01a3f4` | 1.57% | 2,517 | `movem.l (a0)+,d0-d5` / `movem.l d0-d5,(a1)` strip copy |
| `$001642–$00167a` | 0.83% | 1,335 | IKBD `$118` ISR |

## Hardware & Compatibility Notes (`hwscan.py`)
- `hwscan` over `$800–$1b400` (109,568 bytes, 61% code): **1 critical**, **41 warnings**:
  - `$004330` (`crit`, `YM_MIRROR`): `movep.l d0, $0(a0)` (`YM_SELECT+YM_DATA+YM_MIRROR`, `a0=$ffff8800`) inside Timer A sample player (`$4310`) — bus error on Falcon.
  - `MFP_IRQ` (21 warnings), `MFP_TIMER` (9 warnings: Timer A `$fa19/$fa1f` + Timer B `$fa1b/$fa21`), `VECTOR` (8 warnings: `$70`, `$118`, `$120`, `$134`), `DMA_ADDRESS` (3 warnings: `$ff8609–$ff860d`).
- Runs cleanly in 1 MB RAM.

## 1 MB STE Improvement Suggestions
1. **Offload Screen Buffer Copies (`$00875e`, `$00eec2`, `$01a3ba`) & `ror.l` Shifts (`$00e9aa`) to STE Blitter**:
   - The `move.l`/`movem.l` screen copy routines (`35.39%` combined on menu) and `ror.l` shifting (`3.72%`) are direct STE Blitter (`$ff8a00–$ff8a3c`) targets.
2. **Replace Timer A `movep.l` Sample Player (`$004310`, `$004330`) with STE DMA Audio**:
   - Eliminates the Falcon `YM_MIRROR` bus error and frees Timer A CPU overhead during voice/SFX playback.
3. **Re-profile Live Isometric Gameplay with Relative Mouse Support**:
   - Use `mousemove_relative` in the harness to click `Play Brat!` and measure the isometric playfield's VBL budget.
