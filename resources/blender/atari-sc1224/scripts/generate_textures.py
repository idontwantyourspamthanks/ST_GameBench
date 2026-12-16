#!/usr/bin/env python3
"""
Generate authentic high-resolution PBR textures for the Atari SC1224 RGB CRT Monitor:
  - sc1224_badge_{color,metallic,roughness,bump}.png (2048x180)
  - sc1224_rear_label.png (2048x640)
  - sc1224_side_controls.png (512x1024 RGBA silkscreen)
"""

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
FONT_MONO = "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf"


def load_font(path: str, size: int) -> ImageFont.FreeTypeFont:
    p = Path(path)
    if not p.exists():
        p = Path(FONT_DEJAVU_BOLD)
    return ImageFont.truetype(str(p), size)


def draw_atari_fuji(draw: ImageDraw.ImageDraw, x: int, y: int, h: int, fill):
    w = int(h * 0.82)
    cx = x + w // 2
    prong_w = max(3, int(w * 0.145))
    draw.rectangle([cx - prong_w // 2, y, cx + prong_w // 2, y + h], fill=fill)
    for side in (-1, 1):
        pts = []
        steps = 20
        for i in range(steps + 1):
            t = i / steps
            px_inner = cx + side * (prong_w * 0.85 + (t ** 2.2) * (w * 0.36))
            pts.append((px_inner, y + t * h))
        for i in range(steps, -1, -1):
            t = i / steps
            px_outer = cx + side * (prong_w * 0.85 + prong_w * 1.05 + (t ** 2.2) * (w * 0.42))
            pts.append((px_outer, y + t * h))
        draw.polygon(pts, fill=fill)


def draw_condensed_text(img: Image.Image, pos, text: str, font, fill, scale_x: float = 0.82):
    tmp = Image.new(img.mode, (1600, 400), 0 if img.mode == "L" else (0, 0, 0, 0))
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
    """2048x180 brushed aluminum front parallelogram badge: [Fuji] ATARI   SC1224."""
    W, H = 2048, 180
    color = Image.new("RGBA", (W, H), (206, 209, 212, 255))
    metallic = Image.new("L", (W, H), 255)
    roughness = Image.new("L", (W, H), 80)
    bump = Image.new("L", (W, H), 128)

    rng = random.Random(1224)
    c_px, r_px, b_px = color.load(), roughness.load(), bump.load()
    for y in range(H):
        line_delta = rng.randint(-6, 6)
        for x in range(0, W - 1, 2):
            v = line_delta + rng.randint(-3, 3)
            c_px[x, y] = (184 + v, 188 + v, 190 + v, 255)
            c_px[x + 1, y] = c_px[x, y]
            r_px[x, y] = max(45, min(140, 80 + v * 2))
            r_px[x + 1, y] = r_px[x, y]
            b_px[x, y] = max(95, min(165, 128 + v))
            b_px[x + 1, y] = b_px[x, y]

    d_col = ImageDraw.Draw(color)
    d_met = ImageDraw.Draw(metallic)
    d_rgh = ImageDraw.Draw(roughness)
    d_bmp = ImageDraw.Draw(bump)

    # Fuji symbol (clear of '/' left slant)
    fx, fy, fh = 225, 36, 108
    SILVER = (244, 247, 250, 255)
    draw_atari_fuji(d_col, fx, fy, fh, SILVER)
    draw_atari_fuji(d_met, fx, fy, fh, 0)
    draw_atari_fuji(d_rgh, fx, fy, fh, 82)
    draw_atari_fuji(d_bmp, fx, fy, fh, 220)

    # Blue condensed ATARI wordmark
    f_atari = load_font(FONT_SANS_BOLD, 118)
    ATARI_BLUE = (22, 76, 165, 255)
    draw_condensed_text(color, (340, 40), "ATARI", f_atari, ATARI_BLUE, scale_x=0.78)
    for target_img, val in [(metallic, 0), (roughness, 95), (bump, 140)]:
        m_tmp = Image.new("L", (W, H), 0)
        draw_condensed_text(m_tmp, (340, 40), "ATARI", f_atari, 255, scale_x=0.78)
        target_img.paste(val, (0, 0), m_tmp)

    # White screen-printed SC1224 on the right
    f_sc = load_font(FONT_SANS_BOLD, 112)
    f_num = load_font(FONT_SANS, 112)
    sc_pos = (1280, 38)
    num_pos = (1425, 38)
    for pos, txt, fnt, sx in [(sc_pos, "SC", f_sc, 0.90), (num_pos, "1224", f_num, 0.92)]:
        draw_condensed_text(color, pos, txt, fnt, SILVER, scale_x=sx)
        for target_img, val in [(metallic, 0), (roughness, 82), (bump, 230)]:
            m_tmp = Image.new("L", (W, H), 0)
            draw_condensed_text(m_tmp, pos, txt, fnt, 255, scale_x=sx)
            target_img.paste(val, (0, 0), m_tmp)

    # Subtle dark hairline border inset 8px from top/bottom
    d_col.line([(0, 8), (W, 8)], fill=(120, 124, 128, 255), width=4)
    d_col.line([(0, H - 9), (W, H - 9)], fill=(120, 124, 128, 255), width=4)

    bump = bump.filter(ImageFilter.GaussianBlur(radius=1.0))
    color.save(TEX_DIR / "sc1224_badge_color.png")
    metallic.save(TEX_DIR / "sc1224_badge_metallic.png")
    roughness.save(TEX_DIR / "sc1224_badge_roughness.png")
    bump.save(TEX_DIR / "sc1224_badge_bump.png")
    print("Saved sc1224_badge_* textures")


def generate_rear_label():
    """2048x640 sage-grey rear spec plate modeled after dsc_0057-2.webp."""
    W, H = 2048, 640
    BG = (164, 168, 161, 255)
    FG = (232, 235, 230, 255)
    STAMP = (24, 24, 24, 255)

    img = Image.new("RGBA", (W, H), BG)
    d = ImageDraw.Draw(img)

    # Subtle dark outline border
    d.rounded_rectangle([6, 6, W - 7, H - 7], radius=16, outline=(110, 114, 108, 255), width=4)

    # Left: Fuji + ATARI®
    draw_atari_fuji(d, 130, 42, 78, FG)
    f_atari = load_font(FONT_SANS_BOLD, 78)
    draw_condensed_text(img, (210, 48), "ATARI", f_atari, FG, scale_x=0.80)
    f_reg = load_font(FONT_SANS, 22)
    d.text((395, 45), "®", font=f_reg, fill=FG)

    f_bold = load_font(FONT_SANS_BOLD, 30)
    f_med = load_font(FONT_SANS, 26)
    f_stamp = load_font(FONT_MONO, 36)
    f_stamp_sm = load_font(FONT_MONO, 28)

    d.text((130, 145), "MODEL NO: SC1224", font=f_bold, fill=FG)
    d.text((130, 200), "POWER:  220V ~  50Hz  0.4A", font=f_med, fill=FG)
    d.text((130, 244), "SERIAL NO:", font=f_med, fill=FG)
    d.text((345, 236), "N1664003973", font=f_stamp, fill=STAMP)

    d.text((130, 294), "ATARI CORP", font=f_med, fill=FG)
    d.text((130, 326), "1196 BORREGAS AVENUE SUNNYVALE", font=f_med, fill=FG)
    d.text((130, 358), "CA 94086", font=f_med, fill=FG)
    d.text((130, 405), "MANUFACTURED:", font=f_med, fill=FG)
    d.text((425, 368), "JUNE 1986", font=f_stamp_sm, fill=STAMP)
    d.text((130, 475), "MADE IN KOREA", font=f_med, fill=FG)

    # Right: German DBP / X-ray notice box
    d.rounded_rectangle([1115, 165, 1955, 575], radius=24, outline=FG, width=4)
    f_ger = load_font(FONT_SANS, 30)
    lines = [
        ("FUNKENSTÖRT NACH", 190),
        ("DBP-VERFÜGUNG 1046/84.", 234),
        ("DIE IN DEM GERÄT ENTSTEHENDE", 316),
        ("RÖNTGENSTRAHLUNG IST", 360),
        ("AUSREICHEND ABGESCHIRMT.", 404),
        ("ORTSDOSISLEISTUNG", 448),
        ("KLEINER ALS 10 uR/h.", 492),
    ]
    for txt, yy in lines:
        d.text((1150, yy), txt, font=f_ger, fill=FG)

    out = TEX_DIR / "sc1224_rear_label.png"
    img.save(out)
    print(f"Saved {out}")


def generate_side_controls_decal():
    """512x1024 RGBA transparent silkscreen labels for right-side thumbwheels."""
    W, H = 512, 1024
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    f = load_font(FONT_SANS_BOLD, 42)
    FG = (240, 242, 238, 240)
    # Aligned to thumbwheel Z heights (top=Brightness, mid=Contrast, bot=On/Volume)
    for txt, yy in [("Brightness", 200), ("Contrast", 490), ("On/Volume", 780)]:
        bbox = d.textbbox((0, 0), txt, font=f)
        tw = bbox[2] - bbox[0]
        d.text((W - tw - 28, yy), txt, font=f, fill=FG)
    out = TEX_DIR / "sc1224_side_controls.png"
    img.save(out)
    print(f"Saved {out}")


if __name__ == "__main__":
    generate_badge_textures()
    generate_rear_label()
    generate_side_controls_decal()
