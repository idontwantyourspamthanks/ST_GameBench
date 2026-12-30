#!/usr/bin/env python3
"""Relocatable on-disk PRG patcher for The 3D Construction Kit v1.20.

Patches BOTH 3DKIT.PRG (E_DELTA=0x132b4) and RUNNER (E_DELTA=0x00000) cleanly
by appending the assembled payload to TEXT, updating tlen, merging relocations
via 2-pass assembly (ORG_BASE=0 vs ORG_BASE=0x100000), and null-terminating the
TOS relocation table.

Usage:
  python3 tools/kitpatch.py verify
  python3 tools/kitpatch.py build [--only span,cursor,text,fcl,dma] [--no-runner]
"""
from __future__ import annotations

import argparse
import hashlib
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
ORIG_DIR = GAME_DIR / "work" / "orig"
BUILD_DIR = GAME_DIR / "build" / "game"
PAYLOAD_SRC = GAME_DIR / "patches" / "kit_payload.s"
VASM = "vasmm68k_mot"

ALL_PATCHES = ("span", "cursor", "text", "fcl", "dma", "gizmo")

TARGETS = {
    "3DKIT.PRG": {
        "md5": "8e7b9ca7",
        "e_delta": 0x132B4,
        "is_3dkit": 1,
        "hooks": {
            "span": (0x175A0, 6, bytes.fromhex("3e390002299c")),
            "cursor": (0x1C922, 6, bytes.fromhex("4eb90002108e")),
            "cursor_flip": (0x1C828, 6, bytes.fromhex("4eb900020e62")),
            "text": (0x1B8DA, 10, bytes.fromhex("33f90001b8460001b84a")),
            "fcl": (0x19CDE, 8, bytes.fromhex("30100280000000ff")),
            "dma_play": (0x1FFDC, 8, bytes.fromhex("38014a790001ff36")),
            "dma_stop": (0x1FFAE, 12, bytes.fromhex("08b80005fa1308b80005fa07")),
            "dma_dis": (0x20162, 6, bytes.fromhex("50f90001ff36")),
            "gizmo_render": (0x14A14, 6, bytes.fromhex("4eb900016b6e")),
            "gizmo_vp_click": (0x0568A, 8, bytes.fromhex("13fc00030000bae6")),
            "gizmo_ed_poll": (0x057DA, 6, bytes.fromhex("4eb90002155c")),
            "gizmo_sel_click": (0x0662A, 8, bytes.fromhex("13fc000300021686")),
            "gizmo_sel_poll": (0x06BA2, 6, bytes.fromhex("4eb90002155c")),
            "gizmo_main_click": (0x05124, 10, bytes.fromhex("33f90002168e000226ca")),
            "gizmo_main_poll": (0x00242, 6, bytes.fromhex("4eb90002155c")),
        },
    },
    "RUNNER": {
        "md5": "97958b57",
        "e_delta": 0x00000,
        "is_3dkit": 0,
        "hooks": {
            "span": (0x042EC, 6, bytes.fromhex("3e390000f6e8")),
            "cursor": (0x0966E, 6, bytes.fromhex("4eb90000ddda")),
            "cursor_flip": (0x09574, 6, bytes.fromhex("4eb90000dbae")),
            "text": (0x08626, 10, bytes.fromhex("33f90000859200008596")),
            "fcl": (0x06A2A, 8, bytes.fromhex("30100280000000ff")),
            "dma_play": (0x0CD28, 8, bytes.fromhex("38014a790000cc82")),
            "dma_stop": (0x0CCFA, 12, bytes.fromhex("08b80005fa1308b80005fa07")),
            "dma_dis": (0x0CEAE, 6, bytes.fromhex("50f90000cc82")),
        },
    },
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
    out.append(0)  # proper TOS terminator
    return bytes(out)


def assemble_payload(payload_off: int, cfg: dict, enabled: set[str]) -> tuple[bytes, list[int], dict[str, int]]:
    with tempfile.TemporaryDirectory(prefix="kitasm-") as td:
        b0 = Path(td) / "p0.bin"
        b1 = Path(td) / "p1.bin"
        common_defs = [
            f"-DPAYLOAD_OFF={payload_off}",
            f"-DE_DELTA={cfg['e_delta']}",
            f"-DIS_3DKIT={cfg['is_3dkit']}",
            f"-DOPT_SPAN={1 if 'span' in enabled else 0}",
            f"-DOPT_CURSOR={1 if 'cursor' in enabled else 0}",
            f"-DOPT_TEXT={1 if 'text' in enabled else 0}",
            f"-DOPT_FCL={1 if 'fcl' in enabled else 0}",
            f"-DOPT_DMA={1 if 'dma' in enabled else 0}",
            f"-DOPT_GIZMO={1 if 'gizmo' in enabled else 0}",
        ]
        for out_path, base in ((b0, 0), (b1, 0x100000)):
            cmd = [VASM, "-Fbin", "-m68000", "-no-opt", "-quiet", "-I", str(PAYLOAD_SRC.parent),
                   f"-DORG_BASE={base}", *common_defs,
                   "-o", str(out_path), str(PAYLOAD_SRC)]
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

        # Auto-discover all relocation longwords (68000 longwords are word-aligned)
        relocs: list[int] = []
        i = 0
        while i + 2 <= len(d0):
            if d0[i : i + 2] != d1[i : i + 2]:
                assert i + 4 <= len(d0), f"diff near EOF at {i:#x}"
                v0 = struct.unpack_from(">I", d0, i)[0]
                v1 = struct.unpack_from(">I", d1, i)[0]
                if v1 - v0 != 0x100000:
                    raise RuntimeError(
                        f"Non-longword reloc diff at payload+{i:#x}: v0={v0:#010x} v1={v1:#010x} (diff={v1-v0:#x})"
                    )
                relocs.append(payload_off + i)
                i += 4
            else:
                i += 2

        (
            magic, e_span, e_cur, e_cur_flip, e_text, e_fcl,
            e_dma_play, e_dma_stop, e_dma_dis,
            e_gz_render, e_gz_click, e_gz_poll, e_gz_sel_click, e_gz_main_click,
        ) = struct.unpack_from(">14I", d0, 0)
        assert magic == 0x33444B50, f"bad payload magic {magic:#010x}"
        entries = {
            "span": e_span,
            "cursor": e_cur,
            "cursor_flip": e_cur_flip,
            "text": e_text,
            "fcl": e_fcl,
            "dma_play": e_dma_play,
            "dma_stop": e_dma_stop,
            "dma_dis": e_dma_dis,
            "gizmo_render": e_gz_render,
            "gizmo_vp_click": e_gz_click,
            "gizmo_ed_poll": e_gz_poll,
            "gizmo_sel_click": e_gz_sel_click,
            "gizmo_sel_poll": e_gz_poll,
            "gizmo_main_click": e_gz_main_click,
            "gizmo_main_poll": e_gz_poll,
        }
        return d0, relocs, entries


def patch_prg(name: str, cfg: dict, enabled: set[str]) -> bytes:
    raw = (ORIG_DIR / name).read_bytes()
    magic, tlen, dlen, blen, slen, res1, prgflags, absflag = struct.unpack_from(">HIIIIIIH", raw, 0)
    assert magic == 0x601A and dlen == 0 and blen == 0 and slen == 0, f"unexpected header in {name}"

    text = bytearray(raw[28 : 28 + tlen])
    old_relocs = parse_relocs(raw, tlen, dlen, slen)

    for hname, (off, length, expected) in cfg["hooks"].items():
        actual = bytes(text[off : off + length])
        assert actual == expected, f"{name} hook {hname} mismatch at +{off:#x}: {actual.hex()} != {expected.hex()}"

    pad = (4 - (tlen & 3)) & 3
    payload_off = tlen + pad
    payload_bytes, pay_relocs, entries = assemble_payload(payload_off, cfg, enabled)

    # Expand patch names -> concrete hook site keys
    hook_plan: list[tuple[str, str]] = []  # (hook_key, opcode 'jmp'|'jsr')
    if "span" in enabled:
        hook_plan.append(("span", "jmp"))
    if "cursor" in enabled:
        hook_plan.append(("cursor", "jmp"))
        hook_plan.append(("cursor_flip", "jsr"))
    elif "dma" in enabled:
        hook_plan.append(("cursor", "jmp"))  # dma_only VBL poll
    if "text" in enabled:
        hook_plan.append(("text", "jmp"))
    if "fcl" in enabled:
        hook_plan.append(("fcl", "jmp"))
    if "dma" in enabled:
        hook_plan.append(("dma_play", "jmp"))
        hook_plan.append(("dma_stop", "jsr"))
        hook_plan.append(("dma_dis", "jmp"))
    if "gizmo" in enabled and cfg["is_3dkit"] == 1:
        hook_plan.append(("gizmo_render", "jsr"))
        hook_plan.append(("gizmo_vp_click", "jmp"))
        hook_plan.append(("gizmo_ed_poll", "jsr"))
        hook_plan.append(("gizmo_sel_click", "jmp"))
        hook_plan.append(("gizmo_sel_poll", "jsr"))
        hook_plan.append(("gizmo_main_click", "jmp"))
        hook_plan.append(("gizmo_main_poll", "jsr"))

    new_relocs: list[int] = []
    overwritten: set[int] = set()
    for hk, kind in hook_plan:
        off, length, _ = cfg["hooks"][hk]
        entry = entries[hk]
        assert entry != 0, f"{name}: missing entry for {hk}"
        op = b"\x4e\xf9" if kind == "jmp" else b"\x4e\xb9"
        nops = (length - 6) // 2
        assert (length - 6) % 2 == 0 and nops >= 0
        text[off : off + length] = op + struct.pack(">I", entry) + (b"\x4e\x71" * nops)
        for x in range(off - 3, off + length):
            overwritten.add(x)
        new_relocs.append(off + 2)

    kept_relocs = [r for r in old_relocs if r not in overwritten]
    merged_relocs = kept_relocs + new_relocs + pay_relocs
    enc_relocs = encode_relocs(merged_relocs)

    new_text = bytes(text) + (b"\x00" * pad) + payload_bytes
    new_hdr = struct.pack(">HIIIIIIH", magic, len(new_text), 0, 0, 0, res1, prgflags, absflag)
    return new_hdr + new_text + enc_relocs


def cmd_verify() -> int:
    ok = True
    for name, cfg in TARGETS.items():
        path = ORIG_DIR / name
        raw = path.read_bytes()
        h = md5_hex(raw)
        if not h.startswith(cfg["md5"]):
            print(f"FAIL {name}: md5 {h} != {cfg['md5']}*")
            ok = False
            continue
        tlen = struct.unpack_from(">I", raw, 2)[0]
        text = raw[28 : 28 + tlen]
        for hname, (off, length, expected) in cfg["hooks"].items():
            actual = text[off : off + length]
            if actual != expected:
                print(f"FAIL {name} {hname} @{off:#x}: {actual.hex()} != {expected.hex()}")
                ok = False
        print(f"OK   {name}: md5={h[:8]} tlen={tlen:#x} ({len(cfg['hooks'])} hooks verified)")
    return 0 if ok else 1


def cmd_build(enabled: set[str], patch_runner: bool) -> int:
    if BUILD_DIR.exists():
        shutil.rmtree(BUILD_DIR)
    shutil.copytree(ORIG_DIR, BUILD_DIR)

    targets = ["3DKIT.PRG"] + (["RUNNER"] if patch_runner else [])
    for name in targets:
        out = patch_prg(name, TARGETS[name], enabled)
        (BUILD_DIR / name).write_bytes(out)
        old_sz = (ORIG_DIR / name).stat().st_size
        print(f"BUILT {name:10s}: {old_sz:6d} -> {len(out):6d} B (+{len(out)-old_sz:5d}) patches={sorted(enabled)}")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("verify")
    bp = sub.add_parser("build")
    bp.add_argument("--only", default=",".join(ALL_PATCHES), help="comma-separated subset of " + ",".join(ALL_PATCHES))
    bp.add_argument("--no-runner", action="store_true")
    args = ap.parse_args()

    if args.cmd == "verify":
        return cmd_verify()
    enabled = {p.strip() for p in args.only.split(",") if p.strip()}
    unknown = enabled - set(ALL_PATCHES)
    if unknown:
        print(f"ERROR: unknown patches {sorted(unknown)}", file=sys.stderr)
        return 1
    return cmd_build(enabled, not args.no_runner)


if __name__ == "__main__":
    raise SystemExit(main())
