#!/usr/bin/env bash
# Launch Flood v1.2.4 GEMDOS HD overlay (or original) in Hatari.
# Usage: ./run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FLOOD_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$FLOOD_DIR/../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"
ORIG_DIR="$FLOOD_DIR/originals/FLOODGX/FILES"
OVERLAY_DIR="$FLOOD_DIR/work/disk_overlay"
HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

MACHINE="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

if [[ "$HATARI" != "echo" ]]; then
    TMPDIR_C="$(mktemp -d /tmp/flood_hd.XXXXXX)"
    trap 'rm -rf "$TMPDIR_C"' EXIT
else
    TMPDIR_C="$OVERLAY_DIR"
fi

if [[ "$MACHINE" == "orig" ]]; then
    if [[ "$HATARI" != "echo" ]]; then
        cp -a "$ORIG_DIR"/. "$TMPDIR_C/"
    fi
    "$HATARI" --machine ste --memsize 1024 --tos "$TOS_DIR/TOS_1_62.img" \
        --monitor rgb --fast-boot yes --harddrive "$TMPDIR_C" \
        --auto 'C:\LOADER.PRG' --joy1 keys --sound 50066 --confirm-quit no "$@"
    exit 0
fi

if [[ "$HATARI" != "echo" ]]; then
    python3 "$SCRIPT_DIR/build_flood.py" >/dev/null
    cp -a "$ORIG_DIR"/. "$TMPDIR_C/"
    cp -a "$OVERLAY_DIR"/. "$TMPDIR_C/"
fi

COMMON=(
    --harddrive "$TMPDIR_C"
    --auto 'C:\FLO.PRG'
    --joy1 keys
    --sound 50066
    --confirm-quit no
)

case "$MACHINE" in
    ste)
        "$HATARI" --machine ste --memsize 4096 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    st)
        "$HATARI" --machine st --memsize 1024 --tos "$TOS_DIR/TOS_1_04.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    megaste)
        "$HATARI" --machine megaste --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    tt)
        "$HATARI" --machine tt --memsize 4096 --ttram 0 --data-cache yes --tos "$TOS_DIR/TOS_3_06_uk.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    falcon)
        "$HATARI" --machine falcon --memsize 14336 --data-cache yes --tos "$TOS_DIR/TOS_4_02.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste|st|megaste|tt|falcon|orig] [extra hatari args...]" >&2
        exit 1
        ;;
esac
