#!/usr/bin/env python3
"""Build clean GEMDOS/HD Super Hang-On Enhanced v1.1.

Reads originals/Super Hang-On (1988)(Sega).st read-only, extracts pristine
GAME (HANGON.GAM) and the 34 preloaded SHOgrafx chunks (SHOGRAFX.DAT +
SHOGRAFX.DIR manifest), builds starter SHC1 packs into build/game/COURSES/,
and assembles patches/runme.s -> RUNME.TOS and patches/editor.s -> EDITOR.TOS.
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
BUILD_DIR = GAME_DIR / "build" / "game"
FILES_DIR = BUILD_DIR / "FILES"
RUNME_S = GAME_DIR / "patches" / "runme.s"
EDITOR_S = GAME_DIR / "patches" / "editor.s"
COURSES_DIR = BUILD_DIR / "COURSES"
SHOCOURSE = GAME_DIR / "tools" / "shocourse.py"

EXPECTED_SIZE = 819200
EXPECTED_MD5 = "cd1f86e9dd61a848492a971130ef0307"

GAME_BASE = 0x000900
GAME_OFF = 0x1C400
GAME_LEN = 285184  # 557 sectors (0x45a00)
PRELOAD_STRUCT = 0x008F82
CHUNK_LOAD_BASE = 0x04828E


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


def main() -> None:
    st = ORIG_ST.read_bytes()
    side0, side1 = extract_sides(st)

    # Verify SHO.prog header on Side 0 and GAME entry bytes
    sho_dir = side0.find(b"SHO.prog", 0x1000)
    if sho_dir != 0x1400:
        raise RuntimeError(f"Unexpected SHO.prog directory offset {sho_dir:#x}")
    game = side0[GAME_OFF : GAME_OFF + GAME_LEN]
    if game[:4] != b"\x60\x00\x0b\x96":
        raise RuntimeError(f"Unexpected GAME entry opcode: {game[:4].hex()}")

    # Parse preload list inside GAME ($8f82 + $30 -> $008fb6)
    p_list = struct.unpack_from(">I", game, PRELOAD_STRUCT + 0x30 - GAME_BASE)[0]
    pos = p_list - GAME_BASE
    dir_map = parse_side1_dir(side1)

    groups = [
        (0x008CAC, 0x008F86, 0),   # backgrounds
        (0x008D10, 0x008F0E, -8),  # roadside sprites
        (0x008DBC, 0x008FAA, 0),   # courses (AFCR, AMCR)
    ]

    dat_parts: list[bytes] = []
    manifest_parts: list[bytes] = []
    cur_off = 0
    chunk_count = 0
    for dst_tab, tag_tab, tag_bias in groups:
        while game[pos] < 0x80:
            idx = game[pos]
            pos += 1
            tag_off = tag_tab + idx * 4 + tag_bias - GAME_BASE
            tag = game[tag_off : tag_off + 4]
            if tag not in dir_map:
                raise RuntimeError(f"Chunk tag {tag!r} missing from SHOgrafx directory")
            trk, sec, sz = dir_map[tag]
            raw_off = trk * 5120 + (sec - 1) * 512
            blob = side1[raw_off : raw_off + sz]
            if len(blob) != sz:
                raise RuntimeError(f"Short read for chunk {tag!r}")
            even_sz = (sz + 1) & ~1
            if even_sz > sz:
                blob += b"\x00"
            dat_parts.append(blob)
            # Entry: (dst_table_addr.l, entry_index.w, offset_in_dat.l, even_size.l) = 14 bytes
            manifest_parts.append(struct.pack(">LHLL", dst_tab, idx, cur_off, even_sz))
            cur_off += even_sz
            chunk_count += 1
        pos += 1
    manifest_parts.append(struct.pack(">L", 0))  # terminator

    shografx_dat = b"".join(dat_parts)
    shografx_dir = b"".join(manifest_parts)
    if chunk_count != 34:
        raise RuntimeError(f"Expected 34 preloaded chunks, got {chunk_count}")
    if CHUNK_LOAD_BASE + len(shografx_dat) > 0x0A5800:
        raise RuntimeError("SHOGRAFX.DAT exceeds 1 MB staging boundary $0A5800")

    # Recreate clean build/game tree
    if BUILD_DIR.exists():
        shutil.rmtree(BUILD_DIR)
    FILES_DIR.mkdir(parents=True, exist_ok=True)

    (FILES_DIR / "HANGON.GAM").write_bytes(game)
    (FILES_DIR / "SHOGRAFX.DAT").write_bytes(shografx_dat)
    (FILES_DIR / "SHOGRAFX.DIR").write_bytes(shografx_dir)

    # Assemble RUNME.TOS and EDITOR.TOS
    vasm = shutil.which("vasmm68k_mot")
    if not vasm:
        raise RuntimeError("vasmm68k_mot not found on PATH")
    runme_tos = BUILD_DIR / "RUNME.TOS"
    editor_tos = BUILD_DIR / "EDITOR.TOS"
    for src, dst in ((RUNME_S, runme_tos), (EDITOR_S, editor_tos)):
        res = subprocess.run(
            [vasm, "-Ftos", "-m68000", "-nosym", "-o", str(dst), str(src)],
            capture_output=True,
            text=True,
        )
        if res.returncode != 0:
            sys.stderr.write(res.stdout + res.stderr)
            raise RuntimeError(f"vasmm68k_mot failed for {src.name}")

    # Build & validate starter SHC1 course packs
    res_c = subprocess.run(
        [sys.executable, str(SHOCOURSE), "build-starters", str(COURSES_DIR)],
        capture_output=True,
        text=True,
    )
    if res_c.returncode != 0:
        sys.stderr.write(res_c.stdout + res_c.stderr)
        raise RuntimeError("shocourse.py build-starters failed")

    runme_sz = runme_tos.stat().st_size
    editor_sz = editor_tos.stat().st_size
    courses_sz = sum(p.stat().st_size for p in COURSES_DIR.glob("*.SHC"))
    total = runme_sz + editor_sz + len(game) + len(shografx_dat) + len(shografx_dir) + courses_sz
    floppy_usable = 80 * 2 * 10 * 512 - 12 * 512  # ~813 KB minus FAT/dir/boot
    if floppy_usable - total < 40 * 1024:
        raise RuntimeError(f"Payload too large for 800 KB floppy with >=40 KB free: {total:,} B")

    print(f"Built {BUILD_DIR.relative_to(GAME_DIR)}:")
    print(f"  RUNME.TOS         : {runme_sz:7,d} B")
    print(f"  EDITOR.TOS        : {editor_sz:7,d} B")
    print(f"  FILES/HANGON.GAM  : {len(game):7,d} B")
    print(f"  FILES/SHOGRAFX.DAT: {len(shografx_dat):7,d} B ({chunk_count} chunks -> ${CHUNK_LOAD_BASE:06x}..${CHUNK_LOAD_BASE+len(shografx_dat):06x})")
    print(f"  FILES/SHOGRAFX.DIR: {len(shografx_dir):7,d} B")
    print(f"  COURSES/*.SHC     : {courses_sz:7,d} B")
    print(f"  Total             : {total:7,d} B ({total/1024:.1f} KB, ~{(floppy_usable-total)/1024:.1f} KB free on 800 KB floppy)")


if __name__ == "__main__":
    main()
