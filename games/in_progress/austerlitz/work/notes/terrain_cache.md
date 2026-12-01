# Austerlitz — Speedup v3: Offscreen Terrain Cache & STE Blitter

## 1. Architecture

`MEDWAY.PRG` draws the 3D battlefield inside `sub_036a42(vx, vy, dir)` far-to-near, cell-by-cell (`sub_036788` → `sub_0361cc`), mixing static terrain (sky/ground clear, hills, rivers, roads, woods, villages) with dynamic troop blocks, flags, and the `N-E-S` compass.

Speedup v3 splits `sub_036a42` into two passes backed by a 32,000-byte offscreen terrain cache (`patches/austerlitz_fast.s`, `tools/austerlitz_patch.py`):

1. **BSS Cache Allocation (`32,256` bytes in `$601a` `blen`):**
   - `MEDWAY.PRG`'s `crt0` (`$012672`–`$0126ce`) calls `Mshrink` keeping all free RAM minus 4 KB, so `GEMDOS Malloc(32000)` returns `0`.
   - Expanding `$601a` `blen` by `32256` bytes places `terrain_cache_bss` right after the 4,584-byte payload (0 extra bytes on disk) and 256-byte aligns `terrain_cache_ptr` (`0x00070500` on TOS 1.62, `0x00070600` on TOS 1.04) for `XBIOS Setscreen`.
2. **Cache Key (`(vx, vy, dir, mode)`):**
   - `hook_36a42` checks `cache_valid` and compares `(vx, vy, dir)` plus display mode (`$64984`).
3. **Pass 1 — Terrain-Only into Cache (`render_phase = 1`, on Cache MISS):**
   - Copies `real_scr_base` → `terrain_cache_ptr` (`copy_screen_to_cache`) to preserve the viewport border and HUD.
   - Calls `XBIOS Setscreen(terrain_cache_ptr, -1, -1)` so TOS VDI calls (e.g. `sub_029854` villages) render into the offscreen cache alongside our native 4-plane rasterizer (`scr_base = terrain_cache_ptr`).
   - `hook_362ae` skips unit drawing (`sub_034702` / `sub_027a60` / `sub_03593e`) and `hook_36c3c` skips the compass (`sub_03d520`).
   - Restores `XBIOS Setscreen(real_scr_base, -1, -1)` and reloads `d2/d3/d4/d5` (`sub_036a42` clobbers `d2/d3`).
4. **Blit Terrain Cache → Screen (`blit_terrain_to_screen`):**
   - Probes `XBIOS Blitmode(-1)` once in `ensure_cache_init`.
   - **STE / Mega Blitter (`has_blitter = 0xff`):** Copies 32,000 bytes (`80 × 200` words, `HOP=2`, `OP=3`) via `Supexec(blitter_copy_32k)` in **non-HOG shared mode** (`$80` + `tas $ffff8a3c.w`), keeping IKBD/MFP interrupts responsive.
   - **Plain ST Fallback (`has_blitter = 0x00`):** 40-byte/iter `movem.l` CPU block copy (`800 × 40 = 32,000` bytes).
5. **Pass 2 — Units + Compass (`render_phase = 2`, on Cache MISS & Cache HIT):**
   - `hook_36b80` skips the sky/ground clear (`sub_03d2e6` / `sub_036a10`).
   - `hook_36788` skips empty map cells (`byte3 == $ff` and `sub_03758a == 0`).
   - `hook_361cc` skips terrain primitives (`sub_037758`..`sub_03882a`) and jumps straight to the unit block (`0x0362ae`).
   - `hook_36c3c` draws the `N-E-S` compass (`sub_03d520`).

## 2. Benchmark Progression (8 MHz, 50 Hz)

| Version | 3D Battlefield Draw (VBLs) | Time (50 Hz) | Notes |
|---|---:|---:|---|
| **Stock (Unpatched)** | ~700–930 VBLs | ~14.0–18.6 s | 46.4% TOS VDI ROM, 18.0% `lmul`, 8.9% `sub_013068` |
| **Speedup v1** | ~480–520 VBLs | ~9.6–10.4 s | Native 4-plane rasterizer + fast math |
| **Speedup v2** | ~330–350 VBLs | ~6.6–7.0 s | In-place math + `sub_013068` fast-path + incremental rasterizer |
| **Speedup v3 — Cache MISS (1 MB STE)** | **283 VBLs** | **5.66 s** | Pass 1 terrain (`71 VBLs`) + Pass 2 blit & units (`212 VBLs`); faster than v2 because Pass 2 skips empty cells |
| **Speedup v3 — Cache HIT path (Pass 2)** | **212 VBLs** | **4.24 s** | Skips Pass 1 completely; blits 32 KB terrain (`~1 VBL`) + draws units & compass |

## 3. Verification Gates

All builds verified with `python3 games/in_progress/austerlitz/tools/austerlitz_patch.py verify` (`all 22 sites match`, `payload = 4584 bytes`, `build/MEDWAY.PRG = 392,140 bytes`).

| Machine Gate | `has_blitter` | `cache_valid` | `cache_ptr` | Pass 1 / Pass 2 / Total | Pixel Diff vs `after_redraw.png` | Screenshot |
|---|---|---|---|---|---|---|
| **1 MB STE (TOS 1.62)** | `0xff` (Blitter) | `1` | `0x00070500` | `71 / 212 / 283 VBLs` | **1.017%** (98.98% identical) | `work/shots/v3_ste_1mb.png` |
| **1 MB ST (TOS 1.04)** | `0x00` (`movem.l`) | `1` | `0x00070600` | `70 / 212 / 282 VBLs` | **1.370%** *(ignoring 3-bit/4-bit DAC rounding)* | `work/shots/v3_st.png` |
| **4 MB STE (TOS 1.62)** | `0xff` (Blitter) | `1` | `0x00070500` | `71 / 212 / 283 VBLs` | **1.028%** (98.97% identical) | `work/shots/v3_4mb.png` |

## 4. Important Finding: Corrupted Code Hole in Original Medway Boys `.st` Dump

During testing of the post-draw AI turn (`sub_0128e6` at `0x012922`), both patched and unpatched `MEDWAY.PRG` hit an `Illegal Instruction` (`PC = 0x0001ff18`, TOS `Pterm(-1)` at `$e00cea`) when Turn 1 completes in AI-vs-AI mode:

- `sub_0128e6` calls `jsr $1ff12.l`, `jsr $20822.l`, `jsr $212b4.l`, `jsr $2177e.l`.
- In the untouched `work/files/MEDWAY.PRG` (extracted from `originals/Austerlitz (1990)(MirrorSoft)[cr Medway Boys].st`), the 9,676-byte range `PRG+0x0d740..0x0fd0c` (`RAM 0x1fcb6..0x22282`) contains **374 TOS relocation entries** (proving it was originally compiled 68000 code) whose bytes are overwritten by 1-bpp bitmap data (`0108 0000 9c04 0fff 387f c407...`).
- Before moving on to core gameplay / usability patches, we should source a clean original `.st`/`.stx` dump of Austerlitz so Turn 1+ logic is intact.
