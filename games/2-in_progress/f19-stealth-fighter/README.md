# F19 Stealth Fighter

- Slug: `f19-stealth-fighter`
- Status: **in_progress** (Unified 1 MB ST/STE 9-Theater Architecture — Milestones 1–5 v1.0 built & verified)
- VHD source: `Atari3gb.vhd`, partition at offset 1380526080 (letters 0-F), folder ::/F/F19SF
- Local copy: `originals/F19SF` (git-ignored)
- Loader: PP's HAGA conversion (RUNME.TOS + HAGA)
- Machine/RAM notes: 1MB min.
- Alternatives found on VHD (not copied): none
- Total: 10 files, 2068720 bytes

## Documentation

- **VBL Budget Analysis**: [`work/notes/VBL_BUDGET.md`](work/notes/VBL_BUDGET.md) (1 MB 8 MHz STE cycle-exact profile across 5 live 3D flight scenes, 8 vs 16 MHz coupling test, architecture breakdown, and optimization roadmap; raw dumps/snapshots archived locally under `work/dumps/` and `work/snapshots/`, git-ignored)
- **Triage Report**: [`TRIAGE.md`](TRIAGE.md) (initial automated triage probe; note corrections in `VBL_BUDGET.md` regarding `--joy1 keys`, triple-buffering, and seeded `hwscan`)

## Enhancements (`v1.0` — Unified 1 MB Architecture, Milestones 1–5 + Rounds 1–3)

Default build (`build/game`, pixel-identical to original on core 3D/HUD renderer) runs **all** Milestone 1–5 enhancements—including the full 9-theater campaign, 82 missions, briefing maps, thumbnails, and `MIRAGE`/`MIG21`—in **1 MB through 14 MB** RAM (`$0a2000..$0dafff`), leaving **`148 KB` (`$0db000..$0fffff`)** clear for HAGA + TOS + `HDDRIVER.SYS`:
- Unpacked `RUNME.TOS` (`31,131 B`) with reloc-free cookie/60 Hz/Falcon VIDEL ST-Low boot stub, unconditional `FILES/F19CAM` + `FILES/F19CAR` load (`hw_cam_ok=1` on 1 MB–14 MB), updated `F23` file size (`+0x0314`/`+0x060e`), trimmed 1 MB sliding cache (`+0x0616: $030d40 → $021000`, `132 KB` at `$081000..$0a1fff` leaving `$0a2000..$0a3fff` for `F19CAR`), 68000 **and** 68020+ (TT) 4 MB caches moved to `$280100`, and 6-byte tail jump at `$044e` avoiding `$0455`.
- Falcon-safe split `movep.w` YM2149 writes (preserving PSG reg 7 bits 6+7), 60 Hz `$00ce60` clock fix (`$32 → $3c`), discreet `enhanced by dad_prg v1.0` credit on `Select Control Method`, and always-pass Aircraft Identification Exam (`OV0 $01f154: $673e → $603e`, accepting any selection as "Correct Identification" without needing PP's `C` trainer key).
- **Amiga F-117A Audio Suite** (STE / Mega STE / Falcon 030 DMA sound, plain ST/TT YM2149 fallback; built via `tools/build_f117a_audio.py` from read-only `alt/f117a/`):
  - LMC1992 STE/Mega STE Microwire init (BERR-guarded: DMA+YM2149, 0 dB master/L/R, +2 dB bass) + Falcon 030 crossbar init.
  - **`FILES/F19MUS` (`80,894 B`, `$0c1400..$0d4ffd`):** 4-channel stereo `12,517 Hz` (`$01`) Virtual Paula OctaMED `MMD1` (`play2`) Title & Menu soundtrack (`38.72 s` loop, 2×-unrolled non-wrapping fast path). Stops cleanly on `F1A $00def8` when loading `F23` flight (`d0 == 1`) and resumes on flight exit (`F23 $0203f4`).
  - **`FILES/F19SFX` (`46,274 B`, `$0b5000..$0c04c1`):** 2-channel mono Flight Jet Engine (throttle-scaled cruise/afterburner loops, Slots 9–10) + 9-slot F-117A SFX mixer (F-19 IDs `0..8`, respecting `$716e` loop stop) + Slot 11 UI click. Runs native **`6,258 Hz` (`$80`, `126 B/slot`)** on STE/Mega STE and doubled `12,517 Hz` (`$81`, `252 B/slot`) on Falcon 030.
- **Amiga F-117A 3D Model Pack, Tilted Horizon-Aligned Sky & 32-Color STE Cockpit Split** (Milestones 2, 4 & 5):
  - **`FILES/F19MOD` (`15,464 / 16,384 B`, `'F19G'`, `$0d5000..$0d8c67`):** 6 models compiled via `tools/build_f117a_models.py`: F-117A Nighthawk `$6c` clean (`49v/58f`), `$6d` gear-down (`91v/79f`), `$7b` shadow (`8v/3f`), plus enemy **`$7a` MiG-29**, **`$7c` Su-27** (`$0b496e: $0014 → $0016`), and **`$70` MiG-23**. Updates both active slots and F23's `$04c9a2` init copy-table sources.
  - **True Tilted Horizon-Parallel 5-Band Sky Gradient (`fn_sky_tilted` @ `$0c051c`) + `y=108` Timer-B split** (STE / Mega STE / Falcon 030; plain ST/TT stay stock): mathematically locked to `F23`'s exact 3D horizon normal (`N = Row0 × Row1` of `F23_MAT`, 0.00 px alignment error at every pitch/bank/inverted attitude) with zero-RMW single-pass `rept 20` jump-table rendering (`36.9k cyc/fr` deck, `166.9k` cruise, `234.9k` steep bank), 12-bit STE day/night palettes for all 9 theaters, and exact scanline `y=108` cockpit split.
- **Amiga F-117A Enemy AI, Bugfixes & 29-Aircraft Roster (1 MB-safe)** (Milestone 5):
  - Escort AI memory fix (`F23 $02d89e`), patrol waypoint Y fix (`F23 $02dae0`), enemy `Y_32` unpack fix (`OV0 $02448c`), halved enemy terrain-avoidance cadence (`F23 $02dc9e/$02dca8`), fixed-skill-order `384 B` dogfight BFM table (`F1A $002c12`), `SA-12` rebalance (`F1A $0022f2`: `290,6 → 250,5`), training-mode RCS halving (`fn_rcs_hook`), and 30×36 B extended aircraft table at `$0b48c0` (`1,080 B`, all 18 `$2402` sites redirected via `patches/f19_ac.s` = `152 B`).
- **Full 9-Theater Amiga F-117A Campaign (1 MB–14 MB, On-Demand Streaming)** (Milestone 5 + Unified 1 MB pass, `tools/build_f117a_worlds.py` + `patches/f19_cam.s`):
  - **`FILES/F19CAM` (`7,616 / 8,192 B`, `'F19C'`, `$0d9000..$0dadbf`, `-92.2%` resident RAM):** `f19_cam.bin` (`818 B`), `cam_data.bin` (`2,884 B`), 2-column 9-theater selector (`Libya`, `Persian Gulf`, `North Cape`, `Central Europe` + `Vietnam`, `Middle East`, `Desert Storm`, `Cuba`, `Korea`), 82-entry mission generator, `fn_init_car` boot copy helper (`$0d9074`), `fn_map_clear` left-MFD clear before `MAP` rebuild on `F3` (`$0d9078`, hooked from `F23 $03dae0`), plus `MIRAGE.SBN` (`$7d`, `1,522 B`) and `MIG21.SBN` (`$7e`, `2,392 B`).
  - **`FILES/F19CAR` (`6,510 / 8,192 B`, `$0a2000..$0a396d`):** single shared resident copy of the 7 native ST carrier battle group models referenced by `VN`/`CU`/`KO` (`0x4b`/`0x5a`/`0x5e` carrier LODs, `0x12`/`0x5f` destroyer LODs, `0x50` island, `0x52` mast), keeping `CE`-biome world `mod_blob` tails at stock `ST CE` end `$01bc46` (full `12,674 B` headroom below `F23` at `$01edc8` for dynamic special-target + player-aircraft copies in `OV0 $0245ec`/`$0205d2`).
  - **`FILES/F23` (`985,088 / 1,048,576 B`, `1,924` sectors, end `$784 << $1000`):** appends `world_{vn,me,ku,cu,ko}.bin` (`+195,072 B`: compiled Amiga `.CRU` L0 coastlines with exact convex land/ocean partitioning across `VN`/`ME`/`KU`/`CU`/`KO`, native `ST NC` 3D mountains in `CE`-biome slots `0x03`/`0x04`, `CU` `0x60` coastline with `geo_valid_n_mod=0x61`, safe building fallbacks `CE: 0x1f` / `PG: 0x25`, `CE`-biome carrier battle group pointers into `$0a2000+`, `PG` biome for `ME`, `KU` extra site slots `0x5d..0x5f`, normalized ST carrier deck offsets & `meta0` ship type `0x0c`) plus `cam_stream.bin` (`+92,160 B`: 5 full-height 128×68 thumbnails, 82 mission briefing strings, and 5 `+12 px` aligned plane-separated PackBits `.pix` maps), streamed on demand via `jsr $007a72.w` into `$0a7000` (`CAM_SCRATCH`, shared with flight `RECIP_Z_TBL` and rebuilt lazily on flight enter if `LUT` is active). `fn_site_at_hook` (`patches/f19_ac.s` @ `F23 $02d582`) skips `" AT "` when a site prefix is empty (fixing `"TAKE OFF FROM / USS AMERICA"`).
- **F-117A Pause Configuration Menu & Live MFD Throttling** (Milestones 3–5, **`P` or `Alt+P`** in flight; `patches/f19_ui.s` = `3,834 / 3,840 B` at `$0c0500`, `0` direct HW writes; includes `TRACKCAM` `2X`/`4X` blanking fix via `F23_TCAM_PREV`/`F23_TCAM_DRAWN` in `fn_mfd_right1`/`fn_mfd_right2`, plus `F23 $02ff3a` TRACKCAM aircraft model cap raised `$7c → $7f`):
  - Controls: `Up/Down` move, `Left/Right/Space/Return` change, `P` or `Esc` resume (with F-117A Slot 11 DMA UI click).
  - 8 live toggles: `AUDIO LEVEL`, `JET ENGINE`, `MFD UPDATE` (`1X/2X/4X`), `3D PROJECTION` (`EXACT/LUT`), `AIRCRAFT` (`F-117A/F-19`), `STE 32-COL` (`+SKY/ON/OFF`), `DETAIL LEVEL`, and `SENSITIVITY`.
- Pure-68000 exact fast paths (`f19_ste.bin = 12,270 / 12,288 B`, `FILES/F19STE = 21,460 / 24,576 B`, `83` build sites): `fn_span_fill` v2, unified `fn_edge_scan`, matrix/terrain fast paths, hoisted `fn_pt_proj`, and MFD 3×3 matrix inline (`F23 $0305a8`).
- Optional (OFF by default): `--with-lut` (Reciprocal-Z LUT at `$0a7000`, toggleable live via Pause Menu) and `--with-blt` (8 MHz STE Blitter sky clear).

Verified: `0 B` A/B diff (`exact` & `blt`), `6,379 B` negative control, `0` direct HW writes in `f19_ui.bin`/`f19_ac.bin`/`f19_cam.bin`, `0` high-conf `hwscan` hits in game RAM, `8/8` live Pause Menu toggles PASS (`mfd_4x_nojet_lut = 8.75 Δ-FPS / 9.50 raw`, `ui_click_dma_count: 0 → 26`), `PASS` strict PSG (`0V/0W`, `6,938` reg-7 writes, final `$ff`), **6/6 cold boots PASS (`hw_cam_ok=1` & `F19C` on ALL 6: `ste1`/`ste4`/`st1`/`megaste`/`falcon`/`tt`)**, and live **1 MB STE** `kuwait` & `korea` streaming PASS (`haga_tos_backup=$0e83de`, `54 KB` clear above `$0dafff`). See [`work/notes/VBL_BUDGET.md`](work/notes/VBL_BUDGET.md) Sections 6–13 for full memory maps, benchmarks, and verification tables.

### Building

```bash
python3 games/2-in_progress/f19-stealth-fighter/tools/build_f117a_audio.py --verify-audio
python3 games/2-in_progress/f19-stealth-fighter/tools/build_f117a_models.py --verify --preview
python3 games/2-in_progress/f19-stealth-fighter/tools/build_f117a_worlds.py --verify --preview
python3 games/2-in_progress/f19-stealth-fighter/tools/f19patch.py verify
python3 games/2-in_progress/f19-stealth-fighter/tools/f19patch.py build
# Optional variants:
python3 games/2-in_progress/f19-stealth-fighter/tools/f19patch.py build --with-lut --out games/2-in_progress/f19-stealth-fighter/build/game_lut
python3 games/2-in_progress/f19-stealth-fighter/tools/f19patch.py build --with-blt --out games/2-in_progress/f19-stealth-fighter/build/game_blt
```

### Packaging (HD + Standalone `.vhd` Release)

`tools/package.sh` builds deterministic HD and 8 MB auto-booting ACSI `.vhd` release zips into `dist/` (via `tools/make_game_vhds.py f19-stealth-fighter`; no floppy zip because `FILES/F23` is `985,088 B` and PP's conversion is hard-disk only):

```bash
games/2-in_progress/f19-stealth-fighter/tools/package.sh
```

- `dist/F19StealthFighter_Enhanced_v1.0_HD.zip` — `F19SF/` folder with `PATCHED.TXT` (`patches/README_HD.TXT`, CRLF) for HD/CF/SD/IDE/SCSI/Hatari (MD5 `cd8f6ec3b6a288c45159704b37e5ff5e`).
- `dist/F19StealthFighter_Enhanced_v1.0_VHD.zip` — `F19StealthFighter_v1.0.vhd` (`HDDRIVER` + FAT16 BGM + `#Z 01 C:\F19SF\RUNME.TOS@ @`) + `README.TXT` (MD5 `e55f6c2fb36690983e48eb39ffe903d8`).

Pre-release real-hardware matrix (**7/7 PASS**, `--fast-boot no`): `ste1_vhd` (`haga_tos_backup=$0dc73e`, `6,620 B` clear above `F19CAM`), `ste4_vhd` (`$3dc73e`), `megaste_vhd` (`$3d64c2`, 60 Hz `$003c`), `st1_vhd` (`$0dc75e`), `tt_vhd` (32 MHz 60 Hz `--mmu true`), `falcon_rgb` & `falcon_vga` (`C:\F19SF\RUNME.TOS`, VIDEL ST-Low + crossbar `$ff8930=$0001`, `$ff8937=$03`, `0` bombs). See [`work/notes/VBL_BUDGET.md`](work/notes/VBL_BUDGET.md) Section 13.D for details and manual-testing notes.

## Hatari Launchers

All scripts in `tools/` are executable and accept extra Hatari flags (and `HATARI=echo` for dry-runs). For non-`orig` targets, `run.sh` builds `build/game` automatically via `tools/f19patch.py build`. `--joy1 keys` is intentionally omitted by default so `3) Keyboard` mode and INS waypoint arrow keys work natively (pass `--joy1 keys` as an extra argument for `2) Joystick` mode):

- `tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]` (default: `ste`, 1 MB TOS 1.62)
- `tools/run_ste.sh` — 1 MB STE, TOS 1.62
- `tools/run_st.sh` — 1 MB ST, TOS 1.04
- `tools/run_megaste.sh` — 4 MB Mega STE, 16 MHz, TOS 2.06
- `tools/run_tt.sh` — 4 MB TT, 32 MHz, TOS 3.06
- `tools/run_falcon.sh` — 14 MB Falcon, 16 MHz, TOS 4.02
- `tools/run_orig.sh` — unmodified `originals/F19SF` on 1 MB STE, TOS 1.62
- `tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon]` — cold-boot standalone `dist/*_vhd*.zip` (once packaged)

## Files

| path | bytes | md5 |
|---|---:|---|
| F19SF/F19.PCH | 102470 | 50b896ecdffc3da323da32c01ba667b1 |
| F19SF/F19STLTH.SWR | 12256 | 050c81b3de4f87bb99ea37604629ad2b |
| F19SF/FILES/F1A | 387584 | cf2cff97355b45951715b9622953ac17 |
| F19SF/FILES/F1B | 325120 | cfe0a7d9ff4b600317665fd90fb53f88 |
| F19SF/FILES/F23 | 697856 | 14ca27991524a680b30f93812c0beb4a |
| F19SF/GS00.TOS | 525108 | 04d49485ec55a5a04fdcc58844da573c |
| F19SF/HAGA | 11820 | 40dbf9e403ab5579d58fdd8eb775cf2c |
| F19SF/LOG.TXT | 757 | 75852c447b9f14480faea031417d5687 |
| F19SF/README.TXT | 279 | 59bc56d3829bb3c6764b0fb1a02f4dec |
| F19SF/RUNME.TOS | 5470 | a3198504439d32b89aaabc2c31f36a2b |
