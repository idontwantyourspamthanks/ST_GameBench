#!/usr/bin/env python3
"""Unified SHC1 Custom Course & Championship Pack Tool for Super Hang-On Enhanced v1.1.

Binary format (big-endian, all word/long fields even-aligned):
  Header (64 bytes, +$00..+$3f):
    +$00  4B  Magic "SHC1"
    +$04  2B  Version = 1
    +$06  1B  num_courses (1..4)
    +$07  1B  flags (bit 0 = per-stage themes enabled)
    +$08 16B  Pack title (uppercase ASCII, null-padded)
    +$18  1B  test_mode (0=normal, 1=test full course, 2=test current stage, 3=return to editor)
    +$19  1B  test_course (0..3)
    +$1a  1B  test_stage (0..17)
    +$1b  1B  test_seg (0..7)
    +$1c  1B  test_music (0..3 or 0xff=mute)
    +$1d  3B  reserved (0)
    +$20  4B  IEEE CRC-32 over entire file with +$20..+$23 zeroed
    +$24 28B  reserved (0)

  Course Record (1024 bytes / $400 each x num_courses):
    +$000 16B  Course name (uppercase ASCII, max 12 chars shown)
    +$010 16B  Subtitle / class (uppercase ASCII)
    +$020  1B  num_stages (2..18)
    +$021  1B  crowd_id (0=AFCR, 1=AMCR)
    +$022  1B  init_time (seconds 20..99, default 50)
    +$023  1B  stage_bonus (seconds 10..60, default 32)
    +$024 12B  reserved (0)
    +$030 252B themes[0..17] (18 x 14B: bg.w, sky.w, gnd1.w, gnd2.w, road1.w, road2.w, curb.w)
    +$12c  72B slots[0..17][0..3] (4 roadside sprite IDs per stage)
    +$174 288B segs[0..143] (18*8 x 2B: chevron.b, crv_hill.b)
    +$294 144B pats[0..143] (scenery pattern index 0..7 per segment)
    +$324 220B zero padding to 1024 bytes
"""
from __future__ import annotations

import argparse
import binascii
import struct
import sys
from pathlib import Path

MAGIC = b"SHC1"
VERSION = 1
FLAG_PER_STAGE = 0x01
FLAG_ARCADE_2MB = 0x02
HDR_SIZE = 64
COURSE_SIZE = 1024
MAX_COURSES = 4
MIN_STAGES = 2
MAX_STAGES = 18
SEGS_PER_STAGE = 8
MAX_SEGS = MAX_STAGES * SEGS_PER_STAGE  # 144
GAME_BASE = 0x000900

VALID_SPRITES = (
    0, 1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 13, 14,
    16, 17, 18, 19, 22, 23, 24, 25, 27, 28, 29, 30, 31,
)
VALID_SPRITE_SET = set(VALID_SPRITES)

BG_NAMES = ("AFR2", "ASIA", "DSRT", "HILL", "HIL2", "MOUN", "NY1", "PARS", "SEAS")
BG_NAMES_2MB = BG_NAMES + ("MTFJ", "TOKY", "MANH", "PYRM", "ALPS", "MESA", "CLDS", "NITE")
SKY_NAMES = ("BLUE", "DEEP", "HAZE", "CRISP", "GOLD", "DUSK", "MIST", "FOG", "STORM", "RED")
SKY_NAMES_2MB = SKY_NAMES + (
    "NITE", "OSUN", "VDUS", "PSUN", "DAWN", "MFOG", "MINT",
    "AZUR", "COAS", "PDUS", "BSUN", "COBL", "CREM", "LIME",
)
VALID_SPRITE_SET_2MB = set(range(47))
CROWD_NAMES = ("AFCR", "AMCR")
STOCK_NAMES = ("AFRICA", "ASIA", "AMERICA", "EUROPE")
STOCK_SUBS = ("BEGINNER COURSE", "JUNIOR COURSE", "SENIOR COURSE", "EXPERT COURSE")


def crc32_shc(buf: bytes | bytearray) -> int:
    tmp = bytearray(buf)
    tmp[0x20:0x24] = b"\x00\x00\x00\x00"
    return binascii.crc32(tmp) & 0xFFFFFFFF


def encode_ascii(text: str, length: int) -> bytes:
    cleaned = "".join(c if 32 <= ord(c) < 127 else " " for c in text.upper()).strip()
    raw = cleaned.encode("ascii")[: length - 1]
    return raw + b"\x00" * (length - len(raw))


def decode_ascii(raw: bytes) -> str:
    nul = raw.find(b"\x00")
    if nul >= 0:
        raw = raw[:nul]
    return raw.decode("ascii", errors="replace").strip()


def make_seg(crv_id: int, crv_sgn: int, hill_id: int, hill_sgn: int, chevron: int = 0xFF) -> tuple[int, int]:
    """Encode a road segment (chevron.b, crv_hill.b).

    crv_id: 0..7 (0=straight, 1..3=gentle/med/tight, 4..7=S-chicanes)
    crv_sgn: 0=right/default, 1=left/mirrored
    hill_id: 0..7 (0=flat, 1..2=crest, 3..6=roller, 7=sustained climb/descent)
    hill_sgn: 0=up/default, 1=down/mirrored
    chevron: 0xff=none, 0x00=right warning, 0x20=left warning
    """
    assert 0 <= crv_id <= 7 and crv_sgn in (0, 1)
    assert 0 <= hill_id <= 7 and hill_sgn in (0, 1)
    assert chevron in (0xFF, 0x00, 0x20)
    b1 = ((hill_id & 7) << 5) | ((hill_sgn & 1) << 4) | ((crv_id & 7) << 1) | (crv_sgn & 1)
    return (chevron, b1)


def auto_chev(crv_id: int, crv_sgn: int) -> int:
    if crv_id in (2, 3):
        return 0x20 if crv_sgn else 0x00
    return 0xFF


def make_course(
    name: str,
    subtitle: str,
    num_stages: int,
    crowd_id: int,
    init_time: int,
    stage_bonus: int,
    themes: list[tuple[int, int, int, int, int, int, int]],
    slots: list[tuple[int, int, int, int]],
    segs: list[tuple[int, int]],
    pats: list[int],
) -> bytes:
    assert MIN_STAGES <= num_stages <= MAX_STAGES
    rec = bytearray(COURSE_SIZE)
    rec[0x000:0x010] = encode_ascii(name, 16)
    rec[0x010:0x020] = encode_ascii(subtitle, 16)
    rec[0x020] = num_stages
    rec[0x021] = crowd_id
    rec[0x022] = init_time
    rec[0x023] = stage_bonus
    for s in range(MAX_STAGES):
        th = themes[s] if s < len(themes) else themes[-1]
        struct.pack_into(">7H", rec, 0x030 + s * 14, *th)
        sl = slots[s] if s < len(slots) else slots[-1]
        rec[0x12C + s * 4 : 0x12C + s * 4 + 4] = bytes(sl)
    nseg = num_stages * SEGS_PER_STAGE
    for i in range(MAX_SEGS):
        chev, ch = segs[i] if i < len(segs) else (0xFF, 0x00)
        rec[0x174 + i * 2] = chev
        rec[0x174 + i * 2 + 1] = ch
        pat = pats[i] if i < len(pats) else 0
        rec[0x294 + i] = pat & 7
    # Guarantee unused tail after nseg is clean
    if nseg < MAX_SEGS:
        for i in range(nseg, MAX_SEGS):
            rec[0x174 + i * 2] = 0xFF
            rec[0x174 + i * 2 + 1] = 0x00
            rec[0x294 + i] = 0
    return bytes(rec)


def pack_shc(
    title: str,
    courses: list[bytes],
    flags: int = FLAG_PER_STAGE,
    test_mode: int = 0,
    test_course: int = 0,
    test_stage: int = 0,
    test_seg: int = 0,
    test_music: int = 0xFF,
) -> bytes:
    assert 1 <= len(courses) <= MAX_COURSES
    buf = bytearray(HDR_SIZE + len(courses) * COURSE_SIZE)
    buf[0x00:0x04] = MAGIC
    struct.pack_into(">H", buf, 0x04, VERSION)
    buf[0x06] = len(courses)
    buf[0x07] = flags
    buf[0x08:0x18] = encode_ascii(title, 16)
    buf[0x18] = test_mode
    buf[0x19] = test_course
    buf[0x1A] = test_stage
    buf[0x1B] = test_seg
    buf[0x1C] = test_music
    for i, c in enumerate(courses):
        assert len(c) == COURSE_SIZE
        off = HDR_SIZE + i * COURSE_SIZE
        buf[off : off + COURSE_SIZE] = c
    struct.pack_into(">I", buf, 0x20, crc32_shc(buf))
    return bytes(buf)


def parse_shc(data: bytes) -> dict:
    if len(data) < HDR_SIZE + COURSE_SIZE:
        raise ValueError(f"file too short ({len(data)} B)")
    if data[:4] != MAGIC:
        raise ValueError(f"bad magic {data[:4]!r} (expected {MAGIC!r})")
    ver = struct.unpack_from(">H", data, 0x04)[0]
    if ver != VERSION:
        raise ValueError(f"unsupported version {ver}")
    nc = data[0x06]
    if not (1 <= nc <= MAX_COURSES):
        raise ValueError(f"invalid num_courses {nc}")
    want_len = HDR_SIZE + nc * COURSE_SIZE
    if len(data) != want_len:
        raise ValueError(f"file size {len(data)} != expected {want_len} for {nc} courses")
    stored_crc = struct.unpack_from(">I", data, 0x20)[0]
    calc_crc = crc32_shc(data)
    if stored_crc != calc_crc:
        raise ValueError(f"CRC-32 mismatch: stored ${stored_crc:08x} != calc ${calc_crc:08x}")

    courses = []
    for ci in range(nc):
        off = HDR_SIZE + ci * COURSE_SIZE
        rec = data[off : off + COURSE_SIZE]
        nstg = rec[0x020]
        themes = [struct.unpack_from(">7H", rec, 0x030 + s * 14) for s in range(MAX_STAGES)]
        slots = [tuple(rec[0x12C + s * 4 : 0x12C + s * 4 + 4]) for s in range(MAX_STAGES)]
        segs = [(rec[0x174 + i * 2], rec[0x174 + i * 2 + 1]) for i in range(MAX_SEGS)]
        pats = list(rec[0x294 : 0x294 + MAX_SEGS])
        courses.append(
            {
                "name": decode_ascii(rec[0x000:0x010]),
                "subtitle": decode_ascii(rec[0x010:0x020]),
                "num_stages": nstg,
                "crowd_id": rec[0x021],
                "init_time": rec[0x022],
                "stage_bonus": rec[0x023],
                "themes": themes,
                "slots": slots,
                "segs": segs,
                "pats": pats,
            }
        )
    return {
        "version": ver,
        "num_courses": nc,
        "flags": data[0x07],
        "title": decode_ascii(data[0x08:0x18]),
        "test_mode": data[0x18],
        "test_course": data[0x19],
        "test_stage": data[0x1A],
        "test_seg": data[0x1B],
        "test_music": data[0x1C],
        "crc32": stored_crc,
        "courses": courses,
    }


def validate_shc(data: bytes, arcade_2mb: bool = False) -> tuple[list[str], list[str]]:
    errors: list[str] = []
    warnings: list[str] = []
    try:
        shc = parse_shc(data)
    except ValueError as exc:
        return [str(exc)], warnings

    max_bg = 16 if arcade_2mb else 8
    max_sky = 23 if arcade_2mb else 9
    spr_set = VALID_SPRITE_SET_2MB if arcade_2mb else VALID_SPRITE_SET

    if shc["test_mode"] not in (0, 1, 2, 3):
        errors.append(f"invalid test_mode {shc['test_mode']}")
    for ci, c in enumerate(shc["courses"]):
        lbl = f"C{ci+1}({c['name'] or '?'})"
        nstg = c["num_stages"]
        if not (MIN_STAGES <= nstg <= MAX_STAGES):
            errors.append(f"{lbl}: invalid num_stages {nstg}")
            continue
        if c["crowd_id"] not in (0, 1):
            errors.append(f"{lbl}: invalid crowd_id {c['crowd_id']}")
        if not (20 <= c["init_time"] <= 99):
            errors.append(f"{lbl}: invalid init_time {c['init_time']}")
        if not (10 <= c["stage_bonus"] <= 60):
            errors.append(f"{lbl}: invalid stage_bonus {c['stage_bonus']}")
        for s in range(nstg):
            bg, sky, g1, g2, r1, r2, cb = c["themes"][s]
            if not (0 <= bg <= max_bg):
                errors.append(f"{lbl} S{s+1}: invalid bg_id {bg}")
            if not (0 <= sky <= max_sky):
                errors.append(f"{lbl} S{s+1}: invalid sky_id {sky}")
            col_mask = ~0x0FFF if arcade_2mb else ~0x0777
            for cname, col in (("gnd1", g1), ("gnd2", g2), ("road1", r1), ("road2", r2), ("curb", cb)):
                if col & col_mask:
                    errors.append(f"{lbl} S{s+1}: invalid {'12-bit STE' if arcade_2mb else '9-bit ST'} color {cname}=${col:04x}")
            for si, spr in enumerate(c["slots"][s]):
                if spr not in spr_set:
                    errors.append(f"{lbl} S{s+1} s{si+1}: invalid sprite id {spr}")
        h7_bal = 0
        for i in range(nstg * SEGS_PER_STAGE):
            chev, ch = c["segs"][i]
            if chev not in (0xFF, 0x00, 0x20):
                warnings.append(f"{lbl} seg {i}: unusual chevron ${chev:02x}")
            if c["pats"][i] > 7:
                errors.append(f"{lbl} seg {i}: invalid scenery pattern {c['pats'][i]}")
            hid = (ch >> 5) & 7
            hsgn = (ch >> 4) & 1
            if hid == 7:
                h7_bal += -1 if hsgn else 1
        if h7_bal != 0:
            warnings.append(f"{lbl}: H7 altitude imbalance = {h7_bal:+d} (horizon ends shifted)")
    return errors, warnings


def decode_stock_gam(gam_path: Path) -> bytes:
    gam = gam_path.read_bytes()

    def r_u8(a: int) -> int:
        return gam[a - GAME_BASE]

    def r_u32(a: int) -> int:
        return struct.unpack_from(">I", gam, a - GAME_BASE)[0]

    courses: list[bytes] = []
    for ci in range(4):
        ptr = r_u32(0x7512 + ci * 4)
        nstg = r_u32(ptr + 0x28)
        crowd = r_u32(ptr + 0x2C)
        p_th = r_u32(ptr + 0x18)
        p_rd = r_u32(ptr + 0x1C)
        p_pt = r_u32(ptr + 0x20)
        p_sl = r_u32(ptr + 0x24)

        themes = []
        for s in range(nstg):
            ti = s // 2
            off = p_th + ti * 14 - GAME_BASE
            themes.append(struct.unpack_from(">7H", gam, off))

        cur = p_sl
        cur_slots = [10, 4, 16, 29]
        slots = []
        for s in range(nstg):
            while True:
                sl = r_u8(cur)
                cur += 1
                if sl == 0xFF:
                    break
                sid = r_u8(cur)
                cur += 1
                if 1 <= sl <= 4:
                    cur_slots[sl - 1] = sid
            slots.append(tuple(cur_slots))

        nseg = nstg * SEGS_PER_STAGE
        segs = [(r_u8(p_rd + i * 2), r_u8(p_rd + i * 2 + 1)) for i in range(nseg)]
        pats = [r_u8(p_pt + i) for i in range(nseg)]
        courses.append(
            make_course(
                STOCK_NAMES[ci],
                STOCK_SUBS[ci],
                nstg,
                crowd,
                50,
                32,
                themes,
                slots,
                segs,
                pats,
            )
        )
    return pack_shc("STOCK ARCADE", courses)


# ---------------------------------------------------------------------------
# Curated Starter Packs (per-stage biomes, balanced H7, arcade pacing)
# ---------------------------------------------------------------------------
def _biome_theme(bg: int, sky: int, g1: int, g2: int, r1: int, r2: int, cb: int) -> tuple[int, ...]:
    return (bg, sky, g1, g2, r1, r2, cb)


THEMES = {
    "SAVANNA":  _biome_theme(0, 0, 0x473, 0x474, 0x444, 0x445, 0x777),
    "ALPINE":   _biome_theme(5, 6, 0x663, 0x664, 0x444, 0x445, 0x777),
    "GREEN":    _biome_theme(3, 7, 0x063, 0x064, 0x332, 0x333, 0x666),
    "DESERT":   _biome_theme(2, 5, 0x553, 0x554, 0x442, 0x443, 0x555),
    "COASTAL":  _biome_theme(8, 9, 0x553, 0x554, 0x444, 0x445, 0x777),
    "CITY":     _biome_theme(6, 8, 0x776, 0x777, 0x332, 0x333, 0x666),
    "PARIS":    _biome_theme(7, 8, 0x554, 0x555, 0x332, 0x333, 0x666),
    "ASIA":     _biome_theme(1, 4, 0x554, 0x555, 0x332, 0x333, 0x666),
    "SUNSET":   _biome_theme(4, 4, 0x652, 0x663, 0x332, 0x443, 0x765),
    "TWILIGHT": _biome_theme(8, 5, 0x334, 0x445, 0x222, 0x333, 0x666),
    "SNOW":     _biome_theme(5, 1, 0x677, 0x777, 0x334, 0x445, 0x600),
}

SLOTS = {
    "COAST":   (11, 14, 13, 29),   # PLM1, CTTL, CTSM, BDGS
    "ALPINE":  (11, 30, 25, 22),   # PLM1, ELFS, RKSN, CRSH
    "CITY":    (3,  27, 23, 24),   # PHON, TACH, CIBI, KEHN
    "PARIS":   (2,  25, 27, 28),   # VCLM, RKSN, TACH, NGKS
    "DESERT":  (10, 4,  16, 13),   # DEDT, ROCK, BARL, CTSM
    "AFRICA":  (9,  31, 4,  29),   # AFTR, BRDL, ROCK, BDGS
    "FOREST":  (8,  5,  28, 19),   # TRLG, SHRB, NGKS, PRWN
    "ASIA":    (12, 18, 29, 27),   # PLM2, GLFC, BDGS, TACH
    "HAIRPIN": (1,  25, 16, 22),   # CHEV1, RKSN, BARL, CRSH
}


def _gen_course_stages(
    name: str,
    subtitle: str,
    crowd_id: int,
    init_time: int,
    stage_bonus: int,
    stage_specs: list[tuple[str, str, list[tuple[int, int, int, int, int]]]],
) -> bytes:
    """stage_specs entries: (theme_key, slot_key, list of 8 (crv_id, crv_sgn, hill_id, hill_sgn, pat))."""
    themes, slots, segs, pats = [], [], [], []
    for tkey, skey, sdefs in stage_specs:
        assert len(sdefs) == SEGS_PER_STAGE
        themes.append(THEMES[tkey])
        slots.append(SLOTS[skey])
        for cid, csgn, hid, hsgn, pat in sdefs:
            segs.append(make_seg(cid, csgn, hid, hsgn, auto_chev(cid, csgn)))
            pats.append(pat)
    return make_course(name, subtitle, len(stage_specs), crowd_id, init_time, stage_bonus, themes, slots, segs, pats)


def build_world_tour() -> bytes:
    # 1. MONACO (6 stages): Mediterranean -> harbor -> sunset cliffs -> twilight finish
    monaco = _gen_course_stages(
        "MONACO", "WORLD TOUR I", 1, 52, 32,
        [
            ("COASTAL",  "COAST",   [(0,0,0,0,0),(1,0,1,0,1),(2,0,0,0,2),(4,0,2,0,5),(1,1,0,0,1),(2,1,1,1,6),(5,0,0,0,3),(0,0,0,0,0)]),
            ("PARIS",    "PARIS",   [(0,0,1,0,5),(2,0,0,0,2),(3,1,0,0,6),(4,1,2,1,1),(1,0,3,0,7),(2,1,0,0,3),(0,0,7,0,4),(0,0,7,1,0)]),
            ("SUNSET",   "HAIRPIN", [(1,0,0,0,2),(3,0,1,0,3),(5,1,2,0,6),(3,1,0,0,2),(2,0,4,0,5),(6,0,0,0,1),(1,1,1,1,7),(0,0,0,0,0)]),
            ("ALPINE",   "ALPINE",  [(0,0,7,0,1),(2,0,2,0,5),(3,1,0,0,2),(5,0,3,1,6),(7,0,0,0,3),(2,1,1,1,1),(1,0,7,1,7),(0,0,0,0,0)]),
            ("CITY",     "CITY",    [(0,0,0,0,2),(1,1,0,0,6),(2,0,1,0,3),(6,1,2,1,5),(2,1,0,0,2),(3,0,0,0,1),(4,0,1,0,6),(0,0,0,0,0)]),
            ("TWILIGHT", "COAST",   [(0,0,0,0,0),(2,1,1,0,5),(4,0,2,0,6),(3,0,0,0,3),(5,1,3,1,2),(2,1,0,0,7),(1,0,1,1,1),(0,0,0,0,0)]),
        ],
    )
    # 2. ALPS GP (8 stages): green valleys -> alpine climbs -> snow pass -> descent
    alps = _gen_course_stages(
        "ALPS GP", "WORLD TOUR II", 0, 52, 31,
        [
            ("GREEN",   "FOREST",  [(0,0,0,0,1),(1,0,2,0,2),(2,1,1,0,5),(4,0,0,0,3),(1,1,3,1,6),(2,0,0,0,1),(5,1,1,0,7),(0,0,0,0,0)]),
            ("ALPINE",  "ALPINE",  [(0,0,7,0,2),(2,0,1,0,5),(3,1,2,0,3),(1,0,4,0,6),(6,0,0,0,1),(2,1,2,1,2),(3,0,7,1,7),(0,0,0,0,0)]),
            ("SNOW",    "HAIRPIN", [(0,0,7,0,1),(3,0,0,0,2),(3,1,1,0,6),(5,0,2,0,3),(2,0,3,0,5),(7,1,0,0,2),(2,1,1,1,1),(0,0,7,1,0)]),
            ("SNOW",    "ALPINE",  [(1,1,1,0,5),(2,0,2,0,6),(6,1,4,1,3),(3,0,0,0,2),(4,1,1,1,1),(2,1,3,0,7),(5,0,0,0,5),(0,0,0,0,0)]),
            ("ALPINE",  "FOREST",  [(0,0,2,0,1),(2,1,0,0,3),(4,0,3,0,6),(3,1,2,1,2),(1,0,1,0,5),(6,0,0,0,7),(2,0,4,1,1),(0,0,0,0,0)]),
            ("SUNSET",  "HAIRPIN", [(0,0,7,0,2),(2,0,1,0,5),(5,1,0,0,3),(3,0,2,0,6),(3,1,1,1,1),(4,0,3,1,7),(2,1,7,1,2),(0,0,0,0,0)]),
            ("GREEN",   "FOREST",  [(1,0,0,0,3),(2,1,2,0,6),(7,0,1,0,5),(1,1,4,0,1),(3,0,0,0,2),(5,1,2,1,7),(2,0,0,0,3),(0,0,0,0,0)]),
            ("TWILIGHT","PARIS",   [(0,0,0,0,0),(2,0,1,0,2),(3,1,0,0,5),(5,0,3,1,6),(2,1,2,0,1),(4,1,0,0,7),(1,0,1,1,3),(0,0,0,0,0)]),
        ],
    )
    # 3. TOKYO (10 stages): urban night expressway, bayshore, mountain shrines
    tokyo = _gen_course_stages(
        "TOKYO", "WORLD TOUR III", 1, 50, 30,
        [
            ("CITY",    "CITY",    [(0,0,0,0,2),(1,0,1,0,6),(2,1,0,0,3),(5,0,2,0,5),(2,0,0,0,1),(3,1,1,1,2),(4,1,0,0,7),(0,0,0,0,0)]),
            ("TWILIGHT","CITY",    [(0,0,0,0,1),(2,0,2,0,5),(6,0,0,0,2),(3,1,3,0,6),(1,0,1,1,3),(3,0,0,0,7),(5,1,2,1,1),(0,0,0,0,0)]),
            ("ASIA",    "ASIA",    [(0,0,7,0,2),(2,1,1,0,3),(4,0,0,0,6),(3,0,2,0,5),(7,1,1,0,1),(2,1,3,1,2),(1,0,7,1,7),(0,0,0,0,0)]),
            ("COASTAL", "COAST",   [(1,0,0,0,5),(2,0,1,0,2),(5,0,2,0,1),(2,1,0,0,6),(6,1,4,0,3),(3,0,1,1,7),(1,1,0,0,2),(0,0,0,0,0)]),
            ("PARIS",   "PARIS",   [(0,0,0,0,1),(3,1,2,0,6),(3,0,1,0,2),(4,0,3,1,5),(2,1,0,0,3),(5,1,2,1,1),(2,0,0,0,7),(0,0,0,0,0)]),
            ("ALPINE",  "ALPINE",  [(0,0,7,0,2),(3,0,1,0,5),(2,1,0,0,3),(6,0,3,0,6),(3,1,2,0,1),(5,0,1,1,2),(2,0,7,1,7),(0,0,0,0,0)]),
            ("SUNSET",  "ASIA",    [(1,1,0,0,5),(2,0,2,0,2),(7,0,1,0,6),(3,1,0,0,3),(4,1,4,1,1),(2,0,2,1,7),(3,1,0,0,5),(0,0,0,0,0)]),
            ("SNOW",    "HAIRPIN", [(0,0,7,0,1),(3,0,0,0,2),(3,1,1,0,6),(5,1,2,0,3),(2,0,3,0,5),(6,1,0,0,1),(2,1,7,1,2),(0,0,0,0,0)]),
            ("CITY",    "CITY",    [(0,0,0,0,2),(2,0,1,0,5),(4,1,0,0,3),(3,0,2,0,6),(7,1,3,1,1),(2,1,0,0,7),(3,0,1,1,2),(0,0,0,0,0)]),
            ("TWILIGHT","PARIS",   [(0,0,0,0,0),(2,1,2,0,5),(5,0,0,0,2),(3,1,1,0,6),(6,0,4,0,3),(2,0,2,1,1),(1,1,0,0,7),(0,0,0,0,0)]),
        ],
    )
    # 4. SAHARA (12 stages): high-speed desert & savanna endurance
    sahara_pattern = [
        ("SAVANNA", "AFRICA"), ("DESERT", "DESERT"), ("SUNSET", "HAIRPIN"), ("DESERT", "AFRICA"),
        ("COASTAL", "COAST"),  ("SAVANNA","FOREST"), ("ALPINE", "ALPINE"),  ("DESERT", "DESERT"),
        ("SUNSET",  "AFRICA"), ("GREEN",  "FOREST"), ("DESERT", "HAIRPIN"), ("TWILIGHT","COAST"),
    ]
    sahara_specs = []
    for idx, (tk, sk) in enumerate(sahara_pattern):
        flip = idx & 1
        up = 7 if idx in (2, 6, 8) else (2 if idx % 2 == 0 else 4)
        dn = 7 if idx in (2, 6, 8) else (1 if idx % 2 == 0 else 3)
        sahara_specs.append((
            tk, sk,
            [
                (0, 0, 0, 0, 0 if idx == 0 else 1),
                (2, flip, up, 0, 2),
                (3, 1 - flip, 1, 0, 5),
                (5 + (idx % 3), flip, 0, 0, 6),
                (2, 1 - flip, 3, 1, 3),
                (3, flip, 2, 1, 1),
                (1 + (idx % 2), 1 - flip, dn, 1 if up == 7 else 0, 7),
                (0, 0, 0, 0, 0),
            ],
        ))
    sahara = _gen_course_stages("SAHARA", "WORLD TOUR IV", 0, 50, 30, sahara_specs)
    return pack_shc("WORLD TOUR", [monaco, alps, tokyo, sahara])


def build_sprint_gp() -> bytes:
    sprint = _gen_course_stages(
        "SPRINT GP", "4 STAGE BLITZ", 1, 50, 32,
        [
            ("COASTAL",  "COAST",   [(0,0,0,0,0),(1,0,1,0,1),(2,0,0,0,2),(4,0,2,0,5),(2,1,0,0,6),(5,0,1,1,3),(1,1,0,0,2),(0,0,0,0,0)]),
            ("SUNSET",   "AFRICA",  [(0,0,7,0,1),(2,1,0,0,5),(3,0,2,0,3),(6,0,1,0,6),(2,0,3,1,2),(3,1,0,0,1),(1,0,7,1,7),(0,0,0,0,0)]),
            ("ALPINE",   "ALPINE",  [(1,0,0,0,2),(3,1,2,0,5),(5,0,1,0,6),(3,0,0,0,3),(2,1,4,0,1),(7,1,2,1,2),(2,0,0,0,7),(0,0,0,0,0)]),
            ("TWILIGHT", "PARIS",   [(0,0,0,0,0),(2,0,1,0,5),(4,1,0,0,2),(3,0,2,0,6),(5,1,3,1,3),(2,1,0,0,1),(1,0,1,1,7),(0,0,0,0,0)]),
        ],
    )
    return pack_shc("SPRINT GP", [sprint])


def print_info(data: bytes, arcade_2mb: bool = False) -> None:
    shc = parse_shc(data)
    bnames = BG_NAMES_2MB if arcade_2mb else BG_NAMES
    snames = SKY_NAMES_2MB if arcade_2mb else SKY_NAMES
    print(f"SHC1 Pack: {shc['title']!r}  courses={shc['num_courses']}  flags=${shc['flags']:02x}  test={shc['test_mode']}  crc=${shc['crc32']:08x}")
    for ci, c in enumerate(shc["courses"]):
        nstg = c["num_stages"]
        h7 = sum(-1 if (ch >> 4) & 1 else 1 for _, ch in c["segs"][: nstg * 8] if ((ch >> 5) & 7) == 7)
        print(f"  [{ci+1}] {c['name']:12s} ({c['subtitle']})  {nstg:2d} stg  crowd={CROWD_NAMES[c['crowd_id']]}  timer={c['init_time']}s/+{c['stage_bonus']}s  H7={h7:+d}")
        for s in range(nstg):
            bg, sky, g1, g2, r1, r2, cb = c["themes"][s]
            sl = c["slots"][s]
            bn = bnames[bg] if bg < len(bnames) else f"BG{bg}"
            sn = snames[sky] if sky < len(snames) else f"SK{sky}"
            print(f"      S{s+1:02d}: bg={bn:4s} sky={sn:5s} gnd=${g1:03x}/${g2:03x} rd=${r1:03x}/${r2:03x} cb=${cb:03x}  props={list(sl)}")


def main() -> None:
    ap = argparse.ArgumentParser(description="Super Hang-On Enhanced SHC1 course pack tool")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_dec = sub.add_parser("decode-stock", help="Decode stock HANGON.GAM courses into SHC1")
    p_dec.add_argument("gam", type=Path)
    p_dec.add_argument("-o", "--out", type=Path, required=True)

    p_val = sub.add_parser("validate", help="Validate one or more .SHC files")
    p_val.add_argument("--arcade-2mb", action="store_true", help="Allow 2 MB extended BG/SKY/SPR IDs")
    p_val.add_argument("files", nargs="+", type=Path)

    p_inf = sub.add_parser("info", help="Print readable summary of .SHC file")
    p_inf.add_argument("--arcade-2mb", action="store_true", help="Show 2 MB extended BG/SKY names")
    p_inf.add_argument("file", type=Path)

    p_st = sub.add_parser("build-starters", help="Build WORLDTR.SHC and SPRNTGP.SHC into OUT_DIR")
    p_st.add_argument("out_dir", type=Path)

    args = ap.parse_args()
    if args.cmd == "decode-stock":
        blob = decode_stock_gam(args.gam)
        errs, warns = validate_shc(blob)
        if errs:
            raise SystemExit("decode-stock validation failed: " + "; ".join(errs))
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_bytes(blob)
        print(f"Wrote {args.out} ({len(blob):,} B, warnings={len(warns)})")
    elif args.cmd == "validate":
        bad = False
        for fp in args.files:
            errs, warns = validate_shc(fp.read_bytes(), arcade_2mb=args.arcade_2mb)
            for w in warns:
                print(f"[WARN] {fp}: {w}")
            if errs:
                bad = True
                for e in errs:
                    print(f"[FAIL] {fp}: {e}")
            else:
                print(f"[PASS] {fp} ({fp.stat().st_size:,} B, {len(warns)} warnings)")
        if bad:
            sys.exit(1)
    elif args.cmd == "info":
        print_info(args.file.read_bytes(), arcade_2mb=args.arcade_2mb)
    elif args.cmd == "build-starters":
        args.out_dir.mkdir(parents=True, exist_ok=True)
        for fname, blob in (("WORLDTR.SHC", build_world_tour()), ("SPRNTGP.SHC", build_sprint_gp())):
            errs, warns = validate_shc(blob)
            if errs or warns:
                raise SystemExit(f"{fname} failed validation: errs={errs} warns={warns}")
            out = args.out_dir / fname
            out.write_bytes(blob)
            print(f"Built {out} ({len(blob):,} B)")


if __name__ == "__main__":
    main()
