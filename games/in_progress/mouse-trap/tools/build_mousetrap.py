#!/usr/bin/env python3
"""Build Mouse Trap Enhanced: original AUTO\\MOUSE.PRG + appended patches/mt_patch.s + hooks.

    build_mousetrap.py           patched build -> work/disk_overlay/AUTO/ (MOUSE.PRG + data files)
    build_mousetrap.py --stock   rebuild the original MOUSE.PRG through the same pipeline, no patch;
                                 must be byte-identical to the file on the original floppy

Layout of the patched TEXT segment: original TEXT (32,410 B), padded to PATCH_OFF (4-aligned),
then the patch code. The patch's BSS follows the TEXT (the original has no DATA/BSS).
The patch starts with a table of `bra.w` entries (4 B each); hook N jumps to PATCH_OFF + 4*N.
Patch code reaches original code and variables as ORIG+<text offset> (ORIG = patch start - PATCH_OFF).
"""
from __future__ import annotations

import argparse
import hashlib
import os
import shutil
import struct
import subprocess
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
FLOPPY = GAME_DIR / "originals" / "Mouse Trap (1987)(Micro Value).st"
EXTRACTED = GAME_DIR / "work" / "extracted"
PATCH_SRC = GAME_DIR / "patches" / "mt_patch.s"
PATCH_OBJ = GAME_DIR / "work" / "mt_patch.tos"
OVERLAY = GAME_DIR / "work" / "disk_overlay"

ORIG_MD5 = "c49dad2590415acc84e1cd42bd5823f8"
ORIG_TEXT_LEN = 0x7E9A
PATCH_OFF = (ORIG_TEXT_LEN + 3) & ~3
# Program end must stay below the fixed buffers the game uses ($38200 title picture);
# loaded at $aa9a (Hatari, TOS 1.62, GEMDOS drive) that leaves this much for TEXT+BSS.
MAX_PROGRAM = 0x38200 - 0xAA9A - 0x100 - 0x400  # basepage + margin for other TOS loaders

DATA_FILES = ["CAKEWALK.SNG", "MCHARS.PI1", "MON1.PI1", "MON2.PI1", "MON3.PI1", "MON4.PI1",
              "MOUSE.PI1", "SCRENS1.BIN", "SOUDATA.BIN"]

# Hook sites: (text offset, kind, table index, original bytes that must be there, bytes replaced).
# The replaced span must cover whole instructions; relocations inside it are dropped.
HOOKS = [
    # Frame wait: btst.b #1,$18d.l (0839 0001 0000018d) -> jmp; the rest of the loop is unreachable.
    (0x1E6C, "jmp", 0, bytes.fromhex("083900010000018d"), 8),
]


def read_relocs(rel: bytes) -> tuple[list[int], int]:
    """GEMDOS relocation table -> (offsets, bytes consumed)."""
    (off,) = struct.unpack_from(">I", rel, 0)
    if off == 0:
        return [], 4
    out, pos = [off], 4
    while True:
        b = rel[pos]
        pos += 1
        if b == 0:
            return out, pos
        if b == 1:
            off += 254
        else:
            off += b
            out.append(off)


def encode_relocs(offs: list[int]) -> bytes:
    if not offs:
        return b"\0\0\0\0"
    offs = sorted(set(offs))
    out = bytearray(struct.pack(">I", offs[0]))
    for prev, o in zip(offs, offs[1:]):
        d = o - prev
        assert d >= 2 and d % 2 == 0, f"bad relocation delta {d} at {o:#x}"
        while d > 254:
            out.append(1)
            d -= 254
        out.append(d)
    out.append(0)
    return bytes(out)


def extract() -> Path:
    auto = EXTRACTED / "AUTO"
    prg = auto / "MOUSE.PRG"
    if not prg.exists():
        auto.mkdir(parents=True, exist_ok=True)
        env = dict(os.environ, MTOOLS_SKIP_CHECK="1")  # Atari boot sector: mtools rejects the media byte
        for name in ["MOUSE.PRG", *DATA_FILES]:
            subprocess.run(["mcopy", "-n", "-i", str(FLOPPY), f"::AUTO/{name}", str(auto / name)],
                           check=True, env=env)
    md5 = hashlib.md5(prg.read_bytes()).hexdigest()
    assert md5 == ORIG_MD5, f"{prg}: md5 {md5}, expected {ORIG_MD5}"
    return auto


def parse_prg(raw: bytes) -> tuple[bytearray, set[int]]:
    magic, tlen, dlen, blen, slen = struct.unpack_from(">HIIII", raw, 0)
    assert magic == 0x601A and tlen == ORIG_TEXT_LEN and dlen == 0 and blen == 0 and slen == 0
    text = bytearray(raw[28:28 + tlen])
    relocs, used = read_relocs(raw[28 + tlen:])
    assert 28 + tlen + used == len(raw), "trailing bytes after the relocation table"
    return text, set(relocs)


def write_prg(text: bytes, bss: int, relocs: set[int]) -> bytes:
    return struct.pack(">HIIIIIIH", 0x601A, len(text), 0, bss, 0, 0, 0, 0) + bytes(text) + encode_relocs(list(relocs))


def assemble() -> tuple[bytes, int, list[int]]:
    PATCH_OBJ.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(["vasmm68k_mot", "-Ftos", "-m68000", "-quiet", "-no-opt",
                    f"-I{PATCH_SRC.parent}", f"-DPATCH_OFF=${PATCH_OFF:x}",
                    "-o", str(PATCH_OBJ), str(PATCH_SRC)], check=True)
    raw = PATCH_OBJ.read_bytes()
    magic, tlen, dlen, blen, slen = struct.unpack_from(">HIIII", raw, 0)
    assert magic == 0x601A
    code = raw[28:28 + tlen + dlen]
    relocs, _ = read_relocs(raw[28 + tlen + dlen + slen:])
    return code, blen, relocs


def apply_hook(text: bytearray, relocs: set[int], site: int, kind: str, index: int,
               expect: bytes, span: int):
    assert text[site:site + len(expect)] == expect, \
        f"hook {site:#x}: found {text[site:site + len(expect)].hex()}, expected {expect.hex()}"
    assert span >= 6 and span % 2 == 0
    for r in [r for r in relocs if site - 3 <= r < site + span]:
        assert r >= site, f"hook {site:#x}: relocation {r:#x} straddles the hook start"
        relocs.discard(r)
    text[site:site + 2] = b"\x4e\xf9" if kind == "jmp" else b"\x4e\xb9"
    struct.pack_into(">I", text, site + 2, PATCH_OFF + 4 * index)
    relocs.add(site + 2)
    for i in range(site + 6, site + span, 2):
        text[i:i + 2] = b"\x4e\x71"  # nop


def build(stock: bool):
    auto = extract()
    orig_raw = (auto / "MOUSE.PRG").read_bytes()
    text, relocs = parse_prg(orig_raw)

    if stock:
        out = write_prg(text, 0, relocs)
        same = out == orig_raw
        print(f"stock rebuild: {len(out)} B, {len(relocs)} relocations, "
              f"{'IDENTICAL to' if same else 'DIFFERENT from'} the original MOUSE.PRG")
        raise SystemExit(0 if same else 1)

    code, bss, prelocs = assemble()
    assert code[:2] == b"\x60\x00", "patch must start with its bra.w hook table"
    full = bytearray(PATCH_OFF + len(code))
    full[:len(text)] = text
    full[PATCH_OFF:] = code
    for r in prelocs:  # patch offsets (text, BSS and ORIG-relative) -> program offsets
        (v,) = struct.unpack_from(">I", full, PATCH_OFF + r)
        struct.pack_into(">I", full, PATCH_OFF + r, (v + PATCH_OFF) & 0xFFFFFFFF)
        relocs.add(PATCH_OFF + r)
    for hook in HOOKS:
        apply_hook(full, relocs, *hook)
    size = len(full) + bss
    assert size <= MAX_PROGRAM, f"program {size:#x} B would overlap the game's fixed buffers"

    dst = OVERLAY / "AUTO"
    if OVERLAY.exists():
        shutil.rmtree(OVERLAY)
    dst.mkdir(parents=True)
    for name in DATA_FILES:
        shutil.copy2(auto / name, dst / name)
    (dst / "MOUSE.PRG").write_bytes(write_prg(full, bss, relocs))
    print(f"built {dst / 'MOUSE.PRG'}: TEXT {len(full):#x}, BSS {bss:#x}, patch {len(code)} B, "
          f"{len(HOOKS)} hooks, {len(relocs)} relocations, {MAX_PROGRAM - size} B to spare")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--stock", action="store_true", help="rebuild the original MOUSE.PRG and compare")
    build(ap.parse_args().stock)
