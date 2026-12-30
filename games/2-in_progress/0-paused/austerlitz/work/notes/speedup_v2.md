# Austerlitz — Speedup v2 (In-Place Math, `sub_013068` Fast-Path, & Incremental Rasterizer)

## 1. Changes Implemented
- **Direct symbol-resolved hooks (`tools/austerlitz_patch.py`):** Parses `vasmm68k_mot -L` symbol table directly so every `jmp` hook targets the exact routine (zero `bra.w` jump table).
- **In-place 16-bit fast-paths (zero trampoline overhead):**
  - `lmul` (`0x2E2BA`, 24B): inline `mulu.w` fast-path for 16-bit unsigned operands, falling back to `fast_lmul_slow`.
  - `sdiv` (`0x2E1F6`, 44B): inline `divs.w` fast-path for signed 16-bit operands, falling back to `fast_sdiv_slow`.
  - `ldiv` (`0x2E228`, 34B): inline `divu.w` fast-path for unsigned 16-bit operands, falling back to `fast_ldiv_slow`.
  - `sub_02f0e6` (`0x1CB70`, 42B): inline `2 <= x < 80 && 0 <= y < 129` bounds check without `link`/`unlk`.
- **Fast `sub_013068` 7×6 neighbor loop (`fast_13068_enter` / `fast_13068_next`):**
  - Precomputes `area_ptr` once per cell (`mulu.w #$604` / `#$46`) and walks the 7×6 neighbor window in registers (`d2-d5/a2-a4`), skipping out-of-bounds, `$43146 <= 0`, and empty (`byte3 == $ff`) cells before ever touching C stack locals.
- **Turbocharged Native 4-Plane Rasterizer (`patches/austerlitz_fast.s`):**
  - `fast_line`: unclipped incremental Bresenham (`ror.w #1, d1` + `adda.w ±160, a0`, `bit_tbl` lookup, zero `mulu.w` or stack ops in inner loop).
  - `poly_fill`: unclipped edge walker with precomputed `xmin[y]`/`xmax[y]` pointers, plus precomputed `scr_base + ymin*160` row pointer and preloaded `d4`/`d5` plane words in `.emit_loop`, and `left_mask_tbl`/`right_mask_tbl` in `draw_hspan_row`.

## 2. Benchmark Progression (1 MB 8 MHz STE, TOS 1.62, 50 Hz)

| Metric | Stock (Unpatched) | Speedup v1 | Speedup v2 | Total Speedup |
|---|---:|---:|---:|---:|
| **3D Battlefield Draw** | ~700–930 VBLs (~14–18.6s) | ~480–520 VBLs (~9.6–10.4s) | **~330–350 VBLs (~6.6–7.0s)** | **~2.2×–2.6× faster** |
| **Profiled Window Cycles** | 107,386,270 (700 VBLs) | 67,229,252 (450 VBLs) | **51,431,476 (350 VBLs)** | — |
| **TOS ROM (`$e00000+`)** | 49,868,828 (46.4%) | 12,033,828 (17.9%) | **11,599,592 (22.6%)** | **4.3× fewer ROM cycles** |
| **Payload (`0x6f30c+`)** | — | 28,116,820 (41.8%) | **9,257,864 (18.0%)** | **3.0× fewer payload cycles vs v1** |
| **`sub_013068` (`0x013068`)** | 9,537,688 (8.9%) | 8,420,360 (12.5%) | **< 400,000 (< 0.8%)** | **> 20× faster** |

### Speedup v2 350-VBL Profile (`work/prof/patched_v2_redraw.txt`)
- `ROM ($e00000+)`: **11,599,592 (22.6%)** — VDI text (`v_gtext`) & fallback VDI calls.
- `Payload (0x6f30c+)`: **9,257,864 (18.0%)** — native rasterizer & math slow-paths.
- `0x040830` (`lmul` in-place): **5,114,104 (9.9%)** — actual `mulu.w` executions across 3D projection.
- `0x04076c` (`sdiv` in-place): **3,643,216 (7.1%)** — actual `divs.w` executions across 3D projection.
- `sub_03593e` (`PRG+0x233c8`): **2,373,820 (4.6%)** — perspective/interpolation loop.
- `sub_0138f4` (`PRG+0x0137e`): **1,759,744 (3.4%)** — grid delta lookup.

## 3. Verification Gates
- **`verify` gate:** Passed (`all 16 sites match`, `md5=9b516e736602214b818d32b84e300cbe`).
- **Visual fidelity (`after_redraw.png` vs `v2_25.png`):** **98.49% identical pixels** (1.51% difference) across the 640×400 viewport; `v2_after_350.png` shows the complete battlefield with `N-E-S` compass.
- **1 MB STE cold boot:** Passed (`v2_after_350.png`).
- **4 MB STE cold boot:** Passed (`v2_4mb.png`, VBL 1008).

## 4. Remaining Profile Ceiling
Notice how flat the remaining profile is:
- **22.6%** is TOS ROM (mostly VDI text/UI & fallback draws),
- **18.0%** is our native 4-plane rasterizer & helpers,
- **17.0%** is inline `mulu.w` / `divs.w` calls in C 3D math,
- **42.4%** is spread across dozens of 0.5%–4.6% C 3D geometry/projection/game-logic functions (`sub_03593e`, `sub_0138f4`, `sub_013aaa`, `sub_01a398`, `sub_0290ba`, etc.).

Further display gains from here would come from **algorithmic/UX changes** (e.g., caching/skipping unchanged terrain, or double-buffering / partial redraws) rather than micro-optimizing single functions — which fits right into looking at the core game and usability!
