#!/usr/bin/env bash
# Run Dungeon Master Enhanced from standalone bootable ACSI .vhd (no GEMDOS drive).
# Usage: run_vhd.sh [ste|ste4|megaste|st|tt] [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TOS_DIR="$(cd "$GAME_DIR/../../../.." && pwd)/tos"
VHD="$GAME_DIR/build/DungeonMaster_v2.0.vhd"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

MACHINE="ste4"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

if [[ "$HATARI" != "echo" && ! -f "$VHD" ]]; then
    echo "Missing $VHD — run tools/verify_phase5.py (or build the VHD) first." >&2
    exit 1
fi

COMMON=(--gemdos-drive skip --acsi "0=$VHD" --fast-boot no --sound 50066 --confirm-quit no --debug-except none)

case "$MACHINE" in
    ste4)
        exec "$HATARI" --machine ste --memsize 4096 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb "${COMMON[@]}" "$@" ;;
    ste)
        exec "$HATARI" --machine ste --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb "${COMMON[@]}" "$@" ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 2048 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb "${COMMON[@]}" "$@" ;;
    st)
        exec "$HATARI" --machine st --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
            --monitor rgb "${COMMON[@]}" "$@" ;;
    tt)
        exec "$HATARI" --machine tt --memsize 4096 --cpuclock 32 --tos "$TOS_DIR/TOS_3_06_uk.img" \
            --monitor vga --mmu true "${COMMON[@]}" "$@" ;;
    *)
        echo "Usage: $0 [ste4|ste|megaste|st|tt] [extra hatari args...]" >&2
        exit 2 ;;
esac
