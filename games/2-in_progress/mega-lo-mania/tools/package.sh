#!/usr/bin/env bash
# Package Mega Lo Mania Enhanced v1.0 RC1 (HD zip + standalone bootable .vhd zip).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../.." && pwd)"
DIST_DIR="$GAME_DIR/dist"

python3 "$SCRIPT_DIR/build_hd.py"

rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

TMP="$(mktemp -d /tmp/mlm_pkg.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PKG="$TMP/MLM"
mkdir -p "$PKG/DATA"
cp "$GAME_DIR/build/hd/MLM.PRG" "$PKG/MLM.PRG"
for f in "$GAME_DIR/build/hd/DATA/"*; do
    bn="$(basename "$f")"
    [[ "$bn" == "CUSTOM.MLM" ]] && continue
    cp "$f" "$PKG/DATA/$bn"
done

cat > "$PKG/README.TXT" <<'EOF'
Mega Lo Mania Enhanced v1.0 (enhanced by dad_prg)
=================================================

Requirements:
  - Atari STE, Mega STE, or Falcon 030 (1 MB+ RAM; 2 MB+ recommended for
    RAM-preloaded Amiga speech with zero DMA audio pauses).
  - Hard disk (or standalone .vhd image) with TOS 1.62 / 2.06 / 4.02.

Launch:
  - Run MLM\MLM.PRG from GEM Desktop (or auto-boot the standalone .vhd).

New Features:
  - Amiga Audio on STE/Mega STE/Falcon DMA: 4-channel MOD music, 20 Amiga SFX,
    and 34 Amiga speech phrases.
  - STE Hardware Acceleration & Palettes: STE Blitter sprite/copy offload and
    12-bit Amiga-matched STE/Falcon palettes.
  - Game Setup & AI Difficulty: Select NORMAL, SMART, or BRUTAL AI, plus
    Campaign, 28-island Skirmish grid, or Custom Pack.
  - In-Game Island / Campaign Creator: Accessible from SELECT MODE -> ISLAND
    EDITOR. Design 4x4 islands with auto-tiling, themes, epochs, gods, and
    sector resources; save/load DATA\CUSTOM.MLM on HD or A:\CUSTOM.MLM on a
    720 KB campaign floppy to share levels.
  - 2-4 Player MIDI Ring Multiplayer: Connect 2-4 Atari STs in a MIDI OUT->IN
    ring. Enter MULTIPLAYER to scan for a Host or BECOME HOST, pick gods,
    and play Skirmish/Custom (or 2P Campaign). Press T/C in-game to chat.

In-Game Hotkeys:
  - Space      : Pause / Unpause (1P)
  - 1 / 2 / 3  : Game Speed (1P)
  - + / -      : Speed Up / Down (1P)
  - T or C     : Open In-Game Chat (Multiplayer)
EOF

HD_ZIP="$DIST_DIR/MegaLoMania_Enhanced_v1.0_HD.zip"
(cd "$TMP" && zip -9 -r "$HD_ZIP" "MLM")
echo "Built $HD_ZIP ($(stat -c%s "$HD_ZIP") bytes)"

python3 "$BENCH_DIR/tools/make_game_vhds.py" mega-lo-mania
python3 "$SCRIPT_DIR/mkfloppy.py"
python3 "$BENCH_DIR/tools/check_floppy.py" "$DIST_DIR/MegaLoMania_Enhanced_v1.0_Floppy.zip"
ls -lh "$DIST_DIR"
