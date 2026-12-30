#!/usr/bin/env python3
"""Verify STE Jaguar Pad Port A (P1) & Port B (P2) arcade 3-button controls."""
from __future__ import annotations

import json
import os
import struct
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(os.environ["GB_ROOT"])
OUT = Path(os.environ["GB_OUT"])
DEPS = json.loads(os.environ["GB_DEPS"])
GAME = Path(DEPS["build"]) / "game"

sys.path.insert(0, str(ROOT / "tools"))
from gameplay import HatariControls, Route  # noqa: E402
from stharness import Hatari, TOS  # noqa: E402

HATARI_JAG_CFG = """\
[Joystick0]
nJoystickMode = 0
[Joystick1]
nJoystickMode = 0
[Joystick2]
nJoystickMode = 2
kUp = Up
kDown = Down
kLeft = Left
kRight = Right
kFire = Right Ctrl
kButtonB = B
kButtonC = C
kButtonOption = O
kButtonPause = P
kButtonStar = F5
kButtonHash = F6
kButton0 = 0
kButton1 = 1
kButton2 = 2
kButton3 = 3
kButton4 = 4
kButton5 = 5
kButton6 = 6
kButton7 = 7
kButton8 = 8
kButton9 = 9
[Joystick3]
nJoystickMode = 2
kUp = W
kDown = S
kLeft = A
kRight = D
kFire = Z
kButtonB = X
kButtonC = V
kButtonOption = M
kButtonPause = L
kButtonStar = F7
kButtonHash = F8
kButton0 = Keypad 0
kButton1 = Keypad 1
kButton2 = Keypad 2
kButton3 = Keypad 3
kButton4 = Keypad 4
kButton5 = Keypad 5
kButton6 = Keypad 6
kButton7 = Keypad 7
kButton8 = Keypad 8
kButton9 = Keypad 9
"""


def find_jag_enabled_addr() -> int:
    """Resolve jag_enabled RAM address from assembled work/dd_ste.bin."""
    dd_ste_path = ROOT / "games" / "2-in_progress" / "double-dragon" / "work" / "dd_ste.bin"
    if dd_ste_path.exists():
        data = dd_ste_path.read_bytes()
        idx = data.find(b"\x8e\x01")
        if idx >= 0:
            pos = data.find(b"\x33\xfc\x00\x01", idx, idx + 0x60)
            if pos >= 0:
                return struct.unpack(">I", data[pos + 4 : pos + 8])[0]
    return 0x0B580A


class JagPadControls(HatariControls):
    def __init__(self, h: Hatari) -> None:
        super().__init__(
            h,
            {
                "space": "space",
                "p1_right": "Right",
                "p1_left": "Left",
                "p1_kick": "Control_R",
                "p1_jump": "b",
                "p1_punch": "c",
                "p1_opt": "o",
                "p1_pause": "p",
                "p2_right": "d",
                "p2_left": "a",
                "p2_kick": "z",
                "p2_jump": "x",
                "p2_punch": "v",
                "p2_opt": "m",
                "p2_pause": "l",
            },
        )

    def read_ent(self, addr: int, wait: float = 0.05) -> dict:
        raw = self.read(addr, 0x26, wait=wait)
        act, _, x, y, z = struct.unpack(">HHHHH", raw[:10])
        hp = struct.unpack(">H", raw[0x12:0x14])[0]
        state = raw[0x14]
        sub = raw[0x15]
        spr = struct.unpack(">H", raw[0x16:0x18])[0]
        fn = struct.unpack(">I", raw[0x22:0x26])[0]
        return {"act": act, "x": x, "y": y, "z": z, "hp": hp, "state": state, "sub": sub, "spr": spr, "fn": fn}

    def observe(self) -> dict:
        sysv = self.read(0x22000, 4, wait=0.1)
        flags = self.read(0x01DFAE, 1, wait=0.05)
        paused = self.read(0x021E1A, 1, wait=0.05)
        p1 = self.read_ent(0x2955C, wait=0.05)
        p2 = self.read_ent(0x29582, wait=0.05)
        return {
            "memtop": struct.unpack(">I", sysv)[0],
            "title_f": flags[0],
            "paused": paused[0],
            "p1": p1,
            "p2": p2,
        }


def wait_idle(ctrl: JagPadControls, ent_addr: int, timeout: float = 2.5) -> dict:
    end = time.monotonic() + timeout
    last = {}
    while time.monotonic() < end:
        last = ctrl.read_ent(ent_addr, wait=0.06)
        if last["state"] in (0x00, 0x0D, 0x0E) and last["z"] <= 4:
            return last
        time.sleep(0.05)
    return last


def poll_states(ctrl: JagPadControls, ent_addr: int, wanted: set[int], polls: int = 20, step: float = 0.04) -> tuple[list[int], dict]:
    seen: list[int] = []
    last: dict = {}
    for _ in range(polls):
        last = ctrl.read_ent(ent_addr, wait=0.02)
        st = last["state"]
        if not seen or seen[-1] != st:
            seen.append(st)
        if st in wanted:
            return seen, last
        time.sleep(step)
    return seen, last


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    jag_en_addr = find_jag_enabled_addr()
    cfg_fd, cfg_path = tempfile.mkstemp(prefix="dd-jag-", suffix=".cfg")
    os.close(cfg_fd)
    Path(cfg_path).write_text(HATARI_JAG_CFG)
    h = Hatari(
        game_dir=GAME,
        snapshot=None,
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        sound=50066,
        flip_reg="($ff8203).b",
        extra=["--configfile", cfg_path],
    )
    try:
        ctrl = JagPadControls(h)
        route = Route(ctrl, OUT)

        # Wait for DDM init
        route.until("ddm_started", lambda s: s["memtop"] == 0x80000, timeout=35, nudge="space", interval=0.8)
        time.sleep(10)
        route.tap("space", 0.2)
        time.sleep(16)

        jag_en = struct.unpack(">H", ctrl.read(jag_en_addr, 2))[0]
        print(f"jag_enabled @ 0x{jag_en_addr:06x} = {jag_en}")
        route.require("jag_enabled == 1 on STE", jag_en == 1, jag_enabled=jag_en)

        # Start 2-Player Mission 1 using Port B Option ('m')!
        end = time.monotonic() + 45
        while True:
            st = ctrl.observe()
            if st["p1"]["act"] == 1 and st["p1"]["fn"] == 0x15574 and st["p2"]["act"] == 1 and st["p2"]["fn"] == 0x15540:
                print("2P Mission 1 active:", st["p1"], st["p2"])
                break
            if time.monotonic() >= end:
                ctrl.screenshot().save(OUT / "timeout.png")
                raise TimeoutError(f"2P start timeout: {st}")
            route.tap("p2_opt", 0.2)
            time.sleep(1.0)

        ctrl.screenshot().save(OUT / "jag_2p_start.png")
        p1_start_x = st["p1"]["x"]
        p2_start_x = st["p2"]["x"]

        # --- Player 1 (Port A) ---
        with route.hold("p1_right"):
            time.sleep(0.8)
        p1_after_r = ctrl.read_ent(0x2955C, wait=0.08)
        p1_dx = p1_after_r["x"] - p1_start_x
        print(f"P1 D-pad right: {p1_start_x} -> {p1_after_r['x']} (dx={p1_dx}, spr=0x{p1_after_r['spr']:x})")

        # P1 Punch (Button C)
        wait_idle(ctrl, 0x2955C)
        route.tap("p1_punch", 0.10)
        p1_punch_seen, p1_punch_st = poll_states(ctrl, 0x2955C, {0x12, 0x13})
        print("P1 Punch seen:", [hex(x) for x in p1_punch_seen])

        # P1 Kick (Button A)
        wait_idle(ctrl, 0x2955C)
        route.tap("p1_kick", 0.10)
        p1_kick_seen, p1_kick_st = poll_states(ctrl, 0x2955C, {0x18, 0x19})
        print("P1 Kick seen:", [hex(x) for x in p1_kick_seen])

        # P1 Jump (Button B)
        wait_idle(ctrl, 0x2955C)
        route.tap("p1_jump", 0.10)
        p1_jump_seen, p1_jump_st = poll_states(ctrl, 0x2955C, {0x1A, 0x1B, 0x1D, 0x1E})
        print("P1 Jump seen:", [hex(x) for x in p1_jump_seen], "z=", p1_jump_st.get("z"))

        # P1 Mid-Air Flying Jump Kick (B, then A mid-air)
        wait_idle(ctrl, 0x2955C)
        route.tap("p1_jump", 0.08)
        time.sleep(0.12)
        route.tap("p1_kick", 0.08)
        p1_jk_seen, p1_jk_st = poll_states(ctrl, 0x2955C, {0x1C, 0x1F}, polls=24)
        ctrl.screenshot().save(OUT / "jag_p1_jumpkick.png")
        print("P1 Mid-Air Jump Kick seen:", [hex(x) for x in p1_jk_seen], "spr=", hex(p1_jk_st.get("spr", 0)))

        # P1 Elbow Smash (simultaneous Back + Punch C chord with --delay 0 so P1 doesn't turn around first)
        p1_elbow_seen: list[int] = []
        p1_elbow_st: dict = {}
        back_btn = "p1_left"
        for attempt in range(3):
            p1_idle = wait_idle(ctrl, 0x2955C)
            back_btn = "p1_right" if p1_idle["spr"] >= 0x3B else "p1_left"
            back_key = ctrl.buttons[back_btn]
            h._xdo("keydown", "--delay", "0", back_key, ctrl.buttons["p1_punch"])
            time.sleep(0.10)
            h._xdo("keyup", "--delay", "0", ctrl.buttons["p1_punch"])
            p1_elbow_seen, p1_elbow_st = poll_states(ctrl, 0x2955C, {0x16, 0x17})
            h._xdo("keyup", "--delay", "0", back_key)
            if set(p1_elbow_seen) & {0x16, 0x17}:
                break
            print(f"  (elbow retry {attempt + 1}: saw {[hex(x) for x in p1_elbow_seen]})")
        print(f"P1 Elbow ({back_btn}+C) seen:", [hex(x) for x in p1_elbow_seen])

        # P1 Pause toggle (Pause button 'p')
        route.tap("p1_pause", 0.15)
        time.sleep(0.25)
        paused_on = ctrl.read(0x021E1A, 1)[0]
        route.tap("p1_pause", 0.15)
        time.sleep(0.25)
        paused_off = ctrl.read(0x021E1A, 1)[0]
        print(f"P1 Pause toggle: on=0x{paused_on:02x} off=0x{paused_off:02x}")

        # --- Player 2 (Port B) ---
        p2_before = wait_idle(ctrl, 0x29582)
        p2_start_x = p2_before["x"]
        with route.hold("p2_right"):
            time.sleep(1.0)
        p2_after_r = ctrl.read_ent(0x29582, wait=0.08)
        p2_dx = p2_after_r["x"] - p2_start_x
        print(f"P2 D-pad right: {p2_start_x} -> {p2_after_r['x']} (dx={p2_dx})")

        p2_punch_seen: list[int] = []
        for attempt in range(3):
            wait_idle(ctrl, 0x29582)
            route.tap("p2_punch", 0.10)
            p2_punch_seen, _ = poll_states(ctrl, 0x29582, {0x12, 0x13})
            if set(p2_punch_seen) & {0x12, 0x13}:
                break
            print(f"  (p2_punch retry {attempt + 1}: saw {[hex(x) for x in p2_punch_seen]})")
        print("P2 Punch seen:", [hex(x) for x in p2_punch_seen])

        wait_idle(ctrl, 0x29582)
        route.tap("p2_kick", 0.10)
        p2_kick_seen, _ = poll_states(ctrl, 0x29582, {0x18, 0x19})
        print("P2 Kick seen:", [hex(x) for x in p2_kick_seen])

        wait_idle(ctrl, 0x29582)
        route.tap("p2_jump", 0.10)
        p2_jump_seen, _ = poll_states(ctrl, 0x29582, {0x1A, 0x1B, 0x1D, 0x1E})
        ctrl.screenshot().save(OUT / "jag_p2_action.png")
        print("P2 Jump seen:", [hex(x) for x in p2_jump_seen])

        metrics = {
            "jag_enabled_addr": hex(jag_en_addr),
            "jag_enabled": jag_en,
            "p1_dx": p1_dx,
            "p1_punch_seen": [hex(x) for x in p1_punch_seen],
            "p1_kick_seen": [hex(x) for x in p1_kick_seen],
            "p1_jump_seen": [hex(x) for x in p1_jump_seen],
            "p1_jump_z": p1_jump_st.get("z"),
            "p1_jumpkick_seen": [hex(x) for x in p1_jk_seen],
            "p1_elbow_seen": [hex(x) for x in p1_elbow_seen],
            "paused_on": hex(paused_on),
            "paused_off": hex(paused_off),
            "p2_dx": p2_dx,
            "p2_punch_seen": [hex(x) for x in p2_punch_seen],
            "p2_kick_seen": [hex(x) for x in p2_kick_seen],
            "p2_jump_seen": [hex(x) for x in p2_jump_seen],
        }
        (OUT / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n")
        print("metrics:", json.dumps(metrics))

        route.require("P1 D-pad right >= 20", p1_dx >= 20, p1_dx=p1_dx)
        route.require("P1 Punch ($12/$13)", bool(set(p1_punch_seen) & {0x12, 0x13}), seen=p1_punch_seen)
        route.require("P1 Kick ($18/$19)", bool(set(p1_kick_seen) & {0x18, 0x19}), seen=p1_kick_seen)
        route.require("P1 Jump ($1a/$1b/$1d/$1e)", bool(set(p1_jump_seen) & {0x1A, 0x1B, 0x1D, 0x1E}), seen=p1_jump_seen)
        route.require("P1 Jump altitude z > 4", (p1_jump_st.get("z") or 0) > 4, z=p1_jump_st.get("z"))
        route.require("P1 Mid-Air Jump Kick ($1c/$1f)", bool(set(p1_jk_seen) & {0x1C, 0x1F}), seen=p1_jk_seen)
        route.require("P1 Elbow Smash ($16/$17)", bool(set(p1_elbow_seen) & {0x16, 0x17}), seen=p1_elbow_seen)
        route.require("Pause toggles ON ($ff)", paused_on == 0xFF, paused_on=paused_on)
        route.require("Pause toggles OFF ($00)", paused_off == 0x00, paused_off=paused_off)
        route.require("P2 D-pad right >= 16", p2_dx >= 16, p2_dx=p2_dx)
        route.require("P2 Punch ($12/$13)", bool(set(p2_punch_seen) & {0x12, 0x13}), seen=p2_punch_seen)
        route.require("P2 Kick ($18/$19)", bool(set(p2_kick_seen) & {0x18, 0x19}), seen=p2_kick_seen)
        route.require("P2 Jump ($1a/$1b/$1d/$1e)", bool(set(p2_jump_seen) & {0x1A, 0x1B, 0x1D, 0x1E}), seen=p2_jump_seen)
    finally:
        h.close()
        Path(cfg_path).unlink(missing_ok=True)


if __name__ == "__main__":
    main()
