# Triage Report: Driller

## Header & Metadata
- **Title**: Driller (Freescape)
- **Slug**: `driller`
- **Loader**: Gamex (`START.TOS` + `DRILL.PCH` + `GXUT20.PRG` in `originals/DRILLER`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS** (`README.md` notes "2MB recommended (1MB reportedly works)", and the Gamex build boots and enters live 3D gameplay on 1 MB STE)
- **Tested Scene**: Live 3D cockpit in Amethyst sector (`X 4640 Y 5920 Z 0096`, `GAS BUILD UP AMETHYST`, timer `01:29:59`). Profiled both the active 3D viewport render/startup-transition window (`steps/155`) and the idle/key-poll state (`steps/181`).

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/driller \
  --steps "wait:8,key:space,wait:8,key:space,wait:12" \
  --profile --vbls 200 --hold-key Right
```
1. `wait:8` — Boot TOS 1.62 / Gamex `START.TOS` to the Gamex hardware-detect splash.
2. `key:space,wait:8` — Dismiss Gamex splash and load the Driller title picture.
3. `key:space,wait:12` — Dismiss title picture, enter cockpit, and complete the `STARTUP SEQUENCE ACTIVE` countdown into live 3D gameplay.
*(Note: in-game turning/movement uses `Q`/`W` and `O`/`K` rather than cursor keys; Freescape only re-renders the 3D viewport when the camera moves or an object animates.)*

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Single-buffered at `$078000` (`flips: 0` on `$ff8201/$ff8203`). The 3D viewport is drawn into an offscreen buffer and blitted to screen RAM via `move.l (a1)+,(a0)+` (`$0100ea..$010184`).
- **Presented FPS & VBLs/frame**: On-demand Freescape rendering (`flips: 0`). During the active 3D render window (`144.42` effective VBLs), `15,023,000` busy cycles were spent outside the 1-second (`$32` VBL) timer wait, i.e., **~93.7 busy VBLs** across the transition/render burst; when stationary (`--hold-key w` without triggering turn), the engine sits **92.39% idle** polling the input/state table (`$012fee..$01302c`, only `11.07` busy VBLs over `145.48` VBLs, mostly Timer A sample playback + VBL/HUD).
- **Total Cycles**: `23,144,612` cycles over `144.42` effective VBLs (active window).
- **Idle / Wait Spin**:
  - Active window: `32.68%` (`7,562,284` cycles / `47.19` VBLs) in `$01970a..$019710` (`tst.w $1452e.l` / `bpl.w $1970a` 50-VBL delay) + `2.42%` (`559,032` cycles) in Timer A `$0126d6..$012716` (`movep.w` YM sample output).
  - Stationary/idle window: `92.39%` idle (`49.06%` at `$012fee..$01300e` + `40.31%` at `$013026..$01302c` + `3.03%` at `$015cae..$015ce6`).
- **Active Interrupts / Hardware State**:
  - VBL (`$70`): `$011af2` (active)
  - Timer B (`$120`): `$012ae4` / `$012b44` (active — split-screen HUD palette/raster switch)
  - Timer A (`$134`): `$0126d6` (active — YM2149 `movep.w` digitized sound effects)
  - IKBD (`$118`): `$012f40` (custom keyboard/mouse handler)
  - HBL (`$68`): `$e007ec` (TOS), Timer C (`$114`): `$e04406` (TOS)
  - STE Hardware: Unused (`ste_linewidth_ff820f=$00`, `ste_hscroll_ff8265=$00`, `ste_dma_ctrl_ff8901=$00`, `blitter_ctrl_ff8a3c=$08`)

## Top CPU Hotspots (Active 3D Render Window, `$ff00..$1cb00`)
| PC Range | % Total | Cycles (total) | Likely Role |
|---|---:|---:|---|
| `$019702..$019762` | 32.68% | 7,562,580 | 50-VBL (`$32`) delay spin (`tst.w $1452e.l` / `bpl.w $1970a`) |
| `$00ff48..$0100c6` | 11.58% | 2,680,276 | Polygon/edge rasterizer dispatch (`jsr (a2)`) |
| `$0100ea..$010184` | 10.52% | 2,433,660 | Offscreen 3D viewport -> `$078000` screen copy (`move.l (a1)+,(a0)+`) |
| `$0170a8..$0172da` | 5.81% | 1,345,192 | 3D vertex/matrix transform (`muls.w (a2)+,d1`, `asr.l #$6,d0`) |
| `$011a26..$011a60` | 4.53% | 1,047,900 | Bitplane masked write (`and.w d0,$2(a6)` / `or.w d0,$4/$6(a6)`) |
| `$01194a..$01195c` | 4.44% | 1,026,700 | Bitplane clear/mask (`and.w d0,$2/$4/$6(a6)`) |
| `$01746c..$01760c` | 3.59% | 832,040 | 3D object/polygon list traversal (`jsr $17322.l`, `dbra d4`) |
| `$01039e..$010504` | 3.10% | 718,576 | HUD / 2D bitplane text & icon blit (`or.b d1,$3/$5/$7(a3)`) |
| `$017322..$0173ae` | 2.77% | 642,200 | Face/visibility/clipping test |
| `$0126d6..$012716` | 2.42% | 559,032 | Timer A YM2149 `movep.w` sample playback (`bclr.b #$5,$fffa0f.l`) |

## Hardware & Compatibility Notes (`hwscan.py`)
- Scanned `$ff00..$1cb00` (31,320 / 52,224 bytes): **0 critical issues**, 18 warnings (`8 MFP_IRQ`, `8 MFP_TIMER`, `2 VECTOR`):
  - `MFP_TIMER` / `MFP_IRQ` (`$fffa07/$0f/$13/$19/$1b/$21`) for Timer A YM sample playback and Timer B split-screen HUD raster (`$120` vector writes at `$012b10`, `$012b6a`).
  - `MFP_ISRB` (`$fffa11` `bclr.b #6`) in IKBD handler (`$012fca`, `$012fdc`).
- No Falcon YM mirrors (`$ff8804/06`), no illegal sync writes (`$ff820a=$fe`), no STE-specific hardware dependencies.
- Runs in 1 MB RAM under Gamex (`START.TOS`).

## 1 MB STE Improvement Suggestions
1. **STE Blitter for Viewport Copy & Span Fills (`$0100ea`, `$011a26`, `$01194a`)**: Offloading the CPU `move.l (a1)+,(a0)+` viewport copy (10.52%) and bitplane `and.w`/`or.w` polygon span fills (8.97% combined) to the STE Blitter would cut rasterizer/blit overhead substantially and boost turn/move frame rate.
2. **STE DMA Audio for SFX (`$0126d6`)**: Replace the Timer A CPU `movep.w` YM2149 sample interrupt (2.42% constant overhead during SFX + interrupt jitter) with STE 8-bit DMA audio (`$ff8901`) for cleaner sound and zero CPU interrupt cost.
3. **True Double-Buffering (`$ff8201/$ff8203`)**: Instead of copying the rendered viewport to `$078000` every frame, flip `$ff8201/$ff8203` between two 32 KB cockpit buffers (fits in 1 MB RAM) and use Timer B on both buffers, eliminating the `move.l` viewport copy completely.
4. **Control Modernization**: Add optional cursor-key / direct mouse-look bindings alongside the original `Q`/`W`/`O`/`K` Freescape layout.
