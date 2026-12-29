#!/usr/bin/env python3
"""Build FILES/SKOSND.SND: unified hybrid STE DMA PCM bank (per-sample rates!).

Slots 0..16 : Kick Off 2 Amiga samples @ 6258 Hz ($0080) — exact indices preserved!
Slots 17..31: Sensible Soccer Amiga 8SVX / ST samples @ 12517 Hz ($0081):
  17 = goal1e (crowd roar)
  18 = miss3c (miss / ooh)
  19 = cjcgoodsave (good save / applause)
  20 = hitwoodwork (woodwork clang)
  21 = cjywhis (short whistle)
  22 = endwhistles (long / FT whistle)
  23 = bassdrumsound (crisp Sensi kick thump, native 12517 Hz)
  24 = BOUNCE.ST (ball bounce)
  25 = brilliant (crowd cheer / "brilliant!")
  26 = chantx (classic Amiga Sensi crowd chant)
  27 = comeonreds3b ("Come on!")
  28 = booo2 (crowd boo on fouls/cards/bad misses)
  29 = airhorn2c (classic stadium airhorn)
  30 = drums1c2 (stadium samba/snare drums)
  31 = longcrowd1c (ambient crowd swell)

Header: 32 x 12-byte entries = (offset.l, length.l, dma_mode.w, pad.w)
Max total size: 106 KB (loaded at $194800..$1AEFFF).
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
KO2_HZ = 6258.0
SENSI_HZ = 12517.0
DMA_MODE_6K = 0x0080   # 6258 Hz mono signed 8-bit PCM (matches KO2 scripts!)
DMA_MODE_12K = 0x0081  # 12517 Hz mono signed 8-bit PCM (matches Amiga Sensi 8SVX!)
MAX_BANK = 106 * 1024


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
    rate = SENSI_HZ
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


def smooth_edges(pcm: bytes, fade_in: int = 32, fade_out: int = 256) -> bytes:
    buf = bytearray(pcm)
    n = len(buf)
    if n < 4:
        return pcm
    fi = min(fade_in, n // 4)
    fo = min(fade_out, n // 2)
    for i in range(fi):
        s = buf[i] - 256 if buf[i] >= 128 else buf[i]
        buf[i] = int(round(s * i / max(1, fi))) & 0xFF
    for i in range(fo):
        idx = n - 1 - i
        s = buf[idx] - 256 if buf[idx] >= 128 else buf[idx]
        buf[idx] = int(round(s * i / max(1, fo))) & 0xFF
    return bytes(buf)


def resample_s8(pcm: bytes, src_hz: float, dst_hz: float, max_len: int | None = None, fade: bool = False) -> bytes:
    if len(pcm) <= 8:
        return b"\x00\x00"
    full_out = max(2, int(round(len(pcm) * dst_hz / src_hz)) & ~1)
    n_out = full_out
    if max_len is not None and n_out > max_len:
        n_out = max_len & ~1
    ratio = (len(pcm) - 1) / max(1, full_out - 1)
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
        out[j] = max(-128, min(127, v)) & 0xFF
    if fade:
        return smooth_edges(bytes(out), fade_in=16, fade_out=min(384, n_out // 4))
    return bytes(out)


def main() -> None:
    OUT_FILES.mkdir(parents=True, exist_ok=True)
    raw_s = KO2_SND.read_bytes()
    tpos = len(raw_s) - 68
    offs = struct.unpack(">17I", raw_s[tpos:])

    hdr = bytearray()
    body = bytearray()
    n_slots = 32
    hdr_size = n_slots * 12

    # Slots 0..16: KO2 Amiga samples @ 6258 Hz ($0080)
    ko2_max = {12: 6100, 13: 9000}
    for i in range(17):
        o = offs[i]
        period, slen = struct.unpack(">HI", raw_s[o : o + 6])
        pcm = raw_s[o + 6 : o + 6 + slen]
        hz = PAL_CLK / period if period else KO2_HZ
        resamp = resample_s8(pcm, hz, KO2_HZ, max_len=ko2_max.get(i), fade=(i in ko2_max))
        hdr.extend(struct.pack(">IIHH", hdr_size + len(body), len(resamp), DMA_MODE_6K, 0))
        body.extend(resamp)

    # Slots 17..31: Sensible Soccer Amiga 8SVX / ST samples @ 12517 Hz ($0081)
    amiga = load_amiga_disk2_files()
    sensi_specs = [
        ("goal1e", 8500, True),         # 17: goal roar
        ("miss3c", 7500, True),         # 18: miss / ooh
        ("cjcgoodsave", 7500, True),    # 19: good save / applause
        ("hitwoodwork", 5000, True),    # 20: woodwork
        ("cjywhis", 1800, True),        # 21: short whistle
        ("endwhistles", 7000, True),    # 22: long / FT whistle
        ("bassdrumsound", 1400, False), # 23: Sensi kick thump (native 12517 Hz raw signed PCM)
        ("BOUNCE.ST", 1600, True),      # 24: ball bounce
        ("brilliant", 7000, True),      # 25: crowd cheer / "brilliant!"
        ("chantx", 9000, True),         # 26: classic Amiga Sensi crowd chant
        ("comeonreds3b", 8500, True),   # 27: "Come on!"
        ("booo2", 6500, True),          # 28: crowd boo
        ("airhorn2c", 4000, True),      # 29: stadium airhorn
        ("drums1c2", 3800, True),       # 30: stadium samba/snare drums
        ("longcrowd1c", 6500, True),    # 31: ambient crowd swell
    ]
    for name, max_l, fade in sensi_specs:
        if name == "BOUNCE.ST":
            hz, pcm = extract_8svx((SENSI_D2 / "BOUNCE.ST").read_bytes())
        elif name == "bassdrumsound":
            hz, pcm = SENSI_HZ, amiga[name.lower()]
        else:
            hz, pcm = extract_8svx(amiga[name.lower()])
        resamp = resample_s8(pcm, hz, SENSI_HZ, max_len=max_l, fade=fade)
        hdr.extend(struct.pack(">IIHH", hdr_size + len(body), len(resamp), DMA_MODE_12K, 0))
        body.extend(resamp)

    out = bytes(hdr + body)
    assert len(out) <= MAX_BANK, f"SKOSND.SND too large: {len(out)} > {MAX_BANK}"
    (OUT_FILES / "SKOSND.SND").write_bytes(out)
    print(f"Built SKOSND.SND: {len(out)} bytes ({n_slots} samples: KO2 @ 6258 Hz + Sensi @ 12517 Hz, max {MAX_BANK})")


if __name__ == "__main__":
    main()
