"""Exercise CSB's database and runtime byte ceilings on a private 1 MB STE."""
from pathlib import Path
import time

from audit_csb_objects import audit
from dm_dungeon_lib import Dungeon, make_oid


def capacity_fixture(raw):
    """Fill DB3, then fill the file to its last possible (odd) byte."""
    d = Dungeon.parse(raw)
    additions = iter([3] * 6 + [5, 6] * 594)
    heads = iter(d.obj_list)
    used = []
    column = 0
    for desc, tiles in zip(d.descs, d.level_tiles):
        for x in range(desc.width):
            d.col_obj_idx[column] = len(used)
            column += 1
            for y in range(desc.height):
                tile = x * desc.height + y
                if tiles[tile] & 16:
                    used.append(next(heads))
                elif tiles[tile] == 32:
                    db = next(additions, None)
                    if db is None:
                        continue
                    tiles[tile] |= 16
                    used.append(make_oid(db, len(d.dbs[db])))
                    if db == 3:
                        d.dbs[db].append(bytes.fromhex('fffe000000000000'))
                    else:
                        d.dbs[db].append(make_oid(6, len(d.dbs[6])).to_bytes(2, 'big') + bytes(2))
                        partner = next(additions)
                        assert partner == 6
                        d.dbs[6].append(bytes.fromhex('fffe0000'))
    d.obj_list[:len(used)] = used
    packed = d.serialize()
    report = audit(packed)
    assert len(packed) == 33999 and report['total'] == 3300
    assert report['db_counts'][3] == 1024
    assert report['owners']['tile'] == 3139
    return packed


def check(hd):
    import verify_csb as v

    fixture = capacity_fixture((hd / 'FILES/CUSTOM/CSB.DUN').read_bytes())
    v.OUT.mkdir(parents=True, exist_ok=True)
    h = v.machine(hd, fast=True)
    try:
        custom = h.R / 'C/FILES/CUSTOM'
        (custom / 'CSB.DUN').write_bytes(fixture)
        time.sleep(8)
        h.cmd('hatari-event keypress 3')
        time.sleep(7)
        h.keypress(80)
        time.sleep(1)
        h.keypress(18)
        time.sleep(8)
        v.capture(h, 'loaded')
        # Rename using F. No writes to the bundled file.
        for key in [33] + [14]*7 + [50, 21, 46, 31, 48, 28]:
            h.keypress(key)
            time.sleep(.45)
        for kind, name in [('3', 'database-full'), ('5', 'file-full')]:
            for key in [23, 30, kind] + ([28] if kind == '5' else []):
                h.keypress(key)
                time.sleep(.7)
            time.sleep(5)
            v.capture(h, name)
            h.keypress(31)
            time.sleep(4)
            assert (custom / 'MYCSB.DUN').read_bytes() == fixture
        assert (custom / 'MYCSB.B00').read_bytes() == fixture
        assert (custom / 'CSB.DUN').read_bytes() == fixture
        print('3,300 rows, 33,999 bytes. Both overflows left every byte intact.')
    finally:
        h.close()


if __name__ == '__main__':
    check(Path(__file__).resolve().parents[1] / 'build/hd')
