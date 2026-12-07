# Mercenary III: The Dion Crisis — 1 MB STE Triage Report

- **Title**: Mercenary III: The Dion Crisis
- **Slug**: `mercenary-3`
- **Loader**: Gamex (`START.TOS` + `GXUT270.PRG` + `MERC3.PCH` + `M3T.FIC` + `M3W.FIC`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS** (Gamex prints `For Gamex min 2MB RAM !` on boot, but pressing `space` continues and loads into live 3D gameplay on 1 MB STE)
- **Tested Scene**: Live 3D first-person exterior/interior view on Metis (`gameplay.png`), steering right (`--hold-key Right`) for 200 VBLs.

---

## Boot & Navigation Recipe

1. Gamex displays `Machine: STE / TOS ver: 1.62 / For Gamex min 2MB RAM !`.
2. Press `space` to bypass the warning and load the cover artwork (`ATARI ST/STE`).
3. Press `space` to advance to the `MERCENARY III: THE DION CRISIS` title screen.
4. Press `Return` to enter live 3D gameplay.

Exact `triage_probe.py` recipe:
```bash
python3 tools/triage_probe.py games/queue/mercenary-3 \
  --steps "wait:8,key:space,wait:6,key:space,wait:5,key:Return,wait:3" \
  --profile --vbls 200 --hold-key Right
```

---

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)

- **Buffering Mode**: Double-buffered (`$0005a93c–$0005a94c` writes `$42c01.l` to `$ff8201.l` and toggles bit 0 via `eori.b #$1,d0` between `$068000` and `$078000`, followed by a VBL wait at `$0005a958`). Note: `triage.json` `flips` counter reported `0`, while `prof.txt` confirms 19 executions of the page-flip + VBL-wait routine `$0005a938` in 144.41 effective VBLs.
- **Presented FPS & VBLs/Frame**: **~6.58 FPS** (19 frames / 144.41 effective VBLs = **~7.60 VBLs/frame**).
- **Total Cycles / Frame**: ~1,218,065 cycles/frame (`23,143,230` total cycles across `144.41` effective VBLs).
- **Idle / VBL-Wait Spin**: **7.29%** (`1,687,760` cycles in `$0005a958..$0005a95e`: `cmp.w $53096.l,d0; beq.b $5a958`, ~88,829 cycles/frame = ~0.55 VBLs/frame).
- **Busy Cycles / Frame & Busy VBLs / Frame**: **~1,129,236 busy cycles/frame** (**~7.05 busy VBLs/frame**).
- **Active Interrupts & Hardware State**:
  - **HBL (`$68`)**: `$05a2b6` (stub/RTE)
  - **VBL (`$70`)**: `$053098` (increments `$53096.l` frame counter, manages Timer B split-screen)
  - **Timer B (`$120`)**: `$053294` (HUD/cockpit split-screen palette/display timing via `$fffa21.l`)
  - **IKBD (`$118`)**: `$0566b8`
  - **Timer C (`$114`) / Timer A (`$134`)**: `$05a2b6`
  - **STE Hardware**: Blitter unused (`$ff8a3c = $08`), STE DMA audio unused (`$ff8901 = $00`), STE HScroll/LineWidth unused (`$ff820f = $00`, `$ff8265 = $00`), Sync `$ff820a = $fe`, Res `$ff8260 = $fc`.

---

## Top CPU Hotspots

| PC Range | % Total Cycles | Cycles / VBL | Likely Role |
|---|---:|---:|---|
| `$04bd34–$04bef2` | 10.40% | 16,664 | 3D fixed-point transform / projection (`asl.l #4`, `asr.l #4`) |
| `$057c90–$057e66` | 9.19% | 14,731 | 3D polygon/line clipping & viewport bounds (`$42c18.l`, `$42c1c.l`) |
| `$05a938–$05a994` | 7.32% | 11,735 | Page flip (`$ff8201`) + VBL wait spin (`$05a958`, 7.29% total) + HUD copy |
| `$04fea0–$05011e` | 5.83% | 9,338 | 3D scene/object traversal & dispatch |
| `$009576–$0095fe` | 4.31% | 6,901 | Bitplane pixel/line plotting (`bclr.b`/`bset.b` across 4 planes) |
| `$05aca2–$05ad2a` | 3.92% | 6,274 | 3D viewport sky/ground fast clear (`movem.l d0-d7/a0-a5,-(a6)`) |
| `$0467fc–$0468c2` | 3.89% | 6,237 | Jump-table / bytecode or object state interpreter |
| `$0586ec–$0589a6` | 3.31% | 5,299 | 3D polygon/edge rasterizer (`subi.l #$10000,d5/d0`) |
| `$04f83e–$04f93e` | 3.30% | 5,284 | Polygon/span inner loop (`subi.l #$10000,d0`) |
| `$057e78–$057f5e` | 3.13% | 5,024 | 3D clipping / projection helper |

---

## Hardware & Compatibility Notes (`hwscan.py`)

`hwscan` scanned `$9200–$5d200` (94,656 of 344,064 bytes, 28%):
- **0 `crit`** findings (no `YM_MIRROR` or Falcon-fatal accesses detected).
- **8 `warn` (`MFP_IRQ`)**: `$0530ec`, `$0532b0`, `$0532c6`, `$0532e8`, `$053322`, `$05334a`, `$053352`, `$0566e4` (MFP `IMRB`/`ISRA`/`ISRB` writes for Timer B and IKBD).
- **12 `warn` (`MFP_TIMER`)**: `$0530d4–$053342` (MFP Timer B `TBDR`/`TBCR` for HUD split-screen).
- **1 MB RAM**: Gamex prints `For Gamex min 2MB RAM !` at startup, but the game itself runs on 1 MB STE when `space` is pressed.

---

## 1 MB STE Improvement Suggestions

1. **Offload Viewport Sky/Ground Clear to STE Blitter (3.92% savings)**:
   - `$05aca2–$05ad2a` (3.92%, ~6,274 cycles/VBL) clears the 3D viewport using `movem.l`. Using the STE Blitter for the two-tone sky/ground fill frees CPU cycles and runs concurrently with non-bus setup.
2. **Optimize Pixel/Line Plotting (`$009576`, 4.31%)**:
   - `$009576–$0095fe` uses per-pixel `bclr.b`/`bset.b` across all 4 bitplanes. Batching horizontal spans or using word-wide masks/shifted tables for lines and stars/wires significantly reduces bitplane RMW overhead.
3. **Triple-Buffering to Eliminate 7.29% VBL-Wait Spin**:
   - Currently 7.29% (~0.55 VBLs/frame) is lost spinning at `$0005a958` waiting for the next VBL after a frame finishes mid-VBL. Triple-buffering (if 1 MB RAM budget allows an extra ~22 KB viewport buffer) lets the renderer immediately start the next frame.
4. **Suppress/Clarify Gamex `min 2MB RAM !` Warning**:
   - Since the game runs on 1 MB STE, a clean 1 MB launcher/patch can bypass the Gamex 2 MB warning pause.
   - **Realistic 1 MB STE Target**: With Blitter clears, optimized line/span plotting, and triple-buffering, frame rate can improve from **~6.6 FPS (7.6 VBLs/frame)** to **~8–9 FPS (5.5–6 VBLs/frame)** on an 8 MHz STE.
