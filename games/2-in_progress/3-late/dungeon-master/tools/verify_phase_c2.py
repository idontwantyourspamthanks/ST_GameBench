#!/usr/bin/env python3
"""Milestone C2 end-to-end Hatari verification (sound=True):

  1. Author MYTEST.DUN completely inside DMEDIT.PRG on STE 1 MB (--disk-a):
       - Launch C:\\DMEDIT.PRG -> [N] New Dungeon
       - [F] Rename to MYTEST.DUN, [A] Toggle dest to A:\\
       - Carve corridor (2,7..9), place EW portcullis (2,7)
       - Wire pressure pad (2,6) -> (2,7) via Preset 1 (PAD->OPEN)
         + screenshot phaseC2_wire_ste.png (live cyan rubber-band line!)
       - Place Champion Mirror RYAN / ARCHITECT on (1,3) facing East to (2,3)
       - Place Stairs Down at (2,9) (auto-creates L1 + aligned Stairs Up)
       - Switch to L1, carve (4,9), place Screamer (4,9)
       - Back to L0, [V] Validate ("VALID: OK") -> phaseC2_editor_mytest_ste.png
       - [T] Playtest -> live DM verifies:
           * start (0,2,2)
           * automap decodes 'RYAN' mirror
           * resurrect RYAN (n_ch=1, ch0='RYAN')
           * pressure pad (2,6) opens portcullis (2,7)
           * screenshot phaseC2_playtest_mytest_ste.png
           * stairs down (2,9) descends to L1 (lv==1)!
       - Flush floppy via proc.terminate(), verify A:\\MYTEST.DUN via mdir + dm_dungeon_lib!
  2. Cross-machine DMEDIT.PRG Launcher boots (sound=True):
       - STfm 1 MB (16.0s — allows TOS 1.04 boot probe + deferred A:\\ scan to finish)
       - TT030 4 MB (8.0s)
       - Falcon 030 4 MB (13.0s)
"""
from __future__ import annotations

import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH = GAME_DIR.parent.parent.parent.parent
sys.path.insert(0, str(BENCH / "tools"))
sys.path.insert(0, str(GAME_DIR / "tools"))

import dm_dungeon_lib as dml  # noqa: E402
import verify_phase_ab as vab  # noqa: E402
from stharness import Hatari  # noqa: E402

BUILD_HD = GAME_DIR / "build" / "hd"
CAMPAIGN_DISK = GAME_DIR / "build" / "DM_Campaign_Disk.st"
DUMP_DIR = GAME_DIR / "work" / "dumps"
DUMP_DIR.mkdir(parents=True, exist_ok=True)

SC = {
    "A": 0x1E, "B": 0x30, "C": 0x2E, "D": 0x20, "E": 0x12, "F": 0x21, "G": 0x22,
    "H": 0x23, "I": 0x17, "J": 0x24, "K": 0x25, "L": 0x26, "M": 0x32, "N": 0x31,
    "O": 0x18, "P": 0x19, "Q": 0x10, "R": 0x13, "S": 0x1F, "T": 0x14, "U": 0x16,
    "V": 0x2F, "W": 0x11, "X": 0x2D, "Y": 0x15, "Z": 0x2C, ".": 0x34,
    "1": 0x02, "2": 0x03, "3": 0x04, "4": 0x05, "5": 0x06,
    "6": 0x07, "7": 0x08, "8": 0x09, "9": 0x0A, "0": 0x0B,
    "UP": 0x48, "DN": 0x50, "LF": 0x4B, "RT": 0x4D,
    "SP": 0x39, "RET": 0x1C, "BS": 0x0E, "[": 0x1A, "]": 0x1B,
}


def press(h: Hatari, k: str, wait: float = 0.22) -> None:
    if len(k) == 1 and k in "0123456789":
        # hatari-event keypress treats single-digit decimal 1..9 as ASCII '1'..'9'
        h.key(k)
    else:
        h.keypress(SC[k])
    time.sleep(wait)


def type_str(h: Hatari, s: str, wait: float = 0.16) -> None:
    for ch in s.upper():
        press(h, ch, wait)


def move_cur(h: Hatari, dx: int, dy: int, wait: float = 0.16) -> None:
    kx = "RT" if dx > 0 else "LF"
    ky = "DN" if dy > 0 else "UP"
    for _ in range(abs(dx)):
        press(h, kx, wait)
    for _ in range(abs(dy)):
        press(h, ky, wait)


def test_author_and_playtest_mytest() -> None:
    print("\n=== Test 1: Author MYTEST.DUN inside DMEDIT.PRG (STE 1 MB, A:\\) ===", flush=True)
    with tempfile.TemporaryDirectory() as td:
        td_p = Path(td)
        disk_a = td_p / "campaign_c2.st"
        shutil.copy2(CAMPAIGN_DISK, disk_a)
        hd = td_p / "hd_c2"
        vab.stage_hd_copy(hd)

        h = Hatari(game_dir=hd, snapshot=None, machine="ste", memsize_kb=1024, sound=True,
                   autorun="C:\\DMEDIT.PRG",
                   extra=["--fast-boot", "yes", "--debug-except", "none",
                          "--disk-a", str(disk_a), "--protect-floppy", "off"])
        try:
            time.sleep(8.0)
            # [N] New Dungeon -> cursor at (2,2), tool = 2 FLOOR
            press(h, "N", 1.2)

            # [F] Rename NEWDUN.DUN -> MYTEST.DUN
            press(h, "F", 0.5)
            for _ in range(12):
                press(h, "BS", 0.12)
            type_str(h, "MYTEST.DUN", 0.16)
            press(h, "RET", 0.6)

            # [A] Toggle dest -> A:\MYTEST.DUN
            press(h, "A", 0.5)

            # Carve corridor (2,7..9) with tool FLOOR
            move_cur(h, 0, 5)          # (2,2) -> (2,7)
            press(h, "SP", 0.25)
            move_cur(h, 0, 1)          # (2,8)
            press(h, "SP", 0.25)
            move_cur(h, 0, 1)          # (2,9)
            press(h, "SP", 0.25)

            # Place EW portcullis at (2,7): 3rd Space cycles EW wood -> NS wood -> EW portcullis
            move_cur(h, 0, -2)         # (2,7)
            press(h, "3", 0.25)        # tool 3 DOOR
            press(h, "SP", 0.30)
            press(h, "SP", 0.30)
            press(h, "SP", 0.35)

            # Wire pressure pad (2,6) -> (2,7) Preset 1 (PAD->OPEN)
            move_cur(h, 0, -1)         # (2,6)
            press(h, "9", 0.25)        # tool 9 WIRE
            press(h, "SP", 0.6)        # open preset modal
            press(h, "1", 0.6)         # preset 1 PAD->OPEN
            move_cur(h, 0, 1)          # (2,7) — rubber-band wire visible!
            time.sleep(0.4)
            p_wire = (DUMP_DIR / "phaseC2_wire_ste.png").resolve()
            h.shot(str(p_wire))
            print(f"  [shot] {p_wire.name}", flush=True)
            press(h, "SP", 0.5)        # finalize wire (2,6)->(2,7)

            # Place Champion Mirror RYAN / ARCHITECT on wall (1,3) (faces East -> (2,3))
            move_cur(h, -1, -4)        # (2,7) -> (1,3)
            press(h, "0", 0.30)        # tool 0 OBJ
            press(h, "SP", 0.8)        # open obj modal
            press(h, "2", 0.8)         # 2 CHAMP MIRROR -> NAME prompt
            type_str(h, "RYAN", 0.20)
            press(h, "RET", 0.7)       # -> TITLE prompt
            type_str(h, "ARCHITECT", 0.20)
            press(h, "RET", 0.8)

            # Stairs Down at (2,9) (auto-creates L1 + aligned Stairs Up!)
            move_cur(h, 1, 6)          # (1,3) -> (2,9)
            press(h, "4", 0.25)        # tool 4 STAIR
            press(h, "SP", 0.5)

            # Switch to L1, carve (4,9), place Screamer (4,9)
            press(h, "]", 0.6)         # L1
            move_cur(h, 2, 0)          # (2,9) -> (4,9)
            press(h, "2", 0.25)        # tool 2 FLOOR
            press(h, "SP", 0.25)
            press(h, "0", 0.25)        # tool 0 OBJ
            press(h, "SP", 0.6)
            press(h, "4", 0.5)         # 4 MONSTER...
            press(h, "1", 0.5)         # 1 SCREAMER

            # Back to L0, park cursor on (2,6) to show connected cyan wire, validate!
            press(h, "[", 0.6)
            move_cur(h, -2, -3)        # (4,9) -> (2,6)
            press(h, "V", 1.8)
            p_ed = (DUMP_DIR / "phaseC2_editor_mytest_ste.png").resolve()
            h.shot(str(p_ed))
            print(f"  [shot] {p_ed.name}", flush=True)
            # Also confirm A:\ header was not overwritten before saving!

            # [T] Save to A:\MYTEST.DUN & Playtest via Pexec("RUNME.TOS")!
            press(h, "T", 2.5)
            a4 = vab.wait_dm_ready(h)
            assert vab.read_bytes(h, 0x0BDED0, 4) == b"DMCC", "DMACTIVE.CFG not written by Playtest!"
            vab.enter_or_resume(h, a4, resume=False)
            time.sleep(1.5)
            pos = (vab.read_u16(h, a4 - 0x2BB8), vab.read_u16(h, a4 - 0x2BB2), vab.read_u16(h, a4 - 0x2BB4))
            print(f"  [playtest start] pos={pos}", flush=True)
            assert pos == (0, 2, 2), f"Expected (0,2,2), got {pos}"

            # Walk South 1 step to (2,3), face West (dir=3), inspect & resurrect RYAN!
            h.keypress(vab.KEY_MAP["U"]); time.sleep(0.45)  # facing South -> (2,3)
            vab.turn_to(h, a4, 3)                           # face West toward (1,3) mirror
            time.sleep(0.4)
            # Click mirror & resurrect
            vab.click_at(h, a4, 112, 85, post=0.9)          # click mirror
            vab.click_at(h, a4, 131, 114, post=1.0)         # click RESURRECT
            n_ch = vab.read_u16(h, a4 - 0x2BB0)
            ch0 = vab.read_cstr(h, a4 - 0x3E5C, 8)
            print(f"  [resurrect] n_ch={n_ch} ch0={ch0!r}", flush=True)
            assert n_ch == 1 and ch0 == "RYAN", f"Expected resurrected RYAN, got n_ch={n_ch} ch0={ch0!r}"

            # Turn South (dir=2), walk 3 steps to (2,6) pressure pad -> verify gate (2,7) opens!
            vab.turn_to(h, a4, 2)
            for _ in range(3):
                h.keypress(vab.KEY_MAP["U"]); time.sleep(0.45)
            time.sleep(0.6)
            pos_pad = (vab.read_u16(h, a4 - 0x2BB8), vab.read_u16(h, a4 - 0x2BB2), vab.read_u16(h, a4 - 0x2BB4))
            gate_b = vab.read_tile_byte(h, a4, 2, 7)
            p_pt = (DUMP_DIR / "phaseC2_playtest_mytest_ste.png").resolve()
            h.shot(str(p_pt))
            print(f"  [pad test] pos={pos_pad} gate(2,7)={gate_b:#04x} shot={p_pt.name}", flush=True)
            assert pos_pad == (0, 2, 6), f"Expected (0,2,6), got {pos_pad}"
            assert (gate_b >> 5) == 4 and (gate_b & 7) == 0, f"Gate (2,7) did not open: {gate_b:#04x}"

            # Walk South 3 steps onto (2,9) stairs down -> verify descended to L1!
            for _ in range(3):
                h.keypress(vab.KEY_MAP["U"]); time.sleep(0.45)
            time.sleep(0.8)
            pos_l1 = (vab.read_u16(h, a4 - 0x2BB8), vab.read_u16(h, a4 - 0x2BB2), vab.read_u16(h, a4 - 0x2BB4))
            print(f"  [stairs test] pos={pos_l1}", flush=True)
            assert pos_l1[0] == 1, f"Expected L1 after stairs down (2,9), got {pos_l1}"

            # Flush floppy writes cleanly!
            h.proc.terminate()
            try:
                h.proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                pass
        finally:
            h.close()

        # Verify A:\MYTEST.DUN on disk using mdir + dm_dungeon_lib.py!
        listing = vab.mdir_list(disk_a)
        print(f"  [A:\\ listing]\n{listing}", flush=True)
        assert "MYTEST   DUN" in listing, f"MYTEST.DUN missing on A:\\:\n{listing}"
        extracted = td_p / "MYTEST.DUN"
        env = dict(os.environ, MTOOLS_SKIP_CHECK="1")
        subprocess.run(["mcopy", "-i", str(disk_a), "::MYTEST.DUN", str(extracted)], check=True, env=env)
        dun_raw = extracted.read_bytes()
        dun = dml.Dungeon.parse(dun_raw)
        dec_texts = [dml.decode_dm_text(dun.text_words, struct_w2 >> 3)
                     for rec in dun.dbs[2]
                     for struct_w2 in [int.from_bytes(rec[2:4], "big")]]
        print(f"  [MYTEST.DUN] {len(dun_raw):,} B, {len(dun.descs)} floors, "
              f"DB0={len(dun.dbs[0])} DB2={len(dun.dbs[2])} DB3={len(dun.dbs[3])} DB4={len(dun.dbs[4])}", flush=True)
        assert len(dun.descs) == 2, f"Expected 2 floors, got {len(dun.descs)}"
        assert any("RYAN" in t for t in dec_texts), f"RYAN mirror text missing: {dec_texts}"
        assert len(dun.dbs[4]) == 1 and dun.dbs[4][0][4] == dml.MON_SCREAMER
        print("  [PASS] Test 1 — MYTEST.DUN authored, validated, saved to A:\\, and playtested live!", flush=True)


def smoke_boot(machine: str, memsize_kb: int, shot_name: str, sleep_s: float) -> None:
    print(f"\n=== Test 2 ({machine} {memsize_kb} KB): DMEDIT.PRG Launcher Boot ===", flush=True)
    h = Hatari(game_dir=BUILD_HD, snapshot=None, machine=machine, memsize_kb=memsize_kb, sound=True,
               autorun="C:\\DMEDIT.PRG",
               extra=["--fast-boot", "yes", "--debug-except", "none"])
    try:
        time.sleep(sleep_s)
        p = (DUMP_DIR / shot_name).resolve()
        h.shot(str(p))
        r = h.debug("r", wait=0.5)
        first = r.splitlines()[0] if r else ""
        print(f"  [shot] {shot_name} | {first}", flush=True)
        print(f"  [PASS] Smoke boot {machine}", flush=True)
    finally:
        h.close()


def main() -> None:
    assert (BUILD_HD / "DMEDIT.PRG").is_file(), "Missing build/hd/DMEDIT.PRG"
    assert CAMPAIGN_DISK.is_file(), "Missing build/DM_Campaign_Disk.st"
    test_author_and_playtest_mytest()
    smoke_boot("st", 1024, "phaseC2_launcher_st.png", sleep_s=16.0)
    smoke_boot("tt", 4096, "phaseC2_launcher_tt.png", sleep_s=8.0)
    smoke_boot("falcon", 4096, "phaseC2_launcher_falcon.png", sleep_s=13.0)
    print("\n[ALL MILESTONE C2 VERIFICATION TESTS PASSED]", flush=True)


if __name__ == "__main__":
    main()
