# Powerdrome v1.3 (Enhanced — Amiga Controls, Decoupled Physics & STE/Amiga Upgrades)

Enhanced Atari ST build of **Powerdrome** (1989, Electronic Arts / Michael Powell), based on the unpacked English `[cr STCS]` release (`AUTO/ACTARUS.PRG`, MD5 `00fac935069a41757136a226d9f294ed`).

## What Was Added

### 1. Amiga-Style Controls
- **Force Field / Centring Field (`C`, `X`, `Z`, levels 0–9):**
  - `C` / `c` — increase Force Field level (`0 -> 9`)
  - `X` / `x` — decrease Force Field level (`9 -> 0`)
  - `Z` / `z` — toggle Force Field off / restore previous level
  - Pulls the craft proportionally toward the track segment centerline (`$9ff6`), damps roll jitter at level 5+, and trades top speed at levels 7–9 (90% / 82% / 75% of base max) for stability — lower with `X`/`Z` for full speed or pit entry.
  - Displays live HUD status (`FORCE FIELD: N` / `FORCE FIELD OFF`) in the cockpit MFD on both double buffers.
  - Mutually exclusive with `Y` Pitch Lock so the two assists never conflict.
- **Autopilot (`Right Shift`):**
  - Hold `Right Shift` while Force Field `> 0` to automatically steer yaw, pitch, and roll along the track centerline (2-segment lookahead using the ship's 3×3 orientation basis).
  - Player retains full control over throttle, braking, and afterburners.
  - Displays edge-triggered `AUTOPILOT ON` / `AUTOPILOT OFF` HUD notifications.
- **Amiga Afterburners (above 4th speed-bar mark):**
  - **Mouse mode:** hold **Left + Right mouse buttons** together (or `Left Shift` fallback).
  - **Joystick mode:** hold **Fire alone** without Up/Down (or `Left Shift` fallback).
  - `Right Shift` is reserved for Autopilot and no longer triggers afterburners.
- **Mouse Sensitivity (5 levels: `1=0.25x V.LOW`, `2=0.50x LOW`, `3=1.00x NORM` default, `4=1.50x HIGH`, `5=2.00x V.HIGH`):**
  - **Race Control Mouse icon:** clicking while already in Mouse mode cycles `1 -> 2 -> 3 -> 4 -> 5 -> 1` and updates the live hover tooltip (`MOUSE SENS: N LABEL`).
  - **In-game hotkeys:** `-` / `[` decrease, `+` / `=` / `]` increase (displays `M.SENS: N` in the cockpit MFD).
  - **Pause overlay:** shows live `-/+: MOUSE SENS (N)` and adjusts immediately while paused.
  - Preserves raw `$3b6/$3b8` values for wall-reset decay and leaves Joystick mode unscaled.
- **ST Joystick Bug Fixes (`$8970`):**
  - Fixed the four missing clamp write-backs where clamped X (`-150..+150`) and Y (`-100..+100`) values in `d1` were never written back to `$3b0(a6)` / `$3b2(a6)`.
  - Added smooth X-axis self-centering decay (`asr.w #3` with exact zero tail) when Left/Right are released.

### 2. Decoupled Fixed-Timestep Physics & Smooth High-FPS Rendering
- Locked player physics, fuel/heat/damage, input integration, and frame counter `$58(a6)` to **`STEP_TICKS = 16`** (`_hz_200` `$4ba`, **12.50 Hz** — matching the original 8 MHz ST reference cadence of 13.32 fps / 15.02 ticks/frame).
- Clamps per-frame `dt` to 3 steps max (no spiral of death) and resets cleanly after pause/pit/menu gaps.
- Runs the 3D renderer (`$bd6a`, `$c5e4`, `$fc02`, `$fcee`, `$a3e6`, `$4a16`) on every main-loop iteration with interpolated camera position (`$342/$344/$346(a6)`), 3×3 orientation matrix (`$36e(a6)`), and bank angle (`$f6(a6)`), restoring exact physics state after rendering.

### 3. Fast-Atari & 68030 Compatibility
- Patched all 14 24-bit hardware addresses (`8x $00ff8240` -> `$ffff8240`, `6x $00fffa0f` -> `$fffffa0f`) to prevent bus errors on real 32-bit 68030 TT030 and Falcon 030 hardware.
- Added startup ST-Low compatibility video mode setup (`pd_init_video` at `TEXT+$000188`): `Setscreen(-1,-1,0)` on TT030 / ST-Med and VIDEL `VsetScreen(-1,-1,3,mode)` (preserving RGB/VGA/PAL/NTSC) on Falcon 030.
- Leaves Mega STE `$ff8e21` CPU clock / cache registers untouched (user-controlled).
- Replaced `" CRACKED BY STCS  "` on the Race Control panel with `"ENHANCED: DAD PRG "`.

### 4. Hover Tooltips, Pit Launch Hint & Pause Controls Overlay
- **Race Control hover tooltips:** hovering any of the 9 icon buttons shows its name, purpose, and quick usage in the bottom-right black terminal area (with an idle summary of `C/X/Z` Force Field, `R-Shift` Autopilot, and `S`/`Esc` Pause).
- **Tune-Up hover tooltips:** hovering any of the 11 Tune-Up buttons shows a concise 2–3 line description in the empty bay directly below the `OK` button with zero overlap.
- **Pit Garage launch hint:** displays `"PRESS SPACE / TO LAUNCH"` cleanly inside the pit MFD inset on pit entry so players immediately know how to leave the garage.
- **In-game Pause + Controls card (`S` or `Esc`):** pausing during a race stops DMA audio and displays a centered full controls reference card (with live `-/+: MOUSE SENS (N)` adjustment) over the 3D viewport; pressing `S` or `Esc` resumes cleanly with the fixed-timestep accumulator reset.

### 5. STE / Amiga Enhanced Audio, Graphics & Bonus Track 6 (v1.1–v1.3)
- **12-bit (4096-color) STE palettes (`AWK/P2..P6.PCC`):** upgraded from 9-bit ST palettes using exact Amiga IFF `CMAP` colors (`ste_nib` bit-order keeps bit 3 ignored on plain ST, so a single asset set works identically on ST and in 4096 colors on STE/Mega STE/Falcon).
- **Smooth 12-bit STE palette fades (`TEXT+$0f8ae`, `$0f928`):** replaced linear nibble stepping (3 VBLs/step with STE bit-3 flicker) with brightness-ordered 16-step LUT fades at 1 VBL/step (preserving both `$f924` and `$f928` entry points).
- **Upgraded title screen — 3-band Timer-B raster split (`AWK/P1.PCC` + `AWK/PS.PCC`, v1.3):**
  - Plain ST, TT030, and Falcon 030 load single-palette 16-color `P1.PCC` (converted from Amiga `LoadScrn32`).
  - STE and Mega STE load **`PS.PCC`** with a real **3-band Timer-B raster split** at scanlines `y=40` (below the `POWERDROME` logo — exact lossless 16-color gradient!) and `y=140` (above the foreground blue racer), using slot-aligned palettes (`patches/p1_raster_pals.s`) to eliminate mid-scanline HBlank flashing, simultaneous 15-VBL 3-band fade-in/out, and full MFP/VBL teardown (`TBCR=00`) before Race Control. Mean RGB error vs. Amiga 32-color `LoadScrn32` drops from **9.24 → 6.90** (`logo: 11.74 → 5.73`).
- **STE / Falcon DMA PCM Audio (`AWK/STE.DAT`, 89.4 KB, 15 SFX, v1.3):** 15 mapped Amiga Paula PCM SFX resampled to **12,517 Hz** signed 8-bit mono (`_SND` bit 1 auto-detected; Falcon routes `DMAPLAY -> DAC` via `Devconnect`). Intercepts all 51 `Dosound` sites with automatic YM2149 fallback on plain ST (and pass-through mixing for speed-reactive YM2149 engine hum). v1.3 maps the previously unmapped **`$2dca` (×7 callers)** to 14.3 kHz `Sounds2[9]`, adds `Sounds2[7]` (`$2d88`) and `Sounds3[2]` (`$34d4`), removes the bogus mapping on `$2e78` (`END(0)` silence), and raises `pd_mshrink_reserve` to **144 KB** (`$24000`) when >= 512 KB free (plain 512 KB ST keeps `$1000`). Measured **0% FPS overhead** on Mega STE 16 MHz (`19.95 vs 19.95 fps` exiting tunnel).
- **Bonus Track 6 — `ESTORICA` (`AWK/C6.TRK`, 5,789 B):** restores the Amiga-only 7th track (Location: Vanderbilt, Atmosphere: Oxygen, 1.95 km) with a dedicated native-style 112×84 4bpp mini-map (`tools/build_track6_map.py` → `patches/track6_map.s`, exact `$11450` masked sprite format). Tracks button cycles `0-6`, `pd_c6_seek_fix` (`TEXT+$1b93e`) resets the seek offset to 0, and safe fallbacks guard the lap-record lookup and track palette (`$b06[6]`).
- **Falcon 030 & all-machine pit-loop fix (v1.2):** moved `pd_pit_hint` from `TEXT+$0e5f0` (where 17 pit-loop branches target `TEXT+$0e5f4`, landing mid-instruction on `0xf8be` on Falcon 030 and causing a Line-F exit) to `TEXT+$0e5f4` with a `pd_pit_shown` one-shot guard. Audited all remaining hooks and all 51 `Dosound` sites — zero other mid-instruction targets.

## Measured Verification (Hatari)

| Machine | Render FPS | Physics Rate | Audio / State | Display |
|---|---|---|---|---|
| **Original STE 8 MHz (4 MB, TOS 1.62)** | 13.32 fps | coupled | YM2149 baseline | ST-Low |
| **Plain ST 1 MB (TOS 1.04)** | OK | locked | `P1.PCC` fallback (no Timer-B), YM2149 fallback, live 3D verified (v1.3) | ST-Low |
| **Patched STE 8 MHz (4 MB, TOS 1.62)** | **13.56 fps** | **12.47 Hz** | `PS.PCC` 3-band Timer-B (`TBCR=08, ISRA=00`, clean teardown `TBCR=00`), 15-SFX `STE.DAT`, Track 6 mini-map + live 3D | 12-bit ST-Low |
| **Patched Mega STE 16 MHz + cache (4 MB, TOS 2.06)** | **17.19 fps** (seg 4) / **19.95 fps** (seg 5) | **12.47 Hz** | `$ff8e21=$03`, DMA overhead = **0%** (17.19 vs 17.03 / 19.95 vs 19.95) | 12-bit ST-Low |
| **Patched TT030 32 MHz (4 MB, TOS 3.06)** | **53.22 fps** | **12.24 Hz** | `P1.PCC` fallback (no Timer-B), live 3D verified (v1.3, `seg=4`) | ST-Low |
| **Patched Falcon 030 16 MHz (14 MB, TOS 4.02)** | **43.32 fps** | **12.51 Hz** | `P1.PCC` (zero VIDEL/HBL conflict), clean pit launch, live 3D verified (v1.3, `seg=4`) | VIDEL ST-Low |

## Run in Hatari

```sh
tools/run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]
tools/run_st.sh         # ST 1 MB, 8 MHz, TOS 1.04
tools/run_ste.sh        # STE 4 MB, 8 MHz, TOS 1.62
tools/run_megaste.sh    # Mega STE 4 MB, 16 MHz, TOS 2.06
tools/run_tt.sh         # TT030 4 MB, 32 MHz, TOS 3.06 (MMU on)
tools/run_falcon.sh     # Falcon 030 14 MB, 16 MHz, TOS 4.02
tools/run_orig.sh       # Unpatched English original on STE
tools/run_floppy.sh [ste|st|megaste|tt|falcon]   # Boot 720 KB floppy from dist/
tools/run_vhd.sh [ste|ste4|st|megaste|tt|falcon] # Boot standalone 8 MB VHD from dist/
```

## Build & Package

```sh
python3 tools/extract_original.py   # extract work/orig/ from originals/
python3 tools/build_amiga_assets.py # build 12-bit STE PCCs, LoadScrn32, STE.DAT, C6.TRK
python3 tools/build_track6_map.py   # regenerate native-style Track 6 mini-map sprite
python3 tools/pdpatch.py verify     # verify original MD5 & hook bytes
python3 tools/pdpatch.py build      # build build/game/ (invokes build_amiga_assets.py)
tools/package.sh                    # build HD, VHD, and 720 KB floppy zips in dist/
```

Verification helpers:
```sh
python3 tools/verify_pd.py ste|megaste16|tt|falcon
python3 tools/test_controls.py
```

## Release Artifacts (`dist/`)
- `Powerdrome_v1.3_patched_<date>.zip` — HD folder (`POWERDROME/`)
- `Powerdrome_v1.3_patched_vhd_<date>.zip` — standalone 8 MB auto-booting `Powerdrome_v1.3.vhd`
- `Powerdrome_v1.3_patched_floppy_<date>.zip` — standard 720 KB (`80×2×9`) `.st` + uncompressed `.msa` + `WRITING_DISKS.TXT` (passes `tools/check_floppy.py`)
