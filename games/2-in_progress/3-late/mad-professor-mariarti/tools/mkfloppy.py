#!/usr/bin/env python3
"""Build single-disk 720 KB (80x2x9) bootable AUTO\\ floppy release (.st + .msa + zip).

Compresses MARIARTI.PRG with an MC68000 in-place LZ4 self-unpacking stub so the
entire game + PROF1..PROF7 + MPTITLE.MOD + PROFY.MOD + ARCPROF.MOD fit on one
standard 720 KB Atari ST/STE floppy disk!
"""
from __future__ import annotations

import pathlib
import shutil
import struct
import subprocess
import sys
import zipfile

GAME_DIR = pathlib.Path(__file__).resolve().parent.parent
BUILD_DIR = GAME_DIR / "build"
GAME_OUT = BUILD_DIR / "game"
DIST_DIR = GAME_DIR / "dist"
STUB_SRC = GAME_DIR / "patches" / "mpm_lz4_stub.s"
STUB_BIN = BUILD_DIR / "mpm_lz4_stub.bin"
FLOPPY_STAGE = BUILD_DIR / "floppy_stage"

VER = "1.1"
OUT_ST_NAME = f"MadProfessorMariarti_v{VER}.st"
OUT_MSA_NAME = f"MadProfessorMariarti_v{VER}.msa"
OUT_ZIP_NAME = f"MadProfessorMariarti_v{VER}_Floppy.zip"

FLOPPY_SIZE = 720 * 1024  # 80 tracks * 2 sides * 9 sectors * 512 bytes
SECTORS_PER_TRACK = 9
SIDES = 2
TRACKS = 80
SECTOR_SIZE = 512


def lz4_compress_block(src: bytes) -> bytes:
    """Fast deterministic greedy LZ4 block compressor (no frame header)."""
    n = len(src)
    out = bytearray()
    ht: dict[bytes, int] = {}
    anchor = 0
    pos = 0
    limit = n - 12  # match safety margin
    min_match = 4
    max_dist = 65535

    def emit_len(val: int) -> None:
        while val >= 255:
            out.append(255)
            val -= 255
        out.append(val)

    while pos <= limit:
        key = src[pos : pos + 4]
        ref = ht.get(key)
        ht[key] = pos
        if ref is not None and (pos - ref) <= max_dist and src[ref : ref + 4] == key:
            # Extend match greedily
            mlen = min_match
            while pos + mlen < n - 5 and src[ref + mlen] == src[pos + mlen]:
                mlen += 1
            lit_len = pos - anchor
            tok_lit = min(lit_len, 15)
            tok_ml = min(mlen - 4, 15)
            out.append((tok_lit << 4) | tok_ml)
            if tok_lit == 15:
                emit_len(lit_len - 15)
            out.extend(src[anchor:pos])
            dist = pos - ref
            out.extend((dist & 0xFF, (dist >> 8) & 0xFF))
            if tok_ml == 15:
                emit_len(mlen - 4 - 15)
            # Update hash for skipped positions inside match (sparse for speed)
            for k in range(pos + 1, min(pos + mlen, limit + 1), 2):
                ht[src[k : k + 4]] = k
            pos += mlen
            anchor = pos
        else:
            pos += 1

    # Emit final literals
    lit_len = n - anchor
    tok_lit = min(lit_len, 15)
    out.append(tok_lit << 4)
    if tok_lit == 15:
        emit_len(lit_len - 15)
    out.extend(src[anchor:n])
    return bytes(out)


def lz4_decompress_verify_inplace(comp: bytes, expected_len: int) -> tuple[bytes, int]:
    """Decompress LZ4 block and compute exact safe in-place overlap margin."""
    out = bytearray()
    in_pos = 0
    comp_len = len(comp)
    max_ahead = 0

    def check_ahead(cur_out: int, cur_in: int) -> None:
        nonlocal max_ahead
        # With comp placed at raw_sz + margin - comp_len, in_ptr - out_ptr =
        # (raw_sz + margin - comp_len + cur_in) - cur_out >= 0
        # => margin >= cur_out - (raw_sz - comp_len + cur_in)
        need = cur_out - (expected_len - comp_len + cur_in)
        if need > max_ahead:
            max_ahead = need

    while in_pos < comp_len:
        tok = comp[in_pos]
        in_pos += 1
        lit_len = tok >> 4
        if lit_len == 15:
            while True:
                b = comp[in_pos]
                in_pos += 1
                lit_len += b
                if b != 255:
                    break
        if lit_len:
            check_ahead(len(out) + lit_len, in_pos + lit_len)
            out.extend(comp[in_pos : in_pos + lit_len])
            in_pos += lit_len
        if in_pos >= comp_len:
            break
        dist = comp[in_pos] | (comp[in_pos + 1] << 8)
        in_pos += 2
        assert dist > 0 and dist <= len(out), f"Bad LZ4 dist {dist} at out={len(out)}"
        mlen = (tok & 0x0F) + 4
        if (tok & 0x0F) == 15:
            while True:
                b = comp[in_pos]
                in_pos += 1
                mlen += b
                if b != 255:
                    break
        check_ahead(len(out) + mlen, in_pos)
        for _ in range(mlen):
            out.append(out[-dist])

    margin = max(64, (max_ahead + 63) & ~63)
    return bytes(out), margin


def simulate_inplace_depack(comp: bytes, raw: bytes, margin: int) -> None:
    """Strictly simulate exact byte-for-byte 68000 in-place buffer execution."""
    raw_sz = len(raw)
    comp_sz = len(comp)
    buf = bytearray(raw_sz + margin)
    src_base = raw_sz + margin - comp_sz
    buf[src_base : src_base + comp_sz] = comp

    in_p = src_base
    in_end = src_base + comp_sz
    out_p = 0
    while in_p < in_end:
        assert in_p >= out_p, f"Overlap violation at tok: out={out_p} > in={in_p}"
        tok = buf[in_p]
        in_p += 1
        lit_len = tok >> 4
        if lit_len == 15:
            while True:
                b = buf[in_p]
                in_p += 1
                lit_len += b
                if b != 255:
                    break
        for _ in range(lit_len):
            assert in_p > out_p, f"Overlap violation in lit: out={out_p} >= in={in_p}"
            buf[out_p] = buf[in_p]
            out_p += 1
            in_p += 1
        if in_p >= in_end:
            break
        dist = buf[in_p] | (buf[in_p + 1] << 8)
        in_p += 2
        mlen = (tok & 0x0F) + 4
        if (tok & 0x0F) == 15:
            while True:
                b = buf[in_p]
                in_p += 1
                mlen += b
                if b != 255:
                    break
        for _ in range(mlen):
            assert out_p < in_p or in_p >= in_end, f"Overlap violation in match: out={out_p} >= in={in_p}"
            buf[out_p] = buf[out_p - dist]
            out_p += 1
    assert out_p == raw_sz and bytes(buf[:raw_sz]) == raw, "In-place LZ4 simulation mismatch!"


def build_packed_prg(src_prg: pathlib.Path, dst_prg: pathlib.Path) -> tuple[int, int, int]:
    subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-m68000", "-o", str(STUB_BIN), str(STUB_SRC)],
        check=True,
    )
    stub = STUB_BIN.read_bytes()
    assert len(stub) % 2 == 0, f"Stub length must be even, got {len(stub)}"

    prg = src_prg.read_bytes()
    magic, orig_text, orig_data, orig_bss, orig_sym = struct.unpack(">HIIII", prg[:18])
    assert magic == 0x601A and orig_data == 0 and orig_sym == 0
    raw = prg[28:]
    raw_sz = len(raw)

    comp = lz4_compress_block(raw)
    if len(comp) % 2:
        comp += b"\x00"  # wait: keep exact LZ4 block length? No! Trailing 0x00 token is harmless!
    # Wait: a trailing 0x00 byte IS a valid LZ4 token (0 lits, ends at in_p==in_end),
    # let's verify round-trip WITH exact comp bytes we write!
    unp, margin = lz4_decompress_verify_inplace(comp, raw_sz)
    assert unp == raw, "LZ4 round-trip mismatch!"
    simulate_inplace_depack(comp, raw, margin)

    hdr24 = struct.pack(">IIIIII", orig_text, orig_data, orig_bss, len(comp), raw_sz, margin)
    new_text = stub + hdr24 + comp
    # Reserve enough BSS so total TPA >= max(raw_sz + margin, orig_text + orig_data + orig_bss) + 512 B depacker
    need_total = max(raw_sz + margin, orig_text + orig_data + orig_bss) + 512
    assert need_total >= len(new_text)
    new_bss = need_total - len(new_text)
    # Minimal empty reloc table (stub is 100% PC-relative!)
    out_hdr = struct.pack(">HIIIIIIH", 0x601A, len(new_text), 0, new_bss, 0, 0, 0, 0)
    out = out_hdr + new_text + b"\x00\x00\x00\x00"
    dst_prg.write_bytes(out)
    return len(prg), len(out), margin


def encode_msa_uncompressed(st: bytes) -> bytes:
    """Wrap raw 720 KB .st image into an uncompressed .msa (standard Atari ST format)."""
    track_sz = SECTORS_PER_TRACK * SECTOR_SIZE  # 4608 B
    assert len(st) == TRACKS * SIDES * track_sz
    out = bytearray(struct.pack(">HHHHH", 0x0E0F, SECTORS_PER_TRACK, SIDES - 1, 0, TRACKS - 1))
    for i in range(TRACKS * SIDES):
        trk = st[i * track_sz : (i + 1) * track_sz]
        out.extend(struct.pack(">H", track_sz))
        out.extend(trk)
    return bytes(out)


def verify_msa_roundtrip(msa: bytes, expected_st: bytes) -> None:
    magic, spt, sides_m1, st_trk, end_trk = struct.unpack_from(">HHHHH", msa, 0)
    assert magic == 0x0E0F and spt == SECTORS_PER_TRACK and sides_m1 == SIDES - 1
    assert st_trk == 0 and end_trk == TRACKS - 1
    track_sz = spt * SECTOR_SIZE
    pos = 10
    rebuilt = bytearray()
    for _ in range((end_trk - st_trk + 1) * (sides_m1 + 1)):
        blen = struct.unpack_from(">H", msa, pos)[0]
        pos += 2
        assert blen == track_sz
        rebuilt.extend(msa[pos : pos + blen])
        pos += blen
    assert pos == len(msa) and bytes(rebuilt) == expected_st, "MSA round-trip mismatch!"


def patch_tos_serial_nonboot(st: bytearray, serial3: bytes) -> None:
    assert len(serial3) == 3
    st[0x08:0x0B] = serial3
    # Ensure boot-sector big-endian 16-bit word sum != $1234
    s = sum(struct.unpack_from(">256H", st, 0)) & 0xFFFF
    if s == 0x1234:
        st[0x1FE] ^= 0x01
        st[0x1FF] ^= 0x01


def write_instructions_txt() -> str:
    return (
        f"Mad Professor Mariarti Enhanced v{VER} - 720 KB Single-Disk Floppy Release\r\n"
        f"enhanced by dad_prg v{VER}\r\n"
        "=====================================================================\r\n"
        "\r\n"
        "Disk Image Geometry:\r\n"
        f"  File:        {OUT_ST_NAME} (and uncompressed {OUT_MSA_NAME})\r\n"
        "  Format:      Standard Atari ST / DOS 720 KB DD (AUTO\\ bootable)\r\n"
        "  Tracks:      80 (0..79)\r\n"
        "  Sides:       2\r\n"
        "  Sectors/trk: 9\r\n"
        "  Sector size: 512 bytes\r\n"
        "  Total size:  737,280 bytes (80 x 2 x 9 x 512)\r\n"
        "  Volume:      MARIARTI (TOS 24-bit serial: M11, non-bootsector)\r\n"
        "\r\n"
        "How to Boot / Write to Disk:\r\n"
        "  - Hatari / MiSTer / Gotek (FlashFloppy): Copy the .st or .msa image\r\n"
        "    directly and boot as Drive A:. The disk auto-boots via A:\\AUTO\\.\r\n"
        "  - Real 3.5\" DD floppy (PC): Use Rawrite / WinImage / dd / Greaseweazle\r\n"
        "    with standard 720 KB 80x2x9 geometry:\r\n"
        f"      gw write --tracks=c=0-79:h=0-1 --format=ibm.720 {OUT_ST_NAME}\r\n"
        f"      dd if={OUT_ST_NAME} of=/dev/fd0 bs=512 count=1440\r\n"
        "  - Real Atari ST: Use MSA / FastCopy / JayMSA to write the .msa image.\r\n"
        "\r\n"
        "High Scores (MARIARTI.HIS):\r\n"
        "  - Top-10 scores are automatically saved to A:\\MARIARTI.HIS whenever\r\n"
        "    a new entry joins the table. Write-protected disks are supported\r\n"
        "    safely (save errors are ignored).\r\n"
        "\r\n"
        "Memory Notes:\r\n"
        "  - 1 MB+ STE / Mega STE / Falcon 030: Full STE Blitter, smooth hardware\r\n"
        "    scrolling, Lab Map Pause overlay (F1 / JagPad Pause), and 12.5 kHz\r\n"
        "    DMA audio (ARCPROF.MOD default, F9=ARC/AMI, F10=DMA/YM+SFX/YM).\r\n"
        "  - 512 KB plain Atari ST (TOS 1.04): LZ4 self-unpacks cleanly into\r\n"
        "    512 KB RAM and falls back gracefully to YM2149 + disk streaming.\r\n"
    )


def main() -> int:
    DIST_DIR.mkdir(parents=True, exist_ok=True)
    if FLOPPY_STAGE.exists():
        shutil.rmtree(FLOPPY_STAGE)
    auto_dir = FLOPPY_STAGE / "AUTO"
    auto_dir.mkdir(parents=True)

    orig_sz, packed_sz, margin = build_packed_prg(
        GAME_OUT / "MARIARTI.PRG",
        auto_dir / "MARIARTI.PRG",
    )
    print(
        f"LZ4 packed MARIARTI.PRG: {orig_sz:,} B -> {packed_sz:,} B "
        f"({100.0 * packed_sz / orig_sz:.1f}%, overlap margin={margin} B)"
    )

    asset_names = [f"PROF{i}" for i in range(1, 8)] + ["MPTITLE.MOD", "PROFY.MOD", "ARCPROF.MOD"]
    for name in asset_names:
        shutil.copy2(GAME_OUT / name, FLOPPY_STAGE / name)

    readme_src = GAME_DIR / "patches" / "README_HD.TXT"
    (FLOPPY_STAGE / "PATCHED.TXT").write_bytes(readme_src.read_text().replace("\n", "\r\n").encode("ascii"))

    total_files = sum(p.stat().st_size for p in FLOPPY_STAGE.rglob("*") if p.is_file())
    print(f"Total floppy payload: {total_files:,} B ({total_files / 1024:.1f} KB / ~713 KB usable)")

    st_path = BUILD_DIR / OUT_ST_NAME
    if st_path.exists():
        st_path.unlink()

    subprocess.run(
        ["mformat", "-C", "-f", "720", "-v", "MARIARTI", "-i", str(st_path), "::"],
        check=True,
    )
    subprocess.run(["mmd", "-i", str(st_path), "::AUTO"], check=True)
    subprocess.run(["mcopy", "-i", str(st_path), str(auto_dir / "MARIARTI.PRG"), "::AUTO/MARIARTI.PRG"], check=True)
    for name in asset_names + ["PATCHED.TXT"]:
        subprocess.run(["mcopy", "-i", str(st_path), str(FLOPPY_STAGE / name), f"::{name}"], check=True)

    st_data = bytearray(st_path.read_bytes())
    assert len(st_data) == FLOPPY_SIZE, f"Unexpected .st size: {len(st_data)}"
    patch_tos_serial_nonboot(st_data, b"M11")
    st_path.write_bytes(st_data)

    msa_data = encode_msa_uncompressed(bytes(st_data))
    verify_msa_roundtrip(msa_data, bytes(st_data))
    msa_path = BUILD_DIR / OUT_MSA_NAME
    msa_path.write_bytes(msa_data)

    writing_txt = write_instructions_txt()
    writing_path = BUILD_DIR / "WRITING_DISKS.TXT"
    writing_path.write_bytes(writing_txt.encode("ascii"))

    zip_path = DIST_DIR / OUT_ZIP_NAME
    if zip_path.exists():
        zip_path.unlink()
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for p in (st_path, msa_path, writing_path):
            zi = zipfile.ZipInfo(p.name, date_time=(2026, 1, 1, 0, 0, 0))
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = 0o644 << 16
            zf.writestr(zi, p.read_bytes())
    print(f"Built {zip_path} ({zip_path.stat().st_size:,} B)")

    checker = GAME_DIR.parent.parent.parent.parent / "tools" / "check_floppy.py"
    subprocess.run([sys.executable, str(checker), str(zip_path)], check=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
