#!/usr/bin/env python3
"""Patch tool for Austerlitz (Atari ST, MEDWAY.PRG) — Speedup v2.

Verifies original bytes in work/files/MEDWAY.PRG, assembles patches/austerlitz_fast.s
with vasmm68k_mot, writes in-place 16-bit fast-paths for lmul/sdiv/ldiv/2f0e6,
hooks sub_013068 + VDI + rasterizer directly (zero jump table), updates the TOS $601a
relocation table, and writes build/MEDWAY.PRG.

Usage:
    python3 games/in_progress/austerlitz/tools/austerlitz_patch.py verify
    python3 games/in_progress/austerlitz/tools/austerlitz_patch.py build [--no-raster] [--no-13068]
"""
from __future__ import annotations

import argparse
import hashlib
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
SRC_PRG = GAME_DIR / "work" / "files" / "AUSTER.PRG"
ASM_SRC = GAME_DIR / "patches" / "austerlitz_fast.s"
BUILD_DIR = GAME_DIR / "build"
OUT_PRG = BUILD_DIR / "AUSTER.PRG"
PAYLOAD_BIN = BUILD_DIR / "payload.bin"
PAYLOAD_LST = BUILD_DIR / "payload.lst"

ORIG_TEXT_LEN = 0x5CD96

# Direct jmp hooks: (name, text_offset, expected_hex, overwrite_len, target_symbol, group)
JMP_SITES = [
    ("fast_2f326",        0x1CDB0, "4e560000202e0008", 6, "fast_2f326",        "math"),
    ("fast_36f2c",        0x249B6, "4e56fffc202e0008", 6, "fast_36f2c",        "math"),
    ("fast_2b6e8",        0x19172, "4e56000020390005", 6, "fast_2b6e8",        "math"),
    ("fast_13068_enter",  0x00BC2, "0cae00000004ffdc", 8, "fast_13068_enter",  "13068"),
    ("fast_13068_next",   0x00F6E, "52aeffd86000fc60", 8, "fast_13068_next",   "13068"),
    ("hook_vswr_mode",    0x2EA2A, "41f90002ed36316f", 6, "hook_vswr_mode",    "raster"),
    ("hook_vsl_type",     0x2EAA2, "41f90002ed36316f", 6, "hook_vsl_type",     "raster"),
    ("hook_vsf_interior", 0x2EBB6, "41f90002ed36316f", 6, "hook_vsf_interior", "raster"),
    ("fast_plot",         0x2B164, "4e560000202e0008", 6, "fast_plot",         "raster"),
    ("fast_line",         0x2AC7A, "4e56000030390005", 6, "fast_line",         "raster"),
    ("fast_tri",          0x2ACEE, "4e56fff430390005", 6, "fast_tri",          "raster"),
    ("fast_quad",         0x2ADA2, "4e56fff030390005", 6, "fast_quad",         "raster"),
    ("hook_36a42",        0x244CC, "4e56ffe0700023c0", 6, "hook_36a42",        "cache"),
    ("hook_36b80",        0x2460A, "4eb90002ad704fef", 6, "hook_36b80",        "cache"),
    ("hook_36c3c",        0x246C6, "4eb90002afaa4e5e", 6, "hook_36c3c",        "cache"),
    ("hook_36788",        0x24212, "4e56ffd0486effd0", 8, "hook_36788",        "cache"),
    ("hook_361cc",        0x23C56, "4e56fff82f2e000c", 8, "hook_361cc",        "cache"),
    ("hook_362ae",        0x23D38, "202e0008223c0000", 10, "hook_362ae",       "cache"),
    ("hook_362f6",        0x23D80, "2f2e000c2f2e0008", 8, "hook_362f6",        "ui"),
    ("hook_3ce4e",        0x2A8D8, "4eb90002e8ea",     6, "hook_3ce4e",        "ui"),
]

# In-place fast-path sites verified before patching
INPLACE_SITES = [
    ("inplace_lmul",   0x2E2BA, "2042224324002601"),
    ("inplace_sdiv",   0x2E1F6, "4a806a00001e4480"),
    ("inplace_ldiv",   0x2E228, "2f02484134016600"),
    ("inplace_2f0e6",  0x1CB70, "4e560000202e0008"),
]


def decode_relocs(reloc_bytes: bytes) -> list[int]:
    if len(reloc_bytes) < 4:
        return []
    first = struct.unpack_from(">I", reloc_bytes, 0)[0]
    if first == 0:
        return []
    offs = [first]
    cur = first
    for b in reloc_bytes[4:]:
        if b == 0:
            break
        if b == 1:
            cur += 254
        else:
            cur += b
            offs.append(cur)
    return offs


def encode_relocs(offs: list[int]) -> bytes:
    if not offs:
        return b"\x00\x00\x00\x00"
    offs = sorted(set(offs))
    out = bytearray(struct.pack(">I", offs[0]))
    cur = offs[0]
    for o in offs[1:]:
        diff = o - cur
        while diff > 254:
            out.append(1)
            cur += 254
            diff = o - cur
        out.append(diff)
        cur = o
    out.append(0)
    return bytes(out)


def parse_vasm_symbols(lst_path: Path) -> dict[str, int]:
    syms: dict[str, int] = {}
    for line in lst_path.read_text().splitlines():
        m = re.match(r"^([0-9A-Fa-f]{8})\s+([A-Za-z_][A-Za-z0-9_]*)\s*$", line)
        if m:
            syms[m.group(2)] = int(m.group(1), 16)
    return syms


def verify_source() -> tuple[bytes, bytes, list[int]]:
    if not SRC_PRG.exists():
        raise FileNotFoundError(f"Missing {SRC_PRG}")
    data = SRC_PRG.read_bytes()
    magic, tlen, dlen, blen, slen, res1, flags, reloc_flag = struct.unpack_from(">HIIIIIIH", data, 0)
    if magic != 0x601A or tlen != ORIG_TEXT_LEN or dlen != 0 or blen != 0 or reloc_flag != 0:
        raise ValueError(f"Unexpected PRG header: magic={magic:#x} tlen={tlen:#x} dlen={dlen} blen={blen}")
    text = data[28 : 28 + tlen]
    for name, off, exp_hex, _, _, _ in JMP_SITES:
        exp = bytes.fromhex(exp_hex)
        got = text[off : off + len(exp)]
        if got != exp:
            raise ValueError(f"Mismatch at {name} (0x{off:05x}): expected {exp.hex()}, got {got.hex()}")
    for name, off, exp_hex in INPLACE_SITES:
        exp = bytes.fromhex(exp_hex)
        got = text[off : off + len(exp)]
        if got != exp:
            raise ValueError(f"Mismatch at {name} (0x{off:05x}): expected {exp.hex()}, got {got.hex()}")
    relocs = decode_relocs(data[28 + tlen :])
    return data, text, relocs


def build_inplace_stubs(syms: dict[str, int]) -> list[tuple[int, bytes, list[int]]]:
    """Return [(text_off, stub_bytes, [reloc_offsets])] for in-place math & 2f0e6."""
    stubs = []

    # 1. inplace_lmul at 0x2E2BA (24 bytes, max 32):
    # movea.l d0,a0; or.l d1,d0; swap d0; tst.w d0; bne.s +6; move.l a0,d0; mulu.w d1,d0; rts;
    # move.l a0,d0; jmp fast_lmul_slow.l
    lmul_slow = ORIG_TEXT_LEN + syms["fast_lmul_slow"]
    b_lmul = bytes.fromhex("2040808148404a4066062008c0c14e7520084ef9") + struct.pack(">I", lmul_slow)
    assert len(b_lmul) == 24
    stubs.append((0x2E2BA, b_lmul, [0x2E2BA + 20]))

    # 2. inplace_sdiv at 0x2E1F6 (44 bytes, max 50):
    # movea.l d0,a0; movea.l d1,a1; ext.l d0; cmpa.l d0,a0; bne.s .slow;
    # ext.l d1; cmpa.l d1,a1; bne.s .slow; tst.w d1; beq.s .slow;
    # divs.w d1,d0; bvs.s .slow; move.l d0,d1; swap d1; ext.l d1; ext.l d0; rts;
    # .slow: move.l a0,d0; move.l a1,d1; jmp fast_sdiv_slow.l
    sdiv_slow = ORIG_TEXT_LEN + syms["fast_sdiv_slow"]
    # Offsets: 0:2040 2:2241 4:48c0 6:b0c0 8:6618(+24->34) 10:48c1 12:b2c1 14:6612(+18->34)
    # 16:4a41 18:670e(+14->34) 20:81c1 22:690a(+10->34) 24:2200 26:4841 28:48c1 30:48c0 32:4e75
    # 34:2008 36:2209 38:4ef9 <4B>
    b_sdiv = bytes.fromhex(
        "2040224148c0b0c0661848c1b2c166124a41670e81c1690a2200484148c148c04e75200822094ef9"
    ) + struct.pack(">I", sdiv_slow)
    assert len(b_sdiv) == 44
    stubs.append((0x2E1F6, b_sdiv, [0x2E1F6 + 40]))

    # 3. inplace_ldiv at 0x2E228 (32 bytes, max 146):
    # movea.l d0,a0; or.l d1,d0; swap d0; tst.w d0; bne.s +14;
    # move.l a0,d0; divu.w d1,d0; moveq #0,d1; swap d0; move.w d0,d1; clr.w d0; swap d0; rts;
    # move.l a0,d0; jmp fast_ldiv_slow.l
    ldiv_slow = ORIG_TEXT_LEN + syms["fast_ldiv_slow"]
    b_ldiv = bytes.fromhex("2040808148404a406610200880c1720048403200424048404e7520084ef9") + struct.pack(">I", ldiv_slow)
    assert len(b_ldiv) == 34
    stubs.append((0x2E228, b_ldiv, [0x2E228 + 30]))

    # 4. inplace_2f0e6 at 0x1CB70 (42 bytes, max 52):
    # move.l 4(sp),d0; cmpi.l #1,d0; ble.s +24; cmpi.l #$50,d0; bge.s +16;
    # move.l 8(sp),d0; bmi.s +10; cmpi.l #$81,d0; bge.s +2; moveq #1,d0; rts; moveq #0,d0; rts
    b_2f0e6 = bytes.fromhex(
        "202f00040c80000000016f180c80000000506c10202f00086b0a0c80000000816c0270014e7570004e75"
    )
    assert len(b_2f0e6) == 42
    stubs.append((0x1CB70, b_2f0e6, []))

    return stubs


def cmd_verify() -> int:
    data, text, relocs = verify_source()
    md5 = hashlib.md5(data).hexdigest()
    n = len(JMP_SITES) + len(INPLACE_SITES)
    print(f"OK: {SRC_PRG} (size={len(data)}, md5={md5}, text={len(text):#x}, relocs={len(relocs)}, all {n} sites match)")
    return 0


def cmd_build(no_raster: bool = False, no_13068: bool = False, no_cache: bool = False, no_ui: bool = False) -> int:
    data, text_orig, relocs = verify_source()
    BUILD_DIR.mkdir(parents=True, exist_ok=True)

    subprocess.run(
        ["vasmm68k_mot", "-m68000", "-spaces", "-Fbin", "-I", str(ASM_SRC.parent), "-L", str(PAYLOAD_LST), "-o", str(PAYLOAD_BIN), str(ASM_SRC)],
        check=True,
    )
    syms = parse_vasm_symbols(PAYLOAD_LST)
    payload = PAYLOAD_BIN.read_bytes()
    if len(payload) & 1:
        payload += b"\x00"

    text = bytearray(text_orig)
    reloc_set = set(relocs)
    applied = 0

    for off, stub, new_rels in build_inplace_stubs(syms):
        for r in range(off, off + len(stub)):
            reloc_set.discard(r)
        text[off : off + len(stub)] = stub
        reloc_set.update(new_rels)
        applied += 1

    for name, off, _, ow_len, sym_name, group in JMP_SITES:
        if no_raster and group == "raster":
            continue
        if no_13068 and group == "13068":
            continue
        if no_cache and group == "cache":
            continue
        if no_ui and group == "ui":
            continue
        target = ORIG_TEXT_LEN + syms[sym_name]
        for r in range(off, off + ow_len):
            reloc_set.discard(r)
        patch = struct.pack(">HI", 0x4EF9, target)
        if ow_len > 6:
            patch += b"\x4e\x71" * ((ow_len - 6) // 2)
        text[off : off + ow_len] = patch
        reloc_set.add(off + 2)
        applied += 1

    new_text = bytes(text) + payload
    new_reloc = encode_relocs(sorted(reloc_set))
    bss_len = (0 if no_cache else 32256) + (0 if no_ui else 32000)
    new_hdr = struct.pack(">HIIIIIIH", 0x601A, len(new_text), 0, bss_len, 0, 0, 0, 0)
    OUT_PRG.write_bytes(new_hdr + new_text + new_reloc)

    for f in (GAME_DIR / "work" / "files").iterdir():
        if f.is_file() and f.name not in ("MEDWAY.PRG", "AUSTLITZ.PRG", "AUSTLTZ.PRG", "AUSTER.PRG", "ZIPPY.PRG"):
            dst = BUILD_DIR / f.name
            if not dst.exists():
                shutil.copy2(f, dst)

    print(f"Built {OUT_PRG} [v2]: {applied} sites patched, payload={len(payload)} bytes, total={OUT_PRG.stat().st_size} bytes")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("verify")
    b = sub.add_parser("build")
    b.add_argument("--no-raster", action="store_true")
    b.add_argument("--no-13068", action="store_true")
    b.add_argument("--no-cache", action="store_true")
    b.add_argument("--no-ui", action="store_true")
    args = ap.parse_args()
    if args.cmd == "verify":
        return cmd_verify()
    return cmd_build(no_raster=args.no_raster, no_13068=args.no_13068, no_cache=args.no_cache, no_ui=args.no_ui)


if __name__ == "__main__":
    sys.exit(main())
