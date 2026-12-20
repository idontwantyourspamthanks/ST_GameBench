#!/usr/bin/env bash
# Launch Hunter in Hatari (ACSI HD image with HDDRIVER; Falcon delegates to run_floppy.sh).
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

if [[ "$TARGET" == "falcon" ]]; then
    exec "$SCRIPT_DIR/run_floppy.sh" falcon "$@"
fi

VARIANT="patched"
MACHINE="$TARGET"
if [[ "$TARGET" == "orig" ]]; then
    VARIANT="original"
    MACHINE="ste"
fi

PLAY="$GAME_DIR/build/play-$VARIANT-hd"
IMG="$PLAY/hd.img"
if [[ "$HATARI" != "echo" ]]; then
    mkdir -p "$PLAY"
    if [[ "$VARIANT" == "patched" ]]; then
        [[ -f "$GAME_DIR/build/hunter_snd.bin" ]] || python3 "$SCRIPT_DIR/snd_build.py" >/dev/null
        python3 "$SCRIPT_DIR/huntpatch.py" build --samples "$GAME_DIR/build/hunter_snd.bin" --out "$GAME_DIR/build/stage-patched" >/dev/null
    else
        python3 "$SCRIPT_DIR/huntpatch.py" build --only --out "$GAME_DIR/build/stage-original" >/dev/null
    fi
    python3 - "$SCRIPT_DIR" "$GAME_DIR/build/stage-$VARIANT" "$IMG" <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from hunter import build_hd
build_hd(Path(sys.argv[3]), game=Path(sys.argv[2]))
PY
fi

COMMON=(
    --gemdos-drive skip
    --acsi "0=$IMG"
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
    *)
        echo "Usage: $0 [ste|st|megaste|tt|falcon|orig] [extra hatari args...]" >&2
        exit 1
        ;;
esac
