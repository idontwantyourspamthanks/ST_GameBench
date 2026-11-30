#!/usr/bin/env bash
# Build Gods Enhanced v1.0 release packages (HD zip + standalone auto-booting 8 MB VHD zip)
# Output: games/in_progress/gods/dist/
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../.." && pwd)"
DIST_DIR="$GAME_DIR/dist"
BUILD_GAME="$GAME_DIR/build/game"
VERSION="1.1"
HD_ZIP="$DIST_DIR/Gods_Enhanced_v${VERSION}_HD.zip"

# 1. Rebuild patched START.TOS, GODSPAT.BIN, GODSSFXL.BIN, GODSMUSL.BIN
python3 - "$SCRIPT_DIR" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import godspatch
godspatch.build()
PY

# 2. Package clean HD zip (C:\GODS\...) excluding unused GODSMUSH.BIN
rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/GODS"
for f in "$BUILD_GAME"/*; do
    base="$(basename "$f")"
    if [[ "$base" == "GODSMUSH.BIN" ]]; then
        continue
    fi
    cp -a "$f" "$TMP/GODS/$base"
done

cat > "$TMP/GODS/PATCHES.TXT" <<'EOF'
Gods Enhanced v1.0 (enhanced by dad_prg)
========================================

Enhancements (Atari STE / Mega STE, 1 MB+ RAM):
- Tier 2 STE Hardware Scrolling + Blitter Sprite Engine:
  * Locked 25.0 fps smooth scrolling with unlinked 16.67 Hz world tick
  * Tighter camera deadzone for improved look-ahead visibility
  * 50 Hz PAL lock (fixes 60 Hz US TOS 2.06 timing on Mega STE)
- Amiga DMA Audio (STE / Mega STE):
  * Nation 12 "Into The Wonderful" DMA intro music (YM2149 muted via LMC1992)
  * Richard Joseph 4-channel Amiga SFX rendered to STE DMA (4-note trumpet
    level-start fanfare, 4-note ascending pickup trill, 12.5 kHz footsteps &
    ladder steps, full untrimmed explosions & metallic bonus drops)
- All 4 Rob Northen Copylock traps neutralized (plain ST + STE/Mega STE)

Requirements:
- Must be launched from a real ACSI/IDE/SCSI hard-disk image with HDDRIVER
  (PP's Gamex loader cannot run from Hatari GEMDOS folder emulation).
- Use the companion Gods_Enhanced_v1.0_VHD.zip for plug-and-play booting on
  Hatari, MiSTer, UltraSatan, or ACSI2STM.
EOF
sed -i 's/$/\r/' "$TMP/GODS/PATCHES.TXT"

(cd "$TMP" && zip -q -9 -r "$HD_ZIP" GODS)
echo "Built $HD_ZIP ($(stat -c%s "$HD_ZIP") bytes)"

# 3. Build standalone auto-booting 8 MB VHD zip
python3 "$BENCH_DIR/tools/make_game_vhds.py" gods
ls -lh "$DIST_DIR"
