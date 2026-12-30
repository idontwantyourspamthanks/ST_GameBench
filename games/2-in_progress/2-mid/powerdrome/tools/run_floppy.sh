#!/usr/bin/env bash
# Launch Powerdrome v1.0 720 KB floppy build in Hatari.
# Usage: ./run_floppy.sh [ste|st|megaste|tt|falcon] [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

FLOPPY_ZIP="$(ls -1t "$GAME_DIR"/dist/Powerdrome_v*_floppy_*.zip 2>/dev/null | head -n 1 || true)"
if [[ -z "$FLOPPY_ZIP" || ! -f "$FLOPPY_ZIP" ]]; then
    echo "Missing dist/Powerdrome_v*_floppy_*.zip — run: $SCRIPT_DIR/package.sh" >&2
    exit 1
fi

FLOPPY_DIR="$GAME_DIR/work/floppy"
DISK="$(ls -1t "$FLOPPY_DIR"/Powerdrome_v*.st 2>/dev/null | head -n 1 || true)"
if [[ "$HATARI" != "echo" ]]; then
    mkdir -p "$FLOPPY_DIR"
    if [[ -z "$DISK" || "$FLOPPY_ZIP" -nt "$DISK" ]]; then
        rm -f "$FLOPPY_DIR"/Powerdrome_v*.st
        unzip -qo "$FLOPPY_ZIP" '*.st' -d "$FLOPPY_DIR"
        DISK="$(ls -1t "$FLOPPY_DIR"/Powerdrome_v*.st | head -n 1)"
    fi
elif [[ -z "$DISK" || "$FLOPPY_ZIP" -nt "$DISK" ]]; then
    DISK="$FLOPPY_DIR/$(basename "$(unzip -Z1 "$FLOPPY_ZIP" '*.st' | head -n 1)")"
fi

MACHINE="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

COMMON=(
    --disk-a "$DISK"
    --gemdos-drive skip
    --fastfdc yes
    --sound 50066
    --confirm-quit no
    --debug-except none
)

case "$MACHINE" in
    ste)
        exec "$HATARI" --machine ste --memsize 4096 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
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
        echo "Usage: $0 [ste|st|megaste|tt|falcon] [extra hatari args...]" >&2
        exit 1
        ;;
esac
