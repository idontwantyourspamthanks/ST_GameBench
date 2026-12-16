#!/usr/bin/env python3
"""Automated deterministic performance profiler & pixel-regression checker for Damocles Jaguar.

Builds work/damocles_prof.j64 via build_jag.py --profile (never touches build/damocles.j64),
runs headless BigPEmu under Xvfb, captures standard scenes (including Spaceport overview and
close-up views via PROFILE=1 camera teleports), decodes the C/O/R/X/P OSD using
src/dam_font_jag.inc, compares static 3D viewports pixel-for-pixel against golden references
(masking out only the OSD bar), prints a summary table with deltas, and saves
work/profile_latest.json.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path
from PIL import Image

TOOLS_DIR = Path(__file__).resolve().parent
JAG_DIR = TOOLS_DIR.parent
SRC_DIR = JAG_DIR / "src"
WORK_DIR = JAG_DIR / "work"
GOLDEN_DIR = WORK_DIR / "golden"
PROF_ROM = WORK_DIR / "damocles_prof.j64"
LATEST_JSON = WORK_DIR / "profile_latest.json"

# (scene_name, capture_time_sec, output_png, pixel_check_enabled)
SCENES = [
    ("flight_eris", 60, WORK_DIR / "prof_flight.png", False),
    ("spaceport_landed", 121, WORK_DIR / "prof_spaceport.png", True),
    ("spaceport_overview", 127, WORK_DIR / "prof_spaceport_overview.png", True),
    ("spaceport_closeup", 132, WORK_DIR / "prof_spaceport_closeup.png", True),
]


def load_font() -> dict[str, list[int]]:
    """Parse 5x7 glyphs (ASCII 32..95) from src/dam_font_jag.inc."""
    font_path = SRC_DIR / "dam_font_jag.inc"
    glyphs: dict[str, list[int]] = {}
    code = 32
    for line in font_path.read_text().splitlines():
        line = line.strip()
        if not line.startswith("dc.b"):
            continue
        vals = [int(h, 16) for h in re.findall(r"\$([0-9a-fA-F]{2})", line)]
        if len(vals) == 7:
            glyphs[chr(code)] = vals
            code += 1
    return glyphs


def find_viewport_bbox(im: Image.Image) -> tuple[int, int, int, int]:
    """Locate the active 320x200 game area inside the BigPEmu window screenshot."""
    w, h = im.size
    px = im.load()
    top_y = next((y for y in range(h) if any(px[x, y] != (0, 0, 0) for x in range(w))), 0)
    bot_y = next((y for y in range(h - 1, -1, -1) if any(px[x, y] != (0, 0, 0) for x in range(w))), h - 1)
    left_x = next((x for x in range(w) if px[x, top_y + 10] != (0, 0, 0)), 0)
    right_x = next((x for x in range(w - 1, -1, -1) if px[x, top_y + 10] != (0, 0, 0)), w - 1)
    return left_x, top_y, right_x, bot_y


def decode_osd(img_path: Path, glyphs: dict[str, list[int]]) -> str:
    """Locate the centered black OSD bar at the top of the 3D viewport and decode its text."""
    im = Image.open(img_path).convert("RGB")
    px = im.load()
    left_x, top_y, right_x, bot_y = find_viewport_bbox(im)

    vp_h = bot_y - top_y + 1
    vp_w = right_x - left_x + 1
    scale_x = vp_w / 320.0
    scale_y = vp_h / 200.0

    def is_white(rgb: tuple[int, int, int]) -> bool:
        return rgb[0] > 200 and rgb[1] > 200 and rgb[2] > 200

    def is_black(rgb: tuple[int, int, int]) -> bool:
        return rgb[0] < 20 and rgb[1] < 20 and rgb[2] < 20

    scan_y0 = top_y + int(3 * scale_y)
    scan_y1 = top_y + int(18 * scale_y)
    white_rows = [
        y for y in range(scan_y0, scan_y1)
        if sum(1 for x in range(left_x + int(40 * scale_x), right_x - int(40 * scale_x)) if is_white(px[x, y])) >= 10
    ]
    if not white_rows:
        return ""
    wy0, wy1 = white_rows[0], white_rows[-1]
    mid_x = (left_x + right_x) // 2
    bx0 = mid_x
    while bx0 > left_x and all(is_black(px[bx0 - 1, y]) or is_white(px[bx0 - 1, y]) for y in range(wy0, wy1 + 1)):
        bx0 -= 1
    bx1 = mid_x
    while bx1 < right_x and all(is_black(px[bx1 + 1, y]) or is_white(px[bx1 + 1, y]) for y in range(wy0, wy1 + 1)):
        bx1 += 1

    white_xs = [x for x in range(bx0, bx1 + 1) if any(is_white(px[x, y]) for y in range(wy0, wy1 + 1))]
    if not white_xs:
        return ""
    wx0, wx1 = white_xs[0], white_xs[-1]
    # Fixed 29-char OSD box in jag_boot.s: 4px pad + (29*6 - 1 = 173px) + 4px pad = 181 native px
    nat_px = (bx1 - bx0 + 1) / 181.0
    n_chars = 29
    char_h = (wy1 - wy0 + 1) / 7.0

    allowed = "0123456789CORXP: "
    out = []
    for i in range(n_chars):
        cx = wx0 + i * 6.0 * nat_px
        best_ch = "?"
        best_err = 999
        for ch in allowed:
            g = glyphs.get(ch)
            if not g:
                continue
            err = 0
            for ry in range(7):
                sy = int(wy0 + (ry + 0.5) * char_h)
                row_bits = g[ry]
                for rx in range(5):
                    sx = int(cx + (rx + 0.5) * nat_px)
                    expected = bool(row_bits & (0x80 >> rx))
                    actual = is_white(px[sx, sy])
                    if actual != expected:
                        err += 1
            if err < best_err:
                best_err = err
                best_ch = ch
        out.append(best_ch)
    return "".join(out).strip()


def compare_viewport_pixels(cur_path: Path, golden_path: Path, diff_out_path: Path) -> dict:
    """Deterministic pixel-vs-pixel comparison of the 3D viewport (y=0..135) minus the OSD bar."""
    cur_im = Image.open(cur_path).convert("RGB")
    ref_im = Image.open(golden_path).convert("RGB")
    if cur_im.size != ref_im.size:
        return {
            "pass": False,
            "diff_px": -1,
            "total_px": 0,
            "diff_pct": 100.0,
            "max_delta": 255,
            "error": f"size mismatch {cur_im.size} vs {ref_im.size}",
        }

    left_x, top_y, right_x, bot_y = find_viewport_bbox(ref_im)
    vp_w = right_x - left_x + 1
    vp_h = bot_y - top_y + 1
    scale_x = vp_w / 320.0
    scale_y = vp_h / 200.0

    # 3D viewport covers native y = 0..135 (lines above cockpit HUD)
    y_end = top_y + int(136 * scale_y)
    # Mask out the top-center OSD bar (native x=55..265, y=0..22)
    osd_x0 = left_x + int(55 * scale_x)
    osd_x1 = left_x + int(265 * scale_x)
    osd_y1 = top_y + int(22 * scale_y)

    cpx = cur_im.load()
    rpx = ref_im.load()
    diff_px = 0
    total_px = 0
    max_delta = 0

    for y in range(top_y, y_end):
        in_osd_y = y < osd_y1
        for x in range(left_x, right_x + 1):
            if in_osd_y and osd_x0 <= x <= osd_x1:
                continue
            total_px += 1
            c = cpx[x, y]
            r = rpx[x, y]
            if c != r:
                diff_px += 1
                d = max(abs(c[0] - r[0]), abs(c[1] - r[1]), abs(c[2] - r[2]))
                if d > max_delta:
                    max_delta = d

    if diff_px > 0:
        diff_im = Image.new("RGB", (vp_w, y_end - top_y))
        dpx = diff_im.load()
        for y in range(top_y, y_end):
            in_osd_y = y < osd_y1
            for x in range(left_x, right_x + 1):
                c = cpx[x, y]
                r = rpx[x, y]
                if not (in_osd_y and osd_x0 <= x <= osd_x1) and c != r:
                    dpx[x - left_x, y - top_y] = (255, 0, 255)
                else:
                    dpx[x - left_x, y - top_y] = (c[0] // 2, c[1] // 2, c[2] // 2)
        diff_im.save(diff_out_path)
    elif diff_out_path.exists():
        diff_out_path.unlink()

    diff_pct = (100.0 * diff_px / total_px) if total_px else 0.0
    return {
        "pass": diff_px == 0,
        "diff_px": diff_px,
        "total_px": total_px,
        "diff_pct": round(diff_pct, 4),
        "max_delta": max_delta,
    }


def parse_metrics(text: str) -> dict[str, int] | None:
    m = re.search(r"C:(\d+)\s+O:(\d+)\s+R:(\d+)\s+X:(\d+)\s+P:(\d+)", text)
    if not m:
        return None
    cpu, objs, roads, dsp_wait, phys = (int(x) for x in m.groups())
    return {"cpu_pct": cpu, "objs_pct": objs, "roads_pct": roads, "dsp_wait_pct": dsp_wait, "phys_pct": phys}


def capture_scenes() -> None:
    display = ":98"
    xvfb = subprocess.Popen(
        ["Xvfb", display, "-screen", "0", "800x600x24", "+extension", "GLX", "+render", "-noreset"],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    time.sleep(1.0)
    env = os.environ.copy()
    env["DISPLAY"] = display
    env["WAYLAND_DISPLAY"] = ""
    env.pop("XAUTHORITY", None)
    bigp = subprocess.Popen(
        [
            "flatpak", "run",
            "--unset-env=WAYLAND_DISPLAY",
            f"--env=DISPLAY={display}",
            "--env=SDL_VIDEODRIVER=x11",
            "--env=LIBGL_ALWAYS_SOFTWARE=1",
            "com.richwhitehouse.BigPEmu",
            str(PROF_ROM),
        ],
        env=env,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    try:
        elapsed = 0
        for name, t_sec, out_png, _ in SCENES:
            wait = t_sec - elapsed
            if wait > 0:
                time.sleep(wait)
                elapsed = t_sec
            cmd = f"DISPLAY={display} xwd -root -silent | convert xwd:- {out_png}"
            subprocess.run(cmd, shell=True, check=True)
            print(f"Captured {name} (t={t_sec}s) -> {out_png.name}")
    finally:
        subprocess.run(["flatpak", "kill", "com.richwhitehouse.BigPEmu"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        bigp.terminate()
        xvfb.terminate()
        try:
            xvfb.wait(timeout=3)
        except subprocess.TimeoutExpired:
            xvfb.kill()


def main() -> int:
    parser = argparse.ArgumentParser(description="Damocles Jaguar profiler & pixel-regression test.")
    parser.add_argument("--update-golden", action="store_true", help="Save captured static scenes as golden references.")
    parser.add_argument("--no-pixel-check", action="store_true", help="Skip pixel-vs-pixel golden comparison.")
    args = parser.parse_args()

    print("Building profiler ROM (work/damocles_prof.j64)...")
    subprocess.run([sys.executable, str(TOOLS_DIR / "build_jag.py"), "--profile"], check=True)

    prev = json.loads(LATEST_JSON.read_text()) if LATEST_JSON.exists() else {}
    capture_scenes()

    if args.update_golden:
        GOLDEN_DIR.mkdir(parents=True, exist_ok=True)
        for name, _, out_png, px_chk in SCENES:
            if px_chk:
                shutil.copy2(out_png, GOLDEN_DIR / out_png.name)

    glyphs = load_font()
    results: dict[str, dict] = {}
    any_pixel_fail = False
    print("\n=== Damocles Jaguar Performance & Pixel Profile ===")
    print(f"{'Scene':<19} {'CPU%':>5} {'Objs%':>5} {'Road%':>5} {'DSPw%':>5} {'Phys%':>5}  {'Pixels':<18} Raw OSD")
    print("-" * 102)
    for name, _, out_png, px_chk in SCENES:
        raw = decode_osd(out_png, glyphs)
        metrics = parse_metrics(raw)

        px_label = "moving"
        px_res = None
        if px_chk:
            golden_path = GOLDEN_DIR / out_png.name
            if args.update_golden:
                px_label = "GOLDEN SAVED"
            elif args.no_pixel_check:
                px_label = "skipped"
            elif not golden_path.exists():
                px_label = "NO GOLDEN"
            else:
                diff_path = WORK_DIR / f"{out_png.stem}_diff.png"
                px_res = compare_viewport_pixels(out_png, golden_path, diff_path)
                if px_res["pass"]:
                    px_label = "PASS (0 px)"
                else:
                    any_pixel_fail = True
                    px_label = f"FAIL ({px_res['diff_px']} px)"

        if metrics:
            entry = dict(metrics)
            if px_res is not None:
                entry["pixel_check"] = px_res
            results[name] = entry
            delta = ""
            if name in prev and "cpu_pct" in prev[name]:
                dc = metrics["cpu_pct"] - prev[name]["cpu_pct"]
                delta = f" (CPU {dc:+d}%)"
            print(
                f"{name:<19} {metrics['cpu_pct']:>4}% {metrics['objs_pct']:>4}% "
                f"{metrics['roads_pct']:>4}% {metrics['dsp_wait_pct']:>4}% {metrics['phys_pct']:>4}%  "
                f"{px_label:<18} {raw}{delta}"
            )
        else:
            print(f"{name:<19} {'ERR':>5} {'-':>5} {'-':>5} {'-':>5} {'-':>5}  {px_label:<18} {raw!r}")

    if results:
        LATEST_JSON.write_text(json.dumps(results, indent=2) + "\n")
        print(f"\nSaved {LATEST_JSON}")
    if any_pixel_fail:
        print("\nERROR: One or more static scenes failed pixel-vs-pixel golden comparison! See work/*_diff.png.")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
