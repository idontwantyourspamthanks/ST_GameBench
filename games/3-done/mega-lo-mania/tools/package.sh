#!/usr/bin/env bash
# Package Mega Lo Mania Enhanced v1.1 (HD zip + standalone bootable .vhd zip + 3-disk floppy set).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BENCH_DIR="$(cd "$GAME_DIR/../../../.." && pwd)"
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
Mega Lo Mania Enhanced v1.1 (enhanced by dad_prg)
=================================================

Requirements:
  - Atari STE, Mega STE, or Falcon 030 (1 MB+ RAM; 2 MB+ recommended for
    full RAM-preloaded Amiga speech; 1 MB STEs use the built-in 72 KB
    4-bit IMA-ADPCM LRU speech cache with zero DMA pauses on hits).
  - Hard disk (or standalone .vhd image) with TOS 1.62 / 2.06 / 4.02.

Launch:
  - Run MLM\MLM.PRG from GEM Desktop (or auto-boot the standalone .vhd).

New Features (v1.1):
  - Amiga Intro MOD (WARINTRO.MOD) on Stereo STE DMA: replaces ST W.MOD +
    TRACKER.ROT (saving ~32 KB RAM & disk) with full M.K. stereo playback.
  - Stereo STE DMA + Sector-X Panning: authentic Amiga L-R-R-L MOD mixing
    at 12.5 kHz stereo (STE) or 25 kHz stereo (16 MHz Mega STE / Falcon),
    plus left-to-right SFX panning by sector column 0..3.
  - Full STE Blitter Offload: >16 px masked sprites ($004e6a) now use the
    STE Blitter in shared-bus mode alongside <=16 px sprites & copies.
  - 1 MB Speech 4-bit IMA-ADPCM LRU Cache: 72 KB compacting LRU cache
    (pre-warmed with 8 common phrases on HD boot) eliminates disk pauses.
  - RTS Hotkeys & Shift+Click +-10 Men: instant panel & sector navigation
    plus Shift+Click bulk men allocation (synced in multiplayer).
  - Bare-Metal MFP RS-232 (19200 8N1) Multiplayer + WiFi232/Zimodem Modal:
    toggle LINK: MIDI RING / LINK: RS-232 19200 in the Multiplayer Lobby.
    Click MODEM to send AT commands (ATDT host:port, ATA, AT&K0) for real-
    hardware Internet multiplayer via WiFi232 / Zimodem!

In-Game Hotkeys:
  - Tab          : Cycle owned sectors
  - B/M/R/F/H/D/E: Sector panels (Build/Mine/Lab/Factory/Tower/Def/Army)
  - Q / Esc      : Back to Sector Overview
  - Shift+Click  : Allocate / remove +-10 men
  - Space        : Pause / Unpause (1P)
  - 1 / 2 / 3    : Game Speed (1P)
  - + / -        : Speed Up / Down (1P)
  - A            : Cycle AI Difficulty (Normal / Smart / Brutal)
  - T or C       : Open In-Game Chat (Multiplayer)
EOF

HD_ZIP="$DIST_DIR/MegaLoMania_Enhanced_v1.1_HD.zip"
(cd "$TMP" && zip -9 -r "$HD_ZIP" "MLM")
echo "Built $HD_ZIP ($(stat -c%s "$HD_ZIP") bytes)"

python3 "$BENCH_DIR/tools/make_game_vhds.py" mega-lo-mania
python3 "$SCRIPT_DIR/mkfloppy.py"
python3 "$BENCH_DIR/tools/check_floppy.py" "$DIST_DIR/MegaLoMania_Enhanced_v1.1_Floppy.zip"
ls -lh "$DIST_DIR"
