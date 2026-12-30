# Flood 030 (TT030 / Falcon 030 Deluxe Edition)

Dedicated 68030 edition of **Flood** (Bullfrog, 1990) targeting Atari TT030 and Falcon 030 hardware. Leaves the finalized ST/STE release (`games/4-released/flood/`, `v1.2.3`) untouched and reads original assets from `games/4-released/flood/originals/FLOODGX/FILES/` and `games/4-released/flood/alt/amiga/` read-only.

## Features (`v0.7`)

- Native 68030 assembly (`vasmm68k_mot -Ftos -m68030`) with `_MCH` cookie detection and hardware probes (`is_tt`, `is_falcon`, `has_blitter`, `has_dma`, `has_dsp`). TT030 skips `$ffff8a3c` (Blitter), `$ffff8282` (Falcon VIDEL), `$ffff9200` (Falcon Jagpad), and `$ffffa200` (DSP) so boot generates **zero bus errors** even with `--debug-except bus,address,illegal`.
- **Falcon 030 Motorola DSP 56001 49,170 Hz 16-bit stereo audio engine** (`tools/build_dsp_mixer.py` → `AM_DSP.BIN`, 1,536 B / 512 DSP words loaded at `P:$0000` via TOS 4.02 XBIOS `#110` `Dsp_ExecBoot`):
  - 4-channel linearly interpolated stereo Virtual Paula mixer (`3:1` Amiga music crossfeed, centered SFX, `<<15` sample scaling so 4-ch sum never saturates) with a **4,096-word (`41.65 ms`) circular SSI TX ring** (`Y:$1000..Y:$1FFF`, up to 3 × 10 ms slots/VBL).
  - Live **1-pole underwater low-pass filter** (`lpf_alpha = $080000` submerged ↔ `$7FFFFF` dry) driven automatically by `underwater_audio`, plus matching fast 1-pole DMA underwater LPF on TT030 / non-DSP fallback.
  - Crossbar routed DSP XMIT → Matrix → DAC (`$ffff8930=$0090`, `$ffff8932=$2000`, `$ffff8935=$01`, 16-bit stereo); cleanly falls back to 25,033 Hz DMA when `--dsp none` or `AM_DSP.BIN` is absent.
- **Native Falcon 030 Jaguar Joypad Port A** (`$ffff9200`/`$ffff9202`, strictly gated on `is_falcon != 0`, never polled on TT030): D-pad + Fire A/B/C, Pause → `P`, `*` → Restart life (`R`), Option → `F8`, `9` → `F9`.
- **Persistent High Scores (`FLOOD030.HIS`, 88 B)**: `"FLHS"` magic + 60 B names + 20 B scores + 32-bit additive checksum; loaded on boot and saved on High-Score screen exit.
- `Mxalloc` memory discipline (`PRGFLAGS=0` keeps game TEXT/DATA/BSS in ST-RAM):
  - **ST-RAM strictly**: 25,033 Hz / 50,066 Hz DMA ring buffer, 256-byte-aligned 8-bitplane framebuffers (`v256_buf0`/`v256_buf1`), dedicated 4-plane Flood ST-Low buffers (`saved_st_fb`/`saved_st_bb`), linear fallback buffers (`lin_buf0`/`lin_buf1`), loading snapshot, and Falcon Blitter `bg_cache`.
  - **TT-RAM / FastRAM preferred** (auto-falls back to ST-RAM): `AM_MUS.BIN`, `AM_SFX.BIN`, `AM_GFX.BIN` (320 KB buffer), `bg_air_cache`/`cur_air_buf` morphological open-air masks, `tt_lin_buf` TT030 linear scratch buffer (`32,000 B`), full 65-level volume LUT, and TT `bg_cache`.
- Cookie-free 68030 I+D cache flush helper (`CACR` CI/CD bits, trap-guarded).
- **25,033 Hz / 50,066 Hz DMA fallback (`F9`)**: linearly interpolated stereo Virtual Paula DMA mixer (`8,192 B` ST-RAM ring, exact 68030 `divu.l` period stepping, live pitch rescale on rate toggle, full 65-level 0..64 Amiga volume precision).
- **Power-user hotkeys with crisp on-screen toasts**:
  - **`F7`** (TT030): toggle live between full **line-doubled `320×480`** (default) and crisp **CRT scanlines** (`SCANLINES ON` / `SCANLINES OFF`).
  - **`F8`**: switch atomically (no `TRAP #14`) between **256-color Deluxe** and **Classic ST-Low Fast** (`256 COLOR MODE` / `ST LOW FAST`, padded `38,400 B` buffers so Falcon VGA bottom lines stay black). Clears `bg_valid` on exit so baked Falcon gradients never leak into ST-Low.
  - **`F9`**: toggle live between **DSP 49,170 Hz 16-bit ↔ DMA 25,033 Hz 8-bit** on Falcon (`DSP 49 KHZ 16B` / `AUDIO 25 KHZ`), or **DMA 25,033 Hz ↔ 50,066 Hz** on TT030 / non-DSP (`AUDIO 25 KHZ` / `AUDIO 50 KHZ`).
- **Unified 256-color hardware engine** (`patches/gfx256.s` + `tools/pack_amiga_gfx.py` → `AM_GFX.BIN`, 269,376 B):
  - **TT030**: `TT Low 320×480×256` (`EsetShift $0700`, 200→400 line-doubled & centered, `$ffff8400` palette).
  - **Falcon 030**: `VIDEL 320×200×256` RGB PAL (`Vsetmode $0023`) and `320×240×256` VGA (`Vsetmode $0113`, `$ffff9800` palette).
  - **Restored Amiga art**: 8-frame 32-color `BIG_PIC.` Quiffy face intro using the **true Amiga palette (`RUN_PROG+$20de`, VA `$00b60e`)** (skippable), full 32-color `TITLE.SC` with seamless interactive gold menu box & `enhanced by dad_prg 030 v0.7` credit, **live `TEMPFILE` 16-color High-Score backdrop** aligned to **`ST pal 4`** (`FLO.FIC+$025a`, remapped indices `4..7 ↔ 8..11` so the backdrop is pure greyscale matching `HSF16.DAT`), and **`END_SCRE` road + 8-frame brass-hub steamroller squish ending** using the **true Amiga `END_SCREEN` palette (`RUN_PROG+$cf28`, VA `$016458`)** — automatically triggered on Level 42 completion (`FLO.FIC+$0642` / `$c24a = $fffd`).
  - **Enhanced 256-color gameplay**: **Falcon 030 hardware Blitter direct-to-VRAM pipeline** (with `Pass 2b` selecting Banks 10/11 on `y=96..191` and fast `dcache_flush_030`), **TT030 fast TT-RAM linear scratch + 3-long presenter**, **beam-race-free VBL publish**, **32-step smooth dark cavern depth gradient** (**true 18-bit `$ffff9880..$ffff9ac0` longs on Falcon VIDEL**; 12-bit Banks 2/3/10/11 on TT030), **precomputed morphological open-air masks** (`BLOCKA/B/C`, 24,576 B, thresholds `12/4/4` with `tid=$03` forced open air + secondary exit-arch border-component pass keeping solid rock mortar opaque), **orthogonal plane-4 translucent tinted water & waterfalls** (Bank 0↔1, 2↔3), **scroll-safe pale-cyan surface shimmer** (color 99, open-air `p5` only, shifted for `fine_x != 0`), **exact-pixel `W_BLOCKS` underwater-only rising bubbles** (Bank 6: `96..111`), **crash-free High-Score name entry** (`patch_hss_vbl_sync` preserves all registers including `a0`, pristine `TEMPFILE` copy in `v256_buf1`), and per-tileset `BLOCKA`/`BLOCKB`/`BLOCKC` 256-color palettes.
  - Note: `W_BLOCKS` in the Amiga ADF is verified as 42 × 128 B (same 2 frames × 42 tiles with duplicated planes for Amiga blitter).
- **2× interpolated linear engine** (with automatic ST-Low fallback if `AM_GFX.BIN` is absent) + all `v1.2.3` stability fixes (24-bit `frontbuf`, `bf_unpack` `bhi.b`, copy-protection bypass, IKBD `$14` event ISR + overrun/MIDI/GPIP4 drain + resync, TOS-safe YM Port A motor-off, staircase walk-anim fix).

## Build, Package & Run

```bash
# Build FLO_030.PRG + AM_MUS.BIN + AM_SFX.BIN + AM_GFX.BIN + AM_DSP.BIN into work/disk_overlay/
python3 tools/build_flood_030.py

# Build release zips into dist/ (Flood030_hd_v0.7.zip + Flood030_vhd_v0.7.zip)
./tools/package.sh

# Launch in Hatari
./tools/run.sh tt            # TT030, 4 MB ST-RAM + 16 MB TT-RAM, TOS 3.06, cache=ON
./tools/run.sh falcon        # Falcon 030, 14 MB ST-RAM, TOS 4.02, cache=ON
./tools/run_tt.sh
./tools/run_falcon.sh
./tools/run_orig.sh
./tools/run_vhd.sh tt        # Standalone ACSI VHD (TT030 4+16 MB TT-RAM, C:\AUTO\FLO_030.PRG)
./tools/run_vhd.sh tt_nottram
```

Note: Falcon 030 has no ACSI port — copy the `FLOOD030` folder from `dist/Flood030_hd_v0.7.zip` to IDE/SCSI/CF instead. Total game + restored Amiga assets (~955 KB) exceed a standard 720 KB DS/DD floppy, so Flood 030 ships as HD zip + ACSI VHD.

## Verification Results (Hatari v2.6.1)

No physical TT030 or Falcon 030 hardware is connected; results below are from Hatari emulation (checked against documented TT030/Falcon hardware behaviour):

### v0.7 — DSP 56001 49 kHz Stereo, 32-Step 18-bit Gradient, Falcon Jagpad, Persistent HSS, Shimmer & Toasts

| Target | Audio | Flags | Gameplay (`flips` / `logic` / `audio slots`) | Checks |
|---|---|---|---|---|
| **Falcon 030 14 MB, TOS 4.02, RGB 50 Hz (`--dsp emu`)** | DSP 56001 `49,170 Hz` 16-bit stereo (`4,096`-word ring) | `$5ee` | **`49.9/s`** / `24.8/s` / **`99.5/s`** | Incremental `±1`-col scroll cache (`.rb_inc_right`/`.rb_inc_left`), gold `LOADING LEVEL / PLEASE WAIT` box between levels, `Y:$1000`/`$1800` 32/32 non-zero, `X:0407=7fffff`, LPF `080000↔7fffff`, 18-bit `$ff9880..$ff9ac0`, Falcon Jagpad Port A (`Fire=$80`, `Right=$08`), `F8`/`F9` toasts & `F9→DSP49` resume (`+108`), O(1) `divul.l` loop wrap (**0 freezes** under poisoned `d4=$FFFF0000` + `loop_len=32`), **`FLOOD030.HIS` 88 B saved & reloaded across 2 fresh Hatari boots** PASS |
| **Falcon 030 14 MB, TOS 4.02, VGA 60 Hz (`--dsp emu`)** | DSP 56001 `49,170 Hz` 16-bit stereo (`4,096`-word ring) | `$5ee` | **`46.4/s`** / `26.7/s` / **`98.7/s`** | Immediate `latch_vbase_hw` (+34% vs prior `34.5/s`), 32-step 18-bit gradient, clean bottom border, DSP streaming locked PASS |
| **Falcon 030 14 MB, TOS 4.02, RGB 50 Hz (`--dsp none`)** | DMA `25,033 Hz` 8-bit stereo fallback | `$1ee` | — / — / `346→506` | Automatic DMA fallback PASS |
| **TT030 4+16 MB TT-RAM, TOS 3.06, RGB 60 Hz** | DMA `25,033 / 50,066 Hz` + 1-pole underwater LPF | `$1f9` | **`59.8/s`** / `30.1/s` / **`100.5/s`** | Incremental `±1`-col scroll cache, gold `LOADING LEVEL / PLEASE WAIT` box, immediate `latch_vbase_hw` (**30/30 frames `races=0`**, rock-solid water & sprites), 32-step 12-bit gradient, clean exit arch, `F7` scanlines & `F9` 25k/50k toasts, **0 bus/address/illegal exceptions** PASS |

- **v0.7 release artifacts**:
  - `dist/Flood030_hd_v0.7.zip` (`568,617 B`) — includes `FLO_030.PRG` (`83,032 B`, SHA-256 `835cea1c70f5d281dd4e6ccb8b72071104df5e8940f5adfba9a65d6dca93a9b4`), `AM_DSP.BIN` (`1,536 B`, SHA-256 `90f65f1f63c05792b62f6bdec0b07b3c6788edf3ed3b22ee308a50dcbb9a0f79`), `AM_GFX.BIN` (`269,376 B`), `AM_MUS.BIN` (`129,920 B`), `AM_SFX.BIN` (`99,460 B`).
  - `dist/Flood030_vhd_v0.7.zip` (`586,173 B`) — standalone ACSI VHD cold-boot verified on TT030 4+16 MB TT-RAM, TOS 3.06 (`--gemdos-drive skip --fast-boot no`: `TEXT=$00027124`, `flags=$01f9`, `audio_rate=25033`, `gfx=$01044000`, `v256_0=$0009f800`, `dma_slots=193`).

### v0.6 — Underwater-Only Bubbles, Smooth Cavern Gradient, `F7` Scanlines, Falcon/TT Speedup & Bugfixes

| Target | Mode | Flags | Placement | Gameplay (`flips` / `logic` / `sf1` / `audio slots`) | Checks |
|---|---|---|---|---|---|
| **TT030 4+16 MB TT-RAM, TOS 3.06, RGB** | TT Low `320×480×256` (doubled) | `$1f9` | `gfx=$0104f8a0` (TT-RAM), `v256_0=$00095600` | **`53.9/s`** / `28.2/s` / **`25.3/s`** / `98.2/s` | No `tid=$03` black square, clean `tid=$15` tap, smooth water, exact-pixel underwater bubbles, **HSS name entry (`score=500`, `!B` cycling)** PASS · `--debug-except bus,address,illegal` clean |
| **TT030 4+16 MB TT-RAM, TOS 3.06, RGB (`F7`)** | TT Low `320×480×256` (scanlines) | `$3f9` | Same (`bit 9 = 1`) | **`51.5/s`** / `27.7/s` / **`23.8/s`** / `97.1/s` | Crisp black odd scanlines dry & wet, bubbles rising from submerged Quiffy, `F7` toggle OFF clean PASS |
| **Falcon 030 14 MB, TOS 4.02, RGB 50 Hz** | VIDEL `320×200×256` | `$1ee` | All ST-RAM (`bg_cache`, `v256_0`) | **`43.4/s`** / `23.2/s` / **`20.2/s`** / `97.1/s` | Blitter direct + baked gradient + D-cache flush, no `tid=$03` black square, clean tap, underwater bubbles, **HSS name entry (`score=500`)** PASS |
| **Falcon 030 14 MB, TOS 4.02, VGA 60 Hz** | VIDEL `320×240×256` | `$1ee` | All ST-RAM (`76,800 B` cleared) | **`51.7/s`** / `28.3/s` / **`23.5/s`** / `98.0/s` | Beam-race-free publish speedup, no `tid=$03` black square, clean tap, smooth gradient PASS |

### v0.5 — True `BIG_PIC.` Palette, Greyscale HSS, Opaque Mortar, Smooth Parallax & Orthogonal Water

| Target | Mode | Flags | Placement | Gameplay (`flips` / `logic` / `sf1` / `audio slots`) | Checks |
|---|---|---|---|---|---|
| **TT030 4+16 MB TT-RAM, TOS 3.06, RGB** | TT Low `320×480×256` | `$1f9` | `gfx=$0104f8a0` (TT-RAM), `v256_0=$00094e00` | **`29.1/s`** / `63` / **`21`** / `97.8/s` | Intro, Title (`v0.5`), Smooth Parallax (`par_px=0→6→8`), Flooded Pool+Waterfall, `END_SCRE`, Greyscale HSS → Title PASS · **0 bus/addr/illegal errors** |
| **Falcon 030 14 MB, TOS 4.02, RGB 50 Hz** | VIDEL `320×200×256` | `$1ee` | All ST-RAM (`gfx=$000d93a4`, `v256_0=$0012d200`) | `22.6/s` / `51` / **`14`** / `97.3/s` | Intro, Title (`v0.5`), Smooth Parallax, Flooded Pool+Waterfall, `END_SCRE`, Greyscale HSS → Title PASS |
| **Falcon 030 14 MB, TOS 4.02, VGA 60 Hz** | VIDEL `320×240×256` | `$1ee` | All ST-RAM (`76,800 B` cleared) | **`21.2/s`** / **`61`** / `0` / `98.2/s` | Intro, Title (`v0.5`), Opaque Mortar, `END_SCRE`, Greyscale HSS → Title PASS |

### v0.4 — Sculpted Parallax Arches/Pipes, Water Foam, `F8` ST-Low Toggle & `F9` 50 kHz Audio

| Target | 256c Deluxe | `F8` ST-Low Fast | `F9` 50,066 Hz Audio | Checks |
|---|---|---|---|---|
| **TT030 4+16 MB TT-RAM, TOS 3.06, RGB** | `29.4/s` (`sf1=19`, up from `9` in `v0.3`) | **`56.6/s`** (`28.3/s` sf1) | `DMA_MODE=$03` (`50066 Hz`) ↔ `$02` | `F8`/`F9` + `BLOCKB`/`BLOCKC` arches + ACSI `Flood030_v0.4.vhd` PASS |
| **Falcon 030 14 MB, TOS 4.02, RGB 50 Hz** | `18.7/s` | **`47.6/s`** (`23.5/s` sf1) | `DMA_MODE=$03` (`50066 Hz`) ↔ `$02` | `F8`/`F9` spotless PASS |
| **Falcon 030 14 MB, TOS 4.02, VGA 60 Hz** | `19.4/s` | **`57.2/s`** (`28.3/s` sf1) | `DMA_MODE=$03` (`50066 Hz`) ↔ `$02` | `F8`/`F9` spotless black bottom border PASS |

- **v0.4 artifacts**: `dist/Flood030_hd_v0.4.zip` (`559,878 B`, `FLO_030.PRG` SHA-256 `16bac60fe4ba858bb37ca90fe65b015508972cd28e467bd328e1c3f0dd5050f4`) and `dist/Flood030_vhd_v0.4.zip` (`578,453 B`).

### v0.3 Final Release Sweep (`tools/check_flood_030.py` + ACSI VHD + Deep Checks)

| Target | Mode | Flags | Placement | Gameplay (`flips` / `logic` / `sf1` / `audio slots`) | Checks |
|---|---|---|---|---|---|
| **TT030 4+16 MB TT-RAM, TOS 3.06, RGB, cache=ON** | TT Low `320×480×256` | `$1f9` | `gfx` TT-RAM (`$0104f8a0`), `v256_0` ST-RAM (`$00090400`) | `29.4/s` / `80` (`26.5/s`) / `9` / `97.6/s` | Intro, Title (`v0.3`), Game, L42 `END_SCRE` (`+$cf28`), `TEMPFILE` HSS → Title PASS |
| **TT030 4 MB (no TT-RAM), TOS 3.06, RGB, cache=ON** | TT Low `320×480×256` | `$1e9` | All ST-RAM (`gfx=$000cfc06`, `v256_0=$0010fd00`) | `29.4/s` / `80` (`26.5/s`) / `9` / `97.9/s` | Intro, Title (`v0.3`), Game, L42 `END_SCRE`, `TEMPFILE` HSS → Title PASS |
| **TT030 4+16 MB TT-RAM, TOS 3.06, RGB, cache=OFF** | TT Low `320×480×256` | `$1f9` | `gfx` TT-RAM (`$0104f8a0`), `v256_0` ST-RAM (`$00090400`) | `29.1/s` / `79` (`26.1/s`) / `9` / `97.7/s` | Intro, Title (`v0.3`), Game, L42 `END_SCRE`, `TEMPFILE` HSS → Title PASS |
| **Falcon 030 14 MB, TOS 4.02, RGB 50 Hz, cache=ON** | VIDEL `320×200×256` | `$1ee` | All ST-RAM (`gfx=$000d49a0`, `v256_0=$00114a00`) | `22.0/s` / `70` (`20.5/s`) / `5` / `94.4/s` | Crossbar `$0001`, Intro, Title, Game, L42 `END_SCRE`, `TEMPFILE` HSS → Title PASS |
| **Falcon 030 14 MB, TOS 4.02, VGA 60 Hz, cache=ON** | VIDEL `320×240×256` | `$1ee` | All ST-RAM (`76,800 B` cleared) | `20.4/s` / `68` (`20.1/s`) / `0` / `95.6/s` | Crossbar `$0001`, Intro, Title, Game, L42 `END_SCRE`, `TEMPFILE` HSS → Title PASS |
| **TT030 ST-Low fallback (no `AM_GFX.BIN`)** | ST-Low `320×200×16` | `$f9` | `am_mus`/`am_sfx`/`bg` TT-RAM | `58.2/s` / `88` (`29.1/s`) / `88` / `97.3/s` | Clean ST-Low fallback PASS |
| **ACSI VHD (`Flood030_vhd_v0.3.zip`, `tt_ttram`)** | TT Low `320×480×256` | `$1f9` | `gfx=$01044000`, `v256_0=$00098b00` | — | Real `HDDRIVER` + `C:\AUTO\FLO_030.PRG` boot → Title + Level 1 PASS |
| **ACSI VHD (`Flood030_vhd_v0.3.zip`, `tt_nottram`)** | TT Low `320×480×256` | `$1e9` | `gfx=$000cca6e`, `v256_0=$0010cb00` | — | Real `HDDRIVER` + `C:\AUTO\FLO_030.PRG` boot → Title + Level 1 PASS |

### TT030 / Falcon 030 Hardware-Safety Checks
- **TT030 `$ffff8240` → `$ffff8400` palette aliasing**: extended `TITLE.SC` entries `0..15` guard in `patch_vbl_audio` to TT030 and skipped ST `set_pal(4)` in `patch_hss_hook` so ST palette writes can never overwrite `TEMPFILE` or `TITLE.SC` on real TT030.
- **`BLOCKB` / `BLOCKC` 128-color switching**: fixed `gfx256_update_game_pal` to match STE-nibble color 1 words (`$0989` / `$0182`) as well as raw Amiga (`$0313` / `$0214`). Verified live on TT030 (`BLOCKB`: `$ff8402=$0313`, `$ff8440=$0011` emerald gradient; `BLOCKC`: `$ff8402=$0214`, `$ff8440=$0102` crimson-violet gradient).
- **Clean GEM Desktop exit**: saves/restores original TOS `Physbase()`/`Logbase()` alongside `orig_eshift` / `orig_vmode`.
- **Live HSS name entry**: hooked `FLO.FIC+$6528` (`patch_hss_vbl_sync`) so typed letters/cursor update immediately on `TEMPFILE`.
- **TOS 3.06 VHD auto-boot**: `TOS 3.06` ignores `NEWDESK.INF` `#Z` auto-start, so `Flood030_v0.3.vhd` installs at root with `C:\AUTO\FLO_030.PRG` for universal auto-boot.
- **Release artifacts**: `dist/Flood030_hd_v0.3.zip` (`558,968 B`, `FLO_030.PRG` SHA-256 `bffaa28703a8f46791ee4fde8ceb6b28cdfdfe8795bcc4542ce1ad045fadb224`) and `dist/Flood030_vhd_v0.3.zip` (`577,728 B`).
- **Real TT030 test sheet**: see [TT_TEST_NOTES.md](TT_TEST_NOTES.md).

### Previous Milestones (Reference)

| Target | Mode | Flags | Placement | Gameplay (`flips` / `logic` / `sf1` / `audio slots`) | Visuals |
|---|---|---|---|---|---|
| **TT030 4+16 MB TT-RAM, TOS 3.06, RGB 60 Hz** | TT Low `320×480×256` | `$1f9` | `AM_GFX.BIN` TT-RAM (`$0104f8a0`), `v256_0` ST-RAM (`$090000`) | `29.8/s` / `57` / `6` / `99.4/s` | Intro, Title, Game, Ending PASS |
| **Falcon 030 14 MB, TOS 4.02, RGB 50 Hz** | VIDEL `320×200×256` | `$1ee` | All ST-RAM (`v256_0=$114700`, `fb=$2ff00`, `bb=$13bb00`) | `16.5/s` / `35` / `0` / `100.2/s` | Intro, Title, Game, Ending PASS |
| **Falcon 030 14 MB, TOS 4.02, VGA 60 Hz** | VIDEL `320×240×256` | `$1ee` | All ST-RAM (`76,800 B` cleared) | `17.1/s` / `36` / `0` / `101.4/s` | Intro, Title, Game, Ending PASS |

### v0.1 — Milestone 1 (ST-Low 50/60 Hz Baseline)

| Target | `_MCH` | Flags | DMA Mode | Crossbar | Placement | Perf (`flips` / `logic` / `sf1`) | `fine_x=5` Shift |
|---|---|---|---|---|---|---|---|
| **TT030 4+16 MB TT-RAM, TOS 3.06, RGB 60 Hz, cache=ON** | `$00020000` | `$f9` | `$02` (25,033 Hz) | — | DMA/video ST-RAM, assets/bg TT-RAM | `58.1/s` / `29.0/s` / **100%** (89/88) | **62.7/s** (47/47 SF1) |
| **TT030 4 MB (no TT-RAM), TOS 3.06, RGB 60 Hz, cache=ON** | `$00020000` | `$e9` | `$02` (25,033 Hz) | — | Clean ST-RAM fallback | `58.2/s` / `29.1/s` / **100%** (88/88) | — |
| **Falcon 030 14 MB, TOS 4.02, RGB 50 Hz, cache=ON** | `$00030000` | `$ee` | `$02` (25,033 Hz) | `$0001` | All ST-RAM (Blitter active) | `32.8/s` / `23.8/s` (`sf1=30/79`) | **52.7/s** (40/40 SF1) |

## Notes

- All `v0.7` features (Falcon 030 DSP 56001 49,170 Hz 16-bit stereo mixer with 4,096-word SSI ring + live underwater LPF, 32-step true 18-bit VIDEL / 12-bit TT gradient, native Falcon Jagpad Port A, persistent `FLOOD030.HIS`, scroll-safe surface shimmer, exit-arch pocket fix, and `F7`/`F8`/`F9` on-screen toasts) are verified in Hatari emulation (no physical TT030/Falcon hardware connected).
- On Falcon 030, audio defaults to the DSP 56001 49,170 Hz 16-bit stereo engine (with automatic 25,033 Hz DMA fallback via `--dsp none` or `F9`). On TT030, audio uses 25,033 Hz / 50,066 Hz (`F9`) linearly interpolated stereo DMA with a 1-pole underwater low-pass filter.
- Keep `games/2-in_progress/3-late/flood-030/` in `2-in_progress/` until promoted.
