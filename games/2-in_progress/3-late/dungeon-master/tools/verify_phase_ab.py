#!/usr/bin/env python3
"""Phase A & B live Hatari verification (STE 1 MB TOS 1.62, sound=True):

  Unit: dm_dungeon_lib DRD[0:0x82A2] byte-exact round-trip + CRYPT.DUN + DM_Campaign_Disk.st
  Test 1: Boot CRYPT.DUN directly from A:\\CRYPT.DUN (--disk-a):
            - verify start (0,2,2), hover wall sign & TORIN mirror, screenshot phaseA_crypt_map_ste.png
            - resurrect TORIN, step on pressure pad (2,6) -> gate (2,7) opens
            - click hidden wall switch (1,9) -> Hook #6 discovers it & opens false wall (7,9)
            - save to A:\\CRYPT.SAV + A:\\CRYPT.MAP (zero writes to HD DMGAME.DAT/DMMAP.DAT)
            - cold-boot RESUME from A:\\CRYPT.SAV + A:\\CRYPT.MAP
  Test 2: Party Carry-Over (vanilla DMGAME.DAT with HALK -> DMIMPORT.TMP -> CUSTOM\\CRYPT.DUN):
            - decrypt DMGAME.DAT via dm_dungeon_lib, verify HALK + carried club
            - boot CRYPT.DUN with import_flag=1, keep_gear=1 -> verify n_ch=1, HALK, (0,2,2), valid DB5 oid
            - screenshot phaseA_carryover_ste.png
"""
from __future__ import annotations

import os
import re
import shutil
import struct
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
from stharness import Hatari  # noqa: E402

BUILD_HD = GAME_DIR / "build" / "hd"
CAMPAIGN_DISK = GAME_DIR / "build" / "DM_Campaign_Disk.st"
DUMP_DIR = GAME_DIR / "work" / "dumps"
DUMP_DIR.mkdir(parents=True, exist_ok=True)

HOC_WALK = "UUUULLLDDDDDLLULLULUUUUURR"
KEY_MAP = {"U": 0x48, "D": 0x50, "L": 0x4B, "R": 0x4D}


def make_cfg(dun: str, sav: str, mp: str, imp: int = 0, gear: int = 0) -> bytes:
    def pad48(s: str) -> bytes:
        b = s.encode("ascii") + b"\x00"
        assert len(b) <= 48
        return b + b"\x00" * (48 - len(b))
    cfg = b"DMCC" + pad48(dun) + pad48(sav) + pad48(mp) + struct.pack(">HH", imp, gear)
    return cfg + b"\x00" * (176 - len(cfg))


def read_bytes(h: Hatari, addr: int, n: int) -> bytes:
    last_out = ""
    got = bytearray()
    for attempt in range(5):
        out = h.debug(f"m ${addr:x} {n}", wait=1.2 + attempt * 0.5)
        last_out = out
        got = bytearray()
        for ln in out.splitlines():
            m = re.match(r"^\s*>?\s*[0-9A-Fa-f]{6,8}:\s+((?:[0-9A-Fa-f]{2}\s+)+)", ln)
            if m:
                got.extend(bytes.fromhex(m.group(1)))
        if len(got) >= n:
            return bytes(got[:n])
        time.sleep(0.5)
    raise RuntimeError(f"Short read at ${addr:06x} ({len(got)}/{n}):\n{last_out}")


def read_u16(h: Hatari, addr: int) -> int:
    return int.from_bytes(read_bytes(h, addr, 2), "big")


def read_u32(h: Hatari, addr: int) -> int:
    return int.from_bytes(read_bytes(h, addr, 4), "big")


def write_u16(h: Hatari, addr: int, val: int) -> None:
    h.debug(f"w ${addr:x} ${(val >> 8) & 0xFF:02x} ${val & 0xFF:02x}", wait=0.35)


def read_cstr(h: Hatari, addr: int, maxlen: int = 60) -> str:
    return read_bytes(h, addr, maxlen).split(b"\x00", 1)[0].decode("ascii", "replace")


def read_cam(h: Hatari) -> tuple[int, int]:
    raw = read_bytes(h, 0x0BDFE8, 4)
    return int.from_bytes(raw[0:2], "big"), int.from_bytes(raw[2:4], "big")


def discovered_bit(h: Hatari, lvl: int, x: int, y: int) -> bool:
    off = lvl * 128 + y * 4 + (x >> 3)
    return bool(read_bytes(h, 0x0C4700 + off, 1)[0] & (1 << (x & 7)))


def visited_bit(h: Hatari, lvl: int, x: int, y: int) -> bool:
    off = lvl * 128 + y * 4 + (x >> 3)
    return bool(read_bytes(h, 0x0C4000 + off, 1)[0] & (1 << (x & 7)))


def click_at(h: Hatari, a4: int, x: int, y: int, btn: str = "1", hold: float = 0.28, post: float = 0.65) -> None:
    write_u16(h, a4 - 0x5730, x)
    write_u16(h, a4 - 0x5732, y)
    time.sleep(0.35)
    h._xdo("windowactivate", "--sync", h.win)
    h._xdo("mousedown", btn)
    time.sleep(hold)
    h._xdo("mouseup", btn)
    time.sleep(post)


def turn_to(h: Hatari, a4: int, want_dir: int) -> None:
    for _ in range(4):
        if read_u16(h, a4 - 0x2BB6) == want_dir:
            return
        click_at(h, a4, 304, 135, post=0.55)
    assert read_u16(h, a4 - 0x2BB6) == want_dir, f"Failed to turn to dir={want_dir}"


def read_tile_byte(h: Hatari, a4: int, x: int, y: int) -> int:
    col_ptrs = read_u32(h, a4 - 0x28B4)
    col = read_u32(h, col_ptrs + x * 4)
    return read_bytes(h, col + y, 1)[0]


def wait_dm_ready(h: Hatari) -> int:
    time.sleep(9)
    h.keypress(57); time.sleep(6)
    h.keypress(57); time.sleep(12)
    magic = b""
    for i in range(18):
        try:
            magic = read_bytes(h, 0x0BDFF8, 4)
        except RuntimeError:
            time.sleep(2.5)
            continue
        if magic in (b"DMMP", b"DMMF"):
            break
        if i in (2, 5, 8, 12):
            h.keypress(57)
        time.sleep(2.0)
    assert magic == b"DMMP", f"Expected b'DMMP', got {magic!r}"
    dm_base = read_u32(h, 0x0BDFFC)
    a4, pl, tk = 0, 0, 0
    for i in range(45):
        a4 = read_u32(h, dm_base + 0x0B0C)
        if 0x008000 <= a4 < 0x100000:
            pl = read_u16(h, a4 - 0x2BB8)
            tk = read_u32(h, a4 - 0x2BC2)
            if pl == 0x00FF or (pl < 14 and tk > 0):
                time.sleep(1.0)
                return a4
        if i > 0 and i % 10 == 0:
            h.keypress(57)
        time.sleep(1.0)
    raise AssertionError(f"DM never reached Entrance screen (a4={a4:#x}, pl={pl:#x}, tk={tk})")


def enter_or_resume(h: Hatari, a4: int, resume: bool = False) -> None:
    if resume:
        for _ in range(12):
            pl = read_u16(h, a4 - 0x2BB8)
            tk = read_u32(h, a4 - 0x2BC2)
            if pl < 14 and tk > 0:
                time.sleep(0.5)
                click_at(h, a4, 158, 145, post=1.0)
                t1 = read_u32(h, a4 - 0x2BC2)
                for _ in range(6):
                    time.sleep(0.4)
                    if read_u32(h, a4 - 0x2BC2) > t1:
                        return
                    click_at(h, a4, 158, 145, post=0.5)
                return
            click_at(h, a4, 271, 84, post=1.2)
            click_at(h, a4, 158, 108, post=2.2)
    else:
        for _ in range(20):
            pl = read_u16(h, a4 - 0x2BB8)
            tk = read_u32(h, a4 - 0x2BC2)
            if pl < 14 and tk > 0:
                return
            click_at(h, a4, 271, 51, post=1.8)
    raise AssertionError(f"Failed to {'RESUME' if resume else 'ENTER'}")


def stage_hd_copy(dst: Path, cfg: bytes | None = None, import_tmp: Path | None = None) -> None:
    shutil.copytree(BUILD_HD, dst)
    files = dst / "FILES"
    if cfg is not None:
        (files / "DMACTIVE.CFG").write_bytes(cfg)
    if import_tmp is not None:
        shutil.copy2(import_tmp, files / "DMIMPORT.TMP")


def mdir_list(img: Path) -> str:
    env = dict(os.environ, MTOOLS_SKIP_CHECK="1")
    return subprocess.run(["mdir", "-i", str(img), "::"], capture_output=True, text=True, check=True, env=env).stdout


def mtype_file(img: Path, name: str) -> bytes:
    env = dict(os.environ, MTOOLS_SKIP_CHECK="1")
    return subprocess.run(["mtype", "-i", str(img), f"::{name}"], capture_output=True, check=True, env=env).stdout


def test_1_campaign_floppy_boot_and_save(td: Path) -> None:
    print("\n=== TEST 1: Campaign Floppy A:\\CRYPT.DUN Boot, Hooks & Isolated Floppy Save ===", flush=True)
    disk_a = td / "campaign_test.st"
    shutil.copy2(CAMPAIGN_DISK, disk_a)
    hd1 = td / "hd_crypt1"
    cfg = make_cfg("A:\\CRYPT.DUN", "A:\\CRYPT.SAV", "A:\\CRYPT.MAP", imp=0, gear=0)
    stage_hd_copy(hd1, cfg=cfg)

    h = Hatari(game_dir=hd1, snapshot=None, machine="ste", memsize_kb=1024, sound=True,
               extra=["--fast-boot", "yes", "--debug-except", "none", "--disk-a", str(disk_a),
                      "--protect-floppy", "off"])
    try:
        a4 = wait_dm_ready(h)
        assert read_bytes(h, 0x0BDED0, 4) == b"DMCC", "DMACTIVE.CFG not loaded into $0BDED0!"
        enter_or_resume(h, a4, resume=False)
        pl, px, py, pdir = (read_u16(h, a4 - 0x2BB8), read_u16(h, a4 - 0x2BB2),
                            read_u16(h, a4 - 0x2BB4), read_u16(h, a4 - 0x2BB6))
        print(f"  [T1-start] pos=L{pl} ({px},{py}) dir={pdir}", flush=True)
        assert (pl, px, py, pdir) == (0, 2, 2, 2), f"Expected CRYPT start (0,2,2,dir=2), got ({pl},{px},{py},{pdir})"

        # Verify automap decodes custom sign (1,2) & custom champion mirror (3,2)
        h.keypress(0x32); time.sleep(0.9)
        ftr_ptr = read_u32(h, 0x0BDFF4)
        cpx, cpy = read_cam(h)
        write_u16(h, a4 - 0x5730, 1 * 16 + 8 - cpx)
        write_u16(h, a4 - 0x5732, 12 + 2 * 16 + 8 - cpy)
        time.sleep(0.45)
        s_sign = read_cstr(h, ftr_ptr)
        print(f"  [T1-sign] cam=({cpx},{cpy}) {s_sign!r}", flush=True)
        assert "THE CRYPT" in s_sign and "OF ASHES" in s_sign, f"Sign mismatch: {s_sign!r}"

        write_u16(h, a4 - 0x5730, 3 * 16 + 8 - cpx)
        write_u16(h, a4 - 0x5732, 12 + 2 * 16 + 8 - cpy)
        time.sleep(0.45)
        s_mir = read_cstr(h, ftr_ptr)
        print(f"  [T1-mirror] {s_mir!r}", flush=True)
        assert "TORIN" in s_mir and "GUARDIAN" in s_mir, f"Mirror mismatch: {s_mir!r}"
        h.shot(str((DUMP_DIR / "phaseA_crypt_map_ste.png").resolve()))
        h.keypress(0x32); time.sleep(0.8)

        # Turn East to face TORIN's mirror (3,2), screenshot mirror, then resurrect TORIN
        turn_to(h, a4, 1)
        time.sleep(0.4)
        h.shot(str((DUMP_DIR / "phaseA_crypt_mirror_ste.png").resolve()))
        click_at(h, a4, 112, 85, post=0.8)
        click_at(h, a4, 131, 114, post=0.9)
        n_ch = read_u16(h, a4 - 0x2BB0)
        ch0_name = read_cstr(h, a4 - 0x3E5C, 8)
        print(f"  [T1-resurrect] n_ch={n_ch} ch0={ch0_name!r}", flush=True)
        assert n_ch == 1 and ch0_name == "TORIN", f"Expected TORIN resurrected, got n_ch={n_ch} name={ch0_name!r}"

        # Walk South onto pressure pad (2,6) -> gate (2,7) opens
        turn_to(h, a4, 2)
        for _ in range(4):
            h.keypress(0x48); time.sleep(0.55)
        assert (read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4)) == (2, 6), "Did not reach (2,6) pad"
        t27 = 0xFF
        for _ in range(10):
            t27 = read_tile_byte(h, a4, 2, 7)
            if (t27 & 7) == 0:
                break
            time.sleep(0.3)
        print(f"  [T1-pad] door (2,7)=0x{t27:02x}", flush=True)
        assert (t27 & 7) == 0, f"Portcullis (2,7) did not open (byte=0x{t27:02x})!"

        # Step through gate to (2,9), turn West, click hidden wall switch (1,9) -> false wall (7,9) opens
        for _ in range(3):
            h.keypress(0x48); time.sleep(0.55)
        assert (read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4)) == (2, 9), "Did not reach (2,9)"
        turn_to(h, a4, 3)
        disc_before = discovered_bit(h, 0, 1, 9)
        t79_before = read_tile_byte(h, a4, 7, 9)
        click_at(h, a4, 112, 85, post=0.8)
        disc_after = discovered_bit(h, 0, 1, 9)
        t79_after = read_tile_byte(h, a4, 7, 9)
        print(f"  [T1-switch] disc {disc_before}->{disc_after}, false wall (7,9) 0x{t79_before:02x}->0x{t79_after:02x}", flush=True)
        assert not disc_before and disc_after, "Hook #6 failed to mark hidden switch (1,9) discovered!"
        assert (t79_after & 4) != 0, f"Hidden switch failed to open false wall (7,9): 0x{t79_after:02x}"

        # Save to A:\CRYPT.SAV + A:\CRYPT.MAP and wait for both floppy writes to finish
        h.keypress(0x3B); time.sleep(0.8)
        click_at(h, a4, 178, 40, post=1.0)
        t_pre = read_u32(h, a4 - 0x2BC2)
        click_at(h, a4, 82, 108, post=1.0)
        for _ in range(25):
            time.sleep(1.0)
            if read_u16(h, a4 - 0x5608) == 1 and read_u32(h, a4 - 0x2BC2) > t_pre + 2:
                break
        assert read_u16(h, a4 - 0x5608) == 1, "Save did not complete (save_flag != 1)"

        # Verify HD FILES\ did NOT get DMGAME.DAT / DMMAP.DAT
        hd_files = sorted(p.name for p in (Path(h.R) / "C" / "FILES").iterdir())
        print(f"  [T1-hd] FILES={hd_files}", flush=True)
        assert "DMGAME.DAT" not in hd_files and "DMMAP.DAT" not in hd_files, (
            f"Custom save leaked onto HD FILES: {hd_files}"
        )
        # Flush modified .st floppy image cleanly before close() (which sends SIGKILL)
        h.proc.terminate()
        try:
            h.proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            pass
    finally:
        h.close()

    # Check A:\ contents
    listing = mdir_list(disk_a)
    print(f"  [T1-floppy]\n{listing}", flush=True)
    assert "CRYPT    SAV" in listing and "CRYPT    MAP" in listing, f"Missing CRYPT.SAV/MAP on A:\\:\n{listing}"
    cmap = mtype_file(disk_a, "CRYPT.MAP")
    assert len(cmap) == 17936 and cmap[:4] == b"DMM1", f"Bad CRYPT.MAP: len={len(cmap)} hdr={cmap[:4]!r}"

    # Cold-boot RESUME from A:\CRYPT.SAV + A:\CRYPT.MAP
    hd2 = td / "hd_crypt2"
    stage_hd_copy(hd2, cfg=cfg)
    h2 = Hatari(game_dir=hd2, snapshot=None, machine="ste", memsize_kb=1024, sound=True,
                extra=["--fast-boot", "yes", "--debug-except", "none", "--disk-a", str(disk_a)])
    try:
        a4 = wait_dm_ready(h2)
        enter_or_resume(h2, a4, resume=True)
        pos = (read_u16(h2, a4 - 0x2BB8), read_u16(h2, a4 - 0x2BB2), read_u16(h2, a4 - 0x2BB4))
        v22 = visited_bit(h2, 0, 2, 2)
        d19 = discovered_bit(h2, 0, 1, 9)
        ch0 = read_cstr(h2, a4 - 0x3E5C, 8)
        print(f"  [T1-resume] pos={pos} ch0={ch0!r} v(2,2)={v22} disc(1,9)={d19}", flush=True)
        assert pos == (0, 2, 9) and ch0 == "TORIN" and v22 and d19, (
            f"Resume state mismatch: pos={pos} ch0={ch0!r} v(2,2)={v22} disc(1,9)={d19}"
        )
        print("  [PASS] Test 1 — Campaign Floppy A:\\CRYPT.DUN & Isolated Save/Resume!", flush=True)
    finally:
        h2.close()


def test_2_party_carryover(td: Path) -> None:
    print("\n=== TEST 2: Party Carry-Over (DMGAME.DAT -> DMIMPORT.TMP -> CUSTOM\\CRYPT.DUN) ===", flush=True)
    # 2a. Save a vanilla DMGAME.DAT with resurrected HALK (+ carried club)
    hd_van = td / "hd_vanilla"
    stage_hd_copy(hd_van)
    dmgame_out = td / "DMGAME.DAT"
    h = Hatari(game_dir=hd_van, snapshot=None, machine="ste", memsize_kb=1024, sound=True,
               extra=["--fast-boot", "yes", "--debug-except", "none"])
    try:
        a4 = wait_dm_ready(h)
        enter_or_resume(h, a4, resume=False)
        for ch in HOC_WALK:
            h.keypress(KEY_MAP[ch]); time.sleep(0.38)
        time.sleep(0.5)
        turn_to(h, a4, 0)
        click_at(h, a4, 112, 85, post=0.8)
        click_at(h, a4, 131, 114, post=0.9)
        h.keypress(0x3B); time.sleep(0.8)
        click_at(h, a4, 178, 40, post=1.0)
        t_pre = read_u32(h, a4 - 0x2BC2)
        click_at(h, a4, 82, 108, post=1.0)
        for _ in range(25):
            time.sleep(1.0)
            if read_u16(h, a4 - 0x5608) == 1 and read_u32(h, a4 - 0x2BC2) > t_pre + 2:
                break
        assert read_u16(h, a4 - 0x5608) == 1, "Vanilla save did not complete (save_flag != 1)"
        src = Path(h.R) / "C" / "FILES" / "DMGAME.DAT"
        assert src.is_file(), "Vanilla DMGAME.DAT not created!"
        shutil.copy2(src, dmgame_out)
    finally:
        h.close()

    # 2b. Extract DMIMPORT.TMP via dm_dungeon_lib
    imp_tmp = td / "DMIMPORT.TMP"
    res = dml.extract_party_from_save(dmgame_out, imp_tmp, keep_gear=True)
    print(f"  [T2-extract] {res}", flush=True)
    assert res["names"] == ["HALK"] and res["n_items"] >= 1, f"Unexpected extract: {res}"

    # 2c. Boot CUSTOM\CRYPT.DUN with import_flag=1, keep_gear=1
    hd_imp = td / "hd_import"
    cfg = make_cfg("CUSTOM\\CRYPT.DUN", "CUSTOM\\CRYPT.SAV", "CUSTOM\\CRYPT.MAP", imp=1, gear=1)
    stage_hd_copy(hd_imp, cfg=cfg, import_tmp=imp_tmp)
    h2 = Hatari(game_dir=hd_imp, snapshot=None, machine="ste", memsize_kb=1024, sound=True,
                extra=["--fast-boot", "yes", "--debug-except", "none"])
    try:
        a4 = wait_dm_ready(h2)
        enter_or_resume(h2, a4, resume=False)
        pos = (read_u16(h2, a4 - 0x2BB8), read_u16(h2, a4 - 0x2BB2), read_u16(h2, a4 - 0x2BB4))
        n_ch = read_u16(h2, a4 - 0x2BB0)
        ch0_name = read_cstr(h2, a4 - 0x3E5C, 8)
        slots = [read_u16(h2, a4 - 0x3E5C + 0xD4 + i * 2) for i in range(6)]
        h2.shot(str((DUMP_DIR / "phaseA_carryover_ste.png").resolve()))
        print(f"  [T2-loaded] pos={pos} n_ch={n_ch} ch0={ch0_name!r} slots[0..5]={[hex(x) for x in slots]}", flush=True)
        assert pos == (0, 2, 2), f"Expected (0,2,2), got {pos}"
        assert n_ch == 1 and ch0_name == "HALK", f"Expected imported HALK, got n_ch={n_ch} name={ch0_name!r}"
        assert any(s != 0xFFFF for s in slots), f"Expected carried gear OID in slots 0..5, got {slots}"
        print("  [PASS] Test 2 — Party Carry-Over (HALK + Gear) into CRYPT.DUN!", flush=True)
    finally:
        h2.close()


def main() -> None:
    dml._self_test()
    assert CAMPAIGN_DISK.is_file(), f"Missing {CAMPAIGN_DISK}"
    with tempfile.TemporaryDirectory() as td:
        td_p = Path(td)
        test_1_campaign_floppy_boot_and_save(td_p)
        test_2_party_carryover(td_p)
    print("\n[ALL PHASE A & B VERIFICATION TESTS PASSED]", flush=True)


if __name__ == "__main__":
    main()
