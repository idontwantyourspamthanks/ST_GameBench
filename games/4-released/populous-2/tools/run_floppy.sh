#!/usr/bin/env bash
# Launch Populous II 2 MB floppy build in Hatari (boot disk in Drive A, save disk in Drive B).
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

FLOPPY_ZIP="$(ls -1t "$GAME_DIR"/dist/Populous2_v*_patched_floppy_[0-9]*.zip 2>/dev/null | head -n 1 || true)"
if [[ -z "$FLOPPY_ZIP" || ! -f "$FLOPPY_ZIP" ]]; then
    echo "Missing dist/Populous2_v*_patched_floppy_*.zip — run: $SCRIPT_DIR/package.sh" >&2
    exit 1
fi

FLOPPY_DIR="$GAME_DIR/work/floppy"
BOOT_ST="$FLOPPY_DIR/Populous2_boot.st"
SAVE_ST="$FLOPPY_DIR/Populous2_save.st"
if [[ "$HATARI" != "echo" ]] && [[ ! -f "$BOOT_ST" || "$FLOPPY_ZIP" -nt "$BOOT_ST" ]]; then
    mkdir -p "$FLOPPY_DIR"
    rm -f "$FLOPPY_DIR"/*.st
    unzip -j -qo "$FLOPPY_ZIP" '*.st' -d "$FLOPPY_DIR"
fi

MACHINE="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

COMMON=(
    --disk-a "$BOOT_ST"
    --disk-b "$SAVE_ST"
    --gemdos-drive skip
    --fastfdc yes
    --sound 50066
    --confirm-quit no
)

case "$MACHINE" in
    ste)
        exec "$HATARI" --machine ste --memsize 2048 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    st)
        exec "$HATARI" --machine st --memsize 2048 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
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
        exec "$HATARI" --machine falcon --memsize 14336 --cpuclock 16 --tos "$TOS_DIR/TOS_4_02.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste|st|megaste|tt|falcon] [extra hatari args...]" >&2
        exit 1
        ;;
esac
