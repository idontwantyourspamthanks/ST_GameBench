# Fire and Ice — 1 MB 8 MHz STE Phase 2 Engine & Performance Report

Measured from the passing Gamebench autopilot run (`./gb autopilot fire-and-ice`, exit 0):
- `sources`: `.gamebench/fire-and-ice/sources-e868a039af2c` (pass)
- `build`: `.gamebench/fire-and-ice/build-0b9970a78bc3` (pass — `fi_ste=10,996 B` staged / `11,230 B` runtime, `boot=64 B`, `FIRA1.FIC=102670->109644 B (unp 0x34af4)`, `stage_end=$09d181 < $0a0000`, `FIAU=2,882 B`, `FA*=325,636 B`, `FI0=32,128 B`)
- `baseline-play`: `.gamebench/fire-and-ice/baseline-play-edbb09ff67e8` (pass — `12.58 Hz` logic, `24.83 fps` render, `cam_x: 0 -> 145 -> 0`)
- `perf-ste`: `.gamebench/fire-and-ice/perf-ste-825c6693a404` (pass — 1 MB STE, 4 MB STE, 1 MB STfm fallback, World 2, `video_ste: 6,755 writes, 0 midline / 0 late`, 8 vs 16 MHz parity `4.96%`)
- `audio-ste`: `.gamebench/fire-and-ice/audio-ste-c51de629ede0` (pass — `FA0`/`FAT`/`FA1`/`FA2` 4-ch stereo STE DMA, SFX, silent YM2149, `FI0` Coyote splash, Title copper bars, gameplay copper sky, twinkling night-sky stars)

All timings ran in headless Hatari (`sound=True`, `--joy1 keys`, cycle-exact 8 MHz PAL 50 Hz = **160,256 cycles/VBL**) with `originals/` and `alt/amiga/` untouched.

---

## 1. Stock vs Phase 1 vs Phase 2 Comparison (1 MB 8 MHz STE, TOS 1.62)

| Scenario | Stock (`VBL_BUDGET.md`) | Phase 1 (No DMA / No Sky) | Phase 2 (4-Ch Amiga DMA + Copper Sky) | Phase 2 vs Stock |
|---|---:|---:|---:|---|
| **Idle (`idle1`, `cam_x=0`)** | `12.39 fps` (`41.65%` idle) | `25.00 fps` (`52.17%` idle) | **`25.00 fps` (`40.35%` idle)** | **2.02×** FPS |
| **Active scroll + fire (`right1`)** | `11.70 fps` (`14.50%` idle) | `25.18 fps` (`52.02%` idle) | **`24.82 fps` (`26.74%` idle)** | **2.12×** FPS, **+12.2 pp** idle |
| **Peak combat burst (`right2`, `cam_x: 72→161`)** | `~11.7–12.0 fps` | `19.74 fps` (`12.50 Hz`) | **`21.05 fps` (`12.50 Hz`)** | **1.80×** FPS (+4-ch DMA + 40-band sky) |
| **Active scroll return (`left1`, `cam_x: 175→0`)** | `~11.7 fps` | `22.31 fps` (`12.81 Hz`) | **`21.49 fps` (`12.81 Hz`)** | **1.84×** FPS (+4-ch DMA + 40-band sky) |
| **Standing left edge (`idle2`, `cam_x=0`)** | `12.39 fps` | `25.25 fps` (`12.38 Hz`) | **`25.25 fps` (`12.87 Hz`)** | **2.04×** FPS |
| **Playfield viewport** | `288 × 160` (`16 px` sidebars) | `320 × 160` widescreen | **`320 × 160` widescreen** | Full width (`$ff8265` + `$ff820f`) |
| **Sky / Title / Splash / Stars** | Flat ST sky, ST splash, no stars | Flat ST sky, no stars | **RLE 40-band copper sky + 80-band title bars + `FI0` Coyote + 40 stars** | Full Amiga visual set |
| **Audio** | Timer A YM2149 chiptune | Timer A YM2149 chiptune | **4-ch stereo Amiga Paula STE DMA** (`FA0`/`FAT` 12.5 kHz, gameplay 6.25 kHz) | Silent YM2149 on STE; YM fallback on STfm |
| **Logic rate** | `1:1` (`11.7–12.4 Hz`) | Decoupled `12.50 Hz` | **Decoupled `12.50 Hz` fixed-timestep** | Deterministic 2-phase interp (`p = 2, 4`) |
| **Timer C (`$005af2`)** | `~1.00 / VBL` | `1.08` idle / `1.90` scroll | **`1.00` idle / `1.00` scroll** | 68GS `Forbid()`/`Permit()` |

*(Standalone `perf_ste.py` run right before autopilot measured `right2=20.39 fps`, `left1=21.49 fps`, `idle2=25.25 fps`, `world2=24.75 fps`, `world_rate rel_diff=1.37%`, `video_ste: 6,775 writes, 0 midline, 0 late`. Demo MP4 `work/fire_and_ice_ste_demo.mp4` averages: `w1_day=19.28 fps`, `w1_night=18.23 fps`, `w2=23.69 fps`, peak `-3.7 dB`, `0` multi-band tears.)*

---

## 2. Phase 2 Architecture & Key Optimizations (`patches/fi_ste.s`)

- **Dual-Rate Smart STE DMA (`ste_dma_set_rate`):**
  - **Title (`FA0`) & World Map (`FAT`):** `12,517 Hz` stereo (`DMA_MODE=$01`, `250` stereo samples/slot, `2,000 B` ring).
  - **Gameplay (`FA1..FA7`):** `6,258 Hz` stereo (`DMA_MODE=$00`, `125` stereo samples/slot, `1,000 B` ring, exact 2× step) — halves audio mixing CPU during gameplay while preserving authentic Amiga L-R-R-L stereo and per-tick vibrato.
  - **LMC1992 Microwire init + silent YM2149** (`ta_ctrl=0`, `0` PSG volume writes measured during gameplay); `build/game/FILES/FI4[163] |= 0x02` defaults `Music: ON`.
- **4-Channel `512 B` Wave Cache (`WAVE_CACHE_BASE = $0ca800..$0cafff`):**
  - Pre-scales `4..448 B` steady loops (and `4..128 B` morphing chip-synth waves) with `64 B` wrapped tails, keyed by `(src_ptr, len, vol_lvl)` in `VCH_TABLE` (`$0a2f3c..$0a2ffb`); eliminates slow-path `.mca_s` calls.
- **1-Pass Stereo-Pair Mixer (`mix_side_stereo` + `mix_pair_lw`):**
  - Mixes both channels of each stereo side (L: Ch0+Ch3, R: Ch1+Ch2) in one 5×-unrolled loop using `add.w a2,d4; addx.w d7,d6` with zero `add.b` RMW instructions and a long non-wrapping cached-wave fast path (`mix_pair_lw`).
- **Permanent VBL Wrapper (`ste_vbl_wrap`):**
  - Chains `orig_vbl_vec` (`$5fe2`) *first* via fake 68000 exception frame, then runs `dma_vbl_service` at **IPL 4** so Timer B (**IPL 6**) always preempts cleanly.
- **Cycle-Exact Dual Splits + Non-HOG Double-Buffered RLE Copper Sky:**
  - `ste_tb_top` writes `$ff8205..$ff820f/$ff8265` first (`<= 508` cyc), then writes band 0 from `sky_tbl_ptr` to `$ffff8244.w` (`cyc 500..530 < 568`, eliminating the line-16 top-left yellow dash) and keeps **non-HOG (`blt_mode=#$80`)** across the entire playfield (`HBL 0..260`, bottom-border HOG `HBL 261..312`). Removing playfield HOG completely eliminated the `2,373` horizontal sky tears/flicker caused by HOG stalling Timer B across visible scanlines.
  - **Double-buffered RLE 4px copper sky (`STE_SKY_TBL` @ `$0a2c00` + `$0a2ca0`):** Runs `9` splits/VBL on W1 Night and `29` on W1 Day (vs `39` fixed), swapping `sky_tbl_ptr` atomically so `ste_tb_sky_grad` never reads a partially rewritten table (`0 midline / 0 late`). `ste_play_exit` resets `prev_title_fade = -1` and rebuilds `$0a2ca0` before re-arming Title copper bars.
  - **Pipelined non-HOG Blitter/CPU overlap + deterministic `p=2`/`p=4` scroll cadence:** `ste_blit_sprite`, `ste_restore_sprites`, and `blt_redraw_dirty_anim` overlap CPU setup with active non-HOG blits (explicit `blt_wait_idle` fences at `blt_tile_setup`, `ste_stars_draw`, and after `jsr $021b10.l`); `p=2` (`asr.w #1`) / `p=4` (skipping `apply_interp_ents` & `restore_curr_ents`) eliminates 3:1 scroll stutter (`dx=4,4,4,4`).
  - **Graftgold splash palette blanking (`fi_ste_init` `.done:`):** Blanks `$ffff8240..$ffff825e` so `FIRA1` unpacking over `$078000` (`GL.FIC`, identical in `originals/FIREICE`) cuts cleanly to black instead of flashing garbage at `~1s`. Also restores `G_TB_ORIG_TOP` in `fi_snd_init_mod_hook` `.im_load_te` so Title copper bars clear cleanly on `LOADING... PLEASE WAIT`.
  - **`blt_go_chunked` TOCTOU fix (`.ck_nh_once`):** Executes non-HOG (`$80`) in one shot writing literal `#$80` directly to `BLT_CTRL.w`.
  - Fast `move.b #$fe,$fffffa0f.w` Software EOI across all hot Timer B handlers.
- **All 4 Amiga Visual Upgrades:**
  - **Title (`TI01`):** 80-band (`TITLE_STEP=2`) copper bars on `$ffff8240.w` (`STE_TITLE_TBL` @ `$0a2ca0`, shared as inactive gameplay sky double-buffer while `fi_play_active == 1`).
  - **Gameplay Sky (`offs[4]`/`offs[5]`):** RLE 40-band (`SKY_STEP=4`) 12-bit STE copper sky + ocean gradients with 8:1 vertical parallax, sunset blend, and night dimming (`STE_SKY_TBL` @ `$0a2c00` / `$0a2ca0`).
  - **Twinkling Night-Sky Stars (`idx 11`, `$0273fa`):** 40-star table precomputed into `STAR_PRE_TBL` (`$0c8600`, unused upper half of `DIRTY_STACK0`, invalidated via `star_tbl_inited` in `ste_play_enter`), retargeted to `BUF0/1` with per-buffer save/restore (`STAR_SAVE0/1` @ `$0a2d40..$0a2f1f`) for zero scroll trails.
  - **Cool Coyote Splash (`FILES/FI0`):** Amiga `/I/COYOTE.NAM` art + 12-bit palette (`(am12 >> 1) & 0x777`, `pal[0]=$000`).

---

## 3. Raster Timing (`--trace video_ste`, `perf-ste-825c6693a404`)

Captured continuously across `right1`, `right2`, `left1`, and `idle2` (excluding stock `$0086d6` base latch writes):
- Total STE register writes: **`6,755`**
- Mid-line writes (`offset != 0`): **`0`**
- Late writes (`line_cyc_w > 508`): **`0`**
- `nHBL` distribution: **`{"78": 3373, "79": 2, "238": 3380}`** *(standalone `perf_ste.py`: `6,775` writes, `0` midline, `0` late, `{"78": 3390, "238": 3385}`)*
- Demo MP4 sky check (`1,577` non-fade frames across `w1_day`, `w1_night`, `w2`): **`0` multi-band tears (`>24` RGB)** and **`0` tears on `w1_night` even at `>16` RGB**; occasional 1-STE-step (`17–20/255`) edges on `y % 4 == 1` in `w1_day`/`w2` are the physical minimum latency of non-HOG Blitter bus sharing (`64` bus accesses = `256` cyc > `192`-cyc HBlank).

---

## 4. World-Rate Parity (8 MHz vs 16 MHz STE, `perf-ste-825c6693a404`)

Measured after exiting the left-edge deadzone (`cam_x >= 12`) holding `Right` (+2 ice shots) for `66` VBLs (`1.32 s`):

| Clock | VBLs | `dlogic` (`logic_hz`) | `drender` (`render_fps`) | `cam_x` | `dx/sec` |
|---|---:|---:|---:|---|---:|
| **8 MHz STE** | `66` | `17` (`12.88 Hz`) | `28` (`21.21 fps`) | `25 → 166` | **`106.82 px/s`** |
| **16 MHz STE** | `66` | `17` (`12.88 Hz`) | `33` (`25.00 fps`) | `23 → 171` | **`112.12 px/s`** |

- Relative speed delta: **`4.96%`** (standalone `perf_ste.py`: `1.37%`, well within `15%` tolerance; physics remains locked to `12.50 Hz`).

---

## 5. Audio Verification (`audio-ste-c51de629ede0`, 1 MB 8 MHz STE)

| Stage | Bank / Mode | `ta_ctrl` | `dma_ticks` | PCM RMS (L / R) | Extra Check |
|---|---|---:|---:|---|---|
| **Title (`TI01`)** | `FA0` / `$01` (12.5 kHz) | `0` | `689 → 809` (`+120`) | **`28.95`** (`38.01 / 15.21`) | `title_tbl_nz = 60` |
| **World Map (`TE01`)** | `FAT` (`w=8, song=2`) / `$01` | `0` | `1203` | **`16.16`** (`21.44 / 7.89`) | `nonzero = 2000` |
| **World 1 (`SN01`)** | `FA1` / `$00` (6.25 kHz) | `0` | `2274 → 2410` | **`11.94`** (`5.95 / 15.81`) | `sfx_cnt: 10→25`, **`0` PSG writes** |
| **World 2 (`CA01`)** | `FA2` / `$00` (6.25 kHz) | `0` | `1739` | **`6.26`** (`4.56 / 7.59`) | `peak = 14, nonzero = 966` |

*(Demo MP4 `work/fire_and_ice_ste_demo.mp4` encoded with `+4 dB` gain: overall `mean=-22.4 dB`, `max=-3.7 dB`; 11s Title `FA0` music `mean=-16.8 dB, max=-3.9 dB`.)*

---

## 6. Compatibility Matrix (`perf-ste-825c6693a404`)

| Target | Result | Probe (`ste`/`play`) | FPS / Logic | Scroll / Visuals |
|---|---|---|---|---|
| **1 MB 8 MHz STE** (`TOS 1.62`, sound ON) | PASS | `1 / 1` (`cap=1`) | `25.00 fps` steady; `21.05–21.49 fps` burst | `320×160` widescreen, RLE 40-band copper sky, 4-ch DMA |
| **4 MB 8 MHz STE** (`TOS 1.62`, sound ON) | PASS | `1 / 1` | `25.21 fps` (`12.40 Hz`) | `320×160` widescreen, 4-ch DMA, spotless |
| **1 MB STfm** (`TOS 1.04`, sound ON) | PASS | `0 / 0` | Stock YM2149 fallback | `cam_x: 0 → 116`, stock `288×160` viewport |
| **World 2 on 1 MB STE** (trainer `'2'`, `'l'`) | PASS | `1 / 1` | `22.28 fps` (`12.38 Hz`) *(standalone `24.75`, MP4 avg `23.69`)* | `cam_x: 0 → 56` (`158` standalone), `'FIST'` intact, crisp W2 copper sky |

---

## 7. Phase 2 1 MB STE Memory Map (`$0a0000..$0d4bff`)

`FIRA1.FIC` packs from `102,670 → 109,644 B` (`unp 0x34af4`, `stage_end = $09d181 < $0a0000`). Resident `fi_ste.bin` is **`10,996 B` staged** (`<= 11,008 B`, `12 B` spare) and **`11,230 B` runtime** (`<= 11,264 B`, `34 B` spare below `$0a2c00`).

| Range | Size | Purpose |
|---|---:|---|
| `$043400..$06b746` | `116.1 KB` used (`150 KB` cap) | `FA0` Title Amiga bank (above `FI5` `$039554..$043026`) |
| `$0a0000..$0a2af3` | `10,996 B` staged | `fi_ste.bin` code + jump table (`'FIST'` @ `+0`) |
| `$0a2af4..$0a2bdd` | `234 B` zero BSS | `vars_start..vars_end` runtime scalars (stripped in `fipatch.py`, zeroed in `fi_ste_init`) |
| `$0a2c00..$0a2c9f` | `160 B` | `STE_SKY_TBL` buffer A (RLE 40-band gameplay copper sky) |
| `$0a2ca0..$0a2d3f` | `160 B` | `STE_TITLE_TBL` (80-band title bars) / `STE_SKY_TBL` buffer B during gameplay |
| `$0a2d40..$0a2f1f` | `480 B` | `STAR_SAVE0/1` (`2 × 40 × 6 B` per-buffer star save/restore) |
| `$0a2f20..$0a2f3b` | `28 B` | `HAGA_PB` (HAGA sidecar loader parameter block) |
| `$0a2f3c..$0a2ffb` | `192 B` | `VCH_TABLE` (`4 × 48 B` Virtual Paula channel structs) |
| `$0a3000..$0a3fff` | `4.0 KB` | `VOL_TBL` (`16 × 256 B` signed volume table) |
| `$0a4000..$0b1bff` | `55.0 KB` | `BUF0` (`176 B/row × 320 rows = $dc00`) |
| `$0b2000..$0bfbff` | `55.0 KB` | `BUF1` (`176 B/row × 320 rows = $dc00`) |
| `$0c0000..$0c7fff` | `32.0 KB` | `SAVE_BUF0/1` (`2 × 16 KB` Blitter LIFO dirty-rect pools) |
| `$0c8000..$0c9fff` | `8.0 KB` | `DIRTY_STACK0/1` (`2 × 4 KB`, `128 × 12 B` entries; `STAR_PRE_TBL` @ `$0c8600`, `160 B` unused upper half of stack 0) |
| `$0ca000..$0ca7ff` | `2.0 KB` | `ENT_PREV` (`1 KB`) + `ENT_CURR` (`1 KB`) |
| `$0ca800..$0cafff` | `2.0 KB` | `WAVE_CACHE_BASE` (`4 × 512 B` pre-scaled + 64 B tail cache) |
| `$0cb000..$0cb7ff` | `2.0 KB` | `SPR_MASK_TMP` (`idx 6` fg-occluded sprite scratch) |
| `$0cb800..$0cb8ff` | `256 B` | `ANIM_LIST_BASE` (`64 × 4 B` Frame-B animated/dirty tile replay list) |
| `$0cb900..$0cc0ff` | `2.0 KB` | `DMA_RING` (`2,000 B` @ 12.5 kHz / `1,000 B` @ 6.25 kHz) |
| `$0cc100..$0cccff` | `3.0 KB` (`2,882 B` used) | `FIAU` relocated Amiga Jason Page Paula player |
| `$0ccd00..$0d4bff` | `31.75 KB` (`30,784 B` max) | Active `FA1..FA7` / `FAT` world Amiga bank (`FA4` largest) |

---

## 8. Completed & Open Follow-Up Items Before Promotion / Release

**Completed in Phase 2:**
- Amiga 4-channel stereo STE DMA audio (`FIAU`, `FA0..FA7`, `FAT`) with YM2149 silence on STE and stock fallback on STfm.
- Title screen (`TI01`) 80-band Amiga copper bars.
- Gameplay 40-band 12-bit Amiga copper sky & ocean gradients (verified W1 + W2, zero mid-line notches).
- Twinkling night-sky stars (`idx 11`) retargeted to `BUF0/1` with per-buffer save/restore.
- Amiga `COYOTE.NAM` splash screen converted to `FILES/FI0`.

**Remaining before promotion / release (`acceptance`):**
1. **Multi-world & machine sweep:** Play-test Worlds 3–7 across `$0a0000..$0d4bff` plus Mega STE (16 MHz TOS 2.06), TT, and Falcon fallback.
2. **Release packaging prerequisites (`AGENTS.md` & `.omp/skills/st-prerelease-check/SKILL.md`):**
   - Discreet `enhanced by dad_prg vX.Y` title-screen credit.
   - Standard `tools/run*.sh` Hatari launcher suite.
   - Standalone auto-booting `.vhd` (`tools/make_game_vhds.py`).
   - Paired `.st` + uncompressed `.msa` floppy release with `WRITING_DISKS.TXT` (`tools/check_floppy.py`).
   - Pre-release hardware checklist (4 MB STE TOS 1.62 ACSI VHD cold boot, GEM Desktop launch, low/junk RAM safety, cache coherency, real-hardware Blitter/IKBD check).
