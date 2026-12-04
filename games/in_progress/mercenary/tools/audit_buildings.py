#!/usr/bin/env python3
"""Render side-by-side Wireframe vs Filled contact sheets for every unique structure in E3 and S3."""
from __future__ import annotations

import html
import math
import struct
import sys
from collections import Counter, defaultdict
from pathlib import Path
from PIL import Image, ImageDraw

GAME_DIR = Path(__file__).resolve().parent.parent
EXTRACTED_DIR = GAME_DIR / "work" / "extracted"
AUDIT_DIR = GAME_DIR / "work" / "audit"

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gen_map_data  # noqa: E402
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
    used_verts = {v for e in b_edges for v in e}
    if not used_verts:
        used_verts = set(range(min(lim, len(verts))))
    xs = [verts[v][0] for v in used_verts]
    ys = [verts[v][1] for v in used_verts]
    zs = [verts[v][2] for v in used_verts]
    cx = (min(xs) + max(xs)) * 0.5
    cy = (min(ys) + max(ys)) * 0.5
    cz = (min(zs) + max(zs)) * 0.5
    rad = max(8.0, math.sqrt((max(xs) - min(xs)) ** 2 + (max(ys) - min(ys)) ** 2 + (max(zs) - min(zs)) ** 2) * 0.5)
    dist = rad * 2.7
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
        if len(pts2) < 2:
            continue
        if len(pts2) == 2:
            avg_z = sum(cam_pts[v][2] for v in v_list) / 2.0
            if cidx == 8:
                avg_z -= 0.1  # keep white emblem strokes in front of coplanar billboard backing
            poly_list.append((avg_z, pts2, VP_PAL[cidx]))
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
        if len(pts2) == 2:
            draw.line(pts2, fill=rgb, width=1)
        else:
            draw.polygon(pts2, fill=rgb)
    return img


def audit_game(tag: str) -> list[dict]:
    data = (EXTRACTED_DIR / f"{tag.upper()}3").read_bytes()
    offs = [struct.unpack_from(">H", data, 0x400 + i * 2)[0] for i in range(256)]
    off_counts = Counter(o for o in offs if o != 0)
    off_sids: dict[int, list[int]] = defaultdict(list)
    for sid, off in enumerate(offs):
        if off != 0:
            off_sids[off].append(sid)

    surf_names = gen_map_data.SURF_NAMES.get(f"{tag}3", {})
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
        b_faces = [f for f in faces if (f[1] & 0x3F) != 1]
        c_raw = [
            (cyc[i], cyc[(i + 1) % len(cyc)])
            for cyc, _ in b_faces
            for i in range(len(cyc))
        ]
        c_set = {(min(u, v), max(u, v)) for u, v in gen_polys.subdivide_collinear_edges(st["verts"][:lim], c_raw)}
        cov_cnt = len(b_set & c_set)
        tot_cnt = len(b_set)
        if tot_cnt == 0:
            continue
        all_sids = off_sids[off]
        all_locs = [f"{s & 15:02d}-{s >> 4:02d}" for s in all_sids]
        landmarks = [surf_names[s] for s in all_sids if s in surf_names]
        records.append({
            "tag": tag,
            "game": "Escape From Targ (E3)" if tag == "e" else "The Second City (S3)",
            "sid": sid,
            "loc": all_locs[0],
            "all_locs": all_locs,
            "landmarks": landmarks,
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


ANGLES: list[tuple[str, float, float]] = [
    ("NE (35°)", 35.0, -26.0),
    ("SE (125°)", 125.0, -26.0),
    ("SW (215°)", 215.0, -26.0),
    ("NW (305°)", 305.0, -26.0),
]


def save_html_report(all_records: list[dict]) -> Path:
    """Generate an interactive HTML contact sheet with per-object cards, 4 angles (wire + solid), IDs & locations."""
    AUDIT_DIR.mkdir(parents=True, exist_ok=True)
    thumbs_dir = AUDIT_DIR / "thumbs"
    thumbs_dir.mkdir(parents=True, exist_ok=True)

    tw, th = 180, 124
    cards_html: list[str] = []

    for obj_id, rec in enumerate(all_records, start=1):
        rec["obj_id"] = obj_id
        tag = rec["tag"]
        cov_pct = 100.0 * rec["ratio"]
        cov_cls = "cov-ok" if cov_pct >= 99.5 else ("cov-warn" if cov_pct >= 75.0 else "cov-bad")

        # Location summary
        all_locs = rec["all_locs"]
        primary_loc = all_locs[0]
        extra_locs = all_locs[1:]
        if len(extra_locs) > 6:
            extra_str = ", ".join(extra_locs[:6]) + f" (+{len(extra_locs) - 6} more)"
        else:
            extra_str = ", ".join(extra_locs)
        all_locs_title = ", ".join(all_locs)
        lmk_str = f" — {', '.join(rec['landmarks'])}" if rec["landmarks"] else ""

        views_html: list[str] = []
        for a_idx, (a_label, yaw, pitch) in enumerate(ANGLES):
            w_name = f"obj_{obj_id:03d}_{tag}_a{a_idx}_w.png"
            s_name = f"obj_{obj_id:03d}_{tag}_a{a_idx}_s.png"
            render_tile(rec["st"], rec["faces"], yaw, pitch, False, tw, th).save(thumbs_dir / w_name)
            render_tile(rec["st"], rec["faces"], yaw, pitch, True, tw, th).save(thumbs_dir / s_name)
            views_html.append(
                f"""<div class="angle-pair">
                  <div class="angle-hdr">{html.escape(a_label)}</div>
                  <div class="pair-imgs">
                    <figure><img src="thumbs/{w_name}" width="{tw}" height="{th}" loading="lazy" alt="Object {obj_id} wireframe {a_label}"><figcaption>Wireframe</figcaption></figure>
                    <figure><img src="thumbs/{s_name}" width="{tw}" height="{th}" loading="lazy" alt="Object {obj_id} solid {a_label}"><figcaption>Solid</figcaption></figure>
                  </div>
                </div>"""
            )

        search_blob = html.escape(
            f"object {obj_id} #{obj_id} {tag}3 {rec['game']} {' '.join(all_locs)} 0x{rec['off']:04x} {' '.join(rec['landmarks'])}".lower()
        )
        badge_cls = "badge-e" if tag == "e" else "badge-s"
        extra_html = (
            f' <span class="extra-locs" title="{html.escape(all_locs_title)}">(also: {html.escape(extra_str)})</span>'
            if extra_locs
            else ""
        )

        cards_html.append(
            f"""<section class="card" id="obj-{obj_id}" data-id="{obj_id}" data-game="{tag}" data-cov="{rec['ratio']:.6f}" data-count="{rec['count']}" data-search="{search_blob}">
              <header class="card-hdr">
                <div class="card-title">
                  <a class="obj-id" href="#obj-{obj_id}">Object {obj_id}</a>
                  <span class="badge {badge_cls}">{html.escape(rec['game'])}</span>
                  <span class="meta">off=<code>0x{rec['off']:04x}</code> · faces={rec['b_faces']} · verts={rec['st']['n_verts']} · used ×{rec['count']}</span>
                  <span class="cov {cov_cls}">cov {rec['cov']}/{rec['tot']} ({cov_pct:.0f}%)</span>
                </div>
                <div class="card-loc">
                  <strong>Find in game:</strong> Sector <code>{html.escape(primary_loc)}</code>{html.escape(lmk_str)}{extra_html}
                </div>
              </header>
              <div class="views-grid">
                {''.join(views_html)}
              </div>
            </section>"""
        )

    e_cnt = sum(1 for r in all_records if r["tag"] == "e")
    s_cnt = sum(1 for r in all_records if r["tag"] == "s")

    page = f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Mercenary 3D Structure Audit ({len(all_records)} Objects)</title>
<style>
  :root {{
    --bg: #111318;
    --card: #1a1e26;
    --border: #2c3342;
    --text: #e6ebf5;
    --muted: #9aa5b8;
    --accent: #f59e0b;
    --e-col: #2563eb;
    --s-col: #7c3aed;
  }}
  * {{ box-sizing: border-box; }}
  body {{
    margin: 0;
    font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif;
    background: var(--bg);
    color: var(--text);
    line-height: 1.4;
  }}
  .topbar {{
    position: sticky;
    top: 0;
    z-index: 10;
    background: rgba(17, 19, 24, 0.96);
    backdrop-filter: blur(6px);
    border-bottom: 1px solid var(--border);
    padding: 12px 20px;
    display: flex;
    flex-wrap: wrap;
    gap: 12px;
    align-items: center;
    justify-content: space-between;
  }}
  .topbar h1 {{
    margin: 0;
    font-size: 18px;
    font-weight: 700;
  }}
  .controls {{
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
    align-items: center;
  }}
  button, select, input[type="search"] {{
    background: #232834;
    color: var(--text);
    border: 1px solid var(--border);
    border-radius: 6px;
    padding: 6px 10px;
    font-size: 13px;
  }}
  button {{ cursor: pointer; }}
  button.active {{
    background: var(--accent);
    color: #111;
    border-color: var(--accent);
    font-weight: 700;
  }}
  input[type="search"] {{ width: 220px; }}
  .count-pill {{ color: var(--muted); font-size: 13px; }}
  main {{
    max-width: 1640px;
    margin: 0 auto;
    padding: 18px 20px 60px;
    display: flex;
    flex-direction: column;
    gap: 18px;
  }}
  .card {{
    background: var(--card);
    border: 1px solid var(--border);
    border-radius: 10px;
    padding: 14px 16px;
  }}
  .card-hdr {{
    display: flex;
    flex-direction: column;
    gap: 6px;
    margin-bottom: 12px;
    padding-bottom: 10px;
    border-bottom: 1px solid var(--border);
  }}
  .card-title {{
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 10px;
  }}
  .obj-id {{
    font-size: 18px;
    font-weight: 800;
    color: var(--accent);
    text-decoration: none;
  }}
  .obj-id:hover {{ text-decoration: underline; }}
  .badge {{
    font-size: 12px;
    font-weight: 700;
    padding: 2px 8px;
    border-radius: 999px;
    color: #fff;
  }}
  .badge-e {{ background: var(--e-col); }}
  .badge-s {{ background: var(--s-col); }}
  .meta {{ color: var(--muted); font-size: 13px; }}
  .cov {{
    margin-left: auto;
    font-size: 12px;
    font-weight: 700;
    padding: 2px 8px;
    border-radius: 6px;
  }}
  .cov-ok {{ background: #14532d; color: #86efac; }}
  .cov-warn {{ background: #78350f; color: #fde68a; }}
  .cov-bad {{ background: #7f1d1d; color: #fca5a5; }}
  .card-loc {{ font-size: 13px; color: #d5dce8; }}
  .extra-locs {{ color: var(--muted); font-size: 12px; }}
  code {{
    background: #111318;
    border: 1px solid #2b3240;
    border-radius: 4px;
    padding: 1px 5px;
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 12px;
    color: #93c5fd;
  }}
  .views-grid {{
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(376px, 1fr));
    gap: 12px;
  }}
  .angle-pair {{
    background: #12151c;
    border: 1px solid #252b38;
    border-radius: 8px;
    padding: 8px;
  }}
  .angle-hdr {{
    font-size: 12px;
    font-weight: 700;
    color: var(--muted);
    margin-bottom: 6px;
    text-align: center;
  }}
  .pair-imgs {{
    display: flex;
    gap: 8px;
    justify-content: center;
  }}
  figure {{
    margin: 0;
    text-align: center;
  }}
  figure img {{
    display: block;
    border: 1px solid #2e3545;
    border-radius: 4px;
    image-rendering: pixelated;
  }}
  figcaption {{
    font-size: 11px;
    color: var(--muted);
    margin-top: 3px;
  }}
</style>
</head>
<body>
<div class="topbar">
  <h1>Mercenary 3D Structure Audit</h1>
  <div class="controls">
    <button class="filter-btn active" data-filter="all">All ({len(all_records)})</button>
    <button class="filter-btn" data-filter="e">Targ / E3 ({e_cnt})</button>
    <button class="filter-btn" data-filter="s">Second City / S3 ({s_cnt})</button>
    <select id="sortSel" title="Sort objects">
      <option value="id">Sort: Object ID</option>
      <option value="cov">Sort: Lowest Coverage First</option>
      <option value="count">Sort: Most Common First</option>
    </select>
    <input id="searchBox" type="search" placeholder="Filter ID, sector (08-08), 0x...">
    <span class="count-pill" id="visCount">Showing {len(all_records)}</span>
  </div>
</div>
<main id="cards">
{''.join(cards_html)}
</main>
<script>
const main = document.getElementById('cards');
const cards = Array.from(main.querySelectorAll('.card'));
const filterBtns = Array.from(document.querySelectorAll('.filter-btn'));
const sortSel = document.getElementById('sortSel');
const searchBox = document.getElementById('searchBox');
const visCount = document.getElementById('visCount');
let curFilter = 'all';

function update() {{
  const q = searchBox.value.trim().toLowerCase();
  const mode = sortSel.value;
  cards.sort((a, b) => {{
    if (mode === 'cov') return parseFloat(a.dataset.cov) - parseFloat(b.dataset.cov) || parseInt(a.dataset.id) - parseInt(b.dataset.id);
    if (mode === 'count') return parseInt(b.dataset.count) - parseInt(a.dataset.count) || parseInt(a.dataset.id) - parseInt(b.dataset.id);
    return parseInt(a.dataset.id) - parseInt(b.dataset.id);
  }});
  let shown = 0;
  for (const c of cards) {{
    const okGame = curFilter === 'all' || c.dataset.game === curFilter;
    const okQ = !q || c.dataset.search.includes(q);
    c.style.display = (okGame && okQ) ? '' : 'none';
    if (okGame && okQ) shown++;
    main.appendChild(c);
  }}
  visCount.textContent = `Showing ${{shown}} / ${{cards.length}}`;
}}

for (const btn of filterBtns) {{
  btn.addEventListener('click', () => {{
    filterBtns.forEach(b => b.classList.remove('active'));
    btn.classList.add('active');
    curFilter = btn.dataset.filter;
    update();
  }});
}}
sortSel.addEventListener('change', update);
searchBox.addEventListener('input', update);
</script>
</body>
</html>
"""
    out_html = AUDIT_DIR / "index.html"
    out_html.write_text(page, encoding="utf-8")
    return out_html


def main() -> None:
    all_recs: list[dict] = []
    for tag in ("e", "s"):
        recs = audit_game(tag)
        all_recs.extend(recs)
        save_sheets(recs, f"{tag}3_sheet", per_sheet=8)
        outliers = sorted(recs, key=lambda r: (r["ratio"], -r["tot"]))[:16]
        save_sheets(outliers, f"outliers_{tag}3", per_sheet=16)
        print(f"=== {tag.upper()}3: {len(recs)} unique building structures ===")
        for r in outliers[:10]:
            print(
                f"  {r['loc']} (off=0x{r['off']:04x}, x{r['count']}): "
                f"cov={r['cov']}/{r['tot']} ({100*r['ratio']:.0f}%), b_faces={r['b_faces']}"
            )
    html_path = save_html_report(all_recs)
    print(f"Saved HTML report ({len(all_recs)} objects) to {html_path}")
    print(f"Saved contact sheets to {AUDIT_DIR}")


if __name__ == "__main__":
    main()
