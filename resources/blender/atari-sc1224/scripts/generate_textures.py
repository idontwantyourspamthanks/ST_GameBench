#!/usr/bin/env python3
"""
Generate authentic high-resolution PBR textures for the Atari SC1224 RGB CRT Monitor:
  - sc1224_badge_{color,metallic,roughness,bump}.png (2048x224)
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
    """Registered ink and foil maps for the 137 x 15 mm slanted nameplate."""
    size = (2048, 224)
    color = Image.new("RGB", size)
    metallic = Image.new("L", size, 255)
    roughness = Image.new("L", size)
    bump = Image.new("L", size)
    rng = random.Random(1224)
    for y in range(size[1]):
        grain = rng.randrange(-3,4)
        for x in range(size[0]):
            v = grain + rng.randrange(-2,3)
            color.putpixel((x,y), (215+v,214+v,205+v))
            roughness.putpixel((x,y), 125+2*v)
            bump.putpixel((x,y), 128+v)

    # One mask per ink keeps the metal continuous around the artwork.
    white = Image.new("L", size)
    blue = Image.new("L", size)
    draw_atari_fuji(ImageDraw.Draw(white), 188, 49, 126, 255)
    draw_condensed_text(blue, (357,46), "ATARI", load_font(FONT_SANS_BOLD,182), 255, .75)
    draw_condensed_text(white, (1310,47), "SC", load_font(FONT_SANS_BOLD,176), 255, .89)
    draw_condensed_text(white, (1540,47), "1224", load_font(FONT_SANS,176), 255, .79)
    for mask, rgb in [(white,(250,250,245)), (blue,(8,60,145))]:
        for image, value in [(color,rgb),(metallic,0),(roughness,99),(bump,170)]:
            image.paste(value, (0,0,*size), mask)
    for name, image in [("color",color),("metallic",metallic),("roughness",roughness),
                        ("bump",bump.filter(ImageFilter.GaussianBlur(.9)))]:
        image.save(TEX_DIR / f"sc1224_badge_{name}.png")


def generate_rear_label():
    """2048x640 sage-grey rear spec plate modeled after dsc_0057-2.webp."""
    W, H = 2048, 640
    BG = (151, 154, 144, 255)
    FG = (232, 235, 230, 255)
    STAMP = (24, 24, 24, 255)

    img = Image.new("RGBA", (W, H), BG)
    d = ImageDraw.Draw(img)

    # Subtle dark outline border
    d.rounded_rectangle([6, 6, W - 7, H - 7], radius=16, outline=(110, 114, 108, 255), width=4)

    # The left third of the Korean plate is unprinted.
    draw_atari_fuji(d, 773, 52, 92, FG)
    f_atari = load_font(FONT_SANS_BOLD, 116)
    draw_condensed_text(img, (881, 56), "ATARI", f_atari, FG, scale_x=0.80)
    f_reg = load_font(FONT_SANS, 22)
    d.text((1168, 54), "®", font=f_reg, fill=FG)

    f_bold = load_font(FONT_SANS_BOLD, 30)
    f_med = load_font(FONT_SANS, 26)
    f_stamp = load_font(FONT_MONO, 36)
    f_stamp_sm = load_font(FONT_MONO, 28)

    d.text((768, 171), "MODEL NO: SC1224", font=f_bold, fill=FG)
    d.text((768, 242), "POWER:  220V ~  50Hz  0.4A", font=f_med, fill=FG)
    d.text((768, 283), "SERIAL NO:", font=f_med, fill=FG)
    d.text((950, 276), "N1664003973", font=f_stamp, fill=STAMP)

    d.text((768, 337), "ATARI CORP", font=f_med, fill=FG)
    d.text((768, 373), "1196 BORREGAS AVENUE SUNNYVALE", font=f_med, fill=FG)
    d.text((768, 409), "CA 94086", font=f_med, fill=FG)
    d.text((768, 475), "MANUFACTURED:", font=f_med, fill=FG)
    d.text((1090, 420), "JUNE 1986", font=f_stamp_sm, fill=STAMP)
    d.text((768, 555), "MADE IN KOREA", font=f_med, fill=FG)

    # Right: German DBP / X-ray notice box
    d.rounded_rectangle([1440, 149, 1990, 573], radius=24, outline=FG, width=4)
    f_ger = load_font(FONT_SANS, 27)
    lines = [
        ("FUNKENTSTÖRT NACH", 190),
        ("DBP-VERFÜGUNG 1046/84.", 234),
        ("DIE IN DEM GERÄT ENTSTEHENDE", 316),
        ("RÖNTGENSTRAHLUNG IST", 360),
        ("AUSREICHEND ABGESCHIRMT.", 404),
        ("ORTSDOSISLEISTUNG", 448),
        ("KLEINER ALS 10 µR/h.", 492),
    ]
    for txt, yy in lines:
        d.text((1463, yy), txt, font=f_ger, fill=FG)

    out = TEX_DIR / "sc1224_rear_label.png"
    img.save(out)
    print(f"Saved {out}")


def generate_side_controls_decal():
    """512x1024 RGBA transparent silkscreen labels for right-side thumbwheels."""
    W, H = 512, 1024
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    f = load_font(FONT_SANS, 41)
    FG = (240, 242, 238, 240)
    # Aligned to thumbwheel Z heights (top=Brightness, mid=Contrast, bot=On/Volume)
    for txt, yy in [("Brightness", 194), ("Contrast", 512), ("On/Volume", 830)]:
        d.text((W - 14, yy), txt, font=f, fill=FG, anchor="rm")
    out = TEX_DIR / "sc1224_side_controls.png"
    img.save(out)
    print(f"Saved {out}")


if __name__ == "__main__":
    generate_badge_textures()
    generate_rear_label()
    generate_side_controls_decal()
