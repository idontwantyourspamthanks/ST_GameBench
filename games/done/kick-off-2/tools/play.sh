#!/usr/bin/env bash
# Play patched Kick Off 2 + World Cup 90 (KICKOFF2) in Hatari, emulating an STE by default.
#
#   tools/play.sh                   # patched build, STE, 2 MB, TOS 1.62
#   tools/play.sh --original        # unpatched KICKOFF2, for comparison
#   tools/play.sh --machine st      # plain 68000 ST (auto-falls back to Classic ST)
#   tools/play.sh --ram 1024        # 1 MB RAM (auto-falls back to Classic ST)
#   tools/play.sh --tos FILE        # override TOS image
#   tools/play.sh --fresh           # discard build/play-<variant>/ and start clean
#   tools/play.sh --fast-forward    # start Hatari with fast-forward enabled
set -euo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"
TOSDIR="$ROOT/../../../tos"
MACHINE=ste
RAM=2048
VARIANT=patched
FRESH=0
TOS=""
EXTRA=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --original)     VARIANT=original ;;
        --machine)      MACHINE="$2"; shift ;;
        --ram)          RAM="$2"; shift ;;
        --tos)          TOS="$2"; shift ;;
        --fresh)        FRESH=1 ;;
        --fast-forward) EXTRA+=(--fast-forward true) ;;
        -h|--help)      sed -n '2,12p' "$0"; exit 0 ;;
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

PLAY="$ROOT/build/play-$VARIANT"
[[ $FRESH == 1 ]] && rm -rf "$PLAY"

if [[ $VARIANT == patched ]]; then
    (cd "$ROOT" && python3 "$ROOT/tools/ko2patch.py" >/dev/null)
    SRC="$ROOT/build/game"
else
    SRC="$ROOT/originals/KICKOFF2"
fi

if [[ ! -d "$PLAY" ]]; then
    cp -r "$SRC" "$PLAY"
else
    for f in RUNME.TOS HAGA KICKOFF2.PCH; do
        [[ -f "$SRC/$f" ]] && cp "$SRC/$f" "$PLAY/$f"
    done
    for f in K2LA KO2STE.STE AMIGASND.SND AMIGAP0.STE AMIGAP1.STE AMIGAP2.STE AMIGAP3.STE; do
        [[ -f "$SRC/FILES/$f" ]] && cp "$SRC/FILES/$f" "$PLAY/FILES/$f"
    done
fi

echo "Kick Off 2 ($VARIANT) on $MACHINE, ${RAM} KiB, TOS: $(basename "$TOS")"
echo "Game dir: $PLAY"
exec hatari \
    --machine "$MACHINE" \
    --tos "$TOS" \
    --memsize "$RAM" \
    --monitor rgb \
    --harddrive "$PLAY" \
    --auto 'C:\RUNME.TOS' \
    --fast-boot yes \
    --joy1 keys \
    --confirm-quit no \
    "${EXTRA[@]}"
