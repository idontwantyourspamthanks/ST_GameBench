# Zool — Triage Report

## Header & Metadata
- **Title**: Zool
- **Slug**: `zool`
- **Loader Type**: PP's HAGA (`RUNME.TOS` + `HAGA` in `originals/ZOOL/`)
- **1 MB STE (TOS 1.62) Boot Status**: `FAIL` — boots through the HAGA splash, Gremlin/title screens, and `ZOOL PRESS FIRE TO START`, then hangs on a black screen when starting World 1 on 1 MB STE.
- **2 MB STE (TOS 1.62) Boot Status**: `PASS` — boots cleanly into live World 1 gameplay (`--memsize 2048`).
- **Tested Scene**: World 1 (Candy World) live gameplay (`SC 000150`, `T 440`, `LI 05`), profiled for 200 VBLs on 2 MB 8 MHz STE while holding `Right`.

## Boot & Navigation Recipe
```
--memsize 2048 --steps "wait:6,key:space,wait:14,key:space,wait:8,hold:Control_R:0.4,wait:10,hold:Control_R:0.4,wait:8"
```
- `wait:6, key:space`: dismiss PP's HAGA splash (`PRESS SPACEBAR`).
- `wait:14, key:space`: advance past title/intro.
- `wait:8, hold:Control_R:0.4`: select start / pass `ZOOL PRESS FIRE TO START` (short `key:Control_R` taps can be missed by the 50 Hz poller; 0.4 s hold is reliable).
- `wait:10, hold:Control_R:0.4, wait:8`: start World 1.

## VBL Budget & Frame Timing (2 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Single-buffered / fixed screen base (`$06a200` observed; `flips: 0` during 200 VBLs).
- **Presented FPS & VBLs/Frame**: `flips: 0` (no `$ff8201`/`$ff8203` page flips detected; STE hardware scrolling `$ff820f = $04`, `$ff8265 = $0f` is active).
- **Effective VBLs Profiled**: `145.38` VBLs (`23,298,428` total cycles).
- **Idle / VBL-Wait Spin**: `0.0%` auto-detected, though `$005ac0` (`tst.b $8590.l; beq.b $5ac0`) and `$005dea` (`tst.b $8590.l; beq.b $5dea`) appear inside the top two hotspots as synchronization polls.
- **Busy Cycles / Busy VBLs**: `23,298,428` cycles (`145.38` busy VBLs across 145.38 effective VBLs).
- **Active Interrupts & Hardware State**:
  - HBL `$68`: `$001238`
  - VBL `$70`: `$001158`
  - Timer C `$114`: `$e04406` (TOS)
  - IKBD `$118`: `$001046`
  - Timer B `$120`: `$001742` (rasters / split-screen HUD, `$fa1b` / `$fa21` reprogrammed)
  - Timer A `$134`: `$000000` (inactive)
  - STE Hardware: `ste_linewidth_ff820f = $04`, `ste_hscroll_ff8265 = $0f` (STE hardware fine scrolling active!), `blitter_ctrl_ff8a3c = $0b` (Blitter active!), `ste_dma_ctrl_ff8901 = $00` (DMA audio inactive).

## Top CPU Hotspots
| PC Range | % Total Cycles | Cycles / VBL | Likely Role |
|---|---:|---:|---|
| `$005ab6–$005c0e` | 36.53% | 58,545 | Main frame loop + `$8590` sync wait (`tst.b $8590.l; beq.b $5ac0`) and state/scroll copy (`$2aa/$2b0` -> `$2be/$2c4`) |
| `$005d7e–$005e1c` | 29.98% | 48,043 | Secondary sync/render wait (`tst.b $8590.l; beq.b $5dea`) and lookup table updates (`$31a -> $316`) |
| `$0097e2–$00994e` | 9.94% | 15,922 | Blitter sprite/tile submission (`move.b #$c0,$3c(a4)` triggering `$ff8a3c` Blitter) |
| `$008cd2–$008dba` | 3.92% | 6,283 | Blitter draw setup (`mulu.w $8e12.l,d7`, `move.l $8f26.l,$32(a2)`, `move.b #$c0,$3c(a2)`) |
| `$008e00–$008eb0` | 3.87% | 6,206 | Blitter draw pass 2 (`move.l $8f26.l,$24(a2)`, `move.b #$c0,$3c(a2)`) |
| `$0016e6–$00176e` | 1.49% | 2,393 | Timer B `$120` raster ISR (`move.b $8209.w,d0` scanline wait + `bclr.b #$0,$fa0f.w`) |
| `$01d6fa–$01d7e4` | 1.37% | 2,190 | Math/sound/entity helper (`mulu.w`/`divu.w`/`lsr.w`) |
| `$0012a4–$001328` | 1.34% | 2,145 | Timer B chain setup (`move.l (a0)+,$120.w`, `move.b #$8,$fa1b.w`) |
| `$015cc4–$015d82` | 1.19% | 1,906 | Collision/tile lookup (`divu.w #$40,d0`, `jsr $160ea.l`) |
| `$01d8c4–$01d9d4` | 1.12% | 1,795 | Audio/music driver (`$01da00` writes `$8800/$8802` YM2149) |

## Hardware & Compatibility Notes (`hwscan.py`)
- **Summary**: `0 crit`, `23 warn` across `$1100–$1eb00` (61% code coverage).
  - `MFP_IRQ` (6 warnings, first `$11d4`): sets/clears `$fa09/$fa0d/$fa11/$fa15/$fa0f`.
  - `MFP_TIMER` (11 warnings, first `$11c0`): reprograms Timer D (`$fa1d/$fa25`) and Timer B (`$fa1b/$fa21`).
  - `SYNC_MODE` (3 warnings, first `$117c`): writes/tests `$ff820a` bit 1 (50 Hz PAL).
  - `VECTOR` (3 warnings, first `$11cc`): replaces Timer D `$110.w` and Timer B `$120.w`.
- **1 MB RAM Tightness**: Fails to enter World 1 on 1 MB STE (black screen hang after `PRESS FIRE`), while 2 MB STE (`--memsize 2048`) runs cleanly. HAGA's resident TOS/loader overhead + `ZOOL`'s level/sprite buffers exceed 1 MB free RAM.

## 1 MB STE Improvement Suggestions
1. **Fix 1 MB RAM Boot (Top Priority)**: Audit HAGA's `RUNME.TOS` memory reservation and `ZOOL`'s `Malloc` / BSS footprint; eliminate duplicate/scratch buffers or stream World assets on demand (or use a lightweight GEMDOS launcher instead of HAGA's resident snapshot) so World 1 fits comfortably in 1 MB STE.
2. **Tag `$8590` Spin Loops & Verify Frame Pacing**: `$005ac0` and `$005dea` (`tst.b $8590.l; beq.b`) account for ~66.5% of cycles (mostly VBL/raster sync busy-waiting). Using `stop #$2300` or profiling outside the spin shows actual CPU work is only ~24% of a VBL (~38k cycles/VBL, mostly Blitter + YM music), so 50 Hz is already comfortably achieved on 8 MHz STE.
3. **STE Hardware Already Leveraged**: `zool` already uses STE Blitter (`$ff8a3c`) and STE hardware fine scrolling (`$ff820f`/`$ff8265`), which keeps rendering cost low (~17.7% total CPU).
