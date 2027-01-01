"""Replay actual CSB inputs from the worm room. Never patch the party or map."""
from concurrent.futures import ThreadPoolExecutor
import json
import shutil
import struct
import tempfile
import time
from pathlib import Path

from verify_csb import OUT, PATHS, build_hd, capture, machine, v
from verify_csb_combat import boot

# DM's command ring (as used by the combat checks). Positions are ST pixels.
INPUTS = {
    'q': (1, 0, 0), 'e': (2, 0, 0), 'w': (3, 0, 0), 'a': (6, 0, 0),
    'd': (4, 0, 0), 's': (5, 0, 0),
    'u': (80, 145, 160),   # right floor, underfoot
    't': (80, 65, 160),    # pick up the torch underfoot
    'x': (80, 112, 98),    # put it into the holder
    'l': (100, 240, 55), 'f': (100, 283, 55), 'c': (100, 270, 68),
    'i': (80, 110, 120),   # key in wall alcove
    'v': (140, 0, 0),      # request the save dialog
}
# After each landing turn back to the key alcove. The tuple is
# (level, facing, y, x) of the party while looking into it.
ALCOVES = {
    'ros': ('eewwei', (8, 0, 10, 21)),
    'neta': ('eewwewwei', (8, 3, 12, 19)),
    'ku': ('eewei', (8, 2, 14, 21)),
    'dain': ('eewwwei', (8, 1, 12, 23)),
}
JUNCTION = (7, 0, 15, 16)
CUSTOM = Path('FILES/CUSTOM')
RAM_SIZE = 0x68000


def controls(first, keys, spacing):
    return {first + spacing * i: (i % 5, key) for i, key in enumerate(keys)}


def schedule(h, folder, commands):
    """Observe state before each input. Only the input queue is written."""
    script = folder / 'inputs.ini'
    lines = []
    for tick, (slot, key) in commands.items():
        action = folder / f'{tick}.ini'
        text = f'savebin {folder}/{tick}.ram 0 ${RAM_SIZE:x}\n'
        if key:
            code, x, y = INPUTS[key]
            text += (f'w w ${0x2e6e0 + 6*slot:x} #{x} #{y} #{code}\n'
                     f'w w $2e6dc #{slot}\n')
        action.write_text(text)
        lines.append(f'b pc = $b194 && ($2fae8).l = #{tick} :trace :once :file {action}')
    script.write_text('\n'.join(lines) + '\n')
    h.debug(f'parse {script}', wait=0.5)


def observe(folder, tick):
    ram = (folder / f'{tick}.ram').read_bytes()
    assert len(ram) == RAM_SIZE and struct.unpack_from('>I', ram, 0x2fae8)[0] == tick
    pos = struct.unpack_from('>6H', ram, 0x2faf2)
    oid, = struct.unpack_from('>H', ram, 0x2e7f0)
    item = None
    if (oid >> 10) & 15 == 10:
        db10, = struct.unpack_from('>I', ram, 0x326aa - 0x291c + 40)
        item, = struct.unpack_from('>H', ram, db10 + (oid & 1023)*4 + 2)
    wounds = [struct.unpack_from('>H', ram, 0x2e84e+i*800+50)[0] for i in range(4)]
    return dict(wounds=wounds, item=item, position=pos[:4], count=pos[4], darkness=pos[5],
                hand=ram[0x2e7f0:0x2e7f2].hex(),
                hp=[struct.unpack_from('>H', ram, 0x2e84e+i*800+52)[0] for i in range(4)])


def await_file(path, size, timeout=45):
    deadline = time.monotonic() + timeout
    while not path.exists() or path.stat().st_size != size:
        assert time.monotonic() < deadline, path
        time.sleep(0.1)


def checkpoint(h, a4, name):
    """Save and play through the game's own UI. Keep the pair together."""
    location = OUT / name
    location.mkdir(exist_ok=True)
    drive = h.R / 'C' / CUSTOM
    h.cmd('hatari-option --fast-forward no')
    time.sleep(1)
    capture(h, name + '-dialog')
    tick = v.vab.read_u32(h, a4 - 0x2BC2)
    assert v.vab.read_u32(h, a4 - 0x2BC2) == tick, 'save dialog did not stop clock'
    v.vdm.click_door_btn(h, a4, 58, 108)
    time.sleep(2)
    capture(h, name)
    automap = (drive / 'CSB.MAP').read_bytes()
    assert automap[:4] == b'DMM1' and struct.unpack_from('>I', automap, 8)[0] == tick
    for filename in ('CSB.SAV', 'CSB.MAP'):
        shutil.copyfile(drive / filename, location / filename)
    return tick


def run_leg(hd, name, expected=None):
    fresh = expected is None
    folder = hd.parent / name
    folder.mkdir()
    h, a4 = boot(hd)
    try:
        if fresh:
            # Turn north, collect torch, use holder and cross the false wall.
            commands = controls(21, 'qqwwawtaaqxewwwqwwwwwww', 3)
            # Falling resets the input ring. Face north and cast LO FUL twice.
            commands.update(controls(94, 'elfclfc', 4))
            target = JUNCTION
            end = 122
        else:
            v.dm_push_click(h, a4, 201, 276, 83)
            time.sleep(2)
            v.vdm.click_door_btn(h, a4, 158, 108)
            time.sleep(3)
            saved = v.vab.read_u32(h, a4 - 0x2BC2)
            assert saved == expected[0], (name, saved, expected)
            keys, target = PATHS[name]
            # Dain's first teleporter cycles. A two-tick wait selects level 8.
            commands = controls(saved + (5 if name == 'dain' else 3), keys, 4)
            landing = max(commands) + 8
            # A level transition resets the input queue to slot zero.
            collect, alcove = ALCOVES[name]
            commands.update(controls(landing, collect, 4))
            end = max(commands) + 8
        commands[end] = (2 if fresh else len(collect) % 5, 'v')
        schedule(h, folder, commands)
        last = folder / f'{end}.ram'
        if fresh:
            v.dm_push_click(h, a4, 200, 276, 117)
        else:
            v.vdm.click_door_btn(h, a4, 158, 145)
        await_file(last, RAM_SIZE)
        states = {t: observe(folder, t) for t in commands}
        (OUT / (name + '.json')).write_text(json.dumps(states, indent=2))
        first, arrived = states[min(commands)], states[end]
        print(name, first, '->', arrived, flush=True)
        if fresh:
            assert first['position'] == (4, 2, 18, 22)
            assert states[42]['hand'] == '142c' and states[54]['hand'] == 'ffff'
            assert states[72]['position'] == (4, 3, 12, 18)
            assert states[94]['position'] == (7, 3, 15, 16)
            assert arrived['position'] == target
            assert arrived['darkness'] < first['darkness']
        else:
            assert first['position'] == JUNCTION and first['hp'] == expected[1]['hp']
            assert states[landing]['position'] == target, (name, states[landing])
            assert arrived['position'] == alcove, (name, arrived)
            assert arrived['item'] == 0x89, arrived  # DB10 iron key
        assert arrived['count'] == 4 and min(arrived['hp']) > 0
        saved = checkpoint(h, a4, name)
        assert end <= saved <= end + 1, (name, end, saved)
        return saved, arrived
    finally:
        h.close()


CONTINUE = {
    'ros': ('ewwwwwewww', (9, 0, 13, 25)),
    'neta': ('ewwqwwwwwewwww', (8, 0, 6, 14)),
    'ku': ('ewwwwwqwwewqww', (8, 2, 18, 15)),
    'dain': ('ewwwww', (8, 2, 17, 23)),
}


def continue_ros(hd, source, name, previous, pace, moves, end, slot, milestones):
    """Carry forward only the ordinary save and its matching automap."""
    saved, expected = previous
    work = hd.parent / name
    drive = work / 'hd'
    shutil.copytree(hd, drive)
    for filename in ('CSB.SAV', 'CSB.MAP'):
        shutil.copyfile(OUT / source / filename, drive / CUSTOM / filename)
    commands = {saved + 1: (0, None)}
    for first, keys in moves:
        # Each sequence starts just after a level change or a cold load.
        commands.update(controls(saved + first, keys, pace))
    commands[saved + end] = (slot, 'v')
    h, a4 = boot(drive)
    try:
        v.dm_push_click(h, a4, 201, 276, 83)
        time.sleep(2)
        v.vdm.click_door_btn(h, a4, 158, 108)
        time.sleep(3)
        assert v.vab.read_u32(h, a4 - 0x2BC2) == saved
        schedule(h, work, commands)
        v.vdm.click_door_btn(h, a4, 158, 145)
        await_file(work / f'{saved + end}.ram', RAM_SIZE)
        states = {t: observe(work, t) for t in sorted(commands)}
        (OUT / (name + '.json')).write_text(json.dumps(states, indent=2))
        first, last = states[saved + 1], states[saved + end]
        for key in ('position', 'hp', 'wounds', 'count', 'hand', 'item'):
            assert first[key] == expected[key], (name, key, expected, first)
        for offset, position in milestones.items():
            assert states[saved + offset]['position'] == position, (name, offset, states[saved + offset])
        if name == 'ros-return':
            assert states[saved + 1 + 21*pace]['item'] == states[saved + 1 + 41*pace]['item'] == 0x99
            assert states[saved + 1 + 42*pace]['hand'] == 'ffff'
        assert last['count'] == 4 and min(last['hp']) > 0
        print(name, first, '->', last, flush=True)
        tick = checkpoint(h, a4, name)
        assert tick == saved + end
        return tick, last
    finally:
        h.close()


def branch(hd, name, junction):
    saved, state = run_leg(hd, name, junction)
    # Test the branch save in a second cold session. No memory snapshots
    # are restored, and a failed resume cannot reuse the old party.
    work = hd.parent / (name + '-resume')
    drive = work / 'hd'
    shutil.copytree(hd, drive)
    for filename in ('CSB.SAV', 'CSB.MAP'):
        shutil.copyfile(OUT / name / filename, drive / CUSTOM / filename)
    h, a4 = boot(drive)
    try:
        v.dm_push_click(h, a4, 201, 276, 83)
        time.sleep(2)
        v.vdm.click_door_btn(h, a4, 158, 108)
        time.sleep(3)
        assert v.vab.read_u32(h, a4 - 0x2BC2) == saved
        keys, destination = CONTINUE[name]
        commands = controls(saved + 3, keys, 4)
        end = max(commands) + 8
        commands[saved + 1] = commands[end] = (0, None)
        schedule(h, work, commands)
        v.vdm.click_door_btn(h, a4, 158, 145)
        await_file(work / f'{end}.ram', RAM_SIZE)
        states = {t: observe(work, t) for t in sorted(commands)}
        (OUT / (name + '-resumed.json')).write_text(json.dumps(states, indent=2))
        restored, arrived = states[saved + 1], states[end]
        print(name, 'resumed', restored, '->', arrived, flush=True)
        capture(h, name + '-resumed')
        for field in ('position', 'count', 'hp', 'wounds', 'hand', 'item'):
            assert restored[field] == state[field], (name, field, state, restored)
        assert arrived['position'] == destination and arrived['hand'] == state['hand'], arrived
        assert min(arrived['hp']) > 0
    finally:
        h.close()

    if name == 'ros':
        # Cross the worm maze, exchange the iron key for the boulder
        # and weigh down the plate before returning to the Junction.
        # Foot wounds from opening combat add a tick per step. Move
        # promptly through the maze before the worms block the plate.
        pace = 3 if any(w & 0x20 for w in state['wounds']) else 2
        landing = 1 + 10*pace
        returned = continue_ros(hd, 'ros', 'ros-return', (saved, state), pace,
            [(1, 'ewwwwwewww'), (landing, 'wwwwwwwwwutwaasaawwwwaaasssssdstssssssaaa')],
            158, 0, {landing: (9, 0, 13, 25), 1 + 19*pace: (9, 0, 4, 25),
                     1 + 41*pace: (9, 0, 6, 19), 158: JUNCTION})
        # The later return needs a different window to pass the first
        # teleporter while inactive and take the second to L05.
        start, level5 = (20, 39) if pace == 3 else (1, 15)
        level6 = level5 + 12*pace
        torch = level6 + 22*pace
        continue_ros(hd, 'ros-return', 'ros-torch', returned, pace,
            [(start, 'wwewww'), (level5, 'wwaaaaaaqqww'), (level6, 'wawwwddwwddddddwwddsee')],
            torch, 2, {level5: (5, 2, 7, 5), level6: (6, 1, 3, 8), torch: (6, 3, 12, 15)})


def inspect_slots(hd):
    """Reopen four actual checkpoints from the route in the campaign browser."""
    h = machine(hd, fast=True)
    try:
        custom = h.R / "C" / CUSTOM
        originals = {}
        for suffix, stage in zip(("", "2", "3", "4"), ("junction", "ros", "dain", "ku")):
            for ext in ("MAP", "SAV"):
                dest = custom / f"CSB{suffix}.{ext}"
                originals[dest] = (OUT / stage / f"CSB.{ext}").read_bytes()
                dest.write_bytes(originals[dest])
        time.sleep(8)
        for key, pause in (("3", 7), (80, 1), (31, 4)):
            h.keypress(key)
            time.sleep(pause)
        frame = capture(h, "save-summaries")
        # Compare position lines for different checkpoints and party names
        # for the same four champions. Ignore the highlighted first slot.
        def row(i, y):
            top = 2 * (38 + i*35 + y)
            # The initial pointer overlaps the second row at ST x=160.
            # Compare both sides through the end of the last name.
            return tuple(frame.crop((left, top, right, top + 16)).tobytes()
                         for left, right in ((168, 320), (340, 444)))
        previews = [frame.crop((90, 80 + i*70, 150, 140 + i*70)) for i in range(4)]
        assert len({im.tobytes() for im in previews}) == 4
        assert all(im.getpixel((30, 30)) == (238, 34, 0) for im in previews)
        assert len({row(i, 13) for i in range(1, 4)}) == 3
        assert len({row(i, 23) for i in range(1, 4)}) == 1
        assert all(path.read_bytes() == data for path, data in originals.items())
        assert not (custom.parent / "DMIMPORT.TMP").exists()
    finally:
        h.close()


def main():
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        hd = root / 'hd'
        build_hd.build(hd, root / 'art')
        saved = run_leg(hd, 'junction')
        # Hatari creates a private GEMDOS drive per launch. Every branch
        # starts with the same untouched pair from the actual playthrough.
        for filename in ('CSB.SAV', 'CSB.MAP'):
            shutil.copyfile(OUT / 'junction' / filename, hd / CUSTOM / filename)
        with ThreadPoolExecutor(max_workers=4) as pool:
            tasks = [pool.submit(branch, hd, name, saved) for name in PATHS]
            for task in tasks:
                task.result()
        inspect_slots(hd)


if __name__ == '__main__':
    main()
