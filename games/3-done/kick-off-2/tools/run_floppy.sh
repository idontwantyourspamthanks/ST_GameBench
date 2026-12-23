#!/usr/bin/env bash
# Launch Kick Off 2 floppy build in Hatari.
# Usage: ./run_floppy.sh [1mb|ste|st|megaste|tt|falcon] [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

EDITION=Enhanced
RAM=2048
if [[ ${1:-} == 1mb ]]; then
    EDITION=1MB
    RAM=1024
    shift
fi
if [[ -z ${FLOPPY_ZIP:-} ]]; then
    FLOPPY_ZIP="$(find "$GAME_DIR/dist" -name "KickOff2_${EDITION}_v*_Floppy.zip" | sed "s/_Floppy.zip$//" | sort -V | tail -n 1)"
    if [[ -n "$FLOPPY_ZIP" ]]; then FLOPPY_ZIP+=_Floppy.zip; fi
fi
if [[ ! -f "$FLOPPY_ZIP" ]]; then
    echo "Missing $EDITION floppy. Set FLOPPY_ZIP to the archive path." >&2
    exit 1
fi

FLOPPY_DIR="$GAME_DIR/work/floppy/$(basename "$FLOPPY_ZIP" .zip)"
DISK="$FLOPPY_DIR/$(basename "$(unzip -Z1 "$FLOPPY_ZIP" '*.st')")"
if [[ "$HATARI" != echo && ( ! -f "$DISK" || "$FLOPPY_ZIP" -nt "$DISK" ) ]]; then
    mkdir -p "$FLOPPY_DIR"
    unzip -j -qo "$FLOPPY_ZIP" '*.st' -d "$FLOPPY_DIR"
fi

MACHINE="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

COMMON=(
    --disk-a "$DISK"
    --harddrive none
    --gemdos-drive skip
    --fastfdc yes
    --joy1 keys
    --sound 50066
    --confirm-quit no
    --debug-except none
)

case "$MACHINE" in
    ste)
        exec "$HATARI" --machine ste --memsize "$RAM" --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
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
        exec "$HATARI" --machine falcon --memsize 14336 --cpuclock 16 --tos "$TOS_DIR/TOS_4_02.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [1mb|ste|st|megaste|tt|falcon] [extra hatari args...]" >&2
        exit 1
        ;;
esac
