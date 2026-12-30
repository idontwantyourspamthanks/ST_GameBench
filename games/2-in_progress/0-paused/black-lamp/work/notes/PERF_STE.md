# Black Lamp — STE / Mega STE / Falcon Enhancement Report (`v2.0`)

Verified via `./gb autopilot black-lamp` (**5/5** automated checks passing):
- `sources-aa3bb85a98d7` — **pass**
- `build-849809a76f4b` — **pass** (`BLSTE.BIN` `12,220 / 12,288 B`, `BLAUD.BIN` `43,220 / 43,264 B`, `BLC64.BIN` `11,636 / 11,776 B`, `RUNME.TOS` `30,344 B` w/ `354 B` loader+VIDEL stub, exact `C3` round-trip to `404,480 B`)
- `baseline-play-65e52e5715f8` — **pass** (`hdr_version=2`, `BLC6` @ `$0e5400`, STE probe `ste=1 blt=1 hsc=1 dma=1 cpu020=0`, `[M]` toggle `[0,1,0]`, `[V]` toggle `[2,1,2]`, `[P]` Pause Castle Minimap + resume `drf=11`, outdoor scroll `$02`: `1200 -> 1188`, `world_ticks_delta=47`, `render_frames_delta=130`)
- `perf-ste-e3307170381d` — **pass**
- `audio-ste-3c3bc5496964` — **pass**

> Note: Passing automated checks does **not** authorize promotion or release. Manual multi-room review, standalone `.vhd` packaging/cold-boot verification, and real-hardware testing (STE, Mega STE, Falcon 030, JagPad) remain open under `acceptance` in `gamebench.json`.

---

## 1. Stock vs. `v2.0` Performance Across Machines

Measured in headless Hatari with **4-channel stereo DMA audio active** (sound ON; `50 Hz` PAL unless noted):

| Machine / Scenario | Stock | **`v2.0` Result** | Key Metrics |
|---|---:|---:|---|
| 1 MB 8 MHz STE — indoor active (`$63`) | `8.96 fps` | **`24.83 fps`** (`75/151`) | `world_hz=8.94`, `dhits=642 / dmisses=74` |
| 1 MB 8 MHz STE — outdoor scroll (`$02`) | `11.01 fps` | **`25.17 fps`** (`76/151`) | `cam_x 0 -> 40`, `dhits=257 / dmisses=10` |
| 1 MB 8 MHz STE — outdoor steady (`$02`) | — | **`25.25 fps`** (`51/101`) | `cam_x 40 -> 108`, `dhits=128 / dmisses=0`, `world_hz=8.91` |
| 1 MB 16 MHz STE — auto 50 fps (`$0f`) | ~2× speed | **`50.00 fps`** (`101/101`) | `render_cap=1`, `world_hz=8.91` (**`0.0%` parity drift**) |
| 4 MB 8 MHz STE — indoor (`$20`) | `8.96 fps` | **`24.79 fps`** (`60/121`) | `world_hz=9.09`, `dhits=471 / dmisses=94` |
| **4 MB 16 MHz Mega STE** (`TOS 2.06`, `60 Hz`, `$51`) | — | **`58.81 fps`** (`148/151`) | `hdr_flags=2`, `ste=1`, `rcap=1`, `dma=1`, `dhits=811 / dmisses=44` |
| **14 MB Falcon 030** (`TOS 4.02`, `16 MHz 030`, `$27`) | — | **`50.00 fps`** (`151/151`) | `hdr_flags=3`, `ste=0`, `cpu020=1`, `rcap=1`, `xbar_8930=$0001` |
| 1 MB STfm fallback (`TOS 1.04`, `$7e`) | `~9 fps` | **`18.81 fps`** (`38/101`) | `ste_present=0`, `dma_active=0`, `world_hz=9.41`, `363` YM hits / 30 VBL |

**Room-Load Hitch (`bl_tile_blit` @ `$00b43a`, non-HOG `$80` Blitter 9-blit pass):**
- Stock `$b43a`: `34.15` VBLs (`5.47M` cycles ≈ `0.68 s`) on single-screen indoor `$3d` transition (`VBL_BUDGET.md`).
- `v2.0` `bl_tile_blit`: **`16` VBLs (`0.32 s`)** measured on outdoor `$4a -> $06` (`688 px` wide, `>2×` faster) and **`43` VBLs** on triple-wide outdoor `$20 -> $02` (`1,488 px` wide, `3×` width).

---

## 2. Raster Timing Audit (`--trace video_ste`, `nHBL >= 40`)

With the 6-band outdoor sky copper gradient (`ste_tb_sky` on `$ffff8244.w`) and MFP Timer B `IPRA` (`$fffffa0b`) DE-falling-edge lock + preloaded Shifter registers:

| Target | Logged Writes | Midline (`offset != 0`) | Late (`line_cyc_w > 508`) | `nHBL` Histogram |
|---|---:|---:|---:|---|
| 1 MB 8 MHz STE outdoor (`50 Hz`) | `1,600` | **`0`** | **`0`** | `{78: 780, 79: 20, 238: 710, 239: 90}` |
| 4 MB 16 MHz Mega STE (`60 Hz`) | `1,605` | **`0`** | **`0`** | `{49: 805, 209: 800}` |

*(16 MHz STE `50 Hz` smoke run also verified `3,470` writes, `0` midline, `0` late, `{78: 1735, 238: 1735}`.)*

---

## 3. Dual 4-Channel Stereo STE DMA Audio (`audio-ste-3c3bc5496964`)

| Mode / Soundtrack | Rate / Ring | `hw_8901` / `hw_8921` | `music_mode` | RMS L / R | Peak L / R | Stereo Diff | SFX | YM2149 Writes |
|---|---|---|---:|---:|---:|---:|---:|---:|
| Title — **Fred Gray** | `12,517 Hz` (`4×500 B`) | `$03` / `$01` | `0` | `20.26` / `19.65` | `43` / `46` | `963 / 1000` | — | — |
| Title — **Tim Follin (C64)** | `12,517 Hz` (`4×500 B`) | `$03` / `$01` | `1` | `15.89` / `8.46` | `39` / `27` | `995 / 1000` | — | — |
| Gameplay — **Fred Gray** | `6,258.5 Hz` (`4×250 B`) | `$03` / `$00` | `0` | `18.87` / `25.35` | `56` / `62` | `490 / 500` | `10` | **`0` / 50 VBL** |
| Gameplay — **Tim Follin (C64)** | `6,258.5 Hz` (`4×250 B`) | `$03` / `$00` | `1` | `12.02` / `10.68` | `44` / `42` | `489 / 500` | `13` | **`0` / 50 VBL** |
| STfm Fallback | Stock YM2149 | N/A | — | — | — | — | — | **`363` / 30 VBL** |

- Tim Follin C64 source: `alt/c64/black lamp.d64` (Title `sec=25`, active 3-voice In-Game `sec=5`; `850` frames / `17.0 s` each, `vd=2`, `11,636 / 11,776 B`).
- `BLC64.BIN` stores a single 4 KB band-limited 25% SID pulse wave bank; triangle voices reuse `BLAUD.BIN`'s smooth wave 1 (`aud_waves + $1000`).

---

## 4. `v2.0` 1 MB STE Memory Map (all inside `$0bc550..$0e86df`)

| Address Range | Size | Purpose |
|---|---:|---|
| `$0bc600..$0bc965` | `870 B` | Fixed runtime BSS (zeroed in `bl_ste_init`; `room_load_vbls=$0bc8bc`) |
| `$0bcc00..$0bcfff` | `1,024 B` | `TILE_MASK` Blitter room tile-stamp scratch |
| `$0bd000..$0bffff` | `12,288 B` cap (`12,220 B` used) | `FILES/BLSTE.BIN` code + RODATA (`BLST` v2 header, `hdr_flags` machine ID) |
| `$0c0000..$0c7aff` | `31,488 B` | `PF0` corkscrew `320×160` playfield (`192 B/row × 160 + 768 B` tail) |
| `$0c7c00..$0cf6ff` | `31,488 B` | `PF1` corkscrew `320×160` playfield (`192 B/row × 160 + 768 B` tail) |
| `$0cf800..$0da0ff` | `43,264 B` cap (`43,220 B` used) | `FILES/BLAUD.BIN` pre-scaled Fred Gray waves, noise, LUT, SFX |
| `$0da100..$0da8ff` | `2,048 B` | Stereo DMA ring (`1,000 B` gameplay / `2,000 B` title) |
| `$0da900..$0db0ff` | `2,048 B` | Sprite cache hash table (`128 × 16 B`, open-addressing) |
| `$0db100..$0e53ff` | `41,728 B` (`40.75 KB`) | Sprite precomputed mask/flip arena |
| `$0e5400..$0e81ff` | `11,776 B` cap (`11,636 B` used) | `FILES/BLC64.BIN` Tim Follin C64 soundtrack + 4 KB SID pulse wave |
| `$0e8200..$0e83ff` | `512 B` | `dirty_list[0]` (`64 × 8 B`) |
| `$0e8400..$0e85ff` | `512 B` | `dirty_list[1]` (`64 × 8 B`) |

---

## 5. Key `v2.0` Debugging Wins
1. **Vertical-stripe tile corruption in `bl_tile_blit`**: `bsr .tb_do3_same` clobbered `d0` before `BLT_EM1/EM2/EM3` writes; replaced the clear pass with pure-copy `OP=3` for plane 0 + non-HOG `$80`, eliminating both corruption and Timer B contention.
2. **Falcon 030 & Mega STE `_MCH` detection**: `BLAL.FIC` loads at `$000400..$062fff`, wiping `$5a0.w` before `bl_ste_init`. Saved `_MCH` into `hdr_flags` (`$0bd006`) inside `RUNME.TOS` and moved `probe_fast_cpu` into `bl_play_start` (after `$70.w` is installed).
3. **16 MHz Mega STE 64-px right-edge clip**: Polling `$ff8209` at 16 MHz with 16 KB cache exited mid-active-display (`line_cyc_w=190..236`), causing `SHF_LINEWID=$10` to trigger on line 15. Switched both splits to exact MFP Timer B `IPRA` (`$fffffa0b`) DE-falling-edge lock with preloaded Shifter registers -> `0` midline / `0` late writes across 8 MHz STE, 16 MHz STE, and 16 MHz Mega STE (60 Hz).
4. **Silent Tim Follin in-game track**: `sec=1` in the C64 driver was an 85% silent intro; switched to `sec=5` (`99.7%` active 3-voice prog-rock), verified stereo PCM (`rms=12.02/10.68`).
5. **Heavy-sprite indoor cache thrashing**: Reused `BLAUD.BIN` wave 1 for Tim Follin triangle voices to reclaim 4 KB and expanded `CACHE_ARENA` from `30 KB` -> `40.75 KB` (`24.83 fps` indoors, `25.17 fps` outdoors, `24.79 fps` 4 MB STE).
