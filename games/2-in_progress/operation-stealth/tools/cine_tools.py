#!/usr/bin/env python3
"""Cinématique / Operation Stealth asset, bundle, ADF, and C3-depack tools."""

import os
import struct
from pathlib import Path


def depack_c3(data: bytes) -> bytes:
    """Depack a C3-compressed DELPHINE.FIC executable into a GEMDOS .PRG."""
    if data[:2] != b"C3":
        raise ValueError(f"Expected C3 magic, got {data[:2]!r}")
    src = data[0x20:]
    out = bytearray()
    i = 0
    while i < len(src):
        d0 = src[i]
        i += 1
        if d0 == 0:
            break
        if (d0 & 0x80) == 0:
            out.extend(src[i : i + d0])
            i += d0
        else:
            d2 = d0 & 0x3F
            if d0 & 0x40:
                d2 += 3
                dist = (src[i] << 8) | src[i + 1]
                i += 2
            else:
                d2 += 2
                dist = src[i]
                i += 1
            for _ in range(d2 + 1):
                out.append(out[-dist])
    return bytes(out)


def cine_unpack(src: bytes) -> bytes:
    """Unpack Delphine ByteKiller-compressed data."""
    if len(src) < 12:
        return src
    src_pos = len(src) - 4
    (unpacked_len,) = struct.unpack(">I", src[src_pos : src_pos + 4])
    src_pos -= 4
    (crc,) = struct.unpack(">I", src[src_pos : src_pos + 4])
    src_pos -= 4
    (chunk,) = struct.unpack(">I", src[src_pos : src_pos + 4])
    crc ^= chunk

    dst = bytearray(unpacked_len)
    dst_pos = unpacked_len

    def rcr(cf: int) -> int:
        nonlocal chunk
        ret = chunk & 1
        chunk = (chunk >> 1) | ((1 << 31) if cf else 0)
        return ret

    def next_bit() -> int:
        nonlocal chunk, src_pos, crc
        cf = rcr(0)
        if chunk == 0:
            src_pos -= 4
            (chunk,) = struct.unpack(">I", src[src_pos : src_pos + 4])
            crc ^= chunk
            cf = rcr(1)
        return cf

    def get_bits(n: int) -> int:
        c = 0
        for _ in range(n):
            c = (c << 1) | next_bit()
        return c

    def unpack_raw(count: int) -> None:
        nonlocal dst_pos
        for _ in range(count):
            dst_pos -= 1
            dst[dst_pos] = get_bits(8)

    def copy_rel(offset: int, count: int) -> None:
        nonlocal dst_pos
        for _ in range(count):
            dst_pos -= 1
            dst[dst_pos] = dst[dst_pos + offset]

    while dst_pos > 0:
        if not next_bit():
            if not next_bit():
                unpack_raw(get_bits(3) + 1)
            else:
                copy_rel(get_bits(8), 2)
        else:
            c = get_bits(2)
            if c == 3:
                unpack_raw(get_bits(8) + 9)
            elif c < 2:
                copy_rel(get_bits(c + 9), c + 3)
            else:
                size = get_bits(8)
                copy_rel(get_bits(12), size + 1)

    if crc != 0:
        raise ValueError(f"ByteKiller CRC mismatch: {crc:#x}")
    return bytes(dst)


def parse_bundle_raw(data: bytes) -> list[tuple[str, bytes, int]]:
    """Parse a Cinématique bundle into [(name, raw_blob, unpacked_size), ...]."""
    n, esz = struct.unpack(">HH", data[:4])
    entries = []
    for i in range(n):
        rec = data[4 + i * esz : 4 + (i + 1) * esz]
        name = rec[:14].split(b"\x00")[0].decode("latin1")
        off, psz, usz = struct.unpack(">III", rec[14:26])
        entries.append((name, data[off : off + psz], usz))
    return entries


def parse_bundle(data: bytes) -> dict[str, bytes]:
    """Parse and unpack all entries in a Cinématique bundle."""
    out = {}
    for name, blob, usz in parse_bundle_raw(data):
        out[name] = blob if len(blob) == usz else cine_unpack(blob)
    return out


def build_bundle(entries: list[tuple[str, bytes, int]]) -> bytes:
    """Build a Cinématique bundle from [(name, raw_or_packed_blob, unpacked_size), ...]."""
    n = len(entries)
    esz = 30
    header_size = 4 + n * esz
    dir_buf = bytearray(struct.pack(">HH", n, esz))
    payload = bytearray()
    cur_off = header_size
    for name, blob, usz in entries:
        name_b = name.encode("latin1")[:14].ljust(14, b"\x00")
        psz = len(blob)
        dir_buf.extend(name_b)
        dir_buf.extend(struct.pack(">III", cur_off, psz, usz))
        dir_buf.extend(b"\x00" * (esz - 26))
        payload.extend(blob)
        cur_off += psz
    return bytes(dir_buf + payload)


def extract_adf_file(adf_path: str | Path, filename: str) -> bytes:
    """Extract a file from an Amiga OFS/FFS ADF image (root directory)."""
    data = Path(adf_path).read_bytes()
    is_ffs = (data[3] & 1) == 1

    def read_blk(n: int) -> bytes:
        return data[n * 512 : (n + 1) * 512]

    root = read_blk(880)
    for i in range(72):
        (entry,) = struct.unpack(">I", root[24 + i * 4 : 28 + i * 4])
        while entry:
            eb = read_blk(entry)
            ename = eb[433 : 433 + eb[432]].decode("latin1", errors="replace")
            if ename.lower() == filename.lower():
                (fsize,) = struct.unpack(">I", eb[324:328])
                out = bytearray()
                (blk_num,) = struct.unpack(">I", eb[16:20])
                while blk_num and len(out) < fsize:
                    db = read_blk(blk_num)
                    if is_ffs:
                        out.extend(db)
                        break
                    (dsz,) = struct.unpack(">I", db[12:16])
                    out.extend(db[24 : 24 + dsz])
                    (blk_num,) = struct.unpack(">I", db[16:20])
                return bytes(out[:fsize])
            (entry,) = struct.unpack(">I", eb[496:500])
    raise FileNotFoundError(f"{filename} not found in {adf_path}")


def build_vol_cnf(bundle_disk_list: list[tuple[str, int, list[str]]]) -> bytes:
    """Build VOL.CNF from [(bundle_name, disk_num, [entry_names...]), ...]."""
    nbundles = len(bundle_disk_list)
    esz = 20
    hdr = bytearray(struct.pack(">HH", nbundles, esz))
    body = bytearray()
    for bname, disk_num, names in bundle_disk_list:
        bname_b = bname.encode("latin1")[:14].ljust(14, b"\x00")
        sz = len(names) * 13
        hdr.extend(bname_b)
        hdr.extend(struct.pack(">HHH", disk_num, 0, sz))
        body.extend(struct.pack(">I", sz))
        for nm in names:
            body.extend(nm.encode("latin1")[:12].ljust(13, b"\x00"))
    return bytes(hdr + body)


if __name__ == "__main__":
    root = Path(__file__).resolve().parent.parent
    fic = (root / "originals/OPSTEALE/FILES/DELPHINE.FIC").read_bytes()
    prg = depack_c3(fic)
    out_prg = root / "build/base/DELPHINE.PRG"
    out_prg.parent.mkdir(parents=True, exist_ok=True)
    out_prg.write_bytes(prg)
    print(f"Wrote {out_prg} ({len(prg)} bytes)")
