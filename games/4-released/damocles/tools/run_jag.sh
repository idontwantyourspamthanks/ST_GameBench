#!/usr/bin/env bash
# Build and launch the Damocles Atari Jaguar port in BigPEmu.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
JAG_DIR="$GAME_DIR/jaguar"

python3 "$JAG_DIR/tools/build_jag.py" >/dev/null
exec flatpak run com.richwhitehouse.BigPEmu "$JAG_DIR/build/damocles.j64" "$@"
