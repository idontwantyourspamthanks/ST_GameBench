#!/usr/bin/env bash
# Boot the latest standalone single-game .vhd release from dist/*_vhd*.zip.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

shopt -s nullglob
ZIPS=("$GAME_DIR"/dist/*_vhd*.zip)
if [[ ${#ZIPS[@]} -eq 0 ]]; then
    if [[ "$HATARI" == "echo" ]]; then
        exec "$HATARI" --machine ste --memsize 4096 --cpuclock 8 \
            --tos "$TOS_DIR/TOS_1_62.img" --monitor rgb --fast-boot yes \
            --gemdos-drive skip --acsi 0="<dist/*_vhd*.zip>" \
            --sound 50066 --confirm-quit no --debug-except none "$@"
    fi
    echo "No dist/*_vhd*.zip found in $GAME_DIR/dist/" >&2
    exit 1
fi

ZIP="$(ls -1t "${ZIPS[@]}" | head -n1)"
OUT="$GAME_DIR/build/play-vhd"
rm -rf "$OUT"
mkdir -p "$OUT"
unzip -q -o "$ZIP" -d "$OUT"
VHD="$(find "$OUT" -maxdepth 2 -name '*.vhd' | head -n1)"
if [[ -z "$VHD" ]]; then
    echo "No .vhd found inside $ZIP" >&2
    exit 1
fi

exec "$HATARI" --machine ste --memsize 4096 --cpuclock 8 \
    --tos "$TOS_DIR/TOS_1_62.img" --monitor rgb --fast-boot yes \
    --gemdos-drive skip --acsi "0=$VHD" \
    --sound 50066 --confirm-quit no --debug-except none "$@"
