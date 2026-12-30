#!/usr/bin/env bash
# Launch Brutal Kick Off in Hatari (GEMDOS HD drive C:).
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

MACHINE="$TARGET"
if [[ "$TARGET" == "orig" ]]; then
    MACHINE="ste"
    PLAY="$GAME_DIR/build/play-orig"
    SRC=""
    for d in "$BENCH_DIR"/games/*/kick-off-2/originals/KICKOFF2; do
        if [[ -d "$d" ]]; then
            SRC="$d"
            break
        fi
    done
    if [[ -z "$SRC" ]]; then
        echo "Could not find kick-off-2/originals/KICKOFF2 under $BENCH_DIR/games/" >&2
        exit 1
    fi
    if [[ "$HATARI" != "echo" ]]; then
        rm -rf "$PLAY" && mkdir -p "$GAME_DIR/build"
        cp -r "$SRC" "$PLAY"
    fi
else
    PLAY="$GAME_DIR/build/play-patched"
    SRC="$GAME_DIR/build/game"
    if [[ "$HATARI" != "echo" ]]; then
        (cd "$GAME_DIR" && python3 "$SCRIPT_DIR/bkopatch.py" >/dev/null)
        if [[ ! -d "$PLAY" ]]; then
            mkdir -p "$GAME_DIR/build"
            cp -r "$SRC" "$PLAY"
        else
            for f in RUNME.TOS HAGA KICKOFF2.PCH; do
                [[ -f "$SRC/$f" ]] && cp "$SRC/$f" "$PLAY/$f"
            done
            mkdir -p "$PLAY/FILES"
            for f in K2LA D15RF.FIC D15RH.FIC BKOSTE.STE SB2SIM.SB2 SB2STA.SB2 BKOSPR32.SPR BKOSPR16.SPR BKOSND.SND BKOPIT0.STE BKOPIT1.STE BKOPIT2.STE BKOPIT3.STE; do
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
