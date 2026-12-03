#!/usr/bin/env python3
"""Teleport to sectors in Hatari and capture Filled + Wireframe screenshots."""
from __future__ import annotations

import argparse
import sys
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = GAME_DIR.parent.parent.parent
OUT_DIR = GAME_DIR / "work" / "audit" / "hatari"

sys.path.insert(0, str(BENCH_DIR / "tools"))
import stharness  # noqa: E402


def parse_loc(loc: str) -> tuple[int, int]:
    parts = loc.split("-")
    if len(parts) != 2:
        raise ValueError(f"Invalid sector '{loc}', expected XX-YY")
    return int(parts[0], 10), int(parts[1], 10)


def main() -> int:
    parser = argparse.ArgumentParser(description="Teleport in Mercenary & capture Filled/Wireframe shots")
    parser.add_argument("game", choices=("targ", "second"))
    parser.add_argument("sectors", nargs="+", help="Sector coords XX-YY (e.g. 08-06 10-05)")
    parser.add_argument("--alt", type=int, default=90, help="Altitude (0..255, default 90)")
    args = parser.parse_args()

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    prg = "MERC1.PRG" if args.game == "targ" else "SECOND.PRG"

    h = stharness.Hatari(
        GAME_DIR / "build",
        machine="ste",
        memsize_kb=1024,
        autorun=f"C:\\{prg}",
    )
    try:
        time.sleep(6)
        h.keypress(0x39)  # Space past title
        for _ in range(6):
            time.sleep(8)
            if h.fps(50)["flips"] > 0:
                break
            h.keypress(0x1c)
            time.sleep(0.3)
            h.keypress(0x01)
        time.sleep(16)  # Finish crash landing at 08-08

        for loc in args.sectors:
            sx, sy = parse_loc(loc)
            # Place player in the southern edge of the sector looking North at center (128, 128)
            px = (sx << 16) | 0x8000
            pz = (sy << 16) | 0x2800
            py = args.alt << 8
            def b4(v: int) -> str:
                return f"{(v >> 24) & 0xff:02x} {(v >> 16) & 0xff:02x} {(v >> 8) & 0xff:02x} {v & 0xff:02x}"
            h.debug(f"w 623a6 {b4(px)}")
            h.debug(f"w 623aa {b4(py)}")
            h.debug(f"w 623ae {b4(pz)}")
            h.debug("w 623b7 ff")  # force $446b2 sector reload
            time.sleep(1.0)
            f_path = OUT_DIR / f"{args.game}_{sx:02d}-{sy:02d}_filled.png"
            h.shot(str(f_path))

            h.keypress(0x0f)  # Tab -> wireframe
            time.sleep(0.8)
            w_path = OUT_DIR / f"{args.game}_{sx:02d}-{sy:02d}_wire.png"
            h.shot(str(w_path))

            h.keypress(0x0f)  # Tab -> back to filled
            time.sleep(0.5)
            print(f"Captured {loc}: {f_path.name}, {w_path.name}")
    finally:
        h.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
