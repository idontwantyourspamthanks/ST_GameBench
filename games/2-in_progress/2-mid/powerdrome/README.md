# Powerdrome v1.5 (Enhanced — Triple-Buffer, AI Interp, 2-Ch Turbine Mixer, JagPad, MIDI/RS-232 & Track 6 Records)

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
- **Direct Mouse Control (v1.4 default) & Yoke toggle (`M` in Pause):**
  - Default **Direct** mode (Midwinter-style) atomically consumes `$3b0/$3b2` deltas per physics step and zeroes `$3b6/$3b8` (zero yoke drift or wall-bounce snapback). Toggle back to classic **Yoke** mode anytime in Pause (`M`).
- **Pitch Y-Invert (`I` in Pause, v1.4):** flips Y-axis pitch in both Mouse and Joystick modes.
- **Audio Toggle (`A` in Pause, v1.5):** cycles live between `YM` (`YM2149`), `DMA` (1-shot Amiga SFX + YM engine; default on STE/Mega STE), and `MIX` (2-channel 12.5 kHz DMA software mixer: pitch-tracked 4,096 B Amiga turbine + overlapping SFX, YM Ch A muted; default on Falcon 030).
- **Datalink Toggle (`L` in Pause, v1.5):** switches live between `MIDI` (`31,250 baud`, default) and `RS-232 / AUX` (`19,200 baud`, for Atari ST ↔ Amiga null-modem links). Reflected dynamically on the Race Control Datalink hover tooltip.
- **STE / Mega STE / Falcon 030 JagPad Support (v1.5):** Port A matrix reader (`_MCH` gated — never touches `$ff9200/$ff9202` on plain ST or TT): `A`=Gas, `B`=Brake, `C`/`A+B`=Afterburner, `Option`/`*`/`#`=Autopilot, Keypad `0–9`=Force Field level, `Pause`=Pause overlay. Includes floating-port and standard DB9 Fire safety guards.
- **Mouse Sensitivity (5 levels: `1=0.25x V.LOW`, `2=0.50x LOW`, `3=1.00x NORM` default, `4=1.50x HIGH`, `5=2.00x V.HIGH`):**
  - **Race Control Mouse icon:** clicking while already in Mouse mode cycles `1 -> 2 -> 3 -> 4 -> 5 -> 1` and updates the live hover tooltip (`MOUSE SENS: N LABEL`).
  - **In-game hotkeys:** `-` / `[` decrease, `+` / `=` / `]` increase (displays `M.SENS: N` in the cockpit MFD).
  - **Pause overlay:** shows live `-/+: MOUSE SENS (N)` and adjusts immediately while paused.
  - Leaves Joystick mode unscaled.
- **Persistent Config (`AWK/PD.CFG`, v1.5):** saves Mouse Sensitivity, Direct/Yoke mode, Y-Invert, Audio mode (`YM`/`DMA`/`MIX`), and Link device (`MIDI`/`RS-232`) (`'PD14'` magic, 16 B, backward-compatible) and reloads automatically on cold boot (ignored gracefully on read-only media).
- **ST Joystick Bug Fixes (`$8970`):**
  - Fixed the four missing clamp write-backs where clamped X (`-150..+150`) and Y (`-100..+100`) values in `d1` were never written back to `$3b0(a6)` / `$3b2(a6)`.
  - Added smooth X-axis self-centering decay (`asr.w #3` with exact zero tail) when Left/Right are released.

### 2. Decoupled Fixed-Timestep Physics & Smooth High-FPS Rendering
- Locked player physics, fuel/heat/damage, input integration, and frame counter `$58(a6)` to **`STEP_TICKS = 16`** (`_hz_200` `$4ba`, **12.50 Hz** — matching the original 8 MHz ST reference cadence of 13.32 fps / 15.02 ticks/frame).
- Clamps per-frame `dt` to 3 steps max (no spiral of death) and resets cleanly after pause/pit/menu gaps.
- Runs the 3D renderer (`$bd6a`, `$c5e4`, `$fc02`, `$fcee`, `$a3e6`, `$4a16`) on every main-loop iteration with interpolated camera position (`$342/$344/$346(a6)`), 3×3 orientation matrix (`$36e(a6)`), bank angle (`$f6(a6)`), and up to 16 AI / 2P opponent ships (position + bank, teleport-guarded at `|delta| > 512`), restoring exact physics state after rendering.
- **AI `$568c` frame-rate swerve fix (v1.5):** runs the visible AI swerve/collision half of `$568c` once per 12.5 Hz physics step instead of on every render frame (fixing 4.5×-too-fast AI lane-dodging on TT030/Falcon 030).
- **Live-3D Triple-Buffering (v1.5):** lock-free direct-arm 3-buffer swap (`$095ba`, masks `sr=$2700`, arms `$ffff8201/$8203/$820d` directly for the next VBL) paired with the real TOS `_vblqueue` callback (`$0402a`, promotes `tb_shown = tb_armed`), strictly gated to live flight (`$29c(a6)==0`), syncing `pd_scr3` cockpit on enable and mirroring `$0a70c` HUD updates (`LAPS:/ET:/LT:`), with graceful 2-buffer fallback on low RAM. Removes the `$0c164` VBL stall (note: STE Blitter `$11450` A/B tested 14.15 fps vs CPU **16.91 fps**, so CPU `$11450` was kept for pure gains).

### 3. Fast-Atari & 68030 Compatibility
- Patched all 14 24-bit hardware addresses (`8x $00ff8240` -> `$ffff8240`, `6x $00fffa0f` -> `$fffffa0f`) to prevent bus errors on real 32-bit 68030 TT030 and Falcon 030 hardware.
- Added startup ST-Low compatibility video mode setup (`pd_init_video` at `TEXT+$000188`): `Setscreen(-1,-1,0)` on TT030 / ST-Med and VIDEL `VsetScreen(-1,-1,3,mode)` (preserving RGB/VGA/PAL/NTSC) on Falcon 030.
- Leaves Mega STE `$ff8e21` CPU clock / cache registers untouched (user-controlled).
- Replaced `" CRACKED BY STCS  "` on the Race Control panel with `"ENHANCED: DAD PRG "`.

### 4. Hover Tooltips, Pit Launch Hint & Pause Controls Overlay
- **Race Control hover tooltips:** hovering any of the 9 icon buttons shows its name, purpose, and quick usage in the bottom-right black terminal area (with an idle summary of `C/X/Z` Force Field, `R-Shift` Autopilot, and `S`/`Esc` Pause).
- **Tune-Up hover tooltips:** hovering any of the 11 Tune-Up buttons shows a concise 2–3 line description in the empty bay directly below the `OK` button with zero overlap.
- **Pit Garage launch hint:** displays `"PRESS SPACE / TO LAUNCH"` cleanly inside the pit MFD inset on pit entry so players immediately know how to leave the garage.
- **In-game Pause + Controls card (`S` or `Esc`):** pausing during a race stops DMA audio and displays a centered full controls reference card (with live `-/+: MOUSE SENS`, `M: DIRECT/YOKE`, `I: INVERT Y`, and `A: DMA/YM` toggles) over the 3D viewport; pressing `S` or `Esc` resumes cleanly with config auto-saved and the fixed-timestep accumulator reset.

### 5. STE / Amiga Enhanced Audio, Graphics & Bonus Track 6 (v1.1–v1.4)
- **12-bit (4096-color) STE palettes (`AWK/P2..P6.PCC`):** upgraded from 9-bit ST palettes using exact Amiga IFF `CMAP` colors (`ste_nib` bit-order keeps bit 3 ignored on plain ST, so a single asset set works identically on ST and in 4096 colors on STE/Mega STE/Falcon).
- **Smooth 12-bit STE palette fades (`TEXT+$0f8ae`, `$0f928`):** replaced linear nibble stepping (3 VBLs/step with STE bit-3 flicker) with brightness-ordered 16-step LUT fades at 1 VBL/step (preserving both `$f924` and `$f928` entry points).
- **Upgraded title screen — 3-band Timer-B raster split (`AWK/P1.PCC` + `AWK/PS.PCC`, v1.3):**
  - Plain ST, TT030, and Falcon 030 load single-palette 16-color `P1.PCC` (converted from Amiga `LoadScrn32`).
  - STE and Mega STE load **`PS.PCC`** with a real **3-band Timer-B raster split** at scanlines `y=40` (below the `POWERDROME` logo — exact lossless 16-color gradient!) and `y=140` (above the foreground blue racer), using slot-aligned palettes (`patches/p1_raster_pals.s`) to eliminate mid-scanline HBlank flashing, simultaneous 15-VBL 3-band fade-in/out, and full MFP/VBL teardown (`TBCR=00`) before Race Control. Mean RGB error vs. Amiga 32-color `LoadScrn32` drops from **9.24 → 6.90** (`logo: 11.74 → 5.73`).
- **STE / Falcon DMA PCM Audio & 2-Channel Turbine Mixer (`AWK/STE.DAT`, 95.9 KB, v1.5):** 15 mapped Amiga Paula PCM SFX + a seamless **4,096 B** crossfaded Amiga turbine loop (`Sounds[0]`, `wrap_diff=0`) at **12,517 Hz** signed 8-bit mono (`_SND` bit 1 auto-detected; Falcon routes `DMAPLAY -> DAC` via `Devconnect` + bus-error-guarded crossbar + `$ff8935=7` / `$ff8900=$05` / `AER` bit 4).
  - **`DMA` mode (default on STE/Mega STE):** 1-shot Amiga SFX + YM2149 engine hum, STE LMC1992 Microwire mix (`DMA+YM`, 0 dB master, +2 dB bass).
  - **`MIX` mode (default on Falcon 030; selectable on STE/Mega STE via Pause `A`):** Timer-A (`$134`) ping-pong `2×256 B` software mixer blending pitch-tracked Amiga turbine (Ch 0) + overlapping SFX (Ch 1), lowering IPL to `$2300` before mixing so Timer-B (`y=150` split) and IKBD preempt cleanly, muting YM Ch A, and gating `Xbtimer(0)` (`$043fe/$046de`, clearing `$2ae(a6)` so `$0b224` never waits).
- **In-game `y=150` 32-color cockpit Timer-B split (STE/Mega STE, v1.4):** splits each track's 12-bit STE atmosphere (including Track 6 `ESTORICA` copper/indigo twilight) against crisp metallic gunmetal Amiga `COCKPIT` instruments right at scanline `y=150`, with clean MFP/VBL teardown on pit/menu exit and STE-safe linear darkening in `$f9b2`.
- **Fast 68000 Polygon Rasterizer (`pd_fast_poly`, v1.4):** replaces `TEXT+$10f5c` with an `add.w`/`addx.w` + `(a2)` edge-walker (3.4× faster edge walk), 20-chunk unrolled `move.l` middle fill (`24c/16px` vs `56c/16px`), and color-specialized 4-plane `or.w`/`and.w` edge masks — zero self-modifying code, exact 8.8 math.
- **2-Player MIDI / RS-232 Datalink (v1.5):** routes all 14 native BIOS datalink calls through runtime `pd_link_dev` — default `MIDI(3)` (`31,250 baud`, TOS 1.x `Bconin(3)` upper-byte fix) or toggle to `AUX(1)` RS-232 (`19,200 baud`, Atari ST ↔ Amiga null-modem) in Pause (`L`). Verified live across two Hatari instances with stack-safe `pd_link_bconout`.
- **Bonus Track 6 — `ESTORICA` (`AWK/C6.TRK`, 5,789 B) + Persistent Lap Records (v1.5):** restores the Amiga-only 7th track (Location: Vanderbilt, Atmosphere: Oxygen, 1.95 km) with a dedicated native-style 112×84 4bpp mini-map (`tools/build_track6_map.py` → `patches/track6_map.s`, exact `$11450` masked sprite format). `H.DAT` slot 6 is seeded from Amiga `highscores.tab` (`00:22.71 MJP`), displayed by `pd_track_record`, and `pd_hdat_cmp` (`TEXT+$07c70`) treats `0` as unset so the first lap always saves.
- **Falcon 030 & all-machine pit-loop fix (v1.2):** moved `pd_pit_hint` from `TEXT+$0e5f0` (where 17 pit-loop branches target `TEXT+$0e5f4`, landing mid-instruction on `0xf8be` on Falcon 030 and causing a Line-F exit) to `TEXT+$0e5f4` with a `pd_pit_shown` one-shot guard. Audited all remaining hooks and all 51 `Dosound` sites — zero other mid-instruction targets.

## Measured Verification (Hatari — Hardware `$ff8201` Flips)

| Machine | Real Flipped FPS | Physics Rate | Audio / State | Display |
|---|---|---|---|---|
| **Original STE 8 MHz (4 MB, TOS 1.62)** | 13.32 fps | coupled | YM2149 baseline | ST-Low |
| **Plain ST 1 MB (TOS 1.04)** | **12.50 fps** (`50/200vbl`) | locked | `P1.PCC` fallback, YM2149 fallback, `tb=0, has_dma=0, has_jp=0` | ST-Low |
| **Patched STE 8 MHz (4 MB, TOS 1.62)** | **14.00 fps** (`16.00` tunnel peak) | locked (12.5 Hz) | Direct-arm TB (`shown=[0,1,2]`), `PS.PCC` + `y=150` split, 15 SFX + turbine (`DMA` default / `MIX` 48.9 Hz), Pause/Resume verified | 12-bit ST-Low |
| **Patched Mega STE 16 MHz + cache (4 MB, TOS 2.06)** | **12.50 fps** (`50/200vbl`) | locked (12.5 Hz) | Direct-arm TB (`shown=[0,1,2]`), `$ff8e21=$03`, `DMA` default (`MIX` 48.9 Hz selectable) | 12-bit ST-Low |
| **Patched TT030 32 MHz (4 MB, TOS 3.06)** | **60 Hz VBL-capped** (86+ arm/s) | locked (12.5 Hz) | Direct-arm TB (`shown=[0,1,2]`, 8/8 burst frames spotless), `P1.PCC`, `pd_fast_poly`, AI interp + `$568c` fix | ST-Low |
| **Patched Falcon 030 16 MHz (14 MB, TOS 4.02)** | **48.25 fps** (`193/200vbl`, `MIX` live) | locked (12.5 Hz) | Direct-arm TB (`shown=[0,1,2]`, 4/4 burst frames spotless), `MIX` default, crossbar `$ff8930=$0001/$ff8937=$03`, AI interp | VIDEL ST-Low |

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
tools/run_2p.sh [ste|megaste|tt|falcon] [ste|megaste|tt|falcon] # 2P MIDI FIFO link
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
- `Powerdrome_v1.5_patched_<date>.zip` — HD folder (`POWERDROME/`)
- `Powerdrome_v1.5_patched_vhd_<date>.zip` — standalone 8 MB auto-booting `Powerdrome_v1.5.vhd`
- `Powerdrome_v1.5_patched_floppy_<date>.zip` — standard 720 KB (`80×2×9`) `.st` + uncompressed `.msa` + `WRITING_DISKS.TXT` (passes `tools/check_floppy.py`)
