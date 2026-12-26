#!/usr/bin/env python3
"""Gamebench baseline check: cold-boot build/game on 1 MB STE (TOS 1.62, sound ON),
enable trainer 'l', dismiss PACK THEM BAGS., verify 'FIST' marker + STE probe + play=1,
measure decoupled logic Hz / render fps via $0a004e/$0a0052, and verify Right/Left scroll."""
from __future__ import annotations

import json
import os
import re
import shutil
import sys
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = Path(os.environ.get("GB_ROOT", GAME_DIR.parents[2]))
OUT_DIR = Path(os.environ.get("GB_OUT", GAME_DIR / "work" / "baseline"))
sys.path.insert(0, str(BENCH_DIR / "tools"))
from stharness import Hatari, TOS  # noqa: E402


def hold_key(h: Hatari, key: str, dur: float = 0.35, pause: float = 0.2):
    h._xdo("keydown", key)
    time.sleep(dur)
    h._xdo("keyup", key)
    if pause:
        time.sleep(pause)


def take_shot(h: Hatari, out_path: Path):
    out_path.parent.mkdir(parents=True, exist_ok=True)
    before = set((h.R / "shots").glob("*.png"))
    h.cmd("hatari-shortcut screenshot")
    for _ in range(30):
        time.sleep(0.1)
        after = sorted(set((h.R / "shots").glob("*.png")) - before)
        if after:
            shutil.copy2(after[-1], out_path)
            return
    raise RuntimeError(f"Screenshot timeout: {out_path}")


def parse_counters(out: str) -> tuple[int, int, int, int]:
    m_lr = re.findall(r"000a004e:\s+((?:[0-9a-f]{2}\s+){8})", out, re.I)[-1].split()
    logic = int("".join(m_lr[0:4]), 16)
    render = int("".join(m_lr[4:8]), 16)
    m_cx = re.findall(r"00002108:\s+([0-9a-f]{2})\s+([0-9a-f]{2})", out, re.I)[-1]
    cam_x = int(m_cx[0] + m_cx[1], 16)
    vbl = int(re.findall(r"#(\d+) \(dec\)", out)[-1])
    return vbl, logic, render, cam_x


def read_counters(h: Hatari) -> tuple[int, int, int, int]:
    f = h.R / "cnt.cmd"
    f.write_text("m $a004e 8\nm $2108 2\ne VBL\n")
    v = h.vbl()
    start = len(h._logtext())
    h.cmd(f"hatari-debug b VBL > {v + 2} :trace :once :file {f}")
    out = h._wait_removed(start, timeout=30)
    return parse_counters(out)


def boot_to_play(h: Hatari, trainer_keys: tuple[str, ...] = ("l",)):
    # Boot sequence verified on 1 MB STE TOS 1.62
    time.sleep(8.0)
    for k in trainer_keys:
        hold_key(h, k, 0.25, 0.25)
    hold_key(h, "space", 0.35)
    time.sleep(10.0)
    hold_key(h, "space", 0.35)
    time.sleep(5.0)
    hold_key(h, "Control_R", 0.35)
    time.sleep(5.0)
    hold_key(h, "Control_R", 0.45)
    time.sleep(11.5)
    # Dismiss PACK THEM BAGS.
    hold_key(h, "Control_R", 0.35)
    time.sleep(3.5)


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_dir = GAME_DIR / "build" / "game"
    assert build_dir.is_dir(), f"Missing {build_dir}"
    h = Hatari(
        game_dir=build_dir,
        snapshot=None,
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        files=[p.name for p in build_dir.iterdir()],
        autorun="C:\\RUNME.TOS",
        extra=["--joy1", "keys"],
        sound=True,
    )
    try:
        boot_to_play(h, trainer_keys=("l",))

        magic = h.peekl(0x0A0000)
        assert magic == 0x46495354, f"Missing 'FIST' magic at $0a0000: got {magic:#010x}"
        ste_enabled = h.peekw(0x0A0044)
        cpu020 = h.peekw(0x0A0046)
        has_blt = h.peekw(0x0A0048)
        has_hsc = h.peekw(0x0A004A)
        play_active = h.peekw(0x0A004C)
        assert ste_enabled == 1 and cpu020 == 0 and has_blt == 1 and has_hsc == 1, (
            f"Unexpected probe flags: ste={ste_enabled} 020={cpu020} blt={has_blt} hsc={has_hsc}"
        )
        assert play_active == 1, f"Expected play_active=1, got {play_active}"

        # Measure decoupled logic Hz & render fps over 150 emulated VBLs
        v0, l0, r0, cam_x0 = read_counters(h)
        f = h.R / "cnt.cmd"
        start = len(h._logtext())
        h.cmd(f"hatari-debug b VBL > {v0 + 150} :trace :once :file {f}")
        out = h._wait_removed(start, timeout=90)
        v1, l1, r1, _ = parse_counters(out)
        dv = max(v1 - v0, 1)
        dlogic = l1 - l0
        drender = r1 - r0
        logic_hz = round(dlogic * 50.0 / dv, 2)
        render_fps = round(drender * 50.0 / dv, 2)
        assert 11.5 <= logic_hz <= 13.5, f"logic_hz out of range: {logic_hz} (dlogic={dlogic}, dv={dv})"
        assert 23.5 <= render_fps <= 26.0, f"render_fps out of range: {render_fps} (drender={drender}, dv={dv})"

        take_shot(h, OUT_DIR / "lvl1_start.png")
        h._xdo("keydown", "Right")
        for _ in range(4):
            time.sleep(0.65)
            hold_key(h, "Control_R", 0.12, 0.08)
        time.sleep(0.8)
        h._xdo("keyup", "Right")
        time.sleep(0.3)
        cam_x1 = h.peekw(0x2108)
        take_shot(h, OUT_DIR / "lvl1_right.png")

        h._xdo("keydown", "Left")
        time.sleep(2.0)
        h._xdo("keyup", "Left")
        time.sleep(0.2)
        cam_x2 = h.peekw(0x2108)
        take_shot(h, OUT_DIR / "lvl1_left.png")

        assert cam_x1 > cam_x0 + 50, f"Right movement failed: cam_x {cam_x0} -> {cam_x1}"
        assert cam_x2 < cam_x1 - 30, f"Left movement failed: cam_x {cam_x1} -> {cam_x2}"

        metrics = {
            "magic": f"{magic:#010x}",
            "ste_enabled": ste_enabled,
            "cpu_is_020": cpu020,
            "has_blitter": has_blt,
            "has_hscroll": has_hsc,
            "play_active": play_active,
            "vbls": dv,
            "dlogic": dlogic,
            "drender": drender,
            "logic_hz": logic_hz,
            "render_fps": render_fps,
            "cam_x": {"start": cam_x0, "after_right": cam_x1, "after_left": cam_x2},
        }
        (OUT_DIR / "metrics.json").write_text(json.dumps(metrics, indent=2))
        print("BASELINE OK:", json.dumps(metrics))
    finally:
        h.close()


if __name__ == "__main__":
    main()
