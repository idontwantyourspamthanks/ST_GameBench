#!/usr/bin/env python3
"""End-to-end verification of Pre-Door Title Selector, Clean DM Door & Authentic CSB Door.

Tests (all sound=True):
  1. STE 1 MB full journey:
       - Boot C:\\RUNME.TOS -> Pre-Door Title Selector -> title_selector_ste.png
       - Select 1. DUNGEON MASTER -> Clean DM Door (original ivy + SLOT 1 + MENU) -> door_dm_clean_ste.png
       - Press Esc -> returns to Pre-Door Title Selector
       - Select 2. CHAOS STRIKES BACK -> Authentic CSB Door -> door_csb_ste.png
       - Click PRISON (276, 52) -> live CSBPRIS.DUN (0, 9, 0), 2 levels, 0 champs
       - Fresh boot -> 2. CSB -> click CHAOS (276, 117) -> live CSB.DUN (4, 22, 18), 11 levels, 4 champs
       - Fresh boot -> 3. CUSTOM CAMPAIGN -> Campaign Picker -> title_to_campaign_ste.png
         -> Enter (CRYPT.DUN) -> DM Door w/ CRYPT.DUN tag -> door_dm_crypt_ste.png -> live (0, 2, 2)
  2. Cross-machine Title -> DM Door -> Esc -> Title -> CSB Door smoke test:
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
BENCH = GAME_DIR.parent.parent.parent.parent
sys.path.insert(0, str(BENCH / "tools"))
sys.path.insert(0, str(GAME_DIR / "tools"))

import verify_phase_ab as vab  # noqa: E402
from stharness import Hatari  # noqa: E402

DUMP_DIR = GAME_DIR / "work" / "dumps"
DUMP_DIR.mkdir(parents=True, exist_ok=True)
BUILD_HD = GAME_DIR / "build" / "hd"

LOOP_MAGIC = 0x000C9700
MAGIC_ADDR = 0x000BDFF8
CUST_CFG_ADDR = 0x000BDED0
CUST_CFG_CSB = 0x000BDF68


def wait_title_ready(h: Hatari, wait_sec: float = 5.0) -> None:
    """Wait for Pre-Door Title Selector (DMEDIT.PRG -M) to render."""
    time.sleep(wait_sec)


def wait_door_ready(h: Hatari, timeout: float = 65.0) -> int:
    """Wait until DM/CSB Entrance Door screen is active (returns A4).
    Note: pressing Space (57) selects default row 0 ('1. DUNGEON MASTER') on the
    Title Selector AND skips PP's FDM250.HST splash, so existing tests work directly.
    """
    t0 = time.time()
    last_err = ""
    time.sleep(5.0)
    h.keypress(57)
    time.sleep(4.0)
    h.keypress(57)
    next_space = time.time() + 4.5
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
                next_space = time.time() + 4.5
        except Exception as e:
            last_err = str(e)
        time.sleep(1.0)
    raise RuntimeError(f"Timed out waiting for Entrance Door (last={last_err})")


def wait_door_after_select(h: Hatari, timeout: float = 60.0) -> int:
    """Wait for DM/CSB Entrance Door right after picking 1/2/PLAY on Title/Campaign menu."""
    t0 = time.time()
    last_err = ""
    time.sleep(3.5)
    next_space = time.time() + 2.5
    while time.time() - t0 < timeout:
        try:
            if vab.read_bytes(h, MAGIC_ADDR, 4) == b"DMMP" and vab.read_bytes(h, LOOP_MAGIC, 4) == b"DMLO":
                a5 = vab.read_u32(h, 0x000BDFFC)
                a4 = a5 + 0x27C58
                if vab.read_u16(h, a4 - 0x2BA2) == 0x0063:
                    time.sleep(1.5)
                    return a4
            elif time.time() >= next_space:
                h.keypress(57)  # clear PP FDM250.HST splash
                next_space = time.time() + 4.5
        except Exception as e:
            last_err = str(e)
        time.sleep(1.0)
    raise RuntimeError(f"Timed out waiting for Entrance Door after select (last={last_err})")


def wait_exit_to_menu(h: Hatari, timeout: float = 10.0) -> None:
    """Wait until Door exits via loop_ctrl_pterm (clears LOOP_MAGIC)."""
    t0 = time.time()
    while time.time() - t0 < timeout:
        if vab.read_bytes(h, LOOP_MAGIC, 4) == b"\x00\x00\x00\x00":
            time.sleep(4.5)  # allow DMEDIT.PRG -M to load TITLE.PI1 & render
            return
        time.sleep(0.4)
    raise RuntimeError("Door did not exit via loop_ctrl_pterm!")


def click_door_btn(h: Hatari, a4: int, x: int, y: int) -> None:
    """Warp DM mouse coords directly and inject a native Hatari FIFO IKBD click."""
    vab.write_u16(h, a4 - 0x5730, x)
    vab.write_u16(h, a4 - 0x5732, y)
    time.sleep(0.15)
    h.cmd("hatari-event doubleclick")
    time.sleep(0.45)


def dm_push_click(h: Hatari, a4: int, cmd: int, x: int, y: int) -> None:
    """Push a single exact click event into DM's click ring buffer (-$3fcc/-$3fce)."""
    head = vab.read_u16(h, a4 - 0x3FCC)
    vab.write_u16(h, a4 - 0x3FC6 + head * 6, cmd)
    vab.write_u16(h, a4 - 0x3FCA + head * 6, x)
    vab.write_u16(h, a4 - 0x3FC8 + head * 6, y)
    vab.write_u16(h, a4 - 0x3FCE, head)
    time.sleep(0.45)


def test_ste_full_journey(td: Path) -> None:
    print("\n=== Test 1 (STE 1 MB): Title -> DM Door -> Esc -> CSB Door -> PRISON / CHAOS / CUSTOM ===", flush=True)
    # 1a: Title -> DM Door -> Esc -> CSB Door -> PRISON
    hd = td / "hd_ste_1"
    shutil.copytree(BUILD_HD, hd)
    h = Hatari(game_dir=hd, snapshot=None, machine="ste", memsize_kb=1024, sound=True,
               extra=["--fast-boot", "yes", "--debug-except", "none"])
    try:
        wait_title_ready(h, wait_sec=5.5)
        h.shot(DUMP_DIR / "title_selector_ste.png")
        print("  [1] Title Selector ready (saved title_selector_ste.png)", flush=True)

        # Select 1. DUNGEON MASTER via keyboard '1'
        h.cmd("hatari-event keypress 1")
        a4 = wait_door_after_select(h)
        assert vab.read_bytes(h, CUST_CFG_ADDR, 4) != b"DMCC", "DM Door should not have DMCC active!"
        h.shot(DUMP_DIR / "door_dm_clean_ste.png")
        print(f"  [2] Clean DM Door ready: A4=${a4:06x} (saved door_dm_clean_ste.png)", flush=True)

        # Press Esc on DM Door -> returns to Pre-Door Title Selector
        h.cmd("hatari-event keypress 0x01")
        wait_exit_to_menu(h)
        print("  [3] Esc on DM Door returned to Title Selector!", flush=True)

        # Select 2. CHAOS STRIKES BACK via keyboard '2'
        h.cmd("hatari-event keypress 2")
        a4 = wait_door_after_select(h)
        assert vab.read_bytes(h, CUST_CFG_ADDR, 4) == b"DMCC", "CSB Door missing DMCC!"
        assert vab.read_u16(h, CUST_CFG_CSB) == 1, "Expected CUST_CFG_CSB == 1!"
        h.shot(DUMP_DIR / "door_csb_ste.png")
        print(f"  [4] Authentic CSB Door ready: A4=${a4:06x} (saved door_csb_ste.png)", flush=True)

        # Click MENU ($00CE) on CSB Door -> verify Title Selector round-trip, then re-enter CSB
        dm_push_click(h, a4, 0x00CE, 190, 195)
        wait_exit_to_menu(h)
        print("  [4b] MENU ($00CE) on CSB Door returned to Title Selector!", flush=True)
        h.cmd("hatari-event keypress 2")
        a4 = wait_door_after_select(h)

        # Click PRISON ($00CF) -> live CSBPRIS.DUN (0, 9, 0), 2 levels, 0 champs
        dm_push_click(h, a4, 0x00CF, 276, 52)
        time.sleep(3.5)
        pos_p = (vab.read_u16(h, a4 - 0x2BB8), vab.read_u16(h, a4 - 0x2BB2), vab.read_u16(h, a4 - 0x2BB4))
        n_ch = vab.read_u16(h, a4 - 0x2BB0)
        hdr_ptr = vab.read_u32(h, a4 - 0x28CA)
        n_lvl = vab.read_bytes(h, hdr_ptr + 4, 1)[0]
        h.shot(DUMP_DIR / "door_csb_prison_ste.png")
        print(f"  [5] CSB PRISON live: pos={pos_p} n_lvl={n_lvl} n_ch={n_ch}", flush=True)
        assert pos_p == (0, 9, 0) and n_lvl == 2 and n_ch == 0, f"PRISON mismatch: {pos_p} lvl={n_lvl} ch={n_ch}"
    finally:
        h.close()

    # 1b: Fresh boot -> 2. CHAOS STRIKES BACK -> CHAOS -> live CSB.DUN (4, 22, 18), 11 levels, 4 champs
    hd2 = td / "hd_ste_2"
    shutil.copytree(BUILD_HD, hd2)
    h2 = Hatari(game_dir=hd2, snapshot=None, machine="ste", memsize_kb=1024, sound=True,
                extra=["--fast-boot", "yes", "--debug-except", "none"])
    try:
        wait_title_ready(h2, wait_sec=5.5)
        h2.cmd("hatari-event keypress 2")
        a4 = wait_door_after_select(h2)
        dm_push_click(h2, a4, 0x00C8, 276, 117)  # CHAOS
        time.sleep(4.0)
        pos_c = (vab.read_u16(h2, a4 - 0x2BB8), vab.read_u16(h2, a4 - 0x2BB2), vab.read_u16(h2, a4 - 0x2BB4))
        n_ch = vab.read_u16(h2, a4 - 0x2BB0)
        hdr_ptr = vab.read_u32(h2, a4 - 0x28CA)
        n_lvl = vab.read_bytes(h2, hdr_ptr + 4, 1)[0]
        h2.shot(DUMP_DIR / "door_csb_chaos_ste.png")
        print(f"  [6] CSB CHAOS live: pos={pos_c} n_lvl={n_lvl} n_ch={n_ch}", flush=True)
        assert pos_c == (4, 22, 18) and n_lvl == 11 and n_ch == 4, f"CHAOS mismatch: {pos_c} lvl={n_lvl} ch={n_ch}"
    finally:
        h2.close()

    # 1c: Fresh boot -> 3. CUSTOM CAMPAIGN -> PLAY CRYPT.DUN -> DM Door w/ badge -> ENTER -> (0, 2, 2)
    hd3 = td / "hd_ste_3"
    shutil.copytree(BUILD_HD, hd3)
    h3 = Hatari(game_dir=hd3, snapshot=None, machine="ste", memsize_kb=1024, sound=True,
                extra=["--fast-boot", "yes", "--debug-except", "none"])
    try:
        wait_title_ready(h3, wait_sec=5.5)
        h3.cmd("hatari-event keypress 3")
        time.sleep(4.5)  # allow Campaign Picker + deferred A:\ scan
        h3.shot(DUMP_DIR / "title_to_campaign_ste.png")
        h3.keypress(0x1C)  # Enter -> PLAY pre-selected CRYPT.DUN
        a4 = wait_door_after_select(h3)
        dun_name = vab.read_bytes(h3, CUST_CFG_ADDR + 4, 24).split(b"\x00", 1)[0]
        assert vab.read_bytes(h3, CUST_CFG_ADDR, 4) == b"DMCC", "CRYPT.DUN DMCC missing!"
        assert vab.read_u16(h3, CUST_CFG_CSB) == 0, "CRYPT.DUN should use DM Door (csb=0)!"
        h3.shot(DUMP_DIR / "door_dm_crypt_ste.png")
        print(f"  [7] Custom Campaign Door ready: {dun_name!r} (saved door_dm_crypt_ste.png)", flush=True)
        dm_push_click(h3, a4, 0x00C8, 271, 51)
        time.sleep(3.5)
        pos_cr = (vab.read_u16(h3, a4 - 0x2BB8), vab.read_u16(h3, a4 - 0x2BB2), vab.read_u16(h3, a4 - 0x2BB4))
        print(f"  [8] Live CRYPT.DUN pos={pos_cr}", flush=True)
        assert pos_cr == (0, 2, 2), f"Expected CRYPT.DUN (0,2,2), got {pos_cr}"
        print("  [PASS] Test 1 (STE 1 MB full Title/DM/CSB/Custom journey)!", flush=True)
    finally:
        h3.close()


def test_cross_machine(td: Path, machine: str, memsize_kb: int, extra: list[str], wait_title: float = 7.0) -> None:
    print(f"\n=== Test 2 ({machine} {memsize_kb} KB): Title -> DM Door -> Esc -> Title -> CSB Door ===", flush=True)
    hd = td / f"hd_{machine}"
    shutil.copytree(BUILD_HD, hd)
    h = Hatari(game_dir=hd, snapshot=None, machine=machine, memsize_kb=memsize_kb,
               sound=True, extra=extra)
    try:
        wait_title_ready(h, wait_sec=wait_title)
        h.cmd("hatari-event keypress 1")
        a4_dm = wait_door_after_select(h, timeout=65.0)
        assert vab.read_bytes(h, MAGIC_ADDR, 4) == b"DMMP"
        h.cmd("hatari-event keypress 0x01")
        wait_exit_to_menu(h, timeout=12.0)
        time.sleep(2.5)
        h.cmd("hatari-event keypress 2")
        a4_csb = wait_door_after_select(h, timeout=65.0)
        assert vab.read_u16(h, CUST_CFG_CSB) == 1
        h.shot(DUMP_DIR / f"door_csb_{machine}.png")
        print(f"  [PASS] {machine}: DM Door(${a4_dm:06x}) -> Esc -> CSB Door(${a4_csb:06x})", flush=True)
    finally:
        h.close()


def main() -> None:
    machines = [
        ("st", 1024, ["--fast-boot", "yes", "--debug-except", "none"], 8.0),
        ("megaste", 2048, ["--fast-boot", "no", "--debug-except", "none"], 12.0),
        ("tt", 4096, ["--monitor", "vga", "--mmu", "true", "--fast-boot", "no", "--debug-except", "none"], 12.0),
        ("falcon", 4096, ["--monitor", "rgb", "--fast-boot", "yes", "--debug-except", "none"], 10.0),
    ]
    only = set(sys.argv[1].split(",")) if len(sys.argv) > 1 else None
    with tempfile.TemporaryDirectory(prefix="dm_title_") as td_s:
        td = Path(td_s)
        if only is None or "ste" in only:
            test_ste_full_journey(td)
        for m, mem, ex, wt in machines:
            if only is None or m in only:
                test_cross_machine(td, m, mem, ex, wait_title=wt)
    print("\nALL TITLE & DOOR MENU TESTS PASSED!", flush=True)


if __name__ == "__main__":
    main()
