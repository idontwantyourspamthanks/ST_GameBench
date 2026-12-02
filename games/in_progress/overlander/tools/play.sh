#!/usr/bin/env bash
# Play Overlander in Hatari: the packaged patched release by default, or the original Elite floppy.
#
#   tools/play.sh                  # packaged patched floppy (dist/Overlander_floppy_*.zip), STE, 1 MB, TOS 1.62
#   tools/play.sh --original       # original Elite STX, plain ST, 1 MB, TOS 1.04 (unpatched: crashes on STE/TOS 1.62+)
#   tools/play.sh --machine st     # any Hatari machine: st, megast, ste, megaste, tt, falcon
#   tools/play.sh --ram 2048       # RAM in KiB (default 1024)
#   tools/play.sh --tos FILE       # override the TOS image
#   tools/play.sh --print          # only print the Hatari command line
#   tools/play.sh ... -- HATARI    # everything after -- goes to Hatari unchanged
#
# The original is read straight from the STX (work/extracted/overlander.stx if present, else unpacked from
# originals/overlander_elite.zip into build/play-original/), because the copy protection needs the track-80 data;
# the patched run unpacks the newest packaged .st into build/play-patched/.  Hatari's joystick is the cursor keys
# plus right Ctrl (--joy1 keys).  F12 opens the Hatari menu; AltGr+M toggles mouse grab.
set -euo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"
TOSDIR="$ROOT/../../../tos"     # gamebench/tos
MACHINE=""
RAM=1024
VARIANT=patched
TOS=""
PRINT=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --original) VARIANT=original ;;
        --machine)  MACHINE="$2"; shift ;;
        --ram)      RAM="$2"; shift ;;
        --tos)      TOS="$2"; shift ;;
        --print)    PRINT=1 ;;
        -h|--help)  sed -n '2,14p' "$0"; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

# The original's hardcoded low-RAM buffers collide with TOS 1.62 and later: plain ST/Mega ST is the supported machine.
if [[ -z "$MACHINE" ]]; then
    if [[ $VARIANT == original ]]; then MACHINE=st; else MACHINE=ste; fi
fi
if [[ $VARIANT == original && $MACHINE != st && $MACHINE != megast ]]; then
    echo "note: the unpatched original crashes on $MACHINE; it is only playable on st/megast (TOS 1.04)" >&2
fi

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

PLAY="$ROOT/build/play-$VARIANT"
mkdir -p "$PLAY"

if [[ $VARIANT == original ]]; then
    if [[ -f "$ROOT/work/extracted/overlander.stx" ]]; then
        IMG="$ROOT/work/extracted/overlander.stx"
    elif [[ -f "$ROOT/originals/overlander_elite.zip" ]]; then
        IMG="$PLAY/overlander.stx"
        [[ $PRINT == 1 ]] || unzip -p "$ROOT/originals/overlander_elite.zip" overlander.stx > "$IMG"
    else
        echo "Original not found: need work/extracted/overlander.stx or originals/overlander_elite.zip" >&2
        exit 1
    fi
    FASTFDC=no      # the STX protection needs cycle-accurate FDC timing
else
    ZIP="$(ls -1v "$ROOT"/dist/Overlander_floppy_*.zip 2>/dev/null | tail -n 1 || true)"
    [[ -n "$ZIP" ]] || { echo "No packaged floppy in dist/; run tools/package_overlander.py first" >&2; exit 1; }
    IMG="$PLAY/Overlander.st"
    [[ $PRINT == 1 ]] || unzip -p "$ZIP" '*.st' > "$IMG"
    FASTFDC=yes
fi

HATARI="${HATARI:-/home/ryan/Code/AtariST/hattari/build/src/hatari}"
[[ -x "$HATARI" ]] || HATARI="$(command -v hatari || true)"
[[ -n "$HATARI" ]] || { echo "hatari not found (set HATARI=/path/to/hatari)" >&2; exit 1; }

COMMON=(
    --machine "$MACHINE"
    --tos "$TOS"
    --memsize "$RAM"
    --monitor rgb
    --fast-boot yes
    --fastfdc "$FASTFDC"
    --joy1 keys
    --sound 50066
    --confirm-quit no
    --disk-a "$IMG"
)

if [[ $PRINT == 1 ]]; then
    printf '%q ' "$HATARI" "${COMMON[@]}"
    echo
    exit 0
fi

echo "Overlander ($VARIANT) on $MACHINE, ${RAM} KiB, TOS: $(basename "$TOS")"
echo "Image: $IMG"
exec "$HATARI" "${COMMON[@]}"
