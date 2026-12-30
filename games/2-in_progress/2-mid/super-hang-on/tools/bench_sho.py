#!/usr/bin/env python3
"""Multi-machine boot, visual capture & 200 Hz race-speed parity benchmark for Super Hang-On Enhanced.

Runs build/game/RUNME.TOS on any subset of: st, ste, megaste, tt, falcon.
Uses atomic Hatari :file breakpoint snapshots on exact race-clock values ($786e.w)
and reads RT_BASE+$04 ($0ec004) rt_frame_cnt + VBL count on the exact Timer C tick.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import sys
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_ROOT = GAME_DIR.parent.parent.parent.parent
sys.path.insert(0, str(BENCH_ROOT / "tools"))
from stharness import Hatari, TOS  # noqa: E402

RT_BASE = 0x0EC000
RT_FRAME_CNT = RT_BASE + 0x04
RT_RIVAL_DRAWS = RT_BASE + 0x08
RT_RIVAL_SUB8 = RT_BASE + 0x0C
RT_RIVAL_SMASK = RT_BASE + 0x10
RT_PRESHIFT_MODE = RT_BASE + 0x12
RT_POOL_END = RT_BASE + 0x14

CONFIGS = {
    "st": dict(machine="st", tos=TOS["1.04"], memsize_kb=1024, extra=["--cpuclock", "8", "--joy1", "keys", "--debug-except", "none"]),
    "st60": dict(machine="st", tos=TOS["1.04"], memsize_kb=1024, extra=["--cpuclock", "8", "--joy1", "keys", "--debug-except", "none"], hz60=True),
    "ste": dict(machine="ste", tos=TOS["1.62"], memsize_kb=1024, extra=["--cpuclock", "8", "--joy1", "keys", "--debug-except", "none"]),
    "ste60": dict(machine="ste", tos=TOS["1.62"], memsize_kb=1024, extra=["--cpuclock", "8", "--joy1", "keys", "--debug-except", "none"], hz60=True),
    "ste2": dict(machine="ste", tos=TOS["1.62"], memsize_kb=2048, extra=["--cpuclock", "8", "--joy1", "keys", "--debug-except", "none"]),
    "ste2_60": dict(machine="ste", tos=TOS["1.62"], memsize_kb=2048, extra=["--cpuclock", "8", "--joy1", "keys", "--debug-except", "none"], hz60=True),
    "megaste": dict(
        machine="megaste", tos=TOS["2.06"], memsize_kb=2048,
        extra=["--cpuclock", "16", "--joy1", "keys", "--debug-except", "none"],
        megaste_16=True,
    ),
    "megaste_nc": dict(
        machine="megaste", tos=TOS["2.06"], memsize_kb=2048,
        extra=["--cpuclock", "16", "--joy1", "keys", "--debug-except", "none"],
        megaste_16=True,
        megaste_cache_off=True,
    ),
    "tt": dict(
        machine="tt", tos=BENCH_ROOT / "tos" / "TOS_3_06_uk.img", memsize_kb=4096,
        extra=["--cpuclock", "32", "--mmu", "true", "--monitor", "vga", "--joy1", "keys", "--debug-except", "none"],
    ),
    "falcon": dict(
        machine="falcon", tos=TOS["4.02"], memsize_kb=14336,
        extra=["--cpuclock", "16", "--monitor", "rgb", "--joy1", "keys", "--debug-except", "none"],
    ),
}


def rd_hex(h: Hatari, addr: int, n: int) -> bytes:
    for _ in range(3):
        out = h.debug(f"m ${addr:x} {n}", 0.3)
        for ln in out.splitlines():
            m = re.match(rf"^{addr:08x}:\s+((?:[0-9a-f]{{2}}\s*)+)", ln.strip(), re.I)
            if m:
                buf = bytes.fromhex(m.group(1).replace(" ", ""))
                if len(buf) >= n:
                    return buf[:n]
        time.sleep(0.05)
    return b""


def r8(h: Hatari, addr: int) -> int:
    b = rd_hex(h, addr, 1)
    return b[0] if b else -1


def parse_snapshot_log(text: str) -> dict:
    def grab(addr: int, n: int) -> bytes:
        hits = re.findall(rf"^{addr:08x}:\s+((?:[0-9a-f]{{2}}\s*)+)", text, re.M | re.I)
        if not hits:
            return b""
        buf = bytes.fromhex(hits[-1].replace(" ", ""))
        return buf[:n] if len(buf) >= n else b""

    b78 = grab(0x786E, 2)
    b7d = grab(0x7D60, 6)
    b82 = grab(0x828A, 2)
    b85 = grab(0x8532, 8)
    bfr = grab(RT_FRAME_CNT, 4)
    brv = grab(RT_RIVAL_DRAWS, 16)  # draws.l, sub8.l, smask.w, mode.w, pool_end.l
    mv = re.findall(r"#(\d+) \(dec\)", text)
    sec, tenth = (b78[0], b78[1]) if len(b78) == 2 else (-1, -1)
    return {
        "clock_tenths": sec * 10 + tenth if (0 <= sec < 120 and 0 <= tenth < 10) else -1,
        "player_x": int.from_bytes(b7d[0:2], "big", signed=True) if len(b7d) == 6 else 0,
        "dist": int.from_bytes(b7d[4:6], "big", signed=False) if len(b7d) == 6 else 0,
        "speed": int.from_bytes(b82, "big", signed=False) if len(b82) == 2 else 0,
        "rival0_x": int.from_bytes(b85[2:4], "big", signed=True) if len(b85) == 8 else 0,
        "rival0_z": b85[6] if len(b85) == 8 else 0,
        "frames": int.from_bytes(bfr, "big", signed=False) if len(bfr) == 4 else 0,
        "rival_draws": int.from_bytes(brv[0:4], "big", signed=False) if len(brv) == 16 else 0,
        "rival_sub8": int.from_bytes(brv[4:8], "big", signed=False) if len(brv) == 16 else 0,
        "rival_smask": int.from_bytes(brv[8:10], "big", signed=False) if len(brv) == 16 else 0,
        "preshift_mode": int.from_bytes(brv[10:12], "big", signed=False) if len(brv) == 16 else -1,
        "pool_end": int.from_bytes(brv[12:16], "big", signed=False) if len(brv) == 16 else 0,
        "vbl": int(mv[-1]) if mv else 0,
    }


def wait_clock_snap(h: Hatari, target_tenths: int, cmd_path: Path, timeout: float = 30.0) -> dict:
    sec, tenth = divmod(target_tenths + 1, 10)
    word = (sec << 8) | tenth
    h.debug("b all", 0.15)
    start = len(h._logtext())
    h.cmd(f"hatari-debug b ($786e).w < ${word:04x} :trace :once :file {cmd_path}")
    try:
        out = h._wait_removed(start, timeout=timeout)
    except TimeoutError:
        cur = rd_hex(h, 0x786E, 2)
        print(f"  TIMEOUT waiting for <= ${word:04x} (cur={cur.hex()}), log tail:\n{h._logtext()[start:][-400:]}", flush=True)
        raise
    return parse_snapshot_log(out)


def save_shot(h: Hatari, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    h.cmd("hatari-shortcut screenshot")
    time.sleep(0.5)
    shots = sorted((h.R / "shots").glob("*.png"))
    if shots:
        shutil.copy2(shots[-1], dst)


def focus_hatari(h: Hatari) -> str:
    ids = h._xdo("search", "--onlyvisible", "--name", "Hatari").stdout.split()
    if not ids:
        ids = h._xdo("search", "--name", "Hatari").stdout.split()
    win = ids[-1] if ids else h.win
    h.win = win
    h._xdo("windowfocus", win)
    h._xdo("windowactivate", win)
    return win


def wait_for_game(h: Hatari, is_mste: bool, title_dst: Path, is_60hz: bool = False, boot_timeout: float = 30.0, mste_cache_off: bool = False) -> bool:
    # Let TOS & RUNME.TOS draw the Boot Menu, then press Return (ST scancode 28) for Option 1
    time.sleep(5.0)
    t0 = time.monotonic()
    last_ret = 0.0
    booted = False
    while time.monotonic() - t0 < boot_timeout:
        v70 = rd_hex(h, 0x70, 4)
        if v70 == b"\x00\x00\x1a\x92" and r8(h, 0x753C) == 0xFF and r8(h, 0x7524) == 0:
            booted = True
            break
        gam_sig = rd_hex(h, 0x0900, 4)
        if gam_sig != b"\x60\x00\x0b\x96" and (time.monotonic() - last_ret) >= 2.0:
            h.keypress(28)
            last_ret = time.monotonic()
        time.sleep(0.8)
    if not booted:
        return False

    if is_mste and mste_cache_off:
        # Mega STE explicit cache-OFF test ($ff8e21=$02); normal megaste runs unpoked cold boot!
        h.debug("w $ff8e21 2", 0.25)

    time.sleep(0.8)
    save_shot(h, title_dst)

    # Navigate: wait for options screen -> Joystick ('c', scancode 46) -> Start -> Africa -> Outride a Crisis
    focus_hatari(h)
    t_opt = time.monotonic()
    while time.monotonic() - t_opt < 12.0:
        if r8(h, 0x8293) == 0xFF:
            break
        h.keypress(46)
        time.sleep(0.6)
    if r8(h, 0x8293) != 0xFF:
        return False
    if is_60hz:
        # Press 'r' (scancode 19) on Options screen to toggle 50/60 Hz ($ff820a bit 1 == 0 => 60 Hz)
        h.keypress(19)
        time.sleep(0.8)
        if (r8(h, 0xFF820A) & 2) != 0:
            h.keypress(19)
            time.sleep(0.8)
    for step_wait in (1.0, 1.5, 1.5):
        focus_hatari(h)
        time.sleep(0.05)
        h.key("Control_R", hold=0.12)
        time.sleep(step_wait)

    # Wait up to 20s for lights-out live driving ($7524 != 0 AND $8293 == $ff AND $7875 != 0)
    # Only nudge Control_R if countdown clock hasn't been initialized yet ($786e == 0).
    t0 = time.monotonic()
    while time.monotonic() - t0 < 20.0:
        b75 = r8(h, 0x7524)
        b8293 = r8(h, 0x8293)
        b78 = rd_hex(h, 0x786E, 8)
        if b75 != 0 and b8293 == 0xFF and len(b78) == 8 and b78[7] != 0 and (b78[0] * 10 + b78[1]) >= 150:
            return True
        if b75 == 0 and (not b78 or b78[0] == 0):
            focus_hatari(h)
            time.sleep(0.05)
            h.key("Control_R", hold=0.12)
        time.sleep(0.5)
    return False


def bench_one(name: str, out_dir: Path, is_2mb: bool = False) -> dict:
    cfg = dict(CONFIGS[name])
    is_mste = cfg.pop("megaste_16", False)
    mste_cache_off = cfg.pop("megaste_cache_off", False)
    is_60hz = cfg.pop("hz60", False)
    build_game = GAME_DIR / "build" / ("game_2mb" if is_2mb else "game")
    h = None
    try:
        h = Hatari(
            game_dir=build_game,
            snapshot=None,
            autorun="C:\\RUNME.TOS",
            sound=True,
            **cfg,
        )
        cmd_path = h.R / "snap.cmd"
        cmd_path.write_text(
            "m $786e 2\n"
            "m $7d60 6\n"
            "m $828a 2\n"
            "m $8532 8\n"
            f"m ${RT_FRAME_CNT:x} 4\n"
            f"m ${RT_RIVAL_DRAWS:x} 16\n"
            "e VBL\n"
        )

        title_dst = out_dir / f"title_{name}.png"
        ok = wait_for_game(h, is_mste, title_dst, is_60hz=is_60hz, boot_timeout=(40.0 if is_2mb else 30.0), mste_cache_off=mste_cache_off)
        if not ok:
            fail_shot = out_dir / f"fail_{name}.png"
            save_shot(h, fail_shot)
            rtxt = h.debug("r", 0.3).strip()[:300]
            return {"machine": name, "ok": False, "regs": rtxt, "title_shot": str(title_dst), "fail_shot": str(fail_shot)}

        # Also handle Hatari window focus so Up/Right always register
        focus_hatari(h)
        time.sleep(0.1)
        h._xdo("keydown", "Up")
        # Wait up to 1.0s to confirm Up key latched (speed > 95 km/h)
        t_up = time.monotonic()
        latched = False
        while time.monotonic() - t_up < 1.0:
            sb = rd_hex(h, 0x828A, 2)
            if len(sb) == 2 and int.from_bytes(sb, "big") > 95:
                latched = True
                break
            time.sleep(0.1)
        if not latched:
            h._xdo("keyup", "Up")
            focus_hatari(h)
            time.sleep(0.15)
            h._xdo("keydown", "Up")
            time.sleep(0.3)

        cur_b = rd_hex(h, 0x786E, 2)
        cur_t = cur_b[0] * 10 + cur_b[1]
        t_start = 485 if cur_t >= 488 else (cur_t - 3)
        t_a_end = t_start - 30
        t_b_end = t_a_end - 15

        # Phase A: straight acceleration for 3.0 s game clock (30 tenths)
        try:
            s0 = wait_clock_snap(h, t_start, cmd_path)
            s1 = wait_clock_snap(h, t_a_end, cmd_path)
            # Phase B: steer right + accelerate for 1.5 s game clock (15 tenths)
            h._xdo("keydown", "Right")
            try:
                s2 = wait_clock_snap(h, t_b_end, cmd_path)
            finally:
                h._xdo("keyup", "Right")
        finally:
            h._xdo("keyup", "Up")

        race_dst = out_dir / f"race_{name}.png"
        save_shot(h, race_dst)

        # Read metadata AFTER measurement so debugger pauses don't burn Africa S1 straightaway!
        ff8e21 = r8(h, 0xFF8E21) if is_mste else None
        sptr_b = rd_hex(h, 0x764C, 4)
        sptr = int.from_bytes(sptr_b, "big") if len(sptr_b) == 4 else 0
        aud_mode = r8(h, 0x1F4000) if is_2mb else None
        stereo = r8(h, 0x1F4001) if is_2mb else None
        aud_run = int.from_bytes(rd_hex(h, 0x1F4002, 2), "big") if is_2mb else None
        c0_ptr_b = rd_hex(h, 0x7512, 4)
        c0_ptr = int.from_bytes(c0_ptr_b, "big") if len(c0_ptr_b) == 4 else 0
        c0_nstg_b = rd_hex(h, c0_ptr + 0x28, 4) if c0_ptr else b""
        c0_nstg = int.from_bytes(c0_nstg_b, "big") if len(c0_nstg_b) == 4 else -1
        c0_hdr = rd_hex(h, c0_ptr, 8).hex() if c0_ptr else ""

        a_dt_s = (s0["clock_tenths"] - s1["clock_tenths"]) / 10.0
        b_dt_s = (s1["clock_tenths"] - s2["clock_tenths"]) / 10.0
        a_fr = s1["frames"] - s0["frames"]
        b_fr = s2["frames"] - s1["frames"]
        a_vb = s1["vbl"] - s0["vbl"]
        b_vb = s2["vbl"] - s1["vbl"]
        return {
            "machine": name,
            "ok": True,
            "ff8e21": f"${ff8e21:02x}" if ff8e21 is not None else None,
            "screen_ptr": f"${sptr:06x}",
            "preshift_mode": s2["preshift_mode"],
            "pool_end": f"${s2['pool_end']:06x}",
            "aud_mode": aud_mode,
            "aud_run": aud_run,
            "stereo": stereo,
            "c0_ptr": f"${c0_ptr:06x}",
            "c0_nstg": c0_nstg,
            "c0_hdr": c0_hdr,
            "t_start_tenths": t_start,
            "rival_draws": s2["rival_draws"],
            "rival_sub8_draws": s2["rival_sub8"],
            "rival_shift_mask": f"0b{s2['rival_smask']:08b}",
            "phase_a_accel_3s": {
                "clock_s": a_dt_s,
                "frames": a_fr,
                "vbls": a_vb,
                "fps": round(a_fr / a_dt_s, 2) if a_dt_s else 0,
                "vbls_per_frame": round(a_vb / a_fr, 2) if a_fr else None,
                "speed_start": s0["speed"],
                "speed_end": s1["speed"],
                "dist_delta": s1["dist"] - s0["dist"],
                "dist_per_s": round((s1["dist"] - s0["dist"]) / a_dt_s, 1) if a_dt_s else 0,
            },
            "phase_b_steer_08s": {
                "clock_s": b_dt_s,
                "frames": b_fr,
                "vbls": b_vb,
                "fps": round(b_fr / b_dt_s, 2) if b_dt_s else 0,
                "x_start": s1["player_x"],
                "x_end": s2["player_x"],
                "x_delta": s2["player_x"] - s1["player_x"],
                "dist_delta": s2["dist"] - s1["dist"],
                "speed_end": s2["speed"],
            },
            "title_shot": str(title_dst),
            "race_shot": str(race_dst),
        }
    finally:
        if h is not None:
            h.close()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--2mb", dest="is_2mb", action="store_true", help="Benchmark build/game_2mb (Arcade 2MB Edition v2.0)")
    ap.add_argument("machines", nargs="*", default=["ste", "st", "megaste", "tt", "falcon"])
    args = ap.parse_args()
    out_dir = GAME_DIR / "work" / "dumps"
    out_dir.mkdir(parents=True, exist_ok=True)
    results = []
    for m in args.machines:
        print(f"=== Benchmarking {m} ({'2MB v2.0' if args.is_2mb else '1MB v1.1'}) ===", flush=True)
        res = bench_one(m, out_dir, is_2mb=args.is_2mb)
        results.append(res)
        print(json.dumps(res, indent=2), flush=True)
    out_json = out_dir / ("bench_2mb_v20.json" if args.is_2mb else "bench_phase2.json")
    out_json.write_text(json.dumps(results, indent=2))


if __name__ == "__main__":
    main()
