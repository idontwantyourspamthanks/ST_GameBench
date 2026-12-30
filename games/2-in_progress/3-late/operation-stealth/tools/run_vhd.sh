#!/usr/bin/env bash
# Launch Operation Stealth STe Enhanced standalone auto-booting VHD in Hatari.
# Usage: ./run_vhd.sh [ste|ste4|st|megaste|tt|falcon] [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

LANG_CODE="${LANG_CODE:-en}"
case "$LANG_CODE" in
    en) VHD_PAT='OperationStealth_STe_v[0-9.]*_VHD.zip';    VHD_SLUG="operation-stealth";    VHD_DEF="$GAME_DIR/work/OperationStealth_STe.vhd" ;;
    fr) VHD_PAT='OperationStealth_STe_v[0-9.]*_FR_VHD.zip'; VHD_SLUG="operation-stealth-fr"; VHD_DEF="$GAME_DIR/work/OperationStealth_STe_FR.vhd" ;;
    es) VHD_PAT='OperationStealth_STe_v[0-9.]*_ES_VHD.zip'; VHD_SLUG="operation-stealth-es"; VHD_DEF="$GAME_DIR/work/OperationStealth_STe_ES.vhd" ;;
    it) VHD_PAT='OperationStealth_STe_v[0-9.]*_IT_VHD.zip'; VHD_SLUG="operation-stealth-it"; VHD_DEF="$GAME_DIR/work/OperationStealth_STe_IT.vhd" ;;
    *) echo "Invalid LANG_CODE='$LANG_CODE' (expected en|fr|es|it)" >&2; exit 1 ;;
esac

VHD_ZIP="$(ls -1t "$GAME_DIR"/dist/$VHD_PAT 2>/dev/null | { if [[ "$LANG_CODE" == "en" ]]; then grep -Ev '_(FR|ES|IT)_'; else cat; fi; } | head -n 1 || true)"
if [[ -z "$VHD_ZIP" || ! -f "$VHD_ZIP" ]]; then
    echo "Missing dist/$VHD_PAT — run: python3 $BENCH_DIR/tools/make_game_vhds.py $VHD_SLUG" >&2
    exit 1
fi

VHD="${VHD:-$VHD_DEF}"
if [[ "$HATARI" != "echo" ]] && [[ ! -f "$VHD" || "$VHD_ZIP" -nt "$VHD" ]]; then
    mkdir -p "$(dirname "$VHD")"
    TMP_DIR="$(mktemp -d)"
    trap 'rm -rf "$TMP_DIR"' EXIT
    unzip -qo "$VHD_ZIP" '*.vhd' -d "$TMP_DIR"
    EXTRACTED="$(ls -1t "$TMP_DIR"/*.vhd | head -n 1)"
    mv -f "$EXTRACTED" "$VHD"
fi

MACHINE="ste"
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
    --sound 50066
    --confirm-quit no
)

case "$MACHINE" in
    ste)
        exec "$HATARI" --machine ste --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    ste4)
        exec "$HATARI" --machine ste --memsize 4096 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    st)
        exec "$HATARI" --machine st --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 2048 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    tt)
        exec "$HATARI" --machine tt --memsize 4096 --cpuclock 32 --mmu true --tos "$TOS_DIR/TOS_3_06_uk.img" \
            --monitor vga "${COMMON[@]}" "$@"
        ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 14336 --cpuclock 16 --tos "$TOS_DIR/TOS_4_02.img" \
            --monitor rgb "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste|ste4|st|megaste|tt|falcon] [extra hatari args...]" >&2
        exit 1
        ;;
esac
