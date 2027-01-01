"""Cold-load the continuous campaign at Fulya and replay the last throw."""
import json
import sys
import tempfile
import time
import zipfile
from pathlib import Path

from verify_csb import await_victory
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
                (hd / CUSTOM / name).write_bytes(saves.read('67158/' + name))
        assert int.from_bytes((hd / CUSTOM / 'CSB.MAP').read_bytes()[8:12], 'big') == 67158
        h, a4 = boot(hd)
        try:
            v.dm_push_click(h, a4, 201, 276, 83)
            time.sleep(2)
            v.vdm.click_door_btn(h, a4, 158, 108)
            time.sleep(3)
            assert v.vab.read_u32(h, a4 - 0x2BC2) == 67158
            INPUTS['F'] = (80, 85, 78)
            schedule(h, root, {67159: (0, None), 67161: (0, 'F'), 67162: (0, None)})
            v.vdm.click_door_btn(h, a4, 158, 145)
            await_file(root / '67162.ram', RAM_SIZE)
            states = {t: observe(root, t) for t in (67159, 67161, 67162)}
            (OUT / 'fulya.json').write_text(json.dumps(states, indent=2))
            initial = states[67159]
            assert initial['position'] == (0, 3, 24, 3) and initial['count'] == 4
            assert initial['hp'] == [210, 95, 201, 282]
            for tick in (67159, 67161):
                ram = (root / f'{tick}.ram').read_bytes()
                assert ram[a4-0x2BAA:a4-0x2BA8] == b'\0\0'
                assert states[tick]['hand'] == '2859' and states[tick]['item'] == 0xAF
            assert states[67162]['hand'] == 'ffff' and min(states[67162]['hp']) > 0
            await_victory(h, a4)
            print('Continuous CSB save, final throw and four champions passed')
        finally:
            h.close()


if __name__ == '__main__':
    main(sys.argv[1])
