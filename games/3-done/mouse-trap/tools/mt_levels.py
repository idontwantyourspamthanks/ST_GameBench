#!/usr/bin/env python3
"""Decode and render Mouse Trap levels (SCRENS1.BIN). Format: work/notes/LEVEL_FORMAT.md.

    mt_levels.py dump [SCREEN...]                  levels as JSON (all 48 if none given)
    mt_levels.py render [SCREEN...] [--out DIR]    one PNG per screen + atlas.png (default work/levels/)
        --plain    tiles only (no enemies, boxes or start marker): comparable with a Hatari screenshot
    mt_levels.py compare SCREEN SHOT.png           share of matching pixels between a plain render and a
                                                   Hatari ST screenshot (832x588, picture at 96,58)

Screens 39..0 are the campaign in play order; 40 is the title/demo screen.
"""
from __future__ import annotations

import argparse
import json
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_mousetrap import extract  # noqa: E402

GAME_DIR = Path(__file__).resolve().parent.parent
N_SCREENS, REC = 48, 512
TILE_BASE = 91                     # tile t = 16x16 cell 91+t of MCHARS.PI1 (row-major, 20 per row)
ORIGIN = 0x400                     # world coordinates are pixels + $400
FRAME_TABLE, N_FRAMES = 0x2876, 191        # TEXT offsets in MOUSE.PRG: 10 B per frame (w-1, h-1, ?, x, y)
TYPE_TABLE, N_TYPES = 0x2792, 56            # 4 B per enemy type: first frame, last frame
SHEET_STARTS = (0, 47, 105, 138)           # first frame cut from MON1..MON4 ($26bc)
SLOT_ROLE = {0: "empty", 1: "open exit (graphic)", 6: "closed exit", 7: "spring", 9: "crumbling platform",
             15: "cheese"}
ENEMY_FLAGS = {0: "wrap_x", 1: "wrap_y", 2: "flip_on_x_bounce", 3: "rideable", 4: "faller"}


def slot_role(slot: int) -> str:
    if slot in SLOT_ROLE:
        return SLOT_ROLE[slot]
    return "wall" if slot & 4 else "platform"


def s8(b: int) -> int:
    return b - 256 if b > 127 else b


def decode(rec: bytes) -> dict:
    slots = list(rec[0:32])
    pal = list(struct.unpack(">16H", rec[32:64]))
    sx, sy = struct.unpack(">HH", rec[64:68])
    cells = list(rec[69:69 + 192])
    count = rec[261]
    enemies = []
    for i in range(min(count, 10)):
        w = struct.unpack(">12H", rec[262 + 24 * i:286 + 24 * i])
        enemies.append({
            "x": w[0] - ORIGIN, "y": w[1] - ORIGIN, "draw_mode": w[2], "anim_delay": w[3], "restore_mode": w[4],
            "type": w[5] >> 8, "flags": [n for b, n in ENEMY_FLAGS.items() if w[5] & (1 << b)],
            "flag_bits": w[5] & 0xFF,
            "dx": s8(w[6] >> 8), "x_rate": w[6] & 0xFF, "dy": s8(w[7] >> 8), "y_rate": w[7] & 0xFF,
            "box": [w[8] - ORIGIN, w[9] - ORIGIN, w[10] - ORIGIN, w[11] - ORIGIN],
        })
    return {"slots": [{"slot": s, "tile": t, "role": slot_role(s)} for s, t in enumerate(slots)],
            "palette": [f"{p:03x}" for p in pal],
            "start": {"x": sx - ORIGIN, "y": sy - ORIGIN, "flags": rec[68]},
            "map": [cells[r * 16:r * 16 + 16] for r in range(12)],
            "cheese": sum(1 for c in cells if c & 0x1F == 15),
            "enemies": enemies}


def sprite_tables(prg: Path) -> tuple[list[tuple[int, ...]], list[tuple[int, int]]]:
    text = prg.read_bytes()[28:]
    frames = [struct.unpack_from(">5H", text, FRAME_TABLE + 10 * k) for k in range(N_FRAMES)]
    types = [struct.unpack_from(">2H", text, TYPE_TABLE + 4 * k) for k in range(N_TYPES)]
    return frames, types


def pi1(path: Path) -> np.ndarray:
    """PI1 picture as a 200x320 array of palette indices."""
    w = np.frombuffer(path.read_bytes()[34:34 + 32000], dtype=">u2").reshape(200, 20, 4)
    out = np.zeros((200, 320), np.uint8)
    for b in range(16):
        bits = (w >> (15 - b)) & 1
        out[:, b::16] = bits[:, :, 0] | (bits[:, :, 1] << 1) | (bits[:, :, 2] << 2) | (bits[:, :, 3] << 3)
    return out


def rgb(pal: list[int]) -> np.ndarray:
    return np.array([[((p >> s) & 7) * 255 // 7 for s in (8, 4, 0)] for p in pal], np.uint8)


class Assets:
    def __init__(self, auto: Path):
        self.chars = pi1(auto / "MCHARS.PI1")
        self.mons = [pi1(auto / f"MON{i}.PI1") for i in range(1, 5)]
        self.screens = (auto / "SCRENS1.BIN").read_bytes()
        self.frames, self.types = sprite_tables(auto / "MOUSE.PRG")

    def level(self, n: int) -> dict:
        return decode(self.screens[n * REC:(n + 1) * REC])

    def frame(self, k: int) -> np.ndarray:
        """Sprite frame k as palette indices (0 = transparent)."""
        sheet = sum(1 for s in SHEET_STARTS[1:] if k >= s)
        w1, h1, _, x, y = self.frames[k]
        return self.mons[sheet][y:y + h1 + 1, x:x + w1 + 1]


def render(a: Assets, n: int, plain: bool = False) -> Image.Image:
    lv = a.level(n)
    slots = [s["tile"] for s in lv["slots"]]
    buf = np.zeros((200, 256), np.uint8)
    for i, c in enumerate(sum(lv["map"], [])):
        s = c & 0x1F
        if not s:
            continue
        t = slots[s] + TILE_BASE
        tx, ty = (t % 20) * 16, (t // 20) * 16
        x, y = (i & 15) * 16, (i & 0xF0) + (0 if c & 0x20 else 8)
        h = min(16, 200 - y)
        buf[y:y + h, x:x + 16] = a.chars[ty:ty + h, tx:tx + 16]
    if not plain:
        for e in lv["enemies"]:
            spr = a.frame(a.types[e["type"]][0])
            x, y = e["x"], e["y"]
            sub = buf[max(y, 0):max(y + spr.shape[0], 0), max(x, 0):max(x + spr.shape[1], 0)]
            src = spr[max(-y, 0):max(-y, 0) + sub.shape[0], max(-x, 0):max(-x, 0) + sub.shape[1]]
            np.copyto(sub, src, where=src != 0)
    img = Image.fromarray(rgb([int(p, 16) for p in lv["palette"]])[buf])
    if not plain:
        d = ImageDraw.Draw(img)
        for e in lv["enemies"]:
            x0, x1, y0, y1 = e["box"]
            d.rectangle((x0, y0, x1 + 15, y1 + 15), outline=(255, 64, 64))
        s = lv["start"]
        d.rectangle((s["x"], s["y"], s["x"] + 15, s["y"] + 23), outline=(255, 255, 255))
    return img


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("dump")
    p.add_argument("screens", type=int, nargs="*")
    p = sub.add_parser("render")
    p.add_argument("screens", type=int, nargs="*")
    p.add_argument("--out", type=Path, default=GAME_DIR / "work" / "levels")
    p.add_argument("--plain", action="store_true")
    p = sub.add_parser("compare")
    p.add_argument("screen", type=int)
    p.add_argument("shot", type=Path)
    args = ap.parse_args()
    a = Assets(extract())

    if args.cmd == "dump":
        print(json.dumps({n: a.level(n) for n in (args.screens or range(N_SCREENS))}, indent=1))
    elif args.cmd == "render":
        args.out.mkdir(parents=True, exist_ok=True)
        imgs = []
        for n in args.screens or range(N_SCREENS):
            img = render(a, n, args.plain)
            img.save(args.out / f"screen{n:02d}.png")
            imgs.append(img)
        cols = 8
        atlas = Image.new("RGB", (cols * 260, ((len(imgs) + cols - 1) // cols) * 204), (40, 40, 40))
        for i, img in enumerate(imgs):
            atlas.paste(img, ((i % cols) * 260, (i // cols) * 204))
        atlas.save(args.out / "atlas.png")
        print(f"rendered {len(imgs)} screens to {args.out}")
    else:
        mine = np.asarray(render(a, args.screen, plain=True), int)
        shot = Image.open(args.shot).convert("RGB").crop((96, 58, 96 + 512, 58 + 400)).resize((256, 200), Image.NEAREST)
        diff = np.abs(mine - np.asarray(shot, int)).sum(axis=2)
        print(f"screen {args.screen}: {(diff < 40).mean() * 100:.1f}% of pixels match")


if __name__ == "__main__":
    main()
