#!/usr/bin/env python3
"""Gamebench STE 4-channel stereo DMA audio verification for Black Lamp.

1. 1 MB 8 MHz STE (TOS 1.62, sound ON):
   - Title screen: 'BLST' + 'BLAU', dma_active == 1, dma_rate_mode == 1 (12.5 kHz),
     hw $ff8901 & 3 == 3, $ff8921 & 3 == 1, dma_ticks advancing, stereo PCM non-silent (L != R)
   - Gameplay: dma_active == 1, dma_rate_mode == 0 (6.25 kHz), hw $ff8901 & 3 == 3,
     $ff8921 & 3 == 0, dma_ticks advancing, stereo PCM non-silent (L != R),
     sfx_triggers incrementing on movement/fire, and 0 hits at $a874 (YM2149 write helper)
2. 1 MB STfm fallback (TOS 1.04, sound ON):
   - 'BLST' present, ste_present == 0, dma_active == 0, and $a874 hit > 50 times (YM fallback intact)
"""
from __future__ import annotations

import json
import math
import os
import re
import sys
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = Path(os.environ.get("GB_ROOT", GAME_DIR.parents[2]))
OUT_DIR = Path(os.environ.get("GB_OUT", GAME_DIR / "work" / "audio_ste"))
sys.path.insert(0, str(BENCH_DIR / "tools"))
from stharness import Hatari, TOS  # noqa: E402

BLST = 0x0BD000
BLAUD = 0x0CF800
BLC64 = 0x0E5400
DMA_RING = 0x0DA100


def hold_key(h: Hatari, key: str, dur: float = 0.35, pause: float = 0.12):
    h._xdo("keydown", key)
    time.sleep(dur)
    h._xdo("keyup", key)
    if pause:
        time.sleep(pause)


def read_byte(h: Hatari, addr: int) -> int:
    out = h.debug(f"m ${addr:x} 1", 0.3)
    m = re.findall(rf"{addr:08x}:\s+([0-9a-f]{{2}})", out, re.I)
    return int(m[-1], 16) if m else 0xFF


def analyze_stereo_pcm(data: bytes) -> dict:
    assert len(data) >= 4 and len(data) % 2 == 0
    left = [b - 256 if b >= 128 else b for b in data[0::2]]
    right = [b - 256 if b >= 128 else b for b in data[1::2]]
    n = len(left)
    rms_l = math.sqrt(sum(x * x for x in left) / n)
    rms_r = math.sqrt(sum(x * x for x in right) / n)
    peak_l = max(abs(x) for x in left)
    peak_r = max(abs(x) for x in right)
    diff_cnt = sum(1 for a, b in zip(left, right) if a != b)
    return {
        "bytes": len(data),
        "rms_l": round(rms_l, 2),
        "rms_r": round(rms_r, 2),
        "peak_l": peak_l,
        "peak_r": peak_r,
        "stereo_diff_samples": diff_cnt,
        "stereo_non_mono": diff_cnt > 0,
    }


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


def count_ym_hits(h: Hatari, vbls: int) -> int:
    f = h.R / "ym.cmd"
    f.write_text("r\n")
    h.debug("b all", 0.2)
    h.cmd(f"hatari-debug b pc = $a874 :trace :file {f}")
    time.sleep(0.15)
    v0 = fast_vbl(h)
    start = len(h._logtext())
    h.cmd(f"hatari-debug b VBL > {v0 + vbls} :trace :once")
    t0 = time.time()
    while "Removed CPU breakpoint" not in h._logtext()[start:]:
        if time.time() - t0 > max(30, vbls * 1.5):
            raise TimeoutError(f"Timeout waiting {vbls} VBLs for $a874 trace")
        time.sleep(0.05)
    log = h._logtext()[start:]
    h.debug("b all", 0.2)
    return len(re.findall(r"D4\s+[0-9a-f]{8}", log, re.I))


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_dir = GAME_DIR / "build" / "game"
    assert build_dir.is_dir(), f"Missing {build_dir}"
    report = {}

    # 1. 1 MB 8 MHz STE (TOS 1.62, sound ON)
    h = Hatari(
        game_dir=build_dir,
        snapshot=None,
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        files=[p.name for p in build_dir.iterdir()],
        autorun="C:\\RUNME.TOS",
        extra=["--joy1", "keys"],
        sound=True,
    )
    try:
        time.sleep(8.0)
        hold_key(h, "h", 0.25, 0.2)
        hold_key(h, "space", 0.35, 0.2)
        time.sleep(5.0)

        # Title screen check (12.5 kHz stereo DMA — Fred Gray)
        blst = h.peekl(BLST)
        blau = h.peekl(BLAUD)
        blc6 = h.peekl(BLC64)
        dma_act_t = h.peekw(BLST + 0x24)
        dma_mode_t = h.peekw(BLST + 0x26)
        mm_t_fg = h.peekw(BLST + 0x3E)
        hw_ctrl_t = read_byte(h, 0xFF8901)
        hw_mode_t = read_byte(h, 0xFF8921)
        dt0 = h.peekl(BLST + 0x28)
        time.sleep(1.2)
        dt1 = h.peekl(BLST + 0x28)
        title_bin = h.R / "ring_title.bin"
        h.debug(f"savebin {title_bin} ${DMA_RING:x} 2000", 0.5)
        title_pcm = analyze_stereo_pcm(title_bin.read_bytes())

        report["ste_title"] = {
            "blst": f"${blst:08x}",
            "blau": f"${blau:08x}",
            "blc6": f"${blc6:08x}",
            "music_mode": mm_t_fg,
            "dma_active": dma_act_t,
            "dma_rate_mode": dma_mode_t,
            "hw_8901": f"${hw_ctrl_t:02x}",
            "hw_8921": f"${hw_mode_t:02x}",
            "dma_ticks_delta": dt1 - dt0,
            "pcm": title_pcm,
        }

        # Title screen check (12.5 kHz stereo DMA — Tim Follin C64 via [M])
        hold_key(h, "m", 0.25, 0.2)
        mm_t_tf = h.peekw(BLST + 0x3E)
        time.sleep(1.2)
        title_tf_bin = h.R / "ring_title_tf.bin"
        h.debug(f"savebin {title_tf_bin} ${DMA_RING:x} 2000", 0.5)
        title_tf_pcm = analyze_stereo_pcm(title_tf_bin.read_bytes())
        report["ste_title_follin"] = {
            "music_mode": mm_t_tf,
            "pcm": title_tf_pcm,
        }
        # Toggle back to Fred Gray before entering gameplay
        hold_key(h, "m", 0.25, 0.2)

        # Enter gameplay (6.25 kHz stereo DMA + automatic music & SFX)
        hold_key(h, "space", 0.35, 0.2)
        time.sleep(4.2)

        dma_act_g = h.peekw(BLST + 0x24)
        dma_mode_g = h.peekw(BLST + 0x26)
        hw_ctrl_g = read_byte(h, 0xFF8901)
        hw_mode_g = read_byte(h, 0xFF8921)
        dg0 = h.peekl(BLST + 0x28)
        sfx0 = h.peekl(BLST + 0x2C)
        time.sleep(1.6)
        dg1 = h.peekl(BLST + 0x28)
        play_bin = h.R / "ring_play.bin"
        h.debug(f"savebin {play_bin} ${DMA_RING:x} 1000", 0.5)
        play_pcm = analyze_stereo_pcm(play_bin.read_bytes())

        # Trigger movement & fire SFX
        hold_key(h, "Right", 0.5, 0.1)
        hold_key(h, "Control_R", 0.25, 0.15)
        hold_key(h, "Left", 0.5, 0.1)
        hold_key(h, "Control_R", 0.25, 0.15)
        sfx1 = h.peekl(BLST + 0x2C)

        # Verify zero YM2149 writes over 50 VBLs of STE DMA gameplay (Fred Gray)
        ym_hits_ste = count_ym_hits(h, 50)

        report["ste_gameplay"] = {
            "music_mode": h.peekw(BLST + 0x3E),
            "dma_active": dma_act_g,
            "dma_rate_mode": dma_mode_g,
            "hw_8901": f"${hw_ctrl_g:02x}",
            "hw_8921": f"${hw_mode_g:02x}",
            "dma_ticks_delta": dg1 - dg0,
            "sfx_triggers_delta": sfx1 - sfx0,
            "ym_a874_hits_50vbl": ym_hits_ste,
            "pcm": play_pcm,
        }

        # Gameplay check (6.25 kHz stereo DMA — Tim Follin C64 via [M])
        sfx_tf0 = h.peekl(BLST + 0x2C)
        hold_key(h, "m", 0.25, 0.2)
        mm_g_tf = h.peekw(BLST + 0x3E)
        time.sleep(1.5)
        play_tf_bin = h.R / "ring_play_tf.bin"
        h.debug(f"savebin {play_tf_bin} ${DMA_RING:x} 1000", 0.5)
        play_tf_pcm = analyze_stereo_pcm(play_tf_bin.read_bytes())
        hold_key(h, "Right", 0.4, 0.1)
        hold_key(h, "Control_R", 0.25, 0.15)
        sfx_tf1 = h.peekl(BLST + 0x2C)
        ym_hits_tf = count_ym_hits(h, 50)
        report["ste_gameplay_follin"] = {
            "music_mode": mm_g_tf,
            "sfx_triggers_delta": sfx_tf1 - sfx_tf0,
            "ym_a874_hits_50vbl": ym_hits_tf,
            "pcm": play_tf_pcm,
        }
    finally:
        h.close()

    # 2. 1 MB STfm fallback (TOS 1.04, sound ON)
    hs = Hatari(
        game_dir=build_dir,
        snapshot=None,
        machine="st",
        tos=TOS["1.04"],
        memsize_kb=1024,
        files=[p.name for p in build_dir.iterdir()],
        autorun="C:\\RUNME.TOS",
        extra=["--joy1", "keys"],
        sound=True,
    )
    try:
        time.sleep(8.0)
        hold_key(hs, "h", 0.25, 0.2)
        hold_key(hs, "space", 0.35, 0.2)
        time.sleep(5.0)
        blst_s = hs.peekl(BLST)
        ste_s = hs.peekw(BLST + 0x08)
        dma_s = hs.peekw(BLST + 0x24)
        ym_hits_stfm = count_ym_hits(hs, 30)
        report["stfm_fallback"] = {
            "blst": f"${blst_s:08x}",
            "ste_present": ste_s,
            "dma_active": dma_s,
            "ym_a874_hits_30vbl": ym_hits_stfm,
        }
    finally:
        hs.close()

    (OUT_DIR / "result.json").write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2))

    # Assertions
    st = report["ste_title"]
    assert st["blst"] == "$424c5354", f"Bad BLST magic: {st['blst']}"
    assert st["blau"] == "$424c4155", f"Bad BLAU magic: {st['blau']}"
    assert st["blc6"] == "$424c4336", f"Bad BLC6 magic: {st['blc6']}"
    assert st["music_mode"] == 0, st
    assert st["dma_active"] == 1 and st["dma_rate_mode"] == 1, st
    assert (int(st["hw_8901"][1:], 16) & 3) == 3, st
    assert (int(st["hw_8921"][1:], 16) & 3) == 1, st
    assert st["dma_ticks_delta"] >= 20, st
    tp = st["pcm"]
    assert tp["rms_l"] > 3.0 and tp["rms_r"] > 3.0, tp
    assert tp["peak_l"] >= 12 and tp["peak_r"] >= 12, tp
    assert tp["stereo_non_mono"], f"Title PCM is mono! {tp}"

    stf = report["ste_title_follin"]
    assert stf["music_mode"] == 1, stf
    tfp = stf["pcm"]
    assert tfp["rms_l"] > 3.0 and tfp["rms_r"] > 3.0, tfp
    assert tfp["peak_l"] >= 12 and tfp["peak_r"] >= 12, tfp
    assert tfp["stereo_non_mono"], f"Title Follin PCM is mono! {tfp}"

    sg = report["ste_gameplay"]
    assert sg["music_mode"] == 0, sg
    assert sg["dma_active"] == 1 and sg["dma_rate_mode"] == 0, sg
    assert (int(sg["hw_8901"][1:], 16) & 3) == 3, sg
    assert (int(sg["hw_8921"][1:], 16) & 3) == 0, sg
    assert sg["dma_ticks_delta"] >= 30, sg
    gp = sg["pcm"]
    assert gp["rms_l"] > 3.0 and gp["rms_r"] > 3.0, gp
    assert gp["peak_l"] >= 12 and gp["peak_r"] >= 12, gp
    assert gp["stereo_non_mono"], f"Gameplay PCM is mono! {gp}"
    assert sg["sfx_triggers_delta"] > 0, f"No SFX triggered during movement/fire! {sg}"
    assert sg["ym_a874_hits_50vbl"] == 0, f"YM2149 written during STE DMA gameplay! {sg}"

    sgf = report["ste_gameplay_follin"]
    assert sgf["music_mode"] == 1, sgf
    gfp = sgf["pcm"]
    assert gfp["rms_l"] > 3.0 and gfp["rms_r"] > 3.0, gfp
    assert gfp["peak_l"] >= 12 and gfp["peak_r"] >= 12, gfp
    assert gfp["stereo_non_mono"], f"Gameplay Follin PCM is mono! {gfp}"
    assert sgf["ym_a874_hits_50vbl"] == 0, f"YM2149 written during Follin DMA gameplay! {sgf}"

    sf = report["stfm_fallback"]
    assert sf["blst"] == "$424c5354" and sf["ste_present"] == 0 and sf["dma_active"] == 0, sf
    assert sf["ym_a874_hits_30vbl"] > 50, f"STfm YM2149 fallback silent! {sf}"

    print("AUDIO_STE OK")


if __name__ == "__main__":
    main()
