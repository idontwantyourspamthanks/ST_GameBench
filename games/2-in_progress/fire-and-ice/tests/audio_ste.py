#!/usr/bin/env python3
"""Gamebench STE DMA Audio + Amiga Visuals verification for Fire and Ice.

Tests on 1 MB 8 MHz STE (TOS 1.62, sound=True, trace_psg=True):
  1. Cool Coyote splash (FI0): converted Amiga artwork + 12-bit palette screenshot.
  2. Title Screen (W0 / FA0):
       - fi_dma_enabled == 1, fi_dma_world == 0, DMA_CTRL & 3 == 3, DMA_MODE == $01
       - Timer A ($fa19) == 0, YM2149 silenced (no active tone/noise after DMA init)
       - fi_dma_ticks advances ~50 Hz, DMA_RING PCM RMS > 5
       - Amiga copper bars visible on Title background (screenshot)
  3. World Map (TE01 / FAT) & World 1 (SN01 / FA1):
       - fi_dma_world transitions 0 -> 8 -> 1
       - non-zero PCM RMS in DMA_RING during gameplay
       - firing ice shot (Control_R) increments fi_dma_sfx_cnt
       - full-screen Amiga copper sky visible (screenshot)
  4. World 1 night sky ($216a=$10):
       - twinkling stars draw cleanly into BUF0/1 with zero scroll trails (screenshots)
  5. World 2 (CA01 / FA2):
       - fi_dma_world == 2, non-zero PCM RMS, World 2 copper sky screenshot
"""
from __future__ import annotations

import json
import math
import os
import re
import shutil
import struct
import sys
import tempfile
import time
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = Path(os.environ.get("GB_ROOT", GAME_DIR.parents[2]))
OUT_DIR = Path(os.environ.get("GB_OUT", GAME_DIR / "work" / "audio_ste"))
sys.path.insert(0, str(BENCH_DIR / "tools"))
from stharness import Hatari, TOS  # noqa: E402

DMA_RING_BASE = 0x0CB900
DMA_RING_BYTES = 2000


def hold_key(h: Hatari, key: str, dur: float = 0.3, pause: float = 0.15):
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


def read_mem_bytes(h: Hatari, addr: int, nbytes: int) -> bytes:
    """Read nbytes from ST RAM via Hatari debugger memdump/m."""
    cmd_f = h.R / "rmem.cmd"
    dump_f = h.R / "rmem.bin"
    if dump_f.exists():
        dump_f.unlink()
    cmd_f.write_text(f"savebin {dump_f} ${addr:x} ${nbytes:x}\n")
    v = h.vbl()
    start = len(h._logtext())
    h.cmd(f"hatari-debug b VBL > {v + 1} :trace :once :file {cmd_f}")
    t = time.time()
    while "Removed CPU breakpoint" not in h._logtext()[start:]:
        if time.time() - t > 20:
            raise TimeoutError(f"savebin timeout @ {addr:#x}")
        time.sleep(0.05)
    time.sleep(0.05)
    data = dump_f.read_bytes()
    assert len(data) == nbytes, f"Short savebin: {len(data)} != {nbytes}"
    return data


def pcm_stats(buf: bytes) -> dict:
    # signed 8-bit stereo interleaved
    samples = [b - 256 if b >= 128 else b for b in buf]
    left = samples[0::2]
    right = samples[1::2]
    rms_l = math.sqrt(sum(s * s for s in left) / len(left))
    rms_r = math.sqrt(sum(s * s for s in right) / len(right))
    peak = max(abs(s) for s in samples)
    nz = sum(1 for s in samples if s != 0)
    return {
        "rms_l": round(rms_l, 2),
        "rms_r": round(rms_r, 2),
        "rms": round(math.sqrt((rms_l ** 2 + rms_r ** 2) / 2.0), 2),
        "peak": peak,
        "nonzero": nz,
    }


def sample_peak_pcm(h: Hatari, nbytes: int, samples: int = 4, interval: float = 0.25) -> dict:
    best = None
    for i in range(samples):
        if i > 0:
            time.sleep(interval)
        st = pcm_stats(read_mem_bytes(h, DMA_RING_BASE, nbytes))
        if best is None or st["rms"] > best["rms"]:
            best = st
    assert best is not None
    return best


def peek_b(h: Hatari, addr: int) -> int:
    return (h.peekw(addr & ~1) >> (0 if (addr & 1) else 8)) & 0xFF


def poke_w(h: Hatari, addr: int, val: int):
    hi = (val >> 8) & 0xFF
    lo = val & 0xFF
    h.debug(f"w ${addr:x} ${hi:02x} ${lo:02x}", 0.1)


def read_audio_state(h: Hatari) -> dict:
    """Single-VBL atomic snapshot of fi_ste header, DMA regs, MFP Timer A, and tod ($216a)."""
    cmd_f = h.R / "astate.cmd"
    st_f = h.R / "a_st.bin"
    dma_f = h.R / "a_dma.bin"
    mfp_f = h.R / "a_mfp.bin"
    tod_f = h.R / "a_tod.bin"
    for f in (st_f, dma_f, mfp_f, tod_f):
        if f.exists():
            f.unlink()
    cmd_f.write_text(
        f"savebin {st_f} $a0000 $66\n"
        f"savebin {dma_f} $ffff8900 $24\n"
        f"savebin {mfp_f} $fffffa18 $4\n"
        f"savebin {tod_f} $216a $2\n"
    )
    v = h.vbl()
    start = len(h._logtext())
    h.cmd(f"hatari-debug b VBL > {v + 1} :trace :once :file {cmd_f}")
    t = time.time()
    while "Removed CPU breakpoint" not in h._logtext()[start:]:
        if time.time() - t > 20:
            raise TimeoutError("read_audio_state snapshot timeout")
        time.sleep(0.05)
    time.sleep(0.05)
    st = st_f.read_bytes()
    dma = dma_f.read_bytes()
    mfp = mfp_f.read_bytes()
    tod = struct.unpack(">H", tod_f.read_bytes())[0]
    magic = struct.unpack_from(">I", st, 0)[0]
    ste = struct.unpack_from(">H", st, 0x44)[0]
    play = struct.unpack_from(">H", st, 0x4C)[0]
    dma_en, dma_w, dma_song, sfx_cnt, dma_ticks, dma_slots = struct.unpack_from(
        ">HhhHII", st, 0x56
    )
    dma_ctrl = dma[0x01]
    dma_mode = dma[0x21]
    ta_ctrl = mfp[0x01]
    return {
        "magic": f"{magic:#010x}",
        "ste": ste,
        "play": play,
        "dma_en": dma_en,
        "dma_world": dma_w,
        "dma_song": dma_song,
        "sfx_cnt": sfx_cnt,
        "dma_ticks": dma_ticks,
        "dma_slots": dma_slots,
        "dma_ctrl": f"{dma_ctrl:#04x}",
        "dma_mode": f"{dma_mode:#04x}",
        "ta_ctrl": ta_ctrl,
        "tod": f"{tod:#06x}",
    }


def parse_psg_activity(log_text: str) -> dict:
    """Count non-zero YM2149 tone/noise volume writes (regs 8..10) after DMA starts."""
    # Format in Hatari trace: "PSG: write reg 08 = 0x0f" (varies by build; count non-zero)
    nonzero_vol = 0
    total_vol = 0
    for line in log_text.splitlines():
        if "PSG" not in line and "psg" not in line and "ff8802" not in line.lower():
            continue
        m = re.search(r"reg\s*0?([89]|10)\s*=\s*(?:0x|\$)?([0-9a-f]+)", line, re.I)
        if m:
            total_vol += 1
            if int(m.group(2), 16) & 0x1F:
                nonzero_vol += 1
    return {"total_vol_writes": total_vol, "nonzero_vol_writes": nonzero_vol}


def make_hatari(build_dir: Path, workdir: str) -> Hatari:
    return Hatari(
        game_dir=build_dir,
        snapshot=None,
        workdir=workdir,
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        files=[p.name for p in build_dir.iterdir()],
        autorun="C:\\RUNME.TOS",
        extra=["--joy1", "keys", "--trace", "psg_write"],
        sound=True,
    )


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_dir = GAME_DIR / "build" / "game"
    assert build_dir.is_dir(), f"Missing {build_dir}"
    result: dict = {}

    # --- Test 1: Splash (FI0) -> Title (W0 / FA0) -> Map (TE01 / FAT) -> W1 (FA1) -> Night Stars ---
    wd1 = tempfile.mkdtemp(prefix="fi-aud1-")
    h = make_hatari(build_dir, wd1)
    try:
        # Advance past PP's green trainer screen to Cool Coyote splash (FI0)
        time.sleep(8.0)
        hold_key(h, "l", 0.25, 0.25)
        hold_key(h, "space", 0.35)
        time.sleep(2.5)
        take_shot(h, OUT_DIR / "fi0_coyote.png")

        # Advance to Title screen (FI5 / FA0)
        time.sleep(7.5)
        hold_key(h, "space", 0.35)
        time.sleep(5.0)

        t0 = read_audio_state(h)
        time.sleep(1.5)
        t1 = read_audio_state(h)
        title_pcm = pcm_stats(read_mem_bytes(h, DMA_RING_BASE, DMA_RING_BYTES))
        title_tbl_raw = read_mem_bytes(h, 0x0A2CA0, 160)
        title_tbl_words = [
            int.from_bytes(title_tbl_raw[i : i + 2], "big") for i in range(0, 160, 2)
        ]
        title_tbl_nz = sum(1 for w in title_tbl_words if w != 0)
        take_shot(h, OUT_DIR / "title_copper.png")
        psg_log_start = len(h._logtext())

        assert t0["magic"] == "0x46495354", f"Bad magic on Title: {t0}"
        assert t0["ste"] == 1 and t0["dma_en"] == 1, f"DMA not enabled on Title: {t0}"
        assert t0["dma_world"] == 0, f"Expected W0/FA0 on Title: {t0}"
        assert int(t0["dma_ctrl"], 16) & 3 == 3, f"DMA not looping on Title: {t0}"
        assert int(t0["dma_mode"], 16) == 0x01, f"DMA mode != $01 (12.5kHz stereo): {t0}"
        assert t0["ta_ctrl"] == 0, f"Timer A still running on Title: {t0}"
        assert title_tbl_nz >= 40, (
            f"STE_TITLE_TBL too dark/empty: nz={title_tbl_nz}/80, sample={[hex(w) for w in title_tbl_words[:20]]}"
        )
        dticks_title = t1["dma_ticks"] - t0["dma_ticks"]
        assert dticks_title >= 20, f"DMA ticks stalled on Title: {t0} -> {t1}"
        assert title_pcm["rms"] > 5.0, f"Title DMA ring silent: {title_pcm}"
        result["title"] = {
            "s0": t0,
            "s1": t1,
            "dticks": dticks_title,
            "pcm": title_pcm,
            "title_tbl_nz": title_tbl_nz,
        }
        print("TITLE OK:", json.dumps(result["title"]), flush=True)

        # Press Fire -> World Map (TE01 / FAT)
        hold_key(h, "Control_R", 0.35)
        time.sleep(5.0)
        map_state = read_audio_state(h)
        map_pcm = sample_peak_pcm(h, DMA_RING_BYTES, samples=4, interval=0.25)
        take_shot(h, OUT_DIR / "world_map.png")
        assert map_state["dma_world"] == 8, f"Expected FAT (world 8) on World Map: {map_state}"
        assert int(map_state["dma_mode"], 16) == 0x01, f"Expected 12.5kHz on World Map: {map_state}"
        assert map_pcm["rms"] > 2.0, f"World Map DMA ring silent: {map_pcm}"
        result["world_map"] = {"state": map_state, "pcm": map_pcm}
        print("WORLD_MAP OK:", json.dumps(result["world_map"]), flush=True)

        # Enter World 1 gameplay (SN01 / FA1)
        hold_key(h, "Control_R", 0.45)
        time.sleep(11.5)
        hold_key(h, "Control_R", 0.35)
        time.sleep(3.5)

        w1_0 = read_audio_state(h)
        # Fire several ice shots to verify SFX triggering
        for _ in range(3):
            hold_key(h, "Control_R", 0.15, 0.25)
        time.sleep(0.5)
        w1_1 = read_audio_state(h)
        w1_pcm = sample_peak_pcm(h, 1000, samples=2, interval=0.2)
        take_shot(h, OUT_DIR / "w1_day_sky.png")
        psg_stats = parse_psg_activity(h._logtext()[psg_log_start:])

        assert w1_0["play"] == 1 and w1_0["dma_en"] == 1, f"W1 play/dma bad: {w1_0}"
        assert w1_0["dma_world"] == 1, f"Expected FA1 in W1: {w1_0}"
        assert w1_0["dma_song"] == 0, f"Expected FA1 song 0 playing in W1: {w1_0}"
        assert int(w1_0["dma_mode"], 16) == 0x00, f"Expected 6.25kHz during W1 gameplay: {w1_0}"
        assert w1_0["ta_ctrl"] == 0, f"Timer A running in W1: {w1_0}"
        assert w1_1["dma_ticks"] - w1_0["dma_ticks"] >= 15, f"W1 DMA ticks stalled: {w1_0} -> {w1_1}"
        assert w1_1["sfx_cnt"] > w1_0["sfx_cnt"], f"SFX counter did not increment: {w1_0} -> {w1_1}"
        assert w1_pcm["rms"] > 2.0, f"W1 DMA ring silent: {w1_pcm}"
        assert psg_stats["nonzero_vol_writes"] == 0, f"YM2149 not silent during DMA: {psg_stats}"
        result["world1"] = {"s0": w1_0, "s1": w1_1, "pcm": w1_pcm, "psg": psg_stats}
        print("WORLD1 OK:", json.dumps(result["world1"]), flush=True)

        # Force World 1 night sky phase ($216a=$10, $216e=500) to verify twinkling stars & scroll restore
        poke_w(h, 0x216A, 0x0010)
        poke_w(h, 0x216E, 500)
        time.sleep(0.8)
        take_shot(h, OUT_DIR / "w1_night_stars.png")
        h._xdo("keydown", "Right")
        try:
            time.sleep(1.5)
        finally:
            h._xdo("keyup", "Right")
        time.sleep(0.3)
        take_shot(h, OUT_DIR / "w1_night_scroll.png")
    finally:
        h.close()
        shutil.rmtree(wd1, ignore_errors=True)

    # --- Test 2: World 2 (CA01 / FA2) ---
    wd2 = tempfile.mkdtemp(prefix="fi-aud2-")
    h2 = make_hatari(build_dir, wd2)
    try:
        time.sleep(8.0)
        hold_key(h2, "2", 0.25, 0.25)
        hold_key(h2, "l", 0.25, 0.25)
        hold_key(h2, "space", 0.35)
        time.sleep(10.0)
        hold_key(h2, "space", 0.35)
        time.sleep(5.0)
        hold_key(h2, "Control_R", 0.35)
        time.sleep(5.0)
        hold_key(h2, "Control_R", 0.45)
        time.sleep(11.5)
        hold_key(h2, "Control_R", 0.35)
        time.sleep(3.5)

        w2_s = read_audio_state(h2)
        w2_pcm = sample_peak_pcm(h2, 1000, samples=2, interval=0.2)
        take_shot(h2, OUT_DIR / "w2_copper_sky.png")
        assert w2_s["play"] == 1 and w2_s["dma_en"] == 1, f"W2 play/dma bad: {w2_s}"
        assert w2_s["dma_world"] == 2, f"Expected FA2 in W2: {w2_s}"
        assert w2_s["dma_song"] == 0, f"Expected FA2 song 0 playing in W2: {w2_s}"
        assert int(w2_s["dma_mode"], 16) == 0x00, f"Expected 6.25kHz during W2 gameplay: {w2_s}"
        assert w2_pcm["rms"] > 2.0, f"W2 DMA ring silent: {w2_pcm}"
        result["world2"] = {"state": w2_s, "pcm": w2_pcm}
        print("WORLD2 OK:", json.dumps(result["world2"]), flush=True)
    finally:
        h2.close()
        shutil.rmtree(wd2, ignore_errors=True)

    (OUT_DIR / "metrics.json").write_text(json.dumps(result, indent=2))
    print("AUDIO_STE OK:", json.dumps(result))


if __name__ == "__main__":
    main()
