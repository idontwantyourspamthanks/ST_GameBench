#!/usr/bin/env bash
# Launch two STE Hatari instances wired in a 2-node MIDI ring (--midi-in/--midi-out).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TOS_DIR="$(cd "$GAME_DIR/../../../.." && pwd)/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
[[ -x "$HATARI" ]] || HATARI="$(command -v hatari)"

python3 "$SCRIPT_DIR/build_hd.py"
DRIVE="$GAME_DIR/build/hd"

TMP="$(mktemp -d /tmp/mlm_2p.XXXXXX)"
F0="$TMP/m0.fifo"
F1="$TMP/m1.fifo"
mkfifo "$F0" "$F1"
exec 3<>"$F0" 4<>"$F1"

cleanup() {
    kill "${P1_PID:-}" "${P2_PID:-}" 2>/dev/null || true
    exec 3>&- 4>&- || true
    rm -rf "$TMP"
}
trap cleanup EXIT

COMMON=(--machine ste --memsize 4096 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img"
        --monitor rgb --fast-boot yes --harddrive "$DRIVE" --auto 'C:\MLM.PRG'
        --sound 50066 --confirm-quit no)

"$HATARI" "${COMMON[@]}" --midi-in "$F1" --midi-out "$F0" "$@" &
P1_PID=$!
"$HATARI" "${COMMON[@]}" --midi-in "$F0" --midi-out "$F1" "$@" &
P2_PID=$!

wait "$P1_PID" "$P2_PID"
