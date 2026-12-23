"""Build in Gamebench scratch space. Never run package.sh against dist here."""
import os
from pathlib import Path
import shutil
import subprocess
import sys

out = Path(os.environ["GB_OUT"])
for name in ("patches", "tools", "originals", "work/amiga/extracted"):
    shutil.copytree(name, out / name)
for tool in ("ko2patch.py", "mkfloppy.py"):
    subprocess.run([sys.executable, out / "tools" / tool], check=True)
archives = sorted((out / "dist").glob("*Floppy.zip"))
assert len(archives) == 2
subprocess.run([sys.executable, Path(os.environ["GB_ROOT"]) / "tools/check_floppy.py",
                *archives], check=True)
for variant in ("game", "floppy", "floppy_1mb"):
    files = out / "build" / variant / "FILES"
    low = variant == "floppy_1mb"
    assert (files / "KO2LOW.STE").exists() == low
    assert (files / "KO2STE.STE").exists() != low
    assert (b"KO2LOW.STE" in (files / "K2LA").read_bytes()) == low
