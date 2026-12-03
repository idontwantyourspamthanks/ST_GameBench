#!/usr/bin/env python3
"""Generate cleaned E0/S0 title screens and the dual-game launcher art (menu_art.inc)."""
from __future__ import annotations

import struct
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
EXTRACTED_DIR = GAME_DIR / "work" / "extracted"
BUILD_DIR = GAME_DIR / "build"
PATCHES_DIR = GAME_DIR / "patches"

# Crisp 8x8 bitmap font (rows top-to-bottom, MSB = leftmost pixel)
FONT_8X8: dict[str, list[int]] = {
    " ": [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00],
    ".": [0x00, 0x00, 0x00, 0x00, 0x00, 0x18, 0x18, 0x00],
    ":": [0x00, 0x18, 0x18, 0x00, 0x18, 0x18, 0x00, 0x00],
    "/": [0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x00],
    "-": [0x00, 0x00, 0x00, 0x7E, 0x00, 0x00, 0x00, 0x00],
    "_": [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF],
    "0": [0x3C, 0x66, 0x6E, 0x76, 0x66, 0x66, 0x3C, 0x00],
    "1": [0x18, 0x38, 0x18, 0x18, 0x18, 0x18, 0x7E, 0x00],
    "2": [0x3C, 0x66, 0x06, 0x1C, 0x30, 0x60, 0x7E, 0x00],
    "3": [0x3C, 0x66, 0x06, 0x1C, 0x06, 0x66, 0x3C, 0x00],
    "4": [0x0C, 0x1C, 0x3C, 0x6C, 0x7E, 0x0C, 0x0C, 0x00],
    "5": [0x7E, 0x60, 0x7C, 0x06, 0x06, 0x66, 0x3C, 0x00],
    "6": [0x3C, 0x60, 0x7C, 0x66, 0x66, 0x66, 0x3C, 0x00],
    "7": [0x7E, 0x06, 0x0C, 0x18, 0x30, 0x30, 0x30, 0x00],
    "8": [0x3C, 0x66, 0x66, 0x3C, 0x66, 0x66, 0x3C, 0x00],
    "9": [0x3C, 0x66, 0x66, 0x3E, 0x06, 0x0C, 0x38, 0x00],
    "A": [0x18, 0x3C, 0x66, 0x66, 0x7E, 0x66, 0x66, 0x00],
    "B": [0x7C, 0x66, 0x66, 0x7C, 0x66, 0x66, 0x7C, 0x00],
    "C": [0x3C, 0x66, 0x60, 0x60, 0x60, 0x66, 0x3C, 0x00],
    "D": [0x78, 0x6C, 0x66, 0x66, 0x66, 0x6C, 0x78, 0x00],
    "E": [0x7E, 0x60, 0x60, 0x7C, 0x60, 0x60, 0x7E, 0x00],
    "F": [0x7E, 0x60, 0x60, 0x7C, 0x60, 0x60, 0x60, 0x00],
    "G": [0x3C, 0x66, 0x60, 0x6E, 0x66, 0x66, 0x3E, 0x00],
    "H": [0x66, 0x66, 0x66, 0x7E, 0x66, 0x66, 0x66, 0x00],
    "I": [0x3C, 0x18, 0x18, 0x18, 0x18, 0x18, 0x3C, 0x00],
    "J": [0x1E, 0x0C, 0x0C, 0x0C, 0x6C, 0x6C, 0x38, 0x00],
    "K": [0x66, 0x6C, 0x78, 0x70, 0x78, 0x6C, 0x66, 0x00],
    "L": [0x60, 0x60, 0x60, 0x60, 0x60, 0x60, 0x7E, 0x00],
    "M": [0x63, 0x77, 0x7F, 0x6B, 0x63, 0x63, 0x63, 0x00],
    "N": [0x66, 0x76, 0x7E, 0x7E, 0x6E, 0x66, 0x66, 0x00],
    "O": [0x3C, 0x66, 0x66, 0x66, 0x66, 0x66, 0x3C, 0x00],
    "P": [0x7C, 0x66, 0x66, 0x7C, 0x60, 0x60, 0x60, 0x00],
    "Q": [0x3C, 0x66, 0x66, 0x66, 0x6A, 0x6C, 0x36, 0x00],
    "R": [0x7C, 0x66, 0x66, 0x7C, 0x6C, 0x66, 0x66, 0x00],
    "S": [0x3C, 0x66, 0x60, 0x3C, 0x06, 0x66, 0x3C, 0x00],
    "T": [0x7E, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x00],
    "U": [0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x3C, 0x00],
    "V": [0x66, 0x66, 0x66, 0x66, 0x66, 0x3C, 0x18, 0x00],
    "W": [0x63, 0x63, 0x63, 0x6B, 0x7F, 0x77, 0x63, 0x00],
    "X": [0x66, 0x66, 0x3C, 0x18, 0x3C, 0x66, 0x66, 0x00],
    "Y": [0x66, 0x66, 0x66, 0x3C, 0x18, 0x18, 0x18, 0x00],
    "Z": [0x7E, 0x06, 0x0C, 0x18, 0x30, 0x60, 0x7E, 0x00],
}


def decode_neo_pixels(neo: bytes) -> list[list[int]]:
    """Decode 320x200 4-bitplane pixels (after 128-byte NEOchrome header) into 2D index grid."""
    grid = [[0] * 320 for _ in range(200)]
    off = 128
    for y in range(200):
        row = grid[y]
        for gx in range(20):
            p0, p1, p2, p3 = struct.unpack_from(">HHHH", neo, off)
            off += 8
            x0 = gx * 16
            for b in range(16):
                bit = 15 - b
                row[x0 + b] = (
                    ((p0 >> bit) & 1)
                    | (((p1 >> bit) & 1) << 1)
                    | (((p2 >> bit) & 1) << 2)
                    | (((p3 >> bit) & 1) << 3)
                )
    return grid


def encode_planar(grid: list[list[int]]) -> bytes:
    """Encode 320x200 4-bitplane index grid into 32,000 bytes of ST low-res video RAM."""
    out = bytearray(32000)
    off = 0
    for y in range(200):
        row = grid[y]
        for gx in range(20):
            p0 = p1 = p2 = p3 = 0
            x0 = gx * 16
            for b in range(16):
                c = row[x0 + b]
                bit = 15 - b
                if c & 1:
                    p0 |= 1 << bit
                if c & 2:
                    p1 |= 1 << bit
                if c & 4:
                    p2 |= 1 << bit
                if c & 8:
                    p3 |= 1 << bit
            struct.pack_into(">HHHH", out, off, p0, p1, p2, p3)
            off += 8
    return bytes(out)


def draw_text(grid: list[list[int]], x: int, y: int, text: str, fg: int, shadow: int | None = None) -> None:
    """Draw 8x8 monospace string onto pixel grid."""
    for idx, ch in enumerate(text):
        glyph = FONT_8X8[ch]
        cx = x + idx * 8
        for ry, bits in enumerate(glyph):
            py = y + ry
            if not (0 <= py < 200):
                continue
            for rx in range(8):
                if bits & (0x80 >> rx):
                    px = cx + rx
                    if shadow is not None and 0 <= px + 1 < 320 and py + 1 < 200:
                        grid[py + 1][px + 1] = shadow
                    if 0 <= px < 320:
                        grid[py][px] = fg


def clean_title_screen(src: Path, dst: Path, fg_color: int, shadow_color: int | None) -> None:
    """Strip (cr) B.O.S.S. line from NEOchrome screen and add ENHANCED BY DAD_PRG V1.0."""
    raw = src.read_bytes()
    grid = decode_neo_pixels(raw)
    bg = grid[0][0]
    for y in range(138, 156):
        grid[y] = [bg] * 320
    credit = "ENHANCED BY DAD_PRG V1.0"
    cx = (320 - len(credit) * 8) // 2
    draw_text(grid, cx, 143, credit, fg_color, shadow=shadow_color)
    dst.write_bytes(raw[:128] + encode_planar(grid))


def packbits_rle(data: bytes) -> bytes:
    """Compress bytes using PackBits RLE (0x80 terminates stream)."""
    out = bytearray()
    n = len(data)
    i = 0
    while i < n:
        # Check for run of >= 3 identical bytes
        run = 1
        while i + run < n and run < 128 and data[i + run] == data[i]:
            run += 1
        if run >= 3:
            out.append((256 - (run - 1)) & 0xFF)  # -(run - 1) as signed byte
            out.append(data[i])
            i += run
            continue
        # Otherwise collect literal run up to 128 bytes
        lit_start = i
        i += 1
        while i < n and (i - lit_start) < 128:
            if i + 2 < n and data[i] == data[i + 1] == data[i + 2]:
                break
            i += 1
        lit_len = i - lit_start
        out.append(lit_len - 1)
        out.extend(data[lit_start:i])
    out.append(0x80)
    return bytes(out)


def build_menu_art(e0_path: Path, out_inc: Path) -> None:
    """Build 320x200 16-colour launcher artwork and emit patches/menu_art.inc."""
    pal = [
        0x000,  # 0: deep black space
        0x002,  # 1: subtle dark space blue
        0x224,  # 2: dim stars / panel shadow
        0x445,  # 3: panel dark bevel
        0x556,  # 4: panel mid metallic
        0x777,  # 5: bright white text / stars
        0x770,  # 6: Novagen bright yellow (MERCENARY + globe)
        0x640,  # 7: warm gold (BY PAUL WOAKES)
        0x710,  # 8: Novagen red
        0x136,  # 9: selected menu bar blue
        0x257,  # 10: selected menu bar highlight
        0x040,  # 11: Targ green accent
        0x511,  # 12: Second City red accent
        0x334,  # 13: menu row fill
        0x666,  # 14: footer grey
        0x763,  # 15: gold selector arrow
    ]

    grid = [[0] * 320 for _ in range(200)]

    # Deterministic starfield across upper space backdrop
    seed = 0x13579BDF
    for _ in range(95):
        seed = (seed * 1664525 + 1013904223) & 0xFFFFFFFF
        sx = (seed >> 16) % 320
        seed = (seed * 1664525 + 1013904223) & 0xFFFFFFFF
        sy = (seed >> 16) % 125
        grid[sy][sx] = 5 if (seed & 3) == 0 else 2

    # Lift NOVAGEN + MERCENARY + wireframe globe + BY PAUL WOAKES from E0 (y=0..133)
    e0_grid = decode_neo_pixels(e0_path.read_bytes())
    e0_map = {
        2: 8,   # NOVAGEN red -> 8
        3: 6,   # MERCENARY / globe yellow -> 6
        6: 6,
        4: 7,   # warm gold -> 7
        8: 1,   # dark outline -> 1
        9: 1,
    }
    for y in range(134):
        src_row = e0_grid[y]
        dst_row = grid[y]
        for x in range(320):
            mapped = e0_map.get(src_row[x])
            if mapped is not None:
                dst_row[x] = mapped

    # Metallic Benson-style panel frame (x=28..291, y=136..180)
    px0, px1, py0, py1 = 28, 291, 136, 180
    for y in range(py0, py1 + 1):
        for x in range(px0, px1 + 1):
            grid[y][x] = 4
    # Outer bevel
    for x in range(px0, px1 + 1):
        grid[py0][x] = 5
        grid[py0 + 1][x] = 4
        grid[py1 - 1][x] = 2
        grid[py1][x] = 2
    for y in range(py0, py1 + 1):
        grid[y][px0] = 5
        grid[y][px0 + 1] = 4
        grid[y][px1 - 1] = 2
        grid[y][px1] = 2
    # Inner dark recessed well
    for y in range(py0 + 4, py1 - 3):
        for x in range(px0 + 4, px1 - 3):
            grid[y][x] = 3

    # Two game selection rows (aligned to 16px word boundaries on left/right for clean selector)
    # Row 0: y=142..154, Row 1: y=158..170
    for ry0, ry1, accent in ((142, 154, 11), (158, 170, 12)):
        for y in range(ry0, ry1 + 1):
            for x in range(36, 284):
                grid[y][x] = 13
        for y in range(ry0 + 2, ry1 - 1):
            for x in range(38, 42):
                grid[y][x] = accent

    draw_text(grid, 64, 145, "1.  ESCAPE FROM TARG", 5, shadow=0)
    draw_text(grid, 64, 161, "2.  THE SECOND CITY", 5, shadow=0)

    footer = "TAB: 3D/WIRE  ENHANCED BY DAD_PRG V1.0"
    fx = (320 - len(footer) * 8) // 2
    draw_text(grid, fx, 187, footer, 14)

    rle = packbits_rle(encode_planar(grid))
    lines = [
        "; Auto-generated by tools/gen_menu_art.py — do not edit by hand",
        "menu_pal:",
        "    dc.w    " + ",".join(f"${c:04x}" for c in pal),
        f"menu_art_rle: ; {len(rle)} bytes (32000 uncompressed)",
    ]
    for off in range(0, len(rle), 16):
        chunk = rle[off : off + 16]
        lines.append("    dc.b    " + ",".join(f"${b:02x}" for b in chunk))
    lines.append("    even")
    out_inc.write_text("\n".join(lines) + "\n")
    print(f"Generated {out_inc} ({len(rle)} bytes RLE)")


def generate_all(extracted_dir: Path = EXTRACTED_DIR, build_dir: Path = BUILD_DIR, patches_dir: Path = PATCHES_DIR) -> None:
    build_dir.mkdir(parents=True, exist_ok=True)
    clean_title_screen(extracted_dir / "E0", build_dir / "E0", fg_color=4, shadow_color=8)
    clean_title_screen(extracted_dir / "S0", build_dir / "S0", fg_color=3, shadow_color=2)
    build_menu_art(extracted_dir / "E0", patches_dir / "menu_art.inc")


if __name__ == "__main__":
    generate_all()
