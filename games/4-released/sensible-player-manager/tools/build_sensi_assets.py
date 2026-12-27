#!/usr/bin/env python3
"""Build FILES/SENSIDAT.BIN, FILES/AMIGASFX.BIN, and patched FILES/SOCCERE.BIN."""
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DISK1 = ROOT / "work" / "extracted" / "disk1"
DISK2 = ROOT / "work" / "extracted" / "disk2"
_AMIGA_NAME = "Sensible Soccer - European Champions v1.1 (1992-10-26)(Renegade)(M4)(Disk 2 of 2)[cr Ministry].adf"
_AMIGA_PRIMARY = ROOT / "originals" / "sensible-amiga" / _AMIGA_NAME
_AMIGA_FALLBACK = ROOT.parents[2] / "games" / "1-queue" / "sensible-soccer" / "alt" / "amiga" / _AMIGA_NAME
AMIGA_DISK2 = _AMIGA_PRIMARY if _AMIGA_PRIMARY.exists() else _AMIGA_FALLBACK
BUILD_FILES = ROOT / "build" / "game" / "FILES"

CACHE_BASE = 0x0D286C
CACHE_DIR_BYTES = 0x0FA0  # 4000 bytes (up to 100 x 40B entries)
CACHE_DATA_BASE = CACHE_BASE + CACHE_DIR_BYTES
CACHE_MAX_BYTES = 0x02D794  # $0D286C..$0FFFFF (186,260 bytes)

AMIGASFX_BASE = 0x174000
AMIGASFX_MAX_BYTES = 240000
STE_DMA_RATE = 12517

# Fixed 8-byte vector slots at $159000 (SENSI_RUN)
SENSI_RUN_ENTRY = 0x159000
SENSI_RUN_MENU  = 0x159008
SENSI_SPD_NORM  = 0x159010
SENSI_SPD_PITCH = 0x159018
SENSI_SPD_DRIB  = 0x159020
SENSI_PIP_1C    = 0x159028
SENSI_PIP_20    = 0x159030
SENSI_DMA_SFX   = 0x1593E0

MATCH_ASSETS = [
    "GRAFSMK2.CJC",
    "BENCH11.CJC",
    "BITS11.CJC",
    "TEAM1MK2.CJC",
    "TEAM2MK2.CJC",
    "TEAM3MK2.CJC",
    "TEAMG2.CJC",
    "STSOCPIC",
    "STPITCHR",
    "MARBLE",
    "TEXT0",
    "GOAL4.ST",
    "KICK.ST",
    "BOUNCE.ST",
    "SHORTWH.ST",
    "LONGWH.ST",
    "MISS3C1.ST",
]


def load_amiga_disk2_files() -> dict[str, bytes]:
    """Read all files from the Amiga Sensible Soccer v1.1 Disk 2 ADF."""
    adf = AMIGA_DISK2.read_bytes()
    assert adf[0x2C00:0x2C0A] == b"Sensi disk", "Unexpected Amiga Disk 2 header"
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


def amiga12_to_ste12(rgb12: int) -> int:
    """Convert Amiga 12-bit 0x0RGB color to Atari STE 12-bit 0x0RGB nibble format."""
    out = 0
    for shift in (8, 4, 0):
        n = (rgb12 >> shift) & 0xF
        ste_n = ((n >> 1) & 7) | ((n & 1) << 3)
        out |= ste_n << shift
    return out


def _extract_8svx_pcm(blob: bytes) -> tuple[int, bytes]:
    """Parse an IFF 8SVX file into (sample_rate, signed_8bit_pcm)."""
    assert blob[:4] == b"FORM" and blob[8:12] == b"8SVX", "Not an 8SVX file"
    pos = 12
    rate = STE_DMA_RATE
    body = b""
    while pos + 8 <= len(blob):
        ck_id = blob[pos : pos + 4]
        ck_sz = struct.unpack(">I", blob[pos + 4 : pos + 8])[0]
        ck_data = blob[pos + 8 : pos + 8 + ck_sz]
        if ck_id == b"VHDR":
            rate = struct.unpack(">H", ck_data[12:14])[0]
        elif ck_id == b"BODY":
            body = ck_data
        pos += 8 + ((ck_sz + 1) & ~1)
    return rate, body


def _resample_signed8(pcm: bytes, src_rate: int, dst_rate: int = STE_DMA_RATE) -> bytes:
    """Linearly resample signed 8-bit PCM when src_rate differs from dst_rate by >10%."""
    if not pcm or abs(src_rate - dst_rate) <= dst_rate * 0.10:
        return pcm
    n_in = len(pcm)
    n_out = max(2, int(round(n_in * dst_rate / src_rate)))
    out = bytearray(n_out)
    for i in range(n_out):
        src_pos = i * (n_in - 1) / max(1, n_out - 1)
        idx = int(src_pos)
        frac = src_pos - idx
        s0 = pcm[idx] - 256 if pcm[idx] >= 128 else pcm[idx]
        s1 = pcm[min(idx + 1, n_in - 1)]
        if s1 >= 128:
            s1 -= 256
        val = int(round(s0 * (1.0 - frac) + s1 * frac))
        val = max(-128, min(127, val))
        out[i] = val & 0xFF
    return bytes(out)


def _trim_and_fade(pcm: bytes, max_len: int | None) -> bytes:
    """Trim PCM to max_len and apply a 256-sample fade-out if truncated, even-aligned."""
    if max_len is not None and len(pcm) > max_len:
        buf = bytearray(pcm[:max_len])
        fade_n = min(256, len(buf))
        start = len(buf) - fade_n
        for i in range(fade_n):
            s = buf[start + i]
            if s >= 128:
                s -= 256
            s = int(s * (fade_n - 1 - i) / fade_n)
            buf[start + i] = s & 0xFF
        pcm = bytes(buf)
    if len(pcm) & 1:
        pcm += b"\x00"
    return pcm


def _smooth_edges(pcm: bytes, fade_in: int = 128, fade_out: int = 2048) -> bytes:
    """Apply linear fade-in and fade-out to signed 8-bit PCM to eliminate loop-end pops."""
    buf = bytearray(pcm)
    n = len(buf)
    fi = min(fade_in, n // 4)
    fo = min(fade_out, n // 2)
    for i in range(fi):
        s = buf[i] - 256 if buf[i] >= 128 else buf[i]
        buf[i] = int(s * i / max(1, fi)) & 0xFF
    start = n - fo
    for i in range(fo):
        s = buf[start + i] - 256 if buf[start + i] >= 128 else buf[start + i]
        buf[start + i] = int(s * (fo - 1 - i) / max(1, fo)) & 0xFF
    return bytes(buf)


def _fade_out_full(pcm: bytes) -> bytes:
    """Linearly fade signed 8-bit PCM from 100% to 0% across its entire length."""
    buf = bytearray(pcm)
    n = len(buf)
    for i in range(n):
        s = buf[i] - 256 if buf[i] >= 128 else buf[i]
        buf[i] = int(s * (n - 1 - i) / max(1, n)) & 0xFF
    return bytes(buf)


def _scale_signed8(pcm: bytes, gain: float) -> bytes:
    """Scale signed 8-bit PCM amplitude safely with clamping."""
    out = bytearray(len(pcm))
    for i, b in enumerate(pcm):
        s = b - 256 if b >= 128 else b
        v = max(-128, min(127, int(round(s * gain))))
        out[i] = v & 0xFF
    return bytes(out)


def _crossfade_loop_signed8(pcm: bytes, xfade: int = 256) -> bytes:
    """Make a looping signed 8-bit PCM buffer seamless across its end->start boundary."""
    n = len(pcm)
    if n <= xfade * 2:
        return pcm
    vals = [b - 256 if b >= 128 else b for b in pcm]
    body = vals[:-xfade]
    tail = vals[-xfade:]
    for i in range(xfade):
        t = i / max(1, xfade - 1)
        mixed = int(round(body[i] * t + tail[i] * (1.0 - t)))
        body[i] = max(-128, min(127, mixed))
    return bytes(v & 0xFF for v in body)


def build_amigasfx(amiga_files: dict[str, bytes]) -> tuple[bytes, int]:
    """Pack 10 Amiga 8SVX / STE DMA SFX slots relocated to $174000."""
    specs = [
        ("goal1e",        "loop"),   # 0: Seamless hardware-looping crowd roar (level-trimmed, crossfaded)
        ("goal1e",        "fade"),   # 1: Seamless fade-out tail of goal1e (2x rep, 100%->0%, level-trimmed)
        ("chantx",        "smooth"), # 2: Crowd chant 1 (reserved)
        ("miss3c",        "raw"),    # 3: Miss / Ooh
        ("cjcgoodsave",   "raw"),    # 4: Good save / applause
        ("hitwoodwork",   "raw"),    # 5: Hit woodwork
        ("cjywhis",       "raw"),    # 6: Short whistle
        ("endwhistles",   "smooth"), # 7: Long / FT whistle
        ("bassdrumsound", "raw"),    # 8: Kick thump (raw signed PCM)
        ("BOUNCE.ST",     "bounce"), # 9: Ball bounce (IFF 8SVX signed PCM — NOT unsigned raw!)
    ]
    hdr = bytearray(16 * 8)
    pcm_buf = bytearray()
    for slot, (name, mode) in enumerate(specs):
        if name == "BOUNCE.ST":
            raw = (DISK2 / "BOUNCE.ST").read_bytes()
            rate, pcm = _extract_8svx_pcm(raw)
            pcm = _resample_signed8(pcm, rate, STE_DMA_RATE)
            pcm = _smooth_edges(pcm, fade_in=16, fade_out=64)
        elif name == "bassdrumsound":
            pcm = amiga_files[name.lower()]
        else:
            rate, pcm = _extract_8svx_pcm(amiga_files[name.lower()])
            if mode == "loop":
                pcm = _crossfade_loop_signed8(pcm[64 : 64 + 8734], xfade=256)
                pcm = _scale_signed8(pcm, 0.55)
            elif mode == "fade":
                pcm = _fade_out_full(pcm[64 : 64 + 8734] * 2)
                pcm = _scale_signed8(pcm, 0.55)
            pcm = _resample_signed8(pcm, rate, STE_DMA_RATE)
        if mode == "smooth":
            pcm = _smooth_edges(pcm, fade_in=128, fade_out=2048)
        pcm = _trim_and_fade(pcm, None)
        start_addr = AMIGASFX_BASE + len(hdr) + len(pcm_buf)
        end_addr = start_addr + len(pcm)
        struct.pack_into(">II", hdr, slot * 8, start_addr, end_addr)
        pcm_buf.extend(pcm)

    out = bytes(hdr + pcm_buf)
    assert len(out) <= AMIGASFX_MAX_BYTES, f"AMIGASFX.BIN too large: {len(out)} > {AMIGASFX_MAX_BYTES}"
    return out, len(specs)


def build_sensidat(amiga_files: dict[str, bytes]) -> tuple[bytes, int, int]:
    """Pack the 17 match assets into SOCCERE's native $0D286C RAM cache layout."""
    dir_buf = bytearray(CACHE_DIR_BYTES)
    data_buf = bytearray()
    for idx, fname in enumerate(MATCH_ASSETS):
        if fname == "STSOCPIC":
            blob = amiga_files["socpic"]
        else:
            blob = (DISK2 / fname).read_bytes()
        name_b = fname.encode("ascii") + b"\x00"
        assert len(name_b) <= 32
        ent_off = idx * 40
        dir_buf[ent_off : ent_off + len(name_b)] = name_b
        struct.pack_into(">II", dir_buf, ent_off + 32, CACHE_DATA_BASE + len(data_buf), len(blob))
        data_buf.extend(blob)
        if len(data_buf) & 1:
            data_buf.append(0)
    out = bytes(dir_buf + data_buf)
    assert len(out) <= CACHE_MAX_BYTES, f"SENSIDAT.BIN too large: {len(out)} > {CACHE_MAX_BYTES}"
    return out, len(MATCH_ASSETS), CACHE_BASE + len(out)


def patch_soccere() -> bytes:
    """Apply minimal non-relocating patches to SOCCERE ($080000..$0A9F0B)."""
    se = bytearray((DISK1 / "SOCCERE").read_bytes())

    def put(addr: int, orig_hex: str, new_bytes: bytes):
        off = addr - 0x080000
        orig = bytes.fromhex(orig_hex)
        assert len(orig) == len(new_bytes), f"len mismatch at ${addr:06x}"
        assert se[off : off + len(orig)] == orig, (
            f"orig mismatch at ${addr:06x}: {se[off:off+len(orig)].hex()} != {orig_hex}"
        )
        se[off : off + len(new_bytes)] = new_bytes

    def jsr_nop(target: int) -> bytes:
        return struct.pack(">HIH", 0x4EB9, target, 0x4E71)

    def jmp_abs(target: int) -> bytes:
        return struct.pack(">HI", 0x4EF9, target)

    # 1. Bypass copy-protection & disk-serial check (sets $4178 = #$59120482 and $1EA9E = #$36AA1B3C)
    put(0x080B64, "4a79", b"\x4e\x75")  # rts
    # $0801CC: move.l #$59120482, $4178.l; move.l #$36AA1B3C, $1EA9E.l; rts (22 bytes)
    put(
        0x0801CC,
        "48e7fffe4eb90008146666f842b900004178303c0028",
        struct.pack(">HIIHIIH", 0x23FC, 0x59120482, 0x00004178, 0x23FC, 0x36AA1B3C, 0x0001EA9E, 0x4E75),
    )

    # 2. Preserve pre-populated SENSIDAT.BIN RAM cache & route all $080F34 file reads through $080E7E cache
    put(0x080C32, "4279", b"\x4e\x75")  # rts (skip cache reset)
    put(0x08F172, "4ab9", b"\x4e\x75")  # rts (skip Disk 2 preload loop)
    put(0x080F34, "42b9000801bc", b"\x60\x00\xff\x48\x4e\x71")  # bra.w $080E7E; nop (SFX + IFF + all reads!)
    put(0x080F26, "6000000c", b"\x70\x00\x4e\x75")  # break $080E7E->$080F34 loop on miss/d0=0 -> moveq #0,d0; rts
    put(0x081058, "6600", b"\x60\x00")  # bne.w $81064 -> bra.w $81064 (always use $080E7E RAM cache!)
    put(0x081A94, "b07c0000", b"\x70\x00\x4e\x75")  # moveq #0,d0; rts (no FDC!)

    # 3. Bypass Sensi menus -> jump to SENSI_RUN_MENU ($159008)
    put(0x08E5B4, "4ef9000a0920", jmp_abs(SENSI_RUN_MENU))

    # 4. Per-player PM Pace + Fitness speed hooks (5 write sites to $26(a1))
    put(0x092CE4, "33790008e3c80026", jsr_nop(SENSI_SPD_NORM))
    put(0x092CEC, "33790008e4660026", jsr_nop(SENSI_SPD_PITCH))
    put(0x09369C, "33790008e3c80026", jsr_nop(SENSI_SPD_NORM))
    put(0x09412A, "33790008e3c80026", jsr_nop(SENSI_SPD_NORM))
    put(0x093798, "33790008e3ca0026", jsr_nop(SENSI_SPD_DRIB))

    # 5. Play-in-Position control lock hooks ($08FD8A and $08FE68)
    put(0x08FD8A, "2d4b001cb7ee0020", jsr_nop(SENSI_PIP_1C))
    put(0x08FE68, "b7fc00000000", jmp_abs(SENSI_PIP_20))

    # 6. Unlock 12-bit STE RGB palette in SOCCERE's fade table ($08458A: $0777 -> $0FFF)
    put(0x08458A, "0777", b"\x0f\xff")

    # 7. Install genuine Amiga 12-bit match palette at $0825AC (index 0=black border, 7=white lines)
    amiga_match_pal = [
        0x000, 0x999, 0xFFF, 0x000, 0x721, 0xA40, 0xF71, 0xFFF,
        0x030, 0xFF0, 0xF00, 0x00F, 0x702, 0x88F, 0x380, 0xFF0,
    ]
    ste_match_pal = b"".join(struct.pack(">H", amiga12_to_ste12(c)) for c in amiga_match_pal)
    put(
        0x0825AC,
        "0000055507770000031005200730077700100770070000070301044702400770",
        ste_match_pal,
    )

    # 8. Install genuine Amiga 12-bit pitch stripe pairs ($087E42..$087E5D)
    amiga_pitch_pairs = [
        0x251, 0x140,  # $087E42: pitch 4 (Soft)
        0x470, 0x360,  # $087E46: pitch 5 (Dry)
        0x250, 0x140,  # $087E4A: pitch 2 (Wet)
        0x360, 0x250,  # $087E4E: pitch 3 (Normal)
        0x362, 0x251,  # $087E52: pitch 6 (Hard)
        0x898, 0x787,  # $087E56: pitch 0 (Frozen)
        0x542, 0x431,  # $087E5A: pitch 1 (Muddy)
    ]
    ste_pitch_pairs = b"".join(struct.pack(">H", amiga12_to_ste12(c)) for c in amiga_pitch_pairs)
    put(
        0x087E42,
        "00200121023003300020012001300230023101310443034302210220",
        ste_pitch_pairs,
    )

    # 9. Skip ST YM2149 sample loader ($085EA2) & route all 7 SFX entry points -> STE DMA ($1593E0)
    def dma_sfx(sfx_id: int) -> bytes:
        return struct.pack(">HHI", 0x7000 | sfx_id, 0x4EF9, SENSI_DMA_SFX)

    put(0x085EA2, "23fc", b"\x4e\x75")  # rts
    put(0x086048, "4a7900085de06602", dma_sfx(1))  # Goal/crowd chant (alternates 1 & 2)
    put(0x086082, "4a7900085de06602", dma_sfx(0))  # Goal roar
    put(0x0861FC, "41f9000112fa203c", dma_sfx(6))  # Short whistle
    put(0x08620C, "41f900010bf4203c", dma_sfx(7))  # Long / FT whistle
    put(0x08621C, "41f900011650203c", dma_sfx(3))  # Miss / Save / Woodwork (rotates 3,4,5)
    put(0x08622C, "41f900012bf6203c", dma_sfx(8))  # Kick (low priority)
    put(0x08623C, "41f9000130f4203c", dma_sfx(9))  # Bounce (low priority)

    # 10. Replace all 4 self-modifying `rts`-in-movem-table loops with cache-safe loops.
    # On 68030 with I-cache enabled (Falcon TOS 4.02 / TT TOS 3.06), patching `rts` ($4e75)
    # into 0(a0,d4.w) without flushing I-cache executes stale `movem.l` past the end of the
    # table, blasting $FFFFFFFF straight through screen RAM and overwriting $01e610.
    put(
        0x082C72,
        "3806e54ce34ed84641f900082ca83f30400031b900083158400093fc000000a06108319f40006000ff72",
        bytes.fromhex("70ff220024002600600848d1000f43e900a051cefff66000ff824e714e714e714e714e714e714e714e71"),
    )
    put(
        0x08315A,
        "3806e54ce34ed84641f90008318c3f30400031b90008363c400093fc000000a06108319f40006000fa8a",
        bytes.fromhex("70ff2200600848d1000343e900a051cefff66000fa9e4e714e714e714e714e714e714e714e714e714e71"),
    )
    put(
        0x083692,
        "3806e74c41f9000836be3f30400031b900083cfe400093fc000000a05c896108319f40006000f554",
        bytes.fromhex("70ff5c89600a32803340000843e900a051cefff46000f5644e714e714e714e714e714e714e714e71"),
    )
    put(
        0x083D00,
        "3806e54c41f900083d2c3f30400031b90008404c400093fc000000a05c896108319f40006000eee6",
        bytes.fromhex("70ff5c896006328043e900a051cefff86000eefa4e714e714e714e714e714e714e714e714e714e71"),
    )

    return bytes(se)


def build_all(out_dir: Path = BUILD_FILES):
    out_dir.mkdir(parents=True, exist_ok=True)
    amiga_files = load_amiga_disk2_files()
    sensidat, count, cache_end = build_sensidat(amiga_files)
    amigasfx, sfx_count = build_amigasfx(amiga_files)
    soccere = patch_soccere()
    (out_dir / "SENSIDAT.BIN").write_bytes(sensidat)
    (out_dir / "AMIGASFX.BIN").write_bytes(amigasfx)
    (out_dir / "SOCCERE.BIN").write_bytes(soccere)
    print(f"Built SENSIDAT.BIN: {len(sensidat)} bytes ({count} assets, cache_end=${cache_end:06x})")
    print(f"Built AMIGASFX.BIN: {len(amigasfx)} bytes ({sfx_count} STE DMA samples @ $174000)")
    print(f"Built SOCCERE.BIN:  {len(soccere)} bytes (patched @ $080000)")
    return count, cache_end


if __name__ == "__main__":
    build_all()
