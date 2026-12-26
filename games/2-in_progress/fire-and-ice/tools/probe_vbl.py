#!/usr/bin/env python3
"""1 MB 8 MHz STE VBL budget probe for Fire and Ice.

Uses tools/stharness.py with sound enabled on TOS 1.62 (PAL 50 Hz = 160,256 cyc/VBL).
Never modifies originals/FIREICE/. Saves screenshots, profiles, hardware state,
and RAM dumps to work/dumps/ (git-ignored).

Usage:
    python3 tools/probe_vbl.py boot
    python3 tools/probe_vbl.py capture [--vbls 200] [--walk-sec 4] [--key-mode]
    python3 tools/probe_vbl.py custom --steps "wait:8,shot:s1,..."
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

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH = GAME_DIR.parents[2]
sys.path.insert(0, str(BENCH / "tools"))
from stharness import Hatari, TOS  # noqa: E402

DUMPS = GAME_DIR / "work" / "dumps"
TMP = Path("/tmp/fi_probe")
CYCLES_PER_VBL = 160256


def take_shot(h: Hatari, out_path: Path):
    out_path.parent.mkdir(parents=True, exist_ok=True)
    before = set((h.R / "shots").glob("*.png"))
    h.cmd("hatari-shortcut screenshot")
    for _ in range(30):
        time.sleep(0.1)
        after = sorted(set((h.R / "shots").glob("*.png")) - before)
        if after:
            shutil.copy2(after[-1], out_path)
            return
    shots = sorted((h.R / "shots").glob("*.png"))
    if shots:
        shutil.copy2(shots[-1], out_path)


def wait_vbls(h: Hatari, n: int, timeout: float = 120):
    start = h._arm_vbl(n)
    h._wait_removed(start, timeout=timeout)


def read_byte(h: Hatari, addr: int) -> int | None:
    out = h.debug(f"m ${addr:x} 1", 0.3)
    m = re.findall(rf"{addr:08x}:\s+([0-9a-f]{{2}})", out, re.I)
    return int(m[-1], 16) if m else None


def read_hw_state(h: Hatari) -> dict:
    regs = {}
    out = h.debug("m $ff8200 16", 0.3)
    m = re.findall(r"00ff8200:\s+((?:[0-9a-f]{2}\s+)+)", out, re.I)
    if m:
        bs = [int(x, 16) for x in m[-1].split()]
        if len(bs) >= 14:
            regs["ff8201"] = f"${bs[1]:02x}"
            regs["ff8203"] = f"${bs[3]:02x}"
            regs["ff8205"] = f"${bs[5]:02x}"
            regs["ff8207"] = f"${bs[7]:02x}"
            regs["ff8209"] = f"${bs[9]:02x}"
            regs["ff820a"] = f"${bs[10]:02x}"
            regs["ff820d"] = f"${bs[13]:02x}"
            if len(bs) >= 16:
                regs["ff820f"] = f"${bs[15]:02x}"
            regs["screen_base"] = f"${(bs[1] << 16) | (bs[3] << 8) | bs[13]:06x}"

    for name, addr in [
        ("ff8260", 0xFF8260),
        ("ff8265", 0xFF8265),
        ("ff8901", 0xFF8901),
        ("ff8a3c", 0xFF8A3C),
        ("fffa07_iera", 0xFFFA07),
        ("fffa09_ierb", 0xFFFA09),
        ("fffa13_imra", 0xFFFA13),
        ("fffa15_imrb", 0xFFFA15),
        ("fffa19_tacr", 0xFFFA19),
        ("fffa1b_tbcr", 0xFFFA1B),
        ("fffa1f_tadr", 0xFFFA1F),
        ("fffa21_tbdr", 0xFFFA21),
    ]:
        v = read_byte(h, addr)
        regs[name] = f"${v:02x}" if v is not None else None

    vecs = {}
    for name, addr in [
        ("hbl_68", 0x68),
        ("vbl_70", 0x70),
        ("timer_d_110", 0x110),
        ("timer_c_114", 0x114),
        ("ikbd_118", 0x118),
        ("timer_b_120", 0x120),
        ("timer_a_134", 0x134),
    ]:
        vecs[name] = f"${h.peekl(addr):06x}"
    for t in range(16):
        vecs[f"trap{t}_{0x80 + t * 4:x}"] = f"${h.peekl(0x80 + t * 4):06x}"

    return {"regs": regs, "vectors": vecs, "vbl": h.vbl()}


def measure_flips(h: Hatari, vbls: int) -> dict:
    vcmd = TMP / "v.cmd"
    vcmd.write_text("e VBL\nm $20b8 8\nm $ff8200 4\n")
    h.debug("b all", 0.3)
    h.cmd(f"hatari-debug b pc = $7656 :trace :file {vcmd}")
    time.sleep(0.3)
    start = h._arm_vbl(vbls)
    out = h._wait_removed(start, timeout=300)
    h.debug("b all", 0.3)

    flip_vbls = []
    hw_bases = []
    lines = out.splitlines()
    for i, ln in enumerate(lines):
        if "CPU breakpoint condition(s) matched" in ln or "pc = $7656" in ln:
            pass
        mv = re.search(r"#(\d+) \(dec\)", ln)
        if mv:
            # skip the final removal VBL if we already recorded m $20b8 right after
            if i + 1 < len(lines) and "000020b8:" in lines[i + 1]:
                flip_vbls.append(int(mv.group(1)))
        mh = re.search(r"00ff8200:\s+([0-9a-f]{2})\s+([0-9a-f]{2})\s+([0-9a-f]{2})\s+([0-9a-f]{2})", ln, re.I)
        if mh:
            hw_bases.append(f"${mh.group(2)}{mh.group(4)}00")

    deltas = [b - a for a, b in zip(flip_vbls, flip_vbls[1:])]
    return {
        "vbls": vbls,
        "swap_hits": len(flip_vbls),
        "flips": len(flip_vbls),
        "fps": round(len(flip_vbls) * 50.0 / vbls, 2),
        "vbls_per_frame": round(vbls / len(flip_vbls), 2) if flip_vbls else None,
        "delta_hist": dict(sorted(collections.Counter(deltas).items())),
        "unique_hw_bases": sorted(set(hw_bases)),
        "sample_hw_bases": hw_bases[:10],
    }


def capture_profile(h: Hatari, vbls: int, prof_path: Path, action_fn=None):
    h.debug("b all", 0.3)
    end_cmd = TMP / "end.cmd"
    end_cmd.write_text(f"profile save {prof_path}\n")
    v0 = h.vbl()
    start = len(h._logtext())
    h.cmd(f"hatari-debug b VBL > {v0 + vbls} :trace :once :file {end_cmd}")
    time.sleep(0.3)
    h.cmd("hatari-debug profile on")
    if action_fn is not None:
        action_fn(h, v0 + vbls)
    h._wait_removed(start, timeout=400)
    h.debug("b all", 0.3)


def parse_summary(prof_path: Path) -> dict:
    rx = re.compile(r"^\$([0-9a-f]+)\s+(\S+)\s*(.*?)\s+[\d.]+%\s+\((\d+),\s*(\d+),")
    rows = []
    for ln in prof_path.read_text(errors="replace").splitlines():
        m = rx.match(ln)
        if m:
            rows.append((int(m.group(1), 16), m.group(2).lower(), m.group(3).strip(), int(m.group(4)), int(m.group(5))))
    total = sum(r[4] for r in rows)
    eff_vbls = total / CYCLES_PER_VBL if total else 0
    top = sorted(rows, key=lambda r: -r[4])[:20]
    return {
        "distinct_pcs": len(rows),
        "total_cycles": total,
        "eff_vbls": round(eff_vbls, 2),
        "top_insns": [
            {"pc": f"${a:06x}", "insn": f"{mn} {op}".strip(), "count": cnt, "cycles": cyc,
             "pct": round(100.0 * cyc / total, 2) if total else 0.0}
            for a, mn, op, cnt, cyc in top
        ],
    }


def hold_key(h: Hatari, key: str, dur: float = 0.35):
    h._xdo("keydown", key)
    time.sleep(dur)
    h._xdo("keyup", key)
    time.sleep(0.2)


def boot_to_level1(h: Hatari, save_shots: bool = False):
    def s(name: str):
        if save_shots:
            take_shot(h, DUMPS / f"{name}.png")

    # Wait for HAGA trainer screen, press space
    time.sleep(8.0)
    s("01_haga")
    hold_key(h, "space", 0.35)
    # Graftgold cover art
    time.sleep(10.0)
    s("02_cover")
    hold_key(h, "space", 0.35)
    # 'in FIRE and ICE' logo -> wait for title screen
    time.sleep(5.0)
    s("03_logo")
    hold_key(h, "Control_R", 0.35)
    time.sleep(5.0)
    s("04_title")
    # Press Fire (Control_R) firmly to start Level 1 from title screen
    hold_key(h, "Control_R", 0.45)
    time.sleep(1.5)
    s("04b_loading")
    # Wait for Level 1 load + fade-in + banner
    time.sleep(8.0)
    s("05_lvl1_start")


def run_steps(h: Hatari, steps_str: str):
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
        elif op == "hold":
            key, dur = parts[1], float(parts[2])
            h._xdo("keydown", key)
            time.sleep(dur)
            h._xdo("keyup", key)
            time.sleep(0.1)
        elif op == "chord":
            dur = float(parts[-1])
            keys = parts[1:-1]
            for k in keys:
                h._xdo("keydown", k)
            time.sleep(dur)
            for k in reversed(keys):
                h._xdo("keyup", k)
            time.sleep(0.1)
        elif op == "shot":
            take_shot(h, DUMPS / f"{parts[1]}.png")
        elif op == "hw":
            print(json.dumps(read_hw_state(h), indent=2))
        else:
            raise ValueError(f"Unknown step op: {step}")


def make_hatari() -> Hatari:
    return Hatari(
        game_dir=GAME_DIR / "originals" / "FIREICE",
        snapshot=None,
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        files=[p.name for p in (GAME_DIR / "originals" / "FIREICE").iterdir()],
        autorun="C:\\RUNME.TOS",
        extra=["--joy1", "keys"],
        sound=True,
    )


def cmd_boot(args):
    DUMPS.mkdir(parents=True, exist_ok=True)
    TMP.mkdir(parents=True, exist_ok=True)
    h = make_hatari()
    try:
        boot_to_level1(h, save_shots=True)
        # Wait another 2s and capture clean Level 1 standing
        time.sleep(2.0)
        take_shot(h, DUMPS / "05b_lvl1_ready.png")
        hw = read_hw_state(h)
        # Test moving right with --joy1 keys
        h._xdo("keydown", "Right")
        time.sleep(2.5)
        take_shot(h, DUMPS / "06_after_right.png")
        # Jump and fire while moving right
        h._xdo("keydown", "Up")
        time.sleep(0.3)
        h._xdo("keydown", "Control_R")
        time.sleep(0.3)
        take_shot(h, DUMPS / "07_after_jump_fire.png")
        h._xdo("keyup", "Control_R")
        h._xdo("keyup", "Up")
        time.sleep(1.5)
        h._xdo("keyup", "Right")
        take_shot(h, DUMPS / "08_after_release.png")
        print(json.dumps(hw, indent=2))
    finally:
        h.close()


def cmd_capture(args):
    DUMPS.mkdir(parents=True, exist_ok=True)
    TMP.mkdir(parents=True, exist_ok=True)
    h = make_hatari()
    try:
        if args.steps:
            run_steps(h, args.steps)
        else:
            boot_to_level1(h, save_shots=False)
            time.sleep(args.wait_banner)
            # Dismiss 'PACK THEM BAGS.' zoomed-out preview by pressing Fire once
            hold_key(h, "Control_R", 0.35)
            time.sleep(3.5)

        # Scenario 1: TRUE Idle / Standing at igloo in live Level 1 gameplay
        take_shot(h, DUMPS / "idle_before.png")
        idle_flips = measure_flips(h, args.vbls)
        idle_prof_path = TMP / "prof_idle.txt"
        capture_profile(h, args.vbls, idle_prof_path)
        shutil.copy2(idle_prof_path, DUMPS / "prof_idle.txt")
        take_shot(h, DUMPS / "idle_after.png")

        # Scenario 2: Active scrolling + jumping + firing (sustained Right out of igloo)
        if args.walk_sec > 0:
            h._xdo("keydown", "Right")
            time.sleep(args.walk_sec)
            h._xdo("keyup", "Right")
            time.sleep(0.1)

        take_shot(h, DUMPS / "scroll_before.png")
        h._xdo("keydown", "Right")
        time.sleep(0.15)
        scroll_prof_path = TMP / "prof_scroll.txt"

        def active_action(hh: Hatari, _target_vbl: int):
            for _i in range(4):
                time.sleep(0.30)
                hh._xdo("keydown", "Control_R")
                time.sleep(0.15)
                hh._xdo("keyup", "Control_R")
                time.sleep(0.15)
                hh._xdo("keydown", "Up")
                time.sleep(0.25)
                hh._xdo("keyup", "Up")

        capture_profile(h, args.vbls, scroll_prof_path, action_fn=active_action)
        h._xdo("keyup", "Right")
        shutil.copy2(scroll_prof_path, DUMPS / "prof_scroll.txt")
        take_shot(h, DUMPS / "scroll_after.png")

        # Measure flips while scrolling Left back across the same active area
        take_shot(h, DUMPS / "scroll_flips_before.png")
        h._xdo("keydown", "Left")
        time.sleep(0.15)
        scroll_flips = measure_flips(h, args.vbls)
        h._xdo("keyup", "Left")
        take_shot(h, DUMPS / "scroll_flips_after.png")

        # Scenario 3: Active scrolling Left/Right + rapid fire (sustained busy scene, no intro fade)
        take_shot(h, DUMPS / "busy_before.png")
        busy_prof_path = TMP / "prof_busy.txt"

        def busy_action(hh: Hatari, _target_vbl: int):
            hh._xdo("keydown", "Right")
            for i in range(4):
                time.sleep(0.20)
                hh._xdo("keydown", "Control_R")
                time.sleep(0.12)
                hh._xdo("keyup", "Control_R")
                time.sleep(0.18)
                hh._xdo("keydown", "Up")
                time.sleep(0.22)
                hh._xdo("keyup", "Up")
                if i == 1:
                    hh._xdo("keyup", "Right")
                    hh._xdo("keydown", "Left")
                elif i == 2:
                    hh._xdo("keyup", "Left")
                    hh._xdo("keydown", "Right")
            hh._xdo("keyup", "Right")

        capture_profile(h, args.vbls, busy_prof_path, action_fn=busy_action)
        shutil.copy2(busy_prof_path, DUMPS / "prof_busy.txt")
        take_shot(h, DUMPS / "busy_after.png")

        hw = read_hw_state(h)
        ram_tmp = TMP / "ram_lvl1.bin"
        h.dump(str(ram_tmp), 0, 1024 * 1024)
        shutil.copy2(ram_tmp, DUMPS / "ram_lvl1.bin")

        # Also dump summary and run hwscan
        idle_sum = parse_summary(DUMPS / "prof_idle.txt")
        scroll_sum = parse_summary(DUMPS / "prof_scroll.txt")
        busy_sum = parse_summary(DUMPS / "prof_busy.txt")

        result = {
            "hw_state": hw,
            "idle": {"flips": idle_flips, "profile": idle_sum},
            "scroll": {"flips": scroll_flips, "profile": scroll_sum},
            "busy": {"profile": busy_sum},
        }
        (DUMPS / "hw_state.json").write_text(json.dumps(result, indent=2))
        print(json.dumps(result, indent=2))

        hwscan_cmd = [
            sys.executable,
            str(BENCH / "tools" / "hwscan.py"),
            str(DUMPS / "ram_lvl1.bin"),
            "--range", "4000-90000",
            "--min", "warn",
            "--hide-low",
            "--no-ptr",
        ]
        res = subprocess.run(hwscan_cmd, capture_output=True, text=True, timeout=60)
        (DUMPS / "hwscan.txt").write_text(res.stdout + ("\nSTDERR:\n" + res.stderr if res.stderr else ""))
        print("--- hwscan lines:", len(res.stdout.splitlines()))
    finally:
        h.close()


def cmd_custom(args):
    DUMPS.mkdir(parents=True, exist_ok=True)
    TMP.mkdir(parents=True, exist_ok=True)
    h = make_hatari()
    try:
        run_steps(h, args.steps)
    finally:
        h.close()


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("boot")
    pc = sub.add_parser("capture")
    pc.add_argument("--vbls", type=int, default=200)
    pc.add_argument("--walk-sec", type=float, default=0.0)
    pc.add_argument("--wait-banner", type=float, default=3.0)
    pc.add_argument("--steps", default="")
    pu = sub.add_parser("custom")
    pu.add_argument("--steps", required=True)
    args = ap.parse_args()
    if args.cmd == "boot":
        cmd_boot(args)
    elif args.cmd == "capture":
        cmd_capture(args)
    elif args.cmd == "custom":
        cmd_custom(args)


if __name__ == "__main__":
    main()
