#!/usr/bin/env python3
"""Read-only prototype Dungeon Master RAM map & Hall of Champions text decoder.

Reads work/dumps/hoc_ste_1mb.bin strictly via DM's A4-relative global pointers
($0326AA on v1.2 DMHAGA), decodes all 14 levels + DB0/DB1/DB2/DB3 records +
5-bit packed DB2 text (including Hall of Champions champion mirrors!), and
renders preview PNGs for visual verification.
"""
from __future__ import annotations

import struct
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

GAME_DIR = Path(__file__).resolve().parent.parent
DUMP_PATH = GAME_DIR / "work" / "dumps" / "hoc_ste_1mb.bin"
OUT_L0 = GAME_DIR / "work" / "dumps" / "hoc_level0_preview.png"
OUT_L1 = GAME_DIR / "work" / "dumps" / "level1_preview.png"

A4 = 0x0326AA

# Exact A4-relative globals verified against hoc_ste_1mb.bin disassembly
OFF_DUNGEON_HDR = -0x28CA
OFF_LEVEL_DESCS = -0x28C6
OFF_COL_OBJ_IDX = -0x28D2
OFF_OBJ_LIST = -0x28DC
OFF_TEXT_DATA = -0x2866
OFF_MAP_DATA = -0x28C2
OFF_COL_PTRS = -0x28B4
OFF_DB_BASE = -0x291C  # 16 longword pointers DB0..DB15
OFF_PARTY_LVL = -0x3152  # verify exact order below!
OFF_PARTY_Y = -0x314C
OFF_PARTY_X = -0x314A

DB_REC_SIZE = [4, 6, 4, 8, 16, 4, 4, 4, 4, 8, 4, 0, 0, 0, 16, 0]

# Standard DM 5-bit alphabet (0..25='A'..'Z', 26=' ', 27='.', 28=newline, 29=escape1, 30=escape2, 31=end)
ALPHA = "ABCDEFGHIJKLMNOPQRSTUVWXYZ ."


def u16(ram: bytes, addr: int) -> int:
    return struct.unpack(">H", ram[addr : addr + 2])[0]


def u32(ram: bytes, addr: int) -> int:
    return struct.unpack(">I", ram[addr : addr + 4])[0]


def decode_dm_text(ram: bytes, text_base: int, esc_table_base: int, word_offset: int) -> str:
    """Decode DM's 3x5-bit-per-word packed text at text_base + word_offset * 2."""
    out: list[str] = []
    addr = text_base + word_offset * 2
    escape = 0
    for _ in range(256):
        if addr + 2 > len(ram):
            break
        w = u16(ram, addr)
        addr += 2
        codes = ((w >> 10) & 0x1F, (w >> 5) & 0x1F, w & 0x1F)
        for c in codes:
            if escape == 30:
                # Extended escape table at -0x271c(a4), 8 bytes per entry, NUL-terminated string
                s_addr = esc_table_base + c * 8
                s = ram[s_addr : s_addr + 8].split(b"\x00", 1)[0].decode("ascii", "replace")
                out.append(s)
                escape = 0
                continue
            elif escape == 29:
                # Table 1 escape (prefixes/words: " THE ", etc.) - fallback marker
                out.append(f"<{c}>")
                escape = 0
                continue
            if c == 31:
                return "".join(out)
            elif c == 28:
                out.append(" / ")
            elif c in (29, 30):
                escape = c
            elif 0 <= c < len(ALPHA):
                out.append(ALPHA[c])
            else:
                out.append("?")
    return "".join(out)


def parse_dungeon(ram: bytes) -> dict:
    hdr_ptr = u32(ram, A4 + OFF_DUNGEON_HDR)
    lvl_ptr = u32(ram, A4 + OFF_LEVEL_DESCS)
    col_idx_ptr = u32(ram, A4 + OFF_COL_OBJ_IDX)
    obj_list_ptr = u32(ram, A4 + OFF_OBJ_LIST)
    text_ptr = u32(ram, A4 + OFF_TEXT_DATA)
    map_ptr = u32(ram, A4 + OFF_MAP_DATA)
    col_ptrs_ptr = u32(ram, A4 + OFF_COL_PTRS)
    db_ptrs = [u32(ram, A4 + OFF_DB_BASE + i * 4) for i in range(16)]
    esc_table_base = A4 - 0x271C

    seed, map_sz, n_lvl, _res, txt_wc, start_pos, obj_sz = struct.unpack(
        ">HHBBHHH", ram[hdr_ptr : hdr_ptr + 12]
    )
    db_counts = struct.unpack(">16H", ram[hdr_ptr + 12 : hdr_ptr + 44])

    levels = []
    col_cursor = 0
    for i in range(n_lvl):
        raw = ram[lvl_ptr + i * 16 : lvl_ptr + (i + 1) * 16]
        map_off, _r2, xoff, yoff, w8, _w10, _w12, _w14 = struct.unpack(">HLBBHHHH", raw)
        w = ((w8 >> 6) & 0x1F) + 1
        h = ((w8 >> 11) & 0x1F) + 1
        lvl_num = w8 & 0x3F
        # Extract tiles directly via col_ptrs[col_cursor + x]
        grid = []
        obj_map: dict[tuple[int, int], list[int]] = {}
        # Column object-index runs across columns; count tiles with bit 0x10 set per column
        for x in range(w):
            cp = u32(ram, col_ptrs_ptr + (col_cursor + x) * 4)
            col_bytes = ram[cp : cp + h]
            grid.append(list(col_bytes))
            oi = u16(ram, col_idx_ptr + (col_cursor + x) * 2)
            for y in range(h):
                if col_bytes[y] & 0x10:
                    # Walk linked object list starting at obj_list[oi]
                    chain = []
                    cur = u16(ram, obj_list_ptr + oi * 2)
                    oi += 1
                    seen = set()
                    while cur != 0xFFFE and cur not in seen and len(chain) < 64:
                        seen.add(cur)
                        chain.append(cur)
                        db = (cur >> 10) & 0x0F
                        rec_idx = cur & 0x03FF
                        rec_sz = DB_REC_SIZE[db]
                        if rec_sz == 0 or rec_idx >= db_counts[db]:
                            break
                        rec_addr = db_ptrs[db] + rec_idx * rec_sz
                        cur = u16(ram, rec_addr)
                    obj_map[(x, y)] = chain
        col_cursor += w
        levels.append({
            "num": lvl_num, "w": w, "h": h, "xoff": xoff, "yoff": yoff,
            "map_off": map_off, "grid": grid, "objs": obj_map,
        })

    return {
        "hdr_ptr": hdr_ptr, "lvl_ptr": lvl_ptr, "col_idx_ptr": col_idx_ptr,
        "obj_list_ptr": obj_list_ptr, "text_ptr": text_ptr, "map_ptr": map_ptr,
        "col_ptrs_ptr": col_ptrs_ptr, "db_ptrs": db_ptrs, "db_counts": db_counts,
        "esc_table_base": esc_table_base, "start_pos": start_pos, "levels": levels,
    }


def render_level_png(ram: bytes, dun: dict, lvl_idx: int, out_path: Path, scale: int = 24) -> None:
    lvl = dun["levels"][lvl_idx]
    w, h = lvl["w"], lvl["h"]
    pad = 40
    im = Image.new("RGB", (w * scale + pad * 2, h * scale + pad * 2 + 28), (34, 28, 22))
    d = ImageDraw.Draw(im)

    db_ptrs = dun["db_ptrs"]
    db_counts = dun["db_counts"]

    for x in range(w):
        for y in range(h):
            t = lvl["grid"][x][y]
            ttype = t >> 5
            x0, y0 = pad + x * scale, pad + y * scale
            x1, y1 = x0 + scale - 1, y0 + scale - 1

            # Parchment-style color legend
            if ttype == 0:      # Wall
                col = (72, 58, 44)
            elif ttype == 1:    # Floor
                col = (214, 194, 156)
            elif ttype == 2:    # Pit
                col = (196, 174, 134) if (t & 0x08) == 0 else (40, 28, 24)
            elif ttype == 3:    # Stairs
                col = (182, 160, 118)
            elif ttype == 4:    # Door
                col = (162, 146, 118)
            elif ttype == 5:    # Teleporter
                col = (94, 156, 206) if (t & 0x04) else (200, 182, 146)
            elif ttype == 6:    # False wall (spoiler check: mark purple in RE preview!)
                col = (158, 92, 156)
            else:
                col = (255, 0, 255)
            d.rectangle([x0, y0, x1, y1], fill=col, outline=(120, 102, 78) if ttype != 0 else (56, 44, 34))

            # Draw stairs glyph
            if ttype == 3:
                up = bool(t & 0x04)
                for s in range(3):
                    sy = y0 + 5 + s * 6
                    d.line([x0 + 4, sy, x1 - 4, sy], fill=(42, 34, 24) if up else (112, 46, 28), width=2)
                d.text((x0 + 3, y0 + 1), "U" if up else "D", fill=(20, 16, 12))

            # Draw door bar
            if ttype == 4:
                orient_ew = bool(t & 0x08)
                dcol = (92, 56, 28) if (t & 0x07) == 0 else (66, 66, 76)
                if orient_ew:
                    d.rectangle([x0 + 2, y0 + scale // 2 - 3, x1 - 2, y0 + scale // 2 + 3], fill=dcol)
                else:
                    d.rectangle([x0 + scale // 2 - 3, y0 + 2, x0 + scale // 2 + 3, y1 - 2], fill=dcol)

            # Annotate visible objects on this tile (DB2 text/mirrors, DB3 actuators)
            for oid in lvl["objs"].get((x, y), []):
                db = (oid >> 10) & 0x0F
                ridx = oid & 0x03FF
                side = (oid >> 14) & 0x03
                if ridx >= db_counts[db]:
                    continue
                ra = db_ptrs[db] + ridx * DB_REC_SIZE[db]
                if db == 2:
                    # Wall text / champion mirror text (offset 0x02)
                    ex, ey = x0 + scale // 2, y0 + scale // 2
                    if side == 0: ey = y0 + 3
                    elif side == 1: ex = x1 - 3
                    elif side == 2: ey = y1 - 3
                    else: ex = x0 + 3
                    d.ellipse([ex - 3, ey - 3, ex + 3, ey + 3], fill=(240, 212, 72))
                elif db == 3:
                    w2 = u16(ram, ra + 2)
                    atype = w2 & 0x7F
                    gfx = (u16(ram, ra + 4) >> 12) & 0x0F
                    if atype == 0:
                        continue
                    if ttype == 0:
                        # Wall actuator (champion mirror = type 127!)
                        ex, ey = x0 + scale // 2, y0 + scale // 2
                        if side == 0: ey = y0 + 4
                        elif side == 1: ex = x1 - 4
                        elif side == 2: ey = y1 - 4
                        else: ex = x0 + 4
                        acol = (80, 224, 240) if atype == 127 else ((220, 74, 52) if gfx > 0 else (140, 140, 140))
                        d.rectangle([ex - 3, ey - 3, ex + 3, ey + 3], fill=acol)
                    else:
                        # Floor pressure pad: only bright green if graphic > 0!
                        if gfx > 0:
                            d.rectangle([x0 + 6, y0 + 6, x1 - 6, y1 - 6], outline=(38, 128, 48), width=2)

    # Mark Level 0 entrance (x=1, y=3) in bright red
    if lvl_idx == 0:
        sx = dun["start_pos"] & 0x1F
        sy = (dun["start_pos"] >> 5) & 0x1F
        cx, cy = pad + sx * scale + scale // 2, pad + sy * scale + scale // 2
        d.ellipse([cx - 6, cy - 6, cx + 6, cy + 6], fill=(216, 40, 40), outline=(255, 255, 255))

    title = (f"DM Level {lvl_idx} ({w}x{h})  |  Wall=#  Floor=Tan  Stairs=U/D  Door=Bar  "
             f"Blue=VisTele  Purple=FalseWall  Cyan=Mirror/Act127  Red=WallSw  Gold=Text  Green=VisPad")
    d.text((pad, 14), title, fill=(240, 228, 200))
    im.save(out_path)


def main() -> None:
    ram = DUMP_PATH.read_bytes()
    dun = parse_dungeon(ram)
    print(f"DUNGEON_HDR=${dun['hdr_ptr']:06x} LEVEL_DESCS=${dun['lvl_ptr']:06x} "
          f"COL_OBJ_IDX=${dun['col_idx_ptr']:06x} OBJ_LIST=${dun['obj_list_ptr']:06x} "
          f"TEXT_DATA=${dun['text_ptr']:06x} MAP_DATA=${dun['map_ptr']:06x} "
          f"COL_PTRS=${dun['col_ptrs_ptr']:06x}")
    print(f"Runtime DB counts: {list(enumerate(dun['db_counts']))}")
    print("\n=== ALL 14 LEVELS ===")
    for i, lvl in enumerate(dun["levels"]):
        counts = [0] * 8
        for x in range(lvl["w"]):
            for y in range(lvl["h"]):
                counts[lvl["grid"][x][y] >> 5] += 1
        n_txt = sum(1 for ch in lvl["objs"].values() for o in ch if ((o >> 10) & 0xF) == 2)
        n_act = sum(1 for ch in lvl["objs"].values() for o in ch if ((o >> 10) & 0xF) == 3)
        n_vis_act = 0
        for ch in lvl["objs"].values():
            for o in ch:
                if ((o >> 10) & 0xF) == 3:
                    ri = o & 0x3FF
                    if ri < dun["db_counts"][3]:
                        ra = dun["db_ptrs"][3] + ri * 8
                        gfx = (u16(ram, ra + 4) >> 12) & 0xF
                        if gfx > 0:
                            n_vis_act += 1
        print(f"  L{i:2d}: {lvl['w']:2d}x{lvl['h']:2d}  W={counts[0]:3d} F={counts[1]:3d} "
              f"Pit={counts[2]:2d} St={counts[3]:2d} D={counts[4]:2d} T={counts[5]:2d} FW={counts[6]:2d} | "
              f"DB2_txt={n_txt:2d} DB3_act={n_act:3d} (vis_gfx={n_vis_act:2d})")

    print("\n=== LEVEL 0 (HALL OF CHAMPIONS) DECODED DB2 TEXT / MIRRORS ===")
    lvl0 = dun["levels"][0]
    for (x, y), chain in sorted(lvl0["objs"].items()):
        for oid in chain:
            db = (oid >> 10) & 0x0F
            ri = oid & 0x03FF
            side = (oid >> 14) & 0x03
            if db == 2 and ri < dun["db_counts"][2]:
                ra = dun["db_ptrs"][2] + ri * 4
                w2 = u16(ram, ra + 2)
                vis = w2 & 1
                toff = (w2 >> 3) & 0x1FFF
                txt = decode_dm_text(ram, dun["text_ptr"], dun["esc_table_base"], toff)
                dir_s = "NESW"[side]
                print(f"  ({x:2d},{y:2d}) {dir_s} vis={vis} off={toff:4d}: {txt}")

    render_level_png(ram, dun, 0, OUT_L0, scale=28)
    render_level_png(ram, dun, 1, OUT_L1, scale=20)
    print(f"\n[OK] Wrote {OUT_L0} and {OUT_L1}")


if __name__ == "__main__":
    main()
