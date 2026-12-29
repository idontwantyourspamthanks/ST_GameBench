#!/usr/bin/env python3
"""Extract & compile Amiga F-117A Nighthawk audio assets for Atari ST F-19.

Reads read-only from alt/f117a/F117ANightHawk/data/{f117f,play2} (and optionally
originals/F19SF/FILES/{F1A,F23}) and produces:
  - FILES/F19SFX ('F19S', loaded at $0c4000, <= 46,336 B):
      12 x 12-byte descriptors + 6,258 Hz 8-bit signed mono PCM:
        IDs 0..8 : F-117A Paula SFX mapped 1-to-1 to F-19's 9 SFX slots,
                   pre-scaled to [-62..+62] so mixing with Channel A engine
                   never clips/overflows 8-bit signed.
        ID 9     : F-117A[0] cockpit cruise jet engine loop ([-120..+120],
                   crossfade-smoothed seam, scaled at runtime via VOL_TBL).
        ID 10    : F-117A[1] afterburner / exterior jet engine loop.
        ID 11    : F-117A[13] crisp UI alert/click.
  - FILES/F19MUS ('F19M', loaded at $0d0400, <= 80,896 B):
      play2's OctaMED MMD1 title/menu theme compiled into a strictly even-aligned
      50 Hz Virtual Paula delta-command stream with precomputed 16.16 phase steps
      (zero runtime divu.w on 68000!) + 12 trimmed raw signed 8-bit Paula samples.

Usage:
    python3 tools/build_f117a_audio.py [--verify-audio] [--export-wavs]
"""
from __future__ import annotations

import argparse
import math
import struct
import wave
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
ALT_DATA = GAME_DIR / "alt" / "f117a" / "F117ANightHawk" / "data"
ORIG_FILES = GAME_DIR / "originals" / "F19SF" / "FILES"
WAV_DIR = GAME_DIR / "work" / "dumps" / "f117a_wav"

# Fixed ST RAM addresses (matches patches/f19_ste.s & tools/f19patch.py)
F19SFX_BASE = 0x0B5000
F19SFX_MAX = 0x0C0500 - 0x0B5000   # 46,336 B ($0b5000..$0c04ff)
F19MUS_BASE = 0x0C1400
F19MUS_MAX = 0x0D5000 - 0x0C1400   # 80,896 B ($0c1400..$0d4fff)

PAULA_PAL_CLK = 3546895.0
SFX_DST_RATE = 6258.0              # Flight mixer reads 6,258 Hz and doubles -> 12,517 Hz mono
MUS_DST_RATE = 12517.0             # Title/menu mixer runs 12,517 Hz stereo ($01)
ST_VBL_HZ = 50.0
DMA_SLOT_SAMPS = 250               # 250 / 12,517 Hz = 19.97 ms (~1 PAL VBL)

# F-117A[desc_idx] -> F-19 SFX slot mapping:
# (slot_id, f117_desc_idx, loop, peak_limit, crossfade_loop, label)
# Slots 1, 7, 11 use the unmined play2 8SVX intro SFX ('firemissile', 'explosion', 'introbeep').
F19_SFX_MAP = [
    (0,  21, 1, 120, True,  "cannon_loop"),        # ST $03d8d2 <-> AM[21] ($150c0)
    (1,  -1, 0, 120, False, "missile_launch"),     # ST $03d82c <-> play2 8SVX 'firemissile'
    (2,  18, 1, 120, True,  "stall_alarm"),        # ST $0326dc <-> AM[18] ($10f3c)
    (3,  17, 0, 120, False, "missile_alarm"),      # ST $02e92e <-> AM[17] ($00e934)
    (4,  12, 0, 120, False, "flaps_gear"),         # ST $03d502/$03d520 <-> AM[12] ($1506a)
    (5,  26, 0, 120, False, "chaff_flare"),        # ST $03e164 <-> AM[26] ($1b0d2)
    (6,  16, 0, 120, False, "touchdown"),          # ST $032720 <-> AM[16] ($1df76)
    (7,  -2, 0, 120, False, "major_explosion"),    # ST 9 callers <-> play2 8SVX 'explosion'
    (8,  19, 0, 120, False, "cam_shutter"),        # ST $030cae <-> AM[19] ($11dda)
    (9,   0, 1, 120, True,  "jet_cruise_loop"),    # AM[0]
    (10,  1, 1, 120, True,  "jet_burner_loop"),    # AM[1]
    (11, -3, 0, 110, False, "ui_click"),           # play2 8SVX 'introbeep'
]


def extract_8svx_samples(path: Path) -> dict[str, tuple[bytes, int]]:
    """Extract all FORM....8SVX chunks from an Amiga executable/data file."""
    b = path.read_bytes()
    out: dict[str, tuple[bytes, int]] = {}
    pos = 0
    while True:
        i = b.find(b"8SVX", pos)
        if i == -1:
            break
        form_sz = struct.unpack_from(">I", b, i - 4)[0]
        p = i + 4
        end = min(len(b), i - 4 + 4 + form_sz)
        name = ""
        rate = 6258
        body = b""
        while p + 8 <= end:
            cid = b[p : p + 4].decode("ascii", "replace")
            csz = struct.unpack_from(">I", b, p + 4)[0]
            payload = b[p + 8 : p + 8 + csz]
            if cid == "VHDR" and len(payload) >= 14:
                _1s, _rp, _spc, rate = struct.unpack_from(">IIIH", payload, 0)
            elif cid == "NAME":
                name = payload.split(b"\x00")[0].decode("ascii", "replace").strip().lower()
            elif cid == "BODY":
                body = payload
            p += 8 + csz + (csz & 1)
        if name and body:
            out[name] = (body, rate)
        pos = i + 4
    return out

# Standard Amiga ProTracker/OctaMED 3-octave period table (index 0 = unused, 1=C-1 .. 36=B-3)
MED_PERIODS = [
    0,
    856, 808, 762, 720, 678, 640, 604, 570, 538, 508, 480, 453,  # C-1..B-1 (1..12)
    428, 404, 381, 360, 339, 320, 302, 285, 269, 254, 240, 226,  # C-2..B-2 (13..24)
    214, 202, 190, 180, 170, 160, 151, 143, 135, 127, 120, 113,  # C-3..B-3 (25..36)
]

# ProTracker 64-entry sine table (0..255) for vibrato / tremolo
SINE_TBL = [
    int(round(255.0 * math.sin(2.0 * math.pi * i / 64.0))) for i in range(64)
]


def parse_amiga_hunks(path: Path) -> list[tuple[int, bytes]]:
    b = path.read_bytes()
    if struct.unpack_from(">I", b, 0)[0] != 0x3F3:
        raise ValueError(f"Not an Amiga hunk executable: {path}")
    pos = 4
    while True:
        n = struct.unpack_from(">I", b, pos)[0]
        pos += 4
        if n == 0:
            break
        pos += n * 4
    num_hunks, _first, _last = struct.unpack_from(">III", b, pos)
    pos += 12 + num_hunks * 4
    hunks: list[tuple[int, bytes]] = []
    while pos < len(b):
        htype = struct.unpack_from(">I", b, pos)[0] & 0x3FFFFFFF
        pos += 4
        if htype in (0x3E9, 0x3EA):
            nl = struct.unpack_from(">I", b, pos)[0]
            pos += 4
            hunks.append((htype, b[pos : pos + nl * 4]))
            pos += nl * 4
        elif htype == 0x3EB:
            nl = struct.unpack_from(">I", b, pos)[0]
            pos += 4
            hunks.append((htype, b"\x00" * (nl * 4)))
        elif htype == 0x3EC:
            while True:
                cnt = struct.unpack_from(">I", b, pos)[0]
                pos += 4
                if cnt == 0:
                    break
                pos += 4 + cnt * 4
        elif htype == 0x3F0:
            while True:
                n = struct.unpack_from(">I", b, pos)[0]
                pos += 4
                if n == 0:
                    break
                pos += n * 4 + 4
        elif htype == 0x3F2:
            pass
        else:
            break
    return hunks


def write_wav_s8(path: Path, raw_s8: bytes, rate: int, channels: int = 1) -> None:
    """Write signed 8-bit PCM bytes as unsigned 8-bit WAV."""
    path.parent.mkdir(parents=True, exist_ok=True)
    u8 = bytes(((b + 128) & 0xFF) for b in struct.unpack(f"{len(raw_s8)}b", raw_s8))
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(channels)
        wf.setsampwidth(1)
        wf.setframerate(rate)
        wf.writeframes(u8)


def resample_s8(raw_u8: bytes, src_rate: float, dst_rate: float, peak_limit: int,
                crossfade_loop: bool = False) -> bytes:
    """DC-remove, peak-normalize, linear-resample to dst_rate, even length, optional loop smooth."""
    vals = [struct.unpack("b", bytes([x]))[0] for x in raw_u8]
    if not vals:
        return b"\x00\x00"
    mean = sum(vals) / len(vals)
    centered = [v - mean for v in vals]
    peak = max(1.0, max(abs(v) for v in centered))
    gain = peak_limit / peak

    n_dst = max(2, int(round(len(centered) * dst_rate / src_rate)))
    if n_dst & 1:
        n_dst += 1
    out = [0.0] * n_dst
    step = (len(centered) - 1) / max(1, n_dst - 1)
    for j in range(n_dst):
        pos = j * step
        k = int(pos)
        frac = pos - k
        v0 = centered[k]
        v1 = centered[min(k + 1, len(centered) - 1)]
        out[j] = (v0 + (v1 - v0) * frac) * gain

    if crossfade_loop and n_dst >= 32:
        xf = 16
        tail = out[-xf:]
        head = out[:xf]
        for i in range(xf):
            w = (i + 1) / (xf + 1)
            blended = tail[i] * (1.0 - w) + head[i] * w
            out[i] = blended
            out[n_dst - xf + i] = tail[i] * (1.0 - w) + head[i] * w

    res = bytearray(n_dst)
    for j, v in enumerate(out):
        sv = max(-peak_limit, min(peak_limit, int(round(v))))
        res[j] = sv & 0xFF
    return bytes(res)


def build_f19sfx_blob(export_wavs: bool = False) -> bytes:
    hunks = parse_amiga_hunks(ALT_DATA / "f117f")
    h1, h3 = hunks[1][1], hunks[3][1]
    svx = extract_8svx_samples(ALT_DATA / "play2")

    n_slots = len(F19_SFX_MAP)
    hdr_size = 8
    desc_size = n_slots * 12
    pcm_data = bytearray()
    descs = bytearray(desc_size)
    cur_addr = F19SFX_BASE + hdr_size + desc_size

    for slot_id, f117_idx, loop_flag, peak_lim, xf, label in F19_SFX_MAP:
        if f117_idx == -1:
            raw, src_rate = svx["firemissile"]
            resamp = resample_s8(raw, float(src_rate), SFX_DST_RATE, peak_lim, crossfade_loop=False)
        elif f117_idx == -2:
            raw, src_rate = svx["explosion"]
            # Trim trailing near-silence and cap to keep F19SFX strictly <= 46,336 B
            end = len(raw)
            while end > 256 and abs(struct.unpack("b", raw[end - 1 : end])[0]) <= 3:
                end -= 1
            raw = raw[:end]
            resamp = resample_s8(raw, float(src_rate), SFX_DST_RATE, peak_lim, crossfade_loop=False)
            max_exp = 10960
            if len(resamp) > max_exp:
                buf = bytearray(resamp[:max_exp])
                # Smooth 128-sample tail fade to avoid click
                for k in range(128):
                    idx = max_exp - 128 + k
                    v = struct.unpack("b", bytes([buf[idx]]))[0]
                    buf[idx] = int(round(v * (127 - k) / 127.0)) & 0xFF
                resamp = bytes(buf)
        elif f117_idx == -3:
            raw, src_rate = svx["introbeep"]
            resamp = resample_s8(raw, float(src_rate), SFX_DST_RATE, peak_lim, crossfade_loop=False)
        else:
            co, lw, per, _vol, _dur = struct.unpack_from(">IHHHI", h1, 0x8DD0 + f117_idx * 16)
            src_rate = PAULA_PAL_CLK / per
            raw = h3[co : co + lw * 2]
            resamp = resample_s8(raw, src_rate, SFX_DST_RATE, peak_lim, crossfade_loop=xf)
        assert len(resamp) % 2 == 0 and (cur_addr % 2) == 0
        start_addr = cur_addr
        end_addr = cur_addr + len(resamp)
        struct.pack_into(">IIHH", descs, slot_id * 12, start_addr, end_addr, loop_flag, 0)
        pcm_data.extend(resamp)
        cur_addr = end_addr
        if export_wavs:
            write_wav_s8(WAV_DIR / f"sfx_{slot_id:02d}_{label}.wav", resamp, int(round(SFX_DST_RATE)))

    blob = struct.pack(">4sHH", b"F19S", n_slots, 0) + bytes(descs) + bytes(pcm_data)
    assert len(blob) <= F19SFX_MAX, f"F19SFX too large: {len(blob)} > {F19SFX_MAX}"
    return blob


def bcd_to_dec(val: int) -> int:
    return ((val >> 4) & 0xF) * 10 + (val & 0xF)


def period_to_step16(period: int) -> int:
    if period <= 0:
        return 0
    return max(1, int(round((PAULA_PAL_CLK / period) * 65536.0 / MUS_DST_RATE)))


def compile_play2_mmd1() -> tuple[bytes, dict]:
    p2 = (ALT_DATA / "play2").read_bytes()
    mmd_off = p2.find(b"MMD1")
    if mmd_off < 0:
        raise ValueError("MMD1 not found in play2")
    mmd = p2[mmd_off:]
    _modlen, song_off = struct.unpack_from(">II", mmd, 4)
    blockarr, = struct.unpack_from(">I", mmd, 16)
    smplarr, = struct.unpack_from(">I", mmd, 24)
    numblocks, songlen = struct.unpack_from(">HH", mmd, song_off + 504)
    playseq = list(mmd[song_off + 508 : song_off + 508 + songlen])
    deftempo, playtransp, flags, _flags2, tempo2 = struct.unpack_from(">Hbbbb", mmd, song_off + 764)
    numsamples = mmd[song_off + 787]
    vol_hex = bool(flags & 0x10)

    # Compact only non-empty instruments (0..11)
    inst_to_compact: dict[int, int] = {}
    samples: list[dict] = []
    for si in range(numsamples):
        soff = struct.unpack_from(">I", mmd, smplarr + si * 4)[0]
        if not soff:
            continue
        rep_w, replen_w, _mc, _mp, svol, strans = struct.unpack_from(">HHBBBb", mmd, song_off + si * 8)
        slen, _stype = struct.unpack_from(">Ih", mmd, soff)
        raw = bytearray(mmd[soff + 6 : soff + 6 + slen])
        # Trim trailing near-silence for one-shots, cap loop end for looped samples
        if replen_w > 1:
            rep_b = rep_w * 2
            replen_b = replen_w * 2
            trim_len = min(len(raw), rep_b + replen_b)
            if trim_len & 1:
                trim_len -= 1
            raw = raw[:trim_len]
            if rep_b + replen_b > len(raw):
                replen_b = max(0, len(raw) - rep_b)
        else:
            rep_b = 0
            replen_b = 0
            trim_len = len(raw)
            while trim_len > 2 and abs(struct.unpack("b", raw[trim_len - 1 : trim_len])[0]) <= 1:
                trim_len -= 1
            if trim_len & 1:
                trim_len = min(len(raw), trim_len + 1)
            raw = raw[:trim_len]
        if len(raw) & 1:
            raw.append(0)
        cidx = len(samples)
        inst_to_compact[si + 1] = cidx  # MMD1 instrument numbers are 1-based
        samples.append({
            "orig_inst": si + 1,
            "data": bytes(raw),
            "rep": rep_b,
            "replen": replen_b,
            "svol": svol,
            "strans": strans,
        })

    # Load all blocks
    blocks = []
    for bi in range(numblocks):
        boff = struct.unpack_from(">I", mmd, blockarr + bi * 4)[0]
        ntracks, nlines_m1, _binfo = struct.unpack_from(">HHI", mmd, boff)
        rows = []
        pos = boff + 8
        for _ln in range(nlines_m1 + 1):
            row = []
            for _t in range(ntracks):
                row.append(tuple(mmd[pos : pos + 4]))
                pos += 4
            rows.append(row)
        blocks.append(rows)

    # Simulate classic MED timing -> 50 Hz ST VBL delta stream
    # Classic MED tempo 33 ~= 50.0 Hz PAL VBL -> deftempo=30 ~= 45.45 Hz
    med_tick_hz = ST_VBL_HZ * (deftempo / 33.0) if deftempo > 0 else ST_VBL_HZ
    ticks_per_row = max(1, tempo2)

    ch_state = [{
        "smp": -1,
        "vol": 0,
        "base_per": 0,
        "cur_per": 0,
        "vib_spd": 0,
        "vib_dep": 0,
        "vib_pos": 0,
        "trm_spd": 0,
        "trm_dep": 0,
        "trm_pos": 0,
        "cmd": 0,
        "dat": 0,
        "last_note": 0,
        "last_inst": 0,
        "emitted_vol": -1,
        "emitted_step": -1,
    } for _ in range(4)]

    def note_to_period(note: int, strans: int) -> int:
        n = note + playtransp + strans
        n = max(1, min(len(MED_PERIODS) - 1, n))
        return MED_PERIODS[n]

    stream = bytearray()
    loop_stream_off = 0
    vbl_acc = 0.0
    total_vbls = 0

    def emit_trig(ch: int, smp_idx: int, vol64: int, per: int) -> None:
        v15 = max(0, min(15, int(round(vol64 * 15.0 / 64.0))))
        st = period_to_step16(per)
        stream.extend(struct.pack(">BBBBI", 0x01 + ch, smp_idx, 0, v15, st))
        ch_state[ch]["emitted_vol"] = v15
        ch_state[ch]["emitted_step"] = st

    def emit_per(ch: int, per: int) -> None:
        st = period_to_step16(per)
        if st != ch_state[ch]["emitted_step"]:
            stream.extend(struct.pack(">BBI", 0x10 + ch, 0, st))
            ch_state[ch]["emitted_step"] = st

    def emit_vol(ch: int, vol64: int) -> None:
        v15 = max(0, min(15, int(round(vol64 * 15.0 / 64.0))))
        if v15 != ch_state[ch]["emitted_vol"]:
            stream.extend(struct.pack(">BB", 0x20 + ch, v15))
            ch_state[ch]["emitted_vol"] = v15

    # Walk playseq[0..songlen-1] once; block 1 is the loop target from cmd 0x0b 0x01
    for seq_idx, blk_idx in enumerate(playseq):
        if blk_idx == 1 and loop_stream_off == 0:
            loop_stream_off = len(stream)
        rows = blocks[blk_idx]
        for row_idx, row in enumerate(rows):
            jump_target = None
            for t in range(ticks_per_row):
                if t == 0:
                    for ch in range(4):
                        note, ins, cmd, dat = row[ch]
                        cs = ch_state[ch]
                        cs["cmd"] = cmd
                        cs["dat"] = dat

                        if ins != 0 and ins in inst_to_compact:
                            cs["last_inst"] = ins
                            cs["smp"] = inst_to_compact[ins]
                            cs["vol"] = samples[cs["smp"]]["svol"]

                        if cmd == 0x0C:
                            v = dat if vol_hex else bcd_to_dec(dat)
                            cs["vol"] = max(0, min(64, v))
                        elif cmd == 0x04:
                            if dat & 0xF0:
                                cs["vib_spd"] = (dat >> 4) & 0xF
                            if dat & 0x0F:
                                cs["vib_dep"] = dat & 0x0F
                        elif cmd == 0x07:
                            if dat & 0xF0:
                                cs["trm_spd"] = (dat >> 4) & 0xF
                            if dat & 0x0F:
                                cs["trm_dep"] = dat & 0x0F
                        elif cmd == 0x0B:
                            jump_target = dat

                        triggered = False
                        if note != 0 and cs["smp"] >= 0:
                            cs["last_note"] = note
                            strans = samples[cs["smp"]]["strans"]
                            cs["base_per"] = note_to_period(note, strans)
                            cs["cur_per"] = cs["base_per"]
                            if cmd == 0x11:
                                cs["base_per"] = max(113, cs["base_per"] - dat)
                                cs["cur_per"] = cs["base_per"]
                            elif cmd == 0x12:
                                cs["base_per"] = min(856, cs["base_per"] + dat)
                                cs["cur_per"] = cs["base_per"]
                            emit_trig(ch, cs["smp"], cs["vol"], cs["cur_per"])
                            triggered = True
                        else:
                            if cmd == 0x11 and cs["base_per"] > 0:
                                cs["base_per"] = max(113, cs["base_per"] - dat)
                                cs["cur_per"] = cs["base_per"]
                            elif cmd == 0x12 and cs["base_per"] > 0:
                                cs["base_per"] = min(856, cs["base_per"] + dat)
                                cs["cur_per"] = cs["base_per"]
                            if not triggered and cs["smp"] >= 0:
                                if cmd == 0x0C:
                                    emit_vol(ch, cs["vol"])
                                if cmd in (0x11, 0x12) and cs["cur_per"] > 0:
                                    emit_per(ch, cs["cur_per"])
                else:
                    # Ticks 1..ticks_per_row-1: handle continuous effects
                    for ch in range(4):
                        cs = ch_state[ch]
                        cmd, dat = cs["cmd"], cs["dat"]
                        if cs["smp"] < 0:
                            continue
                        if cmd == 0x00 and dat != 0 and cs["last_note"] > 0:
                            semi = (0, (dat >> 4) & 0xF, dat & 0xF)[t % 3]
                            strans = samples[cs["smp"]]["strans"]
                            p = note_to_period(cs["last_note"] + semi, strans)
                            emit_per(ch, p)
                        elif cmd == 0x01 and cs["base_per"] > 0:
                            cs["base_per"] = max(113, cs["base_per"] - dat)
                            cs["cur_per"] = cs["base_per"]
                            emit_per(ch, cs["cur_per"])
                        elif cmd == 0x02 and cs["base_per"] > 0:
                            cs["base_per"] = min(856, cs["base_per"] + dat)
                            cs["cur_per"] = cs["base_per"]
                            emit_per(ch, cs["cur_per"])
                        elif cmd == 0x04 and cs["base_per"] > 0:
                            delta = (SINE_TBL[cs["vib_pos"] & 63] * cs["vib_dep"]) >> 7
                            cs["vib_pos"] = (cs["vib_pos"] + cs["vib_spd"]) & 63
                            emit_per(ch, max(113, min(856, cs["base_per"] + delta)))
                        elif cmd == 0x07:
                            delta = (SINE_TBL[cs["trm_pos"] & 63] * cs["trm_dep"]) >> 6
                            cs["trm_pos"] = (cs["trm_pos"] + cs["trm_spd"]) & 63
                            emit_vol(ch, max(0, min(64, cs["vol"] + delta)))
                        elif cmd == 0x0F and dat == 0xF1 and t == 3 and cs["last_note"] > 0:
                            emit_trig(ch, cs["smp"], cs["vol"], cs["base_per"])

                # Map 45.45 Hz MED tick onto >=1 ST 50 Hz VBL tick
                vbl_acc += ST_VBL_HZ / med_tick_hz
                n_vbl = int(vbl_acc)
                vbl_acc -= n_vbl
                for _ in range(n_vbl):
                    stream.extend(b"\x00\x00")
                    total_vbls += 1

            if jump_target is not None:
                break

    # Emit loop command back to start of Block 1
    stream.extend(b"\xfe\x00")
    assert len(stream) % 2 == 0

    # Pack FILES/F19MUS at F19MUS_BASE ($0d1000)
    hdr_len = 20
    samp_tbl_len = len(samples) * 16
    stream_addr = F19MUS_BASE + hdr_len + samp_tbl_len
    loop_addr = stream_addr + loop_stream_off
    pcm_addr = stream_addr + len(stream)
    assert (stream_addr % 2) == 0 and (loop_addr % 2) == 0 and (pcm_addr % 2) == 0

    samp_tbl = bytearray(samp_tbl_len)
    pcm_blob = bytearray()
    cur = pcm_addr
    for i, s in enumerate(samples):
        d = s["data"]
        assert len(d) % 2 == 0
        s_start = cur
        s_len = len(d)
        if s["replen"] > 2:
            l_ptr = s_start + s["rep"]
            l_len = s["replen"]
        else:
            l_ptr = 0
            l_len = 0
        struct.pack_into(">IIII", samp_tbl, i * 16, s_start, s_len, l_ptr, l_len)
        pcm_blob.extend(d)
        cur += s_len

    hdr = struct.pack(">4sHHIII", b"F19M", len(samples), 0, stream_addr, loop_addr, F19MUS_BASE + hdr_len)
    blob = hdr + bytes(samp_tbl) + bytes(stream) + bytes(pcm_blob)
    assert len(blob) <= F19MUS_MAX, f"F19MUS too large: {len(blob)} > {F19MUS_MAX}"

    info = {
        "num_samples": len(samples),
        "sample_bytes": len(pcm_blob),
        "stream_bytes": len(stream),
        "total_bytes": len(blob),
        "total_vbls": total_vbls,
        "duration_s": round(total_vbls / ST_VBL_HZ, 2),
        "loop_stream_off": loop_stream_off,
        "med_tick_hz": round(med_tick_hz, 2),
    }
    return blob, info


def verify_and_render_music(blob: bytes, seconds: float = 12.0, export_wav: bool = False) -> dict:
    """Validate alignment, bounds, and mix N seconds using the exact 68k VOL_TBL algorithm."""
    magic, n_smp, _res, stream_addr, loop_addr, tbl_addr = struct.unpack_from(">4sHHIII", blob, 0)
    assert magic == b"F19M"
    # Build exact 68k VOL_TBL: clamp(-63, 63, round(s * v / 30)) -> integer trunc matches 68k divs!
    vol_tbl = []
    for v in range(16):
        row = []
        for b in range(256):
            s = b - 256 if b >= 128 else b
            val = int((s * v) / 30)  # matches 68000 divs truncation toward zero
            val = max(-63, min(63, val))
            row.append(val)
        vol_tbl.append(row)

    descs = []
    for i in range(n_smp):
        off = tbl_addr - F19MUS_BASE + i * 16
        descs.append(struct.unpack_from(">IIII", blob, off))

    # Walk entire stream once to validate alignment & opcodes
    pos = stream_addr - F19MUS_BASE
    n_cmds = 0
    while True:
        assert (pos & 1) == 0, f"Odd stream pos {pos}"
        op, arg = blob[pos], blob[pos + 1]
        pos += 2
        n_cmds += 1
        if op == 0x00:
            continue
        if op == 0xFE:
            break
        if 0x01 <= op <= 0x04:
            _z, _v = blob[pos], blob[pos + 1]
            _st, = struct.unpack_from(">I", blob, pos + 2)
            assert arg < n_smp and _v <= 15 and 0 < _st < (1 << 20)
            pos += 6
        elif 0x10 <= op <= 0x13:
            _st, = struct.unpack_from(">I", blob, pos)
            assert 0 < _st < (1 << 20)
            pos += 4
        elif 0x20 <= op <= 0x23:
            assert arg <= 15
        elif 0x30 <= op <= 0x33:
            pass
        else:
            raise AssertionError(f"Unknown opcode 0x{op:02x} at stream offset {pos-2}")

    # Simulate mixing
    n_vbls = int(round(seconds * ST_VBL_HZ))
    cur = stream_addr - F19MUS_BASE
    chs = [{"ptr": 0, "len": 0, "nptr": 0, "nlen": 0, "pos": 0, "step": 0, "vol": 0, "act": False} for _ in range(4)]
    stereo = bytearray()
    sum_l2 = sum_r2 = 0.0
    n_frames = 0
    peak_l = peak_r = 0
    loops = 0

    for _v in range(n_vbls):
        while True:
            op, arg = blob[cur], blob[cur + 1]
            cur += 2
            if op == 0x00:
                break
            elif op == 0xFE:
                cur = loop_addr - F19MUS_BASE
                loops += 1
            elif 0x01 <= op <= 0x04:
                ch = op - 1
                _z, v = blob[cur], blob[cur + 1]
                st, = struct.unpack_from(">I", blob, cur + 2)
                cur += 6
                sp, sl, lp, ll = descs[arg]
                chs[ch].update(ptr=sp, len=sl, nptr=lp, nlen=ll, pos=0, step=st, vol=v, act=True)
            elif 0x10 <= op <= 0x13:
                ch = op - 0x10
                st, = struct.unpack_from(">I", blob, cur)
                cur += 4
                chs[ch]["step"] = st
            elif 0x20 <= op <= 0x23:
                chs[op - 0x20]["vol"] = arg
            elif 0x30 <= op <= 0x33:
                chs[op - 0x30]["act"] = False

        for _s in range(DMA_SLOT_SAMPS):
            acc = [0, 0]
            for ch_idx, side in ((0, 0), (3, 0), (1, 1), (2, 1)):
                c = chs[ch_idx]
                if not c["act"] or c["vol"] == 0:
                    continue
                ip = c["pos"] >> 16
                if ip >= c["len"]:
                    if c["nlen"] > 2:
                        ip -= c["len"]
                        c["ptr"] = c["nptr"]
                        c["len"] = c["nlen"]
                        if ip >= c["len"]:
                            ip = 0
                        c["pos"] = (ip << 16) | (c["pos"] & 0xFFFF)
                    else:
                        c["act"] = False
                        continue
                boff = c["ptr"] - F19MUS_BASE + ip
                assert 0 <= boff < len(blob), f"OOB sample read {hex(c['ptr']+ip)}"
                raw_b = blob[boff]
                acc[side] += vol_tbl[c["vol"]][raw_b]
                c["pos"] += c["step"]
            l_v = max(-127, min(127, acc[0]))
            r_v = max(-127, min(127, acc[1]))
            sum_l2 += l_v * l_v
            sum_r2 += r_v * r_v
            peak_l = max(peak_l, abs(l_v))
            peak_r = max(peak_r, abs(r_v))
            stereo.append(l_v & 0xFF)
            stereo.append(r_v & 0xFF)
            n_frames += 1

    rms_l = math.sqrt(sum_l2 / max(1, n_frames))
    rms_r = math.sqrt(sum_r2 / max(1, n_frames))
    assert rms_l > 2.0 and rms_r > 2.0, f"Silent stereo channel! rms_l={rms_l:.2f}, rms_r={rms_r:.2f}"
    if export_wav:
        write_wav_s8(WAV_DIR / "title_mmd1.wav", bytes(stereo), int(round(MUS_DST_RATE)), channels=2)
    return {
        "stream_cmds": n_cmds,
        "rms_l": round(rms_l, 2),
        "rms_r": round(rms_r, 2),
        "peak_l": peak_l,
        "peak_r": peak_r,
        "loops": loops,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--verify-audio", action="store_true")
    ap.add_argument("--export-wavs", action="store_true")
    ap.add_argument("--out-dir", default=str(GAME_DIR / "work" / "audio"))
    args = ap.parse_args()

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    sfx_blob = build_f19sfx_blob(export_wavs=args.export_wavs)
    mus_blob, mus_info = compile_play2_mmd1()
    (out_dir / "F19SFX").write_bytes(sfx_blob)
    (out_dir / "F19MUS").write_bytes(mus_blob)

    print(f"F19SFX: {len(sfx_blob):6,d} / {F19SFX_MAX:,d} B ({len(F19_SFX_MAP)} slots @ 6,258 Hz)")
    print(f"F19MUS: {len(mus_blob):6,d} / {F19MUS_MAX:,d} B | {mus_info}")

    if args.verify_audio:
        chk = verify_and_render_music(mus_blob, seconds=42.0 if args.export_wavs else 12.0, export_wav=args.export_wavs)
        print(f"AUDIO VERIFY OK: {chk}")


if __name__ == "__main__":
    main()
