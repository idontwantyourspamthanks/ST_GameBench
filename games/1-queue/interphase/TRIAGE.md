# Interphase — 1 MB STE Triage Report

- **Title**: Interphase
- **Slug**: `interphase`
- **Loader**: Gamex (`START.TOS` + `GXUT269.PRG` + `INTERPH.PCH` + `IPH.FIC`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS**
- **Tested Scene**: Live 3D tunnel/cyberspace flight gameplay (level 1), steering right (`--hold-key Right`) for 200 VBLs.

---

## Boot & Navigation Recipe

1. Gamex splash/trainer prompt appears (`Press 1-9, A-B for start level / Press S for unlimited shield / or some other key for normal start`).
2. Press `space` to start normal mode (loads title artwork).
3. Press `space` to enter the rotating 3D `INTERPHASE` logo intro.
4. Press `Control_R`, `space`, `space`, `Return`, and `click:160:100` to advance through the Image Works / VR helmet intro sequence into live 3D cockpit gameplay.

Exact `triage_probe.py` recipe:
```bash
python3 tools/triage_probe.py games/queue/interphase \
  --steps "wait:6,key:space,wait:4,key:space,wait:4,key:Control_R,wait:3,key:space,wait:3,key:space,wait:5,key:Return,wait:4,click:160:100,wait:2" \
  --profile --vbls 200 --hold-key Right
```

---

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)

- **Buffering Mode**: Single-buffered at `$068300` (`flips: 0` in `triage.json`; routine `$00096e` writes `$430.w` and `$ffff8201/$ffff8203` with the same screen base `$068300` 23 times during the 144.98-VBL window, while offscreen/backbuffer rendering is copied/cleared).
- **Presented FPS & VBLs/Frame**: **~7.93 FPS** (~23 frames / 144.98 effective VBLs = **~6.30 VBLs/frame**).
- **Total Cycles / Frame**: ~1,010,182 cycles/frame (`23,234,196` total cycles across `144.98` effective VBLs).
- **Idle / VBL-Wait Spin**: **0.0%** (no spin loop detected; 100% CPU-bound in the 3D engine and audio/split-screen interrupts).
- **Busy Cycles / Frame & Busy VBLs / Frame**: **~1,010,182 busy cycles/frame** (**~6.30 busy VBLs/frame**).
- **Active Interrupts & Hardware State**:
  - **HBL (`$68`)**: `$e007ec` (TOS default)
  - **VBL (`$70`)**: `$00137a` (frame counter `$404.w`, timer/game tick)
  - **Timer B (`$120`)**: `$001302` / `$00132a` (split-screen palette swap between HUD and 3D viewport via `$fa21.w` and `$8240.w`)
  - **Timer A (`$134`)**: `$000a14` (YM2149 digidrum/sample playback via `movep.l d1,-$7800(a0)`, 3,679 invocations in 144.98 VBLs = ~1.27 kHz)
  - **Timer C (`$114`)**: `$00072c`, **IKBD (`$118`)**: `$00087c`
  - **STE Hardware**: Blitter unused (`$ff8a3c = $08`), STE DMA audio unused (`$ff8901 = $00`), STE HScroll/LineWidth unused (`$ff820f = $00`, `$ff8265 = $00`), Sync `$ff820a = $fe`.

---

## Top CPU Hotspots

| PC Range | % Total Cycles | Cycles / VBL | Likely Role |
|---|---:|---:|---|
| `$0035f0–$003b82` | 19.49% | 31,234 | 3D projection & polygon edge setup (`divs.w d7,d5`, `divs.w d7,d4`, `move.l d3,(a3)+`) |
| `$00280c–$002854` | 16.34% | 26,179 | Horizontal polygon span rasterizer (`and.l d4,(a2)+`, `or.l d2,(a2)`) |
| `$002794–$0027d8` | 16.10% | 25,794 | Horizontal polygon span rasterizer (second/odd-word path, `and.l`/`or.l`) |
| `$002cce–$002ed8` | 13.15% | 21,071 | 3D vertex clipping / slope division (`divs.w d2,d0`, `divs.w d2,d1`) |
| `$0023b6–$0024cc` | 8.13% | 13,034 | Scanline / wireframe / span fill (`or.w d0,(a1)+`, `dbra`) |
| `$001ae2–$001b1a` | 4.75% | 7,605 | Screen/backbuffer fast clear (`movem.l d0-d6/a0,-(a6)`) |
| `$0025f2–$00262a` | 4.48% | 7,177 | Polygon edge/span inner loop & table lookup |
| `$000a14–$000a58` | 4.31% | 6,912 | Timer A YM2149 sample/digidrum ISR (`movep.l d1,-$7800(a0)`) |
| `$00265e–$002698` | 3.98% | 6,375 | Polygon span masking (`or.w`/`and.w`) |
| `$00ae26–$00af46` | 1.69% | 2,711 | 3D world/object update logic |

---

## Hardware & Compatibility Notes (`hwscan.py`)

`hwscan` scanned `$a00–$c100` (26,648 of 46,848 bytes, 57%):
- **1 `crit` (`YM_MIRROR`)**: `$000a34` executes `movep.l d1, -$7800(a0)` (`a0=$0`), writing to YM mirror `$ff8804/06` — causes a bus error on Atari Falcon (standard ST/STE decode works, but needs `fal_ym` fix for Falcon compatibility).
- **4 `warn` (`MFP_IRQ`)**: `$000a0c`, `$000a40`, `$000a52`, `$001364` (`bclr.b` on `$fa0f.w` `MFP_ISRA`).
- **3 `warn` (`MFP_TIMER`)**: `$000a48` (`MFP_TACR`), `$001302`/`$00132a` (`MFP_TBDR` for split-screen HBLs).
- **2 `warn` (`VECTOR`)**: `$001308`, `$001330` (Timer B `$120.w` vector ping-pong).
- **1 MB RAM**: Boots and runs comfortably in 1 MB ST-RAM.

---

## 1 MB STE Improvement Suggestions

1. **Offload Screen Clear & Block Copies to STE Blitter (4.75%+ savings, free)**:
   - `$001ae2–$001b1a` (4.75%) clears the 3D viewport with `movem.l`, and `$001e36` copies/scrolls blocks. Using the STE Blitter for viewport clears and HUD/radar blits frees ~7,600+ cycles/VBL.
2. **Replace `divs.w` in 3D Projection/Slope Setup with Reciprocal/Shift Tables (up to 10–15% savings)**:
   - `$0035f0–$003b82` (19.49%) and `$002cce–$002ed8` (13.15%) are dominated by 68000 `divs.w` (~140–158 cycles each). A 1/Z reciprocal lookup table + `muls.w` (or power-of-two/table-driven slope stepping) can cut projection & edge setup cost by 30–50%.
3. **STE DMA Audio for Digidrums/Samples (4.31% savings)**:
   - Timer A (`$000a14`) burns 4.31% of total CPU time (6,912 cycles/VBL) feeding YM2149 samples at ~1.27 kHz, and also triggers the `YM_MIRROR` Falcon bus error. Moving sample playback to STE DMA (`$ff8901`) eliminates both the CPU overhead and the Falcon `movep.l` crash.
4. **True Double-Buffering + Unrolled Span Fill**:
   - Currently ~32.4% of CPU time is spent in `$002794`/`$00280c` span filling and ~8% in `$0023b6`. Unrolling inner `move.l` solid-color span fills (where dither isn't needed) and flipping `$ff8201/$ff8203` between two screen buffers eliminates tearing and avoids copying backbuffer-to-frontbuffer.
   - **Realistic 1 MB STE Target**: With Blitter clears, STE DMA audio, and reciprocal-table projection, frame rate can realistically improve from **~7.9 FPS (6.3 VBLs/frame)** to **10–12.5 FPS (4–5 VBLs/frame)** on an 8 MHz STE.
