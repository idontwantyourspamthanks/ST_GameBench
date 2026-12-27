#!/usr/bin/env python3
"""Read-only Amiga Fire and Ice asset extractor & STE converter.

Extracts from git-ignored alt/amiga/*.adf without modifying originals/ or alt/:
  - FILES/FIAU: Relocated Amiga Jason Page Paula player (org $0a2000, 2,882 B)
  - FILES/FA0..FA7: Per-world Amiga samples + song + 12-bit copper sky/ocean tables
  - FILES/FAT: World map ('TE01') Amiga song paired with W1 (SN01) sample bank
  - FILES/FI0: Amiga COYOTE.NAM vibrant splash screen converted to ST NEO format
               (pal[0]=$000, pal[1..15]=(am12>>1)&$777 so stock $6766 lsl.w yields
                exact 12-bit Amiga palette on STE and clean 9-bit on STfm)
"""
from __future__ import annotations

import struct
from pathlib import Path
from capstone import Cs, CS_ARCH_M68K, CS_MODE_M68K_000

GAME_DIR = Path(__file__).resolve().parent.parent
ADF_A_PATH = GAME_DIR / "alt" / "amiga" / "Fire and Ice (Graftgold + Renegade) A.adf"
ADF_B_PATH = GAME_DIR / "alt" / "amiga" / "Fire and Ice (Graftgold + Renegade) B.adf"
ORIG_FI0_PATH = GAME_DIR / "originals" / "FIREICE" / "FILES" / "FI0"

# Memory layout constants matching patches/fi_ste.s
FIAU_ST_BASE = 0x0CC100
JT_VPAULA_SILENCE = 0x0A0000 + 134  # keep synced with fi_ste.s jump table!
JT_VPAULA_UPDATE  = 0x0A0000 + 138
JT_VPAULA_START   = 0x0A0000 + 142
JT_VPAULA_STOP    = 0x0A0000 + 146

# Disk A Amiga player bounds (Amiga RAM = disk_off - 0x9a00)
DISK_A_DELTA = 0x9A00
BLOB_DISK_START = 0x334A4
BLOB_DISK_END = 0x33FE6
BLOB_SIZE = BLOB_DISK_END - BLOB_DISK_START  # 2,882 B
AM_BASE = BLOB_DISK_START - DISK_A_DELTA     # $029aa4
RELOC_DELTA = FIAU_ST_BASE - AM_BASE         # +$07855c

# Expected relocated FIAU entry addresses (asserted against Capstone disassembly)
FIAU_ENTRIES = {
    "AM_TICK":       FIAU_ST_BASE + (0x33586 - BLOB_DISK_START),  # $0a20e2
    "AM_INIT_MOD":   FIAU_ST_BASE + (0x335A4 - BLOB_DISK_START),  # $0a2100
    "AM_START_SONG": FIAU_ST_BASE + (0x3365A - BLOB_DISK_START),  # $0a21b6
    "AM_STOP_ALL":   FIAU_ST_BASE + (0x33752 - BLOB_DISK_START),  # $0a22ae
    "AM_SET_FADE":   FIAU_ST_BASE + (0x337B2 - BLOB_DISK_START),  # $0a230e
    "AM_SFX_4CH":    FIAU_ST_BASE + (0x337DE - BLOB_DISK_START),  # $0a233a
    "AM_SFX_1CH":    FIAU_ST_BASE + (0x3380E - BLOB_DISK_START),  # $0a236a
}

FA0_MAX_BYTES = 150_000
FA_WORLD_MAX_BYTES = 32_512  # $0ccd00..$0d4bff strictly < $0d4c00 zero-gap end


def pp20_unpack(data: bytes) -> bytes:
    assert data[:4] == b"PP20", f"Not PP20: {data[:4]!r}"
    eff = list(data[4:8])
    src = data[8:]
    tail = struct.unpack(">I", src[-4:])[0]
    dest_len = tail >> 8
    skip_bits = tail & 0xFF
    pos = len(src) - 4
    bitbuf = 0
    bits = 0

    def get_bits(n: int) -> int:
        nonlocal pos, bitbuf, bits
        val = 0
        for _ in range(n):
            if bits == 0:
                pos -= 4
                bitbuf = struct.unpack(">I", src[pos : pos + 4])[0]
                bits = 32
            val = (val << 1) | (bitbuf & 1)
            bitbuf >>= 1
            bits -= 1
        return val

    get_bits(skip_bits)
    out = bytearray(dest_len)
    wp = dest_len
    while wp > 0:
        if get_bits(1) == 0:
            n = 1
            while True:
                k = get_bits(2)
                n += k
                if k != 3:
                    break
            for _ in range(n):
                wp -= 1
                out[wp] = get_bits(8)
            if wp == 0:
                break
        mode = get_bits(2)
        if mode == 3:
            off_bits = 7 if get_bits(1) == 0 else eff[3]
            off = get_bits(off_bits) + 1
            n = 5
            while True:
                k = get_bits(3)
                n += k
                if k != 7:
                    break
        else:
            off_bits = eff[mode]
            off = get_bits(off_bits) + 1
            n = mode + 2
        for _ in range(n):
            wp -= 1
            out[wp] = out[wp + off]
    return bytes(out)


def k2_list(adf: bytes, fat_sec: int, root_sec: int) -> dict[str, bytes]:
    base_sec = root_sec - 2

    def read_cluster(cl: int) -> bytes:
        off = (base_sec + cl * 2) * 512
        return adf[off : off + 1024]

    def fat_next(cl: int) -> int:
        off = fat_sec * 512 + cl * 2
        return struct.unpack(">H", adf[off : off + 2])[0]

    def read_chain(cl: int, size: int | None = None) -> bytes:
        buf = bytearray()
        seen = set()
        while cl != 0xFFFF and cl not in seen:
            seen.add(cl)
            buf.extend(read_cluster(cl))
            cl = fat_next(cl)
        return bytes(buf[:size]) if size is not None else bytes(buf)

    files: dict[str, bytes] = {}

    def walk(cl: int, prefix: str = ""):
        raw = read_chain(cl)
        for i in range(0, len(raw), 22):
            rec = raw[i : i + 22]
            if len(rec) < 22 or rec[0] == 0:
                continue
            name = rec[0:8].decode("latin1").rstrip(" \x00")
            ext = rec[8:11].decode("latin1").rstrip(" \x00")
            ftype = rec[11]
            fcl = struct.unpack(">H", rec[16:18])[0]
            fsize = struct.unpack(">I", rec[18:22])[0]
            full = f"{prefix}/{name}" + (f".{ext}" if ext else "")
            if ftype == 0x04:
                walk(fcl, full)
            elif ftype == 0x02:
                data = read_chain(fcl, fsize)
                files[full] = pp20_unpack(data) if data[:4] == b"PP20" else data

    walk(1, "")
    return files


def _jmp_l(addr: int) -> bytes:
    return struct.pack(">HI", 0x4EF9, addr)


def build_fiau(adf_a: bytes, jt_addrs: dict[str, int] | None = None) -> bytes:
    """Extract and relocate Jason Page's Amiga Paula player (Disk A 0x334a4..0x33fe6) -> $0a2000."""
    jt = jt_addrs or {
        "silence": JT_VPAULA_SILENCE,
        "update":  JT_VPAULA_UPDATE,
        "start":   JT_VPAULA_START,
        "stop":    JT_VPAULA_STOP,
    }
    blob = bytearray(adf_a[BLOB_DISK_START:BLOB_DISK_END])
    assert len(blob) == BLOB_SIZE

    # 1. Clear dead Amiga CIA timer installer (0x33560..0x33585 -> blob+$bc..+$e1) with NOPs
    for off in range(0x33560 - BLOB_DISK_START, 0x33586 - BLOB_DISK_START, 2):
        struct.pack_into(">H", blob, off, 0x4E71)

    # 2. Relocate all 24 longwords in command jump table (0x33b0e..0x33b6d -> blob+$66a..+$6c9)
    cmd_tbl_off = 0x33B0E - BLOB_DISK_START
    for i in range(24):
        old = struct.unpack_from(">I", blob, cmd_tbl_off + i * 4)[0]
        assert AM_BASE <= old < AM_BASE + BLOB_SIZE, f"cmd[{i}] out of range: {old:#x}"
        struct.pack_into(">I", blob, cmd_tbl_off + i * 4, old + RELOC_DELTA)

    # 2b. Wrap cmd 22 (COPY_WAVE) & cmd 23 (MORPH_WAVE) to invalidate VCH_CACHE_PTR[0..3]
    #     since both mutate 128 B sample buffers in-place at the same source address.
    VCH_TABLE_ADDR = 0x0A2F3C
    VCH_CACHE_PTR_OFF = 30
    VCH_SIZE = 48
    stub_off = len(blob)
    assert stub_off % 2 == 0
    orig_cmd22_off = 0x33DE2 - BLOB_DISK_START
    orig_cmd23_off = 0x33E3E - BLOB_DISK_START
    wrap_cmd22_off = stub_off
    wrap_cmd23_off = stub_off + 6
    disp22 = orig_cmd22_off - (wrap_cmd22_off + 2)
    disp23 = orig_cmd23_off - (wrap_cmd23_off + 2)
    assert -32768 <= disp22 <= 32767 and -32768 <= disp23 <= 32767
    stub = bytearray()
    stub.extend(struct.pack(">Hh", 0x6100, disp22))  # bsr.w orig_cmd22
    stub.extend(struct.pack(">H", 0x6004))           # bra.s inval_all (+4 skips bsr.w)
    stub.extend(struct.pack(">Hh", 0x6100, disp23))  # bsr.w orig_cmd23
    for ch in range(4):
        stub.extend(struct.pack(">HI", 0x42B9, VCH_TABLE_ADDR + ch * VCH_SIZE + VCH_CACHE_PTR_OFF))  # clr.l abs.l
    stub.extend(struct.pack(">H", 0x4E75))           # rts
    blob.extend(stub)
    assert len(blob) <= 3072, f"FIAU exceeds FIAU_MAX_LEN (3072): {len(blob)}"
    struct.pack_into(">I", blob, cmd_tbl_off + 22 * 4, FIAU_ST_BASE + wrap_cmd22_off)
    struct.pack_into(">I", blob, cmd_tbl_off + 23 * 4, FIAU_ST_BASE + wrap_cmd23_off)

    # 3. Relocate 4 initial dummy-script longwords in channel structs ($02a46c -> $0a29c8)
    dummy_st = FIAU_ST_BASE + (0x33E6C - BLOB_DISK_START)
    ch_off = 0x33E76 - BLOB_DISK_START
    for ch in range(4):
        p = ch_off + ch * 0x5C + 2
        old = struct.unpack_from(">I", blob, p)[0]
        assert old == 0x02A46C, f"ch[{ch}] dummy script mismatch: {old:#x}"
        struct.pack_into(">I", blob, p, dummy_st)

    # 4. Patch AM_TICK SR manipulation (blob+$e6..+$f1, 12 bytes) -> NOPs
    tick_sr_off = 0x3358A - BLOB_DISK_START
    expected_sr = bytes.fromhex("40c00240f0ff0040010046c0")
    assert bytes(blob[tick_sr_off : tick_sr_off + 12]) == expected_sr, "AM_TICK SR seq mismatch"
    blob[tick_sr_off : tick_sr_off + 12] = b"\x4e\x71" * 6

    # 5. Remap all Amiga $34d6..$356b absolute RAM operands inside executable ranges
    #    <$3558 -> +$0f68 ($443e..$44bf), >=$3558 -> +$0f70 ($44c8..$44db)
    code_ranges = [
        (0x33586 - BLOB_DISK_START, 0x33B0E - BLOB_DISK_START),
        (0x33B6E - BLOB_DISK_START, 0x33E6C - BLOB_DISK_START),
    ]
    md = Cs(CS_ARCH_M68K, CS_MODE_M68K_000)
    # Note: skip data tables embedded in code_ranges!
    data_skip = set()
    for a, b in [
        (0x33852, 0x3385A),  # 4-word jump offset table
        (0x33A72, 0x33A7C),  # dmacon bits + dummy word
        (0x33CD4, 0x33CDC),  # dmacon on bits
        (0x33CFC, 0x33D0C),  # dmacon off + ch offsets
    ]:
        data_skip.update(range(a - BLOB_DISK_START, b - BLOB_DISK_START))

    remapped_cnt = 0
    for r_start, r_end in code_ranges:
        pos = r_start
        while pos < r_end:
            if pos in data_skip:
                pos += 2
                continue
            # Disassemble until hitting data_skip or r_end
            seg_end = pos
            while seg_end < r_end and seg_end not in data_skip:
                seg_end += 2
            for insn in md.disasm(bytes(blob[pos:seg_end]), FIAU_ST_BASE + pos):
                boff = insn.address - FIAU_ST_BASE
                ib = bytes(blob[boff : boff + insn.size])
                # Patch any 16-bit word in extension words that matches $34d6..$356b (or 32-bit $000034d6..$0000356b)
                ext_off = 2
                while ext_off + 2 <= insn.size:
                    w = struct.unpack_from(">H", blob, boff + ext_off)[0]
                    if 0x34D6 <= w <= 0x356B:
                        # Confirm it's really an absolute address in op_str
                        if f"${w:x}" in insn.op_str.lower():
                            new_w = w + (0x0F68 if w < 0x3558 else 0x0F70)
                            struct.pack_into(">H", blob, boff + ext_off, new_w)
                            remapped_cnt += 1
                    ext_off += 2
            pos = seg_end
    assert remapped_cnt >= 50, f"Unexpectedly low remap count: {remapped_cnt}"

    # 6. Patch the 4 Amiga Paula hardware sites -> JMP.L into fi_ste.s Virtual Paula jump table
    #    and NOP the dead remainder of each stub so 0 Amiga hardware refs remain.
    paula_patches = [
        (0x33724, 0x33752, bytes.fromhex("41f900dff000"), _jmp_l(jt["silence"])),
        (0x33B84, 0x33BD4, bytes.fromhex("41f900dff000"), _jmp_l(jt["update"])),
        (0x33CC2, 0x33CD4, bytes.fromhex("3003d04041f900dff000"), _jmp_l(jt["start"])),
        (0x33CDC, 0x33CFC, bytes.fromhex("41fafd943003"), _jmp_l(jt["stop"])),
    ]
    for dstart, dend, exp, rep in paula_patches:
        bstart = dstart - BLOB_DISK_START
        bend = dend - BLOB_DISK_START
        got = bytes(blob[bstart : bstart + len(exp)])
        assert got == exp, f"Paula site 0x{dstart:x} mismatch: {got.hex()} != {exp.hex()}"
        assert bend - bstart >= len(rep)
        blob[bstart : bstart + len(rep)] = rep
        for off in range(bstart + len(rep), bend, 2):
            struct.pack_into(">H", blob, off, 0x4E71)

    # 7. Final safety scan: assert 0 unmapped $34xx/$35xx/$37xx/$dffxxx/$bfe001 refs remain!
    bad = []
    for r_start, r_end in code_ranges:
        pos = r_start
        while pos < r_end:
            if pos in data_skip:
                pos += 2
                continue
            seg_end = pos
            while seg_end < r_end and seg_end not in data_skip:
                seg_end += 2
            for insn in md.disasm(bytes(blob[pos:seg_end]), FIAU_ST_BASE + pos):
                op = insn.op_str.lower()
                if any(tok in op for tok in ("$dff", "$bfe", "$34", "$35", "$37")):
                    # Allow immediate #$34xx etc. only if not an address
                    if any(tok in op for tok in ("$dff", "$bfe", "$34d", "$34e", "$34f", "$350", "$351", "$352", "$353", "$354", "$355", "$356", "$37")):
                        bad.append(f"${insn.address:06x}: {insn.mnemonic} {insn.op_str}")
            pos = seg_end
    assert not bad, "Unmapped Amiga hardware/RAM refs remain:\n  " + "\n  ".join(bad)

    # 8. Assert all 7 entry points and cmd 22/23 cache-invalidation stub disassemble cleanly
    for name, addr in FIAU_ENTRIES.items():
        boff = addr - FIAU_ST_BASE
        ins = next(md.disasm(bytes(blob[boff : boff + 8]), addr), None)
        assert ins is not None and ins.mnemonic in ("movem.l", "move.l", "move.b", "cmpi.b"), (
            f"Bad entry {name} @ ${addr:06x}: {ins}"
        )
    stub_insns = list(md.disasm(bytes(blob[stub_off:]), FIAU_ST_BASE + stub_off))
    assert [i.mnemonic for i in stub_insns] == ["bsr.w", "bra.b", "bsr.w", "clr.l", "clr.l", "clr.l", "clr.l", "rts"], (
        f"Unexpected FIAU stub disassembly: {[(i.mnemonic, i.op_str) for i in stub_insns]}"
    )

    return bytes(blob)


def _pack_fa(samples: bytes, song: bytes, sky_bytes: bytes, ocn_bytes: bytes, num_songs: int, flags: int) -> bytes:
    """Pack 28-byte 'FIAU' sidecar container.
    Header: +0 'FIAU', +4 samp_off.l, +8 song_off.l, +12 sky_off.l, +16 ocn_off.l,
            +20 sky_len.w, +22 ocn_len.w, +24 num_songs.w, +26 flags.w
    """
    assert len(samples) % 2 == 0
    assert (song[0] & 0x80) == 0, f"Song header bit 7 already set: {song[:4].hex()}"
    samp_off = 28
    song_off = samp_off + len(samples)
    if song_off & 1:
        song_off += 1
    sky_off = song_off + len(song) + 4  # 4 B pad absorbs AM_INIT_MOD 33rd relocation write
    if sky_off & 1:
        sky_off += 1
    ocn_off = sky_off + len(sky_bytes)
    if ocn_off & 1:
        ocn_off += 1
    total = ocn_off + len(ocn_bytes)
    out = bytearray(total)
    struct.pack_into(
        ">4sIIIIHHHH",
        out,
        0,
        b"FIAU",
        samp_off,
        song_off,
        sky_off if sky_bytes else 0,
        ocn_off if ocn_bytes else 0,
        len(sky_bytes) // 2,
        len(ocn_bytes) // 2,
        num_songs,
        flags,
    )
    out[samp_off : samp_off + len(samples)] = samples
    out[song_off : song_off + len(song)] = song
    if sky_bytes:
        out[sky_off : sky_off + len(sky_bytes)] = sky_bytes
    if ocn_bytes:
        out[ocn_off : ocn_off + len(ocn_bytes)] = ocn_bytes
    return bytes(out)


def build_fa_banks(adf_a: bytes, adf_b: bytes) -> dict[str, bytes]:
    """Build FA0..FA7 and FAT sidecar files."""
    files_b = k2_list(adf_b, 2, 6)
    out: dict[str, bytes] = {}
    w1_samples = b""

    for idx in range(8):
        am_d = files_b[f"/C/{idx}.BIN"]
        ao = struct.unpack(">16I", am_d[4:68])
        c4_end = min(x for x in ao if x > ao[4])
        c5_end = min(x for x in ao if x > ao[5])
        c8_end = min(x for x in ao if x > ao[8])
        c9_end = min(x for x in ao if x > ao[9])

        samples = am_d[ao[8] : c8_end]
        if idx == 1:
            w1_samples = samples
        s9_full = am_d[ao[9] : c9_end]
        w1 = struct.unpack(">H", s9_full[2:4])[0]
        w4, w5 = struct.unpack(">HH", s9_full[8:12])
        num_songs = (w5 - w4) // 2
        song = s9_full[: w1 + 128]
        longs = struct.unpack(">32I", song[w1 : w1 + 128])
        assert sum(longs) == len(samples), f"W{idx} sample sum mismatch: {sum(longs)} != {len(samples)}"

        sky_bytes = am_d[ao[4] : c4_end]
        ocn_bytes = am_d[ao[5] : c5_end]
        # W0 (TI01) has Title copper bars in offs[4] (flags=1)
        flags = 1 if idx == 0 else 0
        blob = _pack_fa(samples, song, sky_bytes, ocn_bytes, num_songs, flags)
        lim = FA0_MAX_BYTES if idx == 0 else FA_WORLD_MAX_BYTES
        assert len(blob) <= lim, f"FA{idx} exceeds budget: {len(blob)} > {lim}"
        out[f"FA{idx}"] = blob

    # FAT = World Map ('TE01') from Disk A PP20 @ 0x3258c..0x334a4 + W1 samples
    te01 = pp20_unpack(adf_a[0x3258C:0x334A4])
    assert te01[:4] == b"TE01"
    to = struct.unpack(">16I", te01[4:68])
    t9_full = te01[to[9] :]
    tw1 = struct.unpack(">H", t9_full[2:4])[0]
    tw4, tw5 = struct.unpack(">HH", t9_full[8:12])
    t_nsongs = (tw5 - tw4) // 2
    t_song = t9_full[: tw1 + 128]
    tlongs = struct.unpack(">32I", t_song[tw1 : tw1 + 128])
    assert sum(tlongs) == len(w1_samples), f"TE01 sample sum mismatch: {sum(tlongs)} != {len(w1_samples)}"
    fat_blob = _pack_fa(w1_samples, t_song, b"", b"", t_nsongs, 0)
    assert len(fat_blob) <= FA_WORLD_MAX_BYTES, f"FAT exceeds budget: {len(fat_blob)} > {FA_WORLD_MAX_BYTES}"
    out["FAT"] = fat_blob
    return out


def build_fi0_coyote(adf_a: bytes, orig_fi0: bytes) -> bytes:
    """Convert Amiga /I/COYOTE.NAM -> ST NEO format FILES/FI0.

    Stock FIRA1 $006766 runs `lsl.w (a1)+` on FI0+4..+35 before feeding $007304,
    which expects 12-bit Amiga RGB format (0x0RGB -> swizzled to STE).
    Storing `(am12 >> 1) & 0x0777` (with pal[0]=0x000) reconstructs exact 12-bit
    Amiga colors on STE while also displaying clean 9-bit colors on plain STfm!
    """
    files_a = k2_list(adf_a, 439, 442)
    coy = files_a["/I/COYOTE.NAM"]
    assert len(coy) == 32128
    assert len(orig_fi0) == 32128

    out = bytearray(orig_fi0[:128] + bytes(32000))
    am_pal = list(struct.unpack(">16H", coy[4:36]))
    am_pal[0] = 0x0000  # pure black background (raw word +4 was $0600 header flag)
    st_pal = [(w >> 1) & 0x0777 for w in am_pal]
    struct.pack_into(">16H", out, 4, *st_pal)

    # Convert Amiga line-interleaved 4-plane (40 B/plane * 4 planes / row)
    # -> Atari ST word-interleaved 4-plane (20 groups * 4 plane words / row)
    am_pix = coy[128:]
    for y in range(200):
        row_am = y * 160
        row_st = 128 + y * 160
        for col in range(20):
            bx = col * 2
            dst = row_st + col * 8
            for p in range(4):
                src = row_am + p * 40 + bx
                out[dst + p * 2] = am_pix[src]
                out[dst + p * 2 + 1] = am_pix[src + 1]
    return bytes(out)


def extract_all(jt_addrs: dict[str, int] | None = None) -> tuple[bytes, dict[str, bytes], bytes]:
    adf_a = ADF_A_PATH.read_bytes()
    adf_b = ADF_B_PATH.read_bytes()
    orig_fi0 = ORIG_FI0_PATH.read_bytes()
    fiau = build_fiau(adf_a, jt_addrs=jt_addrs)
    fa_banks = build_fa_banks(adf_a, adf_b)
    fi0 = build_fi0_coyote(adf_a, orig_fi0)
    return fiau, fa_banks, fi0


if __name__ == "__main__":
    fiau, fa_banks, fi0 = extract_all()
    print(f"FIAU: {len(fiau)} B (0x{len(fiau):x})")
    for k, v in fa_banks.items():
        magic, samp_o, song_o, sky_o, ocn_o, sky_l, ocn_l, ns, flg = struct.unpack_from(">4sIIIIHHHH", v, 0)
        print(f"  {k}: {len(v):6d} B  magic={magic} samp@{samp_o} song@{song_o} sky@{sky_o}({sky_l}w) ocn@{ocn_o}({ocn_l}w) songs={ns} flags={flg}")
    print(f"FI0:  {len(fi0)} B  pal@+4={[f'{w:03x}' for w in struct.unpack_from('>16H', fi0, 4)]}")
