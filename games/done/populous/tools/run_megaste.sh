#!/usr/bin/env bash
# Launch Populous v1.1 HD build on Mega STE (16 MHz, 2 MB, TOS 2.06).
# Extra Hatari args are forwarded.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
GAME="$ROOT/games/done/populous"
HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
[[ -x "$HATARI" ]] || HATARI="$(command -v hatari)"

HD_DIR="$GAME/build/dist_hd"
if [[ ! -f "$HD_DIR/RUNME.TOS" ]]; then
    echo "Missing $HD_DIR/RUNME.TOS — run: $GAME/tools/package.sh" >&2
    exit 1
fi

exec "$HATARI" --machine megaste --cpuclock 16 --tos "$ROOT/tos/TOS_2_06.img" --memsize 2048 \
    --monitor rgb --fast-boot no --sound 50066 --confirm-quit no \
    --harddrive "$HD_DIR" "$@" "$HD_DIR/RUNME.TOS"
