#!/usr/bin/env python3
"""Headless Hatari verification for Speedball 2: Brutal Deluxe (STe Enhanced).

Boots build/SPEEDB2/ on 1 MB STE (TOS 1.62), navigates through HAGA splash ->
intro -> title -> SELECT GAME -> SELECT MATCH -> PRACTICE arena, captures
screenshots, and reads the live telemetry struct at $0b8000.
"""
from __future__ import annotations

import struct
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
BENCH = HERE.parents[3]
sys.path.insert(0, str(BENCH / "tools"))
from stharness import Hatari, TOS


def read_telemetry(h: Hatari, td: Path, label: str) -> dict:
    p = td / "telem.bin"
    h.dump(str(p), 0xB8000, 0x40)
    d = p.read_bytes()
    magic = d[:4]
    has_dma, has_blt, has_bank, prio = struct.unpack(">HHHH", d[0x10:0x18])
    c_sfx, c_dma, c_blta, c_blts, c_tick = struct.unpack(">IIIII", d[0x18:0x2C])
    hooks = struct.unpack(">H", d[0x2C:0x2E])[0]
    print(f"[{label}] magic={magic!r} has_dma={has_dma} has_blt={has_blt} has_bank={has_bank} "
          f"hooks=0x{hooks:02x} prio={prio}")
    print(f"          sfx_calls={c_sfx} dma_plays={c_dma} blt_arena={c_blta} blt_spr={c_blts} tick={c_tick}")
    return dict(magic=magic, has_dma=has_dma, has_blt=has_blt, has_bank=has_bank,
                hooks=hooks, sfx_calls=c_sfx, dma_plays=c_dma,
                blt_arena=c_blta, blt_spr=c_blts, tick=c_tick)


def main() -> None:
    game_dir = GAME / "build/SPEEDB2"
    work = GAME / "work"
    work.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as td:
        tdp = Path(td)
        h = Hatari(game_dir=game_dir, snapshot=None, machine="ste",
                   memsize_kb=1024, tos=TOS["1.62"], autorun="C:\\RUNME.TOS",
                   extra=["--joy1", "keys"])
        try:
            # Boot recipe: wait for HAGA HW detect, dismiss HAGA, skip intro cleanly
            time.sleep(12.0)
            h.key("space", hold=0.3)        # dismiss HAGA HW detect screen
            time.sleep(16.0)
            # Send several space + fire taps to skip the full Bitmap Brothers intro
            for _ in range(4):
                h.key("space", hold=0.3)
                time.sleep(1.5)
            h.shot(str(work / "ste_title.png"))
            read_telemetry(h, tdp, "after_intro")

            # Advance title -> SELECT GAME -> SELECT MATCH -> PRACTICE -> arena
            for _ in range(3):
                h.key("Control_R", hold=0.4)
                time.sleep(3.0)
            h.key("Return", hold=0.4)
            time.sleep(3.0)
            h.key("Control_R", hold=0.4)
            time.sleep(3.0)
            h.key("Control_R", hold=0.4)
            time.sleep(8.0)
            h.key("Up", hold=0.3)
            time.sleep(0.5)
            h.key("Control_R", hold=0.4)
            time.sleep(10.0)

            h.shot(str(work / "ste_menu.png"))
            read_telemetry(h, tdp, "at_menu")

            # From SELECT GAME -> 1 PLAYER GAME -> SELECT MATCH -> PRACTICE -> live arena
            h.key("Control_R", hold=0.4)
            time.sleep(6.0)
            h.key("Up", hold=0.3)
            time.sleep(0.6)
            h.key("Control_R", hold=0.4)
            time.sleep(10.0)
            h.key("Control_R", hold=0.4)
            time.sleep(8.0)

            h.shot(str(work / "ste_arena.png"))
            read_telemetry(h, tdp, "in_arena")

            # Move right & press fire for 3s to trigger scrolling + sprite blits + SFX
            h.key("Right", hold=1.5)
            h.key("Control_R", hold=0.3)
            h.key("Down", hold=1.0)
            h.key("Left", hold=1.5)
            h.shot(str(work / "ste_arena_scroll.png"))
            t = read_telemetry(h, tdp, "after_scroll")
            # Also verify $0bc000 SFX bank magic
            sp = tdp / "sfx_hdr.bin"
            h.dump(str(sp), 0xBC000, 0x10)
            sd = sp.read_bytes()
            print(f"[sfx_bank] $0bc000 magic={sd[:4]!r} hex={sd[:12].hex()}")
        finally:
            h.close()


if __name__ == "__main__":
    main()
