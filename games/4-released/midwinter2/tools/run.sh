#!/usr/bin/env bash
# Launch Midwinter 2: Flames of Freedom in Hatari (GEMDOS HD drive C:).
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

VARIANT="patched"
MACHINE="$TARGET"
if [[ "$TARGET" == "orig" ]]; then
    VARIANT="original"
    MACHINE="ste"
fi

if [[ "$MACHINE" == "falcon" ]]; then
    echo "note: stock Midwinter 2 loader has Falcon compatibility issues." >&2
fi

PLAY="$GAME_DIR/build/play-$VARIANT"
STAGE="$GAME_DIR/build/stage-$VARIANT"
if [[ "$HATARI" != "echo" ]]; then
    if [[ "$VARIANT" == "patched" ]]; then
        if [[ -f "$GAME_DIR/alt/amiga/disk1.adf" ]]; then
            (cd "$GAME_DIR" && python3 "$SCRIPT_DIR/asn_build.py" >/dev/null)
        fi
        (cd "$GAME_DIR" && python3 "$SCRIPT_DIR/mw2patch.py" build --out "build/stage-$VARIANT" >/dev/null)
    else
        (cd "$GAME_DIR" && python3 "$SCRIPT_DIR/mw2patch.py" build --only --out "build/stage-$VARIANT" >/dev/null)
    fi
    mkdir -p "$PLAY"
    for f in RUNME.TOS HAGA FF240R.BMP FFF273.HST LFF273.HST; do
        cp "$STAGE/$f" "$PLAY/"
    done
    if [[ ! -d "$PLAY/FILES" ]]; then
        cp -r "$STAGE/FILES" "$PLAY/FILES"
        if [[ -f "$GAME_DIR/work/disk_overlay/FILES/FFD" ]]; then
            cp "$GAME_DIR/work/disk_overlay/FILES/FFD" "$PLAY/FILES/FFD"
        fi
    fi
    if [[ -f "$STAGE/FILES/ASNBANK.BIN" ]]; then
        cp "$STAGE/FILES/ASNBANK.BIN" "$PLAY/FILES/ASNBANK.BIN"
    fi
fi

COMMON=(
    --harddrive "$PLAY"
    --auto 'C:\RUNME.TOS'
    --joy1 keys
    --sound 50066
    --confirm-quit no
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
        exec "$HATARI" --machine falcon --memsize 4096 --cpuclock 16 --tos "$TOS_DIR/TOS_4_04.img" \
            --monitor rgb --fast-boot yes "${COMMON[@]}" "$@"
        ;;
    *)
        echo "Usage: $0 [ste|st|megaste|tt|falcon|orig] [extra hatari args...]" >&2
        exit 1
        ;;
esac
