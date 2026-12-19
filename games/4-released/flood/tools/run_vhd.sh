#!/usr/bin/env bash
# Launch Flood v1.2.3 standalone ACSI hard-disk image (.vhd) in Hatari.
# Usage: ./run_vhd.sh [ste|megaste|tt] [extra hatari args...]
# Note: Falcon 030 has no ACSI port; use run_falcon.sh (floppy) or run.sh falcon (HD/GEMDOS).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FLOOD_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$FLOOD_DIR/../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"
ZIP="$FLOOD_DIR/dist/Flood_vhd_v1.2.3.zip"
HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if ! command -v "$HATARI" >/dev/null 2>&1 && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

if [[ ! -f "$ZIP" ]]; then
    echo "Missing $ZIP — run: python3 $SCRIPT_DIR/package_flood.py --version v1.2.3" >&2
    exit 1
fi

MACHINE="${1:-ste}"
shift || true

TMPDIR_IMG="$(mktemp -d /tmp/flood_vhd.XXXXXX)"
trap 'rm -rf "$TMPDIR_IMG"' EXIT
unzip -q -o "$ZIP" '*.vhd' -d "$TMPDIR_IMG"
IMG="$(ls "$TMPDIR_IMG"/*.vhd | head -n 1)"

COMMON=(
    --gemdos-drive skip
    --acsi "0=$IMG"
    --joy1 keys
    --sound 50066
    --confirm-quit no
)

case "$MACHINE" in
    ste)
        "$HATARI" --machine ste --memsize 4096 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot no "${COMMON[@]}" "$@"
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
        echo "Falcon 030 has no ACSI port; use run_falcon.sh (floppy) or run.sh falcon (HD/GEMDOS)." >&2
        exit 1
        ;;
    *)
        echo "Usage: $0 [ste|megaste|tt] [extra hatari args...]" >&2
        exit 1
        ;;
esac
