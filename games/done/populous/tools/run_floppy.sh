#!/usr/bin/env bash
# Launch Populous v1.1 floppy build in Hatari.
# Usage: ./run_floppy.sh [ste|megaste|tt|falcon] [extra hatari args...]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
GAME="$ROOT/games/done/populous"
TOS_DIR="$ROOT/tos"
HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
[[ -x "$HATARI" ]] || HATARI="$(command -v hatari)"

BOOT_ST="$GAME/build/dist_floppy/Populous_boot.st"
SAVE_ST="$GAME/build/dist_floppy/Populous_save.st"
if [[ ! -f "$BOOT_ST" ]]; then
    echo "Missing $BOOT_ST — run: $GAME/tools/package.sh" >&2
    exit 1
fi

MACHINE="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

COMMON=(
    --disk-a "$BOOT_ST"
    --fastfdc yes
    --sound 50066
    --confirm-quit no
)
[[ -f "$SAVE_ST" ]] && COMMON+=(--disk-b "$SAVE_ST")

case "$MACHINE" in
    ste)
        exec "$HATARI" --machine ste --memsize 1024 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 2048 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb --fast-boot no "${COMMON[@]}" "$@"
        ;;
    tt)
        exec "$HATARI" --machine tt --memsize 4096 --mmu true --tos "$TOS_DIR/TOS_3_06_uk.img" \
            --monitor vga --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 4096 --tos "$TOS_DIR/TOS_4_04.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste|megaste|tt|falcon] [extra hatari args...]" >&2
        exit 1
        ;;
esac
