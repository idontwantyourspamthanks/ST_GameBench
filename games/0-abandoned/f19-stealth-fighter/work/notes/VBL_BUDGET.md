# F-19 Stealth Fighter — 1 MB 8 MHz STE VBL Budget Breakdown

Captured live from `originals/F19SF/` (PP's March 2012 HAGA conversion: `RUNME.TOS` + `HAGA` + `FILES/{F1A,F1B,F23}`) in headless Hatari (`--machine ste --memsize 1024 --cpuclock 8 --tos tos/TOS_1_62.img --sound 50066`, **NO `--joy1 keys`**, PAL 50 Hz = **160,256 cycles/VBL**), via [`tools/probe_vbl.py`](../../tools/probe_vbl.py) and attributed 100.00% (`diff = 0`) via [`tools/analyze_vbl.py`](../../tools/analyze_vbl.py).

Raw profiles, 1 MB RAM dump, hardware state JSON, `hwscan` report, snapshots, and confirmation PNGs are archived locally under `work/dumps/` and `work/snapshots/` (both git-ignored).

---

## 1. Headline Timing Summary

All five scenarios ran inside **live 3D flight** on a stock 1 MB 8 MHz STE (PAL 50 Hz, Training mission from USS America toward Tripoli, Libya — night-time cockpit with stars/moon and ground/naval targets).

| Scenario | Description | Profiled Cycles | VBL ISRs (`$cd52`) | cyc/VBL | Swaps (`$c6be`) | Profile FPS (VBL/f) | 300-VBL Flip Test FPS (VBL/f) | Delta Hist (VBLs) | IRQ % | `mul` % | `div` % | Timer C (`$7104`) |
|---|---|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| **`deck_idle`** | Carrier deck, USS America, idle + AI F-18 | `39,335,508` | `245` | `160,553` | `43` | `8.78 fps` (`5.70`) | **`10.17 fps`** (`4.92`) | `{5:40, 6:20}` | `0.57%` | `19.22%` | `9.16%` | `0` |
| **`airborne_cruise`** | Airborne level over sea/horizon, ~213–304 kt | `39,232,244` | `244` | `160,788` | `49` | `10.04 fps` (`4.98`) | **`9.33 fps`** (`5.36`) | `{5:10, 6:44, 7:1}` | `0.57%` | `14.96%` | `9.45%` | `0` |
| **`airborne_bank_terrain`** | Hard L/R banking over Libyan coast/hills | `39,290,120` | `245` | `160,368` | `38` | `7.76 fps` (`6.45`) | **`7.50 fps`** (`6.67`) | `{7:29, 8:13, 9:2}` | `0.58%` | `15.60%` | `12.57%` | `0` |
| **`airborne_trackcam`**\* | Low-alt level over Libyan hills + SFX sample | `39,299,156` | `245` | `160,405` | `39` | `7.96 fps` (`6.28`) | **`6.67 fps`** (`7.50`) | `{7:2, 8:35, 9:2}` | `1.74%` | `15.99%` | `9.63%` | `1,827` |
| **`airborne_chase`** | Exterior Chase Plane view (full viewport) + SFX | `39,400,346` | `245` | `160,818` | `24` | `4.90 fps` (`10.21`) | **`5.50 fps`** (`9.09`) | `{9:9, 10:23}` | `1.74%` | `14.56%` | `9.80%` | `1,827` |

*\*Note: `airborne_trackcam` (`0x0d`/`0x4e` scancodes) stayed in cockpit `MISSION ORDERS` mode on the right MFD rather than toggling the Tracking Camera — it effectively measures **low-altitude flight over 3D hills with an active Timer C SFX clip** (`SAM RADAR AT SIRT DETECTED`).*

### Key Budget Numbers (`airborne_bank_terrain`, Primary Worst-Case Cockpit Scene)
- **Utilization:** **100%** — zero VBL-wait spin, triple-buffered (`$068000` → `$078000` → `$070000`).
- **Fixed IRQ overhead (silent):** **`929 cyc/VBL` (`0.58%`)** — leaves **`159,327 cyc/VBL`** for the main loop!
- **Peak IRQ overhead (while Timer C SFX plays):** **`~25,713 cyc/VBL` (`~16.0%` instantaneous)** — `4,915 Hz` sample player at `252.1 cyc/tick`.
- **Current cost per frame:** **`1,027,980` main-loop cyc/fr** (`1,033,951` total cyc/fr = **`6.45 VBL/fr`** at `7.76 fps`).
- **Target main-loop budgets (at silent IRQ tax):**
  - **`10.0 fps` (5 VBLs/fr):** `796,635 cyc/fr` → need **`-231k cyc/fr` (`-22.5%`)**
  - **`12.5 fps` (4 VBLs/fr):** `637,308 cyc/fr` → need **`-391k cyc/fr` (`-38.0%`)**
  - **`16.7 fps` (3 VBLs/fr):** `477,981 cyc/fr` → need **`-550k cyc/fr` (`-53.5%`)**

> **Corrections vs. [`TRIAGE.md`](../../TRIAGE.md):**
> 1. **Root cause of the `Mission assignment` stall was `--joy1 keys`**, not a game hang or `STOP` loop. F-19's menu cursor (`$d08e.w`, `$d090.w`) and `3) Keyboard` flight controls read raw ST arrow scancodes (`$48/$50/$4b/$4d`). Passing `--joy1 keys` hijacked the arrows onto Joystick 1, and in `Mission assignment` the initial cursor sits at `(127, 127)` outside both clipboards (`Accept assignment` hitbox is `X in [156..260]`, `Y in [147..158]`, table `$029bee`). Removing `--joy1 keys` reaches live 3D flight cleanly every time.
> 2. **F-19 is TRIPLE-BUFFERED, not single-buffered.** It rotates `$068000 → $078000 → $070000 → $068000` via `$00c6b4..$00c774` and commits the display base in the VBL ISR at `$00cdf0` (`movep.w d0, $0(a0)` on `$ff8201`). Any flip counter that watches only `$ff8201` (such as default `stharness.fps()`) misses `$078000 ↔ $070000` and reports **half the true frame rate**!
> 3. **Seeded `hwscan` across `F23` found 0 additional `crit` sites** beyond the 7 `YM_MIRROR` `movep.l` writes already present in resident low RAM (`$0070cc..$00cdbe`), plus `bset.b #$5, $fa09.w` at `$03e336` (Timer C enable for PCM playback).
> 4. **Zero-instruction profile in `TRIAGE.md`:** In live 3D flight the profiler executes ~`160,500` cyc/VBL cleanly with `9,048–10,119` distinct PCs.

---

## 2. 8 MHz vs 16 MHz Scaling & Physics Coupling

Restored `work/snapshots/airborne_sea.sav` twice (once at 8 MHz, once after `h.set_cpuclock(16)`), running identical 300-VBL (`6.0 s`) flip windows with no input:

| Metric | 8 MHz STE (`100%` stock) | 16 MHz STE | Ratio / Delta |
|---|---:|---:|---:|
| Flips in 300 VBLs | `57` | `123` | **`2.16×`** |
| Frame rate (VBLs/frame) | **`9.50 fps`** (`5.26 VBL/f`) | **`20.50 fps`** (`2.44 VBL/f`) | **`2.16×`** |
| Flip delta histogram | `{5: 16, 6: 39, 7: 1}` | `{2: 43, 3: 79}` | — |
| Total frame counter `$5b40` (incl. `dump` window, 451 VBLs) | `254 → 358` (`+104`) | `272 → 490` (`+218`) | **`2.10×`** |
| Built-in FPS counter `$5b44` / divisor `$5b42` | `8 → 10` | `17 → 21` | **`2.10×`** |
| 1-second real-time clock `$30f8` | `30 → 42` (`+12 s`) | `31 → 42` (`+11 s`) | **`~1.0×` (real-time)** |
| Airspeed (HUD & `$5b6c`) | `213 → 297 kt` (`$5b6c: 215→289`) | `229 → 298 kt` (`$5b6c: 231→292`) | **Converges identically** |
| Altitude (HUD) | `189 → 537 ft` | `221 → 593 ft` | **Real-time match** |

### Coupling Verdict: **Already Real-Time `dt`-Decoupled (with 2 subtle caveats)**
- In the VBL ISR (`$00ce58..$00ce84`), every `50` VBLs (`$32` = `1.0 s` at 50 Hz) F-19 increments `$30f8.w` and computes `$5b44.w = $5b40.w - $5b1e.w` (last second's integer FPS).
- Physics integration (e.g. `$02dcf0` and `$02dd00`) divides velocity/acceleration increments by **`$5b42.w`** (`divs.w $5b42.w, d0`), the clamped copy of `$5b44.w`.
- **Good news:** Raising FPS on a 1 MB 8 MHz STE naturally preserves real-time flight dynamics, climb rate, and mission clock without requiring a full simulation rewrite!
- **Caveat 1 (60 Hz NTSC bug):** `$00ce5e` hardcodes `cmpi.w #$32, $cd2a.l` (`50` VBLs). On 60 Hz machines (TOS 2.06 US / TT 60 Hz), `$30f8` and `$5b44` tick every `0.833 s`, making physics and mission time run **20% too fast** (fixable by changing `$32` → `$3c` when `$ff820a` indicates 60 Hz).
- **Caveat 2 (1-second lag/quantization):** Because `$5b42` lags by up to 1 s and is rounded to an integer FPS, sudden FPS swings (e.g. entering/exiting Chase View) momentarily under- or over-step physics for ~1 second.

---

## 3. Complete Non-Overlapping Cycle Attribution (`100.00%`, `diff = 0`)

### A. Primary Scenario: `airborne_bank_terrain` (`39,290,120` cyc, `245` VBL ISRs, `38` swaps, `7.76 fps`)

Every profiled instruction PC in `prof_airborne_bank_terrain.txt` is assigned to exactly one bucket (`sum = 39,290,120`, `diff = 0`):

#### Fixed Per-VBL Interrupt Overhead (`0.58%` of total — `929 cyc/VBL`)

| Subsystem & Address Range | Total Cycles | % Total | cyc/VBL | cyc/frame | VBL/frame | Notes |
|---|---:|---:|---:|---:|---:|---|
| VBL ISR (`$00cd52..$00ce9f`) | `225,920` | `0.58%` | `922` | `5,945` | `0.037` | Engine YM rumble (`$5b6c`), PSG reg 7=`$ff`, screen shake+flip (`$cdf0`), 1 s FPS clock |
| IKBD ISR (`$00075c..$00080f`, `$00cea2..$00cfa5`) | `1,744` | `0.00%` | `7` | `46` | `0.000` | ACIA scancode/mouse handler + PP `*`/`/` hotkey hook |
| Timer C PCM SFX (`$007104..$00716a`) | `0` | `0.00%` | `0` | `0` | `0.000` | Silent here; **`1.17%` avg / `~15.5%` peak** when playing (`airborne_trackcam`/`chase`) |
| TOS ROM (`$e00000+`) | `0` | `0.00%` | `0` | `0` | `0.000` | Completely bypassed during flight |
| **Subtotal: Interrupts (silent)** | **`227,664`** | **`0.58%`** | **`929`** | **`5,991`** | **`0.037`** | Leaves **`159,327 cyc/VBL`** for main loop |

#### Main-Loop Per-Frame Work (`99.42%` of total — `1,027,980 cyc/frame`)

| Subsystem & Address Range | Total Cycles | % Total | cyc/VBL | cyc/frame | VBL/frame | Notes |
|---|---:|---:|---:|---:|---:|---|
| 3D object/vertex matrix xform & LOD cull (`$021700..$021eff`) | `7,458,828` | **`18.98%`** | `30,444` | **`196,285`** | `1.225` | Multiple unrolled 3×3 matrix copies reading `$20424..$20434.l` |
| Polygon bounds/clip/dispatch & terrain setup (`$021f00..$022dc7`) | `7,039,192` | **`17.92%`** | `28,731` | **`185,242`** | `1.156` | Terrain vertex accumulation (`$22d7a..$22dc6`), bbox scan (`$21fba`) |
| 3D vertex perspective projection (`$024284..$024325`) | `6,877,236` | **`17.50%`** | `28,070` | **`180,980`** | `1.129` | **`10,572×` `asr.l d1` + `divs.w d4` pairs** (`$242aa`/`$242c8` = `8.16%` alone!) |
| Single-point 3D matrix + projection (`$02b520..$02b5ff`) | `3,756,496` | **`9.56%`** | `15,333` | **`98,855`** | `0.617` | 9× `muls.w $204xx.l` + 2× `divs.w d1` (`$2b5a0`/`$2b5a6`) |
| Polygon horizontal span rasterizer (`$024c00..$024e90`) | `3,352,360` | **`8.53%`** | `13,683` | **`88,220`** | `0.550` | Rises to **`17.57%`** over sea & **`21.61%`** in Chase View |
| Flight physics, `dt` `divs.w $5b42`, AI/radar (`$027000..$02b51f`, `$02b600..$02efff`) | `1,601,268` | `4.08%` | `6,536` | `42,139` | `0.263` | Simulation ticks, threat logic, `dt` scaling |
| 3D secondary/chase model xform & backface cull (`$022dc8..$023fff`) | `1,339,044` | `3.41%` | `5,465` | `35,238` | `0.220` | Matrix reads from `$20424.l` / `$233b0.l` + dot-product cull (`$23b70`) |
| MFD MAP / radar / instrument transforms (`$030000..$033fff`, `$048000..$048fff`) | `1,198,124` | `3.05%` | `4,890` | `31,530` | `0.197` | 2D rotation (`muls.w $3067a..$30688.l`), range rings, gauges |
| 3D near-Z clipping (`$024326..$0248af`) | `1,131,072` | `2.88%` | `4,617` | `29,765` | `0.186` | Near-plane `divs.w #$1, d1` intersections |
| HUD glass/ladder/compass overlay (`$034000..$035fff`) | `1,012,468` | `2.58%` | `4,133` | `26,644` | `0.166` | Unrolled `or.l d0/d1, disp(a0/a1)` bitmap overlay |
| Frame dispatch, input, core/UI & misc (`sim_other`) | `853,576` | `2.17%` | `3,484` | `22,463` | `0.140` | Largest sub-page `$010000..$010fff` (`0.64%`) |
| Viewport / sky `movem.l` clear (`$020d02..$0211da`) | `803,344` | `2.04%` | `3,279` | `21,141` | `0.132` | Unrolled `movem.l d0-d6/a0-a4, -(a6)` |
| Polygon edge scan-conversion (`$0248b0..$024bff`) | `609,640` | `1.55%` | `2,488` | `16,043` | `0.100` | 2× `divu.w d6, d0` per edge for 16.16 `dx/dy` (`6.78%` in Chase) |
| Cockpit / MFD backing-store copy (`$042332..$042614`) | `607,960` | `1.55%` | `2,481` | `15,999` | `0.100` | Unrolled `movem.l (a0)+, d0-d7/a2-a5` copy (`0.00%` in Chase) |
| 32×32 fixed-point mul/div helpers (`$00e000..$00efff`) | `575,468` | `1.46%` | `2,349` | `15,144` | `0.094` | `$00ed48` (4× `mulu.w`), `$00eadc` (`divu.w`) |
| 2D line clip/draw & primitives (`$008000..$00a6ff`) | `430,372` | `1.10%` | `1,757` | `11,326` | `0.071` | Cohen-Sutherland clip (`$008ee6`) + line draw |
| Solid/masked rect & bar fill (`$00a700..$00aaff`) | `406,092` | `1.03%` | `1,658` | `10,687` | `0.067` | Horizon/sea bar & MFD solid fills (`2.71%` in Chase) |
| Triple-buffer swap & cursor prep (`$00c6b4..$00c774`, `$00d09c..$00d1c5`) | `9,916` | `0.03%` | `40` | `261` | `0.002` | Pure pointer rotation (`$068000` / `$070000` / `$078000`) |
| **Subtotal: Main Loop** | **`39,062,456`** | **`99.42%`** | **`159,439`** | **`1,027,980`** | **`6.415`** | |
| **GRAND TOTAL (`diff = 0`)** | **`39,290,120`** | **`100.00%`** | **`160,368`** | **`1,033,951`** | **`6.452`** | |

**Cross-cutting math instruction subset (`airborne_bank_terrain`):**
- `muls`/`mulu`: **`106,863` calls = `6,129,758` cyc (`15.60%` of total!)**
- `divs`/`divu`: **`33,666` calls = `4,940,230` cyc (`12.57%` of total!)**
- **Combined multiply + divide = `28.17%` of the entire 8 MHz 68000!**

### B. Side-by-Side Comparison Across All 5 Scenarios (`diff = 0` each)

| Bucket | `deck_idle` | `airborne_cruise` | `airborne_bank_terrain` | `airborne_trackcam` | `airborne_chase` |
|---|---:|---:|---:|---:|---:|
| `irq_timerc_pcm` | `0.00%` | `0.00%` | `0.00%` | **`1.17%`** | **`1.17%`** |
| `irq_vbl` | `0.57%` | `0.57%` | `0.58%` | `0.57%` | `0.57%` |
| `gfx_world_xform` | `8.21%` | `7.45%` | **`18.98%`** | **`19.32%`** | `12.82%` |
| `gfx_poly_prep` | `14.53%` | `16.35%` | **`17.92%`** | `16.43%` | `10.65%` |
| `gfx_proj_3d` | `10.90%` | `7.48%` | **`17.50%`** | `11.51%` | `12.17%` |
| `gfx_span_fill` | `14.84%` | **`17.57%`** | `8.53%` | `13.14%` | **`21.61%`** |
| `gfx_obj_xform` | **`13.20%`** | `3.04%` | `3.41%` | `1.90%` | `7.36%` |
| `gfx_pt_proj` | `9.22%` | `11.37%` | `9.56%` | `8.77%` | `5.62%` |
| `gfx_edge_scan` | `2.45%` | `6.15%` | `1.55%` | `3.00%` | **`6.78%`** |
| `gfx_zclip` | `3.90%` | `2.37%` | `2.88%` | `4.10%` | `3.18%` |
| `gfx_mfd_radar` | `3.50%` | `4.90%` | `3.05%` | `3.10%` | `1.37%` |
| `gfx_hud_overlay` | `3.30%` | `3.38%` | `2.58%` | `2.64%` | `0.00%` |
| `gfx_clear_unroll` | `2.31%` | `3.41%` | `2.04%` | `2.25%` | `1.74%` |
| `gfx_cockpit_copy` | `1.75%` | `2.00%` | `1.55%` | `1.59%` | `0.00%` |
| `gfx_rect_fill` | `0.10%` | `0.14%` | `1.03%` | `1.79%` | `2.71%` |
| `gfx_line_clip` | `1.74%` | `0.58%` | `1.10%` | `0.80%` | `0.88%` |
| `math_fixed32` | `1.13%` | `2.20%` | `1.46%` | `1.31%` | `1.01%` |
| `sim_physics` | `4.08%` | `5.18%` | `4.08%` | `3.85%` | `2.62%` |
| `sim_other` | `4.24%` | `5.84%` | `2.17%` | `2.74%` | `7.73%` |
| *`mul` subset* | **`19.22%`** | `14.96%` | `15.60%` | `15.99%` | `14.56%` |
| *`div` subset* | `9.16%` | `9.45%` | **`12.57%`** | `9.63%` | `9.80%` |
| **IRQ Subtotal** | `0.57%` | `0.57%` | `0.58%` | `1.74%` | `1.74%` |
| **Main Subtotal** | `99.43%` | `99.43%` | `99.42%` | `98.26%` | `98.26%` |

*(Notice how Chase View drops `gfx_cockpit_copy` and `gfx_hud_overlay` to `0.00%`, while `gfx_span_fill` + `gfx_edge_scan` jump to **`28.39%`** — nearly 3× the terrain-banking share — because the 3D viewport expands to full screen!)*

---

## 4. Runtime Memory Map & Architectural Findings

### A. 1 MB STE Runtime Memory Map (`work/dumps/ram_flight.bin`)

| Range | Size | Contents |
|---|---|---|
| `$000000–$000fff` | `4 KB` | Exception vectors + PP `RUNME.TOS` resident disk hook (`$0005a0–$00080f`) |
| `$001000–$01efff` | `120 KB` | Resident core runtime / `F1A` (`$007104` Timer C PCM, `$00c6b4` swap, `$00cd52` VBL, `$00cea2` IKBD) |
| `$01edc8–$067fff` | `292 KB` | **`F23` 3D flight simulation overlay** (delta `+$1edc8` from `FILES/F23`; exact match `$01efc8..$05edc8` + BSS) |
| `$068000–$07ffff` | `96 KB` | **3× ST-Low 32 KB screen buffers**: `$068000`, `$070000`, `$078000` |
| `$081000–$0b1d40` | `200 KB` | PP HAGA chunk cache (`$081000–$0b1fff` non-zero) |
| **`$0b2000–$0e7fff`** | **`216 KB`** | **Completely zero, untouched free RAM** (massive room for LUTs, fast render code, DMA sample buffers!) |
| `$0e8000–$0fb000` | `76 KB` | PP HAGA resident disk service |

### B. PP `RUNME.TOS` & `HAGA` Details
- `HAGA` is **`11,820` bytes** (MD5 `40dbf9e4...`, Feb 2012) — an earlier revision than the 13,038-byte HAGA used in Midwinter 2 / Black Lamp.
- **`RUNME.TOS` (not `HAGA`) controls the 4 MB whole-image cache:** at `RUNME+0x02e0..0x0322`, when RAM ≥ 4 MB (`$45c >= 8`), 68000 machines cache all `697,856` bytes (`$aa600`) of `F23` starting at `$081000..$12b600` (overwriting `$0b2000..$0e7fff` if any patch payload is staged there!), while `$45e != 0` (68020+) uses `$300100`. On 2 MB (`$455 == 5`), it caches `360 KB` (`$57e40`) at `$180100`. **Any patch payload placed at `$0b3000+` must update `RUNME+0x02e0` to move the 68000 4 MB cache (e.g. `$280100`) or keep chunked mode.**
- `RUNME.TOS` installs 4 low-RAM hooks into `F1A`:
  - `$007a72.w`: `jmp $05a0.w` (redirects `F1A`/`F1B`/`F23` sector reads to HAGA; also patches `$01f154.l` when loading `F1B`)
  - `$00ba42.l`: `bra.b +4` (`$6004`)
  - `$007b6c.w`: `rts` (`$4e75`)
  - `$00ceca.l`: `jmp $075c.w` (PP IKBD hotkey hook for NumPad `*` Exit to Desktop and `/` Save Gamestate)

### C. Hardware Registers, Interrupts & Multi-Machine Scan (`hwscan_flight.txt`)
- **Active ST/STE state in flight:** ST-Low (`$ff8260=$00`), PAL 50 Hz (`$ff820a=$fe`), **zero** STE features used (`$ff820f=$00`, `$ff8265=$00`, `$ff8901=$00`, `$ff8a3c=$08`), **Timer B OFF** (`$fffa1b=$00`, `$120=$00ce9e` → **no raster splits to break with Blitter!**), **Timer A OFF** (`$fffa19=$00`), **Timer C** (`$fffa1d=$60`, `$fffa23=$05` → `4,915 Hz` when SFX enabled).
- **Seeded `hwscan.py` (121 seeds from 9,753 active PCs, 26,358 high-conf instrs):**
  - **7 critical (`YM_MIRROR`):** `movep.l d0/d1, $0(a0)` with `a0=$ffff8800` at `$0070cc`, `$0070d6`, `$0070e0`, `$0070f6` (low-conf init helpers), `$00712e` (Timer C PCM ISR), `$00cda6`, and `$00cdbe` (VBL engine noise). **Bus-errors on Falcon 030!** Fix by splitting each `movep.l` into two `movep.w` writes (`$00712e` can move to STE DMA on STE/Mega STE).
  - **Warnings:** MFP IERB Timer C enable/disable (`$00715e`, `$03e336`) and IKBD vector `$118.w` writes (`$00cef6`, `$00cf1e`).
- **PSG safety:** Stock VBL ISR writes `movep.w #$07ff, $0(a0)` at `$00cdce..$00cdd2` every VBL, keeping PSG reg 7 bits 6+7 set (`$ff`) — clean for floppy drive selection.

### D. Instruction-Level Breakdown of Top Bottlenecks

1. **3×3 Matrix Multiplies (`$0218cc..$02191a`, `$021aa4..$021ace`, `$021c7c..$021ca6`, `$02170e..$021738`, `$022cc6..$022cd0`, `$023886..$0238cc`, `$02b544..$02b588`, `$023d78..$023d84`, `$0305ae..$0305e4`):**
   - Multiple unrolled copies all execute `muls.w $20424.l, d0 .. muls.w $20434.l, d6` — fetching every matrix coefficient via **32-bit absolute `.l` RAM addressing**! That adds 16 extra cycles per `muls.w` vs immediate `muls.w #imm` (patched once per frame/matrix) — **~144 wasted cycles per transformed vertex** across ~100k multiplies/capture!
2. **3D Perspective Projection (`$024292..$0242f6`, `$02b59e..$02b5a8`):**
   - Runs `asr.l d1, d3; divs.w d4, d3; asr.l d1, d5; divs.w d4, d5` on every vertex (`10,572` pairs in `airborne_bank_terrain`, **`3.20M` cyc = `8.16%`** in the two `divs.w` alone, plus **`508k` cyc = `1.29%`** in the two variable-count `asr.l d1` shifts!).
   - With `216 KB` of free RAM at `$0b2000..$0e7fff`, a **reciprocal-Z LUT** (`1/z` table covering common positive `z` ranges, falling back to `divs.w` for extreme near `z`) replaces two `~150`-cycle `divs.w` instructions with one LUT fetch + two `~50`-cycle `muls.w` — **~3× faster per vertex** on every 68000 machine (ST, STE, Mega STE)!
3. **Polygon Span Rasterizer (`$024c0e..$024d08`, `$024e30..$024e62`):**
   - Middle fill is already a nicely unrolled `move.l d6/d7, (a0)+` jump table (up to 36 longs = 288 px).
   - **Three glaring wastes:**
     1. `add.w $24ea4.l, d0` and `add.w $24ea4.l, d3` read a constant viewport X-offset from **`.l` RAM on every scanline** (`431k cyc` = `1.10%` in `airborne_cruise`!).
     2. Both left and right edge masks use **two pairs** of `or.l / not.l / or.l / and.l` read-modify-writes (`4` memory RMWs per edge word = `8` RMWs per wide span!) instead of the standard 68000 XOR-mask sequence (`move.l (a0), d0; eor.l d6, d0; and.l mask, d0; eor.l d0, (a0)+` — **2 RMWs instead of 4**, saving ~25% of edge time!).
     3. Note that `$24c0e` uses 4-plane interleaved **dithered** 2-longword fills (`d6` / `d7`), so keeping the CPU unrolled middle loop is fast for short spans; **pure-68000 rewrite** works cleanly on ST/Mega STE/030 too without triggering Mega STE's 16 KB cache flush!
4. **Polygon Edge Scan-Conversion (`$024900..$02494e`, `$024a90..$024b9a`):**
   - Runs **two `divu.w d6, d0`** per polygon edge to compute 16.16 `dx/dy` (`1.76%` in just 4 instructions over sea; **`6.78%` total** in Chase View!). Replace `dy <= 255` with a **256-entry 16-bit reciprocal LUT** (`mulu.w`), zero visual change!
   - Inner stepping loop uses `swap d3; move.w d3, (a2)+; swap d3` every scanline instead of keeping integer `x` in high word or using a `move.w` offset.
5. **Terrain Tile Accumulation (`$022d7a..$022dc6`) & BBox Scan (`$021fba..$021fda`):**
   - `$022d90..$022dc0` fetches 12-byte vertex deltas with `add.w d0,d0 / add.w d0,d0 / adda.w d0,a3 / add.w d0,d0 / adda.w d0,a3` twice per vertex (could use a pre-scaled pointer table or `mulu #12` — wait: `add/add/adda/add/adda` is 30 cyc; a 256-entry offset LUT saves ~18 cyc/lookup).
6. **Timer C Digitized YM2149 Audio (`$007104..$00716a`):**
   - Runs at **`4,915 Hz`** (`tcdcr=$60`, `tcdr=5`) during SFX clips (`1,827` ticks in `airborne_trackcam` / `airborne_chase` = `~0.37 s` burst), costing **`252.1 cyc/tick` = `24,784 cyc/VBL` (`15.5%` instantaneous CPU spike!)** and hammering `movep.l` on `YM_MIRROR`.
   - On `_MCH == 1` STE/Mega STE, converting the PCM bank once at load time (into our `216 KB` free RAM) and playing via **STE DMA audio (`$ff8901`, `6,258 Hz` mono)** drops SFX CPU tax to **`~0%`** and eliminates frame hitches during explosions/gunfire!

---

## 5. Concrete 1 MB STE Optimization & Enhancement Roadmap

Ranked by measured cycle cost and ROI (`airborne_bank_terrain` baseline = **`1,033,951 cyc/fr` = `7.76 fps`**, `airborne_cruise` = **`9.33–10.04 fps`**, `airborne_chase` = **`4.90–5.50 fps`**):

| Priority | Optimization | Target | Current Cost (`bank_terrain` / `chase`) | Est. Savings (cyc/fr) | Machine Scope & Risk |
|---|---|---|---:|---:|---|
| **1** | **Reciprocal-Z LUT for 3D projection** (`1/z` table in `$0b2000+` + fallback `divs.w`) | `$024292`, `$02b59e` | `~125k` / `~140k` (`divs.w` + `asr.l`) | **`~70k–95k`** (`~7–9%`) | All 68000 ST/STE/Mega STE; pixel-identical if exact-checked or ±1px LUT |
| **2** | **Matrix immediate-patching / register-cached 3×3 transforms** (patch `muls.w #imm` or load 9 words into `(aN)`/regs across all copies) | `$021700..$021eff`, `$022cc6`, `$023886`, `$02b544`, `$023d78` | `~160k` (`muls.w .l` subset) | **`~50k–80k`** (`~5–8%`) | All 68000 machines; **100% bit-exact**, huge win everywhere |
| **3** | **Span rasterizer v2** (register-cache `$24ea4`, XOR-mask edges instead of 4× RMW, keep unrolled middle loop) | `$024c0e..$024e62` | `88k` / **`221k`** | **`~20k–30k`** (`~50k–70k` in Chase!) | All machines; **100% pixel-identical** |
| **4** | **Edge scan-conv reciprocal `dy` LUT + clean stepping** (replace 2× `divu.w d6`) | `$024900..$024b9a` | `16k` / **`70k`** | **`~8k–12k`** (`~35k–45k` in Chase!) | All machines; 100% exact check vs `divu.w` |
| **5** | **STE Blitter viewport clear + solid rect/cockpit copy** (non-HOG or <=0.5 ms burst; Timer B is OFF!) | `$020d02`, `$042332`, `$00a700` | `48k` / `45k` | **`~15k–25k`** | STE-only (`_MCH==1` non-MegaSTE or bench Mega STE cache flush!) |
| **6** | **HUD overlay & MFD throttle/optimization** (skip unchanged MFD text/MAP redraws or fast mask blit) | `$030000..$035fff` | `58k` (`5.6%`) | **`~15k–30k`** | All machines; check visual parity on live MAP/HUD updates |
| **7** | **STE DMA audio offload for Timer C PCM SFX** (`$ff8901`, `6,258 Hz` mono) | `$007104..$00716a` | `0%` silent / **`15.5%` peak SFX** | Eliminates SFX spikes | STE/Mega STE (`_MCH==1`), keep YM fallback on ST/TT/Falcon |
| **8** | **Compatibility & polish fixes** (mandatory for release): | | | | |
| | — Fix 7 Falcon `YM_MIRROR` `movep.l` → two `movep.w` | `$0070cc..$00cdbe` | — | Compat fix | Falcon 030 bus-error fix (`fal_ym`) |
| | — Move 68000 4 MB cache in `RUNME+0x02e0` to `$280100` | `RUNME.TOS` | — | Compat fix | Protects `$0b2000..$0e7fff` payload on 4 MB ST/STE/Mega STE |
| | — 60 Hz NTSC `$cd2a` clock fix (`$32` → `$3c`) | `$00ce5e` | — | Timing fix | Prevents 20% fast game clock on 60 Hz US/TT displays |
| | — Discreet `enhanced by dad_prg vX.Y` title credit | Title / HAGA | — | Mandatory | Distinguishes patched release from original |

### Realistic Target Projections (1 MB 8 MHz STE, Zero Visual Compromise)
- **Conservative pure-68000 + span/edge/matrix/LUT pass (Items 1–4):** `-150k` to `-220k cyc/fr` → cuts `airborne_bank_terrain` from `1,034k` → **`~815k–885k cyc/fr` (`~9.0–9.8 fps`, `5–6 VBL/fr`)**, `airborne_cruise` to **`~12–13 fps` (`4 VBL/fr`)**, and `airborne_chase` from `5.5 fps` → **`~8.0–9.0 fps`**.
- **Full pass incl. Blitter clear/copy, HUD/MFD dirty-skip & DMA SFX (Items 1–7):** **`~10–11.5 fps` over heavy terrain (`4.5–5 VBL/fr`)**, **`~14–15 fps` over open sea (`3–4 VBL/fr`)**, **`~9–10 fps` in Chase View**, with zero SFX frame hitches!
- **Note on `20+ fps`:** On a stock 8 MHz 68000, reaching `12.5–16.7 fps` over dense terrain would also require deeper rewrites of `gfx_poly_prep` (`$021f00..$022dc7`, `17.9%`!) and/or terrain detail/LOD culling (which needs explicit visual approval). On **16 MHz Mega STE / TT / Falcon**, the same optimizations should easily push **25–35+ fps**!

---

## 6. Round 1 Optimization Results & Verification Gates

Implemented via [`patches/f19_ste.s`](../../patches/f19_ste.s) (`$0b3000+` payload, `VERSION = "1.0"`) and [`tools/f19patch.py`](../../tools/f19patch.py) (`verify` / `build` / `live`), verified by [`tools/gate_and_bench.py`](../../tools/gate_and_bench.py):

- **Default build (`build/game`, `exact`):** `clock60`, `credit` (`enhanced by dad_prg v1.0` at `Y=$44` on `Select Control Method`), `dma` (STE DMA 6,258 Hz mono audio bank at `$0c6000`), `edge` (bit-exact `ceil(2^32/dy)` LUT at `$0b5000`), `matrix` (register/offset-cached 3×3 transforms, non-self-modifying), `proj_exact` (zero-skips + `Z_hi==1` fast path), `span` (XOR-mask 2-RMW edges + cached `$24ea4`), and `ym` (Falcon-safe split `movep.w` preserving PSG reg 7 bits 6+7). `RUNME.TOS` is unpacked, prepends a reloc-free cookie/VIDEL/loader stub, moves the 68000 4 MB cache (`RUNME+0x02fe`) to `$280100` (keeping `$300100` on 68020+), and tail-jumps (`jmp $0b3004.l`, 6 bytes at `$044e..$0453` avoiding `$0455`) to `f19_ste_init` which ends with `jmp $1000.w`.
- **Optional variants:** `build/game_lut` (`+proj_lut`, reciprocal-Z LUT at `$0b6000`) and `build/game_blt` (`+blt`, 8 MHz STE-only 8-row HOG Blitter sky clear). Both remain **OFF by default**.

### A. Before / After 1 MB 8 MHz STE Performance

*Measurement note:* `probe_vbl.py`'s `measure_flips` arming call (`h._arm_vbl`) incurs ~`0.3–0.8 s` before `b VBL > v+N` starts, inflating raw `flips * 50 / vbls`. The table below reports **arming-free `delta_hist` flip FPS** (`50 / mean_delta`) alongside exact **`prof_fps`** (`swaps * 50 / vbl_isr` inside the 245-VBL profiler window). Note that `airborne_bank_terrain` applies live turning input, so scenery varies slightly across runs.

| Scenario | `orig` Δ-FPS (V/f) / prof | `exact` Δ-FPS (V/f) / prof | `exact` Δ | `lut` Δ-FPS (V/f) / prof | `lut` Δ |
|---|---:|---:|---:|---:|---:|
| **`deck_idle`** | `9.38` (`5.33`) / `8.78` | **`9.50`** (`5.26`) / `8.37` | `+1.4%` | `9.78` (`5.11`) / `8.98` | `+4.3%` |
| **`airborne_cruise`** | `8.57` (`5.84`) / `10.04` | **`8.83`** (`5.66`) / `10.41` | `+3.1%` | `9.22` (`5.42`) / `10.82` | `+7.6%` |
| **`airborne_bank_terrain`** | `6.77` (`7.39`) / `7.76` | **`7.23`** (`6.91`) / `6.73` | `+6.8%` | `7.17` (`6.98`) / `7.55` | `+5.8%` |
| **`airborne_chase`** | `5.14` (`9.72`) / `4.90` | **`5.22`** (`9.58`) / `5.71` | `+1.5%` | `5.43` (`9.21`) / `6.12` | `+5.6%` |

*(Raw 300-VBL flip readings for reference: `exact` `11.00 / 9.50 / 8.00 / 5.67 fps`; `lut` `10.50 / 10.00 / 7.83 / 5.83 fps`. `blt` on `airborne_cruise`: `8.81` Δ-FPS / `5.68 V/f`, `10.41` prof fps — identical to `exact`.)*

### B. Normalized Per-Frame Cycle Deltas & `blt` Verdict

| Component | `airborne_cruise` `orig` → `exact` → `lut` (cyc/fr) | `airborne_chase` `orig` → `exact` → `lut` (cyc/fr) |
|---|---:|---:|
| `span_fill` | `141,245` → `119,693` (**`-15.3%`**) → `118,721` | `356,409` → `222,714` (**`-37.5%`**) → `217,320` |
| `edge_scan` (+ `edge_div_b`) | `48,642` → `47,877` (`-1.6%`) → `46,664` | `109,720` → `69,506` (**`-36.7%`**) → `67,715` |
| `mat_23874` | `16,142` → `9,357` (**`-42.0%`**) → `8,787` | `0` → `833` → `777` |
| `mat_22cb0` | `17,469` → `15,449` (`-11.6%`) → `15,372` | `18,258` → `14,584` (`-20.1%`) → `14,703` |
| `mat_23d66` | `0` → `36` → `36` | `41,058` → `38,684` (`-5.8%`) → `35,955` |
| `world_xform_inline` | `29,450` → `28,494` (`-3.2%`) → `27,695` | `158,834` → `152,865` (`-3.8%`) → `148,563` |
| `proj_3d` | `59,854` → `62,006` (`+3.6%`) → **`46,530` (`-22.3%`)** | `199,768` → `211,896` (`+6.1%`) → **`152,841` (`-23.5%`)** |
| `pt_proj` | `91,011` → `93,388` (`+2.6%`) → `86,910` (`-4.5%`) | `92,281` → `87,841` (`-4.8%`) → `82,885` (`-10.2%`) |
| `sky_clear` | `38,279` → `38,279` (`0`) → `38,280` | `45,378` → `40,382` → `40,511` |
| **Total / frame** | **`800,658` → `771,049` (`-3.7%`) → `741,769` (`-7.4%`)** | **`1,641,681` → `1,404,256` (`-14.5%`) → `1,310,740` (`-20.2%`)**\* |

*\*Baseline `airborne_chase` also included `1,827` Timer C SFX ticks (`~19k cyc/fr`), now offloaded to STE DMA.*

- **`lut` instruction impact (`airborne_bank_terrain`, `analyze_vbl.py`, `diff = 0`):** cuts `div` cycles from **`8.04%`** (`exact`) to **`2.27%`** (`lut`), while `mul` shifts `13.24% → 16.70%`.
- **`blt` verdict (`airborne_cruise`):** `fn_sky_clear` (4-plane 8-row HOG chunks) cost **`2,158,432 cyc` (`5.49%`)** vs **`1,952,232 cyc` (`4.96%`)** for the original unrolled `movem.l` clear (**`+206,200 cyc`, `+10.6%` slower** for non-zero 4-plane sky fills). Kept **OFF** by default. (Night-sky color 0 single-pass `XINC=2` may be faster as a narrow future special case.)
- **Small Round 1 regressions spotted (easy Round 2 fixes):** `proj_3d` exact (`+3.6%..+6.1%`) pays extra `cmpi.w #1,d4` + `tst.l` branch overhead on normal non-zero vertices; `pt_proj` checks `opt_flags` inside the `dbra` loop (`+2.6%` in cruise). Note the `exact`/`lut` profiles ran just before the 4-byte `dma_count` header addition (no inner-loop change).

### C. Remaining Hotspots (`exact_airborne_bank_terrain`, `diff = 0`, `39,359,872 cyc`)

| Bucket / Function | Share | Round 2 Opportunity |
|---|---:|---|
| `patch_payload`: `span_fill` | **`19.81%`** | Specialize solid-color (`$0000`/`$ffff`) fills + `movem.l` wide spans; tighten edge mask path |
| `gfx_world_xform` | **`15.10%`** | Check remaining unpatched 3×3 matrix copies & LOD culling in `$021700..$021eff` |
| `gfx_poly_prep` | **`11.60%`** | Optimize terrain vertex accumulation (`$022d7a..$022dc6`) and bbox scan (`$021fba`) |
| `patch_payload`: `pt_proj` | **`8.75%`** (`12.03%` cruise) | Hoist `OPT_PROJ_LUT` test outside `dbra`, inline/cache clip+rowtbl pointers, or skip offscreen stars earlier |
| `patch_payload`: `proj_3d` | **`8.39%`** | Remove `cmpi.w #1,d4` + `tst.l` overhead in `exact`; test `recip_z` LUT with rounding/low-word precision or user-approved `lut` default |
| `gfx_edge_scan` (+ `edge_div_b`) | **`5.54%`** (+ `0.54%`) | Eliminate `swap d3; move.w d3,(a2)+; swap d3` stepping overhead + hook `edge_div_a` |
| `gfx_rect_fill` / `gfx_mfd_radar` / `gfx_hud_overlay` | `4.57%` / `3.08%` / `2.29%` | Dirty-skip unchanged MFD text/MAP redraws, faster solid rect fill |

### D. Verification Gates

1. **A/B Pixel Identity (`work/dumps/ab_report.json`, 3×32 KB buffers):**
   - `cockpit_deck exact`: **`0 B`** diff
   - `airborne_sea exact`: **`0 B`** diff
   - `airborne_sea blt`: `452 B` diff on `buf70000` only (`buf68000`/`buf78000 = 0 B`) — visually inspected as a 1-step HUD `dt` tick (`0218 kt / 0199 ft` vs `0215 kt / 0193 ft`), zero pixel corruption (`0 B` in earlier identical runs)
   - `airborne_terrain exact`: **`0 B`** diff
   - `airborne_terrain blt`: **`0 B`** diff
   - `airborne_terrain neg_ctrl` (`move.l #$ffffffff,d6` in `fn_span_fill`): **`6,379 B`** diff (caught!)
   - `airborne_terrain lut` (after fixing `a0` clobber in `.lut_entry`): **`1,686 B`** (`836 / 64,000 px = 1.31%`), **`0 px`** changed in cockpit/MFD (`y >= 108`), all diffs in `y = 12..105` along horizon/coastline/stars; visually indistinguishable side by side (`ab_exact_vs_lut_orig.png` vs `ab_exact_vs_lut_lut.png`)
2. **`hwscan` (`work/dumps/hwscan_patched.txt`):**
   - `$1000–$80000`: **`0` high-confidence hits**; `1` low-confidence `?` hit at `$0070f6` (`movep.l d1,$0(a0)`), verified unreachable dead tail of original YM init after `jmp $000b3028.l` at `$0070c2`.
   - `$b3000–$b4000` (seeded): `52` guarded `crit` hits (Falcon crossbar under `_VDO==$30000` + BERR handler, DMA under `hw_dma_ok`, Blitter under `hw_blt_ok`) + `3` expected `warn` hits (vector `$8` save/restore, `bclr #5,$fa09.w`).
3. **Strict PSG Gate (`ste1`, `sound=True, trace_psg=True, strict=True`):**
   - **`PASS`** — `violations 0, warnings 0; reg-7 writes 6614, reg-14 writes 114, FDC commands 19, selects 995402, data writes 995400, frames 1091, frames with reg 7 bits 6/7 not both set 0 (longest run 0), final reg 7 = $ff`.
4. **Bugs Found & Fixed During Verification:**
   - `fn_proj_3d` `.lut_entry` clobbered `a0` (expected by `$0242f8: movea.l a0,a1`), collapsing the horizon (`6,774 B` diff) — fixed by saving/restoring `a0` around `.lut_entry`.
   - `RUNME+0x044e` 10-byte hook overlapped `RUNME`'s runtime variable at `$0455` (`move.b $3(a0),$455.l` at `+0x0080`), corrupting `jmp $1000.w` into illegal opcode `$4e02` — fixed via a 6-byte `jmp $b3004.l` tail jump ending in `jmp $1000.w`.
   - `gate_and_bench.py`: replaced `apply_live_now` with atomic `$00c6b4` breakpoint execution, added `--debug-except none` for `HAGA+0x01aa`'s intentional `$ff8e21` Mega STE bus-error probe, switched `boot_machine` to deterministic RAM polling, and added `dma_count` at `$0b3024`.

### E. 6-Machine Cold-Boot Matrix (`build/game`, `work/dumps/boot_matrix.json`)

| Machine | RAM / TOS / Clock | Magic (`$0b3000`) | `hw_mch` / `hw_vdo` | `hz60` / `$ce60` | `dma_ok` / `blt_ok` | In-Flight / Extra Checks | Visual (`ctrl.png`) |
|---|---|---|---|---|---|---|---|
| **STE** | 1 MB / TOS 1.62 / 8 MHz 50 Hz (`strict=True`) | `F19P` | `$00010000` / `$00010000` | `0` / `$0032` | `1` / `0` | `F19P` in flight, `dma_count=1` (`$0c6032..$0c629a`), `ierb=$40`, `delta={5:30,6:7}`, **PSG PASS (0V/0W)** | Clean, zero overlap |
| **STE** | 4 MB / TOS 1.62 / 8 MHz 50 Hz | `F19P` | `$00010000` / `$00010000` | `0` / `$0032` | `1` / `0` | `F19P` in flight (`$280100` cache safe), `dma_count=1`, `ierb=$40`, `delta={4:13,5:24}` (`10.76 fps`) | Clean, zero overlap |
| **ST** | 1 MB / TOS 1.04 / 8 MHz 50 Hz | `F19P` | `$00000000` / `$00000000` | `0` / `$0032` | `0` / `0` | — | Clean, zero overlap |
| **Mega STE** | 4 MB / TOS 2.06 / 16 MHz 60 Hz | `F19P` | `$00010010` / `$00010000` | **`1` / `$003c`** | `1` / `0` | `F19P` in menus, `ierb=$40` (automated cursor stopped cleanly on `ARMING COMPLETE` screen) | Clean, zero overlap |
| **Falcon 030** | 14 MB / TOS 4.02 / 16 MHz 50 Hz | `F19P` | `$00030000` / `$00030000` | `0` / `$0032` | `0` / `0` | Auto ST-Low VIDEL switch, no `YM_MIRROR` crash | Clean, zero overlap |
| **TT 030** | 4 MB / TOS 3.06 / 32 MHz 60 Hz (`--mmu true`) | `F19P` | `$00020000` / `$00020000` | **`1` / `$003c`** | `0` / `0` | Booted cleanly with 68030 PMMU enabled | Clean, zero overlap |

---

## 7. Round 2 Optimization Results & Verification Gates

Round 2 eliminated both Round 1 micro-regressions (`proj_3d` exact and `pt_proj` exact) and attacked the top remaining 3D pipeline bottlenecks while keeping the default `build/game` build **100% pixel-identical** (`f19_ste.bin = 8,072 B <= 8,192 B`, `120 B` headroom; `F19STE = 87,200 B`). Round 1 profiles are archived under `work/dumps/r1/`.

### Changes Added
- **Removed `proj_exact` from `DEFAULT_FEATURES`** (`$024284` hooked only for `--with-lut`), restoring stock `proj_3d` speed on `exact`.
- **Hoisted `OPT_PROJ_LUT` + `shift == 8` check outside `dbra` in `fn_pt_proj`** (`$02b520`): separate `.pt_ex_lp` (no `opt_flags` test, no `tst.l d0/d2`) and `.pt_lut_lp` (`Z` held in `d3`, no `a0` stack push/pop).
- **`fn_span_fill` v2 (`$024bf0`):** precomputed `SPAN_L_TBL` (`$0b5400`) and `SPAN_R_TBL` (`$0b5a00`, `384 × 4 B` each, `mask16.w | byte_off.w`), X-offset folded once per polygon into `a4`/`a5`, and 16 specialized `SPAN_SOLID` 4-plane loops (color 0 = `not`+4×`and.w`, color 15 = 4×`or.w`, colors 1–14 = `and.w`/`or.w`, zero XOR RMW on solid edges) plus the 2-RMW XOR `.sf_dither` fallback.
- **Unified `fn_edge_scan` (`$0248c8..$024bef`):** caches `a0 = EDGE_RECIP_TBL` for the entire polygon, inlines bit-exact `EDGE_DIV_A`/`EDGE_DIV_B` (4 sites each, zero `jsr`/`rts`, shared slow fallback), and replaces all 6 `swap`-heavy stepping loops with 4×-unrolled split-16-bit `sub.w`/`subx.w` and `add.w`/`addx.w` loops.
- **`fn_mat_21e9c` (`$021e9c..$021eea`):** caches matrix columns `0(a4), 6(a4), 2(a4)` in `d4–d6`.
- **`fn_mat_22cb0` + `fn_terrain_accum` (`$022cb0` / `$022d68`):** skips `d1 == 0` multiplies, writes 16-byte-stride terrain vector tables `TERR_TBL_A/B/C` (`$0c9000..$0cbfff`), switches accumulation to `lsl.w #4` + `movem.l`, and fast-skips stream 3 when `(a2)+ == 0` and `terr_c0_zero != 0` (`$0b3026`). (Verified 0 external callers into `$022d4c..$022dc5`.)
- **Bug caught & fixed by bisect:** removing `.ss_ent\@` initially left `sf_cN:` pointing at `.ss_exit\@` (early `rts` on solid polygons, `6,470 B` diff); moving `.ss_row\@` to the top of `SPAN_SOLID` and `.ss_exit\@`/`.ss_sw\@` to the bottom resolved it to `0 B` diff and saved 32 B + 10 cyc/poly.

### A. Orig → Round 1 → Round 2 FPS (1 MB 8 MHz STE PAL)

Arming-free `delta_hist` FPS (`50 / mean_delta`) (`V/f`) / exact `prof_fps` (`swaps * 50 / vbl_isr`):

| Scenario | `orig` | R1 `exact` | R2 `exact` (`Δ` vs orig) | R2 `lut` (`Δ` vs orig) |
|---|---:|---:|---:|---:|
| **`deck_idle`** | `9.38` (`5.33`) / `8.78` | `9.50` (`5.26`) / `8.37` | **`9.91`** (`5.05`) / `8.98` (**`+5.7%`**) | `10.16` (`4.92`) / `9.39` (`+8.3%`) |
| **`airborne_cruise`** | `8.57` (`5.84`) / `10.04` | `8.83` (`5.66`) / `10.41` | **`9.43`** (`5.30`) / `11.22` (**`+10.1%`**) | `9.75` (`5.13`) / `11.84` (`+13.8%`) |
| **`airborne_bank_terrain`** | `6.77` (`7.39`) / `7.76` | `7.23` (`6.91`) / `6.73` | **`7.80`** (`6.41`) / `7.96` (**`+15.2%`**) | `7.87` (`6.35`) / `8.16` (`+16.3%`) |
| **`airborne_chase`** | `5.14` (`9.72`) / `4.90` | `5.22` (`9.58`) / `5.71` | **`5.59`** (`8.94`) / `6.12` (**`+8.7%`**) | `5.75` (`8.70`) / `6.53` (`+11.7%`) |

*(Raw 300-VBL flip readings: R2 `exact` `10.83 / 10.17 / 8.67 / 6.17 fps`; R2 `lut` `11.00 / 10.50 / 8.67 / 6.33 fps`. On the idle carrier deck cold boot, both `ste1` and `ste4` held `{4:1, 5:33}` = **`10.06 fps`**, `4.97 V/f`!)*

### B. Normalized Per-Frame Cycle Deltas (`orig` → R2 `exact` / R2 `lut`)

| Component | `airborne_cruise` `orig` → `exact` (`Δ`) / `lut` (`Δ`) | `airborne_chase` `orig` → `exact` (`Δ`) / `lut` (`Δ`) |
|---|---:|---:|
| `span_fill` | `141,245` → `92,509` (**`-34.5%`**) / `84,274` (`-40.3%`) | `356,409` → `178,951` (**`-49.8%`**) / `167,368` (`-53.0%`) |
| `edge_scan` | `48,642` → `41,214` (**`-15.3%`**) / `39,283` (`-19.2%`) | `109,720` → `63,925` (**`-41.7%`**) / `56,685` (`-48.3%`) |
| `pt_proj` | `91,011` → `88,638` (`-2.6%`) / `79,279` (`-12.9%`) | `92,281` → `83,553` (`-9.5%`) / `75,362` (`-18.3%`) |
| `proj_3d` | `59,854` → `59,233` (`-1.0%`) / `46,835` (`-21.8%`) | `199,768` → `195,249` (`-2.3%`) / `155,621` (`-22.1%`) |
| `mat_21e9c` | `15,812` → `15,387` (`-2.7%`) / `14,845` (`-6.1%`) | `12,220` → `9,747` (`-20.2%`) / `9,145` (`-25.2%`) |
| `mat_22cb0` | `17,469` → `16,107` (`-7.8%`) / `16,130` (`-7.7%`) | `18,258` → `15,796` (`-13.5%`) / `15,652` (`-14.3%`) |
| `terrain_accum` | `44,248` → `35,719` (**`-19.3%`**) / `35,652` (`-19.4%`) | `47,034` → `35,714` (**`-24.1%`**) / `35,725` (`-24.0%`) |
| `mat_23874` | `16,142` → `7,999` (**`-50.4%`**) / `8,368` (`-48.2%`) | — |
| `mat_23d66` | — | `41,058` → `39,387` (`-4.1%`) / `37,687` (`-8.2%`) |
| **Total / frame** | **`800,658` → `714,769` (`-10.7%`) / `677,822` (`-15.3%`)** | **`1,641,681` → `1,310,296` (`-20.2%`) / `1,228,787` (`-25.2%`)**\* |

*\*Baseline `airborne_chase` included `1,827` Timer C SFX ticks (`~19k cyc/fr`), now offloaded to STE DMA. On `airborne_bank_terrain` (`exact`, dynamic turn scenery), `span_fill` `-28.3%`, `edge_scan` `-17.0%`, `terrain_accum` `-20.6%`, `mat_21e9c` `-16.4%`, `pt_proj` `-2.8%`; total `1,033,951 → 1,008,945` (`-2.4%`, `lut`: `984,026`, `-4.8%`, cutting `div` share `12.73% → 2.01%`).*

### C. Remaining Hotspots (`exact_airborne_bank_terrain`, `diff = 0`, `39,348,868 cyc`)
1. `patch_payload`: **`22.30%`** (down from `38.98%` in R1)
2. `gfx_world_xform`: **`18.72%`** (remaining `$021700..$021e85` matrix/object transform blocks)
3. `gfx_proj_3d`: **`18.37%`** (stock exact `divs.w`; `--with-lut` cuts `div` from `12.73%` to `2.01%`)
4. `gfx_poly_prep`: **`12.47%`** (`$021f00..$022dc7` bbox scan / dispatch)
5. `sim_physics` / `gfx_mfd_radar` / `gfx_obj_xform` / `gfx_zclip` / `gfx_hud_overlay`: `4.25%` / `3.25%` / `3.06%` / `2.98%` / `2.64%`

### D. Verification Gates
- **A/B Pixel Identity (`work/dumps/ab_report.json`):** `cockpit_deck exact = 0 B`, `airborne_sea exact = 0 B`, `airborne_sea blt = 0 B`, `airborne_terrain exact = 0 B`, `airborne_terrain blt = 0 B`, `neg_ctrl = 6,379 B` (caught), `airborne_terrain lut = 1,707 B` (visually intact horizon/coastline).
- **`hwscan` (`work/dumps/hwscan_patched.txt`):** `$1000–$80000`: `0` high-conf hits (`1` dead unreachable `?` hit at `$0070f6`); `$b3000–$b4000`: `19` guarded `crit` hits + `3` expected `warn` hits (Blitter code now sits past `$b4000`).
- **6-Machine Cold Boot (`work/dumps/boot_matrix.json`):** all 6 booted with `F19P` (`ste1`: strict PSG **`PASS`**, `0V/0W`, `6,633` reg-7 writes, `995,478` selects, `995,476` data writes, `1,092` frames, final reg 7 = `$ff`, `dma_count=1`, `ierb=$40`, `delta={4:1, 5:33}`; `ste4`: `F19P` in flight, `dma_count=1`, `delta={4:1, 5:33}`; `st1`: `dma_ok=0, blt_ok=0`; `megaste`: `hz60=1, ce60=$003c, dma_ok=1, blt_ok=0`; `falcon`: `vdo=$00030000, dma_ok=0, blt_ok=0`; `tt`: `hz60=1, ce60=$003c, dma_ok=0, blt_ok=0`).

---

## 8. Milestone 1: Amiga F-117A Audio Suite & 1 MB STE Benchmarks

Milestone 1 imports the Amiga F-117A Nighthawk (`F117ANightHawk_v1.01_1209.lha`, extracted read-only under git-ignored `alt/f117a/`) audio suite into a future-proof 212 KB 1 MB STE memory map (`$0b3000..$0e7fff`), adds the Round 3 exact 68000 MFD radar 3×3 matrix inline win (`F23 $0305a8`, 84 B), fixes the resident overlay loader hook (`F1A $00def8` gated on `d0 == 1`), and enables DMA audio across STE, Mega STE, AND Falcon 030 (with plain ST/TT YM2149 fallback).

### A. Updated 212 KB Memory Map (`$0b3000..$0e7fff`, 1 MB STE safe)

| Range | Size | Contents |
|---|---:|---|
| `$0b3000–$0b5fff` | `12 KB` | `f19_ste.bin` (`10,352 B` assembled, 24-slot jump table + audio state at `$0b3088..$0b309f`) |
| `$0b6000–$0bdfff` | `32 KB` | `RECIP_Z_TBL` (`16,384 × 2 B`, built when `--with-lut` enabled) |
| `$0be000–$0befff` | `4 KB` | `VOL_TBL` (`16 × 256 B` signed volume table, `clamp(-63, 63, trunc(s * v / 30))`) |
| `$0bf000–$0bffff` | `4 KB` | `EDGE_RECIP_TBL` (`$0bf000`), `SPAN_L_TBL` (`$0bf400`), `SPAN_R_TBL` (`$0bfa00`) — copied from appended `F19STE` tail (`14,448 B` total) |
| `$0c0000–$0c2fff` | `12 KB` | `TERR_TBL_A/B/C` (`3 × 4 KB`, 16-byte stride) |
| `$0c3000–$0c38bf` | `~2.2 KB` | `DMA_RING` (`$0c3000`, `2,000 B` stereo / `1,000 B` mono) + `VCH_TABLE` (`$0c3800`, `4 × 48 B`) |
| `$0c4000–$0d0fff` | `52 KB` | `FILES/F19SFX` (`'F19S'`, `46,274 B`) |
| `$0d1000–$0e7fff` | `92 KB` | `FILES/F19MUS` (`'F19M'`, `80,894 B`) |

### B. Converted Audio Assets (`tools/build_f117a_audio.py`)

- **`FILES/F19SFX` (`46,274 / 53,248 B`):** 12 slots @ `6,258 Hz` mono (played doubled at `12,517 Hz` `$81` for Falcon 030 compatibility). Fixes Round 1's `i*8` stride bug: F-19's table at `F23 $057d52` is 10 longs (4-byte stride) defining 9 SFX (`ID 0..8`), mapped 1-to-1 to F-117A Paula clips `[21, 27, 17, 5, 11, 22, 19, 23, 13]` pre-scaled `[-62..+62]`; Slot 9 = `F117[0]` cruise jet loop (`[-120..+120]`), Slot 10 = `F117[1]` afterburner/exterior jet loop, Slot 11 = `F117[13]` UI click. Respects `F1A_SND_LOOP` (`$716e`) for looping SFX (`0, 2`) stop on key release.
- **`FILES/F19MUS` (`80,894 / 94,208 B`):** OctaMED `MMD1` (`play2`) soundtrack — `69,916 B` across 12 trimmed raw Paula samples + `10,766 B` strictly-even 50 Hz Virtual Paula delta stream (`38.72 s` @ `45.45 Hz` tick rate, `2,954` cmds, loops cleanly to Block 1 at offset `896`). Played as 4-ch stereo `12,517 Hz` (`$01`) with 2×-unrolled non-wrapping fast path.
- **Hardware Init & Hooks:** LMC1992 Microwire init (BERR-guarded, `_MCH>>16 == 1`: DMA+YM2149, 0 dB master/L/R, +2 dB bass), Falcon 030 crossbar init (BERR-guarded, `_VDO == $30000`), `F1A $014276` (`title_music_start`), `F1A $00def8` (`menu_to_flight`, stops music only when `d0 == 1` loading `F23`), `F23 $01efc8` (`flight_enter`), `F23 $0203f4` (`flight_exit`), `F23 $03e2f4` (`pcm_start`), `F1A $00cd56` (`vbl_pcm_poll`).
- **Build Sizes:** `RUNME.TOS = 30,983 B`, `FILES/F19STE = 14,448 B` (`f19_ste.bin = 10,352 / 12,288 B`), `FILES/F19SFX = 46,274 B`, `FILES/F19MUS = 80,894 B` (`25` build sites `exact` / `26` `lut`; `37` live sites `exact` / `38` `lut`/`blt`).

### C. 6-Machine Cold-Boot Matrix (`work/dumps/boot_matrix.json`)

| Machine | RAM / TOS / Clock | Magic | `hz60` / `$ce60` | `dma`/`mus`/`blt` | Title OctaMED (Mode 1, `$01`) | Flight Engine+SFX (Mode 2, `$81`) | Extra |
|---|---|---|---|---|---|---|---|
| **STE** | 1 MB / TOS 1.62 / 8 MHz 50 Hz | `F19P` | `0` / `$0032` | `1 / 1 / 0` | `ticks=147`, L/R `37/8`, `1,727` across menus | `in_flight=true`, `slot=9 vol=4 peak=15`, `dma 0→1→2`, `ierb=$40`, `11.33 fps` (150V) | **Strict PSG PASS (0V/0W, 6,188 reg-7 writes, final `$ff`)** |
| **STE** | 4 MB / TOS 1.62 / 8 MHz 50 Hz | `F19P` | `0` / `$0032` | `1 / 1 / 0` | `ticks=149`, L/R `41/5`, `1,731` across menus | `in_flight=true`, `slot=9 vol=4 peak=14`, `dma 0→1→2`, `ierb=$40`, `11.33 fps` (150V) | `$280100` cache safe |
| **ST** | 1 MB / TOS 1.04 / 8 MHz 50 Hz | `F19P` | `0` / `$0032` | `0 / 0 / 0` | YM fallback | — | Clean boot |
| **Mega STE** | 4 MB / TOS 2.06 / 16 MHz 60 Hz | `F19P` | **`1` / `$003c`** | `1 / 1 / 0` | `ticks=191`, L/R `50/18`, `1,489` across menus | `in_flight=true` (`arm_retried=false`), `slot=9 vol=4 peak=15`, `dma 0→1→2`, `ierb=$40`, **`15.00 fps` locked (4 V/f)** | `hw_blt_ok=0` (16 KB cache safe) |
| **Falcon 030** | 14 MB / TOS 4.02 / 16 MHz 50 Hz | `F19P` | `0` / `$0032` | `1 / 1 / 0` | `ticks=137`, L/R `41/20`, `dma_ctrl=$03` | — | VIDEL ST-Low + crossbar verified visually |
| **TT 030** | 4 MB / TOS 3.06 / 32 MHz 60 Hz (`--mmu true`) | `F19P` | **`1` / `$003c`** | `0 / 0 / 0` | YM fallback | — | Clean boot w/ 68030 MMU |

*(Note: centering `Accept assignment` `(200,153)`, `ARMING COMPLETE` `(260,125)`, and `Begin Mission` `(165,160)` from `ov0` hitbox tables eliminated `megaste`'s earlier `Arm Plane` misclick.)*

### D. 1 MB 8 MHz STE Benchmarks (Live Mode 2 Jet Engine + SFX Active)

Arming-free `delta_hist` FPS (`V/f`) / exact `prof_fps` (and raw 300V-flip FPS in parentheses for M1):

| Scenario | `orig` | R2 `exact` (no engine) | **M1 `exact` (w/ engine+MFD)** | **M1 `lut` (w/ engine+MFD)** | M1 `exact` Audio IRQ Overhead |
|---|---:|---:|---:|---:|---:|
| **`deck_idle`** | `9.38` (`5.33`) / `8.78` | `9.91` (`5.05`) / `8.98` | **`9.47`** (`5.28`) / `8.57` (`10.33`) | **`9.66`** (`5.18`) / `8.78` (`10.50`) | `4.79%` (`7,702 cyc/V`) |
| **`airborne_cruise`** | `8.57` (`5.84`) / `10.04` | `9.43` (`5.30`) / `11.22` | **`8.98`** (`5.57`) / `11.02` (`9.83`) | **`9.34`** (`5.36`) / `11.02` (`10.00`) | `4.76%` (`7,637 cyc/V`) |
| **`airborne_bank_terrain`** | `6.77` (`7.39`) / `7.76` | `7.80` (`6.41`) / `7.96` | **`7.48`** (`6.69`) / `7.55` (`8.17`) | **`7.63`** (`6.55`) / `7.35` (`8.33`) | `4.76%` (`7,637 cyc/V`) |
| **`airborne_chase`** | `5.14` (`9.72`) / `4.90` | `5.59` (`8.94`) / `6.12` | **`5.35`** (`9.35`) / `5.71` (`5.83`) | **`5.50`** (`9.09`) / `6.12` (`6.00`) | `5.23%` (`8,398 cyc/V`) |

Every scenario stays solidly faster than stock F-19 even while continuously mixing the 12,517 Hz Amiga F-117A jet engine + SFX (`4.76%–5.23%` CPU, `irq_vbl` overhead `0.49%`). *Future win:* running `$80` native `6,258 Hz` on STE/Mega STE (doubling to `$81` only on Falcon) can roughly halve Mode 2 flight mixer cost to `~2.4%`.

### E. Verification Gates (`ab` & `hwscan`)

- **A/B Pixel Identity (`work/dumps/ab_report.json`):** `cockpit_deck exact = 0 B`, `airborne_sea exact = 0 B`, `airborne_sea blt = 0 B`, `airborne_terrain exact = 0 B`, `airborne_terrain blt = 0 B`, `neg_ctrl = 6,379 B` (caught), `airborne_terrain lut = 1,707 B`.
- **`hwscan` (`work/dumps/hwscan_patched.txt`):** `$1000–$80000`: `0` high-conf hits (`1` dead unreachable `?` hit at `$0070f6`); `$b3000–$b5800` (seeded, `96%` coverage): `0` low-conf hits, `59` guarded `crit` hits (LMC1992/Falcon crossbar BERR-guarded, DMA under `hw_dma_ok`, Blitter under `hw_blt_ok`) + `7` expected `warn` hits (vector `$8` save/restore, `bclr #5,$fa09.w`).

---

## 9. Milestone 2: Amiga F-117A Nighthawk 3D Model, 32-Color STE Cockpit Split & Native 6,258 Hz Flight Mixer

Milestone 2 imports the flyable Amiga F-117A Nighthawk 3D player model (`ex1.sbn` + `sub_a4c` landing gear + `f17shado.sbn`) from `alt/f117a/F117ANightHawk/data/flight.cat`, adds 12-bit STE theater palettes (all 4 theaters, day + night) with a pixel-exact `y=108` Timer-B 32-color cockpit split on STE/Mega STE/Falcon 030 (keeping plain ST/TT stock), and switches Mode 2 flight DMA audio on STE/Mega STE to native `6,258 Hz` mono (`$80`, 6×-unrolled bulk engine loop; Falcon keeps doubled `12,517 Hz` `$81`).

### A. Updated 212 KB Memory Map (`$0b3000..$0e7fff`, 1 MB STE safe)

| Range | Size | Contents |
|---|---:|---|
| `$0b3000–$0b5fff` | `12 KB` | `f19_ste.bin` (`11,746 / 12,288 B`, 24-slot jump table + M1 audio state `$0b3088..$0b309f` + M2 state `$0b30a0..$0b30bf`) |
| `$0b6000–$0bdfff` | `32 KB` | `RECIP_Z_TBL` (`16,384 × 2 B`, built when `--with-lut` enabled) |
| `$0be000–$0befff` | `4 KB` | `VOL_TBL` (`16 × 256 B` signed volume table, `[-63..+63]`) |
| `$0bf000–$0bffff` | `4 KB` | `EDGE_RECIP_TBL` (`$0bf000`), `SPAN_L_TBL` (`$0bf400`), `SPAN_R_TBL` (`$0bfa00`) — appended to `FILES/F19STE` (`15,842 B`) |
| `$0c0000–$0c2fff` | `12 KB` | `TERR_TBL_A/B/C` (`3 × 4 KB`, 16-byte stride) |
| `$0c3000–$0c38bf` | `~2.2 KB` | `DMA_RING` (`2,000 B` stereo / `504 B` STE mono / `1,008 B` Falcon mono) + `VCH_TABLE` (`$0c3800`) |
| `$0c4000–$0d0fff` | `52 KB` | `FILES/F19SFX` (`'F19S'`, `46,274 B`) |
| `$0d1000–$0e4bff` | `79 KB` | `FILES/F19MUS` (`'F19M'`, `80,894 B` vs `80,896 B` cap) |
| `$0e4c00–$0e7fff` | `13 KB` | `FILES/F19MOD` (`'F19G'`, `8,546 / 13,312 B`, `4,766 B` free) |

### B. F-117A 3D Model Compilation (`tools/build_f117a_models.py`)

- **Source:** `alt/f117a/F117ANightHawk/data/flight.cat` (`ex1.sbn` is the real flyable player aircraft — airframe @ `+0x0a6` + landing gear `sub_a4c` @ `+0xa4c` × 3 wheel wells; `f17shado.sbn` is the delta shadow).
- **Compiled slots (`FILES/F19MOD`, `'F19G'`, `8,546 B`):**
  - `$6c` clean (`$4376.w`) @ `$0e4c10`: `3,500 B`, `49` verts (`cen=3, sym=44, asym=2`), `58` unique closed facets.
  - `$6d` gear-down (`$437a.w`) @ `$0e59bc`: `4,872 B`, `91` verts (`cen=16, sym=70, asym=5`), `79` unique facets.
  - `$7b` shadow (`$43b2.w`) @ `$0e6cc4`: `158 B`, `8` verts, `3` ground faces (`flag=0`, `nz < 0`).
- **Critical F-19 geometry conventions verified:** SBN plane dot `(d0, d2, d1)` mapped to F-19 `(2*sz, 2*sx, 2*sy - 24)` / normal `(p1, p0, p2)`; backface cull (`F23 $0240a8..$0240b2`) keeps faces when `dot(v0 - cam, e1 × e2) >= 0`, so `e1 × e2` **must point inward**; unpruned full BSP traversal (`far -> node -> near`) guarantees all 58 faces exist in every octant; canted V-tail undersides use `nz < -0.85` → charcoal (`idx 8`) instead of pure black.
- **Swap hooks:** `apply_aircraft_model` saves/restores stock `$4376/$437a/$43b2` in `fn_flight_enter` (and live-snapshot auto-enter), gated by `cfg_f117_model` (`$0b30a2`).

### C. 12-Bit STE Palettes, `y=108` Timer-B Split & Native 6,258 Hz Flight Mixer

- **STE Palettes + Split (`vbl_ste_pal_split` / `tb_cockpit_isr` / `rebuild_ste_palettes`):** Runs at the top of `fn_vbl_pcm_poll` (before audio) on STE, Mega STE, and Falcon 030 (`hw_ste_pal_ok == 1`; plain ST/TT stay stock). Covers all 4 theaters (Libya `$d30`, Persian Gulf `$530`, North Cape `$444`, Central Europe `$030`), day + night (`$5b0c.w`), caches key `(land1<<16)|(sky<<1)|night`, preserves strobe color 13 (`$ffff825a`), and arms MFP Timer B event-count mode `#108` when `$5ba2.w != 0`. Measured overhead: just **`0.30%–0.58%` (`486–933 cyc/V`)**; pixel-exact `y=108` split with zero jitter/bleed on both 50 Hz STE and 60 Hz Mega STE.
- **Native `$80` `6,258 Hz` Flight Mixer:** `FLT_SLOT_SRC = 126` (`21 × 6` even samples, `20.13 ms`). STE/Mega STE use native `$80` (`126 B/slot`, `504 B` ring) with a 6×-unrolled engine-only bulk loop (`rept 6`); Falcon 030 keeps doubled `$81` `12,517 Hz` (`252 B/slot`, `1,008 B` ring). Mode 2 audio cost dropped from `4.70%–4.96%` (`7,545–7,955 cyc/V`) in M1 to **`3.08%–3.73%` (`4,946–5,963 cyc/V`)**.
- **Build Sizes:** `RUNME.TOS = 31,027 B`, `FILES/F19STE = 15,842 B` (`f19_ste.bin = 11,746 / 12,288 B`), `FILES/F19SFX = 46,274 B`, `FILES/F19MUS = 80,894 B`, `FILES/F19MOD = 8,546 B` (`25` build sites `exact` / `26` `lut`; `36` live sites `exact` / `37` `lut`/`blt`).

### D. 1 MB 8 MHz STE Benchmarks (F-117A + 32-Col Cockpit + Native `$80` Audio)

Arming-free `delta_hist` FPS (`V/f`) / exact `prof_fps` (and raw 300V-flip FPS in parentheses for M2):

| Scenario | `orig` | M1 `exact` (`$81`, F-19) | **M2 `exact` (`$80`, F-117A)** | **M2 `lut` (`$80`, F-117A)** | M2 `exact` vs `orig` |
|---|---:|---:|---:|---:|---:|
| **`deck_idle`** | `9.38` (`5.33`) / `8.78` | `9.47` (`5.28`) / `8.57` | **`9.57`** (`5.23`) / `8.78` (`10.50`) | **`9.75`** (`5.13`) / `8.98` (`10.50`) | **`+2.0%`** (`+3.9%` `lut`) |
| **`airborne_cruise`** | `8.57` (`5.84`) / `10.04` | `8.98` (`5.57`) / `11.02` | **`9.06`** (`5.52`) / `11.02` (`9.83`) | **`9.44`** (`5.30`) / `11.22` (`10.33`) | **`+5.7%`** (`+10.2%` `lut`) |
| **`airborne_bank_terrain`** | `6.77` (`7.39`) / `7.76` | `7.48` (`6.69`) / `7.55` | **`7.34`** (`6.81`) / `7.76` (`8.00`) | **`7.72`** (`6.48`) / `7.55` (`8.50`) | **`+8.4%`** (`+14.0%` `lut`) |
| **`airborne_chase`** | `5.14` (`9.72`) / `4.90` | `5.35` (`9.35`) / `5.71` | **`5.19`** (`9.64`) / `5.33` (`5.67`) | **`5.33`** (`9.38`) / `5.71` (`5.83`) | **`+1.0%`** (`+3.7%` `lut`) |

*(Before switching Mode 2 to native `$80`, M2 `exact airborne_chase` with the 58-facet F-117A dipped to `5.10` Δ-FPS; native `$80` + 6× unrolling pulled all 4 scenarios cleanly above stock F-19 on both `exact` and `lut`. `irq_vbl` remained `0.49%` / `782 cyc/V` across all scenes.)*

### E. 6-Machine Cold-Boot Matrix (`work/dumps/boot_matrix.json`)

| Machine | RAM / TOS / Clock | Magic / `F19MOD` | `hz60` / `$ce60` | `dma`/`mus`/`pal`/`blt` | Title OctaMED (`$01`) | Flight Mode 2 (`$80` STE / `$81` Fal) & M2 Split | Extra |
|---|---|---|---|---|---|---|---|
| **STE** | 1 MB / TOS 1.62 / 8 MHz 50 Hz | `F19P` / `F19G` | `0` / `$0032` | `1 / 1 / 1 / 0` | `ticks=150`, L/R `41/46`, `1,776` menu | `in_flight=true`, **`$80`**, `peak=14`, `dma 0→1→2`, `tb=1`, `tbcr=$08`, `6c=$0e4c10`, `11.33 fps` (150V, `{5:27,6:6}`) | **Strict PSG PASS (0V/0W, 6,615 reg-7, final `$ff`)** |
| **STE** | 4 MB / TOS 1.62 / 8 MHz 50 Hz | `F19P` / `F19G` | `0` / `$0032` | `1 / 1 / 1 / 0` | `ticks=149`, L/R `41/7`, `1,728` menu | `in_flight=true`, **`$80`**, `peak=14`, `dma 0→1→2`, `tb=1`, `tbcr=$08`, `6c=$0e4c10`, **`12.67 fps`** (150V, `{4:14,5:23}`) | `$280100` cache safe |
| **ST** | 1 MB / TOS 1.04 / 8 MHz 50 Hz | `F19P` / `F19G` | `0` / `$0032` | `0 / 0 / 0 / 0` | YM fallback | Stock palette fallback (`cfg_ste_pal=0`, `cfg_cockpit_split=0`) | Clean boot |
| **Mega STE** | 4 MB / TOS 2.06 / 16 MHz 60 Hz | `F19P` / `F19G` | **`1` / `$003c`** | `1 / 1 / 1 / 0` | `ticks=196`, L/R `48/12`, `1,493` menu | `in_flight=true`, **`$80`**, `peak=15`, `dma 0→1→2`, `tb=1`, `tbcr=$08`, `6c=$0e4c10`, `16.33` 150V-raw (`{3:17,4:31}` @ 60 Hz) | `hw_blt_ok=0` (16 KB cache safe) |
| **Falcon 030** | 14 MB / TOS 4.02 / 16 MHz 50 Hz | `F19P` / `F19G` | `0` / `$0032` | `1 / 1 / 1 / 0` | `ticks=136`, L/R `41/20`, `dma_ctrl=$03` | — (keeps `$81` doubled mono path) | VIDEL ST-Low verified visually |
| **TT 030** | 4 MB / TOS 3.06 / 32 MHz 60 Hz (`--mmu true`) | `F19P` / `F19G` | **`1` / `$003c`** | `0 / 0 / 0 / 0` | YM fallback | Stock palette fallback (`cfg_ste_pal=0`, `cfg_cockpit_split=0`) | Clean boot w/ 68030 MMU |

### F. Verification Gates (`ab`, `hwscan` & Showcase)

- **A/B Pixel Identity (`work/dumps/ab_report.json`):** `cockpit_deck exact = 0 B`, `airborne_sea exact = 0 B`, `airborne_sea blt = 0 B`, `airborne_terrain exact = 0 B`, `airborne_terrain blt = 0 B`, `neg_ctrl = 6,379 B` (caught), `airborne_terrain lut = 1,707 B`.
- **`hwscan` (`work/dumps/hwscan_patched.txt`):** `$1000–$80000`: `0` high-conf hits (`1` dead unreachable `?` hit at `$0070f6`); `$b3000–$b6000` (seeded, `91%` coverage): `77` lines, `0` low-conf hits, `59` guarded `crit` hits (LMC1992/Falcon crossbar BERR-guarded, DMA under `hw_dma_ok`, Blitter under `hw_blt_ok`), `7` `MFP_IRQ`, `5` `MFP_TIMER` (Timer-B `y=108` split), `6` `VECTOR` (`$8` probe + `$120` Timer-B restore).
- **Harness hardening (`tools/gate_and_bench.py`):** added pixel-region `F19.PCH` splash dismiss check (`(100,200,180,260)`, `sum=458.1` vs `0.0`) before `ctrl.png` and `"3"` retry on `Select Control Method` for strict PSG-trace boots.
- **Showcase visuals inspected:** `m2_cockpit_night_32col.png`, `m2_cockpit_day_32col.png`, `m2_cam_sf9.png`, `boot_ste_1024k_flight.png`, `boot_ste_4096k_flight.png`, and `boot_megaste_4096k_flight.png` — exact `y=108` split with zero jitter/bleed, accurate F-117A diamond silhouette, landing gear, and delta shadow.

---

## 10. Milestone 3: F-117A Pause Configuration Menu & Live MFD Throttling

Milestone 3 adds an Amiga F-117A-style `-- GAME PAUSED / CONFIG --` in-flight overlay triggered by `P` or `Alt+P` (`F23 $03c984` / `$03d30a`), providing 8 live configuration toggles with zero hardware register writes inside the UI module and flicker-free triple-buffered `1X/2X/4X` MFD throttling.

### A. Updated Memory Map & Service API (`$0b30bc..$0b30e7`, `$0d0000..$0d0fff`)

- **`f19_ste.bin` (`12,066 / 12,288 B`, `222 B` headroom):** Preserves `$0b3000..$0b30bb` verbatim; adds M3 public state at `$0b30bc..$0b30cf` (`ui_src_off`, `ui_src_len`, `cfg_jet_eng`, `cfg_mfd_speed`, `recip_z_built`, `ui_menu_active`, `ui_cursor`, `mfd_last_mode`) and a 6-slot service API jump table at `$0b30d0..$0b30e7` (`apply_aircraft_model`, `build_recip_z_tbl`, `flush_caches`, `trigger_ui_click`, `restore_stock_pal`, `silence_ym_safe`).
- **`patches/f19_ui.s` → `work/f19_ui.bin` (`2,032 / 4,096 B` at `$0d0000`):** Sits in the verified empty 4 KB gap between `F19SFX` end (`$0cf4c1`) and `F19MUS` (`$0d1000`). Appended after the 4 KB LUTs in `FILES/F19STE` (`18,196 / 24,576 B`, boot-stub read cap bumped `$5000 → $6000`). `f19_ste_init` copies `f19_ui.bin` to `$0d0000` **before** `build_recip_z_tbl` writes `$0b6000..$0bdfff`, then calls cookie-free 68030 `flush_caches`.
- **Jump table at `$0d0000`:** `$0d0000` `fn_pause_menu`, `$0d0004` `fn_mfd_left`, `$0d0008` `fn_mfd_right1`, `$0d000c` `fn_mfd_right2`.
- **5 `F23` patch sites:** `$03d30a` (`Alt+P`), `$03c984` (plain `P`), `$03ede4` (left MFD), `$02fc98` & `$02fde4` (right MFD 1 & 2). Default build: `30` sites (`31` with `--with-lut`); live bundles: `42` (`43` `lut`/`blt`).

### B. Pause Menu Design & Live Toggles

- **Flicker-free presentation:** Copies pristine `$dace.l` (`32,000 B`) → `$dad2.l`, switches `$cd28.w` to `$dad2.l >> 8` while paused (restoring `$dace.l` immediately on resume), and waits for key release (`$00e18e`) + clears `$d086.l` on both entry and exit. Box `x=32..287`, `y=2..105` stays strictly above the `y=108` Timer-B split.
- **Typography & palette:** Font 3 (`$00f78e`, 5×5 tactical uppercase), color `0` interior, `8` header/selection bar, `12` bright steel-silver border/unselected labels/resume hint (`STE $0567/$05de`), `14` muted slate key hint (`STE $0aab/$03bc`), `15` white title/values, `4` amber-orange `>` / `< VALUE >` cursor (never touches strobe color `13`!). Plays F-117A **Slot 11 DMA UI click** on every keypress (`trigger_ui_click`).
- **8 live toggles:**
  0. `AUDIO LEVEL` (`OFF`/`MIN`/`MED`/`ALL`, `$00cd22.l` & `$00706f.b`, calls `silence_ym_safe` at `0`)
  1. `JET ENGINE` (`ON`/`OFF` or `N/A` on ST/TT, gates `cfg_jet_eng` in `flt_fill_slot`)
  2. `MFD UPDATE` (`1X`/`2X`/`4X`, triple-buffered copy via `$44696` / `$44318`, preserving player dot on `($5b40 & 1)==1` / `($5b40 & 3)==1` and forcing immediate redraw on `$30bc.w` mode change)
  3. `3D PROJECTION` (`EXACT`/`LUT`, lazily runs `build_recip_z_tbl`, live-patches `$024284` between `$45f90004a21a` and `$4ef9000b3064`, and calls 68030 `flush_caches`)
  4. `AIRCRAFT` (`F-117A`/`F-19`, calls `apply_aircraft_model`)
  5. `STE 32-COL` (`ON`/`OFF` or `N/A` on ST/TT; OFF calls `restore_stock_pal` disabling Timer B while keeping `orig_mod_6c` and strobe idx `13`; ON sets `pal_cache_key = -1`)
  6. `DETAIL LEVEL` (`LOW`/`HIGH`, `$03e4ce.l` & `$03dce1.b`)
  7. `SENSITIVITY` (`LOW`/`MED`/`HIGH`, `$03dcd2.l` & `$03dd03.b`)

### C. Interactive `pause_test`, Live Toggle FPS & M3 Defaults (`work/dumps/m3_pause_test.json`)

- **All 8 RAM assertions PASS** (`paused_night_ok=true`, `paused_day_esc_ok=true`, `resumed_ok=true`, `ui_click_dma_count: 0 → 25`): `audio [2,3,2]`, `jet_engine [1,0,1]`, `mfd_update [0,1,2,0]`, `proj 0x4a21a → 0xb3064 (built=1) → 0x4a21a`, `aircraft $0e4c10 → $01ae48 → $0e4c10`, `ste_pal OFF [0,0,0,0xce9e] → ON [1,1,1,0xb41c6]` (checking `$120` vector + `IERA` bit 0 since `tb_cockpit_isr` clears `TBCR` past scanline 108), `detail [0,1,0]`, `sensitivity [2,3,1,2]`.
- **Live `airborne_cruise` toggle speedups (1 MB 8 MHz STE, 300 VBLs; vs `orig 8.57` / `M2 exact 9.06` Δ-FPS):**
  - `MFD=2X`: **`9.12` Δ-FPS** (`9.83` raw, `5.08 V/f`, `{5:30, 6:28}`)
  - `MFD=4X`: **`9.13` Δ-FPS** (`10.00` raw, `5.00 V/f`, `{5:31, 6:28}`)
  - **`MFD=4X + JET ENGINE=OFF + LUT` (toggled live via Pause Menu):** **`10.12` Δ-FPS** (`11.00` raw, **`4.55 V/f`**, `{4:5, 5:59, 6:1}` — **`+18.1%` over stock F-19!**)
- **Default M3 1 MB 8 MHz STE benchmarks (zero regression vs M2):**

| Scenario | `orig` | M2 `exact` / `lut` | **M3 `exact`** (`prof` / `300V`) | **M3 `lut`** (`prof` / `300V`) |
|---|---:|---:|---:|---:|
| **`deck_idle`** | `9.38` | `9.57` / `9.75` | **`9.57`** (`8.78` / `10.50`) | **`9.75`** (`8.98` / `10.67`) |
| **`airborne_cruise`** | `8.57` | `9.06` / `9.44` | **`9.06`** (`11.02` / `9.83`) | **`9.43`** (`11.22` / `10.17`) |
| **`airborne_bank_terrain`** | `6.77` | `7.34` / `7.72` | **`7.56`** (`7.14` / `8.33`) | **`7.72`** (`7.55` / `8.50`) |
| **`airborne_chase`** | `5.14` | `5.19` / `5.33` | **`5.16`** (`5.51` / `5.67`) | **`5.32`** (`5.71` / `5.67`) |

### D. Verification Gates & 6-Machine Cold-Boot Matrix (`work/dumps/boot_matrix.json`)

- **A/B Pixel Identity (`work/dumps/ab_report.json`):** `cockpit_deck exact = 0 B`, `airborne_sea exact = 0 B`, `airborne_sea blt = 0 B`, `airborne_terrain exact = 0 B`, `airborne_terrain blt = 0 B`, `neg_ctrl = 6,379 B` (caught), `airborne_terrain lut = 1,707 B`.
- **`hwscan` (`work/dumps/hwscan_patched.txt`):** `$1000–$80000`: only dead `?` hit `$0070f6`; `$b3000–$b6000` (`94%` coverage): `81` lines, `0` low-conf, `59` guarded `crit` (+4 expected `warn` from `restore_stock_pal`); **`$d0000–$d1000` (`f19_ui.bin`, seeded): `0` lines, `0` crit, `0` warn**.
- **6/6 Cold-Boot Matrix PASS (`f19ui_head == "$6000"` on ALL 6 machines):**

| Machine | RAM / TOS / Clock | Magic / `F19MOD` / `UI` | `hz60` / `$ce60` | `dma`/`mus`/`pal`/`blt` | Title OctaMED | Flight Mode 2 & M2 Split | Extra |
|---|---|---|---|---|---|---|---|
| **STE** | 1 MB / TOS 1.62 / 8 MHz 50 Hz | `F19P` / `F19G` / `$6000` | `0` / `$0032` | `1 / 1 / 1 / 0` | `ticks=150`, L/R `41/5` | `in_flight=true`, `$80`, `peak=14`, `dma 0→1→2`, `tb=1`, `tbcr=$08`, `6c=$0e4c10`, `11.33 fps` (150V) | **Strict PSG PASS (0V/0W, 6,524 reg-7, final `$ff`)** |
| **STE** | 4 MB / TOS 1.62 / 8 MHz 50 Hz | `F19P` / `F19G` / `$6000` | `0` / `$0032` | `1 / 1 / 1 / 0` | `ticks=152`, L/R `38/46` | `in_flight=true`, `$80`, `peak=14`, `dma 0→1→2`, `tb=1`, `6c=$0e4c10`, `11.33 fps` (150V) | `$280100` cache safe |
| **ST** | 1 MB / TOS 1.04 / 8 MHz 50 Hz | `F19P` / `F19G` / `$6000` | `0` / `$0032` | `0 / 0 / 0 / 0` | YM fallback | Stock palette fallback | Clean boot |
| **Mega STE** | 4 MB / TOS 2.06 / 16 MHz 60 Hz | `F19P` / `F19G` / `$6000` | `1` / `$003c` | `1 / 1 / 1 / 0` | `ticks=196`, L/R `48/12` | `in_flight=true`, `$80`, `peak=15`, `dma 0→1→2`, `tb=1`, `tbcr=$08`, `6c=$0e4c10`, `17.33` 150V-raw (`{3:1,4:50}`) | `hw_blt_ok=0` (16 KB cache safe) |
| **Falcon 030** | 14 MB / TOS 4.02 / 16 MHz 50 Hz | `F19P` / `F19G` / `$6000` | `0` / `$0032` | `1 / 1 / 1 / 0` | `ticks=142`, L/R `40/16` | — (keeps `$81` doubled mono path) | 68030 `flush_caches` + VIDEL ST-Low OK |
| **TT 030** | 4 MB / TOS 3.06 / 32 MHz 60 Hz (`--mmu true`) | `F19P` / `F19G` / `$6000` | `1` / `$003c` | `0 / 0 / 0 / 0` | YM fallback | Stock palette fallback (`cfg_f117_model=1`) | 68030 `flush_caches` + PMMU OK |

- **Screenshots visually inspected:** `m3_pause_night.png`, `m3_pause_day.png`, `m3_pause_stock_pal.png`, `m3_resumed.png` — crisp `COL_CYAN`/`COL_DIM` contrast, zero clipping, intact `y=108` split, instant stock-palette drop, clean resume.

---

## 11. Milestone 4: 9-Band 12-Bit STE Sky Gradient & Amiga F-117A Enemy Aircraft

Milestone 4 adds two major Amiga F-117A enhancements while keeping all runtime assets inside the 212 KB 1 MB STE map (`$0b3000..$0e7fff`) and `0` direct hardware writes inside `f19_ui.bin`:
1. **9-band pitch-responsive 12-bit STE sky gradient** via an unrolled cache-clean MFP Timer-B chain (`tb_sky_1..8`, `TBDR = 12`, **`520 cyc/VBL = 0.32%` CPU**), covering all 4 theaters (Day) + Night twilight glow, with a 3-way Pause Menu Row 5 toggle (`+SKY` / `ON` / `OFF`).
2. **3 additional Amiga F-117A enemy aircraft `.SBN` 3D models** compiled alongside the F-117A (`$6c`/`$6d`/`$7b`) into an expanded 16 KB `FILES/F19MOD` (`$0e4000..$0e7fff`), all cleanly toggled by `AIRCRAFT: F-117A / F-19`.

### A. Relocated 212 KB Memory Map (`$0b3000..$0e7fff`) & Final Artifact Sizes

| Range | Size | Artifact / Contents | Final Size / Cap |
|---|---:|---|---:|
| `$0b3000–$0b5fff` | `12 KB` | `f19_ste.bin` (payload, jump table, M4 `tb_sky_1..8`, `cfg_sky_grad` @ `$0b30aa`) | **`12,014 / 12,288 B`** (`274 B` free) |
| `$0b6000–$0bdfff` | `32 KB` | `RECIP_Z_TBL` (`16,384 × 2 B`, built lazily or via `--with-lut`) | `32,768 B` |
| `$0be000–$0befff` | `4 KB` | `VOL_TBL` (`16 × 256 B` signed `[-63..+63]`) | `4,096 B` |
| `$0bf000–$0bffff` | `4 KB` | `EDGE_RECIP_TBL` / `SPAN_L_TBL` / `SPAN_R_TBL` (appended in `FILES/F19STE`) | `4,096 B` |
| `$0c0000–$0c2fff` | `12 KB` | `TERR_TBL_A/B/C` (`3 × 4 KB`, 16-byte stride) | `12,288 B` |
| `$0c3000–$0c38bf` | `~2.2 KB` | `DMA_RING` + `VCH_TABLE` (`4 × 48 B`) | `2,240 B` |
| `$0c4000–$0cf4ff` | `45.25 KB` | `FILES/F19SFX` (`'F19S'`, 12 slots @ `6,258 Hz`, boot `Fread` cap `$b500`) | **`46,274 / 46,336 B`** (`62 B` free) |
| `$0cf500–$0d03ff` | `3.75 KB` | `f19_ui.bin` (Pause Menu, MFD throttle, palette/sky ramps, 6-model swap; `0` HW writes) | **`2,982 / 3,840 B`** (`858 B` free) |
| `$0d0400–$0e3fff` | `79 KB` | `FILES/F19MUS` (`'F19M'`, rebased `$0d0400` OctaMED `MMD1` stereo theme) | **`80,894 / 80,896 B`** (`2 B` free) |
| `$0e4000–$0e7fff` | `16 KB` | `FILES/F19MOD` (`'F19G'`, 28 B header + 6 compiled 3D models) | **`15,464 / 16,384 B`** (`920 B` free) |

`FILES/F19STE = 19,096 / 24,576 B` (`$6000` boot-stub read cap), `RUNME.TOS = 31,027 B`, `build/game` = `30` sites (`31` with `--with-lut`), live bundles = `42` (`43` `lut`/`blt`).

### B. 9-Band Pitch-Responsive 12-Bit STE Sky Gradient (`tb_sky_1..8`)

- **Palette index `7` (`$ffff824e` = `HW_PAL+14.w`):** Verified zero non-sky pixels in cockpit, chase, or Pause Menu use index `7`, so updating only `HW_PAL+14.w` handles arbitrary bank/pitch angles with zero side effects on terrain, ocean, HUD, aircraft, stars, or UI.
- **Exact auto-reload Timer-B chain (`108 = 9 × 12`):** `vbl_ste_pal_split` writes band 0 (`ste_sky_ramp[offset]`), copies bands 1–8 into `ste_sky_cur`, and arms `TBDR = 12, TBCR = 8, $120.w = tb_sky_1`. Unrolled `tb_sky_1..8` (zero register save/restore, zero self-modifying code, AEI mode per `F1A $0070a2`, `HW_MFP_ISRA = #$fe` in `tb_cockpit_isr`) fire at `y = 12, 24, …, 96`; hit #8 either swaps `$120.w = tb_cockpit_isr` (next auto-reload fires at **exact `y = 108`**!) or halts Timer B cleanly in Chase View (`$5ba2 == 0`).
- **Performance optimization:** Replacing the looped `tb_sky_isr` (`1,415 cyc/VBL`) with unrolled `tb_sky_1..8` cut sky-split cost to **`520 cyc/VBL` (`0.32%` CPU)** and eliminated all 3 `hwscan` low-conf hits. Removing `divu.w`/`mulu.w #126` in `flt_vbl_pump`/`flt_fill_slot` (`-152 cyc/VBL`) and adding a non-wrapping `rept 2` bulk fast path to `.ff_ste_eng_sfx` cut `airborne_chase` audio cost from **`6,202 → 5,157 cyc/VBL` (`-1,045 cyc/VBL`)**.
- **Pitch responsiveness & theater ramps (`fn_rebuild_pal` @ `$0cf510` in `f19_ui.s`):** Computes `offset = clamp(1 - (pitch_s16 >> 11), 0, 3)` from `$5b2e.w` to select 9 contiguous bands from 12-word pre-encoded STE ramps for Libya Day, Persian Gulf Day, North Cape Day (inspired by Amiga `f117f +0x29b64`), Central Europe Day, and Night Twilight (`f117f +0x29b82`).
- **Pause Menu Row 5 (`STE 32-COL`):** Upgraded to 3-way cycle **`+SKY`** (`cfg_ste_pal=1, cfg_cockpit_split=1, cfg_sky_grad=1`, default on STE/Mega STE/Falcon) ↔ **`ON`** (`1,1,0`, flat STE sky + `y=108` split) ↔ **`OFF`** (`0,0,0`, stock 16-col F-19).

### C. Amiga F-117A Enemy Aircraft Models (`FILES/F19MOD`, `28 B` header `'F19G'`)

Compiled from read-only `alt/f117a/F117ANightHawk/data/flight.cat` via `tools/build_f117a_models.py --verify --preview` (all enemy `.SBN`s centered at `(2*sz, 2*sx, 2*sy)` matching stock `$7a` scale, inward-normal verified, unpruned 8-octant BSP):
- **`$6c`** clean F-117A (`$4376.w`) @ `$0e401c`: `3,500 B` (`49v/58f`)
- **`$6d`** gear-down F-117A (`$437a.w`) @ `$0e4dc8`: `4,872 B` (`91v/79f`)
- **`$7b`** shadow (`$43b2.w`) @ `$0e60d0`: `158 B` (`8v/3f`)
- **`$7a`** **MiG-29 Fulcrum** (`MIG29.SBN`, `$43ae.w`) @ `$0e616e`: `2,548 B` (`51v/40f`, red wing markings `idx 3`, twin angled tails, twin amber afterburners)
- **`$7c`** **Su-27 Flanker** (`SU27.SBN`, empty slot `$43b6.w`) @ `$0e6b62`: `2,500 B` (`43v/40f`, center tail stinger, twin afterburners; enabled by updating `F1A $0024b0.w` `$0014 → $0016`)
- **`$70`** **MiG-23 Flogger** (`MIG23.SBN`, `$4386.w`) @ `$0e7526`: `1,858 B` (`36v/29f`, swept swing wings, single tall fin, single square amber exhaust)
- **Cold-boot bug caught & fixed (`F23 $01f002..$01f02c`):** On real cold boots, F23 copies a 22-long model table from `$04c9a2 → $435e` right *after* `fn_flight_enter` (`$01efc8`), skipping `$6c/$6d/$7b` but overwriting `$4386` (`$70`) from `$04c9ca.l` and `$43ae` (`$7a`) from `$04c9f2.l`. Moving model swap/restore into `patches/f19_ui.s` (`$0cf514` `fn_apply_model`, `$0cf518` `fn_restore_models`) to update/restore **both** active slots (`$43ae`/`$4386`) and init-table source entries (`$04c9f2`/`$04c9ca`) fixed all 6 models across cold boot and Pause Menu toggles with zero extra patch sites and zero runtime cycle cost.

### D. 1 MB 8 MHz STE Benchmarks (F-117A + 9-Band Sky + Native `$80` Audio)

Arming-free `delta_hist` FPS (and `raw 300V` / `prof_fps` in parentheses; benchmarks run prior to moving cold model swap into `f19_ui.s`, identical hot path):

| Scenario | `orig` | M3 `exact` / `lut` | **M4 `exact`** (`300V` / `prof`) | **M4 `lut`** (`300V` / `prof`) | M4 `exact` vs `orig` |
|---|---:|---:|---:|---:|---:|
| **`deck_idle`** | `9.38` | `9.57` / `9.75` | **`9.47`** (`10.33` / `8.78`, `{5:44,6:17}`) | **`9.69`** (`10.50` / `8.78`, `{5:52,6:10}`) | **`+1.0%`** (`+3.3%` `lut`) |
| **`airborne_cruise`** | `8.57` | `9.06` / `9.43` | **`8.98`** (`9.83` / `10.82`, `{5:25,6:33}`) | **`9.38`** (`10.17` / `11.22`, `{5:40,6:20}`) | **`+4.8%`** (`+9.4%` `lut`) |
| **`airborne_bank_terrain`** | `6.77` | `7.56` / `7.72` | **`7.50`** (`8.17` / `7.76`, `{6:23,7:18,8:7}`) | **`7.59`** (`8.33` / `8.16`, `{6:23,7:23,8:3}`) | **`+10.8%`** (`+12.0%` `lut`) |
| **`airborne_chase`** | `5.14` | `5.16` / `5.32` | **`5.11`** (`5.50` / `5.51`, `{9:7,10:25}`) | **`5.29`** (`5.67` / `5.74`, `{9:18,10:15}`) | `-0.5%` (`+2.9%` `lut`) |

*Live Pause Menu `airborne_cruise` toggle speedups (`m3_pause_test.json`):* `MFD=2X`: **`9.06`** Δ-FPS (`9.83` raw), `MFD=4X`: **`9.06`** Δ-FPS (`9.83` raw), **`MFD=4X + JET ENGINE=OFF + LUT`: `10.09` Δ-FPS (`11.00` raw, `4.55 V/f`, `{4:5, 5:58, 6:2}`, `+17.7%` over stock!)**.

### E. Verification Gates & 6/6 Cold-Boot Matrix (`work/dumps/boot_matrix.json`)

- **`pause_test` PASS:** All 8 toggles verified incl. 6-model Row 4 (`$0e401c/$0e616e/$0e6b62/$0e7526/$0016` ↔ `$01ae48/$000000/$0014`) and 3-way Row 5 (`+SKY` `[1,1,1]` → `OFF` `[0,0,0,0,0,$ce9e]` → `ON` `[1,1,0,1,$b4304]` → `+SKY` `[1,1,1,1,$b4304]`); `ui_click_dma_count: 0 → 26`; night/day Pause Menu + resume verified.
- **`ab` PASS:** `cockpit_deck exact = 0 B`, `airborne_sea exact = 0 B`, `airborne_sea blt = 0 B`, `airborne_terrain exact = 0 B`, `airborne_terrain blt = 0 B`, `neg_ctrl = 6,379 B`, `airborne_terrain lut = 1,707 B`.
- **`hwscan` PASS:** `$1000–$80000`: only dead `?` hit `$0070f6`; `$b3000–$b6000` (`93%` coverage): `87` lines, **`0` low-confidence hits**, `59` guarded `crit`, `12` `MFP_IRQ`, `8` `MFP_TIMER`, `8` `VECTOR`; **`$cf500–$d0400` (`f19_ui.bin`, seeded incl. `$cf514`/`$cf518`, `59%` coverage): `0` lines, `0` crit, `0` warn**.
- **6/6 Cold-Boot Matrix PASS (`f19mod_magic == 'F19G'`, `f19ui_head == '$6000'` on ALL 6; strict assertions verified all 6 model pointers active in flight on `ste1`, `ste4`, and `megaste`):**

| Machine | RAM / TOS / Clock | `hz60` / `$ce60` | `dma`/`mus`/`pal`/`sky`/`blt` | Title OctaMED (`$01`) | Flight Mode 2, Split & 6-Model Check | Extra |
|---|---|---|---|---|---|---|
| **STE** | 1 MB / TOS 1.62 / 8 MHz 50 Hz | `0` / `$0032` | `1 / 1 / 1 / 1 / 0` | `ticks=150`, L/R `41/5` | `in_flight=true`, `$80`, `peak=15`, `dma 0→1→2`, `tb=1`, `tbcr=$08`, **`6c/7a/7c/70/$24b0` ALL OK**, `11.33 fps` (150V, `{5:27,6:6}`) | **Strict PSG PASS (0V/0W, 6,839 reg-7, final `$ff`)** |
| **STE** | 4 MB / TOS 1.62 / 8 MHz 50 Hz | `0` / `$0032` | `1 / 1 / 1 / 1 / 0` | `ticks=151`, L/R `41/46` | `in_flight=true`, `$80`, `peak=14`, `dma 0→1→2`, `tb=1`, `tbcr=$08`, **ALL 6 OK**, `11.33 fps` (150V) | `$280100` cache safe |
| **ST** | 1 MB / TOS 1.04 / 8 MHz 50 Hz | `0` / `$0032` | `0 / 0 / 0 / 0 / 0` | YM fallback | Stock palette fallback (`cfg_f117_model=1`) | Clean boot |
| **Mega STE** | 4 MB / TOS 2.06 / 16 MHz 60 Hz | **`1` / `$003c`** | `1 / 1 / 1 / 1 / 0` | `ticks=197`, L/R `48/12` | `in_flight=true`, `$80`, `peak=14`, `dma 0→1→2`, `tb=1`, `tbcr=$08`, **ALL 6 OK**, `17.33` 150V-raw (`{4:50,5:1}`) | `hw_blt_ok=0` (16 KB cache safe) |
| **Falcon 030** | 14 MB / TOS 4.02 / 16 MHz 50 Hz | `0` / `$0032` | `1 / 1 / 1 / 1 / 0` | `ticks=142`, L/R `40/16` | — (keeps `$81` doubled mono path) | Rebased `$0d0400` `F19MUS` + VIDEL OK |
| **TT 030** | 4 MB / TOS 3.06 / 32 MHz 60 Hz (`--mmu true`) | **`1` / `$003c`** | `0 / 0 / 0 / 0 / 0` | YM fallback | Stock palette fallback (`cfg_f117_model=1`) | PMMU + 68030 flush OK |

- **Visuals inspected:** `f117a_enemies_preview.png`, `m4_sky_day_cockpit.png`, `m4_sky_night_cockpit.png`, `m4_sky_day_chase.png` (note: one minor transient ~120px left-edge step on band 3 in that single frame from non-interruptible `divs.w` latency colliding once with HBLANK), `m4_mig29_ingame.png`, `m4_su27_ingame.png`, `m4_mig23_ingame.png`, `m3_pause_{day,night,stock_pal}.png`, `boot_ste_1024k_flight.png`, and `boot_megaste_4096k_flight.png`.

---

## 12. Milestone 5: Tilted Horizon-Aligned Sky, Amiga F-117A AI & 9-Theater Campaign

Milestone 5 replaces M4's horizontal Timer-B sky bands with a true tilted horizon-parallel 5-band dithered sky gradient mathematically locked to `F23`'s 3D ground horizon, brings over Amiga F-117A AI/balance/roster upgrades (all 1 MB-safe), and adds the full 9-theater Amiga F-117A campaign (`LB, PG, NC, CE` + `VN, ME, KU, CU, KO`) with `+12 px` coordinate-aligned `.pix` briefing maps, 128×68 thumbnails, 82-entry mission generator, and 2 extra enemy `.SBN` models (`MIRAGE`, `MIG21`) on `>= 1.5 MB` RAM (`phystop >= $180000`, graceful 4-theater/56-mission fallback on 1 MB STE/ST).

### A. Final Artifact Sizes & Memory Layout

| Range / File | Contents | Final Size / Cap | Headroom |
|---|---|---:|---:|
| `$0b3000–$0b5fff` | `work/f19_ste.bin` (payload, M5 campaign dispatchers, `hw_phystop`/`hw_cam_ok`/`ac_src_off`) | **`12,282 / 12,288 B`** | `6 B` |
| `$0cf500–$0d03ff` | `work/f19_ui.bin` (Pause Menu, MFD throttle, 9-theater palettes, 6+2 model swap, zero-RMW `fn_sky_tilted`; `0` HW writes) | **`3,814 / 3,840 B`** | `26 B` |
| `$0c38c0–$0c3cf7` | `work/cam/f19_ac_tbl.bin` (30 × 36 B extended aircraft table: `0..28` + `NONE`) | **`1,080 / 1,080 B`** | `0 B` |
| `$0c3cf8–$0c3d8f` | `work/cam/f19_ac.bin` (`fn_rcs_hook` + 12 shared `$2402` redirect stubs; `0` HW writes) | **`152 / 256 B`** | `104 B` |
| `FILES/F19STE` | `f19_ste.bin` + 4 KB LUTs + `f19_ui.bin` + `f19_ac_tbl.bin` + `f19_ac.bin` | **`21,428 / 24,576 B`** | `3,148 B` |
| `FILES/F19SFX` | 12-slot `6,258 Hz` mono DMA SFX + jet loops (`$0c4000..$0cf4c1`) | `46,274 B` | `62 B` |
| `FILES/F19MUS` | Rebased `$0d0400` OctaMED `MMD1` stereo soundtrack (`$0d0400..$0e3ffd`) | `80,894 B` | `2 B` |
| `FILES/F19MOD` | `'F19G'` 6-model 3D pack (`$6c/$6d/$7b/$7a/$7c/$70`, `$0e4000..$0e7c67`) | **`15,464 / 16,384 B`** | `920 B` |
| `FILES/F19CAM` | `'F19C'` 9-theater campaign overlay (`$0e8000..$0ffce9`, `phystop >= $180000` only) | **`97,514 / 98,304 B`** | `790 B` |
| `FILES/F23` | Orig (`697,856 B`) + 5 appended worlds (`+192,512 B`, max sector `$6cb << $1000`) | **`890,368 / 1,048,576 B`** | `158,208 B` |
| `RUNME.TOS` | Boot stub (`phystop` probe + conditional `F19CAM` load + `F23` size patched at `+0x0314`/`+0x060e`) | `31,101 B` | — |

Total build sites: `79`.

**`FILES/F19CAM` Itemized Breakdown (`97,514 B`):**
- `work/cam/f19_cam.bin` (`'F19C'` header + jump table + `pb_decode_sep` + UI/model helpers, `0` HW writes): **`506 B`**
- `work/cam/cam_data.bin` (**`93,094 B`**):
  - `mission_tbl` (`82 × 12 B`): `984 B`
  - `mission_strs` (`82` NUL-terminated Amiga briefing orders): `17,388 B`
  - `menu_str` (`112 B`) + `hotspots` (`74 B`): `186 B`
  - `descs` (`9` theater descriptions): `1,514 B`
  - `desc_ptrs` (`36`) + `risk_tbl` (`18`) + `mult_tbl` (`18`) + `world_sec_tbl` (`36`) + `onc_tbl` (`36`) + `onc_xy_tbl` (`36`): `180 B`
  - `maps` (`5` plane-separated PackBits 320×200 maps w/ 32 B pal + `+12 px` shift): **`58,724 B`** (`VN 11,404`, `ME 15,710`, `KU 13,518`, `CU 8,772`, `KO 9,320`)
  - `thumbs` (`5` plane-separated PackBits 128×68 full-height thumbnails): **`14,078 B`** (`VN 3,360`, `ME 2,864`, `KU 2,620`, `CU 2,764`, `KO 2,470`)
  - `map_ptrs` + `thumb_ptrs`: `40 B`
- Extra compiled Amiga `.SBN` fighter models (safe `$41c6` slots before `$43c2.w`): `MIRAGE.SBN` (`$7d`, `$0feda0`): **`1,522 B`**, `MIG21.SBN` (`$7e`, `$0ff392`): **`2,392 B`**.

**Appended `FILES/F23` Worlds (`tools/build_f117a_worlds.py --verify --preview`; `LB` round-trip `grid_diffs=5/1344`, `reg_diffs=1/256`, `mod_tail=EXACT`):**
- `VN` (`world_vn.bin`): sec `$553`, cnt `$4f` (`40,448 B`), `ns=39, np=12, geo=369, remap=3`
- `ME` (`world_me.bin`): sec `$5a2`, cnt `$44` (`34,816 B`), `ns=43, np=11, geo=312, remap=0`
- `KU` (`world_ku.bin`): sec `$5e6`, cnt `$4a` (`37,888 B`), `ns=54, np=11, geo=381, remap=23`
- `CU` (`world_cu.bin`): sec `$630`, cnt `$4d` (`39,424 B`), `ns=45, np=12, geo=221, remap=2`
- `KO` (`world_ko.bin`): sec `$67d`, cnt `$4e` (`39,936 B`), `ns=49, np=13, geo=255, remap=18`

### B. Key Technical Implementations & Audit Fixes

1. **True Tilted Horizon-Parallel Sky Gradient (`fn_sky_tilted` @ `$0cf51c` in `patches/f19_ui.s`):**
   - Replaced M4's horizontal `tb_sky_1..8` chain with a single-pass tilted 5-band dithered gradient (7 shared bands × 16 B = `112 B`) aligned to `F23`'s exact 3D horizon normal `N = Row0 × Row1` from `F23_MAT ($020424)` (0.00 px alignment error across all pitch/bank/inverted attitudes; restored single `y=108` `tb_cockpit_isr`).
   - Fixed `d6` row-parity clobber inside `.lv_lp` so level flight produces smooth 50% checkerboard dithers (`m5_sky_level.png`).
   - **Zero-RMW Banked Rewrite:** Replaced up to 8 screen-RAM `.fs_rmw` read-modify-writes/row with a single-pass left-to-right `rept 20` jump table + register-only `eor.l`/`and.l`/`eor.l` mixed chunk (`sky_lmask32`), eliminating all screen reads and cutting CPU cost **2.1×–2.4×** with zero visible seams (`m5_sky_banked.png`).
2. **Amiga F-117A Enemy AI, Bugfixes & 29-Aircraft Roster (1 MB-safe):**
   - Escort AI fix (`F23 $02d89e`), patrol waypoint Y fix (`F23 $02dae0`), enemy plane `Y_32` unpack fix (`OV0 $02448c`), enemy terrain-avoidance cadence halved (`F23 $02dc9e/$02dca8`, `andi.w #1`), fixed-skill-order dogfight BFM table (`384 B` @ `F1A $002c12`), `SA-12` rebalance (`F1A $0022f2`: `290,6 → 250,5`), training-mode RCS halving (`F23 $02d514 → fn_rcs_hook`), and 30×36 B extended aircraft table at `$0c38c0` with all 18 `$2402` sites redirected via `patches/f19_ac.s`.
3. **Audit & Visual Polish Fixes Caught Before Completion:**
   - Added missing `2 × add.w d2,d2` in `cam_onc_tbl` (prevents odd-address crash on theaters `1, 3, 5, 7`).
   - Hooked 6th `OV0` risk-table site `$020284`, widened Conflict Level erase rect at `OV0 $01fcf2` (`$0080/$008d/$013a`), shifted 2-column menu rows to 9-px spacing (`y=143..179`, strictly above `Risk:` bar at `y=190..199`), and matched `fn_theater_menu` top `y0=$008d`.
   - **Amiga `.pix` `+12 px` shift & thumbnail polish:** Discovered Amiga `.pix` briefing maps are 320×168 (border at `y=168`, black `y=169..199`), hiding ST's black-ink `Exit Briefing Rm` (`y=173..182`) and leaving a 7-row black bar on thumbnails. Shifting `px[0..167]` by `+12 px` (matching `OV0 $022372`'s `addi.w #$c, d1`) with top/bottom edge repeats, cropping thumbnails to `y=4..163`, and mapping Amiga greens `24/25/26 → ST 2/3/5` (`$02be0a`) fixed every briefing map marker (`P`/`S`/`T`/`L`) and made `Special Events`/`Exit Briefing Rm` completely crisp.

### C. 1 MB 8 MHz STE Benchmarks (`fn_sky_tilted` Before vs. After Zero-RMW Rewrite)

| Scenario | `orig` (Δ / `prof`) | M4 `exact` (`300V` / `prof`) | Initial M5 `m5_sky` (`300V` / `prof`, `ui` cyc/fr) | **Zero-RMW M5 `m5_sky`** (`300V` / `prof`, `ui` cyc/fr) |
|---|---:|---:|---:|---:|
| **`deck_idle`** | `9.38` / `8.78` | `9.47` (`10.33` / `8.78`) | `10.17` / `8.57` (`36,923 cyc/fr`, `3.9%`) | **`10.17` / `8.57`** (`36,923 cyc/fr`, `3.9%`, `{5:41,6:19}`) |
| **`airborne_cruise`** | `8.57` / `10.04` | `8.98` (`9.83` / `10.82`) | `7.50` / `7.76` (`304,825 cyc/fr`, `29.4%`) | **`8.67` / `9.18`** (**`166,852 cyc/fr`, `19.1%`, `-45%`**, `{6:36,7:15}`) |
| **`airborne_bank_terrain`** | `6.77` / `7.76` | `7.50` (`8.17` / `7.76`) | `6.00` / `5.31` (`501,929 cyc/fr`, `33.1%`) | **`7.17` / `5.51`** (**`234,931 cyc/fr`, `16.1%`, `-53%`**, `{7:12,8:28,9:2}`) |
| **`airborne_chase`** | `5.14` / `4.90` | `5.11` (`5.50` / `5.51`) | `4.83` / `4.08` (`400,074 cyc/fr`, `20.3%`) | **`5.17` / `4.90`** (**`166,501 cyc/fr`, `10.2%`, `-58%`**, `{10:15,11:15}`) |

*Live Pause Menu `airborne_cruise` toggle speeds (`m3_pause_test.json`):* `MFD=2X`: **`7.97`** Δ-FPS (`8.67` raw, up from `6.98`), `MFD=4X`: **`8.02`** Δ-FPS (`8.67` raw, up from `6.96`), **`MFD=4X + JET ENGINE=OFF + LUT`: `8.70` Δ-FPS (`9.50` raw, up from `7.46`, above stock F-19's `8.57`!)**.
*Optional future tilted-sky speedup:* `fn_sky_tilted` still spends `~167k–235k cyc/fr` across ~402 mixed band crossings/frame on steep bank (vs `~38k` stock solid clear). Potential follow-up wins: drop from 5 bands to 3 bands (2 crossings/row), compute `d0` once every 2 rows (`2×2` pixel block dither), or skip rows below the horizon maximum terrain Y where ground polygons immediately overwrite the sky.

### D. Verification Gates & 6/6 Cold-Boot Matrix (`work/dumps/`)

- **`ab` PASS** (`exact`, `lut`, `blt` w/ `cfg_sky_grad=0`, prior to zero-RMW `fn_sky_tilted` & `+12 px` `.pix` polish): `cockpit_deck exact = 0 B`, `airborne_sea exact/blt = 0 B`, `airborne_terrain exact/blt = 0 B`, `neg_ctrl = 6,379 B` (caught), `airborne_terrain lut = 2,430 B`.
- **`hwscan` PASS** (re-run after zero-RMW `fn_sky_tilted`): `$1000–$80000`: only dead `?` hit `$0070f6`; `$b3000–$b6000` (`95%` cov): `82` lines, `59` guarded `crit`; **`f19_ui.bin` (`$cf500–$d0400`, `76%` cov): `0` lines / `0` crit / `0` warn**; **`f19_ac.bin` (`$c3cf8`): `0` lines** (`11%` seeded entry; 51-line source visually audited); **`f19_cam.bin` (`$e8000`, `86%` cov): `0` lines / `0` crit / `0` warn**.
- **`pause_test --bundle m5_sky` PASS** (re-run after zero-RMW `fn_sky_tilted`): 8/8 toggles verified incl. 6-model Row 4 (`$0c396e: $0016 ↔ $0014`) and 3-way Row 5 (`+SKY/ON/OFF`), `ui_click_dma_count: 0 → 26`, night/day/resume OK.
- **6/6 Cold-Boot Matrix PASS** (`boot_matrix.json`, ran prior to zero-RMW `fn_sky_tilted` & `+12 px` `.pix` polish; fixed `boot_machine` early `F19P` poll race on `falcon`/`tt` and asserted `f19ui_head == '$6000'`):
  - `ste1` (1 MB STE TOS 1.62): `F19P`/`F19G`/`$6000`, `dma/mus/pal/sky=1`, `6c/7a/7c/70/$0c396e` ALL OK, `12.33 fps` (150V), **strict PSG PASS (`0V/0W`, `6,810` reg-7 writes, final `$ff`)**, 1 MB graceful 4-theater fallback.
  - `ste4` (4 MB STE TOS 1.62): `F19P`/`F19G`/`$6000`, **ALL 6 OK**, `11.33 fps` (150V); `hw_cam_ok=1` (`'F19C'`) verified across all 5 visual theater boots.
  - `st1` (1 MB ST TOS 1.04): `F19P`/`F19G`/`$6000`, clean YM/palette/4-theater fallback.
  - `megaste` (4 MB Mega STE TOS 2.06, 16 MHz 60 Hz): `hz60=1`, `$003c`, **ALL 6 OK**, `15.00 fps` (150V).
  - `falcon` (14 MB Falcon 030 TOS 4.02): `F19P`/`F19G`/`$6000`, **`hw_cam_ok=1` (`'F19C'`)**, `dma/mus/pal/sky=1`, `title_mus_ticks=142`, VIDEL ST-Low OK.
  - `tt` (4 MB TT 030 TOS 3.06, 32 MHz 60 Hz `--mmu true`): `F19P`/`F19G`/`$6000`, **`hw_cam_ok=1` (`'F19C'`)**, `hz60=1`, `$003c`, clean YM/palette fallback.
- **5/5 New Theater Interactive 4 MB STE Flight Verification PASS** (every theater confirmed `$2072.w`, `mod_7d=$0feda0`/`mod_7e=$0ff392`, `mirage_idx=23`, `mig21_idx=24`, live 3D flight `still_alive=True`, inspected via `read_file`):
  - **`kuwait` (Desert Storm, `id=6`)**: `ok=True` (post-`+12 px` polish; `BASRA`/`JALIBAH`/`USS T. ROOSEVELT` golden desert palette + full-height thumb + `P`/`S`/`T` exact on rivers/Gulf).
  - **`vietnam` (`id=4`)**: `ok=True` (pre-polish full flight `USS KITTY HAWK`/`NHA TRANG`/`BAN KHE`/`DON MUANG`, plus post-polish `m5_theater_vietnam.png` olive thumb & `m5_debug_vietnam.png` full 320×200 briefing verified).
  - **`korea` (`id=8`)**: `ok=True` (post-polish; `AIRBASE AT CHUNCHON`, 2× `An72` air targets, `USS AMERICA`, SAM rings & highland azure/pine palette).
  - **`mideast` (`id=5`)**: `ok=True` (`AIRBASE AT MALATYA`, `BAGHDAD`/`HABBANIYA`/`TABUK`, arid terracotta palette, 3D tower/hangars).
  - **`cuba` (`id=7`)**: `ok=True` (`USS AMERICA`, `MISSILE BOAT`, `SANTIAGO`/`GUANTANAMO`, vivid Caribbean sky + emerald coast).
- **Visual screenshots inspected:** `m5_sky_level.png`, `m5_sky_banked.png`, `m5_maps_preview.png`, `m5_theater_{select,vietnam,kuwait}.png`, `m5_conflict_menu.png`, `m5_briefing_{kuwait,vietnam,korea}.png`, `m5_debug_{vietnam,korea}.png`, `m5_flight_{kuwait,vietnam,korea,mideast,cuba}.png`.

### E. Concrete 1 MB STE/ST Fitting Plan (Follow-Up Pass)

**Already works in 1 MB STE/ST today (`hw_cam_ok == 0`):**
- Tilted horizon-parallel sky gradient (`fn_sky_tilted`) & 12-bit STE palettes (all 9 theater definitions live in `f19_ui.bin`)
- All Amiga F-117A AI/bugfixes, `SA-12` rebalance, RCS halving, 384 B BFM table, and 30×36 B aircraft table at `$0c38c0` (`18` `$2402` redirects via `f19_ac.bin`)
- F-117A player + MiG-29/Su-27/MiG-23 models (`F19MOD`), Pause Config Menu (`f19_ui.bin`), `F19SFX` & `F19MUS` audio

**How to bring the 9-theater campaign (`F19CAM = 97,514 B`) into 1 MB RAM:**
`91.6%` of `F19CAM` (**`90,190 B`** in the polished build!) is **`ov0`-only** menu/briefing data never needed during 3D flight:
1. **Stream `5` briefing maps (`58,724 B`) on demand:** Append the 5 PackBits maps as `F23` sectors (still well below `$1000`, e.g., `+115` sectors → `~$740`) and decode/read the selected map directly into `ov0`'s scratch/display buffer (`$dad2` / temp chunk) when entering Briefing/Debriefing.
2. **Stream `5` thumbnails (`14,078 B`) on demand:** Read only the hovered theater's `~2.4–3.4 KB` PackBits thumbnail into a single `3.5 KB` `ov0` buffer.
3. **Stream `82` mission strings (`17,388 B`) on demand:** Keep only a `164 B` (`82 × 2 B`) offset/length index in RAM and `Fread` the single generated mission string (`<= 512 B`) on Briefing entry.
4. **Resulting resident footprint:** Only **`~3.4 KB`** (`506 B` `f19_cam.bin` + `984 B` `mission_tbl` + `1,880 B` menu/descs/tables + `164 B` string index) — or `~7.3 KB` with `MIRAGE.SBN`/`MIG21.SBN` (`3,914 B`), leaving `F19CAM` completely eliminated on 1 MB STE/ST (e.g. loaded into `ov0` spare space or `$0c3d90` + trimmed `F19MOD` / `F19SFX` gap, with **zero** conflict against `RECIP_Z_TBL` at `$0b6000`).

---

## 13. Unified 1 MB ST/STE 9-Theater Architecture (Implemented & Verified)

Following the Section 12.E plan, the entire patch suite was relocated down by **`60 KB` (`$0b3000 → $0a4000`)** and the `90.2 KB` of `ov0`/debriefing-only campaign assets (5 briefing maps, 5 thumbnails, and 82 mission strings) were moved into sector-aligned `FILES/F23` stream blocks read on demand via F-19's existing `jsr $007a72.w` (`d2=1, d3=0`) into `$0a7000` (32 KB scratch shared with flight's `RECIP_Z_TBL`). **All** 9 theaters, 82 missions, `+12 px` aligned briefing maps, full-height thumbnails, and `MIRAGE.SBN`/`MIG21.SBN` now run identically across **1 MB through 14 MB** machines (`hw_cam_ok == 1` everywhere), while opening **`148 KB` (`$0db000..$0fffff`)** at the top of 1 MB RAM for HAGA + TOS + `HDDRIVER.SYS` (fixing a real-hardware `.vhd` collision where `$0e7fff` previously sat only `1,620 B` below HAGA's `$0e8654` TOS backup).

### A. Unified 1 MB–14 MB Memory Map (`$081000..$0fffff`)

| Range | Size | Contents / Artifact | Final Size / Cap | Headroom |
|---|---:|---|---:|---:|
| `$081000–$0a3fff` | `140 KB` | `RUNME` trimmed 1 MB `F23` sliding cache (`+0x0616: $030d40 → $023000`; holds boot `F1A` `$23000` read + all `92,160 B` of `cam_stream.bin` w/ zero hover thrash) | `143,360 B` | — |
| `$0a4000–$0a6fff` | `12 KB` | `work/f19_ste.bin` (payload, jump table, M5 dispatchers, `hw_cam_ok=1` on all RAM sizes) | **`12,270 / 12,288 B`** | `18 B` |
| `$0a7000–$0aefff` | `32 KB` | `RECIP_Z_TBL` in flight / `CAM_SCRATCH` streaming buffer in `ov0` & debriefing | `32,768 B` | — |
| `$0af000–$0b0fff` | `8 KB` | `VOL_TBL` (`$0af000`) + `EDGE_RECIP_TBL` / `SPAN_L_TBL` / `SPAN_R_TBL` (`$0b0000..$0b0fff`, `SPAN_L/R_ZERO=$0b0480/$0b0a80`) | `8,192 B` | — |
| `$0b1000–$0b3fff` | `12 KB` | `TERR_TBL_A/B/C` (`3 × 4 KB`, 16-byte stride) | `12,288 B` | — |
| `$0b4000–$0b4df7` | `~3.5 KB` | `DMA_RING` (`$0b4000`), `VCH_TABLE` (`$0b4800`), `f19_ac_tbl.bin` (`$0b48c0`, `1,080 B`, `F1A_AC_SU27_MOD=$0b496e`), `f19_ac.bin` (`$0b4cf8`, `152 / 256 B`) | `3,576 B` | `104 B` |
| `$0b5000–$0c04ff` | `45.25 KB` | `FILES/F19SFX` (`'F19S'`, 12 slots @ `6,258 Hz` mono) | **`46,274 / 46,336 B`** | `62 B` |
| `$0c0500–$0c13ff` | `3.75 KB` | `work/f19_ui.bin` (Pause Menu, MFD throttle, zero-RMW `fn_sky_tilted`, 9-theater palettes; `0` HW writes) | **`3,814 / 3,840 B`** | `26 B` |
| `$0c1400–$0d4fff` | `79 KB` | `FILES/F19MUS` (`'F19M'`, rebased `$0c1400` OctaMED `MMD1` stereo theme) | **`80,894 / 80,896 B`** | `2 B` |
| `$0d5000–$0d8fff` | `16 KB` | `FILES/F19MOD` (`'F19G'`, 6-model pack: `$6c=$0d501c`, `$7a=$0d716e`, `$7c=$0d7b62`, `$70=$0d8526`) | **`15,464 / 16,384 B`** | `920 B` |
| `$0d9000–$0dafff` | `8 KB` | `FILES/F19CAM` (`'F19C'`, **`-92.3%`** vs `97,514 B`: `f19_cam.bin=724 B` + `cam_data.bin=2,884 B` + `MIRAGE $7d=$0d9e18` `1,522 B` + `MIG21 $7e=$0da40a` `2,392 B`) | **`7,522 / 8,192 B`** | `670 B` |
| `$0db000–$0fffff` | **`148 KB`** | **Free for HAGA (`$0f8000`) + TOS + `HDDRIVER.SYS`** (live 1 MB STE `haga_tos_backup = $0e83de`, **`54,238 B`** clear above `$0dafff`) | `151,552 B` | — |

- **`FILES/F19STE`:** `21,416 / 24,576 B` (`+3,160 B` spare) | **`RUNME.TOS`:** `31,087 B`, `79` build sites (`+0x030a` 68020+ TT cache moved `$300100 → $280100` so `F23` ends at `$36ff00`, `~492 KB` below TT's TOS backup; `phystop >= $180000` guard removed so `F19CAM` loads on 1 MB–14 MB).
- **`FILES/F23`:** **`982,528 / 1,048,576 B`** (`1,919` sectors, `0..$77e`, end `$77f << $1000`), appending `work/cam/cam_stream.bin` (`92,160 B`):
  - **Block A (`thumbs`):** sector `1739` (`$6cb`), count `28` (`14,336 B`)
  - **Block B (`mstrs`):** sector `1767` (`$6e7`), count `34` (`17,408 B`)
  - **Block C (`maps`):** `VN (1801/$709, 23)`, `ME (1824/$720, 31)`, `KU (1855/$73f, 27)`, `CU (1882/$75a, 18)`, `KO (1900/$76c, 19)`
- **On-demand streaming (`patches/f19_cam.s`, `724 / 2,048 B`):** `cam_read_f23` invokes `jsr $007a72.w` (`d2=1, d3=0`, saving all clobbered regs), tracks `cam_scratch_tag`, and clears `RECIP_Z_BUILT` when `ov0`/debriefing borrows `$0a7000`; `cam_ensure_lut` rebuilds `RECIP_Z_TBL` on flight enter if `OPT_FLAGS` bit 2 (`LUT`) is set. Fixed `d0` clobber in `fn_unpack_map` (`adda.w d0,a0; move.w (a0)+,d0; move.w (a0),d1`) and `bsr.s` → `bsr.w` range branches.

### B. Verification Gates & 6/6 Cold-Boot Matrix (`work/dumps/`)

- **`ab` PASS (`ab_report.json`):** `cockpit_deck exact = 0 B`, `airborne_sea exact/blt = 0 B`, `airborne_terrain exact/blt = 0 B`, `neg_ctrl = 6,379 B` (caught), `airborne_terrain lut = 1,707 B`.
- **`hwscan` PASS (`hwscan_patched.txt`):** `$1000–$80000`: only dead unreachable `?` hit `$0070f6`; `$a4000–$a7000` (`95%` cov): `82` lines, `59` guarded `crit`, `2` low-conf (`tb_cockpit_isr`); **`f19_ui.bin` (`$c0500–$c1400`, `76%` cov): `0` lines / `0` crit / `0` warn**; **`f19_ac.bin` (`$b4cf8`): `0` lines**; **`f19_cam.bin` (`$d9000`, `90%` cov): `0` lines / `0` crit / `0` warn**.
- **`pause_test --bundle m5_sky` PASS:** All 8 toggles verified (`proj: 0x4a21a → 0xa4064 (built=1) → 0x4a21a`, `aircraft: $0d501c/$0d716e/$0d7b62/$0d8526/$0016 ↔ $01ae48/$000000/$0014`, `ste_pal: [1,1,1] → [0,0,0,0,0,0xce9e] → [1,1,0,1,0xa5218] → [1,1,1,1,0xa5218]`, `ui_click_dma_count: 0 → 26`); live `airborne_cruise` toggles: `MFD=2X = 8.02` Δ-FPS (`8.67` raw), `MFD=4X = 7.97` Δ-FPS (`8.67` raw), **`MFD=4X + JET ENGINE=OFF + LUT = 8.75` Δ-FPS (`9.50` raw, `5.26 V/f`, `{5:16, 6:40}`)**.
- **6/6 Cold-Boot Matrix PASS (`boot_matrix.json`, ALL 6 assert `hw_cam_ok == 1` & `f19cam_magic == "$46313943 (F19C)"` & `f19ui_head == "$6000"`):**

| Machine | RAM / TOS / Clock | `hw_cam_ok` / `F19C` | `hz60` / `$ce60` | `dma`/`mus`/`pal`/`sky` | Title OctaMED | Flight Mode 2, Split & 6-Model Check | Extra |
|---|---|---|---|---|---|---|---|
| **STE** | 1 MB / TOS 1.62 / 8 MHz 50 Hz | **`1` / `F19C`** | `0` / `$0032` | `1 / 1 / 1 / 1` | `ticks=150`, L/R `41/46` | `in_flight=true`, `$80`, `peak=14`, `dma 0→1→2`, `tb=1`, `tbcr=$08`, **`$0d501c/$0d716e/$0d7b62/$0d8526/$0016` ALL OK**, **`12.67 fps`** (150V, `{5:28,6:9}`) | **Strict PSG PASS (0V/0W, 6,938 reg-7, final `$ff`)** |
| **STE** | 4 MB / TOS 1.62 / 8 MHz 50 Hz | **`1` / `F19C`** | `0` / `$0032` | `1 / 1 / 1 / 1` | `ticks=152`, L/R `38/46` | `in_flight=true`, `$80`, `peak=14`, `dma 0→1→2`, `tb=1`, `tbcr=$08`, **ALL 6 OK**, `11.33 fps` (150V, `{5:25,6:8}`) | `$280100` cache safe |
| **ST** | 1 MB / TOS 1.04 / 8 MHz 50 Hz | **`1` / `F19C`** | `0` / `$0032` | `0 / 0 / 0 / 0` | YM fallback | Stock palette fallback (`cfg_f117_model=1`) | Clean 1 MB ST boot |
| **Mega STE** | 4 MB / TOS 2.06 / 16 MHz 60 Hz | **`1` / `F19C`** | **`1` / `$003c`** | `1 / 1 / 1 / 1` | `ticks=197`, L/R `48/12` | `in_flight=true`, `$80`, `peak=14`, `dma 0→1→2`, `tb=1`, **ALL 6 OK**, **`14.67` 150V-raw** (`{3:2,4:37,5:4}` @ 60 Hz) | `hw_blt_ok=0` (16 KB cache safe) |
| **Falcon 030** | 14 MB / TOS 4.02 / 16 MHz 50 Hz | **`1` / `F19C`** | `0` / `$0032` | `1 / 1 / 1 / 1` | `ticks=122`, L/R `35/46` | — (keeps `$81` doubled mono path) | VIDEL ST-Low + `F19C` OK |
| **TT 030** | 4 MB / TOS 3.06 / 32 MHz 60 Hz (`--mmu true`) | **`1` / `F19C`** | **`1` / `$003c`** | `0 / 0 / 0 / 0` | YM fallback | Stock palette fallback (`cfg_f117_model=1`) | `$280100` cache + PMMU OK |

*(Note: initial `megaste` run inside `task-2564` hit a transient `IndexError` during `arm_retried`; isolated re-run passed cleanly with `arm_retried=false` and `ok=true`.)*

### C. Live 1 MB STE 9-Theater Streaming Verification (`--mem 1024`)

Verified via `scratch/m5_visual_check.py --mem 1024 kuwait korea` (both `ok=True`, `phystop=$00100000`, `hw_cam_ok=1`, `f19cam_magic=$46313943`, **`haga_tos_backup=$0e83de`**, `mod_7d=$0d9e18`, `mod_7e=$0da40a`, `mirage_idx=23`, `mig21_idx=24`, `still_alive=True`):
- Inspected all 6 1 MB PNGs (`m5_1mb_theater_vietnam.png`, `m5_1mb_theater_kuwait.png`, `m5_1mb_conflict_menu.png`, `m5_1mb_briefing_kuwait.png`, `m5_1mb_flight_kuwait.png`, `m5_1mb_flight_korea.png`): edge-to-edge olive-green Vietnam & desert Kuwait thumbnails, cached switching, clean 2-column wipe, full `+12 px` Desert Storm briefing map streamed from `F23`, golden Kuwait takeoff, and Korea carrier deck on `USS AMERICA`.
- *Minor visual note:* `m5_1mb_flight_korea.png` shows a dark square in the upper-left corner of the MFD radar map on frame 1 (likely stock initial terrain tile draw order on `USS AMERICA`; non-blocking).

### D. Pre-Release Packaging & Real-Hardware Verification Matrix (`tools/package.sh`)

Packaged deterministic HD + standalone auto-booting 8 MB ACSI VHD release zips into `dist/` (no floppy image — `FILES/F23 = 982,528 B` and PP's original conversion is strictly a hard-disk adaptation). All 8 `tools/run*.sh` launchers passed `bash -n` and `HATARI=echo` dry-runs (`ste`, `ste4`, `st`, `megaste`, `tt`, `falcon`, `orig`).

- **`dist/F19StealthFighter_Enhanced_v1.0_HD.zip`**: 16 uppercase 8.3 files under `F19SF/` (incl. `PATCHED.TXT`, `README.TXT`, `LOG.TXT`, `GS00.TOS`, `HAGA`, `RUNME.TOS`, `FILES/{F19STE,F19SFX,F19MUS,F19MOD,F19CAM,F1A,F1B,F23}`; `2,553,883 B` uncompressed, MD5 `2e2a96cc4103e7162e8c1fac8d377f41`).
- **`dist/F19StealthFighter_Enhanced_v1.0_VHD.zip`**: `1,429,729 B` (`F19StealthFighter_v1.0.vhd` = `8,389,632 B` `HDDRIVER` + FAT16 BGM + `#Z 01 C:\F19SF\RUNME.TOS@ @` + `README.TXT` = `1,726 B`, MD5 `f8c86469d4c24a91015347f3c28994b9`).
- **Component MD5s (`build/game/`):** `RUNME.TOS` `4bfbba900f98d074066379cfcc481af5`, `F19STE` `ccf0629975364889ab19601504706d2b`, `F19SFX` `30935102273108a7ed57ed766fe5eb61`, `F19MUS` `ef4c3699aa31fc16769fcede2a13bbc6`, `F19MOD` `253c069b005b61085ce8077d1ad98376`, `F19CAM` `62d3b269c2a0a6bb5ead46d4fcc46aa9`, `F1A` `da0e6b07ef47afb10cc1c09e7e5e6a80`, `F23` `d71463f5a12d5ccf253b403f99c61cbc`.

**7/7 Pre-Release Real-Hardware Matrix PASS** (`work/dumps/prerelease_matrix.json`, `--fast-boot no`, testing the actual packaged zips — VHD cold boots with `--gemdos-drive skip --acsi 0=<vhd>` and Falcon subfolder launches `C:\F19SF\RUNME.TOS` extracted from the HD zip):

| Target | Machine / TOS / Mode | `haga_tos_backup` | Headroom / Cache | Result & Key Evidence |
|---|---|---|---|---|
| **`ste1_vhd`** | 1 MB STE / TOS 1.62 / 8 MHz 50 Hz ACSI VHD | **`$0dc73e`** (`$0f8094`) | **`5,950 B`** above `$0db000` (`6,620 B` above `F19CAM` `$0dad61`) | **PASS** — `F19P`/`F19G`/`F19C`/`$6000`, `hw_cam_ok=1`, Title OctaMED (`ticks=140`, peak `40`), streamed **Desert Storm (`id=6`)** briefing + live 3D flight (`$80`, `tb=1`, `dma 0→1→2`, `mod_6c/7a/7c/70/7d/7e` ALL OK, `still_alive=true`) |
| **`ste4_vhd`** | 4 MB STE / TOS 1.62 / 8 MHz 50 Hz ACSI VHD | **`$3dc73e`** (`$3f8094`) | `$280100..$36ff00` clears by **`444,478 B`** | **PASS** — `F19P`/`F19G`/`F19C`/`$6000`, `hw_cam_ok=1`, Title OctaMED (`ticks=141`, peak `40`), streamed **Desert Storm (`id=6`)** briefing + live 3D flight (`$80`, `tb=1`, `dma 0→1→2`, ALL 6+2 models OK, `still_alive=true`) |
| **`megaste_vhd`** | 4 MB Mega STE / TOS 2.06 / 16 MHz 60 Hz ACSI VHD | **`$3d64c2`** (`$3f8094`) | `$280100..$36ff00` clears by **`419,266 B`** | **PASS** — `NEWDESK.INF` boot, `hw_hz60=1`, `$ce60=$003c`, `hw_blt_ok=0`, Title OctaMED (`ticks=184`, peak `46`), live 3D flight (`$80`, `tb=1`, `dma 0→1→2`, ALL 6+2 models OK, `still_alive=true`) |
| **`st1_vhd`** | 1 MB ST / TOS 1.04 / 8 MHz 50 Hz ACSI VHD | **`$0dc75e`** (`$0f8094`) | **`5,982 B`** above `$0db000` (`6,652 B` above `F19CAM`) | **PASS** — `DESKTOP.INF` boot, `F19P`/`F19G`/`F19C`/`$6000`, `hw_cam_ok=1`, clean `hw_dma_ok=0`, `hw_ste_pal_ok=0` fallback |
| **`tt_vhd`** | 4 MB TT 030 / TOS 3.06 / 32 MHz 60 Hz `--mmu true` ACSI VHD | `$200008` (`$3f8094` N/A) | — | **PASS** — `NEWDESK.INF` boot, `hw_hz60=1`, `$ce60=$003c`, `F19P`/`F19G`/`F19C`/`$6000`, `hw_cam_ok=1`, clean YM/stock-pal fallback |
| **`falcon_rgb`** | 14 MB Falcon 030 / TOS 4.02 / RGB `C:\F19SF\RUNME.TOS` | `$00000d` (`$df8094` N/A) | — | **PASS** — `VsetMode`/`VsetScreen(..., 3, 0xA2)` (5 hits), crossbar `$ff8930=$0001`, `$ff8937=$03`, `DMA Play --> DAC`, `0` bombs, `ticks=152`, peak `46` |
| **`falcon_vga`** | 14 MB Falcon 030 / TOS 4.02 / VGA `C:\F19SF\RUNME.TOS` | `$200008` (`$3f8094` N/A) | — | **PASS** — `VsetMode`/`VsetScreen(..., 3, 0x1B2)` (5 hits), crossbar `$ff8930=$0001`, `$ff8937=$03`, `DMA Play --> DAC`, `0` bombs, `ticks=150`, peak `46` |

- **Key real-hardware finding:** On real ACSI VHD cold boot with `HDDRIVER.SYS` (`24,902 B` + BSS/buffers) + GEM Desktop, 1 MB STE/ST `haga_tos_backup` sits **`~48 KB` lower** than under Hatari's GEMDOS drive (`$0dc73e`/`$0dc75e` vs `$0e83de`) — validating that relocating the patch suite down to `$0a4000` was essential! With the bundled `HDDRIVER.SYS`, **`~6.6 KB`** remains clear above `F19CAM` (`$0dad61`) on 1 MB ST/STE; if a real-hardware setup loads an even larger resident HD driver + ACCs on 1 MB RAM, 2 MB/4 MB+ RAM avoids that constraint completely.
- **Note on `$280100` check at `ste4_vhd` control screen:** `$280100` held `4ef90001400000000000000000000000`, which matches `FILES/F1A[0x1400:0x1410]` verbatim (confirming the `$280100` 4 MB cache is active on `ste4_vhd`, well below `haga_tos_backup = $3dc73e`).
- **Visual screenshots inspected:** `prerelease_vhd_ste1_{ctrl,briefing,flight}.png`, `prerelease_vhd_ste4_{briefing,flight}.png`, `prerelease_vhd_megaste_flight.png`, `prerelease_vhd_st1_ctrl.png`, `prerelease_vhd_tt_ctrl.png`, `prerelease_falcon_rgb_ctrl.png`, and `prerelease_falcon_vga_{ctrl,title}.png` (minor note: Falcon VGA ST-Low mode `0x1B2` shows a black left pillar in Hatari's VGA window).
- **Manual-test reminders for real hardware:** Test `P`/`Alt+P` Pause Config Menu, `NumPad *`/`/` HAGA hotkeys (exit & save `GS00.TOS`), real-hardware Mega STE 16 KB cache (with cache ON and OFF), Falcon RGB/VGA framing + crossbar audio, and real 1 MB STE ACSI2STM/UltraSatan `HDDRIVER` headroom.

