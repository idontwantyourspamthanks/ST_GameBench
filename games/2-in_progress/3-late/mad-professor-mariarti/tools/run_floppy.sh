#!/usr/bin/env bash
# Extract the latest dist/*_Floppy*.zip .st image and boot it in Hatari Drive A:.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

MACHINE="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

case "$MACHINE" in
    ste)     MACH_ARGS=(--machine ste     --memsize 1024  --cpuclock 8  --tos "$TOS_DIR/TOS_1_62.img"    --fast-boot yes) ;;
    st)      MACH_ARGS=(--machine st      --memsize 512   --cpuclock 8  --tos "$TOS_DIR/TOS_1_04.img"    --fast-boot yes) ;;
    megaste) MACH_ARGS=(--machine megaste --memsize 4096  --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img"    --fast-boot no) ;;
    tt)      MACH_ARGS=(--machine tt      --memsize 4096  --cpuclock 32 --mmu true --tos "$TOS_DIR/TOS_3_06_uk.img" --fast-boot yes) ;;
    falcon)  MACH_ARGS=(--machine falcon  --memsize 14336 --cpuclock 16 --tos "$TOS_DIR/TOS_4_02.img"    --fast-boot yes) ;;
    *) echo "Usage: $0 [ste|st|megaste|tt|falcon] [extra hatari args...]" >&2; exit 2 ;;
esac

ZIP="$(ls -1t "$GAME_DIR"/dist/*_Floppy*.zip 2>/dev/null | head -n1 || true)"
if [[ -z "$ZIP" ]]; then
    echo "No dist/*_Floppy*.zip found — run tools/package.sh first." >&2
    exit 1
fi

TMP="$(mktemp -d /tmp/mpm_floppy.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
unzip -q -j "$ZIP" '*.st' -d "$TMP"
ST="$(ls -1 "$TMP"/*.st | head -n1)"

exec "$HATARI" "${MACH_ARGS[@]}" \
    --monitor rgb --gemdos-drive skip --disk-a "$ST" --fastfdc yes \
    --joy1 keys --sound 50066 --confirm-quit no --debug-except none "$@"
