#!/usr/bin/env python3
"""Synthesize original, royalty-free 12,517 Hz 8-bit signed PCM SFX bank for Entombed STe DMA."""
from __future__ import annotations

import math
import random
import struct
from pathlib import Path

SR = 12517  # Exact Atari STe DMA 12.5 kHz mono sample rate ($ffff8921 = $81)
OUT_BIN = Path(__file__).resolve().parent.parent / "work" / "sfx_bank.bin"


def clamp_i8(x: float) -> int:
    v = int(round(x * 124.0))
    return max(-127, min(127, v))


def lowpass(samples: list[float], alpha: float) -> list[float]:
    out = []
    y = 0.0
    for s in samples:
        y = y + alpha * (s - y)
        out.append(y)
    return out


def normalize(samples: list[float], gain: float = 0.92) -> bytes:
    peak = max((abs(s) for s in samples), default=1.0)
    scale = (gain / peak) if peak > 1e-6 else 0.0
    # Even byte length (STe DMA requires even start/end addresses)
    data = bytearray(clamp_i8(s * scale) & 0xFF for s in samples)
    if len(data) & 1:
        data.append(0)
    return bytes(data)


def make_samples() -> list[tuple[int, bytes]]:
    rng = random.Random(1991)
    sfx: list[tuple[int, bytes]] = []

    # 0: Bow Fire / Karplus-Strong Twang (priority 3)
    n = int(SR * 0.18)
    period = max(8, int(SR / 185.0))
    buf = [rng.uniform(-1.0, 1.0) for _ in range(period)]
    s0 = []
    for i in range(n):
        t = i / SR
        v = buf[i % period]
        buf[i % period] = 0.992 * 0.5 * (v + buf[(i + 1) % period])
        env = math.exp(-t * 14.0)
        s0.append((v * 0.8 + 0.35 * math.sin(2 * math.pi * (240 - 90 * t) * t)) * env)
    sfx.append((3, normalize(s0, 0.9)))

    # 1: Arrow / Projectile Impact Thud (priority 4)
    n = int(SR * 0.14)
    raw = [rng.uniform(-1.0, 1.0) * math.exp(-(i / SR) * 38.0) for i in range(n)]
    lp = lowpass(raw, 0.35)
    s1 = [lp[i] * 0.9 + 0.65 * math.sin(2 * math.pi * (135 * math.exp(-(i / SR) * 18.0)) * (i / SR)) * math.exp(-(i / SR) * 26.0) for i in range(n)]
    sfx.append((4, normalize(s1, 0.92)))

    # 2: Unlock Door with Key — metallic clank + stone slide (priority 5)
    n = int(SR * 0.34)
    s2 = []
    for i in range(n):
        t = i / SR
        if t < 0.12:
            env = math.exp(-t * 28.0)
            v = (math.sin(2 * math.pi * 1180 * t) + 0.6 * math.sin(2 * math.pi * 1790 * t) + 0.4 * math.sin(2 * math.pi * 2640 * t)) * env
        else:
            dt = t - 0.12
            env = math.sin(min(1.0, dt / 0.22) * math.pi)
            v = rng.uniform(-0.7, 0.7) * env
        s2.append(v)
    s2 = lowpass(s2, 0.45)
    sfx.append((5, normalize(s2, 0.9)))

    # 3: Sarcophagus / Stone Smash (priority 5)
    n = int(SR * 0.32)
    raw = [rng.uniform(-1.0, 1.0) * math.exp(-(i / SR) * 9.5) for i in range(n)]
    lp = lowpass(raw, 0.28)
    s3 = [lp[i] + 0.55 * math.sin(2 * math.pi * (95 - 50 * (i / n)) * (i / SR)) * math.exp(-(i / SR) * 12.0) for i in range(n)]
    sfx.append((5, normalize(s3, 0.95)))

    # 4: Pickup Bow / Key / Treasure — golden arpeggio chime (priority 5)
    n = int(SR * 0.28)
    notes = [587.3, 880.0, 1174.7]
    s4 = []
    for i in range(n):
        t = i / SR
        idx = min(len(notes) - 1, int(t / 0.065))
        f = notes[idx]
        dt = t - idx * 0.065
        env = math.exp(-dt * 12.0) * math.exp(-t * 3.0)
        v = (math.sin(2 * math.pi * f * t) + 0.45 * math.sin(2 * math.pi * f * 2.0 * t + 0.8 * math.sin(2 * math.pi * f * 3.0 * t))) * env
        s4.append(v)
    sfx.append((5, normalize(s4, 0.88)))

    # 5: Pickup Arrows / Quiver — crisp double-click wood/feather (priority 5)
    n = int(SR * 0.16)
    s5 = []
    for i in range(n):
        t = i / SR
        e1 = math.exp(-t * 40.0)
        e2 = math.exp(-max(0.0, t - 0.055) * 35.0) if t >= 0.055 else 0.0
        v = (math.sin(2 * math.pi * 660 * t) * e1 + math.sin(2 * math.pi * 990 * t) * e2) * 0.8
        s5.append(v)
    sfx.append((5, normalize(s5, 0.85)))

    # 6: Pickup Gem / Bonus Sparkle (priority 5)
    n = int(SR * 0.24)
    s6 = []
    for i in range(n):
        t = i / SR
        f = 784.0 if t < 0.08 else 1568.0
        env = math.exp(-(t % 0.08) * 16.0) if t < 0.08 else math.exp(-(t - 0.08) * 14.0)
        s6.append((math.sin(2 * math.pi * f * t) + 0.4 * math.sin(2 * math.pi * f * 1.5 * t)) * env)
    sfx.append((5, normalize(s6, 0.88)))

    # 7: Switch / Stone Lever Clunk (priority 5)
    n = int(SR * 0.18)
    raw = [rng.uniform(-1.0, 1.0) * math.exp(-(i / SR) * 24.0) for i in range(n)]
    lp = lowpass(raw, 0.3)
    s7 = [lp[i] + 0.7 * math.sin(2 * math.pi * (180 + 120 * (i / n)) * (i / SR)) * math.exp(-(i / SR) * 20.0) for i in range(n)]
    sfx.append((5, normalize(s7, 0.9)))

    # 8: Wall Trap / Fireball / Spit Launch (priority 4)
    n = int(SR * 0.22)
    raw = [rng.uniform(-1.0, 1.0) * math.exp(-(i / SR) * 11.0) for i in range(n)]
    lp = lowpass(raw, 0.38)
    s8 = [lp[i] * 0.85 + 0.4 * math.sin(2 * math.pi * (420 * math.exp(-(i / SR) * 9.0)) * (i / SR)) * math.exp(-(i / SR) * 12.0) for i in range(n)]
    sfx.append((4, normalize(s8, 0.88)))

    # 9: Enemy Hit / Mummy Groan (priority 4)
    n = int(SR * 0.22)
    s9 = []
    for i in range(n):
        t = i / SR
        f = 155.0 - 45.0 * (t / 0.22)
        env = math.sin(min(1.0, t / 0.02) * math.pi * 0.5) * math.exp(-t * 9.0)
        v = (math.sin(2 * math.pi * f * t + 1.4 * math.sin(2 * math.pi * f * 2.0 * t)) + 0.25 * rng.uniform(-1, 1)) * env
        s9.append(v)
    s9 = lowpass(s9, 0.4)
    sfx.append((4, normalize(s9, 0.9)))

    # 10: Player Death — dramatic descending Egyptian groan + thud (priority 7)
    n = int(SR * 0.55)
    s10 = []
    for i in range(n):
        t = i / SR
        f = 340.0 * math.exp(-t * 2.8) + 65.0
        env = math.exp(-t * 3.8)
        v = (math.sin(2 * math.pi * f * t + 0.9 * math.sin(2 * math.pi * (f * 1.5) * t)) + 0.3 * rng.uniform(-1, 1) * math.exp(-t * 6.0)) * env
        s10.append(v)
    s10 = lowpass(s10, 0.35)
    sfx.append((7, normalize(s10, 0.95)))

    # 11: Enemy Defeated / Crumble (priority 5)
    n = int(SR * 0.28)
    raw = [rng.uniform(-1.0, 1.0) * math.exp(-(i / SR) * 10.0) for i in range(n)]
    lp = lowpass(raw, 0.25)
    s11 = [lp[i] + 0.5 * math.sin(2 * math.pi * (220 * math.exp(-(i / SR) * 8.0)) * (i / SR)) * math.exp(-(i / SR) * 11.0) for i in range(n)]
    sfx.append((5, normalize(s11, 0.92)))

    # 12: Footstep — soft sandstone tap (priority 1)
    n = int(SR * 0.045)
    raw = [rng.uniform(-1.0, 1.0) * math.exp(-(i / SR) * 90.0) for i in range(n)]
    s12 = lowpass(raw, 0.22)
    sfx.append((1, normalize(s12, 0.42)))

    # 13: Ladder Rung — soft wooden tap (priority 1)
    n = int(SR * 0.05)
    s13 = [math.sin(2 * math.pi * 340 * (i / SR)) * math.exp(-(i / SR) * 80.0) for i in range(n)]
    sfx.append((1, normalize(s13, 0.45)))

    # 14: Jump — crisp upward whoosh (priority 3)
    n = int(SR * 0.14)
    s14 = []
    phase = 0.0
    for i in range(n):
        t = i / SR
        f = 180.0 + 380.0 * (t / 0.14)
        phase += 2 * math.pi * f / SR
        env = math.sin((t / 0.14) * math.pi)
        s14.append((math.sin(phase) * 0.75 + 0.25 * rng.uniform(-1, 1)) * env)
    s14 = lowpass(s14, 0.45)
    sfx.append((3, normalize(s14, 0.78)))

    # 15: Tomb Morph — deep stone grinding rumble (priority 6)
    n = int(SR * 0.45)
    raw = [rng.uniform(-1.0, 1.0) * (0.6 + 0.4 * math.sin(2 * math.pi * 18 * (i / SR))) * math.sin((i / n) * math.pi) for i in range(n)]
    lp = lowpass(raw, 0.14)
    s15 = [lp[i] + 0.45 * math.sin(2 * math.pi * (62 + 12 * math.sin(2 * math.pi * 5 * (i / SR))) * (i / SR)) * math.sin((i / n) * math.pi) for i in range(n)]
    sfx.append((6, normalize(s15, 0.95)))

    # 16: Teleporter Vortex Whoosh (priority 6)
    n = int(SR * 0.36)
    s16 = []
    phase = 0.0
    for i in range(n):
        t = i / SR
        f = 260.0 + 740.0 * math.sin((t / 0.36) * math.pi) + 90.0 * math.sin(2 * math.pi * 24 * t)
        phase += 2 * math.pi * f / SR
        env = math.sin((t / 0.36) * math.pi)
        s16.append((math.sin(phase) + 0.35 * math.sin(phase * 2.0)) * env)
    sfx.append((6, normalize(s16, 0.9)))

    return sfx


def build() -> None:
    sfx = make_samples()
    # Header: 17 entries of [offset.L, length.L, priority.W] = 170 bytes (even aligned)
    header_size = len(sfx) * 10
    cur_off = header_size
    header = bytearray()
    body = bytearray()
    for prio, pcm in sfx:
        header += struct.pack(">IIH", cur_off, len(pcm), prio)
        body += pcm
        cur_off += len(pcm)
    OUT_BIN.parent.mkdir(parents=True, exist_ok=True)
    blob = bytes(header) + bytes(body)
    OUT_BIN.write_bytes(blob)
    print(f"Built {OUT_BIN}: {len(sfx)} STe 12.5kHz DMA SFX, total {len(blob):,} bytes ({len(blob)/1024:.1f} KB)")


if __name__ == "__main__":
    build()
