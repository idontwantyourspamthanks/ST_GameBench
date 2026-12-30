#!/usr/bin/env python3
"""Verification gates and Round 1 benchmarks for Castle Master (M3)."""
from __future__ import annotations

import argparse
import json
import re
import sys
import time
from collections import defaultdict
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = GAME_DIR.parent.parent.parent.parent
sys.path.insert(0, str(GAME_DIR / "tools"))
from cm_harness import CastleHatari, OFF_PITCH, OFF_YAW  # noqa: E402

WORK = GAME_DIR / "work"
UNPACKED_DIR = WORK / "unpacked"
BUILD_DIR = GAME_DIR / "build" / "game"
BASELINE_JSON = WORK / "baseline_profile.json"
ROUND1_JSON = WORK / "round1_profile.json"
PATCHED_SNAP = WORK / "snap_patched_wilderness_1m.sav"

# Hook for counting rendered 3D frames (called once per frame from TEXT+$29d04)
OFF_FRAME_HOOK = 0x034A8
OFF_CM_IS_STE = 0x64624  # updated dynamically from cmpatch if needed


def boot_to_wilderness(h: CastleHatari, verbose: bool = True) -> tuple[int, dict[str, int]]:
    """Deterministically boot through J.PRG + portcullis into WILDERNESS."""
    v70 = 0
    for _ in range(50):
        v70 = h.peekl(0x70)
        if v70 and v70 < 0xE00000:
            break
        time.sleep(0.4)
    if verbose:
        print(f"  J.PRG up at vbl={h.vbl()} $70=${v70:06x}", flush=True)
    time.sleep(0.8)
    h.key("e", 0.25)
    time.sleep(1.5)
    for _ in range(30):
        if h.peekb(0x201) != 0:
            break
        h.key("1", 0.25)
        time.sleep(0.7)
    if verbose:
        print(f"  Char set $201=${h.peekb(0x201):02x} at vbl={h.vbl()}", flush=True)
    for _ in range(90):
        v120 = h.peekl(0x120)
        if v120 != 0 and v120 < 0xE00000:
            break
        h.key("space", 0.2)
        time.sleep(0.5)
    base, info = h.detect_text_base()
    if verbose:
        print(f"  M.PRG portcullis up: base=${base:06x} $120=${info['v120']:06x} $134=${info['v134']:06x}", flush=True)
    target_v70 = base + 0x1022
    for _ in range(60):
        if h.peekl(0x70) == target_v70:
            break
        h.key("space", 0.25)
        time.sleep(0.6)
    time.sleep(1.2)
    base, info = h.detect_text_base()
    if h.peekl(0x70) != target_v70:
        raise RuntimeError(f"Failed to reach WILDERNESS: $70=${info['v70']:06x}, expected ${target_v70:06x}")
    return base, info


def decode_st_low_pixels(buf: bytes) -> list[int]:
    """Decode 32,000-byte ST Low planar screen buffer into 320x200 palette indices."""
    out = [0] * (320 * 200)
    idx = 0
    for y in range(200):
        row = y * 160
        for cx in range(20):
            o = row + cx * 8
            p0 = (buf[o] << 8) | buf[o + 1]
            p1 = (buf[o + 2] << 8) | buf[o + 3]
            p2 = (buf[o + 4] << 8) | buf[o + 5]
            p3 = (buf[o + 6] << 8) | buf[o + 7]
            for bit in range(15, -1, -1):
                out[idx] = (
                    ((p0 >> bit) & 1)
                    | (((p1 >> bit) & 1) << 1)
                    | (((p2 >> bit) & 1) << 2)
                    | (((p3 >> bit) & 1) << 3)
                )
                idx += 1
    return out


def dump_viewport(game_dir: Path, tag: str, rotate_right: bool = False) -> tuple[bytes, Path]:
    bin_path = WORK / f"ab_{tag}.bin"
    png_path = WORK / f"ab_{tag}.png"
    h = CastleHatari(game_dir=str(game_dir), memsize_kb=1024, machine="ste", sound=False)
    try:
        base, _ = boot_to_wilderness(h, verbose=True)
        # Wait 1 frame so offscreen + viewport are settled
        h.wait_vbls(45)
        if rotate_right:
            # Step yaw by exact deterministic write to $26bbc so both A and B match identically!
            # Wait: let's compare exact spawn first (rotate_right=False) AND rotated horizon!
            yaw_addr = base + OFF_YAW
            h.debug(f"w ${yaw_addr:x} 00 30", 0.3)
            h.wait_vbls(60)
        phys = h.read_physbase()
        st = h.read_state()
        print(f"  [{tag}] base=${base:06x} phys=${phys:06x} offscr=${st['offscr']:06x} "
              f"yaw={st['yaw']} pitch={st['pitch']}", flush=True)
        h.dump(str(bin_path), start=phys, length=32000)
        h.shot(str(png_path))
        if tag == "patched":
            h.savemem(str(PATCHED_SNAP))
            print(f"  Saved {PATCHED_SNAP}", flush=True)
        return bin_path.read_bytes(), png_path
    finally:
        h.close()


def compare_viewports(buf_a: bytes, buf_b: bytes, label: str) -> int:
    # Compare 3D viewport rows 32..151, x=32..287 (bytes +$10..+$8f per row = 128 B x 120 rows = 30,720 px)
    px_a = decode_st_low_pixels(buf_a)
    px_b = decode_st_low_pixels(buf_b)
    # Exclude crosshair cursor pixels? Wait: check exact diff first and report coords!
    diffs = []
    for y in range(32, 152):
        for x in range(32, 288):
            i = y * 320 + x
            if px_a[i] != px_b[i]:
                diffs.append((x, y, px_a[i], px_b[i]))
    hud_diffs = []
    for y in range(152, 196):
        for x in range(0, 320):
            i = y * 320 + x
            if px_a[i] != px_b[i]:
                hud_diffs.append((x, y, px_a[i], px_b[i]))
    print(f"  [{label}] viewport diff = {len(diffs)} / {120*256} px | HUD diff = {len(hud_diffs)} px", flush=True)
    if diffs:
        print(f"    first 10 viewport diffs: {diffs[:10]}", flush=True)
    if hud_diffs:
        print(f"    first 10 HUD diffs:      {hud_diffs[:10]}", flush=True)
    return len(diffs)


def gate_pixel() -> None:
    print("=== A/B Pixel-Identity Gate (WILDERNESS spawn) ===", flush=True)
    buf_orig, _ = dump_viewport(UNPACKED_DIR, "orig")
    buf_pat, _ = dump_viewport(BUILD_DIR, "patched")
    n = compare_viewports(buf_orig, buf_pat, "WILDERNESS spawn")
    if n != 0:
        print("  FAIL: viewport pixel mismatch at spawn!", flush=True)
    else:
        print("  PASS: WILDERNESS spawn viewport IDENTICAL (0 / 30,720 px)!", flush=True)

    print("=== A/B Pixel-Identity Gate (horizon view yaw=48) ===", flush=True)
    buf_orig_h, _ = dump_viewport(UNPACKED_DIR, "orig_hz", rotate_right=True)
    buf_pat_h, _ = dump_viewport(BUILD_DIR, "patched_hz", rotate_right=True)
    nh = compare_viewports(buf_orig_h, buf_pat_h, "Horizon yaw=48")
    if nh != 0:
        print("  FAIL: viewport pixel mismatch at yaw=48!", flush=True)
    else:
        print("  PASS: Horizon yaw=48 viewport IDENTICAL (0 / 30,720 px)!", flush=True)
    if n != 0 or nh != 0:
        sys.exit(1)


def measure_one(mhz: int, key: str | None, vbls: int = 250, do_profile: bool = False) -> dict:
    h = CastleHatari(snapshot=str(PATCHED_SNAP), memsize_kb=1024, machine="ste", sound=False)
    try:
        base, vecs = h.detect_text_base()
        if mhz != 8:
            h.set_cpuclock(mhz)
        if key:
            h._xdo("keydown", key)
            h.wait_vbls(10)
        try:
            v0 = h.vbl()
            p0 = h.read_bytes(base + 0x26B00, 0x120, wait=0.6)
            yaw0 = int.from_bytes(p0[OFF_YAW - 0x26B00 : OFF_YAW - 0x26B00 + 2], "big") if len(p0) >= 0xBE else 0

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
            p1 = h.read_bytes(base + 0x26B00, 0x120, wait=0.6)
            yaw1 = int.from_bytes(p1[OFF_YAW - 0x26B00 : OFF_YAW - 0x26B00 + 2], "big") if len(p1) >= 0xBE else 0
            dvbl = v1 - v0
            dyaw = (yaw1 - yaw0) % 72
            if dyaw > 36:
                dyaw -= 72

            diffs = {}
            for off in range(0, min(len(p0), len(p1)), 2):
                a = int.from_bytes(p0[off : off + 2], "big", signed=True)
                b = int.from_bytes(p1[off : off + 2], "big", signed=True)
                if a != b:
                    diffs[f"0x{0x26B00 + off:05x}"] = [a, b, b - a]

            prof_rows = []
            total_cyc = 0
            if do_profile:
                prof = h.profile(vbls=vbls, top=20000)
                total_cyc = sum(c for _, c in prof)
                prof_rows = [
                    [a, c, a - base if base <= a < base + 0x65000 else None]
                    for a, c in prof
                ]
        finally:
            if key:
                h._xdo("keyup", key)

        return {
            "mhz": mhz,
            "key": key or "none",
            "vbls_actual": dvbl,
            "frames": frames,
            "fps": round(frames * 50.0 / dvbl, 3) if dvbl else 0.0,
            "vbls_per_frame": round(dvbl / frames, 3) if frames else None,
            "yaw0": yaw0,
            "yaw1": yaw1,
            "dyaw": dyaw,
            "diffs_26b00": diffs,
            "total_cyc": total_cyc,
            "profile": prof_rows,
            "text_base": base,
            "vecs": vecs,
        }
    finally:
        h.close()


def run_bench() -> None:
    if not PATCHED_SNAP.exists():
        dump_viewport(BUILD_DIR, "patched")
    base_data = json.loads(BASELINE_JSON.read_text()) if BASELINE_JSON.exists() else {}
    res = {}
    print("=== Round 1 Benchmarks (1 MB STE TOS 1.62) ===", flush=True)
    for label, mhz, key, prof in [
        ("static_8", 8, None, True),
        ("right_8", 8, "Right", True),
        ("down_8", 8, "Down", True),
        ("right_16", 16, "Right", False),
        ("down_16", 16, "Down", False),
    ]:
        r = measure_one(mhz, key, vbls=250, do_profile=prof)
        orig = base_data.get(label, {})
        ofps = orig.get("fps")
        gain = f"({(r['fps']/ofps - 1)*100:+.1f}%)" if ofps else ""
        print(
            f"  {label:10s}: {r['frames']:3d} f / {r['vbls_actual']:3d} VBL = "
            f"{r['fps']:5.2f} fps ({r['vbls_per_frame']} VBL/f) {gain} "
            f"orig={ofps} yaw {r['yaw0']}->{r['yaw1']} (d={r['dyaw']})",
            flush=True,
        )
        res[label] = r
        if prof and r["profile"]:
            tot = r["total_cyc"]
            buckets: dict[int, int] = defaultdict(int)
            for a, c, off in r["profile"]:
                buckets[(off if off is not None else a) & ~0xFF] += c
            top = sorted(buckets.items(), key=lambda x: -x[1])[:10]
            print("    top buckets:", ", ".join(f"${b:05x}:{c*100/tot:.1f}%" for b, c in top), flush=True)
    ROUND1_JSON.write_text(json.dumps(res, indent=2))
    print(f"Saved {ROUND1_JSON}", flush=True)


def gate_psg() -> None:
    print("=== Strict PSG Gate (sound=True, trace_psg=True, strict=True) ===", flush=True)
    h = CastleHatari(
        game_dir=str(BUILD_DIR),
        memsize_kb=1024,
        machine="ste",
        sound=True,
        trace_psg=True,
        strict=True,
    )
    try:
        base, _ = boot_to_wilderness(h, verbose=True)
        h.key("Right", 0.8)
        h.wait_vbls(60)
        h.key("Down", 0.8)
        h.wait_vbls(60)
        print(f"  Reached WILDERNESS cleanly (base=${base:06x})", flush=True)
    finally:
        h.close()
    r = h.psg_check()
    print(f"  PSG check: ok={r.ok} violations={len(r.violations)} warnings={len(r.warnings)}", flush=True)
    print(f"  summary: {r.summary}", flush=True)
    if r.violations:
        for v in r.violations[:10]:
            print("   VIOLATION:", v, flush=True)
        sys.exit(1)


def gate_machines() -> None:
    print("=== 5-Machine Cold-Boot Smoke Test (sound=True) ===", flush=True)
    # Find cm_is_ste offset from patched M.PRG payload header (+0x28)
    import struct
    raw = (BUILD_DIR / "M.PRG").read_bytes()
    pay_off = 0x63B5C
    cm_is_ste_off = struct.unpack_from(">I", raw, 28 + pay_off + 0x28)[0]
    specs = [
        ("ST 1MB 8MHz",      "st",      1024,  8, "TOS_1_04.img",    []),
        ("STE 1MB 8MHz",     "ste",     1024,  8, "TOS_1_62.img",    []),
        ("MegaSTE 4MB 16MHz","megaste", 4096, 16, "TOS_2_06.img",    []),
        ("TT 4MB 32MHz",     "tt",      4096, 32, "TOS_3_06_uk.img", ["--mmu", "true"]),
        ("Falcon 14MB 16MHz","falcon", 14336, 16, "TOS_4_02.img",    []),
    ]
    failed = False
    for name, mach, mem, mhz, tos, extra in specs:
        h = CastleHatari(
            game_dir=str(BUILD_DIR),
            memsize_kb=mem,
            machine=mach,
            tos=BENCH_DIR / "tos" / tos,
            sound=True,
            extra=["--cpuclock", str(mhz), *extra],
        )
        try:
            base, info = boot_to_wilderness(h, verbose=False)
            is_ste = h.peekb(base + cm_is_ste_off)
            phys = h.read_physbase()
            shot = WORK / f"boot_5m_{mach}.png"
            h.shot(str(shot))
            exp_ste = 1 if mach in ("ste", "megaste") else 0
            ok = is_ste == exp_ste
            status = "PASS" if ok else "FAIL"
            if not ok:
                failed = True
            print(
                f"  [{status}] {name:20s} base=${base:06x} phys=${phys:06x} "
                f"cm_is_ste={is_ste} (expected {exp_ste})",
                flush=True,
            )
        except Exception as e:
            failed = True
            print(f"  [FAIL] {name:20s} error: {e}", flush=True)
        finally:
            h.close()
    if failed:
        sys.exit(1)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=["pixel", "bench", "psg", "machines", "all"])
    args = ap.parse_args()
    if args.mode in ("pixel", "all"):
        gate_pixel()
    if args.mode in ("bench", "all"):
        run_bench()
    if args.mode in ("psg", "all"):
        gate_psg()
    if args.mode in ("machines", "all"):
        gate_machines()


if __name__ == "__main__":
    main()
