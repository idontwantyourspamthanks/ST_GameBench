#!/usr/bin/env python3
"""Build FILES/BKOSND.SND: Kick Off 2 Amiga 6258 Hz mono signed 8-bit STE DMA PCM bank.

Slots 0..16: Kick Off 2 Amiga samples (exact indices preserved for KO2 sound scripts).
Header: 17 x 12-byte entries = (offset.l, length.l, dma_mode.w, pad.w).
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
KO2_SND = find_game_dir(ROOT.parents[2], "kick-off-2") / "work" / "amiga" / "extracted" / "sounds"
OUT_FILES = ROOT / "build" / "game" / "FILES"

PAL_CLK = 3546895.0
TARGET_HZ = 6258.0
DMA_MODE_6K = 0x0080
MAX_BANK = 76 * 1024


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
        if fade and j >= n_out - 128:
            v = int(v * (n_out - 1 - j) / 128.0)
        out[j] = max(-128, min(127, v)) & 0xFF
    return bytes(out)


def main() -> None:
    OUT_FILES.mkdir(parents=True, exist_ok=True)
    raw_s = KO2_SND.read_bytes()
    tpos = len(raw_s) - 68
    offs = struct.unpack(">17I", raw_s[tpos:])

    hdr = bytearray()
    body = bytearray()
    n_slots = 17
    hdr_size = n_slots * 12

    ko2_max = {12: 6100, 13: 9000}
    for i in range(17):
        o = offs[i]
        period, slen = struct.unpack(">HI", raw_s[o : o + 6])
        pcm = raw_s[o + 6 : o + 6 + slen]
        hz = PAL_CLK / period if period else TARGET_HZ
        resamp = resample_s8(pcm, hz, TARGET_HZ, max_len=ko2_max.get(i), fade=(i in ko2_max))
        hdr.extend(struct.pack(">IIHH", hdr_size + len(body), len(resamp), DMA_MODE_6K, 0))
        body.extend(resamp)

    out = bytes(hdr + body)
    assert len(out) <= MAX_BANK, f"BKOSND.SND too large: {len(out)} > {MAX_BANK}"
    (OUT_FILES / "BKOSND.SND").write_bytes(out)
    print(f"Built BKOSND.SND: {len(out)} bytes ({n_slots} KO2 Amiga samples @ 6258 Hz STE DMA, max {MAX_BANK})")


if __name__ == "__main__":
    main()
