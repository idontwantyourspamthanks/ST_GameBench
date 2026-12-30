#!/usr/bin/env python3
"""Deterministic Sega Super Hang-On arcade music compiler for 2 MB+ Edition (v2.0).

Reads ONLY:
  - alt/mame/shangon.zip (epr-10649c.88 Z80 ROM + epr-10645.68 / epr-10646.69 SegaPCM)

Outputs:
  - build/arcade_assets/SHOMUS.DAT ('SHAM' bank, <= 81,920 B -> loaded at $1e0000)
  - work/ref/arcade/preview_music/*.wav (with --preview)
"""
from __future__ import annotations

import argparse
import math
import struct
import wave
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ZIP_PATH = ROOT / "alt" / "mame" / "shangon.zip"
OUT_BIN = ROOT / "build" / "arcade_assets" / "SHOMUS.DAT"
OUT_PREV = ROOT / "work" / "ref" / "arcade" / "preview_music"

DMA_RATE = 12517
CYCLE_LEN = 96
ATTACK_CYCLES = 8       # 768 samples
LOOP_CYCLES = 8         # 768 samples -> 1,536 B per FM instrument!
INST_LEN = (ATTACK_CYCLES + LOOP_CYCLES) * CYCLE_LEN  # 1,536 B
MAX_SHOMUS_BYTES = 81920  # $1e0000..$1f3fff (80 KB)

# 6 hardware-friendly amplitude tiers (boot-expanded to $0ce000..$0dffff = 73,728 B)
# Exact match to runtime RT_2MB_EXT tier table [15, 24, 33, 42, 52, 64] / 64.
TIER_SCALES = [15, 24, 33, 42, 52, 64]

# YM2151 Key-Code (oct<<4 | nc) -> semitone offset within octave
KC_SEMI = {0: 1, 1: 2, 2: 3, 4: 4, 5: 5, 6: 6, 8: 7, 9: 8, 10: 9, 12: 10, 13: 11, 14: 12}

# 8 signature 4-op YM2151 instruments extracted directly from epr-10649c.88 ($0ab4):
# (rom_voice_id, base_hz, bright_boost, drive, max_harm, tilt, decay_8_8, sust_tier, name)
# Note: sustain tier is 0..5 (used relative to base_tier at runtime).
INST_SPECS = [
    (7,  261.63, 1.15, 1.65, 6,  1.45, 22, 3, "Outride Synth Lead"),
    (9,  130.81, 1.10, 1.65, 12, 1.25, 48, 1, "Punchy FM Bass"),
    (45, 261.63, 1.20, 1.75, 6,  1.65, 16, 4, "Hard Road Overdrive Lead"),
    (10, 261.63, 1.05, 1.55, 7,  1.30, 28, 3, "Sega Brass / Chord"),
    (39, 261.63, 1.10, 1.55, 6,  1.15, 32, 2, "Sprinter Bright FM Lead"),
    (13, 261.63, 0.90, 1.35, 6,  0.55, 14, 4, "Warm FM Harmony / Pad"),
    (49, 261.63, 1.05, 1.45, 6,  0.90, 34, 2, "Select / Goal FM Pluck"),
    (12, 130.81, 1.10, 1.65, 12, 1.20, 44, 1, "Winning Run Slap Bass"),
]

# Map every used ROM FM voice (7..50) -> one of our 8 authentic instruments (0..7)
VOICE_MAP = {
    7: 0, 8: 0,
    9: 1,
    10: 3, 15: 3,
    11: 4, 16: 4, 18: 4, 20: 4,
    12: 7,
    13: 5, 14: 5, 17: 5, 19: 5, 21: 5, 22: 5,
    25: 1, 26: 1, 27: 5,
    28: 6, 29: 6, 30: 6, 32: 5, 33: 5, 34: 7,
    35: 4, 37: 3, 39: 4, 40: 0, 41: 3,
    42: 7, 43: 7,
    44: 3, 45: 2, 46: 5,
    47: 5, 48: 7, 49: 6, 50: 6,
}

# 8-piece real SegaPCM Drum Kit (from epr-10645.68 / epr-10646.69 @ ~15,625 Hz):
# (drum_idx, rom_voice_id, max_bytes_at_12k, target_peak, fade_out, name)
# Verified drum roles from Z80 rhythm tracks & zero-crossing frequencies:
#   v6 (290 Hz)  = KICK         v3 (1236 Hz) = SNARE
#   v4 (5051 Hz) = CLOSED HAT   v1 (4868 Hz) = CRASH CYMBAL
#   v2 (381 Hz)  = HIGH TOM     v7 (626 Hz)  = MID TOM
#   v8 (229 Hz)  = LOW TOM      v10 (3769Hz) = CHINA / CRASH 2
DRUM_SPECS = [
    (0, 6,  1600, 46, 80,  "KICK"),
    (1, 3,  2400, 44, 120, "SNARE"),
    (2, 4,  1300, 22, 80,  "HIHAT"),
    (3, 1,  3600, 32, 360, "CRASH"),
    (4, 2,  1600, 36, 100, "HIGHTOM"),
    (5, 7,  2100, 38, 120, "MIDTOM"),
    (6, 8,  2200, 38, 120, "LOWTOM"),
    (7, 10, 3200, 30, 320, "CRASH2"),
]

# Map SegaPCM ROM voice -> our drum_idx (0..7)
PCM_VOICE_TO_DRUM = {
    6: 0, 3: 1, 4: 2, 9: 2, 1: 3, 2: 4, 7: 5, 8: 6, 10: 7,
}
# Musical priority when multiple drums strike on the exact same tick (higher wins!)
DRUM_PRIO = {
    1: 70,  # SNARE
    0: 65,  # KICK
    3: 60,  # CRASH
    7: 55,  # CRASH2
    6: 50,  # LOWTOM
    5: 48,  # MIDTOM
    4: 46,  # HIGHTOM
    2: 20,  # HIHAT
}

# 7 songs mapped directly to HANGON.GAM d7 = 1..7 (song_id = d7 - 1):
# (song_id, z80_cmd, looping, fm_picks [lead, bass, harmL, harmR], name, forced_tiers [lead,bass,hL,hR])
# Verified from HANGON.GAM $10264 & Z80 track pitch/note audit.
SONG_DEFS = [
    (0, 0x83, True,  [0, 7, 1, 2], "Select Your Music", (5, 4, 3, 3)),
    (1, 0x9D, True,  [0, 3, 1, 2], "Outride a Crisis",  (5, 5, 3, 3)),
    (2, 0x82, True,  [2, 7, 0, 4], "Sprinter",          (5, 5, 3, 3)),
    (3, 0x96, True,  [0, 3, 4, 5], "Winning Run",       (5, 5, 3, 3)),
    (4, 0x81, True,  [0, 5, 2, 3], "Hard Road",         (5, 5, 3, 3)),
    (5, 0x92, True,  [0, 7, 1, 2], "Name Entry",        (5, 4, 3, 3)),
    (6, 0x9E, False, [0, 5, 1, 2], "Goal Fanfare",      (5, 4, 3, 3)),
]


def kc_to_midi(kc: int) -> int:
    return 12 * (((kc >> 4) & 7) + 1) + KC_SEMI.get(kc & 15, 0)


def decode_opm_25(patch: bytes) -> dict:
    """Decode Sega Z80 25-byte YM2151 patch using verified register order $0904.

    Register order in ROM:
      [0]     = $20 (RL/FB/CON)
      [1..4]  = $60,$70,$68,$78 -> TL for  [M1, M2, C1, C2]
      [5..8]  = $80,$90,$88,$98 -> KS/AR   [M1, M2, C1, C2]
      [9..12] = $40,$50,$48,$58 -> DT1/MUL [M1, M2, C1, C2]
      [13..16]= $a0,$b0,$a8,$b8 -> D1R     [M1, M2, C1, C2]
      [17..20]= $c0,$d0,$c8,$d8 -> DT2/D2R [M1, M2, C1, C2]
      [21..24]= $e0,$f0,$e8,$f8 -> D1L/RR  [M1, M2, C1, C2]
    Reorder to standard OPM operator indices [0=M1, 1=C1, 2=M2, 3=C2].
    """
    reorder = (0, 2, 1, 3)
    return {
        "con": patch[0] & 7,
        "fb": (patch[0] >> 3) & 7,
        "tl": [patch[1 + j] & 0x7F for j in reorder],
        "ar": [patch[5 + j] & 0x1F for j in reorder],
        "mul": [0.5 if (patch[9 + j] & 0x0F) == 0 else float(patch[9 + j] & 0x0F) for j in reorder],
        "dt1": [(patch[9 + j] >> 4) & 7 for j in reorder],
        "d1r": [patch[13 + j] & 0x1F for j in reorder],
        "d2r": [patch[17 + j] & 0x1F for j in reorder],
        "d1l": [(patch[21 + j] >> 4) & 0x0F for j in reorder],
    }


def opm_eval(opm: dict, base_hz: float, sr: float, n_samples: int, bright_boost: float) -> list[float]:
    """Evaluate 4-op YM2151 patch across all 8 CON algorithms (matching double-dragon)."""
    con = opm["con"]
    fb = opm["fb"]
    muls = opm["mul"]
    dt1s = opm["dt1"]
    tls = opm["tl"]
    ars = opm["ar"]
    d1rs = opm["d1r"]
    d2rs = opm["d2r"]
    d1ls = opm["d1l"]

    carrier_set = {
        0: {3}, 1: {3}, 2: {3}, 3: {3},
        4: {1, 3}, 5: {1, 2, 3}, 6: {1, 2, 3}, 7: {0, 1, 2, 3},
    }[con]

    gains = [
        (10.0 ** (-0.75 * tls[i] / 20.0)) * (1.0 if i in carrier_set else bright_boost)
        for i in range(4)
    ]

    def op_env(i: int, t: float) -> float:
        ar, d1r, d2r, d1l = ars[i], d1rs[i], d2rs[i], d1ls[i]
        att_s = 0.0005 if ar >= 28 else max(0.0015, 0.14 * (2.0 ** (-(ar - 8) / 4.0)))
        if t < att_s:
            e = t / att_s
        else:
            dt = t - att_s
            sust = 0.0 if d1l == 15 else 10.0 ** (-3.0 * d1l / 20.0)
            tau1 = 10.0 if d1r == 0 else max(0.008, 1.4 * (2.0 ** (-(d1r - 4) / 3.2)))
            e = sust + (1.0 - sust) * math.exp(-dt / tau1)
            if d2r > 0:
                tau2 = max(0.025, 3.0 * (2.0 ** (-(d2r - 4) / 3.2)))
                e *= math.exp(-dt / tau2)
        return max(e, 0.45 if i in carrier_set else 0.18) * gains[i]

    dt_cents = [0.0, 1.5, 3.0, 4.5, 0.0, -1.5, -3.0, -4.5]
    # Keep exact integer harmonics relative to CYCLE_LEN (gentle DT1 avoids loop click)
    freqs = [base_hz * muls[i] * (2.0 ** (dt_cents[dt1s[i]] / 2400.0)) for i in range(4)]
    mod_scale = 2.4 * math.pi
    fb_scale = 0.0 if fb == 0 else (2.0 ** (fb - 7)) * 1.8 * math.pi
    inc = [2.0 * math.pi * f / sr for f in freqs]

    ph = [0.0, 0.0, 0.0, 0.0]
    fb1 = fb2 = 0.0
    out: list[float] = []
    for n in range(n_samples):
        t = n / sr
        e0, e1, e2, e3 = op_env(0, t), op_env(1, t), op_env(2, t), op_env(3, t)
        m1 = math.sin(ph[0] + fb_scale * 0.5 * (fb1 + fb2)) * e0
        fb2, fb1 = fb1, m1
        if con == 0:
            o1 = math.sin(ph[1] + mod_scale * m1) * e1
            o2 = math.sin(ph[2] + mod_scale * o1) * e2
            s = math.sin(ph[3] + mod_scale * o2) * e3
        elif con == 1:
            o1 = math.sin(ph[1]) * e1
            o2 = math.sin(ph[2] + mod_scale * (m1 + o1)) * e2
            s = math.sin(ph[3] + mod_scale * o2) * e3
        elif con == 2:
            o1 = math.sin(ph[1]) * e1
            o2 = math.sin(ph[2] + mod_scale * o1) * e2
            s = math.sin(ph[3] + mod_scale * (m1 + o2)) * e3
        elif con == 3:
            o1 = math.sin(ph[1] + mod_scale * m1) * e1
            o2 = math.sin(ph[2]) * e2
            s = math.sin(ph[3] + mod_scale * (o1 + o2)) * e3
        elif con == 4:
            o1 = math.sin(ph[1] + mod_scale * m1) * e1
            o2 = math.sin(ph[2]) * e2
            o3 = math.sin(ph[3] + mod_scale * o2) * e3
            s = 0.5 * (o1 + o3)
        elif con == 5:
            o1 = math.sin(ph[1] + mod_scale * m1) * e1
            o2 = math.sin(ph[2] + mod_scale * m1) * e2
            o3 = math.sin(ph[3] + mod_scale * m1) * e3
            s = (o1 + o2 + o3) / 3.0
        elif con == 6:
            o1 = math.sin(ph[1] + mod_scale * m1) * e1
            o2 = math.sin(ph[2]) * e2
            o3 = math.sin(ph[3]) * e3
            s = (o1 + o2 + o3) / 3.0
        else:
            s = 0.25 * (m1 + math.sin(ph[1]) * e1 + math.sin(ph[2]) * e2 + math.sin(ph[3]) * e3)
        out.append(s)
        for k in range(4):
            ph[k] += inc[k]
    return out


def bandlimit_cycle(seg: list[float], max_harm: int, tilt: float) -> list[float]:
    n_len = len(seg)
    two_pi_n = 2.0 * math.pi / n_len
    re = [0.0] * (max_harm + 1)
    im = [0.0] * (max_harm + 1)
    denom = float(max(1, max_harm - 1))
    for k in range(1, max_harm + 1):
        gain = (2.0 / n_len) * (1.0 + tilt * (k - 1) / denom)
        r = m = 0.0
        w = two_pi_n * k
        for n in range(n_len):
            ang = w * n
            r += seg[n] * math.cos(ang)
            m -= seg[n] * math.sin(ang)
        re[k] = r * gain
        im[k] = m * gain
    out = [0.0] * n_len
    for n in range(n_len):
        s = 0.0
        wn = two_pi_n * n
        for k in range(1, max_harm + 1):
            ang = wn * k
            s += re[k] * math.cos(ang) - im[k] * math.sin(ang)
        out[n] = s
    return out


def synth_instrument(z80: bytes, spec: tuple) -> tuple[bytes, int, int]:
    """Synthesize 1,536 B zero-click looped 4-op YM2151 instrument normalized to peak 34."""
    v_id, base_hz, bright_boost, drive, max_harm, tilt, decay_8_8, sust_tier, _name = spec
    p = struct.unpack_from("<H", z80, 0x0AB4 + (v_id - 1) * 2)[0]
    opm = decode_opm_25(z80[p : p + 25])
    sr = base_hz * CYCLE_LEN
    attack_len = ATTACK_CYCLES * CYCLE_LEN
    loop_len = LOOP_CYCLES * CYCLE_LEN
    vals = opm_eval(opm, base_hz, sr, attack_len + loop_len, bright_boost)

    # Mild harmonic richness before strict DFT band-limiting
    for n in range(len(vals)):
        ph = 2.0 * math.pi * n / CYCLE_LEN
        env = math.exp(-n / 360.0) if n < attack_len else 0.0
        s = vals[n] + (0.22 + 0.12 * env) * math.sin(2.0 * ph) + (0.18 + 0.10 * env) * math.sin(3.0 * ph)
        vals[n] = math.tanh(drive * s)

    bl: list[float] = []
    for c_start in range(0, attack_len + loop_len, CYCLE_LEN):
        bl.extend(bandlimit_cycle(vals[c_start : c_start + CYCLE_LEN], max_harm, tilt))
    vals = bl

    # Smooth loop wrap + 8-sample fade-in from zero
    end_idx = attack_len + loop_len
    target = vals[attack_len]
    for i in range(4):
        w = (i + 1) / 4.0
        vals[end_idx - 4 + i] = vals[end_idx - 4 + i] * (1.0 - w) + target * w
    for i in range(8):
        vals[i] *= i / 8.0

    mean = sum(vals) / len(vals)
    vals = [x - mean for x in vals]
    peak = max((abs(x) for x in vals), default=1.0)
    scale = 29.0 / peak
    pcm = bytearray(max(-127, min(127, int(round(x * scale)))) & 0xFF for x in vals)
    assert len(pcm) == INST_LEN
    return bytes(pcm), decay_8_8, sust_tier


def resample_drum(raw_u8: bytes, src_rate: float, max_bytes: int, target_peak: float, fade_out: int) -> bytes:
    n_in = len(raw_u8)
    n_out = min(max_bytes, max(2, int(round(n_in * DMA_RATE / src_rate))))
    n_out &= ~1
    vals = []
    for i in range(n_out):
        pos = i * src_rate / DMA_RATE
        i0 = int(pos)
        if i0 >= n_in - 1:
            v = float(raw_u8[-1])
        else:
            frac = pos - i0
            v = raw_u8[i0] * (1.0 - frac) + raw_u8[i0 + 1] * frac
        vals.append(v - 128.0)
    mean = sum(vals) / len(vals)
    vals = [v - mean for v in vals]
    peak = max(1.0, max(abs(v) for v in vals))
    scale = target_peak / peak
    out = bytearray(n_out)
    for i, v in enumerate(vals):
        sv = v * scale
        if fade_out > 0 and i >= n_out - fade_out:
            sv *= (n_out - 1 - i) / max(1, fade_out)
        out[i] = max(-127, min(127, int(round(sv)))) & 0xFF
    return bytes(out)


def extract_drums(z80: bytes, banks: list[bytes]) -> list[bytes]:
    drums = []
    for _idx, vi, max_b, peak, fo, _name in DRUM_SPECS:
        slo, shi, endh, flg = z80[0x0A0E + (vi - 1) * 4 : 0x0A0E + vi * 4]
        b = (flg >> 4) & 3
        st = (shi << 8) | slo
        en = min(32768, (endh + 1) << 8)
        raw = banks[b][st:en]
        # SegaPCM native drum playback rate ~15,625 Hz ($0a5a delta ~ $80..$84 -> 15.6..16.1 kHz)
        drums.append(resample_drum(raw, 15625.0, max_b, peak, fo))
    return drums


def parse_z80_song(z80: bytes, cmd: int) -> list[dict]:
    """Faithfully decode all tracks of one Super Hang-On Z80 song command."""
    note_tbl = list(z80[0x0944:0x09A4])
    idx = cmd & 0x7F
    bc = struct.unpack_from("<H", z80, 0x06BE + idx * 2)[0]
    ntrk = z80[bc]
    tracks = []
    for t in range(ntrk):
        rec = z80[bc + 1 + t * 9 : bc + 1 + (t + 1) * 9]
        _flg, ch, mul = rec[0], rec[1], rec[2]
        ptr = struct.unpack_from("<H", rec, 3)[0]
        tr = rec[5]
        is_pcm = bool(ch & 0x40)
        pc = ptr
        stack: list[int] = []
        loops = [0] * 8
        slide = False
        tie = False
        cur_v = 0
        cur_pv = 0
        tick = 0
        loop_tick: int | None = None
        seen_jmps: set[tuple[int, int]] = set()
        events: list[tuple[int, int, int, int]] = []  # (tick, dur, note_or_0, voice)
        steps = 0
        while tick < 60000 and steps < 80000:
            if pc >= len(z80):
                raise RuntimeError(f"OOB pc=${pc:04x} cmd=${cmd:02x} trk={t}")
            steps += 1
            b = z80[pc]
            pc += 1
            if b >= 0x80:
                op = b & 0x3F
                if op in (0, 3, 15, 16, 18, 19, 20, 21, 22, 25, 27, 28, 30, 31, 32):
                    pass
                elif op == 1:
                    mul = z80[pc]
                    pc += 1
                elif op == 2:
                    pc += 2 if is_pcm else 1
                elif op in (4, 24, 29):
                    break
                elif op == 5:
                    tie = True
                elif op == 6:
                    pc += 1 if is_pcm else 2
                elif op == 7:
                    pc += 1
                elif op == 8:
                    tgt = struct.unpack_from("<H", z80, pc)[0]
                    stack.append(pc + 2)
                    pc = tgt
                elif op == 9:
                    if not stack:
                        break
                    pc = stack.pop()
                elif op == 10:
                    tgt = struct.unpack_from("<H", z80, pc)[0]
                    if (pc, tgt) in seen_jmps:
                        break
                    seen_jmps.add((pc, tgt))
                    if tgt <= pc and loop_tick is None:
                        loop_tick = tick
                    pc = tgt
                elif op == 11:
                    tr = (tr + z80[pc]) & 0xFF
                    pc += 1
                elif op == 12:
                    li, cnt = z80[pc], z80[pc + 1]
                    tgt = struct.unpack_from("<H", z80, pc + 2)[0]
                    if loops[li & 7] == 0:
                        loops[li & 7] = cnt
                    loops[li & 7] -= 1
                    if loops[li & 7] > 0:
                        pc = tgt
                    else:
                        pc += 4
                elif op == 13:
                    slide = True
                elif op == 14:
                    slide = False
                elif op == 17:
                    cur_v = z80[pc]
                    pc += 1
                elif op == 23:
                    pc += 1
                elif op == 26:
                    cur_pv = z80[pc]
                    pc += 1
                else:
                    raise RuntimeError(f"Unknown Z80 op {op} at ${pc-1:04x} cmd=${cmd:02x} trk={t}")
            else:
                if slide and not is_pcm and b != 0:
                    pc += 1  # portamento target note byte ($0397)
                dur = z80[pc] * mul
                pc += 1
                if dur == 0:
                    continue
                if not is_pcm:
                    if b == 0:
                        events.append((tick, dur, 0, cur_v))
                    else:
                        ni = (b - 1 + tr) & 0xFF
                        midi = kc_to_midi(note_tbl[ni]) if ni < len(note_tbl) else 60
                        # Keep MIDI inside valid range 18..108
                        midi = max(24, min(100, midi))
                        if tie and events and events[-1][2] > 0:
                            pt, pd, pm, pv = events[-1]
                            events[-1] = (pt, pd + dur, pm, pv)
                        else:
                            events.append((tick, dur, midi, cur_v))
                else:
                    if b != 0:
                        events.append((tick, dur, b, cur_pv))
                tie = False
                tick += dur
        tracks.append({
            "trk": t, "is_pcm": is_pcm, "total_ticks": tick,
            "loop_tick": loop_tick, "events": events,
        })
    return tracks


def encode_fm_track(
    events: list[tuple[int, int, int, int]],
    total_len: int,
    base_tier: int,
    tick_div: int = 2,
    looping: bool = True,
    is_bass: bool = False,
) -> bytes:
    """Compile FM events to compact 'SHAM' bytecode (1 tick = tick_div * 8 ms)."""
    out = bytearray()
    out.extend((0x82, base_tier))
    if looping:
        out.append(0x80)
    cur_inst = -1
    cur_t = 0

    def emit_rest(dt_q: int) -> None:
        while dt_q > 0:
            step = min(255, dt_q)
            out.extend((0x00, step))
            dt_q -= step

    def emit_note(midi: int, dt_q: int, inst: int) -> None:
        nonlocal cur_inst
        if inst != cur_inst:
            out.extend((0x81, inst))
            cur_inst = inst
        # Bass instruments live on 130.81 Hz fundamental; step_tbl handles MIDI directly!
        if dt_q <= 255:
            out.extend((midi, dt_q))
        else:
            # Long sustained note: split cleanly (keep first chunk 255, rest of hold as note re-key)
            rem = dt_q
            while rem > 0:
                step = min(255, rem)
                out.extend((midi, step))
                rem -= step

    max_q = max(1, (total_len + tick_div - 1) // tick_div)
    for t0, dur, midi, rom_v in events:
        q0 = t0 // tick_div
        q1 = max(q0 + (1 if dur > 0 else 0), (t0 + dur) // tick_div)
        if q0 >= max_q:
            break
        if q1 > max_q:
            q1 = max_q
        if q0 > cur_t:
            emit_rest(q0 - cur_t)
            cur_t = q0
        if q1 <= cur_t:
            continue
        if midi == 0:
            emit_rest(q1 - cur_t)
        else:
            inst = VOICE_MAP.get(rom_v, 1 if is_bass else 0)
            if is_bass and inst not in (1, 7):
                inst = 1
            emit_note(midi, q1 - cur_t, inst)
        cur_t = q1
    if cur_t < max_q:
        emit_rest(max_q - cur_t)
    out.append(0x83 if looping else 0x84)
    return bytes(out)


def encode_drum_track(
    pcm_tracks: list[dict],
    total_len: int,
    tick_div: int = 2,
    looping: bool = True,
) -> bytes:
    """Merge all SegaPCM drum tracks into single prioritized Ch 4 bytecode stream."""
    max_q = max(1, (total_len + tick_div - 1) // tick_div)
    hits: dict[int, int] = {}  # q_tick -> drum_idx
    for trk in pcm_tracks:
        tlen = trk["total_ticks"]
        evs = trk["events"]
        if not evs or tlen <= 0:
            continue
        # Tile short repeating PCM loops (e.g. Name Entry 192-tick drum pattern)
        if looping and tlen < total_len * 0.5:
            reps = (total_len + tlen - 1) // tlen
        else:
            reps = 1
        for rep in range(reps):
            off = rep * tlen
            for t0, _dur, _note, pv in evs:
                tt = t0 + off
                if tt >= total_len:
                    break
                drum_i = PCM_VOICE_TO_DRUM.get(pv)
                if drum_i is None:
                    continue
                qt = tt // tick_div
                if qt >= max_q:
                    continue
                prev = hits.get(qt)
                if prev is None or DRUM_PRIO[drum_i] > DRUM_PRIO[prev]:
                    hits[qt] = drum_i

    out = bytearray()
    out.extend((0x82, 5))
    if looping:
        out.append(0x80)
    sorted_q = sorted(hits.keys())
    if not sorted_q:
        out.extend((0x00, 255, 0x83 if looping else 0x84))
        return bytes(out)

    cur_q = 0
    for i, qt in enumerate(sorted_q):
        if qt > cur_q:
            rem = qt - cur_q
            while rem > 0:
                st = min(255, rem)
                out.extend((0x00, st))
                rem -= st
            cur_q = qt
        nxt = sorted_q[i + 1] if i + 1 < len(sorted_q) else max_q
        dur = max(1, nxt - qt)
        drum_i = hits[qt]
        # Drum note byte = 1..8 (inst is drum_i 0..7)
        if dur <= 255:
            out.extend((drum_i + 1, dur))
        else:
            out.extend((drum_i + 1, 255))
            rem = dur - 255
            while rem > 0:
                st = min(255, rem)
                out.extend((0x00, st))
                rem -= st
        cur_q = qt + dur
    out.append(0x83 if looping else 0x84)
    return bytes(out)


def build_step_tbl() -> list[int]:
    """128 x u32 16.16 fixed-point phase increments for MIDI 0..127 at 12,517 Hz."""
    tbl = []
    for midi in range(128):
        hz = 440.0 * (2.0 ** ((midi - 69) / 12.0))
        step = hz * CYCLE_LEN / float(DMA_RATE)
        tbl.append(int(round(step * 65536.0)))
    return tbl


def compile_shomus(zip_path: Path = ZIP_PATH, out_path: Path = OUT_BIN, preview: bool = False) -> tuple[bytes, dict]:
    with zipfile.ZipFile(zip_path) as zf:
        z80 = zf.read("epr-10649c.88")
        banks = [zf.read(n) for n in ("epr-10643.66", "epr-10644.67", "epr-10645.68", "epr-10646.69")]

    # 1. Synthesize 8 real 4-op YM2151 instruments
    inst_blobs = []
    inst_meta = []
    for spec in INST_SPECS:
        pcm, dec, sust = synth_instrument(z80, spec)
        inst_blobs.append(pcm)
        inst_meta.append((dec, sust))

    # 2. Extract 8-piece real SegaPCM drum kit
    drum_blobs = extract_drums(z80, banks)

    # 3. Parse & compile all 7 songs (tick_div=2 -> 62.5 Hz grid, speed_88=160 @ 10 ms slot!)
    #    Wait: check exact 10 ms slot rate:
    #      Stereo: 12,517 / 125 = 100.136 slots/sec -> 62.5 / 100.136 = 0.62415 -> 160 / 256 = 0.625 (0.14% exact!)
    #      Mono:   12,517 / 126 =  99.341 slots/sec -> 62.5 /  99.341 = 0.62914 -> 161 / 256 = 0.629!
    #    Check exact tick_div=2 vs tick_div=1 fit against 81,920 B cap!
    tick_div = 2
    speed_88 = int(round((125.0 / tick_div) / 100.0 * 256.0))  # 160 for tick_div=2

    # Build binary layout
    # Header (32 B): 'SHAM', ver.w=1, n_inst.w=8, n_drum.w=8, n_song.w=7, pad.w=0,
    #                inst_tbl_off.l, drum_tbl_off.l, song_tbl_off.l, step_tbl_off.l
    buf = bytearray(32)
    def pad2() -> None:
        if len(buf) & 1:
            buf.append(0)

    # Step table (128 x u32 = 512 B)
    step_tbl = build_step_tbl()
    step_tbl_off = len(buf)
    for st in step_tbl:
        buf.extend(struct.pack(">I", st))

    # Instrument data + table (8 x 12 B)
    inst_offs = []
    for pcm in inst_blobs:
        pad2()
        inst_offs.append(len(buf))
        buf.extend(pcm)
    pad2()
    inst_tbl_off = len(buf)
    for i, off in enumerate(inst_offs):
        dec, sust = inst_meta[i]
        buf.extend(struct.pack(">IHHHH", off, ATTACK_CYCLES * CYCLE_LEN, LOOP_CYCLES * CYCLE_LEN, dec, sust))

    # Drum data + table (8 x 8 B)
    drum_offs = []
    for dpcm in drum_blobs:
        pad2()
        drum_offs.append(len(buf))
        buf.extend(dpcm)
    pad2()
    drum_tbl_off = len(buf)
    for i, off in enumerate(drum_offs):
        buf.extend(struct.pack(">II", off, len(drum_blobs[i])))

    # Song tracks + table (7 x 24 B)
    song_trk_offs: list[list[int]] = []
    song_stats = []
    for sid, cmd, looping, picks, sname, tiers in SONG_DEFS:
        trks = parse_z80_song(z80, cmd)
        fm_trks = {t["trk"]: t for t in trks if not t["is_pcm"]}
        pcm_trks = [t for t in trks if t["is_pcm"]]
        # Use loop body length (up to first backward jump, or max track length for non-looping)
        loop_lens = [t["loop_tick"] for t in trks if t["loop_tick"] and t["loop_tick"] > 200]
        if looping and loop_lens:
            total_len = min(loop_lens)
            # Some songs report slightly longer clean loop bar (e.g. Outride 19536, Sprinter 17920)
            # Prefer PCM loop tick if present because drums stay bar-aligned!
            pcm_loops = [t["loop_tick"] for t in pcm_trks if t["loop_tick"] and t["loop_tick"] > 500]
            if pcm_loops:
                total_len = max(pcm_loops)
        else:
            total_len = max(t["total_ticks"] for t in trks)
        # Note: for Outride/Sprinter/Winning/HardRoad, 1 full loop is 2.4-3.0 min!
        # Keep the FULL loop from tick 0..total_len!
        offs = []
        trk_sizes = []
        for ci in range(4):
            ti = picks[ci]
            is_bass = (ci == 1)
            evs = fm_trks[ti]["events"] if ti in fm_trks else []
            tb = encode_fm_track(evs, total_len, tiers[ci], tick_div=tick_div, looping=looping, is_bass=is_bass)
            pad2()
            offs.append(len(buf))
            buf.extend(tb)
            trk_sizes.append(len(tb))
        db = encode_drum_track(pcm_trks, total_len, tick_div=tick_div, looping=looping)
        pad2()
        offs.append(len(buf))
        buf.extend(db)
        trk_sizes.append(len(db))
        song_trk_offs.append(offs)
        song_stats.append({
            "id": sid, "cmd": f"${cmd:02x}", "name": sname,
            "dur_s": round(total_len * 0.008, 1),
            "bytes": sum(trk_sizes), "trk_sizes": trk_sizes,
            "loop": looping,
        })

    pad2()
    song_tbl_off = len(buf)
    for idx, (sid, _cmd, looping, _picks, _sname, _tiers) in enumerate(SONG_DEFS):
        flags = 1 if looping else 0
        buf.extend(struct.pack(">HH5I", speed_88, flags, *song_trk_offs[idx]))

    struct.pack_into(
        ">4sHHHHHHIIII", buf, 0,
        b"SHAM", 1, len(INST_SPECS), len(DRUM_SPECS), len(SONG_DEFS), 0, 0,
        inst_tbl_off, drum_tbl_off, song_tbl_off, step_tbl_off,
    )

    data = bytes(buf)
    summary = {
        "total_bytes": len(data),
        "inst_bytes": len(INST_SPECS) * INST_LEN,
        "drum_bytes": sum(len(d) for d in drum_blobs),
        "songs": song_stats,
        "tick_div": tick_div,
        "speed_88": speed_88,
    }
    print(f"Built SHOMUS.DAT: {len(data):,d} B / {MAX_SHOMUS_BYTES:,d} B ({(MAX_SHOMUS_BYTES - len(data))/1024:.1f} KB spare)")
    print(f"  FM instruments: {len(INST_SPECS)} x {INST_LEN} B = {summary['inst_bytes']:,d} B")
    print(f"  SegaPCM drums : {len(DRUM_SPECS)} voices = {summary['drum_bytes']:,d} B")
    for s in song_stats:
        print(f"  song[{s['id']}] {s['cmd']} {s['name']:18s}: {s['dur_s']:5.1f}s  {s['bytes']:5,d} B  trks={s['trk_sizes']}")
    assert len(data) <= MAX_SHOMUS_BYTES, f"SHOMUS.DAT overflow: {len(data)} > {MAX_SHOMUS_BYTES}"

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(data)

    if preview:
        render_previews(data, OUT_PREV)
    return data, summary


def render_song_wav(data: bytes, song_id: int, seconds: float = 22.0, stereo: bool = True) -> tuple[bytes, int, int]:
    """Exact bit-accurate simulation of RT_2MB_EXT 6-ch Warm Stereo / 5-ch Mono DMA mixer."""
    _magic, _ver, n_inst, n_drum, n_song, _pad, _pad2, inst_tbl_off, drum_tbl_off, song_tbl_off, step_tbl_off = struct.unpack_from(
        ">4sHHHHHHIIII", data, 0
    )
    steps = list(struct.unpack_from(f">{128}I", data, step_tbl_off))

    # Build 6-tier expanded FM waves identically to 68000 boot expansion!
    inst_tiers: list[list[list[int]]] = []
    inst_env: list[tuple[int, int]] = []
    for i in range(n_inst):
        off, alen, llen, dec, sust = struct.unpack_from(">IHHHH", data, inst_tbl_off + i * 12)
        raw = [struct.unpack("b", data[off + k : off + k + 1])[0] for k in range(alen + llen)]
        tiers = [[(v * sc) >> 6 for v in raw] for sc in TIER_SCALES]
        inst_tiers.append(tiers)
        inst_env.append((dec, sust))

    drums = []
    for i in range(n_drum):
        off, ln = struct.unpack_from(">II", data, drum_tbl_off + i * 8)
        drums.append([struct.unpack("b", data[off + k : off + k + 1])[0] for k in range(ln)])

    speed, _flags, *trks = struct.unpack_from(">HH5I", data, song_tbl_off + song_id * 24)
    ch = []
    for ci in range(5):
        ch.append({
            "ptr": trks[ci], "loop": trks[ci], "rem": 0, "active": False,
            "inst": 0, "base_tier": 5, "vol_cur": 5 << 8, "dec": 0, "sust": 5 << 8,
            "pos_int": 0, "pos_frac": 0, "step_int": 0, "step_frac": 0,
            "samp": [], "alen": 768, "llen": 768, "is_loop": False,
        })

    slot_n = 125 if stereo else 126
    n_slots = int(seconds * DMA_RATE / slot_n)
    tick_acc = 256
    pcm_out = bytearray()
    peak = 0
    for _ in range(n_slots):
        # Envelope ADSR decay per 10 ms slot
        for ci in range(4):
            c = ch[ci]
            if c["active"] and c["vol_cur"] > c["sust"]:
                c["vol_cur"] = max(c["sust"], c["vol_cur"] - c["dec"])
                t_i = max(0, min(5, c["vol_cur"] >> 8))
                c["samp"] = inst_tiers[c["inst"]][t_i]

        tick_acc += speed
        while tick_acc >= 256:
            tick_acc -= 256
            for ci in range(5):
                c = ch[ci]
                if c["rem"] > 0:
                    c["rem"] -= 1
                    if c["rem"] > 0:
                        continue
                for _g in range(16):
                    op = data[c["ptr"]]
                    c["ptr"] += 1
                    if op == 0x80:
                        c["loop"] = c["ptr"]
                    elif op == 0x81:
                        c["inst"] = data[c["ptr"]]
                        c["ptr"] += 1
                    elif op == 0x82:
                        c["base_tier"] = min(5, data[c["ptr"]])
                        c["ptr"] += 1
                    elif op == 0x83:
                        c["ptr"] = c["loop"]
                    elif op == 0x84:
                        c["ptr"] -= 1
                        c["rem"] = 255
                        c["active"] = False
                        break
                    else:
                        dur = data[c["ptr"]]
                        c["ptr"] += 1
                        c["rem"] = dur
                        if op == 0:
                            c["active"] = False
                        else:
                            c["pos_int"] = 0
                            c["pos_frac"] = 0
                            if ci == 4:
                                d_i = op - 1
                                c["samp"] = drums[d_i]
                                c["alen"] = len(drums[d_i])
                                c["llen"] = 0
                                c["is_loop"] = False
                                c["step_int"] = 1
                                c["step_frac"] = 0
                            else:
                                inst_i = c["inst"]
                                bt = c["base_tier"]
                                dec, sust_t = inst_env[inst_i]
                                c["vol_cur"] = bt << 8
                                c["dec"] = dec
                                c["sust"] = min(bt, sust_t) << 8
                                c["samp"] = inst_tiers[inst_i][bt]
                                c["alen"] = ATTACK_CYCLES * CYCLE_LEN
                                c["llen"] = LOOP_CYCLES * CYCLE_LEN
                                c["is_loop"] = True
                                st = steps[op]
                                c["step_int"] = st >> 16
                                c["step_frac"] = st & 0xFFFF
                            c["active"] = True
                        break

        # Mix slot_n samples
        def step_ch(ci: int) -> int:
            c = ch[ci]
            if not c["active"]:
                return 0
            s = c["samp"]
            p = c["pos_int"]
            if p >= len(s):
                if c["is_loop"]:
                    p = c["alen"] + ((p - c["alen"]) % c["llen"])
                    c["pos_int"] = p
                else:
                    c["active"] = False
                    return 0
            v = s[p]
            nf = c["pos_frac"] + c["step_frac"]
            c["pos_frac"] = nf & 0xFFFF
            c["pos_int"] = p + c["step_int"] + (nf >> 16)
            return v

        for _ in range(slot_n):
            cen = step_ch(0) + step_ch(1) + step_ch(4)
            if stereo:
                l = max(-128, min(127, cen + step_ch(2)))
                r = max(-128, min(127, cen + step_ch(3)))
                peak = max(peak, abs(l), abs(r))
                # Write 16-bit PCM WAV for crisp preview inspection
                pcm_out.extend(struct.pack("<hh", l * 256, r * 256))
            else:
                m = max(-128, min(127, cen + step_ch(2)))
                peak = max(peak, abs(m))
                pcm_out.extend(struct.pack("<h", m * 256))
    return bytes(pcm_out), (2 if stereo else 1), peak


def render_previews(data: bytes, out_dir: Path) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    for sid, _cmd, _lp, _pk, sname, _tr in SONG_DEFS:
        slug = sname.lower().replace(" ", "_")
        secs = 14.0 if sid in (0, 5, 6) else 22.0
        pcm, nch, pk = render_song_wav(data, sid, seconds=secs, stereo=True)
        wp = out_dir / f"{sid}_{slug}_stereo.wav"
        with wave.open(str(wp), "wb") as wf:
            wf.setnchannels(nch)
            wf.setsampwidth(2)
            wf.setframerate(DMA_RATE)
            wf.writeframes(pcm)
        print(f"  preview: {wp.name:32s} peak={pk:3d}/127 ({20*math.log10(max(1,pk)/127):.1f} dBFS)")
    # Also export Mono STE preview of Outride a Crisis!
    pcm_m, nch_m, pk_m = render_song_wav(data, 1, seconds=22.0, stereo=False)
    wp_m = out_dir / "1_outride_a_crisis_mono_ste.wav"
    with wave.open(str(wp_m), "wb") as wf:
        wf.setnchannels(nch_m)
        wf.setsampwidth(2)
        wf.setframerate(DMA_RATE)
        wf.writeframes(pcm_m)
    print(f"  preview: {wp_m.name:32s} peak={pk_m:3d}/127 ({20*math.log10(max(1,pk_m)/127):.1f} dBFS)")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview", action="store_true", help="Export WAV previews")
    args = ap.parse_args()
    compile_shomus(preview=args.preview)


if __name__ == "__main__":
    main()
