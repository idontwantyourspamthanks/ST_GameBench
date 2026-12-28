#!/usr/bin/env python3
"""Convert assets/loading_screen.png into a flicker-free Atari STE PhotoChrome KICKOFF2.PCH (102,470 B)."""
from __future__ import annotations

import struct
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
ASSET_PNG = ROOT / "assets" / "loading_screen.png"
OUT_PCH = ROOT / "build" / "game" / "KICKOFF2.PCH"
PREVIEW_PNG = ROOT / "work" / "preview_loading_screen.png"

W, H = 320, 200
CREDIT_TEXT = "enhanced by dad_prg v1.0"

# Compact 4x5 uppercase/lowercase/digit pixel font (3px wide + 1px gap = 4px advance)
FONT_3X5 = {
    "a": ["000", "110", "011", "101", "011"],
    "b": ["100", "110", "101", "101", "110"],
    "c": ["000", "011", "100", "100", "011"],
    "d": ["001", "011", "101", "101", "011"],
    "e": ["000", "010", "111", "100", "011"],
    "g": ["011", "100", "101", "011", "001"],
    "h": ["100", "110", "101", "101", "101"],
    "n": ["000", "110", "101", "101", "101"],
    "p": ["000", "110", "101", "110", "100"],
    "r": ["000", "101", "110", "100", "100"],
    "v": ["000", "101", "101", "101", "010"],
    "y": ["000", "101", "101", "011", "010"],
    "0": ["111", "101", "101", "101", "111"],
    "1": ["010", "110", "010", "010", "111"],
    ".": ["000", "000", "000", "000", "010"],
    "_": ["000", "000", "000", "000", "111"],
    " ": ["000", "000", "000", "000", "000"],
}


def rgb8_to_ste4(v: int) -> int:
    """Quantize 0..255 to 4-bit STE level (0..15), returning STE hardware nibble order."""
    lvl = max(0, min(15, int(round(v * 15.0 / 255.0))))
    return ((lvl >> 1) & 7) | ((lvl & 1) << 3)


def ste4_to_rgb8(nib: int) -> int:
    """Decode STE hardware nibble back to 0..255."""
    lvl = ((nib & 7) << 1) | ((nib >> 3) & 1)
    return int(round(lvl * 255.0 / 15.0))


def rgb_to_ste12(r: int, g: int, b: int) -> int:
    return (rgb8_to_ste4(r) << 8) | (rgb8_to_ste4(g) << 4) | rgb8_to_ste4(b)


def ste12_to_rgb(ste: int) -> tuple[int, int, int]:
    return (
        ste4_to_rgb8((ste >> 8) & 0xF),
        ste4_to_rgb8((ste >> 4) & 0xF),
        ste4_to_rgb8(ste & 0xF),
    )


def draw_credit(img: Image.Image) -> Image.Image:
    out = img.copy()
    px = out.load()
    tw = len(CREDIT_TEXT) * 4 - 1
    x0 = W - tw - 4
    y0 = H - 8
    # 1px dark outline
    for ci, ch in enumerate(CREDIT_TEXT):
        glyph = FONT_3X5[ch]
        gx = x0 + ci * 4
        for ry, row in enumerate(glyph):
            for rx, bit in enumerate(row):
                if bit == "1":
                    for dy in (-1, 0, 1):
                        for dx in (-1, 0, 1):
                            xx, yy = gx + rx + dx, y0 + ry + dy
                            if 0 <= xx < W and 0 <= yy < H:
                                r, g, b = px[xx, yy]
                                px[xx, yy] = (r // 4, g // 4, b // 4)
    # Crisp light silver-white foreground
    for ci, ch in enumerate(CREDIT_TEXT):
        glyph = FONT_3X5[ch]
        gx = x0 + ci * 4
        for ry, row in enumerate(glyph):
            for rx, bit in enumerate(row):
                if bit == "1":
                    xx, yy = gx + rx, y0 + ry
                    if 0 <= xx < W and 0 <= yy < H:
                        px[xx, yy] = (238, 244, 255)
    return out


def pack_st_low_line(indices: list[int]) -> bytes:
    """Pack 320 4-bit pixel indices into 160 bytes of ST-Low 4bpp planar words."""
    row = bytearray(160)
    for g in range(20):
        p0 = p1 = p2 = p3 = 0
        base = g * 16
        for b in range(16):
            c = indices[base + b] & 0xF
            bit = 1 << (15 - b)
            if c & 1:
                p0 |= bit
            if c & 2:
                p1 |= bit
            if c & 4:
                p2 |= bit
            if c & 8:
                p3 |= bit
        struct.pack_into(">HHHH", row, g * 8, p0, p1, p2, p3)
    return bytes(row)


def quantize_band_ste(strip: Image.Image, max_colors: int = 16) -> tuple[list[int], list[list[int]]]:
    """Quantize a W x band_h RGB strip to <=16 STE 12-bit colors with mild ordered dithering."""
    q = strip.quantize(colors=max_colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.FLOYDSTEINBERG)
    raw_pal = q.getpalette() or []
    ste_pal: list[int] = []
    rgb_pal: list[tuple[int, int, int]] = []
    for i in range(16):
        if i * 3 + 2 < len(raw_pal):
            r, g, b = raw_pal[i * 3], raw_pal[i * 3 + 1], raw_pal[i * 3 + 2]
        else:
            r = g = b = 0
        s = rgb_to_ste12(r, g, b)
        ste_pal.append(s)
        rgb_pal.append(ste12_to_rgb(s))
    # Force color 0 to pure black on line 0 so borders remain clean black
    bw, bh = strip.size
    q_px = q.load()
    rows: list[list[int]] = []
    for y in range(bh):
        rows.append([int(q_px[x, y]) & 0xF for x in range(bw)])
    return ste_pal, rows


def build_pch(img: Image.Image) -> tuple[bytes, Image.Image]:
    """Build exact 102,470-byte Atari STE PhotoChrome .PCH (flags=$83c1, zero flicker!)."""
    # Force border color index 0 = $000 on every line for crisp black overscan border
    bmp = bytearray()
    pal_lines: list[list[int]] = []
    preview = Image.new("RGB", (W, H))
    prev_px = preview.load()

    # Quantize per scanline (15 colors + index 0 black border!) so every row gets
    # rich STE color accuracy without any horizontal palette-split timing artifacts.
    for y in range(H):
        strip = img.crop((0, y, W, y + 1))
        q = strip.quantize(colors=15, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
        raw_pal = q.getpalette() or []
        ste_pal = [0x000]  # index 0 = black border
        for i in range(15):
            if i * 3 + 2 < len(raw_pal):
                r, g, b = raw_pal[i * 3], raw_pal[i * 3 + 1], raw_pal[i * 3 + 2]
            else:
                r = g = b = 0
            ste_pal.append(rgb_to_ste12(r, g, b))
        q_px = q.load()
        row_idx = [(int(q_px[x, 0]) & 0xF) + 1 for x in range(W)]
        # Map any pure-black pixels to index 0
        src_px = strip.load()
        for x in range(W):
            sr, sg, sb = src_px[x, 0]
            if sr < 8 and sg < 8 and sb < 8:
                row_idx[x] = 0
        bmp.extend(pack_st_low_line(row_idx))
        pal_lines.append(ste_pal)
        rgb_pal = [ste12_to_rgb(c) for c in ste_pal]
        for x in range(W):
            prev_px[x, y] = rgb_pal[row_idx[x]]

    assert len(bmp) == 32000

    # Palette block = 19,232 bytes ($4b20):
    #   32B initial palette for scanline 0 (read at $0dae / $0dba)
    #   200 x 96B scanline palettes (each 16-word palette repeated 3x for uniform timing!)
    pal_blk = bytearray()
    pal_blk.extend(struct.pack(">16H", *pal_lines[0]))
    for y in range(H):
        pbytes = struct.pack(">16H", *pal_lines[y])
        pal_blk.extend(pbytes * 3)
    assert len(pal_blk) == 19232, f"unexpected pal_blk len {len(pal_blk)}"

    # Header: 320x200, flags=$83c1 (bit0=1 skip Frame2 bmp XOR, bit1=1 skip Frame2 pal XOR)
    # Keep Frame 2 identical to Frame 1 so both ST/STE and Falcon render ZERO flicker!
    hdr = struct.pack(">HHH", W, H, 0x83C1)
    pch = hdr + bytes(bmp) + bytes(pal_blk) + bytes(bmp) + bytes(pal_blk)
    assert len(pch) == 102470, f"unexpected PCH len {len(pch)}"
    return pch, preview


def main() -> None:
    assert ASSET_PNG.exists(), f"Missing {ASSET_PNG}"
    src = Image.open(ASSET_PNG).convert("RGB")
    # Center-crop to 16:10 (1.6) aspect ratio before resizing to 320x200
    sw, sh = src.size
    target_ar = W / H
    cur_ar = sw / sh
    if cur_ar > target_ar:
        nw = int(round(sh * target_ar))
        x0 = (sw - nw) // 2
        src = src.crop((x0, 0, x0 + nw, sh))
    elif cur_ar < target_ar:
        nh = int(round(sw / target_ar))
        y0 = (sh - nh) // 2
        src = src.crop((0, y0, sw, y0 + nh))
    resized = src.resize((W, H), Image.Resampling.LANCZOS)
    credited = draw_credit(resized)
    pch, preview = build_pch(credited)

    OUT_PCH.parent.mkdir(parents=True, exist_ok=True)
    OUT_PCH.write_bytes(pch)
    PREVIEW_PNG.parent.mkdir(parents=True, exist_ok=True)
    preview.resize((640, 400), Image.Resampling.NEAREST).save(PREVIEW_PNG)
    print(f"Built {OUT_PCH.name}: {len(pch)} bytes (320x200 STE PCH, flicker-free)")


if __name__ == "__main__":
    main()
