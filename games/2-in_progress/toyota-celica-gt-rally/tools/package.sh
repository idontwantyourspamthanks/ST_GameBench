#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
GAME_ROOT="$(cd "$HERE/.." && pwd)"
REPO_ROOT="$(cd "$GAME_ROOT/../../.." && pwd)"
VERSION="1.0"
DIST="$GAME_ROOT/dist"
BUILD="$GAME_ROOT/build/game"

echo "=== Building Toyota Celica GT Rally Enhanced v${VERSION} ==="
python3 "$HERE/celicapatch.py"

mkdir -p "$DIST"

# 1. HD Zip
HD_ZIP="$DIST/ToyotaCelicaGTRally_Enhanced_v${VERSION}_HD.zip"
rm -f "$HD_ZIP"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/CELICA"
cp -a "$BUILD/RUNME.TOS" "$BUILD/FILES" "$STAGE/CELICA/"
cp "$GAME_ROOT/patches/README_HD.TXT" "$STAGE/CELICA/README.TXT"
(cd "$STAGE" && zip -qr "$HD_ZIP" CELICA)
echo "Built $HD_ZIP ($(du -h "$HD_ZIP" | cut -f1))"

# 2. Standalone 8 MB ACSI VHD Zip
python3 "$REPO_ROOT/tools/make_game_vhds.py" toyota-celica-gt-rally

# 3. Standard 720 KB (80x2x9) Floppy Zip (.st + .msa + WRITING_DISKS.TXT) + gate check
python3 "$HERE/mkfloppy.py"
FL_ZIP="$DIST/ToyotaCelicaGTRally_Enhanced_v${VERSION}_Floppy.zip"
python3 "$REPO_ROOT/tools/check_floppy.py" "$FL_ZIP"

echo "=== Packaging complete ==="
ls -lh "$DIST"
