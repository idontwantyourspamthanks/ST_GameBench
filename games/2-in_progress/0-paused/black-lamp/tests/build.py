#!/usr/bin/env python3
"""Gamebench build check: assemble bl_ste.s, patch RUNME.TOS & BLAL.FIC, verify round-trip."""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
OUT_DIR = Path(os.environ.get("GB_OUT", GAME_DIR / "work"))
sys.path.insert(0, str(GAME_DIR / "tools"))
import blpatch  # noqa: E402


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out_game = GAME_DIR / "build" / "game"
    info = blpatch.build(out_game, dump_work=True)
    assert info["c3_roundtrip_ok"] is True
    assert 0 < info["blste_bytes"] <= 12288, f"BLSTE.BIN out of range: {info['blste_bytes']}"
    assert 0 < info["blaud_bytes"] <= 43264, f"BLAUD.BIN out of range: {info['blaud_bytes']}"
    assert info["has_c64"] is True, "Missing BLC64.BIN Tim Follin soundtrack!"
    assert 0 < info["blc64_bytes"] <= 11776, f"BLC64.BIN out of range: {info['blc64_bytes']}"
    blc64_hdr = (out_game / "FILES" / "BLC64.BIN").read_bytes()[:4]
    assert blc64_hdr == b"BLC6", f"Bad BLC64.BIN magic: {blc64_hdr!r}"
    (OUT_DIR / "build_info.json").write_text(json.dumps(info, indent=2))
    print("BUILD OK:", json.dumps(info))


if __name__ == "__main__":
    main()
