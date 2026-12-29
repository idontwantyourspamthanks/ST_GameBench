#!/usr/bin/env bash
# Launch F-19 Stealth Fighter standalone auto-booting VHD in Hatari.
# Usage: ./run_vhd.sh [ste|ste4|st|megaste|tt|falcon] [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

VHD_ZIP="$(ls -1t "$GAME_DIR"/dist/*_[vV][hH][dD]*.zip 2>/dev/null | head -n 1 || true)"
VHD="${VHD:-$GAME_DIR/work/F19StealthFighter.vhd}"
if [[ "$HATARI" != "echo" ]]; then
    if [[ -z "$VHD_ZIP" || ! -f "$VHD_ZIP" ]]; then
        echo "Missing dist/*_vhd*.zip — register f19-stealth-fighter in tools/make_game_vhds.py and run: python3 $BENCH_DIR/tools/make_game_vhds.py f19-stealth-fighter" >&2
        exit 1
    fi
    if [[ ! -f "$VHD" || "$VHD_ZIP" -nt "$VHD" ]]; then
        mkdir -p "$(dirname "$VHD")"
        TMP_DIR="$(mktemp -d)"
        trap 'rm -rf "$TMP_DIR"' EXIT
        unzip -qo "$VHD_ZIP" '*.vhd' -d "$TMP_DIR"
        EXTRACTED="$(ls -1t "$TMP_DIR"/*.vhd | head -n 1)"
        mv -f "$EXTRACTED" "$VHD"
    fi
fi

MACHINE="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

if [[ "$MACHINE" == "falcon" ]]; then
    HD_ARGS=(--ide-master "$VHD")
else
    HD_ARGS=(--acsi "0=$VHD")
fi

COMMON=(
    --gemdos-drive skip
    "${HD_ARGS[@]}"
    --sound 50066
    --confirm-quit no
    --debug-except none
)

case "$MACHINE" in
    ste)
        exec "$HATARI" --machine ste --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    ste4)
        exec "$HATARI" --machine ste --memsize 4096 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    st)
        exec "$HATARI" --machine st --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    tt)
        exec "$HATARI" --machine tt --memsize 4096 --cpuclock 32 --mmu true --tos "$TOS_DIR/TOS_3_06_uk.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 14336 --cpuclock 16 --tos "$TOS_DIR/TOS_4_02.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste|ste4|st|megaste|tt|falcon] [extra hatari args...]" >&2
        exit 1
        ;;
esac
