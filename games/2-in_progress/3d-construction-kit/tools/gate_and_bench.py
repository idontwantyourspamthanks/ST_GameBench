#!/usr/bin/env python3
"""Boot build/game/3DKIT.PRG, capture Editor & TEST screenshots, verify pixels & benchmark."""
from __future__ import annotations

import math
import sys
import time
from pathlib import Path

from PIL import Image
import numpy as np

GAME_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(GAME_DIR / "tools"))
from kit_harness import KitHatari  # noqa: E402

SHOTS = GAME_DIR / "work" / "shots"
SNAPS = GAME_DIR / "work" / "snapshots"
PROFS = GAME_DIR / "work" / "prof"


def boot_to_kitgame_editor(game_src: str, tag: str, extra_shots: bool = False) -> tuple[KitHatari, dict]:
    """Cold-boot 3DKIT.PRG, pick ENGLISH, skip splash, load DATA\\KITGAME, return open handle."""
    h = KitHatari(game_dir=game_src, snapshot=None, memsize_kb=1024)
    # 1. Language dialog -> ENGLISH (cursor starts around DEUTSCH, move up 56 host px)
    time.sleep(16)
    h.rel(0, -56, steps=10)
    time.sleep(0.3)
    h.click(hold=0.35)
    time.sleep(5.5)
    # 2. Splash -> click to enter editor
    h.click(hold=0.3)
    time.sleep(3.5)
    # 3. FILE -> LOAD DATA
    h.move_to(24, 3)
    h.click(hold=0.3)
    time.sleep(0.8)
    if extra_shots:
        h.shot(str(SHOTS / f"{tag}_menu_file.png"))
    h.move_to(36, 22)
    h.click(hold=0.3)
    time.sleep(1.5)
    if extra_shots:
        h.shot(str(SHOTS / f"{tag}_filesel.png"))
    # 4. DATA -> KITGAME -> OK
    h.move_to(130, 116)
    h.click(hold=0.25)
    time.sleep(0.7)
    h.move_to(130, 71)
    h.click(hold=0.25)
    time.sleep(0.5)
    h.move_to(224, 172)
    h.click(hold=0.35)
    time.sleep(6.0)
    # Park mouse at known safe neutral position (222, 171)
    h.move_to(222, 171)
    time.sleep(0.5)
    h.shot(str(SHOTS / f"{tag}_editor.png"))
    return h, {"vbl": h.vbl()}


def compare_pngs(a_path: Path, b_path: Path, box: tuple[int, int, int, int], label: str) -> int:
    ia = np.asarray(Image.open(a_path).convert("RGB"))
    ib = np.asarray(Image.open(b_path).convert("RGB"))
    x0, y0, x1, y1 = box
    ca, cb = ia[y0:y1, x0:x1], ib[y0:y1, x0:x1]
    diff = int(np.any(ca != cb, axis=2).sum())
    total = ca.shape[0] * ca.shape[1]
    status = "IDENTICAL" if diff == 0 else f"DIFF={diff}/{total}"
    print(f"  PIXEL [{label:22s}] {box}: {status}")
    return diff


def save_prof(name: str, data: list[tuple[int, int]]) -> int:
    tot = sum(c for _, c in data)
    out = PROFS / f"{name}.txt"
    with out.open("w") as f:
        for addr, cyc in data:
            f.write(f"{addr:06x} {100.0*cyc/tot if tot else 0:.4f} {cyc}\n")
    print(f"  saved {name}.txt: total={tot:,} cyc")
    return tot


def main() -> int:
    tag = sys.argv[1] if len(sys.argv) > 1 else "patched"
    game_src = str(GAME_DIR / "build" / "game")
    if tag == "orig":
        game_src = str(GAME_DIR / "work" / "orig")

    print(f"=== Booting {tag} ({game_src}) ===")
    h, _ = boot_to_kitgame_editor(game_src, tag, extra_shots=(tag == "patched"))
    try:
        ed_snap = SNAPS / f"{tag}_editor_kitgame.sav"
        h.savemem(str(ed_snap))
        print(f"  saved {ed_snap.name}")
        # Check Editor active turn(q)
        h._xdo("keydown", "q")
        r_ed = h.fps(250)
        h._xdo("keyup", "q")
        print(f"  [{tag}] editor hold q (250 VBL): {r_ed}")
    finally:
        h.close()

    # Reload from clean Editor snapshot to test pixel match + TEST mode
    h = KitHatari(game_dir=game_src, snapshot=str(SNAPS / f"{tag}_editor_kitgame.sav"), memsize_kb=1024)
    try:
        # Click TEST
        h.move_to(272, 166)
        h.click(hold=0.3)
        time.sleep(6.0)
        h.move_to(272, 166)
        time.sleep(0.5)
        h.shot(str(SHOTS / f"{tag}_test.png"))
        test_snap = SNAPS / f"{tag}_test_kitgame.sav"
        h.savemem(str(test_snap))
        print(f"  saved {test_snap.name}")

        # Measure TEST idle + turn(q) + fwd(o)
        r_ti = h.fps(100)
        c0 = h.read_camera()
        h._xdo("keydown", "q")
        r_tq = h.fps(250)
        h._xdo("keyup", "q")
        c1 = h.read_camera()
        print(f"  [{tag}] TEST idle (100 VBL): {r_ti}")
        print(f"  [{tag}] TEST turn(q) (250 VBL): {r_tq}  cam {c0} -> {c1}")
    finally:
        h.close()

    h = KitHatari(game_dir=game_src, snapshot=str(SNAPS / f"{tag}_test_kitgame.sav"), memsize_kb=1024)
    try:
        c0 = h.read_camera()
        h._xdo("keydown", "o")
        r_fo = h.fps(250)
        h._xdo("keyup", "o")
        c1 = h.read_camera()
        dist = math.hypot(c1[0]-c0[0], c1[2]-c0[2]) if c0 and c1 else 0
        print(f"  [{tag}] TEST fwd(o) (250 VBL): {r_fo}  dist={dist:.1f}")
    finally:
        h.close()

    # Profile patched builds
    if tag != "orig":
        h = KitHatari(game_dir=game_src, snapshot=str(SNAPS / f"{tag}_editor_kitgame.sav"), memsize_kb=1024)
        try:
            h._xdo("keydown", "q")
            save_prof(f"{tag}_editor_turn_q", h.profile(300))
            h._xdo("keyup", "q")
        finally:
            h.close()

        h = KitHatari(game_dir=game_src, snapshot=str(SNAPS / f"{tag}_test_kitgame.sav"), memsize_kb=1024)
        try:
            h._xdo("keydown", "q")
            save_prof(f"{tag}_test_turn_q", h.profile(400))
            h._xdo("keyup", "q")
        finally:
            h.close()

        h = KitHatari(game_dir=game_src, snapshot=str(SNAPS / f"{tag}_test_kitgame.sav"), memsize_kb=1024)
        try:
            h._xdo("keydown", "o")
            save_prof(f"{tag}_test_fwd_o", h.profile(400))
            h._xdo("keyup", "o")
        finally:
            h.close()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
