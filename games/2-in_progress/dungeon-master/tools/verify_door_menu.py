#!/usr/bin/env python3
"""End-to-end verification of Entrance Door CAMPAIGN / EDITOR buttons & $0C9000 loop controller.

Tests (all sound=True):
  1. STE 1 MB full round-trip:
       - Boot C:\\RUNME.TOS -> Entrance Door -> door_menu_orig_ste.png
         (verify MAGIC_ADDR=='DMMP', LOOP_MAGIC=='DMLO')
       - Click CAMPAIGN (x=270, y=119) -> DMEDIT.PRG -C -> door_to_campaign_ste.png
       - Press Enter (PLAY pre-selected CRYPT.DUN) -> returns to Door w/ badge
         (verify CUST_CFG_ADDR=='DMCC') -> door_menu_crypt_ste.png
       - Click EDITOR (x=270, y=148) -> DMEDIT.PRG -E loaded w/ CRYPT.DUN -> door_to_editor_ste.png
       - Press Esc (to Launcher) -> Esc (Back Door) -> Door screen -> door_return_ste.png
       - Click ENTER -> verify CRYPT.DUN loads live at (0, 2, 2)
  2. Cross-machine Door -> CAMPAIGN -> Esc (Back Door) smoke test:
       - st (1 MB, TOS 1.04)
       - megaste (2 MB, TOS 2.06)
       - tt (4 MB, TOS 3.06, --mmu true)
       - falcon (4 MB, TOS 4.04)
"""
from __future__ import annotations

import shutil
import sys
import tempfile
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH = GAME_DIR.parent.parent.parent
sys.path.insert(0, str(BENCH / "tools"))
sys.path.insert(0, str(GAME_DIR / "tools"))

import verify_phase_ab as vab  # noqa: E402
from stharness import Hatari  # noqa: E402

DUMP_DIR = GAME_DIR / "work" / "dumps"
DUMP_DIR.mkdir(parents=True, exist_ok=True)
BUILD_HD = GAME_DIR / "build" / "hd"

LOOP_MAGIC = 0x000C9700
LOOP_EXIT_RC = 0x000C9704
MAGIC_ADDR = 0x000BDFF8
CUST_CFG_ADDR = 0x000BDED0


def wait_door_ready(h: Hatari, timeout: float = 55.0) -> int:
    """Wait until DM is initialized and Entrance Door screen is active (returns A4)."""
    t0 = time.time()
    last_err = ""
    # Clear PP's FDM250.HST splash early so boot reaches Entrance Door cleanly
    time.sleep(6.0)
    h.keypress(57)
    time.sleep(3.0)
    h.keypress(57)
    next_space = time.time() + 5.0
    while time.time() - t0 < timeout:
        try:
            if vab.read_bytes(h, MAGIC_ADDR, 4) == b"DMMP":
                a5 = vab.read_u32(h, 0x000BDFFC)
                a4 = a5 + 0x27C58
                if vab.read_u16(h, a4 - 0x2BA2) == 0x0063:
                    time.sleep(1.5)
                    return a4
            elif time.time() >= next_space:
                h.keypress(57)
                next_space = time.time() + 5.0
        except Exception as e:
            last_err = str(e)
        time.sleep(1.0)
    raise RuntimeError(f"Timed out waiting for Entrance Door (last={last_err})")


def wait_door_relaunch(h: Hatari, timeout: float = 55.0) -> int:
    """Wait for DM to exit to DMEDIT and then relaunch back to Entrance Door."""
    time.sleep(2.5)
    return wait_door_ready(h, timeout=timeout)


def click_door_btn(h: Hatari, a4: int, x: int, y: int) -> None:
    """Warp DM mouse coords directly and inject a native Hatari FIFO IKBD click."""
    vab.write_u16(h, a4 - 0x5730, x)
    vab.write_u16(h, a4 - 0x5732, y)
    time.sleep(0.15)
    h.cmd("hatari-event doubleclick")
    time.sleep(0.45)


def test_ste_full_roundtrip(td: Path) -> None:
    print("\n=== Test 1 (STE 1 MB): Entrance Door -> CAMPAIGN -> PLAY -> EDITOR -> BACK DOOR -> ENTER ===", flush=True)
    hd = td / "hd_ste"
    shutil.copytree(BUILD_HD, hd)
    h = Hatari(game_dir=hd, snapshot=None, machine="ste", memsize_kb=1024, sound=True,
               extra=["--fast-boot", "yes", "--debug-except", "none"])
    try:
        a4 = wait_door_ready(h)
        magic = vab.read_bytes(h, MAGIC_ADDR, 4)
        lmagic = vab.read_bytes(h, LOOP_MAGIC, 4)
        assert magic == b"DMMP", f"Bad MAGIC_ADDR: {magic!r}"
        assert lmagic == b"DMLO", f"Bad LOOP_MAGIC: {lmagic!r}"
        h.shot(DUMP_DIR / "door_menu_orig_ste.png")
        print(f"  [1] Door ready: A4=${a4:06x} MAGIC={magic!r} LOOP={lmagic!r}", flush=True)

        # Click CAMPAIGN button (x=270, y=119) and wait for HAGA exit + DMEDIT -C
        for _ in range(3):
            click_door_btn(h, a4, 270, 119)
            t_wait = time.time()
            while time.time() - t_wait < 6.0:
                if vab.read_bytes(h, LOOP_MAGIC, 4) == b"\x00\x00\x00\x00":
                    break
                time.sleep(0.5)
            if vab.read_bytes(h, LOOP_MAGIC, 4) == b"\x00\x00\x00\x00":
                break
        assert vab.read_bytes(h, LOOP_MAGIC, 4) == b"\x00\x00\x00\x00", "Door did not exit via loop_ctrl_pterm!"
        time.sleep(5.5)  # allow DMEDIT.PRG -C render & deferred A: scan
        h.shot(DUMP_DIR / "door_to_campaign_ste.png")
        print("  [2] DMEDIT.PRG -C opened (saved door_to_campaign_ste.png)", flush=True)

        # Press Enter to PLAY pre-selected CRYPT.DUN
        h.keypress(0x1C)
        a4 = wait_door_relaunch(h, timeout=55.0)
        cfg_magic = vab.read_bytes(h, CUST_CFG_ADDR, 4)
        assert cfg_magic == b"DMCC", f"Expected CUST_CFG_ADDR=='DMCC' after PLAY, got {cfg_magic!r}"
        dun_name = vab.read_bytes(h, CUST_CFG_ADDR + 4, 24).split(b"\x00", 1)[0]
        h.shot(DUMP_DIR / "door_menu_crypt_ste.png")
        print(f"  [3] Relaunched Door with active badge: {dun_name!r}", flush=True)

        # Click EDITOR button (x=270, y=148) and wait for HAGA exit + DMEDIT -E
        for _ in range(3):
            click_door_btn(h, a4, 270, 148)
            t_wait = time.time()
            while time.time() - t_wait < 6.0:
                if vab.read_bytes(h, LOOP_MAGIC, 4) == b"\x00\x00\x00\x00":
                    break
                time.sleep(0.5)
            if vab.read_bytes(h, LOOP_MAGIC, 4) == b"\x00\x00\x00\x00":
                break
        assert vab.read_bytes(h, LOOP_MAGIC, 4) == b"\x00\x00\x00\x00", "EDITOR button did not exit via loop_ctrl_pterm!"
        time.sleep(5.5)  # allow DMEDIT.PRG -E load CRYPT.DUN & draw editor
        h.shot(DUMP_DIR / "door_to_editor_ste.png")
        print("  [4] DMEDIT.PRG -E opened with CRYPT.DUN (saved door_to_editor_ste.png)", flush=True)

        # Press Esc (Editor -> Launcher via hex ST scancode 0x01), wait for lnch_rescan, then q (Back Door)
        h.cmd("hatari-event keypress 0x01")
        time.sleep(5.0)
        h.cmd("hatari-event keypress q")
        t_ret = time.time()
        a4 = None
        resent_q = False
        time.sleep(3.0)
        while time.time() - t_ret < 65.0:
            if vab.read_bytes(h, MAGIC_ADDR, 4) == b"DMMP" and vab.read_bytes(h, LOOP_MAGIC, 4) == b"DMLO":
                a5 = vab.read_u32(h, 0x000BDFFC)
                a4 = a5 + 0x27C58
                if vab.read_u16(h, a4 - 0x2BA2) == 0x0063:
                    time.sleep(1.5)
                    break
            elif not resent_q and time.time() - t_ret > 8.0 and vab.read_bytes(h, LOOP_MAGIC, 4) == b"\x00\x00\x00\x00":
                h.cmd("hatari-event keypress q")
                resent_q = True
            elif time.time() - t_ret > 12.0:
                h.keypress(57)
            time.sleep(1.5)
        assert a4 is not None, "Timed out waiting for Entrance Door after Back Door!"
        cfg_magic2 = vab.read_bytes(h, CUST_CFG_ADDR, 4)
        assert cfg_magic2 == b"DMCC", f"DMCC lost after Back Door: {cfg_magic2!r}"
        h.shot(DUMP_DIR / "door_return_ste.png")
        print("  [5] Returned to Entrance Door cleanly (saved door_return_ste.png)", flush=True)

        # Click ENTER -> verify CRYPT.DUN loads live at (0, 2, 2)
        for _ in range(12):
            pl = vab.read_u16(h, a4 - 0x2BB8)
            if pl < 14:
                break
            click_door_btn(h, a4, 271, 51)
            time.sleep(1.5)
        time.sleep(1.0)
        pos = (
            vab.read_u16(h, a4 - 0x2BB8),
            vab.read_u16(h, a4 - 0x2BB2),
            vab.read_u16(h, a4 - 0x2BB4),
        )
        print(f"  [6] Live CRYPT.DUN pos={pos}", flush=True)
        assert pos == (0, 2, 2), f"Expected CRYPT.DUN start (0,2,2), got {pos}"
        print("  [PASS] Test 1 (STE 1 MB full Door round-trip)!", flush=True)
    finally:
        h.close()


def test_cross_machine(td: Path, machine: str, memsize_kb: int, extra: list[str], wait_ed: float = 7.0) -> None:
    print(f"\n=== Test 2 ({machine} {memsize_kb} KB): Door -> CAMPAIGN -> Back Door ===", flush=True)
    hd = td / f"hd_{machine}"
    shutil.copytree(BUILD_HD, hd)
    h = Hatari(game_dir=hd, snapshot=None, machine=machine, memsize_kb=memsize_kb,
               sound=True, extra=extra)
    try:
        a4 = wait_door_ready(h, timeout=60.0)
        assert vab.read_bytes(h, MAGIC_ADDR, 4) == b"DMMP", f"{machine}: MAGIC != DMMP"
        assert vab.read_bytes(h, LOOP_MAGIC, 4) == b"DMLO", f"{machine}: LOOP_MAGIC != DMLO"
        h.shot(DUMP_DIR / f"door_menu_{machine}.png")
        for _ in range(3):
            click_door_btn(h, a4, 270, 119)
            t_wait = time.time()
            while time.time() - t_wait < 6.0:
                if vab.read_bytes(h, LOOP_MAGIC, 4) == b"\x00\x00\x00\x00":
                    break
                time.sleep(0.5)
            if vab.read_bytes(h, LOOP_MAGIC, 4) == b"\x00\x00\x00\x00":
                break
        assert vab.read_bytes(h, LOOP_MAGIC, 4) == b"\x00\x00\x00\x00", f"{machine}: Door did not exit via loop_ctrl_pterm!"
        time.sleep(wait_ed)
        h.shot(DUMP_DIR / f"door_campaign_{machine}.png")
        h.cmd("hatari-event keypress q")  # q = BACK DOOR
        t_ret = time.time()
        a4_2 = None
        resent = False
        time.sleep(3.0)
        while time.time() - t_ret < 65.0:
            if vab.read_bytes(h, MAGIC_ADDR, 4) == b"DMMP" and vab.read_bytes(h, LOOP_MAGIC, 4) == b"DMLO":
                a5 = vab.read_u32(h, 0x000BDFFC)
                a4_2 = a5 + 0x27C58
                if vab.read_u16(h, a4_2 - 0x2BA2) == 0x0063:
                    time.sleep(1.2)
                    break
            elif not resent and time.time() - t_ret > 8.0 and vab.read_bytes(h, LOOP_MAGIC, 4) == b"\x00\x00\x00\x00":
                h.cmd("hatari-event keypress q")
                resent = True
            elif time.time() - t_ret > 12.0:
                h.keypress(57)
            time.sleep(1.5)
        assert a4_2 is not None, f"{machine}: timed out returning from CAMPAIGN to Door!"
        assert vab.read_bytes(h, MAGIC_ADDR, 4) == b"DMMP", f"{machine}: MAGIC lost on return"
        print(f"  [PASS] {machine}: Door(${a4:06x}) -> CAMPAIGN -> Back Door(${a4_2:06x})", flush=True)
    finally:
        h.close()


def main() -> None:
    machines = [
        ("st", 1024, ["--fast-boot", "yes", "--debug-except", "none"], 12.0),
        ("megaste", 2048, ["--fast-boot", "no", "--debug-except", "none"], 8.0),
        ("tt", 4096, ["--monitor", "vga", "--mmu", "true", "--fast-boot", "no", "--debug-except", "none"], 8.0),
        ("falcon", 4096, ["--monitor", "rgb", "--fast-boot", "yes", "--debug-except", "none"], 8.0),
    ]
    only = None
    if len(sys.argv) > 1:
        only = set(sys.argv[1].split(","))
    with tempfile.TemporaryDirectory(prefix="dm_door_") as td_s:
        td = Path(td_s)
        if only is None or "ste" in only:
            test_ste_full_roundtrip(td)
        for m, mem, ex, we in machines:
            if only is None or m in only:
                test_cross_machine(td, m, mem, ex, wait_ed=we)
    print("\nALL DOOR MENU TESTS PASSED!", flush=True)


if __name__ == "__main__":
    main()
