#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GAMEBENCH="$(cd "$ROOT/../../.." && pwd)"
VERSION="1.4"
DATE="$(date +%Y-%m-%d)"
DIST="$ROOT/dist"
STAGE="$ROOT/build/stage"

echo "=== Building Powerdrome v${VERSION} (${DATE}) ==="
python3 "$ROOT/tools/pdpatch.py" build
python3 "$ROOT/tools/pdpatch.py" verify

mkdir -p "$DIST"
rm -rf "$STAGE"
mkdir -p "$STAGE/POWERDROME/AUTO" "$STAGE/POWERDROME/AWK"
cp "$ROOT/build/game/AUTO/ACTARUS.PRG" "$STAGE/POWERDROME/AUTO/ACTARUS.PRG"
cp "$ROOT/build/game/AWK/"* "$STAGE/POWERDROME/AWK/"
rm -f "$STAGE/POWERDROME/AWK/ACTARUS.PRG"

cat > "$STAGE/POWERDROME/README.TXT" <<'EOF'
Powerdrome v1.4 (enhanced by dad_prg) - Atari ST / STE / Mega STE / TT / Falcon
===============================================================================

Enhancements (v1.4):
  - Amiga-style controls:
      Force Field (centring assist, levels 0-9):
        C = Increase Force Field (0 -> 9)
        X = Decrease Force Field (9 -> 0)
        Z = Toggle Force Field OFF / restore previous level
        (Levels 7-9 trade top speed for stability; lower for pit entry.)
      Autopilot:
        Right Shift (while Force Field > 0) = Auto-steer along track centerline
        (Player retains throttle, braking, and afterburner control.)
      Afterburners (above 4th speed mark):
        Mouse mode:    Hold Left + Right mouse buttons together (or Left Shift)
        Joystick mode: Hold Fire alone without Up/Down (or Left Shift)
        (Right Shift is reserved for Autopilot and never triggers afterburners.)
      Pitch Lock:
        Y = Toggle Pitch Lock (mutually exclusive with Force Field)
      Mouse Mode & Sensitivity (Direct default, or classic Yoke):
        Direct Mouse mode consumes exact deltas per physics step (Midwinter-style,
        zero yoke drift or wall-bounce snapback). Toggle in Pause menu (M).
        5 sensitivity levels (1=0.25x .. 3=1.00x default .. 5=2.00x):
        Click Mouse icon on Race Control (while in Mouse mode) to cycle 1-5
        In-game or while paused: - / [ decrease, + / = / ] increase
      Pitch Y-Invert (mouse & joystick):
        Toggle live inside Pause menu (I: ON/OFF).
      Audio Toggle (DMA / YM2149):
        Toggle live inside Pause menu (A: DMA/YM) on STE/Mega STE/TT/Falcon.
      Persistent Config (AWK\PD.CFG):
        Mouse sensitivity, Direct/Yoke mode, Y-invert, and Audio mode auto-save
        to disk and reload on cold boot (ignored gracefully on read-only media).
  - Joystick bug fixes:
      Fixed missing clamp write-backs on X (-150..+150) and Y (-100..+100).
      Added smooth X-axis self-centering decay when Left/Right are released.
  - Hover Tooltips, Pit Hint & Pause Controls Overlay:
      Race Control & Tune-Up hover tooltips explain every button in-place.
      Pit Garage displays "PRESS SPACE / TO LAUNCH".
      S or Esc pauses during a race and shows a centered controls card with
      live -/+ Mouse Sens, M Direct/Yoke, I Invert Y, and A DMA/YM toggles.
  - STE / Amiga Enhanced Audio & Graphics (auto-detected, plain ST safe):
      12-bit (4096-color) STE palettes from Amiga artwork (P2..P6.PCC).
      Smooth 16-step brightness-ordered 12-bit STE palette fades.
      Upgraded title screen: P1.PCC (plain ST/TT/Falcon) plus PS.PCC (STE and
      Mega STE 3-band Timer-B raster split at y=40, y=140 with slot-aligned
      palettes for near-lossless 32-color Amiga LoadScrn32 and clean fade-out).
      In-game y=150 32-color Timer-B cockpit split (STE/Mega STE): pairs each
      track's 12-bit STE atmosphere (incl. ESTORICA twilight) with crisp metallic
      Amiga COCKPIT gunmetal instruments, with STE-safe linear darkening ($f9b2).
      STE/TT/Falcon DMA PCM SFX (AWK\STE.DAT, 91.9 KB, 15 Amiga samples @
      12,517 Hz — maps $2dca x7, $2d88, $34d4, unclipped 1.35s Thunder; YM2149
      fallback on plain ST) + STE LMC1992 Microwire mix (DMA+YM, +2dB bass).
  - Fast 68000 Polygon Rasterizer (pd_fast_poly):
      add.w/addx.w edge-walker + 20-chunk unrolled register-pair span fill +
      color-specialized 4-plane or.w/and.w edge masks (+3.8% STE, +10.6% TT030,
      +11.9% Falcon 030, zero self-modifying code, pixel-exact 8.8 math).
  - 2-Player MIDI Datalink (31,250 baud):
      Redirects all 14 native BIOS AUX(1) datalink calls to MIDI(3) with
      TOS 1.x Bconin(3) upper-byte fix (pd_midi_bconin). Works across any mix
      of ST/STE/Mega STE/TT/Falcon via standard MIDI cables (or tools/run_2p.sh).
  - Bonus Track 6 (ESTORICA):
      Includes the Amiga-only 7th track (AWK\C6.TRK) with dedicated native-style
      112x84 4bpp mini-map, selectable by cycling Tracks (0-6) on Race Control.
  - Falcon 030 & all-machine pit-loop fix:
      Moved pit-hint hook from TEXT+$0e5f0 to TEXT+$0e5f4 so 17 pit-loop branches
      no longer jump mid-instruction (fixed Line-F exit on Falcon 030).
  - Decoupled physics & smooth high-FPS rendering:
      Physics locked to 12.50 Hz (exact 8 MHz ST world speed, 1x on all CPUs).
      3D rendering runs at full native frame rate with smooth camera/matrix/bank
      interpolation (up to ~48 fps on Falcon 030, ~59 fps on TT030).
  - Fast-Atari compatibility:
      Fixed 14 24-bit I/O addresses ($00ff8240/$00fffa0f -> $ffff8240/$fffffa0f)
      for real 32-bit 68030 TT030 / Falcon 030 compatibility.
      Automatic ST-Low video mode selection on TT030 and Falcon 030 (RGB/VGA).
  - Replaced crack banner with discreet "ENHANCED: DAD PRG" credit.

Installation (HD):
  Copy AUTO\ and AWK\ to the root of a bootable drive (or mount the standalone
  Powerdrome_v1.4.vhd image).
EOF

# 1. HD zip
HD_ZIP="$DIST/Powerdrome_v${VERSION}_patched_${DATE}.zip"
rm -f "$HD_ZIP"
(cd "$STAGE" && zip -qr "$HD_ZIP" POWERDROME)
echo "Created $HD_ZIP"

# 2. Standalone 8 MB auto-booting VHD zip
python3 "$GAMEBENCH/tools/make_game_vhds.py" powerdrome --date "$DATE"

# 3. Standard 720 KB (80x2x9) floppy zip (.st + uncompressed .msa + WRITING_DISKS.TXT)
FL_STAGE="$ROOT/build/floppy"
rm -rf "$FL_STAGE"
python3 "$ROOT/tools/mkfloppy.py" "$ROOT/build/game" "$FL_STAGE" "Powerdrome_v${VERSION}"

cat > "$FL_STAGE/WRITING_DISKS.TXT" <<'EOF'
Powerdrome v1.4 (enhanced by dad_prg) - Floppy Disk Writing Guide
=================================================================

Files in this archive:
  Powerdrome_v1.4.st    737,280 bytes  Standard DD 720 KB (80 tracks x 2 sides x 9 sectors/track)
  Powerdrome_v1.4.msa   Uncompressed MSA image (explicit 80 x 2 x 9 geometry)

Media:
  Use a standard 720 KB Double-Density (DD) 3.5" floppy disk (not 1.44 MB HD).
  Auto-boots from C:\AUTO\ or A:\AUTO\ via AUTO\ACTARUS.PRG.

Writing instructions:
  Atari ST (real hardware):
    Use JayMSA or MSA Converter to write Powerdrome_v1.4.msa to a DD disk.

  PC / Windows / DOS:
    FloImg:   Write Powerdrome_v1.4.st or Powerdrome_v1.4.msa as 720 KB (80x2x9).
    Makedisk: makedisk /write Powerdrome_v1.4.st

  Greaseweazle (USB floppy controller):
    gw write --format=atarist.720 Powerdrome_v1.4.st

  Gotek / FlashFloppy / HxC:
    Copy Powerdrome_v1.4.st (or .msa) directly to the USB stick / SD card.

Notes:
  - Standard 80-track geometry (compatible with all SF354/SF314/STE/Mega STE/TT/Falcon drives).
  - Valid FAT12 BPB, non-$1234 boot checksum (pure GEMDOS AUTO\ disk), TOS serial "PD1".
EOF

FL_ZIP="$DIST/Powerdrome_v${VERSION}_patched_floppy_${DATE}.zip"
rm -f "$FL_ZIP"
(cd "$FL_STAGE" && zip -qr "$FL_ZIP" "Powerdrome_v${VERSION}.st" "Powerdrome_v${VERSION}.msa" "WRITING_DISKS.TXT")
echo "Created $FL_ZIP"

# Automated floppy gate
python3 "$GAMEBENCH/tools/check_floppy.py" "$FL_ZIP"

echo "=== Packaging complete! ==="
ls -lh "$DIST"
