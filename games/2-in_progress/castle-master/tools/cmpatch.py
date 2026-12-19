#!/usr/bin/env python3
"""Relocatable on-disk PRG patcher for Castle Master (M3) M.PRG.

Appends the assembled payload to TEXT, updates tlen AND the screen-buffer
allocation longword at TEXT+$001f0 so physbase stays cleanly above the payload,
merges payload + hook relocations via 2-pass assembly (ORG_BASE=0 vs $100000),
and writes a NUL-terminated TOS relocation table to build/game/M.PRG.

Usage:
  python3 tools/cmpatch.py build [--only spirit,zsort,...] [--skip a,b]
  python3 tools/cmpatch.py info
"""
from __future__ import annotations

import argparse
import hashlib
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
UNPACKED_M = GAME_DIR / "work" / "unpacked" / "M.PRG"
BUILD_M = GAME_DIR / "build" / "game" / "M.PRG"
PAYLOAD_SRC = GAME_DIR / "patches" / "cm_payload.s"
VASM = "/usr/local/bin/vasmm68k_mot"

ALL_PATCHES = ("spirit", "zsort", "span", "sky", "horizon", "objlut", "copy", "fal_ym", "fal_vid", "pace")

# Hook sites: (text_offset, total_bytes, expected_orig_bytes)
HOOKS: dict[str, tuple[int, int, bytes]] = {
    "init":    (0x2666C, 6,  bytes.fromhex("4eb900026322")),
    "spirit":  (0x01384, 12, bytes.fromhex("303900026c60b07900000f54")),
    "zsort":   (0x29B1E, 6,  bytes.fromhex("383900027144")),
    "span":    (0x0031E, 6,  bytes.fromhex("3e3900027008")),
    "sky":     (0x034A8, 6,  bytes.fromhex("323900026bba")),
    "horizon": (0x04CE8, 8,  bytes.fromhex("33fc001500007a68")),
    "objlut":  (0x2D638, 6,  bytes.fromhex("207900026c2c")),
    "copy":    (0x005DC, 6,  bytes.fromhex("4eb900001a96")),
    "fal_ym":  (0x0C492, 14, bytes.fromhex("203b104801c80000303b10440188")),
    "fal_res": (0x0024C, 8,  bytes.fromhex("13fc000000ff8260")),
    "fal_pal":   (0x2E6E6, 6,  bytes.fromhex("2218e28922c1")),
    "pace":      (0x26A4A, 6,  bytes.fromhex("4eb90002f022")),
    "pace_walk": (0x2B716, 10, bytes.fromhex("33f900026b8200026d42")),
    "pace_turn": (0x2B7DA, 6,  bytes.fromhex("323900026b9c")),
}


def md5_hex(data: bytes) -> str:
    return hashlib.md5(data).hexdigest()


def parse_relocs(prg: bytes, tlen: int, dlen: int, slen: int) -> list[int]:
    off = 28 + tlen + dlen + slen
    rtab = prg[off:]
    if len(rtab) < 4:
        return []
    first = struct.unpack_from(">I", rtab, 0)[0]
    if first == 0:
        return []
    relocs = [first]
    pos = first
    i = 4
    while i < len(rtab):
        b = rtab[i]
        i += 1
        if b == 0:
            break
        if b == 1:
            pos += 254
        else:
            pos += b
            relocs.append(pos)
    return relocs


def encode_relocs(relocs: list[int]) -> bytes:
    if not relocs:
        return b"\x00\x00\x00\x00"
    uniq = sorted(set(relocs))
    out = bytearray(struct.pack(">I", uniq[0]))
    prev = uniq[0]
    for cur in uniq[1:]:
        diff = cur - prev
        assert diff > 0 and (diff & 1) == 0, f"bad reloc delta {diff} ({prev:#x}->{cur:#x})"
        while diff > 254:
            out.append(1)
            diff -= 254
        out.append(diff)
        prev = cur
    out.append(0)
    return bytes(out)


def validate_tos_prg(data: bytes) -> tuple[int, int, int, int, int]:
    assert data[:2] == b"\x60\x1a", "bad PRG magic"
    tlen, dlen, blen, slen = struct.unpack_from(">IIII", data, 2)
    reloc_off = 28 + tlen + dlen + slen
    rtab = data[reloc_off:]
    first = struct.unpack_from(">I", rtab, 0)[0]
    if first == 0:
        return tlen, dlen, blen, slen, 0
    pos = first
    cnt = 1
    assert pos + 4 <= tlen + dlen
    i = 4
    while i < len(rtab):
        b = rtab[i]
        i += 1
        if b == 0:
            return tlen, dlen, blen, slen, cnt
        if b == 1:
            pos += 254
        else:
            pos += b
            assert pos + 4 <= tlen + dlen, f"reloc {pos:#x} >= {tlen+dlen:#x}"
            cnt += 1
    raise ValueError("relocation table not NUL-terminated")


def assemble_payload(payload_off: int, enabled: set[str]) -> tuple[bytes, list[int], dict[str, int]]:
    with tempfile.TemporaryDirectory(prefix="cmasm-") as td:
        b0 = Path(td) / "p0.bin"
        b1 = Path(td) / "p1.bin"
        common = [
            f"-DPAYLOAD_OFF={payload_off}",
            *(f"-DOPT_{p.upper()}={1 if p in enabled else 0}" for p in ALL_PATCHES),
        ]
        for out_path, base in ((b0, 0), (b1, 0x100000)):
            cmd = [
                VASM, "-Fbin", "-m68000", "-no-opt", "-quiet",
                f"-DORG_BASE={base}", *common,
                "-o", str(out_path), str(PAYLOAD_SRC),
            ]
            r = subprocess.run(cmd, capture_output=True, text=True)
            if r.returncode != 0:
                print(r.stdout, file=sys.stderr)
                print(r.stderr, file=sys.stderr)
                raise RuntimeError(f"vasm failed for ORG_BASE={base:#x}")
        d0 = b0.read_bytes()
        d1 = b1.read_bytes()
        assert len(d0) == len(d1), f"payload size mismatch: {len(d0)} vs {len(d1)}"
        if len(d0) & 1:
            d0 += b"\x00"
            d1 += b"\x00"

        relocs: list[int] = []
        i = 0
        while i + 2 <= len(d0):
            if d0[i : i + 2] != d1[i : i + 2]:
                assert i + 4 <= len(d0), f"diff near EOF at {i:#x}"
                v0 = struct.unpack_from(">I", d0, i)[0]
                v1 = struct.unpack_from(">I", d1, i)[0]
                if v1 - v0 != 0x100000:
                    raise RuntimeError(
                        f"Non-longword reloc diff at payload+{i:#x}: "
                        f"v0={v0:#010x} v1={v1:#010x} diff={v1-v0:#x}"
                    )
                relocs.append(payload_off + i)
                i += 4
            else:
                i += 2

        fields = struct.unpack_from(">18I", d0, 0)
        magic = fields[0]
        assert magic == 0x434D5031, f"bad payload magic {magic:#x}"
        entries = {
            "init": fields[1],
            "spirit": fields[2],
            "zsort": fields[3],
            "span": fields[4],
            "sky": fields[5],
            "horizon": fields[6],
            "objlut": fields[7],
            "copy": fields[8],
            "fal_ym": fields[9],
            "cm_is_ste": fields[10],
            "fal_res": fields[11],
            "fal_pal": fields[12],
            "pace": fields[13],
            "cm_is_falcon": fields[14],
            "cm_tick_vbls": fields[15],
            "pace_walk": fields[16],
            "pace_turn": fields[17],
        }
        return d0, relocs, entries


def build(enabled: set[str]) -> None:
    raw = UNPACKED_M.read_bytes()
    tlen, dlen, blen, slen = struct.unpack_from(">IIII", raw, 2)
    assert dlen == 0 and blen == 0 and slen == 0, f"unexpected sections D={dlen} B={blen} S={slen}"
    text = bytearray(raw[28 : 28 + tlen])
    relocs = set(parse_relocs(raw, tlen, dlen, slen))

    # Sanity-check screen allocation longword at TEXT+$001f0
    scr_alloc = struct.unpack_from(">I", text, 0x1F0)[0]
    assert scr_alloc == tlen, f"TEXT+$1f0={scr_alloc:#x} != tlen={tlen:#x}"

    payload_off = tlen
    payload, pay_relocs, entries = assemble_payload(payload_off, enabled)
    new_tlen = tlen + len(payload)

    # Move physical screen base past the appended payload
    struct.pack_into(">I", text, 0x1F0, new_tlen)
    # Note: $001f0 is NOT relocated (it's a TEXT offset? Wait: check!)
    # If $001f0 IS in relocs, keep it; if not, leave it alone.

    def patch_hook(name: str, opcode: bytes, target: int) -> None:
        off, total_len, expected = HOOKS[name]
        actual = bytes(text[off : off + total_len])
        assert actual == expected, (
            f"hook {name} mismatch at TEXT+{off:#x}: got {actual.hex()}, expected {expected.hex()}"
        )
        # Drop any original relocs inside the overwritten window
        for r in [r for r in relocs if off <= r < off + total_len]:
            relocs.discard(r)
        patch = opcode + struct.pack(">I", target)
        assert len(patch) <= total_len
        patch += b"\x4e\x71" * ((total_len - len(patch)) // 2)
        assert len(patch) == total_len
        text[off : off + total_len] = patch
        relocs.add(off + 2)

    patch_hook("init", b"\x4e\xb9", entries["init"])
    for name in ALL_PATCHES:
        if name not in enabled:
            continue
        if name == "fal_vid":
            assert entries["fal_res"] != 0 and entries["fal_pal"] != 0
            patch_hook("fal_res", b"\x4e\xb9", entries["fal_res"])
            patch_hook("fal_pal", b"\x4e\xb9", entries["fal_pal"])
        elif name == "pace":
            assert entries["pace"] != 0 and entries["pace_walk"] != 0 and entries["pace_turn"] != 0
            patch_hook("pace", b"\x4e\xb9", entries["pace"])
            patch_hook("pace_walk", b"\x4e\xb9", entries["pace_walk"])
            patch_hook("pace_turn", b"\x4e\xb9", entries["pace_turn"])
        else:
            assert entries[name] != 0, f"missing entry for {name}"
            patch_hook(name, b"\x4e\xf9", entries[name])

    relocs.update(pay_relocs)
    new_hdr = bytearray(raw[:28])
    struct.pack_into(">I", new_hdr, 2, new_tlen)
    out = bytes(new_hdr) + bytes(text) + payload + encode_relocs(list(relocs))
    vt, vd, vb, vs, nr = validate_tos_prg(out)

    BUILD_M.parent.mkdir(parents=True, exist_ok=True)
    BUILD_M.write_bytes(out)
    print(
        f"Patched M.PRG ({','.join(sorted(enabled)) or 'init-only'}): "
        f"{len(raw)} -> {len(out)} B (+{len(payload)} B payload, "
        f"new_tlen=${vt:x}, relocs={nr}, cm_is_ste=TEXT+${entries['cm_is_ste']:x}, "
        f"cm_is_falcon=TEXT+${entries['cm_is_falcon']:x}, cm_tick_vbls=TEXT+${entries['cm_tick_vbls']:x})"
    )


def main() -> None:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    bp = sub.add_parser("build")
    bp.add_argument("--only", default="")
    bp.add_argument("--skip", default="")
    sub.add_parser("info")
    args = ap.parse_args()

    if args.cmd == "info":
        raw = UNPACKED_M.read_bytes()
        tlen, dlen, blen, slen, nr = validate_tos_prg(raw)
        print(f"unpacked M.PRG: {len(raw)} B md5={md5_hex(raw)} T=${tlen:x} relocs={nr}")
        print(f"  TEXT+$1f0 screen base = ${struct.unpack_from('>I', raw, 28+0x1f0)[0]:x}")
        print(f"  TEXT+$1f0 relocated?  = {0x1f0 in set(parse_relocs(raw, tlen, dlen, slen))}")
        return

    enabled = set(ALL_PATCHES)
    if args.only:
        enabled = {x.strip() for x in args.only.split(",") if x.strip()}
    if args.skip:
        enabled -= {x.strip() for x in args.skip.split(",") if x.strip()}
    unknown = enabled - set(ALL_PATCHES)
    if unknown:
        raise ValueError(f"Unknown patches: {unknown}")
    build(enabled)


if __name__ == "__main__":
    main()
