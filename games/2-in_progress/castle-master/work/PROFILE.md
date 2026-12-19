# Castle Master (M3) — Baseline Profile

Target machine: **1 MB 8 MHz Atari STE, TOS 1.62, RGB 50 Hz PAL** (`160,256` cycles/VBL).
Base image: unpacked `Castle Master (1990)(Domark)(M3).st` (`I.PRG` + depacked `J.PRG`/`M.PRG` in `build/game/`).
Snapshot: `work/snap_wilderness_1m.sav` (`WILDERNESS`, facing the castle exterior; `text_base = $012886`, `phys = $076400`, `offscr = $05cbce`).
Frame hook: `TEXT+$034a8` (sky/ground fill, called once per 3D frame from `TEXT+$29d04`).

## Baseline Frame Rate & 8 vs 16 MHz Coupling Check

Measured over ~393 VBL windows (`7.86 s` PAL) via `tools/profile_baseline.py`:

| Scenario | Clock | Frames | VBLs | FPS | VBL/frame | Yaw (`+$26bbc`) | Pos Δ (`+$26b80`, `+$26b84`) | Notes |
|---|---:|---:|---:|---:|---:|---|---|---|
| `static_8` | 8 MHz | 14 | 393 | **1.78 fps** | 28.07 | 0 → 0 (Δ0) | — | Redraws continuously even when idle! |
| `right_8` | 8 MHz | 26 | 393 | **3.31 fps** | 15.12 | 70 → 16 (Δ+18) | — | ~0.69 yaw steps/frame (72 steps = 360°) |
| `right_16` | 16 MHz | 71 | 394 | **9.01 fps** | 5.55 | *(line wrap)* | — | **2.72× faster FPS** |
| `down_8` | 8 MHz | 12 | 393 | **1.53 fps** | 32.75 | 28 → 28 (Δ0) | (-722, +874) | -60.2 / +72.8 units per frame |
| `down_16` | 16 MHz | 32 | 393 | **4.07 fps** | 12.28 | 28 → 28 (Δ0) | (-1900, +2300) | -59.4 / +71.9 units/frame (**2.66× faster!**) |

**Coupling verdict: 100% FRAME-RATE-COUPLED.** Movement per frame is constant (`~93–94` total units/frame on both 8 MHz and 16 MHz), so doubling CPU clock speeds up both FPS (`2.66×`) and walking/turning speed identically. Speedups should either account for this or pair with an optional VBL-rate cap/pacing hook so gameplay stays controllable on fast hardware.

## CPU Cycle Profile (1 MB 8 MHz STE, ~220 VBLs = ~35.3M cycles)

| Routine / Subsystem | `M.PRG` `TEXT` Range | `static_8` | `right_8` | `down_8` | Key Finding |
|---|---|---:|---:|---:|---|
| Polygon overlap / Z-sort | `$29b00–$29cff` | **21.94%** | 4.33% | **31.33%** | Bubble sort with verbose 3-axis bit-flag inner loop (`$29b4c–$29cd2`) |
| Polygon scan-conv + span fill | `$00300–$005ff` | **21.98%** | 7.01% | **13.09%** | 8.8 fixed-pt, per-scanline `jsr $04f0`, per-scanline `ror.w` dither shift |
| VBL software cursor save/draw | `$01900–$01aff` | **11.35%** | **12.48%** | **11.64%** | Called 21× across engine; no dirty-skip when mouse/screen unchanged |
| HUD spirit-level bubble | `$01300–$015ff` | **8.69%** | **8.82%** | **8.82%** | Redraws 40×10 bubble + removes/redraws cursor every VBL even when unchanged! |
| Horizon panorama strip blit | `$04d00–$04eff` | 4.69% | **11.08%** | 4.51% | 22×32 words shifted with 4×`swap`/`lsl.l`/`swap` per word |
| Sky/ground background fill | `$03400–$035ff` | 4.46% | **10.58%** | 4.10% | 120×128 B fill with `move.b` edges + `move.l (a1),(a0)+` loop |
| Object-ID linear search | `$2d500–$2d6ff` | 2.51% | **9.82%** | 3.80% | Linear walk over variable-stride `$26c2c` list matching `$e(a0) == $27078` |
| Offscreen→screen viewport copy | `$00600–$006ff` | — | **6.04%** | 2.34% | 120×128 B `movem.l` copy (`$005dc`) from `$01a8+$1400` to `$01a0+$1400` |
| 3D matrix multiply | `$2a600–$2a6ff` | 2.55% | 4.73% | 2.56% | 3×3 matrix multiply with `divs.w #$40` instead of `asr.l #6` |
| Timer A SFX player | `$029fe–$02a91` | 0.00% | 0.00% | 0.00% | Inactive in idle/backstep `WILDERNESS` (note self-mod loop ptr at `$2a62`) |

> Note: Earlier holding `Up` for 393 VBLs walked off the grass straight into the castle moat/death sequence, which switched to the 4-channel YM sample-tracker music player (`TEXT+$0c300–$0c4ff`, 80.05% CPU + `$26400` 18.47% wait loop).

## Top Candidate Speedups for Round 1
1. **HUD spirit-level dirty-skip (`$0138a`)**: Check if `$26c60` (bubble position) changed; skip the entire 40×10 redraw + cursor hide/show (~**8.8% saved across ALL scenes**!).
2. **VBL cursor dirty-skip (`$01874`/`$01a96`)**: Skip restore/redraw when mouse coords, cursor shape, and screen buffer haven't changed (huge share of the **11.3–12.5%** cursor cost).
3. **Polygon overlap / Z-sort (`$29b1c`)**: Clean register-cached rewrite + fast AABB early-out (cuts the **21.9–31.3%** sort spike in castle-facing views!).
4. **Polygon scan-conv + span filler (`$0031e`/`$004f0`)**: Port 3DKIT's inlined 16.16 `swap`, precomputed odd/even dither longs, 1-pass XOR edge mask, and unrolled middle fill (**13.1–22.0%** target).
5. **Sky/ground fill (`$034a8`)**: Fast `movem.l`/unrolled fill (or STE Blitter) (**4.1–10.6%** target).
6. **Horizon panorama strip blit (`$04d20`)**: Fast shift / unrolled plane writes (or STE Blitter `FXSR`/skew) (**4.5–11.1%** target).
7. **Object-ID O(1) lookup (`$2d638`)**: Direct hash/table built when `$26c2c`/`$26c2a` updates (**2.5–9.8%** target).
8. **Offscreen→screen viewport copy (`$005dc`)**: STE Blitter or unrolled `movem.l` (**2.3–6.0%** target).
9. **3D matrix divide (`$2a68a`)**: Check signed rounding (`divs.w #$40` vs `asr.w #6`) for safe cycle win.
10. **Falcon compatibility fix (`$0c496`)**: Replace `movep.l d0,$0(a0)` (`YM_MIRROR` crit) with two `movep.w` stores.
