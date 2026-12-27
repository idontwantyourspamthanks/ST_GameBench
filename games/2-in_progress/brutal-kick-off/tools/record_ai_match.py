#!/usr/bin/env python3
"""Record a 50 fps AI vs AI Brutal Kick Off match (KO2 vs Speedball 2) with dual-chip audio."""
from __future__ import annotations

import argparse
import re
import shutil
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
LST = (ROOT / "work" / "bko_ste.lst").read_text()


def sym(name: str) -> int:
    m = re.search(rf"^([0-9A-Fa-f]{{8}}) {re.escape(name)}$", LST, re.M)
    if not m:
        raise KeyError(name)
    return int(m.group(1), 16)


ADDR_PITCH_OK = sym("STE_PITCH_OK")
ADDR_BIG_RAM = sym("STE_BIG_RAM")
ADDR_FRM_CNT = sym("STE_FRM_CNT")
ADDR_SB2_ACT = sym("BKO_SB2_ACTIVE")
ADDR_SB2_SIDE = sym("BKO_SB2_SIDE")
ADDR_DBG_TICKS = sym("BKO_DBG_TICKS")
ADDR_DBG_WALL = sym("BKO_DBG_WALL_CNT")
ADDR_DBG_FOUL = sym("BKO_DBG_FOUL_CNT")
ADDR_DBG_INJ = sym("BKO_DBG_INJ_CNT")
ADDR_DBG_PTS = sym("BKO_DBG_PTS_CNT")
ADDR_DBG_GIM = sym("BKO_DBG_GIMMICK_CNT")
ADDR_DBG_TACKLE = sym("BKO_DBG_TACKLE_CNT")
ADDR_DBG_PICKUP = sym("BKO_DBG_PICKUP_CNT")
ADDR_DBG_THROW = sym("BKO_DBG_THROW_CNT")
ADDR_DBG_CARRY = sym("BKO_DBG_CARRY_TICKS")
ADDR_DBG_GRASS = sym("BKO_DBG_GRASS_TICKS")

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


def read_team(h: Hatari, base: int, count: int = 11) -> list[tuple[int, int, int, int, int]]:
    p = WORK / "_team.bin"
    p.unlink(missing_ok=True)
    h.debug(f"savebin {p} ${base:x} $10c2", 0.15)
    b = p.read_bytes()
    out = []
    for i in range(count):
        o = i * 0x186
        x, _xf, y, _yf, d, sp, st = struct.unpack(">hHhHHHH", b[o : o + 14])
        out.append((x, y, d, sp, st))
    return out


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


def yellow_active(im: Image.Image, rel_x: int) -> bool:
    w, h = im.size
    x0, y0, aw, ah = (96, 58, 640, 400) if (w, h) == (832, 588) else (0, 0, w, h)
    px = x0 + int(round(rel_x * aw / 640))
    py = y0 + int(round(202 * ah / 400))
    r, g, b = im.getpixel((px, py))
    return r > 185 and g > 165 and b < 80


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--seconds", type=int, default=60, help="Match recording duration in seconds")
    ap.add_argument("--machine", choices=("ste", "megaste", "falcon"), default="ste")
    ap.add_argument("--out", type=Path, default=ROOT / "work" / "brutal_kick_off_ai_vs_ai.mp4")
    ap.add_argument("--trace-psg", action="store_true")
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
        trace_psg=args.trace_psg,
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
        assert loaded, f"BKOSTE.STE not loaded! $16a000=${h.peekw(0x16A000):04x}"

        big_ram = 0
        for _ in range(10):
            big_ram = h.peekw(ADDR_BIG_RAM)
            if big_ram == 1:
                break
            time.sleep(0.5)
        assert big_ram == 1, f"Expected STE_BIG_RAM=1, got {big_ram}"

        time.sleep(5.5)
        for i in range(25):
            time.sleep(0.7)
            im = shot(h, f"{mode}_menu_try")
            if yellow_active(im, 14) or yellow_active(im, 204):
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
            if h.peekw(ADDR_PITCH_OK) == 1 and h.peekl(ADDR_FRM_CNT) > 10:
                started = True
                break
        assert started, "Match never started!"

        ta = h.peekl(ADDR_TEAM_A)
        tb = h.peekl(ADDR_TEAM_B)
        poke_batch(h, [
            (ADDR_TEAM_A + 0x12, 4, 0),
            (ADDR_TEAM_A + 0x16, 4, 0),
            (ADDR_TEAM_B + 0x12, 4, 0),
            (ADDR_TEAM_B + 0x16, 4, 0),
        ])
        f0 = h.peekl(ADDR_FRM_CNT)
        t0 = h.peekl(ADDR_DBG_TICKS)
        pa0 = read_team(h, ta, 11)
        pb0 = read_team(h, tb, 9)

        h.cmd("hatari-shortcut recanim")
        rec_started = True
        print(f"Recording AVI -> {raw_avi} for {args.seconds}s...", flush=True)
        time.sleep(args.seconds)
        h.cmd("hatari-shortcut recanim")
        rec_started = False
        time.sleep(1.5)

        f1 = h.peekl(ADDR_FRM_CNT)
        t1 = h.peekl(ADDR_DBG_TICKS)
        pa1 = read_team(h, ta, 11)
        pb1 = read_team(h, tb, 9)
        da = sum(abs(x1 - x0) + abs(y1 - y0) for (x0, y0, *_), (x1, y1, *_) in zip(pa0, pa1))
        db = sum(abs(x1 - x0) + abs(y1 - y0) for (x0, y0, *_), (x1, y1, *_) in zip(pb0, pb1))
        print(
            f"Capture done: dfrm={f1-f0} ({(f1-f0)/args.seconds:.1f} fps) dticks={t1-t0} "
            f"dTA={da}px dTB={db}px score={h.peekw(ADDR_SCORE_A)}-{h.peekw(ADDR_SCORE_B)} "
            f"wall={h.peekl(ADDR_DBG_WALL)} foul={h.peekl(ADDR_DBG_FOUL)} inj={h.peekl(ADDR_DBG_INJ)} "
            f"pts={h.peekl(ADDR_DBG_PTS)} gim={h.peekl(ADDR_DBG_GIM)} tackle={h.peekl(ADDR_DBG_TACKLE)} "
            f"pickup={h.peekl(ADDR_DBG_PICKUP)} throw={h.peekl(ADDR_DBG_THROW)} carry={h.peekl(ADDR_DBG_CARRY)} "
            f"grass={h.peekl(ADDR_DBG_GRASS)} "
            f"side={h.peekw(ADDR_SB2_SIDE)} sb2_act={h.peekw(ADDR_SB2_ACT)} $082000=${h.peekl(0x082000):08x}",
            flush=True,
        )
        assert f1 - f0 >= args.seconds * 30, f"Too slow: dfrm={f1-f0}"
        assert da > 150 and db > 150, f"Movement stalled: dTA={da} dTB={db}"
        assert h.peekl(ADDR_DBG_PICKUP) > 0, "Speedball 2 players never picked up the ball!"
        assert h.peekl(ADDR_DBG_THROW) > 0, "Speedball 2 players never completed a throw/pass/shot!"
        assert h.peekl(ADDR_DBG_GRASS) > 50, "Speedball 2 players never entered the Kick Off Grass half!"
        expected_sb2 = struct.unpack(">I", (PLAY / "FILES" / "SB2SIM.SB2").read_bytes()[:4])[0]
        assert h.peekl(0x082000) == expected_sb2, f"SB2SIM corrupted: expected ${expected_sb2:08x}!"
    finally:
        if rec_started:
            try:
                h.cmd("hatari-shortcut recanim")
                time.sleep(1.0)
            except OSError:
                pass
        h.close()

    if args.trace_psg:
        res = h.psg_check()
        print(res.summary, flush=True)
        assert res.ok and len(res.warnings) == 0, f"PSG issue: {res}"

    subprocess.run([
        "ffmpeg", "-y", "-i", str(raw_avi),
        "-vf", "scale=640:400:flags=neighbor",
        "-c:v", "libx264", "-crf", "24", "-preset", "slow",
        "-maxrate", "700k", "-bufsize", "1400k", "-pix_fmt", "yuv420p", "-r", "50",
        "-c:a", "aac", "-b:a", "96k", "-movflags", "+faststart",
        str(args.out),
    ], check=True)
    raw_avi.unlink()
    print(f"DONE! Saved {args.out} ({args.out.stat().st_size:,} bytes)", flush=True)


if __name__ == "__main__":
    main()
