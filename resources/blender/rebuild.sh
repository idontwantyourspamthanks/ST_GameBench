#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
python3 atari-st/scripts/generate_textures.py
python3 atari-sc1224/scripts/generate_textures.py
for model in 520STFM 1040STFM 520STE 1040STE; do
    blender -b --python-exit-code 1 -P atari-st/scripts/build_atari_520stfm.py -- --model "$model"
done
blender -b --python-exit-code 1 -P atari-sc1224/scripts/build_atari_sc1224.py
blender -b --python-exit-code 1 -P build_peripherals.py
blender -b --python-exit-code 1 -P studio.py
blender -b --python-exit-code 1 -P verify.py
