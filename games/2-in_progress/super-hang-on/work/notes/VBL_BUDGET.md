# Super Hang-On — 1 MB 8 MHz STE VBL Budget Breakdown

Captured live from `originals/Super Hang-On (1988)(Sega).st` in headless Hatari (`--machine ste --memsize 1024 --cpuclock 8 --tos tos/TOS_1_62.img --sound 50066`, PAL 50 Hz = **160,256 cycles/VBL**), mid-race on Africa Stage 1 at 90 km/h (`Up` held, TIME 45, SCORE 4860). Raw dump artifacts are archived locally under `work/dumps/` (`prof.txt`, `ram.bin`, `triage.json`, `gameplay.png`).

---

## 1. Headline Timing Summary

| Metric | Value |
|---|---|
| Profiled cycles | `23,342,748` (`3,041` distinct PCs, all inside `$104c..$6564`, `0.0%` TOS ROM) |
| Effective VBLs (`160,256` cyc/VBL) | `145.66` (`145` VBL ISR calls at `$1a92`) |
| Main-loop frames (`$104c` entries) | `47` (`$1090` hit `48×` — capture started/ended mid-frame) |
| Total cost per frame (`47` frames) | **`496,654` cycles** (**`3.099` VBLs/frame**, **~16.1–16.5 fps**) |
| Excl. main-loop VBL wait (`$107c`) | `482,626` cycles (**`3.012` VBLs/frame**) |
| Fixed interrupt tax (per VBL) | **`29,643` cycles/VBL** (**`18.50%`** of 1 VBL) |
| Pure main-loop CPU work (excl. IRQs & wait) | **`390,757` cycles/frame** (**`2.438` VBLs/frame**) |
| Available main-loop budget at **25 fps (2 VBLs)** | `261,226` cyc/fr → **deficit of ~129.5k cyc/fr (~33%)** |
| Available main-loop budget at **50 fps (1 VBL)** | `130,613` cyc/fr → **deficit of ~260.1k cyc/fr (~67%)** |

At current speed the game sits right on the 3-VBL line (`3.01–3.10` VBLs/frame), occasionally spilling into a 4th VBL (`145 = 43×3 + 4×4`).

---

## 2. Complete Non-Overlapping Cycle Attribution (100.00%, `0` Uncovered)

Every profiled instruction in `prof.txt` is assigned to exactly one bucket (`sum = 23,342,748`, `diff = 0`).

### Fixed Per-VBL Interrupt Overhead (`18.50%` of every VBL)

| Subsystem & Address Range | Total Cycles | % Total | cyc/VBL | cyc/frame | VBL/frame | Notes |
|---|---:|---:|---:|---:|---:|---|
| Timer C: 200 Hz YM2149 music/SFX (`$15b6..$1702`, `$2052..$20b6`, `$2128..$216d`, `$22d4..$2694`) | `2,168,532` | `9.29%` | `14,888` | `46,139` | `0.288` | `582` ISR calls (199.8 Hz); 100 Hz sequencer (`$15d8`, `291×`) + 200 Hz 3-ch envelope loop (`$236a`, `582×`) |
| Timer B: `stop #$2100` hblank sync (`$1ae8`, `$1b10`) | `998,416` | `4.28%` | `6,854` | `21,243` | `0.133` | `2,628` splits (`18.1/VBL`) stalling on hblank for clean palette writes |
| Timer B: ISR work excl. `stop` (`$1ad6..$1b2e`) | `894,856` | `3.83%` | `6,143` | `19,039` | `0.119` | MFP `TBCR`/`TBDR`/`ISRA` handling & table stepping |
| HBL ISR: palette split write (`$1b30..$1b36`) | `216,080` | `0.93%` | `1,483` | `4,597` | `0.029` | `5,402` calls (`37.3/VBL`, ~2 HBLs per split); `move.l d0, $ffff8244.l; rte` |
| VBL ISR: Timer B setup & sync clear (`$1a92..$1ad4`) | `40,020` | `0.17%` | `275` | `851` | `0.005` | `145` calls; clears `$7668` sync flag & arms first Timer B split |
| **Subtotal: Interrupts** | **`4,317,904`** | **`18.50%`** | **`29,643`** | **`91,869`** | **`0.573`** | Leaves `130,613` cyc/VBL for main loop |

### Main-Loop Per-Frame Work (`81.50%` of total)

| Subsystem & Address Range | Total Cycles | % Total | cyc/VBL | cyc/frame | VBL/frame | Notes |
|---|---:|---:|---:|---:|---:|---|
| Sprite masked column blitter (`$4f42..$5970`) | `5,367,800` | `23.00%` | `36,852` | `114,209` | `0.713` | `1,312` column-rows (`27.9/fr`); `move.b` read-AND-OR-write × 4 planes (**38.6 cyc/plane-byte**) |
| Playfield / grass clear (`$5df2..$5e7e`) | `2,866,296` | `12.28%` | `19,678` | `60,985` | `0.381` | `123` rows = `19,680` bytes (`move.l` unrolled, **3.10 cyc/byte**) |
| Road: scanline fill & curb/stripe blit (`$3c31..$3e2d`) | `2,033,348` | `8.71%` | `13,960` | `43,263` | `0.270` | `$3d0e` writes `423.9` plane-0 words/fr across `79.6` rows/fr (`639,760` cyc inner loop) |
| Road: edge / table stepping (`$3a85..$3c30`) | `1,956,264` | `8.38%` | `13,430` | `41,623` | `0.260` | Per-row road edge deltas & table lookup (`$3bc2` `7,929×`) |
| Road: segment & stripe setup (`$3938..$3a84`) | `1,545,300` | `6.62%` | `10,609` | `32,879` | `0.205` | Includes `divu.w #$a, d0` at `$3984` (`1,222×` = `26/fr`, `174,544` cyc) |
| Horizon: unmasked sky/band copy (`$5d66..$5dca`) | `1,051,468` | `4.50%` | `7,219` | `22,372` | `0.140` | `27.0` rows/fr × `160` B = `4,320` B/fr (`40× move.l (a1)+,(a0)+`) |
| Road: perspective `divs.w` (`$36f4..$3937`) | `965,992` | `4.14%` | `6,632` | `20,553` | `0.128` | `31` segments/fr × 2 `divs.w d7, d0` (`$38ac`/`$38dc` = `431,868` cyc = `9,189`/fr) |
| HUD text/digits & bike-area prep (`$1b38..$2051`, `$20b7..$2127`, `$216e..$22d3`) | `957,344` | `4.10%` | `6,572` | `20,369` | `0.127` | `$1d6e..$1eea` (`663,156` cyc, `14,110`/fr): byte-wise masked glyphs with `btst` + `beq.w` |
| Object / roadside / rival logic & prep (`$26dc..$36f3`) | `685,912` | `2.94%` | `4,709` | `14,594` | `0.091` | `$2fb0` (`512k`), `$2d8e` (`131k`), `$2c6e` (`39k`) |
| Main-loop VBL-wait spin (`$107c..$1082`) | `659,336` | `2.82%` | `4,527` | `14,028` | `0.088` | `tst.b $7668.l / bne.b $107c` (`23,393` iterations = ~8.8% of 1 VBL) |
| Horizon: masked mountain blit (`$5cce..$5d65`) | `474,752` | `2.03%` | `3,259` | `10,101` | `0.063` | `4` rows/fr masked `move.w` AND/OR across mountain silhouettes |
| Sprite draw setup & clipping (`$3e2e..$3f2c`) | `223,804` | `0.96%` | `1,536` | `4,762` | `0.030` | Snaps X to 8-px byte grid & dispatches vertical columns into `$4f42..$5970` |
| Horizon: clip/setup (`$5ae8..$5ccd`) | `175,008` | `0.75%` | `1,201` | `3,724` | `0.023` | Y-band clipping from `$83b8` struct |
| End-frame misc (`$64a4..$6564`) | `26,692` | `0.11%` | `183` | `568` | `0.004` | Minor HUD/indicator update |
| Main-loop dispatch & `trap #0` (`$104c..$10d6` excl. wait, `$1536..$153a`) | `25,320` | `0.11%` | `174` | `539` | `0.003` | `47` loop dispatches + `79` `trap #0` supervisor entries |
| Frame flip & Timer B ptr swap (`$19dc..$1a0c`) | `10,208` | `0.04%` | `70` | `217` | `0.001` | Flips `$764e` & `$ffff8203` bit 7 (`$0f0000` ↔ `$0f8000`) |
| **Subtotal: Main Loop** | **`19,024,844`** | **`81.50%`** | **`130,613`** | **`404,785`** | **`2.526`** | Incl. `14,028` cyc/fr VBL-wait spin |
| **GRAND TOTAL** | **`23,342,748`** | **`100.00%`** | **`160,256`*** | **`496,654`** | **`3.099`** | *`160,984` using integer `145` VBLs |

> **Corrections vs. `TRIAGE.md`:**
> 1. **Double-buffering is already active** (`$0f0000` ↔ `$0f8000` via `bchg.b #$7, $ffff8203.l` in `$19dc`). `triage_probe.py`'s breakpoint expression missed the `bchg` flip and reported `0` flips.
> 2. **`$2412..$2562` (`4.89%`) is NOT sprite Z-projection/scaling** — it is part of the **200 Hz Timer C YM2149 music/SFX envelope driver** (`$236a: lea $ffff8800, a1`).
> 3. **`$3984: divu.w #$a, d0`** is road segment/stripe setup, not HUD score digits.

---

## 3. Key Architectural Findings

### A. Buffering & Flip Pipeline
`sub_19dc` (called at the end of every frame) executes `trap #0`, flips bit 7 of both `$764e` (draw buffer base `$764c`: `$000f0000` ↔ `$000f8000`) and `$ffff8203` (hardware `VIDEO_BASE_MID`), atomically swaps the Timer B color/delta table pointers (`$7650`, `$7660`) at `SR=$2500`, and sets `$7668 = $ff`. The next frame runs game logic (`$26dc..$5ae8`) while waiting for VBL, then spins briefly at `$107c` (`~14k` cyc/fr) until VBL ISR (`$1acc`) clears `$7668`. Because it is already double-buffered, there is no tearing — only the 3-VBL cadence limits smoothness.

### B. Timer B Raster Palette Splits
- `18` splits per VBL driven by delta table `$781e`: `[45, 7, 7, 7, 7, 6, 40, 4, 2, 1, 2, 3, 3, 4, 5, 6, 8, 13, 21, 0]` (sums to `191` scanlines).
- Writes **only `$ffff8244.l`** (ST palette registers **2 and 3**) from table `$76fe`: 6 sky gradient bands (`$0477..$0777`) followed by alternating grass/road shades (`$0473/$0444` ↔ `$0474/$0445`) to create perspective distance stripes.
- Uses `stop #$2100` (`$1ae8`/`$1b10`) to wait for hblank (~2 HBLs per split, `37.3/VBL`).
- **Blitter constraint:** Any STE Blitter patch must use **non-HOG mode** (or short bursts < `0.5 ms` that don't straddle a Timer B split), otherwise raster stripes and IKBD timing will jitter.

### C. Why the Top Render Hotspots Are Expensive
1. **Sprite blitter (`$4f42..$5970`, `114,209` cyc/fr = `23.0%`):** `$3eea` snaps every sprite X coordinate to an **8-pixel byte boundary** (`addq.w #$4, d1 / andi.w #$fff8, d1`) — no pixel shifting is done at all! — then calls an unrolled vertical-column routine (`$2a` = 42 bytes/row) once per 8-px column (`27.9` column-rows/fr, `139,203 / 47 = 2,962` plane-bytes/fr = `5,924` px/fr). Each plane byte runs `move.b (a1), d1; and.b d0, d1; or.b (a0)+, d1; move.b d1, (a1); addq.w #$2, a1` (**38.6 cyc/plane-byte = 19.3 cyc/pixel**).
2. **Playfield clear (`$5df2..$5e7e`, `60,985` cyc/fr = `12.3%`):** Unrolled `move.l d0/d1,(a0)+` clearing `42` upper rows from `$1e00` (`$83d5=41`, `$aaaaffff`/`$5555ffff` dither) + `81` lower rows from `$4b00` (`$83d6=80`, `$0000ffff`/`$00000000` solid grass) = `123` rows (`19,680` bytes, `3.10` cyc/byte). It clears pixels that are immediately overwritten by the road and mountains.
3. **Road renderer (`$36f4..$3e2d`, `138,318` cyc/fr = `27.85%` combined):**
   - Perspective (`$3850`, `20,553`/fr): `31` segments/fr × 2 `divs.w d7, d0` (`9,189` cyc/fr just in `divs.w`!).
   - Segment setup (`$3938`, `32,879`/fr): includes `26` `divu.w #$a` calls/fr (`3,714` cyc/fr).
   - Edge stepping (`$3a85..$3c30`, `41,623`/fr) & plane-0 fill/curbs (`$3c31..$3e2d`, `43,263`/fr): inner fill loop `$3d0e` writes `424` words/fr stride-8 (`move.w d5,(a0); addq.w #$8, a0`).
4. **Horizon copy (`$5ae8..$5dca`, `36,197` cyc/fr = `7.3%`):** `27.0` unmasked rows/fr (`40× move.l (a1)+,(a0)+` = `4,320` B/fr, `22,372` cyc/fr = `5.18` cyc/byte) plus `4.0` masked mountain rows/fr (`10,101` cyc/fr).
5. **HUD/text (`$1d6e..$1eea`, `14,110` cyc/fr = `2.8%`):** `7.4` glyphs/fr drawn byte-by-byte with `btst.b #$8/#$9, d1` + `beq.w` (long branch) per row.

### D. Physics / Delta-Time Coupling
Timer C (200 Hz) executes `addq.b #$1, $7870.l` (`$15be`). At the top of the main loop (`$104c`), `$7870` is copied into `$7525` and cleared. `$7525` is read in **9 distinct PC-relative sites** (`$294a, $29d2, $29f4, $2a40, $2c70, $2d08, $2d9c, $342c, $3516`), e.g. `$2d9c` integrates distance via `mulu.w $8530(pc), d6 / divu.w #$c8, d6` (`$c8 = 200`). **Game physics and timers are already 200 Hz delta-time scaled**, so raising FPS from 16.7 → 25 fps should preserve real-time race pacing naturally (verify all rival/animation timers during implementation).

### E. Raw Single-Disk vs. `[cr CH]` GEMDOS `HANGON.GAM`
Comparing live `ram.bin` (`$0900..$6580`, `11,840` words) against `HANGON.GAM` extracted read-only from `originals/Super Hang-On (1988)(Sega)[cr CH].st`:
- Executable code is identical in structure, **except**:
  - `892` words carry a `+$120..+$150` (mostly `+$144`) data/BSS address shift (`[cr CH]`/`[cr Bladerunners]` originate from a slightly different build with `+$144` bytes before BSS).
  - Only `8` other words differ (`$11f2..$12a0`), where `HANGON.GAM` patches in `bra.w $0956` jumps (cracker patches).
- So `[cr CH]`/`[cr Bladerunners]` are very close to the single-disk binary and clean enough for GEMDOS/HD/VHD reference if we decide to build an HD/VHD port, but offsets must be shifted by `-$144` relative to `HANGON.GAM` (or we patch the target binary directly via symbol/pattern search).

---

## 4. Optimization Roadmap Toward 25 fps (2 VBLs) & 50 fps (1 VBL)

| Optimization | Target Routine(s) | Current Cost | Estimated Savings (cyc/fr) | Notes |
|---|---|---:|---:|---|
| 1. **Sprite blitter → non-HOG STE Blitter** (pair adjacent 8-px columns into 16-bit words; fallback word-wide CPU on ST) | `$4f42..$5970` | `114,209`/fr | **`~60,000–80,000`** | Huge win: already 8-px aligned! Blitter RMW is ~12 cyc/plane-word vs ~77 cyc/2-plane-bytes CPU |
| 2. **Throttle Timer C YM2149 envelopes 200 Hz → 50 Hz** (keep `$7870` 200 Hz counter intact) | `$15b6..$1702`, `$236a..$2694` | `14,888`/VBL | **`~10k–11k`/VBL** (`~20k–22k` budget freed @ 2 VBLs) | Raises 2-VBL main-loop budget from `261k` to **`~282k` cyc/fr** |
| 3. **Playfield clear → non-HOG STE Blitter fill** (or `movem.l` / skip rows overwritten by road/mountains) | `$5df2..$5e7e` | `60,985`/fr | **`~16,000–25,000`** | `9,840` words × 4 cyc = `39.4k` cyc HOG (~`45k` non-HOG); skipping occluded road spans saves more |
| 4. **Reciprocal LUTs** for road `divs.w d7` & `divu.w #$a` | `$38ac/$38dc`, `$3984` | `12,903`/fr | **`~8,000–10,000`** | Low-risk pure 68000 win (works on ST too) |
| 5. **Road fill (`x_inc=8` Blitter or unrolled `move.w`) + curb/edge cleanup** | `$3a85..$3e2d` | `84,886`/fr | **`~20,000–30,000`** | `$3d0e` stride-8 plane-0 fill maps cleanly to Blitter (`x_inc=8`) |
| 6. **Horizon copy → `movem.l` / Blitter** + fast masked mountain blit | `$5c24..$5dca` | `36,197`/fr | **`~8,000–12,000`** | `4,320` B unmasked + `4` masked rows |
| 7. **HUD glyph fast path** (drop `btst`/`beq.w` per row; skip unchanged digits) | `$1d6e..$1eea` | `14,110`/fr | **`~8,000–12,000`** | Small self-contained routine |

### Bottom Line
- **25 fps (2 VBLs/frame on 1 MB 8 MHz STE): Very achievable with headroom.** Items 1–5 alone cut main-loop work from `391k` → `~255–275k` cyc/fr while item 2 raises the 2-VBL main-loop budget to `~282k` cyc/fr (and items 6–7 add another `~16–24k` margin for busy corners with lots of bikes/trees).
- **50 fps (1 VBL/frame on 8 MHz STE): Not realistic** without drastic visual compromises — even after throttling Timer C (`~141k`/VBL available), main-loop work would still be ~`235–260k` cyc/fr (nearly 2× over 1 VBL). On **16 MHz Mega STE** or **TT/Falcon**, 50 fps should be easily reachable.
