#!/usr/bin/env python3
"""Extract Sensible Soccer v1.1 ST Disk 1 & Disk 2 into work/extracted/disk1/ and disk2/.

Each track in the .st image is 0x1400 (5120) bytes = 12 logical sectors of
0x1aa (426) bytes + 8 bytes of "\x00SOS\xdb\x6d\xb6\xdb" padding.
Each 426-byte sector is 0x1a8 (424) payload bytes followed by a 2-byte big-endian
(next_trk << 8) | next_sec link word.
"""
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ORIG_SENSI = ROOT / "originals" / "sensible-soccer"
OUT_BASE = ROOT / "work" / "extracted"

TRACK_RAW = 0x1400
SEC_BYTES = 0x1AA
SEC_PAYLOAD = 0x1A8

DISKS = [
    ("Sensible Soccer v1.1 (1992)(Renegade)(M4)(Disk 1 of 2)[cr ICS].st", "disk1"),
    ("Sensible Soccer v1.1 (1992)(Renegade)(M4)(Disk 2 of 2)[cr ICS].st", "disk2"),
]


def read_logical_stream(data: bytes, start_trk: int, start_sec: int, size: int) -> bytes:
    out = bytearray()
    trk = start_trk
    sec = start_sec
    while len(out) < size:
        pos = trk * TRACK_RAW + sec * SEC_BYTES
        take = min(SEC_PAYLOAD, size - len(out))
        out.extend(data[pos : pos + take])
        nxt = struct.unpack_from(">H", data, pos + SEC_PAYLOAD)[0]
        trk, sec = nxt >> 8, nxt & 0xFF
    return bytes(out)


def extract_disk(st_path: Path, out_dir: Path) -> dict[str, bytes]:
    data = st_path.read_bytes()
    assert data[0x1400:0x140a] == b"Sensi disk", f"Unexpected header in {st_path.name}: {data[0x1400:0x1410]!r}"
    n_files = struct.unpack_from(">H", data, 0x141A)[0]
    out_dir.mkdir(parents=True, exist_ok=True)
    extracted = {}
    for i in range(n_files):
        ent = data[0x1420 + i * 32 : 0x1420 + (i + 1) * 32]
        name = ent[:12].split(b"\x00", 1)[0].decode("ascii", "strict")
        ts = struct.unpack_from(">H", ent, 26)[0]
        trk, sec = ts >> 8, ts & 0xFF
        size = struct.unpack_from(">I", ent, 28)[0]
        blob = read_logical_stream(data, trk, sec, size)
        (out_dir / name).write_bytes(blob)
        extracted[name] = blob
    print(f"Extracted {n_files} files from {st_path.name} -> {out_dir}")
    return extracted


def main():
    d1 = extract_disk(ORIG_SENSI / DISKS[0][0], OUT_BASE / DISKS[0][1])
    d2 = extract_disk(ORIG_SENSI / DISKS[1][0], OUT_BASE / DISKS[1][1])

    # Verify key headers & exact SOCCERE alignment
    assert len(d1["SOCCERU"]) == 162298 and d1["SOCCERU"][:6] == bytes.fromhex("4ef900004024")
    assert len(d1["SOCCERE"]) == 171788 and d1["SOCCERE"][:6] == bytes.fromhex("4ef900080024")
    assert d1["SOCCERE"][0x0C10:0x0C18] == b"SOCCERE\x00", f"SOCCERE alignment mismatch: {d1['SOCCERE'][0x0c10:0x0c20]!r}"
    assert len(d1["SOCCER"]) == 12176 and d1["SOCCER"][:6] == bytes.fromhex("4ef900038c24")
    assert d1["LOADER31"][:4] == b"FORM" and d1["LOADER31"][8:16] == b"ILBMBMHD"
    assert b"PLAY MATCH" in d2["TEXT0"]
    print("Verified SOCCERU, SOCCERE ($0c10=='SOCCERE\\0'), SOCCER, LOADER31, and TEXT0 headers.")


if __name__ == "__main__":
    main()
