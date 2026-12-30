# Black Lamp — 1 MB 8 MHz STE VBL Budget Breakdown

Captured live from `originals/BLACLAMP/` (PP's Aug 2012 HAGA conversion: `RUNME.TOS` + `HAGA`, `FILES/BLAL.FIC`) in headless Hatari (`--machine ste --memsize 1024 --cpuclock 8 --tos tos/TOS_1_62.img --sound 50066 --joy1 keys`, PAL 50 Hz = **160,256 cycles/VBL**), via [`tools/probe_vbl.py`](../../tools/probe_vbl.py). Raw dumps and confirmation screenshots are archived locally under `work/dumps/` (git-ignored): `prof_indoor_idle.txt`, `prof_indoor_active.txt`, `prof_outdoor_idle.txt`, `prof_outdoor_right.txt`, `prof_outdoor_scroll.txt`, `ram_live.bin` (1 MB indoor), `ram_outdoor_idle.bin` (1 MB outdoor), `meta_*.json`, `hwscan.txt`, and `*.png`.

---

## 1. Headline Timing Summary

All four primary scenarios ran inside **live gameplay** (no pause, menu, or death screen). Note that `outdoor_scroll` transitioned back through a doorway mid-profile and is included separately below only to quantify the **room-load hitch**.

| Metric | **Indoor Idle** (Room `$20`, no input) | **Indoor Active** (Room `$1a`, combat+L/R) | **Outdoor Idle** (Room `$05`, aligned) | **Outdoor Scrolling** (`outdoor_right`, Room `$05`) | **Outdoor Unaligned Peak** (`ror`/`rol` frame) |
|---|---:|---:|---:|---:|---:|
| Profiled cycles | `23,330,924` | `23,256,012` | `23,265,540` | `23,291,252` | — |
| Distinct PCs | `1,577` | `1,595` | `1,296` | `2,234` | — |
| Effective VBLs (`160,256` cyc/VBL) | `145.59` (`145` VBLs) | `145.12` (`145` VBLs) | `145.18` (`145` VBLs) | `145.34` (`145` VBLs) | — |
| Main-loop frames (`$000420` / `$0018e8`) | `26` | `26` | `27` | `32` | — |
| `measure_flips` trace (`200` VBLs) | — *(parsed from prof)* | — *(parsed from prof)* | `41` flips (`5`/`6` VBL) | `46` flips (`4`/`5` VBL + `38` hitch) | — |
| **Presented FPS (VBLs/frame)** | **`8.93 fps` (`5.60` VBL/fr)** | **`8.96 fps` (`5.58` VBL/fr)** | **`9.30 fps` (`5.38` VBL/fr)** | **`11.01 fps` (`4.54` VBL/fr)** | — |
| **Idle Stage 1 (`$15b8` cap spin)** | `51.28%` (`460,180`/fr) | `39.95%` (`357,375`/fr) | `52.05%` (`448,476`/fr) | **`12.68%`** (`92,265`/fr) | — |
| **Idle Stage 2 (`$0416` VBL spin)** | `17.29%` (`155,195`/fr) | `18.01%` (`161,127`/fr) | `17.95%` (`154,678`/fr) | **`19.55%`** (`142,286`/fr) | — |
| **Total Idle Spin** | **`68.58%`** | **`57.97%`** | **`70.00%`** | **`32.23%`** | — |
| **Total Busy CPU** | **`31.42%`** | **`42.03%`** | **`30.00%`** | **`67.77%`** | — |
| Total busy cycles / frame | `281,968` (`1.759` VBL) | `375,959` (`2.346` VBL) | `258,532` (`1.613` VBL) | **`493,300` (`3.078` VBL)** | — |
| Fixed IRQ tax (per VBL) | `4,631` (`2.89%`) | `4,877` (`3.04%`) | `4,785` (`2.99%`) | `5,042` (`3.15%`) | `5,042` (`3.15%`) |
| **Main-loop busy / frame** | **`256,038` (`1.598` VBL)** | **`348,735` (`2.176` VBL)** | **`232,802` (`1.453` VBL)** | **`470,401` (`2.935` VBL)** | **`537,268` (`3.353` VBL)** |
| Margin vs **16.67 fps (3 VBL)** | `-210,838` (OK) | `-117,400` (OK) | `-233,610` (OK) | **`+4,759` (OVER)** | **`+71,625` (OVER)** |
| Margin vs **25.00 fps (2 VBL)** | `-55,213` (OK) | **`+37,978` (OVER)** | `-78,139` (OK) | **`+159,973` (OVER)** | **`+226,840` (OVER)** |
| Margin vs **50.00 fps (1 VBL)** | `+100,413` (OVER) | `+193,357` (OVER) | `+77,331` (OVER) | `+315,187` (OVER) | `+382,054` (OVER) |

*Available main-loop budget per frame after fixed per-VBL IRQs (`160,256 − irq/VBL`): `~465.6k–466.9k` at 16.67 fps (3 VBL), `~310.4k–311.3k` at 25 fps (2 VBL), `~155.2k–155.6k` at 50 fps (1 VBL). Negative delta = headroom; positive delta = over budget. The **Outdoor Unaligned Peak** substitutes the measured unaligned 3-plane scroll cost (`301,339` cyc/fr) + sky (`20,584`) + setup (`202`) + sidebar (`2,484`) = `324,609` cyc/fr into `outdoor_right`'s measured sprite/logic/HUD work (`186,945 + 25,454 + 260 = 212,659` cyc/fr).*

*Note on `outdoor_scroll` room-load hitch:* During `outdoor_scroll` (22 frames, `145.74` eff. VBLs = `7.55 fps`), Jack walked through an exit into indoor room `$3d`. The room-builder loop (`$00b4f8..$00b578` and loader `$003cba..$004fff`) burned **`5,472,068` cycles (`34.15` VBLs ≈ `0.68 s`)**, matching the observed `26`-VBL (`outdoor_scroll`) and `38`-VBL (`outdoor_right` room transition) flip-delta hitches.

> **Corrections & Additions vs. `TRIAGE.md`:**
> 1. **`TRIAGE.md` only measured an indoor castle room (`2.17` busy VBLs/fr).** True **outdoor horizontal scrolling (`outdoor_right`)** is far heavier: **`3.078` busy VBLs/fr** average (`493,300` cyc/fr) and **`3.353` main-busy VBLs/fr** (`537,268` cyc/fr) on every unaligned scroll frame (`3` out of every `4` frames when walking).
> 2. **Lowering `$80d4` alone will NOT hit 16.7–25 fps smoothly.** Even at `speed_idx = 3` (`cap = 4` VBLs = `12.5 fps`), `outdoor_right` spills on unaligned frames (`delta_hist: {4: 22, 5: 22}` plus a `38`-VBL room transition hitch), and `indoor_active` (`2.176` main-busy VBLs/fr) already exceeds 25 fps (`2.0` VBLs) by `+37,978` cycles/fr.
> 3. **Two-stage VBL wait wastes ~1 full VBL per frame unconditionally.** Even when `$15b8` drops to `12.68%` in `outdoor_right`, `$0416` still burns `19.55%` (`142,286` cyc/fr ≈ `0.89` VBL) right after presenting the frame while waiting for the next VBL to swap `$74f4` and reset `$750e`.
> 4. **Black Lamp IS confirmed double-buffered (`$070000` ↔ `$078000`)** via `measure_flips` (`pc = $15c0`), which recorded `41` flips (`6,5,6,5...`) in `outdoor_idle` and `46` flips (`4,5,4,5...`) in `outdoor_right`. `triage_probe.py`'s `$ff8201/$ff8203` watch had reported `0`.
> 5. **Dynamic speed ramp `$80d8`**: `$80d4` is not a fixed constant — it ramps automatically from `6/5` VBLs/fr (`idx 0`) toward `4` VBLs/fr (`idx 3`, Level 1 max) every `500` frames (`$754e = $1f4`), with 60 Hz overrides (`idx 8..13`).
> 6. **Naive STE Blitter background copy is NOT a huge win indoors**: `movem.l` at `$1eba` runs at `9.23` cyc/word (`106,316` cyc/fr), whereas an 8 MHz STE Blitter 1:1 copy of `11,520` words takes `~92,160` cyc/fr (~`13%` faster). Dirty-rectangle restore and eliminating CPU sprite masking/shifting/bit-reversal offer dramatically larger gains.

---

## 2. Complete Non-Overlapping Cycle Attribution (`100.00%`, `diff = 0`)

### A. Heaviest Live Scene — Outdoor Scrolling (`prof_outdoor_right.txt`: `23,291,252` cyc, `145.34` eff. VBLs, `32` fr, `11.01 fps`)

Every profiled instruction PC belongs to exactly one bucket (`sum = 23,291,252`, **`diff = 0`**):

| Bucket & Address Range | Total Cycles | % Total | cyc/VBL | cyc/frame | VBL/frame |
|---|---:|---:|---:|---:|---:|
| **Idle Stage 2** (`$000416..$00041e` `btst #0, $7510`) | `4,553,152` | `19.55%` | `31,328` | `142,286` | `0.888` |
| **BG: Outdoor `ror.l` scroll** (`$001e30..$001e60`, `14` fr) | `4,218,744` | `18.11%` | `29,027` | `131,836` | `0.823` |
| **Sprites: Flipped + bit-rev LUT** (`$002db6..$003bb9`) | `3,022,528` | `12.98%` | `20,797` | `94,454` | `0.589` |
| **Idle Stage 1** (`$0015b8..$0015be` `cmp.w $750e, d0`) | `2,952,484` | `12.68%` | `20,315` | `92,265` | `0.576` |
| **Sprites: Unflipped 16–64px** (`$00266e..$002db4`) | `2,908,064` | `12.49%` | `20,009` | `90,877` | `0.567` |
| **BG: Outdoor `rol.l` scroll** (`$001e62..$001e98`, `7` fr) | `2,109,376` | `9.06%` | `14,514` | `65,918` | `0.411` |
| **BG: Outdoor aligned copy** (`$001e9a..$001eb8`, `11` fr) | `1,175,020` | `5.04%` | `8,085` | `36,719` | `0.229` |
| **Game logic, AI, physics, camera** (remainder) | `814,532` | `3.50%` | `5,604` | `25,454` | `0.159` |
| **BG: Outdoor sky fill** (`$001db4..$001de8`, `32` fr) | `658,688` | `2.83%` | `4,532` | `20,584` | `0.128` |
| **IRQ: 50 Hz YM2149 audio** (`$00a1ec..$00a882`, `145`×) | `635,796` | `2.73%` | `4,375` | `19,869` | `0.124` |
| **IRQ: VBL core + SFX alloc** (`$0018cc..$001a1e`, `145`×) | `96,260` | `0.41%` | `662` | `3,008` | `0.019` |
| **BG: 16-px sidebar overwrite** (`$001d64..$001da4`, `7` fr) | `79,472` | `0.34%` | `547` | `2,484` | `0.015` |
| **Sprites: Dispatch & clip** (`$0025a0..$00266c`, `134`×) | `51,636` | `0.22%` | `355` | `1,614` | `0.010` |
| **HUD: BCD score & energy bar** (`$00207e..$002390`) | `8,316` | `0.04%` | `57` | `260` | `0.002` |
| **BG: Dispatch & offset setup** (`$001da6..$001e2e`) | `6,464` | `0.03%` | `44` | `202` | `0.001` |
| **IRQ: IKBD ACIA handler** (`$0015f2..$0018ca`, `2`×) | `720` | `0.00%` | `5` | `22` | `0.000` |
| **IRQ: TOS ROM** (`$e00000+`, Timer C masked off) | `0` | `0.00%` | `0` | `0` | `0.000` |
| **GRAND TOTAL (`diff = 0`)** | **`23,291,252`** | **`100.00%`** | **`160,256`** | **`727,852`** | **`4.542`** |

*Exact per-frame outdoor scroll costs:* `$1e30` (`ror.l`, `14` fr) = **`301,339` cyc/fr** (`1.880` VBL); `$1e62` (`rol.l`, `7` fr) = **`301,340` cyc/fr** (`1.880` VBL); `$1e9a` (aligned, `11` fr) = **`106,820` cyc/fr** (`0.667` VBL); `$1db4` sky fill (`32` fr) = **`20,584` cyc/fr** (`0.128` VBL).

### B. Indoor Combat & Side-by-Side Comparison Across All Four Live Scenarios (`diff = 0` each)

| Bucket | **Indoor Idle** (`%` / cyc/fr) | **Indoor Active** (`%` / cyc/fr) | **Outdoor Idle** (`%` / cyc/fr) | **Outdoor Right** (`%` / cyc/fr) |
|---|---:|---:|---:|---:|
| Idle Stage 1 (`$15b8` cap) | `51.28%` / `460,180` | `39.95%` / `357,375` | `52.05%` / `448,476` | `12.68%` / `92,265` |
| Idle Stage 2 (`$0416` VBL) | `17.29%` / `155,195` | `18.01%` / `161,127` | `17.95%` / `154,678` | `19.55%` / `142,286` |
| **BG total** (copy/scroll/sky/side) | `12.81%` / `114,979` | `12.62%` / `112,843` | `15.44%` / `133,004` | **`35.41%` / `257,743`** |
| **Sprites total** (disp+unf+flip) | `13.18%` / `118,254` | **`23.74%` / `212,358`** | `9.16%` / `78,970` | **`25.68%` / `186,945`** |
| — dispatch & clip (`$25a0..$266c`) | `0.36%` / `3,239` | `0.37%` / `3,354` | `0.06%` / `541` | `0.22%` / `1,614` |
| — unflipped (`$266e..$2db4`) | `7.82%` / `70,131` | `10.03%` / `89,715` | `2.42%` / `20,855` | `12.49%` / `90,877` |
| — flipped + LUT (`$2db6..$3bb9`) | `5.00%` / `44,883` | `13.34%` / `119,289` | `6.68%` / `57,573` | `12.98%` / `94,454` |
| Game logic, AI, physics, camera | `2.50%` / `22,402` | `2.60%` / `23,272` | `2.32%` / `20,013` | `3.50%` / `25,454` |
| HUD (`$207e..$2390`) | `0.04%` / `403` | `0.03%` / `262` | `0.09%` / `816` | `0.04%` / `260` |
| IRQ: YM2149 audio (`$a1ec..$a882`) | `2.51%` / `22,561` | `2.62%` / `23,428` | `2.60%` / `22,442` | `2.73%` / `19,869` |
| IRQ: VBL core (`$18cc..$1a1e`) | `0.38%` / `3,369` | `0.38%` / `3,404` | `0.38%` / `3,288` | `0.41%` / `3,008` |
| IRQ: IKBD (`$15f2..$18ca`) | `0.00%` / `0` | `0.04%` / `391` | `0.00%` / `0` | `0.00%` / `22` |
| **Total Cycles (`diff = 0`)** | **`23,330,924`** | **`23,256,012`** | **`23,265,540`** | **`23,291,252`** |

*Note on `outdoor_scroll` transition profile:* `23,356,276` cycles, `22` frames, `room_load_build` (`$3cba..$4fff`, `$b400..$b7ff`) = `5,472,068` (`23.43%`), `bg` total (`indoor_copy` `2,327,084` + `sidebar` `101,396` + `setup` `756`) = `2,429,236` (`10.40%`), `sprites` = `3,912,880` (`16.75%`), `idle_15b8` = `6,733,756` (`28.83%`), `idle_0416` = `3,414,008` (`14.62%`), `irq` = `702,896` (`3.01%`), `game_logic` = `685,888` (`2.94%`), `hud` = `5,544` (`0.02%`), **`diff = 0`**.

*Note on sprite counts per frame:* `indoor_idle`: `199/26 = 7.7` calls/fr; `indoor_active`: `211/26 = 8.1` calls/fr; `outdoor_idle`: `60/27 = 2.2` calls/fr; `outdoor_right`: `134/32 = 4.2` calls/fr (with heavy 64-px knight/lightning sprites!).

---

## 3. Key Architectural Findings

### A. Display Geometry & Double Buffering
- **Screen layout** (verified pixel-exact from `outdoor_idle_before.png` at 2× capture `832×588` and `$1d6c/$1dba/$1ec6` offsets):
  - **Border color 0**: dark red (`RGB 136, 0, 0`).
  - **Top HUD**: `st_y = 0..14` (`HIGH SCORE: 500000`, `PLAYER ONE UP.`), 1-px black box top at `st_y = 15`.
  - **Playfield**: **`288 × 160` px** (`st_x = 16..303`, `st_y = 16..175`; `144` bytes/row = `18` 16-px columns, `23,040` bytes total), flanked by **`16`-px solid sidebars** (`st_x = 0..15`, `304..319`).
  - **Bottom HUD**: 1-px black frame at `st_y = 176`, score/items/torches/energy bar at `st_y = 177..199`.
- **Double-buffered** at **`$070000` ↔ `$078000`** (`$8000` stride, `32,768` bytes each). `$74f4.l` holds the draw backbuffer and `$74f0.l` the display frontbuffer (swapped via `eori.l #$8000` in VBL at `$18e8`/`$18f2`). Hardware `$ff8201/$ff8203` is latched directly from `$74f5/$74f6` inside `$15c0/$15ca`.
- **Interrupt setup** (`$1506..$1532`): only VBL (`$70 → $0018cc`) and IKBD (`$118 → $0015f2`) are enabled. All MFP Timer A/B/C/D interrupts are masked off (`$fffa07/$13 = $00`, `$fffa09/$15 = $40`). `HBL` (`$68`), `Timer B` (`$120`), `Timer A` (`$134`), `Timer D` (`$110`) are unused (`0%` CPU), and TOS `Timer C` (`$e04406`) never fires (`0%` ROM).

### B. Main Loop, Two-Stage VBL Wait & `$80d8` Speed Ramp
- **Main loop (`$000416..$00043a`)**:
  1. `$0416`: spin until VBL ISR sets bit 0 of `$7510` (**Stage 2 wait**).
  2. `$043c`: keyboard/control check (`Space`/reset, pause/music toggles).
  3. `$6368`: game/player/entity logic, AI, collision, outdoor camera scroll (`$6140..$61ce`), and `$80d4` speed-table update.
  4. `$5656`: animation/object pass.
  5. `$1ca2`: render frame — calls `$1da6` (bg restore/scroll), draws entity arrays `$8158..$8217`, `$8218..$8307` (priority/behind flag `$76d8`), `$8308`, `$8350..$867f` (24-byte entity slots) via `$25a0`, then `$1d64` sidebar mask overwrite if `$76b6 == 0`.
  6. `$15b2`: spin until `$750e >= $80d4` (**Stage 1 wait**), write `$74f5/$74f6` to `$ff8201/$ff8203`, `bclr #0, $7510`, latch inputs `$74f9 → $74fa` and `$74fe → $74fb`.
  7. `$207e`: BCD score update; `$22c2`: energy bar update; loop back to `$0416`.
- **Why `$0416` always burns ~1 VBL**: VBL ISR (`$18cc`) increments `$750e` and executes `bset #0, $7510`. If bit 0 was clear (after `$15d4`), it flips `$74f4`/`$74f0` and resets `$750e = 1`. Because `$15d4` clears bit 0 *after* waiting for `$750e >= cap`, the main loop immediately runs `$207e`/`$22c2` (<1,000 cyc) and then **idles at `$0416` for the remainder of the VBL** (`142k–161k` cyc/fr = `0.89–1.00` VBL) waiting for the next VBL tick to flip `$74f4`.
- **Speed table (`$80d8`, 8 pairs of `{cap, xor_mask}`)**: `$6388` runs `eor.w $80d6, $80d4` each frame to achieve half-VBL pacing, and `$638e` increments speed index `$7512` (up to `$7550 = 3` on Level 1) every `500` frames (`$754e = $1f4`):
  - **50 Hz (`idx 0..5`)**: `6/5` (`9.1 fps`), `5` (`10.0`), `5/4` (`11.1`), `4` (`12.5`), `4/3` (`14.3`), `3` (`16.7 fps`).
  - **60 Hz (`$154c` copies `idx 8..13` over `0..5`)**: `7/6`, `6`, `6/5`, `5`, `5/4`, `4` VBLs/fr (preserving roughly matching speed on NTSC).

### C. Indoor vs. Outdoor Rendering Pipelines (`$1da6`)
- **Indoor rooms (`$7514 > $18`, rooms `$19..$ff`)**:
  - `$1eba..$1ef2`: unrolled backward `movem.l (a0)+, d0-d6/a2-a6` / `movem.l d0-d6/a2-a6, -(a1)` copying **all `160 × 144 = 23,040` bytes** (`$5a00`, `11,520` words) from clean buffer `$62608` into the backbuffer (`$74f4 + $6df8`, stepping down from `st_y = 175` to `st_y = 16`).
  - Cost: exact **`106,316` cyc/fr** (`0.663` VBL/fr = `9.23` cyc/word).
- **Outdoor landscapes (`$7514 <= $18`, rooms `$00..$18`, widths `$10/$20/$30` in `$109ea`)**:
  - **Top 60 rows (`$1db4..$1de8`, `st_y = 16..75`)**: solid color-2 sky fill (`$5508`, 48 B repeated 3×/row = `144` B/row via backward `movem.l`). Cost: **`20,584` cyc/fr** (`0.128` VBL/fr).
  - **Bottom 100 rows (`$1dea..$1eb8`, `st_y = 76..175`)**: **3-bitplane software horizontal scroll** reading planes 0/1/2 from `$62608`, `$66eb0`, `$6b758` (stride **`$48a8 = 18,600` B = `186` B/row × `100` rows**, totaling `$d9f8` B right up to `$70000`!) and writing **plane 3 = `0`** (`move.w d4, (a6)+`).
    - When `($80c0 & $f) == 0` (`$1e9a`): direct `move.w` copy → **`106,820` cyc/fr** (`0.667` VBL/fr).
    - When `($80c0 & $f) ∈ {1..7}` (`$1e62`, `rol.l + swap`) or `{8..15}` (`$1e30`, `ror.l`): software shift of 5,400 words/frame → **`301,339` cyc/fr** (`1.880` VBL/fr)!
  - **Camera scroll step (`$6140..$61ce`)**: advances `$80c0.l` in **4-pixel increments** (`d1` adds `4` per active bit; `d0` adjusts screen X by `5` vs `4`), so walking cycles through `$80c0 & $f ∈ {0, 4, 8, 12}` — hitting the `301,339`-cycle slow shifter on **3 out of every 4 frames**!
  - **Room-load builder (`$b4f8..$b578`)**: composes room tiles into the 3-plane `$62608..$6ffff` buffer using software `asl.l` shifts + dynamic mask ORing on entry, causing the ~`34`-VBL (`~0.68 s`) hitch measured in `outdoor_scroll`!
- **Sidebar edge masking (`$1d64..$1da4`)**: instead of horizontal pixel clipping, any sprite crossing `x < 16` or `x + w >= $130` clears `$76b6 = 0`; after all sprites draw, `$1d6c` blasts `161` rows of `16` bytes (`$1252`, right+left sidebar words) down the seam at `+$09f8` (`2,484–8,627` cyc/fr).

### D. 4-Plane Sprite Blitters (`$25a0..$3bb9`)
- Entity slots are `24` bytes (`$8158..$867f`). `$25a0` dispatches by width (`d2 >> 4`: `16`, `32`, `48`, `64` px) and facing (`bit 7` of `0(a0)` → `$2db6` flipped routines) and priority (`$76d8 != 0 → $9564`).
- **Two major CPU sinks inside every sprite routine**:
  1. **No precomputed masks**: every single row of every sprite dynamically computes its 1-bit transparency mask on the CPU (`move.l (a2), d1; or.l 4(a2), d1; or.l 8(a2), d1; or.l 12(a2), d1; lsr/ror; not.l`), then `and.l`s all 4 screen planes and `or.l`s the shifted sprite planes (`$297c`, `$2be4`, `$2cf0`, etc.).
  2. **Runtime horizontal flipping**: `$2db6..$3bb9` reverses **every byte of every row** through a 256-byte LUT at `$3bba` into scratch buffer `$76b8`, *then* runs the same CPU mask + shift + AND/OR loop! In `indoor_active`, flipped sprites alone cost **`119,289` cyc/fr (`13.34%` of total CPU)**.

### E. VBL-Driven YM2149 Audio Driver (`$a1ec..$a882`)
- Called once per VBL at `$1a14` (throttled on 60 Hz at `$19f8` by skipping every 6th VBL to hold 50 Hz tempo).
- Contains a dead Amiga leftover (`lea.l $dff000.l, a5` at `$a1ee`) confirming direct Amiga 3-voice driver lineage.
- Uses `divu.w #$30, d1` at `$a808` (48 microtones/octave lookup at `$b082` + `lsr.w d2, d1`) and writes YM2149 registers `0..10` (`$ff8800`/`$ff8802`, mixer `ori.b #$c0, d5`) at `$a82a..$a882`.
- Cost: **`4,029–4,375` cyc/VBL (`2.51%–2.73%` total CPU)** — very lightweight. VBL `$1904..$19f6` handles SFX channel priority arbitration (`$1aa0`, `$b16c..$b16e`) at `602–662` cyc/VBL.

### F. Physics & Frame-Rate Coupling
- Main logic (`$0420`/`$6368`) executes **1:1 with buffer swaps (`$18e8`)**. There is no VBL-delta scaler on Jack's movement, jumps, enemy speeds, or projectiles — the game itself uses the `$80d8` speed ramp to accelerate gameplay from `~9.1 fps` up to `12.5 fps` (and higher indices exist in the table). Raising the frame rate cleanly requires either **fixed-timestep logic with midpoint interpolation** or explicit per-frame speed scaling so Jack doesn't move 2× faster.

### G. 1 MB STE Memory Map, Free RAM, Container & `hwscan.py`
| Range | Size | Contents |
|---|---:|---|
| `$000000–$0003ff` | `1 KB` | Exception vectors & TOS low RAM (`$400` = game stack top) |
| `$000400–$062fff` | `395 KB` | Unpacked `BLAL.FIC` (`C3` `241,387` B → `404,480` B = `$62c00`, loaded once at boot) |
| `$062608–$06ffff` | `54.5 KB` | Clean room buffer (`$62608..$68007` indoors) / 3-plane outdoor buffer (`$62608`, `$66eb0`, `$6b758`, stride `$48a8` = `186×100` each) |
| `$070000–$077fff` | `32 KB` | Screen buffer 0 (`$74f0`/`$74f4`) |
| `$078000–$07ffff` | `32 KB` | Screen buffer 1 (`$74f0`/`$74f4`) |
| `$07fba1–$080fff` | `5.1 KB` | Zero gap |
| `$081000–$0bbeea` | `235.7 KB` | HAGA read-only boot cache of packed `BLAL.FIC` (byte-for-byte identical in indoor & outdoor RAM dumps; 46 B differ only in `$bc141..$bc403` workspace tail) |
| **`$0bc550–$0e86df`** | **`176.4 KB`** | **Untouched contiguous zero-RAM gap (`180,624` B free!)** |
| `$0e86e0–$0f7fff` | `62.3 KB` | TOS/Desktop leftover |
| `$0f8000–$0fb2ed` | `12.7 KB` | Resident `HAGA` (`13,038` B, Jun 2012 build) |
| `$0fb26b–$0fffff` | `19.4 KB` | Upper zero-RAM tail (verify against HAGA scratch before use) |

- **Container & patch workflow**:
  - `RUNME.TOS` (`4,946` B): unpacks cleanly with `tools/pp_depack.py` → `30,344` B (`text=$756e`, `data=0`, `bss=110,662`).
  - `FILES/BLAL.FIC` (`241,387` B): `C3`-packed, unpacks cleanly with `tools/haga_68030._c3_unpack` → `404,480` B (`$000400..$062fff`), zero hardware refs to STE Blitter (`$ff8a*`) or DMA (`$ff89*`).
- **`hwscan.py` (`$400–$80000`, `6%` code coverage)**: **`0` critical, `9` warnings**:
  - `7×` legacy FDC/DMA disk stub (`$13fa..$1496`, `$ff8604/$06/$09/$0b/$0d` — bypassed by HAGA).
  - `1×` `$18be`: `bclr.b #$6, $fffa11.l` (`MFP_ISRB` in IKBD ISR — preserve TOS bits on exit).
  - `1×` `$19f8`: `btst.b #$1, $ff820a.l` (`SYNC` 50/60 Hz detection for audio throttle & `$80d8` speed table).
- **STE features currently unused**: `$ff820f = $00`, `$ff8265 = $00`, `$ff8901 = $00`, `$ff8a3c = $08`.

---

## 4. 1 MB STE Enhancement Feasibility & Concrete Plan Options

Grounded strictly in the measured cycles above (`155.2k` cyc/VBL available to main after `5.0k` VBL/YM/IKBD IRQ tax):

1. **Immediate Low-Risk Win — Fix the Wasted `$0416` VBL Spin & Lower the Cap**
   - Removing the redundant post-flip `$0416` spin (~`0.89–1.00` VBL lost every frame!) unlocks clean double-buffer throughput so frames present immediately when ready instead of stalling an extra dead VBL.
   - However, **without rendering changes**, peak unaligned outdoor scrolling (`537k` cyc/fr = `3.46` VBLs of main work) still prevents even locked `16.67 fps` (`3` VBLs), and `indoor_active` (`349k` = `2.25` VBLs) exceeds `25 fps` (`2` VBLs).

2. **Target 1 — Locked `25 fps` (`2` VBLs/fr, `~310k` main budget) — Very Achievable on 1 MB STE**
   - **Outdoor scrolling (`301k` → near-`0`–`40k` cyc/fr)**:
     - Replace the 100-row 3-plane software `ror.l`/`rol.l` loop (`301,339` cyc/fr = `1.88` VBLs) using **either**:
       - **STE hardware fine HScroll (`$ff8265` + `$ff820f`)** across the 100-row playfield strip (note: requires **one Timer B split at `st_y = 75` and one at `st_y = 175`** — only 2 tiny Timer B IRQs/VBL vs Fire and Ice's 67! — plus handling the `16`-px left/right sidebars or widening to **widescreen `320`-px** playfield, OR keeping the `16`-px black/red sidebars via sprite/edge masking or a wider scroll buffer with pre-drawn 3-plane room data in the `176.4 KB` free RAM!). Because outdoor scroll only uses 3 planes (plane 3 = 0) and steps by `4` px, STE `$ff8265` eliminates virtually the entire `301k` scroll loop — leaving `outdoor_right` at `187k (sprites) + 25k (logic) + ~20k (sky) = ~232k` cyc/fr (already **under `310k`!**).
       - *Alternative (pure Blitter, zero Timer B)*: **STE Blitter skew (`$ff8a3d`)** copying the 3-plane landscape (`100 × 18 × 3 = 5,400` words) drops `301k` down to ~`45–60k` cyc/fr without any display split changes.
   - **Indoor rooms (`106k` → `~15–30k` cyc/fr)**:
     - A naive full-screen STE Blitter copy only saves `~14k` cyc/fr (`106k → ~92k`).
     - Switching to **dirty-rectangle restore** from `$62608` (for the ~4–8 moving sprites per frame, ~`1,500–3,000` words total!) cuts `$1eba` from `106,316` cyc/fr down to **`~15–25k` cyc/fr** (`4–7×` faster!) — and works identically on plain 68000 ST/TT/Falcon too!
   - **Sprites (`187–212k` → `~60–90k` cyc/fr)**:
     - Precomputing 1-bit masks (at load or lazily cached in the `176.4 KB` free RAM) + **caching horizontally flipped sprite frames** (eliminating `$3bba` byte-by-byte LUT reversal!) + optional **non-HOG STE Blitter skew** cuts `indoor_active` sprites (`212k`) and `outdoor_right` sprites (`187k`) by **~2–3×**, bringing *both* indoor combat and outdoor scrolling down to **`~100–140k` cyc/fr (`0.65–0.90` VBLs)**!
   - **Room-load hitch (`5.47M` cyc = `34` VBLs)**: accelerating `$b4f8` (or caching prebuilt rooms/tiles) eliminates the `0.7 s` doorway freeze.

3. **Target 2 — Locked `50 fps` (`1` VBL/fr, `~155k` main budget) — Reachable with Full Stack**
   - Once **both** background (`HScroll` outdoors + dirty-rect indoors) **and** sprites (precomputed masks + flip cache + STE Blitter) are done, projected main busy time lands right around **`~100–140k` cyc/fr**, making even **50 fps scrolling / rendering** plausible on 1 MB 8 MHz STE (with game logic ticking at `12.5 Hz` / `25 Hz` and 2- or 4-phase interpolation so physics feel stays authentic!).

4. **Physics Decoupling & Pacing**
   - Because game logic is 1:1 per frame, pair higher FPS with **fixed-timestep simulation (`12.5 Hz` or authentic `$80d8` curve) + sub-frame interpolation** (or explicit velocity scaling) so jumping arcs, enemy speeds, and combat difficulty stay faithful to the original.

5. **Audio Options (`176.4 KB` Untouched Free RAM + `235.7 KB` Boot Cache)**
   - The existing YM2149 driver is very cheap (`4.0–4.4k` cyc/VBL = `2.6%`) and authentic. With **`176.4 KB` contiguous free RAM** (`$0bc550..$0e86df`), we could optionally add **STE 8-bit DMA SFX (`$ff8901`)** (or streamed samples) alongside the YM music, or use the free RAM for sprite mask/flip caches + pre-converted 4-plane outdoor buffers + dirty-rect save buffers.

6. **Cross-Machine Hygiene**
   - Keep pure-68000 fallback paths for dirty-rect indoor restore and mask/flip caches (no Blitter/HScroll assumptions) so ST, Mega STE, TT, and Falcon all benefit safely.
   - Guard/preserve `$fffa11` TOS bits on exit (`$18be`) and keep `60 Hz` handling (`$19f8`, `$154c`) intact.
