"""Run the destructive legacy builder only inside a disposable project."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    stage = Path(tmp)
    for name in ("patches", "tools", "originals", "alt"):
        shutil.copytree(name, stage / name)
    subprocess.run([sys.executable, "tools/godspatch.py"], cwd=stage, check=True)
    build = stage / "build/game"
    for filename in ("START.TOS", "GODSPAT.BIN", "GODSMUSH.BIN", "GODSSFXL.BIN"):
        if not (build / filename).stat().st_size:
            raise ValueError(f"empty {filename}")
    shutil.copytree(build, Path(os.environ["GB_OUT"]) / "game")
