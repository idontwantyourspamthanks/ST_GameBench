#!/usr/bin/env python3
"""Generate an Atari STE 12,517 Hz 4-channel 8-bit tracker preview WAV from Debussy's
Golliwogg's Cakewalk MIDI and the 3 piano samples in work/music/."""
from __future__ import annotations

import argparse
import math
import re
import struct
import wave
import zipfile
from pathlib import Path

SR = 12517
MUSIC_DIR = Path(__file__).resolve().parent.parent / "work" / "music"
MIDI_PATH = MUSIC_DIR / "19-DEBUSSY, Claude - Golliwog's Cake Walk (Children's Corner) seq-01.mid"
OUT_WAV = MUSIC_DIR / "cakewalk_ste_preview.wav"
SAMPLE_FILES = [
    MUSIC_DIR / "piano-c_C#.wav",
    MUSIC_DIR / "piano-d_D.wav",
    MUSIC_DIR / "piano-g_G#.wav",
]


def detect_midi_note(samples: list[float], sr: int) -> tuple[float, int]:
    """Estimate fundamental pitch via autocorrelation on the steady decay portion."""
    start = min(len(samples) // 4, int(0.05 * sr))
    win = min(len(samples) - start, int(0.18 * sr))
    seg = samples[start:start + win]
    min_lag = max(8, int(sr / 1500.0))
    max_lag = min(win // 2, int(sr / 60.0))
    best_lag = min_lag
    best_r = -1e18
    for lag in range(min_lag, max_lag + 1):
        n = win - lag
        num = sum(seg[i] * seg[i + lag] for i in range(n))
        if num > best_r:
            best_r = num
            best_lag = lag
    # Refine around best_lag and check octave-halving artifact
    f0 = sr / best_lag
    midi = int(round(69.0 + 12.0 * math.log2(f0 / 440.0)))
    return f0, midi


def load_ste_sample(path: Path, max_sec: float = 0.85) -> tuple[str, int, list[int]]:
    with wave.open(str(path), "rb") as w:
        ch = w.getnchannels()
        sw = w.getsampwidth()
        sr = w.getframerate()
        raw = w.readframes(w.getnframes())
    assert sw == 2, f"expected 16-bit WAV: {path}"
    vals = struct.unpack(f"<{len(raw) // 2}h", raw)
    if ch == 2:
        mono = [(vals[i] + vals[i + 1]) / 65536.0 for i in range(0, len(vals), 2)]
    else:
        mono = [v / 32768.0 for v in vals]

    # Trim leading silence
    lead = 0
    while lead < len(mono) - 1 and abs(mono[lead]) < 0.015:
        lead += 1
    mono = mono[lead:]

    f0, midi = detect_midi_note(mono, sr)

    # Downsample to 12,517 Hz with box-filter anti-aliasing
    out_len = min(int(SR * max_sec), int(len(mono) * SR / sr))
    out_len &= ~1
    ratio = sr / SR
    ds = []
    for i in range(out_len):
        a = int(i * ratio)
        b = min(len(mono), max(a + 1, int((i + 1) * ratio)))
        ds.append(sum(mono[a:b]) / (b - a))

    # Normalize & apply 45ms tail fade-out
    peak = max((abs(x) for x in ds), default=1.0)
    scale = 0.92 / peak if peak > 1e-6 else 0.0
    fade_n = min(len(ds), int(0.045 * SR))
    pcm_i8: list[int] = []
    for i, x in enumerate(ds):
        env = 1.0
        if i >= len(ds) - fade_n:
            env = (len(ds) - 1 - i) / max(1, fade_n)
        v = int(round(x * scale * env * 124.0))
        pcm_i8.append(max(-127, min(127, v)))

    note_names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    name = f"{note_names[midi % 12]}{midi // 12 - 1}"
    print(f"  {path.name}: f0={f0:.1f} Hz -> MIDI {midi} ({name}), STE 12.5kHz={len(pcm_i8)} B")
    return name, midi, pcm_i8


def read_vlq(data: bytes, pos: int) -> tuple[int, int]:
    val = 0
    while True:
        b = data[pos]
        pos += 1
        val = (val << 7) | (b & 0x7F)
        if not (b & 0x80):
            return val, pos


def parse_midi(path: Path) -> list[tuple[float, float, int, int]]:
    data = path.read_bytes()
    assert data[:4] == b"MThd"
    hlen = struct.unpack(">I", data[4:8])[0]
    _fmt, ntrks, division = struct.unpack(">HHH", data[8:14])
    pos = 8 + hlen

    raw_events: list[tuple[int, int, tuple]] = []
    for _ in range(ntrks):
        assert data[pos:pos + 4] == b"MTrk"
        tlen = struct.unpack(">I", data[pos + 4:pos + 8])[0]
        end = pos + 8 + tlen
        p = pos + 8
        tick = 0
        running = 0
        while p < end:
            dt, p = read_vlq(data, p)
            tick += dt
            b = data[p]
            if b & 0x80:
                running = b
                p += 1
            st = running
            if st == 0xFF:
                mt = data[p]
                p += 1
                ml, p = read_vlq(data, p)
                payload = data[p:p + ml]
                p += ml
                if mt == 0x51 and ml == 3:
                    tempo = int.from_bytes(payload, "big")
                    raw_events.append((tick, 0, ("tempo", tempo)))
            elif st in (0xF0, 0xF7):
                ml, p = read_vlq(data, p)
                p += ml
            elif (st & 0xF0) in (0xC0, 0xD0):
                p += 1
            else:
                p1, p2 = data[p], data[p + 1]
                p += 2
                cmd = st & 0xF0
                if cmd == 0x90 and p2 > 0:
                    raw_events.append((tick, 2, ("on", p1, p2)))
                elif cmd == 0x80 or (cmd == 0x90 and p2 == 0):
                    raw_events.append((tick, 1, ("off", p1)))
        pos = end

    raw_events.sort(key=lambda e: (e[0], e[1]))
    tempo = 500000  # default 120 BPM
    last_tick = 0
    cur_sec = 0.0
    active: dict[int, tuple[float, int]] = {}
    notes: list[tuple[float, float, int, int]] = []

    for tick, _ord, ev in raw_events:
        if tick > last_tick:
            cur_sec += ((tick - last_tick) / division) * (tempo / 1_000_000.0)
            last_tick = tick
        if ev[0] == "tempo":
            tempo = ev[1]
        elif ev[0] == "on":
            _, note, vel = ev
            if note in active:
                st_s, v_old = active.pop(note)
                notes.append((st_s, max(st_s + 0.04, cur_sec), note, v_old))
            active[note] = (cur_sec, vel)
        elif ev[0] == "off":
            _, note = ev
            if note in active:
                st_s, vel = active.pop(note)
                notes.append((st_s, max(st_s + 0.05, cur_sec), note, vel))

    notes.sort(key=lambda x: (x[0], -x[2]))
    return notes


def render_ste_4ch(
    notes: list[tuple[float, float, int, int]],
    samples: list[tuple[str, int, list[int]]],
    out_wav: Path,
) -> float:
    total_sec = max(e for _s, e, _n, _v in notes) + 0.6
    total_frames = int(total_sec * SR)

    events_by_frame: dict[int, list[tuple[float, int, int]]] = {}
    for st_s, en_s, note, vel in notes:
        f = int(st_s * SR)
        events_by_frame.setdefault(f, []).append((en_s - st_s, note, vel))

    # 4 STE tracker voices: [active, pcm, pos_fp, step_fp, vol(0..64), rem_samples, releasing, midi_note]
    voices = [[False, [], 0.0, 1.0, 0.0, 0, False, 60] for _ in range(4)]

    def alloc_voice(note: int) -> int:
        for i, v in enumerate(voices):
            if not v[0]:
                return i
        for i, v in enumerate(voices):
            if v[6]:
                return i
        # Steal quietest non-extreme voice (protect lowest bass and highest melody)
        notes_cur = [v[7] for v in voices]
        lo, hi = min(notes_cur), max(notes_cur)
        best_i = 0
        best_score = 1e9
        for i, v in enumerate(voices):
            score = v[4] + (40.0 if v[7] in (lo, hi) else 0.0)
            if score < best_score:
                best_score = score
                best_i = i
        return best_i

    out_i16 = bytearray()
    for f in range(total_frames):
        if f in events_by_frame:
            for dur_s, note, vel in events_by_frame[f]:
                vi = alloc_voice(note)
                _name, root, pcm = min(samples, key=lambda s: abs(note - s[1]))
                step = 2.0 ** ((note - root) / 12.0)
                vol = max(14.0, min(64.0, vel * 64.0 / 127.0))
                voices[vi] = [True, pcm, 0.0, step, vol, int(dur_s * SR), False, note]

        acc = 0
        for v in voices:
            if not v[0]:
                continue
            pos = int(v[2])
            pcm = v[1]
            if pos >= len(pcm) - 1:
                v[0] = False
                continue
            # MOD-style nearest sample + 64-level volume
            acc += (pcm[pos] * int(v[4])) >> 6
            v[2] += v[3]
            if v[5] > 0:
                v[5] -= 1
                if v[5] == 0:
                    v[6] = True
            if v[6]:
                v[4] *= 0.992  # ~35ms crisp staccato release
                if v[4] < 1.5:
                    v[0] = False

        # Authentic STE 8-bit signed DMA output (stored as 16-bit WAV for universal desktop playback)
        s8 = max(-127, min(127, acc // 2))
        out_i16 += struct.pack("<h", s8 * 256)

    with wave.open(str(out_wav), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(bytes(out_i16))
    return total_sec


def quantize_ste_sample(mono: list[float], sr: int, max_sec: float) -> list[int]:
    """Trim leading silence, downsample to 12,517 Hz, fade tail, quantize to 8-bit signed PCM."""
    lead = 0
    while lead < len(mono) - 1 and abs(mono[lead]) < 0.015:
        lead += 1
    mono = mono[lead:]
    out_len = min(int(SR * max_sec), int(len(mono) * SR / sr))
    out_len &= ~1
    if out_len <= 0:
        return []
    ratio = sr / SR
    ds = []
    for i in range(out_len):
        a = int(i * ratio)
        b = min(len(mono), max(a + 1, int((i + 1) * ratio)))
        ds.append(sum(mono[a:b]) / (b - a))
    peak = max((abs(x) for x in ds), default=1.0)
    scale = 0.92 / peak if peak > 1e-6 else 0.0
    fade_n = min(len(ds), int(0.045 * SR))
    pcm_i8: list[int] = []
    for i, x in enumerate(ds):
        env = 1.0
        if i >= len(ds) - fade_n:
            env = (len(ds) - 1 - i) / max(1, fade_n)
        v = int(round(x * scale * env * 124.0))
        pcm_i8.append(max(-127, min(127, v)))
    return pcm_i8


_NOTE_SEMI = {"c": 0, "d": 2, "e": 4, "f": 5, "g": 7, "a": 9, "b": 11}


def parse_note_from_name(name: str, fallback: int) -> int:
    m = re.search(r"(?<![A-Za-z])([A-Ga-g])([#b]?)(-?\d)", name)
    if m and fallback == 60:
        semi = _NOTE_SEMI[m.group(1).lower()]
        if m.group(2) == "#":
            semi += 1
        elif m.group(2) == "b":
            semi -= 1
        octv = int(m.group(3))
        val = (octv + 1) * 12 + semi
        if 12 <= val <= 115:
            return val
    return fallback


def parse_sf2_samples(sf2_bytes: bytes, anchors: tuple[int, ...] = (36, 48, 60, 72, 84)) -> list[tuple[str, float, list[int]]]:
    """Extract 5 octave-spaced samples from a SoundFont 2 (RIFF sfbk) without FluidSynth."""
    assert sf2_bytes[:4] == b"RIFF" and sf2_bytes[8:12] == b"sfbk", "not an SF2 file"
    smpl_off = smpl_len = shdr_off = shdr_len = 0

    def walk_lists(start: int, end: int) -> None:
        nonlocal smpl_off, smpl_len, shdr_off, shdr_len
        p = start
        while p + 8 <= end:
            cid = sf2_bytes[p:p + 4]
            clen = struct.unpack_from("<I", sf2_bytes, p + 4)[0]
            body = p + 8
            if cid == b"LIST":
                ltype = sf2_bytes[body:body + 4]
                if ltype in (b"sdta", b"pdta"):
                    walk_lists(body + 4, body + clen)
            elif cid == b"smpl":
                smpl_off, smpl_len = body, clen
            elif cid == b"shdr":
                shdr_off, shdr_len = body, clen
            p = body + ((clen + 1) & ~1)

    walk_lists(12, len(sf2_bytes))
    assert smpl_len > 0 and shdr_len >= 46, "missing smpl or shdr in SF2"

    # Parse shdr records (46 bytes each)
    shdr_fmt = struct.Struct("<20sIIIIIBbHH")
    candidates = []
    for off in range(shdr_off, shdr_off + shdr_len - 45, 46):
        raw_name, st, en, _sl, _el, sr, orig_pitch, pitch_corr, _link, stype = shdr_fmt.unpack_from(sf2_bytes, off)
        name = raw_name.split(b"\0", 1)[0].decode("ascii", "replace")
        if name == "EOS" or en <= st + 256 or sr == 0 or stype == 2:
            continue
        if orig_pitch > 127:
            orig_pitch = 60
        eff_pitch = parse_note_from_name(name, orig_pitch)
        # Measure initial 0.15s peak to prefer forte velocity layers when multiple exist
        probe_n = min(en - st, int(0.15 * sr))
        probe = struct.unpack_from(f"<{probe_n}h", sf2_bytes, smpl_off + st * 2)
        peak = max((abs(x) for x in probe), default=0)
        if peak < 200:
            continue
        is_clav = "clav" in name.lower()
        candidates.append((eff_pitch, pitch_corr, sr, st, en, name, peak, is_clav))

    # Prefer non-clavinet samples if available
    non_clav = [c for c in candidates if not c[7]]
    if len(non_clav) >= 5:
        candidates = non_clav

    note_names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    chosen: list[tuple[str, float, list[int]]] = []
    used_starts: set[int] = set()
    for target in anchors:
        avail = [c for c in candidates if c[3] not in used_starts] or candidates
        best = min(avail, key=lambda c: (abs(c[0] - target), -c[6]))
        eff_pitch, pitch_corr, sr, st, en, name, _peak, _clav = best
        used_starts.add(st)
        raw_i16 = struct.unpack_from(f"<{en - st}h", sf2_bytes, smpl_off + st * 2)
        mono = [x / 32768.0 for x in raw_i16]
        max_sec = 0.85 if target <= 48 else (0.70 if target <= 66 else 0.50)
        pcm_i8 = quantize_ste_sample(mono, sr, max_sec)
        root = eff_pitch + pitch_corr / 100.0
        nname = f"{note_names[eff_pitch % 12]}{eff_pitch // 12 - 1}"
        print(f"    anchor {note_names[target % 12]}{target // 12 - 1} -> {name!r} ({nname}, sr={sr}), STE={len(pcm_i8)} B")
        chosen.append((nname, root, pcm_i8))
    return chosen


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--sf2-zip", action="store_true", help="render previews from all .sf2 files in zanderjaz zip")
    args = ap.parse_args()

    notes = parse_midi(MIDI_PATH)
    print(f"Parsed {len(notes)} MIDI notes from {MIDI_PATH.name}")

    if args.sf2_zip:
        zpath = MUSIC_DIR / "zanderjaz-downloads-20261201-222703.zip"
        targets = {
            "198_Prophet_Piano_VS.sf2": "preview_prophet_piano.wav",
            "5_rhodes3.sf2": "preview_rhodes.wav",
            "9MB Piano.sf2": "preview_9mb_piano.wav",
            "Stein Grand Piano.SF2": "preview_stein_grand.wav",
        }
        with zipfile.ZipFile(zpath) as zf:
            for sf2_name, wav_name in targets.items():
                print(f"\n=== {sf2_name} -> {wav_name} ===")
                samples = parse_sf2_samples(zf.read(sf2_name))
                total_pcm = sum(len(s[2]) for s in samples)
                print(f"  Total STE sample RAM: {total_pcm} bytes ({total_pcm / 1024:.1f} KB)")
                out_wav = MUSIC_DIR / wav_name
                dur = render_ste_4ch(notes, samples, out_wav)
                print(f"  Wrote {out_wav} ({dur:.1f}s @ {SR} Hz)")
        return

    print("Loading & downsampling piano samples to STE 12,517 Hz 8-bit:")
    samples = [load_ste_sample(p) for p in SAMPLE_FILES]
    total_pcm = sum(len(s[2]) for s in samples)
    print(f"Total STE sample RAM: {total_pcm} bytes ({total_pcm / 1024:.1f} KB)")
    dur = render_ste_4ch(notes, samples, OUT_WAV)
    print(f"Wrote {OUT_WAV} ({dur:.1f}s @ {SR} Hz, 4-ch STE 8-bit mix)")


if __name__ == "__main__":
    main()
