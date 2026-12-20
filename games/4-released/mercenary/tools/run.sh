#!/usr/bin/env bash
# Launch Mercenary (Escape From Targ / The Second City) in Hatari.
# Usage: ./run.sh <ste|st|megaste|orig> [1|2|targ|second] [extra hatari args...]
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

AUTO_PRG="C:\\MERC.PRG"
if [[ "$TARGET" == "orig" ]]; then
    AUTO_PRG="C:\\MERC1.PRG"
fi
case "${1:-}" in
    1|targ)
        AUTO_PRG="C:\\MERC1.PRG"
        shift
        ;;
    2|second)
        AUTO_PRG="C:\\SECOND.PRG"
        shift
        ;;
esac

MACHINE="$TARGET"
if [[ "$TARGET" == "orig" ]]; then
    MACHINE="ste"
    if [[ "$HATARI" != "echo" ]] && [[ ! -f "$GAME_DIR/work/extracted/MERC1.PRG" ]]; then
        python3 "$SCRIPT_DIR/merc_patch.py" extract >/dev/null
    fi
    GAME_SRC="$GAME_DIR/work/extracted"
else
    if [[ "$HATARI" != "echo" ]]; then
        python3 "$SCRIPT_DIR/merc_patch.py" build >/dev/null
    fi
    GAME_SRC="$GAME_DIR/build"
fi

COMMON=(
    --harddrive "$GAME_SRC"
    --auto "$AUTO_PRG"
    --fast-boot yes
    --sound 50066
    --confirm-quit no
)

case "$MACHINE" in
    ste)
        exec "$HATARI" --machine ste --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    st)
        exec "$HATARI" --machine st --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 2048 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    tt)
        exec "$HATARI" --machine tt --memsize 4096 --cpuclock 32 --tos "$TOS_DIR/TOS_3_06_uk.img" \
            --monitor vga --mmu true "${COMMON[@]}" "$@"
        ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_4_04.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 <ste|st|megaste|tt|falcon|orig> [1|2|targ|second] [extra hatari args...]" >&2
        exit 1
        ;;
esac
