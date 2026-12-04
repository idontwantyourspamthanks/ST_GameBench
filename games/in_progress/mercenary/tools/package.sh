#!/usr/bin/env bash
# Package Mercenary: Escape From Targ & The Second City (HD + 720 KB Floppy + ACSI VHD).
set -euo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd -P)"
REPO="$(cd "$ROOT/../../.." && pwd -P)"
cd "$ROOT"

DATE="${DATE:-$(date +%F)}"
VER="1.0"
NAME="Mercenary"
FOLDER="MERCEN1"
ST_NAME="${NAME}_v${VER}.st"
MSA_NAME="${NAME}_v${VER}.msa"
HDZIP="dist/${NAME}_v${VER}_patched_hd_${DATE}.zip"
FLZIP="dist/${NAME}_v${VER}_patched_floppy_${DATE}.zip"

python3 tools/merc_patch.py build >/dev/null

rm -rf build/dist_stage && mkdir -p "build/dist_stage/hd/$FOLDER" build/dist_stage/floppy dist

# --- 1. Stage HD folder ---
for f in build/*; do [[ -f "$f" ]] && cp "$f" "build/dist_stage/hd/$FOLDER/"; done
cat <<'EOF' | sed 's/$/\r/' > "build/dist_stage/hd/$FOLDER/README.TXT"
Mercenary: Escape From Targ & The Second City — Enhanced Edition v1.0 (dad_prg)

LAUNCHING (Hard Disk / Desktop / VHD):
  Double-click MERC.PRG (or MERC1.PRG) for Escape From Targ,
  or SECOND.PRG for The Second City.

ENHANCEMENTS:
  - Flat-shaded 3D polygons + STE Blitter viewport clear
  - Multi-tab HUD overlay: [M] Map, [I] Inventory, [H] Benson Log,
    [T] Teleports, [?] Controls Quick-Reference
  - ST / STE / Mega STE (16 MHz + cache) / TT (TOS 3.06) / Falcon (TOS 4.04)
EOF

rm -f "$HDZIP"
(cd build/dist_stage/hd && find "$FOLDER" -type f | LC_ALL=C sort | zip -q -X "$ROOT/$HDZIP" -@)

# --- 2. Build 720 KB (80x2x9) Floppy (.st + .msa) ---
ST_PATH="build/dist_stage/floppy/$ST_NAME"
MSA_PATH="build/dist_stage/floppy/$MSA_NAME"
export MTOOLS_SKIP_CHECK=1
mformat -C -f 720 -v MERCEN1 -i "$ST_PATH" ::
mmd -i "$ST_PATH" ::AUTO
mcopy -i "$ST_PATH" build/MERC.PRG ::AUTO/MERC.PRG
for f in build/*; do [[ -f "$f" ]] && mcopy -i "$ST_PATH" "$f" ::; done

python3 - "$ST_PATH" "$MSA_PATH" "MC1" <<'PY'
import struct, sys
from pathlib import Path

st_path, msa_path, serial = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3].encode("ascii")
raw = bytearray(st_path.read_bytes())
assert len(raw) == 80 * 2 * 9 * 512, f"unexpected size {len(raw)}"
raw[8:11] = serial
if (sum(struct.unpack(">256H", raw[:512])) & 0xFFFF) == 0x1234:
    raw[510] ^= 0x01
st_bytes = bytes(raw)
st_path.write_bytes(st_bytes)

spt, sides, tracks = 9, 2, 80
tlen = spt * 512
msa = bytearray(struct.pack(">HHHHH", 0x0E0F, spt, sides - 1, 0, tracks - 1))
for o in range(0, len(st_bytes), tlen):
    msa += struct.pack(">H", tlen) + st_bytes[o:o + tlen]
msa_bytes = bytes(msa)
msa_path.write_bytes(msa_bytes)

# Round-trip verify
rt = bytearray()
pos = 10
for _ in range(tracks * sides):
    (clen,) = struct.unpack_from(">H", msa_bytes, pos)
    pos += 2
    assert clen == tlen
    rt += msa_bytes[pos:pos + clen]
    pos += clen
assert bytes(rt) == st_bytes and pos == len(msa_bytes)
PY

cp "build/dist_stage/hd/$FOLDER/README.TXT" build/dist_stage/floppy/README.TXT
cat <<EOF | sed 's/$/\r/' > build/dist_stage/floppy/WRITING_DISKS.TXT
Mercenary: Escape From Targ & The Second City v${VER} — Floppy Writing Guide

FILES:
  ${ST_NAME}   Raw sector image  (80 tracks x 2 sides x 9 sectors = 737,280 B)
  ${MSA_NAME}  Uncompressed MSA  (80 tracks x 2 sides x 9 sectors = 720 KB DD)

MEDIA:
  Use standard Double-Density (DD, 720 KB) 3.5" floppy disks (NOT 1.44 MB HD).

WRITING ON PC / MAC / LINUX:
  - Greaseweazle:  gw write --format=atarist.720 ${ST_NAME}
  - DOS Makedisk:  makedisk /w ${ST_NAME}
  - FloImg / HxC:  Write ${MSA_NAME} or ${ST_NAME} as 80x2x9 (720 KB) ST/MSA

WRITING ON ATARI ST:
  - JayMSA / MSA Converter: Write ${MSA_NAME} directly to DD floppy in Drive A:.

BOOTING:
  Cold-booting from Drive A: auto-launches AUTO\\MERC.PRG (Escape From Targ).
  To play The Second City, open Drive A: from GEM Desktop and run SECOND.PRG.
EOF

rm -f "$FLZIP"
(cd build/dist_stage/floppy && zip -q -X "$ROOT/$FLZIP" "$ST_NAME" "$MSA_NAME" README.TXT WRITING_DISKS.TXT)
python3 "$REPO/tools/check_floppy.py" "$ROOT/$FLZIP"

# --- 3. Build standalone 8 MB ACSI VHD ---
python3 "$REPO/tools/make_game_vhds.py" mercenary
ls -lh "$HDZIP" "$FLZIP" dist/*vhd*.zip
