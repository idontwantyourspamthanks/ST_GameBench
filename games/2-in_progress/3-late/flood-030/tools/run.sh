#!/usr/bin/env bash
# Launch Flood 030 (TT030 / Falcon 030 Deluxe Edition) in Hatari.
# Usage: ./run.sh [tt|falcon|orig] [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"
ORIG_DIR="$GAME_DIR/../../../4-released/flood/originals/FLOODGX/FILES"
OVERLAY_DIR="$GAME_DIR/work/disk_overlay"
HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

MACHINE="tt"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

if [[ "$HATARI" != "echo" ]]; then
    TMPDIR_C="$(mktemp -d /tmp/flood030_hd.XXXXXX)"
    trap 'rm -rf "$TMPDIR_C"' EXIT
else
    TMPDIR_C="$GAME_DIR/work/disk_overlay"
fi

if [[ "$MACHINE" == "orig" ]]; then
    if [[ "$HATARI" != "echo" ]]; then
        cp -a "$ORIG_DIR"/. "$TMPDIR_C/"
    fi
    "$HATARI" --machine tt --memsize 4096 --addr24 no --ttram 16 --data-cache yes \
        --tos "$TOS_DIR/TOS_3_06_uk.img" --monitor rgb --fast-boot yes \
        --harddrive "$TMPDIR_C" --auto 'C:\LOADER.PRG' \
        --joy1 keys --sound 50066 --confirm-quit no "$@"
    exit 0
fi

if [[ "$HATARI" != "echo" ]]; then
    python3 "$SCRIPT_DIR/build_flood_030.py" >/dev/null
    cp -a "$ORIG_DIR"/. "$TMPDIR_C/"
    cp -a "$OVERLAY_DIR"/. "$TMPDIR_C/"
fi

COMMON=(
    --harddrive "$TMPDIR_C"
    --auto 'C:\FLO_030.PRG'
    --joy1 keys
    --sound 50066
    --confirm-quit no
    --debug-except none
)

case "$MACHINE" in
    tt)
        "$HATARI" --machine tt --memsize 4096 --addr24 no --ttram 16 --data-cache yes \
            --tos "$TOS_DIR/TOS_3_06_uk.img" --monitor rgb --fast-boot yes \
            "${COMMON[@]}" "$@"
        ;;
    falcon)
        "$HATARI" --machine falcon --memsize 14336 --data-cache yes --dsp emu \
            --tos "$TOS_DIR/TOS_4_02.img" --monitor rgb --fast-boot yes \
            "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [tt|falcon|orig] [extra hatari args...]" >&2
        exit 1
        ;;
esac
