# Black Lamp — 1 MB STE Triage Report

## Header & Metadata
- **Title**: Black Lamp
- **Slug**: `black-lamp`
- **Loader**: PP's HAGA conversion (`RUNME.TOS` + `HAGA`, `BLACLAMP.PCH`, `FILES/BLAL.FIC`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS**
- **Tested Scene**: Live gameplay inside the castle (player jester standing in room with torches, ladders, platforms, roast chicken pickups, HUD showing `HIGH SCORE: 500000`, `PLAYER ONE: 2500`, `Right` key held during 200-VBL profile).

## Boot & Navigation Recipe
```bash
python3 tools/triage_probe.py games/queue/black-lamp \
  --steps "wait:8,key:space,wait:5,key:space,wait:5,key:Control_R,wait:3" \
  --profile --vbls 200 --hold-key Right
```
- `wait:8`: Boots PP HAGA loader past green info screen.
- `key:space,wait:5`: Advances past splash/title.
- `key:space,wait:5,key:Control_R,wait:3`: Starts 1-player game with fire (`Control_R`) into live castle gameplay.

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
- **Buffering Mode**: Double-buffered in software (`prof.txt` shows `$0018e8: eori.l #$8000,$74f4.l` and `$0015c0/$0015ca` writing `$74f5/$74f6` to `$ff8201/$ff8203` 26 times). Note: `triage_probe.py` reported `flips: 0` at VBL-sample granularity, while `prof.txt` directly confirms 26 frame presentations over `145.83` effective VBLs (`$0018cc` VBL handler ran 145 times).
- **Presented FPS & VBLs/Frame**: **~8.9 FPS** (`26` frames in `145.83` effective VBLs = **5.61 VBLs/frame**).
- **Total Cycles/Frame**: `23,370,704` total cycles over `145.83` effective VBLs (~`898,873` cycles/frame across 26 frames).
- **Idle / VBL-Wait Spin**: **61.24%** (`14,311,708` cycles) split across two spin loops:
  1. `$0015b8..$0015be` (`cmp.w $750e.l,d0 / bhi.b $15b8`): `10,159,068` cycles (**43.47%**), waiting for VBL counter `$750e` to reach threshold `$80d4`.
  2. `$000416..$00041e` (`btst.b #$0,$7510.l / beq.b $416`): `4,152,640` cycles (**17.77%**), waiting for VBL flag bit 0 in `$7510`.
- **Busy Cycles/Frame & Busy VBLs/Frame**: `9,058,996` busy cycles total (`56.53` busy VBLs) = **~348,423 busy cycles/frame** = **2.17 busy VBLs/frame**.
- **Active Interrupts & Hardware State**:
  - HBL `$68`: `$1a001ac0` (default/unused)
  - VBL `$70`: `$0018cc` (custom VBL handler, increments `$750e`, sets bit 0 of `$7510`, flips `$74f4`/`$74f0`)
  - IKBD `$118`: `$0015f2` (custom IKBD handler)
  - Timer C `$114`: `$e04406` (TOS), Timer B `$120`: `$000000`, Timer A `$134`: `$000000`
  - STE Hardware: `screen_base=$078000`, `sync_ff820a=$fe` (50 Hz), `res_ff8260=$00` (ST Low), `ste_linewidth_ff820f=$00`, `ste_hscroll_ff8265=$00`, `ste_dma_ctrl_ff8901=$00`, `blitter_ctrl_ff8a3c=$08` (unused).

## Top CPU Hotspots
| PC Range | % Total Cycles | Cycles/VBL | Likely Role (from `prof.txt` / `triage.json`) |
|---|---:|---:|---|
| `$0015b2–$0015f0` | 43.49% | 69,692 | VBL-counter spin-wait (`cmp.w $750e.l,d0 / bhi.b $15b8`) + `$ff8201/$ff8203` screen-base flip |
| `$000416–$000450` | 17.79% | 28,516 | VBL-flag spin-wait (`btst.b #$0,$7510.l / beq.b $416`) + main loop frame dispatch |
| `$001eba–$001ef2` | 12.28% | 19,684 | `movem.l (a0)+,d0-d6/a2-a6` / `movem.l d0-d6/a2-a6,-(a1)` playfield/background block copy |
| `$003484–$003600` | 7.29% | 11,686 | 4-plane shifted sprite/tile draw (`lsr.l`/`lsl.l`/`or.w` to `$18(a1)`/`$10(a1)`/`$8(a1)`) |
| `$002be4–$002e02` | 7.14% | 11,443 | 4-plane shifted sprite/tile draw (`lsr.l d0,d1`, `or.w d1,$8(a1)`, `dbra d2`) |
| `$0038d6–$0039d6` | 3.03% | 4,859 | 4-plane shifted sprite/tile draw (`lsr.l`, `or.w`) |
| `$00306a–$0031f0` | 2.03% | 3,250 | 4-plane shifted sprite/tile draw (`or.w`, `dbra d3`) |
| `$00a7e2–$00a882` | 1.15% | 1,848 | YM2149 PSG music/SFX update (`$ffff8800`/`$ffff8802`, `divu.w #$30,d1`) |
| `$001d42–$001db0` | 0.79% | 1,260 | Playfield strip clear/fill (`movem.l d0-d3,(a0)`, `adda.l #$a0,a0`) |
| `$00a5ac–$00a652` | 0.67% | 1,080 | Sound/music channel sequencer (`a6,d6.w` table walk) |

## Hardware & Compatibility Notes (`hwscan.py`)
- `hwscan` over `$800–$b900`: **0 critical**, **2 warnings**:
  - `$0018be` (`warn`, `MFP_IRQ`): `bclr.b #$6, $fffa11.l` (`MFP_ISRB`) — clears MFP in-service bit directly; ensure TOS bits are preserved on exit.
  - `$0019f8` (`warn`, `SYNC_MODE`): `btst.b #$1, $ff820a.l` (`SYNC`) — reads 50/60 Hz sync bit.
- No Falcon YM mirror writes (`$ff8804/06`), no illegal RAM accesses, fits comfortably in 1 MB RAM.

## 1 MB STE Improvement Suggestions
1. **Uncap / Lower VBL Frame Threshold (`$80d4` -> 2 or 3 VBLs) — Immediate 16.7–25 FPS**:
   - Busy work is only **2.17 VBLs/frame**, while **61.24%** of CPU time is spent spinning in `$0015b8` and `$000416`. Lowering the `$80d4` frame-rate cap from ~5–6 VBLs to 3 VBLs (16.7 FPS) requires zero rendering changes, and decoupling physics speed from frame rate would allow a smooth 25 FPS (2 VBLs/frame) once the block copy is offloaded.
2. **Offload `$001eba–$001ef2` Playfield Copy & `$001d42` Clear to STE Blitter**:
   - `movem.l` playfield copying (`12.28%` of total / `~31.7%` of busy time) and strip clearing (`0.79%`) are ideal candidates for the STE Blitter (`$ff8a00–$ff8a3c`), freeing enough cycles to bring busy time comfortably under **2.0 VBLs/frame (25 FPS)**.
3. **STE Blitter Skew for 4-Plane Shifted Sprites (`$003484`, `$002be4`, `$0038d6`, `$00306a`)**:
   - Together the four CPU-shifting sprite routines consume `19.49%` of total cycles (`~50.3%` of busy time). Replacing CPU `lsr.l`/`lsl.l` shifting with STE Blitter hardware skew (`$ff8a3d`) would further cut busy time toward **1.0–1.5 VBLs/frame**.
4. **Risk / Blocker**:
   - Game logic/physics appears tied to the frame tick; raising FPS without scaling movement/animation timers will speed up gameplay.
