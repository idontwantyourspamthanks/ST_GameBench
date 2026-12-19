# Triage Report: Chase HQ

## Header & Metadata
- **Title**: Chase HQ
- **Slug**: `chase-hq`
- **Status**: **In progress** (`games/2-in_progress/chase-hq/`)
- **Loader**: Gamex (`START.TOS` + `CHASEHQ.PCH` + `D15R_H5.FIC` + `GXUT251.PRG` + `CHQ` in `originals/CHASEHQ`)
- **1 MB STE (TOS 1.62) Boot Status**: **PASS via ACSI HD image (`HDDRIVER` + FAT16 BGM)** — boots straight through Gamex splash, `CHASEHQ.PCH`, attract mode, Nancy briefing, and live Stage 1 driving. (`CHQ` also boots standalone as a raw 80×10 single-sided floppy image.)
- **Tested Scene**: Stage 1 live driving (`stage1_cruise.sav`: 202 km/h straight; `stage1_busy.sav`: 3 traffic cars + giant tree + curve at 110 km/h).

## Boot & Navigation Recipe
```bash
# Auto-booting ACSI HD image in Hatari (1 MB 8 MHz STE, TOS 1.62)
games/2-in_progress/chase-hq/tools/run_ste.sh
```
1. Wait ~10 s — Gamex HW-detect / trainer splash (`Press T for unlimited time`). Press `Space` (`keypress(57)`).
2. Wait ~7 s — `CHASEHQ.PCH` title artwork. Press `Space` (`keypress(57)`).
3. Wait ~18 s — Loads game and enters attract mode (186 km/h). Press `Space` (`key('space')`) to start Stage 1.
4. Wait ~3 s — Nancy radio briefing. Press `Return` (`key('Return')`) to enter Stage 1 start line.
5. Hold `Up` to accelerate (`Control_R` does not accelerate). Double-buffers are `$020000`/`$028000` (`flip_reg = ($ff8203).b`).

## VBL Budget & Frame Timing (1 MB 8 MHz STE, 50 Hz = 160,256 cycles/VBL)
Full analysis in [`work/notes/vbl_budget.md`](work/notes/vbl_budget.md).
- **`stage1_cruise.sav` (8 MHz, 500 VBL, `Up` held)**: **12.60 fps (3.97 VBLs/frame)**, 597,897 total cyc/frm = **84,293** VBL wait (`$29f0/$29f4`, 14.1%) + **36,929** pure `dbra #$bb7` delay (`$1744`, 6.2%) + **476,675** active work (2.97 VBLs).
- **`stage1_busy.sav` (8 MHz, 500 VBL, `Up` held)**: **13.60 fps (3.68 VBLs/frame)**, 554,705 total cyc/frm = **93,112** VBL wait (16.8%) + **32,362** `dbra #$bb7` (5.8%) + **429,231** active work (2.68 VBLs).
- **8 MHz vs 16 MHz (300 VBL)**: 8 MHz = 12.50 fps (4.0 VBL/frm, DIST 925, SCORE 4300); 16 MHz = 16.67 fps (3.0 VBL/frm, DIST 910, SCORE 5060). Game speed is **frame-rate-coupled** and hard-capped at **3 VBLs/frame** (`moveq #3, d0; bsr.w $29d8` at `$1854/$1878/$1896`).

## Top CPU Hotspots (`stage1_cruise.sav`, 8 MHz STE)
1. **`$00aebc-$00b1a6`** — 17.07% total / 19.87% active (102,048 cyc/frm): road projection (`2× mulu.w` per row at `$af96/$afa6`) & 100-row scanline dispatch (`$b066`).
2. **`$005ad4-$005cbe`** — 14.24% total / 16.58% active (85,134 cyc/frm): masked 3-plane sprite drawer doing runtime `ror.l d6` shifts + runtime mask OR/NOT.
3. **`$0029d8-$002a42`** — 14.13% total (84,459 cyc/frm): double-buffer flip & busy-wait spin on `$ff8207`.
4. **`$00b232-$00b49e`** — 9.32% total / 10.85% active (55,747 cyc/frm): road kerb/grass span writes (`movem.w`).
5. **`$007590-$00775c`** — 7.45% total / 8.68% active (44,563 cyc/frm): HUD BCD font plotter doing 44 instr/row with loop-invariant `btst.b` inside the 8-row loop!
6. **`$00cb0a-$00ccea`** — 6.84% total / 7.97% active (40,924 cyc/frm): cityscape `movem.l` copy & solid grass fill (`$c83e-$c878` is 4.72% on busy).
7. **`$001740-$001744`** — 6.18% total / 7.47% active (36,929 cyc/frm): pure `move.w #$bb7, d0; dbra d0, $1744` busy-wait loop.

## Hardware & Compatibility Notes (`hwscan.py`)
- `hwscan.py --base 0x0 --range 0x400-0x20000`: **0 critical findings**, 25 accesses total.
- Clean `movep.w` YM2149 writes in Timer C ISR (`$2086`), PAL9-only Timer B sky splits (`$1fe2`), IKBD ACIA read (`$1f68`), vector `$24` write (`$406`). No Blitter, DMA sound, enhanced joypad, or TT/Falcon registers.
- **Root Blocker Resolved**: GEMDOS `C:` fails because of `D15R_H5.FIC`; ACSI HD (`HDDRIVER`) works cleanly.

## 1 MB STE Improvement Priorities
1. **Remove `$1740` `dbra #$bb7` (~37k cyc/frm) + add triple buffer in `$0a2000` (~84–93k cyc/frm)** — immediate path to locked 3 VBLs (16.67 fps) on 8 MHz STE (with fixed-timestep/speed decoupling).
2. **Rewrite HUD font plotter (`$75da-$7668`)** — hoist color masks out of the 8-row loop (est. ~35–38k cyc/frm saved).
3. **Accelerate masked sprites (`$5b90-$5c22`)** — STE Blitter (short bursts for IKBD/Timer B) or pre-masked/fast-shift 68000 path (est. ~35–55k cyc/frm saved).
4. **Optimize road projection (`$af90-$afaa`) & cityscape/grass fills (`$cb0a-$ccea`)** — push toward a possible **2 VBL (25 fps)** 8 MHz STE target!
