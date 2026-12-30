#!/usr/bin/env bash
# Launch Super Hang-On Enhanced in Hatari (GEMDOS HD drive C: for patched build; floppy A: for orig).
# Usage: run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]
#   ste      patched RUNME.TOS, STE 1 MB, TOS 1.62 (default)
#   st       patched RUNME.TOS, STfm 1 MB, TOS 1.04
#   megaste  patched RUNME.TOS, Mega STE 2 MB, 16 MHz, TOS 2.06
#   tt       patched RUNME.TOS, TT030 4 MB, 32 MHz, TOS 3.06, VGA monitor, --mmu true
#   falcon   patched RUNME.TOS, Falcon 030 14 MB, 16 MHz, TOS 4.02, RGB monitor
#   orig     pristine originals/Super Hang-On (1988)(Sega).st, STE 1 MB, TOS 1.62
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TOS_DIR="$(cd "$GAME_DIR/../../../.." && pwd)/tos"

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
    ORIG_ST="$GAME_DIR/originals/Super Hang-On (1988)(Sega).st"
    exec "$HATARI" --machine ste --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
        --monitor rgb --fast-boot yes --gemdos-drive skip --disk-a "$ORIG_ST" \
        --protect-floppy on --fastfdc yes --joy1 keys --sound 50066 \
        --confirm-quit no --debug-except none "$@"
fi

PLAY="$GAME_DIR/build/game"
if [[ "$HATARI" != "echo" ]]; then
    python3 "$SCRIPT_DIR/shopatch.py" >/dev/null
fi

COMMON=(
    --harddrive "$PLAY"
    --auto 'C:\RUNME.TOS'
    --joy1 keys
    --sound 50066
    --confirm-quit no
    --debug-except none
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
        exit 2 ;;
esac
