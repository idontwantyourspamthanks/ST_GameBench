#!/usr/bin/env bash
# Launch 2-player Powerdrome connected over virtual MIDI FIFOs (Hatari).
# Usage: tools/run_2p.sh [ste|megaste|tt|falcon] [ste|megaste|tt|falcon]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$GAME_DIR/../../../.." && pwd)"
TOS_DIR="$REPO_ROOT/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
  HATARI="$(command -v hatari)"
fi

P1_TARGET="${1:-ste}"
P2_TARGET="${2:-ste}"

if [[ "$HATARI" != "echo" ]]; then
  python3 "$SCRIPT_DIR/pdpatch.py" build >/dev/null
fi

machine_args() {
  case "$1" in
    st)      echo "--machine st --memsize 1024 --tos $TOS_DIR/TOS_1_04.img" ;;
    ste)     echo "--machine ste --memsize 4096 --tos $TOS_DIR/TOS_1_62.img" ;;
    megaste) echo "--machine megaste --memsize 4096 --tos $TOS_DIR/TOS_2_06.img --cpuclock 16" ;;
    tt)      echo "--machine tt --memsize 4096 --tos $TOS_DIR/TOS_3_06_uk.img --mmu true" ;;
    falcon)  echo "--machine falcon --memsize 14336 --tos $TOS_DIR/TOS_4_02.img" ;;
    *)       echo "Unknown target: $1" >&2; exit 1 ;;
  esac
}

FIFO_DIR="$(mktemp -d /tmp/pd_midi_XXXXXX)"
P1_TO_P2="$FIFO_DIR/p1_to_p2.fifo"
P2_TO_P1="$FIFO_DIR/p2_to_p1.fifo"
mkfifo "$P1_TO_P2" "$P2_TO_P1"

P1_PID=""
P2_PID=""
cleanup() {
  [[ -n "$P1_PID" ]] && kill "$P1_PID" 2>/dev/null || true
  [[ -n "$P2_PID" ]] && kill "$P2_PID" 2>/dev/null || true
  wait 2>/dev/null || true
  rm -rf "$FIFO_DIR"
}
trap cleanup EXIT INT TERM

# shellcheck disable=SC2046
"$HATARI" $(machine_args "$P1_TARGET") \
  --auto 'C:\AUTO\ACTARUS.PRG' \
  --harddrive "$GAME_DIR/build/game" \
  --midi-out "$P1_TO_P2" --midi-in "$P2_TO_P1" \
  --window --zoom 2 &
P1_PID=$!

# shellcheck disable=SC2046
"$HATARI" $(machine_args "$P2_TARGET") \
  --auto 'C:\AUTO\ACTARUS.PRG' \
  --harddrive "$GAME_DIR/build/game" \
  --midi-out "$P2_TO_P1" --midi-in "$P1_TO_P2" \
  --window --zoom 2 &
P2_PID=$!

echo "Powerdrome 2P MIDI launched: P1=$P1_TARGET (pid $P1_PID) <-> P2=$P2_TARGET (pid $P2_PID)"
wait "$P1_PID" "$P2_PID"
