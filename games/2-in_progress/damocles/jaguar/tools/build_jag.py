#!/usr/bin/env python3
"""Build Damocles Atari Jaguar Stage 1 ROM (build/damocles.j64)."""
from __future__ import annotations

import re
import struct
import subprocess
import sys
from pathlib import Path

import capstone

JAG_DIR = Path(__file__).resolve().parent.parent
GAME_DIR = JAG_DIR.parent
SRC_DIR = JAG_DIR / "src"
WORK_DIR = JAG_DIR / "work"
BUILD_DIR = JAG_DIR / "build"
TOOLS_BIN = JAG_DIR / "tools" / "bin"

RMAC = str(TOOLS_BIN / "rmac")
RLN = str(TOOLS_BIN / "rln")


def run(cmd: list[str], cwd: Path = JAG_DIR) -> None:
    subprocess.run(cmd, cwd=cwd, check=True)


def patch_ym2149(src_ram: Path, dst_ram: Path) -> int:
    """Redirect immediate YM2149 ($8800/$8802) write pairs to shadow RAM ($0380..$038D, $038E trig)."""
    buf = bytearray(src_ram.read_bytes())
    md = capstone.Cs(capstone.CS_ARCH_M68K, capstone.CS_MODE_M68K_000)

    start, end = 0x42D00, 0x5AE00
    addr = start
    insns_all = []
    while addr < end:
        off = addr - 0x400
        insns = list(md.disasm(buf[off : off + 16], addr, count=1))
        if not insns:
            addr += 2
            continue
        insns_all.append(insns[0])
        addr += insns[0].size

    patched = 0
    for i, ins in enumerate(insns_all):
        if "$8800.w" in ins.op_str and ins.op_str.startswith("#$") and i + 1 < len(insns_all):
            nxt = insns_all[i + 1]
            if "$8802.w" not in nxt.op_str:
                continue
            reg = int(re.search(r"#\$([0-9a-f]+)", ins.op_str).group(1), 16)
            assert 0 <= reg <= 13 and ins.size == 6, f"Bad YM pair at ${ins.address:06x}"
            ins_off = ins.address - 0x400
            nxt_off = nxt.address - 0x400
            assert buf[nxt_off + nxt.size - 2 : nxt_off + nxt.size] == b"\x88\x02"

            if reg == 13:
                # addq.b #1, $038e.w (52 38 03 8e) + nop (4e 71)
                buf[ins_off : ins_off + 6] = b"\x52\x38\x03\x8e\x4e\x71"
            else:
                buf[ins_off : ins_off + 6] = b"\x4e\x71\x4e\x71\x4e\x71"
            struct.pack_into(">H", buf, nxt_off + nxt.size - 2, 0x0380 + reg)
            patched += 1

    assert patched == 123, f"Expected 123 YM pairs, patched {patched}"
    dst_ram.write_bytes(buf)
    return patched


def build() -> None:
    WORK_DIR.mkdir(parents=True, exist_ok=True)
    BUILD_DIR.mkdir(parents=True, exist_ok=True)

    # 0. Generate YM2149-shadowed Damocles RAM image
    n_ym = patch_ym2149(WORK_DIR / "damocles_ram.bin", WORK_DIR / "damocles_ram_ym.bin")

    # 1. Assemble & link Tom GPU p2c ($F03000) and rasterizer ($F03170)
    run([RMAC, "-fb", f"-i{SRC_DIR}", "-o", str(WORK_DIR / "tom_p2c.o"), str(SRC_DIR / "tom_p2c.s")])
    run([RLN, "-n", "-a", "F03000", "x", "x", "-o", str(WORK_DIR / "tom_p2c.bin"), str(WORK_DIR / "tom_p2c.o")])
    run([RMAC, "-fb", f"-i{SRC_DIR}", "-o", str(WORK_DIR / "tom_rast.o"), str(SRC_DIR / "tom_rast.s")])
    run([RLN, "-n", "-a", "F03170", "x", "x", "-o", str(WORK_DIR / "tom_rast.bin"), str(WORK_DIR / "tom_rast.o")])

    run([RMAC, "-fb", f"-i{SRC_DIR}", "-o", str(WORK_DIR / "tom_xform_fast.o"), str(SRC_DIR / "tom_xform_fast.s")])
    run([RLN, "-n", "-a", "F03170", "x", "x", "-o", str(WORK_DIR / "tom_xform_fast.bin"), str(WORK_DIR / "tom_xform_fast.o")])

    p2c_sz = (WORK_DIR / "tom_p2c.bin").stat().st_size
    rast_sz = (WORK_DIR / "tom_rast.bin").stat().st_size
    xf_sz = (WORK_DIR / "tom_xform_fast.bin").stat().st_size
    assert p2c_sz <= 0x170, f"tom_p2c.bin overflow: {p2c_sz} > {0x170}"
    assert rast_sz <= 0xB70, f"tom_rast.bin overflow: {rast_sz} > {0xB70}"
    assert xf_sz <= 0xE50, f"tom_xform_fast.bin overflow: {xf_sz} > {0xE50}"

    # 1b. Assemble & link Jerry DSP YM2149 synthesizer + 3D xform ($F1B000)
    run([RMAC, "-fb", f"-i{SRC_DIR}", "-o", str(WORK_DIR / "jerry_ym.o"), str(SRC_DIR / "jerry_ym.s")])
    run([RLN, "-n", "-a", "F1B000", "x", "x", "-o", str(WORK_DIR / "jerry_ym.bin"), str(WORK_DIR / "jerry_ym.o")])
    jerry_sz = (WORK_DIR / "jerry_ym.bin").stat().st_size
    assert jerry_sz <= 0x1F00, f"jerry_ym.bin overflow: {jerry_sz} > {0x1F00}"

    # 2. Assemble dam_enh_jag.s ($0ba000) with vasmm68k_mot
    run([
        "vasmm68k_mot", "-Fbin", "-m68000", "-quiet",
        f"-I{SRC_DIR}",
        f"-I{GAME_DIR / 'patches'}",
        "-o", str(WORK_DIR / "dam_enh_jag.bin"),
        str(SRC_DIR / "dam_enh_jag.s"),
    ])

    # 3. Assemble & link jag_boot.s (relocated to $1A0000 DRAM at boot, $1800A0 BSS)
    profile = "--profile" in sys.argv[1:]
    rmac_flags = [RMAC, "-fb", f"-i{SRC_DIR}"]
    if profile:
        rmac_flags.append("-dPROFILE=1")
    run(rmac_flags + ["-o", str(WORK_DIR / "jag_boot.o"), str(SRC_DIR / "jag_boot.s")])
    run([RLN, "-n", "-a", "1A0000", "x", "1800A0", "-o", str(WORK_DIR / "jag_boot.bin"), str(WORK_DIR / "jag_boot.o")])

    # 4. Prepend makefastboot header (bootcode.XXX + $400/$410) and pad to 2 MB
    body = (WORK_DIR / "jag_boot.bin").read_bytes()
    boot = (JAG_DIR / "tools" / "bootcode.XXX").read_bytes()[:132]
    hdr = bytearray(b"\xff" * 0x2000)
    hdr[: len(boot)] = boot
    struct.pack_into(">IIIIII", hdr, 0x400, 0x04040404, 0x00802000, 0, 0x00800420, 1, 0x03D0DEAC)

    rom_size = 2 * 1024 * 1024
    rom = bytes(hdr) + body
    if len(rom) > rom_size:
        raise RuntimeError(f"ROM body too large for 2 MB: {len(rom)} bytes")
    rom = rom.ljust(rom_size, b"\xff")

    out_j64 = (WORK_DIR / "damocles_prof.j64") if profile else (BUILD_DIR / "damocles.j64")
    out_j64.write_bytes(rom)
    print(f"Built {out_j64} ({len(rom)} bytes, payload={len(body)} bytes, ym_pairs={n_ym})")


if __name__ == "__main__":
    build()
