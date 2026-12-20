#!/usr/bin/env bash
# Launch Chase HQ in Hatari from an auto-booting ACSI/IDE HD image.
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
    VARIANT="orig"
    GAME_SRC="$GAME_DIR/originals/CHASEHQ"
elif [[ -d "$GAME_DIR/build/game" ]]; then
    VARIANT="patched"
    GAME_SRC="$GAME_DIR/build/game"
else
    VARIANT="orig"
    GAME_SRC="$GAME_DIR/originals/CHASEHQ"
fi

HD_IMG="$GAME_DIR/build/play-$VARIANT/hd.img"
if [[ "$HATARI" != "echo" ]]; then
    python3 "$SCRIPT_DIR/chasehq.py" build-hd "$HD_IMG" "$GAME_SRC" >/dev/null
fi

if [[ "$MACHINE" == "falcon" ]]; then
    HD_ARGS=(--ide-master "$HD_IMG")
else
    HD_ARGS=(--acsi "0=$HD_IMG")
fi

COMMON=(
    --gemdos-drive skip
    "${HD_ARGS[@]}"
    --joy1 keys
    --sound 50066
    --confirm-quit no
    --debug-except none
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
            --monitor rgb --mmu true "${COMMON[@]}" "$@"
        ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_4_04.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste|st|megaste|tt|falcon|orig] [extra hatari args...]" >&2
        exit 1
        ;;
esac
