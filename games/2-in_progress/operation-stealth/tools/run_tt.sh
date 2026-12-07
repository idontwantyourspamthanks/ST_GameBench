#!/usr/bin/env bash
# Launch Operation Stealth STe Enhanced v1.0 HD build on Atari TT030 (4 MB, TOS 3.06).
# Extra Hatari args are forwarded.
set -euo pipefail
GAME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$(cd "$GAME/../../.." && pwd)"
HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
[[ -x "$HATARI" ]] || HATARI="$(command -v hatari)"

HD_DIR="$GAME/build/hd/OPSTEAL"
if [[ ! -f "$HD_DIR/OPSTEAL.PRG" ]]; then
    echo "Missing $HD_DIR/OPSTEAL.PRG — run: $GAME/tools/package.sh" >&2
    exit 1
fi

exec "$HATARI" --machine tt --tos "$ROOT/tos/TOS_3_06_uk.img" --memsize 4096 \
    --mmu true --monitor vga --fast-boot yes --sound 50066 --confirm-quit no \
    --harddrive "$HD_DIR" "$@" "$HD_DIR/OPSTEAL.PRG"
