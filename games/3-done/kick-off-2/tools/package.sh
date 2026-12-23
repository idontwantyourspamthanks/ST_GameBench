#!/usr/bin/env bash
# Build Kick Off 2 v1.1.0 STE Enhanced and write deterministic HD + VHD distribution zips into dist/.
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"
cd "$ROOT"

VER="1.1.0"
DATE="${DATE:-$(date +%F)}"
STAMP="2026-01-01 00:00:00 UTC"

python3 tools/ko2patch.py

mkdir -p dist
rm -rf build/dist_stage && mkdir -p build/dist_stage/KICKOFF2
cp -r build/game/. build/dist_stage/KICKOFF2/
sed 's/$/\r/' patches/README_HD.TXT > build/dist_stage/KICKOFF2/PATCHED.TXT

HDZIP="dist/KickOff2_Enhanced_v${VER}_HD.zip"
rm -f "$HDZIP"
find build/dist_stage -exec touch -d "$STAMP" {} +
(cd build/dist_stage && find KICKOFF2 -type f | LC_ALL=C sort | TZ=UTC zip -q -X -@ "$ROOT/$HDZIP")

echo "Built $HDZIP"
python3 "$ROOT/../../../tools/make_game_vhds.py" kick-off-2 --date "$DATE"
VHDZIP="dist/KickOff2_Enhanced_v${VER}_VHD.zip"

python3 tools/mkfloppy.py
FLZIP="dist/KickOff2_Enhanced_v${VER}_Floppy.zip"
LOWZIP="dist/KickOff2_1MB_v${VER}_Floppy.zip"
python3 "$ROOT/../../../tools/check_floppy.py" "$FLZIP" "$LOWZIP"

md5sum build/game/HAGA build/game/FILES/K2LA build/game/FILES/KO2STE.STE build/floppy_1mb/FILES/KO2LOW.STE build/game/FILES/AMIGASND.SND build/game/FILES/AMIGAP0.STE "$HDZIP" "$VHDZIP" "$FLZIP" "$LOWZIP"
