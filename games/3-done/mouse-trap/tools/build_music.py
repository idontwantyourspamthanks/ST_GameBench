#!/usr/bin/env python3
"""Build 6,258 Hz 8-bit signed PCM Rhodes sample bank + 50 Hz event stream for Mouse Trap STE."""
from __future__ import annotations

import struct
import zipfile
from pathlib import Path

from midi_to_mod_preview import parse_midi, parse_sf2_samples

GAME_DIR = Path(__file__).resolve().parent.parent
MUSIC_DIR = GAME_DIR / "work" / "music"
SF2_ZIP = MUSIC_DIR / "zanderjaz-downloads-20261201-222703.zip"
MIDI_PATH = MUSIC_DIR / "19-DEBUSSY, Claude - Golliwog's Cake Walk (Children's Corner) seq-01.mid"
OUT_BIN = GAME_DIR / "build" / "rhodes_music.bin"

SR = 6258
TICK_HZ = 50.0


def build_music_bank(out_path: Path = OUT_BIN) -> Path:
    if not SF2_ZIP.is_file() or not MIDI_PATH.is_file():
        if out_path.is_file():
            print(f"reusing existing {out_path} ({out_path.stat().st_size} B)")
            return out_path
        raise FileNotFoundError(f"missing {SF2_ZIP} or {MIDI_PATH}")

    # Extract the 5 Rhodes samples at 12,517 Hz, then decimate 2:1 to 6,258 Hz
    with zipfile.ZipFile(SF2_ZIP) as zf:
        raw_samples = parse_sf2_samples(zf.read("5_rhodes3.sf2"))

    durs = (0.75, 0.75, 0.60, 0.45, 0.40)
    samples: list[tuple[float, bytes]] = []
    for (_name, root, pcm_12k), max_s in zip(raw_samples, durs):
        # 2:1 box-filter decimation -> 6,258 Hz, pre-scaled /2 so 2 hands never clip
        n_6k = min(int(SR * max_s), len(pcm_12k) // 2) & ~1
        pcm = bytearray()
        for i in range(n_6k):
            v = int(round(((pcm_12k[2 * i] + pcm_12k[2 * i + 1]) * 0.5) / 2.0))
            pcm.append(max(-62, min(62, v)) & 0xFF)
        samples.append((root, bytes(pcm)))

    notes = parse_midi(MIDI_PATH)
    # Group per 50 Hz tick into Left Hand (midi < 60, lowest) and Right Hand (midi >= 60, highest)
    by_tick: dict[int, list[tuple[float, float, int, int]]] = {}
    for st_s, en_s, midi_note, vel in notes:
        tick = max(0, int(round(st_s * TICK_HZ)))
        by_tick.setdefault(tick, []).append((st_s, en_s, midi_note, vel))

    raw_evs: list[tuple[int, int, int, int, int]] = []
    for tick in sorted(by_tick):
        group = by_tick[tick]
        lh = [n for n in group if n[2] < 60]
        rh = [n for n in group if n[2] >= 60]
        picked: list[tuple[int, tuple[float, float, int, int]]] = []
        if lh:
            picked.append((0, min(lh, key=lambda n: n[2])))     # bass: lowest note
        if rh:
            picked.append((0x80, max(rh, key=lambda n: n[2])))  # melody: highest note
        for hand_bit, (st_s, en_s, midi_note, vel) in picked:
            dur = max(2, min(250, int(round((en_s - st_s) * TICK_HZ))))
            vol = max(1, min(15, int(round(vel * 15.0 / 127.0))))
            best_i = min(range(len(samples)), key=lambda i: abs(midi_note - samples[i][0]))
            root = samples[best_i][0]
            step = max(32, min(1536, int(round(256.0 * (2.0 ** ((midi_note - root) / 12.0))))))
            raw_evs.append((tick, dur, best_i | hand_bit, vol, step))

    stream = bytearray()
    cur_tick = 0
    for tick, dur, smp, vol, step in raw_evs:
        dt = tick - cur_tick
        cur_tick = tick
        while dt > 250:
            stream += struct.pack(">BBBBH", 250, 0, 0xFF, 0, 0)
            dt -= 250
        stream += struct.pack(">BBBBH", dt, dur, smp, vol, step)
    stream += struct.pack(">BBBBH", 0, 0, 0xFE, 0, 0)  # end-of-song loop marker
    if len(stream) & 1:
        stream.append(0)

    # Header: u32 song_offset + 5 * (u32 offset, u32 length) = 44 bytes
    hdr_size = 4 + len(samples) * 8
    off = hdr_size
    hdr = bytearray(4)
    payload = bytearray()
    for _root, pcm in samples:
        assert len(pcm) % 2 == 0 and off % 2 == 0
        hdr += struct.pack(">II", off, len(pcm))
        payload += pcm + b"\x00" * 64   # 64 B zero tail for safe 8x unrolled mixer loop
        off += len(pcm) + 64
    struct.pack_into(">I", hdr, 0, off)

    out = bytes(hdr) + bytes(payload) + bytes(stream)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(out)
    pcm_total = sum(len(p) for _, p in samples)
    print(f"built {out_path}: 5 Rhodes samples ({pcm_total} B) + {len(raw_evs)} events ({len(stream)} B) = {len(out)} B")
    return out_path


if __name__ == "__main__":
    build_music_bank()
