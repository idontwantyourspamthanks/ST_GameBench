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

if [ ! -f "$BUILD_DIR/RUNME.TOS" ]; then
    python3 "$HERE/shopatch_2mb.py"
fi

case "$TARGET" in
    ste2)
        exec "$HATARI" --machine ste --memsize 2 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot on --sound ym --cpu-exact off \
            --harddrive "$BUILD_DIR" --auto "C:\\RUNME.TOS" "$@"
        ;;
    ste4)
        exec "$HATARI" --machine ste --memsize 4 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot on --sound ym --cpu-exact off \
            --harddrive "$BUILD_DIR" --auto "C:\\RUNME.TOS" "$@"
        ;;
    st2)
        exec "$HATARI" --machine st --memsize 2 --tos "$TOS_DIR/TOS_1_04.img" \
            --monitor rgb --fast-boot on --sound ym --cpu-exact off \
            --harddrive "$BUILD_DIR" --auto "C:\\RUNME.TOS" "$@"
        ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 2 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb --fast-boot on --sound ym --cpu-exact off \
            --harddrive "$BUILD_DIR" --auto "C:\\RUNME.TOS" "$@"
        ;;
    tt)
        exec "$HATARI" --machine tt --memsize 4 --tos "$TOS_DIR/TOS_3_06_uk.img" \
            --monitor vga --mmu true --fast-boot on --sound ym --cpu-exact off \
            --harddrive "$BUILD_DIR" --auto "C:\\RUNME.TOS" "$@"
        ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 14 --tos "$TOS_DIR/TOS_4_02.img" \
            --monitor rgb --fast-boot on --sound ym --cpu-exact off \
            --harddrive "$BUILD_DIR" --auto "C:\\RUNME.TOS" "$@"
        ;;
    *)
        echo "Usage: $0 [ste2|ste4|st2|megaste|tt|falcon] [extra hatari args...]" >&2
        exit 2
        ;;
esac
