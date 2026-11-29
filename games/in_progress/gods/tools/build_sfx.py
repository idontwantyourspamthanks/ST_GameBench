#!/usr/bin/env python3
"""Build STE DMA SFX banks (GODSSFXL.BIN for 1 MB STE, GODSSFXH.BIN for 2 MB+ STE)
from Amiga Gods Disk 1 (bm.2).

Bank binary layout (loaded to $0a3400 on 1 MB STE, $100000 on 2 MB+ STE):
  +$0000 (4 B):   'GSFX' ($47534658) magic
  +$0004 (440 B): 55 entries * 8 bytes (indexed by ST SFX ID 0..54):
                    +0.l: sample byte offset from bank base (0 = fallback to YM2149)
                    +4.w: sample length in bytes (even)
                    +6.b: STE DMA mode ($80 = 6258 Hz mono, $81 = 12517 Hz mono)
                    +7.b: flags (0 = DMA play, 1 = fallback YM)
  +$01bc (...):   Even-aligned 8-bit signed PCM samples (Amiga native = STE DMA native!)
"""
from __future__ import annotations

import math
import struct
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
ADF_PATH = GAME / "alt/amiga/Gods v1.00 (1991-03-28)(Renegade)(Disk 1 of 2)[cr CSL].adf"
WORK_AMIGA = GAME / "work/amiga"
BUILD = GAME / "build/game"

BM2_BASE = 0x84
NUM_SFX = 55

# Exact 68k call-site verified mapping: ST $02006c ID -> Amiga $01faf6 ID
ST_TO_AM = {
    0: 0, 1: 1, 2: 2, 3: 3, 4: 4, 5: 5, 6: 6, 7: 7, 8: 8,
    10: 9, 11: 10, 12: 11, 13: 16, 14: 17, 15: 18, 17: 20, 18: 21, 19: 22,
    21: 24, 25: 29, 26: 30, 27: 31, 28: 32, 29: 33, 30: 34, 31: 35,
    33: 36, 34: 37, 35: 38, 36: 65, 37: 61, 38: 39, 39: 60, 40: 57,
    41: 49, 42: 58, 43: 59, 44: 52, 45: 64, 46: 61, 48: 62, 49: 44,
    50: 56, 51: 53, 54: 48,
}


def decompress_bb(src: bytes) -> bytes:
    out = bytearray()
    pos = 0
    n = len(src)
    while pos + 2 <= n:
        chunk_len = src[pos] | (src[pos + 1] << 8)
        pos += 2
        if chunk_len == 0:
            break
        chunk_base = len(out)
        chunk_end = pos + chunk_len
        while pos < chunk_end:
            b = src[pos]
            pos += 1
            if b < 0x80:
                out.extend(src[pos : pos + b])
                pos += b
            else:
                if b == 0xFF:
                    cnt = src[pos] | (src[pos + 1] << 8)
                    pos += 2
                else:
                    cnt = b & 0x7F
                off = src[pos] | (src[pos + 1] << 8)
                pos += 2
                if off >= 0x8000:
                    off -= 0x10000
                ref = chunk_base + off
                for _ in range(cnt):
                    out.append(out[ref])
                    ref += 1
    return bytes(out)


def load_bm2() -> bytes:
    cached = WORK_AMIGA / "bm2.bin"
    if cached.exists():
        return cached.read_bytes()
    adf = ADF_PATH.read_bytes()
    bm2 = decompress_bb(adf[725 * 512 : (725 + 360) * 512])
    WORK_AMIGA.mkdir(parents=True, exist_ok=True)
    cached.write_bytes(bm2)
    return bm2


def resample_signed8(raw: bytes, src_hz: int, dst_hz: int, max_len: int | None = None,
                     target_peak: float = 105.0, smooth: bool = False) -> bytes:
    """Linear-interpolated resample of 8-bit signed PCM with click-free fades & Amiga volume scaling."""
    n = len(raw)
    if n == 0:
        return b""
    samples = [b - 256 if b >= 128 else b for b in raw]
    # Trim trailing near-silence
    end = n
    while end > 64 and abs(samples[end - 1]) <= 2:
        end -= 1
    samples = samples[:end]
    n = len(samples)

    out_n = max(16, int(round(n * dst_hz / src_hz)))
    if max_len is not None and out_n > max_len:
        out_n = max_len
    out_n &= ~1  # STE DMA requires even byte length

    ratio = src_hz / dst_hz
    out = bytearray(out_n)
    fade_in = min(max(8, int(dst_hz * 0.002)), out_n // 8)
    fade_out = min(max(16, int(dst_hz * 0.005)), out_n // 4)
    if max_len is not None and out_n == (max_len & ~1):
        fade_out = max(fade_out, int(out_n * 0.18))
    fade_start = out_n - fade_out

    vals = []
    peak = 1.0
    for i in range(out_n):
        pos = i * ratio
        idx = int(pos)
        frac = pos - idx
        if idx >= n - 1:
            v = float(samples[n - 1])
        else:
            v = samples[idx] * (1.0 - frac) + samples[idx + 1] * frac
        if i < fade_in:
            v *= i / fade_in
        elif i >= fade_start:
            v *= (out_n - i) / max(1, fade_out)
        if abs(v) > peak:
            peak = abs(v)
        vals.append(v)

    # Optional gentle 2-tap low-pass smoothing (removes harshness on footsteps at 6.25 kHz)
    if smooth and len(vals) > 2:
        vals = [vals[0]] + [0.5 * (vals[i - 1] + vals[i]) for i in range(1, len(vals))]
        peak = max(1.0, max(abs(v) for v in vals))

    gain = target_peak / peak if peak > 8.0 else 1.0
    for i, v in enumerate(vals):
        iv = max(-127, min(127, int(round(v * gain))))
        out[i] = iv & 0xFF
    return bytes(out)


def build_bank(bm2: bytes, compact_1mb: bool) -> bytes:
    def rd(va: int, ln: int) -> bytes:
        return bm2[va - BM2_BASE : va - BM2_BASE + ln]

    samples_meta = [struct.unpack(">HHHII", rd(0x3A38A + i * 14, 14)) for i in range(53)]

    def parse_script(sid: int):
        if sid == 0 or sid >= 137:
            return None
        ptr = struct.unpack(">I", rd(0x21C3A + sid * 4, 4))[0]
        if not (0x20000 <= ptr < 0x22000):
            return None
        b = rd(ptr, 48)
        smp_idx, note = None, None
        vols: list[int] = []
        i = 0
        while i < len(b):
            op = b[i]
            if op == 0xAC:
                break
            elif op == 0xD0 and i + 1 < len(b):
                if smp_idx is None:
                    smp_idx = b[i + 1]  # take FIRST sample in script (fixes ladder climb ST 13!)
                i += 2
            elif op == 0x80 and i + 1 < len(b):
                vols.append(b[i + 1])
                i += 2
            elif op >= 0x80:
                i += 2
            else:
                if note is None:
                    note = op
                i += 1
        max_v = max(vols) if vols else 48
        return (smp_idx, note, max_v)

    # Map each ST SFX ID -> (smp_idx, src_hz)
    id_to_smp: dict[int, tuple[int, int]] = {}
    smp_rates: dict[int, list[int]] = {}
    smp_vols: dict[int, list[int]] = {}
    for st_id, am_id in ST_TO_AM.items():
        am = rd(0x20BCE + am_id * 6, 6)
        sid = am[1]
        # AM_ID 8 (hero jump "heugh!") uses rand mode 6 -> scripts 0x17/0x18/0x19 (0x16 is dummy)
        if am_id == 8:
            sid = 0x17
        res = parse_script(sid)
        if not res or res[0] is None or res[0] >= len(samples_meta):
            continue
        smp_idx, note, max_v = res
        _flags, _loop, len_w, _addr, pt = samples_meta[smp_idx]
        if len_w * 2 <= 32:
            continue
        # On 1 MB compact bank, skip rare 14 KB smp 44 (ST 18) -> falls back to YM
        if compact_1mb and smp_idx == 44:
            continue
        # TRUE Amiga Richard Joseph period lookup ($20030): note * 8 into period table, UNSHIFTED Paula period!
        per = struct.unpack(">H", rd(pt + (note or 0x30) * 8, 2))[0]
        hz = int(3546895 / per) if per > 0 else 10000
        id_to_smp[st_id] = (smp_idx, hz)
        smp_rates.setdefault(smp_idx, []).append(hz)
        smp_vols.setdefault(smp_idx, []).append(max_v)

    header_size = 4 + NUM_SFX * 8
    pcm_blob = bytearray()
    smp_placed: dict[int, tuple[int, int, int]] = {}  # smp_idx -> (offset, length, dma_mode)

    for smp_idx in sorted(smp_rates.keys()):
        _flags, _loop, len_w, addr, _pt = samples_meta[smp_idx]
        raw = rd(addr, len_w * 2)
        src_hz = int(sum(smp_rates[smp_idx]) / len(smp_rates[smp_idx]))
        am_vol = max(smp_vols[smp_idx])
        # Map Amiga vol (1..60) -> clean STE peak (subtle footsteps ~32, jump ~72, chime ~82, loud ~108)
        target_peak = 28.0 + 80.0 * min(1.0, am_vol / 60.0)
        if smp_idx == 39:  # Hero footsteps & ladder steps (vol=6..18): subtle & crisp!
            target_peak = 38.0
        elif smp_idx == 31:  # Hero jump "heugh!": clear & punchy!
            target_peak = 76.0
        smooth = False  # True Amiga pitch (15.1 kHz) is already crisp & short!

        if compact_1mb:
            # Keep ultra-bright collection chime (smp 10, 29.5 kHz!) & sword clink (smp 12) at 12.5 kHz!
            if smp_idx in (10, 12):
                dst_hz = 12517
                dma_mode = 0x81
                cap = None  # only 840 B & 1146 B untrimmed!
            elif smp_idx in (17, 46, 48, 50):
                # Core explosions & metallic bonus drops: untrimmed metal drops (1644B), 0.34s explosions
                dst_hz = 6258
                dma_mode = 0x80
                cap = 2100
            elif smp_idx in (18, 29, 51, 52):
                # Rare 1s+ late-game ambient/boss rumbles: cap so core SFX stay untrimmed
                dst_hz = 6258
                dma_mode = 0x80
                cap = 550
            else:
                # All other core SFX (footsteps 770B, ladder 770B, jump 1064B, weapons, hits): UNTRIMMED!
                dst_hz = 6258
                dma_mode = 0x80
                cap = 1100
            pcm = resample_signed8(raw, src_hz, dst_hz, max_len=cap, target_peak=target_peak, smooth=smooth)
        else:
            if src_hz <= 7800:
                dst_hz = 6258
                dma_mode = 0x80
            else:
                dst_hz = 12517
                dma_mode = 0x81
            pcm = resample_signed8(raw, src_hz, dst_hz, max_len=None, target_peak=target_peak, smooth=smooth)

        off = header_size + len(pcm_blob)
        pcm_blob.extend(pcm)
        smp_placed[smp_idx] = (off, len(pcm), dma_mode)

    # Build header + table
    out = bytearray(b"GSFX")
    for st_id in range(NUM_SFX):
        if st_id in id_to_smp:
            smp_idx, _ = id_to_smp[st_id]
            off, ln, dma_mode = smp_placed[smp_idx]
            out.extend(struct.pack(">IHBB", off, ln, dma_mode, 0))
        else:
            out.extend(struct.pack(">IHBB", 0, 0, 0x80, 1))
    out.extend(pcm_blob)
    return bytes(out)


def main() -> None:
    bm2 = load_bm2()
    BUILD.mkdir(parents=True, exist_ok=True)

    bank_1mb = build_bank(bm2, compact_1mb=True)
    bank_2mb = build_bank(bm2, compact_1mb=False)

    assert len(bank_1mb) <= 24576, f"1 MB bank too large: {len(bank_1mb)} > 24576"
    (BUILD / "GODSSFXL.BIN").write_bytes(bank_1mb)
    (BUILD / "GODSSFXH.BIN").write_bytes(bank_2mb)

    print(f"Built GODSSFXL.BIN (1 MB STE):  {len(bank_1mb):6d} bytes ({len(bank_1mb)/1024:.1f} KB, limit 24.0 KB)")
    print(f"Built GODSSFXH.BIN (2 MB+ STE): {len(bank_2mb):6d} bytes ({len(bank_2mb)/1024:.1f} KB)")


if __name__ == "__main__":
    main()
