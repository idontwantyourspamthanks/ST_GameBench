#!/usr/bin/env bash
# Run Dungeon Master Enhanced (DMHAGA base) in Hatari from a GEMDOS drive C:.
# Usage: run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]
#   ste      build copy (patched once built), STE 1 MB, TOS 1.62 (default)
#   megaste  Mega STE 2 MB, 16 MHz, TOS 2.06
#   st       STfm 1 MB, TOS 1.04
#   tt       TT030 4 MB, 32 MHz, TOS 3.06, VGA monitor, --mmu true
#   falcon   Falcon 030 4 MB, 16 MHz, TOS 4.04, RGB monitor
#   orig     pristine originals/DMHAGA copy, STE 1 MB, TOS 1.62
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TOS_DIR="$(cd "$GAME_DIR/../../../.." && pwd)/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

MACHINE="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

ORIG_DIR="$GAME_DIR/originals/DMHAGA"
BUILD_HD="$GAME_DIR/build/hd"

if [[ "$MACHINE" == "orig" ]]; then
    if [[ "$HATARI" != "echo" ]]; then
        TMP="$(mktemp -d /tmp/dm_orig.XXXXXX)"
        trap 'rm -rf "$TMP"' EXIT
        cp -r "$ORIG_DIR/." "$TMP/"
    else
        TMP="$ORIG_DIR"
    fi
    exec "$HATARI" --machine ste --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
        --monitor rgb --fast-boot yes --harddrive "$TMP" --auto 'C:\RUNME.TOS' --sound 50066 --confirm-quit no "$@"
fi

if [[ "$HATARI" != "echo" ]]; then
    if [[ -f "$SCRIPT_DIR/build_hd.py" ]]; then
        python3 "$SCRIPT_DIR/build_hd.py"
    else
        rm -rf "$BUILD_HD"
        mkdir -p "$BUILD_HD"
        cp -r "$ORIG_DIR/." "$BUILD_HD/"
    fi
fi

COMMON=(--harddrive "$BUILD_HD" --auto 'C:\RUNME.TOS' --sound 50066 --confirm-quit no --debug-except none)

case "$MACHINE" in
    ste)
        exec "$HATARI" --machine ste --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@" ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 2048 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb --fast-boot no "${COMMON[@]}" "$@" ;;
    st)
        exec "$HATARI" --machine st --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@" ;;
    tt)
        exec "$HATARI" --machine tt --memsize 4096 --cpuclock 32 --tos "$TOS_DIR/TOS_3_06_uk.img" \
            --monitor vga --mmu true --fast-boot no "${COMMON[@]}" "$@" ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_4_04.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@" ;;
    *)
        echo "Usage: $0 [ste|st|megaste|tt|falcon|orig] [extra hatari args...]" >&2
        exit 2 ;;
esac
