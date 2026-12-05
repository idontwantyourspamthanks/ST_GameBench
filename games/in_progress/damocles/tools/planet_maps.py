#!/usr/bin/env python3
"""
Damocles (Mercenary II) — Repeatable Planet Road & Inter-Island Join Map Generator.

Parses celestial bodies, islands, roads, buildings, landmarks, and Transporters 0..9
from games/in_progress/damocles/work/ram_1mb.bin and renders:
  - Planet overview map (overview.png) showing island layout, bearings/distances,
    airports/spaceports, and Transporter 0..9 links
  - Per-island road & building maps (island_<iid>_<slug>.png) with N (+Z) up
  - Interactive HTML index per planet + master Gamma System index (--all)
"""

from __future__ import annotations

import argparse
import html
import math
import re
import struct
import sys
from dataclasses import dataclass, field
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

GAME_DIR = Path(__file__).resolve().parents[1]
RAM_DUMP = GAME_DIR / "work" / "ram_1mb.bin"
MAPS_DIR = GAME_DIR / "work" / "maps"


def _u16(buf: bytes, off: int) -> int:
    return struct.unpack_from(">H", buf, off)[0]


def _s16(buf: bytes, off: int) -> int:
    return struct.unpack_from(">h", buf, off)[0]


def _u32(buf: bytes, off: int) -> int:
    return struct.unpack_from(">I", buf, off)[0]


def _clean_ascii(raw: bytes) -> str:
    s = "".join(chr(b) if 32 <= b < 127 else " " for b in raw)
    return " ".join(s.split())


def _slug(s: str, fallback: str) -> str:
    out = re.sub(r"[^a-z0-9]+", "_", s.lower()).strip("_")
    return out if out else fallback


def _wrapped_delta(a: float, b: float, size: float = 4096.0) -> float:
    d = (b - a) % size
    if d > size / 2.0:
        d -= size
    return d


def _bearing_deg(dx: float, dz: float) -> tuple[float, str]:
    # Damocles world axes: +Z = North (0 deg), +X = East (90 deg), -Z = South (180 deg), -X = West (270 deg)
    ang = (math.degrees(math.atan2(dx, dz))) % 360.0
    dirs = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
    idx = int((ang + 22.5) // 45.0) & 7
    return ang, dirs[idx]


@dataclass
class RoadSeg:
    kind: str  # "EW" or "NS"
    fixed: int  # sy for EW, sx for NS
    start: int
    end: int


@dataclass
class BuildingRec:
    mesh_id: int
    sid: int
    sx: int
    sy: int
    flags: int
    extra: tuple[int, int, int]
    landmark: str
    transporter_id: int | None = None

    @property
    def is_port(self) -> bool:
        nm = self.landmark.upper()
        return any(k in nm for k in ("AIRPORT", "SPACEPORT", "HELIPORT", "FLYING"))


@dataclass
class TransporterRec:
    tid: int
    planet_byte: int
    iid: int
    gx: float
    gz: float
    sx: int
    sy: int


def _st_rgb(c: int) -> tuple[int, int, int]:
    return (((c >> 8) & 7) * 255 // 7, ((c >> 4) & 7) * 255 // 7, (c & 7) * 255 // 7)


def _blend(c1: tuple[int, int, int], c2: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    return tuple(int(c1[k] * t + c2[k] * (1.0 - t)) for k in range(3))  # type: ignore[return-value]


def _parse_island_shape(ram: bytes, rec_off: int, u4: int) -> tuple[list[tuple[int, int]], list[tuple[int, list[int]]]]:
    q = rec_off + u4
    verts: list[tuple[int, int]] = []
    while True:
        vx = _s16(ram, q)
        if vx == -32768:
            q += 2
            break
        vz = _s16(ram, q + 2)
        verts.append((vx, vz))
        q += 4
        if len(verts) > 256:
            break
    polys: list[tuple[int, list[int]]] = []
    while True:
        pcol = _u16(ram, q)
        if pcol == 0:
            break
        q += 2
        idxs: list[int] = []
        while ram[q] != 0:
            vi = (ram[q] // 4) - 1
            if 0 <= vi < len(verts):
                idxs.append(vi)
            q += 1
        q += 1  # skip 0 terminator (no alignment padding between polygons)
        if len(idxs) >= 3:
            polys.append((pcol, idxs))
        if len(polys) > 64:
            break
    return verts, polys


@dataclass
class IslandRec:
    iid: int
    name: str
    x0: int
    z0: int
    terrain_color: int
    w: int
    h: int
    roads: list[RoadSeg]
    buildings: list[BuildingRec]
    landmarks: dict[int, str]
    verts: list[tuple[int, int]] = field(default_factory=list)
    polys: list[tuple[int, list[int]]] = field(default_factory=list)
    transporters: list[TransporterRec] = field(default_factory=list)


@dataclass
class PlanetRec:
    pid: int
    name: str
    islands: list[IslandRec]
    placeholder_count: int


def parse_gamma_system(ram: bytes) -> tuple[list[PlanetRec], list[TransporterRec]]:
    a2 = _u32(ram, 0x4BD1E)
    tbl_base = 0x1E000 + _u16(ram, 0x1E64C)

    # Parse Transporters 0..9
    transporters: list[TransporterRec] = []
    tp_by_iid_sid: dict[tuple[int, int], TransporterRec] = {}
    for k in range(10):
        off4 = (64 + k) * 4
        pbyte = ram[0x6FA8 + off4]
        tiid = ram[0x6FA9 + off4]
        gx = _u32(ram, 0x63A8 + off4) / 65536.0
        gz = _u32(ram, 0x6BA8 + off4) / 65536.0
        sx = int(gx) & 15
        sy = int(gz) & 15
        tp = TransporterRec(tid=k, planet_byte=pbyte, iid=tiid, gx=gx, gz=gz, sx=sx, sy=sy)
        transporters.append(tp)
        tp_by_iid_sid[(tiid, sx | (sy << 4))] = tp

    planets: list[PlanetRec] = []
    for i in range(32):
        raw_nm = ram[0x81DC + i * 8 : 0x81DC + i * 8 + 8]
        if not raw_nm or not (32 <= raw_nm[0] < 127):
            continue
        pname = _clean_ascii(raw_nm)
        if not pname:
            continue

        p = a2 + _u16(ram, a2 + i * 2)
        islands: list[IslandRec] = []
        placeholders = 0
        while True:
            x0 = _s16(ram, p)
            if x0 == -32768:
                break
            z0 = _s16(ram, p + 2)
            u4 = _u16(ram, p + 4)
            iid = _u16(ram, p + 6)
            tcol = _u16(ram, p + 8)
            verts, polys = _parse_island_shape(ram, p, u4)
            p += 10
            if iid == 0:
                placeholders += 1
                continue

            rec = tbl_base + _u16(ram, tbl_base + iid * 2)
            rw = ram[rec]
            rh = ram[rec + 1]
            w = rw if 1 <= rw <= 16 else 16
            h = rh if 1 <= rh <= 16 else 16

            q = rec + 2
            roads: list[RoadSeg] = []
            while ram[q] != 0:
                b0, b1, b2 = ram[q], ram[q + 1], ram[q + 2]
                q += 3
                if b0 < 0x80:
                    sy = (b0 - 1) & 15
                    s, e = min(b1 & 15, b2 & 15), max(b1 & 15, b2 & 15)
                    roads.append(RoadSeg("EW", sy, s, e))
                else:
                    sx = ((~b0) & 0xFF) & 15
                    s, e = min(b1 & 15, b2 & 15), max(b1 & 15, b2 & 15)
                    roads.append(RoadSeg("NS", sx, s, e))
            q += 1 + 8  # skip 0 terminator + 8 misc bytes

            raw_bldgs: list[tuple[int, int, int, tuple[int, int, int]]] = []
            while ram[q] != 0xFF:
                mid = ram[q]
                sid = ram[q + 1]
                flg = ram[q + 2]
                q += 3
                ext = (0, 0, 0)
                if flg != 0:
                    ext = (ram[q], ram[q + 1], ram[q + 2])
                    q += 3
                raw_bldgs.append((mid, sid, flg, ext))
            q += 1  # skip $ff

            iname = _clean_ascii(ram[q : q + 20]) or f"ISLAND #{iid}"
            lp = q + 20
            landmarks: dict[int, str] = {}
            while ram[lp] != 0:
                lsid = ram[lp]
                lname = _clean_ascii(ram[lp + 1 : lp + 21])
                if lname:
                    landmarks[lsid] = lname
                lp += 21

            bldgs: list[BuildingRec] = []
            for mid, sid, flg, ext in raw_bldgs:
                sx = sid & 15
                sy = (sid >> 4) & 15
                tp = tp_by_iid_sid.get((iid, sid))
                bldgs.append(
                    BuildingRec(
                        mesh_id=mid,
                        sid=sid,
                        sx=sx,
                        sy=sy,
                        flags=flg,
                        extra=ext,
                        landmark=landmarks.get(sid, ""),
                        transporter_id=tp.tid if tp else None,
                    )
                )

            isl_tps = [tp for tp in transporters if tp.iid == iid]
            islands.append(
                IslandRec(
                    iid=iid,
                    name=iname,
                    x0=x0,
                    z0=z0,
                    terrain_color=tcol,
                    w=w,
                    h=h,
                    roads=roads,
                    buildings=bldgs,
                    landmarks=landmarks,
                    verts=verts,
                    polys=polys,
                    transporters=isl_tps,
                )
            )

        planets.append(PlanetRec(pid=i, name=pname, islands=islands, placeholder_count=placeholders))

    return planets, transporters


def _load_font(size: int = 12) -> ImageFont.ImageFont:
    for path in (
        "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf",
    ):
        if Path(path).exists():
            try:
                return ImageFont.truetype(path, size)
            except Exception:
                pass
    return ImageFont.load_default()


def _draw_dashed_line(draw: ImageDraw.ImageDraw, p0: tuple[float, float], p1: tuple[float, float], fill, width=2, dash=8, gap=6) -> None:
    x0, y0 = p0
    x1, y1 = p1
    dist = math.hypot(x1 - x0, y1 - y0)
    if dist < 1:
        return
    ux, uy = (x1 - x0) / dist, (y1 - y0) / dist
    pos = 0.0
    while pos < dist:
        end = min(pos + dash, dist)
        draw.line([(x0 + ux * pos, y0 + uy * pos), (x0 + ux * end, y0 + uy * end)], fill=fill, width=width)
        pos += dash + gap


def render_overview(planet: PlanetRec, out_path: Path) -> None:
    W, H = 960, 720
    im = Image.new("RGB", (W, H), (14, 17, 23))
    draw = ImageDraw.Draw(im)
    f_title = _load_font(18)
    f_sub = _load_font(12)
    f_lbl = _load_font(11)

    # Header
    draw.rectangle([0, 0, W, 56], fill=(22, 27, 36))
    draw.text((20, 10), f"DAMOCLES — {planet.name} PLANETARY OVERVIEW", fill=(235, 242, 255), font=f_title)
    n_isl = len(planet.islands)
    n_tp = sum(len(isl.transporters) for isl in planet.islands)
    draw.text(
        (20, 34),
        f"{n_isl} charted island(s) | {sum(len(i.roads) for i in planet.islands)} road segments | "
        f"{sum(len(i.buildings) for i in planet.islands)} buildings | {n_tp} Transporter pad(s) | North (+Z) UP",
        fill=(148, 163, 184),
        font=f_sub,
    )

    pad_l, pad_t, pad_r, pad_b = 70, 82, 50, 76
    pw, ph = W - pad_l - pad_r, H - pad_t - pad_b
    draw.rectangle([pad_l, pad_t, pad_l + pw, pad_t + ph], fill=(18, 22, 30), outline=(45, 55, 72), width=1)

    # Compass rose top-right of plot
    cx_c, cy_c = pad_l + pw - 36, pad_t + 36
    draw.ellipse([cx_c - 22, cy_c - 22, cx_c + 22, cy_c + 22], outline=(71, 85, 105), width=1)
    draw.text((cx_c - 4, cy_c - 20), "N", fill=(56, 189, 248), font=f_sub)
    draw.text((cx_c - 4, cy_c + 7), "S", fill=(148, 163, 184), font=f_sub)
    draw.text((cx_c + 11, cy_c - 7), "E", fill=(148, 163, 184), font=f_sub)
    draw.text((cx_c - 18, cy_c - 7), "W", fill=(148, 163, 184), font=f_sub)

    if not planet.islands:
        draw.text((W // 2 - 110, H // 2), "No charted islands", fill=(148, 163, 184), font=f_sub)
        im.save(out_path)
        return

    xs = [isl.x0 for isl in planet.islands]
    zs = [isl.z0 for isl in planet.islands]
    min_x, max_x = min(xs), max(xs)
    min_z, max_z = min(zs), max(zs)
    span_x = max(max_x - min_x, 200)
    span_z = max(max_z - min_z, 200)
    margin_x = span_x * 0.18
    margin_z = span_z * 0.18
    vx0, vx1 = min_x - margin_x, max_x + margin_x
    vz0, vz1 = min_z - margin_z, max_z + margin_z

    def to_px(gx: float, gz: float) -> tuple[float, float]:
        px = pad_l + (gx - vx0) / (vx1 - vx0) * pw
        # North (+Z) is UP -> higher z maps to smaller y
        py = pad_t + (vz1 - gz) / (vz1 - vz0) * ph
        return px, py

    # Grid lines
    for frac in (0.25, 0.5, 0.75):
        gx_l = vx0 + frac * (vx1 - vx0)
        gz_l = vz0 + frac * (vz1 - vz0)
        x_p, _ = to_px(gx_l, vz0)
        _, y_p = to_px(vx0, gz_l)
        draw.line([(x_p, pad_t), (x_p, pad_t + ph)], fill=(28, 34, 46), width=1)
        draw.line([(pad_l, y_p), (pad_l + pw, y_p)], fill=(28, 34, 46), width=1)

    centers = {isl.iid: to_px(isl.x0 + isl.w / 2.0, isl.z0 + isl.h / 2.0) for isl in planet.islands}

    # Draw pairwise connection lines with wrapped distance & bearing (when <= 6 islands)
    if 2 <= len(planet.islands) <= 6:
        for i in range(len(planet.islands)):
            for j in range(i + 1, len(planet.islands)):
                a, b = planet.islands[i], planet.islands[j]
                pa, pb = centers[a.iid], centers[b.iid]
                dx = _wrapped_delta(a.x0, b.x0)
                dz = _wrapped_delta(a.z0, b.z0)
                dist = math.hypot(dx, dz)
                _, comp = _bearing_deg(dx, dz)
                draw.line([pa, pb], fill=(51, 65, 85), width=1)
                mx, my = (pa[0] + pb[0]) / 2.0, (pa[1] + pb[1]) / 2.0
                tag = f"{dist:.0f} {comp}"
                draw.rectangle([mx - 24, my - 7, mx + 24, my + 7], fill=(18, 22, 30))
                draw.text((mx - 21, my - 6), tag, fill=(100, 116, 139), font=f_lbl)

    # Highlight intra-planet Transporter links in dashed cyan
    tp_islands = [isl for isl in planet.islands if isl.transporters]
    if len(tp_islands) >= 2:
        for i in range(len(tp_islands)):
            for j in range(i + 1, len(tp_islands)):
                _draw_dashed_line(draw, centers[tp_islands[i].iid], centers[tp_islands[j].iid], fill=(34, 211, 238), width=2)

    # Draw island shapes (scaled up to >=28px wide so silhouettes are recognizable)
    for isl in planet.islands:
        px, py = centers[isl.iid]
        ports = [b for b in isl.buildings if b.is_port]
        has_tp = bool(isl.transporters)
        st_col = _st_rgb(isl.terrain_color)
        fill_col = _blend(st_col, (22, 27, 36), 0.55)
        border_col = (34, 211, 238) if has_tp else ((74, 222, 128) if ports else _blend(st_col, (255, 255, 255), 0.65))

        if isl.verts and isl.polys:
            vxs = [v[0] for v in isl.verts]
            vzs = [v[1] for v in isl.verts]
            span = max(max(vxs) - min(vxs), max(vzs) - min(vzs), 1)
            nat_scale = min(pw / (vx1 - vx0), ph / (vz1 - vz0))
            scale = max(nat_scale, 30.0 / span)
            cx_v = (min(vxs) + max(vxs)) / 2.0
            cz_v = (min(vzs) + max(vzs)) / 2.0
            pts_px = [(px + (vx - cx_v) * scale, py - (vz - cz_v) * scale) for vx, vz in isl.verts]
            for _, idxs in isl.polys:
                draw.polygon([pts_px[i] for i in idxs], fill=fill_col)
            edge_cnt: dict[tuple[int, int], int] = {}
            for _, idxs in isl.polys:
                for k in range(len(idxs)):
                    a, b = idxs[k], idxs[(k + 1) % len(idxs)]
                    e = (min(a, b), max(a, b))
                    edge_cnt[e] = edge_cnt.get(e, 0) + 1
            for (a, b), cnt in edge_cnt.items():
                if cnt == 1:
                    draw.line([pts_px[a], pts_px[b]], fill=border_col, width=2)
        else:
            draw.rectangle([px - 10, py - 10, px + 10, py + 10], fill=fill_col, outline=border_col, width=2)

        badges = []
        if has_tp:
            badges.append(" ".join(f"TP#{t.tid}" for t in isl.transporters))
        if ports:
            badges.append("AIR/SPACEPORT")
        line1 = f"{isl.name} (iid={isl.iid})"
        line2 = f"({isl.x0}, {isl.z0}) | {len(isl.roads)} rds, {len(isl.buildings)} bldgs"
        if badges:
            line2 += f" | {' / '.join(badges)}"

        bw = int(max(len(line1), len(line2)) * 6.8 + 14)
        lx = max(pad_l + 6, min(px + 14, pad_l + pw - bw - 8))
        ly = max(pad_t + 6, min(py - 16, pad_t + ph - 36))
        draw.rectangle([lx - 4, ly - 3, lx + bw, ly + 29], fill=(15, 23, 42), outline=(51, 65, 85), width=1)
        draw.text((lx, ly), line1, fill=(241, 245, 249), font=f_lbl)
        draw.text((lx, ly + 13), line2, fill=(148, 163, 184), font=f_lbl)

    # Bottom legend
    draw.rectangle([0, H - 46, W, H], fill=(22, 27, 36))
    draw.text(
        (20, H - 30),
        "Cyan dashed = Intra-planet Transporter link   |   Green = Airport/Spaceport   |   "
        "Line labels = 4096x4096 wrapped sector distance & bearing",
        fill=(148, 163, 184),
        font=f_sub,
    )
    im.save(out_path)


def render_island_map(planet: PlanetRec, isl: IslandRec, out_path: Path) -> None:
    W, H = 960, 960
    im = Image.new("RGB", (W, H), (14, 17, 23))
    draw = ImageDraw.Draw(im)
    f_title = _load_font(18)
    f_sub = _load_font(12)
    f_lbl = _load_font(11)
    f_tiny = _load_font(10)

    # Header
    draw.rectangle([0, 0, W, 62], fill=(22, 27, 36))
    draw.text((20, 10), f"{planet.name} — {isl.name} (iid={isl.iid})", fill=(235, 242, 255), font=f_title)
    n_lmk = sum(1 for b in isl.buildings if b.landmark)
    draw.text(
        (20, 36),
        f"Global Origin: ({isl.x0}, {isl.z0}) | Grid: {isl.w}x{isl.h} sectors | "
        f"Roads: {len(isl.roads)} | Buildings: {len(isl.buildings)} ({n_lmk} named landmarks) | North (+Z) UP",
        fill=(148, 163, 184),
        font=f_sub,
    )

    vp_size = 768
    vx0 = (W - vp_size) // 2
    vy0 = 90

    # Bounding box covering both city grid (0..w, 0..h) and coastline vertices
    all_x = [0.0, float(isl.w)] + [float(v[0]) for v in isl.verts]
    all_z = [0.0, float(isl.h)] + [float(v[1]) for v in isl.verts]
    min_x, max_x = min(all_x), max(all_x)
    min_z, max_z = min(all_z), max(all_z)
    span = max(max_x - min_x, max_z - min_z, float(max(isl.w, isl.h, 16)))
    pad_u = span * 0.08
    span_p = span + 2.0 * pad_u
    mid_x = (min_x + max_x) / 2.0
    mid_z = (min_z + max_z) / 2.0
    wx0, wz0 = mid_x - span_p / 2.0, mid_z - span_p / 2.0
    px_per_sec = vp_size / span_p

    def w2p(wx: float, wz: float) -> tuple[int, int]:
        # +Z is North (UP) -> higher wz maps to smaller screen y
        return int(round(vx0 + (wx - wx0) * px_per_sec)), int(round(vy0 + (wz0 + span_p - wz) * px_per_sec))

    gx0, gy1 = w2p(0.0, 0.0)
    gx1, gy0 = w2p(float(isl.w), float(isl.h))
    gw = max(1, gx1 - gx0)
    gh = max(1, gy1 - gy0)
    cell = max(8, int(round(px_per_sec)))

    # Ocean viewport & compass labels
    draw.rectangle([vx0, vy0, vx0 + vp_size, vy0 + vp_size], fill=(12, 20, 33), outline=(45, 58, 78), width=1)
    draw.text((vx0 + vp_size // 2 - 28, vy0 - 22), "NORTH (+Z)", fill=(56, 189, 248), font=f_sub)
    draw.text((vx0 + vp_size // 2 - 28, vy0 + vp_size + 10), "SOUTH (-Z)", fill=(148, 163, 184), font=f_sub)
    draw.text((vx0 - 62, vy0 + vp_size // 2 - 6), "WEST", fill=(148, 163, 184), font=f_sub)
    draw.text((vx0 + vp_size + 18, vy0 + vp_size // 2 - 6), "EAST", fill=(148, 163, 184), font=f_sub)

    # Render island terrain polygons + outer coastline (non-shared edges only)
    if isl.verts and isl.polys:
        pts_px = [w2p(float(vx), float(vz)) for vx, vz in isl.verts]
        for pcol, idxs in isl.polys:
            rgb = _st_rgb(pcol)
            fill_col = _blend(rgb, (16, 22, 34), 0.45)
            draw.polygon([pts_px[i] for i in idxs], fill=fill_col)
        edge_cnt: dict[tuple[int, int], int] = {}
        for _, idxs in isl.polys:
            for k in range(len(idxs)):
                a, b = idxs[k], idxs[(k + 1) % len(idxs)]
                e = (min(a, b), max(a, b))
                edge_cnt[e] = edge_cnt.get(e, 0) + 1
        coast_col = _blend(_st_rgb(isl.terrain_color), (255, 255, 255), 0.7)
        for (a, b), cnt in edge_cnt.items():
            if cnt == 1:
                draw.line([pts_px[a], pts_px[b]], fill=coast_col, width=2)

    def cell_rect(sx: int, sy: int) -> tuple[int, int, int, int]:
        x1, y2 = w2p(float(sx), float(sy))
        x2, y1 = w2p(float(sx + 1), float(sy + 1))
        return x1, y1, x2, y2

    def cell_center(sx: int, sy: int) -> tuple[int, int]:
        return w2p(sx + 0.5, sy + 0.5)

    # City sector grid overlay & coordinate ticks
    draw.rectangle([gx0, gy0, gx0 + gw, gy0 + gh], outline=(100, 116, 139), width=1)
    for sx in range(isl.w):
        cx, _ = cell_center(sx, 0)
        draw.text((cx - 7, gy0 + gh + 4), f"{sx:02d}", fill=(148, 163, 184), font=f_tiny)
        if sx > 0:
            x, _ = w2p(float(sx), 0.0)
            draw.line([(x, gy0), (x, gy0 + gh)], fill=(45, 58, 78), width=1)
    for sy in range(isl.h):
        _, cy = cell_center(0, sy)
        draw.text((gx0 - 20, cy - 5), f"{sy:02d}", fill=(148, 163, 184), font=f_tiny)
        if sy > 0:
            _, y = w2p(0.0, float(sy))
            draw.line([(gx0, y), (gx0 + gw, y)], fill=(45, 58, 78), width=1)

    # Draw roads (wide asphalt + dashed centerline + perimeter exit markers)
    road_w = max(12, cell // 4)
    for r in isl.roads:
        if r.kind == "EW":
            if not (0 <= r.fixed < isl.h):
                continue
            sx0 = max(0, r.start)
            sx1 = min(isl.w - 1, r.end)
            p0 = cell_center(sx0, r.fixed)
            p1 = cell_center(sx1, r.fixed)
            draw.rectangle([p0[0] - road_w // 2, p0[1] - road_w // 2, p1[0] + road_w // 2, p1[1] + road_w // 2], fill=(75, 85, 99))
            _draw_dashed_line(draw, p0, p1, fill=(226, 232, 240), width=1, dash=5, gap=5)
            if sx0 == 0:
                draw.polygon([(gx0 - 8, p0[1]), (gx0 - 1, p0[1] - 5), (gx0 - 1, p0[1] + 5)], fill=(250, 204, 21))
            if sx1 == isl.w - 1:
                draw.polygon([(gx0 + gw + 8, p1[1]), (gx0 + gw + 1, p1[1] - 5), (gx0 + gw + 1, p1[1] + 5)], fill=(250, 204, 21))
        else:
            if not (0 <= r.fixed < isl.w):
                continue
            sy0 = max(0, r.start)
            sy1 = min(isl.h - 1, r.end)
            p0 = cell_center(r.fixed, sy0)  # South (bottom)
            p1 = cell_center(r.fixed, sy1)  # North (top)
            draw.rectangle([p1[0] - road_w // 2, p1[1] - road_w // 2, p0[0] + road_w // 2, p0[1] + road_w // 2], fill=(75, 85, 99))
            _draw_dashed_line(draw, p0, p1, fill=(226, 232, 240), width=1, dash=5, gap=5)
            if sy1 == isl.h - 1:
                draw.polygon([(p1[0], gy0 - 8), (p1[0] - 5, gy0 - 1), (p1[0] + 5, gy0 - 1)], fill=(250, 204, 21))
            if sy0 == 0:
                draw.polygon([(p0[0], gy0 + gh + 8), (p0[0] - 5, gy0 + gh + 1), (p0[0] + 5, gy0 + gh + 1)], fill=(250, 204, 21))

    # Draw buildings
    labeled: list[BuildingRec] = []
    for b in isl.buildings:
        if not (0 <= b.sx < isl.w and 0 <= b.sy < isl.h):
            continue
        cx, cy = cell_center(b.sx, b.sy)
        sz = max(9, cell // 4)
        if b.transporter_id is not None:
            fill, out = (8, 145, 178), (34, 211, 238)
        elif b.is_port:
            fill, out = (22, 163, 74), (74, 222, 128)
        elif b.landmark:
            fill, out = (217, 119, 6), (251, 191, 36)
        elif b.flags != 0:
            fill, out = (37, 99, 235), (96, 165, 250)
        else:
            fill, out = (71, 85, 105), (148, 163, 184)

        draw.rectangle([cx - sz, cy - sz, cx + sz, cy + sz], fill=fill, outline=out, width=2)
        if b.transporter_id is not None:
            draw.text((cx - 5, cy - 6), f"T{b.transporter_id}", fill=(255, 255, 255), font=f_tiny)
        if b.landmark or b.transporter_id is not None:
            labeled.append(b)

    # Smart non-overlapping landmark labels
    placed_boxes: list[tuple[int, int, int, int]] = []
    for b in labeled:
        cx, cy = cell_center(b.sx, b.sy)
        txt = b.landmark if b.landmark else f"TP #{b.transporter_id}"
        if b.transporter_id is not None and b.landmark:
            txt = f"{b.landmark} [TP#{b.transporter_id}]"
        if len(txt) > 22:
            txt = txt[:21] + "…"
        tw = int(len(txt) * 6.4) + 6
        th = 13

        candidates = [
            (cx - tw // 2, cy - 22),
            (cx - tw // 2, cy + 12),
            (cx + 14, cy - 6),
            (cx - tw - 14, cy - 6),
            (cx - tw // 2, cy - 35),
            (cx - tw // 2, cy + 25),
        ]
        chosen = candidates[0]
        for lx, ly in candidates:
            lx = max(gx0 + 2, min(lx, gx0 + gw - tw - 2))
            ly = max(gy0 + 2, min(ly, gy0 + gh - th - 2))
            box = (lx, ly, lx + tw, ly + th)
            if not any(
                not (box[2] < pb[0] or box[0] > pb[2] or box[3] < pb[1] or box[1] > pb[3])
                for pb in placed_boxes
            ):
                chosen = (lx, ly)
                break
        lx, ly = chosen
        lx = max(gx0 + 2, min(lx, gx0 + gw - tw - 2))
        ly = max(gy0 + 2, min(ly, gy0 + gh - th - 2))
        box = (lx, ly, lx + tw, ly + th)
        placed_boxes.append(box)
        col = (34, 211, 238) if b.transporter_id is not None else ((74, 222, 128) if b.is_port else (251, 191, 36))
        draw.rectangle(box, fill=(15, 23, 42), outline=col, width=1)
        draw.text((lx + 3, ly + 1), txt, fill=col, font=f_tiny)

    # Legend footer
    draw.rectangle([0, H - 56, W, H], fill=(22, 27, 36))
    draw.text(
        (20, H - 44),
        "Legend:  Amber = Named Landmark   |   Cyan (T#) = Transporter Pad   |   Green = Airport/Spaceport/Heliport",
        fill=(203, 213, 225),
        font=f_lbl,
    )
    draw.text(
        (20, H - 24),
        "         Blue = Enterable/Special   |   Slate = Structure   |   Gray w/ dashes = Road   |   Yellow arrow = Perimeter road edge",
        fill=(148, 163, 184),
        font=f_lbl,
    )
    im.save(out_path)


def write_planet_html(
    planet: PlanetRec,
    all_planets: list[PlanetRec],
    all_transporters: list[TransporterRec],
    planet_dir: Path,
) -> Path:
    # Map iid -> (planet_name, island_name) across whole Gamma System for cross-planet TP links
    iid_lookup: dict[int, tuple[str, str]] = {}
    for pl in all_planets:
        for isl in pl.islands:
            iid_lookup[isl.iid] = (pl.name, isl.name)

    # Collect Transporter rows relevant to this planet (on-planet + summary of global 0..9)
    tp_rows = []
    for isl in planet.islands:
        for tp in isl.transporters:
            tp_rows.append(
                f"<tr><td><span class='badge tp'>TP #{tp.tid}</span></td>"
                f"<td>{html.escape(isl.name)} (iid={isl.iid})</td>"
                f"<td><code>{tp.sx:02d}-{tp.sy:02d}</code></td>"
                f"<td><code>({tp.gx:.1f}, {tp.gz:.1f})</code></td></tr>"
            )

    port_rows = []
    for isl in planet.islands:
        for b in isl.buildings:
            if b.is_port:
                port_rows.append(
                    f"<tr><td>{html.escape(b.landmark)}</td>"
                    f"<td>{html.escape(isl.name)} (iid={isl.iid})</td>"
                    f"<td><code>{b.sx:02d}-{b.sy:02d}</code></td>"
                    f"<td><code>({isl.x0 + b.sx + 0.5:.1f}, {isl.z0 + b.sy + 0.5:.1f})</code></td></tr>"
                )

    pair_rows = []
    for i in range(len(planet.islands)):
        for j in range(i + 1, len(planet.islands)):
            a, b = planet.islands[i], planet.islands[j]
            dx = _wrapped_delta(a.x0, b.x0)
            dz = _wrapped_delta(a.z0, b.z0)
            dist = math.hypot(dx, dz)
            ang, comp = _bearing_deg(dx, dz)
            pair_rows.append(
                f"<tr><td>{html.escape(a.name)}</td><td>{html.escape(b.name)}</td>"
                f"<td><code>{dist:.0f}</code> sectors</td>"
                f"<td><code>{comp} ({ang:.0f}°)</code></td></tr>"
            )

    island_cards = []
    for isl in planet.islands:
        fname = f"island_{isl.iid}_{_slug(isl.name, f'iid_{isl.iid}')}.png"
        island_cards.append(
            f"""
        <div class="island-card">
          <h3>{html.escape(isl.name)} <span class="muted">(iid={isl.iid}, origin {isl.x0}, {isl.z0})</span></h3>
          <a href="{html.escape(fname)}"><img src="{html.escape(fname)}" alt="{html.escape(isl.name)}"></a>
        </div>"""
        )

    pslug = _slug(planet.name, f"planet_{planet.pid}")
    n_bldgs = sum(len(i.buildings) for i in planet.islands)
    atlas_link = ""
    if n_bldgs > 0:
        atlas_link = f'<a class="btn" href="../../atlas/{pslug}/index.html">Building Contact Card ({n_bldgs})</a>'

    page = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Damocles — {html.escape(planet.name)} Road &amp; Join Maps</title>
<style>
  :root {{ --bg:#0d1017; --card:#161b26; --border:#2a3346; --text:#e5e9f0; --muted:#94a3b8; --accent:#38bdf8; }}
  * {{ box-sizing:border-box; }}
  body {{ margin:0; font-family:system-ui,-apple-system,sans-serif; background:var(--bg); color:var(--text); }}
  header {{ padding:18px 24px; background:#121722; border-bottom:1px solid var(--border); display:flex; justify-content:space-between; align-items:center; flex-wrap:wrap; gap:12px; }}
  h1 {{ margin:0; font-size:20px; }}
  .muted {{ color:var(--muted); font-weight:400; font-size:14px; }}
  .btn {{ background:#1d4ed8; color:#fff; text-decoration:none; padding:7px 12px; border-radius:6px; font-size:13px; }}
  main {{ max-width:1400px; margin:0 auto; padding:20px 24px 48px; }}
  section {{ margin-bottom:28px; }}
  h2 {{ font-size:16px; margin:0 0 12px; color:#cbd5e1; border-bottom:1px solid var(--border); padding-bottom:6px; }}
  .overview-img {{ width:100%; max-width:960px; border:1px solid var(--border); border-radius:8px; display:block; }}
  table {{ width:100%; border-collapse:collapse; background:var(--card); border:1px solid var(--border); border-radius:8px; overflow:hidden; margin-bottom:14px; font-size:13px; }}
  th, td {{ padding:8px 12px; border-bottom:1px solid var(--border); text-align:left; }}
  th {{ background:#111622; color:var(--muted); font-weight:600; }}
  .badge.tp {{ background:#0e7490; color:#cffafe; padding:2px 6px; border-radius:4px; font-weight:600; }}
  .grid {{ display:grid; grid-template-columns:repeat(auto-fill, minmax(460px, 1fr)); gap:16px; }}
  .island-card {{ background:var(--card); border:1px solid var(--border); border-radius:8px; padding:12px; }}
  .island-card h3 {{ margin:0 0 10px; font-size:15px; }}
  .island-card img {{ width:100%; border-radius:6px; border:1px solid var(--border); display:block; }}
</style>
</head>
<body>
<header>
  <div>
    <h1>Damocles — {html.escape(planet.name)} Road &amp; Inter-Island Join Maps</h1>
    <div class="muted">{len(planet.islands)} charted island(s) | North (+Z) UP</div>
  </div>
  <div style="display:flex;gap:8px;">
    {atlas_link}
    <a class="btn" style="background:#334155;" href="../index.html">All Planets</a>
  </div>
</header>
<main>
  <section>
    <h2>Planetary Overview</h2>
    <a href="overview.png"><img class="overview-img" src="overview.png" alt="{html.escape(planet.name)} Overview"></a>
  </section>
  <section>
    <h2>Inter-Island Joins &amp; Transport</h2>
    {"<h3>Transporters on " + html.escape(planet.name) + "</h3><table><thead><tr><th>Pad</th><th>Island</th><th>Sector</th><th>Global (X, Z)</th></tr></thead><tbody>" + "".join(tp_rows) + "</tbody></table>" if tp_rows else "<p class='muted'>No Transporter pads on this body.</p>"}
    {"<h3>Airports / Spaceports / Heliports</h3><table><thead><tr><th>Facility</th><th>Island</th><th>Sector</th><th>Global (X, Z)</th></tr></thead><tbody>" + "".join(port_rows) + "</tbody></table>" if port_rows else ""}
    {"<h3>Inter-Island Bearings &amp; Wrapped Distances (4096×4096 Torus)</h3><table><thead><tr><th>From</th><th>To</th><th>Distance</th><th>Bearing</th></tr></thead><tbody>" + "".join(pair_rows) + "</tbody></table>" if pair_rows else ""}
  </section>
  <section>
    <h2>Per-Island Road &amp; Building Maps</h2>
    <div class="grid">
      {"".join(island_cards)}
    </div>
  </section>
</main>
</body>
</html>
"""
    out = planet_dir / "index.html"
    out.write_text(page, encoding="utf-8")
    return out


def write_master_index(planets: list[PlanetRec], transporters: list[TransporterRec]) -> Path:
    MAPS_DIR.mkdir(parents=True, exist_ok=True)
    iid_to_planet: dict[int, tuple[str, str]] = {}
    for pl in planets:
        for isl in pl.islands:
            iid_to_planet[isl.iid] = (pl.name, isl.name)

    rows = []
    for pl in planets:
        if not pl.islands:
            continue
        pslug = _slug(pl.name, f"planet_{pl.pid}")
        n_roads = sum(len(i.roads) for i in pl.islands)
        n_bldgs = sum(len(i.buildings) for i in pl.islands)
        n_tps = sum(len(i.transporters) for i in pl.islands)
        rows.append(
            f"<tr><td><a href='{pslug}/index.html'><strong>{html.escape(pl.name)}</strong></a></td>"
            f"<td>{len(pl.islands)}</td><td>{n_roads}</td><td>{n_bldgs}</td><td>{n_tps}</td>"
            f"<td><a href='{pslug}/overview.png'>overview.png</a></td></tr>"
        )

    tp_rows = []
    for tp in transporters:
        pname, iname = iid_to_planet.get(tp.iid, ("?", f"iid={tp.iid}"))
        pslug = _slug(pname, "")
        link = f"<a href='{pslug}/index.html'>{html.escape(pname)}</a>" if pslug else html.escape(pname)
        tp_rows.append(
            f"<tr><td><code>TP #{tp.tid}</code></td><td>{link}</td>"
            f"<td>{html.escape(iname)} (iid={tp.iid})</td>"
            f"<td><code>{tp.sx:02d}-{tp.sy:02d}</code></td>"
            f"<td><code>({tp.gx:.1f}, {tp.gz:.1f})</code></td></tr>"
        )

    page = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Damocles — Gamma System Road &amp; Join Maps</title>
<style>
  :root {{ --bg:#0d1017; --card:#161b26; --border:#2a3346; --text:#e5e9f0; --muted:#94a3b8; --accent:#38bdf8; }}
  body {{ margin:0; font-family:system-ui,-apple-system,sans-serif; background:var(--bg); color:var(--text); padding:24px; }}
  h1 {{ margin:0 0 6px; font-size:22px; }}
  .muted {{ color:var(--muted); margin-bottom:20px; font-size:13px; }}
  table {{ width:100%; max-width:1000px; border-collapse:collapse; background:var(--card); border:1px solid var(--border); margin-bottom:28px; font-size:13px; }}
  th, td {{ padding:8px 12px; border-bottom:1px solid var(--border); text-align:left; }}
  th {{ background:#111622; color:var(--muted); }}
  a {{ color:var(--accent); text-decoration:none; }}
  a:hover {{ text-decoration:underline; }}
</style>
</head>
<body>
  <h1>Damocles — Gamma System Planet, Road &amp; Transporter Maps</h1>
  <div class="muted">Generated from live Atari ST RAM ({RAM_DUMP.name}). Also see <a href="../atlas/index.html">Gamma System All-Planets Building Contact Card (885 buildings)</a>.</div>
  <table>
    <thead><tr><th>Body</th><th>Islands</th><th>Road Segments</th><th>Buildings</th><th>Transporters</th><th>Overview</th></tr></thead>
    <tbody>{"".join(rows)}</tbody>
  </table>
  <h2>Global Transporter Network (0..9)</h2>
  <table>
    <thead><tr><th>Pad</th><th>Body</th><th>Island</th><th>Sector</th><th>Global (X, Z)</th></tr></thead>
    <tbody>{"".join(tp_rows)}</tbody>
  </table>
</body>
</html>
"""
    out = MAPS_DIR / "index.html"
    out.write_text(page, encoding="utf-8")
    return out


def generate_planet(planet: PlanetRec, all_planets: list[PlanetRec], all_transporters: list[TransporterRec]) -> Path:
    pslug = _slug(planet.name, f"planet_{planet.pid}")
    pdir = MAPS_DIR / pslug
    pdir.mkdir(parents=True, exist_ok=True)
    render_overview(planet, pdir / "overview.png")
    for isl in planet.islands:
        fname = f"island_{isl.iid}_{_slug(isl.name, f'iid_{isl.iid}')}.png"
        render_island_map(planet, isl, pdir / fname)
    return write_planet_html(planet, all_planets, all_transporters, pdir)


def main() -> int:
    ap = argparse.ArgumentParser(description="Generate Damocles planet road & inter-island join maps")
    ap.add_argument("--planet", type=str, help="Generate maps for one planet/moon/comet (e.g. ERIS)")
    ap.add_argument("--all", action="store_true", help="Generate maps for all charted bodies in the Gamma System")
    ap.add_argument("--list", action="store_true", help="List all celestial bodies and exit")
    args = ap.parse_args()

    ram = RAM_DUMP.read_bytes()
    planets, transporters = parse_gamma_system(ram)

    if args.list:
        for pl in planets:
            nr = sum(len(i.roads) for i in pl.islands)
            nb = sum(len(i.buildings) for i in pl.islands)
            nt = sum(len(i.transporters) for i in pl.islands)
            print(f"[{pl.pid:2d}] {pl.name:10s} islands={len(pl.islands):2d} (placeholders={pl.placeholder_count:2d}) roads={nr:3d} bldgs={nb:3d} tps={nt}")
        return 0

    if args.all:
        targets = [pl for pl in planets if pl.islands]
        for pl in targets:
            out = generate_planet(pl, planets, transporters)
            print(f"Generated {pl.name}: {len(pl.islands)} island(s) -> {out}")
        master = write_master_index(planets, transporters)
        print(f"Wrote master index: {master}")
        return 0

    name = (args.planet or "ERIS").strip().upper()
    matches = [pl for pl in planets if pl.name.upper() == name]
    if not matches:
        raise SystemExit(f"Planet '{name}' not found. Run with --list to see valid names.")
    out = generate_planet(matches[0], planets, transporters)
    print(f"Wrote {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
