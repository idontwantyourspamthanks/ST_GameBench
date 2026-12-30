#!/usr/bin/env bash
# Build Mad Professor Mariarti v1.1 and package deterministic HD + VHD + Floppy zips into dist/.
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"
cd "$ROOT"

VER="1.1"
DATE="${DATE:-$(date +%F)}"
STAMP="2026-01-01 00:00:00 UTC"

python3 tools/build.py

mkdir -p dist
rm -rf build/dist_stage && mkdir -p build/dist_stage/MARIARTI
cp -r build/game/. build/dist_stage/MARIARTI/
sed 's/$/\r/' patches/README_HD.TXT > build/dist_stage/MARIARTI/PATCHED.TXT

HDZIP="dist/MadProfessorMariarti_v${VER}_HD.zip"
rm -f "$HDZIP"
find build/dist_stage -exec touch -d "$STAMP" {} +
(cd build/dist_stage && find MARIARTI -type f | LC_ALL=C sort | TZ=UTC zip -q -X -@ "$ROOT/$HDZIP")

echo "Built $HDZIP"
python3 "$ROOT/../../../../tools/make_game_vhds.py" mad-professor-mariarti --date "$DATE"
VHDZIP="dist/MadProfessorMariarti_v${VER}_VHD.zip"

python3 tools/mkfloppy.py
FLOPPYZIP="dist/MadProfessorMariarti_v${VER}_Floppy.zip"

md5sum build/game/MARIARTI.PRG build/game/ARCPROF.MOD build/game/PROFY.MOD build/game/MPTITLE.MOD "$HDZIP" "$VHDZIP" "$FLOPPYZIP"
