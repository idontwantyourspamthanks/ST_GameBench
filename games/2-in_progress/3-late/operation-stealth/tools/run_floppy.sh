#!/usr/bin/env bash
# Launch Operation Stealth STe Enhanced 4-disk floppy build in Hatari.
# Usage: ./run_floppy.sh [ste|st|megaste|tt|falcon] [extra hatari args...]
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
    en) FL_PAT='OperationStealth_STe_v[0-9.]*_Floppy.zip';    FLOPPY_DIR="$GAME_DIR/work/floppy" ;;
    fr) FL_PAT='OperationStealth_STe_v[0-9.]*_FR_Floppy.zip'; FLOPPY_DIR="$GAME_DIR/work/floppy_fr" ;;
    es) FL_PAT='OperationStealth_STe_v[0-9.]*_ES_Floppy.zip'; FLOPPY_DIR="$GAME_DIR/work/floppy_es" ;;
    it) FL_PAT='OperationStealth_STe_v[0-9.]*_IT_Floppy.zip'; FLOPPY_DIR="$GAME_DIR/work/floppy_it" ;;
    *) echo "Invalid LANG_CODE='$LANG_CODE' (expected en|fr|es|it)" >&2; exit 1 ;;
esac

FLOPPY_ZIP="$(ls -1t "$GAME_DIR"/dist/$FL_PAT 2>/dev/null | { if [[ "$LANG_CODE" == "en" ]]; then grep -Ev '_(FR|ES|IT)_'; else cat; fi; } | head -n 1 || true)"
if [[ -z "$FLOPPY_ZIP" || ! -f "$FLOPPY_ZIP" ]]; then
    echo "Missing dist/$FL_PAT — run: $SCRIPT_DIR/package.sh $LANG_CODE" >&2
    exit 1
fi
DISK1="$(ls -1t "$FLOPPY_DIR"/*Disk1.st 2>/dev/null | head -n 1 || true)"
if [[ "$HATARI" != "echo" ]]; then
    mkdir -p "$FLOPPY_DIR"
    if [[ -z "$DISK1" || "$FLOPPY_ZIP" -nt "$DISK1" ]]; then
        rm -f "$FLOPPY_DIR"/*.st
        unzip -j -qo "$FLOPPY_ZIP" '*.st' -d "$FLOPPY_DIR"
        DISK1="$(ls -1t "$FLOPPY_DIR"/*Disk1.st | head -n 1)"
    fi
elif [[ -z "$DISK1" || "$FLOPPY_ZIP" -nt "$DISK1" ]]; then
    DISK1="$FLOPPY_DIR/$(basename "$(unzip -Z1 "$FLOPPY_ZIP" '*Disk1.st' | head -n 1)")"
fi

echo "Floppy images extracted in: $FLOPPY_DIR (swap Disk 2-4 via Hatari F12 menu)" >&2

MACHINE="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    MACHINE="$1"
    shift
fi

COMMON=(
    --disk-a "$DISK1"
    --gemdos-drive skip
    --fastfdc yes
    --sound 50066
    --confirm-quit no
)

case "$MACHINE" in
    ste)
        exec "$HATARI" --machine ste --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    st)
        exec "$HATARI" --machine st --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 2048 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb --fast-boot no "${COMMON[@]}" "$@"
        ;;
    tt)
        exec "$HATARI" --machine tt --memsize 4096 --cpuclock 32 --mmu true --tos "$TOS_DIR/TOS_3_06_uk.img" \
            --monitor vga --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    falcon)
        exec "$HATARI" --machine falcon --memsize 14336 --cpuclock 16 --tos "$TOS_DIR/TOS_4_02.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste|st|megaste|tt|falcon] [extra hatari args...]" >&2
        exit 1
        ;;
esac
