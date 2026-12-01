#!/usr/bin/env python3
"""Headless Hatari triage & 1 MB STE VBL-budget probe for queued Atari ST games.

Builds on tools/stharness.py. Supports PP HAGA, Gamex, plain PRG, and floppy (.st/.msa)
titles, scripted UI navigation with screenshot capture, dual-register ($ff8201/$ff8203)
flip counting, Hatari `profile save` parsing with idle-spin detection and hotspot
clustering, live hardware/vector inspection, and `tools/hwscan.py` on the active PC range.

Usage:
    # Step 1: Boot and take screenshots while refining navigation steps
    python3 tools/triage_probe.py games/queue/black-lamp --steps wait:8,shot:01_boot,key:space,wait:4,shot:02_game

    # Step 2: Once gameplay is confirmed, run full VBL budget + profile + hwscan
    python3 tools/triage_probe.py games/queue/black-lamp --steps wait:8,key:space,wait:4 --profile --vbls 200 --hold-key Right

    # Clean up /tmp/t-<slug> after writing TRIAGE.md
    python3 tools/triage_probe.py games/queue/black-lamp --cleanup
"""
from __future__ import annotations

import argparse
import collections
import json
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

BENCH = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BENCH / "tools"))
from stharness import Hatari, TOS  # noqa: E402

CYCLES_PER_VBL = 160256  # 8 MHz 68000 at 50 Hz PAL

# Instructions that indicate actual work (not an idle VBL/flag spin loop)
WORK_MNEMONIC_PREFIXES = (
    "movem", "or.", "ori.", "and.", "andi.", "eor.", "eori.",
    "lsl", "lsr", "asl", "asr", "rol", "ror",
    "mulu", "muls", "divu", "divs", "add.", "sub.",
)


def detect_target(game_dir: Path, mode: str | None, target: str | None, autorun: str | None):
    """Auto-detect loader mode, source directory/image, and autorun path."""
    orig = game_dir / "originals"
    if not orig.exists() and (game_dir / "original").exists():
        orig = game_dir / "original"

    if target:
        tpath = Path(target)
        if not tpath.is_absolute():
            tpath = (game_dir / target).resolve()
            if not tpath.exists():
                tpath = Path(target).resolve()
    else:
        # Pick first directory under originals/, or first .st/.msa
        subdirs = sorted([p for p in orig.iterdir() if p.is_dir()]) if orig.exists() else []
        if subdirs:
            # Prefer DMHAGA over DM_ADMA for 1 MB STE baseline
            for sd in subdirs:
                if sd.name == "DMHAGA":
                    tpath = sd
                    break
            else:
                tpath = subdirs[0]
        else:
            imgs = sorted([p for p in orig.iterdir() if p.suffix.lower() in (".st", ".msa")]) if orig.exists() else []
            if not imgs:
                raise FileNotFoundError(f"No game directory or floppy image found in {orig}")
            tpath = imgs[0]

    if mode is None:
        if tpath.is_file() and tpath.suffix.lower() in (".st", ".msa", ".stx"):
            mode = "floppy"
        elif (tpath / "RUNME.TOS").exists() or (tpath / "GAME.TOS").exists():
            mode = "haga"
        elif (tpath / "START.TOS").exists():
            mode = "gamex"
        else:
            prgs = list(tpath.glob("*.PRG")) + list(tpath.glob("*.prg")) + list(tpath.glob("*.TOS"))
            if prgs:
                mode = "prg"
            else:
                raise RuntimeError(f"Cannot auto-detect mode for {tpath}")

    if autorun is None:
        if mode == "haga":
            autorun = "C:\\GAME.TOS" if (tpath / "GAME.TOS").exists() and not (tpath / "RUNME.TOS").exists() else "C:\\RUNME.TOS"
        elif mode == "gamex":
            autorun = "C:\\START.TOS"
        elif mode == "prg":
            prgs = sorted(list(tpath.glob("*.PRG")) + list(tpath.glob("*.prg")) + list(tpath.glob("*.TOS")))
            autorun = f"C:\\{prgs[0].name}" if prgs else ""
        else:
            autorun = ""

    return mode, tpath, autorun


def run_steps(h: Hatari, steps_str: str, shot_dir: Path):
    """Execute comma-separated navigation steps:
    wait:<sec>, key:<xdotool-key>, scancode:<int>, hold:<key>:<sec>, click:<x>:<y>, shot:<name>
    """
    if not steps_str:
        return
    shot_dir.mkdir(parents=True, exist_ok=True)
    for raw in steps_str.split(","):
        step = raw.strip()
        if not step:
            continue
        parts = step.split(":")
        op = parts[0].lower()
        if op == "wait":
            time.sleep(float(parts[1]))
        elif op == "key":
            h._xdo("key", parts[1])
            time.sleep(0.2)
        elif op == "scancode":
            h.cmd(f"hatari-event keypress {int(parts[1])}")
            time.sleep(0.2)
        elif op == "hold":
            key, dur = parts[1], float(parts[2])
            h._xdo("keydown", key)
            time.sleep(dur)
            h._xdo("keyup", key)
            time.sleep(0.1)
        elif op == "click":
            x, y = int(parts[1]), int(parts[2])
            h._xdo("mousemove", "--window", h.win, str(x), str(y))
            time.sleep(0.1)
            h._xdo("mousedown", "1")
            time.sleep(0.25)
            h._xdo("mouseup", "1")
            time.sleep(0.1)
        elif op == "rel":
            dx, dy = int(parts[1]), int(parts[2])
            h.rel(dx, dy)
            time.sleep(0.1)
        elif op == "lclick":
            h.click()
            time.sleep(0.1)
        elif op == "shot":
            name = parts[1] if len(parts) > 1 else f"shot_{int(time.time())}"
            out = shot_dir / f"{name}.png"
            h.cmd("hatari-shortcut screenshot")
            time.sleep(0.6)
            shots = sorted((h.R / "shots").glob("*.png"))
            if shots:
                shutil.copy2(shots[-1], out)
        else:
            raise ValueError(f"Unknown step op: {step}")


def measure_flips(h: Hatari, vbls: int, tmpdir: Path) -> dict:
    """Watch both $ff8201.b and $ff8203.b changes over `vbls` VBLs."""
    vcmd = tmpdir / "v.cmd"
    vcmd.write_text("e VBL\n")
    h.debug("b all", 0.3)
    h.cmd(f"hatari-debug b ($ff8201).b ! ($ff8201).b :trace :file {vcmd}")
    h.cmd(f"hatari-debug b ($ff8203).b ! ($ff8203).b :trace :file {vcmd}")
    time.sleep(0.3)
    start = h._arm_vbl(vbls)
    out = h._wait_removed(start, timeout=300)
    h.debug("b all", 0.3)

    # Extract VBL numbers where either $ff8201 or $ff8203 changed; deduplicate same-VBL writes
    raw_vbls = [int(x) for x in re.findall(r"#(\d+) \(dec\)", out)]
    # Note: _wait_removed also triggers at end VBL, and _arm_vbl called e VBL before start;
    # only count VBLs that followed a $ff8201/$ff8203 breakpoint hit.
    flip_vbls = []
    lines = out.splitlines()
    for i, ln in enumerate(lines):
        if "($ff8201).b" in ln or "($ff8203).b" in ln:
            for j in range(i + 1, min(i + 5, len(lines))):
                m = re.search(r"#(\d+) \(dec\)", lines[j])
                if m:
                    v = int(m.group(1))
                    if not flip_vbls or flip_vbls[-1] != v:
                        flip_vbls.append(v)
                    break

    deltas = [b - a for a, b in zip(flip_vbls, flip_vbls[1:])]
    delta_hist = dict(sorted(collections.Counter(deltas).items()))
    flips = len(flip_vbls)
    return {
        "vbls": vbls,
        "flips": flips,
        "fps": round(flips * 50.0 / vbls, 2),
        "vbls_per_frame": round(vbls / flips, 2) if flips else None,
        "delta_hist": delta_hist,
    }


def capture_profile(h: Hatari, vbls: int, prof_path: Path):
    """Capture Hatari `profile save` over `vbls` VBLs."""
    h.debug("b all", 0.3)
    end_cmd = prof_path.parent / "end.cmd"
    end_cmd.write_text(f"profile save {prof_path}\n")
    start = h._arm_vbl(vbls, f" :file {end_cmd}")
    time.sleep(0.3)
    h.cmd("hatari-debug profile on")
    h._wait_removed(start, timeout=400)
    h.debug("b all", 0.3)


def parse_profile(prof_path: Path) -> dict:
    """Parse Hatari `profile save` output, detect VBL-wait spin loops, and cluster hotspots."""
    rx = re.compile(r"^\$([0-9a-f]+)\s+(\S+)\s*(.*?)\s+[\d.]+%\s+\((\d+),\s*(\d+),")
    insns = []  # (addr, mnem, op, count, cycles)
    for ln in prof_path.read_text(errors="replace").splitlines():
        m = rx.match(ln)
        if m:
            insns.append((int(m.group(1), 16), m.group(2).lower(), m.group(3).strip(), int(m.group(4)), int(m.group(5))))

    if not insns:
        return {"error": "No instructions parsed from profile"}

    total_cycles = sum(c for _, _, _, _, c in insns)
    eff_vbls = total_cycles / CYCLES_PER_VBL

    # Separate ROM ($e00000+) vs RAM
    ram_insns = [x for x in insns if x[0] < 0xE00000]
    rom_cycles = sum(c for a, _, _, _, c in insns if a >= 0xE00000)

    # Cluster contiguous instructions (gap <= 16 bytes) into routines/blocks
    by_addr = sorted(ram_insns, key=lambda x: x[0])
    clusters = []
    cur = []
    for item in by_addr:
        if not cur or item[0] - cur[-1][0] <= 16:
            cur.append(item)
        else:
            clusters.append(cur)
            cur = [item]
    if cur:
        clusters.append(cur)

    # Identify VBL-wait / idle spin loops: small clusters (<= 16 insns) with >= 2% total cycles
    # that spin on a flag/counter (high execution count, no blit/math work instructions)
    idle_clusters = []
    hotspots = []
    for cl in clusters:
        cl_cycles = sum(x[4] for x in cl)
        pct = 100.0 * cl_cycles / total_cycles if total_cycles else 0.0
        mnems = [x[1] for x in cl]
        is_spin = False
        if len(cl) <= 16 and pct >= 2.0:
            has_work = any(m.startswith(WORK_MNEMONIC_PREFIXES) for m in mnems)
            has_branch = any(m.startswith(("b", "db", "stop")) for m in mnems)
            max_cnt = max(x[3] for x in cl)
            if not has_work and has_branch and (max_cnt > eff_vbls * 5 or any("stop" in m for m in mnems)):
                is_spin = True

        entry = {
            "start": f"${cl[0][0]:06x}",
            "end": f"${cl[-1][0]:06x}",
            "start_int": cl[0][0],
            "end_int": cl[-1][0],
            "cycles": cl_cycles,
            "pct": round(pct, 2),
            "cycles_per_vbl": round(cl_cycles / eff_vbls, 0) if eff_vbls else 0,
            "insns": len(cl),
            "is_spin": is_spin,
            "sample_insns": [f"${a:06x}: {m} {o}" for a, m, o, _, _ in sorted(cl, key=lambda x: -x[4])[:4]],
        }
        if is_spin:
            idle_clusters.append(entry)
        hotspots.append(entry)

    idle_cycles = sum(x["cycles"] for x in idle_clusters)
    busy_cycles = total_cycles - idle_cycles
    hotspots.sort(key=lambda x: -x["cycles"])

    # Determine active PC range for hwscan (1st..99th percentile or min..max of RAM insns >= 0.01%)
    sig_addrs = [a for a, _, _, _, c in ram_insns if c >= total_cycles * 0.0001]
    if not sig_addrs:
        sig_addrs = [a for a, _, _, _, _ in ram_insns]
    pc_lo = min(sig_addrs) if sig_addrs else 0x1000
    pc_hi = max(sig_addrs) + 0x1000 if sig_addrs else 0x100000
    pc_lo = max(0x800, pc_lo & ~0xFF)
    pc_hi = min(0x100000, (pc_hi + 0xFF) & ~0xFF)

    return {
        "total_cycles": total_cycles,
        "eff_vbls": round(eff_vbls, 2),
        "rom_pct": round(100.0 * rom_cycles / total_cycles, 2) if total_cycles else 0.0,
        "idle_cycles": idle_cycles,
        "idle_pct": round(100.0 * idle_cycles / total_cycles, 2) if total_cycles else 0.0,
        "busy_cycles": busy_cycles,
        "busy_vbls_total": round(busy_cycles / CYCLES_PER_VBL, 2),
        "idle_loops": idle_clusters,
        "top_hotspots": hotspots[:15],
        "pc_range": (pc_lo, pc_hi),
    }


def read_hw_state(h: Hatari) -> dict:
    """Read key ST/STE hardware registers and exception vectors."""
    def r8(addr):
        out = h.debug(f"m ${addr:x} 1", 0.3)
        m = re.findall(rf"{addr:08x}:\s+([0-9a-f]{{2}})", out, re.I)
        return int(m[-1], 16) if m else None

    return {
        "screen_base": f"${(r8(0xff8201) or 0):02x}{(r8(0xff8203) or 0):02x}00",
        "sync_ff820a": f"${r8(0xff820a):02x}" if r8(0xff820a) is not None else None,
        "res_ff8260": f"${r8(0xff8260):02x}" if r8(0xff8260) is not None else None,
        "ste_linewidth_ff820f": f"${r8(0xff820f):02x}" if r8(0xff820f) is not None else None,
        "ste_hscroll_ff8265": f"${r8(0xff8265):02x}" if r8(0xff8265) is not None else None,
        "ste_dma_ctrl_ff8901": f"${r8(0xff8901):02x}" if r8(0xff8901) is not None else None,
        "blitter_ctrl_ff8a3c": f"${r8(0xff8a3c):02x}" if r8(0xff8a3c) is not None else None,
        "vec_hbl_68": f"${h.peekl(0x68):06x}",
        "vec_vbl_70": f"${h.peekl(0x70):06x}",
        "vec_timer_c_114": f"${h.peekl(0x114):06x}",
        "vec_ikbd_118": f"${h.peekl(0x118):06x}",
        "vec_timer_b_120": f"${h.peekl(0x120):06x}",
        "vec_timer_a_134": f"${h.peekl(0x134):06x}",
    }


def run_hwscan(ram_path: Path, pc_lo: int, pc_hi: int) -> str:
    """Run tools/hwscan.py on the RAM dump over the active PC range."""
    cmd = [
        sys.executable,
        str(BENCH / "tools" / "hwscan.py"),
        str(ram_path),
        "--range", f"{pc_lo:x}-{pc_hi:x}",
        "--min", "warn",
        "--hide-low",
        "--no-ptr",
    ]
    res = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    lines = res.stdout.splitlines()
    if len(lines) > 60:
        lines = lines[:55] + [f"... ({len(lines) - 55} more lines)"]
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser(description="Triage & VBL budget probe for queued ST games")
    ap.add_argument("game_dir", help="Path to game directory (e.g. games/queue/black-lamp)")
    ap.add_argument("--mode", choices=["haga", "gamex", "prg", "floppy"], default=None)
    ap.add_argument("--target", default=None, help="Subdir under originals/ or floppy image path")
    ap.add_argument("--disk-b", default=None, help="Optional second floppy image for --disk-b")
    ap.add_argument("--autorun", default=None, help="Override C:\\... autorun path")
    ap.add_argument("--memsize", type=int, default=1024, help="RAM size in KB (default 1024)")
    ap.add_argument("--steps", default="", help="Comma-separated navigation steps")
    ap.add_argument("--profile", action="store_true", help="Run flip count + profile + hwscan")
    ap.add_argument("--vbls", type=int, default=200, help="VBLs to profile (default 200)")
    ap.add_argument("--hold-key", default=None, help="Key to hold during flip/profile measurement")
    ap.add_argument("--cleanup", action="store_true", help="Remove /tmp/t-<slug> and exit")
    args = ap.parse_args()

    game_dir = Path(args.game_dir).resolve()
    slug = game_dir.name
    tmpdir = Path(f"/tmp/t-{slug}")

    if args.cleanup:
        shutil.rmtree(tmpdir, ignore_errors=True)
        print(f"Cleaned up {tmpdir}")
        return

    tmpdir.mkdir(parents=True, exist_ok=True)
    mode, tpath, autorun = detect_target(game_dir, args.mode, args.target, args.autorun)

    extra = ["--joy1", "keys"]
    if mode == "floppy":
        disk_a = tmpdir / f"disk_a{tpath.suffix.lower()}"
        shutil.copy2(tpath, disk_a)
        extra += ["--disk-a", str(disk_a)]
        if args.disk_b:
            db_src = Path(args.disk_b)
            if not db_src.is_absolute():
                db_src = (game_dir / args.disk_b).resolve()
            disk_b = tmpdir / f"disk_b{db_src.suffix.lower()}"
            shutil.copy2(db_src, disk_b)
            extra += ["--disk-b", str(disk_b)]
        hatari_game_dir = tmpdir / "empty_c"
        hatari_game_dir.mkdir(exist_ok=True)
        files = None
    else:
        hatari_game_dir = tpath
        files = [p.name for p in tpath.iterdir()]

    h = None
    try:
        h = Hatari(
            game_dir=hatari_game_dir,
            snapshot=None,
            machine="ste",
            tos=TOS["1.62"],
            memsize_kb=args.memsize,
            files=files,
            autorun=autorun,
            extra=extra,
            sound=True,
        )
        run_steps(h, args.steps, tmpdir / "shots")
        if not args.profile:
            # Always take a final screenshot if none taken in steps
            if not list((tmpdir / "shots").glob("*.png")):
                run_steps(h, "shot:final", tmpdir / "shots")
            print(f"Screenshots saved in {tmpdir / 'shots'}")
            return

        # Take pre-profile gameplay confirmation shot
        run_steps(h, "shot:gameplay", tmpdir / "shots")

        if args.hold_key:
            h._xdo("keydown", args.hold_key)
            time.sleep(0.1)

        flips = measure_flips(h, args.vbls, tmpdir)
        prof_path = tmpdir / "prof.txt"
        capture_profile(h, args.vbls, prof_path)

        if args.hold_key:
            h._xdo("keyup", args.hold_key)

        hw_state = read_hw_state(h)
        prof_data = parse_profile(prof_path)

        ram_path = tmpdir / "ram.bin"
        mem_bytes = args.memsize * 1024
        h.dump(str(ram_path), 0, mem_bytes)
        pc_lo, pc_hi = prof_data.get("pc_range", (0x1000, 0x100000))
        hwscan_out = run_hwscan(ram_path, pc_lo, min(pc_hi, mem_bytes))

        # Compute per-frame metrics
        n_frames = flips["flips"] if flips["flips"] > 0 else None
        if n_frames:
            tot_per_frame = prof_data["total_cycles"] / n_frames
            busy_per_frame = prof_data["busy_cycles"] / n_frames
        else:
            tot_per_frame = None
            busy_per_frame = None

        result = {
            "slug": slug,
            "mode": mode,
            "target": str(tpath.name),
            "memsize_kb": args.memsize,
            "flips": flips,
            "profile": {
                "total_cycles": prof_data.get("total_cycles"),
                "eff_vbls": prof_data.get("eff_vbls"),
                "rom_pct": prof_data.get("rom_pct"),
                "idle_pct": prof_data.get("idle_pct"),
                "busy_vbls_total": prof_data.get("busy_vbls_total"),
                "total_cycles_per_frame": round(tot_per_frame) if tot_per_frame else None,
                "busy_cycles_per_frame": round(busy_per_frame) if busy_per_frame else None,
                "busy_vbls_per_frame": round(busy_per_frame / CYCLES_PER_VBL, 2) if busy_per_frame else None,
                "idle_loops": prof_data.get("idle_loops"),
                "top_hotspots": prof_data.get("top_hotspots"),
                "pc_range": [f"${pc_lo:x}", f"${pc_hi:x}"],
            },
            "hw_state": hw_state,
            "hwscan": hwscan_out,
        }
        (tmpdir / "triage.json").write_text(json.dumps(result, indent=2))
        print(json.dumps(result, indent=2))
    finally:
        if h is not None:
            h.close()


if __name__ == "__main__":
    main()
