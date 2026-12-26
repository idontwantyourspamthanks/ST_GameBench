#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
GAME_ROOT="$(cd "$HERE/.." && pwd)"
REPO_ROOT="$(cd "$GAME_ROOT/../../.." && pwd)"
VERSION="2.0"
DIST="$GAME_ROOT/dist"
BUILD="$GAME_ROOT/build/game_2mb"

echo "=== Building Super Hang-On 2MB+ Arcade Edition v${VERSION} ==="
python3 "$HERE/shopatch_2mb.py"

mkdir -p "$DIST"

# 1. HD Zip (strict 8.3 uppercase inside SHO2MB\)
HD_ZIP="$DIST/SuperHangOn_Arcade2MB_v${VERSION}_HD.zip"
rm -f "$HD_ZIP"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/SHO2MB"
cp -a "$BUILD/RUNME.TOS" "$BUILD/EDITOR.TOS" "$BUILD/FILES" "$BUILD/COURSES" "$STAGE/SHO2MB/"
python3 -c '
from pathlib import Path
src = Path(r"'"$GAME_ROOT/patches/README_2MB.TXT"'")
dst = Path(r"'"$STAGE/SHO2MB/README.TXT"'")
dst.write_bytes(src.read_text(encoding="ascii").replace("\r\n", "\n").replace("\n", "\r\n").encode("ascii"))
'
(cd "$STAGE" && zip -qr "$HD_ZIP" SHO2MB)
echo "Built $HD_ZIP ($(du -h "$HD_ZIP" | cut -f1))"

# 2. Standalone 8 MB ACSI VHD Zip
python3 "$REPO_ROOT/tools/make_game_vhds.py" super-hang-on-2mb

echo "=== 2MB Packaging complete ==="
ls -lh "$DIST"
