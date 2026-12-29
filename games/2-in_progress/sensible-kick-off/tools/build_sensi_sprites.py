#!/usr/bin/env python3
"""Build FILES/SKOSPR.SPR: pre-baked Sensible Soccer Team B outfield, GK, and 3D goal overlay.

Format matches KO2STE.STE exact 256-byte sprite slot layout:
  +0  y_skip.w        (0..15 leading transparent rows)
  +2  trimmed_h.w     (0..16 active height)
  +4  flags.w         (bit0=P0, bit1=P1, bit2=P2 non-empty)
  +6  max_1col_skew.w (0..15 max skew that still fits inside 16px = 1 column)
  +8  16 x (P0.w, P1.w, P2.w, MASK.w)  (128 bytes used; padded to 256 bytes)

Color mapping into KO2's 8-color sprite palette (P3 = 1 -> hardware indices 8..15):
  0 -> transparent (MASK=0)
  8 -> Sensible warm skin (#E95 / STE $07ca) — P0=0,P1=0,P2=0,MASK=1!
  9 -> Black hair/boots/eyes/outline ($0000)
 10 -> Team B secondary / shorts (dynamic KO2 kit color -$4f54(a4)!)
 11 -> White socks / trim / eyes / ball ($0766)
 13 -> Team B primary / shirt (dynamic KO2 kit color -$4eca(a4)!)
 15 -> Dark drop shadow ($0030)

Slot table (contiguous 168 slots x 256B = 43,008 bytes @ $18A000..$1947FF):
  Bank B (slots 0..85, Team B primary=13 / secondary=10):
    0..23  : Outfield run/stand (8 dirs x 3 frames)
    24..31 : Outfield slide tackle (8 dirs)
    32..39 : Outfield diving header / kick (8 dirs)
    40..47 : Outfield throw-in (8 dirs)
    48..49 : Outfield celebrate / fallen (2 frames)
    50..73 : Goalkeeper run/stand (8 dirs x 3 frames)
    74..81 : Goalkeeper dive poses (8 frames)
    82..85 : North Sensi 3D Goal crossbar/top-net overlay (4 x 16px wide tiles, 64x16)
  Bank A (slots 86..167, Team A primary=14 / secondary=12):
    86..167 : Team A mirror of slots 0..81
"""
from __future__ import annotations

import struct
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SENSI_D2 = ROOT.parents[2] / "games" / "4-released" / "sensible-player-manager" / "work" / "extracted" / "disk2"
OUT_FILES = ROOT / "build" / "game" / "FILES"
WORK = ROOT / "work"

# Exact verified (row, col) cell coords for 8 compass dirs:
# 0=N, 1=NE, 2=E, 3=SE, 4=S, 5=SW, 6=W, 7=NW
DIR_CELLS = [
    [(0, 0), (0, 1), (0, 2)],     # 0 N
    [(1, 6), (1, 7), (1, 8)],     # 1 NE
    [(0, 6), (0, 7), (0, 8)],     # 2 E
    [(1, 3), (1, 4), (1, 5)],     # 3 SE
    [(0, 3), (0, 4), (0, 5)],     # 4 S
    [(1, 0), (1, 1), (1, 2)],     # 5 SW
    [(0, 9), (0, 10), (0, 11)],   # 6 W
    [(1, 9), (1, 10), (1, 11)],   # 7 NW
]

# Slide tackle (8 dirs) from row 1 c14..19 + row 0 c14..15 / row 2 c07..10
SLIDE_CELLS = [
    (1, 13),  # 0 N (lunge up / tumble)
    (1, 18),  # 1 NE
    (1, 14),  # 2 E
    (1, 16),  # 3 SE
    (0, 13),  # 4 S (lunge down)
    (1, 17),  # 5 SW
    (1, 15),  # 6 W
    (1, 19),  # 7 NW
]

# Diving header / airborne kick (8 dirs) from row 0 c14..19 + row 2 c07..10
HEADER_CELLS = [
    (1, 12),  # 0 N
    (0, 18),  # 1 NE
    (0, 14),  # 2 E
    (0, 16),  # 3 SE
    (0, 12),  # 4 S
    (0, 17),  # 5 SW
    (0, 15),  # 6 W
    (0, 19),  # 7 NW
]

# Throw-in frames with ball overhead (8 dirs) — pixel Y-range auto-centered from 24px band
THROW_CELLS = [
    (2, 4),   # 0 N
    (9, 4),   # 1 NE
    (5, 4),   # 2 E
    (11, 4),  # 3 SE
    (3, 4),   # 4 S
    (12, 4),  # 5 SW
    (6, 4),   # 6 W
    (8, 4),   # 7 NW
]

CELEB_CELLS = [(1, 12), (1, 13)]

# Goalkeeper dive poses from TEAMG2.CJC row 5 (dive right) & row 6/7 (dive left)
GK_DIVE_CELLS = [
    (5, 0), (5, 2), (5, 4), (5, 6),  # diving right progression + catch ball
    (6, 0), (6, 2), (6, 4), (6, 6),  # diving left progression + catch ball (row 6..7 band)
]


def decode_ilbm_pixels(buf: bytes):
    pos = 12
    w = h = npl = comp = 0
    cmap = []
    body = b""
    while pos + 8 <= len(buf):
        cid = buf[pos : pos + 4]
        csz = struct.unpack(">I", buf[pos + 4 : pos + 8])[0]
        cd = buf[pos + 8 : pos + 8 + csz]
        if cid == b"BMHD":
            w, h, _x, _y, npl, _m, comp = struct.unpack(">HHhhBBB", cd[:11])
        elif cid == b"CMAP":
            cmap = [(cd[i], cd[i + 1], cd[i + 2]) for i in range(0, csz, 3)]
        elif cid == b"BODY":
            body = cd
        pos += 8 + ((csz + 1) & ~1)
    if comp == 1:
        r = bytearray()
        i = 0
        while i < len(body):
            n = body[i]
            i += 1
            if n < 128:
                r.extend(body[i : i + n + 1])
                i += n + 1
            elif n > 128:
                r.extend(bytes([body[i]]) * (257 - n))
                i += 1
        body = bytes(r)
    rb = ((w + 15) // 16) * 2
    pix = [[0] * w for _ in range(h)]
    for y in range(h):
        base = y * npl * rb
        for x in range(w):
            bi = x >> 3
            bit = 7 - (x & 7)
            v = 0
            for p in range(npl):
                if (body[base + p * rb + bi] >> bit) & 1:
                    v |= 1 << p
            pix[y][x] = v
    return w, h, cmap, pix


def remap_pixel(v: int, is_gk: bool, team_a: bool = False) -> int:
    """Map Sensi CJC color index (0..15) -> KO2 3bpp sprite index (0..7, representing 8..15), or -1 for transparent."""
    if v == 0:
        return -1
    if v in (4, 5, 6):         # warm skin / shaded skin
        return 0               # hardware index 8 (dedicated warm peach skin!)
    if v in (3, 9, 12, 13):    # black boots/eyes + hair -> crisp dark hair/outline (index 9)
        return 1               # hardware index 9 ($0000)
    if v in (1, 2):            # white trim / eye / ball
        return 3               # hardware index 11 ($0766)
    if v == 8:                 # drop shadow
        return 7               # hardware index 15 ($0030)
    pri = 6 if team_a else 5   # Team A hw 14 / Team B hw 13
    sec = 4 if team_a else 2   # Team A hw 12 / Team B hw 10
    if is_gk:
        if v == 14:            # GK jersey green -> team secondary (contrasts with outfield!)
            return sec
        return 3               # GK yellow/trim -> white
    # Outfield player: shirt stripes a/b (10/11), shorts e (14), socks f (15)
    if v == 10:                # shirt primary
        return pri
    if v == 11:                # shirt stripe / trim -> team secondary (shorts color!)
        return sec
    if v == 14:                # shorts
        return sec
    if v == 15:                # socks
        return 3               # hardware index 11 (white socks!)
    return 1


def extract_cell(pix: list[list[int]], row: int, col: int, is_gk: bool, team_a: bool = False) -> list[list[int]]:
    out = []
    for py in range(16):
        src_r = pix[row * 16 + py]
        out.append([remap_pixel(src_r[col * 16 + px], is_gk, team_a) for px in range(16)])
    return out


def extract_band_centered(pix: list[list[int]], y0: int, y1: int, col: int, is_gk: bool, team_a: bool = False) -> list[list[int]]:
    """Extract a 16x16 sprite by finding the active vertical blob inside rows [y0, y1) of column col."""
    h = len(pix)
    y0 = max(0, y0)
    y1 = min(h, y1)
    # Find largest contiguous vertical run of non-empty rows (ignores neighboring cell specks)
    active = [any(pix[y][col * 16 + px] != 0 for px in range(16)) for y in range(y0, y1)]
    best = (0, 0)
    cur_s = None
    for i, a in enumerate(active):
        if a and cur_s is None:
            cur_s = i
        elif not a and cur_s is not None:
            if i - cur_s > best[1] - best[0]:
                best = (cur_s, i)
            cur_s = None
    if cur_s is not None and len(active) - cur_s > best[1] - best[0]:
        best = (cur_s, len(active))
    mid = y0 + (best[0] + best[1]) // 2
    sy = max(0, min(h - 16, mid - 8))
    out = []
    for py in range(16):
        src_r = pix[sy + py]
        out.append([remap_pixel(src_r[col * 16 + px], is_gk, team_a) for px in range(16)])
    return out


def bake_sprite(grid: list[list[int]]) -> tuple[bytes, list[list[int]]]:
    """Pack a 16x16 grid of (-1=transp, 0..7=color index 8..15) into a 256B KO2STE slot."""
    y_skip = 0
    for y in range(16):
        if any(c >= 0 for c in grid[y]):
            break
        y_skip += 1
    if y_skip == 16:
        return b"\x00" * 256, grid

    rows = bytearray()
    mask_or = 0
    flags = 0
    trimmed_h = 0
    for idx in range(16):
        y = y_skip + idx
        if y >= 16:
            rows.extend(b"\x00" * 8)
            continue
        p0 = p1 = p2 = m = 0
        for x in range(16):
            c = grid[y][x]
            if c >= 0:
                bit = 15 - x
                m |= 1 << bit
                if c & 1:
                    p0 |= 1 << bit
                if c & 2:
                    p1 |= 1 << bit
                if c & 4:
                    p2 |= 1 << bit
        if p0:
            flags |= 1
        if p1:
            flags |= 2
        if p2:
            flags |= 4
        if m:
            trimmed_h = idx + 1
            mask_or |= m
        rows.extend(struct.pack(">HHHH", p0, p1, p2, m))

    # Trailing zeros of mask_or = max_1col_skew
    tz = 0
    if mask_or:
        while ((mask_or >> tz) & 1) == 0:
            tz += 1

    hdr = struct.pack(">HHHH", y_skip, trimmed_h, flags, tz)
    slot = hdr + bytes(rows)
    assert len(slot) == 136
    return slot + b"\x00" * (256 - len(slot)), grid


def make_goal_overlay_tiles() -> list[list[list[int]]]:
    """Build 4 x 16x16 tiles covering the 64x16 North Sensi 3D goal crossbar + top net.

    Uses index 3 (white bar, hw 11) and index 1 (dark bar outline, hw 9).
    Goal spans X=424..488 (64px) -> 4 tiles x 16px, Y=340..355 (16px).
    """
    tiles = []
    for t in range(4):
        g = [[-1] * 16 for _ in range(16)]
        # Top white crossbar (rows 0..2) with dark lower edge (row 3)
        for x in range(16):
            g[0][x] = 3
            g[1][x] = 3
            g[2][x] = 1
            # Subtle top net strands extending down (rows 3..9)
            if x % 4 == 0:
                for y in range(3, 9):
                    g[y][x] = 3 if (y & 1) == 0 else 1
            elif x % 4 == 2:
                g[4][x] = 1
                g[6][x] = 1
        # Left & right corner post caps
        if t == 0:
            for y in range(12):
                g[y][0] = 3
                g[y][1] = 3
        if t == 3:
            for y in range(12):
                g[y][14] = 3
                g[y][15] = 3
        tiles.append(g)
    return tiles


def build_team_grids(out_pix: list[list[int]], gk_pix: list[list[int]], team_a: bool) -> list[tuple[str, list[list[int]]]]:
    grids: list[tuple[str, list[list[int]]]] = []
    # 0..23: outfield run (8 dirs x 3 frames)
    for d in range(8):
        for f in range(3):
            r, c = DIR_CELLS[d][f]
            grids.append((f"R{d}.{f}", extract_cell(out_pix, r, c, False, team_a)))
    # 24..31: outfield slide
    for d in range(8):
        r, c = SLIDE_CELLS[d]
        grids.append((f"SL{d}", extract_cell(out_pix, r, c, False, team_a)))
    # 32..39: outfield diving header (strictly crop stray bottom pixel from HD2)
    for d in range(8):
        r, c = HEADER_CELLS[d]
        g = extract_cell(out_pix, r, c, False, team_a)
        if d == 2:
            g[15] = [-1] * 16
            g[14] = [-1] * 16
        grids.append((f"HD{d}", g))
    # 40..47: outfield throw-in (auto-centered across multi-row band!)
    for d in range(8):
        r, c = THROW_CELLS[d]
        grids.append((f"TH{d}", extract_band_centered(out_pix, r * 16 - 4, (r + 2) * 16, c, False, team_a)))
    # 48..49: celebrate / fallen
    for i, (r, c) in enumerate(CELEB_CELLS):
        grids.append((f"CE{i}", extract_cell(out_pix, r, c, False, team_a)))
    # 50..73: GK run (8 dirs x 3 frames)
    for d in range(8):
        for f in range(3):
            r, c = DIR_CELLS[d][f]
            grids.append((f"G{d}.{f}", extract_cell(gk_pix, r, c, True, team_a)))
    # 74..81: GK dives (auto-centered across 2-row band!)
    for i, (r, c) in enumerate(GK_DIVE_CELLS):
        grids.append((f"GD{i}", extract_band_centered(gk_pix, r * 16 - 2, (r + 2) * 16, c, True, team_a)))
    assert len(grids) == 82
    return grids


def main() -> None:
    OUT_FILES.mkdir(parents=True, exist_ok=True)
    WORK.mkdir(parents=True, exist_ok=True)
    _, _, _, out_pix = decode_ilbm_pixels((SENSI_D2 / "TEAM1MK2.CJC").read_bytes())
    _, _, _, gk_pix = decode_ilbm_pixels((SENSI_D2 / "TEAMG2.CJC").read_bytes())

    # Bank B (slots 0..85): Team B palette (hw 13/10) + North Goal crossbar overlay (82..85)
    grids_b = build_team_grids(out_pix, gk_pix, team_a=False)
    for i, g in enumerate(make_goal_overlay_tiles()):
        grids_b.append((f"GL{i}", g))
    assert len(grids_b) == 86

    # Bank A (slots 86..167): Team A palette (hw 14/12), contiguous!
    grids_a = build_team_grids(out_pix, gk_pix, team_a=True)
    assert len(grids_a) == 82

    blob = bytearray()
    for _lbl, g in grids_b:
        slot, _ = bake_sprite(g)
        blob.extend(slot)
    for _lbl, g in grids_a:
        slot, _ = bake_sprite(g)
        blob.extend(slot)
    assert len(blob) == 168 * 256
    (OUT_FILES / "SKOSPR.SPR").write_bytes(blob)

    # Render preview sheet using live KO2 palette (yellow/black Team B + warm peach skin #ee9955!)
    grids = grids_b
    preview_pal = {
        0: (0xEE, 0x99, 0x55),  # hw 8: Sensible warm skin
        1: (0x00, 0x00, 0x00),  # hw 9: black hair/boots/eyes
        2: (0x22, 0x22, 0xEE),  # hw 10: Team B secondary (blue shorts!)
        3: (0xEE, 0xEE, 0xEE),  # hw 11: white socks/trim/ball
        4: (0xFF, 0xFF, 0xFF),  # hw 12: Team A secondary
        5: (0xEE, 0xCC, 0x00),  # hw 13: Team B primary (yellow shirt!)
        6: (0xEE, 0x22, 0x22),  # hw 14: Team A primary
        7: (0x00, 0x44, 0x00),  # hw 15: dark shadow
    }
    cols = 12
    rows = (len(grids) + cols - 1) // cols
    cell = 16 * 3
    img = Image.new("RGB", (cols * cell, rows * (cell + 14)), (0x33, 0x66, 0x00))
    dr = ImageDraw.Draw(img)
    for i, (lbl, g) in enumerate(grids):
        gx = (i % cols) * cell
        gy = (i // cols) * (cell + 14) + 12
        for y in range(16):
            for x in range(16):
                c = g[y][x]
                if c >= 0:
                    dr.rectangle([gx + x * 3, gy + y * 3, gx + x * 3 + 2, gy + y * 3 + 2], fill=preview_pal[c])
        dr.text((gx + 2, gy - 11), lbl, fill=(255, 255, 0))
    img.save(WORK / "preview_sensi_sprites.png")
    print(f"Built SKOSPR.SPR: {len(blob)} bytes (Bank B {len(grids_b)} + Bank A {len(grids_a)} contiguous sprites @ $18A000)")


if __name__ == "__main__":
    main()
