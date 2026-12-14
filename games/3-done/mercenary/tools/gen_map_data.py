#!/usr/bin/env python3
"""Generate surface metadata, landmark names, underground complex layouts, and 5x7 font (map_data.inc)."""
from __future__ import annotations

import struct
import sys
from collections import deque
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
EXTRACTED_DIR = GAME_DIR / "work" / "extracted"
PATCHES_DIR = GAME_DIR / "patches"

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gen_polys  # noqa: E402

# Compact 5x7 font for ASCII $20 (' ') .. $5A ('Z'), bits 7..3 = 5 pixels
FONT_5X7: dict[str, list[int]] = {
    " ": [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00],
    "!": [0x20, 0x20, 0x20, 0x20, 0x20, 0x00, 0x20],
    "'": [0x20, 0x20, 0x40, 0x00, 0x00, 0x00, 0x00],
    ",": [0x00, 0x00, 0x00, 0x00, 0x20, 0x20, 0x40],
    "-": [0x00, 0x00, 0x00, 0xF8, 0x00, 0x00, 0x00],
    ".": [0x00, 0x00, 0x00, 0x00, 0x00, 0x60, 0x60],
    "/": [0x08, 0x10, 0x10, 0x20, 0x40, 0x40, 0x80],
    "0": [0x70, 0x88, 0x98, 0xA8, 0xC8, 0x88, 0x70],
    "1": [0x20, 0x60, 0x20, 0x20, 0x20, 0x20, 0x70],
    "2": [0x70, 0x88, 0x08, 0x10, 0x20, 0x40, 0xF8],
    "3": [0xF8, 0x10, 0x20, 0x10, 0x08, 0x88, 0x70],
    "4": [0x10, 0x30, 0x50, 0x90, 0xF8, 0x10, 0x10],
    "5": [0xF8, 0x80, 0xF0, 0x08, 0x08, 0x88, 0x70],
    "6": [0x30, 0x40, 0x80, 0xF0, 0x88, 0x88, 0x70],
    "7": [0xF8, 0x08, 0x10, 0x20, 0x40, 0x40, 0x40],
    "8": [0x70, 0x88, 0x88, 0x70, 0x88, 0x88, 0x70],
    "9": [0x70, 0x88, 0x88, 0x78, 0x08, 0x10, 0x60],
    ":": [0x00, 0x60, 0x60, 0x00, 0x60, 0x60, 0x00],
    ">": [0x80, 0x40, 0x20, 0x10, 0x20, 0x40, 0x80],
    "?": [0x70, 0x88, 0x08, 0x10, 0x20, 0x00, 0x20],
    "A": [0x20, 0x50, 0x88, 0x88, 0xF8, 0x88, 0x88],
    "B": [0xF0, 0x88, 0x88, 0xF0, 0x88, 0x88, 0xF0],
    "C": [0x70, 0x88, 0x80, 0x80, 0x80, 0x88, 0x70],
    "D": [0xE0, 0x90, 0x88, 0x88, 0x88, 0x90, 0xE0],
    "E": [0xF8, 0x80, 0x80, 0xF0, 0x80, 0x80, 0xF8],
    "F": [0xF8, 0x80, 0x80, 0xF0, 0x80, 0x80, 0x80],
    "G": [0x70, 0x88, 0x80, 0xB8, 0x88, 0x88, 0x78],
    "H": [0x88, 0x88, 0x88, 0xF8, 0x88, 0x88, 0x88],
    "I": [0x70, 0x20, 0x20, 0x20, 0x20, 0x20, 0x70],
    "J": [0x38, 0x10, 0x10, 0x10, 0x10, 0x90, 0x60],
    "K": [0x88, 0x90, 0xA0, 0xC0, 0xA0, 0x90, 0x88],
    "L": [0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0xF8],
    "M": [0x88, 0xD8, 0xA8, 0xA8, 0x88, 0x88, 0x88],
    "N": [0x88, 0xC8, 0xA8, 0x98, 0x88, 0x88, 0x88],
    "O": [0x70, 0x88, 0x88, 0x88, 0x88, 0x88, 0x70],
    "P": [0xF0, 0x88, 0x88, 0xF0, 0x80, 0x80, 0x80],
    "Q": [0x70, 0x88, 0x88, 0x88, 0xA8, 0x90, 0x68],
    "R": [0xF0, 0x88, 0x88, 0xF0, 0xA0, 0x90, 0x88],
    "S": [0x70, 0x88, 0x80, 0x70, 0x08, 0x88, 0x70],
    "T": [0xF8, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20],
    "U": [0x88, 0x88, 0x88, 0x88, 0x88, 0x88, 0x70],
    "V": [0x88, 0x88, 0x88, 0x88, 0x50, 0x50, 0x20],
    "W": [0x88, 0x88, 0x88, 0xA8, 0xA8, 0xD8, 0x88],
    "X": [0x88, 0x88, 0x50, 0x20, 0x50, 0x88, 0x88],
    "Y": [0x88, 0x88, 0x50, 0x20, 0x20, 0x20, 0x20],
    "Z": [0xF8, 0x08, 0x10, 0x20, 0x40, 0x80, 0xF8],
    "[": [0x70, 0x40, 0x40, 0x40, 0x40, 0x40, 0x70],
    "]": [0x70, 0x10, 0x10, 0x10, 0x10, 0x10, 0x70],
}

SURF_NAMES: dict[str, dict[int, str]] = {
    "e3": {
        (8 << 4) | 8: "AIRBASE / CRASH SITE",
        (7 << 4) | 8: "PYRAMID",
        (6 << 4) | 9: "PALYAR COMPLEX",
        (7 << 4) | 9: "PALYAR COMPLEX",
    },
    "s3": {
        (8 << 4) | 8: "CRASH SITE",
        (1 << 4) | 8: "COMPLEX",
    },
}

UG_ROOM_MSGS: dict[int, str] = {
    8: "COMMUNICATION ROOM",
    9: "HANGAR",
    10: "KITCHEN",
    11: "ENGINE ROOM",
    12: "MECHANOID ROOM",
    13: "PALYAR BRIEFING",
    14: "CONFERENCE ROOM",
    15: "COMMANDERS ROOM",
    16: "PHOTON EMITTER",
    17: "COMMANDERS ROOM",
    22: "EXCHEQUER",
}

WALL_DELTA = {"N": (0, -1, 1), "E": (1, 0, 2), "S": (0, 1, 4), "W": (-1, 0, 8)}


def build_surface_meta(data: bytes, tag: str) -> list[int]:
    """Build 256-byte surface sector flags: bit0=EW road, bit1=NS road, bit2=building, bit3=landmark."""
    meta = [0] * 256
    # 1. Macro-road segments at offset 0..$3ff
    for sid in range(256):
        w0, w1 = struct.unpack_from(">HH", data, sid * 4)
        for w in (w0, w1):
            if not w:
                continue
            b0, b1 = w >> 8, w & 0xFF
            x0, y0 = b0 & 0xF, b0 >> 4
            x1, y1 = b1 & 0xF, b1 >> 4
            if y0 == y1:
                for x in range(min(x0, x1), max(x0, x1) + 1):
                    meta[(y0 << 4) | x] |= 0x01
            elif x0 == x1:
                for y in range(min(y0, y1), max(y0, y1) + 1):
                    meta[(y << 4) | x0] |= 0x02

    # 2. Detailed structures (roads + buildings)
    for sid in range(256):
        off = struct.unpack_from(">H", data, 0x400 + sid * 2)[0]
        if not off:
            continue
        st = gen_polys.parse_structure(data, off)
        if st["color"] == 255:
            continue
        faces = gen_polys.polygonize_structure(st, sid)
        for _, col in faces:
            if (col & 0x3F) == 1:
                meta[sid] |= 0x01
            else:
                meta[sid] |= 0x04
        if st["n_edges"] > 0 and not faces:
            meta[sid] |= 0x04

    for sid in SURF_NAMES[tag]:
        meta[sid] |= 0x08
    return meta


def build_underground_layouts(data: bytes) -> tuple[list[int], list[int], list[list[tuple[int, int, int, int]]]]:
    """Parse 191 underground rooms and lay out connected complexes onto integer grids."""
    base = 0x6E00
    n_rooms = struct.unpack_from(">H", data, base + 2)[0] // 2
    adj: dict[int, list[tuple[str, int, int]]] = {}
    room_msg = [0] * 256
    special_flags: dict[int, int] = {}

    for rid in range(1, n_rooms):
        off = struct.unpack_from(">H", data, base + rid * 2)[0]
        if off == 0 or base + off + 8 >= len(data):
            continue
        p = base + off
        w = data[p] & 0x7F
        room_msg[rid] = data[p + 1] >> 3
        d = data[p + 2] & 0x7F
        q = p + 7
        doors: list[tuple[str, int, int]] = []
        sflag = 0
        while q + 3 < len(data):
            b0 = data[q]
            if b0 == 0 or b0 == 0x80:
                break
            dest, dx, dz = data[q + 1], data[q + 2], data[q + 3]
            shape = b0 & 0x0F
            wall = (
                "W"
                if (b0 & 0x80 and dx == 0)
                else ("E" if (b0 & 0x80 and dx >= w) else ("N" if dz == 0 else ("S" if dz >= d else "?")))
            )
            if shape in (6, 7) or dest == 0:
                sflag |= 0x10  # lift / surface exit
            if shape == 9:
                sflag |= 0x20  # transporter
            if shape in (2, 3, 4, 5, 10) and wall in WALL_DELTA and 1 <= dest < n_rooms:
                doors.append((wall, shape, dest))
            q += 4
        adj[rid] = doors
        special_flags[rid] = sflag

    room_to_comp = [0xFF] * 256
    complexes: list[list[tuple[int, int, int, int]]] = []
    seen: set[int] = set()

    for start_rid in sorted(adj):
        if start_rid in seen:
            continue
        comp_id = len(complexes)
        pos: dict[int, tuple[int, int]] = {start_rid: (0, 0)}
        used_cells: set[tuple[int, int]] = {(0, 0)}
        dq = deque([start_rid])
        seen.add(start_rid)
        comp_rids: list[int] = []

        while dq:
            u = dq.popleft()
            comp_rids.append(u)
            ux, uy = pos[u]
            for wall, _, dest in adj.get(u, []):
                if dest not in adj or dest in seen:
                    continue
                seen.add(dest)
                dx, dy, _ = WALL_DELTA[wall]
                nx, ny = ux + dx, uy + dy
                if (nx, ny) in used_cells:
                    # Nudge to nearest free cell
                    found = None
                    for rad in range(1, 10):
                        for ox in range(-rad, rad + 1):
                            for oy in range(-rad, rad + 1):
                                if (nx + ox, ny + oy) not in used_cells:
                                    found = (nx + ox, ny + oy)
                                    break
                            if found:
                                break
                        if found:
                            break
                    nx, ny = found or (nx + 1, ny + 1)
                pos[dest] = (nx, ny)
                used_cells.add((nx, ny))
                dq.append(dest)

        min_x = min(x for x, _ in pos.values())
        min_y = min(y for _, y in pos.values())
        entries: list[tuple[int, int, int, int]] = []
        for rid in comp_rids:
            gx = pos[rid][0] - min_x
            gy = pos[rid][1] - min_y
            flags = special_flags.get(rid, 0)
            for wall, _, _ in adj.get(rid, []):
                flags |= WALL_DELTA[wall][2]
            room_to_comp[rid] = comp_id
            entries.append((gx, gy, flags, rid))
        complexes.append(entries)

    return room_to_comp, room_msg, complexes


def emit_byte_table(lines: list[str], label: str, vals: list[int]) -> None:
    lines.append(f"{label}:")
    for i in range(0, len(vals), 16):
        lines.append("    dc.b    " + ",".join(f"${v:02x}" for v in vals[i : i + 16]))


def generate_all(extracted_dir: Path = EXTRACTED_DIR, patches_dir: Path = PATCHES_DIR) -> None:
    e3 = (extracted_dir / "E3").read_bytes()
    s3 = (extracted_dir / "S3").read_bytes()

    lines: list[str] = [
        "; Auto-generated by tools/gen_map_data.py — do not edit by hand",
        "",
        "map_font:",
    ]
    for code in range(0x20, 0x5E):
        rows = FONT_5X7.get(chr(code), FONT_5X7[" "])
        lines.append("    dc.b    " + ",".join(f"${b:02x}" for b in rows))
    lines.append("    even")

    for tag, data in (("e3", e3), ("s3", s3)):
        meta = build_surface_meta(data, tag)
        emit_byte_table(lines, f"surf_meta_{tag}", meta)
        lines.append(f"surf_names_{tag}:")
        for sid, name in sorted(SURF_NAMES[tag].items()):
            bstr = ",".join(str(ord(c)) for c in name[:20])
            lines.append(f"    dc.b    ${sid:02x},{bstr},0")
        lines.append("    dc.b    $ff")
        lines.append("    even")

    for tag, data in (("e3", e3), ("s3", s3)):
        r2c, rmsg, comps = build_underground_layouts(data)
        emit_byte_table(lines, f"ug_room_to_comp_{tag}", r2c)
        emit_byte_table(lines, f"ug_room_msg_{tag}", rmsg)
        lines.append(f"ug_comp_ptrs_{tag}:")
        for i in range(len(comps)):
            lines.append(f"    dc.l    ug_comp_{tag}_{i:03d}")
        for i, entries in enumerate(comps):
            gw = max(e[0] for e in entries) + 1
            gh = max(e[1] for e in entries) + 1
            lines.append(f"ug_comp_{tag}_{i:03d}:")
            lines.append(f"    dc.b    {len(entries)},{gw},{gh},0")
            for gx, gy, flags, rid in entries:
                lines.append(f"    dc.b    {gx},{gy},${flags:02x},${rid:02x}")
        lines.append("    even")

    lines.append("ug_msg_ptrs:")
    for i in range(32):
        if i in UG_ROOM_MSGS:
            lines.append(f"    dc.l    ug_mstr_{i:02d}")
        else:
            lines.append("    dc.l    ug_mstr_empty")
    lines.append('ug_mstr_empty: dc.b 0')
    for i, text in sorted(UG_ROOM_MSGS.items()):
        lines.append(f'ug_mstr_{i:02d}: dc.b "{text}",0')
    lines.append("    even")

    out = patches_dir / "map_data.inc"
    out.write_text("\n".join(lines) + "\n")
    print(f"Generated {out} ({len(lines)} lines)")


if __name__ == "__main__":
    generate_all()
