#!/usr/bin/env bash
# Launch Populous v1.1 standalone auto-booting VHD on STE (8 MHz, 1 MB, TOS 1.62).
# Extra Hatari args are forwarded (e.g. ./run_vhd.sh --cpuclock 16).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
GAME="$ROOT/games/done/populous"
HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
[[ -x "$HATARI" ]] || HATARI="$(command -v hatari)"

VHD_ZIP="$(ls -1t "$GAME"/dist/Populous_*_vhd_*.zip 2>/dev/null | head -n 1 || true)"
if [[ -z "$VHD_ZIP" || ! -f "$VHD_ZIP" ]]; then
    echo "Missing VHD zip in $GAME/dist — run: python3 $ROOT/tools/make_game_vhds.py populous" >&2
    exit 1
fi

VHD="${VHD:-$GAME/work/Populous_v1.1.vhd}"
if [[ ! -f "$VHD" || "$VHD_ZIP" -nt "$VHD" ]]; then
    mkdir -p "$(dirname "$VHD")"
    unzip -qo "$VHD_ZIP" '*.vhd' -d "$(dirname "$VHD")"
    EXTRACTED="$(ls -1t "$(dirname "$VHD")"/*.vhd | head -n 1)"
    [[ "$EXTRACTED" == "$VHD" ]] || mv -f "$EXTRACTED" "$VHD"
fi

exec "$HATARI" --machine ste --tos "$ROOT/tos/TOS_1_62.img" --memsize 1024 \
    --monitor rgb --sound 50066 --confirm-quit no \
    --gemdos-drive skip --acsi "0=$VHD" "$@"
