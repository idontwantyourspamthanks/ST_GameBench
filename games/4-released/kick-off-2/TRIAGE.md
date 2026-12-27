# Triage Report: Kick Off 2 + World Cup 90 (`kick-off-2`)

## Header & Metadata
- **Title**: Kick Off 2 + World Cup 90
- **Slug**: `kick-off-2`
- **Loader**: PP's HAGA conversion (`RUNME.TOS` + `HAGA`, target `KICKOFF2`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS**
- **Tested Scene**: Live gameplay — 1-player Practice match on pitch (`PRACTICE` mode, radar + players + ball active), profiled with `--hold-key Right`.

## Boot & Navigation Recipe
```
wait:6,key:space,wait:28,hold:Control_R:0.4,wait:6,key:F1,wait:6,hold:Control_R:0.4,wait:4,hold:Control_R:0.4,wait:6,key:F1,wait:4,hold:Down:1.2,hold:Control_R:0.4,wait:6
```
- `wait:6,key:space`: dismisses PP HAGA hardware-detect splash.
- `wait:28`: loads title screen and waits for title music/intro readiness.
- `key:F1`: opens main menu (`PRACTICE` highlighted).
- `hold:Control_R:0.4` (x2): selects `PRACTICE` -> `ONE PLAYER` -> Team A tactics screen.
- `hold:Down:1.2,hold:Control_R:0.4`: moves cursor down to `DONE` and starts the match on the pitch.

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Single-buffered at `screen_base = $078000` (`$ff8201/$ff8203` did not flip during the 200-VBL sample; `flips = 0`).
- **Presented FPS & VBLs/frame**: `0.0` hardware page-flips/sec (`flips: 0`, `vbls_per_frame: null` — renders directly to `$078000` or uses raster/VBL-synced dirty-rect updates).
- **Total Cycles & Busy VBLs**:
  - Profiled window: `23,389,588` cycles (`145.95` effective VBLs; `0.0%` ROM).
  - **Idle / VBL-wait spin**: `39.10%` (`9,146,244` cycles, `62,666` cycles/VBL) at `$01b4a4`–`$01b4c0` (`tst.w -$131a(a4) / beq.b $1b4b2`).
  - **Busy VBLs**: `88.88` busy VBLs across the `145.95`-VBL sample (**60.9% CPU utilization**; ~0.61 VBLs/VBL, meaning it comfortably hits 50 Hz game logic/render within a single VBL with ~39% headroom!).
- **Active Interrupts & Hardware State**:
  - VBL (`$70`): `$0d018e` (HAGA/game VBL wrapper)
  - HBL (`$68`): `$0d0178`
  - Timer B (`$120`): `$018e36` (active raster/palette split: `move.w $27186.l, $ff8240.l`, `fffa1b`/`fffa21`)
  - Timer A (`$134`): `$0185b2` (active audio/SFX timer)
  - Timer C (`$114`): `$0d3c30`, IKBD (`$118`): `$0d34c6`
  - STE Hardware: **Blitter control `$ff8a3c = $87` (active/probed!)**, `ste_linewidth_ff820f = $00`, `ste_hscroll_ff8265 = $00`, `ste_dma_ctrl_ff8901 = $00`.
  - Sync/Mode: `sync_ff820a = $fe` (50 Hz), `res_ff8260 = $00` (ST Low).

## Top CPU Hotspots (`$16300`–`$dbd00`)
| PC Range | % Cycles | Cycles/VBL | Likely Role (from instructions) |
|---|---:|---:|---|
| `$01b4a4`–`$01b4c0` | 39.10% | 62,666 | VBL-wait spin loop (`tst.w -$131a(a4) / beq.b $1b4b2`) |
| `$01c1d0`–`$01c40a` | 13.09% | 20,978 | Pitch/stripe/tile & overlay draw (`or.w d3,(a0)`, `dbra`) |
| `$01a426`–`$01a824` | 10.80% | 17,306 | Shifted sprite plotter (`mulu.w #$a0,d1`, `divu.w #$10,d0`, `ror.l d0,d2`) |
| `$01a83e`–`$01aaaa` | 5.95% | 9,538 | Sprite/dirty-rect list traversal & restore (`tst.l (a3)`) |
| `$01a2fc`–`$01a3ba` | 2.91% | 4,669 | Raster/scroll or Timer B coordinate calc (`sub.b $fffa21.l,d7`, `mulu.w d7,d4`) |
| `$0177f8`–`$017838` | 2.84% | 4,558 | Distance/vector math (`muls.w d0,d0`, `muls.w d1,d1`) |
| `$01f8c6`–`$01fa1c` | 2.43% | 3,887 | Player/AI entity update loop (`dbra d7,$1f918`) |
| `$017400`–`$017578` | 2.39% | 3,837 | Ball/player physics & collision |
| `$019010`–`$019092` | 2.18% | 3,493 | AI/target selection (`jsr $177f8`) |
| `$01fbb4`–`$01fbf6` | 1.63% | 2,605 | Radar/pitch dot plotter (`mulu.w #$a0,d1`, `divu.w #$10,d0`) |

## Hardware & Compatibility Notes (`hwscan.py`)
- `hwscan` scanned `$16300`–`$dbd00` (11% code coverage): **7 critical findings** (all in the `$d0000`–`$d8fff` HAGA/loader/hardware-probe region, guarded by temporary `$8.w` bus-error handlers):
  - `BLITTER` (1 crit): `$0d0922: tst.w $8a00.w` (guarded Blitter probe). Note `$ff8a3c = $87` during gameplay, indicating Blitter is enabled/used.
  - `RTC_MEGA` (6 crit): `$0d1974`–`$0d199e` (`$fffffc20` Mega ST/STE RTC probe, guarded by `$8.w` bus-error handler).
  - `DMA_DATA`/`DMA_MODE` (3 warn): `$0d0db4`–`$0d1048` (HAGA/loader DMA routines).
  - `MFP_TIMER` (8 warn), `MFP_IRQ` (8 warn), `VECTOR` (13 warn): standard Timer A/B/C/IKBD/VBL/HBL/Trap handlers.
- Runs cleanly in 1 MB ST RAM with 39% idle CPU headroom.

## 1 MB STE Improvement Suggestions
1. **Already 50 Hz-capable**: With `39.10%` VBL-wait idle time (`0.61` busy VBLs per 50 Hz VBL), *Kick Off 2* already runs within a single 50 Hz frame on 1 MB 8 MHz STE.
2. **Double-buffering (`$ff8201/$ff8203`)**: Currently single-buffered at `$078000`; adding a 32 KB back buffer (if free RAM permits) would eliminate any partial-frame sprite flicker during heavy box/goalmouth action.
3. **Replace `divu.w #$10,d0` + `mulu.w #$a0,d1` in `$01a426` & `$01fbb4` (12.43% combined)**: Replacing `divu.w #16` (140 cycles) with `lsr.w #4,d0` / `and.w #15,d0` and `mulu.w #160` with a 200-entry `y * 160` lookup table cuts sprite/radar address math overhead dramatically.
4. **STE Hardware Horizontal/Vertical Scroll**: Could reduce `$01c1d0` pitch-redraw cost (`13.09%`) if scrolling is redrawn per-frame, though current 39% headroom means CPU is not the bottleneck.
