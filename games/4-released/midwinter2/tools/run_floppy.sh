#!/usr/bin/env bash
# Launch Midwinter 2 4-disk floppy build in Hatari.
# Usage: ./run_floppy.sh [ste|st|megaste|tt|falcon] [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

FLOPPY_ZIP="$(ls -1t "$GAME_DIR"/dist/Midwinter2_v*_patched_floppies_*.zip 2>/dev/null | head -n 1 || true)"
if [[ -z "$FLOPPY_ZIP" || ! -f "$FLOPPY_ZIP" ]]; then
    echo "Missing dist/Midwinter2_v*_patched_floppies_*.zip — run: $SCRIPT_DIR/package.sh" >&2
    exit 1
fi

FLOPPY_DIR="$GAME_DIR/work/floppy"
DISK1="$FLOPPY_DIR/FFA_boot.st"
DISK2="$FLOPPY_DIR/FFB_graphics.st"
if [[ "$HATARI" != "echo" ]] && [[ ! -f "$DISK1" || "$FLOPPY_ZIP" -nt "$DISK1" ]]; then
    mkdir -p "$FLOPPY_DIR"
    rm -f "$FLOPPY_DIR"/*.st
    unzip -j -qo "$FLOPPY_ZIP" '*.st' -d "$FLOPPY_DIR"
fi

echo "Floppy images in: $FLOPPY_DIR (swap FFC_missions.st / FFD_campaign_blank.st via Hatari F12 menu)" >&2

MACHINE="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

COMMON=(
    --disk-a "$DISK1"
    --disk-b "$DISK2"
    --gemdos-drive skip
    --fastfdc yes
    --joy1 keys
    --sound 50066
    --confirm-quit no
)

case "$MACHINE" in
    ste)
        exec "$HATARI" --machine ste --memsize 2048 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    st)
        exec "$HATARI" --machine st --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb --fast-boot no "${COMMON[@]}" "$@"
        ;;
    tt)
        exec "$HATARI" --machine tt --memsize 4096 --cpuclock 32 --mmu true --tos "$TOS_DIR/TOS_3_06_uk.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_4_04.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste|st|megaste|tt|falcon] [extra hatari args...]" >&2
        exit 1
        ;;
esac
