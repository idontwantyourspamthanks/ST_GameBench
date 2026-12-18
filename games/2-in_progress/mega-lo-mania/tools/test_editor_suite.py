#!/usr/bin/env python3
"""End-to-end headless Hatari test suite for Mega Lo Mania Island / Campaign Creator.

Covers:
  Phase A: Campaign & island creation, inline keyboard renaming (PACK & NAME),
           EPOCH/GODS/THEME properties, 4x4 map Land/Sea toggling + auto-tiler,
           resource +/-/X/+ADD ELEMENT/AUTO RES, island paging & DEL,
           HD save (DATA/CUSTOM.MLM), and floppy save (A:\\CUSTOM.MLM).
  Phase B: Cold-boot floppy load round-trip (A:\\CUSTOM.MLM -> HD), CUSTOM tab
           selection, in-game patched tiles/gods/theme/resources, and State 2 launch.
"""
from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

BENCH = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(BENCH / "tools"))
from stharness import Hatari  # noqa: E402

HD_DIR = BENCH / "games" / "2-in_progress" / "mega-lo-mania" / "build" / "hd"

# Atari ST IKBD scancodes for text entry
SCANCODES = {
    "A": 30, "B": 48, "C": 46, "D": 32, "E": 18, "F": 33, "G": 34, "H": 35,
    "I": 23, "J": 36, "K": 37, "L": 38, "M": 50, "N": 49, "O": 24, "P": 25,
    "Q": 16, "R": 19, "S": 31, "T": 20, "U": 22, "V": 47, "W": 17, "X": 45,
    "Y": 21, "Z": 44, " ": 57,
    "1": 2, "2": 3, "3": 4, "4": 5, "5": 6, "6": 7, "7": 8, "8": 9, "9": 10, "0": 11,
}
SC_BS = 14
SC_RET = 28


def peekb(h: Hatari, addr: int) -> int:
    out = h.debug(f"m ${addr:x} 1", 0.2)
    b = re.findall(rf"{addr:08x}:\s+([0-9a-f]{{2}})", out, re.I)[-1]
    return int(b, 16)


def peek_bytes(h: Hatari, addr: int, n: int) -> bytes:
    return bytes(peekb(h, addr + i) for i in range(n))


def peek_cstr(h: Hatari, addr: int, maxlen: int = 12) -> bytes:
    raw = peek_bytes(h, addr, maxlen)
    nul = raw.find(0)
    return raw[:nul] if nul >= 0 else raw


def wait_for(h: Hatari, cond, timeout: float = 15.0) -> bool:
    t0 = time.time()
    while time.time() - t0 < timeout:
        if cond(h):
            return True
        time.sleep(0.25)
    return False


def move_to(h: Hatari, tx: int, ty: int) -> None:
    h.home()
    dx, dy = int(tx * 2.0), int(ty * 2.0)
    if abs(dx) > 320:
        half = dx // 2
        h.rel(half, dy // 2, steps=10)
        h.rel(dx - half, dy - dy // 2, steps=10)
    else:
        h.rel(dx, dy, steps=10)
    time.sleep(0.15)


def click_at(h: Hatari, tx: int, ty: int, button: str = "1") -> None:
    move_to(h, tx, ty)
    h.click(button=button)


def type_text(h: Hatari, text: str, clear_len: int = 12) -> None:
    for _ in range(clear_len):
        h.keypress(SC_BS)
        time.sleep(0.06)
    for ch in text.upper():
        h.keypress(SCANCODES[ch])
        time.sleep(0.07)
    h.keypress(SC_RET)
    time.sleep(0.25)


def enter_editor(h: Hatari) -> None:
    assert wait_for(h, lambda x: x.peekl(0xD5000) == 0x4D4C4D48, 20.0), "MLMH magic missing"
    for _ in range(15):
        if h.peekw(0x40EE) != 0:
            break
        h.click()
        time.sleep(0.3)
    assert h.peekw(0x40EE) != 0, "Title/mode screen never became interactive"
    time.sleep(0.3)
    click_at(h, 160, 136)  # ISLAND EDITOR
    assert wait_for(h, lambda x: peekb(x, 0x089200) == 255, 10.0), "Editor did not load"
    time.sleep(0.3)


def make_blank_floppy(path: Path) -> None:
    subprocess.run(["mformat", "-C", "-f", "720", "-i", str(path), "::"], check=True)


def extract_floppy_file(floppy: Path, name: str) -> bytes:
    res = subprocess.run(
        ["mcopy", "-i", str(floppy), f"::{name}", "-"],
        check=True,
        capture_output=True,
    )
    return res.stdout


def run_phase_a(floppy_path: Path) -> bytes:
    print("=== Phase A: Editor workflow, HD save, and A:\\ floppy save ===")
    with tempfile.TemporaryDirectory(prefix="mlm_ed_a_") as tmp:
        stage = Path(tmp) / "hd"
        shutil.copytree(HD_DIR, stage)
        (stage / "DATA" / "CUSTOM.MLM").unlink(missing_ok=True)

        h = Hatari(
            stage,
            machine="ste",
            memsize_kb=4096,
            autorun="C:\\MLM.PRG",
            sound=50066,
            extra=["--fast-forward", "on", "--protect-floppy", "off", "--disk-a", str(floppy_path)],
        )
        try:
            enter_editor(h)
            assert peekb(h, 0x088005) == 1, f"Expected 1 default island, got {peekb(h, 0x088005)}"

            # 1. Rename campaign pack -> DADPRG
            click_at(h, 80, 40)
            time.sleep(0.2)
            type_text(h, "DADPRG")
            assert peek_cstr(h, 0x088006) == b"DADPRG", f"Pack name mismatch: {peek_cstr(h, 0x088006)!r}"

            # 2. + ADD island 1 & rename -> ATARI
            click_at(h, 158, 76)
            time.sleep(0.3)
            assert peekb(h, 0x088005) == 2
            assert h.peekw(0x089206) == 1
            rec1 = 0x088000 + 20 + 160
            click_at(h, 220, 41)
            time.sleep(0.2)
            type_text(h, "ATARI")
            assert peek_cstr(h, rec1) == b"ATARI", f"Island name mismatch: {peek_cstr(h, rec1)!r}"

            # 3. Properties: EPOCH -> 2 (Epoch 3), GODS -> 3, THEME -> 2 (Ice)
            for _ in range(2):
                click_at(h, 301, 56)
                time.sleep(0.2)
            assert peekb(h, rec1 + 12) == 2, f"Expected epoch 2, got {peekb(h, rec1 + 12)}"

            click_at(h, 301, 70)
            time.sleep(0.2)
            assert peekb(h, rec1 + 13) == 3, f"Expected gods 3, got {peekb(h, rec1 + 13)}"

            for _ in range(2):
                click_at(h, 301, 84)
                time.sleep(0.2)
            assert peekb(h, rec1 + 14) == 2, f"Expected theme 2, got {peekb(h, rec1 + 14)}"

            # 4. Map editing + auto-tiler
            click_at(h, 26, 47)  # select sector 0
            time.sleep(0.2)
            assert h.peekw(0x089208) == 0
            assert peekb(h, rec1 + 16) == 0
            click_at(h, 266, 103)  # LAND/SEA toggle
            time.sleep(0.2)
            assert peekb(h, rec1 + 16) == 19, f"Expected isolated tile 19, got {peekb(h, rec1 + 16)}"

            click_at(h, 56, 47, button="3")  # right-click sector 1 -> Land
            time.sleep(0.2)
            assert h.peekw(0x089208) == 1
            assert peekb(h, rec1 + 17) != 0, "Sector 1 should be Land"
            assert peekb(h, rec1 + 16) != 19, "Sector 0 should auto-tile with East neighbor"

            click_at(h, 56, 47, button="3")  # right-click sector 1 -> Sea again
            time.sleep(0.2)
            assert peekb(h, rec1 + 17) == 0
            assert peekb(h, rec1 + 16) == 19

            # 5. Resource editing (+/-, X, + ADD ELEMENT, AUTO RES)
            click_at(h, 56, 75)  # select sector 5
            time.sleep(0.2)
            assert h.peekw(0x089208) == 5
            sec5 = rec1 + 32 + 5 * 8
            u0 = peekb(h, sec5 + 1)
            click_at(h, 274, 120)  # +
            time.sleep(0.2)
            assert peekb(h, sec5 + 1) == u0 + 1
            click_at(h, 256, 120)  # -
            time.sleep(0.2)
            assert peekb(h, sec5 + 1) == u0

            click_at(h, 296, 148)  # X on row 2
            time.sleep(0.2)
            slots = [peekb(h, sec5 + i * 2) for i in range(4)]
            assert 0xFF in slots, f"Expected empty slot after X, got {slots}"

            click_at(h, 220, 182)  # + ADD ELEMENT
            time.sleep(0.25)
            click_at(h, 220, 151)  # ALIEN (elem 19)
            time.sleep(0.25)
            slots = [peekb(h, sec5 + i * 2) for i in range(4)]
            assert 19 in slots, f"Expected ALIEN (19) in sector 5 slots, got {slots}"

            click_at(h, 42, 160)  # AUTO RES (epoch 2 -> 4 slots)
            time.sleep(0.25)
            slots = [peekb(h, sec5 + i * 2) for i in range(4)]
            assert sum(1 for s in slots if s < 20) == 4, f"Expected 4 auto-res slots for epoch 2, got {slots}"

            # Remove row 3 so + ADD ELEMENT appears, then add ALIEN (19) for Phase B
            click_at(h, 296, 162)  # X on row 3 (y=114+3*14=156)
            time.sleep(0.25)
            click_at(h, 220, 182)
            time.sleep(0.25)
            click_at(h, 220, 151)
            time.sleep(0.25)
            slots = [peekb(h, sec5 + i * 2) for i in range(4)]
            assert 19 in slots, f"Expected ALIEN (19) after re-add, got {slots}"
            click_at(h, 60, 182)  # BACK
            time.sleep(0.3)

            # 6. Paging & DEL: add 5 more islands (count -> 7, page -> 1), then DEL island 6 (count -> 6)
            # Cards: col 0..2, row 0..1 -> x = 60, 158, 256; y = 76, 126
            add_coords = [(256, 76), (60, 126), (158, 126), (256, 126)]
            for ax, ay in add_coords:
                click_at(h, ax, ay)
                time.sleep(0.25)
                click_at(h, 60, 182)  # BACK
                time.sleep(0.25)
            assert peekb(h, 0x088005) == 6

            click_at(h, 274, 40)  # NEXT >
            time.sleep(0.25)
            assert h.peekw(0x089204) == 1, f"Expected page 1, got {h.peekw(0x089204)}"
            click_at(h, 60, 76)  # + ADD on page 1
            time.sleep(0.25)
            assert peekb(h, 0x088005) == 7
            click_at(h, 103, 160)  # DEL
            time.sleep(0.25)
            assert peekb(h, 0x088005) == 6, f"Expected 6 islands after DEL, got {peekb(h, 0x088005)}"
            click_at(h, 250, 40)  # < PREV
            time.sleep(0.25)
            assert h.peekw(0x089204) == 0

            # 7. HD Save
            click_at(h, 38, 174)  # SAVE
            time.sleep(0.8)
            hd_file = h.R / "C" / "DATA" / "CUSTOM.MLM"
            assert hd_file.exists(), "DATA/CUSTOM.MLM not saved"
            hd_bytes = hd_file.read_bytes()
            assert len(hd_bytes) == 20 + 6 * 160, f"Unexpected size {len(hd_bytes)}"
            assert hd_bytes[:4] == b"MLMC" and hd_bytes[4] == 1 and hd_bytes[5] == 6
            assert hd_bytes[6:13] == b"DADPRG\x00"

            # 8. Floppy Save (A:\CUSTOM.MLM)
            click_at(h, 148, 174)  # HD -> A:
            time.sleep(0.2)
            assert peekb(h, 0x089201) == 1, "ED_DRIVE did not toggle to 1"
            click_at(h, 38, 174)  # SAVE to A:
            time.sleep(1.5)
            # Cleanly quit Hatari so it flushes dirty --disk-a buffer to campaign.st
            # (h.close() sends SIGKILL which skips Hatari's floppy writeback).
            h.cmd("hatari-shortcut quit")
            h.proc.wait(timeout=5)
        finally:
            h.close()

        floppy_bytes = extract_floppy_file(floppy_path, "CUSTOM.MLM")
        assert floppy_bytes == hd_bytes, "Floppy CUSTOM.MLM differs from HD CUSTOM.MLM!"
        print(f"Phase A passed: {len(floppy_bytes)} bytes saved identically to HD and A:\\CUSTOM.MLM")
        return floppy_bytes


def run_phase_b(floppy_path: Path, expected_bytes: bytes) -> None:
    print("=== Phase B: Cold-boot A:\\ load round-trip & in-game verification ===")
    with tempfile.TemporaryDirectory(prefix="mlm_ed_b_") as tmp:
        stage = Path(tmp) / "hd"
        shutil.copytree(HD_DIR, stage)
        (stage / "DATA" / "CUSTOM.MLM").unlink(missing_ok=True)

        h = Hatari(
            stage,
            machine="ste",
            memsize_kb=4096,
            autorun="C:\\MLM.PRG",
            sound=50066,
            extra=["--fast-forward", "on", "--protect-floppy", "off", "--disk-a", str(floppy_path)],
        )
        try:
            enter_editor(h)
            assert peekb(h, 0x088005) == 1

            # 1. Load from A:\CUSTOM.MLM
            click_at(h, 148, 174)  # HD -> A:
            time.sleep(0.2)
            assert peekb(h, 0x089201) == 1
            click_at(h, 94, 174)  # LOAD
            time.sleep(1.2)
            assert peekb(h, 0x088005) == 6, f"Expected 6 islands after floppy LOAD, got {peekb(h, 0x088005)}"
            assert peek_cstr(h, 0x088006) == b"DADPRG"
            rec1 = 0x088000 + 20 + 160
            assert peek_cstr(h, rec1) == b"ATARI"

            # 2. Save to HD so GAME SETUP -> CUSTOM reads it
            click_at(h, 148, 174)  # A: -> HD
            time.sleep(0.2)
            click_at(h, 38, 174)  # SAVE
            time.sleep(0.8)
            assert (h.R / "C" / "DATA" / "CUSTOM.MLM").read_bytes() == expected_bytes

            # 3. Exit editor -> 1 PLAYER -> Scarlet -> CUSTOM tab -> Island 1 ("ATARI") -> PLAY
            click_at(h, 280, 174)  # EXIT
            time.sleep(0.5)
            click_at(h, 160, 68)  # 1 PLAYER
            time.sleep(0.5)
            click_at(h, 50, 55)  # Scarlet
            assert wait_for(h, lambda x: peekb(x, 0xD502F) == 255, 10.0)
            time.sleep(0.3)
            click_at(h, 258, 104)  # CUSTOM tab
            time.sleep(0.4)

            click_at(h, 232, 58)  # Island 1 (ATARI)
            time.sleep(0.4)
            assert peekb(h, 0xD5314) == 255, "CUSTOM_LOADED not set"
            click_at(h, 188, 148)  # PLAY
            assert wait_for(h, lambda x: x.peekw(0x17A74) == 1, 10.0), "Did not enter State 1"
            time.sleep(0.4)

            # 4. Verify in-game patched island data (tiles, gods, theme, ALIEN resource)
            idx = peekb(h, 0x0D5031)  # PATCHED_SLOT (V+49)
            assert idx < 28, f"Expected valid PATCHED_SLOT, got {idx}"
            assert peekb(h, 0x17C92 + idx * 16) == 19, "Patched sector 0 tile != 19"
            assert peekb(h, 0x17E90 + idx) == 2, "Patched gods-1 != 2 (3 gods)"
            assert peekb(h, 0x17C76 + idx) == 2, "Patched theme != 2 (Ice)"
            res_ptr = h.peekl(0x2328E + idx * 4)
            res_dump = peek_bytes(h, res_ptr, 64)
            assert 19 in res_dump[::2], f"ALIEN (19) missing from patched resource table at {res_ptr:#x}"

            # 5. Advance into State 2 (exact dx=94, dy=310 offset verified in test_editor.py)
            click_at(h, 47, 155)
            assert wait_for(h, lambda x: x.peekw(0x17A74) == 2, 10.0), "Did not enter State 2"
            print("Phase B passed: floppy load, CUSTOM launch, and in-game patching verified!")
        finally:
            h.close()


def main() -> None:
    with tempfile.TemporaryDirectory(prefix="mlm_ed_floppy_") as tmp:
        floppy = Path(tmp) / "campaign.st"
        make_blank_floppy(floppy)
        saved = run_phase_a(floppy)
        run_phase_b(floppy, saved)
    print("ALL_EDITOR_SUITE_TESTS_PASSED")


if __name__ == "__main__":
    main()
