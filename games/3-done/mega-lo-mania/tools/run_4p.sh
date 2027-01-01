#!/usr/bin/env bash
# Launch four STE Hatari instances wired in a 4-node MIDI ring (0 -> 1 -> 2 -> 3 -> 0).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TOS_DIR="$(cd "$GAME_DIR/../../../.." && pwd)/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
[[ -x "$HATARI" ]] || HATARI="$(command -v hatari)"

python3 "$SCRIPT_DIR/build_hd.py"
DRIVE="$GAME_DIR/build/hd"

TMP="$(mktemp -d /tmp/mlm_4p.XXXXXX)"
F0="$TMP/m0.fifo"
F1="$TMP/m1.fifo"
F2="$TMP/m2.fifo"
F3="$TMP/m3.fifo"
mkfifo "$F0" "$F1" "$F2" "$F3"
exec 3<>"$F0" 4<>"$F1" 5<>"$F2" 6<>"$F3"

cleanup() {
    kill "${P1_PID:-}" "${P2_PID:-}" "${P3_PID:-}" "${P4_PID:-}" 2>/dev/null || true
    exec 3>&- 4>&- 5>&- 6>&- || true
    rm -rf "$TMP"
}
trap cleanup EXIT

COMMON=(--machine ste --memsize 4096 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img"
        --monitor rgb --fast-boot yes --harddrive "$DRIVE" --auto 'C:\MLM.PRG'
        --sound 50066 --confirm-quit no)

"$HATARI" "${COMMON[@]}" --midi-in "$F3" --midi-out "$F0" "$@" &
P1_PID=$!
"$HATARI" "${COMMON[@]}" --midi-in "$F0" --midi-out "$F1" "$@" &
P2_PID=$!
"$HATARI" "${COMMON[@]}" --midi-in "$F1" --midi-out "$F2" "$@" &
P3_PID=$!
"$HATARI" "${COMMON[@]}" --midi-in "$F2" --midi-out "$F3" "$@" &
P4_PID=$!

wait "$P1_PID" "$P2_PID" "$P3_PID" "$P4_PID"
