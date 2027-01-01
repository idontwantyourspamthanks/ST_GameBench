"""Exercise the CSB history wrap boundary on a private Hatari drive."""
from pathlib import Path
import time

import dm_dungeon_lib as dml
import verify_csb as v
from verify_csb_record_types import open_copy, save


def main():
    hd = Path(__file__).resolve().parents[1] / "build/hd"
    raw = (hd / "FILES/CUSTOM/CSB.DUN").read_bytes()
    count = len(dml.Dungeon.parse(raw).dbs[5])
    v.OUT.mkdir(parents=True, exist_ok=True)
    h = v.machine(hd, fast=True)
    try:
        path = open_copy(h, raw)
        h.keypress(72)
        time.sleep(1)
        for i in range(9):
            for key in (23, 30, "5", 28):
                h.keypress(key)
                time.sleep(.8)
            time.sleep(2)
            if i == 0:
                first = save(h, path)
                assert len(dml.Dungeon.parse(first).dbs[5]) == count + 1
        last = save(h, path)
        assert len(dml.Dungeon.parse(last).dbs[5]) == count + 9
        for key, expected in ((44, first), (21, last)):
            for _ in range(9):  # one past either end must be a no-op
                h.keypress(key)
                time.sleep(3)
            assert save(h, path) == expected
        print("Nine additions, eight undos and eight redos matched both saves.")
    finally:
        h.close()


if __name__ == "__main__":
    main()
