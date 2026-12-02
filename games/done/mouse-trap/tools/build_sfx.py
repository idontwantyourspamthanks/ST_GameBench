#!/usr/bin/env python3
"""Synthesize original 12,517 Hz 8-bit signed PCM SFX bank for Mouse Trap Enhanced (STE DMA)."""
from __future__ import annotations

import math
import random
import struct
from pathlib import Path

SR = 12517  # Exact Atari STE DMA 12.5 kHz mono sample rate ($ffff8920 = $0081)
OUT_BIN = Path(__file__).resolve().parent.parent / "build" / "sfx_bank.bin"


def clamp_i8(x: float) -> int:
    return max(-127, min(127, int(round(x * 124.0))))


def lowpass(samples: list[float], alpha: float) -> list[float]:
    out = []
    y = 0.0
    for s in samples:
        y = y + alpha * (s - y)
        out.append(y)
    return out


def normalize(samples: list[float], gain: float = 0.90) -> bytes:
    peak = max((abs(s) for s in samples), default=1.0)
    scale = (gain / peak) if peak > 1e-6 else 0.0
    data = bytearray(clamp_i8(s * scale) & 0xFF for s in samples)
    if len(data) & 1:
        data.append(0)
    return bytes(data)


def make_samples() -> list[tuple[int, bytes]]:
    rng = random.Random(1987)
    sfx: list[tuple[int, bytes]] = []

    # 0 -> Mouse Trap SFX 1: Jump (springy cartoon boing, ~0.16s, prio 2)
    n = int(SR * 0.16)
    s0 = []
    phase = 0.0
    for i in range(n):
        t = i / SR
        freq = 220.0 + 460.0 * (1.0 - math.exp(-t * 14.0))
        phase += 2.0 * math.pi * freq / SR
        env = math.exp(-t * 14.0) * min(1.0, t / 0.006)
        v = (math.sin(phase) + 0.35 * math.sin(phase * 2.0)) * env
        s0.append(v)
    sfx.append((2, normalize(s0, 0.88)))

    # 1 -> Mouse Trap SFX 2: Cheese Pickup (bright 3-note arcade chime, ~0.24s, prio 4)
    n = int(SR * 0.24)
    notes = (659.25, 880.0, 1318.5)
    s1 = []
    for i in range(n):
        t = i / SR
        idx = min(len(notes) - 1, int(t / 0.055))
        f = notes[idx]
        dt = t - idx * 0.055
        env = math.exp(-dt * 14.0) * math.exp(-t * 3.5)
        v = (math.sin(2 * math.pi * f * t) + 0.4 * math.sin(2 * math.pi * f * 2.0 * t)) * env
        s1.append(v)
    sfx.append((4, normalize(s1, 0.90)))

    # 2 -> Mouse Trap SFX 3: Fuse / Bomb Warning Tick (crisp spark tick, ~0.09s, prio 1)
    n = int(SR * 0.09)
    raw = [rng.uniform(-1.0, 1.0) * math.exp(-(i / SR) * 55.0) for i in range(n)]
    lp = lowpass(raw, 0.45)
    s2 = [lp[i] * 0.7 + 0.55 * math.sin(2 * math.pi * 1120.0 * (i / SR)) * math.exp(-(i / SR) * 42.0) for i in range(n)]
    sfx.append((1, normalize(s2, 0.82)))

    # 3 -> Mouse Trap SFX 4: Mouse Death (punchy cartoon zap + downward slide, ~0.40s, prio 6)
    n = int(SR * 0.40)
    s3 = []
    phase = 0.0
    for i in range(n):
        t = i / SR
        freq = 540.0 * math.exp(-t * 4.5) + 75.0
        phase += 2.0 * math.pi * freq / SR
        buzz = 1.0 if math.sin(phase) >= 0 else -1.0
        env = math.exp(-t * 4.8) * min(1.0, t / 0.008)
        noise = rng.uniform(-0.35, 0.35) * math.exp(-t * 10.0)
        s3.append((0.65 * buzz + 0.35 * math.sin(phase * 0.5) + noise) * env)
    s3 = lowpass(s3, 0.42)
    sfx.append((6, normalize(s3, 0.94)))

    return sfx


def build_sfx_bank(out_path: Path = OUT_BIN) -> Path:
    sfx = make_samples()
    header_size = len(sfx) * 10  # 4 x (u32 offset, u32 length, u16 prio) = 40 B
    offset = header_size
    header = bytearray()
    payload = bytearray()
    for prio, pcm in sfx:
        assert len(pcm) % 2 == 0 and offset % 2 == 0
        header += struct.pack(">IIH", offset, len(pcm), prio)
        payload += pcm
        offset += len(pcm)
    out = bytes(header) + bytes(payload)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(out)
    print(f"built {out_path}: {len(sfx)} STE DMA SFX, {len(out)} B")
    return out_path


if __name__ == "__main__":
    build_sfx_bank()
