#!/usr/bin/env bash
# Play Goal! in Hatari (GEMDOS HD build, cracktro omitted), emulating a 2 MB STE by default.
#
#   tools/play.sh                   # STE, 2 MB, TOS 1.62
#   tools/play.sh --machine st      # plain 68000 ST
#   tools/play.sh --ram 1024        # 1 MB RAM
#   tools/play.sh --tos FILE        # override TOS image
#   tools/play.sh --fresh           # rebuild build/game/ from original ST image
#   tools/play.sh --fast-forward    # start Hatari with fast-forward enabled
set -euo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"
TOSDIR="$ROOT/../../../tos"
MACHINE=ste
RAM=2048
FRESH=0
TOS=""
EXTRA=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --machine)      MACHINE="$2"; shift ;;
        --ram)          RAM="$2"; shift ;;
        --tos)          TOS="$2"; shift ;;
        --fresh)        FRESH=1 ;;
        --fast-forward) EXTRA+=(--fast-forward true) ;;
        -h|--help)      sed -n '2,10p' "$0"; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

if [[ -z "$TOS" ]]; then
    case "$MACHINE" in
        st|megast) TOS="$TOSDIR/TOS_1_04.img" ;;
        ste)       TOS="$TOSDIR/TOS_1_62.img" ;;
        megaste)   TOS="$TOSDIR/TOS_2_06.img" ;;
        tt|falcon)
            if [[ $MACHINE == tt ]]; then prefs=(TOS_3_06_uk TOS_3_05_us); else prefs=(TOS_4_04 TOS_4_02 TOS_4_01); fi
            for t in "${prefs[@]/#/$TOSDIR/}" "$TOSDIR/EmuTOS_1024k"; do
                [[ -f "$t.img" ]] && { TOS="$t.img"; break; }
            done ;;
        *) echo "no default TOS for --machine $MACHINE; pass --tos FILE" >&2; exit 2 ;;
    esac
fi
[[ -f "$TOS" ]] || { echo "TOS image not found: $TOS" >&2; exit 1; }

if [[ $MACHINE == tt ]]; then
    EXTRA+=(--mmu true)
fi

PLAY="$ROOT/build/game"
if [[ $FRESH == 1 || ! -f "$PLAY/GOAL.PRG" ]]; then
    (cd "$ROOT" && python3 "$ROOT/tools/goalpatch.py")
fi

echo "Goal! on $MACHINE, ${RAM} KiB, TOS: $(basename "$TOS")"
echo "Game dir: $PLAY"
exec hatari \
    --machine "$MACHINE" \
    --tos "$TOS" \
    --memsize "$RAM" \
    --monitor rgb \
    --harddrive "$PLAY" \
    --auto 'C:\GOAL.PRG' \
    --fast-boot yes \
    --joy1 keys \
    --confirm-quit no \
    "${EXTRA[@]}"
