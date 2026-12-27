#!/usr/bin/env bash
# Repeat full matches without resetting Hatari. Run ./gb autopilot kick-off-2 first.
set -euo pipefail
cd "$(dirname "$0")/.."
export GB_ROOT="$(cd ../../.. && pwd)"
mode=${1:-alternate}
count=${2:-4}
case "$mode" in
    off|on|alternate) ;;
    *) echo "Usage: $0 [off|on|alternate] [match count]" >&2; exit 2 ;;
esac
[[ "$count" =~ ^[1-9][0-9]*$ ]] || { echo "Use a positive match count" >&2; exit 2; }

bench="$GB_ROOT/.gamebench/kick-off-2"
GB_DEPS="$(python3 - "$bench" <<'PY'
import json
from pathlib import Path
import sys

root = Path(sys.argv[1])
build = json.loads((root / "build.json").read_text())
if build["state"] != "pass":
    sys.exit("Run ./gb autopilot kick-off-2 to obtain a passing build")
print(json.dumps({"build": str(root / build["run"] / "out")}))
PY
)"
GB_OUT="$(mktemp -d "$bench/soak-$mode-XXXXXXXX")"
export GB_DEPS GB_OUT
printf 'Evidence in %s\n' "$GB_OUT"
printf '%s\n' "$GB_DEPS" >"$GB_OUT/build.json"
python3 -u tests/match.py 1024 "$mode" "$count" 2>&1 | tee "$GB_OUT/log.txt"
