#!/usr/bin/env python3
"""Amiga F-117A Nighthawk -> Atari ST F-19 9-Theater Campaign Asset Compiler.

Reads read-only originals/F19SF/ and alt/f117a/F117ANightHawk/data/ and emits:
  - work/cam/world_{vn,me,ku,cu,ko}.bin  (5 sector-padded native ST worlds for FILES/F23)
  - work/cam/f19_ac_tbl.bin              (30 x 36 B = 1,080 B extended aircraft table for $0c38c0)
  - work/cam/f117_bfm.bin                (384 B fixed-skill-order dogfight BFM table for F1A $002c12)
  - work/cam/cam_data.bin                (pure data section to follow f19_cam.s code at $0e8000+)
  - work/cam/cam_meta.json               (exact offsets inside cam_data.bin & world sector map)
  - work/dumps/m5_maps_preview.png       (contact sheet of 5 converted briefing maps & thumbnails)

Never modifies originals/ or alt/.

Usage:
    python3 tools/build_f117a_worlds.py [--verify] [--preview]
"""
from __future__ import annotations

import argparse
from fractions import Fraction
import json
import struct
import sys
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
ORIG_DIR = GAME_DIR / "originals" / "F19SF"
AM_DIR = GAME_DIR / "alt" / "f117a" / "F117ANightHawk" / "data"
CAM_DIR = GAME_DIR / "work" / "cam"
DUMPS_DIR = GAME_DIR / "work" / "dumps"

sys.path.insert(0, str(GAME_DIR / "tools"))
import build_f117a_models as bmod  # noqa: E402

# ST F-19 briefing map 16-color palette (copied verbatim from ov0 $030322)
ST_BRIEF_PAL = [
    0x000, 0x120, 0x231, 0x452, 0x530, 0x640, 0x750, 0x743,
    0x135, 0x246, 0x357, 0x122, 0x233, 0x553, 0x556, 0x777,
]

# Lossless Amiga 32-color .pix index -> ST 16-color briefing map index
AM_TO_ST_MAP = {
    0: 0,
    3: 14,   # light grey (0xbbb -> 0x556)
    18: 12,  # dark grey  (0x555 -> 0x233)
    20: 8,   # deep sea   (0x027 -> 0x135)
    21: 9,   # mid sea    (0x139 -> 0x246)
    22: 10,  # shallow    (0x24b -> 0x357)
    24: 1,   # dark green (0x363 -> 0x120)
    25: 2,   # mid green  (0x364 -> 0x231)
    26: 3,   # lite green (0x574 -> 0x452)
    29: 4,   # dark sand  (0xa65 -> 0x530)
    30: 5,   # mid sand   (0xb85 -> 0x640)
    31: 6,   # lite sand  (0xc96 -> 0x750)
}

# Thumbnail color map matched to ST Theater Select palette ($02be0a)
AM_TO_ST_THUMB = {
    0: 0,
    3: 13,
    18: 12,
    20: 8,   # deep sea  ($012)
    21: 9,   # mid sea   ($133)
    22: 10,  # shallow   ($245)
    24: 2,   # dark olive/jungle ($220)
    25: 3,   # mid olive/forest  ($431)
    26: 5,   # light olive/hill  ($531)
    29: 4,   # dark sand ($420)
    30: 5,   # mid sand  ($531)
    31: 6,   # lite sand ($750)
}

# Stock ST worlds in F23 (from ov0 $0231f2)
ST_WORLD_SPECS = {
    "LB": (0x1F4, 0x45),
    "PG": (0x239, 0x4A),
    "NC": (0x284, 0x49),
    "CE": (0x2CD, 0x52),
}

# 5 new Amiga F-117A theaters (indices 4..8)
NEW_THEATERS = [
    ("VN", "VNWORLD.CRU", "VN.CLD", "vietnam.pix",  "CE", b"VN00", 5, 14, 0x0141, 0x02D9),
    ("ME", "MEWORLD.CRU", "ME.CLD", "mid_east.pix", "PG", b"ME00", 4, 13, 0x0638, 0x02C1),
    ("KU", "KUWORLD.CRU", "KU.CLD", "kuwait.pix",   "PG", b"KU00", 5, 15, 0x0531, 0x0EC9),
    ("CU", "CUWORLD.CRU", "CU.CLD", "cuba.pix",     "CE", b"CU00", 3, 11, 0x0141, 0x02D9),
    ("KO", "KOWORLD.CRU", "KO.CLD", "korea.pix",    "CE", b"KO00", 5, 14, 0x0141, 0x02D9),
]

# Shared resident carrier battle group kit (loaded to $0a2000 via FILES/F19CAR)
CARRIER_KIT_ADDR = 0x0A2000
CARRIER_KIT_MAX = 0x2000        # $0a2000..$0a3fff (8 KB slot)
# Worst-case dynamic allocations appended to mod_blob ($014000+) by OV0:
# 2 max special target models from $0247b6 (2 * 2,462 B) + F-19 player models (5,052 B)
MAX_DYNAMIC_MODELS = 4924 + 5052

# Theater menu names & 2-column positions (both X <= 255 for F-19 0x01 X Y bytecode!)
MENU_ITEMS = [
    ("Libya",          138, 146, (136, 145, 196, 152)),
    ("Persian Gulf",   138, 154, (136, 153, 196, 160)),
    ("North Cape",     138, 162, (136, 161, 196, 168)),
    ("Central Europe", 138, 170, (136, 169, 196, 176)),
    ("Vietnam",        138, 178, (136, 177, 196, 184)),
    ("Middle East",    204, 146, (202, 145, 258, 152)),
    ("Desert Storm",   204, 154, (202, 153, 258, 160)),
    ("Cuba",           204, 162, (202, 161, 258, 168)),
    ("Korea",          204, 170, (202, 169, 258, 176)),
]


def read_cat(path: Path) -> dict[str, bytes]:
    d = path.read_bytes()
    cnt = struct.unpack_from(">H", d, 0)[0]
    res: dict[str, bytes] = {}
    for i in range(cnt):
        off = 2 + i * 24
        name = d[off : off + 16].split(b"\0", 1)[0].decode("latin1")
        sz, foff = struct.unpack_from(">II", d, off + 16)
        res[name] = d[foff : foff + sz]
    return res


def bk_depack(data: bytes) -> bytes:
    """Reverse ByteKiller depacker (f117 h[0]+0x10bc)."""
    src = len(data) & ~3

    def get32() -> int:
        nonlocal src
        src -= 4
        return struct.unpack_from(">I", data, src)[0]

    unp_len = get32()
    chk = get32()
    bb = get32()
    chk ^= bb
    out = bytearray(unp_len)
    dst = unp_len

    def gb() -> int:
        nonlocal bb, chk
        c = bb & 1
        bb >>= 1
        if bb == 0:
            bb = get32()
            chk ^= bb
            c = bb & 1
            bb = (bb >> 1) | 0x80000000
        return c

    def gbs(n: int) -> int:
        v = 0
        for _ in range(n):
            v = (v << 1) | gb()
        return v

    while dst > 0:
        if gb() == 0:
            if gb() == 0:
                n = gbs(3) + 1
                for _ in range(n):
                    dst -= 1
                    out[dst] = gbs(8)
            else:
                off = gbs(8)
                for _ in range(2):
                    dst -= 1
                    out[dst] = out[dst + off]
        else:
            c = gbs(2)
            if c == 3:
                n = gbs(8) + 9
                for _ in range(n):
                    dst -= 1
                    out[dst] = gbs(8)
            elif c == 2:
                n = gbs(8) + 1
                off = gbs(12)
                for _ in range(n):
                    dst -= 1
                    out[dst] = out[dst + off]
            else:
                n = c + 3
                off = gbs(9 + c)
                for _ in range(n):
                    dst -= 1
                    out[dst] = out[dst + off]
    assert chk == 0, f"ByteKiller checksum mismatch: {chk:#x}"
    return bytes(out)


def read_amiga_hunks(path: Path) -> tuple[list[tuple[int, bytes]], dict[int, list[tuple[int, tuple[int, ...]]]]]:
    d = path.read_bytes()
    pos = 4
    while struct.unpack_from(">I", d, pos)[0] != 0:
        pos += 4 + struct.unpack_from(">I", d, pos)[0] * 4
    pos += 4
    nh = struct.unpack_from(">I", d, pos)[0]
    pos += 12 + nh * 4
    hunks: list[tuple[int, bytes]] = []
    relocs: dict[int, list[tuple[int, tuple[int, ...]]]] = {}
    while pos < len(d):
        ht = struct.unpack_from(">I", d, pos)[0] & 0x3FFFFFFF
        pos += 4
        if ht in (0x3E9, 0x3EA):
            sz = struct.unpack_from(">I", d, pos)[0] * 4
            pos += 4
            hunks.append((ht, d[pos : pos + sz]))
            pos += sz
        elif ht == 0x3EB:
            sz = struct.unpack_from(">I", d, pos)[0] * 4
            pos += 4
            hunks.append((ht, bytes(sz)))
        elif ht == 0x3EC:
            rl = []
            while True:
                n = struct.unpack_from(">I", d, pos)[0]
                pos += 4
                if n == 0:
                    break
                tgt = struct.unpack_from(">I", d, pos)[0]
                pos += 4
                offs = struct.unpack_from(f">{n}I", d, pos)
                pos += n * 4
                rl.append((tgt, offs))
            relocs[len(hunks) - 1] = rl
        elif ht == 0x3F2:
            pass
        else:
            break
    return hunks, relocs


def decode_f117_pix(data: bytes) -> tuple[tuple[int, ...], bytes]:
    """Exact port of f117 h[0]+0x12aa..0x176a (16-bit BE word LZW + bit-7 RLE)."""
    hdr0, w, h = struct.unpack_from(">HHH", data, 0)
    assert hdr0 == 0x0206 and w == 320 and h == 200, f"Unexpected .pix header: {hdr0:#x} {w}x{h}"
    pal = struct.unpack_from(">32H", data, 6)
    p = 0x46
    wd0 = struct.unpack_from(">H", data, p)[0]
    p += 2
    maxbits = min(wd0 & 0xFF, 11)
    bitbuf = wd0
    bitcnt = 8
    next_c = 256
    nb = 9
    mask = 0x1FF
    prefix = [-1] * 2048
    suffix = [i for i in range(256)] + [0] * 1792
    old_code = 0
    first_ch = 0
    stk: list[int] = []

    def next_lzw_byte() -> int | None:
        nonlocal p, bitbuf, bitcnt, next_c, nb, mask, prefix, old_code, first_ch
        if stk:
            return stk.pop()
        d2 = (bitbuf >> (16 - bitcnt)) & 0xFFFF
        if bitcnt < nb:
            if p + 2 <= len(data):
                wd = struct.unpack_from(">H", data, p)[0]
                p += 2
            elif p + 1 == len(data):
                wd = data[p] << 8
                p += 1
            else:
                return None
            bitbuf = wd
            d2 = (d2 | (wd << bitcnt)) & 0xFFFF
            bitcnt += 16
        bitcnt -= nb
        code = d2 & mask
        save_code = code
        if code >= next_c:
            save_code = next_c
            code = old_code
            stk.append(first_ch)
        while prefix[code] >= 0:
            stk.append(suffix[code])
            code = prefix[code]
        first_ch = suffix[code]
        # f117 +0x1352 always inserts into slot next_c (even on first call -> dummy slot 256)
        if next_c < 2048:
            suffix[next_c] = first_ch
            prefix[next_c] = old_code
        next_c += 1
        if next_c > mask:
            nb += 1
            mask = (mask << 1) | 1
        if nb > maxbits:
            prefix = [-1] * 2048
            nb = 9
            next_c = 256
            mask = 0x1FF
        old_code = save_code
        return first_ch

    out = bytearray()
    last_b = 0
    rep = 0
    while len(out) < w * h:
        if rep > 0:
            rep -= 1
            out.append(last_b)
        else:
            b = next_lzw_byte()
            if b is None:
                break
            if b & 0x80:
                cnt = next_lzw_byte()
                if cnt is None:
                    break
                rep = (cnt - 2) & 0xFF
                out.append(last_b)
            else:
                last_b = b
                out.append(last_b)
    assert len(out) == 64000, f".pix decoded {len(out)} != 64000"
    return pal, bytes(out)


def chunky_to_sep_planar(pixels: bytes, w: int, h: int, cmap: dict[int, int]) -> bytes:
    """Convert chunky pixel indices to 4 plane-separated bitplanes (p0, p1, p2, p3)."""
    assert w % 16 == 0 and len(pixels) == w * h
    out = bytearray()
    for pl in range(4):
        bit = 1 << pl
        for y in range(h):
            po = y * w
            for g in range(w // 16):
                v = 0
                for b in range(16):
                    if cmap.get(pixels[po + g * 16 + b], 0) & bit:
                        v |= 1 << (15 - b)
                out.append((v >> 8) & 0xFF)
                out.append(v & 0xFF)
    return bytes(out)


def packbits_encode(src: bytes) -> bytes:
    """Standard PackBits RLE (header byte n: 0..127 literal n+1, -1..-127 repeat 1-n)."""
    out = bytearray()
    i = 0
    n = len(src)
    while i < n:
        # Check run length starting at i
        run = 1
        while i + run < n and run < 128 and src[i + run] == src[i]:
            run += 1
        if run >= 3:
            out.append((257 - run) & 0xFF)  # -(run - 1)
            out.append(src[i])
            i += run
        else:
            # Literal run until next >=3 repeat or 128 bytes
            start = i
            while i < n and (i - start) < 128:
                r = 1
                while i + r < n and r < 3 and src[i + r] == src[i]:
                    r += 1
                if r >= 3:
                    break
                i += 1
            lit = i - start
            out.append(lit - 1)
            out.extend(src[start:i])
    return bytes(out)


def packbits_decode(src: bytes, expected_len: int) -> bytes:
    out = bytearray()
    i = 0
    while len(out) < expected_len:
        b = src[i]
        i += 1
        if b < 128:
            cnt = b + 1
            out.extend(src[i : i + cnt])
            i += cnt
        elif b > 128:
            cnt = 257 - b
            out.extend([src[i]] * cnt)
            i += 1
    assert len(out) == expected_len and i == len(src), (len(out), expected_len, i, len(src))
    return bytes(out)


def make_thumbnail_chunky(full_px: bytes) -> bytes:
    """Downsample Amiga 320x168 briefing map area (x=8..311, y=4..163) to 128x68."""
    # Crop strictly inside the 168-row Amiga map (above the y=168 border line)
    x0, y0, cw, ch = 8, 4, 304, 160
    out = bytearray(128 * 68)
    for dy in range(68):
        sy = y0 + (dy * ch) // 68
        srow = sy * 320
        drow = dy * 128
        for dx in range(128):
            sx = x0 + (dx * cw) // 128
            out[drow + dx] = full_px[srow + sx]
    return bytes(out)


def parse_st_world(f23: bytes, sec: int, cnt: int) -> dict:
    w = f23[sec * 512 : (sec + cnt) * 512]
    p = 0
    pal = w[p : p + 64]
    p += 64
    grid = w[p : p + 2112]
    p += 2112
    last_ptr = struct.unpack_from(">I", grid, 2108)[0]
    geo = w[p : p + (last_ptr - 0x1006)]
    p += len(geo)
    hdr8 = struct.unpack_from(">8H", w, p)
    p += 16
    ns = hdr8[5]
    sites = w[p : p + ns * 16]
    p += ns * 16
    np = struct.unpack_from(">H", w, p)[0]
    p += 2
    planes = w[p : p + np * 36]
    p += np * 36
    meta = w[p : p + 600]
    p += 600
    reg = w[p : p + 256]
    p += 256
    n0 = p
    for _ in range(100):
        p = w.index(0, p) + 1
    names = w[n0:p]
    if p & 1:
        p += 1
    tail_start = p
    n_mod_m1 = struct.unpack_from(">H", w, p)[0]
    p += 2
    n_mod = n_mod_m1 + 1
    mod_ptrs = struct.unpack_from(f">{n_mod}I", w, p)
    p += n_mod * 4
    n_43c2 = struct.unpack_from(">H", w, p)[0]
    p += 2 + n_43c2 * 3
    if p & 1:
        p += 1
    for _ in range(3):
        c = struct.unpack_from(">H", w, p)[0]
        p += 2 + c * 2
    mod_blob_len = mod_ptrs[-1] - 0x14000
    tail = w[tail_start : p + mod_blob_len]
    return {
        "pal": pal, "grid": grid, "geo": geo, "hdr8": hdr8,
        "ns": ns, "sites": sites, "np": np, "planes": planes,
        "meta": meta, "reg": reg, "names": names,
        "n_mod": n_mod, "tail": tail, "mod_blob_len": mod_blob_len,
    }


def parse_st_tail(tail: bytes) -> tuple[list[int], bytes, bytes]:
    p = 0
    n_mod = struct.unpack_from(">H", tail, p)[0] + 1
    p += 2
    ptrs = list(struct.unpack_from(f">{n_mod}I", tail, p))
    p += n_mod * 4
    mid_start = p
    n_43c2 = struct.unpack_from(">H", tail, p)[0]
    p += 2 + n_43c2 * 3
    if p & 1:
        p += 1
    for _ in range(3):
        c = struct.unpack_from(">H", tail, p)[0]
        p += 2 + c * 2
    return ptrs, tail[mid_start:p], tail[p:]


def extract_st_model(tail: bytes, cid: int) -> tuple[int, bytes]:
    ptrs, _, mod_blob = parse_st_tail(tail)
    base = ptrs[cid]
    off = base - 0x14000
    nxt = min([x - 0x14000 for x in ptrs if x > base] + [len(mod_blob)])
    return base, mod_blob[off:nxt]


def relocate_st_model(
    src_bytes: bytes,
    src_base: int,
    dst_base: int,
    expected_relocs: int,
    lod_dist: int | None = None,
    lod_mid: int | None = None,
) -> bytes:
    """Relocate internal 32-bit pointers (scanned on 2-byte alignment) and optional LOD header."""
    out = bytearray(src_bytes)
    end = src_base + len(out)
    relocs = 0
    i = 0
    while i <= len(out) - 4:
        v = struct.unpack_from(">I", out, i)[0]
        if src_base <= v < end:
            struct.pack_into(">I", out, i, dst_base + (v - src_base))
            relocs += 1
            i += 4
        else:
            i += 2
    assert relocs == expected_relocs, f"Expected {expected_relocs} relocs, got {relocs} (len={len(out)})"
    if lod_dist is not None:
        struct.pack_into(">H", out, 2, lod_dist)
    if lod_mid is not None:
        struct.pack_into(">H", out, 4, lod_mid * 4)
    return bytes(out)


def build_resident_carrier_kit(
    biomes: dict[str, dict],
    base_addr: int = CARRIER_KIT_ADDR,
) -> tuple[bytes, dict[str, int]]:
    """Pack and relocate the 7 native ST carrier battle group models at a fixed resident RAM address."""
    lb_t = biomes["LB"]["tail"]
    nc_t = biomes["NC"]["tail"]
    specs = [
        ("carrier_far",  extract_st_model(nc_t, 0x43), 4,   0xFFFF, 0),
        ("carrier_mid",  extract_st_model(lb_t, 0x57), 29,  0x1000, 0x5E),
        ("carrier_near", extract_st_model(lb_t, 0x3F), 134, 0x0800, 0x5A),
        ("dest_far",     extract_st_model(nc_t, 0x41), 2,   0xFFFF, 0),
        ("dest_near",    extract_st_model(lb_t, 0x45), 204, 0x0800, 0x5F),
        ("island",       extract_st_model(lb_t, 0x48), 88,  0x0800, 0x4E),
        ("mast",         extract_st_model(lb_t, 0x49), 2,   0x0800, 0x4E),
    ]
    blob = bytearray()
    ptrs_by_name: dict[str, int] = {}
    for name, (src_base, src_bytes), exp_rel, lod_dist, lod_mid in specs:
        if len(blob) & 1:
            blob.append(0)
        dst_base = base_addr + len(blob)
        rel = relocate_st_model(src_bytes, src_base, dst_base, exp_rel, lod_dist=lod_dist, lod_mid=lod_mid)
        ptrs_by_name[name] = dst_base
        blob.extend(rel)
    assert len(blob) <= CARRIER_KIT_MAX, f"Carrier kit overflow: {len(blob)} > {CARRIER_KIT_MAX}"
    return bytes(blob), ptrs_by_name


def decode_cru_pools(cru_raw: bytes) -> tuple[list[list[int]], tuple[int, ...], bytes]:
    """Parse Amiga .CRU sec[2] axis coordinate pools (px, py, pz) with NO leading [0]."""
    offs = struct.unpack_from(">8I", cru_raw, 0)
    s2 = cru_raw[offs[2] : offs[3]]
    vp = 0
    pools: list[list[int]] = []
    for _ in range(3):
        pool: list[int] = []
        nsym = struct.unpack_from(">h", s2, vp)[0]
        vp += 2
        if nsym >= 0:
            for _ in range(nsym + 1):
                v = struct.unpack_from(">h", s2, vp)[0]
                vp += 2
                pool.append(v)
                pool.append(-v)
        nsng = struct.unpack_from(">h", s2, vp)[0]
        vp += 2
        if nsng >= 0:
            for _ in range(nsng + 1):
                v = struct.unpack_from(">h", s2, vp)[0]
                vp += 2
                pool.append(v)
        pools.append(pool)
    assert vp == len(s2), f"CRU sec[2] parse mismatch: vp={vp} != len={len(s2)}"
    return pools, offs, cru_raw[offs[7] :]


def decode_cru_l0_polys(
    cru_raw: bytes,
    mid: int,
    parsed: tuple[list[list[int]], tuple[int, ...], bytes] | None = None,
) -> list[tuple[int, list[tuple[int, int]]]]:
    """Decode one Amiga .CRU sec[7] L0 coastline model to [(col, [(sx, sy), ...]), ...]."""
    pools, offs, s7 = parsed if parsed is not None else decode_cru_pools(cru_raw)
    px, _py, pz = pools
    tbl = struct.unpack_from(">131I", s7, 0)
    off = tbl[mid] - offs[7]
    nxts = [x - offs[7] for x in tbl if x - offs[7] > off]
    end = min(nxts) if nxts else len(s7)
    m = s7[off:end]
    if len(m) <= 20:
        return []  # empty 14 B CRU model = solid land

    n_planes = struct.unpack_from(">h", m, 0x16)[0] + 1
    ef8 = 0x18 + n_planes * 10
    ov, oe, ob = struct.unpack_from(">HHH", m, ef8)
    vp = ef8 + ov
    nv_raw = struct.unpack_from(">h", m, vp)[0]
    vp += 2
    assert nv_raw < 0, f"CRU L0 mid={mid:#x} expected shared sec[2] pool (nv_raw<0), got {nv_raw}"
    nv = -nv_raw + 1
    verts = [(px[m[vp + i * 3]] // 2, pz[m[vp + i * 3 + 2]] // 2) for i in range(nv)]

    ep = ef8 + oe
    ne = struct.unpack_from(">h", m, ep)[0] + 1
    ep += 2
    edges = [(m[ep + i * 2], m[ep + i * 2 + 1]) for i in range(ne)]

    def walk_edges(eos: list[int]) -> list[int]:
        es = [edges[e] for e in eos]
        a0, b0 = es[0]
        a1, b1 = es[1]
        loop = [a0, b0] if b0 in (a1, b1) else [b0, a0]
        for u, v in es[1:]:
            cur = loop[-1]
            if u == cur:
                loop.append(v)
            elif v == cur:
                loop.append(u)
            else:
                raise ValueError(f"Broken edge loop in CRU L0 mid={mid:#x}: {es}")
        assert loop[0] == loop[-1], f"Unclosed edge loop in CRU L0 mid={mid:#x}: {es}"
        return loop[:-1]

    bp = ef8 + ob
    bsp_root = struct.unpack_from(">h", m, bp)[0]
    if bsp_root < 0:
        fblocks = [bp + 2]
    else:
        ftbl = bp + 4 + struct.unpack_from(">H", m, bp + 2)[0]
        nb = struct.unpack_from(">H", m, ftbl)[0] // 2
        fblocks = [ftbl + o for o in struct.unpack_from(f">{nb}H", m, ftbl)]

    polys: list[tuple[int, list[tuple[int, int]]]] = []
    for fp in fblocks:
        while fp < len(m) - 2:
            po = struct.unpack_from(">h", m, fp)[0]
            fp += 2
            if po < 0:
                break
            nv_f = struct.unpack_from(">h", m, fp)[0]
            fp += 2
            if nv_f < 0:
                break
            if nv_f == 0:
                fp += 4  # skip line primitive
                continue
            eos = [struct.unpack_from(">H", m, fp + k * 2)[0] // 0x30 for k in range(nv_f + 1)]
            fp += (nv_f + 1) * 2
            col = struct.unpack_from(">H", m, fp)[0]
            fp += 2
            assert col in (0x0C, 0x70, 0x78), f"Unexpected CRU L0 color {col:#x} in mid={mid:#x}"
            pts = [verts[i] for i in walk_edges(eos)]
            polys.append((col, pts))
    return polys


def _poly_signed_area2(poly: list[tuple[Fraction | int, Fraction | int]]):
    a = 0
    n = len(poly)
    for i in range(n):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % n]
        a += x1 * y2 - x2 * y1
    return a


def _ensure_ccw(poly: list[tuple[Fraction, Fraction]]) -> list[tuple[Fraction, Fraction]]:
    return list(reversed(poly)) if _poly_signed_area2(poly) < 0 else list(poly)


def _clip_poly_halfplane(
    poly: list[tuple[Fraction, Fraction]],
    ax: Fraction,
    ay: Fraction,
    bx: Fraction,
    by: Fraction,
    keep_left: bool = True,
) -> list[tuple[Fraction, Fraction]]:
    if not poly:
        return []
    dx, dy = bx - ax, by - ay

    def side(p: tuple[Fraction, Fraction]) -> Fraction:
        c = dx * (p[1] - ay) - dy * (p[0] - ax)
        return c if keep_left else -c

    out: list[tuple[Fraction, Fraction]] = []
    n = len(poly)
    for i in range(n):
        p1, p2 = poly[i], poly[(i + 1) % n]
        s1, s2 = side(p1), side(p2)
        if s1 >= 0:
            out.append(p1)
            if s2 < 0:
                t = s1 / (s1 - s2)
                out.append((p1[0] + t * (p2[0] - p1[0]), p1[1] + t * (p2[1] - p1[1])))
        elif s2 >= 0:
            t = s1 / (s1 - s2)
            out.append((p1[0] + t * (p2[0] - p1[0]), p1[1] + t * (p2[1] - p1[1])))
    clean: list[tuple[Fraction, Fraction]] = []
    for p in out:
        if not clean or p != clean[-1]:
            clean.append(p)
    if len(clean) > 1 and clean[0] == clean[-1]:
        clean.pop()
    if len(clean) < 3 or _poly_signed_area2(clean) == 0:
        return []
    return clean


def _subtract_convex(
    pieces: list[list[tuple[Fraction, Fraction]]],
    cutter: list[tuple[Fraction, Fraction]],
) -> list[list[tuple[Fraction, Fraction]]]:
    ccw = _ensure_ccw(cutter)
    result: list[list[tuple[Fraction, Fraction]]] = []
    for q in pieces:
        rem = q
        for i in range(len(ccw)):
            if not rem:
                break
            a, b = ccw[i], ccw[(i + 1) % len(ccw)]
            outside = _clip_poly_halfplane(rem, a[0], a[1], b[0], b[1], keep_left=False)
            if outside:
                result.append(outside)
            rem = _clip_poly_halfplane(rem, a[0], a[1], b[0], b[1], keep_left=True)
    return result


def partition_cru_l0_faces(
    polys: list[tuple[int, list[tuple[int, int]]]],
) -> tuple[list[tuple[int, list[tuple[int, int]]]], float]:
    """Partition [-2048..2048]^2 into disjoint CW convex ST faces [(cidx, [(x,y)...]), ...].

    Returns (faces, ocean_fraction).
    """
    sq = [
        (Fraction(-2048), Fraction(-2048)),
        (Fraction(2048), Fraction(-2048)),
        (Fraction(2048), Fraction(2048)),
        (Fraction(-2048), Fraction(2048)),
    ]
    land: list[list[tuple[Fraction, Fraction]]] = [sq]
    ocean_area = Fraction(0)
    land2_area = Fraction(0)
    raw_faces: list[tuple[int, list[tuple[Fraction, Fraction]]]] = []

    for col, pts in polys:
        fpts = [(Fraction(x), Fraction(y)) for x, y in pts]
        area = abs(_poly_signed_area2(fpts)) / 2
        if col == 0x0C:
            ocean_area += area
            cidx = 6
        else:
            land2_area += area
            cidx = 2
        raw_faces.append((cidx, fpts))
        land = _subtract_convex(land, fpts)

    rem_area = sum(abs(_poly_signed_area2(p)) / 2 for p in land)
    full_area = Fraction(4096 * 4096)
    assert ocean_area + land2_area + rem_area == full_area, (
        f"L0 partition area mismatch: {ocean_area}+{land2_area}+{rem_area} != {full_area}"
    )
    for lp in land:
        raw_faces.append((1, lp))

    def snap_pt(p: tuple[Fraction, Fraction]) -> tuple[int, int]:
        return (
            max(-2048, min(2048, int(round(p[0])))),
            max(-2048, min(2048, int(round(p[1])))),
        )

    faces: list[tuple[int, list[tuple[int, int]]]] = []
    int_area2_sum = 0
    for cidx, fpts in raw_faces:
        spts: list[tuple[int, int]] = []
        for p in fpts:
            sp = snap_pt(p)
            if not spts or sp != spts[-1]:
                spts.append(sp)
        if len(spts) > 1 and spts[0] == spts[-1]:
            spts.pop()
        if len(spts) < 3:
            continue
        a2 = _poly_signed_area2(spts)
        if a2 == 0:
            continue
        # Orient CLOCKWISE in (x, y) so signed_area2 < 0 and (v1-v0)x(v2-v0) < 0 (F-19 $0240a8).
        if a2 > 0:
            spts.reverse()
            a2 = -a2
        # Rotate loop so first triplet (v0, v1, v2) has maximum negative cross product.
        n = len(spts)
        best_r = 0
        best_c = 0
        for r in range(n):
            v0, v1, v2 = spts[r], spts[(r + 1) % n], spts[(r + 2) % n]
            c = (v1[0] - v0[0]) * (v2[1] - v0[1]) - (v1[1] - v0[1]) * (v2[0] - v0[0])
            if c < best_c:
                best_c = c
                best_r = r
        assert best_c < 0, f"Degenerate L0 face after rounding: {spts}"
        spts = spts[best_r:] + spts[:best_r]
        int_area2_sum += abs(a2)
        faces.append((cidx, spts))

    area_err = abs(int_area2_sum // 2 - 4096 * 4096)
    assert area_err <= 2048, f"L0 post-round area error {area_err} > 2048 sq units"
    return faces, float(ocean_area / full_area)


def compile_cru_l0_to_st(
    polys: list[tuple[int, list[tuple[int, int]]]],
    dst_base: int,
    ocean_mid: int,
    land_mid: int,
) -> bytes:
    """Compile decoded Amiga L0 coastline polygons into a native ST F-19 L0 model."""
    faces, ocean_frac = partition_cru_l0_faces(polys)
    lod_mid = ocean_mid if ocean_frac >= 0.5 else land_mid

    verts: list[tuple[int, int]] = []
    vmap: dict[tuple[int, int], int] = {}
    face_vidxs: list[tuple[int, list[int]]] = []
    for cidx, spts in faces:
        vidxs: list[int] = []
        for sp in spts:
            vi = vmap.get(sp)
            if vi is None:
                vi = len(verts)
                vmap[sp] = vi
                verts.append(sp)
            vidxs.append(vi)
        face_vidxs.append((cidx, vidxs))

    out = bytearray()
    out.extend(struct.pack(">5H", 0x0007, 0x4000, lod_mid * 4, 0, 0))
    out.extend(struct.pack(">3H", 0, 0, len(verts)))
    for x, y in verts:
        out.extend(struct.pack(">3h", x, y, 0))
    out.extend(struct.pack(">2H", 0, len(face_vidxs)))
    ftbl_pos = len(out)
    out.extend(b"\x00" * (len(face_vidxs) * 4))
    for fi, (cidx, vidxs) in enumerate(face_vidxs):
        struct.pack_into(">I", out, ftbl_pos + fi * 4, dst_base + len(out))
        planes = tuple(0xFFFF if (cidx & (1 << b)) else 0 for b in range(4))
        out.extend(struct.pack(">H4H4H", len(vidxs), *planes, 0, 0, 0, 0))
        out.extend(struct.pack(f">{len(vidxs)}H", *(vi * 6 for vi in vidxs)))
    return bytes(out)


# Calibrated Amiga .CRU flat-model polygon color word -> ST 16-color palette index
CRU_FLAT_COLOR_CE = {
    0x04: 4, 0x07: 1, 0x08: 8, 0x0C: 5, 0x18: 8, 0x1C: 12, 0x28: 12,
    0x2C: 2, 0x3C: 2, 0x40: 1, 0x4C: 2, 0x50: 2, 0x54: 1, 0x68: 2,
    0x70: 2, 0x74: 2, 0x78: 2,
}
CRU_FLAT_COLOR_PG = {
    0x04: 4, 0x07: 1, 0x08: 9, 0x0C: 5, 0x18: 8, 0x1C: 12, 0x28: 8,
    0x2C: 2, 0x3C: 10, 0x40: 1, 0x4C: 9, 0x50: 10, 0x54: 2, 0x68: 2,
    0x70: 2, 0x74: 2, 0x78: 2,
}


def decode_cru_flat_model(
    cru_raw: bytes,
    mid: int,
    parsed: tuple[list[list[int]], tuple[int, ...], bytes] | None = None,
) -> tuple[list[tuple[int, int]], list[tuple[int, list[int]]], list[tuple[int, int, int]]]:
    """Decode one flat (Y == 0) Amiga .CRU sec[7] model (polygons and/or lines).

    Returns (verts_xy, polys=[(col, [vi...])], lines=[(col, u, v)]).
    """
    pools, offs, s7 = parsed if parsed is not None else decode_cru_pools(cru_raw)
    px, _py, pz = pools
    tbl = struct.unpack_from(">131I", s7, 0)
    off = tbl[mid] - offs[7]
    nxts = [x - offs[7] for x in tbl if x - offs[7] > off]
    end = min(nxts) if nxts else len(s7)
    m = s7[off:end]
    if len(m) <= 20:
        return [], [], []

    n_planes = struct.unpack_from(">h", m, 0x16)[0] + 1
    assert n_planes >= 0, f"CRU flat mid={mid:#x} bad n_planes={n_planes}"
    ef8 = 0x18 + n_planes * 10
    ov, oe, ob = struct.unpack_from(">HHH", m, ef8)
    vp = ef8 + ov
    nv_raw = struct.unpack_from(">h", m, vp)[0]
    vp += 2
    if nv_raw < 0:
        nv = -nv_raw + 1
        verts = [(px[m[vp + i * 3]] // 2, pz[m[vp + i * 3 + 2]] // 2) for i in range(nv)]
    else:
        nv = nv_raw + 1
        verts = [
            (struct.unpack_from(">h", m, vp + i * 6)[0] // 2,
             struct.unpack_from(">h", m, vp + i * 6 + 4)[0] // 2)
            for i in range(nv)
        ]

    ep = ef8 + oe
    ne = struct.unpack_from(">h", m, ep)[0] + 1
    ep += 2
    edges = [(m[ep + i * 2], m[ep + i * 2 + 1]) for i in range(ne)]

    def walk_edges(eos: list[int]) -> list[int]:
        es = [edges[e] for e in eos]
        a0, b0 = es[0]
        a1, b1 = es[1]
        loop = [a0, b0] if b0 in (a1, b1) else [b0, a0]
        for u, v in es[1:]:
            cur = loop[-1]
            if u == cur:
                loop.append(v)
            elif v == cur:
                loop.append(u)
            else:
                raise ValueError(f"Broken edge loop in CRU flat mid={mid:#x}: {es}")
        if loop[0] == loop[-1]:
            loop.pop()
        return loop

    bp = ef8 + ob
    bsp_root = struct.unpack_from(">h", m, bp)[0]
    if bsp_root < 0:
        fblocks = [bp + 2]
    else:
        ftbl = bp + 4 + struct.unpack_from(">H", m, bp + 2)[0]
        nb = struct.unpack_from(">H", m, ftbl)[0] // 2
        fblocks = [ftbl + o for o in struct.unpack_from(f">{nb}H", m, ftbl)]

    polys: list[tuple[int, list[int]]] = []
    lines: list[tuple[int, int, int]] = []
    for fp in fblocks:
        while fp <= len(m) - 4:
            po = struct.unpack_from(">h", m, fp)[0]
            fp += 2
            # Line-only models (n_planes == 0, e.g. KO 0x04) store po == -1 before each line
            # and terminate with po == -1, nv_f == -1.
            if po < 0 and n_planes > 0:
                break
            nv_f = struct.unpack_from(">h", m, fp)[0]
            fp += 2
            if nv_f < 0:
                break
            if nv_f == 0:
                e0, col = struct.unpack_from(">HH", m, fp)
                fp += 4
                u, v = edges[e0 // 0x30]
                lines.append((col, u, v))
            else:
                eos = [struct.unpack_from(">H", m, fp + k * 2)[0] // 0x30 for k in range(nv_f + 1)]
                fp += (nv_f + 1) * 2
                col = struct.unpack_from(">H", m, fp)[0]
                fp += 2
                polys.append((col, walk_edges(eos)))
    return verts, polys, lines


def compile_cru_flat_to_st(
    cru_raw: bytes,
    mid: int,
    dst_base: int,
    biome_nm: str,
    parsed: tuple[list[list[int]], tuple[int, ...], bytes] | None = None,
    w0: int = 0x0007,
) -> bytes:
    """Compile a flat (Y == 0, w4 == 0 zero-collision) Amiga .CRU model into native ST F-19."""
    src_verts, raw_polys, raw_lines = decode_cru_flat_model(cru_raw, mid, parsed=parsed)
    if not raw_polys and not raw_lines:
        # Fallback empty 20 B model
        return struct.pack(">5H5H", 0, 0xFFFF, 0, 0, 0, 0, 0, 0, 0, 0)

    cmap = CRU_FLAT_COLOR_CE if biome_nm == "CE" else CRU_FLAT_COLOR_PG
    verts: list[tuple[int, int]] = []
    vmap: dict[tuple[int, int], int] = {}

    def intern_v(pt: tuple[int, int]) -> int:
        vi = vmap.get(pt)
        if vi is None:
            vi = len(verts)
            vmap[pt] = vi
            verts.append(pt)
        return vi

    poly_recs: list[tuple[int, list[int]]] = []
    for col, loop in raw_polys:
        pts = [src_verts[i] for i in loop]
        # Deduplicate consecutive identical points
        clean: list[tuple[int, int]] = []
        for p in pts:
            if not clean or p != clean[-1]:
                clean.append(p)
        if len(clean) > 1 and clean[0] == clean[-1]:
            clean.pop()
        if len(clean) < 3:
            continue
        a2 = _poly_signed_area2(clean)
        if a2 == 0:
            continue
        # Orient CLOCKWISE in (x, y) so (v1-v0)x(v2-v0) < 0 (outward/upward normal nz < 0)
        if a2 > 0:
            clean.reverse()
        n = len(clean)
        best_r, best_c = 0, 0
        for r in range(n):
            v0, v1, v2 = clean[r], clean[(r + 1) % n], clean[(r + 2) % n]
            c = (v1[0] - v0[0]) * (v2[1] - v0[1]) - (v1[1] - v0[1]) * (v2[0] - v0[0])
            if c < best_c:
                best_c = c
                best_r = r
        if best_c >= 0:
            continue
        clean = clean[best_r:] + clean[:best_r]
        # Verify nz < 0 on first triplet
        p0, p1, p2 = clean[0], clean[1], clean[2]
        nz = (p1[0] - p0[0]) * (p2[1] - p0[1]) - (p1[1] - p0[1]) * (p2[0] - p0[0])
        assert nz < 0, f"CRU flat mid={mid:#x} non-negative nz={nz}"
        cidx = cmap.get(col, 2)
        poly_recs.append((cidx, [intern_v(p) for p in clean]))

    line_recs: list[tuple[int, int, int]] = []
    for col, u, v in raw_lines:
        pu, pv = src_verts[u], src_verts[v]
        if pu == pv:
            continue
        line_recs.append((cmap.get(col, 1), intern_v(pu), intern_v(pv)))

    nf = len(poly_recs) + len(line_recs)
    if nf == 0:
        return struct.pack(">5H5H", 0, 0xFFFF, 0, 0, 0, 0, 0, 0, 0, 0)

    out = bytearray()
    # w4 = 0: flat ground patch, NEVER collidable!
    out.extend(struct.pack(">5H", w0, 0xFFFF, 0, 0, 0))
    out.extend(struct.pack(">3H", 0, 0, len(verts)))
    for x, y in verts:
        out.extend(struct.pack(">3h", x, y, 0))
    out.extend(struct.pack(">2H", 0, nf))
    ftbl_pos = len(out)
    out.extend(b"\x00" * (nf * 4))

    fi = 0
    for cidx, vidxs in poly_recs:
        struct.pack_into(">I", out, ftbl_pos + fi * 4, dst_base + len(out))
        planes = tuple(0xFFFF if (cidx & (1 << b)) else 0 for b in range(4))
        out.extend(struct.pack(">H4H4H", len(vidxs), *planes, 0, 0, 0, 0))
        out.extend(struct.pack(f">{len(vidxs)}H", *(vi * 6 for vi in vidxs)))
        fi += 1
    for _cidx, iu, iv in line_recs:
        struct.pack_into(">I", out, ftbl_pos + fi * 4, dst_base + len(out))
        out.extend(struct.pack(">4H", 0xFFFF, 0x0000, iu * 6, iv * 6))
        fi += 1
    return bytes(out)


def make_scaled_mountain(
    nc_mtn_raw: bytes,
    nc_mtn_base: int,
    nc_vpool: bytes,
    target_h: int,
    target_xy_half: int,
    color_remap: dict[int, int],
) -> tuple[bytes, int, int]:
    """Inline a native ST NC mountain and scale peak height + base footprint accurately."""
    mbytes_in, mbase, mrel = inline_shared_vert_model(nc_mtn_raw, nc_mtn_base, nc_vpool, 0xFFFF, 0, color_remap)
    out = bytearray(mbytes_in)
    mw5 = struct.unpack_from(">h", out, 10)[0]
    mnv = struct.unpack_from(">H", out, 14)[0]
    assert mw5 == 0 and mnv == 5, f"Expected inline 5-vert mountain, got w5={mw5} nv={mnv}"
    orig_vs = [struct.unpack_from(">3h", out, 16 + i * 6) for i in range(mnv)]
    orig_h = max(v[2] for v in orig_vs)
    orig_xy = max(max(abs(v[0]), abs(v[1])) for v in orig_vs)
    # Use the mountain's actual footprint span (orig_x_span/2 or orig_xy) proportionally
    new_vs: list[tuple[int, int, int]] = []
    for vx, vy, vz in orig_vs:
        if vz > 0:
            new_vs.append((int(round(vx * target_xy_half / orig_xy)),
                           int(round(vy * target_xy_half / orig_xy)),
                           int(target_h)))
        else:
            new_vs.append((int(round(vx * target_xy_half / orig_xy)),
                           int(round(vy * target_xy_half / orig_xy)),
                           0))
    for i, (vx, vy, vz) in enumerate(new_vs):
        struct.pack_into(">3h", out, 16 + i * 6, vx, vy, vz)
    # Verify outward normals (nz < 0) on every face
    mnf = struct.unpack_from(">H", out, 16 + mnv * 6 + 2)[0]
    mfps = struct.unpack_from(f">{mnf}I", out, 16 + mnv * 6 + 4)
    for fi, fp in enumerate(mfps):
        fo = fp - mbase
        k = struct.unpack_from(">H", out, fo)[0]
        vis = [v // 6 for v in struct.unpack_from(f">{k}H", out, fo + 18)]
        p0, p1, p2 = new_vs[vis[0]], new_vs[vis[1]], new_vs[vis[2]]
        e1 = (p1[0] - p0[0], p1[1] - p0[1])
        e2 = (p2[0] - p0[0], p2[1] - p0[1])
        nz = e1[0] * e2[1] - e1[1] * e2[0]
        assert nz < 0, f"Scaled mountain face {fi} flipped normal nz={nz}"
    return bytes(out), mbase, mrel


def decode_st_vpool(vpool: bytes) -> list[tuple[int, int, int]]:
    """Decode ST F-19 shared vertex pool matching OV0 $024524..$02459a."""
    p = 0
    nv = struct.unpack_from(">H", vpool, p)[0]
    p += 2
    xi = vpool[p : p + nv]
    p += nv
    yi = vpool[p : p + nv]
    p += nv
    zi = vpool[p : p + nv]
    p += nv
    if p & 1:
        p += 1
    nx = struct.unpack_from(">H", vpool, p)[0]
    p += 2
    xs = struct.unpack_from(f">{nx}h", vpool, p)
    p += nx * 2
    ny = struct.unpack_from(">H", vpool, p)[0]
    p += 2
    ys = struct.unpack_from(f">{ny}h", vpool, p)
    p += ny * 2
    nz = struct.unpack_from(">H", vpool, p)[0]
    p += 2
    zs = struct.unpack_from(f">{nz}h", vpool, p)
    p += nz * 2
    return [(xs[xi[i]], ys[yi[i]], zs[zi[i]]) for i in range(nv)]


def inline_shared_vert_model(
    src_bytes: bytes,
    src_base: int,
    src_vpool: bytes,
    lod_dist: int = 0xFFFF,
    lod_mid: int = 0,
    color_remap: dict[int, int] | None = None,
) -> tuple[bytes, int, int]:
    """Convert a shared-vertex ST model (w5 < 0) into a self-contained inline model (w5 = 0).

    Returns (new_bytes, dummy_src_base, reloc_count).
    """
    w0, _w1, _w2, w3, w4 = struct.unpack_from(">5H", src_bytes, 0)
    w5 = struct.unpack_from(">h", src_bytes, 10)[0]
    assert w5 < 0, f"Expected shared-vertex model (w5 < 0), got w5={w5}"
    nv = -w5
    vidxs = struct.unpack_from(f">{nv}H", src_bytes, 12)
    pool = decode_st_vpool(src_vpool)
    verts = [pool[vi] for vi in vidxs]

    off = 12 + nv * 2
    z0, nf = struct.unpack_from(">2H", src_bytes, off)
    fptrs = struct.unpack_from(f">{nf}I", src_bytes, off + 4)

    dummy_base = 0x014000
    out = bytearray()
    out.extend(struct.pack(">5H", w0, lod_dist, lod_mid * 4, w3, w4))
    out.extend(struct.pack(">3H", 0, 0, nv))
    for x, y, z in verts:
        out.extend(struct.pack(">3h", x, y, z))
    out.extend(struct.pack(">2H", z0, nf))
    ftbl_pos = len(out)
    out.extend(b"\x00" * (nf * 4))

    for fi, fp in enumerate(fptrs):
        fo = fp - src_base
        k = struct.unpack_from(">H", src_bytes, fo)[0]
        rec = bytearray(src_bytes[fo : fo + 18 + k * 2])
        if color_remap:
            planes = struct.unpack_from(">4H", rec, 2)
            cidx = sum((1 << b) for b in range(4) if planes[b])
            if cidx in color_remap:
                nc = color_remap[cidx]
                new_planes = tuple(0xFFFF if (nc & (1 << b)) else 0 for b in range(4))
                struct.pack_into(">4H", rec, 2, *new_planes)
        struct.pack_into(">I", out, ftbl_pos + fi * 4, dummy_base + len(out))
        out.extend(rec)
    return bytes(out), dummy_base, nf


def compact_and_patch_tail(
    biome: dict,
    *,
    cru_raw: bytes,
    biome_nm: str,
    ocean_mid: int,
    land_mid: int,
    l0_base_mids: list[int],
    carrier_ptrs: dict[str, int] | None = None,
    extra_st_models: dict[int, tuple[bytes, int, int]] | None = None,
    extra_alias_mids: dict[int, int] | None = None,
    set_valid_n_mod: int | None = None,
    keep_slots: set[int] | None = None,
    land_copy_mids: list[int] | None = None,
    empty_mids: set[int] | None = None,
    cru_flat_mids: list[int] | None = None,
    clear_lod_mids: set[int] | None = None,
    empty_src_mid: int | None = None,
) -> tuple[bytes, int, int]:
    """Compact mod_blob, relocate retained models, and inject compiled L0/flat/extra models.

    Returns (patched_tail_bytes, geo_valid_n_mod, end_addr).
    """
    ptrs_full, mid_tables, mod_blob_in = parse_st_tail(biome["tail"])
    old_ptrs = ptrs_full[:-1]
    base_n_mod = len(old_ptrs)
    keep_set = keep_slots or set()
    empty_set = set(empty_mids or ())
    flat_list = list(cru_flat_mids or ())
    clear_lod_set = set(clear_lod_mids or ())

    # Map original unique bases -> src_bytes
    uniq_old = sorted(set(old_ptrs))
    old_end = 0x14000 + len(mod_blob_in)
    old_slices: dict[int, bytes] = {}
    for idx, sb in enumerate(uniq_old):
        nxt = uniq_old[idx + 1] if idx + 1 < len(uniq_old) else old_end
        old_slices[sb] = mod_blob_in[sb - 0x14000 : nxt - 0x14000]

    # Determine which slots are replaced (do not need their original biome bytes)
    cru_parsed = decode_cru_pools(cru_raw)
    l0_compiled_polys: dict[int, list[tuple[int, list[tuple[int, int]]]]] = {}
    land_copies = set(land_copy_mids or [])
    for mid in l0_base_mids:
        if mid in keep_set or mid in land_copies or mid in flat_list or (extra_st_models and mid in extra_st_models):
            continue
        polys = decode_cru_l0_polys(cru_raw, mid, parsed=cru_parsed)
        if polys:
            l0_compiled_polys[mid] = polys
        else:
            land_copies.add(mid)

    replaced_slots: set[int] = set()
    if carrier_ptrs is not None:
        replaced_slots.update((0x4B, 0x5A, 0x12, 0x50, 0x52))
    if extra_st_models:
        replaced_slots.update(extra_st_models.keys())
    if extra_alias_mids:
        replaced_slots.update(extra_alias_mids.keys())
    replaced_slots.update(empty_set)
    replaced_slots.update(flat_list)
    replaced_slots.update(l0_compiled_polys.keys())
    replaced_slots.update(land_copies)

    # Retained unique old bases: still referenced by at least one non-replaced slot
    needed_bases = {old_ptrs[s] for s in range(base_n_mod) if s not in replaced_slots}
    # Solid land source bytes for any empty CRU L0 models (e.g. VN 0x00, KO 0x02)
    land_src_base, land_src_bytes = old_ptrs[0x00], old_slices[old_ptrs[0x00]]
    assert len(land_src_bytes) == 54, f"Expected 54B solid land at slot 0x00, got {len(land_src_bytes)}"
    # Shared 20 B empty model for Amiga-empty slots & unused gap padding
    if empty_src_mid is None:
        empty_src_mid = 0x24 if biome_nm == "CE" else 0x32
    empty_src_bytes = old_slices[old_ptrs[empty_src_mid]]
    assert len(empty_src_bytes) == 20 and struct.unpack_from(">H", empty_src_bytes, 0)[0] == 0, (
        f"Expected 20B empty model at {biome_nm} slot {empty_src_mid:#x}, got len={len(empty_src_bytes)}"
    )

    # Compact retained models contiguously from $014000
    new_blob = bytearray()
    reloc_base_map: dict[int, int] = {}
    for sb in uniq_old:
        if sb not in needed_bases:
            continue
        if len(new_blob) & 1:
            new_blob.append(0)
        raw_m = old_slices[sb]
        dst = 0x14000 + len(new_blob)
        rel_cnt = 0
        i = 0
        se = sb + len(raw_m)
        while i <= len(raw_m) - 4:
            v = struct.unpack_from(">I", raw_m, i)[0]
            if sb <= v < se:
                rel_cnt += 1
                i += 4
            else:
                i += 2
        new_blob.extend(relocate_st_model(raw_m, sb, dst, rel_cnt))
        reloc_base_map[sb] = dst

    new_ptrs: list[int] = [reloc_base_map.get(old_ptrs[s], 0) for s in range(base_n_mod)]

    # Clear broken LOD jumps (w1=0xFFFF, w2=0) on retained slots whose LOD target was replaced
    if clear_lod_set:
        # Count how many retained slots share each old base
        base_use: dict[int, list[int]] = {}
        for s in range(base_n_mod):
            if s not in replaced_slots:
                base_use.setdefault(old_ptrs[s], []).append(s)
        for s in sorted(clear_lod_set):
            if s >= base_n_mod or s in replaced_slots:
                continue
            sb = old_ptrs[s]
            if len(base_use.get(sb, [])) == 1:
                off = new_ptrs[s] - 0x14000
                struct.pack_into(">HH", new_blob, off + 2, 0xFFFF, 0x0000)
            else:
                # Emit a dedicated copy so sibling slots keep their original LOD
                if len(new_blob) & 1:
                    new_blob.append(0)
                raw_m = old_slices[sb]
                dst = 0x14000 + len(new_blob)
                rel_cnt = 0
                i = 0
                se = sb + len(raw_m)
                while i <= len(raw_m) - 4:
                    v = struct.unpack_from(">I", raw_m, i)[0]
                    if sb <= v < se:
                        rel_cnt += 1
                        i += 4
                    else:
                        i += 2
                new_blob.extend(relocate_st_model(raw_m, sb, dst, rel_cnt, lod_dist=0xFFFF, lod_mid=0))
                new_ptrs[s] = dst

    # Emit one shared 20 B empty model if needed for empty_mids or gap slots
    if len(new_blob) & 1:
        new_blob.append(0)
    shared_empty_ptr = 0x14000 + len(new_blob)
    new_blob.extend(empty_src_bytes)

    # Inject resident carrier battle group kit ($0a2000+) on CE biome
    geo_valid_n_mod = base_n_mod
    if carrier_ptrs is not None:
        assert base_n_mod == 0x5E, f"Expected stock ST CE with 0x5e slots, got {base_n_mod:#x}"
        new_ptrs[0x4B] = carrier_ptrs["carrier_near"]
        new_ptrs[0x5A] = carrier_ptrs["carrier_mid"]
        new_ptrs[0x12] = carrier_ptrs["dest_near"]
        new_ptrs[0x50] = carrier_ptrs["island"]
        new_ptrs[0x52] = carrier_ptrs["mast"]
        new_ptrs.append(carrier_ptrs["carrier_far"])  # $5e
        new_ptrs.append(carrier_ptrs["dest_far"])     # $5f

    # Ensure ptrs table covers all injected/emptied/aliased slots (pad gaps with empty20)
    max_needed = max(
        list(l0_compiled_polys.keys())
        + list(land_copies)
        + list(empty_set)
        + flat_list
        + list((extra_st_models or {}).keys())
        + list((extra_alias_mids or {}).keys())
        + [len(new_ptrs) - 1]
    )
    while len(new_ptrs) <= max_needed:
        new_ptrs.append(shared_empty_ptr)

    # Assign shared 20 B empty model to all Amiga-empty slots
    for dst_mid in sorted(empty_set):
        new_ptrs[dst_mid] = shared_empty_ptr

    # Inject extra native ST models (scaled mountains, ships, oil rigs, tank, TEL, pump)
    if extra_st_models:
        for dst_mid in sorted(extra_st_models.keys()):
            src_bytes, src_base, exp_rel = extra_st_models[dst_mid]
            assert struct.unpack_from(">h", src_bytes, 10)[0] >= 0, (
                f"extra_st_models[{dst_mid:#x}] must use inline vertices (w5 >= 0)!"
            )
            if len(new_blob) & 1:
                new_blob.append(0)
            dst = 0x14000 + len(new_blob)
            new_blob.extend(relocate_st_model(src_bytes, src_base, dst, exp_rel))
            new_ptrs[dst_mid] = dst

    # Inject solid land copies for empty 14 B CRU L0 models (e.g. VN 0x00, KO 0x02)
    for dst_mid in sorted(land_copies):
        if len(new_blob) & 1:
            new_blob.append(0)
        dst = 0x14000 + len(new_blob)
        new_blob.extend(relocate_st_model(land_src_bytes, land_src_base, dst, 1))
        new_ptrs[dst_mid] = dst

    # Compile and append all Amiga L0 coastline quadrant models
    for dst_mid in sorted(l0_compiled_polys.keys()):
        if len(new_blob) & 1:
            new_blob.append(0)
        dst = 0x14000 + len(new_blob)
        compiled = compile_cru_l0_to_st(l0_compiled_polys[dst_mid], dst, ocean_mid, land_mid)
        new_blob.extend(compiled)
        new_ptrs[dst_mid] = dst

    # Compile and append flat (w4 == 0, zero-collision) Amiga .CRU ground/road/patch models
    for dst_mid in sorted(set(flat_list)):
        if len(new_blob) & 1:
            new_blob.append(0)
        dst = 0x14000 + len(new_blob)
        compiled = compile_cru_flat_to_st(cru_raw, dst_mid, dst, biome_nm, parsed=cru_parsed)
        new_blob.extend(compiled)
        new_ptrs[dst_mid] = dst

    # Apply alias slots (runs AFTER extra_st_models/flat so aliases can target injected models!)
    if extra_alias_mids:
        for dst_mid, src_mid in extra_alias_mids.items():
            assert new_ptrs[src_mid] != 0, f"Alias {dst_mid:#x}->{src_mid:#x} points to unassigned slot!"
            new_ptrs[dst_mid] = new_ptrs[src_mid]
        geo_valid_n_mod = len(new_ptrs)

    if set_valid_n_mod is not None:
        geo_valid_n_mod = set_valid_n_mod

    end_addr = 0x14000 + len(new_blob)
    assert end_addr + MAX_DYNAMIC_MODELS < 0x01EDC8, (
        f"World mod_blob end ${end_addr:06x} + dynamic {MAX_DYNAMIC_MODELS} B overflows F23 ($01edc8)!"
    )
    new_ptrs.append(end_addr)
    assert len(new_ptrs) <= 0x65, f"Too many world model slots: {len(new_ptrs)} > $65 (hits aircraft slots at $66)"
    assert all(p != 0 for p in new_ptrs), "Unassigned model pointer slot!"

    out = bytearray()
    out.extend(struct.pack(">H", len(new_ptrs) - 1))
    out.extend(struct.pack(f">{len(new_ptrs)}I", *new_ptrs))
    out.extend(mid_tables)
    out.extend(new_blob)
    return bytes(out), geo_valid_n_mod, end_addr


def extract_l0_base_mids(cru_raw: bytes) -> list[int]:
    offs = struct.unpack_from(">8I", cru_raw, 0)
    s0 = cru_raw[offs[0] : offs[1]]
    s1 = cru_raw[offs[1] : offs[2]]
    cnts = struct.unpack_from(">128h", s0, 0x24)
    ptrs = struct.unpack_from(">128I", s0, 0x124)
    geo = s0[0x324:]
    base_mids: set[int] = set()
    for t in set(s1[16:80]):
        ci = 96 + t
        for k in range(cnts[ci] + 1):
            x, y, z, rm = struct.unpack_from(">hhhH", geo, ptrs[ci] + k * 8)
            if x == 0 and y == 0 and z == 0:
                base_mids.add(rm & 0x7F)
    return sorted(base_mids)


def patch_tail_models(
    biome: dict,
    carrier_ptrs: dict[str, int] | None = None,
    extra_alias_mids: dict[int, int] | None = None,
) -> tuple[bytes, int]:
    """Return (patched_tail_bytes, geo_valid_n_mod) preserving stock mod_blob end_addr."""
    ptrs_full, mid_tables, mod_blob_in = parse_st_tail(biome["tail"])
    ptrs = ptrs_full[:-1]  # strip end-of-blob sentinel
    geo_valid_n_mod = len(ptrs)
    end_addr = 0x14000 + len(mod_blob_in)

    if carrier_ptrs is not None:
        # Stock ST CE has 0x5E valid slots ($00..$5d). Point battle group slots at resident $0a2000+.
        assert len(ptrs) == 0x5E, f"Expected stock ST CE with 0x5e slots, got {len(ptrs):#x}"
        ptrs[0x4B] = carrier_ptrs["carrier_near"]
        ptrs[0x5A] = carrier_ptrs["carrier_mid"]
        ptrs[0x12] = carrier_ptrs["dest_near"]
        # ST CE slot $4e is an existing 20-byte empty model used as island/mast far LOD.
        ptrs[0x50] = carrier_ptrs["island"]
        ptrs[0x52] = carrier_ptrs["mast"]
        # Append LOD-only far slots ($5e carrier_far, $5f dest_far); keep geo_valid_n_mod = 0x5E
        # so Amiga-only geo IDs >= 0x5E (e.g. VN 0x5f, CU 0x60) remap cleanly to fallback 0x50.
        ptrs.append(carrier_ptrs["carrier_far"])
        ptrs.append(carrier_ptrs["dest_far"])

    if extra_alias_mids:
        max_mid = max(extra_alias_mids.keys())
        while len(ptrs) <= max_mid:
            ptrs.append(ptrs[0])
        for dst_mid, src_mid in extra_alias_mids.items():
            ptrs[dst_mid] = ptrs[src_mid]
        geo_valid_n_mod = len(ptrs)

    assert end_addr + MAX_DYNAMIC_MODELS < 0x01EDC8, (
        f"World mod_blob end ${end_addr:06x} + dynamic {MAX_DYNAMIC_MODELS} B overflows F23 ($01edc8)!"
    )
    ptrs.append(end_addr)
    assert len(ptrs) <= 0x65, f"Too many world model slots: {len(ptrs)} > $65 (hits aircraft slots at $66)"

    out = bytearray()
    out.extend(struct.pack(">H", len(ptrs) - 1))
    out.extend(struct.pack(f">{len(ptrs)}I", *ptrs))
    out.extend(mid_tables)
    out.extend(mod_blob_in)
    return bytes(out), geo_valid_n_mod


def audit_built_world(
    code: str,
    cru_raw: bytes,
    cld_raw: bytes,
    wbin: bytes,
    biome_nm: str,
    *,
    allowed_ocean_mids: set[int] | None = None,
    geo_remap_override: dict[int, int] | None = None,
) -> None:
    """Hard build-time audit gate: zero phantom solids, zero broken sites/LODs/ocean hazards."""
    parsed = decode_cru_pools(cru_raw)
    pools, offs, s7 = parsed
    px, py, pz = pools
    tbl = struct.unpack_from(">131I", s7, 0)
    l0_bases = set(extract_l0_base_mids(cru_raw))

    built = parse_st_world(wbin, 0, len(wbin) // 512)
    ptrs_w, mid_tbl_w, blob_w = parse_st_tail(built["tail"])
    n_slots = len(ptrs_w) - 1
    assert len(ptrs_w) <= 0x65, f"{code}: too many ptr slots {len(ptrs_w)} > 0x65"
    end_addr = 0x14000 + len(blob_w)
    assert end_addr + MAX_DYNAMIC_MODELS < 0x01EDC8, (
        f"{code}: mod_blob end ${end_addr:06x} + {MAX_DYNAMIC_MODELS} >= $01edc8"
    )

    # Safe ST vpool decode
    vp = 0
    nvp = struct.unpack_from(">H", mid_tbl_w, vp)[0]; vp += 2
    xi = mid_tbl_w[vp : vp + nvp]; vp += nvp
    yi = mid_tbl_w[vp : vp + nvp]; vp += nvp
    zi = mid_tbl_w[vp : vp + nvp]; vp += nvp
    if vp & 1: vp += 1
    nx = struct.unpack_from(">H", mid_tbl_w, vp)[0]; vp += 2
    xsp = struct.unpack_from(f">{nx}h", mid_tbl_w, vp); vp += nx * 2
    ny = struct.unpack_from(">H", mid_tbl_w, vp)[0]; vp += 2
    ysp = struct.unpack_from(f">{ny}h", mid_tbl_w, vp); vp += ny * 2
    nz = struct.unpack_from(">H", mid_tbl_w, vp)[0]; vp += 2
    zsp = struct.unpack_from(f">{nz}h", mid_tbl_w, vp); vp += nz * 2

    def st_metrics(mid: int) -> dict:
        base = ptrs_w[mid]
        if base < 0x14000 or base >= end_addr:
            return {"ext": True, "sz": 0, "z_max": 50, "w4": 1, "w0": 1, "w1": 0xFFFF, "w2": 0}
        off = base - 0x14000
        nxt = min([x - 0x14000 for x in ptrs_w if base < x <= end_addr] + [len(blob_w)])
        m = blob_w[off:nxt]
        w0, w1, w2, _w3, w4 = struct.unpack_from(">5H", m, 0)
        w5 = struct.unpack_from(">h", m, 10)[0]
        if len(m) <= 20:
            return {"ext": False, "sz": len(m), "z_max": 0, "w4": w4, "w0": w0, "w1": w1, "w2": w2}
        zs: list[int] = []
        if w5 < 0:
            for vi in struct.unpack_from(f">{-w5}H", m, 12):
                if vi < nvp and zi[vi] < nz:
                    zs.append(zsp[zi[vi]])
        else:
            nv = struct.unpack_from(">H", m, 14)[0]
            for i in range(nv):
                if 16 + i * 6 + 6 <= len(m):
                    zs.append(struct.unpack_from(">h", m, 16 + i * 6 + 4)[0])
        return {
            "ext": False, "sz": len(m), "z_max": max(zs) if zs else 0,
            "w4": w4, "w0": w0, "w1": w1, "w2": w2,
        }

    def am_metrics(mid: int) -> dict:
        off = tbl[mid] - offs[7]
        nxts = [x - offs[7] for x in tbl if x - offs[7] > off]
        end = min(nxts) if nxts else len(s7)
        m = s7[off:end]
        if len(m) <= 20:
            return {"sz": len(m), "y_max": 0}
        n_pl = struct.unpack_from(">h", m, 0x16)[0] + 1
        ef8 = 0x18 + n_pl * 10
        if ef8 + 6 > len(m):
            return {"sz": len(m), "y_max": -1}
        ov, _oe, _ob = struct.unpack_from(">HHH", m, ef8)
        vp2 = ef8 + ov
        if vp2 + 2 > len(m):
            return {"sz": len(m), "y_max": -1}
        nvr = struct.unpack_from(">h", m, vp2)[0]
        vp2 += 2
        ys: list[int] = []
        if nvr < 0:
            for i in range(-nvr + 1):
                if vp2 + i * 3 + 3 <= len(m):
                    ys.append(py[m[vp2 + i * 3 + 1]])
        else:
            for i in range(nvr + 1):
                if vp2 + i * 6 + 6 <= len(m):
                    ys.append(struct.unpack_from(">h", m, vp2 + i * 6 + 2)[0])
        return {"sz": len(m), "y_max": (max(ys) // 2) if ys else 0}

    grid = built["grid"]
    geo = built["geo"]
    reg = built["reg"]
    cnts = struct.unpack_from(">128h", grid, 1344)
    gptrs = [p - 0x1006 for p in struct.unpack_from(">128I", grid, 1600)]
    remap = geo_remap_override or {}

    # Collect raw Amiga geo mids (mapped through geo_remap_override) for checks 1 & 2
    s0 = cru_raw[offs[0] : offs[1]]
    am_cnts = struct.unpack_from(">128h", s0, 0x24)
    am_ptrs = struct.unpack_from(">128I", s0, 0x124)
    am_geo = s0[0x324:]
    used_non_base: set[int] = set()
    for ci in range(128):
        if am_cnts[ci] < 0:
            continue
        for k in range(am_cnts[ci] + 1):
            ox, oy, oz, rm = struct.unpack_from(">hhhH", am_geo, am_ptrs[ci] + k * 8)
            am_mid = rm & 0x7F
            if ci >= 96 and (ox, oy, oz) == (0, 0, 0):
                continue
            st_mid = remap.get(am_mid, am_mid)
            used_non_base.add((am_mid, st_mid))

    # Check 1 & 2: Zero Amiga-empty -> non-empty ST, and zero Amiga-flat -> tall/collidable ST
    dynamic_empty_ok = {0x54, 0x55, 0x56}
    for am_mid, st_mid in sorted(used_non_base):
        am = am_metrics(am_mid)
        stm = st_metrics(st_mid)
        if am_mid in dynamic_empty_ok or am_mid in l0_bases:
            continue
        if am["sz"] <= 20:
            assert not stm["ext"] and stm["sz"] <= 20 and stm["w0"] == 0, (
                f"{code}: AUDIT FAIL empty mid AM={am_mid:#x}({am['sz']}B) -> ST={st_mid:#x}({stm})"
            )
        elif am["y_max"] == 0:
            assert not stm["ext"] and stm["z_max"] == 0 and stm["w4"] == 0, (
                f"{code}: AUDIT FAIL flat mid AM={am_mid:#x}(h=0) -> ST={st_mid:#x}({stm})"
            )

    # Check 3: Zero broken SITE targets (sites[3..ns-1])
    flat_airbase_ok = {0x15, 0x20, 0x51} if code == "ME" else ({0x15, 0x20} if biome_nm == "CE" else {0x20})
    for si in range(3, built["ns"]):
        smid = struct.unpack_from(">H", built["sites"], si * 16 + 14)[0] & 0x7F
        assert smid < n_slots, f"{code}: AUDIT FAIL site[{si}] mid={smid:#x} >= n_slots={n_slots:#x}"
        stm = st_metrics(smid)
        if not stm["ext"]:
            assert stm["sz"] > 20, f"{code}: AUDIT FAIL site[{si}] mid={smid:#x} is empty ({stm['sz']}B)"
            if smid not in flat_airbase_ok:
                assert stm["z_max"] > 0, (
                    f"{code}: AUDIT FAIL non-airbase site[{si}] mid={smid:#x} is flat ({stm})"
                )

    # Check 4: Zero OOB LOD pointers in built world
    for mid in range(n_slots):
        stm = st_metrics(mid)
        if stm["ext"] or stm["sz"] <= 20:
            continue
        if stm["w1"] != 0xFFFF and stm["w2"] != 0:
            assert stm["w2"] % 4 == 0, f"{code}: AUDIT FAIL mid={mid:#x} unaligned LOD w2={stm['w2']:#x}"
            ltgt = stm["w2"] // 4
            assert ltgt < n_slots, f"{code}: AUDIT FAIL mid={mid:#x} OOB LOD target {ltgt:#x} >= {n_slots:#x}"

    # Check 5: Zero unexpected ocean phantom solids at L0, L1, L2
    ok_ocean = allowed_ocean_mids or set()
    l0 = grid[0:64]
    l1 = grid[64:320]
    l2 = grid[320:832]
    for r in range(8):
        for c in range(8):
            ci = 96 + l0[r * 8 + c]
            if cnts[ci] < 0:
                continue
            for k in range(cnts[ci] + 1):
                ox, oy, oz, rm = struct.unpack_from(">hhhH", geo, gptrs[ci] + k * 8)
                mid = rm & 0x7F
                if (ox, oy, oz) == (0, 0, 0):
                    continue
                rx = c * 2 + (1 if ox >= 0 else 0)
                ry = r * 2 + (1 if oy >= 0 else 0)
                if reg[(15 - ry) * 16 + rx] == 0x0E and st_metrics(mid)["z_max"] > 0:
                    assert mid in ok_ocean, (
                        f"{code}: AUDIT FAIL unexpected L0 ocean 3D mid={mid:#x} ({st_metrics(mid)})"
                    )
    for ry in range(16):
        for rx in range(16):
            ci = 64 + l1[ry * 16 + rx]
            if cnts[ci] < 0 or reg[(15 - ry) * 16 + rx] != 0x0E:
                continue
            for k in range(cnts[ci] + 1):
                mid = struct.unpack_from(">H", geo, gptrs[ci] + k * 8 + 6)[0] & 0x7F
                if st_metrics(mid)["z_max"] > 0:
                    assert mid in ok_ocean, (
                        f"{code}: AUDIT FAIL unexpected L1 ocean 3D mid={mid:#x} ({st_metrics(mid)})"
                    )
    for gy in range(64):
        for gx in range(64):
            m1 = l1[(gy >> 2) * 16 + (gx >> 2)]
            m2 = l2[(m1 << 4) | ((gy & 3) << 2) | (gx & 3)]
            ci = 32 + m2
            if cnts[ci] < 0 or reg[(15 - (gy >> 2)) * 16 + (gx >> 2)] != 0x0E:
                continue
            for k in range(cnts[ci] + 1):
                mid = struct.unpack_from(">H", geo, gptrs[ci] + k * 8 + 6)[0] & 0x7F
                if st_metrics(mid)["z_max"] > 0:
                    assert mid in ok_ocean, (
                        f"{code}: AUDIT FAIL unexpected L2 ocean 3D mid={mid:#x} ({st_metrics(mid)})"
                    )
    print(f"    AUDIT OK {code}: zero phantom solids, zero broken sites/LODs, zero ocean hazards!")


def build_st_world(
    cru_raw: bytes,
    cld_raw: bytes,
    biome: dict,
    pal64: bytes | None = None,
    verify_mode: bool = False,
    tail_override: tuple[bytes, int] | None = None,
    fallback_mid: int | None = None,
    geo_remap_override: dict[int, int] | None = None,
    cap_promote_indices: set[int] | None = None,
) -> tuple[bytes, dict]:
    offs = struct.unpack_from(">8I", cru_raw, 0)
    s0 = cru_raw[offs[0] : offs[1]]
    s1 = cru_raw[offs[1] : offs[2]]
    assert len(s1) == 1360, f"Unexpected sec[1] len={len(s1)}"
    assert len(s0) >= 0x324

    # 1. Grid: 1344 B terrain + 256 B cell counts + 512 B $1006-based cell pointers
    grid = bytearray(2112)
    grid[0:1344] = s1[16:1360]
    grid[1344:1600] = s0[0x24:0x124]
    ptrs_in = struct.unpack_from(">128I", s0, 0x124)
    geo_in = s0[0x324:]
    assert ptrs_in[-1] == len(geo_in), f"sec[0] end ptr {ptrs_in[-1]:#x} != geo len {len(geo_in):#x}"
    assert len(geo_in) % 8 == 0
    for i, pv in enumerate(ptrs_in):
        struct.pack_into(">I", grid, 1600 + i * 4, pv + 0x1006)

    # 2. Geo instances: remap any Amiga-only model ID >= valid_n_mod (exclude end sentinel!)
    if tail_override is not None:
        tail_bytes, valid_n_mod = tail_override
        n_mod = valid_n_mod + 1
    else:
        tail_bytes = biome["tail"]
        n_mod = biome["n_mod"]
        valid_n_mod = n_mod - 1 if not verify_mode else n_mod
    geo = bytearray(geo_in)
    remapped = 0
    if fallback_mid is None:
        fallback_mid = 0x50 if valid_n_mod > 0x50 else (valid_n_mod - 1)
    for j in range(0, len(geo), 8):
        x, y, z, raw_mid = struct.unpack_from(">4H", geo, j)
        mid = raw_mid & 0x7F
        flag = raw_mid & 0x80
        # Normalize sunken/misaligned Amiga L3 carrier battle group coords to native ST offsets
        if not verify_mode:
            if z == 0xFF38 and mid in (0x4B, 0x49):
                struct.pack_into(">3H", geo, j, 0x0000, 0x0000, 0x0000)
            elif z == 0x0085 and mid in (0x50, 0x52):
                struct.pack_into(">3H", geo, j, 0xFFCE, 0x003C, 0x0020)
            elif z == 0x00A1 and mid in (0x52, 0x53):
                struct.pack_into(">3H", geo, j, 0xFFCE, 0x0058, 0x0040)
        if geo_remap_override and mid in geo_remap_override:
            struct.pack_into(">H", geo, j + 6, flag | geo_remap_override[mid])
            remapped += 1
        elif mid >= valid_n_mod:
            # Map Amiga-only buildings/props cleanly to a genuine ground building fallback
            new_mid = fallback_mid
            struct.pack_into(">H", geo, j + 6, flag | new_mid)
            remapped += 1

    # 3. CLD unpack: hdr(8B) + sites(ns*16) + np(2B) + planes(np*36) + meta(3x128B) + reg(256B) + 100 names
    w0, ns, w6, w7 = struct.unpack_from(">4H", cld_raw, 0)
    assert ns <= 75, f"ns={ns} > 75"
    p = 8
    sites = cld_raw[p : p + ns * 16]
    if not verify_mode:
        for si in range(ns):
            smid = struct.unpack_from(">H", sites, si * 16 + 14)[0] & 0x7F
            assert smid < valid_n_mod, f"site[{si}] model_id {smid:#x} >= valid_n_mod {valid_n_mod:#x}"
    p += ns * 16
    np = struct.unpack_from(">H", cld_raw, p)[0]
    p += 2
    assert np <= 20, f"np={np} > 20"
    planes = bytearray(cld_raw[p : p + np * 36])
    p += np * 36
    # Validate every plane type in 0..28 (type is word 11 at byte +22; flags word 12 at +24)
    for i in range(np):
        ptype = struct.unpack_from(">H", planes, i * 36 + 22)[0]
        assert 0 <= ptype <= 28 or ptype == 0xFFFF, f"plane[{i}] bad type={ptype}"
    # Promote selected grounded interceptors to active CAP patrol (bit 7 = $0080)
    if not verify_mode and cap_promote_indices:
        for i in cap_promote_indices:
            if i < np:
                flg = struct.unpack_from(">H", planes, i * 36 + 24)[0]
                struct.pack_into(">H", planes, i * 36 + 24, flg | 0x0080)
    # Zero-extend first 100 bytes of each 128 B meta bank -> 300 BE words (600 B)
    meta = bytearray(600)
    for bank in range(3):
        src_b = cld_raw[p + bank * 128 : p + bank * 128 + 100]
        for k, v in enumerate(src_b):
            # Normalize Amiga carrier meta0 low nibble 0x0d -> ST ship type 0x0c
            if not verify_mode and bank == 0 and (v & 0x0F) == 0x0D:
                v = (v & 0xF0) | 0x0C
            struct.pack_into(">H", meta, (bank * 100 + k) * 2, v)
    p += 384
    reg = cld_raw[p : p + 256]
    p += 256
    n0 = p
    for _ in range(100):
        p = cld_raw.index(0, p) + 1
    names_raw = cld_raw[n0:p]
    # Keep uppercase ASCII like native ST F-19 names
    names = names_raw.upper()
    assert len(names) <= 750, f"names={len(names)} > 750"

    # 4. Assemble ST world stream matching ov0 $0243e6 byte-for-byte
    hdr8 = (biome["hdr8"][0], biome["hdr8"][1], biome["hdr8"][2], (w0 >> 8) & 0xFF, w0 & 0xFF, ns, w6, w7)
    out = bytearray()
    out.extend(pal64 if pal64 is not None else biome["pal"])
    out.extend(grid)
    out.extend(geo)
    out.extend(struct.pack(">8H", *hdr8))
    out.extend(sites)
    out.extend(struct.pack(">H", np))
    out.extend(planes)
    out.extend(meta)
    out.extend(reg)
    out.extend(names)
    if len(out) & 1:
        out.append(0)
    out.extend(tail_bytes)
    pad = (512 - (len(out) % 512)) % 512
    out.extend(b"\x00" * pad)

    info = {
        "len": len(out), "sectors": len(out) // 512,
        "ns": ns, "np": np, "geo_inst": len(geo) // 8,
        "remapped": remapped, "names_len": len(names), "n_mod": n_mod,
    }
    return bytes(out), info


def build_ac_and_bfm(f1a: bytes, fh0: bytes) -> tuple[bytes, bytes]:
    """Build 30x36B extended aircraft table (1,080 B) and 384 B fixed BFM dogfight table."""
    st_ac = f1a[0x2402 + 0x400 : 0x2402 + 0x400 + 20 * 36]
    out = bytearray()
    # Keep entries 0..18 verbatim from ST F-19 (preserving stock ST model_id offsets)
    # Note: Su-27 [4] model_id starts at $14 (20) and f19_ui.s swaps it to $16 (22 -> $7c) when F117 enabled.
    out.extend(st_ac[: 19 * 36])

    # Extract entries 19..28 + 29 ('None') from Amiga f117f h0+0x0d22e (stride 32 B)
    # New entries 19..28 use safe stock model_id offsets (<= $7c) for 1 MB fallback;
    # fn_apply_model upgrades [20] Mirage F-1 -> 23 ($7d) and [25] MiG-21 -> 24 ($7e) when hw_cam_ok==1!
    am_fallback_mod = {
        19: 10,  # MiG-17 -> $70 (MiG-23 Amiga)
        20: 16,  # Mirage F-1 -> $76 (F-5/Yak-38 fallback; $7d MIRAGE.SBN when F19CAM loaded)
        21: 8,   # F-15 -> $6e (F-14)
        22: 11,  # F-16 -> $71 (F-4E)
        23: 19,  # UH-60 -> $79 (Mi-24)
        24: 11,  # A-6 -> $71 (F-4E)
        25: 10,  # MiG-21 -> $70 (fallback; $7e MIG21.SBN when F19CAM loaded)
        26: 11,  # EF-111 -> $71 (F-4E)
        27: 18,  # C-5 -> $78 (Tu-95/767)
        28: 16,  # A-10 -> $76 (F-5)
    }
    base = 0x0D22E
    for idx in range(19, 29):
        r = fh0[base + idx * 32 : base + (idx + 1) * 32]
        n1 = r[:8].split(b"\0", 1)[0].upper()
        n2 = r[8:18].split(b"\0", 1)[0].upper()
        vals = list(struct.unpack(">7H", r[18:]))
        vals[4] = am_fallback_mod[idx]
        entry = bytearray(36)
        # ST layout: name (NUL-terminated, space-padded to 11 B) + nato (NUL-term, space-padded to 11 B) + 7x u16
        s1 = (n1 + b"\x00").ljust(11, b" ")[:11]
        s2 = (n2 + b"\x00").ljust(11, b" ")[:11]
        entry[0:11] = s1
        entry[11:22] = s2
        struct.pack_into(">7H", entry, 22, *vals)
        out.extend(entry)

    # Entry 29: 'NONE' sentinel (copied from ST entry 19)
    out.extend(st_ac[19 * 36 : 20 * 36])
    assert len(out) == 30 * 36 == 1080

    bfm = fh0[0xD9DE : 0xD9DE + 384]
    assert len(bfm) == 384
    return bytes(out), bfm


def compile_extra_sbn(fcat: dict[str, bytes], entry_name: str, align_len: int = 0) -> bytes:
    """Compile one Amiga .SBN fighter using build_f117a_models.py's exact symmetric compiler."""
    raw = fcat[entry_name]
    obj = bmod.decode_sbn_object(raw, 0) if False else bmod.decode_sbn_object(raw, 0x0A6)
    # Build ST symmetric model targeting a dummy base; f19_cam.s relocates via relative table or fixed base!
    # Wait: compile at exact runtime address inside build_cam_data() so zero relocation needed!
    return obj


def build_all(verify: bool = False, preview: bool = False) -> None:
    CAM_DIR.mkdir(parents=True, exist_ok=True)
    DUMPS_DIR.mkdir(parents=True, exist_ok=True)

    f1a = (ORIG_DIR / "FILES" / "F1A").read_bytes()
    f23 = (ORIG_DIR / "FILES" / "F23").read_bytes()
    fcat = read_cat(AM_DIR / "flight.cat")
    frnt = read_cat(AM_DIR / "frntdata.cat")
    gcat = read_cat(AM_DIR / "graphics.cat")
    fh_hunks, _ = read_amiga_hunks(AM_DIR / "f117f")
    m_hunks, _ = read_amiga_hunks(AM_DIR / "f117")
    fh0 = fh_hunks[0][1]

    # 1. Aircraft table (30x36B) & fixed BFM dogfight table (384B)
    ac_tbl, bfm_tbl = build_ac_and_bfm(f1a, fh0)
    (CAM_DIR / "f19_ac_tbl.bin").write_bytes(ac_tbl)
    (CAM_DIR / "f117_bfm.bin").write_bytes(bfm_tbl)
    print(f"Built f19_ac_tbl.bin ({len(ac_tbl)} B, 30x36) & f117_bfm.bin ({len(bfm_tbl)} B)")

    # 2. Parse all 4 native ST worlds as biomes
    biomes = {nm: parse_st_world(f23, sec, cnt) for nm, (sec, cnt) in ST_WORLD_SPECS.items()}

    # Round-trip verification on LBWORLD.CRU + LB.CLD vs stock ST_LB
    if verify:
        am_lb_cru = bk_depack(fcat["LBWORLD.CRU"])
        am_lb_cld = bk_depack(frnt["LB.CLD"])
        rt_bin, rt_info = build_st_world(am_lb_cru, am_lb_cld, biomes["LB"], verify_mode=True)
        rt = parse_st_world(rt_bin, 0, len(rt_bin) // 512)
        st_lb = biomes["LB"]
        g_diffs = sum(1 for a, b in zip(rt["grid"][:1344], st_lb["grid"][:1344]) if a != b)
        assert g_diffs <= 16, f"LB round-trip grid[0:1344] diffs={g_diffs}"
        assert rt["ns"] == st_lb["ns"] and rt["np"] == st_lb["np"]
        r_diffs = sum(1 for a, b in zip(rt["reg"], st_lb["reg"]) if a != b)
        assert r_diffs <= 4, f"LB round-trip reg256 diffs={r_diffs}"
        assert rt["n_mod"] == st_lb["n_mod"] and rt["tail"] == st_lb["tail"]
        print(f"  VERIFY LB round-trip: grid_diffs={g_diffs}/1344, reg_diffs={r_diffs}/256, ns={rt['ns']}, np={rt['np']}, mod_tail=EXACT ({rt_info['len']} B)")

        # Round-trip check Amiga LBWORLD.CRU L0 coastline ocean polygons vs native ST_LB
        lb_cru_parsed = decode_cru_pools(am_lb_cru)
        for mid in (0x01, 0x02, 0x05, 0x1D):
            cru_polys = decode_cru_l0_polys(am_lb_cru, mid, parsed=lb_cru_parsed)
            cru_ocean = {
                frozenset(pts) for col, pts in cru_polys if col == 0x0C
            }
            st_base, st_m = extract_st_model(st_lb["tail"], mid)
            if struct.unpack_from(">h", st_m, 10)[0] < 0:
                # 54 B quad model referencing global corner table ($0151aa -> cidx at +0x1e)
                cpl = struct.unpack_from(">4H", st_m, 0x1E)
                cidx = sum((1 << b) for b in range(4) if cpl[b])
                st_ocean = (
                    {frozenset([(2048, 2048), (2048, -2048), (-2048, -2048), (-2048, 2048)])}
                    if cidx == 6 else set()
                )
            else:
                nv = struct.unpack_from(">H", st_m, 14)[0]
                st_verts = [struct.unpack_from(">hh", st_m, 16 + i * 6) for i in range(nv)]
                nf = struct.unpack_from(">H", st_m, 16 + nv * 6 + 2)[0]
                fptrs = struct.unpack_from(f">{nf}I", st_m, 16 + nv * 6 + 4)
                st_ocean = set()
                for fp in fptrs:
                    fo = fp - st_base
                    fnv = struct.unpack_from(">H", st_m, fo)[0]
                    cpl = struct.unpack_from(">4H", st_m, fo + 2)
                    cidx = sum((1 << b) for b in range(4) if cpl[b])
                    if cidx == 6:
                        vidx = [x // 6 for x in struct.unpack_from(f">{fnv}H", st_m, fo + 18)]
                        st_ocean.add(frozenset(st_verts[vi] for vi in vidx))
            assert cru_ocean == st_ocean, f"LB L0 mid={mid:#x} ocean mismatch: CRU={cru_ocean} vs ST={st_ocean}"
        print("  VERIFY LB L0 coastlines: mid=0x01,0x02,0x05,0x1d ocean polygons EXACT MATCH vs ST_LB!")

    # 3. Build shared resident carrier battle group kit ($0a2000) & 5 new worlds (VN, ME, KU, CU, KO)
    carrier_blob, carrier_ptrs = build_resident_carrier_kit(biomes)
    (CAM_DIR / "carrier_kit.bin").write_bytes(carrier_blob)
    print(f"  carrier_kit.bin: {len(carrier_blob)} B @ ${CARRIER_KIT_ADDR:06x}..${CARRIER_KIT_ADDR + len(carrier_blob) - 1:06x}")
    # Inlined native ST NC 3D mountains (w5=0 self-contained verts + CE green/slate colors)
    # scaled accurately to each theater's true Amiga .CRU peak height & footprint.
    _, nc_vpool, _ = parse_st_tail(biomes["NC"]["tail"])
    nc_mtn_03_base, nc_mtn_03_raw = extract_st_model(biomes["NC"]["tail"], 0x03)
    nc_mtn_04_base, nc_mtn_04_raw = extract_st_model(biomes["NC"]["tail"], 0x04)
    mtn_color_ce = {15: 2, 11: 1, 12: 10, 8: 8}
    vn_mountains = {
        0x03: make_scaled_mountain(nc_mtn_03_raw, nc_mtn_03_base, nc_vpool, 96, 512, mtn_color_ce),
        0x04: make_scaled_mountain(nc_mtn_04_raw, nc_mtn_04_base, nc_vpool, 64, 256, mtn_color_ce),
    }
    cu_mountains = {
        0x03: make_scaled_mountain(nc_mtn_03_raw, nc_mtn_03_base, nc_vpool, 48, 256, mtn_color_ce),
        0x04: make_scaled_mountain(nc_mtn_04_raw, nc_mtn_04_base, nc_vpool, 32, 256, mtn_color_ce),
    }
    ko_mountains = {
        0x03: make_scaled_mountain(nc_mtn_03_raw, nc_mtn_03_base, nc_vpool, 160, 256, mtn_color_ce),
        0x63: make_scaled_mountain(nc_mtn_04_raw, nc_mtn_04_base, nc_vpool, 80, 128, mtn_color_ce),
    }

    # Reusable inline native ST 3D models (w5 == 0, verified reloc counts)
    def grab_inline(bnm: str, mid: int, exp_rel: int) -> tuple[bytes, int, int]:
        sb, raw = extract_st_model(biomes[bnm]["tail"], mid)
        rel = relocate_st_model(raw, sb, sb, exp_rel, lod_dist=0xFFFF, lod_mid=0)
        assert struct.unpack_from(">h", rel, 10)[0] == 0, f"{bnm} {mid:#x} not inline!"
        return (rel, sb, exp_rel)

    st_tanker = grab_inline("LB", 0x17, 97)
    st_cargo = grab_inline("NC", 0x3A, 33)
    st_lb_mob_sam = grab_inline("LB", 0x4C, 23)
    st_lb_tank = grab_inline("LB", 0x4D, 76)
    st_lb_pump = grab_inline("LB", 0x39, 60)
    st_pg_oilrig = grab_inline("PG", 0x25, 12)
    st_pg_mslboat = grab_inline("PG", 0x45, 84)

    world_sec_tbl = [(sec, cnt) for _, (sec, cnt) in ST_WORLD_SPECS.items()]
    cur_sec = len(f23) // 512
    assert len(f23) % 512 == 0, f"F23 len {len(f23)} not sector-aligned!"
    built_worlds: list[tuple[str, str, bytes]] = []
    for code, cru_nm, cld_nm, _, b_nm, _, _, _, l1, l2 in NEW_THEATERS:
        cru_raw = bk_depack(fcat[cru_nm])
        cld_raw = bk_depack(frnt[cld_nm])
        pal = bytearray(biomes[b_nm]["pal"])
        l0_mids = extract_l0_base_mids(cru_raw)
        geo_remap_ov: dict[int, int] | None = None
        empty_mids: set[int] = set()
        cru_flat_mids: list[int] = []
        clear_lod_mids: set[int] = set()
        extra_models: dict[int, tuple[bytes, int, int]] = {}
        extra_alias: dict[int, int] = {}
        land_copy: list[int] | None = None
        set_valid: int | None = None
        allowed_ocean: set[int] = set()

        if code == "VN":
            ocean_mid, land_mid = 0x14, 0x00
            keep_slots = {0x00, 0x14}
            extra_models = dict(vn_mountains)
            empty_mids = {0x0B, 0x20, 0x41}
            cru_flat_mids = [0x43, 0x45, 0x4C]
            extra_alias = {0x5D: 0x1C}  # Supply Dump -> DEPOT
            clear_lod_mids = {0x0A, 0x44, 0x5C}  # break 0x11->0x5c->0x5d, 0x0a->0x0b, 0x44->0x45
            geo_remap_ov = {0x5F: 0x24}  # empty SS Missile -> empty20 (keep dest_far at 0x5f!)
            set_valid = 0x5E
            fb_mid = 0x1F
            allowed_ocean = {0x12, 0x4B, 0x50, 0x52, 0x5A, 0x5E, 0x5F}
        elif code == "CU":
            ocean_mid, land_mid = 0x14, 0x00
            keep_slots = {0x00, 0x14}
            extra_models = dict(cu_mountains)
            extra_models[0x31] = st_tanker   # TANKER (replaces ST CE bridge)
            extra_models[0x46] = st_cargo    # MERCHANT SHIP (replaces ST CE bridge)
            empty_mids = {0x0B, 0x20, 0x41, 0x48}
            cru_flat_mids = [0x0F, 0x43]
            extra_alias = {
                0x4C: 0x35,  # Trawler -> PATROL BOAT
                0x4D: 0x1A,  # 1,089 L3 Cuban Towns -> TOWN (256x48 match)
                0x4F: 0x1D,  # Terrorist Camp -> HEADQUARTERS compound
                0x57: 0x27,  # Tower -> TOWER (replaces 288-high bridge)
                0x5D: 0x1C,  # Supply Dump -> DEPOT
                0x61: 0x3E,  # 804 L3 building complexes -> BUILDINGS
            }
            clear_lod_mids = {0x0A, 0x47, 0x58, 0x5C}
            set_valid = 0x62
            fb_mid = 0x1F
            allowed_ocean = {0x12, 0x31, 0x35, 0x46, 0x4B, 0x4C, 0x50, 0x52, 0x5A, 0x5E, 0x5F}
        elif code == "KO":
            ocean_mid, land_mid = 0x14, 0x02
            keep_slots = {0x14}
            land_copy = [0x02]
            extra_models = dict(ko_mountains)  # 0x03 (h=160) & 0x63 (h=80); 0x04 stays flat!
            extra_models[0x46] = st_cargo      # SHIP (replaces ST CE bridge)
            empty_mids = {0x0B, 0x20, 0x41, 0x48}
            cru_flat_mids = [0x04, 0x0F, 0x43]
            extra_alias = {
                0x42: 0x3F,  # 1024x24 low complex -> buildings (replaces windmill LOD)
                0x4C: 0x35,  # Armed fishing boat -> PATROL BOAT
                0x57: 0x1C,  # 2,036 L3 buildings -> DEPOT (replaces 288-high bridge)
                0x62: 0x4D,  # 420 L3 T-72 Tanks -> TANK
            }
            clear_lod_mids = {0x0A, 0x47, 0x58}
            set_valid = 0x64
            fb_mid = 0x1F
            # KO 0x03 (h=160) & 0x63 (h=80) are genuine Amiga coastal mountains on shoreline L0 tiles
            allowed_ocean = {0x03, 0x12, 0x35, 0x46, 0x4B, 0x4C, 0x50, 0x52, 0x5A, 0x5E, 0x5F, 0x63}
        elif code == "ME":
            ocean_mid, land_mid = 0x1F, 0x00
            keep_slots = {0x00, 0x1F}
            empty_mids = {0x14, 0x46, 0x47}
            cru_flat_mids = [0x25, 0x26, 0x27]
            extra_alias = {
                0x09: 0x2B,  # Terrorist Camp -> ARMY HQ
                0x42: 0x44,  # Nuclear Plant -> REFINERY
                0x55: 0x35,  # h=128 3D landmark -> TOWER
            }
            clear_lod_mids = {0x45}
            fb_mid = 0x2A  # DEPOT (NOT Oil Rig 0x25!)
            # ME 0x0a is a genuine Amiga coastal mountain (AM_h=96)
            allowed_ocean = {0x0A, 0x19, 0x49, 0x4C, 0x52, 0x53, 0x57}
        elif code == "KU":
            ocean_mid, land_mid = 0x1F, 0x00
            keep_slots = {0x00, 0x1F}
            empty_mids = {0x46, 0x47, 0x63}
            cru_flat_mids = [0x04, 0x06, 0x07, 0x08, 0x26, 0x5A, 0x61]
            extra_models = {
                0x14: st_lb_mob_sam,  # Mobile Scud -> Mobile SAM/TEL
                0x45: st_pg_oilrig,   # 280 L3 Burning Oil Rig -> PG Oil Rig
                0x5C: st_pg_mslboat,  # Missile Boat -> PG Missile Boat
                0x5D: st_lb_pump,     # Pumping Manifold -> LB Pump Station
                0x60: st_lb_tank,     # 1,014 L3 Rep. Guards -> LB Tank
            }
            extra_alias = {
                0x05: 0x2B,  # Palace -> ARMY HQ
                0x09: 0x2C,  # Chem Wpns Plant -> TANK FARM
                0x15: 0x2A,  # 846 L3 buildings -> DEPOT
                0x42: 0x2C,  # Nuclear Plant -> TANK FARM
                0x51: 0x44,  # Bio Wpns Plant -> REFINERY
                0x55: 0x35,  # Mosque -> TOWER
                0x59: 0x45,  # Offshore Oil Rig -> shares st_pg_oilrig (saves 290 B)
                0x5B: 0x44,  # Oil Refinery -> REFINERY
                0x5E: 0x14,  # Scud Launcher -> shares st_lb_mob_sam
                0x5F: 0x2B,  # Air Def Command -> ARMY HQ
                0x62: 0x28,  # 410 L3 buildings -> VILLAGE
            }
            clear_lod_mids = {0x1C, 0x50}  # break 0x1c->0x5b->0x5c and 0x50->0x51
            set_valid = 0x64
            fb_mid = 0x2A  # DEPOT (NOT Oil Rig 0x25!)
            # KU 0x0b is a genuine Amiga coastal mountain (AM_h=64); 0x5b is SITE[27] coastal oil refinery
            allowed_ocean = {0x0B, 0x19, 0x49, 0x4C, 0x52, 0x53, 0x57, 0x59, 0x5B, 0x5C}
        else:
            raise ValueError(f"Unknown theater code {code}")

        tail_bytes, valid_n_mod, end_addr = compact_and_patch_tail(
            biomes[b_nm],
            cru_raw=cru_raw,
            biome_nm=b_nm,
            ocean_mid=ocean_mid,
            land_mid=land_mid,
            l0_base_mids=l0_mids,
            carrier_ptrs=carrier_ptrs if b_nm == "CE" else None,
            extra_st_models=extra_models or None,
            extra_alias_mids=extra_alias or None,
            set_valid_n_mod=set_valid,
            keep_slots=keep_slots,
            land_copy_mids=land_copy,
            empty_mids=empty_mids,
            cru_flat_mids=cru_flat_mids,
            clear_lod_mids=clear_lod_mids,
        )
        tail_ov = (tail_bytes, valid_n_mod)
        wbin, info = build_st_world(
            cru_raw, cld_raw, biomes[b_nm],
            pal64=bytes(pal),
            tail_override=tail_ov,
            fallback_mid=fb_mid,
            geo_remap_override=geo_remap_ov,
            cap_promote_indices={2, 6} if code in ("CU", "KO") else None,
        )
        audit_built_world(
            code, cru_raw, cld_raw, wbin, b_nm,
            allowed_ocean_mids=allowed_ocean,
            geo_remap_override=geo_remap_ov,
        )
        (CAM_DIR / f"world_{code.lower()}.bin").write_bytes(wbin)
        built_worlds.append((code, b_nm, wbin))
        world_sec_tbl.append((cur_sec, info["sectors"]))
        print(
            f"  world_{code.lower()}.bin: sec=${cur_sec:03x} cnt=${info['sectors']:02x} "
            f"({info['len']:5d} B) end=${end_addr:06x} ns={info['ns']} np={info['np']} "
            f"geo={info['geo_inst']} remap={info['remapped']} n_mod={info['n_mod']} l0={len(l0_mids)}"
        )
        cur_sec += info["sectors"]
    assert cur_sec < 0x1000, f"F23 max sector {cur_sec:#x} >= $1000 (RUNME +0x4ea overflow)!"
    print(f"  Projected F23 total: {cur_sec * 512} B (max sector ${cur_sec:03x} << $1000)")

    # 4. Extract 82-entry mission table + exact 82 mission briefing strings + 9 theater descriptions
    m_tbl = bytearray(m_hunks[28][1][0x29E : 0x29E + 82 * 12])
    assert len(m_tbl) == 984
    # Remap Amiga-only positive w5 special-target model indices that exceed ST OV0 $0247b6 (0..12)
    valid_w5 = {1, 2, 3, 4, 5, 6, 7, 8, 9, 11}
    w5_remap = {
        0x20: 0x07,  # m[26] naval units recon (cat=12) -> missile patrol boat (matches ST m[25]/AM m[27..29])
        0x23: 0x01,  # m[30..31] SSM battery (cat=37) -> missile launcher battery (matches m[32..33])
    }
    for i in range(82):
        w5s = struct.unpack_from(">h", m_tbl, i * 12 + 10)[0]
        if w5s in w5_remap:
            struct.pack_into(">H", m_tbl, i * 12 + 10, w5_remap[w5s])
            w5s = w5_remap[w5s]
        assert w5s <= 0 or w5s in valid_w5, f"mission[{i}] OOB w5={w5s:#x}"
    m_tbl = bytes(m_tbl)
    h68 = m_hunks[68][1]
    str_ptrs = struct.unpack_from(">82I", h68, 0x441C)
    m_strs = bytearray()
    for sp in str_ptrs:
        end = h68.index(0, sp)
        txt = h68[sp:end].replace(b"\r", b" ").replace(b"\n", b" ").strip()
        while b"  " in txt:
            txt = txt.replace(b"  ", b" ")
        m_strs.extend(txt + b"\x00")
    print(f"  Missions: 82 x 12 B = {len(m_tbl)} B, 82 strings = {len(m_strs)} B")

    desc_keys = [
        b"Libya:", b"Persian Gulf:", b"North Cape:", b"Central Europe:",
        b"Vietnam:", b"Middle East:", b"Desert Storm:", b"Cuba:", b"Korea:",
    ]
    descs: list[bytes] = []
    for k in desc_keys:
        i = h68.find(k)
        assert i >= 0, f"Missing theater desc {k!r}"
        e = h68.index(0, i)
        txt = h68[i:e].replace(b"\n", b" ").replace(b"\r", b" ").strip()
        while b"  " in txt:
            txt = txt.replace(b"  ", b" ")
        descs.append(txt + b"\x00")

    # 5. Decode 5 new .pix briefing maps & build plane-separated PackBits-RLE maps + 128x68 thumbnails
    rle_maps: list[bytes] = []
    rle_thumbs: list[bytes] = []
    preview_imgs = []
    for code, _, _, pix_nm, *_ in NEW_THEATERS:
        _, px = decode_f117_pix(gcat[pix_nm])
        # Build thumbnail from raw Amiga rows 4..163 BEFORE +12 px ST briefing shift
        th_px = make_thumbnail_chunky(px)
        st_th = chunky_to_sep_planar(th_px, 128, 68, AM_TO_ST_THUMB)
        assert len(st_th) == 4352
        rt = packbits_encode(st_th)
        assert packbits_decode(rt, 4352) == st_th
        rle_thumbs.append(rt)

        # Shift Amiga 320x168 map +12 px to match ST OV0 $022372 (y = world_y/195 + 12)
        # Rows 0..11 repeat top edge; 12..179 hold px[0..167]; 180..199 repeat row 167
        st_px = bytearray(320 * 200)
        top_row = px[0:320]
        bot_row = px[167 * 320 : 168 * 320]
        for y in range(12):
            st_px[y * 320 : (y + 1) * 320] = top_row
        st_px[12 * 320 : 180 * 320] = px[0 : 168 * 320]
        for y in range(180, 200):
            st_px[y * 320 : (y + 1) * 320] = bot_row

        st_map = chunky_to_sep_planar(bytes(st_px), 320, 200, AM_TO_ST_MAP)
        assert len(st_map) == 32000
        rm = packbits_encode(st_map)
        assert packbits_decode(rm, 32000) == st_map
        map_blob = struct.pack(">16H", *ST_BRIEF_PAL) + rm
        rle_maps.append(map_blob)
        print(f"  {pix_nm:14s}: sep_map={len(map_blob):5d} B, sep_thumb={len(rt):4d} B")
        if preview:
            preview_imgs.append((code, bytes(st_px)))

    if preview and preview_imgs:
        from PIL import Image
        sheet = Image.new("RGB", (320 * 3, 200 * 2), (0, 0, 0))
        def st3_rgb(w): return (((w >> 8) & 7) * 36, ((w >> 4) & 7) * 36, (w & 7) * 36)
        rgb = [st3_rgb(w) for w in ST_BRIEF_PAL]
        for idx, (code, px) in enumerate(preview_imgs):
            im = Image.new("RGB", (320, 200))
            ip = im.load()
            for y in range(200):
                for x in range(320):
                    ip[x, y] = rgb[AM_TO_ST_MAP.get(px[y * 320 + x], 0)]
            sheet.paste(im, ((idx % 3) * 320, (idx // 3) * 200))
        sheet.save(DUMPS_DIR / "m5_maps_preview.png")
        print(f"  Saved preview -> {DUMPS_DIR / 'm5_maps_preview.png'}")

        # Also render compiled ST L0 coastline polygons (full 8x8 sec0 grid) for all 5 new worlds!
        from PIL import ImageDraw
        tile_px = 40  # 8*40 = 320 px per world map
        l0_sheet = Image.new("RGB", (320 * 3, 340 * 2), (16, 16, 16))
        dr = ImageDraw.Draw(l0_sheet)
        col_map_ce = {1: (40, 140, 48), 2: (80, 176, 64), 6: (24, 68, 164)}
        col_map_pg = {1: (184, 152, 88), 2: (140, 140, 56), 6: (24, 68, 164)}
        for idx, (code, b_nm, wbin) in enumerate(built_worlds):
            pw = parse_st_world(wbin, 0, len(wbin) // 512)
            ox = (idx % 3) * 320
            oy = (idx // 3) * 340 + 20
            dr.text((ox + 8, oy - 15), f"{code} ({b_nm}) compiled L0 8x8", fill=(255, 255, 255))
            cmap = col_map_ce if b_nm == "CE" else col_map_pg
            sec0 = pw["grid"][0:64]
            cnts = struct.unpack_from(">128h", pw["grid"], 1344)
            gptrs = struct.unpack_from(">128I", pw["grid"], 1600)
            ptrs_w, _, blob_w = parse_st_tail(pw["tail"])
            for r in range(8):
                for c in range(8):
                    t = sec0[r * 8 + c]
                    ci = 96 + t
                    goff = gptrs[ci] - 0x1006
                    for k in range(cnts[ci] + 1):
                        x, y, z, rm = struct.unpack_from(">hhhH", pw["geo"], goff + k * 8)
                        if (x, y, z) != (0, 0, 0):
                            continue
                        mid = rm & 0x7F
                        mbase = ptrs_w[mid]
                        if mbase >= 0x14000 + len(blob_w) or mbase < 0x14000:
                            continue
                        mnxt = min([x for x in ptrs_w if x > mbase and x <= 0x14000 + len(blob_w)] + [0x14000 + len(blob_w)])
                        m = blob_w[mbase - 0x14000 : mnxt - 0x14000]
                        if len(m) < 20 or struct.unpack_from(">H", m, 0)[0] != 7:
                            continue
                        tx0 = ox + c * tile_px
                        ty0 = oy + (7 - r) * tile_px  # north = higher row index? Verify visually!
                        if struct.unpack_from(">h", m, 10)[0] < 0:
                            cpl = struct.unpack_from(">4H", m, 0x1E)
                            cidx = sum((1 << b) for b in range(4) if cpl[b])
                            dr.rectangle([tx0, ty0, tx0 + tile_px, ty0 + tile_px], fill=cmap.get(cidx, (255, 0, 255)))
                        else:
                            nv = struct.unpack_from(">H", m, 14)[0]
                            verts = [struct.unpack_from(">hh", m, 16 + vi * 6) for vi in range(nv)]
                            nf = struct.unpack_from(">H", m, 16 + nv * 6 + 2)[0]
                            fptrs = struct.unpack_from(f">{nf}I", m, 16 + nv * 6 + 4)
                            for fp in fptrs:
                                fo = fp - mbase
                                fnv = struct.unpack_from(">H", m, fo)[0]
                                cpl = struct.unpack_from(">4H", m, fo + 2)
                                cidx = sum((1 << b) for b in range(4) if cpl[b])
                                vidx = [v // 6 for v in struct.unpack_from(f">{fnv}H", m, fo + 18)]
                                pts_scr = [
                                    (tx0 + (verts[vi][0] + 2048) * tile_px / 4096,
                                     ty0 + (2048 - verts[vi][1]) * tile_px / 4096)
                                    for vi in vidx
                                ]
                                dr.polygon(pts_scr, fill=cmap.get(cidx, (255, 0, 255)))
        l0_sheet.save(DUMPS_DIR / "m5_l0_coastlines_preview.png")
        print(f"  Saved L0 preview -> {DUMPS_DIR / 'm5_l0_coastlines_preview.png'}")

    # 6. Split assets into tiny resident cam_data.bin (~2.9 KB @ $0d9000) +
    #    streamed cam_stream.bin (sector-aligned, appended after world_ko.bin in FILES/F23!)
    buf = bytearray()
    def align2():
        if len(buf) & 1:
            buf.append(0)
    def put(b: bytes) -> int:
        align2()
        off = len(buf)
        buf.extend(b)
        return off

    # Theater menu bytecode string (exact F-19 format: 03 03 02 00 {01 X Y Name}... 00 -> compact Font 3)
    menu_str = bytearray(b"\x03\x03\x02\x00")
    hotspots = bytearray()
    for nm, x, y, (x0, y0, x1, y1) in MENU_ITEMS:
        menu_str.extend(bytes([1, x, y]) + nm.encode("ascii"))
        hotspots.extend(struct.pack(">4H", x0, y0, x1, y1))
    menu_str.append(0)
    hotspots.extend(b"\xff\xff")

    risk_tbl = struct.pack(">9H", 0, 2, 4, 5, 5, 4, 5, 3, 5)
    mult_tbl = struct.pack(">9H", 8, 10, 12, 13, 13, 12, 13, 11, 13)
    wsec_bin = b"".join(struct.pack(">HH", s, c) for s, c in world_sec_tbl)
    onc_bin = b"TD00JZ00WX00CC00" + b"".join(t[5] for t in NEW_THEATERS)
    st_onc_xy = {
        "LB": (0, 6), "PG": (4, 0), "NC": (0, 0), "CE": (0, 3),
    }
    onc_xy = struct.pack(">8H", 0, 6, 4, 0, 0, 0, 0, 3)
    onc_xy += b"".join(struct.pack(">HH", *st_onc_xy[t[4]]) for t in NEW_THEATERS)
    (CAM_DIR / "MIRAGE.SBN").write_bytes(fcat["MIRAGE.SBN"])
    (CAM_DIR / "MIG21.SBN").write_bytes(fcat["MIG21.SBN"])

    # Build cam_stream.bin: Block A (thumbs) | Block B (mission strings) | Block C (5 maps)
    stream = bytearray()
    def pad_sec(b: bytearray) -> int:
        rem = len(b) % 512
        if rem:
            b.extend(b"\x00" * (512 - rem))
        return len(b) // 512

    # Block A: 5 x 4 B relative offsets + 5 PackBits 128x68 thumbnails
    thumb_sec = cur_sec
    th_blk = bytearray(20)
    th_rel_offs = []
    for t in rle_thumbs:
        if len(th_blk) & 1:
            th_blk.append(0)
        th_rel_offs.append(len(th_blk))
        th_blk.extend(t)
    for i, ro in enumerate(th_rel_offs):
        struct.pack_into(">I", th_blk, i * 4, ro)
    thumb_cnt = pad_sec(th_blk)
    stream.extend(th_blk)
    cur_sec += thumb_cnt

    # Block B: 82 NUL-terminated mission briefing strings
    mstr_sec = cur_sec
    ms_blk = bytearray(m_strs)
    mstr_cnt = pad_sec(ms_blk)
    stream.extend(ms_blk)
    cur_sec += mstr_cnt

    # Block C: 5 briefing maps, each individually padded to 512 B sectors
    map_secs: list[tuple[int, int]] = []
    for m in rle_maps:
        m_blk = bytearray(m)
        mc = pad_sec(m_blk)
        map_secs.append((cur_sec, mc))
        stream.extend(m_blk)
        cur_sec += mc

    assert cur_sec < 0x1000, f"F23 + cam_stream max sector {cur_sec:#x} >= $1000!"
    print(
        f"  cam_stream.bin: {len(stream)} B (thumbs sec=${thumb_sec:03x}/{thumb_cnt}, "
        f"mstrs sec=${mstr_sec:03x}/{mstr_cnt}, maps={[(hex(s),c) for s,c in map_secs]})"
    )
    print(f"  Projected F23 total w/ stream: {cur_sec * 512} B (max sector ${cur_sec:03x} << $1000)")

    meta: dict[str, object] = {}
    meta["mission_tbl"] = put(m_tbl)
    meta["menu_str"] = put(bytes(menu_str))
    meta["hotspots"] = put(bytes(hotspots))
    desc_offs = [put(d) for d in descs]
    meta["desc_offs"] = put(struct.pack(">9I", *desc_offs))  # converted to runtime ptrs by f19patch.py!
    meta["risk_tbl"] = put(risk_tbl)
    meta["mult_tbl"] = put(mult_tbl)
    meta["world_sec_tbl"] = put(wsec_bin)
    meta["onc_tbl"] = put(onc_bin)
    meta["onc_xy_tbl"] = put(onc_xy)
    meta["map_sec_tbl"] = put(b"".join(struct.pack(">HH", s, c) for s, c in map_secs))
    meta["cam_data_len"] = len(buf)
    meta["desc_item_offs"] = desc_offs
    meta["thumb_sec"] = thumb_sec
    meta["thumb_cnt"] = thumb_cnt
    meta["mstr_sec"] = mstr_sec
    meta["mstr_cnt"] = mstr_cnt
    meta["map_secs"] = map_secs

    (CAM_DIR / "cam_data.bin").write_bytes(buf)
    (CAM_DIR / "cam_stream.bin").write_bytes(stream)
    (CAM_DIR / "cam_meta.json").write_text(json.dumps(meta, indent=2))
    print(f"Built resident cam_data.bin = {len(buf)} B (room left in 8 KB F19CAM: {8192 - len(buf)} B)")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--verify", action="store_true")
    ap.add_argument("--preview", action="store_true")
    args = ap.parse_args()
    build_all(verify=args.verify, preview=args.preview)


if __name__ == "__main__":
    main()
