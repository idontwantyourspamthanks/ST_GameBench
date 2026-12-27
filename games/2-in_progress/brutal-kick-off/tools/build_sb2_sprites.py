#!/usr/bin/env python3
"""Build FILES/BKOSPR32.SPR and FILES/BKOSPR16.SPR from live Speedball 2 RAM dump.

Source: work/sb2_live_ram.bin
  - 147 x 32x32 sprites @ $01c0ea..$02e7ea (512B each, 4bpp ST planar)
  -  90 x 16x16 sprites @ $0193ea..$01c0ea (128B each, 4bpp ST planar)

Remaps Speedball 2 palette $00044e (1..15) -> KO2STE shared sprite palette (8..15, P3=1):
  8  = $07ca (warm gold / visor / skin / bright token accent)
  9  = $0000 (black outline / boots / armor seams)
  10 = $0335 (dark steel armor)
  11 = $0777 (bright chrome white / highlights)
  12 = KO2 Team A kit primary (preserved, NOT used by SB2 sprites!)
  13 = $0147 (Brutal Deluxe electric blue!)
  14 = $0556 (mid chrome / steel)
  15 = $0030 (dark drop shadow)

Output:
  build/game/FILES/BKOSPR32.SPR (76,544B):
    +0    (1280B): 147 x 8B headers [y_skip.w, trimmed_h.w, plane_flags.w, max_2col_skew.w] + padding
    +1280 (75264B): 147 x 512B plane-grouped 16B/row [MASK_L, MASK_R, P0_L, P0_R, P1_L, P1_R, P2_L, P2_R]
  build/game/FILES/BKOSPR16.SPR (23,040B):
    90 x 256B KO2STE 16x16 slot [y_skip.w, trimmed_h.w, flags.w, max_1col_skew.w, 16x(P0,P1,P2,MASK), pad]
  work/preview_sb2_spr32.png, work/preview_sb2_spr16.png
"""
from __future__ import annotations

import struct
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
RAM_PATH = ROOT / "work" / "sb2_live_ram.bin"
OUT_FILES = ROOT / "build" / "game" / "FILES"
WORK = ROOT / "work"

SPR32_ADDR, SPR32_COUNT = 0x01C0EA, 147
SPR16_ADDR, SPR16_COUNT = 0x0193EA, 90

# Shared KO2STE sprite palette (indices 8..15) in 12-bit STE 0x0RGB
SHARED_PAL_STE = {
    8: 0x07CA,   # warm skin / gold visor / accents
    9: 0x0000,   # black outline / boots
    10: 0x0335,  # dark steel armor
    11: 0x0777,  # bright chrome white
    12: 0x0611,  # preview placeholder for KO2 Team A kit primary (unused by SB2!)
    13: 0x0147,  # Brutal Deluxe electric blue
    14: 0x0556,  # mid chrome / steel
    15: 0x0030,  # dark drop shadow
}

# SB2 $00044e -> shared index (0 = transparent)
# SB2: 0=000 1=033 2=345 3=454 4=334 5=050 6=543 7=321 8=777 9=111 10=656 11=112 12=223 13=136 14=022 15=621
MAP_BLUE_PLAYER = {
    0: 0,
    1: 15,   # dark teal ground shadow -> drop shadow
    2: 14,   # steel highlight -> mid chrome
    3: 14,   # light greenish steel -> mid chrome
    4: 10,   # slate steel -> dark steel
    5: 8,    # neon green (dome/chuter glow!) -> bright gold/amber
    6: 8,    # face / skin / tan -> warm skin/gold
    7: 8,    # dark bronze/skin -> warm skin/gold
    8: 11,   # specular white -> bright chrome
    9: 9,    # black armor line -> black
    10: 11,  # pinkish specular -> bright chrome
    11: 9,   # dark indigo outline -> black
    12: 10,  # dark grey steel -> dark steel
    13: 13,  # blue -> Brutal Deluxe blue
    14: 15,  # darkest teal shadow -> drop shadow
    15: 13,  # helmet/shoulder team stripe -> Brutal Deluxe electric blue!
}

# For 16x16 items (star banks, red/blue letters, powerups, ball, tokens), preserve
# vibrant distinction: team-red letters/stars keep index 12? Wait: Team A could be any color,
# so keep Brutal Deluxe blue = 13, gold/green/glow = 8, chrome = 11/14, dark = 10/9/15.
MAP_ITEM16 = dict(MAP_BLUE_PLAYER)
MAP_ITEM16[15] = 8   # warm gold/orange glow on hot ball, red tokens, red stars


def ste4_to_8(v: int) -> int:
    return (((v & 7) << 1) | ((v >> 3) & 1)) * 17


def ste12_to_rgb(ste: int) -> tuple[int, int, int]:
    return (ste4_to_8((ste >> 8) & 0xF), ste4_to_8((ste >> 4) & 0xF), ste4_to_8(ste & 0xF))


def decode_4bpp(buf: bytes, off: int, w_words: int, h: int) -> list[list[int]]:
    rows = []
    for y in range(h):
        row = []
        for c in range(w_words):
            p0, p1, p2, p3 = struct.unpack_from(">4H", buf, off + y * w_words * 8 + c * 8)
            for b in range(16):
                bit = 15 - b
                v = ((p0 >> bit) & 1) | (((p1 >> bit) & 1) << 1) | (((p2 >> bit) & 1) << 2) | (((p3 >> bit) & 1) << 3)
                row.append(v)
        rows.append(row)
    return rows


def build_spr32(ram: bytes) -> bytes:
    hdr = bytearray(1280)
    body = bytearray(SPR32_COUNT * 512)
    pal_rgb = {k: ste12_to_rgb(v) for k, v in SHARED_PAL_STE.items()}
    cols = 16
    rows_n = (SPR32_COUNT + cols - 1) // cols
    sheet = Image.new("RGB", (cols * 34, rows_n * 34), (24, 48, 24))
    spx = sheet.load()

    for idx in range(SPR32_COUNT):
        raw = decode_4bpp(ram, SPR32_ADDR + idx * 512, 2, 32)
        # Remap players (0..119) to Brutal Deluxe blue; medics (120..129) keep blue chassis + white/gold beacon;
        # arena domes/chuters/ramps (130..146) use MAP_BLUE_PLAYER (5=green -> 8 bright gold, 13=blue).
        cmap = MAP_BLUE_PLAYER
        remapped = [[cmap[v] for v in r] for r in raw]
        # Make medic beacon (120..129) stand out with gold/white (already index 15 -> 13 or 8)
        if 120 <= idx <= 129:
            remapped = [[(8 if v == 15 else cmap[v]) for v in r] for r in raw]
        # Mask out Bounce Dome (135/136) opaque steel-floor square corners via corner BFS
        if idx in (135, 136):
            visited: set[tuple[int, int]] = set()
            queue = [(0, 0), (31, 0), (0, 31), (31, 31)]
            while queue:
                qx, qy = queue.pop()
                if (qx, qy) in visited or not (0 <= qx < 32 and 0 <= qy < 32):
                    continue
                if raw[qy][qx] != 2:
                    continue
                visited.add((qx, qy))
                remapped[qy][qx] = 0
                queue.extend(((qx + 1, qy), (qx - 1, qy), (qx, qy + 1), (qx, qy - 1)))

        # Compute y_skip, trimmed_h, plane_flags, max_2col_skew
        row_masks = []
        pflags = 0
        rightmost = -1
        for y in range(32):
            ml = mr = 0
            p0l = p0r = p1l = p1r = p2l = p2r = 0
            for x in range(32):
                c = remapped[y][x]
                if c == 0:
                    continue
                if x > rightmost:
                    rightmost = x
                sub = c - 8
                bit = 15 - (x & 15)
                if x < 16:
                    ml |= 1 << bit
                    if sub & 1:
                        p0l |= 1 << bit
                    if sub & 2:
                        p1l |= 1 << bit
                    if sub & 4:
                        p2l |= 1 << bit
                else:
                    mr |= 1 << bit
                    if sub & 1:
                        p0r |= 1 << bit
                    if sub & 2:
                        p1r |= 1 << bit
                    if sub & 4:
                        p2r |= 1 << bit
            if p0l or p0r:
                pflags |= 1
            if p1l or p1r:
                pflags |= 2
            if p2l or p2r:
                pflags |= 4
            row_masks.append((ml | mr, ml, mr, p0l, p0r, p1l, p1r, p2l, p2r))

        ys = [y for y in range(32) if row_masks[y][0]]
        if not ys:
            y_skip, trimmed_h, max_2col_skew = 0, 0, 15
        else:
            y_skip = ys[0]
            trimmed_h = ys[-1] - ys[0] + 1
            # Fits in 2 words (32 px) when rightmost + skew <= 31
            max_2col_skew = max(0, min(15, 31 - rightmost))

        struct.pack_into(">HHHH", hdr, idx * 8, y_skip, trimmed_h, pflags, max_2col_skew)
        base = idx * 512
        for y in range(32):
            _any, ml, mr, p0l, p0r, p1l, p1r, p2l, p2r = row_masks[y]
            struct.pack_into(">8H", body, base + y * 16, ml, mr, p0l, p0r, p1l, p1r, p2l, p2r)

        gx, gy = (idx % cols) * 34 + 1, (idx // cols) * 34 + 1
        for y in range(32):
            for x in range(32):
                c = remapped[y][x]
                if c:
                    spx[gx + x, gy + y] = pal_rgb[c]

    sheet.save(WORK / "preview_sb2_spr32.png")
    out = bytes(hdr + body)
    assert len(out) == 76544
    return out


def build_spr16(ram: bytes) -> bytes:
    out = bytearray(SPR16_COUNT * 256)
    pal_rgb = {k: ste12_to_rgb(v) for k, v in SHARED_PAL_STE.items()}
    cols = 15
    rows_n = (SPR16_COUNT + cols - 1) // cols
    sheet = Image.new("RGB", (cols * 18, rows_n * 18), (24, 48, 24))
    spx = sheet.load()

    for idx in range(SPR16_COUNT):
        raw = decode_4bpp(ram, SPR16_ADDR + idx * 128, 1, 16)
        # Normal ball (0..6) uses silver/chrome + gold core; electro ball (7..10) gold/white
        remapped = [[MAP_ITEM16[v] for v in r] for r in raw]

        ys = []
        rightmost = -1
        pflags = 0
        rows_data = []
        for y in range(16):
            p0 = p1 = p2 = m = 0
            for x in range(16):
                c = remapped[y][x]
                if c == 0:
                    continue
                if x > rightmost:
                    rightmost = x
                sub = c - 8
                bit = 15 - x
                m |= 1 << bit
                if sub & 1:
                    p0 |= 1 << bit
                if sub & 2:
                    p1 |= 1 << bit
                if sub & 4:
                    p2 |= 1 << bit
            if m:
                ys.append(y)
            if p0:
                pflags |= 1
            if p1:
                pflags |= 2
            if p2:
                pflags |= 4
            rows_data.append((p0, p1, p2, m))

        base = idx * 256
        if not ys:
            struct.pack_into(">HHHH", out, base, 0, 0, 0, 15)
        else:
            y_skip = ys[0]
            trimmed_h = ys[-1] - ys[0] + 1
            max_1col_skew = max(0, min(15, 15 - rightmost))
            struct.pack_into(">HHHH", out, base, y_skip, trimmed_h, pflags, max_1col_skew)
            for ry, src_y in enumerate(range(y_skip, ys[-1] + 1)):
                struct.pack_into(">4H", out, base + 8 + ry * 8, *rows_data[src_y])

        gx, gy = (idx % cols) * 18 + 1, (idx // cols) * 18 + 1
        for y in range(16):
            for x in range(16):
                c = remapped[y][x]
                if c:
                    spx[gx + x, gy + y] = pal_rgb[c]

    sheet.save(WORK / "preview_sb2_spr16.png")
    assert len(out) == 23040
    return bytes(out)


def main() -> None:
    OUT_FILES.mkdir(parents=True, exist_ok=True)
    WORK.mkdir(parents=True, exist_ok=True)
    ram = RAM_PATH.read_bytes()
    s32 = build_spr32(ram)
    s16 = build_spr16(ram)
    (OUT_FILES / "BKOSPR32.SPR").write_bytes(s32)
    (OUT_FILES / "BKOSPR16.SPR").write_bytes(s16)
    print(f"Built BKOSPR32.SPR ({len(s32)}B, {SPR32_COUNT} slots) & BKOSPR16.SPR ({len(s16)}B, {SPR16_COUNT} slots)")


if __name__ == "__main__":
    main()
