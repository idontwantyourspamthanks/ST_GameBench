#!/usr/bin/env python3
"""Baseline FPS, 8 vs 16 MHz coupling check, and CPU cycle profile for Castle Master (M3)."""
from __future__ import annotations

import json
import re
import sys
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(GAME_DIR / "tools"))
from cm_harness import CastleHatari, OFF_PITCH, OFF_YAW, OFF_VBL_LONG  # noqa: E402

SNAP = str(GAME_DIR / "work" / "snap_wilderness_1m.sav")
OUT_JSON = GAME_DIR / "work" / "baseline_profile.json"
OFF_FRAME_HOOK = 0x034A8  # sky/ground background fill, called once per 3D frame


def probe_pos_offsets(base: int) -> list[tuple[int, int, int]]:
    """Find words in TEXT+$26b00..$26c80 that change when walking forward."""
    h = CastleHatari(snapshot=SNAP, memsize_kb=1024, machine="ste", sound=False)
    try:
        b0 = h.read_bytes(base + 0x26B00, 0x180, wait=0.5)
        h._xdo("keydown", "Up")
        try:
            h.wait_vbls(120)
        finally:
            h._xdo("keyup", "Up")
        h.wait_vbls(15)
        b1 = h.read_bytes(base + 0x26B00, 0x180, wait=0.5)
        changes = []
        for off in range(0, len(b0), 2):
            v0 = int.from_bytes(b0[off : off + 2], "big", signed=True)
            v1 = int.from_bytes(b1[off : off + 2], "big", signed=True)
            if v0 != v1:
                changes.append((0x26B00 + off, v0, v1))
        return changes
    finally:
        h.close()


def measure_fps_and_deltas(
    mhz: int,
    key: str | None,
    vbls: int = 250,
    do_profile: bool = False,
) -> dict:
    h = CastleHatari(snapshot=SNAP, memsize_kb=1024, machine="ste", sound=False)
    try:
        base, vecs = h.detect_text_base()
        if mhz != 8:
            h.set_cpuclock(mhz)

        # Wait a few VBLs for clean settling
        if key:
            h._xdo("keydown", key)
            h.wait_vbls(10)

        try:
            v0 = h.vbl()
            p0 = h.read_bytes(base + 0x26B00, 0x120, wait=0.5)
            yaw0 = int.from_bytes(p0[OFF_YAW - 0x26B00 : OFF_YAW - 0x26B00 + 2], "big")
            pitch0 = int.from_bytes(p0[OFF_PITCH - 0x26B00 : OFF_PITCH - 0x26B00 + 2], "big")

            # Count frame hits at OFF_FRAME_HOOK
            frame_pc = base + OFF_FRAME_HOOK
            h.debug("b all", 0.25)
            h.cmd(f"hatari-debug b pc = ${frame_pc:x} :trace")
            time.sleep(0.25)
            start = h._arm_vbl(vbls)
            out = h._wait_removed(start, timeout=180)
            h.debug("b all", 0.25)
            frames = len(re.findall(rf"pc = \${frame_pc:x}", out, re.I))
            if frames == 0:
                frames = len(re.findall(r"CPU breakpoint condition\(s\) matched", out))

            v1 = h.vbl()
            p1 = h.read_bytes(base + 0x26B00, 0x120, wait=0.5)
            yaw1 = int.from_bytes(p1[OFF_YAW - 0x26B00 : OFF_YAW - 0x26B00 + 2], "big")
            pitch1 = int.from_bytes(p1[OFF_PITCH - 0x26B00 : OFF_PITCH - 0x26B00 + 2], "big")
            dvbl = v1 - v0

            # Compute yaw delta modulo 72
            dyaw = (yaw1 - yaw0) % 72
            if dyaw > 36:
                dyaw -= 72

            diffs = {}
            for off in range(0, len(p0), 2):
                a = int.from_bytes(p0[off : off + 2], "big", signed=True)
                b = int.from_bytes(p1[off : off + 2], "big", signed=True)
                if a != b:
                    diffs[f"0x{0x26B00 + off:05x}"] = [a, b, b - a]

            prof_rows = []
            if do_profile:
                # Fresh profile run over `vbls` VBLs
                prof = h.profile(vbls=vbls, top=20000)
                total_cyc = sum(c for _, c in prof)
                prof_rows = [
                    [a, c, a - base if base <= a < base + 0x63B5C else None]
                    for a, c in prof
                ]
            else:
                total_cyc = 0
        finally:
            if key:
                h._xdo("keyup", key)

        return {
            "mhz": mhz,
            "key": key or "none",
            "vbls_target": vbls,
            "vbls_actual": dvbl,
            "frames": frames,
            "fps": round(frames * 50.0 / dvbl, 3) if dvbl else 0.0,
            "vbls_per_frame": round(dvbl / frames, 3) if frames else None,
            "yaw0": yaw0,
            "yaw1": yaw1,
            "dyaw": dyaw,
            "pitch0": pitch0,
            "pitch1": pitch1,
            "diffs_26b00": diffs,
            "total_cyc": total_cyc,
            "profile": prof_rows,
            "text_base": base,
            "vecs": vecs,
        }
    finally:
        h.close()


def main() -> None:
    results = {}
    print("=== 1. Measure 8 MHz baseline (with profile) ===", flush=True)
    for label, key, vbls in [
        ("static_8", None, 250),
        ("right_8", "Right", 250),
        ("down_8", "Down", 250),
    ]:
        r = measure_fps_and_deltas(8, key, vbls=vbls, do_profile=True)
        print(
            f"  {label:10s}: {r['frames']:3d} frames / {r['vbls_actual']:3d} VBL = "
            f"{r['fps']:5.2f} fps ({r['vbls_per_frame']} VBL/f), "
            f"yaw {r['yaw0']}->{r['yaw1']} (d={r['dyaw']}), cyc={r['total_cyc']}",
            flush=True,
        )
        print(f"    changed words in $26b00..$26c20: {r['diffs_26b00']}", flush=True)
        results[label] = r

    print("\n=== 2. 16 MHz scaling & coupling check ===", flush=True)
    for label, key, vbls in [("right_16", "Right", 250), ("down_16", "Down", 250)]:
        r = measure_fps_and_deltas(16, key, vbls=vbls, do_profile=False)
        print(
            f"  {label:10s}: {r['frames']:3d} frames / {r['vbls_actual']:3d} VBL = "
            f"{r['fps']:5.2f} fps ({r['vbls_per_frame']} VBL/f), "
            f"yaw {r['yaw0']}->{r['yaw1']} (d={r['dyaw']})",
            flush=True,
        )
        print(f"    changed words in $26b00..$26c20: {r['diffs_26b00']}", flush=True)
        results[label] = r

    OUT_JSON.write_text(json.dumps(results, indent=2))
    print(f"\nSaved {OUT_JSON}", flush=True)


if __name__ == "__main__":
    main()
