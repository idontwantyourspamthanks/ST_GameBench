#!/usr/bin/env python3
"""Phase 5 end-to-end persistence, vanilla compatibility & crash-kill VHD durability tests.

Tests:
  A. In-Game Save + Cold-Boot Resume (STE 1 MB GEMDOS HD):
       - Walk to HALK (0,7,9), resurrect HALK, pin (7,9)=2 [KEY] and (8,9)=1 [?]
       - Trigger in-game DM Save -> SAVE AND PLAY
       - Assert FILES/DMGAME.DAT and FILES/DMMAP.DAT (17,936 B, 'DMM1', v1, game_tick)
       - Cold boot -> RESUME -> assert visited(0,1,3), visited(0,7,9), pins preserved!
  B. Vanilla DMGAME.DAT Compatibility & Tick-Mismatch Safety:
       - B1: Remove DMMAP.DAT, keep DMGAME.DAT -> RESUME succeeds cleanly, old map cleared
       - B2: Corrupt game_tick in DMMAP.DAT header -> RESUME discards sidecar cleanly
  C. Standalone 8 MB ACSI .vhd Cold Boot + Hard Crash-Kill Durability (fsck.fat):
       - Build build/DungeonMaster_v2.0.vhd using HDDRIVER + FAT16 BGM (make_game_vhds pattern)
       - Boot 4 MB STE TOS 1.62 with --gemdos-drive skip --acsi 0=... --fast-boot no
       - Walk, resurrect HALK, pin (7,9)=2, Save in-game, wait 2 s, SIGKILL Hatari!
       - Run fsck.fat -n on partition offset 1024 -> 0 errors, mdir shows DMGAME.DAT + DMMAP.DAT
       - Cold boot same .vhd -> RESUME -> assert explored tiles & pins survived power-off!
       - Also smoke-boot .vhd on 1 MB STE and 4 MB TT030 (--mmu true).
"""
from __future__ import annotations

import os
import re
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH = GAME_DIR.parent.parent.parent.parent
HD_ASSETS = BENCH / "hd"
BUILD_HD = GAME_DIR / "build" / "hd"
VHD_PATH = GAME_DIR / "build" / "DungeonMaster_v2.0.vhd"
DUMP_DIR = GAME_DIR / "work" / "dumps"
DUMP_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(BENCH / "tools"))
from stharness import Hatari  # noqa: E402

HOC_WALK = "UUUULLLDDDDDLLULLULUUUUURR"
KEY_MAP = {"U": 0x48, "D": 0x50, "L": 0x4B, "R": 0x4D}
SECTOR = 512
FIRST_LBA = 2
DMMAP_FILE_LEN = 17936


def run_cmd(cmd, env=None) -> str:
    r = subprocess.run([str(c) for c in cmd], env=env, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"Command failed ({r.returncode}): {cmd}\n{r.stdout}{r.stderr}")
    return r.stdout


def fix_sum(sec: bytearray, want: int = 0x1234) -> None:
    sec[510:512] = b"\0\0"
    s = sum(struct.unpack(">256H", bytes(sec))) & 0xFFFF
    struct.pack_into(">H", sec, 510, (want - s) & 0xFFFF)


def build_dm_vhd(vhd_out: Path, size_kb: int = 8192) -> Path:
    """Build standalone 8 MB bootable ACSI .vhd with C:\\DUNGEON\\RUNME.TOS autorun."""
    for f in ("HDDRIVER.SYS", "hddriver_root.bin", "hddriver_pboot.bin"):
        assert (HD_ASSETS / f).is_file(), f"Missing {HD_ASSETS / f}"
    env = dict(os.environ, MTOOLS_SKIP_CHECK="1")
    inf_1x = (
        "#a000000", "#b000000", "#c???000?000<00<?00;;400;0;;;4440??0;;?0?;0;;;0??03111103",
        "#d" + " " * 45, "#E 18 13 ",
        "#W 00 00 00 07 26 0C 00 @", "#W 00 00 02 0B 24 09 00 @",
        "#W 00 00 04 0F 22 09 00 @", "#W 00 00 06 01 20 09 00 @",
        "#C 01 01 00 FF c CARTRIDGE@ @ ", "#M 01 00 00 FF C HARD DISK@ @ ",
        "#M 00 00 00 FF A FLOPPY DISK@ @ ", "#M 00 01 00 FF B FLOPPY DISK@ @ ",
        "#T 00 07 02 FF   TRASH@ @ ", "#F FF 04   @ *.*@ ", "#D FF 01   @ *.*@ ",
        "#G 03 FF   *.APP@ @ ", "#G 03 FF   *.PRG@ @ ", "#P 03 FF   *.TTP@ @ ", "#F 03 04   *.TOS@ @ ",
        "#Z 01 C:\\DUNGEON\\RUNME.TOS@ @",
    )
    inf_2x = (
        "#a000000", "#b000000", "#c7770007000600070055200505552220770557075055507703111103",
        "#d" + " " * 45, "#E 18 03 00 06 43",
        "#W 00 00 00 07 26 0C 00 @", "#W 00 00 02 0B 24 09 00 @",
        "#W 00 00 04 0F 22 09 00 @", "#W 00 00 06 01 20 09 00 @",
        "#W 00 00 04 07 22 0C 00 @", "#W 00 00 0C 0B 1A 09 00 @",
        "#W 00 00 08 0F 1E 09 00 @", "#W 00 00 06 01 20 09 00 @",
        "#C 01 01 00 FF c CARTRIDGE@ @ ", "#M 00 01 00 FF C HARD DISK@ @ ",
        "#M 00 00 00 FF A FLOPPY DISK@ @ ", "#M 00 01 00 FF B FLOPPY DISK@ @ ",
        "#T 00 07 02 FF   TRASH@ @ ", "#F FF 04   @ *.*@ ", "#D FF 01   @ *.*@ ",
        "#G 03 FF   *.APP@ @ ", "#G 03 FF   *.PRG@ @ ", "#Y 03 FF   *.GTP@ @ ",
        "#P 03 FF   *.TTP@ @ ", "#F 03 04   *.TOS@ @ ",
        "#Z 01 C:\\DUNGEON\\RUNME.TOS@ @",
    )
    psz = size_kb * 2
    total = FIRST_LBA + psz
    vhd_out.parent.mkdir(parents=True, exist_ok=True)
    with open(vhd_out, "wb") as f:
        f.truncate(total * SECTOR)
    run_cmd([
        "mkfs.fat", "-F", "16", "-s", "2", "-S", "512", "-R", "1", "-f", "2", "-r", "512",
        "-i", "41544d53", "--offset", FIRST_LBA, "-n", "DUNGEON", vhd_out, psz // 2,
    ])
    with open(vhd_out, "rb") as f:
        f.seek(FIRST_LBA * SECTOR)
        mk = f.read(SECTOR)
    root = bytearray((HD_ASSETS / "hddriver_root.bin").read_bytes()[:SECTOR])
    root[0x1B6:0x200] = b"\0" * (0x200 - 0x1B6)
    struct.pack_into(">L", root, 0x1C2, total)
    root[0x1C6] = 0x81
    root[0x1C7:0x1CA] = b"BGM"
    struct.pack_into(">LL", root, 0x1CA, FIRST_LBA, psz)
    fix_sum(root)
    pb = bytearray((HD_ASSETS / "hddriver_pboot.bin").read_bytes()[:SECTOR])
    pb[3:0x34] = mk[3:0x34]
    fix_sum(pb)
    with open(vhd_out, "r+b") as f:
        f.write(root)
        f.seek(FIRST_LBA * SECTOR)
        f.write(pb)

    tgt = f"{vhd_out}@@{FIRST_LBA * SECTOR}"
    run_cmd(["mcopy", "-i", tgt, "-m", HD_ASSETS / "HDDRIVER.SYS", "::HDDRIVER.SYS"], env=env)
    with tempfile.TemporaryDirectory() as td:
        infs = Path(td)
        d1 = ("".join(l + "\r\n" for l in inf_1x)).encode("latin-1") + b"\x1a"
        d2 = ("".join(l + "\r\n" for l in inf_2x)).encode("latin-1")
        (infs / "DESKTOP.INF").write_bytes(d1)
        (infs / "NEWDESK.INF").write_bytes(d2)
        run_cmd(["mcopy", "-i", tgt, "-m", infs / "DESKTOP.INF", "::DESKTOP.INF"], env=env)
        run_cmd(["mcopy", "-i", tgt, "-m", infs / "NEWDESK.INF", "::NEWDESK.INF"], env=env)
    run_cmd(["mmd", "-i", tgt, "::DUNGEON"], env=env)
    for p in sorted(BUILD_HD.iterdir()):
        run_cmd(["mcopy", "-i", tgt, "-s", "-m", p, "::DUNGEON/"], env=env)
    print(f"[VHD] built {vhd_out} ({vhd_out.stat().st_size:,} B)", flush=True)
    return vhd_out


def read_bytes(h: Hatari, addr: int, n: int) -> bytes:
    last_out = ""
    got = bytearray()
    for attempt in range(5):
        out = h.debug(f"m ${addr:x} {n}", wait=1.0 + attempt * 0.45)
        last_out = out
        got = bytearray()
        for ln in out.splitlines():
            m = re.match(r"^\s*>?\s*[0-9A-Fa-f]{6,8}:\s+((?:[0-9A-Fa-f]{2}\s+)+)", ln)
            if m:
                got.extend(bytes.fromhex(m.group(1)))
        if len(got) >= n:
            return bytes(got[:n])
        time.sleep(0.4)
    raise RuntimeError(f"Short read at ${addr:06x} (got {len(got)}/{n}):\n{last_out}")


def read_u16(h: Hatari, addr: int) -> int:
    return int.from_bytes(read_bytes(h, addr, 2), "big")


def read_u32(h: Hatari, addr: int) -> int:
    return int.from_bytes(read_bytes(h, addr, 4), "big")


def write_u16(h: Hatari, addr: int, val: int) -> None:
    h.debug(f"w ${addr:x} ${(val >> 8) & 0xFF:02x} ${val & 0xFF:02x}", wait=0.3)


def visited_bit(h: Hatari, lvl: int, x: int, y: int) -> bool:
    off = lvl * 128 + y * 4 + (x >> 3)
    return bool(read_bytes(h, 0x0C4000 + off, 1)[0] & (1 << (x & 7)))


def pin_nibble(h: Hatari, lvl: int, x: int, y: int) -> int:
    off = lvl * 512 + y * 16 + (x >> 1)
    b = read_bytes(h, 0x0C6A00 + off, 1)[0]
    return (b >> 4) if (x & 1) else (b & 0x0F)


def click_at(h: Hatari, a4: int, x: int, y: int, btn: str = "1", hold: float = 0.28, post: float = 0.65) -> None:
    write_u16(h, a4 - 0x5730, x)
    write_u16(h, a4 - 0x5732, y)
    time.sleep(0.35)
    h._xdo("windowactivate", "--sync", h.win)
    h._xdo("mousedown", btn)
    time.sleep(hold)
    h._xdo("mouseup", btn)
    time.sleep(post)


def wait_dm_ready(h: Hatari, machine: str = "ste", vhd: bool = False) -> int:
    if machine == "tt":
        time.sleep(32)
    elif vhd:
        time.sleep(22)
    else:
        time.sleep(10)
    h.keypress(57); time.sleep(6)
    h.keypress(57); time.sleep(12 if not vhd else 16)
    magic = b""
    for i in range(30):
        try:
            magic = read_bytes(h, 0x0BDFF8, 4)
        except RuntimeError:
            time.sleep(3.0)
            continue
        if magic in (b"DMMP", b"DMMF"):
            break
        if i in (2, 5, 8, 12, 16, 20):
            h.keypress(57)
        time.sleep(2.0)
    assert magic == b"DMMP", f"Expected b'DMMP', got {magic!r}"
    dm_base = read_u32(h, 0x0BDFFC)
    a4 = dm_base + 0x27C58
    # Wait for Entrance screen (pl == 0xFF) or active play (pl < 14 and tick > 0)
    for _ in range(35):
        pl = read_u16(h, a4 - 0x2BB8)
        tk = read_u32(h, a4 - 0x2BC2)
        if pl == 0x00FF or (pl < 14 and tk > 0):
            time.sleep(1.0)
            return a4
        time.sleep(1.0)
    raise AssertionError("DM never reached Entrance screen")


def enter_or_resume(h: Hatari, a4: int, resume: bool = False) -> None:
    if resume:
        # Entrance RESUME button id=201: (244..298, 76..93) -> (271, 84)
        # Then confirm LOAD SAVED GAME dialog (158,108) -> dismiss "GAME LOADED, READY TO PLAY." OK (63..254, 138..152 -> 158,145)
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
    pl = read_u16(h, a4 - 0x2BB8)
    raise AssertionError(f"Failed to {'RESUME' if resume else 'ENTER'} (pl={pl})")


def walk_resurrect_pin_save(h: Hatari, a4: int, tag: str, do_shots: bool = False) -> int:
    print(f"  [{tag}] walking HoC to HALK (7,9)...", flush=True)
    for ch in HOC_WALK:
        h.keypress(KEY_MAP[ch])
        time.sleep(0.38)
    time.sleep(0.5)
    assert (read_u16(h, a4 - 0x2BB8), read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4)) == (0, 7, 9)

    # Turn North (dir == 0) to face HALK's mirror at (7,8)
    for _ in range(4):
        if read_u16(h, a4 - 0x2BB6) == 0:
            break
        click_at(h, a4, 304, 135, post=0.55)
    assert read_u16(h, a4 - 0x2BB6) == 0, f"Expected dir=0, got {read_u16(h, a4 - 0x2BB6)}"

    # Click mirror center (112, 85), then RESURRECT blue box (103..159, 85..143) -> (131, 114)
    click_at(h, a4, 112, 85, post=0.8)
    if do_shots:
        h.shot(str(DUMP_DIR / "phase5_mirror_ste.png"))
    click_at(h, a4, 131, 114, post=0.9)

    # Open map, pin (7,9) twice -> [KEY]=2, pin (8,9) once -> [?]=1, close map
    h.keypress(0x32)
    time.sleep(0.9)
    # cam=(0, 4)
    for tx, ty, want in ((7, 9, 2), (8, 9, 1)):
        mx, my = tx * 16 + 8, 12 + (ty - 4) * 16 + 8
        for _ in range(4):
            if pin_nibble(h, 0, tx, ty) == want:
                break
            click_at(h, a4, mx, my, btn="3", post=0.55)
    assert pin_nibble(h, 0, 7, 9) == 2 and pin_nibble(h, 0, 8, 9) == 1, (
        f"Unexpected pins: (7,9)={pin_nibble(h,0,7,9)} (8,9)={pin_nibble(h,0,8,9)}"
    )
    h.keypress(0x32)
    time.sleep(0.9)

    # Open HALK's inventory with F1 (scancode 0x3B), then click DISK/Save (id=140: 174..182, 36..44 -> 178,40)
    h.keypress(0x3B); time.sleep(0.8)
    click_at(h, a4, 178, 40, post=1.0)
    if do_shots:
        h.shot(str(DUMP_DIR / "phase5_savedlg_ste.png"))
    # Click SAVE AND PLAY (id=210 overlaps both full-screen & viewport dialogs at 82,108)
    tick_before_save = read_u32(h, a4 - 0x2BC2)
    click_at(h, a4, 82, 108, post=3.0)
    if do_shots:
        h.shot(str(DUMP_DIR / "phase5_aftersave_ste.png"))
    print(f"  [{tag}] saved at tick~{tick_before_save}", flush=True)
    return tick_before_save


def discovered_bit(h: Hatari, lvl: int, x: int, y: int) -> bool:
    off = lvl * 128 + y * 4 + (x >> 3)
    return bool(read_bytes(h, 0x0C4700 + off, 1)[0] & (1 << (x & 7)))


def read_cstr(h: Hatari, addr: int, maxlen: int = 60) -> str:
    return read_bytes(h, addr, maxlen).split(b"\x00", 1)[0].decode("ascii", "replace")


def turn_to(h: Hatari, a4: int, want_dir: int) -> None:
    for _ in range(4):
        if read_u16(h, a4 - 0x2BB6) == want_dir:
            return
        click_at(h, a4, 304, 135, post=0.5)
    assert read_u16(h, a4 - 0x2BB6) == want_dir, f"Failed to turn to dir={want_dir}"


def test_pressure_pad_and_wall_switch(h: Hatari, a4: int) -> None:
    """Test A3: verify visible pressure pad (6,9) & Hook #6 hidden wall switch (3,14)."""
    print("  [A3-hooks] closing inventory and walking (7,9) -> (6,9) pressure pad -> (4,9) -> (4,14)...", flush=True)
    # Close HALK's inventory (X id=11: 210..218, 36..44 -> 214,40) if open
    click_at(h, a4, 214, 40, post=0.6)
    ftr_ptr = read_u32(h, 0x0BDFF4)
    # Turn West (dir=3), step onto visible floor pad (6,9) (opens door (5,9) with living HALK)
    turn_to(h, a4, 3)
    h.keypress(0x48); time.sleep(0.55)
    px, py = read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4)
    assert (px, py) == (6, 9), f"Expected (6,9), got ({px},{py})"

    # Open map and inspect (6,9) -> PRESSURE PAD
    h.keypress(0x32); time.sleep(0.8)
    cam_y = max(0, min(19 - 11, py - 5))
    write_u16(h, a4 - 0x5730, 6 * 16 + 8)
    write_u16(h, a4 - 0x5732, 12 + (9 - cam_y) * 16 + 8)
    time.sleep(0.5)
    s_pad = read_cstr(h, ftr_ptr)
    print(f"  [A3-pad] hover (6,9): {s_pad!r}", flush=True)
    assert "PRESSURE PAD" in s_pad, f"Expected PRESSURE PAD on (6,9), got {s_pad!r}"
    h.keypress(0x32); time.sleep(0.7)

    # Step West through open door (5,9) to (4,9)
    for _ in range(2):
        h.keypress(0x48); time.sleep(0.6)
    px, py = read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4)
    assert (px, py) == (4, 9), f"Expected (4,9) past door (5,9), got ({px},{py})"

    # Turn South (dir=2) and walk 5 steps to (4,14)
    turn_to(h, a4, 2)
    for _ in range(5):
        h.keypress(0x48); time.sleep(0.45)
    px, py = read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4)
    assert (px, py) == (4, 14), f"Expected (4,14), got ({px},{py})"

    # Turn West (dir=3) to face wall (3,14) holding DB3[7] (atype=13, gfx=8)
    turn_to(h, a4, 3)

    # BEFORE clicking (3,14): must be hidden (strict zero-spoiler!)
    disc_before = discovered_bit(h, 0, 3, 14)
    h.keypress(0x32); time.sleep(0.8)
    cam_y = max(0, min(19 - 11, py - 5))
    mx, my = 3 * 16 + 8, 12 + (14 - cam_y) * 16 + 8
    write_u16(h, a4 - 0x5730, mx)
    write_u16(h, a4 - 0x5732, my)
    time.sleep(0.5)
    s_before = read_cstr(h, ftr_ptr)
    print(f"  [A3-switch before] disc={disc_before} hover={s_before!r}", flush=True)
    assert not disc_before and "STONE WALL" in s_before, (
        f"Spoiler leak on (3,14) before click! disc={disc_before} hover={s_before!r}"
    )
    h.keypress(0x32); time.sleep(0.7)

    # Click the wall switch in DM's viewport (112, 85)
    click_at(h, a4, 112, 85, post=0.8)
    disc_after = discovered_bit(h, 0, 3, 14)
    h.keypress(0x32); time.sleep(0.8)
    write_u16(h, a4 - 0x5730, mx)
    write_u16(h, a4 - 0x5732, my)
    time.sleep(0.5)
    s_after = read_cstr(h, ftr_ptr)
    print(f"  [A3-switch after] disc={disc_after} hover={s_after!r}", flush=True)
    assert disc_after and "WALL SWITCH" in s_after, (
        f"Hook #6 failed on (3,14)! disc={disc_after} hover={s_after!r}"
    )
    h.keypress(0x32); time.sleep(0.6)
    print("  [PASS] Test A3 — Pressure pad + Hook #6 hidden wall-switch discovery", flush=True)


def test_gemdos_persistence() -> None:
    print("\n=== TEST A & B: GEMDOS HD Save/Resume + Vanilla/Mismatch Safety ===", flush=True)
    save_box = Path(tempfile.mkdtemp(prefix="dm_p5_saves_"))
    save_files = save_box / "FILES"
    save_files.mkdir(parents=True, exist_ok=True)
    try:
        # Test A1: Save
        h = Hatari(game_dir=BUILD_HD, snapshot=None, machine="ste", memsize_kb=1024, sound=True, extra=["--debug-except", "none"])
        try:
            a4 = wait_dm_ready(h)
            enter_or_resume(h, a4, resume=False)
            tick_save = walk_resurrect_pin_save(h, a4, "A1-save", do_shots=True)
            files_dir = h.R / "C" / "FILES"
            print(f"  C/FILES/ listing: {sorted(p.name for p in files_dir.iterdir())}", flush=True)
            for fname in ("DMGAME.DAT", "DMMAP.DAT"):
                src = files_dir / fname
                if src.is_file():
                    shutil.copy2(src, save_files / fname)
        finally:
            h.close()

        dmgame = save_files / "DMGAME.DAT"
        dmmap = save_files / "DMMAP.DAT"
        print(f"  DMGAME.DAT exists={dmgame.is_file()} size={dmgame.stat().st_size if dmgame.is_file() else 0}", flush=True)
        print(f"  DMMAP.DAT  exists={dmmap.is_file()} size={dmmap.stat().st_size if dmmap.is_file() else 0}", flush=True)
        assert dmgame.is_file() and dmgame.stat().st_size > 1000, "DMGAME.DAT missing or too small!"
        assert dmmap.is_file() and dmmap.stat().st_size == DMMAP_FILE_LEN, "DMMAP.DAT missing or wrong size!"
        hdr = dmmap.read_bytes()[:16]
        magic, ver, res, saved_tick, lvl_mask = struct.unpack(">4sHHII", hdr)
        print(f"  DMMAP.DAT header: magic={magic!r} ver={ver} tick={saved_tick} lvl_mask={lvl_mask:#x}", flush=True)
        assert magic == b"DMM1" and ver == 1 and res == 0
        assert abs(saved_tick - tick_save) <= 10, f"tick mismatch: saved={saved_tick} vs before={tick_save}"
        saved_dmmap_bytes = dmmap.read_bytes()

        # Test A2: Cold-boot RESUME -> assert tiles & pins restored!
        h = Hatari(game_dir=BUILD_HD, overlay=save_box, snapshot=None, machine="ste", memsize_kb=1024, sound=True, extra=["--debug-except", "none"])
        try:
            a4 = wait_dm_ready(h)
            enter_or_resume(h, a4, resume=True)
            time.sleep(0.8)
            pos = (read_u16(h, a4 - 0x2BB8), read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4))
            v_start = visited_bit(h, 0, 1, 3)
            v_halk = visited_bit(h, 0, 7, 9)
            p_halk = pin_nibble(h, 0, 7, 9)
            p_adj = pin_nibble(h, 0, 8, 9)
            print(f"  [A2-resume] pos={pos} v(1,3)={v_start} v(7,9)={v_halk} p(7,9)={p_halk} p(8,9)={p_adj}", flush=True)
            assert pos == (0, 7, 9) and v_start and v_halk and p_halk == 2 and p_adj == 1
            h.keypress(0x32)
            time.sleep(0.9)
            h.shot(str(DUMP_DIR / "phase5_resumed_ste.png"))
            h.keypress(0x32)
            time.sleep(0.6)
            print("  [PASS] Test A — Save & Cold-Boot Resume", flush=True)
            # Test A3: Pressure pad + Hook #6 hidden wall-switch discovery while HALK is alive
            test_pressure_pad_and_wall_switch(h, a4)
        finally:
            h.close()

        # Test B1: Vanilla DMGAME.DAT (no DMMAP.DAT)
        dmmap.unlink()
        h = Hatari(game_dir=BUILD_HD, overlay=save_box, snapshot=None, machine="ste", memsize_kb=1024, sound=True, extra=["--debug-except", "none"])
        try:
            a4 = wait_dm_ready(h)
            enter_or_resume(h, a4, resume=True)
            time.sleep(0.8)
            pos = (read_u16(h, a4 - 0x2BB8), read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4))
            v_start = visited_bit(h, 0, 1, 3)
            v_halk = visited_bit(h, 0, 7, 9)
            p_halk = pin_nibble(h, 0, 7, 9)
            print(f"  [B1-vanilla] pos={pos} v(1,3)={v_start} v(7,9)={v_halk} p(7,9)={p_halk}", flush=True)
            assert pos == (0, 7, 9) and not v_start and v_halk and p_halk == 0
            print("  [PASS] Test B1 — Vanilla DMGAME.DAT fallback", flush=True)
        finally:
            h.close()

        # Test B2: Mismatched game_tick in DMMAP.DAT header
        bad = bytearray(saved_dmmap_bytes)
        bad[11] = (bad[11] + 1) & 0xFF
        dmmap.write_bytes(bytes(bad))
        h = Hatari(game_dir=BUILD_HD, overlay=save_box, snapshot=None, machine="ste", memsize_kb=1024, sound=True, extra=["--debug-except", "none"])
        try:
            a4 = wait_dm_ready(h)
            enter_or_resume(h, a4, resume=True)
            time.sleep(0.8)
            pos = (read_u16(h, a4 - 0x2BB8), read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4))
            v_start = visited_bit(h, 0, 1, 3)
            p_halk = pin_nibble(h, 0, 7, 9)
            print(f"  [B2-mismatch] pos={pos} v(1,3)={v_start} p(7,9)={p_halk}", flush=True)
            assert pos == (0, 7, 9) and not v_start and p_halk == 0
            print("  [PASS] Test B2 — Tick-mismatch safely discarded", flush=True)
        finally:
            h.close()
    finally:
        shutil.rmtree(save_box, ignore_errors=True)


def test_vhd_crash_durability() -> None:
    print("\n=== TEST C: Standalone ACSI .vhd Cold Boot + Crash-Kill Dfree() Durability ===", flush=True)
    build_dm_vhd(VHD_PATH)

    # C1: Boot 4 MB STE TOS 1.62 from VHD (no GEMDOS drive!), save, wait 2 s, SIGKILL!
    empty_dir = Path(tempfile.mkdtemp(prefix="dm_vhd_empty_"))
    try:
        h = Hatari(
            game_dir=empty_dir, snapshot=None, machine="ste", memsize_kb=4096,
            autorun="", sound=True,
            extra=["--gemdos-drive", "skip", "--acsi", f"0={VHD_PATH}", "--fast-boot", "no", "--debug-except", "none"],
        )
        try:
            a4 = wait_dm_ready(h, machine="ste", vhd=True)
            enter_or_resume(h, a4, resume=False)
            walk_resurrect_pin_save(h, a4, "C1-vhd-save", do_shots=False)
            time.sleep(2.0)
            print(f"  [C1] sending SIGKILL to Hatari PID {h.proc.pid} (simulating power-off)!", flush=True)
            os.kill(h.proc.pid, signal.SIGKILL)
            h.proc.wait(timeout=10)
        finally:
            h.close()

        # C2: fsck.fat -n + mdir check on partition offset 1024
        with tempfile.NamedTemporaryFile(suffix=".img", delete=False) as tf:
            part_img = Path(tf.name)
        try:
            raw_vhd = VHD_PATH.read_bytes()
            part_img.write_bytes(raw_vhd[FIRST_LBA * SECTOR:])
            fsck = subprocess.run(["fsck.fat", "-n", str(part_img)], capture_output=True, text=True)
            print(f"  [fsck.fat rc={fsck.returncode}] {fsck.stdout.strip()}", flush=True)
            # HDDRIVER's pboot intentionally keeps `bra.s +2` at 0x34 (overlaps last 2 B of FAT16 label);
            # fail on any real FAT/cluster/directory/size error!
            bad_lines = [
                ln for ln in fsck.stdout.splitlines()
                if ln.strip()
                and not ln.startswith("fsck.fat ")
                and not ln.startswith("Leaving filesystem unchanged.")
                and "volume label" not in ln.lower()
                and not re.match(r"^/.+: \d+ files, \d+/\d+ clusters$", ln.strip())
            ]
            assert not bad_lines and (fsck.returncode in (0, 1)), (
                f"FAT errors after crash-kill!\n{fsck.stdout}\n{fsck.stderr}"
            )
            env = dict(os.environ, MTOOLS_SKIP_CHECK="1")
            mdir = run_cmd(["mdir", "-i", f"{VHD_PATH}@@{FIRST_LBA * SECTOR}", "::/DUNGEON/FILES"], env=env)
            print(f"  [mdir FILES]\n{mdir}", flush=True)
            assert "DMGAME" in mdir and "DMMAP" in mdir and str(DMMAP_FILE_LEN) in mdir, (
                f"Expected DMGAME.DAT and DMMAP.DAT ({DMMAP_FILE_LEN} B) in VHD!"
            )
        finally:
            part_img.unlink(missing_ok=True)

        # C3: Cold-boot same VHD on 4 MB STE -> RESUME -> assert survived power-off!
        h = Hatari(
            game_dir=empty_dir, snapshot=None, machine="ste", memsize_kb=4096,
            autorun="", sound=True,
            extra=["--gemdos-drive", "skip", "--acsi", f"0={VHD_PATH}", "--fast-boot", "no", "--debug-except", "none"],
        )
        try:
            a4 = wait_dm_ready(h, machine="ste", vhd=True)
            enter_or_resume(h, a4, resume=True)
            time.sleep(0.8)
            pos = (read_u16(h, a4 - 0x2BB8), read_u16(h, a4 - 0x2BB2), read_u16(h, a4 - 0x2BB4))
            v_start = visited_bit(h, 0, 1, 3)
            v_halk = visited_bit(h, 0, 7, 9)
            p_halk = pin_nibble(h, 0, 7, 9)
            print(f"  [C3-vhd-resume] pos={pos} v(1,3)={v_start} v(7,9)={v_halk} p(7,9)={p_halk}", flush=True)
            assert pos == (0, 7, 9) and v_start and v_halk and p_halk == 2
            print("  [PASS] Test C3 — VHD save & map survived hard power-off!", flush=True)
        finally:
            h.close()

        # C4: Smoke cold-boot VHD on 1 MB STE and 2 MB Mega STE (TT030 ACSI HDDRIVER+D15RF caveat documented in RE_MAP.md)
        for tag, mach, mem, extra_opts in [
            ("ste1",     "ste",     1024, []),
            ("megaste2", "megaste", 2048, []),
        ]:
            h = Hatari(
                game_dir=empty_dir, snapshot=None, machine=mach, memsize_kb=mem,
                autorun="", sound=True,
                extra=["--gemdos-drive", "skip", "--acsi", f"0={VHD_PATH}", "--fast-boot", "no", "--debug-except", "none"] + extra_opts,
            )
            try:
                a4 = wait_dm_ready(h, machine=mach, vhd=True)
                print(f"  [PASS] VHD smoke boot {tag} (A4=${a4:06x})", flush=True)
            finally:
                h.close()

        # Restore clean VHD (no test save files baked into build/DungeonMaster_v2.0.vhd)
        build_dm_vhd(VHD_PATH)
    finally:
        shutil.rmtree(empty_dir, ignore_errors=True)


def main() -> None:
    test_gemdos_persistence()
    test_vhd_crash_durability()
    print("\n[ALL PHASE 5 TESTS PASSED]", flush=True)


if __name__ == "__main__":
    main()
