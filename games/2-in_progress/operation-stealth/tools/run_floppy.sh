#!/usr/bin/env bash
# Launch Operation Stealth STe Enhanced v1.0 4-disk floppy build in Hatari.
# Usage: ./run_floppy.sh [ste|megaste|tt|falcon] [extra hatari args...]
set -euo pipefail
GAME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$(cd "$GAME/../../.." && pwd)"
TOS_DIR="$ROOT/tos"
HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
[[ -x "$HATARI" ]] || HATARI="$(command -v hatari)"

FLOPPY_ZIP="$GAME/dist/OperationStealth_STe_v1.0_Floppy.zip"
if [[ ! -f "$FLOPPY_ZIP" ]]; then
    echo "Missing $FLOPPY_ZIP — run: $GAME/tools/package.sh" >&2
    exit 1
fi

FLOPPY_DIR="$GAME/work/floppy"
DISK1="$FLOPPY_DIR/OpStealth_STe_v1.0_Disk1.st"
if [[ ! -f "$DISK1" || "$FLOPPY_ZIP" -nt "$DISK1" ]]; then
    mkdir -p "$FLOPPY_DIR"
    unzip -qo "$FLOPPY_ZIP" '*.st' -d "$FLOPPY_DIR"
fi

echo "Floppy images extracted in: $FLOPPY_DIR (swap Disk 2-4 via Hatari F12 menu)"

MACHINE="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

COMMON=(
    --disk-a "$DISK1"
    --gemdos-drive skip
    --fastfdc yes
    --sound 50066
    --confirm-quit no
)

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
        exec "$HATARI" --machine falcon --memsize 14336 --tos "$TOS_DIR/TOS_4_02.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste|megaste|tt|falcon] [extra hatari args...]" >&2
        exit 1
        ;;
esac
