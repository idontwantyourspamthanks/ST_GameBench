#!/usr/bin/env bash
# Launch Player Manager (PLAYERME) in Hatari (GEMDOS HD drive C:).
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
    SRC="$GAME_DIR/originals/PLAYERME"
    if [[ "$HATARI" != "echo" ]]; then
        if [[ ! -d "$PLAY" ]]; then
            mkdir -p "$GAME_DIR/build"
            cp -r "$SRC" "$PLAY"
        else
            for f in RUNME.TOS HAGA PLAYMA.PCH; do
                [[ -f "$SRC/$f" ]] && cp "$SRC/$f" "$PLAY/$f"
            done
            if [[ -f "$SRC/FILES/PMLA" ]]; then
                mkdir -p "$PLAY/FILES"
                cp "$SRC/FILES/PMLA" "$PLAY/FILES/PMLA"
            fi
        fi
    fi
else
    PLAY="$GAME_DIR/build/play-patched"
    SRC="$GAME_DIR/build/game"
    if [[ "$HATARI" != "echo" ]]; then
        (cd "$GAME_DIR" && python3 "$SCRIPT_DIR/pmpatch.py" >/dev/null)
        if [[ ! -d "$PLAY" ]]; then
            mkdir -p "$GAME_DIR/build"
            cp -r "$SRC" "$PLAY"
        else
            for f in RUNME.TOS HAGA PLAYMA.PCH; do
                [[ -f "$SRC/$f" ]] && cp "$SRC/$f" "$PLAY/$f"
            done
            mkdir -p "$PLAY/FILES"
            cp "$SRC/FILES/PMLA" "$PLAY/FILES/PMLA"
            for f in DEMO92.DAT PMCODE.BIN PMEXT.BIN PMEDIT.BIN LG_ENG.BIN LG_SCO.BIN LG_ITA.BIN LG_ESP.BIN KO2ENG.BIN KO2HND.BIN PMMATCH.BIN KRD KO2STE.BIN AMIGASND.BIN AMIGAP0.BIN AMIGAP1.BIN AMIGAP2.BIN AMIGAP3.BIN; do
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
        exec "$HATARI" --machine st --memsize 2048 --cpuclock 8 --tos "$TOS_DIR/TOS_1_04.img" \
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
