#!/usr/bin/env python3
"""Verify STE DMA arcade music (4-ch 12,517 Hz stereo), arcade ADPCM SFX, and 25 fps headroom."""
from __future__ import annotations

import json
import math
import os
import struct
import sys
import time
from pathlib import Path

ROOT = Path(os.environ["GB_ROOT"])
OUT = Path(os.environ["GB_OUT"])
DEPS = json.loads(os.environ["GB_DEPS"])
GAME = Path(DEPS["build"]) / "game"

sys.path.insert(0, str(ROOT / "tools"))
from gameplay import HatariControls, Route  # noqa: E402
from stharness import Hatari, TOS  # noqa: E402

DMA_RING_BASE = 0x0DC000
DMA_RING_BYTES = 2000
AUD_CUR_SONG = 0x0DA014
AUD_RUNNING = 0x0DA016
AUD_SFX_CNT = 0x0DA01C


def find_dma_flags() -> tuple[int, int, int]:
    """Return (has_dma_addr, is_falcon_addr, dma_ready_addr) from work/dd_ste.bin."""
    dd_ste_path = ROOT / "games" / "2-in_progress" / "double-dragon" / "work" / "dd_ste.bin"
    if dd_ste_path.exists():
        data = dd_ste_path.read_bytes()
        pat = bytes.fromhex("70054eb9000da008")
        p = data.rfind(pat)
        # Preceding instruction is move.w #$1, dma_ready.l (33 fc 00 01 xx xx xx xx)
        dma_ready = struct.unpack(">I", data[p - 4 : p])[0]
        return (dma_ready - 4, dma_ready - 2, dma_ready)
    return (0x0B597E, 0x0B5980, 0x0B5982)


class AudioControls(HatariControls):
    def __init__(self, h: Hatari) -> None:
        super().__init__(
            h,
            {
                "space": "space",
                "start1": "1",
                "right": "Right",
                "fire": "Control_R",
            },
        )

    def observe(self) -> dict:
        sysv = self.read(0x22000, 4, wait=0.15)
        p1 = self.read(0x2955C, 0x26, wait=0.1)
        act = struct.unpack(">H", p1[:2])[0]
        fn = struct.unpack(">I", p1[0x22:0x26])[0]
        return {"memtop": struct.unpack(">I", sysv)[0], "act": act, "fn": fn}

    def read_dma_cursor(self) -> int:
        # Read 24-bit live cursor $ff8909/$0b/$0d coherently in one debugger pause
        raw = self.read(0xFF8909, 5)
        return (raw[0] << 16) | (raw[2] << 8) | raw[4]


def stereo_rms(ring: bytes) -> tuple[float, float, int]:
    left = [b - 256 if b >= 128 else b for b in ring[0::2]]
    right = [b - 256 if b >= 128 else b for b in ring[1::2]]
    rl = math.sqrt(sum(x * x for x in left) / max(1, len(left)))
    rr = math.sqrt(sum(x * x for x in right) / max(1, len(right)))
    pk = max(max((abs(x) for x in left), default=0), max((abs(x) for x in right), default=0))
    return rl, rr, pk


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    has_dma_a, _, dma_ready_a = find_dma_flags()
    h = Hatari(
        game_dir=GAME,
        snapshot=None,
        machine="ste",
        tos=TOS["1.62"],
        memsize_kb=1024,
        sound=50066,
        flip_reg="($ff8203).b",
        extra=["--joy1", "keys"],
    )
    try:
        ctrl = AudioControls(h)
        route = Route(ctrl, OUT)

        # Wait for DDM init
        route.until("ddm_started", lambda s: s["memtop"] == 0x80000, timeout=35, nudge="space", interval=0.8)
        time.sleep(10)
        route.tap("space", 0.2)
        time.sleep(16)

        # Title screen DMA checks
        has_dma = struct.unpack(">H", ctrl.read(has_dma_a, 2))[0]
        dma_ready = struct.unpack(">H", ctrl.read(dma_ready_a, 2))[0]
        aud_run = struct.unpack(">H", ctrl.read(AUD_RUNNING, 2))[0]
        title_song = struct.unpack(">h", ctrl.read(AUD_CUR_SONG, 2))[0]
        dma_ctrl = ctrl.read(0xFF8901, 1)[0]
        dma_mode = ctrl.read(0xFF8921, 1)[0]
        tacr_title = ctrl.read(0xFFFA19, 1)[0]
        mus_magic = ctrl.read(0x0DC800, 4)
        sfx_magic = ctrl.read(0x0298EC, 4)

        cur1 = ctrl.read_dma_cursor()
        time.sleep(0.25)
        cur2 = ctrl.read_dma_cursor()
        ring = ctrl.read(DMA_RING_BASE, DMA_RING_BYTES)
        rl_t, rr_t, pk_t = stereo_rms(ring)
        print(
            f"Title audio: has_dma={has_dma} ready={dma_ready} run={aud_run} song={title_song} "
            f"ctrl={dma_ctrl} mode={dma_mode} tacr={tacr_title} magics=({mus_magic!r},{sfx_magic!r}) "
            f"cur=0x{cur1:06x}->0x{cur2:06x} rms=({rl_t:.2f},{rr_t:.2f}) peak={pk_t}"
        )

        # Enter Mission 1
        end = time.monotonic() + 45
        while True:
            st = ctrl.observe()
            if st["act"] == 1 and st["fn"] == 0x15574:
                break
            if time.monotonic() >= end:
                ctrl.screenshot().save(OUT / "timeout.png")
                raise TimeoutError(f"mission1 timeout: {st}")
            route.tap("start1", 0.2)
            time.sleep(1.0)

        time.sleep(0.5)
        m1_song = struct.unpack(">h", ctrl.read(AUD_CUR_SONG, 2))[0]
        fps_music = h.fps(120)
        print(f"Mission 1 song={m1_song}, fps_with_music={fps_music}")

        # Scroll & combat to verify SFX doesn't kill DMA or re-enable Timer A
        with route.hold("right"):
            time.sleep(2.2)
        for _ in range(4):
            route.tap("fire", 0.15)
            time.sleep(0.2)
        time.sleep(0.5)
        dma_ctrl_m1 = ctrl.read(0xFF8901, 1)[0]
        tacr_m1 = ctrl.read(0xFFFA19, 1)[0]
        sfx_cnt = struct.unpack(">H", ctrl.read(AUD_SFX_CNT, 2))[0]
        ring_m1 = ctrl.read(DMA_RING_BASE, DMA_RING_BYTES)
        rl_m1, rr_m1, pk_m1 = stereo_rms(ring_m1)
        ctrl.screenshot().save(OUT / "audio_m1.png")

        metrics = {
            "has_dma": has_dma,
            "dma_ready": dma_ready,
            "aud_running": aud_run,
            "mus_magic": mus_magic.decode("latin1"),
            "sfx_magic": sfx_magic.decode("latin1"),
            "title_song": title_song,
            "m1_song": m1_song,
            "dma_ctrl_title": dma_ctrl,
            "dma_mode_title": dma_mode,
            "dma_ctrl_m1": dma_ctrl_m1,
            "tacr_title": tacr_title,
            "tacr_m1": tacr_m1,
            "cursor_1": hex(cur1),
            "cursor_2": hex(cur2),
            "title_rms_l": round(rl_t, 2),
            "title_rms_r": round(rr_t, 2),
            "title_peak": pk_t,
            "m1_rms_l": round(rl_m1, 2),
            "m1_rms_r": round(rr_m1, 2),
            "m1_peak": pk_m1,
            "sfx_play_cnt": sfx_cnt,
            "fps_with_music": fps_music,
        }
        (OUT / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n")
        print("metrics:", json.dumps(metrics))

        route.require("has_dma == 1 on STE", has_dma == 1, has_dma=has_dma)
        route.require("dma_ready == 1", dma_ready == 1, dma_ready=dma_ready)
        route.require("ARC_MUS magic DDAM", mus_magic == b"DDAM", magic=mus_magic.decode("latin1"))
        route.require("ARC_SFX magic DDSX", sfx_magic == b"DDSX", magic=sfx_magic.decode("latin1"))
        route.require("DMA_CTRL == 3 (play+loop)", dma_ctrl == 3 and dma_ctrl_m1 == 3, c1=dma_ctrl, c2=dma_ctrl_m1)
        route.require("DMA_MODE == 1 (12.5kHz stereo)", dma_mode == 1, mode=dma_mode)
        route.require("Timer A stopped (0)", tacr_title == 0 and tacr_m1 == 0, t1=tacr_title, t2=tacr_m1)
        route.require("title song == 5", title_song == 5, title_song=title_song)
        route.require("mission 1 song == 0", m1_song == 0, m1_song=m1_song)
        route.require("DMA cursor advances in ring", cur1 != cur2 and DMA_RING_BASE <= cur1 < DMA_RING_BASE + DMA_RING_BYTES and DMA_RING_BASE <= cur2 < DMA_RING_BASE + DMA_RING_BYTES, cur1=hex(cur1), cur2=hex(cur2))
        route.require("title stereo PCM active", rl_t > 2.0 and rr_t > 2.0, rl=rl_t, rr=rr_t)
        route.require("mission 1 stereo PCM active", rl_m1 > 2.0 and rr_m1 > 2.0, rl=rl_m1, rr=rr_m1)
        m1_lr_ratio = rl_m1 / max(0.01, rr_m1)
        route.require("mission 1 stereo balanced (0.65..1.55)", 0.65 <= m1_lr_ratio <= 1.55, ratio=round(m1_lr_ratio, 3), rl=rl_m1, rr=rr_m1)
        route.require("FPS with arcade music >= 23.5", fps_music["fps"] >= 23.5, fps=fps_music)
    finally:
        h.close()


if __name__ == "__main__":
    main()
