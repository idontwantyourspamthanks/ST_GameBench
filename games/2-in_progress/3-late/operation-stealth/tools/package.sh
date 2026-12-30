#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$HERE/.." && pwd)"
BENCH="$(cd "$GAME_DIR/../../../.." && pwd)"

REQ_LANG="${1:-all}"
case "$REQ_LANG" in
    all) LANGS=(en fr es it) ;;
    en|fr|es|it) LANGS=("$REQ_LANG") ;;
    *)
        echo "Usage: $0 [en|fr|es|it|all]" >&2
        exit 1
        ;;
esac

echo "=== [1/5] Depacking base DELPHINE.PRG ==="
python3 "$HERE/cine_tools.py"

mkdir -p "$GAME_DIR/dist"

for L in "${LANGS[@]}"; do
    case "$L" in
        en) SFX="";    VHD_SLUG="operation-stealth";    HD_ROOT="$GAME_DIR/build/hd" ;;
        fr) SFX="_FR"; VHD_SLUG="operation-stealth-fr"; HD_ROOT="$GAME_DIR/build/hd_fr" ;;
        es) SFX="_ES"; VHD_SLUG="operation-stealth-es"; HD_ROOT="$GAME_DIR/build/hd_es" ;;
        it) SFX="_IT"; VHD_SLUG="operation-stealth-it"; HD_ROOT="$GAME_DIR/build/hd_it" ;;
    esac
    HD_DIR="$HD_ROOT/OPSTEAL"
    echo "=== [2/5] Copying base data files & building [$L] assets ==="
    mkdir -p "$HD_DIR"
    for f in "$GAME_DIR/originals/OPSTEALE/FILES/"*; do
        bn="$(basename "$f")"
        case "$bn" in
            OSTL|INSTALL.PRG|DELPHINE.FIC) continue ;;
        esac
        cp -f "$f" "$HD_DIR/$bn"
    done
    # Preserve MIDI.OFF (users can rename to MIDI.ON for Roland MT-32 auto-boot)
    python3 "$HERE/build_assets.py" --lang "$L" --out "$HD_DIR"

    echo "=== [3/5] Building patched [$L] OPSTEAL.PRG ==="
    python3 "$HERE/build_prg.py" --lang "$L" --out "$HD_DIR/OPSTEAL.PRG"

    echo "=== [4/5] Packaging [$L] HD zip & standalone VHD zip ==="
    HD_ZIP="$GAME_DIR/dist/OperationStealth_STe_v1.1${SFX}_HD.zip"
    rm -f "$HD_ZIP"
    cp -f "$GAME_DIR/README.txt" "$HD_DIR/README.TXT"
    (cd "$HD_ROOT" && zip -r -q "$HD_ZIP" OPSTEAL/)
    echo "Wrote $HD_ZIP"

    (cd "$BENCH" && python3 tools/make_game_vhds.py "$VHD_SLUG")

    echo "=== [5/5] Building & validating [$L] 4x720 KB floppy set ==="
    python3 "$HERE/mkfloppy.py" --lang "$L"
done

# Clean up superseded v1.0 zips
rm -f "$GAME_DIR"/dist/OperationStealth_STe_v1.0_*.zip

echo "=== Done! Artifacts in $GAME_DIR/dist/ ==="
ls -lh "$GAME_DIR/dist/"
