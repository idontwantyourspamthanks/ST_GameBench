#!/usr/bin/env python3
"""
Damocles (Mercenary II) — Gamma System All-Planets In-World Building Contact Card.

Parses all 23 populated celestial bodies (885 buildings) from work/ram_1mb.bin,
reuses verified Eris shots from work/eris_atlas/shots/ (unless --force),
switches planets/islands/coordinates in headless Hatari STE sessions (parallelized
across <=60-building batches so the Damocles comet never impacts), captures
elevated 3/4 320x200-aspect screenshots, and generates per-planet + master HTML atlases.
"""

from __future__ import annotations

import argparse
import html
import shutil
import struct
import sys
import time
from concurrent.futures import ProcessPoolExecutor, as_completed
from dataclasses import dataclass
from pathlib import Path
from PIL import Image

GAME_DIR = Path(__file__).resolve().parents[1]
BENCH_DIR = GAME_DIR.parents[2]
RAM_DUMP = GAME_DIR / "work" / "ram_1mb.bin"
BUILD_DIR = GAME_DIR / "build"
ERIS_SHOTS_DIR = GAME_DIR / "work" / "eris_atlas" / "shots"
ATLAS_DIR = GAME_DIR / "work" / "atlas"

sys.path.insert(0, str(BENCH_DIR / "tools"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import stharness  # noqa: E402
import planet_maps  # noqa: E402


def _u16(buf: bytes, off: int) -> int:
    return struct.unpack_from(">H", buf, off)[0]


def _u32(buf: bytes, off: int) -> int:
    return struct.unpack_from(">I", buf, off)[0]


def _hex_bytes(val: int, nbytes: int) -> str:
    return " ".join(f"${(val >> (8 * (nbytes - 1 - k))) & 0xFF:02x}" for k in range(nbytes))


def _hdg_str(yaw: int) -> str:
    dirs = ["S", "SW", "W", "NW", "N", "NE", "E", "SE"]
    idx = ((yaw + 64) // 128) & 7
    deg = round(yaw * 360.0 / 1024.0) % 360
    return f"{dirs[idx]} ({deg:03d}°)"


@dataclass
class BuildingTarget:
    pid: int
    planet_name: str
    planet_slug: str
    island: planet_maps.IslandRec
    b: planet_maps.BuildingRec
    bid: int  # 1-based within planet
    gx: float
    gz: float
    cam_gx: float
    cam_gz: float
    cam_y: int
    yaw_1024: int
    pitch_1024: int
    hdg_label: str
    shot_file: str
    out_path: Path


def build_targets(ram: bytes) -> tuple[list[planet_maps.PlanetRec], dict[int, list[BuildingTarget]]]:
    planets, _ = planet_maps.parse_gamma_system(ram)
    by_pid: dict[int, list[BuildingTarget]] = {}
    for pl in planets:
        pslug = planet_maps._slug(pl.name, f"planet_{pl.pid}")
        shots_dir = ATLAS_DIR / pslug / "shots"
        targets: list[BuildingTarget] = []
        bid = 0
        for isl in pl.islands:
            for b in isl.buildings:
                bid += 1
                gx = isl.x0 + b.sx + 0.5
                gz = isl.z0 + b.sy + 0.5
                cam_gx = gx - 0.05
                cam_gz = gz - 0.13
                cam_y = 0x000001C0
                yaw_1024 = 0x0230
                pitch_1024 = 0x0000
                shot_file = f"b_{bid:03d}_iid{isl.iid}_{b.sx:02d}-{b.sy:02d}.png"
                targets.append(
                    BuildingTarget(
                        pid=pl.pid,
                        planet_name=pl.name,
                        planet_slug=pslug,
                        island=isl,
                        b=b,
                        bid=bid,
                        gx=gx,
                        gz=gz,
                        cam_gx=cam_gx,
                        cam_gz=cam_gz,
                        cam_y=cam_y,
                        yaw_1024=yaw_1024,
                        pitch_1024=pitch_1024,
                        hdg_label=_hdg_str(yaw_1024),
                        shot_file=shot_file,
                        out_path=shots_dir / shot_file,
                    )
                )
        if targets:
            by_pid[pl.pid] = targets
    return planets, by_pid


def sync_eris_shots(eris_targets: list[BuildingTarget], force: bool = False) -> int:
    if force or not ERIS_SHOTS_DIR.exists():
        return 0
    copied = 0
    for t in eris_targets:
        src = ERIS_SHOTS_DIR / t.shot_file
        if src.exists() and not t.out_path.exists():
            t.out_path.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, t.out_path)
            copied += 1
    return copied


def _set_planet(h: stharness.Hatari, ram: bytes, pid: int) -> None:
    a0 = pid * 4
    v7918 = _u32(ram, 0x809C + a0)
    sky = _u16(ram, 0x60C2 + a0) & 0x0FFF
    v7948 = _u16(ram, 0x85DC + a0)
    v7946 = _u16(ram, 0x85DE + a0)
    v799a = _u32(ram, 0x5F40 + a0)
    v79a2 = _u32(ram, 0x5FC0 + a0)
    v794a = _u32(ram, 0x865C + a0)
    a2 = _u32(ram, 0x4BD1E)
    isl_tbl = a2 + _u16(ram, a2 + pid * 2)
    midas_flag = 0xFF if pid == 2 else 0x00

    h.debug("w $7aae $00 $01")  # pause flight/ocean checks while switching planet tables
    h.debug(f"w $7ac6 {_hex_bytes(a0, 4)}")
    h.debug(f"w $7918 {_hex_bytes(v7918, 4)}")
    h.debug(f"w $7c88 {_hex_bytes(sky, 2)}")
    h.debug(f"w $7a1a {_hex_bytes(sky, 2)}")
    h.debug(f"w $7946 {_hex_bytes(v7946, 2)} {_hex_bytes(v7948, 2)} {_hex_bytes(v794a, 4)}")
    h.debug(f"w $799a {_hex_bytes(v799a, 4)} {_hex_bytes(0x40, 4)} {_hex_bytes(v79a2, 4)}")
    h.debug(f"w $7a16 {_hex_bytes(isl_tbl, 4)}")
    h.debug(f"w $7a2a ${midas_flag:02x}")
    h.debug("w $794e $ff $ff")


def _capture_batch(batch_idx: int, targets: list[BuildingTarget]) -> tuple[int, int]:
    ram = RAM_DUMP.read_bytes()
    h = stharness.Hatari(
        BUILD_DIR,
        machine="ste",
        memsize_kb=4096,
        autorun="C:\\START.TOS",
        extra=["--fast-forward", "yes"],
    )
    captured = 0
    try:
        time.sleep(5.0)
        h.keypress(0x39)
        for _ in range(12):
            time.sleep(0.5)
            if h.fps(15)["flips"] > 0:
                break
        time.sleep(15.0)

        prev_pid = 11  # Damocles boots on ERIS (pid=11)
        prev_iid = 18  # Capital City (iid=18)

        for i, t in enumerate(targets, start=1):
            t.out_path.parent.mkdir(parents=True, exist_ok=True)
            planet_changed = t.pid != prev_pid
            island_changed = planet_changed or (t.island.iid != prev_iid)

            gx_fix = int(round(t.cam_gx * 65536.0)) & 0xFFFFFFFF
            gz_fix = int(round(t.cam_gz * 65536.0)) & 0xFFFFFFFF
            lx_fix = int(round((t.cam_gx - t.island.x0) * 65536.0)) & 0xFFFFFFFF
            lz_fix = int(round((t.cam_gz - t.island.z0) * 65536.0)) & 0xFFFFFFFF

            def set_cam():
                h.debug(f"w $7a2c {_hex_bytes(lx_fix, 4)} {_hex_bytes(t.cam_y, 4)} {_hex_bytes(lz_fix, 4)}")
                h.debug(f"w $7a92 {_hex_bytes(gx_fix, 4)} {_hex_bytes(t.cam_y, 4)} {_hex_bytes(gz_fix, 4)}")
                h.debug(f"w $7ab2 {_hex_bytes(gx_fix, 4)} {_hex_bytes(t.cam_y, 4)} {_hex_bytes(gz_fix, 4)}")
                h.debug(f"w $7ac2 {_hex_bytes(t.yaw_1024, 2)} {_hex_bytes(t.pitch_1024, 2)}")
                h.debug("w $7a4c $00 $00")
                h.debug("w $78a6 $00 $00")
                h.debug("w $7aae $00 $00")

            if planet_changed:
                _set_planet(h, ram, t.pid)
                prev_pid = t.pid

            set_cam()
            time.sleep(0.65 if planet_changed else (0.45 if island_changed else 0.18))
            prev_iid = t.island.iid
            set_cam()
            time.sleep(0.25 if planet_changed else 0.08)

            raw_shot = t.out_path.parent / f"_raw_{t.shot_file}"
            h.shot(str(raw_shot))

            rgb = None
            for _ in range(25):
                try:
                    with Image.open(raw_shot) as im:
                        rgb = im.convert("RGB")
                        rgb.load()
                    break
                except Exception:
                    time.sleep(0.1)
            if rgb is None:
                raise RuntimeError(f"Timed out waiting for PNG {raw_shot}")

            w, ht = rgb.size
            if w == 832 and ht == 588:
                cropped = rgb.crop((96, 58, 736, 458)).resize((320, 200), Image.Resampling.NEAREST)
            else:
                body_h = 400 if ht >= 420 else (200 if ht >= 216 else ht)
                cropped = rgb.crop((0, 0, w, body_h)).resize((320, 200), Image.Resampling.NEAREST)
            cropped.save(t.out_path)
            raw_shot.unlink(missing_ok=True)
            captured += 1

        print(f"[batch {batch_idx}] Captured {captured}/{len(targets)} ({targets[0].planet_name}..{targets[-1].planet_name})", flush=True)
    finally:
        h.close()
    return batch_idx, captured


def capture_targets(targets: list[BuildingTarget], workers: int = 4, batch_size: int = 60) -> None:
    if not targets:
        return
    by_pid: dict[int, list[BuildingTarget]] = {}
    for t in targets:
        by_pid.setdefault(t.pid, []).append(t)
    batches: list[list[BuildingTarget]] = []
    for ts in by_pid.values():
        for off in range(0, len(ts), batch_size):
            batches.append(ts[off : off + batch_size])
    print(f"Capturing {len(targets)} building(s) in {len(batches)} single-planet batch(es) using {min(workers, len(batches))} worker(s)...", flush=True)
    if workers <= 1 or len(batches) == 1:
        for idx, b in enumerate(batches, start=1):
            _capture_batch(idx, b)
        return

    with ProcessPoolExecutor(max_workers=min(workers, len(batches))) as ex:
        futs = [ex.submit(_capture_batch, idx, b) for idx, b in enumerate(batches, start=1)]
        for fut in as_completed(futs):
            fut.result()


def write_planet_html(planet: planet_maps.PlanetRec, targets: list[BuildingTarget]) -> Path:
    pslug = planet_maps._slug(planet.name, f"planet_{planet.pid}")
    pdir = ATLAS_DIR / pslug
    pdir.mkdir(parents=True, exist_ok=True)

    total = len(targets)
    named_cnt = sum(1 for t in targets if t.b.landmark)
    ent_cnt = sum(1 for t in targets if t.b.flags != 0)

    isl_buttons = "\n        ".join(
        f'<button class="fbtn" data-island="{isl.iid}">{html.escape(isl.name)} ({len(isl.buildings)})</button>'
        for isl in planet.islands
        if isl.buildings
    )

    cards = []
    for t in targets:
        disp_name = t.b.landmark if t.b.landmark else f"Structure #{t.b.mesh_id:02X}"
        badges = []
        if t.b.landmark:
            badges.append('<span class="badge lmk">LANDMARK</span>')
        if t.b.transporter_id is not None:
            badges.append(f'<span class="badge tp">TRANSPORTER #{t.b.transporter_id}</span>')
        if t.b.flags != 0:
            badges.append(f'<span class="badge ent">ENTERABLE ${t.b.flags:02X}</span>')
        else:
            badges.append('<span class="badge dec">SCENERY</span>')

        search_blob = f"{t.planet_name} {t.island.name} {disp_name} {t.b.sx:02d}-{t.b.sy:02d} {t.b.mesh_id:02x}".lower()
        cards.append(
            f"""
      <article class="card" data-island="{t.island.iid}" data-landmark="{1 if t.b.landmark else 0}" data-enterable="{1 if t.b.flags != 0 else 0}" data-search="{html.escape(search_blob)}">
        <a href="shots/{html.escape(t.shot_file)}" target="_blank">
          <img loading="lazy" src="shots/{html.escape(t.shot_file)}" alt="{html.escape(disp_name)}">
        </a>
        <div class="meta">
          <div class="title-row">
            <h3>#{t.bid:03d} — {html.escape(disp_name)}</h3>
            <div class="badges">{''.join(badges)}</div>
          </div>
          <dl>
            <div><dt>Island</dt><dd>{html.escape(t.island.name)} (iid={t.island.iid})</dd></div>
            <div><dt>Sector</dt><dd>{t.b.sx:02d}-{t.b.sy:02d} (sid ${t.b.sid:02X})</dd></div>
            <div><dt>Global ({t.planet_name})</dt><dd>X={t.gx:.1f}, Z={t.gz:.1f}</dd></div>
            <div><dt>Mesh / Extra</dt><dd>#{t.b.mesh_id:02X} / {t.b.extra}</dd></div>
          </dl>
        </div>
      </article>"""
        )

    page = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Damocles — {html.escape(planet.name)} Building Contact Card ({total})</title>
<style>
  :root {{ --bg:#0e1116; --card:#171c24; --border:#2a3240; --text:#e6edf3; --muted:#94a3b8; --accent:#38bdf8; }}
  * {{ box-sizing:border-box; }}
  body {{ margin:0; font-family:system-ui,-apple-system,sans-serif; background:var(--bg); color:var(--text); }}
  header {{ position:sticky; top:0; z-index:10; background:#12161e; border-bottom:1px solid var(--border); padding:14px 20px; }}
  .head-top {{ display:flex; justify-content:space-between; align-items:center; flex-wrap:wrap; gap:12px; }}
  h1 {{ margin:0; font-size:20px; }}
  .stats {{ color:var(--muted); font-size:13px; margin-top:4px; }}
  .navlinks {{ display:flex; gap:8px; }}
  .btn {{ background:#1d4ed8; color:#fff; text-decoration:none; padding:6px 12px; border-radius:6px; font-size:13px; }}
  .controls {{ display:flex; flex-wrap:wrap; gap:8px; margin-top:12px; align-items:center; }}
  input[type=search] {{ background:#0b0e13; color:var(--text); border:1px solid var(--border); border-radius:6px; padding:7px 11px; min-width:250px; font-size:13px; }}
  .fbtn {{ background:#1e2633; color:var(--text); border:1px solid var(--border); border-radius:6px; padding:6px 10px; cursor:pointer; font-size:12px; }}
  .fbtn.active {{ background:#0369a1; border-color:var(--accent); }}
  main {{ padding:18px 20px 48px; display:grid; grid-template-columns:repeat(auto-fill, minmax(330px, 1fr)); gap:16px; }}
  .card {{ background:var(--card); border:1px solid var(--border); border-radius:8px; overflow:hidden; display:flex; flex-direction:column; }}
  .card img {{ width:100%; height:auto; display:block; image-rendering:pixelated; background:#000; border-bottom:1px solid var(--border); }}
  .meta {{ padding:12px 14px; }}
  .title-row {{ display:flex; justify-content:space-between; align-items:flex-start; gap:8px; margin-bottom:10px; }}
  .title-row h3 {{ margin:0; font-size:15px; line-height:1.25; }}
  .badges {{ display:flex; flex-wrap:wrap; gap:4px; justify-content:flex-end; }}
  .badge {{ font-size:10px; font-weight:700; padding:2px 6px; border-radius:4px; white-space:nowrap; }}
  .badge.lmk {{ background:#854d0e; color:#fef08a; }}
  .badge.tp {{ background:#155e75; color:#cffafe; }}
  .badge.ent {{ background:#1e3a8a; color:#bfdbfe; }}
  .badge.dec {{ background:#334155; color:#cbd5e1; }}
  dl {{ margin:0; display:grid; grid-template-columns:1fr 1fr; gap:6px 12px; font-size:12px; }}
  dt {{ color:var(--muted); font-size:11px; }}
  dd {{ margin:0; font-family:ui-monospace,monospace; }}
</style>
</head>
<body>
<header>
  <div class="head-top">
    <div>
      <h1>Damocles — {html.escape(planet.name)} Building Contact Card</h1>
      <div class="stats">{total} buildings across {len([i for i in planet.islands if i.buildings])} island(s) | {named_cnt} named landmarks | {ent_cnt} enterable/special | <span id="visCount">{total}</span> shown</div>
    </div>
    <div class="navlinks">
      <a class="btn" href="../../maps/{pslug}/index.html">Road &amp; Coastline Maps</a>
      <a class="btn" style="background:#334155;" href="../index.html">All Planets</a>
    </div>
  </div>
  <div class="controls">
    <input id="q" type="search" placeholder="Search landmark, sector (07-08), mesh (#1C)...">
    <button class="fbtn active" data-island="all">All ({total})</button>
    {isl_buttons}
    <button class="fbtn" id="btnLmk">Named Landmarks ({named_cnt})</button>
    <button class="fbtn" id="btnEnt">Enterable Only ({ent_cnt})</button>
  </div>
</header>
<main id="grid">{"".join(cards)}</main>
<script>
const cards = [...document.querySelectorAll('.card')];
const qEl = document.getElementById('q');
const visEl = document.getElementById('visCount');
const btnLmk = document.getElementById('btnLmk');
const btnEnt = document.getElementById('btnEnt');
let curIsl = 'all', onlyLmk = false, onlyEnt = false;
function apply() {{
  const q = qEl.value.trim().toLowerCase();
  let shown = 0;
  for (const c of cards) {{
    const ok = (curIsl === 'all' || c.dataset.island === curIsl)
      && (!onlyLmk || c.dataset.landmark === '1')
      && (!onlyEnt || c.dataset.enterable === '1')
      && (!q || c.dataset.search.includes(q));
    c.style.display = ok ? '' : 'none';
    if (ok) shown++;
  }}
  visEl.textContent = shown;
}}
document.querySelectorAll('.fbtn[data-island]').forEach(b => b.addEventListener('click', () => {{
  document.querySelectorAll('.fbtn[data-island]').forEach(x => x.classList.remove('active'));
  b.classList.add('active');
  curIsl = b.dataset.island;
  apply();
}}));
btnLmk.addEventListener('click', () => {{ onlyLmk = !onlyLmk; btnLmk.classList.toggle('active', onlyLmk); apply(); }});
btnEnt.addEventListener('click', () => {{ onlyEnt = !onlyEnt; btnEnt.classList.toggle('active', onlyEnt); apply(); }});
qEl.addEventListener('input', apply);
</script>
</body>
</html>
"""
    out = pdir / "index.html"
    out.write_text(page, encoding="utf-8")
    return out


def write_master_index(planets: list[planet_maps.PlanetRec], by_pid: dict[int, list[BuildingTarget]]) -> Path:
    ATLAS_DIR.mkdir(parents=True, exist_ok=True)
    total_bldgs = sum(len(v) for v in by_pid.values())
    rows = []
    for pl in planets:
        targets = by_pid.get(pl.pid)
        if not targets:
            continue
        pslug = planet_maps._slug(pl.name, f"planet_{pl.pid}")
        n_isl = len([i for i in pl.islands if i.buildings])
        n_lmk = sum(1 for t in targets if t.b.landmark)
        n_ent = sum(1 for t in targets if t.b.flags != 0)
        thumb = f"{pslug}/shots/{targets[0].shot_file}"
        rows.append(
            f"""
      <article class="pcard">
        <a href="{pslug}/index.html"><img src="{html.escape(thumb)}" alt="{html.escape(pl.name)}"></a>
        <div class="pmeta">
          <h3><a href="{pslug}/index.html">{html.escape(pl.name)}</a></h3>
          <div class="pstats">{len(targets)} buildings | {n_isl} island(s) | {n_lmk} landmarks | {n_ent} enterable</div>
          <div class="plinks">
            <a href="{pslug}/index.html">Building Contact Card</a> &middot;
            <a href="../maps/{pslug}/index.html">Road &amp; Coastline Maps</a>
          </div>
        </div>
      </article>"""
        )

    page = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Damocles — Gamma System Building Contact Cards ({total_bldgs})</title>
<style>
  :root {{ --bg:#0d1017; --card:#161b26; --border:#2a3346; --text:#e5e9f0; --muted:#94a3b8; --accent:#38bdf8; }}
  body {{ margin:0; font-family:system-ui,-apple-system,sans-serif; background:var(--bg); color:var(--text); padding:24px; }}
  h1 {{ margin:0 0 6px; font-size:22px; }}
  .sub {{ color:var(--muted); margin-bottom:20px; font-size:13px; }}
  .grid {{ display:grid; grid-template-columns:repeat(auto-fill, minmax(300px, 1fr)); gap:16px; }}
  .pcard {{ background:var(--card); border:1px solid var(--border); border-radius:8px; overflow:hidden; }}
  .pcard img {{ width:100%; height:auto; display:block; image-rendering:pixelated; border-bottom:1px solid var(--border); }}
  .pmeta {{ padding:12px 14px; }}
  .pmeta h3 {{ margin:0 0 4px; font-size:16px; }}
  .pmeta a {{ color:var(--accent); text-decoration:none; }}
  .pmeta a:hover {{ text-decoration:underline; }}
  .pstats {{ color:var(--muted); font-size:12px; margin-bottom:8px; }}
  .plinks {{ font-size:12px; }}
</style>
</head>
<body>
  <h1>Damocles — Gamma System Building Contact Cards</h1>
  <div class="sub">{total_bldgs} buildings across {len(rows)} celestial bodies | <a style="color:#38bdf8;" href="../maps/index.html">Gamma System Road &amp; Coastline Maps</a></div>
  <div class="grid">{"".join(rows)}</div>
</body>
</html>
"""
    out = ATLAS_DIR / "index.html"
    out.write_text(page, encoding="utf-8")
    return out


def _is_dead_shot(p: Path) -> bool:
    if not p.exists() or p.stat().st_size < 1000:
        return True
    try:
        with Image.open(p) as im:
            ext = im.convert("RGB").crop((0, 0, 320, 120)).getextrema()
        return all(hi < 10 for _, hi in ext)
    except Exception:
        return True


def main() -> int:
    ap = argparse.ArgumentParser(description="Build Damocles Gamma System in-world building contact cards")
    ap.add_argument("--sample", action="store_true", help="Capture 4 non-Eris sample buildings (ICARUS, DION, GAEA, METIS)")
    ap.add_argument("--planet", type=str, help="Capture/build one planet (e.g. DION)")
    ap.add_argument("--all", action="store_true", help="Capture/build all 23 bodies with buildings")
    ap.add_argument("--workers", type=int, default=4, help="Parallel Hatari workers (default: 4)")
    ap.add_argument("--repair", action="store_true", help="Re-capture only missing or black/dead shots")
    ap.add_argument("--force", action="store_true", help="Re-capture even if shot already exists (and do not copy Eris)")
    ap.add_argument("--html-only", action="store_true", help="Regenerate HTML files without running Hatari")
    args = ap.parse_args()

    ram = RAM_DUMP.read_bytes()
    planets, by_pid = build_targets(ram)
    pl_by_pid = {pl.pid: pl for pl in planets}

    if 11 in by_pid:
        copied = sync_eris_shots(by_pid[11], force=args.force)
        if copied:
            print(f"Copied {copied} existing Eris shots from {ERIS_SHOTS_DIR}")

    if args.sample:
        picks: list[BuildingTarget] = []
        for pid in (1, 4, 8, 15):  # ICARUS, DION, GAEA, METIS
            if pid in by_pid:
                ts = by_pid[pid]
                lmk = next((t for t in ts if t.b.landmark), None)
                ent = next((t for t in ts if t.b.flags != 0), None)
                picks.append(lmk or ent or ts[0])
        capture_targets(picks, workers=args.workers)
        return 0

    if args.planet:
        nm = args.planet.strip().upper()
        sel_pids = [pl.pid for pl in planets if pl.name.upper() == nm and pl.pid in by_pid]
        if not sel_pids:
            raise SystemExit(f"No buildings found for planet '{nm}'")
    else:
        sel_pids = [pl.pid for pl in planets if pl.pid in by_pid]

    if not args.html_only:
        todo: list[BuildingTarget] = []
        for pid in sel_pids:
            for t in by_pid[pid]:
                if args.force:
                    todo.append(t)
                elif args.repair:
                    if _is_dead_shot(t.out_path):
                        todo.append(t)
                else:
                    if not t.out_path.exists():
                        todo.append(t)
        capture_targets(todo, workers=args.workers)

    for pid in sel_pids:
        write_planet_html(pl_by_pid[pid], by_pid[pid])
    master = write_master_index(planets, by_pid)
    print(f"Wrote master atlas: {master}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
