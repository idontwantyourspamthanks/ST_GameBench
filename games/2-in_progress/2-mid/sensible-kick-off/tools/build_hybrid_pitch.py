#!/usr/bin/env python3
"""Build FILES/SKOPIT0..3.STE: cursed half-Sensible / half-Kick-Off-2 hybrid pitches.

Memory layout per SKOPITx.STE (64,544 bytes, loaded at $170000):
  +0      (16B)    : STE_PIT_PAL_S (Sensible North 8-color 12-bit STE palette, colors 0..7)
  +16     (16B)    : STE_PIT_PAL_K (Kick Off 2 South 8-color 12-bit STE palette, colors 0..7)
  +32     (15360B) : 80x96 big-endian 16-bit tile IDs (0..255 = KO2, 256..511 = Sensi)
  +15392  (24576B) : 256 KO2 3bpp tiles (96B each)
  +39968  (24576B) : 256 Sensi 3bpp tiles (96B each)

Cursed geometry (world coords, map_x = world_x + 176, map_y = world_y + 64):
  South (KO2, Y=696..1392):
    Playable X=0..912, Goal X=408..504 (96px wide), Box X=192..720 Y=1176..1392
  North (Sensible Soccer, Y=368..696 — less than half KO2's length!):
    Playable X=192..720 (528px wide — 192px step-in ledges on EACH side at Y=696!)
    Goal X=424..488 (64px wide!), 3D angled net Y=340..368
    Penalty Box X=312..600 Y=368..456, 6-yd Box X=384..528 Y=368..400
    Penalty Spot (456, 424), North centre semicircle r=64 at (456, 696)
"""
from __future__ import annotations

import math
import struct
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
KO2_PITCHES = ROOT.parents[3] / "games" / "4-released" / "kick-off-2" / "work" / "amiga" / "extracted" / "pitches.dat"
OUT_FILES = ROOT / "build" / "game" / "FILES"
WORK = ROOT / "work"

MAP_W, MAP_H = 80, 96
PX_W, PX_H = MAP_W * 16, MAP_H * 16  # 1280 x 1536
OFF_X, OFF_Y = 176, 64

# Canonical cursed North (Sensible) coordinates in map pixels
S_X0 = 192 + OFF_X        # 368
S_X1 = 720 + OFF_X        # 896
S_Y0 = 368 + OFF_Y        # 432
S_Y1 = 696 + OFF_Y        # 760 (halfway line!)
K_X0 = 0 + OFF_X          # 176
K_X1 = 912 + OFF_X        # 1088
CX = 456 + OFF_X          # 632
S_GOAL_X0 = 424 + OFF_X   # 600
S_GOAL_X1 = 488 + OFF_X   # 664
S_GOAL_TOP = 340 + OFF_Y  # 404
S_PEN_X0 = 312 + OFF_X    # 488
S_PEN_X1 = 600 + OFF_X    # 776
S_PEN_Y1 = 456 + OFF_Y    # 520
S_SIX_X0 = 384 + OFF_X    # 560
S_SIX_X1 = 528 + OFF_X    # 704
S_SIX_Y1 = 400 + OFF_Y    # 464
S_SPOT_Y = 424 + OFF_Y    # 488

# Sensible North 8-color palettes (Amiga 12-bit 0x0RGB -> converted to STE 12-bit)
# Indices: 0=black, 1=net/ad grey, 2=red flag/ad, 3=light turf, 4=dark turf,
#          5=outer surround, 6=crisp white line/post, 7=dark shadow/adboard
SENSI_PALETTES = {
    "nor": [0x000, 0x999, 0xF11, 0x360, 0x250, 0x140, 0xFFF, 0x030],
    "wet": [0x000, 0x889, 0xE11, 0x250, 0x140, 0x030, 0xEEE, 0x020],
    "sog": [0x000, 0x887, 0xD21, 0x542, 0x431, 0x230, 0xEEE, 0x220],
    "art": [0x000, 0x99A, 0xF22, 0x470, 0x360, 0x150, 0xFFF, 0x040],
}


def amiga4_to_ste4(v: int) -> int:
    return ((v >> 1) & 7) | ((v & 1) << 3)


def ste4_to_rgb8(v: int) -> int:
    n = ((v & 7) << 1) | ((v >> 3) & 1)
    return n * 17


def amiga12_to_ste12(rgb: int) -> int:
    r = amiga4_to_ste4((rgb >> 8) & 0xF)
    g = amiga4_to_ste4((rgb >> 4) & 0xF)
    b = amiga4_to_ste4(rgb & 0xF)
    return (r << 8) | (g << 4) | b


def ste12_to_rgb(ste: int) -> tuple[int, int, int]:
    return (
        ste4_to_rgb8((ste >> 8) & 0xF),
        ste4_to_rgb8((ste >> 4) & 0xF),
        ste4_to_rgb8(ste & 0xF),
    )


def load_ko2_pitches() -> dict[str, bytes]:
    pdata = KO2_PITCHES.read_bytes()
    phdr = struct.unpack(">I", pdata[:4])[0] + 4
    plist = []
    for off in range(4, phdr - 4, 16):
        ent = pdata[off : off + 16]
        if ent[0] == 0:
            break
        name = ent[:12].split(b"\x00", 1)[0].decode("ascii", "replace")
        foff = struct.unpack(">I", ent[12:16])[0] + phdr
        plist.append((name, foff))
    entries = {}
    for i, (name, foff) in enumerate(plist):
        end = plist[i + 1][1] if i + 1 < len(plist) else len(pdata)
        entries[name] = pdata[foff:end]
    return entries


def decode_ilbm_3bpp(buf: bytes):
    pos = 12
    w = h = npl = comp = 0
    cmap = []
    body = b""
    while pos < len(buf) - 8:
        cid = buf[pos : pos + 4].decode("ascii", "replace")
        clen = struct.unpack(">I", buf[pos + 4 : pos + 8])[0]
        cdata = buf[pos + 8 : pos + 8 + clen]
        if cid == "BMHD":
            w, h, _x, _y, npl, _m, comp = struct.unpack(">HHhhBBB", cdata[:11])
        elif cid == "CMAP":
            cmap = [(cdata[j] >> 4, cdata[j + 1] >> 4, cdata[j + 2] >> 4) for j in range(0, len(cdata), 3)]
        elif cid == "BODY":
            body = cdata
        pos += 8 + clen + (clen & 1)
    row_bytes = ((w + 15) // 16) * 2
    if comp == 1:
        raw = bytearray()
        i = 0
        while i < len(body):
            n = body[i]
            i += 1
            if n < 128:
                raw.extend(body[i : i + n + 1])
                i += n + 1
            elif n > 128:
                raw.extend(bytes([body[i]]) * (257 - n))
                i += 1
        body = bytes(raw)
    return w, h, npl, row_bytes, cmap, body


def tile_to_3bpp(pix_16x16: list[list[int]]) -> bytes:
    out = bytearray(96)
    for y in range(16):
        p0 = p1 = p2 = 0
        row = pix_16x16[y]
        for x in range(16):
            c = row[x] & 7
            bit = 15 - x
            if c & 1:
                p0 |= 1 << bit
            if c & 2:
                p1 |= 1 << bit
            if c & 4:
                p2 |= 1 << bit
        struct.pack_into(">HHH", out, y * 6, p0, p1, p2)
    return bytes(out)


def bpp3_to_tile(blob: bytes) -> list[list[int]]:
    pix = []
    for y in range(16):
        p0, p1, p2 = struct.unpack_from(">HHH", blob, y * 6)
        row = []
        for x in range(16):
            bit = 15 - x
            row.append(((p0 >> bit) & 1) | (((p1 >> bit) & 1) << 1) | (((p2 >> bit) & 1) << 2))
        pix.append(row)
    return pix


def draw_sensi_north_canvas(ko2_row47_pixels: list[list[int]]) -> list[list[int]]:
    """Render rows 0..47 (1280 x 768) of the cursed Sensible Soccer North half.

    We intentionally keep the outer surround & adboards tile-aligned to 16px blocks so
    unique 16x16 tiles deduplicate cleanly well under 256!
    """
    H = 48 * 16  # 768 (covers map_y 0..767, row 47 scanlines 0..15)
    canvas = [[5] * PX_W for _ in range(H)]  # index 5 = dark outer surround

    # Subtle mowed-style outer track bands along the top/sides (tile-aligned for dedup)
    # 1. Playable Sensible mowed turf (16px horizontal stripes so vertical dedup is super tight,
    #    Wait: 20px feels super authentic — let's use 20px! Check unique tile count!)
    for y in range(S_Y0, S_Y1):
        # 20px mowed stripes starting right at halfway line S_Y1 moving north
        stripe = ((S_Y1 - 1 - y) // 20) & 1
        col = 3 if stripe == 0 else 4
        # Slight apron grass around touchlines (16px outside)
        for x in range(S_X0 - 16, S_X1 + 16):
            if 0 <= x < PX_W:
                canvas[y][x] = col
    # Apron behind North goal line (y = S_Y0 - 32 .. S_Y0 - 1)
    for y in range(S_Y0 - 32, S_Y0):
        for x in range(S_X0 - 16, S_X1 + 16):
            canvas[y][x] = 4

    # 2. Outer dark border trim & advertising hoardings (repeating 64px tile blocks!)
    # Top hoarding above North apron (y = S_Y0 - 48 .. S_Y0 - 33)
    def paint_adboard_h(y_top: int, x_start: int, x_end: int):
        for y in range(y_top, y_top + 12):
            for x in range(x_start, x_end):
                seg = ((x - x_start) // 32) % 3
                bx = (x - x_start) % 32
                by = y - y_top
                if by == 0 or by == 11:
                    c = 0
                elif bx == 0 or bx == 31:
                    c = 0
                elif by in (1, 10) or bx in (1, 30):
                    c = 6
                elif seg == 0:
                    # Red/white block "SENSI" stripe motif (no text!)
                    c = 6 if (4 <= by <= 7 and 6 <= bx <= 25 and ((bx // 4) & 1 == 0)) else 2
                elif seg == 1:
                    # White/black diagonal chevron
                    c = 7 if ((bx + by) // 8) & 1 else 6
                else:
                    # Grey/white stripe
                    c = 6 if (by in (4, 7)) else 1
                canvas[y][x] = c
        # Shadow under adboard
        for x in range(x_start, x_end):
            for dy in range(4):
                canvas[y_top + 12 + dy][x] = 7

    paint_adboard_h(S_Y0 - 48, S_X0 - 32, S_X1 + 32)
    # Cursed step-in ledge hoardings just behind Y=696 outside X=192..720!
    paint_adboard_h(S_Y1 - 24, K_X0, S_X0 - 16)
    paint_adboard_h(S_Y1 - 24, S_X1 + 16, K_X1)
    # Apron grass strip right north of step-in white lines (Y = S_Y1 - 8 .. S_Y1 - 1)
    for y in range(S_Y1 - 8, S_Y1):
        for x in range(K_X0, S_X0):
            canvas[y][x] = 4
        for x in range(S_X1, K_X1):
            canvas[y][x] = 4

    # Vertical shadow bands outside the North apron
    for y in range(S_Y0 - 32, S_Y1 - 24):
        for x in range(S_X0 - 20, S_X0 - 16):
            canvas[y][x] = 7
        for x in range(S_X1 + 16, S_X1 + 20):
            canvas[y][x] = 7

    def plot(x: int, y: int, c: int = 6):
        if 0 <= x < PX_W and 0 <= y < H:
            canvas[y][x] = c

    def hline(x0: int, x1: int, y: int, thick: int = 2, c: int = 6):
        for dy in range(thick):
            for x in range(x0, x1 + 1):
                plot(x, y + dy, c)

    def vline(x: int, y0: int, y1: int, thick: int = 2, c: int = 6):
        for y in range(y0, y1 + 1):
            for dx in range(thick):
                plot(x + dx, y, c)

    # 3. Crisp white Sensible Soccer pitch markings (index 6)
    # North goal line (Y = 368 -> map 432)
    hline(S_X0, S_X1 + 1, S_Y0, 2, 6)
    # North touchlines (X = 192 & X = 720 -> map 368 & 896)
    vline(S_X0, S_Y0, S_Y1 - 1, 2, 6)
    vline(S_X1, S_Y0, S_Y1 - 1, 2, 6)

    # Penalty box (X = 312..600, Y = 368..456)
    vline(S_PEN_X0, S_Y0, S_PEN_Y1, 2, 6)
    vline(S_PEN_X1, S_Y0, S_PEN_Y1, 2, 6)
    hline(S_PEN_X0, S_PEN_X1 + 1, S_PEN_Y1, 2, 6)

    # 6-yard box (X = 384..528, Y = 368..400)
    vline(S_SIX_X0, S_Y0, S_SIX_Y1, 2, 6)
    vline(S_SIX_X1, S_Y0, S_SIX_Y1, 2, 6)
    hline(S_SIX_X0, S_SIX_X1 + 1, S_SIX_Y1, 2, 6)

    # Penalty spot (456, 424)
    for dy in range(-1, 2):
        for dx in range(-2, 2):
            plot(CX + dx, S_SPOT_Y + dy, 6)

    # Penalty arc (radius 48 centered at penalty spot, clipped to y > S_PEN_Y1)
    r = 48.0
    for deg in range(0, 1801):
        ang = math.radians(deg / 10.0)
        px = int(round(CX + r * math.cos(ang)))
        py = int(round(S_SPOT_Y + r * math.sin(ang)))
        if py >= S_PEN_Y1 + 1:
            plot(px, py, 6)
            plot(px, py + 1, 6)

    # Corner arcs (small Sensible corner quadrants at (S_X0, S_Y0) and (S_X1, S_Y0))
    for deg in range(0, 91):
        ang = math.radians(deg)
        plot(int(round(S_X0 + 10 * math.cos(ang))), int(round(S_Y0 + 10 * math.sin(ang))), 6)
        plot(int(round(S_X1 + 1 - 10 * math.cos(ang))), int(round(S_Y0 + 10 * math.sin(ang))), 6)

    # Smaller Sensible North centre semicircle (r = 64 px vs KO2's ~108 px South arc!)
    rc = 64.0
    for deg in range(0, 1801):
        ang = math.radians(deg / 10.0)
        px = int(round(CX + rc * math.cos(ang)))
        py = int(round(S_Y1 - rc * math.sin(ang)))
        if py < S_Y1:
            plot(px, py, 6)
            plot(px + 1, py, 6)

    # Centre spot (north half)
    for dy in range(-2, 0):
        for dx in range(-3, 3):
            plot(CX + dx, S_Y1 + dy, 6)

    # 4. Sensible Soccer 3D angled North Goal (64px wide: X = 424..488, Y = 340..368)
    # Draw ground shadow inside/behind net, angled side netting, mesh back net, white posts
    for y in range(S_GOAL_TOP, S_Y0 + 1):
        t = (y - S_GOAL_TOP) / max(1, S_Y0 - S_GOAL_TOP)  # 0 at back/top, 1 at goal line
        inset = int(round(2 * (1 - t)))
        for x in range(S_GOAL_X0 - inset, S_GOAL_X1 + inset + 1):
            if y < S_GOAL_TOP + 2:
                canvas[y][x] = 6  # back top bar
            elif y >= S_Y0 - 2:
                # bottom net line shadow
                canvas[y][x] = 7 if ((x + y) & 1) else 1
            else:
                # Classic crisp diamond/grid net mesh over dark interior
                if (x - S_GOAL_X0) % 4 == 0 or (y - S_GOAL_TOP) % 4 == 0:
                    canvas[y][x] = 1
                else:
                    canvas[y][x] = 7
    # Bright white goal posts (slightly raised 3D feel)
    for y in range(S_GOAL_TOP, S_Y0 + 2):
        plot(S_GOAL_X0, y, 6)
        plot(S_GOAL_X0 + 1, y, 6)
        plot(S_GOAL_X1, y, 6)
        plot(S_GOAL_X1 + 1, y, 6)
    # Top crossbar bright white base (overlay sprite adds top depth over players/ball!)
    hline(S_GOAL_X0, S_GOAL_X1 + 1, S_GOAL_TOP, 2, 6)
    # Goal ground shadow to right/front of right post
    for y in range(S_GOAL_TOP + 2, S_Y0 + 2):
        plot(S_GOAL_X1 + 2, y, 7)
        plot(S_GOAL_X1 + 3, y, 7)

    # 5. Red Sensible corner flags at (192, 368) and (720, 368)
    for fx, fdir in ((S_X0, -1), (S_X1, 1)):
        for dy in range(-10, 1):
            plot(fx, S_Y0 + dy, 6)  # white flagpole
        for dy in range(-10, -5):
            for dx in range(1, 7):
                if abs(dy + 8) <= (6 - dx) // 2 + 1:
                    plot(fx + fdir * dx, S_Y0 + dy, 2)  # red triangular flag

    # 6. Composite row 47 (map_y 752..767):
    #    scanlines 0..7  = Sensible North (already drawn!)
    #    scanlines 8..9  = Crisp halfway line + cursed step-in ledges (Y=696..697!)
    #    scanlines 10..15 = Exact KO2 Amiga row-47 pixels (Y=698..703!)
    for py in range(10, 16):
        y = 47 * 16 + py
        for x in range(PX_W):
            canvas[y][x] = ko2_row47_pixels[py][x]
    # Crisp full-width white halfway line + step-in ledges from X=0..912!
    hline(K_X0, K_X1 + 1, S_Y1, 2, 6)
    # Paint dark shadow/curb right outside step-in corners on KO2's side? No, keep KO2's row 47 intact!
    # Re-stamp crisp red markers on the step-in elbows (192, 696) and (720, 696)
    for ex in (S_X0, S_X1):
        for dy in range(-4, 0):
            plot(ex, S_Y1 + dy, 2)
            plot(ex + 1, S_Y1 + dy, 2)

    return canvas


def build_one(pidx: int, ext: str, pentries: dict[str, bytes]) -> tuple[bytes, Image.Image | None]:
    pmap_raw = pentries[f"pdat.{ext}"]
    mw, mh = struct.unpack(">HH", pmap_raw[:4])
    assert (mw, mh) == (MAP_W, MAP_H)
    ko2_tmap = [(b - 1) & 0xFF for b in pmap_raw[4 : 4 + MAP_W * MAP_H]]

    w, h, npl, row_bytes, cmap, body = decode_ilbm_3bpp(pentries[f"fbgraph4.{ext}"])
    assert w == 320 and npl == 3 and row_bytes == 40

    ko2_pal_ste = []
    for c_i in range(8):
        r, g, b = cmap[c_i] if c_i < len(cmap) else (0, 0, 0)
        ko2_pal_ste.append((amiga4_to_ste4(r) << 8) | (amiga4_to_ste4(g) << 4) | amiga4_to_ste4(b))
    sensi_pal_ste = [amiga12_to_ste12(c) for c in SENSI_PALETTES[ext]]

    ko2_tiles_raw = bytearray(256 * 96)
    ko2_tiles_pix: list[list[list[int]]] = []
    max_tiles = (h // 16) * 20
    for tid in range(min(256, max_tiles)):
        col = tid % 20
        row = tid // 20
        dst = tid * 96
        for y in range(16):
            src_y = (row * 16 + y) * (3 * row_bytes)
            p0 = struct.unpack(">H", body[src_y + 0 * row_bytes + col * 2 : src_y + 0 * row_bytes + col * 2 + 2])[0]
            p1 = struct.unpack(">H", body[src_y + 1 * row_bytes + col * 2 : src_y + 1 * row_bytes + col * 2 + 2])[0]
            p2 = struct.unpack(">H", body[src_y + 2 * row_bytes + col * 2 : src_y + 2 * row_bytes + col * 2 + 2])[0]
            struct.pack_into(">HHH", ko2_tiles_raw, dst + y * 6, p0, p1, p2)
        ko2_tiles_pix.append(bpp3_to_tile(bytes(ko2_tiles_raw[dst : dst + 96])))
    while len(ko2_tiles_pix) < 256:
        ko2_tiles_pix.append([[0] * 16 for _ in range(16)])

    # Extract KO2 row 47 full-width pixels so the halfway composite blends cleanly
    ko2_row47_pixels = [[0] * PX_W for _ in range(16)]
    for tx in range(MAP_W):
        tid = ko2_tmap[47 * MAP_W + tx]
        tp = ko2_tiles_pix[tid]
        for py in range(16):
            ko2_row47_pixels[py][tx * 16 : (tx + 1) * 16] = tp[py]

    canvas = draw_sensi_north_canvas(ko2_row47_pixels)

    # Deduplicate rows 0..47 into <= 256 unique Sensi 3bpp tiles!
    tile_to_id: dict[bytes, int] = {}
    sensi_tiles_raw = bytearray()
    full_tmap = [0] * (MAP_W * MAP_H)

    for ty in range(48):
        for tx in range(MAP_W):
            px_16 = [canvas[ty * 16 + py][tx * 16 : (tx + 1) * 16] for py in range(16)]
            tblob = tile_to_3bpp(px_16)
            sid = tile_to_id.get(tblob)
            if sid is None:
                sid = len(tile_to_id)
                tile_to_id[tblob] = sid
                sensi_tiles_raw.extend(tblob)
            full_tmap[ty * MAP_W + tx] = 256 + sid

    n_sensi = len(tile_to_id)
    print(f"  SKOPIT{pidx}.STE ({ext}): {n_sensi}/256 unique Sensible North tiles")
    assert n_sensi <= 256, f"Too many unique Sensi tiles for {ext}: {n_sensi} > 256!"
    sensi_tiles_raw.extend(b"\x00" * ((256 - n_sensi) * 96))

    # Rows 48..95 verbatim KO2 Amiga tiles (IDs 0..255)
    for ty in range(48, MAP_H):
        for tx in range(MAP_W):
            full_tmap[ty * MAP_W + tx] = ko2_tmap[ty * MAP_W + tx]

    out = bytearray()
    for c in sensi_pal_ste:
        out.extend(struct.pack(">H", c))
    for c in ko2_pal_ste:
        out.extend(struct.pack(">H", c))
    for tid in full_tmap:
        out.extend(struct.pack(">H", tid))
    out.extend(ko2_tiles_raw)
    out.extend(sensi_tiles_raw)
    assert len(out) == 64544, f"Unexpected SKOPIT size: {len(out)}"

    preview = None
    if pidx == 0:
        img = Image.new("RGB", (PX_W, PX_H))
        px = img.load()
        s_rgb = [ste12_to_rgb(c) for c in sensi_pal_ste]
        k_rgb = [ste12_to_rgb(c) for c in ko2_pal_ste]
        for ty in range(MAP_H):
            pal = s_rgb if ty <= 47 else k_rgb
            for tx in range(MAP_W):
                tid = full_tmap[ty * MAP_W + tx]
                if tid >= 256:
                    tblob = bytes(sensi_tiles_raw[(tid - 256) * 96 : (tid - 255) * 96])
                else:
                    tblob = bytes(ko2_tiles_raw[tid * 96 : (tid + 1) * 96])
                tp = bpp3_to_tile(tblob)
                for py in range(16):
                    for qx in range(16):
                        px[tx * 16 + qx, ty * 16 + py] = pal[tp[py][qx]]
        preview = img

    return bytes(out), preview


def main() -> None:
    OUT_FILES.mkdir(parents=True, exist_ok=True)
    WORK.mkdir(parents=True, exist_ok=True)
    pentries = load_ko2_pitches()
    for pidx, ext in enumerate(("nor", "wet", "sog", "art")):
        blob, preview = build_one(pidx, ext, pentries)
        (OUT_FILES / f"SKOPIT{pidx}.STE").write_bytes(blob)
        if preview is not None:
            # Save full overview (half scale) + crisp halfway crop + north goal crop
            preview.resize((PX_W // 2, PX_H // 2), Image.NEAREST).save(WORK / "preview_pitch.png")
            preview.crop((140, 620, 1140, 900)).save(WORK / "preview_halfway.png")
            preview.crop((430, 380, 840, 560)).save(WORK / "preview_north_goal.png")
    print("Built SKOPIT0..3.STE (64,544 bytes each) + work/preview_pitch.png")


if __name__ == "__main__":
    main()
