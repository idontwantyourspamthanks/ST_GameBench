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
    BG_COLOR = (224, 224, 218, 255)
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

    f_main = load_font(FONT_SANS, 62)
    f_dual = load_font(FONT_SANS, 44)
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
        ("GRAVE", 1.0, 1.0, "dual", "`", "_"),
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
        ("APOSTROPHE", 1.0, 1.0, "dual", '"', "'"),
        ("RETURN", 1.75, 2.0, "return", "Return", ""),
        ("HASH", 1.0, 1.0, "quad", "| ~", "# @"),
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
            draw.text((x0 + 22, y0 + 20), t1, font=f_main, fill=LEGEND_COLOR)
        elif style == "dual":
            draw.text((x0 + 22, y0 + 18), t1, font=f_dual, fill=LEGEND_COLOR)
            draw.text((x0 + 22, y0 + 86), t2, font=f_dual, fill=LEGEND_COLOR)
        elif style == "dual_top":
            draw.text((x0 + 24, y0 + 22), t1, font=f_dual, fill=LEGEND_COLOR)
        elif style == "quad":
            parts_top = t1.split(" ")
            parts_bot = t2.split(" ")
            draw.text((x0 + 22, y0 + 18), parts_top[0], font=f_dual, fill=LEGEND_COLOR)
            draw.text((x0 + 88, y0 + 18), parts_top[1], font=f_dual, fill=LEGEND_COLOR)
            draw.text((x0 + 22, y0 + 86), parts_bot[0], font=f_dual, fill=LEGEND_COLOR)
            draw.text((x0 + 88, y0 + 86), parts_bot[1], font=f_dual, fill=LEGEND_COLOR)
        elif style == "word":
            draw.text((x0 + 22, y0 + 22), t1, font=f_word, fill=LEGEND_COLOR)
        elif style == "two_line":
            draw.text((x0 + 20, y0 + 18), t1, font=f_small, fill=LEGEND_COLOR)
            draw.text((x0 + 20, y0 + 54), t2, font=f_small, fill=LEGEND_COLOR)
        elif style == "arrow":
            draw.text((x0 + 38, y0 + 32), t1, font=f_arrow, fill=LEGEND_COLOR)
        elif style == "return":
            # Inverted-L Return: legend sits on the lower-left arm
            draw.text((x0 + 22, y0 + UNIT_PX + 22), t1, font=f_word, fill=LEGEND_COLOR)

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
    BG_COLOR = (172, 175, 174, 255)
    LEGEND_COLOR = (250, 250, 248, 255)

    img = Image.new("RGBA", (W, H), BG_COLOR)
    draw = ImageDraw.Draw(img)
    f_fkey = load_font(FONT_SANS_BOLD, 34)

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


def draw_atari_fuji(draw: ImageDraw.ImageDraw, x: int, y: int, h: int, fill):
    """Draw the iconic 3-prong Atari Fuji symbol (authentic narrow proportions)."""
    w = int(h * 0.82)
    cx = x + w // 2
    prong_w = max(4, int(w * 0.145))
    # Center vertical bar
    draw.rectangle([cx - prong_w // 2, y, cx + prong_w // 2, y + h], fill=fill)
    # Left & right sweeping prongs
    for side in (-1, 1):
        pts = []
        steps = 20
        for i in range(steps + 1):
            t = i / steps
            px_inner = cx + side * (prong_w * 0.85 + (t ** 2.2) * (w * 0.36))
            py = y + t * h
            pts.append((px_inner, py))
        for i in range(steps, -1, -1):
            t = i / steps
            px_outer = cx + side * (prong_w * 0.85 + prong_w * 1.05 + (t ** 2.2) * (w * 0.42))
            py = y + t * h
            pts.append((px_outer, py))
        draw.polygon(pts, fill=fill)


def draw_condensed_text(img: Image.Image, pos, text: str, font, fill, scale_x: float = 0.84):
    """Render horizontally condensed text onto an RGBA/L image without overlapping."""
    tmp = Image.new(img.mode, (1200, 400), 0 if img.mode == "L" else (0, 0, 0, 0))
    td = ImageDraw.Draw(tmp)
    td.text((10, 10), text, font=font, fill=fill)
    bbox = tmp.getbbox()
    if not bbox:
        return
    crop = tmp.crop(bbox)
    new_w = max(1, int(round(crop.width * scale_x)))
    condensed = crop.resize((new_w, crop.height), Image.Resampling.LANCZOS)
    if img.mode == "RGBA":
        img.paste(condensed, pos, condensed)
    else:
        img.paste(condensed, pos)


def generate_badge_textures():
    """
    2048x512 brushed aluminum badge textures for the Atari 520STFM badge:
    - badge_color.png
    - badge_metallic.png
    - badge_roughness.png
    - badge_bump.png
    """
    W, H = 2048, 512

    # Base brushed aluminum
    color = Image.new("RGBA", (W, H), (204, 207, 210, 255))
    metallic = Image.new("L", (W, H), 235)
    roughness = Image.new("L", (W, H), 78)
    bump = Image.new("L", (W, H), 128)

    # Horizontal brushed streaks
    rng = random.Random(1040)
    c_px = color.load()
    r_px = roughness.load()
    b_px = bump.load()
    for y in range(H):
        line_delta = rng.randint(-7, 7)
        for x in range(0, W, 2):
            v = line_delta + rng.randint(-3, 3)
            c_px[x, y] = (204 + v, 207 + v, 210 + v, 255)
            c_px[x + 1, y] = c_px[x, y]
            r_px[x, y] = max(40, min(140, 78 + v * 2))
            r_px[x + 1, y] = r_px[x, y]
            b_px[x, y] = max(90, min(170, 128 + v))
            b_px[x + 1, y] = b_px[x, y]

    d_col = ImageDraw.Draw(color)
    d_met = ImageDraw.Draw(metallic)
    d_rgh = ImageDraw.Draw(roughness)
    d_bmp = ImageDraw.Draw(bump)

    # Raised bright silver Atari Fuji logo on the left (clear of '/' left slant)
    fuji_x, fuji_y, fuji_h = 235, 145, 222
    draw_atari_fuji(d_col, fuji_x, fuji_y, fuji_h, (242, 245, 248, 255))
    draw_atari_fuji(d_met, fuji_x, fuji_y, fuji_h, 252)
    draw_atari_fuji(d_rgh, fuji_x, fuji_y, fuji_h, 42)
    draw_atari_fuji(d_bmp, fuji_x, fuji_y, fuji_h, 220)

    # Atari blue wordmark (condensed, clean gap after Fuji right prong)
    f_atari = load_font(FONT_SANS_BOLD, 235)
    atari_pos = (460, 165)
    ATARI_BLUE = (24, 78, 166, 255)
    draw_condensed_text(color, atari_pos, "ATARI", f_atari, ATARI_BLUE, scale_x=0.84)
    # For L-mode masks, draw condensed mask onto a temp and composite where mask > 0
    for target_img, val in [(metallic, 25), (roughness, 95), (bump, 140)]:
        m_tmp = Image.new("L", (W, H), 0)
        draw_condensed_text(m_tmp, atari_pos, "ATARI", f_atari, 255, scale_x=0.84)
        target_img.paste(val, (0, 0), m_tmp)

    # Raised bright silver "520ST" + superscript "FM"
    f_model = load_font(FONT_SANS_BOLD, 195)
    f_sup = load_font(FONT_SANS_BOLD, 82)
    SILVER = (242, 245, 248, 255)

    model_pos = (1165, 152)
    sup_pos = (1735, 154)

    for pos, txt, fnt in [(model_pos, "520ST", f_model), (sup_pos, "FM", f_sup)]:
        d_col.text(pos, txt, font=fnt, fill=SILVER)
        d_met.text(pos, txt, font=fnt, fill=255)
        d_rgh.text(pos, txt, font=fnt, fill=38)
        d_bmp.text(pos, txt, font=fnt, fill=230)

    bump = bump.filter(ImageFilter.GaussianBlur(radius=1.2))

    color.save(TEX_DIR / "badge_color.png")
    metallic.save(TEX_DIR / "badge_metallic.png")
    roughness.save(TEX_DIR / "badge_roughness.png")
    bump.save(TEX_DIR / "badge_bump.png")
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
    generate_badge_textures()
    generate_rear_panel_bump()
