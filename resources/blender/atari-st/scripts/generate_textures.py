#!/usr/bin/env python3
"""
Generate high-resolution graphic and PBR textures for the Atari 520STFM (UK QWERTY).
Outputs PNG textures and UV coordinate JSON manifests into ../textures/.
"""

import json
import math
import os
import random
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageFont

BASE_DIR = Path(__file__).resolve().parent.parent
TEX_DIR = BASE_DIR / "textures"
TEX_DIR.mkdir(parents=True, exist_ok=True)

FONT_SANS = "/usr/share/fonts/truetype/msttcorefonts/Arial.ttf"
FONT_SANS_BOLD = "/usr/share/fonts/truetype/msttcorefonts/Arial_Bold.ttf"
FONT_DEJAVU = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
FONT_DEJAVU_BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"


def load_font(path: str, size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(path, size)


def generate_keycaps_atlas():
    """
    4096x2048 texture atlas for all UK QWERTY keycaps.
    Each keycap gets a cell with clean off-white top surface and crisp dark-charcoal legends.
    Outputs keycaps_atlas.png and keycaps_uv.json (Blender V-up coordinates).
    """
    W, H = 4096, 2048
    # Clean factory-fresh Atari ST keycap off-white (slightly cool-neutral light grey)
    BG_COLOR = (210, 208, 201, 255)
    LEGEND_COLOR = (28, 28, 26, 255)

    img = Image.new("RGBA", (W, H), BG_COLOR)
    draw = ImageDraw.Draw(img)

    # Subtle micro-grain so the top surface isn't dead flat
    rng = random.Random(42)
    px = img.load()
    for _ in range(180000):
        x = rng.randrange(W)
        y = rng.randrange(H)
        d = rng.randint(-4, 4)
        px[x, y] = (
            max(0, min(255, BG_COLOR[0] + d)),
            max(0, min(255, BG_COLOR[1] + d)),
            max(0, min(255, BG_COLOR[2] + d)),
            255,
        )

    f_main = load_font(FONT_SANS_BOLD, 67)
    f_dual = load_font(FONT_SANS, 49)
    f_word = load_font(FONT_SANS, 34)
    f_small = load_font(FONT_SANS, 30)
    f_arrow = load_font(FONT_DEJAVU_BOLD, 66)

    # Key definitions: (id, unit_w, unit_h, style, top_text, bot_text)
    # style: 'alpha', 'dual', 'word', 'arrow', 'blank'
    keys = [
        # Row 1
        ("ESC", 1.0, 1.0, "word", "Esc", ""),
        ("1", 1.0, 1.0, "dual", "!", "1"),
        ("2", 1.0, 1.0, "dual", '"', "2"),
        ("3", 1.0, 1.0, "dual", "£", "3"),
        ("4", 1.0, 1.0, "dual", "$", "4"),
        ("5", 1.0, 1.0, "dual", "%", "5"),
        ("6", 1.0, 1.0, "dual", "^", "6"),
        ("7", 1.0, 1.0, "dual", "&", "7"),
        ("8", 1.0, 1.0, "dual", "*", "8"),
        ("9", 1.0, 1.0, "dual", "(", "9"),
        ("0", 1.0, 1.0, "dual", ")", "0"),
        ("MINUS", 1.0, 1.0, "dual", "_", "-"),
        ("EQUAL", 1.0, 1.0, "dual", "+", "="),
        ("GRAVE", 1.0, 1.0, "dual", "¯", "`"),
        ("BACKSPACE", 1.5, 1.0, "word", "Backspace", ""),
        # Row 2
        ("TAB", 1.5, 1.0, "word", "Tab", ""),
        ("Q", 1.0, 1.0, "alpha", "Q", ""),
        ("W", 1.0, 1.0, "alpha", "W", ""),
        ("E", 1.0, 1.0, "alpha", "E", ""),
        ("R", 1.0, 1.0, "alpha", "R", ""),
        ("T", 1.0, 1.0, "alpha", "T", ""),
        ("Y", 1.0, 1.0, "alpha", "Y", ""),
        ("U", 1.0, 1.0, "alpha", "U", ""),
        ("I", 1.0, 1.0, "alpha", "I", ""),
        ("O", 1.0, 1.0, "alpha", "O", ""),
        ("P", 1.0, 1.0, "alpha", "P", ""),
        ("LBRACKET", 1.0, 1.0, "dual", "{", "["),
        ("RBRACKET", 1.0, 1.0, "dual", "}", "]"),
        ("DELETE", 1.0, 1.0, "word", "Delete", ""),
        # Row 3
        ("CONTROL", 1.75, 1.0, "word", "Control", ""),
        ("A", 1.0, 1.0, "alpha", "A", ""),
        ("S", 1.0, 1.0, "alpha", "S", ""),
        ("D", 1.0, 1.0, "alpha", "D", ""),
        ("F", 1.0, 1.0, "alpha", "F", ""),
        ("G", 1.0, 1.0, "alpha", "G", ""),
        ("H", 1.0, 1.0, "alpha", "H", ""),
        ("J", 1.0, 1.0, "alpha", "J", ""),
        ("K", 1.0, 1.0, "alpha", "K", ""),
        ("L", 1.0, 1.0, "alpha", "L", ""),
        ("SEMICOLON", 1.0, 1.0, "dual", ":", ";"),
        ("APOSTROPHE", 1.0, 1.0, "dual", "@", "'"),
        ("RETURN", 1.75, 2.0, "return", "Return", ""),
        ("HASH", 1.0, 1.0, "dual", "~", "#"),
        # Row 4
        ("LSHIFT", 1.25, 1.0, "word", "Shift", ""),
        ("BACKSLASH", 1.0, 1.0, "dual", "|", "\\"),
        ("Z", 1.0, 1.0, "alpha", "Z", ""),
        ("X", 1.0, 1.0, "alpha", "X", ""),
        ("C", 1.0, 1.0, "alpha", "C", ""),
        ("V", 1.0, 1.0, "alpha", "V", ""),
        ("B", 1.0, 1.0, "alpha", "B", ""),
        ("N", 1.0, 1.0, "alpha", "N", ""),
        ("M", 1.0, 1.0, "alpha", "M", ""),
        ("COMMA", 1.0, 1.0, "dual", "<", ","),
        ("PERIOD", 1.0, 1.0, "dual", ">", "."),
        ("SLASH", 1.0, 1.0, "dual", "?", "/"),
        ("RSHIFT", 2.25, 1.0, "word", "Shift", ""),
        # Row 5
        ("ALTERNATE", 1.5, 1.0, "word", "Alternate", ""),
        ("SPACE", 9.0, 1.0, "blank", "", ""),
        ("CAPSLOCK", 1.5, 1.0, "word", "Caps Lock", ""),
        # Nav cluster
        ("HELP", 1.5, 1.0, "word", "Help", ""),
        ("UNDO", 1.5, 1.0, "word", "Undo", ""),
        ("INSERT", 1.0, 1.0, "word", "Insert", ""),
        ("UP", 1.0, 1.0, "arrow", "↑", ""),
        ("CLRHOME", 1.0, 1.0, "two_line", "Clr", "Home"),
        ("LEFT", 1.0, 1.0, "arrow", "←", ""),
        ("DOWN", 1.0, 1.0, "arrow", "↓", ""),
        ("RIGHT", 1.0, 1.0, "arrow", "→", ""),
        # Numpad
        ("KP_LPAREN", 1.0, 1.0, "dual_top", "(", ""),
        ("KP_RPAREN", 1.0, 1.0, "dual_top", ")", ""),
        ("KP_DIV", 1.0, 1.0, "dual_top", "/", ""),
        ("KP_MUL", 1.0, 1.0, "dual_top", "*", ""),
        ("KP_7", 1.0, 1.0, "dual_top", "7", ""),
        ("KP_8", 1.0, 1.0, "dual_top", "8", ""),
        ("KP_9", 1.0, 1.0, "dual_top", "9", ""),
        ("KP_MINUS", 1.0, 1.0, "dual_top", "−", ""),
        ("KP_4", 1.0, 1.0, "dual_top", "4", ""),
        ("KP_5", 1.0, 1.0, "dual_top", "5", ""),
        ("KP_6", 1.0, 1.0, "dual_top", "6", ""),
        ("KP_PLUS", 1.0, 1.0, "dual_top", "+", ""),
        ("KP_1", 1.0, 1.0, "dual_top", "1", ""),
        ("KP_2", 1.0, 1.0, "dual_top", "2", ""),
        ("KP_3", 1.0, 1.0, "dual_top", "3", ""),
        ("KP_ENTER", 1.0, 2.0, "word", "Enter", ""),
        ("KP_0", 2.0, 1.0, "dual_top", "0", ""),
        ("KP_DOT", 1.0, 1.0, "dual_top", ".", ""),
    ]

    UNIT_PX = 160
    PAD_PX = 24
    uv_map = {}

    cur_x = PAD_PX
    cur_y = PAD_PX
    row_max_h = 0

    for kid, uw, uh, style, t1, t2 in keys:
        cw = int(round(uw * UNIT_PX))
        ch = int(round(uh * UNIT_PX))
        if cur_x + cw + PAD_PX > W:
            cur_x = PAD_PX
            cur_y += row_max_h + PAD_PX
            row_max_h = 0
        row_max_h = max(row_max_h, ch)

        x0, y0, x1, y1 = cur_x, cur_y, cur_x + cw, cur_y + ch

        if style == "alpha":
            draw.text((x0 + 17, y0 + 10), t1, font=f_main, fill=LEGEND_COLOR)
        elif style == "dual":
            draw.text((x0 + 17, y0 + 8), t1, font=f_dual, fill=LEGEND_COLOR)
            draw.text((x0 + 17, y0 + 83), t2, font=f_dual, fill=LEGEND_COLOR)
        elif style == "dual_top":
            draw.text((x0 + 18, y0 + 12), t1, font=f_main, fill=LEGEND_COLOR)
        elif style == "word":
            draw.text((x0 + 17, y0 + 13), t1, font=f_word, fill=LEGEND_COLOR)
        elif style == "two_line":
            draw.text((x0 + 20, y0 + 18), t1, font=f_small, fill=LEGEND_COLOR)
            draw.text((x0 + 20, y0 + 54), t2, font=f_small, fill=LEGEND_COLOR)
        elif style == "arrow":
            draw.text((x0 + 17, y0 + 9), t1, font=f_arrow, fill=LEGEND_COLOR)
        elif style == "return":
            # Inverted-L Return: legend sits on the lower-left arm
            draw.text((x0 + 18, y0 + UNIT_PX + 12), t1, font=f_word, fill=LEGEND_COLOR)

        # Store Blender V-up normalized UV bounds (slight 2px inset to avoid bleed)
        inset = 2.0
        u0 = (x0 + inset) / W
        u1 = (x1 - inset) / W
        v1 = 1.0 - (y0 + inset) / H
        v0 = 1.0 - (y1 - inset) / H
        uv_map[kid] = [u0, v0, u1, v1]

        cur_x += cw + PAD_PX

    out_png = TEX_DIR / "keycaps_atlas.png"
    out_json = TEX_DIR / "keycaps_uv.json"
    img.save(out_png)
    out_json.write_text(json.dumps(uv_map, indent=2))
    print(f"Saved {out_png} and {out_json} ({len(uv_map)} keys)")


def generate_fkeys_atlas():
    """
    2048x256 atlas for F1-F10 parallelogram function keys.
    Cool silver-grey body with crisp white F1-F10 text.
    """
    W, H = 2048, 256
    BG_COLOR = (150, 154, 153, 255)
    LEGEND_COLOR = (250, 250, 248, 255)

    img = Image.new("RGBA", (W, H), BG_COLOR)
    draw = ImageDraw.Draw(img)
    f_fkey = load_font(FONT_SANS_BOLD, 42)

    cell_w = W // 10
    uv_map = {}
    for i in range(10):
        x0 = i * cell_w
        x1 = (i + 1) * cell_w
        label = f"F{i + 1}"
        # Placed near top-left of the parallelogram top face
        draw.text((x0 + 48, 30), label, font=f_fkey, fill=LEGEND_COLOR)
        uv_map[label] = [(x0 + 4) / W, 4 / H, (x1 - 4) / W, (H - 4) / H]

    out_png = TEX_DIR / "fkeys_atlas.png"
    out_json = TEX_DIR / "fkeys_uv.json"
    img.save(out_png)
    out_json.write_text(json.dumps(uv_map, indent=2))
    print(f"Saved {out_png} and {out_json}")


def badge_art(model):
    """Separate masks in the proportions of the photographed 1040STFM plate."""
    size = (3480, 352)
    white = Image.new("L", size)
    blue = Image.new("L", size)

    def polygon(img, points, fill=255):
        ImageDraw.Draw(img).polygon([(round(4*x), round(4*y)) for x,y in points], fill)

    # The Fuji flares sharply at the foot. Draw the two arms as mirrored curves.
    polygon(white, [(101,11),(111,11),(111,78),(101,78)])
    for sign in (-1,1):
        arm = []
        for i in range(81):
            t = i/80
            arm.append((106 + sign*(8 + 35*t**3), 11 + 66*(1-(1-t)**1.6)))
        for i in reversed(range(81)):
            t = i/80
            arm.append((106 + sign*(17 + 26*t**3), 11 + 55*(1-(1-t)**1.6)))
        polygon(white, arm)

    # The ATARI wordmark has shared spacing and a curved open leg on the R.
    for x in (162,236):
        polygon(blue, [(x,78),(x+18,13),(x+28,13),(x+46,78),(x+35,78),
                       (x+31,62),(x+15,62),(x+11,78)])
        polygon(blue, [(x+17,52),(x+23,28),(x+29,52)], 0)
    polygon(blue, [(205,13),(245,13),(245,23),(230,23),(230,78),
                   (220,78),(220,23),(205,23)])
    polygon(blue, [(288,78),(288,13),(310,13),(318,15),(324,21),(327,29),
                   (327,36),(324,44),(315,51),(328,78),(315,78),(301,46),
                   (311,41),(316,35),(316,29),(310,23),(299,23),(299,78)])
    polygon(blue, [(338,13),(349,13),(349,78),(338,78)])

    def lettering(text, left, right, top, height, bold):
        font = load_font(FONT_SANS_BOLD if bold else FONT_SANS, 340)
        mask = Image.new("L", (1400, 500))
        ImageDraw.Draw(mask).text((0,0), text, font=font, fill=255)
        mask = mask.crop(mask.getbbox()).resize((4*(right-left),4*height),Image.Resampling.LANCZOS)
        white.paste(mask, (4*left,4*top))

    number, suffix = model.split("ST")
    lettering(number, 507 if len(number)==4 else 543, 674, 12, 65, False)
    lettering("ST", 679, 780, 12, 65, True)
    lettering(suffix, 787, 824 if suffix=="FM" else 803, 12, 18, True)
    return white, blue


def generate_badge_textures(model):
    white, blue = badge_art(model)
    width, height = white.size
    color = Image.new("RGBA", white.size)
    metallic = Image.new("L", white.size, 255)
    roughness = Image.new("L", white.size)
    bump = Image.new("L", white.size)
    # Continuous satin aluminium under both the wordmark and model number.
    foil = (182, 190, 193)
    rng = random.Random(1040)
    for y in range(height):
        grain = rng.randint(-5,5)
        for x in range(0, width, 2):
            value = grain + rng.randint(-3,3)
            rgb = tuple(channel + value for channel in foil)
            for px in (x, x+1):
                color.putpixel((px, y), (*rgb, 255))
                roughness.putpixel((px, y), 140 + value)
                bump.putpixel((px,y), 125 + value)
    for mask, ink, relief in [(white, (246,247,245,255), 235), (blue, (9,58,146,255), 183)]:
        color.paste(ink, mask=mask)
        metallic.paste(0, mask=mask)
        roughness.paste(87, mask=mask)
        bump.paste(relief, mask=mask)
    prefix = "badge" if model == "520STFM" else "badge_" + model.lower()
    bump = bump.filter(ImageFilter.GaussianBlur(radius=1.2))

    color.save(TEX_DIR / f"{prefix}_color.png")
    metallic.save(TEX_DIR / f"{prefix}_metallic.png")
    roughness.save(TEX_DIR / f"{prefix}_roughness.png")
    bump.save(TEX_DIR / f"{prefix}_bump.png")
    print("Saved badge textures")


def generate_rear_panel_bump():
    """
    2048x256 subtle embossed labels for the rear I/O panel.
    """
    W, H = 2048, 256
    bump = Image.new("L", (W, H), 128)
    d = ImageDraw.Draw(bump)
    f_lbl = load_font(FONT_SANS, 26)

    # Approximate normalized X positions matching rear ports (left to right viewed from rear)
    labels = [
        (0.11, "Modem"),
        (0.25, "Printer"),
        (0.37, "Hard Disk"),
        (0.46, "Floppy Disk"),
        (0.55, "Television"),
        (0.64, "Monitor"),
        (0.74, "Power"),
        (0.86, "Power"),
        (0.94, "Reset"),
    ]
    for nx, text in labels:
        cx = int(nx * W)
        d.text((cx - 35, H - 48), text, font=f_lbl, fill=175)

    bump = bump.filter(ImageFilter.GaussianBlur(radius=0.8))
    bump.save(TEX_DIR / "rear_panel_bump.png")
    print("Saved rear_panel_bump.png")


if __name__ == "__main__":
    generate_keycaps_atlas()
    generate_fkeys_atlas()
    for model in ("520STFM", "1040STFM", "520STE", "1040STE"):
        generate_badge_textures(model)
    generate_rear_panel_bump()
