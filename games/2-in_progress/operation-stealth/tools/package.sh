#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$HERE/.." && pwd)"
BENCH="$(cd "$GAME_DIR/../../.." && pwd)"

echo "=== [1/5] Depacking base DELPHINE.PRG ==="
python3 "$HERE/cine_tools.py"

echo "=== [2/5] Copying base data files & building patched assets ==="
HD_DIR="$GAME_DIR/build/hd/OPSTEAL"
mkdir -p "$HD_DIR"
for f in "$GAME_DIR/originals/OPSTEALE/FILES/"*; do
    bn="$(basename "$f")"
    case "$bn" in
        OSTL|INSTALL.PRG|DELPHINE.FIC) continue ;;
    esac
    cp -f "$f" "$HD_DIR/$bn"
done
rm -f "$HD_DIR/MIDI.OFF" "$HD_DIR/MIDI.ON"
python3 "$HERE/build_assets.py"

echo "=== [3/5] Building patched OPSTEAL.PRG ==="
python3 "$HERE/build_prg.py"

echo "=== [4/5] Packaging HD zip & standalone VHD zip ==="
mkdir -p "$GAME_DIR/dist"
HD_ZIP="$GAME_DIR/dist/OperationStealth_STe_v1.0_HD.zip"
rm -f "$HD_ZIP"
cp -f "$GAME_DIR/README.txt" "$HD_DIR/README.TXT"
(cd "$GAME_DIR/build/hd" && zip -r -q "$HD_ZIP" OPSTEAL/)
echo "Wrote $HD_ZIP"

(cd "$BENCH" && python3 tools/make_game_vhds.py operation-stealth)

echo "=== [5/5] Building & validating 4x720 KB floppy set ==="
python3 "$HERE/mkfloppy.py"

echo "=== Done! Artifacts in $GAME_DIR/dist/ ==="
ls -lh "$GAME_DIR/dist/"
