#!/usr/bin/env bash
# Launch Populous v1.1 HD build on STE (8 MHz, 1 MB, TOS 1.62).
# Extra Hatari args are forwarded (e.g. ./run_ste.sh --cpuclock 16).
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

exec "$HATARI" --machine ste --tos "$ROOT/tos/TOS_1_62.img" --memsize 1024 \
    --monitor rgb --fast-boot yes --sound 50066 --confirm-quit no \
    --harddrive "$HD_DIR" "$@" "$HD_DIR/RUNME.TOS"
