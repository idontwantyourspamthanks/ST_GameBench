#!/usr/bin/env python3
"""Build FILES/BKOSND.SND: 12.5 kHz KO2 Amiga SFX + iconic Speedball 2 voice/gong STE DMA bank.

Slots 0..16: Kick Off 2 Amiga samples @ 12,517 Hz (exact indices preserved for KO2 scripts).
Slot 17: Amiga Speedball 2 "ICE CREAM!" voice sample @ 12,517 Hz.
Slot 18: Amiga Speedball 2 "GET READY!" voice sample @ 12,517 Hz.
Slot 19: Amiga Speedball 2 Steel Gong sample @ 12,517 Hz.
Header: 20 x 12-byte entries = (offset.l, length.l, dma_mode.w, pad.w).
Loaded at $19d000..$1affff (76 KB budget).
Simultaneously, Speedball 2's relocated YM2149 PSG SFX driver runs on the YM2149!
"""
from __future__ import annotations

import struct
from pathlib import Path


def find_game_dir(bench: Path, slug: str) -> Path:
    for stage in ("4-released", "3-done", "2-in_progress", "1-queue", "0-abandoned"):
        p = bench / "games" / stage / slug
        if p.is_dir():
            return p
    matches = [p for p in sorted((bench / "games").glob(f"*/{slug}")) if p.is_dir()]
    if matches:
        return matches[0]
    raise FileNotFoundError(f"Game '{slug}' not found under {bench / 'games'}")


ROOT = Path(__file__).resolve().parent.parent
BENCH = ROOT.parents[3]
KO2_SND = find_game_dir(BENCH, "kick-off-2") / "work" / "amiga" / "extracted" / "sounds"
SB2_AMIGA_DIR = find_game_dir(BENCH, "speedball-2") / "alt" / "amiga"
SB2_ADF_CANDIDATES = (
    SB2_AMIGA_DIR / "Speedball 2 - Brutal Deluxe v1.00 (1991-01-07)(Image Works)[cr CLS - RZR].adf",
    SB2_AMIGA_DIR / "Speedball 2 - Brutal Deluxe v1.00 (1991-01-07)(Image Works)[b uncracked].adf",
)
OUT_FILES = ROOT / "build" / "game" / "FILES"

PAL_CLK = 3546895.0
TARGET_HZ = 12517.0
DMA_MODE_12K = 0x0081
SB2_SRC_HZ = 8287.0
MAX_BANK = 76 * 1024


def find_sb2_adf() -> Path:
    for p in SB2_ADF_CANDIDATES:
        if p.is_file():
            return p
    raise FileNotFoundError(f"Amiga Speedball 2 ADF not found under {SB2_AMIGA_DIR}")


def apply_edge_ramp(pcm: bytes, ramp: int = 64) -> bytes:
    if len(pcm) < ramp * 2:
        return pcm
    out = bytearray(pcm)
    for j in range(ramp):
        s_head = out[j] - 256 if out[j] >= 128 else out[j]
        out[j] = int(round(s_head * j / ramp)) & 0xFF
        k = len(out) - 1 - j
        s_tail = out[k] - 256 if out[k] >= 128 else out[k]
        out[k] = int(round(s_tail * j / ramp)) & 0xFF
    return bytes(out)


def load_ca1990_sample(adf: bytes, idx: int) -> bytes:
    off = 0x068140 + idx * 14
    _rep, wlen, boff, _loop, _flag = struct.unpack(">HHIIH", adf[off : off + 14])
    abs_off = 0x04DE00 + boff
    return adf[abs_off : abs_off + wlen * 2]


def resample_s8(pcm: bytes, src_hz: float, dst_hz: float, max_len: int | None = None, fade: bool = False) -> bytes:
    if len(pcm) <= 8:
        return b"\x00\x00"
    n_full = max(2, int(round(len(pcm) * dst_hz / src_hz)) & ~1)
    n_out = n_full
    if max_len is not None and n_out > max_len:
        n_out = max_len & ~1
    ratio = (len(pcm) - 1) / max(1, n_full - 1)
    out = bytearray(n_out)
    for j in range(n_out):
        pos = j * ratio
        k = int(pos)
        frac = pos - k
        s0 = pcm[k] - 256 if pcm[k] >= 128 else pcm[k]
        s1 = pcm[min(k + 1, len(pcm) - 1)]
        if s1 >= 128:
            s1 -= 256
        v = int(round(s0 + (s1 - s0) * frac))
        if fade and j >= n_out - 256:
            v = int(v * (n_out - 1 - j) / 256.0)
        out[j] = max(-128, min(127, v)) & 0xFF
    return bytes(out)


def main() -> None:
    OUT_FILES.mkdir(parents=True, exist_ok=True)
    raw_s = KO2_SND.read_bytes()
    tpos = len(raw_s) - 68
    offs = struct.unpack(">17I", raw_s[tpos:])

    sb2_adf = find_sb2_adf().read_bytes()

    hdr = bytearray()
    body = bytearray()
    n_slots = 20
    hdr_size = n_slots * 12

    ko2_max = {12: 12200, 13: 18000}
    for i in range(17):
        o = offs[i]
        period, slen = struct.unpack(">HI", raw_s[o : o + 6])
        pcm = raw_s[o + 6 : o + 6 + slen]
        hz = PAL_CLK / period if period else TARGET_HZ
        resamp = resample_s8(pcm, hz, TARGET_HZ, max_len=ko2_max.get(i), fade=(i in ko2_max))
        hdr.extend(struct.pack(">IIHH", hdr_size + len(body), len(resamp), DMA_MODE_12K, 0))
        body.extend(resamp)

    # Iconic Amiga Speedball 2 samples (slots 17..19 @ 12,517 Hz):
    ice_cream_raw = sb2_adf[0x0D1600:0x0D3F80]
    get_ready_raw = load_ca1990_sample(sb2_adf, 23) + (b"\x00" * 160) + load_ca1990_sample(sb2_adf, 32)
    gong_raw = load_ca1990_sample(sb2_adf, 20)

    sb2_slots = (
        ("ICE CREAM!", ice_cream_raw),
        ("GET READY!", get_ready_raw),
        ("STEEL GONG", gong_raw),
    )
    sb2_sizes = []
    for label, raw_pcm in sb2_slots:
        resamp = apply_edge_ramp(resample_s8(raw_pcm, SB2_SRC_HZ, TARGET_HZ), ramp=64)
        hdr.extend(struct.pack(">IIHH", hdr_size + len(body), len(resamp), DMA_MODE_12K, 0))
        body.extend(resamp)
        sb2_sizes.append(f"{label}={len(resamp)}B")

    out = bytes(hdr + body)
    assert len(out) <= MAX_BANK, f"BKOSND.SND too large: {len(out)} > {MAX_BANK}"
    (OUT_FILES / "BKOSND.SND").write_bytes(out)
    print(
        f"Built BKOSND.SND: {len(out)} bytes ({n_slots} samples @ 12517 Hz STE DMA, "
        f"max {MAX_BANK}; SB2: {', '.join(sb2_sizes)})"
    )


if __name__ == "__main__":
    main()
