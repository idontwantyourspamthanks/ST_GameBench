#!/usr/bin/env python3
"""Full 2P / 3P / 4P MIDI Ring verification suite for Mega Lo Mania.

Usage:
  python3 test_mp_midi.py [--suite 2p|3p|4p|all]
"""
from __future__ import annotations

import argparse
import os
import re
import sys
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path

BENCH = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(BENCH / "tools"))
from stharness import Hatari  # noqa: E402

HD_DIR = str(BENCH / "games/2-in_progress/mega-lo-mania/build/hd")
GOD_PTS = [(50, 55), (23, 129), (295, 78), (295, 170)]


def peekb(h: Hatari, addr: int) -> int:
    out = h.debug(f"m ${addr:x} 1", 0.2)
    b = re.findall(rf"{addr:08x}:\s+([0-9a-f]{{2}})", out, re.I)[-1]
    return int(b, 16)


def pokew(h: Hatari, addr: int, val: int) -> None:
    h.debug(f"w ${addr:x} {(val >> 8) & 0xff:02x} {val & 0xff:02x}", 0.15)


def pokeb(h: Hatari, addr: int, val: int) -> None:
    h.debug(f"w ${addr:x} {val & 0xff:02x}", 0.15)


def peek_str(h: Hatari, addr: int, n: int = 32) -> str:
    out = h.debug(f"m ${addr:x} {n}", 0.2)
    bs: list[int] = []
    for line in out.splitlines():
        m = re.match(r"^[0-9a-f]{8}:\s+((?:[0-9a-f]{2}\s+)+)", line, re.I)
        if m:
            bs.extend(int(x, 16) for x in m.group(1).split())
    s = []
    for b in bs[:n]:
        if b == 0:
            break
        s.append(chr(b) if 32 <= b < 127 else "?")
    return "".join(s)


def type_text(h: Hatari, text: str) -> None:
    for ch in text:
        if ch == " ":
            h.key("space", hold=0.05)
        else:
            h.key(ch.lower(), hold=0.05)
        time.sleep(0.04)
    h.key("Return", hold=0.05)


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


def wait_for(h: Hatari, cond, timeout: float = 20.0) -> bool:
    t0 = time.time()
    while time.time() - t0 < timeout:
        if cond(h):
            return True
        time.sleep(0.25)
    return False


@contextmanager
def midi_ring(n: int):
    with tempfile.TemporaryDirectory(prefix=f"mlm_midi{n}_") as tmp:
        fifos = [Path(tmp) / f"midi_{i}.fifo" for i in range(n)]
        keep_fds = []
        for f in fifos:
            os.mkfifo(f)
            keep_fds.append(os.open(f, os.O_RDWR | os.O_NONBLOCK))
        nodes: list[Hatari] = []
        try:
            for i in range(n):
                h = Hatari(
                    HD_DIR,
                    machine="ste",
                    memsize_kb=4096,
                    autorun="C:\\MLM.PRG",
                    sound=50066,
                    extra=[
                        "--fast-forward", "on",
                        "--midi-in", str(fifos[(i - 1) % n]),
                        "--midi-out", str(fifos[i]),
                    ],
                )
                nodes.append(h)
            yield nodes
        finally:
            for h in nodes:
                h.close()
            for fd in keep_fds:
                os.close(fd)


def lobby_join_and_start(nodes: list[Hatari]) -> None:
    n = len(nodes)
    for i, h in enumerate(nodes):
        assert wait_for(h, lambda x: x.peekl(0xD5000) == 0x4D4C4D48, 25.0), f"Node {i} boot timeout"
        for _ in range(15):
            if h.peekw(0x40EE) != 0:
                break
            h.click()
            time.sleep(0.3)
        assert h.peekw(0x40EE) != 0, f"Node {i} did not reach SELECT MODE"
        click_at(h, 160, 103)  # MULTIPLAYER

    for i, h in enumerate(nodes):
        assert wait_for(h, lambda x: peekb(x, 0xD5315) == 0xFF, 10.0), f"Node {i} not in lobby"
    time.sleep(0.4)

    click_at(nodes[0], 160, 131)  # BECOME HOST
    assert wait_for(nodes[0], lambda x: peekb(x, 0xD5122) == 0xFF and peekb(x, 0xD5315) == 0, 10.0)

    valid_ids = set(range(1, n))
    for i in range(1, n):
        assert wait_for(nodes[i], lambda x: peekb(x, 0xD5319) == 0xFF, 10.0), f"Node {i} did not see Host"
        assert wait_for(nodes[i], lambda x: peekb(x, 0xD5315) in valid_ids, 12.0), f"Node {i} did not join"

    for i, h in enumerate(nodes):
        assert wait_for(h, lambda x: peekb(x, 0xD5316) == n, 12.0), f"Node {i} NET_NUM_PL != {n}"

    # Verify Client 1 cannot become Host once Host exists
    click_at(nodes[1], 160, 131)
    time.sleep(0.3)
    assert peekb(nodes[1], 0xD5122) == 0, "Client 1 became Host despite Host present!"

    click_at(nodes[0], 160, 131)  # START GAME
    for i, h in enumerate(nodes):
        assert wait_for(h, lambda x: peekb(x, 0xD5120) == 0xFF, 10.0), f"Node {i} NET_ACTIVE not set"


def launch_to_state4(nodes: list[Hatari]) -> list[tuple[int, int, int]]:
    n = len(nodes)
    expected_mask = (1 << n) - 1
    click_at(nodes[0], 188, 148)  # PLAY
    for i, h in enumerate(nodes):
        assert wait_for(h, lambda x: x.peekw(0x17A74) == 1, 15.0), f"Node {i} did not enter State 1"
        assert peekb(h, 0xD5121) == expected_mask, f"Node {i} mask mismatch"

    time.sleep(1.5)
    click_at(nodes[0], 47, 155)
    if not wait_for(nodes[0], lambda x: x.peekw(0x17A74) == 2, 4.0):
        click_at(nodes[0], 47, 155)
    for i, h in enumerate(nodes):
        assert wait_for(h, lambda x: x.peekw(0x17A74) == 2, 12.0), f"Node {i} did not enter State 2"

    time.sleep(0.5)
    for h in nodes:
        pokew(h, 0x17ACA, 100)

    land_secs = []
    for sec in range(16):
        ptr = nodes[0].peekl(0x22F8E + sec * 4)
        if (peekb(nodes[0], ptr + 0x448) & 0x80) and nodes[0].peekw(ptr + 0x3FE) == 4:
            sx = nodes[0].peekw(0x1252C + sec * 4) + 10
            sy = nodes[0].peekw(0x1252C + sec * 4 + 2) + 10
            land_secs.append((ptr, sx, sy))
    assert len(land_secs) >= n, f"Expected >={n} land sectors, got {len(land_secs)}"

    for i, h in enumerate(nodes):
        click_at(h, land_secs[i][1], land_secs[i][2])
        time.sleep(0.4)

    for i, h in enumerate(nodes):
        assert wait_for(h, lambda x: x.peekw(0x17A74) == 4, 20.0), f"Node {i} did not enter State 4"
        assert (peekb(h, 0x882E) & expected_mask) == expected_mask, f"Node {i} active gods missing human"
    return land_secs


def run_2p() -> None:
    print("=== SUITE 2P: TAKEN rejection, Campaign enabled, State 4 ===")
    with midi_ring(2) as nodes:
        lobby_join_and_start(nodes)
        time.sleep(0.6)
        click_at(nodes[0], *GOD_PTS[0])  # Host picks Scarlet (0)
        assert wait_for(nodes[1], lambda x: peekb(x, 0xD5121) == 0x01, 10.0), "Client 1 did not see TAKEN"

        # Client 1 clicks Scarlet (0) -> must be rejected
        click_at(nodes[1], *GOD_PTS[0])
        time.sleep(0.4)
        assert nodes[1].peekw(0x17A74) == 0 and peekb(nodes[1], 0xD5121) == 0x01, "TAKEN god was accepted!"

        click_at(nodes[1], *GOD_PTS[1])  # Client 1 picks Caesar (1)
        assert wait_for(nodes[0], lambda x: peekb(x, 0xD502F) == 0xFF, 12.0), "Host did not enter GAME SETUP"
        assert peekb(nodes[0], 0xD5121) == 0x03

        # 2P allows CAMPAIGN (Aloha = 0)
        assert peekb(nodes[0], 0xD5030) == 0
        click_at(nodes[0], 118, 104)  # CAMPAIGN tab
        time.sleep(0.25)
        assert peekb(nodes[0], 0xD5030) == 0
        launch_to_state4(nodes)
    print("SUITE_2P_PASSED")


def run_3p() -> None:
    print("=== SUITE 3P: Filtering, Live Sync, Self-Heal, Elim & Setup Return ===")
    with midi_ring(3) as nodes:
        lobby_join_and_start(nodes)
        time.sleep(0.6)
        for i, h in enumerate(nodes):
            click_at(h, *GOD_PTS[i])
            time.sleep(0.4)

        assert wait_for(nodes[0], lambda x: peekb(x, 0xD502F) == 0xFF, 12.0), "Host did not enter GAME SETUP"
        assert peekb(nodes[0], 0xD5121) == 0x07

        isl0 = peekb(nodes[0], 0xD5030)
        assert isl0 >= 2, f"Expected auto-selected 3P+ island, got {isl0}"
        click_at(nodes[0], 118, 104)  # CAMPAIGN blocked
        time.sleep(0.3)
        assert peekb(nodes[0], 0xD5030) == isl0

        click_at(nodes[0], 188, 104)  # SKIRMISH
        time.sleep(0.5)
        click_at(nodes[0], 49, 43)    # 2-god Aloha blocked
        time.sleep(0.3)
        assert peekb(nodes[0], 0xD5030) == isl0
        click_at(nodes[0], 199, 43)   # 3-god Bazooka allowed
        time.sleep(0.4)
        assert peekb(nodes[0], 0xD5030) == 2

        land_secs = launch_to_state4(nodes)

        # Live gameplay sync across all 3 nodes
        for h in nodes:
            h.cmd("hatari-option --fast-forward off")
        time.sleep(6.0)
        for ptr, _, _ in land_secs:
            o0 = nodes[0].peekw(ptr + 0x3FE)
            assert nodes[1].peekw(ptr + 0x3FE) == o0, f"Client 1 owner mismatch at {ptr:#x}"
            assert nodes[2].peekw(ptr + 0x3FE) == o0, f"Client 2 owner mismatch at {ptr:#x}"

        # Inject sector owner & pact desync on Clients 1 & 2 -> verify Host heals both
        heal_ptr = land_secs[1][0]
        canon_owner = nodes[0].peekw(heal_ptr + 0x3FE)
        canon_pact = peekb(nodes[0], 0x678E)
        for c in (nodes[1], nodes[2]):
            pokew(c, heal_ptr + 0x3FE, 4)
            pokeb(c, 0x678E, canon_pact ^ 0x06)
        time.sleep(2.0)
        for i in (1, 2):
            assert nodes[i].peekw(0x17A74) == 4, f"Client {i} left State 4 on local desync!"
            assert wait_for(nodes[i], lambda x: x.peekw(heal_ptr + 0x3FE) == canon_owner, 10.0), f"Client {i} owner did not heal"
            assert wait_for(nodes[i], lambda x: peekb(x, 0x678E) == canon_pact, 10.0), f"Client {i} pact did not heal"

        # 3P Chat UI: speech bubble icon -> dropdown -> ALL broadcast + 1-to-1 PM
        click_at(nodes[0], 307, 8)  # top-right speech bubble icon
        assert wait_for(nodes[0], lambda x: peekb(x, 0xD53C8) == 0xFF, 4.0), "Chat dropdown did not open"
        assert peekb(nodes[0], 0xD53CB) == 3, f"Expected 3 rows (ALL+2 humans), got {peekb(nodes[0], 0xD53CB)}"
        nodes[0].home()
        time.sleep(0.1)
        nodes[0].shot(str(BENCH / "games/2-in_progress/mega-lo-mania/work/chat_dropdown.png"))

        click_at(nodes[0], 278, 24)  # ALL row
        assert wait_for(nodes[0], lambda x: peekb(x, 0xD512C) == 0xFF, 4.0), "Chat typing did not start on ALL"
        assert peekb(nodes[0], 0xD53C9) == 0x86, f"Expected ALL target $86, got {peekb(nodes[0], 0xD53C9):#x}"
        type_text(nodes[0], "HI ALL")
        assert wait_for(nodes[0], lambda x: peekb(x, 0xD512C) == 0, 4.0), "Chat typing did not finish"
        assert peek_str(nodes[0], 0xD5180) == ">ALL: HI ALL", f"Unexpected local echo: {peek_str(nodes[0], 0xD5180)!r}"
        for i in (1, 2):
            assert wait_for(nodes[i], lambda x: peek_str(x, 0xD5180) == "SCARLET: HI ALL", 6.0), (
                f"Node {i} did not receive ALL broadcast: {peek_str(nodes[i], 0xD5180)!r}"
            )
            assert nodes[i].peekw(0xD512E) > 0
        nodes[1].shot(str(BENCH / "games/2-in_progress/mega-lo-mania/work/chat_banner.png"))

        # Clear CHAT_TIMER and CHAT_DISP on Nodes 1 & 2, then send private whisper to CAESAR (Node 1)
        for c in (nodes[1], nodes[2]):
            pokew(c, 0xD512E, 0)
            pokeb(c, 0xD5180, 0)
        click_at(nodes[0], 307, 8)
        assert wait_for(nodes[0], lambda x: peekb(x, 0xD53C8) == 0xFF, 4.0), "Chat dropdown did not reopen"
        click_at(nodes[0], 278, 35)  # CAESAR row
        assert wait_for(nodes[0], lambda x: peekb(x, 0xD512C) == 0xFF, 4.0), "Chat typing did not start on CAESAR"
        assert peekb(nodes[0], 0xD53C9) == 0x02, f"Expected CAESAR target $02, got {peekb(nodes[0], 0xD53C9):#x}"
        type_text(nodes[0], "SECRET")
        assert wait_for(nodes[1], lambda x: peek_str(x, 0xD5180) == "SCAR(PM): SECRET", 6.0), (
            f"Node 1 did not receive PM: {peek_str(nodes[1], 0xD5180)!r}"
        )
        time.sleep(0.8)
        assert nodes[2].peekw(0xD512E) == 0 and peek_str(nodes[2], 0xD5180) == "", (
            f"Node 2 leaked PM: timer={nodes[2].peekw(0xD512E)}, disp={peek_str(nodes[2], 0xD5180)!r}"
        )

        # Host-authoritative elimination & Skirmish return-to-setup
        for h in nodes:
            h.cmd("hatari-option --fast-forward on")
        for ptr, _, _ in land_secs:
            if nodes[0].peekw(ptr + 0x3FE) in (1, 2):
                pokew(nodes[0], ptr + 0x3FE, 0)
        for i, h in enumerate(nodes):
            assert wait_for(h, lambda x: x.peekw(0x17A74) != 4, 20.0), f"Node {i} did not exit State 4 on elim"

        time.sleep(0.8)
        click_at(nodes[0], 160, 100)  # Host clicks through Win screen -> GAME SETUP
        if not wait_for(nodes[0], lambda x: peekb(x, 0xD502F) == 0xFF, 6.0):
            nodes[0].click()
        assert wait_for(nodes[0], lambda x: peekb(x, 0xD502F) == 0xFF, 10.0), "Host did not return to GAME SETUP"
        for i in (1, 2):
            assert wait_for(nodes[i], lambda x: peekb(x, 0xD5313) == 0xFF or peekb(x, 0xD502F) == 0xFF or x.peekw(0x17A74) != 4, 8.0)
    print("SUITE_3P_PASSED")


def run_4p() -> None:
    print("=== SUITE 4P: 4-Node Ring, 4P Filtering, and State 4 Launch ===")
    with midi_ring(4) as nodes:
        lobby_join_and_start(nodes)
        time.sleep(0.6)
        for i, h in enumerate(nodes):
            click_at(h, *GOD_PTS[i])
            time.sleep(0.4)

        assert wait_for(nodes[0], lambda x: peekb(x, 0xD502F) == 0xFF, 15.0), "Host did not enter GAME SETUP"
        assert peekb(nodes[0], 0xD5121) == 0x0F, f"Expected 0x0F mask, got {peekb(nodes[0], 0xD5121):#x}"

        isl0 = peekb(nodes[0], 0xD5030)
        assert isl0 >= 9, f"Expected auto-selected 4P island (>=9), got {isl0}"
        click_at(nodes[0], 118, 104)  # CAMPAIGN blocked
        time.sleep(0.3)
        assert peekb(nodes[0], 0xD5030) == isl0

        click_at(nodes[0], 188, 104)  # SKIRMISH
        time.sleep(0.5)
        click_at(nodes[0], 199, 43)   # 3-god Bazooka blocked in 4P!
        time.sleep(0.3)
        assert peekb(nodes[0], 0xD5030) == isl0, "3-god Bazooka was selectable in 4P!"
        click_at(nodes[0], 124, 81)   # 4-god Effervescent (idx 9) allowed
        time.sleep(0.4)
        assert peekb(nodes[0], 0xD5030) == 9, f"Expected Effervescent (9), got {peekb(nodes[0], 0xD5030)}"

        launch_to_state4(nodes)
    print("SUITE_4P_PASSED")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--suite", choices=["2p", "3p", "4p", "all"], default="all")
    args = ap.parse_args()
    if args.suite in ("2p", "all"):
        run_2p()
    if args.suite in ("3p", "all"):
        run_3p()
    if args.suite in ("4p", "all"):
        run_4p()
    print("ALL_MP_MIDI_SUITES_PASSED")


if __name__ == "__main__":
    main()
