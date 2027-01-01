"""Scratch-only Gamebench routes for CSB and editor file integrity."""
from __future__ import annotations

import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from PIL import Image, ImageStat

import build_hd
import check_csb_data
from media_checks import analyze_frame_sequence
import dm_dungeon_lib as dml
import verify_v2_features as v

OUT = Path(os.environ["GB_OUT"]).resolve()
GAME = Path(__file__).resolve().parents[1]


def machine(hd, fast=False, avi=None):
    return v.Hatari(game_dir=hd, avi_file=avi, snapshot=None, machine="ste", memsize_kb=1024, sound=True,
                    extra=["--debug-except", "none", "--fast-forward", "yes" if fast else "no"])


def capture(h, name):
    path = OUT / (name + ".png")
    # Hatari can publish the filename before the PNG is complete. Wait
    # for the same frame rather than taking a different screenshot.
    source = h.shot()
    for attempt in range(40):
        try:
            with Image.open(source) as im:
                frame = im.convert("RGB").crop((96, 58, 736, 458))
            shutil.copyfile(source, path)
            return frame
        except OSError:
            if attempt == 39:
                raise
            time.sleep(0.05)


def object_copy(hd, original):
    h = machine(hd, fast=True)
    try:
        drive = h.R / "C/FILES"
        custom = drive / "CUSTOM"
        time.sleep(8)
        h.cmd("hatari-event keypress 3")
        time.sleep(7)
        h.keypress(80)
        time.sleep(1)
        h.keypress(18)
        time.sleep(6)
        canvas = capture(h, "terrain")
        # A closed false wall in the first row used to overwrite the
        # width register, leaving blank tiles below and to the right.
        assert len(canvas.crop((160, 64, 480, 369)).getcolors(4096)) >= 8
        for key in (31, 20):  # Both save and test protect the original.
            h.keypress(key)
            time.sleep(1)
        capture(h, "protected")
        assert not (drive / "DMACTIVE.CFG").exists()
        assert not (custom / "CSB.B00").exists()
        h.keypress(33)
        time.sleep(1)
        for key in [14]*7 + [50, 21, 46, 31, 48, 28]:  # MYCSB
            h.keypress(key)
            time.sleep(.25)
        time.sleep(1)
        h.keypress(31)
        time.sleep(3)
        copy = custom / "MYCSB.DUN"
        assert copy.read_bytes() == original
        # Try to paint the door south of the real start. Then
        # turn the adjacent plain wall at (21,19) into floor.
        h.keypress(80)
        time.sleep(1)
        h.keypress(23)  # Inspect the door
        time.sleep(1)
        before = capture(h, "door-inspect")
        h.keypress(32)  # D cannot erase a CSB stack.
        time.sleep(1)
        h.keypress(23)
        time.sleep(1)
        after = capture(h, "door-check")
        assert before.crop((60, 80, 560, 300)) == after.crop((60, 80, 560, 300))
        for key in (28, 57, 75, 57):
            h.keypress(key)
            time.sleep(.8)
        capture(h, "edited")
        h.keypress(31)
        time.sleep(3)
        expected = bytearray(original)
        assert expected[24410 + 21*23 + 19] == 0
        expected[24410 + 21*23 + 19] = 0x20
        assert copy.read_bytes() == expected
        assert (custom / "MYCSB.B00").read_bytes() == original
        assert (custom / "CSB.DUN").read_bytes() == original
        from audit_csb_objects import audit

        def edit(*keys):
            h.keypress(23)
            time.sleep(.8)
            for key in keys:
                h.keypress(key)
                time.sleep(.4)
            time.sleep(3)

        edit(30, '5', 27)  # Page forward, then back to the first weapon.
        capture(h, "weapons-page-two")
        h.keypress(26)
        time.sleep(1)
        capture(h, "weapons")
        h.keypress(28)
        time.sleep(3)
        capture(h, "weapon")
        # Search by substring. Enter with no hits must leave the picker open.
        edit(25, 24, 19, 46, 45, 28)  # P, ORCX
        empty = capture(h, "no-results")
        h.keypress(14)
        time.sleep(1)
        match = capture(h, "search-torch")
        assert match.crop((0, 38, 310, 114)) != empty.crop((0, 38, 310, 114))
        h.keypress(28)
        time.sleep(1)
        capture(h, "torch")
        h.keypress(28)
        time.sleep(3)
        edit(19)  # Turn it one quarter.
        edit(30, '9')  # Add chest.
        edit(50)  # Mark weapon.
        edit(49, 48)  # Next object, put marked weapon inside.
        capture(h, "stowed")
        h.keypress(31)
        time.sleep(3)
        packed = copy.read_bytes()
        old, new = audit(original), audit(packed)
        rows = {(r['db'], r['index']): r for r in new['records']}
        for row in old['records']:
            assert rows[row['db'], row['index']] == row, row
        assert new['total'] == 2108, new['db_counts']
        assert rows[5, 97]['owner'] == ('chest', 14)
        assert rows[5, 97]['data'] == 'fffe0002'
        assert rows[9, 14]['data'].startswith('fffe5461')
        assert (custom / "MYCSB.B01").read_bytes() == expected
        assert new['scroll_text'] == old['scroll_text']
        # A scroll sorts before the chest. Its new text must not alias
        # any original scroll or sign. Cancel an open-state change.
        edit(30, '7')
        edit(20, 30, 48, 46, 28)  # T ABC
        edit(77, '0x01')
        capture(h, "cancel-scroll")
        h.keypress(31)
        time.sleep(3)
        scroll_copy = copy.read_bytes()
        scroll = dml.Dungeon.parse(scroll_copy)
        assert scroll.dbs[7][5] == bytes.fromhex('240e042a')
        assert scroll.dbs[2][:42] == dml.Dungeon.parse(original).dbs[2]
        assert dml.decode_dm_text(scroll.text_words, 333) == 'ABC'
        assert audit(scroll_copy)['scroll_text'][5] == 42
        edit(45, 21, 28)  # X Y removes only the scroll
        h.keypress(31)
        time.sleep(3)
        removed = audit(copy.read_bytes())
        assert removed['tile_heads'] == new['tile_heads']
        assert removed['owners']['unlinked'] == new['owners']['unlinked'] + 2
        assert [r for r in removed['records'] if r['index'] < new['db_counts'][r['db']]] == new['records']
        # Rewire an existing teleporter across floors, then change a
        # same-floor actuator. Preserve every bit outside the chosen fields.
        baseline = copy.read_bytes()

        def keys(*sequence):
            for key in sequence:
                h.keypress(key)
                time.sleep(.8)

        def save_image():
            h.keypress(31)
            time.sleep(3)
            return copy.read_bytes()

        keys(75, 23, 34)  # left to 20,19 / I / G
        capture(h, "target-source")
        keys(27, 77)
        capture(h, "target-next-floor")
        keys(28)
        capture(h, "teleporter-properties")
        keys(28)
        time.sleep(3)
        tele = dml.Dungeon.parse(baseline)
        assert tele.dbs[1][308] == bytes.fromhex("942ac2540400")
        tele.dbs[1][308] = bytes.fromhex("942ac2550500")
        assert save_image() == tele.serialize()
        keys(44)  # Undo, redo and undo again
        time.sleep(3)
        assert save_image() == baseline
        keys(44)  # Cross the earlier scroll deletion.
        time.sleep(3)
        assert save_image() == scroll_copy
        keys(21)
        time.sleep(3)
        assert save_image() == baseline
        keys(21)
        time.sleep(3)
        assert save_image() == tele.serialize()
        keys(44)
        time.sleep(3)
        keys(75, 23, 34, 75, 28)
        capture(h, "actuator-properties")
        keys(28)
        time.sleep(3)
        actuator = dml.Dungeon.parse(baseline)
        assert actuator.dbs[3][12] == bytes.fromhex("fffe3f84f0c84f30")
        actuator.dbs[3][12] = bytes.fromhex("fffe3f84f0c84ef0")
        keys(21)  # A new edit invalidates the teleporter redo.
        assert save_image() == actuator.serialize()
        keys(44)
        time.sleep(3)
        assert save_image() == baseline
        print("Teleporter, actuator and undo/redo byte comparisons passed")
        h.keypress(20)
        a4 = v.vdm.wait_door_after_select(h, timeout=80)
        cfg = (drive / "DMACTIVE.CFG").read_bytes()
        assert cfg[154:156] == b"CS" and b"MYCSB.DUN" in cfg
        capture(h, "copy-door")
        v.dm_push_click(h, a4, 200, 276, 117)
        time.sleep(4)
        state = struct.unpack(">6H", v.vab.read_bytes(h, a4 - 0x2BB8, 12))
        assert state[:5] == (4, 2, 18, 22, 4), state
        print("CSB copy preserved 2106 records, edited items, chest and scroll and started", state)
    finally:
        h.close()


def editor(hd):
    files = hd / "FILES"
    original = (files / "CUSTOM/CSB.DUN").read_bytes()
    crypt = (files / "CUSTOM/CRYPT.DUN").read_bytes()
    assert sum(map(len, dml.Dungeon.parse(original).dbs)) == 2106
    object_copy(hd, original)
    h = machine(hd, fast=True)
    try:
        # Unknown large layouts still fail closed. Change the seed only
        # on this private GEMDOS drive, before opening the picker.
        original = bytes([original[0] ^ 1]) + original[1:]
        (h.R / "C/FILES/CUSTOM/CSB.DUN").write_bytes(original)
        time.sleep(8)
        h.cmd("hatari-event keypress 3")
        time.sleep(7)
        h.keypress(80)
        time.sleep(1)
        selected = capture(h, "selected")
        h.keypress(18)  # E
        time.sleep(3)
        blocked = capture(h, "blocked")
        assert selected.crop((0, 0, 640, 360)) == blocked.crop((0, 0, 640, 360))
        assert selected.crop((0, 370, 640, 400)) != blocked.crop((0, 370, 640, 400))
        for key in (31, 20):  # S and T must not publish a partial file
            h.keypress(key)
            time.sleep(1)
        drive = h.R / "C/FILES"
        assert (drive / "CUSTOM/CSB.DUN").read_bytes() == original
        assert not (drive / "DMACTIVE.CFG").exists()
        # The rejected load leaves us in Campaigns, where S now opens
        # the slot list. Cancel it before navigating the dungeon list.
        slots = capture(h, "blocked-slots")
        assert slots.crop((128, 44, 512, 180)) != blocked.crop((128, 44, 512, 180))
        h.keypress("0x01")
        time.sleep(1)
        assert not (drive / "CUSTOM/CSB.NAM").exists()
        h.keypress(72)  # back to CRYPT
        time.sleep(1)
        h.keypress(18)
        time.sleep(4)
        h.keypress(31)
        time.sleep(5)
        saved = capture(h, "saved")
        # CRYPT (2,4) is the loose dagger, just below the club and waterskin.
        dagger = saved.crop((64, 152, 96, 184))
        assert len(dagger.getcolors()) >= 5, "missing canvas dagger"
        assert saved.getpixel((85, 141)) == (238, 204, 0), "missing stack tab"
        for key in ("0", 28, "4"):
            h.keypress(key)
            time.sleep(.9)
        cards = capture(h, "crypt-monsters")
        # Hatari doubles ST-low pixels. Check both full-light greens
        # inside the Screamer portrait, excluding the surrounding frame.
        cap = cards.crop((32, 44, 96, 76))
        inks = {rgb: n for n, rgb in cap.getcolors()}
        for green in ((0, 136, 0), (0, 204, 0)):
            assert inks.get(green, 0) > 100, ("Screamer foliage", inks)
        for key in (32, 19, 30):  # DRA finds preset 0 across pages.
            h.keypress(key)
            time.sleep(.65)
        capture(h, "crypt-dragon")
        for key in ("0x01", 28, "5"):
            h.keypress(key)
            time.sleep(.9)
        weapons = capture(h, "crypt-weapons")
        blade = weapons.crop((352, 44, 416, 108))
        steel = {rgb: n for n, rgb in blade.getcolors()}
        assert steel.get((170, 170, 170), 0) >= 64 and steel.get((238, 238, 238), 0) >= 32
        h.keypress("0x01")
        time.sleep(1)
        restored = capture(h, "crypt-restored")
        assert restored.crop((64, 152, 96, 184)) == dagger
        # Match the inspector thumbnails to the club and waterskin stack.
        samples = {saved.crop((512, y, 544, y+20)).tobytes() for y in range(32, 292, 26)}
        assert len(samples) == 10, "tool artwork is missing or duplicated"
        h.keypress(80)
        time.sleep(1)
        stack = capture(h, "crypt-stack")
        h.keypress(23)
        time.sleep(1)
        contents = capture(h, "crypt-contents")
        for y in (144, 176):
            assert len(contents.crop((64, y, 96, y+32)).getcolors()) >= 4
        assert stack.crop((0, 376, 640, 400)) != restored.crop((0, 376, 640, 400))
        h.keypress("0x01")
        time.sleep(1)
        h.keypress(72)
        time.sleep(1)
        h.rel(240, 110)
        time.sleep(1)
        capture(h, "hover")
        h.rel(0, -140)
        time.sleep(1)
        capture(h, "tool-hover")
        assert (drive / "CUSTOM/CRYPT.B00").read_bytes() == crypt
        new = dml.Dungeon.parse((drive / "CUSTOM/CRYPT.DUN").read_bytes())
        old = dml.Dungeon.parse(crypt)
        assert new.level_tiles == old.level_tiles
        assert list(map(len, new.dbs)) == list(map(len, old.dbs))
        # Resize, cancel a crop and cancel an exit. Save from the exit
        # prompt, then check dimensions on disk and both backup generations.
        for key, screen in (("44", "sizes"), ("3", "large"), ("44", None),
                            ("1", "crop"), ("0x01", "keep"), ("0x01", "exit"),
                            ("0x01", "cancel"), ("0x01", None), ("31", None)):
            h.cmd("hatari-event keypress " + key)
            time.sleep(1)
            if screen:
                capture(h, screen)
        time.sleep(3)
        capture(h, "returned")
        resized = dml.Dungeon.parse((drive / "CUSTOM/CRYPT.DUN").read_bytes())
        assert (resized.descs[0].width, resized.descs[0].height) == (32, 32)
        assert (drive / "CUSTOM/CRYPT.B00").read_bytes() == crypt
        assert (drive / "CUSTOM/CRYPT.B01").exists()
        print("Rejected unknown oversized dungeon, preserved its bytes and round-tripped CRYPT with backup")
    finally:
        h.close()


def symbols(hd):
    listing = hd.parent / "map.lst"
    binary = hd.parent / "map.bin"
    subprocess.run(["vasmm68k_mot", "-quiet", "-Fbin", "-m68000", "-Ipatches",
                    "-L", listing, "-o", binary, "patches/dmmap.s"], cwd=GAME, check=True)
    assert binary.read_bytes() == (hd / "FILES/DMMAP.BIN").read_bytes()
    return {name: int(addr, 16) for addr, name in re.findall(
        r"^([0-9A-Fa-f]{8}) (\w+)$", listing.read_text(), re.M)}


def check_darkness(avi):
    # A frame average misses a delayed Timer B interrupt. Measure the top
    # raster separately, including partial-width leaks on the left.
    folder = avi.parent / "frames"
    folder.mkdir()
    subprocess.run(["ffmpeg", "-loglevel", "error", "-i", avi, "-threads", "1",
                    "-vf", "crop=640:400:96:58", folder / "%04d.png"], check=True)
    paths = sorted(folder.glob("*.png"))
    assert len(paths) >= 60, len(paths)
    stats = analyze_frame_sequence(paths, playfield_box=(0, 66, 448, 272),
                                   hud_box=(0, 18, 86, 36))
    levels = []
    for path in paths:
        with Image.open(path) as frame:
            gray = frame.convert("L")
            levels.append([ImageStat.Stat(gray.crop(box)).mean[0] for box in
                           ((0, 66, 448, 68), (0, 66, 64, 68), (0, 80, 448, 332))])
    stats["peak_luma_top_left_body"] = list(map(max, zip(*levels)))
    (OUT / "motion.json").write_text(json.dumps(stats, indent=2))
    assert stats["ok"], stats["failures"]
    assert max(map(max, levels)) < 45, stats["peak_luma_top_left_body"]


def gameplay(hd, legacy):
    sym = symbols(hd)
    avi = hd.parent / "combat.avi"
    h = machine(hd, fast=True, avi=None if legacy else avi)
    try:
        if legacy:
            # Bypass the new-adventure signature in this scratch fixture.
            # Use the unchanged original teleporter and subsequent level.
            path = h.R / "C/FILES/CUSTOM/CSB.DUN"
            data = path.read_bytes()
            assert data[:2] == b"\0\r"
            path.write_bytes(b"\0\x0e" + data[2:])
        time.sleep(7)
        h.cmd("hatari-event keypress 2")
        a4 = v.vdm.wait_door_after_select(h, timeout=110)
        h.cmd("hatari-option --fast-forward no")
        log_start = len(h._logtext())
        v.dm_push_click(h, a4, 200, 276, 117)

        def state():
            return struct.unpack(">6H", v.vab.read_bytes(h, a4 - 0x2BB8, 12))

        def wait_for(fn, expected):
            deadline = time.monotonic() + 20
            while time.monotonic() < deadline:
                actual = fn()
                if actual == expected:
                    return
            raise AssertionError((actual, expected))

        def check_map(level, name):
            wait_for(lambda: v.vab.read_u16(h, sym["map_state"]), 1)
            wait_for(lambda: v.vab.read_u16(h, sym["view_level"]), level)
            text = v.vab.read_cstr(h, sym["hdr_buf"], 49)
            assert f"L{level:02}" in text and "LIVE" in text, text
            im = capture(h, name)
            assert im.getpixel((200, 40))[0] > 140, "Missing parchment"
            return text

        wait_for(lambda: state()[:5], (0, 2, 22, 0, 4) if legacy else (4, 2, 18, 22, 4))
        time.sleep(2)
        capture(h, "entrance")
        if legacy:
            h.keypress(17)
            wait_for(lambda: state()[:4], (9, 2, 25, 25))
            h.keypress(50)
            check_map(9, "map9")
            camera = v.vab.read_bytes(h, sym["cam_px"], 4)
            v.vab.click_at(h, a4, 71, 6)
            assert "PARTY L09" in check_map(0, "other-floor")
            v.vab.click_at(h, a4, 28, 6)
            wait_for(lambda: v.vab.read_u16(h, sym["overview_on"]), 65535)
            h.keypress(24)
            wait_for(lambda: v.vab.read_u16(h, sym["overview_on"]), 0)
            v.vab.click_at(h, a4, 106, 6)
            check_map(9, "return")
            assert v.vab.read_bytes(h, sym["cam_px"], 4) == camera
            assert "NEXT VISITED FLOOR" in v.vab.read_cstr(h, sym["ftr_buf"], 53)
            h.keypress(26)
            wait_for(lambda: v.vab.read_u16(h, sym["view_level"]), 0)
            v.vab.click_at(h, a4, 260, 6)
            check_map(9, "party-tab")
            assert "RETURN TO THE PARTY" in v.vab.read_cstr(h, sym["ftr_buf"], 53)
            # Insert a known visited square with a key pin on the scratch
            # map, then find it after switching floors. Game terrain stays intact.
            h.debug("w $c44e7 $02", wait=0.3)  # L9 (25,25)
            h.debug("w $c7d9c $20", wait=0.3)
            v.vab.click_at(h, a4, 225, 6)
            wait_for(lambda: v.vab.read_u16(h, sym["pin_index"]), 25*32+25)
            assert "[KEY]" in v.vab.read_cstr(h, sym["ftr_buf"], 53)
            capture(h, "jump")
            # Two real floor squares away from the party share one byte.
            # Jump to the odd column before marking the even neighbour.
            h.debug("w $c7d9c $00", wait=0.3)  # remove the initial key
            h.debug("w $c44e6 $30", wait=0.3)  # L9 (20,25) and (21,25)
            h.debug("w $c7d9a $20", wait=0.3)
            h.keypress(49)
            wait_for(lambda: v.vab.read_u16(h, sym["pin_index"]), 25*32+21)
            h.debug("w $c7d9a $25", wait=0.3)

            # Map overview must only expose visited squares. Hide a third
            # pin next to the visible pair, then zoom onto the key.
            h.debug("w $c7d9b $08", wait=0.3)
            h.keypress(24)
            wait_for(lambda: v.vab.read_u16(h, sym["overview_on"]), 65535)
            wait_for(lambda: v.vab.read_u16(h, sym["map_dirty"]), 0)
            left = v.vab.read_u16(h, sym["ov_left"])
            top = v.vab.read_u16(h, sym["ov_top"])
            x, y = 17 + 4*(21 + left), 37 + 4*(25 + top)
            overview = capture(h, "overview")
            assert overview.getpixel((2*x, 2*y)) == (238, 204, 0)
            assert overview.getpixel((2*x+8, 2*y)) == overview.getpixel((2*x+16, 2*y))
            v.vab.click_at(h, a4, x+4, y)
            assert v.vab.read_u16(h, sym["overview_on"])
            v.vab.click_at(h, a4, x, y)
            wait_for(lambda: v.vab.read_u16(h, sym["overview_on"]), 0)
            assert "[KEY]" in v.vab.read_cstr(h, sym["ftr_buf"], 53)
            assert v.vab.read_bytes(h, 0xC7D9A, 2) == bytes([0x25, 8])
            # Exercise the journal with a hidden Boss, two visible pins
            # on this floor and a Water pin on the visited entrance floor.
            old_bits = v.vab.read_bytes(h, 0xC4058, 1)[0]
            h.debug(f"w $c4058 ${old_bits | 1:02x}", wait=.3)
            h.debug("w $c6b60 $06", wait=.3)
            h.keypress(24)
            wait_for(lambda: v.vab.read_u16(h, sym["overview_on"]), 65535)
            v.vab.click_at(h, a4, 80, 174)
            wait_for(lambda: v.vab.read_u16(h, sym["jr_on"]), 0xFF00)
            def journal(n):
                # First eight rows hold (level << 10) | (y << 5) | x.
                time.sleep(.7)
                assert v.vab.read_u16(h, 0xB9D12) == n
            journal(3)
            capture(h, "journal")
            h.keypress(48)  # B cannot find an unexplored Boss.
            journal(0)
            h.keypress(14)
            journal(3)
            v.vab.click_at(h, a4, 104, 31)
            wait_for(lambda: v.vab.read_u16(h, sym["view_level"]), 0)
            wait_for(lambda: v.vab.read_u16(h, sym["pin_index"]), 22*32)
            h.keypress(36)
            journal(3)
            h.keypress(37)
            journal(1)
            capture(h, "journal-key")
            # Name the filtered Key, find it by a word in the note, cancel
            # a change, then verify that removing the pin frees the text.
            def type_keys(*codes):
                for code in codes:
                    h.keypress(code)
                    time.sleep(.5)
            type_keys(15, 19, 24, 31, 15, 19, 22, 49, 18)  # ROS / RUNE
            capture(h, "edit-note")
            type_keys(28, 19, 22, 49, 18)
            journal(1)
            capture(h, "named-pin")
            note = 0xC8FC0
            record = v.vab.read_bytes(h, note, 64)
            assert record[2:6] == b"ROS\0" and record[18:23] == b"RUNE\0"
            type_keys(15, 83, "0x01")
            assert v.vab.read_bytes(h, note, 64) == record
            h.keypress(28)
            wait_for(lambda: v.vab.read_u16(h, sym["pin_index"]), 25*32+21)
            assert v.vab.read_u16(h, sym["view_level"]) == 9
            assert v.vab.read_bytes(h, 0xC7D9A, 2) == bytes([0x25, 8])
            assert v.vab.read_bytes(h, 0xC6B60, 1) == bytes([6])
            h.debug("w $c6b60 $00", wait=.3)
            h.debug(f"w $c4058 ${old_bits:02x}", wait=.3)
            h.debug("w $c7d9b $00", wait=0.3)

            def menu_target():
                return int.from_bytes(v.vab.read_bytes(h, sym["pin_menu_pair"], 4), "big")

            # Escape, direct selection and clear keep the paired neighbour.
            h.keypress(25)
            wait_for(menu_target, 0xC7D9A)
            assert "0 CLEAR" in v.vab.read_cstr(h, sym["ftr_buf"], 53)
            menu = capture(h, "pin-menu")
            icons = {menu.crop((x, y, x+24, y+24)).tobytes()
                     for x in (132, 324) for y in (128, 168, 208, 248)}
            assert len(icons) == 8, "missing or duplicate annotation symbols"
            # Move over Water while Key remains selected. Crossing cells
            # must restore the border without writing either packed pin.
            mx, my = a4 - 0x5730, a4 - 0x5732
            old_x, old_y = v.vab.read_u16(h, mx), v.vab.read_u16(h, my)
            v.vab.write_u16(h, mx, 212)
            v.vab.write_u16(h, my, 110)
            wait_for(lambda: v.vab.read_u16(h, sym["pin_hover"]), 6)
            hovered = capture(h, "pin-hover")
            assert "CHANGE [KEY] TO [WATER]" in v.vab.read_cstr(h, sym["ftr_buf"], 53)
            assert v.vab.read_bytes(h, 0xC7D9A, 1) == b"\x25"
            assert hovered.getpixel((332, 200)) == (238, 204, 0)
            v.vab.write_u16(h, mx, old_x)
            v.vab.write_u16(h, my, old_y)
            wait_for(lambda: v.vab.read_u16(h, sym["pin_hover"]), 0)
            unhovered = capture(h, "pin-restored")
            assert "0 CLEAR" in v.vab.read_cstr(h, sym["ftr_buf"], 53)
            assert unhovered.crop((128, 80, 512, 320)) == menu.crop((128, 80, 512, 320))
            h.keypress("0x01")
            wait_for(menu_target, 0)
            assert v.vab.read_bytes(h, 0xC7D9A, 1) == b"\x25"
            for key, pair in (("8", 0x85), ("0", 0x05)):
                h.keypress(25)
                wait_for(menu_target, 0xC7D9A)
                h.keypress(key)
                wait_for(menu_target, 0)
                assert v.vab.read_bytes(h, 0xC7D9A, 1) == bytes([pair])
            assert v.vab.read_u16(h, note) == 0
            h.click("1", hold=.45)
            wait_for(menu_target, 0xC7D9A)
            v.vab.click_at(h, a4, 203, 70)  # Key
            wait_for(menu_target, 0)
            assert v.vab.read_bytes(h, 0xC7D9A, 1) == b"\x25"
            h.keypress(49)
            wait_for(lambda: v.vab.read_u16(h, sym["pin_index"]), 25*32+20)
            h.keypress(49)
            wait_for(lambda: v.vab.read_u16(h, sym["pin_index"]), 25*32+21)

            def advance_pin(previous, expected):
                # A host mouse edge can be missed around debugger stops.
                # Retry only if the entire packed pair stayed unchanged.
                for _ in range(3):
                    h.click("3", hold=.4)
                    time.sleep(.45)
                    actual = v.vab.read_bytes(h, 0xC7D9A, 1)[0]
                    if actual == expected:
                        return
                    if actual != previous:
                        break
                capture(h, "unexpected-pin")
                raise AssertionError((previous, expected, actual))

            for value, label in enumerate(("STASH", "DANGER", "PUZZLE", "WATER", "EXIT", "BOSS"), 3):
                advance_pin(((value-1) << 4) | 5, (value << 4) | 5)
                assert f"[{label}]" in v.vab.read_cstr(h, sym["ftr_buf"], 53)
            h.keypress(49)
            wait_for(lambda: v.vab.read_u16(h, sym["pin_index"]), 25*32+20)
            for previous, value in ((5, 6), (6, 7), (7, 8), (8, 0)):
                advance_pin(0x80 | previous, 0x80 | value)
                if value == 6:
                    assert "[WATER]" in v.vab.read_cstr(h, sym["ftr_buf"], 53)
                    capture(h, "water-pin")
            h.keypress(49)
            wait_for(lambda: v.vab.read_u16(h, sym["pin_index"]), 25*32+21)
        else:
            # Snapshot all slots in one tick. Separate debugger reads cost
            # several seconds in live combat with the two adjacent worms.
            snap = h.R / "party.bin"
            h.debug(f"savebin {snap} 0 $100000", wait=0.4)
            ram = snap.read_bytes()
            assert ram[a4-0x2BAE:a4-0x2BAC] == b"\0\5"
            assert ram[0xB696:0xB69C] == bytes.fromhex("117c001d0021")
            assert ram[0xB594:0xB59A] == bytes.fromhex("117c008d0021")
            assert ram[0x3092:0x3096] == b"CSD\0"
            assert ram[0x2F50:0x2F54] == (0x23000).to_bytes(4, "big")
            pcm = (hd / "FILES/DMSFX.BIN").read_bytes()
            assert ram[0xA4000:0xA4000+len(pcm)] == pcm
            # Opening group timers, including both generator reactivations
            # at tick 80, are absent from a plain DM new game.
            timeline, = struct.unpack_from(">I", ram, a4 - 0x30BC)
            assert ram[timeline+230:timeline+250] == bytes.fromhex(
                "04000050410015120003 04000050410017120003")
            assert ram[a4-0x3E5C+29] == 2
            for i in range(4):
                slot = a4 - 0x3E5C + 800*i + 0xD4
                assert ram[slot:slot+60] == b"\xff"*60
            # The one-shot installation tail must be gone before exploration.
            assert sym["resident_end"] <= 0xC4000 < sym["dmmap_end"] <= 0xC6A00
            assert not any(ram[0xC4000:0xC6A00])
            h.keypress(50)
            assert "DARK!" in check_map(4, "map4")
            # A blind right-click must never mark an unexplored square.
            v.vab.click_at(h, a4, 150, 100)
            assert v.vab.read_bytes(h, sym["pin_menu_pair"], 4) == bytes(4)
            pins = 0xC6A00 + 4*512
            v.vab.click_at(h, a4, 150, 100, btn="3")
            pin_dump = h.R / "pins.bin"
            h.debug(f"savebin {pin_dump} ${pins:x} $200", wait=0.4)
            assert pin_dump.read_bytes() == bytes(512)
        if legacy:
            v.vab.click_at(h, a4, 300, 6)
        else:
            h.keypress(50)
        wait_for(lambda: v.vab.read_u16(h, sym["map_state"]), 0)
        capture(h, "closed")
        if not legacy:
            h.start_recording()
            time.sleep(0.6)
        # The VBL clears map_state before the input queue is ready.
        for attempt in range(3):
            h.keypress(16)
            time.sleep(0.5)
            if state()[1] == 1:
                break
        else:
            capture(h, "no-turn")
            raise AssertionError("No left turn after closing the automap")
        capture(h, "turned")
        if legacy:
            # The remaining Boss sits on the explored odd column. Exercise
            # the actual save UI and a second, cold emulator process.
            type_keys(50, 36, 15, 19, 24, 31, 15, 19, 22, 49, 18, 28)
            type_keys(19, 24, 31)
            journal(1)
            record = v.vab.read_bytes(h, note, 64)
            assert record[2:6] == b"ROS\0" and record[18:23] == b"RUNE\0"
            type_keys("0x01", 50)
            wait_for(lambda: v.vab.read_u16(h, sym["map_state"]), 0)
            v.dm_push_click(h, a4, 140, 0, 0)
            time.sleep(2)
            v.vdm.click_door_btn(h, a4, 58, 108)
            time.sleep(3)
            for filename in ("CSB.MAP", "CSB.SAV"):
                rel = Path("FILES/CUSTOM") / filename
                shutil.copyfile(h.R / "C" / rel, hd / rel)
            sidecar = (hd / "FILES/CUSTOM/CSB.MAP").read_bytes()
            assert len(sidecar) == 17936 + 19*64 and sidecar[-64:] == record
            assert "Bus Error" not in h._logtext()[log_start:]
            h.close()
            h = machine(hd, fast=True)
            time.sleep(7)
            h.cmd("hatari-event keypress 2")
            a4 = v.vdm.wait_door_after_select(h, timeout=90)
            log_start = len(h._logtext())
            v.dm_push_click(h, a4, 201, 276, 83)
            time.sleep(2)
            v.vdm.click_door_btn(h, a4, 158, 108)
            time.sleep(3)
            v.vdm.click_door_btn(h, a4, 158, 145)
            time.sleep(2)
            assert v.vab.read_bytes(h, note, 64) == record
            type_keys(50, 36, 19, 22, 49, 18)
            journal(1)
            capture(h, "resumed-note")
        if not legacy:
            time.sleep(1.5)
            h.stop_recording()
            check_darkness(avi)
        assert "Bus Error" not in h._logtext()[log_start:]
    finally:
        shutil.copyfile(h.logpath, OUT / "hatari.log")
        h.close()


# Turn and walk from the Junction to each first landing.
# Key sequences are scancodes Q/E/W. Destinations are level, facing, Y, X.
PATHS = {
    "ros": ("wweww", (8, 1, 10, 23)),
    "neta": ("ewwewwqww", (8, 3, 10, 17)),
    "ku": ("eewwew", (8, 3, 14, 20)),
    "dain": ("qwwewww", (8, 2, 15, 23)),
}


def await_victory(h, a4):
    # The Grey Lord speech can still be drawing at throw-4.
    # Wait for the result and four distinct portraits on grey.
    deadline = time.monotonic() + 15
    while True:
        time.sleep(0.4)
        final = capture(h, "champions")
        portraits = [final.crop((48, y, 130, y+72)) for y in range(18, 400, 96)]
        if (v.vab.read_u16(h, a4-0x2BAA) == 1
                and final.crop((410, 0, 630, 400)).getcolors(1)
                and all(len(tile.getcolors(65536)) >= 6 for tile in portraits)
                and len({tile.tobytes() for tile in portraits}) == 4):
            break
        assert time.monotonic() < deadline, "missing victory or champion portraits"
    assert v.vab.read_u16(h, a4-0x5608) == 0


def site(hd, mode):
    """Relocate only a scratch build. Keep the level data and triggers intact."""
    pit = mode in ("pit", "pit-resume")
    # Each alcove is on a different face of the same wall.
    coords = {"pit": (0, 3, 24, 3), "junction": (7, 0, 15, 16),
              "south": (1, 0, 17, 24), "west": (1, 1, 16, 23),
              "north": (1, 2, 15, 24), "east": (1, 3, 16, 25)}["junction" if mode in PATHS else "pit" if pit else mode]
    if coords[0] == 1:
        # Isolate pickup from the route that closes the pit under the party.
        # Re-read the pristine template for each side. Leave the wall intact.
        import csb_convert
        dungeon = dml.Dungeon.parse(csb_convert.build_csb_main_bytes())
        index = coords[3] * dungeon.descs[1].height + coords[2]
        assert dungeon.level_tiles[1][index] >> 5 == dml.TILE_PIT
        dungeon.level_tiles[1][index] &= ~8
        (hd / "FILES/CUSTOM/CSB.DUN").write_bytes(dungeon.serialize())
    source = (GAME / "patches/dmmap.s").read_text()
    for field, old, new in zip(("LVL", "DIR", "Y", "X"), (4, 2, 18, 22), coords):
        operand = f"#{old},OFF_PARTY_{field}(a4)"
        assert source.count(operand) == 1
        source = source.replace(operand, f"#{new},OFF_PARTY_{field}(a4)")
    # Never apply the L04 worm timers to the relocated party.
    assert source.count("st      csb_pending") == 1
    fixture = hd.parent / "site.s"
    fixture.write_text(source.replace("st      csb_pending", "clr.b   csb_pending"))
    subprocess.run(["vasmm68k_mot", "-quiet", "-Fbin", "-m68000", "-Ipatches",
                    "-o", hd / "FILES/DMMAP.BIN", fixture], cwd=GAME, check=True)
    if pit:
        party = hd / "FILES/CSBPARTY.IMP"
        data = bytearray(party.read_bytes())
        data[7], data[9] = 1, 4
        for i in range(4):  # One DB10 Corbum per champion
            data.extend(bytes([i, 0, 10, 0, 0, 175]) + bytes(6))
        party.write_bytes(data)

    h = machine(hd, fast=True)
    try:
        time.sleep(7)
        h.cmd("hatari-event keypress 2")
        a4 = v.vdm.wait_door_after_select(h, timeout=90)
        v.dm_push_click(h, a4, 200, 276, 117)
        time.sleep(4)
        assert v.vab.read_u16(h, a4-0x2BB8) == coords[0]
        # Illuminate the fixture for visual review.
        for offset, value in [(0x31DC, 200), (0x2BAE, 0), (0x2BFE, 1), (0x2BDA, 1)]:
            v.vab.write_u16(h, a4-offset, value)
        time.sleep(0.6)
        capture(h, mode)
        if mode in PATHS:
            keys, target = PATHS[mode]
            steps = []
            for key in keys:
                h.keypress({"q": 16, "e": 18, "w": 17}[key])
                time.sleep(0.65)
                position = struct.unpack(">4H", v.vab.read_bytes(h, a4-0x2BB8, 8))
                steps.append(position)
            (OUT / f"{mode}.json").write_text(json.dumps(steps))
            capture(h, mode + "-landing")
            assert steps[-1] == target, (mode, steps)
            print(mode, steps)
        elif pit:
            for i in range(4):
                if i == 3 and mode == "pit-resume":
                    # Retain only the normal save pair. The next launch
                    # uses an ordinary pack without the relocation hook
                    # or the four test items in the party import.
                    h.cmd("hatari-option --fast-forward no")
                    v.dm_push_click(h, a4, 140, 0, 0)
                    time.sleep(1)
                    capture(h, "save")
                    tick = v.vab.read_u32(h, a4 - 0x2BC2)
                    v.vdm.click_door_btn(h, a4, 58, 108)
                    time.sleep(3)
                    normal = hd.parent / "normal"
                    build_hd.build(normal, hd.parent / "normal-art")
                    for filename in ("CSB.SAV", "CSB.MAP"):
                        path = Path("FILES/CUSTOM") / filename
                        shutil.copyfile(h.R / "C" / path, normal / path)
                        shutil.copyfile(normal / path, OUT / filename)
                    assert struct.unpack_from(">I", (OUT / "CSB.MAP").read_bytes(), 8)[0] == tick
                    shutil.copyfile(h.logpath, OUT / "before-save.log")
                    h.close()
                    h = machine(normal, fast=True)
                    time.sleep(7)
                    h.cmd("hatari-event keypress 2")
                    a4 = v.vdm.wait_door_after_select(h, timeout=90)
                    v.dm_push_click(h, a4, 201, 276, 83)
                    time.sleep(2)
                    v.vdm.click_door_btn(h, a4, 158, 108)
                    time.sleep(3)
                    assert v.vab.read_u32(h, a4 - 0x2BC2) == tick
                    v.vdm.click_door_btn(h, a4, 158, 145)
                    time.sleep(2)
                    capture(h, "before-final")
                    assert struct.unpack(">4H", v.vab.read_bytes(h, a4 - 0x2BB8, 8)) == coords
                    assert v.vab.read_u16(h, a4 - 0x2BAA) == 0
                v.vab.click_at(h, a4, 14+69*i, 17)
                v.vab.click_at(h, a4, 85, 78, post=0.6)
                capture(h, f"throw-{i+1}")
                if i < 3:
                    assert v.vab.read_u16(h, a4-0x2BAA) == 0
            await_victory(h, a4)
        elif mode == "junction":
            for facing in (1, 2, 3, 0):
                h.keypress(18)
                time.sleep(0.8)
                capture(h, f"face-{facing}")
                snap = h.R / "junction.bin"
                h.debug(f"savebin {snap} 0 $100000", wait=0.3)
                ram = snap.read_bytes()
                assert struct.unpack_from(">4H", ram, a4-0x2BB8) == (7, facing, 15, 16)
                tiles, maps = [struct.unpack_from(">I", ram, a4-n)[0] for n in (0x28C2, 0x28C6)]
                start = tiles + struct.unpack_from(">H", ram, maps+7*16)[0]
                exits = [(16, 14), (17, 15), (16, 16), (15, 15)]
                for direction, (x, y) in enumerate(exits):
                    assert ram[start+x*30+y] == (0xC4 if direction == facing else 0xC0)
        else:
            v.vab.click_at(h, a4, 110, 115)
            capture(h, mode + "-taken")
            snap = h.R / "hand.bin"
            h.debug(f"savebin {snap} 0 $100000", wait=0.4)
            ram = snap.read_bytes()
            oid, = struct.unpack_from(">H", ram, a4-0x3EBA)
            db10, = struct.unpack_from(">I", ram, a4-0x291C+40)
            item = db10 + (oid & 1023)*4
            assert oid >> 14 == (coords[1]+2) % 4 and (oid >> 10) & 15 == 10, hex(oid)
            assert ram[item+2:item+4] == bytes.fromhex("00af")
            print(mode, "Corbum", hex(oid))
    finally:
        shutil.copyfile(h.logpath, OUT / (mode + ".log"))
        h.close()


def main():
    mode = sys.argv[1]
    with tempfile.TemporaryDirectory() as tmp:
        hd = Path(tmp) / "hd"
        build_hd.build(hd, Path(tmp) / "art")
        if mode == "editor":
            check_csb_data.check(hd)
            editor(hd)
            import verify_csb_capacity
            verify_csb_capacity.check(hd)
            for name in ("CUSTOM/CRYPT.DUN", "CUSTOM/PRIVATE.DUN", "DMGAME.DAT"):
                (hd / "FILES" / name).write_bytes(b"user data")
            build_hd.build(hd, Path(tmp) / "art")
            for name in ("CUSTOM/CRYPT.DUN", "CUSTOM/PRIVATE.DUN", "DMGAME.DAT"):
                assert (hd / "FILES" / name).read_bytes() == b"user data"
        elif mode == "paths":
            for path in PATHS:
                site(hd, path)
        elif mode == "corbums":
            for side in ("south", "west", "north", "east"):
                site(hd, side)
        elif mode in ("junction", "pit", "pit-resume"):
            site(hd, mode)
        elif mode in ("start", "teleport"):
            gameplay(hd, mode == "teleport")
        else:
            raise ValueError(mode)


if __name__ == "__main__":
    main()
