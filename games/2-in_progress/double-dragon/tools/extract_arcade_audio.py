#!/usr/bin/env python3
"""Extract 1987 Technos Double Dragon arcade music & ADPCM SFX from alt/mame/ddragon.zip.

6-channel Warm-Stereo STE DMA edition (12,517 Hz stereo signed 8-bit):
  - Ch 0 (Center): Lead melody (fundamental-first warm rock synth)
  - Ch 1 (Center): Bassline (punchy electric/FM bass)
  - Ch 2 (Left):   Harmony / Brass L
  - Ch 3 (Right):  Harmony / Brass R
  - Ch 4 (Center): Punchy 80s rock FM Drum Kit (Kick, Snare, Hi-Hat, Tom)
  - Ch 5 (Center): Dedicated real MSM5205 ADPCM SFX (never interrupts drums!)

Verified 6809 `21j-0-1` / `21j-1.26` facts:
  - Song mapping: cmd $01 = Title / Opening Theme (+ Willy reprise),
    cmd $09/$07/$0a/$0d = Missions 1/2/3/4, cmd $03 = Abobo/Boss,
    cmd $08 = Mission Clear, cmd $0c = Game Over.
  - Tempo: YM2151 Timer A (TA=968, 1.00124 ms FIRQ):
    ms_per_tick = 64 * (1024 - 968) / 3579545 * (256 - tempo) * 1000.
  - Transpose: voice_load resets ch_transpose = rom[vp + 5] (u8);
    opcode $86 adds cumulatively mod 256; note lookup wraps/clamps at $5f.
  - Carrier MUL octave shift applied to melodic voices.

Outputs:
  - work/ARC_MUS.BIN (<= 47,104 B -> loaded to $0dc800 via SCALE.DD)
  - work/ARC_SFX.BIN (<= 26,400 B -> loaded to $0298ec via LINK1.DD)
  - work/preview_title.wav & work/preview_m1.wav (with --preview)
"""
from __future__ import annotations

import argparse
import math
import struct
import wave
import zipfile
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
MAME_ZIP = GAME_DIR / "alt" / "mame" / "ddragon.zip"
WORK_DIR = GAME_DIR / "work"

DMA_RATE = 12517
SFX_RATE = DMA_RATE / 2.0  # 6,258.5 Hz (2x paired output in dd_audio.s -> 4.2s budget!)
CYCLE_LEN = 96          # exact integer samples per waveform cycle (zero-click loop!)
ATTACK_CYCLES = 5       # 5 * 96 = 480 samples (keeps all 17 Boot+L1 files <= 200,000 B HAGA cache!)
LOOP_CYCLES = 6         # 6 * 96 = 576 samples (keeps dd_audio.s 125-sample fast path active!)
MAX_MUS_BYTES = 47104   # $0dc800..$0e7fff (46 KB)
MAX_SFX_BYTES = 26400   # $0298ec..$03000c (strictly inside $0298ec..$030081)

# OKI MSM5205 ADPCM tables
OKI_STEPS = [
    16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66,
    73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253,
    279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876,
    963, 1060, 1166, 1282, 1411, 1552,
]
OKI_IDX = [-1, -1, -1, -1, 2, 4, 6, 8]

# Drum & metallic percussion voices in 21j-0-1
# NOTE: $dc96 is a melodic bell/chime arpeggio in Mission 3 (Woods) — NOT a drum!
DRUM_VOICES = {0xDE77, 0xDE52, 0xDDE3, 0xDE2D, 0xDE08, 0xDAB5}

# OPM carrier operator indices per connection algorithm (0..7)
OPM_CARRIERS = {
    0: (3,),
    1: (3,),
    2: (3,),
    3: (3,),
    4: (1, 3),
    5: (1, 2, 3),
    6: (1, 2, 3),
    7: (0, 1, 2, 3),
}

# Map YM2151 voice ROM addresses -> 6 melodic instruments (0..5)
VOICE_TO_INST = {
    0xDCBB: 0,  # Overdriven Lead Guitar
    0xDF0B: 0,
    0xDCE0: 0,
    0xDBB8: 0,
    0xDA6B: 1,  # Punchy Electric / FM Bass
    0xDA90: 1,
    0xDD4F: 2,  # Arcade Brass / Power Synth
    0xDB6E: 2,
    0xDC02: 2,
    0xDC27: 2,
    0xDC4C: 2,
    0xDADA: 2,
    0xDD05: 2,
    0xDB93: 2,
    0xDBDD: 2,
    0xDAFF: 2,
    0xDC71: 2,
    0xDD2A: 2,
    0xDB49: 3,  # Bright FM Synth Lead
    0xDB24: 3,
    0xDC96: 3,  # Woods twinkling FM bell/chime arpeggio
    0xDD99: 4,  # Rock Organ / Synth
    0xDD74: 4,
    0xD88A: 4,
    0xDEE6: 4,
    0xD8AF: 5,  # Warm Synth Strings / Pad
    0xD8D4: 5,
    0xDA46: 5,
}

# 6 melodic instruments: (rom_addr, decay_8_8, sust_vol, max_harm, attack_harms, sust_harms, drive, shimmer, desc)
# Fundamental H1 is ALWAYS strictly strongest so notes always play in the true octave!
MELODIC_SPECS = [
    # 0: Overdriven Lead Guitar ($dcbb) - thick singing rock tone, mild crunch, subtle vibrato shimmer
    (
        0xDCBB, 6, 11, 6,
        (1.00, 0.68, 0.54, 0.34, 0.22, 0.14),
        (1.00, 0.62, 0.46, 0.26, 0.15, 0.08),
        1.45, 0.08, "Overdriven Lead Guitar",
    ),
    # 1: Punchy Rock / FM Bass ($da6b) - deep H1/H2 weight + pluck attack harmonics decaying fast
    (
        0xDA6B, 22, 8, 10,
        (1.00, 0.68, 0.46, 0.32, 0.22, 0.15, 0.10, 0.07, 0.04, 0.02),
        (1.00, 0.54, 0.24, 0.10, 0.05, 0.02, 0.00, 0.00, 0.00, 0.00),
        1.30, 0.03, "Punchy Rock/FM Bass",
    ),
    # 2: Arcade Brass / Power Synth ($dd4f) - fat 80s Yamaha FM brass with brisk flare
    (
        0xDD4F, 18, 9, 7,
        (1.00, 0.76, 0.54, 0.36, 0.24, 0.14, 0.08),
        (1.00, 0.66, 0.42, 0.24, 0.13, 0.06, 0.02),
        1.35, 0.06, "Arcade Brass / Power Synth",
    ),
    # 3: Bright FM Synth Lead ($db49) - clear punchy synth lead with slight bell attack
    (
        0xDB49, 16, 8, 6,
        (1.00, 0.68, 0.44, 0.28, 0.18, 0.10),
        (1.00, 0.56, 0.32, 0.16, 0.08, 0.03),
        1.25, 0.07, "Bright FM Synth Lead",
    ),
    # 4: Rock Organ / Synth ($dd99) - full warm Hammond/OPM drawbar organ (Mission 1!)
    (
        0xDD99, 8, 11, 6,
        (1.00, 0.78, 0.56, 0.36, 0.22, 0.12),
        (1.00, 0.70, 0.48, 0.28, 0.15, 0.06),
        1.28, 0.05, "Rock Organ / Synth",
    ),
    # 5: Warm Synth Strings / Pad ($d8af) - smooth rich ensemble strings
    (
        0xD8AF, 6, 11, 6,
        (1.00, 0.56, 0.32, 0.18, 0.09, 0.04),
        (1.00, 0.50, 0.26, 0.12, 0.05, 0.02),
        1.12, 0.09, "Warm Synth Strings / Pad",
    ),
]

# 8 compiled arcade songs mapped to dd_ste.s slots 0..7
# (21j-0-1 song_ptrs index = cmd - 1, is_looping, description)
SONG_DEFS = [
    (0,  True,  "Mission 1 - Double Dragon Main Theme"),  # cmd $01 (Opening / Willy reprise)
    (6,  True,  "Mission 2 - Industrial Area"),           # cmd $07 ($835e[1])
    (9,  True,  "Mission 3A - The Woods"),                # cmd $0a ($835e[2])
    (9,  True,  "Mission 3B - The Woods"),                # cmd $0a (deduplicated -> 0 extra bytes!)
    (12, True,  "Mission 5 - Enemy Hideout"),             # cmd $0d ($835e[3])
    (8,  True,  "Title - Slums (BAR1.DD Theme)"),         # cmd $09 (user preferred ST Title tune!)
    (11, False, "Mission Complete"),                      # cmd $0c ($8569 exact arcade fanfare)
    (10, True,  "After the Battle"),                      # cmd $0b (post-game / ending)
]

# 13 DDM SFX addresses ($02038a) -> (adpcm_idx, max_dur_sec, peak_out, desc)
# Verified directly against MAME 21j-6 / 21j-7 ADPCM samples + DDM call sites:
#   $0298EC/$02A25A are ONLY triggered on HP==0 (enemy death, act=4)!
SFX_MAP = [
    (0x0298EC, 24, 0.78, 48, "male enemy death scream"),    # ADP #24 ("AARGH!")
    (0x02A25A, 17, 0.42, 48, "female/Linda death scream"),  # ADP #17 ("KYAA!")
    (0x02A7CE,  8, 0.46, 44, "Abobo/boss shout"),           # ADP #8  ("URGH!")
    (0x02B0D4,  6, 0.24, 38, "quick hit / grunt"),          # ADP #6
    (0x02B6A6,  0, 0.24, 40, "punch / kick impact"),        # ADP #0
    (0x02BBC8,  3, 0.56, 48, "dynamite explosion"),         # ADP #3
    (0x02C3C8, 16, 0.14, 34, "whoosh / swing"),             # ADP #16
    (0x02C520, 26, 0.18, 38, "pickup / chime / tap"),       # ADP #26
    (0x02C77C,  2, 0.22, 38, "weapon / box thud"),          # ADP #2
    (0x02CCDE,  8, 0.46, 44, "cheat / bonus shout"),        # ADP #8 (dedup)
    (0x02F0D0, 15, 0.20, 38, "weapon bounce / hit"),        # ADP #15
    (0x02F6CE,  4, 0.56, 48, "wall smash / boulder / door"),# ADP #4
    (0x02FF22, 16, 0.14, 34, "whip / crack"),               # ADP #16 (dedup)
]


def decode_msm5205(buf: bytes) -> list[int]:
    sig = 0
    step_i = 0
    out: list[int] = []
    for byte in buf:
        for nib in ((byte >> 4) & 0xF, byte & 0xF):
            step = OKI_STEPS[step_i]
            diff = step >> 3
            if nib & 1:
                diff += step >> 2
            if nib & 2:
                diff += step >> 1
            if nib & 4:
                diff += step
            sig = sig - diff if (nib & 8) else sig + diff
            if sig > 2047:
                sig = 2047
            elif sig < -2048:
                sig = -2048
            step_i += OKI_IDX[nib & 7]
            if step_i < 0:
                step_i = 0
            elif step_i > 48:
                step_i = 48
            out.append(sig)
    return out


def resample_linear(samples: list[float], src_rate: float, dst_rate: float) -> list[float]:
    if not samples:
        return []
    n_out = max(1, int(round(len(samples) * dst_rate / src_rate)))
    ratio = src_rate / dst_rate
    last = len(samples) - 1
    out = []
    for i in range(n_out):
        pos = i * ratio
        idx = int(pos)
        if idx >= last:
            out.append(samples[last])
        else:
            frac = pos - idx
            out.append(samples[idx] * (1.0 - frac) + samples[idx + 1] * frac)
    return out


def process_adpcm(pcm_raw: list[int], max_dur_s: float, peak_out: int, dst_rate: float = SFX_RATE) -> bytes:
    if not pcm_raw:
        return b"\x00\x00"
    mean = sum(pcm_raw) / len(pcm_raw)
    centered = [x - mean for x in pcm_raw]
    peak = max((abs(x) for x in centered), default=1.0)
    if peak < 1.0:
        return b"\x00\x00"
    thresh = peak * 0.035
    start = 0
    while start < len(centered) - 1 and abs(centered[start]) < thresh:
        start += 1
    end = len(centered)
    while end > start + 64 and abs(centered[end - 1]) < thresh:
        end -= 1
    trimmed = centered[start:end]
    rs = resample_linear(trimmed, 8000.0, float(dst_rate))
    max_len = int(round(max_dur_s * dst_rate))
    if len(rs) > max_len:
        rs = rs[:max_len]
    fade_n = min(len(rs), int(0.015 * dst_rate))
    for i in range(fade_n):
        rs[len(rs) - fade_n + i] *= 1.0 - (i / fade_n)
    peak2 = max((abs(x) for x in rs), default=1.0)
    scale = peak_out / peak2 if peak2 > 0 else 0.0
    out = bytearray(max(-127, min(127, int(round(x * scale)))) & 0xFF for x in rs)
    if len(out) & 1:
        out.append(0)
    return bytes(out)


def _bandlimit_cycle(seg: list[float], max_harm: int) -> list[float]:
    """Exact CYCLE_LEN-point DFT band-limit: zero DC & k > max_harm, IDFT."""
    N = len(seg)
    two_pi_n = 2.0 * math.pi / N
    re = [0.0] * (max_harm + 1)
    im = [0.0] * (max_harm + 1)
    inv = 2.0 / N
    for k in range(1, max_harm + 1):
        r = 0.0
        m = 0.0
        w = two_pi_n * k
        for n in range(N):
            ang = w * n
            r += seg[n] * math.cos(ang)
            m -= seg[n] * math.sin(ang)
        re[k] = r * inv
        im[k] = m * inv
    # Guarantee fundamental H1 stays strictly dominant over every upper harmonic
    h1_mag = math.hypot(re[1], im[1])
    if h1_mag > 1e-6:
        cap = h1_mag * 0.90
        for k in range(2, max_harm + 1):
            mk = math.hypot(re[k], im[k])
            if mk > cap:
                sc = cap / mk
                re[k] *= sc
                im[k] *= sc
    out = [0.0] * N
    for n in range(N):
        s = 0.0
        wn = two_pi_n * n
        for k in range(1, max_harm + 1):
            ang = wn * k
            s += re[k] * math.cos(ang) - im[k] * math.sin(ang)
        out[n] = s
    return out


def synth_ym2151_instrument(rom: bytes, spec_idx: int) -> tuple[bytes, int, int, int, int]:
    """Synthesize a warm, punchy, fundamental-first looped instrument (exact CYCLE_LEN=96)."""
    vp, decay_8_8, sust_vol, max_harm, att_h, sus_h, drive, shimmer, _desc = MELODIC_SPECS[spec_idx]
    v = rom[vp - 0x8000 : vp - 0x8000 + 37]
    # Subtle modulation character derived from the real patch's FB/AR signature
    fb = (v[6] >> 3) & 7
    fb_amt = 0.04 + 0.015 * fb

    attack_len = ATTACK_CYCLES * CYCLE_LEN
    loop_len = LOOP_CYCLES * CYCLE_LEN
    total_len = attack_len + loop_len

    # Slight harmonic phase dispersion so waveforms sound fat & organic instead of sterile saw
    phase_offsets = [0.0, 0.35, -0.22, 0.50, -0.40, 0.18, -0.15, 0.30, -0.25, 0.10]

    vals: list[float] = []
    for n in range(total_len):
        c_pos = n / float(CYCLE_LEN)
        ph = 2.0 * math.pi * (n % CYCLE_LEN) / float(CYCLE_LEN)
        if n < attack_len:
            # Smooth attack-to-sustain timbre sweep (brighter pick/brass/pluck settling warm)
            env = math.exp(-c_pos / 3.8)
            loop_w = 0.0
        else:
            env = 0.0
            loop_w = 2.0 * math.pi * ((n - attack_len) / float(loop_len))

        s = 0.0
        for k in range(1, max_harm + 1):
            a_k = att_h[k - 1]
            s_k = sus_h[k - 1]
            amp = s_k + (a_k - s_k) * env
            if k >= 2 and shimmer > 0.0:
                # Periodic chorus shimmer inside the loop (zero seam discontinuity!)
                amp *= 1.0 + shimmer * math.sin(loop_w + k * 1.1)
            # Mild FM warmth on H1/H2 from real patch feedback strength
            ph_k = k * ph + phase_offsets[(k - 1) % len(phase_offsets)]
            if k == 1:
                ph_k += fb_amt * (0.6 + 0.4 * env) * math.sin(ph)
            s += amp * math.sin(ph_k)

        # Mild asymmetric warm tube/OPM overdrive (pre-DFT so zero aliasing!)
        if spec_idx == 0:
            # Electric guitar: subtle even-harmonic asymmetry for thick rock crunch
            s = math.tanh(drive * (s + 0.08 * s * s))
        else:
            s = math.tanh(drive * s)
        vals.append(s)

    # Band-limit every exact 96-sample cycle (zero DC, zero energy > max_harm, H1 dominant!)
    bl: list[float] = []
    for c_start in range(0, total_len, CYCLE_LEN):
        bl.extend(_bandlimit_cycle(vals[c_start : c_start + CYCLE_LEN], max_harm))
    vals = bl

    # Tiny fade-in from zero at sample 0 + smooth loop-wrap convergence
    for i in range(6):
        vals[i] *= i / 6.0
    end_idx = attack_len + loop_len
    target_val = vals[attack_len]
    for i in range(4):
        w = (i + 1) / 4.0
        vals[end_idx - 4 + i] = vals[end_idx - 4 + i] * (1.0 - w) + target_val * w

    mean = sum(vals) / len(vals)
    vals = [x - mean for x in vals]
    peak = max((abs(x) for x in vals), default=1.0)
    # Peak 96 leaves clean headroom for warm cross-bleed stereo + drums without 8-bit wrap!
    scale = 96.0 / peak
    pcm = bytearray(max(-127, min(127, int(round(x * scale)))) & 0xFF for x in vals)
    return bytes(pcm), attack_len, loop_len, decay_8_8, sust_vol


def synth_fm_drums() -> list[tuple[bytes, int, int, int, int]]:
    """Synthesize a punchy 80s rock arcade drum kit (Kick, Snare, Hi-Hat, Tom)."""
    sr = float(DMA_RATE)
    lfsr = 0xACE1

    def next_noise() -> float:
        nonlocal lfsr
        bit = ((lfsr >> 0) ^ (lfsr >> 2) ^ (lfsr >> 3) ^ (lfsr >> 5)) & 1
        lfsr = (lfsr >> 1) | (bit << 15)
        return ((lfsr & 0xFFFF) / 32768.0) - 1.0

    def pack_drum(vals: list[float], peak_out: int) -> tuple[bytes, int, int, int, int]:
        fade = min(len(vals), int(0.010 * sr))
        for i in range(fade):
            vals[len(vals) - fade + i] *= 1.0 - (i / fade)
        mean = sum(vals) / len(vals)
        vals = [x - mean for x in vals]
        peak = max((abs(x) for x in vals), default=1.0)
        sc = peak_out / peak
        out = bytearray(max(-127, min(127, int(round(x * sc)))) & 0xFF for x in vals)
        if len(out) & 1:
            out.append(0)
        return (bytes(out), len(out), 0, 0, 15)

    # 6: Kick ($de77): deep 195 Hz -> 52 Hz pitch drop + warm 55 Hz thump + crisp beater click
    n_kick = int(0.145 * sr)
    kick: list[float] = []
    ph = 0.0
    for n in range(n_kick):
        t = n / sr
        f = 52.0 + 143.0 * math.exp(-t / 0.016)
        ph += 2.0 * math.pi * f / sr
        body = math.sin(ph + 0.55 * math.exp(-t / 0.010) * math.sin(ph * 1.5)) * math.exp(-t / 0.065)
        sub = 0.35 * math.sin(2.0 * math.pi * 55.0 * t) * math.exp(-t / 0.070)
        click = next_noise() * math.exp(-t / 0.004) * 0.45
        kick.append(math.tanh(1.65 * (body + sub + click)))

    # 7: Snare ($de52): snappy 225 -> 155 Hz shell + bright wire crack (1.2..5.5 kHz)
    n_snare = int(0.155 * sr)
    snare: list[float] = []
    ph = 0.0
    lp1 = 0.0
    prev_n = 0.0
    for n in range(n_snare):
        t = n / sr
        f = 155.0 + 70.0 * math.exp(-t / 0.016)
        ph += 2.0 * math.pi * f / sr
        shell = math.sin(ph + 0.45 * math.sin(ph * 2.0)) * math.exp(-t / 0.026) * 0.72
        wn = next_noise()
        # Band-shape white noise (~1.2..5.5 kHz) so snare cracks cleanly without harsh hiss
        hp = wn - 0.58 * prev_n
        prev_n = wn
        lp1 += 0.78 * (hp - lp1)
        wires = lp1 * math.exp(-t / 0.058) * 1.05
        snap = wn * math.exp(-t / 0.005) * 0.40
        snare.append(math.tanh(1.55 * (shell + wires + snap)))

    # 8: Hi-Hat ($de2d/$dc96/$dab5): metallic FM cymbal partials + crisp high-passed noise
    n_hat = int(0.068 * sr)
    hat: list[float] = []
    prev_n = 0.0
    for n in range(n_hat):
        t = n / sr
        wn = next_noise()
        hp = wn - 0.86 * prev_n
        prev_n = wn
        metal = (
            math.sin(2.0 * math.pi * 2840.0 * t + 1.2 * math.sin(2.0 * math.pi * 4310.0 * t)) * 0.30
            + math.sin(2.0 * math.pi * 3920.0 * t + 0.9 * math.sin(2.0 * math.pi * 5560.0 * t)) * 0.25
            + math.sin(2.0 * math.pi * 5180.0 * t) * 0.20
        )
        hat.append((0.72 * hp + metal) * math.exp(-t / 0.022))

    # 9: Tom ($dde3/$de08): resonant 260 -> 110 Hz FM arcade tom
    n_tom = int(0.145 * sr)
    tom: list[float] = []
    ph = 0.0
    for n in range(n_tom):
        t = n / sr
        f = 110.0 + 150.0 * math.exp(-t / 0.026)
        ph += 2.0 * math.pi * f / sr
        body = math.sin(ph + 0.60 * math.exp(-t / 0.022) * math.sin(ph * 1.414)) * math.exp(-t / 0.058)
        hit = next_noise() * math.exp(-t / 0.005) * 0.35
        tom.append(math.tanh(1.40 * (body + hit)))

    return [
        pack_drum(kick, 36),   # 6: Kick
        pack_drum(snare, 38),  # 7: Snare
        pack_drum(hat, 25),    # 8: HiHat
        pack_drum(tom, 32),    # 9: Tom
    ]


def kc_to_midi(kc: int) -> int:
    octv = (kc >> 4) & 7
    nib = kc & 15
    semi = {0: 1, 1: 2, 2: 3, 4: 4, 5: 5, 6: 6, 8: 7, 9: 8, 10: 9, 12: 10, 13: 11, 14: 12}.get(nib, 0)
    return 12 * (octv + 1) + semi


def voice_carrier_octave_shift(rom: bytes, vp: int) -> int:
    """Return semitone shift from minimum active carrier MUL in a 37-byte YM2151 patch."""
    if vp in DRUM_VOICES or vp == 0xDC96:
        return 0
    v = rom[vp - 0x8000 : vp - 0x8000 + 37]
    con = v[6] & 7
    active_muls = []
    for i in OPM_CARRIERS[con]:
        tl = 0x7F - v[17 + i]
        if tl < 40:
            m_raw = v[9 + i] & 15
            m = 0.5 if m_raw == 0 else float(m_raw)
            active_muls.append(m)
    if not active_muls:
        return 0
    min_mul = min(active_muls)
    shift = int(round(12.0 * math.log2(min_mul)))
    return max(-12, min(24, shift))


def expand_arcade_track(rom: bytes, tp: int, init_vp: int) -> tuple[list[tuple], int, int]:
    """Expand 21j-0-1 track bytecode with exact 6809 transpose, wrap/clamp, and MUL octaves.

    Returns (events, loop_event_idx, loop_start_tick).
    """
    kc_tbl = rom[0x09B7:0x0A18]
    p = tp - 0x8000
    end_lim = len(rom)
    raw: list[tuple] = []
    while p < end_lim:
        b = rom[p]
        if b < 0x80:
            raw.append(("n", b, rom[p + 1]))
            p += 2
        elif b == 0x87:
            break
        elif b == 0x84:
            raw.append(("v", struct.unpack(">H", rom[p + 1 : p + 3])[0]))
            p += 3
        elif b in (0x80, 0x81):
            raw.append(("op", b, 0))
            p += 1
        else:
            raw.append(("op", b, rom[p + 1]))
            p += 2

    def map_vol(vr: int) -> int:
        if vr == 0:
            return 0
        v = int(round((vr - 0x70) * 15.0 / 0x80))
        return max(4, min(15, v))

    has_inf = any(t[0] == "op" and t[1] == 0x82 and t[2] == 0 for t in raw)
    target_80 = -1
    if has_inf:
        inf_tok_idx = next(i for i, t in enumerate(raw) if t[0] == "op" and t[1] == 0x82 and t[2] == 0)
        depth = 0
        for i in range(inf_tok_idx - 1, -1, -1):
            t = raw[i]
            if t[0] == "op" and t[1] == 0x82 and t[2] > 0:
                depth += 1
            elif t[0] == "op" and t[1] == 0x80:
                if depth == 0:
                    target_80 = i
                    break
                depth -= 1

    events: list[tuple] = []
    vp = init_vp
    vol_raw = 0xD2
    # Exact 6809 voice_load ($810b..$810e): unsigned byte ch_transpose = rom[vp + 5]
    trans = rom[init_vp - 0x8000 + 5]
    outer_stack: list[int] = []
    inner_stack: list[int] = []
    outer_cnt: dict[int, int] = {}
    inner_cnt: dict[int, int] = {}
    loop_event_idx = -1
    loop_start_tick = -1
    cur_tick = 0
    tok_i = 0
    guard = 0

    while tok_i < len(raw) and guard < 30000:
        guard += 1
        tok = raw[tok_i]
        if tok_i == target_80 and loop_event_idx < 0:
            loop_event_idx = len(events)
            loop_start_tick = cur_tick
        kind = tok[0]
        if kind == "n":
            pitch, dur = tok[1], tok[2]
            if dur > 0:
                if pitch == 0:
                    events.append(("rest", dur))
                else:
                    # Exact 6809 note lookup ($845d..$846e): carry wrap & clamp at $5f
                    s = pitch + trans
                    if s >= 256:
                        nidx = s & 0xFF
                        if nidx >= 0x5F:
                            nidx = 1
                    else:
                        nidx = min(0x5F, s)
                    midi = kc_to_midi(kc_tbl[nidx])
                    if vp not in DRUM_VOICES:
                        midi += voice_carrier_octave_shift(rom, vp)
                        # Fold ultra-high MUL-shifted notes down by octaves to stay alias-free at 12.5 kHz
                        while midi > 84:
                            midi -= 12
                        midi = max(30, midi)
                    inst = VOICE_TO_INST.get(vp, 2)
                    events.append(("note", midi, dur, inst, map_vol(vol_raw), vp))
                cur_tick += dur
            tok_i += 1
        elif kind == "v":
            vp = tok[1]
            trans = rom[vp - 0x8000 + 5]
            tok_i += 1
        elif tok[1] == 0x80:
            outer_stack.append(tok_i)
            tok_i += 1
        elif tok[1] == 0x81:
            inner_stack.append(tok_i)
            tok_i += 1
        elif tok[1] == 0x82:
            if tok[2] == 0:
                break
            start = outer_stack.pop() if outer_stack else 0
            rem = outer_cnt.get(tok_i, tok[2] - 1)
            if rem > 0:
                outer_cnt[tok_i] = rem - 1
                outer_stack.append(start)
                tok_i = start + 1
            else:
                outer_cnt.pop(tok_i, None)
                tok_i += 1
        elif tok[1] == 0x83:
            start = inner_stack.pop() if inner_stack else 0
            rem = inner_cnt.get(tok_i, tok[2] - 1)
            if rem > 0:
                inner_cnt[tok_i] = rem - 1
                inner_stack.append(start)
                tok_i = start + 1
            else:
                inner_cnt.pop(tok_i, None)
                tok_i += 1
        elif tok[1] == 0x85:
            vol_raw = tok[2]
            tok_i += 1
        elif tok[1] == 0x86:
            # Exact 6809 ($853a..$8545): cumulative unsigned 8-bit add
            trans = (trans + tok[2]) & 0xFF
            tok_i += 1
        else:
            tok_i += 1

    return events, loop_event_idx, loop_start_tick


def events_total_ticks(events: list[tuple]) -> int:
    return sum(e[1] if e[0] == "rest" else e[2] for e in events)


def _events_to_spans(events: list[tuple], target_ticks: int) -> list[tuple[int, int, tuple]]:
    t = 0
    spans: list[tuple[int, int, tuple]] = []
    for e in events:
        dur = e[1] if e[0] == "rest" else e[2]
        if dur <= 0 or t >= target_ticks:
            continue
        t1 = min(target_ticks, t + dur)
        if e[0] == "note":
            spans.append((t, t1, e))
        t = t1
    return spans


def overlay_events(
    primary: list[tuple],
    secondary: list[tuple],
    loop_start_tick: int,
    target_ticks: int,
) -> tuple[list[tuple], int]:
    """Keep every note of primary and fill rest gaps with non-overlapping secondary notes.

    Splits cleanly at loop_start_tick so the returned loop_event_idx is exact.
    """
    p_spans = _events_to_spans(primary, target_ticks)
    s_spans = _events_to_spans(secondary, target_ticks)

    chosen: list[tuple[int, int, tuple]] = list(p_spans)
    # Build free intervals between primary notes in [0, target_ticks)
    free: list[tuple[int, int]] = []
    cur = 0
    for a, b, _ in p_spans:
        if a > cur:
            free.append((cur, a))
        cur = max(cur, b)
    if cur < target_ticks:
        free.append((cur, target_ticks))

    # Fill free intervals with secondary note segments
    fi = 0
    for sa, sb, se in s_spans:
        while fi < len(free) and free[fi][1] <= sa:
            fi += 1
        j = fi
        while j < len(free) and free[j][0] < sb:
            lo = max(sa, free[j][0])
            hi = min(sb, free[j][1])
            if hi > lo:
                chosen.append((lo, hi, se))
            j += 1

    chosen.sort(key=lambda x: x[0])

    # Emit flat event list, splitting at loop_start_tick if needed
    ls = max(0, min(target_ticks, loop_start_tick))
    out: list[tuple] = []
    loop_ev_idx = 0

    def emit_rest(t0: int, t1: int) -> None:
        nonlocal loop_ev_idx
        if t1 <= t0:
            return
        if t0 < ls < t1:
            out.append(("rest", ls - t0))
            loop_ev_idx = len(out)
            out.append(("rest", t1 - ls))
        else:
            if t0 == ls:
                loop_ev_idx = len(out)
            out.append(("rest", t1 - t0))

    def emit_note(t0: int, t1: int, e: tuple) -> None:
        nonlocal loop_ev_idx
        if t1 <= t0:
            return
        _, midi, _dur, inst, vol, vp = e
        if t0 < ls < t1:
            out.append(("note", midi, ls - t0, inst, vol, vp))
            loop_ev_idx = len(out)
            out.append(("note", midi, t1 - ls, inst, vol, vp))
        else:
            if t0 == ls:
                loop_ev_idx = len(out)
            out.append(("note", midi, t1 - t0, inst, vol, vp))

    cur = 0
    for a, b, e in chosen:
        if a > cur:
            emit_rest(cur, a)
        emit_note(a, b, e)
        cur = b
    if cur < target_ticks:
        emit_rest(cur, target_ticks)
    if ls == target_ticks:
        loop_ev_idx = 0
    return out, loop_ev_idx


def _drum_voice_to_inst(vp: int, midi: int) -> int | None:
    if vp == 0xDE77:
        return 6  # Kick
    if vp == 0xDE52:
        return 7  # Snare
    if vp in (0xDDE3, 0xDE08):
        return 9 if midi <= 55 else 7  # Tom / Snare-rim
    if vp in (0xDE2D, 0xDAB5):
        return 8  # Hi-Hat / metallic percussion
    return None


def merge_drum_events(
    drum_tracks: list[tuple[list[tuple], int, int]],
    song_loop_start: int,
    target_ticks: int,
) -> tuple[list[tuple], int]:
    """Merge arcade drum tracks onto monophonic Ch 4 (Kick=6 > Snare=7 > Tom=9 > HiHat=8).

    Supports:
      - Independent short loop phase-lock (e.g. cmd $09: c5=96..192, c6=96..288 -> 288t loop!)
      - Tiling short drum loops across the full song length (e.g. cmd $0a, cmd $0d).
    """
    if not drum_tracks:
        return ([("rest", max(1, target_ticks))], 0)

    # Gather track metadata and raw hits (ignoring non-drum intro siren voices like $dd2a/$dc71)
    parsed = []
    for evs, _lidx, ls_tick in drum_tracks:
        t = 0
        raw_hits: list[tuple[int, int]] = []
        for e in evs:
            if e[0] == "rest":
                t += e[1]
            else:
                _, midi, dur, _, _, vp = e
                di = _drum_voice_to_inst(vp, midi)
                if di is not None:
                    raw_hits.append((t, di))
                t += dur
        loop_len = (t - ls_tick) if (ls_tick >= 0 and t > ls_tick) else 0
        parsed.append((raw_hits, t, ls_tick, loop_len))

    # Decide merge horizon: compact independent loop if all drum tracks share song_loop_start
    # and have short loops whose LCM <= 384 and divides (target_ticks - song_loop_start)
    song_loop_len = max(0, target_ticks - song_loop_start)
    can_independent = (
        song_loop_start >= 0
        and song_loop_len > 0
        and all(
            t_end < target_ticks and ls == song_loop_start and 0 < ll <= 384
            for _, t_end, ls, ll in parsed
        )
    )
    if can_independent:
        lcm_len = 1
        for _, _, _, ll in parsed:
            lcm_len = math.lcm(lcm_len, ll)
        if lcm_len <= 384 and song_loop_len % lcm_len == 0:
            merge_len = song_loop_start + lcm_len
            merge_loop_start = song_loop_start
        else:
            merge_len = target_ticks
            merge_loop_start = max(0, song_loop_start)
    else:
        merge_len = target_ticks
        merge_loop_start = max(0, song_loop_start)

    prio = {6: 4, 7: 3, 9: 2, 8: 1}
    hits: dict[int, int] = {}
    for raw_hits, t_end, ls_tick, loop_len in parsed:
        # Original pass
        for tick, di in raw_hits:
            if tick < merge_len:
                prev = hits.get(tick)
                if prev is None or prio[di] > prio[prev]:
                    hits[tick] = di
        # Tile looping region if shorter than merge_len
        if t_end < merge_len and loop_len > 0:
            loop_hits = [(tk - ls_tick, di) for tk, di in raw_hits if tk >= ls_tick]
            if loop_hits:
                base = t_end
                while base < merge_len:
                    for rel_tk, di in loop_hits:
                        tk = base + rel_tk
                        if tk >= merge_len:
                            break
                        prev = hits.get(tk)
                        if prev is None or prio[di] > prio[prev]:
                            hits[tk] = di
                    base += loop_len

    if not hits:
        return ([("rest", max(1, merge_len))], 0)
    times = sorted(k for k in hits if k < merge_len)
    if not times:
        return ([("rest", max(1, merge_len))], 0)

    out: list[tuple] = []
    cur = 0
    loop_ev_idx = 0
    for idx_k, k in enumerate(times):
        if k > cur:
            if cur <= merge_loop_start < k:
                if merge_loop_start > cur:
                    out.append(("rest", merge_loop_start - cur))
                loop_ev_idx = len(out)
                out.append(("rest", k - merge_loop_start))
            else:
                out.append(("rest", k - cur))
        if k == merge_loop_start:
            loop_ev_idx = len(out)
        nxt = times[idx_k + 1] if idx_k + 1 < len(times) else merge_len
        out.append(("note", 48, nxt - k, hits[k], 15, 0))
        cur = nxt
    return out, loop_ev_idx


def encode_track_bytecode(
    events: list[tuple],
    loop_idx: int,
    is_loop: bool,
    vol_scale: float = 1.0,
    is_drum: bool = False,
    articulate: bool = False,
) -> bytes:
    """Encode flat events into compact 68000 track bytecode.

    Only inserts a crisp 1-tick micro-rest before a REPEATED same-pitch note when
    articulate=True, keeping bass/harmony lines full and non-choppy!
    """
    buf = bytearray()
    cur_inst = -1
    cur_vol = -1

    def emit_dur(cmd: int, dur: int) -> None:
        while dur > 0:
            chunk = min(255, dur)
            buf.append(cmd)
            buf.append(chunk)
            dur -= chunk

    loop_emitted = False
    n_ev = len(events)
    for i, e in enumerate(events):
        if is_loop and not loop_emitted and (i == loop_idx or (loop_idx < 0 and i == 0)):
            buf.append(0x80)
            loop_emitted = True
        if e[0] == "rest":
            emit_dur(0x00, e[1])
        else:
            _, midi, dur, inst, vol, _ = e
            if inst != cur_inst:
                buf.append(0x81)
                buf.append(inst)
                cur_inst = inst
            v = 15 if is_drum else max(3, min(15, int(round(vol * vol_scale))))
            if v != cur_vol:
                buf.append(0x82)
                buf.append(v)
                cur_vol = v
            if is_drum:
                emit_dur(24, dur)
            else:
                note = max(1, min(95, midi - 24))
                gap = 0
                if (
                    articulate
                    and dur >= 6
                    and (i + 1 < n_ev)
                    and events[i + 1][0] == "note"
                    and events[i + 1][1] == midi
                ):
                    gap = 1
                emit_dur(note, dur - gap)
                if gap > 0:
                    emit_dur(0x00, gap)
    if is_loop:
        if not loop_emitted:
            buf.insert(0, 0x80)
        buf.append(0x83)
    else:
        buf.append(0x84)
    return bytes(buf)


def build_pitch_table() -> list[int]:
    """96-entry 16.16 fixed-point step table for note_idx 0..95 (midi = idx + 24)."""
    tbl = []
    for idx in range(96):
        midi = idx + 24
        freq = 440.0 * (2.0 ** ((midi - 69) / 12.0))
        step = freq * CYCLE_LEN / float(DMA_RATE)
        tbl.append(max(1, int(round(step * 65536.0))))
    return tbl


def build_arcade_audio(zip_path: Path = MAME_ZIP, work_dir: Path = WORK_DIR) -> tuple[bytes, bytes, dict]:
    assert zip_path.is_file(), f"Missing MAME ROM zip: {zip_path}"
    zf = zipfile.ZipFile(zip_path)
    rom = zf.read("21j-0-1")
    adp1 = zf.read("21j-6")
    adp2 = zf.read("21j-7")

    # Decode all 27 ADPCM samples for ARC_SFX.BIN
    adpcm_raw: list[list[int]] = []
    for i in range(27):
        off = 0x0966 + i * 3
        fl, st, en = rom[off], rom[off + 1], rom[off + 2]
        src = adp1 if (fl & 1) else adp2
        adpcm_raw.append(decode_msm5205(src[((st & 0xFE) << 8) : ((en & 0xFE) << 8)]))

    # Build 10 instruments (0..5 fundamental-first warm melodic, 6..9 punchy rock drum kit)
    insts: list[tuple[bytes, int, int, int, int]] = [
        synth_ym2151_instrument(rom, k) for k in range(len(MELODIC_SPECS))
    ]
    insts.extend(synth_fm_drums())

    # Compile 8 songs (5 tracks: Ch0=Lead, Ch1=Bass, Ch2=HarmA L+50%R, Ch3=HarmB R+50%L, Ch4=Drums)
    song_ptrs = [struct.unpack(">H", rom[0x1002 + i * 2 : 0x1004 + i * 2])[0] for i in range(18)]
    compiled_songs: list[tuple[int, list[bytes], str, tuple[int, bool]]] = []
    inst_max_midi: dict[int, int] = {}
    seen_compile: set[tuple[int, bool]] = set()

    for s_idx, is_loop, desc in SONG_DEFS:
        key = (s_idx, is_loop)
        sp = song_ptrs[s_idx]
        off = sp - 0x8000
        nch = rom[off] & 0x7F
        tempo = rom[off + 1]
        # Exact YM2151 Timer A (TA=968) FIRQ tempo from 21j-0-1 $8837..$883d & $8885..$88b5
        ms_per_tick = 64.0 * (1024 - 968) / 3579545.0 * (256 - tempo) * 1000.0
        speed_8_8 = max(1, min(0xFFFF, int(round(256.0 * 10.0 / ms_per_tick))))

        if key in seen_compile:
            compiled_songs.append((speed_8_8, [], desc, key))
            continue
        seen_compile.add(key)

        raw_tracks: dict[int, tuple[list[tuple], int, int]] = {}
        mel_chs = []
        drum_chs = []
        for c in range(nch):
            tp, vp = struct.unpack(">HH", rom[off + 2 + c * 4 : off + 6 + c * 4])
            evs, lidx, ls_tick = expand_arcade_track(rom, tp, vp)
            raw_tracks[c] = (evs, lidx, ls_tick)
            notes = [e for e in evs if e[0] == "note"]
            drum_note_cnt = sum(1 for e in notes if e[5] in DRUM_VOICES)
            if notes and (drum_note_cnt / len(notes)) >= 0.5:
                drum_chs.append((evs, lidx, ls_tick))
            elif notes:
                mel_evs = [
                    ("rest", e[2]) if (e[0] == "note" and e[5] in DRUM_VOICES) else e
                    for e in evs
                ]
                mel_notes = [e for e in mel_evs if e[0] == "note"]
                if not mel_notes:
                    continue
                med = sorted(e[1] for e in mel_notes)[len(mel_notes) // 2]
                mel_chs.append((c, len(mel_notes), med, mel_evs, lidx, ls_tick))

        if not mel_chs:
            continue

        # Target song length & loop start from primary full-length tracks
        target_ticks = max(events_total_ticks(t[3]) for t in mel_chs)
        song_loop_start = next((t[5] for t in mel_chs if t[5] >= 0), 0) if is_loop else 0

        def _trk(ci: int) -> tuple[list[tuple], int]:
            evs_c, lidx_c, _ls_c = raw_tracks[ci]
            clean = [("rest", e[2]) if (e[0] == "note" and e[5] in DRUM_VOICES) else e for e in evs_c]
            return clean, lidx_c

        # Explicit lossless per-song channel routing (zero dropped melodies/chords!)
        vs_lead, vs_bass, vs_h1, vs_h2 = 1.15, 0.76, 0.78, 0.78
        if s_idx == 8:
            # cmd $09 (Title - Slums / BAR1.DD): c1 lead, c4 bass, c2 chord A, c3 chord B + c0 $dcbb solo!
            c0_evs, _, _ = raw_tracks[0]
            c0_solo = [("rest", e[2]) if (e[0] == "note" and e[5] == 0xDD99) else e for e in c0_evs]
            ch0_evs, ch0_li = _trk(1)
            ch1_evs, ch1_li = _trk(4)
            ch2_evs, ch2_li = _trk(2)
            ch3_evs, ch3_li = overlay_events(_trk(3)[0], c0_solo, song_loop_start, target_ticks)
            vs_lead, vs_bass, vs_h1, vs_h2 = 1.15, 0.78, 0.86, 0.86
        elif s_idx == 0:
            # cmd $01 (Mission 1 - Double Dragon Main Theme): c0 lead, c1 bass, c2 harm, c3+c4 harm
            ch0_evs, ch0_li = _trk(0)
            ch1_evs, ch1_li = _trk(1)
            ch2_evs, ch2_li = _trk(2)
            ch3_evs, ch3_li = overlay_events(_trk(3)[0], _trk(4)[0], song_loop_start, target_ticks)
        elif s_idx == 6:
            # cmd $07 (Mission 2 - Industrial Area): c1 lead, c0 bass, c2 harm, c3+c4 siren/lead
            ch0_evs, ch0_li = _trk(1)
            ch1_evs, ch1_li = _trk(0)
            ch2_evs, ch2_li = _trk(2)
            ch3_evs, ch3_li = overlay_events(_trk(3)[0], _trk(4)[0], song_loop_start, target_ticks)
        elif s_idx == 9:
            # cmd $0a (Mission 3 - The Woods): c1+c3 high strings/bells/horns, c4 bass, c0 & c2 strings/bells
            ch0_evs, ch0_li = overlay_events(_trk(1)[0], _trk(3)[0], song_loop_start, target_ticks)
            ch1_evs, ch1_li = _trk(4)
            ch2_evs, ch2_li = _trk(0)
            ch3_evs, ch3_li = _trk(2)
        elif s_idx == 12:
            # cmd $0d (Mission 5 - Enemy Headquarters): c0 lead, c4 bass, c1 counter, c2+c3 guitar/harm
            ch0_evs, ch0_li = _trk(0)
            ch1_evs, ch1_li = _trk(4)
            ch2_evs, ch2_li = _trk(1)
            ch3_evs, ch3_li = overlay_events(_trk(2)[0], _trk(3)[0], song_loop_start, target_ticks)
        elif s_idx == 11:
            # cmd $0c (Mission Complete): c3+c2 top, c4 bass, c2 mid, c1+c0 lower chord, no drums
            ch0_evs, ch0_li = overlay_events(_trk(3)[0], _trk(2)[0], 0, target_ticks)
            ch1_evs, ch1_li = _trk(4)
            ch2_evs, ch2_li = _trk(2)
            ch3_evs, ch3_li = overlay_events(_trk(1)[0], _trk(0)[0], 0, target_ticks)
            vs_lead, vs_bass, vs_h1, vs_h2 = 1.00, 0.85, 0.85, 0.85
        elif s_idx == 10:
            # cmd $0b (After the Battle): c0 lead, c1 bass, c2 harm A, c3 harm B, c5+c6 drums
            ch0_evs, ch0_li = _trk(0)
            ch1_evs, ch1_li = _trk(1)
            ch2_evs, ch2_li = _trk(2)
            ch3_evs, ch3_li = _trk(3)
        else:
            by_pitch = sorted(mel_chs, key=lambda x: (x[2], -x[1]))
            bass = by_pitch[0] if len(by_pitch) >= 2 else None
            rem = [m for m in mel_chs if m is not bass]
            ch0_cand = [m for m in rem if m[0] == 0]
            lead = ch0_cand[0] if ch0_cand else max(rem, key=lambda x: x[1])
            rem2 = sorted([m for m in rem if m is not lead], key=lambda x: -x[1])
            ch0_evs, ch0_li = lead[3], lead[4]
            ch1_evs, ch1_li = (bass[3], bass[4]) if bass else ([], -1)
            ch2_evs, ch2_li = (rem2[0][3], rem2[0][4]) if len(rem2) >= 1 else ([], -1)
            ch3_evs, ch3_li = (rem2[1][3], rem2[1][4]) if len(rem2) >= 2 else ([], -1)

        for evlist in (ch0_evs, ch1_evs, ch2_evs, ch3_evs):
            for e in evlist:
                if e[0] == "note":
                    inst_max_midi[e[3]] = max(inst_max_midi.get(e[3], 0), e[1])

        ch0_bc = encode_track_bytecode(ch0_evs, ch0_li, is_loop, vol_scale=vs_lead, articulate=False) if ch0_evs else b"\x84"
        ch1_bc = encode_track_bytecode(ch1_evs, ch1_li, is_loop, vol_scale=vs_bass, articulate=True) if ch1_evs else b"\x84"
        ch2_bc = encode_track_bytecode(ch2_evs, ch2_li, is_loop, vol_scale=vs_h1, articulate=True) if ch2_evs else b"\x84"
        ch3_bc = encode_track_bytecode(ch3_evs, ch3_li, is_loop, vol_scale=vs_h2, articulate=True) if ch3_evs else b"\x84"
        if is_loop and drum_chs:
            d_evs, d_lidx = merge_drum_events(drum_chs, song_loop_start, target_ticks)
            ch4_bc = encode_track_bytecode(d_evs, d_lidx, is_loop, is_drum=True)
        else:
            ch4_bc = b"\x84"
        compiled_songs.append((speed_8_8, [ch0_bc, ch1_bc, ch2_bc, ch3_bc, ch4_bc], desc, key))

    # --- Pack ARC_MUS.BIN ---
    hdr_sz = 20
    inst_tbl_off = hdr_sz
    song_tbl_off = inst_tbl_off + len(insts) * 20
    step_tbl_off = song_tbl_off + len(compiled_songs) * 24
    data_start = step_tbl_off + 96 * 4

    mus = bytearray(data_start)
    for i, st in enumerate(build_pitch_table()):
        struct.pack_into(">I", mus, step_tbl_off + i * 4, st)

    for i, (pcm, loop_off, loop_len, decay_8_8, sust_vol) in enumerate(insts):
        if len(mus) & 1:
            mus.append(0)
        soff = len(mus)
        mus.extend(pcm)
        struct.pack_into(
            ">IIIIHH",
            mus,
            inst_tbl_off + i * 20,
            soff,
            len(pcm),
            soff + loop_off,
            loop_len,
            decay_8_8,
            sust_vol,
        )

    song_bytes_total = 0
    song_sizes = []
    key_to_offs: dict[tuple[int, bool], list[int]] = {}
    for i, (speed, chs, desc, key) in enumerate(compiled_songs):
        if key in key_to_offs:
            offs = key_to_offs[key]
            song_sizes.append((desc, 0))
        else:
            offs = []
            s_sz = 0
            for bc in chs:
                offs.append(len(mus))
                mus.extend(bc)
                song_bytes_total += len(bc)
                s_sz += len(bc)
            key_to_offs[key] = offs
            song_sizes.append((desc, s_sz))
        struct.pack_into(">HHIIIII", mus, song_tbl_off + i * 24, speed, 0, *offs)

    struct.pack_into(">4sHHIII", mus, 0, b"DDAM", len(insts), len(compiled_songs), inst_tbl_off, song_tbl_off, step_tbl_off)
    assert len(mus) <= MAX_MUS_BYTES, f"ARC_MUS.BIN too large: {len(mus)} > {MAX_MUS_BYTES}"

    # --- Pack ARC_SFX.BIN ---
    sfx_hdr_sz = 8 + len(SFX_MAP) * 12
    sfx = bytearray(sfx_hdr_sz)
    struct.pack_into(">4sHH", sfx, 0, b"DDSX", len(SFX_MAP), 0)
    dedup: dict[tuple[int, int, int], tuple[int, int]] = {}
    for i, (ddm_addr, aidx, mdur, peak_out, _desc) in enumerate(SFX_MAP):
        key = (aidx, int(round(mdur * 1000)), peak_out)
        if key not in dedup:
            pcm = process_adpcm(adpcm_raw[aidx], mdur, peak_out, SFX_RATE)
            if len(sfx) & 1:
                sfx.append(0)
            dedup[key] = (len(sfx), len(pcm))
            sfx.extend(pcm)
        soff, slen = dedup[key]
        struct.pack_into(">III", sfx, 8 + i * 12, ddm_addr, soff, slen)

    assert len(sfx) <= MAX_SFX_BYTES, f"ARC_SFX.BIN too large: {len(sfx)} > {MAX_SFX_BYTES}"

    work_dir.mkdir(parents=True, exist_ok=True)
    (work_dir / "ARC_MUS.BIN").write_bytes(mus)
    (work_dir / "ARC_SFX.BIN").write_bytes(sfx)
    stats = {
        "arc_mus_bytes": len(mus),
        "arc_sfx_bytes": len(sfx),
        "num_insts": len(insts),
        "num_songs": len(compiled_songs),
        "song_bytecode_bytes": song_bytes_total,
        "song_sizes": song_sizes,
        "inst_max_midi": inst_max_midi,
        "num_sfx_slots": len(SFX_MAP),
        "num_unique_sfx": len(dedup),
    }
    return bytes(mus), bytes(sfx), stats


def _spectral_bands(samples: list[float], sr: float) -> list[float]:
    N = 256
    bands = [(0, 250), (250, 700), (700, 1800), (1800, 3500), (3500, sr / 2.0)]
    sums = [0.0] * len(bands)
    step = max(N, len(samples) // 32)
    cos_t = [[math.cos(2.0 * math.pi * k * n / N) for n in range(N)] for k in range(N // 2)]
    sin_t = [[math.sin(2.0 * math.pi * k * n / N) for n in range(N)] for k in range(N // 2)]
    for start in range(0, max(1, len(samples) - N), step):
        seg = [samples[start + n] * (0.5 - 0.5 * math.cos(2.0 * math.pi * n / N)) for n in range(N)]
        for k in range(1, N // 2):
            freq = k * sr / N
            re = sum(seg[n] * cos_t[k][n] for n in range(N))
            im = sum(seg[n] * sin_t[k][n] for n in range(N))
            p = re * re + im * im
            for bi, (lo, hi) in enumerate(bands):
                if lo <= freq < hi:
                    sums[bi] += p
                    break
    tot = sum(sums) or 1.0
    return [100.0 * s / tot for s in sums]


def render_song_wav(mus: bytes, song_idx: int, duration_s: float, out_wav: Path | None) -> dict:
    """Offline-simulate the exact 6-channel Warm-Stereo 68000 mixer + ADSR envelopes."""
    _, num_insts, _num_songs, inst_off, song_off, step_off = struct.unpack_from(">4sHHIII", mus, 0)
    insts = [struct.unpack_from(">IIIIHH", mus, inst_off + i * 20) for i in range(num_insts)]
    steps = [struct.unpack_from(">I", mus, step_off + i * 4)[0] for i in range(96)]
    sp = struct.unpack_from(">HHIIIII", mus, song_off + song_idx * 24)
    speed = sp[0]
    ch_offs = list(sp[2:7])

    ch = []
    for c in range(5):
        ch.append({
            "pos": ch_offs[c], "loop": ch_offs[c], "rem": 0, "inst": 0, "vol": 12,
            "vol_cur": 12 << 8, "decay": 0, "sust": 12 << 8,
            "active": False, "s_off": 0, "s_len": 0, "l_off": 0, "l_len": 0,
            "p_int": 0, "p_frac": 0, "step": 0x10000,
        })

    n_slots = int(round(duration_s * 100))
    tick_acc = 256  # matches dma_play_song firing first note immediately!
    pcm_lr = bytearray()
    mono_samples: list[float] = []
    peak = 0
    raw_peak = 0
    sq_l = 0.0
    sq_r = 0.0
    ch_sq = [0.0, 0.0, 0.0, 0.0, 0.0]
    active_trk = [mus[o] != 0x84 for o in ch_offs]

    for _ in range(n_slots):
        for c_i in range(4):
            st = ch[c_i]
            if st["active"] and st["vol_cur"] > st["sust"]:
                st["vol_cur"] = max(st["sust"], st["vol_cur"] - st["decay"])

        tick_acc += speed
        while tick_acc >= 256:
            tick_acc -= 256
            for c_i, st in enumerate(ch):
                if st["rem"] > 0:
                    st["rem"] -= 1
                    if st["rem"] > 0:
                        continue
                guard = 0
                while guard < 16:
                    guard += 1
                    b = mus[st["pos"]]
                    st["pos"] += 1
                    if b == 0x80:
                        st["loop"] = st["pos"]
                    elif b == 0x81:
                        st["inst"] = mus[st["pos"]]
                        st["pos"] += 1
                    elif b == 0x82:
                        st["vol"] = mus[st["pos"]]
                        st["pos"] += 1
                    elif b == 0x83:
                        st["pos"] = st["loop"]
                    elif b == 0x84:
                        st["pos"] -= 1
                        st["active"] = False
                        st["rem"] = 255
                        break
                    elif b == 0x00:
                        st["rem"] = mus[st["pos"]]
                        st["pos"] += 1
                        st["active"] = False
                        break
                    else:
                        dur = mus[st["pos"]]
                        st["pos"] += 1
                        st["rem"] = dur
                        soff, slen, loff, llen, decay, sust_v = insts[st["inst"]]
                        st["s_off"], st["s_len"], st["l_off"], st["l_len"] = soff, slen, loff, llen
                        st["p_int"] = 0
                        st["p_frac"] = 0
                        st["step"] = 0x10000 if c_i == 4 else steps[b]
                        st["decay"] = decay
                        st["sust"] = ((sust_v * st["vol"]) >> 4) << 8
                        st["vol_cur"] = st["vol"] << 8
                        st["active"] = True
                        break

        for _s in range(125):
            vals = [0, 0, 0, 0, 0]
            for c_i, st in enumerate(ch):
                if not st["active"]:
                    continue
                idx = st["p_int"]
                while idx >= st["s_len"]:
                    if st["l_len"] > 0:
                        idx -= st["s_len"]
                        st["s_off"] = st["l_off"]
                        st["s_len"] = st["l_len"]
                    else:
                        st["active"] = False
                        break
                if not st["active"]:
                    continue
                st["p_int"] = idx
                raw = mus[st["s_off"] + idx]
                s8 = raw - 256 if raw >= 128 else raw
                if c_i == 4:
                    vals[c_i] = s8
                else:
                    lvl = max(0, min(15, st["vol_cur"] >> 8))
                    vals[c_i] = (s8 * lvl * 3) >> 7
                tot = (st["p_int"] << 16) + st["p_frac"] + st["step"]
                st["p_int"] = tot >> 16
                st["p_frac"] = tot & 0xFFFF
                ch_sq[c_i] += vals[c_i] * vals[c_i]
            # Exact 68000 warm cross-bleed stereo math matching dd_audio.s:
            #   Ch 2 -> 100% L + 50% R, Ch 3 -> 50% L + 100% R
            center = vals[0] + vals[1] + vals[4]
            l_mid = center + vals[2]
            r_mid = center + (vals[2] >> 1)
            l_raw = l_mid + (vals[3] >> 1)
            r_raw = r_mid + vals[3]
            raw_peak = max(raw_peak, abs(center), abs(l_mid), abs(r_mid), abs(l_raw), abs(r_raw))
            l = max(-128, min(127, l_raw))
            r = max(-128, min(127, r_raw))
            peak = max(peak, abs(l), abs(r))
            sq_l += l * l
            sq_r += r * r
            mono_samples.append((l + r) / 256.0)
            if out_wav is not None:
                pcm_lr += struct.pack("<hh", l * 256, r * 256)

    if out_wav is not None:
        with wave.open(str(out_wav), "wb") as wf:
            wf.setnchannels(2)
            wf.setsampwidth(2)
            wf.setframerate(DMA_RATE)
            wf.writeframes(pcm_lr)
    n_smp = max(1, n_slots * 125)
    rms_l = math.sqrt(sq_l / n_smp)
    rms_r = math.sqrt(sq_r / n_smp)
    ch_rms = [math.sqrt(x / n_smp) for x in ch_sq]
    bands = _spectral_bands(mono_samples, float(DMA_RATE))
    return {
        "peak": peak,
        "raw_peak": raw_peak,
        "rms_l": rms_l,
        "rms_r": rms_r,
        "ch_rms": ch_rms,
        "active_trk": active_trk,
        "bands": bands,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview", action="store_true", help="Render Title & Mission 1 preview WAVs + diagnostics")
    ap.add_argument("--extra-previews", action="store_true", help="Also render M2/M3/M5/MC/End WAVs to /tmp")
    args = ap.parse_args()
    mus, sfx, stats = build_arcade_audio()
    print(
        f"ARC_MUS.BIN={stats['arc_mus_bytes']} B (/{MAX_MUS_BYTES}), "
        f"ARC_SFX.BIN={stats['arc_sfx_bytes']} B (/{MAX_SFX_BYTES}), "
        f"insts={stats['num_insts']}, songs={stats['num_songs']} "
        f"(bytecode={stats['song_bytecode_bytes']} B), "
        f"sfx={stats['num_sfx_slots']} slots ({stats['num_unique_sfx']} unique)"
    )
    print("  Bytecode sizes:", ", ".join(f"{d.split(' - ')[0]}={sz}B" for d, sz in stats["song_sizes"]))
    print("  Inst max MIDI (top Hz / max_harm*Hz):")
    for k in sorted(stats["inst_max_midi"]):
        mm = stats["inst_max_midi"][k]
        hz = 440.0 * (2.0 ** ((mm - 69) / 12.0))
        mh = MELODIC_SPECS[k][3]
        print(f"    inst[{k}] {MELODIC_SPECS[k][8]:28s}: max_midi={mm} ({hz:6.1f} Hz) x {mh} = {mh*hz:6.1f} Hz")

    if args.preview:
        for s_idx, fname, label, dur_s, win_a in [
            (5, "preview_title.wav", "Title", 36.0, 1.5),
            (0, "preview_m1.wav", "Mission 1", 28.0, 10.0),
        ]:
            wav_path = WORK_DIR / fname
            info = render_song_wav(mus, s_idx, dur_s, wav_path)
            with wave.open(str(wav_path), "rb") as wf:
                sr = wf.getframerate()
                nf = wf.getnframes()
                raw = struct.unpack(f"<{nf * 2}h", wf.readframes(nf))
            mono = [(raw[i] + raw[i + 1]) / 65536.0 for i in range(0, len(raw), 2)]
            b = _spectral_bands(mono[int(win_a * sr) :], float(sr))
            ratio = info["rms_l"] / max(0.01, info["rms_r"])
            print(
                f"  {label:9s} -> {wav_path.name} ({dur_s:.0f}s): raw_peak={info['raw_peak']:3d} "
                f"rms=({info['rms_l']:.2f},{info['rms_r']:.2f}) L/R={ratio:.2f} | "
                f"<250={b[0]:.1f}% 250-700={b[1]:.1f}% 700-1.8k={b[2]:.1f}% 1.8-3.5k={b[3]:.1f}% >3.5k={b[4]:.1f}%"
            )
        max_raw = 0
        bad_ch = []
        bad_lr = []
        for s_idx in range(stats["num_songs"]):
            rom_s_idx, is_lp, desc = SONG_DEFS[s_idx]
            dur = 36.0 if rom_s_idx == 8 else (30.0 if is_lp else 7.0)
            info = render_song_wav(mus, s_idx, dur, None)
            max_raw = max(max_raw, info["raw_peak"])
            ratio = info["rms_l"] / max(0.01, info["rms_r"])
            if not (0.80 <= ratio <= 1.25):
                bad_lr.append((desc, ratio))
            ch_str = " ".join(f"c{c}={info['ch_rms'][c]:.1f}" for c in range(5))
            for c in range(5):
                if info["active_trk"][c] and info["ch_rms"][c] <= 0.5:
                    bad_ch.append((desc, c, info["ch_rms"][c]))
            flag = " [WRAP!]" if info["raw_peak"] > 125 else ""
            print(
                f"  Check [{s_idx}] {desc:36s}: pk={info['raw_peak']:3d}/125 "
                f"L/R={ratio:.2f} rms=({info['rms_l']:.1f},{info['rms_r']:.1f}) | {ch_str}{flag}"
            )
        if args.extra_previews:
            for s_idx, outp, dur in [
                (1, "/tmp/check_m2.wav", 24.0),
                (2, "/tmp/check_m3.wav", 28.0),
                (4, "/tmp/check_m5.wav", 24.0),
                (6, "/tmp/check_mc.wav", 5.0),
                (7, "/tmp/check_end.wav", 24.0),
            ]:
                info = render_song_wav(mus, s_idx, dur, Path(outp))
                print(f"  Extra [{s_idx}] -> {outp} ({dur:.0f}s): raw_peak={info['raw_peak']:3d} rms=({info['rms_l']:.2f},{info['rms_r']:.2f})")
        assert max_raw <= 125, f"Unclamped 8-bit overflow detected: raw_peak={max_raw} > 125"
        assert not bad_lr, f"Stereo L/R imbalance outside 0.80..1.25: {bad_lr}"
        assert not bad_ch, f"Silent active channel(s) detected: {bad_ch}"


if __name__ == "__main__":
    main()
