#!/usr/bin/env python3
"""Decode and verify Mercenary E3 (Escape From Targ) and S3 (The Second City) world data.

Memory layout (loaded at $58200..$60000, 32,256 bytes):
  $58200..$585ff (E3+$0000): 16x16 sector grid (256 x 4-byte records)
  $58600..$587ff (E3+$0400): 256 x 16-bit structure offsets (relative to $58200)
  $58800..$5c9ff (E3+$0600): Structure definitions (buildings, roads, complexes)
  $5e000..$5efff (E3+$5e00): 64 x 16-bit object offsets (relative to $5e000) + 3D meshes
  $5f000..$5ffff (E3+$6e00): Object placements and world state

Usage:
    python3 games/in_progress/mercenary/tools/dump_world.py
"""
from __future__ import annotations

import struct
from pathlib import Path

EXTRACTED_DIR = Path(__file__).resolve().parent.parent / "work" / "extracted"


def parse_structure(data: bytes, off: int) -> dict:
    """Parse one structure record at E3+off (verified against E1 $44742..$448cc)."""
    n_verts = (data[off] >> 2) + 1
    n_edges = (data[off + 1] >> 2) + 1
    color = data[off + 2]
    n_spec_raw = data[off + 3]
    n_spec = n_spec_raw >> 2

    p = off + 4
    extra = None
    if n_spec_raw != 0:
        extra = data[p : p + 3]
        p += 3

    edges = []
    for _ in range(n_edges):
        edges.append((data[p], data[p + 1]))
        p += 2

    verts = []
    if n_spec > 0:
        n_rot = n_spec + 1
        cx, cz = extra[1], extra[2]
        for _ in range(n_rot):
            x = struct.unpack_from("b", data, p)[0]
            y = data[p + 1]
            z = struct.unpack_from("b", data, p + 2)[0]
            verts.append((cx + x / 4.0, y * 8.0, cz + z / 4.0))
            p += 3
        rem = n_verts - n_rot
        for _ in range(rem):
            x = data[p]
            y = data[p + 1]
            z = data[p + 2]
            verts.append((float(x), float(y), float(z)))
            p += 3
    else:
        for _ in range(n_verts):
            x = data[p]
            y = data[p + 1]
            z = data[p + 2]
            verts.append((float(x), float(y), float(z)))
            p += 3

    return {
        "off": off,
        "end": p,
        "size": p - off,
        "n_verts": n_verts,
        "n_edges": n_edges,
        "color": color,
        "n_spec": n_spec,
        "extra": extra,
        "edges": edges,
        "verts": verts,
    }


def parse_object(data: bytes, obj_base: int, off: int) -> dict:
    """Parse one 3D object mesh at E3+(obj_base+off) (verified against E1 $43dd8..$43f5a)."""
    p = obj_base + off
    n_verts = data[p] + 1
    p += 1
    verts = []
    for _ in range(n_verts):
        x, y, z = struct.unpack_from("3b", data, p)
        verts.append((x, y, z))
        p += 3
    edge_hdr = data[p]
    p += 1
    edges = []
    if edge_hdr & 0x80:
        n_edges = (edge_hdr & 0x7F) + 1
        for _ in range(n_edges):
            edges.append((data[p], data[p + 1]))
            p += 2
    else:
        n_edges = edge_hdr + 1
        for _ in range(n_edges):
            b = data[p]
            edges.append((b >> 4, b & 0xF))
            p += 1
    return {
        "off": off,
        "size": p - (obj_base + off),
        "n_verts": n_verts,
        "n_edges": n_edges,
        "verts": verts,
        "edges": edges,
    }


def analyze_scenario(name: str, path: Path) -> None:
    data = path.read_bytes()
    assert len(data) == 32256, f"Unexpected size {len(data)}"

    print(f"================ {name} ({path.name}) ================")

    # 1. Sector grid ($58200..$585ff)
    nonzero_sectors = 0
    struct_refs = set()
    for i in range(256):
        rec = data[i * 4 : i * 4 + 4]
        if any(rec):
            nonzero_sectors += 1
            for b in rec:
                if b:
                    struct_refs.add(b)
    print(f"Sector grid ($58200..$585ff): {nonzero_sectors}/256 non-empty cells, {len(struct_refs)} referenced structure IDs")

    # 2. Structure table ($58600..$587ff)
    offs = [struct.unpack_from(">H", data, 0x400 + i * 2)[0] for i in range(256)]
    uniq_offs = sorted(set(o for o in offs if o != 0))
    structs = [parse_structure(data, o) for o in uniq_offs]
    total_edges = sum(s["n_edges"] for s in structs)
    total_verts = sum(s["n_verts"] for s in structs)
    colors = {}
    for s in structs:
        colors[s["color"]] = colors.get(s["color"], 0) + 1
    spec_count = sum(1 for s in structs if s["n_spec"] > 0)
    print(f"Structures ($58600/$58800): {len(structs)} unique, {total_verts} total verts, {total_edges} total edges, {spec_count} with n_spec>0")
    print(f"  Color/type histogram: {dict(sorted(colors.items()))}")

    # 3. 3D Object table ($5e000..$5efff)
    obj_base = 0x5E00
    obj_offs = [struct.unpack_from(">H", data, obj_base + i * 2)[0] for i in range(64)]
    uniq_obj_offs = sorted(set(obj_offs))
    objs = [parse_object(data, obj_base, o) for o in uniq_obj_offs]
    # Verify contiguous packing where adjacent
    gaps = []
    for a, b in zip(objs, objs[1:]):
        delta = b["off"] - a["off"]
        if delta != a["size"]:
            gaps.append((a["off"], a["size"], delta))
    print(f"3D Objects ($5e000..$5efff): 64 slots -> {len(objs)} unique meshes, max verts={max(o['n_verts'] for o in objs)}, max edges={max(o['n_edges'] for o in objs)}")
    print(f"  Packing check: {len(gaps)} non-contiguous jumps (expected 0 or padding): {gaps[:5]}")


def main() -> None:
    for label, fn in [("Escape From Targ", "E3"), ("The Second City", "S3")]:
        analyze_scenario(label, EXTRACTED_DIR / fn)


if __name__ == "__main__":
    main()
