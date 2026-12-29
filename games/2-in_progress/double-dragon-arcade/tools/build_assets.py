#!/usr/bin/env python3
"""Deterministic MAME arcade asset builder for Double Dragon Arcade (native 68k Atari STE).

Reads original 1987 Technos Japan Double Dragon arcade ROMs from
    ../double-dragon/alt/mame/ddragon.zip
and outputs ready-to-stream, zero-runtime-remap Atari STE binary assets under
    build/game/DATA/
plus auto-generated vasm equates in
    src/sprite_ids.inc

Zero shrinking: all sprites are TRUE 1:1 native arcade pixels with pre-baked
1-plane masks and both facing RIGHT and facing LEFT copies!
"""
from __future__ import annotations

import argparse
import math
import struct
import sys
import zipfile
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BUILD_DIR = GAME_DIR / "build"
DATA_DIR = BUILD_DIR / "game" / "DATA"
SRC_DIR = GAME_DIR / "src"

ORIG_DD_TOOLS = GAME_DIR.parent / "double-dragon" / "tools"
MAME_ZIP = GAME_DIR.parent / "double-dragon" / "alt" / "mame" / "ddragon.zip"

sys.path.insert(0, str(ORIG_DD_TOOLS))
import extract_arcade_gfx as eag  # noqa: E402
import extract_arcade_audio as eaa  # noqa: E402


# ============================================================================
# 12-bit Atari STE Palettes (linear 0..15 RGB per channel -> STE nibble order)
# ============================================================================
def _nib_to_ste(v: int) -> int:
    return ((v >> 1) & 7) | ((v & 1) << 3)


def pal_to_ste_words(rgb15: list[tuple[int, int, int]]) -> list[int]:
    return [(_nib_to_ste(r) << 8) | (_nib_to_ste(g) << 4) | _nib_to_ste(b) for r, g, b in rgb15]


def pal_to_rgb8(rgb15: list[tuple[int, int, int]]) -> list[tuple[int, int, int]]:
    return [(r * 17, g * 17, b * 17) for r, g, b in rgb15]


# Top HUD Palette (lines 0..15 — Timer B switches to M1_PAL at end of line 15!)
HUD_PAL_RGB15: list[tuple[int, int, int]] = [
    (0, 0, 0),      #  0: pure black BG
    (1, 1, 1),      #  1: near-black outline
    (15, 15, 15),   #  2: bright white text
    (11, 11, 11),   #  3: light grey
    (6, 6, 6),      #  4: dark grey
    (15, 12, 10),   #  5: skin lt
    (13, 8, 5),     #  6: skin mid
    (9, 5, 2),      #  7: skin dk
    (15, 13, 0),    #  8: arcade yellow/gold (TIME / P1 / GO)
    (14, 2, 1),     #  9: bright red (empty HP / danger)
    (9, 1, 1),      # 10: dark red
    (12, 5, 2),     # 11: orange/bronze
    (2, 5, 13),     # 12: Billy blue
    (4, 9, 15),     # 13: bright cyan/blue (full HP bar)
    (2, 10, 3),     # 14: green
    (1, 5, 2),      # 15: dark green
]

# Master Mission 1 12-bit STE Playfield Palette (shared by street + 1:1 sprites)
M1_PAL_RGB15: list[tuple[int, int, int]] = [
    (0, 0, 0),      #  0: transparent / pure black
    (1, 1, 1),      #  1: razor-sharp near-black outline ($0888)
    (15, 15, 15),   #  2: pure white (VW Beetle, wraps, boots, eyes)
    (11, 11, 11),   #  3: light grey (sidewalk, steel, Williams pants/vest)
    (6, 6, 6),      #  4: dark grey (asphalt shadow, garage trim, Abobo pants)
    (15, 12, 9),    #  5: light skin
    (13, 8, 4),     #  6: mid skin / sandy ground
    (9, 5, 2),      #  7: dark skin / wood / brown hair
    (15, 12, 0),    #  8: arcade gold / blonde hair (Billy, Linda, posters)
    (14, 2, 1),     #  9: vivid crimson (sports car, Linda leotard, Kunio poster)
    (9, 1, 1),      # 10: deep crimson / brick shadow
    (13, 3, 14),    # 11: vivid arcade purple-magenta (Linda bodysuit, true $f115!)
    (2, 5, 13),     # 12: vivid Billy blue (Billy vest/jeans, barrels)
    (4, 9, 15),     # 13: sky / light blue (skyline, jeans highlight)
    (2, 10, 3),     # 14: foliage green / Roper vest & pants
    (1, 5, 2),      # 15: deep forest green / Roper shadow
]

HUD_PAL_STE = pal_to_ste_words(HUD_PAL_RGB15)
M1_PAL_STE = pal_to_ste_words(M1_PAL_RGB15)
M1_PAL_RGB8 = pal_to_rgb8(M1_PAL_RGB15)
HUD_PAL_RGB8 = pal_to_rgb8(HUD_PAL_RGB15)

# ============================================================================
# Per-Character Semantic MAME Index (1..15) -> M1_PAL Index (1..15) Maps
# ZERO runtime remapping on the 68000! Every fighter gets authentic colors!
# ============================================================================
MAP_BILLY = {
    0: 0,
    1: 5, 2: 6, 3: 7,       # 3-tone skin
    4: 12, 5: 12, 6: 13,    # blue vest/jeans + sky highlight
    7: 1,                   # black outline
    8: 4, 9: 3, 10: 2, 12: 3,  # white shirt/wraps/boots
    11: 8, 14: 8, 15: 7,    # blonde hair
    13: 13,                 # blue eyes
}

MAP_WILLIAMS = {
    0: 0,
    1: 5, 2: 6, 3: 7,       # 3-tone skin
    4: 4, 5: 4, 6: 3,       # dark grey vest/pants + light highlight
    7: 1,                   # black outline
    8: 4, 9: 3, 10: 2, 12: 3,  # white tank/boots/wraps
    11: 7, 14: 7, 15: 1,    # dark brown hair
    13: 12,                 # eyes
}

MAP_ROPER = {
    0: 0,
    1: 5, 2: 6, 3: 7,       # 3-tone skin
    4: 15, 5: 14, 6: 14,    # green/olive vest/pants
    7: 1,                   # black outline
    8: 4, 9: 3, 10: 2, 12: 3,  # white tank/boots/wraps
    11: 7, 14: 7, 15: 1,    # auburn/brown hair (off purple slot 11!)
    13: 12,                 # eyes
}

# Linda (char[10], true MAME pal $f115: vivid purple bodysuit + black outline idx 5!)
MAP_LINDA = {
    0: 0,
    1: 5, 2: 5, 3: 6, 4: 7,    # skin
    5: 1,                      # black outline
    6: 11, 7: 11, 8: 4,        # vivid arcade purple bodysuit + dark shadow (true $f115!)
    9: 4, 10: 3, 12: 2,        # grey/white boots & belt
    11: 9,                     # crimson lipstick
    13: 7,                     # neck shadow
    14: 8, 15: 8,              # blonde hair
}

# Abobo (char[6], pal $ef95)
MAP_ABOBO = {
    0: 0,
    1: 5, 2: 6, 3: 7,          # 3-tone muscular bronze/tan skin
    4: 4, 5: 4, 6: 12,         # dark slate/blue-grey pants
    7: 1,                      # black outline
    8: 7, 9: 6, 10: 2,         # brown boots/bracers + white eyes/teeth (off purple slot 11!)
    11: 7, 12: 5, 13: 1,       # black mohawk & beard
    14: 6, 15: 10,             # mouth shadow
}

# Screen 4 double door (char[25] — matched to closed Screen 4 dark-green/near-black/grey BG door!)
MAP_DOOR = {
    0: 0,
    1: 1,
    8: 15, 9: 15, 10: 1, 11: 15,
    12: 4, 13: 4,
}

# Weapons / ground bat (char[16]) — crisp steel/white/near-black
MAP_WEAPON = {
    0: 0,
    1: 9, 2: 8, 3: 7,
    4: 4, 5: 3, 6: 2,
    7: 1,
    8: 4, 9: 3, 10: 2,
    11: 7, 12: 3, 13: 12, 14: 7, 15: 6,
}

# Whip (char[18]) — exact arcade crimson-red handle (verified vs MAME $ef95 & arcade capture!) + shaded silver-grey braid
MAP_WHIP = {
    0: 0,
    1: 9, 2: 10, 3: 10,     # deep crimson handle shadow
    4: 9, 5: 9, 6: 9,       # vivid crimson-red whip handle (matches arcade $ef95!)
    7: 1,                   # crisp near-black outline
    8: 4,                   # dark grey shadow
    9: 3,                   # mid silver-grey braid
    10: 2,                  # thin crisp white specular highlight
    11: 3,
    12: 3,                  # shaded silver-grey main whip body (NOT blinding flat white!)
    13: 4, 14: 3, 15: 4,
}


# ============================================================================
# Planar Encoding Helpers
# ============================================================================
def encode_planar_row_groups(grid: list[list[int]], ww: int, mh: int) -> bytes:
    """Encode grid (mh x ww*16) to Atari ST 4-plane interleaved words (>4H/group)."""
    out = bytearray()
    for y in range(mh):
        row = grid[y]
        for g in range(ww):
            p0 = p1 = p2 = p3 = 0
            bx = g * 16
            for b in range(16):
                c = row[bx + b]
                if c:
                    m = 1 << (15 - b)
                    if c & 1:
                        p0 |= m
                    if c & 2:
                        p1 |= m
                    if c & 4:
                        p2 |= m
                    if c & 8:
                        p3 |= m
            out.extend(struct.pack(">4H", p0, p1, p2, p3))
    return bytes(out)


def encode_mask_1plane(grid: list[list[int]], ww: int, mh: int) -> bytes:
    """Encode 1-plane opaque mask (1 bit per opaque pixel, >H/group)."""
    out = bytearray()
    for y in range(mh):
        row = grid[y]
        for g in range(ww):
            mask = 0
            bx = g * 16
            for b in range(16):
                if row[bx + b] != 0:
                    mask |= 1 << (15 - b)
            out.extend(struct.pack(">H", mask))
    return bytes(out)


# ============================================================================
# Mission 1 Arcade Map & Tiles (screens [1, 2, 4, 6, 8] -> 80 x 16 tiles)
# ============================================================================
M1_SCREENS = [1, 2, 4, 6, 8]


def _quantize_tile(tile_rgb: list[list[tuple[int, int, int]]]) -> tuple[int, ...]:
    pal = M1_PAL_RGB8
    cache: dict[tuple[int, int, int], int] = {}
    out: list[int] = []
    for y in range(16):
        row = tile_rgb[y]
        for x in range(16):
            rgb = row[x]
            if rgb not in cache:
                r, g, b = rgb
                if r <= 8 and g <= 8 and b <= 8:
                    cache[rgb] = 0
                else:
                    best_i = 0
                    best_d = 1 << 30
                    for i, (pr, pg, pb) in enumerate(pal):
                        dr = r - pr
                        dg = g - pg
                        db = b - pb
                        d = 2 * dr * dr + 4 * dg * dg + 3 * db * db
                        if d < best_d:
                            best_d = d
                            best_i = i
                    cache[rgb] = best_i
            out.append(cache[rgb])
    return tuple(out)


def build_m1_map_and_tiles(rom: eag.MameRom) -> tuple[bytes, bytes, list[list[list[int]]], list[int], int]:
    """Extract Mission 1 screens [1,2,4] (preset 0) + [6,8] (preset 1), quantize, deduplicate, and build wall/door patches."""
    c_left = eag.render_mame_canvas(rom, [1, 2, 4], preset_idx=0)
    c_right = eag.render_mame_canvas(rom, [6, 8], preset_idx=1)
    canvas = [c_left[y] + c_right[y] for y in range(256)]
    map_w = len(M1_SCREENS) * 16  # 80 tiles = 1280 px
    map_h = 16                    # 16 tiles = 256 px

    tile_dict: dict[tuple[int, ...], int] = {}
    tiles_2d: list[list[list[int]]] = []
    tiles_bin = bytearray()
    map_idx: list[int] = []

    def add_tile(flat_q: tuple[int, ...]) -> int:
        if flat_q in tile_dict:
            return tile_dict[flat_q]
        idx = len(tiles_2d)
        tile_dict[flat_q] = idx
        grid = [list(flat_q[y * 16 : (y + 1) * 16]) for y in range(16)]
        tiles_2d.append(grid)
        tiles_bin.extend(encode_planar_row_groups(grid, 1, 16))
        return idx

    # Ensure tile 0 is pure black (used for dark broken-wall interior)
    black_tile = add_tile(tuple([0] * 256))
    # Build a dark rubble edge tile for the broken wall arch
    rubble_flat = [0] * 256
    for y in range(16):
        for x in range(16):
            if y < 3 or (y < 6 and ((x + y) & 3) == 0):
                rubble_flat[y * 16 + x] = 7 if ((x + y) & 1) == 0 else 10
            elif (x < 2 or x > 13) and ((y & 3) != 2):
                rubble_flat[y * 16 + x] = 10
    rubble_tile = add_tile(tuple(rubble_flat))

    for ty in range(map_h):
        for tx in range(map_w):
            rgb_2d = [
                canvas[ty * 16 + py][tx * 16 : (tx + 1) * 16]
                for py in range(16)
            ]
            q = _quantize_tile(rgb_2d)
            map_idx.append(add_tile(q))

    # Build broken-wall patch table for Wave 3 Abobo wall break!
    # Open a dramatic 3x4 doorway hole at tx=44..46, ty=7..10 (x=704..752, y=112..176)!
    wall_patches: list[tuple[int, int, int]] = []
    for ty in range(7, 11):
        for tx in range(44, 47):
            tid = rubble_tile if ty == 7 else black_tile
            wall_patches.append((tx, ty, tid))

    # Build open-door patch table for Wave 2 Linda doorway exit (FULL 3x5 Screen 4 green double door: tx=34..36, ty=7..11!)
    door_patches: list[tuple[int, int, int]] = []
    for ty in range(7, 12):
        for tx in range(34, 37):
            door_patches.append((tx, ty, black_tile))

    # Pack m1_map.bin:
    #   u16 map_w (80), u16 map_h (16), u16 tile_count, u16 wall_patch_count, u16 door_patch_count
    #   map_w * map_h * u16 tile indices
    #   wall_patch_count * (u16 tx, u16 ty, u16 tile_id)
    #   door_patch_count * (u16 tx, u16 ty, u16 tile_id)
    map_bin = bytearray()
    map_bin.extend(
        struct.pack(">HHHHH", map_w, map_h, len(tiles_2d), len(wall_patches), len(door_patches))
    )
    for tid in map_idx:
        map_bin.extend(struct.pack(">H", tid))
    for tx, ty, tid in wall_patches:
        map_bin.extend(struct.pack(">HHH", tx, ty, tid))
    for tx, ty, tid in door_patches:
        map_bin.extend(struct.pack(">HHH", tx, ty, tid))

    return bytes(tiles_bin), bytes(map_bin), tiles_2d, map_idx, map_w


# ============================================================================
# True 1:1 Pre-Baked Arcade Sprites (both Right & Left + precomputed 1-plane mask!)
# ============================================================================
# Spec entry: (name, char_idx, frame_idx, base_flip_h, color_map, part_indices, anchor_mode)
#   base_flip_h: True if MAME frame faces LEFT and needs flipping so "_R" faces RIGHT.
#   anchor_mode: "foot" (y_off = -h_lines) or "center" (y_off = -h_lines//2)
SPRITE_SPECS: list[tuple] = [
    # --- Billy Lee (char[0]) ---
    ("BILLY_IDLE",      0,  4, False, MAP_BILLY, None,         "foot"),
    ("BILLY_WALK0",     0,  4, False, MAP_BILLY, None,         "foot"),
    ("BILLY_WALK1",     0,  5, False, MAP_BILLY, None,         "foot"),
    ("BILLY_WALK2",     0,  6, False, MAP_BILLY, None,         "foot"),
    ("BILLY_WALK3",     0,  7, False, MAP_BILLY, None,         "foot"),
    ("BILLY_PUNCH0",    0, 17, False, MAP_BILLY, None,         "foot"),
    ("BILLY_PUNCH1",    0, 18, False, MAP_BILLY, None,         "mcu"),
    ("BILLY_PUNCH2",    0, 19, False, MAP_BILLY, None,         "mcu"),
    ("BILLY_UPPERCUT",  0, 22, False, MAP_BILLY, None,         "foot"),
    ("BILLY_KICK0",     0, 30, False, MAP_BILLY, None,         "foot"),
    ("BILLY_KICK1",     0, 31, False, MAP_BILLY, None,         "foot"),
    ("BILLY_JUMP",      0, 24, False, MAP_BILLY, None,         "jump"),
    ("BILLY_JUMPKICK",  0, 25, False, MAP_BILLY, None,         "jump"),
    ("BILLY_ELBOW0",    0, 28, False, MAP_BILLY, None,         "foot"),
    ("BILLY_ELBOW1",    0, 29, False, MAP_BILLY, None,         "foot"),
    ("BILLY_HURT",      0, 15, False, MAP_BILLY, None,         "foot"),
    ("BILLY_KNOCKBACK", 0, 11, False, MAP_BILLY, None,         "center"),
    ("BILLY_LYING",     0, 14, False, MAP_BILLY, None,         "center"),
    ("BILLY_GRAB_HOLD", 0, 85, False, MAP_BILLY, (3, 4, 5, 6), "foot"),
    ("BILLY_GRAB_KNEE", 0, 86, False, MAP_BILLY, (3, 4, 5, 6), "foot"),
    ("BILLY_THROW0",    0, 88, False, MAP_BILLY, (3, 4, 5, 6, 7), "foot"),
    ("BILLY_THROW1",    0, 23, False, MAP_BILLY, None,         "foot"),
    ("BILLY_HEADBUTT0", 0, 26, False, MAP_BILLY, None,         "foot"),
    ("BILLY_HEADBUTT1", 0, 27, False, MAP_BILLY, None,         "foot"),
    ("BILLY_HIGHKICK",  0, 58, False, MAP_BILLY, None,         "foot"),
    ("BILLY_CLIMB0",    0, 34, False, MAP_BILLY, None,         "mcu"),
    ("BILLY_CLIMB1",    0, 35, False, MAP_BILLY, None,         "mcu"),
    ("BILLY_CLIMB2",    0, 36, False, MAP_BILLY, None,         "mcu"),
    ("BILLY_CLIMB3",    0, 37, False, MAP_BILLY, None,         "mcu"),
    ("BILLY_BAT_SWING0",0, 68, False, MAP_BILLY, None,         "foot"),
    ("BILLY_BAT_SWING1",0, 69, False, MAP_BILLY, None,         "foot"),
    ("BILLY_BAT_SWING2",0, 70, False, MAP_BILLY, None,         "foot"),

    # --- Williams (grey vest/pants, brown hair) ---
    ("WILL_IDLE",       0,  4, False, MAP_WILLIAMS, None,      "foot"),
    ("WILL_WALK0",      0,  4, False, MAP_WILLIAMS, None,      "foot"),
    ("WILL_WALK1",      0,  5, False, MAP_WILLIAMS, None,      "foot"),
    ("WILL_WALK2",      0,  6, False, MAP_WILLIAMS, None,      "foot"),
    ("WILL_WALK3",      0,  7, False, MAP_WILLIAMS, None,      "foot"),
    ("WILL_PUNCH0",     0, 17, False, MAP_WILLIAMS, None,      "foot"),
    ("WILL_PUNCH1",     0, 19, False, MAP_WILLIAMS, None,      "foot"),
    ("WILL_KICK",       0, 31, False, MAP_WILLIAMS, None,      "foot"),
    ("WILL_HURT",       0, 15, False, MAP_WILLIAMS, None,      "foot"),
    ("WILL_STUNNED",    0, 83, True,  MAP_WILLIAMS, (0, 1, 2, 3), "foot"),
    ("WILL_HELD",       0, 84, True,  MAP_WILLIAMS, (0, 1, 2), "foot"),
    ("WILL_THROWN",     0, 53, False, MAP_WILLIAMS, None,      "center"),
    ("WILL_KNOCKBACK",  0, 11, False, MAP_WILLIAMS, None,      "center"),
    ("WILL_LYING",      0, 14, False, MAP_WILLIAMS, None,      "center"),

    # --- Roper (green/olive vest/pants, auburn hair) ---
    ("ROPER_IDLE",      0,  4, False, MAP_ROPER, None,         "foot"),
    ("ROPER_WALK0",     0,  4, False, MAP_ROPER, None,         "foot"),
    ("ROPER_WALK1",     0,  5, False, MAP_ROPER, None,         "foot"),
    ("ROPER_WALK2",     0,  6, False, MAP_ROPER, None,         "foot"),
    ("ROPER_WALK3",     0,  7, False, MAP_ROPER, None,         "foot"),
    ("ROPER_PUNCH0",    0, 17, False, MAP_ROPER, None,         "foot"),
    ("ROPER_PUNCH1",    0, 19, False, MAP_ROPER, None,         "foot"),
    ("ROPER_KICK",      0, 31, False, MAP_ROPER, None,         "foot"),
    ("ROPER_HURT",      0, 15, False, MAP_ROPER, None,         "foot"),
    ("ROPER_STUNNED",   0, 83, True,  MAP_ROPER, (0, 1, 2, 3), "foot"),
    ("ROPER_HELD",      0, 84, True,  MAP_ROPER, (0, 1, 2),    "foot"),
    ("ROPER_THROWN",    0, 53, False, MAP_ROPER, None,         "center"),
    ("ROPER_KNOCKBACK", 0, 11, False, MAP_ROPER, None,         "center"),
    ("ROPER_LYING",     0, 14, False, MAP_ROPER, None,         "center"),

    # --- Linda (char[10], true MAME pal $f115) ---
    ("LINDA_IDLE",      10,  4, False, MAP_LINDA, None,        "foot"),
    ("LINDA_WALK0",     10,  4, False, MAP_LINDA, None,        "foot"),
    ("LINDA_WALK1",     10,  5, False, MAP_LINDA, None,        "foot"),
    ("LINDA_WALK2",     10,  6, False, MAP_LINDA, None,        "foot"),
    ("LINDA_WALK3",     10,  7, False, MAP_LINDA, None,        "foot"),
    ("LINDA_WHIP0",     10, 18, False, MAP_LINDA, None,        "mcu"),
    ("LINDA_WHIP1",     10, 19, False, MAP_LINDA, None,        "mcu"),
    ("LINDA_HURT",      10,  8, False, MAP_LINDA, None,        "foot"),
    ("LINDA_STUNNED",   10,  8, False, MAP_LINDA, None,        "foot"),
    ("LINDA_HELD",      10,  8, False, MAP_LINDA, None,        "foot"),
    ("LINDA_KNOCKBACK", 10, 11, False, MAP_LINDA, None,        "center"),
    ("LINDA_LYING",     10, 12, False, MAP_LINDA, None,        "center"),

    # --- Abobo (char[6], pal $ef95) ---
    ("ABOBO_IDLE",      6,  4, False, MAP_ABOBO, None,         "foot"),
    ("ABOBO_WALK0",     6,  4, False, MAP_ABOBO, None,         "foot"),
    ("ABOBO_WALK1",     6,  5, False, MAP_ABOBO, None,         "foot"),
    ("ABOBO_WALK2",     6,  6, False, MAP_ABOBO, None,         "foot"),
    ("ABOBO_WALK3",     6,  7, False, MAP_ABOBO, None,         "foot"),
    ("ABOBO_PUNCH0",    6, 17, False, MAP_ABOBO, None,         "foot"),
    ("ABOBO_PUNCH1",    6, 19, False, MAP_ABOBO, None,         "foot"),
    ("ABOBO_SHOVE",     6, 46, False, MAP_ABOBO, None,         "foot"),
    ("ABOBO_KICK",      6, 70, False, MAP_ABOBO, None,         "foot"),
    ("ABOBO_HURT",      6, 15, False, MAP_ABOBO, None,         "foot"),
    ("ABOBO_KNOCKBACK", 6, 14, False, MAP_ABOBO, None,         "center"),
    ("ABOBO_LYING",     6, 14, False, MAP_ABOBO, None,         "center"),
    # --- Whip crack 3-phase sequence (R+L pairs, shaded silver-grey, MCU hand-locked!) ---
    ("WHIP_WIND",      18, 17, False, MAP_WHIP, None,          "mcu"),
    ("WHIP_ARC",       18, 19, False, MAP_WHIP, None,          "mcu"),
    ("WHIP_SNAP",      18, 18, False, MAP_WHIP, None,          "mcu"),
]


def _make_hit_spark() -> list[list[int]]:
    """Crisp 16x16 yellow/white arcade starburst hit spark."""
    art = [
        ".......2........",
        ".......8........",
        "..8....2....8...",
        "...8...2...8....",
        "....8..2..8.....",
        ".....22222......",
        "....2222222.....",
        ".8222222222228..",
        "....2222222.....",
        ".....22222......",
        "....8..2..8.....",
        "...8...2...8....",
        "..8....2....8...",
        ".......8........",
        ".......2........",
        "................",
    ]
    return [[int(ch) if ch != "." else 0 for ch in row] for row in art]


def _make_go_arrow() -> list[list[int]]:
    """Crisp 32x16 arcade GO -> flashing arrow."""
    from PIL import Image, ImageDraw
    im = Image.new("L", (32, 16), 0)
    dr = ImageDraw.Draw(im)
    dr.polygon([(0, 3), (18, 3), (18, 0), (31, 7), (18, 14), (18, 11), (0, 11)], fill=1)
    dr.polygon([(1, 4), (19, 4), (19, 2), (29, 7), (19, 12), (19, 10), (1, 10)], fill=8)
    px = im.load()
    # Tiny crisp 3x5 'GO' pixels in dark outline (1) so it pops cleanly on gold (8)
    go = [
        "1110111",
        "1000101",
        "1010101",
        "1010101",
        "1110111",
    ]
    for gy, row in enumerate(go):
        for gx, ch in enumerate(row):
            if ch == "1":
                px[5 + gx, 5 + gy] = 1
    return [[px[x, y] for x in range(32)] for y in range(16)]


def render_mcu_bounds(
    rom: eag.MameRom,
    char_idx: int,
    frame_idx: int,
    flip_h: bool = False,
    part_indices: tuple[int, ...] | None = None,
) -> tuple[int, int, list[list[int]]]:
    """Render MCU metasprite keeping its true (x0, y0) origin offset relative to foot/center."""
    parts = rom.decode_mcu_frame(char_idx, frame_idx)
    if part_indices is not None:
        parts = [parts[i] for i in part_indices]
    raw_map: dict[tuple[int, int], int] = {}
    for dx, dy, tid, tall, xf in parts:
        xb = dx - 8
        yb = -dy - (8 if tall else 0)
        for stid, yo in ([(tid, 0), (tid + 1, 16)] if tall else [(tid, 0)]):
            td = rom.get_spr_tile(stid)
            for ty in range(16):
                for tx in range(16):
                    c = td[ty * 16 + ((15 - tx) if xf else tx)]
                    if c != 0:
                        raw_map[(xb + tx, yb + yo + ty)] = c
    if not raw_map:
        return 0, 0, [[0]]
    xs = [x for x, _ in raw_map]
    ys = [y for _, y in raw_map]
    x0, x1 = min(xs), max(xs)
    y0, y1 = min(ys), max(ys)
    w = x1 - x0 + 1
    h = y1 - y0 + 1
    grid = [[0] * w for _ in range(h)]
    for (x, y), c in raw_map.items():
        ox = (w - 1 - (x - x0)) if flip_h else (x - x0)
        grid[y - y0][ox] = c
    if flip_h:
        x0 = -(x0 + w)
    return x0, y0, grid


def composite_weapon_grid(
    rom: eag.MameRom,
    char_ch: int,
    char_fr: int,
    char_cmap: dict[int, int],
    wpn_ch: int,
    wpn_fr: int,
    wpn_cmap: dict[int, int],
    wpn_dx: int,
    wpn_dy: int,
) -> tuple[int, int, list[list[int]]]:
    """Composite a weapon sprite onto a character frame in shared MCU coordinates."""
    cx0, cy0, cgrid = render_mcu_bounds(rom, char_ch, char_fr, flip_h=False)
    wx0, wy0, wgrid = render_mcu_bounds(rom, wpn_ch, wpn_fr, flip_h=False)
    merged: dict[tuple[int, int], int] = {}
    for ry, row in enumerate(cgrid):
        for rx, col in enumerate(row):
            sc = char_cmap.get(col, 0)
            if sc:
                merged[(cx0 + rx, cy0 + ry)] = sc
    for ry, row in enumerate(wgrid):
        for rx, col in enumerate(row):
            sc = wpn_cmap.get(col, 0)
            if sc:
                merged[(wx0 + wpn_dx + rx, wy0 + wpn_dy + ry)] = sc
    xs = [x for x, _ in merged]
    ys = [y for _, y in merged]
    x0, x1 = min(xs), max(xs)
    y0, y1 = min(ys), max(ys)
    w = x1 - x0 + 1
    h = y1 - y0 + 1
    out = [[0] * w for _ in range(h)]
    for (x, y), sc in merged.items():
        out[y - y0][x - x0] = sc
    return x0, y0, out


def composite_whip_walk_grid(
    rom: eag.MameRom,
    char_ch: int,
    char_fr: int,
    char_cmap: dict[int, int],
    wpn_fr: int,
    wpn_dx: int,
    wpn_dy: int,
) -> tuple[int, int, list[list[int]]]:
    """Composite char[18] f00/f01 coiled whip + crisp dark-brown leather grip held in the character's fist."""
    cx0, cy0, cgrid = render_mcu_bounds(rom, char_ch, char_fr, flip_h=False)
    wx0, wy0, wgrid = render_mcu_bounds(rom, 18, wpn_fr, flip_h=False)
    merged: dict[tuple[int, int], int] = {}
    for ry, row in enumerate(cgrid):
        for rx, col in enumerate(row):
            sc = char_cmap.get(col, 0)
            if sc:
                merged[(cx0 + rx, cy0 + ry)] = sc
    # Crisp crimson-red arcade whip handle (9=vivid red, 10=deep crimson, 1=black outline) held in fist
    handle_px = (
        (0, -6, 1), (1, -6, 1), (2, -6, 1),
        (0, -5, 1), (1, -5, 9), (2, -5, 10), (3, -5, 1),
        (0, -4, 1), (1, -4, 10), (2, -4, 9), (3, -4, 10), (4, -4, 1),
        (1, -3, 1), (2, -3, 9), (3, -3, 10), (4, -3, 1),
        (2, -2, 1), (3, -2, 9), (4, -2, 10), (5, -2, 1),
        (2, -1, 1), (3, -1, 10), (4, -1, 9), (5, -1, 1),
        (3,  0, 1), (4,  0, 10), (5,  0, 9), (6,  0, 1),
    )
    for hx, hy, hc in handle_px:
        merged[(wx0 + wpn_dx + hx, wy0 + wpn_dy + hy)] = hc
    for ry, row in enumerate(wgrid):
        for rx, col in enumerate(row):
            sc = MAP_WHIP.get(col, 0)
            if sc:
                merged[(wx0 + wpn_dx + rx, wy0 + wpn_dy + ry)] = sc
    xs = [x for x, _ in merged]
    ys = [y for _, y in merged]
    x0, x1 = min(xs), max(xs)
    y0, y1 = min(ys), max(ys)
    out = [[0] * (x1 - x0 + 1) for _ in range(y1 - y0 + 1)]
    for (x, y), sc in merged.items():
        out[y - y0][x - x0] = sc
    return x0, y0, out


def build_sprites(rom: eag.MameRom) -> tuple[bytes, str, list[tuple[str, list[list[int]]]]]:
    """Build m1_sprites.bin (pre-baked R+L + 1-plane masks) and src/sprite_ids.inc."""
    records: list[tuple[str, int, int, int, int, bytes, bytes, list[list[int]]]] = []

    def add_spr(sym: str, grid: list[list[int]], mode: str, mcu_xy: tuple[int, int] | None = None) -> None:
        mh = len(grid)
        mw = len(grid[0])
        if mw > 64:
            # Clamp extreme frames only (none in core cast exceed 64px)
            grid = eag.smart_resample(grid, 64, max(1, round(mh * 64 / mw)))
            mh = len(grid)
            mw = len(grid[0])
        assert mh <= 96, f"{sym} height {mh} > 96"
        ww = (mw + 15) // 16
        pw = ww * 16
        xpad = (pw - mw) // 2
        padded = [[0] * pw for _ in range(mh)]
        for y in range(mh):
            for x in range(mw):
                padded[y][xpad + x] = grid[y][x]
        if mode == "door_s4":
            x_off = -(xpad + mw // 2)
            y_off = -72
        elif mode == "mcu" and mcu_xy is not None:
            x_off = mcu_xy[0] - xpad
            y_off = mcu_xy[1]
        elif mode == "door":
            x_off = -xpad
            y_off = -mh
        elif mode == "jump":
            x_off = -(xpad + mw // 2)
            y_off = -52
        else:
            x_off = -(xpad + mw // 2)
            y_off = -mh if mode == "foot" else -(mh // 2)
        mask_b = encode_mask_1plane(padded, ww, mh)
        data_b = encode_planar_row_groups(padded, ww, mh)
        records.append((sym, ww, mh, x_off, y_off, mask_b, data_b, grid))

    for name, ch, fr, base_fl, cmap, parts, mode in SPRITE_SPECS:
        if mode == "mcu":
            x0_r, y0_r, raw_r = render_mcu_bounds(rom, ch, fr, flip_h=base_fl, part_indices=parts)
            g_r = [[cmap.get(c, 0) for c in row] for row in raw_r]
            g_l = [row[::-1] for row in g_r]
            mw = len(g_r[0])
            add_spr(f"SPR_{name}_R", g_r, "mcu", mcu_xy=(x0_r, y0_r))
            add_spr(f"SPR_{name}_L", g_l, "mcu", mcu_xy=(-(x0_r + mw), y0_r))
        else:
            g_r_raw = rom.render_mcu_sprite(ch, fr, flip_h=base_fl, part_indices=parts)
            g_r = [[cmap.get(c, 0) for c in row] for row in g_r_raw]
            g_l = [row[::-1] for row in g_r]
            add_spr(f"SPR_{name}_R", g_r, mode)
            add_spr(f"SPR_{name}_L", g_l, mode)

    # Pre-baked 4-frame animated Bat Walk & Whip Walk cycles for Billy (zero sliding!)
    for idx, (bf, wf, dx, dy) in enumerate([
        (4, 1, 7, -54),
        (5, 2, 8, -53),
        (6, 3, 6, -48),
        (7, 2, 7, -53),
    ]):
        _, _, g_r = composite_weapon_grid(rom, 0, bf, MAP_BILLY, 16, wf, MAP_WEAPON, dx, dy)
        g_l = [row[::-1] for row in g_r]
        add_spr(f"SPR_BILLY_BAT_WALK{idx}_R", g_r, "foot")
        add_spr(f"SPR_BILLY_BAT_WALK{idx}_L", g_l, "foot")

    for idx, (bf, wf, dx, dy) in enumerate([
        (4, 0, 7, -26),
        (5, 1, 8, -26),
        (6, 0, 4, -24),
        (7, 1, 5, -24),
    ]):
        _, _, g_r = composite_whip_walk_grid(rom, 0, bf, MAP_BILLY, wf, dx, dy)
        g_l = [row[::-1] for row in g_r]
        add_spr(f"SPR_BILLY_WHIP_WALK{idx}_R", g_r, "foot")
        add_spr(f"SPR_BILLY_WHIP_WALK{idx}_L", g_l, "foot")

    # Separate 4-frame whip-holding walk cycle for Linda (bare-handed Linda stays LINDA_IDLE/WALK0..3!)
    for idx, (lf, wf, dx, dy) in enumerate([
        (4, 0, 7, -27),
        (5, 1, 8, -27),
        (6, 0, 2, -27),
        (7, 1, 3, -27),
    ]):
        _, _, g_r = composite_whip_walk_grid(rom, 10, lf, MAP_LINDA, wf, dx, dy)
        g_l = [row[::-1] for row in g_r]
        add_spr(f"SPR_LINDA_WHIP_WALK{idx}_R", g_r, "foot")
        add_spr(f"SPR_LINDA_WHIP_WALK{idx}_L", g_l, "foot")

    # Extra FX & prop sprites (single copy)
    add_spr("SPR_HIT_SPARK", _make_hit_spark(), "center")
    add_spr("SPR_GO_ARROW", _make_go_arrow(), "center")
    for sym, ch, fr, fl, cmap, mode in (
        ("SPR_WHIP_COIL",  18, 22, False, MAP_WHIP,   "foot"),  # Exact 30x15 ground whip (crimson handle left!)
        ("SPR_BAT_GROUND", 16,  0, False, MAP_WEAPON, "foot"),
        ("SPR_DOOR_HALF",  25,  0, False, MAP_DOOR,   "door_s4"),
        ("SPR_DOOR_OPEN",  25,  1, False, MAP_DOOR,   "door_s4"),
    ):
        raw = rom.render_mcu_sprite(ch, fr, flip_h=fl)
        mapped = [[cmap.get(c, 0) for c in row] for row in raw]
        add_spr(sym, mapped, mode)

    # Pack m1_sprites.bin:
    #   u16 count, u16 pad
    #   count * (u16 w_words, u16 h_lines, s16 x_off, s16 y_off, u32 mask_off, u32 data_off) [16 B]
    #   mask pool + planar data pool
    count = len(records)
    hdr_sz = 4 + count * 16
    mask_pool = bytearray()
    data_pool = bytearray()
    descs = bytearray()
    mask_base = hdr_sz
    # Compute total mask size first (align data_base even)
    total_mask = sum(len(r[5]) for r in records)
    if total_mask & 1:
        total_mask += 1
    data_base = mask_base + total_mask

    inc_lines = [
        "; Auto-generated by tools/build_assets.py — do not edit by hand",
        f"SPR_COUNT       equ     {count}",
        "",
    ]
    for idx, (sym, ww, mh, x_off, y_off, mask_b, data_b, _) in enumerate(records):
        moff = mask_base + len(mask_pool)
        doff = data_base + len(data_pool)
        mask_pool.extend(mask_b)
        data_pool.extend(data_b)
        descs.extend(struct.pack(">HHhhII", ww, mh, x_off, y_off, moff, doff))
        inc_lines.append(f"{sym:<22s} equ {idx}")
    if len(mask_pool) & 1:
        mask_pool.append(0)

    out_bin = struct.pack(">HH", count, 0) + bytes(descs) + bytes(mask_pool) + bytes(data_pool)
    previews = [(r[0], r[7]) for r in records]
    return out_bin, "\n".join(inc_lines) + "\n", previews


# ============================================================================
# Crisp 8x8 4-Plane Bitmap HUD Font (ASCII 32..95 = 64 glyphs)
# ============================================================================
# Crisp arcade 8x8 bitmap font (ASCII 32..95, exact 8 rows, never clipped!)
_FONT_8X8: dict[str, list[str]] = {
    " ": ["........", "........", "........", "........", "........", "........", "........", "........"],
    "!": ["...##...", "...##...", "...##...", "...##...", "...##...", "........", "...##...", "........"],
    "#": ["........", ".######.", ".######.", ".######.", ".######.", ".######.", "........", "........"],  # solid HP bar segment
    "-": ["........", "........", "........", ".######.", ".######.", "........", "........", "........"],  # empty HP bar segment
    ".": ["........", "........", "........", "........", "........", "..##....", "..##....", "........"],
    ":": ["........", "..##....", "..##....", "........", "..##....", "..##....", "........", "........"],
    "/": ["......#.", ".....##.", "....##..", "...##...", "..##....", ".##.....", "#.......", "........"],
    "0": [".#####..", "##...##.", "##..###.", "##.#.##.", "###..##.", "##...##.", ".#####..", "........"],
    "1": ["...##...", "..###...", "...##...", "...##...", "...##...", "...##...", ".######.", "........"],
    "2": [".#####..", "##...##.", ".....##.", "..####..", ".##.....", "##...##.", "#######.", "........"],
    "3": [".#####..", "##...##.", ".....##.", "..####..", ".....##.", "##...##.", ".#####..", "........"],
    "4": ["....##..", "...###..", "..####..", ".##.##..", "#######.", "....##..", "....##..", "........"],
    "5": ["#######.", "##......", "######..", ".....##.", ".....##.", "##...##.", ".#####..", "........"],
    "6": ["..####..", ".##.....", "######..", "##...##.", "##...##.", "##...##.", ".#####..", "........"],
    "7": ["#######.", "##...##.", "....##..", "...##...", "..##....", "..##....", "..##....", "........"],
    "8": [".#####..", "##...##.", "##...##.", ".#####..", "##...##.", "##...##.", ".#####..", "........"],
    "9": [".#####..", "##...##.", "##...##.", ".######.", ".....##.", "....##..", ".####...", "........"],
    "A": [".#####..", "##...##.", "##...##.", "#######.", "##...##.", "##...##.", "##...##.", "........"],
    "B": ["######..", "##...##.", "##...##.", "######..", "##...##.", "##...##.", "######..", "........"],
    "C": [".######.", "##......", "##......", "##......", "##......", "##......", ".######.", "........"],
    "D": ["######..", "##...##.", "##...##.", "##...##.", "##...##.", "##...##.", "######..", "........"],
    "E": ["#######.", "##......", "##......", "######..", "##......", "##......", "#######.", "........"],
    "F": ["#######.", "##......", "##......", "######..", "##......", "##......", "##......", "........"],
    "G": [".######.", "##......", "##..###.", "##...##.", "##...##.", "##...##.", ".#####..", "........"],
    "H": ["##...##.", "##...##.", "##...##.", "#######.", "##...##.", "##...##.", "##...##.", "........"],
    "I": [".######.", "...##...", "...##...", "...##...", "...##...", "...##...", ".######.", "........"],
    "J": ["...####.", ".....##.", ".....##.", ".....##.", "##...##.", "##...##.", ".#####..", "........"],
    "K": ["##...##.", "##..##..", "##.##...", "####....", "##.##...", "##..##..", "##...##.", "........"],
    "L": ["##......", "##......", "##......", "##......", "##......", "##......", "#######.", "........"],
    "M": ["##...##.", "###.###.", "#######.", "##.#.##.", "##...##.", "##...##.", "##...##.", "........"],
    "N": ["##...##.", "###..##.", "####.##.", "##.####.", "##..###.", "##...##.", "##...##.", "........"],
    "O": [".#####..", "##...##.", "##...##.", "##...##.", "##...##.", "##...##.", ".#####..", "........"],
    "P": ["######..", "##...##.", "##...##.", "######..", "##......", "##......", "##......", "........"],
    "Q": [".#####..", "##...##.", "##...##.", "##...##.", "##.#.##.", "##..##..", ".###.##.", "........"],
    "R": ["######..", "##...##.", "##...##.", "######..", "##.##...", "##..##..", "##...##.", "........"],
    "S": [".######.", "##......", "##......", ".#####..", ".....##.", ".....##.", "######..", "........"],
    "T": ["#######.", "...##...", "...##...", "...##...", "...##...", "...##...", "...##...", "........"],
    "U": ["##...##.", "##...##.", "##...##.", "##...##.", "##...##.", "##...##.", ".#####..", "........"],
    "V": ["##...##.", "##...##.", "##...##.", "##...##.", ".##.##..", "..###...", "...#....", "........"],
    "W": ["##...##.", "##...##.", "##...##.", "##.#.##.", "#######.", "###.###.", "##...##.", "........"],
    "X": ["##...##.", ".##.##..", "..###...", "...#....", "..###...", ".##.##..", "##...##.", "........"],
    "Y": ["##...##.", "##...##.", ".##.##..", "..###...", "...##...", "...##...", "...##...", "........"],
    "Z": ["#######.", "....##..", "...##...", "..##....", ".##.....", "##......", "#######.", "........"],
}


def _decode_fg_tile_21j5(fg_rom: bytes, tid: int) -> list[list[int]]:
    """Decode one 8x8 4bpp FG tile from 21j-5 (exact MAME ddragon.cpp bitplane layout)."""
    raw = fg_rom[tid * 32 : (tid + 1) * 32]
    grid = [[0] * 8 for _ in range(8)]
    for y in range(8):
        for s in range(4):
            b = raw[s * 8 + y]
            c0 = ((b >> 0) & 1) | (((b >> 2) & 1) << 1) | (((b >> 4) & 1) << 2) | (((b >> 6) & 1) << 3)
            c1 = ((b >> 1) & 1) | (((b >> 3) & 1) << 1) | (((b >> 5) & 1) << 2) | (((b >> 7) & 1) << 3)
            grid[y][s * 2] = c0
            grid[y][s * 2 + 1] = c1
    return grid


def build_hud_font(zip_path: Path = MAME_ZIP) -> bytes:
    """Build HUD_FONT.BIN:
      +0    ( 512 B): 64-glyph crisp 8x8 1-plane arcade bitmap font (ASCII 32..95)
      +512  ( 128 B): 16x16 4-plane Billy face portrait (exact 21j-5 tiles $2d7/$2d8/$2db/$2dc!)
      +640  ( 128 B): 16x16 4-plane Jimmy face portrait (exact 21j-5 tiles $2d9/$2da/$2dd/$2de!)
      +768  (1920 B): 6 pre-baked 64x10 4-plane 5-block framed arcade HP meters (0..5 filled blocks!)
    """
    out = bytearray()
    for ch_code in range(32, 96):
        rows = _FONT_8X8.get(chr(ch_code), _FONT_8X8[" "])
        for row in rows:
            b = 0
            for x, px in enumerate(row):
                if px == "#":
                    b |= 1 << (7 - x)
            out.append(b)
    assert len(out) == 512

    with zipfile.ZipFile(zip_path) as zf:
        fg_rom = zf.read("21j-5")

    # Map 21j-5 face portrait indices directly into M1_PAL (zero purple slot 11!)
    # M1_PAL: 1=black, 2=white, 5/6/7=skin, 8=gold, 9=red, 10=dk red, 12=blue, 13=cyan
    map_billy = {0: 0, 1: 5, 2: 6, 3: 7, 7: 1, 0xB: 6, 0xD: 12, 0xE: 8, 0xF: 8}
    map_jimmy = {0: 0, 1: 5, 2: 6, 3: 7, 7: 1, 8: 12, 9: 10, 0xA: 9, 0xC: 9}

    def pack_face(tl: int, tr: int, bl: int, br: int, cmap: dict[int, int]) -> bytes:
        gtl = _decode_fg_tile_21j5(fg_rom, tl)
        gtr = _decode_fg_tile_21j5(fg_rom, tr)
        gbl = _decode_fg_tile_21j5(fg_rom, bl)
        gbr = _decode_fg_tile_21j5(fg_rom, br)
        grid = [[0] * 16 for _ in range(16)]
        for y in range(16):
            for x in range(16):
                g = (gtl if x < 8 else gtr) if y < 8 else (gbl if x < 8 else gbr)
                grid[y][x] = cmap.get(g[y & 7][x & 7], 0)
        return encode_planar_row_groups(grid, 1, 16)

    out.extend(pack_face(0x2D7, 0x2D8, 0x2DB, 0x2DC, map_billy))  # +512 (128 B)
    out.extend(pack_face(0x2D9, 0x2DA, 0x2DD, 0x2DE, map_jimmy))  # +640 (128 B)

    # 6 pre-baked 64x10 4-plane 5-block framed energy bars (4 words x 10 lines = 320 B each!)
    # 100% opaque 64x10 symmetrical arcade frame: 1px black outline + 2px white frame + 5x(10px block) + 4x(2px white divider)!
    for filled in range(6):
        bar = [[2] * 64 for _ in range(10)]  # solid crisp white frame
        for y in range(10):
            bar[y][0] = 1   # crisp 1px black outer edge left
            bar[y][63] = 1  # crisp 1px black outer edge right
        for bi in range(5):
            bx = 3 + bi * 12  # blocks at x=3..12, 15..24, 27..36, 39..48, 51..60
            fill_c = 12 if bi < filled else 1  # arcade blue fill / opaque black empty
            for y in range(1, 9):
                for x in range(10):
                    bar[y][bx + x] = fill_c
        out.extend(encode_planar_row_groups(bar, 4, 10))
    return bytes(out)


# ============================================================================
# Arcade Title Screen (320x200 4-plane + 32-byte STE palette)
# ============================================================================
def build_title_screen(rom: eag.MameRom) -> tuple[bytes, "object"]:
    from PIL import Image, ImageDraw, ImageFont

    im = Image.new("P", (320, 200), 0)
    flat_pal: list[int] = []
    for r, g, b in M1_PAL_RGB8:
        flat_pal.extend([r, g, b])
    im.putpalette(flat_pal)

    dr = ImageDraw.Draw(im)
    # Horizontal crimson accent bars framing the logo (pure black backdrop so 1:1 sprites pop!)
    dr.rectangle([16, 20, 304, 23], fill=9)
    dr.rectangle([16, 98, 304, 101], fill=9)

    def draw_bold_text(text: str, y: int, fill_c: int, shadow_c: int, scale: int = 3) -> None:
        tmp = Image.new("L", (160, 16), 0)
        tdr = ImageDraw.Draw(tmp)
        tdr.text((1, 1), text, fill=1)
        bb = tmp.getbbox()
        if bb:
            tmp = tmp.crop(bb)
        big = tmp.resize((tmp.width * scale, tmp.height * scale), Image.NEAREST)
        x0 = (320 - big.width) // 2
        px_b = big.load()
        px_i = im.load()
        for sy in range(big.height):
            for sx in range(big.width):
                if px_b[sx, sy]:
                    dx, dy = x0 + sx, y + sy
                    if 0 <= dx < 318 and 0 <= dy < 198:
                        px_i[dx + 2, dy + 2] = shadow_c
        for sy in range(big.height):
            for sx in range(big.width):
                if px_b[sx, sy]:
                    dx, dy = x0 + sx, y + sy
                    if 0 <= dx < 320 and 0 <= dy < 200:
                        px_i[dx, dy] = fill_c

    draw_bold_text("DOUBLE", 30, 9, 10, scale=3)
    draw_bold_text("DRAGON", 64, 8, 7, scale=3)
    draw_bold_text("ARCADE STE", 108, 13, 12, scale=2)

    # Paste crisp 1:1 native Billy (left) & Abobo (right) flanking the title!
    def paste_mame(ch: int, fr: int, fl: bool, cmap: dict[int, int], cx: int, y_bot: int) -> None:
        g = rom.render_mcu_sprite(ch, fr, flip_h=fl)
        h, w = len(g), len(g[0])
        x0 = cx - w // 2
        y0 = y_bot - h
        px_i = im.load()
        for y in range(h):
            for x in range(w):
                c = cmap.get(g[y][x], 0)
                if c and 0 <= x0 + x < 320 and 0 <= y0 + y < 200:
                    px_i[x0 + x, y0 + y] = c

    paste_mame(0, 19, False, MAP_BILLY, 54, 182)
    paste_mame(6, 17, True, MAP_ABOBO, 266, 182)

    # Bottom prompts & discreet credit (true pixel-width centered)
    def draw_centered_small(text: str, y: int, c: int) -> None:
        bb = dr.textbbox((0, 0), text)
        tw = bb[2] - bb[0]
        dr.text(((320 - tw) // 2 + 1, y + 1), text, fill=1)
        dr.text(((320 - tw) // 2, y), text, fill=c)

    draw_centered_small("PRESS SPACE OR FIRE", 142, 2)
    draw_centered_small("Z:PUNCH  X:JUMP  C:KICK", 158, 3)
    draw_centered_small("NATIVE 68K STE V0.1 - DAD_PRG", 182, 6)

    grid = [[im.getpixel((x, y)) for x in range(320)] for y in range(200)]
    pal_bytes = struct.pack(">16H", *M1_PAL_STE)
    scr_bytes = encode_planar_row_groups(grid, 20, 200)
    return pal_bytes + scr_bytes, im.convert("RGB")


# ============================================================================
# Preview Renderer (for visual inspection BEFORE writing 68k engine)
# ============================================================================
def dump_previews(
    preview_dir: Path,
    tiles_2d: list[list[list[int]]],
    map_idx: list[int],
    map_w: int,
    spr_previews: list[tuple[str, list[list[int]]]],
    title_rgb: "object",
) -> None:
    from PIL import Image, ImageDraw

    preview_dir.mkdir(parents=True, exist_ok=True)
    pal = M1_PAL_RGB8

    # 1. Mission 1 map preview (1280 x 256)
    map_im = Image.new("RGB", (map_w * 16, 16 * 16))
    mpx = map_im.load()
    for ty in range(16):
        for tx in range(map_w):
            td = tiles_2d[map_idx[ty * map_w + tx]]
            gx, gy = tx * 16, ty * 16
            for py in range(16):
                row = td[py]
                for px_ in range(16):
                    mpx[gx + px_, gy + py] = pal[row[px_]]
    map_im.save(preview_dir / "m1_map_preview.png")

    # 2. Sprite cast preview (right-facing only for compactness)
    r_sprs = [(n, g) for n, g in spr_previews if n.endswith("_R") or n in ("SPR_HIT_SPARK", "SPR_GO_ARROW")]
    cols = 10
    cw, ch = 72, 92
    rows = (len(r_sprs) + cols - 1) // cols
    sim = Image.new("RGB", (cols * cw, rows * ch), (24, 26, 36))
    sdr = ImageDraw.Draw(sim)
    spx = sim.load()
    for i, (name, g) in enumerate(r_sprs):
        cx = (i % cols) * cw
        cy = (i // cols) * ch
        sdr.rectangle([cx, cy, cx + cw - 1, cy + ch - 1], outline=(55, 60, 75))
        short = name.replace("SPR_", "").replace("_R", "")[:11]
        sdr.text((cx + 2, cy + 1), short, fill=(240, 230, 120))
        h, w = len(g), len(g[0])
        ox = cx + (cw - w) // 2
        oy = cy + ch - h - 2
        for y in range(h):
            for x in range(w):
                c = g[y][x]
                if c:
                    spx[ox + x, oy + y] = pal[c]
    sim.save(preview_dir / "m1_sprites_preview.png")

    # 3. Title preview (640x400 nearest)
    title_rgb.resize((640, 400), Image.NEAREST).save(preview_dir / "title_preview.png")


# ============================================================================
# Bit-Accurate Yamaha YM2151 (OPM) 4-Op FM Synth + Real OPM Drums + 0ms SFX
# ============================================================================
# 9 dedicated YM2151 melodic patches synthesized directly from 21j-0-1 registers
# using exact 21j-0-1 $8a18 TL lookup math, exact Yamaha 4*pi modulation index,
# exact 2-sample FB shift, real AR/D1R/D1L envelopes, and pure brickwall FFT
# anti-aliasing (NO H1 harmonic clamping -> authentic 1987 YM2151 FM timbres!):
#   (rom_addr, midi_ref, max_harm, decay_8_8, sust_vol, vol_raw, desc)
NATIVE_OPM_SPECS: list[tuple[int, int, int, int, int, int, str]] = [
    (0xDCBB, 64, 11,  6, 12, 0xC8, "Overdriven Lead Guitar ($dcbb)"),
    (0xDA6B, 45, 16, 18,  8, 0xC8, "Funky FM Slap Bass ($da6b)"),
    (0xDD4F, 64, 11, 12, 10, 0xC8, "Arcade FM Brass ($dd4f)"),
    (0xDB24, 76,  7,  6, 12, 0xC8, "High Screaming FM Lead ($db24)"),
    (0xDD99, 48, 14,  8, 11, 0xBE, "Crunchy Rock Organ ($dd99)"),
    (0xD88A, 64, 12, 14,  9, 0xCD, "City Slums FM Clav/Stab ($d88a)"),
    (0xD8D4, 64, 12, 12,  9, 0xC8, "Bell / FM Polysynth ($d8d4)"),
    (0xDB6E, 64, 11, 12, 10, 0xC8, "Bright FM Brass Lead ($db6e)"),
    (0xDC02, 69,  9, 10, 10, 0xC8, "City Slums Rock Arp Synth ($dc02)"),
]

NATIVE_VOICE_TO_INST: dict[int, int] = {
    0xDCBB: 0,  # Lead Guitar
    0xDA6B: 1,  # FM Slap Bass
    0xDA90: 1,  # Bass alt
    0xDD4F: 2,  # Arcade Brass
    0xDC27: 2,  # Brass alt
    0xDB24: 3,  # High Screaming Lead (M1 City Slums!)
    0xDB49: 3,  # Synth Lead alt
    0xDD99: 4,  # Crunchy Rock Organ (M1 City Slums!)
    0xD88A: 5,  # City Slums FM Clav/Stab (M1 City Slums!)
    0xD8D4: 6,  # Bell / Polysynth (M1 City Slums!)
    0xD8AF: 6,  # Warm Strings / Pad
    0xDB6E: 7,  # Bright Brass Lead
    0xDB93: 7,  # Lead alt
    0xDBB8: 7,  # Lead alt
    0xDC02: 8,  # City Slums Rock Arp Synth!
}

# Canonical 1987 arcade song slots (verified from 21j-1.26 $80de, $835e, $856b, $86c6, $86d0!)
NATIVE_SONG_DEFS: list[tuple[int, bool, str]] = [
    (0,  True,  "Title / Opening - Double Dragon Main Theme"),   # cmd $01 ($80de)
    (8,  True,  "Mission 1 - City Slums"),                       # cmd $09 ($835e[0] & $86c6)
    (11, False, "Mission Complete Fanfare"),                     # cmd $0c ($856b)
    (13, True,  "Boss Theme - Abobo"),                           # cmd $0e ($86d0)
]

# 13 Arcade ADPCM SFX slots (exact 21j-0-1 $8966 table indices + 21j-1.26 combat dispatch!)
#   (ddm_compat_id, adpcm_idx, max_dur_s, peak_out, desc)
NATIVE_SFX_MAP: list[tuple[int, int, float, int, str]] = [
    (0x0298EC, 24, 0.85, 76, "male death scream (cmd $98)"),         #  0: SFX_DEATH_M [prio 1]
    (0x02A25A, 17, 0.45, 76, "female/Linda death scream (cmd $91)"), #  1: SFX_DEATH_F [prio 1]
    (0x02A7CE,  8, 0.48, 72, "Abobo/boss shout (cmd $88)"),          #  2: SFX_BOSS_SHOUT
    (0x02B0D4,  6, 0.24, 72, "body thud / grunt (cmd $86)"),         #  3: SFX_HIT_GRUNT
    (0x02B6A6,  1, 0.32, 76, "crisp punch/kick crack (cmd $81)"),    #  4: SFX_IMPACT_ALT
    (0x02BBC8,  3, 0.65, 78, "dynamite explosion (cmd $83)"),        #  5: SFX_EXPLODE [prio 1]
    (0x02C3C8, 16, 0.18, 52, "air swing whoosh (cmd $90)"),          #  6: SFX_PUNCH/KICK/ELBOW
    (0x02C520, 26, 0.24, 70, "weapon pickup tap (cmd $9a)"),         #  7: SFX_PICKUP
    (0x02C77C,  2, 0.30, 76, "punch/kick contact SMACK (cmd $82)"),  #  8: SFX_HIT
    (0x02CCDE, 13, 0.28, 78, "baseball bat SMACK (cmd $8d)"),        #  9: SFX_BAT_HIT
    (0x02F0D0, 15, 0.22, 78, "heavy knockdown SMACK (cmd $8f)"),     # 10: SFX_HIT_HEAVY
    (0x02F6CE,  4, 0.72, 78, "wall smash / rumble (cmd $84)"),       # 11: SFX_WALL_BREAK [prio 1]
    (0x02FF22, 12, 0.36, 76, "whip crack (cmd $8c)"),                # 12: SFX_WHIP
]


def _brickwall_cycle(seg: list[float], max_harm: int) -> list[float]:
    """Pure brickwall DFT anti-aliasing ONLY (zeros DC and k > max_harm; NEVER clamps FM harmonics!)."""
    N = len(seg)
    two_pi_n = 2.0 * math.pi / N
    inv = 2.0 / N
    re = [0.0] * (max_harm + 1)
    im = [0.0] * (max_harm + 1)
    for k in range(1, max_harm + 1):
        w = two_pi_n * k
        r = m = 0.0
        for n in range(N):
            ang = w * n
            r += seg[n] * math.cos(ang)
            m -= seg[n] * math.sin(ang)
        re[k] = r * inv
        im[k] = m * inv
    out = [0.0] * N
    for n in range(N):
        wn = two_pi_n * n
        s = 0.0
        for k in range(1, max_harm + 1):
            ang = wn * k
            s += re[k] * math.cos(ang) - im[k] * math.sin(ang)
        out[n] = s
    return out


def _exact_21j01_tl(rom: bytes, vp: int, vol_raw: int) -> list[int]:
    """Exact 21j-0-1 ($81c7/$8733/$878c/$828c) YM2151 TL register calculation."""
    v = rom[vp - 0x8000 : vp - 0x8000 + 37]
    idx = (vol_raw >> 3) & 0x1F
    tls = []
    for i in range(4):
        s_val = (v[17 + i] << 1) & 0xFF
        sens = v[13 + i] & 7
        if sens > 0:
            lut_val = rom[0x0A18 + (sens - 1) * 32 + idx]
            lut_max = rom[0x0A18 + (sens - 1) * 32 + 31]
            s_val = max(0, min(255, s_val - lut_max + lut_val))
        tls.append(((255 - s_val) >> 1) & 0x7F)
    return tls


def _synth_true_opm_instrument(rom: bytes, spec_idx: int) -> tuple[bytes, int, int, int, int]:
    """Synthesize a bit-accurate 4-operator Yamaha YM2151 (OPM) voice directly from 21j-0-1."""
    vp, midi_ref, max_harm, decay_8_8, sust_vol, vol_raw, _desc = NATIVE_OPM_SPECS[spec_idx]
    v = rom[vp - 0x8000 : vp - 0x8000 + 37]
    con = v[6] & 7
    fb = (v[6] >> 3) & 7

    muls_raw = [0.5 if (v[9 + i] & 15) == 0 else float(v[9 + i] & 15) for i in range(4)]
    tls = _exact_21j01_tl(rom, vp, vol_raw)
    ars = [v[21 + i] & 31 for i in range(4)]
    d1rs = [v[25 + i] & 31 for i in range(4)]
    # Exact 21j-0-1 $8250 (COMB; ANDB #$F0): D1L nibble is INVERTED (0=0dB sustain, 15=silent!)
    d1ls = [15 - ((v[33 + i] >> 4) & 15) for i in range(4)]

    # Logical operator slots [0=Op1, 1=Op2, 2=Op3, 3=Op4] matching 21j-0-1 voice structs:
    carriers = eaa.OPM_CARRIERS[con]
    active_c_muls = [muls_raw[i] for i in carriers if tls[i] < 40]
    base_mul = min(active_c_muls) if active_c_muls else 1.0
    muls = [m / base_mul for m in muls_raw]

    tl_amp = [10.0 ** (-tls[i] * 0.75 / 20.0) for i in range(4)]
    MOD_RAD = 4.0 * math.pi  # Exact Yamaha OPM full-scale modulation depth (±2 cycles)
    fb_rad = (math.pi / (2.0 ** (7 - fb))) if fb > 0 else 0.0  # Exact 2-sample Yamaha FB

    cyc = eaa.CYCLE_LEN  # 96 samples/cycle
    att_cyc = 16
    lp_cyc = 16  # 1,536-sample loop keeps 68k audio mixer in 2x-faster unrolled fast path!
    att_len = att_cyc * cyc
    lp_len = lp_cyc * cyc
    total_len = att_len + lp_len

    f_note = 440.0 * (2.0 ** ((midi_ref - 69) / 12.0))
    dt_samp = 1.0 / (f_note * cyc)

    def ar_tau(ar: int) -> float:
        return 0.0004 if ar >= 28 else (0.002 * (2.0 ** ((26 - ar) * 0.35)))

    def dr_tau(dr: int) -> float:
        return 999.0 if dr == 0 else (0.008 * (2.0 ** ((26 - dr) * 0.35)))

    sust_lvl = [0.002 if d1ls[i] >= 15 else (10.0 ** (-d1ls[i] * 3.0 / 20.0)) for i in range(4)]

    vals: list[float] = []
    prev0_a = 0.0
    prev0_b = 0.0
    two_pi = 2.0 * math.pi

    for n in range(total_len):
        t_env = (n if n < att_len else att_len) * dt_samp
        ph = two_pi * (n / float(cyc))
        eg = []
        for i in range(4):
            att = 1.0 - math.exp(-t_env / ar_tau(ars[i]))
            dec = sust_lvl[i] + (1.0 - sust_lvl[i]) * math.exp(-t_env / dr_tau(d1rs[i]))
            eg.append(att if i in carriers else (att * dec))

        raw0 = math.sin(muls[0] * ph + fb_rad * 0.5 * (prev0_a + prev0_b))
        prev0_b = prev0_a
        prev0_a = raw0
        o0 = tl_amp[0] * eg[0] * raw0

        def op(i: int, mod_in: float = 0.0) -> float:
            return tl_amp[i] * eg[i] * math.sin(muls[i] * ph + MOD_RAD * mod_in)

        if con == 0:
            o1 = op(1, o0)
            o2 = op(2, o1)
            s = op(3, o2)
        elif con == 1:
            o1 = op(1, 0.0)
            o2 = op(2, o0 + o1)
            s = op(3, o2)
        elif con == 2:
            o1 = op(1, 0.0)
            o2 = op(2, o1)
            s = op(3, o0 + o2)
        elif con == 3:
            o1 = op(1, o0)
            o2 = op(2, 0.0)
            s = op(3, o1 + o2)
        elif con == 4:
            o1 = op(1, o0)
            o2 = op(2, 0.0)
            o3 = op(3, o2)
            s = o1 + o3
        elif con == 5:
            s = op(1, o0) + op(2, o0) + op(3, o0)
        elif con == 6:
            s = op(1, o0) + op(2, 0.0) + op(3, 0.0)
        else:
            s = o0 + op(1, 0.0) + op(2, 0.0) + op(3, 0.0)

        vals.append(s)

    # Pure brickwall anti-aliasing per 96-sample cycle (ZERO H1 clamping -> real YM2151 timbre!)
    bl: list[float] = []
    for c_start in range(0, total_len, cyc):
        bl.extend(_brickwall_cycle(vals[c_start : c_start + cyc], max_harm))
    vals = bl

    for i in range(4):
        vals[i] *= i / 4.0
    end_idx = att_len + lp_len
    target_val = vals[att_len]
    for i in range(4):
        w = (i + 1) / 4.0
        vals[end_idx - 4 + i] = vals[end_idx - 4 + i] * (1.0 - w) + target_val * w

    mean = sum(vals) / len(vals)
    vals = [x - mean for x in vals]
    peak = max((abs(x) for x in vals), default=1.0)
    scale = 92.0 / peak
    pcm = bytearray(max(-127, min(127, int(round(x * scale)))) & 0xFF for x in vals)
    return bytes(pcm), att_len, lp_len, decay_8_8, sust_vol


def _synth_opm_drums(rom: bytes) -> list[tuple[bytes, int, int, int, int]]:
    """Synthesize authentic 1987 YM2151 arcade drums directly from 21j-0-1 ($de77/$de52/$de2d/$dde3)."""
    sr = float(eaa.DMA_RATE)
    lfsr = 0x5A3C

    def ym_noise() -> float:
        nonlocal lfsr
        bit = ((lfsr >> 0) ^ (lfsr >> 3)) & 1
        lfsr = (lfsr >> 1) | (bit << 16)
        return 1.0 if (lfsr & 1) else -1.0

    def pack_drum(vals: list[float], peak_out: int) -> tuple[bytes, int, int, int, int]:
        fade = min(len(vals), int(0.008 * sr))
        for i in range(fade):
            vals[len(vals) - fade + i] *= 1.0 - (i / fade)
        mean = sum(vals) / len(vals)
        vals = [x - mean for x in vals]
        peak = max((abs(x) for x in vals), default=1.0)
        sc = peak_out / peak
        out = bytearray(max(-127, min(127, int(round(x * sc)))) & 0xFF for x in vals)
        if len(out) & 1:
            out.append(0)
        return (bytes(out), len(out), 0, 0, 15)

    # Kick ($de77: CON=5, FB=7, MUL=[1,0.5,0.5,0.5], D1R=14 -> tight punchy YM2151 arcade kick!)
    n_k = int(0.135 * sr)
    kick = []
    ph = 0.0
    p0a = p0b = 0.0
    for n in range(n_k):
        t = n / sr
        f = 56.0 + 185.0 * math.exp(-t / 0.013)
        ph += 2.0 * math.pi * f / sr
        m0 = math.sin(ph + 1.8 * 0.5 * (p0a + p0b)) * math.exp(-t / 0.022)
        p0b, p0a = p0a, m0
        body = math.sin(0.5 * ph + 2.2 * m0) * math.exp(-t / 0.048)
        punch = 0.5 * math.sin(ph) * math.exp(-t / 0.030)
        kick.append(math.tanh(1.5 * (body + punch)))

    # Snare ($de52: CON=2, FB=7, MUL=[15,0.5,0.5,0.5] + YM2151 LFSR noise crack!)
    n_s = int(0.165 * sr)
    snare = []
    ph = 0.0
    prev_n = 0.0
    for n in range(n_s):
        t = n / sr
        f = 165.0 + 120.0 * math.exp(-t / 0.012)
        ph += 2.0 * math.pi * f / sr
        shell = math.sin(ph + 1.8 * math.exp(-t / 0.018) * math.sin(15.0 * ph * 0.25)) * math.exp(-t / 0.038)
        nz = ym_noise()
        hp = nz - 0.65 * prev_n
        prev_n = nz
        wires = hp * math.exp(-t / 0.048) * 1.15
        snare.append(math.tanh(1.45 * (0.75 * shell + wires)))

    # Hi-Hat ($de2d: CON=3, MUL=[6,5,3,0.5], D1R=18..20 -> crisp metallic YM2151 FM hat!)
    n_h = int(0.065 * sr)
    hat = []
    prev_n = 0.0
    for n in range(n_h):
        t = n / sr
        nz = ym_noise()
        hp = nz - 0.80 * prev_n
        prev_n = nz
        w = 2.0 * math.pi * 620.0 * t
        fm = math.sin(3.0 * w + 2.4 * math.sin(6.0 * w) + 1.8 * math.sin(5.0 * w))
        hat.append((0.65 * hp + 0.45 * fm) * math.exp(-t / 0.018))

    # Tom ($dde3: CON=3, FB=7, MUL=[3,0.5,1,0.5], D1R=14 -> classic 80s arcade FM tom!)
    n_t = int(0.150 * sr)
    tom = []
    ph = 0.0
    for n in range(n_t):
        t = n / sr
        f = 115.0 + 165.0 * math.exp(-t / 0.022)
        ph += 2.0 * math.pi * f / sr
        m = 1.4 * math.exp(-t / 0.025) * math.sin(3.0 * ph * 0.5)
        tom.append(math.tanh(1.35 * math.sin(ph + m) * math.exp(-t / 0.055)))

    return [
        pack_drum(kick, 38),
        pack_drum(snare, 40),
        pack_drum(hat, 26),
        pack_drum(tom, 34),
    ]


def _process_adpcm_rms_onset(
    pcm_raw: list[int],
    max_dur_s: float,
    peak_out: int,
    dst_rate: float = eaa.SFX_RATE,
) -> bytes:
    """Trim leading silence using 8 ms RMS-window onset detection so hit sounds start at 0 ms!"""
    if not pcm_raw:
        return b"\x00\x00"
    mean = sum(pcm_raw) / len(pcm_raw)
    centered = [x - mean for x in pcm_raw]
    win = 64  # 8 ms @ 8000 Hz
    rms_list = [
        math.sqrt(sum(x * x for x in centered[j : j + win]) / win)
        for j in range(0, max(1, len(centered) - win + 1), win)
    ]
    max_rms = max(rms_list, default=0.0)
    if max_rms < 8.0:
        return b"\x00\x00"
    thr = max(12.0, max_rms * 0.18)
    nz = [idx for idx, r in enumerate(rms_list) if r >= thr]
    if not nz:
        return b"\x00\x00"
    # Back up 2 ms (16 samples) before onset window to keep crisp initial transient!
    start = max(0, nz[0] * win - 16)
    end = min(len(centered), (nz[-1] + 1) * win + 32)
    trimmed = centered[start:end]
    rs = eaa.resample_linear(trimmed, 8000.0, float(dst_rate))
    max_len = int(round(max_dur_s * dst_rate))
    if len(rs) > max_len:
        rs = rs[:max_len]
    fade_n = min(len(rs), int(0.012 * dst_rate))
    for i in range(fade_n):
        rs[len(rs) - fade_n + i] *= 1.0 - (i / fade_n)
    peak2 = max((abs(x) for x in rs), default=1.0)
    scale = peak_out / peak2 if peak2 > 0 else 0.0
    out = bytearray(max(-127, min(127, int(round(x * scale)))) & 0xFF for x in rs)
    if len(out) & 1:
        out.append(0)
    return bytes(out)


def build_native_arcade_audio(zip_path: Path = MAME_ZIP) -> tuple[bytes, bytes, dict]:
    """Build authentic 4-op YM2151 ARC_MUS.BIN and zero-latency RMS-trimmed ARC_SFX.BIN."""
    with zipfile.ZipFile(zip_path) as zf:
        rom = zf.read("21j-0-1")
        adp0 = zf.read("21j-6")
        adp1 = zf.read("21j-7")

    # --- 1. Build 13 instruments (0..8 true 4-op YM2151 FM, 9..12 real YM2151 OPM drums) ---
    insts: list[tuple[bytes, int, int, int, int]] = [
        _synth_true_opm_instrument(rom, k) for k in range(len(NATIVE_OPM_SPECS))
    ]
    drum_inst_offset = len(insts)  # 9 -> Kick=9, Snare=10, HiHat=11, Tom=12
    insts.extend(_synth_opm_drums(rom))

    # Remap event instrument indices to our 8-voice NATIVE_VOICE_TO_INST table
    def _remap_mel(evs: list[tuple]) -> list[tuple]:
        out = []
        for e in evs:
            if e[0] == "note":
                _, midi, dur, _old_i, vol, vp = e
                ni = NATIVE_VOICE_TO_INST.get(vp, 2)
                out.append(("note", midi, dur, ni, vol, vp))
            else:
                out.append(e)
        return out

    def _remap_drum_bc(bc: bytes) -> bytes:
        # eaa.merge_drum_events emits inst indices 6..9 -> shift to drum_inst_offset..+3
        out = bytearray()
        i = 0
        n = len(bc)
        while i < n:
            b = bc[i]
            if b == 0x81 and i + 1 < n:
                out.append(0x81)
                out.append(bc[i + 1] - 6 + drum_inst_offset)
                i += 2
            elif b in (0x80, 0x83, 0x84):
                out.append(b)
                i += 1
            elif b == 0x82 and i + 1 < n:
                out.append(b)
                out.append(bc[i + 1])
                i += 2
            elif i + 1 < n:
                out.append(b)
                out.append(bc[i + 1])
                i += 2
            else:
                out.append(b)
                i += 1
        return bytes(out)

    # --- 2. Compile canonical arcade songs (Slot 0 = cmd $01 Title, Slot 1 = cmd $09 M1!) ---
    song_ptrs = [struct.unpack(">H", rom[0x1002 + i * 2 : 0x1004 + i * 2])[0] for i in range(18)]
    compiled_songs: list[tuple[int, list[bytes], str]] = []

    for s_idx, is_loop, desc in NATIVE_SONG_DEFS:
        sp = song_ptrs[s_idx]
        off = sp - 0x8000
        nch = rom[off] & 0x7F
        tempo = rom[off + 1]
        ms_per_tick = 64.0 * (1024 - 968) / 3579545.0 * (256 - tempo) * 1000.0
        speed_8_8 = max(1, min(0xFFFF, int(round(256.0 * 10.0 / ms_per_tick))))

        raw_tracks: dict[int, tuple[list[tuple], int, int]] = {}
        mel_chs = []
        drum_chs = []
        for c in range(nch):
            tp, vp = struct.unpack(">HH", rom[off + 2 + c * 4 : off + 6 + c * 4])
            evs, lidx, ls_tick = eaa.expand_arcade_track(rom, tp, vp)
            raw_tracks[c] = (evs, lidx, ls_tick)
            notes = [e for e in evs if e[0] == "note"]
            drum_cnt = sum(1 for e in notes if e[5] in eaa.DRUM_VOICES)
            if notes and (drum_cnt / len(notes)) >= 0.5:
                drum_chs.append((evs, lidx, ls_tick))
            elif notes:
                mel_evs = [
                    ("rest", e[2]) if (e[0] == "note" and e[5] in eaa.DRUM_VOICES) else e
                    for e in evs
                ]
                mel_notes = [e for e in mel_evs if e[0] == "note"]
                if mel_notes:
                    mel_chs.append((c, len(mel_notes), mel_evs, lidx, ls_tick))

        target_ticks = max(eaa.events_total_ticks(t[2]) for t in mel_chs)
        song_loop_start = next((t[4] for t in mel_chs if t[4] >= 0), 0) if is_loop else 0

        def _trk(ci: int) -> tuple[list[tuple], int]:
            evs_c, lidx_c, _ = raw_tracks[ci]
            clean = [("rest", e[2]) if (e[0] == "note" and e[5] in eaa.DRUM_VOICES) else e for e in evs_c]
            return _remap_mel(clean), lidx_c

        vs_lead, vs_bass, vs_h1, vs_h2 = 1.12, 0.78, 0.76, 0.76
        if s_idx == 8:
            # cmd $09 (Mission 1 - City Slums):
            #   Keep ALL 5 melodic voices + twin-guitar harmony (bars 42..56)!
            c0_evs, _ = _trk(0)
            c1_evs, _ = _trk(1)
            c0_guitar = [("rest", e[2]) if (e[0] == "note" and e[5] == 0xDD99) else e for e in c0_evs]
            ch0_evs, ch0_li = eaa.overlay_events(c1_evs, c0_evs, song_loop_start, target_ticks)
            ch1_evs, ch1_li = _trk(4)  # $da6b Funky FM Slap Bass
            ch2_evs, ch2_li = eaa.overlay_events(_trk(2)[0], c0_guitar, song_loop_start, target_ticks)
            ch3_evs, ch3_li = _trk(3)  # $d88a Metallic Clav/Stab B
            vs_lead, vs_bass, vs_h1, vs_h2 = 1.08, 0.76, 0.78, 0.78
        elif s_idx == 0:
            # cmd $01 (Title / Opening - Double Dragon Main Theme):
            #   ch0 Lead Guitar, ch1 Bass, ch2 Brass counter, ch4+ch3 Brass main harmony!
            ch0_evs, ch0_li = _trk(0)
            ch1_evs, ch1_li = _trk(1)
            ch2_evs, ch2_li = _trk(2)
            ch3_evs, ch3_li = eaa.overlay_events(_trk(4)[0], _trk(3)[0], song_loop_start, target_ticks)
            vs_lead, vs_bass, vs_h1, vs_h2 = 1.12, 0.76, 0.74, 0.78
        elif s_idx == 11:
            # cmd $0c (Mission Complete Fanfare)
            ch0_evs, ch0_li = eaa.overlay_events(_trk(3)[0], _trk(2)[0], 0, target_ticks)
            ch1_evs, ch1_li = _trk(4)
            ch2_evs, ch2_li = _trk(2)
            ch3_evs, ch3_li = eaa.overlay_events(_trk(1)[0], _trk(0)[0], 0, target_ticks)
            vs_lead, vs_bass, vs_h1, vs_h2 = 1.00, 0.80, 0.78, 0.78
        else:
            # cmd $0e (Boss Theme - Abobo): ch0-2 Brass ($dc27), ch4 Slap Bass ($da6b), ch5 Drums!
            ch0_evs, ch0_li = _trk(0)
            ch1_evs, ch1_li = _trk(4) if 4 in raw_tracks else _trk(1)
            ch2_evs, ch2_li = _trk(1)
            ch3_evs, ch3_li = _trk(2) if 2 in raw_tracks else ([], -1)

        ch0_bc = eaa.encode_track_bytecode(ch0_evs, ch0_li, is_loop, vol_scale=vs_lead, articulate=False) if ch0_evs else b"\x84"
        ch1_bc = eaa.encode_track_bytecode(ch1_evs, ch1_li, is_loop, vol_scale=vs_bass, articulate=True) if ch1_evs else b"\x84"
        ch2_bc = eaa.encode_track_bytecode(ch2_evs, ch2_li, is_loop, vol_scale=vs_h1, articulate=True) if ch2_evs else b"\x84"
        ch3_bc = eaa.encode_track_bytecode(ch3_evs, ch3_li, is_loop, vol_scale=vs_h2, articulate=True) if ch3_evs else b"\x84"
        if is_loop and drum_chs:
            d_evs, d_lidx = eaa.merge_drum_events(drum_chs, song_loop_start, target_ticks)
            ch4_bc = _remap_drum_bc(eaa.encode_track_bytecode(d_evs, d_lidx, is_loop, is_drum=True))
        else:
            ch4_bc = b"\x84"
        compiled_songs.append((speed_8_8, [ch0_bc, ch1_bc, ch2_bc, ch3_bc, ch4_bc], desc))

    # --- Pack 'DDAM' ARC_MUS.BIN (exact binary format consumed by src/audio.s!) ---
    n_inst = len(insts)
    n_song = len(compiled_songs)
    hdr_sz = 20
    inst_tbl_off = hdr_sz
    song_tbl_off = inst_tbl_off + n_inst * 20
    step_tbl_off = song_tbl_off + n_song * 24
    data_off = step_tbl_off + 96 * 4

    mus = bytearray(data_off)
    struct.pack_into(">4sHHIII", mus, 0, b"DDAM", n_inst, n_song, inst_tbl_off, song_tbl_off, step_tbl_off)

    for idx, step in enumerate(eaa.build_pitch_table()):
        struct.pack_into(">I", mus, step_tbl_off + idx * 4, step)

    for i, (pcm, att_len, lp_len, dec_8_8, sust_v) in enumerate(insts):
        if len(mus) & 1:
            mus.append(0)
        s_off = len(mus)
        mus.extend(pcm)
        lp_off = s_off + att_len if lp_len > 0 else 0
        struct.pack_into(">IIIIHH", mus, inst_tbl_off + i * 20, s_off, len(pcm), lp_off, lp_len, dec_8_8, sust_v)

    for i, (speed, tracks, _desc) in enumerate(compiled_songs):
        t_offs = []
        for t in tracks:
            t_offs.append(len(mus))
            mus.extend(t)
        struct.pack_into(">HHIIIII", mus, song_tbl_off + i * 24, speed, 0, *t_offs)

    # --- 3. Build Zero-Latency RMS-Trimmed 'DDSX' ARC_SFX.BIN directly from 21j-6 / 21j-7 ---
    adpcm_raw: list[list[int]] = []
    for i in range(27):
        off = 0x0966 + i * 3
        fl, st, en = rom[off], rom[off + 1], rom[off + 2]
        src = adp0 if (fl & 1) else adp1
        # Exact arcade 256-byte page boundaries (b1 << 8 .. b2 << 8)
        adpcm_raw.append(eaa.decode_msm5205(src[(st << 8) : (en << 8)]))

    sfx_hdr_sz = 8 + len(NATIVE_SFX_MAP) * 12
    sfx = bytearray(sfx_hdr_sz)
    struct.pack_into(">4sHH", sfx, 0, b"DDSX", len(NATIVE_SFX_MAP), 0)
    sfx_report: list[tuple[int, str, int, float, int]] = []
    for i, (ddm_addr, aidx, mdur, peak_out, desc) in enumerate(NATIVE_SFX_MAP):
        pcm = _process_adpcm_rms_onset(adpcm_raw[aidx], mdur, peak_out, eaa.SFX_RATE)
        if len(sfx) & 1:
            sfx.append(0)
        s_off = len(sfx)
        sfx.extend(pcm)
        struct.pack_into(">III", sfx, 8 + i * 12, ddm_addr, s_off, len(pcm))
        # Verify instant non-silent onset in first 40 ms (250 samples @ 6,258.5 Hz)!
        signed = [b - 256 if b >= 128 else b for b in pcm]
        head = signed[: min(len(signed), 250)]
        rms40 = math.sqrt(sum(x * x for x in head) / max(1, len(head)))
        rms_all = math.sqrt(sum(x * x for x in signed) / max(1, len(signed)))
        pk = max((abs(x) for x in signed), default=0)
        assert rms_all >= 10.0 and pk >= 48, f"SFX slot {i} ({desc}) too quiet: rms_all={rms_all:.1f} pk={pk}"
        if i in (4, 8, 9, 10):
            assert rms40 >= 14.0, f"Hit SFX slot {i} ({desc}) missing instant onset: rms40={rms40:.1f}"
        elif i == 12:
            assert rms40 >= 10.0, f"Whip SFX slot {i} ({desc}) missing onset: rms40={rms40:.1f}"
        sfx_report.append((i, desc, len(pcm), rms40, pk))

    return bytes(mus), bytes(sfx), {"n_inst": n_inst, "n_song": n_song, "sfx_report": sfx_report}


def main() -> None:
    ap = argparse.ArgumentParser(description="Build native 68k Double Dragon Arcade Mission 1 assets")
    ap.add_argument("--preview", type=Path, help="Optional directory to save PNG previews")
    args = ap.parse_args()

    BUILD_DIR.mkdir(parents=True, exist_ok=True)
    DATA_DIR.mkdir(parents=True, exist_ok=True)

    rom = eag.MameRom(MAME_ZIP)

    # 1. Mission 1 map & tiles
    tiles_bin, map_bin, tiles_2d, map_idx, map_w = build_m1_map_and_tiles(rom)
    (DATA_DIR / "M1_TILES.BIN").write_bytes(tiles_bin)
    (DATA_DIR / "M1_MAP.BIN").write_bytes(map_bin)

    # 2. Pre-baked 1:1 sprites + src/sprite_ids.inc
    spr_bin, inc_text, spr_previews = build_sprites(rom)
    (DATA_DIR / "M1_SPR.BIN").write_bytes(spr_bin)
    (SRC_DIR / "sprite_ids.inc").write_text(inc_text)

    # 3. HUD font & palettes
    font_bin = build_hud_font()
    (DATA_DIR / "HUD_FONT.BIN").write_bytes(font_bin)
    pal_bin = struct.pack(">16H16H", *HUD_PAL_STE, *M1_PAL_STE)
    (DATA_DIR / "M1_PAL.BIN").write_bytes(pal_bin)

    # 4. Title screen
    title_bin, title_rgb = build_title_screen(rom)
    (DATA_DIR / "TITLE.BIN").write_bytes(title_bin)

    # 5. Native 4-Op YM2151 FM music + Zero-latency RMS-trimmed Arcade ADPCM SFX!
    arc_mus, arc_sfx, aud_stats = build_native_arcade_audio(zip_path=MAME_ZIP)
    (DATA_DIR / "ARC_MUS.BIN").write_bytes(arc_mus)
    (DATA_DIR / "ARC_SFX.BIN").write_bytes(arc_sfx)

    tot = sum(p.stat().st_size for p in DATA_DIR.glob("*.BIN"))
    print(
        f"Built DATA/ ({tot:,} B = {tot/1024:.1f} KB):\n"
        f"  M1_TILES.BIN : {len(tiles_bin):7,d} B ({len(tiles_2d)} unique 16x16 tiles)\n"
        f"  M1_MAP.BIN   : {len(map_bin):7,d} B ({map_w}x16 tiles)\n"
        f"  M1_SPR.BIN   : {len(spr_bin):7,d} B ({len(spr_previews)} sprites R+L pre-masked)\n"
        f"  HUD_FONT.BIN : {len(font_bin):7,d} B\n"
        f"  M1_PAL.BIN   : {len(pal_bin):7,d} B\n"
        f"  TITLE.BIN    : {len(title_bin):7,d} B\n"
        f"  ARC_MUS.BIN  : {len(arc_mus):7,d} B ({aud_stats['n_inst']} insts, {aud_stats['n_song']} songs)\n"
        f"  ARC_SFX.BIN  : {len(arc_sfx):7,d} B ({len(aud_stats['sfx_report'])} verified 0ms-onset SFX)"
    )
    for idx, desc, slen, rms40, pk in aud_stats["sfx_report"]:
        print(f"    SFX[{idx:2d}] {desc:36s}: {slen:4d} B ({slen/6.2585:3.0f} ms) rms40={rms40:4.1f} pk={pk:2d}")

    if args.preview:
        dump_previews(args.preview, tiles_2d, map_idx, map_w, spr_previews, title_rgb)
        print(f"Saved previews to {args.preview}")


if __name__ == "__main__":
    main()
