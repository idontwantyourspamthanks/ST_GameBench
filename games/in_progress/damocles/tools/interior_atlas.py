#!/usr/bin/env python3
"""
Damocles (Mercenary II) — Repeatable Building Interior, Lift & Object Layout Extractor.

Parses:
  - $4bd16: 16-color Atari ST interior palettes
  - $4bd0c: 267 unique interior records (Type A multi-floor/lift wrappers &
            Type B floor room-layout archetypes with walls, doorways, lifts, heights)
  - All enterable buildings across the 23 populated Gamma System bodies
  - Placed indoor objects ($63a8/$67a8/$6ba8/$6fa8/$73a8) with room-local (x, y, z) & yaw

Outputs to games/in_progress/damocles/docs/interior_atlas/:
  - interiors.json
  - plans/*.png (480x480 2D floorplans with walls, doors/lifts, colors, and object facing arrows)
  - index.html
"""

from __future__ import annotations

import argparse
import html
import json
import math
import re
import struct
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

GAME_DIR = Path(__file__).resolve().parents[1]
RAM_DUMP = GAME_DIR / "work" / "ram_1mb.bin"
OUT_DIR = GAME_DIR / "docs" / "interior_atlas"
PLANS_DIR = OUT_DIR / "plans"

sys.path.insert(0, str(Path(__file__).resolve().parent))
import planet_maps  # noqa: E402
import object_atlas  # noqa: E402


def _u16(buf: bytes, off: int) -> int:
    return struct.unpack_from(">H", buf, off)[0]


def _s16(buf: bytes, off: int) -> int:
    return struct.unpack_from(">h", buf, off)[0]


def _s8(buf: bytes, off: int) -> int:
    return struct.unpack_from(">b", buf, off)[0]


def _u32(buf: bytes, off: int) -> int:
    return struct.unpack_from(">I", buf, off)[0]


def _st_rgb(c: int) -> tuple[int, int, int]:
    return (((c >> 8) & 7) * 255 // 7, ((c >> 4) & 7) * 255 // 7, (c & 7) * 255 // 7)


def _css_hex(rgb: tuple[int, int, int]) -> str:
    return f"#{rgb[0]:02x}{rgb[1]:02x}{rgb[2]:02x}"


def _blend(c1: tuple[int, int, int], c2: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    return tuple(int(c1[k] * t + c2[k] * (1.0 - t)) for k in range(3))  # type: ignore[return-value]


def _slug(s: str, fallback: str) -> str:
    out = re.sub(r"[^a-z0-9]+", "_", s.lower()).strip("_")
    return out if out else fallback


def parse_palettes(ram: bytes) -> dict[int, list[dict[str, str]]]:
    p4bd16 = _u32(ram, 0x4BD16)
    palettes: dict[int, list[dict[str, str]]] = {}
    for pid in range(64):
        off = _u16(ram, p4bd16 + pid * 2)
        if off == 0 or p4bd16 + off + 32 > len(ram):
            continue
        addr = p4bd16 + off
        cols = []
        for k in range(16):
            st = _u16(ram, addr + k * 2) & 0x0777
            cols.append({"st": f"0x{st:03x}", "css": _css_hex(_st_rgb(st))})
        palettes[pid] = cols
    return palettes


def _resolve_color(col_word: int, palette: list[dict[str, str]]) -> dict[str, str]:
    if col_word & 0x8000:
        idx = ((col_word & 0xFF) - 0x80) // 2
        if 0 <= idx < len(palette):
            return palette[idx]
        return {"st": f"0x{col_word:04x}", "css": "#64748b"}
    st = col_word & 0x0777
    return {"st": f"0x{st:03x}", "css": _css_hex(_st_rgb(st))}


def parse_archetype(ram: bytes, arch_id: int, addr: int, palettes: dict[int, list[dict[str, str]]]) -> dict[str, object]:
    entry_x = _s8(ram, addr - 8)
    entry_z = _s8(ram, addr - 7)
    pal_id = ram[addr - 6]
    lift_param = ram[addr - 5]
    pal = palettes.get(pal_id, palettes.get(0, [{"st": "0x444", "css": "#919191"}] * 16))

    ceil_h = _u16(ram, addr)
    door_h = _u16(ram, addr + 2)
    c_ceil = _u16(ram, addr + 4)
    c_flr = _u16(ram, addr + 6)

    q = addr + 8
    verts: list[list[int]] = []
    while q + 4 <= len(ram):
        w0 = _u16(ram, q)
        if w0 == 0 or w0 == 0xFFFF:
            q += 2
            break
        vx, vz = _s16(ram, q), _s16(ram, q + 2)
        verts.append([vx, vz])
        q += 4
        if len(verts) > 256:
            break

    walls: list[dict[str, object]] = []
    while q + 4 <= len(ram):
        w0 = _u16(ram, q)
        if w0 == 0:
            q += 2
            break
        v0 = ram[q]
        v1 = ram[q + 1]
        wcol = _u16(ram, q + 2)
        q += 4
        extra_v: list[int] = []
        if (wcol & 0xF000) in (0xD000, 0xE000) and q + 2 <= len(ram):
            extra_v = [ram[q], ram[q + 1]]
            q += 2
        if 1 <= v0 <= len(verts) and 1 <= v1 <= len(verts):
            kind = "portal" if (wcol & 0xF000) in (0xD000, 0xE000, 0xF000) else "wall"
            walls.append(
                {
                    "v0": v0 - 1,
                    "v1": v1 - 1,
                    "kind": kind,
                    "raw_col": f"0x{wcol:04x}",
                    "color": _resolve_color(wcol, pal),
                    "extra_v": [v - 1 for v in extra_v if 1 <= v <= len(verts)],
                }
            )
        if len(walls) > 256:
            break

    door_box: list[int] | None = None
    if q + 10 <= len(ram) and ram[q] in (0x40, 0x42):
        door_box = [_s16(ram, q + 2), _s16(ram, q + 4), _s16(ram, q + 6), _s16(ram, q + 8)]

    xs = [v[0] for v in verts] or [-100, 100]
    zs = [v[1] for v in verts] or [-100, 100]
    return {
        "archetype_id": arch_id,
        "ram_addr": f"0x{addr:06x}",
        "entry": [entry_x, entry_z],
        "palette_id": pal_id,
        "lift_param": lift_param,
        "ceiling_height": ceil_h,
        "door_height": door_h,
        "ceiling_color": _resolve_color(c_ceil, pal),
        "floor_color": _resolve_color(c_flr, pal),
        "vertices": verts,
        "walls": walls,
        "door_lift_box": door_box,
        "bbox": {"min": [min(xs), min(zs)], "max": [max(xs), max(zs)]},
        "plan_file": f"plans/arch_{arch_id:03d}.png",
    }


def extract_all(ram: bytes) -> dict[str, object]:
    palettes = parse_palettes(ram)
    tbl = _u32(ram, 0x4BD0C)

    # Map interior_id -> address, and group unique addresses
    id_to_addr: dict[int, int] = {}
    addr_to_ids: dict[int, list[int]] = {}
    for iid_int in range(512):
        off = _u32(ram, tbl + iid_int * 4)
        if off == 0 or off > 0x100000:
            continue
        addr = tbl + off
        if addr < len(ram):
            id_to_addr[iid_int] = addr
            addr_to_ids.setdefault(addr, []).append(iid_int)

    archetypes: dict[int, dict[str, object]] = {}
    wrappers: dict[int, dict[str, object]] = {}
    addr_to_arch_id: dict[int, int] = {}
    addr_to_wrap_id: dict[int, int] = {}

    for addr, ids in sorted(addr_to_ids.items(), key=lambda kv: kv[1][0]):
        rep_id = ids[0]
        if _s16(ram, addr) < 0:
            flags = _u16(ram, addr) & 0x7FFF
            ex, ez = _s8(ram, addr + 2), _s8(ram, addr + 3)
            shared_pal = ram[addr + 4]
            lift_param = ram[addr + 5]
            floors_raw = list(ram[addr + 6 : addr + 18])
            floor_pals_raw = list(ram[addr + 18 : addr + 30]) if shared_pal == 0 else [shared_pal] * 12
            floors = []
            for fidx, (fid, fpal) in enumerate(zip(floors_raw, floor_pals_raw)):
                if fid != 0:
                    floors.append({"floor": fidx, "archetype_id": fid, "palette_id": fpal})
            wrappers[rep_id] = {
                "wrapper_id": rep_id,
                "aliases": ids,
                "ram_addr": f"0x{addr:06x}",
                "lift_flags": f"0x{flags:04x}",
                "entry": [ex, ez],
                "shared_palette": shared_pal,
                "lift_param": lift_param,
                "floors": floors,
            }
            addr_to_wrap_id[addr] = rep_id
        else:
            archetypes[rep_id] = parse_archetype(ram, rep_id, addr, palettes)
            archetypes[rep_id]["aliases"] = ids
            addr_to_arch_id[addr] = rep_id

    # Resolve all placed objects (oid 0..255) from $63a8/$67a8/$6ba8/$6fa8/$73a8
    objs = object_atlas.parse_objects(ram)
    oid_to_name: dict[int, str] = {}
    for o in objs:
        for oid in o.oids:
            oid_to_name[oid] = o.name

    planets, _ = planet_maps.parse_gamma_system(ram)
    iid_to_planet_isl: dict[int, tuple[str, planet_maps.IslandRec]] = {}
    for pl in planets:
        for isl in pl.islands:
            iid_to_planet_isl[isl.iid] = (pl.name, isl)

    placed_by_bldg: dict[tuple[int, int, int], list[dict[str, object]]] = {}
    for oid in range(256):
        o4 = oid * 4
        gx = _u32(ram, 0x63A8 + o4)
        y = _s16(ram, 0x67AA + o4)
        gz = _u32(ram, 0x6BA8 + o4)
        w0 = _u16(ram, 0x6FA8 + o4)
        w1 = _u16(ram, 0x6FAA + o4)
        yaw = _u16(ram, 0x73A8 + o4) & 0x03FF
        isl_id = w0 & 0xFF
        if w0 == 0 and w1 == 0 and gx == 0 and gz == 0:
            continue
        if isl_id not in iid_to_planet_isl:
            continue
        pname, isl = iid_to_planet_isl[isl_id]
        sx = ((gx >> 16) - isl.x0) & 15
        sy = ((gz >> 16) - isl.z0) & 15
        lx = ((gx & 0xFFFF) - 0x8000)
        lz = ((gz & 0xFFFF) - 0x8000)
        floor_est = max(0, y // 300)
        placed_by_bldg.setdefault((isl_id, sx, sy), []).append(
            {
                "oid": oid,
                "name": oid_to_name.get(oid, f"OID #{oid}"),
                "local_x": lx,
                "y": y,
                "local_z": lz,
                "floor_est": floor_est,
                "yaw_1024": yaw,
                "yaw_deg": round(yaw * 360.0 / 1024.0, 1),
                "outdoor_byte": f"0x{ram[0x6FA8 + o4]:02x}",
            }
        )

    # Map every enterable building across all 23 planets
    buildings: list[dict[str, object]] = []
    for pl in planets:
        for isl in pl.islands:
            for b in isl.buildings:
                if b.flags == 0:
                    continue
                int_id = ((b.extra[0] & 1) << 8) | b.flags
                addr = id_to_addr.get(int_id)
                is_wrapper = addr in addr_to_wrap_id if addr else False
                rep_id = (
                    addr_to_wrap_id[addr]
                    if is_wrapper
                    else (addr_to_arch_id[addr] if addr in addr_to_arch_id else int_id)
                )
                placed = placed_by_bldg.get((isl.iid, b.sx, b.sy), [])
                # Determine primary floorplan archetype for thumbnail
                prim_arch = None
                if is_wrapper and wrappers[rep_id]["floors"]:
                    fid0 = wrappers[rep_id]["floors"][0]["archetype_id"]
                    f_addr = id_to_addr.get(fid0)
                    if f_addr in addr_to_arch_id:
                        prim_arch = addr_to_arch_id[f_addr]
                elif not is_wrapper and rep_id in archetypes:
                    prim_arch = rep_id

                plan_file = ""
                if placed and prim_arch is not None:
                    plan_file = f"plans/bldg_iid{isl.iid}_{b.sx:02d}-{b.sy:02d}.png"
                elif prim_arch is not None:
                    plan_file = archetypes[prim_arch]["plan_file"]

                buildings.append(
                    {
                        "planet": pl.name,
                        "island": isl.name,
                        "iid": isl.iid,
                        "sector": f"{b.sx:02d}-{b.sy:02d}",
                        "name": b.landmark or f"Structure #{b.mesh_id:02X}",
                        "mesh_id": f"0x{b.mesh_id:02x}",
                        "interior_id": int_id,
                        "is_multi_floor": is_wrapper,
                        "wrapper_id": rep_id if is_wrapper else None,
                        "archetype_id": prim_arch,
                        "placed_objects": placed,
                        "plan_file": plan_file,
                    }
                )

    return {
        "palettes": {str(k): v for k, v in sorted(palettes.items())},
        "archetypes": {str(k): v for k, v in sorted(archetypes.items())},
        "wrappers": {str(k): v for k, v in sorted(wrappers.items())},
        "buildings": buildings,
    }


def render_floorplan(
    arch: dict[str, object],
    out_path: Path,
    title: str,
    placed: list[dict[str, object]] | None = None,
) -> None:
    W, H = 480, 480
    im = Image.new("RGB", (W, H), (14, 17, 23))
    draw = ImageDraw.Draw(im)
    font = ImageFont.load_default()

    draw.rectangle([0, 0, W, 38], fill=(22, 27, 36))
    draw.text((10, 6), title[:62], fill=(235, 242, 255), font=font)
    fl_css = arch["floor_color"]["css"]  # type: ignore[index]
    draw.text(
        (10, 21),
        f"Arch #{arch['archetype_id']} | Ceil={arch['ceiling_height']} Door={arch['door_height']} | Pal={arch['palette_id']} | +Z UP",
        fill=(148, 163, 184),
        font=font,
    )

    verts: list[list[int]] = arch["vertices"]  # type: ignore[assignment]
    if not verts:
        draw.text((20, 60), "NO FLOOR GEOMETRY", fill=(248, 113, 113), font=font)
        im.save(out_path)
        return

    all_x = [v[0] for v in verts]
    all_z = [v[1] for v in verts]
    if placed:
        all_x.extend(int(o["local_x"]) for o in placed)
        all_z.extend(int(o["local_z"]) for o in placed)

    min_x, max_x = min(all_x), max(all_x)
    min_z, max_z = min(all_z), max(all_z)
    span = max(max_x - min_x, max_z - min_z, 80)
    pad = span * 0.14
    span_p = span + 2.0 * pad
    mx, mz = (min_x + max_x) / 2.0, (min_z + max_z) / 2.0
    vx0, vy0, vp = 24, 48, 432
    sc = vp / span_p

    def w2p(wx: float, wz: float) -> tuple[float, float]:
        return vx0 + (wx - (mx - span_p / 2.0)) * sc, vy0 + ((mz + span_p / 2.0) - wz) * sc

    draw.rectangle([vx0, vy0, vx0 + vp, vy0 + vp], fill=(17, 22, 31), outline=(45, 58, 78), width=1)

    # Door / Lift shaft box
    dbox = arch.get("door_lift_box")
    if dbox:
        x0, z0, x1, z1 = dbox  # type: ignore[misc]
        p0 = w2p(min(x0, x1), max(z0, z1))
        p1 = w2p(max(x0, x1), min(z0, z1))
        draw.rectangle([p0[0], p0[1], p1[0], p1[1]], fill=(20, 83, 45), outline=(74, 222, 128), width=2)

    # Walls & Portals
    for w in arch["walls"]:  # type: ignore[attr-defined]
        p0 = w2p(*verts[w["v0"]])
        p1 = w2p(*verts[w["v1"]])
        hx = w["color"]["css"]  # type: ignore[index]
        rgb = tuple(int(hx[i : i + 2], 16) for i in (1, 3, 5))
        if w["kind"] == "portal":
            draw.line([p0, p1], fill=(56, 189, 248), width=2)
        else:
            col = _blend(rgb, (255, 255, 255), 0.85)
            draw.line([p0, p1], fill=col, width=3)

    # Placed objects with facing arrows
    if placed:
        for o in placed:
            px, py = w2p(float(o["local_x"]), float(o["local_z"]))
            yaw_rad = float(o["yaw_1024"]) * 2.0 * math.pi / 1024.0
            # Damocles yaw: 0=-Z(S), 256=-X(W), 512=+Z(N), 768=+X(E)
            dx = -math.sin(yaw_rad)
            dz = -math.cos(yaw_rad)
            ax, ay = px + dx * 16.0, py - dz * 16.0
            draw.line([(px, py), (ax, ay)], fill=(250, 204, 21), width=2)
            draw.ellipse([px - 5, py - 5, px + 5, py + 5], fill=(245, 158, 11), outline=(254, 240, 138), width=1)
            lbl = f"{o['name']} (Y={o['y']})"
            draw.text((px + 7, py - 6), lbl[:28], fill=(254, 240, 138), font=font)

    # Footer color swatches
    draw.rectangle([0, H - 22, W, H], fill=(22, 27, 36))
    draw.rectangle([10, H - 17, 22, H - 5], fill=fl_css, outline=(148, 163, 184))
    draw.text((28, H - 17), f"Floor {arch['floor_color']['st']}  |  Yellow arrow = Object facing (yaw)", fill=(148, 163, 184), font=font)  # type: ignore[index]
    im.save(out_path)


def write_html(data: dict[str, object]) -> Path:
    archetypes: dict[str, dict[str, object]] = data["archetypes"]  # type: ignore[assignment]
    wrappers: dict[str, dict[str, object]] = data["wrappers"]  # type: ignore[assignment]
    buildings: list[dict[str, object]] = data["buildings"]  # type: ignore[assignment]

    with_objs = sum(1 for b in buildings if b["placed_objects"])
    multi_cnt = sum(1 for b in buildings if b["is_multi_floor"])

    cards = []
    for b in buildings:
        if not b["plan_file"]:
            continue
        objs: list[dict[str, object]] = b["placed_objects"]  # type: ignore[assignment]
        badges = []
        if b["is_multi_floor"]:
            wid = str(b["wrapper_id"])
            nfl = len(wrappers[wid]["floors"])  # type: ignore[index]
            badges.append(f'<span class="badge lift">MULTI-FLOOR ({nfl}F)</span>')
        else:
            badges.append(f'<span class="badge arch">ARCH #{b["archetype_id"]}</span>')
        if objs:
            badges.append(f'<span class="badge obj">{len(objs)} OBJECT(S)</span>')

        obj_rows = ""
        if objs:
            lis = "".join(
                f"<li><code>{html.escape(str(o['name']))}</code> @ <code>({o['local_x']}, Y={o['y']}, {o['local_z']})</code> yaw=<code>{o['yaw_deg']}°</code></li>"
                for o in objs
            )
            obj_rows = f'<ul class="objlist">{lis}</ul>'

        sblob = f"{b['planet']} {b['island']} {b['name']} {b['sector']} {' '.join(str(o['name']) for o in objs)}".lower()
        cards.append(
            f"""
      <article class="card" data-multi="{1 if b['is_multi_floor'] else 0}" data-objs="{1 if objs else 0}" data-search="{html.escape(sblob)}">
        <a href="{html.escape(str(b['plan_file']))}" target="_blank">
          <img loading="lazy" src="{html.escape(str(b['plan_file']))}" alt="{html.escape(str(b['name']))}">
        </a>
        <div class="meta">
          <div class="title-row">
            <h3>{html.escape(str(b['name']))}</h3>
            <div class="badges">{''.join(badges)}</div>
          </div>
          <div class="sub">{html.escape(str(b['planet']))} / {html.escape(str(b['island']))} <code>{b['sector']}</code> &middot; Interior ID #{b['interior_id']}</div>
          {obj_rows}
        </div>
      </article>"""
        )

    page = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Damocles — Building Interiors, Lifts &amp; Object Layouts</title>
<style>
  :root {{ --bg:#0e1116; --card:#171c24; --border:#2a3240; --text:#e6edf3; --muted:#94a3b8; --accent:#38bdf8; }}
  * {{ box-sizing:border-box; }}
  body {{ margin:0; font-family:system-ui,-apple-system,sans-serif; background:var(--bg); color:var(--text); }}
  header {{ position:sticky; top:0; z-index:10; background:#12161e; border-bottom:1px solid var(--border); padding:14px 20px; }}
  h1 {{ margin:0; font-size:20px; }}
  .stats {{ color:var(--muted); font-size:13px; margin-top:4px; }}
  .controls {{ display:flex; flex-wrap:wrap; gap:8px; margin-top:12px; align-items:center; }}
  input[type=search] {{ background:#0b0e13; color:var(--text); border:1px solid var(--border); border-radius:6px; padding:7px 11px; min-width:260px; font-size:13px; }}
  .fbtn {{ background:#1e2633; color:var(--text); border:1px solid var(--border); border-radius:6px; padding:6px 10px; cursor:pointer; font-size:12px; }}
  .fbtn.active {{ background:#0369a1; border-color:var(--accent); }}
  main {{ padding:18px 20px 48px; display:grid; grid-template-columns:repeat(auto-fill, minmax(340px, 1fr)); gap:16px; }}
  .card {{ background:var(--card); border:1px solid var(--border); border-radius:8px; overflow:hidden; display:flex; flex-direction:column; }}
  .card img {{ width:100%; height:auto; display:block; background:#000; border-bottom:1px solid var(--border); }}
  .meta {{ padding:12px 14px; }}
  .title-row {{ display:flex; justify-content:space-between; align-items:flex-start; gap:8px; margin-bottom:6px; }}
  .title-row h3 {{ margin:0; font-size:15px; }}
  .sub {{ color:var(--muted); font-size:12px; margin-bottom:8px; }}
  .badges {{ display:flex; flex-wrap:wrap; gap:4px; }}
  .badge {{ font-size:10px; font-weight:700; padding:2px 6px; border-radius:4px; white-space:nowrap; }}
  .badge.lift {{ background:#166534; color:#bbf7d0; }}
  .badge.arch {{ background:#1e3a8a; color:#bfdbfe; }}
  .badge.obj {{ background:#854d0e; color:#fef08a; }}
  .objlist {{ margin:6px 0 0; padding-left:16px; font-size:11px; color:#cbd5e1; }}
</style>
</head>
<body>
<header>
  <h1>Damocles — Building Interiors, Lifts &amp; Object Layouts</h1>
  <div class="stats">{len(archetypes)} floor archetypes | {len(wrappers)} multi-floor/lift wrappers | {len(buildings)} enterable buildings ({with_objs} with placed objects) | <span id="visCount">{len(cards)}</span> shown | <a style="color:#38bdf8;" href="../object_atlas/index.html">Objects</a> &middot; <a style="color:#38bdf8;" href="../atlas/index.html">Buildings</a> &middot; <a style="color:#38bdf8;" href="../maps/index.html">Maps</a></div>
  <div class="controls">
    <input id="q" type="search" placeholder="Search planet, building, sector, object (AUTHOR)...">
    <button class="fbtn active" id="btnAll">All Mapped ({len(cards)})</button>
    <button class="fbtn" id="btnObjs">Has Placed Objects ({with_objs})</button>
    <button class="fbtn" id="btnMulti">Multi-Floor / Lift ({multi_cnt})</button>
  </div>
</header>
<main id="grid">{"".join(cards)}</main>
<script>
const cards = [...document.querySelectorAll('.card')];
const qEl = document.getElementById('q');
const visEl = document.getElementById('visCount');
let onlyObjs = false, onlyMulti = false;
function apply() {{
  const q = qEl.value.trim().toLowerCase();
  let shown = 0;
  for (const c of cards) {{
    const ok = (!onlyObjs || c.dataset.objs === '1')
      && (!onlyMulti || c.dataset.multi === '1')
      && (!q || c.dataset.search.includes(q));
    c.style.display = ok ? '' : 'none';
    if (ok) shown++;
  }}
  visEl.textContent = shown;
}}
document.getElementById('btnAll').addEventListener('click', () => {{ onlyObjs = false; onlyMulti = false; apply(); }});
document.getElementById('btnObjs').addEventListener('click', () => {{ onlyObjs = !onlyObjs; apply(); }});
document.getElementById('btnMulti').addEventListener('click', () => {{ onlyMulti = !onlyMulti; apply(); }});
qEl.addEventListener('input', apply);
</script>
</body>
</html>
"""
    out = OUT_DIR / "index.html"
    out.write_text(page, encoding="utf-8")
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description="Extract Damocles building interiors, lifts, and object layouts")
    ap.add_argument("--json-only", action="store_true", help="Skip rendering floorplan PNGs")
    args = ap.parse_args()

    ram = RAM_DUMP.read_bytes()
    data = extract_all(ram)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    PLANS_DIR.mkdir(parents=True, exist_ok=True)

    archetypes: dict[str, dict[str, object]] = data["archetypes"]  # type: ignore[assignment]
    wrappers: dict[str, dict[str, object]] = data["wrappers"]  # type: ignore[assignment]
    buildings: list[dict[str, object]] = data["buildings"]  # type: ignore[assignment]

    if not args.json_only:
        for aid_s, arch in archetypes.items():
            render_floorplan(arch, OUT_DIR / str(arch["plan_file"]), f"Floor Archetype #{aid_s}")
        for b in buildings:
            if b["placed_objects"] and b["archetype_id"] is not None:
                arch = archetypes[str(b["archetype_id"])]
                render_floorplan(
                    arch,
                    OUT_DIR / str(b["plan_file"]),
                    f"{b['planet']} / {b['island']} {b['sector']} — {b['name']}",
                    placed=b["placed_objects"],  # type: ignore[arg-type]
                )

    json_path = OUT_DIR / "interiors.json"
    json_path.write_text(json.dumps(data, indent=2), encoding="utf-8")
    html_path = write_html(data)
    with_objs = sum(1 for b in buildings if b["placed_objects"])
    print(f"Extracted {len(archetypes)} floor archetypes, {len(wrappers)} multi-floor wrappers, {len(buildings)} enterable buildings ({with_objs} with placed objects).")
    print(f"Wrote {html_path} and {json_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
