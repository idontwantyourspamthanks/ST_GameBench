#!/usr/bin/env python3
"""Render Nation 12 'Into The Wonderful' (Amiga Disk 1 bm.1 ProTracker MOD)
to STE DMA 8-bit signed PCM title-screen music files:

  - GODSMUSL.BIN (1 MB STE, loaded to $086000 during intro/title):
      <= 112 KB (18.3 s seamless loop at 6258 Hz mono, STE DMA mode $80)
  - GODSMUSH.BIN (2 MB+ STE, loaded to $120000 during intro/title):
      <= 768 KB (62.8 s seamless loop at 12517 Hz mono, STE DMA mode $81)

Binary header (8 bytes):
  +$00: 'GMUS' ($474d5553)
  +$04: PCM byte length (even, u32 big-endian; PCM starts at +$08)
"""
from __future__ import annotations

import struct
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
ADF_PATH = GAME / "alt/amiga/Gods v1.00 (1991-03-28)(Renegade)(Disk 1 of 2)[cr CSL].adf"
WORK_AMIGA = GAME / "work/amiga"
BUILD = GAME / "build/game"


def ensure_mod() -> Path:
    mod_path = WORK_AMIGA / "into_the_wonderful.mod"
    if mod_path.exists():
        return mod_path
    import build_sfx
    adf = ADF_PATH.read_bytes()
    bm1 = build_sfx.decompress_bb(adf[26 * 512 : (26 + 635) * 512])
    mk = bm1.find(b"M.K.")
    assert mk >= 1080, "M.K. signature not found in bm.1"
    ms = mk - 1080
    tot_smp = 0
    for i in range(31):
        so = ms + 20 + i * 30
        slen_w = struct.unpack(">H", bm1[so + 22 : so + 24])[0]
        tot_smp += slen_w * 2
    song_len = bm1[ms + 950]
    max_pat = max(bm1[ms + 952 : ms + 952 + song_len])
    mod_size = 1084 + (max_pat + 1) * 1024 + tot_smp
    WORK_AMIGA.mkdir(parents=True, exist_ok=True)
    mod_path.write_bytes(bm1[ms : ms + mod_size])
    return mod_path


def render_pcm(mod_path: Path, sample_rate: int, start_sec: float, duration_sec: float, max_bytes: int) -> bytes:
    """Render ProTracker MOD slice via ffmpeg libopenmpt to normalized 8-bit signed PCM."""
    cmd = [
        "ffmpeg", "-v", "error",
        "-i", str(mod_path),
        "-ss", f"{start_sec:.2f}",
        "-t", f"{duration_sec:.2f}",
        "-ac", "1",
        "-ar", str(sample_rate),
        # High-pass + strong loudness boost so 8-bit signed PCM uses full dynamic range (+/-105)
        "-af", "highpass=f=45,volume=3.4,alimiter=limit=0.92",
        "-f", "s8",
        "pipe:1",
    ]
    res = subprocess.run(cmd, check=True, capture_output=True)
    pcm = bytearray(res.stdout[: max_bytes & ~1])
    if len(pcm) & 1:
        pcm.pop()
    # Apply tiny 40 ms crossfade-ready fade-in/out at loop boundary to prevent clicks
    fade_n = min(int(sample_rate * 0.04), len(pcm) // 16)
    for i in range(fade_n):
        g = i / fade_n
        v0 = pcm[i] - 256 if pcm[i] >= 128 else pcm[i]
        pcm[i] = max(-128, min(127, int(round(v0 * g)))) & 0xFF
        j = len(pcm) - 1 - i
        v1 = pcm[j] - 256 if pcm[j] >= 128 else pcm[j]
        pcm[j] = max(-128, min(127, int(round(v1 * g)))) & 0xFF
    return bytes(pcm)


def main() -> None:
    mod_path = ensure_mod()
    BUILD.mkdir(parents=True, exist_ok=True)

    # 1 MB STE / unified safe map: 13.44 s = exact 7 bars @ 125 BPM (6258 Hz, <= 84 KB, seamless loop!)
    pcm_lo = render_pcm(mod_path, sample_rate=6258, start_sec=0.0, duration_sec=13.44, max_bytes=84108)
    hdr_lo = b"GMUS" + struct.pack(">I", len(pcm_lo))
    (BUILD / "GODSMUSL.BIN").write_bytes(hdr_lo + pcm_lo)

    # 2 MB+ STE / Mega STE: 39.0 s crisp 12517 Hz loop (<= 480 KB, $118000..$18ffff,
    # staying well below TOS 2.06 / HDDRIVER / Gamex memory at $1a0000+!)
    pcm_hi = render_pcm(mod_path, sample_rate=12517, start_sec=0.0, duration_sec=39.2, max_bytes=491512)
    hdr_hi = b"GMUS" + struct.pack(">I", len(pcm_hi))
    (BUILD / "GODSMUSH.BIN").write_bytes(hdr_hi + pcm_hi)

    print(f"Built GODSMUSL.BIN (1 MB STE):  {len(hdr_lo)+len(pcm_lo):7d} B ({len(pcm_lo)/6258:.1f}s @ 6258 Hz)")
    print(f"Built GODSMUSH.BIN (2 MB+ STE): {len(hdr_hi)+len(pcm_hi):7d} B ({len(pcm_hi)/12517:.1f}s @ 12517 Hz)")


if __name__ == "__main__":
    main()
