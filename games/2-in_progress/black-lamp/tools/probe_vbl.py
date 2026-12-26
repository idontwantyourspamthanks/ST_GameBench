#!/usr/bin/env python3
"""1 MB 8 MHz STE VBL budget probe for Black Lamp.

Uses tools/stharness.py with sound enabled on TOS 1.62 (PAL 50 Hz = 160,256 cyc/VBL).
Never modifies originals/BLACLAMP/. Saves screenshots, profiles, hardware state,
and RAM dumps to work/dumps/ (git-ignored).

Usage:
    python3 tools/probe_vbl.py boot
    python3 tools/probe_vbl.py custom --steps "wait:8,shot:01,..."
    python3 tools/probe_vbl.py scenario --name indoor_idle --vbls 200 --steps "..." [--action idle|indoor_active|outdoor_right|outdoor_lr] [--dump-ram]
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
TMP = Path("/tmp/bl_probe")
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
        ("fffa1d_tcdcr", 0xFFFA1D),
        ("fffa1f_tadr", 0xFFFA1F),
        ("fffa21_tbdr", 0xFFFA21),
        ("fffa23_tcdr", 0xFFFA23),
        ("fffa25_tddr", 0xFFFA25),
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

    game_vars = {
        "buf_74f0": f"${h.peekl(0x74F0):08x}",
        "buf_74f4": f"${h.peekl(0x74F4):08x}",
        "vbl_750e": h.peekw(0x750E),
        "flag_7510": f"${read_byte(h, 0x7510) or 0:02x}",
        "speed_idx_7512": h.peekw(0x7512),
        "speed_timer_754e": h.peekw(0x754E),
        "speed_max_7550": h.peekw(0x7550),
        "cap_80d4": h.peekw(0x80D4),
        "cap_xor_80d6": h.peekw(0x80D6),
    }

    return {"regs": regs, "vectors": vecs, "game_vars": game_vars, "vbl": h.vbl()}


def measure_flips(h: Hatari, vbls: int, action_fn=None) -> dict:
    """Trace every hardware screen-base write at pc = $15c0."""
    vcmd = TMP / "v.cmd"
    vcmd.write_text("e VBL\nm $74f4 4\nm $80d4 4\nm $ff8200 4\n")
    h.debug("b all", 0.3)
    h.cmd(f"hatari-debug b pc = $15c0 :trace :file {vcmd}")
    time.sleep(0.3)
    start = h._arm_vbl(vbls)
    if action_fn is not None:
        action_fn(h)
    out = h._wait_removed(start, timeout=300)
    h.debug("b all", 0.3)

    flip_vbls = []
    caps = []
    bufs = []
    hw_bases = []
    last_vbl = None
    for ln in out.splitlines():
        mv = re.search(r"#(\d+) \(dec\)", ln)
        if mv:
            last_vbl = int(mv.group(1))
        mb = re.search(
            r"000074f4:\s+([0-9a-f]{2})\s+([0-9a-f]{2})\s+([0-9a-f]{2})\s+([0-9a-f]{2})",
            ln,
            re.I,
        )
        if mb and last_vbl is not None:
            flip_vbls.append(last_vbl)
            bufs.append("$" + "".join(mb.groups()))
            last_vbl = None
        mc = re.search(
            r"000080d4:\s+([0-9a-f]{2})\s+([0-9a-f]{2})\s+([0-9a-f]{2})\s+([0-9a-f]{2})",
            ln,
            re.I,
        )
        if mc:
            w0 = int(mc.group(1) + mc.group(2), 16)
            w1 = int(mc.group(3) + mc.group(4), 16)
            caps.append((w0, w1))
        mh = re.search(
            r"00ff8200:\s+([0-9a-f]{2})\s+([0-9a-f]{2})\s+([0-9a-f]{2})\s+([0-9a-f]{2})",
            ln,
            re.I,
        )
        if mh:
            hw_bases.append(f"${mh.group(2)}{mh.group(4)}00")

    deltas = [b - a for a, b in zip(flip_vbls, flip_vbls[1:])]
    return {
        "vbls": vbls,
        "flips": len(flip_vbls),
        "fps": round(len(flip_vbls) * 50.0 / vbls, 2),
        "vbls_per_frame": round(vbls / len(flip_vbls), 2) if flip_vbls else None,
        "delta_hist": dict(sorted(collections.Counter(deltas).items())),
        "unique_buf_74f4": sorted(set(bufs)),
        "unique_hw_bases": sorted(set(hw_bases)),
        "unique_cap_80d4_80d6": sorted(set(caps)),
        "sample_hw_bases": hw_bases[:10],
        "sample_deltas": deltas[:16],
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
        action_fn(h)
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
    top = sorted(rows, key=lambda r: -r[4])[:25]
    return {
        "distinct_pcs": len(rows),
        "total_cycles": total,
        "eff_vbls": round(eff_vbls, 2),
        "top_insns": [
            {
                "pc": f"${a:06x}",
                "insn": f"{mn} {op}".strip(),
                "count": cnt,
                "cycles": cyc,
                "pct": round(100.0 * cyc / total, 2) if total else 0.0,
            }
            for a, mn, op, cnt, cyc in top
        ],
    }


def hold_key(h: Hatari, key: str, dur: float = 0.35):
    h._xdo("keydown", key)
    time.sleep(dur)
    h._xdo("keyup", key)
    time.sleep(0.2)


def run_steps(h: Hatari, steps_str: str):
    if not steps_str:
        return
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
        elif op == "dump":
            out = TMP / f"{parts[1]}.bin"
            h.dump(str(out), 0, 1024 * 1024)
            shutil.copy2(out, DUMPS / f"{parts[1]}.bin")
        elif op == "pokew":
            addr = int(parts[1], 16)
            val = int(parts[2], 16)
            h.debug(f"w ${addr:x} ${val >> 8:02x} ${val & 0xFF:02x}", 0.3)
        elif op == "pokeb":
            addr = int(parts[1], 16)
            val = int(parts[2], 16)
            h.debug(f"w ${addr:x} ${val & 0xFF:02x}", 0.3)
        elif op == "peek":
            addr = int(parts[1], 16)
            n = int(parts[2])
            print(h.debug(f"m ${addr:x} {n}", 0.3))
        else:
            raise ValueError(f"Unknown step op: {step}")


def make_hatari() -> Hatari:
    return Hatari(
        game_dir=GAME_DIR / "originals" / "BLACLAMP",
        snapshot=None,
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        files=[p.name for p in (GAME_DIR / "originals" / "BLACLAMP").iterdir()],
        autorun="C:\\RUNME.TOS",
        extra=["--joy1", "keys"],
        sound=True,
    )


def boot_to_game(h: Hatari, save_shots: bool = False):
    def s(name: str):
        if save_shots:
            take_shot(h, DUMPS / f"{name}.png")

    time.sleep(8.0)
    s("01_haga")
    hold_key(h, "space", 0.35)
    time.sleep(5.0)
    s("02_splash")
    hold_key(h, "space", 0.35)
    time.sleep(5.0)
    s("03_title")
    hold_key(h, "Control_R", 0.45)
    time.sleep(3.5)
    s("04_game_start")


def make_action(kind: str):
    if kind == "idle":
        return None
    if kind == "indoor_active":
        def fn(h: Hatari):
            h._xdo("keydown", "Right")
            time.sleep(0.5)
            h._xdo("keydown", "Control_R")
            time.sleep(0.25)
            h._xdo("keyup", "Control_R")
            time.sleep(0.35)
            h._xdo("keydown", "Up")
            time.sleep(0.3)
            h._xdo("keyup", "Up")
            time.sleep(0.4)
            h._xdo("keyup", "Right")
            h._xdo("keydown", "Left")
            time.sleep(0.5)
            h._xdo("keydown", "Control_R")
            time.sleep(0.25)
            h._xdo("keyup", "Control_R")
            time.sleep(0.5)
            h._xdo("keyup", "Left")
        return fn
    if kind == "hold_right":
        def fn(h: Hatari):
            h._xdo("keydown", "Right")
            time.sleep(3.8)
            h._xdo("keyup", "Right")
        return fn
    if kind == "hold_left":
        def fn(h: Hatari):
            h._xdo("keydown", "Left")
            time.sleep(3.8)
            h._xdo("keyup", "Left")
        return fn
    if kind == "outdoor_lr":
        def fn(h: Hatari):
            h._xdo("keydown", "Right")
            time.sleep(1.5)
            h._xdo("keydown", "Control_R")
            time.sleep(0.2)
            h._xdo("keyup", "Control_R")
            time.sleep(0.5)
            h._xdo("keyup", "Right")
            h._xdo("keydown", "Left")
            time.sleep(1.5)
            h._xdo("keyup", "Left")
        return fn
    raise ValueError(f"Unknown action: {kind}")


def cmd_boot(args):
    DUMPS.mkdir(parents=True, exist_ok=True)
    TMP.mkdir(parents=True, exist_ok=True)
    h = make_hatari()
    try:
        boot_to_game(h, save_shots=True)
        hw = read_hw_state(h)
        # Test movement and fire with --joy1 keys
        h._xdo("keydown", "Right")
        time.sleep(1.5)
        take_shot(h, DUMPS / "05_after_right.png")
        h._xdo("keydown", "Control_R")
        time.sleep(0.3)
        take_shot(h, DUMPS / "06_after_fire.png")
        h._xdo("keyup", "Control_R")
        h._xdo("keyup", "Right")
        h._xdo("keydown", "Up")
        time.sleep(0.8)
        take_shot(h, DUMPS / "07_after_up.png")
        h._xdo("keyup", "Up")
        h._xdo("keydown", "Left")
        time.sleep(2.5)
        take_shot(h, DUMPS / "08_after_left.png")
        h._xdo("keyup", "Left")
        print(json.dumps(hw, indent=2))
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


def peek_room(h: Hatari) -> int:
    v = read_byte(h, 0x7514)
    return v if v is not None else 0xFF


def peek_pos(h: Hatari) -> int:
    return h.peekw(0x7552)


def walk_to_col_and_exit(h: Hatari, expect_room: int, target_col: int, exit_key: str) -> int:
    for step in range(30):
        room = peek_room(h)
        if room != expect_room:
            return room
        pos = peek_pos(h)
        col = pos & 0x0F
        print(f"[nav] room=${room:02x} step={step} pos=${pos:04x} col={col} target={target_col} key={exit_key}", flush=True)
        if col > target_col:
            hold_key(h, "Left", 0.12 if col == target_col + 1 else 0.22)
        elif col < target_col:
            hold_key(h, "Right", 0.12 if col == target_col - 1 else 0.22)
        else:
            hold_key(h, exit_key, 0.55)
            time.sleep(0.5)
            if peek_room(h) == expect_room:
                hold_key(h, "Left", 0.06)
                hold_key(h, exit_key, 0.55)
                time.sleep(0.5)
            if peek_room(h) == expect_room:
                hold_key(h, "Right", 0.10)
                hold_key(h, exit_key, 0.55)
                time.sleep(0.5)
    return peek_room(h)


def walk_edge_to_outdoor(h: Hatari, direction: str, max_steps: int = 35) -> int:
    for step in range(max_steps):
        room = peek_room(h)
        if room <= 0x18:
            return room
        print(f"[nav] room=${room:02x} step={step} pos=${peek_pos(h):04x} -> {direction}", flush=True)
        h._xdo("keydown", direction)
        time.sleep(0.55)
        h._xdo("keyup", direction)
        time.sleep(0.05)
    return peek_room(h)


def navigate_to_outdoor(h: Hatari) -> int:
    """Navigate with real --joy1 keys inputs from starting indoor room to an outdoor room (<= $18)."""
    room = peek_room(h)
    pos = peek_pos(h)
    print(f"[nav] start room=${room:02x} pos=${pos:04x}", flush=True)
    if room <= 0x18:
        return room

    if room == 0x20:
        room = walk_to_col_and_exit(h, 0x20, 4, "Down")
        if room == 0x2A:
            room = walk_edge_to_outdoor(h, "Right")
    elif room == 0x27:
        # Try Down at col 7 -> outdoor room $02 (width $30); fallback Right -> $03 (width $10)
        room = walk_to_col_and_exit(h, 0x27, 7, "Down")
        if room == 0x27:
            room = walk_edge_to_outdoor(h, "Right")
    elif room == 0x3D:
        room = walk_edge_to_outdoor(h, "Right")
    elif room == 0x4A:
        room = walk_to_col_and_exit(h, 0x4A, 7, "Up")
    elif room == 0x63:
        room = walk_to_col_and_exit(h, 0x63, 6, "Down")

    room = peek_room(h)
    print(f"[nav] final room=${room:02x} pos=${peek_pos(h):04x} scroll_80c0={h.peekw(0x80c0)}", flush=True)
    return room


def run_one_scenario(h: Hatari, name: str, vbls: int, flip_action: str, action: str, dump_ram: bool = False) -> dict:
    take_shot(h, DUMPS / f"{name}_before.png")
    flips = measure_flips(h, vbls, action_fn=make_action(flip_action))
    take_shot(h, DUMPS / f"{name}_mid.png")

    prof_path = TMP / f"prof_{name}.txt"
    capture_profile(h, vbls, prof_path, action_fn=make_action(action))
    shutil.copy2(prof_path, DUMPS / f"prof_{name}.txt")
    take_shot(h, DUMPS / f"{name}_after.png")

    hw = read_hw_state(h)
    hw["game_vars"]["room_7514"] = f"${peek_room(h):02x}"
    hw["game_vars"]["pos_7552"] = f"${peek_pos(h):04x}"
    hw["game_vars"]["scroll_80c0"] = h.peekw(0x80c0)
    hw["game_vars"]["scroll_80c4"] = h.peekw(0x80c4)
    summary = parse_summary(DUMPS / f"prof_{name}.txt")
    res = {"name": name, "hw_state": hw, "flips": flips, "profile": summary}
    (DUMPS / f"meta_{name}.json").write_text(json.dumps(res, indent=2))
    print(json.dumps(res, indent=2), flush=True)

    if dump_ram:
        ram_name = f"ram_{name}.bin"
        ram_tmp = TMP / ram_name
        h.dump(str(ram_tmp), 0, 1024 * 1024)
        shutil.copy2(ram_tmp, DUMPS / ram_name)
    return res


def cmd_outdoor(args):
    DUMPS.mkdir(parents=True, exist_ok=True)
    TMP.mkdir(parents=True, exist_ok=True)
    h = None
    for attempt in range(5):
        h = make_hatari()
        wait_extra = 3.8 + attempt * 0.7
        run_steps(h, f"wait:8,key:h,hold:space:0.35,wait:5,hold:space:0.35,wait:{wait_extra:.1f}")
        room = navigate_to_outdoor(h)
        if room <= 0x18:
            break
        take_shot(h, DUMPS / f"outdoor_nav_try{attempt}.png")
        print(f"[nav] attempt {attempt} ended in ${room:02x}, rebooting...", flush=True)
        h.close()
        h = None
    if h is None:
        raise RuntimeError("Did not reach outdoor room after 5 boots")
    try:
        time.sleep(0.5)
        take_shot(h, DUMPS / "outdoor_arrived.png")

        # Scenario 3: Outdoor Idle (stationary in scrolling landscape)
        run_one_scenario(h, "outdoor_idle", args.vbls, "idle", "idle", dump_ram=True)

        # Walk slightly right so both Right and Left scrolling work cleanly across pixel phases
        hold_key(h, "Right", 1.2)
        # Scenario 4: Outdoor Active Scrolling (sustained Right + fire, then Left during flip trace)
        run_one_scenario(h, "outdoor_scroll", args.vbls, "hold_left", "outdoor_lr", dump_ram=False)
        # Scenario 5: Outdoor Continuous Right Scroll (pure unaligned scroll stress test)
        run_one_scenario(h, "outdoor_right", args.vbls, "hold_right", "hold_right", dump_ram=False)
    finally:
        h.close()


def cmd_scenario(args):
    DUMPS.mkdir(parents=True, exist_ok=True)
    TMP.mkdir(parents=True, exist_ok=True)
    h = make_hatari()
    try:
        if args.steps:
            run_steps(h, args.steps)
        else:
            boot_to_game(h, save_shots=False)

        name = args.name
        take_shot(h, DUMPS / f"{name}_before.png")
        flips = measure_flips(h, args.vbls, action_fn=make_action(args.flip_action))
        take_shot(h, DUMPS / f"{name}_mid.png")

        prof_path = TMP / f"prof_{name}.txt"
        capture_profile(h, args.vbls, prof_path, action_fn=make_action(args.action))
        shutil.copy2(prof_path, DUMPS / f"prof_{name}.txt")
        take_shot(h, DUMPS / f"{name}_after.png")

        hw = read_hw_state(h)
        summary = parse_summary(DUMPS / f"prof_{name}.txt")
        res = {"name": name, "hw_state": hw, "flips": flips, "profile": summary}
        (DUMPS / f"meta_{name}.json").write_text(json.dumps(res, indent=2))
        print(json.dumps(res, indent=2))

        if args.dump_ram:
            ram_tmp = TMP / "ram_live.bin"
            h.dump(str(ram_tmp), 0, 1024 * 1024)
            shutil.copy2(ram_tmp, DUMPS / "ram_live.bin")
            hwscan_cmd = [
                sys.executable,
                str(BENCH / "tools" / "hwscan.py"),
                str(DUMPS / "ram_live.bin"),
                "--range", "400-80000",
                "--min", "warn",
                "--hide-low",
                "--no-ptr",
            ]
            proc = subprocess.run(hwscan_cmd, capture_output=True, text=True, timeout=60)
            (DUMPS / "hwscan.txt").write_text(
                proc.stdout + ("\nSTDERR:\n" + proc.stderr if proc.stderr else "")
            )
            print(f"--- hwscan lines: {len(proc.stdout.splitlines())}")
    finally:
        h.close()


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("boot")
    pc = sub.add_parser("custom")
    pc.add_argument("--steps", required=True)
    ps = sub.add_parser("scenario")
    ps.add_argument("--name", required=True)
    ps.add_argument("--vbls", type=int, default=200)
    ps.add_argument("--steps", default="")
    ps.add_argument("--action", default="idle")
    ps.add_argument("--flip-action", default="idle")
    ps.add_argument("--dump-ram", action="store_true")
    po = sub.add_parser("outdoor")
    po.add_argument("--vbls", type=int, default=200)
    args = ap.parse_args()
    if args.cmd == "boot":
        cmd_boot(args)
    elif args.cmd == "custom":
        cmd_custom(args)
    elif args.cmd == "scenario":
        cmd_scenario(args)
    elif args.cmd == "outdoor":
        cmd_outdoor(args)


if __name__ == "__main__":
    main()
