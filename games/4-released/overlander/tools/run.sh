#!/usr/bin/env bash
# Launch Overlander in Hatari (GEMDOS HD overlay or original STX floppy).
# Usage: ./run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

TARGET="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    TARGET="$1"
    shift
fi

if [[ "$TARGET" == "orig" ]]; then
    if [[ -f "$GAME_DIR/work/extracted/overlander.stx" ]]; then
        IMG="$GAME_DIR/work/extracted/overlander.stx"
    else
        PLAY="$GAME_DIR/build/play-orig"
        IMG="$PLAY/overlander.stx"
        if [[ "$HATARI" != "echo" ]]; then
            mkdir -p "$PLAY"
            unzip -p "$GAME_DIR/originals/overlander_elite.zip" overlander.stx > "$IMG"
        fi
    fi
    exec "$HATARI" --machine st --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
        --monitor rgb --fast-boot yes --gemdos-drive skip --disk-a "$IMG" --fastfdc no \
        --joy1 keys --sound 50066 --confirm-quit no "$@"
fi

if [[ "$HATARI" != "echo" ]]; then
    (cd "$GAME_DIR" && python3 "$SCRIPT_DIR/build_overlander.py" >/dev/null)
fi
DRIVE="$GAME_DIR/work/disk_overlay"

COMMON=(
    --harddrive "$DRIVE"
    --auto 'C:\OVERLAND.PRG'
    --joy1 keys
    --sound 50066
    --confirm-quit no
)

case "$TARGET" in
    ste)
        exec "$HATARI" --machine ste --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    st)
        exec "$HATARI" --machine st --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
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
        echo "Usage: $0 [ste|st|megaste|tt|falcon|orig] [extra hatari args...]" >&2
        exit 1
        ;;
esac
