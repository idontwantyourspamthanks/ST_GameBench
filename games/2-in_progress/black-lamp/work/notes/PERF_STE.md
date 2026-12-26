# Black Lamp — 1 MB 8 MHz STE Enhancement Report (`v1.0`)

Verified via `./gb autopilot black-lamp` (all **5/5** automated checks green):
- `sources-5702817c8ef1` — **pass**
- `build-b48b8b4494c5` — **pass** (`BLSTE.BIN` `9,168 B` w/ BSS / `8,452 B` disk, `BLAUD.BIN` `43,220 B`, exact `C3` round-trip)
- `baseline-play-3630f7ab81d5` — **pass** (STE probe `ste=1 blt=1 hsc=1 dma=1 cpu020=0`, `enhanced by dad_prg v1.0` title credit, live indoor move `$00f7 -> $00f9`, outdoor scroll `$06`: `sc0=400 -> sc1=364`, `world_ticks_delta=47`, `render_frames_delta=131`)
- `perf-ste-9a2c9c3041d1` — **pass** (with full 4-ch stereo STE DMA audio running!)
- `audio-ste-a0f4aef0bb8e` — **pass**

> Note: Automated checks do not constitute release approval. Hardware testing, standalone `.vhd` packaging, and multi-room acceptance remain open in `gamebench.json`.

---

## 1. Stock vs. `v1.0` Performance (with 4-ch Stereo DMA Audio Active)

Measured in headless Hatari (`TOS 1.62` PAL 50 Hz = `160,256` cyc/VBL, sound ON). Stock baseline numbers come from [`VBL_BUDGET.md`](VBL_BUDGET.md).

| Scenario | Stock (`1 MB 8 MHz STE`) | **`v1.0` (`1 MB 8 MHz STE` + DMA)** | Speedup / Notes |
|---|---:|---:|---|
| Indoor active combat | `8.96 fps` (`5.58` VBL/fr, `$1a`) | **`24.83 fps`** (`75` fr / `151` VBL, `$1d`) | **`2.77×`**, `world_hz = 9.27`, cache `550` hits / `48` misses |
| Outdoor active scrolling | `11.01 fps` (`4.54` VBL/fr, `$05`) | **`24.83 fps`** (`75` fr / `151` VBL, `$05`) | **`2.26×`**, `world_hz = 8.94`, cache `296` hits / `33` misses |
| Outdoor unaligned peak | `537,268` main cyc/fr (`3.353` VBL) | **Zero software scroll shift** | Corkscrew HScroll (`$ff8265` + `$ff820f`) |
| 8 MHz STE steady scroll (`101` VBL) | Coupled to FPS | **`8.91 Hz` world / `24.75 fps`** (`$05`) | `dhits=101, dmisses=1`, `dcam=48` |
| 16 MHz STE steady scroll (`101` VBL) | Runs ~2× faster | **`8.91 Hz` world / `25.25 fps`** (`$0f`) | **`0.0%` world-rate drift** (target `< 10%`) |
| 4 MB 8 MHz STE (`121` VBL) | `8.96 fps` | **`24.79 fps`** (`60` fr / `121` VBL, `$1d`) | `world_hz = 9.09`, `dhits=348, dmisses=17` |
| 1 MB STfm fallback (`TOS 1.04`, `101` VBL) | `~9 fps` | **`21.78 fps` render / `8.91 Hz` world** (`$27`) | `ste_present=0`, `dma_active=0`, `341` YM `$a874` hits / 30 VBL |

Playfield dimensions upgraded from **`288×160`** (boxed with dark red side borders) to full **`320×160` widescreen** indoors (seamless tiled Gothic stone cols `0` and `19`) and outdoors (corkscrew hardware HScroll).

---

## 2. Timer B Split Timing (`--trace video_ste`)

Captured across `151` VBLs of active outdoor scrolling in `perf-ste-9a2c9c3041d1` with 4-channel stereo STE DMA audio running at IPL 4 preemption:

| Metric | Value | Threshold |
|---|---:|---:|
| Logged split writes (`$ff8205/$07/$09/$0f/$65`) | `1,590` | `> 100` |
| Midline writes (`offset != 0`) | **`0`** | `0` |
| Late writes (`line_cyc_w > 508`) | **`0`** | `0` |
| Scanline histogram (`nHBL`) | `{78: 742, 79: 53, 238: 795}` | Locked to `st_y=15` / `st_y=175` boundaries |

Key raster-safety mechanisms in [`patches/bl_ste.s`](../../patches/bl_ste.s):
- 1-line-early Timer B splits (`TBDR=15`, `TBDR=159`) with double-`bclr #7, BLT_CTRL.w` non-HOG Blitter pause/resume, `movep.w` HBlank counter lock, and `VAH/VAM` written before `VAL`.
- Flip-queue commit (`bl_main_loop`) and SFX arming (`bl_sfx_trig`) use **`sr = #$2500`** (IPL 5) so VBL (IPL 4) stays masked without ever blocking Timer B (IPL 6).
- `dma_vbl_service` runs in `bl_vbl_tail` at **`sr = #$2400`** (IPL 4) so Timer B preempts cleanly.

---

## 3. 4-Channel Stereo STE DMA Audio (`audio-ste-a0f4aef0bb8e`)

Pre-scaled wavetables (`3 × 16 × 256 B`, max `|s| <= 36` -> 3-voice sum `L/R <= 90`) and pre-scaled PCM SFX (`|s3| <= 37` -> mathematically clip-free `90 + 37 = 127`) in `FILES/BLAUD.BIN`.

| Mode | Rate / Ring | `hw_8901` / `hw_8921` | `dma_ticks_delta` | RMS L / R | Peak L / R | Stereo Diff Samples | YM2149 Writes |
|---|---|---|---:|---:|---:|---:|---:|
| STE Title | `12,517 Hz` (`4 × 500 B`) | `$03` / `$01` | `119` | `20.49` / `17.67` | `65` / `56` | `956 / 1000` | — |
| STE Gameplay | `6,258.5 Hz` (`4 × 250 B`) | `$03` / `$00` | `200` | `27.50` / `28.84` | `79` / `76` | `487 / 500` | **`0` / 50 VBL** |
| STfm Fallback | Stock YM2149 | N/A | `0` | — | — | — | **`341` / 30 VBL** |

- Live gameplay SFX triggers recorded: **`16`** (`sfx_triggers_delta`, mapped to observed `$1a22` IDs; footsteps `$03/$04`, dagger `$05`).
- Channel panning: Ch 0 Harpsichord/Lute (L-weighted), Ch 1 Woodwind/Strings (R-weighted), Ch 2 Bass Lute/Organ (center), Ch 3 Sampled PCM SFX (center).
- Simultaneous in-game music + SFX enabled automatically on STE (`$7503=$7f`, `$7505=$7f`, `$b166=$0e` when not muted via `K`).
- YM2149 silenced once at init with reg `7 = $ff` (preserving Port A/B direction bits 6–7 for floppy drive safety).

---

## 4. Final 1 MB STE Memory Map & Build Footprint

All resident allocations sit strictly inside the untouched zero-RAM gap `$0bc550..$0e86df` verified in [`VBL_BUDGET.md`](VBL_BUDGET.md):

| Address Range | Size | Purpose |
|---|---:|---|
| `$0bd000..$0bffff` | `12,288 B` cap (`9,168 B` used w/ BSS) | `FILES/BLSTE.BIN` resident code + BSS (`8,452 B` on disk) |
| `$0c0000..$0c7aff` | `31,488 B` | `PF0` corkscrew `320×160` playfield (`192 B/row × 160 + 768 B` tail) |
| `$0c7c00..$0cf6ff` | `31,488 B` | `PF1` corkscrew `320×160` playfield (`192 B/row × 160 + 768 B` tail) |
| `$0cf800..$0da7ff` | `45,056 B` cap (`43,220 B` used) | `FILES/BLAUD.BIN` pre-scaled medieval waves, noise, LUT, SFX |
| `$0da800..$0dafff` | `2,048 B` | Stereo DMA ring (`1,000 B` gameplay / `2,000 B` title) |
| `$0db000..$0dbfff` | `4,096 B` | Sprite cache hash table (`256 × 16 B`, 32-step linear probing) |
| `$0dc000..$0e7dff` | `48,640 B` (`47.5 KB`) | Sprite precomputed mask + flip arena (padded w/ guard words) |
| `$0e7e00..$0e81ff` | `1,024 B` | `dirty_list[0]` (`128 × 8 B`) |
| `$0e8200..$0e85ff` | `1,024 B` | `dirty_list[1]` (`128 × 8 B`) |

**Build artifact sizes (`build-b48b8b4494c5`):**
- `RUNME.TOS`: `4,946 B` (PP-packed orig) → `30,344 B` (unpacked, `134 B` GEMDOS loader stub at `text+$7200`, dynamic `BLAL.FIC` sizes updated)
- `FILES/BLAL.FIC`: `241,387 B` (orig C3) → `237,628 B` (patched C3, exact round-trip to `404,480 B`)
- `FILES/BLSTE.BIN`: `8,452 B` on disk (`9,168 B` w/ BSS)
- `FILES/BLAUD.BIN`: `43,220 B` on disk

---

## 5. Key Debugging Wins Recorded During Development
1. **Outdoor scroll-left corruption**: `out_restore_dirty_list` clobbered `d0` (returning `dst_yinc=184` instead of the signed scroll delta), causing `.rf_loop` to fill columns `37..92` and corkscrew-wrap empty sky/grass over `PF0`/`PF1`. Fixed by saving/restoring `d0` across `out_restore_dirty_list`.
2. **Indoor sprite cache thrashing**: Direct-mapped `128`-slot `CACHE_TBL` caused `4` arena flushes / `415` misses inside a single room (`$20`). Expanding to `256`-slot open-addressing linear probing + `47.5 KB` arena cut misses by `3×–10×`.
3. **Timer B midline jitter (`6` writes / `1,600`)**: `move.w #$2700, sr` in `bl_main_loop` flip commit and `bl_sfx_trig` blocked IPL 6 Timer B. Lowering both to `#$2500` (IPL 5) eliminated all midline/late writes (`0 / 1,590`).
4. **Heavy-room DMA CPU load (`20.7 fps` in `$3d`)**: `dma_vbl_service` spent `42,128` cyc/VBL with 2-lookup wavetables + per-sample SFX lookup/clamp. Pre-baking 16-volume wavetables + clip-free pre-scaled SFX + inlining `BLT_WAIT` brought even room `$1d` to `24.83 fps` (`1 MB`) / `24.79 fps` (`4 MB`).
