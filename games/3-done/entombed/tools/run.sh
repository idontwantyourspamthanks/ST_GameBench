#!/usr/bin/env bash
# Launch Entombed (STe Enhanced) in Hatari.
# Usage: ./run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]
# Controls: Arrow keys + Right Ctrl (Joystick 1), H = toggle 50/60 Hz, P = pause, 0-9 = hourglass delay.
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

OVERLAY_DIR="$GAME_DIR/work/disk_overlay"
ORIG_DIR="$GAME_DIR/work/extracted/disk/SIDE_2/ENTOMBED"

MACHINE="$TARGET"
if [[ "$TARGET" == "orig" ]]; then
    if [[ "$HATARI" != "echo" ]] && [[ ! -f "$ORIG_DIR/ENTOMBED.PRG" ]]; then
        python3 "$SCRIPT_DIR/unpack_entombed.py" >/dev/null
    fi
    DRIVE="$ORIG_DIR"
    MACHINE="ste"
else
    if [[ "$HATARI" != "echo" ]] && [[ ! -f "$OVERLAY_DIR/ENTOMBED.PRG" ]]; then
        python3 "$SCRIPT_DIR/build_entombed.py"
    fi
    DRIVE="$OVERLAY_DIR"
fi

if [[ "$MACHINE" == "st" || "$MACHINE" == "tt" ]]; then
    echo "note: Entombed Enhanced requires Atari STE / Mega STE hardware (scrolling, Blitter, DMA audio)." >&2
fi

COMMON=(
    --harddrive "$DRIVE"
    --auto 'C:\ENTOMBED.PRG'
    --joy1 keys
    --sound 50066
    --confirm-quit no
)

case "$MACHINE" in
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
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 14336 --cpuclock 16 --tos "$TOS_DIR/TOS_4_02.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste|st|megaste|tt|falcon|orig] [extra hatari args...]" >&2
        exit 1
        ;;
esac
