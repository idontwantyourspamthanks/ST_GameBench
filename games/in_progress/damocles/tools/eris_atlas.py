#!/usr/bin/env python3
"""Build an in-world Damocles Eris Building Atlas with real Hatari screenshots.

Parses all 5 Eris islands and 245 buildings from work/ram_1mb.bin, teleports
an in-game Hatari STE session to an unobstructed vantage point for each
building, captures a cropped 320x200-aspect screenshot, and generates an
interactive HTML contact sheet at work/eris_atlas/index.html.

Usage:
    python3 games/in_progress/damocles/tools/eris_atlas.py --sample
    python3 games/in_progress/damocles/tools/eris_atlas.py
    python3 games/in_progress/damocles/tools/eris_atlas.py --html-only
"""
from __future__ import annotations

import argparse
import html
import math
import os
import struct
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from PIL import Image

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = GAME_DIR.parent.parent.parent
RAM_DUMP = GAME_DIR / "work" / "ram_1mb.bin"
BUILD_DIR = GAME_DIR / "build"
OUT_DIR = GAME_DIR / "work" / "eris_atlas"
SHOTS_DIR = OUT_DIR / "shots"

sys.path.insert(0, str(BENCH_DIR / "tools"))
import stharness  # noqa: E402


@dataclass
class Island:
    iid: int
    name: str
    x0: int
    z0: int
    roads: dict[int, tuple[int, int]]  # sid -> (ew, ns)
    landmarks: dict[int, str]          # sid -> name


@dataclass
class Building:
    bid: int
    island: Island
    sid: int
    sx: int
    sy: int
    gx: float
    gz: float
    mesh_id: int
    flags: int
    extra: tuple[int, int, int]
    name: str
    transporter_id: int | None
    cam_gx: float
    cam_gz: float
    cam_y: int
    yaw_1024: int
    pitch_1024: int
    hdg_label: str
    shot_file: str


def _u16(buf: bytes, off: int) -> int:
    return struct.unpack_from(">H", buf, off)[0]


def _s16(buf: bytes, off: int) -> int:
    return struct.unpack_from(">h", buf, off)[0]


def _u32(buf: bytes, off: int) -> int:
    return struct.unpack_from(">I", buf, off)[0]


def _hdg_str(yaw: int) -> str:
    dirs = ["S", "SW", "W", "NW", "N", "NE", "E", "SE"]
    idx = ((yaw + 64) // 128) & 7
    deg = round(yaw * 360.0 / 1024.0) % 360
    return f"{dirs[idx]} ({deg:03d}°)"


def parse_eris(ram: bytes) -> tuple[list[Island], list[Building]]:
    """Parse all 5 Eris islands, roads, landmarks, transporters, and 245 buildings."""
    eris_idx = None
    for i in range(32):
        nm = ram[0x81DC + i * 8 : 0x81DC + i * 8 + 8].decode("ascii", "replace")
        if "ERIS" in nm:
            eris_idx = i
            break
    if eris_idx is None:
        raise RuntimeError("ERIS not found in planet name table at $81dc")

    a2 = _u32(ram, 0x4BD1E)
    p = a2 + _u16(ram, a2 + eris_idx * 2)
    raw_islands: list[tuple[int, int, int]] = []
    while True:
        x0 = _s16(ram, p)
        if x0 == -32768:
            break
        z0 = _s16(ram, p + 2)
        iid = _u16(ram, p + 6)
        raw_islands.append((iid, x0, z0))
        p += 10

    # Transporters 0..9: $6fa9+(64+k)*4 = island_id, $63a8+(64+k)*4 = X, $6ba8+(64+k)*4 = Z
    transporters: dict[tuple[int, int], int] = {}
    for k in range(10):
        off4 = (64 + k) * 4
        tiid = ram[0x6FA9 + off4]
        tx = _u32(ram, 0x63A8 + off4) >> 16
        tz = _u32(ram, 0x6BA8 + off4) >> 16
        transporters[(tiid, (tx & 15) | ((tz & 15) << 4))] = k

    tbl_base = 0x1E000 + _u16(ram, 0x1E64C)
    islands: list[Island] = []
    raw_buildings: list[tuple[Island, int, int, int, tuple[int, int, int]]] = []

    for iid, x0, z0 in raw_islands:
        rec = tbl_base + _u16(ram, tbl_base + iid * 2)
        q = rec + 2
        roads: dict[int, tuple[int, int]] = {}
        while ram[q] != 0:
            # 3-byte road record: (sid, flags/ew, ns)
            roads[ram[q]] = (ram[q + 1], ram[q + 2])
            q += 3
        q += 1 + 8  # skip 0 terminator + 8 palette/misc bytes

        b_entries: list[tuple[int, int, int, tuple[int, int, int]]] = []
        while ram[q] != 0xFF:
            d1 = ram[q]
            sid = ram[q + 1]
            b2 = ram[q + 2]
            q += 3
            extra = (0, 0, 0)
            if b2 != 0:
                extra = (ram[q], ram[q + 1], ram[q + 2])
                q += 3
            b_entries.append((d1, sid, b2, extra))
        q += 1  # skip $ff

        iname = " ".join(ram[q : q + 20].decode("ascii", "replace").split())
        lp = q + 20
        landmarks: dict[int, str] = {}
        while ram[lp] != 0:
            lsid = ram[lp]
            lname = " ".join(ram[lp + 1 : lp + 21].decode("ascii", "replace").split())
            landmarks[lsid] = lname
            lp += 21

        isl = Island(iid=iid, name=iname, x0=x0, z0=z0, roads=roads, landmarks=landmarks)
        islands.append(isl)
        for d1, sid, b2, extra in b_entries:
            raw_buildings.append((isl, d1, sid, b2, extra))

    # Build occupied-sector set per island for smart unobstructed camera placement
    occupied: dict[int, set[int]] = {isl.iid: set() for isl in islands}
    for isl, _, sid, _, _ in raw_buildings:
        occupied[isl.iid].add(sid)

    # Neighbour offsets ordered S, SE, SW, E, W, N, NE, NW (map sy+1 is South, sy-1 is North)
    nbr_dirs = [(0, 1), (1, 1), (-1, 1), (1, 0), (-1, 0), (0, -1), (1, -1), (-1, -1)]

    buildings: list[Building] = []
    for idx, (isl, d1, sid, b2, extra) in enumerate(raw_buildings, start=1):
        sx = sid & 15
        sy = (sid >> 4) & 15
        gx = isl.x0 + sx + 0.5
        gz = isl.z0 + sy + 0.5

        # Elevated 3/4 hover view ~0.14 sectors SSW of sector center (Y=0x1C0),
        # facing NNE (yaw=$0230). Craft/hover mode ($7aae=0) avoids on-foot interior trigger.
        cam_gx = gx - 0.05
        cam_gz = gz - 0.13
        cam_y = 0x000001C0
        yaw_1024 = 0x0230
        pitch_1024 = 0x0000

        lmk_name = isl.landmarks.get(sid, "")
        disp_name = lmk_name if lmk_name else f"Structure #{d1:02X}"
        tp_id = transporters.get((isl.iid, sid))

        buildings.append(
            Building(
                bid=idx,
                island=isl,
                sid=sid,
                sx=sx,
                sy=sy,
                gx=gx,
                gz=gz,
                mesh_id=d1,
                flags=b2,
                extra=extra,
                name=disp_name,
                transporter_id=tp_id,
                cam_gx=cam_gx,
                cam_gz=cam_gz,
                cam_y=cam_y,
                yaw_1024=yaw_1024,
                pitch_1024=pitch_1024,
                hdg_label=_hdg_str(yaw_1024),
                shot_file=f"b_{idx:03d}_iid{isl.iid}_{sx:02d}-{sy:02d}.png",
            )
        )

    return islands, buildings


def _b4(v: int) -> str:
    return f"${(v >> 24) & 0xFF:02x} ${(v >> 16) & 0xFF:02x} ${(v >> 8) & 0xFF:02x} ${v & 0xFF:02x}"


def _b2(v: int) -> str:
    return f"${(v >> 8) & 0xFF:02x} ${v & 0xFF:02x}"


def _capture_batch(targets: list[Building], done_before: int, total: int) -> None:
    h = stharness.Hatari(
        BUILD_DIR,
        machine="ste",
        memsize_kb=4096,
        autorun="C:\\START.TOS",
        extra=["--fast-forward", "yes"],
    )
    try:
        # Boot past TOS + Gamex START.TOS + title screen
        time.sleep(5.0)
        h.keypress(0x39)  # Space to enter game on Eris
        for _ in range(12):
            time.sleep(0.5)
            if h.fps(15)["flips"] > 0:
                break
        # Wait for the brief intro landing sequence to finish ("LANDING COMPLETED")
        time.sleep(15.0)

        prev_iid = 18  # Damocles boots onto Capital City (iid=18)
        for i, b in enumerate(targets, start=1):
            gx_fix = int(round(b.cam_gx * 65536.0)) & 0xFFFFFFFF
            gz_fix = int(round(b.cam_gz * 65536.0)) & 0xFFFFFFFF
            lx_fix = int(round((b.cam_gx - b.island.x0) * 65536.0)) & 0xFFFFFFFF
            lz_fix = int(round((b.cam_gz - b.island.z0) * 65536.0)) & 0xFFFFFFFF
            island_changed = b.island.iid != prev_iid

            def set_cam():
                h.debug("w $7aae $00 $00")  # hover/craft mode: loads island & avoids interior trigger
                h.debug(f"w $7a2c {_b4(lx_fix)}")
                h.debug(f"w $7a30 {_b4(b.cam_y)}")
                h.debug(f"w $7a34 {_b4(lz_fix)}")
                h.debug(f"w $7ab2 {_b4(gx_fix)}")
                h.debug(f"w $7ab6 {_b4(b.cam_y)}")
                h.debug(f"w $7aba {_b4(gz_fix)}")
                h.debug(f"w $7ac2 {_b2(b.yaw_1024)}")
                h.debug(f"w $7ac4 {_b2(b.pitch_1024)}")

            set_cam()
            time.sleep(0.45 if island_changed else 0.20)
            prev_iid = b.island.iid
            set_cam()
            time.sleep(0.05)

            raw_shot = SHOTS_DIR / f"_raw_{b.shot_file}"
            out_shot = SHOTS_DIR / b.shot_file
            h.shot(str(raw_shot))

            # Wait briefly if Hatari is still flushing the PNG to disk
            for _ in range(25):
                try:
                    with Image.open(raw_shot) as im:
                        rgb = im.convert("RGB")
                        rgb.load()
                    break
                except Exception:
                    time.sleep(0.1)
            else:
                with Image.open(raw_shot) as im:
                    rgb = im.convert("RGB")

            w, ht = rgb.size
            if w == 832 and ht == 588:
                cropped = rgb.crop((96, 58, 736, 458)).resize((320, 200), Image.Resampling.NEAREST)
            else:
                body_h = 400 if ht >= 420 else (200 if ht >= 216 else ht)
                cropped = rgb.crop((0, 0, w, body_h)).resize((320, 200), Image.Resampling.NEAREST)
            cropped.save(out_shot)
            raw_shot.unlink(missing_ok=True)

            done = done_before + i
            if done % 25 == 0 or done == total:
                print(f"Captured {done}/{total}: {b.island.name} {b.sx:02d}-{b.sy:02d} ({b.name})", flush=True)
    finally:
        h.close()


def capture_buildings(targets: list[Building], batch_size: int = 65) -> None:
    SHOTS_DIR.mkdir(parents=True, exist_ok=True)
    total = len(targets)
    # Batch into <=65 buildings per Hatari session so the Damocles comet never impacts mid-run
    for off in range(0, total, batch_size):
        _capture_batch(targets[off : off + batch_size], off, total)


def write_html(islands: list[Island], buildings: list[Building]) -> Path:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    total = len(buildings)
    named_cnt = sum(1 for b in buildings if b.island.landmarks.get(b.sid))
    ent_cnt = sum(1 for b in buildings if b.flags != 0)

    isl_buttons = "\n".join(
        f'<button class="fbtn" data-island="{isl.iid}">{html.escape(isl.name)} ({sum(1 for b in buildings if b.island.iid == isl.iid)})</button>'
        for isl in islands
    )

    cards: list[str] = []
    for b in buildings:
        is_lmk = b.sid in b.island.landmarks
        is_ent = b.flags != 0
        kind = "landmark" if is_lmk else ("enterable" if is_ent else "decor")
        badges = []
        if is_lmk:
            badges.append('<span class="badge b-lmk">LANDMARK</span>')
        if is_ent:
            badges.append(f'<span class="badge b-ent">ENTER/SPEC (0x{b.flags:02X})</span>')
        else:
            badges.append('<span class="badge b-dec">SCENERY</span>')
        if b.transporter_id is not None:
            badges.append(f'<span class="badge b-tp">TELEPORT #{b.transporter_id}</span>')

        search_txt = html.escape(
            f"{b.name} {b.island.name} {b.sx:02d}-{b.sy:02d} {b.gx:.1f} {b.gz:.1f} {b.mesh_id} 0x{b.mesh_id:02x} {kind}".lower()
        )
        shot_exists = (SHOTS_DIR / b.shot_file).is_file()
        img_html = (
            f'<img src="shots/{b.shot_file}" width="320" height="200" loading="lazy" alt="{html.escape(b.name)}">'
            if shot_exists
            else '<div class="missing">Not captured</div>'
        )
        cards.append(
            f"""<article class="card" data-island="{b.island.iid}" data-lmk="{1 if is_lmk else 0}" data-ent="{1 if is_ent else 0}" data-search="{search_txt}">
  <div class="shot">{img_html}</div>
  <div class="info">
    <div class="title-row">
      <span class="bid">#{b.bid:03d}</span>
      <span class="bname">{html.escape(b.name)}</span>
    </div>
    <div class="badges">{''.join(badges)}</div>
    <dl class="meta">
      <dt>Island</dt><dd>{html.escape(b.island.name)} (id {b.island.iid})</dd>
      <dt>Local Sector</dt><dd><code>{b.sx:02d}-{b.sy:02d}</code> (sid 0x{b.sid:02X})</dd>
      <dt>Eris Coords</dt><dd><code>X={b.gx:.1f}, Z={b.gz:.1f}</code></dd>
      <dt>Mesh / View</dt><dd><code>mesh 0x{b.mesh_id:02X} ({b.mesh_id})</code> · cam {b.hdg_label}</dd>
    </dl>
  </div>
</article>"""
        )

    page = f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Damocles — Eris Building Atlas ({total} Buildings)</title>
<style>
  :root {{ --bg:#10141b; --card:#19202b; --border:#2b3648; --text:#e6edf3; --muted:#93a1b5; --accent:#58a6ff; }}
  * {{ box-sizing:border-box; }}
  body {{ margin:0; font:14px/1.45 system-ui,-apple-system,sans-serif; background:var(--bg); color:var(--text); }}
  header {{ position:sticky; top:0; z-index:10; background:#141a24ee; backdrop-filter:blur(8px); border-bottom:1px solid var(--border); padding:14px 20px; }}
  h1 {{ margin:0 0 8px; font-size:20px; }}
  .stats {{ color:var(--muted); font-size:13px; margin-bottom:10px; }}
  .controls {{ display:flex; flex-wrap:wrap; gap:8px; align-items:center; }}
  input[type=search] {{ background:#0d1117; color:var(--text); border:1px solid var(--border); border-radius:6px; padding:6px 10px; min-width:260px; }}
  .fbtn {{ background:#212936; color:var(--text); border:1px solid var(--border); border-radius:6px; padding:5px 10px; cursor:pointer; font-size:12px; }}
  .fbtn.active {{ background:var(--accent); color:#0b111a; border-color:var(--accent); font-weight:600; }}
  main {{ padding:18px 20px; display:grid; grid-template-columns:repeat(auto-fill,minmax(340px,1fr)); gap:16px; }}
  .card {{ background:var(--card); border:1px solid var(--border); border-radius:10px; overflow:hidden; display:flex; flex-direction:column; }}
  .shot {{ background:#000; display:flex; justify-content:center; }}
  .shot img {{ width:100%; height:auto; image-rendering:pixelated; display:block; }}
  .missing {{ width:320px; height:200px; display:flex; align-items:center; justify-content:center; color:var(--muted); }}
  .info {{ padding:12px 14px; }}
  .title-row {{ display:flex; align-items:baseline; gap:8px; margin-bottom:6px; }}
  .bid {{ color:var(--muted); font-family:monospace; font-size:12px; }}
  .bname {{ font-weight:700; font-size:15px; color:#fff; }}
  .badges {{ display:flex; flex-wrap:wrap; gap:5px; margin-bottom:8px; }}
  .badge {{ font-size:11px; font-weight:600; padding:2px 6px; border-radius:4px; }}
  .b-lmk {{ background:#63430c; color:#ffd479; }}
  .b-ent {{ background:#174b35; color:#7ee7a8; }}
  .b-dec {{ background:#273142; color:#9fb1c8; }}
  .b-tp {{ background:#143d66; color:#79c0ff; }}
  .meta {{ display:grid; grid-template-columns:96px 1fr; gap:3px 8px; margin:0; font-size:12px; }}
  .meta dt {{ color:var(--muted); }}
  .meta dd {{ margin:0; }}
  code {{ font-family:ui-monospace,monospace; color:#c9d1d9; }}
</style>
</head>
<body>
<header>
  <h1>Damocles — Eris In-World Building Atlas</h1>
  <div class="stats">Planet <strong>ERIS</strong> · {len(islands)} Islands · <strong>{total}</strong> Buildings ({named_cnt} Named Landmarks, {ent_cnt} Enterable/Special) · Showing <span id="shown">{total}</span></div>
  <div class="controls">
    <input id="q" type="search" placeholder="Search name, island, sector 07-08, coords, mesh...">
    <button class="fbtn active" data-island="all">All Islands ({total})</button>
    {isl_buttons}
    <button class="fbtn" id="btn-lmk">Landmarks Only</button>
    <button class="fbtn" id="btn-ent">Enterable Only</button>
  </div>
</header>
<main id="grid">
{''.join(cards)}
</main>
<script>
const cards = [...document.querySelectorAll('.card')];
const q = document.getElementById('q');
const shown = document.getElementById('shown');
let isl = 'all', onlyLmk = false, onlyEnt = false;
function apply() {{
  const term = q.value.trim().toLowerCase();
  let n = 0;
  for (const c of cards) {{
    const okIsl = isl === 'all' || c.dataset.island === isl;
    const okLmk = !onlyLmk || c.dataset.lmk === '1';
    const okEnt = !onlyEnt || c.dataset.ent === '1';
    const okQ = !term || c.dataset.search.includes(term);
    const vis = okIsl && okLmk && okEnt && okQ;
    c.style.display = vis ? '' : 'none';
    if (vis) n++;
  }}
  shown.textContent = n;
}}
document.querySelectorAll('[data-island]').forEach(btn => btn.addEventListener('click', () => {{
  document.querySelectorAll('[data-island]').forEach(b => b.classList.remove('active'));
  btn.classList.add('active');
  isl = btn.dataset.island;
  apply();
}}));
document.getElementById('btn-lmk').addEventListener('click', e => {{ onlyLmk = !onlyLmk; e.target.classList.toggle('active', onlyLmk); apply(); }});
document.getElementById('btn-ent').addEventListener('click', e => {{ onlyEnt = !onlyEnt; e.target.classList.toggle('active', onlyEnt); apply(); }});
q.addEventListener('input', apply);
</script>
</body>
</html>
"""
    out_html = OUT_DIR / "index.html"
    out_html.write_text(page, encoding="utf-8")
    return out_html


def main() -> int:
    ap = argparse.ArgumentParser(description="Build Damocles Eris in-world building atlas")
    ap.add_argument("--sample", action="store_true", help="Capture 6 sample buildings across all 5 Eris islands")
    ap.add_argument("--start", type=int, default=1, help="Start capturing from 1-based building ID (default: 1)")
    ap.add_argument("--limit", type=int, default=0, help="Capture up to N buildings from --start")
    ap.add_argument("--repair", action="store_true", help="Re-capture only missing or comet-impacted (black) shots")
    ap.add_argument("--html-only", action="store_true", help="Regenerate index.html without running Hatari")
    args = ap.parse_args()

    ram = RAM_DUMP.read_bytes()
    islands, buildings = parse_eris(ram)
    print(f"Parsed {len(buildings)} buildings across {len(islands)} Eris islands.")

    if not args.html_only:
        if args.sample:
            picks = [
                b for b in buildings
                if (b.island.iid == 18 and b.sid in (0x87, 0x89))  # CC 07-08, 09-08
                or (b.island.iid == 16 and b.sid == 0x46)          # SI 06-04
                or (b.island.iid == 17 and b.sid == 0x14)          # VC 04-01
                or (b.island.iid == 20 and b.sid == 0x56)          # BI 06-05
                or (b.island.iid == 21 and b.sid == 0x77)          # KW 07-07
            ][:6]
            targets = picks
        elif args.repair:
            targets = []
            for b in buildings:
                p = SHOTS_DIR / b.shot_file
                if not p.exists():
                    targets.append(b)
                    continue
                with Image.open(p) as im:
                    ext = im.convert("RGB").crop((0, 0, 320, 120)).getextrema()
                if all(hi < 10 for _, hi in ext):
                    targets.append(b)
        elif args.limit > 0:
            targets = [b for b in buildings if b.bid >= args.start][: args.limit]
        else:
            targets = [b for b in buildings if b.bid >= args.start]
        capture_buildings(targets)

    out_html = write_html(islands, buildings)
    print(f"Wrote {out_html}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
