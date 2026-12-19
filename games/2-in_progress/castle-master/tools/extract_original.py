#!/usr/bin/env python3
"""Extract Castle Master (M3) original .st and depack J.PRG / M.PRG.

Outputs:
  work/orig/      - unmodified root files from the original FAT12 image
  work/unpacked/  - depacked J.PRG and M.PRG plus unmodified support files
  build/game/     - initial unpatched runnable tree (copy of work/unpacked/)
"""

from __future__ import annotations

import hashlib
import shutil
import struct
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
ORIG_ST = GAME_DIR / "originals" / "Castle Master (1990)(Domark)(M3).st"
ORIG_MD5 = "d437249201bd701d6909add0b38d3642"

WORK_ORIG = GAME_DIR / "work" / "orig"
WORK_UNPACKED = GAME_DIR / "work" / "unpacked"
BUILD_GAME = GAME_DIR / "build" / "game"


def extract_fat12(img: bytes) -> dict[str, bytes]:
    bps, spc, res, nfats, nroot, _tot, _media, spf = struct.unpack_from(
        "<HBHBHHBH", img, 11
    )
    if bps != 512 or spc == 0 or nfats == 0 or spf == 0:
        raise ValueError(f"Unexpected BPB: bps={bps} spc={spc} nfats={nfats} spf={spf}")
    fat_off = res * bps
    root_off = (res + nfats * spf) * bps
    data_off = root_off + nroot * 32
    fat = img[fat_off : fat_off + spf * bps]

    def next_cl(c: int) -> int:
        o = (c * 3) // 2
        v = struct.unpack_from("<H", fat, o)[0]
        return (v & 0xFFF) if (c % 2 == 0) else (v >> 4)

    def read_file(start_cl: int, size: int) -> bytes:
        out = bytearray()
        c = start_cl
        seen = set()
        while 2 <= c < 0xFF8 and len(out) < size:
            if c in seen:
                raise ValueError(f"FAT loop at cluster {c}")
            seen.add(c)
            off = data_off + (c - 2) * spc * bps
            out.extend(img[off : off + spc * bps])
            c = next_cl(c)
        return bytes(out[:size])

    files: dict[str, bytes] = {}
    for i in range(nroot):
        e = img[root_off + i * 32 : root_off + (i + 1) * 32]
        if e[0] == 0:
            break
        if e[0] == 0xE5 or e[11] == 0x0F or (e[11] & 0x18):
            continue
        name = e[0:8].decode("latin1").rstrip()
        ext = e[8:11].decode("latin1").rstrip()
        full = name + ("." + ext if ext else "")
        cl = struct.unpack_from("<H", e, 26)[0]
        sz = struct.unpack_from("<I", e, 28)[0]
        files[full] = read_file(cl, sz)
    return files


def depack_incentive(prg: bytes) -> bytes:
    """Depack Incentive Software Huffman + RLE packed TOS PRG."""
    if prg[:2] != b"\x60\x1a":
        raise ValueError(f"Not a TOS PRG (magic={prg[:2].hex()})")
    tlen = struct.unpack_from(">I", prg, 2)[0]
    data = prg[28 + tlen :]
    nlongs = struct.unpack_from(">I", data, 0)[0]
    tree_sz = struct.unpack_from(">H", data, 4)[0]
    tree = data[6 : 6 + tree_sz]
    bits_off = 6 + tree_sz
    if bits_off + nlongs * 4 > len(data):
        raise ValueError("Packed bitstream truncated")

    out = bytearray()
    d4 = -1
    d5 = -1

    def emit(b: int) -> None:
        nonlocal d4, d5
        b &= 0xFF
        if d4 >= 0:
            out.extend([b] * (d4 + 1))
            d4 = -1
        elif d5 >= 0:
            out.append(b)
            d5 -= 1
        else:
            if (b & 0x80) == 0:
                d4 = b
            else:
                d5 = b & 0x7F

    node = 0
    for idx in range(nlongs):
        word = struct.unpack_from(">I", data, bits_off + idx * 4)[0]
        for bit in range(32):
            c = (word >> (31 - bit)) & 1
            val = struct.unpack_from(">h", tree, node + (2 if c else 0))[0]
            if val < 0 or val > 0x201:
                uval = val & 0xFFFF
                hi = (uval >> 8) & 0xFF
                lo = uval & 0xFF
                if hi != 0xFF:
                    emit(hi)
                emit(lo)
                node = 0
            else:
                node = val * 4

    if d4 != -1 or d5 != -1:
        raise ValueError(f"RLE state not drained at EOF: d4={d4} d5={d5}")
    return bytes(out)


def validate_tos_prg(name: str, data: bytes) -> tuple[int, int, int, int, int]:
    if len(data) < 28 or data[:2] != b"\x60\x1a":
        raise ValueError(f"{name}: invalid TOS PRG header")
    tlen, dlen, blen, slen = struct.unpack_from(">IIII", data, 2)
    reloc_off = 28 + tlen + dlen + slen
    if reloc_off > len(data):
        raise ValueError(f"{name}: truncated before relocation table")
    img_len = tlen + dlen
    reloc = data[reloc_off:]
    count = 0
    if len(reloc) >= 4:
        first = struct.unpack_from(">I", reloc, 0)[0]
        if first != 0:
            pos = first
            if pos + 4 > img_len:
                raise ValueError(f"{name}: first reloc {pos:#x} out of range {img_len:#x}")
            count = 1
            idx = 4
            terminated = False
            while idx < len(reloc):
                b = reloc[idx]
                idx += 1
                if b == 0:
                    terminated = True
                    break
                if b == 1:
                    pos += 0xFE
                else:
                    pos += b
                    if pos + 4 > img_len:
                        raise ValueError(
                            f"{name}: reloc {pos:#x} out of range {img_len:#x} at idx {idx-1}"
                        )
                    count += 1
            if not terminated:
                raise ValueError(f"{name}: relocation table not NUL-terminated")
    else:
        raise ValueError(f"{name}: missing relocation table")
    return tlen, dlen, blen, slen, count


def main() -> None:
    raw = ORIG_ST.read_bytes()
    digest = hashlib.md5(raw).hexdigest()
    if digest != ORIG_MD5:
        raise ValueError(f"MD5 mismatch for {ORIG_ST.name}: {digest} != {ORIG_MD5}")

    files = extract_fat12(raw)
    print(f"Extracted {len(files)} files from {ORIG_ST.name} (md5={digest})")

    for d in (WORK_ORIG, WORK_UNPACKED, BUILD_GAME):
        d.mkdir(parents=True, exist_ok=True)

    for name, data in sorted(files.items()):
        (WORK_ORIG / name).write_bytes(data)
        print(f"  orig/{name:12s} {len(data):7d} B")

    expected = {
        "J.PRG": (113376, 112724, 0, 32974, 0),
        "M.PRG": (413196, 408412, 0, 0, 0),
    }
    for name, data in sorted(files.items()):
        if name in ("J.PRG", "M.PRG"):
            unpacked = depack_incentive(data)
            tlen, dlen, blen, slen, nrel = validate_tos_prg(name, unpacked)
            exp = expected[name]
            assert (len(unpacked), tlen, dlen, blen, slen) == exp, (
                f"{name}: got {(len(unpacked), tlen, dlen, blen, slen)}, expected {exp}"
            )
            (WORK_UNPACKED / name).write_bytes(unpacked)
            print(
                f"  unpacked/{name:8s} {len(unpacked):7d} B  "
                f"T={tlen} D={dlen} B={blen} S={slen} relocs={nrel}"
            )
        else:
            (WORK_UNPACKED / name).write_bytes(data)
            print(f"  unpacked/{name:8s} {len(data):7d} B  (copied)")

    for src in sorted(WORK_UNPACKED.iterdir()):
        if src.is_file():
            shutil.copy2(src, BUILD_GAME / src.name)
    print(f"Copied unpacked tree to {BUILD_GAME}")


if __name__ == "__main__":
    main()
