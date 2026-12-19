#!/usr/bin/env python3
"""Build a standard 720 KB (80x2x9) auto-booting floppy image (.st + .msa) for Powerdrome v1.1.

Follows .omp/skills/st-floppy-packaging/SKILL.md:
- Standard 720 KB (80 tracks x 2 sides x 9 sectors/track = 737,280 bytes)
- Valid FAT12 BPB, non-$1234 boot checksum (AUTO\\ folder disk)
- Distinct Atari ST TOS 24-bit serial at $08..$0A (b"PD1")
- Paired uncompressed .msa verified round-trip
"""
from __future__ import annotations

import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

TRACKS = 80
SIDES = 2
SPT = 9
SECTOR = 512
DISK_SIZE = TRACKS * SIDES * SPT * SECTOR  # 737,280 bytes


def set_tos_serial(disk: Path, serial3: bytes) -> bytes:
    assert len(serial3) == 3
    raw = bytearray(disk.read_bytes())
    raw[8:11] = serial3
    # Ensure non-bootable AUTO\ disk boot sector does not sum to $1234
    if (sum(struct.unpack(">256H", raw[:512])) & 0xFFFF) == 0x1234:
        raw[510] ^= 0x01
    st_bytes = bytes(raw)
    disk.write_bytes(st_bytes)
    return st_bytes


def st_to_msa(st: bytes, tracks: int = TRACKS, sides: int = SIDES, spt: int = SPT) -> bytes:
    track_len = spt * SECTOR
    assert len(st) == tracks * sides * track_len
    out = bytearray(struct.pack(">HHHHH", 0x0E0F, spt, sides - 1, 0, tracks - 1))
    for o in range(0, len(st), track_len):
        out += struct.pack(">H", track_len) + st[o : o + track_len]
    return bytes(out)


def msa_to_st(msa: bytes) -> bytes:
    magic, spt, sides_m1, start_t, end_t = struct.unpack_from(">HHHHH", msa, 0)
    assert magic == 0x0E0F
    track_len = spt * SECTOR
    out = bytearray()
    pos = 10
    for _ in range((end_t - start_t + 1) * (sides_m1 + 1)):
        dlen = struct.unpack_from(">H", msa, pos)[0]
        pos += 2
        assert dlen == track_len, f"Expected uncompressed track ({track_len}), got {dlen}"
        out += msa[pos : pos + dlen]
        pos += dlen
    return bytes(out)


def build_floppy(game_dir: Path, out_dir: Path, stem: str = "Powerdrome_v1.4") -> tuple[Path, Path]:
    out_dir.mkdir(parents=True, exist_ok=True)
    st_path = out_dir / f"{stem}.st"
    msa_path = out_dir / f"{stem}.msa"

    # Create blank 720 KB image and format as FAT12 (TOS-compatible 80x2x9)
    st_path.write_bytes(b"\x00" * DISK_SIZE)
    subprocess.run(
        ["mformat", "-i", str(st_path), "-f", "720", "-v", "POWERDROME", "-N", "50443130", "::"],
        check=True,
    )
    # Create AUTO/ and AWK/ and copy files (skip duplicate AWK/ACTARUS.PRG if desired,
    # keeping disk tidy — we still have plenty of room so copying exact layout works cleanly!)
    subprocess.run(["mmd", "-i", str(st_path), "::/AUTO"], check=True)
    subprocess.run(["mmd", "-i", str(st_path), "::/AWK"], check=True)
    subprocess.run(["mcopy", "-i", str(st_path), str(game_dir / "AUTO" / "ACTARUS.PRG"), "::/AUTO/ACTARUS.PRG"], check=True)
    for f in sorted((game_dir / "AWK").iterdir()):
        if f.name.upper() == "ACTARUS.PRG":
            continue  # only needed in AUTO\; saves 130 KB on floppy
        subprocess.run(["mcopy", "-i", str(st_path), str(f), f"::/AWK/{f.name}"], check=True)

    # Patch distinct TOS 24-bit disk serial ($08..$0A) and non-$1234 checksum guard
    st_bytes = set_tos_serial(st_path, b"PD1")
    assert len(st_bytes) == DISK_SIZE

    # Build paired uncompressed .msa and verify round-trip byte-for-byte
    msa_bytes = st_to_msa(st_bytes)
    assert msa_to_st(msa_bytes) == st_bytes, "MSA round-trip mismatch!"
    msa_path.write_bytes(msa_bytes)

    return st_path, msa_path


if __name__ == "__main__":
    root = Path(__file__).resolve().parent.parent
    gdir = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "build" / "game"
    odir = Path(sys.argv[2]) if len(sys.argv) > 2 else root / "build" / "floppy"
    stem = sys.argv[3] if len(sys.argv) > 3 else "Powerdrome_v1.4"
    st_p, msa_p = build_floppy(gdir, odir, stem)
    print(f"Built {st_p} ({st_p.stat().st_size} B) and {msa_p} ({msa_p.stat().st_size} B) — round-trip OK")
