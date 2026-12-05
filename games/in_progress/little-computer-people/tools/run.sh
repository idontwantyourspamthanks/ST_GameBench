#!/usr/bin/env bash
# Launch Little Computer People in Hatari.
# Usage: ./run.sh <ste|st|megaste|tt|falcon|orig> [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ ! -x "$HATARI" ]] && [[ "$HATARI" != "echo" ]]; then
    HATARI="$(command -v hatari)"
fi

TARGET="${1:-ste}"
shift || true

MACHINE="$TARGET"
if [[ "$TARGET" == "orig" ]]; then
    MACHINE="ste"
    GAME_SRC="$GAME_DIR/work/extracted"
else
    python3 "$SCRIPT_DIR/lcp_patch.py" "$GAME_DIR/build/LCP.PRG" >/dev/null
    if [[ ! -f "$GAME_DIR/build/CONAN" ]]; then
        cp "$GAME_DIR/work/extracted/CONAN" "$GAME_DIR/build/CONAN"
    fi
    if [[ ! -d "$GAME_DIR/build/DATA" ]]; then
        mkdir -p "$GAME_DIR/build/DATA"
        cp -r "$GAME_DIR/work/extracted/DATA/"* "$GAME_DIR/build/DATA/"
    fi
    GAME_SRC="$GAME_DIR/build"
fi

COMMON=(
    --harddrive "$GAME_SRC"
    --auto "C:\\LCP.PRG"
    --fast-boot yes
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
            --monitor vga --mmu true "${COMMON[@]}" "$@"
        ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_4_04.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 <ste|st|megaste|tt|falcon|orig> [extra hatari args...]" >&2
        exit 1
        ;;
esac
