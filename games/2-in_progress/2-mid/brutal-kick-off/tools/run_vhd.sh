#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

TARGET="ste4"
if [[ $# -gt 0 && "$1" != -* ]]; then
    TARGET="$1"
    shift
fi

VHD_ZIP="${VHD_ZIP:-$(ls -1t "$GAME_DIR"/dist/*_VHD*.zip "$GAME_DIR"/dist/*_vhd*.zip 2>/dev/null | head -n 1 || true)}"
VHD_DIR="$GAME_DIR/build/vhd_run"
VHD_IMG=""
if [[ -n "$VHD_ZIP" && -f "$VHD_ZIP" ]]; then
    mkdir -p "$VHD_DIR"
    rm -f "$VHD_DIR"/*.vhd
    unzip -q -o "$VHD_ZIP" '*.vhd' -d "$VHD_DIR"
    VHD_IMG="$(ls -1 "$VHD_DIR"/*.vhd | head -n 1)"
elif [[ "$HATARI" == "echo" ]]; then
    VHD_IMG="$VHD_DIR/BrutalKickOff_v1.0.vhd"
else
    echo "No *_VHD*.zip found in $GAME_DIR/dist/ — run tools/package.sh first." >&2
    exit 1
fi

COMMON=(--gemdos-drive skip --joy1 keys --sound 50066 --confirm-quit no --debug-except none)

case "$TARGET" in
    ste)     exec "$HATARI" --machine ste --memsize 2048 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" --monitor rgb --fast-boot no --acsi "0=$VHD_IMG" "${COMMON[@]}" "$@" ;;
    ste4)    exec "$HATARI" --machine ste --memsize 4096 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" --monitor rgb --fast-boot no --acsi "0=$VHD_IMG" "${COMMON[@]}" "$@" ;;
    st)      exec "$HATARI" --machine st --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" --monitor rgb --fast-boot no --acsi "0=$VHD_IMG" "${COMMON[@]}" "$@" ;;
    megaste) exec "$HATARI" --machine megaste --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" --monitor rgb --fast-boot no --acsi "0=$VHD_IMG" "${COMMON[@]}" "$@" ;;
    tt)      exec "$HATARI" --machine tt --memsize 4096 --cpuclock 32 --mmu true --tos "$TOS_DIR/TOS_3_06_uk.img" --monitor rgb --fast-boot no --acsi "0=$VHD_IMG" "${COMMON[@]}" "$@" ;;
    falcon)  exec "$HATARI" --machine falcon --memsize 14336 --cpuclock 16 --tos "$TOS_DIR/TOS_4_02.img" --monitor rgb --fast-boot no --ide-master "$VHD_IMG" "${COMMON[@]}" "$@" ;;
    *)       echo "Usage: $0 [ste|ste4|st|megaste|tt|falcon] [extra hatari args...]" >&2; exit 1 ;;
esac
