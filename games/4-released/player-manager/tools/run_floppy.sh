#!/usr/bin/env bash
# Launch Player Manager 2-disk floppy build in Hatari.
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

FLOPPY_ZIP="$(ls -1t "$GAME_DIR"/dist/PlayerManager_v*_disks_*.zip 2>/dev/null | head -n 1 || true)"
if [[ -z "$FLOPPY_ZIP" || ! -f "$FLOPPY_ZIP" ]]; then
    echo "Missing dist/PlayerManager_v*_disks_*.zip — run: python3 $SCRIPT_DIR/mkfloppy.py" >&2
    exit 1
fi

FLOPPY_DIR="$GAME_DIR/work/floppy"
DISK1="$(ls -1t "$FLOPPY_DIR"/*_disk1.st 2>/dev/null | head -n 1 || true)"
DISK2="$(ls -1t "$FLOPPY_DIR"/*_disk2.st 2>/dev/null | head -n 1 || true)"
if [[ "$HATARI" != "echo" ]]; then
    mkdir -p "$FLOPPY_DIR"
    if [[ -z "$DISK1" || "$FLOPPY_ZIP" -nt "$DISK1" ]]; then
        rm -f "$FLOPPY_DIR"/*.st
        unzip -j -qo "$FLOPPY_ZIP" '*.st' -d "$FLOPPY_DIR"
        DISK1="$(ls -1t "$FLOPPY_DIR"/*_disk1.st | head -n 1)"
        DISK2="$(ls -1t "$FLOPPY_DIR"/*_disk2.st | head -n 1)"
    fi
elif [[ -z "$DISK1" || -z "$DISK2" || "$FLOPPY_ZIP" -nt "$DISK1" ]]; then
    DISK1="$FLOPPY_DIR/$(basename "$(unzip -Z1 "$FLOPPY_ZIP" '*_disk1.st' | head -n 1)")"
    DISK2="$FLOPPY_DIR/$(basename "$(unzip -Z1 "$FLOPPY_ZIP" '*_disk2.st' | head -n 1)")"
fi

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
    --debug-except none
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
