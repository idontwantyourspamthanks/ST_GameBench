#!/usr/bin/env python3
"""Record a crisp 50 fps AI vs AI match (KO2 AI vs Sensi AI) with STE DMA audio."""
from __future__ import annotations

import argparse
import os
import re
import struct
import subprocess
import sys
import time
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
REPO = ROOT.parents[2]
sys.path.insert(0, str(REPO / "tools"))
from stharness import Hatari

PLAY = ROOT / "build" / "game"
WORK = ROOT / "work" / "record"
LST = (ROOT / "work" / "sko_ste.lst").read_text()


def sym(name: str) -> int:
    m = re.search(rf"^([0-9A-Fa-f]{{8}}) {re.escape(name)}$", LST, re.M)
    if not m:
        raise KeyError(name)
    return int(m.group(1), 16)


ADDR_PITCH_OK = sym("STE_PITCH_OK")
ADDR_BIG_RAM = sym("STE_BIG_RAM")
ADDR_FRM_CNT = sym("STE_FRM_CNT")
ADDR_WX = sym("STE_CUR_WX")
ADDR_WY = sym("STE_CUR_WY")
ADDR_SPR_CNT = sym("STE_SPR_CNT")
ADDR_WALKOUT = sym("STE_WALKOUT")
ADDR_SENSI_CARR = sym("SKO_SENSI_CARR")

A4 = 0x0284AA
ADDR_TEAM_A = A4 - 0x5012
ADDR_TEAM_B = A4 - 0x4FBC
ADDR_BALL_X = A4 - 0x16D4
ADDR_BALL_Y = A4 - 0x16D0
ADDR_BALL_Z = A4 - 0x16CC
ADDR_SCORE_A = A4 - 0x4F66
ADDR_SCORE_B = A4 - 0x4F64
ADDR_REF_ST = A4 - 0x0F82


def poke_batch(h: Hatari, ops: list[tuple[int, int, int]]) -> None:
    """Execute big-endian word/long writes atomically in a single Hatari debugger pause."""
    lines = []
    for addr, size, val in ops:
        if size == 2:
            v = val & 0xFFFF
            bs = [(v >> 8) & 0xFF, v & 0xFF]
        elif size == 4:
            v = val & 0xFFFFFFFF
            bs = [(v >> s) & 0xFF for s in (24, 16, 8, 0)]
        else:
            raise ValueError(f"Unsupported poke size: {size}")
        lines.append(f"w ${addr:x} " + " ".join(f"${b:02x}" for b in bs))
    p = WORK / "_poke.ini"
    p.write_text("\n".join(lines) + "\n")
    out = h.debug(f"parse {p}", 0.08)
    wrote = out.count("Wrote ")
    assert wrote == len(ops), f"poke_batch wrote {wrote}/{len(ops)} ops: {out!r}"


def read_team(h: Hatari, base: int) -> list[tuple[int, int, int, int, int]]:
    p = WORK / "_team.bin"
    p.unlink(missing_ok=True)
    h.debug(f"savebin {p} ${base:x} $10c2", 0.15)
    b = p.read_bytes()
    out = []
    for i in range(11):
        o = i * 0x186
        x, _xf, y, _yf, d, sp, st = struct.unpack(">hHhHHHH", b[o : o + 14])
        out.append((x, y, d, sp, st))
    return out


def assert_bounds(name: str, players: list[tuple[int, int, int, int, int]]) -> None:
    for i, (x, y, _d, _sp, st) in enumerate(players):
        assert -80 <= x <= 990 and 320 <= y <= 1450, (
            f"{name} p{i} out of bounds: x={x}, y={y}, st={st}"
        )


def shot(h: Hatari, name: str) -> Image.Image:
    p = h.shot()
    for i in range(10):
        try:
            with Image.open(p) as im:
                rgb = im.convert("RGB")
            break
        except OSError:
            if i == 9:
                raise
            time.sleep(0.05)
    rgb.save(WORK / f"{name}.png")
    return rgb


def press(h: Hatari, k: str = "Control_R", dur: float = 0.14) -> None:
    h._xdo("keydown", k)
    time.sleep(dur)
    h._xdo("keyup", k)


def state(h: Hatari) -> dict:
    p1 = WORK / "_st1.bin"
    p2 = WORK / "_st2.bin"
    p3 = WORK / "_st3.bin"
    for p in (p1, p2, p3):
        p.unlink(missing_ok=True)
    h.debug(f"savebin {p1} $16a000 $100", 0.05)
    h.debug(f"savebin {p2} $16c318 $40", 0.05)
    h.debug(f"savebin {p3} $23490 $40a0", 0.05)
    b1 = p1.read_bytes()
    b2 = p2.read_bytes()
    b3 = p3.read_bytes()

    def w1(addr: int) -> int:
        o = addr - 0x16A000
        return int.from_bytes(b1[o : o + 2], "big")

    def l1(addr: int) -> int:
        o = addr - 0x16A000
        return int.from_bytes(b1[o : o + 4], "big")

    def l2(addr: int) -> int:
        o = addr - 0x16C318
        return int.from_bytes(b2[o : o + 4], "big")

    def w3(addr: int) -> int:
        o = addr - 0x23490
        return int.from_bytes(b3[o : o + 2], "big")

    return dict(
        ok=w1(ADDR_PITCH_OK),
        big_ram=w1(ADDR_BIG_RAM),
        frames=l1(ADDR_FRM_CNT),
        wx=w1(ADDR_WX),
        wy=w1(ADDR_WY),
        sprites=w1(ADDR_SPR_CNT),
        walkout=w1(ADDR_WALKOUT),
        bx=w3(ADDR_BALL_X),
        by=w3(ADDR_BALL_Y),
        bz=w3(ADDR_BALL_Z),
        sa=w3(ADDR_SCORE_A),
        sb=w3(ADDR_SCORE_B),
        ref=w3(ADDR_REF_ST),
        carr=l2(ADDR_SENSI_CARR),
    )


def yellow_active(im: Image.Image, rel_x: int) -> bool:
    """Check menu yellow at active-area coordinates (rel_x in 640x400 space, y=202)."""
    w, h = im.size
    if (w, h) == (832, 588):
        x0, y0, aw, ah = 96, 58, 640, 400
    else:
        x0, y0, aw, ah = 0, 0, w, h
    px = x0 + int(round(rel_x * aw / 640))
    py = y0 + int(round(202 * ah / 400))
    r, g, b = im.getpixel((px, py))
    return r > 185 and g > 165 and b < 80


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--seconds", type=int, default=60, help="Match recording duration in seconds")
    ap.add_argument("--machine", choices=("ste", "megaste", "falcon"), default="ste")
    ap.add_argument(
        "--out",
        type=Path,
        default=ROOT / "work" / "sensible_kick_off_ai_vs_ai.mp4",
        help="Output MP4 path",
    )
    args = ap.parse_args()

    WORK.mkdir(parents=True, exist_ok=True)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    raw_avi = WORK / "raw_match.avi"
    raw_avi.unlink(missing_ok=True)

    mode = args.machine
    mem = 2048 if mode == "ste" else (4096 if mode == "megaste" else 14336)
    tos = "TOS_1_62.img" if mode == "ste" else ("TOS_2_06.img" if mode == "megaste" else "TOS_4_02.img")
    extra = [
        "--cpuclock", "8" if mode == "ste" else "16",
        "--joy1", "keys",
        "--fast-forward", "no",
        "--debug-except", "none",
        "--borders", "no",
        "--statusbar", "no",
        "--drive-led", "no",
        "--avi-vcodec", "png",
        "--png-level", "1",
        "--avi-fps", "50",
        "--avi-file", str(raw_avi),
    ]
    if mode == "megaste":
        extra += ["--fast-boot", "no"]

    run_dir = WORK / f"run_{mode}"
    if run_dir.exists():
        import shutil
        shutil.rmtree(run_dir)

    print(f"Booting {mode} ({mem} KB, {tos}) for {args.seconds}s AI vs AI capture...", flush=True)
    h = Hatari(
        PLAY,
        workdir=str(run_dir),
        sound=50066,
        memsize_kb=mem,
        machine=mode,
        tos=str(REPO / "tos" / tos),
        autorun=r"C:\RUNME.TOS",
        extra=extra,
    )
    rec_started = False
    try:
        loaded = False
        for i in range(45):
            time.sleep(0.8)
            if h.peekw(0x16A000) == 0x6000:
                loaded = True
                break
            if i >= 5 and i % 3 == 0:
                h.keypress(57)
        if not loaded:
            raise RuntimeError(f"SKOSTE.STE not loaded! $16a000=${h.peekw(0x16A000):04x}")

        big_ram = 0
        for _ in range(10):
            big_ram = h.peekw(ADDR_BIG_RAM)
            if big_ram == 1:
                break
            time.sleep(0.5)
        assert big_ram == 1, f"Expected STE_BIG_RAM=1, got {big_ram}"
        print(f"SKOSTE.STE loaded! STE_BIG_RAM={big_ram}", flush=True)

        time.sleep(6.0)
        for i in range(25):
            time.sleep(0.7)
            im = shot(h, f"{mode}_menu_try")
            if yellow_active(im, 14) or yellow_active(im, 204):
                print(f"Menu reached ({im.size}) at try {i}", flush=True)
                break
            h.keypress(57)
        else:
            raise RuntimeError("Could not reach main menu")

        if not yellow_active(im, 204):
            press(h, "Right", 0.05)
        time.sleep(0.4)

        started = False
        for i in range(22):
            press(h, "Control_R", 0.14)
            time.sleep(1.0)
            s = state(h)
            print(f"  setup[{i}]: ok={s['ok']} frm={s['frames']} wo={s['walkout']} ref={s['ref']}", flush=True)
            if s["ok"] == 1 and s["frames"] > 10:
                started = True
                break
        if not started:
            raise RuntimeError("Match never started!")

        ta = h.peekl(ADDR_TEAM_A)
        tb = h.peekl(ADDR_TEAM_B)
        poke_batch(h, [
            (ADDR_TEAM_A + 0x12, 4, 0),
            (ADDR_TEAM_A + 0x16, 4, 0),
            (ADDR_TEAM_B + 0x12, 4, 0),
            (ADDR_TEAM_B + 0x16, 4, 0),
        ])
        ta_joy = h.peekl(ADDR_TEAM_A + 0x12)
        ta_act = h.peekl(ADDR_TEAM_A + 0x16)
        tb_joy = h.peekl(ADDR_TEAM_B + 0x12)
        tb_act = h.peekl(ADDR_TEAM_B + 0x16)
        assert ta_joy == 0 and ta_act == 0 and tb_joy == 0 and tb_act == 0, (
            f"AI vs AI handoff failed: TA=({ta_joy:#x},{ta_act:#x}) TB=({tb_joy:#x},{tb_act:#x})"
        )
        s0 = state(h)
        pa0 = read_team(h, ta)
        pb0 = read_team(h, tb)
        print(
            f"AI vs AI armed! TA=${ta:x} (joy=0,act=0) | TB=${tb:x} (joy=0,act=0) | start frm={s0['frames']}",
            flush=True,
        )

        # Start clean, uninterrupted AVI recording (no h.debug() calls during capture!)
        h.cmd("hatari-shortcut recanim")
        rec_started = True
        print(f"Recording AVI -> {raw_avi} for {args.seconds}s...", flush=True)
        time.sleep(args.seconds)
        h.cmd("hatari-shortcut recanim")
        rec_started = False
        time.sleep(1.5)

        s1 = state(h)
        pa1 = read_team(h, ta)
        pb1 = read_team(h, tb)
        assert_bounds("TA1", pa1)
        assert_bounds("TB1", pb1)
        dframes = s1["frames"] - s0["frames"]
        da = sum(abs(x1 - x0) + abs(y1 - y0) for (x0, y0, *_), (x1, y1, *_) in zip(pa0, pa1))
        db = sum(abs(x1 - x0) + abs(y1 - y0) for (x0, y0, *_), (x1, y1, *_) in zip(pb0, pb1))
        print(
            f"Capture done: dframes={dframes} ({dframes / args.seconds:.1f} fps) "
            f"dTA={da}px dTB={db}px ball=({s1['bx']},{s1['by']},{s1['bz']}) "
            f"score={s1['sa']}-{s1['sb']} ref={s1['ref']}",
            flush=True,
        )
        assert dframes > args.seconds * 35, f"Frames stalled or too slow: dframes={dframes}"
        assert da > 200, f"Team A barely moved: {da}px"
        assert db > 200, f"Team B barely moved: {db}px"
    finally:
        if rec_started:
            try:
                h.cmd("hatari-shortcut recanim")
                time.sleep(1.0)
            except OSError:
                pass
        h.close()
        log_path = run_dir / "log.txt"
        if log_path.is_file():
            log_text = log_path.read_text(errors="replace")
            for line in log_text.splitlines():
                if "avi" in line.lower() or "record" in line.lower():
                    print(f"  log: {line}", flush=True)
            bad = [
                line for line in log_text.splitlines()
                if any(tok in line for tok in ("Bus Error", "Address Error", "Illegal Instruction", "Privilege Violation"))
                and "at address $ffff8e21" not in line
                and "at address $fffffc3b" not in line
                and not ("Bus Error" in line and re.search(r"PC=\$e[0-7][0-9a-f]{4}", line, re.I))
            ]
            if bad:
                print(f"CPU EXCEPTION(S) in {log_path}:", flush=True)
                for line in bad[:10]:
                    print(f"  {line}", flush=True)
                if sys.exc_info()[0] is None:
                    raise RuntimeError(f"{len(bad)} CPU exception(s) in {log_path}")

    assert raw_avi.is_file() and raw_avi.stat().st_size > 0, f"Raw AVI missing or empty: {raw_avi}"
    print(f"Raw AVI size: {raw_avi.stat().st_size:,} bytes", flush=True)

    probe_raw = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "stream=codec_type,codec_name,width,height,r_frame_rate,sample_rate", "-of", "compact", str(raw_avi)],
        check=True,
        capture_output=True,
        text=True,
    )
    print("Raw AVI streams:\n" + probe_raw.stdout.strip(), flush=True)

    ffmpeg_cmd = [
        "ffmpeg", "-y", "-i", str(raw_avi),
        "-vf", "scale=1280:800:flags=neighbor",
        "-c:v", "libx264", "-crf", "18", "-preset", "medium", "-pix_fmt", "yuv420p", "-r", "50",
        "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart",
        str(args.out),
    ]
    print(f"Transcoding -> {args.out}...", flush=True)
    subprocess.run(ffmpeg_cmd, check=True)
    assert args.out.is_file() and args.out.stat().st_size > 0

    probe_mp4 = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration,size:stream=codec_type,codec_name,width,height,r_frame_rate", "-of", "compact", str(args.out)],
        check=True,
        capture_output=True,
        text=True,
    )
    print("MP4 info:\n" + probe_mp4.stdout.strip(), flush=True)

    vol = subprocess.run(
        ["ffmpeg", "-i", str(args.out), "-af", "volumedetect", "-f", "null", "-"],
        capture_output=True,
        text=True,
    )
    for line in vol.stderr.splitlines():
        if "mean_volume" in line or "max_volume" in line:
            print(f"Audio: {line.strip()}", flush=True)

    raw_avi.unlink()
    print(f"Removed temporary {raw_avi}", flush=True)
    print(f"DONE! Saved {args.out} ({args.out.stat().st_size:,} bytes)", flush=True)


if __name__ == "__main__":
    main()
