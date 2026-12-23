#!/usr/bin/env python3
"""Repeatable England Practice Stage benchmark & profiler for Toyota Celica GT Rally.

Reaches the live cockpit (`Start your engine` checkered flag), waits for the
game's first screen-buffer swap ($ff8203), and then runs two VBL-locked windows:
  - Scene A (Stage Start): 200 VBLs idle on the start line (exact FPS + profile)
  - Scene B (Active Driving): holds throttle + shifts to 1st gear via VBL-locked
    timing, drives 100 VBLs to settle, then captures 200 VBLs (exact FPS + profile)

Usage:
  python3 games/2-in_progress/toyota-celica-gt-rally/tools/bench_england.py [--label base] [--machine ste] [--mem 1024] [--out /tmp/celica_bench]
"""
from __future__ import annotations

import argparse
import re
import shutil
import sys
import tempfile
import time
from pathlib import Path

from PIL import Image

REPO = Path(__file__).resolve().parents[4]
GAME_DIR = Path(__file__).resolve().parents[1] / "build" / "game"
sys.path.insert(0, str(REPO / "tools"))
from stharness import Hatari, TOS  # noqa: E402
import triage_probe  # noqa: E402


def quick_state(h: Hatari) -> list[int] | None:
    n = len(h._logtext())
    for expr in ("(0x70).l", "(0x120).l", "(0xaee).l", "(0x1ad8a).l", "(0xaf4).w", "(0x6f6).l"):
        h.cmd(f"hatari-debug e {expr}")
    time.sleep(0.18)
    txt = h._logtext()[n:]
    vals = re.findall(r"=\s*\$([0-9a-f]+)", txt, re.I)
    return [int(x, 16) for x in vals[-6:]] if len(vals) >= 6 else None


def has_yellow_box(im: Image.Image, x0: float, y0: float, x1: float, y1: float) -> int:
    w, ht = im.size
    cnt = 0
    for y in range(int(ht * y0), int(ht * y1), 2):
        for x in range(int(w * x0), int(w * x1), 2):
            r, g, b = im.getpixel((x, y))
            if r > 200 and g > 180 and b < 60:
                cnt += 1
    return cnt


def is_cockpit(im: Image.Image) -> bool:
    """Detect the live cockpit (black ST-Low border + green rally grass on left)."""
    w, ht = im.size
    # Side border is solid black in cockpit (vs. cyan in Securicor loading screen)
    br, bg, bb = im.getpixel((int(w * 0.05), int(ht * 0.45)))
    if br > 20 or bg > 20 or bb > 20:
        return False
    green = 0
    for y in range(int(ht * 0.45), int(ht * 0.55), 2):
        for x in range(int(w * 0.14), int(w * 0.24), 2):
            r, g, b = im.getpixel((x, y))
            if g > 100 and g > r + 40 and g > b + 40:
                green += 1
    return green > 30


def wait_vbls(h: Hatari, vbls: int) -> None:
    tag = h._arm_vbl(vbls)
    h._wait_removed(tag, timeout=180)


def parse_and_print(prof_path: Path, label: str, fps_info: dict | None = None) -> None:
    rx = re.compile(r"^\$([0-9a-f]+)\s+(\S+)\s*(.*?)\s+[\d.]+%\s+\((\d+),\s*(\d+),")
    rows = []
    for ln in prof_path.read_text(errors="replace").splitlines():
        m = rx.match(ln)
        if m:
            rows.append((int(m.group(1), 16), int(m.group(5)), int(m.group(4)), f"{m.group(2)} {m.group(3)}".strip()))
    tot = sum(r[1] for r in rows)
    vbls = tot / 160256.0
    print(f"\n=== {label} ===", flush=True)
    if fps_info:
        print(f"  FPS: {fps_info['fps']:.2f} ({fps_info['flips']} flips / {fps_info['vbls']} VBLs, vbl/f={fps_info['vbls_per_frame']})", flush=True)
    print(f"  total_cyc={tot:,} ({vbls:.1f} VBLs @ 8MHz), unique_insns={len(rows)}", flush=True)
    bk: dict[int, int] = {}
    for a, c, _, _ in rows:
        b = a & ~0x3FF
        bk[b] = bk.get(b, 0) + c
    for b, c in sorted(bk.items(), key=lambda x: -x[1])[:12]:
        print(f"  ${b:05x}..${b+0x3ff:05x}: {100*c/max(1,tot):5.2f}%  ({c/max(1,vbls):7,.0f} cyc/VBL)", flush=True)
    print("  Top 12 insns:", flush=True)
    for a, c, n, ins in sorted(rows, key=lambda x: -x[1])[:12]:
        print(f"    ${a:05x}: {100*c/max(1,tot):5.2f}% hits={n:7d} {ins}", flush=True)


def navigate_to_cockpit(h: Hatari, out_dir: Path, label: str) -> None:
    t0 = time.time()
    while time.time() - t0 < 25:
        st = quick_state(h)
        if st and st[0] in (0x6298,):
            break
        time.sleep(0.2)
    # Wait for intro to draw, then enter Controls -> HELP -> What now ?
    time.sleep(4.5)
    h.key("Control_R", 0.2)
    time.sleep(2.5)
    h.key("space", 0.2)
    time.sleep(2.0)
    for _ in range(8):
        st = quick_state(h)
        if st and st[3] == 0x2CA4:
            break
        h.key("Control_R", 0.2)
        time.sleep(1.5)
    # Wait deterministically for Shell (What now ?) -> Fire -> Hella (Country) -> Fire (England)
    for k in range(35):
        im = Image.open(h.shot()).convert("RGB")
        sh = has_yellow_box(im, 0.25, 0.26, 0.34, 0.36)
        he = has_yellow_box(im, 0.65, 0.45, 0.78, 0.56)
        if sh > 30:
            print(f"[{label}] What now? (k={k}, shell={sh}) -> Fire", flush=True)
            h.key("Control_R", 0.2)
            time.sleep(2.5)
        elif he > 30:
            print(f"[{label}] Country (k={k}, hella={he}) -> England!", flush=True)
            h.key("Control_R", 0.3)
            time.sleep(1.2)
            im2 = Image.open(h.shot()).convert("RGB")
            if has_yellow_box(im2, 0.65, 0.45, 0.78, 0.56) > 30:
                h.key("Control_R", 0.3)
            break
        elif k % 5 == 0:
            st = quick_state(h)
            print(f"[{label}] wait menu k={k} sh={sh} he={he} st={[hex(x) for x in st] if st else None}", flush=True)
            im.save(out_dir / f"{label}_dbg_menu_{k:02d}.png")
        time.sleep(0.8)
    # Wait until cockpit grass renders
    for i in range(60):
        time.sleep(0.6)
        im = Image.open(h.shot()).convert("RGB")
        if is_cockpit(im):
            st = quick_state(h)
            im.save(out_dir / f"{label}_cockpit_ready.png")
            print(f"[{label}] Cockpit ready at poll {i} (st={[hex(x) for x in st] if st else None})", flush=True)
            return
        if i in (10, 30, 55):
            st = quick_state(h)
            print(f"[{label}] wait cockpit i={i} st={[hex(x) for x in st] if st else None}", flush=True)
            im.save(out_dir / f"{label}_dbg_cockpit_{i:02d}.png")
    raise RuntimeError(f"[{label}] Timed out waiting for cockpit!")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--label", default="base")
    ap.add_argument("--machine", default="ste")
    ap.add_argument("--tos", default="1.62")
    ap.add_argument("--mem", type=int, default=1024)
    ap.add_argument("--vbls", type=int, default=200)
    ap.add_argument("--out", default="/tmp/celica_bench")
    ap.add_argument("--save-snap", default=None, help="Save Hatari snapshot at Start your engine")
    ap.add_argument("--load-snap", default=None, help="Resume from saved snapshot for exact A/B replay")
    ap.add_argument("--game-dir", default=str(GAME_DIR))
    args = ap.parse_args()

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    snap_in = args.load_snap if args.load_snap else None

    with tempfile.TemporaryDirectory() as td:
        pd = Path(td) / "CELICA"
        shutil.copytree(args.game_dir, pd)
        extra = ["--joy1", "keys", "--monitor", "rgb"]
        h = Hatari(
            game_dir=str(pd),
            workdir=str(pd),
            snapshot=snap_in,
            machine=args.machine,
            tos=TOS[args.tos],
            memsize_kb=args.mem,
            sound=False,
            extra=extra,
        )
        try:
            if not snap_in:
                navigate_to_cockpit(h, out_dir, args.label)
                if args.save_snap:
                    sp = Path(args.save_snap).resolve()
                    h.cmd(f"hatari-shortcut savestate")
                    # Use Hatari debugger save state via `save` / `savestate`? Actually save via stharness!
                    print(f"[{args.label}] (Note: use --load-snap with Hatari savestate file if desired: {sp})", flush=True)

            # Set flip_reg to $ff8203 (screen base mid byte flips $070600 <-> $078300)
            h.flip_reg = "($ff8203).b"
            # Wait 10 VBLs for flag animation to settle
            wait_vbls(h, 10)
            Image.open(h.shot()).convert("RGB").save(out_dir / f"{args.label}_A_start.png")

            # Scene A: Stage Start (VBL-locked)
            fpsA = h.fps(args.vbls)
            pA = out_dir / f"{args.label}_A_start.txt"
            triage_probe.capture_profile(h, args.vbls, pA)
            parse_and_print(pA, f"{args.label} — Stage Start", fpsA)

            # Scene B: Deterministic VBL-locked 1st-gear launch & drive!
            h._xdo("keydown", "--window", h.win, "Control_R")
            wait_vbls(h, 20)
            h.key("Up", 0.15)  # shift N -> 1st gear
            wait_vbls(h, 120)  # let flag clear & car get up to speed in 1st gear
            Image.open(h.shot()).convert("RGB").save(out_dir / f"{args.label}_B_drive_start.png")

            fpsB = h.fps(args.vbls)
            pB = out_dir / f"{args.label}_B_drive.txt"
            triage_probe.capture_profile(h, args.vbls, pB)
            h._xdo("keyup", "--window", h.win, "Control_R")
            Image.open(h.shot()).convert("RGB").save(out_dir / f"{args.label}_B_drive_end.png")
            parse_and_print(pB, f"{args.label} — Active Driving (1st gear)", fpsB)
        finally:
            try:
                h.close()
            except Exception:
                pass


if __name__ == "__main__":
    main()
