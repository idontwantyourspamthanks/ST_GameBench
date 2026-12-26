#!/usr/bin/env python3
"""Build Super Hang-On 2 MB+ Arcade Edition (v2.0) into build/game_2mb/.

Does NOT touch 1 MB v1.1 (build/game/, tools/shopatch.py, tools/package.sh).
"""
from __future__ import annotations

import hashlib
import shutil
import struct
import subprocess
import sys
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
ORIG_ST = GAME_DIR / "originals" / "Super Hang-On (1988)(Sega).st"
ARC_DIR = GAME_DIR / "build" / "arcade_assets"
BUILD_DIR = GAME_DIR / "build" / "game_2mb"
FILES_DIR = BUILD_DIR / "FILES"
COURSES_DIR = BUILD_DIR / "COURSES"
RUNME_S = GAME_DIR / "patches" / "runme.s"
EDITOR_S = GAME_DIR / "patches" / "editor.s"
BUILD_ARC = GAME_DIR / "tools" / "build_arcade_assets.py"
SHOCOURSE = GAME_DIR / "tools" / "shocourse.py"

EXPECTED_SIZE = 819200
EXPECTED_MD5 = "cd1f86e9dd61a848492a971130ef0307"
GAME_BASE = 0x000900
GAME_OFF = 0x1C400
GAME_LEN = 285184
PRELOAD_STRUCT = 0x008F82


def extract_sides(st: bytes) -> tuple[bytes, bytes]:
    if len(st) != EXPECTED_SIZE:
        raise RuntimeError(f"Unexpected .st size {len(st)} (expected {EXPECTED_SIZE})")
    md5 = hashlib.md5(st).hexdigest()
    if md5 != EXPECTED_MD5:
        raise RuntimeError(f"Unexpected .st MD5 {md5} (expected {EXPECTED_MD5})")
    side0 = b"".join(st[t * 10240 : t * 10240 + 5120] for t in range(80))
    side1 = b"".join(st[t * 10240 + 5120 : t * 10240 + 10240] for t in range(80))
    return side0, side1


def parse_side1_dir(side1: bytes) -> dict[bytes, tuple[int, int, int]]:
    dir_off = side1.find(b"SHOgrafx")
    if dir_off != 0x1400:
        raise RuntimeError(f"Unexpected SHOgrafx directory offset {dir_off:#x}")
    entries: dict[bytes, tuple[int, int, int]] = {}
    for off in range(dir_off + 8, dir_off + 512, 8):
        tag = side1[off : off + 4]
        if tag[0] == 0:
            break
        trk = side1[off + 4]
        sec = side1[off + 5]
        sz = struct.unpack_from(">H", side1, off + 6)[0]
        entries[tag] = (trk, sec, sz)
    return entries


def check_rt_sizes(vasm: str, src: Path, extra_flags: list[str], label: str) -> None:
    """Verify RT_BASE (rt_end-rt_start <= $3b00) and RT_2MB_EXT (<= $c000) via vasm -L."""
    import re
    tmp_s = BUILD_DIR / f"_chk_{label}.s"
    tmp_o = BUILD_DIR / f"_chk_{label}.bin"
    res = subprocess.run(
        [vasm, "-Ftos", "-m68000", *extra_flags, "-L", str(tmp_s), "-o", str(tmp_o), str(src)],
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        sys.stderr.write(res.stdout + res.stderr)
        raise RuntimeError(f"vasm size check failed for {label}")
    syms: dict[str, int] = {}
    for line in tmp_s.read_text(errors="replace").splitlines():
        m = re.match(r"^(rt_start|rt_end|rt2_start|rt2_end|shc_hooks_start|shc_hooks_end)\s+\d+:([0-9A-Fa-f]{8})\b", line)
        if m:
            syms[m.group(1)] = int(m.group(2), 16)
    tmp_s.unlink(missing_ok=True)
    tmp_o.unlink(missing_ok=True)
    if "rt_start" in syms and "rt_end" in syms:
        sz = syms["rt_end"] - syms["rt_start"]
        print(f"  [{label}] RT_BASE size    = {sz:,d} B (${sz:04x}; limit <= $3b00)")
        if sz > 0x3B00:
            raise RuntimeError(f"{label} RT_BASE overflow: ${sz:04x} > $3b00")
    if "rt2_start" in syms and "rt2_end" in syms:
        sz2 = syms["rt2_end"] - syms["rt2_start"]
        print(f"  [{label}] RT_2MB_EXT size = {sz2:,d} B (${sz2:04x}; limit <= $c000)")
        if sz2 > 0xC000:
            raise RuntimeError(f"{label} RT_2MB_EXT overflow: ${sz2:04x} > $c000")
    if "shc_hooks_start" in syms and "shc_hooks_end" in syms:
        shk = syms["shc_hooks_end"] - syms["shc_hooks_start"]
        print(f"  [{label}] shc_hooks size  = {shk:,d} B (${shk:03x}; limit <= $1a0)")
        if shk > 0x1A0:
            raise RuntimeError(f"{label} shc_hooks overflow: ${shk:03x} > $1a0")


def main() -> None:
    # 1. Always rebuild deterministic 2 MB+ arcade assets
    subprocess.run([sys.executable, str(BUILD_ARC)], check=True)

    # 2. Extract pristine HANGON.GAM, SHOGRAFX.DAT, SHOGRAFX.DIR from originals/
    st = ORIG_ST.read_bytes()
    side0, side1 = extract_sides(st)
    game = side0[GAME_OFF : GAME_OFF + GAME_LEN]
    p_list = struct.unpack_from(">I", game, PRELOAD_STRUCT + 0x30 - GAME_BASE)[0]
    pos = p_list - GAME_BASE
    dir_map = parse_side1_dir(side1)
    groups = [
        (0x008CAC, 0x008F86, 0),
        (0x008D10, 0x008F0E, -8),
        (0x008DBC, 0x008FAA, 0),
    ]
    dat_parts: list[bytes] = []
    manifest_parts: list[bytes] = []
    cur_off = 0
    for dst_tab, tag_tab, tag_bias in groups:
        while game[pos] < 0x80:
            idx = game[pos]
            pos += 1
            tag_off = tag_tab + idx * 4 + tag_bias - GAME_BASE
            tag = game[tag_off : tag_off + 4]
            trk, sec, sz = dir_map[tag]
            raw_off = trk * 5120 + (sec - 1) * 512
            blob = side1[raw_off : raw_off + sz]
            even_sz = (sz + 1) & ~1
            if even_sz > sz:
                blob += b"\x00"
            dat_parts.append(blob)
            manifest_parts.append(struct.pack(">LHLL", dst_tab, idx, cur_off, even_sz))
            cur_off += even_sz
        pos += 1
    manifest_parts.append(struct.pack(">L", 0))

    if BUILD_DIR.exists():
        shutil.rmtree(BUILD_DIR)
    FILES_DIR.mkdir(parents=True, exist_ok=True)
    COURSES_DIR.mkdir(parents=True, exist_ok=True)

    (FILES_DIR / "HANGON.GAM").write_bytes(game)
    (FILES_DIR / "SHOGRAFX.DAT").write_bytes(b"".join(dat_parts))
    (FILES_DIR / "SHOGRAFX.DIR").write_bytes(b"".join(manifest_parts))
    for name in ("SHOEXTLO.DAT", "SHOEXTHI.DAT", "SHOLOGO.DAT", "SHOMUS.DAT"):
        shutil.copy2(ARC_DIR / name, FILES_DIR / name)

    # 3. Assemble RUNME.TOS (-DARCADE_2MB=1) & EDITOR.TOS
    vasm = shutil.which("vasmm68k_mot")
    if not vasm:
        raise RuntimeError("vasmm68k_mot not found on PATH")
    runme_tos = BUILD_DIR / "RUNME.TOS"
    editor_tos = BUILD_DIR / "EDITOR.TOS"

    res_r = subprocess.run(
        [vasm, "-Ftos", "-m68000", "-nosym", "-DARCADE_2MB=1", "-o", str(runme_tos), str(RUNME_S)],
        capture_output=True,
        text=True,
    )
    if res_r.returncode != 0:
        sys.stderr.write(res_r.stdout + res_r.stderr)
        raise RuntimeError("vasmm68k_mot failed for 2MB RUNME.TOS")
    check_rt_sizes(vasm, RUNME_S, ["-DARCADE_2MB=1"], "2MB")

    res_e = subprocess.run(
        [vasm, "-Ftos", "-m68000", "-nosym", "-DARCADE_2MB=1", "-o", str(editor_tos), str(EDITOR_S)],
        capture_output=True,
        text=True,
    )
    if res_e.returncode != 0:
        sys.stderr.write(res_e.stdout + res_e.stderr)
        raise RuntimeError("vasmm68k_mot failed for EDITOR.TOS")

    # 4. Copy ARCADE.SHC + build starter SHC1 packs
    shutil.copy2(ARC_DIR / "ARCADE.SHC", COURSES_DIR / "ARCADE.SHC")
    subprocess.run([sys.executable, str(SHOCOURSE), "build-starters", str(COURSES_DIR)], check=True)

    print(f"\nBuilt {BUILD_DIR.relative_to(GAME_DIR)}:")
    for p in sorted(BUILD_DIR.rglob("*")):
        if p.is_file():
            print(f"  {str(p.relative_to(BUILD_DIR)):24s}: {p.stat().st_size:7,d} B")


if __name__ == "__main__":
    main()
