# Castle Master — Triage Report

## Header & Metadata
- **Title**: Castle Master
- **Slug**: `castle-master`
- **Loader**: Floppy (`.st`) — chosen image: `originals/Castle Master (1990)(Domark)[cr Replicants].st` (launched via `A:\I.PRG`)
  - *Image selection notes*: `originals/Castle Master (1990)(Domark)(M3).st` (single-sided original) stalled at `"Please wait..."` on track 48 (`48:48:06:0`) on 1 MB STE TOS 1.62; `originals/Castle Master (1990)(Domark)(M3)[cr Empire].st` is non-FAT; `originals/Castle Master II - The Crypt (1990)(New Dimensions).st` is the sequel.
- **1 MB STE (TOS 1.62) Boot Status**: **PASS**
- **Tested Scene**: Live 3D Freescape gameplay (`WILDERNESS` exterior outside the castle) with `Right` held to continuously rotate the camera.

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/castle-master \
  --mode floppy \
  --target "originals/Castle Master (1990)(Domark)[cr Replicants].st" \
  --autorun "A:\\I.PRG" \
  --steps "wait:10,key:e,wait:8,key:space,wait:8,key:space,wait:8,key:1,wait:12,key:space,wait:45,key:space,wait:3" \
  --profile --vbls 200 --hold-key Right
```
1. `wait:10` -> Language select (`E - English`, `F - Francais`, `D - Deutsch`)
2. `key:e,wait:8` -> Replicants cracktro (`PRESS SPACE TO START`)
3. `key:space,wait:8,key:space,wait:8` -> Character select (`1 Prince`, `2 Princess`)
4. `key:1,wait:12,key:space,wait:45` -> Loads castle 3D data (`45s` floppy load) to `"PRESS ANY KEY"` HUD
5. `key:space,wait:3` -> Live 3D gameplay (`WILDERNESS`)

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Single-buffered (`$ff8201/$ff8203` flips = `0`, `screen_base = $076400`). The engine renders into an offscreen buffer and CPU-copies the 3D viewport to screen RAM (`$015d2e–$015e50`).
- **Presented FPS & VBLs/frame**: N/A via `$ff8201/$ff8203` (`0` hardware page flips in 200 VBLs).
- **Total Cycles (200 VBLs)**: `23,275,388` (`145.24` effective VBLs)
- **Idle / VBL-Wait Spin**: `0.0%` (no VBL-wait spin loop detected; 100% CPU-bound Freescape 3D pipeline)
- **Busy Cycles / Busy VBLs**: `23,275,388` cycles total (`145.24` busy VBLs across the 200-VBL window)
- **Active Interrupts & Hardware State**:
  - HBL (`$68`): `$e007ec` (TOS)
  - VBL (`$70`): `$0138a8` (game)
  - Timer C (`$114`): `$e04406` (TOS)
  - IKBD (`$118`): `$038be8` (game)
  - Timer B (`$120`): `$015b44` (game — split-screen HUD raster/palette)
  - Timer A (`$134`): `$015284` (game — SFX timer)
  - Sync / Res: `$ff820a = $02` (50 Hz PAL), `$ff8260 = $00` (ST Low)
  - STE Hardware: Blitter `$ff8a3c = $08` (unused), HScroll `$ff8265 = $00` (unused), Linewidth `$ff820f = $00` (unused), DMA Audio `$ff8901 = $00` (unused)

## Top CPU Hotspots

| PC Range | % Total | Cycles (200 VBLs) | Cycles/VBL | Sample Instructions & Likely Role |
|---|---:|---:|---:|---|
| `$014234–$014368` | 12.17% | 2,831,788 | 19,497 | `lsr.l d5,d1..d4` — Polygon span / bitplane shift rasterizer |
| `$012d76–$012ec2` | 11.85% | 2,759,060 | 18,997 | `movem.l $10..$70(a1),d0-d6/a4` — Fast block clear / span fill |
| `$0175c0–$01778c` | 11.32% | 2,634,764 | 18,141 | `movem.w (a0),d2-d5`, `lsl.l d0,d2..d5` — Polygon edge / bitplane shift fill |
| `$015d2e–$015e50` | 10.90% | 2,537,688 | 17,473 | `move.l (a1),(a0)+`, `move.l $4(a1),(a0)+` — Offscreen-to-screen viewport blit |
| `$03febe–$03fefe` | 9.08% | 2,114,124 | 14,556 | `cmp.w $e(a0),d1`, `dbra d6,$3fed6` — 3D scene / object table search & culling |
| `$013cd2–$013dea` | 6.64% | 1,545,120 | 10,638 | `lsr.w #$8,d2..d5` — Bitplane / byte-align packing for rasterizer |
| `$03b744–$03b9da` | 4.72% | 1,097,484 | 7,556 | `btst.b #$6,$1(a6)`, `dbra d7,$3b764` — 3D geometry / BSP or face traversal |
| `$03cea8–$03cf7e` | 4.46% | 1,037,164 | 7,141 | `muls.w (a0),d1`, `asr.l #$6,d0` — 3D vertex rotation / matrix transform |
| `$03c21e–$03c604` | 4.18% | 974,044 | 6,707 | `adda.w #$4,a1/a2`, `dbra d5` — Polygon clipping / vertex projection |
| `$03f0f6–$03f316` | 3.36% | 780,912 | 5,377 | `cmp.w $2(a0),d1`, `st.b $398fa.l` — Visibility / Z-sort / clipping check |

## Hardware & Compatibility Notes (`hwscan.py`)
- **Scan summary**: `hwscan` over `$12c00–$42b00` (`45,786 / 196,352` bytes = 23% code coverage) reported **24 warnings, 0 criticals**:
  - `MFP_IRQ` (10 warnings, first `$01520a`): `MFP_IERA`/`IMRA`/`ISRA`/`ISRB` bit manipulation for Timer A (`$fffa07/$fffa13/$fffa0f`) and IKBD (`$fffa11`).
  - `MFP_TIMER` (12 warnings, first `$0138b0`): Timer B (`$fffa1b/$fffa21`) for HUD split-screen and Timer A (`$fffa19/$fffa1f`) for SFX.
  - `VECTOR` (2 warnings, first `$015b70`): Writes `$120` (Timer B vector) without restoring TOS's handler on exit.
- **Falcon YM mirrors (`$ff8804/06`)**: None detected.
- **1 MB RAM**: Fits comfortably in 1 MB (`screen_base = $076400`, code/data `$12c00–$42b00`).
- **Disk layout note**: `[cr Replicants].st` is a compilation disk carrying both Castle Master and Kid Gloves files; a clean standalone HD/floppy build should strip unrelated files.

## 1 MB STE Improvement Suggestions
1. **Replace CPU viewport copy (`$015d2e`, 10.90%) and clear (`$012d76`, 11.85%) with STE Blitter + Hardware Page Flipping**:
   - Currently, ~22.75% of all CPU cycles are spent clearing the offscreen viewport and copying it to `$076400` with `move.l`/`movem.l`.
   - On 1 MB STE, allocating two screen buffers (e.g. `$076400` and `$06e400`, 32 KB) and flipping `$ff8201/$ff8203` eliminates the 10.90% CPU copy entirely, while using the STE Blitter for viewport clear/sky-ground fill cuts `$012d76` (11.85%) by ~2–4x.
   - *Expected impact*: Frees ~20% of frame time (~1.25x–1.35x higher 3D frame rate) and eliminates single-buffer tearing.
2. **STE Blitter for Horizontal Span Fills (`$014234` + `$0175c0` = 23.49%)**:
   - The `lsr.l d5,d1..d4` / `lsl.l d0,d2..d5` span-shifting loops account for nearly a quarter of CPU time. Offloading long horizontal spans (or 4-plane solid fills) to the STE Blitter with endmasks reduces CPU overhead on large walls/floors.
3. **Static-Frame Skip & Input Responsiveness**:
   - When the player is stationary (no movement/turn input and no animated entities), skip full 3D redraws so the cursor/HUD polls at 50 Hz without input lag.
4. **Clean Packaging**:
   - Extract `I.PRG`, `J.PRG`, `M.PRG`, and Castle Master data files from `[cr Replicants].st` (excluding Kid Gloves files) for a clean 720 KB `.st`/`.msa` and `.vhd` release, and preserve/restore `$120` + MFP registers on exit if adding a quit-to-desktop hook.
