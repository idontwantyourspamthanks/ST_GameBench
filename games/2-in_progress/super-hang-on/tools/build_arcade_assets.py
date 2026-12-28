#!/usr/bin/env python3
"""Deterministic arcade asset compiler for Super Hang-On 2 MB+ Arcade Edition (v2.0).

Reads ONLY:
  - alt/mame/shangon.zip
  - build/game/FILES/HANGON.GAM (or originals/Super Hang-On (1988)(Sega).st)

Outputs (all git-ignored):
  build/arcade_assets/
    horizons_ext.bin / .json   8 new ST-format 2-layer horizons (BG 9..16)
    bikes_ext.bin    / .json   Arcade player bike (7 poses), 8-frame crash, 4 rival liveries (x25 scales)
    sprites_ext.bin  / .json   20 new 25-scale ST-format roadside sprites (slots 7,15,20,21,26 + 32..46)
    logo_arcade.bin            Chrome SUPER HANG-ON Boot Menu logo (288x56 ST-Low 4-plane)
    skies_ext.bin              14 new arcade Timer-B sky gradients (SKY 10..23)
    SHOPCM.DAT / SHOPCM.DIR    12,517 Hz signed 8-bit STE DMA PCM bank (SFX + engine loop + drums)
    ARCADE.SHC                 True 48-stage arcade course pack (flags=$03)
    manifest.json              Exact byte sizes & 2 MB RAM budget verification

  work/ref/arcade/preview_2mb/
    horizons_new8.png          Visual sheet of all 8 converted ST-format horizons (2x scale)
    bikes_converted.png        Player (7), Crash (8), and 4 Rival liveries (s0 + s8) (2x scale)
    sprites_new20.png          All 20 converted ST-format roadside sprites (s4 + s12)
    logo_arcade.png            Converted chrome SUPER HANG-ON Boot Menu logo (2x scale)
    skies_new14.png            All 14 new arcade Timer-B sky gradients
"""
from __future__ import annotations

import json
import math
import struct
import sys
import zipfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import shocourse  # noqa: E402

ZIP_PATH = ROOT / "alt" / "mame" / "shangon.zip"
ORIG_ST = ROOT / "originals" / "Super Hang-On (1988)(Sega).st"
GAM_PATH = ROOT / "build" / "game" / "FILES" / "HANGON.GAM"
OUT_BIN = ROOT / "build" / "arcade_assets"
OUT_PREV = ROOT / "work" / "ref" / "arcade" / "preview_2mb"

GAM_BASE = 0x900
GAME_OFF = 0x1C400
GAME_LEN = 285184

# ST fixed sprite palette (colors 0 + 4..15 from editor.s fixed_ui_pal)
ST_SPR_PAL_9BIT = {
    0: 0x000,
    4: 0x600,
    5: 0x050,
    6: 0x550,
    7: 0x777,
    8: 0x530,
    9: 0x334,
    10: 0x005,
    11: 0x556,
    12: 0x346,
    13: 0x420,
    14: 0x030,
    15: 0x563,
}

# Colors allowed in ST horizons (o0 uses 2=sky transparent; o1 uses 0=black/dark)
ST_HOR_PAL_9BIT = {
    0: 0x000,
    5: 0x050,
    6: 0x550,
    7: 0x777,
    8: 0x530,
    9: 0x334,
    10: 0x005,
    11: 0x556,
    12: 0x346,
    14: 0x030,
    15: 0x563,
}

# Normalized ST roadside 25-scale height curve (from PALM1 in SHOGRAFX.DAT)
ROADSIDE_SCALE_RATIO = [
    0.0, 0.0,
    1.000, 0.806, 0.710, 0.613, 0.548, 0.484, 0.435, 0.387,
    0.355, 0.306, 0.290, 0.258, 0.226, 0.210, 0.194, 0.177,
    0.145, 0.129, 0.129, 0.113, 0.097, 0.081, 0.081,
]

# Full-size proportional arcade rival bike 25-scale height curves
# Matches arcade player bike (54px upright, 48px med-lean) at s0!
RIVAL_H_STR = [54, 47, 40, 34, 29, 25, 22, 19, 17, 15, 13, 12, 11, 10, 9, 8, 7, 6, 6, 5, 5, 4, 4, 3, 3]
RIVAL_H_LEAN = [48, 42, 36, 31, 26, 23, 20, 17, 15, 13, 12, 11, 10, 9, 8, 7, 6, 6, 5, 5, 4, 4, 3, 3, 2]

# 20 selected arcade roadside objects: (slot, name, main_rom_desc_addr, pal_id, target_h_at_s2, max_cols)
# Vacant ST slots: 7, 15, 20, 21, 26 | Extended slots: 32..46
NEW_SPRITES_SPEC = [
    (7,  "SUSHI", 0x12E92, 0x24, 84, 7),  # #17 Sushi Bar sign
    (15, "RUINS", 0x132E8, 0x64, 58, 8),  # #39 Ancient stone ruins
    (20, "STEAK", 0x1337E, 0x40, 56, 8),  # #42 Cow / STEAK sign
    (21, "NOVA",  0x13608, 0x60, 62, 8),  # #55 Pop-art NOVA billboard
    (26, "HLAMP", 0x13090, 0x72, 82, 5),  # #27 Highway streetlight
    (32, "BOOT",  0x1334C, 0x3F, 68, 7),  # #41 BOOT sign
    (33, "BIRDL", 0x131EE, 0x5B, 58, 8),  # #34 BIRDLAND toucan sign
    (34, "CRUSH", 0x133E2, 0x50, 74, 7),  # #44 CRUSH! tire barrier sign
    (35, "BRDG2", 0x135A4, 0x51, 44, 8),  # #53 Bridgestone arcade banner
    (36, "RKCHN", 0x135D6, 0x54, 64, 8),  # #54 RK Takasago Chain
    (37, "NGK2",  0x13766, 0x55, 52, 8),  # #60 NGK Spark Plugs arcade
    (38, "KEIH2", 0x13798, 0x25, 48, 8),  # #61 Keihin arcade
    (39, "ACACA", 0x13126, 0x62, 62, 8),  # #30 African acacia tree
    (40, "PINE",  0x13158, 0x70, 86, 6),  # #31 Lush pine tree
    (41, "CYPRS", 0x13446, 0x7D, 86, 4),  # #46 Tall cypress tree
    (42, "BONSA", 0x13478, 0x7E, 80, 6),  # #47 Layered bonsai/Japanese pine
    (43, "OAK",   0x1350E, 0x81, 60, 8),  # #50 Full green oak tree
    (44, "BCACT", 0x13572, 0x83, 48, 7),  # #52 Barrel cactus cluster
    (45, "VLAMP", 0x12F64, 0x4C, 84, 3),  # #21 Victorian street lamp
    (46, "LOGS",  0x1302C, 0x4E, 40, 8),  # #25 Stacked timber logs
]

# 14 new arcade Timer-B sky gradients: (sky_id, name, biome_idx)
NEW_SKIES_SPEC = [
    (10, "NITE",  8),
    (11, "OSUN", 12),
    (12, "VDUS", 11),
    (13, "PSUN", 18),
    (14, "DAWN", 20),
    (15, "MFOG",  3),
    (16, "MINT",  7),
    (17, "AZUR",  2),
    (18, "COAS",  0),
    (19, "LVND",  1),   # Lavender/white alpine (distinct from VDUS)
    (20, "CRIM", -1),   # Synthetic Crimson Dusk ($401 -> $621 -> $753)
    (21, "COBL", 17),
    (22, "CREM", 15),
    (23, "LIME", 21),
]


def load_font(size: int = 10):
    try:
        return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", size)
    except OSError:
        return ImageFont.load_default()


def interleave_be(hi: bytes, lo: bytes) -> bytes:
    out = bytearray(len(hi) + len(lo))
    out[0::2] = hi
    out[1::2] = lo
    return bytes(out)


def st9_to_rgb8(w: int) -> tuple[int, int, int]:
    return (((w >> 8) & 7) * 255 // 7, ((w >> 4) & 7) * 255 // 7, (w & 7) * 255 // 7)


def sega15_to_rgb8(w: int) -> tuple[int, int, int]:
    r = (((w & 0x0F) << 1) | ((w >> 12) & 1)) * 255 // 31
    g = ((((w >> 4) & 0x0F) << 1) | ((w >> 13) & 1)) * 255 // 31
    b = ((((w >> 8) & 0x0F) << 1) | ((w >> 14) & 1)) * 255 // 31
    return (r, g, b)


def sega15_to_st9(w: int) -> int:
    r = (((w & 0x0F) << 1) | ((w >> 12) & 1)) >> 2
    g = ((((w >> 4) & 0x0F) << 1) | ((w >> 13) & 1)) >> 2
    b = ((((w >> 8) & 0x0F) << 1) | ((w >> 14) & 1)) >> 2
    return (r << 8) | (g << 4) | b


def to_ste_nib(c4: int) -> int:
    c4 = max(0, min(15, c4))
    return ((c4 & 1) << 3) | (c4 >> 1)


def from_ste_nib(nib: int) -> int:
    return ((nib & 7) << 1) | ((nib >> 3) & 1)


def sega15_to_ste12(w: int) -> int:
    r4 = (((w & 0x0F) << 1) | ((w >> 12) & 1)) >> 1
    g4 = ((((w >> 4) & 0x0F) << 1) | ((w >> 13) & 1)) >> 1
    b4 = ((((w >> 8) & 0x0F) << 1) | ((w >> 14) & 1)) >> 1
    return (to_ste_nib(r4) << 8) | (to_ste_nib(g4) << 4) | to_ste_nib(b4)


def ste12_to_rgb8(w: int) -> tuple[int, int, int]:
    r4 = from_ste_nib((w >> 8) & 0xF)
    g4 = from_ste_nib((w >> 4) & 0xF)
    b4 = from_ste_nib(w & 0xF)
    return (r4 * 255 // 15, g4 * 255 // 15, b4 * 255 // 15)


ST_SPR_RGB = {k: st9_to_rgb8(v) for k, v in ST_SPR_PAL_9BIT.items()}
ST_HOR_RGB = {k: st9_to_rgb8(v) for k, v in ST_HOR_PAL_9BIT.items()}


def nearest_idx(rgb: tuple[int, int, int], pal_dict: dict[int, tuple[int, int, int]]) -> int:
    r0, g0, b0 = rgb
    best_i = 0
    best_d = 1 << 30
    for idx, (r1, g1, b1) in pal_dict.items():
        dr, dg, db = r0 - r1, g0 - g1, b0 - b1
        d = 2 * dr * dr + 4 * dg * dg + 3 * db * db
        if d < best_d:
            best_d = d
            best_i = idx
    return best_i


def decode_arcade_sprite(main_rom: bytes, spr_hi: bytes, spr_lo: bytes, addr: int) -> tuple[int, int, list[list[int]]]:
    h, w, _, rom = struct.unpack_from(">HHHI", main_rom, addr)
    off = rom & 0x7FFFF
    grid: list[list[int]] = []
    for r in range(h):
        row = []
        base = off + r * w
        for c in range(w):
            bh = spr_hi[base + c]
            bl = spr_lo[base + c]
            row.extend((bh >> 4, bh & 0xF, bl >> 4, bl & 0xF))
        grid.append(row)
    return w * 4, h, grid


def sprite_to_rgba(grid: list[list[int]], pal_rgb: list[tuple[int, int, int]], quant_dict=None) -> Image.Image:
    h = len(grid)
    w = len(grid[0]) if h else 1
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = img.load()
    for y, row in enumerate(grid):
        for x, ci in enumerate(row):
            if ci in (0, 15):
                continue
            rgb = pal_rgb[ci] if ci < len(pal_rgb) else (255, 0, 255)
            if quant_dict is not None:
                qi = nearest_idx(rgb, quant_dict)
                rgb = quant_dict[qi]
            px[x, y] = (rgb[0], rgb[1], rgb[2], 255)
    return img


def trim_and_scale_rgba(img: Image.Image, target_h: int, target_w: int | None = None, max_w: int | None = None) -> Image.Image:
    bbox = img.getbbox()
    if bbox:
        img = img.crop(bbox)
    sw, sh = img.size
    if target_w is None:
        nw = max(1, int(round(sw * (target_h / max(1, sh)))))
    else:
        nw = target_w
    if max_w is not None and nw > max_w:
        nw = max_w
    nh = max(1, target_h)
    return img.resize((nw, nh), Image.NEAREST)


def rgba_to_idx_grid(img: Image.Image, pal_dict=ST_SPR_RGB, alpha_thr: int = 128) -> list[list[int]]:
    w, h = img.size
    px = img.load()
    grid = []
    cache: dict[tuple[int, int, int], int] = {}
    for y in range(h):
        row = []
        for x in range(w):
            r, g, b, a = px[x, y]
            if a < alpha_thr:
                row.append(-1)
            else:
                key = (r, g, b)
                if key not in cache:
                    cache[key] = nearest_idx(key, pal_dict)
                row.append(cache[key])
        grid.append(row)
    return grid


def pad_grid_to_cols(grid: list[list[int]], min_cols: int = 1, max_cols: int | None = None, hflip: bool = False) -> list[list[int]]:
    if hflip:
        grid = [list(reversed(r)) for r in grid]
    h = len(grid)
    w = len(grid[0]) if h else 0
    if max_cols is not None and w > max_cols * 8:
        # Center-crop horizontally if slightly over cap
        excess = w - max_cols * 8
        lcut = excess // 2
        grid = [r[lcut : lcut + max_cols * 8] for r in grid]
        w = max_cols * 8
    cols = max(min_cols, (w + 7) // 8)
    pw = cols * 8
    pad_l = (pw - w) // 2
    pad_r = pw - w - pad_l
    return [[-1] * pad_l + r + [-1] * pad_r for r in grid]


def encode_st_colmajor(grid: list[list[int]], with_flip_hdr: int | None = None) -> bytes:
    """Encode index grid (-1=transparent, 0..15=color) to ST column-major format."""
    h = len(grid)
    w = len(grid[0])
    assert w % 8 == 0
    w_cols = w // 8
    out = bytearray()
    if with_flip_hdr is not None:
        out.extend(struct.pack(">H", with_flip_hdr))
    out.extend(struct.pack(">HH", w_cols, h))
    for c in range(w_cols):
        cx = c * 8
        for r in range(h):
            m = p0 = p1 = p2 = p3 = 0
            row = grid[r]
            for bit in range(8):
                ci = row[cx + bit]
                shift = 7 - bit
                if ci < 0:
                    m |= 1 << shift
                else:
                    if ci & 1: p0 |= 1 << shift
                    if ci & 2: p1 |= 1 << shift
                    if ci & 4: p2 |= 1 << shift
                    if ci & 8: p3 |= 1 << shift
            out.extend((m, p0, p1, p2, p3))
    return bytes(out)


def render_idx_grid(grid: list[list[int]], pal_rgb=ST_SPR_RGB, bg=(34, 38, 52, 255)) -> Image.Image:
    h = len(grid)
    w = len(grid[0])
    im = Image.new("RGBA", (w, h), bg)
    px = im.load()
    for y, row in enumerate(grid):
        for x, ci in enumerate(row):
            if ci >= 0:
                r, g, b = pal_rgb.get(ci, (255, 0, 255))
                px[x, y] = (r, g, b, 255)
    return im


def load_gam() -> bytes:
    if GAM_PATH.exists():
        return GAM_PATH.read_bytes()
    st = ORIG_ST.read_bytes()
    side0 = b"".join(st[t * 10240 : t * 10240 + 5120] for t in range(80))
    return side0[GAME_OFF : GAME_OFF + GAME_LEN]


def build_tile_palettes(main_rom: bytes) -> list[list[list[tuple[int, int, int]] | None]]:
    default_6 = [[sega15_to_rgb8(w) for w in struct.unpack_from(">8H", main_rom, 0x00D768 + i * 16)] for i in range(6)]
    src_pals = [[sega15_to_rgb8(w) for w in struct.unpack_from(">8H", main_rom, 0x0021F2 + i * 16)] for i in range(54)]
    ptrs = [struct.unpack_from(">I", main_rom, 0x01E06 + i * 4)[0] for i in range(24)]
    snaps = []
    for p in ptrs:
        cram: list[list[tuple[int, int, int]] | None] = [None] * 128
        for i in range(6):
            cram[i] = default_6[i]
        cnt = struct.unpack_from(">H", main_rom, p)[0] + 1
        for k in range(cnt):
            d_i = main_rom[p + 2 + k * 2]
            s_i = main_rom[p + 2 + k * 2 + 1]
            if d_i < 128 and s_i < len(src_pals):
                cram[d_i] = src_pals[s_i]
        snaps.append(cram)
    return snaps


def decode_arcade_horizon_rgba(main_rom: bytes, tiles: list, tile_snaps: list, stage_idx: int, crop_rows_wrap: tuple[int, int] | None = None, wrap_shift: int = 12) -> Image.Image:
    """Decode one stage's 4-page arcade horizon into a seamless RGBA image (transparent sky)."""
    ptrs192 = [struct.unpack_from(">I", main_rom, 0x09ED8 + i * 4)[0] for i in range(192)]
    tmap: dict[tuple[int, int], int] = {}
    for pg in range(4):
        pp = ptrs192[stage_idx * 4 + pg]
        ns = min(64, struct.unpack_from(">H", main_rom, pp)[0] + 1)
        q = pp + 2
        for _ in range(ns):
            cx, ry, dp = struct.unpack_from(">HHI", main_rom, q)
            q += 8
            if dp + 4 >= len(main_rom):
                continue
            wt = struct.unpack_from(">H", main_rom, dp)[0] + 1
            ht = struct.unpack_from(">H", main_rom, dp + 2)[0] + 1
            if wt > 64 or ht > 32:
                continue
            for rr in range(ht):
                for cc in range(wt):
                    if dp + 4 + (rr * wt + cc) * 2 + 2 <= len(main_rom):
                        tnum = struct.unpack_from(">H", main_rom, dp + 4 + (rr * wt + cc) * 2)[0] & 0x0FFF
                        if tnum:
                            wy = ((ry + rr) + wrap_shift) & 31
                            tmap[(cx + cc, wy)] = tnum

    slots = {(t >> 5) & 0x7F for t in tmap.values()}
    best_i = max(range(24), key=lambda i: sum(1 for sl in slots if tile_snaps[i][sl] is not None))
    snap = tile_snaps[best_i]
    fallback = [(0, 0, 0), (50, 70, 90), (80, 110, 130), (110, 140, 150), (140, 165, 160), (175, 190, 175), (210, 215, 200), (245, 245, 235)]

    xs = [x for x, _ in tmap]
    ys = [y for _, y in tmap]
    x0 = min(xs)
    x1 = max(xs)
    y0, y1 = crop_rows_wrap if crop_rows_wrap else (min(ys), max(ys))
    pw = max(1, (x1 - x0 + 1) * 8)
    ph = max(1, (y1 - y0 + 1) * 8)
    img = Image.new("RGBA", (pw, ph), (0, 0, 0, 0))
    px = img.load()
    for (tx, ty), tnum in tmap.items():
        if ty < y0 or ty > y1:
            continue
        dx = (tx - x0) * 8
        dy = (ty - y0) * 8
        pal = snap[(tnum >> 5) & 0x7F] or fallback
        tgrid = tiles[tnum]
        for r in range(8):
            for c in range(8):
                ci = tgrid[r][c]
                if ci != 0:
                    rgb = pal[ci]
                    px[dx + c, dy + r] = (rgb[0], rgb[1], rgb[2], 255)
    return img


def encode_st_horizon(idx_grid: list[list[int]]) -> bytes:
    """Encode 352x32 ST-format 2-layer horizon (Color 2 = sky in o0, h0=24, h1=12, h2=4 -> total 32)."""
    W = 352
    H = 32
    assert len(idx_grid) == H and len(idx_grid[0]) == W
    h0, h1, h2 = 24, 12, 4
    top_rows = h0 - h2  # 20

    def pack_row_4p(row: list[int], transparent_color: int) -> bytes:
        buf = bytearray(176)
        for g in range(22):
            w0 = w1 = w2 = w3 = 0
            gx = g * 16
            for b in range(16):
                ci = row[gx + b]
                if ci < 0:
                    ci = transparent_color
                sh = 15 - b
                if ci & 1: w0 |= 1 << sh
                if ci & 2: w1 |= 1 << sh
                if ci & 4: w2 |= 1 << sh
                if ci & 8: w3 |= 1 << sh
            struct.pack_into(">4H", buf, g * 8, w0, w1, w2, w3)
        return bytes(buf)

    o0_data = bytearray()
    for r in range(h0):
        # Pure o0 rows: transparent -> Color 2 (sky!)
        o0_data.extend(pack_row_4p(idx_grid[r], 2))

    o1_data = bytearray()
    for rr in range(h1):
        r = top_rows + rr
        # o1 opaque bottom rows: transparent -> Color 0 (or 9 dark ground)
        o1_data.extend(pack_row_4p(idx_grid[r], 0))

    # o2 mask: h2 rows x 44 bytes (1 = keep o0 / sky, 0 = draw o1), repeated twice for exact ST size parity
    o2_half = bytearray()
    for rr in range(h2):
        r = top_rows + rr
        for g in range(22):
            msk = 0
            gx = g * 16
            for b in range(16):
                # In overlap zone, show o1 wherever it has non-transparent pixels
                if idx_grid[r][gx + b] < 0:
                    msk |= 1 << (15 - b)
            o2_half.extend(struct.pack(">H", msk))
    o2_data = bytes(o2_half) + bytes(o2_half)

    o0_off = 16
    o1_off = o0_off + len(o0_data)
    o2_off = o1_off + len(o1_data)
    hdr = struct.pack(">IIIBBBB", o0_off, o1_off, o2_off, h0, h1, h2, 44)
    return hdr + bytes(o0_data) + bytes(o1_data) + o2_data


def make_night_city(src_grid: list[list[int]]) -> list[list[int]]:
    """Transform a city silhouette into a true Night skyline with dark navy/slate + glowing lit windows."""
    h, w = len(src_grid), len(src_grid[0])
    out = [[-1] * w for _ in range(h)]
    # Deterministic window twinkle hash
    for y in range(h):
        for x in range(w):
            ci = src_grid[y][x]
            if ci < 0:
                continue
            # Lower 3 rows form dark horizon base
            if y >= h - 3:
                out[y][x] = 10 if (x + y) % 5 else 9
                continue
            # Convert bright buildings to dark silhouettes with scattered yellow/white/cyan lights
            is_bright = ci in (7, 11, 15, 6)
            hh = ((x * 73856093) ^ (y * 19349663)) & 0xFF
            if is_bright and (x % 3 == 1) and (y % 3 == 1) and hh < 90:
                out[y][x] = 6 if hh < 45 else (7 if hh < 75 else 12)
            elif ci in (9, 10, 12):
                out[y][x] = 0 if hh < 120 else 10
            else:
                out[y][x] = 9 if hh < 95 else 0
    return out


def make_fuji_horizon(raw_eu9: Image.Image) -> Image.Image:
    """Clean iconic Mt. Fuji snow-capped volcano silhouette across 352x32 centered."""
    im = Image.new("RGBA", (352, 32), (0, 0, 0, 0))
    px = im.load()
    # First stamp cropped EU9 low range along bottom 20px for authentic shoreline/foothills
    w0, h0 = raw_eu9.size
    crop_eu = raw_eu9.crop((0, max(0, h0 - 32), min(w0, 352), h0)).resize((352, 26), Image.NEAREST)
    # Paint majestic Mt. Fuji cone behind shoreline (x center 184)
    for y in range(2, 30):
        t = (y - 2) / 27.0  # 0 at summit, 1 at base
        half_w = int(12 + 78 * (t ** 1.45))
        for x in range(184 - half_w, 184 + half_w + 1):
            xx = x % 352
            if y == 2 and abs(x - 184) > 10:
                continue
            # Jagged snow cap down to y=13
            snow_edge = 11 + int(3 * math.sin(x * 0.45) + 1.5 * math.cos(x * 0.9))
            if y <= snow_edge:
                shade = (245, 245, 250, 255) if (x < 184 + int(half_w * 0.25)) else (175, 185, 215, 255)
            else:
                shade = (75, 95, 145, 255) if (x < 184 - int(half_w * 0.1)) else (50, 65, 105, 255)
            px[xx, y] = shade
    # Composite subtle EU9 foreground hills/trees on bottom rows
    im.alpha_composite(crop_eu, (0, 6))
    return im


def build_new_horizons(main_rom: bytes, zf: zipfile.ZipFile, font) -> tuple[bytes, list[dict]]:
    p0 = zf.read("epr-10650.56")
    p1 = zf.read("epr-10651.55")
    p2 = zf.read("epr-10652.54")
    tiles = []
    for t in range(4096):
        b = t * 8
        tiles.append([
            [((p0[b + y] >> bit) & 1) | (((p1[b + y] >> bit) & 1) << 1) | (((p2[b + y] >> bit) & 1) << 2) for bit in range(7, -1, -1)]
            for y in range(8)
        ])
    tile_snaps = build_tile_palettes(main_rom)

    def strip_to_352x32(raw: Image.Image, mode: str = "bottom", x_start: int = 0) -> Image.Image:
        # Remove completely empty top/bottom rows
        bb = raw.getbbox()
        if bb:
            raw = raw.crop((0, bb[1], raw.width, bb[3]))
        rw, rh = raw.size
        # Tile horizontally if narrower than 704px, or pick a rich 704px/1056px slice scaled to 352px wide
        if rw > 704:
            slice_w = 704
            sx = min(x_start, rw - slice_w)
            raw = raw.crop((sx, 0, sx + slice_w, rh))
        if mode == "bottom" and raw.height > 40:
            raw = raw.crop((0, raw.height - 40, raw.width, raw.height))
        elif mode == "top_and_bot" and raw.height > 56:
            # Blend top mountain/cloud band cleanly over base
            raw = raw.crop((0, 0, raw.width, min(raw.height, 64)))
        # Ensure base touches bottom of 32px canvas
        out = Image.new("RGBA", (352, 32), (0, 0, 0, 0))
        scaled = raw.resize((352, min(32, max(12, raw.height))), Image.NEAREST)
        out.paste(scaled, (0, 32 - scaled.height))
        return out

    # Source arcade stage indices verified in Step 1:
    # EU9=38, EU2=31, AM2=17, AM7=22, AM10=25, AM4=19, AS10=15, AM8=23
    raw_eu9  = decode_arcade_horizon_rgba(main_rom, tiles, tile_snaps, 38, (0, 3), wrap_shift=0)
    raw_eu2  = decode_arcade_horizon_rgba(main_rom, tiles, tile_snaps, 31, (1, 15), wrap_shift=12)
    raw_am2  = decode_arcade_horizon_rgba(main_rom, tiles, tile_snaps, 17, (1, 15), wrap_shift=12)
    raw_am7  = decode_arcade_horizon_rgba(main_rom, tiles, tile_snaps, 22, (0, 3), wrap_shift=0)
    raw_am10 = decode_arcade_horizon_rgba(main_rom, tiles, tile_snaps, 25, (0, 15), wrap_shift=12)
    raw_am4  = decode_arcade_horizon_rgba(main_rom, tiles, tile_snaps, 19, (0, 15), wrap_shift=12)
    raw_as10 = decode_arcade_horizon_rgba(main_rom, tiles, tile_snaps, 15, (0, 15), wrap_shift=12)

    # For Manhattan / Tokyo skylines: extract the dense skyline band specifically (before wrap empty gap)
    def extract_skyline_band(st_idx: int, src_rows: tuple[int, int]) -> Image.Image:
        im = decode_arcade_horizon_rgba(main_rom, tiles, tile_snaps, st_idx, src_rows, wrap_shift=0)
        bb = im.getbbox()
        return im.crop((0, bb[1], im.width, bb[3])) if bb else im

    def composite_layer(bg_im: Image.Image, fg_im: Image.Image, bg_y: int = 2, fg_y: int = 22) -> Image.Image:
        out = Image.new("RGBA", (352, 32), (0, 0, 0, 0))
        bgs = bg_im.resize((352, max(8, min(30, bg_im.height))), Image.NEAREST)
        fgs = fg_im.resize((352, max(4, min(14, fg_im.height))), Image.NEAREST)
        out.alpha_composite(bgs, (0, max(0, min(32 - bgs.height, bg_y))))
        out.alpha_composite(fgs, (0, max(0, min(32 - fgs.height, fg_y))))
        return out

    sky_eu2 = extract_skyline_band(31, (24, 31))
    fg_eu2  = extract_skyline_band(31, (1, 3))
    sky_am2 = extract_skyline_band(17, (23, 31))
    fg_am2  = extract_skyline_band(17, (1, 3))
    sky_am10 = extract_skyline_band(25, (20, 31))
    fg_am10  = extract_skyline_band(25, (2, 3))
    sky_af2 = extract_skyline_band(1, (25, 31))
    fg_af2  = extract_skyline_band(1, (2, 3))
    sky_as10 = extract_skyline_band(15, (23, 31))
    fg_as10  = extract_skyline_band(15, (2, 3))

    def crop_w(im: Image.Image, w: int = 704, sx: int = 0) -> Image.Image:
        if im.width <= w:
            return im
        sx = min(sx, im.width - w)
        return im.crop((sx, 0, sx + w, im.height))

    def build_pyramids(raw: Image.Image) -> Image.Image:
        im = Image.new("RGBA", (352, 32), (0, 0, 0, 0))
        px = im.load()
        # Iconic Giza pyramids silhouette + sandy dunes from AM7
        for cx, base_w, top_y in ((76, 48, 8), (156, 68, 4), (244, 42, 12), (308, 30, 15)):
            for y in range(top_y, 30):
                hw = int(base_w * (y - top_y) / max(1, 30 - top_y))
                for x in range(cx - hw, cx + hw + 1):
                    lit = (x < cx + (y - top_y) // 4)
                    px[x % 352, y] = (220, 185, 95, 255) if lit else (140, 105, 50, 255)
        fg = raw.resize((352, 22), Image.NEAREST)
        im.alpha_composite(fg, (0, 10))
        return im

    def make_alps_horizon() -> Image.Image:
        # True dramatic jagged snow-capped Alpine peaks (inspired by AS2/AM10) + AS2 rocky foothills
        im = Image.new("RGBA", (352, 32), (0, 0, 0, 0))
        px = im.load()
        # Layered jagged mountain peaks spanning seamlessly across 352 px
        peaks = [
            (28, 38, 6), (82, 46, 2), (138, 42, 7), (192, 52, 1),
            (248, 40, 5), (304, 48, 3), (350, 36, 8),
        ]
        for cx, bw, ty in peaks:
            for y in range(ty, 30):
                t = (y - ty) / max(1, 30 - ty)
                hw = int(bw * t)
                for x in range(cx - hw, cx + hw + 1):
                    xx = x % 352
                    ridge = ty + int(3 * math.sin(x * 0.27) + 2 * math.cos(x * 0.53))
                    if y < ridge:
                        continue
                    snow_cut = ty + int((30 - ty) * 0.45) + int(2.5 * math.sin(x * 0.37))
                    lit = (x < cx + int(hw * 0.15))
                    if y <= snow_cut:
                        col = (245, 245, 250, 255) if lit else (175, 185, 215, 255)
                    elif y <= 24:
                        col = (105, 115, 145, 255) if lit else (65, 75, 105, 255)
                    else:
                        col = (40, 115, 40, 255) if lit else (20, 75, 20, 255)
                    px[xx, y] = col
        # Add subtle AS2 foothills along very bottom 6 rows
        as2_fg = extract_skyline_band(7, (2, 3))
        if as2_fg.height >= 4:
            fg_s = as2_fg.resize((352, 6), Image.NEAREST)
            im.alpha_composite(fg_s, (0, 26))
        return im

    # Note: convert with ST_HOR_PAL_9BIT so Color 2 stays strictly transparent sky!
    toky_im = composite_layer(crop_w(sky_eu2, 704, 120), crop_w(fg_eu2, 704, 120), bg_y=6, fg_y=24)
    manh_im = composite_layer(crop_w(sky_am2, 704, 0),   crop_w(fg_am2, 704, 0),   bg_y=4, fg_y=24)
    alps_im = make_alps_horizon()
    mesa_im = composite_layer(crop_w(sky_af2, 704, 0),   crop_w(fg_af2, 704, 0),   bg_y=8, fg_y=24)
    clds_im = composite_layer(crop_w(sky_as10, 704, 0),  crop_w(fg_as10, 704, 0),  bg_y=2, fg_y=22)

    specs = [
        (9,  "MTFJ", make_fuji_horizon(raw_eu9), False),
        (10, "TOKY", toky_im, False),
        (11, "MANH", manh_im, False),
        (12, "PYRM", build_pyramids(raw_am7), False),
        (13, "ALPS", alps_im, False),
        (14, "MESA", mesa_im, False),
        (15, "CLDS", clds_im, False),
        (16, "NITE", manh_im, True),
    ]

    blob = bytearray()
    meta = []
    preview_ims = []
    for bg_id, name, im, is_night in specs:
        grid = rgba_to_idx_grid(im, ST_HOR_RGB, alpha_thr=120)
        if is_night:
            grid = make_night_city(grid)
            # Solid dark navy/black bottom 2 rows so zero light checker seam appears
            for x in range(352):
                grid[30][x] = 10
                grid[31][x] = 0
        else:
            # Ensure bottom row is opaque (clean seam with ground plane)
            for x in range(352):
                if grid[31][x] < 0:
                    grid[31][x] = 9
        chunk = encode_st_horizon(grid)
        assert len(chunk) % 2 == 0
        meta.append({"bg_id": bg_id, "name": name, "offset": len(blob), "size": len(chunk)})
        blob.extend(chunk)
        sky_bg = (0, 0, 90, 255) if is_night else (70, 155, 225, 255)
        preview_ims.append((bg_id, name, len(chunk), render_idx_grid(grid, ST_HOR_RGB, bg=sky_bg)))

    # Save preview PNG
    W = 730
    H = 34 + len(preview_ims) * (64 + 26) + 10
    canvas = Image.new("RGB", (W, H), (18, 22, 30))
    draw = ImageDraw.Draw(canvas)
    draw.text((12, 10), "NEW 2MB+ ST-FORMAT HORIZONS (BG 9..16, 352x32 px @ 2x scale, Color 2=sky)", fill=(255, 220, 90), font=font)
    y = 34
    for bg_id, name, sz, im in preview_ims:
        draw.text((12, y), f"BG[{bg_id:2d}] {name:4s} | 352x32 | {sz:,} B", fill=(255, 225, 140), font=font)
        y += 14
        canvas.paste(im.resize((704, 64), Image.NEAREST), (12, y))
        y += 76
    canvas.save(OUT_PREV / "horizons_new8.png")
    return bytes(blob), meta


def build_bikes(main_rom: bytes, spr_hi: bytes, spr_lo: bytes, spr_pals: list, font) -> tuple[bytes, dict]:
    # Build bike-specific ST palette (remap neutral dark greys directly to 0=black / 9=slate so shadows never turn brown!)
    def bike_grid_from_rgba(im: Image.Image, hflip: bool = False) -> list[list[int]]:
        w, h = im.size
        px = im.load()
        out = []
        for y in range(h):
            row = []
            for x in range(w):
                r, g, b, a = px[x, y]
                if a < 128:
                    row.append(-1)
                else:
                    # Pure dark neutral greys (tires & ground shadow!) -> black/slate, never ST brown $420/$530!
                    if abs(r - g) <= 14 and abs(g - b) <= 14 and r < 110:
                        row.append(0 if r < 68 else 9)
                    else:
                        row.append(nearest_idx((r, g, b), ST_SPR_RGB))
            if hflip:
                row.reverse()
            out.append(row)
        return out

    # 1. Player bike (7 poses: arcade ROM pb_ptrs[1..3] lean RIGHT natively, so hflip=True -> P[0..2] LEFT leans!)
    pb_ptrs = [struct.unpack_from(">I", main_rom, 0x0CCF0 + i * 4)[0] for i in range(26)]
    def grab_rgba(p, pal):
        _, _, gr = decode_arcade_sprite(main_rom, spr_hi, spr_lo, p)
        return sprite_to_rgba(gr, pal, None)

    pose_specs = [
        (pb_ptrs[3], True,  44, 48),  # full L lean
        (pb_ptrs[2], True,  48, 48),  # med L lean
        (pb_ptrs[1], True,  52, 40),  # slight L lean
        (pb_ptrs[0], False, 54, 32),  # upright
        (pb_ptrs[1], False, 52, 40),  # slight R lean
        (pb_ptrs[2], False, 48, 48),  # med R lean
        (pb_ptrs[3], False, 44, 48),  # full R lean
    ]

    player_xs = [128, 136, 144, 144, 144, 144, 144]
    blob = bytearray()
    player_meta = []
    player_prev = []
    for pi, (paddr, hflip, th, maxw) in enumerate(pose_specs):
        im = grab_rgba(paddr, spr_pals[0])
        im = trim_and_scale_rgba(im, th, max_w=maxw)
        grid = pad_grid_to_cols(bike_grid_from_rgba(im, hflip=hflip), min_cols=4, max_cols=7)
        pw = len(grid[0])
        ph = len(grid)
        # HANGON.GAM $3ecc computes y_top = 152 - (y + h), so y=0 bottom-aligns every height cleanly!
        # Match stock $1ba68 symmetric 8-px-aligned lean shift around x=160.
        x = player_xs[pi]
        y = 0
        enc = encode_st_colmajor(grid, with_flip_hdr=None)
        if len(enc) % 2: enc += b"\x00"
        player_meta.append({"pose": pi, "x": x, "y": y, "w": pw, "h": ph, "offset": len(blob), "size": len(enc)})
        blob.extend(enc)
        player_prev.append((f"P[{pi}] {pw}x{ph} ({x},{y})", render_idx_grid(grid)))

    # 2. 8-frame Arcade Crash / Tumble ($0ccc8)
    crash_meta = []
    crash_prev = []
    for ci in range(8):
        p = struct.unpack_from(">I", main_rom, 0x0CCC8 + ci * 4)[0]
        im = grab_rgba(p, spr_pals[0])
        im = trim_and_scale_rgba(im, 46, max_w=64)
        grid = pad_grid_to_cols(bike_grid_from_rgba(im), min_cols=4, max_cols=8)
        pw, ph = len(grid[0]), len(grid)
        x = 160 - pw // 2
        y = 0
        enc = encode_st_colmajor(grid, with_flip_hdr=None)
        if len(enc) % 2: enc += b"\x00"
        crash_meta.append({"frame": ci, "x": x, "y": y, "w": pw, "h": ph, "offset": len(blob), "size": len(enc)})
        blob.extend(enc)
        crash_prev.append((f"CR[{ci}] {pw}x{ph}", render_idx_grid(grid)))

    # 3. 4 Distinct Rival Bike Liveries ($89cc[0..7] + $1bb80, 25 scales each)
    # Match exact ST scale heights (RIVAL_H_STR / RIVAL_H_LEAN) so 2 MB 1-px pre-shift pool stays comfortably <= 740 KB!
    liveries = [
        ("BLUE",   4),
        ("GREEN",  8),
        ("GOLD",  12),
        ("SILVR", 16),
    ]
    rival_meta = []
    rival_prev = []
    preshift_pool_est = 0
    # First add center $1bb80 (uses Blue livery, straight, no flip header)
    for is_center, liv_i, is_lean in [(True, 0, False)] + [(False, li, ln) for li in range(4) for ln in (False, True)]:
        lname, pal_i = liveries[liv_i]
        src_p = pb_ptrs[2] if is_lean else pb_ptrs[0]
        base_im = grab_rgba(src_p, spr_pals[pal_i])
        hs = RIVAL_H_LEAN if is_lean else RIVAL_H_STR
        fl_hdr = None if is_center else (0x0000 if is_lean else 0x7F7F)
        scales_meta = []
        for s in range(25):
            th = hs[s]
            maxw = 48 if is_lean else 32
            im = trim_and_scale_rgba(base_im, th, max_w=maxw)
            grid = pad_grid_to_cols(bike_grid_from_rgba(im), min_cols=1, max_cols=(6 if is_lean else 4))
            pw, ph = len(grid[0]), len(grid)
            enc = encode_st_colmajor(grid, with_flip_hdr=fl_hdr)
            if len(enc) % 2: enc += b"\x00"
            scales_meta.append({"scale": s, "w": pw, "h": ph, "offset": len(blob), "size": len(enc)})
            blob.extend(enc)
            # Estimate 2 MB 1-px pre-shift cost: (w_cols + 1) * 5 * ph * 8 shifts (for even/odd, plus lean R+L!)
            # Note: rt_build_preshifts builds 13 tables: 1 center + 4 str + 4 R-lean + 4 L-lean
            mult = 2 if is_lean else 1
            wc = pw // 8
            preshift_pool_est += mult * (8 * (wc + 1) * 5 * ph + 32)
            if not is_center and s in (0, 8):
                rival_prev.append((f"{lname} {'LN' if is_lean else 'ST'} s{s} {pw}x{ph}", render_idx_grid(grid)))
        rival_meta.append({
            "kind": "center" if is_center else f"89cc[{liv_i * 2 + (1 if is_lean else 0)}]",
            "livery": lname,
            "pal_id": pal_i,
            "lean": is_lean,
            "scales": scales_meta,
        })

    # Preview PNG
    W = 1120
    canvas = Image.new("RGB", (W, 920), (18, 22, 30))
    draw = ImageDraw.Draw(canvas)
    y = 10
    def paste_strip(title, items, yy, cw=132, ch=118, cols=8):
        draw.text((12, yy), title, fill=(255, 220, 90), font=font)
        yy += 16
        for i, (lbl, im) in enumerate(items):
            cx = 12 + (i % cols) * (cw + 6)
            cy = yy + (i // cols) * (ch + 20)
            draw.rectangle([cx, cy, cx + cw, cy + ch], fill=(32, 36, 48), outline=(90, 100, 125))
            sc = 2 if (im.width * 2 <= cw - 4 and im.height * 2 <= ch - 4) else min((cw - 4) / im.width, (ch - 4) / im.height)
            sim = im.resize((max(1, int(im.width * sc)), max(1, int(im.height * sc))), Image.NEAREST)
            canvas.paste(sim, (cx + (cw - sim.width) // 2, cy + (ch - sim.height) // 2))
            draw.text((cx + 2, cy + ch + 2), lbl, fill=(215, 225, 240), font=font)
        rows = (len(items) + cols - 1) // cols
        return yy + rows * (ch + 20) + 12

    y = paste_strip("2MB+ ARCADE PLAYER BIKE (7 poses, ST fixed palette, 2x scale)", player_prev, y)
    y = paste_strip("2MB+ ARCADE CRASH/TUMBLE (8 frames, ST fixed palette, 2x scale)", crash_prev, y)
    y = paste_strip("2MB+ ARCADE RIVAL LIVERIES (4 liveries x ST/LN @ s0 & s8, 2x scale)", rival_prev, y)
    canvas = canvas.crop((0, 0, W, y + 8))
    canvas.save(OUT_PREV / "bikes_converted.png")

    meta = {
        "player": player_meta,
        "crash": crash_meta,
        "rivals": rival_meta,
        "total_bytes": len(blob),
        "preshift_2mb_est_bytes": preshift_pool_est,
    }
    return bytes(blob), meta


def build_new_roadside_sprites(main_rom: bytes, spr_hi: bytes, spr_lo: bytes, spr_pals: list, font) -> tuple[bytes, list[dict]]:
    blob = bytearray()
    meta = []
    prev_items = []
    for slot, name, desc_addr, pid, h_s2, max_cols in NEW_SPRITES_SPEC:
        _, _, grid_src = decode_arcade_sprite(main_rom, spr_hi, spr_lo, desc_addr)
        base_im = sprite_to_rgba(grid_src, spr_pals[pid], None)
        bbox = base_im.getbbox()
        if bbox:
            base_im = base_im.crop(bbox)
        # Build ST chunk: 25 x u32 rel offsets (100 B) + pad to 0x80 (128 B)
        hdr = bytearray(0x80)
        body = bytearray()
        # Dummy 8x1 at offset 0x80 for scales 0..1
        dummy = encode_st_colmajor([[-1] * 8])
        dummy_off = 0x80
        body.extend(dummy)
        if len(body) % 2: body.append(0)
        struct.pack_into(">I", hdr, 0, dummy_off)
        struct.pack_into(">I", hdr, 4, dummy_off)

        s4_im = s12_im = None
        for s in range(2, 25):
            th = max(2, int(round(h_s2 * ROADSIDE_SCALE_RATIO[s])))
            im = trim_and_scale_rgba(base_im, th, max_w=max_cols * 8)
            grid = pad_grid_to_cols(rgba_to_idx_grid(im, ST_SPR_RGB), min_cols=1, max_cols=max_cols)
            rel_off = 0x80 + len(body)
            struct.pack_into(">I", hdr, s * 4, rel_off)
            enc = encode_st_colmajor(grid)
            body.extend(enc)
            if len(body) % 2: body.append(0)
            if s == 4: s4_im = render_idx_grid(grid)
            if s == 12: s12_im = render_idx_grid(grid)

        chunk = bytes(hdr) + bytes(body)
        assert len(chunk) % 2 == 0
        meta.append({"slot": slot, "name": name, "offset": len(blob), "size": len(chunk), "h_s2": h_s2, "max_cols": max_cols})
        blob.extend(chunk)
        prev_items.append((slot, name, len(chunk), s4_im, s12_im))

    # Render preview PNG
    cols = 5
    cw, ch = 220, 118
    rows = (len(prev_items) + cols - 1) // cols
    W = 12 + cols * (cw + 8) + 4
    H = 34 + rows * (ch + 24) + 8
    canvas = Image.new("RGB", (W, H), (18, 22, 30))
    draw = ImageDraw.Draw(canvas)
    draw.text((12, 10), f"NEW 2MB+ ROADSIDE SPRITES ({len(prev_items)} chunks, left=scale[4], right=scale[12], ST fixed palette)", fill=(255, 220, 90), font=font)
    for idx, (slot, name, sz, i4, i12) in enumerate(prev_items):
        cx = 12 + (idx % cols) * (cw + 8)
        cy = 34 + (idx // cols) * (ch + 24)
        draw.rectangle([cx, cy, cx + cw, cy + ch], fill=(32, 36, 48), outline=(90, 100, 125))
        if i4:
            sc = min(1.5, (110) / max(1, i4.width), (ch - 8) / max(1, i4.height))
            s4 = i4.resize((max(1, int(i4.width * sc)), max(1, int(i4.height * sc))), Image.NEAREST)
            canvas.paste(s4, (cx + 8 + (110 - s4.width) // 2, cy + (ch - s4.height) // 2))
        if i12:
            s12 = i12.resize((min(80, i12.width * 2), min(ch - 12, i12.height * 2)), Image.NEAREST)
            canvas.paste(s12, (cx + 128 + (80 - s12.width) // 2, cy + (ch - s12.height) // 2))
        draw.text((cx + 4, cy + ch + 3), f"SPR[{slot:2d}] {name:5s} ({sz:,} B)", fill=(255, 225, 140), font=font)
    canvas.save(OUT_PREV / "sprites_new20.png")
    return bytes(blob), meta


def build_logo(main_rom: bytes, spr_hi: bytes, spr_lo: bytes, spr_pals: list, font) -> bytes:
    """Composite #16 SUPER + #09..#15 HANG-ON into 288x52 ST-Low 4-plane logo (dark navy bg = color 8)."""
    def grab(idx):
        p = struct.unpack_from(">I", main_rom, 0x11A6A + idx * 4)[0]
        _, _, g = decode_arcade_sprite(main_rom, spr_hi, spr_lo, p)
        return sprite_to_rgba(g, spr_pals[0], None)

    sup = grab(32)  # #16 SUPER (s32)
    letters = [grab(s) for s in (25, 26, 27, 28, 29, 30, 31)]  # H A N G - O N

    comp = Image.new("RGBA", (360, 72), (0, 0, 0, 0))
    sb = sup.getbbox()
    sup_c = sup.crop(sb)
    sup_s = sup_c.resize((168, 28), Image.NEAREST)
    comp.alpha_composite(sup_s, ((360 - sup_s.width) // 2, 0))

    x_cur = 10
    for li, lim in enumerate(letters):
        bb = lim.getbbox()
        lc = lim.crop(bb)
        if li == 4:  # '-' dash
            ls = lc.resize((16, 8), Image.NEAREST)
            comp.alpha_composite(ls, (x_cur, 44))
            x_cur += 22
        else:
            ls = lc.resize((48, 36), Image.NEAREST)
            comp.alpha_composite(ls, (x_cur, 32))
            x_cur += 52

    cb = comp.getbbox()
    comp = comp.crop(cb).resize((288, 52), Image.NEAREST)

    # Quantize to Boot Menu fixed palette (color 8 = $0003 dark navy matches bm_draw_bg!)
    bm_pal = {
        0: (0, 0, 0),
        4: (218, 0, 0),
        6: (182, 182, 0),
        7: (255, 255, 255),
        9: (109, 109, 145),
        10: (0, 0, 182),
        11: (182, 182, 218),
        12: (109, 145, 218),
        13: (145, 72, 0),
    }
    prev_pal = dict(bm_pal)
    prev_pal[8] = (0, 0, 109)
    px = comp.load()
    grid = []
    for y in range(52):
        row = []
        for x in range(288):
            r, g, b, a = px[x, y]
            if a < 120:
                row.append(8)  # transparent -> dark navy Boot Menu background ($0003)
            else:
                row.append(nearest_idx((r, g, b), bm_pal))
        grid.append(row)

    # Encode 52 rows x 18 word-groups (144 B/row = 7,488 B) + 4B header (w_groups.w=18, h.w=52)
    out = bytearray(struct.pack(">HH", 18, 52))
    for y in range(52):
        for g in range(18):
            w0 = w1 = w2 = w3 = 0
            for b in range(16):
                ci = grid[y][g * 16 + b]
                sh = 15 - b
                if ci & 1: w0 |= 1 << sh
                if ci & 2: w1 |= 1 << sh
                if ci & 4: w2 |= 1 << sh
                if ci & 8: w3 |= 1 << sh
            out.extend(struct.pack(">4H", w0, w1, w2, w3))

    prev = Image.new("RGB", (576, 104))
    im_s = Image.new("RGB", (288, 52))
    spx = im_s.load()
    for y in range(52):
        for x in range(288):
            spx[x, y] = prev_pal[grid[y][x]]
    prev.paste(im_s.resize((576, 104), Image.NEAREST), (0, 0))
    prev.save(OUT_PREV / "logo_arcade.png")
    return bytes(out)


def build_new_skies(main_rom: bytes, font) -> tuple[bytes, list[dict]]:
    """Build 14 new ST Timer-B sky gradient tables (each list of c0.w, c1.w, lines.w ended by $ffff)."""
    ptrs = [struct.unpack_from(">I", main_rom, 0x08AEC + i * 4)[0] for i in range(24)]
    hdr_offs = bytearray(14 * 4)
    body = bytearray()
    meta = []

    # Preview PNG
    W = 640
    H = 34 + 14 * 28 + 8
    canvas = Image.new("RGB", (W, H), (18, 22, 30))
    draw = ImageDraw.Draw(canvas)
    draw.text((12, 10), "NEW 2MB+ ARCADE TIMER-B SKY GRADIENTS (SKY 10..23, 12-BIT STE)", fill=(255, 220, 90), font=font)

    for idx, (sky_id, name, b_idx) in enumerate(NEW_SKIES_SPEC):
        if b_idx < 0:
            # Synthetic Crimson Dusk: smooth 16-step STE 12-bit ramp from (8,0,2) zenith to (15,10,6) horizon
            ramp = [
                (to_ste_nib(round(8 + (15 - 8) * i / 15)) << 8)
                | (to_ste_nib(round(0 + (10 - 0) * i / 15)) << 4)
                | to_ste_nib(round(2 + (6 - 2) * i / 15))
                for i in range(16)
            ]
            sky32 = [ramp[i // 2] for i in range(32)]
        else:
            sub9 = [struct.unpack_from(">I", main_rom, ptrs[b_idx] + k * 4)[0] for k in range(9)]
            sky32 = [sega15_to_ste12(w) for w in struct.unpack_from(">32H", main_rom, sub9[0])]
        # ST Timer-B table runs horizon-first (40 lines) then 6-8 bands of 4-6 lines to zenith (~76 total lines)
        # Note: sky32[0] = zenith, sky32[31] = horizon
        segs = [(sky32[31], sky32[31], 40)]
        for k, (a, b, lines) in enumerate((
            (30, 28, 5), (26, 26, 5), (24, 21, 5), (18, 18, 5),
            (15, 12, 5), (9, 9, 5), (6, 3, 4), (0, 0, 0xFFFF),
        )):
            segs.append((sky32[a], sky32[b], lines))

        rel = len(hdr_offs) + len(body)
        struct.pack_into(">I", hdr_offs, idx * 4, rel)
        for c0, c1, cnt in segs:
            body.extend(struct.pack(">HHH", c0, c1, cnt))
        meta.append({"sky_id": sky_id, "name": name, "biome": b_idx, "zenith": f"${sky32[0]:03x}", "horizon": f"${sky32[31]:03x}"})

        # Draw preview bar left=zenith -> right=horizon
        py = 34 + idx * 28
        draw.text((12, py + 5), f"SKY[{sky_id:2d}] {name:4s} (BM{b_idx:02d})", fill=(255, 225, 140), font=font)
        for x in range(440):
            s_i = int(x * 31 / 439)
            draw.line([165 + x, py, 165 + x, py + 20], fill=ste12_to_rgb8(sky32[s_i]))
        draw.rectangle([165, py, 605, py + 20], outline=(90, 100, 125))

    canvas.save(OUT_PREV / "skies_new14.png")
    return bytes(hdr_offs) + bytes(body), meta


def fir_lowpass(vals: list[float], cutoff_hz: float, sr: float = 12517.0, taps: int = 31) -> list[float]:
    """Symmetric Hamming-windowed sinc FIR low-pass filter with clamped edge reflection."""
    if taps < 3 or cutoff_hz <= 0.0 or cutoff_hz >= sr * 0.5:
        return list(vals)
    if taps % 2 == 0:
        taps += 1
    half = taps // 2
    fc = cutoff_hz / sr
    kernel = []
    for k in range(taps):
        n = k - half
        sinc = 2.0 * fc if n == 0 else math.sin(2.0 * math.pi * fc * n) / (math.pi * n)
        win = 0.54 - 0.46 * math.cos(2.0 * math.pi * k / (taps - 1))
        kernel.append(sinc * win)
    ksum = sum(kernel)
    kernel = [c / ksum for c in kernel]
    n_vals = len(vals)
    out = [0.0] * n_vals
    for i in range(n_vals):
        acc = 0.0
        for k in range(taps):
            idx = i + k - half
            if idx < 0:
                idx = -idx if -idx < n_vals else 0
            elif idx >= n_vals:
                idx = 2 * (n_vals - 1) - idx
                if idx < 0:
                    idx = n_vals - 1
            acc += vals[idx] * kernel[k]
        out[i] = acc
    return out


def resample_u8_to_s8(
    raw_u8: bytes,
    src_rate: int,
    dst_rate: int = 12517,
    max_bytes: int | None = None,
    fade_in: int = 0,
    fade_out: int = 0,
    target_peak: float = 76.0,
    lowpass_taps: int = 1,
    fir_cutoff_hz: float = 0.0,
) -> bytes:
    """Resample unsigned 8-bit PCM to signed 8-bit PCM at dst_rate with DC removal & balanced gain."""
    n_in = len(raw_u8)
    n_out = max(2, int(round(n_in * dst_rate / src_rate)))
    if max_bytes is not None and n_out > max_bytes:
        n_out = max_bytes
    n_out &= ~1  # even length for STE DMA
    vals = []
    for i in range(n_out):
        pos = i * src_rate / dst_rate
        i0 = int(pos)
        if i0 >= n_in - 1:
            v = float(raw_u8[-1])
        else:
            frac = pos - i0
            v = raw_u8[i0] * (1.0 - frac) + raw_u8[i0 + 1] * frac
        vals.append(v - 128.0)
    if lowpass_taps > 1:
        half = lowpass_taps // 2
        smoothed = []
        for i in range(n_out):
            s = 0.0
            cnt = 0
            for k in range(max(0, i - half), min(n_out, i + half + 1)):
                s += vals[k]
                cnt += 1
            smoothed.append(s / cnt)
        vals = smoothed
    if fir_cutoff_hz > 0.0:
        vals = fir_lowpass(vals, fir_cutoff_hz, float(dst_rate), taps=31)
    mean = sum(vals) / len(vals)
    vals = [v - mean for v in vals]
    peak = max(1.0, max(abs(v) for v in vals))
    scale = min(2.0, target_peak / peak)
    out = bytearray(n_out)
    for i, v in enumerate(vals):
        sv = v * scale
        if fade_in > 0 and i < fade_in:
            sv *= i / max(1, fade_in)
        if fade_out > 0 and i >= n_out - fade_out:
            sv *= (n_out - 1 - i) / max(1, fade_out)
        iv = max(-127, min(127, int(round(sv))))
        out[i] = iv & 0xFF
    return bytes(out)


def build_engine_loop(b1: bytes, target_peak: float = 20.0, n_cycles: int = 6, period: int = 137) -> bytes:
    """Extract a seamless, RMS-flattened 2x-tiled SegaPCM superbike engine loop from bank 1 $5b80."""
    start = 0x5B80
    s0 = start
    for k in range(start, start + period):
        if b1[k] < 128 and b1[k + 1] >= 128:
            s0 = k + 1
            break
    L = period * n_cycles  # 822 B
    vals = [b1[s0 + i] - 128.0 for i in range(L + period)]
    cyc_rms = []
    for c in range(n_cycles + 1):
        seg = vals[c * period : (c + 1) * period]
        cyc_rms.append((sum(x * x for x in seg) / len(seg)) ** 0.5)
    mean_rms = sum(cyc_rms[:n_cycles]) / n_cycles
    for i in range(len(vals)):
        c = min(n_cycles, i // period)
        vals[i] *= mean_rms / max(1.0, cyc_rms[c])
    out = vals[:L]
    for i in range(period):
        t = i / period
        out[i] = out[i] * t + vals[L + i] * (1.0 - t)
    mean = sum(out) / L
    out = [v - mean for v in out]
    pk = max(1.0, max(abs(v) for v in out))
    single = bytes((max(-127, min(127, int(round(v * target_peak / pk)))) & 0xFF) for v in out)
    # Tile 2x -> 1,644 B (even length, higher fast-loop hit rate inside rt2_mix_add)
    return single + single


def build_arcade_start_beep(z80: bytes, high: bool, target_peak: float = 64.0) -> bytes:
    """Synthesize authentic Sega YM2151 FM start light tones (cmd $94/$95 patch p3, 4-track octave+chorus)."""
    import build_arcade_music  # noqa: E402

    sr = 12517
    ptr = struct.unpack_from("<H", z80, 0x0AB4 + 3 * 2)[0]
    opm = build_arcade_music.decode_opm_25(z80[ptr : ptr + 25])
    if high:
        dur_s, gate_s = 0.48, 0.38
        notes = [(0.0, 69, gate_s, 0.85), (0.024, 69, gate_s, 0.45), (0.0, 57, gate_s, 0.65), (0.024, 57, gate_s, 0.35)]
    else:
        dur_s, gate_s = 0.25, 0.17
        notes = [(0.0, 57, gate_s, 0.85), (0.024, 57, gate_s, 0.45), (0.0, 45, gate_s, 0.65), (0.024, 45, gate_s, 0.35)]
    n_out = int(round(dur_s * sr)) & ~1  # even byte length for STE DMA
    mix = [0.0] * n_out
    g_n = int(round(gate_s * sr))
    for delay_s, midi, _gs, amp in notes:
        hz = 440.0 * (2.0 ** ((midi - 69) / 12.0))
        d0 = int(round(delay_s * sr))
        n_ev = n_out - d0
        if n_ev <= 0:
            continue
        raw_wave = build_arcade_music.opm_eval(opm, hz, sr, n_ev, 1.0)
        for i in range(n_ev):
            env = 1.0
            if i < 24:
                env = i / 24.0
            elif i > g_n:
                env = math.exp(-(i - g_n) / (0.045 * sr))
            if i >= n_ev - 64:
                env *= (n_ev - 1 - i) / 64.0
            mix[d0 + i] += raw_wave[i] * env * amp
    mean = sum(mix) / n_out
    mix = [v - mean for v in mix]
    pk = max(1e-6, max(abs(v) for v in mix))
    return bytes((max(-127, min(127, int(round(v * target_peak / pk)))) & 0xFF) for v in mix)


def build_arcade_checkpoint_chime(z80: bytes, target_peak: float = 56.0) -> bytes:
    """Synthesize authentic Sega YM2151 FM Extended Play / Checkpoint 3-note chime (cmd $85 v2 + cmd $94 v3)."""
    import build_arcade_music  # noqa: E402

    sr = 12517
    ptr2 = struct.unpack_from("<H", z80, 0x0AB4 + 1 * 2)[0]
    ptr3 = struct.unpack_from("<H", z80, 0x0AB4 + 2 * 2)[0]
    opm2 = build_arcade_music.decode_opm_25(z80[ptr2 : ptr2 + 25])
    opm3 = build_arcade_music.decode_opm_25(z80[ptr3 : ptr3 + 25])

    dur_s = 0.40
    n_out = int(round(dur_s * sr)) & ~1  # 5,006 B even length
    mix = [0.0] * n_out
    notes = [
        (0.000, 81, 0.085, 0.90),  # A5
        (0.095, 85, 0.085, 0.95),  # C#6
        (0.190, 88, 0.130, 1.00),  # E6
    ]
    for delay_s, midi, tau_s, amp in notes:
        hz = 440.0 * (2.0 ** ((midi - 69) / 12.0))
        d0 = int(round(delay_s * sr))
        n_ev = n_out - d0
        if n_ev <= 0:
            continue
        w2 = build_arcade_music.opm_eval(opm2, hz, sr, n_ev, 1.0)
        w3 = build_arcade_music.opm_eval(opm3, hz, sr, n_ev, 1.0)
        pk2 = max(1e-6, max(abs(x) for x in w2))
        pk3 = max(1e-6, max(abs(x) for x in w3))
        for i in range(n_ev):
            env = (i / 20.0) if i < 20 else math.exp(-(i - 20) / (tau_s * sr))
            mix[d0 + i] += (w2[i] / pk2 + 0.35 * (w3[i] / pk3)) * env * amp

    for i in range(96):
        idx = n_out - 1 - i
        if idx >= 0:
            mix[idx] *= i / 96.0
    mix = fir_lowpass(mix, cutoff_hz=2600.0, sr=float(sr), taps=31)
    mean = sum(mix) / n_out
    mix = [v - mean for v in mix]
    pk = max(1e-6, max(abs(v) for v in mix))
    return bytes((max(-127, min(127, int(round(v * target_peak / pk)))) & 0xFF) for v in mix)


def build_arcade_turbo_boost(banks: list[bytes], target_peak: float = 48.0) -> bytes:
    """Synthesize clean, band-limited superbike supercharger / turbo spool-up (<= 2.4 kHz for 6 kHz Mono safety)."""
    sr = 12517
    dur_s = 0.36
    n_out = int(round(dur_s * sr)) & ~1  # 4,506 B even length

    # Primary turbine layer (75%): smooth exponential glide 260 Hz -> 940 Hz
    f0, f1 = 260.0, 940.0
    turbine = [0.0] * n_out
    ph = 0.0
    for i in range(n_out):
        u = i / max(1, n_out - 1)
        f = f0 * ((f1 / f0) ** u)
        ph += 2.0 * math.pi * f / sr
        w2 = max(0.0, min(1.0, (2400.0 - 2.0 * f) / 600.0))
        w3 = max(0.0, min(1.0, (2400.0 - 3.0 * f) / 600.0))
        turbine[i] = math.sin(ph) + 0.42 * math.sin(2.0 * ph) * w2 + 0.18 * math.sin(3.0 * ph) * w3
    t_rms = math.sqrt(sum(v * v for v in turbine) / n_out)

    # Secondary intake-rush layer (25%): band-passed aerodynamic rush from bank 0 $0400..$2200
    air_raw = banks[0][0x0400:0x2200]
    air = []
    for i in range(n_out):
        pos = i * (len(air_raw) - 1) / max(1, n_out - 1)
        i0 = int(pos)
        if i0 >= len(air_raw) - 1:
            air.append(float(air_raw[-1]) - 128.0)
        else:
            frac = pos - i0
            air.append((air_raw[i0] * (1.0 - frac) + air_raw[i0 + 1] * frac) - 128.0)
    air_lo = fir_lowpass(air, 280.0, float(sr), taps=31)
    air_hi = fir_lowpass(air, 1500.0, float(sr), taps=31)
    air_bp = [h - l for h, l in zip(air_hi, air_lo)]
    a_rms = max(1e-6, math.sqrt(sum(v * v for v in air_bp) / n_out))
    air_scale = (0.25 * t_rms) / a_rms

    fade_in = 240
    fade_out = 1800
    mix = [0.0] * n_out
    for i in range(n_out):
        if i < fade_in:
            env = 0.5 * (1.0 - math.cos(math.pi * i / fade_in))
        elif i >= n_out - fade_out:
            rem = n_out - 1 - i
            env = 0.5 * (1.0 - math.cos(math.pi * rem / fade_out))
        else:
            env = 1.0
        mix[i] = (0.75 * turbine[i] + air_bp[i] * air_scale) * env

    mix = fir_lowpass(mix, cutoff_hz=2400.0, sr=float(sr), taps=31)
    mean = sum(mix) / n_out
    mix = [v - mean for v in mix]
    pk = max(1e-6, max(abs(v) for v in mix))
    return bytes((max(-127, min(127, int(round(v * target_peak / pk)))) & 0xFF) for v in mix)


def tile_pcm_sample(raw_u8: bytes, repeats: int, xfade: int = 128) -> bytes:
    """Tile a short unsigned 8-bit PCM sample with raised-cosine crossfades."""
    if repeats <= 1 or len(raw_u8) <= xfade * 2:
        return raw_u8
    out = [float(b) for b in raw_u8]
    for _ in range(repeats - 1):
        tail_start = len(out) - xfade
        for i in range(xfade):
            t = 0.5 * (1.0 - math.cos(math.pi * i / max(1, xfade)))
            out[tail_start + i] = out[tail_start + i] * (1.0 - t) + float(raw_u8[i]) * t
        out.extend(float(b) for b in raw_u8[xfade:])
    return bytes(max(0, min(255, int(round(v)))) for v in out)


def build_pcm_bank(zf: zipfile.ZipFile) -> tuple[bytes, bytes, list[dict]]:
    z80 = zf.read("epr-10649c.88")
    banks = [zf.read(n) for n in ("epr-10643.66", "epr-10644.67", "epr-10645.68", "epr-10646.69")]

    def grab_voice(vi: int) -> bytes:
        slo, shi, endh, flg = z80[0x0A0E + (vi - 1) * 4 : 0x0A0E + vi * 4]
        b = (flg >> 4) & 3
        st = (shi << 8) | slo
        en = min(32768, (endh + 1) << 8)
        return banks[b][st:en]

    swoosh = banks[0][0x2E00:0x6000]
    sw_rate = round(31250 * 0x40 / 256)

    # 9 balanced in-game SFX + real pitch-tracked SegaPCM engine + authentic YM2151 start/checkpoint chimes
    # (name, raw, rate, loop_flg, max_b, target_peak, lowpass_taps, fade_in, fade_out, fir_cutoff_hz)
    specs = [
        ("CRASH",      grab_voice(13),                          12500, 0,    0, 78.0, 1,   0,  120,    0.0),
        ("ENGINE",     None,                                    12517, 1,    0, 20.0, 1,   0,    0,    0.0),
        ("SKID",       tile_pcm_sample(grab_voice(12), 3, 128),  7400, 0, 3400, 32.0, 1, 192,  768, 2550.0),
        ("START_HI",   None,                                    12517, 0,    0, 64.0, 1,   0,    0,    0.0),
        ("START_LO",   None,                                    12517, 0,    0, 64.0, 1,   0,    0,    0.0),
        ("PASS",       swoosh,                                  sw_rate, 0, 6144, 60.0, 1, 192,  384,  0.0),
        ("CHECKPOINT", None,                                    12517, 0,    0, 56.0, 1,   0,    0,    0.0),
        ("CHEER",      tile_pcm_sample(grab_voice(15), 5, 160), 12500, 0, 5200, 50.0, 1, 256, 1200, 2400.0),
        ("NITRO",      None,                                    12517, 0,    0, 48.0, 1,   0,    0,    0.0),
    ]

    dat = bytearray()
    dir_buf = bytearray(struct.pack(">H", len(specs)))
    meta = []
    for idx, (name, raw, rate, loop_flg, max_b, pk, lp, fi, fo, fir_fc) in enumerate(specs):
        if name == "ENGINE":
            s8 = build_engine_loop(banks[1], target_peak=pk)
        elif name == "START_HI":
            s8 = build_arcade_start_beep(z80, high=True, target_peak=pk)
        elif name == "START_LO":
            s8 = build_arcade_start_beep(z80, high=False, target_peak=pk)
        elif name == "CHECKPOINT":
            s8 = build_arcade_checkpoint_chime(z80, target_peak=pk)
        elif name == "NITRO":
            s8 = build_arcade_turbo_boost(banks, target_peak=pk)
        else:
            s8 = resample_u8_to_s8(
                raw, rate, 12517, max_bytes=(max_b or None), fade_in=fi, fade_out=fo,
                target_peak=pk, lowpass_taps=lp, fir_cutoff_hz=fir_fc,
            )
        off = len(dat)
        dat.extend(s8)
        dir_buf.extend(struct.pack(">IIHH", off, len(s8), loop_flg, 0))
        meta.append({"id": idx, "name": name, "offset": off, "size": len(s8), "loop": bool(loop_flg)})
    return bytes(dat), bytes(dir_buf), meta


def build_arcade_shc(main_rom: bytes, sub_rom: bytes) -> bytes:
    """Quantize the 44 real arcade road splines + 24 arcade biomes into a 48-stage SHC1 pack."""
    ptrs44 = [struct.unpack_from(">I", sub_rom, 0x019EC + i * 4)[0] for i in range(44)]
    biome_ptrs = [struct.unpack_from(">I", main_rom, 0x08AEC + i * 4)[0] for i in range(24)]
    bm_st = []
    def bump_ste12(c: int) -> int:
        r, g, b = from_ste_nib((c >> 8) & 0xF), from_ste_nib((c >> 4) & 0xF), from_ste_nib(c & 0xF)
        if b < 15: b += 1
        elif g < 15: g += 1
        elif r < 15: r += 1
        else: b -= 1
        return (to_ste_nib(r) << 8) | (to_ste_nib(g) << 4) | to_ste_nib(b)

    def ste12_luma(c: int) -> int:
        return from_ste_nib((c >> 8) & 0xF) * 3 + from_ste_nib((c >> 4) & 0xF) * 6 + from_ste_nib(c & 0xF)

    for bi, p in enumerate(biome_ptrs):
        s9 = [struct.unpack_from(">I", main_rom, p + k * 4)[0] for k in range(9)]
        c3a, c3b = (sega15_to_ste12(w) for w in struct.unpack_from(">2H", main_rom, s9[3]))
        r1, r2 = (sega15_to_ste12(w) for w in struct.unpack_from(">2H", main_rom, s9[4]))
        g1, g2 = (sega15_to_ste12(w) for w in struct.unpack_from(">2H", main_rom, s9[5]))
        cb = c3a if ste12_luma(c3a) >= ste12_luma(c3b) else c3b
        if bi == 8:
            # Midnight Night biome (12-bit STE): deep midnight verge (0,0,2)/(0,0,3), slate-navy tarmac (2,2,5)/(3,3,7)
            g1, g2, r1, r2 = 0x001, 0x009, 0x11A, 0x99B
        else:
            if r1 == r2:
                r2 = bump_ste12(r1)
            if g1 == g2:
                g2 = bump_ste12(g1)
        bm_st.append((g1, g2, r1, r2, cb))

    def quant_spline_8segs(sp_idx: int, stage_i: int) -> list[tuple[tuple[int, int], int]]:
        p0 = ptrs44[sp_idx % 44]
        p1 = ptrs44[sp_idx + 1] if (sp_idx % 44) < 43 else len(sub_rom)
        if p1 <= p0 or p1 - p0 > 32768:
            p1 = min(len(sub_rom), p0 + 4096)
        vecs = [struct.unpack_from(">hh", sub_rom, off) for off in range(p0, p1 - 3, 4)]
        if len(vecs) < 16:
            return [((0xFF, 0), 0)] * 8
        angs = [math.atan2(dx, dy if dy else 1) for dx, dy in vecs]
        chunk = max(1, len(angs) // 8)
        out = []
        for k in range(8):
            a_seg = angs[k * chunk : (k + 1) * chunk]
            if len(a_seg) >= 2:
                # unwrap angular diff across segment
                d_tot = 0.0
                for a, b in zip(a_seg, a_seg[1:]):
                    d = b - a
                    while d > math.pi: d -= 2 * math.pi
                    while d < -math.pi: d += 2 * math.pi
                    d_tot += d
                d_abs = abs(d_tot)
            else:
                d_tot = d_abs = 0.0
            crv_sgn = 1 if d_tot < 0 else 0
            if d_abs < 0.08:
                crv_id = 0
            elif d_abs < 0.25:
                crv_id = 1
            elif d_abs < 0.55:
                crv_id = 2
            elif d_abs < 0.95:
                crv_id = 3
            else:
                crv_id = 4 + ((k + stage_i) % 4)
            # Hills: deterministic roller pattern derived from spline index + segment
            hval = ((sp_idx * 7 + k * 3 + stage_i) % 11)
            hill_id = 0 if hval < 5 else (1 + (hval - 5) % 6)
            hill_sgn = (sp_idx + k) & 1
            chev = shocourse.auto_chev(crv_id, crv_sgn)
            pat = (k + stage_i) & 7
            out.append((shocourse.make_seg(crv_id, crv_sgn, hill_id, hill_sgn, chev), pat))
        return out

    # Authentic per-stage course plans using ALL 17 horizons (0..16), ALL 24 skies (0..23), and rich new sprites!
    # (bg_id, sky_id, biome_idx, (s0, s1, s2, s3))
    africa_stages = [
        (0,  18, 0,  (10, 39, 4,  15)),  # Savanna Acacia + Ruins
        (14, 17, 2,  (10, 12, 15, 29)),  # Red Canyon Mesas
        (12, 4,  12, (12, 13, 15, 39)),  # Pyramids sunset
        (15, 16, 7,  (39, 4,  40, 22)),  # Cloudbank ridge
        (5,  1,  5,  (40, 41, 46, 35)),  # Alpine foothills
        (13, 6,  14, (40, 43, 46, 38)),  # Snow peaks finale
    ]
    asia_stages = [
        (9,  21, 17, (42, 7,  36, 37)),  # Mt. Fuji + Sushi + RK + NGK
        (10, 11, 12, (7,  21, 36, 38)),  # Tokyo skyline sunset
        (1,  4,  15, (7,  42, 17, 37)),  # Classic Asia temples
        (10, 10, 8,  (21, 7,  26, 35)),  # Tokyo NIGHT!
        (15, 13, 18, (42, 40, 46, 33)),  # Sunrise clouds
        (9,  22, 15, (42, 41, 36, 26)),  # Mt. Fuji cream sky
        (14, 20, 22, (12, 44, 15, 34)),  # Burnt canyon desert
        (12, 12, 11, (15, 44, 12, 39)),  # Pyramids violet dusk
        (13, 15, 3,  (40, 41, 46, 35)),  # Misty Alps
        (16, 10, 8,  (26, 21, 7,  38)),  # Midnight city finale
    ]
    america_stages = [
        (11, 14, 20, (20, 32, 26, 33)),  # Manhattan dawn + Steak/Boot
        (11, 19, 23, (21, 20, 26, 35)),  # Manhattan purple dusk
        (16, 10, 8,  (26, 21, 34, 37)),  # Manhattan NIGHT!
        (14, 17, 2,  (12, 44, 20, 32)),  # Monument Valley / Canyon
        (2,  5,  12, (12, 13, 44, 15)),  # Desert dusk
        (15, 23, 21, (43, 46, 33, 38)),  # Coastal / Lime hills
        (8,  9,  0,  (10, 11, 33, 35)),  # Seaside
        (13, 6,  14, (40, 41, 46, 34)),  # Rockies
        (6,  15, 3,  (26, 21, 32, 36)),  # Foggy NY skyline
        (10, 11, 12, (20, 33, 34, 37)),  # City sunset
        (12, 13, 18, (15, 44, 39, 32)),  # Desert temples peach sunrise
        (16, 10, 8,  (26, 21, 7,  34)),  # Late-night neon strip
        (8,  16, 7,  (10, 33, 35, 38)),  # Tropical mint coast
        (11, 21, 17, (21, 20, 36, 37)),  # Twin Towers finale
    ]
    europe_stages = [
        (7,  15, 3,  (45, 2,  35, 33)),  # Paris misty + Victorian lamp
        (13, 22, 15, (40, 41, 46, 36)),  # Swiss Alps
        (16, 10, 8,  (45, 21, 7,  37)),  # Midnight Paris!
        (3,  23, 21, (43, 46, 32, 38)),  # Countryside hills
        (14, 11, 12, (15, 39, 20, 34)),  # Mediterranean sunset
        (8,  18, 0,  (10, 11, 33, 35)),  # Riviera coast
        (9,  19, 23, (40, 42, 46, 36)),  # Twilight peak
        (10, 10, 8,  (26, 21, 34, 37)),  # Euro Night GP
        (15, 13, 18, (43, 41, 45, 33)),  # Dawn meadows
        (12, 20, 22, (15, 44, 39, 32)),  # Spanish ruins
        (11, 14, 20, (45, 21, 20, 35)),  # Skyline pink dawn
        (13, 1,  17, (40, 41, 46, 38)),  # Deep cobalt Alps
        (7,  12, 11, (45, 2,  33, 34)),  # Dusk boulevards
        (8,  16, 7,  (10, 33, 35, 36)),  # Azure coast
        (14, 5,  12, (44, 15, 39, 37)),  # Sunset mesa
        (16, 10, 8,  (45, 26, 21, 38)),  # Midnight city return
        (15, 21, 17, (43, 40, 46, 35)),  # Crisp morning sprint
        (11, 11, 12, (21, 33, 34, 36)),  # Grand finale sunset!
    ]

    course_defs = [
        ("AFRICA",  "ARCADE 6 STG",  0, 50, 32, 0,  africa_stages),
        ("ASIA",    "ARCADE 10 STG", 0, 50, 32, 6,  asia_stages),
        ("AMERICA", "ARCADE 14 STG", 1, 50, 32, 16, america_stages),
        ("EUROPE",  "ARCADE 18 STG", 1, 50, 32, 26, europe_stages),
    ]
    courses = []
    for name, sub, crowd, t_init, t_bon, sp_base, st_list in course_defs:
        themes, slots, segs, pats = [], [], [], []
        for si, (bg, sky, bm_i, sl) in enumerate(st_list):
            g1, g2, r1, r2, cb = bm_st[bm_i]
            themes.append((bg, sky, g1, g2, r1, r2, cb))
            slots.append(sl)
            q = quant_spline_8segs(sp_base + si, si)
            for sg, pt in q:
                segs.append(sg)
                pats.append(pt)
        courses.append(shocourse.make_course(name, sub, len(st_list), crowd, t_init, t_bon, themes, slots, segs, pats))

    return shocourse.pack_shc("ARCADE 48 STAGE", courses, flags=(shocourse.FLAG_PER_STAGE | shocourse.FLAG_ARCADE_2MB))


def main() -> None:
    OUT_BIN.mkdir(parents=True, exist_ok=True)
    OUT_PREV.mkdir(parents=True, exist_ok=True)
    font = load_font(10)

    with zipfile.ZipFile(ZIP_PATH) as zf:
        main_rom = interleave_be(zf.read("epr-10886.133"), zf.read("epr-10884.118")) + interleave_be(
            zf.read("epr-10887.132"), zf.read("epr-10885.117")
        )
        sub_rom = interleave_be(zf.read("epr-10792.76"), zf.read("epr-10790.58")) + interleave_be(
            zf.read("epr-10793.75"), zf.read("epr-10791.57")
        )
        spr_hi = zf.read("mpr-10798.16") + zf.read("mpr-10799.14") + zf.read("mpr-10800.12") + zf.read("mpr-10801.10")
        spr_lo = zf.read("mpr-10794.8") + zf.read("mpr-10795.6") + zf.read("mpr-10796.4") + zf.read("mpr-10797.2")
        spr_pals = [[sega15_to_rgb8(w) for w in struct.unpack_from(">16H", main_rom, 0x00D7F0 + i * 32)] for i in range(132)]

        hor_bin, hor_meta = build_new_horizons(main_rom, zf, font)
        bike_bin, bike_meta = build_bikes(main_rom, spr_hi, spr_lo, spr_pals, font)
        spr_bin, spr_meta = build_new_roadside_sprites(main_rom, spr_hi, spr_lo, spr_pals, font)
        logo_bin = build_logo(main_rom, spr_hi, spr_lo, spr_pals, font)
        sky_bin, sky_meta = build_new_skies(main_rom, font)
        pcm_dat, pcm_dir, pcm_meta = build_pcm_bank(zf)
        arcade_shc = build_arcade_shc(main_rom, sub_rom)

    # Validate ARCADE.SHC with --arcade-2mb rules
    errs, warns = shocourse.validate_shc(arcade_shc, arcade_2mb=True)
    if errs:
        raise RuntimeError(f"ARCADE.SHC validation failed: {errs}")

    (OUT_BIN / "horizons_ext.bin").write_bytes(hor_bin)
    (OUT_BIN / "horizons_ext.json").write_text(json.dumps(hor_meta, indent=2))
    (OUT_BIN / "bikes_ext.bin").write_bytes(bike_bin)
    (OUT_BIN / "bikes_ext.json").write_text(json.dumps(bike_meta, indent=2))
    (OUT_BIN / "sprites_ext.bin").write_bytes(spr_bin)
    (OUT_BIN / "sprites_ext.json").write_text(json.dumps(spr_meta, indent=2))
    (OUT_BIN / "logo_arcade.bin").write_bytes(logo_bin)
    (OUT_BIN / "skies_ext.bin").write_bytes(sky_bin)
    (OUT_BIN / "SHOPCM.DAT").write_bytes(pcm_dat)
    (OUT_BIN / "SHOPCM.DIR").write_bytes(pcm_dir)
    (OUT_BIN / "ARCADE.SHC").write_bytes(arcade_shc)

    # Pack 3 ready-to-load 2 MB+ runtime bundles:
    #   SHOEXTLO.DAT ($0a5200): PCM dir/dat + 8 horizons + 14 skies + 7 player + 8 crash + 9x25 rival tables
    #   SHOEXTHI.DAT ($1a3000): 20 new 25-scale roadside sprite chunks
    #   SHOLOGO.DAT  (Boot Menu BSS): 288x56 chrome SUPER HANG-ON logo
    lo = bytearray(64)  # 64 B "SH2L" header
    def pad2(b: bytearray) -> None:
        if len(b) & 1: b.append(0)
    pcm_dir_off = len(lo); lo.extend(pcm_dir); pad2(lo)
    pcm_dat_off = len(lo); lo.extend(pcm_dat); pad2(lo)
    hor_data_base = len(lo); lo.extend(hor_bin); pad2(lo)
    sky_data_base = len(lo); lo.extend(sky_bin); pad2(lo)
    bike_data_base = len(lo); lo.extend(bike_bin); pad2(lo)

    hor_tbl_off = len(lo)
    for hm in hor_meta:
        lo.extend(struct.pack(">I", hor_data_base + hm["offset"]))
    sky_tbl_off = len(lo)
    for k in range(14):
        rel = struct.unpack_from(">I", sky_bin, k * 4)[0]
        lo.extend(struct.pack(">I", sky_data_base + rel))
    ply_tbl_off = len(lo)
    for pm in bike_meta["player"]:
        lo.extend(struct.pack(">hhI", pm["x"], pm["y"], bike_data_base + pm["offset"]))
    cr_tbl_off = len(lo)
    for cm in bike_meta["crash"]:
        lo.extend(struct.pack(">hhI", cm["x"], cm["y"], bike_data_base + cm["offset"]))
    r1_tbl_off = len(lo)
    for sc in bike_meta["rivals"][0]["scales"]:
        lo.extend(struct.pack(">I", bike_data_base + sc["offset"]))
    r8_tbl_off = len(lo)
    for r_i in range(1, 9):
        for sc in bike_meta["rivals"][r_i]["scales"]:
            lo.extend(struct.pack(">I", bike_data_base + sc["offset"]))
    total_lo = len(lo)
    struct.pack_into(
        ">4sHHIIIIIIIIIIIII", lo, 0,
        b"SH2L", 1, len(pcm_meta),
        pcm_dir_off, pcm_dat_off,
        hor_tbl_off, sky_tbl_off,
        ply_tbl_off, cr_tbl_off,
        r1_tbl_off, r8_tbl_off,
        8, 14, 7, 8, total_lo,
    )

    hi = bytearray(8 + len(spr_meta) * 8)
    struct.pack_into(">4sHH", hi, 0, b"SH2H", len(spr_meta), 0)
    data_start_hi = len(hi)
    for idx, sm in enumerate(spr_meta):
        struct.pack_into(">HHI", hi, 8 + idx * 8, sm["slot"], 0, data_start_hi + sm["offset"])
    hi.extend(spr_bin)
    pad2(hi)

    (OUT_BIN / "SHOEXTLO.DAT").write_bytes(lo)
    (OUT_BIN / "SHOEXTHI.DAT").write_bytes(hi)
    (OUT_BIN / "SHOLOGO.DAT").write_bytes(logo_bin)

    import build_arcade_music  # noqa: E402
    mus_data, mus_meta = build_arcade_music.compile_shomus(ZIP_PATH, OUT_BIN / "SHOMUS.DAT", preview=False)

    ext_total = len(hor_bin) + len(bike_bin) + len(spr_bin) + len(logo_bin) + len(sky_bin) + len(pcm_dat) + len(pcm_dir) + len(mus_data)
    preshift_est = bike_meta["preshift_2mb_est_bytes"]
    max_raw_rival = max(sc["size"] for rv in bike_meta["rivals"] for sc in rv["scales"])
    manifest = {
        "horizons_ext_bytes": len(hor_bin),
        "bikes_ext_bytes": len(bike_bin),
        "sprites_ext_bytes": len(spr_bin),
        "logo_arcade_bytes": len(logo_bin),
        "skies_ext_bytes": len(sky_bin),
        "shopcm_dat_bytes": len(pcm_dat),
        "shopcm_dir_bytes": len(pcm_dir),
        "shomus_dat_bytes": len(mus_data),
        "arcade_shc_bytes": len(arcade_shc),
        "arcade_shc_warnings": len(warns),
        "ext_assets_total_bytes": ext_total,
        "preshift_2mb_est_bytes": preshift_est,
        "max_raw_rival_bytes": max_raw_rival,
        "upper_1mb_total_bytes": ext_total + preshift_est,
        "upper_1mb_limit_bytes": 1024 * 1024,
        "pcm_samples": pcm_meta,
        "music": mus_meta,
        "skies": sky_meta,
    }
    (OUT_BIN / "manifest.json").write_text(json.dumps(manifest, indent=2))

    print("Built 2 MB+ Arcade Edition assets:")
    print(f"  horizons_ext.bin : {len(hor_bin):7,d} B (8 new horizons BG 9..16; budget <= 65,536)")
    print(f"  bikes_ext.bin    : {len(bike_bin):7,d} B (7 player + 8 crash + 4 full-size rival liveries x25; max raw={max_raw_rival} B)")
    print(f"  sprites_ext.bin  : {len(spr_bin):7,d} B (20 new 25-scale sprites; budget <= 256,000)")
    print(f"  logo_arcade.bin  : {len(logo_bin):7,d} B (288x56 4-plane chrome logo)")
    print(f"  skies_ext.bin    : {len(sky_bin):7,d} B (14 new Timer-B skies SKY 10..23)")
    print(f"  SHOPCM.DAT/.DIR  : {len(pcm_dat):7,d} / {len(pcm_dir):d} B (9 balanced SFX @ 12,517 Hz)")
    print(f"  SHOMUS.DAT       : {len(mus_data):7,d} B (7 arcade songs + 8 FM + 8 SegaPCM drums)")
    print(f"  ARCADE.SHC       : {len(arcade_shc):7,d} B (48 stages, warnings={len(warns)})")
    print(f"  Ext assets total : {ext_total:7,d} B ({ext_total/1024:.1f} KB)")
    print(f"  2MB preshift est : {preshift_est:7,d} B ({preshift_est/1024:.1f} KB; budget <= 688 KB @ $100000..$1ac000)")
    print(f"  SHOEXTLO.DAT     : {len(lo):7,d} B ($0a5200..${0x0a5200+len(lo):06x}; limit <= $0ce000)")
    print(f"  SHOEXTHI.DAT     : {len(hi):7,d} B ($1ac000..${0x1ac000+len(hi):06x}; limit <= $1e0000)")
    print(f"  SHOMUS.DAT addr  : {len(mus_data):7,d} B ($1e0000..${0x1e0000+len(mus_data):06x}; limit <= $1f4000)")
    print(f"  SHOLOGO.DAT      : {len(logo_bin):7,d} B (Boot Menu BSS)")

    assert len(hor_bin) <= 65536, f"horizons_ext too big: {len(hor_bin)}"
    assert len(spr_bin) <= 256000, f"sprites_ext too big: {len(spr_bin)}"
    assert len(pcm_dat) <= 44000, f"SHOPCM.DAT too big: {len(pcm_dat)}"
    assert max_raw_rival < 2048, f"max raw rival too big for SCRATCH_FLIP (2048 B): {max_raw_rival}"
    assert 0x0A5200 + len(lo) <= 0x0CE000, f"SHOEXTLO.DAT overflows $0ce000: ${0x0a5200+len(lo):06x}"
    assert 0x1AC000 + len(hi) <= 0x1E0000, f"SHOEXTHI.DAT overflows $1e0000: ${0x1ac000+len(hi):06x}"
    assert 0x1E0000 + len(mus_data) <= 0x1F4000, f"SHOMUS.DAT overflows $1f4000: ${0x1e0000+len(mus_data):06x}"
    assert preshift_est <= 688 * 1024, f"preshift_est too big for $100000..$1ac000: {preshift_est}"


if __name__ == "__main__":
    main()
