#!/usr/bin/env python3
"""Build FILES/SKOSND.SND: unified 6258 Hz mono signed 8-bit STE DMA PCM bank.

Slots 0..16 : Kick Off 2 Amiga samples (exact indices preserved for KO2 sound scripts!)
Slots 17..25: Sensible Soccer Amiga 8SVX / ST samples:
  17 = goal1e (crowd roar, trimmed & faded)
  18 = miss3c (miss / ooh)
  19 = cjcgoodsave (good save / applause)
  20 = hitwoodwork (woodwork clang)
  21 = cjywhis (short whistle)
  22 = endwhistles (long whistle)
  23 = bassdrumsound (crisp Sensi kick thump)
  24 = BOUNCE.ST (ball bounce)
  25 = goal1e short tail

Header: 26 x 12-byte entries = (offset.l, length.l, dma_mode.w, pad.w)
Max total size: 96 KB (loaded at $090000..$0A7FFF).
"""
from __future__ import annotations

import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
KO2_SND = ROOT.parents[2] / "games" / "4-released" / "kick-off-2" / "work" / "amiga" / "extracted" / "sounds"
SENSI_D2 = ROOT.parents[2] / "games" / "4-released" / "sensible-player-manager" / "work" / "extracted" / "disk2"
AMIGA_ADF = (
    ROOT.parents[2]
    / "games"
    / "1-queue"
    / "sensible-soccer"
    / "alt"
    / "amiga"
    / "Sensible Soccer - European Champions v1.1 (1992-10-26)(Renegade)(M4)(Disk 2 of 2)[cr Ministry].adf"
)
OUT_FILES = ROOT / "build" / "game" / "FILES"

PAL_CLK = 3546895.0
TARGET_HZ = 6258.0
DMA_MODE_6K = 0x0080   # 6258 Hz mono signed 8-bit PCM (matches KO2 scripts + keeps bank compact!)
MAX_BANK = 96 * 1024


def load_amiga_disk2_files() -> dict[str, bytes]:
    adf = AMIGA_ADF.read_bytes()
    assert adf[0x2C00:0x2C0A] == b"Sensi disk"
    cnt = struct.unpack(">I", adf[0x2C18:0x2C1C])[0]
    files: dict[str, bytes] = {}
    for i in range(cnt):
        e = adf[0x2C20 + i * 32 : 0x2C40 + i * 32]
        name = e[:16].split(b"\x00", 1)[0].decode("latin1")
        trk, sec = e[26], e[27]
        sz = struct.unpack(">I", e[28:32])[0]
        cur_t, cur_s = trk, sec
        out = bytearray()
        while len(out) < sz:
            off = cur_t * 0x1600 + cur_s * 0x200
            blk = adf[off : off + 512]
            out.extend(blk[:510])
            cur_t, cur_s = blk[510], blk[511]
            if cur_t == 0 and cur_s == 0:
                break
        files[name.lower()] = bytes(out[:sz])
    return files


def extract_8svx(blob: bytes) -> tuple[float, bytes]:
    assert blob[:4] == b"FORM" and blob[8:12] == b"8SVX"
    pos = 12
    rate = TARGET_HZ
    body = b""
    while pos + 8 <= len(blob):
        cid = blob[pos : pos + 4]
        csz = struct.unpack(">I", blob[pos + 4 : pos + 8])[0]
        cd = blob[pos + 8 : pos + 8 + csz]
        if cid == b"VHDR":
            rate = float(struct.unpack(">H", cd[12:14])[0])
        elif cid == b"BODY":
            body = cd
        pos += 8 + ((csz + 1) & ~1)
    return rate, body


def resample_s8(pcm: bytes, src_hz: float, dst_hz: float, max_len: int | None = None, fade: bool = False) -> bytes:
    if len(pcm) <= 8:
        return b"\x00\x00"
    n_out = max(2, int(round(len(pcm) * dst_hz / src_hz)) & ~1)
    if max_len is not None and n_out > max_len:
        n_out = max_len & ~1
    ratio = (len(pcm) - 1) / max(1, (int(round(len(pcm) * dst_hz / src_hz)) & ~1) - 1)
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
    n_slots = 26
    hdr_size = n_slots * 12

    # Slots 0..16: KO2 Amiga samples
    ko2_max = {12: 6100, 13: 9000}
    for i in range(17):
        o = offs[i]
        period, slen = struct.unpack(">HI", raw_s[o : o + 6])
        pcm = raw_s[o + 6 : o + 6 + slen]
        hz = PAL_CLK / period if period else TARGET_HZ
        resamp = resample_s8(pcm, hz, TARGET_HZ, max_len=ko2_max.get(i), fade=(i in ko2_max))
        hdr.extend(struct.pack(">IIHH", hdr_size + len(body), len(resamp), DMA_MODE_6K, 0))
        body.extend(resamp)

    # Slots 17..25: Sensible Soccer Amiga 8SVX / ST samples
    amiga = load_amiga_disk2_files()
    sensi_specs = [
        ("goal1e", 11000, True),       # 17: goal roar
        ("miss3c", 7000, True),        # 18: miss / ooh
        ("cjcgoodsave", 6500, True),   # 19: good save / applause
        ("hitwoodwork", 3200, True),   # 20: woodwork
        ("cjywhis", 2600, True),       # 21: short whistle
        ("endwhistles", 6500, True),   # 22: long whistle
        ("bassdrumsound", 2000, False),# 23: Sensi kick thump (raw signed PCM)
        ("BOUNCE.ST", 1600, True),     # 24: ball bounce
        ("goal1e", 5500, True),        # 25: shorter goal roar tail
    ]
    for name, max_l, fade in sensi_specs:
        if name == "BOUNCE.ST":
            hz, pcm = extract_8svx((SENSI_D2 / "BOUNCE.ST").read_bytes())
        elif name == "bassdrumsound":
            hz, pcm = 12517.0, amiga[name.lower()]
        else:
            hz, pcm = extract_8svx(amiga[name.lower()])
        resamp = resample_s8(pcm, hz, TARGET_HZ, max_len=max_l, fade=fade)
        hdr.extend(struct.pack(">IIHH", hdr_size + len(body), len(resamp), DMA_MODE_6K, 0))
        body.extend(resamp)

    out = bytes(hdr + body)
    assert len(out) <= MAX_BANK, f"SKOSND.SND too large: {len(out)} > {MAX_BANK}"
    (OUT_FILES / "SKOSND.SND").write_bytes(out)
    print(f"Built SKOSND.SND: {len(out)} bytes ({n_slots} samples @ 6258 Hz STE DMA, max {MAX_BANK})")


if __name__ == "__main__":
    main()
