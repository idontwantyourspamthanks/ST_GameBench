"""Build the editor's planar object cards from the two FTL graphics banks."""

from collections import Counter
from pathlib import Path
import re
import struct

from PIL import Image, ImageFilter
import dm_dungeon_lib
from csb_graphics import records
from csb_convert import extract_st_file_s0, CSB_ST_D1

# ObjectInfo icon bytes in graphic 559. Index within a group is the DB type.
GROUPS = {4: (0, 27), 5: (2097, 46), 6: (2373, 58), 8: (1971, 21), 10: (2721, 53)}
# Keep the text, cursor and frame indices stable. In the full-screen picker
# these are a permutation of all sixteen full-light colours from #562.
PICK_ORDER = (10, 2, 3, 12, 5, 13, 9, 1, 0, 6, 7, 14, 4, 8, 11, 15)
CANVAS = (
    0x653,
    0x542,
    0x210,
    0x321,
    0x432,
    0x764,
    0x742,
    0x505,
    0x111,
    0x040,
    0x060,
    0x047,
    0x067,
    0x710,
    0x760,
    0x776,
)


def light(bank):
    return struct.unpack_from(">16H", bank[562], 1278)


def replacement(bank, index):
    # #558 has 13 sets of six brightnesses and two distance mappings.
    assert 1 <= index <= 13
    return struct.unpack_from(">H", bank[558], 650 + 14 * (index - 1))[0]


def species_colours(bank, species):
    # ST $E97A..$E9B4 calls $E042 with low nibble -> 9, high -> 10.
    colours = list(light(bank))
    changes = bank[558][832 + 12 * species + 11]
    for slot, index in ((9, changes & 15), (10, changes >> 4)):
        if index:
            colours[slot] = replacement(bank, index)
    return colours


def picker(bank, monsters):
    colours = [light(bank)[i] for i in PICK_ORDER]
    if monsters:
        # Mixed-species pages need violet and deep red as well. Trade two
        # mid-greys for these, keeping the greens and the remaining greys.
        colours[1] = replacement(bank, 8)
        colours[7] = replacement(bank, 11)
        colours[11] = replacement(bank, 5)  # Trolin / water elemental
    return colours


def nearest(colour, palette):
    def distance(k):
        return sum(
            (((colour >> shift) & 7) - ((palette[k] >> shift) & 7)) ** 2
            for shift in (8, 4, 0)
        )

    return min(range(16), key=distance)


def unpack(b):
    w, h = struct.unpack(">HH", b[:4])
    buf = bytearray()
    p = 4
    while p < len(b) and len(buf) < w * h:
        op, c = divmod(b[p], 16)
        p += 1
        if op < 8:
            buf.extend([c] * (op + 1))
            continue
        n = b[p]
        p += 1
        if op > 11:
            n = n * 256 + b[p]
            p += 1
        n += 1
        if op % 4 == 0:
            buf.extend([c] * n)
        elif op % 4 == 1:
            if n % 2:
                buf.append(c)
            for v in b[p : p + n // 2]:
                buf.extend(divmod(v, 16))
            p += n // 2
        elif op % 4 == 3:
            for _ in range(n):
                buf.append(buf[-w])
            buf.append(c)
        else:
            raise ValueError([op, p, n])
    assert len(buf) == w * h, (p, len(b), len(buf), w * h)
    return w, h, buf


def picture(data):
    width, height, pixels = unpack(data)
    return Image.frombytes("L", (width, height), bytes(pixels))


def planar(image, mask=None):
    data = bytearray()
    for y in range(image.height):
        for left in range(0, image.width, 16):
            planes = [0] * 4
            opaque = 0
            for x in range(left, left + 16):
                ink = image.getpixel((x, y))
                if mask is not None:
                    opaque = opaque * 2 + bool(mask.getpixel((x, y)))
                for i in range(4):
                    planes[i] = planes[i] * 2 + ((ink >> i) & 1)
            if mask is not None:
                data.extend(struct.pack(">H", opaque))
            data.extend(struct.pack(">4H", *planes))
    return bytes(data)


def fit(image, bg, size, limit):
    bounds = image.point(lambda c: int(c != bg)).getbbox()
    result = Image.new("L", (size, size), bg)
    if bounds:
        subject = image.crop(bounds)
        subject.thumbnail((limit, limit), Image.Resampling.NEAREST)
        result.paste(
            subject, ((size - subject.width) // 2, (size - subject.height) // 2)
        )
    return result


def inked(image, bg, source, palette, backdrop):
    lut = [nearest(c, palette) for c in source]
    lut[bg] = backdrop
    result = image.point(lut + [0] * 240)
    # Pairs such as $005/$004 and $505/$404 collapse to the same ink.
    # Shade the darker member with a quarter-tone of black at output
    # resolution. Leave exact matches (including inventory art) untouched.
    if lut[9] == lut[10] and source[9] != source[10] and bg not in (9, 10):
        darker = min((9, 10), key=lambda i: source[i])
        for y in range(image.height):
            for x in range((y & 1) * 2, image.width, 4):
                if image.getpixel((x, y)) == darker:
                    result.putpixel((x, y), 8)
    return result


def mini(image, bg, source):
    small = fit(image, bg, 16, 14)
    mask = small.point(lambda c: 255 if c != bg else 0)
    if not mask.getbbox():
        return None
    # A one-pixel ink keyline keeps light details legible on parchment.
    outline = mask.filter(ImageFilter.MaxFilter(3))
    pixels = inked(small, bg, source, CANVAS, 8)
    pixels.paste(0, mask=outline.point(lambda c: 255 - c))
    return planar(pixels, outline)


def inventory(sheets, icon):
    x, y = icon % 16 * 16, icon // 16 % 2 * 16
    return sheets[icon // 32].crop((x, y, x + 16, y + 16))


def cards(bank, sequel=False):
    names, name = [], ""
    for b in bank[556]:
        name += chr(b & 127)
        if b & 128:
            names.append(name)
            name = ""
    sheets = [picture(bank[i]) for i in range(42, 49)]
    monsters = {
        v: k[4:].replace("_", " ")
        for k, v in vars(dm_dungeon_lib).items()
        if k.startswith("MON_") and isinstance(v, int)
    }
    monsters.update({25: "WHITE LORD", 26: "GREY LORD"})
    if sequel:
        monsters[15] = "ARMOURED WORM"
    for db, (offset, count) in GROUPS.items():
        if db != 4:
            icons = bank[559][offset : offset + 6 * count : 6]
            frequency = Counter(names[icon] for icon in icons)
        for idx in range(count):
            if db == 4:
                pos = 832 + 12 * idx
                front = struct.unpack_from(">H", bank[558], pos)[0]
                bg = bank[558][pos + 10] & 15
                sprite = picture(bank[446 + front])
                source = species_colours(bank, idx)
                image = fit(sprite, bg, 32, 32)
                label = monsters[idx]
            else:
                icon = icons[idx]
                label = names[icon]
                if db == 6 and label in ("ROBE", "FINE ROBE"):
                    # ObjectInfo's allowed slots distinguish torso and legs.
                    slots = struct.unpack_from(">H", bank[559], offset + 6 * idx + 3)[0]
                    label += {8: " TOP", 16: " BOTTOM"}[slots & 0x18]
                elif frequency[label] > 1:
                    label += f" #{idx}"
                sprite = image = inventory(sheets, icon)
                bg, source = 12, light(bank)
            assert len(label) <= 17
            portrait = inked(image, bg, source, picker(bank, db == 4), 3)
            data = struct.pack("20s", label.encode("ascii")) + planar(portrait)
            yield db, data, mini(sprite, bg, source)
    # Scroll (open/closed) and chest have no type selector.
    for db, icon in ((7, 30), (7, 31), (9, 144)):
        yield db, b"", mini(inventory(sheets, icon), 12, light(bank))


def toolbar(bank):
    """Crop the map tiles to ten scanlines. Keep the button edges clear."""
    assets = (Path(__file__).resolve().parents[1] / "patches/dmmap_assets.inc").read_text()

    def tile(name, masked=False):
        block = assets.split(name + ":", 1)[1].split("\n\n", 1)[0]
        words = [int(w, 16) for w in re.findall(r"\$([0-9A-Fa-f]{4})", block)]
        image = Image.new("L", (16, 16), 5)
        stride = 5 if masked else 4
        for y in range(16):
            row = words[y * stride : (y + 1) * stride]
            for x in range(16):
                bit = 0x8000 >> x
                if not masked or row[0] & bit:
                    ink = sum(1 << i for i, w in enumerate(row[-4:]) if w & bit)
                    image.putpixel((x, y), {7: 3, 9: 1, 10: 15}.get(ink, ink))
        return image

    for name in ("wall", "floor", "door_ew_c", "stairs_up", "pit_open", "tele", "fake"):
        image = tile("tile_wall" if name == "fake" else "tile_" + name)
        if name == "fake":
            image.paste(12, (1, 4, 5, 8))
        yield planar(image.crop((0, 3, 16, 13)))

    arrow = tile("arrow_sprites", True)
    wire = tile("pad_overlay", True)
    wire.paste(12, (8, 7, 16, 9))
    wire.paste(2, (12, 6, 16, 10))
    wire.paste(12, (13, 7, 15, 9))
    chest = inventory([picture(bank[i]) for i in range(42, 49)], 144)
    for image in (arrow, wire, inked(chest, 12, light(bank), CANVAS, 5)):
        button = Image.new("L", (16, 10), 5)
        button.paste(image.resize((10, 10), Image.Resampling.NEAREST), (3, 0))
        yield planar(button)


def build_cards(drd, out):
    dm = records(drd.read_bytes()[0x82A2:])
    csb = (
        records(extract_st_file_s0(CSB_ST_D1, "GRAPHICS.DAT"))
        if CSB_ST_D1.exists()
        else dm
    )
    cards_blob, mini_blob = bytearray(), bytearray()
    offsets = {}
    with (out / "objects.inc").open("w") as f:

        def words(label, values):
            print(label + ": dc.w " + ",".join(map(str, values)), file=f)

        start = 0
        for db in range(12):
            n = GROUPS.get(db, (0, 0))[1]
            print(f"        dc.w {n},{start}", file=f)
            start += n * (532 if db == 4 else 148)
        print(f'PAL_BANK equ {start}\npal_cards: incbin "objects.bin"', file=f)
        words("ed_palette", CANVAS)
        print('tool_art: incbin "tools.bin"', file=f)
        (out / "tools.bin").write_bytes(b"".join(toolbar(dm)))
        for sequel, bank in enumerate((dm, csb)):
            rows = list(cards(bank, bool(sequel)))
            cards_blob.extend(b"".join(card for _, card, _ in rows))
            assert len(cards_blob) == (sequel + 1) * start
            words(f"pal_items{sequel}", picker(bank, False))
            words(f"pal_monsters{sequel}", picker(bank, True))
            for db in range(4, 11):
                table = []
                for group, _, art in rows:
                    if db != group:
                        continue
                    if art is None:
                        table.append(-1)
                        continue
                    if art not in offsets:
                        offsets[art] = len(mini_blob) // 160
                        mini_blob.extend(art)
                    table.append(offsets[art])
                words(f"mini_{sequel}_{db}", [len(table), *table])
        for sequel in (0, 1):
            print(
                "mini_list%d: dc.l " % sequel
                + ",".join(f"mini_{sequel}_{db}" for db in range(4, 11)),
                file=f,
            )
        print('mini_art: incbin "minis.bin"', file=f)
    (out / "objects.bin").write_bytes(cards_blob)
    (out / "minis.bin").write_bytes(mini_blob)
