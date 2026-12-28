#!/usr/bin/env python3
"""1 MB 8 MHz STE VBL budget probe for F-19 Stealth Fighter.

Uses tools/stharness.py with sound enabled on TOS 1.62 (PAL 50 Hz = 160,256 cyc/VBL).
Note: --joy1 keys is intentionally omitted so F-19's 3) Keyboard mode receives ST arrow
scancodes natively. Never modifies originals/F19SF/. Saves screenshots, profiles,
hardware state, and RAM dumps to work/dumps/ and snapshots to work/snapshots/ (git-ignored).

Usage:
    python3 tools/probe_vbl.py boot
    python3 tools/probe_vbl.py scenario --name deck_idle --snapshot work/snapshots/cockpit_deck.sav --vbls 300
    python3 tools/probe_vbl.py scenario --name airborne_cruise --snapshot work/snapshots/airborne_sea.sav --vbls 300
    python3 tools/probe_vbl.py scenario --name airborne_bank_terrain --snapshot work/snapshots/airborne_terrain.sav --vbls 300 --action bank_left --dump-ram
    python3 tools/probe_vbl.py scenario --name airborne_trackcam --snapshot work/snapshots/airborne_terrain.sav --vbls 300 --setup trackcam
    python3 tools/probe_vbl.py clock_test --snapshot work/snapshots/airborne_sea.sav --vbls 300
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

ORIG_DIR = GAME_DIR / "originals" / "F19SF"
DUMPS = GAME_DIR / "work" / "dumps"
SNAPS = GAME_DIR / "work" / "snapshots"
TMP = Path("/tmp/f19_probe")
CYCLES_PER_VBL = 160256


def make_hatari(snapshot: str | Path | None = None, memsize_kb: int = 1024) -> Hatari:
    return Hatari(
        game_dir=ORIG_DIR,
        snapshot=str(snapshot) if snapshot else None,
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=memsize_kb,
        files=[p.name for p in ORIG_DIR.iterdir()],
        autorun="C:\\RUNME.TOS",
        extra=[],
        sound=True,
    )


def take_shot(h: Hatari, out_path: Path):
    out_path.parent.mkdir(parents=True, exist_ok=True)
    h.shot(str(out_path))


def read_byte(h: Hatari, addr: int) -> int | None:
    out = h.debug(f"m ${addr:x} 1", 0.3)
    m = re.findall(rf"{addr:08x}:\s+([0-9a-f]{{2}})", out, re.I)
    return int(m[-1], 16) if m else None


def read_palette(h: Hatari) -> list[str]:
    out = h.debug("m $ff8240 32", 0.3)
    bs: list[int] = []
    for ln in out.splitlines():
        m = re.match(r"00ff82[45][0-9a-f]:\s+((?:[0-9a-f]{2}\s*)+)", ln, re.I)
        if m:
            bs.extend(int(x, 16) for x in m.group(1).split())
    words = []
    for i in range(0, min(len(bs), 32), 2):
        words.append(f"${(bs[i] << 8) | bs[i + 1]:04x}")
    return words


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
        ("fffa11_isrb", 0xFFFA11),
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

    regs["palette"] = read_palette(h)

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


def move_to(h: Hatari, tx: int, ty: int, max_iters: int = 4):
    """Closed-loop cursor move using F-19's menu cursor at ($d08e.w, $d090.w)."""
    for _ in range(max_iters):
        x = h.peekw(0xD08E)
        y = h.peekw(0xD090)
        dx, dy = tx - x, ty - y
        if abs(dx) <= 4 and abs(dy) <= 4:
            break
        if abs(dx) > 4:
            h.key("Right" if dx > 0 else "Left", max(0.06, abs(dx) / 100.0))
            time.sleep(0.1)
        if abs(dy) > 4:
            h.key("Down" if dy > 0 else "Up", max(0.06, abs(dy) / 100.0))
            time.sleep(0.1)
    fx, fy = h.peekw(0xD08E), h.peekw(0xD090)
    print(f"  cursor ({fx}, {fy}) -> target ({tx}, {ty})")
    return fx, fy


def wait_for_flips(h: Hatari, min_flips: int = 2, timeout: float = 30.0) -> bool:
    seen = set()
    t0 = time.time()
    while time.time() - t0 < timeout:
        b = read_byte(h, 0xFF8201)
        if b is not None:
            seen.add(b)
            if len(seen) >= min_flips:
                print(f"  verified screen-base flipping across {[f'${x:02x}8000' for x in sorted(seen)]}")
                return True
        time.sleep(0.3)
    print(f"  WARNING: only saw screen bases {[f'${x:02x}8000' for x in sorted(seen)]}")
    return False


def screen_mean_rgb(h: Hatari, box: tuple[int, int, int, int]) -> tuple[float, float, float]:
    from PIL import Image, ImageStat
    p = h.shot()
    img = Image.open(p).convert("RGB").crop(box)
    m = ImageStat.Stat(img).mean
    return (m[0], m[1], m[2])


def wait_for_screen_change(h: Hatari, prev_sig, box: tuple[int, int, int, int],
                           timeout: float = 30.0, tol: float = 8.0) -> tuple[float, float, float]:
    t0 = time.time()
    while time.time() - t0 < timeout:
        cur = screen_mean_rgb(h, box)
        if sum(abs(a - b) for a, b in zip(cur, prev_sig)) > tol:
            return cur
        time.sleep(0.5)
    return screen_mean_rgb(h, box)


def wait_for_bright(h: Hatari, box: tuple[int, int, int, int], min_sum: float = 300.0,
                    max_sum: float = 766.0, timeout: float = 35.0, nudge_key: str | None = None) -> bool:
    t0 = time.time()
    while time.time() - t0 < timeout:
        r, g, b = screen_mean_rgb(h, box)
        s = r + g + b
        if min_sum <= s <= max_sum:
            return True
        if nudge_key:
            h.key(nudge_key, 0.15)
        time.sleep(0.8)
    return False


def cmd_boot(args):
    DUMPS.mkdir(parents=True, exist_ok=True)
    SNAPS.mkdir(parents=True, exist_ok=True)
    TMP.mkdir(parents=True, exist_ok=True)

    # ST picture sits at (96, 58) .. (736, 458) in 832x588 Hatari PNG
    upper_box = (250, 120, 580, 220)
    mid_box = (250, 250, 580, 350)

    h = make_hatari(snapshot=None, memsize_kb=args.memsize)
    try:
        print("1. Cold-booting RUNME.TOS -> HAGA -> menus...")
        time.sleep(8.0)
        h.key("c", 0.2); time.sleep(0.8)
        h.key("space", 0.2); time.sleep(9.0)
        # Skip cover art until Select Control Method appears (blue text on black bg)
        h.key("space", 0.2); time.sleep(3.0)
        h.key("3", 0.2); time.sleep(6.0)      # 3) Keyboard
        # Skip intro animation until bright Aircraft Identification Exam appears
        h.key("space", 0.2); time.sleep(6.0)
        ok_id = wait_for_bright(h, upper_box, min_sum=360.0, timeout=30.0)
        print(f"  ID exam visible={ok_id}")
        time.sleep(1.5)
        take_shot(h, DUMPS / "00a_id_exam.png")
        # Pass ID exam (cheat active: Return selects) -> wait until screen goes dark (Insert ROSTER)
        sig_id = screen_mean_rgb(h, upper_box)
        for _ in range(4):
            h.key("Return", 0.25); time.sleep(2.0)
            cur = screen_mean_rgb(h, upper_box)
            if sum(cur) < 120.0:
                break
        # Dismiss "Insert ROSTER disk" -> wait until Duty Roster (bright upper screen) appears
        time.sleep(1.0)
        for _ in range(3):
            h.key("space", 0.25); time.sleep(2.5)
            cur = screen_mean_rgb(h, upper_box)
            if sum(cur) > 360.0:
                break
        ok_roster = wait_for_bright(h, upper_box, min_sum=360.0, timeout=25.0)
        time.sleep(2.0)
        print(f"  Duty Roster visible={ok_roster}")
        take_shot(h, DUMPS / "00b_roster.png")

        print("2. Creating pilot 'a' on Duty Roster...")
        sig_r = screen_mean_rgb(h, mid_box)
        h.key("Escape", 0.35); time.sleep(1.5)
        h.key("a", 0.2); time.sleep(0.6)
        h.key("Return", 0.25); time.sleep(2.0)
        take_shot(h, DUMPS / "00c_pilot_created.png")
        # Select new pilot -> wait for Mission Assignment clipboard (table at $29bee = $009c)
        for attempt in range(4):
            h.key("Return", 0.25); time.sleep(3.5)
            if h.peekw(0x29BEE) == 0x009C:
                print(f"  Mission Assignment reached (attempt {attempt + 1})")
                break
        take_shot(h, DUMPS / "00d_mission.png")

        print("3. Navigating Mission Assignment -> Briefing -> Arming -> Begin Mission...")
        move_to(h, 195, 151) # Accept assignment (Y in [147..158])
        sig = screen_mean_rgb(h, upper_box)
        h.key("Return", 0.25)
        wait_for_screen_change(h, sig, upper_box, timeout=15.0)
        time.sleep(5.0)
        take_shot(h, DUMPS / "00e_briefing.png")

        move_to(h, 255, 176) # Exit Briefing Rm
        sig = screen_mean_rgb(h, upper_box)
        h.key("Return", 0.25)
        wait_for_screen_change(h, sig, upper_box, timeout=15.0)
        time.sleep(3.5)
        take_shot(h, DUMPS / "00f_aircraft.png")

        move_to(h, 160, 55)  # Select F-19
        sig = screen_mean_rgb(h, upper_box)
        h.key("Return", 0.25)
        wait_for_screen_change(h, sig, upper_box, timeout=15.0)
        time.sleep(3.0)

        move_to(h, 250, 122) # ARMING COMPLETE
        sig = screen_mean_rgb(h, upper_box)
        h.key("Return", 0.25)
        wait_for_screen_change(h, sig, upper_box, timeout=15.0)
        time.sleep(3.5)
        take_shot(h, DUMPS / "00g_notebook.png")

        move_to(h, 155, 152) # Begin Mission
        h.key("Return", 0.25)
        # Wait for F23 overlay ("HEAD" at $215b8)
        t0 = time.time()
        while time.time() - t0 < 35.0:
            if h.peekl(0x215B8) == 0x48454144:
                print("  F23 3D flight overlay detected at $215b8!")
                break
            time.sleep(1.0)
        time.sleep(3.0)

        ok = wait_for_flips(h, min_flips=2, timeout=20.0)
        take_shot(h, DUMPS / "01_cockpit_deck.png")
        h.savemem(str(SNAPS / "cockpit_deck.sav"))
        print(f"Saved cockpit_deck.sav (flipping={ok}, vbl={h.vbl()})")

        print("4. Taking off from USS America...")
        h.keypress(0x0B); time.sleep(0.4)     # 0 = Brakes off
        h._xdo("keydown", "Shift_L"); time.sleep(0.1)
        h.keypress(0x0D); time.sleep(0.1)     # Shift+= max throttle
        h.keypress(0x4E); time.sleep(0.1)     # Keypad +
        h._xdo("keyup", "Shift_L"); time.sleep(0.2)
        for _ in range(8):
            h.keypress(0x0D); time.sleep(0.12)
        time.sleep(5.5)
        take_shot(h, DUMPS / "01b_deck_roll.png")
        h.key("Down", 1.8)                    # Pull back stick to lift off
        time.sleep(2.0)
        h.keypress(0x07); time.sleep(0.5)     # 6 = Retract landing gear
        # Gentle nose-down trim so we level out above sea
        h.key("Up", 0.45); time.sleep(2.5)
        take_shot(h, DUMPS / "02_airborne_sea.png")
        h.savemem(str(SNAPS / "airborne_sea.sav"))
        print(f"Saved airborne_sea.sav (vbl={h.vbl()})")

        print("5. Slewing south (Alt+K, Training mode) toward Libya coastline...")
        for _ in range(6):
            h._xdo("keydown", "Alt_L"); time.sleep(0.08)
            h.keypress(0x25); time.sleep(0.12)  # K scancode = $25
            h._xdo("keyup", "Alt_L"); time.sleep(0.35)
        time.sleep(2.5)
        take_shot(h, DUMPS / "03_airborne_terrain.png")
        h.savemem(str(SNAPS / "airborne_terrain.sav"))
        print(f"Saved airborne_terrain.sav (vbl={h.vbl()})")
    finally:
        h.close()


def cmd_slew_terrain(args):
    """Adjust terrain snapshot from an existing airborne snapshot."""
    DUMPS.mkdir(parents=True, exist_ok=True)
    SNAPS.mkdir(parents=True, exist_ok=True)
    h = make_hatari(snapshot=args.snapshot, memsize_kb=1024)
    try:
        time.sleep(1.0)
        for k, n in [("n", args.north), ("s", args.south), ("e", args.east), ("w", args.west)]:
            sc = {"n": 0x17, "w": 0x24, "s": 0x25, "e": 0x26}[k]  # I, J, K, L
            for _ in range(n):
                h._xdo("keydown", "Alt_L"); time.sleep(0.08)
                h.keypress(sc); time.sleep(0.12)
                h._xdo("keyup", "Alt_L"); time.sleep(0.45)
        if args.pitch_up > 0:
            h.key("Down", args.pitch_up)
        if args.pitch_down > 0:
            h.key("Up", args.pitch_down)
        if args.bank_left > 0:
            h.key("Left", args.bank_left)
        if args.bank_right > 0:
            h.key("Right", args.bank_right)
        if args.settle > 0:
            time.sleep(args.settle)
        if args.out_shot:
            take_shot(h, DUMPS / args.out_shot)
        if args.out_snap:
            h.savemem(str(SNAPS / args.out_snap))
            print(f"Saved {args.out_snap} (vbl={h.vbl()})")
    finally:
        h.close()


def measure_flips(h: Hatari, vbls: int, action_fn=None) -> dict:
    """Watch both $ff8201.b and $ff8203.b changes over `vbls` VBLs."""
    vcmd = h.R / "v.cmd"
    vcmd.write_text("e VBL\nm $ff8200 4\n")
    h.debug("b all", 0.3)
    h.cmd(f"hatari-debug b ($ff8201).b ! ($ff8201).b :trace :file {vcmd}")
    h.cmd(f"hatari-debug b ($ff8203).b ! ($ff8203).b :trace :file {vcmd}")
    time.sleep(0.3)
    start = h._arm_vbl(vbls)
    if action_fn is not None:
        action_fn(h)
    out = h._wait_removed(start, timeout=300)
    h.debug("b all", 0.3)

    flip_vbls = []
    bases = []
    lines = out.splitlines()
    for i, ln in enumerate(lines):
        if re.search(r"\$ff820[13]\s*=\s*\$", ln, re.I):
            v = None
            base = None
            for j in range(i + 1, min(i + 10, len(lines))):
                if v is None:
                    mv = re.search(r"#(\d+) \(dec\)", lines[j])
                    if mv:
                        v = int(mv.group(1))
                if base is None:
                    mb = re.search(r"00ff8200:\s+[0-9a-f]{2}\s+([0-9a-f]{2})\s+[0-9a-f]{2}\s+([0-9a-f]{2})", lines[j], re.I)
                    if mb:
                        base = f"${mb.group(1)}{mb.group(2)}00"
            if v is not None and (not flip_vbls or flip_vbls[-1] != v):
                flip_vbls.append(v)
                if base:
                    bases.append(base)
            elif v is not None and bases and base and flip_vbls[-1] == v:
                # Update to the settled register pair written on the same VBL
                bases[-1] = base

    deltas = [b - a for a, b in zip(flip_vbls, flip_vbls[1:])]
    return {
        "vbls": vbls,
        "flips": len(flip_vbls),
        "fps": round(len(flip_vbls) * 50.0 / vbls, 2),
        "vbls_per_frame": round(vbls / len(flip_vbls), 2) if flip_vbls else None,
        "delta_hist": dict(sorted(collections.Counter(deltas).items())),
        "unique_screen_bases": sorted(set(bases)),
        "sample_deltas": deltas[:20],
        "sample_bases": bases[:10],
    }


def capture_profile(h: Hatari, vbls: int, prof_path: Path, action_fn=None):
    h.debug("b all", 0.3)
    end_cmd = h.R / "end.cmd"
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
    top = sorted(rows, key=lambda r: -r[4])[:30]
    return {
        "distinct_pcs": len(rows),
        "total_cycles": total,
        "eff_vbls": round(eff_vbls, 2),
        "rom_cycles": sum(r[4] for r in rows if r[0] >= 0xE00000),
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


def apply_setup(h: Hatari, setup: str | None):
    if not setup or setup == "none":
        return
    if setup == "trackcam":
        # + key on mainboard ($0d or $4e) switches right MFD to Tracking Camera; also toggle Alt+D detail=0/default
        h.keypress(0x0D); time.sleep(0.5)
        h.keypress(0x31); time.sleep(0.5)  # N = designate target ahead
        h.keypress(0x4E); time.sleep(1.5)  # keypad + / track cam ahead
    elif setup == "chase":
        # Shift + F2 = chase plane view (F2 scancode = $3c)
        h._xdo("keydown", "Shift_L"); time.sleep(0.08)
        h.keypress(0x3C); time.sleep(0.15)
        h._xdo("keyup", "Shift_L"); time.sleep(1.5)
    elif setup == "no_mfd":
        # Toggle left CRT off? F3 toggles left map mode
        h.keypress(0x3D); time.sleep(1.0)
    elif setup == "f5_ordnance":
        h.keypress(0x3F); time.sleep(1.0)
    elif setup == "zoom_in":
        h.keypress(0x2C); time.sleep(0.5)  # Z
        h.keypress(0x2C); time.sleep(1.0)
    elif setup == "cockpit_hud":
        # F4 = data on right CRT
        h.keypress(0x3E); time.sleep(1.0)
    else:
        raise ValueError(f"Unknown setup: {setup}")


def make_action(kind: str | None):
    if not kind or kind == "idle":
        return None
    if kind == "bank_left":
        def fn(h: Hatari):
            h._xdo("keydown", "Left")
            time.sleep(1.4)
            h._xdo("keyup", "Left")
            h._xdo("keydown", "Right")
            time.sleep(1.4)
            h._xdo("keyup", "Right")
            h._xdo("keydown", "Left")
            time.sleep(1.2)
            h._xdo("keyup", "Left")
        return fn
    if kind == "turn_right":
        def fn(h: Hatari):
            h._xdo("keydown", "Right")
            time.sleep(3.5)
            h._xdo("keyup", "Right")
        return fn
    raise ValueError(f"Unknown action: {kind}")


def run_hwscan_seeded(ram_path: Path, prof_path: Path, out_path: Path):
    rx = re.compile(r"^\$([0-9a-f]+)\s+")
    pcs = sorted({
        int(m.group(1), 16)
        for ln in prof_path.read_text(errors="replace").splitlines()
        if (m := rx.match(ln)) and 0x1000 <= int(m.group(1), 16) < 0x80000
    })
    # Default scan
    cmd_def = [
        sys.executable, str(BENCH / "tools" / "hwscan.py"), str(ram_path),
        "--range", "1000-80000", "--min", "warn", "--hide-low", "--no-ptr",
    ]
    r_def = subprocess.run(cmd_def, capture_output=True, text=True, timeout=60)

    # Seeded scan using bucketed PCs (cap at 120 seeds so argv stays small)
    step = max(1, len(pcs) // 120)
    seeds = pcs[::step]
    cmd_seed = [
        sys.executable, str(BENCH / "tools" / "hwscan.py"), str(ram_path),
        "--range", "1000-80000", "--min", "warn", "--hide-low", "--no-ptr",
    ]
    for s in seeds:
        cmd_seed += ["--seed", f"{s:x}"]
    r_seed = subprocess.run(cmd_seed, capture_output=True, text=True, timeout=120)

    # Also scan full range with low-confidence hits included for completeness (crit only)
    cmd_low = [
        sys.executable, str(BENCH / "tools" / "hwscan.py"), str(ram_path),
        "--range", "1000-80000", "--min", "crit", "--no-ptr",
    ]
    r_low = subprocess.run(cmd_low, capture_output=True, text=True, timeout=60)

    out_path.write_text(
        "=== DEFAULT SCAN (warn+, high-conf) ===\n"
        + r_def.stdout
        + (f"\nSTDERR:\n{r_def.stderr}\n" if r_def.stderr else "")
        + f"\n=== SEEDED SCAN ({len(seeds)} seeds from {len(pcs)} active PCs, warn+, high-conf) ===\n"
        + r_seed.stdout
        + (f"\nSTDERR:\n{r_seed.stderr}\n" if r_seed.stderr else "")
        + "\n=== CRIT SCAN INCL. LOW-CONF ===\n"
        + r_low.stdout
        + (f"\nSTDERR:\n{r_low.stderr}\n" if r_low.stderr else "")
    )
    print(f"Saved hwscan -> {out_path} ({len(seeds)} seeds)")


def cmd_scenario(args):
    DUMPS.mkdir(parents=True, exist_ok=True)
    TMP.mkdir(parents=True, exist_ok=True)
    snap = Path(args.snapshot) if Path(args.snapshot).is_absolute() else GAME_DIR / args.snapshot
    h = make_hatari(snapshot=snap, memsize_kb=args.memsize)
    try:
        time.sleep(1.0)
        apply_setup(h, args.setup)
        name = args.name
        take_shot(h, DUMPS / f"{name}_before.png")
        flips = measure_flips(h, args.vbls, action_fn=make_action(args.action))
        take_shot(h, DUMPS / f"{name}_mid.png")

        prof_path = h.R / f"prof_{name}.txt"
        capture_profile(h, args.vbls, prof_path, action_fn=make_action(args.action))
        shutil.copy2(prof_path, DUMPS / f"prof_{name}.txt")
        take_shot(h, DUMPS / f"{name}_after.png")

        hw = read_hw_state(h)
        summary = parse_summary(DUMPS / f"prof_{name}.txt")
        res = {"name": name, "snapshot": str(snap.name), "setup": args.setup, "action": args.action,
               "hw_state": hw, "flips": flips, "profile": summary}
        (DUMPS / f"meta_{name}.json").write_text(json.dumps(res, indent=2))
        print(json.dumps({
            "name": name,
            "flips": flips,
            "distinct_pcs": summary["distinct_pcs"],
            "total_cycles": summary["total_cycles"],
            "eff_vbls": summary["eff_vbls"],
            "screen_base": hw["regs"].get("screen_base"),
            "v70": hw["vectors"]["vbl_70"],
            "v114": hw["vectors"]["timer_c_114"],
            "v118": hw["vectors"]["ikbd_118"],
            "v120": hw["vectors"]["timer_b_120"],
            "v134": hw["vectors"]["timer_a_134"],
        }, indent=2))

        if args.dump_ram:
            ram_tmp = h.R / "ram_flight.bin"
            h.dump(str(ram_tmp), 0, args.memsize * 1024)
            shutil.copy2(ram_tmp, DUMPS / "ram_flight.bin")
            run_hwscan_seeded(DUMPS / "ram_flight.bin", DUMPS / f"prof_{name}.txt", DUMPS / "hwscan_flight.txt")
    finally:
        h.close()


def cmd_clock_test(args):
    DUMPS.mkdir(parents=True, exist_ok=True)
    TMP.mkdir(parents=True, exist_ok=True)
    snap = Path(args.snapshot) if Path(args.snapshot).is_absolute() else GAME_DIR / args.snapshot
    results = {}
    for mhz in (8, 16):
        h = make_hatari(snapshot=snap, memsize_kb=1024)
        try:
            time.sleep(1.0)
            if mhz != 8:
                h.set_cpuclock(mhz)
            take_shot(h, DUMPS / f"clock_{mhz}mhz_before.png")
            ram0 = h.R / f"clock_{mhz}_0.bin"
            h.dump(str(ram0), 0, 0x80000)
            v0 = h.vbl()
            flips = measure_flips(h, args.vbls)
            v1 = h.vbl()
            ram1 = h.R / f"clock_{mhz}_1.bin"
            h.dump(str(ram1), 0, 0x80000)
            take_shot(h, DUMPS / f"clock_{mhz}mhz_after.png")
            # Save small diff summary of changed words in low RAM ($1000..$30000) excluding stack/screen
            b0 = ram0.read_bytes()
            b1 = ram1.read_bytes()
            changed = []
            for a in range(0x1000, 0x30000, 2):
                w0 = (b0[a] << 8) | b0[a + 1]
                w1 = (b1[a] << 8) | b1[a + 1]
                if w0 != w1:
                    changed.append((f"${a:06x}", w0, w1, w1 - w0))
            results[f"{mhz}mhz"] = {
                "v0": v0, "v1": v1, "elapsed_vbls": v1 - v0,
                "flips": flips,
                "changed_word_count_1000_30000": len(changed),
                "changed_sample": changed[:40],
            }
            # Persist full 1000..30000 before/after bins for exact diffing later
            shutil.copy2(ram0, DUMPS / f"clock_{mhz}_before.bin")
            shutil.copy2(ram1, DUMPS / f"clock_{mhz}_after.bin")
            print(f"{mhz} MHz: flips={flips['flips']} fps={flips['fps']} vbls/f={flips['vbls_per_frame']} deltas={flips['delta_hist']}")
        finally:
            h.close()
    (DUMPS / "clock_test.json").write_text(json.dumps(results, indent=2))


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    pb = sub.add_parser("boot")
    pb.add_argument("--memsize", type=int, default=1024)

    psl = sub.add_parser("slew")
    psl.add_argument("--snapshot", required=True)
    psl.add_argument("--north", type=int, default=0)
    psl.add_argument("--south", type=int, default=0)
    psl.add_argument("--east", type=int, default=0)
    psl.add_argument("--west", type=int, default=0)
    psl.add_argument("--pitch-up", type=float, default=0.0)
    psl.add_argument("--pitch-down", type=float, default=0.0)
    psl.add_argument("--bank-left", type=float, default=0.0)
    psl.add_argument("--bank-right", type=float, default=0.0)
    psl.add_argument("--settle", type=float, default=1.5)
    psl.add_argument("--out-shot", default="")
    psl.add_argument("--out-snap", default="")

    ps = sub.add_parser("scenario")
    ps.add_argument("--name", required=True)
    ps.add_argument("--snapshot", required=True)
    ps.add_argument("--vbls", type=int, default=300)
    ps.add_argument("--memsize", type=int, default=1024)
    ps.add_argument("--setup", default="none")
    ps.add_argument("--action", default="idle")
    ps.add_argument("--dump-ram", action="store_true")

    pc = sub.add_parser("clock_test")
    pc.add_argument("--snapshot", required=True)
    pc.add_argument("--vbls", type=int, default=300)

    args = ap.parse_args()
    if args.cmd == "boot":
        cmd_boot(args)
    elif args.cmd == "slew":
        cmd_slew_terrain(args)
    elif args.cmd == "scenario":
        cmd_scenario(args)
    elif args.cmd == "clock_test":
        cmd_clock_test(args)


if __name__ == "__main__":
    main()
