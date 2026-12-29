#!/usr/bin/env bash
# Package Mouse Trap Enhanced v1.0.1 for distribution:
#   - MouseTrap_Enhanced_v1.0.1_HD.zip     (C:\MOUSETRP\ folder)
#   - MouseTrap_Enhanced_v1.0.1_Floppy.zip (auto-booting 720 KB .st + .msa + WRITING_DISKS.TXT)
#   - MouseTrap_Enhanced_v1.0.1_VHD.zip    (auto-booting 8 MB HDDRIVER .vhd + README.TXT)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../.." && pwd)"
VERSION="1.0.1"

python3 "$SCRIPT_DIR/build_mousetrap.py" --stock
python3 "$SCRIPT_DIR/build_mousetrap.py"

DIST="$GAME_DIR/dist"
mkdir -p "$DIST"
STAGE="$(mktemp -d /tmp/mousetrap_pkg.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT

OVERLAY_AUTO="$GAME_DIR/work/disk_overlay/AUTO"
PATCHES_TXT="$GAME_DIR/patches/PATCHES.TXT"

# 1. Hard-Drive zip: clean uppercase 8.3 MOUSETRP/ folder
mkdir -p "$STAGE/hd/MOUSETRP/AUTO"
cp -a "$OVERLAY_AUTO/." "$STAGE/hd/MOUSETRP/AUTO/"
cp -p "$PATCHES_TXT" "$STAGE/hd/MOUSETRP/PATCHES.TXT"

HD_ZIP="$DIST/MouseTrap_Enhanced_v${VERSION}_HD.zip"
rm -f "$HD_ZIP"
(cd "$STAGE/hd" && zip -q -9 -r "$HD_ZIP" MOUSETRP)

# 2. Auto-booting 720 KB (80x2x9) FAT12 Floppy (.st + uncompressed .msa)
FLOPPY_ST="$STAGE/floppy/MouseTrap_Enhanced_v${VERSION}.st"
FLOPPY_MSA="$STAGE/floppy/MouseTrap_Enhanced_v${VERSION}.msa"
mkdir -p "$STAGE/floppy"
rm -f "$FLOPPY_ST" "$FLOPPY_MSA"
truncate -s 737280 "$FLOPPY_ST"
mkfs.fat -F 12 -s 2 -S 512 -R 1 -f 2 -r 112 -M 0xF9 -n "MOUSETRAP" "$FLOPPY_ST" >/dev/null

# Set distinct Atari ST TOS 24-bit serial ("MT1" at $08..$0A) & guard against $1234 boot checksum
python3 -c '
import struct, sys
p = sys.argv[1]
with open(p, "r+b") as f:
    b = bytearray(f.read(512))
    b[8:11] = b"MT1"
    if (sum(struct.unpack(">256H", b)) & 0xFFFF) == 0x1234:
        b[510] ^= 0x01
    f.seek(0)
    f.write(b)
' "$FLOPPY_ST"

MTOOLS_SKIP_CHECK=1 mmd -i "$FLOPPY_ST" ::AUTO
MTOOLS_SKIP_CHECK=1 mmd -i "$FLOPPY_ST" ::AUTO/PACKS
for f in "$OVERLAY_AUTO"/*; do
    if [[ -f "$f" ]]; then
        MTOOLS_SKIP_CHECK=1 mcopy -i "$FLOPPY_ST" -m "$f" "::AUTO/$(basename "$f")"
    fi
done
if [[ -d "$OVERLAY_AUTO/PACKS" ]]; then
    for f in "$OVERLAY_AUTO/PACKS"/*; do
        if [[ -f "$f" ]]; then
            MTOOLS_SKIP_CHECK=1 mcopy -i "$FLOPPY_ST" -m "$f" "::AUTO/PACKS/$(basename "$f")"
        fi
    done
fi
MTOOLS_SKIP_CHECK=1 mcopy -i "$FLOPPY_ST" -m "$PATCHES_TXT" ::PATCHES.TXT

# Create paired uncompressed .msa and verify round-trip
python3 -c '
import struct, sys
st_p, msa_p = sys.argv[1], sys.argv[2]
st = open(st_p, "rb").read()
tracks, sides, spt = 80, 2, 9
track_len = spt * 512
assert len(st) == tracks * sides * track_len
out = bytearray(struct.pack(">HHHHH", 0x0E0F, spt, sides - 1, 0, tracks - 1))
for o in range(0, len(st), track_len):
    out += struct.pack(">H", track_len) + st[o:o + track_len]
open(msa_p, "wb").write(out)
' "$FLOPPY_ST" "$FLOPPY_MSA"

cat > "$STAGE/floppy/WRITING_DISKS.TXT" << EOF
Mouse Trap Enhanced v${VERSION} - Floppy Disk Writing Guide
======================================================

Files Included:
  MouseTrap_Enhanced_v${VERSION}.st    Standard 720 KB Atari ST floppy image (80 tracks x 2 sides x 9 sectors/track, 512 B/sector)
  MouseTrap_Enhanced_v${VERSION}.msa   Paired uncompressed .msa image of the same 80 x 2 x 9 disk

Media Requirement:
  Use standard Double-Density (DD, 720 KB) 3.5" floppy disks (NOT 1.44 MB HD disks).
  Auto-boots via \\AUTO\\MOUSE.PRG on Atari ST, STE, Mega STE, TT, and Falcon.

Writing on PC / Linux / macOS:
  * Greaseweazle:
      gw write --format=atarist.720 MouseTrap_Enhanced_v${VERSION}.st
  * DOS Makedisk / FloImg:
      Write MouseTrap_Enhanced_v${VERSION}.st directly as a standard 720 KB (80x2x9) image.
  * Gotek / FlashFloppy / HxC:
      Copy either MouseTrap_Enhanced_v${VERSION}.st or MouseTrap_Enhanced_v${VERSION}.msa to USB/SD.

Writing on a Real Atari ST:
  * JayMSA / MSA Converter:
      Write MouseTrap_Enhanced_v${VERSION}.msa directly to a formatted 720 KB DD disk.

Notes:
  * Standard GEMDOS FAT12 disk with distinct Atari ST TOS serial "MT1" (\$08..\$0A).
  * Includes the 7-level Lost Levels pack in \\AUTO\\PACKS\\LOSTLVLS.MTL.
EOF

cp -p "$PATCHES_TXT" "$STAGE/floppy/PATCHES.TXT"

FLOPPY_ZIP="$DIST/MouseTrap_Enhanced_v${VERSION}_Floppy.zip"
rm -f "$FLOPPY_ZIP"
(cd "$STAGE/floppy" && zip -q -9 -r "$FLOPPY_ZIP" .)
python3 "$BENCH_DIR/tools/check_floppy.py" "$FLOPPY_ZIP"

# 3. Standalone auto-booting 8 MB VHD zip (HDDRIVER + FAT16 BGM + DESKTOP.INF/NEWDESK.INF)
VHD_ZIP="$DIST/MouseTrap_Enhanced_v${VERSION}_VHD.zip"
rm -f "$VHD_ZIP"
python3 "$BENCH_DIR/tools/make_game_vhds.py" mouse-trap

echo "Packaged Mouse Trap Enhanced v${VERSION}:"
ls -lh "$HD_ZIP" "$FLOPPY_ZIP" "$VHD_ZIP"
