"""Supplement the main CSB editor route with the other eight DB types.

Run after build_hd.py with GB_OUT set to a scratch directory. The edited
dungeon is kept there for inspection. Only private Hatari drives are edited.
"""
from pathlib import Path
import time

from audit_csb_objects import audit
import dm_dungeon_lib as dml
import verify_csb as v


def open_copy(h, data):
    custom = h.R / "C/FILES/CUSTOM"
    (custom / "CSB.DUN").write_bytes(data)
    time.sleep(8)
    h.keypress("3")
    time.sleep(7)
    h.keypress(80)
    time.sleep(1)
    h.keypress(18)
    time.sleep(6)
    for key in [33] + [14] * 7 + [50, 21, 46, 31, 48, 28]:  # F MYCSB
        h.keypress(key)
        time.sleep(.4)
    time.sleep(1)
    return custom / "MYCSB.DUN"


def save(h, path):
    h.keypress(31)
    time.sleep(4)
    return path.read_bytes()


def exercise(h):
    def edit(*keys):
        for key in (23,) + keys:
            h.keypress(key)
            time.sleep(.7)
        time.sleep(2)

    def add(kind):
        edit(30, str(kind))
        if kind in (4, 5, 6, 8, "a"):
            v.capture(h, f"palette-{kind}")
            step(28)
            time.sleep(3)

    def step(key):
        h.keypress(key)
        time.sleep(.9)

    step(72)
    add(4)
    alone = v.capture(h, "monster-alone").crop((256, 184, 288, 216))
    add(8)
    stack = v.capture(h, "monster-stack").crop((256, 184, 288, 216))
    edit(49, 50)  # N M marks the potion
    edit(48)      # B puts it in the monster's inventory
    packed = v.capture(h, "monster-packed").crop((256, 184, 288, 216))
    assert alone == packed and stack != alone
    assert stack.crop((0, 0, 32, 18)) == alone.crop((0, 0, 32, 18))
    for y in (20, 24):
        assert stack.getpixel((21, y)) == (238, 204, 0), "missing gold stack bar"
    step(75)
    add(0)
    step(75)
    add(1)
    step(72)
    add(2)
    edit(20, 30, 48, 46, 28)  # T ABC
    step(77)
    add(3)
    step(77)
    add(6)
    edit(50)      # M marks the armour
    step(77)
    edit(47)      # V places it on a previously empty tile
    add("a")


def main():
    hd = Path(__file__).resolve().parents[1] / "build/hd"
    v.OUT.mkdir(parents=True, exist_ok=True)
    raw = (hd / "FILES/CUSTOM/CSB.DUN").read_bytes()
    h = v.machine(hd, fast=True)
    try:
        path = open_copy(h, raw)
        exercise(h)
        result = save(h, path)
        (v.OUT / "extra.dun").write_bytes(result)
        old, new = audit(raw), audit(result)
        added = [r for r in new["records"] if r["index"] >= old["db_counts"][r["db"]]]
        assert [r for r in new["records"] if r not in added] == old["records"]
        assert [r["db"] for r in added] == [0, 1, 2, 3, 4, 6, 8, 10]
        assert added[5]["owner"] == ("tile", 4, 23, 16)
        assert added[6]["owner"] == ("monster", 153)
        assert dml.decode_dm_text(dml.Dungeon.parse(result).text_words, 333) == "ABC"
    finally:
        h.close()
    h = v.machine(hd, fast=True)
    try:
        path = open_copy(h, result)
        assert save(h, path) == result
        print("Eight additional object types, original records preserved, fresh save byte identical.")
    finally:
        h.close()


if __name__ == "__main__":
    main()
