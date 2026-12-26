# Super Hang-On Enhanced — Roadmap & Memory Map

`enhanced by dad_prg v1.1`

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

### Phase 3 — Release Packaging & Pre-Release Hardware Checks (DONE)
- Added loader-only `AUTO\` subfolder `Dsetpath("..")` fallback in `patches/runme.s` (`fn_parent`, 0 B added to `RT_BASE`; still `14,656 B`, `704 B` spare below `RT_SSP = $0efc00`).
- Created `patches/README_HD.TXT`, `tools/mkfloppy.py` (720 KB `80×2×9`, TOS serial `b"SH1"`, uncompressed `.msa` pair + `WRITING_DISKS.TXT`), `tools/package.sh`, `tools/run_vhd.sh`, and `tools/run_floppy.sh`, and registered `super-hang-on` in `tools/make_game_vhds.py` (`SPECS`).
- Built release artifacts in `dist/` (gitignored):
  - `SuperHangOn_Enhanced_v1.0_HD.zip` (`255 KB`, `SHO/RUNME.TOS`, `SHO/FILES/*`, `SHO/README.TXT`, 8.3 uppercase)
  - `SuperHangOn_Enhanced_v1.0_VHD.zip` (`279 KB`, `SuperHangOn_v1.0.vhd` 8 MB `HDDRIVER` + FAT16 BGM, `README.TXT`)
  - `SuperHangOn_Enhanced_v1.0_Floppy.zip` (`508 KB`, `SuperHangOn_v1.0.st` + uncompressed `SuperHangOn_v1.0.msa` + `WRITING_DISKS.TXT`) — `tools/check_floppy.py` **`[PASS]`** (0 errors, 0 warnings).
- All 10 scripts in `tools/*.sh` passed `bash -n` and `HATARI=echo` dry-runs.
- Passed all 8/8 real-hardware pre-release gates (`.omp/skills/st-prerelease-check/SKILL.md`) against packaged `dist/` artifacts:
  1. `ste4_vhd` (4 MB STE TOS 1.62 `--gemdos-drive skip --acsi 0` `--fast-boot no`): PASS (`preshift_mode=1`, `pool_end=$184eaa`, `dist_delta=52`, `speed_end=175`).
  2. `ste1_vhd` (1 MB STE TOS 1.62 ACSI VHD cold boot `--fast-boot no`): PASS (`preshift_mode=0`, `pool_end=$0e11e0`, `dist_delta=53`, `speed_end=175`).
  3. `st1_floppy` (1 MB STfm TOS 1.04 720 KB `.st` cold boot `--fast-boot no`): PASS (`preshift_mode=0`, `pool_end=$0e11e0`, `dist_delta=53`, `speed_end=173`).
  4. `mste4_floppy` (4 MB Mega STE TOS 2.06 720 KB `.st` cold boot, `$ff8e21=$00` cache-off default): PASS (`preshift_mode=1`, `pool_end=$184eaa`, `frames_2p5s=180`, `dist_delta=75`, `speed_end=202`, clean `STAGE 1`).
  5. `ste4_auto_sub` (`C:\SHO\AUTO\RUNME.PRG` `Dsetpath("..")` fallback): PASS (`preshift_mode=1`, `pool_end=$184eaa`, `dist_delta=52`).
  6. `ste4_dirty_ram` (128/128 `$aa` bytes loaded into `$0380..$03ff` pre-boot via `loadbin`): PASS (0 nonzero bytes post-boot).
  7. `falcon_rgb` (14 MB Falcon 030 TOS 4.02 RGB): PASS (`VsetMode(-1)`, `VsetScreen(..., 3, 0xA2)`, `$ff8930=0x0001`, `$ff8937=0x03`, `frames_2p5s=202`).
  8. `falcon_vga` (14 MB Falcon 030 TOS 4.02 VGA): PASS (`VsetMode(-1)`, `VsetScreen(..., 3, 0x1B2)`, `$ff8930=0x0001`, `$ff8937=0x03`, `frames_2p5s=202`; note Hatari shows a left black border on the VGA race screen and green sky due to single-sample VIDEL palette emulation).

### Phase 4 — Boot Menu, Unified `SHC1` Course Packs & WYSIWYG Track Editor `EDITOR.TOS` (DONE, v1.1)
- **Boot Menu & Custom Course Browser in `RUNME.TOS` (`21,157 B`, `RT_BASE = 14,826 B` <= `$3b00`):** Fast word-span ST-Low Boot Menu (`1. PLAY ORIGINAL GAME`, `2. PLAY CUSTOM COURSES`, `3. TRACK EDITOR`, `4. EXIT TO DESKTOP`) using `Vsync` + XBIOS `Setpalette` (verified on STfm, STE, TT030 VGA, and Falcon 030 VGA), plus `COURSES\*.SHC` / `A:\*.SHC` browser and `Pexec("EDITOR.TOS", "MENU")` loop (`Pterm(42)` → Test Drive).
- **Unified `SHC1` Format (`tools/shocourse.py`):** 64 B header + 1–4 × 1,024 B course records (2–18 stages each, IEEE CRC-32), per-stage 14 B themes (enabling per-stage biome/horizon/palette/sprite transitions via `$0037ae: bra.s $37bc` on custom packs while stock stays authentic), 4 sprite slots/stage, 144 × 2 B road segments, and 144 B scenery patterns. Ships `WORLDTR.SHC` (`4,160 B`, 4 courses) and `SPRNTGP.SHC` (`1,088 B`, 1 course).
- **`SHC1` Compiler & Hooks (`SHC_SLOT0..2` `$0159f4..$016713`, `SHC_SLOT3` staged at `$0eb800 → $0e3a00`, `shc_hooks = 320 B == $140` at `$016740..$01687f`, `SHC_HISCORE` at `$016880`):** Fixed `$00117a` clobber (`$001578` only), kept `0x00` terminator after `str_rank_hdr`, clamped HUD course name to `<= 8` chars (`S02 MONA`), enabled `hk_wrap` for `1..3` course packs, restricted `hk_start` direct grid launch to Test Drive (`st.b $8293.l`), and cleared `$0420`/`$0426` in `hk_reset` to prevent stale HDDRIVER `resvector` jumps.
- **IKBD/MIDI ACIA Hardware Fix:** Discovered and fixed `ACIA=$83` wedging after `boot_menu` `Bconin(2)` returned on key-make before key-break: added 12-VBL TOS-safe `Bconstat`/`Bconin` drain in `.go_boot_game`, 6850 ACIA `$03 → $96` master reset in `rt_boot_finish`, and resident `rt_acia_clean` hook at `$00172c`. Verified `acia=$02` & `c_joy=True` on 8/8 pre-release gates.
- **Mouse-First WYSIWYG Track Editor (`EDITOR.TOS`, `20,245 B`, `~221 KB` RAM):** Live 3D Vista (all 9 real horizons with Color 2 → Color 0 sky remap, 27 real roadside sprites + vector `>`/`<` signs for `CHEV0`/`CHEV1`, exact `$8fdc`/`$93dc` curves & hills, `[D]` drive preview), dramatic 2× half-step 4×-deflection 2D Track Map, 8-Segment Visual Timeline (click/drag paint + right-click reset + non-duplicate `CLR` slots), continuous Elevation Ribbon + H7 Balance Fixer, 8-level Undo, and 6 Visual Modals (27-Sprite Picker p1+p2, 9-Horizon Picker, RGB Palette & 8 Biome Presets, Course Manager, Test Drive, File & Remix).
- **800 KB (`80×2×10`) Single-Floppy Packaging (`tools/package.sh`):** `SuperHangOn_Enhanced_v1.1_HD.zip` (`272 KB`), `SuperHangOn_Enhanced_v1.1_VHD.zip` (`296 KB`, 8 MB ACSI VHD), and `SuperHangOn_Enhanced_v1.1_Floppy.zip` (`540 KB`, `696.3 KB` payload, `~97.7 KB` free, `check_floppy.py` **`[PASS]`**).
- **Verified End-to-End (`tools/verify_editor.py`, `tools/bench_sho.py`, 8-gate matrix):**
  - Suite A (`ste4`, `st1`, `fal`) visually inspected across all screens & all 6 modals + `SPRNTGP.SHC` title screen.
  - Suite B (`WORLDTR.SHC` edit + save) validated `[PASS]` by `shocourse.py validate`.
  - Suite C (`SPRNTGP.SHC` live race) visually verified Stage 1 `COASTAL`/`SEAS` → Stage 2 `SUNSET` (`STAGE 2`, `EXTENDED PLAY`, `TIME 71`, `SPEED 256KM`) per-stage biome switch.
  - Suite D (8 MB ACSI VHD) verified direct Stage 2 grid launch (`COURSE S02 MONA`), `[R]` instant restart (`$2f05 → $3409`), and `[ESC]` reset + HDDRIVER auto-boot straight back into `EDITOR.TOS` at `MONACO S02/06`.
  - Zero-regression `bench_sho.py`: `st60` `34.83/30.67` (`1.71`), `ste60` `35.86/30.67` (`1.66`), `megaste` `59.64/60.00` (`1.00`), `falcon` `48.93/50.00` (`1.01`), `tt` `58.97/60.00` (`1.00`), exact 200 Hz parity (`dist/s = 18.6–19.0`, Phase B `dist_delta = 36–37`).
  - 8/8 real-hardware pre-release gates `[PASS]` against v1.1 `dist/` archives (`acia=$02`, `c_joy=True` on all 8).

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
| `$0e3a00..$0e3e5f` | 1.1 KB | `SHC_SLOT3` custom Course 3 runtime struct (staged via `$0eb800` on custom packs) |
| `$0e4000..$0ebfff` | 32.0 KB | `SCREEN_BUF3` 3rd hardware screen buffer (reclaims boot-only scratch `$0ea000..$0ebfff`) |
| `$0ec000..$0efbff` | 15.0 KB | `RT_BASE` resident runtime (`14,826 B` used; `278 B` spare below `$3b00` / `534 B` below `RT_SSP = $0efc00`) |
| `$0efc00..$0efdff` | 0.5 KB | `DIR_BUF_TMP` boot-only `SHOGRAFX.DIR` manifest buffer (above `RT_SSP`) |
| `$0f0000..$0fffff` | 64.0 KB | Hardware ST-Low screens 0 & 1 (`$0f0000` / `$0f8000`) |
| `$100000..$184ea9` | 531.7 KB | 2 MB+ 1-px rival pre-shift pool (8 shifts `0..7` px; boot staging at `$100000` / `$150000`) |

### Phase 5 — 2 MB+ Arcade Edition (`v2.0`) (DONE)
- Built alongside untouched 1 MB v1.1 (`tools/shopatch_2mb.py`, `tools/build_arcade_assets.py`, `tools/build_arcade_music.py`, `tools/package_2mb.sh`, `tools/run_2mb.sh`, `tools/run_2mb_vhd.sh`, registered as `super-hang-on-2mb` in `tools/make_game_vhds.py`).
- Conditional `-DARCADE_2MB=1` paths in `patches/runme.s` (`RUNME.TOS = 29,611 B`, `RT_BASE = 14,842 B <= $3b00`, `RT_2MB_EXT = 7,804 B <= $c000`, `shc_hooks = 348 B <= $1a0` at `$0166e0`) and `patches/editor.s` (`EDITOR.TOS = 21,363 B`, zero impact on 1 MB v1.1 `RUNME.TOS = 21,232 B`, `check_floppy.py [PASS]`).
- Real Sega Arcade Music & Superbike Engine (`SHOMUS.DAT` `58,304 B`, `$1e0000..$1ee3c0`, 23.1 KB spare): 7 songs from `epr-10649c.88` + 8 4-op YM2151 FM instruments (expanded across 6 tiers into `FM_TIERS_BASE = $0ce000..$0dffff`, `73,728 B`, zero-`VOL_TBL` mixer) + 8-piece SegaPCM drum kit + `SHOPCM.DAT` (`23,588 B`, `DIR` `74 B`: `CRASH`, pitch-tracked `1,644 B` SegaPCM `ENGINE` loop from bank 1 `$5b80`, `SKID`, authentic YM2151 FM `START_HI`/`START_LO` from `cmd $94`/`$95` patch `p3`, `PASS`). 6-ch 12,517 Hz Mono on 8 MHz STE / 8 MHz Mega STE; 7-ch 12,517 Hz Warm Stereo on 16 MHz+ Mega STE / TT030 / Falcon 030. Ch 6 `ENGINE` pitch-tracks `$00828a` (`0.53×..2.42×`, muted outside race/grid & during `CRASH`, suppressing YM2149 `d0=2`); all `d0=3` (`$2a64` + `$3378`) routed cleanly to 30-frame-cooldown low-pass `SKID` (eliminating roaring `REBOUND` bug); `[A] ARCADE AUDIO: ON/OFF` Boot Menu toggle, Falcon XBIOS crossbar mixing, LMC1992 Microwire init, lock-free `rt2_pending_sfx`, and clean YM2149 fallback on 2 MB STfm (`aud_run=0`).
- Features: 17 horizons (`BG 0..16`), 24 Timer-B skies (`SKY 0..23`), 47 full 25-scale roadside sprites (`$8d10[7,15,20,21]` zero-collision aliaser), chunky arcade player bike (`hflip=[True,True,True,False,False,False,False]` matching original ST lean) + 8-frame crash + 4 distinct **1:1 full-size (`54/48` px)** 1-px pre-shifted rival liveries (`pool_end=$19df20`, 57 KB spare below `$1ac000`), 48-stage `ARCADE.SHC` (`s9[4]` asphalt tarmac, `s9[3]` bright curbs/dashes, `s9[5]` ground), chrome Boot Menu logo (`SHOLOGO.DAT`), wrapped 1 MB RAM guard (`ldr_pal_saved`), and Test Drive `[R]` Timer B drain in `hk_restart`.
- 2 MB extra RAM map: `$0a5200..$0c8132` `SHOEXTLO.DAT` (143.2 KB, 23.7 KB spare), `$0ce000..$0dffff` `FM_TIERS_BASE` (73.7 KB), `$100000..$19df20` 1-px full-size rival pre-shifts (647 KB, 57 KB spare), `$1ac000..$1def02` `SHOEXTHI.DAT` (208.6 KB), `$1e0000..$1ee3c0` `SHOMUS.DAT` (58.3 KB, 23.1 KB spare), `$1f4000..$1f5e7c` `RT_2MB_EXT` (7.8 KB).
- Shared `SHC1` fix (both 1 MB & 2 MB): `SHC_SLOT0..2` set to 1,088 B each (`$0159f4`, `$015e34`, `$016274`; max 18-stage compiled size = 1,079 B), `SHC_SHARED`/`PAL`/`CFG`/`HOOK_BASE` moved to `$0166c0`/`$0166c0`/`$0166d0`/`$0166e0` (416 B gap before `SHC_HISCORE` at `$016880` — zero overlap!).
- Release archives (`dist/`, git-ignored): `SuperHangOn_Arcade2MB_v2.0_HD.zip` (`437 KB`), `SuperHangOn_Arcade2MB_v2.0_VHD.zip` (`460 KB`); 1 MB v1.1 rebuilt & verified (`check_floppy.py [PASS]`).
- Benchmarks (`work/dumps/bench_2mb_v20.json`): `ste2_60` `22.41/22.00 fps` (`2.58 VBL/fr`), `megaste` `57.86/56.00 fps` (`1.04`), `megaste_nc` `57.86/56.00 fps` (`1.03`), `tt` `58.62/60.00 fps` (`1.00`), `falcon` `49.29/50.00 fps` (`1.00`), exact 200 Hz parity (`18.6–18.9 dist/s` across all 5!).
- Pre-release matrix (`work/dumps/gates_2mb_v20.json`): **9/9 PASS, `game_warns=0` on all 9** (`ste4_vhd_ed_resume`, `ste2_vhd_arcade stereo=0`, `mste4_vhd stereo=1`, `ste4_dirty_ram`, `falcon_rgb stereo=1`, `falcon_vga stereo=1`, `ste1_ram_guard`, `v11_1mb_floppy`, `stfm2_ym_fallback aud_run=0`).
- Demo video: `work/SuperHangOn_2MB_v2.0_Demo.mp4` (`5.3 MB`, `59.6 s`, `mean -22.3 dB`, `max -4.5 dB`, zero clipping, zero DTS warnings).
