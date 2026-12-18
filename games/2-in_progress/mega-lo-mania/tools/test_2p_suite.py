#!/usr/bin/env python3
"""Comprehensive 2P RS-232 verification suite for Mega Lo Mania (Junta + Skirmish return-to-setup)."""
import os
import re
import subprocess
import sys
import time
from pathlib import Path

BENCH = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(BENCH / "tools"))
from stharness import Hatari  # noqa: E402

HD_DIR = str(BENCH / "games/2-in_progress/mega-lo-mania/build/hd")
PTY1, PTY2 = "/tmp/mlm_suite1", "/tmp/mlm_suite2"


def peekb(h: Hatari, addr: int) -> int:
    out = h.debug(f"m ${addr:x} 1", 0.2)
    b = re.findall(rf"{addr:08x}:\s+([0-9a-f]{{2}})", out, re.I)[-1]
    return int(b, 16)


def pokew(h: Hatari, addr: int, val: int):
    h.debug(f"w ${addr:x} {(val >> 8) & 0xff:02x} {val & 0xff:02x}", 0.15)


def pokeb(h: Hatari, addr: int, val: int):
    h.debug(f"w ${addr:x} {val & 0xff:02x}", 0.15)


def click_at(h: Hatari, tx: int, ty: int):
    h.home()
    dx, dy = int(tx * 2.1), int(ty * 2.1)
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


def main():
    for p in (PTY1, PTY2):
        if os.path.exists(p):
            os.unlink(p)

    socat = subprocess.Popen(["socat", f"PTY,link={PTY1},raw,echo=0", f"PTY,link={PTY2},raw,echo=0"])
    for _ in range(30):
        if os.path.exists(PTY1) and os.path.exists(PTY2):
            break
        time.sleep(0.1)

    p1 = Hatari(HD_DIR, machine="ste", memsize_kb=4096, autorun="C:\\MLM.PRG", sound=50066,
                extra=["--rs232-in", PTY1, "--rs232-out", PTY1, "--fast-forward", "on"])
    p2 = Hatari(HD_DIR, machine="ste", memsize_kb=4096, autorun="C:\\MLM.PRG", sound=50066,
                extra=["--rs232-in", PTY2, "--rs232-out", PTY2, "--fast-forward", "on"])

    try:
        assert wait_for(p1, lambda h: h.peekl(0xD5000) == 0x4D4C4D48)
        assert wait_for(p2, lambda h: h.peekl(0xD5000) == 0x4D4C4D48)
        for _ in range(15):
            if p1.peekw(0x40EE) != 0 and p2.peekw(0x40EE) != 0:
                break
            if p1.peekw(0x40EE) == 0:
                p1.click()
            if p2.peekw(0x40EE) == 0:
                p2.click()
            time.sleep(0.3)

        click_at(p1, 160, 125)
        click_at(p2, 160, 125)
        assert wait_for(p1, lambda h: peekb(h, 0xD51E0) == 2, 15.0)
        assert wait_for(p2, lambda h: peekb(h, 0xD51E0) == 2, 15.0)
        time.sleep(0.5)

        host, guest = (p1, p2) if peekb(p1, 0xD5122) else (p2, p1)
        click_at(host, 50, 55)
        assert wait_for(guest, lambda h: peekb(h, 0xD5121) == 0, 10.0)
        click_at(guest, 23, 129)
        assert wait_for(host, lambda h: peekb(h, 0xD5000 + 47) == 255, 10.0)

        # Select Junta (ISLAND_SEL = 2) before Host clicks PLAY
        time.sleep(0.5)
        pokeb(host, 0xD5030, 2)
        click_at(host, 188, 148)
        if not wait_for(host, lambda h: h.peekw(0x17A74) == 1, 6.0):
            click_at(host, 188, 148)
        assert wait_for(host, lambda h: h.peekw(0x17A74) == 1, 12.0)
        assert wait_for(guest, lambda h: h.peekw(0x17A74) == 1, 12.0)
        time.sleep(0.6)

        for _ in range(4):
            if host.peekw(0x17A74) == 1:
                click_at(host, 45, 148)
            if guest.peekw(0x17A74) == 1:
                click_at(guest, 45, 148)
            time.sleep(0.6)
            if host.peekw(0x17A74) == 2 and guest.peekw(0x17A74) == 2:
                break
        assert host.peekw(0x17A74) == 2 and guest.peekw(0x17A74) == 2
        time.sleep(0.6)

        host.debug("w $17aca $00 $64", 0.2)
        guest.debug("w $17aca $00 $64", 0.2)
        land_secs = []
        for i in range(16):
            ptr = host.peekl(0x22F8E + i * 4)
            if (peekb(host, ptr + 0x448) & 0x80) and host.peekw(ptr + 0x3FE) == 4:
                sx = host.peekw(0x1252C + i * 4) + 10
                sy = host.peekw(0x1252C + i * 4 + 2) + 10
                land_secs.append((i, ptr, sx, sy))
        s1, s2 = land_secs[0], land_secs[1]

        click_at(guest, s2[2], s2[3])
        assert wait_for(host, lambda h: h.peekw(s2[1] + 0x3FE) == 1, 10.0)
        click_at(host, s1[2], s1[3])
        assert wait_for(host, lambda h: h.peekw(0x17A74) == 4, 15.0)
        assert wait_for(guest, lambda h: h.peekw(0x17A74) == 4, 15.0)

        host.cmd("hatari-option --fast-forward off")
        guest.cmd("hatari-option --fast-forward off")

        host_god = host.peekw(0x6386)
        guest_god = guest.peekw(0x6386)
        groups = host.peekw(0x6792)

        # ---- TEST 1: AI & Map Sync over 10s live gameplay ----
        print("=== TEST 1: AI & Map Sync (10s live gameplay) ===")
        time.sleep(10.0)

        def map_diffs():
            diffs = []
            for idx, ptr, _, _ in land_secs:
                ho, go = host.peekw(ptr + 0x3FE), guest.peekw(ptr + 0x3FE)
                if ho != go:
                    diffs.append(f"sec {idx} owner {ho} vs {go}")
                hb, gb = peekb(host, ptr + 0x446), peekb(guest, ptr + 0x446)
                if hb != gb:
                    diffs.append(f"sec {idx} bldg {hb:#x} vs {gb:#x}")
                for g in range(4):
                    ha, ga = host.peekw(ptr + 0x2F4 + g * 2), guest.peekw(ptr + 0x2F4 + g * 2)
                    if ha != ga:
                        diffs.append(f"sec {idx} god {g} army {ha} vs {ga}")
            for g in range(4):
                hp, gp = peekb(host, 0x678E + g), peekb(guest, 0x678E + g)
                if hp != gp:
                    diffs.append(f"pact[{g}] {hp:#x} vs {gp:#x}")
            hg, gg = host.peekw(0x6792), guest.peekw(0x6792)
            if hg != gg:
                diffs.append(f"groups {hg} vs {gg}")
            return diffs

        t0 = time.time()
        diffs = []
        while time.time() - t0 < 6.0:
            diffs = map_diffs()
            if not diffs:
                break
            time.sleep(0.5)
        assert not diffs, f"Host and Guest map/AI/pact state diverged after 10s: {diffs}"
        print("TEST 1 PASSED!")

        # ---- TEST 2: Human-to-Human Alliance (Decline & Accept) ----
        print("=== TEST 2: Human-to-Human Alliance (Decline & Accept) ===")
        assert wait_for(host, lambda h: h.peekw(0xBF48) == 0, 10.0)
        assert wait_for(guest, lambda h: h.peekw(0xBF48) == 0, 10.0)

        # Decline
        pokew(guest, 0xBF44, guest_god)
        pokeb(guest, 0xBF57, 1 << host_god)
        pokeb(guest, 0xBF56, 1 << host_god)
        pokew(guest, 0xBF4C, 0)
        pokew(guest, 0xBF4E, 0)
        pokew(guest, 0xBF50, 0)
        pokew(guest, 0xBF52, 0)
        pokew(guest, 0xBF54, 1)
        pokew(guest, 0xBF4A, 0)
        pokew(guest, 0xBF48, 1)
        pokew(guest, 0x63CE, 2)
        assert wait_for(host, lambda h: h.peekw(0xBF48) == 1 and h.peekw(0xBF4A) == 1, 10.0)
        pokew(host, 0x6796, 1)
        assert wait_for(host, lambda h: h.peekw(0xBF48) == 0, 10.0)
        assert wait_for(guest, lambda h: h.peekw(0xBF48) == 0, 10.0)
        assert host.peekw(0x6792) == groups and guest.peekw(0x6792) == groups

        # Accept
        pokew(host, 0xBF44, host_god)
        pokeb(host, 0xBF57, 1 << guest_god)
        pokeb(host, 0xBF56, 1 << guest_god)
        pokew(host, 0xBF4C, 0)
        pokew(host, 0xBF4E, 0)
        pokew(host, 0xBF50, 0)
        pokew(host, 0xBF52, 0)
        pokew(host, 0xBF54, 1)
        pokew(host, 0xBF4A, 0)
        pokew(host, 0xBF48, 1)
        pokew(host, 0x63CE, 2)
        assert wait_for(guest, lambda h: h.peekw(0xBF48) == 1 and h.peekw(0xBF4A) == 1, 10.0)
        pokew(guest, 0x6794, 1)
        assert wait_for(host, lambda h: h.peekw(0xBF48) == 0, 10.0)
        assert wait_for(guest, lambda h: h.peekw(0xBF48) == 0, 10.0)
        expected_mask = (1 << host_god) | (1 << guest_god)
        assert (peekb(host, 0x678E + host_god) & expected_mask) == expected_mask
        assert (peekb(guest, 0x678E + host_god) & expected_mask) == expected_mask
        print("TEST 2 PASSED!")

        # ---- TEST 3: Host-Authoritative Convergence & Host-Only Elim ----
        print("=== TEST 3: Convergence & Host-Only Elim ===")
        # Pact heal
        pokeb(guest, 0x678E + host_god, 1 << host_god)
        pokew(guest, 0x6792, groups)
        assert wait_for(guest, lambda h: (peekb(h, 0x678E + host_god) & expected_mask) == expected_mask, 4.0)

        # Sector owner heal (and Host-only elim: Guest stays in State 4)
        pokew(guest, s2[1] + 0x3FE, 4)
        time.sleep(2.5)
        assert guest.peekw(0x17A74) == 4, f"Guest left State 4! state={guest.peekw(0x17A74)}"
        assert wait_for(guest, lambda h: h.peekw(s2[1] + 0x3FE) == host.peekw(s2[1] + 0x3FE), 8.0)

        # Army deploy + missing/ghost army heal
        click_at(host, 64, 104)
        time.sleep(0.5)
        host.debug("w $12772 $50", 0.1)
        host.debug("w $1274e $00 $50", 0.1)
        click_at(host, s1[2], s1[3])
        assert wait_for(guest, lambda h: h.peekw(s1[1] + 0x2F4 + host_god * 2) == 80, 5.0)
        pokew(guest, s1[1] + 0x2F4 + host_god * 2, 0)
        pokeb(guest, s1[1] + 0x2C8 + host_god * 11 + 10, 0)
        assert wait_for(guest, lambda h: h.peekw(s1[1] + 0x2F4 + host_god * 2) == 80, 6.0)
        pokew(guest, s2[1] + 0x2F4 + host_god * 2, 25)
        pokeb(guest, s2[1] + 0x2C8 + host_god * 11 + 10, 25)
        assert wait_for(guest, lambda h: h.peekw(s2[1] + 0x2F4 + host_god * 2) == 0, 6.0)
        print("TEST 3 PASSED!")

        # ---- TEST 4: Skirmish Return-to-Setup Menu ----
        print("=== TEST 4: Skirmish Return-to-Setup ===")
        # Trigger win on Host: clear all sectors not owned by host_god, set $882c=1, $882e=(1<<host_god)
        for _, ptr, _, _ in land_secs:
            if host.peekw(ptr + 0x3FE) != host_god:
                pokew(host, ptr + 0x3FE, 4)
            for g in range(4):
                if g != host_god:
                    pokew(host, ptr + 0x2F4 + g * 2, 0)
        pokew(host, 0x882C, 1)
        pokeb(host, 0x882E, 1 << host_god)
        assert wait_for(host, lambda h: h.peekw(0x17A74) == 6, 8.0), f"Host did not enter State 6: {host.peekw(0x17A74)}"
        assert wait_for(host, lambda h: h.peekw(0x18E08) == 0 and h.peekw(0x40F6) != 0, 10.0)
        click_at(host, 160, 100)

        # Both Host and Guest return to setup (Host has IN_DIFF=$ff) -> Host picks Campaign & PLAY
        assert wait_for(host, lambda h: peekb(h, 0xD5000 + 47) == 255, 10.0), "Host did not return to GAME SETUP!"
        click_at(host, 118, 104)  # CAMPAIGN tab -> ISLAND_SEL = 0
        time.sleep(0.3)
        click_at(host, 188, 148)  # PLAY
        assert wait_for(host, lambda h: h.peekw(0x17A74) == 1, 12.0), "Host did not enter State 1!"
        assert wait_for(guest, lambda h: h.peekw(0x17A74) == 1, 12.0), "Guest did not enter State 1!"
        assert host.peekw(0x17ACC) == 100 and host.peekw(0x17ACE) == 100, f"Host men wrong: {host.peekw(0x17ACC)}"
        assert guest.peekw(0x17ACC) == 100 and guest.peekw(0x17ACE) == 100, f"Guest men wrong: {guest.peekw(0x17ACC)}"
        print("TEST 4 PASSED!")
        print("ALL_2P_SUITE_TESTS_PASSED")
    finally:
        p1.close()
        p2.close()
        socat.terminate()
        for p in (PTY1, PTY2):
            if os.path.exists(p):
                os.unlink(p)


if __name__ == "__main__":
    main()
