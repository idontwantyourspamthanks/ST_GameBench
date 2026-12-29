#!/usr/bin/env python3
"""Build SB2SFX.BIN — authentic Amiga Speedball 2 in-game 8-bit signed PCM SFX
bank for Atari STe DMA audio ($ff8900..$ff8924, 12,517 Hz mono mode $81).

Extracts the 6 uncompressed 1991 Amiga v1.00 in-game PCM SFX segments directly
from alt/amiga/Speedball 2 v1.00 [cr CLS - RZR].adf (0xd1600..0xd78e0,
DC offset -0.1..-0.3) and maps only confirmed in-match ST SFX IDs.
Unmapped IDs (including crisp UI/menu blips SFX 4, 19, 20) pass through
cleanly to the original YM2149 sound effects.
"""
from __future__ import annotations

import struct
from pathlib import Path

HERE = Path(__file__).resolve().parent
GAME = HERE.parent
CR_ADF = GAME / "alt/amiga/Speedball 2 - Brutal Deluxe v1.00 (1991-01-07)(Image Works)[cr CLS - RZR].adf"
OUT_BIN = GAME / "build/SPEEDB2/FILES/SB2SFX.BIN"
N_SLOTS = 40

# Authentic in-game Amiga v1.00 PCM segments (verified DC ~ -0.1..-0.3)
INGAME_SAMPLES: dict[str, tuple[int, int]] = {
    "impact_tackle":  (0xD1600, 0xD2000),  # 2560 B: sharp attack, fast decay
    "metal_clang":    (0xD2800, 0xD3700),  # 3840 B: metallic bumper/wall ring
    "ball_bounce":    (0xD3800, 0xD4020),  # 2080 B: punchy bounce -> silence
    "goal_horn_thud": (0xD4200, 0xD4F00),  # 3328 B: low resonant horn/thud
    "crowd_burst":    (0xD5200, 0xD6000),  # 3584 B: broadband crowd cheer
    "stadium_cheer":  (0xD6200, 0xD78E0),  # 5856 B: long stadium roar
}

# Confirmed in-match ST SFX ID (d0 in jsr $0134b4) -> (sample_name, priority, mute_ym)
# Unlisted IDs (incl. menu blips 4, 19, 20) stay on YM2149 passthrough.
SLOT_MAP: dict[int, tuple[str, int, int]] = {
    2:  ("ball_bounce",    3, 1),  # 3 in-match sites
    8:  ("crowd_burst",    5, 1),  # 2 sites
    9:  ("metal_clang",    4, 1),  # 4 bumper/wall sites
    10: ("impact_tackle",  4, 1),
    15: ("impact_tackle",  4, 1),
    16: ("metal_clang",    4, 1),
    22: ("goal_horn_thud", 6, 1),  # 2 major event sites
    26: ("impact_tackle",  4, 1),
    27: ("stadium_cheer",  6, 1),
    37: ("crowd_burst",    5, 1),
    39: ("goal_horn_thud", 5, 1),  # 6 whistle/transition sites
}


def normalize_s8(raw: bytes, target_peak: int = 112) -> bytes:
    sv = [b - 256 if b >= 128 else b for b in raw]
    peak = max(abs(x) for x in sv) or 1
    gain = min(2.0, target_peak / peak)
    out = bytearray()
    n = len(sv)
    fade = min(48, n // 12)
    for i, x in enumerate(sv):
        g = gain
        if i < fade:
            g *= i / fade
        elif i >= n - fade:
            g *= (n - 1 - i) / fade
        v = max(-128, min(127, int(round(x * g))))
        out.append(v & 0xFF)
    if len(out) & 1:
        out.append(0)
    return bytes(out)


def main() -> None:
    if not CR_ADF.exists():
        raise SystemExit(f"Missing {CR_ADF}")
    adf = CR_ADF.read_bytes()

    hdr_size = 8 + N_SLOTS * 12
    pcm_blob = bytearray()
    name_to_loc: dict[str, tuple[int, int]] = {}
    for name, (s, e) in INGAME_SAMPLES.items():
        pcm = normalize_s8(adf[s:e])
        if len(pcm_blob) & 1:
            pcm_blob.append(0)
        name_to_loc[name] = (hdr_size + len(pcm_blob), len(pcm))
        pcm_blob.extend(pcm)

    hdr = bytearray()
    hdr.extend(b"SB2S")
    hdr.extend(struct.pack(">HBB", N_SLOTS, 0x81, 0))  # $81 = 12,517 Hz mono
    mapped = 0
    for sid in range(N_SLOTS):
        if sid in SLOT_MAP:
            name, prio, mute_ym = SLOT_MAP[sid]
            rel_off, plen = name_to_loc[name]
            hdr.extend(struct.pack(">IIHBB", rel_off, plen, prio, mute_ym, 0))
            mapped += 1
        else:
            hdr.extend(struct.pack(">IIHBB", 0, 0, 0, 0, 0))

    assert len(hdr) == hdr_size
    blob = bytes(hdr) + bytes(pcm_blob)
    OUT_BIN.parent.mkdir(parents=True, exist_ok=True)
    OUT_BIN.write_bytes(blob)
    print(f"Built {OUT_BIN}: {len(blob):6d} bytes ({mapped}/{N_SLOTS} slots mapped, {len(name_to_loc)} unique Amiga in-game SFX)")


if __name__ == "__main__":
    main()
