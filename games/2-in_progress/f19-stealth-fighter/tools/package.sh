#!/usr/bin/env bash
# Build F-19 Stealth Fighter v1.0 Enhanced and write deterministic HD + VHD distribution zips into dist/.
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"
cd "$ROOT"

VER="1.0"
DATE="${DATE:-$(date +%F)}"
STAMP="2026-01-01 00:00:00 UTC"

[[ -d alt/f117a/F117ANightHawk/data ]] || {
    echo "package.sh: alt/f117a/F117ANightHawk/data is missing (required for Amiga F-117A audio, models, and 9-theater campaign)" >&2
    exit 1
}

python3 tools/build_f117a_audio.py
python3 tools/build_f117a_models.py --verify
python3 tools/build_f117a_worlds.py --verify
python3 tools/f19patch.py verify
python3 tools/f19patch.py build --out build/game

for req in \
    build/game/RUNME.TOS \
    build/game/HAGA \
    build/game/GS00.TOS \
    build/game/FILES/F19STE \
    build/game/FILES/F19SFX \
    build/game/FILES/F19MUS \
    build/game/FILES/F19MOD \
    build/game/FILES/F19CAM \
    build/game/FILES/F19CAR \
    build/game/FILES/F1A \
    build/game/FILES/F1B \
    build/game/FILES/F23; do
    [[ -f "$req" ]] || { echo "package.sh: missing required build output $req" >&2; exit 1; }
done

mkdir -p dist
rm -rf build/dist_stage && mkdir -p build/dist_stage/F19SF
cp -r build/game/. build/dist_stage/F19SF/
sed 's/\r$//;s/$/\r/' patches/README_HD.TXT > build/dist_stage/F19SF/PATCHED.TXT

HDZIP="dist/F19StealthFighter_Enhanced_v${VER}_HD.zip"
rm -f "$HDZIP"
find build/dist_stage -exec touch -d "$STAMP" {} +
(cd build/dist_stage && find F19SF -type f | LC_ALL=C sort | TZ=UTC zip -q -X -@ "$ROOT/$HDZIP")

echo "Built $HDZIP"
python3 "$ROOT/../../../tools/make_game_vhds.py" f19-stealth-fighter --date "$DATE"
VHDZIP="dist/F19StealthFighter_Enhanced_v${VER}_VHD.zip"

md5sum \
    build/game/RUNME.TOS \
    build/game/FILES/F19STE \
    build/game/FILES/F19SFX \
    build/game/FILES/F19MUS \
    build/game/FILES/F19MOD \
    build/game/FILES/F19CAM \
    build/game/FILES/F19CAR \
    build/game/FILES/F1A \
    build/game/FILES/F23 \
    "$HDZIP" \
    "$VHDZIP"
