#!/usr/bin/env bash
# Launch Operation Stealth STe Enhanced v1.0 standalone auto-booting VHD in Hatari.
# Usage: ./run_vhd.sh [ste|ste4|megaste|falcon] [extra hatari args...]
set -euo pipefail
GAME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$(cd "$GAME/../../.." && pwd)"
TOS_DIR="$ROOT/tos"
HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
[[ -x "$HATARI" ]] || HATARI="$(command -v hatari)"

VHD_ZIP="$GAME/dist/OperationStealth_STe_v1.0_VHD.zip"
if [[ ! -f "$VHD_ZIP" ]]; then
    echo "Missing $VHD_ZIP — run: python3 $ROOT/tools/make_game_vhds.py operation-stealth" >&2
    exit 1
fi

VHD="${VHD:-$GAME/work/OperationStealth_STe_v1.0.vhd}"
if [[ ! -f "$VHD" || "$VHD_ZIP" -nt "$VHD" ]]; then
    mkdir -p "$(dirname "$VHD")"
    unzip -qo "$VHD_ZIP" '*.vhd' -d "$(dirname "$VHD")"
    EXTRACTED="$(ls -1t "$(dirname "$VHD")"/*.vhd | head -n 1)"
    [[ "$EXTRACTED" == "$VHD" ]] || mv -f "$EXTRACTED" "$VHD"
fi

MACHINE="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

COMMON=(
    --gemdos-drive skip
    --acsi "0=$VHD"
    --sound 50066
    --confirm-quit no
)

case "$MACHINE" in
    ste)
        exec "$HATARI" --machine ste --memsize 1024 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    ste4)
        exec "$HATARI" --machine ste --memsize 4096 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 2048 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 14336 --tos "$TOS_DIR/TOS_4_02.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste|ste4|megaste|falcon] [extra hatari args...]" >&2
        exit 1
        ;;
esac
