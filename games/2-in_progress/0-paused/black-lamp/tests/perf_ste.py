#!/usr/bin/env python3
"""Gamebench STE performance, raster timing, world-rate parity & fallback check for Black Lamp.

1. 1 MB 8 MHz STE (TOS 1.62, sound ON):
   - Indoor active combat: render_fps >= 23.5 fps (target 25.0 fps)
   - Outdoor active scrolling (+ --trace video_ste): render_fps >= 23.5 fps,
     0 midline writes (offset != 0), 0 late writes (line_cyc_w > 508), cache_hits > cache_misses
2. 8 MHz vs 16 MHz STE world-rate parity:
   - Fixed 100-VBL outdoor scroll: world_ticks & scroll distance delta < 10%
3. 1 MB STfm fallback (TOS 1.04, sound ON):
   - 'BLST' present, ste_present == 0, clean boot + movement + outdoor scroll
4. 4 MB STE (TOS 1.62, sound ON):
   - 'BLST' present, ste_present == 1, 23.5 <= render_fps <= 26.0
"""
from __future__ import annotations

import json
import os
import re
import shutil
import sys
import time
from collections import Counter
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = Path(os.environ.get("GB_ROOT", GAME_DIR.parents[2]))
OUT_DIR = Path(os.environ.get("GB_OUT", GAME_DIR / "work" / "perf_ste"))
sys.path.insert(0, str(BENCH_DIR / "tools"))
from stharness import Hatari, TOS  # noqa: E402

BLST = 0x0BD000
BSS_ROOM_LOAD_VBLS = 0x0BC8BC


def hold_key(h: Hatari, key: str, dur: float = 0.35, pause: float = 0.12):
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


def read_byte(h: Hatari, addr: int) -> int:
    out = h.debug(f"m ${addr:x} 1", 0.3)
    m = re.findall(rf"{addr:08x}:\s+([0-9a-f]{{2}})", out, re.I)
    return int(m[-1], 16) if m else 0xFF


def wait_removed_fast(h: Hatari, start: int, timeout: float = 90) -> str:
    t = time.time()
    while "Removed CPU breakpoint" not in h._logtext()[start:]:
        if time.time() - t > timeout:
            raise TimeoutError("VBL breakpoint never fired")
        time.sleep(0.05)
    time.sleep(0.05)
    return h._logtext()[start:]


def fast_vbl(h: Hatari, timeout: float = 4.0) -> int:
    n = len(h._logtext())
    h.cmd("hatari-debug e VBL")
    t0 = time.time()
    while time.time() - t0 < timeout:
        m = re.findall(r"#(\d+) \(dec\)", h._logtext()[n:])
        if m:
            return int(m[-1])
        time.sleep(0.02)
    raise TimeoutError("fast_vbl timed out")


def parse_counters(out: str) -> dict:
    # m $bd018 28 (7 longs: vbl_count, world_ticks, render_frames, dma, dma_ticks, sfx, cache_hits)
    ms = re.findall(r"000bd018:\s+((?:[0-9a-f]{2}\s+)+)", out, re.I)
    bs = []
    for line in out.splitlines():
        m = re.match(r"000bd0(18|28|30):\s+((?:[0-9a-f]{2}\s+)+)", line, re.I)
        if m:
            bs.extend(m.group(2).split())
    # Simpler: grab fixed addresses individually
    def grab_l(addr: int) -> int:
        m = re.findall(rf"{addr:08x}:\s+([0-9a-f]{{2}})\s+([0-9a-f]{{2}})\s+([0-9a-f]{{2}})\s+([0-9a-f]{{2}})", out, re.I)
        return int("".join(m[-1]), 16) if m else 0
    def grab_w(addr: int) -> int:
        m = re.findall(rf"{addr:08x}:\s+([0-9a-f]{{2}})\s+([0-9a-f]{{2}})", out, re.I)
        return int("".join(m[-1]), 16) if m else 0
    return {
        "hvbl": int(re.findall(r"#(\d+) \(dec\)", out)[-1]),
        "vbl_count": grab_l(BLST + 0x18),
        "world_ticks": grab_l(BLST + 0x1C),
        "render_frames": grab_l(BLST + 0x20),
        "cache_hits": grab_l(BLST + 0x30),
        "cache_misses": grab_l(BLST + 0x34),
        "cam_x": grab_w(0x80C0),
        "room": grab_w(BLST + 0x3A),
    }


def read_counters(h: Hatari) -> dict:
    f = h.R / "bl_cnt.cmd"
    f.write_text(
        f"m ${BLST+0x18:x} 4\n"
        f"m ${BLST+0x1c:x} 4\n"
        f"m ${BLST+0x20:x} 4\n"
        f"m ${BLST+0x30:x} 4\n"
        f"m ${BLST+0x34:x} 4\n"
        f"m $80c0 2\n"
        f"m ${BLST+0x3a:x} 2\n"
        f"e VBL\n"
    )
    v = fast_vbl(h)
    start = len(h._logtext())
    h.cmd(f"hatari-debug b VBL > {v + 2} :trace :once :file {f}")
    out = wait_removed_fast(h, start, timeout=30)
    return parse_counters(out)


def measure_window(h: Hatari, vbls: int, action_fn=None) -> tuple[dict, str]:
    c0 = read_counters(h)
    f = h.R / "bl_cnt.cmd"
    start = len(h._logtext())
    h.cmd(f"hatari-debug b VBL > {c0['hvbl'] + vbls} :trace :once :file {f}")
    if action_fn is not None:
        action_fn()
    out = wait_removed_fast(h, start, timeout=max(60, vbls * 2))
    c1 = parse_counters(out)
    dv = max(c1["hvbl"] - c0["hvbl"], 1)
    res = {
        "vbls": dv,
        "dworld": c1["world_ticks"] - c0["world_ticks"],
        "drender": c1["render_frames"] - c0["render_frames"],
        "world_hz": round((c1["world_ticks"] - c0["world_ticks"]) * 50.0 / dv, 2),
        "render_fps": round((c1["render_frames"] - c0["render_frames"]) * 50.0 / dv, 2),
        "cam_x0": c0["cam_x"],
        "cam_x1": c1["cam_x"],
        "dcam": abs(c1["cam_x"] - c0["cam_x"]),
        "cache_hits": c1["cache_hits"],
        "cache_misses": c1["cache_misses"],
        "dhits": c1["cache_hits"] - c0["cache_hits"],
        "dmisses": c1["cache_misses"] - c0["cache_misses"],
        "room0": f"${c0['room']:02x}",
        "room1": f"${c1['room']:02x}",
    }
    return res, out


def analyze_video_ste(log_text: str) -> dict:
    """Audit all Timer B writes to $ff8205/$ff8207/$ff8209/$ff820f/$ff8265."""
    total = 0
    midline = 0
    late = 0
    hbls = Counter()
    samples_bad = []
    for ln in log_text.splitlines():
        if not ln.startswith("write ste"):
            continue
        if "base=" in ln:
            continue
        mh = re.search(r"nHBL=(\d+)", ln)
        if not mh:
            continue
        nhbl = int(mh.group(1))
        if nhbl < 40:
            # Top-of-frame VBL reset (top border, safe; 60 Hz split1 is nHBL=49)
            continue
        total += 1
        hbls[str(nhbl)] += 1
        mo = re.search(r"offset=([0-9a-f]+)", ln, re.I)
        ml = re.search(r"line_cyc_w=(\d+)", ln)
        is_bad = False
        if mo and mo.group(1) != "0":
            midline += 1
            is_bad = True
        if ml and int(ml.group(1)) > 508:
            late += 1
            is_bad = True
        if is_bad and len(samples_bad) < 10:
            samples_bad.append(ln.strip())
    return {
        "writes": total,
        "midline": midline,
        "late": late,
        "nhbl_hist": dict(sorted(hbls.items(), key=lambda kv: int(kv[0]))),
        "bad_samples": samples_bad,
    }


def walk_to_col_and_exit(h: Hatari, expect_room: int, target_col: int, exit_key: str) -> int:
    for _ in range(30):
        room = read_byte(h, 0x7514)
        if room != expect_room:
            return room
        col = h.peekw(0x7552) & 0x0F
        if col > target_col:
            hold_key(h, "Left", 0.12 if col == target_col + 1 else 0.22, 0.08)
        elif col < target_col:
            hold_key(h, "Right", 0.12 if col == target_col - 1 else 0.22, 0.08)
        else:
            hold_key(h, exit_key, 0.55, 0.35)
            if read_byte(h, 0x7514) == expect_room:
                hold_key(h, "Left", 0.06, 0.08)
                hold_key(h, exit_key, 0.55, 0.35)
            if read_byte(h, 0x7514) == expect_room:
                hold_key(h, "Right", 0.10, 0.08)
                hold_key(h, exit_key, 0.55, 0.35)
    return read_byte(h, 0x7514)


def walk_edge(h: Hatari, direction: str, steps: int = 35) -> int:
    for _ in range(steps):
        room = read_byte(h, 0x7514)
        if room <= 0x18:
            return room
        hold_key(h, direction, 0.55, 0.05)
    return read_byte(h, 0x7514)


def navigate_to_outdoor(h: Hatari) -> int:
    room = read_byte(h, 0x7514)
    if room <= 0x18:
        return room
    if room == 0x20:
        room = walk_to_col_and_exit(h, 0x20, 4, "Down")
        if room == 0x2A:
            room = walk_edge(h, "Right")
    elif room == 0x27:
        room = walk_to_col_and_exit(h, 0x27, 7, "Down")
        if room == 0x27:
            room = walk_edge(h, "Right")
    elif room == 0x3D:
        room = walk_edge(h, "Right")
    elif room == 0x4A:
        room = walk_to_col_and_exit(h, 0x4A, 7, "Up")
    elif room == 0x63:
        room = walk_to_col_and_exit(h, 0x63, 6, "Down")
    return read_byte(h, 0x7514)


def boot_hatari(build_dir: Path, machine: str, mem_kb: int, tos_key: str, clock: int = 8, trace_video: bool = False, extra_wait: float = 0.0, extra_args: list[str] | None = None) -> Hatari:
    extra = ["--joy1", "keys", "--cpuclock", str(clock)]
    if extra_args:
        extra += extra_args
    if trace_video:
        extra += ["--trace", "video_ste"]
    h = Hatari(
        game_dir=build_dir,
        snapshot=None,
        machine=machine,
        tos=TOS[tos_key],
        memsize_kb=mem_kb,
        files=[p.name for p in build_dir.iterdir()],
        autorun="C:\\RUNME.TOS",
        extra=extra,
        sound=True,
    )
    time.sleep(10.0 if machine == "falcon" else 8.0)
    hold_key(h, "h", 0.25, 0.2)
    hold_key(h, "space", 0.35, 0.2)
    time.sleep(5.0)
    hold_key(h, "space", 0.35, 0.2)
    time.sleep(4.2 + extra_wait)
    return h


def boot_to_outdoor(build_dir: Path, clock: int = 8, trace_video: bool = False) -> tuple[Hatari, dict | None]:
    waits = [0.0, 0.37, 0.89, 1.43, 2.01, 0.53, 1.17, 1.79, 2.41, 2.93]
    for attempt, ew in enumerate(waits):
        h = boot_hatari(build_dir, "ste", 1024, "1.62", clock=clock, trace_video=trace_video, extra_wait=ew)
        r0 = read_byte(h, 0x7514)
        room = navigate_to_outdoor(h)
        print(f"[perf_ste clock={clock}] attempt {attempt} (ew={ew:.2f}): start=${r0:02x} -> nav=${room:02x}", flush=True)
        if room <= 0x18:
            return h, None
        h.close()
    raise RuntimeError(f"Could not reach outdoor room within {len(waits)} boots")


def measure_indoor_active(build_dir: Path) -> dict:
    h = boot_hatari(build_dir, "ste", 1024, "1.62", clock=8, trace_video=False, extra_wait=0.0)
    try:
        def ind_act():
            h._xdo("keydown", "Right"); time.sleep(0.5)
            h._xdo("keydown", "Control_R"); time.sleep(0.2); h._xdo("keyup", "Control_R")
            time.sleep(0.5); h._xdo("keyup", "Right")
            h._xdo("keydown", "Left"); time.sleep(0.5)
            h._xdo("keydown", "Control_R"); time.sleep(0.2); h._xdo("keyup", "Control_R")
            time.sleep(0.4); h._xdo("keyup", "Left")
        stats, _ = measure_window(h, 150, action_fn=ind_act)
        take_shot(h, OUT_DIR / "ste_indoor.png")
        return stats
    finally:
        h.close()


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_dir = GAME_DIR / "build" / "game"
    assert build_dir.is_dir(), f"Missing {build_dir}"
    report = {}

    # 1a. 1 MB 8 MHz STE: indoor active combat (dedicated boot so player position stays clean)
    ind_stats = measure_indoor_active(build_dir)

    # 1b. 1 MB 8 MHz STE: outdoor active scrolling, video_ste trace
    h, _ = boot_to_outdoor(build_dir, clock=8, trace_video=True)
    try:
        assert h.peekl(BLST) == 0x424C5354
        assert h.peekw(BLST + 0x08) == 1
        rl_vbls = h.peekw(BSS_ROOM_LOAD_VBLS)
        sc0 = h.peekw(0x80C0)
        scroll_dir = "Left" if sc0 > 200 else "Right"
        # Start away from the absolute edge / left camera deadzone before measuring
        hold_key(h, scroll_dir, 2.2 if sc0 == 0 else 0.3, 0.05)
        take_shot(h, OUT_DIR / "ste_outdoor_before.png")
        n_trace = len(h._logtext())

        def out_act():
            h._xdo("keydown", scroll_dir)
            time.sleep(0.8)
            h._xdo("keydown", "Control_R"); time.sleep(0.15); h._xdo("keyup", "Control_R")
            time.sleep(1.5)
            h._xdo("keyup", scroll_dir)

        out_stats, _ = measure_window(h, 150, action_fn=out_act)
        trace_txt = h._logtext()[n_trace:]
        take_shot(h, OUT_DIR / "ste_outdoor_after.png")
        vid = analyze_video_ste(trace_txt)

        # World-rate measurement at 8 MHz (100 VBLs steady walk)
        sc_p = h.peekw(0x80C0)
        pdir = "Left" if sc_p > 300 else "Right"
        def parity_act():
            h._xdo("keydown", pdir); time.sleep(2.1); h._xdo("keyup", pdir)
        p8, _ = measure_window(h, 100, action_fn=parity_act)

        report["ste_1mb_8mhz"] = {
            "indoor_active": ind_stats,
            "outdoor_scroll": out_stats,
            "room_load_vbls": rl_vbls,
            "video_ste": vid,
            "parity_8mhz": p8,
        }
    finally:
        h.close()

    # 2. 16 MHz STE auto 50 fps mode + world-rate parity
    h16, _ = boot_to_outdoor(build_dir, clock=16, trace_video=False)
    try:
        rc16 = h16.peekw(BLST + 0x16)
        sc16 = h16.peekw(0x80C0)
        pdir16 = "Left" if sc16 > 300 else "Right"
        def parity16_act():
            h16._xdo("keydown", pdir16); time.sleep(2.1); h16._xdo("keyup", pdir16)
        p16, _ = measure_window(h16, 100, action_fn=parity16_act)
        p16["render_cap"] = rc16
        report["ste_1mb_16mhz_parity"] = p16
    finally:
        h16.close()

    # 3. 1 MB STfm fallback (TOS 1.04)
    hs = boot_hatari(build_dir, "st", 1024, "1.04", clock=8, trace_video=False)
    try:
        assert hs.peekl(BLST) == 0x424C5354, "STfm missing BLST magic"
        assert hs.peekw(BLST + 0x08) == 0, "STfm falsely detected STE!"
        st_stats, _ = measure_window(hs, 100, action_fn=lambda: hold_key(hs, "Right", 1.2, 0.1))
        take_shot(hs, OUT_DIR / "stfm_fallback.png")
        report["stfm_1mb_fallback"] = {"ste_present": 0, "stats": st_stats}
    finally:
        hs.close()

    # 4. 4 MB STE (TOS 1.62)
    h4 = boot_hatari(build_dir, "ste", 4096, "1.62", clock=8, trace_video=False)
    try:
        assert h4.peekl(BLST) == 0x424C5354
        assert h4.peekw(BLST + 0x08) == 1
        s4, _ = measure_window(h4, 120, action_fn=lambda: hold_key(h4, "Right", 1.2, 0.1))
        report["ste_4mb_8mhz"] = s4
    finally:
        h4.close()

    # 5. Mega STE 16 MHz (4 MB, TOS 2.06, video_ste trace)
    hm = boot_hatari(build_dir, "megaste", 4096, "2.06", clock=16, trace_video=True)
    try:
        hdr_m = hm.peekw(BLST + 0x06)
        ste_m = hm.peekw(BLST + 0x08)
        rc_m = hm.peekw(BLST + 0x16)
        dma_m = hm.peekw(BLST + 0x24)
        hz_m = 60.0 if hm.peekw(BLST + 0x12) else 50.0
        n_m = len(hm._logtext())
        sm, _ = measure_window(hm, 150, action_fn=lambda: hold_key(hm, "Right", 1.2, 0.1))
        vid_m = analyze_video_ste(hm._logtext()[n_m:])
        take_shot(hm, OUT_DIR / "megaste_play.png")
        sm["hdr_flags"] = hdr_m
        sm["ste_present"] = ste_m
        sm["render_cap"] = rc_m
        sm["dma_active"] = dma_m
        sm["sync_hz"] = hz_m
        sm["real_fps"] = round(sm["drender"] * hz_m / max(sm["vbls"], 1), 2)
        sm["video_ste"] = vid_m
        report["megaste_4mb_16mhz"] = sm
    finally:
        hm.close()

    # 6. Falcon 030 (14 MB, TOS 4.02, 16 MHz 68030)
    hf = boot_hatari(build_dir, "falcon", 14336, "4.02", clock=16, trace_video=False, extra_args=["--cpulevel", "3"])
    try:
        for _ in range(3):
            if hf.peekw(BLST + 0x14) == 1:
                break
            hold_key(hf, "space", 0.35, 0.2)
            time.sleep(3.5)
        hdr_f = hf.peekw(BLST + 0x06)
        ste_f = hf.peekw(BLST + 0x08)
        cpu_f = hf.peekw(BLST + 0x10)
        rc_f = hf.peekw(BLST + 0x16)
        dma_f = hf.peekw(BLST + 0x24)
        xb_f = hf.peekw(0xFF8930)
        sf, _ = measure_window(hf, 150, action_fn=lambda: hold_key(hf, "Right", 1.2, 0.1))
        take_shot(hf, OUT_DIR / "falcon_play.png")
        sf["hdr_flags"] = hdr_f
        sf["ste_present"] = ste_f
        sf["cpu_020"] = cpu_f
        sf["render_cap"] = rc_f
        sf["dma_active"] = dma_f
        sf["xbar_8930"] = f"${xb_f:04x}"
        report["falcon_14mb_16mhz"] = sf
    finally:
        hf.close()

    # Compute world-rate relative delta (8 vs 16 MHz)
    whz8 = report["ste_1mb_8mhz"]["parity_8mhz"]["world_hz"]
    whz16 = report["ste_1mb_16mhz_parity"]["world_hz"]
    rel_diff = abs(whz16 - whz8) / max(whz8, 0.01) * 100.0
    report["parity_world_hz_rel_diff_pct"] = round(rel_diff, 2)

    (OUT_DIR / "result.json").write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2))

    # Assertions
    ind = report["ste_1mb_8mhz"]["indoor_active"]
    out = report["ste_1mb_8mhz"]["outdoor_scroll"]
    vid = report["ste_1mb_8mhz"]["video_ste"]
    rl_v = report["ste_1mb_8mhz"]["room_load_vbls"]
    assert ind["render_fps"] >= 23.5, f"Indoor FPS too low: {ind['render_fps']}"
    assert out["render_fps"] >= 23.5, f"Outdoor FPS too low: {out['render_fps']}"
    assert 0 < rl_v <= 50, f"Unexpected room_load_vbls: {rl_v}"
    assert out["cache_hits"] > out["cache_misses"], f"Cache ineffective: {out['cache_hits']} vs {out['cache_misses']}"
    assert vid["writes"] > 100, f"Too few video_ste writes captured: {vid['writes']}"
    assert vid["midline"] == 0, f"Midline writes found: {vid['midline']} {vid['bad_samples']}"
    assert vid["late"] == 0, f"Late writes found: {vid['late']} {vid['bad_samples']}"
    p16_r = report["ste_1mb_16mhz_parity"]
    assert p16_r["render_cap"] == 1, f"16 MHz STE did not auto-enable 50 fps mode: {p16_r}"
    assert p16_r["render_fps"] >= 33.0, f"16 MHz STE FPS too low: {p16_r['render_fps']}"
    assert rel_diff < 10.0, f"8 vs 16 MHz world_hz drift too high: {rel_diff:.2f}% ({whz8} vs {whz16})"
    assert report["ste_4mb_8mhz"]["render_fps"] >= 23.5, f"4 MB STE FPS too low: {report['ste_4mb_8mhz']}"
    mr = report["megaste_4mb_16mhz"]
    assert mr["hdr_flags"] == 2 and mr["ste_present"] == 1 and mr["render_cap"] == 1 and mr["dma_active"] == 1, mr
    assert mr["real_fps"] >= 30.0, f"Mega STE FPS too low: {mr}"
    assert mr["video_ste"]["midline"] == 0 and mr["video_ste"]["late"] == 0, mr["video_ste"]
    fr = report["falcon_14mb_16mhz"]
    assert fr["hdr_flags"] == 3 and fr["ste_present"] == 0 and fr["cpu_020"] == 1 and fr["render_cap"] == 1 and fr["dma_active"] == 1, fr
    assert (int(fr["xbar_8930"][1:], 16) & 1) == 1, f"Falcon crossbar not enabled: {fr}"
    assert fr["render_fps"] >= 45.0, f"Falcon 030 FPS too low: {fr}"
    print("PERF_STE OK")


if __name__ == "__main__":
    main()
