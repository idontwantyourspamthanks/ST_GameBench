#!/usr/bin/env python3
"""Gamebench build check: assemble fi_ste.s, patch RUNME.TOS & FIRA1.FIC, verify round-trip."""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
OUT_DIR = Path(os.environ.get("GB_OUT", GAME_DIR / "work"))
sys.path.insert(0, str(GAME_DIR / "tools"))
import fipatch  # noqa: E402


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    info = fipatch.build(GAME_DIR / "build" / "game", dump_work=True)
    (OUT_DIR / "build_info.json").write_text(json.dumps(info, indent=2))
    print("BUILD OK:", json.dumps(info))


if __name__ == "__main__":
    main()
