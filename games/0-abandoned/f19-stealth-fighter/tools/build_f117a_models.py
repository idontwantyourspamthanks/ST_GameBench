#!/usr/bin/env python3
"""Amiga F-117A Nighthawk (.SBN) -> Atari ST F-19 Symmetric Model Compiler.

Reads read-only alt/f117a/F117ANightHawk/data/flight.cat and converts:
  - ex1.sbn (main airframe @ +0x0a6, 49 verts / 58 closed facets) -> F-19 model $6c (clean)
  - ex1.sbn + 3x sub_a4c (@ +0xa4c, landing gear sub-object)      -> F-19 model $6d (gear down)
  - f17shado.sbn (8 verts / 3 polys)                              -> F-19 model $7b (shadow)

Packs all six models into FILES/F19MOD ('F19G') targeting $0e4000..$0e7fff (16,384 B max):
  - $6c clean F-117A, $6d gear-down F-117A, $7b shadow
  - $7a MiG-29 Fulcrum (MIG29.SBN), $7c Su-27 Flanker (SU27.SBN), $70 MiG-23 Flogger (MIG23.SBN)
Never modifies originals/ or alt/.

Usage:
    python3 tools/build_f117a_models.py [--verify] [--preview] [--out work/models/F19MOD]
"""
from __future__ import annotations

import argparse
import math
import struct
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
FLIGHT_CAT = GAME_DIR / "alt" / "f117a" / "F117ANightHawk" / "data" / "flight.cat"
DEFAULT_OUT = GAME_DIR / "work" / "models" / "F19MOD"
PREVIEW_PNG = GAME_DIR / "work" / "dumps" / "f117a_model_preview.png"
ENEMIES_PREVIEW_PNG = GAME_DIR / "work" / "dumps" / "f117a_enemies_preview.png"

F19MOD_BASE = 0x0D5000
F19MOD_MAX = 0x4000  # 16,384 B ($0e4000..$0e7fff)


def read_flight_cat_entries(cat: bytes) -> dict[str, bytes]:
    """Parse Amiga F-117A flight.cat archive (entry 0 @ byte 1 stride 25, rest @ 26 stride 24)."""
    entries: dict[str, bytes] = {}
    first_off = struct.unpack_from(">I", cat, 1 + 25 - 4)[0]
    p = 1
    idx = 0
    while p < first_off:
        stride = 25 if idx == 0 else 24
        chunk = cat[p : p + stride]
        name = chunk[:16].split(b"\x00")[0].decode("ascii", "replace")
        sz, off = struct.unpack_from(">II", chunk, stride - 8)
        if name:
            entries[name] = cat[off : off + sz]
        p += stride
        idx += 1
    return entries


def decode_sbn_object(buf: bytes, base: int) -> dict:
    """Decode one SBN 3D object per f117f +0x8b60..+0x9100."""
    n_planes = struct.unpack_from(">h", buf, base + 0x16)[0] + 1
    p = base + 0x18
    # Plane record: (p0=X, p1=Z_nose, p2=Y_up, dist.l) where dot = x*p0 + z*p1 + y*p2
    planes = [struct.unpack_from(">hhhi", buf, p + i * 10) for i in range(n_planes)]
    ef8 = p + n_planes * 10
    off_v, off_e, off_b = struct.unpack_from(">HHH", buf, ef8)

    vp = ef8 + off_v

    def read_pool(first_axis: bool) -> list[int]:
        nonlocal vp
        pool = [0]
        nsym = struct.unpack_from(">h", buf, vp)[0]
        vp += 2
        cnt = nsym if first_axis else (nsym + 1 if nsym >= 0 else 0)
        for _ in range(cnt):
            v = struct.unpack_from(">h", buf, vp)[0]
            vp += 2
            pool.append(v)
            pool.append(-v)
        nsng = struct.unpack_from(">h", buf, vp)[0]
        vp += 2
        if nsng >= 0:
            for _ in range(nsng + 1):
                v = struct.unpack_from(">h", buf, vp)[0]
                vp += 2
                pool.append(v)
        return pool

    px = read_pool(first_axis=True)
    py = read_pool(first_axis=False)
    pz = read_pool(first_axis=False)
    nv = struct.unpack_from(">h", buf, vp)[0] + 1
    vp += 2
    verts = [(px[buf[vp + i * 3]], py[buf[vp + i * 3 + 1]], pz[buf[vp + i * 3 + 2]]) for i in range(nv)]

    ep = ef8 + off_e
    ne = struct.unpack_from(">h", buf, ep)[0] + 1
    ep += 2
    edges = [(buf[ep + i * 2], buf[ep + i * 2 + 1]) for i in range(ne)]

    def walk_edges(eos: list[int]) -> list[int]:
        es = [edges[e] for e in eos]
        if len(es) < 3:
            return [es[0][0], es[0][1]]
        a0, b0 = es[0]
        a1, b1 = es[1]
        loop = [a0, b0] if b0 in (a1, b1) else [b0, a0]
        for u, v in es[1:]:
            cur = loop[-1]
            if u == cur:
                loop.append(v)
            elif v == cur:
                loop.append(u)
            else:
                raise ValueError(f"Broken edge loop in SBN object @{base:#x}: {es}")
        if loop[0] != loop[-1]:
            raise ValueError(f"Unclosed edge loop in SBN object @{base:#x}: {es}")
        return loop[:-1]

    bp = ef8 + off_b
    bsp_root = struct.unpack_from(">h", buf, bp)[0]
    bsp_nodes = None
    ftbl = None
    if bsp_root < 0:
        fblocks = [bp + 2]
    else:
        bsp_nodes = bp + 4
        ftbl = bp + 4 + struct.unpack_from(">H", buf, bp + 2)[0]
        nb = struct.unpack_from(">H", buf, ftbl)[0] // 2
        offs = struct.unpack_from(f">{nb}H", buf, ftbl)
        fblocks = [ftbl + o for o in offs]

    blocks: list[list[dict]] = []
    for bi, fp in enumerate(fblocks):
        prims: list[dict] = []
        while fp < len(buf) - 2:
            po = struct.unpack_from(">h", buf, fp)[0]
            fp += 2
            if po < 0:
                break
            nv_f = struct.unpack_from(">h", buf, fp)[0]
            fp += 2
            if nv_f < 0:
                break
            pi = po // 4
            if nv_f == 0:
                eo = struct.unpack_from(">H", buf, fp)[0] // 0x30
                fp += 2
                col = struct.unpack_from(">H", buf, fp)[0]
                fp += 2
                prims.append({"kind": "line", "blk": bi, "plane_idx": pi, "vlist": list(edges[eo]), "col": col})
            else:
                eos = [struct.unpack_from(">H", buf, fp + k * 2)[0] // 0x30 for k in range(nv_f + 1)]
                fp += (nv_f + 1) * 2
                col = struct.unpack_from(">H", buf, fp)[0]
                fp += 2
                prims.append({"kind": "poly", "blk": bi, "plane_idx": pi, "vlist": walk_edges(eos), "col": col})
        blocks.append(prims)

    return {
        "planes": planes,
        "verts": verts,
        "edges": edges,
        "blocks": blocks,
        "bsp_root": bsp_root,
        "bsp_nodes": bsp_nodes,
        "ftbl": ftbl,
        "buf": buf,
    }


def solid_c6c7(ci: int) -> tuple[int, int]:
    """Encode 4-bit ST color index 0..15 into F-19 (c6.l, c7.l) solid fill patterns."""
    c6 = ((0xFFFF if ci & 1 else 0) << 16) | (0xFFFF if ci & 2 else 0)
    c7 = ((0xFFFF if ci & 4 else 0) << 16) | (0xFFFF if ci & 8 else 0)
    return c6, c7


def vec_cross(a: tuple[float, float, float], b: tuple[float, float, float]) -> tuple[float, float, float]:
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def vec_dot(a: tuple[float, float, float], b: tuple[float, float, float]) -> float:
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def vec_sub(a: tuple[float, float, float], b: tuple[float, float, float]) -> tuple[float, float, float]:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def vec_norm(v: tuple[float, float, float]) -> tuple[float, float, float]:
    m = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
    return (v[0] / m, v[1] / m, v[2] / m) if m > 1e-9 else (0.0, 0.0, 0.0)


LIGHT_DIR = vec_norm((0.35, -0.45, 0.82))


def shade_f117_facet(col: int, blk: int, out_normal: tuple[float, float, float]) -> int:
    """Map SBN facet color + outward F-19 normal to F-19 stealth palette index."""
    if col == 0x44:
        # Canopy windscreen: center windshield brighter than angled side panes
        return 12 if blk == 13 else 11
    if col == 0x88:
        # Rear slit exhaust glow (amber-orange, matching F-19 $6c)
        return 4
    if col == 0x60:
        # Wheel-well recesses
        return 8

    # Main stealth fuselage/wings/tail (0x00, 0x8c)
    nn = vec_norm(out_normal)
    if nn[2] < -0.85:
        return 0 if col == 0x00 else 8
    ndotl = vec_dot(nn, LIGHT_DIR)
    if ndotl < 0.05:
        return 8
    if ndotl < 0.35:
        return 9
    if ndotl < 0.72:
        return 10 if col == 0x00 else 11
    return 11 if col == 0x00 else 10


def orient_inward_f19(
    vloop: list[int], verts: list[tuple[int, int, int]], out_normal: tuple[float, float, float]
) -> list[int]:
    """Ensure polygon has non-collinear first 3 verts and INWARD (e1 x e2) per F-19 $0240a8."""
    n = len(vloop)
    # Rotate loop so (v1-v0) x (v2-v0) has maximum magnitude
    best_rot = 0
    best_mag = -1.0
    for r in range(n):
        v0 = verts[vloop[r]]
        v1 = verts[vloop[(r + 1) % n]]
        v2 = verts[vloop[(r + 2) % n]]
        c = vec_cross(vec_sub(v1, v0), vec_sub(v2, v0))
        mag = c[0] * c[0] + c[1] * c[1] + c[2] * c[2]
        if mag > best_mag:
            best_mag = mag
            best_rot = r
    rot = vloop[best_rot:] + vloop[:best_rot]
    v0, v1, v2 = verts[rot[0]], verts[rot[1]], verts[rot[2]]
    c = vec_cross(vec_sub(v1, v0), vec_sub(v2, v0))
    # F-19 $0240a8..$0240b2 keeps polygons when dot(v0 - cam, e1 x e2) >= 0.
    # For outward normal N, visible from camera iff dot(cam - v0, N) > 0 <=> dot(v0 - cam, -N) > 0.
    # Therefore F-19 expects (e1 x e2) to point INWARD: dot(e1 x e2, outward_normal) < 0!
    if vec_dot(c, out_normal) > 0:
        rot = list(reversed(rot))
        # Re-rotate so first 3 verts remain the best non-collinear triplet
        best_rot = 0
        best_mag = -1.0
        for r in range(n):
            a, b, d = verts[rot[r]], verts[rot[(r + 1) % n]], verts[rot[(r + 2) % n]]
            cc = vec_cross(vec_sub(b, a), vec_sub(d, a))
            mag = cc[0] * cc[0] + cc[1] * cc[1] + cc[2] * cc[2]
            if mag > best_mag:
                best_mag = mag
                best_rot = r
        rot = rot[best_rot:] + rot[:best_rot]
    return rot


def sbn_to_f19_pt(pt: tuple[int, int, int]) -> tuple[int, int, int]:
    sx, sy, sz = pt
    return (2 * sz, 2 * sx, 2 * sy - 24)


def sbn_to_f19_enemy_pt(pt: tuple[int, int, int]) -> tuple[int, int, int]:
    """Enemy aircraft match stock $7a centered on Z=0 (no -24 gear-clearance offset)."""
    sx, sy, sz = pt
    return (2 * sz, 2 * sx, 2 * sy)


def shade_enemy_facet(col: int, out_normal: tuple[float, float, float]) -> int:
    """Map enemy SBN facet color + outward normal to F-19 palette index."""
    if col == 0x88:
        return 4  # afterburner amber-orange
    if col == 0x5C:
        return 12  # canopy bright cyan-silver
    if col == 0x24:
        return 3  # red wing markings (MiG-29)
    nn = vec_norm(out_normal)
    if col == 0x00:
        return 0 if nn[2] < -0.5 else 8  # dark intakes / deep undersides
    ndotl = vec_dot(nn, LIGHT_DIR)
    if col in (0x64, 0x68):
        # Light tactical metallic fuselage/wings
        if ndotl < 0.05:
            return 9
        if ndotl < 0.35:
            return 10
        if ndotl < 0.68:
            return 11
        return 14
    # 0x18 / 0x1c darker structural gray/camo
    if ndotl < -0.25:
        return 8
    if ndotl < 0.15:
        return 9
    if ndotl < 0.55:
        return 10
    return 11


def build_enemy_model(sbn_bytes: bytes) -> dict:
    """Compile one enemy aircraft .SBN at base=0 into an 8-octant symmetric F-19 model."""
    obj = decode_sbn_object(sbn_bytes, 0)
    verts = [sbn_to_f19_enemy_pt(v) for v in obj["verts"]]
    faces: list[dict] = []
    blk_to_fidxs: dict[int, list[int]] = {}

    for bi, prims in enumerate(obj["blocks"]):
        fidxs: list[int] = []
        for pr in prims:
            if pr["kind"] != "poly":
                continue
            out_n = sbn_to_f19_normal(obj["planes"][pr["plane_idx"]])
            vloop = orient_inward_f19(pr["vlist"], verts, out_n)
            ci = shade_enemy_facet(pr["col"], out_n)
            v0, v1, v2 = verts[vloop[0]], verts[vloop[1]], verts[vloop[2]]
            c = vec_cross(vec_sub(v1, v0), vec_sub(v2, v0))
            assert vec_dot(c, out_n) < 0, f"Enemy face blk={bi} still outward!"
            fi = len(faces)
            faces.append({
                "vloop": vloop,
                "ci": ci,
                "out_n": out_n,
                "blk": bi,
                "col_src": pr["col"],
                "ctr": tuple(sum(verts[i][k] for i in vloop) / len(vloop) for k in range(3)),
            })
            fidxs.append(fi)
        blk_to_fidxs[bi] = fidxs

    oct_faces: list[list[int]] = []
    for oct_id in range(8):
        cam_x = -2000 if (oct_id & 4) else 2000
        cam_z = -2000 if (oct_id & 2) else 2000
        cam_y = -2000 if (oct_id & 1) else 2000
        cam_sbn = (cam_y // 2, cam_z // 2, cam_x // 2)
        b_ord = bsp_block_order(obj, cam_sbn)
        ord_f: list[int] = []
        for bi in b_ord:
            ord_f.extend(blk_to_fidxs.get(bi, ()))
        assert len(ord_f) == len(faces), f"Enemy oct {oct_id} lost faces: {len(ord_f)} != {len(faces)}"
        oct_faces.append(ord_f)

    return {"verts": verts, "faces": faces, "octs": oct_faces, "sym": True}


def sbn_to_f19_normal(pl: tuple[int, int, int, int]) -> tuple[float, float, float]:
    # SBN plane dot = x*p0 + z*p1 + y*p2 -> F19(X=2*z, Y=2*x, Z=2*y-24) -> (p1, p0, p2)
    return (float(pl[1]), float(pl[0]), float(pl[2]))


def bsp_block_order(sbn_obj: dict, cam_sbn: tuple[int, int, int]) -> list[int]:
    """Evaluate SBN BSP tree back-to-front per f117f +0x090c0..+0x09100."""
    root = sbn_obj["bsp_root"]
    if root < 0:
        return list(range(len(sbn_obj["blocks"])))
    buf = sbn_obj["buf"]
    nodes = sbn_obj["bsp_nodes"]
    ftbl = sbn_obj["ftbl"]
    planes = sbn_obj["planes"]
    cx, cy, cz = cam_sbn

    vis = [
        (cx * p0 + cz * p1 + cy * p2) >= dist
        for (p0, p1, p2, dist) in planes
    ]

    order: list[int] = []
    seen_blk: set[int] = set()
    # Map face-block byte offset -> block index
    nb = struct.unpack_from(">H", buf, ftbl)[0] // 2
    off_to_bi = {struct.unpack_from(">H", buf, ftbl + i * 2)[0]: i for i in range(nb)}

    def walk(node_off: int) -> None:
        if node_off < 0:
            return
        boff = struct.unpack_from(">H", buf, ftbl + (node_off >> 1))[0]
        po = struct.unpack_from(">h", buf, ftbl + boff)[0]
        pi = po // 4
        c0 = struct.unpack_from(">h", buf, nodes + node_off)[0]
        c1 = struct.unpack_from(">h", buf, nodes + node_off + 2)[0]
        # Full unpruned BSP painter's order (far -> node -> near) so EVERY face is kept
        # in every octant and F-19's exact per-frame backface cull decides visibility!
        far, near = (c1, c0) if vis[pi] else (c0, c1)
        walk(far)
        bi = off_to_bi.get(boff)
        if bi is not None and bi not in seen_blk:
            seen_blk.add(bi)
            order.append(bi)
        walk(near)

    walk(root)
    # Include any blocks not reachable from BSP root (if any)
    for bi in range(len(sbn_obj["blocks"])):
        if bi not in seen_blk:
            order.append(bi)
    return order


def build_airframe_and_gear(ex1: bytes) -> tuple[dict, dict]:
    main = decode_sbn_object(ex1, 0x0A6)
    gear = decode_sbn_object(ex1, 0xA4C)

    # 1. Transform main airframe vertices & polygons (omit zero-length wingtip lines)
    m_verts = [sbn_to_f19_pt(v) for v in main["verts"]]
    m_faces: list[dict] = []
    blk_to_fidxs: dict[int, list[int]] = {}

    for bi, prims in enumerate(main["blocks"]):
        fidxs: list[int] = []
        for pr in prims:
            if pr["kind"] != "poly":
                continue
            out_n = sbn_to_f19_normal(main["planes"][pr["plane_idx"]])
            vloop = orient_inward_f19(pr["vlist"], m_verts, out_n)
            ci = shade_f117_facet(pr["col"], bi, out_n)
            # Verify inward normal dot < 0
            v0, v1, v2 = m_verts[vloop[0]], m_verts[vloop[1]], m_verts[vloop[2]]
            c = vec_cross(vec_sub(v1, v0), vec_sub(v2, v0))
            assert vec_dot(c, out_n) < 0, f"Main face blk={bi} still outward!"
            fi = len(m_faces)
            m_faces.append({
                "vloop": vloop,
                "ci": ci,
                "out_n": out_n,
                "blk": bi,
                "col_src": pr["col"],
                "ctr": tuple(sum(m_verts[i][k] for i in vloop) / len(vloop) for k in range(3)),
                "is_gear": False,
                "is_hub": False,
            })
            fidxs.append(fi)
        blk_to_fidxs[bi] = fidxs

    # 2. Compute 8-octant painter's-order lists for clean model $6c
    # F-19 $023ec8..$023f38: bit2=(cam_X<0), bit1=(cam_Z<0), bit0=(cam_Y<0)
    oct_faces_6c: list[list[int]] = []
    for oct_id in range(8):
        cam_x = -2000 if (oct_id & 4) else 2000
        cam_z = -2000 if (oct_id & 2) else 2000
        cam_y = -2000 if (oct_id & 1) else 2000
        cam_sbn = (cam_y // 2, (cam_z + 24) // 2, cam_x // 2)
        b_ord = bsp_block_order(main, cam_sbn)
        ord_f: list[int] = []
        for bi in b_ord:
            ord_f.extend(blk_to_fidxs.get(bi, ()))
        assert len(ord_f) == len(m_faces), f"oct {oct_id} lost faces: {len(ord_f)} != {len(m_faces)}"
        oct_faces_6c.append(ord_f)

    # 3. Build gear-down model $6d = $6c + 3 scaled sub_a4c landing gear assemblies
    g_verts = list(m_verts)
    g_faces = list(m_faces)
    gear_specs = [
        ("nose", (240, 0, -24)),
        ("right", (-68, 160, -24)),
        ("left", (-68, -160, -24)),
    ]
    gear_fidxs_by_group: list[tuple[str, list[int]]] = []
    for gname, (ox, oy, oz) in gear_specs:
        vbase = len(g_verts)
        for sx, sy, sz in gear["verts"]:
            g_verts.append((ox + 2 * sz, oy + 2 * sx, oz + 2 * sy))
        grp_idxs: list[int] = []
        # Draw struts first, then tires, then hubcaps last on top of tires
        for bi, prims in enumerate(gear["blocks"]):
            for pr in prims:
                if pr["kind"] != "poly":
                    continue
                vl = [vbase + idx for idx in pr["vlist"]]
                col_s = pr["col"]
                out_n = sbn_to_f19_normal(gear["planes"][pr["plane_idx"]])
                # sub_a4c has paired tire/hub faces on both +/-Y sides (blks 3/4 and 5/6)
                if col_s == 0x00:
                    ci = 0  # black tire
                    is_hub = False
                    # Compute outward normal directly from winding / side
                    out_n = (0.0, -1.0, 0.0) if bi == 3 else (0.0, 1.0, 0.0)
                elif col_s == 0x64:
                    ci = 12  # bright metallic hubcap
                    is_hub = True
                    out_n = (0.0, -1.0, 0.0) if bi == 5 else (0.0, 1.0, 0.0)
                elif col_s == 0x18:
                    ci = 11  # light steel strut
                    is_hub = False
                else:
                    ci = 10  # darker strut plate
                    is_hub = False
                vl = orient_inward_f19(vl, g_verts, out_n)
                fi = len(g_faces)
                g_faces.append({
                    "vloop": vl,
                    "ci": ci,
                    "out_n": out_n,
                    "blk": 100 + bi,
                    "col_src": col_s,
                    "ctr": tuple(sum(g_verts[i][k] for i in vl) / len(vl) for k in range(3)),
                    "is_gear": True,
                    "is_hub": is_hub,
                })
                grp_idxs.append(fi)
        gear_fidxs_by_group.append((gname, grp_idxs))

    oct_faces_6d: list[list[int]] = []
    for oct_id in range(8):
        cam = (
            -2000.0 if (oct_id & 4) else 2000.0,
            -2000.0 if (oct_id & 1) else 2000.0,
            -2000.0 if (oct_id & 2) else 2000.0,
        )
        # Sort gear assemblies far-to-near from camera; within assembly struts -> tires -> hubcaps
        all_gear_sorted: list[int] = []
        grp_dist = []
        for gname, gidxs in gear_fidxs_by_group:
            gx = sum(g_faces[i]["ctr"][0] for i in gidxs) / len(gidxs)
            gy = sum(g_faces[i]["ctr"][1] for i in gidxs) / len(gidxs)
            gz = sum(g_faces[i]["ctr"][2] for i in gidxs) / len(gidxs)
            d2 = (gx - cam[0]) ** 2 + (gy - cam[1]) ** 2 + (gz - cam[2]) ** 2
            grp_dist.append((d2, gidxs))
        grp_dist.sort(key=lambda t: -t[0])
        for _, gidxs in grp_dist:
            # Sort non-hubs before hubs, far-to-near within each tier
            sub = sorted(
                gidxs,
                key=lambda fi: (
                    1 if g_faces[fi]["is_hub"] else 0,
                    -sum((g_faces[fi]["ctr"][k] - cam[k]) ** 2 for k in range(3)),
                ),
            )
            all_gear_sorted.extend(sub)

        if cam[2] > 0:
            # Viewing from above: landing gear is behind belly -> gear first, airframe on top
            oct_faces_6d.append(all_gear_sorted + oct_faces_6c[oct_id])
        else:
            # Viewing from below: landing gear protrudes toward camera -> airframe first, gear on top
            oct_faces_6d.append(oct_faces_6c[oct_id] + all_gear_sorted)

    return (
        {"verts": m_verts, "faces": m_faces, "octs": oct_faces_6c, "sym": True},
        {"verts": g_verts, "faces": g_faces, "octs": oct_faces_6d, "sym": True},
    )


def build_shadow(shd: bytes) -> dict:
    s_obj = decode_sbn_object(shd, 0x000)
    # Match F-19 $7b ($01c11c): nose along +Y, wingspan along +-X, Z=0, nz < 0
    s_verts = [(2 * sx, 2 * sz, 0) for sx, sy, sz in s_obj["verts"]]
    s_faces: list[dict] = []
    for blk in s_obj["blocks"]:
        for pr in blk:
            if pr["kind"] != "poly":
                continue
            vl = orient_inward_f19(pr["vlist"], s_verts, (0.0, 0.0, 1.0))
            v0, v1, v2 = s_verts[vl[0]], s_verts[vl[1]], s_verts[vl[2]]
            c = vec_cross(vec_sub(v1, v0), vec_sub(v2, v0))
            assert c[2] < 0, f"Shadow face has nz={c[2]} >= 0"
            s_faces.append({
                "vloop": vl,
                "ci": 0,
                "out_n": (0.0, 0.0, 1.0),
                "ctr": tuple(sum(s_verts[i][k] for i in vl) / len(vl) for k in range(3)),
            })
    return {"verts": s_verts, "faces": s_faces, "octs": None, "sym": False}


def pack_f19_model(model: dict, base_addr: int) -> bytes:
    """Serialize symmetric ($6c/$6d) or flat shadow ($7b) model in exact F-19 binary format."""
    verts: list[tuple[int, int, int]] = model["verts"]
    faces: list[dict] = model["faces"]
    octs: list[list[int]] | None = model["octs"]

    if model["sym"]:
        # Partition into cen (y==0), sym ((x,+y,z),(x,-y,z) pairs), and asym
        cen: list[int] = []
        sym_pairs: list[tuple[int, int]] = []
        asym: list[int] = []
        used = [False] * len(verts)
        coord_map: dict[tuple[int, int, int], list[int]] = {}
        for i, v in enumerate(verts):
            coord_map.setdefault(v, []).append(i)
        for i, (x, y, z) in enumerate(verts):
            if used[i]:
                continue
            if y == 0:
                cen.append(i)
                used[i] = True
            elif y > 0:
                partner = None
                for j in coord_map.get((x, -y, z), ()):
                    if not used[j] and j != i:
                        partner = j
                        break
                if partner is not None:
                    sym_pairs.append((i, partner))
                    used[i] = True
                    used[partner] = True
        for i in range(len(verts)):
            if not used[i]:
                asym.append(i)
                used[i] = True

        remap: dict[int, int] = {}
        ordered_idx: list[int] = []
        for oi in cen:
            remap[oi] = len(ordered_idx)
            ordered_idx.append(oi)
        for pi, ni in sym_pairs:
            remap[pi] = len(ordered_idx)
            ordered_idx.append(pi)
            remap[ni] = len(ordered_idx)
            ordered_idx.append(ni)
        for ai in asym:
            remap[ai] = len(ordered_idx)
            ordered_idx.append(ai)

        buf = bytearray()
        # Header: 0002 ffff 0100 ffff 0001
        buf += struct.pack(">5H", 0x0002, 0xFFFF, 0x0100, 0xFFFF, 0x0001)
        buf += struct.pack(">H", len(cen))
        for oi in cen:
            x, _, z = verts[oi]
            buf += struct.pack(">hh", x, z)
        buf += struct.pack(">H", len(sym_pairs) * 2)
        for pi, _ in sym_pairs:
            x, y, z = verts[pi]
            buf += struct.pack(">hhh", x, y, z)
        buf += struct.pack(">H", len(asym))
        for ai in asym:
            x, y, z = verts[ai]
            buf += struct.pack(">hhh", x, y, z)
        buf += struct.pack(">H", 0xFFFF)  # flag: 8 octants

        oct_tbl_off = len(buf)
        buf += b"\x00" * (8 * 4)

        # Write octant face-pointer tables
        oct_addrs: list[int] = []
        oct_patch_locs: list[list[tuple[int, int]]] = []
        assert octs is not None
        for oi in range(8):
            oct_addrs.append(base_addr + len(buf))
            fidxs = octs[oi]
            buf += struct.pack(">H", len(fidxs))
            locs = []
            for fi in fidxs:
                locs.append((len(buf), fi))
                buf += b"\x00\x00\x00\x00"
            oct_patch_locs.append(locs)

        # Write unique face records
        face_addrs: list[int] = []
        for f in faces:
            face_addrs.append(base_addr + len(buf))
            vl = f["vloop"]
            c6, c7 = solid_c6c7(f["ci"])
            buf += struct.pack(">HIIII", len(vl), c6, c7, 0, 0)
            for v in vl:
                buf += struct.pack(">H", remap[v] * 6)

        # Patch octant pointers and face pointers
        for oi in range(8):
            struct.pack_into(">I", buf, oct_tbl_off + oi * 4, oct_addrs[oi])
            for loc, fi in oct_patch_locs[oi]:
                struct.pack_into(">I", buf, loc, face_addrs[fi])
        return bytes(buf)

    # Flat shadow model ($7b)
    buf = bytearray()
    buf += struct.pack(">5H", 0x0002, 0xFFFF, 0x0000, 0xFFFF, 0xFFFF)
    buf += struct.pack(">3H", 0, 0, len(verts))
    for x, y, z in verts:
        buf += struct.pack(">hhh", x, y, z)
    buf += struct.pack(">HH", 0x0000, len(faces))
    ptr_off = len(buf)
    buf += b"\x00" * (len(faces) * 4)
    face_addrs = []
    for f in faces:
        face_addrs.append(base_addr + len(buf))
        vl = f["vloop"]
        c6, c7 = solid_c6c7(f["ci"])
        buf += struct.pack(">HIIII", len(vl), c6, c7, 0, 0)
        for v in vl:
            buf += struct.pack(">H", v * 6)
    for fi, addr in enumerate(face_addrs):
        struct.pack_into(">I", buf, ptr_off + fi * 4, addr)
    return bytes(buf)


def build_f19mod(out_path: Path | None = DEFAULT_OUT, verify: bool = False, preview: bool = False) -> bytes:
    cat = FLIGHT_CAT.read_bytes()
    entries = read_flight_cat_entries(cat)
    ex1 = entries["ex1.sbn"]
    shd = entries["f17shado.sbn"]

    m6c, m6d = build_airframe_and_gear(ex1)
    m7b = build_shadow(shd)
    m7a = build_enemy_model(entries["MIG29.SBN"])
    m7c = build_enemy_model(entries["SU27.SBN"])
    m70 = build_enemy_model(entries["MIG23.SBN"])
    m_wrk = build_enemy_model(entries["ex1wreck.sbn"])

    ptr_6c = F19MOD_BASE + 32
    b6c = pack_f19_model(m6c, ptr_6c)
    ptr_6d = ptr_6c + len(b6c)
    b6d = pack_f19_model(m6d, ptr_6d)
    ptr_7b = ptr_6d + len(b6d)
    b7b = pack_f19_model(m7b, ptr_7b)
    ptr_7a = ptr_7b + len(b7b)
    b7a = pack_f19_model(m7a, ptr_7a)
    ptr_7c = ptr_7a + len(b7a)
    b7c = pack_f19_model(m7c, ptr_7c)
    ptr_70 = ptr_7c + len(b7c)
    b70 = pack_f19_model(m70, ptr_70)
    ptr_wrk = ptr_70 + len(b70)
    b_wrk = pack_f19_model(m_wrk, ptr_wrk)

    hdr = struct.pack(">4s7I", b"F19G", ptr_6c, ptr_6d, ptr_7b, ptr_7a, ptr_7c, ptr_70, ptr_wrk)
    blob = hdr + b6c + b6d + b7b + b7a + b7c + b70 + b_wrk
    assert len(blob) % 2 == 0, f"F19MOD not even length: {len(blob)}"
    assert len(blob) <= F19MOD_MAX, f"F19MOD overflow: {len(blob)} > {F19MOD_MAX}"

    if verify:
        verify_f19mod(blob)
    if preview:
        render_preview(m6c, m6d, PREVIEW_PNG)
        render_enemies_preview(m7a, m7c, m70, ENEMIES_PREVIEW_PNG)
    if out_path is not None:
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_bytes(blob)

    print(
        f"Built F19MOD ({len(blob)} / {F19MOD_MAX} B): "
        f"$6c={len(b6c)}B @ ${ptr_6c:06x}, $6d={len(b6d)}B @ ${ptr_6d:06x}, "
        f"$7b={len(b7b)}B @ ${ptr_7b:06x}, $7a(MiG-29)={len(b7a)}B @ ${ptr_7a:06x}, "
        f"$7c(Su-27)={len(b7c)}B @ ${ptr_7c:06x}, $70(MiG-23)={len(b70)}B @ ${ptr_70:06x}, "
        f"ex1wreck={len(b_wrk)}B @ ${ptr_wrk:06x}"
    )
    return blob


F23_POOL_TBL_RAM = 0x04C9A2
F23_POOL_START_RAM = 0x04C9FA
F23_POOL_END_RAM = 0x05133C
F23_DELTA = 0x1EDC8

# In-place Amiga .SBN aircraft upgrades inside F23 $04c9fa..$05133b (0 extra 1 MB RAM).
# $70 (MiG-23) & $7a (MiG-29) are already overridden by F19MOD at flight enter, freeing 3,064 B
# for all 6 stock aircraft slots while preserving $67, $68..$6b, $73..$75, $77..$79 verbatim!
F23_SBN_UPGRADES = {
    0x66: "MIG25.SBN",     # MiG-25 / MiG-31 / F-18
    0x6E: "F14.SBN",       # F-14 / F-15
    0x6F: "AN72.SBN",      # An-72
    0x71: "F16.SBN",       # F-4E / F-16 / A-6 / EF-111
    0x72: "MAINSTAY.SBN",  # Il-76 / Mainstay AWACS
    0x76: "F5E.SBN",       # Yak-38 / F-5E / A-10
}


def build_f23_aircraft_pack(orig_f23: bytes, verify: bool = False) -> tuple[bytes, bytes]:
    """Repack F23 $04c9fa..$05133b with 6 upgraded Amiga .SBN aircraft models.
    Returns (new_table_88b, new_pool_bytes_padded_to_18754b)."""
    cat = FLIGHT_CAT.read_bytes()
    entries = read_flight_cat_entries(cat)

    tbl_off = F23_POOL_TBL_RAM - F23_DELTA
    orig_ptrs = [struct.unpack_from(">I", orig_f23, tbl_off + i * 4)[0] for i in range(22)]
    uniq = sorted(set(orig_ptrs))
    sz_by_ptr = {p: (uniq[j + 1] if j + 1 < len(uniq) else F23_POOL_END_RAM) - p for j, p in enumerate(uniq)}

    pool = bytearray()
    new_ptrs = [0] * 22

    # First pass: place all 6 upgraded .SBN models and all kept stock models
    def reloc_stock_model(raw: bytes, old_base: int, new_base: int) -> bytes:
        # Relocate all 32-bit internal pointers inside [old_base, old_base + len(raw))
        out = bytearray(raw)
        delta = new_base - old_base
        end = old_base + len(raw)
        for i in range(0, len(out) - 3, 2):
            v = struct.unpack_from(">I", out, i)[0]
            if old_base <= v < end:
                struct.pack_into(">I", out, i, v + delta)
        return bytes(out)

    for mid in range(22):
        slot = 0x66 + mid
        op = orig_ptrs[mid]
        if op == F23_POOL_END_RAM:
            new_ptrs[mid] = F23_POOL_END_RAM
            continue
        if slot in (0x70, 0x7A):
            # Overridden by F19MOD; temporarily point to $66 (patched after loop)
            continue
        dst_addr = F23_POOL_START_RAM + len(pool)
        if slot in F23_SBN_UPGRADES:
            nm = F23_SBN_UPGRADES[slot]
            mod = build_enemy_model(entries[nm])
            blob = pack_f19_model(mod, dst_addr)
            if verify:
                # Sanity check header & vertices
                assert struct.unpack_from(">5H", blob, 0) == (0x0002, 0xFFFF, 0x0100, 0xFFFF, 0x0001)
                assert len(mod["verts"]) > 0 and len(mod["faces"]) > 0
        else:
            raw = orig_f23[op - F23_DELTA : op - F23_DELTA + sz_by_ptr[op]]
            blob = reloc_stock_model(raw, op, dst_addr)
        assert len(blob) % 2 == 0
        new_ptrs[mid] = dst_addr
        pool.extend(blob)

    # Share $66 (MIG25) as fallback for $70/$7a when F-19 stock toggle is used
    new_ptrs[0x70 - 0x66] = new_ptrs[0]
    new_ptrs[0x7A - 0x66] = new_ptrs[0]

    budget = F23_POOL_END_RAM - F23_POOL_START_RAM
    assert len(pool) <= budget, f"F23 aircraft pool overflow: {len(pool)} > {budget}"
    pool.extend(b"\x00" * (budget - len(pool)))
    new_tbl = b"".join(struct.pack(">I", p) for p in new_ptrs)
    if verify:
        print(f"  VERIFY F23 aircraft pool: {budget - (budget - len(pool))}/{budget} B (6 Amiga .SBNs packed in-place!)")
    return new_tbl, bytes(pool)


def verify_f19mod(blob: bytes) -> None:
    magic, p6c, p6d, p7b, p7a, p7c, p70, pwrk = struct.unpack_from(">4s7I", blob, 0)
    assert magic == b"F19G", magic
    end = F19MOD_BASE + len(blob)
    assert end <= 0x0D9000, f"Overflow past $0d8fff: ${end:06x}"

    def check_sym(ptr: int, label: str) -> None:
        assert F19MOD_BASE <= ptr < end
        off = ptr - F19MOD_BASE
        hdr = struct.unpack_from(">5H", blob, off)
        assert hdr == (0x0002, 0xFFFF, 0x0100, 0xFFFF, 0x0001), hdr
        p = off + 10
        nc = struct.unpack_from(">H", blob, p)[0]
        p += 2
        verts = [(struct.unpack_from(">hh", blob, p + i * 4)[0], 0, struct.unpack_from(">hh", blob, p + i * 4)[1]) for i in range(nc)]
        p += nc * 4
        ns = struct.unpack_from(">H", blob, p)[0]
        assert ns % 2 == 0
        p += 2
        for i in range(ns // 2):
            x, y, z = struct.unpack_from(">hhh", blob, p + i * 6)
            verts.extend([(x, y, z), (x, -y, z)])
        p += (ns // 2) * 6
        na = struct.unpack_from(">H", blob, p)[0]
        p += 2
        for i in range(na):
            verts.append(struct.unpack_from(">hhh", blob, p + i * 6))
        p += na * 6
        flag = struct.unpack_from(">H", blob, p)[0]
        assert flag == 0xFFFF
        p += 2
        octs = struct.unpack_from(">8I", blob, p)
        seen_faces: set[int] = set()
        for oi, op in enumerate(octs):
            assert F19MOD_BASE <= op < end, f"{label} oct{oi} OOB"
            oo = op - F19MOD_BASE
            nf = struct.unpack_from(">H", blob, oo)[0]
            assert nf > 0
            for k in range(nf):
                fp = struct.unpack_from(">I", blob, oo + 2 + k * 4)[0]
                assert F19MOD_BASE <= fp < end, f"{label} oct{oi} face{k} OOB"
                seen_faces.add(fp)
        for fp in seen_faces:
            fo = fp - F19MOD_BASE
            nv = struct.unpack_from(">H", blob, fo)[0]
            assert 3 <= nv <= 16, f"{label} bad nv={nv}"
            vidxs = []
            for k in range(nv):
                voff = struct.unpack_from(">H", blob, fo + 18 + k * 2)[0]
                assert voff % 6 == 0 and voff // 6 < len(verts), f"{label} bad voff={voff}"
                vidxs.append(voff // 6)
            v0, v1, v2 = verts[vidxs[0]], verts[vidxs[1]], verts[vidxs[2]]
            c = vec_cross(vec_sub(v1, v0), vec_sub(v2, v0))
            assert c != (0, 0, 0), f"{label} degenerate face @{fp:#x}"
        print(f"  VERIFY {label}: {len(verts)} verts (cen={nc}, sym={ns}, asym={na}), {len(seen_faces)} unique faces OK")

    check_sym(p6c, "$6c clean")
    check_sym(p6d, "$6d gear")
    check_sym(p7a, "$7a MiG-29")
    check_sym(p7c, "$7c Su-27")
    check_sym(p70, "$70 MiG-23")
    check_sym(pwrk, "ex1wreck")

    # Shadow check
    so = p7b - F19MOD_BASE
    assert struct.unpack_from(">5H", blob, so) == (0x0002, 0xFFFF, 0x0000, 0xFFFF, 0xFFFF)
    nc, ns, na = struct.unpack_from(">3H", blob, so + 10)
    assert nc == 0 and ns == 0 and na == 8
    flag, nf = struct.unpack_from(">HH", blob, so + 16 + na * 6)
    assert flag == 0 and nf == 3
    for k in range(nf):
        fp = struct.unpack_from(">I", blob, so + 20 + na * 6 + k * 4)[0]
        assert F19MOD_BASE <= fp < end
    print(f"  VERIFY $7b shadow: {na} verts, {nf} faces OK")


def ste_to_rgb(w: int) -> tuple[int, int, int]:
    def dec(n: int) -> int:
        return (((n & 7) << 1) | ((n >> 3) & 1)) * 17
    return (dec((w >> 8) & 0xF), dec((w >> 4) & 0xF), dec(w & 0xF))


def render_preview(m6c: dict, m6d: dict, out_png: Path) -> None:
    """Render 4-panel painter's-order preview using exact F-19 cull rule."""
    from PIL import Image, ImageDraw

    # Use Milestone 2 STE Day Viewport palette
    pal_w = [
        0x0000, 0x0638, 0x02C1, 0x0F80, 0x0F48, 0x08AE, 0x0014, 0x095F,
        0x0119, 0x02A3, 0x03B4, 0x04C5, 0x05DE, 0x0FD2, 0x03BC, 0x0FFF,
    ]
    rgb = [ste_to_rgb(w) for w in pal_w]

    pw, ph = 320, 220
    canvas = Image.new("RGB", (pw * 2, ph * 2), (16, 28, 48))
    draw = ImageDraw.Draw(canvas)

    def render_view(model: dict, ox: int, oy: int, title: str, cam: tuple[float, float, float], scale: float, up: tuple[float, float, float] = (0, 0, 1)):
        panel = Image.new("RGB", (pw, ph), (16, 28, 48))
        pdraw = ImageDraw.Draw(panel)
        verts = model["verts"]
        faces = model["faces"]
        oct_id = (4 if cam[0] < 0 else 0) | (2 if cam[2] < 0 else 0) | (1 if cam[1] < 0 else 0)
        fwd = vec_norm((-cam[0], -cam[1], -cam[2]))
        right = vec_norm(vec_cross(fwd, up))
        if right == (0.0, 0.0, 0.0):
            right = (0.0, 1.0, 0.0)
        cam_up = vec_norm(vec_cross(right, fwd))

        drawn = 0
        for fi in model["octs"][oct_id]:
            f = faces[fi]
            vl = f["vloop"]
            v0, v1, v2 = verts[vl[0]], verts[vl[1]], verts[vl[2]]
            n = vec_cross(vec_sub(v1, v0), vec_sub(v2, v0))
            v0_cam = vec_sub(v0, cam)
            if vec_dot(v0_cam, n) < 0:
                continue  # F-19 $0240a8 cull
            pts2d = []
            for vi in vl:
                p = vec_sub(verts[vi], cam)
                z = max(100.0, vec_dot(p, fwd))
                x = vec_dot(p, right)
                y = vec_dot(p, cam_up)
                pts2d.append((pw / 2 + x * scale / z, ph / 2 + 8 - y * scale / z))
            col = rgb[f["ci"]]
            pdraw.polygon(pts2d, fill=col, outline=(25, 35, 50))
            drawn += 1
        pdraw.rectangle([2, 2, pw - 3, ph - 3], outline=(70, 95, 130))
        pdraw.text((10, 8), f"{title} (oct {oct_id})", fill=(230, 240, 255))
        pdraw.text((10, ph - 20), f"drawn={drawn}/{len(faces)} polys", fill=(180, 200, 220))
        canvas.paste(panel, (ox, oy))

    render_view(m6c, 0, 0, "Top View ($6c clean)", (10, -10, 1800), 440, up=(1, 0, 0))
    render_view(m6c, pw, 0, "Side View ($6c clean)", (10, -1800, 20), 460, up=(0, 0, 1))
    render_view(m6c, 0, ph, "Front-3/4 ($6c clean)", (1400, -1100, 620), 560, up=(0, 0, 1))
    render_view(m6d, pw, ph, "Chase Rear-3/4 ($6d gear)", (-1300, -900, -350), 540, up=(0, 0, 1))

    out_png.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_png)
    print(f"Saved preview -> {out_png}")


def render_enemies_preview(m7a: dict, m7c: dict, m70: dict, out_png: Path) -> None:
    """Render 3x3 multi-angle preview (Top, Front-3/4, Rear-3/4) for MiG-29, Su-27, MiG-23."""
    from PIL import Image, ImageDraw

    pal_w = [
        0x0000, 0x0638, 0x02C1, 0x0F80, 0x0F48, 0x08AE, 0x0014, 0x095F,
        0x0119, 0x02A3, 0x03B4, 0x04C5, 0x05DE, 0x0FD2, 0x03BC, 0x0FFF,
    ]
    rgb = [ste_to_rgb(w) for w in pal_w]

    pw, ph = 300, 200
    specs = [
        ("MiG-29 ($7a)", m7a),
        ("Su-27 ($7c)", m7c),
        ("MiG-23 ($70)", m70),
    ]
    views = [
        ("Top", (10, -10, 1750), 420, (1, 0, 0)),
        ("Front-3/4", (1350, -1050, 560), 540, (0, 0, 1)),
        ("Rear-3/4", (-1350, -950, 380), 520, (0, 0, 1)),
    ]
    canvas = Image.new("RGB", (pw * len(specs), ph * len(views)), (16, 28, 48))

    for col_i, (label, model) in enumerate(specs):
        verts = model["verts"]
        faces = model["faces"]
        for row_i, (vname, cam, scale, up) in enumerate(views):
            panel = Image.new("RGB", (pw, ph), (16, 28, 48))
            pdraw = ImageDraw.Draw(panel)
            oct_id = (4 if cam[0] < 0 else 0) | (2 if cam[2] < 0 else 0) | (1 if cam[1] < 0 else 0)
            fwd = vec_norm((-cam[0], -cam[1], -cam[2]))
            right = vec_norm(vec_cross(fwd, up))
            if right == (0.0, 0.0, 0.0):
                right = (0.0, 1.0, 0.0)
            cam_up = vec_norm(vec_cross(right, fwd))

            drawn = 0
            for fi in model["octs"][oct_id]:
                f = faces[fi]
                vl = f["vloop"]
                v0, v1, v2 = verts[vl[0]], verts[vl[1]], verts[vl[2]]
                n = vec_cross(vec_sub(v1, v0), vec_sub(v2, v0))
                if vec_dot(vec_sub(v0, cam), n) < 0:
                    continue
                pts2d = []
                for vi in vl:
                    p = vec_sub(verts[vi], cam)
                    z = max(100.0, vec_dot(p, fwd))
                    x = vec_dot(p, right)
                    y = vec_dot(p, cam_up)
                    pts2d.append((pw / 2 + x * scale / z, ph / 2 + 8 - y * scale / z))
                pdraw.polygon(pts2d, fill=rgb[f["ci"]], outline=(25, 35, 50))
                drawn += 1
            pdraw.rectangle([2, 2, pw - 3, ph - 3], outline=(70, 95, 130))
            pdraw.text((10, 8), f"{label} {vname} (oct {oct_id})", fill=(230, 240, 255))
            pdraw.text((10, ph - 18), f"drawn={drawn}/{len(faces)} polys", fill=(180, 200, 220))
            canvas.paste(panel, (col_i * pw, row_i * ph))

    out_png.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_png)
    print(f"Saved enemy preview -> {out_png}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--verify", action="store_true")
    ap.add_argument("--preview", action="store_true")
    ap.add_argument("--out", default=str(DEFAULT_OUT))
    args = ap.parse_args()
    build_f19mod(Path(args.out), verify=args.verify, preview=args.preview)


if __name__ == "__main__":
    main()
