#!/usr/bin/env python3
"""Build Atari ST Degas .PI1 artwork for Dungeon Master Enhanced v2.0:
  - build/hd/FILES/TITLE.PI1   (32,034 B) — Pre-door DM + CSB diptych selector
  - build/hd/FILES/CSBDOOR.PI1 (32,034 B) — Authentic CSB Entrance Door w/ CHAOS

Also writes 2x nearest-neighbor inspection previews to work/dumps/:
  - work/dumps/title_preview.png
  - work/dumps/csb_door_preview.png
"""
from __future__ import annotations

import struct
from pathlib import Path
from PIL import Image

GAME_DIR = Path(__file__).resolve().parent.parent
ASSETS_DIR = GAME_DIR / "assets"
BUILD_FILES = GAME_DIR / "build" / "hd" / "FILES"
DUMP_DIR = GAME_DIR / "work" / "dumps"

# Exact 16-color Atari ST 9-bit palette ($0RGB) for TITLE.PI1
# Matches DMEDIT.PRG cursor_sprite (col 2 = dark outline, 14/15 = bright arrow)
TITLE_PAL_ST = [
    0x000,  #  0 black
    0x113,  #  1 deep midnight blue (CSB shadow)
    0x102,  #  2 dark violet-black (outline / recess)
    0x236,  #  3 CSB stone blue
    0x467,  #  4 CSB cyan crack glow
    0x321,  #  5 dark umber stone
    0x432,  #  6 mid dark sandstone
    0x543,  #  7 mid sandstone
    0x654,  #  8 light sandstone
    0x040,  #  9 dark emerald ivy
    0x161,  # 10 bright emerald ivy
    0x500,  # 11 deep crimson (Chaos glow / eye / ruby)
    0x721,  # 12 bright red-orange (Chaos lightning / ruby)
    0x641,  # 13 rich gold-amber (DM/CSB logo mid)
    0x762,  # 14 bright gold (logo highlight / menu cursor)
    0x777,  # 15 crisp white (specular / active text)
]

# Exact 16-color Atari ST 9-bit palette ($0RGB) for CSBDOOR.PI1
# Uses DM's -$168(a4) indices except index 5 = $210 (CSB dark cracked stone)
CSBDOOR_PAL_ST = [
    0x000,  #  0 black
    0x333,  #  1 dark grey skull
    0x444,  #  2 mid grey skull
    0x420,  #  3 brown wood/scroll
    0x654,  #  4 light sandstone lip
    0x210,  #  5 deep dark cracked stone (replaces DM green $060)
    0x040,  #  6 unused
    0x050,  #  7 unused
    0x432,  #  8 dark sandstone
    0x700,  #  9 bright crimson Chaos sigil
    0x543,  # 10 mid sandstone body
    0x321,  # 11 dark sandstone groove
    0x222,  # 12 charcoal skull shadow
    0x555,  # 13 light grey skull
    0x310,  # 14 deep rust threshold
    0x777,  # 15 pure white highlight
]

BAYER_2X2 = ((0, 2), (3, 1))

# Compact 5x7 bold bitmap font for crisp DUNGEON MASTER title & footer
FONT_5X7 = {
    "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
    "B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
    "C": ["01111", "10000", "10000", "10000", "10000", "10000", "01111"],
    "D": ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
    "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
    "F": ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
    "G": ["01111", "10000", "10000", "10111", "10001", "10001", "01110"],
    "H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
    "I": ["111", "010", "010", "010", "010", "010", "111"],
    "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
    "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
    "M": ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
    "N": ["10001", "11001", "10101", "10011", "10001", "10001", "10001"],
    "O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
    "P": ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
    "Q": ["01110", "10001", "10001", "10001", "10101", "10010", "01101"],
    "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
    "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
    "T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
    "U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
    "V": ["10001", "10001", "10001", "10001", "01010", "01010", "00100"],
    "W": ["10001", "10001", "10001", "10101", "10101", "11011", "10001"],
    "X": ["10001", "01010", "00100", "00100", "00100", "01010", "10001"],
    "Y": ["10001", "01010", "00100", "00100", "00100", "00100", "00100"],
    "0": ["01110", "10011", "10101", "10101", "11001", "10001", "01110"],
    "1": ["010", "110", "010", "010", "010", "010", "111"],
    "2": ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
    ":": ["0", "1", "0", "0", "0", "1", "0"],
    ".": ["0", "0", "0", "0", "0", "0", "1"],
    "&": ["01100", "10010", "01100", "10101", "10010", "10010", "01101"],
    "_": ["00000", "00000", "00000", "00000", "00000", "00000", "11111"],
    " ": ["000", "000", "000", "000", "000", "000", "000"],
}

# CSB-authentic 8px carved sandstone glyphs for CHAOS (matching PRISON/RESUME)
# '.' = transparent, 'B' = dark groove (11), '8' = mid bevel (8), '4' = bright lip (4)
CSB_GLYPHS = {
    "C": [
        ".8888.",
        "84..84",
        "84....",
        "84....",
        "84....",
        "84..8.",
        ".88884",
        "..44..",
    ],
    "H": [
        "8...8.",
        "84..84",
        "84..84",
        "888884",
        "84..84",
        "84..84",
        "84..84",
        "4...4.",
    ],
    "A": [
        "..88..",
        ".8484.",
        "84..84",
        "84..84",
        "888884",
        "84..84",
        "84..84",
        "4...4.",
    ],
    "O": [
        ".888..",
        "84.84.",
        "84..84",
        "84..84",
        "84..84",
        "84.84.",
        ".8884.",
        "..44..",
    ],
    "S": [
        ".8888.",
        "84..84",
        "84....",
        ".888..",
        "...84.",
        "8..84.",
        ".8884.",
        "..44..",
    ],
}

# CSB exact 14x14 recessed diamond socket captured from RESUME (y=78..91, x=243..258)
CSB_DIAMOND_ROWS = [
    ".....BB.......",
    "....B88B......",
    "...B8448B.....",
    "..B84AA48B....",
    ".B84AAAA48B...",
    "B84AAAAAA484..",
    "B8BAAAAAAAB84.",
    ".8BAAAAAAAB84.",
    "..8BAAAAAB84..",
    "...8BAAAB84...",
    "....8BAB84....",
    ".....8B84.....",
    "......84......",
]


def st_to_rgb(c: int) -> tuple[int, int, int]:
    r = ((c >> 8) & 7) * 255 // 7
    g = ((c >> 4) & 7) * 255 // 7
    b = (c & 7) * 255 // 7
    return (r, g, b)


def rgb_to_st(p: tuple[int, int, int]) -> int:
    return (round(p[0] * 7 / 255) << 8) | (round(p[1] * 7 / 255) << 4) | round(p[2] * 7 / 255)


def nearest_idx(rgb: tuple[int, int, int], pal_rgb: list[tuple[int, int, int]]) -> int:
    r, g, b = rgb
    best = 0
    bd = 10**9
    for i, (pr, pg, pb) in enumerate(pal_rgb):
        # Slightly higher green weight for crisp human luminance perception
        d = 3 * (r - pr) ** 2 + 4 * (g - pg) ** 2 + 2 * (b - pb) ** 2
        if d < bd:
            bd, best = d, i
    return best


def write_pi1(path: Path, pal_st: list[int], idx_buf: list[int]) -> None:
    """Write standard uncompressed 32,034-byte Atari ST Degas .PI1 file."""
    assert len(pal_st) == 16 and len(idx_buf) == 320 * 200
    out = bytearray(32034)
    struct.pack_into(">H", out, 0, 0)  # resolution 0 = ST Low 320x200x16
    for i, c in enumerate(pal_st):
        struct.pack_into(">H", out, 2 + i * 2, c)
    pos = 34
    for y in range(200):
        row = idx_buf[y * 320 : (y + 1) * 320]
        for grp in range(20):
            p0 = p1 = p2 = p3 = 0
            base = grp * 16
            for b in range(16):
                c = row[base + b]
                bit = 15 - b
                if c & 1: p0 |= 1 << bit
                if c & 2: p1 |= 1 << bit
                if c & 4: p2 |= 1 << bit
                if c & 8: p3 |= 1 << bit
            struct.pack_into(">HHHH", out, pos, p0, p1, p2, p3)
            pos += 8
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(bytes(out))


def save_preview(path: Path, pal_st: list[int], idx_buf: list[int], scale: int = 2) -> None:
    pal_rgb = [st_to_rgb(c) for c in pal_st]
    im = Image.new("RGB", (320, 200))
    im.putdata([pal_rgb[c] for c in idx_buf])
    if scale > 1:
        im = im.resize((320 * scale, 200 * scale), Image.NEAREST)
    path.parent.mkdir(parents=True, exist_ok=True)
    im.save(path)


def draw_text_idx(
    buf: list[int],
    text: str,
    x0: int,
    y0: int,
    col: int,
    scale: int = 1,
    gap: int = 1,
    shadow_col: int | None = None,
    shadow_dx: int = 1,
    shadow_dy: int = 1,
) -> int:
    def blit_pass(ox: int, oy: int, c: int) -> int:
        cx = ox
        for ch in text:
            gl = FONT_5X7.get(ch.upper(), FONT_5X7[" "])
            w = len(gl[0])
            for ry, row in enumerate(gl):
                for rx, bit in enumerate(row):
                    if bit == "1":
                        for sy in range(scale):
                            for sx in range(scale):
                                px = cx + rx * scale + sx
                                py = oy + ry * scale + sy
                                if 0 <= px < 320 and 0 <= py < 200:
                                    buf[py * 320 + px] = c
            cx += (w + gap) * scale
        return cx

    if shadow_col is not None:
        blit_pass(x0 + shadow_dx, y0 + shadow_dy, shadow_col)
    return blit_pass(x0, y0, col)


def text_width(text: str, scale: int = 1, gap: int = 1) -> int:
    w = 0
    for i, ch in enumerate(text):
        w += len(FONT_5X7.get(ch.upper(), FONT_5X7[" "])[0]) * scale
        if i + 1 < len(text):
            w += gap * scale
    return w


def build_csb_door() -> tuple[list[int], list[int]]:
    src = Image.open(ASSETS_DIR / "csb_door_base.png").convert("RGB")
    pal_rgb = [st_to_rgb(c) for c in CSBDOOR_PAL_ST]
    st_to_idx = {c: i for i, c in enumerate(CSBDOOR_PAL_ST)}

    buf = [0] * (320 * 200)
    for y in range(200):
        for x in range(320):
            p = src.getpixel((x, y))
            st = rgb_to_st(p)
            buf[y * 320 + x] = st_to_idx.get(st, nearest_idx(p, pal_rgb))

    # 1. Remove mouse cursor arrow overlapping PRISON's diamond socket (x=243..261, y=46..64)
    #    by restoring unobstructed diamond socket & local sandstone copied from RESUME (-33 px Y)
    for dy in range(13):
        ry = 79 + dy
        py = 46 + dy
        for dx in range(14):
            rx = 243 + dx
            px = 243 + dx
            if buf[py * 320 + px] in (0, 4, 10, 11) or (dx >= 1 and dy >= 1):
                buf[py * 320 + px] = buf[ry * 320 + rx]
    # Clean remaining bottom-right tip of the cursor shaft (y=56..65, x=249..263)
    for y in range(56, 66):
        for x in range(249, 264):
            c = buf[y * 320 + x]
            # Erase cursor arrow black outline & tan body inside its shaft bbox
            if c in (0, 4, 10, 11, 8, 5):
                if y == 60:
                    buf[y * 320 + x] = buf[60 * 320 + 266]
                elif y == 61:
                    buf[y * 320 + x] = buf[61 * 320 + 266]
                elif y >= 62:
                    buf[y * 320 + x] = buf[y * 320 + 268]
                elif x >= 256:
                    buf[y * 320 + x] = 10

    # 2. Clean sandstone patch inside x=240..308, y=108..126 so CHAOS reads naturally
    #    with zero harsh rectangle box (follows natural stone value 10 w/ sparse 8 pits)
    for y in range(108, 126):
        x_lo = 242 if y < 110 else (240 if y < 123 else 242)
        x_hi = 300 if y < 111 else (306 if y < 123 else 302)
        for x in range(x_lo, x_hi):
            c = buf[y * 320 + x]
            if c in (0, 5, 11, 8):
                buf[y * 320 + x] = 8 if (((x * 7 + y * 13) & 31) == 0) else 10

    # 3. Draw authentic CSB diamond socket for CHAOS at (243, 111)
    ch_map = {"B": 11, "8": 8, "4": 4, "A": 10}
    for ry, row in enumerate(CSB_DIAMOND_ROWS):
        for rx, ch in enumerate(row):
            if ch != ".":
                buf[(111 + ry) * 320 + (243 + rx)] = ch_map[ch]

    # 4. Etch "CHAOS" at (261, 114) using CSB's exact carved sandstone groove palette
    cx = 261
    for letter in "CHAOS":
        gl = CSB_GLYPHS[letter]
        for ry, row in enumerate(gl):
            for rx, ch in enumerate(row):
                if ch != ".":
                    buf[(114 + ry) * 320 + (cx + rx)] = ch_map[ch]
        cx += 8

    write_pi1(BUILD_FILES / "CSBDOOR.PI1", CSBDOOR_PAL_ST, buf)
    save_preview(DUMP_DIR / "csb_door_preview.png", CSBDOOR_PAL_ST, buf, scale=2)
    return CSBDOOR_PAL_ST, buf


def build_title_screen(csb_clean_buf: list[int] | None = None) -> tuple[list[int], list[int]]:
    dm_im = Image.open(ASSETS_DIR / "dm_door_base.png").convert("RGB")
    if csb_clean_buf is not None:
        cpal = [st_to_rgb(c) for c in CSBDOOR_PAL_ST]
        csb_im = Image.new("RGB", (320, 200))
        csb_im.putdata([cpal[c] for c in csb_clean_buf])
    else:
        csb_im = Image.open(ASSETS_DIR / "csb_door_base.png").convert("RGB")
    blue_im = Image.open(ASSETS_DIR / "csb_blue_stone.png").convert("RGB")
    logo_im = Image.open(ASSETS_DIR / "csb_title_logo.png").convert("RGB")

    pal_rgb = [st_to_rgb(c) for c in TITLE_PAL_ST]
    buf = [0] * (320 * 200)

    # First pass: build raw 320x200 RGB diptych
    canvas = Image.new("RGB", (320, 200), (0, 0, 0))
    # Jagged vertical arcane rift boundary x_split(y) around x=160
    split_x = [160 + ((y * 7 + (y // 5) * 13) % 7) - 3 for y in range(200)]

    # Left half: authentic DM Entrance Door (sandstone arch, gargoyle, emerald ivy, dragon-eye door)
    # Shift DM door slightly right (+18 px) so the gargoyle & left door eye sit richly in frame!
    for y in range(200):
        sx = split_x[y]
        for x in range(sx):
            src_x = min(319, max(0, x + 22))
            p = dm_im.getpixel((src_x, y))
            # Gently darken bottom third so the menu plinth pops dramatically
            if y >= 100:
                f = 0.62 if y >= 112 else (1.0 - 0.38 * (y - 100) / 12.0)
                p = (int(p[0] * f), int(p[1] * f), int(p[2] * f))
            elif y <= 40:
                # Slightly dim upper sky/arch for crisp title emblem contrast
                p = (int(p[0] * 0.78), int(p[1] * 0.78), int(p[2] * 0.78))
            canvas.putpixel((x, y), p)

    # Right half: authentic CSB cracked rune-etched stone door + 4 skulls w/ crimson Chaos sigil
    # Tinted subtly toward CSB's iconic midnight-blue Utility stone so both halves contrast vividly!
    for y in range(200):
        sx = split_x[y]
        for x in range(sx, 320):
            # Sample CSB door right side (rune circle, cracks, 4 skulls at top-right!)
            src_x = min(319, max(0, x - 10))
            sp = csb_im.getpixel((src_x, y))
            sst = rgb_to_st(sp)
            # Keep skulls, black cracks, and crimson Chaos sigil 100% crisp & untinted!
            if sst in (0x700, 0x333, 0x444, 0x555, 0x222, 0x777) or (sst == 0x000 and 180 <= src_x <= 255 and y <= 65):
                p = sp
            else:
                # Cool twilight-blue tint on CSB sandstone (preserves every single FTL crack & rune line!)
                r, g, b = sp
                lum = (r * 3 + g * 4 + b * 2) // 9
                f = 0.62 if y >= 108 else (0.78 if y <= 38 else 0.92)
                p = (
                    int(lum * 0.28 * f),
                    int(lum * 0.44 * f),
                    int(min(255, lum * 1.15 * f)),
                )
            canvas.putpixel((x, y), p)

    # Restore crisp un-shifted DM creeping emerald ivy along the far left edge (x=0..28, y=2..195)
    for y in range(2, 196):
        for x in range(28):
            dp = dm_im.getpixel((292 + x, y))
            dst = rgb_to_st(dp)
            if dst in (0x040, 0x050, 0x060):
                canvas.putpixel((x, y), dp)

    # Quantize diptych background cleanly to our 16-color ST palette w/ mild 2x2 ordered dither
    for y in range(200):
        b_row = BAYER_2X2[y & 1]
        for x in range(320):
            r, g, b = canvas.getpixel((x, y))
            d = (b_row[x & 1] - 1.5) * 4.0
            rgb = (
                max(0, min(255, int(r + d))),
                max(0, min(255, int(g + d))),
                max(0, min(255, int(b + d))),
            )
            buf[y * 320 + x] = nearest_idx(rgb, pal_rgb)

    # Crisp arcane golden-crimson vertical energy rift along split_x(y) (only above/below plinth!)
    for y in range(0, 200):
        if 104 <= y <= 182:
            continue
        sx = split_x[y]
        for ox, col in ((-2, 11), (-1, 12), (0, 14 if (y & 3) else 15), (1, 12), (2, 11)):
            px = sx + ox
            if 0 <= px < 320:
                if abs(ox) <= 1 or (((y * 17 + ox) & 7) < 5):
                    buf[y * 320 + px] = col

    # Upper emblem line 1: Bold chiseled golden "DUNGEON MASTER" (scale 2, tight 1px black outline!)
    dm_txt = "DUNGEON MASTER"
    tw = text_width(dm_txt, scale=2, gap=1)
    dx0 = (320 - tw) // 2
    for oy in (-1, 0, 1, 2):
        for ox in (-1, 0, 1, 2):
            if ox == 0 and oy == 0:
                continue
            draw_text_idx(buf, dm_txt, dx0 + ox, 15 + oy, 0, scale=2, gap=1)
    draw_text_idx(buf, dm_txt, dx0 + 1, 16, 11, scale=2, gap=1)
    draw_text_idx(buf, dm_txt, dx0, 15, 14, scale=2, gap=1)
    for y in range(15, 19):
        for x in range(dx0, dx0 + tw):
            if buf[y * 320 + x] == 14:
                buf[y * 320 + x] = 15

    # Clean symmetrical divider "&" accent between DM and CSB logos (y=35)
    for x in range(96, 152):
        buf[36 * 320 + x] = 0
        buf[35 * 320 + x] = 14
    for x in range(169, 225):
        buf[36 * 320 + x] = 0
        buf[35 * 320 + x] = 12
    draw_text_idx(buf, "&", 158, 32, 15, scale=1, gap=1, shadow_col=0)

    # Upper emblem line 2: Real scaled FTL "CHAOS STRIKES BACK" logo (from assets/csb_title_logo.png)!
    # Add tight 1px black drop shadow behind non-bg pixels for crisp contrast over the arcane rift
    logo_crop = logo_im.crop((1, 41, 313, 175)).resize((152, 56), Image.NEAREST)
    lx0 = (320 - 152) // 2
    ly0 = 41
    # Shadow pass
    for ly in range(56):
        for lx in range(152):
            if rgb_to_st(logo_crop.getpixel((lx, ly))) != 0x002:
                for sy in (0, 1):
                    for sx in (0, 1):
                        if 0 <= lx0 + lx + sx < 320 and 0 <= ly0 + ly + sy < 200:
                            buf[(ly0 + ly + sy) * 320 + (lx0 + lx + sx)] = 0
    # Foreground pass
    for ly in range(56):
        for lx in range(152):
            lst = rgb_to_st(logo_crop.getpixel((lx, ly)))
            if lst == 0x002:
                continue
            if lst == 0x772:
                c = 15
            elif lst == 0x651:
                c = 14
            elif lst in (0x541, 0x531):
                c = 13
            elif lst == 0x421:
                c = 5
            elif lst == 0x700:
                c = 12
            elif lst == 0x000:
                c = 0
            else:
                continue
            buf[(ly0 + ly) * 320 + (lx0 + lx)] = c

    # Lower carved stone menu plinth (x=42..277, y=104..182) — clean solid obsidian interior!
    px0, py0, px1, py1 = 42, 104, 277, 182
    for y in range(py0, py1 + 1):
        for x in range(px0, px1 + 1):
            if y == py0 or y == py1 or x == px0 or x == px1:
                buf[y * 320 + x] = 0
            elif y == py0 + 1 or x == px0 + 1:
                buf[y * 320 + x] = 8  # light top/left bevel
            elif y == py1 - 1 or x == px1 - 1:
                buf[y * 320 + x] = 5  # dark bottom/right bevel
            elif y == py0 + 2 or x == px0 + 2:
                buf[y * 320 + x] = 7 if ((x + y) & 3) else 6
            elif y == py1 - 2 or x == px1 - 2:
                buf[y * 320 + x] = 6 if ((x + y) & 3) else 5
            elif y == py0 + 3 or y == py1 - 3 or x == px0 + 3 or x == px1 + 3:
                buf[y * 320 + x] = 0
            else:
                buf[y * 320 + x] = 0  # pure crisp obsidian interior for maximum text pop!

    # Corner studs on stone plinth (gold/stone rivets at the 4 corners)
    for cx, cy in ((px0 + 5, py0 + 5), (px1 - 5, py0 + 5), (px0 + 5, py1 - 5), (px1 - 5, py1 - 5)):
        buf[cy * 320 + cx] = 14
        buf[cy * 320 + cx + 1] = 13
        buf[(cy + 1) * 320 + cx] = 13
        buf[(cy + 1) * 320 + cx + 1] = 5

    # Subtle dark footer bar & discreet credit line (y=188..199)
    for y in range(188, 199):
        for x in range(36, 284):
            buf[y * 320 + x] = 0
    credit = "V2.0 ENHANCED BY DAD_PRG"
    cw = text_width(credit, scale=1, gap=1)
    draw_text_idx(buf, credit, (320 - cw) // 2, 190, 7, scale=1, gap=1)

    write_pi1(BUILD_FILES / "TITLE.PI1", TITLE_PAL_ST, buf)
    save_preview(DUMP_DIR / "title_preview.png", TITLE_PAL_ST, buf, scale=2)
    return TITLE_PAL_ST, buf


def build_all() -> None:
    _, csb_buf = build_csb_door()
    build_title_screen(csb_buf)
    print(f"Built {BUILD_FILES / 'TITLE.PI1'} ({(BUILD_FILES / 'TITLE.PI1').stat().st_size:,} B)")
    print(f"Built {BUILD_FILES / 'CSBDOOR.PI1'} ({(BUILD_FILES / 'CSBDOOR.PI1').stat().st_size:,} B)")


if __name__ == "__main__":
    build_all()
