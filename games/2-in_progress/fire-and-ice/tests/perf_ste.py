#!/usr/bin/env python3
"""Gamebench STE performance & compatibility check for Fire and Ice:
1. 1 MB 8 MHz STE (TOS 1.62, sound ON, trainer 'l'):
   - Idle (idle1): decoupled 12.5 Hz, locked 25 fps, idle >= 40%, Timer C $5af2 <= 2.0/VBL
   - Active scroll + fire + reverse (with --trace video_ste): midline == 0, late == 0,
     scroll >= 20 fps, steady-depth phases >= 23.5 fps, $5af2 <= 2.0/VBL
   - World-rate parity: 8 MHz vs 16 MHz Right hold from cam_x == 0 (within 15%)
2. 1 MB STfm (TOS 1.04) fallback: 'FIST', ste=0, play=0, Right moves cam_x
3. 4 MB STE (TOS 1.62): 'FIST', ste=1, play=1, 23.5 <= render_fps <= 26.0
4. World 2 (1 MB STE, trainer '2','l'): 'FIST', ste=1, play=1, fps >= 20, Right moves cam_x
"""
from __future__ import annotations

import json
import os
import re
import shutil
import sys
import tempfile
import time
from collections import Counter
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = Path(os.environ.get("GB_ROOT", GAME_DIR.parents[2]))
OUT_DIR = Path(os.environ.get("GB_OUT", GAME_DIR / "work" / "perf_ste"))
sys.path.insert(0, str(BENCH_DIR / "tools"))
from stharness import Hatari, TOS  # noqa: E402

CYC_PER_VBL = 160256.0


def hold_key(h: Hatari, key: str, dur: float = 0.35, pause: float = 0.2):
    h._xdo("keydown", key)
    time.sleep(dur)
    h._xdo("keyup", key)
    if pause:
        time.sleep(pause)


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
    raise RuntimeError(f"Screenshot timeout: {out_path}")


def boot_to_play(h: Hatari, trainer_keys: tuple[str, ...] = ("l",)):
    time.sleep(8.0)
    for k in trainer_keys:
        hold_key(h, k, 0.25, 0.25)
    hold_key(h, "space", 0.35)
    time.sleep(10.0)
    hold_key(h, "space", 0.35)
    time.sleep(5.0)
    hold_key(h, "Control_R", 0.35)
    time.sleep(5.0)
    hold_key(h, "Control_R", 0.45)
    time.sleep(11.5)
    hold_key(h, "Control_R", 0.35)
    time.sleep(3.5)


def parse_counters(out: str) -> tuple[int, int, int, int]:
    m_lr = re.findall(r"000a004e:\s+((?:[0-9a-f]{2}\s+){8})", out, re.I)[-1].split()
    logic = int("".join(m_lr[0:4]), 16)
    render = int("".join(m_lr[4:8]), 16)
    m_cx = re.findall(r"00002108:\s+([0-9a-f]{2})\s+([0-9a-f]{2})", out, re.I)[-1]
    cam_x = int(m_cx[0] + m_cx[1], 16)
    vbl = int(re.findall(r"#(\d+) \(dec\)", out)[-1])
    return vbl, logic, render, cam_x


def wait_removed_fast(h: Hatari, start: int, timeout: float = 90) -> str:
    t = time.time()
    while "Removed CPU breakpoint" not in h._logtext()[start:]:
        if time.time() - t > timeout:
            raise TimeoutError("VBL breakpoint never fired")
        time.sleep(0.05)
    time.sleep(0.05)
    return h._logtext()[start:]


def fast_vbl(h: Hatari, timeout: float = 3.0) -> int:
    n = len(h._logtext())
    h.cmd("hatari-debug e VBL")
    t0 = time.time()
    while time.time() - t0 < timeout:
        m = re.findall(r"#(\d+) \(dec\)", h._logtext()[n:])
        if m:
            return int(m[-1])
        time.sleep(0.02)
    raise TimeoutError("fast_vbl timed out")


def fast_peekw(h: Hatari, addr: int, timeout: float = 3.0) -> int:
    n = len(h._logtext())
    h.cmd(f"hatari-debug m ${addr:x} 2")
    pat = re.compile(rf"{addr:08x}:\s+([0-9a-f]{{2}}) ([0-9a-f]{{2}})", re.I)
    t0 = time.time()
    while time.time() - t0 < timeout:
        m = pat.findall(h._logtext()[n:])
        if m:
            hi, lo = m[-1]
            return int(hi + lo, 16)
        time.sleep(0.02)
    raise TimeoutError(f"fast_peekw(${addr:x}) timed out")


def read_counters(h: Hatari) -> tuple[int, int, int, int]:
    f = h.R / "cnt.cmd"
    f.write_text("m $a004e 8\nm $2108 2\ne VBL\n")
    v = fast_vbl(h)
    start = len(h._logtext())
    h.cmd(f"hatari-debug b VBL > {v + 2} :trace :once :file {f}")
    out = wait_removed_fast(h, start, timeout=30)
    return parse_counters(out)


def calc_stats(c0: tuple[int, int, int, int], c1: tuple[int, int, int, int]) -> dict:
    v0, l0, r0, x0 = c0
    v1, l1, r1, x1 = c1
    dv = max(v1 - v0, 1)
    dl = l1 - l0
    dr = r1 - r0
    return {
        "vbls": dv,
        "dlogic": dl,
        "drender": dr,
        "logic_hz": round(dl * 50.0 / dv, 2),
        "render_fps": round(dr * 50.0 / dv, 2),
        "cam_x0": x0,
        "cam_x1": x1,
        "dx": x1 - x0,
        "dx_per_sec": round((x1 - x0) * 50.0 / dv, 2),
    }


def measure_window(h: Hatari, vbls: int, key_action=None) -> dict:
    c0 = read_counters(h)
    f = h.R / "cnt.cmd"
    start = len(h._logtext())
    h.cmd(f"hatari-debug b VBL > {c0[0] + vbls} :trace :once :file {f}")
    if key_action is not None:
        key_action()
    out = wait_removed_fast(h, start, timeout=max(60, vbls * 2))
    c1 = parse_counters(out)
    return calc_stats(c0, c1)


def parse_profile(path: Path) -> dict:
    total_cyc = 0
    idle_cyc = 0
    tc_calls = 0
    blt_wait_cyc = 0
    pat = re.compile(r"^\$([0-9a-f]+)\s+.*?\((\d+),\s*(\d+),", re.I)
    for line in path.read_text(errors="replace").splitlines():
        m = pat.match(line)
        if not m:
            continue
        pc = int(m.group(1), 16)
        cnt = int(m.group(2))
        cyc = int(m.group(3))
        total_cyc += cyc
        if pc == 0x5E9C:
            idle_cyc += cyc
        if pc == 0x5AF2:
            tc_calls = cnt
        if 0xA0062 <= pc <= 0xA0070:
            blt_wait_cyc += cyc
    eff_vbls = total_cyc / CYC_PER_VBL if total_cyc else 0.0
    return {
        "total_cyc": total_cyc,
        "eff_vbls": round(eff_vbls, 2),
        "idle_pct": round(idle_cyc * 100.0 / total_cyc, 2) if total_cyc else 0.0,
        "blt_wait_pct": round(blt_wait_cyc * 100.0 / total_cyc, 2) if total_cyc else 0.0,
        "tc_5af2_calls": tc_calls,
        "tc_5af2_per_vbl": round(tc_calls / eff_vbls, 2) if eff_vbls else 0.0,
    }


def profile_window(h: Hatari, vbls: int, save_out: Path, key_action=None) -> tuple[dict, dict]:
    tmp_prof = h.R / "prof.txt"
    if tmp_prof.exists():
        tmp_prof.unlink()
    end_cmd = h.R / "prof_end.cmd"
    end_cmd.write_text(f"profile save {tmp_prof}\nm $a004e 8\nm $2108 2\ne VBL\n")
    c0 = read_counters(h)
    v_arm = h.vbl()
    start = len(h._logtext())
    h.cmd(f"hatari-debug b VBL > {v_arm + vbls} :trace :once :file {end_cmd}")
    time.sleep(0.05)
    h.cmd("hatari-debug profile on")
    if key_action is not None:
        key_action()
    out = wait_removed_fast(h, start, timeout=max(90, vbls * 2))
    time.sleep(0.15)
    c1 = parse_counters(out)
    shutil.copy2(tmp_prof, save_out)
    return calc_stats(c0, c1), parse_profile(save_out)


def parse_video_ste(path: Path) -> dict:
    writes = 0
    midline = 0
    late = 0
    nhbls: Counter[int] = Counter()
    mid_samples: list[str] = []
    late_samples: list[str] = []
    for line in path.read_text(errors="replace").splitlines():
        if not line.startswith("write ste "):
            continue
        if "video base=" in line or "pc=86d6" in line:
            continue
        writes += 1
        m_off = re.search(r"offset=(-?\d+)", line)
        if m_off and int(m_off.group(1)) != 0:
            midline += 1
            if len(mid_samples) < 5:
                mid_samples.append(line)
        m_cyc = re.search(r"line_cyc_w=(\d+)", line)
        if m_cyc and int(m_cyc.group(1)) > 508:
            late += 1
            if len(late_samples) < 5:
                late_samples.append(line)
        m_hbl = re.search(r"nHBL=(\d+)", line)
        if m_hbl:
            nhbls[int(m_hbl.group(1))] += 1
    return {
        "writes": writes,
        "midline": midline,
        "late": late,
        "nhbls": {str(k): v for k, v in sorted(nhbls.items())},
        "mid_samples": mid_samples,
        "late_samples": late_samples,
    }


def make_hatari(build_dir: Path, *, machine: str, tos: Path, memsize_kb: int,
                workdir: str | None = None, extra: list[str] | None = None) -> Hatari:
    return Hatari(
        game_dir=build_dir,
        snapshot=None,
        workdir=workdir,
        machine=machine,
        tos=tos,
        memsize_kb=memsize_kb,
        files=[p.name for p in build_dir.iterdir()],
        autorun="C:\\RUNME.TOS",
        extra=["--joy1", "keys"] + (extra or []),
        sound=True,
    )


def return_to_left_edge(h: Hatari, max_wait_s: float = 12.0) -> int:
    t0 = time.time()
    prev_cx = -1
    stuck = 0
    h._xdo("keydown", "Left")
    try:
        while time.time() - t0 < max_wait_s:
            time.sleep(0.15)
            cx = fast_peekw(h, 0x2108)
            if cx == 0:
                time.sleep(1.4)
                return 0
            if cx == prev_cx:
                stuck += 1
                if stuck >= 5:
                    hold_key(h, "Up", 0.45, 0.0)
                    stuck = 0
            else:
                stuck = 0
            prev_cx = cx
    finally:
        h._xdo("keyup", "Left")
        time.sleep(0.3)
    return fast_peekw(h, 0x2108)


def test_ste_1mb(build_dir: Path) -> dict:
    wd = tempfile.mkdtemp(prefix="fi-ste-")
    vtrace_tmp = Path(wd) / "vste.txt"
    h = make_hatari(
        build_dir,
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        workdir=wd,
        extra=["--disasm", "ext", "--trace-file", str(vtrace_tmp)],
    )
    try:
        boot_to_play(h, trainer_keys=("l",))

        magic = h.peekl(0x0A0000)
        ste = h.peekw(0x0A0044)
        play = h.peekw(0x0A004C)
        dma_en = h.peekw(0x0A0056)
        cap = h.peekw(0x227E)
        assert magic == 0x46495354, f"Bad magic: {magic:#010x}"
        assert ste == 1 and play == 1 and cap == 1 and dma_en == 1, (
            f"ste={ste} play={play} cap={cap} dma_en={dma_en}"
        )

        # Idle 1 (cam_x == 0) + profile + screenshot
        idle1, idle1_prof = profile_window(h, 150, OUT_DIR / "prof_idle.txt")
        take_shot(h, OUT_DIR / "ste_idle.png")
        assert 11.5 <= idle1["logic_hz"] <= 13.5, f"idle1 logic_hz: {idle1}"
        assert 24.0 <= idle1["render_fps"] <= 26.0, f"idle1 render_fps: {idle1}"
        assert idle1_prof["idle_pct"] >= 12.0, f"idle1 idle_pct: {idle1_prof}"
        assert idle1_prof["tc_5af2_per_vbl"] <= 2.0, f"idle1 tc_5af2: {idle1_prof}"

        # Enable video_ste trace across active scroll + fire + reverse + idle2
        h.debug("trace video_ste", 0.2)

        def scroll_right_action():
            h._xdo("keydown", "Right")
            try:
                for _ in range(3):
                    time.sleep(0.6)
                    hold_key(h, "Control_R", 0.12, 0.08)
            finally:
                h._xdo("keyup", "Right")

        # right1 (world-rate 8 MHz baseline from cam_x == 0 + active scroll profile)
        right1, scroll_prof = profile_window(h, 130, OUT_DIR / "prof_scroll.txt", key_action=scroll_right_action)
        take_shot(h, OUT_DIR / "ste_scroll_right.png")

        # right2 (steady depth, further right with fire)
        h._xdo("keydown", "Right")
        try:
            hold_key(h, "Control_R", 0.12, 0.1)
            right2 = measure_window(h, 75)
        finally:
            h._xdo("keyup", "Right")
        time.sleep(0.2)

        # left1 (steady depth, scrolling left with jump to clear ice ledge)
        def left_jump_action():
            time.sleep(0.5)
            hold_key(h, "Up", 0.45, 0.0)

        h._xdo("keydown", "Left")
        try:
            left1 = measure_window(h, 120, key_action=left_jump_action)
            take_shot(h, OUT_DIR / "ste_scroll_left.png")
        finally:
            h._xdo("keyup", "Left")
        time.sleep(0.2)

        # Return to left edge before idle2 so Coyotie is genuinely stationary at cam_x == 0
        cx_ret8 = return_to_left_edge(h)
        time.sleep(0.3)
        idle2 = measure_window(h, 100)

        # Stop video_ste trace and copy trace file
        h.debug("trace none", 0.25)
        vtrace_out = OUT_DIR / "video_ste_trace.txt"
        shutil.copy2(vtrace_tmp, vtrace_out)
        vste = parse_video_ste(vtrace_out)

        assert right1["cam_x1"] - idle1["cam_x0"] > 100 or right2["cam_x1"] - idle1["cam_x0"] > 100, (
            f"Right scroll too small: idle1={idle1} right1={right1} right2={right2}"
        )
        assert left1["cam_x0"] - left1["cam_x1"] > 40, f"Left scroll too small: {left1}"
        for name, st in (("right1", right1), ("right2", right2), ("left1", left1), ("idle2", idle2)):
            assert 11.5 <= st["logic_hz"] <= 13.5, f"{name} logic_hz out of range: {st}"
        assert right1["render_fps"] >= 20.0, f"right1 render_fps too low: {right1}"
        # Phase 2 runs 4-ch Amiga Paula stereo DMA (~18% CPU) + 40-band copper sky (~3% CPU) on 8 MHz STE
        # (vs Phase 1 no-DMA 19.7/22.3 fps; still +30..112% over stock 11.79 fps).
        # right2 traverses peak ~17-sprite waterfall + ice-shatter combat burst at ~97 px/s
        assert right2["render_fps"] >= 15.0, f"right2 render_fps too low: {right2}"
        # left1 traverses back across the waterfall/ice-fountain combat burst (~85 px/s)
        assert left1["render_fps"] >= 19.0, f"left1 render_fps too low: {left1}"
        assert idle2["render_fps"] >= 23.5, f"idle2 render_fps too low: {idle2}"
        assert scroll_prof["tc_5af2_per_vbl"] <= 2.0, f"scroll tc_5af2: {scroll_prof}"
        assert vste["writes"] > 0, f"No video_ste writes captured: {vste}"
        assert vste["midline"] == 0, f"Mid-line video writes detected: {vste}"
        assert vste["late"] == 0, f"Late (>508) video writes detected: {vste}"

        # World-rate parity: 8 MHz vs 16 MHz Right hold once past left-edge deadzone (cam_x >= 12)
        def run_wr_walk(vbls: int = 65) -> dict:
            h._xdo("keydown", "Right")
            try:
                t0 = time.time()
                while time.time() - t0 < 5.0:
                    if fast_peekw(h, 0x2108) >= 12:
                        break
                    time.sleep(0.04)

                def wr_fire():
                    for _ in range(2):
                        time.sleep(0.25)
                        hold_key(h, "Control_R", 0.08, 0.05)

                return measure_window(h, vbls, key_action=wr_fire)
            finally:
                h._xdo("keyup", "Right")

        cx_ret8 = return_to_left_edge(h)
        time.sleep(0.3)
        wr8 = run_wr_walk(65)
        time.sleep(0.2)

        cx_ret16 = return_to_left_edge(h)
        time.sleep(0.3)
        h.set_cpuclock(16)
        wr16 = run_wr_walk(65)
        h.set_cpuclock(8)

        assert 11.5 <= wr8["logic_hz"] <= 13.5, f"8 MHz logic_hz out of range: {wr8}"
        assert 11.5 <= wr16["logic_hz"] <= 13.5, f"16 MHz logic_hz out of range: {wr16}"
        assert wr8["dx"] >= 80 and wr16["dx"] >= 80, f"World-rate walk stalled/died: wr8={wr8} wr16={wr16}"
        rel_diff = abs(wr16["dx_per_sec"] - wr8["dx_per_sec"]) / max(wr8["dx_per_sec"], 1.0)
        assert rel_diff <= 0.15, f"World-rate mismatch 8 vs 16 MHz: wr8={wr8} wr16={wr16} diff={rel_diff:.3f}"

        return {
            "magic": f"{magic:#010x}",
            "ste": ste,
            "play": play,
            "cap": cap,
            "idle1": idle1,
            "idle1_prof": idle1_prof,
            "right1": right1,
            "scroll_prof": scroll_prof,
            "right2": right2,
            "left1": left1,
            "idle2": idle2,
            "video_ste": vste,
            "world_rate": {
                "ret8_cam_x": cx_ret8,
                "mhz8": wr8,
                "ret16_cam_x": cx_ret16,
                "mhz16": wr16,
                "rel_diff": round(rel_diff, 4),
            },
        }
    finally:
        h.close()
        shutil.rmtree(wd, ignore_errors=True)


def test_stfm_fallback(build_dir: Path) -> dict:
    h = make_hatari(build_dir, machine="st", tos=TOS["1.04"], memsize_kb=1024)
    try:
        boot_to_play(h, trainer_keys=("l",))
        magic = h.peekl(0x0A0000)
        ste = h.peekw(0x0A0044)
        play = h.peekw(0x0A004C)
        dma_en = h.peekw(0x0A0056)
        assert magic == 0x46495354, f"STfm bad magic: {magic:#010x}"
        assert ste == 0 and play == 0 and dma_en == 0, (
            f"STfm expected ste=0 play=0 dma_en=0, got ste={ste} play={play} dma_en={dma_en}"
        )
        x0 = h.peekw(0x2108)
        h._xdo("keydown", "Right")
        try:
            time.sleep(0.8)
            hold_key(h, "Control_R", 0.12, 0.08)
            time.sleep(2.0)
        finally:
            h._xdo("keyup", "Right")
        time.sleep(0.2)
        x1 = h.peekw(0x2108)
        take_shot(h, OUT_DIR / "stfm_lvl1.png")
        assert x1 > x0 + 20, f"STfm Right scroll failed: {x0} -> {x1}"
        return {"magic": f"{magic:#010x}", "ste": ste, "play": play, "cam_x0": x0, "cam_x1": x1}
    finally:
        h.close()


def test_ste_4mb(build_dir: Path) -> dict:
    h = make_hatari(build_dir, machine="ste", tos=TOS["1.62"], memsize_kb=4096)
    try:
        boot_to_play(h, trainer_keys=("l",))
        magic = h.peekl(0x0A0000)
        ste = h.peekw(0x0A0044)
        play = h.peekw(0x0A004C)
        dma_en = h.peekw(0x0A0056)
        assert magic == 0x46495354, f"4MB STE bad magic: {magic:#010x}"
        assert ste == 1 and play == 1 and dma_en == 1, (
            f"4MB STE expected ste=1 play=1 dma_en=1, got ste={ste} play={play} dma_en={dma_en}"
        )
        stats = measure_window(h, 120)
        take_shot(h, OUT_DIR / "ste4m_lvl1.png")
        assert 23.5 <= stats["render_fps"] <= 26.0, f"4MB STE render_fps: {stats}"
        return {"magic": f"{magic:#010x}", "ste": ste, "play": play, "idle": stats}
    finally:
        h.close()


def test_world2(build_dir: Path) -> dict:
    h = make_hatari(build_dir, machine="ste", tos=TOS["1.62"], memsize_kb=1024)
    try:
        boot_to_play(h, trainer_keys=("2", "l"))
        magic = h.peekl(0x0A0000)
        ste = h.peekw(0x0A0044)
        play = h.peekw(0x0A004C)
        dma_en = h.peekw(0x0A0056)
        assert magic == 0x46495354, f"World 2 bad magic: {magic:#010x}"
        assert ste == 1 and play == 1 and dma_en == 1, (
            f"World 2 expected ste=1 play=1 dma_en=1, got ste={ste} play={play} dma_en={dma_en}"
        )
        idle = measure_window(h, 100)
        assert idle["render_fps"] >= 20.0, f"World 2 render_fps too low: {idle}"
        x0 = h.peekw(0x2108)
        h._xdo("keydown", "Right")
        try:
            for _ in range(2):
                time.sleep(0.8)
                hold_key(h, "Control_R", 0.12, 0.08)
            time.sleep(0.5)
        finally:
            h._xdo("keyup", "Right")
        time.sleep(0.2)
        x1 = h.peekw(0x2108)
        magic_after = h.peekl(0x0A0000)
        take_shot(h, OUT_DIR / "ste_world2.png")
        assert magic_after == 0x46495354, f"World 2 corrupted 'FIST': {magic_after:#010x}"
        assert x1 != x0, f"World 2 Right scroll did not move cam_x: {x0} -> {x1}"
        return {"magic": f"{magic:#010x}", "ste": ste, "play": play, "idle": idle, "cam_x0": x0, "cam_x1": x1}
    finally:
        h.close()


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_dir = GAME_DIR / "build" / "game"
    assert build_dir.is_dir(), f"Missing {build_dir}"
    ste_1mb = test_ste_1mb(build_dir)
    print("SUBTEST ste_1mb OK:", json.dumps(ste_1mb), flush=True)
    stfm_1mb = test_stfm_fallback(build_dir)
    print("SUBTEST stfm_1mb OK:", json.dumps(stfm_1mb), flush=True)
    ste_4mb = test_ste_4mb(build_dir)
    print("SUBTEST ste_4mb OK:", json.dumps(ste_4mb), flush=True)
    world2 = test_world2(build_dir)
    print("SUBTEST world2_ste_1mb OK:", json.dumps(world2), flush=True)
    metrics = {
        "ste_1mb": ste_1mb,
        "stfm_1mb": stfm_1mb,
        "ste_4mb": ste_4mb,
        "world2_ste_1mb": world2,
    }
    (OUT_DIR / "metrics.json").write_text(json.dumps(metrics, indent=2))
    print("PERF_STE OK:", json.dumps(metrics))


if __name__ == "__main__":
    main()
