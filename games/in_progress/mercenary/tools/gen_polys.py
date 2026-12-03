#!/usr/bin/env python3
"""Generate outward-wound planar polygon faces for Mercenary's 64 3D object slots ($5e000).

Reads work/extracted/E3 (and verifies S3 $5e000 matches), reconstructs minimal
coplanar convex faces (3..6 verts) from the wireframe edge graph, orients them
outward from the mesh centroid, assigns directional flat-shaded palette indices
from vp_pal, and writes patches/obj_polys.inc.

Usage:
    python3 games/in_progress/mercenary/tools/gen_polys.py
"""
from __future__ import annotations

import math
import struct
from collections import defaultdict
from pathlib import Path

from dump_world import parse_object, parse_structure

GAME_DIR = Path(__file__).resolve().parent.parent
EXTRACTED_DIR = GAME_DIR / "work" / "extracted"
OUT_INC = GAME_DIR / "patches" / "obj_polys.inc"
OUT_STRUCT_INC = GAME_DIR / "patches" / "struct_polys.inc"


def vec_sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def vec_cross(a, b):
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def vec_dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def vec_len(a):
    return math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])


def vec_norm(a):
    l = vec_len(a)
    if l < 1e-6:
        return (0.0, 0.0, 0.0)
    return (a[0] / l, a[1] / l, a[2] / l)


def is_coplanar_convex(verts, cyc):
    """Return (True, unit_normal) if cycle vertices are coplanar and convex."""
    pts = [verts[i] for i in cyc]
    # Find non-collinear triple for plane normal
    n = None
    for i in range(len(pts)):
        e1 = vec_sub(pts[(i + 1) % len(pts)], pts[i])
        e2 = vec_sub(pts[(i + 2) % len(pts)], pts[(i + 1) % len(pts)])
        c = vec_cross(e1, e2)
        if vec_len(c) > 1e-3:
            n = vec_norm(c)
            break
    if n is None:
        return False, (0.0, 0.0, 0.0)

    # Coplanarity check
    p0 = pts[0]
    for p in pts[1:]:
        d = abs(vec_dot(vec_sub(p, p0), n))
        if d > 1.5:
            return False, (0.0, 0.0, 0.0)

    # Convexity check: all consecutive edge cross products must align with n
    for i in range(len(pts)):
        e1 = vec_sub(pts[(i + 1) % len(pts)], pts[i])
        e2 = vec_sub(pts[(i + 2) % len(pts)], pts[(i + 1) % len(pts)])
        c = vec_cross(e1, e2)
        if vec_dot(c, n) < -1e-3:
            return False, (0.0, 0.0, 0.0)

    return True, n


def subdivide_collinear_edges(verts: list, edges: list[tuple[int, int]]) -> list[tuple[int, int]]:
    """Split edges (u, v) at any collinear intermediate vertices w on segment u->v."""
    out: set[tuple[int, int]] = set()
    n_verts = len(verts)
    for u, v in edges:
        if not (0 <= u < n_verts and 0 <= v < n_verts and u != v):
            continue
        pu, pv = verts[u], verts[v]
        dx, dy, dz = pv[0] - pu[0], pv[1] - pu[1], pv[2] - pu[2]
        len2 = dx * dx + dy * dy + dz * dz
        if len2 < 1e-6:
            continue
        mids: list[tuple[float, int]] = []
        for w, pw in enumerate(verts):
            if w == u or w == v:
                continue
            wx, wy, wz = pw[0] - pu[0], pw[1] - pu[1], pw[2] - pu[2]
            t = (wx * dx + wy * dy + wz * dz) / len2
            if 0.01 < t < 0.99:
                px, py, pz = pu[0] + t * dx, pu[1] + t * dy, pu[2] + t * dz
                dist2 = (pw[0] - px) ** 2 + (pw[1] - py) ** 2 + (pw[2] - pz) ** 2
                if dist2 < 0.09:
                    mids.append((t, w))
        if not mids:
            out.add((min(u, v), max(u, v)))
        else:
            mids.sort()
            chain = [u] + [w for _, w in mids] + [v]
            for a, b in zip(chain, chain[1:]):
                if a != b:
                    out.add((min(a, b), max(a, b)))
    return list(out)


def _point_in_poly_2d(px: float, py: float, poly: list[tuple[float, float]]) -> bool:
    inside = False
    n = len(poly)
    for i in range(n):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % n]
        if ((y1 > py) != (y2 > py)) and (px < (x2 - x1) * (py - y1) / (y2 - y1 + 1e-12) + x1):
            inside = not inside
    return inside


def _ear_clip_2d(pts2d: list[tuple[float, float]], cyc: list[int]) -> list[list[int]]:
    """Triangulate a simple 2D polygon (any winding) into triangles of vertex indices."""
    n = len(cyc)
    if n < 3:
        return []
    if n == 3:
        return [list(cyc)]
    area2 = sum(pts2d[i][0] * pts2d[(i + 1) % n][1] - pts2d[(i + 1) % n][0] * pts2d[i][1] for i in range(n))
    if abs(area2) < 1e-6:
        return []
    order = list(range(n))
    if area2 < 0:
        order.reverse()
    tris: list[list[int]] = []
    guard = 0
    while len(order) > 3 and guard < n * n:
        guard += 1
        m = len(order)
        clipped = False
        for i in range(m):
            ia, ib, ic = order[(i - 1) % m], order[i], order[(i + 1) % m]
            ax, ay = pts2d[ia]
            bx, by = pts2d[ib]
            cx, cy = pts2d[ic]
            cross = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
            if cross <= 1e-6:
                continue
            tri2d = [(ax, ay), (bx, by), (cx, cy)]
            if any(
                j not in (ia, ib, ic) and _point_in_poly_2d(pts2d[j][0], pts2d[j][1], tri2d)
                for j in order
            ):
                continue
            tris.append([cyc[ia], cyc[ib], cyc[ic]])
            order.pop(i)
            clipped = True
            break
        if not clipped:
            return []
    if len(order) == 3:
        tris.append([cyc[order[0]], cyc[order[1]], cyc[order[2]]])
    return tris


def find_faces(mesh: dict, hull_verts: list[tuple[float, float, float]] | None = None) -> list[tuple[list[int], tuple[float, float, float]]]:
    verts = mesh["verts"]
    n_verts = len(verts)
    test_verts = hull_verts if hull_verts is not None else verts
    sub_edges = subdivide_collinear_edges(verts, mesh["edges"])
    adj: dict[int, set[int]] = defaultdict(set)
    edge_set = set()
    for u, v in sub_edges:
        if 0 <= u < n_verts and 0 <= v < n_verts and u != v:
            adj[u].add(v)
            adj[v].add(u)
            edge_set.add((min(u, v), max(u, v)))

    # Find all simple cycles of length 3..8 (8-gons cover octagonal towers like S3 11-05)
    raw_cycles: dict[frozenset[int], list[int]] = {}

    def dfs(start: int, cur: int, path: list[int], max_len: int):
        if len(path) >= 3 and start in adj[cur]:
            key = frozenset(path)
            if key not in raw_cycles:
                raw_cycles[key] = list(path)
        if len(path) >= max_len:
            return
        for nxt in sorted(adj[cur]):
            if nxt > start and nxt not in path:
                path.append(nxt)
                dfs(start, nxt, path, max_len)
                path.pop()

    for s in range(n_verts):
        dfs(s, s, [s], 8)

    # Sort smallest cycles first so triangles take priority over composite quads
    candidates = sorted(raw_cycles.values(), key=len)

    centroid = (
        sum(v[0] for v in verts) / n_verts,
        sum(v[1] for v in verts) / n_verts,
        sum(v[2] for v in verts) / n_verts,
    )

    accepted: list[tuple[list[int], tuple[float, float, float]]] = []
    accepted_sets: list[set[int]] = []
    edge_use: dict[tuple[int, int], int] = defaultdict(int)
    oriented_edges: dict[tuple[int, int], int] = defaultdict(int)

    def try_accept(cyc: list[int], allow_cut: bool) -> bool:
        cset = set(cyc)
        # Reject if cycle has an internal chord in edge_set
        for i in range(len(cyc)):
            for j in range(i + 2, len(cyc)):
                if i == 0 and j == len(cyc) - 1:
                    continue
                u, v = cyc[i], cyc[j]
                if (min(u, v), max(u, v)) in edge_set:
                    return False

        # Reject if a smaller accepted face shares >= 3 vertices with this cycle
        if any(len(cset & s) >= 3 for s in accepted_sets):
            return False

        # Enforce edge-manifold cap: ground edges (y==0) allow up to 4 faces; elevated edges allow 2
        cyc_edges = [
            (min(cyc[i], cyc[(i + 1) % len(cyc)]), max(cyc[i], cyc[(i + 1) % len(cyc)]))
            for i in range(len(cyc))
        ]
        if any(
            edge_use[e] >= (4 if verts[e[0]][1] == 0 and verts[e[1]][1] == 0 else 2)
            for e in cyc_edges
        ):
            return False

        ok, normal = is_coplanar_convex(verts, cyc)
        if not ok:
            return False

        # 3D half-space outer-face test against all mesh vertices
        p0 = verts[cyc[0]]
        dots = [vec_dot(vec_sub(v, p0), normal) for v in test_verts]
        mn, mx = min(dots), max(dots)
        if mx <= 1.5:
            pass  # normal points outward
        elif mn >= -1.5:
            cyc = list(reversed(cyc))
            normal = (-normal[0], -normal[1], -normal[2])
        else:
            if not allow_cut:
                return False
            # Check directed half-edge consistency against already accepted faces
            same_dir = 0
            opp_dir = 0
            for i in range(len(cyc)):
                u, v = cyc[i], cyc[(i + 1) % len(cyc)]
                if oriented_edges.get((u, v), 0) > 0:
                    same_dir += 1
                if oriented_edges.get((v, u), 0) > 0:
                    opp_dir += 1
            if same_dir > 0 and opp_dir > 0:
                return False
            if same_dir > 0:
                cyc = list(reversed(cyc))
                normal = (-normal[0], -normal[1], -normal[2])
            elif opp_dir == 0:
                fc = (
                    sum(verts[i][0] for i in cyc) / len(cyc),
                    sum(verts[i][1] for i in cyc) / len(cyc),
                    sum(verts[i][2] for i in cyc) / len(cyc),
                )
                if vec_dot(normal, vec_sub(fc, centroid)) < 0:
                    cyc = list(reversed(cyc))
                    normal = (-normal[0], -normal[1], -normal[2])

        # Enforce upward-outward normal on sloped faces touching ground (y==0)
        ys_cyc = [verts[i][1] for i in cyc]
        if min(ys_cyc) == 0 and max(ys_cyc) > 0 and abs(normal[1]) > 0.02 and normal[1] < 0:
            cyc = list(reversed(cyc))
            normal = (-normal[0], -normal[1], -normal[2])

        accepted.append((cyc, normal))
        accepted_sets.append(cset)
        for e in cyc_edges:
            edge_use[e] += 1
        for i in range(len(cyc)):
            oriented_edges[(cyc[i], cyc[(i + 1) % len(cyc)])] += 1
        return True

    # Pass 0: strict convex-hull outer faces
    for cyc in candidates:
        try_accept(cyc, allow_cut=False)

    # Pass 1: recover concave body/wall faces iteratively using half-edge coherence
    for _ in range(3):
        added = False
        for cyc in candidates:
            if try_accept(cyc, allow_cut=True):
                added = True
        if not added:
            break

    # Pass 2: recover concave planar loops (e.g. arch facades) on axis-aligned planes and ear-clip
    uncov = [e for e in edge_set if edge_use[e] == 0]
    if len(uncov) >= 3:
        for axis in (0, 1, 2):
            planes: dict[float, list[tuple[int, int]]] = defaultdict(list)
            for u, v in edge_set:
                if abs(verts[u][axis] - verts[v][axis]) < 0.05:
                    planes[round(verts[u][axis], 1)].append((u, v))
            ax_u, ax_v = (1, 2) if axis == 0 else ((0, 2) if axis == 1 else (0, 1))
            for _, p_edges in planes.items():
                if len(p_edges) < 5:
                    continue
                if not any(edge_use[e] == 0 for e in p_edges):
                    continue
                padj: dict[int, list[int]] = defaultdict(list)
                for u, v in p_edges:
                    padj[u].append(v)
                    padj[v].append(u)
                # Trace simple planar loops of length 5..18 starting from uncovered edges
                plane_loops: dict[frozenset[int], list[int]] = {}
                for eu, ev in p_edges:
                    if edge_use[(eu, ev)] > 0:
                        continue
                    def pdfs(cur: int, path: list[int], target: int):
                        if len(path) >= 5 and target in padj[cur]:
                            key = frozenset(path)
                            if key not in plane_loops:
                                plane_loops[key] = list(path)
                            return
                        if len(path) >= 18:
                            return
                        for nxt in padj[cur]:
                            if nxt not in path and nxt != target:
                                path.append(nxt)
                                pdfs(nxt, path, target)
                                path.pop()
                    pdfs(ev, [eu, ev], eu)
                for cyc in sorted(plane_loops.values(), key=len):
                    c_edges = [
                        (min(cyc[i], cyc[(i + 1) % len(cyc)]), max(cyc[i], cyc[(i + 1) % len(cyc)]))
                        for i in range(len(cyc))
                    ]
                    if sum(1 for e in c_edges if edge_use[e] == 0) < 3:
                        continue
                    if any(edge_use[e] >= (4 if verts[e[0]][1] == 0 and verts[e[1]][1] == 0 else 2) for e in c_edges):
                        continue
                    pts2d = [(verts[i][ax_u], verts[i][ax_v]) for i in cyc]
                    tris = _ear_clip_2d(pts2d, cyc)
                    if not tris:
                        continue
                    # Compute plane normal from first valid triangle and orient outward
                    normal = vec_norm(vec_cross(
                        vec_sub(verts[tris[0][1]], verts[tris[0][0]]),
                        vec_sub(verts[tris[0][2]], verts[tris[0][0]]),
                    ))
                    fc = (
                        sum(verts[i][0] for i in cyc) / len(cyc),
                        sum(verts[i][1] for i in cyc) / len(cyc),
                        sum(verts[i][2] for i in cyc) / len(cyc),
                    )
                    flip = vec_dot(normal, vec_sub(fc, centroid)) < 0
                    if axis == 1 and normal[1] < 0:
                        flip = True
                    if flip:
                        normal = (-normal[0], -normal[1], -normal[2])
                    for tri in tris:
                        tn = vec_cross(
                            vec_sub(verts[tri[1]], verts[tri[0]]),
                            vec_sub(verts[tri[2]], verts[tri[0]]),
                        )
                        if vec_dot(tn, normal) < 0:
                            tri = [tri[0], tri[2], tri[1]]
                        accepted.append((tri, normal))
                    for e in c_edges:
                        edge_use[e] += 1

    return accepted


def choose_color(slot: int, normal: tuple[float, float, float]) -> int:
    # Light from upper-front-left
    light = vec_norm((-0.6, 0.4, -0.7))
    d = vec_dot(normal, light)
    # Use steel shades (5,6,7) for craft/ships, tan shades (2,3,4) for other objects
    if 1 <= slot <= 30:
        if d > 0.25:
            return 5
        elif d > -0.20:
            return 6
        else:
            return 7
    else:
        if d > 0.25:
            return 2
        elif d > -0.20:
            return 3
        else:
            return 4


def choose_struct_color(sid: int, normal: tuple[float, float, float]) -> int:
    light = vec_norm((-0.6, 0.4, -0.7))
    d = vec_dot(normal, light)
    # Vary palette family by sid so neighbouring buildings have distinct tan / steel / red-brown tones
    fam = sid % 3
    if normal[1] > 0.45:
        return 5 if fam == 1 else 2  # roofs/top faces
    if fam == 0:
        return 2 if d > 0.25 else (3 if d > -0.20 else 4)
    elif fam == 1:
        return 5 if d > 0.25 else (6 if d > -0.20 else 7)
    else:
        return 12 if d > 0.0 else 13


def orient_upward(verts: list, cyc: list[int]) -> list[int]:
    e1 = vec_sub(verts[cyc[1]], verts[cyc[0]])
    e2 = vec_sub(verts[cyc[2]], verts[cyc[1]])
    n = vec_cross(e1, e2)
    return list(reversed(cyc)) if n[1] < 0 else cyc


def polygonize_road(s: dict) -> list[tuple[list[int], int]]:
    """Generate filled asphalt quads (color 1) for pure road tiles (col==255, n_verts<=12)."""
    verts = s["verts"]
    n_v = s["n_verts"]
    if n_v == 4:
        quads = [[0, 1, 3, 2]]
    elif n_v == 6:
        quads = [[0, 1, 4, 3], [1, 2, 5, 4]]
    elif n_v == 9:
        quads = [[0, 1, 4, 3], [1, 2, 6, 5], [1, 5, 4], [4, 5, 8, 7]]
    elif n_v == 12:
        quads = [[0, 1, 5, 4], [2, 3, 7, 6], [8, 9, 2, 1], [5, 6, 11, 10], [1, 2, 6, 5]]
    else:
        return []
    return [(orient_upward(verts, q), 0x41) for q in quads]


def extract_road_quads(s: dict) -> list[tuple[list[int], int]]:
    """Pair parallel y=0 black edges into filled asphalt quads (0x81 = dashed) + junctions (1)."""
    verts = s["verts"]
    limit = min(s["n_verts"], 60)
    col = s["color"]
    raw_edges = s["edges"] if col == 255 else s["edges"][(col // 4) + 1 :]

    black_edges: list[tuple[int, int]] = []
    for u_raw, v_raw in raw_edges:
        u, v = u_raw // 4, v_raw // 4
        if 0 <= u < limit and 0 <= v < limit and u != v:
            if verts[u][1] == 0 and verts[v][1] == 0:
                black_edges.append((u, v))

    if len(black_edges) < 2:
        return []

    used_edges = set()
    road_quads: list[tuple[list[int], int]] = []
    road_verts: set[int] = set()

    for i in range(len(black_edges)):
        if i in used_edges:
            continue
        u1, v1 = black_edges[i]
        d1x = verts[v1][0] - verts[u1][0]
        d1z = verts[v1][2] - verts[u1][2]
        len1 = math.hypot(d1x, d1z)
        if len1 < 6.0:
            continue
        ux, uz = d1x / len1, d1z / len1

        best_j = -1
        best_swap = False
        best_score = 1e9
        for j in range(i + 1, len(black_edges)):
            if j in used_edges:
                continue
            u2, v2 = black_edges[j]
            if len({u1, v1, u2, v2}) < 4:
                continue
            d2x = verts[v2][0] - verts[u2][0]
            d2z = verts[v2][2] - verts[u2][2]
            len2 = math.hypot(d2x, d2z)
            if len2 < 6.0:
                continue
            # Parallel check
            if abs(d1x * d2z - d1z * d2x) > 1e-3 * len1 * len2:
                continue
            # Align direction
            swap = (d1x * d2x + d1z * d2z) < 0
            au2, av2 = (v2, u2) if swap else (u2, v2)
            # Perpendicular distance between lines
            rx = verts[au2][0] - verts[u1][0]
            rz = verts[au2][2] - verts[u1][2]
            perp = abs(rx * uz - rz * ux)
            if not (1.5 <= perp <= 4.5):
                continue
            # Endpoint projections along road direction must match within 6.0 units
            proj_u = abs(rx * ux + rz * uz)
            vx = verts[av2][0] - verts[v1][0]
            vz = verts[av2][2] - verts[v1][2]
            proj_v = abs(vx * ux + vz * uz)
            if proj_u <= 6.0 and proj_v <= 6.0:
                score = proj_u + proj_v + abs(perp - 2.0)
                if score < best_score:
                    best_score = score
                    best_j = j
                    best_swap = swap

        if best_j >= 0:
            used_edges.add(i)
            used_edges.add(best_j)
            u2, v2 = black_edges[best_j]
            if best_swap:
                u2, v2 = v2, u2
            quad = orient_upward(verts, [u1, v1, v2, u2])
            road_quads.append((quad, 0xC1))  # 0x80=dashed + 0x40=2-sided + color 1
            road_verts.update(quad)

    # Fallback for split/asymmetric axis-aligned roads (e.g. one full edge + one split side)
    rem_edges = [black_edges[i] for i in range(len(black_edges)) if i not in used_edges]
    for axis, cross_axis in ((0, 2), (2, 0)):  # 0=N-S (x=127/129), 2=E-W (z=127/129)
        side_a = [v for u, v in rem_edges if verts[u][axis] == 127.0 and verts[v][axis] == 127.0 for v in (u, v)]
        side_b = [v for u, v in rem_edges if verts[u][axis] == 129.0 and verts[v][axis] == 129.0 for v in (u, v)]
        if side_a and side_b:
            span_a = max(verts[v][cross_axis] for v in side_a) - min(verts[v][cross_axis] for v in side_a)
            span_b = max(verts[v][cross_axis] for v in side_b) - min(verts[v][cross_axis] for v in side_b)
            if span_a >= 50.0 and span_b >= 50.0:
                u_min = min(side_a, key=lambda v: verts[v][cross_axis])
                u_max = max(side_a, key=lambda v: verts[v][cross_axis])
                v_min = min(side_b, key=lambda v: verts[v][cross_axis])
                v_max = max(side_b, key=lambda v: verts[v][cross_axis])
                quad = orient_upward(verts, [u_min, u_max, v_max, v_min])
                road_quads.append((quad, 0xC1))
                road_verts.update(quad)

    # Central junction polygon if 3 or 4 road vertices cluster around sector center (126..130)
    junc = [v for v in road_verts if 126.0 <= verts[v][0] <= 130.0 and 126.0 <= verts[v][2] <= 130.0]
    if len(junc) in (3, 4):
        cx = sum(verts[v][0] for v in junc) / len(junc)
        cz = sum(verts[v][2] for v in junc) / len(junc)
        junc.sort(key=lambda v: math.atan2(verts[v][2] - cz, verts[v][0] - cx))
        road_quads.append((orient_upward(verts, junc), 0x41))

    return road_quads


def polygonize_structure(s: dict, sid: int) -> list[tuple[list[int], int]]:
    road_faces = extract_road_quads(s)
    if s["color"] == 255:
        if road_faces:
            return road_faces
        if s["n_verts"] <= 12:
            return polygonize_road(s)
        return []
    verts = s["verts"]
    n_verts = s["n_verts"]
    if len({v[1] for v in verts}) <= 1 and verts[0][1] == 0:
        return road_faces

    # Explicit Suspension Bridge mesh (0x0c10 in E3/S3): ground roads + elevated deck + steel suspension webs
    if n_verts == 30 and s["n_edges"] == 34 and s["color"] == 68:
        return road_faces + [
            ([0, 1, 6, 7], 0x41),     # north ramp deck (double-sided asphalt)
            ([1, 2, 5, 6], 0x41),     # central elevated deck
            ([2, 3, 4, 5], 0x41),     # south ramp deck
            ([0, 1, 15], 0x45),       # W-N outer suspension web (bright steel)
            ([2, 3, 14], 0x45),       # W-S outer suspension web
            ([6, 7, 12], 0x45),       # E-N outer suspension web
            ([4, 5, 13], 0x45),       # E-S outer suspension web
            ([1, 15, 16], 0x46),      # W-N inner suspension web (mid steel)
            ([2, 14, 17], 0x46),      # W-S inner suspension web
            ([6, 12, 18], 0x46),      # E-N inner suspension web
            ([5, 13, 19], 0x46),      # E-S inner suspension web
        ]

    # Filter building edges (0 .. col//4) to (u//4, v//4) within [0, min(n_verts, 60))
    limit = min(n_verts, 60)
    b_edge_cnt = (s["color"] // 4) + 1
    adj: dict[int, set[int]] = defaultdict(set)
    edges = []
    for u_raw, v_raw in s["edges"][:b_edge_cnt]:
        u, v = u_raw // 4, v_raw // 4
        if 0 <= u < limit and 0 <= v < limit and u != v:
            adj[u].add(v)
            adj[v].add(u)
            edges.append((u, v))

    if not edges:
        return road_faces

    # Connected components
    visited = set()
    all_faces: list[tuple[list[int], int]] = []
    for start in range(limit):
        if start in visited or start not in adj:
            continue
        comp = []
        stack = [start]
        visited.add(start)
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for nxt in adj[cur]:
                if nxt not in visited:
                    visited.add(nxt)
                    stack.append(nxt)
        if len(comp) < 3:
            continue
        if all(verts[i][1] == 0 for i in comp):
            continue

        # Remap component vertices to 0..k-1 for find_faces()
        comp.sort()
        remap = {v: idx for idx, v in enumerate(comp)}
        comp_verts = [verts[v] for v in comp]
        comp_edges = [(remap[u], remap[v]) for u, v in edges if u in remap and v in remap]
        is_2d_blade = (
            len({v[0] for v in comp_verts}) <= 1
            or len({v[2] for v in comp_verts}) <= 1
        )
        sub_mesh = {"verts": comp_verts, "edges": comp_edges}
        faces = find_faces(sub_mesh, hull_verts=verts[:limit])
        for cyc, n in faces:
            orig_cyc = [comp[i] for i in cyc]
            col = choose_struct_color(sid, n)
            if is_2d_blade:
                col |= 0x40
            all_faces.append((orig_cyc, col))

    if 1 <= len(all_faces) <= 2:
        all_faces = [(cyc, col | 0x40) for cyc, col in all_faces]

    # Open-wireframe fallback for skeletal sculptures (e.g. AIRPORT sign, lattice towers, starburst)
    # Must return [] (not road_faces) so hook_struct_draw falls back to .s_fallback_wire!
    if len(edges) >= 10:
        if not all_faces:
            return []
        b_set = {(min(u, v), max(u, v)) for u, v in subdivide_collinear_edges(verts[:limit], edges)}
        c_set = set()
        for cyc, _ in all_faces:
            for i in range(len(cyc)):
                u, v = cyc[i], cyc[(i + 1) % len(cyc)]
                c_set.add((min(u, v), max(u, v)))
        if len(b_set & c_set) / max(1, len(b_set)) < 0.55:
            return []

    return road_faces + all_faces


def generate_structs(e3: bytes, s3: bytes) -> None:
    print(f"E3 $58204={e3[4:6].hex()}, S3 $58204={s3[4:6].hex()}")
    unique_meshes: dict[tuple, str] = {}
    mesh_order: list[tuple[str, list[tuple[list[int], int]]]] = []
    ptrs: dict[str, list[str]] = {}

    for tag, data in [("e3", e3), ("s3", s3)]:
        offs = [struct.unpack_from(">H", data, 0x400 + i * 2)[0] for i in range(256)]
        tag_ptrs = []
        solid_cnt = 0
        face_cnt = 0
        for sid in range(256):
            off = offs[sid]
            if off == 0:
                faces = []
            else:
                s = parse_structure(data, off)
                faces = polygonize_structure(s, sid)
            if faces:
                solid_cnt += 1
                face_cnt += len(faces)
            key = tuple((tuple(c), col) for c, col in faces)
            if key not in unique_meshes:
                lbl = f"smesh_{len(unique_meshes):03d}"
                unique_meshes[key] = lbl
                mesh_order.append((lbl, faces))
            tag_ptrs.append(unique_meshes[key])
            if tag == "e3" and sid == 124:
                print(f"  E3 sid=124 (07-08 pyramid): {len(faces)} faces")
            if tag == "e3" and sid == 150:
                print(f"  E3 sid=150 (09-06 spires): {len(faces)} faces")
        ptrs[tag] = tag_ptrs
        print(f"Structures ({tag.upper()}): {face_cnt} faces across {solid_cnt}/256 slots")

    # Global building edge coverage audit on E3 unique structures
    seen_offs = set()
    tot_be = 0
    cov_be = 0
    e3_offs = [struct.unpack_from(">H", e3, 0x400 + i * 2)[0] for i in range(256)]
    for sid, off in enumerate(e3_offs):
        if off == 0 or off in seen_offs:
            continue
        seen_offs.add(off)
        st = parse_structure(e3, off)
        if st["color"] == 255:
            continue
        faces = polygonize_structure(st, sid)
        b_cnt = (st["color"] // 4) + 1
        lim = min(st["n_verts"], 60)
        sub_be = subdivide_collinear_edges(
            st["verts"][:lim],
            [(u // 4, v // 4) for u, v in st["edges"][:b_cnt] if u // 4 < lim and v // 4 < lim and u // 4 != v // 4],
        )
        b_set = {(min(u, v), max(u, v)) for u, v in sub_be}
        c_set = set()
        for cyc, col in faces:
            if (col & 0x3F) == 1:
                continue
            for i in range(len(cyc)):
                u, v = cyc[i], cyc[(i + 1) % len(cyc)]
                c_set.add((min(u, v), max(u, v)))
        tot_be += len(b_set)
        cov_be += len(b_set & c_set)
    print(f"Global E3 building edge coverage: {cov_be}/{tot_be} ({100.0 * cov_be / tot_be:.1f}%)")

    lines = [
        "; Auto-generated by tools/gen_polys.py — do not edit by hand",
        "    even",
        "struct_ptrs_e3:",
    ]
    for lbl in ptrs["e3"]:
        lines.append(f"    dc.l    {lbl}")
    lines.append("struct_ptrs_s3:")
    for lbl in ptrs["s3"]:
        lines.append(f"    dc.l    {lbl}")
    lines.append("")
    for lbl, faces in mesh_order:
        lines.append(f"{lbl}:")
        lines.append(f"    dc.w    {len(faces)}")
        for cyc, col in faces:
            v_list = list(reversed(cyc)) if not (col & 0x40) else cyc
            v_str = ",".join(str(v) for v in v_list)
            lines.append(f"    dc.b    {len(cyc)},{col},{v_str}")
        lines.append("    even")

    OUT_STRUCT_INC.write_text("\n".join(lines) + "\n")
    print(f"Wrote {OUT_STRUCT_INC} ({len(mesh_order)} unique meshes)")


def main() -> None:
    e3 = (EXTRACTED_DIR / "E3").read_bytes()
    s3 = (EXTRACTED_DIR / "S3").read_bytes()
    obj_base = 0x5E00
    if e3[obj_base : obj_base + 0x1000] != s3[obj_base : obj_base + 0x1000]:
        print("Note: E3 and S3 $5e000 differ slightly; generating from E3.")

    slot_offs = [struct.unpack_from(">H", e3, obj_base + i * 2)[0] for i in range(64)]
    uniq_offs = sorted(set(slot_offs))

    mesh_faces: dict[int, list[tuple[list[int], int]]] = {}
    solid_meshes = 0
    total_faces = 0

    for off in uniq_offs:
        mesh = parse_object(e3, obj_base, off)
        rep_slot = slot_offs.index(off)
        if off == 0x0080:
            # Dominion Dart: explicit 7 outward-wound faces with strong wing/fin contrast
            mesh_faces[off] = [
                ([5, 1, 0], 4),       # bottom belly (-Y)
                ([0, 2, 5], 2),       # left upper wing (+Y)
                ([5, 3, 1], 2),       # right upper wing (+Y)
                ([2, 4, 5], 5),       # left dorsal tail fin (steel bright)
                ([5, 4, 3], 7),       # right dorsal tail fin (steel dark)
                ([0, 1, 3, 2], 4),    # rear tail lower (+Z)
                ([2, 3, 4], 6),       # rear tail fin (+Z)
            ]
            solid_meshes += 1
            total_faces += 7
            continue
        elif off == 0x021c:
            # Winged craft ("angel"): head (steel), 3-sided prism body (tan), 3 double-sided fins (steel)
            mesh_faces[off] = [
                ([0, 1, 2], 5),         # head top (+Y)
                ([3, 4, 1, 0], 6),      # head front
                ([4, 5, 2, 1], 7),      # head right
                ([5, 3, 0, 2], 5),      # head left
                ([6, 7, 8], 2),         # body top (+Y)
                ([13, 15, 14], 4),      # body bottom (-Y)
                ([14, 15, 7, 6], 2),    # body front (+Z)
                ([15, 13, 8, 7], 4),    # body right (+X,-Z)
                ([13, 14, 6, 8], 3),    # body left (-X,-Z)
                ([11, 6, 9], 0x45),     # left wing (double-sided bright steel)
                ([10, 7, 12], 0x46),    # right wing (double-sided mid steel)
                ([18, 17, 16], 0x47),   # rear tail fin (double-sided dark steel)
            ]
            solid_meshes += 1
            total_faces += 12
            continue
        elif off == 0x0886:
            # Medical Kit: white box (5,6,7) + bright red cross (12) on front face (-Z)
            mesh_faces[off] = [
                ([4, 5, 6, 7], 5),      # top (+Y)
                ([4, 7, 3, 0], 5),      # front (-Z)
                ([5, 4, 0, 1], 6),      # left (-X)
                ([7, 6, 2, 3], 7),      # right (+X)
                ([6, 5, 1, 2], 6),      # back (+Z)
                ([2, 1, 0, 3], 7),      # bottom (-Y)
                ([11, 16, 17, 10], 12), # red cross horiz (-Z)
                ([13, 14, 19, 8], 12),  # red cross vert (-Z)
            ]
            solid_meshes += 1
            total_faces += 8
            continue
        else:
            # Keep pure 2D flat objects (e.g. slot 48 spiderweb, zs==1) in original wireframe
            verts = mesh["verts"]
            if (
                len({v[0] for v in verts}) <= 1
                or len({v[1] for v in verts}) <= 1
                or len({v[2] for v in verts}) <= 1
            ):
                mesh_faces[off] = []
                continue
            faces = find_faces(mesh)
        if len(faces) >= 3:
            mesh_faces[off] = [(cyc, choose_color(rep_slot, n)) for cyc, n in faces]
            solid_meshes += 1
            total_faces += len(faces)
        else:
            mesh_faces[off] = []

    print(f"Generated {total_faces} faces across {solid_meshes}/{len(uniq_offs)} unique meshes.")

    # All slots (0..63) share the same handedness in E1 ($43df0..$43e90); reverse winding
    # for all slots to match the 68k screen-space backface cull (ble.s).
    needed_variants: dict[tuple[int, bool], str] = {}
    slot_labels: list[str] = []
    for slot in range(64):
        off = slot_offs[slot]
        refl = True
        key = (off, refl)
        if key not in needed_variants:
            suffix = "_r" if refl else ""
            needed_variants[key] = f"obj_mesh_{off:04x}{suffix}"
        slot_labels.append(needed_variants[key])

    lines = [
        "; Auto-generated by tools/gen_polys.py — do not edit by hand",
        "    even",
        "obj_poly_ptrs:",
    ]
    for lbl in slot_labels:
        lines.append(f"    dc.l    {lbl}")
    lines.append("")
    for (off, refl), lbl in sorted(needed_variants.items()):
        faces = mesh_faces[off]
        lines.append(f"{lbl}:")
        lines.append(f"    dc.w    {len(faces)}")
        for cyc, col in faces:
            out_cyc = list(reversed(cyc)) if refl else cyc
            v_str = ",".join(str(v) for v in out_cyc)
            lines.append(f"    dc.b    {len(out_cyc)},{col},{v_str}")
        lines.append("    even")

    OUT_INC.write_text("\n".join(lines) + "\n")
    print(f"Wrote {OUT_INC}")
    generate_structs(e3, s3)


if __name__ == "__main__":
    main()
