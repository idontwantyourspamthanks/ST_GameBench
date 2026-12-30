#!/usr/bin/env bash
# Build Brutal Kick Off v1.0 and package deterministic HD + VHD zips into dist/.
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"
cd "$ROOT"

VER="1.0"
DATE="${DATE:-$(date +%F)}"
STAMP="2026-01-01 00:00:00 UTC"

python3 tools/bkopatch.py

mkdir -p dist
rm -rf build/dist_stage && mkdir -p build/dist_stage/BRUTALKO
cp -r build/game/. build/dist_stage/BRUTALKO/
sed 's/$/\r/' patches/README_HD.TXT > build/dist_stage/BRUTALKO/PATCHED.TXT

HDZIP="dist/BrutalKickOff_v${VER}_HD.zip"
rm -f "$HDZIP"
find build/dist_stage -exec touch -d "$STAMP" {} +
(cd build/dist_stage && find BRUTALKO -type f | LC_ALL=C sort | TZ=UTC zip -q -X -@ "$ROOT/$HDZIP")

echo "Built $HDZIP"
python3 "$ROOT/../../../tools/make_game_vhds.py" brutal-kick-off --date "$DATE"
VHDZIP="dist/BrutalKickOff_v${VER}_VHD.zip"
md5sum build/game/FILES/BKOSTE.STE build/game/FILES/SB2SIM.SB2 build/game/FILES/SB2STA.SB2 build/game/FILES/BKOSPR32.SPR build/game/FILES/BKOSPR16.SPR build/game/FILES/BKOSND.SND build/game/FILES/BKOPIT0.STE "$HDZIP" "$VHDZIP"
