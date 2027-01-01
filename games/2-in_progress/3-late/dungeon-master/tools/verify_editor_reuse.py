"""Private-drive Hatari coverage for campaign thumbnails and object duplication.

Run after build_hd.py with GB_OUT set to a scratch directory and the repository
tools directory on PYTHONPATH. Never opens a writable original dungeon.
"""
from pathlib import Path
import time

from audit_csb_objects import audit
import verify_csb as v
from verify_csb_record_types import open_copy, save

HD = Path(__file__).resolve().parents[1] / "build/hd"


def keys(h, *buttons):
    for key in buttons:
        h.keypress(key)
        time.sleep(1)


def ordinary():
    h = v.machine(HD, fast=True)
    try:
        time.sleep(8)
        keys(h, "3")
        time.sleep(6)
        file = h.R / "C/FILES/CUSTOM/CRYPT.DUN"
        original = file.read_bytes()
        previews = []
        for key, name in ((None, "crypt"), (77, "next"), (72, "original"), (80, None),
                          (80, "adventure"), (80, "prison")):
            if key:
                keys(h, key)
            if name:
                frame = v.capture(h, "campaign-" + name)
                thumb = frame.crop((24, 222, 152, 350))
                assert len(thumb.getcolors()) >= 3, name
                previews.append(thumb.tobytes())
        assert len(set(previews)) == 5
        assert file.read_bytes() == original
        keys(h, 72, 72, 18)
        time.sleep(5)
        keys(h, 24, 80, 23)  # overview, down to the club and waterskin
        stack = v.capture(h, "stack")
        # Row 1 is fixed text. Up wraps from the club to the waterskin,
        # skipping both text rows. Enter must copy the highlighted item.
        keys(h, "1", 72)
        water = v.capture(h, "stack-focus")
        gold = (238, 204, 0)
        assert stack.getpixel((554, 148)) == water.getpixel((554, 180)) == gold
        assert water.getpixel((554, 148)) != gold
        keys(h, 80, 72, 28, 80, 80, 28)  # copy the waterskin under the club
        v.capture(h, "waterskin")
        keys(h, 72, 46, 72, 46, 19)  # copy dagger and club, then R
        v.capture(h, "recent")
        keys(h, "2", 80, 80, 80)
        v.capture(h, "placing")
        keys(h, 28, 80, 32)  # place dagger, move and repeat
        v.capture(h, "duplicate")
        result = save(h, file)
        (v.OUT / "duplicate-crypt.dun").write_bytes(result)
        old, new = audit(original), audit(result)
        assert new["total"] == old["total"] + 3
        for db, src_y, dst_y in ((10, 3, 5), (5, 4, 6), (5, 4, 7)):
            def payload(report, y):
                row, = [r for r in report["records"] if r["db"] == db
                        and r["owner"] == ("tile", 0, 2, y)]
                return row["data"][4:]
            assert payload(old, src_y) == payload(new, src_y) == payload(new, dst_y)
        assert file.with_suffix(".B00").read_bytes() == original
    finally:
        h.close()


def drawer_limit():
    """Six different presets, one reuse, one cancel and one placement."""
    h = v.machine(HD, fast=True)
    try:
        time.sleep(8)
        keys(h, "3")
        time.sleep(6)
        keys(h, 18)
        time.sleep(5)
        # Fill with six weapons at (2,5). The torch falls out. Reusing
        # the axe must move it to the top without displacing the dagger.
        keys(h, 80, 80, 80, "0")
        for choice in "1234565":
            keys(h, 28, "5", choice)
        keys(h, 19)
        v.capture(h, "full-drawer")
        keys(h, "1", "0x01", 80, 19, "5", 28)
        file = h.R / "C/FILES/CUSTOM/CRYPT.DUN"
        rows = audit(save(h, file))["records"]
        source = [r for r in rows if r["owner"] == ("tile", 0, 2, 5)]
        assert len(source) == 7, source
        placed, = [r for r in rows if r["owner"] == ("tile", 0, 2, 6) and r["db"] == 5]
        assert placed["data"][4:] == "0008", placed
        print("Five slots, eviction, deduplication and cancelled placement passed.")
    finally:
        h.close()


def packed():
    raw = (HD / "FILES/CUSTOM/CSB.DUN").read_bytes()
    old = audit(raw)
    h = v.machine(HD, fast=True)
    try:
        path = open_copy(h, raw)
        keys(h, *([72] * 5), 46, *([80] * 4), 32)  # worm carrying an item
        time.sleep(3)
        v.capture(h, "worm")
        first = save(h, path)
        assert audit(first)["total"] == old["total"] + 1
        keys(h, 44)
        time.sleep(3)
        assert save(h, path) == raw
        keys(h, 21)
        time.sleep(3)
        assert save(h, path) == first
        keys(h, 19, 46, 72, 72, 28, 80, 28)  # pick a loaded chest and place
        time.sleep(3)
        keys(h, 77, 23, 30, "7")  # new scroll, then duplicate
        time.sleep(3)
        keys(h, 19)
        v.capture(h, "recent-csb")
        keys(h, "1", 80, 28)
        time.sleep(3)
        result = save(h, path)
        (v.OUT / "duplicate-csb.dun").write_bytes(result)
        new = audit(result)
        added = [r for r in new["records"] if r["index"] >= old["db_counts"][r["db"]]]
        assert [r for r in new["records"] if r not in added] == old["records"]
        assert [r["db"] for r in added] == [2, 2, 4, 7, 7, 9], added
        for clone, source, y in ((added[2], 139, 17), (added[5], 10, 16)):
            row, = [r for r in old["records"] if (r["db"], r["index"]) == (clone["db"], source)]
            assert row["data"][4:8] != "fffe"
            assert clone["data"][4:8] == "fffe"
            assert clone["data"][8:] == row["data"][8:]
            assert clone["owner"] == ("tile", 4, 22, y)
        assert added[0]["owner"] == ("scroll", added[3]["index"])
        assert added[1]["owner"] == ("scroll", added[4]["index"])
        assert (path.parent / "CSB.DUN").read_bytes() == raw
    finally:
        h.close()


if __name__ == "__main__":
    v.OUT.mkdir(parents=True, exist_ok=True)
    ordinary()
    print("Campaigns, stacked items, recent selection and repeat placement passed.")
    drawer_limit()
    packed()
    print("CSB inventory isolation, scroll ownership, undo and redo passed.")
