#!/usr/bin/env bash
# Launch Operation Stealth STe Enhanced in Hatari (GEMDOS HD or original floppies).
# Usage: ./run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../../.." && pwd)"
TOS_DIR="$BENCH_DIR/tos"

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
if [[ "$HATARI" != "echo" ]] && [[ ! -x "$HATARI" ]]; then
    HATARI="$(command -v hatari)"
fi

TARGET="ste"
if [[ $# -gt 0 && "$1" != -* ]]; then
    TARGET="$1"
    shift
fi

if [[ "$TARGET" == "orig" ]]; then
    PLAY="$GAME_DIR/build/play-orig"
    ORIG_FL="$GAME_DIR/originals/floppies"
    DISK1="$PLAY/opstealth_disk1.st"
    DISK2="$PLAY/opstealth_disk2.st"
    DISK3="$PLAY/opstealth_disk3.st"
    if [[ "$HATARI" != "echo" ]]; then
        mkdir -p "$PLAY"
        [[ -f "$DISK1" ]] || cp "$ORIG_FL/Operation Stealth (1990)(U.S. Gold)(Disk 1 of 3)[cr Medway Boys].st" "$DISK1"
        [[ -f "$DISK2" ]] || cp "$ORIG_FL/Operation Stealth (1990)(U.S. Gold)(Disk 2 of 3)[cr Medway Boys].st" "$DISK2"
        [[ -f "$DISK3" ]] || cp "$ORIG_FL/Operation Stealth (1990)(U.S. Gold)(Disk 3 of 3)[cr Medway Boys].st" "$DISK3"
    fi
    echo "Original floppies staged in: $PLAY (swap opstealth_disk3.st via Hatari F12 menu)" >&2
    exec "$HATARI" --machine ste --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
        --monitor rgb --fast-boot yes --gemdos-drive skip --fastfdc yes \
        --disk-a "$DISK1" --disk-b "$DISK2" \
        --sound 50066 --confirm-quit no "$@"
fi

LANG_CODE="${LANG_CODE:-en}"
case "$LANG_CODE" in
    en) LANG_SFX="";    HD_DIR="$GAME_DIR/build/hd/OPSTEAL" ;;
    fr) LANG_SFX="_FR"; HD_DIR="$GAME_DIR/build/hd_fr/OPSTEAL" ;;
    es) LANG_SFX="_ES"; HD_DIR="$GAME_DIR/build/hd_es/OPSTEAL" ;;
    it) LANG_SFX="_IT"; HD_DIR="$GAME_DIR/build/hd_it/OPSTEAL" ;;
    *) echo "Invalid LANG_CODE='$LANG_CODE' (expected en|fr|es|it)" >&2; exit 1 ;;
esac

if [[ "$HATARI" != "echo" ]] && [[ ! -f "$HD_DIR/OPSTEAL.PRG" ]]; then
    python3 "$SCRIPT_DIR/cine_tools.py" >/dev/null
    mkdir -p "$HD_DIR"
    for f in "$GAME_DIR/originals/OPSTEALE/FILES/"*; do
        bn="$(basename "$f")"
        case "$bn" in
            OSTL|INSTALL.PRG|DELPHINE.FIC) continue ;;
        esac
        cp -f "$f" "$HD_DIR/$bn"
    done
    python3 "$SCRIPT_DIR/build_assets.py" --lang "$LANG_CODE" --out "$HD_DIR" >/dev/null
    python3 "$SCRIPT_DIR/build_prg.py" --lang "$LANG_CODE" --out "$HD_DIR/OPSTEAL.PRG" >/dev/null
fi

COMMON=(
    --harddrive "$HD_DIR"
    --auto 'C:\OPSTEAL.PRG'
    --sound 50066
    --confirm-quit no
)

case "$TARGET" in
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
        echo "Usage: $0 [ste|st|megaste|tt|falcon|orig] [extra hatari args...]" >&2
        exit 1
        ;;
esac
