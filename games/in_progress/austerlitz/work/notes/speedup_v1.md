# Austerlitz — Speedup v1 (Native 4-Plane Rasterizer & Fast 32-bit Math)

## 1. Implementation
- **Assembly payload:** [`patches/austerlitz_fast.s`](../../patches/austerlitz_fast.s) (2,920 bytes, 68000 position-independent, assembled with `vasmm68k_mot -m68000 -spaces -Fbin`).
- **Patch tool:** [`tools/austerlitz_patch.py`](../../tools/austerlitz_patch.py) (`verify` / `build [--no-raster]`). Appends payload to `TEXT` at `0x5cd96`, updates `$601a` header and relocation table, and verifies all 13 original byte sequences before patching.
- **Patched routines:**
  - **Part A (Math & Grid Helpers):** `fast_lmul` (`mulu.w` fast-path for 16-bit operands), `fast_ldiv` (`divu.w` fast-path), `fast_2f326` (shift/add `x*6`), `fast_36f2c` (`mulu.w #$30c` + `y*6`), `fast_2f0e6` (inlined bounds check), `fast_2b6e8` (inlined Y-flip).
  - **Part B (Native ST-Low 4-Plane Rasterizer):** Hooks `vswr_mode`, `vsl_type`, `vsf_interior` to track VDI state; replaces `sub_03d6da` (plot), `sub_03d1f0` (Bresenham line + horizontal span fast-path), `sub_03d264` (triangle), and `sub_03d318` (quad) with direct 4-plane ST-Low screen RAM rendering (`Logbase()` / `Getrez()` via XBIOS `trap #14`, falling back to VDI when non-replace mode or patterned/dotted). Uses a zero-division Bresenham edge walker and pre-expanded 4-plane fill words (`move.l d4,(a0)+; move.l d5,(a0)+`).

## 2. Before vs After Benchmark (1 MB 8 MHz STE, TOS 1.62, 50 Hz)

| Metric | Unpatched | Patched v1 | Improvement |
|---|---:|---:|---|
| **3D Battlefield Draw Time** | ~700–930 VBLs (~14–18.6s) | **< 541 VBLs (< 10.8s; ~480–520 VBLs)** | **~1.5×–1.7× faster** |
| **Profiled Window Cycles** | 107,386,270 (700 VBLs) | **67,229,252 (450 VBLs)** | — |
| **TOS ROM (`$e00000+`) Cycles** | 49,868,828 (46.4%) | **12,033,828 (17.9%)** | **4.14× fewer ROM cycles** |

### Patched 450-VBL Profile Breakdown (`work/prof/patched_redraw.txt`)
- `Payload (0x6f30c+)`: **28,116,820 (41.8%)** — `fast_lmul`, `fast_ldiv`, `poly_fill`, `draw_hspan`, `fast_line`.
- `ROM ($e00000+)`: **12,033,828 (17.9%)** — text/font rendering & fallback VDI calls.
- `sub_013068` (`PRG+0x00af2`): **8,420,360 (12.5%)** — 16×22 grid × 7×6 neighbor loop.
- `sub_03593e` (`PRG+0x233c8`): **2,846,892 (4.2%)** — perspective/interpolation loop.
- `sub_0290ba` (`PRG+0x16b44`): **980,948 (1.5%)** — projection helper.
- `0x040830` (`lmul` trampoline): **862,324 (1.3%)**.

## 3. Visual & Machine Gates
- **`verify` gate:** All 13 patch sites match `work/files/MEDWAY.PRG` (`md5=9b516e736602214b818d32b84e300cbe`).
- **Visual comparison (`after_redraw.png` vs `patched_v2_d4s.png` over 640×400 picture box):** **98.77% identical pixels** (1.23% difference, mostly minor 1px edge/border rounding). Rivers, roads, villages, troops, flags, and `N-E-S` compass render cleanly with zero gaps.
- **1 MB STE cold boot:** Passed (`patched_title.png`, `patched_v2_d4s.png`).
- **4 MB STE cold boot:** Passed (`patched_4mb.png`, VBL 1010).

## 4. Next Bottlenecks (for Core Game & Usability Phase)
1. **The remaining ~450–500 VBLs (~9–10s)** are no longer VDI rasterization — they are **per-turn visibility/grid computation (`sub_013068` + `fast_lmul`)** and **3D projection/clipping (`sub_03593e`, `sub_0290ba`, `sub_0297c4`)**.
2. **Core game & usability:** Now that rendering is much snappier, we can examine the turn loop, text-command parser (`ZLEX.TAB`/`PARSE.TAB`), camera rotation (`LOOK` shortcuts), and messenger/order UX.
