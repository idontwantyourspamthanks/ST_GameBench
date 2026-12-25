# Super Hang-On Enhanced v1.0

`enhanced by dad_prg v1.0`

- **Slug:** `super-hang-on`
- **Status:** **in progress** (Phase 1 & Phase 2I complete — clean GEMDOS/HD port, 5-machine boot, exact 200 Hz race-speed parity, pre-shifted smooth rival bikes, **Timer-B-gated triple buffering**, **adaptive plain-STE Blitter**, **dirty-plane playfield clear**, **lazy 3-bit HUD with per-char diff-skip**, **per-buffer generation-cached horizon**, and **0-loop steep-slope DDA + LUT road setup/fill/sprite unroll**: **`34.83 / 30.67 fps` (`1.71 VBL/fr`) on 1 MB 8 MHz STfm @ 60 Hz**, **`35.17 / 30.00 fps` (`1.41 VBL/fr`) on STfm @ 50 Hz**, **`36.21 / 31.33 fps` (`50 Hz`) & `36.21 / 30.67 fps` (`60 Hz`) on STE**, and **locked `59.64–60.00 fps` (`1.00 VBL/fr`) on 16 MHz Mega STE**; Phase 3 next: HD/VHD/floppy packaging & pre-release hardware check)
- **Base image:** `originals/Super Hang-On (1988)(Sega).st` (819,200 bytes, clean single-disk image, untouched)

## Documentation

- [`PLAN.md`](PLAN.md) — 4-phase roadmap (Phase 1 GEMDOS/parity & Phase 2 smooth bikes + 25 fps STE push done → Phase 3 HD/VHD/floppy packaging → Phase 4 Visual Track Editor `EDITOR.TOS`) and verified 1 MB / 2 MB+ memory map.
- [`work/notes/VBL_BUDGET.md`](work/notes/VBL_BUDGET.md) — Instruction-level 1 MB 8 MHz STE VBL budget breakdown (100.00% cycle partition, double-buffering & Timer C YM2149 findings).
- [`TRIAGE.md`](TRIAGE.md) — Historical initial queue triage snapshot.

## Phase 1 & Phase 2I Summary (`build/game/`, 666.3 KB total — fits 720 KB floppy with ~54 KB spare)

- **Clean GEMDOS/HD loader (`RUNME.TOS`, 15,900 B; `14,656 B` resident runtime at `RT_BASE = $0ec000`, `704 B` spare below `RT_SSP = $0efc00`):** Extracts `FILES\HANGON.GAM` (285,184 B), `FILES\SHOGRAFX.DAT` (380,680 B untouched on disk, all 34 preloaded chunks), and `FILES\SHOGRAFX.DIR` (480 B) deterministically from `originals/Super Hang-On (1988)(Sega).st` with zero raw FDC sector I/O.
- **ST / STE / Mega STE / TT030 / Falcon 030 compatibility:**
  - Fixes `$1954` 14 MB Falcon screen-base mask bug (`$ffff8201 & $0f` → `$0f0000`/`$0f8000`, clears `$ffff820d`).
  - Falcon VIDEL ST-Low auto-switch (`VsetMode`/`VsetScreen`) + bus-error-safe DMA crossbar init (`$ff8930`–`$ff893a`).
  - TT030 (`--mmu true`) cookie-free `TC.E = 0` + `pflusha` (preserving `TT0`/`TT1` I/O cache-inhibit) + `$ffff820a`/`$ffff8260` guards.
  - Clears `$0380..$0400`, zeros `VBR` on 68010+, stages 1 MB `HANGON.GAM` safely at `$0a5800..$0eb200` (below `RT_BASE = $0ec000`), and flushes 68020–060 I+D caches (`cflush`).
- **Exact 200 Hz race-speed parity:** Fractional-remainder accumulators on player steering (`$29d2`, `/20`), skid threshold (`$2a40`, `/200`), rival Z distance (`$2da2`, combined `/2000`), rival lateral weaving (`$2df0`, `/200`), and crash/finish recentering (`$342c`, `/200`), reset at race start (`$110e`).
- **Phase 2 smooth pre-shifted bikes (0 B disk growth, zero runtime `$3d2c` flips):**
  - **1 MB STfm/STE (`preshift_mode = 0`):** 4 shifts (`0, 2, 4, 6` px = 2-px smooth) across 13 oriented rival tables × 25 scales in `$0a5196..$0e11e0` (36.4 KB spare below boot scratch `$0ea000`).
  - **2 MB+ Mega STE/TT030/Falcon 030 (`preshift_mode = 1`):** 8 shifts (`0..7` px = true 1-px smooth) at `$100000..$184eaa` (531.7 KB).
  - **Unified bit-15-tagged hybrid sprite blitter:** In-place boot conversion to 16-px word-pair + trailing-byte format with 32-bit `.l` even-word fastpath, `movep.l` odd-byte path + 1 KB `rt_m4` mask LUT, transparent-skip & opaque fastpaths, and 8-px pre-shift for 18 odd-X player bike sprites.
- **Phase 2 1 MB 8 MHz ST/STE frame-rate & interrupt optimizations (incl. Phase 2D):**
  - Zero-`stop` Timer B HBLANK ISR (`$1ad6`, `.w` addressing + `$1aa8` VBL align): `14,357 → 4,388` cyc/VBL (`3.27×` faster).
  - 100 Hz Timer C YM2149 + fast odd 200 Hz `$7870` tick (`rt_timerc` at `$15b6`, `$22d4` `addq.w #3 -> #6`, 2× ADSR/LFO/duration steps in `rt_ym_ch_loop` at `$237e` with idle/sustain-settled skip): keeps authentic 200 Hz race timing & song tempo while halving Timer C ISR/envelope cost.
  - Plain-STE 4-plane Blitter halftone playfield clear (`$5df2`, `<= 40`-row HOG chunks `<= 0.40 ms`, strictly `rt_ste_blt == 1`); 2-pass 12-reg `movem.l` + `dbra d7` on STfm/Mega STE/TT/Falcon.
  - Full `rt_road_outer` inlining (`$3bc2`, `$3c0c`, `$3ca2`) tightened with `movea.l`/`adda.w`, span-free unrolled `rt_road_fill` (`$3cb6`), road perspective & bit-exact `divu #10` reciprocal LUTs (`$388a`, `$3982`), unrolled road segment interpolation (`$39e8`).
  - 32-bit rival Z-slice bitmask (`$2fb0`/`$323a`), fast byte loads in `.op_row` + zero-clip fastpaths in `rt_hclip_xcol`, horizon copy (`$5dc6`: top-border 6-row HOG Blitter `<= 0.48 ms` strictly on plain STE, `movem.l` elsewhere), fast masked mountain loop (`$5cce`), and 4-color specialized HUD glyph loops (`$1dc6`).
- **Phase 2E triple buffering & adaptive plain-STE Blitter sprites:**
  - **Timer-B-gated hybrid triple buffering** (`SCREEN_BUF3 = $0e4000`, reclaiming dead boot scratch `$0ea000..$0ebfff`; `11.5 KB` spare after 1 MB pre-shift pool `$0e11e0`): live-race only (`$1046` enter, `$3592` `rt_tb_exit`), 3-slot Timer B pairing (`$76e6 + k*8`), 3-buffer HUD (`$6558`/`$646e` with bit-7 clear so `$0e4000` never wraps into `RT_BASE`), direct Shifter write when Timer B is armed (`$fffffa1b != 0`) and VBL-ISR queue in bottom border / full pipe (zero HBL-310/260 race, zero 1-VBL stall on Mega STE).
  - **Plain-STE Blitter sprite acceleration** (`rt_ste_blt == 1` only, never Mega STE) in `rt_hclip_xcol`: even 16-px (`X_COUNT=1, SKEW=0`) and odd 8-px NFSR (`X_COUNT=2, SKEW=$48`) with top/bottom `$ffff` trim & short-span CPU fallback; adaptive mode uses pure HOG (`$c0`, `<= 0.48 ms` IKBD-safe) when Timer B is off or short sprites (`<= 20` even / `<= 12` odd rows) and non-HOG restart (`$80` + `bset.b #7`, max 256 cyc / 0.5 scanline) while Timer B is armed across sprites, `rt_clear_playfield`, and `rt_horizon_copy`.
- **Phase 2F 60 Hz push (`DIRTY_BUF_BASE = $0e3800`, `DIR_MAX_SZ = 512`):**
  - Lazy 3-bit per-buffer HUD dirty mask (`$10c8` `rt_hud_and_flip`), per-buffer dirty-plane playfield clear (static sky skip + delta rows; plain-STE grass P0/P1 full + P2/P3 horizon delta & sprite rects), plain-STE Blitter wide-row road fill (`span >= 5` words, max 88 cyc HOG < HBLANK slack), `rt_road_outer` on-screen endpoint fast-path, and inlined `$3946..$39bb` `rt_road_setup` 1-`mulu` LUT (0-`mulu` for `m == 10`).
- **Phase 2G & 2H STfm 60 Hz push (`M4_LUT_BASE = $0e3400`, `DIR_BUF_TMP = $0ef800`):**
  - Moved `rt_m4` (1 KB) to `$0e3400` and boot-only `rt_dir_buf` (512 B) to `$0ef800`.
  - Per-buffer HUD character diff-skip in `rt_hud_3buf`, `move.b d4,6(a2)` in `rt_hud_glyph`, branchless `.wp_row` / direct `.op_row` loads in `rt_hclip_xcol`, monotonic whole-segment `rt_road_outer` `$00` skip, `rt_road_interp` center-stripe blank-dash skip, registerized `rt_road_persp`, and 32-bit all-sky/all-opaque `rt_horizon_masked`.
  - **Per-buffer generation-cached horizon** (`$5c24` `rt_hor_entry`, `$5ca4` `rt_hor_cache`, `$5de0` `rt_hor_nohor`, `$5ade` `rt_hor_stage`) with `rt_tb_hor_ymin[b]` dirty-row partial restore.
  - **Visual bug fixes:** Overflow-safe right/left clipping in `rt_hclip_xcol` (eliminated off-screen right wraparound & phantom trailing 5-byte bar); guarded `$16`/`$1f` cursor bit-7 `+$8000` writes (`rt_txt_pos16`) and routed `S=======G` progress bar (`$06316`) and `GAME OVER` (`$065ce`) through `rt_draw_all3` so `SCREEN_BUF3` never wraps into `RT_BASE` (`0 / 13,518` bytes modified after live race, crash, and progress-bar advance).
- **Phase 2I STfm 60 Hz > 30 fps (`M10_LUT_BASE = $0e2700`, `STEEP_LUT_BASE = $0e3000`, `RT_SSP = DIR_BUF_TMP = $0efc00`):**
  - **0-loop steep-slope DDA (`rt_road_interp`):** Bit-exact `rt_steep_pos_sub`/`rt_steep_neg_sub` using `STEEP_LUT_BASE` wired at all 5 steep call sites so steep segments never leak back into `$39fc..$3a84`.
  - **`rt_road_setup`:** 1-byte `M10_LUT_BASE` lookup (`a1` dead at `$39bc`) replacing `mulu.w` + `add.l` + `swap`.
  - **`rt_road_persp`:** Zero-skip on flat (`a4 == 0`) and straight (`a3 == 0`) segments.
  - **`rt_road_fill`:** Single unsigned bounds checks (`cmp.w d6,d3/d4; bhs.s`) in CPU & STE Blitter loops + branchless `jmp .rf_slide_end+4(pc,d0.w)`.
  - **`rt_hclip_xcol`:** Unclipped `.hb_start` fast-enter, 2× unrolled `.wp_row`, and opaque-first `.op_row` with `d5 = -1` register compare.
  - **`rt_road_outer` & `rt_clear_playfield`:** `$3f(a4)` `n_tot` + `n_tot == 1` endpoint-check skip + fall-through `.ro_chk_adv`/`.rm_chk_adv`; 3-row (`480 B = 10 × 48 B`) 12-reg `movem.l` grass clear with 0..2-row tail.
- **Title credit:** `ENHANCED BY DAD PRG V1.0` on row 23 of the title/copyright screen.

## Benchmark Progression (`tools/bench_sho.py`, Africa Stage 1)

Baseline pristine floppy on 1 MB 8 MHz STE ran at **~16.1–16.5 fps** (`3.01–3.10` VBLs/frame; see [`work/notes/VBL_BUDGET.md`](work/notes/VBL_BUDGET.md)).

| Machine | Config | Phase 1 FPS | Phase 2H FPS | Phase 2I FPS (`2.8–2.9 s`) | Phase 2I VBL/fr | Rival Mode (`shift mask`) | Phase A Speed / `dist` (`dist/s`) | Phase B `dist` / `speed_end` (`dx`) |
|---|---|---:|---:|---:|---:|---|---|---|
| **STfm** | 8 MHz, 1 MB, TOS 1.04, 50 Hz | `18.33` | `33.79` (`29.33` B) | **`35.17`** (`30.00` B) | **`1.41`** | 2-px (`0b01010101`, `$0e11e0`) | `146 → 230` / `56` (`19.3/s`) | `36` / `255` (`+68`) |
| **STE** | 8 MHz, 1 MB, TOS 1.62, 50 Hz | `18.33` | `35.52` (`30.00` B) | **`36.21`** (`31.33` B) | **`1.37`** | 2-px (`0b01010101`, `$0e11e0`) | `146 → 230` / `56` (`19.3/s`) | `36` / `255` (`+67`) |
| **STfm 60** | 8 MHz, 1 MB, TOS 1.04, 60 Hz | — | `30.34` (`29.33` B) | **`34.83`** (`30.67` B) | **`1.71`** | 2-px (`0b01010101`, `$0e11e0`) | `146 → 230` / `56` (`19.3/s`) | `36` / `255` (`+67`) |
| **STE 60** | 8 MHz, 1 MB, TOS 1.62, 60 Hz | — | `32.14` (`30.67` B) | **`36.21`** (`30.67` B) | **`1.65`** | 2-px (`0b01010101`, `$0e11e0`) | `146 → 230` / `56` (`19.3/s`) | `36` / `255` (`+66`) |
| **Mega STE** | 16 MHz + cache (`$ff8e21=$03`), 2 MB, TOS 2.06, RGB 60 Hz | `34.00–35.33` | `59.64` (`60.00` B) | **`59.64`** (`60.00` B) | **`1.00`** | 1-px (`0b11111111`, `$184eaa`) | `146 → 228` / `53` (`18.9/s`) | `36` / `254` (`+41`) |
| **Falcon 030** | 16 MHz, 14 MB, TOS 4.02, RGB 50 Hz\* | `50.00` | `49.29` (`50.67` B) | **`49.29`** (`50.67` B) | **`1.00`** | 1-px (`0b11111111`, `$184eaa`) | `146 → 228` / `53` (`18.9/s`) | `36` / `254` (`+23`) |
| **TT030** | 32 MHz, 4 MB, TOS 3.06, VGA 60 Hz `--mmu true` | `60.33` | `58.97` (`60.00` B) | **`58.97`** (`60.00` B) | **`1.00`** | 1-px (`0b11111111`, `$184eaa`) | `142 → 228` / `54` (`18.6/s`) | `36` / `254` (`+60`) |

*\*Hatari's Falcon VIDEL renderer samples the ST palette once per frame instead of per scanline; Timer B fires accurately on real hardware. All Phase 2I numbers come from the unified 7-target run in `work/dumps/bench_phase2i.json` (and `bench_phase2.json`).*

## Building, Benchmarking & Running

```sh
python3 games/2-in_progress/super-hang-on/tools/shopatch.py      # Build build/game/RUNME.TOS + FILES/
python3 games/2-in_progress/super-hang-on/tools/bench_sho.py     # 5-machine atomic FPS & parity benchmark

games/2-in_progress/super-hang-on/tools/run_ste.sh               # STE 1 MB, TOS 1.62 (default)
games/2-in_progress/super-hang-on/tools/run_st.sh                # STfm 1 MB, TOS 1.04
games/2-in_progress/super-hang-on/tools/run_megaste.sh           # Mega STE 2 MB, 16 MHz, TOS 2.06
games/2-in_progress/super-hang-on/tools/run_tt.sh                # TT030 4 MB, 32 MHz, TOS 3.06, VGA, --mmu true
games/2-in_progress/super-hang-on/tools/run_falcon.sh            # Falcon 030 14 MB, 16 MHz, TOS 4.02
games/2-in_progress/super-hang-on/tools/run_orig.sh              # Pristine original floppy on STE 1 MB
```

All wrappers delegate to `tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]`.

## Source Files (`originals/`, untouched, git-ignored)

| File | Size | MD5 |
|---|---:|---|
| `Super Hang-On (1988)(Sega).st` | 819,200 | `cd1f86e9dd61a848492a971130ef0307` |
| `Super Hang-On (1988)(Sega)(Disk 1 of 2).st` | 409,600 | `064f94be52000cacca4a13d4b28d4b0d` |
| `Super Hang-On (1988)(Sega)(Disk 2 of 2).st` | 409,600 | `244cffd44b4c303c0c5a3dc5f22bd234` |
| `Super Hang-On (1988)(Sega)[cr Bladerunners].st` | 819,200 | `30cc08911d4202014e362799c421713e` |
| `Super Hang-On (1988)(Sega)[cr CH].st` | 737,280 | `79391ff22666277a8b50dfe2f9a43935` |
| `Super Hang-On (1988)(Sega)[cr Replicants].st` | 829,440 | `51eebccb656db196895e9326f55d7ab6` |
| `Automation Menu Disk 013 (1988)(LSD - Was -Not Was-).st` | 737,280 | `cf43bd2d34c2e976848a864ed00b0864` |
