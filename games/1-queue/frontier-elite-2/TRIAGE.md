# Triage Report: Frontier: Elite II

## Header & Metadata
- **Title**: Frontier: Elite II
- **Slug**: `frontier-elite-2`
- **Loader**: Gamex (`START.TOS` + `FRONTIER.PCH` + `GXUT20.PRG` in `originals/FRONTIER`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS** (`README.md` notes "2MB required, 1MB reportedly works", and the Gamex build boots and enters live 3D gameplay cleanly on 1 MB STE)
- **Tested Scene**: Ross 154 System (`1. Ross 154 System [Recommended Start Position]`), landed on Merlin (`Landed Front View`, `12:00:07 1-Jan-3200`, domes + city + ringed gas giant in sky, holding `Right`)

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/frontier-elite-2 \
  --steps "wait:8,key:space,wait:22,key:1,wait:2,key:1,wait:2,key:1,wait:6" \
  --profile --vbls 200 --hold-key Right
```
1. `wait:8` — Boot TOS 1.62 / Gamex `START.TOS` to the Gamex splash.
2. `key:space,wait:22` — Dismiss Gamex splash and let the 3D Frontier intro run to the `Select Start Position:` menu.
3. `key:1,wait:6` — Select `1. Ross 154 System [Recommended Start Position]` (repeated `key:1` across `22..26s` handles minor emulation timing variance) and enter live 3D gameplay on Merlin.

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Double-buffered between `$0f0000` and `$0f8000` (observed `screen_base` alternating across runs; `triage_probe.py` reported `flips: 0` over the 200-VBL window).
- **Presented FPS & VBLs/frame**: ~1.4–2 FPS in the dense Merlin planetary scene (`$043e56` viewport clear executed **4 times** across `145.59` effective VBLs = `~36.4` VBLs/frame, `~1.37` FPS; `flips: 0` in `triage_probe.py`).
- **Total Cycles**: `23,331,576` cycles over `145.59` effective VBLs (`1.17%` in ROM `$e0xxxx`).
- **Idle / VBL-Wait Spin**: `0.0%` (`idle_loops: []` — CPU is 100% saturated by 3D geometry and rasterization).
- **Busy Cycles & Busy VBLs**: `23,331,576` busy cycles total (**`145.59` busy VBLs**, i.e., **~36.4 busy VBLs/frame** in this scene).
- **Active Interrupts / Hardware State**:
  - VBL (`$70`): `$051b0c` (active — updates palette `$ff8240` for sky/horizon, mouse/cursor, and timers)
  - Timer B (`$120`): `$051ad2` (active — split-screen HUD palette/raster switch)
  - HBL (`$68`): `$e007ec` (TOS), Timer C (`$114`): `$e04406` (TOS), IKBD (`$118`): `$e03ca0` (TOS), Timer A (`$134`): `$000000` (unused)
  - STE Hardware: Unused (`ste_linewidth_ff820f=$00`, `ste_hscroll_ff8265=$00`, `ste_dma_ctrl_ff8901=$00`, `blitter_ctrl_ff8a3c=$08`)

## Top CPU Hotspots (`$10000..$56800`)
| PC Range | % Total | Cycles (total) | Likely Role |
|---|---:|---:|---|
| `$049228..$0495ce` | 14.26% | 3,326,296 | 3D vertex/matrix transform (`muls.w d1,d0`, `movem.l`) |
| `$045a84..$045bfe` | 9.71% | 2,266,040 | Fixed-point division / projection scaling (`asr.l #1,d1/d2`, `cmp.l #$8000,d2`) |
| `$044d0a..$044fe6` | 9.71% | 2,265,268 | Polygon / primitive rasterizer dispatch (`jsr (a0,a2.w)`) |
| `$044a38..$044c4a` | 5.22% | 1,217,020 | Edge / span clipping & scanline setup (`ble.b`, `dbra`) |
| `$04d394..$04d82e` | 4.96% | 1,156,608 | 3D world/camera math (`divu.w d0,d2`, `muls.w`) |
| `$0452fa..$0453dc` | 4.82% | 1,125,064 | Coordinate shifting & buffer packing (`asl.l d7,d0/d1`, `movem.l`) |
| `$04075e..$04091e` | 3.87% | 903,984 | Span/pixel lookup & bitplane write |
| `$048276..$0482a8` | 2.81% | 656,584 | Depth / visibility comparison (`cmp.l (a0),d4`, `bhi.b`) |
| `$049cee..$049df2` | 1.80% | 420,504 | Matrix multiply / rotation (`muls.w d1/d2/d3`) |
| `$0457b0..$045960` | 1.74% | 404,812 | Primitive draw dispatch (`jsr (a0,a2.w)`) |

## Hardware & Compatibility Notes (`hwscan.py`)
- Scanned `$10000..$56800` (75,620 / 288,768 bytes): **0 critical issues**, 5 warnings (`2 MFP_IRQ`, `3 MFP_TIMER`):
  - `MFP_TIMER` / `MFP_IRQ` (`$fffffa0b/$0f/$1b/$21`) at `$051af2..$051b24` for the Timer B HUD split-screen raster.
- No Falcon YM mirrors (`$ff8804/06`), no illegal sync writes (`$ff820a=$fe`), no STE hardware dependencies.
- Runs in 1 MB RAM under Gamex (`START.TOS`) despite `README.md` noting "2MB required, 1MB reportedly works".

## 1 MB STE Improvement Suggestions
1. **STE Blitter for Screen Clear & Solid Polygon/Span Fills (`$043e56`, `$04075e`, `$03f14a`)**: Offload the `movem.l` viewport clear and solid/dithered horizontal polygon span fills to the STE Blitter.
2. **LOD / Detail Culling on Planetary Surfaces**: On 8 MHz 68000, the dense planetary scene (domes + city + gas giant) takes ~36 VBLs/frame, with 29%+ of CPU in 3D transforms/projection (`$049228`, `$045a84`, `$04d394`). Adding an aggressive distance/sub-pixel LOD cull for dome struts and distant buildings would cut both transform and rasterizer load.
3. **Skip Redraw When Stationary**: When landed with `Actual: 0.0 kmh-1` and no camera/object motion, skip full 3D redraws until input or animation occurs (only updating HUD/clock).
4. **STE DMA Audio**: Optionally route engine/ambient audio to STE 8-bit DMA (`$ff8901`) with zero CPU cost.
