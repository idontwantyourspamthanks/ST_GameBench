#!/usr/bin/env python3
"""Build Double Dragon Arcade into $GB_OUT/game and verify PRG + DATA/ assets."""
from __future__ import annotations

import os
import struct
import subprocess
import sys
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
OUT = Path(os.environ["GB_OUT"]) / "game"
TOOLS = GAME_DIR / "tools"

sys.path.insert(0, str(TOOLS))
from build import REQUIRED_DATA  # noqa: E402


def main() -> None:
    subprocess.run(
        [sys.executable, str(TOOLS / "build.py"), "--out", str(OUT)],
        check=True,
    )

    prg_path = OUT / "DDARCADE.PRG"
    prg = prg_path.read_bytes()
    assert struct.unpack(">H", prg[:2])[0] == 0x601A, "DDARCADE.PRG is not GEMDOS $601a"

    data_dir = OUT / "DATA"
    total = 0
    for name in REQUIRED_DATA:
        p = data_dir / name
        assert p.is_file() and p.stat().st_size > 0, f"Missing/empty {p}"
        total += p.stat().st_size

    print(f"Verified gamebench build at {OUT}: DDARCADE.PRG={len(prg):,} B, DATA={total:,} B")


if __name__ == "__main__":
    main()
