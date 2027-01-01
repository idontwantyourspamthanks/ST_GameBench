"""Optional Hatari regression using the continuous NETA checkpoint archive."""
import json
import sys
import tempfile
import time
import zipfile
from pathlib import Path

from verify_csb_journey import (
    CUSTOM, INPUTS, OUT, RAM_SIZE, await_file, boot, build_hd, observe, schedule, v,
)


def main(archive):
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        hd = root / 'hd'
        build_hd.build(hd, root / 'art')
        with zipfile.ZipFile(archive) as saves:
            for name in ('CSB.SAV', 'CSB.MAP'):
                (hd / CUSTOM / name).write_bytes(saves.read('13806/' + name))
            rows = saves.read('poison-inputs.txt').decode().splitlines()
        # The fourth column is the next command ring slot. It resets on
        # stairs, sleeping and collisions, so it cannot be inferred by count.
        commands = {}
        for row in rows:
            tick, key, _, slot, *_ = row.split()
            if key != '.':
                assert 0 <= int(slot) < 5 and key in 'qewasdtHSW'
                commands[int(tick)] = (int(slot), key)
        INPUTS.update(H=(12, 13, 18), S=(145, 195, 40), W=(146, 112, 100))
        commands[14686] = (0, None)
        commands[14695] = (0, None)
        h, a4 = boot(hd)
        try:
            v.dm_push_click(h, a4, 201, 276, 83)
            time.sleep(2)
            v.vdm.click_door_btn(h, a4, 158, 108)
            time.sleep(3)
            assert v.vab.read_u32(h, a4 - 0x2BC2) == 13806
            schedule(h, root, commands)
            v.vdm.click_door_btn(h, a4, 158, 145)
            await_file(root / '14695.ram', RAM_SIZE, timeout=120)
            states = {t: observe(root, t) for t in (13808, 13862, 14685, 14686, 14695)}
            (OUT / 'poison.json').write_text(json.dumps(states, indent=2))
            assert states[13808]['position'] == (5, 3, 29, 13)
            assert states[13862]['item'] == 0x8d
            assert states[14685]['position'] == (4, 3, 5, 2)
            for t in (14686, 14695):
                assert states[t]['position'] == (4, 0, 5, 1)
                assert states[t]['hand'] == 'a897' and min(states[t]['hp']) > 0
            print('Circle of Poison', states[14695])
        finally:
            h.close()


if __name__ == '__main__':
    main(sys.argv[1])
