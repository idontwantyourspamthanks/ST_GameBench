# Fire and Ice — 1 MB 8 MHz STE VBL Budget Breakdown

Captured live from `originals/FIREICE/` (PP's Feb 2012 HAGA conversion: `RUNME.TOS` + `HAGA` + `FIRA1.FIC`) in headless Hatari (`--machine ste --memsize 1024 --cpuclock 8 --tos tos/TOS_1_62.img --sound 50066 --joy1 keys`, PAL 50 Hz = **160,256 cycles/VBL**), via [`tools/probe_vbl.py`](../../tools/probe_vbl.py). Raw dumps and screenshots are archived locally under `work/dumps/` (git-ignored): `prof_idle.txt`, `prof_scroll.txt`, `prof_busy.txt`, `ram_lvl1.bin` (1 MB), `hw_state.json`, `hwscan.txt`, and `*.png` confirmation captures.

---

## 1. Headline Timing Summary

All three scenarios ran inside **live Level 1 gameplay** (after dismissing the zoomed-out `PACK THEM BAGS.` preview banner):

| Metric | **Standing Idle** (igloo, puppy, waterfall) | **Active Scrolling** (Right + jump + fire + seagull) | **Busy Action** (L/R combat + seagull hit) |
|---|---:|---:|---:|
| Profiled cycles | `23,274,848` | `23,284,380` | `23,363,188` |
| Distinct PCs | `2,381` | `7,483` | `6,512` |
| Effective VBLs (`160,256` cyc/VBL) | `145.24` (`145` VBL ISRs) | `145.29` (`145` VBL ISRs) | `145.79` (`145` VBL ISRs) |
| Buffer swaps (`$007634`) | `36` | `34` | `35` |
| **Presented FPS (VBLs/frame)** | **`12.39 fps` (`4.03` VBL/fr)** | **`11.70 fps` (`4.27` VBL/fr)** | **`12.00 fps` (`4.17` VBL/fr)** |
| **Idle spin (`$005e9c` `bra.b`)** | **`41.65%`** (`66,753`/VBL) | **`14.50%`** (`23,238`/VBL) | **`20.76%`** (`33,264`/VBL) |
| **Total busy CPU** | **`58.35%`** (`93,503`/VBL) | **`85.50%`** (`137,018`/VBL) | **`79.24%`** (`126,992`/VBL) |
| Total cycles / frame | `646,524` (`4.034` VBL) | `684,835` (`4.273` VBL) | `667,520` (`4.165` VBL) |
| Total busy cycles / frame | **`377,222` (`2.354` VBL/fr)** | **`585,531` (`3.654` VBL/fr)** | **`528,965` (`3.301` VBL/fr)** |
| Fixed IRQ tax (per VBL) | `23,140` (`14.44%`) | `24,020` (`14.99%`) | `24,210` (`15.11%`) |
| Main+task busy CPU / frame | `283,867` (`1.771` VBL/fr) | **`482,885` (`3.013` VBL/fr)** | `428,122` (`2.671` VBL/fr) |
| Available main budget @ **25 fps (2 VBLs)** | `274,232`/fr (`+9,635` over) | `272,472`/fr (**`+210,413` over**) | `272,092`/fr (`+156,030` over) |
| Available main budget @ **50 fps (1 VBL)** | `137,116`/fr (`+146,751` over) | `136,236`/fr (**`+346,649` over**) | `136,046`/fr (`+292,076` over) |

> **Corrections vs. `TRIAGE.md`:**
> 1. **`TRIAGE.md` did not measure live gameplay.** Its `82.20%` idle figure came from the zoomed-out `PACK THEM BAGS.` static preview screen (verified by reproducing `82.31%` idle / `896` PCs before dismissing the banner). True live Level 1 gameplay is **`41.65%` idle standing** and only **`14.50%` idle while scrolling**.
> 2. **Fire and Ice IS double-buffered, not single-buffered at `$063700`.** It alternates `$06ba00` ↔ `$073700` (`32,000` bytes each) via `sub_007634` (`$20c4`) and writes `$ff8200` via `move.l $20b8.w, $8200.w` inside Timer B at `$0086d6`. `triage_probe.py`'s `$ff8201/$ff8203` watch missed it and reported `0` flips. Hardware register sampling inside `probe_vbl.py` confirms alternating `["$06ba00", "$073700"]`. (An earlier boot also observed `$06ba00`/`$073700` — `$07ba00` in the first non-atomic `read_byte` pass was a tear across a flip.)
> 3. **Fire and Ice is hard-capped at 4 VBLs/frame (`12.5 fps`)** via `$227e.w = 3` (`00836c: move.w $227e.w, $20d0.w`), and **spills to 5 VBLs (`11.70 fps`)** during active horizontal scrolling.

---

## 2. Complete Non-Overlapping Cycle Attribution (100.00%, `diff = 0`)

### Active Scrolling (`prof_scroll.txt`: `23,284,380` cycles, `145.29` eff. VBLs, `34` swaps, `11.70 fps`)

Every profiled instruction PC is assigned to exactly one bucket (`sum = 23,284,380`, `diff = 0`):

#### Fixed Per-VBL Interrupt Overhead (`14.99%` of total — `24,020` cyc/VBL)

| Subsystem & Address Range | Total Cycles | % Total | cyc/VBL | cyc/frame | VBL/frame |
|---|---:|---:|---:|---:|---:|
| Timer B sky gradient (`$008750..$008776`) | `1,988,724` | `8.54%` | `13,688` | `58,492` | `0.365` |
| Timer A 50 Hz YM2149 audio (`$0306d0..$032fff`) | `865,148` | `3.72%` | `5,954` | `25,446` | `0.159` |
| Timer C 68GS scheduler (`$005ae4..$005c4f`) | `176,816` | `0.76%` | `1,217` | `5,200` | `0.032` |
| IKBD handler (`$005666..$0058a7`) | `99,320` | `0.43%` | `684` | `2,921` | `0.018` |
| Timer B dispatcher (`$005efe..$005f9a`) | `72,368` | `0.31%` | `498` | `2,128` | `0.013` |
| VBL + Timer D (`$005fe2..$006024`) | `60,336` | `0.26%` | `415` | `1,775` | `0.011` |
| Timer B banner vbase+pal (`$0086d2..$008716`) | `59,568` | `0.26%` | `410` | `1,752` | `0.011` |
| Timer B full palette reload (`$008778..$0087ba`) | `58,112` | `0.25%` | `400` | `1,709` | `0.011` |
| Timer B playfield pal (`$008640..$008682`) | `56,648` | `0.24%` | `390` | `1,666` | `0.010` |
| `trap #5/#6` IMRB guard (`$0063ae..$0063dc`) | `52,928` | `0.23%` | `364` | `1,557` | `0.010` |
| **Subtotal: Interrupts** | **`3,489,968`** | **`14.99%`** | **`24,020`** | **`102,646`** | **`0.641`** |

#### Main-Loop / Task Per-Frame Work (`70.51%` busy + `14.50%` idle = `85.01%`)

| Subsystem & Address Range | Total Cycles | % Total | cyc/VBL | cyc/frame | VBL/frame |
|---|---:|---:|---:|---:|---:|
| Tilemap: unaligned 2-tile shift+splice (`$02993a..$02a196`) | `7,698,672` | `33.06%` | `52,987` | `226,432` | `1.413` |
| Tilemap: identical-pair fast copy (`$02b0b2..$02b172`) | `2,655,268` | `11.40%` | `18,275` | `78,096` | `0.487` |
| Sprites: software masked blitters (`$026584..$02797b`, `$02b174..$02cfff`) | `1,963,228` | `8.43%` | `13,512` | `57,742` | `0.360` |
| Tilemap: unaligned 2-tile dual-rotate (`$028b76..$029446`) | `1,530,120` | `6.57%` | `10,531` | `45,004` | `0.281` |
| Game logic: objects, AI, physics, collision (`$021400..$026583`) | `1,005,472` | `4.32%` | `6,920` | `29,573` | `0.185` |
| Tilemap: dispatch, aligned & vertical-edge (`$02797c..$028b75`) | `857,316` | `3.68%` | `5,901` | `25,215` | `0.157` |
| Engine: frame loop, sync, HUD, misc (`$006600..$0213ff`) | `250,060` | `1.07%` | `1,721` | `7,355` | `0.046` |
| Tilemap: other unaligned 2-tile paths (`$029448..$02b0b1`) | `213,068` | `0.92%` | `1,466` | `6,267` | `0.039` |
| Task: redundant FDC/disk poll (`$00506c..$0052fe`) | `191,108` | `0.82%` | `1,315` | `5,621` | `0.035` |
| Kernel / 68GS / vtables / low-level | `53,784` | `0.23%` | `370` | `1,582` | `0.010` |
| **Subtotal: Main + Tasks Busy** | **`16,418,096`** | **`70.51%`** | **`112,998`** | **`482,885`** | **`3.013`** |
| Idle spin (`$005e9c` `bra.b $5e9c`) | `3,376,316` | `14.50%` | `23,238` | `99,303` | `0.620` |
| **GRAND TOTAL (`diff = 0`)** | **`23,284,380`** | **`100.00%`** | **`160,256`** | **`684,835`** | **`4.273`** |

### Side-by-Side Comparison Across All Three Scenarios (`diff = 0` each)

| Bucket | Idle (`%` / cyc/fr) | Scroll (`%` / cyc/fr) | Busy (`%` / cyc/fr) |
|---|---:|---:|---:|
| IRQs fixed tax | `14.44%` / `93,355` | `14.99%` / `102,646` | `15.11%` / `100,844` |
| Tilemap renderer total (`$02797c..$02b172`) | `28.75%` / `185,846` | **`55.64%` / `381,013`** | `43.28%` / `288,918` |
| Sprites (`$026584..$02797b`, `$02b174..$02cfff`) | `7.67%` / `49,617` | `8.43%` / `57,742` | **`12.99%` / `86,690`** |
| Game logic (`$021400..$026583`) | `5.32%` / `34,390` | `4.32%` / `29,573` | `5.75%` / `38,384` |
| Engine / HUD / sync (`$006600..$0213ff`) | `0.93%` / `6,010` | `1.07%` / `7,355` | `1.01%` / `6,765` |
| FDC / disk poll (`$00506c..$0052fe`) | `0.82%` / `5,300` | `0.82%` / `5,621` | `0.82%` / `5,472` |
| Kernel / 68GS / vtables | `0.42%` / `2,704` | `0.23%` / `1,582` | `0.28%` / `1,894` |
| Idle spin (`$005e9c`) | `41.65%` / `269,302` | `14.50%` / `99,303` | `20.76%` / `138,554` |
| **Total Cycles** | **`23,274,848`** | **`23,284,380`** | **`23,363,188`** |

---

## 3. Key Architectural Findings

### A. Buffering, Display Layout & Hard 4-VBL Cap
- **Display layout** (measured from `scroll_after.png` and `sub_0081a0`):
  - Top HUD (snowflake, score, logo, lives): `st_y = 0..19`
  - **Playfield**: **`288 × 160` px** (`18 × 10` tiles of `16 × 16`, `st_y = 20..179`, `144` bytes/row with `16` px / `8`-byte black sidebars on left and right)
  - **Bottom panoramic banner**: **`320 × 20` px** (`st_y = 180..199`)
- **Double-buffered** at `$06ba00` ↔ `$073700` (`32,000` bytes each, `0x7d00`), tracked via `$2040`/`$2044` (draw/display pointers), `$20b8`/`$20bc` (`$000600ba`/`$00070037` packed for `move.l $20b8.w, $8200.w`), and `$20fc`/`$2100` (palette pointers).
- **Dormant triple-buffer path**: `sub_007600` / `sub_0076a0` implement 3-screen cycling using `$2048`/`$20c0`/`$2104`, all `0` on 1 MB STE (matching `FIREICE.TXT`'s note about extra chip RAM enabling a third screen on Amiga).
- **Hard 4-VBL frame cap**: `sub_008358..$008376` decrements `$20d0.w` once per VBL; when `0` and swap-pending (`$33ae.w` bit 4) is set, it reloads `$20d0.w` from **`$227e.w = 3`** (`3 + 1 = 4` VBLs/frame = **`12.50 fps` ceiling**) and calls `$20c4` (`sub_007634`).
- **Main gameplay frame loop (`sub_007714`)** (distinct from `sub_007748`, the preview/map loop):
  `bsr $8ec0` → `subq #1, $2328` → `bsr $87d0` (calls `$02797c` tilemap) → `jsr $216e4` (objects/logic/collision) → `bsr $7de4` / `$7a92` / `$7872` → `jsr $21b10` (sprite draw via `$02b39e` → `$026584`) → `bsr $8a9a` / `$7992` → `jsr ($20c8)` (`sub_00766e` swap wait).

### B. Graftgold 68GS Multitasking Kernel & Interrupts
- Andrew Braybrook's **68000 Game System (68GS)** cooperative/preemptive kernel runs on:
  - **VBL (`$70` → `$005fe2`)**: sets MFP `IERB` bit 4 to fire Timer D (`$110` → `$005ff2`), increments `$45d8.w` (VBL tick), dispatches the VBL task callback (`$45d4.w` → `$07fed4`), then chains to saved TOS VBL (`$45dc`).
  - **Timer C (`$114` → `$005af2`)**: increments `$45c0.w` (50 Hz scheduler tick, `145–146` ticks per `145` VBLs) and preempts tasks via `trap #5` (`$005b48`), respecting `trap #3/#4` nesting (`$0144.w`/`$0146.w`).
  - **`trap #5/#6` (`$0063ae`/`$0063c6`)**: guards MFP `IMRB` (`$fa14.w`) using mask `$0142.w` and counter `$0140.w`.
  - **Idle task (`$005e9c`)**: `bra.b $5e9c` tight spin waiting for Timer C/D/B/A interrupts.
  - **Redundant FDC/disk polling task (`$00506c..$0052fe`)**: polls `$8604.w` (DMA/FDC status) every VBL with a 33-iteration `dbra` delay (`$0052f6`, `9,570` loops = `1,314` cyc/VBL = `0.82%`), plus touches YM2149 reg 14 (`$8800`/`$8802`) every 8 VBLs. Legacy floppy disk-change check running continuously on HD/HAGA.
  - **TT MFP2 slot reuse (`hwscan.py`)**: 68GS stores scheduler/Timer B state directly at `$0140.w..$0150.w` (`$0140`, `$0142`, `$0144`, `$0146`, `$0148`, `$0150`), which overlap the Atari TT's MFP2 vector slots (see Section 3F).

### C. Timer B 72-Entry Raster Chain & 50 Hz YM2149 Audio
- **Timer B (`$008384..$008550`, `72` entries looping back to `$5eb8`)**:
  - `1×` `$008640` (playfield palette reload, `390`/VBL)
  - `67×` **`$008750`** (single-color sky gradient write `move.w (a0)+, $8244.w` from `$2126.w`, `53` unique colors — **`13,688` cyc/VBL = `8.54%`** of total CPU!)
  - `1×` `$0086d2` (bottom banner video-base latch `move.l $20b8.w, $8200.w` + banner palette, `410`/VBL)
  - `1×` `$008778` (full 16-color palette reload, `400`/VBL)
  - `1×` `$005f68` + `1×` `$005f4c` (top/end-of-frame reload & dispatcher, `498`/VBL)
  - Total Timer B cost: **`15,396` cyc/VBL (`9.61%` of the entire 8 MHz CPU)**.
- **Audio (`$0306d0..$032fff`)**:
  - Timer A (`$134` → `$0306d0`, `TACR=$07` `/200` prescaler, `TADR=$f6` `246` → `49.95 Hz`) runs Jason Page's 4-channel YM2149 music/SFX sequencer (`$030c16`) and register writer (`$030d2a`).
  - Cost: **`5,024` cyc/VBL (`3.13%`) idle** to **`5,954` cyc/VBL (`3.72%`) active scrolling** (`25,446` cyc/frame at `4.27` VBL/fr).
- **HBL (`$68` → `$006398`)**: installed as an IPL guard, never executed during gameplay (`0` samples).

### D. Software 1-px Horizontal Scroll-and-Splice Tile Renderer & Sprites
- **`$028b76..$02b172` is Fire and Ice's 1-pixel software horizontal scroll-and-splice tile renderer** (NOT 2-layer parallax):
  - `sub_028b76` fetches adjacent horizontal tiles `map[col]` (`a1`) and `map[col+1]` (`a4`), reads `fine_x = $4306.w` (`0..15`), and applies horizontal bit-split masks `$4310.l` (`mask_left`) and `$4314.l` (`mask_right`).
  - **Aligned path (`fine_x == 0`, standing idle)**: `sub_02797c` calls `$02877c` → `$028952` (direct `16 × 2 move.l` copy when tile's cached shift matches `fine_x`), costing `185,846` cyc/fr (`28.75%` = `1.160` VBL/fr).
  - **Unaligned 2-tile splice path (`fine_x != 0`, active scrolling)**: every tile stores its current circular-rotated phase in header word `-2(a1)`/`-2(a4)` via in-place `rol.w`/`ror.w` (avoiding 16× pre-shifted tile RAM!). Because `a1` was already rotated as `a4` on the previous column, `a1` hits cache while `a4` rotates in-place and is bit-masked/ORed with `a1` inside `$02993a..$02a196` (**`226,432` cyc/fr = `33.06%` = `1.413` VBL/fr alone**). Identical adjacent pairs (`cmpa.l a1, a4`) short-circuit to `$02aee4` → `$02b0b2` (`78,096` cyc/fr = `11.40%`).
  - Total tilemap rendering more than **doubles** during scrolling: **`185,846` → `381,013` cyc/fr (`55.64%` = `2.378` VBL/fr)** — overhead that exists solely because a plain ST lacks hardware fine horizontal scroll (`$ff8265`).
- **Sprites (`$026584..$02797b`, `$02b174..$02cfff`)**:
  - Software `movem.l` + `rol.l`/`ror.l` shifted masked blitters (`sub_026870`, `sub_026bda`, `sub_02b798`, `sub_027010`).
  - Cost scales with on-screen action: **`49,617` cyc/fr (idle) → `57,742` cyc/fr (scroll) → `86,690` cyc/fr (busy combat, `12.99%`)**.

### E. Physics & Frame-Rate Coupling
- Game logic (`sub_0216e4` and object/AI handlers) executed **`36` (idle) / `34` (scroll) / `35` (busy)** times — **1:1 with `sub_007634` buffer swaps**.
- `$45d8.w` (VBL counter) is referenced only by `sub_00506c` (FDC poll every 8 VBLs) and `$005182`; `$45c0.w` (50 Hz Timer C tick) drives 68GS task sleep/delays (`$004e14`, `$005b7c`, `$032b84`).
- **Gameplay physics and movement are per-frame (`12.5 Hz`), not VBL-delta scaled.** Lowering `$227e.w` alone would speed up gameplay proportionally unless decoupled with fixed-timestep/interpolated updates.

### F. 1 MB STE Memory Map, Free RAM & `hwscan.py`
| Range | Size | Contents |
|---|---:|---|
| `$000000–$0045ff` | `17.5 KB` | TOS low RAM, vectors, 68GS state (`$0140–$0150`), game vars (`$2000–$45ff`) |
| `$004c00–$036bff` | `200 KB` | Unpacked `FIRA1.FIC` (`C3`-packed `102,670` B → `$032000` unpacked) — kernel, engine, YM player |
| `$036c00–$067ba1` | `196 KB` | Level data, tiles, sprites, working buffers |
| **`$067ba2–$06b953`** | **`15.4 KB`** | **Zero-RAM gap #1** |
| `$06ba00–$0736ff` | `32 KB` | Screen buffer 0 (`$2040`) |
| `$073700–$07b3ff` | `32 KB` | Screen buffer 1 (`$2044`) |
| `$07b400–$09b647` | `128.6 KB` | 68GS tasks, vtables (`$07fbd4–$07ff3a`), stacks, dynamic world/object heap |
| **`$09b648–$0d4e34`** | **`230.0 KB`** | **Contiguous zero-RAM gap #2 (`235,501` bytes free!)** |
| `$0d4e35–$0e3287` | `57.1 KB` | Loaded data / HAGA cache window (verify max world size before claiming all 230 KB) |
| `$0e3288–$0e5e2e` | `10.9 KB` | Zero-RAM gap #3 |
| `$0f8000–$0faab7` | `10.7 KB` | Resident `HAGA` disk service (`10,936` B, early Feb 2012 build) |

- **`hwscan.py` (`$4000–$90000`, 12% code coverage)**: **`0` critical, `21` warnings** — 14 MFP IRQ mask/pending (`$fa09`/`$fa0f`/`$fa11`/`$fa14`), 1 MFP Timer B (`$fa20`), and 6 vector writes (`$120`, plus TT MFP2 collision slots **`$140`, `$144`, `$148`, `$150`**).
- **STE features currently unused**: `$ff820f = $00`, `$ff8265 = $00`, `$ff8901 = $00`, `$ff8a3c = $08`.

---

## 4. 1 MB STE Enhancement Feasibility & Concrete Options

Grounded strictly in the measured cycles above (exact savings require prototype benchmarking):

1. **25 fps Locked (2 VBLs/fr) — Highly Achievable with Large Headroom**
   - Main+task budget at 25 fps is **`~272–274k` cyc/fr** (rising to `~284k`+ if Timer A YM and/or Timer B sky splits are trimmed).
   - Replacing the software 1-px scroll-and-splice (`381,013` cyc/fr active scrolling = `55.64%` CPU) with **STE hardware fine HScroll (`$ff8265` + `$ff820f`)** and dirty-edge tile fills removes the single largest bottleneck — leaving sprites (`58–87k`), logic (`30–38k`), and engine (`7k`) totaling only **`~95–132k` cyc/fr** (well under `272k`!).
   - Also opens the door to **`320 × 160` widescreen** (eliminating the `16` px black sidebars) with minimal extra tile-edge cost.
   - Because gameplay logic runs at `12.5 Hz` per frame, pair 25 fps rendering with **2-phase midpoint interpolation** (as on Double Dragon) so player/enemy speed stays authentic while camera scroll runs smoothly at 25 fps.
2. **50 fps Locked (1 VBL/fr) — Tight, High-Effort Target**
   - Main+task budget at 50 fps is only **`~136k` cyc/fr** (after `24k`/VBL fixed IRQs).
   - Current sprites + logic + engine (`95–132k`/fr) leave almost zero margin unless combined with:
     - **STE HScroll (`$ff8265`/`$ff820f`)** + dirty-edge tile fills
     - **Non-HOG STE Blitter** for sprites & background restore (note: **critical hardware constraint** — the **67 Timer B sky splits/VBL** will suffer bus-stealing jitter if non-HOG Blitter runs across scanlines unless Timer B pauses/resumes `$ff8a3c` bit 7 cleanly, as fixed in Double Dragon, or redundant sky splits are coalesced; `53` unique colors across `67` splits leaves `~14` duplicate-color splits to skip trivially)
     - Amortizing game logic at `12.5 Hz` / `25 Hz` (with 2- or 4-phase interpolation)
     - Dropping the redundant FDC/disk polling task (`1,314`/VBL = `0.82%`) and trimming Timer B/Timer A overhead.
3. **STE DMA Audio Upgrade (`$ff8901`)**
   - With **`~230 KB` contiguous zero-RAM** on 1 MB STE (subject to verifying peak world-file usage across Worlds 2–7), Amiga-derived sampled SFX / streaming music via STE DMA audio is feasible and would also recover part or all of Timer A's `5.0–6.0k` cyc/VBL (`3.1%–3.7%`).
4. **Cross-Machine Hygiene**
   - Keep a pure-68000 fallback path for ST/Mega ST/TT/Falcon (no Blitter/HScroll assumptions).
   - Any enhancement touching 68GS kernel vars should avoid expanding use of `$0140–$0150` (TT MFP2 slots).
