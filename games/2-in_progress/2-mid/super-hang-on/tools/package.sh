#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
GAME_ROOT="$(cd "$HERE/.." && pwd)"
REPO_ROOT="$(cd "$GAME_ROOT/../../.." && pwd)"
VERSION="1.1"
DIST="$GAME_ROOT/dist"
BUILD="$GAME_ROOT/build/game"

echo "=== Building Super Hang-On Enhanced v${VERSION} ==="
python3 "$HERE/shopatch.py"

mkdir -p "$DIST"

# 1. HD Zip
HD_ZIP="$DIST/SuperHangOn_Enhanced_v${VERSION}_HD.zip"
rm -f "$HD_ZIP"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/SHO"
cp -a "$BUILD/RUNME.TOS" "$BUILD/EDITOR.TOS" "$BUILD/FILES" "$BUILD/COURSES" "$STAGE/SHO/"
python3 -c '
from pathlib import Path
src = Path(r"'"$GAME_ROOT/patches/README_HD.TXT"'")
dst = Path(r"'"$STAGE/SHO/README.TXT"'")
dst.write_bytes(src.read_text(encoding="ascii").replace("\r\n", "\n").replace("\n", "\r\n").encode("ascii"))
'
(cd "$STAGE" && zip -qr "$HD_ZIP" SHO)
echo "Built $HD_ZIP ($(du -h "$HD_ZIP" | cut -f1))"

# 2. Standalone 8 MB ACSI VHD Zip
python3 "$REPO_ROOT/tools/make_game_vhds.py" super-hang-on

# 3. 800 KB (80x2x10) Game Floppy Zip + gate check
python3 "$HERE/mkfloppy.py"
FL_ZIP="$DIST/SuperHangOn_Enhanced_v${VERSION}_Floppy.zip"
python3 "$REPO_ROOT/tools/check_floppy.py" "$FL_ZIP"

echo "=== Packaging complete ==="
ls -lh "$DIST"
