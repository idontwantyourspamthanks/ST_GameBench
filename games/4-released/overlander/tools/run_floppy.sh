#!/usr/bin/env bash
# Launch Overlander floppy image in Hatari.
# Usage: ./run_floppy.sh [st|ste|megaste|tt|falcon] [extra hatari args...]
# Set OVERLANDER_IMG=/path/to/image.st to override the default image.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

MACHINE="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

LATEST_ZIP="$(ls -1t "$GAME_DIR"/dist/Overlander_floppy_*.zip 2>/dev/null | head -n 1 || true)"
FLOPPY_DIR="$GAME_DIR/work/floppy"
if [[ -n "${OVERLANDER_IMG:-}" ]]; then
    IMG="$OVERLANDER_IMG"
elif [[ -n "$LATEST_ZIP" && -f "$LATEST_ZIP" ]]; then
    IMG="$(ls -1t "$FLOPPY_DIR"/*.st 2>/dev/null | head -n 1 || true)"
    if [[ "$HATARI" != "echo" ]]; then
        mkdir -p "$FLOPPY_DIR"
        if [[ -z "$IMG" || "$LATEST_ZIP" -nt "$IMG" ]]; then
            rm -f "$FLOPPY_DIR"/*.st
            unzip -j -qo "$LATEST_ZIP" '*.st' -d "$FLOPPY_DIR"
            IMG="$(ls -1t "$FLOPPY_DIR"/*.st | head -n 1)"
        fi
    elif [[ -z "$IMG" || "$LATEST_ZIP" -nt "$IMG" ]]; then
        IMG="$FLOPPY_DIR/$(basename "$(unzip -Z1 "$LATEST_ZIP" '*.st' | head -n 1)")"
    fi
elif [[ -f "$GAME_DIR/work/extracted/overlander.stx" ]]; then
    IMG="$GAME_DIR/work/extracted/overlander.stx"
elif [[ -f "$GAME_DIR/originals/overlander_elite.zip" ]]; then
    IMG="$FLOPPY_DIR/overlander.stx"
    if [[ "$HATARI" != "echo" ]]; then
        mkdir -p "$FLOPPY_DIR"
        unzip -j -qo "$GAME_DIR/originals/overlander_elite.zip" '*.stx' -d "$FLOPPY_DIR"
        IMG="$(ls -1t "$FLOPPY_DIR"/*.stx | head -n 1)"
    fi
else
    echo "Missing Overlander floppy image in $GAME_DIR" >&2
    exit 1
fi

FASTFDC="yes"
if [[ "$IMG" == *.stx ]]; then
    FASTFDC="no"
fi

COMMON=(
    --disk-a "$IMG"
    --gemdos-drive skip
    --fastfdc "$FASTFDC"
    --joy1 keys
    --sound 50066
    --confirm-quit no
)

case "$MACHINE" in
    st)
        exec "$HATARI" --machine st --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    ste)
        exec "$HATARI" --machine ste --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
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
        exec "$HATARI" --machine falcon --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_4_04.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [st|ste|megaste|tt|falcon] [extra hatari args...]" >&2
        exit 1
        ;;
esac
