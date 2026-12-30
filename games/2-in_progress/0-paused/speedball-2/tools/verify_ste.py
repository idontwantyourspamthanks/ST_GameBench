#!/usr/bin/env python3
"""Headless Hatari verification for Speedball 2: Brutal Deluxe (STe Enhanced).

Boots build/SPEEDB2/ on 1 MB STE (TOS 1.62), navigates through HAGA splash ->
intro -> title -> SELECT GAME -> SELECT MATCH -> PRACTICE arena, captures
screenshots, and reads the live telemetry struct at $0b8000.
"""
from __future__ import annotations

import struct
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
BENCH = HERE.parents[3]
sys.path.insert(0, str(BENCH / "tools"))
from stharness import Hatari, TOS


def read_telemetry(h: Hatari, td: Path, label: str) -> dict:
    p = td / "telem.bin"
    h.dump(str(p), 0xB8000, 0x5E + 4 * 36)
    d = p.read_bytes()
    magic = d[:4]
    has_dma, has_blt, has_bank, last_am = struct.unpack(">HHHH", d[0x10:0x18])
    c_sfx, c_dma, c_blta, c_blts, c_tick = struct.unpack(">IIIII", d[0x18:0x2C])
    hooks = struct.unpack(">H", d[0x2C:0x2E])[0]
    c_mspr = struct.unpack(">I", d[0x30:0x34])[0]
    mix_wr_off, crowd_hold = struct.unpack(">HH", d[0x54:0x58])
    c_ice = struct.unpack(">H", d[0x5C:0x5E])[0]
    ch3_off = 0x5E + 3 * 36
    ch3_sc, ch3_smp, ch3_len = struct.unpack(">IIH", d[ch3_off : ch3_off + 10])
    ch3_pos = struct.unpack(">H", d[ch3_off + 0x0E : ch3_off + 0x10])[0]
    ch3_vol, ch3_lut, ch3_ts, ch3_dur, ch3_sidx = struct.unpack(">BBBBB", d[ch3_off + 0x16 : ch3_off + 0x1B])
    fp = td / "flag4ae.bin"
    h.dump(str(fp), 0x4AE, 2)
    flag4ae = struct.unpack(">H", fp.read_bytes())[0]
    rp = td / "ring.bin"
    h.dump(str(rp), 0xB9000, 0x1000)
    ring = rp.read_bytes()
    ring_peak = max((abs(b - 256 if b >= 128 else b) for b in ring), default=0)
    print(f"[{label}] magic={magic!r} has_dma={has_dma} has_blt={has_blt} has_bank={has_bank} "
          f"hooks=0x{hooks:02x} last_am={last_am} ice={c_ice}")
    print(f"          sfx_calls={c_sfx} dma_plays={c_dma} blt_arena={c_blta} blt_spr={c_blts} "
          f"mspr={c_mspr} tick={c_tick}")
    print(f"          $4ae=0x{flag4ae:04x} hold={crowd_hold} ch3_sc=0x{ch3_sc:06x} smp#{ch3_sidx} "
          f"pos={ch3_pos}/{ch3_len} vol={ch3_vol} wr={mix_wr_off} peak={ring_peak}")
    return dict(magic=magic, has_dma=has_dma, has_blt=has_blt, has_bank=has_bank,
                hooks=hooks, sfx_calls=c_sfx, dma_plays=c_dma,
                blt_arena=c_blta, blt_spr=c_blts, mspr=c_mspr, tick=c_tick,
                flag4ae=flag4ae, crowd_hold=crowd_hold, ch3_sc=ch3_sc,
                ch3_sidx=ch3_sidx, ch3_vol=ch3_vol, mix_wr_off=mix_wr_off,
                ring_peak=ring_peak, ice=c_ice)


def main() -> None:
    game_dir = GAME / "build/SPEEDB2"
    work = GAME / "work"
    work.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as td:
        tdp = Path(td)
        h = Hatari(game_dir=game_dir, snapshot=None, machine="ste",
                   memsize_kb=1024, tos=TOS["1.62"], autorun="C:\\RUNME.TOS",
                   extra=["--joy1", "keys"])
        try:
            # Boot recipe: wait for HAGA HW detect, dismiss HAGA, skip intro cleanly
            time.sleep(12.0)
            h.key("space", hold=0.3)        # dismiss HAGA HW detect screen
            time.sleep(16.0)
            # Send several space + fire taps to skip the full Bitmap Brothers intro
            for _ in range(4):
                h.key("space", hold=0.3)
                time.sleep(1.5)
            h.shot(str(work / "ste_title.png"))
            read_telemetry(h, tdp, "after_intro")

            # Advance title -> SELECT GAME -> SELECT MATCH -> PRACTICE -> arena
            for _ in range(3):
                h.key("Control_R", hold=0.4)
                time.sleep(3.0)
            h.key("Return", hold=0.4)
            time.sleep(3.0)
            h.key("Control_R", hold=0.4)
            time.sleep(3.0)
            h.key("Control_R", hold=0.4)
            time.sleep(8.0)
            h.key("Up", hold=0.3)
            time.sleep(0.5)
            h.key("Control_R", hold=0.4)
            time.sleep(10.0)

            h.shot(str(work / "ste_menu.png"))
            t_menu = read_telemetry(h, tdp, "at_menu")

            # From SELECT GAME -> 1 PLAYER GAME -> SELECT MATCH -> PRACTICE -> live arena
            h.key("Control_R", hold=0.4)
            time.sleep(6.0)
            h.key("Up", hold=0.3)
            time.sleep(0.6)
            h.key("Control_R", hold=0.4)
            time.sleep(10.0)
            h.key("Control_R", hold=0.4)
            time.sleep(8.0)

            h.shot(str(work / "ste_arena.png"))
            t_arena = read_telemetry(h, tdp, "in_arena")

            # Move right & press fire for 3s to trigger scrolling + sprite blits + SFX
            h.key("Right", hold=1.5)
            h.key("Control_R", hold=0.3)
            h.key("Down", hold=1.0)
            h.key("Left", hold=1.5)
            h.shot(str(work / "ste_arena_scroll.png"))
            t_scroll = read_telemetry(h, tdp, "after_scroll")
            # Also verify $0ba000 SFX bank magic & $00fa70 stretcher Ice Cream hook
            sp = tdp / "sfx_hdr.bin"
            h.dump(str(sp), 0xBA000, 0x10)
            sd = sp.read_bytes()
            ip = tdp / "ice_hook.bin"
            h.dump(str(ip), 0xFA70, 8)
            ih = ip.read_bytes()
            print(f"[sfx_bank] $0ba000 magic={sd[:4]!r} hex={sd[:12].hex()}")
            print(f"[ice_hook] $00fa70 bytes={ih.hex()} (expect 4ef9...4e71)")
            ibp = tdp / "ice_bank.bin"
            h.dump(str(ibp), 0xB5000, 0x10)
            ib = ibp.read_bytes()
            print(f"[ice_bank] $0b5000 magic={ib[:4]!r} pcm0={ib[4:12].hex()} (expect 'ICEC' ffecf1ddf8270efb)")
        finally:
            h.close()


if __name__ == "__main__":
    main()
