"""Compare the built campaign against the supplied disks by tile and object chain."""
from collections import Counter
import struct
from pathlib import Path

import csb_convert as csb
import csb_graphics
from dm_dungeon_lib import Dungeon, decode_dm_text


def links(dungeon):
    """Resolve IDs before comparison. A renumbered pointer must still lead to the same data."""
    def chain(oid, parents):
        result = []
        seen = set(parents)
        while oid not in (0xFFFF, 0xFFFE):
            db, index = (oid >> 10) & 15, oid & 1023
            assert (db, index) not in seen, (db, index)
            seen.add((db, index))
            row = dungeon.dbs[db][index]
            data = row[2:]
            if db in (4, 9):
                data = chain(int.from_bytes(row[2:4], "big"), seen), row[4:]
            elif db == 7:
                word = int.from_bytes(row[2:4], "big")
                data = word >> 10, dungeon.dbs[2][word & 1023][2:]
            result.append((oid >> 14, db, data))
            oid = int.from_bytes(row[:2], "big")
        return result

    tiles = {}
    column = 0
    for level, desc in enumerate(dungeon.descs):
        for x in range(desc.width):
            index = dungeon.col_obj_idx[column]
            column += 1
            for y in range(desc.height):
                if dungeon.level_tiles[level][x * desc.height + y] & 16:
                    tiles[level, x, y] = chain(dungeon.obj_list[index], ())
                    index += 1
    return tiles


def check(hd):
    mini = csb.extract_st_file_s0(csb.CSB_ST_D2, "MINI.DAT")
    ref = Dungeon.parse(mini[csb.find_embedded_dungeon_hdr(mini):])
    pack = Dungeon.parse((hd / "FILES/CUSTOM/CSB.DUN").read_bytes())
    for field in ("descs", "level_tiles", "level_tails", "text_words", "col_obj_idx"):
        assert getattr(ref, field) == getattr(pack, field), field
    tiles = links(pack)
    assert tiles == links(ref)
    counts = Counter(db for tile in tiles.values() for _, db, _ in tile)
    text = {decode_dm_text(pack.text_words, int.from_bytes(row, "big") >> 3).replace("\n", " "): pos
            for pos, tile in tiles.items() for _, db, row in tile if db == 2}
    for label in ("DAIN", "KU", "ROS", "NETA"):
        assert text[label][0] == 7
    assert text["FULYA PIT"] == (0, 4, 24)
    assert any("CHAOS AND HIS PLAN HAVE BEEN DEFEATED" in s for s in text)
    assert [side for side, db, data in tiles[1, 24, 16]
            if db == 10 and data == b"\x00\xaf"] == [0, 1, 2, 3]
    # The native initial active group table indexes DB4 directly.
    for i in (114, 32, 77, 78, 81, 151, 139, 152):
        assert pack.dbs[4][i][4:] == ref.dbs[4][i][4:]
    bank = (hd / "FILES/CSD").read_bytes()[0x82A2:]
    size = 2 + 563*4 + sum(struct.unpack_from(">563H", bank, 2))
    records = csb_graphics.records(bank[:size])
    disk = csb_graphics.records(csb.extract_st_file_s0(csb.CSB_ST_D1, "GRAPHICS.DAT"))
    for i in (*range(26, 533), 556, 557, 558, 559, 560, 562):
        assert records[i] == disk[i], i
    assert b"CORBU\xcd" in records[556]
    print(f"{len(pack.descs)} floors, {len(tiles)} populated tiles, {counts[3]} actuators,"
          f" {counts[4]} groups, {counts[7]} scrolls. All tile chains match the source.")


if __name__ == "__main__":
    check(Path(__file__).resolve().parents[1] / "build/hd")
