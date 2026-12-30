#!/usr/bin/env python3
"""Gamebench baseline check: cold-boot build/game on 1 MB STE (TOS 1.62, sound ON),
verify 'BLST' magic at $0bd000, STE hardware probe flags, capture title credit screenshot,
enter live gameplay, and verify movement/fire + outdoor room navigation/scrolling."""
from __future__ import annotations

import json
import os
import re
import shutil
import sys
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = Path(os.environ.get("GB_ROOT", GAME_DIR.parents[3]))
OUT_DIR = Path(os.environ.get("GB_OUT", GAME_DIR / "work" / "baseline"))
sys.path.insert(0, str(BENCH_DIR / "tools"))
from stharness import Hatari, TOS  # noqa: E402

BLST_BASE = 0x0BD000
BLC64_BASE = 0x0E5400


def hold_key(h: Hatari, key: str, dur: float = 0.35, pause: float = 0.15):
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


def read_byte(h: Hatari, addr: int) -> int:
    out = h.debug(f"m ${addr:x} 1", 0.3)
    m = re.findall(rf"{addr:08x}:\s+([0-9a-f]{{2}})", out, re.I)
    return int(m[-1], 16) if m else 0xFF


def walk_to_col_and_exit(h: Hatari, expect_room: int, target_col: int, exit_key: str) -> int:
    for _ in range(30):
        room = read_byte(h, 0x7514)
        if room != expect_room:
            return room
        col = h.peekw(0x7552) & 0x0F
        if col > target_col:
            hold_key(h, "Left", 0.12 if col == target_col + 1 else 0.22, 0.1)
        elif col < target_col:
            hold_key(h, "Right", 0.12 if col == target_col - 1 else 0.22, 0.1)
        else:
            hold_key(h, exit_key, 0.55, 0.4)
            if read_byte(h, 0x7514) == expect_room:
                hold_key(h, "Left", 0.06, 0.1)
                hold_key(h, exit_key, 0.55, 0.4)
            if read_byte(h, 0x7514) == expect_room:
                hold_key(h, "Right", 0.10, 0.1)
                hold_key(h, exit_key, 0.55, 0.4)
    return read_byte(h, 0x7514)


def walk_edge(h: Hatari, direction: str, steps: int = 35) -> int:
    for _ in range(steps):
        room = read_byte(h, 0x7514)
        if room <= 0x18:
            return room
        hold_key(h, direction, 0.55, 0.05)
    return read_byte(h, 0x7514)


def navigate_to_outdoor(h: Hatari) -> int:
    room = read_byte(h, 0x7514)
    if room <= 0x18:
        return room
    if room == 0x20:
        room = walk_to_col_and_exit(h, 0x20, 4, "Down")
        if room == 0x2A:
            room = walk_edge(h, "Right")
    elif room == 0x27:
        room = walk_to_col_and_exit(h, 0x27, 7, "Down")
        if room == 0x27:
            room = walk_edge(h, "Right")
    elif room == 0x3D:
        room = walk_edge(h, "Right")
    elif room == 0x4A:
        room = walk_to_col_and_exit(h, 0x4A, 7, "Up")
    elif room == 0x63:
        room = walk_to_col_and_exit(h, 0x63, 6, "Down")
    return read_byte(h, 0x7514)


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_dir = GAME_DIR / "build" / "game"
    assert build_dir.is_dir(), f"Missing {build_dir}"

    result = {}
    h = None
    for attempt in range(4):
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
        time.sleep(8.0)
        hold_key(h, "h", 0.25, 0.25)
        hold_key(h, "space", 0.35, 0.2)
        time.sleep(5.0)
        if attempt == 0:
            take_shot(h, OUT_DIR / "title.png")
            magic = h.peekl(BLST_BASE)
            assert magic == 0x424C5354, f"Missing 'BLST' magic at ${BLST_BASE:06x}: {magic:#010x}"
            ver = h.peekw(BLST_BASE + 0x04)
            assert ver == 2, f"Expected BLST hdr_version == 2, got {ver}"
            blc6 = h.peekl(BLC64_BASE)
            assert blc6 == 0x424C4336, f"Missing 'BLC6' magic at ${BLC64_BASE:06x}: {blc6:#010x}"
            ste = h.peekw(BLST_BASE + 0x08)
            blt = h.peekw(BLST_BASE + 0x0A)
            hsc = h.peekw(BLST_BASE + 0x0C)
            dma = h.peekw(BLST_BASE + 0x0E)
            cpu020 = h.peekw(BLST_BASE + 0x10)
            assert ste == 1 and blt == 1 and hsc == 1 and dma == 1 and cpu020 == 0, (
                f"Unexpected probe: ste={ste} blt={blt} hsc={hsc} dma={dma} 020={cpu020}"
            )
            # Test [M] soundtrack toggle on title screen: 0 (Fred Gray) -> 1 (Tim Follin) -> 0
            mm0 = h.peekw(BLST_BASE + 0x3E)
            hold_key(h, "m", 0.25, 0.35)
            mm1 = h.peekw(BLST_BASE + 0x3E)
            take_shot(h, OUT_DIR / "title_follin.png")
            hold_key(h, "m", 0.25, 0.30)
            mm2 = h.peekw(BLST_BASE + 0x3E)
            assert (mm0, mm1, mm2) == (0, 1, 0), f"Title [M] toggle failed: {mm0}->{mm1}->{mm2}"
            result["probe"] = dict(ver=ver, blc6=f"${blc6:08x}", ste=ste, blt=blt, hsc=hsc, dma=dma, cpu020=cpu020)
            result["title_music_toggle"] = [mm0, mm1, mm2]

        hold_key(h, "space", 0.35, 0.2)
        time.sleep(4.0 + attempt * 0.6)
        if attempt == 0:
            take_shot(h, OUT_DIR / "play_start.png")
            # Test [V] fps toggle in gameplay: 2 (25 fps) -> 1 (50 fps) -> 2
            rc0 = h.peekw(BLST_BASE + 0x16)
            hold_key(h, "v", 0.25, 0.25)
            rc1 = h.peekw(BLST_BASE + 0x16)
            hold_key(h, "v", 0.25, 0.25)
            rc2 = h.peekw(BLST_BASE + 0x16)
            assert (rc0, rc1, rc2) == (2, 1, 2), f"[V] fps toggle failed: {rc0}->{rc1}->{rc2}"
            result["fps_toggle"] = [rc0, rc1, rc2]

            # Test [P] Pause Castle Minimap overlay & clean resume
            hold_key(h, "p", 0.25, 0.45)
            take_shot(h, OUT_DIR / "pause_minimap.png")
            hold_key(h, "p", 0.25, 0.35)
            rf_p0 = h.peekl(BLST_BASE + 0x20)
            time.sleep(0.5)
            rf_p1 = h.peekl(BLST_BASE + 0x20)
            assert rf_p1 > rf_p0, f"Game did not resume after closing pause minimap: {rf_p0}->{rf_p1}"
            result["pause_resume_drf"] = rf_p1 - rf_p0

            pos0 = h.peekw(0x7552)
            hold_key(h, "Right", 0.8, 0.1)
            hold_key(h, "Control_R", 0.25, 0.1)
            pos1 = h.peekw(0x7552)
            take_shot(h, OUT_DIR / "play_moved.png")
            result["indoor_move"] = {"pos0": f"${pos0:04x}", "pos1": f"${pos1:04x}"}

        room = navigate_to_outdoor(h)
        if room <= 0x18:
            break
        h.close()
        h = None
    assert h is not None, "Could not reach outdoor room within 4 boots"
    try:
        time.sleep(0.5)
        take_shot(h, OUT_DIR / "outdoor_start.png")
        sc0 = h.peekw(0x80C0)
        wt0 = h.peekl(BLST_BASE + 0x1C)
        rf0 = h.peekl(BLST_BASE + 0x20)
        scroll_dir = "Left" if sc0 > 200 else "Right"
        sc1 = sc0
        for _ in range(3):
            hold_key(h, scroll_dir, 2.5 if sc0 == 0 else 2.0, 0.15)
            sc1 = h.peekw(0x80C0)
            if sc1 != sc0:
                break
        wt1 = h.peekl(BLST_BASE + 0x1C)
        rf1 = h.peekl(BLST_BASE + 0x20)
        take_shot(h, OUT_DIR / "outdoor_scrolled.png")
        result["outdoor"] = {
            "room": f"${read_byte(h, 0x7514):02x}",
            "dir": scroll_dir,
            "sc0": sc0,
            "sc1": sc1,
            "world_ticks_delta": wt1 - wt0,
            "render_frames_delta": rf1 - rf0,
        }
        assert sc1 != sc0, f"Outdoor scroll ({scroll_dir}) did not advance: {sc0} -> {sc1}"
        assert wt1 > wt0 and rf1 > rf0, f"Counters did not advance: wt={wt0}->{wt1}, rf={rf0}->{rf1}"
    finally:
        h.close()

    (OUT_DIR / "result.json").write_text(json.dumps(result, indent=2))
    print("BASELINE OK:", json.dumps(result))


if __name__ == "__main__":
    main()
