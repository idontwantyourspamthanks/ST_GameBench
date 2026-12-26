#!/usr/bin/env python3
"""Generate FILES/BLAUD.BIN for Black Lamp's 4-channel stereo STE DMA audio engine.

Layout at $0cf800..$0da7ff (max 45,056 B; 2 KB DMA stereo ring sits at $0da800..$0dafff):
  +0x00  Header (32 B): 'BLAU', version=1, n_sfx=32, offsets to all tables
  waves  3 x 16 x 256 B (12,288 B): pre-scaled signed 8-bit medieval wavetables
           ch 0 (+$0000) = Baroque Harpsichord / Lute (L-weighted)
           ch 1 (+$1000) = Warm Woodwind / Baroque Strings (R-weighted)
           ch 2 (+$2000) = Bass Lute / Medieval Organ (center)
  noise  2,048 B: metallic/LFSR percussion noise loop
  vol    16 x 256 B (4,096 B): VOL_TBL[vol<<8 | uint8(sample)] (for noise-only voices)
  plut   2,048 words (4,096 B): YM period (p>>1, 0..2047) -> 16-bit phase step @ 6,258.5 Hz
  sdesc  32 x 12 B (384 B): SFX descriptors indexed by Black Lamp $1a22 ID (0..31)
  spcm   pre-scaled signed 8-bit mono PCM SFX bank @ 6,258.5 Hz (|s3| <= 37, clip-free)
"""
from __future__ import annotations

import math
import random
import struct
from pathlib import Path

BLAUD_BASE = 0x0CF800
BLAUD_MAX = 0x00B000  # 45,056 B
SR_LOW = 6258.5


def clamp_i8(v: float) -> int:
    return max(-127, min(127, int(round(v))))


def make_wave(harmonics: list[tuple[int, float, float]]) -> bytes:
    """Build a normalized 256-sample signed 8-bit periodic waveform."""
    vals = []
    for i in range(256):
        t = 2.0 * math.pi * i / 256.0
        s = sum(amp * math.sin(h * t + ph) for h, amp, ph in harmonics)
        vals.append(s)
    pk = max(abs(x) for x in vals) or 1.0
    return bytes(clamp_i8(x * 112.0 / pk) & 0xFF for x in vals)


def make_pre_waves() -> bytes:
    """3 channels x 16 volumes x 256 B pre-scaled signed 8-bit wavetables (12,288 B).

    Peak gain 0.32 on amplitude-112 waves gives max |s| <= 36 per voice, so
    3-voice sum L/R <= 36 + 18 + 36 = 90 (leaving 37 headroom for clip-free SFX).
    """
    base_waves = [
        # 0: Harpsichord / plucked lute (rich odd+even harmonics)
        make_wave([
            (1, 1.00, 0.0), (2, 0.62, 0.2), (3, 0.42, 0.4), (4, 0.28, 0.1),
            (5, 0.18, 0.7), (6, 0.12, 0.3), (7, 0.08, 0.5),
        ]),
        # 1: Warm woodwind / strings (smooth counterpoint)
        make_wave([
            (1, 1.00, 0.0), (2, 0.30, 0.1), (3, 0.22, 0.0), (4, 0.08, 0.2),
            (5, 0.05, 0.0),
        ]),
        # 2: Bass lute / medieval organ (solid fundamental + octave + fifth warmth)
        make_wave([
            (1, 1.00, 0.0), (2, 0.55, 0.0), (3, 0.30, 0.15), (4, 0.16, 0.0),
        ]),
    ]
    out = bytearray()
    for w in base_waves:
        signed_w = [b - 256 if b >= 128 else b for b in w]
        for v in range(16):
            gain = 0.0 if v == 0 else ((v / 15.0) ** 1.35) * 0.32
            out.extend(clamp_i8(s * gain) & 0xFF for s in signed_w)
    assert len(out) == 3 * 16 * 256
    return bytes(out)


def make_noise(length: int = 2048) -> bytes:
    """Pseudo-random band-smoothed percussion/breath noise loop."""
    rng = random.Random(1988)
    out = bytearray(length)
    lp = 0.0
    for i in range(length):
        r = rng.uniform(-1.0, 1.0)
        lp = lp * 0.35 + r * 0.65
        out[i] = clamp_i8(lp * 108.0) & 0xFF
    return bytes(out)


def make_vol_table() -> bytes:
    """16 x 256 B signed volume table with clean headroom for noise-only voices."""
    out = bytearray(16 * 256)
    for v in range(16):
        gain = 0.0 if v == 0 else ((v / 15.0) ** 1.35) * 0.32
        base = v * 256
        for b in range(256):
            s = b - 256 if b >= 128 else b
            out[base + b] = clamp_i8(s * gain) & 0xFF
    return bytes(out)


def make_period_lut() -> bytes:
    """2,048 big-endian words mapping YM period (p>>1) -> 8.8 phase step for 256-B wave @ 6,258.5 Hz."""
    words = []
    for idx in range(2048):
        p = max(1, idx * 2)
        freq = 125000.0 / p
        # Clamp strictly below Nyquist so high notes never alias wildly
        if freq > 2600.0:
            freq = 2600.0
        step = int(round(freq * 65536.0 / SR_LOW))
        step = max(0, min(65535, step))
        words.append(step)
    return struct.pack(">2048H", *words)


def _norm_pcm(samples: list[float], peak: float = 110.0) -> bytes:
    if not samples:
        return b"\x00\x00"
    mx = max(abs(x) for x in samples) or 1.0
    out = bytes(clamp_i8(x * peak / mx) & 0xFF for x in samples)
    return out + (b"\x00" if len(out) & 1 else b"")


def _sfx_zap(dur: float = 0.16) -> bytes:
    n = int(dur * SR_LOW)
    ph = 0.0; s = []
    for i in range(n):
        t = i / n
        f = 1150.0 * (0.20 ** t) + 120.0 * math.sin(2 * math.pi * 24 * t)
        ph += 2 * math.pi * f / SR_LOW
        env = (1.0 - t) ** 1.3
        s.append((math.sin(ph) + 0.45 * math.sin(2 * ph)) * env)
    return _norm_pcm(s, 118.0)


def _sfx_jump(dur: float = 0.18) -> bytes:
    rng = random.Random(2)
    n = int(dur * SR_LOW)
    ph = 0.0; s = []
    for i in range(n):
        t = i / n
        f = 190.0 + 420.0 * (t ** 0.7)
        ph += 2 * math.pi * f / SR_LOW
        env = math.sin(math.pi * min(1.0, t * 1.15)) * (1.0 - 0.5 * t)
        s.append((0.8 * math.sin(ph) + 0.25 * rng.uniform(-1, 1) * (1 - t)) * env)
    return _norm_pcm(s, 96.0)


def _sfx_hit(dur: float = 0.18) -> bytes:
    rng = random.Random(3)
    n = int(dur * SR_LOW)
    ph = 0.0; lp = 0.0; s = []
    for i in range(n):
        t = i / n
        f = 240.0 * (0.28 ** t)
        ph += 2 * math.pi * f / SR_LOW
        lp = lp * 0.4 + rng.uniform(-1, 1) * 0.6
        env = (1.0 - t) ** 1.8
        s.append((0.65 * math.sin(ph) + 0.7 * lp * ((1 - t) ** 0.8)) * env)
    return _norm_pcm(s, 120.0)


def _sfx_hurt(dur: float = 0.24) -> bytes:
    rng = random.Random(4)
    n = int(dur * SR_LOW)
    ph = 0.0; s = []
    for i in range(n):
        t = i / n
        f = 170.0 * (0.35 ** t)
        ph += 2 * math.pi * f / SR_LOW
        sq = 1.0 if math.sin(ph) >= 0 else -1.0
        env = (1.0 - t) ** 1.5
        s.append((0.6 * sq + 0.4 * math.sin(ph * 0.5) + 0.2 * rng.uniform(-1, 1)) * env)
    return _norm_pcm(s, 118.0)


def _sfx_arp(notes: list[float], step_s: float = 0.065, tail: float = 0.16) -> bytes:
    total = int((len(notes) * step_s + tail) * SR_LOW)
    s = [0.0] * total
    for idx, f in enumerate(notes):
        st = int(idx * step_s * SR_LOW)
        ln = int((step_s + tail) * SR_LOW)
        for j in range(ln):
            if st + j >= total:
                break
            lt = j / ln
            ph = 2 * math.pi * f * j / SR_LOW
            env = math.exp(-lt * 4.2)
            s[st + j] += (math.sin(ph) + 0.45 * math.sin(2 * ph) + 0.2 * math.sin(3 * ph)) * env
    return _norm_pcm(s, 112.0)


def _sfx_twang(dur: float = 0.14) -> bytes:
    n = int(dur * SR_LOW)
    ph = 0.0; s = []
    for i in range(n):
        t = i / n
        f = 420.0 * (0.45 ** t)
        ph += 2 * math.pi * f / SR_LOW
        env = math.exp(-t * 4.5)
        s.append((math.sin(ph) + 0.6 * math.sin(2 * ph) + 0.25 * math.sin(3 * ph)) * env)
    return _norm_pcm(s, 96.0)


def _sfx_roar(dur: float = 0.42) -> bytes:
    rng = random.Random(8)
    n = int(dur * SR_LOW)
    ph = 0.0; lp = 0.0; s = []
    for i in range(n):
        t = i / n
        lp = lp * 0.72 + rng.uniform(-1, 1) * 0.28
        ph += 2 * math.pi * (85.0 + 25.0 * math.sin(t * 22.0)) / SR_LOW
        env = min(1.0, t * 8.0) * ((1.0 - t) ** 1.15)
        s.append((lp * 1.4 + 0.4 * math.sin(ph)) * env)
    return _norm_pcm(s, 122.0)


def _sfx_step(dur: float = 0.07) -> bytes:
    rng = random.Random(10)
    n = int(dur * SR_LOW)
    lp = 0.0; s = []
    for i in range(n):
        t = i / n
        lp = lp * 0.6 + rng.uniform(-1, 1) * 0.4
        env = math.exp(-t * 6.5)
        s.append((lp + 0.5 * math.sin(2 * math.pi * 110 * i / SR_LOW)) * env)
    return _norm_pcm(s, 72.0)


def _sfx_click(dur: float = 0.08) -> bytes:
    n = int(dur * SR_LOW)
    s = []
    for i in range(n):
        t = i / n
        env = math.exp(-t * 9.0)
        s.append((math.sin(2 * math.pi * 680 * i / SR_LOW) + 0.5 * math.sin(2 * math.pi * 1020 * i / SR_LOW)) * env)
    return _norm_pcm(s, 88.0)


def _sfx_death(dur: float = 0.55) -> bytes:
    return _sfx_arp([392.0, 349.2, 311.1, 261.6, 196.0], step_s=0.075, tail=0.22)


def _scale_pcm(pcm: bytes, target_peak: float) -> bytes:
    signed = [b - 256 if b >= 128 else b for b in pcm]
    mx = max((abs(x) for x in signed), default=0) or 1
    out = bytes(clamp_i8(x * target_peak / mx) & 0xFF for x in signed)
    return out + (b"\x00" if len(out) & 1 else b"")


def build(out_path: Path) -> bytes:
    waves = make_pre_waves()
    noise = make_noise(2048)
    vol_tbl = make_vol_table()
    plut = make_period_lut()

    # 13 unique synthesized medieval-arcade PCM samples
    bank_defs = [
        ("zap",     _sfx_zap(0.16),                           15, 2),
        ("jump",    _sfx_jump(0.17),                          13, 1),
        ("hit",     _sfx_hit(0.18),                           15, 3),
        ("hurt",    _sfx_hurt(0.24),                          15, 4),
        ("pickup",  _sfx_arp([523.3, 659.3, 784.0], 0.045, 0.14), 14, 3),
        ("lamp",    _sfx_arp([523.3, 659.3, 784.0, 987.8, 1046.5], 0.055, 0.22), 15, 5),
        ("click",   _sfx_click(0.08),                         11, 1),
        ("twang",   _sfx_twang(0.14),                         13, 2),
        ("roar",    _sfx_roar(0.42),                          15, 4),
        ("death",   _sfx_death(),                             15, 5),
        ("step",    _sfx_step(0.07),                           9, 0),
        ("power",   _sfx_arp([392.0, 587.3, 784.0], 0.055, 0.20), 15, 4),
        ("blip",    _sfx_click(0.05),                         10, 0),
    ]

    # Map Black Lamp $1a22 SFX IDs 0..31 -> sample indices
    # Live $1a22 trace: $03/$04 footsteps ($750c ^ 7), $05 dagger fire ($66f6),
    # $0e fire/spell, $13 roar/enemy, $17 pickup, $18 hurt, $19/$1a hit, $1d roar, $1e lamp
    id_map = [
        10, 1, 0, 10, 10, 0, 3, 3,     # 0..7
        4, 4, 5, 6, 11, 12, 0, 7,      # 8..15
        2, 3, 8, 8, 9, 9, 5, 4,        # 16..23
        3, 2, 2, 2, 3, 8, 5, 12,       # 24..31
    ]

    hdr_sz = 32
    off_waves = hdr_sz
    off_noise = off_waves + len(waves)
    off_vol = off_noise + len(noise)
    off_plut = off_vol + len(vol_tbl)
    off_sdesc = off_plut + len(plut)
    off_spcm = off_sdesc + 32 * 12

    pcm_blob = bytearray()
    sample_ptrs: list[tuple[int, int, int, int]] = []
    for _name, pcm, vol, prio in bank_defs:
        # Pre-scale directly to |s3| <= 37 so 90 (music max) + 37 = 127 never clips
        scaled = _scale_pcm(pcm, 37.0 * ((vol / 15.0) ** 1.2))
        addr = BLAUD_BASE + off_spcm + len(pcm_blob)
        pcm_blob.extend(scaled)
        sample_ptrs.append((addr, len(scaled), vol, prio))

    sdesc = bytearray()
    for i in range(32):
        idx = id_map[i]
        addr, ln, vol, prio = sample_ptrs[idx]
        # +0 long addr, +4 word len, +6 word step_8_8 (256=1.0x @ 6.25kHz), +8 byte vol, +9 byte prio, +10 word pad
        sdesc.extend(struct.pack(">IHHBBH", addr, ln, 256, vol, prio, 0))

    header = struct.pack(
        ">4sHHIIIIII",
        b"BLAU",
        1,
        32,
        BLAUD_BASE + off_waves,
        BLAUD_BASE + off_noise,
        BLAUD_BASE + off_vol,
        BLAUD_BASE + off_plut,
        BLAUD_BASE + off_sdesc,
        BLAUD_BASE + off_spcm,
    )
    assert len(header) == hdr_sz
    blob = header + waves + noise + vol_tbl + plut + bytes(sdesc) + bytes(pcm_blob)
    assert len(blob) <= BLAUD_MAX, f"BLAUD.BIN too big: {len(blob)} > {BLAUD_MAX}"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(blob)
    return blob


if __name__ == "__main__":
    p = Path(__file__).resolve().parent.parent / "build" / "game" / "FILES" / "BLAUD.BIN"
    b = build(p)
    print(f"BLAUD.BIN OK: {len(b)} bytes -> {p}")
