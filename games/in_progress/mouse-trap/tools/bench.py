#!/usr/bin/env python3
"""Mouse Trap frame-rate gate: boot in Hatari and measure every level in the attract mode.

    bench.py [--machine ste] [--levels 39-0] [--vbls 150] [--expect 50|25] [--orig] [--shots DIR]

The attract mode runs the normal game frame on each level with the mouse standing still. Each level
is selected by writing level+1 to the level counter ($1736) and 0 to the attract frame countdown
($17a2): the attract loop then moves on to that level. The mouse is made immortal for the run (the
two `move.b #1,$79a` that kill it, by touch and by the fuse, are changed to #0 in RAM), so a death
sequence never lands in a measurement. Prints game frames per second of emulated time per level
(see game_fps); exit 1 if any level is below 99 % of --expect: 50 by default; 25 for the unpatched
game (--orig) and for the patched game on a plain ST, which runs in its original 25 Hz mode.
"""
from __future__ import annotations

import argparse
import re
import sys
import tempfile
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH = GAME_DIR.parent.parent.parent
sys.path.insert(0, str(BENCH / "tools"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
from stharness import Hatari  # noqa: E402
from build_mousetrap import extract  # noqa: E402

LEVEL, ATTRACT_LEFT = 0x1736, 0x17A2
KILLS = (0x1E62, 0x0CBA)       # move.b #1,$79a.l: killed by touch, by the fuse
HZ200 = 0x4BA
SIG = 0x3C38                    # unpatched original code (sprite routine 6) to find the load base


def load_base(h: Hatari) -> int:
    """Where TOS loaded MOUSE.PRG: find a stretch of original code in a RAM dump."""
    sig = (extract() / "MOUSE.PRG").read_bytes()[28 + SIG:28 + SIG + 32]
    with tempfile.TemporaryDirectory() as d:
        h.dump(f"{d}/ram.bin", 0, 0x40000)
        ram = Path(f"{d}/ram.bin").read_bytes()
    pos = ram.find(sig)
    assert pos > 0, "MOUSE.PRG not found in RAM"
    return pos - SIG


def parse_levels(s: str) -> list[int]:
    a, _, b = s.partition("-")
    a, b = int(a), int(b or a)
    return list(range(a, b - 1, -1) if a >= b else range(a, b + 1))


def wpoke(h: Hatari, addr: int, value: int):
    h.debug(f"w ${addr:x} ${value >> 8 & 0xFF:02x} ${value & 0xFF:02x}", 0.3)


def game_fps(h: Hatari, base: int, vbls: int) -> tuple[float, int, int, float]:
    """(game frames per second of emulated time, game frames in the window, VBLs in the window,
    display refresh in Hz). The attract countdown ($17a2, -1 per game frame), the 200 Hz timer and
    the VBL count are read by two debugger breakpoints `vbls` VBLs apart, both at the start of a VBL
    (the CPU is stopped while they are read, so the window is exact). A breakpoint armed too late
    fires mid-frame; then the measurement is repeated with more lead time."""
    cmds = h.R / "gfps.txt"
    cmds.write_text(f"m ${base + ATTRACT_LEFT:x} 2\nm ${HZ200:x} 4\ne VBL\n")
    for lead in (40, 150, 400):
        h.debug("b all", 0.3)
        v = h.vbl()
        start = len(h._logtext())
        first = v + lead
        for at in (first, first + vbls):
            h.cmd(f"hatari-debug b VBL > {at} :trace :once :file {cmds}")
        t = time.time()
        while h._logtext()[start:].count("Removed CPU breakpoint") < 2:
            if time.time() - t > 120:
                raise TimeoutError("measurement breakpoints never fired")
            time.sleep(0.3)
        log = h._logtext()[start:]
        vbl = [int(n) for n in re.findall(r"#(\d+) \(dec\)", log)]
        if len(vbl) >= 2 and vbl[0] == first + 1:
            break
    cnt = [int(a + b, 16) for a, b in
           re.findall(rf"{base + ATTRACT_LEFT:08X}: ([0-9A-F]{{2}}) ([0-9A-F]{{2}})", log, re.I)]
    tim = [int("".join(m), 16) for m in
           re.findall(r"000004BA: ([0-9A-F]{2}) ([0-9A-F]{2}) ([0-9A-F]{2}) ([0-9A-F]{2})", log, re.I)]
    assert len(cnt) >= 2 and len(tim) >= 2 and len(vbl) >= 2, "memory dumps missing from the log"
    frames = (cnt[0] - cnt[1]) & 0xFFFF
    secs = (tim[1] - tim[0]) / 200
    nvbl = vbl[-1] - vbl[0]
    return frames / secs, frames, nvbl, nvbl / secs


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--machine", default="ste")
    ap.add_argument("--levels", default="39-0")
    ap.add_argument("--vbls", type=int, default=150)
    ap.add_argument("--orig", action="store_true", help="the unpatched game (work/extracted)")
    ap.add_argument("--expect", type=float, help="game frames/s (default: 25 with --orig or on a plain ST, else 50)")
    ap.add_argument("--shots", type=Path, help="save a screenshot of each level here")
    args = ap.parse_args()

    big = args.machine in ("tt", "falcon")
    game_dir = GAME_DIR / "work" / "extracted" if args.orig else GAME_DIR
    h = Hatari(game_dir=game_dir, machine=args.machine, memsize_kb=4096 if big else 1024,
               autorun="C:\\AUTO\\MOUSE.PRG", flip_reg="($ff8203).b", sound=True, extra=["--joy1", "keys"])
    expect = args.expect or (25.0 if args.orig or args.machine == "st" else 50.0)
    target = expect * 0.99    # other refresh rates: 1 % for the 5 ms timer granularity of the window
    results, failed = [], []
    try:
        if args.machine == "megaste":
            time.sleep(3)
            h.set_cpuclock(16)          # the command-line --cpuclock is ignored on a Mega STE
        time.sleep(45)                  # boot + title (slowest: plain ST): the attract mode must be running
        base = load_base(h)
        print(f"{args.machine}: MOUSE.PRG at ${base:x}", flush=True)
        for k in KILLS:
            h.debug(f"w ${base + k + 3:x} $00", 0.3)
        for lv in parse_levels(args.levels):
            for _ in range(3):
                wpoke(h, base + LEVEL, lv + 1)
                wpoke(h, base + ATTRACT_LEFT, 0)
                time.sleep(2.5)                                 # level build
                if h.peekw(base + LEVEL) == lv:
                    break
            wpoke(h, base + ATTRACT_LEFT, 0x7FFF)                # stay on this level while measuring
            fps, frames, nvbl, refresh = game_fps(h, base, args.vbls)
            got = h.peekw(base + LEVEL)
            # 50 Hz display: count frames per VBL. One frame of slack: the game's VBL interrupt and
            # Hatari's VBL counter are not in the same phase on every machine (Falcon), and a 25 Hz
            # frame can straddle the window edge. A slow level misses many frames per 100 VBLs.
            exact = abs(refresh - 50) < 1
            good = frames >= round(nvbl * expect / 50) - 1 if exact else fps >= target
            note = "" if got == lv else f"  (level counter {got}: not measured)"
            print(f"level {lv:2d}: {fps:6.2f} game frames/s, {frames} frames in {nvbl} VBLs "
                  f"at {refresh:.1f} Hz {'ok' if good else 'SLOW'}{note}", flush=True)
            if got == lv:
                results.append(fps)
                if not good:
                    failed.append(lv)
            if args.shots:
                args.shots.mkdir(parents=True, exist_ok=True)
                h.shot(str(args.shots / f"level{lv:02d}.png"))
    finally:
        h.close()
    ok = bool(results) and not failed
    worst = min(results) if results else 0.0
    print(f"{len(results)} levels, worst {worst:.2f} game frames/s: {'PASS' if ok else 'FAIL'}"
          f"{' (slow: ' + ', '.join(map(str, failed)) + ')' if failed else ''}")
    raise SystemExit(0 if ok else 1)


if __name__ == "__main__":
    main()
