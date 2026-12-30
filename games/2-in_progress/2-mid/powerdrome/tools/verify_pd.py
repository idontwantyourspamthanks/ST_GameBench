#!/usr/bin/env python3
"""Verify patched Powerdrome across ST/STE/Mega STE/TT030/Falcon 030 in Hatari.

Usage:
  python3 tools/verify_pd.py ste|megaste|megaste16|tt|falcon
"""
from __future__ import annotations

import re
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GAMEBENCH = ROOT.parent.parent.parent.parent
sys.path.insert(0, str(GAMEBENCH / "tools"))
from stharness import Hatari, TOS

CONFIGS = {
    "ste":       dict(machine="ste",     memsize_kb=4096,  tos=TOS["1.62"], extra=["--auto", "C:\\AUTO\\ACTARUS.PRG"]),
    "megaste16": dict(machine="megaste", memsize_kb=4096,  tos=TOS["2.06"], extra=["--auto", "C:\\AUTO\\ACTARUS.PRG", "--cpuclock", "16"]),
    "tt":        dict(machine="tt",      memsize_kb=4096,  tos=TOS["3.06"], extra=["--auto", "C:\\AUTO\\ACTARUS.PRG"]),
    "falcon":    dict(machine="falcon",  memsize_kb=14336, tos=TOS["4.02"], extra=["--auto", "C:\\AUTO\\ACTARUS.PRG"]),
}

# Payload offsets (from build/pd_payload.lst)
OFF_FF_LEVEL     = 0x1EB84
OFF_AP_ACTIVE    = 0x1EB88
OFF_RENDER_FRAME = 0x1EB9A


def wait_until_vbl(h: Hatari, target: int, timeout: float = 40.0) -> int:
    t0 = time.time()
    last = 0
    while time.time() - t0 < timeout:
        try:
            v = h.vbl()
            last = v
            if v >= target:
                return v
        except Exception:
            pass
        time.sleep(0.15)
    return last


def get_a6(h: Hatari) -> int:
    out = h.debug("r")
    m = re.search(r"A6\s+([0-9A-Fa-f]{8})", out)
    if not m:
        raise RuntimeError(f"Could not parse A6 from:\n{out}")
    return int(m.group(1), 16)


def main(target: str) -> None:
    cfg = CONFIGS[target]
    out_dir = ROOT / "work" / f"verify_{target}"
    out_dir.mkdir(parents=True, exist_ok=True)
    print(f"=== Verifying Powerdrome on {target} ({cfg['machine']}, {cfg['memsize_kb']} KB) ===")
    h = Hatari(game_dir=ROOT / "build" / "game", snapshot=None, **cfg)
    try:
        # On Mega STE 16 MHz test, simulate user setting 16 MHz + 16 KB cache CPX ($ff8e21 = 3)
        v = wait_until_vbl(h, 750)
        if target == "megaste16":
            h.debug("w $ffff8e21 03")
            print("  Enabled Mega STE 16 MHz + 16 KB cache ($ffff8e21 = $03)")

        h.shot(str(out_dir / "menu_credit.png"))
        # Enter name + Return
        for sc in [0x1e, 0x30, 0x2e, 0x1c]:
            h.keypress(sc)
            time.sleep(0.18)
        v = wait_until_vbl(h, v + 80)
        # Click Practice
        h.rel(125, 0, steps=15)
        time.sleep(0.25)
        h.click("1", hold=0.25)
        v = wait_until_vbl(h, v + 180)
        # Launch onto track (Space)
        h.keypress(0x39)
        v = wait_until_vbl(h, v + 180)
        h.shot(str(out_dir / "track_live.png"))

        # Find a6 cleanly inside race loop
        a6 = get_a6(h)
        tbase = a6 - 0x1B4
        # Sanity check if we caught an interrupt; retry a couple times
        for _ in range(5):
            if 0x4000 <= tbase <= 0x100000 and h.peekw(tbase + OFF_FF_LEVEL) <= 9:
                break
            time.sleep(0.1)
            a6 = get_a6(h)
            tbase = a6 - 0x1B4
        print(f"  a6=0x{a6:x} tbase=0x{tbase:x}")

        # Press C (0x2e) 5 times -> FORCE FIELD: 5 and immediately capture HUD message
        for _ in range(5):
            h.keypress(0x2e)
            time.sleep(0.1)
        time.sleep(0.25)
        ff = h.peekw(tbase + OFF_FF_LEVEL)
        h.shot(str(out_dir / "track_ff5.png"))
        print(f"  After 5x C: pd_ff_level={ff}")

        # Measure render FPS & physics rate over ~4 seconds (steady state on track)
        def snap():
            return (
                h.vbl(),
                h.peekl(0x4BA),
                h.peekl(tbase + OFF_RENDER_FRAME),
                h.peekl(a6 + 0x58),
                h.peekw(a6 + 0x170),
                h.peekw(a6 + 0xFA),
            )

        s0 = snap()
        v_end = s0[0] + 250  # 5.0s @ 50Hz / 4.17s @ 60Hz
        wait_until_vbl(h, v_end)
        s1 = snap()
        dhz = s1[1] - s0[1]
        sec = dhz / 200.0 if dhz else 0.001
        dr = s1[2] - s0[2]
        dp = s1[3] - s0[3]
        print(f"  PERF: dHZ={dhz} ({sec:.2f}s) render={dr} ({dr/sec:.2f} fps) phys={dp} ({dp/sec:.2f} Hz) spd={s1[4]} seg={s1[5]}")
    finally:
        h.close()


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "ste")
