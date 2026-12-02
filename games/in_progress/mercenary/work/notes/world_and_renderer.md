# Mercenary: World Data & 3D Renderer Analysis

## 1. Surface Benchmark (1 MB 8 MHz STE, TOS 1.62)

Captured from `work/snapshots/targ_landed.sav` (landed on Targ at `LOC 08-08`, sky/ground horizon + wireframe craft/road visible):
- **Buffering**: **Double-buffered** between `$68000` and `$78000` via `$48b40..$48b50` (`$62341` toggling `$06`/`$07` written to `$ff8201`), followed by VBL wait (`$48b56..$48b62`: `cmp.w $468.l,d0 / beq.b`). (Only the space/intro mode is single-buffered at `$78000`.)
- **Idle Surface FPS**: **25.0 FPS** (`100` flips in `200` VBLs = `2.0` VBLs/frame).
- **200-VBL Surface CPU Profile (`27,390,884` total cycles)**:
  - `$048b5c..$048b62`: **12.18%** (`3,335,884` cyc) — VBL-wait spin (`$468.l`).
  - `$060c28..$060d36` (`E2`): Line drawer (`bset.b d1,(a1)` / `bclr.b d1,(a1)` pixel-by-pixel Bresenham).
  - `$043e22..$043e30` (`E1`): 3D object vertex rotation (`muls.w` with `$6106e` trig table).

## 2. 3D Rendering Pipeline & Palette (`E1` + `E2`)

- **Bitplane & Palette Architecture**:
  - VBL (`$432f8`) copies `$623f2/$623f6` to `$ff8250/$ff8254` (palette indices **8–11**), and Timer B (`$42f76`) switches them to `$62440/$62444` at the Benson dashboard split (`$0777` white, `$0357` sky blue, `$0040` green ground, `$0000` black).
  - The 3D viewport uses **2 active bitplanes** (4 colours: sky, ground, black, white), leaving bitplane 2/3 fixed so palette indices 8–11 are addressed (`bset`/`bclr` in `E2` `$60c28..$60d4e`).
  - **16-colour flat-shaded upgrade path**: By updating all 16 palette registers (`$ff8240..$ff825e`) in VBL/Timer B (preserving indices 8–11 or 0–3 for HUD/text), the full 4-bitplane 16-colour ST palette is available in the 3D viewport without affecting the Benson dashboard.
- **Key `E1` / `E2` Entry Points**:
  - `$48b40..$48b7c`: Surface frame flip (`$ff8201`), VBL wait (`$468.l`), and screen buffer pointer `$62340.l`.
  - `$44338..$443c8`: Sector grid traversal reading `$58200` (`E3+$0000`).
  - `$44742..$448cc`: Building/structure decoder reading `$58600` (`E3+$0400`) and `$58800` (`E3+$0600+`), unpacking vertices into `$6140e`/`$6150e`/`$6160e`/`$6170e` and edges into `$6180f`/`$6190f`.
  - `$43c78..$43f5c`: 3D object renderer reading `$5e000` (`E3+$5e00`) and `$5f000`, rotating vertices via `$6106e` trig table and converting to Paul Woakes's `$50000`/`$56000` log/exp format.
  - `$46da6`: Line/edge projection & clipping.
  - `$43f0e..$43f5a`: 3D object edge drawer (reads projected `$61c0e`/`$61d0e` + `$61e0e` clip flags, calls `$4745e`). **Hooked in Milestone 2A** (`jmp $80038.l` -> `hook_obj_draw`).
  - `$4741e..$4745c`: Structure/building edge drawer (`a0 = $623a2.l` down to `0` by `-4`, reads vertex indices `$180e(a0)`/`$190e(a0)` + `$60000`, calls `$4745e`). Target hook for Milestone 2B.
  - `$60c24..$60d50` (`E2`): 8-octant Bresenham line drawers (`bset.b`/`bclr.b`).
- **Available RAM on 1 MB STE**: Game uses `$40000..$80000` (256 KB); `$80000..$100000` (512 KB) is completely free for the flat-shaded renderer, STE Blitter span tables, polygon definitions, and extra buffers.

## 3. World & Geometry Format (`E3` / `S3` at `$58200..$60000`)

Decoded and verified via `tools/dump_world.py`:

- **Sector Grid (`$58200..$585ff`)**: 16×16 grid (256 × 4-byte records).
  - `E3` (Targ): 191/256 non-empty cells, referencing 52 structure IDs.
  - `S3` (Second City): 194/256 non-empty cells, referencing 53 structure IDs.
- **Structure Table (`$58600..$587ff` -> `$58800..$5c9ff`)**: 256 × 16-bit offsets relative to `$58200`.
  - Header: `byte0 = (n_verts - 1) << 2`, `byte1 = (n_edges - 1) << 2`, `byte2 = color/type`, `byte3 = n_spec << 2` (if `byte3 != 0`, 3 extra bytes follow), then `n_edges × 2`-byte `(v0, v1)` pairs, then `n_verts × 3`-byte `(x, y, z)` records.
  - `E3`: **98 unique structures** (2,782 verts, 3,790 edges; 4 with `n_spec > 0`).
  - `S3`: **96 unique structures** (2,738 verts, 3,726 edges; 4 with `n_spec > 0`).
- **3D Object Table (`$5e000..$5efff`)**: 64 × 16-bit offsets relative to `$5e000` pointing to **55 unique meshes** (identical count in `E3` and `S3`; 11 entries show non-contiguous jumps in the simple `n_verts+1` parser that need further inspection when polygonizing).

## 4. Phase 3 Feasibility & Architecture Notes

1. **Procedural Structure Polygonization**: Most of the ~98 structures in `E3`/`S3` are axis-aligned buildings, walls, and roads whose edges form closed vertical walls and horizontal roofs. These can be polygonized procedurally in Python at build time (with directional shading per face normal).
2. **Offline Mesh Polygon Table**: The 55 unique 3D object meshes in `$5e000` can be converted to convex/planar polygon lists in an offline Python table (with a manual/auto colour assignment).
3. **STE Blitter Span Filler & Painter's Sort**: Replace `E2`'s CPU `bset`/`bclr` line drawer with a 4-bitplane STE Blitter horizontal span filler in `$80000+` (keeping a wireframe/flat toggle), fed by a far-to-near painter's sort over visible structures and objects.
