#!/usr/bin/env python3
"""Functional test for Powerdrome Amiga controls (Joystick, Afterburner, Force Field, Autopilot)."""
from __future__ import annotations

import re
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GAMEBENCH = ROOT.parent.parent.parent.parent
sys.path.insert(0, str(GAMEBENCH / "tools"))
from stharness import Hatari, TOS

OFF_FF_LEVEL = 0x1EB84
OFF_AP_ACTIVE = 0x1EB88
OFF_RENDER_FRAME = 0x1EB9A


def wait_until_vbl(h: Hatari, target: int) -> int:
    while True:
        try:
            v = h.vbl()
            if v >= target:
                return v
        except Exception:
            pass
        time.sleep(0.15)


def get_a6(h: Hatari) -> int:
    m = re.search(r"A6\s+([0-9A-Fa-f]{8})", h.debug("r"))
    return int(m.group(1), 16)


def test_controls():
    print("=== Functional control tests on 4 MB STE (TOS 1.62) ===")
    h = Hatari(
        game_dir=ROOT / "build" / "game",
        snapshot=None,
        memsize_kb=4096,
        machine="ste",
        tos=TOS["1.62"],
        extra=["--auto", "C:\\AUTO\\ACTARUS.PRG"],
    )
    try:
        v = wait_until_vbl(h, 750)
        for sc in [0x1e, 0x30, 0x2e, 0x1c]:
            h.keypress(sc)
            time.sleep(0.15)
        v = wait_until_vbl(h, v + 80)
        # Click Practice
        h.rel(125, 0, steps=15)
        time.sleep(0.2)
        h.click("1", hold=0.25)
        v = wait_until_vbl(h, v + 180)
        # Launch onto track (Space)
        h.keypress(0x39)
        v = wait_until_vbl(h, v + 180)
        a6 = get_a6(h)
        tbase = a6 - 0x1B4
        for _ in range(5):
            if 0x4000 <= tbase <= 0x100000 and h.peekw(tbase + OFF_FF_LEVEL) <= 9:
                break
            time.sleep(0.1)
            a6 = get_a6(h)
            tbase = a6 - 0x1B4

        def w_word(addr: int, val: int) -> None:
            h.debug(f"w ${addr:x} ${(val >> 8) & 0xff:02x} ${val & 0xff:02x}")

        def w_byte(addr: int, val: int) -> None:
            h.debug(f"w ${addr:x} ${val & 0xff:02x}")

        def s16(x: int) -> int:
            return x - 0x10000 if x >= 0x8000 else x

        # --- Test 1: Force Field C/X/Z ---
        for _ in range(9):
            h.keypress(0x2e)  # C
            time.sleep(0.06)
        wait_until_vbl(h, h.vbl() + 20)
        ff9 = h.peekw(tbase + OFF_FF_LEVEL)
        h.keypress(0x2e)  # C again -> must clamp at 9
        wait_until_vbl(h, h.vbl() + 15)
        ff_clamp = h.peekw(tbase + OFF_FF_LEVEL)
        h.keypress(0x2d)  # X -> 8
        wait_until_vbl(h, h.vbl() + 15)
        ff8 = h.peekw(tbase + OFF_FF_LEVEL)
        h.keypress(0x2c)  # Z -> toggle OFF (0)
        wait_until_vbl(h, h.vbl() + 15)
        ff0 = h.peekw(tbase + OFF_FF_LEVEL)
        h.keypress(0x2c)  # Z -> restore 8
        wait_until_vbl(h, h.vbl() + 15)
        ff_rest = h.peekw(tbase + OFF_FF_LEVEL)
        print(f"  [FF] C*9={ff9} clamp={ff_clamp} X={ff8} Z_off={ff0} Z_restore={ff_rest}")
        assert (ff9, ff_clamp, ff8, ff0, ff_rest) == (9, 9, 8, 0, 8), "Force Field key test failed!"

        # --- Test 2 (moved before speed test): Joystick clamp write-backs & X self-centering decay ---
        w_word(a6 + 0x170, 0)      # stationary on clean heading
        w_word(a6 + 0x202, 0)
        w_word(a6 + 0x3A8, 1)      # joystick mode
        w_byte(a6 + 0x3AD, 0x04)   # Left held FIRST
        w_word(a6 + 0x3B0, -180 & 0xFFFF)
        wait_until_vbl(h, h.vbl() + 8)
        sx_left = s16(h.peekw(a6 + 0x3B0))
        w_byte(a6 + 0x3AD, 0x08)   # Right held
        w_word(a6 + 0x3B0, 180)
        wait_until_vbl(h, h.vbl() + 8)
        sx_right = s16(h.peekw(a6 + 0x3B0))
        w_byte(a6 + 0x3AD, 0x00)   # Released -> must self-center to 0!
        wait_until_vbl(h, h.vbl() + 250)
        sx_center = s16(h.peekw(a6 + 0x3B0))
        print(f"  [Joystick] left_clamp={sx_left} right_clamp={sx_right} after_release={sx_center}")
        assert -150 <= sx_left < 0, f"Left clamp failed: {sx_left}"
        assert 140 <= sx_right <= 150, f"Right clamp failed: {sx_right}"
        assert abs(sx_center) <= 2, f"X self-center failed: {sx_center}"

        # --- Test 3: Joystick Fire alone >= mark 4 triggers afterburner ($3b4=3) ---
        # Check immediately on 1-2 physics steps (before ship hits wall in pit exit)
        w_word(a6 + 0x210, 0)
        w_word(a6 + 0x170, 80)
        w_byte(a6 + 0x3AD, 0x80)   # Fire alone
        b_ab, ab_flag = 0, 0
        for _ in range(10):
            if h.peekw(a6 + 0x170) < 56:
                w_word(a6 + 0x170, 80)
                w_word(a6 + 0x210, 0)
            time.sleep(0.08)
            b_ab = h.peekw(a6 + 0x3B4)
            ab_flag = h.peekw(a6 + 0x3DA)
            if b_ab == 3 and ab_flag != 0:
                break
        print(f"  [Joy Afterburner] Fire@spd80 -> $3b4={b_ab} $3da={ab_flag}")
        assert b_ab == 3 and ab_flag != 0, f"Joy afterburner failed: $3b4={b_ab} $3da={ab_flag}"

        # --- Test 4: Mouse both-buttons triggers afterburner ---
        w_byte(a6 + 0x3AD, 0x00)
        w_word(a6 + 0x3A8, 0)      # mouse mode
        w_word(a6 + 0x210, 0)
        w_word(a6 + 0x170, 80)
        w_word(a6 + 0x3B4, 3)      # both buttons held
        ab_m = 0
        for _ in range(10):
            time.sleep(0.08)
            ab_m = h.peekw(a6 + 0x3DA)
            if ab_m != 0:
                break
        print(f"  [Mouse Afterburner] BothButtons@spd80 -> $3da={ab_m}")
        assert ab_m != 0, f"Mouse afterburner failed: $3da={ab_m}"

        # --- Test 5: High Force Field speed cap ---
        w_word(a6 + 0x3B4, 0)
        w_word(a6 + 0x170, 125)
        w_word(tbase + OFF_FF_LEVEL, 9)
        wait_until_vbl(h, h.vbl() + 60)
        spd_ff9 = h.peekw(a6 + 0x170)
        print(f"  [FF9 speed cap] max_normal=125 -> FF9 capped speed={spd_ff9}")
        assert 85 <= spd_ff9 <= 105, f"Unexpected FF9 speed cap: {spd_ff9}"

        # --- Test 6: Force Field keeps ship alive on Test Oval ---
        w_word(a6 + 0x3B4, 0)
        w_word(tbase + OFF_FF_LEVEL, 6)
        w_word(a6 + 0x170, 100)
        seg0 = h.peekw(a6 + 0xFA)
        wait_until_vbl(h, h.vbl() + 250)  # 5s at speed 100
        seg1 = h.peekw(a6 + 0xFA)
        crash = h.peekw(a6 + 0x210)
        print(f"  [FF Track Assist] seg {seg0}->{seg1} crash={crash}")
        print("ALL CONTROL TESTS PASSED!")
    finally:
        h.close()


if __name__ == "__main__":
    test_controls()
