#!/usr/bin/env bash
# Build Gods Enhanced v1.1 release packages (HD zip + standalone auto-booting 8 MB VHD zip)
# Output: games/in_progress/gods/dist/
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../../.." && pwd)"
DIST_DIR="$GAME_DIR/dist"
BUILD_GAME="$GAME_DIR/build/game"
VERSION="1.1"
HD_ZIP="$DIST_DIR/Gods_Enhanced_v${VERSION}_HD.zip"

# 1. Rebuild patched START.TOS, GODSPAT.BIN, GODSSFXL.BIN, GODSMUSH.BIN
rm -f "$BUILD_GAME/GODSMUSL.BIN"
python3 - "$SCRIPT_DIR" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import godspatch
godspatch.build()
PY

# 2. Package clean HD zip (C:\GODS\...)
rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/GODS"
for f in "$BUILD_GAME"/*; do
    base="$(basename "$f")"
    cp -a "$f" "$TMP/GODS/$base"
done

cat > "$TMP/GODS/PATCHES.TXT" <<'EOF'
Gods Enhanced v1.1 (enhanced by dad_prg)
========================================

Enhancements (Atari STE / Mega STE, 1 MB+ RAM):
- Tier 2 STE Hardware Scrolling + Blitter Sprite Engine:
  * Locked 25.0 fps smooth scrolling with 25 fps constant-velocity sprite
    interpolation (unlinked 16.67 Hz world tick)
  * Directional look-ahead camera (+/-44 px) + hold Up/Down vertical peek
  * 50 Hz PAL lock (fixes 60 Hz US TOS 2.06 timing on Mega STE)
- Modernized Gameplay & Feel:
  * Instant 0-tick left/right turn-around (eliminates 240 ms pivot freeze)
  * Full mid-air steering, 4-tick coyote time, and 3-tick jump input buffer
  * Arcade enemy hit-flash silhouette + visual micro-recoil
  * More reactive tactical enemy AI (halved bullet-dodge/flank cooldown)
- Amiga DMA Audio (STE / Mega STE):
  * 1 MB STE: Original full-length ST intro music (50 Hz PAL) + full Richard
    Joseph Amiga DMA in-game SFX (4-note trumpet fanfare, 4-note pickup trill,
    12.5 kHz footsteps & ladder steps, untrimmed explosions & bonus drops)
  * 2 MB+ STE / Mega STE: Automatically adds the full 61.44 s Nation 12
    "Into The Wonderful" Amiga DMA intro track (YM2149 muted via LMC1992)
- All 4 Rob Northen Copylock traps neutralized (plain ST + STE/Mega STE)

Requirements:
- Must be launched from a real ACSI/IDE/SCSI hard-disk image with HDDRIVER
  (PP's Gamex loader cannot run from Hatari GEMDOS folder emulation).
- Use the companion Gods_Enhanced_v1.1_VHD.zip for plug-and-play booting on
  Hatari, MiSTer, UltraSatan, or ACSI2STM.
EOF
sed -i 's/$/\r/' "$TMP/GODS/PATCHES.TXT"

(cd "$TMP" && zip -q -9 -r "$HD_ZIP" GODS)
echo "Built $HD_ZIP ($(stat -c%s "$HD_ZIP") bytes)"

# 3. Build standalone auto-booting 8 MB VHD zip
python3 "$BENCH_DIR/tools/make_game_vhds.py" gods
ls -lh "$DIST_DIR"
