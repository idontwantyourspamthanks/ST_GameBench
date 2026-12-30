# Chase HQ — Baseline VBL Budget & CPU Hotspot Analysis

Measured on **1 MB 8 MHz Atari STE (TOS 1.62, PAL 50 Hz = 160,256 cycles/VBL)** booted from an auto-booting 8 MB HDDRIVER ACSI `.img` (`--gemdos-drive skip --acsi 0=...`). All originals under `originals/CHASEHQ/` remain untouched.

## 1. Loader & 1 MB STE Memory Map

- **Source release**: PP's Feb 2011 Gamex HD conversion (`START.TOS` + `CHASEHQ.PCH` + `D15R_H5.FIC` + `GXUT251.PRG` + `CHQ`).
  - `GXUT251.PRG` has the exact same MD5 (`a11524e0e0dcd77325c33120b7a1d0f6`) as Hunter's Gamex loader.
  - `START.TOS` + `D15R_H5.FIC` **requires** a real ACSI/IDE/SCSI hard-disk driver (PP, AHDI, HDDRIVER); it drops to the TOS desktop after the title artwork under Hatari GEMDOS `C:` emulation.
  - **`CHQ` (409,600 bytes) is a complete standalone bootable raw floppy** (80 tracks × 1 side × 10 sectors, boot checksum `$1234`). Tested directly via `--disk-a` on a scratch copy in `/tmp`: boots straight to the Ocean/Taito Chase HQ title artwork and loads from track `$3C`.
- **In-game RAM layout** (`work/dumps/ram_game.bin`, Stage 1 cruise at 202 km/h):
  - `$000400..$01ffff`: Main game code, tables, and variables (all profile PCs lie in `$0015c2..$01d152`).
  - `$020000..$027fff`: Screen buffer A (32 KB, ST-Low 320×200×4bpp).
  - `$028000..$02ffff`: Screen buffer B (32 KB). Flip register is **`$ff8203`** (`eori.b #$80, d0` at `$29e8`).
  - `$030000..`: Pre-shifted cityscape/background buffers and sprite/stage assets.
  - **Free zero blocks ≥16 KB** (from `ram_game.bin` snapshot — `[INFERENCE]`: must verify untouched across all stages/loads before placing code or buffers):
    - **`$0a2000..$0aefff`** (**52 KB contiguous** — large enough for a 32 KB triple buffer + patch payload)
    - `$0b9000..$0bffff` (28 KB)
    - `$0f3000..$0f6fff` (16 KB)
- **Active interrupt vectors**:
  - `$068` HBL: `$07f8e0` (`rte` stub installed by boot sector)
  - `$070` VBL: `$001d28`
  - `$114` Timer C (YM2149 sound/SFX): `$002086`
  - `$118` IKBD/ACIA: `$001f5e`
  - `$120` Timer B (sky palette split): `$001fe2`
- **Controls confirmed**: `Up` accelerates (not `Control_R`), `space` starts Stage 1 from attract mode, `Return` skips the Nancy radio briefing.

## 2. Baseline Frame Timing & VBL Budget

| Snapshot / Run | CPU Clock | VBLs | Flips | FPS | VBLs/Frame | Total Cyc/Frm | VBL Wait (`$29d8-$29f5`) | `dbra #$bb7` (`$1744`) | Active Work (no wait/delay) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `stage1_cruise.sav` (202 km/h straight) | 8 MHz | 500 | 126 | **12.60** | **3.97** | 597,897 | 84,293 (14.10%) | 36,929 (6.18%) | **476,675** (2.97 VBL) |
| `stage1_busy.sav` (3 cars, giant tree, curve, 110 km/h) | 8 MHz | 500 | 136 | **13.60** | **3.68** | 554,705 | 93,112 (16.79%) | 32,362 (5.83%) | **429,231** (2.68 VBL) |
| `stage1_cruise.sav` (300 VBL clock test) | 8 MHz | 300 | 75 | **12.50** | **4.00** | — | — | — | — |
| `stage1_cruise.sav` (300 VBL clock test) | 16 MHz | 300 | 100 | **16.67** | **3.00** | — | — | — | — |

*(Note: Hatari CPU profile averages ~150,670–150,880 CPU cycles/VBL because some bus/interrupt overhead is outside PC accounting; 1 full PAL VBL is ~160,256 cycles. `stage1_busy.sav` ran slightly faster than `stage1_cruise.sav` because the player car clipped the grass/tree at 110 km/h and drew a shorter road horizon.)*

### Critical Timing Findings
1. **Hard-coded 3-VBL minimum frame cap**:
   - The main loop calls `moveq #$3, d0; bsr.w $29d8` at `$1854`, `$1878`, and `$1896` (and `moveq #$4, d0` at `$18be` for a secondary mode).
   - `$29d8` waits until the VBL counter `$21a1 >= d0`, flips `$ff8203 ^= $80`, and then **spins on `cmp.b $8207.w, d0; bne.b $29f0`** until the Shifter latches the new buffer.
2. **Game speed IS frame-rate-coupled** while `TIME` runs on VBL:
   - After 300 VBLs (6.0 s) from `stage1_cruise.sav` with `Up` held:
     - **8 MHz (12.50 fps)**: `DISTANCE 925`, `SCORE 4300`, `TIME 48`
     - **16 MHz (16.67 fps)**: `DISTANCE 910`, `SCORE 5060`, `TIME 47`
   - Any optimization that drops the frame time from 4 VBLs to 3 VBLs (or 2 VBLs) **must also preserve/decouple simulation rate** (fixed timestep or scaled step deltas) so the game does not run 33–100% too fast.

## 3. Ranked CPU Hotspots (`stage1_cruise.sav`, 8 MHz STE, 500 VBL, 126 flips)

Total profiled cycles: **75,335,072** (active excluding `$29d8-$29f5` VBL wait: **64,714,108**).

| Range | Routine / Role | Cycles | Cyc/Frm | % Total | % Active | Peak PC | Evidence / Inner Loop |
|---|---|---:|---:|---:|---:|---:|---|
| `$00aebc-$00b1a6` | Road projection & scanline dispatch | 12,858,040 | 102,048 | 17.07% | 19.87% | `$00af96` | 75-row loop runs 2× `mulu.w d0, d3; lsr.w #4, d3` (`$af96`, `$afa6`); `$b066` draws 100 road lines via jump table `$b0ec` |
| `$005ad4-$005cbe` | Masked software sprite drawer | 10,726,872 | 85,134 | 14.24% | 16.58% | `$005c02` | Runtime `ror.l d6, d1/d2/d3` + runtime mask OR/NOT for 3-plane sprites masked onto 4 planes (`$5b90-$5c22`) |
| `$0029d8-$002a42` | Frame flip & VBL wait spin | 10,641,784 | 84,459 | 14.13% | — | `$0029f0` | `cmp.b $8207.w, d0; bne.b $29f0` (84,293 cyc/frm pure spin) |
| `$00b232-$00b49e` | Road kerb/grass span draw | 7,024,092 | 55,747 | 9.32% | 10.85% | `$00b24e` | `movem.w d0/d2/d4/d6, -(a0)` edge/kerb writes |
| `$007590-$00775c` | HUD BCD digit/text plotter | 5,614,916 | 44,563 | 7.45% | 8.68% | `$007668` | 44-instr/row loop (`$75da-$7668`) doing `btst.b #0..3, d4/d2/d3` inside the 8-row loop! |
| `$00cb0a-$00ccea` | Background cityscape copy & grass fill | 5,156,408 | 40,924 | 6.84% | 7.97% | `$00cc76` | Row-by-row `movem.l` cityscape copy + 4× `movem.l d0-d6/a3-a5, -(a0)` solid grass fill (`$cc76-$cc82`); on `busy`, `$c83e-$c878` alone is 26,196 cyc/frm (4.72%) |
| `$0015c2-$001884` | Main loop + **`dbra #$bb7` delay** | 4,835,624 | 38,378 | 6.42% | 7.47% | `$001744` | **`move.w #$bb7, d0; dbra d0, $1744`** = **36,929 cyc/frm** (6.18% total!) |
| `$004e56-$0053be` | Sprite Z-sort & dispatch | 3,028,220 | 24,033 | 4.02% | 4.68% | `$004f94` | Inline sorting network over sprite slots (`$4e9a`), calls `$5ad4` |
| `$008628-$008cb6` | Traffic / scenery object logic | 2,093,112 | 16,612 | 2.78% | 3.23% | `$008716` | Main loop calls `$8628`, `$878a`, `$8e3e`, `$9184` |
| `$005d52-$005e00` | Additional sprite blit path | 2,064,760 | 16,387 | 2.74% | 3.19% | `$005d72` | Secondary masked sprite path |
| `$0077ea-$0078da` | HUD/gauge helper | 1,895,488 | 15,044 | 2.52% | 2.93% | `$0078c2` | HUD element rendering |
| `$00aad0-$00ad2e` | Road ring buffer / curve setup | 1,336,632 | 10,608 | 1.77% | 2.07% | `$00acf8` | Prepares curve/elevation ring data |
| `$006220-$006340` | Sprite/clipping helper | 1,255,152 | 9,962 | 1.67% | 1.94% | `$006240` | — |
| `$00cf78-$00cfb6` | Road stripe color/pattern selector | 1,054,564 | 8,370 | 1.40% | 1.63% | `$00cfb6` | Selects light/dark road & kerb bit patterns |
| `$01ce4c-$01d152` | Music/SFX engine | 1,038,432 | 8,242 | 1.38% | 1.60% | `$01d08c` | Plus `$1c910-$1ccf8` (3,745 cyc/frm, 0.63%) |
| `$001fe2-$002084` | Timer B raster ISR | 1,015,200 | 8,057 | 1.35% | 1.57% | `$001fe2` | Sky gradient splits writing only PAL9 (`$ff8252`) |
| `$001d28-$001f40` | VBL ISR | 581,364 | 4,614 | 0.77% | 0.90% | `$001f3c` | Counters, audio tick, BCD TIME countdown (`$8620`) |

Also note: the main loop calls `jsr $1b1aa.l` 12× per frame (`$1760..$17a2`), which incrementally pre-shifts the cityscape background bitplanes (`$30000`) by 4 px per step using `ror.l #4` (`$1af16`). Its steady-state cost is small (not in top 25).

## 4. Hardware Scan (`tools/hwscan.py`)

`python3 tools/hwscan.py ram_game.bin --base 0x0 --range 0x400-0x20000 --hide-low`:
- **0 critical findings**, 25 total accesses (2 pointer loads):
  - **YM2149 (`$ff8800/$ff8802`)**: Timer C ISR (`$2086`) uses **safe `movep.w`** pairs (no Falcon-crashing `$ff8804/06` `movep.l` mirrors!).
  - **Palette (`$ff8252`)**: Timer B ISR (`$1fe2`) updates only PAL9 for the blue sky bands (`$1ff8`, `$2040`).
  - **MFP Timers & IRQ (`$fa07`, `$fa09`, `$fa13`, `$fa15`, `$fa1b`, `$fa21`)**: Timer B raster control and Timer C one-shot stop.
  - **IKBD ACIA (`$fc02`)**: `$1f68` (keep any future STE Blitter HOG bursts ≤0.5 ms to avoid starving ACIA).
  - **Vector `$24`**: written at `$406`.
  - **No Blitter, no STE DMA sound, no enhanced joypad, no TT/Falcon registers** in the original game.

## 5. Ranked VBL Budget Optimization Opportunities

Current active work (cruise) is **~476,675 cyc/frm (2.97 VBLs)** plus `dbra #$bb7` (**36,929 cyc/frm**) plus VBL wait (**84,293 cyc/frm**) = **3.97 VBLs (12.6 fps)**.

1. **Remove / investigate `$1740` `dbra #$bb7` delay loop** — **~36,900 cyc/frm (0.23 VBL)** [measured cost, purpose TBD].
   - Sits directly after a 6-byte LFSR update (`$1722..$173a`) and before road ring updates (`$a8b0`). Likely a leftover tuning delay — verify no beam-race/audio dependency before NOPping.
2. **Triple buffering (reclaim VBL wait spin)** — **up to ~84,000–93,000 cyc/frm (0.52–0.58 VBL)** `[INFERENCE]`.
   - 52 KB contiguous zero RAM exists at `$0a2000..$0aefff` (verify across all stages). Eliminates spinning on `cmp.b $8207.w, d0` at `$29f0`.
   - **Immediate milestone**: #1 + #2 alone drop cruise from **~3.97 VBL (12.6 fps)** straight down to **~3.0 VBL (16.67 fps locked)** on stock 8 MHz STE!
3. **Rewrite HUD BCD digit/text plotter (`$75da-$7668`)** — **est. ~35,000–38,000 cyc/frm saved (~0.23 VBL)** `[INFERENCE]`.
   - `btst.b #0..3, d4/d2/d3` is evaluated **8× per character (once per scanline)** even though colors are constant for the whole glyph. Hoisting color masks out of the row loop or using a small pre-expanded glyph table cuts 44 instr/row to ~4–6 instr/row. (Note: `$7dfa` already dirty-checks SCORE and HIGH SCORE with a 2-frame counter, so the cost comes from SPEED/DISTANCE/TIME updating nearly every frame.)
4. **Optimize masked sprite drawer (`$5b90-$5c22` & `$5d52`)** — **est. ~35,000–55,000 cyc/frm saved (~0.22–0.34 VBL)** `[INFERENCE]`.
   - Runtime `ror.l d6, d1/d2/d3` (up to ~114 cycles/word just shifting!) plus runtime mask OR/NOT on every word.
   - Options: (a) **STE Blitter** hardware barrel shifter + mask AND/OR (keep bursts short for IKBD/Timer B, CPU fallback for ST/Mega STE/TT/Falcon); (b) on 68000, pre-compute masks and/or use `swap`+shift-left for `d6 > 8`.
5. **Optimize road projection (`$af90-$afaa`)** — **est. ~30,000–50,000 cyc/frm saved (~0.19–0.31 VBL)** `[INFERENCE]`.
   - Eliminating or table-replacing the 2× `mulu.w d0, d3; lsr.w #4, d3` per scanline (75 rows = 150 `mulu.w` calls/frame, ~7,200+ cycles per multiply batch plus overhead) and tightening loop/address math.
6. **Cityscape copy & solid grass fill (`$cb0a-$ccea`, `$c83e-$c878`)** — **est. ~15,000–25,000 cyc/frm saved (~0.10–0.16 VBL)** `[INFERENCE]`.
   - Measure STE Blitter vs `movem.l` for the 160-byte solid grass scanline fills (`$cc76-$cc82`) and cityscape copies (remember Mega STE cache-clear warning!).
7. **Target Milestones (1 MB 8 MHz STE, 50 Hz)**:
   - **Baseline**: 3.97 VBL/frame (**12.6 fps**) cruise.
   - **Locked 3 VBLs (16.67 fps, +33%)**: #1 (`dbra #$bb7`) + #2 (triple buffer) + #3 (HUD plotter) — ~400–430k active cyc/frm (comfortable headroom below 480k!).
   - **Locked 2 VBLs (25.0 fps, +100%!)**: Requires total active work ≤ **~310,000 cyc/frm** — achievable if #1–#6 together shave ~170k+ cyc/frm off the 477k active baseline (plus lifting `moveq #3, d0` at `$1854/$1878/$1896` and adding fixed-timestep / delta-scaled simulation!).

## 6. Decoupling Frame Rate & 2-VBL (25 fps) STE Investigation (Measured)

### A. Verified Loader & Free RAM
- **Direct binary mapping**: `CHQ` is uncompressed and linear for the main game code: **`CHQ offset = RAM address + $101c`** (verified byte-exact for `$1740`, `$1854`, `$1878`, `$1896`, `$29d8`, `$75d8`, `$7832`, `$af54`, `$cf78`).
- **Free zero RAM verified across `attract.sav`, `stage1_cruise.sav`, AND `stage1_busy.sav`**:
  - **`$0a2000..$0aefff`**: `0 / 53,248` nonzero bytes (**52 KB contiguous** — holds a 32 KB triple buffer + up to 20 KB patch payload).
  - **`$0b9000..$0bffff`**: `0 / 28,672` nonzero bytes (**28 KB contiguous** — ideal for precomputed 1-plane sprite masks on STE Blitter).
  - *(Still verify untouched during stage transitions/ending/speech before shipping.)*

### B. Fixed-Timestep Frame-Rate Decoupling Architecture
The main loop (`$1748..$17fc`) is **already cleanly split** into simulation vs rendering, and even has an existing **skip-render flag (`$18fa`)**:
- **Simulation**: `$1748..$17d0` (`$a8b0`, `$a9b0`, `$aafc` road ring updates; `$1ae98`/`12×$1b1aa` cityscape pre-shift; `$30ee` physics/accel → `$92b6` speed & `$92b4 = (speed>>16)/17` road step; `$ab80`, `$b034`, `$10c64`, `$8628`, `$878a`, `$8e3e`, `$9184` traffic/criminal/FX) + `$17fc..$1838` counters (`$a844`, `$18fc`, `$a842`, `$cdf6`, `$a846`, `$18fe`).
- **Render**: `$17de..$17f8` (`$b066` cityscape/grass/road, `$4e9a` sprites, `$7dfa`/`$7f9c` HUD — skipped when `$18fa != 0`!).
- **Clock**: `$2196.w` is incremented at the top of VBL ISR `$1d34`.
- **Standard `st-game-speedup` Option A plan**:
  - Drive logic from a free-running VBL accumulator on `$2196.w` at `TICK_VBLS = 3` (**16.67 Hz** = the programmer's original `moveq #3, d0` design speed at `$1854/$1878/$1896`; configurable to `4` = 12.5 Hz if matching stock 8 MHz speed).
  - When ahead (`accum < TICK_VBLS`), wait for next tick (or render extra interpolated frame in future 25 fps partial-B mode with 2/3× step scaling on `$92b4` + remainder accumulator).
  - When behind (`accum >= 2 * TICK_VBLS`), set `$18fa` to run a logic-only tick and skip rendering (clamped to prevent spiral-of-death after pauses/loads).
  - Note: HUD dirty-check counters (`$8602..$8606` set to `2` in `$7e1c..$7f30`) must be bumped `2 → 3` if triple buffering is enabled.

### C. Measured Prototype Results (1 MB 8 MHz STE, `stage1_cruise.sav`, `Up` held, 500 VBL)
Assembled with `vasmm68k_mot` to `$0aa000` ([`work/scratch/chq_bench.s`](../scratch/chq_bench.s), 1,052 bytes), tested live in Hatari:

| Variant | FPS | VBLs/Frame | `wait/frm` | `dbra/frm` | `hud/frm` | `road+stripe/frm` | **ACTIVE/frm** |
|---|---:|---:|---:|---:|---:|---:|---:|
| **Stock baseline** | **12.60** | 3.968 | 87,274 | 36,649 | 60,738 | 164,468 | **474,197** (3.15 VBL) |
| `+ hud_fast` (8×8 + 16-row) | **14.20** | 3.521 | 46,850 | 37,594 | **30,191** | 166,410 | **446,975** (2.96 VBL) |
| `+ no_delay` + `stripe_fast` (`cap=3`) | **15.40** | 3.247 | 57,943 | **16** | 30,029 | **158,493** | **431,270** (2.86 VBL) |
| `+ hud_trans_fast` (`STAGE 1`, `cap=2`) | **15.60** | 3.205 | 61,229 | **16** | **24,490** | ~158,493 | **422,408** (**2.80 VBL**) |

- **Already measured & saved**: **−88,438 cyc/frm** (from 510,846 total active+`dbra` down to **422,408 cyc/frm = 2.80 VBLs**)!
- **Visual check**: `ab_all4_cap2.png` confirmed all HUD text, `STAGE 1`, digits, road, kerbs, and sprites render cleanly.
- **Note**: `nodelay_hud_stripe` hits **2.80 VBLs active** yet only 15.60 fps solely because of **double-buffer `$8207` VBL spin (`61,229 cyc/frm`)** on frames that slightly overshoot 3 VBLs. Adding the **triple buffer at `$0a2000`** immediately locks **3.00 VBLs = 16.67 fps** (+33% over stock 12.5 fps!).

### D. Honest 2-VBL (25.0 fps) Budget Feasibility on 1 MB 8 MHz STE
- **Remaining gap from prototype (`422,408`) to 2-VBL budget (`~301,340` Hatari-accounted CPU cycles)**: **~121,000 cyc/frm**.
- **Complete sprite measurement** (cruise):
  - Player car pre-masked (`$5b18-$5b78`, ~58 rows/frm, 4 dst words/row): **22,348 cyc/frm** (385 cyc/row). Note: 8 MHz STE Blitter 7-pass (4 mask AND + 3 plane OR) is ~336 cyc/row — barely faster (~2.8k cyc/frm).
  - Unshifted 1-word sprites (`$5b90`, `$5bf2`, `$5c64`, ~190 rows/frm): **~52,000 cyc/frm** (~269 cyc/row). Runtime `ror.l d6` + mask OR/NOT. With a precomputed 1-plane mask in `$0b9000` + STE Blitter skew (`1 src → 2 dst`, 7 passes × 20 cyc = ~140–160 cyc/row), est. **~20–25k saved** `[INFERENCE]`.
  - Unshifted 2-word (`$5d72`, ~31 rows/frm = 525 cyc/row) & 4-word (`$6240`, ~10 rows/frm = 995 cyc/row): **26,220 cyc/frm**. STE Blitter est. **~224–392 cyc/row → ~12–16k saved** `[INFERENCE]`.
  - Note: HUD turbo/siren icons (`$50d4-$5160`) are also drawn through the slow `$5bf2`/`$5c64` path every frame!
- **Complete road fill & bus-floor measurement**:
  - 100 scanlines × 160 bytes = 16,000 bytes (8,000 words).
  - Hardware bus floor: **~32,000 cyc** (Blitter) / **~40,000 cyc** (CPU `movem.l`). Currently `$b0ec-$b49e` already uses unrolled `movem.l d2/d4-d6, -(a0)`!
  - Real remaining road overhead to attack: projection `$aebc-$b033` (**53,476 cyc/frm**, est. **−18–25k** via register hoisting + `mulu.w` LUT `[INFERENCE]`) + setup/clip/kerb overhead (**~60k above bus floor**, est. **−15–25k** `[INFERENCE]`).
- **Remaining subsystems**:
  - Cityscape copy & grass fill (`$c700-$cf77`, 41,239 cyc/frm): STE Blitter 2-D copy/fill est. **−8–14k** `[INFERENCE]`.
  - Remaining HUD (`24,490 cyc/frm`): check `$79a6` / `$77ea` / remaining `$76c8` paths — est. **−6–10k** `[INFERENCE]`.
- **Conclusion**:
  - **All pixel-identical STE optimizations combined**: est. **−65,000 to −103,000 cyc/frm** further → **`~319,000–357,000 cyc/frm` (2.11–2.37 VBLs)**.
  - **Locked 3 VBLs (16.67 fps on 8 MHz STE)**: **100% achievable right now** with ~100–130k cycles of headroom!
  - **Locked 2 VBLs (25.0 fps on 8 MHz STE)**: **~18–56k cycles short** with pure pixel-identical changes alone — achievable with **16 MHz Mega STE / TT / Falcon** effortlessly, OR on **8 MHz STE** only if we find additional sprite/road culling or user-approved visual tradeoffs (e.g., 2× vertical road stripe band updates or skipping static HUD icon redraws / alternate-frame background).

## 7. Implemented Build (`chqpatch.py` + `chq_patch.s`) & Measured 2-VBL Results

### A. Dual Delivery Point (HD + Standalone Floppy)
- **HD (`START.TOS` + `CHQPATCH.BIN`)**: `START.TOS` is unpacked via `tools/pp_depack.py` (33,958 B) and patched at `+$0000` (`bsr.w $7fd0`) with a 128-byte PC-relative `Fopen`/`Fread`/`Fclose`/`Supexec(chq_init)` stub in reloc-free zero space (`+$7fd0..+$836b`). Loads `CHQPATCH.BIN` (2,320 B) into **`$0aa000`**, probes STE Blitter safely (BERR-guarded), clears `BUF2` (`$0a2000`, 32 KB), and writes `'CHQO'` marker to **`$0adff8`** *(NOT `$0afff8` — `$0af000..$0b0fff` holds live Gamex/game data!)*.
- **Standalone floppy (`CHQ`)**: Track 0 boot sector `$0088` hooks `$0100` (`$7f8ec`, 72 B) to `Floprd` Track 0 sectors 2–9 into `$0aa000` and call `chq_init` (`CHQO` verified on floppy boot too; `START.TOS` bypasses `CHQ`'s boot sector on HD).
- **Bonus compatibility finding**: `$000f32` has a hard 60 Hz hang (`btst.b #1, $ffff820a.l; beq infinite_loop`).
- **HUD trap fix**: `hud_trans_fast` (`$76da`) originally jumped back into `$76e2` for non-red/white colors, which broke when `dbra d7, $76dc` landed inside our `jmp $0aa010` on the attract screen; fixed with a self-contained fallback loop.

### B. Verified Phase 1 Lock & World-Rate Equality (`hd_p1_cruise.sav`, `tick_vbls = 3`)
| Machine | Clock | VBLs | Flips | FPS | VBL/Frame | `dist ($a842)` | Idle Wait |
|---|---:|---:|---:|---:|---:|---:|---:|
| **Stock 8 MHz STE** (`stage1_cruise.sav`) | 8 MHz | 300 | 75 | **12.50** | 4.00 | *(925 BCD)* | — |
| **Patched 8 MHz STE** (`hd_p1_cruise.sav`) | 8 MHz | 300 | **100** | **16.67** | **3.000** | **4390** | 58,366/frm (13.5%) |
| **Patched 16 MHz STE** (`hd_p1_cruise.sav`) | 16 MHz | 300 | **100** | **16.67** | **3.000** | **4399** | 458,194/frm (52.9%) |

- **Speed decoupled** across 8 MHz vs 16 MHz (`dist` delta 0.2%, exact 100 vs 100 frames) and **+33.3% FPS locked on 1 MB 8 MHz STE**!

### C. Measured Phase 2: `road_proj_fast` + Real STE Blitter `spr1w_blt` (`p2_fixed.sav`, heavy curve + 3 cars + trees)
- **Major discovery in `road_proj`**: Both `wL` (`$92e4`) and `wR` (`$96e4`) are **constant `40`** across all 1,024 entries! So `(d0 * 40) >> 4 == (d0 * 5) >> 1` replaces both `mulu.w`s + shifts cleanly (with exact `mulu.w` fallback for any non-40 width).
- **Major real-hardware Blitter catch (`NFSR` + `bus_word`)**:
  - First `spr1w_blt` build drew solid black rectangles on distant 1-word sprites. Root cause verified in Hatari `blitter.c` line 575: with `FXSR=0, NFSR=1`, word 1 skips reading source and pulls `BlitterState.bus_word` (the screen's `D` word on RMW ops!) instead of `0`.
  - Fix: set `endmask1 = $ffff >> skew` and `endmask3 = ~endmask1` (leaving vacated bits untouched on both `op=4 ~S&D` and `op=7 S|D`). Visually verified spotless in `work/shots/p2_fixed_8mhz.png`!

**Apples-to-apples 4-way profile (`p2_fixed.sav`, 8 MHz STE, 300 VBL, 100 flips)**:

| Variant | Total Cyc/VBL | Wait Cyc/VBL | **ACTIVE Cyc/Frm** | `orig_1w` | `blt_1w` | `orig_proj` | `rp_fast` |
|---|---:|---:|---:|---:|---:|---:|---:|
| `blt_OFF + road_proj_OFF` | 144,599 | 2,708 (1.9%) | **425,675** | 46,739 | 565 | 47,237 | 1,330 |
| `blt_ON  + road_proj_OFF` | 144,699 | 4,000 (2.8%) | **422,098** | 13,087 | 27,581 | 47,751 | 1,318 |
| `blt_OFF + road_proj_ON`  | 144,199 | 3,083 (2.1%) | **423,349** | 45,303 | 530 | 394 | 44,851 |
| **`blt_ON + road_proj_ON`** | **143,834** | **4,705 (3.3%)** | **417,384** | **13,462** | **28,093** | **389** | **44,380** |

- **Measured real wins**:
  - `spr1w_blt` net win: **~−4,300 cyc/frm** (7 Blitter passes = 14,588 cyc/frm + CPU mask build/setup = 13,505 cyc/frm vs 31,841 CPU replaced).
  - `road_proj_fast` net win: **~−4,300 cyc/frm** (the 2× `mulu.w` were ~6,200 cyc/frm total; the remaining ~38k is loop overhead + slope lookup + `movem.w` table fill).
- **2-VBL (25.0 fps) Verdict**:
  - **16 MHz STE / Mega STE**: `tick_vbls = 2` hits **LOCKED 25.00 fps (2.000 VBLs/frame)** with **35.7% idle headroom** (`p2_16mhz_2vbl.png`!).
  - **1 MB 8 MHz STE**: Current heavy-curve active work is **417,384 cyc/frm (2.90 VBLs)** vs the real 2-VBL ceiling of **~287,668 cyc/frm** (**~130,000 cyc/frm gap**).
  - Realistic remaining **pixel-identical** STE gains (`2w` Blitter −10–12k, cached masks −5k, tighter `road_proj` −6–8k, road setup/kerb −15–25k, bg/grass Blitter −6–8k) total **~42–58k cyc/frm** → **~360–375k cyc/frm (~2.5 VBLs)** — **not enough for pure pixel-identical 2 VBLs on 8 MHz STE**.
  - **Path to true 25 fps (2 VBLs) on 8 MHz STE** requires either **visual tradeoffs** (e.g. half-height doubled road scanlines saving ~60–75k+ cyc/frm) or finding major algorithmic culling; **otherwise**: ship **locked 3 VBLs (16.67 fps, +33%)** on 8 MHz ST/STE and **locked 2 VBLs (25.0 fps, +100%)** on 16 MHz+ Mega STE/TT/Falcon (with exact 2/3× step scaling!).

## 8. Milestone 5: Horizon-Flash & Stage 2 Fixes + Bottom-Dashboard Layout (`bar_mode=1`, 25.0 fps on 1 MB STE)

### A. Root Causes & Fixes
- **Horizon flashing**:
  1. Replaced all Blitter HOG `$c0` writes (`spr_blt_common`, `city_blt`, `blt_aligned_4mask`, `turbo_stamp`, `car_comp`) with interrupt-safe non-HOG helper `blt_run` (`$80` + `bset #7` restart loop, yielding every 64 bus accesses ≈ 256 cyc / 0.50 scanlines so Timer B HBL sky-gradient splits, VBL, and IKBD ACIA are never starved). Removed `city_blt`'s 6-row chunk loop.
  2. Synchronized per-buffer `disp_21ac`/`disp_21ae`/`back_21ac`/`back_21ae` between `sky_clear_dirty` and `tb_flip`.
  3. Fixed `sky_clear_dirty` 1-frame-late clear bug (`d2 = min(sky_dirty_top[buf], buf_spr_min_y[buf])`, clamped `>= 0` in bar mode / `>= 20` in classic mode) and moved `buf_spr_min_y` tracking in `spr_blt_common` before the `cfg_flags2`/`has_blitter` fallback (negative-Y clamped to 0) so ST and Mega STE track tall sprites too.
- **Stage 2 glitches** (stale sprites, black HUD flash, black top-sky flash):
  1. Added `flush_blt_caches` + `last_cache_stage` check in `road_entry` (flushes `BLT_CACHE1/2`, clears `tb_init_done`, resets `stg_cached_num=-1`, `turbo_valid=0`, `turbo_bar_cnt[0..2]=-1` on stage change).
  2. Fixed `tb_flip` `BUF2` init to copy `$0018f2` (freshly drawn frame with new stage HUD) instead of `$0018ee` (black briefing).
  3. Bumped static HUD init dirty counters `$7d54` and `$7dd2` (`7002` → `7003`) in `chqpatch.py`.
  4. Added `y = 0..79` (`$3200(a5)` down to `$0000(a5)`) sky color 9 (`$ffff0000`/`$0000ffff`) fill in `bar_init_one` before filling the bottom bar so `BUF0`/`BUF1`/`BUF2` never retain black briefing pixels in the upper sky on stage start. *(Verified: `BUF0/1/2` at `y=10` and `y=34` all `ff ff 00 00 00 00 ff ff`; ST `y=0..33` `(136,136,136)` on all 6 consecutive Stage 2 frames with identical center transitions `[34, 38, 42, 46, 50, 54, 58]`.)*

### B. 32-Row Solid Black Bottom-Dashboard Layout (`cfg_flags2` bit 4 = `$0010`, `--no-bar` to disable)
- **Bar region**: `y = 168..199` (32 rows × 160 B = 5,120 B) filled with color 1 (black on all 5 stages and tunnels).
- **HUD positions**:
  - Turbo icons (0..3): `x=8,28,48`, `y=177..190` (static per-buffer `turbo_bar_cnt[3]` cache with Blitter + CPU fallback)
  - `SCORE` label: `x=80, y=174` (`$6ce8`); digits (`$861c`): `x=72, y=185` (`$73c1`)
  - Big `TIME` (`$8620`): `x=144, y=173` (`$6c68`)
  - `SPEED` (`$8624`): `x=184, y=176` (`$6e59`); `km/h` (`$8494`): `x=216, y=176` (`$6e69`)
  - Compact `DIST` label: `x=248, y=174` (`$6d39`); digits (`$8622`): `x=288, y=174` (`$6d50`)
  - `STAGE`: `x=256, y=186` (`$74c0`); digit: `x=304, y=186` (`$74d8`, static init, 0 cyc/frm runtime)
- **Viewport & clipping**:
  - `car_comp` + 5 attached effects (`$3fb4,$3fce,$3fe8,$406a,$4084`) shifted `−30 px`.
  - 32-row bottom clip on normal road (`$b088`), fork (`$b4ac`), tunnel entry (`$10f48`), tunnel interior (`$11f4a`), tunnel exit (`$12382`), and sprites (`$538c/$539c/$5284/$528e`: `$c8/$c7` → `$a8/$a7`).
  - Auto `cfg_tick_vbls = 2` on 8 MHz STE when `has_blitter = 1` and `bar_mode = 1`.
  - `road_proj_fast` left untouched (its `$96(a2)`/`$12e(a2)` outputs are read by sprite projection).

### C. Option A Expanded 12 KB Payload Memory Map (`payload=9,302 / 12,280 B`)
- `$0a2000..$0a9fff`: `BUF2` (32 KB)
- `$0aa000..$0acff7`: payload (`9,302 / 12,280 B`, 2,978 B free; floppy BSS `CHQ[$00e400..$011c33]`)
- `$0acff8..$0acfff`: `'CHQO'` init marker *(moved from `$0abff8`)*
- `$0ad000..$0adfff`: `BLT_CACHE1` (4 KB: 16 × 256 B)
- `$0ae000..$0aefff`: `BLT_CACHE2` (4 KB: 2 × 2,048 B)
- `$0af000..$0b0fff`: LIVE DATA — DO NOT TOUCH
- `$0b9000..$0bcfff`: `KERB_R_TBL` (16 KB)
- `$0bd000..$0bdfff`: `CAR_COMP_BUF` (4 KB)
- `$0be000..$0bffff`: `TURBO_STAMP`, `HUD_CACHE_BUF`, `SKY_STATE_BUF`, `STG_SCRATCH`

### D. Verified Multi-Machine Matrix & Performance
| Target | Config | Marker | `tv` / `blt` | Performance | Status |
|---|---|---|---:|---|---|
| **1 MB 8 MHz STE HD** (Stage 1, TOS 1.62) | `flags=$07 flags2=$1f` | `'CHQO'` (`$0acff8`) | `2` / `1` | **25.00 fps (2.00 VBL/f)** locked @ 197 km/h; sky tears = 0 (`[68..116]`) | PASS ([m5_ste_s1.png](../shots/m5_ste_s1.png)) |
| **1 MB 8 MHz STE HD** (Stage 2, TOS 1.62) | hot Stage 1 caches | `'CHQO'` (`$0acff8`) | `2` / `1` | **18.5 fps (2.70 VBL/f)**; `BUF0/1/2` sky OK, 0 black flashes | PASS ([m5_ste_s2.png](../shots/m5_ste_s2.png)) |
| **4 MB 8 MHz STE HD** (`--fast-boot no`, TOS 1.62) | `flags=$07 flags2=$1f` | `'CHQO'` (`$0acff8`) | `2` / `1` | 3s Up: `SCORE 0→$00012100`, `DIST $1013→$1003` | PASS ([m5_ste4mb_s1.png](../shots/m5_ste4mb_s1.png)) |
| **1 MB 8 MHz ST HD** (TOS 1.04) | CPU fallback | `'CHQO'` (`$0acff8`) | `3` / `0` | **16.75 fps (2.99 VBL/f)**; 3s Up: `SCORE 0→$00012200`, `DIST $1008→$0993` | PASS ([m5_st_s1.png](../shots/m5_st_s1.png)) |
| **2 MB 16 MHz Mega STE HD** (TOS 2.06) | 16 KB cache warm (`$ff8e21=$ff`) | `'CHQO'` (`$0acff8`) | `2` / `0` | **26.25 fps (1.90 VBL/f)** (`fps(200)=105 flips`) | PASS ([m5_megaste_s1.png](../shots/m5_megaste_s1.png)) |
| **1 MB 8 MHz STE Floppy** (`chasehq_floppy.st`) | standalone 400 KB | `'CHQO'` (`$0acff8`) | `2` / `1` | Cold boot → live Stage 1 spotless | PASS ([m5_floppy_s1.png](../shots/m5_floppy_s1.png)) |

- **Originals integrity**: `chqpatch.py verify` passed for all 6 files under `originals/CHASEHQ/`.

### E. Milestone 5B Fixes (Stage 1 Fork Crash, Floating Treetops, Box-Wipe Flicker & Stage 3 Bar)
- **Payload**: `9,372 / 12,280 B` (0 errors/warnings; `chqpatch.py verify` passed for all 6 files in `originals/CHASEHQ/`).
- **1. Fork / criminal crash (`illegal` @ `$0087fa`)**:
  - Root cause: `phys_traf_spd` (`$0087f6..$0087fb`) and `phys_crim_spd` (`$008b8a..$008b91`) were hooked mid-branch (`$87f4: bra.b $87fa`, `$8b88: bge.b $8b8e`), jumping straight into the middle of our `jmp` opcodes.
  - Fix: moved hooks cleanly to **`$0087e2`** and **`$008b84`** in `chqpatch.py` and handled both branches in `chq_patch.s` (`subi.w #$25,d1` at 25 fps when `$a820 != 0` or `$92d8 != 0`).
  - Whole-binary branch-target audit across all **56 patch sites** in `CHQ` (`$0400..$1e000`): **0** external branches land inside any patch range (only the 7 known replaced/self-contained loop bodies).
- **2. Flickering floating treetops above building level (and Stage 2 `BUF1` top sky)**:
  - Root cause: `$0021ae` is **`Y_a0 - 37`** (not `Y_a0`), leaving rows above the horizon uncleared (including `y=0..35` on Stage 2 `BUF1`), and `spr_blt_common` only tracked `buf_spr_min_y` when `d5 < 80`.
  - Fix: converted `d7` to `Y_a0 = $0021ae + 37` in `sky_clear_dirty` (keeping raw `$0021ae` in `back_21ae` for Timer B), computed `dbra` count `(Y_a0 - d2) - 1`, fixed `.sc_full` bar mode to `addi.w #36,d7`, and raised `spr_blt_common` tracking threshold to `cmp.w #120,d5`. Removed the now-unnecessary `y=0..79` fill from `bar_init_one`.
- **3. Level-start box-wipe flickering & Stage 2 → 3 blank bar**:
  - Root causes: (a) `bar_init_hud` overwrote all 3 buffers (including live `$0018ee`) during `$2d5e != 0` wipe frames; (b) `.double_orig` in `tb_flip` could alias `$18ee == $18f2`; (c) slow Stage 2 frames (2.70 VBL/f) could leave `$0018fa = $ff` (skip-render flag) armed entering Stage 3's wipe loop, skipping every `$29d8` flip until `$2af4` copied the zeroed `$18ee` over `$18f2`.
  - Fix: added `sf.b $0018fa` at entry of `bar_init_hud`, restricted `bar_init_hud` to `$0018f2` only while `$2d5e != 0` (clearing `tb_init_done`), and rewrote `.double_orig` to reset `BUF0`/`BUF1` together cleanly whenever either equals `BUF2`.
- **4. Latent crash guards & trailing score digit**:
  - `spr_blt_common`: bounds checks (`x <= -16*W`, `d7 < 0`, `x >= 320`) and top-edge clip (`d5 < 0`) moved **before** `buf_spr_min_y` tracking and Blitter/CPU fallback (so neither path ever writes below `BUF0`).
  - `car_attached_fx`: guarded `y >= 30` before subtracting `30`.
  - `tunnel_entry_clip` / `tunnel_int_clip`: changed `d6` `$63 → $43`, handled `$10c40+$10c3e <= 32` cleanly via `$011bc0`/`$011c42`, and removed bogus `subi.w #32,d7`.
  - `hud_bonus_pos`: clears `10(a1)` in bar mode so trailing `'0'` redraws in white after yellow bonus flashes.
- **Verified**:
  - Stage 1 trees & fork (`$a820=1`, steering through tree): ZERO crash, ZERO floating treetops, white `'0'` in `SCORE 10540` ([m5_ste_s1.png](../shots/m5_ste_s1.png)).
  - Stage 2 (from hot Stage 1 caches): `BUF0/1/2` `y=10`/`34` all `ff ff 00 00 00 00 ff ff` without any `bar_init_one` sky fill ([m5_ste_s2.png](../shots/m5_ste_s2.png)).
  - Stage 1 → 2 → 3 → tunnel (`$10c14=1`): `BUF0/1/2` `$6ce8` (`SCORE` label) all `ff ff 00 00 78 3c 00` on Stage 2, Stage 3, and tunnel entry; zero crash across tunnel states `1, 2, 3`.
  - ST 1 MB (`TOS 1.04`, CPU fallback): live Stage 1 + fork=1 spotless ([m5_st_s1.png](../shots/m5_st_s1.png)).

### F. Milestone 5C Fix: Intro & Stage-Load Music Hitches under Gamex HD Loader
- **Root cause (confirmed via `$1ca10` VBL-cadence traces on patched HD, original HD, and standalone floppy)**:
  - Standalone floppy (`chasehq_floppy.st`) had **0** VBL gaps across 1,760 intro music ticks (`FrameCycles` spread 684 cyc).
  - Gamex HD (`START.TOS`/`GXUT251.PRG` — both original and patched!) had **58 missed VBLs** across 10 ACSI disk reads at VBL `1368..1525` (~4.5 s into the intro music, with freezes up to **560–700 ms** and `FrameCycles` spread **32,340 cyc / HBL 1..64**):
    1. **20 missed VBLs** (`2` VBLs = `39.4 ms` per read with `SR = $2700`): Gamex's MFP timer-sampler loop (`$0c0452`: `lea $fa1f.w,a1; lea $fa23.w,a2; lea $fa25.w,a3; move.w #$12a9,d7` — 4,777 iterations). Chase HQ only uses Timer C (`$31` @ 5,015 Hz, period 0.20 ms).
    2. **38 missed VBLs**: during HDDRIVER ACSI reads, Gamex swaps `$70.w` from Chase HQ's `$00001d28` to its own 20-byte dummy VBL (`$0c0bb8`: increments `$466.w`/`$462.w` and `rte`), starving Chase HQ's 50 Hz YM2149 music tick (`$0001ca10`).
- **Fix (`install_gamex_vbl_hook` + `gamex_vbl_music`, hooked at `$001a3e`)**:
  - Dynamically reads Gamex's relocated base from `$00016a.l` when `$000168 == $41f9` (100% no-op on standalone floppy where `$000168 == $0000`; RAM-size-independent across 1/2/4/14 MB; flushes 68020/030 I+D caches if `det_cpu >= 20`).
  - Scans 4 KB from Gamex base and patches:
    1. Timer sampler immediate `$12a9 → $0080` (128 iters ≈ `1.06 ms` = 5+ wraps of 5 kHz Timer C; `0` missed VBLs + faster stage loads).
    2. Dummy VBL tail `addq.w #1,$452.w; rte` → `jmp gamex_vbl_music.l`, which runs `addq.w #1,$452.w`, guards `'CHQO'` + `$1d28` resident + `$1c81e != 0` + Timer C inactive (`$fa09` bit 5 == 0), and calls `jsr $0001ca10` before `rte`.
- **Payload**: `9,668 / 12,280 B` (0 errors/warnings; 0 branches in `CHQ` target `$1a40..$1a45`; `chqpatch.py verify` passed).
- **Verified**:
  - **1 MB 8 MHz STE HD (`sound=True`)**: Gamex `$0c0460 = $0080`, `$0c0bc6 = jmp $0ac58a`; missed VBLs across 900+ intro VBLs dropped **58 → 5** (0 gaps across all 8 earlier reads, only two 2–3 VBL blips during the final ACSI reads); `FrameCycles` spread dropped **32,340 cyc (`HBL 1..64`) → 552 cyc (`HBL 1..2`)**; delayed ticks (`> min+2000 cyc`) dropped **2 → 0**; Stage 2 HD load verified clean.
  - **4 MB STE HD (`--fast-boot no`, TOS 1.62)**: both Gamex patches applied cleanly, `'CHQO'`, `tv=2`, `blt=1`.
  - **1 MB STE Standalone Floppy**: `$168 = $0000` clean no-op, `'CHQO'`, `tv=2`, `blt=1`.
