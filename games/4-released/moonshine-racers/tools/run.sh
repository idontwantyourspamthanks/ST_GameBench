#!/usr/bin/env bash
# Launch Moonshine Racers in Hatari (GEMDOS HD drive C:).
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

MACHINE="$TARGET"
if [[ "$TARGET" == "orig" ]]; then
    MACHINE="ste"
    PLAY="$GAME_DIR/build/play-hd-orig"
    if [[ "$HATARI" != "echo" ]]; then
        rm -rf "$PLAY" && mkdir -p "$PLAY"
        cp -r "$GAME_DIR/originals/MOONSHR/." "$PLAY/"
    fi
else
    PLAY="$GAME_DIR/build/play-hd-patched"
    if [[ "$HATARI" != "echo" ]]; then
        rm -rf "$PLAY" && mkdir -p "$PLAY"
        (cd "$GAME_DIR" && python3 "$SCRIPT_DIR/msrpatch.py" build --out "$PLAY" >/dev/null)
    fi
fi

COMMON=(
    --harddrive "$PLAY"
    --auto 'C:\RUNME.TOS'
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
        exec "$HATARI" --machine megaste --memsize 2048 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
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
        echo "Usage: $0 [ste|st|megaste|tt|falcon|orig] [extra hatari args...]" >&2
        exit 1
        ;;
esac
