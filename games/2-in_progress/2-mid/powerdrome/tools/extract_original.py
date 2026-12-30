#!/usr/bin/env python3
"""Extract files from originals/Powerdrome (1989)(Electronic Arts)[cr STCS].st.

The STCS disk uses a non-standard media byte (f7/f9) that causes mtools to
reject it, so we parse the FAT12 filesystem directly.
"""
from __future__ import annotations

import hashlib
import os
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC_ST = ROOT / "originals" / "Powerdrome (1989)(Electronic Arts)[cr STCS].st"
OUT_DIR = ROOT / "work" / "orig"


def extract_all(src: Path = SRC_ST, out_dir: Path = OUT_DIR) -> list[tuple[str, int, str]]:
    data = src.read_bytes()
    bps = struct.unpack_from("<H", data, 11)[0]
    spc = data[13]
    rsvd = struct.unpack_from("<H", data, 14)[0]
    nfats = data[16]
    nroots = struct.unpack_from("<H", data, 17)[0]
    spf = struct.unpack_from("<H", data, 22)[0]

    fat_off = rsvd * bps
    root_off = fat_off + nfats * spf * bps
    data_off = root_off + nroots * 32

    def next_clus(c: int) -> int:
        off = fat_off + (c * 3) // 2
        val = struct.unpack_from("<H", data, off)[0]
        return (val >> 4) if (c & 1) else (val & 0xFFF)

    def read_chain(c: int, size: int | None = None) -> bytes:
        out = bytearray()
        seen = set()
        while 2 <= c < 0xFF0:
            if c in seen:
                raise RuntimeError(f"FAT cycle at cluster {c}")
            seen.add(c)
            off = data_off + (c - 2) * spc * bps
            out.extend(data[off : off + spc * bps])
            c = next_clus(c)
        return bytes(out[:size]) if size is not None else bytes(out)

    extracted: list[tuple[str, int, str]] = []

    def walk(buf: bytes, rel_dir: Path) -> None:
        for i in range(0, len(buf), 32):
            ent = buf[i : i + 32]
            if ent[0] == 0:
                break
            if ent[0] == 0xE5 or ent[11] == 0x0F:
                continue
            name = ent[0:8].decode("ascii", "replace").strip()
            ext = ent[8:11].decode("ascii", "replace").strip()
            attr = ent[11]
            clus = struct.unpack_from("<H", ent, 26)[0]
            size = struct.unpack_from("<I", ent, 28)[0]
            if attr & 0x08:  # volume label
                continue
            fname = f"{name}.{ext}" if ext else name
            if name in (".", ".."):
                continue
            dest = rel_dir / fname
            if attr & 0x10:
                (out_dir / dest).mkdir(parents=True, exist_ok=True)
                walk(read_chain(clus), dest)
            else:
                content = read_chain(clus, size)
                out_path = out_dir / dest
                out_path.parent.mkdir(parents=True, exist_ok=True)
                out_path.write_bytes(content)
                md5 = hashlib.md5(content).hexdigest()
                extracted.append((str(dest), len(content), md5))

    out_dir.mkdir(parents=True, exist_ok=True)
    walk(data[root_off:data_off], Path())
    return extracted


if __name__ == "__main__":
    files = extract_all()
    print(f"Extracted {len(files)} files from {SRC_ST.name} -> {OUT_DIR}:")
    for rel, sz, md5 in files:
        print(f"  {rel:22s} {sz:8d}  {md5}")
