#!/usr/bin/env python3
"""Build FILES/BKOPIT0..3.STE: Brutal Kick Off half-Speedball-2 / half-Kick-Off-2 hybrid pitches.

Memory layout per BKOPITx.STE (64,544 bytes, loaded at $17a000):
  +0      (16B)    : STE_PIT_PAL_S (Speedball 2 North 8-color 12-bit STE steel palette, colors 0..7)
  +16     (16B)    : STE_PIT_PAL_K (Kick Off 2 South 8-color 12-bit STE turf palette, colors 0..7)
  +32     (15360B) : 80x96 big-endian 16-bit tile IDs (0..255 = KO2, 256..511 = SB2 Steel)
  +15392  (24576B) : 256 KO2 3bpp tiles (96B each)
  +39968  (24576B) : 256 SB2 3bpp tiles (96B each)

Canonical Brutal Kick Off geometry (world coords, map_x = world_x + 176, map_y = world_y + 64):
  South (Kick Off 2 Grass, Y=696..1392):
    Playable X=0..912, Goal X=408..504 (96px wide), Box X=192..720 Y=1176..1392
  North (Speedball 2 Steel Arena, Y=152..696 — exact SB2 half dimensions!):
    Playable X=136..776 (640px wide — 136px armored steel step-in bulkheads at Y=696!)
    Goal X=408..504 (96px wide — IDENTICAL to KO2!), recessed steel cage Y=120..152
    SB2 Rosetta Stone: x_sb = x_ko - 136, y_sb = y_ko - 120
      Bounce Dome North: (456, 440)  [SB2 (320, 320)]
      Halfway Chuter:    (456, 696)  [SB2 (320, 576)]
      Warp Portals:      (136, 420) & (776, 420)
      5-Star Banks:      Left wall (136, 224..384) & Right wall (776, 224..384)
      Electro-Bumpers:   (136, 496..624) & (776, 496..624)
      Multiplier Ramps:  (136..176, 260..320) & (736..776, 260..320)
"""
from __future__ import annotations

import math
import struct
from pathlib import Path
from PIL import Image

def find_game_dir(bench: Path, slug: str) -> Path:
    for stage in ("4-released", "3-done", "2-in_progress", "1-queue", "0-abandoned"):
        p = bench / "games" / stage / slug
        if p.is_dir():
            return p
    matches = [p for p in sorted((bench / "games").glob(f"**/{slug}")) if p.is_dir()]
    if matches:
        return matches[0]
    raise FileNotFoundError(f"Game '{slug}' not found under {bench / 'games'}")


ROOT = Path(__file__).resolve().parent.parent
KO2_PITCHES = find_game_dir(ROOT.parents[3], "kick-off-2") / "work" / "amiga" / "extracted" / "pitches.dat"
SB2_S2B = find_game_dir(ROOT.parents[3], "speedball-2") / "originals" / "SPEEDB2" / "FILES" / "S2B"
OUT_FILES = ROOT / "build" / "game" / "FILES"
WORK = ROOT / "work"

MAP_W, MAP_H = 80, 96
PX_W, PX_H = MAP_W * 16, MAP_H * 16  # 1280 x 1536
OFF_X, OFF_Y = 176, 64

# Canonical North (Speedball 2 Steel) coords in map pixels
S_X0 = 136 + OFF_X        # 312
S_X1 = 776 + OFF_X        # 952
S_Y0 = 152 + OFF_Y        # 216 (SB2 North goal line y_sb=32)
S_Y1 = 696 + OFF_Y        # 760 (halfway line y_sb=576!)
K_X0 = 0 + OFF_X          # 176
K_X1 = 912 + OFF_X        # 1088
CX = 456 + OFF_X          # 632
S_GOAL_X0 = 408 + OFF_X   # 584 (exact 96px goal!)
S_GOAL_X1 = 504 + OFF_X   # 680
S_GOAL_TOP = 120 + OFF_Y  # 184 (back of steel goal cage)
DOME_Y = 440 + OFF_Y      # 504 (SB2 (320, 320))
WARP_Y = 420 + OFF_Y      # 484

# Authentic Bitmap Brothers 8-color 12-bit 0x0RGB metallic palettes -> converted to STE 12-bit!
# Indices: 0=black pit/shadow, 1=deep gunmetal shadow, 2=dark metallic teal,
#          3=gunmetal steel, 4=brushed blue-steel floor plate, 5=bright chrome bevel,
#          6=neon green bumper/chuter LED, 7=specular chrome white / lines
SB2_PALETTES = {
    "nor": [0x000, 0x123, 0x066, 0x457, 0x79B, 0x9CB, 0x0C2, 0xFFF],
    "wet": [0x000, 0x113, 0x057, 0x358, 0x68C, 0x9CE, 0x0D4, 0xFFF],
    "sog": [0x000, 0x212, 0x155, 0x545, 0x877, 0xBA9, 0x2C2, 0xFFE],
    "art": [0x000, 0x124, 0x077, 0x568, 0x8AD, 0xBDF, 0x0E3, 0xFFF],
}

# Map original 16-color Speedball 2 S2B palette indices -> authentic 8-color metallic palette
MAP16_TO_8 = {
    0: 0, 1: 2, 2: 4, 3: 5, 4: 3, 5: 6, 6: 5, 7: 1,
    8: 7, 9: 1, 10: 5, 11: 1, 12: 3, 13: 4, 14: 1, 15: 3,
}


def decode_4bpp_idx_grid(blob: bytes, w_px: int, h_px: int) -> list[list[int]]:
    row_b = (w_px // 16) * 8
    out = [[0] * w_px for _ in range(h_px)]
    for y in range(h_px):
        for col in range(w_px // 16):
            p0, p1, p2, p3 = struct.unpack_from(">HHHH", blob, y * row_b + col * 8)
            for x in range(16):
                bit = 15 - x
                c16 = (
                    ((p0 >> bit) & 1)
                    | (((p1 >> bit) & 1) << 1)
                    | (((p2 >> bit) & 1) << 2)
                    | (((p3 >> bit) & 1) << 3)
                )
                out[y][col * 16 + x] = MAP16_TO_8[c16]
    return out


def load_sb2_arena_assets() -> dict[str, object]:
    """Extract authentic CA1990 arena assets ($15..$18) read-only from Speedball 2 FILES/S2B."""
    s2b = SB2_S2B.read_bytes()
    dir_off = s2b.find(b"CA1990")
    assert dir_off >= 0, f"CA1990 header not found in {SB2_S2B}"
    data_base = dir_off + 0x200

    def get_asset(aid: int) -> bytes:
        d1, d2 = struct.unpack_from(">HH", s2b, dir_off + 0x10 + aid * 4)
        off = data_base + (d1 - 821) * 512
        return s2b[off : off + d2 * 512]

    a15 = get_asset(0x15)
    a16 = get_asset(0x16)
    a17 = get_asset(0x17)
    a18 = get_asset(0x18)
    return {
        "floor": [decode_4bpp_idx_grid(a15[t * 512 : (t + 1) * 512], 32, 32) for t in range(9)],
        "topwall": decode_4bpp_idx_grid(a16, 640, 32),
        "lwall": [decode_4bpp_idx_grid(a17[t * 512 : (t + 1) * 512], 32, 32) for t in range(14)],
        "rwall": [decode_4bpp_idx_grid(a18[t * 512 : (t + 1) * 512], 32, 32) for t in range(14)],
    }


def amiga4_to_ste4(v: int) -> int:
    return ((v >> 1) & 7) | ((v & 1) << 3)


def ste4_to_rgb8(v: int) -> int:
    return (((v & 7) << 1) | ((v >> 3) & 1)) * 17


def amiga12_to_ste12(rgb: int) -> int:
    return (
        (amiga4_to_ste4((rgb >> 8) & 0xF) << 8)
        | (amiga4_to_ste4((rgb >> 4) & 0xF) << 4)
        | amiga4_to_ste4(rgb & 0xF)
    )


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


def draw_sb2_north_canvas(
    ko2_row47_pixels: list[list[int]],
    sb2_assets: dict[str, object],
) -> list[list[int]]:
    """Render rows 0..47 (1280 x 768) using authentic Bitmap Brothers Speedball 2 S2B arena art."""
    H = 48 * 16  # 768
    canvas = [[0] * PX_W for _ in range(H)]

    floor_tiles: list[list[list[int]]] = sb2_assets["floor"]  # type: ignore[assignment]
    topwall: list[list[int]] = sb2_assets["topwall"]  # type: ignore[assignment]
    lwall_tiles: list[list[list[int]]] = sb2_assets["lwall"]  # type: ignore[assignment]
    rwall_tiles: list[list[list[int]]] = sb2_assets["rwall"]  # type: ignore[assignment]

    def plot(x: int, y: int, c: int) -> None:
        if 0 <= x < PX_W and 0 <= y < H:
            canvas[y][x] = c

    def stamp(
        grid: list[list[int]],
        x0: int,
        y0: int,
        flip_x: bool = False,
        flip_y: bool = False,
    ) -> None:
        gh = len(grid)
        gw = len(grid[0])
        for dy in range(gh):
            sy = (gh - 1 - dy) if flip_y else dy
            row = grid[sy]
            yy = y0 + dy
            if 0 <= yy < H:
                dst = canvas[yy]
                for dx in range(gw):
                    xx = x0 + dx
                    if 0 <= xx < PX_W:
                        dst[xx] = row[(gw - 1 - dx) if flip_x else dx]

    # 1. Authentic brushed blue-steel floor deck (64x32 interlocking plates: tiles 4 & 5)
    #    Aligned to mod-16 boundaries: X = 336..927, Y = 208..759
    for y in range(208, 760):
        ty = (y - 208) & 31
        for x in range(336, 928):
            rx = x - 336
            ti = 4 if ((rx >> 5) & 1) == 0 else 5
            canvas[y][x] = floor_tiles[ti][ty][rx & 31]

    # 2. Authentic recessed teal North goal crease (X = 528..735 mod-16 symmetric around CX=632, Y = 208..303)
    stamp(floor_tiles[0], 528, 208)
    stamp(floor_tiles[1], 560, 208)
    stamp(floor_tiles[2], 592, 208)
    stamp(floor_tiles[1], 624, 208)
    stamp(floor_tiles[2], 656, 208)
    stamp(floor_tiles[1], 672, 208)
    stamp(floor_tiles[3], 704, 208)
    stamp(floor_tiles[8], 528, 240, flip_x=True)
    stamp(floor_tiles[8], 704, 240)
    stamp(floor_tiles[0], 528, 272, flip_y=True)
    stamp(floor_tiles[1], 560, 272, flip_y=True)
    stamp(floor_tiles[2], 592, 272, flip_y=True)
    stamp(floor_tiles[1], 624, 272, flip_y=True)
    stamp(floor_tiles[2], 656, 272, flip_y=True)
    stamp(floor_tiles[1], 672, 272, flip_y=True)
    stamp(floor_tiles[3], 704, 272, flip_y=True)

    # Crisp goal-line strip across the 96px steel goal mouth (X = S_GOAL_X0..S_GOAL_X1)
    for x in range(S_GOAL_X0, S_GOAL_X1 + 1):
        plot(x, 208, 6 if ((x & 7) < 4) else 7)
        plot(x, 209, 7)

    # 3. Authentic 640x32 Top Bulkhead & Sculpted Cybernetic-Guardian Goal Cage!
    #    Y = 176..207 (exact 2 tile rows 11..12!), goal mouth centered at 584..680
    stamp(topwall, 312, 176)
    # Cap outer 8px (304..311 and 952..959) seamlessly from topwall outer edges
    for dy in range(32):
        for dx in range(8):
            canvas[176 + dy][304 + dx] = topwall[dy][dx]
            canvas[176 + dy][952 + dx] = topwall[dy][632 + dx]

    # 4. Authentic 32px Left & Right Chrome Walls (mod-16 X = 304..335 & 928..959, Y = 208..751)
    #    17 rows x 32px = 544px: rows 3..7 = 5-Star Bank, row 8 = WARP portal,
    #    rows 10..11 = Multiplier Launcher, rows 12..13 = Electro-Bumpers
    left_seq = [0, 1, 2, 5, 5, 5, 5, 5, 4, 3, 10, 12, 8, 9, 1, 2, 3]
    right_seq = [0, 1, 2, 5, 5, 5, 5, 5, 4, 3, 11, 13, 8, 9, 1, 2, 3]
    for idx in range(17):
        y0 = 208 + idx * 32
        stamp(lwall_tiles[left_seq[idx]], 304, y0)
        stamp(rwall_tiles[right_seq[idx]], 928, y0)
    # Extend bottom 8px of walls (row 47, Y=752..759) down to halfway seam
    for y in range(752, 760):
        for dx in range(32):
            canvas[y][304 + dx] = lwall_tiles[1][y - 752][dx]
            canvas[y][928 + dx] = rwall_tiles[1][y - 752][dx]

    # 5. Halfway Chuter pad (CX-16..CX+15, 744..759) — compact metallic grille + neon green core
    for dy in range(-16, 0):
        for dx in range(-16, 16):
            if abs(dx) == 15 or dy == -16:
                c = 7
            elif abs(dx) == 14 or dy == -15:
                c = 1
            elif dx * dx + dy * dy <= 100:
                c = 6 if (((dx + dy) & 3) == 0) else 0
            else:
                c = 3
            plot(CX + dx, S_Y1 + dy, c)

    # 6. 128px Armored Steel Step-In Bulkheads at Halfway (Y = 720..751 rows 45..46, X = 176..303 & 960..1087)
    bulk_tile = [row[64:96] for row in topwall]
    for bx0, bx1 in ((176, 304), (960, 1088)):
        for y in range(720, 752):
            dy = y - 720
            for x in range(bx0, bx1):
                if dy in (0, 31):
                    c = 7
                elif dy == 1:
                    c = 5
                else:
                    c = bulk_tile[dy][(x - bx0) & 31]
                plot(x, y, c)
    # Row 47 (Y=752..759): extend bulkhead chrome lip 8px down to halfway seam
    for bx0, bx1 in ((176, 304), (960, 1088)):
        for y in range(752, 760):
            dy = y - 752
            for x in range(bx0, bx1):
                plot(x, y, 3 if dy < 5 else (5 if dy < 7 else 7))

    # 7. Composite row 47 (map_y 752..767):
    #    scanlines 0..7   = Speedball 2 Steel North
    #    scanlines 8..9   = Crisp halfway seam (Timer B palette split lands right here!)
    #    scanlines 10..15 = Verbatim KO2 Amiga row-47 turf!
    for py in range(10, 16):
        y = 47 * 16 + py
        for x in range(PX_W):
            canvas[y][x] = ko2_row47_pixels[py][x]
    for x in range(K_X0, K_X1 + 1):
        plot(x, S_Y1, 7)
        plot(x, S_Y1 + 1, 7)
    for ex in (S_X0, S_X1):
        for dy in range(-4, 0):
            plot(ex - 1, S_Y1 + dy, 7)
            plot(ex, S_Y1 + dy, 7)

    return canvas


def build_one(
    pidx: int,
    ext: str,
    pentries: dict[str, bytes],
    sb2_assets: dict[str, object],
) -> tuple[bytes, Image.Image | None]:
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
    sb2_pal_ste = [amiga12_to_ste12(c) for c in SB2_PALETTES[ext]]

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

    ko2_row47_pixels = [[0] * PX_W for _ in range(16)]
    for tx in range(MAP_W):
        tid = ko2_tmap[47 * MAP_W + tx]
        tp = ko2_tiles_pix[tid]
        for py in range(16):
            ko2_row47_pixels[py][tx * 16 : (tx + 1) * 16] = tp[py]

    canvas = draw_sb2_north_canvas(ko2_row47_pixels, sb2_assets)

    tile_to_id: dict[bytes, int] = {}
    sb2_tiles_raw = bytearray()
    full_tmap = [0] * (MAP_W * MAP_H)

    for ty in range(48):
        for tx in range(MAP_W):
            px_16 = [canvas[ty * 16 + py][tx * 16 : (tx + 1) * 16] for py in range(16)]
            tblob = tile_to_3bpp(px_16)
            sid = tile_to_id.get(tblob)
            if sid is None:
                sid = len(tile_to_id)
                tile_to_id[tblob] = sid
                sb2_tiles_raw.extend(tblob)
            full_tmap[ty * MAP_W + tx] = 256 + sid

    n_sb2 = len(tile_to_id)
    print(f"  BKOPIT{pidx}.STE ({ext}): {n_sb2}/256 unique Speedball 2 steel tiles")
    assert n_sb2 <= 256, f"Too many unique SB2 tiles for {ext}: {n_sb2} > 256!"
    sb2_tiles_raw.extend(b"\x00" * ((256 - n_sb2) * 96))

    for ty in range(48, MAP_H):
        for tx in range(MAP_W):
            full_tmap[ty * MAP_W + tx] = ko2_tmap[ty * MAP_W + tx]

    out = bytearray()
    for c in sb2_pal_ste:
        out.extend(struct.pack(">H", c))
    for c in ko2_pal_ste:
        out.extend(struct.pack(">H", c))
    for tid in full_tmap:
        out.extend(struct.pack(">H", tid))
    out.extend(ko2_tiles_raw)
    out.extend(sb2_tiles_raw)
    assert len(out) == 64544, f"Unexpected BKOPIT size: {len(out)}"

    preview = None
    if pidx == 0:
        img = Image.new("RGB", (PX_W, PX_H))
        px = img.load()
        s_rgb = [ste12_to_rgb(c) for c in sb2_pal_ste]
        k_rgb = [ste12_to_rgb(c) for c in ko2_pal_ste]
        for ty in range(MAP_H):
            pal = s_rgb if ty <= 47 else k_rgb
            for tx in range(MAP_W):
                tid = full_tmap[ty * MAP_W + tx]
                tblob = (
                    bytes(sb2_tiles_raw[(tid - 256) * 96 : (tid - 255) * 96])
                    if tid >= 256
                    else bytes(ko2_tiles_raw[tid * 96 : (tid + 1) * 96])
                )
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
    sb2_assets = load_sb2_arena_assets()
    for pidx, ext in enumerate(("nor", "wet", "sog", "art")):
        blob, preview = build_one(pidx, ext, pentries, sb2_assets)
        (OUT_FILES / f"BKOPIT{pidx}.STE").write_bytes(blob)
        if preview is not None:
            preview.resize((PX_W // 2, PX_H // 2), Image.NEAREST).save(WORK / "preview_pitch.png")
            preview.crop((140, 620, 1140, 900)).save(WORK / "preview_halfway.png")
            preview.crop((430, 160, 840, 360)).save(WORK / "preview_north_goal.png")
    print("Built BKOPIT0..3.STE (64,544 bytes each) + previews")


if __name__ == "__main__":
    main()
