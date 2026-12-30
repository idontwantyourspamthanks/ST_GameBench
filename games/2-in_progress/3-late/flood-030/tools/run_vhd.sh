#!/usr/bin/env bash
# Launch Flood 030 standalone ACSI hard-disk image (.vhd) in Hatari (TT030).
# Usage: ./run_vhd.sh [tt|tt_nottram] [extra hatari args...]
# Note: Falcon 030 has no ACSI port; use run_falcon.sh (HD/GEMDOS) for Falcon.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"
ZIP="$(ls -t "$GAME_DIR"/dist/*_vhd*.zip 2>/dev/null | head -n 1 || true)"
HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

if [[ -z "$ZIP" || ! -f "$ZIP" ]]; then
    echo "Missing dist/*_vhd*.zip — run: $SCRIPT_DIR/package.sh" >&2
    exit 1
fi

TARGET="tt"
if [[ $# -gt 0 && "$1" != -* ]]; then
    TARGET="$1"
    shift
fi

if [[ "$HATARI" != "echo" ]]; then
    TMPDIR_IMG="$(mktemp -d /tmp/flood030_vhd.XXXXXX)"
    trap 'rm -rf "$TMPDIR_IMG"' EXIT
    unzip -q -o "$ZIP" '*.vhd' -d "$TMPDIR_IMG"
    IMG="$(ls "$TMPDIR_IMG"/*.vhd | head -n 1)"
else
    IMG="$GAME_DIR/work/$(unzip -Z1 "$ZIP" '*.vhd' | head -n 1)"
fi

COMMON=(
    --gemdos-drive skip
    --acsi "0=$IMG"
    --joy1 keys
    --sound 50066
    --confirm-quit no
    --debug-except none
)

case "$TARGET" in
    tt)
        "$HATARI" --machine tt --memsize 4096 --addr24 no --ttram 16 --data-cache yes \
            --tos "$TOS_DIR/TOS_3_06_uk.img" --monitor rgb --fast-boot no "${COMMON[@]}" "$@"
        ;;
    tt_nottram)
        "$HATARI" --machine tt --memsize 4096 --ttram 0 --data-cache yes \
            --tos "$TOS_DIR/TOS_3_06_uk.img" --monitor rgb --fast-boot no "${COMMON[@]}" "$@"
        ;;
    falcon)
        echo "Falcon 030 has no ACSI port; use run_falcon.sh (HD/GEMDOS) for Falcon." >&2
        exit 1
        ;;
    *)
        echo "Usage: $0 [tt|tt_nottram] [extra hatari args...]" >&2
        exit 1
        ;;
esac
