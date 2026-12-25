# Super Hang-On Enhanced — Roadmap & Memory Map

`enhanced by dad_prg v1.0`

## Phased Plan

### Phase 1 — Clean GEMDOS/HD Port, Multi-Machine Boot & Exact Race-Speed Parity (DONE)
- Deterministically extract pristine `GAME` (`FILES\HANGON.GAM`, 285,184 B) and all 34 preloaded `SHOgrafx` chunks (`FILES\SHOGRAFX.DAT`, 380,680 B + `FILES\SHOGRAFX.DIR` manifest) from `originals/Super Hang-On (1988)(Sega).st` via `tools/shopatch.py`.
- Assemble `patches/runme.s` (`RUNME.TOS`, resident runtime at `RT_BASE = $0ec000`) with zero raw FDC I/O:
  - 1 MB RAM safe staging (`SHOGRAFX.DAT` directly at `$04828e`, `HANGON.GAM` staged at `$0a5800..$0eb200` then copied to `$000900`).
  - 2 MB+ RAM high staging (`$100000` / `$150000`) completely clear of TOS/Desktop/TSRs.
  - ST / STE / Mega STE / TT030 / Falcon 030 hardware guards:
    - `$1952..$1979`: fix 14 MB Falcon `$ffff8201 & $0f` bug (forces `$0f0000` display / `$0f8000` draw, clears `$ffff820d`).
    - `$1934..$1941` & `$19b6..$19bd`: guard `$ffff820a` / `$ffff8260` on TT030 & Falcon 030; use `VsetMode`/`VsetScreen` ST-Low on Falcon and `Setscreen` ST-Low on ST/STE/Mega STE/TT.
    - Bus-error-safe Falcon DMA crossbar init (`$ff8930`–`$ff893a`), `$0380..$0400` clear, and cookie-free 68020–060 I+D `cflush`.
  - Exact 200 Hz fractional-remainder race-speed parity patches (eliminates integer truncation drift between 16.7 fps 8 MHz STE and 50–71 fps Mega STE / TT030 / Falcon 030):
    - `$29d2..$29db`: signed remainder `rt_steer_rem` on `d2 * dt / 20` (player steering).
    - `$2a40..$2a4b`: unsigned remainder `rt_skid_rem` on `480 * dt / 200` (skid threshold).
    - `$2da2..$2dbd`: combined exact `/2000` with 32-bit `add.l` and `$852e` remainder (rival Z distance).
    - `$2df0..$2df7`: unsigned remainder `rt_rival_rem` on `80 * dt / 200` (rival lateral weaving).
    - `$342c..$3437`: unsigned remainder `rt_recen_rem` on `100 * dt / 200` (crash/finish recentering).
    - `$110e..$1115`: clear all remainder accumulators at race start.
  - Discreet `enhanced by dad_prg v1.0` title-screen credit (`$09b8` hook after `$6dd0`).
  - Repeatable 5-machine speed-parity benchmark (`tools/bench_sho.py`) across `st`, `ste`, `megaste` (16 MHz + cache), `tt` (32 MHz VGA), and `falcon` (16 MHz 14 MB RGB).

### Phase 2 — Pre-Shifted Smooth Bikes & 25 fps Push on 1 MB 8 MHz STE (DONE)
- Boot-time pre-shifted rival bike generator (`rt_build_preshifts`, 13 oriented tables × 25 scales, zero runtime `$3d2c` flips):
  - 1 MB STfm/STE (`preshift_mode = 0`): 4 shifts (`0, 2, 4, 6` px = 2-px smooth) in free RAM `$0a5196..$0e11e0` (36.4 KB spare before boot scratch `$0ea000`).
  - 2 MB+ Mega STE/TT030/Falcon 030 (`preshift_mode = 1`): 8 shifts (`0..7` px = true 1-px smooth) in high RAM `$100000..$184eaa` (531 KB).
- Unified bit-15-tagged hybrid 16-px word-pair + trailing-byte sprite engine (in-place conversion at boot, 0 B disk growth):
  - Even-word 32-bit `.l` fastpath + odd-byte `movep.l` + 1 KB `rt_m4` mask LUT + transparent-skip & opaque fastpaths.
  - 18 odd-X player bike sprites pre-shifted by 8 px so 100% of player bike draws hit the aligned 32-bit `.l` fastpath.
  - Keeps `$3d2c`-flipped sprites untagged 5-byte.
- Frame-rate & interrupt optimizations (Phase 2B/2C/2D):
  - **100 Hz Timer C YM2149 + fast odd 200 Hz tick** (`rt_timerc` at `$15b6`, `$15ce..$15df` NOP'd, `$22d4` `addq.w #3 -> #6`, 2× ADSR/LFO/duration steps in `rt_ym_ch_loop` at `$237e` with idle/sustain-settled skip): preserves exact 200 Hz `$7870` race clock and song tempo/envelopes while halving Timer C overhead.
  - **Zero-`stop` Timer B HBLANK ISR** (`rt_timerb` at `$1ad6` with `.w` addressing + `rt_vbl_tb` `+1` scanline align at `$1aa8`): `14,357 → 4,388` cyc/VBL (`3.27×` faster).
  - **Playfield clear** (`rt_clear_playfield` at `$5df2`): plain-STE 4-plane Blitter halftone clear (`<= 40`-row HOG chunks, `<= 0.40 ms`, strictly `rt_ste_blt == 1`); 2-pass 12-reg `movem.l` + `dbra d7` on STfm/Mega STE/TT/Falcon.
  - **Road pipeline:** unrolled plane-0 fill slide (`rt_road_fill` at `$3cb6`), perspective & bit-exact `divu #10` reciprocal LUTs (`rt_road_persp` at `$388a`, `rt_div10_lsr` at `$3982`), unrolled segment interpolation (`rt_road_interp` at `$39e8`), and full `rt_road_outer` inlining (`$3bc2`, `$3c0c`, `$3ca2`) tightened with `movea.l`/`adda.w`.
  - **Rivals, sprites, horizon & HUD:** 32-bit rival Z-slice bitmask (`rt_build_rzmask` at `$2fb0` / `rt_rival_zchk` at `$323a`), fast byte loads in `.op_row` + zero-clip fastpaths in `rt_hclip_xcol`, horizon copy (`rt_horizon_copy` at `$5dc6`: top-border 6-row HOG Blitter `<= 0.48 ms` strictly on plain STE `rt_ste_blt == 1`, `movem.l` elsewhere), fast masked mountain loop (`rt_horizon_masked` at `$5cce`), and 4-color specialized HUD glyph loops (`rt_hud_glyph` at `$1dc6`).
- Verified 7-target results (`tools/bench_sho.py`, `work/dumps/bench_phase2.json`): **locked 25 fps** (`2.00–2.01` VBL/fr combined) on 1 MB 8 MHz **STE** (`24.48–25.33 fps`) and **STfm** (`24.67–24.83 fps`) at 50 Hz; **26.21–26.90 fps** (`2.22–2.26` VBL/fr) at 60 Hz (`ste60`/`st60`); **50.00 fps** (`1.19` VBL/fr) on 16 MHz Mega STE; **48.93–50.00 fps** (`1.01` VBL/fr) on 14 MB Falcon 030; and **58.28–60.00 fps** (`1.00` VBL/fr) on 32 MHz TT030 VGA with matching 200 Hz race-speed parity (`dist/s = 18.3–19.3`).

### Phase 2E — Triple Buffering & Adaptive Plain-STE Blitter Sprites (DONE)
- **Hardware-safe 3-buffer rendering** (`SCREEN_BUF3 = $0e4000`, reclaiming dead boot scratch `$0ea000..$0ebfff` right below `RT_BASE = $0ec000`; `rt_pool_end = $0e11e0`, 11.5 KB spare below `$0e4000`):
  - Active strictly in live race (`rt_tb_on`, entered at `$1046` copying `$0f0000` → `$0e4000`; exited cleanly via `$3592` `rt_tb_exit` syncing final frame to `$0f0000`/`$0f8000` before Game Over / Goal / Menu).
  - **Timer-B-gated hybrid direct flip** (`rt_tb_flip` at `$19dc`, `rt_vbl_hook` at `$1a92`, `rt_tb_wait` at `$107c`): writes `$ffff8201/$8203` directly whenever `hw == latched && ready == $ff && $fffffa1b != 0` (active lines 0..199, safe margin before HBL 260/310) and queues via `rt_tb_ready` for `rt_vbl_hook` in bottom border or when all 3 buffers are occupied — zero HBL-310/260 race, zero 1-VBL pipeline penalty on Mega STE!
  - Associates `HANGON.GAM`'s own 3 Timer B table slots (`$76e6 + k*8`) with buffer `k` (`rt_tb_select` at `$5b76`).
  - Routes `SPEED`/`SCORE`/`TIME` (`$6558` `rt_hud_3buf`, clearing bit 7 so `$0e4000` never wraps into `RT_BASE`) and `STAGE X` (`$646e` `rt_stage_3buf`, NUL-terminating before hardcoded `$88`) across all 3 buffers.
- **Plain-STE Blitter sprite acceleration** (strictly `rt_ste_blt == 1`, never Mega STE) inside `rt_hclip_xcol` (`rt_blit_8pass_hog` / `rt_blit_8pass_nh`):
  - Even 16-px pairs (`X_COUNT=1, SKEW=0, ENDMASK1=$ffff, SRC_YINC=10, DST_YINC=160`) and odd 8-px NFSR pairs (`X_COUNT=2, SKEW=$48 [NFSR=1, SKEW=8], ENDMASK1=$00ff, ENDMASK3=$ff00, SRC_XINC=0, SRC_YINC=10, DST_XINC=8, DST_YINC=152`).
  - Leading/trailing `$ffff` transparent-row trimming with short-span CPU fallback (`< 10` even, `< 8` odd).
  - **Adaptive Timer-B-aware Blitter mode** across sprites, `rt_clear_playfield`, and `rt_horizon_copy`: pure HOG (`$c0`, `<= 0.48 ms` IKBD-safe) when Timer B is off (`$fffffa1b == 0`) or short sprites (`<= 20` even / `<= 12` odd rows, `<= 240` cyc), and non-HOG immediate restart (`$80` + `bset.b #7; nop; bne.s`, max 256 cyc / 0.5 scanline) while Timer B is armed — zero horizon white bands!
- Verified 7-target results (`tools/bench_sho.py`, `work/dumps/bench_phase2.json`, `RUNME.TOS = 13,634 B`, `12,522 B` resident / `1,814 B` spare, `664.0 KB` total): **STE 50 Hz `27.24 fps` (`1.81 VBL/fr`)**, **STfm 50 Hz `26.90 fps` (`1.85 VBL/fr`)**, **STE 60 Hz `27.24 fps` (`2.18 VBL/fr`)**, **STfm 60 Hz `26.90 fps` (`2.22 VBL/fr`)**, **Mega STE 16 MHz `56.07 fps` (`52.67` B, `1.07 VBL/fr`)**, **Falcon 030 `48.93–50.00 fps` (`1.01 VBL/fr`)**, **TT030 `58.62–60.67 fps` (`1.00 VBL/fr`)**, exact 200 Hz parity (`dist/s = 18.6–19.3`).

### Phase 2F — 60 Hz Target Push (30 fps on 1 MB 8 MHz STE @ 60 Hz) (DONE)
- Freed 512 B in `RT_BASE` (`DIR_MAX_SZ = 512`, `SHOGRAFX.DIR` is 480 B) and reserved 2 KB at `DIRTY_BUF_BASE = $0e3800` (`POOL_1M_LIMIT = $0e3800`, 9.5 KB spare above `$0e11e0`).
- **Lazy 3-bit per-buffer HUD dirty mask** (`rt_hud_and_flip` at `$10c8`, `rt_hud_1buf` gate in `rt_hud_3buf`): redraws changed `SPEED`/`SCORE`/`TIME` onto the active draw buffer only (3× fewer HUD glyphs/fr) and forces `rt_tb_full_dirty`/`rt_tb_sky_dirty` whenever banners (`$8417`/`$861a`) or Goal (`$8530 == 0`) hit the playfield.
- **Per-buffer dirty-plane playfield clear** (`rt_clear_playfield`, sprite rect logger in `rt_hclip_xcol`): skips static upper sky clear completely (delta rows only when horizon drops, full sky only when `y_top < $83d5` sets `sky_dirty`); plain STE clears grass P0/P1 full and P2/P3 (`OP=0`) only on horizon-up delta + logged sprite rects (`DIRTY_MAX_RECTS = 32`, overflow falls back to `full_dirty`).
- **Plain-STE Blitter wide-row road fill** (`rt_road_fill` `.rf_ste`, `span >= 5` words): `OP=15, HOP=0, DST_XINC=8, Y_COUNT=1` at 4 cyc/word (max 88 cyc HOG < 108 cyc HBLANK slack — 100% Timer B safe).
- **`rt_road_outer` on-screen segment fast-path** (skips per-row `cmpi.w #$04c0,d3; bcc.s` when both endpoints of a `>= 5`-row segment are `< $04c0`).
- **Inlined `$3946..$39bb` road segment setup (`rt_road_setup`)** with bit-exact 1-`mulu` LUT (`rt_m10_k`, exact for all `d0 ∈ 0..255`, `m ∈ 1..9`; 0-`mulu` fast-path for `m == 10`), removing `rt_div10_lsr`.
- Verified 7-target results (`tools/bench_sho.py`, `work/dumps/bench_phase2.json`, `RUNME.TOS = 15,214 B`, `13,970 B` resident / `366 B` spare, `665.6 KB` total): **STE 60 Hz `30.34 fps` (`1.95 VBL/fr`)**, **STE 50 Hz `30.34 fps` (`1.62 VBL/fr`)**, **STfm 60 Hz `28.62 fps` (`2.08 VBL/fr`)**, **STfm 50 Hz `28.62 fps` (`1.73 VBL/fr`)**, **Mega STE 16 MHz `57.50 fps` (`56.00` B, `1.04 VBL/fr`)**, **Falcon 030 `48.93–50.00 fps` (`1.01 VBL/fr`)**, **TT030 `58.62–60.00 fps` (`1.00 VBL/fr`)**, exact 200 Hz parity (`dist/s = 18.6–19.3`).

### Phase 2G & 2H — STfm 60 Hz 30 fps Push, Generation-Cached Horizon & Visual Bug Fixes (DONE)
- **Phase 2G (Tier 1 pure-68000 wins):**
  - Relocated 1 KB byte→4-plane mask LUT `rt_m4` out of `RT_BASE` to `M4_LUT_BASE = $0e3400` (`POOL_1M_LIMIT = $0e3400`, 8,736 B spare above `rt_pool_end = $0e11e0`).
  - Per-buffer HUD character diff-skip in `rt_hud_3buf` (`rt_hud_sp_cache`, `rt_hud_sc_cache`, `rt_hud_tmp`) + `move.b d4,6(a2)` (`d4=0`) replacing dummy-read `clr.b 6(a2)` in `rt_hud_glyph`.
  - `rt_hclip_xcol`: fast STfm `sky_dirty` check, branchless `.wp_row`, removed outer word test in `.op_row`.
  - `rt_road_outer` whole-segment monotonic bounds check + `$00` blank skip; `rt_road_interp` center-stripe blank-dash skip; `rt_road_persp` registerized `#$8000`; `rt_horizon_copy` `.hc_cpu` `dbra` loop + `rt_horizon_masked` 32-bit all-sky/all-opaque pair fastpaths.
  - Result (`work/dumps/bench_phase2g.json`): `st60` `28.62 → 29.66 fps` (`2.01 VBL/fr`) Phase A, `26.67 fps` Phase B.
- **Phase 2H (Tier 2A: per-buffer generation-cached horizon with dirty-row restore):**
  - Relocated boot-only `rt_dir_buf` (512 B) to `DIR_BUF_TMP = $0ef800` (above `RT_SSP = $0ef800`).
  - Added `rt_hor_entry` (`$5c24`, bumps `rt_hor_gen` on `$82b6 != 0`), `rt_hor_cache` (`$5ca4`, per-buffer `[gen.l, (top_y,d3,d4,d5).l]` key + `rt_tb_hor_ymin[b]` partial-row skip via exact `$5c7c..$5ca0` advance), `rt_hor_nohor` (`$5de0`), and `rt_hor_stage` (`$5ade`).
  - Tracked `rt_tb_hor_ymin[b]` in `rt_hclip_xcol` (both STfm and STE) and reset in `rt_tb_enter` / `rt_hud_and_flip` `.hf_dirty`.
- **Visual Bug Fixes (adversarial extended `st60` / `ste60` verification):**
  - **Bug 1 (off-screen right-edge wraparound + phantom trailing 5-byte garbage bar):** Replaced inverted `add.w d0,d2; bls.w` right-clip in `rt_hclip_xcol` with explicit overflow-safe `cmpi.w #40,d1; bge.w` and `cmp.w d0,d2; bls.s` comparisons (also fixed left-clip `cmp.w d2,d1; bhs.w`).
  - **Bug 2 (`+$8000` progress-bar/Game-Over overwrite of `RT_BASE` when `SCREEN_BUF3` is active):** Guarded `$16`/`$1f` cursor handlers (`$01b56`/`$01b78` → `rt_txt_pos16`, clearing bit 7 while preserving `X` flag via `lsr.b #1,d0`) and routed `S=======G` progress bar (`$06316..$0631d` → `rt_prog_3buf` + `bra.s $06328`) and `GAME OVER` (`$065ce..$065d5` → `rt_gameover_3buf`) through `rt_draw_all3`. Verified `0` modified bytes across all `13,518 B` of immutable `RT_BASE` code (`$0ec018..$0ef4e6`) on both `st60` and `ste60`, including after live `rt_prog_3buf` marker advance (`$66 → $67`).
- Verified 7-target results (`tools/bench_sho.py`, `work/dumps/bench_phase2h.json`, `RUNME.TOS = 15,304 B`, `14,060 B` resident / `276 B` spare, `665.67 KiB` total): **STfm 60 Hz `30.34 fps` (`1.91 VBL/fr`) Phase A / `29.33 fps` (`44/90`) Phase B**, **STfm 50 Hz `33.79 fps` (`1.47 VBL/fr`) / `29.33 fps`**, **STE 60 Hz `32.14 fps` (`1.86 VBL/fr`) / `30.67 fps`**, **STE 50 Hz `35.52 fps` (`1.40 VBL/fr`) / `30.00 fps`**, **Mega STE 16 MHz `59.64 fps` (`1.00 VBL/fr`) / `60.00 fps`**, **TT030 `58.97 fps` (`1.00 VBL/fr`) / `60.00 fps`**, **Falcon 030 `49.29 fps` (`1.00 VBL/fr`) / `50.67 fps`**, exact 200 Hz parity (`dist/s = 18.6–19.3`, Phase B `dist_delta = 36` on all 7 targets).

### Phase 2I — STfm 60 Hz > 30 fps in Both Phase A & Phase B (DONE)
- Relocated `RT_SSP` / `DIR_BUF_TMP` to `$0efc00` (`RT_MAX_SZ = $3c00 = 15,360 B`) and carved two boot-populated LUTs out of free space below `M4_LUT_BASE = $0e3400`: `M10_LUT_BASE = $0e2700..$0e2fff` (2,304 B) and `STEEP_LUT_BASE = $0e3000..$0e33ff` (1,024 B), leaving `5,408 B` unused above `rt_pool_end = $0e11e0` (`POOL_1M_LIMIT = $0e2700`).
- **0-loop steep-slope DDA (`rt_road_interp`):** Added bit-exact `rt_steep_pos_sub` / `rt_steep_neg_sub` using `STEEP_LUT_BASE[s] = [(256//s)*4, 256%s]` and wired all 5 steep call sites (`.ri_lp` + all 3 `.ri_cs_lp` subcases `$40`, `$c0`, `$80`) so steep segments never leak back to original `$39fc..$3a84`.
- **`rt_road_setup` `M10_LUT_BASE`:** Replaced `mulu.w` + `add.l` + `swap` with `move.b (a1,d0.w),d0` (`a1` dead at `$39bc`).
- **`rt_road_persp` zero-skip:** Skipped `muls.w` on flat (`a4 == 0`) and straight (`a3 == 0`) segments.
- **`rt_road_fill`:** Single unsigned bounds checks (`cmp.w d6,d3/d4; bhs.s`) in both CPU and STE Blitter loops + branchless slide dispatch `jmp .rf_slide_end+4(pc,d0.w)` (`$4EFB004E`, `+$4E`).
- **`rt_hclip_xcol`:** Unclipped `.hb_start` fast-enter (shifts/add for `orig_h*10` in `.hb_trailing_5b` via `d6`), 2× unrolled `.wp_row`, and opaque-first `.op_row` with `d5 = -1` register compare.
- **`rt_road_outer` & `rt_clear_playfield`:** Single-row `n_tot == 1` endpoint-check skip + `$3f(a4)` read + fall-through `.ro_chk_adv`/`.rm_chk_adv` in `rt_road_outer`; 3-row (`480 B = 10 × 48 B`) 12-reg `movem.l` grass clear with 0..2-row tail in `rt_clear_playfield`.
- Verified adversarial `st60` & `ste60` integrity (`0` modified bytes in `RT_BASE` immutable code, `M10_LUT_BASE`, `STEEP_LUT_BASE`, `M4_LUT_BASE`; `rt_pool_end = $0e11e0`; all 7 watchpoints hit including `steep_pos`, `steep_neg`, `hb_clipped`, `wp_row`, `op_row`, `hb_trailing_5b`, `prog_3buf`; 15/15 screenshots spotless).
- Verified 7-target results (`tools/bench_sho.py`, `work/dumps/bench_phase2i.json`, `RUNME.TOS = 15,900 B`, `14,656 B` resident / `704 B` spare below `RT_SSP = $0efc00`, `666.3 KB` total): **STfm 60 Hz `34.83 fps` (`1.71 VBL/fr`) Phase A / `30.67 fps` (`46/90`) Phase B**, **STfm 50 Hz `35.17 fps` (`1.41 VBL/fr`) / `30.00 fps`**, **STE 60 Hz `36.21 fps` (`1.65 VBL/fr`) / `30.67 fps`**, **STE 50 Hz `36.21 fps` (`1.37 VBL/fr`) / `31.33 fps`**, **Mega STE 16 MHz `59.64 fps` (`1.00 VBL/fr`) / `60.00 fps`**, **TT030 `58.97 fps` (`1.00 VBL/fr`) / `60.00 fps`**, **Falcon 030 `49.29 fps` (`1.00 VBL/fr`) / `50.67 fps`**, exact 200 Hz parity (`dist/s = 18.6–19.3`, Phase B `dist_delta = 36` on all 7 targets).

### Phase 3 — Release Packaging & Pre-Release Hardware Checks
- `tools/package.sh` producing HD zip, standalone 8 MB ACSI `.vhd` (`tools/make_game_vhds.py`), and standard 720 KB (`80×2×9`) `.st` + uncompressed `.msa` floppy (`tools/check_floppy.py`).
- Add `tools/run_vhd.sh` and `tools/run_floppy.sh`, run full `.omp/skills/st-prerelease-check/SKILL.md` audit (cold boot ACSI VHD, GEM Desktop launch, dirty RAM, Blitter HOG vs IKBD, Mega STE cache, Falcon VIDEL/crossbar/cflush).

### Phase 4 — Visual Track Editor (`EDITOR.TOS`)
- Boot menu in `RUNME.TOS` (`ORIGINAL GAME`, `LOAD COURSE`, `TRACK EDITOR`).
- Pure 68000 ST-Low visual track & scenery editor (`EDITOR.TOS`) targeting the 4 course structs (`$0159f4..$0169d0`) and `SHOGRAFX.DIR`/`.DAT` chunk architecture, saving custom courses to `COURSES\*.SHC` with CRC-32 validation and `F7` Test Drive.

## Verified 1 MB / 2 MB+ Runtime Memory Map

| Range | Size | Owner |
|---|---:|---|
| `$000000..$0008ff` | 2.25 KB | Vectors, `$0200` `rte` stub, `$0300` SSP, `$0380..$0400` cleared |
| `$000900..$0462ff` | 278.5 KB | `HANGON.GAM` (pristine `GAME` binary, 285,184 B) |
| `$046118..$04828d` | ~8.4 KB | Runtime horizon & YM2149 buffers (tail of `GAME` BSS) |
| `$04828e..$0a5195` | 371.8 KB | All 34 preloaded `SHOgrafx` chunks (`SHOGRAFX.DAT`, 380,680 B even-aligned) |
| `$0a5196..$0e11df` | 240.1 KB | 1 MB 2-px rival pre-shift pool + odd-X player bike shifts (5.3 KB spare below `$0e2700`) |
| `$0a5800..$0eb1ff` | 278.5 KB | Boot-only `STAGE_1M_GAM` staging for `HANGON.GAM` (reclaimed before pre-shift generation) |
| `$0e2700..$0e2fff` | 2.25 KB | `M10_LUT_BASE` `9×256` B `(d0*m+5)//10` LUT for `rt_road_setup` (Phase 2I) |
| `$0e3000..$0e33ff` | 1.0 KB | `STEEP_LUT_BASE` `256×4` B steep-slope DDA LUT for `rt_road_interp` (Phase 2I) |
| `$0e3400..$0e37ff` | 1.0 KB | `M4_LUT_BASE` byte→4-plane mask LUT (moved out of `RT_BASE` in Phase 2G) |
| `$0e3800..$0e3fff` | 2.0 KB | `DIRTY_BUF_BASE` 3-buffer dirty rect tables (3 × 128 B used) |
| `$0e4000..$0ebfff` | 32.0 KB | `SCREEN_BUF3` 3rd hardware screen buffer (reclaims boot-only scratch `$0ea000..$0ebfff`) |
| `$0ec000..$0efbff` | 15.0 KB | `RT_BASE` resident runtime (`14,656 B` used; `704 B` spare below `RT_SSP = $0efc00`) |
| `$0efc00..$0efdff` | 0.5 KB | `DIR_BUF_TMP` boot-only `SHOGRAFX.DIR` manifest buffer (above `RT_SSP`) |
| `$0f0000..$0fffff` | 64.0 KB | Hardware ST-Low screens 0 & 1 (`$0f0000` / `$0f8000`) |
| `$100000..$184ea9` | 531.7 KB | 2 MB+ 1-px rival pre-shift pool (8 shifts `0..7` px; boot staging at `$100000` / `$150000`) |
