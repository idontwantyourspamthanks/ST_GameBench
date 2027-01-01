#!/usr/bin/env bash
# Run Mega Lo Mania in Hatari from a GEMDOS drive C: (C:\MLM.PRG).
# Usage: run.sh [ste|megaste|st|tt|falcon|orig] [extra hatari args...]
#   ste      patched build, STE 1 MB, TOS 1.62 (default)
#   megaste  patched build, Mega STE 2 MB, 16 MHz, TOS 2.06
#   st       patched build, STfm 1 MB, TOS 1.04 (Hatari's GEMDOS drive needs TOS >= 1.04)
#   tt       patched build, TT 4 MB, 32 MHz, TOS 3.06, VGA monitor
#   falcon   patched build, Falcon 4 MB, 16 MHz, TOS 4.04, RGB monitor (add --monitor vga for VGA)
#   orig     original PP HAGA conversion (C:\RUNME.TOS), STE 1 MB, TOS 1.62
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

if [[ "$MACHINE" == "orig" ]]; then
    if [[ "$HATARI" != "echo" ]]; then
        TMP="$(mktemp -d /tmp/mlm_orig.XXXXXX)"
        trap 'rm -rf "$TMP"' EXIT
        cp -r "$GAME_DIR/originals/MEGALOMA/." "$TMP/"
    else
        TMP="$GAME_DIR/originals/MEGALOMA"
    fi
    "$HATARI" --machine ste --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" --monitor rgb \
        --fast-boot yes --harddrive "$TMP" --auto 'C:\RUNME.TOS' --sound 50066 --confirm-quit no "$@"
    exit
fi

if [[ "$HATARI" != "echo" ]]; then
    python3 "$SCRIPT_DIR/build_hd.py"
fi
DRIVE="$GAME_DIR/build/hd"

COMMON=(--harddrive "$DRIVE" --auto 'C:\MLM.PRG' --sound 50066 --confirm-quit no)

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
            --monitor vga --fast-boot yes "${COMMON[@]}" "$@" ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_4_04.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@" ;;
    *)
        echo "Usage: $0 [ste|megaste|st|tt|falcon|orig] [extra hatari args...]" >&2
        exit 1 ;;
esac
