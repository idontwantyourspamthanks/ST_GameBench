#!/usr/bin/env bash
# Build Sensible Kick Off v1.0 and package deterministic HD + VHD zips into dist/.
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"
cd "$ROOT"

VER="1.0"
DATE="${DATE:-$(date +%F)}"
STAMP="2026-01-01 00:00:00 UTC"

python3 tools/skopatch.py

mkdir -p dist
rm -rf build/dist_stage && mkdir -p build/dist_stage/SENSKO
cp -r build/game/. build/dist_stage/SENSKO/
sed 's/$/\r/' patches/README_HD.TXT > build/dist_stage/SENSKO/PATCHED.TXT

HDZIP="dist/SensibleKickOff_v${VER}_HD.zip"
rm -f "$HDZIP"
find build/dist_stage -exec touch -d "$STAMP" {} +
(cd build/dist_stage && find SENSKO -type f | LC_ALL=C sort | TZ=UTC zip -q -X -@ "$ROOT/$HDZIP")

echo "Built $HDZIP"
python3 "$ROOT/../../../tools/make_game_vhds.py" sensible-kick-off --date "$DATE"
VHDZIP="dist/SensibleKickOff_v${VER}_VHD.zip"
md5sum build/game/FILES/SKOSTE.STE build/game/FILES/SKOSND.SND build/game/FILES/SKOSPR.SPR build/game/FILES/SKOPIT0.STE build/game/FILES/SKOMUS.SMU build/game/KICKOFF2.PCH "$HDZIP" "$VHDZIP"
