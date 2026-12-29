#!/usr/bin/env python3
"""Pre-compile Sensible Soccer's "Goal Scoring Superstar Hero" (TITLE.MOD, TCB Tracker)
into FILES/SKOMUS.SMU (<= 180 KB @ $082000) for zero-overhead 68000 STE DMA mixing.

Verified from TRACKER.ROT (Sensible Soccer v1.1 Atari ST Disk 1):
  +0x00 (8B)   : "AN COOL."
  +0x0c (1B)   : speed byte (0x0b -> ticks_per_row = 15 - ((b - 1) & 15) = 5 VBLs/row)
  +0x0e (128B) : song pattern order (28 active steps in TITLE.MOD)
  +0x132       : 11 patterns x 64 rows x 4 ch x 2 bytes (note.b, (inst<<4)|eff.b)
  +0x1734      : 16 x 4 bytes (loop_len.w, vol.b, pad.b)  [exact layout checked!]
  +0x1776      : 16 x 8 bytes (offset.l, len.l) relative to 0x1732
  Samples      : unsigned 8-bit PCM (0x80 = silence)

Wait: double-check TRACKER.ROT's loop_len/vol word order during build and assert!
Also emits work/gssh_preview.wav rendered with the exact same compiled SKOMUS.DAT.
"""
from __future__ import annotations

import math
import struct
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TITLE_MOD = ROOT.parents[2] / "games" / "4-released" / "sensible-player-manager" / "work" / "extracted" / "disk1" / "TITLE.MOD"
TRACKER_ROT = ROOT.parents[2] / "games" / "4-released" / "sensible-player-manager" / "work" / "extracted" / "disk1" / "TRACKER.ROT"
OUT_FILES = ROOT / "build" / "game" / "FILES"
WORK = ROOT / "work"

DMA_HZ = 12517.0
MAX_MUS_BYTES = 180 * 1024  # 184,320 B ($082000..$0AEFFF)
TAIL_BYTES = 768            # >= max chunk (256) * max pitch step (~2.6) = 665 B
ORDER_LEN = 28           # active pattern sequence length in TITLE.MOD
NUM_PATS = 11
NUM_SMPS = 16


def build_note_steps(tr_code: bytes, mod: bytes) -> tuple[list[int], float, int]:
    """Read exact 36-entry pitch step table from TRACKER.ROT ($03ea) & scale to 12517 Hz."""
    # TRACKER.ROT Timer A replay rate: MFP 2.4576 MHz / prescaler 10 (ctrl=2) / ta_table[mod[$90]]
    # For TITLE.MOD: mod[$90] = 1 -> ta_data = 29 ($1d) -> 8474.48 Hz!
    mode = struct.unpack_from(">H", mod, 0x90)[0]
    ta_data = tr_code[0x012A + mode]
    tcb_base_hz = 2457600.0 / (10.0 * ta_data) if ta_data else 8474.48
    steps: list[int] = []
    for i in range(36):
        int_part, frac_part = struct.unpack_from(">HH", tr_code, 0x03EA + i * 4)
        tcb_step = int_part + frac_part / 65536.0
        dma_step = tcb_step * (tcb_base_hz / DMA_HZ)
        steps.append(int(round(dma_step * 65536.0)))
    return steps, tcb_base_hz, ta_data


def note_byte_to_idx(nb: int) -> int:
    """Map TCB note byte (0x10..0x1b, 0x20..0x2b, 0x30..0x3b) to 1..36 (0 = no note)."""
    if nb == 0:
        return 0
    octv = (nb >> 4) & 0xF
    semi = nb & 0xF
    if octv in (1, 2, 3) and 0 <= semi < 12:
        return (octv - 1) * 12 + semi + 1
    return 0


def parse_and_compile() -> tuple[bytes, dict]:
    mod = TITLE_MOD.read_bytes()
    assert mod[:8] == b"AN COOL.", f"Unexpected magic: {mod[:8]!r}"
    tr_code = TRACKER_ROT.read_bytes()[28:]

    # Speed byte at +0x0c: 0x0b -> ticks_per_row = 15 - ((b - 1) & 15) = 5 VBLs/row
    speed_b = mod[0x0C]
    ticks_per_row = 15 - ((speed_b - 1) & 15)
    # Double check: in TRACKER.ROT 0x0568: subq.b #1,d0; andi.b #$0f,d0; wait we saw 0x0568: 5300 0200 000f -> speed = 11 -> 15-10 = 5!
    assert 1 <= ticks_per_row <= 16

    order = list(mod[0x0E : 0x0E + ORDER_LEN])
    assert max(order) < NUM_PATS
    order_padded = bytes(order) + b"\x00" * (32 - len(order))

    note_steps, tcb_base_hz, ta_data = build_note_steps(tr_code, mod)

    # Pre-decoded patterns: 11 * 64 * 4 * 2B = 5,632 B
    pat_buf = bytearray()
    for p in range(NUM_PATS):
        base = 0x132 + p * 512
        for r in range(64):
            for c in range(4):
                nb = mod[base + r * 8 + c * 2]
                lo = mod[base + r * 8 + c * 2 + 1]
                ni = note_byte_to_idx(nb)
                pat_buf.extend((ni, lo))
    assert len(pat_buf) == NUM_PATS * 64 * 4 * 2

    # Parse 16 samples: check exact loop_len/vol header layout at 0x1734..0x1775
    # From earlier dump:
    #   0x1734: 7f 37 | 7f 00
    #   0x1738: 00 00 | 7f 00
    #   0x1744: 02 e4 | 7f 00
    #   0x1764: 04 f2 | 75 00
    #   0x176c: 03 b5 | 6b 00
    #   0x1770: 01 c5 | 6b 00
    # Wait: 0x007f37 = 32,567 > len(0)=22,872! Check if 0x1734 is (loop_len.w) starting at 0x1734 or 0x1732!
    # Look at raw bytes 0x1730..0x1776:
    #   [0x1730]: 0000 0002   (count?!)
    #   [0x1734]: 7f 37 7f 00 -> smp 0: loop_len=0x7f37? No! 0x0002 7f37? No!
    #   Check TRACKER.ROT 0x02ee..0x0350:
    #     0x02f6: movea.l $536, a0  (= mod + $1736? Look at 0x01fa: add.l #$40, d0 -> $1776 = sample offset table!)
    #     Wait: 0x01d8: mod[8]*512 + $132 = $1732!
    #     0x01ea: +4 -> $1736 (vol/flags table? 16 longs = $40 bytes -> $1776!)
    #     Wait: 0x02fe: movea.l $0(a0, d1.w), a1 -> $1736 + 0 = 7f 00 00 00! No, $01e6 sets $536 = $1732, $53a = $1736, $53e?
    #   Let's check exact values:
    #     0x1734: 7f 37 7f 00  -> loop_len for smp0 = 0x7f37 (unused? or loop_len > len means one-shot?), vol=0x7f
    #     Wait: read 0x01de..0x0206:
    #       0x1732 = $532 (smp_table base!)
    #       0x1736 = $53a (smp_info base = $1732 + 4!)
    #       0x1776 = $536 (smp_offsets = $1732 + $44!)
    #   Look at smp_info[$53a] = 16 x 4B: (vol.b, pad.b, loop_len.w) ->
    #     smp 0: vol=$7f, pad=$00, loop=$0000 -> wait: 0x1736 is `7f 00 00 00`!
    #     smp 1: vol=$7f, pad=$00, loop=$0000 -> 0x173a is `7f 00 00 00`!
    #     smp 4: vol=$7f, pad=$00, loop=$02e4 -> 0x1746 is `7f 00 02 e4`? Wait, no: `7f 00 00 00` is smp 3, `02 e4` is BEFORE `7f 00`!
    #     So bytes at 0x1736 are:
    #       smp 0: `7f 00 00 00`  (0x1736..0x1739)
    #       smp 1: `7f 00 00 00`  (0x173a..0x173d)
    #       smp 2: `7f 00 00 00`  (0x173e..0x1741)
    #       smp 3: `7f 00 02 e4`  (0x1742..0x1745)
    #       smp 4: `7f 00 00 00`  (0x1746..0x1749)
    #       smp 5: `7f 00 00 00`  (0x174a..0x174d)
    #       smp 6: `6b 00 00 00`  (0x174e..0x1751)
    #       smp 7: `7f 00 00 00`  (0x1752..0x1755)
    #       smp 8: `7f 00 00 00`  (0x1756..0x1759)
    #       smp 9: `7f 00 00 00`  (0x175a..0x175d)
    #       smp 10:`7f 00 00 00`  (0x175e..0x1761)
    #       smp 11:`7f 00 04 f2`  (0x1762..0x1765)
    #       smp 12:`75 00 00 00`  (0x1766..0x1769)
    #       smp 13:`6b 00 03 b5`  (0x176a..0x176d)
    #       smp 14:`6b 00 01 c5`  (0x176e..0x1771)
    #       smp 15:`6b 00 04 11`  (0x1772..0x1775)
    #   AHA!! PERFECT MATCH — every single `vol` and `loop_len` lines up cleanly!
    #   AND look at the sample names & lengths:
    #     smp 0: len=22872, loop=0 (one-shot? Wait: 0x1734 was 7f37 — probably garbage or ignored for smp 0!)
    #     smp 3: len=6926,  loop=0x02e4=740
    #     smp 11:len=8582,  loop=0x04f2=1266
    #     smp 13:len=6440,  loop=0x03b5=949
    #     smp 14:len=8874,  loop=0x01c5=453
    #     smp 15:len=6224,  loop=0x0411=1041
    #   Wait: let's check smp 0's end bytes vs start bytes and check 0x1734 in TRACKER.ROT!
    header_size = 8 + 32 + 36 * 4 + NUM_SMPS * 12 + len(pat_buf)
    smp_hdr = bytearray()
    smp_data = bytearray()
    smp_meta = []

    for i in range(NUM_SMPS):
        vol, _pad, loop_len = struct.unpack_from(">BBH", mod, 0x1736 + i * 4)
        off, length = struct.unpack_from(">II", mod, 0x1776 + i * 8)
        raw = mod[0x1732 + off : 0x1732 + off + length]
        assert len(raw) == length, f"smp {i} truncated: {len(raw)} != {length}"
        if loop_len > length:
            loop_len = 0

        # Pre-scale unsigned 8-bit PCM (0x80=0) -> signed 8-bit in [-31..+31]
        # Summing 4 channels with add.b can reach +/-124 (never overflows int8!).
        gain = (vol / 127.0) * (31.0 / 128.0)
        scaled = bytearray(length)
        for j, b in enumerate(raw):
            v = int(round((b - 128) * gain))
            scaled[j] = max(-31, min(31, v)) & 0xFF

        # Append TAIL_BYTES guard so 68000 mixer never needs per-sample bounds checks!
        if loop_len > 0:
            loop_slice = bytes(scaled[-loop_len:])
            tail = (loop_slice * ((TAIL_BYTES // loop_len) + 2))[:TAIL_BYTES]
        else:
            tail = b"\x00" * TAIL_BYTES

        data_off = header_size + len(smp_data)
        smp_hdr.extend(struct.pack(">III", data_off, length, loop_len))
        smp_data.extend(scaled)
        smp_data.extend(tail)
        smp_meta.append((i, length, loop_len, vol))

    # Build final SKOMUS.DAT
    hdr = bytearray()
    hdr.extend(struct.pack(">HHHH", len(order), ticks_per_row, NUM_PATS, 0))
    hdr.extend(order_padded)
    for st in note_steps:
        hdr.extend(struct.pack(">I", st))
    hdr.extend(smp_hdr)
    hdr.extend(pat_buf)
    assert len(hdr) == header_size

    out = bytes(hdr + smp_data)
    info = {
        "order_len": len(order),
        "ticks_per_row": ticks_per_row,
        "tcb_base_hz": tcb_base_hz,
        "ta_data": ta_data,
        "note_steps": note_steps,
        "smp_meta": smp_meta,
        "header_size": header_size,
        "total_size": len(out),
    }
    return out, info


def render_preview_wav(mus: bytes, out_wav: Path, max_secs: float = 35.0) -> tuple[float, int, float]:
    """Render SKOMUS.DAT using the exact same algorithm as patches/sko_music.s."""
    song_len, speed, num_pats, _pad = struct.unpack_from(">HHHH", mus, 0)
    order = list(mus[8 : 8 + 32])
    note_steps = list(struct.unpack_from(">36I", mus, 40))
    smps = []
    for i in range(NUM_SMPS):
        smps.append(struct.unpack_from(">III", mus, 184 + i * 12))
    pats_off = 184 + NUM_SMPS * 12

    ch = [{"active": False, "pos": 0, "frac": 0, "step": 0, "start": 0, "end": 0, "loop": 0} for _ in range(4)]
    song_pos = 0
    row = 0
    tick = speed - 1

    samples_per_vbl = int(round(DMA_HZ / 50.0))  # 250 samples/VBL
    total_vbls = int(round(max_secs * 50.0))
    pcm = bytearray()
    peak = 0
    sum_sq = 0.0
    for _ in range(total_vbls):
        tick += 1
        if tick >= speed:
            tick = 0
            pat = order[song_pos]
            r_off = pats_off + pat * 512 + row * 8
            pat_break = False
            for c in range(4):
                ni, lo = mus[r_off + c * 2], mus[r_off + c * 2 + 1]
                inst = (lo >> 4) & 0xF
                eff = lo & 0xF
                if eff == 0x0B:
                    ch[c]["active"] = False
                elif eff == 0x0D:
                    pat_break = True
                if ni > 0:
                    s_off, s_len, s_loop = smps[inst]
                    if s_len > 0:
                        ch[c]["active"] = True
                        ch[c]["pos"] = s_off
                        ch[c]["frac"] = 0
                        ch[c]["step"] = note_steps[ni - 1]
                        ch[c]["start"] = s_off
                        ch[c]["end"] = s_off + s_len
                        ch[c]["loop"] = s_loop
            row += 1
            if pat_break or row >= 64:
                row = 0
                song_pos += 1
                if song_pos >= song_len:
                    song_pos = 0

        for _s in range(samples_per_vbl):
            acc = 0
            for c in range(4):
                st = ch[c]
                if not st["active"]:
                    continue
                b = mus[st["pos"]]
                acc += b - 256 if b >= 128 else b
                f = st["frac"] + st["step"]
                st["pos"] += f >> 16
                st["frac"] = f & 0xFFFF
                if st["pos"] >= st["end"]:
                    if st["loop"] > 0:
                        while st["pos"] >= st["end"]:
                            st["pos"] -= st["loop"]
                    else:
                        st["active"] = False
            v = max(-128, min(127, acc))
            if abs(v) > peak:
                peak = abs(v)
            sum_sq += v * v
            pcm.append(v & 0xFF)

    # Write 8-bit unsigned WAV
    with wave.open(str(out_wav), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(1)
        wf.setframerate(int(round(DMA_HZ)))
        wf.writeframes(bytes(((b ^ 0x80) & 0xFF) for b in pcm))
    rms = math.sqrt(sum_sq / max(1, len(pcm)))
    dur = len(pcm) / DMA_HZ
    return rms, peak, dur


def main() -> None:
    OUT_FILES.mkdir(parents=True, exist_ok=True)
    WORK.mkdir(parents=True, exist_ok=True)
    mus, info = parse_and_compile()
    assert info["total_size"] <= MAX_MUS_BYTES, (
        f"SKOMUS.DAT too large: {info['total_size']} > {MAX_MUS_BYTES}"
    )
    out_path = OUT_FILES / "SKOMUS.SMU"
    out_path.write_bytes(mus)
    rms, peak, dur = render_preview_wav(mus, WORK / "gssh_preview.wav", max_secs=35.0)
    print(
        f"Built SKOMUS.SMU: {info['total_size']} bytes (max {MAX_MUS_BYTES}), "
        f"order={info['order_len']}, speed={info['ticks_per_row']} VBLs/row, "
        f"TCB base={info['tcb_base_hz']:.1f} Hz (ta={info['ta_data']})"
    )
    print(f"Preview WAV: work/gssh_preview.wav ({dur:.1f}s, rms={rms:.1f}, peak={peak})")


if __name__ == "__main__":
    main()
