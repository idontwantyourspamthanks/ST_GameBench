# Triage Report: Damocles (Mercenary II)

## Header & Metadata
- **Title**: Damocles (Mercenary II)
- **Slug**: `damocles`
- **Loader**: Gamex (`START.TOS` + `DAMOCL.PCH` + `DAM.FIC` + `UPPT.FIC` in `originals/DAMOCLES`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS** (note: `README.md` lists "2MB min.", but the Gamex build boots and enters live 3D gameplay cleanly on 1 MB STE)
- **Tested Scene**: Live 3D cockpit in space (post-title screen, starfield view with live mission clock counting down, holding `Right` to rotate)

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/damocles \
  --steps "wait:8,key:space,wait:8,key:space,wait:4,key:space,wait:4" \
  --profile --vbls 200 --hold-key Right
```
1. `wait:8` — Boot TOS 1.62 / Gamex `START.TOS` to the Gamex hardware-detect splash (`GAMEX: key / on Numpad`).
2. `key:space,wait:8` — Dismiss Gamex splash and load the Novagen/Damocles title picture.
3. `key:space,wait:4` — Advance to the copyright/PAL version title screen.
4. `key:space,wait:4` — Enter live 3D cockpit gameplay.

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Double-buffered via `$ff8201` (`$059982: move.b d0,$ff8201.l` toggling `$42c01` with `eori.b #$1,d0` between `$06xxxx` and `$07xxxx`; `triage_probe.py` reported `flips: 0` because `$ff8201` flips occur mid-loop outside its VBL-end sampler, while `$059978` executed 126 times across 145.86 effective VBLs).
- **Presented FPS & VBLs/frame**: ~43.2 FPS (`126` frames in `145.86` VBLs = `1.16` VBLs/frame) in the light starfield scene.
- **Total Cycles/Frame**: `23,374,694` total cycles over `145.86` VBLs (`185,513` cycles/frame average).
- **Idle / VBL-Wait Spin**: **41.13%** (`9,614,780` cycles) in the VBL-wait spin loop at `$059998..$05999e` (`cmp.w $51d98.l,d0` / `beq.b $59998`; note `triage_probe.py` clustered it with the surrounding flip/palette-copy routine `$059978..$0599d4`, reporting `0.0%` idle).
- **Busy Cycles/Frame & Busy VBLs/Frame**: `13,759,914` busy cycles total (`~109,206` busy cycles/frame, **~0.68 busy VBLs/frame** in the starfield; heavier planetary/city scenes will consume multiple VBLs).
- **Active Interrupts / Hardware State**:
  - VBL (`$70`): `$051d9a` (active — updates palette/timers/frame counter `$51d98`)
  - Timer B (`$120`): `$05227a` (active — split-screen palette/raster switch between 3D viewport and lower HUD)
  - IKBD (`$118`): `$05551e` (custom keyboard/mouse handler)
  - HBL (`$68`), Timer C (`$114`), Timer A (`$134`): `$059394` (`rte` stub)
  - STE Hardware: Unused (`ste_linewidth_ff820f=$00`, `ste_hscroll_ff8265=$00`, `ste_dma_ctrl_ff8901=$00`, `blitter_ctrl_ff8a3c=$08`)

## Top CPU Hotspots (`$42d00..$5ae00`)
| PC Range | % Total | Cycles (total) | Likely Role |
|---|---:|---:|---|
| `$059978..$0599d4` | 41.33% | 9,661,148 | Screen flip (`$ff8201`), VBL-wait spin (`$059998..$05999e`, 41.13%), and 16-long palette copy (`#$8eb2` -> `$7c18`) |
| `$051548..$05170e` | 25.29% | 5,911,698 | 3D transform / projection / line & polygon span setup (`asr.l d7,d0/d1`, lookup tables `(a5,d3.w)`) |
| `$051498..$051504` | 7.23% | 1,688,840 | 3D vertex/matrix arithmetic (`asr.w d7,d3`, reading vertex streams `(a0)+`) |
| `$0511b2..$051272` | 3.11% | 727,792 | Viewport/buffer clear (`clr.b $0/$2/$4(a1)` + `dbra`) |
| `$052db0..$053094` | 3.04% | 710,404 | Object/edge list sorting & culling (`cmp.l (a0)+,d0`, `bcc.b`) |
| `$059ce2..$059d6a` | 2.04% | 476,880 | Fast block clear/copy (`movem.l d0-d7/a0-a5,-(a6)`) |
| `$051872..$051880` | 1.39% | 324,688 | Bitplane pixel plot (`bset.b`/`bclr.b` on `(a2)`) |
| `$051d9a..$051efe` | 1.37% | 320,792 | VBL interrupt handler (`$70`) |

## Hardware & Compatibility Notes (`hwscan.py`)
- Scanned `$42d00..$5ae00` (82,474 / 98,560 bytes): **0 critical issues**, 20 warnings (`8 MFP_IRQ`, `12 MFP_TIMER`):
  - `MFP_TIMER` (`$fffa21` TBDR, `$fffa1b` TBCR) and `MFP_IRQ` (`$fffa15` IMRB, `$fffa0f` ISRA) at `$051dd6..$052338` for the Timer B split-screen HUD raster.
  - `MFP_IRQ` (`$fffa11` ISRB `bclr.b #6`) in the custom IKBD handler at `$05554a`.
- No Falcon YM mirror writes (`$ff8804/06`), no illegal sync writes (`$ff820a=$fe`), no STE hardware dependencies.
- Runs comfortably in 1 MB RAM under Gamex despite `README.md` noting "2MB min."

## 1 MB STE Improvement Suggestions
1. **STE Blitter for Viewport Clear & Polygon Fills (`$0511b2`, `$059ce2`)**: Replace the CPU `clr.b` / `movem.l` viewport clear (5.15% combined in light scenes, higher in dense scenes) and horizontal span fills with STE Blitter fills.
2. **Triple-Buffering / Non-Blocking Flip (`$059998..$05999e`)**: The engine busy-waits 41.13% of total CPU time polling `$51d98` for the next VBL. With 1 MB RAM, if a third 32 KB screen buffer fits, the renderer can start the next frame immediately instead of stalling on VBL, smoothing frame pacing when planetary/city geometry crosses 1-VBL boundaries.
3. **Starfield / Pixel Plot Optimization (`$051872`)**: Replace `bset.b`/`bclr.b` per-bitplane star plotting with pre-shifted word masks or `or.w`/`and.w` table lookups.
4. **STE DMA Audio**: Optionally offload YM2149 sound effects/engine hum to 8-bit STE DMA (`$ff8901`) for richer audio with zero CPU overhead.

---

## Deep-Dive Evaluation (2026-12-01) — Returned to Queue

Following a full disassembly and planetary/city surface benchmark on 1 MB 8 MHz STE (TOS 1.62), Damocles was returned to `games/queue/` due to limited 8 MHz speedup headroom and minimal scope for usability/value-add features:

- **Planetary & City Surface FPS (1 MB 8 MHz STE)**:
  - Eris flyover (~60s): **12.5 FPS** (`4.0 VBLs/frame`)
  - Landed at Eris Spaceport (idle facing buildings): **5.0 FPS** (`10.0 VBLs/frame`)
  - Landed at Eris Spaceport (turning `Right`): **9.0 FPS** at 8 MHz; **16.0 FPS** at 16 MHz
- **Why the Initial Triage Suggestions Don't Pay Off**:
  - **STE Blitter**: `$051256` is an 80-star pixel erase (`clr.b`), not a viewport clear. The actual 136-line viewport clear (`$059ce2`, 3.0%–5.3% in city/flyover) already uses unrolled 14-register `movem.l` (~2.14 cycles/byte), and polygon spans (`$046a00`, 5.2%–7.6%) already use unrolled `move.l` jump tables.
  - **Triple-Buffering**: VBL-wait spin (`$059998`) is only **2.3%–5.4%** in planetary/city scenes (41.1% was only the 50 Hz cap in empty space).
  - **Starfield Plot (`$051872`)**: Already a 16-way jump table; **0.0%** on the planet surface.
- **Math & Pipeline Findings**:
  - Paul Woakes's `$60000`/`$64000` log/exp table multiply/divide takes **72 cycles** on 68000 — **2× faster than `divs.w` (140 cycles)** and matching `muls.w` (70 cycles). Replacing `sub_04bd34`/`sub_04bdd8` via trampoline (`p_float`) or replacing ground-mode vertex transforms with integer `muls.w`/`divs.w` (`p_int_xform`) both benchmarked **slower** than the original inline log-table engine.
  - **Remaining 8 MHz ceiling (~12–18%)**: Replacing `divu.w` edge slopes in `$04f914` (12.6%) with a 136-word reciprocal table (~4–6%) and replacing float backface slopes in `sub_04f2d8` (10.6%) with an integer cross-product (~8–12%) — taking Spaceport worst-case from ~5.0 to ~5.8 FPS.
  - **Timing note**: Main loop (`$059548..$05955a`) clamps delta-VBLs (`$51d22`) to `[4, 8]`, so frames faster than 12.5 FPS accelerate physics; widening to `[1, 16]` was verified to cold-boot cleanly on 1 MB & 4 MB STE (`START.TOS` `+$7b90` / `+$03ce` Gamex hook).
