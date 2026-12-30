#!/usr/bin/env bash
# Launch Super Hang-On 2MB+ Arcade Edition standalone auto-booting VHD in Hatari.
# Usage: ./run_2mb_vhd.sh [ste2|ste4|megaste|tt|falcon] [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

VHD_ZIP="$(ls -1t "$GAME_DIR"/dist/SuperHangOn_Arcade2MB*_VHD*.zip 2>/dev/null | head -n 1 || true)"
if [[ -z "$VHD_ZIP" || ! -f "$VHD_ZIP" ]]; then
    echo "Missing dist/SuperHangOn_Arcade2MB*_VHD*.zip — run: $SCRIPT_DIR/package_2mb.sh" >&2
    exit 1
fi

VHD="${VHD:-$GAME_DIR/work/SuperHangOn_2MB.vhd}"
if [[ "$HATARI" != "echo" ]] && [[ ! -f "$VHD" || "$VHD_ZIP" -nt "$VHD" ]]; then
    mkdir -p "$(dirname "$VHD")"
    TMP_DIR="$(mktemp -d)"
    trap 'rm -rf "$TMP_DIR"' EXIT
    unzip -qo "$VHD_ZIP" '*.vhd' -d "$TMP_DIR"
    EXTRACTED="$(ls -1t "$TMP_DIR"/*.vhd | head -n 1)"
    mv -f "$EXTRACTED" "$VHD"
fi

MACHINE="ste2"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

if [[ "$MACHINE" == "falcon" ]]; then
    HD_ARGS=(--ide-master "$VHD")
else
    HD_ARGS=(--acsi "0=$VHD")
fi

COMMON=(
    --gemdos-drive skip
    "${HD_ARGS[@]}"
    --joy1 keys
    --sound 50066
    --confirm-quit no
    --debug-except none
)

case "$MACHINE" in
    ste2)
        exec "$HATARI" --machine ste --memsize 2048 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot no "${COMMON[@]}" "$@"
        ;;
    ste4)
        exec "$HATARI" --machine ste --memsize 4096 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot no "${COMMON[@]}" "$@"
        ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb --fast-boot no "${COMMON[@]}" "$@"
        ;;
    tt)
        exec "$HATARI" --machine tt --memsize 4096 --cpuclock 32 --mmu true --tos "$TOS_DIR/TOS_3_06_uk.img" \
            --monitor vga --fast-boot no "${COMMON[@]}" "$@"
        ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 14336 --cpuclock 16 --tos "$TOS_DIR/TOS_4_02.img" \
            --monitor rgb --fast-boot no "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste2|ste4|megaste|tt|falcon] [extra hatari args...]" >&2
        exit 1
        ;;
esac
