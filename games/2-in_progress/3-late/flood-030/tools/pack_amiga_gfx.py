#!/usr/bin/env python3
"""
Pack Amiga Flood deluxe assets into work/disk_overlay/AM_GFX.BIN for Flood 030:
  - TITLE.SC   : 320x200 5-plane planar (40,000 B) + 32-word $0RGB palette
  - TEMPFILE   : 320x200 4-plane planar (32,000 B) + 16-word $0RGB palette
  - BIG_PIC.   : 8 composed 160x96 5-plane intro frames (8 x 9,600 = 76,800 B)
  - END_SCRE   : 320x200 4-plane backdrop (32,000 B) + 8 composed 320x48 4-plane strips (61,440 B)
  - 3x 128-color gameplay palettes (BLOCKA/B/C: base 16 + title16 + gradient16 + water16 + parallax16 + particles16 + pad)

Header (64 B, big-endian):
  +0:  magic b"FGX1"
  +4:  u32 off_title_pal (32w = 64B)
  +8:  u32 off_title_gfx (320x200x5 = 40000B, 5 consecutive planes, 8000B/plane)
  +12: u32 off_hss_pal   (16w = 32B)
  +16: u32 off_hss_gfx   (320x200x4 = 32000B, 4 consecutive planes, 8000B/plane)
  +20: u32 off_big_frames (8 x 160x96x5 = 76800B, 1920B/plane, 9600B/frame)
  +24: u32 n_big_frames  (8)
  +28: u32 off_end_bg    (320x200x4 = 32000B)
  +32: u32 off_end_strips (8 x 320x48x4 = 61440B, 1920B/plane, 7680B/strip)
  +36: u32 n_end_strips  (8)
  +40: u32 off_game_pals (3 x 128w = 768B, native $0RGB 12-bit)
  +44: u32 total_size
  +48: u32 off_end_pal   (16w = 32B, true Amiga END_SCREEN palette RUN_PROG+$cf28)
  +52: u32 off_big_pal   (32w = 64B, true Amiga BIG_PIC. palette RUN_PROG+$20de)
  +56: u32 off_air_masks (3 x 256 x 16w = 24,576B, morphological open-air masks)
"""
import struct
from collections import deque
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
ORIG_FILES = ROOT.parent.parent.parent / "4-released" / "flood" / "originals" / "FLOODGX" / "FILES"
AMIGA_ADF = ROOT.parent.parent.parent / "4-released" / "flood" / "alt" / "amiga" / "Flood (Bullfrog + Electronic Arts).adf"
OUT_BIN = ROOT / "work" / "disk_overlay" / "AM_GFX.BIN"
PREV_DIR = ROOT / "work" / "shots" / "amiga_prev"


def unpack_bf(data: bytes) -> bytes:
    _plen, ulen = struct.unpack(">II", data[:8])
    p = 8
    out = bytearray()
    while len(out) < ulen and p + 2 <= len(data):
        tag = struct.unpack(">h", data[p : p + 2])[0]
        p += 2
        if tag >= 0:
            ln = tag + 1
            out.extend(data[p : p + ln])
            p += ln
        else:
            ln = (-tag) + 1
            off = struct.unpack(">H", data[p : p + 2])[0]
            p += 2
            for i in range(ln):
                out.append(out[off + i])
    assert len(out) == ulen
    return bytes(out)


def read_amiga_file(adf: bytes, wanted: str) -> bytes:
    off = 0x1600
    while off < 0x1800 and adf[off] != 0:
        name = adf[off : off + 8].decode("ascii").rstrip("\x00 ")
        s_trk, _e_trk, length = struct.unpack(">HHI", adf[off + 8 : off + 16])
        if name == wanted:
            return adf[s_trk * 0x1600 : s_trk * 0x1600 + length]
        off += 16
    raise FileNotFoundError(wanted)


def decode_planar_idx(raw: bytes, w_bytes: int, h: int, planes: int) -> bytearray:
    plane_sz = w_bytes * h
    w = w_bytes * 8
    out = bytearray(w * h)
    for y in range(h):
        row = y * w
        for bi in range(w_bytes):
            bx = row + bi * 8
            for b in range(8):
                bit = 7 - b
                v = 0
                for p in range(planes):
                    if (raw[p * plane_sz + y * w_bytes + bi] >> bit) & 1:
                        v |= (1 << p)
                out[bx + b] = v
    return out


def encode_planar(idx: bytes, w: int, h: int, planes: int) -> bytes:
    assert w % 8 == 0
    wb = w // 8
    plane_sz = wb * h
    out = bytearray(plane_sz * planes)
    for y in range(h):
        row = y * w
        for bi in range(wb):
            bx = row + bi * 8
            for p in range(planes):
                byte = 0
                for b in range(8):
                    if (idx[bx + b] >> p) & 1:
                        byte |= 1 << (7 - b)
                out[p * plane_sz + y * wb + bi] = byte
    return bytes(out)


def crop_idx(buf: bytes, bw: int, x: int, y: int, w: int, h: int) -> bytearray:
    out = bytearray(w * h)
    for r in range(h):
        out[r * w : (r + 1) * w] = buf[(y + r) * bw + x : (y + r) * bw + x + w]
    return out


def paste_idx(dst: bytearray, dw: int, src: bytes, sw: int, sh: int, dx: int, dy: int, transparent: int = -1):
    dh = len(dst) // dw
    for r in range(sh):
        ty = dy + r
        if ty < 0 or ty >= dh:
            continue
        for c in range(sw):
            tx = dx + c
            if tx < 0 or tx >= dw:
                continue
            v = src[r * sw + c]
            if v != transparent:
                dst[ty * dw + tx] = v


def save_preview(idx: bytes, w: int, h: int, pal12, path: Path):
    path.parent.mkdir(parents=True, exist_ok=True)
    img = Image.new("P", (w, h))
    flat = []
    for c in pal12:
        flat.extend((((c >> 8) & 0xF) * 17, ((c >> 4) & 0xF) * 17, (c & 0xF) * 17))
    flat.extend([0] * (768 - len(flat)))
    img.putpalette(flat)
    img.putdata(idx)
    img.convert("RGB").save(path)


def rgb12_lerp(c1: int, c2: int, t: float) -> int:
    r = round(((c1 >> 8) & 0xF) * (1 - t) + ((c2 >> 8) & 0xF) * t)
    g = round(((c1 >> 4) & 0xF) * (1 - t) + ((c2 >> 4) & 0xF) * t)
    b = round((c1 & 0xF) * (1 - t) + (c2 & 0xF) * t)
    return ((max(0, min(15, r)) << 8) | (max(0, min(15, g)) << 4) | max(0, min(15, b)))


def compute_tile_air_mask(tile_bytes: bytes) -> list[int]:
    """Compute 16-word open-air mask for a 16x16 4-plane tile.

    Marks a color-0 4-connected component as open air iff it touches the tile
    border (border_pts >= 5), has size >= 20, and has >= 6 interior 3x3-clear
    core pixels. Thin mortar cracks inside solid rock tiles stay 0 (opaque).
    """
    occ = [[0] * 16 for _ in range(16)]
    for y in range(16):
        w0, w1, w2, w3 = struct.unpack(">4H", tile_bytes[y * 8 : y * 8 + 8])
        m = w0 | w1 | w2 | w3
        for x in range(16):
            if (m >> (15 - x)) & 1:
                occ[y][x] = 1

    comp_id = [[-1] * 16 for _ in range(16)]
    comps = []
    for y in range(16):
        for x in range(16):
            if occ[y][x] == 0 and comp_id[y][x] == -1:
                cid = len(comps)
                q = deque([(x, y)])
                comp_id[y][x] = cid
                pts = []
                bpts = 0
                while q:
                    cx, cy = q.popleft()
                    pts.append((cx, cy))
                    if cx == 0 or cx == 15 or cy == 0 or cy == 15:
                        bpts += 1
                    for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                        nx, ny = cx + dx, cy + dy
                        if 0 <= nx < 16 and 0 <= ny < 16 and occ[ny][nx] == 0 and comp_id[ny][nx] == -1:
                            comp_id[ny][nx] = cid
                            q.append((nx, ny))
                comps.append((pts, bpts))

    air = [[0] * 16 for _ in range(16)]
    for pts, bpts in comps:
        if len(pts) >= 12 and bpts >= 4:
            core = 0
            for px, py in pts:
                sol = 0
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        nx, ny = px + dx, py + dy
                        if 0 <= nx < 16 and 0 <= ny < 16 and occ[ny][nx]:
                            sol += 1
                if sol == 0:
                    core += 1
            if core >= 4:
                for px, py in pts:
                    air[py][px] = 1

    # Clean remaining exterior pockets on partial-air tiles (arch/platforms/tap).
    # Solid rock tiles have total_air == 0 so mortar cracks stay 100% opaque!
    total_air = sum(sum(r) for r in air)
    if total_air >= 24:
        for pts, bpts in comps:
            if bpts >= 2 and len(pts) >= 2:
                for px, py in pts:
                    air[py][px] = 1

    rows = []
    for y in range(16):
        w = 0
        for x in range(16):
            if air[y][x]:
                w |= 1 << (15 - x)
        rows.append(w)
    return rows


def rgb6_lerp(c1: tuple[int, int, int], c2: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    return (
        max(0, min(63, round(c1[0] * (1.0 - t) + c2[0] * t))),
        max(0, min(63, round(c1[1] * (1.0 - t) + c2[1] * t))),
        max(0, min(63, round(c1[2] * (1.0 - t) + c2[2] * t))),
    )


def rgb6_to_videl(c: tuple[int, int, int]) -> int:
    """Pack 6-bit RGB (0..63) into Falcon VIDEL $ffff9800 32-bit register: RRRRRR00 GGGGGG00 00000000 BBBBBB00."""
    return ((c[0] & 0x3F) << 26) | ((c[1] & 0x3F) << 18) | ((c[2] & 0x3F) << 2)


def rgb6_to_12(c: tuple[int, int, int]) -> int:
    return ((c[0] >> 2) << 8) | ((c[1] >> 2) << 4) | (c[2] >> 2)


def make_game_pal256(base16: tuple[int, ...],
                     sky_top6: tuple[int, int, int],
                     sky_bot6: tuple[int, int, int],
                     water_tint6: tuple[int, int, int]) -> tuple[list[int], list[int]]:
    """Orthogonal 8-bitplane gameplay palette (plane 4 = sole UNDERWATER bit!).

      Bank 0  (  0.. 15): Dry foreground
      Bank 1  ( 16.. 31): Underwater foreground (base16 tinted with water_tint)
      Bank 2  ( 32.. 47): Smooth dark cavern gradient steps 0..15 (y=0..95, p5=1, p7=0)
      Bank 3  ( 48.. 63): Underwater cavern gradient steps 0..15 (y=0..95, p4=1, p5=1, p7=0)
      Bank 6  ( 96..111): Bubbles (97,99) & subtle surface shimmer (98,100) (p5=1, p6=1, p4=0, p7=0)
      Bank 10 (160..175): Smooth dark cavern gradient steps 16..31 (y=96..191, p5=1, p7=1)
      Bank 11 (176..191): Underwater cavern gradient steps 16..31 (y=96..191, p4=1, p5=1, p7=1)

    Returns (pal256_12bit_words, grad18_64_videl_longs).
    """
    pal = [0] * 256
    water_tint12 = rgb6_to_12(water_tint6)
    sky_bot12 = rgb6_to_12(sky_bot6)
    # Bank 0 (0..15): Dry foreground
    for i in range(16):
        pal[i] = base16[i]
    # Bank 1 (16..31): Underwater foreground
    for i in range(16):
        if i == 0:
            pal[16] = rgb12_lerp(sky_bot12, water_tint12, 0.55)
        else:
            pal[16 + i] = rgb12_lerp(base16[i], water_tint12, 0.48)
    # 32-step smooth gradient (12-bit for TT030 + true 18-bit VIDEL longs for Falcon)
    dry32_6 = [rgb6_lerp(sky_top6, sky_bot6, s / 31.0) for s in range(32)]
    wet32_6 = [rgb6_lerp(c, water_tint6, 0.58) for c in dry32_6]
    for i in range(16):
        pal[32 + i] = rgb6_to_12(dry32_6[i])
        pal[48 + i] = rgb6_to_12(wet32_6[i])
        pal[160 + i] = rgb6_to_12(dry32_6[16 + i])
        pal[176 + i] = rgb6_to_12(wet32_6[16 + i])
    # Bank 6 (96..111): Crisp underwater bubble & subtle surface shimmer highlights
    particle_colors = [
        0x000, 0xfff, 0xdef, 0x8cf, 0x5bd, 0x28c, 0xfe8, 0xfb4,
        0xf72, 0xd40, 0xbfb, 0x7e8, 0x3b6, 0xeee, 0xaaa, 0x666,
    ]
    for i in range(16):
        pal[96 + i] = particle_colors[i]
    grad18_longs = [rgb6_to_videl(c) for c in dry32_6] + [rgb6_to_videl(c) for c in wet32_6]
    return pal, grad18_longs


def build():
    adf = AMIGA_ADF.read_bytes()
    rp = read_amiga_file(adf, "RUN_PROG")

    pal_blockA = struct.unpack(">16H", rp[0xE9FC : 0xE9FC + 32])
    pal_blockB = struct.unpack(">16H", rp[0xEA3C : 0xEA3C + 32])
    pal_blockC = struct.unpack(">16H", rp[0xEA7C : 0xEA7C + 32])
    # Exact ST pal 4 (FLO.FIC+$025a) so TEMPFILE matches ST HSS.SCR + HSF16.DAT identically!
    pal_hss = (
        0x000, 0x222, 0x444, 0x666,
        0x600, 0x820, 0xA40, 0xC60,
        0x888, 0xAAA, 0xCCC, 0xEEE,
        0x606, 0x828, 0xA4A, 0xC6C,
    )
    pal_end = struct.unpack(">16H", rp[0xCF28 : 0xCF28 + 32])  # VA $016458 (used at 0xc60c/0xc658 for END_SCREEN!)
    pal_title = struct.unpack(">32H", rp[0xEAFC : 0xEAFC + 64])
    pal_big = struct.unpack(">32H", rp[0x20DE : 0x20DE + 64])  # VA $00b60e (true BIG_PIC. 32c palette!)

    # 1. TITLE.SC (352x240x5 -> exact 320x200 crop at x=16, y=0)
    title_raw = unpack_bf(read_amiga_file(adf, "TITLE.SC"))
    title_idx = crop_idx(decode_planar_idx(title_raw, 44, 240, 5), 352, 16, 0, 320, 200)
    title_gfx = encode_planar(title_idx, 320, 200, 5)
    save_preview(title_idx, 320, 200, pal_title, PREV_DIR / "title_32c.png")

    # 2. TEMPFILE (High Score 352x240x4 -> exact 320x200 crop at x=16, y=0)
    # Swap pixel indices 4..7 <-> 8..11 so Amiga TEMPFILE matches ST pal 4 + HSF16.DAT!
    hss_raw = unpack_bf(read_amiga_file(adf, "TEMPFILE"))
    hss_idx = crop_idx(decode_planar_idx(hss_raw, 44, 240, 4), 352, 16, 0, 320, 200)
    for i, v in enumerate(hss_idx):
        if 4 <= v <= 7:
            hss_idx[i] = v + 4
        elif 8 <= v <= 11:
            hss_idx[i] = v - 4
    hss_gfx = encode_planar(hss_idx, 320, 200, 4)
    save_preview(hss_idx, 320, 200, pal_hss, PREV_DIR / "hss_16c.png")

    # 3. BIG_PIC. (320x500x5 -> 8 crisp 160x96 composed animation frames!)
    bp = decode_planar_idx(read_amiga_file(adf, "BIG_PIC."), 40, 500, 5)
    # Extract the 3 base 136x95 portrait frames centered inside 160x96 (dx=12, dy=0)
    base_pop = bytearray(160 * 96)
    paste_idx(base_pop, 160, crop_idx(bp, 320, 160, 0, 136, 95), 136, 95, 12, 0)
    base_open = bytearray(160 * 96)
    paste_idx(base_open, 160, crop_idx(bp, 320, 0, 96, 136, 95), 136, 95, 12, 0)
    base_goggles = bytearray(160 * 96)
    paste_idx(base_goggles, 160, crop_idx(bp, 320, 160, 192, 136, 95), 136, 95, 12, 0)
    goggles_only = bytearray(160 * 96)
    paste_idx(goggles_only, 160, crop_idx(bp, 320, 160, 96, 136, 95), 136, 95, 12, 0)

    # Compose smooth 8-frame sequence: squint -> grin -> smile -> arms raise -> goggles snap on -> look left/right -> ready!
    big_frames_idx = [
        bytearray(base_pop),                               # 0: pops out squinting
        bytearray(base_open),                              # 1: eyes open / grinning
    ]
    # Frames 2, 3, 4: mouth/expression animation overlaid on base_open (from strip y=288..320)
    for mx in (0, 72, 144):
        fr = bytearray(base_open)
        patch = crop_idx(bp, 320, mx, 288, 72, 32)
        paste_idx(fr, 160, patch, 72, 32, 44, 38)
        big_frames_idx.append(fr)
    # Frame 5: goggles slide down (goggles_only blended partway over face)
    fr5 = bytearray(base_open)
    paste_idx(fr5, 160, crop_idx(bp, 320, 160, 108, 136, 70), 136, 70, 12, 16, transparent=0)
    big_frames_idx.append(fr5)
    # Frame 6: goggles snapped on!
    big_frames_idx.append(bytearray(base_goggles))
    # Frame 7: goggles on + blinking golden eyes variation
    fr7 = bytearray(base_goggles)
    paste_idx(fr7, 160, crop_idx(bp, 320, 160, 108, 136, 62), 136, 62, 12, 24, transparent=0)
    big_frames_idx.append(fr7)

    big_gfx = b"".join(encode_planar(f, 160, 96, 5) for f in big_frames_idx)
    for i, f in enumerate(big_frames_idx):
        save_preview(f, 160, 96, pal_big, PREV_DIR / f"big_f{i}.png")

    # 4. END_SCRE (352x240x4 backdrop + 320x512x4 sprite sheet)
    es = read_amiga_file(adf, "END_SCRE")
    end_bg_idx = crop_idx(decode_planar_idx(es[:42240], 44, 240, 4), 352, 0, 0, 320, 200)
    end_bg_gfx = encode_planar(end_bg_idx, 320, 200, 4)
    save_preview(end_bg_idx, 320, 200, pal_end, PREV_DIR / "end_bg.png")

    e2 = decode_planar_idx(es[42240:], 40, 512, 4)
    # Build a crisp, 100% symmetrical 122x40 steamroller wheel from the unbroken
    # left half in row 0 (y=32..71, x=48..109 — zero tan gaps, full brass hub!).
    # Use sentinel 255 for transparent pixels OUTSIDE the tire arch so black
    # rubber (index 0) stays 100% opaque!
    wheel_w, wheel_h = 122, 40
    wheel_buf = bytearray([255] * (wheel_w * wheel_h))
    for ry in range(wheel_h):
        # Match exact circular tire silhouette (hub center rx=61 at top y=0)
        dy = ry + 1
        half = min(61, int((max(0.0, 40.0 * 40.0 - (40.0 - dy) * (40.0 - dy))) ** 0.5 * 1.54))
        for rx in range(61):
            src_x = 48 + rx
            val = e2[(32 + ry) * 320 + src_x]
            if rx >= 61 - half and val != 7:
                wheel_buf[ry * wheel_w + rx] = val
                wheel_buf[ry * wheel_w + (wheel_w - 1 - rx)] = val

    # Authentic splatter trail from e2 (row y=272..311, x=232..304 -> road splatter)
    splat_w, splat_h = 72, 24
    splat_buf = bytearray(v if v != 7 else 0 for v in crop_idx(e2, 320, 232, 288, splat_w, splat_h))

    end_strips_idx = []
    road_base = crop_idx(end_bg_idx, 320, 0, 0, 320, 48)

    # Frames 0..2: Quiffy climbs out of manhole and pops onto the street curb
    q_poses = [
        (116, 10, crop_idx(e2, 320, 192, 0, 32, 32)),  # peeking out of shaft
        (158, 7,  crop_idx(e2, 320, 256, 0, 32, 32)),  # climbing over curb
        (184, 7,  crop_idx(e2, 320, 288, 0, 32, 32)),  # standing on road
    ]
    for qx, qy, qimg in q_poses:
        st = bytearray(road_base)
        paste_idx(st, 320, qimg, 32, 32, qx, qy, transparent=0)
        end_strips_idx.append(st)

    # Frames 3..7: Symmetrical brass-hub steamroller wheel rolls left->right squishing Quiffy
    q_stand = crop_idx(e2, 320, 288, 0, 32, 32)
    q_startled = bytearray(v if v != 7 else 0 for v in crop_idx(e2, 320, 272, 152, 32, 36))
    for i, wx in enumerate((-48, 22, 92, 152, 224)):
        st = bytearray(road_base)
        if i == 0:
            paste_idx(st, 320, q_stand, 32, 32, 184, 7, transparent=0)
        elif i in (1, 2):
            # Quiffy notices the steamroller!
            paste_idx(st, 320, q_startled, 32, 36, 184, 4, transparent=0)
        else:
            # Squished splatter trail left on the road behind the roller
            paste_idx(st, 320, splat_buf, splat_w, splat_h, 162, 16, transparent=0)
        # Paste wheel aligned flush with the road curb baseline (y=0..39);
        # sentinel 255 keeps the solid black rubber tire opaque!
        paste_idx(st, 320, wheel_buf, wheel_w, wheel_h, wx, 0, transparent=255)
        end_strips_idx.append(st)

    end_strips_gfx = b"".join(encode_planar(s, 320, 48, 4) for s in end_strips_idx)
    for i, s in enumerate(end_strips_idx):
        save_preview(s, 320, 48, pal_end, PREV_DIR / f"end_s{i}.png")

    # 5. Three orthogonal 256-color gameplay palettes + true 18-bit Falcon VIDEL gradients
    gp_results = (
        make_game_pal256(pal_blockA, (1, 2, 7), (4, 14, 24), (8, 28, 48)),    # BLOCKA: deep slate-blue cavern + cyan-blue water
        make_game_pal256(pal_blockB, (1, 5, 2), (6, 18, 12), (8, 36, 26)),    # BLOCKB: mossy emerald cavern + jade water
        make_game_pal256(pal_blockC, (6, 2, 7), (16, 8, 22), (16, 24, 46)),   # BLOCKC: moody crimson-indigo + deep violet-blue water
    )
    game_pals_bytes = b"".join(struct.pack(">256H", *p[0]) for p in gp_results)
    game_grad18_bytes = b"".join(struct.pack(">64I", *p[1]) for p in gp_results)

    # 6. Precomputed morphological open-air masks for ST BLOCKA/B/C (3 x 256 x 32 B = 24,576 B)
    air_masks_chunks = []
    for blk_name in ("BLOCKA.BLK", "BLOCKB.BLK", "BLOCKC.BLK"):
        raw_blk = unpack_bf((ORIG_FILES / blk_name).read_bytes())
        assert len(raw_blk) >= 256 * 128, f"{blk_name} too short: {len(raw_blk)}"
        t_masks = bytearray()
        for tid in range(256):
            if tid == 3:
                # FLO.FIC ($00941a) clears tile $03 in RAM to all zeros at level load
                # while leaving $03 in the map; mark it 100% open air (no black squares!).
                rows = [0xFFFF] * 16
            else:
                rows = compute_tile_air_mask(raw_blk[tid * 128 : (tid + 1) * 128])
            t_masks.extend(struct.pack(">16H", *rows))
        air_masks_chunks.append(bytes(t_masks))
    air_masks_bytes = b"".join(air_masks_chunks)

    # Assemble binary
    header_sz = 64
    chunks = []
    cur = header_sz

    def add(b: bytes) -> int:
        nonlocal cur
        if cur & 1:
            chunks.append(b"\x00")
            cur += 1
        off = cur
        chunks.append(b)
        cur += len(b)
        return off

    off_title_pal = add(struct.pack(">32H", *pal_title))
    off_title_gfx = add(title_gfx)
    off_hss_pal = add(struct.pack(">16H", *pal_hss))
    off_hss_gfx = add(hss_gfx)
    off_big_frames = add(big_gfx)
    off_end_bg = add(end_bg_gfx)
    off_end_strips = add(end_strips_gfx)
    off_game_pals = add(game_pals_bytes)
    off_end_pal = add(struct.pack(">16H", *pal_end))
    off_big_pal = add(struct.pack(">32H", *pal_big))
    off_air_masks = add(air_masks_bytes)
    off_grad18 = add(game_grad18_bytes)

    hdr = struct.pack(
        ">4s10I5I",
        b"FGX1",
        off_title_pal,
        off_title_gfx,
        off_hss_pal,
        off_hss_gfx,
        off_big_frames,
        len(big_frames_idx),
        off_end_bg,
        off_end_strips,
        len(end_strips_idx),
        off_game_pals,
        cur,
        off_end_pal,
        off_big_pal,
        off_air_masks,
        off_grad18,
    )
    hdr = hdr + b"\x00" * (header_sz - len(hdr))
    assert len(hdr) == 64
    blob = hdr + b"".join(chunks)
    OUT_BIN.parent.mkdir(parents=True, exist_ok=True)
    OUT_BIN.write_bytes(blob)
    print(f"Wrote {OUT_BIN} ({len(blob):,} B)")
    print(f"  title_gfx={len(title_gfx):,}B  hss_gfx={len(hss_gfx):,}B  "
          f"big_frames={len(big_frames_idx)}x9600B  end_bg={len(end_bg_gfx):,}B  "
          f"end_strips={len(end_strips_idx)}x7680B  game_pals={len(game_pals_bytes)}B  "
          f"big_pal=64B  air_masks={len(air_masks_bytes):,}B")
    print(f"  Previews saved to {PREV_DIR}/")


if __name__ == "__main__":
    build()
