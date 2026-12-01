#!/usr/bin/env python3
"""Mouse Trap Enhanced level files (LEVELS.MTL): encode, decode, convert the original screens.

Format: work/notes/LEVEL_FORMAT.md ("Level file"). Loaded by the patch (hooks 17 and 18).

    mtl.py convert [--out FILE]     SCRENS1.BIN screens 0-39 -> LEVELS.MTL (default build/LEVELS.MTL)
    mtl.py dump FILE [LEVEL...]     levels of an .MTL file as JSON
"""
from __future__ import annotations

import argparse
import json
import struct
import sys
from dataclasses import asdict, dataclass, field
from pathlib import Path

MAGIC, VERSION = b"MTLV", 1
HEADER = struct.Struct(">4sHH")             # magic, version, level count; then u32 offsets
LEVEL_HEAD = struct.Struct(">BBH16shhBB32s16H")   # 90 bytes
ENEMY = struct.Struct(">12H")               # 24 bytes, the original record layout
ENEMY_COORDS = (0, 1, 8, 9, 10, 11)         # words in world pixels: x, y, box xmin, xmax, ymin, ymax
ORIGIN = 0x400                              # the game's coordinates are world pixels + $400
FLAG_SCROLL = 1
MAX_W, MAX_H = 64, 48
MAX_ENEMIES = 15                            # object slots 1..15 (the patch's obj_table, MAX_ENEMIES)
FILE_MAX = 65536                            # the patch's load buffer (LVL_MAX in mt_patch.s)
N_CAMPAIGN = 40                             # original screens 0-39 (39 is played first)
SCREEN = 512


def s16(v: int) -> int:
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def unbias(v: int) -> int:
    """Game word -> signed world pixels (enemies may start or patrol off the edges)."""
    return s16(v - ORIGIN)


@dataclass
class Level:
    width: int = 16
    height: int = 12
    flags: int = 0
    name: str = ""
    start_x: int = 0
    start_y: int = 0
    start_flags: int = 0
    slots: list[int] = field(default_factory=lambda: [0] * 32)
    palette: list[int] = field(default_factory=lambda: [0] * 16)
    cells: list[int] = field(default_factory=list)
    enemies: list[list[int]] = field(default_factory=list)   # 12 words each, coordinates unbiased

    def check(self) -> None:
        assert 1 <= self.width <= MAX_W and 1 <= self.height <= MAX_H, "size"
        assert len(self.cells) == self.width * self.height, "cells"
        assert all(0 <= c <= 0x3F for c in self.cells), "cell byte: slot bits 0-4, alignment bit 5"
        assert len(self.slots) == 32 and len(self.palette) == 16, "slots/palette"
        assert len(self.enemies) <= MAX_ENEMIES, "enemies"
        assert len(self.name.encode("ascii")) <= 16, "name"
        assert -16 <= self.start_x < self.width * 16 and -16 <= self.start_y < self.height * 16, "start"


def encode_level(lv: Level) -> bytes:
    lv.check()
    out = bytearray(LEVEL_HEAD.pack(lv.width, lv.height, lv.flags, lv.name.encode("ascii"),
                                    lv.start_x, lv.start_y, lv.start_flags, len(lv.enemies),
                                    bytes(lv.slots), *lv.palette))
    out += bytes(lv.cells)
    if len(out) & 1:
        out.append(0)
    for e in lv.enemies:
        w = list(e)
        for i in ENEMY_COORDS:
            w[i] &= 0xFFFF
        out += ENEMY.pack(*w)
    return bytes(out)


def encode(levels: list[Level]) -> bytes:
    bodies = [encode_level(lv) for lv in levels]
    pos = HEADER.size + 4 * len(levels)
    offsets = []
    for b in bodies:
        offsets.append(pos)
        pos += len(b)
    data = HEADER.pack(MAGIC, VERSION, len(levels)) + struct.pack(f">{len(levels)}I", *offsets) + b"".join(bodies)
    assert len(data) <= FILE_MAX, f"level file {len(data)} B > {FILE_MAX} B load buffer"
    return data


def decode(data: bytes) -> list[Level]:
    magic, version, count = HEADER.unpack_from(data)
    assert magic == MAGIC and version == VERSION, "not a version 1 MTLV file"
    levels = []
    for off in struct.unpack_from(f">{count}I", data, HEADER.size):
        w, h, flags, name, sx, sy, sflags, n, slots, *pal = LEVEL_HEAD.unpack_from(data, off)
        p = off + LEVEL_HEAD.size
        cells = list(data[p:p + w * h])
        p = (p + w * h + 1) & ~1
        enemies = []
        for i in range(n):
            e = list(ENEMY.unpack_from(data, p + ENEMY.size * i))
            for k in ENEMY_COORDS:
                e[k] = s16(e[k])
            enemies.append(e)
        levels.append(Level(w, h, flags, name.rstrip(b"\0").decode("ascii"), sx, sy, sflags,
                            list(slots), list(pal), cells, enemies))
    return levels


def from_screen(rec: bytes, number: int) -> Level:
    """One 512-byte SCRENS1.BIN record as a 16x12 level."""
    sx, sy = struct.unpack_from(">HH", rec, 0x40)
    count = rec[0x105]
    enemies = []
    for i in range(count):
        e = list(ENEMY.unpack_from(rec, 0x106 + ENEMY.size * i))
        for k in ENEMY_COORDS:
            e[k] = unbias(e[k])
        enemies.append(e)
    return Level(16, 12, 0, f"SCREEN {number}", unbias(sx), unbias(sy), rec[0x44],
                 list(rec[0:32]), list(struct.unpack_from(">16H", rec, 0x20)), list(rec[0x45:0x105]), enemies)


def convert(screens: bytes) -> bytes:
    return encode([from_screen(screens[n * SCREEN:(n + 1) * SCREEN], n) for n in range(N_CAMPAIGN)])


def convert_lost(screns1: bytes, screns2: bytes) -> list[Level]:
    """Extract truly unique playable differing levels from SCRENS2.BIN (vs all 40 SCRENS1.BIN)."""
    s1_cells = [screns1[i * SCREEN + 0x45:i * SCREEN + 0x105] for i in range(N_CAMPAIGN)]
    seen_cells: set[bytes] = set()
    candidates: list[tuple[int, int, Level]] = []
    for n in range(N_CAMPAIGN - 1, -1, -1):
        r2 = screns2[n * SCREEN:(n + 1) * SCREEN]
        r2_cells = r2[0x45:0x105]
        min_diff = min(sum(a != b for a, b in zip(r2_cells, c1)) for c1 in s1_cells)
        if min_diff < 5 or r2_cells in seen_cells:
            continue
        lv = from_screen(r2, n)
        exits = sum(1 for c in lv.cells if (c & 0x1F) == 6)
        cheese = sum(1 for c in lv.cells if (c & 0x1F) == 15)
        if exits < 1 or cheese < 2 or lv.slots[6] != 0:
            continue
        seen_cells.add(r2_cells)
        lv.check()
        candidates.append((min_diff, n, lv))
    candidates.sort(key=lambda t: (-t[0], -t[1]))
    levels: list[Level] = []
    for idx, (_diff, n, lv) in enumerate(candidates, 1):
        lv.name = f"LOST {idx:02d} (S{n:02d})"
        levels.append(lv)
    return levels


def tiled(lv: Level, nx: int, ny: int, max_enemies: int = 0) -> Level:
    """Test level: a 16x12 level repeated nx x ny times, scrolling; one exit (the first copy's).
    The enemies are copied into the other screens up to max_enemies (default: the level's own)."""
    w, h = lv.width * nx, lv.height * ny
    cells = [0] * (w * h)
    for ty in range(ny):
        for tx in range(nx):
            for r in range(lv.height):
                for c in range(lv.width):
                    v = lv.cells[r * lv.width + c]
                    if (tx or ty) and v & 0x1F == 6:
                        v = 0
                    cells[(ty * lv.height + r) * w + tx * lv.width + c] = v
    enemies = []
    for k in range(nx * ny):
        dx, dy = (k % nx) * lv.width * 16, (k // nx) * lv.height * 16
        for e in lv.enemies:
            if len(enemies) < (max_enemies or len(lv.enemies)):
                e = list(e)
                for i in (0, 8, 9):
                    e[i] += dx
                for i in (1, 10, 11):
                    e[i] += dy
                enemies.append(e)
    return Level(w, h, FLAG_SCROLL, f"{lv.name[:10]} {nx}X{ny}", lv.start_x, lv.start_y, lv.start_flags,
                 list(lv.slots), list(lv.palette), cells, enemies)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("convert")
    c.add_argument("--out", type=Path, default=Path(__file__).resolve().parent.parent / "build" / "LEVELS.MTL")
    d = sub.add_parser("dump")
    d.add_argument("file", type=Path)
    d.add_argument("levels", nargs="*", type=int)
    t = sub.add_parser("scrolltest", help="the original levels with level N (played first: 39) "
                                          "replaced by itself tiled NX x NY, scrolling")
    t.add_argument("out", type=Path)
    t.add_argument("--level", type=int, default=39)
    t.add_argument("--nx", type=int, default=2)
    t.add_argument("--ny", type=int, default=2)
    t.add_argument("--enemies", type=int, default=0,
                   help=f"copy the enemies into the other screens, up to this many (max {MAX_ENEMIES})")
    l = sub.add_parser("lost", help="extract Lost Levels pack from [a] disk SCRENS2.BIN")
    l.add_argument("--out", type=Path, default=Path(__file__).resolve().parent.parent / "build" / "LOSTLVLS.MTL")
    a = ap.parse_args()
    if a.cmd == "convert":
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        from build_mousetrap import extract
        data = convert((extract() / "SCRENS1.BIN").read_bytes())
        a.out.parent.mkdir(parents=True, exist_ok=True)
        a.out.write_bytes(data)
        print(f"wrote {a.out}: {N_CAMPAIGN} levels, {len(data)} B")
    elif a.cmd == "lost":
        import os, subprocess, tempfile
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        from build_mousetrap import GAME_DIR, extract
        orig_a = GAME_DIR / "originals" / "Mouse Trap (1987)(Micro Value)[a].st"
        with tempfile.TemporaryDirectory() as td:
            subprocess.run(["mcopy", "-i", str(orig_a), "::SCRENS2.BIN", td],
                           env={**os.environ, "MTOOLS_SKIP_CHECK": "1"}, check=True)
            s2 = (Path(td) / "SCRENS2.BIN").read_bytes()
        s1 = (extract() / "SCRENS1.BIN").read_bytes()
        levels = convert_lost(s1, s2)
        data = encode(levels)
        a.out.parent.mkdir(parents=True, exist_ok=True)
        a.out.write_bytes(data)
        print(f"wrote {a.out}: {len(levels)} lost levels, {len(data)} B")
    elif a.cmd == "scrolltest":
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        from build_mousetrap import extract
        levels = decode(convert((extract() / "SCRENS1.BIN").read_bytes()))
        levels[a.level] = tiled(levels[a.level], a.nx, a.ny, min(a.enemies, MAX_ENEMIES))
        a.out.write_bytes(encode(levels))
        print(f"wrote {a.out}: level {a.level} = {levels[a.level].width}x{levels[a.level].height}")
    else:
        levels = decode(a.file.read_bytes())
        pick = a.levels or range(len(levels))
        json.dump({n: asdict(levels[n]) for n in pick}, sys.stdout, indent=1)
        print()


if __name__ == "__main__":
    main()
