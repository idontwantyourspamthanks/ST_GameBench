#!/usr/bin/env python3
"""Render side-by-side Wireframe vs Filled contact sheets for every unique structure in E3 and S3."""
from __future__ import annotations

import math
import struct
import sys
from collections import Counter
from pathlib import Path
from PIL import Image, ImageDraw

GAME_DIR = Path(__file__).resolve().parent.parent
EXTRACTED_DIR = GAME_DIR / "work" / "extracted"
AUDIT_DIR = GAME_DIR / "work" / "audit"

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gen_polys  # noqa: E402

# vp_pal from patches/merc_enh.s ($0RGB -> RGB)
VP_PAL_ST = [
    0x000, 0x222, 0x653, 0x432,
    0x321, 0x567, 0x346, 0x235,
    0x777, 0x357, 0x040, 0x000,
    0x621, 0x410, 0x740, 0x151,
]
VP_PAL = [(((w >> 8) & 7) * 36, ((w >> 4) & 7) * 36, (w & 7) * 36) for w in VP_PAL_ST]


def rot_point(
    pt: tuple[float, float, float],
    center: tuple[float, float, float],
    yaw_deg: float,
    pitch_deg: float,
    dist: float,
) -> tuple[float, float, float]:
    """Rotate world point around center into camera space (+Z forward, +Y up, +X right-to-left)."""
    dx = pt[0] - center[0]
    dy = pt[1] - center[1]
    dz = pt[2] - center[2]
    cy, sy = math.cos(math.radians(yaw_deg)), math.sin(math.radians(yaw_deg))
    cp, sp = math.cos(math.radians(pitch_deg)), math.sin(math.radians(pitch_deg))
    # Yaw around Y
    x1 = dx * cy - dz * sy
    z1 = dx * sy + dz * cy
    y1 = dy
    # Pitch around X (negative pitch looks down from above)
    y2 = y1 * cp - z1 * sp
    z2 = y1 * sp + z1 * cp + dist
    return (x1, y2, z2)


def project_pt(p: tuple[float, float, float], tw: int, th: int, focal: float) -> tuple[float, float]:
    """Match merc_enh.s: screen_x = tw/2 - (x*focal)/z, screen_y = th/2 - (y*focal)/z."""
    z = max(1.0, p[2])
    sx = (p[0] * focal) / z
    sy = (p[1] * focal) / z
    return (tw * 0.5 - sx, th * 0.52 - sy)


def render_tile(
    st: dict,
    faces: list[tuple[list[int], int]],
    yaw_deg: float,
    pitch_deg: float,
    filled: bool,
    tw: int = 152,
    th: int = 104,
) -> Image.Image:
    """Render one wireframe or filled tile of structure `st`."""
    bg = (0, 144, 0) if not filled else (0, 144, 0)
    img = Image.new("RGB", (tw, th), bg)
    draw = ImageDraw.Draw(img)

    verts = st["verts"]
    bc = (st["color"] // 4) + 1 if st["color"] != 255 else st["n_edges"]
    lim = min(st["n_verts"], 60)
    b_edges = [
        (u // 4, v // 4)
        for u, v in st["edges"][:bc]
        if u // 4 < lim and v // 4 < lim and u // 4 != v // 4
    ]
    used_verts = {v for e in b_edges for v in e if verts[v][1] > 0}
    if not used_verts:
        used_verts = set(range(min(lim, len(verts))))
    xs = [verts[v][0] for v in used_verts]
    ys = [verts[v][1] for v in used_verts]
    zs = [verts[v][2] for v in used_verts]
    cx = (min(xs) + max(xs)) * 0.5
    cy = (min(ys) + max(ys)) * 0.5
    cz = (min(zs) + max(zs)) * 0.5
    rad = max(8.0, math.sqrt((max(xs) - min(xs)) ** 2 + (max(ys) - min(ys)) ** 2 + (max(zs) - min(zs)) ** 2) * 0.5)
    dist = rad * 2.4
    focal = min(tw, th) * 1.15

    cam_pts = [rot_point(v, (cx, cy, cz), yaw_deg, pitch_deg, dist) for v in verts]
    scr_pts = [project_pt(p, tw, th, focal) for p in cam_pts]

    if not filled or not faces:
        # Draw road edges in black (wireframe) or asphalt grey (filled fallback), building edges in white
        road_col = VP_PAL[1] if filled else (0, 0, 0)
        for idx, (u_raw, v_raw) in enumerate(st["edges"]):
            u, v = u_raw // 4, v_raw // 4
            if 0 <= u < len(scr_pts) and 0 <= v < len(scr_pts):
                col = (255, 255, 255) if idx < bc else road_col
                draw.line([scr_pts[u], scr_pts[v]], fill=col, width=1)
        return img

    # Filled mode: match merc_enh.s exact winding + ble.s backface cull, painter-sorted far-to-near
    poly_list: list[tuple[float, list[tuple[float, float]], tuple[int, int, int]]] = []
    for cyc, raw_col in faces:
        cidx = raw_col & 0x3F
        dbl = bool(raw_col & 0x40)
        # Match generate_structs(): reverse non-double-sided faces
        v_list = list(reversed(cyc)) if not dbl else cyc
        pts2 = [scr_pts[v] for v in v_list]
        if len(pts2) < 3:
            continue
        if not dbl:
            x0, y0 = pts2[0]
            x1, y1 = pts2[1]
            x2, y2 = pts2[2]
            cross = (x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0)
            if cross <= 0:
                continue
        avg_z = sum(cam_pts[v][2] for v in v_list) / len(v_list)
        if cidx == 1:
            avg_z += 1000.0  # ground roads always behind buildings
        poly_list.append((avg_z, pts2, VP_PAL[cidx]))

    poly_list.sort(key=lambda item: -item[0])
    for _, pts2, rgb in poly_list:
        draw.polygon(pts2, fill=rgb)
    return img


def audit_game(tag: str) -> list[dict]:
    data = (EXTRACTED_DIR / f"{tag.upper()}3").read_bytes()
    offs = [struct.unpack_from(">H", data, 0x400 + i * 2)[0] for i in range(256)]
    off_counts = Counter(o for o in offs if o != 0)
    seen: set[int] = set()
    records: list[dict] = []

    for sid in range(256):
        off = offs[sid]
        if off == 0 or off in seen:
            continue
        seen.add(off)
        st = gen_polys.parse_structure(data, off)
        if st["color"] == 255:
            continue
        faces = gen_polys.polygonize_structure(st, sid)
        bc = (st["color"] // 4) + 1
        lim = min(st["n_verts"], 60)
        b_edges = [
            (u // 4, v // 4)
            for u, v in st["edges"][:bc]
            if u // 4 < lim and v // 4 < lim and u // 4 != v // 4
        ]
        sub_e = gen_polys.subdivide_collinear_edges(st["verts"][:lim], b_edges)
        b_set = {(min(u, v), max(u, v)) for u, v in sub_e}
        c_set = set()
        b_faces = [f for f in faces if (f[1] & 0x3F) != 1]
        for cyc, _ in b_faces:
            for i in range(len(cyc)):
                u, v = cyc[i], cyc[(i + 1) % len(cyc)]
                c_set.add((min(u, v), max(u, v)))
        cov_cnt = len(b_set & c_set)
        tot_cnt = len(b_set)
        if tot_cnt == 0:
            continue
        records.append({
            "sid": sid,
            "loc": f"{sid & 15:02d}-{sid >> 4:02d}",
            "off": off,
            "count": off_counts[off],
            "st": st,
            "faces": faces,
            "b_faces": len(b_faces),
            "cov": cov_cnt,
            "tot": tot_cnt,
            "ratio": cov_cnt / tot_cnt,
        })
    return records


def save_sheets(records: list[dict], prefix: str, per_sheet: int = 8) -> list[Path]:
    AUDIT_DIR.mkdir(parents=True, exist_ok=True)
    tw, th = 152, 104
    pad_x, pad_y = 6, 18
    sheet_w = 4 * tw + 5 * pad_x
    saved: list[Path] = []

    for s_idx in range(0, len(records), per_sheet):
        batch = records[s_idx : s_idx + per_sheet]
        sheet_h = len(batch) * (th + pad_y) + 8
        canvas = Image.new("RGB", (sheet_w, sheet_h), (24, 24, 28))
        draw = ImageDraw.Draw(canvas)
        for r_idx, rec in enumerate(batch):
            y0 = 4 + r_idx * (th + pad_y)
            label = (
                f"{rec['loc']}  off=0x{rec['off']:04x}  x{rec['count']}  "
                f"cov={rec['cov']}/{rec['tot']} ({100*rec['ratio']:.0f}%)  b_faces={rec['b_faces']}"
            )
            draw.text((pad_x, y0 + 2), label, fill=(240, 240, 200))
            tiles = [
                render_tile(rec["st"], rec["faces"], 35.0, -28.0, False, tw, th),
                render_tile(rec["st"], rec["faces"], 35.0, -28.0, True, tw, th),
                render_tile(rec["st"], rec["faces"], 215.0, -28.0, False, tw, th),
                render_tile(rec["st"], rec["faces"], 215.0, -28.0, True, tw, th),
            ]
            for c_idx, tile in enumerate(tiles):
                canvas.paste(tile, (pad_x + c_idx * (tw + pad_x), y0 + 15))
        out_path = AUDIT_DIR / f"{prefix}_{s_idx // per_sheet + 1:02d}.png"
        canvas.save(out_path)
        saved.append(out_path)
    return saved


def main() -> None:
    for tag in ("e", "s"):
        recs = audit_game(tag)
        save_sheets(recs, f"{tag}3_sheet", per_sheet=8)
        outliers = sorted(recs, key=lambda r: (r["ratio"], -r["tot"]))[:16]
        save_sheets(outliers, f"outliers_{tag}3", per_sheet=16)
        print(f"=== {tag.upper()}3: {len(recs)} unique building structures ===")
        for r in outliers[:10]:
            print(
                f"  {r['loc']} (off=0x{r['off']:04x}, x{r['count']}): "
                f"cov={r['cov']}/{r['tot']} ({100*r['ratio']:.0f}%), b_faces={r['b_faces']}"
            )
    print(f"Saved contact sheets to {AUDIT_DIR}")


if __name__ == "__main__":
    main()
