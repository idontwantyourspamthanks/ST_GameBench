#!/usr/bin/env python3
"""Baseline Mission 1 gameplay & timing route for Double Dragon (1 MB STE, TOS 1.62)."""
from __future__ import annotations

import json
import os
import struct
import sys
import time
from pathlib import Path

ROOT = Path(os.environ["GB_ROOT"])
OUT = Path(os.environ["GB_OUT"])
DEPS = json.loads(os.environ["GB_DEPS"])
GAME = Path(DEPS["build"]) / "game"

sys.path.insert(0, str(ROOT / "tools"))
from gameplay import HatariControls, Route  # noqa: E402
from stharness import Hatari, TOS  # noqa: E402

PLAYFIELD = {"playfield": (128, 120, 384, 220)}


class DoubleDragonControls(HatariControls):
    def __init__(self, h: Hatari) -> None:
        super().__init__(
            h,
            {
                "space": "space",
                "start1": "1",
                "left": "Left",
                "right": "Right",
                "up": "Up",
                "down": "Down",
                "fire": "Control_R",
            },
        )

    def observe(self) -> dict:
        p1 = self.read(0x2955C, 0x26, wait=0.25)
        cam = self.read(0x21E22, 8, wait=0.2)
        sysv = self.read(0x22000, 4, wait=0.2)
        hud = self.read(0x1F32C, 12, wait=0.2)
        act, _, x, y, z = struct.unpack(">HHHHH", p1[:10])
        hp = struct.unpack(">H", p1[0x12:0x14])[0]
        state, sub, frame = struct.unpack(">BBH", p1[0x14:0x18])
        fn = struct.unpack(">I", p1[0x22:0x26])[0]
        tx, fx, ty, fy = struct.unpack(">HHHH", cam)
        memtop = struct.unpack(">I", sysv)[0]
        score1, score2, lives1, lives2, credits = struct.unpack(">IIBBB", hud[:11])
        return {
            "memtop": memtop,
            "act": act,
            "x": x,
            "y": y,
            "z": z,
            "hp": hp,
            "state": state,
            "sub": sub,
            "frame": frame,
            "fn": fn,
            "scroll_x": tx * 16 + fx,
            "scroll_y": ty * 16 + fy,
            "score1": score1,
            "score2": score2,
            "lives1": lives1,
            "lives2": lives2,
            "credits": credits,
        }


def navigate_to_mission1(route: Route) -> dict:
    # 1. Wait until DDM starts (memtop initialized to $080000), nudging space through HAGA.
    route.until("ddm_started", lambda s: s["memtop"] == 0x80000, timeout=35, nudge="space", interval=0.8)
    # 2. Wait on cover art briefly, dismiss with space, then wait for title screen & press 1.
    time.sleep(10)
    route.tap("space", 0.2)
    end = time.monotonic() + 55
    while True:
        st = route.adapter.observe()
        route.record("sample", label="mission1", state=st)
        if st["act"] == 1 and st["fn"] == 0x15574:
            route.record("checkpoint", label="mission1", state=st)
            print("mission1", st)
            return st
        if time.monotonic() >= end:
            route.record("timeout", label="mission1", state=st)
            raise TimeoutError(f"mission1: {st}")
        route.tap("start1", 0.2)
        time.sleep(1.0)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    h = Hatari(
        game_dir=GAME,
        snapshot=None,
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        sound=50066,
        flip_reg="($ff8203).b",
        extra=["--joy1", "keys"],
    )
    try:
        route = Route(DoubleDragonControls(h), OUT)
        start = navigate_to_mission1(route)
        route.require("p1 starts near garage", 80 <= start["x"] <= 120 and start["hp"] > 0, state=start)

        # Measure real double-buffered frame rate (flips $ff8203 between $02 and $80).
        fps_info = h.fps(120)
        route.record("fps", **fps_info)
        print("baseline fps:", fps_info)
        route.require("double buffer flips observed", fps_info["flips"] >= 10, fps=fps_info)

        r_start = route.capture("start", PLAYFIELD)

        with route.hold("right"):
            after_right = route.until("moved_right", lambda s: s["x"] >= start["x"] + 28, timeout=10, interval=0.12)
        r_right = route.capture("after_right", PLAYFIELD)
        route.require("playfield changed moving right", r_start != r_right)

        with route.hold("left"):
            after_left = route.until("moved_left", lambda s: s["x"] <= after_right["x"] - 20, timeout=10, interval=0.12)
        route.capture("after_left", PLAYFIELD)

        route.tap("fire", 0.25)
        time.sleep(0.3)
        route.capture("after_fire", PLAYFIELD)

        metrics = {
            "fps": fps_info,
            "start_x": start["x"],
            "right_x": after_right["x"],
            "left_x": after_left["x"],
            "delta_right": after_right["x"] - start["x"],
            "delta_left": after_left["x"] - after_right["x"],
        }
        (OUT / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n")
        print("metrics:", json.dumps(metrics))
    finally:
        h.close()


if __name__ == "__main__":
    main()
