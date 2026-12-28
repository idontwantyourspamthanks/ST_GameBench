#!/usr/bin/env python3
"""Double Dragon (PP HAGA) STE enhancement patcher.

Builds a playable tree from originals/DOUBLEDR without modifying originals/:
  - Assembles patches/dd_ste.s (org $0b4000) via vasmm68k_mot.
  - Unpacks RUNME.TOS (PP self-extracting stub) -> plain GEMDOS PRG.
  - Unpacks FILES/DDM.FIC (PP-LZ 'C3' container) -> $010000..$021fff (0x12000 B).
  - Applies verified hook patches to DDM.bin and appends dd_ste.bin at $022000
    (copied to $0b4000 and cleared by a dead-FDC bootstrapper at $011000).
  - Repacks FILES/DDM.FIC with DP-optimal PP-LZ encoder and verifies exact round-trip.
  - Updates the 3 embedded DDM.FIC byte-size longs in unpacked RUNME.TOS.

Usage:
    python3 tools/ddpatch.py [--out DIR] [--dump-work]
"""
from __future__ import annotations

import argparse
import shutil
import struct
import subprocess
import sys
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parent.parent
BENCH_DIR = GAME_DIR.parent.parent.parent
ORIG_DIR = GAME_DIR / "originals" / "DOUBLEDR"
PATCH_ASM = GAME_DIR / "patches" / "dd_ste.s"
DEFAULT_OUT = GAME_DIR / "build" / "game"
WORK_DIR = GAME_DIR / "work"

sys.path.insert(0, str(BENCH_DIR / "tools"))
sys.path.insert(0, str(GAME_DIR / "tools"))
import pp_depack  # noqa: E402
import extract_arcade_audio  # noqa: E402
import extract_arcade_gfx  # noqa: E402

C3_HDR = 32
DDM_BASE = 0x010000
DDM_UNPACKED_SIZE = 0x12000
DD_STE_ORG = 0x0B4000
DD_STE_MAX_BIN = 0x2000  # must stay strictly below DIRTY_STACK0 ($0b6000 - $0b4000)
DD_AUDIO_ASM = GAME_DIR / "patches" / "dd_audio.s"
DD_AUDIO_MAX_BIN = 4096  # $0da000..$0dafff
BOOT_ADDR = 0x011000
RUNME_UNPACKED_SIZE = 18080
DDM_ORIG_FIC_SIZE = 0x8829
DDM_SIZE_OFFSETS = (0x027E, 0x02BA, 0x030C)
DDD_ORIG_SIZE = 0x00088A06
DDD_SIZE_OFFSETS = (0x0278, 0x075E)
DDD_TABLE_OFFSET = 0x0526
DDD_ENTRY_SIZE = 16


def unpack_c3(data: bytes) -> tuple[bytes, bytes]:
    """Unpack a PP-LZ 'C3' file. Returns (header_32b, unpacked_bytes)."""
    assert data[:2] == b"C3", f"Expected C3 magic, got {data[:2]!r}"
    plen, ulen = struct.unpack(">II", data[2:10])
    assert plen == len(data) - C3_HDR, f"C3 plen mismatch: {plen:#x} != {len(data) - C3_HDR:#x}"
    src = data[C3_HDR:]
    out = bytearray()
    i = 0
    while True:
        c = src[i]
        i += 1
        if c == 0:
            break
        if c < 0x80:
            out += src[i : i + c]
            i += c
            continue
        cnt = c & 0x3F
        if c & 0x40:
            cnt += 3
            off = (src[i] << 8) | src[i + 1]
            i += 2
        else:
            cnt += 2
            off = src[i]
            i += 1
        for _ in range(cnt + 1):
            out.append(out[-off])
    assert len(out) == ulen, f"C3 ulen mismatch: {len(out):#x} != {ulen:#x}"
    assert i == plen, f"C3 stream length mismatch: {i:#x} != {plen:#x}"
    return bytes(data[:C3_HDR]), bytes(out)


def pack_c3_stream(data: bytes, chain: int = 48) -> bytes:
    """DP-optimal PP-LZ encoder matching unpack_c3 (ported from nebulus pplz.py)."""
    n = len(data)
    inf = float("inf")
    best = [inf] * (n + 1)
    best[0] = 0.0
    prev: list[tuple[int, int, int] | None] = [None] * (n + 1)
    heads: dict[bytes, list[int]] = {}
    lit_cost = 1.0 + 1.0 / 127.0
    for i in range(n):
        b = best[i]
        if b + lit_cost < best[i + 1]:
            best[i + 1] = b + lit_cost
            prev[i + 1] = (i, 0, 0)
        if i + 3 <= n:
            key = data[i : i + 3]
            cand = heads.get(key)
            if cand:
                lim = min(n - i, 67)
                bl1 = bo1 = bl2 = bo2 = 0
                for p in reversed(cand[-chain:]):
                    off = i - p
                    if off > 65535:
                        break
                    m = 3
                    while m < lim and data[p + m] == data[i + m]:
                        m += 1
                    if off <= 255 and m > bl1:
                        bl1, bo1 = m, off
                    if m > bl2:
                        bl2, bo2 = m, off
                    if bl2 == lim and bl1 == lim:
                        break
                if bl1 >= 3:
                    for ln in range(3, min(bl1, 66) + 1):
                        if b + 2.0 < best[i + ln]:
                            best[i + ln] = b + 2.0
                            prev[i + ln] = (i, ln, bo1)
                if bl2 >= 4:
                    for ln in range(4, bl2 + 1):
                        if b + 3.0 < best[i + ln]:
                            best[i + ln] = b + 3.0
                            prev[i + ln] = (i, ln, bo2)
            heads.setdefault(key, []).append(i)
    toks = []
    i = n
    while i > 0:
        entry = prev[i]
        assert entry is not None
        j, ln, off = entry
        toks.append((j, ln, off))
        i = j
    toks.reverse()
    out = bytearray()
    lit: list[int] = []

    def flush() -> None:
        nonlocal lit
        a = lit[0]
        end = lit[-1] + 1
        p = a
        while p < end:
            k = min(127, end - p)
            out.append(k)
            out.extend(data[p : p + k])
            p += k
        lit = []

    for j, ln, off in toks:
        if ln == 0:
            if not lit or lit[-1] == j - 1:
                lit.append(j)
            else:
                flush()
                lit.append(j)
            continue
        if lit:
            flush()
        if off <= 255 and ln <= 66:
            out.append(0x80 | (ln - 3))
            out.append(off)
        else:
            out.append(0xC0 | (ln - 4))
            out += struct.pack(">H", off)
    if lit:
        flush()
    out.append(0)
    return bytes(out)


def pack_c3(data: bytes, orig_hdr: bytes) -> bytes:
    """Wrap packed PP-LZ stream in a verified 32-byte C3 header."""
    assert len(orig_hdr) == C3_HDR and orig_hdr[:2] == b"C3"
    body = pack_c3_stream(data)
    hdr = bytearray(orig_hdr)
    hdr[2:6] = struct.pack(">I", len(body))
    hdr[6:10] = struct.pack(">I", len(data))
    packed = bytes(hdr) + body
    _, check = unpack_c3(packed)
    assert check == data, "C3 round-trip self-test failed!"
    return packed


def unpack_pplz(blob: bytes) -> bytes:
    """Decode 'PPLZ' LZSS asset (matches dd_cru_depack in patches/dd_ste.s)."""
    assert blob[:4] == b"PPLZ", f"Expected PPLZ magic, got {blob[:4]!r}"
    ulen = struct.unpack_from(">I", blob, 4)[0]
    src = 8
    out = bytearray()
    while len(out) < ulen:
        flags = blob[src]
        src += 1
        for _ in range(8):
            if len(out) >= ulen:
                break
            if flags & 1:
                b0 = blob[src]
                b1 = blob[src + 1]
                src += 2
                ln = (b0 >> 4) + 3
                off = (((b0 & 0x0F) << 8) | b1) + 1
                for _ in range(ln):
                    out.append(out[-off])
            else:
                out.append(blob[src])
                src += 1
            flags >>= 1
    assert len(out) == ulen
    return bytes(out)


def pack_pplz(raw: bytes, chain: int = 128) -> bytes:
    """Lazy-matching hash-chained LZSS encoder matching dd_cru_depack ('PPLZ' magic)."""
    n = len(raw)
    out = bytearray(b"PPLZ")
    out += struct.pack(">I", n)
    heads: dict[bytes, list[int]] = {}

    def find_best(pos: int) -> tuple[int, int]:
        if pos + 3 > n:
            return 0, 0
        lim = min(18, n - pos)
        cand = heads.get(raw[pos : pos + 3])
        if not cand:
            return 0, 0
        bl = bo = 0
        for p in reversed(cand[-chain:]):
            off = pos - p
            if off > 4096:
                break
            m = 3
            while m < lim and raw[p + m] == raw[pos + m]:
                m += 1
            if m > bl:
                bl, bo = m, off
                if m == lim:
                    break
        return bl, bo

    def add_pos(pos: int) -> None:
        if pos + 3 <= n:
            heads.setdefault(raw[pos : pos + 3], []).append(pos)

    i = 0
    while i < n:
        flag_pos = len(out)
        out.append(0)
        flags = 0
        for bit in range(8):
            if i >= n:
                break
            best_len, best_off = find_best(i)
            # Lazy match: if skipping 1 literal finds a strictly longer match, emit literal!
            if best_len >= 3 and best_len < 18:
                add_pos(i)
                next_len, _ = find_best(i + 1)
                if next_len > best_len + 1:
                    best_len = 0
            if best_len >= 3:
                flags |= 1 << bit
                off_m1 = best_off - 1
                out.append(((best_len - 3) << 4) | ((off_m1 >> 8) & 0x0F))
                out.append(off_m1 & 0xFF)
                for k in range(best_len):
                    add_pos(i + k)
                i += best_len
            else:
                add_pos(i)
                out.append(raw[i])
                i += 1
        out[flag_pos] = flags
    packed = bytes(out)
    assert unpack_pplz(packed) == raw, "PPLZ round-trip self-test failed!"
    return packed


def unpack_ppc3(blob: bytes) -> bytes:
    """Decode 'PPC3' (4B magic + DP-optimal C3 stream)."""
    assert blob[:4] == b"PPC3", f"Expected PPC3 magic, got {blob[:4]!r}"
    src = blob[4:]
    out = bytearray()
    i = 0
    while True:
        c = src[i]
        i += 1
        if c == 0:
            break
        if c < 0x80:
            out += src[i : i + c]
            i += c
            continue
        cnt = c & 0x3F
        if c & 0x40:
            cnt += 3
            off = (src[i] << 8) | src[i + 1]
            i += 2
        else:
            cnt += 2
            off = src[i]
            i += 1
        for _ in range(cnt + 1):
            out.append(out[-off])
    assert i == len(src)
    return bytes(out)


def pack_ppc3(raw: bytes) -> bytes:
    packed = b"PPC3" + pack_c3_stream(raw)
    assert unpack_ppc3(packed) == raw, "PPC3 round-trip self-test failed!"
    return packed


def unpack_cru(data: bytes) -> bytes:
    """Decompress original Double Dragon Huffman/RLE .CRU (matching $011e30)."""
    if data[:4] == b"PPC3":
        return unpack_ppc3(data)
    if data[:4] == b"PPLZ":
        return unpack_pplz(data)
    p = 4 if data[:4] == b"Vice" else 0
    left = [struct.unpack_from(">h", data, p + i * 2)[0] for i in range(256)]
    right = [struct.unpack_from(">h", data, p + 512 + i * 2)[0] for i in range(256)]
    root = left[255]
    pos = p + 1024
    bits = 0
    bit_cnt = 0

    def next_sym() -> int:
        nonlocal pos, bits, bit_cnt
        node = root
        while node >= 0:
            if bit_cnt == 0:
                bits = struct.unpack_from(">I", data, pos)[0]
                pos += 4
                bit_cnt = 32
            b = bits & 1
            bits >>= 1
            bit_cnt -= 1
            idx = node >> 1
            node = right[idx] if b else left[idx]
        return node & 0xFF

    out = bytearray()
    while len(out) < 32034:
        c = next_sym()
        if c == 0:
            break
        if c & 0x80:
            cnt = c & 0x7F
            val = next_sym()
            out.extend([val] * cnt)
        else:
            for _ in range(c):
                out.append(next_sym())
    assert len(out) == 32034, f"CRU unpack mismatch: {len(out)} != 32034"
    return bytes(out)


def parse_ddd_table(runme: bytes) -> list[tuple[str, int, int]]:
    """Parse (filename, start_offset, size) entries from unpacked RUNME.TOS."""
    raw_entries: list[tuple[str, int]] = []
    pos = DDD_TABLE_OFFSET
    while pos + DDD_ENTRY_SIZE <= len(runme):
        chunk = runme[pos : pos + DDD_ENTRY_SIZE]
        name_bytes = chunk[:12].split(b"\x00", 1)[0]
        off = struct.unpack(">I", chunk[12:16])[0]
        if not name_bytes:
            break
        name = name_bytes.decode("ascii")
        raw_entries.append((name, off))
        pos += DDD_ENTRY_SIZE
        if name == "ZZ.TOS":
            end_off = off
            entries = []
            for idx, (ename, estart) in enumerate(raw_entries[:-1]):
                enext = raw_entries[idx + 1][1]
                entries.append((ename, estart, enext - estart))
            return entries
    raise RuntimeError("Did not find ZZ.TOS terminator in RUNME.TOS DDD table")


def dump_ddd(runme: bytes, ddd_path: Path, out_dir: Path) -> list[tuple[str, int, int]]:
    ddd = ddd_path.read_bytes()
    entries = parse_ddd_table(runme)
    out_dir.mkdir(parents=True, exist_ok=True)
    for name, off, size in entries:
        assert off + size <= len(ddd), f"{name}: {off:#x}+{size:#x} exceeds DDD size {len(ddd):#x}"
        (out_dir / name).write_bytes(ddd[off : off + size])
    return entries


def assemble_patch(out_bin: Path) -> bytes:
    out_bin.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-m68000", "-spaces", "-o", str(out_bin), str(PATCH_ASM)],
        check=True,
    )
    data = out_bin.read_bytes()
    # Pad to 4-byte boundary for longword copy in bootstrapper
    if len(data) & 3:
        data += b"\x00" * (4 - (len(data) & 3))
        out_bin.write_bytes(data)
    assert len(data) <= DD_STE_MAX_BIN, f"dd_ste.bin too large: {len(data)} > {DD_STE_MAX_BIN} (hits $023810!)"
    return data


def assemble_audio(out_bin: Path) -> bytes:
    out_bin.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-m68000", "-spaces", "-o", str(out_bin), str(DD_AUDIO_ASM)],
        check=True,
    )
    data = out_bin.read_bytes()
    if len(data) & 1:
        data += b"\x00"
        out_bin.write_bytes(data)
    assert len(data) <= DD_AUDIO_MAX_BIN, f"dd_audio.bin too large: {len(data)} > {DD_AUDIO_MAX_BIN}"
    return data


BOOT_L1_ORDER = [
    "TITLE.CRU", "BAR1.DD", "SCALE.DD", "TWIDDLE.DD",
    "WALK1.CRU", "WALK2.CRU", "LINK1.DD", "WEAPONS.CRU",
    "BIG1.CRU", "BIG2.CRU", "LINDA.CRU", "ANIMATE.CRU", "CUTIE.CRU",
    "CHR_MIN.NW1", "HAT_MIN.NW1", "LEVEL11.CRU", "LEVEL12.CRU",
]


def rebuild_ddd(runme: bytearray, ddd_orig: bytes, replacements: dict[str, bytes]) -> bytes:
    """Rebuild FILES/DDD packing boot + Level 1 contiguously & updating RUNME.TOS table."""
    entries = parse_ddd_table(bytes(runme))
    assert len(entries) == 34, f"Expected 34 DDD entries, got {len(entries)}"
    by_name = {name: (off, size) for name, off, size in entries}
    ordered = list(BOOT_L1_ORDER) + [name for name, _, _ in entries if name not in BOOT_L1_ORDER]
    assert len(ordered) == 34 and set(ordered) == set(by_name), "DDD reorder mismatch"

    new_ddd = bytearray()
    boot_l1_end = 0
    for idx, name in enumerate(ordered):
        off, size = by_name[name]
        new_off = len(new_ddd)
        ent_pos = DDD_TABLE_OFFSET + idx * DDD_ENTRY_SIZE
        runme[ent_pos : ent_pos + 12] = name.encode("ascii").ljust(12, b"\x00")
        struct.pack_into(">I", runme, ent_pos + 12, new_off)
        payload = replacements.get(name, ddd_orig[off : off + size])
        new_ddd.extend(payload)
        if len(new_ddd) & 1:
            new_ddd.append(0)
        if idx == len(BOOT_L1_ORDER) - 1:
            boot_l1_end = len(new_ddd)
    assert boot_l1_end <= 200_000, f"Boot+L1 exceeds 200,000 B HAGA cache: {boot_l1_end} B"
    total_sz = len(new_ddd)
    # Verify ZZ.TOS terminator entry and update offset + size constants
    zz_pos = DDD_TABLE_OFFSET + len(entries) * DDD_ENTRY_SIZE
    assert runme[zz_pos : zz_pos + 6] == b"ZZ.TOS", "Missing ZZ.TOS terminator"
    old_zz = struct.unpack_from(">I", runme, zz_pos + 12)[0]
    assert old_zz == DDD_ORIG_SIZE, f"ZZ.TOS offset mismatch: {old_zz:#x} != {DDD_ORIG_SIZE:#x}"
    struct.pack_into(">I", runme, zz_pos + 12, total_sz)
    for soff in DDD_SIZE_OFFSETS:
        old_val = struct.unpack_from(">I", runme, soff)[0]
        assert old_val == DDD_ORIG_SIZE, f"RUNME DDD size @ {soff:#x}: expected {DDD_ORIG_SIZE:#x}, got {old_val:#x}"
        struct.pack_into(">I", runme, soff, total_sz)
    return bytes(new_ddd), boot_l1_end


def build_bootstrap(ste_len: int) -> bytes:
    """Assemble tiny dead-FDC bootstrapper placed at $011000."""
    nlongs = ste_len // 4
    assert nlongs > 0
    src = f"""
        org     ${BOOT_ADDR:x}
        lea     $022000.l,a0
        lea     ${DD_STE_ORG:x}.l,a1
        move.w  #{nlongs - 1},d2
.cp:    move.l  (a0)+,(a1)+
        dbra    d2,.cp
        lea     $022000.l,a0
        move.w  #{nlongs - 1},d2
.cl:    clr.l   (a0)+
        dbra    d2,.cl
        jsr     ${DD_STE_ORG:x}.l
        jsr     $010558.l
        jmp     $01000c.l
"""
    tmp_s = WORK_DIR / "dd_boot.s"
    tmp_bin = WORK_DIR / "dd_boot.bin"
    WORK_DIR.mkdir(parents=True, exist_ok=True)
    tmp_s.write_text(src)
    subprocess.run(
        ["vasmm68k_mot", "-Fbin", "-m68000", "-spaces", "-o", str(tmp_bin), str(tmp_s)],
        check=True,
    )
    boot = tmp_bin.read_bytes()
    assert len(boot) <= 128, f"Unexpected bootstrap size: {len(boot)}"
    return boot


def apply_patch(ddm: bytearray, addr: int, orig_hex: str, new_bytes: bytes, label: str) -> None:
    off = addr - DDM_BASE
    orig = bytes.fromhex(orig_hex)
    assert len(orig) == len(new_bytes), f"{label}: len mismatch {len(orig)} != {len(new_bytes)}"
    actual = bytes(ddm[off : off + len(orig)])
    assert actual == orig, f"{label} @ ${addr:06x}: expected {orig.hex()}, got {actual.hex()}"
    ddm[off : off + len(new_bytes)] = new_bytes


def jmp_to(target: int, total_len: int) -> bytes:
    assert total_len >= 6 and (total_len % 2 == 0)
    return b"\x4e\xf9" + struct.pack(">I", target) + b"\x4e\x71" * ((total_len - 6) // 2)


def jsr_to(target: int, total_len: int) -> bytes:
    assert total_len >= 6 and (total_len % 2 == 0)
    return b"\x4e\xb9" + struct.pack(">I", target) + b"\x4e\x71" * ((total_len - 6) // 2)


def patch_ddm(ddm_orig: bytes, ste_bin: bytes) -> bytes:
    ddm = bytearray(ddm_orig)
    boot = build_bootstrap(len(ste_bin))

    # Install bootstrapper in dead FDC space $011000..$01103f
    b_off = BOOT_ADDR - DDM_BASE
    assert ddm[b_off : b_off + 2] == b"\xff\x96", f"Unexpected bytes at $011000: {ddm[b_off:b_off+4].hex()}"
    ddm[b_off : b_off + len(boot)] = boot

    # Jump table targets in dd_ste.s
    jt = lambda idx: DD_STE_ORG + idx * 4

    hooks = [
        (0x010000, "4eb9000105584ef90001000c", jmp_to(BOOT_ADDR, 12), "entry -> boot"),
        (0x010150, "4eb90001cd04", jsr_to(jt(15), 6), "level load -> dd_play_exit_lvl"),
        (0x010162, "4eb90001fea2", jsr_to(jt(1), 6), "play enter -> dd_play_enter"),
        (0x010234, "4eb9000125ce", jmp_to(jt(10), 6), "loop top -> dd_loop_top"),
        (0x0103A2, "41f90002955c", jmp_to(jt(11), 6), "sort build -> dd_sort_hook"),
        (
            0x0104AC,
            "4eb90001f8984eb90001f7ca4eb90001f9a64eb90001f8b0",
            jmp_to(jt(12), 24),
            "hud block -> dd_hud_hook",
        ),
        (
            0x0104F2,
            "523900021e130239000300021e13",
            jmp_to(jt(13), 14),
            "loop tail -> dd_loop_tail",
        ),
        (
            0x010530,
            "303900021e10b07c000465ec",
            jmp_to(jt(14), 12),
            "vbl wait -> dd_vbl_wait",
        ),
        (
            0x011C52,
            "13fc00be00fffa2113fc000800fffa1b08b9000000fffa0f4e73",
            jmp_to(jt(5), 26),
            "vbl tb arm -> dd_vbl_tb_arm",
        ),
        (
            0x011E30,
            "2e16bebc56696365660000064dee0004",
            jmp_to(jt(24), 16),
            "cru depack -> dd_cru_depack",
        ),
        (0x0125CE, "287900021de0", jmp_to(jt(6), 6), "restore bg -> dd_restore_bg"),
        (0x01266E, "287900021de0", jmp_to(jt(7), 6), "draw sprite -> dd_draw_sprite"),
        (0x01554C, "103900011e2c", jmp_to(jt(17), 6), "p2 input -> dd_p2_input"),
        (0x015580, "103900011e2d", jmp_to(jt(16), 6), "p1 input -> dd_p1_input"),
        (0x015E42, "12280014b23c0036", jmp_to(jt(18), 8), "midair -> dd_midair_hook"),
        (0x016730, "3e2800160447003b", jmp_to(jt(19), 8), "attack -> dd_arcade_attack"),
        (0x01B07A, "303900021e22", jmp_to(jt(9), 6), "hscroll -> dd_hscroll_hook"),
        (0x01BFA8, "303900021e26", jmp_to(jt(8), 6), "vscroll -> dd_vscroll_hook"),
        (0x01D3AC, "4eb90001f33e", jsr_to(jt(2), 6), "title -> dd_play_exit_title"),
        (
            0x01DDC8,
            "41f90001df8e45f900ff8240700a34d851c8fffc41e8000245ea0002700334d851c8fffc",
            jmp_to(jt(25), 36),
            "ste pal flush -> dd_ste_pal_flush",
        ),
        (0x01E1C8, "2079000220082279000220043e3c1f3f", jmp_to(jt(3), 16), "mission complete -> dd_play_exit_mc"),
        (0x01E574, "22790001eb7a32290000b041", jmp_to(jt(23), 12), "spawn lookahead -> dd_spawn_hook"),
        (0x01FED6, "43f900065f62", jmp_to(jt(4), 6), "init map -> dd_init_map_hook"),
        (0x020156, "4bf9000298ec", jmp_to(jt(21), 6), "sfx load -> dd_sfx_load_hook"),
        (0x02017C, "41f90002955c", jmp_to(jt(20), 6), "music init -> dd_music_init_hook"),
        (0x020312, "48e780042a7900020386", jmp_to(jt(22), 10), "sfx trigger -> dd_sfx_play_hook"),
    ]
    for addr, orig_hex, new_bytes, label in hooks:
        apply_patch(ddm, addr, orig_hex, new_bytes, label)

    return bytes(ddm) + ste_bin


def build(out_dir: Path, dump_work: bool = False, use_arcade_gfx: bool = True) -> None:
    assert ORIG_DIR.is_dir(), f"Missing originals directory: {ORIG_DIR}"

    # 1. Assemble patches/dd_ste.s & patches/dd_audio.s, build arcade audio blobs
    WORK_DIR.mkdir(parents=True, exist_ok=True)
    ste_bin = assemble_patch(WORK_DIR / "dd_ste.bin")
    audio_bin = assemble_audio(WORK_DIR / "dd_audio.bin")
    arc_mus, arc_sfx, audio_stats = extract_arcade_audio.build_arcade_audio(work_dir=WORK_DIR)

    # 2. Unpack and validate RUNME.TOS
    runme_packed = (ORIG_DIR / "RUNME.TOS").read_bytes()
    runme = bytearray(pp_depack.depack(runme_packed))
    runme_orig = bytes(runme)
    assert struct.unpack(">H", runme[:2])[0] == 0x601A, "Unpacked RUNME.TOS is not GEMDOS $601a"
    assert len(runme) == RUNME_UNPACKED_SIZE, f"Unexpected RUNME size: {len(runme)} != {RUNME_UNPACKED_SIZE}"
    for off in DDM_SIZE_OFFSETS:
        val = struct.unpack(">I", runme[off : off + 4])[0]
        assert val == DDM_ORIG_FIC_SIZE, f"RUNME+{off:#x}: expected {DDM_ORIG_FIC_SIZE:#x}, got {val:#x}"

    # 3. Unpack and validate FILES/DDM.FIC
    ddm_fic_orig = (ORIG_DIR / "FILES" / "DDM.FIC").read_bytes()
    orig_hdr, ddm_orig = unpack_c3(ddm_fic_orig)
    assert len(ddm_orig) == DDM_UNPACKED_SIZE, f"Unexpected DDM size: {len(ddm_orig):#x}"

    # 4. Patch DDM.bin and append dd_ste.bin
    ddm_bytes = patch_ddm(ddm_orig, ste_bin)

    # 5. Repack FILES/DDM.FIC and self-verify round-trip
    ddm_fic_new = pack_c3(ddm_bytes, orig_hdr)

    # 6. Rebuild FILES/DDD replacing dead .DD tracks with STE DMA engine + arcade music/SFX,
    #    upgrading sprites & level graphics from MAME ddragon.zip (when enabled),
    #    and packing .CRU assets via 'PPLZ' LZSS for maximum HAGA cache headroom!
    ddd_orig = (ORIG_DIR / "FILES" / "DDD").read_bytes()
    orig_entries = {name: ddd_orig[off : off + size] for name, off, size in parse_ddd_table(bytes(runme))}
    replacements: dict[str, bytes] = {
        "BAR1.DD": audio_bin,
        "LINK1.DD": arc_sfx,
        "SCALE.DD": arc_mus,
        "TWIDDLE.DD": b"\x00" * 16,
    }
    orig_pi1s = {name: unpack_cru(raw) for name, raw in orig_entries.items() if name.endswith(".CRU")}
    upgraded_pi1s: dict[str, bytes] = {}
    if use_arcade_gfx:
        nw_maps = {
            n: extract_arcade_gfx.read_nw_map(
                orig_entries[f"CHR_MIN.NW{n}"],
                orig_entries[f"HAT_MIN.NW{n}"],
            )
            for n in (1, 2, 3, 4, 5)
        }
        upgraded_pi1s, gfx_stats = extract_arcade_gfx.build_all_arcade_cru(ddm_orig, orig_pi1s, nw_maps)
        print(f"Arcade GFX: {len(upgraded_pi1s)} .CRU sheets ready | level tiles={gfx_stats}")

    cru_saved = 0
    for name, raw_orig in orig_entries.items():
        if name.endswith(".CRU"):
            if name in upgraded_pi1s:
                pi1 = upgraded_pi1s[name]
                lz = pack_pplz(pi1)
                c3 = pack_ppc3(pi1)
                best = c3 if len(c3) <= len(lz) else lz
                replacements[name] = best
                cru_saved += len(raw_orig) - len(best)
            else:
                pi1 = orig_pi1s[name]
                lz = pack_pplz(pi1)
                c3 = pack_ppc3(pi1)
                best = min((raw_orig, lz, c3), key=len)
                if best is not raw_orig:
                    replacements[name] = best
                    cru_saved += len(raw_orig) - len(best)
    ddd_new, boot_l1_end = rebuild_ddd(runme, ddd_orig, replacements)
    print(f"PPLZ .CRU packing delta: {cru_saved:+d} B vs original .CRU sizes")

    # 7. Patch the 3 embedded DDM.FIC size longs in unpacked RUNME.TOS
    for off in DDM_SIZE_OFFSETS:
        runme[off : off + 4] = struct.pack(">I", len(ddm_fic_new))

    # 8. Copy clean game tree (never touching originals/) and write outputs
    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.parent.mkdir(parents=True, exist_ok=True)
    shutil.copytree(ORIG_DIR, out_dir)
    (out_dir / "RUNME.TOS").write_bytes(bytes(runme))
    (out_dir / "FILES" / "DDM.FIC").write_bytes(ddm_fic_new)
    (out_dir / "FILES" / "DDD").write_bytes(ddd_new)

    print(
        f"Built {out_dir}: dd_ste.bin={len(ste_bin)} B, dd_audio.bin={len(audio_bin)} B, "
        f"ARC_MUS={audio_stats['arc_mus_bytes']} B, ARC_SFX={audio_stats['arc_sfx_bytes']} B, "
        f"Boot+L1={boot_l1_end}/200000 B, "
        f"DDD {len(ddd_orig)} -> {len(ddd_new)} B, "
        f"RUNME.TOS {len(runme_packed)} -> {len(runme)} B, "
        f"DDM.FIC {len(ddm_fic_orig)} -> {len(ddm_fic_new)} B "
        f"(unpacked {len(ddm_bytes):#x} B, C3 round-trip OK)"
    )

    if dump_work:
        (WORK_DIR / "DDM_patched.bin").write_bytes(ddm_bytes)
        (WORK_DIR / "RUNME_unpacked.tos").write_bytes(bytes(runme))
        entries = dump_ddd(runme_orig, ORIG_DIR / "FILES" / "DDD", WORK_DIR / "ddd")
        print(f"Dumped work/DDM_patched.bin, work/RUNME_unpacked.tos, and {len(entries)} FILES/DDD entries")


def main() -> None:
    ap = argparse.ArgumentParser(description="Build patched Double Dragon tree")
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT, help="Output directory (default: build/game)")
    ap.add_argument("--dump-work", action="store_true", help="Dump DDM_patched.bin, RUNME_unpacked.tos, and work/ddd/*")
    ap.add_argument("--orig-gfx", action="store_true", help="Skip MAME arcade sprite/level upgrades (A/B test)")
    args = ap.parse_args()
    build(args.out.resolve(), dump_work=args.dump_work, use_arcade_gfx=not args.orig_gfx)


if __name__ == "__main__":
    main()
