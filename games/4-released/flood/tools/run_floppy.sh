#!/usr/bin/env bash
# Launch Flood auto-booting 720 KB floppy image in Hatari.
# Usage: ./run_floppy.sh [ste|st|megaste|tt|falcon] [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FLOOD_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$FLOOD_DIR/../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"
ZIP="$(ls -1t "$FLOOD_DIR"/dist/Flood_floppy_v*.zip 2>/dev/null | head -n 1 || true)"
HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

if [[ -z "$ZIP" || ! -f "$ZIP" ]]; then
    echo "Missing dist/Flood_floppy_v*.zip — run: python3 $SCRIPT_DIR/package_flood.py" >&2
    exit 1
fi

MACHINE="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

if [[ "$HATARI" != "echo" ]]; then
    TMPDIR_IMG="$(mktemp -d /tmp/flood_run.XXXXXX)"
    trap 'rm -rf "$TMPDIR_IMG"' EXIT
    unzip -q -o "$ZIP" '*.st' -d "$TMPDIR_IMG"
    IMG="$(ls "$TMPDIR_IMG"/*.st | head -n 1)"
else
    IMG="$FLOOD_DIR/work/floppy/$(unzip -Z1 "$ZIP" '*.st' | head -n 1)"
fi

COMMON=(
    --gemdos-drive skip
    --disk-a "$IMG"
    --fastfdc no
    --joy1 keys
    --sound 50066
    --confirm-quit no
)

case "$MACHINE" in
    ste)
        exec "$HATARI" --machine ste --memsize 1024 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    st)
        exec "$HATARI" --machine st --memsize 1024 --tos "$TOS_DIR/TOS_1_04.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    tt)
        exec "$HATARI" --machine tt --memsize 4096 --ttram 0 --data-cache yes --tos "$TOS_DIR/TOS_3_06_uk.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 14336 --data-cache yes --tos "$TOS_DIR/TOS_4_02.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste|st|megaste|tt|falcon] [extra hatari args...]" >&2
        exit 1
        ;;
esac
