#!/usr/bin/env bash
# Launch Kick Off 2 + World Cup 90 in Hatari (GEMDOS HD drive C:).
# Usage: ./run.sh [ste|st|megaste|tt|falcon|orig] [extra hatari args...]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../.." && pwd)"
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

MACHINE="$TARGET"
if [[ "$TARGET" == "orig" ]]; then
    MACHINE="ste"
    PLAY="$GAME_DIR/build/play-orig"
    SRC="$GAME_DIR/originals/KICKOFF2"
    if [[ "$HATARI" != "echo" ]]; then
        if [[ ! -d "$PLAY" ]]; then
            mkdir -p "$GAME_DIR/build"
            cp -r "$SRC" "$PLAY"
        else
            for f in RUNME.TOS HAGA KICKOFF2.PCH; do
                [[ -f "$SRC/$f" ]] && cp "$SRC/$f" "$PLAY/$f"
            done
            if [[ -f "$SRC/FILES/K2LA" ]]; then
                mkdir -p "$PLAY/FILES"
                cp "$SRC/FILES/K2LA" "$PLAY/FILES/K2LA"
            fi
        fi
    fi
else
    PLAY="$GAME_DIR/build/play-patched"
    SRC="$GAME_DIR/build/game"
    if [[ "$HATARI" != "echo" ]]; then
        (cd "$GAME_DIR" && python3 "$SCRIPT_DIR/ko2patch.py" >/dev/null)
        if [[ ! -d "$PLAY" ]]; then
            mkdir -p "$GAME_DIR/build"
            cp -r "$SRC" "$PLAY"
        else
            for f in RUNME.TOS HAGA KICKOFF2.PCH; do
                [[ -f "$SRC/$f" ]] && cp "$SRC/$f" "$PLAY/$f"
            done
            mkdir -p "$PLAY/FILES"
            for f in K2LA KO2STE.STE AMIGASND.SND AMIGAP0.STE AMIGAP1.STE AMIGAP2.STE AMIGAP3.STE; do
                [[ -f "$SRC/FILES/$f" ]] && cp "$SRC/FILES/$f" "$PLAY/FILES/$f"
            done
        fi
    fi
fi

COMMON=(
    --harddrive "$PLAY"
    --auto 'C:\RUNME.TOS'
    --joy1 keys
    --sound 50066
    --confirm-quit no
    --debug-except none
)

case "$MACHINE" in
    ste)
        exec "$HATARI" --machine ste --memsize 2048 --cpuclock 8 --tos "$TOS_DIR/TOS_1_62.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    st)
        exec "$HATARI" --machine st --memsize 1024 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    megaste)
        exec "$HATARI" --machine megaste --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_2_06.img" \
            --monitor rgb --fast-boot no "${COMMON[@]}" "$@"
        ;;
    tt)
        exec "$HATARI" --machine tt --memsize 4096 --cpuclock 32 --mmu true --tos "$TOS_DIR/TOS_3_06_uk.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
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
