# Super Hang-On Enhanced v1.1

`enhanced by dad_prg v1.1`

- **Slug:** `super-hang-on`
- **Status:** **in progress** (Phases 1–4 complete — clean GEMDOS/HD/VHD/800 KB floppy port, **authentic arcade Boot Menu**, **Unified `SHC1` custom course packs** with per-stage biomes, **Mouse-First WYSIWYG Track Editor (`EDITOR.TOS`)** with Test Drive `[R]` restart & `[ESC]` warm-reset auto-resume, **IKBD/MIDI ACIA drain & master reset** (`rt_acia_clean` at `$00172c`), 5-machine boot, exact 200 Hz race-speed parity, pre-shifted smooth rival bikes, **Timer-B-gated triple buffering**, **adaptive plain-STE Blitter**, **dirty-plane playfield clear**, **lazy 3-bit HUD with per-char diff-skip**, **per-buffer generation-cached horizon**, **0-loop steep-slope DDA + LUT road setup/fill/sprite unroll**, and **8/8 real-hardware pre-release gates passed** with `acia=$02` & `c_joy=True`: **`34.83 / 30.67 fps` (`1.71 VBL/fr`) on 1 MB 8 MHz STfm @ 60 Hz**, **`35.86 / 30.67 fps` (`1.66 VBL/fr`) on STE @ 60 Hz**, **locked `59.64 / 60.00 fps` (`1.00 VBL/fr`) on 16 MHz Mega STE**, **`58.97 / 60.00 fps` on TT030**, and **`48.93 / 50.00 fps` on Falcon 030**!)
- **Base image:** `originals/Super Hang-On (1988)(Sega).st` (819,200 bytes, clean single-disk image, untouched)

## 2 MB+ Arcade Edition (`v2.0`) — Sega Arcade Assets + STE/TT/Falcon DMA Audio

`enhanced by dad_prg v2.0` (`ARCADE 2MB  BY DAD PRG V2.0`)

A separate **`>= 2 MB RAM`** edition built alongside the untouched 1 MB v1.1 edition (`build/game_2mb/`, `tools/shopatch_2mb.py`, `tools/package_2mb.sh`), borrowing authentic assets from the unencrypted Sega arcade ROM set (`alt/mame/shangon.zip`, git-ignored) via deterministic compiler `tools/build_arcade_assets.py` (with automatic clean 1 MB RAM guard screen displaying a wrapped 3-line black-on-white notice if launched on 1 MB ST/STE):

- **Real Sega Arcade Music, Superbike Engine & Hardware DMA Audio (`$ff8900`, `RT_2MB_EXT = $1f4000`, `9,166 B`):** Compiled deterministically by `tools/build_arcade_music.py` from `epr-10649c.88` + SegaPCM ROMs (`SHOMUS.DAT` `58,304 B` at `$1e0000..$1ee3c0`, 23.1 KB spare): all **7 original Sega arcade songs** (*Select Your Music*, *Outride a Crisis*, *Sprinter*, *Winning Run*, *Hard Road*, *Name Entry*, *Goal Fanfare*), **8 4-op YM2151 FM instruments** boot-expanded across 6 volume tiers into `$0ce000..$0dffff` (`73,728 B`, zero-`VOL_TBL` mixer), **8-piece SegaPCM drum kit**, and **`SHOPCM.DAT` (`23,588 B` / `DIR` `74 B`)**: **pitch-tracked SegaPCM superbike `ENGINE` loop** (`1,644 B` RMS-flattened 2×-tiled loop from bank 1 `$5b80`, speed-mapped `0.53×..2.42×` on dedicated Ch 6, muted outside race/grid & during `CRASH`, suppressing YM2149 `d0=2`), **authentic Sega YM2151 FM Start Lights** (`START_LO` `$0f00` / `START_HI` `$0f82` from `cmd $94`/`$95` patch `p3`, 4-track octave+24 ms chorus, prio `4`), plus balanced SFX (`CRASH`, low-pass 30-frame-cooldown `SKID`, `PASS` — zero roaring `REBOUND` bug). **5-item Boot Menu** (`1. PLAY ARCADE EDITION` default loading `COURSES\ARCADE.SHC`, `2. PLAY ORIGINAL ST COURSES`, `3. PLAY CUSTOM COURSES`, `4. TRACK EDITOR`, `5. EXIT TO DESKTOP`) with **`[A]` audio mode cycle** (`6KHZ MONO` → `12KHZ MONO` → `12KHZ STEREO` → `YM2149 (OFF)`) **both on the Boot Menu and live on the Music Select screen** (`PRESS A - AUDIO ...`, instantly restarting the highlighted preview track at the new rate/mode; lazy-expands `FM_TIERS_BASE` on first switch if booted in `YM2149 OFF`): defaults to **6-ch 6,258 Hz Mono** on plain 8 MHz STE (~16% CPU) and **7-ch 12,517 Hz Warm Stereo** on 16 MHz+ Mega STE / TT030 / Falcon 030 (with Falcon 2× sample-dup for exact pitch at `CLK_12K`). Auto-enables **Mega STE 16 MHz + 16 KB cache (`$ff8e21=$03`)** safely under a bus-error trap at boot (fixes backwards bit check in `rt2_audio_init`; on real hardware, DMA reads ST-RAM directly while the 16 KB CPU cache stays coherent via Mega STE hardware clear on DMA/Blitter). Falcon 030 XBIOS `Devconnect`/`Soundcmd` crossbar mixing (`$ff8930=$0001`, `$ff8937=$03`), LMC1992 Microwire init, lock-free `rt2_pending_sfx`, DMA silence in `rt_tb_exit`/`hk_reset`, and clean YM2149 fallback on 2 MB STfm (`aud_mode=0, aud_run=0`).
- **17 Real Horizons (`BG 0..16`, `SHOEXTLO.DAT` `143,154 B` at `$0a5200..$0c8132`, 23.7 KB spare below `$0ce000`):** Adds 8 arcade-derived ST-format 2-layer horizons (`MTFJ` Mt. Fuji, `TOKY`, `MANH`, `PYRM`, `ALPS`, `MESA`, `CLDS`, `NITE`).
- **24 Timer-B Sky Gradients (`SKY 0..23`):** Adds 14 arcade skies (`NITE`, `OSUN`, `VDUS`, `PSUN`, `DAWN`, `MFOG`, `MINT`, `AZUR`, `COAS`, `LVND`, `CRIM`, `COBL`, `CREM`, `LIME`), patched via `$0059b6`.
- **47 Roadside Sprites (`0..46`, `SHOEXTHI.DAT` `208,642 B` at `$1ac000..$1def02`):** Adds 20 full 25-scale arcade props/billboards/trees (`7:SUSHI`, `15:RUINS`, `20:STEAK`, `21:NOVA`, `26:HLAMP`, `32..46: BOOT, BIRDL, CRUSH, BRDG2, RKCHN, NGK2, KEIH2, ACACA, PINE, CYPRS, BONSA, OAK, BCACT, VLAMP, LOGS`), zero-collision stage-slot aliaser (`$002ae0` -> `$8d10[7,15,20,21]`), converted in-place to bit-15 hybrid format at boot.
- **Full-Size Arcade Bikes:** Chunky arcade player bike (7 poses, symmetric 8-px X `[128,136,144,144,144,144,136]`, `hflip=[True,True,True,False,False,False,False]` matching original ST lean direction, `y=0` bottom-aligned, old wheel/brake/exhaust overlays removed), 8-frame arcade crash/tumble (`$0034a6`), and 4 distinct **1:1 full-size (`54/48` px)** 1-px smooth rival liveries (`BLUE`, `GREEN`, `GOLD`, `SILVR`): **STE HW-Blitter barrel-shift skew (`preshift_mode=2`, `pool_end=$110cdc`, saving ~564 KB RAM)** on plain 2 MB STE, and 8-shift pre-shifted pool (`preshift_mode=1`, `pool_end=$19df20`, **57 KB spare** below `$1ac000`) on Mega STE / TT030 / Falcon 030.
- **48-Stage `ARCADE.SHC` Pack (`4,160 B`, `flags=$03`, 0 warnings):** Derived from Sega's 44 road splines (`sub_rom $019ec`) and 24 arcade stage biomes (`main_rom $08aec` — road asphalt from `s9[4]`, bright curbs/dashes from `s9[3]`, ground from `s9[5]`, midnight slate-navy tarmac `$113/$114` + cream curbs `$665` on `BM08`) across Africa (6), Asia (10), America (14), and Europe (18).
- **Upgraded 2 MB WYSIWYG Track Editor (`EDITOR.TOS -DARCADE_2MB=1`, `21,363 B`):** Streams `SHOEXTLO.DAT` horizons (`bg_null=[]`) and `SHOEXTHI.DAT` sprites (all 45 non-chevron sprites loaded), 2-page Horizon Picker (`P1/2..P2/2`), 4-page Sprite Picker (`P1/4..P4/4`), 24 skies, 8 arcade biome presets (`SAVANNA`, `MT FUJI`, `TOKYO NT`, `MANHATN`, `PYRAMID`, `ALPS`, `CANYON`, `V.DUSK`), defaults to `ARCADE.SHC`, saves `flags=$03`, and passes Test Drive `[R]` restart (with clean Timer B drain in `hk_restart`) + `[ESC]` auto-resume on the 8 MB ACSI VHD.
- **Chrome Boot Menu Logo (`SHOLOGO.DAT`, `7,492 B`, `288×56`):** Seamless dark navy (`$0003`) chrome `SUPER HANG-ON` logo above `ARCADE 2MB EDITION - DAD PRG V2.0`.
- **2 MB Release Artifacts (`dist/`, git-ignored):** `SuperHangOn_Arcade2MB_v2.0_HD.zip` (`437 KB`, `SHO2MB/` 8.3 uppercase) and `SuperHangOn_Arcade2MB_v2.0_VHD.zip` (`460 KB`, 8 MB auto-booting `SuperHangOn_2MB_v2.0.vhd`). Launchers: `tools/run_2mb.sh [ste2|ste4|megaste|tt|falcon]` and `tools/run_2mb_vhd.sh [ste2|ste4|megaste|tt|falcon]`.
- **2 MB Runtime Size Checks (`tools/shopatch_2mb.py`):** `RUNME.TOS = 31,033 B`, `RT_BASE = 15,038 B` (`$3abe <= $3b00`), `RT_2MB_EXT = 8,708 B` (`$2204 <= $c000`), `shc_hooks = 348 B` (`$15c <= $1a0`, zero overlap with `SHC_HISCORE` at `$016880` after moving `SHC_SLOT0..2` to 1,088 B each and `SHC_HOOK_BASE` to `$0166e0`).

### 2 MB v2.0 Benchmarks (`tools/bench_sho.py --2mb`, `ARCADE.SHC` Africa Stage 1, 1-px `0b11111111`)

Measured honestly under cycle-exact Hatari (no artificial `hatari-option --cpuclock 16` shortcuts on Mega STE — `RUNME.TOS` auto-enables `$ff8e21=$03` on cold boot so real Mega STE 8 MHz uncached ST-RAM wait-states apply):

| Machine | Config | **v2.0 FPS (A / B)** | VBL/fr | Rival Mode (`pool_end`) | Phase A Speed / `dist` (`dist/s`) | Phase B `dist` / `speed_end` (`dx`) |
|---|---|---:|---:|---|---|---|
| **STE 2 MB 50** | 8 MHz, 2 MB, TOS 1.62, 50 Hz (`6KHZ MONO` default) | **`24.00 / 14.00`** | **`2.08`** | HW-Blitter 1-px (`$110cdc`) | `154 → 236` / `60` (`20.0/s`) | `32` / `212` (`+62`) |
| **STE 2 MB 60** | 8 MHz, 2 MB, TOS 1.62, 60 Hz (`6KHZ MONO` default) | **`23.33 / 14.00`** | **`2.57`** | HW-Blitter 1-px (`$110cdc`) | `154 → 236` / `60` (`20.0/s`) | `32` / `212` (`+59`) |
| **Mega STE** | 16 MHz + cache (unpoked `$ff8e21=$03`), 2 MB, TOS 2.06, 60 Hz (`12KHZ STEREO`) | **`32.00 / 20.00`** | **`1.88`** | 8-shift 1-px (`$19df20`) | `150 → 234` / `59` (`19.7/s`) | `33` / `209` (`+64`) |
| **Mega STE (no cache)** | 16 MHz cache OFF (`$ff8e21=$02`), 2 MB, TOS 2.06, 60 Hz (`12KHZ STEREO`) | **`15.67 / 10.00`** | **`3.83`** | 8-shift 1-px (`$19df20`) | `154 → 236` / `59` (`19.7/s`) | `32` / `175` (`-26`) |
| **TT030** | 32 MHz, 4 MB, TOS 3.06, VGA 60 Hz `--mmu true` (`12KHZ STEREO`) | **`59.67 / 60.00`** | **`1.00`** | 8-shift 1-px (`$19df20`) | `146 → 232` / `58` (`19.3/s`) | `31` / `185` (`+30`) |
| **Falcon 030** | 16 MHz, 14 MB, TOS 4.02, RGB 50 Hz\* (`12KHZ STEREO`) | **`49.67 / 50.00`** | **`1.01`** | 8-shift 1-px (`$19df20`) | `146 → 232` / `58` (`19.3/s`) | `31` / `185` (`+34`) |

*Audio-mode spot matrix (before STE2 HW-Blitter 1-px upgrade, `ARCADE.SHC` Africa S1): 8 MHz STE 50 Hz ran ~`21.1 fps` (`6KHZ MONO`), ~`17.5 fps` (`12KHZ MONO`), ~`25.0 fps` (`YM2149 OFF`); Mega STE `$ff8e21=$03` ran ~`30.0–32.0 fps` (`12KHZ STEREO`), ~`36.6 fps` (`6KHZ MONO`), ~`41.0 fps` (`YM2149 OFF`).*

### 2 MB v2.0 Pre-Release Hardware Matrix (9/9 PASS, `game_warns=0`)

- **`ste4_vhd_ed_resume`** (4 MB STE VHD cold boot → `EDITOR.TOS` S02 → Test Drive → `[R]` restart `3000 → 3209` with crisp desert road colors → `[ESC]` warm reset auto-resume to `AFRICA S02/06`): **PASS** (`game_warns=0`; `boot_warns=11` / `post_esc_warns=6` strictly from TOS 1.62 `$41fffe` RAM probe + HDDRIVER IDE/SCSI probes `$fff00039..f9`, `$ffff8781`).
- **`ste2_vhd_arcade`** (2 MB STE VHD cold boot → `ARCADE.SHC`): **PASS** (`acia=$02`, `c_joy=True`, `ext_ok=1`, `pool_end=$19df20`, `aud_run=1`, `stereo=0`, `cur_song=1`, `songs_started=3`, `dma_ticks=2148`, `sfx_plays=4`, `speed=175`, `game_warns=0`).
- **`mste4_vhd`** (4 MB Mega STE 16 MHz VHD cold boot, `$ff8e21=3` enabled pre-boot): **PASS** (`acia=$02`, `c_joy=True`, `ext_ok=1`, `pool_end=$19df20`, `aud_run=1`, `stereo=1`, `cur_song=1`, `songs_started=3`, `dma_ticks=2057`, `sfx_plays=3`, `speed=177`, `game_warns=0`).
- **`ste4_dirty_ram`** (`$aa` across `$0380..$03ff` pre-boot): **PASS** (`acia=$02`, `c_joy=True`, `ext_ok=1`, `aud_run=1`, `stereo=0`, `dma_ticks=2171`, `boot_warns=0`, `game_warns=0`).
- **`falcon_rgb` & `falcon_vga`** (14 MB Falcon 030 TOS 4.02): **PASS** (`xb8930=$0001`, `xb8937=$03`, `acia=$02`, `c_joy=True`, `ext_ok=1`, `aud_run=1`, `stereo=1`, `dma_ticks=2046`, `boot_warns=0`, `game_warns=0`).
- **`ste1_ram_guard`** (1 MB STE TOS 1.62): **PASS** (cleanly wrapped 3-line black-on-white notice, `boot_warns=0`, `game_warns=0`).
- **`v11_1mb_floppy`** (1 MB STfm TOS 1.04, `SuperHangOn_Enhanced_v1.1_Floppy.zip`, `check_floppy.py [PASS]`): **PASS** (`acia=$02`, `c_joy=True`, `speed=175`, `game_warns=0`, zero regressions from shared `runme.s` fixes).
- **`stfm2_ym_fallback`** (2 MB plain STfm TOS 1.04): **PASS** (`acia=$02`, `c_joy=True`, `ext_ok=1`, `pool_end=$19df20`, `aud_run=0`, `songs_started=0`, `dma_ticks=0`, `sfx_plays=0`, `game_warns=0` — clean YM2149 fallback).

## Documentation

- [`PLAN.md`](PLAN.md) — 4-phase roadmap (Phase 1 GEMDOS/parity, Phase 2 smooth bikes + >30 fps 60 Hz push, Phase 3 HD/VHD/floppy packaging & 8-gate checks, Phase 4 Boot Menu + `SHC1` + WYSIWYG `EDITOR.TOS` — all done) and verified 1 MB / 2 MB+ memory map.
- [`work/notes/VBL_BUDGET.md`](work/notes/VBL_BUDGET.md) — Instruction-level 1 MB 8 MHz STE VBL budget breakdown (100.00% cycle partition, double-buffering & Timer C YM2149 findings).
- [`TRIAGE.md`](TRIAGE.md) — Historical initial queue triage snapshot.

## Phase 1–2I Summary (`build/game/`, 696.3 KB total — fits 800 KB floppy with ~97.7 KB free)

- **Clean GEMDOS/HD loader (`RUNME.TOS`, 21,157 B; `14,826 B` resident runtime at `RT_BASE = $0ec000`, `278 B` spare below `$3b00` / `534 B` below `RT_SSP = $0efc00`):** Extracts `FILES\HANGON.GAM` (285,184 B), `FILES\SHOGRAFX.DAT` (380,680 B untouched on disk, all 34 preloaded chunks), and `FILES\SHOGRAFX.DIR` (480 B) deterministically from `originals/Super Hang-On (1988)(Sega).st` with zero raw FDC sector I/O, plus an `AUTO\` subfolder `Dsetpath("..")` fallback if launched from `SHO\AUTO\RUNME.PRG`.
- **ST / STE / Mega STE / TT030 / Falcon 030 compatibility:**
  - Fixes `$1954` 14 MB Falcon screen-base mask bug (`$ffff8201 & $0f` → `$0f0000`/`$0f8000`, clears `$ffff820d`).
  - Falcon VIDEL ST-Low auto-switch (`VsetMode`/`VsetScreen`) + `Vsync` + XBIOS `Setpalette` on Boot Menu + bus-error-safe DMA crossbar init (`$ff8930`–`$ff893a`).
  - TT030 (`--mmu true`) cookie-free `TC.E = 0` + `pflusha` (preserving `TT0`/`TT1` I/O cache-inhibit) + `$ffff820a`/`$ffff8260` guards.
  - Clears `$0380..$0400`, zeros `VBR` on 68010+, stages 1 MB `HANGON.GAM` safely at `$0a5800..$0eb200` (below `RT_BASE = $0ec000`), flushes 68020–060 I+D caches (`cflush`), and drains/resets IKBD+MIDI ACIA (`12-VBL Bconstat/Bconin` drain in `.go_boot_game`, `6850` `$03 → $96` master reset in `rt_boot_finish`, and resident `rt_acia_clean` at `$00172c` right before `HANGON.GAM` enables MFP IERB bit 6) so real-hardware keypresses on the Boot Menu never wedge GPIP4 `/IRQ`.
- **Exact 200 Hz race-speed parity:** Fractional-remainder accumulators on player steering (`$29d2`, `/20`), skid threshold (`$2a40`, `/200`), rival Z distance (`$2da2`, combined `/2000`), rival lateral weaving (`$2df0`, `/200`), and crash/finish recentering (`$342c`, `/200`), reset at race start (`$110e`).
- **Phase 2 smooth pre-shifted bikes (0 B disk growth, zero runtime `$3d2c` flips):**
  - **1 MB STfm (`preshift_mode = 0`):** 4 shifts (`0, 2, 4, 6` px = 2-px smooth) across 13 oriented rival tables × 25 scales in `$0a5196..$0e11e0` (36.4 KB spare below boot scratch `$0ea000`).
  - **1 MB plain STE (`preshift_mode = 2`):** True **1-px smooth rival bikes (`0b11111111`)** via the STE Blitter hardware barrel shifter (`BLT_SKEW`), storing only 1 base slot per table/scale (`pool_end = $0b08f8`, saving ~194 KB RAM!).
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
- **Title credit:** `ENHANCED BY DAD PRG V1.1` on the Boot Menu and row 23 of the title/copyright screen.

## Phase 4 Summary — Boot Menu, Unified `SHC1` Packs & WYSIWYG Track Editor (`EDITOR.TOS`, `20,245 B`)

- **Arcade Boot Menu in `RUNME.TOS`:** Fast word-span ST-Low Boot Menu (`1. PLAY ENHANCED GAME`, `2. PLAY CUSTOM COURSES`, `3. TRACK EDITOR`, `4. EXIT TO DESKTOP`) using `Vsync` + XBIOS `Setpalette` (verified crisp navy/red/gold on STfm, STE, TT030 VGA, and Falcon 030 VGA) plus `COURSES\*.SHC` / `A:\*.SHC` Custom Course Browser.
- **Unified `SHC1` Course Pack Format (`tools/shocourse.py`):** 64-byte header + 1–4 × 1,024-byte course records (2–18 stages each, IEEE CRC-32), per-stage 14-byte themes (unlocking per-stage biome/horizon/palette/sprite transitions via `$0037ae: bra.s $37bc` on custom courses while stock stays authentic), 4 sprite slots/stage, 144 × 2 B road segments, and 144 B scenery patterns. Ships two validated starter packs in `COURSES\`: `WORLDTR.SHC` (`4,160 B`, 4 courses: `MONACO` 6 stg, `ALPS GP` 8 stg, `TOKYO` 10 stg, `SAHARA` 12 stg) and `SPRNTGP.SHC` (`1,088 B`, 1 course: `SPRINT GP` 4 stg).
- **Mouse-First WYSIWYG Track Editor (`EDITOR.TOS`, `~221 KB` total RAM — safe on 1 MB STfm):**
  - **Live 3D Vista** streaming all 9 real horizons (with Color 2 → Color 0 sky remap so mountains blend seamlessly into the live sky) and 27 real roadside sprites (plus vector `>`/`<` warning signs for `CHEV0`/`CHEV1`), exact `$8fdc` curves & `$93dc` hills, and live drive preview (`[D]`).
  - **Interactive 2D Track Map** (two half-steps/seg, 4× deflection, click any point to jump to stage & segment), **8-Segment Visual Timeline** (click/drag paint + right-click reset, `CLR` non-duplicate slots), **Continuous Elevation Ribbon + H7 Balance Fixer**, and **8-level Undo**.
  - **6 Visual Modals:** 27-Sprite Picker (2 pages, `[`/`]`/`Space` or mouse), 9-Horizon Picker (all 9 real horizons with navy label bars), RGB Palette & 8 Biome Presets, Course Manager (1–4 courses, 2–18 stages, procedural stage generator, timers, crowd), Test Drive (`TEST THIS STAGE` / `TEST FULL COURSE` / Music), and File & Remix (`COURSES\` / `A:\` + stock Africa/Asia/America/Europe remix templates).
- **Test Drive & Auto-Resume (`COURSES\_TEST.SHC`):** Direct launch onto Stage N grid (HUD course name capped to `<= 8` chars, e.g. `S02 MONA`), `[R]` instant in-RAM restart (`$3409` / 52 s reset verified), `[P]` pause, and `[ESC]` clean reset (clearing `$0420`/`$0426` so HDDRIVER `resvector` never jumps into stale game RAM) auto-resuming straight back into `EDITOR.TOS` at the exact saved stage & segment (`MONACO S02/06` verified on 8 MB ACSI VHD!).

## Benchmark Progression (`tools/bench_sho.py`, Africa Stage 1)

Baseline pristine floppy on 1 MB 8 MHz STE ran at **~16.1–16.5 fps** (`3.01–3.10` VBLs/frame; see [`work/notes/VBL_BUDGET.md`](work/notes/VBL_BUDGET.md)).

| Machine | Config | Phase 1 FPS | Phase 2I FPS | **v1.1 FPS (A / B)** | v1.1 VBL/fr | Rival Mode (`shift mask`) | Phase A Speed / `dist` (`dist/s`) | Phase B `dist` / `speed_end` (`dx`) |
|---|---|---:|---:|---:|---:|---|---|---|
| **STfm 60** | 8 MHz, 1 MB, TOS 1.04, 60 Hz | — | `34.83` (`30.67` B) | **`34.67 / 30.67`** | **`1.73`** | 2-px (`0b01010101`, `$0e11e0`) | `150 → 234` / `59` (`19.7/s`) | `37` / `257` (`+107`) |
| **STE 50** | 8 MHz, 1 MB, TOS 1.62, 50 Hz | — | `36.21` (`31.33` B) | **`36.00 / 31.33`** | **`1.40`** | HW-Blitter 1-px (`0b11111111`, `$0b08f8`) | `150 → 234` / `58` (`19.3/s`) | `37` / `257` (`+113`) |
| **STE 60** | 8 MHz, 1 MB, TOS 1.62, 60 Hz | — | `36.21` (`30.67` B) | **`35.67 / 30.67`** | **`1.68`** | HW-Blitter 1-px (`0b11111111`, `$0b08f8`) | `150 → 234` / `59` (`19.7/s`) | `37` / `257` (`+113`) |
| **Mega STE** | 16 MHz + cache (`$ff8e21=$03`), 2 MB, TOS 2.06, RGB 60 Hz | `34.00–35.33` | `59.64` (`60.00` B) | **`59.64 / 60.00`** | **`1.00`** | 1-px (`0b11111111`, `$184eaa`) | `146 → 228` / `53` (`18.9/s`) | `36` / `254` (`+41`) |
| **Falcon 030** | 16 MHz, 14 MB, TOS 4.02, RGB 50 Hz\* | `50.00` | `49.29` (`50.67` B) | **`48.93 / 50.00`** | **`1.01`** | 1-px (`0b11111111`, `$184eaa`) | `146 → 228` / `53` (`18.9/s`) | `37` / `254` (`+42`) |
| **TT030** | 32 MHz, 4 MB, TOS 3.06, VGA 60 Hz `--mmu true` | `60.33` | `58.97` (`60.00` B) | **`58.97 / 60.00`** | **`1.00`** | 1-px (`0b11111111`, `$184eaa`) | `142 → 228` / `54` (`18.6/s`) | `36` / `254` (`+39`) |

*\*Hatari's Falcon VIDEL renderer samples the ST palette once per frame instead of per scanline; Timer B fires accurately on real hardware. 50 Hz STfm/STE measured in Phase 2I (`work/dumps/bench_phase2i.json`): `35.17 / 30.00 fps` (`1.41 VBL/fr`) and `36.21 / 31.33 fps` (`1.37 VBL/fr`).*

## Packaging, Release Artifacts (`dist/`, git-ignored) & Hardware Verification

Built via `games/2-in_progress/2-mid/super-hang-on/tools/package.sh`:

| Artifact | Size | Contents |
|---|---:|---|
| `SuperHangOn_Enhanced_v1.1_HD.zip` | 272 KB | `SHO/RUNME.TOS`, `SHO/EDITOR.TOS`, `SHO/FILES/*`, `SHO/COURSES/*.SHC`, `SHO/README.TXT` (8.3 uppercase) |
| `SuperHangOn_Enhanced_v1.1_VHD.zip` | 296 KB | 8 MB auto-booting `SuperHangOn_v1.1.vhd` (`HDDRIVER` + FAT16 BGM) + `README.TXT` |
| `SuperHangOn_Enhanced_v1.1_Floppy.zip` | 540 KB | 800 KB `80×2×10` `SuperHangOn_v1.1.st` (serial `SH1`, `~97.7 KB` free for saving custom `.SHC` packs) + uncompressed `.msa` + `WRITING_DISKS.TXT` (`check_floppy.py` **`[PASS]`**) |

Pre-release hardware matrix verified **8/8 PASS** against packaged v1.1 `dist/` archives (every gate booted through the Boot Menu to `$70=$1a92`, `$753c=$ff`, clean **`acia=$02`**, and **`c_joy=True`**!): `ste4_vhd` (4 MB STE TOS 1.62 ACSI VHD), `ste1_vhd` (1 MB STE TOS 1.62 ACSI VHD), `st1_floppy` (1 MB STfm TOS 1.04 800 KB `.st`), `mste4_floppy` (4 MB Mega STE 16 MHz TOS 2.06 800 KB `.st`), `ste4_auto_sub` (`C:\SHO\RUNME.TOS`), `ste4_dirty_ram` (`loadbin` `$aa` into `$0380..$03ff` pre-boot), `falcon_rgb` (14 MB Falcon 030 TOS 4.02 RGB), and `falcon_vga` (14 MB Falcon 030 TOS 4.02 VGA).

## Building, Benchmarking & Running

```sh
python3 games/2-in_progress/2-mid/super-hang-on/tools/shopatch.py      # Build build/game/RUNME.TOS + EDITOR.TOS + FILES/ + COURSES/
python3 games/2-in_progress/2-mid/super-hang-on/tools/shocourse.py info games/2-in_progress/2-mid/super-hang-on/build/game/COURSES/WORLDTR.SHC
games/2-in_progress/2-mid/super-hang-on/tools/package.sh               # Build HD zip, 8 MB VHD zip & 800 KB floppy zip
python3 games/2-in_progress/2-mid/super-hang-on/tools/verify_editor.py # Suites A-D (modals, save, biome switch, VHD Test Drive/resume)
python3 games/2-in_progress/2-mid/super-hang-on/tools/bench_sho.py     # Multi-machine atomic FPS & parity benchmark

games/2-in_progress/2-mid/super-hang-on/tools/run_ste.sh               # STE 1 MB, TOS 1.62 (default)
games/2-in_progress/2-mid/super-hang-on/tools/run_st.sh                # STfm 1 MB, TOS 1.04
games/2-in_progress/2-mid/super-hang-on/tools/run_megaste.sh           # Mega STE 2 MB, 16 MHz, TOS 2.06
games/2-in_progress/2-mid/super-hang-on/tools/run_tt.sh                # TT030 4 MB, 32 MHz, TOS 3.06, VGA, --mmu true
games/2-in_progress/2-mid/super-hang-on/tools/run_falcon.sh            # Falcon 030 14 MB, 16 MHz, TOS 4.02
games/2-in_progress/2-mid/super-hang-on/tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]    # Standalone 8 MB VHD
games/2-in_progress/2-mid/super-hang-on/tools/run_floppy.sh [ste|ste4|st|megaste|tt|falcon] # 800 KB .st floppy
games/2-in_progress/2-mid/super-hang-on/tools/run_2mb.sh [ste2|ste4|st2|megaste|tt|falcon] # 2 MB+ GEMDOS launcher (fixed flags)
games/2-in_progress/2-mid/super-hang-on/tools/run_2mb_vhd.sh [ste2|ste4|megaste|tt|falcon] # 2 MB+ standalone 8 MB VHD
games/2-in_progress/2-mid/super-hang-on/tools/run_orig.sh              # Pristine original floppy on STE 1 MB
```

All GEMDOS wrappers delegate to `tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]`; `run_vhd.sh` and `run_floppy.sh` extract the latest matching zip from `dist/` and boot with `--gemdos-drive skip`.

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
