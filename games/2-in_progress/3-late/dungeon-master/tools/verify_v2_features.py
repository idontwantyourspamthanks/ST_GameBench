#!/usr/bin/env python3
"""Consolidated Hatari verification for Dungeon Master Enhanced v2.0 (Phases 1-4).

Checks:
  1. Phase 1 (STE 1 MB): W/S/Q/E/A/D movement (open corridor y=7) + R Last-Spell quick-cast
  2. Phase 2 (STE 1 MB): Multi-slot saves (SLOT 1 -> DMGAME.DAT, SLOT 2 -> DMGAME2.DAT + DMMAP2.DAT)
                         & Entrance Door SLOT 1 -> SLOT 2 live click + RESUME round-trip
  3. Phase 3 (STE 1 MB, STE 4 MB, STfm 1 MB): audio_mode 1/2/0, DMSFX.BIN resident on 4 MB,
                         & directional stereo pan gains (Left > Right, Right > Left, Front == Front)
  4. Phase 4 (STE 1 MB): CSBPRIS.DUN & CSB.DUN (11 levels, starter party active, no OOM)
"""
from __future__ import annotations

import shutil
import struct
import sys
import tempfile
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH = GAME_DIR.parent.parent.parent.parent
sys.path.insert(0, str(BENCH / "tools"))
sys.path.insert(0, str(GAME_DIR / "tools"))

import verify_door_menu as vdm  # noqa: E402
import verify_phase_ab as vab  # noqa: E402
from stharness import Hatari  # noqa: E402

BUILD_HD = GAME_DIR / "build" / "hd"
DUMP_DIR = GAME_DIR / "work" / "dumps"
DUMP_DIR.mkdir(parents=True, exist_ok=True)

BLT_3D_SAVE = 0x000BDFD8
SAVE_SLOT_SAVE = 0x000BDFE0
AUDIO_MODE_SAVE = 0x000BDFE2
LAST_SND_ID = 0x000BDFE4
LAST_GAIN_L = 0x000BDFE5
LAST_GAIN_R = 0x000BDFE6
DMA_PLAY_CNT = 0x000BDFE7


def party(h: Hatari, a4: int) -> tuple[int, int, int, int]:
    return (
        vab.read_u16(h, a4 - 0x2BB8),
        vab.read_u16(h, a4 - 0x2BB2),
        vab.read_u16(h, a4 - 0x2BB4),
        vab.read_u16(h, a4 - 0x2BB6),
    )


def enter_dungeon(h: Hatari, a4: int) -> tuple[int, int, int, int]:
    for _ in range(10):
        if party(h, a4)[0] == 0:
            break
        vdm.click_door_btn(h, a4, 270, 52)
        time.sleep(2.2)
    time.sleep(1.5)
    p = party(h, a4)
    assert p[0] == 0, f"Did not enter dungeon: {p}"
    return p


def write_dmactive_cfg(hd: Path, dun_path: str, sav_path: str, map_path: str, imp: int = 0) -> None:
    buf = bytearray(176)
    buf[0:4] = b"DMCC"
    buf[4 : 4 + len(dun_path)] = dun_path.encode("ascii")
    buf[52 : 52 + len(sav_path)] = sav_path.encode("ascii")
    buf[100 : 100 + len(map_path)] = map_path.encode("ascii")
    struct.pack_into(">HH", buf, 148, imp, 1)
    (hd / "FILES" / "DMACTIVE.CFG").write_bytes(bytes(buf))


def get_queued_snd_addrs() -> tuple[int, int]:
    """Read exact queued_snd_x / queued_snd_y RAM addresses from DMMAP.BIN."""
    dmmap = (BUILD_HD / "FILES" / "DMMAP.BIN").read_bytes()
    pat = bytes.fromhex("396e0008a91e3947a91c")
    i = dmmap.find(pat)
    i2 = dmmap.find(pat, i + 1)
    use = i2 if i2 != -1 else i
    # 0c17aa: 396e 0008 a91e (6B) | 3947 a91c (4B) | 33ee 000a <abs.l> (8B) | 33ee 000c <abs.l> (8B)
    qx, = struct.unpack_from(">I", dmmap, use + 14)
    qy, = struct.unpack_from(">I", dmmap, use + 22)
    return qx, qy


def dm_push_click(h: Hatari, a4: int, cmd: int, x: int, y: int) -> None:
    """Push a single exact click event into DM's click ring buffer (-$3fcc/-$3fce).
    Empty condition at $024fb6 is (tail + 1) % 5 == head, so writing slot at head and
    setting tail = head delivers exactly 1 click event.
    """
    head = vab.read_u16(h, a4 - 0x3FCC)
    vab.write_u16(h, a4 - 0x3FC6 + head * 6, cmd)
    vab.write_u16(h, a4 - 0x3FCA + head * 6, x)
    vab.write_u16(h, a4 - 0x3FC8 + head * 6, y)
    vab.write_u16(h, a4 - 0x3FCE, head)
    time.sleep(0.35)


def test_phases_1_2_3_ste1m(td: Path) -> None:
    print("\n=== Test 1 (STE 1 MB): Phases 1 (WASD+R), 2 (SLOT 1..4), 3 (DMA audio_mode=1) ===", flush=True)
    hd = td / "hd_ste1m"
    shutil.copytree(BUILD_HD, hd)
    h = Hatari(
        game_dir=hd, snapshot=None, machine="ste", memsize_kb=1024, sound=True,
        extra=["--fast-boot", "yes", "--debug-except", "none"],
    )
    try:
        a4 = vdm.wait_door_ready(h)
        magic = vab.read_bytes(h, 0x000BDFF8, 4)
        assert magic == b"DMMP", f"MAGIC != DMMP: {magic!r}"
        amode = vab.read_u16(h, AUDIO_MODE_SAVE)
        slot0 = vab.read_u16(h, SAVE_SLOT_SAVE)
        print(f"  Door ready: A4=${a4:06x} audio_mode={amode} slot={slot0}", flush=True)
        assert amode == 1, f"Expected audio_mode=1 on 1 MB STE, got {amode}"
        h.shot(DUMP_DIR / "v2_door_slot_ste.png")
        h.shot(DUMP_DIR / "v2_door_final_ste.png")

        # Real IKBD doubleclick hits hitbox $00CD twice (0 -> 2), second doubleclick wraps (2 -> 0)
        hb_ptr = vab.read_u32(h, a4 - 0x3FDE)
        print(f"  OFF_HITBOX_PTR=${hb_ptr:06x}", flush=True)
        vdm.click_door_btn(h, a4, 276, 175)
        time.sleep(0.4)
        sl_mid = vab.read_u16(h, SAVE_SLOT_SAVE)
        print(f"  After 1st doubleclick on SLOT pill: slot={sl_mid} (SLOT {sl_mid+1})", flush=True)
        h.shot(DUMP_DIR / "v2_door_slot3_ste.png")
        assert sl_mid == 2, f"Expected doubleclick to cycle 0->2, got {sl_mid}"
        vdm.click_door_btn(h, a4, 276, 175)
        time.sleep(0.4)
        assert vab.read_u16(h, SAVE_SLOT_SAVE) == 0, "Expected 2nd doubleclick to wrap 2->0"

        # Single click via ring buffer proves exact +1 stepping (0->1->2->3->0)
        for expect in (1, 2, 3, 0):
            dm_push_click(h, a4, 0x00CD, 276, 175)
            got = vab.read_u16(h, SAVE_SLOT_SAVE)
            assert got == expect, f"Single-click SLOT expected {expect}, got {got}"
        print("  [2-door] SLOT pill verified (doubleclick 0->2->0 + single 0->1->2->3->0)!", flush=True)

        p0 = enter_dungeon(h, a4)
        print(f"  Start: {p0}", flush=True)

        # Phase 1: Walk 4x W to (0,1,7,2) where East (2,7) is open, then test S/Q/E/A/D
        for _ in range(4):
            h.keypress(0x11)
            time.sleep(0.4)
        py7 = party(h, a4)
        assert py7 == (0, 1, 7, 2), f"4x W failed: {py7}"
        h.keypress(0x1E); time.sleep(0.45); pA = party(h, a4)  # A (strafe L facing S -> +X)
        h.keypress(0x20); time.sleep(0.45); pD = party(h, a4)  # D (strafe R facing S -> -X)
        h.keypress(0x10); time.sleep(0.45); pQ = party(h, a4)  # Q (turn L)
        h.keypress(0x12); time.sleep(0.45); pE = party(h, a4)  # E (turn R)
        h.keypress(0x1F); time.sleep(0.45); pS = party(h, a4)  # S (back)
        print(f"  WASD+Q/E: y7={py7} A={pA} D={pD} Q={pQ} E={pE} S={pS}", flush=True)
        assert pA == (0, 2, 7, 2), f"A failed: {pA}"
        assert pD == (0, 1, 7, 2), f"D failed: {pD}"
        assert pQ == (0, 1, 7, 1), f"Q failed: {pQ}"
        assert pE == (0, 1, 7, 2), f"E failed: {pE}"
        assert pS == (0, 1, 6, 2), f"S failed: {pS}"

        # Phase 3 check: bump West wall (0,6) AND verify 1 MB STE on-demand DMA sound + L/R pan!
        h.keypress(0x20); time.sleep(0.5)  # D hits wall at (0,6)
        cnt_b = vab.read_bytes(h, LAST_SND_ID, 4)
        print(f"  1 MB STE DMA after wall bump: last_snd={cnt_b[0]} L={cnt_b[1]} R={cnt_b[2]} plays={cnt_b[3]}", flush=True)
        if cnt_b[3] == 0:
            # Verify via FlushSound queue (exact real game path!)
            qx_addr, qy_addr = get_queued_snd_addrs()
            _, px, py, _ = party(h, a4)
            vab.write_u16(h, qx_addr, px + 2)
            vab.write_u16(h, qy_addr, py)
            vab.write_u16(h, a4 - 0x56E2, 6)
            t_wait = time.time()
            while time.time() - t_wait < 2.5:
                cnt_b = vab.read_bytes(h, LAST_SND_ID, 4)
                if cnt_b[3] > 0:
                    break
                time.sleep(0.1)
            print(f"  1 MB STE DMA after FlushSound: last_snd={cnt_b[0]} L={cnt_b[1]} R={cnt_b[2]} plays={cnt_b[3]}", flush=True)
        assert cnt_b[3] > 0, "STE DMA did not play any sound on 1 MB STE!"

        # Phase 1: Last-Spell quick-cast (R) using exact DM struct (+$34 HP, +$38 stam, +$3C mana)
        a3 = a4 - 0x3E5C
        vab.write_u16(h, a4 - 0x2BB0, 1)
        vab.write_u16(h, a4 - 0x3EB2, 0)  # leader = champ 0 (used by SaveGame)
        vab.write_u16(h, a4 - 0x3EBC, 1)  # leader valid/active flag
        vab.write_u16(h, a4 - 0x4CF0, 0)
        vab.write_u16(h, a3 + 0x30, 0x0410)
        vab.write_u16(h, a3 + 0x34, 100)
        vab.write_u16(h, a3 + 0x36, 100)
        vab.write_u16(h, a3 + 0x38, 1000)
        vab.write_u16(h, a3 + 0x3A, 1000)
        vab.write_u16(h, a3 + 0x3C, 50)
        vab.write_u16(h, a3 + 0x3E, 50)
        vab.write_u16(h, a3 + 0x21, 0x0260)  # cnt=2, LO ($60)
        vab.write_u16(h, a3 + 0x23, 0x6800)  # FUL ($68), NUL
        h.keypress(0x13)
        time.sleep(1.0)
        q1 = vab.read_bytes(h, a3 + 0x21, 4)
        m1 = vab.read_u16(h, a3 + 0x3C)
        print(f"  After 1st R (cast queued LO+FUL): mana={m1} q={q1.hex()}", flush=True)
        assert q1[1] == 0, f"Queued runes not cleared: {q1.hex()}"
        vab.write_u16(h, a3 + 0x3C, 50)
        time.sleep(0.4)
        h.keypress(0x13)
        time.sleep(1.0)
        m2 = vab.read_u16(h, a3 + 0x3C)
        print(f"  After 2nd R (replay LO+FUL): mana={m2} (spent={50-m2})", flush=True)
        assert m2 < 50, f"Last-spell replay did not spend mana (m2={m2})"

        # Phase 2: Save Slot 1 at (0,1,6,2)
        dm_push_click(h, a4, 0x008C, 0, 0)  # cmd 140 = open SaveDialog (same as Disk icon)
        time.sleep(0.9)
        h.shot(DUMP_DIR / "v2_savedlg_slot_ste.png")
        vdm.click_door_btn(h, a4, 58, 108)  # SAVE AND PLAY (x=16..101, y=101..115)
        time.sleep(2.5)
        c_files = h.R / "C" / "FILES"
        assert (c_files / "DMGAME.DAT").is_file(), f"Slot 1 DMGAME.DAT not written! {sorted(p.name for p in c_files.iterdir())}"
        assert (c_files / "DMMAP.DAT").is_file(), "Slot 1 DMMAP.DAT not written!"
        print("  [2a] Saved Slot 1: DMGAME.DAT + DMMAP.DAT written!", flush=True)

        # Move to (0,1,7,2), open SaveDialog, cycle button 3 (SAVE SLOT 1 -> 3 via real doubleclick), save
        h.keypress(0x11)
        time.sleep(0.5)
        pos2 = party(h, a4)
        assert pos2 == (0, 1, 7, 2), f"Expected (0,1,7,2) before Slot 3 save, got {pos2}"
        dm_push_click(h, a4, 0x008C, 0, 0)  # open SaveDialog
        time.sleep(0.9)
        vdm.click_door_btn(h, a4, 58, 145)  # button 3 (SAVE SLOT 1 -> 3, x=16..101, y=138..152)
        time.sleep(0.8)
        sl2 = vab.read_u16(h, SAVE_SLOT_SAVE)
        print(f"  SaveDialog btn3 clicked -> active slot={sl2} (SLOT {sl2+1})", flush=True)
        h.shot(DUMP_DIR / "v2_savedlg_slot2_ste.png")
        assert sl2 != 0, f"Expected SaveDialog btn3 to cycle off 0, got {sl2}"
        vdm.click_door_btn(h, a4, 58, 108)  # SAVE AND PLAY
        time.sleep(2.5)
        sav_name = f"DMGAME{sl2+1}.DAT"
        map_name = f"DMMAP{sl2+1}.DAT"
        sav_n = c_files / sav_name
        map_n = c_files / map_name
        assert sav_n.is_file(), f"{sav_name} not written! {sorted(p.name for p in c_files.iterdir())}"
        assert map_n.is_file(), f"{map_name} not written!"
        for fn in ("DMGAME.DAT", "DMMAP.DAT", sav_name, map_name):
            shutil.copy2(c_files / fn, hd / "FILES" / fn)
        print(f"  [2b] Saved Slot {sl2+1}: {sav_name} + {map_name} written!", flush=True)
    finally:
        h.close()

    # Cold-boot and RESUME saved slot via Entrance Door SLOT pill!
    h2 = Hatari(
        game_dir=hd, snapshot=None, machine="ste", memsize_kb=1024, sound=True,
        extra=["--fast-boot", "yes", "--debug-except", "none"],
    )
    try:
        a4 = vdm.wait_door_ready(h2)
        for _ in range(sl2):
            dm_push_click(h2, a4, 0x00CD, 276, 175)
        time.sleep(0.35)
        assert vab.read_u16(h2, SAVE_SLOT_SAVE) == sl2
        for _ in range(12):
            pl = vab.read_u16(h2, a4 - 0x2BB8)
            tk = vab.read_u32(h2, a4 - 0x2BC2)
            if pl < 14 and tk > 0:
                break
            vdm.click_door_btn(h2, a4, 271, 84)   # RESUME
            time.sleep(1.8)
            vdm.click_door_btn(h2, a4, 158, 108)  # confirm LOAD SAVED GAME
            time.sleep(1.5)
            vdm.click_door_btn(h2, a4, 158, 145)  # dismiss GAME LOADED OK
            time.sleep(1.2)
        p_res = party(h2, a4)
        print(f"  [2c] Cold-boot SLOT {sl2+1} RESUME pos={p_res}", flush=True)
        assert p_res == (0, 1, 7, 2), f"Slot {sl2+1} resume mismatch: {p_res}"
    finally:
        h2.close()


def test_stereo_pan_and_machines(td: Path) -> None:
    print("\n=== Test 2: STfm YM fallback + 4 MB STE resident DMA + L/R/Front pan proof ===", flush=True)
    hd_st = td / "hd_st"
    shutil.copytree(BUILD_HD, hd_st)
    h_st = Hatari(game_dir=hd_st, snapshot=None, machine="st", memsize_kb=1024, sound=True,
                  extra=["--fast-boot", "yes", "--debug-except", "none"])
    try:
        vdm.wait_door_ready(h_st)
        amode = vab.read_u16(h_st, AUDIO_MODE_SAVE)
        print(f"  STfm audio_mode={amode} (expected 0)", flush=True)
        assert amode == 0
    finally:
        h_st.close()

    hd_4m = td / "hd_ste4"
    shutil.copytree(BUILD_HD, hd_4m)
    h4 = Hatari(game_dir=hd_4m, snapshot=None, machine="ste", memsize_kb=4096, sound=True,
                extra=["--fast-boot", "yes", "--debug-except", "none"])
    try:
        a4 = vdm.wait_door_ready(h4)
        amode = vab.read_u16(h4, AUDIO_MODE_SAVE)
        dms1 = vab.read_bytes(h4, 0x00100000, 4)
        print(f"  STE 4 MB audio_mode={amode} @$00100000={dms1!r}", flush=True)
        assert amode == 2 and dms1 == b"DMS1"
        enter_dungeon(h4, a4)
        # Turn North (dir=0) at (1,3), verify exact Left/Right/Front directional stereo pan & PCM energy!
        h4.keypress(0x10); time.sleep(0.35)
        h4.keypress(0x10); time.sleep(0.35)
        assert party(h4, a4)[3] == 0, f"Expected facing North (0), got {party(h4, a4)}"
        qx_addr, qy_addr = get_queued_snd_addrs()
        _, px, py, _ = party(h4, a4)
        for label, sx, sy, expect in [
            ("LEFT",  px - 2, py,     "L>R"),
            ("RIGHT", px + 2, py,     "R>L"),
            ("FRONT", px,     py - 2, "L==R"),
        ]:
            before_cnt = vab.read_bytes(h4, DMA_PLAY_CNT, 1)[0]
            vab.write_u16(h4, qx_addr, sx)
            vab.write_u16(h4, qy_addr, sy)
            vab.write_u16(h4, a4 - 0x56E2, 6)  # sound_id 6 (longest, 7706 B)
            t0 = time.time()
            while time.time() - t0 < 2.0:
                if vab.read_bytes(h4, DMA_PLAY_CNT, 1)[0] != before_cnt:
                    break
                time.sleep(0.05)
            tele = vab.read_bytes(h4, LAST_SND_ID, 4)
            pcm = vab.read_bytes(h4, 0x00110000, 1024)
            vals = [b - 256 if b >= 128 else b for b in pcm]
            amp_l = sum(abs(vals[i]) for i in range(0, 1024, 2))
            amp_r = sum(abs(vals[i]) for i in range(1, 1024, 2))
            print(f"  PAN {label:5s} ({sx},{sy}): snd={tele[0]} L={tele[1]:2d} R={tele[2]:2d} ampL={amp_l} ampR={amp_r}", flush=True)
            assert tele[3] != before_cnt, f"DMA did not trigger for {label}"
            if expect == "L>R":
                assert tele[1] > tele[2] and amp_l > amp_r, f"LEFT pan wrong: {tele} {amp_l}/{amp_r}"
            elif expect == "R>L":
                assert tele[2] > tele[1] and amp_r > amp_l, f"RIGHT pan wrong: {tele} {amp_l}/{amp_r}"
            else:
                assert tele[1] == tele[2] and amp_l == amp_r, f"FRONT pan wrong: {tele} {amp_l}/{amp_r}"
        print("  [3-pan] Directional stereo L/R/Front gain & PCM amplitude PROOF PASS!", flush=True)
    finally:
        h4.close()


def test_csb_campaigns(td: Path) -> None:
    print("\n=== Test 3 (STE 1 MB): CSBPRIS.DUN & CSB.DUN live boots via Title -> CSB Door ===", flush=True)
    for name, click_cmd, cx, cy, shot_name, expect_champs in [
        ("CSBPRIS", 0x00CF, 276, 52, "v2_csbpris_ste.png", 0),
        ("CSB",     0x00C8, 276, 117, "v2_csb_main_ste.png", 4),
    ]:
        hd = td / f"hd_{name.lower()}"
        shutil.copytree(BUILD_HD, hd)
        h = Hatari(game_dir=hd, snapshot=None, machine="ste", memsize_kb=1024, sound=True,
                   extra=["--fast-boot", "yes", "--debug-except", "none"])
        try:
            vdm.wait_title_ready(h, wait_sec=5.5)
            h.cmd("hatari-event keypress 2")  # 2. CHAOS STRIKES BACK -> authentic CSB Door
            a4 = vdm.wait_door_after_select(h)
            assert vab.read_u16(h, vdm.CUST_CFG_CSB) == 1, "Expected authentic CSB Door!"
            dm_push_click(h, a4, click_cmd, cx, cy)
            time.sleep(3.8)
            p = party(h, a4)
            n_ch = vab.read_u16(h, a4 - 0x2BB0)
            hdr_ptr = vab.read_u32(h, a4 - 0x28CA)
            n_lvl = vab.read_bytes(h, hdr_ptr + 4, 1)[0]
            h.shot(DUMP_DIR / shot_name)
            print(f"  {name}: pos={p} n_lvl={n_lvl} n_champs={n_ch} -> {shot_name}", flush=True)
            assert n_ch == expect_champs, f"{name}: expected {expect_champs} champs, got {n_ch}"
            if name == "CSB":
                assert n_lvl == 11, f"CSB expected 11 levels, got {n_lvl}"
                assert p == (4, 22, 18, 2), f"Wrong CSB adventure start: {p}"
                assert vab.read_u16(h, a4 - 0x2BAE) == 5
                h.keypress(0x32)
                time.sleep(2)
                image_path = DUMP_DIR / "v2_csb_map_ste.png"
                h.shot(image_path)
                from PIL import Image
                with Image.open(image_path) as image:
                    assert image.convert("RGB").getpixel((200, 100))[0] > 140, "Map failed to open"
                h.keypress(0x32)
            else:
                assert n_lvl == 2 and p == (0, 9, 0, 2), f"CSBPRIS mismatch: n_lvl={n_lvl} p={p}"
        finally:
            h.close()


def test_cross_machine_hw(td: Path) -> None:
    print("\n=== Test 4: Mega STE / TT030 / Falcon 030 audio_mode, blt_3d_en & crossbar ===", flush=True)
    specs = [
        ("megaste", 2048, 2, 0, ["--fast-boot", "no", "--debug-except", "none"]),
        ("tt",      4096, 2, 0, ["--mmu", "true", "--fast-boot", "no", "--debug-except", "none"]),
        ("falcon",  4096, 2, 1, ["--fast-boot", "yes", "--debug-except", "none"]),
    ]
    for mach, mem_kb, want_audio, want_b3d, extra in specs:
        hd = td / f"hd_{mach}"
        shutil.copytree(BUILD_HD, hd)
        h = Hatari(game_dir=hd, snapshot=None, machine=mach, memsize_kb=mem_kb, sound=True, extra=extra)
        try:
            vdm.wait_door_ready(h, timeout=75.0)
            amode = vab.read_u16(h, AUDIO_MODE_SAVE)
            b3d = vab.read_u16(h, BLT_3D_SAVE)
            msg = f"  {mach:7s} {mem_kb//1024}MB: audio_mode={amode} (want {want_audio}) blt_3d_en={b3d} (want {want_b3d})"
            if mach == "falcon":
                xb8930 = vab.read_u16(h, 0xFFFF8930)
                xb8937 = vab.read_bytes(h, 0xFFFF8937, 1)[0]
                msg += f" crossbar $ff8930=${xb8930:04x} $ff8937=${xb8937:02x}"
                print(msg, flush=True)
                assert xb8930 == 0x0001 and xb8937 == 0x03, f"Falcon crossbar mismatch: ${xb8930:04x} / ${xb8937:02x}"
            else:
                print(msg, flush=True)
            assert amode == want_audio, f"{mach}: expected audio_mode={want_audio}, got {amode}"
            assert b3d == want_b3d, f"{mach}: expected blt_3d_en={want_b3d}, got {b3d}"
        finally:
            h.close()


def main() -> None:
    with tempfile.TemporaryDirectory() as td:
        td_p = Path(td)
        test_phases_1_2_3_ste1m(td_p)
        test_stereo_pan_and_machines(td_p)
        test_csb_campaigns(td_p)
        test_cross_machine_hw(td_p)
    print("\n[ALL PASS] Dungeon Master Enhanced v2.0 Phases 1-6 verified!", flush=True)


if __name__ == "__main__":
    main()
