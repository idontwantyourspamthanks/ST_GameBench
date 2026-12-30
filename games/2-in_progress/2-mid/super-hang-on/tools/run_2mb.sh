#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
GAME_ROOT="$(cd "$HERE/.." && pwd)"
REPO_ROOT="$(cd "$GAME_ROOT/../../.." && pwd)"
TOS_DIR="$REPO_ROOT/tos"
BUILD_DIR="$GAME_ROOT/build/game_2mb"

TARGET="${1:-ste2}"
if [ $# -gt 0 ]; then shift; fi

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [ "$HATARI" != "echo" ] && [ ! -x "$HATARI" ]; then
    HATARI="$(command -v hatari)"
fi

if [ "$HATARI" != "echo" ] && [ ! -f "$BUILD_DIR/RUNME.TOS" ]; then
    python3 "$HERE/shopatch_2mb.py"
fi

COMMON=(
    --harddrive "$BUILD_DIR"
    --auto 'C:\RUNME.TOS'
    --joy1 keys
    --sound 50066
    --confirm-quit no
    --debug-except none
)

case "$TARGET" in
    ste2)
        exec "$HATARI" --machine ste --memsize 2048 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    ste4)
        exec "$HATARI" --machine ste --memsize 4096 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    st2)
        exec "$HATARI" --machine st --memsize 2048 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 2048 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb --fast-boot no "${COMMON[@]}" "$@"
        ;;
    tt)
        exec "$HATARI" --machine tt --memsize 4096 --cpuclock 32 --mmu true --tos "$TOS_DIR/TOS_3_06_uk.img" \
            --monitor vga --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 14336 --cpuclock 16 --tos "$TOS_DIR/TOS_4_02.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste2|ste4|st2|megaste|tt|falcon] [extra hatari args...]" >&2
        exit 2
        ;;
esac
