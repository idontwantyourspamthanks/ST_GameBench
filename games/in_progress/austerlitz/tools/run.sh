#!/usr/bin/env bash
# Launch Austerlitz (Speedup v2) in Hatari.
# Usage: ./run.sh <ste|st|megaste|orig> [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ ! -x "$HATARI" ]] && [[ "$HATARI" != "echo" ]]; then
    HATARI="$(command -v hatari)"
fi

TARGET="${1:-ste}"
shift || true

MACHINE="$TARGET"
if [[ "$TARGET" == "orig" ]]; then
    MACHINE="ste"
    GAME_SRC="$GAME_DIR/work/files"
else
    python3 "$SCRIPT_DIR/austerlitz_patch.py" build >/dev/null
    GAME_SRC="$GAME_DIR/build"
fi

COMMON=(
    --harddrive "$GAME_SRC"
    --auto "C:\\MEDWAY.PRG"
    --monitor rgb
    --fast-boot yes
    --sound 50066
    --confirm-quit no
)

case "$MACHINE" in
    ste)
        exec "$HATARI" --machine ste --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            "${COMMON[@]}" "$@"
        ;;
    st)
        exec "$HATARI" --machine st --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
            "${COMMON[@]}" "$@"
        ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 2048 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 <ste|st|megaste|orig> [extra hatari args...]" >&2
        exit 1
        ;;
esac
