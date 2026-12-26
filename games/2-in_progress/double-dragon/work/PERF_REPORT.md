# Double Dragon (Atari STE) — Phase 1 Performance & Widescreen Report

## Summary

Phase 1 (`perf-ste`) replaces Double Dragon's CPU-bound `256 × 160` software-scrolling engine (capped at 12.5 fps) with a full-width **`320 × 160`** STE hardware-scroll + non-HOG Blitter sprite engine, dual Timer B HUD splits, dirty-checked HUD rendering, and a locked **25 fps** loop (2 VBLs/frame) using 2-phase exact midpoint interpolation — while preserving pixel-exact stock fallback on plain STfm hardware.

---

## Baseline vs. STE Enhanced Comparison

| Metric | Stock ST / Baseline | STE Enhanced (`perf-ste`) | Delta |
| --- | --- | --- | --- |
| **Playfield size** | `256 × 160` (32 px black sidebars) | **`320 × 160`** (full-width) | **+64 px (+25% area)** |
| **Idle FPS** (`$ff8203` flips / 120 VBLs) | `12.92 fps` (`3.87 VBLs`, 31 flips) | **`26.25 fps`** (`1.90 VBLs`, 63 flips) | **2.03×** |
| **Scrolling FPS** (`$ff8203` flips / 120 VBLs) | `12.92 fps` (capped at 4 VBLs) | **`26.25 fps`** (`1.90 VBLs`, 63 flips) | **2.03×** |
| **Scroll method** | CPU shift loops (`$01b0c0`/`$01b44c`/`$01b896`, 57.57% CPU) | STE `$ff8265` + `$ff820f` + torus-linear Blitter tile edge fills | Software shift eliminated |
| **Sprites & BG restore** | CPU `ror.l` shift + linked-list restore (~12.6% CPU) | Non-HOG STE Blitter masked draw + lazy 1-plane mask cache + stack save/restore | Offloaded to Blitter (`12.07%` wait) |
| **HUD redraw** | Every frame (`$01faf8..$01fc02`, 11.53% CPU) | Dirty-checked per buffer (`dd_hud_hook`) | Redraws only on state change |
| **CPU idle headroom (150 PAL VBLs, scrolling)** | ~7.2% (`92.8%` busy in RECON) | **`>= 38.86%`** (`9,341,208` / `24,038,400` cyc in VBL wait loop) | Huge headroom for audio/AI/controls |
| **1 MB STfm (`TOS 1.04`) fallback** | Stock `256 × 160`, `12.92 fps` | `dd_ste_enabled=0`, `$ff8265=0`, `12.92 fps`, `0.0000` sidebars | Exact stock fallback |

*Sources: stock baseline from `.gamebench/double-dragon/baseline-play-31d063db5bf6/out/metrics.json` and `work/RECON.md`; STE measurements from `.gamebench/double-dragon/perf-ste-c7b269a5dd98/out/{metrics.json,profile.txt}`; STfm check from `work/stfm_m1.png`.*

---

## CPU Profile (150 PAL VBLs Scrolling @ 8 MHz = `24,038,400` cycles)

From `.gamebench/double-dragon/perf-ste-c7b269a5dd98/out/profile.txt`:

- **VBL wait loop** (`$010528`, `$01052e`, `$010530`, `$0b4038`, `$0b51b4..$0b51e2`): **`9,341,208` cycles (`38.86%`)** — pure idle headroom at 25 fps.
- **Blitter wait (`blt_go_nh`, `$0b4040..$0b404c`)**: **`2,900,840` cycles (`12.07%`)**.
- **Remaining top-25 entries** (`$01fb7a..$01fbfe` HUD/text helper when timer ticks, `$0b4d50` in `dd_ste.bin`): `1,095,004` cycles (`4.56%`).
- **Top-25 total**: `13,337,052` cycles (`55.48%` of 150 VBLs).

---

## Dual Timer B Split Stability & Root-Cause Fix

Earlier `perf-ste` builds exhibited bitplane shifts (blue sidewalk, shifted/corrupted `CREBEDIT 5` bottom HUD, blank line 24) on `52 / 462` frames (~11%) during Hatari `--trace video_ste` runs.

### Root Causes Identified
1. **Non-HOG Blitter bus stealing inside Timer B ISRs**: Because `blt_go_nh` runs in non-HOG mode (`$80`), whenever `ste_tb_top`/`ste_tb_bot` interrupted an active blit and executed >64 CPU bus accesses during its scanline wait loop, the Blitter reclaimed the bus for 256 CPU cycles, pushing `$ff8205/$07/$09/$8265/$820f` writes from line 23/183 right border (`nHBL=86`/`246`) into active display (`nHBL=87`/`247`).
2. **Right-border cycle-512 overflow**: The original 46-cycle poll loop plus 80-cycle immediate-write burst overflowed cycle 512 on `141 / 366` top splits.
3. **Bus access #64 `PRE_START` edge case** (`hattari/src/blitter.c:1548,1686–1689`): On `1 / 516` top and `1 / 515` bottom splits, a single `bclr.b #7, BLT_CTRL.w` read phase hit CPU bus access #64 (`BLITTER_PHASE_PRE_START`), so its write phase did not enter `BLITTER_PHASE_PAUSE`.

### Fix Applied (`patches/dd_ste.s`)
- Fired top Timer B 2 lines early (`VIEW_TOP_LINE = 22`, end of line 21) and bottom Timer B 2 lines early (`PLAY_H - 2 = 158`, end of line 181).
- Replaced self-modifying `patch_tb_imms` with I-cache-safe `prep_tb_vars` (`d0` only, preserving Blitter-pause flag `d1.b`).
- Executed `bclr.b #7, BLT_CTRL.w` at ISR entry, preserved `Z` across `movem.l` (which flushes any in-flight `PRE_START` burst while well before cycle 376), ran a second `bclr.b #7, BLT_CTRL.w` when `Z == 0` to guarantee `BLITTER_PHASE_PAUSE`, and resumed via `bset.b #7, BLT_CTRL.w` at ISR exit.
- Tightened wait loops to `cmp.b 2(a1), d0; bhi.s` (18 cy/loop on `$ff8207`) and monotonic `movep.w 2(a1), d0; sub.w d2, d0; bmi.s` (30 cy/loop on `$ff8207:$ff8209`), using `movep.w d3, 0(a1)` for the split writes.

### Cycle-Exact `video_ste` Verification (Extended Scroll + Reverse + Punches)
- Trace lines: `15,144` (reached `cam = (11, 8, 3, 0)`)
- **Non-zero `offset` (mid-line) writes**: **`0`**
- **Late top splits (not `@ 86/86` or `>508`)**: **`0`** across `768` splits (`b43f0..b43fc`: `404..464`, 48 cycles margin before 512)
- **Late bottom splits (not `@ 246/246` or `>508`)**: **`0`** across `767` splits (`b445e..b446a`: `420..492`, 20 cycles margin before 512)

---

## Automated Pixel Integrity & Visual Verification

Run: `.gamebench/double-dragon/perf-ste-c7b269a5dd98` (all checks **PASS**):

| Frame | `scroll_x` / `fine_x` | `st_y=23` blank | `st_y=24` pop | Sidewalk dom RGB | `|R-B|` | Bot HUD left blank | Bot HUD active |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `m1_start` | `0 / 0` | `0.0000` | `1.0000` | `[102, 102, 102]` | `0` | `0.0000` | `0.3089` |
| `m1_scroll1` | `20 / 0` | `0.0000` | `1.0000` | `[102, 102, 102]` | `0` | `0.0000` | `0.3089` |
| `m1_scroll2` | `84 / 4` | `0.0000` | `0.9625` | `[102, 102, 102]` | `0` | `0.0000` | `0.2981` |
| `m1_combat` | `308 / 4` | `0.0000` | `0.9563` | `[102, 102, 102]` | `0` | `0.0000` | `0.2981` |

- Widescreen margins on `m1_scroll1`: `left_margin_nonblack = 0.7677`, `right_margin_nonblack = 0.9400`.
- Visual inspection of `title.png`, `m1_start.png`, `m1_scroll1.png`, `m1_scroll2.png`, and `m1_combat.png`: clean `320 × 160` edge-to-edge rendering, sharp sprites/posters/HUD, zero plane shifts, zero line drops, zero HUD corruption.
- Visual inspection of `work/stfm_m1.png` (`TOS 1.04`, 1 MB STfm): clean stock `256 × 160` centered playfield with black 32 px sidebars (`left_bar_nb = 0.0000`, `right_bar_nb = 0.0000`).

---

## Build & Memory Map (`152 KB` Free Window on 1 MB STE)

- **`dd_ste.bin`**: `4,792 B` (limit `6,144 B` / `$1800` below `$023810` `DDM_REMAP_BUF`)
- **`FILES/DDM.FIC`**: `34,857 B` -> `37,757 B` (`C3` PP-LZ, verified round-trip, unpacked `0x132b8 B`)
- **`RUNME.TOS`**: `4,178 B` -> `18,080 B` (unpacked plain GEMDOS PRG with updated `DDM.FIC` size longs)
- **Live STE RAM Allocation (`$0b4000..$0d9fff`, strictly above HAGA cache end `$0b1d40` and below `$0e8000`)**:
  - `$0b4000..$0b5fff` (`8 KB`): `dd_ste.bin` code + scalar vars
  - `$0b6000..$0b679f` (`~2 KB`): external BSS (`DIRTY_STACK0/1`, `ENT_PREV_BUF`, `ENT_SAVED_BUF`, `SPR_DYN_MASK`)
  - `$0b7000..$0c17ff` (`42 KB`): `BUF0` (`176 B × 240 lines`)
  - `$0c1800..$0cbfff` (`42 KB`): `BUF1` (`176 B × 240 lines`)
  - `$0cc000..$0d1fff` (`24 KB`): `SAVE_BUF0` (`12 KB`) + `SAVE_BUF1` (`12 KB`)
  - `$0d2000..$0d9fff` (`32 KB`): `MASK_LUT` (`4 KB`) + `MASK_POOL` (`28 KB`)

---

## Remaining Limitations & Next Pillars

- **Hardware validation pending**: Real 1 MB / 4 MB STE, Mega STE (16 MHz + cache), TT, and Falcon tests are still open (`acceptance` check); note Timer B relies on real STE `bclr/bset #7, $ffff8a3c` pause/resume semantics, which should be confirmed on real STE silicon during pre-release testing.
- **Note on `baseline-play` check**: Because `./gb autopilot` runs `tests/baseline.py` against the built tree (`build`), `baseline-play-d45dae2d250d` now reports `25.83 fps` (the STE-enhanced speed), while historical stock baseline remains recorded in `baseline-play-31d063db5bf6` (`12.92 fps`).
- **Next open mission checks**: `controls-jagpad` -> `ai-tuning` -> `audio-dma` (with optional MAME `ddragon.zip` audio/sprites) -> `acceptance` (multi-level verification, title credit `enhanced by dad_prg vX.Y`, standalone `.vhd` cold boot, pre-release checklist).
