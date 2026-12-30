#!/usr/bin/env python3
"""Read-only extractor & contact-sheet generator for MAME Super Hang-On (shangon.zip).

Outputs (all under git-ignored work/ref/arcade/):
  bikes_sheet.png         ST current player bikes vs arcade player/crash/rival bikes
  sprites_arcade.png      All 62 unique arcade roadside/object sprites (native RGB)
  sprites_st.png          All 62 unique arcade roadside/object sprites (ST fixed palette)
  horizons_arcade.png     All unique arcade horizons decoded from tile ROMs + tilemaps
  horizons_existing_st.png ST's existing 9 horizons from SHOGRAFX.DAT
  biomes_24.png           All 24 arcade stage biomes (sky gradient + road/curb/ground)
  pcm/*.wav               All Sega PCM SFX, engine loops, passing swoosh, and drums
  pcm_catalog.json        PCM sample inventory (bank, offsets, size, Hz, duration)
  catalog.json            Compact machine-readable asset summary
"""
from __future__ import annotations

import json
import struct
import wave
import zipfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
ZIP_PATH = ROOT / "alt" / "mame" / "shangon.zip"
GAM_PATH = ROOT / "build" / "game" / "FILES" / "HANGON.GAM"
SHODIR_PATH = ROOT / "build" / "game" / "FILES" / "SHOGRAFX.DIR"
SHODAT_PATH = ROOT / "build" / "game" / "FILES" / "SHOGRAFX.DAT"
OUT_DIR = ROOT / "work" / "ref" / "arcade"
PCM_DIR = OUT_DIR / "pcm"

GAM_BASE = 0x900
BG_NAMES = ("AFR2", "ASIA", "DSRT", "HILL", "HIL2", "MOUN", "NY1", "PARS", "SEAS")
COURSE_INFO = (("AFRICA", 0, 6), ("ASIA", 6, 10), ("AMERICA", 16, 14), ("EUROPE", 30, 18))

# Atari ST fixed sprite palette from patches/editor.s fixed_ui_pal + color 0 black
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


def st9_to_rgb8(w: int) -> tuple[int, int, int]:
    r = ((w >> 8) & 7) * 255 // 7
    g = ((w >> 4) & 7) * 255 // 7
    b = (w & 7) * 255 // 7
    return (r, g, b)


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


ST_SPR_PAL_RGB = {idx: st9_to_rgb8(val) for idx, val in ST_SPR_PAL_9BIT.items()}
ST_SPR_PAL_LIST = list(ST_SPR_PAL_RGB.items())


def nearest_st_spr_rgb(rgb: tuple[int, int, int]) -> tuple[int, int, int]:
    r0, g0, b0 = rgb
    best_rgb = (0, 0, 0)
    best_d = 1 << 30
    for _, (r1, g1, b1) in ST_SPR_PAL_LIST:
        dr, dg, db = r0 - r1, g0 - g1, b0 - b1
        # Redmean-ish weighting for perceptual fidelity
        d = 2 * dr * dr + 4 * dg * dg + 3 * db * db
        if d < best_d:
            best_d = d
            best_rgb = (r1, g1, b1)
    return best_rgb


def interleave_be(hi: bytes, lo: bytes) -> bytes:
    out = bytearray(len(hi) + len(lo))
    out[0::2] = hi
    out[1::2] = lo
    return bytes(out)


def load_font(size: int = 11):
    try:
        return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", size)
    except OSError:
        return ImageFont.load_default()


def decode_arcade_sprite(main_rom: bytes, spr_hi: bytes, spr_lo: bytes, addr: int) -> tuple[int, int, list[list[int]], int, int]:
    h, w, sz, rom = struct.unpack_from(">HHHI", main_rom, addr)
    off = rom & 0x7FFFF
    grid: list[list[int]] = []
    for r in range(h):
        row = []
        base = off + r * w
        for c in range(w):
            idx = base + c
            if idx < len(spr_hi):
                bh = spr_hi[idx]
                bl = spr_lo[idx]
            else:
                bh = bl = 0xFF
            row.extend((bh >> 4, bh & 0xF, bl >> 4, bl & 0xF))
        grid.append(row)
    return w * 4, h, grid, off, sz


def render_grid(grid: list[list[int]], pal_rgb: list[tuple[int, int, int]], quantize_st: bool = False, bg=(40, 44, 58, 255)) -> Image.Image:
    h = len(grid)
    w = len(grid[0]) if h else 1
    img = Image.new("RGBA", (w, h), bg)
    px = img.load()
    qcache: dict[int, tuple[int, int, int, int]] = {}
    for y, row in enumerate(grid):
        for x, ci in enumerate(row):
            if ci in (0, 15):
                continue
            if ci not in qcache:
                rgb = pal_rgb[ci] if ci < len(pal_rgb) else (255, 0, 255)
                if quantize_st:
                    rgb = nearest_st_spr_rgb(rgb)
                qcache[ci] = (rgb[0], rgb[1], rgb[2], 255)
            px[x, y] = qcache[ci]
    return img


def decode_st_sprite(gam: bytes, ptr: int) -> tuple[int, int, list[list[int]], Image.Image]:
    off = ptr - GAM_BASE
    w_cols, h = struct.unpack_from(">HH", gam, off)
    w = w_cols * 8
    grid = [[-1] * w for _ in range(h)]
    pos = off + 4
    for c in range(w_cols):
        for r in range(h):
            m, p0, p1, p2, p3 = gam[pos : pos + 5]
            pos += 5
            for bit in range(7, -1, -1):
                if not ((m >> bit) & 1):
                    col = ((p0 >> bit) & 1) | (((p1 >> bit) & 1) << 1) | (((p2 >> bit) & 1) << 2) | (((p3 >> bit) & 1) << 3)
                    grid[r][c * 8 + (7 - bit)] = col
    img = Image.new("RGBA", (w, h), (40, 44, 58, 255))
    px = img.load()
    for y in range(h):
        for x in range(w):
            ci = grid[y][x]
            if ci >= 0:
                rgb = ST_SPR_PAL_RGB.get(ci, (255, 0, 255))
                px[x, y] = (rgb[0], rgb[1], rgb[2], 255)
    return w, h, grid, img


def parse_spr_pal_map(main_rom: bytes) -> dict[int, list[int]]:
    """Map sprite table index (0..89 in $11a6a) -> sorted list of palette IDs from $13f04."""
    ptrs = [struct.unpack_from(">I", main_rom, 0x13F04 + i * 4)[0] for i in range(166)]
    pals: dict[int, list[int]] = {}
    counts: dict[int, dict[int, int]] = {}
    for p in ptrs:
        q = p + 2  # skip pattern header word (e.g. $8888 / $aaaa)
        while q + 6 <= len(main_rom):
            code = struct.unpack_from(">H", main_rom, q)[0]
            if code == 0xFFFF:
                break
            if code in (0x8888, 0xAAAA):
                q += 2
                continue
            _, _, _, sid, pid = struct.unpack_from(">BBhBB", main_rom, q)
            if sid < 90 and pid < 132:
                counts.setdefault(sid, {})
                counts[sid][pid] = counts[sid].get(pid, 0) + 1
            q += 6
    for sid, cdict in counts.items():
        pals[sid] = [k for k, _ in sorted(cdict.items(), key=lambda kv: (-kv[1], kv[0]))]
    return pals


def build_bikes_sheet(main_rom: bytes, spr_hi: bytes, spr_lo: bytes, spr_pals: list[list[tuple[int, int, int]]], gam: bytes, font) -> dict:
    # Check ST player bike table 0 ($1ba68, 7 frames)
    st_ptrs = [struct.unpack_from(">hhI", gam, 0x1BA68 - GAM_BASE + i * 8)[2] for i in range(7)]
    st_items = []
    for i, ptr in enumerate(st_ptrs):
        w, h, _, img = decode_st_sprite(gam, ptr)
        st_items.append((f"ST P[{i}] {w}x{h} ${ptr:05x}", img))

    # Arcade player bike ($0ccf0, 26 ptrs -> 16 unique)
    pb_seen = set()
    pb_items = []
    for i in range(26):
        p = struct.unpack_from(">I", main_rom, 0x0CCF0 + i * 4)[0]
        if p in pb_seen:
            continue
        pb_seen.add(p)
        w, h, grid, _, _ = decode_arcade_sprite(main_rom, spr_hi, spr_lo, p)
        im_arc = render_grid(grid, spr_pals[0], quantize_st=False)
        im_st = render_grid(grid, spr_pals[0], quantize_st=True)
        pb_items.append((i, p, w, h, im_arc, im_st))

    # Arcade crash/tumble ($0ccc8, 8 frames)
    cr_items = []
    for i in range(8):
        p = struct.unpack_from(">I", main_rom, 0x0CCC8 + i * 4)[0]
        w, h, grid, _, _ = decode_arcade_sprite(main_rom, spr_hi, spr_lo, p)
        im_arc = render_grid(grid, spr_pals[0], quantize_st=False)
        im_st = render_grid(grid, spr_pals[0], quantize_st=True)
        cr_items.append((i, p, w, h, im_arc, im_st))

    # Arcade rival / special ($0bfd0, entries 0..7 + unique liveries using spr_pals[0, 4, 8])
    rv_seen = set()
    rv_items = []
    for i in range(25):
        p = struct.unpack_from(">I", main_rom, 0x0BFD0 + i * 4)[0]
        if p in rv_seen:
            continue
        rv_seen.add(p)
        w, h, grid, _, _ = decode_arcade_sprite(main_rom, spr_hi, spr_lo, p)
        # Show rival bike frames with pal 0, plus livery previews for idx 0..5
        pal = spr_pals[0] if i >= 8 else spr_pals[[0, 4, 8, 12, 16, 20][i % 6]]
        im_arc = render_grid(grid, pal, quantize_st=False)
        im_st = render_grid(grid, pal, quantize_st=True)
        rv_items.append((i, p, w, h, im_arc, im_st))

    # Also test pal 0..15 for player bike upright ($11c86) to spot rival liveries!
    up_w, up_h, up_grid, _, _ = decode_arcade_sprite(main_rom, spr_hi, spr_lo, struct.unpack_from(">I", main_rom, 0x0CCF0)[0])
    livery_items = []
    for pi in (0, 1, 2, 3, 4, 8, 12, 16, 20, 24, 28, 32):
        im_arc = render_grid(up_grid, spr_pals[pi], quantize_st=False)
        im_st = render_grid(up_grid, spr_pals[pi], quantize_st=True)
        livery_items.append((pi, im_arc, im_st))

    # Compose clean sheet (2x pixel scale for sprites <= 96px tall)
    def paste_row(canvas: Image.Image, draw: ImageDraw.ImageDraw, title: str, cells: list[tuple[str, Image.Image]], y: int, cell_w: int = 128, cell_h: int = 112, cols: int = 8) -> int:
        draw.text((12, y), title, fill=(255, 220, 90), font=font)
        y += 18
        for idx, (lbl, im) in enumerate(cells):
            cx = 12 + (idx % cols) * (cell_w + 8)
            cy = y + (idx // cols) * (cell_h + 24)
            draw.rectangle([cx, cy, cx + cell_w, cy + cell_h], fill=(32, 36, 48), outline=(90, 100, 125))
            # Scale neatly up to 2x if it fits, else fit inside box
            sc = 2 if (im.width * 2 <= cell_w - 6 and im.height * 2 <= cell_h - 6) else min((cell_w - 6) / max(1, im.width), (cell_h - 6) / max(1, im.height))
            nw, nh = max(1, int(round(im.width * sc))), max(1, int(round(im.height * sc)))
            sim = im.resize((nw, nh), Image.NEAREST)
            canvas.paste(sim, (cx + (cell_w - nw) // 2, cy + (cell_h - nh) // 2))
            draw.text((cx + 2, cy + cell_h + 3), lbl, fill=(215, 225, 240), font=font)
        rows = (len(cells) + cols - 1) // cols
        return y + rows * (cell_h + 24) + 14

    cols = 8
    W = 12 + cols * 136 + 12
    # Estimate canvas height generously and crop
    canvas = Image.new("RGB", (W, 2400), (18, 22, 30))
    draw = ImageDraw.Draw(canvas)
    y = 10
    y = paste_row(canvas, draw, "ST CURRENT PLAYER BIKE ($1ba68, 7 poses, 2x scale)", st_items, y, 128, 100, cols)
    y = paste_row(canvas, draw, "ARCADE PLAYER BIKE ($0ccf0, 16 unique) — NATIVE ARCADE RGB (pal[0])", [(f"P[{i:2d}] {w}x{h}", im_a) for i, _, w, h, im_a, _ in pb_items], y, 128, 112, cols)
    y = paste_row(canvas, draw, "ARCADE PLAYER BIKE ($0ccf0, 16 unique) — ST FIXED SPRITE PALETTE", [(f"P[{i:2d}] {w}x{h}", im_s) for i, _, w, h, _, im_s in pb_items], y, 128, 112, cols)
    y = paste_row(canvas, draw, "ARCADE CRASH/TUMBLE ($0ccc8, 8 frames) — NATIVE ARCADE RGB", [(f"CR[{i}] {w}x{h}", im_a) for i, _, w, h, im_a, _ in cr_items], y, 128, 112, cols)
    y = paste_row(canvas, draw, "ARCADE CRASH/TUMBLE ($0ccc8, 8 frames) — ST FIXED PALETTE", [(f"CR[{i}] {w}x{h}", im_s) for i, _, w, h, _, im_s in cr_items], y, 128, 112, cols)
    y = paste_row(canvas, draw, "ARCADE RIVAL/SPECIAL ($0bfd0, unique) — NATIVE ARCADE RGB", [(f"R[{i:2d}] {w}x{h}", im_a) for i, _, w, h, im_a, _ in rv_items], y, 128, 112, cols)
    y = paste_row(canvas, draw, "BIKE PALETTE / LIVERY TEST (pal[pi] on $11c86) — NATIVE / ST", [(f"pal[{pi:2d}] ARC", im_a) for pi, im_a, _ in livery_items[:8]] + [(f"pal[{pi:2d}] ST", im_s) for pi, _, im_s in livery_items[:8]], y, 128, 112, cols)

    canvas = canvas.crop((0, 0, W, y + 10))
    canvas.save(OUT_DIR / "bikes_sheet.png")
    return {
        "player_unique": len(pb_items),
        "crash_frames": len(cr_items),
        "rival_special_unique": len(rv_items),
        "player_frames": [{"idx": i, "addr": f"${p:05x}", "w": w, "h": h} for i, p, w, h, _, _ in pb_items],
        "crash_list": [{"idx": i, "addr": f"${p:05x}", "w": w, "h": h} for i, p, w, h, _, _ in cr_items],
    }


def build_roadside_sheets(main_rom: bytes, spr_hi: bytes, spr_lo: bytes, spr_pals: list[list[tuple[int, int, int]]], spr_pal_map: dict[int, list[int]], font) -> list[dict]:
    # Collect unique addresses in $11a6a (90 entries -> 62 unique), mapping each addr to all table indices
    addr_to_sids: dict[int, list[int]] = {}
    for sid in range(90):
        p = struct.unpack_from(">I", main_rom, 0x11A6A + sid * 4)[0]
        addr_to_sids.setdefault(p, []).append(sid)

    objs = []
    for p in sorted(addr_to_sids.keys()):
        sids = addr_to_sids[p]
        w, h, grid, off, _ = decode_arcade_sprite(main_rom, spr_hi, spr_lo, p)
        # Find most common pal_id across all sids pointing here
        cand_pals = []
        for sid in sids:
            cand_pals.extend(spr_pal_map.get(sid, []))
        pid = cand_pals[0] if cand_pals else 0
        pid = min(pid, len(spr_pals) - 1)
        im_arc = render_grid(grid, spr_pals[pid], quantize_st=False)
        im_st = render_grid(grid, spr_pals[pid], quantize_st=True)
        objs.append((len(objs), p, sids, pid, w, h, off, im_arc, im_st))

    cols = 8
    cell_w, cell_h = 152, 144
    rows = (len(objs) + cols - 1) // cols
    W = 12 + cols * (cell_w + 8) + 4
    H = 34 + rows * (cell_h + 28) + 8

    for out_name, title, use_st in (
        ("sprites_arcade.png", "ARCADE ROADSIDE/OBJECT SPRITES ($11a6a, 62 unique) — NATIVE ARCADE RGB", False),
        ("sprites_st.png", "ARCADE ROADSIDE/OBJECT SPRITES ($11a6a, 62 unique) — QUANTIZED TO ST FIXED PALETTE", True),
    ):
        canvas = Image.new("RGB", (W, H), (18, 22, 30))
        draw = ImageDraw.Draw(canvas)
        draw.text((12, 10), title, fill=(255, 220, 90), font=font)
        for idx, p, sids, pid, w, h, off, im_a, im_s in objs:
            im = im_s if use_st else im_a
            cx = 12 + (idx % cols) * (cell_w + 8)
            cy = 34 + (idx // cols) * (cell_h + 28)
            draw.rectangle([cx, cy, cx + cell_w, cy + cell_h], fill=(32, 36, 48), outline=(90, 100, 125))
            sc = min((cell_w - 6) / max(1, im.width), (cell_h - 6) / max(1, im.height))
            if sc > 2.0:
                sc = 2.0
            nw, nh = max(1, int(round(im.width * sc))), max(1, int(round(im.height * sc)))
            sim = im.resize((nw, nh), Image.NEAREST)
            canvas.paste(sim, (cx + (cell_w - nw) // 2, cy + (cell_h - nh) // 2))
            draw.text((cx + 2, cy + cell_h + 2), f"#{idx:02d} s{sids[0]:02d} p${pid:02x}", fill=(255, 220, 140), font=font)
            draw.text((cx + 2, cy + cell_h + 13), f"{w}x{h} ${p:05x}", fill=(190, 205, 225), font=font)
        canvas.save(OUT_DIR / out_name)

    return [
        {"idx": idx, "sids": sids, "addr": f"${p:05x}", "rom_off": f"${off:05x}", "pal": f"${pid:02x}", "w": w, "h": h}
        for idx, p, sids, pid, w, h, off, _, _ in objs
    ]


def build_biomes_sheet(main_rom: bytes, font) -> list[dict]:
    ptrs = [struct.unpack_from(">I", main_rom, 0x08AEC + i * 4)[0] for i in range(24)]
    cols = 4
    cell_w, cell_h = 280, 118
    rows = 6
    W = 12 + cols * (cell_w + 10) + 4
    H = 34 + rows * (cell_h + 10) + 8
    canvas = Image.new("RGB", (W, H), (18, 22, 30))
    draw = ImageDraw.Draw(canvas)
    draw.text((12, 10), "ARCADE 24 STAGE BIOMES ($08aec) — LEFT: ARCADE 15-BIT RGB | RIGHT: ST 9-BIT RGB", fill=(255, 220, 90), font=font)
    biomes = []
    for i, p in enumerate(ptrs):
        sub9 = [struct.unpack_from(">I", main_rom, p + k * 4)[0] for k in range(9)]
        sky_w = struct.unpack_from(">32H", main_rom, sub9[0])
        road_w = struct.unpack_from(">2H", main_rom, sub9[1])
        curb_w = struct.unpack_from(">2H", main_rom, sub9[2])
        gnd_w = struct.unpack_from(">2H", main_rom, sub9[5])
        cx = 12 + (i % cols) * (cell_w + 10)
        cy = 34 + (i // cols) * (cell_h + 10)
        draw.rectangle([cx, cy, cx + cell_w, cy + cell_h], fill=(28, 32, 42), outline=(90, 100, 125))
        draw.text((cx + 6, cy + 4), f"BIOME {i:02d} (${p:05x})", fill=(255, 230, 150), font=font)
        # Draw 32 sky stripes (arcade left, ST right)
        for s in range(32):
            ry = cy + 20 + s * 2
            ca = sega15_to_rgb8(sky_w[s])
            cs = st9_to_rgb8(sega15_to_st9(sky_w[s]))
            draw.rectangle([cx + 6, ry, cx + 136, ry + 1], fill=ca)
            draw.rectangle([cx + 142, ry, cx + 272, ry + 1], fill=cs)
        # Draw road, curb, ground swatches below sky
        sy = cy + 88
        sw_list = [("RD", road_w), ("CB", curb_w), ("GD", gnd_w)]
        for k, (tag, pair) in enumerate(sw_list):
            sx = cx + 6 + k * 90
            for j, w in enumerate(pair):
                draw.rectangle([sx + j * 20, sy, sx + j * 20 + 18, sy + 11], fill=sega15_to_rgb8(w), outline=(60, 60, 70))
                draw.rectangle([sx + j * 20, sy + 13, sx + j * 20 + 18, sy + 24], fill=st9_to_rgb8(sega15_to_st9(w)), outline=(60, 60, 70))
            draw.text((sx + 44, sy + 5), tag, fill=(220, 230, 240), font=font)
        biomes.append({
            "idx": i,
            "addr": f"${p:05x}",
            "sky_top_st": f"${sega15_to_st9(sky_w[0]):03x}",
            "sky_mid_st": f"${sega15_to_st9(sky_w[15]):03x}",
            "sky_bot_st": f"${sega15_to_st9(sky_w[31]):03x}",
            "road_st": [f"${sega15_to_st9(w):03x}" for w in road_w],
            "curb_st": [f"${sega15_to_st9(w):03x}" for w in curb_w],
            "gnd_st": [f"${sega15_to_st9(w):03x}" for w in gnd_w],
        })
    canvas.save(OUT_DIR / "biomes_24.png")
    return biomes


def build_tile_palettes(main_rom: bytes) -> list[list[list[tuple[int, int, int]]]]:
    """Build 24 tile CRAM snapshots (each 128 palettes x 8 RGB tuples) from $01e06 + $0021f2."""
    default_6 = []
    for i in range(6):
        ws = struct.unpack_from(">8H", main_rom, 0x00D768 + i * 16)
        default_6.append([sega15_to_rgb8(w) for w in ws])
    src_pals = []
    for i in range(54):
        ws = struct.unpack_from(">8H", main_rom, 0x0021F2 + i * 16)
        src_pals.append([sega15_to_rgb8(w) for w in ws])
    ptrs = [struct.unpack_from(">I", main_rom, 0x01E06 + i * 4)[0] for i in range(24)]
    snaps = []
    for p in ptrs:
        cram: list[list[tuple[int, int, int]] | None] = [None] * 128
        for i in range(min(6, len(default_6))):
            cram[i] = default_6[i]
        cnt = struct.unpack_from(">H", main_rom, p)[0] + 1
        for k in range(cnt):
            dst_idx = main_rom[p + 2 + k * 2]
            src_idx = main_rom[p + 2 + k * 2 + 1]
            if dst_idx < 128 and src_idx < len(src_pals):
                cram[dst_idx] = src_pals[src_idx]
        snaps.append(cram)
    return snaps


def build_arcade_horizons(main_rom: bytes, zf: zipfile.ZipFile, biomes: list[dict], font) -> list[dict]:
    p0 = zf.read("epr-10650.56")
    p1 = zf.read("epr-10651.55")
    p2 = zf.read("epr-10652.54")
    # Pre-decode 4096 8x8 3bpp tiles
    tiles = []
    for t in range(4096):
        base = t * 8
        tgrid = []
        for y in range(8):
            b0, b1, b2 = p0[base + y], p1[base + y], p2[base + y]
            row = [((b0 >> bit) & 1) | (((b1 >> bit) & 1) << 1) | (((b2 >> bit) & 1) << 2) for bit in range(7, -1, -1)]
            tgrid.append(row)
        tiles.append(tgrid)

    tile_snaps = build_tile_palettes(main_rom)
    # Also build a fallback high-contrast palette if a tile's (t>>5) slot wasn't explicitly written
    fallback_pal = [(0, 0, 0), (50, 70, 90), (80, 110, 130), (110, 140, 150), (140, 165, 160), (175, 190, 175), (210, 215, 200), (245, 245, 235)]

    # Decode all 48 stage horizons (4 pages each, $09ed8)
    ptrs192 = [struct.unpack_from(">I", main_rom, 0x09ED8 + i * 4)[0] for i in range(192)]
    sig_to_stages: dict[tuple, list[int]] = {}
    sig_to_tiles: dict[tuple, dict[tuple[int, int], int]] = {}
    for s in range(48):
        p_sig = tuple(ptrs192[s * 4 : s * 4 + 4])
        # Group by the tilemap pages tuple
        if p_sig in sig_to_stages:
            sig_to_stages[p_sig].append(s)
            continue
        sig_to_stages[p_sig] = [s]
        # Build tile grid (col 0..255, row 0..31)
        tmap: dict[tuple[int, int], int] = {}
        for page_i, pp in enumerate(p_sig):
            n_strips = struct.unpack_from(">H", main_rom, pp)[0] + 1
            if n_strips > 64:
                n_strips = 64
            q = pp + 2
            for _ in range(n_strips):
                col_x, row_y, dptr = struct.unpack_from(">HHI", main_rom, q)
                q += 8
                if dptr + 4 >= len(main_rom):
                    continue
                wt = struct.unpack_from(">H", main_rom, dptr)[0] + 1
                ht = struct.unpack_from(">H", main_rom, dptr + 2)[0] + 1
                if wt > 64 or ht > 32:
                    continue
                # Notice col_x encodes page in bits 6..7 and X offset in 0..63
                tx0 = col_x & 0xFF
                ty0 = row_y & 0x1F
                dp = dptr + 4
                for rr in range(ht):
                    for cc in range(wt):
                        if dp + 2 <= len(main_rom):
                            code = struct.unpack_from(">H", main_rom, dp)[0]
                            dp += 2
                            tnum = code & 0x0FFF
                            if tnum:
                                tmap[(tx0 + cc, ty0 + rr)] = tnum
        sig_to_tiles[p_sig] = tmap

    # Pick tile palette snapshot that best covers each horizon's (t>>5) palette slots
    def stage_label(s: int) -> str:
        for cname, start, cnt in COURSE_INFO:
            if start <= s < start + cnt:
                return f"{cname[:2]}{s - start + 1}"
        return f"S{s}"

    # Sort unique horizons by first stage index
    # Group truly identical tile-content horizons (sometimes two pointers give identical tile data)
    unique_items = []
    for p_sig, stages in sorted(sig_to_stages.items(), key=lambda kv: kv[1][0]):
        tmap = sig_to_tiles[p_sig]
        if not tmap:
            continue
        slots = {((t >> 5) & 0x7F) for t in tmap.values()}
        # Score all 24 tile palette snapshots by how many slots are non-None
        best_snap_i = max(range(24), key=lambda i: sum(1 for sl in slots if tile_snaps[i][sl] is not None))
        best_hits = sum(1 for sl in slots if tile_snaps[best_snap_i][sl] is not None)
        # Render full width (up to 128 tiles = 1024 px, wrap/crop tightly)
        xs = [x for x, _ in tmap.keys()]
        ys = [y for _, y in tmap.keys()]
        x0, x1 = min(xs), min(max(xs), min(xs) + 127)
        y0, y1 = min(ys), max(ys)
        # Limit strip width to 1024 px for clean sheet display (actual tilemap may be 128 or 256 tiles)
        pw = min(1024, (x1 - x0 + 1) * 8)
        ph = max(8, (y1 - y0 + 1) * 8)
        # Use best_snap's matching sky top/bot gradient from biome[best_snap_i]
        bm = biomes[best_snap_i]
        sky_top = st9_to_rgb8(int(bm["sky_top_st"][1:], 16))
        sky_bot = st9_to_rgb8(int(bm["sky_bot_st"][1:], 16))
        img = Image.new("RGB", (pw, ph))
        px = img.load()
        for yy in range(ph):
            f = yy / max(1, ph - 1)
            bgc = (
                int(sky_top[0] * (1 - f) + sky_bot[0] * f),
                int(sky_top[1] * (1 - f) + sky_bot[1] * f),
                int(sky_top[2] * (1 - f) + sky_bot[2] * f),
            )
            for xx in range(pw):
                px[xx, yy] = bgc
        snap = tile_snaps[best_snap_i]
        for (tx, ty), tnum in tmap.items():
            dx = (tx - x0) * 8
            dy = (ty - y0) * 8
            if dx < 0 or dx + 8 > pw or dy < 0 or dy + 8 > ph:
                continue
            pal = snap[(tnum >> 5) & 0x7F] or fallback_pal
            tgrid = tiles[tnum]
            for r in range(8):
                for c in range(8):
                    ci = tgrid[r][c]
                    if ci != 0:
                        px[dx + c, dy + r] = pal[ci]
        # Crop vertical empty sky padding if > 112px tall? Keep actual height up to 160px
        unique_items.append({
            "stages": stages,
            "stage_labels": [stage_label(s) for s in stages],
            "tile_count": len(tmap),
            "unique_tiles": len(set(tmap.values())),
            "tile_span": f"{min(tmap.values()):#05x}..{max(tmap.values()):#05x}",
            "cols_span": f"{min(xs)}..{max(xs)}",
            "rows_span": f"{y0}..{y1}",
            "pal_snap": best_snap_i,
            "pal_hits": f"{best_hits}/{len(slots)}",
            "img": img,
        })

    # Deduplicate visually/structurally identical tile maps if pointers differ by stage
    # (keep all unique pointer sets so we see every horizon!)
    W = 1048
    total_h = 34 + sum(max(48, it["img"].height) + 28 for it in unique_items) + 12
    canvas = Image.new("RGB", (W, total_h), (18, 22, 30))
    draw = ImageDraw.Draw(canvas)
    draw.text((12, 10), f"ARCADE UNIQUE HORIZONS ({len(unique_items)} unique sets from $09ed8, 1024px wide cap)", fill=(255, 220, 90), font=font)
    y = 34
    out_meta = []
    for idx, it in enumerate(unique_items):
        im = it["img"]
        lbl = (
            f"H{idx:02d} | tiles={it['tile_span']} ({it['unique_tiles']} uniq) | "
            f"rows={it['rows_span']} cols={it['cols_span']} | snap={it['pal_snap']:02d} ({it['pal_hits']}) | "
            f"stages={','.join(it['stage_labels'][:8])}{'...' if len(it['stage_labels'])>8 else ''}"
        )
        draw.text((12, y), lbl, fill=(255, 225, 140), font=font)
        y += 15
        draw.rectangle([11, y - 1, 12 + im.width, y + im.height], outline=(90, 100, 125))
        canvas.paste(im, (12, y))
        y += max(48, im.height) + 13
        out_meta.append({k: v for k, v in it.items() if k != "img"})
    canvas.save(OUT_DIR / "horizons_arcade.png")
    return out_meta


def build_existing_st_horizons(font) -> list[dict]:
    shodir = SHODIR_PATH.read_bytes()
    shodat = SHODAT_PATH.read_bytes()
    items = []
    for i in range(0, len(shodir) - 13, 14):
        dest, idx, off, sz = struct.unpack(">IHII", shodir[i : i + 14])
        if dest == 0x8CAC:
            chunk = shodat[off : off + sz]
            o0, o1, o2, h0, h1, h2, wc = struct.unpack_from(">IIIBBBB", chunk, 0)
            total_h = h0 + h1 - h2
            top_rows = h0 - h2
            w = wc * 8
            # Colors 0..3 representative sky/mountain/hill/ground preview palette
            pal4 = {
                0: (60, 140, 220),   # sky
                1: (40, 80, 130),    # dark shade
                2: (110, 175, 235),  # sky/mid
                3: (210, 220, 210),  # light/snow/peak
            }
            img = Image.new("RGB", (w, total_h), pal4[0])
            px = img.load()
            for r in range(total_h):
                for g in range(wc // 2):
                    if r < top_rows:
                        p = o0 + r * 176 + g * 8
                        w0, w1, w2, w3 = struct.unpack_from(">4H", chunk, p)
                    elif r < h0:
                        rr = r - top_rows
                        p0 = o0 + r * 176 + g * 8
                        p1 = o1 + rr * 176 + g * 8
                        pm = o2 + rr * 44 + g * 2
                        msk = struct.unpack_from(">H", chunk, pm)[0]
                        a0, a1, a2, a3 = struct.unpack_from(">4H", chunk, p0)
                        b0, b1, b2, b3 = struct.unpack_from(">4H", chunk, p1)
                        w0 = (a0 & msk) | b0
                        w1 = (a1 & msk) | b1
                        w2 = (a2 & msk) | b2
                        w3 = (a3 & msk) | b3
                    else:
                        rr = r - top_rows
                        p = o1 + rr * 176 + g * 8
                        w0, w1, w2, w3 = struct.unpack_from(">4H", chunk, p)
                    for bit in range(15, -1, -1):
                        ci = ((w0 >> bit) & 1) | (((w1 >> bit) & 1) << 1) | (((w2 >> bit) & 1) << 2) | (((w3 >> bit) & 1) << 3)
                        px[g * 16 + (15 - bit), r] = ST_SPR_PAL_RGB.get(ci, pal4.get(ci, (255, 0, 255)))
            name = BG_NAMES[idx] if idx < len(BG_NAMES) else f"BG{idx}"
            items.append((idx, name, w, total_h, h0, h1, h2, sz, img))

    # Note: BG[5] (MOUN) is loaded separately or absent from $8cac list — include note
    W = 740
    total_h = 34 + sum(max(32, it[8].height) + 24 for it in items) + 12
    canvas = Image.new("RGB", (W, total_h), (18, 22, 30))
    draw = ImageDraw.Draw(canvas)
    draw.text((12, 10), f"EXISTING ST HORIZONS (SHOGRAFX.DAT dest=$008cac, {len(items)} chunks, 2x scale)", fill=(255, 220, 90), font=font)
    y = 34
    meta = []
    for idx, name, w, h, h0, h1, h2, sz, im in items:
        draw.text((12, y), f"BG[{idx}] {name:4s} | {w}x{h} px (h0={h0} h1={h1} h2={h2}) | {sz} B", fill=(255, 225, 140), font=font)
        y += 14
        sim = im.resize((w * 2, h * 2), Image.NEAREST)
        canvas.paste(sim, (12, y))
        y += h * 2 + 12
        meta.append({"idx": idx, "name": name, "w": w, "h": h, "size": sz})
    canvas = canvas.crop((0, 0, W, y + 6))
    canvas.save(OUT_DIR / "horizons_existing_st.png")
    return meta


def export_pcm_audio(zf: zipfile.ZipFile) -> dict:
    PCM_DIR.mkdir(parents=True, exist_ok=True)
    z80 = zf.read("epr-10649c.88")
    banks = [zf.read(n) for n in ("epr-10643.66", "epr-10644.67", "epr-10645.68", "epr-10646.69")]

    def write_wav(fname: str, data: bytes, rate: int) -> dict:
        out_p = PCM_DIR / fname
        with wave.open(str(out_p), "wb") as wf:
            wf.setnchannels(1)
            wf.setsampwidth(1)
            wf.setframerate(rate)
            wf.writeframes(data)
        return {"file": fname, "bytes": len(data), "rate_hz": rate, "dur_s": round(len(data) / rate, 3)}

    entries = []
    # 19 voices from Z80 $0a0e
    voice_labels = {
        1: "drum01_cymbal",
        2: "drum02_kick",
        3: "drum03_snare",
        4: "drum04_hihat",
        5: "drum05_tone",
        6: "drum06_tom",
        7: "drum07_kick2",
        8: "drum08_tom_low",
        9: "drum09_hat_open",
        10: "drum10_ride",
        11: "sfx_rebound",
        12: "sfx_skid_curb",
        13: "sfx_crash",
        14: "sfx_safety_zone",
        15: "sfx_crowd_cheer",
        16: "sfx_coin_0",
        17: "sfx_coin_1",
        18: "sfx_coin_2",
        19: "sfx_coin_3",
    }
    for i in range(1, 20):
        off = 0x0A0E + (i - 1) * 4
        slo, shi, endh, flg = z80[off : off + 4]
        bank = (flg >> 4) & 3
        start = (shi << 8) | slo
        end = min(32768, (endh + 1) << 8)
        seg = banks[bank][start:end]
        rec = write_wav(f"v{i:02d}_{voice_labels[i]}.wav", seg, 12500)
        rec.update({"kind": "voice", "id": i, "bank": bank, "start": f"${start:04x}", "end": f"${end:04x}", "flags": f"${flg:02x}"})
        entries.append(rec)

    # 8 engine loops from Z80 $1c70 (Bank 0)
    for i in range(8):
        slo, shi, endh, delta = z80[0x1C70 + i * 4 : 0x1C70 + (i + 1) * 4]
        start = (shi << 8) | slo
        end = min(32768, (endh + 1) << 8)
        rate = round(31250 * delta / 256)
        rec = write_wav(f"eng{i:02d}.wav", banks[0][start:end], rate)
        rec.update({"kind": "engine", "id": i, "bank": 0, "start": f"${start:04x}", "end": f"${end:04x}", "delta": f"${delta:02x}"})
        entries.append(rec)

    # Passing rival bike Doppler swoosh (Bank 0 $2e00..$6000, delta=$40 -> ~7812 Hz)
    swoosh = banks[0][0x2E00:0x6000]
    rec = write_wav("sfx_passing_bike.wav", swoosh, round(31250 * 0x40 / 256))
    rec.update({"kind": "sfx_direct", "id": 0, "bank": 0, "start": "$2e00", "end": "$6000", "delta": "$40"})
    entries.append(rec)

    cat = {"count": len(entries), "total_bytes": sum(e["bytes"] for e in entries), "samples": entries}
    (OUT_DIR / "pcm_catalog.json").write_text(json.dumps(cat, indent=2))
    return cat


def summarize_road_splines(zf: zipfile.ZipFile) -> dict:
    sub_rom = interleave_be(zf.read("epr-10792.76"), zf.read("epr-10790.58")) + interleave_be(
        zf.read("epr-10793.75"), zf.read("epr-10791.57")
    )
    ptrs = [struct.unpack_from(">I", sub_rom, 0x019EC + i * 4)[0] for i in range(44)]
    lens = [ptrs[i + 1] - ptrs[i] for i in range(43)] + [len(sub_rom) - ptrs[43]]
    return {"count": len(ptrs), "ptrs": [f"${p:05x}" for p in ptrs[:8]], "avg_bytes": round(sum(lens) / len(lens), 1)}


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    font = load_font(10)
    gam = GAM_PATH.read_bytes()

    with zipfile.ZipFile(ZIP_PATH) as zf:
        main_rom = interleave_be(zf.read("epr-10886.133"), zf.read("epr-10884.118")) + interleave_be(
            zf.read("epr-10887.132"), zf.read("epr-10885.117")
        )
        spr_hi = zf.read("mpr-10798.16") + zf.read("mpr-10799.14") + zf.read("mpr-10800.12") + zf.read("mpr-10801.10")
        spr_lo = zf.read("mpr-10794.8") + zf.read("mpr-10795.6") + zf.read("mpr-10796.4") + zf.read("mpr-10797.2")

        spr_pals = []
        for pi in range(132):
            ws = struct.unpack_from(">16H", main_rom, 0x00D7F0 + pi * 32)
            spr_pals.append([sega15_to_rgb8(w) for w in ws])

        spr_pal_map = parse_spr_pal_map(main_rom)
        bikes = build_bikes_sheet(main_rom, spr_hi, spr_lo, spr_pals, gam, font)
        sprites = build_roadside_sheets(main_rom, spr_hi, spr_lo, spr_pals, spr_pal_map, font)
        biomes = build_biomes_sheet(main_rom, font)
        horizons = build_arcade_horizons(main_rom, zf, biomes, font)
        st_horizons = build_existing_st_horizons(font)
        pcm = export_pcm_audio(zf)
        splines = summarize_road_splines(zf)

    catalog = {
        "bikes": bikes,
        "roadside_unique_count": len(sprites),
        "roadside": sprites,
        "biomes_count": len(biomes),
        "biomes": biomes,
        "arcade_horizons_unique_count": len(horizons),
        "arcade_horizons": horizons,
        "st_horizons": st_horizons,
        "pcm_summary": {"count": pcm["count"], "total_bytes": pcm["total_bytes"]},
        "road_splines": splines,
    }
    (OUT_DIR / "catalog.json").write_text(json.dumps(catalog, indent=2))
    print(f"Extracted arcade assets -> {OUT_DIR}")
    print(f"  Bikes: {bikes['player_unique']} player, {bikes['crash_frames']} crash, {bikes['rival_special_unique']} rival/special")
    print(f"  Roadside sprites: {len(sprites)} unique")
    print(f"  Biomes: {len(biomes)}")
    print(f"  Horizons: {len(horizons)} arcade unique, {len(st_horizons)} existing ST")
    print(f"  PCM audio: {pcm['count']} WAVs ({pcm['total_bytes']} bytes)")


if __name__ == "__main__":
    main()
