# Austerlitz — 3D Battlefield Display Profile

## 1. Setup & Binary Overview
- **Source:** `originals/Austerlitz (1990)(MirrorSoft)[cr Medway Boys].st` (755,712 bytes, MD5 `5ae24c3598471b1349f1328689cad662`), untouched.
- **Executable:** `MEDWAY.PRG` (387,542 bytes, uncompressed TOS `$601a`: `TEXT = 380,310` bytes, `DATA = 0`, `BSS = 0`, `reloc = 7,204` bytes).
- **GEMDOS HD Compatibility:** Boots and runs cleanly directly from GEMDOS drive `C:` (`C:\MEDWAY.PRG`) on a 1 MB 8 MHz STE (TOS 1.62). It opens lowercase relative filenames (`zarea.dat`, `alitz.art`, `z138.map`, `zfrench.gen`, `zallies.gen`, `zLex.tab`, `parse.tab`).
- **Load Address:** `TEXT` loads at `0x012576` (ends `0x06f30c`).
- **Hardware Scan (`tools/hwscan.py`):** 0 direct hardware register accesses in `MEDWAY.PRG` (`--range 12576-6f30c`). All graphics go through TOS VDI (`trap #2`, `d0 = $73`).
- **Buffering:** Single-buffered — the 3D scene visibly draws far-to-near directly onto the active screen buffer without `$ff8201`/`$ff8203` page flipping.

## 2. Measured 3D Draw Duration (1 MB 8 MHz STE, 50 Hz)
- **Full 3D Battlefield Draw** (`before_redraw.png` → `after_redraw.png`, from `after_draw.sav` after answering the historical orders / auto-save prompts):
  - **~700–930 VBLs (~14–18 seconds)** to render the terrain, roads, rivers, woods, villages, all troop blocks, flags, and the `N-E-S` compass.
  - **Profiled 700-VBL window** (`work/prof/display_redraw.txt`): **107,386,270 cycles** (~153,409 cycles/VBL, ~96% CPU utilization).

## 3. Cycle Breakdown (700-VBL 3D Draw)

| Bucket / Function | RAM Addr | `MEDWAY.PRG` Offset | Cycles | % Total | Role / Notes |
|---|---|---|---:|---:|---|
| **TOS 1.62 ROM (VDI)** | `$e00000+` | — | 49,868,828 | **46.4%** | VDI `v_fillarea` / `v_pline` (`$e0ad60`–`$e0cf4e` polygon edge-fill & hline) |
| `lmul` (32×32 mul) | `0x040830` | `PRG+0x2e2ba` | 19,329,738 | **18.0%** | 32-bit software multiply (3× `mulu.w` + stack/reg shuffle) |
| `sub_013068` | `0x013068` | `PRG+0x00af2` | 9,537,688 | **8.9%** | 16×22 grid × 7×6 neighbor loop (`$64adc` stride `0x604`/`0x46`) |
| `ldiv` / `sdiv` (32-bit div) | `0x04079e` / `0x04076c` | `PRG+0x2e228` | 4,079,392 | **3.8%** | 32-bit software divide (including `/ 2` and `/ 5`!) |
| `sub_03593e` | `0x03593e` | `PRG+0x233c8` | 2,845,916 | **2.7%** | Perspective / interpolation loop (`lmul` + `sdiv` by 5) |
| `sub_02f0e6` | `0x02f0e6` | `PRG+0x1cb70` | 1,666,104 | **1.6%** | Grid bounds check (`2 <= x < 80`, `0 <= y < 129`) |
| `sub_02f326` | `0x02f326` | `PRG+0x1cdb0` | 1,584,400 | **1.5%** | Terrain/map cell lookup (`$43146`, calls `lmul` for `x * 6`) |
| `sub_036f2c` | `0x036f2c` | `PRG+0x249b6` | 1,561,904 | **1.5%** | Map cell nibble lookup (`$4517c`, calls `lmul` for `x * 0x30c` and `y * 6`) |
| `sub_02b6e8` | `0x02b6e8` | `PRG+0x19172` | 1,090,680 | **1.0%** | Y-axis flip (`screen_h - y - 1`) called per vertex before VDI |
| `sub_0290ba` | `0x0290ba` | `PRG+0x16b44` | 981,160 | **0.9%** | Projection/scaling helper (uses `lmul` + `sdiv` by 2) |
| `sub_03d318` / `0x03d1f0` | `0x03d318` / `0x03d1f0` | `PRG+0x2ada2` | 1,248,552 | **1.2%** | VDI quad (`v_fillarea`, 4 pts) & line (`v_pline`, 2 pts) wrappers |
| `sub_0297c4` | `0x0297c4` | `PRG+0x1724e` | 792,784 | **0.7%** | 3D projection / scale helper (`$43418`, `$43238`) |
| `sub_041298` | `0x041298` | `PRG+0x2ed22` | 320,416 | **0.3%** | VDI `trap #2` (`d0=$73`) binding |

*(Note: A separate 100-VBL sample of the turn/visibility pass showed `0x040830` `lmul` at **36.6%** and `0x0138f4` / `0x013aaa` / `0x013dd6` at **25.7%** combined — the exact same 32-bit `lmul` array-indexing bottleneck affects the simulation/AI too.)*

## 4. Root Causes & Optimization Opportunities

1. **Replace GEM VDI Polygon/Line Rendering (46.4% ROM + ~2.2% wrappers ≈ ~48.6% of draw)**
   - Every triangle, quad, and line goes through `sub_03d1f0` (`v_pline`), `sub_03d264` (3-pt `v_fillarea`), or `sub_03d318` (4-pt `v_fillarea`), plus per-vertex `sub_02b6e8` Y-flip and `vsf_color`/`vsl_color` calls via `trap #2`.
   - Replacing `v_fillarea` / `v_pline` (or patching `sub_03d1f0`/`sub_03d264`/`sub_03d318` directly) with a native 68000 ST 4-plane span rasterizer + Bresenham line drawer eliminates `trap #2` overhead, VDI parameter marshalling, and TOS's generic edge-list rasterizer — easily 5×–15× faster for the rasterization half of the frame.

2. **Eliminate Software 32-bit `lmul` (`18.0%`) & `ldiv`/`sdiv` (`3.8%`) Hotspots**
   - `MEDWAY.PRG` was compiled with 32-bit `int`s and zero strength-reduction:
     - `sub_02f326` (`1.5%`) calls `lmul` just to compute `x * 6` (`(x << 1) + (x << 2)`).
     - `sub_036f2c` (`1.5%`) calls `lmul` twice per lookup for `x * 0x30c + y * 6` (`0 <= x < 80`, `0 <= y < 129`, fits trivially in `mulu.w` or a 160-byte table!).
     - `sub_013068` / `sub_0138f4` (`8.9%`) call `lmul` repeatedly for `x * 0x604 + y * 0x46` (`0 <= x < 16`, `0 <= y < 22`).
     - `sub_0290ba` calls `sdiv` (`0x04076c`) just to divide by `2` (`asr.l #1, d0`)!
   - Even a fast `lmul` fast-path (checking if upper words are 0 → single `mulu.w`) plus inlining the hot table lookups (`sub_036f2c`, `sub_02f326`, `sub_0138f4`) would cut a massive chunk of the non-ROM CPU time.

3. **Inline Small Hot Helpers & Eliminate Stack-Frame Overhead**
   - `sub_02f0e6` (1.6%) and `sub_02b6e8` (1.0%) are 4-instruction functions called millions of times with full `link`/`unlk` stack frames.

4. **Usability / Responsiveness Opportunities (for later phases)**
   - **Double buffering** (`$ff8201`/`$ff8203`) once rendering is fast, so the player doesn't watch the terrain paint top-to-bottom.
   - **Instant/hotkey camera rotation** (e.g. Left/Right/compass clicks) without typing `LOOK ...` commands.
   - **Command shortcuts / clickable unit & order UI** layered over the text parser (`ZLEX.TAB` / `PARSE.TAB`).
