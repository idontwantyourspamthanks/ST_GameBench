# Chase HQ 2 (Special Criminal Investigation) — 1 MB STE Triage Report

## Header & Metadata
- **Title**: Chase HQ 2 (Special Criminal Investigation)
- **Slug**: `chase-hq-2`
- **Loader**: PP's HAGA conversion (`RUNME.TOS` + `HAGA`, `FILES/CHD`, `FILES/CHI`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS**
- **Tested Scene**: Live Stage 1 (`ST-1`) driving gameplay on the highway (city skyline, roadside billboards/houses, player car at bottom center, HUD showing `HI SCORE 5000000`, `TIME 57`, `BOOST 5`, `000 MPH`; `Control_R` held during 200-VBL profile).

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/chase-hq-2 \
  --steps "wait:8,key:space,wait:15,key:space,wait:20,key:Control_R,wait:5,key:space,wait:5" \
  --profile --vbls 200 --hold-key Control_R
```
- `wait:8,key:space`: Dismisses PP HAGA green info screen.
- `wait:15,key:space,wait:20`: Waits for splash screen and loads `FILES/CHD` (716 KB) to title screen.
- `key:Control_R,wait:5,key:space,wait:5`: Starts game, skips radio briefing screen into live Stage 1 driving.

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Single-buffered / fixed screen base (`triage_probe.py` measured `flips: 0`, `screen_base=$02cb00`; `prof.txt` shows `$00010edc/$00010ee2` writing `$ff8201/$ff8203` from `$243c1` 24 times over `145.7` effective VBLs).
- **Presented FPS & VBLs/Frame**: **~8.2 FPS** (`24` frame updates in `145.7` effective VBLs = **6.07 VBLs/frame**; `$007128` VBL handler ran 145 times).
- **Total Cycles/Frame**: `23,349,608` total cycles over `145.7` effective VBLs (~`972,900` cycles/frame across 24 frames).
- **Idle / VBL-Wait Spin**: **0.0%** (`0` idle spin loops detected; 100% CPU-bound).
- **Busy Cycles/Frame & Busy VBLs/Frame**: **~972,900 busy cycles/frame** = **6.07 busy VBLs/frame** (`145.7` busy VBLs total).
- **Active Interrupts & Hardware State**:
  - HBL `$68`: `$e007ec` (TOS default)
  - VBL `$70`: `$007128` (custom VBL handler, updates timers and audio `$8c6a`)
  - Timer B `$120`: `$007174` (active raster split — reprograms `$fffa1b`/`$fffa21` for HUD/sky/road palette split)
  - IKBD `$118`: `$002b0e` (custom IKBD handler)
  - Timer C `$114`: `$e04406` (TOS), Timer A `$134`: `$000000`
  - STE Hardware: `screen_base=$02cb00`, `sync_ff820a=$fe` (50 Hz), `res_ff8260=$00` (ST Low), `ste_linewidth_ff820f=$00`, `ste_hscroll_ff8265=$00`, `ste_dma_ctrl_ff8901=$00`, `blitter_ctrl_ff8a3c=$08` (unused).

## Top CPU Hotspots
| PC Range | % Total Cycles | Cycles/VBL | Likely Role (from `triage.json` / `prof.txt`) |
|---|---:|---:|---|
| `$00d986–$00db82` | 24.96% | 40,006 | Longword masked sprite/object blit (`movem.l (a6)+,d3-d4`, `and.l d7,(a2)`, `or.l d3,(a2)+`) |
| `$00d828–$00d964` | 9.22% | 14,769 | Word masked sprite/object blit (`and.w d7,(a2)`, `or.w d0,(a2)+`, `dbra d1`) |
| `$008866–$0088c8` | 7.68% | 12,303 | Unrolled `move.w (a1)+,(a6)+` / `(a3)+,(a6)+` road/playfield strip copy |
| `$00e292–$00e32e` | 7.62% | 12,218 | Bitmask/stipple span draw (`btst.l d2,$36a12.l`, `and.w d3,(a6)`, `dbra d2`) |
| `$0086d2–$008732` | 7.57% | 12,131 | Unrolled `move.w (a1)+,(a6)+` / `(a4)+,(a6)+` / `(a3)+,(a6)+` road/sky strip copy |
| `$00e5b2–$00e6f0` | 5.93% | 9,509 | Sprite/road scaling & projection math (`muls.w d0,d1`, `move.l d3,(a1)+`) |
| `$00c058–$00c120` | 4.14% | 6,631 | 3D perspective division & scaling (`divu.w d1,d0`, `muls.w d0,d6`, `asr.l #$8,d6`) |
| `$00ec2a–$00ecc6` | 3.42% | 5,481 | 4-plane CPU right-shift (`lsr.l d1,d3..d6`) |
| `$00f810–$00f8d0` | 2.65% | 4,243 | 4-plane CPU left-shift (`lsl.l d1,d3..d6`) |
| `$00fc06–$00fcfe` | 2.62% | 4,202 | Sprite/billboard draw dispatcher (`bsr.w $ec2a`, `$f810`, `$e5b2`) |

## Hardware & Compatibility Notes (`hwscan.py`)
- `hwscan` over `$7100–$12d00`: **0 critical**, **9 warnings**:
  - `MFP_TIMER` (6 warnings at `$712c–$71a0`): writes `MFP_TBCR` (`$fffa1b`) and `MFP_TBDR` (`$fffa21`) for Timer B raster splits.
  - `VECTOR` (2 warnings at `$7160`, `$71b0`): writes Timer B vector `$120`.
  - `MFP_IRQ` (1 warning at `$71a8`): `bclr.b #$0, $fffa0f.l` (`MFP_ISRA`).
- No Falcon YM mirror writes, no illegal RAM accesses, runs cleanly in 1 MB RAM.

## 1 MB STE Improvement Suggestions
1. **Offload Masked Blits (`$00d986`, `$00d828`) & Strip Copies (`$008866`, `$0086d2`) to STE Blitter**:
   - Sprite/billboard masked blitting (`34.18%`) + unrolled strip copies (`15.25%`) + CPU 4-plane shifts (`6.07%`) account for **~55.5% of total CPU time** (~`3.37` VBLs/frame). Moving masked blits (using Blitter `HOP=2`, `OP=7` / `OP=3` + hardware skew `$ff8a3d`) and background/road copies to the STE Blitter can cut frame time from **6.07 VBLs (8.2 FPS)** down toward **3.0–3.5 VBLs (14–16.7 FPS)**.
2. **Pre-compute / Table-Lookup `divu.w` & `muls.w` in Perspective Math (`$00c058`, `$00e5b2`, `$00bab4`)**:
   - `divu.w` (~140 cycles each) in `$00c058`, `$00bab4`, `$00ba1e` can be replaced with reciprocal lookup tables (`muls.w` + `asr.l`), saving ~3–5% CPU per frame.
3. **STE Hardware Horizontal Scroll (`$ff8265`) for City Skyline Parallax**:
   - If the background city skyline scrolls per-scanline or as a band, STE `HSCROLL` (`$ff8265`) + `LINEWIDTH` (`$ff820f`) eliminates software skyline shifting.
4. **Risks / Blockers**:
   - Timer B (`$007174`) runs raster splits mid-frame; any Blitter usage must either run in short bursts or disable HOG mode (`$ff8a3c` bit 6 = 0) so Timer B interrupts are not delayed and raster lines don't jitter.
   - Single-buffered `$02cb00` means double-buffering (at `$02cb00` + another 32 KB buffer if 1 MB RAM permits) would eliminate tearing at higher FPS.
