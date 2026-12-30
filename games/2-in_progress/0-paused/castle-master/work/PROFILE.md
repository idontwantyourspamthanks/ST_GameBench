# Castle Master (M3) — Performance Profile (Orig vs Round 1)

Target machine: **1 MB 8 MHz Atari STE, TOS 1.62, RGB 50 Hz PAL** (`160,256` cycles/VBL).
Base image: unpacked `Castle Master (1990)(Domark)(M3).st` (`I.PRG` + depacked `J.PRG`/`M.PRG`).
Frame hook: `TEXT+$034a8` (sky/ground fill, called once per 3D frame from `TEXT+$29d04`).

## Before vs After Frame Rate (`WILDERNESS`, ~393–398 VBL windows)

| Scenario | Clock | Orig FPS (VBL/f) | Round 1 FPS (VBL/f) | Speedup |
|---|---:|---:|---:|---:|
| `static_8` (idle) | 8 MHz | 1.78 fps (28.07) | **3.52 fps (14.21)** | **+97.5% (1.98×)** |
| `right_8` (rotate) | 8 MHz | 3.31 fps (15.12) | **6.66 fps (7.51)** | **+101.3% (2.01×)** |
| `down_8` (walk back) | 8 MHz | 1.53 fps (32.75) | **3.64 fps (13.72)** | **+138.6% (2.39×)** |
| `right_16` (rotate) | 16 MHz | 9.01 fps (5.55) | **13.44 fps (3.72)** | **+49.2% (1.49×)** |
| `down_16` (walk back) | 16 MHz | 4.07 fps (12.28) | **8.42 fps (5.94)** | **+106.9% (2.07×)** |

**Coupling verdict: 100% FRAME-RATE-COUPLED (now decoupled by `OPT_PACE`).** Original `down_8` moved `(-722, +874)` (~94 units/f) and `down_16` moved `(-1900, +2300)` (~93 units/f). Faster FPS scaled walking/turning speed proportionally; `OPT_PACE` (`fast_world_pace` + `pace_walk` + `pace_turn`) now lets fast machines render **unthrottled up to monitor refresh (50/60 Hz)** while scaling walk distance, turning (`5°` steps), and `$2f022` object animations to a consistent **10.0 Hz nominal rate** (`cm_tick_vbls = 5` at 50 Hz PAL, `6` at 60 Hz).

## Decoupled Render FPS vs World-Tick Rates (`OPT_PACE`, `WILDERNESS`)

| Machine | Action | Render FPS (VBL/f) | Real-World Speed | Step / Frame | Notes |
|---|---|---:|---:|---:|---|
| STE 8 MHz (50 Hz, `tv=5`) | Walk (`Down`) | **3.80 fps** (13.17) | `339.9 u/s` | `89.5 u/f` | Unthrottled |
| STE 16 MHz (50 Hz, `tv=5`) | Walk (`Down`) | **7.94 fps** (6.30) | **`591.8 u/s`** | `74.6 u/f` | Matches TT within 1.1% |
| TT 32 MHz (60 Hz, `tv=6`) | Walk (`Down`) | **34.21 fps** (1.75) | **`598.3 u/s`** | **`17.5 u/f`** | Smooth sub-stepped motion |
| STE 8 MHz (50 Hz, `tv=5`) | Turn (`Right`) | **6.78 fps** (7.37) | `84.7 deg/s` | `10°` / `5°` mix | `step_hist={2:23, 1:15}` |
| STE 16 MHz (50 Hz, `tv=5`) | Turn (`Right`) | **11.05 fps** (4.53) | **`94.4 deg/s`** | mostly `5°` | `step_hist={1:58, 2:5}` |
| TT 32 MHz (60 Hz, `tv=6`) | Turn (`Right`) | **27.56+ fps** (2.18) | **`110.0 deg/s`** | **pure `5°`** | `step_hist={1:66}` |

*(Turn rates measured via zero-alias Hatari memory-change trace on `TEXT+$26bbc` over 180-VBL windows; walk rates measured over 200-VBL windows via `TEXT+$034a8` frame hook.)*

## Baseline CPU Cycle Profile (1 MB 8 MHz STE, ~220 VBLs = ~35.3M cycles)

| Routine / Subsystem | `M.PRG` `TEXT` Range | `static_8` | `right_8` | `down_8` |
|---|---|---:|---:|---:|
| Polygon overlap / Z-sort | `$29b00–$29cff` | 21.94% | 4.33% | 31.33% |
| Polygon scan-conv + span fill | `$00300–$005ff` | 21.98% | 7.01% | 13.09% |
| VBL software cursor save/draw | `$01900–$01aff` | 11.35% | 12.48% | 11.64% |
| HUD spirit-level bubble | `$01300–$015ff` | 8.69% | 8.82% | 8.82% |
| Horizon panorama strip blit | `$04d00–$04eff` | 4.69% | 11.08% | 4.51% |
| Sky/ground background fill | `$03400–$035ff` | 4.46% | 10.58% | 4.10% |
| Object-ID linear search | `$2d500–$2d6ff` | 2.51% | 9.82% | 3.80% |
| Offscreen→screen viewport copy | `$00600–$006ff` | — | 6.04% | 2.34% |
| 3D matrix multiply | `$2a600–$2a6ff` | 2.55% | 4.73% | 2.56% |
| Timer A SFX player | `$029fe–$02a91` | 0.00% | 0.00% | 0.00% |

## Round 1 CPU Cycle Profile (1 MB 8 MHz STE, ~220 VBLs = ~35.3M cycles)

| Routine / Subsystem | `static_8` | `right_8` | `down_8` | Round 1 Change |
|---|---:|---:|---:|---|
| `orig_spirit` (`$01300–$015ff`) | **0.00%** | **0.00%** | **0.00%** | Eliminated via dirty-skip (`$01384`) |
| `orig_objlut` (`$2d500–$2d6ff`) | **0.00%** | **0.00%** | **0.00%** | Replaced by O(1) 256-entry lookup (`$2d638`) |
| `orig_cursor` (`$01900–$01aff`) | **2.23%** | **2.95%** | **2.36%** | Down 4–5× (spirit skip + horizon border skip) |
| `fast_poly` (`$63d48`) | 30.26% | 15.23% | 16.78% | 16.16 `swap`, XOR edge mask, 18-chunk unroll |
| `fast_zsort` (`$63c32`) | 10.95% | 4.16% | 17.50% | Short-circuiting 3-axis test + `movem.l` swap |
| `fast_horizon` (`$640cc`) | 9.71% | 14.17% | 10.44% | Zero-chunk skip, `d0==0` path, solid write |
| `fast_copy` (`$644e2`) | 4.90% | 8.80% | 5.47% | Non-HOG STE Blitter / 3-store `movem.l` |
| `fast_sky` (`$63fc6`) | 3.95% | 6.79% | 4.25% | `movem.l` 112-byte middle fill |
| `orig_matmul` (`$2a600–$2a6ff`) | 5.07% | 6.71% | 5.63% | Still uses `divs.w #$40` (Round 2 target) |
| `orig_28f00` / `2ca00` / `2ce00` / `2c300` | 2.1–4.0% | 1.1–5.3% | 3.1–5.3% | 3D transform / clip / cull (Round 2 target) |

## Next-Round Opportunities (Round 2 Candidates)
1. **Static-frame skip**: Skip redundant full 3D redraws when camera/objects are stationary (drops `static_8` CPU to near zero, instant 50 Hz input response).
2. **Pre-shifted horizon panorama** (`fast_horizon` is 10–14%): Or STE Blitter with `FXSR`/skew.
3. **3D matrix multiply** (`orig_matmul` is 5–7%): Replace `divs.w #$40` with exact signed `asr.w #6` rounding check.
4. **Hardware double-buffering / STE Blitter sky+poly clear**: Remove `fast_copy` (5–9%) on 1 MB+ machines if compatible with border/cursor drawing.
5. ~~**Falcon 030 palette fix**~~ (**Implemented**): `VsetMode`/`VsetScreen` ST-Low init on RGB & VGA, skip raw `move.b #0,$ff8260`, and mask `lsr.l #1` 3D palette writes with `and.l #$07770777,d1` to eliminate Falcon nibble bleed.
6. ~~**Optional VBL-rate pacing**~~ (**Implemented**): `fast_world_pace` (`OPT_PACE`) decouples 16/32 MHz world ticks cleanly to `8.33 Hz` (50 Hz) / `8.57 Hz` (60 Hz) while leaving 8 MHz STE unthrottled.
