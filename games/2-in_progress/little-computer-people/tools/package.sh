#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
GAME_DIR="$(cd "$HERE/.." && pwd)"
REPO_ROOT="$(cd "$GAME_DIR/../../.." && pwd)"
VERSION="0.4"

echo "=== 1. Patching LCP.PRG ==="
python3 "$HERE/lcp_patch.py" "$GAME_DIR/build/LCP.PRG"

echo "=== 2. Building HD zip ==="
mkdir -p "$GAME_DIR/dist"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/LCP/DATA"
cp "$GAME_DIR/build/LCP.PRG" "$STAGE/LCP/LCP.PRG"
cp "$GAME_DIR/work/extracted/CONAN" "$STAGE/LCP/CONAN"
cp -r "$GAME_DIR/work/extracted/DATA/"* "$STAGE/LCP/DATA/"

cat > "$STAGE/LCP/README.TXT" <<EOF
Little Computer People (Enhanced v${VERSION})
============================================

Enhancements:
  * VBL timer-mirror optimization (eliminates Super() polling overhead)
  * Auto-booting 720 KB floppy (.st + .msa) and 8 MB ACSI VHD (.vhd)

Launch C:\LCP\LCP.PRG from GEM Desktop (low resolution) or boot directly from
the standalone .vhd / floppy image.
EOF

HD_ZIP="$GAME_DIR/dist/LittleComputerPeople_Enhanced_v${VERSION}_HD.zip"
rm -f "$HD_ZIP"
(cd "$STAGE" && zip -qr "$HD_ZIP" LCP)
echo "Wrote $HD_ZIP"

echo "=== 3. Building & checking 720 KB floppy (.st + .msa) ==="
python3 "$HERE/mkfloppy.py"
FLOPPY_ZIP="$GAME_DIR/dist/LittleComputerPeople_Enhanced_v${VERSION}_Floppy.zip"
python3 "$REPO_ROOT/tools/check_floppy.py" "$FLOPPY_ZIP"

echo "=== 4. Building standalone 8 MB .vhd ==="
python3 "$REPO_ROOT/tools/make_game_vhds.py" little-computer-people

ls -lh "$GAME_DIR/dist/"
