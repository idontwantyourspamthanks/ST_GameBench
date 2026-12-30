#!/usr/bin/env python3
"""Pure Atari ST Dungeon Master v1.2 DUNGEON.DAT library, compiler, validator & save extractor.

Verified byte-for-byte against originals/DMHAGA/FILES/DRD[0:0x82A2] (33,442 B).
Supports:
  - Byte-exact Dungeon parse() and serialize()
  - 5-bit TEXT_DATA encoder/decoder (matching live ESC29/ESC30 tables)
  - High-level floor/tile/object/mirror/actuator/monster/loot builder
  - Auto-LEVEL_DESCS compiler (mon, wall_gfx, floor_gfx, door_orn)
  - Validator (stairs alignment, start square, DB limits, 1 MB heap budget)
  - DMGAME.DAT XOR decryptor & DMIMPORT.TMP party carry-over exporter
"""
from __future__ import annotations

import struct
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

DB_SIZES = (4, 6, 4, 8, 16, 4, 4, 4, 4, 8, 4, 0, 0, 0, 8, 4)
DRD_DUNGEON_END = 0x82A2  # 33,442 B exact inside originals/DMHAGA/FILES/DRD
MAX_DUNGEON_SIZE = 34000  # conservative 1 MB STfm heap budget

# Verified tile types (byte >> 5)
TILE_WALL = 0
TILE_FLOOR = 1
TILE_PIT = 2
TILE_STAIRS = 3
TILE_DOOR = 4
TILE_TELE = 5
TILE_FALSE = 6

# Verified DB5 (weapons/torches, base=0x17, id = w2 & 0x7F)
DB5_TORCH = 2
DB5_DAGGER = 8
DB5_SWORD = 10
DB5_VORPAL_BLADE = 16
DB5_AXE = 18
DB5_MACE = 20
DB5_CLUB = 23

# Verified DB8 (potions, base=0x02, id = (w2 >> 8) & 0x7F, power = w2 & 0xFF)
DB8_YA_POTION = 12
DB8_EE_POTION = 13
DB8_VI_POTION = 14
DB8_WATER_FLASK = 15

# Verified DB10 (misc/keys/food, base=0x7F, id = w2 & 0x7F)
DB10_COMPASS = 0
DB10_WATERSKIN = 1
DB10_COPPER_COIN = 6
DB10_SILVER_COIN = 7
DB10_GOLD_COIN = 8
DB10_IRON_KEY = 9
DB10_TURQUOISE_KEY = 13
DB10_GOLD_KEY = 17
DB10_MASTER_KEY = 24
DB10_APPLE = 29
DB10_CORN = 30
DB10_BREAD = 31
DB10_CHEESE = 32
DB10_SCREAMER_SLICE = 33
DB10_DRUMSTICK = 35
DB10_DRAGON_STEAK = 36

# Verified keyhole icon values (from -$20ba(a4) table, used in DB3 atype=4: w2=(icon<<7)|4)
KEY_ICON_IRON = 0xB0
KEY_ICON_TURQUOISE = 0xB4
KEY_ICON_GOLD = 0xB8
KEY_ICON_MASTER = 0xBF

# Verified DB4 monster types (from DRD L1..L13 + DM 27-monster table)
MON_GIANT_SCORPION = 0
MON_SLIME_DEVIL = 1
MON_GIGGLER = 2
MON_WIZARD_EYE = 3
MON_PAIN_RAT = 4
MON_VEXIRK = 5
MON_SCREAMER = 6
MON_ROCKPILE = 7
MON_RUSTER = 8
MON_STONE_GOLEM = 9
MON_MUMMY = 10
MON_BLACK_FLAME = 11
MON_SKELETON = 12
MON_COUATL = 13
MON_GHOST = 14
MON_WORM = 15
MON_TROLIN = 16
MON_GIANT_WASP = 17
MON_ANIMATED_ARMOUR = 18
MON_MATERIALIZER = 19
MON_WATER_ELEMENTAL = 20
MON_OITU = 21
MON_DEMON = 22
MON_LORD_CHAOS = 23
MON_DRAGON = 24

MON_DEFAULT_HP = {
    MON_GIANT_SCORPION: 180,
    MON_SLIME_DEVIL: 238,
    MON_GIGGLER: 42,
    MON_PAIN_RAT: 120,
    MON_SCREAMER: 46,
    MON_ROCKPILE: 120,
    MON_MUMMY: 80,
    MON_SKELETON: 100,
    MON_GHOST: 137,
    MON_WORM: 180,
    MON_TROLIN: 75,
    MON_WATER_ELEMENTAL: 148,
}

# Verified wall/floor/door ornament IDs from DRD + -$1000(a4)/-$fc2(a4)/-$fc4(a4)
WGFX_ALCOVE = 1
WGFX_ALCOVE_VI = 2
WGFX_ALCOVE_ORNATE = 3
WGFX_KEYHOLE_IRON = 5
WGFX_TINY_SWITCH = 7      # hidden tiny brick/wall switch (35x in DRD)
WGFX_SMALL_SWITCH = 15
WGFX_ROUND_BTN = 16
WGFX_KEYHOLE_GOLD = 26
WGFX_KEYHOLE_TURQUOISE = 27
WGFX_KEYHOLE_MASTER = 31
WGFX_FOUNTAIN = 35        # water fountain (hardcoded in -$fc4(a4) = 35)
WGFX_TORCH_EMPTY = 38
WGFX_MIRROR = 43          # Champion Mirror (24/24 in DRD L0, layout=5)
WGFX_LEVER_DOWN = 44
WGFX_LEVER_UP = 45
WGFX_TORCH_LIT = 46
WGFX_SQUARE_BTN = 51
FGFX_PAD_SQUARE = 1       # standard square stone pressure pad (L0 (6,9), L1 (2,15))
FGFX_GRATE = 2
FGFX_PAD_SMALL = 4
FGFX_PAD_LARGE = FGFX_PAD_SQUARE
DORN_IRON_RING = 3
DORN_GRATE = 4
DORN_WOOD_BRACE = 7
DORN_WINDOW = 8

ESC29 = [chr(ord("a") + i) for i in range(24)] + [str(i) for i in range(8)]
ESC30 = ["?", "!", "THE ", "YOU "]


def encode_dm_text(text: str) -> list[int]:
    """Encode uppercase ASCII text (with '\\n', ' ', '.', '?', '!', 'THE ', 'YOU ') to u16 words (3 x 5-bit)."""
    codes: list[int] = []
    i = 0
    s = text.upper()
    while i < len(s):
        if s[i : i + 4] == "THE ":
            codes.extend((30, 2))
            i += 4
            continue
        if s[i : i + 4] == "YOU ":
            codes.extend((30, 3))
            i += 4
            continue
        ch = s[i]
        i += 1
        if "A" <= ch <= "Z":
            codes.append(ord(ch) - ord("A"))
        elif ch == " ":
            codes.append(26)
        elif ch == ".":
            codes.append(27)
        elif ch == "\n":
            codes.append(28)
        elif ch == "?":
            codes.extend((30, 0))
        elif ch == "!":
            codes.extend((30, 1))
        elif ch in "01234567":
            codes.extend((29, 24 + ord(ch) - ord("0")))
        else:
            codes.append(26)
    codes.append(31)
    while len(codes) % 3 != 0:
        codes.append(31)
    words: list[int] = []
    for k in range(0, len(codes), 3):
        words.append((codes[k] << 10) | (codes[k + 1] << 5) | codes[k + 2])
    return words


def decode_dm_text(words: list[int], word_off: int) -> str:
    """Decode packed 5-bit words starting at word_off."""
    out: list[str] = []
    esc = 0
    for w in words[word_off:]:
        for c in ((w >> 10) & 31, (w >> 5) & 31, w & 31):
            if esc == 30:
                out.append(ESC30[c] if c < len(ESC30) else "")
                esc = 0
            elif esc == 29:
                out.append(ESC29[c].upper() if c < len(ESC29) else "")
                esc = 0
            elif c == 31:
                return "".join(out)
            elif c in (29, 30):
                esc = c
            elif c == 28:
                out.append("\n")
            elif c == 27:
                out.append(".")
            elif c == 26:
                out.append(" ")
            elif 0 <= c < 26:
                out.append(chr(ord("A") + c))
    return "".join(out)


def encode_mirror_text(
    name: str,
    title: str,
    gender: str = "M",
    hp: int = 75,
    stamina: int = 60,
    mana: int = 20,
    luck: int = 40,
    strength: int = 45,
    dexterity: int = 42,
    wisdom: int = 40,
    vitality: int = 42,
    anti_magic: int = 38,
    anti_fire: int = 40,
    skills: tuple[int, ...] | None = None,
) -> str:
    """Encode DM Champion Mirror DB2 text (base-16 A=0..P=15 lines matching HALK/DAROOU)."""
    def b16(val: int, width: int) -> str:
        val = max(0, min((1 << (4 * width)) - 1, val))
        return "".join(chr(ord("A") + ((val >> (4 * (width - 1 - k))) & 0xF)) for k in range(width))

    # DM stores 16 skill nibbles (4 hidden + 12 skills? Wait: HALK has 'EAEAAAAAAAAAAAAA' = 16 chars)
    if skills is None:
        sk = "CACAAAAAAAAAAAAA"
    else:
        sk = "".join(chr(ord("A") + max(0, min(15, v))) for v in skills).ljust(16, "A")[:16]
    line4 = b16(hp, 4) + b16(stamina * 10, 4) + b16(mana, 4)
    line5 = "".join(b16(x, 2) for x in (luck, strength, dexterity, wisdom, vitality, anti_magic, anti_fire))
    return f"{name.upper()}\n{title.upper()}\n\n{gender.upper()[0]}\n{line4}\n{line5}\n{sk}"


def make_oid(db: int, idx: int, side: int = 0) -> int:
    return ((side & 3) << 14) | ((db & 15) << 10) | (idx & 0x3FF)


@dataclass
class LevelDesc:
    map_off: int = 0
    raw_mid: bytes = b"\x00\x00\x00\x00"  # bytes +2..+5
    x_off: int = 0
    y_off: int = 0
    width: int = 16
    height: int = 16
    lvl_num: int = 0
    n_rflr: int = 0
    n_flr: int = 0
    n_rwall: int = 0
    n_wall: int = 0
    difficulty: int = 0
    n_dorn_hi: int = 0  # bits 8..11 of w12
    n_dorn: int = 0
    n_mon: int = 0
    door2: int = 1
    door1: int = 0
    floor_set: int = 0
    wall_set: int = 0

    @classmethod
    def from_bytes(cls, b: bytes) -> "LevelDesc":
        map_off = struct.unpack_from(">H", b, 0)[0]
        raw_mid = bytes(b[2:6])
        x_off, y_off = b[6], b[7]
        w8, w10, w12, w14 = struct.unpack_from(">4H", b, 8)
        return cls(
            map_off=map_off,
            raw_mid=raw_mid,
            x_off=x_off,
            y_off=y_off,
            width=((w8 >> 6) & 31) + 1,
            height=((w8 >> 11) & 31) + 1,
            lvl_num=w8 & 63,
            n_rflr=(w10 >> 12) & 15,
            n_flr=(w10 >> 8) & 15,
            n_rwall=(w10 >> 4) & 15,
            n_wall=w10 & 15,
            difficulty=(w12 >> 12) & 15,
            n_dorn_hi=(w12 >> 8) & 15,
            n_mon=(w12 >> 4) & 15,
            n_dorn=w12 & 15,
            door2=(w14 >> 12) & 15,
            door1=(w14 >> 8) & 15,
            floor_set=(w14 >> 4) & 15,
            wall_set=w14 & 15,
        )

    def to_bytes(self) -> bytes:
        w8 = ((self.height - 1) << 11) | ((self.width - 1) << 6) | (self.lvl_num & 63)
        w10 = (self.n_rflr << 12) | (self.n_flr << 8) | (self.n_rwall << 4) | self.n_wall
        w12 = (self.difficulty << 12) | (self.n_dorn_hi << 8) | (self.n_mon << 4) | self.n_dorn
        w14 = (self.door2 << 12) | (self.door1 << 8) | (self.floor_set << 4) | self.wall_set
        return struct.pack(">H", self.map_off) + self.raw_mid + struct.pack(">BB4H", self.x_off, self.y_off, w8, w10, w12, w14)


@dataclass
class Dungeon:
    seed: int = 0x0063
    pad: int = 0
    start_x: int = 1
    start_y: int = 1
    start_dir: int = 2
    descs: list[LevelDesc] = field(default_factory=list)
    col_obj_idx: list[int] = field(default_factory=list)
    obj_list: list[int] = field(default_factory=list)
    text_words: list[int] = field(default_factory=list)
    dbs: list[list[bytes]] = field(default_factory=lambda: [[] for _ in range(16)])
    level_tiles: list[bytearray] = field(default_factory=list)   # w*h column-major per level
    level_tails: list[bytes] = field(default_factory=list)       # trailing allow-list bytes per level

    @classmethod
    def parse(cls, data: bytes) -> "Dungeon":
        w = struct.unpack_from(">22H", data, 0)
        seed, map_sz = w[0], w[1]
        n_lvl, pad = data[4], data[5]
        txt_wc, start_pos, obj_wc = w[3], w[4], w[5]
        db_counts = w[6:22]
        off = 44
        descs = [LevelDesc.from_bytes(data[off + i * 16 : off + (i + 1) * 16]) for i in range(n_lvl)]
        off += n_lvl * 16
        n_cols = sum(d.width for d in descs)
        col_obj_idx = list(struct.unpack_from(f">{n_cols}H", data, off))
        off += n_cols * 2
        obj_list = list(struct.unpack_from(f">{obj_wc}H", data, off))
        off += obj_wc * 2
        text_words = list(struct.unpack_from(f">{txt_wc}H", data, off))
        off += txt_wc * 2
        dbs: list[list[bytes]] = []
        for i, c in enumerate(db_counts):
            sz = DB_SIZES[i]
            recs = [bytes(data[off + j * sz : off + (j + 1) * sz]) for j in range(c)] if sz else []
            dbs.append(recs)
            off += c * sz
        map_data = data[off : off + map_sz]
        assert len(map_data) == map_sz, f"Truncated map_data: {len(map_data)} != {map_sz}"
        level_tiles: list[bytearray] = []
        level_tails: list[bytes] = []
        for i, d in enumerate(descs):
            nxt = descs[i + 1].map_off if i + 1 < n_lvl else map_sz
            chunk = map_data[d.map_off : nxt]
            tlen = d.width * d.height
            level_tiles.append(bytearray(chunk[:tlen]))
            level_tails.append(bytes(chunk[tlen:]))
        return cls(
            seed=seed,
            pad=pad,
            start_x=start_pos & 31,
            start_y=(start_pos >> 5) & 31,
            start_dir=(start_pos >> 10) & 3,
            descs=descs,
            col_obj_idx=col_obj_idx,
            obj_list=obj_list,
            text_words=text_words,
            dbs=dbs,
            level_tiles=level_tiles,
            level_tails=level_tails,
        )

    def serialize(self) -> bytes:
        map_parts: list[bytes] = []
        cur = 0
        for d, tiles, tail in zip(self.descs, self.level_tiles, self.level_tails):
            assert len(tiles) == d.width * d.height
            d.map_off = cur
            chunk = bytes(tiles) + bytes(tail)
            map_parts.append(chunk)
            cur += len(chunk)
        map_data = b"".join(map_parts)
        n_lvl = len(self.descs)
        start_pos = ((self.start_dir & 3) << 10) | ((self.start_y & 31) << 5) | (self.start_x & 31)
        db_counts = [len(self.dbs[i]) for i in range(16)]
        hdr = struct.pack(
            ">HHBBHHH16H",
            self.seed,
            len(map_data),
            n_lvl,
            self.pad,
            len(self.text_words),
            start_pos,
            len(self.obj_list),
            *db_counts,
        )
        out = bytearray(hdr)
        for d in self.descs:
            out.extend(d.to_bytes())
        out.extend(struct.pack(f">{len(self.col_obj_idx)}H", *self.col_obj_idx))
        out.extend(struct.pack(f">{len(self.obj_list)}H", *self.obj_list))
        out.extend(struct.pack(f">{len(self.text_words)}H", *self.text_words))
        for i in range(16):
            for rec in self.dbs[i]:
                assert len(rec) == DB_SIZES[i], f"DB{i} rec len {len(rec)} != {DB_SIZES[i]}"
                out.extend(rec)
        out.extend(map_data)
        return bytes(out)


class DungeonBuilder:
    """Ergonomic builder that compiles clean, validated Atari ST v1.2 DUNGEON.DAT files."""

    def __init__(self, seed: int = 0x0063) -> None:
        self.seed = seed
        self.start_x = 1
        self.start_y = 1
        self.start_dir = 2
        self.levels: list[dict[str, Any]] = []
        self.dbs: list[list[bytes]] = [[] for _ in range(16)]
        self.text_words: list[int] = []
        self._text_cache: dict[str, int] = {}

    def add_level(
        self,
        width: int,
        height: int,
        x_off: int = 0,
        y_off: int = 0,
        difficulty: int = 0,
        door1: int = 0,
        door2: int = 1,
        wall_set: int = 0,
        floor_set: int = 0,
    ) -> int:
        lv = len(self.levels)
        self.levels.append({
            "w": width,
            "h": height,
            "x_off": x_off,
            "y_off": y_off,
            "lvl_num": lv,
            "diff": difficulty,
            "door1": door1,
            "door2": door2,
            "wall_set": wall_set,
            "floor_set": floor_set,
            "tiles": bytearray([0] * (width * height)),  # default solid wall
            "objs": {},  # (x, y) -> list[oid]
            "mon_types": [],
            "wall_gfx": [],
            "floor_gfx": [],
            "door_orn": [],
            "wall_gfx_patches": [],  # (db3_idx, raw_gfx_id)
            "floor_gfx_patches": [], # (db3_idx, raw_gfx_id)
        })
        return lv

    def set_start(self, x: int, y: int, direction: int = 2) -> None:
        self.start_x, self.start_y, self.start_dir = x, y, direction

    def _idx(self, lv: int, x: int, y: int) -> int:
        lvl = self.levels[lv]
        assert 0 <= x < lvl["w"] and 0 <= y < lvl["h"], f"OOB L{lv} ({x},{y})"
        return x * lvl["h"] + y

    def set_tile(self, lv: int, x: int, y: int, tile_type: int, flags: int = 0) -> None:
        self.levels[lv]["tiles"][self._idx(lv, x, y)] = ((tile_type & 7) << 5) | (flags & 0x0F)

    def get_tile(self, lv: int, x: int, y: int) -> int:
        return self.levels[lv]["tiles"][self._idx(lv, x, y)]

    def fill_rect(self, lv: int, x0: int, y0: int, x1: int, y1: int, tile_type: int, flags: int = 0) -> None:
        for x in range(x0, x1 + 1):
            for y in range(y0, y1 + 1):
                self.set_tile(lv, x, y, tile_type, flags)

    def _link_obj(self, lv: int, x: int, y: int, oid: int) -> None:
        self._idx(lv, x, y)
        self.levels[lv]["objs"].setdefault((x, y), []).append(oid)

    def _ensure_list(self, lst: list[int], val: int, limit: int = 15) -> int:
        if val in lst:
            return lst.index(val) + 1
        assert len(lst) < limit, f"Allow-list overflow ({limit}): {lst} + {val}"
        lst.append(val)
        return len(lst)

    def add_text(self, text: str) -> int:
        key = text.upper()
        if key in self._text_cache:
            return self._text_cache[key]
        woff = len(self.text_words)
        self.text_words.extend(encode_dm_text(key))
        self._text_cache[key] = woff
        return woff

    def add_db_rec(self, db: int, rec: bytes) -> int:
        assert len(rec) == DB_SIZES[db]
        idx = len(self.dbs[db])
        assert idx < 1024, f"DB{db} exceeded 1024 records"
        self.dbs[db].append(rec)
        return idx

    def place_door(self, lv: int, x: int, y: int, ew: bool = True, closed: bool = True,
                   door_type: int = 0, ornament: int | None = None, button: bool = False,
                   chop: bool = True, bash: bool = False) -> int:
        # Tile bit3=EW (1), bits 0..2=state (4=closed, 0=open)
        flags = (0x08 if ew else 0x00) | (4 if closed else 0)
        self.set_tile(lv, x, y, TILE_DOOR, flags)
        orn_slot = 0 if ornament is None else self._ensure_list(self.levels[lv]["door_orn"], ornament)
        w2 = (door_type & 1) | ((orn_slot & 15) << 1) | ((1 if button else 0) << 6) | ((1 if chop else 0) << 7) | ((1 if bash else 0) << 8)
        idx = self.add_db_rec(0, struct.pack(">HH", 0xFFFE, w2))
        self._link_obj(lv, x, y, make_oid(0, idx, 0))
        return idx

    def place_stairs(self, lv: int, x: int, y: int, up: bool = False, ew: bool = False) -> None:
        flags = (0x04 if up else 0x00) | (0x08 if ew else 0x00)
        self.set_tile(lv, x, y, TILE_STAIRS, flags)

    def place_pit(self, lv: int, x: int, y: int, open_pit: bool = True, invisible: bool = False, imaginary: bool = False) -> None:
        flags = (0x08 if open_pit else 0) | (0x04 if invisible else 0) | (0x01 if imaginary else 0)
        self.set_tile(lv, x, y, TILE_PIT, flags)

    def place_false_wall(self, lv: int, x: int, y: int, open_now: bool = False, imaginary: bool = False) -> None:
        flags = (0x04 if open_now else 0) | (0x01 if imaginary else 0)
        self.set_tile(lv, x, y, TILE_FALSE, flags)

    def place_teleporter(self, lv: int, x: int, y: int, dst_lv: int, dst_x: int, dst_y: int,
                         rotation: int = 0, visible_haze: bool = True, open_now: bool = True,
                         scope: int = 2) -> int:
        # Tile bit3=open, bit2=blue haze
        flags = (0x08 if open_now else 0) | (0x04 if visible_haze else 0)
        self.set_tile(lv, x, y, TILE_TELE, flags)
        w2 = (dst_x & 31) | ((dst_y & 31) << 5) | ((rotation & 3) << 10) | ((scope & 3) << 13)
        w4 = (dst_lv & 0x3F) << 8
        idx = self.add_db_rec(1, struct.pack(">HHH", 0xFFFE, w2, w4))
        self._link_obj(lv, x, y, make_oid(1, idx, 0))
        return idx

    def place_wall_text(self, lv: int, x: int, y: int, side: int, text: str, visible: bool = True) -> int:
        woff = self.add_text(text)
        w2 = ((woff & 0x1FFF) << 3) | (1 if visible else 0)
        idx = self.add_db_rec(2, struct.pack(">HH", 0xFFFE, w2))
        self._link_obj(lv, x, y, make_oid(2, idx, side))
        return idx

    def place_actuator(self, lv: int, x: int, y: int, side: int, atype: int, value: int = 0,
                       target_x: int = 0, target_y: int = 0, target_face: int = 0,
                       action: int = 0, once: bool = False, delay: int = 1, sound: bool = False,
                       gfx_id: int = 0, is_wall: bool = True, invert: bool = False,
                       local_target: bool = False, extra_w4: int = 0) -> int:
        w2 = ((value & 0x1FF) << 7) | (atype & 0x7F)
        # Verified TriggerActuator ($01d4ec) / ClickWallActuator ($01d7e0):
        #   w4: bits 12..15 = gfx slot (patched during compile), bit 11 = local_target,
        #       bits 7..10 = delay (0..15), bit 6 = sound, bit 5 = invert,
        #       bits 3..4 = action (0=set/open, 1=clear/close, 2=toggle, 3=hold), bit 2 = once
        #   w6: (target_y << 11) | (target_x << 6) | (target_face << 4)
        w4 = (
            ((1 if local_target else 0) << 11)
            | ((delay & 15) << 7)
            | ((1 if sound else 0) << 6)
            | ((1 if invert else 0) << 5)
            | ((action & 3) << 3)
            | ((1 if once else 0) << 2)
            | extra_w4
        )
        w6 = ((target_y & 31) << 11) | ((target_x & 31) << 6) | ((target_face & 3) << 4)
        idx = self.add_db_rec(3, struct.pack(">4H", 0xFFFE, w2, w4, w6))
        if gfx_id > 0:
            if is_wall:
                self.levels[lv]["wall_gfx_patches"].append((idx, gfx_id))
            else:
                self.levels[lv]["floor_gfx_patches"].append((idx, gfx_id))
        self._link_obj(lv, x, y, make_oid(3, idx, side))
        return idx

    def place_champion_mirror(self, lv: int, wx: int, wy: int, side: int,
                              name: str, title: str, gender: str = "M",
                              hp: int = 80, stamina: int = 65, mana: int = 25,
                              luck: int = 45, strength: int = 48, dexterity: int = 44,
                              wisdom: int = 42, vitality: int = 45,
                              anti_magic: int = 40, anti_fire: int = 42,
                              skills: tuple[int, ...] | None = None,
                              portrait_id: int = 0) -> int:
        # Match verified L0 (7,8)/(7,9) HALK mirror layout:
        #   wall tile (wx, wy) side -> DB3(atype=127, value=portrait_id, w4=slot|0x0080, w6=(wy<<11)|(wx<<6)|(side<<4))
        #   facing floor tile -> DB2(visible=0, text=encode_mirror_text(...))
        dxy = ((0, -1), (1, 0), (0, 1), (-1, 0))
        fx, fy = wx + dxy[side][0], wy + dxy[side][1]
        db3_idx = self.place_actuator(
            lv, wx, wy, side, atype=127, value=portrait_id,
            target_x=wx, target_y=wy, target_face=side,
            action=0, once=False, delay=1, sound=False, gfx_id=WGFX_MIRROR, is_wall=True,
        )
        mtxt = encode_mirror_text(
            name, title, gender, hp, stamina, mana,
            luck, strength, dexterity, wisdom, vitality, anti_magic, anti_fire, skills,
        )
        self.place_wall_text(lv, fx, fy, side=0, text=mtxt, visible=False)
        return db3_idx

    def place_button(self, lv: int, wx: int, wy: int, side: int, target_x: int, target_y: int,
                     action: int = 2, gfx_id: int = WGFX_SQUARE_BTN, sound: bool = True,
                     once: bool = False, delay: int = 1) -> int:
        return self.place_actuator(
            lv, wx, wy, side, atype=1, value=0,
            target_x=target_x, target_y=target_y, action=action,
            sound=sound, once=once, delay=delay, gfx_id=gfx_id, is_wall=True,
        )

    def place_pressure_pad(self, lv: int, x: int, y: int, target_x: int, target_y: int,
                           action: int = 0, visible: bool = True, once: bool = False,
                           party_only: bool = True, gfx_id: int = FGFX_PAD_SQUARE) -> int:
        # atype=3 = triggered by party stepping on (verified L0 (6,9) w2=0x0003, w4=0x40c0!)
        return self.place_actuator(
            lv, x, y, side=0, atype=3, value=0,
            target_x=target_x, target_y=target_y, action=action,
            once=once, delay=1, sound=True, gfx_id=(gfx_id if visible else 0), is_wall=False,
        )

    def place_keyhole(self, lv: int, wx: int, wy: int, side: int, key_icon: int,
                      target_x: int, target_y: int, action: int = 0,
                      once: bool = True, gfx_id: int = WGFX_KEYHOLE_GOLD) -> int:
        return self.place_actuator(
            lv, wx, wy, side, atype=4, value=key_icon,
            target_x=target_x, target_y=target_y, action=action,
            once=once, delay=1, sound=True, gfx_id=gfx_id, is_wall=True,
        )

    def place_monster_generator(self, lv: int, x: int, y: int, mon_type: int, count: int = 1,
                                delay: int = 4) -> int:
        self._ensure_list(self.levels[lv]["mon_types"], mon_type)
        # Verify against L2 (24,28) w2=0x0806 w4=0x0d00 w6=0x8d00
        return self.place_actuator(
            lv, x, y, side=0, atype=6, value=count,
            target_x=mon_type, target_y=0, delay=delay, gfx_id=0, is_wall=False,
        )

    def place_fountain(self, lv: int, wx: int, wy: int, side: int) -> int:
        return self.place_actuator(
            lv, wx, wy, side, atype=0, value=0,
            target_x=wx, target_y=wy, action=0, delay=1, sound=False, once=False,
            gfx_id=WGFX_FOUNTAIN, is_wall=True,
        )

    def place_monster(self, lv: int, x: int, y: int, mon_type: int, hp: int | None = None,
                      side: int = 0, extra_item_oid: int = 0xFFFE) -> int:
        self._ensure_list(self.levels[lv]["mon_types"], mon_type)
        base_hp = MON_DEFAULT_HP.get(mon_type, 80) if hp is None else hp
        rec = struct.pack(">HHBB4HH", 0xFFFE, extra_item_oid, mon_type & 0xFF, 0xFF, base_hp, base_hp, base_hp, base_hp, 0x0400)
        idx = self.add_db_rec(4, rec)
        self._link_obj(lv, x, y, make_oid(4, idx, side))
        return idx

    def make_weapon_oid(self, weapon_id: int, side: int = 0, charges: int = 0) -> int:
        w2 = (weapon_id & 0x7F) | ((charges & 0x0F) << 10)
        return make_oid(5, self.add_db_rec(5, struct.pack(">HH", 0xFFFE, w2)), side)

    def place_weapon(self, lv: int, x: int, y: int, weapon_id: int, side: int = 0, charges: int = 0) -> int:
        oid = self.make_weapon_oid(weapon_id, side, charges)
        self._link_obj(lv, x, y, oid)
        return oid

    def make_potion_oid(self, potion_id: int, power: int = 120, side: int = 0) -> int:
        w2 = ((potion_id & 0x7F) << 8) | (power & 0xFF)
        return make_oid(8, self.add_db_rec(8, struct.pack(">HH", 0xFFFE, w2)), side)

    def place_potion(self, lv: int, x: int, y: int, potion_id: int, power: int = 120, side: int = 0) -> int:
        oid = self.make_potion_oid(potion_id, power, side)
        self._link_obj(lv, x, y, oid)
        return oid

    def make_misc_oid(self, misc_id: int, side: int = 0, subtype: int = 0) -> int:
        w2 = (misc_id & 0x7F) | 0x80 | ((subtype & 3) << 14)
        return make_oid(10, self.add_db_rec(10, struct.pack(">HH", 0xFFFE, w2)), side)

    def place_misc(self, lv: int, x: int, y: int, misc_id: int, side: int = 0, subtype: int = 0) -> int:
        oid = self.make_misc_oid(misc_id, side, subtype)
        self._link_obj(lv, x, y, oid)
        return oid

    def place_chest(self, lv: int, x: int, y: int, item_oids: list[int], side: int = 0) -> int:
        head = 0xFFFE
        for oid in reversed(item_oids):
            db = (oid >> 10) & 15
            ri = oid & 0x3FF
            old = self.dbs[db][ri]
            self.dbs[db][ri] = struct.pack(">H", head) + old[2:]
            head = oid
        idx = self.add_db_rec(9, struct.pack(">HHHH", 0xFFFE, head, 0, 0))
        self._link_obj(lv, x, y, make_oid(9, idx, side))
        return idx

    def compile(self) -> Dungeon:
        """Auto-compile LEVEL_DESCS allow-lists, COL_OBJ_IDX, OBJ_LIST, and validate everything."""
        col_obj_idx: list[int] = []
        obj_list: list[int] = []
        descs: list[LevelDesc] = []
        tiles_all: list[bytearray] = []
        tails_all: list[bytes] = []

        # Work on copies of DB3 so patching graphic slots is idempotent
        db3_work = [bytearray(r) for r in self.dbs[3]]

        for lv, lvl in enumerate(self.levels):
            w, h = lvl["w"], lvl["h"]
            tiles = bytearray(lvl["tiles"])
            wall_gfx = list(lvl["wall_gfx"])
            floor_gfx = list(lvl["floor_gfx"])
            mon_types = list(lvl["mon_types"])
            door_orn = list(lvl["door_orn"])

            # Patch DB3 graphic slot indices (bits 12..15 of w4)
            for db3_idx, raw_gid in lvl["wall_gfx_patches"]:
                slot = self._ensure_list(wall_gfx, raw_gid)
                w4 = struct.unpack_from(">H", db3_work[db3_idx], 4)[0]
                w4 = (w4 & 0x0FFF) | ((slot & 0xF) << 12)
                struct.pack_into(">H", db3_work[db3_idx], 4, w4)
            for db3_idx, raw_gid in lvl["floor_gfx_patches"]:
                slot = self._ensure_list(floor_gfx, raw_gid)
                w4 = struct.unpack_from(">H", db3_work[db3_idx], 4)[0]
                w4 = (w4 & 0x0FFF) | ((slot & 0xF) << 12)
                struct.pack_into(">H", db3_work[db3_idx], 4, w4)

            # Link objects per column-major tile and set bit 4
            for x in range(w):
                col_obj_idx.append(len(obj_list))
                for y in range(h):
                    chain = lvl["objs"].get((x, y))
                    if not chain:
                        tiles[x * h + y] &= ~0x10
                        continue
                    tiles[x * h + y] |= 0x10
                    obj_list.extend(chain[0:1])
                    for a_oid, b_oid in zip(chain, chain[1:]):
                        adb, ari = (a_oid >> 10) & 15, a_oid & 0x3FF
                        if adb == 3:
                            struct.pack_into(">H", db3_work[ari], 0, b_oid)
                        else:
                            old = self.dbs[adb][ari]
                            self.dbs[adb][ari] = struct.pack(">H", b_oid) + old[2:]
                    last = chain[-1]
                    ldb, lri = (last >> 10) & 15, last & 0x3FF
                    if ldb == 3:
                        struct.pack_into(">H", db3_work[lri], 0, 0xFFFE)
                    else:
                        old = self.dbs[ldb][lri]
                        self.dbs[ldb][lri] = struct.pack(">H", 0xFFFE) + old[2:]

            tail = bytes(mon_types + wall_gfx + floor_gfx + door_orn)
            descs.append(LevelDesc(
                x_off=lvl["x_off"],
                y_off=lvl["y_off"],
                width=w,
                height=h,
                lvl_num=lv,
                n_rflr=0,
                n_flr=len(floor_gfx),
                n_rwall=0,
                n_wall=len(wall_gfx),
                difficulty=lvl["diff"],
                n_dorn=len(door_orn),
                n_mon=len(mon_types),
                door2=lvl["door2"],
                door1=lvl["door1"],
                floor_set=lvl["floor_set"],
                wall_set=lvl["wall_set"],
            ))
            tiles_all.append(tiles)
            tails_all.append(tail)

        dbs_out = [list(self.dbs[i]) for i in range(16)]
        dbs_out[3] = [bytes(r) for r in db3_work]
        dun = Dungeon(
            seed=self.seed,
            start_x=self.start_x,
            start_y=self.start_y,
            start_dir=self.start_dir,
            descs=descs,
            col_obj_idx=col_obj_idx,
            obj_list=obj_list,
            text_words=list(self.text_words),
            dbs=dbs_out,
            level_tiles=tiles_all,
            level_tails=tails_all,
        )
        self.validate(dun)
        return dun

    @staticmethod
    def validate(dun: Dungeon) -> None:
        assert 1 <= len(dun.descs) <= 14, f"n_lvl={len(dun.descs)} out of 1..14"
        d0 = dun.descs[0]
        assert 0 <= dun.start_x < d0.width and 0 <= dun.start_y < d0.height, "start OOB"
        st_tile = dun.level_tiles[0][dun.start_x * d0.height + dun.start_y] >> 5
        assert st_tile in (TILE_FLOOR, TILE_STAIRS, TILE_TELE), f"start tile type {st_tile} not walkable"
        # Check stairs down on Floor N align with stairs up on Floor N+1
        for lv in range(len(dun.descs) - 1):
            dl, dn = dun.descs[lv], dun.descs[lv + 1]
            tl, tn = dun.level_tiles[lv], dun.level_tiles[lv + 1]
            for x in range(dl.width):
                for y in range(dl.height):
                    b = tl[x * dl.height + y]
                    if (b >> 5) == TILE_STAIRS and not (b & 4):
                        nx = x + dl.x_off - dn.x_off
                        ny = y + dl.y_off - dn.y_off
                        assert 0 <= nx < dn.width and 0 <= ny < dn.height, (
                            f"Stairs down L{lv} ({x},{y}) -> L{lv+1} ({nx},{ny}) OOB"
                        )
                        nb = tn[nx * dn.height + ny]
                        assert (nb >> 5) == TILE_STAIRS and (nb & 4), (
                            f"Stairs down L{lv} ({x},{y}) -> L{lv+1} ({nx},{ny}) missing matching stairs up (byte={nb:#x})"
                        )
        # DM engine invariant: graphic #$1a (champion portraits) only loads on levels with n_mon == 0
        col_off = 0
        for lv, dl in enumerate(dun.descs):
            tl = dun.level_tiles[lv]
            for x in range(dl.width):
                ci = dun.col_obj_idx[col_off + x]
                for y in range(dl.height):
                    if not (tl[x * dl.height + y] & 0x10):
                        continue
                    oid = dun.obj_list[ci]
                    ci += 1
                    while oid != 0xFFFE:
                        db, ri = (oid >> 10) & 15, oid & 0x3FF
                        rec = dun.dbs[db][ri]
                        if db == 3 and (struct.unpack_from(">H", rec, 2)[0] & 0x7F) == 127:
                            assert dl.n_mon == 0, (
                                f"Champion Mirror on L{lv} ({x},{y}) requires n_mon == 0 (found n_mon={dl.n_mon})"
                            )
                        oid = struct.unpack_from(">H", rec, 0)[0]
            col_off += dl.width
        raw = dun.serialize()
        assert len(raw) <= MAX_DUNGEON_SIZE, f"DUNGEON.DAT too big: {len(raw)} > {MAX_DUNGEON_SIZE}"


# ============================================================================
# DMGAME.DAT XOR Decryptor & DMIMPORT.TMP Party Carry-Over Exporter
# ============================================================================
def _xor_block(buf: bytearray, key: int) -> int:
    """Exact port of DM $02775a (modifies buf in-place, returns checksum)."""
    assert len(buf) % 2 == 0
    wc = len(buf) // 2
    csum = key & 0xFFFF
    d7 = key & 0xFFFF
    for i in range(wc):
        w = struct.unpack_from(">H", buf, i * 2)[0]
        csum = (csum + w) & 0xFFFF
        w ^= d7
        struct.pack_into(">H", buf, i * 2, w)
        csum = (csum + w) & 0xFFFF
        d7 = (d7 + (wc - i)) & 0xFFFF
    return csum


def decrypt_dmgame(raw: bytes) -> dict[str, Any]:
    """Exact port of DM LoadGame ($029016..$029184)."""
    hdr = bytearray(raw[:512])
    d6 = 0
    for k in range(32):
        w0, w1, w2, w3 = struct.unpack_from(">4H", hdr, k * 8)
        d6 = (d6 + w0) & 0xFFFF
        d6 ^= w1
        d6 = (d6 - w2) & 0xFFFF
        d6 ^= w3
    seed = struct.unpack_from(">H", hdr, 0x14)[0]
    body_hdr = bytearray(hdr[256:512])
    _xor_block(body_hdr, seed)
    d5 = sum(struct.unpack(">128H", body_hdr)) & 0xFFFF
    if d5 != d6:
        raise ValueError(f"DMGAME.DAT header checksum mismatch: {d5:#x} != {d6:#x}")

    # Offsets inside body_hdr (which is -$182(a6) in LoadGame; -$14c = +0x36, -$12c = +0x56)
    block_keys = struct.unpack_from(">5H", body_hdr, 0x36)
    block_sums = struct.unpack_from(">5H", body_hdr, 0x56)
    pos = 512

    def read_blk(idx: int, nbytes: int) -> bytes:
        nonlocal pos
        b = bytearray(raw[pos : pos + nbytes])
        pos += nbytes
        if len(b) != nbytes:
            raise ValueError(f"Truncated DMGAME.DAT block {idx}: {len(b)} != {nbytes}")
        cs = _xor_block(b, block_keys[idx])
        if cs != block_sums[idx]:
            raise ValueError(f"DMGAME.DAT block {idx} checksum mismatch: {cs:#x} != {block_sums[idx]:#x}")
        return bytes(b)

    # Exact globals layout from SaveGame $2863c..$286ae (relative to -$86(a6)):
    #   +0x00: -$2bc2 game_tick (u32), +0x0a: -$2bb0 n_champs (u16),
    #   +0x1c: -$30b8 n_q (u16), +0x2e: -$30ce n_timers (u16)
    g0 = read_blk(0, 0x80)
    n_champs = struct.unpack_from(">H", g0, 0x0A)[0]
    n_q = struct.unpack_from(">H", g0, 0x1C)[0]
    n_timers = struct.unpack_from(">H", g0, 0x2E)[0]
    read_blk(1, n_timers * 16)
    champs_raw = read_blk(2, 0xD00)
    read_blk(3, n_q * 10)
    read_blk(4, n_q * 2)
    dun = Dungeon.parse(raw[pos:])
    return {
        "game_tick": struct.unpack_from(">I", g0, 0)[0],
        "n_champions": n_champs,
        "champions": [champs_raw[i * 0x320 : (i + 1) * 0x320] for i in range(n_champs)],
        "dungeon": dun,
    }


def extract_party_from_save(save_path: Path, out_path: Path, keep_gear: bool = True) -> dict[str, Any]:
    """Decrypt DMGAME.DAT and export DMIMPORT.TMP ('DMIP') for map_newgame_hook."""
    info = decrypt_dmgame(save_path.read_bytes())
    dun: Dungeon = info["dungeon"]
    n_ch = min(4, info["n_champions"])
    items: list[tuple[int, int, int, int, bytes]] = []  # (champ, slot, db, flags, rec8)
    names: list[str] = []

    if n_ch < 1:
        raise ValueError("DMGAME.DAT has 0 champions")

    for ci in range(n_ch):
        ch = info["champions"][ci]
        nm = ch[0:8].split(b"\x00", 1)[0].decode("ascii", "replace")
        names.append(nm)
        if not keep_gear:
            continue
        for si in range(30):
            oid = struct.unpack_from(">H", ch, 0xD4 + si * 2)[0]
            if oid in (0xFFFF, 0xFFFE):
                continue
            db = (oid >> 10) & 15
            ri = oid & 0x3FF
            # Skip DB7 scrolls (stale TEXT_DATA offsets) and DB10 keys (id 9..24)
            if db not in (5, 6, 8, 9, 10) or ri >= len(dun.dbs[db]):
                continue
            rec = dun.dbs[db][ri]
            if db == 10:
                mid = struct.unpack_from(">H", rec, 2)[0] & 0x7F
                if 9 <= mid <= 24:
                    continue
            if db == 9:
                # Flatten chest -> place empty chest? Skip nested or keep empty; here skip chest wrapper and unpack contents into free slots if desired
                continue
            payload = rec[2:] + b"\x00" * (8 - (len(rec) - 2))
            items.append((ci, si, db, 0, payload[:8]))

    out = bytearray(struct.pack(">4sHHHH", b"DMIP", n_ch, 1 if keep_gear else 0, len(items), 0))
    for ci in range(n_ch):
        out.extend(info["champions"][ci])
    for ci, si, db, fl, rec8 in items:
        out.extend(struct.pack(">BBBB", ci, si, db, fl) + rec8)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(bytes(out))
    return {"names": names, "n_champions": n_ch, "n_items": len(items), "size": len(out)}


def _self_test() -> None:
    drd_path = Path(__file__).resolve().parent.parent / "originals" / "DMHAGA" / "FILES" / "DRD"
    orig = drd_path.read_bytes()[:DRD_DUNGEON_END]
    dun = Dungeon.parse(orig)
    rebuilt = dun.serialize()
    assert rebuilt == orig, f"Round-trip mismatch: {len(rebuilt)} vs {len(orig)}"
    # Text encode/decode round-trip check
    sample = "THE CRYPT OF ASHES\nCHAMPION OF THE CRYPT\nYOU WIN!"
    assert decode_dm_text(encode_dm_text(sample), 0) == sample
    # Mirror decode sanity
    mt = encode_mirror_text("TORIN", "THE GUARDIAN", "M", hp=90, stamina=80, mana=10)
    assert decode_dm_text(encode_dm_text(mt), 0) == mt
    print(f"[OK] dm_dungeon_lib self-test: DRD[0:0x82A2] byte-exact round-trip ({len(orig):,} B) + text codec PASS")


if __name__ == "__main__":
    _self_test()
