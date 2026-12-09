#!/usr/bin/env python3
"""Build patched Operation Stealth assets (PROCS0, SINTRO2, Amiga audio, VOL.CNF) into build/hd/OPSTEAL/."""

import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
from cine_tools import (
    build_bundle,
    build_vol_cnf,
    cine_unpack,
    extract_adf_file,
    parse_bundle,
    parse_bundle_raw,
)

AMIGA_DIR = ROOT / "alt/amiga"
ADF_1 = AMIGA_DIR / "Operation Stealth v3.7 (1990)(Delphine - U.S. Gold)(Disk 1 of 3)[cr PDX].adf"
ADF_2 = AMIGA_DIR / "Operation Stealth v3.7 (1990)(Delphine - U.S. Gold)(Disk 2 of 3)[cr PDX].adf"
ADF_3 = AMIGA_DIR / "Operation Stealth v3.7 (1990)(Delphine - U.S. Gold)(Disk 3 of 3)[cr PDX].adf"

# Compact 4x5 pixel font for discreet title credit
FONT_4X5 = {
    "e": [0b0000, 0b0110, 0b1110, 0b1000, 0b0110],
    "n": [0b0000, 0b1110, 0b1010, 0b1010, 0b1010],
    "h": [0b1000, 0b1110, 0b1010, 0b1010, 0b1010],
    "a": [0b0000, 0b0110, 0b1010, 0b1110, 0b1010],
    "c": [0b0000, 0b0110, 0b1000, 0b1000, 0b0110],
    "d": [0b0010, 0b0110, 0b1010, 0b1010, 0b0110],
    "b": [0b1000, 0b1110, 0b1010, 0b1010, 0b1110],
    "y": [0b0000, 0b1010, 0b1010, 0b0110, 0b1100],
    "p": [0b0000, 0b1110, 0b1010, 0b1110, 0b1000],
    "r": [0b0000, 0b0110, 0b1000, 0b1000, 0b1000],
    "g": [0b0000, 0b0110, 0b1010, 0b0110, 0b1100],
    "v": [0b0000, 0b1010, 0b1010, 0b1010, 0b0100],
    "1": [0b0100, 0b1100, 0b0100, 0b0100, 0b1110],
    "0": [0b0100, 0b1010, 0b1010, 0b1010, 0b0100],
    ".": [0b0000, 0b0000, 0b0000, 0b0000, 0b0100],
    "_": [0b0000, 0b0000, 0b0000, 0b0000, 0b1110],
    " ": [0b0000, 0b0000, 0b0000, 0b0000, 0b0000],
}


def draw_pi1_text(pi1: bytearray, x0: int, y0: int, text: str, color_idx: int) -> None:
    """Draw 4x5 text into an unpacked 320x200x4bpp .PI1 buffer."""
    for ci, ch in enumerate(text):
        glyph = FONT_4X5.get(ch, FONT_4X5[" "])
        cx = x0 + ci * 4
        for row in range(5):
            bits = glyph[row]
            py = y0 + row
            if not (0 <= py < 200):
                continue
            for col in range(4):
                if (bits >> (3 - col)) & 1:
                    px = cx + col
                    if not (0 <= px < 320):
                        continue
                    word_off = 34 + py * 160 + (px >> 4) * 8
                    bit = 15 - (px & 15)
                    for plane in range(4):
                        w = struct.unpack_from(">H", pi1, word_off + plane * 2)[0]
                        if (color_idx >> plane) & 1:
                            w |= 1 << bit
                        else:
                            w &= ~(1 << bit)
                        struct.pack_into(">H", pi1, word_off + plane * 2, w)


def patch_auto00(auto_bytes: bytes) -> bytes:
    """Keep MASKB.PI1 copy protection interactive; export answer row & menu X to globals."""
    def _patch(scripts: list[bytearray]) -> None:
        s3 = scripts[3]
        pos = s3.index(b"\x53\xc8\x00\x00\x63")
        # local[3] = obj[0xeb].param5 (0..12); global[0xe1] = local[3]
        # local[3] = obj[0xf0].x;             global[0xe0] = local[3]
        ins = bytes.fromhex("02eb050353e1010302f0010353e00103")
        s3[pos:pos] = ins
        # Make any pixel inside the 32x18 "OK" sprite box clickable (set costume 0 -> 15; sprite only uses 0 and 13)
        ok_old = bytes.fromhex("08e6008800b400c8009701e6060000")
        ok_new = bytes.fromhex("08e6008800b400c8009701e606000f")
        assert s3.count(ok_old) == 1, f"Expected 1 OK setup in AUTO00 script[3], found {s3.count(ok_old)}"
        ok_pos = s3.index(ok_old)
        s3[ok_pos : ok_pos + len(ok_old)] = ok_new
        # Make any colour picked on the card succeed on the first try
        for old_hex, new_hex in [
            ("0f0101022530", "0f0101012530"),   # cmp local[1], local[1] (always equal)
            ("0f0f000002241d", "0f0f000001241d"), # 1 pick passes immediately
            ("54f00000022513", "53f00000021f1c"), # set global[0xf0]=2 (Airport room 02) & PASS
        ]:
            old_b = bytes.fromhex(old_hex)
            new_b = bytes.fromhex(new_hex)
            assert s3.count(old_b) == 1, f"Expected 1 {old_hex} in AUTO00 script[3], found {s3.count(old_b)}"
            p = s3.index(old_b)
            s3[p : p + len(old_b)] = new_b
        # Disable Delphine's anti-colouring tamper check (scans MASKB.PI1 for colours 1..8, 12..15)
        scripts[10] = bytearray(b"\x51\x00")

    return patch_prc_scripts(auto_bytes, _patch)


def colorize_maskb_pi1(pi1_bytes: bytes) -> bytes:
    """Colour MASKB.PI1 regions using the real box copy-protection card reference."""
    from PIL import Image

    ref = Image.open(ROOT / "patches/color_card_ref.png").convert("RGB")
    ref = ref.rotate(90, expand=True).resize((320, 200), Image.Resampling.LANCZOS)
    ref_px = ref.load()

    # 13 box-card colours in indices 0..12 + UI colours in 13..15
    st_pal = [
        0x000,  # 0: Black
        0x761,  # 1: Yellow
        0x741,  # 2: Orange
        0x421,  # 3: Brown
        0x444,  # 4: Grey
        0x734,  # 5: Pink
        0x314,  # 6: Purple
        0x357,  # 7: Light Blue
        0x126,  # 8: Dark Blue
        0x252,  # 9: Light Green
        0x611,  # 10: Red
        0x142,  # 11: Dark Green
        0x777,  # 12: White
        0x700,  # 13: Red UI selector
        0x243,  # 14: Dark Green UI menu
        0x765,  # 15: White UI text
    ]
    pal_rgb = [
        (40, 40, 45),    # 0: Black
        (225, 210, 65),  # 1: Yellow
        (215, 105, 55),  # 2: Orange
        (125, 75, 55),   # 3: Brown
        (140, 140, 145), # 4: Grey
        (205, 75, 110),  # 5: Pink
        (105, 55, 125),  # 6: Purple
        (110, 155, 205), # 7: Light Blue
        (55, 95, 185),   # 8: Dark Blue
        (115, 165, 95),  # 9: Light Green
        (200, 45, 50),   # 10: Red
        (65, 125, 75),   # 11: Dark Green
        (225, 225, 225), # 12: White
    ]

    pix = pi1_bytes[34:32034]
    grid = bytearray(320 * 200)
    for y in range(200):
        ro = y * 160
        for col16 in range(20):
            p0, p1, p2, p3 = struct.unpack_from(">HHHH", pix, ro + col16 * 8)
            any_nz = p0 | p1 | p2 | p3
            if any_nz:
                bx = col16 * 16
                for bit in range(16):
                    if (any_nz >> (15 - bit)) & 1:
                        grid[y * 320 + bx + bit] = 1

    vis = bytearray(320 * 200)
    out_grid = bytearray(320 * 200)
    for y in range(200):
        for x in range(320):
            start = y * 320 + x
            if grid[start] == 0 or vis[start]:
                continue
            stack = [start]
            vis[start] = 1
            pts = []
            rs, gs, bs = [], [], []
            while stack:
                p = stack.pop()
                pts.append(p)
                py, px = divmod(p, 320)
                r, g, b = ref_px[px, py]
                rs.append(r)
                gs.append(g)
                bs.append(b)
                if py > 0 and grid[p - 320] and not vis[p - 320]:
                    vis[p - 320] = 1
                    stack.append(p - 320)
                if py < 199 and grid[p + 320] and not vis[p + 320]:
                    vis[p + 320] = 1
                    stack.append(p + 320)
                if px > 0 and grid[p - 1] and not vis[p - 1]:
                    vis[p - 1] = 1
                    stack.append(p - 1)
                if px < 319 and grid[p + 1] and not vis[p + 1]:
                    vis[p + 1] = 1
                    stack.append(p + 1)
            rs.sort()
            gs.sort()
            bs.sort()
            mid = len(pts) // 2
            mr, mg, mb = rs[mid], gs[mid], bs[mid]
            best_idx = 0
            best_d = 1 << 30
            for idx, (pr, pg, pb) in enumerate(pal_rgb):
                dr, dg, db = mr - pr, mg - pg, mb - pb
                d = 2 * dr * dr + 4 * dg * dg + 3 * db * db
                if d < best_d:
                    best_d = d
                    best_idx = idx
            for p in pts:
                out_grid[p] = best_idx

    out_hdr = bytearray(pi1_bytes[:34])
    for idx, col in enumerate(st_pal):
        struct.pack_into(">H", out_hdr, 2 + idx * 2, col)

    out_pix = bytearray(32000)
    for y in range(200):
        ro = y * 160
        go = y * 320
        for col16 in range(20):
            p0 = p1 = p2 = p3 = 0
            bx = col16 * 16
            for bit in range(16):
                c = out_grid[go + bx + bit]
                if c:
                    m = 1 << (15 - bit)
                    if c & 1: p0 |= m
                    if c & 2: p1 |= m
                    if c & 4: p2 |= m
                    if c & 8: p3 |= m
            struct.pack_into(">HHHH", out_pix, ro + col16 * 8, p0, p1, p2, p3)
    return bytes(out_hdr) + bytes(out_pix) + pi1_bytes[32034:]


def normalize_sample_to_apl(data: bytes) -> bytes:
    """Normalize an Amiga or ST sample to 22-byte 'APL\\x00' header + 8-bit signed PCM."""
    if data[:4] == b"SPL\x00":
        # 4-bit nibble-packed ST sample after 22-byte header -> unpack to 8-bit signed PCM
        nib_data = data[22:]
        pcm = bytearray(len(nib_data) * 2)
        for i, b in enumerate(nib_data):
            hi = ((b >> 4) - 8) << 4
            lo = ((b & 0xF) - 8) << 4
            pcm[i * 2] = hi & 0xFF
            pcm[i * 2 + 1] = lo & 0xFF
        raw_pcm = bytes(pcm)
    elif data[:4] == b"FORM":
        # IFF 8SVX -> extract BODY chunk
        bidx = data.find(b"BODY")
        if bidx != -1:
            blen = struct.unpack_from(">I", data, bidx + 4)[0]
            raw_pcm = data[bidx + 8 : bidx + 8 + blen]
        else:
            raw_pcm = data[22:]
    elif len(data) > 22:
        raw_pcm = data[22:]
    else:
        raw_pcm = data

    # Pad to even length
    if len(raw_pcm) & 1:
        raw_pcm += b"\x00"
    hdr = (
        b"APL\x00"
        + struct.pack(">HH", len(raw_pcm), 1)
        + b"\x00\x00\x00\x00\x00\x00\x00\x01\x00\x00\x00\x00\x00\x00"
    )
    return hdr + raw_pcm


def patch_prc_scripts(prc_bytes: bytes, fn) -> bytes:
    """Unpack script table of a .PRC, apply fn(scripts_list), and rebuild .PRC."""
    nscripts = struct.unpack_from(">H", prc_bytes, 0)[0]
    sizes = list(struct.unpack_from(f">{nscripts}H", prc_bytes, 2))
    scripts = []
    off = 2 + nscripts * 2
    for sz in sizes:
        scripts.append(bytearray(prc_bytes[off : off + sz]))
        off += sz
    fn(scripts)
    out = bytearray(struct.pack(">H", nscripts))
    out.extend(struct.pack(f">{nscripts}H", *[len(s) for s in scripts]))
    for s in scripts:
        out.extend(s)
    return bytes(out)


def story_wrap_timer(script: bytearray, target_bytes: bytes, story_bytes: bytes, lbl1: int = 0x2E, lbl2: int = 0x2F) -> None:
    """Replace `target_bytes` with: if global[0xfe]==1 { story_bytes } else { target_bytes }."""
    assert lbl1 < 0x32 and lbl2 < 0x32, f"Cine ScriptInstance only supports labels 0..49, got {lbl1}, {lbl2}"
    idx = script.index(target_bytes)
    rep = (
        bytes([0x54, 0xFE, 0x00, 0x00, 0x01, 0x25, lbl1])
        + story_bytes
        + bytes([0x1F, lbl2, 0x1E, lbl1])
        + target_bytes
        + bytes([0x1E, lbl2])
    )
    script[idx : idx + len(target_bytes)] = rep


def story_skip_death_at_label(script: bytearray, after_header_needle: bytes, end_lbl: int = 0x30) -> None:
    """Insert `if global[0xfe]==1 -> END_SCRIPT` right after `after_header_needle`."""
    assert end_lbl < 0x32, f"Cine ScriptInstance only supports labels 0..49, got {end_lbl}"
    idx = script.index(after_header_needle) + len(after_header_needle)
    ins = bytes([0x54, 0xFE, 0x00, 0x00, 0x01, 0x25, end_lbl, 0x51, 0x1E, end_lbl])
    script[idx:idx] = ins


def patch_laby_or_egou(prc_bytes: bytes) -> bytes:
    """Story Mode invincibility + F6 maze skip for LABY.PRC / EGOU.PRC."""
    def _patch(scripts: list[bytearray]) -> None:
        # Script 46 (MORT_JOHN): invincible in Story Mode
        story_skip_death_at_label(scripts[46], b"MORT_JOHN\x00", 0x30)
        # Script 2 (DRAW_SCREEN): F6 maze skip (global[0xfd]==1 -> clear 0xfd, set 0xe5=9, run script 9)
        s2 = scripts[2]
        idx = s2.index(b"DRAW_SCREEN\x00") + len(b"DRAW_SCREEN\x00")
        skip_blk = bytes([
            0x54, 0xFD, 0x00, 0x00, 0x01, 0x25, 0x2F,
            0x53, 0xFD, 0x00, 0x00, 0x00,
            0x53, 0xE5, 0x00, 0x00, 0x09,
            0x32, 0x09, 0x51,
            0x1E, 0x2F,
        ])
        s2[idx:idx] = skip_blk
    return patch_prc_scripts(prc_bytes, _patch)


def patch_airport_prc(prc_bytes: bytes) -> bytes:
    """Story Mode 2x oxygen + reliable surface breathing in underwater caves (AIRPORT.PRC scripts 25 & 46)."""
    def _patch(scripts: list[bytearray]) -> None:
        story_wrap_timer(
            scripts[46],
            bytes.fromhex("04ca010002"),  # oxygen bar drain 2 -> 1
            bytes.fromhex("04ca010001"),
            0x2E, 0x2F,
        )
        # Fix surface breathing threshold (y <= 78 instead of y <= 70) so surfacing in any air pocket
        # across Rooms 28, 29, 30 (including Room 29's y=77 pocket) always refills oxygen
        s46 = scripts[46]
        surf_old = bytes.fromhex("07010200462303")
        assert s46.count(surf_old) == 1, f"Expected 1 surface threshold in AIRPORT script[46], found {s46.count(surf_old)}"
        p46 = s46.index(surf_old)
        s46[p46 : p46 + len(surf_old)] = bytes.fromhex("070102004e2303")

        s25 = scripts[25]
        exit_old = bytes.fromhex("0701020046200a")
        assert s25.count(exit_old) == 1, f"Expected 1 exit surface check in AIRPORT script[25], found {s25.count(exit_old)}"
        p25 = s25.index(exit_old)
        s25[p25 : p25 + len(exit_old)] = bytes.fromhex("070102004a200a")
    return patch_prc_scripts(prc_bytes, _patch)


def patch_bateau7_prc(prc_bytes: bytes) -> bytes:
    """Story Mode +50% underwater rescue timer (BATEAU7.PRC script 13)."""
    def _patch(scripts: list[bytearray]) -> None:
        s13 = scripts[13]
        story_wrap_timer(s13, bytes.fromhex("0a0100012c"), bytes.fromhex("0a010001c2"), 0x2A, 0x2B)
        story_wrap_timer(s13, bytes.fromhex("0a010000c8"), bytes.fromhex("0a0100012c"), 0x2C, 0x2D)
        story_wrap_timer(s13, bytes.fromhex("0a0100001e"), bytes.fromhex("0a0100002d"), 0x2E, 0x2F)
    return patch_prc_scripts(prc_bytes, _patch)


def patch_palais1_prc(prc_bytes: bytes) -> bytes:
    """Story Mode jet-ski / shark collision invincibility (PALAIS1.PRC scripts 27, 28, 34)."""
    def _patch(scripts: list[bytearray]) -> None:
        for idx, lbl in [(27, 0x0A), (28, 0x0A)]:
            s = scripts[idx]
            p = s.index(b"\x25" + bytes([lbl])) + 2
            s[p:p] = bytes([0x54, 0xFE, 0x00, 0x00, 0x01, 0x24, lbl])
        s34 = scripts[34]
        p34 = s34.index(b"\x1e\x2d") + 2
        s34[p34:p34] = bytes([0x54, 0xFE, 0x00, 0x00, 0x01, 0x24, 0x01])
    return patch_prc_scripts(prc_bytes, _patch)


def patch_sousmar2_prc(prc_bytes: bytes) -> bytes:
    """Story Mode shark chase collision invincibility (SOUSMAR2.PRC script 36)."""
    def _patch(scripts: list[bytearray]) -> None:
        s36 = scripts[36]
        p = s36.index(b"\x25\x0b") + 2
        s36[p:p] = bytes([0x54, 0xFE, 0x00, 0x00, 0x01, 0x24, 0x0B])
    return patch_prc_scripts(prc_bytes, _patch)


def patch_salle59_prc(prc_bytes: bytes) -> bytes:
    """Story Mode 3x Otto fight timer (SALLE59.PRC script 19)."""
    def _patch(scripts: list[bytearray]) -> None:
        story_wrap_timer(scripts[19], bytes.fromhex("0a01000082"), bytes.fromhex("0a01000186"), 0x2E, 0x2F)
    return patch_prc_scripts(prc_bytes, _patch)


def patch_ile_prc(prc_bytes: bytes) -> bytes:
    """Story Mode 3x helicopter / bomb / lifeboat timers (ILE.PRC scripts 22, 24)."""
    def _patch(scripts: list[bytearray]) -> None:
        story_wrap_timer(scripts[22], bytes.fromhex("0a01000014"), bytes.fromhex("0a0100003c"), 0x2E, 0x2F)
        story_wrap_timer(scripts[24], bytes.fromhex("0a020000c8"), bytes.fromhex("0a020001f4"), 0x2B, 0x2C)
        story_wrap_timer(scripts[24], bytes.fromhex("0a02000032"), bytes.fromhex("0a02000096"), 0x2D, 0x2E)
    return patch_prc_scripts(prc_bytes, _patch)


def erode_ct_pi1(pi1_bytes: bytes, radius: int = 2) -> bytes:
    """Erode non-zero collision pixels in a 320x200x4bpp _CT.PI1 mask by `radius` pixels."""
    hdr = pi1_bytes[:34]
    pix = pi1_bytes[34:32034]
    grid = bytearray(320 * 200)
    for y in range(200):
        row_off = y * 160
        for col16 in range(20):
            p0, p1, p2, p3 = struct.unpack_from(">HHHH", pix, row_off + col16 * 8)
            any_nz = p0 | p1 | p2 | p3
            if any_nz:
                base_x = col16 * 16
                for bit in range(16):
                    if (any_nz >> (15 - bit)) & 1:
                        c = (
                            ((p0 >> (15 - bit)) & 1)
                            | (((p1 >> (15 - bit)) & 1) << 1)
                            | (((p2 >> (15 - bit)) & 1) << 2)
                            | (((p3 >> (15 - bit)) & 1) << 3)
                        )
                        grid[y * 320 + base_x + bit] = c

    eroded = bytearray(320 * 200)
    for y in range(radius, 200 - radius):
        for x in range(radius, 320 - radius):
            c = grid[y * 320 + x]
            if c == 0:
                continue
            keep = True
            for dy in range(-radius, radius + 1):
                row = (y + dy) * 320
                for dx in range(-radius, radius + 1):
                    if grid[row + x + dx] == 0:
                        keep = False
                        break
                if not keep:
                    break
            if keep:
                eroded[y * 320 + x] = c

    out_pix = bytearray(32000)
    for y in range(200):
        row_off = y * 160
        g_off = y * 320
        for col16 in range(20):
            p0 = p1 = p2 = p3 = 0
            bx = col16 * 16
            for bit in range(16):
                c = eroded[g_off + bx + bit]
                if c:
                    m = 1 << (15 - bit)
                    if c & 1: p0 |= m
                    if c & 2: p1 |= m
                    if c & 4: p2 |= m
                    if c & 8: p3 |= m
            struct.pack_into(">HHHH", out_pix, row_off + col16 * 8, p0, p1, p2, p3)
    return hdr + bytes(out_pix) + pi1_bytes[32034:]


def patch_intro_skip(prc_bytes: bytes, clear_on_airport: bool = False) -> bytes:
    """Mark intro active (global[0xf4]=1) so Esc brings up the Skip Intro dialog."""
    def _patch(scripts: list[bytearray]) -> None:
        scripts[1] = bytearray.fromhex("53f4000001") + scripts[1]
        if clear_on_airport:
            target = b"\x42\x00AIRPORT.PRC\x00"
            pos = scripts[4].index(target)
            scripts[4][pos:pos] = bytes.fromhex("53f4000000")

    return patch_prc_scripts(prc_bytes, _patch)


def build_procs0(out_dir: Path) -> None:
    raw = parse_bundle_raw((ROOT / "originals/OPSTEALE/FILES/PROCS0").read_bytes())
    am_procs0 = parse_bundle(extract_adf_file(ADF_1, "PROCS0"))
    entries = []
    for name, blob, usz in raw:
        unp = blob if len(blob) == usz else cine_unpack(blob)
        if name == "AUTO00.PRC":
            patched = patch_auto00(am_procs0["AUTO00.PRC"])
            entries.append((name, patched, len(patched)))
        elif name == "INTRO3.PRC":
            patched = patch_intro_skip(am_procs0["INTRO3.PRC"], clear_on_airport=False)
            entries.append((name, patched, len(patched)))
        elif name == "STARTA.PRC":
            patched = patch_intro_skip(unp, clear_on_airport=True)
            entries.append((name, patched, len(patched)))
        elif name == "MASKG.REL":
            am_maskg = am_procs0["MASKG.REL"]
            entries.append((name, am_maskg, len(am_maskg)))
        elif name == "SALLE59.PRC":
            patched = patch_salle59_prc(unp)
            entries.append((name, patched, len(patched)))
        elif name == "ILE.PRC":
            patched = patch_ile_prc(unp)
            entries.append((name, patched, len(patched)))
        else:
            entries.append((name, blob, usz))
    (out_dir / "PROCS0").write_bytes(build_bundle(entries))


def build_procs1_and_2(out_dir: Path) -> None:
    raw1 = parse_bundle_raw((ROOT / "originals/OPSTEALE/FILES/PROCS1").read_bytes())
    e1 = []
    for name, blob, usz in raw1:
        unp = blob if len(blob) == usz else cine_unpack(blob)
        if name == "AIRPORT.PRC":
            p = patch_airport_prc(unp)
            e1.append((name, p, len(p)))
        elif name == "LABY.PRC":
            p = patch_laby_or_egou(unp)
            e1.append((name, p, len(p)))
        else:
            e1.append((name, blob, usz))
    (out_dir / "PROCS1").write_bytes(build_bundle(e1))

    raw2 = parse_bundle_raw((ROOT / "originals/OPSTEALE/FILES/PROCS2").read_bytes())
    e2 = []
    for name, blob, usz in raw2:
        unp = blob if len(blob) == usz else cine_unpack(blob)
        if name == "BATEAU7.PRC":
            p = patch_bateau7_prc(unp)
            e2.append((name, p, len(p)))
        elif name == "PALAIS1.PRC":
            p = patch_palais1_prc(unp)
            e2.append((name, p, len(p)))
        elif name == "SOUSMAR2.PRC":
            p = patch_sousmar2_prc(unp)
            e2.append((name, p, len(p)))
        elif name == "EGOU.PRC":
            p = patch_laby_or_egou(unp)
            e2.append((name, p, len(p)))
        else:
            e2.append((name, blob, usz))
    (out_dir / "PROCS2").write_bytes(build_bundle(e2))


def build_sd01c(out_dir: Path) -> None:
    (out_dir / "SD01C").write_bytes((ROOT / "originals/OPSTEALE/FILES/SD01C").read_bytes())


def build_sintro2(out_dir: Path) -> None:
    raw = parse_bundle_raw((ROOT / "originals/OPSTEALE/FILES/SINTRO2").read_bytes())
    entries = []
    for name, blob, usz in raw:
        if name == "CIEL03.PI1":
            pi1 = bytearray(cine_unpack(blob))
            draw_pi1_text(pi1, 206, 189, "enhanced by dad_prg v1.0", 14)
            entries.append((name, bytes(pi1), len(pi1)))
        elif name == "MASKB.PI1":
            colored = colorize_maskb_pi1(cine_unpack(blob))
            entries.append((name, colored, len(colored)))
        else:
            entries.append((name, blob, usz))
    (out_dir / "SINTRO2").write_bytes(build_bundle(entries))


def build_amiga_audio(out_dir: Path) -> None:
    # Copy SDSONS, SDSONS2, SDSONS3 directly from Amiga ADFs
    for adf, bname in [(ADF_1, "SDSONS"), (ADF_2, "SDSONS2"), (ADF_3, "SDSONS3")]:
        data = extract_adf_file(adf, bname)
        (out_dir / bname).write_bytes(data)

    # Extract and normalize SAMPLES, SAMPLES2, SAMPLES3
    st_samples = parse_bundle((ROOT / "originals/OPSTEALE/FILES/SAMPLES").read_bytes())
    for adf, bname in [(ADF_1, "SAMPLES"), (ADF_2, "SAMPLES2"), (ADF_3, "SAMPLES3")]:
        raw = parse_bundle_raw(extract_adf_file(adf, bname))
        entries = []
        seen = set()
        for name, blob, usz in raw:
            if bname == "SAMPLES" and name == "TELEX___.SPL":
                # Restore Amiga typing SFX at 50% volume
                unp = blob if len(blob) == usz else cine_unpack(blob)
                norm_buf = bytearray(normalize_sample_to_apl(unp))
                for i in range(22, len(norm_buf)):
                    s = norm_buf[i] - 256 if norm_buf[i] >= 128 else norm_buf[i]
                    norm_buf[i] = (s >> 1) & 0xFF
                norm = bytes(norm_buf)
            else:
                unp = blob if len(blob) == usz else cine_unpack(blob)
                norm = normalize_sample_to_apl(unp)
            entries.append((name, norm, len(norm)))
            seen.add(name)
        # Keep STBY0105.SPL in SAMPLES if absent from Amiga SAMPLES
        if bname == "SAMPLES" and "STBY0105.SPL" not in seen and "STBY0105.SPL" in st_samples:
            norm = normalize_sample_to_apl(st_samples["STBY0105.SPL"])
            entries.append(("STBY0105.SPL", norm, len(norm)))
        (out_dir / bname).write_bytes(build_bundle(entries))


def rebuild_vol_cnf(out_dir: Path) -> None:
    # 18 bundles in standard 3-disk order (matching VOL.1 / VOL.2 / VOL.3)
    specs = [
        ("SDSONS", 1),
        ("PROCS0", 1),
        ("SINTRO2", 1),
        ("SD03", 1),
        ("SAMPLES", 1),
        ("SAMPLES2", 2),
        ("PROCS1", 2),
        ("SD01A", 2),
        ("SD01B", 2),
        ("SD01C", 2),
        ("SD01D", 2),
        ("SDSONS2", 2),
        ("LABYBASE", 2),
        ("PROCS2", 3),
        ("SD02", 3),
        ("SDSONS3", 3),
        ("SAMPLES3", 3),
        ("EGOUBASE", 3),
    ]
    vol_list = []
    for bname, disk_num in specs:
        raw = parse_bundle_raw((out_dir / bname).read_bytes())
        names = [e[0] for e in raw]
        vol_list.append((bname, disk_num, names))
    (out_dir / "VOL.CNF").write_bytes(build_vol_cnf(vol_list))
    (out_dir / "VOL.1").write_bytes(b"SDSONS\r\nPROCS0\r\nSINTRO2\r\nSD03\r\nSAMPLES\r\n")
    (out_dir / "VOL.2").write_bytes(b"SAMPLES2\r\nPROCS1\r\nSD01A\r\nSD01B\r\nSD01C\r\nSD01D\r\nSDSONS2\r\nLABYBASE\r\n")
    (out_dir / "VOL.3").write_bytes(b"PROCS2\r\nSD02\r\nSDSONS3\r\nSAMPLES3\r\nEGOUBASE\r\n")


def build_mode_screen(build_dir: Path) -> None:
    """Build 320x200x16-colour STe spy-console mode selection screen (build/mode_screen.rle)."""
    from PIL import Image

    def ste_col(r4: int, g4: int, b4: int) -> int:
        return (
            (((r4 >> 1) | ((r4 & 1) << 3)) << 8)
            | (((g4 >> 1) | ((g4 & 1) << 3)) << 4)
            | ((b4 >> 1) | ((b4 & 1) << 3))
        )

    pal_4bit = [
        (0, 0, 0),     #  0: Black
        (1, 2, 4),     #  1: Deep navy
        (2, 4, 6),     #  2: Dark gunmetal
        (4, 6, 8),     #  3: Mid steel
        (7, 9, 11),    #  4: Light steel / silver
        (1, 5, 6),     #  5: Deep teal
        (3, 9, 10),    #  6: Tropical cyan
        (9, 13, 13),   #  7: Pale sky / searchlight
        (2, 6, 2),     #  8: Dark palm green
        (6, 10, 4),    #  9: Warm palm green
        (6, 4, 2),     # 10: Dark brown
        (11, 7, 4),    # 11: Warm tan / skin shadow
        (14, 11, 8),   # 12: Skin highlight / sand
        (12, 3, 2),    # 13: Spy crimson
        (15, 11, 2),   # 14: Spy gold
        (15, 15, 14),  # 15: Warm white
    ]
    pal_st = [ste_col(r, g, b) for r, g, b in pal_4bit]
    pal_rgb = [(r * 17, g * 17, b * 17) for r, g, b in pal_4bit]

    font5x7 = {
        "A": [0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
        "E": [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F],
        "H": [0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
        "I": [0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E],
        "L": [0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F],
        "N": [0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11],
        "O": [0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E],
        "P": [0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10],
        "R": [0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11],
        "S": [0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E],
        "T": [0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04],
        " ": [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00],
    }

    # Crisp 4x6 pixel font (5px advance) for mission dossier panels & footer
    font4x6 = {
        "A": [0x6, 0x9, 0xF, 0x9, 0x9, 0x0],
        "B": [0xE, 0x9, 0xE, 0x9, 0xE, 0x0],
        "C": [0x7, 0x8, 0x8, 0x8, 0x7, 0x0],
        "D": [0xE, 0x9, 0x9, 0x9, 0xE, 0x0],
        "E": [0xF, 0x8, 0xE, 0x8, 0xF, 0x0],
        "F": [0xF, 0x8, 0xE, 0x8, 0x8, 0x0],
        "G": [0x7, 0x8, 0xB, 0x9, 0x7, 0x0],
        "H": [0x9, 0x9, 0xF, 0x9, 0x9, 0x0],
        "I": [0xE, 0x4, 0x4, 0x4, 0xE, 0x0],
        "J": [0x7, 0x2, 0x2, 0xA, 0x4, 0x0],
        "K": [0x9, 0xA, 0xC, 0xA, 0x9, 0x0],
        "L": [0x8, 0x8, 0x8, 0x8, 0xF, 0x0],
        "M": [0x9, 0xF, 0xF, 0x9, 0x9, 0x0],
        "N": [0x9, 0xD, 0xB, 0x9, 0x9, 0x0],
        "O": [0x6, 0x9, 0x9, 0x9, 0x6, 0x0],
        "P": [0xE, 0x9, 0xE, 0x8, 0x8, 0x0],
        "Q": [0x6, 0x9, 0x9, 0xB, 0x7, 0x0],
        "R": [0xE, 0x9, 0xE, 0xA, 0x9, 0x0],
        "S": [0x7, 0x8, 0x6, 0x1, 0xE, 0x0],
        "T": [0xF, 0x4, 0x4, 0x4, 0x4, 0x0],
        "U": [0x9, 0x9, 0x9, 0x9, 0x6, 0x0],
        "V": [0x9, 0x9, 0x9, 0x6, 0x6, 0x0],
        "W": [0x9, 0x9, 0xF, 0xF, 0x9, 0x0],
        "X": [0x9, 0x9, 0x6, 0x9, 0x9, 0x0],
        "Y": [0x9, 0x9, 0x6, 0x4, 0x4, 0x0],
        "Z": [0xF, 0x2, 0x4, 0x8, 0xF, 0x0],
        "0": [0x6, 0x9, 0x9, 0x9, 0x6, 0x0],
        "1": [0x4, 0xC, 0x4, 0x4, 0xE, 0x0],
        "2": [0xE, 0x1, 0x6, 0x8, 0xF, 0x0],
        "9": [0x6, 0x9, 0x7, 0x1, 0x6, 0x0],
        "-": [0x0, 0x0, 0xE, 0x0, 0x0, 0x0],
        ":": [0x0, 0x4, 0x0, 0x4, 0x0, 0x0],
        "/": [0x1, 0x2, 0x4, 0x8, 0x0, 0x0],
        ".": [0x0, 0x0, 0x0, 0x0, 0x4, 0x0],
        "[": [0xE, 0x8, 0x8, 0x8, 0xE, 0x0],
        "]": [0xE, 0x2, 0x2, 0x2, 0xE, 0x0],
        " ": [0x0, 0x0, 0x0, 0x0, 0x0, 0x0],
        "e": [0x0, 0x6, 0xF, 0x8, 0x7, 0x0],
    }

    pix = bytearray([1] * (320 * 200))

    def put_px(x: int, y: int, c: int) -> None:
        if 0 <= x < 320 and 0 <= y < 200:
            pix[y * 320 + x] = c

    def fill_rect(x0: int, y0: int, x1: int, y1: int, c: int) -> None:
        for yy in range(max(0, y0), min(200, y1 + 1)):
            row = yy * 320
            for xx in range(max(0, x0), min(320, x1 + 1)):
                pix[row + xx] = c

    def draw_rect(x0: int, y0: int, x1: int, y1: int, c: int) -> None:
        for xx in range(x0, x1 + 1):
            put_px(xx, y0, c)
            put_px(xx, y1, c)
        for yy in range(y0, y1 + 1):
            put_px(x0, yy, c)
            put_px(x1, yy, c)

    def draw_str5x7(cx: int, y: int, s: str, c: int, scale: int = 2, shadow: int = 0) -> None:
        w = len(s) * 6 * scale - scale
        x0 = cx - w // 2
        for idx, ch in enumerate(s):
            g = font5x7.get(ch, font5x7[" "])
            gx = x0 + idx * 6 * scale
            for r in range(7):
                bits = g[r]
                for col in range(5):
                    if (bits >> (4 - col)) & 1:
                        px = gx + col * scale
                        py = y + r * scale
                        fill_rect(px + 1, py + 1, px + scale, py + scale, shadow)
                        fill_rect(px, py, px + scale - 1, py + scale - 1, c)

    def draw_str4x6(x: int, y: int, s: str, c: int, shadow: int | None = None, centered: bool = False) -> None:
        w = len(s) * 5 - 1
        x0 = x - w // 2 if centered else x
        for idx, ch in enumerate(s):
            g = font4x6.get(ch, font4x6.get(ch.upper(), font4x6[" "]))
            gx = x0 + idx * 5
            for r in range(6):
                bits = g[r]
                for col in range(4):
                    if (bits >> (3 - col)) & 1:
                        if shadow is not None:
                            put_px(gx + col + 1, y + r + 1, shadow)
                        put_px(gx + col, y + r, c)

    # Quantize & place left-side spy illustrations from work/difficulty-select-idea.webp
    pal_img = Image.new("P", (16, 16))
    flat_pal = []
    for r, g, b in pal_rgb:
        flat_pal.extend([r, g, b])
    flat_pal.extend([0, 0, 0] * (256 - 16))
    pal_img.putpalette(flat_pal)

    ref = Image.open(ROOT / "work/difficulty-select-idea.webp").convert("RGB")
    crops = [
        ((0, 72, 330, 216), 2, 35),   # Top: tropical harbor + John + speedboat
        ((0, 232, 330, 376), 2, 114), # Bottom: night searchlight infiltration
    ]
    for box, dx, dy in crops:
        sub = ref.crop(box).resize((158, 72), Image.Resampling.LANCZOS)
        q = sub.quantize(palette=pal_img, dither=Image.Dither.FLOYDSTEINBERG)
        qpx = q.load()
        for yy in range(72):
            for xx in range(158):
                pix[(dy + yy) * 320 + (dx + xx)] = qpx[xx, yy]

    # Top metallic spy-console header (y=0..31)
    fill_rect(0, 0, 319, 31, 2)
    fill_rect(0, 0, 319, 1, 4)
    fill_rect(0, 30, 319, 31, 0)
    fill_rect(2, 2, 317, 29, 1)
    draw_rect(2, 2, 317, 29, 3)
    # Chamfered center plaque + side vents
    fill_rect(42, 3, 277, 28, 2)
    draw_rect(42, 3, 277, 28, 4)
    for vx in [10, 16, 22, 28, 290, 296, 302, 308]:
        fill_rect(vx, 8, vx + 2, 23, 3)
        fill_rect(vx + 1, 9, vx + 1, 22, 0)
    draw_str5x7(160, 6, "OPERATION STEALTH", 14, scale=2, shadow=0)
    draw_str4x6(160, 22, "ATARI STe ENHANCED - SELECT MODE", 15, shadow=0, centered=True)

    # Outer console frame + horizontal divider (y=108..112)
    draw_rect(0, 33, 319, 187, 3)
    draw_rect(1, 34, 318, 186, 0)
    fill_rect(0, 108, 319, 112, 2)
    fill_rect(0, 108, 319, 108, 4)
    fill_rect(0, 112, 319, 112, 0)
    fill_rect(156, 107, 163, 113, 4)
    fill_rect(158, 109, 161, 111, 14)

    def draw_mission_panel(y0: int, hdr_col: int, title: str, bullets: list[str], prompt: str, key_ch: str) -> None:
        y1 = y0 + 71
        x0, x1 = 162, 317
        fill_rect(x0, y0, x1, y1, 2)
        draw_rect(x0, y0, x1, y1, 4)
        draw_rect(x0 + 1, y0 + 1, x1 - 1, y1 - 1, 1)
        # Chamfered top-right corner accent
        fill_rect(x1 - 5, y0 + 2, x1 - 2, y0 + 5, 3)
        # Header & rule
        draw_str4x6(x0 + 7, y0 + 6, title, hdr_col, shadow=0)
        fill_rect(x0 + 6, y0 + 14, x1 - 6, y0 + 14, hdr_col)
        # Bullets
        by = y0 + 19
        for b in bullets:
            fill_rect(x0 + 7, by + 1, x0 + 9, by + 3, hdr_col)
            draw_str4x6(x0 + 13, by, b, 15, shadow=0)
            by += 10
        # Bottom prompt
        fill_rect(x0 + 6, y1 - 12, x1 - 6, y1 - 4, 1)
        draw_str4x6(x0 + 10, y1 - 10, prompt, 4, shadow=0)
        draw_str4x6(x0 + 83, y1 - 10, f"[{key_ch}]", hdr_col, shadow=0)

    draw_mission_panel(
        35, 14,
        "STORY MODE [1] - RECOMMENDED",
        ["2X UNDERWATER AIR", "GENEROUS TIMERS", "NO MAZE INSTA-DEATH", "RELAXED ADVENTURE"],
        "CLICK OR PRESS", "1",
    )
    draw_mission_panel(
        114, 13,
        "NORMAL MODE [2] - 1990",
        ["ORIGINAL DIFFICULTY", "STANDARD TIMERS", "FULL ARCADE DANGER", "FOR VETERAN AGENTS"],
        "CLICK OR PRESS", "2",
    )

    # Bottom footer bar (y=189..199)
    fill_rect(0, 189, 319, 199, 1)
    fill_rect(0, 189, 319, 189, 3)
    draw_str4x6(160, 192, "CLICK MISSION OR PRESS 1/2 - BOTH BTNS: SWITCH", 6, shadow=0, centered=True)

    # Save preview PNG
    img = Image.new("RGB", (320, 200))
    ipx = img.load()
    for y in range(200):
        for x in range(320):
            ipx[x, y] = pal_rgb[pix[y * 320 + x]]
    build_dir.mkdir(parents=True, exist_ok=True)
    img.save(build_dir / "mode_screen_preview.png")

    # Convert to 4 Atari ST bitplanes (8,000 bytes each) and PackBits-RLE compress
    planes = [bytearray(8000) for _ in range(4)]
    for y in range(200):
        for c16 in range(20):
            w = [0, 0, 0, 0]
            bx = c16 * 16
            row = y * 320 + bx
            for bit in range(16):
                c = pix[row + bit]
                m = 1 << (15 - bit)
                for p in range(4):
                    if (c >> p) & 1:
                        w[p] |= m
            off = y * 40 + c16 * 2
            for p in range(4):
                struct.pack_into(">H", planes[p], off, w[p])

    def packbits(data: bytes) -> bytes:
        out = bytearray()
        i = 0
        n = len(data)
        while i < n:
            run = 1
            while i + run < n and run < 128 and data[i + run] == data[i]:
                run += 1
            if run >= 3:
                out.append((1 - run) & 0xFF)
                out.append(data[i])
                i += run
            else:
                lit_start = i
                i += 1
                while i < n and (i - lit_start) < 128:
                    r2 = 1
                    while i + r2 < n and r2 < 3 and data[i + r2] == data[i]:
                        r2 += 1
                    if r2 >= 3:
                        break
                    i += 1
                lit_len = i - lit_start
                out.append(lit_len - 1)
                out.extend(data[lit_start:i])
        return bytes(out)

    rle_blob = bytearray(struct.pack(">16H", *pal_st))
    for p in range(4):
        rle_blob.extend(packbits(bytes(planes[p])))
    (build_dir / "mode_screen.rle").write_bytes(bytes(rle_blob))
    print(f"Built mode_screen.rle ({len(rle_blob)} bytes) and mode_screen_preview.png")

def main() -> None:
    out_dir = ROOT / "build/hd/OPSTEAL"
    out_dir.mkdir(parents=True, exist_ok=True)
    build_procs0(out_dir)
    build_procs1_and_2(out_dir)
    build_sd01c(out_dir)
    build_sintro2(out_dir)
    build_amiga_audio(out_dir)
    rebuild_vol_cnf(out_dir)
    build_mode_screen(ROOT / "build")
    print("Built all assets and VOL.CNF into", out_dir)


if __name__ == "__main__":
    main()
