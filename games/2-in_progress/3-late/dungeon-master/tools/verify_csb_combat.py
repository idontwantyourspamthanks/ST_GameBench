"""Matched-tick CSB combat and save tests on isolated 1 MB STE drives."""
import hashlib
import json
import re
import shutil
import struct
import sys
import tempfile
import time
from pathlib import Path

import csb_convert
import csb_graphics
import verify_csb as route

v = route.v
OUT = route.OUT
REFERENCE = Path(__file__).with_name('csb_halk.json')


def sample(ram, native=False):
    """Read at original $B0E0 or DM $B194, immediately after tick increment."""
    tick, hero, ptr, freeze = ((0x30854, 0x2F5B8, 0x30348, 0x30243) if native else
                               (0x2FAE8, 0x2E84E, 0x2F5DE, 0x2F4D9))
    groups, order = struct.unpack_from('>I8xI', ram, ptr)
    assert ram[hero:hero+4] in (b'HALK', b'AIRW')
    # Eight active groups, 26 queue indices, vitals and seven stat triples.
    # Ignore unused event payload bytes (e.g. engine-local stack residue).
    state = (ram[groups:groups+128] + ram[order:order+52] +
             ram[hero+54:hero+66] + ram[hero+70:hero+91])
    seed = ram[tick-268:tick-264].hex()
    hp, = struct.unpack_from('>H', ram, hero+52)
    return (int.from_bytes(ram[tick:tick+4], 'big'), ram[freeze],
            [seed, hp, hashlib.sha256(state).hexdigest()])


def boot(hd):
    h = route.machine(hd, fast=True)
    try:
        time.sleep(7)
        h.cmd('hatari-event keypress 2')
        a4 = v.vdm.wait_door_after_select(h, timeout=100)
        assert a4 == 0x326AA
        return h, a4
    except BaseException:
        h.close()
        raise


# Elapsed PAL VBLs on Disk 1, from the first to last tick of each
# scenario. The stationary replay varied by 19 frames on a second run.
# Allow that spread or 4% (rounded up), whichever is larger. This is a
# regression bound on elapsed time, independent of exact state matching.
DISK_VBLS = {
    'combat': 925, 'north': 867, 'attack': 897, 'ful': 710, 'fireball': 733,
    'pursuit': 2405, 'sword': 1007, 'axe': 1018, 'volley': 1379, 'party': 1340,
}


# Slot, command, optional click coordinates from the ST input tables.
SCENARIOS = {
    'combat': {},
    'north': {30: (0, 1), 35: (1, 1), 40: (2, 3), 56: (3, 2)},
    'attack': {30: (0, 1), 34: (1, 111, 240, 95), 37: (2, 111, 260, 90),
               51: (3, 111, 240, 95), 54: (4, 111, 260, 102)},
    'ful': {28: (0, 100, 240, 55), 32: (1, 100, 283, 55), 36: (2, 100, 270, 68)},
    'fireball': {28: (0, 100, 240, 55), 32: (1, 100, 283, 55),
                 36: (2, 100, 283, 55), 40: (3, 100, 270, 68)},
    'pursuit': {30: (0, 1), 35: (1, 1), 40: (2, 3), 47: (3, 3),
                54: (4, 3), 61: (0, 3)},  # blocked last step resets queue
}


def action_state(ram, native=False):
    tick, hero = (0x30854, 0x2F5B8) if native else (0x2FAE8, 0x2E84E)
    return [*struct.unpack_from('>4H', ram, tick+10), ram[tick+21],
            ram[hero+32:hero+39].hex(), ram[hero+49],
            struct.unpack_from('>H', ram, hero+56)[0],
            struct.unpack_from('>H', ram, hero+60)[0]]


# These extra scenarios use the unmodified quick party or disposable HALK snapshots.
WEAPON_CLICKS = {30: (1,), 34: (111, 240, 95), 37: (111, 260, 90),
                 51: (111, 240, 95), 54: (111, 260, 102),
                 70: (111, 240, 95), 73: (111, 260, 90)}
VOLLEY = {start + 3*i: event for start in (24, 50, 76, 102)
          for i, event in enumerate(((100, 240, 55), (100, 283, 55),
                                     (100, 283, 55), (100, 270, 68)))}
EXTENDED = {
    'sword': (110, WEAPON_CLICKS),
    'axe': (110, WEAPON_CLICKS),
    'volley': (140, {21: (1,), **VOLLEY}),
    'party': (140, {30: (1,), 34: (111, 264, 95), 37: (111, 260, 90),
                    55: (2,), 70: (1,), 90: (1,)}),
}


def encounter_state(ram, native=False):
    """Comparable live data, independent of heap addresses and unused event padding."""
    h, ptr, db, tick = ((0x2F5B8, 0x30348, 0x30D0A, 0x30854) if native else
                        (0x2E84E, 0x2F5DE, 0x2FD9E, 0x2FAE8))
    db4, db5 = struct.unpack_from('>II', ram, db)
    count, order, events = struct.unpack_from('>H2xII', ram, ptr+8)
    queue = [events + 10*i for i in struct.unpack_from(f'>{count}H', ram, order)]
    shots = [ram[q:q+10].hex() for q in queue if ram[q+4] in (0x30, 0x31, 0x19)]
    party = []
    for i in range(ram[tick+19]):
        hero = h + 800*i
        party.append([ram[hero:hero+7].split(b'\0')[0].decode('ascii'),
                      ram[hero+28:hero+65].hex(), ram[hero+70:hero+91].hex(),
                      ram[hero+214:hero+216].hex()])
    worms = [ram[db4+16*i+6:db4+16*i+14].hex() for i in (151, 152)]
    return [party, worms, ram[db5+480:db5+484].hex(), shots, ram[order:order+2*count].hex()]


def load_halk(hd):
    # Use HALK's original DM mirror data, no equipment. Test-only resources are applied after loading.
    drd = (hd / 'FILES/DRD').read_bytes()
    dungeon = route.dml.Dungeon.parse(drd[:0x82A2])
    text_id = int.from_bytes(dungeon.dbs[2][1][2:4], 'big') >> 3
    text = route.dml.decode_dm_text(dungeon.text_words, text_id)
    sheet = csb_graphics.records(drd[0x82A2:])[26]
    halk = csb_convert._parse_mirror_champ(text, csb_graphics.portrait(sheet, 1))
    (hd / 'FILES/CSBPARTY.IMP').write_bytes(struct.pack('>4s4H', b'DMIP', 1, 0, 0, 0) + halk)


def combat(hd, scenario):
    if scenario == 'party':
        (hd / 'FILES/CSBPARTY.IMP').write_bytes(csb_convert.build_csb_starter_party_bytes())
    else:
        load_halk(hd)
    ref = json.loads(REFERENCE.read_text())[scenario]
    seed = ref['seed'] if 'seed' in ref else ref['20'][0]
    captures = hd.parent / scenario
    captures.mkdir()
    commands_by_tick = SCENARIOS.get(scenario, {})
    ticks = list(range(20, 81 if scenario in ('ful', 'fireball') else 101))
    if scenario == 'pursuit':
        ticks.extend(range(104, 241, 4))
    if scenario in EXTENDED:
        end, clicks = EXTENDED[scenario]
        commands_by_tick = {t: (i % 5, *cmd) for i, (t, cmd) in enumerate(clicks.items())}
        ticks = list(range(20, end+1))
    if 'blocks' in ref:
        assert list(map(int, ref['blocks'])) == ticks[9:-1:10] + [ticks[-1]]
    digest = hashlib.sha256()
    h, a4 = boot(hd)
    try:
        commands = []
        for tick in ticks:
            action = hd.parent / f'{tick}.ini'
            # Match the Utility Disk save once. Never reseed during combat.
            instructions = 'w l $2f9dc $' + seed + '\n' if tick == 20 else ''
            if tick == 20 and scenario in ('ful', 'fireball'):
                # HALK normally has no mana. Set current/max mana, wizard and fire XP.
                instructions += 'w l $2e88a $00140014\nw l $2e8be $2000\nw l $2e90c $2000\n'
            if tick == 20 and scenario == 'pursuit':
                instructions += 'w l $2e882 $03e803e8\n'
            if tick == 20 and scenario in ('sword', 'axe'):
                # DB5 slot 120 is spare in the 1 MB STE build. Only the
                # payload is copied, so the original chain stays untouched.
                index = 2 if scenario == 'sword' else 51
                db = route.dml.Dungeon.parse((hd / 'FILES/CUSTOM/CSB.DUN').read_bytes())
                word = db.dbs[5][index][2:].hex()
                assert word == ('008a' if scenario == 'sword' else '0092')
                instructions += f'w l $6309e $fffe{word}\nw w $2e924 $1478\n'
            if tick == 20 and scenario == 'volley':
                instructions += ('w l $2e88a $00640064\nw l $2e8be $2000\n'
                                 'w l $2e90c $2000\nw l $2e882 $03e803e8\n')
            if tick in commands_by_tick:
                slot, command, *xy = commands_by_tick[tick]
                if xy:
                    instructions += f'w w ${a4-0x3FCA+6*slot:x} #{xy[0]} #{xy[1]}\n'
                instructions += f'w w ${a4-0x3FC6+6*slot:x} #{command}\nw w ${a4-0x3FCE:x} #{slot}\n'
            limit = '$68000' if scenario in EXTENDED else '$60000'
            action.write_text(instructions + f'savebin {captures}/{tick}.ram 0 {limit}\ne VBL\n')
            commands.append(f'b pc = $b194 && ($2fae8).l = #{tick} :trace :once :file {action}')
        script = hd.parent / 'ticks.ini'
        script.write_text('\n'.join(commands) + '\n')
        h.debug(f'parse {script}', wait=0.4)
        v.dm_push_click(h, a4, 200, 276, 117)
        deadline = time.monotonic() + 90
        # Hatari creates the RAM file before finishing savebin. The
        # following VBL result is the completion signal for that tick.
        last = captures / f'{ticks[-1]}.ram'
        while True:
            frames = [int(x) for x in re.findall(r'> e VBL\s+= .*?#(\d+) \(dec\)', h._logtext())]
            if len(frames) >= len(ticks) or time.monotonic() >= deadline:
                break
            time.sleep(0.3)
        assert len(frames) == len(ticks), (scenario, len(frames), len(ticks))
        assert last.stat().st_size == int(limit[1:], 16), last
        with (OUT / f'{scenario}.csv').open('w') as out:
            print('tick,vbl,freeze,random_state,hp,state_sha256,level,direction,y,x,darkness,action_runes,flags,stamina,mana,vbl_counter', file=out)
            for tick, frame in zip(ticks, frames):
                ram = (captures / f'{tick}.ram').read_bytes()
                current, freeze, actual = sample(ram)
                extra = action_state(ram)
                threshold, counter = struct.unpack_from('>HH', ram, a4-0x2BCC)
                assert threshold == 10, (scenario, tick, threshold)
                print(current, frame-frames[0], freeze, *actual, *extra, counter, file=out, sep=',')
                assert current == tick and freeze == max(45-tick, 0), (tick, current, freeze)
                if scenario in EXTENDED:
                    extra.extend(encounter_state(ram))
                if str(tick) in ref.get('projectiles', {}):
                    # Compare the scheduled projectile and impact records, including location.
                    count, order, events = struct.unpack_from('>H2xII', ram, a4-0x30C4)
                    queue = [events + i*10 for i in struct.unpack_from(f'>{count}H', ram, order)]
                    assert ref['projectiles'][str(tick)] in [ram[q:q+10].hex() for q in queue], tick
                if 'blocks' in ref:
                    # Check every sample against Disk 1 in blocks of ten.
                    digest.update(json.dumps([tick, *actual, *extra]).encode())
                    if str(tick) in ref['blocks']:
                        assert digest.hexdigest() == ref['blocks'][str(tick)], (scenario, tick, actual, extra)
                        digest = hashlib.sha256()
                else:
                    if scenario == 'north':
                        actual.extend(extra[:4])
                    else:
                        assert extra[:4] == [4, 2, 18, 22], (tick, extra)
                    if str(tick) in ref:
                        expected = ref[str(tick)]
                    assert actual == expected, (tick, actual, expected)
        elapsed = frames[-1] - frames[0]
        original = DISK_VBLS[scenario]
        tolerance = max(19, (original + 24) // 25)
        print(scenario, len(ticks), 'samples match original, elapsed VBLs:', elapsed,
              'Disk 1:', original, 'difference:', elapsed - original)
        assert abs(elapsed - original) <= tolerance, (scenario, elapsed, original, tolerance)
    finally:
        shutil.copyfile(h.logpath, OUT / f'{scenario}.log')
        h.close()


def resume(hd):
    """Compare state at the actual save and restore boundaries.

    Both engines rebuild active groups when entering the loaded level.
    Save-and-play instead keeps the live groups. Record both outcomes.
    """
    for cold in (False, True):
        label = 'resumed' if cold else 'continued'
        h, a4 = boot(hd)
        try:
            h.cmd('hatari-option --fast-forward no')
            boundary = hd.parent / f'{label}-state.ram'
            trigger = hd.parent / f'{label}-state.ini'
            trigger.write_text(f'savebin {boundary} 0 $100000\n')
            pc = 0x291F8 if cold else 0x28684
            h.debug(f'b pc = ${pc:x} :trace :once :file {trigger}')
            if not cold:
                v.dm_push_click(h, a4, 200, 276, 117)
                deadline = time.monotonic() + 25
                while v.vab.read_u32(h, a4-0x2BC2) < 48:
                    assert time.monotonic() < deadline
                h.keypress(16)
                time.sleep(1)
                v.dm_push_click(h, a4, 140, 0, 0)
                time.sleep(1)
                route.capture(h, 'save')
                saved = v.vab.read_u32(h, a4-0x2BC2)
                target = saved + 16
            else:
                v.dm_push_click(h, a4, 201, 276, 83)
                time.sleep(2)
                v.vdm.click_door_btn(h, a4, 158, 108)
                time.sleep(3)
                assert v.vab.read_u32(h, a4-0x2BC2) == saved
            snap = hd.parent / f'{label}.ram'
            action = hd.parent / f'{label}.ini'
            action.write_text(f'savebin {snap} 0 $100000\n')
            h.debug(f'b pc = $b194 && ($2fae8).l = #{target} :trace :once :file {action}')
            if cold:
                v.vdm.click_door_btn(h, a4, 158, 145)
            else:
                v.vdm.click_door_btn(h, a4, 58, 108)
            deadline = time.monotonic() + 30
            while not snap.exists() and time.monotonic() < deadline:
                time.sleep(0.2)
            route.capture(h, label)
            ram = snap.read_bytes()
            assert struct.unpack_from('>6H', ram, a4-0x2BB8) == (4, 1, 18, 22, 4, 5)
            assert int.from_bytes(ram[0x2FAE8:0x2FAEC], 'big') == target
            assert ram[0x2F4D9] == 0  # no new-adventure freeze on resume
            loaded = ram
            ram = boundary.read_bytes()
            assert int.from_bytes(ram[0x2FAE8:0x2FAEC], 'big') == saved
            assert struct.unpack_from('>5H', ram, a4-0x2BB8) == (4, 1, 18, 22, 4)
            groups, order, events = struct.unpack_from('>I8xII', ram, a4-0x30CC)
            count, = struct.unpack_from('>H', ram, a4-0x30C4)
            queue = [events + i*10 for i in struct.unpack_from(f'>{count}H', ram, order)]
            state = dict(tick=saved, seed=ram[0x2F9DC:0x2F9E0].hex(),
                         health=[struct.unpack_from('>H', ram, 0x2E84E+i*800+52)[0] for i in range(4)],
                         groups=ram[groups:groups+60*16].hex(),
                         events=[ram[i:i+10].hex() for i in queue])
            print(label, 'at tick', target, 'HP', [struct.unpack_from(
                '>H', loaded, 0x2E84E+i*800+52)[0] for i in range(4)])
            (OUT / f'{label}.json').write_text(json.dumps(state, indent=2))
            if not cold:
                expected = state
                for name in ('CSB.SAV', 'CSB.MAP'):
                    path = Path('FILES/CUSTOM') / name
                    shutil.copyfile(h.R / 'C' / path, hd / path)
            else:
                assert expected == state, [k for k in state if state[k] != expected[k]]
        finally:
            shutil.copyfile(h.logpath, OUT / f'{label}.log')
            h.close()


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        drive = Path(tmp) / 'hd'
        route.build_hd.build(drive, Path(tmp) / 'art')
        if sys.argv[1] == 'combat':
            for scenario in SCENARIOS:
                combat(drive, scenario)
        elif sys.argv[1] == 'encounters':
            for scenario in EXTENDED:
                combat(drive, scenario)
        elif sys.argv[1] == 'resume':
            resume(drive)
        else:
            raise SystemExit('expected combat, encounters or resume')
