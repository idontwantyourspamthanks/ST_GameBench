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

## 4. Clean Binary Extraction & Turn 1+ Stability Resolution

Testing Turn 1+ AI simulation (`sub_0128e6` → `jsr $1ff12.l`) on the original Medway Boys `.st` image (`MEDWAY.PRG`) hit an `Illegal Instruction` (`PC = 0x0001ff18`) due to a 9,676-byte corrupted code hole (`PRG+0x0d740..0x0fd0c`, `RAM 0x1fcb6..0x22282`) where 374 TOS relocation entries were overwritten with 1-bpp bitmap data.

This was resolved using the Automation Menu 245 release (`originals/Automation Menu Disk 245 (1990)(Automation).st`):

1. **Depacked Clean Executable (`work/files/AUSTER.PRG`):**
   - Extracted `AUSTLTZ.PRG` (87,862 bytes, `LSD!` / Automation Packer v2.3) and dumped the depacked 387,540-byte `$601a` executable right before relocation (`MD5 c29fd6413b667b4d971ef9417e180ca7`, `TEXT = 0x5cd96`, `relocs = 7101`).
   - Named `AUSTER.PRG` (6.3, matching `MEDWAY.PRG` length) because filenames > 6.3 (`AUSTLITZ.PRG`, `AUSTLTZ.PRG`) overflow TOS 1.62 Desktop's `--auto` buffer (`PC=$e1fc9c`).
2. **Byte-for-Byte Cross-Check vs `MEDWAY.PRG`:**
   - All **8,129** differing `TEXT` bytes are 100% confined inside the corrupted `PRG+0x0d740..0x0fd0c` hole (`0` diffs outside).
   - All 7,101 relocations and all 9 data files (`ALITZ.ART`, `PARSE.TAB`, `Z138.MAP`, `ZALLIES.GEN`, `ZALLIES.ORD`, `ZAREA.DAT`, `ZFRENCH.GEN`, `ZFRENCH.ORD`, `ZLEX.TAB`) are MD5-identical.
   - `0x1ff12`, `0x20822`, `0x212b4`, and `0x2177e` now contain intact `link.w a6` (`4e56`) prologues.
3. **Turn 1+ Cold-Boot Verification (`build/AUSTER.PRG`):**
   - **1 MB STE (TOS 1.62):** `has_blitter=0xff`, `cache_ptr=0x00070500`, `70 / 212 / 282 VBLs`, `1.017%` pixel diff vs `after_redraw.png`, **0 crashes** through `+11s` Turn 1+ (`v3_clean_ste.png`, `v3_clean_turn1.png`).
   - **1 MB plain ST (TOS 1.04):** `has_blitter=0x00`, `cache_ptr=0x00070600`, `70 / 212 / 282 VBLs`, **0 crashes** through `+8s` Turn 1+ (`v3_clean_st.png`).
   - **4 MB STE (TOS 1.62):** `has_blitter=0xff`, `cache_ptr=0x00070500`, `70 / 212 / 282 VBLs`, **0 crashes** through `+8s` Turn 1+ (`v3_clean_4mb.png`).
