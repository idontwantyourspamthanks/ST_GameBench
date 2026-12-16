#!/usr/bin/env bash
# Launch two linked STE Hatari instances over a virtual MIDI cable via socat.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TOS_DIR="$(cd "$GAME_DIR/../../.." && pwd)/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
[[ -x "$HATARI" ]] || HATARI="$(command -v hatari)"

python3 "$SCRIPT_DIR/build_hd.py"
DRIVE="$GAME_DIR/build/hd"

TMP="$(mktemp -d /tmp/mlm_2p.XXXXXX)"
P1="$TMP/p1"
P2="$TMP/p2"

cleanup() {
    kill "${P1_PID:-}" "${P2_PID:-}" "${SOCAT_PID:-}" 2>/dev/null || true
    rm -rf "$TMP"
}
trap cleanup EXIT

socat -d -d "pty,raw,echo=0,link=$P1" "pty,raw,echo=0,link=$P2" 2>"$TMP/socat.log" &
SOCAT_PID=$!

for _ in $(seq 1 40); do
    [[ -e "$P1" && -e "$P2" ]] && break
    sleep 0.1
done

COMMON=(--machine ste --memsize 4096 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img"
        --monitor rgb --fast-boot yes --harddrive "$DRIVE" --auto 'C:\MLM.PRG'
        --sound 50066 --confirm-quit no)

"$HATARI" "${COMMON[@]}" --rs232-in "$P1" --rs232-out "$P1" "$@" &
P1_PID=$!
"$HATARI" "${COMMON[@]}" --rs232-in "$P2" --rs232-out "$P2" "$@" &
P2_PID=$!

wait "$P1_PID" "$P2_PID"
