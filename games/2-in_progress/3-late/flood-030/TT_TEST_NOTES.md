# Flood 030 `v0.4` — Real TT030 Hardware Test Notes

No physical Atari TT030 is connected to this bench; everything so far has been verified in Hatari v2.6.1 (TOS 3.06, `4+16 MB TT-RAM`, `4 MB` ST-RAM only, and `cache=OFF`) and audited against documented TT030 hardware behaviour. Please run through the checks below on real TT030 hardware and report anything unusual (photos/video of any glitches are hugely helpful).

## Builds to Test

- **Standalone ACSI VHD (preferred):** `dist/Flood030_vhd_v0.4.zip` (`Flood030_v0.4.vhd`, 8 MB FAT16 BGM + `HDDRIVER.SYS`, auto-boots directly from `C:\AUTO\FLO_030.PRG`).
- **Hard-drive folder:** `dist/Flood030_hd_v0.4.zip` (copy `FLOOD030/` to your HD and launch `FLO_030.PRG` from Desktop).
  - `FLO_030.PRG` SHA-256: `16bac60fe4ba858bb37ca90fe65b015508972cd28e467bd328e1c3f0dd5050f4`

## Checklist

### 1. Boot & Memory Configurations
- [ ] **ACSI VHD auto-boot** (`Flood030_v0.4.vhd` on ACSI 0 / ACSI2STM / MiSTer) goes straight into `FLO_030.PRG` without stopping at the GEM Desktop.
- [ ] **HD folder launch** from GEM Desktop (`C:\FLOOD030\FLO_030.PRG`) works cleanly (no missing file errors, no resolution/bomb crash).
- [ ] **With TT-RAM enabled** (if fitted): assets load into TT-RAM while video & DMA stay in ST-RAM.
- [ ] **ST-RAM only** (`4 MB`, TT-RAM disabled): cleanly falls back to ST-RAM with no crashes or audio glitches.
- [ ] **68030 I/D caches ON and OFF** (via Desktop/CPX): boots and runs stably in both settings.

### 2. TT Low 256-Color Video & Palette Stability
- [ ] `EsetShift($0700)` (`TT Low 320×480×256`) centers cleanly on your monitor with solid black top/bottom letterbox borders (no stray pixels or tearing).
- [ ] **`BIG_PIC.` intro** plays 8 frames cleanly and skips immediately on Fire/key.
- [ ] **`TITLE.SC` title screen** displays crisp 32-color artwork, `enhanced by dad_prg 030 v0.4` credit top-left, and the interactive gold menu box with no colour flicker/swap (verifies our TT030 `$ffff8240` → `$ffff8400` aliasing guard).
- [ ] **Gameplay (`BLOCKA`, `BLOCKB`, `BLOCKC`)**: verify sculpted `64×32` stone arches, fluted columns, and riveted drainage pipes scroll smoothly at `0.5×`, tileset palette switching looks clean (`BLOCKB` = emerald, `BLOCKC` = crimson-violet), and white/cyan/gold sparkles stay inside the playfield (not in the black letterbox).
- [ ] **Translucent water & foam**: when water rises over bricks/Quiffy, confirm Bank 3 tinted translucency + shimmering white crest foam look clean with no plane corruption.
- [ ] **`TEMPFILE` High-Score screen**: backdrop stays stable in greyscale + orange splash with chrome/purple high-score text (no flash from ST `pal 4`).
- [ ] **`END_SCRE` ending** (if reached / tested): warm brown earth, rust-red bricks, green weeds, brass-hub steamroller wheel, splatter trail.

### 3. Audio (25,033 Hz Stereo DMA)
- [ ] Title/HSS Amiga music plays cleanly in stereo with no crackle, buzz, stutter, or channel dropout.
- [ ] In-game Amiga 4-channel stereo SFX play cleanly alongside scrolling/gameplay.
- [ ] Music/SFX restart cleanly when moving between Title → Level → High Scores → Title.

### 4. Controls, Performance & Stability
- [ ] **Joystick responsiveness** (IKBD `$14` event mode): crisp movement, jumping, climbing stairs, zero stuck directions or dropped inputs.
- [ ] **Scrolling & frame rate feel**: smooth playfield motion (Hatari measures `~29.4 fps` / `26.5 logic/s` on TT030). Note any slowdown during heavy water/sprite activity.
- [ ] **High-Score name entry**: if you beat the bottom score (`23`), confirm letters/cursor update live on top of the `TEMPFILE` backdrop.
- [ ] **Level-to-level transitions**: no corrupted pixels, stuck keys, or audio hangs.
- [ ] **ST-Low fallback** (optional): temporarily rename `AM_GFX.BIN` and launch `FLO_030.PRG` — confirm clean `320×200×16` fallback (~58 fps interpolated in Hatari).
- [ ] **`F8` live toggle**: switches cleanly in-game between **256-color Deluxe** (`TT Low 320×480×256`) and **Classic ST-Low Fast** (`320×200×16`, ~56.6 fps in Hatari) and back with zero glitches or bombs.
- [ ] **`F9` live audio toggle**: switches cleanly between **25,033 Hz** (`DMA_MODE=$02`) and **50,066 Hz** (`DMA_MODE=$03`) stereo DMA while keeping live notes in tune with no crackle or dropout.
- [ ] **Clean exit**: quitting back to TOS 3.06 GEM Desktop restores the original screen mode and address cleanly (`orig_eshift` + `orig_phys`/`orig_log`), no garbage or bombs.

## What to Note if Anything Goes Wrong
- Exact TT030 config: TOS version (3.06 / 3.0x), ST-RAM / TT-RAM size, accelerator (if any), monitor type (RGB / VGA / TT Mono / adapter), cache state, and storage interface (ACSI / SCSI / ACSI2STM / HDDRIVER version).
- Whether the issue happens on `Flood030_v0.3.vhd`, the `FLOOD030/` HD folder, or both.
- Photo/video of the screen and (if it crashes) the number of bombs.
