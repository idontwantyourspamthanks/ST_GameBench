"""Account for every packed record in a CSB editor copy.

Read-only. Accepts the combined pack's CSB.DUN or an edited copy.
The optional manifest includes the original IDs, owners and bytes, including
records that are invisible to a traversal starting at tile heads.
"""
import argparse
from collections import Counter
import json
from pathlib import Path

from dm_dungeon_lib import Dungeon


def audit(raw):
    dungeon = Dungeon.parse(raw)
    if dungeon.serialize() != raw:
        raise ValueError("Dungeon did not round-trip byte for byte")
    owners = {}
    scrolls = {}

    def visit(oid, owner):
        while oid not in (0xFFFE, 0xFFFF):
            db, index = (oid >> 10) & 15, oid & 1023
            key = db, index
            if index >= len(dungeon.dbs[db]):
                raise ValueError(f"{owner} points outside DB{db} at {index}")
            if key in owners:
                raise ValueError(f"Duplicate or cyclic link to {key} from {owner} and {owners[key]}")
            owners[key] = owner
            row = dungeon.dbs[db][index]
            word = int.from_bytes(row[2:4], 'big')
            if db in (4, 9):
                visit(word, ('monster' if db == 4 else 'chest', index))
            elif db == 7:
                text = word & 1023
                if text >= len(dungeon.dbs[2]):
                    raise ValueError(f"Scroll {index} points outside DB2 at {text}")
                scrolls[index] = text
            oid = int.from_bytes(row[:2], 'big')

    column = used = 0
    for level, desc in enumerate(dungeon.descs):
        for x in range(desc.width):
            if dungeon.col_obj_idx[column] != used:
                raise ValueError(f"Bad head index on level {level}, column {x}")
            column += 1
            for y in range(desc.height):
                if dungeon.level_tiles[level][x * desc.height + y] & 16:
                    if used >= len(dungeon.obj_list) or dungeon.obj_list[used] >= 0xFFFE:
                        raise ValueError(f"Missing tile head at {(level, x, y)}")
                    visit(dungeon.obj_list[used], ('tile', level, x, y))
                    used += 1
    if any(oid != 0xFFFF for oid in dungeon.obj_list[used:]):
        raise ValueError("Unexpected object after last populated column")
    # Scrolls reference DB2 directly. Their open bit is not part of the ID.
    for index, text in scrolls.items():
        owners.setdefault((2, text), ('scroll', index))

    records = []
    for db, rows in enumerate(dungeon.dbs):
        if len(rows) > 1024:
            raise ValueError(f"DB{db} exceeds 10-bit record IDs")
        for index, row in enumerate(rows):
            records.append(dict(db=db, index=index, data=row.hex(),
                                owner=owners.get((db, index), ('unlinked',))))
    totals = Counter(r['owner'][0] for r in records)
    return dict(total=len(records), owners=dict(totals), tile_heads=used,
                spare_heads=len(dungeon.obj_list)-used, scroll_text=scrolls,
                db_counts=[len(rows) for rows in dungeon.dbs], records=records)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('dungeon', type=Path)
    parser.add_argument('--manifest', type=Path)
    args = parser.parse_args()
    report = audit(args.dungeon.read_bytes())
    if args.manifest:
        with args.manifest.open('x') as output:
            json.dump(report, output, indent=2)
    print(json.dumps({k: v for k, v in report.items() if k != 'records'}, indent=2))


if __name__ == '__main__':
    main()
