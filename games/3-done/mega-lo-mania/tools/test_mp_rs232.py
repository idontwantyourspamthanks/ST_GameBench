#!/usr/bin/env python3
"""2-Player MFP RS-232 ($fffa29, 19200 8N1) null-modem verification for Mega Lo Mania v1.1."""
from __future__ import annotations

import os
import re
import sys
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path

BENCH = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(BENCH / "tools"))
from stharness import Hatari  # noqa: E402

HD_DIR = str(BENCH / "games/2-in_progress/mega-lo-mania/build/hd")
GOD_PTS = [(50, 55), (23, 129)]


def peekb(h: Hatari, addr: int) -> int:
    out = h.debug(f"m ${addr:x} 1", 0.2)
    return int(re.findall(rf"{addr:08x}:\s+([0-9a-f]{{2}})", out, re.I)[-1], 16)


def pokew(h: Hatari, addr: int, val: int) -> None:
    h.debug(f"w ${addr:x} ${(val >> 8) & 0xff:02x} ${val & 0xff:02x}", 0.15)


def wait_for(h: Hatari, cond, timeout: float = 25.0) -> bool:
    t0 = time.time()
    while time.time() - t0 < timeout:
        if cond(h):
            return True
        time.sleep(0.25)
    return False


def click_at(h: Hatari, tx: int, ty: int) -> None:
    h.home()
    dx, dy = int(tx * 2.0), int(ty * 2.0)
    if abs(dx) > 320:
        half = dx // 2
        h.rel(half, dy // 2, steps=10)
        h.rel(dx - half, dy - dy // 2, steps=10)
    else:
        h.rel(dx, dy, steps=10)
    time.sleep(0.15)
    h.click()


@contextmanager
def rs232_pair():
    with tempfile.TemporaryDirectory(prefix="mlm_rs232_") as tmp:
        f01 = Path(tmp) / "rs_0_to_1.fifo"
        f10 = Path(tmp) / "rs_1_to_0.fifo"
        keep_fds = []
        for f in (f01, f10):
            os.mkfifo(f)
            keep_fds.append(os.open(f, os.O_RDWR | os.O_NONBLOCK))
        nodes: list[Hatari] = []
        try:
            for i, (fin, fout) in enumerate([(f10, f01), (f01, f10)]):
                h = Hatari(
                    HD_DIR,
                    machine="ste",
                    memsize_kb=4096,
                    autorun="C:\\MLM.PRG",
                    sound=50066,
                    extra=[
                        "--fast-forward", "on",
                        "--rs232-in", str(fin),
                        "--rs232-out", str(fout),
                    ],
                )
                nodes.append(h)
            yield nodes
        finally:
            for h in nodes:
                h.close()
            for fd in keep_fds:
                os.close(fd)


def main() -> None:
    print("=== SUITE RS-232 (MFP $fffa29, 19200 8N1) ===")
    with rs232_pair() as nodes:
        for i, h in enumerate(nodes):
            assert wait_for(h, lambda x: x.peekl(0xD5000) == 0x4D4C4D48, 25.0), f"Node {i} boot timeout"
            for _ in range(25):
                if h.peekw(0x40EE) != 0 and h.peekl(0xCE81C) != 0x33320:
                    break
                h.click()
                time.sleep(0.3)
            assert h.peekw(0x40EE) != 0, f"Node {i} did not reach SELECT MODE"
            click_at(h, 160, 103)  # MULTIPLAYER
            assert wait_for(h, lambda x: peekb(x, 0xD5315) == 0xFF, 10.0), f"Node {i} not in lobby"
            # Switch transport to RS-232 19200 (click toggle button at 160, 103)
            click_at(h, 160, 103)
            assert wait_for(h, lambda x: peekb(x, 0xD53D0) == 1, 8.0), f"Node {i} did not switch to RS-232!"
            assert wait_for(h, lambda x: peekb(x, 0xD53D2) == 0xFF, 8.0), f"Node {i} MFP USART not active!"

        time.sleep(0.4)
        click_at(nodes[0], 160, 131)  # BECOME HOST
        assert wait_for(nodes[0], lambda x: peekb(x, 0xD5122) == 0xFF and peekb(x, 0xD5315) == 0, 10.0)
        assert wait_for(nodes[1], lambda x: peekb(x, 0xD5319) == 0xFF, 12.0), "Client did not see Host beacon over RS-232!"
        assert wait_for(nodes[1], lambda x: peekb(x, 0xD5315) == 1, 15.0), "Client did not join over RS-232!"
        assert wait_for(nodes[0], lambda x: peekb(x, 0xD5316) == 2, 12.0), "Host NET_NUM_PL != 2!"

        click_at(nodes[0], 160, 131)  # START GAME
        for i, h in enumerate(nodes):
            assert wait_for(h, lambda x: peekb(x, 0xD5120) == 0xFF, 10.0), f"Node {i} NET_ACTIVE not set"

        time.sleep(0.5)
        click_at(nodes[0], *GOD_PTS[0])
        assert wait_for(nodes[1], lambda x: peekb(x, 0xD5121) == 0x01, 10.0), "Client did not see TAKEN over RS-232!"
        click_at(nodes[1], *GOD_PTS[1])
        assert wait_for(nodes[0], lambda x: peekb(x, 0xD502F) == 0xFF, 12.0), "Host did not enter setup!"

        click_at(nodes[0], 188, 148)  # PLAY
        for i, h in enumerate(nodes):
            assert wait_for(h, lambda x: x.peekw(0x17A74) == 1, 15.0), f"Node {i} not in State 1"
        time.sleep(1.5)
        click_at(nodes[0], 47, 155)
        if not wait_for(nodes[0], lambda x: x.peekw(0x17A74) == 2, 4.0):
            click_at(nodes[0], 47, 155)
        for i, h in enumerate(nodes):
            assert wait_for(h, lambda x: x.peekw(0x17A74) == 2, 12.0), f"Node {i} not in State 2"
        time.sleep(0.5)
        for h in nodes:
            pokew(h, 0x17ACA, 100)
        land_secs = []
        for sec in range(16):
            ptr = nodes[0].peekl(0x22F8E + sec * 4)
            if (peekb(nodes[0], ptr + 0x448) & 0x80) and nodes[0].peekw(ptr + 0x3FE) == 4:
                sx = nodes[0].peekw(0x1252C + sec * 4) + 10
                sy = nodes[0].peekw(0x1252C + sec * 4 + 2) + 10
                land_secs.append((sx, sy))
        for i, h in enumerate(nodes):
            click_at(h, land_secs[i][0], land_secs[i][1])
            time.sleep(0.4)
        for i, h in enumerate(nodes):
            assert wait_for(h, lambda x: x.peekw(0x17A74) == 4, 20.0), f"Node {i} did not enter State 4!"
        print("  2P RS-232 reached State 4 with both human gods synced!")
    print("SUITE_RS232_PASSED")


if __name__ == "__main__":
    main()
