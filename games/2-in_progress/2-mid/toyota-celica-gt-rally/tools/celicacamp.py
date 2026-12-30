#!/usr/bin/env python3
"""Toyota Celica GT Rally Enhanced — Campaign (.CRG) & Campaign Disk builder/tool.

Format: CRG1 (big-endian, lossless 1:1 with RALLY's 500x32-byte $016ef6 track buffer)
  Header (64 B):
    +0x00  4s   magic = b"CRG1"
    +0x04  >H   version = 1
    +0x06  B    country (0=England, 1=Mexico/Desert, 2=Finland/Norway)
    +0x07  B    weather (bit 0 = rain/snow/mud ON; bits 1..2 = England palette 0=Day,1=Wet,2=Dusk/Night)
    +0x08  >H   num_stages (1..10)
    +0x0A  >H   flags (0)
    +0x0C  24s  title (ASCII, NUL-padded)
    +0x24  16s  author (ASCII, NUL-padded)
    +0x34  >I   crc32 (IEEE CRC-32 of bytes +0x38..EOF)
    +0x38  8s   reserved (zeros)
  Per-stage record (16,032 B x num_stages):
    +0x00  20s  stage_name (ASCII, NUL-padded)
    +0x14  >H   finish_seg (50..480)
    +0x16  B    country (0..2, or 0xFF = inherit campaign country)
    +0x17  B    weather (0..7, or 0xFF = inherit campaign weather)
    +0x18  B    diff (0..7)
    +0x19  7s   reserved (zeros)
    +0x20  16000 B exact raw $016ef6 track buffer (500 x 32 B)
"""
from __future__ import annotations

import argparse
import math
import random
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

MAGIC = b"CRG1"
VERSION = 1
HEADER_SIZE = 64
STAGE_META_SIZE = 32
SEG_COUNT = 500
SEG_SIZE = 32
STAGE_DATA_SIZE = SEG_COUNT * SEG_SIZE  # 16,000
STAGE_REC_SIZE = STAGE_META_SIZE + STAGE_DATA_SIZE  # 16,032
MAX_STAGES = 12

# 12 curated 1990 WRC round palettes (indices 0..15 match stock RALLY terrain slots!)
# Each entry: (short_name, base_country, weather, diff, finish_seg, pal_id, 16-word ST palette)
WRC_1990_ROUNDS = [
    # 1. Monte-Carlo (Alpine snow/ice tarmac dusk — dark slate sky, crisp snow banks)
    ("Monte-Carlo", 2, 1, 2, 260, 1,
     (0x000,0x111,0x223,0x334,0x445,0x200,0x300,0x410,0x003,0x114,0x650,0x021,0x031,0x112,0x667,0x124)),
    # 2. Portugal (Wet terracotta clay & green hills, overcast)
    ("Portugal", 0, 3, 2, 280, 2,
     (0x000,0x111,0x222,0x332,0x443,0x310,0x420,0x520,0x114,0x235,0x650,0x230,0x340,0x441,0x552,0x346)),
    # 3. Safari Kenya (Red African earth, scorching clear sky)
    ("Safari Kenya", 1, 0, 4, 360, 3,
     (0x000,0x111,0x211,0x321,0x532,0x300,0x410,0x520,0x026,0x247,0x760,0x631,0x130,0x240,0x521,0x357)),
    # 4. Tour de Corse (Bright Mediterranean cliff tarmac, crisp blue sky)
    ("Tour de Corse", 0, 0, 3, 300, 4,
     (0x000,0x111,0x222,0x444,0x555,0x200,0x310,0x410,0x016,0x047,0x760,0x031,0x141,0x251,0x362,0x257)),
    # 5. Acropolis (Bleached Greek limestone dust, harsh sun)
    ("Acropolis", 1, 0, 4, 320, 5,
     (0x000,0x111,0x222,0x443,0x665,0x200,0x310,0x420,0x026,0x147,0x760,0x654,0x230,0x340,0x543,0x357)),
    # 6. New Zealand (Lush emerald misty gravel, light rain)
    ("New Zealand", 0, 1, 4, 300, 6,
     (0x000,0x111,0x222,0x333,0x444,0x200,0x300,0x410,0x124,0x235,0x650,0x031,0x042,0x052,0x162,0x245)),
    # 7. Argentina (Ochre Andean highlands, cool overcast)
    ("Argentina", 1, 2, 5, 340, 7,
     (0x000,0x111,0x222,0x332,0x543,0x200,0x310,0x420,0x113,0x335,0x650,0x542,0x131,0x241,0x431,0x345)),
    # 8. 1000 Lakes Finland (Bright Nordic pine forest, dry fast gravel)
    ("1000 Lakes", 0, 0, 5, 320, 8,
     (0x000,0x111,0x222,0x444,0x555,0x200,0x310,0x420,0x025,0x257,0x760,0x030,0x140,0x151,0x261,0x367)),
    # 9. Australia (Red outback bauxite gravel, bright dusk sky)
    ("Australia", 1, 0, 6, 360, 9,
     (0x000,0x111,0x210,0x421,0x532,0x300,0x410,0x620,0x214,0x523,0x750,0x621,0x130,0x230,0x410,0x534)),
    # 10. Sanremo (Golden autumn Italian dusk, mixed gravel/tarmac)
    ("Sanremo", 0, 4, 6, 320, 10,
     (0x000,0x111,0x221,0x332,0x443,0x300,0x410,0x520,0x103,0x422,0x750,0x220,0x320,0x430,0x540,0x423)),
    # 11. Cote d'Ivoire (Humid tropical mud & rain!)
    ("Cote d'Ivoire", 1, 1, 7, 380, 11,
     (0x000,0x111,0x211,0x321,0x432,0x200,0x310,0x410,0x123,0x234,0x650,0x421,0x030,0x140,0x321,0x234)),
    # 12. Lombard RAC GB (Dark wet muddy British forest night finale!)
    ("Lombard RAC GB", 0, 5, 7, 400, 12,
     (0x000,0x000,0x111,0x222,0x333,0x100,0x200,0x310,0x002,0x013,0x540,0x010,0x020,0x120,0x130,0x023)),
]

COUNTRIES = {0: "England", 1: "Mexico (Desert)", 2: "Finland (Snow)"}
WEATHER_NAMES = {
    0: "Clear Day",
    1: "Rain/Snow/Mud",
    2: "Overcast Day",
    3: "Overcast Wet",
    4: "Dusk/Night",
    5: "Wet Night",
}


def pack_str(s: str, n: int) -> bytes:
    b = s.encode("ascii", errors="replace")[:n]
    return b + b"\x00" * (n - len(b))


def unpack_str(b: bytes) -> str:
    return b.split(b"\x00", 1)[0].decode("ascii", errors="replace")


def pack_stage(
    name: str,
    finish_seg: int,
    raw_16000: bytes,
    country: int = 0xFF,
    weather: int = 0xFF,
    diff: int = 2,
    pal_id: int = 0,
) -> bytes:
    assert len(raw_16000) == STAGE_DATA_SIZE
    assert 50 <= finish_seg <= 480
    meta = struct.pack(
        ">20sHBBBB6s",
        pack_str(name, 20),
        finish_seg,
        country & 0xFF,
        weather & 0xFF,
        diff & 0xFF,
        pal_id & 0xFF,
        b"\x00" * 6,
    )
    return meta + raw_16000


def pack_campaign(
    title: str,
    author: str,
    country: int,
    weather: int,
    stages: list[bytes],
    flags: int = 0,
) -> bytes:
    assert 1 <= len(stages) <= MAX_STAGES
    assert country in (0, 1, 2)
    body = b"\x00" * 8 + b"".join(stages)
    crc = zlib.crc32(body) & 0xFFFFFFFF
    hdr = struct.pack(
        ">4sHBBHH24s16sI",
        MAGIC,
        VERSION,
        country & 0xFF,
        weather & 0xFF,
        len(stages),
        flags & 0xFFFF,
        pack_str(title, 24),
        pack_str(author, 16),
        crc,
    )
    return hdr + body


def parse_campaign(data: bytes) -> dict:
    if len(data) < HEADER_SIZE:
        raise ValueError(f"too small: {len(data)} bytes")
    magic, ver, country, weather, nstg, flags, title_b, author_b, crc = struct.unpack_from(
        ">4sHBBHH24s16sI", data, 0
    )
    if magic != MAGIC:
        raise ValueError(f"bad magic {magic!r}")
    if ver != VERSION:
        raise ValueError(f"unsupported version {ver}")
    if country not in (0, 1, 2):
        raise ValueError(f"invalid country {country}")
    if not (1 <= nstg <= MAX_STAGES):
        raise ValueError(f"invalid num_stages {nstg}")
    expected = HEADER_SIZE + nstg * STAGE_REC_SIZE
    if len(data) != expected:
        raise ValueError(f"length mismatch: got {len(data)}, expected {expected}")
    calc = zlib.crc32(data[0x38:]) & 0xFFFFFFFF
    if calc != crc:
        raise ValueError(f"CRC mismatch: file={crc:#010x} calc={calc:#010x}")
    stages = []
    for i in range(nstg):
        off = HEADER_SIZE + i * STAGE_REC_SIZE
        name_b, fin, sc, sw, diff, pal_id, _ = struct.unpack_from(">20sHBBBB6s", data, off)
        raw = data[off + STAGE_META_SIZE : off + STAGE_REC_SIZE]
        stages.append(
            {
                "name": unpack_str(name_b),
                "finish_seg": fin,
                "country": sc,
                "weather": sw,
                "diff": diff,
                "pal_id": pal_id,
                "raw": raw,
            }
        )
    return {
        "title": unpack_str(title_b),
        "author": unpack_str(author_b),
        "country": country,
        "weather": weather,
        "flags": flags,
        "crc": crc,
        "stages": stages,
    }


def make_slot(oid: int, dx: int, dy: int) -> tuple[int, int, int]:
    """Encode an object slot matching RALLY's $00a556 (atan2 angle in -512..512, dist)."""
    if oid < 0:
        return (-1, 0, 0)
    dist = int(round(math.hypot(dx, dy)))
    ang = int(round(math.atan2(dx, max(1, dy)) * 512.0 / (math.pi / 2.0)))
    ang = max(-512, min(512, ang))
    return (oid, ang, dist)


def gen_stage_raw(
    country: int,
    finish_seg: int,
    seed: int,
    bends: list[tuple[int, int, int, int]] | None = None,
    hills: list[tuple[int, int, int]] | None = None,
    scenery_density: float = 0.65,
) -> bytes:
    """Build a valid 500x32-byte $016ef6 rally stage with authentic scenery & pacenotes."""
    rng = random.Random(seed)
    buf = bytearray(STAGE_DATA_SIZE)
    curvs = [0] * SEG_COUNT
    slopes = [0] * SEG_COUNT
    notes = [0] * SEG_COUNT

    if bends is None:
        pos = 14
        while pos < finish_seg - 24:
            length = rng.randint(6, 16)
            mag = rng.choice([32, 48, 64, 88, 112, 136])
            sign = rng.choice([-1, 1])
            cval = sign * mag
            bends.append((pos, length, cval, 0)) if False else None
            end = min(finish_seg - 20, pos + length)
            for j in range(pos, end):
                curvs[j] = cval
            # Add accurate co-driver call 6 segments before the corner
            call_pos = max(2, pos - 6)
            if cval < 0:
                code = 1 if abs(cval) <= 48 else (2 if abs(cval) <= 96 else 3)
            else:
                code = 4 if abs(cval) <= 48 else (5 if abs(cval) <= 96 else 6)
            notes[call_pos] = code
            pos = end + rng.randint(6, 14)
    else:
        for start, length, cval, note_code in bends:
            for j in range(max(5, start), min(finish_seg - 16, start + length)):
                curvs[j] = max(-156, min(156, cval))
            if note_code and start >= 6:
                notes[start - 5] = note_code

    if hills:
        for start, length, sval in hills:
            for j in range(max(5, start), min(finish_seg - 16, start + length)):
                slopes[j] = max(-120, min(120, sval))

    # Force clean straight start (0..4) and finish (finish_seg-4..finish_seg+16)
    for j in range(5):
        curvs[j] = 0
        slopes[j] = 0
    for j in range(max(0, finish_seg - 4), min(SEG_COUNT, finish_seg + 16)):
        curvs[j] = 0
        slopes[j] = 0

    max_oid = 14 if country == 0 else 9
    for i in range(SEG_COUNT):
        o = i * SEG_SIZE
        struct.pack_into(">hhhBB", buf, o, curvs[i], 100, slopes[i], notes[i], 0)
        # Populate 4 roadside object slots
        for k in range(4):
            oid, ang, dist = -1, 0, 0
            if k == 0 and country == 0 and curvs[i] != 0 and (i % 2 == 0):
                # Authentic turn chevron sign on outside of bend (9=left sign, 10=right sign)
                oid = 10 if curvs[i] > 0 else 9
                ang = -512 if curvs[i] > 0 else 512
                dist = 60
            elif rng.random() < scenery_density:
                if country == 0:
                    oid = rng.choice([0, 1, 2, 3, 4, 5, 6, 7, 8, 11, 12, 13, 14])
                else:
                    oid = rng.randint(0, max_oid)
                side = -1 if (k % 2 == 0) else 1
                dx = side * rng.randint(95, 190)
                dy = rng.randint(25, 120)
                oid, ang, dist = make_slot(oid, dx, dy)
            struct.pack_into(">hhh", buf, o + 8 + k * 6, oid, ang, dist)
    return bytes(buf)


def build_1990_season(out_path: Path) -> None:
    """Create the full 12-round 1990 WRC Season campaign (1990WRC.CRG)."""
    # Hand-tuned driving character per round: (scenery_density, max_curv, hill_amp)
    chars = [
        (0.65, 132, 28),  # 1. Monte-Carlo: tight alpine hairpins & climbs
        (0.70, 112, 24),  # 2. Portugal: flowing wet clay crests
        (0.45, 88, 16),   # 3. Safari Kenya: fast open rough plains
        (0.70, 148, 32),  # 4. Tour de Corse: 10,000 corners!
        (0.55, 116, 26),  # 5. Acropolis: rocky technical climbs
        (0.75, 108, 22),  # 6. New Zealand: sweeping cambered emerald bends
        (0.50, 104, 30),  # 7. Argentina: high-altitude undulating ochre
        (0.80, 96, 36),   # 8. 1000 Lakes: flat-out crests & jumps!
        (0.48, 100, 18),  # 9. Australia: fast dusty outback sweepers
        (0.72, 128, 26),  # 10. Sanremo: tight golden-autumn dusk tarmac
        (0.55, 116, 20),  # 11. Cote d'Ivoire: slippery mud endurance
        (0.78, 136, 28),  # 12. Lombard RAC GB: dark wet forest finale
    ]
    stages = []
    for idx, (rname, country, wx, diff, fin, pal_id, _pal) in enumerate(WRC_1990_ROUNDS):
        dens, max_c, h_amp = chars[idx]
        rng = random.Random(199000 + idx * 37)
        bends = []
        pos = 14
        while pos < fin - 26:
            length = rng.randint(6, 16)
            mag = rng.randint(36, max_c)
            sign = rng.choice([-1, 1])
            cval = sign * mag
            note = (1 if mag <= 56 else (2 if mag <= 100 else 3)) if sign < 0 else (4 if mag <= 56 else (5 if mag <= 100 else 6))
            bends.append((pos, length, cval, note))
            pos += length + rng.randint(6, 14)
        hills = []
        hp = 20
        while hp < fin - 32:
            hlen = rng.randint(16, 30)
            sval = rng.choice([-1, 1]) * rng.randint(max(8, h_amp // 2), h_amp)
            hills.append((hp, hlen, sval))
            hp += hlen + rng.randint(14, 28)
        raw = gen_stage_raw(
            country=country,
            finish_seg=fin,
            seed=1990100 + idx * 91,
            bends=bends,
            hills=hills,
            scenery_density=dens,
        )
        stages.append(
            pack_stage(rname, fin, raw, country=country, weather=wx, diff=diff, pal_id=pal_id)
        )
    blob = pack_campaign(
        title="1990 WRC SEASON",
        author="dad_prg",
        country=2,
        weather=1,
        stages=stages,
        flags=1,  # flag bit 0 = 1990 WRC 12-round points championship!
    )
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(blob)
    print(f"Wrote 1990 WRC season {out_path} ({len(blob):,} B, {len(stages)} rounds)")


def build_sample_campaign(out_path: Path) -> None:
    """Create a 4-stage showcase campaign spanning England, Mexico, and Finland."""
    stages = [
        pack_stage(
            "SUSSEX LANE",
            220,
            gen_stage_raw(
                country=0,
                finish_seg=220,
                seed=101,
                bends=[
                    (16, 10, 48, 4),
                    (36, 12, -88, 2),
                    (60, 14, 120, 6),
                    (88, 10, -48, 1),
                    (112, 16, 96, 5),
                    (144, 12, -132, 3),
                    (172, 14, 64, 4),
                    (196, 10, -64, 2),
                ],
                hills=[(30, 20, 24), (105, 18, -24), (160, 22, 20)],
            ),
            country=0,
            weather=1,  # Rain
            diff=2,
        ),
        pack_stage(
            "CANYON SPRINT",
            260,
            gen_stage_raw(
                country=1,
                finish_seg=260,
                seed=202,
                bends=[
                    (18, 10, -64, 2),
                    (40, 16, 112, 6),
                    (74, 12, -128, 3),
                    (104, 14, 80, 5),
                    (138, 10, -80, 2),
                    (168, 16, 140, 6),
                    (206, 12, -96, 2),
                    (230, 12, 48, 4),
                ],
                hills=[(50, 24, 30), (140, 24, -26)],
            ),
            country=1,
            weather=0,  # Dry sunny desert
            diff=3,
        ),
        pack_stage(
            "FROZEN PINES",
            280,
            gen_stage_raw(
                country=2,
                finish_seg=280,
                seed=303,
                bends=[
                    (16, 12, 64, 4),
                    (44, 14, -104, 3),
                    (76, 10, 104, 6),
                    (102, 18, -80, 2),
                    (138, 14, 128, 6),
                    (172, 12, -136, 3),
                    (204, 14, 88, 5),
                    (238, 16, -64, 2),
                ],
                hills=[(24, 20, 22), (110, 26, -28), (190, 24, 24)],
            ),
            country=2,
            weather=1,  # Snow!
            diff=4,
        ),
        pack_stage(
            "DOWNS NIGHT RUN",
            240,
            gen_stage_raw(
                country=0,
                finish_seg=240,
                seed=404,
                bends=[
                    (14, 12, -80, 2),
                    (40, 12, 112, 6),
                    (68, 14, -120, 3),
                    (98, 10, 64, 4),
                    (124, 16, -140, 3),
                    (158, 12, 96, 5),
                    (188, 14, -96, 2),
                    (212, 10, 48, 4),
                ],
                hills=[(60, 22, 26), (150, 20, -24)],
            ),
            country=0,
            weather=5,  # Wet Night (bit 0 = rain, bits 1..2 = 2 night)
            diff=5,
        ),
    ]
    blob = pack_campaign(
        title="DADPRG RALLY CUP",
        author="dad_prg",
        country=0,
        weather=1,
        stages=stages,
    )
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(blob)
    print(f"Wrote sample campaign {out_path} ({len(blob):,} B, {len(stages)} stages)")


def st_to_msa(st_bytes: bytes, spt: int = 9, sides: int = 2) -> bytes:
    """Uncompressed Atari ST .MSA (magic $0E0F) matching exact geometry."""
    track_bytes = spt * 512
    total_tracks = len(st_bytes) // (track_bytes * sides)
    assert total_tracks * sides * track_bytes == len(st_bytes)
    out = bytearray(struct.pack(">HHHHH", 0x0E0F, spt, sides - 1, 0, total_tracks - 1))
    for t in range(total_tracks):
        for s in range(sides):
            off = (t * sides + s) * track_bytes
            out.extend(struct.pack(">H", track_bytes))
            out.extend(st_bytes[off : off + track_bytes])
    return bytes(out)


def make_campaign_disk(out_dir: Path, crg_files: list[Path], name: str = "CelicaRally_Campaign_Disk") -> None:
    """Build a standard 720 KB (80x2x9) FAT12 Campaign Floppy (.st + .msa + WRITING_DISKS.TXT)."""
    out_dir.mkdir(parents=True, exist_ok=True)
    st_path = out_dir / f"{name}.st"
    msa_path = out_dir / f"{name}.msa"
    txt_path = out_dir / "WRITING_DISKS.TXT"

    # Allocate blank 720 KB (80*2*9*512 = 737,280 B) image
    img_size = 80 * 2 * 9 * 512
    st_path.write_bytes(bytes(img_size))
    subprocess.run(
        ["mformat", "-i", str(st_path), "-f", "720", "-v", "CELICACAMP", "-N", "20261223", "::"],
        check=True,
    )
    # Set distinct Atari ST TOS 24-bit serial at $08..$0A and ensure boot checksum != $1234
    raw = bytearray(st_path.read_bytes())
    raw[0x08:0x0B] = b"CG1"
    csum = sum(struct.unpack_from(">256H", raw, 0)) & 0xFFFF
    if csum == 0x1234:
        raw[0x1FF] ^= 0x01
    st_path.write_bytes(raw)

    for cf in crg_files:
        # Validate before writing
        parse_campaign(cf.read_bytes())
        dst = cf.name.upper()
        subprocess.run(["mcopy", "-i", str(st_path), str(cf), f"::{dst}"], check=True)

    st_bytes = st_path.read_bytes()
    assert len(st_bytes) == img_size
    msa_bytes = st_to_msa(st_bytes, spt=9, sides=2)
    msa_path.write_bytes(msa_bytes)

    txt_path.write_text(
        f"Toyota Celica GT Rally Enhanced -- Campaign Floppy Disk\n"
        f"======================================================\n\n"
        f"Image:    {st_path.name} / {msa_path.name} (uncompressed MSA)\n"
        f"Geometry: Standard 720 KB (80 tracks, 2 sides, 9 sectors/track, 512 B/sector)\n"
        f"Contents: {', '.join(cf.name.upper() for cf in crg_files)}\n\n"
        f"Usage:\n"
        f"  Insert in Drive A: (or copy *.CRG into CAMPAIGN\\ on your hard disk),\n"
        f"  boot Toyota Celica GT Rally Enhanced, and choose LOAD CAMPAIGN.\n"
        f"  In the Track Editor (EDITOR.TOS), press F4 to export directly to A:\\.\n\n"
        f"Writing to real 3.5\" DD floppy / Gotek / Greaseweazle:\n"
        f"  - Gotek / HxC / FlashFloppy: copy {st_path.name} directly.\n"
        f"  - Greaseweazle: gw write --tracks=c=0-79:h=0-1 {st_path.name}\n"
        f"  - Atari ST: write {msa_path.name} with JayMSA / MSA / FloImg.\n",
        encoding="ascii",
    )
    print(f"Built campaign disk: {st_path} ({len(st_bytes):,} B) + {msa_path} ({len(msa_bytes):,} B)")


def cmd_info(path: Path) -> None:
    c = parse_campaign(path.read_bytes())
    print(f"File:     {path} ({path.stat().st_size:,} B)")
    print(f"Title:    {c['title']}  (by {c['author']})")
    print(f"Country:  {c['country']} ({COUNTRIES.get(c['country'], '?')})")
    print(f"Weather:  {c['weather']} ({WEATHER_NAMES.get(c['weather'], '?')})")
    print(f"CRC-32:   {c['crc']:#010x}")
    print(f"Stages ({len(c['stages'])}):")
    for i, s in enumerate(c["stages"]):
        raw = s["raw"]
        curvs = [struct.unpack_from(">h", raw, j * 32)[0] for j in range(SEG_COUNT)]
        notes = sum(1 for j in range(SEG_COUNT) if raw[j * 32 + 6] != 0)
        objs = sum(
            1
            for j in range(SEG_COUNT)
            for k in range(4)
            if struct.unpack_from(">h", raw, j * 32 + 8 + k * 6)[0] >= 0
        )
        sc = c["country"] if s["country"] == 0xFF else s["country"]
        sw = c["weather"] if s["weather"] == 0xFF else s["weather"]
        print(
            f"  [{i+1:2d}] {s['name']:20s} len={s['finish_seg']:3d} c={sc}({COUNTRIES.get(sc,'?')[:3]}) "
            f"wx={sw} diff={s['diff']} curve=[{min(curvs)},{max(curvs)}] notes={notes} objs={objs}"
        )


def main() -> int:
    ap = argparse.ArgumentParser(description="Toyota Celica GT Rally .CRG campaign tool")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_info = sub.add_parser("info")
    p_info.add_argument("file", type=Path)

    p_val = sub.add_parser("validate")
    p_val.add_argument("file", type=Path)

    p_samp = sub.add_parser("build-sample")
    p_samp.add_argument("out", type=Path)

    p_1990 = sub.add_parser("build-1990")
    p_1990.add_argument("out", type=Path)

    p_disk = sub.add_parser("make-disk")
    p_disk.add_argument("out_dir", type=Path)
    p_disk.add_argument("files", nargs="+", type=Path)
    p_disk.add_argument("--name", default="CelicaRally_Campaign_Disk")

    args = ap.parse_args()
    if args.cmd == "info":
        cmd_info(args.file)
    elif args.cmd == "validate":
        parse_campaign(args.file.read_bytes())
        print(f"[PASS] {args.file} is a valid CRG1 campaign.")
    elif args.cmd == "build-sample":
        build_sample_campaign(args.out)
    elif args.cmd == "build-1990":
        build_1990_season(args.out)
    elif args.cmd == "make-disk":
        make_campaign_disk(args.out_dir, args.files, args.name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
