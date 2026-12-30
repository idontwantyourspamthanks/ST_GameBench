#!/usr/bin/env python3
"""Boot Speedball 2 in headless Hatari into a live 1P Knockout match and dump RAM.

Captures:
  work/sb2_live_ram.bin  — $000000..$080000 (512 KB, includes live unpacked sprites/tiles & decrypted code!)
  work/sb2_live_match.png — live arena screenshot
  work/sb2_s{1..4}.png   — navigation checkpoints
Also diffs $006800..$015fff between sb2_live_ram.bin and raw FILES/S2B to confirm runtime-decrypted opcodes.
"""
from __future__ import annotations

import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BENCH = ROOT.parents[3]
sys.path.insert(0, str(BENCH / "tools"))
from stharness import Hatari, TOS  # noqa: E402

def find_game_dir(bench: Path, slug: str) -> Path:
    for stage in ("4-released", "3-done", "2-in_progress", "1-queue", "0-abandoned"):
        p = bench / "games" / stage / slug
        if p.is_dir():
            return p
    matches = [p for p in sorted((bench / "games").glob(f"*/{slug}")) if p.is_dir()]
    if matches:
        return matches[0]
    raise FileNotFoundError(f"Game '{slug}' not found under {bench / 'games'}")


WORK = ROOT / "work"
SRC = find_game_dir(BENCH, "speedball-2") / "originals" / "SPEEDB2"
S2B_FILE = SRC / "FILES" / "S2B"


def diff_s2b(ram: bytes) -> None:
    s2b = S2B_FILE.read_bytes()
    BASE = 0x400
    diffs = []
    for addr in range(0x6800, 0x16000, 2):
        rb = ram[addr : addr + 2]
        fb = s2b[addr - BASE : addr - BASE + 2]
        if rb != fb:
            diffs.append((addr, fb.hex(), rb.hex()))
    # Group contiguous diffs
    groups = []
    for addr, fb, rb in diffs:
        if groups and addr == groups[-1][1] + 2:
            groups[-1] = (groups[-1][0], addr, groups[-1][2] + [(addr, fb, rb)])
        else:
            groups.append((addr, addr, [(addr, fb, rb)]))
    print(f"Code/data diffs between raw S2B and live RAM ($006800..$015fff): {len(diffs)} words in {len(groups)} ranges")
    for s, e, items in groups[:40]:
        fhex = "".join(x[1] for x in items[:8])
        rhex = "".join(x[2] for x in items[:8])
        print(f"  ${s:06x}..${e+2:06x} ({len(items)*2:4d}B): disk={fhex} -> live={rhex}")


def main() -> None:
    WORK.mkdir(parents=True, exist_ok=True)
    # Match triage_probe.py's proven 1 MB STE TOS 1.62 timing!
    h = Hatari(
        SRC,
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        files=[p.name for p in SRC.iterdir()],
        autorun="C:\\RUNME.TOS",
        extra=["--joy1", "keys"],
        sound=True,
    )
    def tap(k: str) -> None:
        h._xdo("key", k)
        time.sleep(0.2)

    def hold(k: str, dur: float = 0.4) -> None:
        h._xdo("keydown", k)
        time.sleep(dur)
        h._xdo("keyup", k)
        time.sleep(0.1)

    try:
        # Exact sequence verified by /tmp/t-speedball-2/shots/s1..s3.png (reaches NEXT FIXTURE!)
        time.sleep(6)
        tap("space")
        time.sleep(14)
        tap("space")
        time.sleep(8)
        hold("Control_R", 0.4)
        time.sleep(10)
        hold("Return", 0.4)
        time.sleep(4)
        hold("Control_R", 0.4)  # 1 PLAYER GAME
        time.sleep(4)
        hold("Control_R", 0.4)  # KNOCKOUT
        time.sleep(12)
        h.shot(str(WORK / "sb2_s1_fixture.png"))
        hold("Control_R", 0.4)  # NEXT FIXTURE -> PLAY (loads arena or Gym!)
        time.sleep(12)
        h.shot(str(WORK / "sb2_s2_gym_or_play.png"))
        # Check if already on the arena; if not, press Escape (skips Gym) or Control_R!
        b0 = h.peekl(0x004BB2)
        bw = h.peekw(0x004812 + 0x10)
        print(f"After fixture fire: $4bb2=${b0:08x} ballW={bw} $4ae=${h.peekw(0x0004AE):04x}")
        if not (b0 == 0x0001C0EA and bw == 16):
            hold("Escape", 0.4)
            time.sleep(14)
            h.shot(str(WORK / "sb2_s3_after_esc.png"))
            b0 = h.peekl(0x004BB2)
            bw = h.peekw(0x004812 + 0x10)
            print(f"After Escape: $4bb2=${b0:08x} ballW={bw} $4ae=${h.peekw(0x0004AE):04x}")
            if not (b0 == 0x0001C0EA and bw == 16):
                hold("Control_R", 0.4)
                time.sleep(16)
        # Wait up to ~20s for live kickoff ready (or press Control_R if paused)
        for i in range(8):
            b0 = h.peekl(0x004BB2)
            bw = h.peekw(0x004812 + 0x10)
            fl = h.peekw(0x0004AE)
            cx, cy = h.peekw(0x0004CC), h.peekw(0x0004CE)
            bx, by = h.peekw(0x004812 + 0x14), h.peekw(0x004812 + 0x16)
            scr = h.peekl(0x000416)
            print(f"check {i}: $4bb2=${b0:08x} ballW={bw} $4ae=${fl:04x} cam=({cx},{cy}) ball=({bx},{by}) scr=${scr:06x}")
            if b0 == 0x0001C0EA and bw == 16 and cy > 0 and (fl & 0x8000) == 0:
                break
            if i == 2 and (b0 != 0x0001C0EA or (fl & 0x8000) != 0):
                hold("Control_R", 0.4)
            time.sleep(2.5)
        h.shot(str(WORK / "sb2_live_match.png"))
        ram_path = WORK / "sb2_live_ram.bin"
        h.dump(str(ram_path), 0x000000, 0x080000)
        ram = ram_path.read_bytes()
        print(f"Dumped {ram_path} ({len(ram)} bytes)")
        # Also dump live palette $ff8240..$ff825f via peekw!
        pal = [h.peekw(0xFF8240 + i * 2) for i in range(16)]
        print("Live HW palette $ff8240:", " ".join(f"{w:03x}" for w in pal))
        diff_s2b(ram)
    finally:
        h.close()


if __name__ == "__main__":
    main()
