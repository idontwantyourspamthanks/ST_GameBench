#!/usr/bin/env python3
"""F-19 Stealth Fighter Round 1 Verification Gates & 1 MB STE Benchmarks.

Subcommands:
    ab       Deterministic A/B pixel-identity gate (negative control + exact + lut + blt)
    bench    300-VBL triple-buffer FPS + 245-VBL cycle profiles (exact, lut, blt)
    hwscan   Dump live patched 1 MB RAM and run seeded tools/hwscan.py
    boot     Cold-boot matrix (1MB STE strict PSG, 4MB STE, 1MB ST, Mega STE, Falcon, TT)
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import struct
import subprocess
import sys
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH = GAME_DIR.parents[2]
sys.path.insert(0, str(BENCH / "tools"))
sys.path.insert(0, str(GAME_DIR / "tools"))
from stharness import Hatari, TOS  # noqa: E402
import probe_vbl as pv  # noqa: E402

ORIG_DIR = GAME_DIR / "originals" / "F19SF"
BUILD_DIR = GAME_DIR / "build" / "game"
DUMPS = GAME_DIR / "work" / "dumps"
SNAPS = GAME_DIR / "work" / "snapshots"
LIVE = GAME_DIR / "work" / "live"

BUFS = {
    "buf68000": (0x68000, 0x8000),
    "buf70000": (0x70000, 0x8000),
    "buf78000": (0x78000, 0x8000),
}
FLIP_ADDR = 0x00C6B4


def stlow_to_png(buf: bytes, pal_words: list[int], out_png: Path):
    """Render a 32,000-byte ST-Low 4-plane buffer to a 320x200 RGB PNG."""
    from PIL import Image
    rgb_pal = [(((w >> 8) & 7) * 36, ((w >> 4) & 7) * 36, (w & 7) * 36) for w in pal_words]
    img = Image.new("RGB", (320, 200))
    px = img.load()
    for y in range(200):
        row = y * 160
        for g in range(20):
            p0, p1, p2, p3 = struct.unpack_from(">4H", buf, row + g * 8)
            x0 = g * 16
            for b in range(16):
                m = 15 - b
                ci = (((p0 >> m) & 1) | (((p1 >> m) & 1) << 1) | (((p2 >> m) & 1) << 2) | (((p3 >> m) & 1) << 3))
                px[x0 + b, y] = rgb_pal[ci]
    out_png.parent.mkdir(parents=True, exist_ok=True)
    img.save(out_png)


def diff_buffers(dir_a: Path, dir_b: Path) -> tuple[int, dict[str, int]]:
    total = 0
    per = {}
    for name in BUFS:
        a = (dir_a / f"{name}.bin").read_bytes()[:32000]
        b = (dir_b / f"{name}.bin").read_bytes()[:32000]
        d = sum(1 for x, y in zip(a, b) if x != y)
        per[name] = d
        total += d
    return total, per


def make_neg_control_live(src_prefix: Path, dst_prefix: Path):
    """Deliberately force plane 0/1 fill pattern d6 = #$ffffffff in fn_span_fill."""
    img = bytearray(Path(str(src_prefix) + ".img").read_bytes())
    spec = json.loads(Path(str(src_prefix) + ".json").read_text())
    # Locate fn_span_fill via jt_span_fill bra.w at offset +$44
    disp = struct.unpack_from(">h", img, 0x46)[0]
    fn_off = 0x46 + disp
    pat = bytes.fromhex("2c3900024f38")  # move.l F23_SPAN_C6.l,d6
    hit = img.find(pat, fn_off, fn_off + 0x40)
    assert hit >= 0, f"move.l F23_SPAN_C6.l,d6 not found in fn_span_fill at +0x{fn_off:x}"
    img[hit:hit + 6] = bytes.fromhex("2c3cffffffff")  # move.l #$ffffffff,d6
    Path(str(dst_prefix) + ".img").write_bytes(img)
    Path(str(dst_prefix) + ".json").write_text(json.dumps(spec, indent=2))


def apply_live_now(h: Hatari, live_prefix: Path, timeout: float = 20.0):
    """Atomically apply a live patch bundle at the frame flip PC ($00c6b4)."""
    spec = json.loads(Path(str(live_prefix) + ".json").read_text())
    img_path = Path(str(live_prefix) + ".img").resolve()
    cmds = [f"loadbin {img_path} ${spec['img_base']:x}"]
    for s in spec["sites"]:
        bs = bytes.fromhex(s["new"])
        cmds.append(f"w ${s['addr']:x} " + " ".join(f"${b:02x}" for b in bs))
    for c in cmds:
        assert len(c) < 240, f"cmd too long: {c}"
    app = h.R / "apply.txt"
    app.write_text("\n".join(cmds) + "\n")
    h.debug("b all", 0.3)
    start = len(h._logtext())
    h.cmd(f"hatari-debug b pc = ${FLIP_ADDR:x} :trace :once :file {app}")
    t = time.time()
    while "Removed CPU breakpoint" not in h._logtext()[start:]:
        if time.time() - t > timeout:
            raise TimeoutError(f"atomic live apply timed out; log tail:\n{h._logtext()[-1000:]}")
        time.sleep(0.2)
    h.debug("b all", 0.3)
    time.sleep(0.3)


def cmd_ab(args):
    DUMPS.mkdir(parents=True, exist_ok=True)
    ab_root = GAME_DIR / "work" / "ab"
    if ab_root.exists():
        shutil.rmtree(ab_root)
    ab_root.mkdir(parents=True)

    # Create negative control live bundle
    neg_prefix = LIVE / "neg_ctrl"
    make_neg_control_live(LIVE / "exact", neg_prefix)

    report = {}
    scenarios = [
        ("cockpit_deck", SNAPS / "cockpit_deck.sav", 5),
        ("airborne_sea", SNAPS / "airborne_sea.sav", 5),
        ("airborne_terrain", SNAPS / "airborne_terrain.sav", 5),
    ]

    for sname, snap, nth in scenarios:
        # Read starting VBL quickly
        h0 = pv.make_hatari(snapshot=snap, memsize_kb=1024)
        try:
            v0 = h0.vbl()
            pal_hex = pv.read_palette(h0)
            pal = [int(x[1:], 16) for x in pal_hex]
        finally:
            h0.close()
        at_vbl = v0 + 10

        # Capture unpatched baseline
        base_dir = ab_root / f"{sname}_orig"
        h = pv.make_hatari(snapshot=snap, memsize_kb=1024)
        try:
            h.capture_frames(str(base_dir), FLIP_ADDR, at_vbl, nth_flip=nth, live=None, buffers=BUFS)
        finally:
            h.close()

        variants = ["exact"]
        if sname == "airborne_terrain":
            variants += ["neg_ctrl", "lut", "blt"]
        elif sname == "airborne_sea":
            variants += ["blt"]

        report[sname] = {"at_vbl": at_vbl, "nth_flip": nth, "variants": {}}
        for v in variants:
            vdir = ab_root / f"{sname}_{v}"
            h = pv.make_hatari(snapshot=snap, memsize_kb=1024)
            try:
                h.capture_frames(str(vdir), FLIP_ADDR, at_vbl, nth_flip=nth, live=str(LIVE / v), buffers=BUFS)
            finally:
                h.close()
            tot_d, per = diff_buffers(base_dir, vdir)
            report[sname]["variants"][v] = {"total_diff_bytes": tot_d, "per_buffer": per}
            print(f"AB {sname:17s} {v:8s}: diff={tot_d:6d} B  {per}")

            if v == "neg_ctrl":
                assert tot_d > 0, "NEGATIVE CONTROL FAILED: expected >0 differing bytes!"
            elif v in ("exact", "blt"):
                if tot_d != 0:
                    print(f"  WARNING: {sname} {v} differed! Saving PNGs for inspection.")
                    for bn in BUFS:
                        if per[bn] > 0:
                            stlow_to_png((base_dir / f"{bn}.bin").read_bytes(), pal, DUMPS / f"ab_diff_{sname}_{v}_orig_{bn}.png")
                            stlow_to_png((vdir / f"{bn}.bin").read_bytes(), pal, DUMPS / f"ab_diff_{sname}_{v}_new_{bn}.png")
                            break
            elif v == "lut":
                # Save side-by-side PNGs of active buffer buf70000 for visual review
                stlow_to_png((base_dir / "buf70000.bin").read_bytes(), pal, DUMPS / "ab_exact_vs_lut_orig.png")
                stlow_to_png((vdir / "buf70000.bin").read_bytes(), pal, DUMPS / "ab_exact_vs_lut_lut.png")

    (DUMPS / "ab_report.json").write_text(json.dumps(report, indent=2))
    print(f"Saved {DUMPS / 'ab_report.json'}")


def run_bench_one(variant: str, sname: str, snap: Path, action: str | None, setup: str | None, vbls: int) -> dict:
    h = pv.make_hatari(snapshot=snap, memsize_kb=1024)
    try:
        time.sleep(0.8)
        apply_live_now(h, LIVE / variant)
        pv.apply_setup(h, setup)
        flips = pv.measure_flips(h, vbls, action_fn=pv.make_action(action))
        prof_path = h.R / f"prof_{variant}_{sname}.txt"
        pv.capture_profile(h, vbls, prof_path, action_fn=pv.make_action(action))
        dst = DUMPS / f"prof_{variant}_{sname}.txt"
        shutil.copy2(prof_path, dst)
        summary = pv.parse_summary(dst)
        # Extract exact $cd52 VBL ISR count and $c6be swap count
        rx = re.compile(r"^\$([0-9a-f]+)\s+\S+.*?\s+[\d.]+%\s+\((\d+),\s*(\d+),")
        vbl_isr = swap_cnt = sky_cyc = proj_cyc = span_cyc = edge_cyc = mat_cyc = 0
        for ln in dst.read_text(errors="replace").splitlines():
            m = rx.match(ln)
            if not m:
                continue
            pc, cnt, cyc = int(m.group(1), 16), int(m.group(2)), int(m.group(3))
            if pc == 0x00CD52:
                vbl_isr = cnt
            elif pc == 0x00C6BE:
                swap_cnt = cnt
            if 0x02051A <= pc <= 0x0211DA:
                sky_cyc += cyc
        res = {
            "variant": variant,
            "scenario": sname,
            "flips": flips,
            "vbl_isr": vbl_isr,
            "swap_cnt": swap_cnt,
            "prof_fps": round(swap_cnt * 50.0 / vbl_isr, 2) if vbl_isr else 0,
            "prof_vbl_per_frame": round(vbl_isr / swap_cnt, 2) if swap_cnt else 0,
            "total_cycles": summary["total_cycles"],
            "distinct_pcs": summary["distinct_pcs"],
            "sky_orig_cyc": sky_cyc,
        }
        (DUMPS / f"meta_{variant}_{sname}.json").write_text(json.dumps(res, indent=2))
        print(
            f"BENCH {variant:5s} {sname:22s}: 300V-flip={flips['fps']:5.2f} fps ({flips['vbls_per_frame']} V/f) | "
            f"prof={res['prof_fps']:5.2f} fps ({res['prof_vbl_per_frame']} V/f, swaps={swap_cnt}/{vbl_isr}V) "
            f"deltas={flips['delta_hist']}"
        )
        return res
    finally:
        h.close()


def cmd_bench(args):
    DUMPS.mkdir(parents=True, exist_ok=True)
    variants = [x.strip() for x in args.variants.split(",") if x.strip()]
    cases = [
        ("deck_idle", SNAPS / "cockpit_deck.sav", "idle", None),
        ("airborne_cruise", SNAPS / "airborne_sea.sav", "idle", None),
        ("airborne_bank_terrain", SNAPS / "airborne_terrain.sav", "bank_left", None),
        ("airborne_chase", SNAPS / "airborne_terrain.sav", "idle", "chase"),
    ]
    if args.only_case:
        cases = [c for c in cases if c[0] in args.only_case.split(",")]
    results = []
    for v in variants:
        for sname, snap, act, setup in cases:
            results.append(run_bench_one(v, sname, snap, act, setup, args.vbls))
    out = DUMPS / "bench_round1.json"
    prev = json.loads(out.read_text()) if out.exists() else []
    merged = {(r["variant"], r["scenario"]): r for r in prev}
    for r in results:
        merged[(r["variant"], r["scenario"])] = r
    out.write_text(json.dumps(list(merged.values()), indent=2))


def cmd_hwscan(args):
    DUMPS.mkdir(parents=True, exist_ok=True)
    h = pv.make_hatari(snapshot=SNAPS / "airborne_terrain.sav", memsize_kb=1024)
    try:
        time.sleep(0.8)
        apply_live_now(h, LIVE / "exact")
        time.sleep(0.5)
        ram_tmp = h.R / "ram_patched.bin"
        h.dump(str(ram_tmp), 0, 1024 * 1024)
        ram_dst = DUMPS / "ram_patched.bin"
        shutil.copy2(ram_tmp, ram_dst)
    finally:
        h.close()

    # Scan game range $1000-$80000 and payload $a4000-$a5000
    cmd1 = [
        sys.executable, str(BENCH / "tools" / "hwscan.py"), str(ram_dst),
        "--range", "1000-80000", "--min", "crit", "--no-ptr",
    ]
    r1 = subprocess.run(cmd1, capture_output=True, text=True, timeout=60)
    cmd2 = [
        sys.executable, str(BENCH / "tools" / "hwscan.py"), str(ram_dst),
        "--range", "a4000-a7000", "--seed", "a4004", "--seed", "a4028", "--seed", "a402c",
        "--seed", "a4030", "--seed", "a4034", "--seed", "a403c", "--seed", "a4040",
        "--seed", "a4068", "--seed", "a4078", "--seed", "a407c", "--seed", "a4080",
        "--seed", "a4084", "--seed", "a40d0", "--seed", "a40d4", "--seed", "a40d8",
        "--seed", "a40dc", "--seed", "a40e0", "--seed", "a40e4", "--min", "warn", "--no-ptr",
    ]
    r2 = subprocess.run(cmd2, capture_output=True, text=True, timeout=60)
    cmd3 = [
        sys.executable, str(BENCH / "tools" / "hwscan.py"), str(ram_dst),
        "--range", "c0500-c1400", "--seed", "c0500", "--seed", "c0504", "--seed", "c0508",
        "--seed", "c050c", "--seed", "c0510", "--seed", "c0514", "--seed", "c0518",
        "--min", "warn", "--no-ptr",
    ]
    r3 = subprocess.run(cmd3, capture_output=True, text=True, timeout=60)
    out = DUMPS / "hwscan_patched.txt"
    out.write_text(
        "=== PATCHED GAME $1000-$80000 (crit incl. low-conf) ===\n" + r1.stdout +
        "\n=== PATCHED PAYLOAD $a4000-$a7000 (warn+, seeded) ===\n" + r2.stdout +
        "\n=== PATCHED UI $c0500-$c1400 (warn+, seeded) ===\n" + r3.stdout
    )
    print(out.read_text())


def _delta_fps(flips: dict) -> float:
    dh = flips.get("delta_hist", {})
    tot = sum(int(k) * v for k, v in dh.items())
    cnt = sum(dh.values())
    return round(50.0 * cnt / tot, 2) if tot else 0.0


def cmd_pause_test(args):
    """Interactive Milestone 3 Pause Config Menu test + live toggle FPS measurements."""
    DUMPS.mkdir(parents=True, exist_ok=True)
    report: dict = {"toggles": {}, "bench": {}}

    pause_bundle = LIVE / args.bundle
    # 1. Night cockpit_deck.sav: open pause menu, test all 8 rows, capture stock palette, resume
    h = pv.make_hatari(snapshot=SNAPS / "cockpit_deck.sav", memsize_kb=1024)
    try:
        time.sleep(0.8)
        apply_live_now(h, pause_bundle)
        time.sleep(0.8)
        dma_before = h.peekw(0x0A4024)

        h.key("p", 0.25)
        time.sleep(0.6)
        assert h.peekw(0x00CEA0) == 1, f"F1A_PAUSED expected 1, got {h.peekw(0x00CEA0)}"
        assert h.peekw(0x0A40CA) == 1, f"ui_menu_active expected 1, got {h.peekw(0x0A40CA)}"
        assert h.peekw(0x0A40CC) == 0, f"ui_cursor expected 0, got {h.peekw(0x0A40CC)}"
        h.shot(str(DUMPS / "m3_pause_night.png"))
        report["paused_night_ok"] = True

        # Row 0: AUDIO LEVEL
        a0 = h.peekw(0x00CD22)
        h.key("Right", 0.2); time.sleep(0.35)
        a1 = h.peekw(0x00CD22)
        h.key("Left", 0.2); time.sleep(0.35)
        a2 = h.peekw(0x00CD22)
        assert a1 != a0 and a2 == a0, f"AUDIO toggle failed: {a0}->{a1}->{a2}"
        report["toggles"]["audio"] = [a0, a1, a2]

        # Row 1: JET ENGINE
        h.key("Down", 0.2); time.sleep(0.3)
        j0 = h.peekw(0x0A40C4)
        h.key("Right", 0.2); time.sleep(0.35)
        j1 = h.peekw(0x0A40C4)
        h.key("Left", 0.2); time.sleep(0.35)
        j2 = h.peekw(0x0A40C4)
        assert (j0, j1, j2) == (1, 0, 1), f"JET ENGINE failed: {(j0, j1, j2)}"
        report["toggles"]["jet_engine"] = [j0, j1, j2]

        # Row 2: MFD UPDATE (0 -> 1 -> 2 -> 0)
        h.key("Down", 0.2); time.sleep(0.3)
        m_seq = [h.peekw(0x0A40C6)]
        for _ in range(3):
            h.key("Right", 0.2); time.sleep(0.35)
            m_seq.append(h.peekw(0x0A40C6))
        assert m_seq == [0, 1, 2, 0], f"MFD UPDATE failed: {m_seq}"
        report["toggles"]["mfd_update"] = m_seq

        # Row 3: 3D PROJECTION (EXACT -> LUT -> EXACT)
        h.key("Down", 0.2); time.sleep(0.3)
        p0 = (h.peekw(0x024284), h.peekl(0x024286), h.peekw(0x0A40C8), h.peekw(0x0A4020) & 4)
        h.key("Right", 0.2); time.sleep(0.45)
        p1 = (h.peekw(0x024284), h.peekl(0x024286), h.peekw(0x0A40C8), h.peekw(0x0A4020) & 4)
        h.key("Left", 0.2); time.sleep(0.35)
        p2 = (h.peekw(0x024284), h.peekl(0x024286), h.peekw(0x0A40C8), h.peekw(0x0A4020) & 4)
        assert p0[:2] == (0x45F9, 0x0004A21A) and p0[3] == 0, f"PROJ init bad: {p0}"
        assert p1[:2] == (0x4EF9, 0x000A4064) and p1[2] == 1 and p1[3] == 4, f"PROJ LUT bad: {p1}"
        assert p2[:2] == (0x45F9, 0x0004A21A) and p2[3] == 0, f"PROJ restore bad: {p2}"
        report["toggles"]["proj"] = {"exact": hex(p0[1]), "lut": hex(p1[1]), "built": p1[2], "restored": hex(p2[1])}

        # Row 4: AIRCRAFT (F-117A + MiG-29/Su-27/MiG-23 -> F-19 -> F-117A)
        h.key("Down", 0.2); time.sleep(0.3)
        ac0 = h.peekl(0x004376)
        m7a_0 = h.peekl(0x0043AE)
        m7c_0 = h.peekl(0x0043B6)
        m70_0 = h.peekl(0x004386)
        su27_0 = h.peekw(0x0B496E)
        assert ac0 == 0x0D501C, f"AIRCRAFT $6c bad: ${ac0:06x}"
        assert 0x0D5000 <= m7a_0 < 0x0D9000, f"MiG-29 $7a bad: ${m7a_0:06x}"
        assert 0x0D5000 <= m7c_0 < 0x0D9000, f"Su-27 $7c bad: ${m7c_0:06x}"
        assert 0x0D5000 <= m70_0 < 0x0D9000, f"MiG-23 $70 bad: ${m70_0:06x}"
        assert su27_0 == 0x0016, f"Su-27 AC $0b496e expected $0016, got ${su27_0:04x}"
        h.key("Right", 0.2); time.sleep(0.35)
        ac1 = h.peekl(0x004376)
        m7c_1 = h.peekl(0x0043B6)
        su27_1 = h.peekw(0x0B496E)
        assert ac1 != 0x0D501C and m7c_1 == 0 and su27_1 == 0x0014, (
            f"AIRCRAFT restore failed: $6c=${ac1:x} $7c=${m7c_1:x} $0b496e=${su27_1:04x}"
        )
        h.key("Left", 0.2); time.sleep(0.35)
        ac2 = h.peekl(0x004376)
        m7a_2 = h.peekl(0x0043AE)
        m7c_2 = h.peekl(0x0043B6)
        m70_2 = h.peekl(0x004386)
        su27_2 = h.peekw(0x0B496E)
        assert ac2 == 0x0D501C and m7a_2 == m7a_0 and m7c_2 == m7c_0 and m70_2 == m70_0 and su27_2 == 0x0016, (
            f"AIRCRAFT re-enable failed: $6c=${ac2:x} $7a=${m7a_2:x} $7c=${m7c_2:x} $70=${m70_2:x} $0b496e=${su27_2:04x}"
        )
        report["toggles"]["aircraft"] = {
            "f117": {"6c": f"${ac0:06x}", "7a": f"${m7a_0:06x}", "7c": f"${m7c_0:06x}", "70": f"${m70_0:06x}", "su27_idx": f"${su27_0:04x}"},
            "stock": {"6c": f"${ac1:06x}", "7c": f"${m7c_1:06x}", "su27_idx": f"${su27_1:04x}"},
            "restored_6c": f"${ac2:06x}",
        }

        # Row 5: STE 32-COL 3-way (+SKY -> OFF -> ON -> +SKY)
        h.key("Down", 0.2); time.sleep(0.3)
        pal_init = (h.peekw(0x0A40A4), h.peekw(0x0A40A6), h.peekw(0x0A40AA))
        assert pal_init == (1, 1, 1), f"STE 32-COL init expected (1,1,1), got {pal_init}"
        h.key("Right", 0.2); time.sleep(0.45)
        pal_off = (h.peekw(0x0A40A4), h.peekw(0x0A40A6), h.peekw(0x0A40AA), h.peekw(0x0A40A8), pv.read_byte(h, 0xFFFA1B) or 0, h.peekl(0x120))
        h.shot(str(DUMPS / "m3_pause_stock_pal.png"))
        assert pal_off[:5] == (0, 0, 0, 0, 0) and pal_off[5] == 0x00CE9E, f"STE 32-COL OFF failed: {pal_off}"
        h.key("Right", 0.2); time.sleep(0.45)
        pal_on = (h.peekw(0x0A40A4), h.peekw(0x0A40A6), h.peekw(0x0A40AA), pv.read_byte(h, 0xFFFA07) or 0, h.peekl(0x120))
        assert pal_on[:3] == (1, 1, 0) and (pal_on[3] & 1) == 1 and pal_on[4] != 0x00CE9E, f"STE 32-COL ON failed: {pal_on}"
        h.key("Right", 0.2); time.sleep(0.45)
        pal_sky = (h.peekw(0x0A40A4), h.peekw(0x0A40A6), h.peekw(0x0A40AA), pv.read_byte(h, 0xFFFA07) or 0, h.peekl(0x120))
        assert pal_sky[:3] == (1, 1, 1) and (pal_sky[3] & 1) == 1 and pal_sky[4] != 0x00CE9E, f"STE 32-COL +SKY failed: {pal_sky}"
        report["toggles"]["ste_pal"] = {
            "init": list(pal_init),
            "off": [pal_off[0], pal_off[1], pal_off[2], pal_off[3], pal_off[4], hex(pal_off[5])],
            "on": [pal_on[0], pal_on[1], pal_on[2], pal_on[3] & 1, hex(pal_on[4])],
            "sky": [pal_sky[0], pal_sky[1], pal_sky[2], pal_sky[3] & 1, hex(pal_sky[4])],
        }

        # Row 6: DETAIL LEVEL (0 -> 1 -> 0)
        h.key("Down", 0.2); time.sleep(0.3)
        d0 = h.peekw(0x03E4CE)
        h.key("Right", 0.2); time.sleep(0.35)
        d1 = h.peekw(0x03E4CE)
        h.key("Left", 0.2); time.sleep(0.35)
        d2 = h.peekw(0x03E4CE)
        assert d1 != d0 and d2 == d0, f"DETAIL toggle failed: {(d0, d1, d2)}"
        report["toggles"]["detail"] = [d0, d1, d2]

        # Row 7: SENSITIVITY (1..3 cycle)
        h.key("Down", 0.2); time.sleep(0.3)
        s_seq = [h.peekw(0x03DCD2)]
        for _ in range(3):
            h.key("Right", 0.2); time.sleep(0.35)
            s_seq.append(h.peekw(0x03DCD2))
        assert s_seq == [s_seq[0], (s_seq[0] % 3) + 1, ((s_seq[0] + 1) % 3) + 1, s_seq[0]], f"SENS failed: {s_seq}"
        report["toggles"]["sensitivity"] = s_seq

        dma_after = h.peekw(0x0A4024)
        assert dma_after > dma_before, f"UI click dma_count did not rise: {dma_before} -> {dma_after}"
        report["ui_click_dma_count"] = [dma_before, dma_after]

        # Resume with P
        h.key("p", 0.25)
        time.sleep(1.0)
        assert h.peekw(0x00CEA0) == 0, f"Resume F1A_PAUSED expected 0, got {h.peekw(0x00CEA0)}"
        assert h.peekw(0x0A40CA) == 0, f"Resume ui_menu_active expected 0, got {h.peekw(0x0A40CA)}"
        h.shot(str(DUMPS / "m3_resumed.png"))
        report["resumed_ok"] = True
    finally:
        h.close()

    # 2. Day airborne_terrain.sav pause screenshot
    h = pv.make_hatari(snapshot=SNAPS / "airborne_terrain.sav", memsize_kb=1024)
    try:
        time.sleep(0.8)
        apply_live_now(h, pause_bundle)
        h.debug("w $5b0c 00 00", 0.3)
        time.sleep(0.8)
        h.key("p", 0.25)
        time.sleep(0.6)
        assert h.peekw(0x00CEA0) == 1 and h.peekw(0x0A40CA) == 1
        h.shot(str(DUMPS / "m3_pause_day.png"))
        h.key("Escape", 0.25)
        time.sleep(0.6)
        assert h.peekw(0x00CEA0) == 0 and h.peekw(0x0A40CA) == 0
        report["paused_day_esc_ok"] = True
    finally:
        h.close()

    # 3. Live toggle FPS benchmarks on airborne_cruise (airborne_sea.sav, 300 VBLs)
    for label, mfd_spd, jet_on, enable_lut_via_menu in [
        ("mfd_2x", 1, 1, False),
        ("mfd_4x", 2, 1, False),
        ("mfd_4x_nojet_lut", 2, 0, True),
    ]:
        h = pv.make_hatari(snapshot=SNAPS / "airborne_sea.sav", memsize_kb=1024)
        try:
            time.sleep(0.8)
            apply_live_now(h, pause_bundle)
            time.sleep(0.4)
            h.debug(f"w $0a40c6 00 {mfd_spd:02x}", 0.2)
            h.debug(f"w $0a40c4 00 {jet_on:02x}", 0.2)
            h.debug("w $0a40ce ff ff", 0.2)
            if enable_lut_via_menu:
                h.key("p", 0.25); time.sleep(0.5)
                for _ in range(3):
                    h.key("Down", 0.2); time.sleep(0.25)
                h.key("Right", 0.2); time.sleep(0.45)
                assert h.peekw(0x024284) == 0x4EF9 and h.peekw(0x0A40C8) == 1
                h.key("p", 0.25); time.sleep(0.6)
                assert h.peekw(0x00CEA0) == 0
            flips = pv.measure_flips(h, 300)
            dfps = _delta_fps(flips)
            report["bench"][label] = {"delta_fps": dfps, "raw_fps": flips["fps"], "vpf": flips["vbls_per_frame"], "deltas": flips["delta_hist"]}
            print(f"PAUSE_BENCH {label:18s}: d-FPS={dfps:5.2f} | raw={flips['fps']:5.2f} ({flips['vbls_per_frame']} V/f) {flips['delta_hist']}")
        finally:
            h.close()

    (DUMPS / "m3_pause_test.json").write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2))


def cmd_showcase(args):
    """Capture Milestone 4 live Hatari screenshots verifying 9-band sky gradient & enemy models."""
    DUMPS.mkdir(parents=True, exist_ok=True)
    cases = [
        ("m4_sky_day_cockpit.png",   SNAPS / "airborne_terrain.sav", None,    True,  None),
        ("m4_sky_night_cockpit.png", SNAPS / "cockpit_deck.sav",     None,    False, None),
        ("m4_sky_day_chase.png",     SNAPS / "airborne_terrain.sav", "chase", True,  None),
        ("m4_mig29_ingame.png",      SNAPS / "airborne_terrain.sav", "chase", True,  0x0D5010),
        ("m4_su27_ingame.png",       SNAPS / "airborne_terrain.sav", "chase", True,  0x0D5014),
        ("m4_mig23_ingame.png",      SNAPS / "airborne_terrain.sav", "chase", True,  0x0D5018),
    ]
    info = {}
    for fname, snap, setup, force_day, poke_ptr_addr in cases:
        h = pv.make_hatari(snapshot=snap, memsize_kb=1024)
        try:
            time.sleep(0.8)
            apply_live_now(h, pause_bundle)
            if force_day:
                h.debug("w $5b0c 00 00", 0.3)
            if setup:
                pv.apply_setup(h, setup)
            if poke_ptr_addr is not None:
                # Switch to close-up exterior view (Shift+F2 then Shift+F9)
                h._xdo("keydown", "Shift_L"); time.sleep(0.08)
                h.keypress(0x43); time.sleep(0.15)
                h._xdo("keyup", "Shift_L"); time.sleep(0.5)
                mptr = h.peekl(poke_ptr_addr)
                assert 0x0D5000 <= mptr < 0x0D9000, f"bad model ptr @ ${poke_ptr_addr:06x}: ${mptr:06x}"
                bs = struct.pack(">I", mptr)
                hx = " ".join(f"${b:02x}" for b in bs)
                # Poke both $6c ($4376) and $6d ($437a) because AUTO GEAR switches to $6d below 300 ft
                h.debug("w $4376 " + hx, 0.2)
                h.debug("w $437a " + hx, 0.2)
                assert h.peekl(0x4376) == mptr and h.peekl(0x437A) == mptr, f"failed to poke $4376/$437a to ${mptr:06x}"
            time.sleep(1.2)
            out_png = DUMPS / fname
            h.shot(str(out_png))
            info[fname] = {
                "cockpit_flg_5ba2": h.peekw(0x5BA2),
                "night_flg_5b0c": h.peekw(0x5B0C),
                "pitch_5b2e": h.peekw(0x5B2E),
                "flight_live_cd50": h.peekw(0xCD50),
                "hw_ste_pal_ok": h.peekw(0x0A40A0),
                "cfg_f117_model": h.peekw(0x0A40A2),
                "cfg_sky_grad": h.peekw(0x0A40AA),
                "tb_split_active": h.peekw(0x0A40A8),
                "tbcr_fffa1b": f"${pv.read_byte(h, 0xFFFA1B) or 0:02x}",
                "mod_6c": f"${h.peekl(0x4376):06x}",
                "mod_7a": f"${h.peekl(0x43AE):06x}",
                "mod_7c": f"${h.peekl(0x43B6):06x}",
                "mod_70": f"${h.peekl(0x4386):06x}",
                "su27_ac_idx": f"${h.peekw(0x0024B0):04x}",
                "pal_top": pv.read_palette(h)[:8],
            }
            print(f"SHOWCASE {fname:26s}: 5ba2={info[fname]['cockpit_flg_5ba2']} 5b0c={info[fname]['night_flg_5b0c']} "
                  f"sky={info[fname]['cfg_sky_grad']} 6c={info[fname]['mod_6c']} 7a={info[fname]['mod_7a']} "
                  f"7c={info[fname]['mod_7c']} 70={info[fname]['mod_70']} 24b0={info[fname]['su27_ac_idx']}")
        finally:
            h.close()
    (DUMPS / "m4_showcase.json").write_text(json.dumps(info, indent=2))


def boot_machine(machine: str, memsize_kb: int, tos_key: str, cpuclock: int = 8,
                 strict: bool = False, trace_psg: bool = False,
                 to_flight: bool = False, extra: list[str] | None = None) -> dict:
    DUMPS.mkdir(parents=True, exist_ok=True)
    ex = list(extra or [])
    if "--debug-except" not in ex:
        ex += ["--debug-except", "none"]
    h = Hatari(
        game_dir=BUILD_DIR,
        snapshot=None,
        machine=machine,
        tos=TOS[tos_key],
        memsize_kb=memsize_kb,
        files=[p.name for p in BUILD_DIR.iterdir()],
        autorun="C:\\RUNME.TOS",
        extra=ex,
        sound=True,
        trace_psg=trace_psg,
        strict=strict,
    )
    res: dict = {"machine": machine, "memsize_kb": memsize_kb, "tos": tos_key, "cpuclock": cpuclock, "strict": strict}
    try:
        if cpuclock != 8 and machine == "megaste":
            h.set_cpuclock(cpuclock)
        # 1. Wait for F19STE payload ('F19P') at $0a4000, then PP intro prompt
        t0 = time.time()
        while time.time() - t0 < 20.0:
            if h.peekl(0x0A4000) == 0x46313950:
                break
            time.sleep(0.5)
        time.sleep(2.0)
        h.key("c", 0.2)
        # 2. Wait briefly for F19.PCH Spectrum splash, skip with space
        time.sleep(4.0)
        h.key("space", 0.2)
        # 3. Wait for F1A loaded & f19_ste_init jumped to $1000 (jmp $14000.l = $4ef90001)
        t0 = time.time()
        while time.time() - t0 < 25.0:
            if h.peekl(0x001000) == 0x4EF90001:
                break
            elapsed = time.time() - t0
            if int(elapsed) in (3, 7):
                h.key("c", 0.25)
            elif int(elapsed) in (5, 9, 13):
                h.key("space", 0.25)
            time.sleep(0.5)
        time.sleep(3.5)
        # On slow strict/PSG-trace boots, F19.PCH splash can still be visible when F1A starts.
        dismissed_splash = False
        for _ in range(10):
            if sum(pv.screen_mean_rgb(h, (100, 200, 180, 260))) <= 15.0:
                break
            dismissed_splash = True
            h.key("space", 0.25)
            time.sleep(2.0)
        if dismissed_splash:
            time.sleep(1.0)
        shot_name = f"boot_{machine}_{memsize_kb}k_ctrl.png"
        h.shot(str(DUMPS / shot_name))
        magic = h.peekl(0x0A4000)
        res["magic"] = f"${magic:08x} ({magic.to_bytes(4,'big',signed=False).decode('latin1','replace')})"
        res["hw_mch"] = f"${h.peekl(0x0A4008):08x}"
        res["hw_vdo"] = f"${h.peekl(0x0A400C):08x}"
        res["hw_hz60"] = h.peekw(0x0A4018)
        res["hw_dma_ok"] = h.peekw(0x0A401C)
        res["hw_blt_ok"] = h.peekw(0x0A401E)
        res["hw_mus_ok"] = h.peekw(0x0A408C)
        res["hw_ste_pal_ok"] = h.peekw(0x0A40A0)
        res["cfg_f117_model"] = h.peekw(0x0A40A2)
        res["cfg_ste_pal"] = h.peekw(0x0A40A4)
        res["cfg_cockpit_split"] = h.peekw(0x0A40A6)
        res["cfg_sky_grad"] = h.peekw(0x0A40AA)
        mod_magic = h.peekl(0x0D5000)
        res["f19mod_magic"] = f"${mod_magic:08x} ({mod_magic.to_bytes(4,'big',signed=False).decode('latin1','replace')})"
        res["f19ui_head"] = f"${h.peekw(0x0C0500):04x}"
        res["ce60_cmp_imm"] = f"${h.peekw(0x00CE60):04x}"
        res["hw_cam_ok"] = h.peekw(0x0A40EC)
        res["hw_phystop"] = f"${h.peekl(0x0A40E8):08x}"
        cam_magic = h.peekl(0x0D9000)
        res["f19cam_magic"] = f"${cam_magic:08x} ({cam_magic.to_bytes(4,'big',signed=False).decode('latin1','replace')})"

        # 4. Title Screen OctaMED verification (runs on all DMA music targets incl. Falcon, and to_flight)
        hw_mus = res["hw_mus_ok"]
        if hw_mus == 1 or to_flight:
            h.key("3", 0.25)  # 3) Keyboard
            if hw_mus == 1:
                t0 = time.time()
                sent_5 = False
                sent_10 = False
                while time.time() - t0 < 25.0:
                    amode = h.peekw(0x0A408E)
                    mticks = h.peekw(0x0A4094)
                    if amode == 1 and mticks >= 35:
                        break
                    elapsed = time.time() - t0
                    if amode == 0 and elapsed >= 5.0 and not sent_5:
                        sent_5 = True
                        if sum(pv.screen_mean_rgb(h, (100, 200, 180, 260))) <= 15.0:
                            h.key("3", 0.25)
                        else:
                            h.key("space", 0.2)
                    elif amode == 0 and elapsed >= 10.0 and not sent_10:
                        sent_10 = True
                        if sum(pv.screen_mean_rgb(h, (100, 200, 180, 260))) <= 15.0:
                            h.key("3", 0.25)
                        else:
                            h.key("space", 0.2)
                    time.sleep(0.5)
            else:
                time.sleep(4.5)
            res["title_hw_mus_ok"] = hw_mus
            res["title_audio_mode"] = h.peekw(0x0A408E)
            res["title_dma_ctrl"] = f"${pv.read_byte(h, 0xFF8901) or 0:02x}"
            res["title_dma_mode"] = f"${pv.read_byte(h, 0xFF8921) or 0:02x}"
            res["title_mus_ticks"] = h.peekw(0x0A4094)
            res["title_mus_loops"] = h.peekw(0x0A4092)
            if res["title_audio_mode"] == 1:
                rtmp = h.R / "title_ring.bin"
                h.dump(str(rtmp), 0x0B4000, 2000)
                rb = rtmp.read_bytes()
                vals = struct.unpack(f"{len(rb)}b", rb)
                res["title_ring_peak"] = max(abs(x) for x in vals)
                res["title_ring_peak_l"] = max(abs(x) for x in vals[0::2])
                res["title_ring_peak_r"] = max(abs(x) for x in vals[1::2])
            if not to_flight:
                h.shot(str(DUMPS / f"boot_{machine}_{memsize_kb}k_title.png"))

        if to_flight:
            upper_box = (250, 120, 580, 220)
            mid_box = (250, 250, 580, 350)
            # Exit Title Screen into ov0 deterministically (header at $01efc8 == $33fc0130)
            for _ in range(8):
                if h.peekl(0x01EFC8) == 0x33FC0130:
                    break
                h.key("space", 0.25)
                time.sleep(1.5)
            res["ov0_loaded"] = (h.peekl(0x01EFC8) == 0x33FC0130)
            # Aircraft ID Exam (ov0 entry)
            pv.wait_for_bright(h, upper_box, min_sum=360.0, timeout=25.0)
            time.sleep(1.5)
            for _ in range(5):
                h.key("Return", 0.25); time.sleep(2.0)
                if sum(pv.screen_mean_rgb(h, upper_box)) < 120.0:
                    break
            # Dismiss "Insert ROSTER disk" -> Duty Roster
            time.sleep(1.0)
            for _ in range(4):
                h.key("space", 0.25); time.sleep(2.5)
                if sum(pv.screen_mean_rgb(h, upper_box)) > 360.0:
                    break
            pv.wait_for_bright(h, upper_box, min_sum=360.0, timeout=25.0)
            time.sleep(2.5)
            # Create pilot 'a' on Duty Roster and verify screen transition to Mission Assignment
            h.key("Escape", 0.45); time.sleep(1.8)
            h.key("a", 0.25); time.sleep(0.8)
            h.key("Return", 0.3); time.sleep(2.0)
            sig_roster = pv.screen_mean_rgb(h, mid_box)
            for _ in range(4):
                h.key("Return", 0.3); time.sleep(3.5)
                cur = pv.screen_mean_rgb(h, mid_box)
                if sum(abs(a - b) for a, b in zip(cur, sig_roster)) > 12.0:
                    break
            print(f"  [{machine}] post-roster mus_ticks={h.peekw(0x0A4094)} ov0={res['ov0_loaded']}", flush=True)
            pv.move_to(h, 200, 153)
            sig = pv.screen_mean_rgb(h, upper_box)
            h.key("Return", 0.3)
            pv.wait_for_screen_change(h, sig, upper_box, timeout=20.0)
            time.sleep(5.5)
            pv.move_to(h, 255, 176)
            sig = pv.screen_mean_rgb(h, upper_box)
            h.key("Return", 0.3)
            pv.wait_for_screen_change(h, sig, upper_box, timeout=20.0)
            time.sleep(4.0)
            pv.move_to(h, 160, 55)
            sig = pv.screen_mean_rgb(h, upper_box)
            h.key("Return", 0.3)
            pv.wait_for_screen_change(h, sig, upper_box, timeout=20.0)
            time.sleep(4.0)
            pv.move_to(h, 260, 125)
            sig = pv.screen_mean_rgb(h, upper_box)
            h.key("Return", 0.3)
            pv.wait_for_screen_change(h, sig, upper_box, timeout=20.0)
            time.sleep(4.0)
            pv.move_to(h, 165, 160)
            h.key("Return", 0.3)
            t0 = time.time()
            arm_retried = False
            while time.time() - t0 < 40.0:
                if h.peekl(0x215B8) == 0x48454144:
                    break
                if not arm_retried and (time.time() - t0) > 10.0:
                    # Mega STE 16 MHz can still sit on ARMING COMPLETE; re-click it cleanly
                    arm_retried = True
                    pv.move_to(h, 260, 125)
                    h.key("Return", 0.25)
                    time.sleep(3.5)
                    pv.move_to(h, 165, 160)
                    h.key("Return", 0.25)
                time.sleep(1.0)
            res["arm_retried"] = arm_retried
            time.sleep(3.0)
            res["magic_inflight"] = f"${h.peekl(0x0A4000):08x}"
            res["in_flight"] = (h.peekl(0x215B8) == 0x48454144)
            flips = pv.measure_flips(h, 150)
            res["deck_flips_150v"] = flips
            # Record continuous Flight Jet Engine state BEFORE SFX
            res["flight_audio_mode"] = h.peekw(0x0A408E)
            res["flight_dma_ctrl"] = f"${pv.read_byte(h, 0xFF8901) or 0:02x}"
            res["flight_dma_mode"] = f"${pv.read_byte(h, 0xFF8921) or 0:02x}"
            res["flight_eng_slot"] = h.peekw(0x0A409A)
            res["flight_eng_vol"] = h.peekw(0x0A409C)
            if res["flight_audio_mode"] == 2:
                ftmp = h.R / "flight_ring.bin"
                h.dump(str(ftmp), 0x0B4000, 1000)
                fb = ftmp.read_bytes()
                res["flight_ring_peak"] = max(abs(x) for x in struct.unpack(f"{len(fb)}b", fb))
            res["dma_count_before"] = h.peekw(0x0A4024)
            # Fire cannon (BackSpace -> ID 0) and release flare (1 -> ID 5)
            h.key("BackSpace", 0.4)
            time.sleep(0.25)
            res["dma_count_after_cannon"] = h.peekw(0x0A4024)
            h.key("1", 0.25)
            time.sleep(0.25)
            res["dma_count_after_flare"] = h.peekw(0x0A4024)
            res["dma_active_var"] = h.peekw(0x0A4022)
            res["dma_count"] = h.peekw(0x0A4024)
            res["ierb_fffa09"] = f"${pv.read_byte(h, 0xFFFA09) or 0:02x}"
            res["tb_split_active"] = h.peekw(0x0A40A8)
            res["tbcr_fffa1b"] = f"${pv.read_byte(h, 0xFFFA1B) or 0:02x}"
            res["mod_6c"] = f"${h.peekl(0x4376):06x}"
            res["mod_7a"] = f"${h.peekl(0x43AE):06x}"
            res["mod_7c"] = f"${h.peekl(0x43B6):06x}"
            res["mod_70"] = f"${h.peekl(0x4386):06x}"
            res["su27_ac_idx"] = f"${h.peekw(0x0B496E):04x}"
            if res["in_flight"] and res["cfg_f117_model"] == 1:
                assert (res["mod_6c"], res["mod_7a"], res["mod_7c"], res["mod_70"], res["su27_ac_idx"]) == (
                    "$0d501c", "$0d716e", "$0d7b62", "$0d8526", "$0016"
                ), f"cold-boot model swap mismatch: {res}"
            h.shot(str(DUMPS / f"boot_{machine}_{memsize_kb}k_flight.png"))
        res["ok"] = (
            res["magic"].startswith("$46313950")
            and res["f19ui_head"] == "$6000"
            and res["hw_cam_ok"] == 1
            and res["f19cam_magic"].startswith("$46313943")
        )
    except Exception as e:
        res["ok"] = False
        res["error"] = repr(e)
    finally:
        h.close()
    if trace_psg:
        pr = h.psg_check()
        res["psg_ok"] = pr.ok
        res["psg_violations"] = len(pr.violations)
        res["psg_warnings"] = len(pr.warnings)
    return res


def cmd_boot(args):
    targets = [t.strip() for t in args.targets.split(",") if t.strip()]
    specs = {
        "ste1":    ("ste",     1024,  "1.62", 8,  True,  True,  True,  []),
        "ste4":    ("ste",     4096,  "1.62", 8,  False, False, True,  []),
        "st1":     ("st",      1024,  "1.04", 8,  False, False, False, []),
        "megaste": ("megaste", 4096,  "2.06", 16, False, False, True,  []),
        "falcon":  ("falcon",  14336, "4.02", 16, False, False, False, []),
        "tt":      ("tt",      4096,  "3.06", 32, False, False, False, ["--mmu", "true"]),
    }
    results = []
    for t in targets:
        r = boot_machine(*specs[t])
        print(json.dumps(r, indent=2))
        results.append(r)
    out = DUMPS / "boot_matrix.json"
    prev = json.loads(out.read_text()) if out.exists() else []
    merged = {(x["machine"], x["memsize_kb"]): x for x in prev}
    for r in results:
        merged[(r["machine"], r["memsize_kb"])] = r
    out.write_text(json.dumps(list(merged.values()), indent=2))


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("ab")
    pb = sub.add_parser("bench")
    pb.add_argument("--variants", default="exact,lut")
    pb.add_argument("--only-case", default="")
    pb.add_argument("--vbls", type=int, default=300)
    sub.add_parser("hwscan")
    sub.add_parser("showcase")
    pp = sub.add_parser("pause_test")
    pp.add_argument("--bundle", default="m5_sky")
    pbt = sub.add_parser("boot")
    pbt.add_argument("--targets", default="ste1,ste4,st1,megaste,falcon,tt")
    args = ap.parse_args()
    if args.cmd == "ab":
        cmd_ab(args)
    elif args.cmd == "bench":
        cmd_bench(args)
    elif args.cmd == "hwscan":
        cmd_hwscan(args)
    elif args.cmd == "showcase":
        cmd_showcase(args)
    elif args.cmd == "pause_test":
        cmd_pause_test(args)
    elif args.cmd == "boot":
        cmd_boot(args)


if __name__ == "__main__":
    main()
