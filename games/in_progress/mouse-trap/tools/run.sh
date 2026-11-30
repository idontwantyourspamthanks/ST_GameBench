#!/usr/bin/env bash
# Run Mouse Trap Enhanced in Hatari (STE, TOS 1.62, 1 MB) from work/disk_overlay as drive C:.
# Usage: run.sh [extra hatari args...]
# Controls: cursor keys + Right Ctrl = joystick 1 (left/right, fire = jump); Space starts from the attract mode.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../.." && pwd)"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
[[ -x "$HATARI" ]] || HATARI="$(command -v hatari)"

python3 "$SCRIPT_DIR/build_mousetrap.py"

exec "$HATARI" --machine ste --memsize 1024 --tos "$BENCH_DIR/tos/TOS_1_62.img" --monitor rgb \
    --fast-boot yes --harddrive "$GAME_DIR/work/disk_overlay" --auto 'C:\AUTO\MOUSE.PRG' \
    --joy1 keys --sound 50066 --confirm-quit no "$@"
