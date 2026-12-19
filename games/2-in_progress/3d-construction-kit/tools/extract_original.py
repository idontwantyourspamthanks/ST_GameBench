#!/usr/bin/env python3
"""Extract files from the original 3D Construction Kit v1.20 .st image into work/orig/.

Parses FAT12 directly in Python because the v1.20 image has fat[0]=0xf7 while
BPB media=0xf9, which causes mtools (mdir/mcopy) to reject it.
"""
from __future__ import annotations

import hashlib
import struct
import sys
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
SRC_ST = GAME_DIR / "originals" / "3D Construction Kit, The v1.20 (1991)(Domark)(M4)[a].st"
OUT_DIR = GAME_DIR / "work" / "orig"

EXPECTED_ST_MD5 = "92969b0ef2506c7b902c448d2b04da5e"
EXPECTED_FILES_MD5_PREFIX = {
    "3DKIT.PRG": "8e7b9ca7",
    "RUNNER": "97958b57",
    "DATA/KITGAME": "0f1a5207",
}


def md5_hex(data: bytes) -> str:
    return hashlib.md5(data).hexdigest()


def extract_fat12(image: bytes, out_dir: Path) -> dict[str, bytes]:
    bps = struct.unpack_from("<H", image, 11)[0]
    spc = image[13]
    res = struct.unpack_from("<H", image, 14)[0]
    nfats = image[16]
    ndirs = struct.unpack_from("<H", image, 17)[0]
    spf = struct.unpack_from("<H", image, 22)[0]

    fat_off = res * bps
    root_off = fat_off + nfats * spf * bps
    data_off = root_off + ndirs * 32
    cluster_size = spc * bps

    def fat12_next(c: int) -> int:
        off = fat_off + (c * 3) // 2
        val = struct.unpack_from("<H", image, off)[0]
        return (val >> 4) if (c & 1) else (val & 0xFFF)

    def read_chain(start: int, size: int | None = None) -> bytes:
        buf = bytearray()
        seen: set[int] = set()
        c = start
        while 2 <= c < 0xFF8 and c not in seen:
            seen.add(c)
            off = data_off + (c - 2) * cluster_size
            buf.extend(image[off : off + cluster_size])
            c = fat12_next(c)
        return bytes(buf[:size]) if size is not None else bytes(buf)

    extracted: dict[str, bytes] = {}

    def walk(dir_bytes: bytes, prefix: str = "") -> None:
        for i in range(0, len(dir_bytes), 32):
            e = dir_bytes[i : i + 32]
            if len(e) < 32 or e[0] == 0:
                break
            if e[0] == 0xE5 or e[11] == 0x0F:
                continue
            name = e[0:8].decode("latin1").rstrip()
            ext = e[8:11].decode("latin1").rstrip()
            attr = e[11]
            cl = struct.unpack_from("<H", e, 26)[0]
            sz = struct.unpack_from("<I", e, 28)[0]
            rel = f"{prefix}{name}" + (f".{ext}" if ext else "")
            if attr & 0x08:  # volume label
                continue
            if attr & 0x10:  # directory
                if name in (".", ".."):
                    continue
                (out_dir / rel).mkdir(parents=True, exist_ok=True)
                walk(read_chain(cl), rel + "/")
            else:
                blob = read_chain(cl, sz)
                dest = out_dir / rel
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(blob)
                extracted[rel] = blob

    out_dir.mkdir(parents=True, exist_ok=True)
    walk(image[root_off:data_off])
    return extracted


def main() -> int:
    if not SRC_ST.is_file():
        print(f"ERROR: missing source image: {SRC_ST}", file=sys.stderr)
        return 1

    raw = SRC_ST.read_bytes()
    actual_md5 = md5_hex(raw)
    if actual_md5 != EXPECTED_ST_MD5:
        print(
            f"ERROR: MD5 mismatch for {SRC_ST.name}: got {actual_md5}, expected {EXPECTED_ST_MD5}",
            file=sys.stderr,
        )
        return 1

    files = extract_fat12(raw, OUT_DIR)
    for rel, expected_prefix in EXPECTED_FILES_MD5_PREFIX.items():
        if rel not in files:
            print(f"ERROR: expected file missing after extraction: {rel}", file=sys.stderr)
            return 1
        got = md5_hex(files[rel])
        if not got.startswith(expected_prefix):
            print(
                f"ERROR: MD5 mismatch for {rel}: got {got}, expected prefix {expected_prefix}",
                file=sys.stderr,
            )
            return 1

    print(f"Extracted {len(files)} files to {OUT_DIR}")
    for rel in sorted(files):
        print(f"  {rel:26s} {len(files[rel]):7d}  {md5_hex(files[rel])[:8]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
